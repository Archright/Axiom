## test_certificate_mint_d6_predicate.nim — #384 D6 fail-closed retry contract.
##
## The D6 ledger read used to be:
##   bin/ax cert ledger-list 2>/dev/null | grep -qx "$SUBJECT_ID"
## Under `set -euo pipefail` an unreadable ledger (network/API failure) made
## the pipeline non-zero, which the `if` treated as "subject absent" and then
## appended. Unreadable was indistinguishable from absent — fail-open.
##
## This test executes the production D6 `run:` block verbatim against a
## stateful stub `bin/ax`, stubbed `sleep`, and deterministic `jq`/sha tools.
## It pins:
##   * bounded retry (4 attempts, 5/10/20s) on ledger-list failure;
##   * exhaustion aborts with no append/verify and no MINT_APPEND_COUNT;
##   * transient failure then present -> idempotent verify, append 0;
##   * transient failure then absent -> append 1;
##   * append failure then reconciliation present -> append count 0;
##   * append failure plus unreadable/inconsistent reconciliation -> fail;
##   * large ledger (>64KiB pipe buffer) with the subject on the first line:
##     the presence test must not be a `printf | grep -q` pipeline (grep -q
##     exits on match, printf takes SIGPIPE 141, pipefail turns a present
##     record into a false "absent" — slice 8C).
##
## Linux-only by construction: the production step is bash + coreutils, and the
## workflow extraction uses python3 + PyYAML (same harness as the other
## tests/ci workflow tests). On Windows the suite is skipped loudly.

import std/[os, osproc, strutils, strtabs, unittest]

const
  MintRel = ".github/workflows/certificate-mint.yml"
  D6Prefix = "(P7) D6 + FF-CAS"

proc repoRoot(): string =
  result = absolutePath(currentSourcePath())
  for _ in 0 ..< 3:
    result = result.parentDir()

proc pyRun(scriptBody: string; args: varargs[string]): tuple[outp: string; code: int] =
  let py = getTempDir() / ("d6_py_" & $getCurrentProcessId() & ".py")
  writeFile(py, scriptBody)
  var cmd = "python3 " & quoteShell(py)
  for a in args:
    cmd.add(" " & quoteShell(a))
  let (outp, code) = execCmdEx(cmd)
  result.outp = outp
  result.code = code
  removeFile(py)

proc stepRun(path, job, namePrefix: string): string =
  const Extract = """
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
steps = d['jobs'][sys.argv[2]]['steps']
hits = [s for s in steps if s.get('name', '').startswith(sys.argv[3])]
if len(hits) != 1:
    sys.exit('expected exactly one step, got %d' % len(hits))
sys.stdout.write(hits[0].get('run', ''))
"""
  let (outp, code) = pyRun(Extract, path, job, namePrefix)
  if code != 0:
    raise newException(ValueError, "D6 extraction failed: " & outp)
  result = outp

type
  D6Result = tuple[
    code: int,
    listCalls: int,
    appendCalls: int,
    verifyCalls: int,
    sleepCalls: int,
    ghEnv: string,
    outp: string]

var caseCounter = 0

proc writeExecutable(path, content: string) =
  writeFile(path, content)
  setFilePermissions(path, {fpUserRead, fpUserWrite, fpUserExec,
                            fpGroupRead, fpGroupExec,
                            fpOthersRead, fpOthersExec})

proc readCount(path: string): int =
  if fileExists(path):
    let raw = readFile(path).strip()
    if raw.len > 0:
      return parseInt(raw)
  0

proc lineCount(path: string): int =
  if fileExists(path):
    for line in readFile(path).splitLines():
      if line.len > 0:
        inc result

