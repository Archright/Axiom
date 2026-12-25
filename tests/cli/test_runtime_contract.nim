{.push raises: [CatchableError].}

## Tests for the P3 runtime contract & preflight (`ax version --preflight`).
##
## Contract: docs/spec/runtime_contract.md
## Manifest: config/runtime/axiom.runtime-contract.json (axiom.runtime-contract.v1)
##
## Covers: contract structural invariants (closed enums, required fields,
## version pins matching the committed SSOTs, release version binding),
## pure helper behavior (platform normalization, lane selection, component
## evaluation), and the CLI surface through the built binary (legacy output,
## --json shape, unknown lane/option, missing contract, version mismatch).
## Probe execution is exercised with a controlled PATH so the assertions do
## not depend on the host toolchain.

import std/[json, os, osproc, streams, strtabs, strutils, unittest]

import cli/version_cli
import cli/version
import core/results
import core/utils/repo_root

when isMainModule:
  ## Child dispatch: the CLI surface tests re-exec this test binary as the
  ## `ax version` process, so the CLI behavior is exercised without depending
  ## on a prebuilt bin/ax in the test environment.
  if "--runtime-preflight-child" in commandLineParams():
    let childArgs = commandLineParams()
    var forwarded: seq[string] = @[]
    for a in childArgs[1 .. ^1]:
      if a == "version" and forwarded.len == 0:
        continue  # the CLI dispatcher strips the subcommand before runVersionCli
      forwarded.add(a)
    quit(runVersionCli(forwarded))

const
  contractPath = repoRootConst() / "config" / "runtime" / "axiom.runtime-contract.json"
  contractSchema = "axiom.runtime-contract.v1"
  preflightSchema = "axiom.runtime-preflight.v1"

proc loadContract(): JsonNode =
  parseFile(contractPath)

proc compByName(doc: JsonNode; name: string): JsonNode =
  for c in doc["components"]:
    if c["name"].getStr("") == name:
      return c
  nil

proc digestOf(comp: JsonNode): seq[string] =
  result = @[]
  if comp.isNil: return
  for a in comp["sha256"]:
    result.add(a["digest"].getStr(""))

# ---------------------------------------------------------------------------
# Contract structural invariants
# ---------------------------------------------------------------------------

