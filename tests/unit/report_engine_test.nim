## report_engine_test.nim — computeReportExitCode contract tests
##
## Tests for src/verification/report_engine.nim:
##   - All-no-obligation (verified=0, failedCount=0, timeoutCount=0) → exit 0
##   - A failure present (failedCount>0) → nonzero
##   - A timeout present (timeoutCount>0) → nonzero
##   - Missing/absent summary → fail-closed (exit 1)
##   - Verified with no failures → exit 0
##
## Read-time identity re-validation (execution_accounting_contract.md §15.3 and
## §17.1) — the pure half of `loadReportProofState`:
##   - an UNMEASURABLE current context reports every condition and establishes
##     nothing;
##   - the deciding case: a state that REUSED NOTHING (demoted == 0) whose
##     envelope cannot be bound still loses its PASS. No reused-vs-fresh fixture
##     can reach it, because they all presuppose a reuseRecord;
##   - the same state under a MATCHING envelope is established and is not
##     degraded at all (regression guard for the VDA routing);
##   - a REUSED-sourced state under a broken envelope is demoted to PENDING and
##     reads INCONCLUSIVE — never FAIL, which stays proof-level only (§17 rule 1);
##   - §17 rule 3 stays reachable on the read path: nothing attempted + recorded
##     blocked nodes → BLOCKED.

{.push raises: [CatchableError].}

import std/json
import std/strutils
import std/unittest

import verification/report_engine
import verification/accounting/run_accounting
import verification/obligation/identity
import verification/obligation/verification_decision_authority
import core/trusted/claim_projection
import core/crypto/hash_kernel

# ---------------------------------------------------------------------------
# Helper: build a minimal proof-state JSON with a summary
# ---------------------------------------------------------------------------

func makeState*(verdict, gate: string; summary: JsonNode): JsonNode =
  %*{"runOutcome": {"verdict": verdict, "gateVerdict": gate}, "summary": summary}

# ---------------------------------------------------------------------------
# Suite: computeReportExitCode
# ---------------------------------------------------------------------------

suite "computeReportExitCode":

  test "canonical no-obligation PASS (verified=0) → exit 0":
    ## A no-obligation universe is a canonical PASS produced by its authority;
    ## it is never inferred from a zero count.
    let state = makeState("PASS", "PASS", %*{
      "verified": 0,
      "failedCount": 0,
      "timeoutCount": 0})
    check computeReportExitCode(state) == 0

  test "canonical PASS with verified nodes → exit 0":
    let state = makeState("PASS", "PASS", %*{
      "verified": 5,
      "failedCount": 0,
      "timeoutCount": 0})
    check computeReportExitCode(state) == 0

  test "canonical FAIL → exit 1":
    let state = makeState("FAIL", "FAIL", %*{
      "verified": 0,
      "failedCount": 2,
      "timeoutCount": 0})
    check computeReportExitCode(state) == 1

  test "timeout-aborted run (INCONCLUSIVE) → exit 1":
    let state = makeState("INCONCLUSIVE", "FAIL", %*{
      "verified": 0,
      "failedCount": 0,
      "timeoutCount": 1})
    check computeReportExitCode(state) == 1

  test "timeout-only run with verified>0 (INCONCLUSIVE) → exit 1":
    let state = makeState("INCONCLUSIVE", "FAIL", %*{
      "verified": 5,
      "failedCount": 0,
      "timeoutCount": 1})
    check computeReportExitCode(state) == 1

  test "both failure and timeout (FAIL) → exit 1":
    let state = makeState("FAIL", "FAIL", %*{
      "verified": 0,
      "failedCount": 1,
      "timeoutCount": 1})
    check computeReportExitCode(state) == 1

  test "missing summary does not override a canonical verdict":
    ## Summary is telemetry: its absence cannot promote or demote the verdict.
    let passState = %*{"runOutcome": {"verdict": "PASS", "gateVerdict": "PASS"}}
    check computeReportExitCode(passState) == 0
    let bareState = %*{}
    check computeReportExitCode(bareState) == 1

  test "nil document → fail-closed (exit 1)":
    let state = newJNull()
    check computeReportExitCode(state) == 1

  test "summary-only document with zero failures → exit 1":
    ## Telemetry cannot establish a verification claim; the verdict is absent.
    let state = %*{"summary": {"verified": 5, "failedCount": 0, "timeoutCount": 0}}
    check computeReportExitCode(state) == 1

  test "verdict contradicted by gateVerdict → exit 1":
    let state = makeState("PASS", "FAIL", %*{"verified": 5, "failedCount": 0})
    check computeReportExitCode(state) == 1

  test "malformed verdict block → exit 1":
    let state = %*{"runOutcome": {"verdict": 4},
                   "summary": {"verified": 5, "failedCount": 0}}
    check computeReportExitCode(state) == 1

# ---------------------------------------------------------------------------
# Read-time re-validation fixtures (§15.3 / §17.1)
# ---------------------------------------------------------------------------
## The context values below are opaque identities — only their EQUALITY matters
## to the re-validation, so they are written as fixed 64-hex digests rather
## than measured (measurement would make the fixture environment-dependent).

const
  BundleFpCurrent = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  BundleFpStale = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  ConfigDigest = "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
  ExecutionEpoch = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"
  VerifierBuildIdCurrent = "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
  VerifierBuildIdStale = "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"
  ToolchainId = "nim-2.2.10-linux-x86_64"

