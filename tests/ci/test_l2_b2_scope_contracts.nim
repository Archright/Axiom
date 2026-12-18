## test_l2_b2_scope_contracts.nim — #710 post-SL-09 contract tests.
##
## L2: execute the release-ship `assert-l2-scope` run body and pin the
## pre-promotion (SCOPE_SL09=false) and promoted (true) exact strings.
##
## B2: execute the certificate-mint `[B2] (c)` run body against a stubbed
## actions API and a materialized decision envelope. The test pins the exact
## gateway job/skip set derivation for mode=none, selected-empty, and full.

import std/[algorithm, json, os, osproc, strutils, unittest]

const
  ReleaseRel = ".github/workflows/release-ship.yml"
  MintRel = ".github/workflows/certificate-mint.yml"

  L2Job = "assert-l2-scope"
  L2StepPrefix = "Assert callee executed-job set"
  B2Job = "publish"
  B2StepPrefix = "(P6) [B2] (c)"

  OldL2 = "candidate-build-arm=skipped(sl09_not_promoted),ci-bootstrap=success,gateway-identity-gate=skipped(sl09_not_promoted),gateway-shard=skipped(sl09_not_promoted),proof-reconcile=skipped(sl09_not_promoted),select=skipped"
  NewL2 = "candidate-build-arm=success,ci-bootstrap=success,gateway-identity-gate=success,gateway-shard=success,proof-reconcile=skipped,select=skipped"

  BaseNames = [
    "gateway / select",
    "gateway / sl09-scope",
    "gateway / ci-bootstrap",
    "gateway / candidate-build-arm",
    "gateway / gateway-identity-gate",
    "gateway / executed-jobs",
    "gateway / proof-reconcile",
  ]

proc repoRoot(): string =
  result = absolutePath(currentSourcePath())
  for _ in 0 ..< 3:
    result = result.parentDir()

proc pyRun(scriptBody: string; args: varargs[string]): tuple[outp: string; code: int] =
  let py = getTempDir() / ("l2b2_py_" & $getCurrentProcessId() & ".py")
  writeFile(py, scriptBody)
  var cmd = "python3 " & quoteShell(py)
  for a in args:
    cmd.add(" " & quoteShell(a))
  let (outp, code) = execCmdEx(cmd)
  result.outp = outp
  result.code = code
  removeFile(py)

proc extractRun(path, job, namePrefix: string): string =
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
    raise newException(ValueError, "workflow step extraction failed: " & outp)
  result = outp

proc bashPath(): string =
  result = findExe("bash")
  if result.len == 0:
    result = "/bin/bash"

proc writeExecutable(path, content: string) =
  writeFile(path, content)
  setFilePermissions(path, {fpUserRead, fpUserWrite, fpUserExec,
                            fpGroupRead, fpGroupExec,
                            fpOthersRead, fpOthersExec})

proc runL2(body, scope, observed: string): tuple[code: int; outp: string] =
  let td = getTempDir() / ("l2_case_" & $getCurrentProcessId())
  createDir(td)
  let script = td / "l2.sh"
  writeFile(script, "#!/usr/bin/env bash\n" & body)
  var cmd = "env -i SCOPE_SL09=" & quoteShell(scope) &
    " EXECUTED_JOBS=" & quoteShell(observed) &
    " " & quoteShell(bashPath()) & " " & quoteShell(script)
  let (outp, code) = execCmdEx(cmd)
  result.outp = outp
  result.code = code
  removeDir(td)

type
  JobSpec = tuple[name: string; conclusion: string]

proc jobsDoc(jobs: seq[JobSpec]): string =
  var arr = newJArray()
  for j in jobs:
    arr.add(%*{
      "name": j.name,
      "conclusion": j.conclusion,
      "completed_at": "2026-12-06T00:00:00Z",
    })
  $ %*{"jobs": arr}

proc baseAllSuccess(): seq[JobSpec] =
  for name in BaseNames:
    result.add((name, "success"))