suite "P3 runtime contract manifest invariants":
  test "schema id, release binding and provenance":
    let doc = loadContract()
    check doc["schemaVersion"].getStr == contractSchema
    check doc["axiomVersion"].getStr == axiomVersion
    check doc["product"].getStr == "axiom"
    check doc["contractDocument"].getStr == "docs/spec/runtime_contract.md"
    check doc["provenance"]["sourceRepository"].getStr == "Archright/Axiom"

  test "supportedPlatforms is the closed v1 list":
    let doc = loadContract()
    var plats: seq[string] = @[]
    for p in doc["supportedPlatforms"]:
      plats.add(p.getStr(""))
    check plats == @["linux-x86_64"]

  test "every component carries the required fields with closed enums":
    let doc = loadContract()
    check doc["components"].len >= 6
    let allowedReq = ["REQUIRED", "CONDITIONAL", "NOT_REQUIRED"]
    let allowedMatch = ["output-contains", "presence", "ldconfig-presence", "not-required"]
    var seen: seq[string] = @[]
    for c in doc["components"]:
      let name = c["name"].getStr("")
      check name.len > 0
      check name notin seen
      seen.add(name)
      check c["requirement"].getStr("") in allowedReq
      check c["versionMatch"].getStr("") in allowedMatch
      check c.hasKey("requiredFor") and c["requiredFor"].kind == JArray
      check c.hasKey("expectedVersion")
      check c.hasKey("probe") and c["probe"].getStr("").len > 0
      check c.hasKey("officialSource") and c["officialSource"].getStr("").startsWith("https://")
      check c.hasKey("failureReason") and c["failureReason"].getStr("").len > 0
      check c.hasKey("sha256") and c["sha256"].kind == JArray
      for a in c["sha256"]:
        check a["asset"].getStr("").len > 0
        let d = a["digest"].getStr("")
        check d.len == 64
        for ch in d:
          check ch in {'0'..'9', 'a'..'f'}

  test "CONDITIONAL components declare lanes and a condition; NOT_REQUIRED declares none":
    let doc = loadContract()
    for c in doc["components"]:
      let req = c["requirement"].getStr("")
      if req == "CONDITIONAL":
        check c["requiredFor"].len > 0
        check c["condition"].getStr("").len > 0
        check c["expectedVersion"].getStr("").len > 0
      elif req == "NOT_REQUIRED":
        check c["requiredFor"].len == 0
        check c["versionMatch"].getStr("") == "not-required"
      else:
        # REQUIRED: versioned components pin expectedVersion; presence-only
        # probes (git) leave it empty and must use versionMatch "presence".
        if c["expectedVersion"].getStr("").len == 0:
          check c["versionMatch"].getStr("") == "presence"

  test "v1 classification: z3/git/libpcre3 REQUIRED, nim/lean CONDITIONAL, jq NOT_REQUIRED":
    let doc = loadContract()
    for n in ["z3", "git", "libpcre3"]:
      check compByName(doc, n)["requirement"].getStr("") == "REQUIRED"
    for n in ["nim", "lean"]:
      check compByName(doc, n)["requirement"].getStr("") == "CONDITIONAL"
    check compByName(doc, "jq")["requirement"].getStr("") == "NOT_REQUIRED"

  test "version pins match the committed toolchain SSOTs":
    let doc = loadContract()
    check compByName(doc, "z3")["expectedVersion"].getStr("") == "4.13.3"
    check compByName(doc, "nim")["expectedVersion"].getStr("") == "2.2.10"
    check compByName(doc, "lean")["expectedVersion"].getStr("") == "4.33.0"
    check compByName(doc, "libpcre3")["expectedVersion"].getStr("") == "2:8.39-15build1"
    let lakeToolchain = readFile(repoRootConst() / "proofs" / "lean-toolchain").strip()
    check lakeToolchain == "leanprover/lean4:v4.33.0"
    let toolchainCfg = readFile(repoRootConst() / "src" / "core" / "config" / "toolchain_config.nim")
    check "ExpectedZ3Version* = \"4.13.3\"" in toolchainCfg

  test "asset digests match the official setup-action and select-job pins":
    let doc = loadContract()
    let action = readFile(repoRootConst() / ".github" / "actions" / "setup-axiom-toolchain" / "action.yml")
    let z3Digests = digestOf(compByName(doc, "z3"))
    check z3Digests.len == 1
    check z3Digests[0] in action
    let pcreDigest = digestOf(compByName(doc, "libpcre3"))
    check pcreDigest.len == 1
    check pcreDigest[0] in action
    # nim is pinned to the official release archive by the setup action and
    # the select job of runner-pool-acceptance.yml (the pre-2026-12-26
    # choosenim init.sh pin is gone from both).
    let selectWorkflow = readFile(repoRootConst() / ".github" / "workflows" / "runner-pool-acceptance.yml")
    let nimDigest = digestOf(compByName(doc, "nim"))
    check nimDigest.len == 1
    check nimDigest[0] in action
    check nimDigest[0] in selectWorkflow
    check "nim-lang/nightlies/releases/download/2026-04-24-version-2-2-bfeb3146d1638b39f69007a4ae5a23e23ae4e5ef/nim-2.2.10-linux_x64.tar.xz" in action
    check "nim-lang/nightlies/releases/download/2026-04-24-version-2-2-bfeb3146d1638b39f69007a4ae5a23e23ae4e5ef/nim-2.2.10-linux_x64.tar.xz" in selectWorkflow
    let leanDigest = digestOf(compByName(doc, "lean"))
    check leanDigest.len == 1
    check leanDigest[0] in action

  test "official source URLs point at the pinned upstream releases":
    let doc = loadContract()
    check "github.com/Z3Prover/z3/releases/tag/z3-4.13.3" in compByName(doc, "z3")["officialSource"].getStr("")
    check "github.com/nim-lang/nightlies/releases/tag/2026-04-24-version-2-2-bfeb3146d1638b39f69007a4ae5a23e23ae4e5ef" in compByName(doc, "nim")["officialSource"].getStr("")
    check "leanprover/lean4/releases/tag/v4.33.0" in compByName(doc, "lean")["officialSource"].getStr("")
    check "github.com/jqlang/jq/releases/tag/jq-1.7.1" in compByName(doc, "jq")["officialSource"].getStr("")

