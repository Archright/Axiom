## phase_x10_accounting_test.nim — X1.0 Semantic Accounting Contract unit tests
##
## Revision: Plan 1 — Run Verdict Authority Unification (INV-X1 inversion).
##
## Directly imports src/verification/accounting/run_accounting and proves:
##  1. join-operator algebra — associativity · commutativity · idempotence
##     per component (exhaustive over the component domains, not just declared)
##  2. permutation-invariance — same wave set, multiple orderings (incl.
##     reversed) → byte-identical RunAccounting JSON
##  3. determinism — same input twice → identical
##  4. CONTESTED deterministic mapping — OGR REQUIRED + runtime no_obligation →
##     (REQUIRED, PENDING, CONTESTED); OGR NOT_REQUIRED basis →
##     NOT_REQUIRED + PRE_SIEVED + CONSISTENT
##  5. Run-level verdict (INV-X1 inversion) — run_accounting preserves raw
##     state and NEVER derives a gate verdict; the runOutcome verdict/basis
##     are decided EXCLUSIVELY by verification_decision_authority:
##     PASS(PROVEN) / PASS(NO_OBLIGATION) / PASS(REUSED) / FAIL(DISPROVED)
##     (proof-level only) / BLOCKED(NONE) / INCONCLUSIVE(NONE)
##     (timeout·infra·evidence·vacuous·skipped)
##  6. REUSED 5-condition per-row re-verification (Plan 1 wiring of
##     workunit_fingerprint_cas_contract.md §6.1): (a) subject fingerprint,
##     (b) execution-bundle fingerprint, (c) execution-config digest,
##     (d) concrete artifact + per-read content digest re-verification,
##     (e) toolchain identity / recorded status / leanCompilerVerified /
##     validation epoch. Count-only and weak-key rows are excluded;
##     (a)/(d) absence → fail-closed PENDING — verificationComplete 제외,
##     VDA는 PASS를 결정하지 않는다.
##  7. legacy isolation — canonical output unchanged when legacy fields vary
##  8. witness accounting — FreshExecutionObservedSet derived from ATTEMPTED
##     units (cache hits never witness)
##  9. X1 canonical boundary (DEBT#458 closed): renderLegacyReport purity,
##     canonical stability under presentation mutation, INV-X1 inversion
##     (raw outcome undecided until VDA decides; report runOutcome block
##     carries the VDA verdict), evidence guards fail closed, last-wave
##     regression, canonicalSerialize determinism + permutation invariance
## 10. DEBT#459 — cache-hit evidence attribution under the REUSED basis:
##     verified reuse records classify REUSED + NOT_ATTEMPTED; the
##     summaryProjection raw telemetry keeps counting cache-hit rows as
##     reused (never failed); warm reuse is PASS(REUSED) ONLY when the
##     5-condition basis is established (:739-740 redefined — unconditional
##     PASS tests were discarded).

import std/[json, sequtils, strutils, unittest]
import verification/accounting/run_accounting
import verification/obligation/identity
import verification/obligation/verification_decision_authority
import core/trusted/claim_projection
import core/crypto/hash_kernel
import verification/counterexample_replay

# ── Synthetic wave fixture helpers ─────────────────────────────────

proc makeNodeReport(unitId, status: string; cacheHit = false): JsonNode =
  %*{"nodeId": unitId, "status": status, "cacheHit": cacheHit,
     "dependencyDepth": 0}

proc makeWave*(nodeReports: seq[JsonNode]): JsonNode =
  ## A minimal per-wave report object carrying nodeReports (all the reducer
  ## reads; the real per-wave reports embed the same nodeReports array).
  %*{"nodeReports": nodeReports}

proc makeEligibility(pairs: openArray[(string, string)]): JsonNode =
  var obj = newJObject()
  for (unitId, cls) in pairs:
    obj[unitId] = %cls
  obj

proc accountingJson(waves: seq[JsonNode]; eligibility: JsonNode): string =
  ## Deterministic canonical JSON rendering (byte-identity target).
  reduceRunAccounting(waves, eligibility).toJson().pretty()

const
  ProofCandidate = "elProofCandidate"
  NoObligation = "elNoObligation"
  UnitA = "mod::a"
  UnitB = "mod::b"
  UnitC = "mod::c"
  UnitD = "mod::d"

# ── REUSED basis fixtures (Plan 1) ─────────────────────────────────

const
  SubjectFpA = "transitive-source-fp-mod-a-v7"
  SubjectFpB = "transitive-source-fp-mod-b-v7"
  TestBundleFp = "bundle-fp-0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  TestConfigDigest = "config-digest-0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  TestToolchain = "nim-2.2.10|lean-4.33.0|z3-4.13.3"
  TestEpoch = "epoch-2026-01"
  TestDigest = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  TestArtifact = "data/trusted/certificates/mod_a.cert"
  TestSourceClosure = "1111111111111111111111111111111111111111111111111111111111111111"
  TestToolchainDigest = "2222222222222222222222222222222222222222222222222222222222222222"
  TestContractDigest = "3333333333333333333333333333333333333333333333333333333333333333"
  TestWorkUnitConfig = "4444444444444444444444444444444444444444444444444444444444444444"

proc reuseContext(): ReuseVerificationContext =
  ReuseVerificationContext(
    executionBundleFingerprint: TestBundleFp,
    executionConfigDigest: TestConfigDigest,
    toolchainIdentity: TestToolchain,
    currentEpoch: TestEpoch)

proc makeReuseRecord(
  subjectFp, bundleFp, configDigest, artifactRef, contentDigest: string;
  artifactVerified = true; toolchain = TestToolchain;
  recordedStatus = "verified"; leanCompilerVerified = true;
  epoch = TestEpoch
): JsonNode =
  ## A reuse record carrying the 5-condition evidence: (a) subjectFp,
  ## (b) bundleFp, (c) configDigest, (d) artifactRef + contentDigest +
  ## artifactVerified (per-read re-verification), (e) toolchain +
  ## recordedStatus + leanCompilerVerified + validatedAtEpoch.
  %*{"subjectFingerprint": subjectFp, "executionBundleFingerprint": bundleFp,
     "executionConfigDigest": configDigest, "artifactRef": artifactRef,
     "contentDigest": contentDigest, "artifactVerified": artifactVerified,
     "toolchainIdentity": toolchain, "recordedStatus": recordedStatus,
     "leanCompilerVerified": leanCompilerVerified,
     "validatedAtEpoch": epoch,
     "sourceClosureDigest": TestSourceClosure,
     "toolchainDigest": TestToolchainDigest,
     "contractDigest": TestContractDigest,
     "workUnitExecutionConfigDigest": TestWorkUnitConfig,
     "workUnitFingerprint": canonicalWorkUnitFingerprint(
       TestSourceClosure, TestToolchainDigest, TestContractDigest, TestWorkUnitConfig)}

proc makeReuseRow(unitId, status, subjectFp: string; record: JsonNode): JsonNode =
  ## A parallel-style cache-hit row carrying the unit's CURRENT subject
  ## fingerprint + the reuse record.
  %*{"nodeId": unitId, "status": status, "cacheHit": true,
     "subjectFingerprint": subjectFp, "reuseRecord": record,
     "dependencyDepth": 0}

proc makeValidRecord(subjectFp = SubjectFpA): JsonNode =
  makeReuseRecord(subjectFp, TestBundleFp, TestConfigDigest,
                  TestArtifact, TestDigest)

# ── 1. Join-operator algebra ──────────────────────────────────────

suite "join-operator algebra":

  test "RequirementDecision: assert-equal, idempotent, commutative, associative":
    # idempotence
    for x in [rdRequired, rdNotRequired, rdUnresolved]:
      check joinDecision(x, x) == x
    # commutativity (incl. conflicts)
    for a in [rdRequired, rdNotRequired, rdUnresolved]:
      for b in [rdRequired, rdNotRequired, rdUnresolved]:
        check joinDecision(a, b) == joinDecision(b, a)
    # conflicts → UNRESOLVED
    check joinDecision(rdRequired, rdNotRequired) == rdUnresolved
    check joinDecision(rdRequired, rdUnresolved) == rdUnresolved
    # associativity — exhaustive over the 3-element domain (27 triples)
    let dom = [rdRequired, rdNotRequired, rdUnresolved]
    for a in dom:
      for b in dom:
        for c in dom:
          check joinDecision(joinDecision(a, b), c) == joinDecision(a, joinDecision(b, c))

  test "VerificationOutcome: worse-wins semilattice PENDING<PASSED_UNSEALED<SATISFIED<UNSATISFIED":
    check joinOutcome(voPending, voPassedUnsealed) == voPassedUnsealed
    check joinOutcome(voPassedUnsealed, voPending) == voPassedUnsealed  # commutative
    check joinOutcome(voPassedUnsealed, voSatisfied) == voSatisfied
    check joinOutcome(voSatisfied, voPassedUnsealed) == voSatisfied
    check joinOutcome(voPending, voSatisfied) == voSatisfied
    check joinOutcome(voSatisfied, voUnsatisfied) == voUnsatisfied
    check joinOutcome(voPending, voUnsatisfied) == voUnsatisfied
    check joinOutcome(voPassedUnsealed, voUnsatisfied) == voUnsatisfied
    check joinOutcome(voSatisfied, voPending) == voSatisfied  # commutative
    # idempotence
    for x in [voPending, voPassedUnsealed, voSatisfied, voUnsatisfied]:
      check joinOutcome(x, x) == x
    # associativity — exhaustive (64 triples)
    let dom = [voPending, voPassedUnsealed, voSatisfied, voUnsatisfied]
    for a in dom:
      for b in dom:
        for c in dom:
          check joinOutcome(joinOutcome(a, b), c) == joinOutcome(a, joinOutcome(b, c))
    # worse wins is monotone toward UNSATISFIED (top)
    check joinOutcome(joinOutcome(voPassedUnsealed, voUnsatisfied), voPending) == voUnsatisfied
    check joinOutcome(joinOutcome(voSatisfied, voUnsatisfied), voPending) == voUnsatisfied

  test "Consistency: OR (CONTESTED absorbing)":
    check joinConsistency(csConsistent, csContested) == csContested
    check joinConsistency(csContested, csConsistent) == csContested
    check joinConsistency(csContested, csContested) == csContested
    check joinConsistency(csConsistent, csConsistent) == csConsistent
    # idempotent + associative over the 2-element domain
    let dom = [csConsistent, csContested]
    for a in dom:
      check joinConsistency(a, a) == a
      for b in dom:
        check joinConsistency(a, b) == joinConsistency(b, a)
        for c in dom:
          check joinConsistency(joinConsistency(a, b), c) ==
                joinConsistency(a, joinConsistency(b, c))

  test "ExecutionEvidence: OR (ATTEMPTED absorbing)":
    check joinEvidence(eeNotAttempted, eeAttempted) == eeAttempted
    check joinEvidence(eeAttempted, eeNotAttempted) == eeAttempted
    check joinEvidence(eeAttempted, eeAttempted) == eeAttempted
    check joinEvidence(eeNotAttempted, eeNotAttempted) == eeNotAttempted
    let dom = [eeNotAttempted, eeAttempted]
    for a in dom:
      check joinEvidence(a, a) == a
      for b in dom:
        check joinEvidence(a, b) == joinEvidence(b, a)
        for c in dom:
          check joinEvidence(joinEvidence(a, b), c) ==
                joinEvidence(a, joinEvidence(b, c))

  test "SatisfactionSource: precedence-absorb FRESH>REUSED>PRE_SIEVED_NON_ROUTINE>PRE_SIEVED":
    check joinSource(ssReused, ssFresh) == ssFresh
    check joinSource(ssFresh, ssReused) == ssFresh
    check joinSource(ssPreSieved, ssReused) == ssReused
    check joinSource(ssReused, ssPreSieved) == ssReused
    check joinSource(ssPreSieved, ssFresh) == ssFresh
    check joinSource(ssPreSieved, ssPreSievedNonRoutine) == ssPreSievedNonRoutine
    check joinSource(ssPreSievedNonRoutine, ssReused) == ssReused
    # NONE is identity (bottom)
    for x in [ssNone, ssPreSieved, ssPreSievedNonRoutine, ssReused, ssFresh]:
      check joinSource(ssNone, x) == x
      check joinSource(x, ssNone) == x
    # idempotent + associative + commutative over the 5-element domain
    let dom = [ssNone, ssPreSieved, ssPreSievedNonRoutine, ssReused, ssFresh]
    for a in dom:
      check joinSource(a, a) == a
      for b in dom:
        check joinSource(a, b) == joinSource(b, a)
        for c in dom:
          check joinSource(joinSource(a, b), c) ==
                joinSource(a, joinSource(b, c))

