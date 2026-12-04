## Contract tests — decision-binding ratchet kernel.
##
## The defect under test: 249 file-scoped waivers. With them active the check
## reported 50 files / 213 reasons at 5ae980f4; with the array emptied and
## nothing else changed, 253 files / 679 reasons. So the waivers were not
## inert — they kept 203 of the 253 violating files out of the count entirely —
## and all 249 shared one expiry (2026-12-31) floored through a
## `daysRemaining < 30` test into a hard build FAIL.
##
## The contract under test: growth of the measured count FAILs; a date only
## WARNs; an unusable baseline FAILs closed; a re-anchor may only lower.
##
## Every case injects `today`, so the verdict is a pure function of its inputs.
## No clock is read here or inside the judge, which is what makes the boundary
## dates testable at all.

import std/[json, os, osproc, streams, strutils, unittest]
import ../../tools/decision_binding_judge

proc baseline(files = 253, reasons = 679): RatchetBaseline =
  RatchetBaseline(
    baselineVersion: JudgeBaselineVersion,
    gate: JudgeGateId,
    scope: "src",
    owner: "@Archright/architect",
    rationale: "measured acceptance of the pre-existing pragma debt",
    reviewBy: "2027-06-30",
    measuredAt: "2026-11-15T03:56:05Z",
    sourceCommit: "5ae980f447f531e0ee8a63ca635aab8846c2d667",
    checkerVersion: JudgeCheckerVersion,
    policyHash: JudgePolicyHash,
    filesWithViolations: files,
    totalReasons: reasons)

proc baselineJson(files = 253, reasons = 679, scope = "src",
                  gate = JudgeGateId, version = JudgeBaselineVersion,
                  policyHash = JudgePolicyHash): string =
  $(%*{
    "baselineVersion": version,
    "gate": gate,
    "scope": scope,
    "owner": "@Archright/architect",
    "rationale": "test baseline",
    "reviewBy": "2027-06-30",
    "measuredAt": "2026-11-15T03:56:05Z",
    "sourceCommit": "5ae980f447f531e0ee8a63ca635aab8846c2d667",
    "checkerVersion": JudgeCheckerVersion,
    "policyHash": policyHash,
    "filesWithViolations": files,
    "totalReasons": reasons,
    "perReason": [{"reason": "test reason", "count": reasons}]
  })

proc judgeCounts(baseFiles, baseReasons, headFiles, headReasons: int): Verdict =
  let a = baseline(baseFiles, baseReasons)
  let b = baseline(headFiles, headReasons)
  judgeBaseRatchet(a, b)

proc judgeAgainstAccepted(h: RatchetBaseline): Verdict =
  let a = baseline(253, 679)
  judgeBaseRatchet(a, h)

proc findRepoRoot(start: string): string =
  var dir = absolutePath(start)
  while true:
    if fileExists(dir / ".axiom_root"):
      return dir
    let parent = parentDir(dir)
    if parent == dir:
      return ""
    dir = parent

suite "decision-binding ratchet":
  test "at baseline is PASS and not overdue":
    let v = judgeDecisionBinding(253, 679, baseline(), "2026-11-15")
    check v.state == jsPass
    check v.exitCode == 0
    check not v.reviewOverdue

  test "one more file carrying a violation fails":
    let v = judgeDecisionBinding(254, 679, baseline(), "2026-11-15")
    check v.state == jsRatchetViolation
    check v.exitCode == 1

  test "one more reason fails even when the file count is unchanged":
    let v = judgeDecisionBinding(253, 680, baseline(), "2026-11-15")
    check v.state == jsRatchetViolation
    check v.exitCode == 1

  test "a fall below baseline passes and reports headroom":
    let v = judgeDecisionBinding(252, 679, baseline(), "2026-11-15")
    check v.state == jsPass
    check v.exitCode == 0
    check v.messages.len == 1
    check "headroom" in v.messages[0]

  test "the old defect's dates cannot stop a build at baseline":
    for day in ["2026-11-15", "2026-11-30", "2026-12-01", "2026-12-31",
                "2027-01-01", "2027-01-31", "2027-06-30", "2027-07-01"]:
      let v = judgeDecisionBinding(253, 679, baseline(), day)
      check v.state == jsPass
      check v.exitCode == 0

  test "reviewBy day itself is not overdue; the next day is":
    check not judgeDecisionBinding(253, 679, baseline(), "2027-06-30").reviewOverdue
    check judgeDecisionBinding(253, 679, baseline(), "2027-07-01").reviewOverdue

  test "an overdue review warns and never fails":
    let v = judgeDecisionBinding(253, 679, baseline(), "2030-01-01")
    check v.state == jsPass
    check v.exitCode == 0
    check v.reviewOverdue
    check v.messages.len == 1
    check "review overdue" in v.messages[0]

  test "an overdue review does not mask a ratchet violation":
    let v = judgeDecisionBinding(300, 700, baseline(), "2030-01-01")
    check v.state == jsRatchetViolation
    check v.exitCode == 1

  test "a baseline with no owner is invalid — a count is not a risk acceptance":
    var b = baseline()
    b.owner = ""
    let v = judgeDecisionBinding(253, 679, b, "2026-11-15")
    check v.state == jsInvalidBaseline
    check v.exitCode == 1

  test "a baseline with no rationale is invalid":
    var b = baseline()
    b.rationale = "   "
    check judgeDecisionBinding(253, 679, b, "2026-11-15").state == jsInvalidBaseline

  test "a malformed review date is invalid":
    var b = baseline()
    b.reviewBy = "2027-6-30"
    check judgeDecisionBinding(253, 679, b, "2026-11-15").state == jsInvalidBaseline

  test "a baseline measured under another policy is refused":
    var b = baseline()
    b.policyHash = "0".repeat(64)
    let v = judgeDecisionBinding(253, 679, b, "2026-11-15")
    check v.state == jsInvalidBaseline
    check v.exitCode == 1

  test "a baseline for another gate is refused":
    var b = baseline()
    b.gate = "core_purity"
    check judgeDecisionBinding(253, 679, b, "2026-11-15").state == jsInvalidBaseline

  test "negative counts are refused":
    var b = baseline()
    b.filesWithViolations = -1
    check judgeDecisionBinding(253, 679, b, "2026-11-15").state == jsInvalidBaseline

  test "the verdict is deterministic for identical inputs":
    let a = judgeDecisionBinding(253, 679, baseline(), "2026-11-15")
    let b = judgeDecisionBinding(253, 679, baseline(), "2026-11-15")
    check a.state == b.state
    check a.exitCode == b.exitCode
    check a.reviewOverdue == b.reviewOverdue
    check a.messages == b.messages