# ---------------------------------------------------------------------------
# Pure helpers (loadRuntimeContract / validateRuntimeContractRaw /
# normalizePlatformTag / selectComponents / runPreflight evaluation)
# ---------------------------------------------------------------------------

suite "P3 runtime contract pure binding":
  test "loadRuntimeContract accepts the committed contract":
    let res = loadRuntimeContract(repoRootConst())
    check res.isOk
    check res.get["schemaVersion"].getStr == contractSchema

  test "loadRuntimeContract fails closed: missing root / unknown schema / version mismatch / malformed":
    let base = getTempDir() / ("axiom_rt_contract_" & $getCurrentProcessId())
    removeDir(base)
    createDir(base / "config" / "runtime")
    defer: removeDir(base)
    check loadRuntimeContract(base).isErr
    writeFile(base / "config" / "runtime" / "axiom.runtime-contract.json", "{not json")
    check loadRuntimeContract(base).isErr
    var doc = loadContract()
    doc["schemaVersion"] = %"axiom.runtime-contract.v99"
    writeFile(base / "config" / "runtime" / "axiom.runtime-contract.json", $doc)
    check loadRuntimeContract(base).isErr
    doc = loadContract()
    doc["axiomVersion"] = %"9.9.9"
    writeFile(base / "config" / "runtime" / "axiom.runtime-contract.json", $doc)
    let mismatch = loadRuntimeContract(base)
    check mismatch.isErr
    check "VERSION_MISMATCH" in mismatch.error
    doc = loadContract()
    doc["components"] = newJArray()
    writeFile(base / "config" / "runtime" / "axiom.runtime-contract.json", $doc)
    check loadRuntimeContract(base).isErr

  test "normalizePlatformTag maps Nim hostCPU spellings to contract ids":
    check normalizePlatformTag("linux", "amd64") == "linux-x86_64"
    check normalizePlatformTag("linux", "x86_64") == "linux-x86_64"
    check normalizePlatformTag("linux", "arm64") == "linux-aarch64"
    check normalizePlatformTag("linux", "aarch64") == "linux-aarch64"
    check normalizePlatformTag("macosx", "amd64") == "macosx-x86_64"
    check normalizePlatformTag("windows", "i386") == "windows-i386"

  test "selectComponents: REQUIRED always, CONDITIONAL by lane, NOT_REQUIRED never":
    let doc = loadContract()
    var sel = selectComponents(doc, @[])
    check "z3" in sel
    check "git" in sel
    check "libpcre3" in sel
    check "nim" notin sel
    check "lean" notin sel
    check "jq" notin sel
    sel = selectComponents(doc, @["counterexample-replay"])
    check "nim" in sel
    check "lean" notin sel
    sel = selectComponents(doc, @["lean-kernel-verify"])
    check "lean" in sel
    check "nim" notin sel
    sel = selectComponents(doc, @["claim-v2-replay"])
    check "nim" in sel and "lean" in sel

  test "knownLanes is the union of requiredFor (closed vocabulary)":
    let lanes = knownLanesOf(loadContract())
    check "counterexample-replay" in lanes
    check "claim-v2-replay" in lanes
    check "lean-kernel-verify" in lanes
    check "nope" notin lanes

  test "evaluateComponent with an explicit probe override is pure and fail-closed":
    let doc = loadContract()
    let z3 = compByName(doc, "z3")
    # Satisfied probe -> OK
    let okEv = evaluateComponent(z3, @[], proc(kind, target: string): ProbeResult =
      ProbeResult(ran: true, code: 0, output: "Z3 version 4.13.3 - 64 bit"))
    check okEv["checked"].getBool
    check okEv["ok"].getBool
    check okEv["status"].getStr == "OK"
    # Wrong version -> BLOCKED (output-contains fails closed)
    let wrongEv = evaluateComponent(z3, @[], proc(kind, target: string): ProbeResult =
      ProbeResult(ran: true, code: 0, output: "Z3 version 4.12.0 - 64 bit"))
    check wrongEv["checked"].getBool
    check not wrongEv["ok"].getBool
    check wrongEv["status"].getStr == "BLOCKED"
    # Missing binary -> BLOCKED
    let missEv = evaluateComponent(z3, @[], proc(kind, target: string): ProbeResult =
      ProbeResult(ran: false, code: 1, output: ""))
    check not missEv["ok"].getBool
    # NOT_REQUIRED component -> never checked, never blocks
    let jq = compByName(doc, "jq")
    let jqEv = evaluateComponent(jq, @["claim-v2-replay"], proc(kind, target: string): ProbeResult =
      ProbeResult(ran: false, code: 1, output: ""))
    check not jqEv["checked"].getBool
    check jqEv["ok"].getBool
    check jqEv["status"].getStr == "NOT_REQUIRED"
    # CONDITIONAL not selected -> NOT_SELECTED, never blocks
    let nim = compByName(doc, "nim")
    let nimEv = evaluateComponent(nim, @[], proc(kind, target: string): ProbeResult =
      ProbeResult(ran: false, code: 1, output: ""))
    check not nimEv["checked"].getBool
    check nimEv["ok"].getBool
    check nimEv["status"].getStr == "NOT_SELECTED"

  test "buildPreflightDocument with a probe override: READY / NOT_READY blockers":
    let doc = loadContract()
    let allOk = buildPreflightDocumentWith(doc, "linux-x86_64", @["claim-v2-replay"],
      proc(kind, target: string): ProbeResult =
        if kind == "z3": ProbeResult(ran: true, code: 0, output: "Z3 version 4.13.3 - 64 bit")
        elif kind == "nim": ProbeResult(ran: true, code: 0, output: "Nim Compiler Version 2.2.10 [Linux: amd64]")
        elif kind == "lean": ProbeResult(ran: true, code: 0, output: "Lean (version 4.33.0, x86_64-unknown-linux-gnu)")
        else: ProbeResult(ran: true, code: 0, output: "git version 2.43.0"))
    check allOk["schemaVersion"].getStr == preflightSchema
    check allOk["ok"].getBool
    check allOk["status"].getStr == "READY"
    check allOk["blockers"].len == 0
    check allOk["supportedPlatform"].getBool
    let noneOk = buildPreflightDocumentWith(doc, "linux-x86_64", @[],
      proc(kind, target: string): ProbeResult = ProbeResult(ran: false, code: 1, output: ""))
    check not noneOk["ok"].getBool
    check noneOk["status"].getStr == "NOT_READY"
    check noneOk["blockers"].len >= 3
    var blockedNames: seq[string] = @[]
    for b in noneOk["blockers"]:
      blockedNames.add(b["component"].getStr(""))
    check "z3" in blockedNames
    check "git" in blockedNames
    check "libpcre3" in blockedNames
    let badPlatform = buildPreflightDocumentWith(doc, "windows-x86_64", @[],
      proc(kind, target: string): ProbeResult = ProbeResult(ran: true, code: 0, output: "Z3 version 4.13.3 - 64 bit"))
    check not badPlatform["ok"].getBool
    check not badPlatform["supportedPlatform"].getBool
    var hasPlatformBlocker = false
    for b in badPlatform["blockers"]:
      if b["component"].getStr("") == "platform": hasPlatformBlocker = true
    check hasPlatformBlocker