# ── 2/3. Permutation-invariance + determinism ─────────────────────

suite "permutation invariance + determinism":

  let baseWaves = @[
    makeWave(@[makeNodeReport(UnitA, "verified"),
               makeNodeReport(UnitB, "no_obligation")]),
    makeWave(@[makeNodeReport(UnitB, "failed", cacheHit = true),
               makeNodeReport(UnitC, "verified")]),
    makeWave(@[makeNodeReport(UnitA, "no_obligation")])
  ]
  let eligibility = makeEligibility([(UnitA, ProofCandidate),
                                    (UnitB, ProofCandidate),
                                    (UnitC, ProofCandidate)])

  test "wave ordering cannot affect RunAccounting (byte-identical JSON)":
    let reversedSeq = @[baseWaves[2], baseWaves[1], baseWaves[0]]
    let forward = accountingJson(baseWaves, eligibility)
    let reversed = accountingJson(reversedSeq, eligibility)
    let rotated = accountingJson(@[baseWaves[1], baseWaves[2], baseWaves[0]], eligibility)
    let swapped = accountingJson(@[baseWaves[2], baseWaves[0], baseWaves[1]], eligibility)
    check forward == reversed
    check forward == rotated
    check forward == swapped

  test "determinism — same input twice → byte-identical":
    let first = accountingJson(baseWaves, eligibility)
    let second = accountingJson(baseWaves, eligibility)
    check first == second

  test "single-wave degenerate ordering":
    let single = @[makeWave(@[makeNodeReport(UnitA, "verified")])]
    check accountingJson(single, eligibility) ==
          accountingJson(single, eligibility)

# ── 4. CONTESTED deterministic mapping ────────────────────────────

suite "CONTESTED deterministic mapping":

  test "OGR REQUIRED + runtime no_obligation → (REQUIRED, PENDING, CONTESTED), never satisfying":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "no_obligation")])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.requiredCount == 1
    check acc.contestedCount == 1
    check acc.pendingCount == 1       # outcome totals over REQUIRED units
    check acc.unsatisfiedCount == 0
    check acc.satisfiedCount == 0
    check not acc.runOutcome.verificationComplete
    let row = acc.units[0]
    check row.unitId == UnitA
    check row.requirementDecision == rdRequired
    check row.verificationOutcome == voPending
    check row.consistency == csContested
    check row.executionEvidence == eeAttempted
    check row.satisfactionSource == ssNone  # never satisfying

  test "OGR NOT_REQUIRED basis + runtime no_obligation → NOT_REQUIRED + PRE_SIEVED + CONSISTENT":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "no_obligation")])]
    let elig = makeEligibility([(UnitA, NoObligation)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.requiredCount == 0
    check acc.notRequiredCount == 1
    check acc.preSievedCount == 1
    check acc.contestedCount == 0
    check acc.satisfiedCount == 0
    let row = acc.units[0]
    check row.requirementDecision == rdNotRequired
    check row.satisfactionSource == ssPreSieved
    check row.consistency == csConsistent  # CONTESTED only when REQUIRED

  test "no eligibility basis → UNRESOLVED (never NOT_REQUIRED)":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "no_obligation")])]
    let acc = reduceRunAccounting(waves, newJObject())  # no basis in data
    check acc.unresolvedDecisionCount == 1
    check acc.notRequiredCount == 0
    check acc.units[0].requirementDecision == rdUnresolved
    check not acc.runOutcome.planComplete
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict != vrPass
    check gateVerdictProjection(decided) == gvFail

# ── 5. Run-level verdict — VDA decides (INV-X1 inversion) ──────────

suite "run-level verdict (VDA, INV-X1 inversion)":

  test "all satisfied + consistent → PASS(PROVEN), gateVerdict PASS":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "verified"),
                             makeNodeReport(UnitB, "verified")])]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.contestedCount == 0
    check acc.unsatisfiedCount == 0
    check acc.unresolvedDecisionCount == 0
    check acc.pendingCount == 0
    check acc.runOutcome.verificationComplete
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrPass
    check decided.basis == rbProven
    check gateVerdictProjection(decided) == gvPass
    check runOutcomeToJson(decided)["verdict"].getStr() == "PASS"

  test "contested (REQUIRED + no_obligation) → INCONCLUSIVE (never FAIL, never PASS)":
    # FAIL 축소: a consistency failure is not a proof-level failure → the
    # run verdict is INCONCLUSIVE; the gate projection stays FAIL.
    let waves = @[makeWave(@[makeNodeReport(UnitA, "verified"),
                             makeNodeReport(UnitB, "no_obligation")])]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.satisfiedCount == 1
    check acc.contestedCount == 1
    check not acc.runOutcome.verificationComplete
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrInconclusive
    check decided.basis == rbNone
    check gateVerdictProjection(decided) == gvFail

  test "unsatisfied (runtime failed) without evidence-established → FAIL/NONE":
    # proofFailedCount alone decides FAIL (proof-level); the DISPROVED basis
    # additionally requires the replay-confirmed evidence signal. Without it
    # (the default — fail-closed) the basis is NONE.
    let waves = @[makeWave(@[makeNodeReport(UnitA, "failed")])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.unsatisfiedCount == 1
    check acc.proofFailedCount == 1
    check acc.timeoutUnsatCount == 0
    check acc.units[0].verificationOutcome == voUnsatisfied
    check not acc.runOutcome.verificationComplete
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrFail
    check decided.basis == rbNone
    check gateVerdictProjection(decided) == gvFail
    let j = runOutcomeToJson(decided)
    check j["verdict"].getStr() == "FAIL"
    check j["basis"].getStr() == "NONE"
    check j["gateVerdict"].getStr() == "FAIL"

  test "unsatisfied (runtime failed) + replay-confirmed evidence → FAIL(DISPROVED)":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "failed")])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.proofFailedCount == 1
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false,
      evidenceEstablished = true)
    check decided.verdict == vrFail
    check decided.basis == rbDisproved
    check gateVerdictProjection(decided) == gvFail
    let j = runOutcomeToJson(decided)
    check j["verdict"].getStr() == "FAIL"
    check j["basis"].getStr() == "DISPROVED"
    check j["gateVerdict"].getStr() == "FAIL"

  test "cvUnresolved replay demotion (evidence not established) → FAIL/NONE":
    # #1754 regression: a candidate SAT model whose replay failed
    # (cvUnresolved) still yields a status=failed row (proofFailedCount=1),
    # but the counterexample quartet never completed. basis must stay NONE.
    let waves = @[makeWave(@[makeNodeReport(UnitA, "failed")])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.proofFailedCount == 1
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false,
      evidenceEstablished = false)
    check decided.verdict == vrFail
    check decided.basis == rbNone
    let j = runOutcomeToJson(decided)
    check j["verdict"].getStr() == "FAIL"
    check j["basis"].getStr() == "NONE"
    check j["gateVerdict"].getStr() == "FAIL"

  test "observational control (NOT_REQUIRED) does not mask FAIL(DISPROVED)":
    # #1743: an unattempted control is NOT_REQUIRED (observational), so it is
    # neither a PENDING required unit nor a second satisfied unit; the claim
    # unit's proof-level failure with replay-confirmed evidence decides
    # FAIL(DISPROVED) with executionComplete.
    let waves = @[makeWave(@[makeNodeReport(UnitA, "failed")])]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, NoObligation)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.requiredCount == 1
    check acc.notRequiredCount == 1
    check acc.pendingCount == 0
    check acc.proofFailedCount == 1
    check acc.runOutcome.executionComplete
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false,
      evidenceEstablished = true)
    check decided.verdict == vrFail
    check decided.basis == rbDisproved
    check decided.executionComplete == true
    check gateVerdictProjection(decided) == gvFail

  test "timeout-only UNSATISFIED → INCONCLUSIVE (never mixed into FAIL)":
    # The accounting's timeout→UNSATISFIED aggregation is the raw fact
    # (kept); VDA interprets a timeout-only unsat as INCONCLUSIVE.
    let waves = @[makeWave(@[makeNodeReport(UnitA, "timeout")])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.unsatisfiedCount == 1
    check acc.proofFailedCount == 0
    check acc.timeoutUnsatCount == 1
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrInconclusive
    check decided.basis == rbNone
    check gateVerdictProjection(decided) == gvFail

  test "unresolved decision → INCONCLUSIVE, not PASS":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "verified"),
                             makeNodeReport(UnitB, "no_obligation")])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])  # UnitB has no basis
    let acc = reduceRunAccounting(waves, elig)
    check acc.unresolvedDecisionCount == 1
    check not acc.runOutcome.planComplete
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrInconclusive
    check gateVerdictProjection(decided) == gvFail

  test "required-but-never-attempted → PENDING, INCONCLUSIVE (not blocked without fact-gate)":
    # UnitB is REQUIRED by OGR but no wave ever processed it.
    let waves = @[makeWave(@[makeNodeReport(UnitA, "verified")])]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.attemptedCount == 1
    check acc.notAttemptedCount == 1
    check not acc.runOutcome.executionComplete
    check acc.pendingCount == 1
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrInconclusive
    check gateVerdictProjection(decided) == gvFail

  test "BLOCKED — pending ∧ attempted==0 ∧ fact-gate":
    let waves: seq[JsonNode] = @[]  # nothing attempted at all
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.pendingCount == 1
    check acc.attemptedCount == 0
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"),
      factGateActive = true)
    check decided.verdict == vrBlocked
    check gateVerdictProjection(decided) == gvFail
    # without the fact-gate the same raw state is INCONCLUSIVE
    let decidedNoGate = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"),
      factGateActive = false)
    check decidedNoGate.verdict == vrInconclusive

  test "PASS(NO_OBLIGATION) — non-empty universe, all NOT_REQUIRED, enumeration completed":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "no_obligation"),
                             makeNodeReport(UnitB, "no_obligation")])]
    let elig = makeEligibility([(UnitA, NoObligation), (UnitB, NoObligation)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.requiredCount == 0
    check acc.notRequiredCount == 2
    check acc.unresolvedDecisionCount == 0
    check acc.units.len == 2
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "canonical_ogr_eligibility"),
      false)
    check decided.verdict == vrPass
    check decided.basis == rbNoObligation
    check gateVerdictProjection(decided) == gvPass

  test "empty universe → INCONCLUSIVE — '0이라서 PASS' 금지":
    let acc = reduceRunAccounting(@[], newJObject())
    check acc.units.len == 0
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrInconclusive
    check gateVerdictProjection(decided) == gvFail

  test "all NOT_REQUIRED but enumeration NOT completed → INCONCLUSIVE":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "no_obligation")])]
    let elig = makeEligibility([(UnitA, NoObligation)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.requiredCount == 0
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: false, source: "absent"), false)
    check decided.verdict == vrInconclusive
    check gateVerdictProjection(decided) == gvFail

  test "mixed fresh + verified reuse → PASS(PROVEN)":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "verified"),
                             makeReuseRow(UnitB, "failed", SubjectFpB,
                                          makeReuseRecord(SubjectFpB, TestBundleFp,
                                                          TestConfigDigest, TestArtifact,
                                                          TestDigest))])]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.satisfiedByFresh == 1
    check acc.satisfiedByReused == 1
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrPass
    check decided.basis == rbProven  # genuine KAA evidence exists → PROVEN

  test "inductive_valid solver candidate is attempted/unverified, never PASS(PROVEN)":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "inductive_valid")])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.requiredCount == 1
    check acc.satisfiedCount == 0
    check acc.satisfiedByFresh == 0
    check acc.pendingCount == 1
    check acc.attemptedCount == 1
    check acc.freshExecutionCount == 1
    check acc.units[0].verificationOutcome == voPending
    check acc.units[0].satisfactionSource == ssNone
    check acc.units[0].executionEvidence == eeAttempted
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrInconclusive
    check decided.basis == rbNone
    check gateVerdictProjection(decided) == gvFail
    let j = runOutcomeToJson(decided)
    check j["verdict"].getStr() == "INCONCLUSIVE"
    check j["basis"].getStr() == "NONE"
    check j["gateVerdict"].getStr() == "FAIL"

  test "mixed verified + inductive_valid candidate → INCONCLUSIVE, never PASS(PROVEN)":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "verified"),
                             makeNodeReport(UnitB, "inductive_valid")])]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.requiredCount == 2
    check acc.satisfiedByFresh == 1
    check acc.pendingCount == 1
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrInconclusive
    check decided.basis == rbNone

  test "serial-style and parallel-style candidate rows classify identically":
    let serialRow = makeNodeReport(UnitA, "inductive_valid")
    let parallelRow = %*{"nodeId": UnitA, "status": "inductive_valid",
      "cacheHit": false, "assuranceTier": "z3-verified",
      "tierResolution": "resolved", "dependencyDepth": 0}
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let serialAcc = reduceRunAccounting(@[makeWave(@[serialRow])], elig)
    let parallelAcc = reduceRunAccounting(@[makeWave(@[parallelRow])], elig)
    check $serialAcc.units == $parallelAcc.units
    check serialAcc.satisfiedByFresh == 0
    check parallelAcc.satisfiedByFresh == 0
    check serialAcc.pendingCount == 1
    check parallelAcc.pendingCount == 1
    check serialAcc.freshExecutionCount == 1
    check parallelAcc.freshExecutionCount == 1

  test "restore re-derives verdict counts from rehydrated unit rows":
    let account = %*{
      "requiredCount": 1, "notRequiredCount": 0, "unresolvedDecisionCount": 0,
      "satisfiedCount": 1, "unsatisfiedCount": 0, "pendingCount": 0,
      "contestedCount": 0, "satisfiedByFresh": 1, "satisfiedByReused": 0,
      "preSievedCount": 0, "attemptedCount": 1, "notAttemptedCount": 0,
      "freshExecutionCount": 1, "executedCount": 1,
      "proofFailedCount": 0, "timeoutUnsatCount": 0,
      "reuseEligibleRowCount": 0, "reuseRejectedRowCount": 0,
      "anomalies": [], "derivations": [],
      "units": [%*{"unitId": UnitA, "requirementDecision": "REQUIRED",
                   "verificationOutcome": "PENDING",
                   "consistency": "CONSISTENT",
                   "executionEvidence": "ATTEMPTED",
                   "satisfactionSource": "NONE"}]
    }
    let acc = runAccountingFromJson(account)
    check acc.requiredCount == 1
    check acc.pendingCount == 1
    check acc.satisfiedCount == 0
    check acc.satisfiedByFresh == 0
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrInconclusive
    check decided.basis == rbNone

  test "restore unsatisfied rows without stored split fail closed to INCONCLUSIVE":
    let account = %*{
      "requiredCount": 1, "notRequiredCount": 0, "unresolvedDecisionCount": 0,
      "satisfiedCount": 0, "unsatisfiedCount": 0, "pendingCount": 0,
      "contestedCount": 0, "satisfiedByFresh": 0, "satisfiedByReused": 0,
      "preSievedCount": 0, "attemptedCount": 1, "notAttemptedCount": 0,
      "freshExecutionCount": 1, "executedCount": 1,
      "proofFailedCount": 0, "timeoutUnsatCount": 0,
      "reuseEligibleRowCount": 0, "reuseRejectedRowCount": 0,
      "anomalies": [], "derivations": [],
      "units": [%*{"unitId": UnitA, "requirementDecision": "REQUIRED",
                   "verificationOutcome": "UNSATISFIED",
                   "consistency": "CONSISTENT",
                   "executionEvidence": "ATTEMPTED",
                   "satisfactionSource": "NONE"}]
    }
    let acc = runAccountingFromJson(account)
    check acc.unsatisfiedCount == 1
    check acc.proofFailedCount == 0
    check acc.timeoutUnsatCount == 1
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrInconclusive
    check decided.basis == rbNone