func currentCtx(): ReuseVerificationContext =
  ReuseVerificationContext(
    executionBundleFingerprint: BundleFpCurrent,
    executionConfigDigest: ConfigDigest,
    toolchainIdentity: ToolchainId,
    currentEpoch: ExecutionEpoch,
    verifierBuildId: VerifierBuildIdCurrent,
    platform: "linux-x86_64")

func staleEnvelope(): JsonNode =
  ## An envelope recorded under a DIFFERENT execution-bundle fingerprint (b) —
  ## a state that outlived the execution closure that produced it.
  var ctx = currentCtx()
  ctx.executionBundleFingerprint = BundleFpStale
  executionIdentityToJson(ctx)

func foreignVerifierBuildEnvelope(): JsonNode =
  ## An envelope recorded under a DIFFERENT verifier build identity (e) —
  ## a state written by another engine build, whose verdicts are not
  ## evidence about the current context.
  var ctx = currentCtx()
  ctx.verifierBuildId = VerifierBuildIdStale
  executionIdentityToJson(ctx)

func unitRow(unitId: string; source: SatisfactionSource): JsonNode =
  %*{"unitId": unitId,
     "requirementDecision": $rdRequired,
     "verificationOutcome": $voSatisfied,
     "consistency": $csConsistent,
     "executionEvidence": (if source == ssReused: $eeNotAttempted else: $eeAttempted),
     "satisfactionSource": $source}

func runOutcomeBlock(verdict: RunVerdict; basis: RunVerdictBasis): JsonNode =
  %*{"planComplete": true,
     "executionComplete": true,
     "verificationComplete": true,
     "verdict": $verdict,
     "basis": $basis,
     "gateVerdict": (if verdict == vrPass: $gvPass else: $gvFail),
     "reuseConditions": []}

func freshOnlyState(envelope: JsonNode): JsonNode =
  ## Every REQUIRED unit was satisfied by a GENUINE fresh execution — the §17
  ## rule 7 shape (PASS basis PROVEN), and ZERO reused rows, so the demotion is
  ## silent here by construction. `envelope = nil` omits the envelope entirely.
  result = %*{
    "blockedNodes": [],
    "runAccounting": {
      "requiredCount": 2, "notRequiredCount": 0, "unresolvedDecisionCount": 0,
      "satisfiedCount": 2, "unsatisfiedCount": 0, "pendingCount": 0,
      "contestedCount": 0, "satisfiedByFresh": 2, "satisfiedByReused": 0,
      "preSievedCount": 0, "attemptedCount": 2, "notAttemptedCount": 0,
      "freshExecutionCount": 2, "executedCount": 2,
      "proofFailedCount": 0, "timeoutUnsatCount": 0,
      "reuseEligibleRowCount": 0, "reuseRejectedRowCount": 0,
      "units": [unitRow("mod::alpha", ssFresh), unitRow("mod::beta", ssFresh)],
      "anomalies": [], "derivations": []
    },
    "runOutcome": runOutcomeBlock(vrPass, rbProven)
  }
  if not envelope.isNil:
    result[executionIdentityKey] = envelope

func reusedOnlyState(envelope: JsonNode): JsonNode =
  ## Both REQUIRED units were satisfied by cache reuse — the §17 rule 8 shape
  ## (PASS basis REUSED), entirely demotable when the envelope does not bind.
  %*{
    executionIdentityKey: envelope,
    "blockedNodes": [],
    "runAccounting": {
      "requiredCount": 2, "notRequiredCount": 0, "unresolvedDecisionCount": 0,
      "satisfiedCount": 2, "unsatisfiedCount": 0, "pendingCount": 0,
      "contestedCount": 0, "satisfiedByFresh": 0, "satisfiedByReused": 2,
      "preSievedCount": 0, "attemptedCount": 0, "notAttemptedCount": 2,
      "freshExecutionCount": 0, "executedCount": 2,
      "proofFailedCount": 0, "timeoutUnsatCount": 0,
      "reuseEligibleRowCount": 2, "reuseRejectedRowCount": 0,
      "units": [unitRow("mod::alpha", ssReused), unitRow("mod::beta", ssReused)],
      "anomalies": [], "derivations": []
    },
    "runOutcome": runOutcomeBlock(vrPass, rbReused)
  }

# ---------------------------------------------------------------------------
# Persisted REUSED row-binding fixtures (PR-C: `ax report --json` subject binding)
# ---------------------------------------------------------------------------
## The persisted `runAccounting` unit row carries no subject/reuseRecord; the
## read path must re-verify the unit against the persisted `nodeReports` row —
## the same row the reducer consumed at execution time.

const
  BindingSubject = "transitive-source-fingerprint-mod-alpha-v7"
  BindingSourceClosure = "1111111111111111111111111111111111111111111111111111111111111111"
  BindingToolchainDigest = "2222222222222222222222222222222222222222222222222222222222222222"
  BindingContractDigest = "3333333333333333333333333333333333333333333333333333333333333333"
  BindingWorkUnitConfig = "4444444444444444444444444444444444444444444444444444444444444444"
  BindingContentDigest = "abababababababababababababababababababababababababababababababab"

func reuseRecordJson(subject: string): JsonNode =
  %*{
    "subjectFingerprint": subject,
    "workUnitFingerprint": canonicalWorkUnitFingerprint(
      BindingSourceClosure, BindingToolchainDigest, BindingContractDigest,
      BindingWorkUnitConfig),
    "sourceClosureDigest": BindingSourceClosure,
    "toolchainDigest": BindingToolchainDigest,
    "contractDigest": BindingContractDigest,
    "workUnitExecutionConfigDigest": BindingWorkUnitConfig,
    "executionBundleFingerprint": BundleFpCurrent,
    "executionConfigDigest": ConfigDigest,
    "toolchainIdentity": ToolchainId,
    "artifactRef": "data/trusted/certificates/mod_alpha.cert",
    "contentDigest": BindingContentDigest,
    "artifactVerified": true,
    "recordedStatus": "verified",
    "leanCompilerVerified": true,
    "validatedAtEpoch": ExecutionEpoch
  }