suite "base-vs-head accepted-count ratchet":
  ## The base ratchet compares committed ACCEPTED counts, not a fresh scan.
  ## Growth in either accepted count fails; equal or lower passes.

  test "equal accepted counts pass":
    let v = judgeCounts(253, 679, 253, 679)
    check v.state == jsPass
    check v.exitCode == 0
    check v.messages.len == 0

  test "lower files pass":
    let v = judgeCounts(253, 679, 252, 679)
    check v.state == jsPass
    check v.exitCode == 0

  test "lower reasons pass":
    let v = judgeCounts(253, 679, 253, 678)
    check v.state == jsPass
    check v.exitCode == 0

  test "both counts lower pass":
    let v = judgeCounts(253, 679, 250, 600)
    check v.state == jsPass
    check v.exitCode == 0

  test "one more accepted file fails even when reasons fell":
    let v = judgeCounts(253, 679, 254, 600)
    check v.state == jsRatchetViolation
    check v.exitCode == 1
    check "files carrying violations" in v.messages[0]

  test "one more accepted reason fails even when files fell":
    let v = judgeCounts(253, 679, 250, 680)
    check v.state == jsRatchetViolation
    check v.exitCode == 1
    check "violation reasons" in v.messages[0]

  test "an invalid base fails closed":
    var b = baseline()
    b.owner = ""
    let v = judgeBaseRatchet(b, baseline())
    check v.state == jsInvalidBaseline
    check v.exitCode == 1
    check "base ratchet baseline is invalid" in v.messages[0]

  test "an invalid head fails closed":
    var h = baseline()
    h.rationale = "   "
    let v = judgeAgainstAccepted(h)
    check v.state == jsInvalidBaseline
    check v.exitCode == 1
    check "head ratchet baseline is invalid" in v.messages[0]

  test "a scope mismatch is not comparable":
    var h = baseline()
    h.scope = "src/core"
    let v = judgeAgainstAccepted(h)
    check v.state == jsInvalidBaseline
    check v.exitCode == 1
    check "scope" in v.messages[0]

  test "a policy mismatch is not comparable":
    var h = baseline()
    h.policyHash = "0".repeat(64)
    let v = judgeAgainstAccepted(h)
    check v.state == jsInvalidBaseline
    check v.exitCode == 1

  test "a gate mismatch is not comparable":
    var h = baseline()
    h.gate = "core_purity"
    let v = judgeAgainstAccepted(h)
    check v.state == jsInvalidBaseline
    check v.exitCode == 1

  test "a baseline-version mismatch is not comparable":
    var h = baseline()
    h.baselineVersion = JudgeBaselineVersion + 1
    let v = judgeAgainstAccepted(h)
    check v.state == jsInvalidBaseline
    check v.exitCode == 1
    check "baselineVersion" in v.messages[0]

  test "perReason redistribution is not compared":
    var b = baseline(253, 679)
    b.perReason = @[ReasonCount(reason: "multiple returns", count: 679)]
    var h = baseline(253, 679)
    h.perReason = @[ReasonCount(reason: "returns Result", count: 679)]
    let v = judgeBaseRatchet(b, h)
    check v.state == jsPass
    check v.exitCode == 0

  test "the base verdict is deterministic":
    let a = judgeCounts(253, 679, 254, 680)
    let b = judgeCounts(253, 679, 254, 680)
    check a.state == b.state
    check a.exitCode == b.exitCode
    check a.messages == b.messages