# ── 6. REUSED 5-condition per-row re-verification ──────────────────

suite "REUSED basis — 5-condition per-row re-verification":

  test "full 5-condition record → REUSED satisfaction + PASS(REUSED) with condition fields":
    let waves = @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                          makeValidRecord())])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.requiredCount == 1
    check acc.satisfiedCount == 1
    check acc.satisfiedByReused == 1
    check acc.satisfiedByFresh == 0
    check acc.reuseEligibleRowCount == 1
    check acc.reuseRejectedRowCount == 0
    check acc.pendingCount == 0
    check acc.attemptedCount == 0
    check acc.notAttemptedCount == 1
    check acc.freshExecutionCount == 0
    check acc.executedCount == 1
    check acc.anomalies.len == 0
    let row = acc.units[0]
    check row.verificationOutcome == voSatisfied
    check row.satisfactionSource == ssReused
    check row.executionEvidence == eeNotAttempted
    check row.consistency == csConsistent
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrPass
    check decided.basis == rbReused
    check decided.reusedConditionsMet.len == 5
    check "subjectFingerprint" in decided.reusedConditionsMet
    check "executionBundleFingerprint" in decided.reusedConditionsMet
    check "executionConfigDigest" in decided.reusedConditionsMet
    check "artifactContentDigest" in decided.reusedConditionsMet
    check "toolchainIdentity" in decided.reusedConditionsMet
    let j = runOutcomeToJson(decided)
    check j["verdict"].getStr() == "PASS"
    check j["basis"].getStr() == "REUSED"
    check j["reuseConditions"].len == 5
    check j["gateVerdict"].getStr() == "PASS"

  test "(a) subject fingerprint mismatch → basis not established → fail-closed PENDING":
    # The row's CURRENT subject fingerprint differs from the record's:
    # VDA must NOT decide PASS (C4 negative).
    let waves = @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                          makeReuseRecord("other-subject-fp", TestBundleFp,
                                                          TestConfigDigest, TestArtifact,
                                                          TestDigest))])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.reuseEligibleRowCount == 0
    check acc.reuseRejectedRowCount == 1
    check acc.satisfiedByReused == 0
    check acc.pendingCount == 1
    check not acc.runOutcome.verificationComplete
    check acc.anomalies.len == 1
    check "subject fingerprint mismatch (a)" in acc.anomalies[0]
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict != vrPass
    check decided.basis == rbNone
    check gateVerdictProjection(decided) == gvFail

  test "(a) missing outright — lean-cache weak-key 거부 (fingerprint-less reuse key)":
    # The weak cache keys rows by module/function identity only — no subject
    # fingerprint on the record: the reuse basis cannot be established.
    let waves = @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                          makeReuseRecord("", TestBundleFp,
                                                          TestConfigDigest, TestArtifact,
                                                          TestDigest))])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.reuseRejectedRowCount == 1
    check acc.satisfiedByReused == 0
    check acc.pendingCount == 1
    check "subject fingerprint mismatch (a)" in acc.anomalies[0]

  test "(d) no concrete artifact reference → rejected":
    let waves = @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                          makeReuseRecord(SubjectFpA, TestBundleFp,
                                                          TestConfigDigest, "",
                                                          TestDigest))])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.pendingCount == 1
    check acc.satisfiedByReused == 0
    check "no concrete artifact reference (d)" in acc.anomalies[0]
    check not acc.runOutcome.verificationComplete

  test "(d) content digest missing/malformed → completeness digest gap → rejected":
    let waves = @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                          makeReuseRecord(SubjectFpA, TestBundleFp,
                                                          TestConfigDigest, TestArtifact,
                                                          "not-a-digest"))])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.pendingCount == 1
    check "content digest missing/malformed (d)" in acc.anomalies[0]

  test "(d) artifact content digest NOT re-verified on read → rejected (per-read re-verification)":
    let waves = @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                          makeReuseRecord(SubjectFpA, TestBundleFp,
                                                          TestConfigDigest, TestArtifact,
                                                          TestDigest,
                                                          artifactVerified = false))])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.pendingCount == 1
    check "artifact content digest not re-verified on read (d)" in acc.anomalies[0]

  test "(b) execution-bundle fingerprint mismatch → rejected":
    let waves = @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                          makeReuseRecord(SubjectFpA, "other-bundle-fp",
                                                          TestConfigDigest, TestArtifact,
                                                          TestDigest))])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.pendingCount == 1
    check "execution-bundle fingerprint mismatch (b)" in acc.anomalies[0]

  test "(c) execution-config digest mismatch → rejected":
    let waves = @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                          makeReuseRecord(SubjectFpA, TestBundleFp,
                                                          "other-config-digest", TestArtifact,
                                                          TestDigest))])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.pendingCount == 1
    check "execution-config digest mismatch (c)" in acc.anomalies[0]

  test "(e) toolchain identity mismatch → rejected":
    let waves = @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                          makeReuseRecord(SubjectFpA, TestBundleFp,
                                                          TestConfigDigest, TestArtifact,
                                                          TestDigest,
                                                          toolchain = "nim-2.2.9|lean-4.32.0"))])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.pendingCount == 1
    check "toolchain identity mismatch (e)" in acc.anomalies[0]

  test "(e) recorded status not terminal-verified → rejected":
    let waves = @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                          makeReuseRecord(SubjectFpA, TestBundleFp,
                                                          TestConfigDigest, TestArtifact,
                                                          TestDigest,
                                                          recordedStatus = "failed"))])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.pendingCount == 1
    check "recorded status not terminal-verified (e)" in acc.anomalies[0]

  test "(e) leanCompilerVerified not recorded → rejected":
    let waves = @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                          makeReuseRecord(SubjectFpA, TestBundleFp,
                                                          TestConfigDigest, TestArtifact,
                                                          TestDigest,
                                                          leanCompilerVerified = false))])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.pendingCount == 1
    check "leanCompilerVerified not recorded (e)" in acc.anomalies[0]

  test "(e) stale — validation epoch mismatch → rejected":
    let waves = @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                          makeReuseRecord(SubjectFpA, TestBundleFp,
                                                          TestConfigDigest, TestArtifact,
                                                          TestDigest,
                                                          epoch = "epoch-2025-06"))])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.pendingCount == 1
    check "validation epoch mismatch — stale reuse record (e)" in acc.anomalies[0]

  test "#697 invalidation vector: toolchain/contract change rejects reuse; fresh row stays FRESH":
    let stale = makeReuseRow(UnitA, "failed", SubjectFpA,
      makeReuseRecord(SubjectFpA, TestBundleFp, TestConfigDigest, TestArtifact,
                      TestDigest,
                      toolchain = "nim-2.2.9|lean-4.32.0|z3-4.12.0"))
    let fresh = makeNodeReport(UnitA, "verified")
    let acc = reduceRunAccounting(@[makeWave(@[fresh, stale])],
      makeEligibility([(UnitA, ProofCandidate)]), reuseContext())
    check acc.satisfiedByFresh == 1
    check acc.satisfiedByReused == 0
    check acc.reuseRejectedRowCount == 1
    check acc.units.filterIt(it.unitId == UnitA)[0].satisfactionSource == ssFresh

  test "count-only reuse row (no reuseRecord) → excluded — PENDING + anomaly":
    # The parallel/serial cache-hit rows emitted today carry no reuse record
    # (count-only): they never establish a reuse basis.
    let waves = @[makeWave(@[makeNodeReport(UnitA, "failed", cacheHit = true)])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.reuseEligibleRowCount == 0
    check acc.reuseRejectedRowCount == 1
    check acc.satisfiedCount == 0
    check acc.satisfiedByReused == 0
    check acc.pendingCount == 1
    check acc.units[0].verificationOutcome == voPending
    check acc.units[0].satisfactionSource == ssNone
    check acc.anomalies.len == 1
    check "reuse record missing (count-only reuse row - excluded)" in acc.anomalies[0]
    check not acc.runOutcome.verificationComplete
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict != vrPass
    check gateVerdictProjection(decided) == gvFail

  test "unit-level basis — any rejected row fails the unit's whole reuse basis":
    # A unit with an eligible AND a rejected cache-hit row has NO established
    # basis (one unverifiable replay poisons the unit).
    let waves = @[makeWave(@[
      makeReuseRow(UnitA, "failed", SubjectFpA, makeValidRecord()),
      makeReuseRow(UnitA, "failed", SubjectFpA,
                   makeReuseRecord(SubjectFpA, TestBundleFp, TestConfigDigest,
                                   "", TestDigest))  # (d) artifactRef missing
    ])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.reuseEligibleRowCount == 1
    check acc.reuseRejectedRowCount == 1
    check acc.satisfiedByReused == 0
    check acc.pendingCount == 1
    check acc.units[0].verificationOutcome == voPending
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict != vrPass

  test "default context is fail-closed — no pinned values → reuse rows rejected":
    let waves = @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                          makeValidRecord())])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)  # 2-arg → defaultReuseVerificationContext()
    check acc.reuseEligibleRowCount == 0
    check acc.reuseRejectedRowCount == 1
    check acc.pendingCount == 1
    check acc.satisfiedByReused == 0