func singleReusedState(
  envelope: JsonNode;
  unitId: string;
  recordSubject: string;
  rowSubject = "";
  withRow = true;
  withRecord = true
): JsonNode =
  ## One REUSED-satisfied REQUIRED unit + the persisted cache-hit node report
  ## row that is supposed to bind it. `rowSubject = ""` omits the row's
  ## subjectFingerprint; withRow/withRecord remove the binding evidence.
  result = %*{
    "blockedNodes": [],
    "runAccounting": {
      "requiredCount": 1, "notRequiredCount": 0, "unresolvedDecisionCount": 0,
      "satisfiedCount": 1, "unsatisfiedCount": 0, "pendingCount": 0,
      "contestedCount": 0, "satisfiedByFresh": 0, "satisfiedByReused": 1,
      "preSievedCount": 0, "attemptedCount": 0, "notAttemptedCount": 1,
      "freshExecutionCount": 0, "executedCount": 1,
      "proofFailedCount": 0, "timeoutUnsatCount": 0,
      "reuseEligibleRowCount": 1, "reuseRejectedRowCount": 0,
      "units": [unitRow(unitId, ssReused)],
      "anomalies": [], "derivations": []
    },
    "runOutcome": runOutcomeBlock(vrPass, rbReused)
  }
  if not envelope.isNil:
    result[executionIdentityKey] = envelope
  if withRow:
    var row = %*{"nodeId": unitId, "status": "failed", "cacheHit": true}
    if rowSubject.len > 0:
      row["subjectFingerprint"] = %rowSubject
    if withRecord:
      row["reuseRecord"] = reuseRecordJson(recordSubject)
    result["nodeReports"] = %[row]

func reusedUnitAfter(decided: JsonNode): JsonNode =
  decided{"runAccounting"}{"units"}[0]

func anomaliesText(decided: JsonNode): string =
  decided{"runAccounting"}{"anomalies"}.pretty()

func blockedState(envelope: JsonNode): JsonNode =
  ## Nothing was attempted and the run recorded blocked nodes (§17 rule 3).
  %*{
    executionIdentityKey: envelope,
    "blockedNodes": ["mod::alpha"],
    "runAccounting": {
      "requiredCount": 1, "notRequiredCount": 0, "unresolvedDecisionCount": 0,
      "satisfiedCount": 0, "unsatisfiedCount": 0, "pendingCount": 1,
      "contestedCount": 0, "satisfiedByFresh": 0, "satisfiedByReused": 0,
      "preSievedCount": 0, "attemptedCount": 0, "notAttemptedCount": 1,
      "freshExecutionCount": 0, "executedCount": 0,
      "proofFailedCount": 0, "timeoutUnsatCount": 0,
      "reuseEligibleRowCount": 0, "reuseRejectedRowCount": 0,
      "units": [%*{"unitId": "mod::alpha",
                   "requirementDecision": $rdRequired,
                   "verificationOutcome": $voPending,
                   "consistency": $csConsistent,
                   "executionEvidence": $eeNotAttempted,
                   "satisfactionSource": $ssNone}],
      "anomalies": [], "derivations": []
    },
    "runOutcome": %*{"planComplete": true, "executionComplete": false,
                     "verificationComplete": false, "verdict": $vrInconclusive,
                     "basis": $rbNone, "gateVerdict": $gvFail,
                     "reuseConditions": []}
  }

# ---------------------------------------------------------------------------
# Suite: read-time identity re-validation (§15.3)
# ---------------------------------------------------------------------------

suite "read-time identity re-validation (§15.3)":

  test "unmeasurable current context → every condition reported, established=false":
    ## An unmeasurable context is not a partial pass: (b), (c) and the (e)
    ## components are each reported, so a missing measurement is diagnosable
    ## rather than silent.
    let state = freshOnlyState(executionIdentityToJson(currentCtx()))
    let reval = revalidateRestoredStateIdentity(state, defaultReuseVerificationContext())
    check not reval.established
    check reval.reasons.len == 5
    check "no current execution-bundle fingerprint in context (b)" in reval.reasons
    check "no current execution-config digest in context (c)" in reval.reasons
    check "no current toolchain identity in context (e)" in reval.reasons
    check "no current execution epoch in context (e)" in reval.reasons
    check "no current verifier build identity in context (e)" in reval.reasons

  test "state carrying no execution identity envelope → established=false":
    let state = freshOnlyState(nil)
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check not reval.established
    check reval.reasons.len == 1
    check "state carries no execution identity envelope — a restored state " &
      "cannot be bound to the current context" in reval.reasons

  test "envelope under a different execution bundle → (b) mismatch, established=false":
    let state = freshOnlyState(staleEnvelope())
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check not reval.established
    check reval.reasons == @["execution-bundle fingerprint mismatch (b)"]

  test "matching envelope → established with no reasons":
    let state = freshOnlyState(executionIdentityToJson(currentCtx()))
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check reval.established
    check reval.reasons.len == 0

  test "envelope under a different verifier build → (e) mismatch, established=false":
    ## A state written by another engine build is not evidence about the
    ## current context even when every other identity component matches.
    let state = freshOnlyState(foreignVerifierBuildEnvelope())
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check not reval.established
    check reval.reasons == @["verifier build identity mismatch (e)"]

  test "'unmeasured' verifier build in context → established=false, never self-matching":
    ## verifier_build_identity.md: an "unmeasured" identity must never compare
    ## equal to a recorded "unmeasured" — without this guard a vacuous run
    ## would establish itself.
    var ctx = currentCtx()
    ctx.verifierBuildId = "unmeasured"
    let state = freshOnlyState(executionIdentityToJson(ctx))
    let reval = revalidateRestoredStateIdentity(state, ctx)
    check not reval.established
    check reval.reasons == @["verifier build identity is 'unmeasured' in context (e)"]