proc withSkips(skips: openArray[string]; extra: seq[JobSpec] = @[]): seq[JobSpec] =
  for name in BaseNames:
    result.add((name, if skips.find(name) >= 0: "skipped" else: "success"))
  result.add(extra)

proc fullJobs(): seq[JobSpec] =
  result = baseAllSuccess()
  for shard in 0 .. 7:
    result.add(("gateway / gateway-shard (" & $shard & ")", "success"))

proc b2Decision(mode, scope: string; bootstrap: bool): string =
  $ %*{"mode": mode, "gatewayTestScope": scope, "ciBootstrap": bootstrap}

proc runB2(body: string; notYet: bool; jobs: seq[JobSpec]; decision: string): tuple[code: int; outp: string] =
  let td = getTempDir() / ("b2_case_" & $getCurrentProcessId())
  let checkout = td / "checkout"
  let runner = td / "runner"
  let stubDir = td / "bin"
  createDir(checkout / "config" / "policy")
  createDir(runner)
  createDir(stubDir)

  let manifest = if notYet:
    """{"notYetImplementedSlices":["SL-09"]}"""
  else:
    """{"notYetImplementedSlices":[]}"""
  writeFile(checkout / "config" / "policy" / "epoch_manifest.json", manifest)

  let jobsPath = td / "jobs.json"
  writeFile(jobsPath, jobsDoc(jobs))
  let artsPath = td / "artifacts.json"
  writeFile(artsPath, """{"artifacts":[{"id":123,"name":"ci-select-decision"}]}""")
  let decisionPath = td / "decision.json"
  writeFile(decisionPath, decision)

  writeExecutable(stubDir / "curl", """#!/usr/bin/env bash
set -euo pipefail
out=""; url=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    -H|-w) shift 2 ;;
    *) url="$1"; shift ;;
  esac
done
[ -n "$out" ] || { echo "curl stub: missing -o" >&2; exit 99; }
case "$url" in
  "https://api.github.com/repos/Archright/Axiom/actions/runs/1/jobs?per_page=100&page=1") cp "$B2_JOBS_JSON" "$out" ;;
  "https://api.github.com/repos/Archright/Axiom/actions/runs/1/artifacts?name=ci-select-decision&per_page=100&page=1") cp "$B2_ARTS_JSON" "$out" ;;
  *"/actions/artifacts/"*"/zip") printf 'PK' > "$out" ;;
  *) echo "curl stub: unexpected URL $url" >&2; exit 99 ;;
esac
printf '200'
""")
  writeExecutable(stubDir / "unzip", """#!/usr/bin/env bash
set -euo pipefail
cp "$B2_DECISION_JSON" "$(pwd)/decision.json"
""")

  let script = td / "b2.sh"
  writeFile(script, "#!/usr/bin/env bash\n" & body)
  let ghEnv = td / "github_env"
  writeFile(ghEnv, "")

  let path = stubDir & ":" & getEnv("PATH")
  var cmd = "env -i" &
    " PATH=" & quoteShell(path) &
    " B_CHECKOUT_DIR=" & quoteShell(checkout) &
    " RUNNER_TEMP=" & quoteShell(runner) &
    " GITHUB_ENV=" & quoteShell(ghEnv) &
    " GITHUB_REPOSITORY=Archright/Axiom" &
    " GITHUB_TOKEN=test-token" &
    " RUN_ID=1" &
    " B2_JOBS_JSON=" & quoteShell(jobsPath) &
    " B2_ARTS_JSON=" & quoteShell(artsPath) &
    " B2_DECISION_JSON=" & quoteShell(decisionPath) &
    " " & quoteShell(bashPath()) & " " & quoteShell(script)
  let (outp, code) = execCmdEx(cmd)
  result.outp = outp
  result.code = code
  removeDir(td)

