## test_setup_toolchain_a_nimble_closure.nim — #692 A-layer closure contract.
##
## Subject: .github/actions/setup-axiom-toolchain/action.yml, executed verbatim
## from the action body. The A-layer exact hit is reusable only when the
## restored ~/.nimble contains every non-compiler package directory required by
## nimble.lock. A matching .axiom-lock-stamp is a materialization witness, not
## closure proof: a partial cache can carry the stamp. This suite pins:
##
##   1. the closure step runs before A_VERIFY and A_VERIFY is gated on its
##      lock-complete output (no A_VERIFY: OK on a partial closure);
##   2. a complete lock/package set yields lock-complete=true;
##   3. a missing package yields lock-complete=false, discards the A payload,
##      and names the missing package;
##   4. the save guard re-checks the package dirs, not the stamp alone;
##   5. the test-only key-namespace input and top-level a-key output exist;
##   6. a missing lock or pkgs2 directory fails closed.
##
## Fixtures live only in temporary directories; the working tree is not touched.

import std/[json, os, osproc, strutils, strtabs, unittest]

const
  ActionYml = ".github/actions/setup-axiom-toolchain/action.yml"
  LockJson = """{
  "version": 2,
  "packages": {
    "nim": {"version": "2.2.10"},
    "checksums": {"version": "0.2.2"},
    "fusion": {"version": "1.2"}
  },
  "tasks": {}
}
"""

proc repoRoot(): string =
  result = absolutePath(currentSourcePath())
  for _ in 0 ..< 3:
    result = result.parentDir()

proc stepBody(actionPath, namePrefix: string; tag: string): string =
  let py = getTempDir() / ("extract_a_closure_" & tag & ".py")
  writeFile(py, "import sys, yaml\n" &
    "sys.stdout.reconfigure(encoding='utf-8')\n" &
    "d = yaml.safe_load(open(sys.argv[1], encoding='utf-8'))\n" &
    "print(next(s['run'] for s in d['runs']['steps'] if s['name'].startswith(sys.argv[2])))\n")
  let (outp, code) = execCmdEx("python3 " & quoteShell(py) & " " &
    quoteShell(actionPath) & " " & quoteShell(namePrefix))
  removeFile(py)
  doAssert code == 0, "step extraction failed (" & namePrefix & "): " & outp
  result = outp.strip(trailing = true, leading = false)

proc stepBlock(src, nameSubstring: string): string =
  var cur: seq[string]
  for line in src.splitLines():
    if line.startsWith("    - name:"):
      if cur.len > 0 and nameSubstring in cur[0]:
        return cur.join("\n")
      cur = @[line]
    elif cur.len > 0:
      cur.add line
  if cur.len > 0 and nameSubstring in cur[0]:
    result = cur.join("\n")

proc stepIf(stepText: string): string =
  for line in stepText.splitLines():
    let t = line.strip()
    if t.startsWith("if:"):
      return t[3 .. ^1].strip()
  ""

proc sectionBlock(src, section, name: string): string =
  let lines = src.splitLines()
  var i = -1
  for k, line in lines:
    if line == section & ":":
      i = k
      break
  if i < 0: return ""
  inc i
  var cur: seq[string]
  var found = false
  while i < len(lines):
    let line = lines[i]
    if line.len > 0 and not line.startsWith(" "):
      break
    if line.startsWith("  ") and not line.startsWith("   ") and line.endsWith(":"):
      if found: break
      if line.strip() == name & ":":
        found = true
    if found: cur.add line
    inc i
  cur.join("\n")

proc shellPath(p: string): string =
  result = p.replace('\\', '/')
  when defined(windows):
    if result.len >= 2 and result[1] == ':':
      result = "/mnt/" & toLowerAscii($result[0]) & result[2 .. ^1]