# ---------------------------------------------------------------------------
# Suite: restored-state verdict — VDA owns the read path (§17.1)
# ---------------------------------------------------------------------------

suite "restored-state run verdict (VDA, §17.1 identity binding)":

  test "zero reused rows + envelope mismatch → INCONCLUSIVE; the recorded PASS does not survive":
    ## THE deciding case. `demoted == 0` says nothing about the identity: the
    ## demotion is silent because nothing was REUSED, and a state that outlived
    ## its execution closure still cannot assert a PASS. rule 7 is decided on
    ## BOUND state; the unbound reading of the same state is fail-closed.
    let state = freshOnlyState(staleEnvelope())
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check not reval.established
    check demoteRestoredReusedUnits(state, reval, currentCtx()) == 0
    let decided = evaluateRestoredStateRunOutcome(state, reval, currentCtx())
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrInconclusive
    check decided{"runOutcome"}{"basis"}.getStr() == $rbNone
    check decided{"runOutcome"}{"gateVerdict"}.getStr() == $gvFail
    check decided{"runOutcome"}{"readTimeRevalidation"}{"established"}.getBool() == false
    check decided{"runOutcome"}{"readTimeRevalidation"}{"demotedReusedUnits"}.getInt() == 0
    # the fresh rows themselves are untouched — fail-closed happens at the
    # verdict axis, not by fabricating a PENDING the run never recorded
    check decided{"runOutcome"}{"verificationComplete"}.getBool()
    check decided{"runAccounting"}{"satisfiedByFresh"}.getInt() == 2

  test "zero reused rows + matching envelope → established and NOT degraded":
    ## The regression guard: the read path returns an established state
    ## untouched, so a genuinely current fresh run still reads exactly as it
    ## recorded. Every difference from the case above comes from the envelope.
    let state = freshOnlyState(executionIdentityToJson(currentCtx()))
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check reval.established
    check demoteRestoredReusedUnits(state, reval, currentCtx()) == 0
    check state{"runOutcome"}{"verdict"}.getStr() == $vrPass
    check state{"runOutcome"}{"basis"}.getStr() == $rbProven
    check state{"runOutcome"}{"gateVerdict"}.getStr() == $gvPass
    check state{"runAccounting"}{"anomalies"}.len == 0
    check state{"runAccounting"}{"pendingCount"}.getInt() == 0

  test "reused rows + broken envelope → demoted to PENDING, INCONCLUSIVE (never FAIL)":
    let state = reusedOnlyState(staleEnvelope())
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check not reval.established
    let decided = evaluateRestoredStateRunOutcome(state, reval, currentCtx())
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrInconclusive
    check decided{"runOutcome"}{"gateVerdict"}.getStr() == $gvFail
    check decided{"runOutcome"}{"verificationComplete"}.getBool() == false
    check decided{"runOutcome"}{"readTimeRevalidation"}{"demotedReusedUnits"}.getInt() == 2
    # reducer counting invariants survive the demotion
    check decided{"runAccounting"}{"satisfiedCount"}.getInt() == 0
    check decided{"runAccounting"}{"satisfiedByReused"}.getInt() == 0
    check decided{"runAccounting"}{"pendingCount"}.getInt() == 2
    check decided{"runAccounting"}{"anomalies"}.len == 1
    let row = decided{"runAccounting"}{"units"}[0]
    check row{"verificationOutcome"}.getStr() == $voPending
    check row{"satisfactionSource"}.getStr() == $ssNone

  test "nothing attempted + recorded blocked nodes + broken envelope → BLOCKED":
    ## §17 rule 3 stays reachable on the read path — BLOCKED is decided by its
    ## own terms, not as a synonym for "the envelope did not bind".
    let state = blockedState(staleEnvelope())
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check not reval.established
    let decided = evaluateRestoredStateRunOutcome(state, reval, currentCtx())
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrBlocked
    check decided{"runOutcome"}{"basis"}.getStr() == $rbNone
    check decided{"runOutcome"}{"gateVerdict"}.getStr() == $gvFail

# ---------------------------------------------------------------------------
# Suite: restored REUSED subject binding — `ax report --json` (PR-C, §15.3)
# ---------------------------------------------------------------------------
## An established state envelope is necessary but not sufficient: every REUSED
## unit must also remain bound to the persisted cache-hit node report row that
## carries its subjectFingerprint + reuseRecord. No row, no record, or any
## mismatch is fail-closed PENDING — the persisted summary/state alone cannot
## keep a REUSED satisfaction.