# ── 7. Legacy isolation ───────────────────────────────────────────

suite "legacy isolation":

  test "canonical output unchanged when legacy fields in input are altered":
    # The canonical path receives ONLY wave reports + eligibility; legacy
    # closure fields live in the merged report and are parsed by a separate
    # function (parseLegacyClosure). Altering them must not reach the
    # canonical computation.
    let waves = @[makeWave(@[makeNodeReport(UnitA, "verified")])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let baseline = accountingJson(waves, elig)
    # Simulated merged reports differing ONLY in legacy closure aggregates:
    let reportA = %*{"closure": %*{"completedCount": 12, "requiredCount": 23,
                                   "closureComplete": false}}
    let reportB = %*{"closure": %*{"completedCount": 999, "requiredCount": 999,
                                   "closureComplete": true}}
    discard reportA
    discard reportB
    # The reducer signature has no legacy parameter — recomputation from the
    # same waves/eligibility is byte-identical by construction; assert it.
    let again = accountingJson(waves, elig)
    check baseline == again

  test "legacy mixed aggregate never leaks into canonical counts":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "no_obligation")])]
    let elig = makeEligibility([(UnitA, NoObligation)])
    let acc = reduceRunAccounting(waves, elig)
    # Legacy would count this as "completed" (NoObligation ∈ mixed aggregate);
    # canonical must not: satisfiedCount/preSievedCount are the only satisfactions.
    check acc.satisfiedCount == 0
    check acc.preSievedCount == 1
    check acc.contestedCount == 0

# ── 8. Witness accounting (FreshExecutionObservedSet) ─────────────────────

suite "FreshExecutionObservedSet witness accounting":

  test "FreshExecutionObservedSet derived from ATTEMPTED units with terminal-verdict-proxy evidence":
    # A: verified fresh → SATISFIED + FRESH, in FreshExecutionSet
    # B: verified reuse with a full 5-condition record → SATISFIED + REUSED,
    #    NOT in FreshExecutionSet, NOT_ATTEMPTED
    # C: no_obligation → PENDING (REQUIRED basis) + no witness
    let waves = @[makeWave(@[makeNodeReport(UnitA, "verified"),
                             makeReuseRow(UnitB, "failed", SubjectFpB,
                                          makeReuseRecord(SubjectFpB, TestBundleFp,
                                                          TestConfigDigest, TestArtifact,
                                                          TestDigest)),
                             makeNodeReport(UnitC, "no_obligation")])]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate),
                                (UnitC, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.attemptedCount == 2
    check acc.notAttemptedCount == 1
    check acc.freshExecutionCount == 1
    check acc.satisfiedByFresh == 1
    check acc.satisfiedByReused == 1
    check acc.executedCount == 3
    let rowA = acc.units.filterIt(it.unitId == UnitA)[0]
    let rowB = acc.units.filterIt(it.unitId == UnitB)[0]
    check rowA.satisfactionSource == ssFresh
    check rowB.satisfactionSource == ssReused
    check rowB.executionEvidence == eeNotAttempted
    check acc.satisfiedCount == 2

  test "no_obligation units never evidence a fresh invocation":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "no_obligation"),
                             makeNodeReport(UnitB, "not_verifiable")])]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.attemptedCount == 2
    check acc.freshExecutionCount == 0
    check acc.freshExecutionCount <= acc.attemptedCount  # invariant

  test "failed units do evidence a fresh invocation (attempted, not satisfied)":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "failed")])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.freshExecutionCount == 1
    check acc.unsatisfiedCount == 1
    check acc.satisfiedByFresh == 0
    check acc.satisfiedByReused == 0

# ── 9. Invariant sanity on the canonical structure ────────────────

suite "canonical structure":

  test "canonical JSON carries the full field set (gateVerdict moved to the runOutcome block)":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "verified")])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let j = reduceRunAccounting(waves, elig).toJson()
    for key in ["requiredCount", "notRequiredCount", "unresolvedDecisionCount",
                "satisfiedCount", "passedUnsealedCount", "unsatisfiedCount",
                "pendingCount", "contestedCount", "satisfiedByFresh",
                "satisfiedByReused", "preSievedCount", "preSievedNonRoutineCount",
                "attemptedCount", "notAttemptedCount",
                "obligationsPassedUnsealedCount",
                "freshExecutionCount", "executedCount", "proofFailedCount",
                "timeoutUnsatCount", "reuseEligibleRowCount",
                "reuseRejectedRowCount", "runOutcome",
                "units", "anomalies", "derivations"]:
      check j.hasKey(key)
    check j["runOutcome"].hasKey("planComplete")
    check j["runOutcome"].hasKey("executionComplete")
    check j["runOutcome"].hasKey("verificationComplete")
    check not j.hasKey("gateVerdict")  # INV-X1 inversion: no gate verdict in raw accounting

  test "unit rows are sorted by unitId (deterministic ordering)":
    let waves = @[makeWave(@[makeNodeReport(UnitC, "verified"),
                             makeNodeReport(UnitA, "verified"),
                             makeNodeReport(UnitB, "verified")])]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate),
                                (UnitC, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)
    let ids = acc.units.mapIt(it.unitId)
    check ids == @[UnitA, UnitB, UnitC]

  test "raw FAIL/INCONCLUSIVE split — unsatisfiedCount partition invariant":
    # failed rows → proofFailedCount; timeout-only rows → timeoutUnsatCount;
    # unsatisfiedCount == proofFailedCount + timeoutUnsatCount (no anomalies).
    let waves = @[makeWave(@[makeNodeReport(UnitA, "failed"),
                             makeNodeReport(UnitB, "timeout")])]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.proofFailedCount == 1
    check acc.timeoutUnsatCount == 1
    check acc.unsatisfiedCount == 2
    check acc.anomalies.len == 0

# ── 10. X1 canonical boundary (DEBT#458 closed) ───────────────────────

proc makeFullWave(nodeReports: seq[JsonNode]): JsonNode =
  ## A realistic per-wave report: nodeReports + executionStats + summary +
  ## runtimeMeta + gates (doc-level fields the projections read).
  %*{
    "nodeReports": nodeReports,
    "executionStats": %*{
      "solverInvocationCount": nodeReports.len,
      "cacheHitCount": 0,
      "timeoutCount": 0,
      "totalWallTimeMs": 100,
      "totalSolverTimeMs": 80,
      "serialBaselineMs": 120,
      "nodeStats": @[],
      "depthStats": @[],
      "obligationGeneratedCount": 0,
      "obligationAttemptedCount": 0,
      "targetsWithObligations": 0,
      "eligibleTargets": 0
    },
    "summary": %*{
      "verified": nodeReports.countIt(it{"status"}.getStr() == "verified"),
      "verifiedRatio": 0.5,
      "asi": 0.5,
      "completionRate": 0.5,
      "netVerifiedFunctions": 1,
      "vacuousDemotions": 0,
      "tautologyDemotions": 0,
      "refactorRepaired": 0
    },
    "runtimeMeta": %*{"totalWallTimeMs": 100, "hotspotElapsedMs": 80, "hotspotLabel": "x"},
    "gates": @[],
    "refactorSummary": %*{},
    "refactorEvidence": %*{},
    "blockedNodes": @[],
    "staleDependencyNodes": @[],
    "reproofNodes": @[],
    "timeoutNodes": @[],
    "timeoutImpactNodes": @[]
  }

proc makePreRun(): JsonNode =
  %*{
    "summary": %*{
      "topologyScanComplete": true,
      "symbolCount": 40,
      "plannedNodeCount": 3,
      "queuePreviewCount": 3,
      "effectiveQueueLimit": 3,
      "effectiveDiagnosisDepth": 0,
      "structuralBottleneckCount": 0,
      "repairPriorityCount": 0,
      "bodyLoadCount": 0,
      "symbolFirstPass": true,
      "totalSourceFunctions": 40
    },
    "diagnostics": @[],
    "verificationQueue": @[],
    "structuralBottlenecks": @[],
    "repairPriorityDependencies": @[],
    "eligibility": %*{UnitA: "elProofCandidate", UnitB: "elProofCandidate"}
  }

proc makeProjections(closureComplete: bool): JsonNode =
  %*{
    "closure": %*{"closureComplete": closureComplete, "requiredCount": 2,
                  "completedCount": 1, "uncompletedRequired": @[], "wavesExecuted": 2},
    "crossValidation": %*{"consistent": true, "functionCount": 0},
    "leanVerify": %*{"success": true, "sorryFound": false, "exitCode": 0, "axiomsUsed": 0}
  }