suite "baseline parser boundary":
  test "valid baseline JSON parses with the shared parser":
    let parsed = parseBaselineJson(baselineJson(), "head")
    check parsed.ok
    check parsed.baseline.filesWithViolations == 253
    check parsed.baseline.totalReasons == 679
    check parsed.baseline.policyHash == JudgePolicyHash

  test "empty and malformed base text fail closed":
    check not parseBaselineJson("", "base").ok
    check not parseBaselineJson("{", "base").ok
    check not parseBaselineJson("[]", "base").ok

  test "missing counts remain invalid after parsing":
    let parsed = parseBaselineJson("{}", "base")
    check parsed.ok
    check judgeBaseRatchet(parsed.baseline, baseline()).state == jsInvalidBaseline

suite "ratchet baseline path and commit identity validation":
  test "accepts a repository-relative baseline path":
    check baselinePathProblem("data/decision_binding_baseline.json") == ""
    check baselinePathProblem("data/sub/dir/baseline.json") == ""

  test "rejects empty, absolute, traversal, and option-like paths":
    check baselinePathProblem("").len > 0
    check baselinePathProblem("/etc/baseline.json").len > 0
    check baselinePathProblem("../baseline.json").len > 0
    check baselinePathProblem("data/../baseline.json").len > 0
    check baselinePathProblem("-baseline.json").len > 0

  test "rejects colon and backslash paths":
    check baselinePathProblem("C:/baseline.json").len > 0
    check baselinePathProblem("data\\baseline.json").len > 0

  test "accepts only full lowercase 40/64 hex object ids":
    check isCanonicalCommitOid("26f63b8d8dae1f5640fb2ee5b45c3c0fba167124")
    check isCanonicalCommitOid("0".repeat(64))
    check not isCanonicalCommitOid("26F63B8D8DAE1F5640FB2EE5B45C3C0FBA167124")
    check not isCanonicalCommitOid("26f63b8d8dae1f5640fb2ee5b45c3c0fba16712")
    check not isCanonicalCommitOid("26f63b8d8dae1f5640fb2ee5b45c3c0fba16712g")
    check not isCanonicalCommitOid("HEAD")

suite "checker CLI guards":
  test "--ratchet-base cannot be combined with --update-baseline":
    let repoRoot = findRepoRoot(getCurrentDir())
    let checker = repoRoot / "bin" / "decision_binding_checker"
    let checkerExe = checker & ".exe"
    if repoRoot.len == 0 or
        (not fileExists(checker) and not fileExists(checkerExe)):
      echo "SKIP: bin/decision_binding_checker is not built"
    else:
      let exe = if fileExists(checker): checker else: checkerExe
      let p = startProcess(exe, workingDir = repoRoot,
                           args = @["--ratchet-base", "HEAD^1",
                                    "--update-baseline"],
                           options = {poUsePath, poStdErrToStdOut})
      let output = outputStream(p).readAll()
      let code = p.waitForExit()
      p.close()
      check code == 1
      check "cannot be combined" in output

suite "iso date shape":
  test "accepts the canonical shape":
    check isIsoDate("2027-06-30")

  test "rejects anything else":
    check not isIsoDate("2027-6-30")
    check not isIsoDate("2027/06/30")
    check not isIsoDate("2027-06-3x")
    check not isIsoDate("2027-06-300")
    check not isIsoDate("")

suite "re-anchoring may only lower the ratchet":
  ## A tool that can raise the number it is measured against has no threshold.
  ## `--update-baseline` is that tool, so the refusal lives in the kernel.

  test "lowering both counts is allowed":
    check reanchorProblem(200, 500, baseline()) == ""

  test "lowering one count while the other holds is allowed":
    check reanchorProblem(200, 679, baseline()) == ""
    check reanchorProblem(253, 500, baseline()) == ""

  test "holding both counts is allowed":
    check reanchorProblem(253, 679, baseline()) == ""

  test "raising either count is refused":
    check reanchorProblem(254, 679, baseline()).len > 0
    check reanchorProblem(253, 680, baseline()).len > 0
    check reanchorProblem(254, 680, baseline()).len > 0

  test "the refusal names the measurement and the accepted debt":
    let msg = reanchorProblem(300, 900, baseline())
    check "300" in msg
    check "253" in msg
    check "900" in msg
    check "679" in msg

  test "a baseline with no review contract cannot be re-anchored at all":
    var b = baseline()
    b.owner = "  "
    check reanchorProblem(100, 100, b).len > 0