# ---------------------------------------------------------------------------
# CLI surface (built binary, controlled PATH)
# ---------------------------------------------------------------------------

suite "P3 ax version --preflight CLI surface":
  proc runAx(args: seq[string]; env: seq[tuple[key, val: string]] = @[]): tuple[output: string; code: int] =
    ## Re-exec this test binary as the child process: argv = [bin,
    ## --runtime-preflight-child, <args>...].
    let self = getAppFilename()
    var childArgs: seq[string] = @["--runtime-preflight-child"]
    for a in args:
      childArgs.add(a)
    var envTable = newStringTable(modeCaseSensitive)
    for k, v in envPairs():
      envTable[k] = v
    envTable["AXIOM_ROOT"] = repoRootConst()
    for e in env:
      envTable[e.key] = e.val
    let p = startProcess(self, args = childArgs, env = envTable,
                         options = {poStdErrToStdOut, poUsePath})
    var output = ""
    try:
      output = p.outputStream.readAll()
    except CatchableError:
      output = ""
    let code = p.waitForExit()
    p.close()
    (output, code)

  test "legacy ax version output is unchanged (first line ax v<version>)":
    let r = runAx(@["version"])
    check r.code == 0
    let lines = r.output.splitLines()
    check lines.len > 0
    check lines[0].strip == "ax " & axiomVersionWithPrefix
    check "Toolchain:" in r.output

  test "--preflight unknown lane and unknown option exit 3":
    let badLane = runAx(@["version", "--preflight", "--lane", "nope"])
    check badLane.code == 3
    check "UNKNOWN_LANE" in badLane.output
    let badOpt = runAx(@["version", "--preflight", "--bogus"])
    check badOpt.code == 3
    let missingVal = runAx(@["version", "--preflight", "--lane"])
    check missingVal.code == 3

  test "--preflight with an empty PATH fails closed (3), never READY":
    let r = runAx(@["version", "--preflight", "--json"], @[("PATH", "")])
    check r.code == 3
    let doc = parseJson(r.output)
    check doc["schemaVersion"].getStr == preflightSchema
    check not doc["ok"].getBool
    check doc["status"].getStr == "NOT_READY"
    check doc["blockers"].len >= 1
    # git is resolved through PATH only, so an empty PATH must block it.
    var blockedGit = false
    for b in doc["blockers"]:
      if b["component"].getStr("") == "git": blockedGit = true
    check blockedGit

  test "--preflight with a fake PATH measures the selected probes and blocks the missing lane tool":
    let base = getTempDir() / ("axiom_rt_cli_" & $getCurrentProcessId())
    removeDir(base)
    createDir(base)
    defer: removeDir(base)
    # Fake probes: z3 / git on PATH; ldconfig returns libpcre.so.3.
    let fakeZ3 = base / "z3"
    writeFile(fakeZ3, "#!/bin/sh\necho 'Z3 version 4.13.3 - 64 bit'\n")
    setFilePermissions(fakeZ3, {fpUserRead, fpUserWrite, fpUserExec})
    let fakeGit = base / "git"
    writeFile(fakeGit, "#!/bin/sh\necho 'git version 2.43.0'\n")
    setFilePermissions(fakeGit, {fpUserRead, fpUserWrite, fpUserExec})
    let fakeLd = base / "ldconfig"
    writeFile(fakeLd, "#!/bin/sh\necho 'libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3'\n")
    setFilePermissions(fakeLd, {fpUserRead, fpUserWrite, fpUserExec})
    let r = runAx(@["version", "--preflight", "--json", "--lane", "counterexample-replay"],
      @[("PATH", base)])
    # nim is selected by counterexample-replay but absent from PATH -> NOT_READY with nim blocker.
    check r.code == 3
    let doc = parseJson(r.output)
    check doc["schemaVersion"].getStr == preflightSchema
    check doc["lanes"].len == 1
    check doc["lanes"][0].getStr == "counterexample-replay"
    var nimStatus = ""
    var z3Status = ""
    for c in doc["components"]:
      if c["name"].getStr == "nim": nimStatus = c["status"].getStr
      if c["name"].getStr == "z3": z3Status = c["status"].getStr
    check z3Status == "OK"
    check nimStatus == "BLOCKED"

  test "--preflight with an unsupported platform id is NOT_READY with a platform blocker":
    # The compiled binary reports the host platform; simulate the contract not
    # listing it by pointing AXIOM_ROOT at a root whose contract lists none.
    let base = getTempDir() / ("axiom_rt_root_" & $getCurrentProcessId())
    removeDir(base)
    createDir(base / "config" / "runtime")
    defer: removeDir(base)
    var doc = loadContract()
    doc["supportedPlatforms"] = newJArray()
    writeFile(base / "config" / "runtime" / "axiom.runtime-contract.json", $doc)
    let r = runAx(@["version", "--preflight", "--json"], @[("AXIOM_ROOT", base)])
    check r.code == 3
    let outputDoc = parseJson(r.output)
    check not outputDoc["supportedPlatform"].getBool
    check not outputDoc["ok"].getBool
    var hasPlatformBlocker = false
    for b in outputDoc["blockers"]:
      if b["component"].getStr("") == "platform": hasPlatformBlocker = true
    check hasPlatformBlocker

  test "--preflight with a missing contract fails closed with stderr diagnostic":
    let base = getTempDir() / ("axiom_rt_empty_" & $getCurrentProcessId())
    removeDir(base)
    createDir(base)
    defer: removeDir(base)
    let r = runAx(@["version", "--preflight"], @[("AXIOM_ROOT", base)])
    check r.code == 3
    check "RUNTIME_CONTRACT_MISSING" in r.output