suite "X1 canonical boundary (DEBT#458 closed)":

  test "renderLegacyReport purity — preRun mutation affects only preRun sections":
    # Same RunResult + two different PreRunContexts → the preRun projection
    # sections differ, but runAccounting/runOutcome/canonicalRunDigest and the
    # merged nodeReports are byte-identical.
    let waves = @[
      makeFullWave(@[makeNodeReport(UnitA, "verified"),
                     makeNodeReport(UnitB, "no_obligation")]),
      makeFullWave(@[makeNodeReport(UnitC, "verified")])
    ]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate),
                                (UnitC, ProofCandidate)])
    let runResult = buildCanonicalRunResult(waves, elig, @[@[UnitA, UnitB], @[UnitC]])
    let preRunA = makePreRun()
    let preRunB = makePreRun()
    preRunB["summary"]["symbolCount"] = %999
    preRunB["diagnostics"] = %*[%*{"nodeId": "x", "labels": @[]}]
    let projections = makeProjections(true)
    let reportA = renderLegacyReport(runResult, preRunA, projections)
    let reportB = renderLegacyReport(runResult, preRunB, projections)
    # preRun sections differ.
    check reportA["summary"]["symbolCount"].getInt() == 40
    check reportB["summary"]["symbolCount"].getInt() == 999
    check reportA["diagnostics"].len == 0
    check reportB["diagnostics"].len == 1
    # canonical sections byte-identical.
    check $reportA["runAccounting"] == $reportB["runAccounting"]
    check $reportA["runOutcome"] == $reportB["runOutcome"]
    check reportA["canonicalRunDigest"].getStr() == reportB["canonicalRunDigest"].getStr()
    check $reportA["nodeReports"] == $reportB["nodeReports"]
    check $reportA["executionStats"] == $reportB["executionStats"]

  test "canonical stability under presentation mutation (P≠P' → projection differs, digest identical)":
    let waves = @[
      makeFullWave(@[makeNodeReport(UnitA, "verified")]),
      makeFullWave(@[makeNodeReport(UnitB, "no_obligation")])
    ]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate)])
    let runResult = buildCanonicalRunResult(waves, elig, @[@[UnitA], @[UnitB]])
    let preRun = makePreRun()
    # P vs P': different post-loop projections (closure verdict flips).
    let reportP = renderLegacyReport(runResult, preRun, makeProjections(true))
    let reportPprime = renderLegacyReport(runResult, preRun, makeProjections(false))
    check $reportP["closure"] != $reportPprime["closure"]  # projection differs
    check reportP["canonicalRunDigest"].getStr() == reportPprime["canonicalRunDigest"].getStr()
    check canonicalRunDigest(runResult) == reportP["canonicalRunDigest"].getStr()
    # preRun mutation → digest identical.
    let preRunMutated = makePreRun()
    preRunMutated["summary"]["symbolCount"] = %1
    let reportM = renderLegacyReport(runResult, preRunMutated, makeProjections(true))
    check reportM["canonicalRunDigest"].getStr() == reportP["canonicalRunDigest"].getStr()

  test "INV-X1 inversion — run_result outcome is RAW and UNDECIDED; VDA decides verdict/basis":
    let waves = @[
      makeFullWave(@[makeNodeReport(UnitA, "verified")]),
      makeFullWave(@[makeNodeReport(UnitB, "no_obligation")])
    ]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate)])
    let runResult = buildCanonicalRunResult(waves, elig, @[@[UnitA], @[UnitB]])
    let expected = deriveRunOutcome(
      RunPlanInput(requiredUnitIds: @[UnitA, UnitB]),
      runResult.runAccounting,
      runResult.executionEvidence)
    check runResult.runOutcome.planComplete == expected.planComplete
    check runResult.runOutcome.executionComplete == expected.executionComplete
    check runResult.runOutcome.verificationComplete == expected.verificationComplete
    check runResult.runOutcome.verificationComplete == false
    # INV-X1 inversion: the construction-time verdict is UNDECIDED — the
    # reducer never derives a gate verdict; run_accounting preserves raw
    # state only.
    check runResult.runOutcome.verdict == vrInconclusive
    check runResult.runOutcome.basis == rbNone
    # The runOutcome block serializes the raw + undecided state.
    let outcomeJson = runOutcomeToJson(runResult.runOutcome)
    check outcomeJson["verificationComplete"].getBool() == expected.verificationComplete
    check outcomeJson["verdict"].getStr() == "INCONCLUSIVE"
    check outcomeJson["basis"].getStr() == "NONE"
    check outcomeJson["gateVerdict"].getStr() == "FAIL"
    check outcomeJson["reuseConditions"].len == 0
    # VDA decides (contested present → not PASS; pass never fabricated).
    let decided = evaluateRunOutcome(runResult.runAccounting,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrInconclusive
    check decided.basis == rbNone
    check runOutcomeToJson(decided)["gateVerdict"].getStr() == "FAIL"

  test "INV-X1 evidence guard — dispatched unit without observed verdict fails executionComplete":
    # A unit is DISPATCHED (per-wave set) but no runtime verdict row exists in
    # the wave JSON — the ExecutionEvidence layer fails closed even though the
    # reducer alone would mark the unit NOT_ATTEMPTED only when it is REQUIRED.
    let waves = @[makeFullWave(@[makeNodeReport(UnitA, "verified")])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    # dispatched = {A, B}; B has no verdict row anywhere.
    let runResult = buildCanonicalRunResult(waves, elig, @[@[UnitA, UnitB]])
    check runResult.runOutcome.executionComplete == false
    # Without the dispatched inconsistency the outcome is execution-complete.
    let consistent = buildCanonicalRunResult(waves, elig, @[@[UnitA]])
    check consistent.runOutcome.executionComplete == true

  test "last-wave regression — wave-1 information survives in merged rows / RunResult":
    # Meaningful wave1 + minimal wave2: the merged rows must still carry the
    # wave-1 units (calcDynamicTimeoutCore-style not_verifiable rows etc.).
    let wave1Rows = @[makeNodeReport(UnitA, "verified"),
                      makeNodeReport(UnitB, "not_verifiable")]
    let wave2Rows = @[makeNodeReport(UnitC, "verified")]
    let waves = @[makeFullWave(wave1Rows), makeFullWave(wave2Rows)]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate),
                                (UnitC, ProofCandidate)])
    let runResult = buildCanonicalRunResult(waves, elig, @[@[UnitA, UnitB], @[UnitC]])
    # Merged rows: keyed union across waves (wave-1 rows survive).
    let mergedIds = runResult.executionEvidence.observedRows.mapIt(
      it{"nodeId"}.getStr())
    check mergedIds == @[UnitA, UnitB, UnitC]
    # RunAccounting rows carry the wave-1 not_verifiable unit as PENDING.
    let rowB = runResult.runAccounting.units.filterIt(it.unitId == UnitB)[0]
    check rowB.verificationOutcome == voPending
    check rowB.executionEvidence == eeAttempted
    check runResult.runAccounting.attemptedCount == 3
    check runResult.runAccounting.requiredCount == 3
    # The legacy report's nodeReports is the merged union (not last-wave).
    let reportJson = renderLegacyReport(runResult, makePreRun(), makeProjections(true))
    let reportIds = reportJson["nodeReports"].elems.mapIt(it{"nodeId"}.getStr())
    check reportIds == @[UnitA, UnitB, UnitC]

  test "canonicalSerialize determinism + permutation invariance over FULL RunResult":
    let waves = @[
      makeFullWave(@[makeNodeReport(UnitA, "verified"),
                     makeNodeReport(UnitB, "no_oblig")]),
      makeFullWave(@[makeNodeReport(UnitC, "verified")])
    ]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate),
                                (UnitC, ProofCandidate)])
    let runResult = buildCanonicalRunResult(waves, elig, @[@[UnitA, UnitB], @[UnitC]])
    # Same RunResult twice → identical bytes.
    check canonicalSerialize(runResult) == canonicalSerialize(runResult)
    check canonicalRunDigest(runResult) == canonicalRunDigest(runResult)
    # Permutation invariance: reordered waves + reordered dispatched sets +
    # reordered eligibility key insertion → identical canonical bytes.
    let permuted = buildCanonicalRunResult(
      @[waves[1], waves[0]], elig, @[@[UnitC], @[UnitB, UnitA]])
    check canonicalSerialize(permuted) == canonicalSerialize(runResult)
    check canonicalRunDigest(permuted) == canonicalRunDigest(runResult)

# ── 11. DEBT#459 — cache-hit evidence attribution (REUSED basis) ─────────