proc runCase(body, listSeq, listOut, appendRc, verifyRc: string): D6Result =
  inc caseCounter
  let td = getTempDir() / ("d6_case_" & $getCurrentProcessId() & "_" & $caseCounter)
  createDir(td)
  let binDir = td / "bin"
  let stubDir = td / "stub"
  createDir(binDir)
  createDir(stubDir)

  writeFile(td / "certificate.json", "{}")
  writeExecutable(binDir / "ax", """#!/usr/bin/env bash
set -euo pipefail
state="$D6_TEST_STATE"
cmd="$*"
case "$cmd" in
  "cert ledger-list")
    n=$(cat "$state/list_count" 2>/dev/null || echo 0)
    n=$((n + 1))
    echo "$n" > "$state/list_count"
    ch="${D6_TEST_LIST_SEQ:$((n - 1)):1}"
    case "$ch" in
      S) printf '%s\n' "$D6_TEST_LIST_OUT"; exit 0 ;;
      0) exit 0 ;;
      F) exit 1 ;;
      *) echo "unexpected list sequence $D6_TEST_LIST_SEQ at $n" >&2; exit 99 ;;
    esac
    ;;
  "cert ledger-append"*)
    n=$(cat "$state/append_count" 2>/dev/null || echo 0)
    echo "$((n + 1))" > "$state/append_count"
    exit "$D6_TEST_APPEND_RC"
    ;;
  "cert ledger-verify"*)
    n=$(cat "$state/verify_count" 2>/dev/null || echo 0)
    echo "$((n + 1))" > "$state/verify_count"
    exit "$D6_TEST_VERIFY_RC"
    ;;
  *)
    echo "unexpected ax invocation: $cmd" >&2
    exit 99
    ;;
esac
""")

  writeExecutable(stubDir / "sleep", """#!/usr/bin/env bash
printf '%s\n' "$1" >> "$D6_TEST_SLEEP_LOG"
""")
  writeExecutable(stubDir / "jq", """#!/usr/bin/env bash
case "$*" in
  *subjectId*) printf '%s\n' "$D6_TEST_SUBJECT_ID" ;;
  *certTree*) printf '%s\n' "$D6_TEST_CERT_TREE" ;;
  *) echo "unexpected jq invocation: $*" >&2; exit 99 ;;
esac
""")
  writeExecutable(stubDir / "sha256sum", """#!/usr/bin/env bash
printf '%s  %s\n' "$D6_TEST_CERT_SHA" "$1"
""")
  writeExecutable(stubDir / "awk", """#!/usr/bin/env bash
read -r first _ || true
printf '%s\n' "$first"
""")

  let script = td / "d6.sh"
  writeFile(script, "#!/usr/bin/env bash\n" & body)
  let ghEnv = td / "github_env"
  writeFile(ghEnv, "")

  var env = newStringTable(modeCaseSensitive)
  for k, v in envPairs():
    env[k] = v
  env["PATH"] = stubDir & ":" & getEnv("PATH")
  env["B_CHECKOUT_DIR"] = td
  env["B"] = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  env["H"] = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  env["SUBJECT_HEAD"] = "cccccccccccccccccccccccccccccccccccccccc"
  env["PR_NUMBER"] = "1"
  env["RUN_ID"] = "1"
  env["RUN_ATTEMPT"] = "1"
  env["GITHUB_TOKEN"] = "test-token"
  env["GITHUB_ENV"] = ghEnv
  env["RUNNER_TEMP"] = td
  env["D6_TEST_STATE"] = td
  env["D6_TEST_LIST_SEQ"] = listSeq
  env["D6_TEST_LIST_OUT"] = listOut
  env["D6_TEST_APPEND_RC"] = appendRc
  env["D6_TEST_VERIFY_RC"] = verifyRc
  env["D6_TEST_SLEEP_LOG"] = td / "sleeps"
  env["D6_TEST_SUBJECT_ID"] = repeat('a', 64)
  env["D6_TEST_CERT_TREE"] = "tree"
  env["D6_TEST_CERT_SHA"] = repeat('b', 64)

  let (outp, code) = execCmdEx("bash " & quoteShell(script), env = env)
  result.code = code
  result.listCalls = readCount(td / "list_count")
  result.appendCalls = readCount(td / "append_count")
  result.verifyCalls = readCount(td / "verify_count")
  result.sleepCalls = lineCount(td / "sleeps")
  result.ghEnv = readFile(ghEnv)
  result.outp = outp
  removeDir(td)