proc runStep(body, workdir, home, runnerTemp, tag: string): tuple[outp: string, code: int, ghOut: string] =
  let ghOutPath = getTempDir() / ("a_closure_gh_" & tag)
  writeFile(ghOutPath, "")
  let script = getTempDir() / ("a_closure_step_" & tag & ".sh")
  writeFile(script,
    "export HOME=" & quoteShell(shellPath(home)) & "\n" &
    "export RUNNER_TEMP=" & quoteShell(shellPath(runnerTemp)) & "\n" &
    "export GITHUB_OUTPUT=" & quoteShell(shellPath(ghOutPath)) & "\n" &
    body)
  let cmdEnv = newStringTable(modeCaseInsensitive)
  for k, v in envPairs():
    if k notin ["HOME", "RUNNER_TEMP", "GITHUB_OUTPUT"]:
      cmdEnv[k] = v
  cmdEnv["HOME"] = shellPath(home)
  cmdEnv["RUNNER_TEMP"] = shellPath(runnerTemp)
  cmdEnv["GITHUB_OUTPUT"] = shellPath(ghOutPath)
  let cmd = "bash -c " & quoteShell(
    "cd " & quoteShell(shellPath(workdir)) & " && bash " &
    quoteShell(shellPath(script)))
  let (outp, code) = execCmdEx(cmd,
    options = {poUsePath, poStdErrToStdOut}, env = cmdEnv)
  result.outp = outp
  result.code = code
  result.ghOut = readFile(ghOutPath)
  removeFile(script)
  removeFile(ghOutPath)

proc ghOutputValue(ghOut, key: string): string =
  for line in ghOut.splitLines():
    if line.startsWith(key & "="):
      return line[(key.len+1) .. ^1]

proc lockSha(root: string): string =
  let cmd = "python3 -c \"import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())\" " &
    quoteShell(root / "nimble.lock")
  let (outp, code) = execCmdEx(cmd)
  doAssert code == 0, outp
  result = outp.splitWhitespace()[0]

type
  Fixture = object
    root, home, runnerTemp: string

proc makeFixture(tag: string): Fixture =
  result.root = getTempDir() / ("a_nimble_fixture_" & tag)
  if dirExists(result.root):
    removeDir(result.root)
  result.home = result.root / "home"
  result.runnerTemp = result.root / "runner-temp"
  createDir(result.root)
  createDir(result.home / ".nimble" / "pkgs2")
  createDir(result.home / ".choosenim")
  createDir(result.home / ".elan" / "bin")
  createDir(result.home / ".local" / "bin")
  createDir(result.runnerTemp)
  writeFile(result.root / "nimble.lock", LockJson)

proc addPkg(f: Fixture; name, version: string) =
  createDir(f.home / ".nimble" / "pkgs2" / (name & "-" & version & "-" & repeat('a', 40)))

proc writeStamp(f: Fixture) =
  writeFile(f.home / ".nimble" / "pkgs2" / ".axiom-lock-stamp", lockSha(f.root))

proc closureBody(): string =
  stepBody(repoRoot() / ActionYml, "A-layer Nimble lock closure", "closure")
    .replace("${{ inputs.provision-scope }}", "full")

proc saveGuardBody(): string =
  stepBody(repoRoot() / ActionYml, "A-layer lock-completeness check", "save")

suite "A-layer Nimble lock closure: wiring":

  test "closure step precedes A_VERIFY and gates its OK":
    let src = readFile(repoRoot() / ActionYml)
    let closure = stepBlock(src, "A-layer Nimble lock closure")
    let verify = stepBlock(src, "A-layer fingerprint verify")
    check closure.len > 0
    check verify.len > 0
    check src.find("A-layer Nimble lock closure") <
      src.find("A-layer fingerprint verify")
    let cond = stepIf(verify)
    check "steps.a-nimble.outputs.lock-complete == 'true'" in cond
    check "provision-scope == 'runtime'" in cond
    check "python3" in closure
    check "pkgs2" in closure
    check "nimble.lock" in closure

  test "test-only namespace and a-key output are exposed":
    let src = readFile(repoRoot() / ActionYml)
    let ns = sectionBlock(src, "inputs", "key-namespace")
    check ns.len > 0
    check "default: ''" in ns
    check "TEST-ONLY" in ns
    let keygen = stepBlock(src, "Compute A/B cache identities")
    check "key_namespace" in keygen
    check "key-namespace must match" in keygen
    let aKeyOut = sectionBlock(src, "outputs", "a-key")
    check aKeyOut.len > 0
    check "steps.keygen.outputs.a-key" in aKeyOut
    let prefix = sectionBlock(src, "outputs", "b-prefix")
    check prefix.len > 0
    check "steps.keygen.outputs.b-prefix" in prefix

  test "save authority consumes the direct closure output":
    let src = readFile(repoRoot() / ActionYml)
    let auth = stepBlock(src, "A-layer save authority")
    check "steps.a-complete.outputs.lock-complete" in auth
    let install = stepBlock(src, "Install project Nim dependencies")
    check "steps.a-verify.outputs.a-verify-ok" in stepIf(install)