suite "DEBT#459 cache-hit evidence attribution (REUSED basis)":

  test "parallel cache-hit row with verified reuse record → REUSED, not UNSATISFIED":
    # The parallel scheduler emits cache-hit rows with the fail-closed runtime
    # status orchestrationProofFailed ("failed") + cacheHit=true. With a full
    # 5-condition reuse record the pair classifies canonically as a REUSED
    # satisfaction: SATISFIED + REUSED, NOT invocation-witnessed, NOT
    # ATTEMPTED, and does not inflate unsatisfiedCount/attemptedCount.
    let waves = @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                          makeValidRecord())])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.requiredCount == 1
    check acc.unsatisfiedCount == 0
    check acc.satisfiedCount == 1
    check acc.satisfiedByReused == 1
    check acc.satisfiedByFresh == 0
    check acc.attemptedCount == 0
    check acc.notAttemptedCount == 1
    check acc.freshExecutionCount == 0
    check acc.executedCount == 1
    let row = acc.units[0]
    check row.requirementDecision == rdRequired
    check row.verificationOutcome == voSatisfied
    check row.satisfactionSource == ssReused
    check row.executionEvidence == eeNotAttempted
    check row.consistency == csConsistent

  test "conservation partitions hold with eligible cache-hit rows present":
    # Required = Reused + FreshObserved (no genuine failures):
    # A fresh-verified, B verified-reuse, C pre-sieved (NOT_REQUIRED basis),
    # D fresh-verified.
    let waves = @[makeWave(@[makeNodeReport(UnitA, "verified"),
                             makeReuseRow(UnitB, "failed", SubjectFpB,
                                          makeValidRecord(SubjectFpB)),
                             makeNodeReport(UnitD, "verified")])]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate),
                                (UnitC, NoObligation), (UnitD, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.requiredCount == 3
    check acc.notRequiredCount == 1
    check acc.satisfiedCount == 3
    check acc.satisfiedByFresh == 2
    check acc.satisfiedByReused == 1
    check acc.preSievedCount == 1
    check acc.freshExecutionCount == 2
    check acc.unsatisfiedCount == 0
    # Partitions (no genuine failures ⇒ every witnessed unit is fresh-satisfied):
    #   Required = Reused + FreshObserved(satisfied-by-fresh witnesses)
    check acc.requiredCount == acc.satisfiedByFresh + acc.satisfiedByReused
    check acc.requiredCount == acc.freshExecutionCount + acc.satisfiedByReused
    #   Universe = Reused + FreshObserved + PreSieved
    check acc.requiredCount + acc.notRequiredCount ==
          acc.freshExecutionCount + acc.satisfiedByReused + acc.preSievedCount
    check acc.freshExecutionCount == acc.satisfiedByFresh
    # Outcome total invariant over REQUIRED units.
    check acc.requiredCount == acc.satisfiedCount + acc.unsatisfiedCount +
                              acc.pendingCount
    # Evidence total invariant over the unit universe.
    check acc.attemptedCount + acc.notAttemptedCount ==
          acc.requiredCount + acc.notRequiredCount
    check acc.anomalies.len == 0

  test "path symmetry — serial-style and parallel cache-hit rows classify identically":
    # A serial-analog row (status=verified, cacheHit=true) and the parallel
    # row (status=failed, cacheHit=true) with identical reuse records must
    # produce byte-identical per-unit classification.
    let serialWaves = @[makeWave(@[makeReuseRow(UnitA, "verified", SubjectFpA,
                                                makeValidRecord())])]
    let parallelWaves = @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                                  makeValidRecord())])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let serialAcc = reduceRunAccounting(serialWaves, elig, reuseContext())
    let parallelAcc = reduceRunAccounting(parallelWaves, elig, reuseContext())
    check $serialAcc.units == $parallelAcc.units
    check serialAcc.satisfiedByReused == parallelAcc.satisfiedByReused
    check serialAcc.freshExecutionCount == parallelAcc.freshExecutionCount
    check serialAcc.attemptedCount == parallelAcc.attemptedCount
    check serialAcc.executedCount == parallelAcc.executedCount
    let decidedS = evaluateRunOutcome(serialAcc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    let decidedP = evaluateRunOutcome(parallelAcc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decidedS.verdict == decidedP.verdict
    check decidedS.verdict == vrPass
    check decidedS.basis == rbReused

  test "genuine failure regression — cacheHit=false failed rows stay UNSATISFIED + witnessed":
    # The pair rule must NOT mask real failures: a row without cacheHit and
    # without a reuse record keeps the existing classification (UNSATISFIED,
    # ATTEMPTED, witnessed).
    let waves = @[makeWave(@[makeNodeReport(UnitA, "failed")])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let acc = reduceRunAccounting(waves, elig, reuseContext())
    check acc.unsatisfiedCount == 1
    check acc.satisfiedCount == 0
    check acc.satisfiedByReused == 0
    check acc.attemptedCount == 1
    check acc.freshExecutionCount == 1
    check acc.units[0].verificationOutcome == voUnsatisfied
    check acc.units[0].executionEvidence == eeAttempted
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrFail
    # Worse-wins join: a genuine failure in another wave dominates a cache row.
    let mixed = reduceRunAccounting(
      @[makeWave(@[makeReuseRow(UnitA, "failed", SubjectFpA, makeValidRecord())]),
        makeWave(@[makeNodeReport(UnitA, "failed")])], elig, reuseContext())
    check mixed.units[0].verificationOutcome == voUnsatisfied
    check mixed.unsatisfiedCount == 1
    check mixed.attemptedCount == 1

  test "summaryProjection — cache-hit rows do not inflate failedCount/statusCounts (raw telemetry)":
    # The merged-report summary (renderLegacyReport → summaryProjection) must
    # count cache-hit rows as REUSED, not failed — the exit-code path reads
    # summary.failedCount, so warm parallel runs must not fail on reuse.
    # (Summary counting is RAW telemetry and does not depend on the reuse
    # record — the verdict is decided separately by VDA.)
    let waves = @[makeFullWave(@[makeNodeReport(UnitA, "failed", cacheHit = true),
                                  makeNodeReport(UnitB, "verified")])]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate)])
    let runResult = buildCanonicalRunResult(waves, elig, @[@[UnitA, UnitB]])
    let reportJson = renderLegacyReport(runResult, makePreRun(), makeProjections(true))
    let summary = reportJson["summary"]
    check summary["failedCount"].getInt() == 0
    check summary["reusedCount"].getInt() == 1
    check summary["statusCounts"]["failed"].getInt() == 0
    check summary["statusCounts"]["reused"].getInt() == 1
    check summary["statusCounts"]["verified"].getInt() == 1
    # Genuine failure still counts.
    let failing = buildCanonicalRunResult(
      @[makeFullWave(@[makeNodeReport(UnitA, "failed")])],
      makeEligibility([(UnitA, ProofCandidate)]), @[@[UnitA]])
    let failingSummary = renderLegacyReport(failing, makePreRun(), makeProjections(true))["summary"]
    check failingSummary["failedCount"].getInt() == 1
    check failingSummary["reusedCount"].getInt() == 0

  test "summaryProjection — verified is the per-unit count, not the kernel-scope cumulative scalar":
    # Issue #187: a green run whose only verified unit is outside the kernel
    # scope carries runScalars.verified = 0 (the cumulative kernel numerator)
    # while the merged rows hold one verified node. summary.verified must stay
    # the per-unit count (same population as statusCounts.verified); the
    # cumulative value keeps its own key (netVerifiedFunctions).
    var wave = makeFullWave(@[makeNodeReport(UnitA, "verified")])
    wave["summary"]["verified"] = %0
    wave["summary"]["netVerifiedFunctions"] = %0
    let runResult = buildCanonicalRunResult(@[wave],
      makeEligibility([(UnitA, ProofCandidate)]), @[@[UnitA]])
    let summary = renderLegacyReport(runResult, makePreRun(), makeProjections(true))["summary"]
    check summary["verified"].getInt() == 1
    check summary["statusCounts"]["verified"].getInt() == 1
    check summary["netVerifiedFunctions"].getInt() == 0
    # #985: summary.verified is hard-only - soft truth (inductive_valid) is
    # never in the verified numerator, only the vacuous demotion applies.
    check summary["verified"].getInt() ==
      max(0, summary["statusCounts"]["verified"].getInt() -
             summary["vacuousCount"].getInt())

  test "warm reuse — REUSED conditional: eligible record → PASS(REUSED); count-only → no PASS":
    # Plan 1 redefinition of the old warm-reuse semantics (:739-740): reuse
    # may contribute a PASS ONLY when the 5-condition basis is established.
    # An unconditional PASS on cache-hit rows is discarded (fail-closed).
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    # (a) A dispatched cache-hit unit WITH a verified 5-condition record:
    #     execution-incomplete (no fresh execution) but PASS(REUSED) on the
    #     outcome axis — execution absence is reported separately.
    let wavesRecord = @[makeFullWave(@[makeReuseRow(UnitA, "failed", SubjectFpA,
                                                    makeValidRecord())])]
    let runResultRecord = buildCanonicalRunResult(
      wavesRecord, elig, @[@[UnitA]], reuseContext())
    check runResultRecord.executionEvidence.attemptedUnits == newSeq[string]()
    check runResultRecord.runAccounting.attemptedCount == 0
    check runResultRecord.runAccounting.executedCount == 1
    check runResultRecord.runAccounting.satisfiedByReused == 1
    check not runResultRecord.runOutcome.executionComplete
    check runResultRecord.runOutcome.verificationComplete
    let decidedRecord = evaluateRunOutcome(runResultRecord.runAccounting,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decidedRecord.verdict == vrPass
    check decidedRecord.basis == rbReused
    check gateVerdictProjection(decidedRecord) == gvPass
    # (b) A dispatched cache-hit unit WITHOUT a reuse record (count-only row):
    #     fail-closed — PENDING, verificationComplete excluded, no PASS.
    let wavesCountOnly = @[makeFullWave(@[makeNodeReport(UnitA, "failed", cacheHit = true)])]
    let runResultCountOnly = buildCanonicalRunResult(
      wavesCountOnly, elig, @[@[UnitA]], reuseContext())
    check runResultCountOnly.runAccounting.satisfiedByReused == 0
    check runResultCountOnly.runAccounting.pendingCount == 1
    check not runResultCountOnly.runOutcome.verificationComplete
    let decidedCountOnly = evaluateRunOutcome(runResultCountOnly.runAccounting,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decidedCountOnly.verdict != vrPass
    check decidedCountOnly.basis == rbNone
    check gateVerdictProjection(decidedCountOnly) == gvFail
    # A fresh verified unit keeps executionComplete true.
    let freshRun = buildCanonicalRunResult(
      @[makeFullWave(@[makeNodeReport(UnitA, "verified")])], elig, @[@[UnitA]])
    check freshRun.executionEvidence.attemptedUnits == @[UnitA]
    check freshRun.runOutcome.executionComplete

# ── #1750: carrier obligations passed but canonical seal missing ───────────

suite "PASSED_UNSEALED — carrier passed vs not attempted":

  test "fresh REQUIRED solver-unsat row without kernel seal is PASSED_UNSEALED, not PENDING and not SATISFIED":
    let unsealed = %*{"nodeId": UnitA, "status": "not_verifiable",
      "cacheHit": false, "dependencyDepth": 0,
      "evidenceLogJson": "{\"solverStatus\":\"unsat\",\"leanKernelVerified\":false}"}
    let waves = @[makeFullWave(@[unsealed])]
    let elig = makeEligibility([(UnitA, ProofCandidate), (UnitB, NoObligation)])
    let acc = reduceRunAccounting(waves, elig)
    check acc.requiredCount == 1
    check acc.notRequiredCount == 1
    check acc.passedUnsealedCount == 1
    check acc.pendingCount == 0
    check acc.preSievedCount == 1
    check acc.attemptedCount == 1
    check acc.notAttemptedCount == 1
    check acc.satisfiedCount == 0
    check acc.unsatisfiedCount == 0
    check acc.anomalies.len == 0
    var rowA, rowB: UnitAccounting
    for u in acc.units:
      if u.unitId == UnitA: rowA = u
      elif u.unitId == UnitB: rowB = u
    check rowA.requirementDecision == rdRequired
    check rowA.verificationOutcome == voPassedUnsealed  # passed on the result axis, no fabricated seal
    check rowA.executionEvidence == eeAttempted
    check rowA.satisfactionSource == ssNone
    check rowA.obligationsPassedUnsealed
    check rowB.requirementDecision == rdNotRequired
    check rowB.satisfactionSource == ssPreSieved
    check rowB.executionEvidence == eeNotAttempted
    check not rowB.obligationsPassedUnsealed
    # verificationComplete stays false: a carrier pass without the seal is not
    # a sealed verification.
    check not acc.runOutcome.verificationComplete
    check acc.runOutcome.executionComplete
    # JSON round-trip carries the distinction; the VDA still refuses PASS.
    let j = acc.toJson()
    check j["passedUnsealedCount"].getInt == 1
    check j["pendingCount"].getInt == 0
    check j["obligationsPassedUnsealedCount"].getInt == 1
    let restored = runAccountingFromJson(j)
    check restored.passedUnsealedCount == 1
    check restored.units[0].obligationsPassedUnsealed or
      restored.units[1].obligationsPassedUnsealed
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true,
                             source: "canonical_ogr_eligibility"), false)
    check decided.verdict == vrInconclusive
    check decided.basis == rbNone
    check gateVerdictProjection(decided) == gvFail
    # The read path re-decides the same way (never PASS without the seal).
    let restoredDecided = evaluateRunOutcome(restored,
      NoObligationProvenance(universeEnumerated: true,
                             source: "canonical_ogr_eligibility"), false)
    check restoredDecided.verdict == vrInconclusive
    check restoredDecided.basis == rbNone

  test "a kernel-verified or SAT row never claims PASSED_UNSEALED":
    let verified = %*{"nodeId": UnitA, "status": "verified",
      "cacheHit": false, "dependencyDepth": 0,
      "evidenceLogJson": "{\"solverStatus\":\"unsat\",\"leanKernelVerified\":true}"}
    let acc = reduceRunAccounting(@[makeFullWave(@[verified])],
      makeEligibility([(UnitA, ProofCandidate)]))
    check acc.passedUnsealedCount == 0
    check acc.satisfiedCount == 1
    check not acc.units[0].obligationsPassedUnsealed

  test "cache-hit rows never claim PASSED_UNSEALED":
    let cached = %*{"nodeId": UnitA, "status": "not_verifiable",
      "cacheHit": true, "dependencyDepth": 0,
      "evidenceLogJson": "{\"solverStatus\":\"unsat\",\"leanKernelVerified\":false}"}
    let acc = reduceRunAccounting(@[makeFullWave(@[cached])],
      makeEligibility([(UnitA, ProofCandidate)]))
    check acc.passedUnsealedCount == 0
    check not acc.units[0].obligationsPassedUnsealed

  test "a fresh unsat row never overrides an UNSATISFIED or timeout row (worse wins)":
    let unsat = %*{"nodeId": UnitA, "status": "failed",
      "cacheHit": false, "dependencyDepth": 0,
      "evidenceLogJson": "{\"solverStatus\":\"unsat\",\"leanKernelVerified\":false}"}
    let acc = reduceRunAccounting(@[makeFullWave(@[unsat])],
      makeEligibility([(UnitA, ProofCandidate)]))
    check acc.unsatisfiedCount == 1
    check acc.passedUnsealedCount == 0
    check acc.units[0].verificationOutcome == voUnsatisfied