when not defined(windows):
  suite "#384 D6 ledger-list predicate is fail-closed":
    setup:
      let body = stepRun(repoRoot() / MintRel, "publish", D6Prefix)

    test "bounded reader is the only ledger-list path (old fail-open pipe gone)":
      check "D6_LEDGER_MAX_ATTEMPTS=4" in body
      check "D6_LEDGER_BACKOFF=(5 10 20)" in body
      check "ledger_list_bounded()" in body
      check body.count("ledger_list_bounded)") == 2
      check "2>/dev/null | grep" notin body

    test "presence predicate is pipeline-free (no printf | grep -q SIGPIPE)":
      const PipelineFreePredicate =
        "[[ $'\\n'\"$LEDGER_LIST\"$'\\n' == *$'\\n'\"$SUBJECT_ID\"$'\\n'* ]]"
      check body.count(PipelineFreePredicate) == 2
      check "| grep -qx \"$SUBJECT_ID\"" notin body

    test "all attempts fail -> abort, no append/verify, no append-count":
      let r = runCase(body, "FFFF", "", "0", "0")
      check r.code != 0
      check r.listCalls == 4
      check r.appendCalls == 0
      check r.verifyCalls == 0
      check r.sleepCalls == 3
      check "MINT_APPEND_COUNT" notin r.ghEnv
      check "MINT_D6: ledger-list failed after 4 attempt(s)" in r.outp

    test "transient failure then present -> idempotent verify, append 0":
      let r = runCase(body, "FS", repeat('a', 64), "0", "0")
      check r.code == 0
      check r.listCalls == 2
      check r.appendCalls == 0
      check r.verifyCalls == 1
      check r.sleepCalls == 1
      check "MINT_APPEND_COUNT=0" in r.ghEnv

    test "transient failure then absent -> append 1":
      let r = runCase(body, "FS", "", "0", "0")
      check r.code == 0
      check r.listCalls == 2
      check r.appendCalls == 1
      check r.verifyCalls == 0
      check r.sleepCalls == 1
      check "MINT_APPEND_COUNT=1" in r.ghEnv

    test "present baseline -> no retry, no append":
      let r = runCase(body, "S", repeat('a', 64), "0", "0")
      check r.code == 0
      check r.listCalls == 1
      check r.appendCalls == 0
      check r.verifyCalls == 1
      check r.sleepCalls == 0

    test "large ledger (>64KiB) with subject first -> idempotent verify, append 0":
      # 64-byte subject + 3500 * 21 bytes = 73,565 bytes (> 64KiB pipe buffer,
      # < 128KiB Linux MAX_ARG_STRLEN for the stub env). Under the old
      # `printf | grep -q` pipeline, grep -q exits on line 1 and printf dies
      # with SIGPIPE (141) -> pipefail -> present misclassified as absent.
      let subject = repeat('a', 64)
      let largePresent = subject & "\n" & repeat("cccccccccccccccccccc\n", 3500)
      check largePresent.len > 65536
      let r = runCase(body, "S", largePresent, "0", "0")
      check r.code == 0
      check r.listCalls == 1
      check r.appendCalls == 0
      check r.verifyCalls == 1
      check r.sleepCalls == 0
      check "MINT_APPEND_COUNT=0" in r.ghEnv
      check "idempotent re-run" in r.outp

    test "large ledger (>64KiB) reconciliation present -> append count 0":
      let subject = repeat('a', 64)
      let largePresent = subject & "\n" & repeat("cccccccccccccccccccc\n", 3500)
      let r = runCase(body, "0S", largePresent, "1", "0")
      check r.code == 0
      check r.listCalls == 2
      check r.appendCalls == 1
      check r.verifyCalls == 1
      check "MINT_APPEND_COUNT=0" in r.ghEnv

    test "large ledger (>64KiB) without subject -> append 1":
      let largeAbsent = repeat("dddddddddddddddddddd\n", 3500)
      let r = runCase(body, "S", largeAbsent, "0", "0")
      check r.code == 0
      check r.listCalls == 1
      check r.appendCalls == 1
      check r.verifyCalls == 0
      check "MINT_APPEND_COUNT=1" in r.ghEnv

    test "append failure then reconciliation present -> append count 0":
      let r = runCase(body, "0S", repeat('a', 64), "1", "0")
      check r.code == 0
      check r.listCalls == 2
      check r.appendCalls == 1
      check r.verifyCalls == 1
      check "MINT_APPEND_COUNT=0" in r.ghEnv

    test "append failure then unreadable reconciliation -> fail closed":
      let r = runCase(body, "0FFFF", repeat('a', 64), "1", "0")
      check r.code != 0
      check r.listCalls == 5
      check r.appendCalls == 1
      check r.verifyCalls == 0
      check r.sleepCalls == 3
      check "MINT_APPEND_COUNT" notin r.ghEnv

    test "append failure then inconsistent reconciliation -> fail closed":
      let r = runCase(body, "0S", repeat('a', 64), "1", "1")
      check r.code != 0
      check r.listCalls == 2
      check r.appendCalls == 1
      check r.verifyCalls == 1
      check "MINT_APPEND_COUNT" notin r.ghEnv
else:
  echo "test_certificate_mint_d6_predicate: SKIP (requires bash/python3; Linux CI lane)"