when not defined(windows):
  suite "#710 L2 scope contract":
    setup:
      let body = extractRun(repoRoot() / ReleaseRel, L2Job, L2StepPrefix)

    test "SCOPE_SL09=false keeps the pre-promotion exact string":
      let r = runL2(body, "false", OldL2)
      check r.code == 0
      check "assert-l2-scope: OK" in r.outp

    test "SCOPE_SL09=true requires the promoted exact string":
      let r = runL2(body, "true", NewL2)
      check r.code == 0
      check "assert-l2-scope: OK" in r.outp

    test "SCOPE_SL09=false rejects the promoted string":
      check runL2(body, "false", NewL2).code == 1

    test "SCOPE_SL09=true rejects the pre-promotion string":
      check runL2(body, "true", OldL2).code == 1

    test "SCOPE_SL09=true rejects a missing proof-reconcile item":
      let missing = "candidate-build-arm=success,ci-bootstrap=success,gateway-identity-gate=success,gateway-shard=success,select=skipped"
      check runL2(body, "true", missing).code == 1

    test "SCOPE_SL09=true rejects an extra job item":
      let extra = NewL2 & ",gateway-shard(8)=success"
      check runL2(body, "true", extra).code == 1

    test "empty SCOPE_SL09 is fail-closed":
      check runL2(body, "", NewL2).code == 1

  suite "#710 B2 exact gateway job/skip set":
    setup:
      let body = extractRun(repoRoot() / MintRel, B2Job, B2StepPrefix)

    test "mode=none accepts only the exact skip set":
      let jobs = withSkips(["gateway / candidate-build-arm", "gateway / ci-bootstrap"],
        @[("gateway / gateway-shard", "skipped")])
      let r = runB2(body, false, jobs, b2Decision("none", "EMPTY", false))
      check r.code == 0
      check "decision-derived exact gateway job/skip set" in r.outp
      check "mode=none scope=EMPTY ciBootstrap=false" in r.outp

    test "mode=none rejects an extra skipped lane":
      let jobs = withSkips(["gateway / candidate-build-arm", "gateway / ci-bootstrap",
        "gateway / proof-reconcile"], @[("gateway / gateway-shard", "skipped")])
      let r = runB2(body, false, jobs, b2Decision("none", "EMPTY", false))
      check r.code == 1
      check "do not match the decision-derived exact skip set" in r.outp

    test "selected-empty accepts the ci-bootstrap-running shape":
      let jobs = withSkips(["gateway / candidate-build-arm"],
        @[("gateway / gateway-shard", "skipped")])
      let r = runB2(body, false, jobs, b2Decision("selected", "EMPTY", true))
      check r.code == 0
      check "mode=selected scope=EMPTY ciBootstrap=true" in r.outp

    test "full accepts all eight executed shards":
      let r = runB2(body, false, fullJobs(), b2Decision("full", "ALL", true))
      check r.code == 0
      check "mode=full scope=ALL ciBootstrap=true" in r.outp

    test "full rejects the collapsed parent shard":
      let jobs = baseAllSuccess() & @[("gateway / gateway-shard", "skipped")]
      let r = runB2(body, false, jobs, b2Decision("full", "ALL", true))
      check r.code == 1
      check "gateway lane job-set identity mismatch" in r.outp

    test "mode=none with a non-empty scope is inconsistent":
      let r = runB2(body, false, baseAllSuccess(), b2Decision("none", "ALL", false))
      check r.code == 1
      check "mode=none is inconsistent" in r.outp

    test "an extra observed lane fails the identity check":
      let jobs = baseAllSuccess() & @[("gateway / unexpected", "success")]
      let r = runB2(body, false, jobs, b2Decision("full", "ALL", true))
      check r.code == 1
      check "gateway lane job-set identity mismatch" in r.outp

    test "pre-promotion notYet keeps the historical skip branch":
      let jobs = baseAllSuccess()
      let r = runB2(body, true, jobs, b2Decision("none", "EMPTY", false))
      check r.code == 0
      check "SL-09 notYet-implemented lane jobs" in r.outp
