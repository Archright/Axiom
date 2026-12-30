## test_closure_watcher_comment_dedup.nim -- upsert dedup predicate must be
## pipeline-free (SIGPIPE fail-open regression).
##
## Defect (2026-12-29 audit; same class as PR #1702 and PR #1705):
##   closure-watcher.yml (report):
##     gh issue view ... | grep -qF "${RUN_URL}"
##   closure-watcher.yml (drift-freshness):
##     printf '%s\n' "${COMMENTS}" | grep -qF "${RUN_URL}"
##   drift-signal.yml (signal):
##     printf '%s\n' "${COMMENTS}" | grep -qF "${RUN_URL}"
## Under `set -euo pipefail`, when the recorded comments exceed the 64 KiB pipe
## buffer and the run URL matches early, `grep -q` exits on the match, the
## producer (gh/printf) dies with SIGPIPE (141), pipefail turns the pipeline
## non-zero, the `if` goes false, and the idempotent upsert appends a duplicate
## observation comment for a run that is already recorded.
##
## Fix: capture the comment bodies and test for the run URL with a pure-bash
## substring predicate (`[[ "${COMMENTS}" == *"${RUN_URL}"* ]]`) -- no pipe,
## no early-exit reader; arbitrary comment text (globs/backslashes/newlines)
## stays literal on the subject side.
##
## This test extracts the three production `run:` blocks verbatim via
## python3 + PyYAML and executes them against a stateful stub `gh`:
##   * small/large comment body with the run URL embedded early -> idempotent
##     no-op, zero `gh issue comment` / `gh issue create` calls;
##   * large comment body without the run URL -> exactly one comment appended;
##   * glob metacharacters/backslashes in the body do not confuse the predicate;
##   * no existing issue -> create path unchanged;
##   * drift-signal probe mode keeps appending (dedup is real-mode only).
##
## Linux-only by construction (bash + python3 + PyYAML harness, same as the
## other tests/ci workflow tests). On Windows the suite is skipped loudly.

import std/[os, osproc, strutils, strtabs, unittest]

const
  WatcherRel = ".github/workflows/closure-watcher.yml"
  DriftRel = ".github/workflows/drift-signal.yml"
  RunUrl = "https://github.com/Archright/Axiom/actions/runs/9001"
  OtherRunUrl = "https://github.com/Archright/Axiom/actions/runs/9002"
  PipelineFreePredicate = "[[ \"${COMMENTS}\" == *\"${RUN_URL}\"* ]]"
  OldPipePredicate = "| grep -qF \"${RUN_URL}\""

proc repoRoot(): string =
  result = absolutePath(currentSourcePath())
  for _ in 0 ..< 3:
    result = result.parentDir()

proc pyRun(scriptBody: string; args: varargs[string]): tuple[outp: string; code: int] =
  let py = getTempDir() / ("cwcd_py_" & $getCurrentProcessId() & ".py")
  writeFile(py, scriptBody)
  var cmd = "python3 " & quoteShell(py)
  for a in args:
    cmd.add(" " & quoteShell(a))
  let (outp, code) = execCmdEx(cmd)
  result.outp = outp
  result.code = code
  removeFile(py)

proc extractStepRun(path, job, namePrefix: string): string =
  const Extract = """
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
steps = (d.get('jobs') or {}).get(sys.argv[2], {}).get('steps') or []
hits = [s for s in steps if str(s.get('name', '') or '').startswith(sys.argv[3])]
if len(hits) != 1:
    sys.exit('expected exactly one step, got %d' % len(hits))
sys.stdout.write(hits[0].get('run', '') or '')
"""
  let (outp, code) = pyRun(Extract, path, job, namePrefix)
  if code != 0:
    raise newException(ValueError, "step extraction failed: " & outp)
  result = outp

proc writeExecutable(path, content: string) =
  writeFile(path, content)
  setFilePermissions(path, {fpUserRead, fpUserWrite, fpUserExec,
                            fpGroupRead, fpGroupExec,
                            fpOthersRead, fpOthersExec})

type
  BlockKind = enum
    bkReport
    bkFreshness
    bkDriftSignal

  BlockResult = tuple[
    code: int,
    outp: string,
    commentCalls: int,
    createCalls: int,
    closeCalls: int,
    viewCalls: int,
    calls: string]