suite "A-layer Nimble lock closure: behavior":

  test "complete closure yields lock-complete=true":
    let f = makeFixture("complete")
    defer: removeDir(f.root)
    f.addPkg("checksums", "0.2.2")
    f.addPkg("fusion", "1.2")
    let r = runStep(closureBody(), f.root, f.home, f.runnerTemp, "complete")
    check r.code == 0
    check ghOutputValue(r.ghOut, "lock-complete") == "true"
    check "AXIOM_CACHE_A_NIMBLE: OK" in r.outp
    check dirExists(f.home / ".nimble")

  test "missing fusion package yields false, discards A, and names the gap":
    let f = makeFixture("missing")
    defer: removeDir(f.root)
    f.addPkg("checksums", "0.2.2")
    let r = runStep(closureBody(), f.root, f.home, f.runnerTemp, "missing")
    check r.code == 0
    check ghOutputValue(r.ghOut, "lock-complete") == "false"
    check "AXIOM_CACHE_A_NIMBLE: FAIL" in r.outp
    check "AXIOM_CACHE_A_VERIFY: FAIL" in r.outp
    check "fusion-1.2" in r.outp
    check "AXIOM_CACHE_A_NIMBLE: DISCARDED" in r.outp
    check not dirExists(f.home / ".nimble")

  test "missing lock fails closed":
    let f = makeFixture("no-lock")
    defer: removeDir(f.root)
    removeFile(f.root / "nimble.lock")
    let r = runStep(closureBody(), f.root, f.home, f.runnerTemp, "no-lock")
    check r.code == 0
    check ghOutputValue(r.ghOut, "lock-complete") == "false"
    check "nimble.lock missing" in r.outp

  test "save guard rejects stamp-only closure":
    let f = makeFixture("save-stamp-only")
    defer: removeDir(f.root)
    f.addPkg("checksums", "0.2.2")
    f.writeStamp()
    let r = runStep(saveGuardBody(), f.root, f.home, f.runnerTemp, "save-stamp-only")
    check r.code == 0
    check ghOutputValue(r.ghOut, "lock-complete") == "false"
    check "fusion-1.2" in r.outp

  test "save guard accepts stamp plus complete package closure":
    let f = makeFixture("save-complete")
    defer: removeDir(f.root)
    f.addPkg("checksums", "0.2.2")
    f.addPkg("fusion", "1.2")
    f.writeStamp()
    let r = runStep(saveGuardBody(), f.root, f.home, f.runnerTemp, "save-complete")
    check r.code == 0
    check ghOutputValue(r.ghOut, "lock-complete") == "true"
    check "lock-complete" in r.outp

proc callerSetupScope(job: string): string =
  ## Read the setup-axiom-toolchain `with:` scope inputs for one job in
  ## runner-pool-acceptance.yml (parsed YAML, no brittle line matching).
  let py = getTempDir() / "probe_setup_caller_scope.py"
  writeFile(py, "import sys, yaml\n" &
    "d = yaml.safe_load(open(sys.argv[1], encoding='utf-8'))\n" &
    "for s in d['jobs'][sys.argv[2]].get('steps', []):\n" &
    "    if '.github/actions/setup-axiom-toolchain' in str(s.get('uses', '')):\n" &
    "        w = s.get('with', {}) or {}\n" &
    "        print(str(w.get('provision-scope', '<default>')), str(w.get('skip-nimble-install', '<default>')))\n" &
    "        break\n")
  let (outp, code) = execCmdEx("python3 " & quoteShell(py) & " " &
    quoteShell(repoRoot() / ".github/workflows/runner-pool-acceptance.yml") & " " &
    quoteShell(job))
  removeFile(py)
  doAssert code == 0, "caller scope probe failed (" & job & "): " & outp
  outp.strip()