suite "restored REUSED subject binding (PR-C, §15.3 read path)":

  test "matching subject + reuse record → binding preserved, PASS(REUSED)":
    let state = singleReusedState(
      executionIdentityToJson(currentCtx()), "mod::alpha", BindingSubject,
      rowSubject = BindingSubject)
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check reval.established
    check demoteRestoredReusedUnits(state, reval, currentCtx()) == 0
    let decided = evaluateRestoredStateRunOutcome(state, reval, currentCtx())
    # Nothing is demoted, so the established document is returned exactly as
    # recorded — no read-time re-decision is fabricated.
    check decided{"runOutcome"}{"readTimeRevalidation"}.isNil
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrPass
    check decided{"runOutcome"}{"basis"}.getStr() == $rbReused
    check reusedUnitAfter(decided){"verificationOutcome"}.getStr() == $voSatisfied
    check reusedUnitAfter(decided){"satisfactionSource"}.getStr() == $ssReused

  test "row subject differs from the reuse record → demoted, INCONCLUSIVE":
    ## Condition (a): the row's current subject fingerprint must equal the
    ## record's. A state envelope that still matches (b)(c)(e) cannot rescue it.
    let state = singleReusedState(
      executionIdentityToJson(currentCtx()), "mod::alpha", BindingSubject,
      rowSubject = "different-current-subject")
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check reval.established
    let decided = evaluateRestoredStateRunOutcome(state, reval, currentCtx())
    check decided{"runOutcome"}{"readTimeRevalidation"}{"established"}.getBool()
    check decided{"runOutcome"}{"readTimeRevalidation"}{"demotedReusedUnits"}.getInt() == 1
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrInconclusive
    check decided{"runOutcome"}{"gateVerdict"}.getStr() == $gvFail
    check reusedUnitAfter(decided){"verificationOutcome"}.getStr() == $voPending
    check reusedUnitAfter(decided){"satisfactionSource"}.getStr() == $ssNone
    check "subject fingerprint mismatch (a)" in anomaliesText(decided)
    check "REUSED basis not established for unit mod::alpha" in anomaliesText(decided)

  test "missing row subjectFingerprint → demoted (fail-closed)":
    let state = singleReusedState(
      executionIdentityToJson(currentCtx()), "mod::alpha", BindingSubject,
      rowSubject = "")
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check reval.established
    let decided = evaluateRestoredStateRunOutcome(state, reval, currentCtx())
    check decided{"runOutcome"}{"readTimeRevalidation"}{"demotedReusedUnits"}.getInt() == 1
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrInconclusive
    check "subject fingerprint mismatch (a)" in anomaliesText(decided)

  test "missing reuseRecord → demoted (count-only row never satisfies)":
    let state = singleReusedState(
      executionIdentityToJson(currentCtx()), "mod::alpha", BindingSubject,
      rowSubject = BindingSubject, withRecord = false)
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check reval.established
    let decided = evaluateRestoredStateRunOutcome(state, reval, currentCtx())
    check decided{"runOutcome"}{"readTimeRevalidation"}{"demotedReusedUnits"}.getInt() == 1
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrInconclusive
    check "reuse record missing (count-only reuse row - excluded)" in anomaliesText(decided)

  test "no persisted cache-hit row → demoted (no binding evidence)":
    let state = singleReusedState(
      executionIdentityToJson(currentCtx()), "mod::alpha", BindingSubject,
      withRow = false)
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check reval.established
    let decided = evaluateRestoredStateRunOutcome(state, reval, currentCtx())
    check decided{"runOutcome"}{"readTimeRevalidation"}{"demotedReusedUnits"}.getInt() == 1
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrInconclusive
    check "no persisted cache-hit row binds the REUSED unit" in anomaliesText(decided)

  test "fresh-only state needs no row binding — behavior unchanged":
    let state = freshOnlyState(executionIdentityToJson(currentCtx()))
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check reval.established
    check demoteRestoredReusedUnits(state, reval, currentCtx()) == 0
    check state{"runOutcome"}{"verdict"}.getStr() == $vrPass
    check state{"runOutcome"}{"basis"}.getStr() == $rbProven
    check state{"runAccounting"}{"satisfiedByFresh"}.getInt() == 2

  test "restored candidate-only rows demote to PENDING, INCONCLUSIVE, exit 1":
    let state = freshOnlyState(executionIdentityToJson(currentCtx()))
    state["nodeReports"] = %*[
      {"nodeId": "mod::alpha", "status": "inductive_valid", "cacheHit": false},
      {"nodeId": "mod::beta", "status": "inductive_valid", "cacheHit": false}
    ]
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check reval.established
    let decided = evaluateRestoredStateRunOutcome(state, reval, currentCtx())
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrInconclusive
    check decided{"runOutcome"}{"basis"}.getStr() == $rbNone
    check decided{"runOutcome"}{"gateVerdict"}.getStr() == $gvFail
    check decided{"runOutcome"}{"readTimeRevalidation"}{"demotedCandidateUnits"}.getInt() == 2
    check decided{"runOutcome"}{"readTimeRevalidation"}{"demotedReusedUnits"}.getInt() == 0
    check decided{"runAccounting"}{"satisfiedByFresh"}.getInt() == 0
    check decided{"runAccounting"}{"satisfiedCount"}.getInt() == 0
    check decided{"runAccounting"}{"pendingCount"}.getInt() == 2
    check decided{"runAccounting"}{"units"}[0]{"verificationOutcome"}.getStr() == $voPending
    check decided{"runAccounting"}{"units"}[0]{"satisfactionSource"}.getStr() == $ssNone
    check "FRESH basis not established for unit mod::alpha" in anomaliesText(decided)
    check computeReportExitCode(decided) == 1

  test "restored verified rows retain PASS(PROVEN), exit 0":
    let state = freshOnlyState(executionIdentityToJson(currentCtx()))
    state["nodeReports"] = %*[
      {"nodeId": "mod::alpha", "status": "verified", "cacheHit": false},
      {"nodeId": "mod::beta", "status": "verified", "cacheHit": false}
    ]
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check reval.established
    let decided = evaluateRestoredStateRunOutcome(state, reval, currentCtx())
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrPass
    check decided{"runOutcome"}{"basis"}.getStr() == $rbProven
    check decided{"runOutcome"}{"gateVerdict"}.getStr() == $gvPass
    check decided{"runOutcome"}{"readTimeRevalidation"}.isNil
    check decided{"runAccounting"}{"satisfiedByFresh"}.getInt() == 2
    check computeReportExitCode(decided) == 0

  test "restored stored counters cannot override pending unit rows":
    let state = freshOnlyState(executionIdentityToJson(currentCtx()))
    state["nodeReports"] = %*[
      {"nodeId": "mod::alpha", "status": "verified", "cacheHit": false},
      {"nodeId": "mod::beta", "status": "verified", "cacheHit": false}
    ]
    for u in state["runAccounting"]["units"].elems:
      u["verificationOutcome"] = %($voPending)
      u["satisfactionSource"] = %($ssNone)
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    let decided = evaluateRestoredStateRunOutcome(state, reval, currentCtx())
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrInconclusive
    check decided{"runOutcome"}{"basis"}.getStr() == $rbNone
    check decided{"runOutcome"}{"gateVerdict"}.getStr() == $gvFail
    let reparsed = runAccountingFromJson(decided{"runAccounting"})
    check reparsed.pendingCount == 2
    check reparsed.satisfiedByFresh == 0
    check decided{"runAccounting"}{"satisfiedByFresh"}.getInt() == 2
    check computeReportExitCode(decided) == 1