var caseCounter = 0

proc countPrefix(calls, prefix: string): int =
  for line in calls.splitLines():
    if line.startsWith(prefix):
      inc result

proc runBlock(kind: BlockKind; body, comments, existingNum: string;
              viewRc = 0; mode = "real"): BlockResult =
  inc caseCounter
  let td = getTempDir() / ("cwcd_case_" & $getCurrentProcessId() & "_" & $caseCounter)
  let stubDir = td / "stub"
  let workDir = td / "work"
  createDir(stubDir)
  createDir(workDir)
  let commentsFile = td / "comments.txt"
  let callsFile = td / "calls.log"
  let summaryFile = td / "step_summary.md"
  writeFile(commentsFile, comments)
  writeFile(callsFile, "")
  writeFile(summaryFile, "")

  writeExecutable(stubDir / "gh", """#!/usr/bin/env bash
set -uo pipefail
printf '%s\n' "$*" >> "$GH_STUB_CALLS"
case "${1:-} ${2:-}" in
  "api "*)
    case "$*" in
      *"/jobs"*) printf '{"jobs":[]}' ;;
      *"/runs"*) printf '{"workflow_runs":[]}' ;;
      *) echo "unexpected gh api: $*" >&2; exit 99 ;;
    esac
    ;;
  "label list"*)
    printf '%s\n' "${GH_STUB_LABELS:-drift-signal}"
    ;;
  "issue list"*)
    if [ -n "${GH_STUB_EXISTING_NUM:-}" ]; then
      printf '%s\n' "${GH_STUB_EXISTING_NUM}"
    fi
    ;;
  "issue view"*)
    if [ "${GH_STUB_VIEW_RC:-0}" != "0" ]; then
      echo "gh: simulated view failure" >&2
      exit "${GH_STUB_VIEW_RC}"
    fi
    cat "${GH_STUB_COMMENTS}"
    ;;
  "issue comment"*|"issue create"*|"issue close"*)
    ;;
  *)
    echo "unexpected gh invocation: $*" >&2
    exit 99
    ;;
esac
""")

  let script = td / "step.sh"
  writeFile(script, "#!/usr/bin/env bash\n" & body)

  var env = newStringTable(modeCaseSensitive)
  for k, v in envPairs():
    env[k] = v
  env["PATH"] = stubDir & ":" & getEnv("PATH")
  env["GH_STUB_CALLS"] = callsFile
  env["GH_STUB_COMMENTS"] = commentsFile
  env["GH_STUB_EXISTING_NUM"] = existingNum
  env["GH_STUB_VIEW_RC"] = $viewRc
  env["GH_STUB_LABELS"] = "drift-signal"
  env["GITHUB_STEP_SUMMARY"] = summaryFile
  env["GH_TOKEN"] = "test-token"
  env["GH_REPO"] = "Archright/Axiom"
  env["GITHUB_SERVER_URL"] = "https://github.com"
  env["GITHUB_RUN_ID"] = "9001"
  env["HEAD_SHA"] = repeat('a', 40)
  env["DRIFT_TEST"] = "false"
  env["RUN_URL"] = RunUrl
  env["MODE"] = mode
  env["REPO"] = "Archright/Axiom"
  env["RUN_ID"] = "7777"
  env["RUN_NUMBER"] = "42"
  env["CREATED_AT"] = "2026-12-29T00:00:00Z"
  env["CONCLUSION"] = "failure"
  env["DRIFT_WORKFLOW_ID"] = "admission-ssot-drift.yml"
  env["DRIFT_FRESHNESS_MAX_AGE_HOURS"] = "26"

  let (outp, code) = execCmdEx("bash " & quoteShell(script), env = env,
                               workingDir = workDir)
  result.code = code
  result.outp = outp
  result.calls = if fileExists(callsFile): readFile(callsFile) else: ""
  result.commentCalls = countPrefix(result.calls, "issue comment ")
  result.createCalls = countPrefix(result.calls, "issue create ")
  result.closeCalls = countPrefix(result.calls, "issue close ")
  result.viewCalls = countPrefix(result.calls, "issue view ")
  removeDir(td)

# -- comment-body fixtures ----------------------------------------------------

