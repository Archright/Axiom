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
    let allowedMatch = ["output-contains", "presence", "ldconfig-presence",
                        "not-required", "exact-line", "rustup-toolchain"]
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

  test "v1 classification: z3/git/libpcre3 REQUIRED, nim/lean/charon/rustup CONDITIONAL, jq NOT_REQUIRED":
    let doc = loadContract()
    for n in ["z3", "git", "libpcre3"]:
      check compByName(doc, n)["requirement"].getStr("") == "REQUIRED"
    for n in ["nim", "lean", "charon", "rustup"]:
      check compByName(doc, n)["requirement"].getStr("") == "CONDITIONAL"
    check compByName(doc, "jq")["requirement"].getStr("") == "NOT_REQUIRED"

  test "version pins match the committed toolchain SSOTs":
    let doc = loadContract()
    check compByName(doc, "z3")["expectedVersion"].getStr("") == "4.13.3"
    check compByName(doc, "nim")["expectedVersion"].getStr("") == "2.2.10"
    check compByName(doc, "lean")["expectedVersion"].getStr("") == "4.33.0"
    check compByName(doc, "libpcre3")["expectedVersion"].getStr("") == "2:8.39-15build1"
    check compByName(doc, "charon")["expectedVersion"].getStr("") ==
      "0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)"
    check compByName(doc, "rustup")["expectedVersion"].getStr("") ==
      "nightly-2026-09-17"
    check compByName(doc, "rustup")["expectedVersion"].getStr("") == rustToolchainPin
    let lakeToolchain = readFile(repoRootConst() / "proofs" / "lean-toolchain").strip()
    check lakeToolchain == "leanprover/lean4:v4.33.0"
    let toolchainCfg = readFile(repoRootConst() / "src" / "core" / "config" / "toolchain_config.nim")
    check "ExpectedZ3Version* = \"4.13.3\"" in toolchainCfg

  test "rust-lane pins: supply-pin charon asset + rustup archive + lean lane membership":
    let doc = loadContract()
    let charon = compByName(doc, "charon")
    check charon["requiredFor"].len == 1
    check charon["requiredFor"][0].getStr("") == "rust-lane"
    check charon["versionMatch"].getStr("") == "exact-line"
    check charon["officialSource"].getStr("") ==
      "https://github.com/Archright/Axiom/releases/tag/supply-pins-charon-0.1.281-79801650"
    check charon["sha256"].len == 1
    check charon["sha256"][0]["asset"].getStr("") ==
      "charon-0.1.281-79801650-linux-x86_64.tar.gz"
    check charon["sha256"][0]["digest"].getStr("") ==
      "ff5054ce03d8ad8a93f05ca2ca8971ed8968b3ce3e6d3ec4b3bdf21013d7176c"
    let rustup = compByName(doc, "rustup")
    check rustup["requiredFor"].len == 1
    check rustup["requiredFor"][0].getStr("") == "rust-lane"
    check rustup["versionMatch"].getStr("") == "rustup-toolchain"
    check rustup["officialSource"].getStr("") ==
      "https://static.rust-lang.org/rustup/archive/1.29.4/x86_64-unknown-linux-gnu/rustup-init"
    check rustup["sha256"].len == 1
    check rustup["sha256"][0]["digest"].getStr("") ==
      "dd881cd289f588cae10e098b675fe77e2dc66cba7246a2ef2381f33a0f363c13"
    var leanLanes: seq[string] = @[]
    for r in compByName(doc, "lean")["requiredFor"]:
      leanLanes.add(r.getStr(""))
    check "lean-kernel-verify" in leanLanes
    check "claim-v2-replay" in leanLanes
    check "rust-lane" in leanLanes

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
    check "charon" notin sel and "rustup" notin sel
    sel = selectComponents(doc, @["rust-lane"])
    check "charon" in sel
    check "rustup" in sel
    check "lean" in sel
    check "nim" notin sel
    check "jq" notin sel

  test "knownLanes is the union of requiredFor (closed vocabulary)":
    let lanes = knownLanesOf(loadContract())
    check "counterexample-replay" in lanes
    check "claim-v2-replay" in lanes
    check "lean-kernel-verify" in lanes
    check "rust-lane" in lanes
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
    # CONDITIONAL not selected and not intent-required -> NOT_APPLICABLE (honest skip)
    let nim = compByName(doc, "nim")
    let nimEv = evaluateComponent(nim, @[], proc(kind, target: string): ProbeResult =
      ProbeResult(ran: false, code: 1, output: ""))
    check not nimEv["checked"].getBool
    check nimEv["ok"].getBool
    check nimEv["status"].getStr == "NOT_APPLICABLE"
    # CONDITIONAL required by the run's execution intent but not selected into
    # the execution plan -> NOT_SELECTED, fail-closed (never a pass).
    let nimIntended = evaluateComponent(nim, @[], proc(kind, target: string): ProbeResult =
      ProbeResult(ran: false, code: 1, output: ""), @["counterexample-replay"])
    check not nimIntended["checked"].getBool
    check not nimIntended["ok"].getBool
    check nimIntended["status"].getStr == "NOT_SELECTED"

  test "exact-line charon identity: exact match OK, wrong commit / probe failure BLOCKED":
    let doc = loadContract()
    let charon = compByName(doc, "charon")
    let pinned = "0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)"
    let okEv = evaluateComponent(charon, @["rust-lane"], proc(kind, target: string): ProbeResult =
      ProbeResult(ran: true, code: 0, output: pinned & "\nsome trailing line"))
    check okEv["checked"].getBool
    check okEv["ok"].getBool
    check okEv["status"].getStr == "OK"
    check okEv["observed"].getStr == pinned
    # Same version number, different commit: output-contains would accept it;
    # exact-line must reject it fail-closed.
    let wrongCommit = evaluateComponent(charon, @["rust-lane"], proc(kind, target: string): ProbeResult =
      ProbeResult(ran: true, code: 0, output: "0.1.281 (cde1085a08aeb97c333e80cb6bec9155d826924f)"))
    check wrongCommit["checked"].getBool
    check not wrongCommit["ok"].getBool
    check wrongCommit["status"].getStr == "BLOCKED"
    # Sibling charon-driver missing is reported by the probe as code != 0.
    let noDriver = evaluateComponent(charon, @["rust-lane"], proc(kind, target: string): ProbeResult =
      ProbeResult(ran: true, code: 1, output: pinned & "\ncharon-driver missing"))
    check not noDriver["ok"].getBool
    check noDriver["status"].getStr == "BLOCKED"
    # Lane not needed on this path -> NOT_APPLICABLE and never blocks.
    let notApplicable = evaluateComponent(charon, @[], proc(kind, target: string): ProbeResult =
      ProbeResult(ran: false, code: 1, output: ""))
    check not notApplicable["checked"].getBool
    check notApplicable["status"].getStr == "NOT_APPLICABLE"
    check notApplicable["ok"].getBool

  test "rustup-toolchain probe: pinned toolchain OK, missing toolchain/component BLOCKED":
    let doc = loadContract()
    let rustup = compByName(doc, "rustup")
    let okEv = evaluateComponent(rustup, @["rust-lane"], proc(kind, target: string): ProbeResult =
      ProbeResult(ran: true, code: 0,
        output: "nightly-2026-09-17 rustc 1.100.0-nightly (923c95cdf 2026-09-16)"))
    check okEv["checked"].getBool
    check okEv["ok"].getBool
    check okEv["status"].getStr == "OK"
    let missToolchain = evaluateComponent(rustup, @["rust-lane"], proc(kind, target: string): ProbeResult =
      ProbeResult(ran: true, code: 1, output: "rustup toolchain nightly-2026-09-17 is not installed"))
    check not missToolchain["ok"].getBool
    check missToolchain["status"].getStr == "BLOCKED"
    let missComp = evaluateComponent(rustup, @["rust-lane"], proc(kind, target: string): ProbeResult =
      ProbeResult(ran: true, code: 1,
        output: "rustup toolchain nightly-2026-09-17 is missing component rustc-dev"))
    check not missComp["ok"].getBool
    check missComp["status"].getStr == "BLOCKED"
    let notApplicable = evaluateComponent(rustup, @[], proc(kind, target: string): ProbeResult =
      ProbeResult(ran: false, code: 1, output: ""))
    check not notApplicable["checked"].getBool
    check notApplicable["status"].getStr == "NOT_APPLICABLE"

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
    # rust-lane selection: charon/rustup/lean are all checked and must be OK.
    let rustReady = buildPreflightDocumentWith(doc, "linux-x86_64", @["rust-lane"],
      proc(kind, target: string): ProbeResult =
        if kind == "z3": ProbeResult(ran: true, code: 0, output: "Z3 version 4.13.3 - 64 bit")
        elif kind == "charon": ProbeResult(ran: true, code: 0,
          output: "0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)")
        elif kind == "rustup": ProbeResult(ran: true, code: 0,
          output: "nightly-2026-09-17 rustc 1.100.0-nightly (923c95cdf 2026-09-16)")
        elif kind == "lean": ProbeResult(ran: true, code: 0,
          output: "Lean (version 4.33.0, x86_64-unknown-linux-gnu)")
        elif kind == "ldconfig-presence": ProbeResult(ran: true, code: 0,
          output: "libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3")
        else: ProbeResult(ran: true, code: 0, output: "git version 2.43.0"))
    check rustReady["ok"].getBool
    check rustReady["status"].getStr == "READY"
    check rustReady["lanes"].len == 1
    check rustReady["lanes"][0].getStr == "rust-lane"
    for c in rustReady["components"]:
      if c["name"].getStr in ["charon", "rustup", "lean"]:
        check c["checked"].getBool
        check c["status"].getStr == "OK"
    let rustBlocked = buildPreflightDocumentWith(doc, "linux-x86_64", @["rust-lane"],
      proc(kind, target: string): ProbeResult =
        if kind == "z3": ProbeResult(ran: true, code: 0, output: "Z3 version 4.13.3 - 64 bit")
        elif kind == "charon": ProbeResult(ran: true, code: 0,
          output: "0.1.281 (cde1085a08aeb97c333e80cb6bec9155d826924f)")
        elif kind == "rustup": ProbeResult(ran: true, code: 1,
          output: "rustup toolchain nightly-2026-09-17 is missing component rustc-dev")
        elif kind == "lean": ProbeResult(ran: false, code: 1, output: "")
        elif kind == "ldconfig-presence": ProbeResult(ran: true, code: 0,
          output: "libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3")
        else: ProbeResult(ran: true, code: 0, output: "git version 2.43.0"))
    check not rustBlocked["ok"].getBool
    check rustBlocked["status"].getStr == "NOT_READY"
    var blocked: seq[string] = @[]
    for b in rustBlocked["blockers"]:
      blocked.add(b["component"].getStr(""))
    check "charon" in blocked
    check "rustup" in blocked
    check "lean" in blocked
    # Without a lane or execution intent the CONDITIONAL components are
    # NOT_APPLICABLE and never block; the document carries intentLanes=[].
    let noLane = buildPreflightDocumentWith(doc, "linux-x86_64", @[],
      proc(kind, target: string): ProbeResult =
        if kind == "z3": ProbeResult(ran: true, code: 0, output: "Z3 version 4.13.3 - 64 bit")
        elif kind == "ldconfig-presence": ProbeResult(ran: true, code: 0,
          output: "libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3")
        else: ProbeResult(ran: true, code: 0, output: "git version 2.43.0"))
    check noLane["ok"].getBool
    check noLane["intentLanes"].len == 0
    for c in noLane["components"]:
      if c["name"].getStr in ["charon", "rustup", "lean", "nim"]:
        check not c["checked"].getBool
        check c["status"].getStr == "NOT_APPLICABLE"
        check c["ok"].getBool

  test "replay execution intent selects the manifest nim lane (no hardcoded lane id)":
    let doc = loadContract()
    # No stamped replay carrier -> no intent lane.
    check replayIntentLanes(doc, false) == newSeq[string]()
    # Stamped replay carrier -> the lane that selects `nim` (the manifest's own
    # requiredFor graph: counterexample-replay costs 1, claim-v2-replay costs 2).
    check replayIntentLanes(doc, true) == @["counterexample-replay"]
    check laneForComponent(doc, "nim") == "counterexample-replay"

  test "execution intent NOT_READY: replay lane planned but not selected -> NOT_SELECTED blocker":
    let doc = loadContract()
    let ready = buildPreflightDocumentWith(doc, "linux-x86_64", @[],
      proc(kind, target: string): ProbeResult =
        if kind == "z3": ProbeResult(ran: true, code: 0, output: "Z3 version 4.13.3 - 64 bit")
        elif kind == "ldconfig-presence": ProbeResult(ran: true, code: 0,
          output: "libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3")
        else: ProbeResult(ran: true, code: 0, output: "git version 2.43.0"),
      @["counterexample-replay"])
    # z3/git/libpcre3 are satisfied; the intent-required nim is NOT_SELECTED
    # because the selected lanes omit counterexample-replay -> NOT_READY.
    check not ready["ok"].getBool
    check ready["status"].getStr == "NOT_READY"
    check ready["intentLanes"].len == 1
    check ready["intentLanes"][0].getStr == "counterexample-replay"
    var nimBlocker = false
    for b in ready["blockers"]:
      if b["component"].getStr == "nim":
        nimBlocker = true
        check b["status"].getStr == "NOT_SELECTED"
        check b["expectedVersion"].getStr == "2.2.10"
        check "counterexample-replay" in b["reason"].getStr
    check nimBlocker
    for c in ready["components"]:
      if c["name"].getStr == "nim":
        check not c["checked"].getBool
        check not c["ok"].getBool
        check c["status"].getStr == "NOT_SELECTED"

  test "fixture: replay lane selected but Nim absent -> NOT_READY naming nim (expected 2.2.10)":
    let doc = loadContract()
    let docMissing = buildPreflightDocumentWith(doc, "linux-x86_64",
      @["counterexample-replay"],
      proc(kind, target: string): ProbeResult =
        if kind == "z3": ProbeResult(ran: true, code: 0, output: "Z3 version 4.13.3 - 64 bit")
        elif kind == "ldconfig-presence": ProbeResult(ran: true, code: 0,
          output: "libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3")
        elif kind == "nim": ProbeResult(ran: false, code: 1, output: "")
        else: ProbeResult(ran: true, code: 0, output: "git version 2.43.0"),
      @["counterexample-replay"])
    check docMissing["status"].getStr == "NOT_READY"
    check not docMissing["ok"].getBool
    check docMissing["lanes"].len == 1
    check docMissing["lanes"][0].getStr == "counterexample-replay"
    var nimNamed = false
    for b in docMissing["blockers"]:
      if b["component"].getStr == "nim":
        nimNamed = true
        check b["status"].getStr == "BLOCKED"
        check b["expectedVersion"].getStr == "2.2.10"
    check nimNamed
    let why = intentPreflightBlockedReason(docMissing)
    check "nim" in why
    check "2.2.10" in why
    check "counterexample-replay" in why
    check "BLOCKED" in why
    # Wrong Nim version is BLOCKED too (expectedVersion is checked, not presence).
    let docWrong = buildPreflightDocumentWith(doc, "linux-x86_64",
      @["counterexample-replay"],
      proc(kind, target: string): ProbeResult =
        if kind == "z3": ProbeResult(ran: true, code: 0, output: "Z3 version 4.13.3 - 64 bit")
        elif kind == "ldconfig-presence": ProbeResult(ran: true, code: 0,
          output: "libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3")
        elif kind == "nim": ProbeResult(ran: true, code: 0, output: "Nim Compiler Version 2.1.0 [Linux: amd64]")
        else: ProbeResult(ran: true, code: 0, output: "git version 2.43.0"),
      @["counterexample-replay"])
    check docWrong["status"].getStr == "NOT_READY"
    check "nim" in intentPreflightBlockedReason(docWrong)
    # Nim present at the pinned version -> READY, no intent blocker; the other
    # CONDITIONAL components stay NOT_APPLICABLE.
    let docReady = buildPreflightDocumentWith(doc, "linux-x86_64",
      @["counterexample-replay"],
      proc(kind, target: string): ProbeResult =
        if kind == "z3": ProbeResult(ran: true, code: 0, output: "Z3 version 4.13.3 - 64 bit")
        elif kind == "ldconfig-presence": ProbeResult(ran: true, code: 0,
          output: "libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3")
        elif kind == "nim": ProbeResult(ran: true, code: 0, output: "Nim Compiler Version 2.2.10 [Linux: amd64]")
        else: ProbeResult(ran: true, code: 0, output: "git version 2.43.0"),
      @["counterexample-replay"])
    check docReady["status"].getStr == "READY"
    check docReady["ok"].getBool
    check intentPreflightBlockedReason(docReady) == ""
    for c in docReady["components"]:
      if c["name"].getStr == "nim":
        check c["checked"].getBool
        check c["status"].getStr == "OK"
      if c["name"].getStr in ["charon", "rustup", "lean"]:
        check c["status"].getStr == "NOT_APPLICABLE"
    # A non-intent blocker (REQUIRED z3 missing) is not an intent blocker.
    let z3Missing = buildPreflightDocumentWith(doc, "linux-x86_64",
      @["counterexample-replay"],
      proc(kind, target: string): ProbeResult =
        if kind == "ldconfig-presence": ProbeResult(ran: true, code: 0,
          output: "libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3")
        elif kind == "nim": ProbeResult(ran: true, code: 0, output: "Nim Compiler Version 2.2.10 [Linux: amd64]")
        else: ProbeResult(ran: true, code: 0, output: "git version 2.43.0"))
    check not z3Missing["ok"].getBool
    check intentPreflightBlockedReason(z3Missing) == ""

  test "derivation: replay intent lane comes from the contract's requiredFor graph (no hardcoded lane/spec id)":
    let doc = loadContract()
    # nim's lanes: counterexample-replay (cost 1 conditional: nim) vs
    # claim-v2-replay (cost 2: nim + lean) -> deterministic cost/lexicographic rule.
    check laneForComponent(doc, "nim") == "counterexample-replay"
    check replayIntentLanes(doc, false) == newSeq[string]()
    check replayIntentLanes(doc, true) == @["counterexample-replay"]
    # Explicit lane order is preserved; the derived lane is appended once.
    check runPreflightLanes(doc, @["rust-lane"], true) ==
      @["rust-lane", "counterexample-replay"]
    check runPreflightLanes(doc, @["counterexample-replay"], true) ==
      @["counterexample-replay"]
    check runPreflightLanes(doc, @["rust-lane"], false) == @["rust-lane"]
    # Mutating the manifest's requiredFor graph moves the derived lane: the
    # rule is data-driven, not a literal.
    var mutated = loadContract()
    for i in 0 ..< mutated["components"].len:
      if mutated["components"][i]["name"].getStr == "nim":
        mutated["components"][i]["requiredFor"] = %*["claim-v2-replay"]
    check laneForComponent(mutated, "nim") == "claim-v2-replay"
    check replayIntentLanes(mutated, true) == @["claim-v2-replay"]
    # Unknown component -> no lane (caller fails closed).
    check laneForComponent(mutated, "no-such-component") == ""

  test "proposals loader fails closed on missing/malformed documents":
    let base = getTempDir() / ("axiom_rt_props_" & $getCurrentProcessId())
    removeDir(base)
    createDir(base)
    defer: removeDir(base)
    check loadProposalSpecIds(base / "missing.json").isErr
    writeFile(base / "bad.json", "{not json")
    check loadProposalSpecIds(base / "bad.json").isErr
    writeFile(base / "emptyset.json",
      """{"schema_version": 2, "propositions": []}""")
    check loadProposalSpecIds(base / "emptyset.json").isErr
    writeFile(base / "wrongschema.json",
      """{"schema_version": 1, "propositions": [{"id":"p","specId":"S"}]}""")
    check loadProposalSpecIds(base / "wrongschema.json").isErr
    writeFile(base / "mixed.json",
      """{"schema_version": 2, "propositions": [{"id":"p","specId":"S","logic":"L","expression":"E"}]}""")
    check loadProposalSpecIds(base / "mixed.json").isErr
    writeFile(base / "ok.json",
      """{"schema_version": 2, "propositions": [{"id":"p","specId":"S1"},{"id":"q","specId":"S2"},{"id":"r","specId":"S1"}]}""")
    let okIds = loadProposalSpecIds(base / "ok.json")
    check okIds.isOk
    check okIds.get == @["S1", "S2"]

  test "replay-stamping catalog scan reads the committed catalog (replay object only)":
    let root = repoRootConst()
    let replaySpecs = replayStampingSpecIds(root).get()
    check "SPEC-LIBP2P-TICKET-WAIT" in replaySpecs
    check "SPEC-LIBP2P-BV-SLICE" in replaySpecs
    check "JRPC-ERRCLASS" in replaySpecs
    check "SPEC-TOML-D2-AGENT" in replaySpecs
    check "SPEC-LIBP2P-VARINT-RT" notin replaySpecs
    let missing = replayStampingSpecIds(getTempDir() / "no_such_axiom_root")
    check missing.isErr
    check "CATALOG_MISSING" in missing.error

  test "proposals replay intent: replay-stamping spec + Nim missing -> NOT_READY naming nim; non-replay -> NOT_APPLICABLE READY":
    let contract = loadContract()
    let root = repoRootConst()
    let replaySpecs = replayStampingSpecIds(root).get()
    let base = getTempDir() / ("axiom_rt_intent_" & $getCurrentProcessId())
    removeDir(base)
    createDir(base)
    defer: removeDir(base)
    let replayProps = base / "proposals_replay.json"
    writeFile(replayProps, """{
  "schema_version": 2,
  "subject": {"repository": "Archright/nim-libp2p", "commit": "583f2c2e0bb005a82af40eed73d1dbb6ea798227"},
  "agent": {"id": "axiom-preflight-fixture", "version": "1.0.0"},
  "propositions": [
    {"id": "replay-1", "target": "libp2p/protocols/kademlia/protobuf.nim::toBytes",
     "specId": "SPEC-LIBP2P-TICKET-WAIT",
     "source_location": {"file": "libp2p/protocols/kademlia/protobuf.nim", "line": 186},
     "explanation": "fixture: selects the committed replay-stamping catalog spec"}
  ]
}""")
    let plainProps = base / "proposals_no_replay.json"
    writeFile(plainProps, """{
  "schema_version": 2,
  "subject": {"repository": "Archright/nim-libp2p", "commit": "a130a7f32219909bdcda14b7f1e64d0804fc832c"},
  "agent": {"id": "axiom-preflight-fixture", "version": "1.0.0"},
  "propositions": [
    {"id": "plain-1", "target": "libp2p/varint.nim::putUVarint",
     "specId": "SPEC-LIBP2P-VARINT-RT",
     "source_location": {"file": "libp2p/varint.nim", "line": 101},
     "explanation": "fixture: selects a committed catalog spec that does not stamp a replay harness"}
  ]
}""")
    let propIds = loadProposalSpecIds(replayProps).get()
    check propIds == @["SPEC-LIBP2P-TICKET-WAIT"]
    check selectedReplaySpecIds(propIds, replaySpecs) == @["SPEC-LIBP2P-TICKET-WAIT"]
    let replayLanes = runPreflightLanes(contract, @[], true)
    check replayLanes == @["counterexample-replay"]
    let docMissing = buildPreflightDocumentWith(contract, "linux-x86_64", replayLanes,
      proc(kind, target: string): ProbeResult =
        if kind == "z3": ProbeResult(ran: true, code: 0, output: "Z3 version 4.13.3 - 64 bit")
        elif kind == "ldconfig-presence": ProbeResult(ran: true, code: 0,
          output: "libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3")
        elif kind == "nim": ProbeResult(ran: false, code: 1, output: "")
        else: ProbeResult(ran: true, code: 0, output: "git version 2.43.0"),
      @["counterexample-replay"])
    check not docMissing["ok"].getBool
    check docMissing["status"].getStr == "NOT_READY"
    var nimBlocked = false
    for c in docMissing["components"]:
      case c["name"].getStr
      of "nim":
        check c["checked"].getBool
        check not c["ok"].getBool
        check c["status"].getStr == "BLOCKED"
        check c["expectedVersion"].getStr == "2.2.10"
        nimBlocked = true
      of "lean", "charon", "rustup":
        check not c["checked"].getBool
        check c["ok"].getBool
        check c["status"].getStr == "NOT_APPLICABLE"
      else: discard
    check nimBlocked
    var blockerNamed = false
    for b in docMissing["blockers"]:
      if b["component"].getStr == "nim":
        blockerNamed = true
        check b["status"].getStr == "BLOCKED"
        check b["expectedVersion"].getStr == "2.2.10"
    check blockerNamed
    # Inverse: non-replay spec -> no intent lane, nim NOT_APPLICABLE (honest
    # skip, ok=true), READY, no blockers.
    let plainIds = loadProposalSpecIds(plainProps).get()
    check plainIds == @["SPEC-LIBP2P-VARINT-RT"]
    check selectedReplaySpecIds(plainIds, replaySpecs).len == 0
    let plainLanes = runPreflightLanes(contract, @[], false)
    check plainLanes.len == 0
    let docPlain = buildPreflightDocumentWith(contract, "linux-x86_64", plainLanes,
      proc(kind, target: string): ProbeResult =
        if kind == "z3": ProbeResult(ran: true, code: 0, output: "Z3 version 4.13.3 - 64 bit")
        elif kind == "ldconfig-presence": ProbeResult(ran: true, code: 0,
          output: "libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3")
        else: ProbeResult(ran: true, code: 0, output: "git version 2.43.0"))
    check docPlain["ok"].getBool
    check docPlain["status"].getStr == "READY"
    check docPlain["blockers"].len == 0
    for c in docPlain["components"]:
      if c["name"].getStr == "nim":
        check not c["checked"].getBool
        check c["ok"].getBool
        check c["status"].getStr == "NOT_APPLICABLE"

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

  test "--preflight --lane rust-lane measures charon/rustup/lean and fails closed on identity/component":
    let base = getTempDir() / ("axiom_rt_rust_" & $getCurrentProcessId())
    removeDir(base)
    createDir(base / "home")
    defer: removeDir(base)
    proc writeExe(path, body: string) =
      writeFile(path, body)
      setFilePermissions(path, {fpUserRead, fpUserWrite, fpUserExec})
    writeExe(base / "z3", "#!/bin/sh\necho 'Z3 version 4.13.3 - 64 bit'\n")
    writeExe(base / "git", "#!/bin/sh\necho 'git version 2.43.0'\n")
    writeExe(base / "ldconfig",
      "#!/bin/sh\necho 'libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3'\n")
    writeExe(base / "lake",
      "#!/bin/sh\necho 'Lean (version 4.33.0, x86_64-unknown-linux-gnu)'\n")
    let pinned = "0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)"
    let fakeCharon = base / "charon"
    writeExe(fakeCharon, "#!/bin/sh\nif [ \"$1\" = \"version\" ]; then echo '" &
      pinned & "'; exit 0; fi\nexit 2\n")
    writeExe(base / "charon-driver", "#!/bin/sh\nexit 0\n")
    let goodRustup = "#!/bin/sh\n" &
      "if [ \"$1\" = \"toolchain\" ] && [ \"$2\" = \"list\" ]; then\n" &
      "  echo 'nightly-2026-09-17-x86_64-unknown-linux-gnu (default)'\n  exit 0\nfi\n" &
      "if [ \"$1\" = \"component\" ]; then\n" &
      "  echo 'rustc-dev-x86_64-unknown-linux-gnu'\n" &
      "  echo 'llvm-tools-x86_64-unknown-linux-gnu'\n" &
      "  echo 'rust-src'\n  exit 0\nfi\n" &
      "if [ \"$1\" = \"run\" ]; then\n" &
      "  echo 'rustc 1.100.0-nightly (923c95cdf 2026-09-16)'\n  exit 0\nfi\n" &
      "exit 1\n"
    writeExe(base / "rustup", goodRustup)
    let baseEnv = @[("PATH", base), ("HOME", base / "home"),
                    ("AXIOM_CHARON_BIN", fakeCharon), ("AXIOM_Z3_PATH", "")]
    let r = runAx(@["version", "--preflight", "--json", "--lane", "rust-lane"], baseEnv)
    check r.code == 0
    let doc = parseJson(r.output)
    check doc["ok"].getBool
    check doc["status"].getStr == "READY"
    check doc["lanes"].len == 1
    check doc["lanes"][0].getStr == "rust-lane"
    var charonStatus, rustupStatus, leanStatus = ""
    for c in doc["components"]:
      case c["name"].getStr
      of "charon": charonStatus = c["status"].getStr
      of "rustup": rustupStatus = c["status"].getStr
      of "lean": leanStatus = c["status"].getStr
      else: discard
    check charonStatus == "OK"
    check rustupStatus == "OK"
    check leanStatus == "OK"
    # A symlinked charon resolves charon-driver next to the real binary.
    createDir(base / "charon-real" / "bin")
    writeExe(base / "charon-real" / "bin" / "charon",
      "#!/bin/sh\nif [ \"$1\" = \"version\" ]; then echo '" & pinned &
      "'; exit 0; fi\nexit 2\n")
    writeExe(base / "charon-real" / "bin" / "charon-driver", "#!/bin/sh\nexit 0\n")
    createSymlink(base / "charon-real" / "bin" / "charon", base / "charon-link")
    let symRes = runAx(@["version", "--preflight", "--json", "--lane", "rust-lane"],
      baseEnv & @[("AXIOM_CHARON_BIN", base / "charon-link")])
    check symRes.code == 0
    let symDoc = parseJson(symRes.output)
    var symCharon = ""
    for c in symDoc["components"]:
      if c["name"].getStr == "charon": symCharon = c["status"].getStr
    check symCharon == "OK"
    # Wrong-commit charon identity must fail closed (exact-line, not substring).
    writeExe(fakeCharon,
      "#!/bin/sh\necho '0.1.281 (cde1085a08aeb97c333e80cb6bec9155d826924f)'\n")
    let wrong = runAx(@["version", "--preflight", "--json", "--lane", "rust-lane"], baseEnv)
    check wrong.code == 3
    let wrongDoc = parseJson(wrong.output)
    check not wrongDoc["ok"].getBool
    var wrongCharon = ""
    var wrongBlocker = false
    for c in wrongDoc["components"]:
      if c["name"].getStr == "charon": wrongCharon = c["status"].getStr
    for b in wrongDoc["blockers"]:
      if b["component"].getStr == "charon": wrongBlocker = true
    check wrongCharon == "BLOCKED"
    check wrongBlocker
    # Missing sibling charon-driver must fail closed even with the right pin.
    writeExe(fakeCharon, "#!/bin/sh\nif [ \"$1\" = \"version\" ]; then echo '" &
      pinned & "'; exit 0; fi\nexit 2\n")
    removeFile(base / "charon-driver")
    let noDriver = runAx(@["version", "--preflight", "--json", "--lane", "rust-lane"], baseEnv)
    check noDriver.code == 3
    let noDriverDoc = parseJson(noDriver.output)
    var noDriverCharon = ""
    for c in noDriverDoc["components"]:
      if c["name"].getStr == "charon": noDriverCharon = c["status"].getStr
    check noDriverCharon == "BLOCKED"
    writeExe(base / "charon-driver", "#!/bin/sh\nexit 0\n")
    # Missing rustc-dev component must fail closed with a rustup blocker.
    writeExe(base / "rustup", "#!/bin/sh\n" &
      "if [ \"$1\" = \"toolchain\" ] && [ \"$2\" = \"list\" ]; then\n" &
      "  echo 'nightly-2026-09-17-x86_64-unknown-linux-gnu (default)'\n  exit 0\nfi\n" &
      "if [ \"$1\" = \"component\" ]; then\n" &
      "  echo 'llvm-tools-x86_64-unknown-linux-gnu'\n  echo 'rust-src'\n  exit 0\nfi\n" &
      "if [ \"$1\" = \"run\" ]; then\n" &
      "  echo 'rustc 1.100.0-nightly (923c95cdf 2026-09-16)'\n  exit 0\nfi\n" &
      "exit 1\n")
    let noComp = runAx(@["version", "--preflight", "--json", "--lane", "rust-lane"], baseEnv)
    check noComp.code == 3
    let noCompDoc = parseJson(noComp.output)
    var noCompRustup = ""
    var noCompBlocker = false
    for c in noCompDoc["components"]:
      if c["name"].getStr == "rustup": noCompRustup = c["status"].getStr
    for b in noCompDoc["blockers"]:
      if b["component"].getStr == "rustup": noCompBlocker = true
    check noCompRustup == "BLOCKED"
    check noCompBlocker
    # No lane: REQUIRED only; charon/rustup/lean/nim stay NOT_APPLICABLE (non-replay runs unaffected).
    writeExe(base / "rustup", goodRustup)
    let noLane = runAx(@["version", "--preflight", "--json"], baseEnv)
    check noLane.code == 0
    let noLaneDoc = parseJson(noLane.output)
    check noLaneDoc["ok"].getBool
    check noLaneDoc["lanes"].len == 0
    check noLaneDoc["intentLanes"].len == 0
    for c in noLaneDoc["components"]:
      if c["name"].getStr in ["charon", "rustup", "lean", "nim"]:
        check not c["checked"].getBool
        check c["status"].getStr == "NOT_APPLICABLE"

  test "--preflight with fake PATH: counterexample-replay reaches READY when Nim 2.2.10 is present":
    let base = getTempDir() / ("axiom_rt_replay_ready_" & $getCurrentProcessId())
    removeDir(base)
    createDir(base)
    defer: removeDir(base)
    proc writeExe(path, body: string) =
      writeFile(path, body)
      setFilePermissions(path, {fpUserRead, fpUserWrite, fpUserExec})
    writeExe(base / "z3", "#!/bin/sh\necho 'Z3 version 4.13.3 - 64 bit'\n")
    writeExe(base / "git", "#!/bin/sh\necho 'git version 2.43.0'\n")
    writeExe(base / "ldconfig",
      "#!/bin/sh\necho 'libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3'\n")
    writeExe(base / "nim",
      "#!/bin/sh\necho 'Nim Compiler Version 2.2.10 [Linux: amd64]'\n")
    let r = runAx(@["version", "--preflight", "--json", "--lane", "counterexample-replay"],
      @[("PATH", base)])
    check r.code == 0
    let doc = parseJson(r.output)
    check doc["ok"].getBool
    check doc["status"].getStr == "READY"
    check doc["lanes"].len == 1
    check doc["lanes"][0].getStr == "counterexample-replay"
    var nimStatus, nimObserved, leanStatus = ""
    for c in doc["components"]:
      if c["name"].getStr == "nim":
        nimStatus = c["status"].getStr
        nimObserved = c["observed"].getStr
      if c["name"].getStr == "lean": leanStatus = c["status"].getStr
    check nimStatus == "OK"
    check "2.2.10" in nimObserved
    check leanStatus == "NOT_APPLICABLE"
    # A wrong Nim version fails closed with a named nim blocker.
    writeExe(base / "nim",
      "#!/bin/sh\necho 'Nim Compiler Version 2.1.0 [Linux: amd64]'\n")
    let wrong = runAx(@["version", "--preflight", "--json", "--lane", "counterexample-replay"],
      @[("PATH", base)])
    check wrong.code == 3
    let wrongDoc = parseJson(wrong.output)
    check wrongDoc["status"].getStr == "NOT_READY"
    var wrongNim = false
    for b in wrongDoc["blockers"]:
      if b["component"].getStr == "nim":
        wrongNim = true
        check b["expectedVersion"].getStr == "2.2.10"
    check wrongNim

  test "--preflight --proposals replay-stamping spec selects nim (missing -> NOT_READY + nim blocker; inverse -> NOT_APPLICABLE + READY)":
    let base = getTempDir() / ("axiom_rt_proposals_" & $getCurrentProcessId())
    removeDir(base)
    createDir(base)
    defer: removeDir(base)
    proc writeExe(path, body: string) =
      writeFile(path, body)
      setFilePermissions(path, {fpUserRead, fpUserWrite, fpUserExec})
    writeExe(base / "z3", "#!/bin/sh\necho 'Z3 version 4.13.3 - 64 bit'\n")
    writeExe(base / "git", "#!/bin/sh\necho 'git version 2.43.0'\n")
    writeExe(base / "ldconfig",
      "#!/bin/sh\necho 'libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3'\n")
    let replayProps = base / "proposals_replay.json"
    writeFile(replayProps, """{
  "schema_version": 2,
  "subject": {"repository": "Archright/nim-libp2p", "commit": "583f2c2e0bb005a82af40eed73d1dbb6ea798227"},
  "agent": {"id": "axiom-preflight-fixture", "version": "1.0.0"},
  "propositions": [
    {"id": "replay-1", "target": "libp2p/protocols/kademlia/protobuf.nim::toBytes",
     "specId": "SPEC-LIBP2P-TICKET-WAIT",
     "source_location": {"file": "libp2p/protocols/kademlia/protobuf.nim", "line": 186},
     "explanation": "fixture: selects the committed replay-stamping catalog spec"}
  ]
}""")
    let plainProps = base / "proposals_no_replay.json"
    writeFile(plainProps, """{
  "schema_version": 2,
  "subject": {"repository": "Archright/nim-libp2p", "commit": "a130a7f32219909bdcda14b7f1e64d0804fc832c"},
  "agent": {"id": "axiom-preflight-fixture", "version": "1.0.0"},
  "propositions": [
    {"id": "plain-1", "target": "libp2p/varint.nim::putUVarint",
     "specId": "SPEC-LIBP2P-VARINT-RT",
     "source_location": {"file": "libp2p/varint.nim", "line": 101},
     "explanation": "fixture: selects a committed catalog spec that does not stamp a replay harness"}
  ]
}""")
    let env = @[("PATH", base), ("HOME", base)]
    # Replay-stamping spec selected, Nim absent -> NOT_READY with nim blocker.
    let replay = runAx(@["version", "--preflight", "--json",
      "--proposals", replayProps], env)
    check replay.code == 3
    let replayDoc = parseJson(replay.output)
    check replayDoc["schemaVersion"].getStr == preflightSchema
    check not replayDoc["ok"].getBool
    check replayDoc["status"].getStr == "NOT_READY"
    check replayDoc["lanes"].len == 1
    check replayDoc["lanes"][0].getStr == "counterexample-replay"
    check replayDoc["intentLanes"].len == 1
    check replayDoc["intentLanes"][0].getStr == "counterexample-replay"
    var nimChecked = false
    var nimBlocked = false
    for c in replayDoc["components"]:
      case c["name"].getStr
      of "nim":
        nimChecked = c["checked"].getBool
        nimBlocked = c["status"].getStr == "BLOCKED" and not c["ok"].getBool
        check c["expectedVersion"].getStr == "2.2.10"
      of "lean", "charon", "rustup":
        check not c["checked"].getBool
        check c["ok"].getBool
        check c["status"].getStr == "NOT_APPLICABLE"
      else: discard
    check nimChecked
    check nimBlocked
    var replayBlocker = false
    for b in replayDoc["blockers"]:
      if b["component"].getStr == "nim":
        replayBlocker = true
        check b["status"].getStr == "BLOCKED"
        check b["expectedVersion"].getStr == "2.2.10"
        check "nim" in b["reason"].getStr
    check replayBlocker
    # Determinism: identical inputs -> identical preflight JSON.
    let replayAgain = runAx(@["version", "--preflight", "--json",
      "--proposals", replayProps], env)
    check replayAgain.code == replay.code
    check replayAgain.output == replay.output
    # Replay intent with Nim 2.2.10 present -> READY, nim checked/OK.
    writeExe(base / "nim",
      "#!/bin/sh\necho 'Nim Compiler Version 2.2.10 [Linux: amd64]'\n")
    let ready = runAx(@["version", "--preflight", "--json",
      "--proposals", replayProps], env)
    check ready.code == 0
    let readyDoc = parseJson(ready.output)
    check readyDoc["ok"].getBool
    check readyDoc["status"].getStr == "READY"
    for c in readyDoc["components"]:
      if c["name"].getStr == "nim":
        check c["checked"].getBool
        check c["ok"].getBool
        check c["status"].getStr == "OK"
        check "2.2.10" in c["observed"].getStr
    check readyDoc["blockers"].len == 0
    # Inverse: non-replay spec selected -> nim NOT_APPLICABLE (honest skip,
    # never blocking), READY, no derived lane.
    removeFile(base / "nim")
    let inverse = runAx(@["version", "--preflight", "--json",
      "--proposals", plainProps], env)
    check inverse.code == 0
    let inverseDoc = parseJson(inverse.output)
    check inverseDoc["ok"].getBool
    check inverseDoc["status"].getStr == "READY"
    check inverseDoc["lanes"].len == 0
    check inverseDoc["intentLanes"].len == 0
    for c in inverseDoc["components"]:
      if c["name"].getStr == "nim":
        check not c["checked"].getBool
        check c["ok"].getBool
        check c["status"].getStr == "NOT_APPLICABLE"
    check inverseDoc["blockers"].len == 0
    # Text surface names the missing nim blocker.
    let replayText = runAx(@["version", "--preflight",
      "--proposals", replayProps], env)
    check replayText.code == 3
    check "nim [CONDITIONAL]: BLOCKED" in replayText.output
    check "BLOCKER nim:" in replayText.output

  test "--preflight --proposals resolves replay intent from the catalog under AXIOM_ROOT (no hardcoded spec id)":
    let base = getTempDir() / ("axiom_rt_catalog_" & $getCurrentProcessId())
    removeDir(base)
    createDir(base / "config" / "runtime")
    createDir(base / "config" / "spec")
    defer: removeDir(base)
    proc writeExe(path, body: string) =
      writeFile(path, body)
      setFilePermissions(path, {fpUserRead, fpUserWrite, fpUserExec})
    copyFile(repoRootConst() / "config" / "runtime" / "axiom.runtime-contract.json",
      base / "config" / "runtime" / "axiom.runtime-contract.json")
    writeFile(base / "config" / "spec" / "fixture_replay.json", """{
  "specId": "SPEC-FIXTURE-RUNTIME-REPLAY",
  "replay": {"templateId": "fixture-replay-v1"}
}""")
    writeFile(base / "config" / "spec" / "fixture_plain.json", """{
  "specId": "SPEC-FIXTURE-RUNTIME-PLAIN"
}""")
    writeFile(base / "proposals_replay.json", """{
  "schema_version": 2,
  "subject": {"repository": "fixture/subject", "commit": "1111111111111111111111111111111111111111"},
  "agent": {"id": "fixture-agent", "version": "0.1.0"},
  "propositions": [
    {"id": "p1", "target": "fixture/module.nim::target", "specId": "SPEC-FIXTURE-RUNTIME-REPLAY"}
  ]
}""")
    writeFile(base / "proposals_plain.json", """{
  "schema_version": 2,
  "subject": {"repository": "fixture/subject", "commit": "1111111111111111111111111111111111111111"},
  "agent": {"id": "fixture-agent", "version": "0.1.0"},
  "propositions": [
    {"id": "p1", "target": "fixture/module.nim::target", "specId": "SPEC-FIXTURE-RUNTIME-PLAIN"}
  ]
}""")
    writeExe(base / "z3", "#!/bin/sh\necho 'Z3 version 4.13.3 - 64 bit'\n")
    writeExe(base / "git", "#!/bin/sh\necho 'git version 2.43.0'\n")
    writeExe(base / "ldconfig",
      "#!/bin/sh\necho 'libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3'\n")
    let env = @[("PATH", base), ("HOME", base), ("AXIOM_ROOT", base)]
    let replay = runAx(@["version", "--preflight", "--json",
      "--proposals", base / "proposals_replay.json"], env)
    check replay.code == 3
    let replayDoc = parseJson(replay.output)
    check not replayDoc["ok"].getBool
    check replayDoc["lanes"].len == 1
    check replayDoc["lanes"][0].getStr == "counterexample-replay"
    var nimBlocker = false
    for b in replayDoc["blockers"]:
      if b["component"].getStr == "nim": nimBlocker = true
    check nimBlocker
    let plain = runAx(@["version", "--preflight", "--json",
      "--proposals", base / "proposals_plain.json"], env)
    check plain.code == 0
    let plainDoc = parseJson(plain.output)
    check plainDoc["ok"].getBool
    for c in plainDoc["components"]:
      if c["name"].getStr == "nim":
        check c["status"].getStr == "NOT_APPLICABLE"
        check c["ok"].getBool

  test "--preflight --project resolves the persisted run proposals document ($AXIOM_STATE_DIR/proposals/document.json)":
    let base = getTempDir() / ("axiom_rt_project_" & $getCurrentProcessId())
    removeDir(base)
    createDir(base / "project")
    createDir(base / "state" / "proposals")
    createDir(base / "bin")
    defer: removeDir(base)
    proc writeExe(path, body: string) =
      writeFile(path, body)
      setFilePermissions(path, {fpUserRead, fpUserWrite, fpUserExec})
    writeExe(base / "bin" / "z3", "#!/bin/sh\necho 'Z3 version 4.13.3 - 64 bit'\n")
    writeExe(base / "bin" / "git", "#!/bin/sh\necho 'git version 2.43.0'\n")
    writeExe(base / "bin" / "ldconfig",
      "#!/bin/sh\necho 'libpcre.so.3 (libc6,x86-64) => /lib/x86_64-linux-gnu/libpcre.so.3'\n")
    writeFile(base / "state" / "proposals" / "document.json", """{
  "schema_version": 2,
  "subject": {"repository": "Archright/nim-libp2p", "commit": "583f2c2e0bb005a82af40eed73d1dbb6ea798227"},
  "agent": {"id": "axiom-preflight-fixture", "version": "1.0.0"},
  "propositions": [
    {"id": "replay-1", "target": "libp2p/protocols/kademlia/protobuf.nim::toBytes",
     "specId": "SPEC-LIBP2P-TICKET-WAIT",
     "source_location": {"file": "libp2p/protocols/kademlia/protobuf.nim", "line": 186},
     "explanation": "fixture: selects the committed replay-stamping catalog spec"}
  ]
}""")
    let r = runAx(@["version", "--preflight", "--json",
      "--project", base / "project"],
      @[("PATH", base / "bin"), ("HOME", base), ("AXIOM_STATE_DIR", base / "state")])
    check r.code == 3
    let doc = parseJson(r.output)
    check not doc["ok"].getBool
    check doc["lanes"].len == 1
    check doc["lanes"][0].getStr == "counterexample-replay"
    var nimBlocker = false
    for b in doc["blockers"]:
      if b["component"].getStr == "nim": nimBlocker = true
    check nimBlocker
    # --project with no discoverable proposals fails closed.
    let noProps = runAx(@["version", "--preflight", "--json",
      "--project", base / "project"],
      @[("PATH", base / "bin"), ("HOME", base), ("AXIOM_STATE_DIR", "")])
    check noProps.code == 3
    check "PROPOSALS_MISSING" in noProps.output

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