# Suite: run-subject read-path comparison
# ---------------------------------------------------------------------------

func runSubject(commit, tree: string; schema = "axiom.run-subject.v1"): JsonNode =
  %*{"schemaVersion": schema, "commit": commit, "tree": tree}

suite "run-subject read-path comparison":
  let commitA = repeat('a', 40)
  let commitB = repeat('b', 40)
  let treeA = repeat('c', 40)
  let treeB = repeat('d', 40)

  test "matching commit and tree → bound":
    let status = compareRunSubject(
      runSubject(commitA, treeA), runSubject(commitA, treeA))
    check status.matchesCurrent
    check status.reasons.len == 0

  test "missing recorded subject → unbound":
    let status = compareRunSubject(nil, runSubject(commitA, treeA))
    check not status.matchesCurrent
    check status.reasons == @["state carries no run subject"]

  test "malformed recorded subject → unbound":
    let status = compareRunSubject(
      runSubject(commitA, treeA, schema = "axiom.run-subject.v0"),
      runSubject(commitA, treeA))
    check not status.matchesCurrent
    check status.reasons ==
      @["state run subject is not a valid axiom.run-subject.v1 envelope"]

  test "unmeasurable current subject → unbound":
    let status = compareRunSubject(runSubject(commitA, treeA), nil)
    check not status.matchesCurrent
    check status.reasons == @["current run subject unmeasurable"]

  test "commit mismatch → unbound":
    let status = compareRunSubject(
      runSubject(commitA, treeA), runSubject(commitB, treeA))
    check not status.matchesCurrent
    check status.reasons == @["run subject commit mismatch"]

  test "tree mismatch → unbound":
    let status = compareRunSubject(
      runSubject(commitA, treeA), runSubject(commitA, treeB))
    check not status.matchesCurrent
    check status.reasons == @["run subject tree mismatch"]

  test "commit and tree mismatch → both reasons":
    let status = compareRunSubject(
      runSubject(commitA, treeA), runSubject(commitB, treeB))
    check not status.matchesCurrent
    check status.reasons ==
      @["run subject commit mismatch", "run subject tree mismatch"]

  test "non-hex recorded subject → unbound":
    let status = compareRunSubject(
      runSubject("UPPER", treeA), runSubject(commitA, treeA))
    check not status.matchesCurrent
    check status.reasons ==
      @["state run subject is not a valid axiom.run-subject.v1 envelope"]

# ---------------------------------------------------------------------------
# Suite: run-subject admission (§17.2)
# ---------------------------------------------------------------------------