proc installStepBody(skipValue: string): string =
  stepBody(repoRoot() / ActionYml, "Install project Nim dependencies", "install")
    .replace("${{ inputs.skip-nimble-install }}", skipValue)

proc writeFakeNimble(f: Fixture): tuple[binDir, logPath: string] =
  let binDir = f.root / "fakebin"
  createDir(binDir)
  let logPath = f.root / "nimble.log"
  writeFile(logPath, "")
  let p = binDir / "nimble"
  writeFile(p, "#!/usr/bin/env bash\n" &
    "set -euo pipefail\n" &
    "printf '%s\\n' \"$*\" >> " & quoteShell(shellPath(logPath)) & "\n" &
    "mkdir -p \"$HOME/.nimble/pkgs2/checksums-0.2.2-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n" &
    "mkdir -p \"$HOME/.nimble/pkgs2/fusion-1.2-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n")
  let (_, chmodCode) = execCmdEx("chmod +x " & quoteShell(p))
  doAssert chmodCode == 0, "chmod fake nimble failed"
  result = (binDir, logPath)

suite "nim-scope deferred deps (skip-nimble-install=true + provision-scope=nim)":

  test "install condition admits nim scope and runs before the nim verification stamp":
    let src = readFile(repoRoot() / ActionYml)
    let install = stepBlock(src, "Install project Nim dependencies")
    check "(inputs.skip-nimble-install != 'true' || inputs.provision-scope == 'nim')" in stepIf(install)
    check src.find("Install project Nim dependencies") <
      src.find("Nim-scope verification stamp")

  test "install step materializes depsOnly (no project compile) when skip-nimble-install=true":
    let f = makeFixture("depsonly-true")
    defer: removeDir(f.root)
    let fake = f.writeFakeNimble()
    let body = "export PATH=\"" & shellPath(fake.binDir) & ":$PATH\"\n" &
      installStepBody("true")
    let r = runStep(body, f.root, f.home, f.runnerTemp, "depsonly-true")
    check r.code == 0
    let log = readFile(fake.logPath).strip()
    check log == "install -y --depsOnly"
    check readFile(f.home / ".nimble" / "pkgs2" / ".axiom-lock-stamp") == lockSha(f.root)

  test "install step keeps the full install when skip-nimble-install=false":
    let f = makeFixture("depsonly-false")
    defer: removeDir(f.root)
    let fake = f.writeFakeNimble()
    let body = "export PATH=\"" & shellPath(fake.binDir) & ":$PATH\"\n" &
      installStepBody("false")
    let r = runStep(body, f.root, f.home, f.runnerTemp, "depsonly-false")
    check r.code == 0
    let log = readFile(fake.logPath).strip()
    check log == "install -y"
    check readFile(f.home / ".nimble" / "pkgs2" / ".axiom-lock-stamp") == lockSha(f.root)

  test "candidate-build-arm and gateway-identity-gate use nim scope with skip-nimble-install":
    check callerSetupScope("candidate-build-arm") == "nim true"
    check callerSetupScope("gateway-identity-gate") == "nim true"

proc jobReport(job: string): string =
  ## Dump a runner-pool-acceptance.yml job as JSON (parsed YAML): matrix,
  ## setup-axiom-toolchain `with:` inputs, and every step's name/if/run.
  let py = getTempDir() / "probe_job_report.py"
  writeFile(py, "import json, sys, yaml\n" &
    "d = yaml.safe_load(open(sys.argv[1], encoding='utf-8'))\n" &
    "j = d['jobs'][sys.argv[2]]\n" &
    "out = {'matrix': (j.get('strategy') or {}).get('matrix'), 'steps': []}\n" &
    "for s in j.get('steps', []):\n" &
    "    out['steps'].append({'name': s.get('name', ''), 'uses': s.get('uses', ''),\n" &
    "        'if': s.get('if', ''), 'run': s.get('run', ''), 'with': s.get('with', {}) or {}})\n" &
    "print(json.dumps(out, sort_keys=True))\n")
  let (outp, code) = execCmdEx("python3 " & quoteShell(py) & " " &
    quoteShell(repoRoot() / ".github/workflows/runner-pool-acceptance.yml") & " " &
    quoteShell(job))
  removeFile(py)
  doAssert code == 0, "job report probe failed (" & job & "): " & outp
  outp.strip()

