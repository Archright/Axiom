## test_closure_watcher_libc6_pin.nim -- DEBT#570 / #707 contract.
##
## Subject: .github/workflows/closure-watcher.yml "Layer 3: destructive
## trigger (reinstall libc6)" step. The reinstall must stay an installed-version
## pin: the live libc6 version is read with dpkg-query and passed to
## apt-get install --reinstall -y libc6=<version> so the measurement probe
## cannot pull or downgrade a different package build from the archive.
##
## The step's production run body is extracted verbatim and executed with
## stubs for dpkg-query, apt-get and the snapshot/needrestart commands:
##   * valid installed version -> apt-get is called with libc6=<version>;
##   * unresolvable/unsafe version -> apt-get is NOT called, exit code 1;
##   * output is still captured for the NEEDRESTART hook line grep.
##
## Linux-only: the production step is bash + coreutils and the workflow
## extraction uses python3 + PyYAML.

import std/[os, osproc, strutils, strtabs, unittest]

const
  WatcherRel = ".github/workflows/closure-watcher.yml"
  StepPrefix = "Layer 3: destructive trigger"

proc repoRoot(): string =
  result = absolutePath(currentSourcePath())
  for _ in 0 ..< 3:
    result = result.parentDir()

proc pyRun(scriptBody: string; args: varargs[string]): tuple[outp: string, code: int] =
  let py = getTempDir() / ("cwl_py_" & $getCurrentProcessId() & ".py")
  writeFile(py, scriptBody)
  var cmd = "python3 " & quoteShell(py)
  for a in args:
    cmd.add(" " & quoteShell(a))
  let (outp, code) = execCmdEx(cmd)
  result.outp = outp
  result.code = code
  removeFile(py)

proc extractStepRun(path: string): string =
  const Extract = """
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
hits = []
for job, spec in (d.get('jobs') or {}).items():
    for s in spec.get('steps') or []:
        if str(s.get('name', '') or '').startswith(sys.argv[2]):
            hits.append((job, s))
if len(hits) != 1:
    sys.exit('expected exactly one step, got %d' % len(hits))
sys.stdout.write(hits[0][1].get('run', '') or '')
"""
  let (outp, code) = pyRun(Extract, path, StepPrefix)
  if code != 0:
    raise newException(ValueError, "closure-watcher step extraction failed: " & outp)
  result = outp

proc writeExecutable(path, content: string) =
  writeFile(path, content)
  setFilePermissions(path, {fpUserRead, fpUserWrite, fpUserExec,
                            fpGroupRead, fpGroupExec,
                            fpOthersRead, fpOthersExec})

type
  PinResult = tuple[code: int, outp: string, aptLog, aptArgs: string]

var caseCounter = 0

proc runStep(body, version: string): PinResult =
  inc caseCounter
  let td = getTempDir() / ("cwl_case_" & $getCurrentProcessId() & "_" & $caseCounter)
  let stubDir = td / "stub"
  createDir(stubDir)
  let aptLog = td / "apt.log"
  let aptArgs = td / "apt_args.txt"

  writeExecutable(stubDir / "dpkg-query", """#!/usr/bin/env bash
set -euo pipefail
printf '%s' "$STUB_VERSION"
""")
  writeExecutable(stubDir / "apt-get", """#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" > "$APT_ARGS_FILE"
printf '%s\n' "$*" >> "$APT_LOG"
echo "Setting up libc6 (test stub)"
echo "NEEDRESTART-MARKER test stub invoked"
exit "${STUB_APT_RC:-0}"
""")
  writeExecutable(stubDir / "sudo", """#!/usr/bin/env bash
exec "$@"
""")
  writeExecutable(stubDir / "pgrep", "#!/usr/bin/env bash\nexit 1\n")
  writeExecutable(stubDir / "systemctl", "#!/usr/bin/env bash\nexit 0\n")
  writeExecutable(stubDir / "needrestart", "#!/usr/bin/env bash\necho 'NEEDRESTART-SVC: test'\n")
  writeExecutable(stubDir / "sleep", "#!/usr/bin/env bash\nexit 0\n")
  writeExecutable(stubDir / "id", "#!/usr/bin/env bash\necho 0\n")

  let script = td / "step.sh"
  writeFile(script, "#!/usr/bin/env bash\n" & body)

  var env = newStringTable(modeCaseSensitive)
  for k, v in envPairs():
    env[k] = v
  env["PATH"] = stubDir & ":" & getEnv("PATH")
  env["STUB_VERSION"] = version
  env["STUB_APT_RC"] = "0"
  env["APT_LOG"] = aptLog
  env["APT_ARGS_FILE"] = aptArgs

  let (outp, code) = execCmdEx("bash " & quoteShell(script), env = env)
  result.code = code
  result.outp = outp
  result.aptLog = if fileExists(aptLog): readFile(aptLog) else: ""
  result.aptArgs = if fileExists(aptArgs): readFile(aptArgs) else: ""
  removeDir(td)

when not defined(windows):
  suite "closure-watcher libc6 reinstall installed-version pin (DEBT#570 / #707)":
    setup:
      let watcherPath = repoRoot() / WatcherRel
      let body = extractStepRun(watcherPath)

    test "step pins reinstall to dpkg-query installed version":
      check "dpkg-query -W -f='${Version}' libc6" in body
      check "apt-get install --reinstall -y \"libc6=$LIBC6_VERSION\"" in body
      check "unpinned" notin body
      check "apt-get install --reinstall -y libc6 >" notin body

    test "valid installed version is passed to apt-get as libc6=<version>":
      let r = runStep(body, "2.39-0ubuntu8.12")
      check r.code == 0
      check r.aptArgs.strip() == "install --reinstall -y libc6=2.39-0ubuntu8.12"
      check "LIBC6_VERSION=2.39-0ubuntu8.12" in r.outp
      check "Setting up libc6 (test stub)" in r.outp
      check "APT_EXIT=0" in r.outp

    test "epoch-suffixed installed version stays pinned":
      let r = runStep(body, "2.39-0ubuntu8.12+security1")
      check r.code == 0
      check r.aptArgs.strip() == "install --reinstall -y libc6=2.39-0ubuntu8.12+security1"

    test "empty installed version fails closed before apt-get":
      let r = runStep(body, "")
      check r.code != 0
      check r.aptLog.len == 0
      check "LIBC6_VERSION_UNRESOLVED" in r.outp
      check "APT_EXIT=1" in r.outp

    test "unsafe installed version fails closed before apt-get":
      let r = runStep(body, "2.39;rm -rf /")
      check r.code != 0
      check r.aptLog.len == 0
      check "LIBC6_VERSION_UNRESOLVED" in r.outp
      check "APT_EXIT=1" in r.outp
else:
  echo "test_closure_watcher_libc6_pin: SKIP (requires bash/python3; Linux CI lane)"