proc smallPresent(): string =
  # URL is embedded in a line ("- run: <url>"), not a standalone line: the
  # predicate must stay a substring test, not an exact-line test.
  "Record a follow-up observation of the same drift family.\n\n" &
    "- run: " & RunUrl & "\n- Observation time: 2026-12-29T00:00:00Z (UTC)\n"

proc largePresent(): string =
  # URL on the first line, followed by >64 KiB of filler. Under the old
  # `... | grep -qF` pipeline, grep -q exits on line 1, the producer takes
  # SIGPIPE (141), pipefail makes the `if` false -> duplicate append.
  let filler = repeat("cccccccccccccccccccccccc\n", 3000)
  let body = "- run: " & RunUrl & "\n" & filler
  doAssert body.len > 65536
  body

proc largeAbsent(): string =
  let filler = repeat("dddddddddddddddddddddddd\n", 3000)
  let body = "- run: " & OtherRunUrl & "\n" & filler
  doAssert body.len > 65536
  body

proc metacharPresent(): string =
  "* [run] ? \\ $(date) " & RunUrl & " tail\n" & repeat("x\n", 10)

proc globNoiseAbsent(): string =
  # Glob metacharacters, backslashes and shell-looking text in the comment
  # body must not cause a false match or a pattern-injection error.
  "- note: * [abc] ? \\ $HOME ${PATH} `uname`\n" & largeAbsent()