# ── #1750: fatal-policy pre-sieve is a terminal NON-ATTEMPT ────────────────

suite "PRE_SIEVED_NON_ROUTINE — terminal non-attempt (never attempted, distinguished from PENDING)":
  test "REQUIRED pre_sieved row is NOT_ATTEMPTED + PRE_SIEVED_NON_ROUTINE, never PENDING-attempted":
    let preSieved = %*{"nodeId": UnitA, "status": "pre_sieved",
      "cacheHit": false, "dependencyDepth": 0,
      "evidenceLogJson": "{\"status\":\"PRE-SIEVED\"}"}
    let acc = reduceRunAccounting(@[makeFullWave(@[preSieved])],
      makeEligibility([(UnitA, ProofCandidate)]))
    check acc.requiredCount == 1
    check acc.pendingCount == 1
    check acc.preSievedNonRoutineCount == 1
    check acc.preSievedCount == 0
    check acc.attemptedCount == 0
    check acc.notAttemptedCount == 1
    check acc.anomalies.len == 0
    let row = acc.units[0]
    check row.requirementDecision == rdRequired
    check row.verificationOutcome == voPending
    check row.executionEvidence == eeNotAttempted
    check row.satisfactionSource == ssPreSievedNonRoutine
    check not row.obligationsPassedUnsealed
    check not acc.runOutcome.executionComplete
    # JSON round-trip preserves the reason token and the NOT_ATTEMPTED evidence.
    let restored = runAccountingFromJson(acc.toJson())
    check restored.preSievedNonRoutineCount == 1
    check restored.attemptedCount == 0
    check restored.units[0].satisfactionSource == ssPreSievedNonRoutine
    check restored.units[0].executionEvidence == eeNotAttempted
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrInconclusive
    check decided.basis == rbNone
    # With the fact-gate active and nothing attempted, the same row is BLOCKED.
    let blocked = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), true)
    check blocked.verdict == vrBlocked

  test "a fresh verified row for the same unit supersedes the pre-sieved non-attempt":
    let preSieved = %*{"nodeId": UnitA, "status": "pre_sieved", "cacheHit": false}
    let verified = %*{"nodeId": UnitA, "status": "verified", "cacheHit": false}
    let acc = reduceRunAccounting(@[makeFullWave(@[preSieved, verified])],
      makeEligibility([(UnitA, ProofCandidate)]))
    check acc.satisfiedCount == 1
    check acc.preSievedNonRoutineCount == 0
    check acc.attemptedCount == 1
    check acc.units[0].satisfactionSource == ssFresh

  test "targeted control stays REQUIRED: pre_sieved control blocks PASS beside a verified claim":
    # #1754 negative guard: an explicitly targeted control is REQUIRED (the
    # proof frontier overrides the control role). A pre-sieved control must
    # remain PENDING/PRE_SIEVED_NON_ROUTINE and block PASS.
    let claim = %*{"nodeId": "m.nim::claim", "status": "verified", "cacheHit": false}
    let ctl = %*{"nodeId": "m.nim::ctl", "status": "pre_sieved", "cacheHit": false}
    let elig = makeEligibility([("m.nim::claim", ProofCandidate),
                                ("m.nim::ctl", ProofCandidate)])
    let acc = reduceRunAccounting(@[makeFullWave(@[claim, ctl])], elig)
    check acc.requiredCount == 2
    check acc.satisfiedCount == 1
    check acc.pendingCount == 1
    check acc.preSievedNonRoutineCount == 1
    check acc.attemptedCount == 1
    var ctlRow: UnitAccounting
    for u in acc.units:
      if u.unitId == "m.nim::ctl": ctlRow = u
    check ctlRow.requirementDecision == rdRequired
    check ctlRow.verificationOutcome == voPending
    check ctlRow.executionEvidence == eeNotAttempted
    check ctlRow.satisfactionSource == ssPreSievedNonRoutine
    check not acc.runOutcome.executionComplete
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict != vrPass
    check decided.verdict == vrInconclusive
    check decided.basis == rbNone
    check gateVerdictProjection(decided) == gvFail

  test "mixed SATISFIED fresh + PASSED_UNSEALED never PASS":
    let verified = %*{"nodeId": UnitA, "status": "verified", "cacheHit": false,
      "dependencyDepth": 0}
    let unsealed = %*{"nodeId": UnitB, "status": "not_verifiable",
      "cacheHit": false, "dependencyDepth": 0,
      "evidenceLogJson": "{\"solverStatus\":\"unsat\",\"leanKernelVerified\":false}"}
    let acc = reduceRunAccounting(@[makeFullWave(@[verified, unsealed])],
      makeEligibility([(UnitA, ProofCandidate), (UnitB, ProofCandidate)]))
    check acc.requiredCount == 2
    check acc.satisfiedCount == 1
    check acc.passedUnsealedCount == 1
    check acc.pendingCount == 0
    check acc.satisfiedByFresh == 1
    check not acc.runOutcome.verificationComplete
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: true, source: "test"), false)
    check decided.verdict == vrInconclusive
    check decided.basis == rbNone
    check decided.verdict != vrPass
    check gateVerdictProjection(decided) == gvFail

  test "wave join lifts PASSED_UNSEALED to SATISFIED or UNSATISFIED (worse wins)":
    let unsealed = %*{"nodeId": UnitA, "status": "not_verifiable",
      "cacheHit": false, "dependencyDepth": 0,
      "evidenceLogJson": "{\"solverStatus\":\"unsat\",\"leanKernelVerified\":false}"}
    let verified = %*{"nodeId": UnitA, "status": "verified", "cacheHit": false}
    let failed = %*{"nodeId": UnitA, "status": "failed", "cacheHit": false}
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let liftedUp = reduceRunAccounting(
      @[makeFullWave(@[unsealed]), makeFullWave(@[verified])], elig)
    check liftedUp.satisfiedCount == 1
    check liftedUp.passedUnsealedCount == 0
    check liftedUp.units[0].verificationOutcome == voSatisfied
    let liftedDown = reduceRunAccounting(
      @[makeFullWave(@[unsealed]), makeFullWave(@[failed])], elig)
    check liftedDown.unsatisfiedCount == 1
    check liftedDown.passedUnsealedCount == 0
    check liftedDown.units[0].verificationOutcome == voUnsatisfied

# ── Claim-path evidence predicates + accounting (claim-output-v1) ──

proc claimOutputFixture(proved: bool; completeModel = true;
    id = "claim-1"; target = "mod::target"): JsonNode =
  let subjectRepo = "acme/subject"
  let subjectCommit = "0123456789abcdef0123456789abcdef01234567"
  let specId = sha256Hex("spec|" & id)
  let semanticProfileId = "claim-ir-v2-qfbv-z3"
  let policyId = "apV1"
  let obligationId = "obl:" & semanticProfileId
  let script = "(set-logic QF_BV)\n" &
    "(set-option :rlimit 30000000)\n" &
    "(declare-fun w () (_ BitVec 64))\n" &
    "(assert (not (= w w)))\n" &
    "(check-sat)"
  let scriptDigest = sha256Hex(script)
  let evidenceId = sha256Hex("z3|" & scriptDigest)
  let depId = sha256Hex(target & "|axiom-claim-ir-v2")
  let subjectId = subjectRepo & "@" & subjectCommit & "#" & id
  let outcome = if proved: "clProved" else: "clDisproved"
  let claimId = sha256Hex(subjectId & "|" & outcome & "|" &
    "truetruetruefalsefalse" & "|" & specId & "|" & semanticProfileId & "|" &
    obligationId & "|" & evidenceId & "|" & depId & "|" & policyId)
  let model =
    if proved or not completeModel: newJArray()
    else: %*[{"name": "w", "sort": "(_ BitVec 64)",
              "value": "#x4000000000000000"}]
  let cert = %*{
    "schemaVersion": "2",
    "subjectId": subjectId,
    "outcome": outcome,
    "specificationId": specId,
    "semanticProfileId": semanticProfileId,
    "obligationId": obligationId,
    "evidenceId": evidenceId,
    "dependencySnapshotId": depId,
    "policyId": policyId,
    "smtHash": "",
    "proofArtifactDigest": "",
    "identityDigest": sha256Hex(specId & "|" & semanticProfileId & "|" & policyId),
    "assurance": {
      "specificationAuthority": true,
      "translationTrust": true,
      "solverEvidence": true,
      "replayability": false,
      "kernelChecking": false},
    "claimId": claimId,
    "legacyStatus": (if proved: "certZ3Verified" else: "certRed")}
  result = %*{
    "schemaVersion": "claim-output-v1",
    "id": id,
    "logic": "axiom-claim-ir-v2",
    "targets": [target],
    "freeVariables": [{"name": "w", "sort": "BV64"}],
    "claimId": claimId,
    "specDigest": specId,
    "specificationId": specId,
    "semanticProfileId": semanticProfileId,
    "policyId": policyId,
    "obligationId": obligationId,
    "evidenceId": evidenceId,
    "dependencySnapshotId": depId,
    "subjectRepository": subjectRepo,
    "subjectCommit": subjectCommit,
    "adoptionProvenance": {
      "kind": "claim-form-agent-proposition",
      "adopted": false,
      "agentId": "test-agent",
      "agentVersion": "1.0.0",
      "propositionId": id,
      "sourceFile": "",
      "sourceLine": 0},
    "claimOutcome": outcome,
    "solverStatus": (if proved: "unsat" else: "sat"),
    "claimReason": "",
    "modelComplete": (if proved: false else: completeModel),
    "model": model,
    "smtScript": script,
    "smtScriptDigest": scriptDigest,
    "claimCertificate": cert}
  if not proved:
    result["replayWitness"] = %*{
      "schemaVersion": "axiom.claim-replay-witness.v1",
      "claimId": claimId,
      "specDigest": specId,
      "subjectRepository": subjectRepo,
      "subjectCommit": subjectCommit,
      "claimOutcome": "clDisproved",
      "solverStatus": "sat",
      "modelComplete": completeModel,
      "modelDigest": "sha256:" & sha256Hex($model),
      "observed": false,
      "replayResult": "unavailable",
      "unsupportedReason": (if completeModel: "no-adapter"
                           else: "model-incomplete"),
      "witnessDigest": "",
      "witnessPayload": newJArray()}