suite "run-subject admission (VDA, §17.2 subject binding)":

  test "fresh PASS requires a bound subject on the execution path":
    let acc = runAccountingFromJson(freshOnlyState(nil){"runAccounting"})
    let bound = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: false), false)
    check bound.verdict == vrPass
    check bound.basis == rbProven
    let unbound = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: false), false,
      subjectBound = false)
    check unbound.verdict == vrInconclusive
    check unbound.basis == rbNone
    check gateVerdictProjection(unbound) == gvFail

  test "fresh PASS requires a bound subject on the restored-state path":
    let state = freshOnlyState(executionIdentityToJson(currentCtx()))
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check reval.established
    let decided = evaluateRestoredStateRunOutcome(state, reval,
      subjectBound = false)
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrInconclusive
    check decided{"runOutcome"}{"basis"}.getStr() == $rbNone
    check decided{"runOutcome"}{"gateVerdict"}.getStr() == $gvFail
    check decided{"runOutcome"}{"readTimeRevalidation"}{"established"}.getBool()

  test "subject re-binding demotes a recorded PASS and preserves a match":
    let unboundState = freshOnlyState(executionIdentityToJson(currentCtx()))
    discard applyRestoredStateSubjectBinding(unboundState, false)  # axiom:best-effort(applied in place; state is inspected below)
    check unboundState{"runOutcome"}{"verdict"}.getStr() == $vrInconclusive
    check unboundState{"runOutcome"}{"gateVerdict"}.getStr() == $gvFail

    let boundState = freshOnlyState(executionIdentityToJson(currentCtx()))
    discard applyRestoredStateSubjectBinding(boundState, true)  # axiom:best-effort(applied in place; state is inspected below)
    check boundState{"runOutcome"}{"verdict"}.getStr() == $vrPass
    check boundState{"runOutcome"}{"basis"}.getStr() == $rbProven
    check boundState{"runOutcome"}{"gateVerdict"}.getStr() == $gvPass

  test "subject binding never promotes a non-PASS fact":
    let state = freshOnlyState(executionIdentityToJson(currentCtx()))
    state["runAccounting"]["proofFailedCount"] = %1
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    let decided = evaluateRestoredStateRunOutcome(state, reval,
      subjectBound = true)
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrFail
    # No findingEvidence carrier on this state → no replay-confirmed disproof
    # evidence → FAIL/NONE (never a claimed DISPROVED without the witness).
    check decided{"runOutcome"}{"basis"}.getStr() == $rbNone
    check decided{"runOutcome"}{"gateVerdict"}.getStr() == $gvFail

  test "replay-confirmed findingEvidence re-decides a restored failed state to DISPROVED":
    let state = freshOnlyState(executionIdentityToJson(currentCtx()))
    state["runAccounting"]["proofFailedCount"] = %1
    state["findingEvidence"] = %*{
      "u1": {
        "claimOutcome": "clDisproved", "rowStatus": "failed",
        "machineVerdict": "FAIL", "machineEstablished": true,
        "counterExample": @["replay.subjectGitRef=" & "a".repeat(40),
          "replay.treeMerkle=" & "b".repeat(40), "input.x=1",
          "propertyViolated=(= result x)", "replay.verdict=rvAgree"],
        "quartetPayloadDigest": "5a".repeat(32)}}
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    let decided = evaluateRestoredStateRunOutcome(state, reval,
      subjectBound = true)
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrFail
    check decided{"runOutcome"}{"basis"}.getStr() == $rbDisproved
    check decided{"runOutcome"}{"gateVerdict"}.getStr() == $gvFail

  test "cvUnresolved demotion state (machineEstablished=false) stays FAIL/NONE on read":
    # The reviewer's regression: a failed row whose counterexample failed to
    # replay (cvUnresolved) persists machineEstablished=false and no quartet.
    # The read path must NOT re-decide basis=DISPROVED from proofFailedCount
    # alone: verdict stays FAIL, basis NONE.
    let state = freshOnlyState(executionIdentityToJson(currentCtx()))
    state["runAccounting"]["proofFailedCount"] = %1
    state["findingEvidence"] = %*{
      "u1": {
        "claimOutcome": "clDisproved", "rowStatus": "failed",
        "machineVerdict": "FAIL", "machineEstablished": false,
        "counterExample": newJArray(), "quartetPayloadDigest": ""}}
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    let decided = evaluateRestoredStateRunOutcome(state, reval,
      subjectBound = true)
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrFail
    check decided{"runOutcome"}{"basis"}.getStr() == $rbNone
    check decided{"runOutcome"}{"gateVerdict"}.getStr() == $gvFail
    # applyRestoredStateSubjectBinding keeps the same fail-closed basis.
    discard applyRestoredStateSubjectBinding(decided, true)  # axiom:best-effort(applied in place; state is inspected below)
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrFail
    check decided{"runOutcome"}{"basis"}.getStr() == $rbNone

  test "mixed findingEvidence (one unestablished unit) → FAIL/NONE on read":
    # All-carrier conjunction: any machineEstablished=false entry blocks the
    # DISPROVED basis so (basis=DISPROVED, unit.unresolved) is impossible.
    let state = freshOnlyState(executionIdentityToJson(currentCtx()))
    state["runAccounting"]["proofFailedCount"] = %1
    state["findingEvidence"] = %*{
      "u1": {"claimOutcome": "clDisproved", "rowStatus": "failed",
             "machineVerdict": "FAIL", "machineEstablished": true,
             "counterExample": newJArray(), "quartetPayloadDigest": "5a".repeat(32)},
      "u2": {"claimOutcome": "clDisproved", "rowStatus": "failed",
             "machineVerdict": "FAIL", "machineEstablished": false,
             "counterExample": newJArray(), "quartetPayloadDigest": ""}}
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    let decided = evaluateRestoredStateRunOutcome(state, reval,
      subjectBound = true)
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrFail
    check decided{"runOutcome"}{"basis"}.getStr() == $rbNone

  test "claim-path SATISFIED rows: matching proof output survives, tampered output demotes":
    # Build claimOutputs by evaluating the same pure predicate module the
    # engine/intake path uses: materialise one verified proof record.
    let subjectRepo = "acme/subject"
    let subjectCommit = "0123456789abcdef0123456789abcdef01234567"
    let id = "claim-read-1"
    let specId = sha256Hex("spec|" & id)
    let semanticProfileId = "claim-ir-v2-qfbv-z3"
    let policyId = "apV1"
    let obligationId = "obl:" & semanticProfileId
    let script = "(set-logic QF_BV)\n(set-option :rlimit 30000000)\n" &
      "(declare-fun w () (_ BitVec 64))\n(assert (not (= w w)))\n(check-sat)"
    let scriptDigest = sha256Hex(script)
    let evidenceId = sha256Hex("z3|" & scriptDigest)
    let depId = sha256Hex("mod::target|axiom-claim-ir-v2")
    let subjectId = subjectRepo & "@" & subjectCommit & "#" & id
    let claimId = sha256Hex(subjectId & "|clProved|truetruetruefalsefalse|" &
      specId & "|" & semanticProfileId & "|" & obligationId & "|" & evidenceId &
      "|" & depId & "|" & policyId)
    let co = %*{
      "schemaVersion": "claim-output-v1", "id": id,
      "logic": "axiom-claim-ir-v2", "targets": ["mod::target"],
      "freeVariables": [{"name": "w", "sort": "BV64"}],
      "claimId": claimId, "specDigest": specId, "specificationId": specId,
      "semanticProfileId": semanticProfileId, "policyId": policyId,
      "obligationId": obligationId, "evidenceId": evidenceId,
      "dependencySnapshotId": depId,
      "subjectRepository": subjectRepo, "subjectCommit": subjectCommit,
      "adoptionProvenance": {"kind": "claim-form-agent-proposition",
        "adopted": false, "agentId": "a", "agentVersion": "1",
        "propositionId": id, "sourceFile": "", "sourceLine": 0},
      "claimOutcome": "clProved", "solverStatus": "unsat", "claimReason": "",
      "modelComplete": false, "model": newJArray(),
      "smtScript": script, "smtScriptDigest": scriptDigest,
      "claimCertificate": {
        "schemaVersion": "2", "subjectId": subjectId, "outcome": "clProved",
        "specificationId": specId, "semanticProfileId": semanticProfileId,
        "obligationId": obligationId, "evidenceId": evidenceId,
        "dependencySnapshotId": depId, "policyId": policyId,
        "smtHash": "", "proofArtifactDigest": "",
        "identityDigest": sha256Hex(specId & "|" & semanticProfileId & "|" & policyId),
        "assurance": {"specificationAuthority": true, "translationTrust": true,
          "solverEvidence": true, "replayability": false, "kernelChecking": false},
        "claimId": claimId, "legacyStatus": "certZ3Verified"}}
    check claimProofEstablished(co)
    var state = %*{
      executionIdentityKey: executionIdentityToJson(currentCtx()),
      "blockedNodes": [],
      "claimOutputs": [co],
      "runAccounting": {
        "requiredCount": 1, "notRequiredCount": 0, "unresolvedDecisionCount": 0,
        "satisfiedCount": 1, "unsatisfiedCount": 0, "pendingCount": 0,
        "contestedCount": 0, "satisfiedByFresh": 1, "satisfiedByReused": 0,
        "preSievedCount": 0, "attemptedCount": 1, "notAttemptedCount": 0,
        "freshExecutionCount": 1, "executedCount": 1,
        "proofFailedCount": 0, "timeoutUnsatCount": 0,
        "reuseEligibleRowCount": 0, "reuseRejectedRowCount": 0,
        "units": [%*{"unitId": "claim:" & id,
          "requirementDecision": $rdRequired,
          "verificationOutcome": $voSatisfied,
          "consistency": $csConsistent,
          "executionEvidence": $eeAttempted,
          "satisfactionSource": $ssFresh}],
        "anomalies": [], "derivations": []},
      "runOutcome": runOutcomeBlock(vrPass, rbProven)}
    let reval = revalidateRestoredStateIdentity(state, currentCtx())
    check reval.established
    var decided = evaluateRestoredStateRunOutcome(state, reval, currentCtx(),
      subjectBound = true)
    check decided{"runOutcome"}{"verdict"}.getStr() == $vrPass
    check decided{"runOutcome"}{"basis"}.getStr() == $rbProven
    check decided{"runOutcome"}{"evidenceClass"}.getStr() == "solver-proof"
    # Tampered persisted output: demote the claim satisfaction → INCONCLUSIVE.
    var tampered = %*{
      executionIdentityKey: executionIdentityToJson(currentCtx()),
      "blockedNodes": [], "claimOutputs": [co],
      "runAccounting": decided{"runAccounting"},
      "runOutcome": decided{"runOutcome"}}
    tampered["claimOutputs"][0]["claimCertificate"]["outcome"] = %"clDisproved"
    let reval2 = revalidateRestoredStateIdentity(tampered, currentCtx())
    let demoted = evaluateRestoredStateRunOutcome(tampered, reval2, currentCtx(),
      subjectBound = true)
    check demoted{"runOutcome"}{"verdict"}.getStr() == $vrInconclusive
    check demoted{"runOutcome"}{"basis"}.getStr() == $rbNone
    check demoted{"runOutcome"}{"readTimeRevalidation"}{"demotedClaimUnits"}.getInt() == 1
    # Missing claimOutputs entirely: same fail-closed demotion.
    var missing = freshOnlyState(executionIdentityToJson(currentCtx()))
    missing["runAccounting"]["units"] = %*[%*{"unitId": "claim:" & id,
      "requirementDecision": $rdRequired, "verificationOutcome": $voSatisfied,
      "consistency": $csConsistent, "executionEvidence": $eeAttempted,
      "satisfactionSource": $ssFresh}]
    missing["runAccounting"]["requiredCount"] = %1
    missing["runAccounting"]["notRequiredCount"] = %0
    missing["runAccounting"]["satisfiedCount"] = %1
    missing["runAccounting"]["satisfiedByFresh"] = %1
    missing["runAccounting"]["pendingCount"] = %0
    missing["runAccounting"]["attemptedCount"] = %1
    missing["runAccounting"]["notAttemptedCount"] = %0
    let reval3 = revalidateRestoredStateIdentity(missing, currentCtx())
    let missingDecided = evaluateRestoredStateRunOutcome(missing, reval3,
      currentCtx(), subjectBound = true)
    check missingDecided{"runOutcome"}{"verdict"}.getStr() == $vrInconclusive
    check missingDecided{"runOutcome"}{"basis"}.getStr() == $rbNone

{.pop.}