when not defined(windows):
  suite "closure-watcher / drift-signal upsert comment dedup is pipeline-free":
    setup:
      let root = repoRoot()
      let reportBody = extractStepRun(root / WatcherRel, "report", "Upsert tracking issue")
      let freshnessBody = extractStepRun(root / WatcherRel, "drift-freshness", "[freshness]")
      let signalBody = extractStepRun(root / DriftRel, "drift-signal", "[signal]")

    test "old grep -qF pipe predicate is gone from all three upsert blocks":
      check OldPipePredicate notin reportBody
      check OldPipePredicate notin freshnessBody
      check OldPipePredicate notin signalBody

    test "all three blocks use the pure-bash substring predicate":
      check reportBody.count(PipelineFreePredicate) == 1
      check freshnessBody.count(PipelineFreePredicate) == 1
      check signalBody.count(PipelineFreePredicate) == 1
      check "COMMENTS=\"$(gh issue view" in reportBody
      check "COMMENTS=\"$(gh issue view" in freshnessBody
      check "COMMENTS=\"$(gh issue view" in signalBody

    test "closure-watcher report: present small -> idempotent no-op":
      let r = runBlock(bkReport, reportBody, smallPresent(), "42")
      check r.code == 0
      check r.viewCalls == 1
      check r.commentCalls == 0
      check r.createCalls == 0
      check "idempotent no-op" in r.outp

    test "closure-watcher report: present large (>64KiB) -> idempotent no-op":
      let r = runBlock(bkReport, reportBody, largePresent(), "42")
      check r.code == 0
      check r.viewCalls == 1
      check r.commentCalls == 0
      check r.createCalls == 0
      check "idempotent no-op" in r.outp
      check "observation appended" notin r.outp

    test "closure-watcher report: absent large (>64KiB) -> comment appended":
      let r = runBlock(bkReport, reportBody, largeAbsent(), "42")
      check r.code == 0
      check r.viewCalls == 1
      check r.commentCalls == 1
      check r.createCalls == 0
      check "observation appended" in r.outp

    test "closure-watcher report: glob metacharacters stay literal":
      let p = runBlock(bkReport, reportBody, metacharPresent(), "42")
      check p.code == 0
      check p.commentCalls == 0
      check "idempotent no-op" in p.outp
      let a = runBlock(bkReport, reportBody, globNoiseAbsent(), "42")
      check a.code == 0
      check a.commentCalls == 1
      check a.createCalls == 0

    test "closure-watcher report: no existing issue -> create unchanged":
      let r = runBlock(bkReport, reportBody, "", "")
      check r.code == 0
      check r.viewCalls == 0
      check r.commentCalls == 0
      check r.createCalls == 1
      check "tracking issue created" in r.outp

    test "closure-watcher report: view failure still falls through to append":
      # Pre-fix the pipeline was an `if` condition, so a failed `gh issue view`
      # never aborted the step; `|| true` on the capture preserves that.
      let r = runBlock(bkReport, reportBody, "", "42", viewRc = 1)
      check r.code == 0
      check r.viewCalls == 1
      check r.commentCalls == 1
      check r.createCalls == 0

    test "closure-watcher drift-freshness: present small -> idempotent no-op":
      let r = runBlock(bkFreshness, freshnessBody, smallPresent(), "42")
      check r.code == 1  # STALE always exits red; no comment was appended
      check r.viewCalls == 1
      check r.commentCalls == 0
      check r.createCalls == 0
      check "idempotent no-op" in r.outp

    test "closure-watcher drift-freshness: present large (>64KiB) -> idempotent no-op":
      let r = runBlock(bkFreshness, freshnessBody, largePresent(), "42")
      check r.code == 1
      check r.viewCalls == 1
      check r.commentCalls == 0
      check r.createCalls == 0
      check "idempotent no-op" in r.outp
      check "observation appended" notin r.outp

    test "closure-watcher drift-freshness: absent large (>64KiB) -> comment appended":
      let r = runBlock(bkFreshness, freshnessBody, largeAbsent(), "42")
      check r.code == 1
      check r.viewCalls == 1
      check r.commentCalls == 1
      check r.createCalls == 0
      check "observation appended" in r.outp

    test "closure-watcher drift-freshness: glob metacharacters stay literal":
      let p = runBlock(bkFreshness, freshnessBody, metacharPresent(), "42")
      check p.commentCalls == 0
      check "idempotent no-op" in p.outp
      let a = runBlock(bkFreshness, freshnessBody, globNoiseAbsent(), "42")
      check a.commentCalls == 1
      check a.createCalls == 0

    test "closure-watcher drift-freshness: no existing issue -> create unchanged":
      let r = runBlock(bkFreshness, freshnessBody, "", "")
      check r.code == 1
      check r.viewCalls == 0
      check r.commentCalls == 0
      check r.createCalls == 1
      check "tracking issue created" in r.outp

    test "drift-signal: present small -> idempotent no-op":
      let r = runBlock(bkDriftSignal, signalBody, smallPresent(), "42")
      check r.code == 0
      check r.viewCalls == 1
      check r.commentCalls == 0
      check r.createCalls == 0
      check "idempotent no-op" in r.outp

    test "drift-signal: present large (>64KiB) -> idempotent no-op":
      let r = runBlock(bkDriftSignal, signalBody, largePresent(), "42")
      check r.code == 0
      check r.viewCalls == 1
      check r.commentCalls == 0
      check r.createCalls == 0
      check "idempotent no-op" in r.outp
      check "observation appended" notin r.outp

    test "drift-signal: absent large (>64KiB) -> comment appended":
      let r = runBlock(bkDriftSignal, signalBody, largeAbsent(), "42")
      check r.code == 0
      check r.viewCalls == 1
      check r.commentCalls == 1
      check r.createCalls == 0
      check "observation appended" in r.outp

    test "drift-signal: glob metacharacters stay literal":
      let p = runBlock(bkDriftSignal, signalBody, metacharPresent(), "42")
      check p.commentCalls == 0
      check "idempotent no-op" in p.outp
      let a = runBlock(bkDriftSignal, signalBody, globNoiseAbsent(), "42")
      check a.commentCalls == 1
      check a.createCalls == 0

    test "drift-signal: probe mode still appends even when URL is present":
      # Dedup is real-mode only; the predicate rewrite must not change that.
      let r = runBlock(bkDriftSignal, signalBody, smallPresent(), "42", mode = "probe")
      check r.code == 0
      check r.viewCalls == 1
      check r.commentCalls == 1
      check r.createCalls == 0
      check "observation appended" in r.outp

    test "drift-signal: no existing issue -> create unchanged":
      let r = runBlock(bkDriftSignal, signalBody, "", "")
      check r.code == 0
      check r.viewCalls == 0
      check r.commentCalls == 0
      check r.createCalls == 1
      check "tracking issue created" in r.outp
else:
  echo "test_closure_watcher_comment_dedup: SKIP (requires bash/python3; Linux CI lane)"