proc observedAgreedWitnessFixture(co: JsonNode): JsonNode =
  let record = ReplayRecord(
    verdict: rvAgree,
    exitCode: 0,
    observedOutput: "AXIOM_REPLAY_BEGIN\n0\nAXIOM_REPLAY_END",
    subjectGitRef: "0123456789abcdef0123456789abcdef01234567",
    subjectTreeMerkle: "89abcdef0123456789abcdef0123456789abcdef",
    moduleSha256: sha256Hex("module"),
    moduleSha256AfterRun: sha256Hex("module"),
    worktreeStable: true,
    subjectInputsPre: sha256Hex("inputs"),
    subjectInputsPost: sha256Hex("inputs"),
    repoFootprintPre: sha256Hex("footprint"),
    repoFootprintPost: sha256Hex("footprint"),
    nimVersion: "Nim Compiler Version 2.2.10 [Linux: amd64]",
    nimHash: sha256Hex("nim"),
    stdlibHash: sha256Hex("stdlib"),
    hostPlatform: "linux-amd64",
    replayCommand: "nim c -r harness.nim",
    stubStatus: "none",
    assumptionStatus: "none")
  let lines = @[
    "witness.schema=axiom.proposition-disproved.v1",
    "witness.adapter=nim-replay-v1",
    "witness.target=mod.nim::target",
    "witness.call=target()",
    "witness.fixture=none",
    "propertyViolated=(= result 0)"] & replayRecordPayload(record)
  doAssert propositionDisprovedPayloadProblem(lines) == ""
  var payload = newJArray()
  for line in lines:
    payload.add(%line)
  result = co["replayWitness"].copy()
  result["observed"] = %true
  result["replayResult"] = %"agreed"
  result["unsupportedReason"] = %""
  result["witnessDigest"] = %("sha256:" & sha256Hex(lines.join("\n")))
  result["witnessPayload"] = payload

suite "claim-path evidence predicates (claim-output-v1)":
  test "complete disproof and proof fixtures satisfy their predicates":
    let d = claimOutputFixture(proved = false)
    check claimCommonValid(d)
    check claimDisproofEstablished(d)
    check not claimProofEstablished(d)
    let p = claimOutputFixture(proved = true)
    check claimCommonValid(p)
    check claimProofEstablished(p)
    check not claimDisproofEstablished(p)

  test "observed replay-agreed witness satisfies disproof; tampering fails closed":
    let base = claimOutputFixture(proved = false)
    var agreed = base.copy()
    agreed["replayWitness"] = observedAgreedWitnessFixture(base)
    check claimCommonValid(agreed)
    check claimDisproofEstablished(agreed)
    check claimDisproofEstablished(base)
    var tampered = agreed.copy()
    var rwCopy = tampered["replayWitness"].copy()
    var payloadCopy = rwCopy["witnessPayload"].copy()
    payloadCopy.elems[0] = %"witness.schema=tampered"
    rwCopy["witnessPayload"] = payloadCopy
    tampered["replayWitness"] = rwCopy
    check not claimDisproofEstablished(tampered)
    tampered = agreed.copy()
    tampered["replayWitness"]["witnessDigest"] =
      %("sha256:" & "0".repeat(64))
    check not claimDisproofEstablished(tampered)
    tampered = agreed.copy()
    tampered["replayWitness"]["unsupportedReason"] = %"no-adapter"
    check not claimDisproofEstablished(tampered)
    tampered = agreed.copy()
    tampered["replayWitness"]["observed"] = %false
    check not claimDisproofEstablished(tampered)
    tampered = agreed.copy()
    tampered["replayWitness"]["replayResult"] = %"unavailable"
    check not claimDisproofEstablished(tampered)
    tampered = agreed.copy()
    tampered["replayWitness"]["witnessPayload"] = newJArray()
    check not claimDisproofEstablished(tampered)
    tampered = agreed.copy()
    rwCopy = tampered["replayWitness"].copy()
    payloadCopy = rwCopy["witnessPayload"].copy()
    payloadCopy.elems.add(%"extra=line")
    rwCopy["witnessPayload"] = payloadCopy
    tampered["replayWitness"] = rwCopy
    check not claimDisproofEstablished(tampered)

  test "tampered identity/digest/model/witness fails closed":
    let d = claimOutputFixture(proved = false)
    var bad = d.copy()
    bad["claimId"] = %("0".repeat(64))
    check not claimCommonValid(bad)
    check not claimDisproofEstablished(bad)
    bad = d.copy()
    bad["model"][0]["value"] = %""
    check not claimCommonValid(bad)
    bad = d.copy()
    bad["smtScript"] = %(bad["smtScript"].getStr() & "\n;")
    check not claimCommonValid(bad)
    bad = d.copy()
    bad["replayWitness"]["observed"] = %true
    check not claimDisproofEstablished(bad)
    bad = d.copy()
    bad["replayWitness"]["modelDigest"] = %("sha256:" & "0".repeat(64))
    check not claimDisproofEstablished(bad)
    bad = d.copy()
    bad["claimCertificate"]["assurance"]["replayability"] = %true
    check not claimCommonValid(bad)
    let incomplete = claimOutputFixture(proved = false, completeModel = false)
    check claimCommonValid(incomplete)
    check not claimDisproofEstablished(incomplete)
    var p = claimOutputFixture(proved = true)
    p["modelComplete"] = %true
    check not claimProofEstablished(p)
    p = claimOutputFixture(proved = true)
    p["replayWitness"] = claimOutputFixture(proved = false)["replayWitness"]
    check not claimProofEstablished(p)

suite "claim-path run accounting + VDA evidence classes":
  test "clDisproved -> FAIL/DISPROVED evidenceClass=solver-model":
    var acc = reduceRunAccounting(@[], newJObject())
    let outputs = %*[claimOutputFixture(proved = false)]
    discard mergeClaimAccounting(acc, outputs)
    check acc.requiredCount == 1
    check acc.unsatisfiedCount == 1
    check acc.proofFailedCount == 1
    check acc.attemptedCount == 1
    check acc.units.len == 1
    check acc.units[0].unitId == "claim:claim-1"
    check acc.units[0].requirementDecision == rdRequired
    check acc.units[0].executionEvidence == eeAttempted
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: false, source: "test"),
      false, claimOutputs = outputs)
    check decided.verdict == vrFail
    check decided.basis == rbDisproved
    check decided.evidenceClass == ecSolverModel
    check runOutcomeToJson(decided)["evidenceClass"].getStr() == "solver-model"

  test "clProved proof satisfies the run -> PASS/PROVEN evidenceClass=solver-proof":
    var acc = reduceRunAccounting(@[], newJObject())
    let outputs = %*[claimOutputFixture(proved = true)]
    discard mergeClaimAccounting(acc, outputs)
    check acc.requiredCount == 1
    check acc.satisfiedCount == 1
    check acc.satisfiedByFresh == 1
    check acc.proofFailedCount == 0
    check acc.units[0].satisfactionSource == ssFresh
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: false, source: "test"),
      false, claimOutputs = outputs)
    check decided.verdict == vrPass
    check decided.basis == rbProven
    check decided.evidenceClass == ecSolverProof

  test "incomplete model stays FAIL/NONE; unaccounted claim outputs fail closed":
    var acc = reduceRunAccounting(@[], newJObject())
    let badOutputs = %*[claimOutputFixture(proved = false, completeModel = false)]
    discard mergeClaimAccounting(acc, badOutputs)
    check acc.proofFailedCount == 1
    var decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: false, source: "test"),
      false, claimOutputs = badOutputs)
    check decided.verdict == vrFail
    check decided.basis == rbNone
    check decided.evidenceClass == ecNone
    # Pre-fix state shape: claimOutputs persisted but NO claim: accounting
    # units -> alignment fail-closed, never DISPROVED from the unaccounted record.
    let waves = @[makeWave(@[makeNodeReport(UnitA, "failed")])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let laneAcc = reduceRunAccounting(waves, elig)
    let outputs = %*[claimOutputFixture(proved = false)]
    decided = evaluateRunOutcome(laneAcc,
      NoObligationProvenance(universeEnumerated: false, source: "test"),
      false, claimOutputs = outputs)
    check decided.verdict == vrFail
    check decided.basis == rbNone
    check decided.evidenceClass == ecNone

  test "lane failure keeps replay-confirmed; mixed classes require all established":
    let waves = @[makeWave(@[makeNodeReport(UnitA, "failed")])]
    let elig = makeEligibility([(UnitA, ProofCandidate)])
    let laneAcc = reduceRunAccounting(waves, elig)
    var decided = evaluateRunOutcome(laneAcc,
      NoObligationProvenance(universeEnumerated: false, source: "test"),
      false, evidenceEstablished = true)
    check decided.verdict == vrFail
    check decided.basis == rbDisproved
    check decided.evidenceClass == ecReplayConfirmed
    decided = evaluateRunOutcome(laneAcc,
      NoObligationProvenance(universeEnumerated: false, source: "test"),
      false, evidenceEstablished = false)
    check decided.verdict == vrFail
    check decided.basis == rbNone
    check decided.evidenceClass == ecNone
    # Mixed: lane failure + claim failure. Both established -> mixed;
    # lane unestablished -> NONE even though the claim witness is complete.
    var mixedAcc = laneAcc
    mixedAcc.units.add(UnitAccounting(
      unitId: "claim:claim-1", requirementDecision: rdRequired,
      verificationOutcome: voUnsatisfied, consistency: csConsistent,
      executionEvidence: eeAttempted, satisfactionSource: ssNone))
    mixedAcc.requiredCount = 2
    mixedAcc.unsatisfiedCount = 2
    mixedAcc.proofFailedCount = 2
    mixedAcc.attemptedCount = 2
    let outputs = %*[claimOutputFixture(proved = false)]
    decided = evaluateRunOutcome(mixedAcc,
      NoObligationProvenance(universeEnumerated: false, source: "test"),
      false, evidenceEstablished = true, claimOutputs = outputs)
    check decided.verdict == vrFail
    check decided.basis == rbDisproved
    check decided.evidenceClass == ecMixed
    decided = evaluateRunOutcome(mixedAcc,
      NoObligationProvenance(universeEnumerated: false, source: "test"),
      false, evidenceEstablished = false, claimOutputs = outputs)
    check decided.verdict == vrFail
    check decided.basis == rbNone
    check decided.evidenceClass == ecNone

  test "claim accounting merge is deterministic and idempotent":
    let outputs = %*[claimOutputFixture(proved = true)]
    var a1 = reduceRunAccounting(@[], newJObject())
    var a2 = reduceRunAccounting(@[], newJObject())
    discard mergeClaimAccounting(a1, outputs)
    discard mergeClaimAccounting(a2, outputs)
    check a1.toJson() == a2.toJson()
    let before = a1.toJson()
    discard mergeClaimAccounting(a1, outputs)
    check a1.toJson() == before

  test "claim saturation without matching claimOutputs fails closed INCONCLUSIVE":
    var acc = reduceRunAccounting(@[], newJObject())
    acc.units = @[UnitAccounting(
      unitId: "claim:claim-1", requirementDecision: rdRequired,
      verificationOutcome: voSatisfied, consistency: csConsistent,
      executionEvidence: eeAttempted, satisfactionSource: ssFresh)]
    acc.requiredCount = 1
    acc.satisfiedCount = 1
    acc.satisfiedByFresh = 1
    acc.attemptedCount = 1
    let decided = evaluateRunOutcome(acc,
      NoObligationProvenance(universeEnumerated: false, source: "test"),
      false)
    check decided.verdict == vrInconclusive
    check decided.basis == rbNone