proc setupWith(job: string): string =
  let py = getTempDir() / "probe_setup_with.py"
  writeFile(py, "import json, sys, yaml\n" &
    "d = yaml.safe_load(open(sys.argv[1], encoding='utf-8'))\n" &
    "for s in d['jobs'][sys.argv[2]].get('steps', []):\n" &
    "    if '.github/actions/setup-axiom-toolchain' in str(s.get('uses', '')):\n" &
    "        print(json.dumps(s.get('with', {}) or {}, sort_keys=True))\n" &
    "        break\n")
  let (outp, code) = execCmdEx("python3 " & quoteShell(py) & " " &
    quoteShell(repoRoot() / ".github/workflows/runner-pool-acceptance.yml") & " " &
    quoteShell(job))
  removeFile(py)
  doAssert code == 0, "setup with probe failed (" & job & "): " & outp
  outp.strip()

suite "per-shard toolchain scope matrix and deduplicated Project deps":
  test "gateway-shard matrix carries per-shard provision_scope (0,1,2,4,5,6,7=nim; 3=full)":
    let rep = parseJson(jobReport("gateway-shard"))
    let m = rep["matrix"]
    check m["shard"].len == 8
    var got7 = false
    var got3 = false
    var seen = 0
    for e in m["include"].items:
      let sh = e["shard"].getInt()
      let sc = e["provision_scope"].getStr()
      check e.len == 2
      if sh == 3:
        check sc == "full"
        got3 = true
      else:
        check sc == "nim"
        got7 = true
      inc seen
    check seen == 8
    check got3 and got7

  test "gateway-shard setup action reads the matrix scope (no hardcoded literal)":
    let w = parseJson(setupWith("gateway-shard"))
    check w["provision-scope"].getStr() == "${{ matrix.provision_scope }}"
    check w["skip-nimble-install"].getStr() == "true"

  test "gateway-shard Project deps is gated to full scope only":
    let rep = parseJson(jobReport("gateway-shard"))
    var found = false
    for st in rep["steps"].items:
      if "Project deps" in st["name"].getStr():
        found = true
        check st["if"].getStr().strip() == "matrix.provision_scope == 'full'"
        check "nimble install -y --depsOnly" in st["run"].getStr()
    check found

  test "gateway-shard pre-seeds the nimble package list for full scope only":
    let rep = parseJson(jobReport("gateway-shard"))
    var seedIdx = -1
    var depsIdx = -1
    var idx = 0
    for st in rep["steps"].items:
      let n = st["name"].getStr()
      if n == "Seed nimble package list (full scope only)":
        seedIdx = idx
        check st["if"].getStr().strip() == "matrix.provision_scope == 'full'"
        let run = st["run"].getStr()
        check "packages_official.json" in run
        check "if [ ! -f \"$HOME/.nimble/packages_official.json\" ]" in run
        for (name, url) in [("malebolgia", "https://github.com/Araq/malebolgia"),
                            ("checksums", "https://github.com/nim-lang/checksums"),
                            ("fusion", "https://github.com/nim-lang/fusion"),
                            ("ed25519", "https://github.com/niv/ed25519.nim"),
                            ("nimcrypto", "https://github.com/cheatfate/nimcrypto")]:
          check ("\"name\": \"" & name & "\"") in run
          check ("\"url\": \"" & url & "\"") in run
      elif n == "Project deps (full scope only)":
        depsIdx = idx
      inc idx
    check seedIdx >= 0
    check depsIdx >= 0
    check seedIdx < depsIdx

  test "nim-scope candidate-build-arm and gateway-identity-gate have no duplicate Project deps step":
    for job in ["candidate-build-arm", "gateway-identity-gate"]:
      let rep = parseJson(jobReport(job))
      var projectDeps = 0
      var nimbleDepsOnly = 0
      for st in rep["steps"].items:
        if "Project deps" in st["name"].getStr():
          inc projectDeps
        if "nimble install -y --depsOnly" in st["run"].getStr():
          inc nimbleDepsOnly
      check projectDeps == 0
      check nimbleDepsOnly == 0
      check parseJson(setupWith(job))["provision-scope"].getStr() == "nim"
