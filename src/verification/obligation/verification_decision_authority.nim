import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}

## VerificationDecisionAuthority — Authority C (R4)
##
## The ONLY authority that may produce a verified verdict from a
## KernelAcceptanceAttestation.  `evaluate(KAA, Policy)` is the
## decision boundary; only it may produce `vdVerified`.
##
## This authority is policy-neutral in its inputs (KAA is policy-neutral
## per Authority B) but applies the current VerificationPolicy to
## decide whether the accepted artifact qualifies as VERIFIED.
##
## Invariant: Only VerificationDecisionAuthority may produce vdVerified.
## No other code path may set a verdict to verified without passing
## through this authority's evaluate function.
##
## Run-level (Plan 1 — Authority Unification, INV-X1 inversion):
## `evaluateRunOutcome(raw accounting, universe provenance, fact-gate,
## evidence-established)` is the run-level decision boundary; only it may
## produce `vrPass` (with its verbal basis PROVEN / NO_OBLIGATION / REUSED)
## and it assigns the negative basis DISPROVED to a proof-level FAIL whose
## disproof evidence is replay-confirmed (`evidenceEstablished`). No other
## code path may set a run-level verdict/basis without passing through this
## authority.

import verification/obligation/kernel_acceptance_authority
import verification/obligation/identity
import verification/accounting/run_accounting
import core/trusted/claim_projection
import core/crypto/hash_kernel
import std/[algorithm, json, strutils]

# ---------------------------------------------------------------------------
# SorryPolicy — how sorry markers are treated in verification decisions
# ---------------------------------------------------------------------------

type SorryPolicy* = enum
  spForbid       ## sorry markers → PolicyRejected
  spAllow        ## sorry markers → Candidate (not VERIFIED)
  spIgnore       ## deprecated alias of spAllow: a sorry-bearing artifact
                 ## can never qualify as VERIFIED under either value

# ---------------------------------------------------------------------------
# VerificationPolicy — the current product policy for VERIFIED qualification
# ---------------------------------------------------------------------------
## Contains the rules that determine whether a KernelAcceptanceAttestation
## qualifies as VERIFIED.  Policy is separate from the kernel fact —
## the same kernel ACCEPT may be VERIFIED under one policy and
## PolicyRejected under another (e.g., different axiom allowlists).

type VerificationPolicy* = object
  allowedAxioms*: seq[string]       ## axioms permitted in the artifact
  sorryPolicy*: SorryPolicy         ## how sorry markers are treated
  ## NOTE: no `requireLeanEvidence` field — the KAA input type ITSELF is the
  ## guarantee that genuine Lean kernel evidence exists (KAA can only be
  ## produced from an actual canonical kernel receipt). A separate boolean
  ## would duplicate that semantics and invite "KAA present but not required"
  ## second evidence regimes. KAA = the fact; Policy = whether the fact
  ## qualifies as VERIFIED under current product rules.

# ---------------------------------------------------------------------------
# VerificationDecision — the result of evaluating a KAA against a Policy
# ---------------------------------------------------------------------------

type VerificationDecision* = enum
  vdVerified        ## KAA exists ∧ CurrentPolicySatisfied
  vdCandidate       ## KAA exists but policy does not yet qualify
  vdPolicyRejected  ## KAA exists but policy explicitly rejects

# ---------------------------------------------------------------------------
# Private verdict constructor — only evaluate may produce verified
# ---------------------------------------------------------------------------
## The private (non-exported) constructor ensures that only `evaluate` can
## produce a verified decision.  This is the compile-time enforcement of
## "Only VerificationDecisionAuthority may produce vdVerified".

func makeVerifiedDecision(kaa: KernelAcceptanceAttestation;
                            policy: VerificationPolicy): VerificationDecision {.
  raises: [].} =
  ## Decision function: evaluate KAA against Policy.
  ## Returns vdVerified only when:
  ##   1. KAA exists (receipt from canonicalLeanKernelCheck)
  ##   2. Policy is satisfied (axioms allowed, sorry policy permits)
  ##
  ## This is the SINGLE verified-verdict production point.
  ## No other code path may produce vdVerified.

  # Check axiom allowlist. An empty allowlist permits NO axioms — it never
  # silently skips the check (fail-closed); a KAA with no observed axioms
  # still qualifies.
  for axiom in kaa.kaaAxiomSet():
    if axiom notin policy.allowedAxioms:
      return vdPolicyRejected

  # Check sorry policy
  # case-converted: policy.sorryPolicy
  if policy.sorryPolicy == spForbid:
    if kaa.kaaSorryScan().len > 0:
      return vdPolicyRejected
  elif policy.sorryPolicy in {spAllow, spIgnore}:
    # Doc-vs-code resolution (docs/spec/base36_sizing_binding_contract.md §5):
    # the code was wrong — a sorry-bearing artifact is tolerated as evidence
    # but caps at Candidate, never VERIFIED.
    if kaa.kaaSorryScan().len > 0:
      return vdCandidate

  # NOTE: no Z3-only depth limit here — Z3-only evidence can never reach this
  # function at all (it cannot produce a KAA). Candidate-only status of Z3
  # evidence is enforced upstream by the static architecture gate.

  # If all checks pass, the KAA is verified under this policy
  vdVerified

# ---------------------------------------------------------------------------
# evaluate — the decision boundary (Authority C)
# ---------------------------------------------------------------------------
## `evaluate(KAA, Policy)` is the sole decision boundary.
## It applies the VerificationPolicy to the KernelAcceptanceAttestation
## and produces a VerificationDecision.
##
## Invariant: Only this function may produce vdVerified.
## The KAA input guarantees that a real canonical Lean kernel check
## occurred (KAA exists → Receipt exists → CanonicalLeanKernelCheckOccurred).

proc evaluate*(kaa: KernelAcceptanceAttestation;
               policy: VerificationPolicy): VerificationDecision {.
  raises: [].} =
  ## Evaluate a KernelAcceptanceAttestation against a VerificationPolicy.
  ## This is the decision boundary — the only place that may produce
  ## a verified verdict.
  makeVerifiedDecision(kaa, policy)

# ---------------------------------------------------------------------------
# Helper: check if a policy is satisfied (public for query, not for verdict production)
# ---------------------------------------------------------------------------

func policySatisfied*(kaa: KernelAcceptanceAttestation;
                      policy: VerificationPolicy): bool {.raises: [].} =
  ## Check whether the KAA satisfies the policy (without producing a verdict).
  ## Useful for query/inspection without triggering the decision boundary.
  ## Mirrors makeVerifiedDecision: empty allowlist permits no axioms;
  ## sorry-bearing artifacts do not satisfy spForbid/spAllow/spIgnore.
  for axiom in kaa.kaaAxiomSet():
    if axiom notin policy.allowedAxioms:
      return false
  # case-converted: policy.sorryPolicy
  if policy.sorryPolicy == spForbid:
    if kaa.kaaSorryScan().len > 0:
      return false
  elif policy.sorryPolicy in {spAllow, spIgnore}:
    if kaa.kaaSorryScan().len > 0:
      return false
  true

# ---------------------------------------------------------------------------
# C1.5 Decision Identity — VerificationPolicyRevision + DecisionIdentity
# ---------------------------------------------------------------------------
## VerificationPolicyRevision is a stable, deterministic digest of the
## VerificationPolicy.  DecisionIdentity = H(KAAIdentity + VerificationPolicyRevision).
## Policy changes must NOT contaminate execution identity.

func verificationPolicyRevision*(policy: VerificationPolicy): string {.raises: [].} =
  ## Stable, deterministic digest of the VerificationPolicy.
  ## Uses sorted axiom list for canonical ordering.
  sha256Hex(
    policy.allowedAxioms.sorted.join("|") & "|" &
    $policy.sorryPolicy
  )

func decisionIdentity*(kaaIdentity: string; policyRevision: string): string {.raises: [].} =
  sha256Hex(kaaIdentity & "|" & policyRevision)

# ---------------------------------------------------------------------------
# Run-level verdict — Authority Unification (Plan 1, INV-X1 inversion)
# ---------------------------------------------------------------------------
## The run-level counterpart of the unit-level authority: just as only
## `evaluate(KAA, Policy)` may produce `vdVerified`, ONLY `evaluateRunOutcome`
## may produce a run-level PASS (`vrPass`). run_accounting preserves raw
## state; the verdict/basis are decided here from (raw state + universe /
## REUSED evidence) per the decision tree in
## docs/spec/execution_accounting_contract.md §17:
##   PASS(PROVEN)      — obligation ≥1 ∧ KAA (fresh verified evidence) exists
##   PASS(NO_OBLIGATION) — non-empty universe ∧ all NOT_REQUIRED ∧ enumeration
##                        completed ∧ NoObligationProvenance ("0이라서 PASS" 금지)
##   PASS(REUSED)      — every satisfied unit's reuse basis established by the
##                       5-condition re-verification (the reducer performs the
##                       per-row verification on the execution path; VDA decides
##                       the final PASS and records the condition set)
##   FAIL(DISPROVED)   — proof-level failure with a replay-confirmed witness
##                       only (proofFailedCount ≥ 1 ∧ evidenceEstablished: the
##                       failing unit's §2.4d conjunction — status=failed ∧
##                       claimOutcome=clDisproved ∧ complete §2.2 quartet)
##   FAIL(NONE)        — proof-level failure whose disproof evidence is NOT
##                       replay-confirmed (cvUnresolved / cvSpurious demotion,
##                       or an unreplayable counterexample) — a failure without
##                       a claimed disproof (pre-DISPROVED behavior). The FAIL
##                       verdict is still proof-level: the evidence-established
##                       gate controls the BASIS only, never the verdict.
##   INCONCLUSIVE(NONE) — PASSED_UNSEALED (carrier obligations ran and passed
##                       but the canonical kernel seal is absent: never PASS)
##   BLOCKED(NONE)     — pending ∧ attempted==0 ∧ fact-gate
##   INCONCLUSIVE(NONE) — timeout (raw) · infra/evidence failure · vacuous ·
##                       skipped · contested · unresolved enumeration — never
##                       mixed into FAIL (the accounting's timeout→UNSATISFIED
##                       aggregation is preserved as the raw fact)
## Basis vocabulary: PASS → {PROVEN, REUSED, NO_OBLIGATION}; FAIL → DISPROVED
## when evidenceEstablished ∧ NONE otherwise; BLOCKED / INCONCLUSIVE → NONE.
## Only this module may reference `vrPass` in a value-producing position
## (evidence_truth_boundary_gate, table entry).

type NoObligationProvenance* = object
  ## Universe/OGR enumeration provenance for the NO_OBLIGATION PASS basis.
  ## The canonical OGR/eligibility enumeration completed over a NON-EMPTY
  ## universe and every unit was classified NOT_REQUIRED.
  universeEnumerated*: bool
  source*: string   ## provenance source label (e.g. "canonical_ogr_eligibility")

const restoredStateSource* = "restored_state_read_path"
  ## provenance label for a restored state — deliberately NOT an enumeration
  ## provenance (see evaluateRestoredStateRunOutcome).

func decideSatisfiedPass(
  accounting: RunAccounting;
  noObligation: NoObligationProvenance
): tuple[verdict: RunVerdict, basis: RunVerdictBasis, conditions: seq[string]]
    {.raises: [].} =
  ## PASS-branch projection consumed only by `makeRunOutcomeVerdict` after the
  ## §17.1/§17.2 binding preconditions have been established. Keeping the
  ## branch here preserves the constructor's single production point while
  ## keeping its decision tree within the architecture SLOC bound.
  result.verdict = vrInconclusive
  # Defensive fail-closed guard: a PASSED_UNSEALED unit is a carrier-obligation
  # pass without the canonical kernel seal — it is neither SATISFIED nor PASS.
  if accounting.passedUnsealedCount >= 1:
    return result
  if accounting.requiredCount >= 1:
    if accounting.satisfiedByFresh >= 1:
      result.verdict = vrPass
      result.basis = rbProven
    elif accounting.satisfiedByReused >= 1:
      result.verdict = vrPass
      result.basis = rbReused
      result.conditions = @[
        "subjectFingerprint", "executionBundleFingerprint",
        "executionConfigDigest", "artifactContentDigest", "toolchainIdentity"
      ]
  elif accounting.units.len >= 1 and noObligation.universeEnumerated:
    result.verdict = vrPass
    result.basis = rbNoObligation

func claimOutputsAligned(accounting: RunAccounting;
    claimOutputs: JsonNode): bool {.raises: [].} =
  ## Claim-path accounting alignment: when the state carries claimOutputs,
  ## every output must own exactly one REQUIRED accounting unit
  ## (`claim:<id>`) and no extra claim units may exist. Pre-fix states with
  ## claimOutputs but no claim units fail this guard → fail-closed (the
  ## claim output never establishes evidence without its accounting unit).
  if claimOutputs.isNil or claimOutputs.kind != JArray or claimOutputs.len == 0:
    return true
  var expectedUids: seq[string] = @[]
  for i, co in claimOutputs.elems:
    let uid = claimOutputUnitId(co, i)
    if uid in expectedUids:
      return false
    expectedUids.add(uid)
  var actualClaimUnits = 0
  for u in accounting.units:
    if not u.unitId.startsWith(claimUnitIdPrefix):
      continue
    inc actualClaimUnits
    if u.requirementDecision != rdRequired:
      return false
    if u.unitId notin expectedUids:
      return false
  actualClaimUnits == expectedUids.len

func claimSatisfactionGuardHolds(accounting: RunAccounting;
    claimOutputs: JsonNode): bool {.raises: [].} =
  ## Claim-path positive basis guard: every SATISFIED claim unit must be
  ## REQUIRED + FRESH and backed by the unique claim output whose proof
  ## predicate holds (common digest/identity validity + unsat + empty model +
  ## no replayWitness). Otherwise VDA fails closed INCONCLUSIVE.
  for u in accounting.units:
    if u.unitId.startsWith(claimUnitIdPrefix) and
        u.verificationOutcome == voSatisfied:
      if u.requirementDecision != rdRequired: return false
      if u.satisfactionSource != ssFresh: return false
      let co = claimOutputForUnit(claimOutputs, u.unitId)
      if co.isNil or not claimProofEstablished(co):
        return false
  true

func provenEvidenceClass(accounting: RunAccounting): EvidenceClass {.raises: [].} =
  ## Evidence class of a PASS/PROVEN outcome: classes present among REQUIRED
  ## SATISFIED units (claim solver-proof / lane fresh verification); mixed
  ## only when both classes contribute. Reused satisfied units do not change
  ## the PROVEN witness class.
  var laneFresh = false
  var claimProof = false
  for u in accounting.units:
    if u.requirementDecision != rdRequired: continue
    if u.verificationOutcome != voSatisfied: continue
    if u.unitId.startsWith(claimUnitIdPrefix):
      claimProof = true
    elif u.satisfactionSource == ssFresh:
      laneFresh = true
  if laneFresh and claimProof: ecMixed
  elif claimProof: ecSolverProof
  elif laneFresh: ecFreshVerification
  else: ecNone

type DisproofClassFacts = object
  established: bool
  evidenceClass: EvidenceClass

func disproofClassFacts(accounting: RunAccounting; evidenceEstablished: bool;
    claimOutputs: JsonNode): DisproofClassFacts {.raises: [].} =
  ## FAIL/DISPROVED evidence classes: lane failing units require the legacy
  ## replay-confirmed `evidenceEstablished` conjunction (#1759); claim failing
  ## units require the claim-path disproof predicate from their unique
  ## `claimOutputs` record. ALL failing units across classes must be
  ## established — any unestablished unit keeps FAIL/NONE. Evidence class is
  ## named honestly: a claim solver model is `solver-model`, never replayed.
  var claimFailures = 0
  var claimAllEstablished = true
  for u in accounting.units:
    if u.requirementDecision == rdRequired and
        u.verificationOutcome == voUnsatisfied and
        u.unitId.startsWith(claimUnitIdPrefix):
      inc claimFailures
      let co = claimOutputForUnit(claimOutputs, u.unitId)
      if co.isNil or not claimDisproofEstablished(co):
        claimAllEstablished = false
  let countedOk = claimFailures <= accounting.proofFailedCount
  let laneFailures =
    if countedOk: accounting.proofFailedCount - claimFailures else: 0
  let claimOk = claimFailures == 0 or claimAllEstablished
  let laneOk = laneFailures == 0 or evidenceEstablished
  if accounting.proofFailedCount >= 1 and countedOk and claimOk and laneOk and
      claimFailures + laneFailures >= 1:
    result.established = true
    if claimFailures > 0 and laneFailures > 0:
      result.evidenceClass = ecMixed
    elif claimFailures > 0:
      result.evidenceClass = ecSolverModel
    else:
      result.evidenceClass = ecReplayConfirmed

func makeRunOutcomeVerdict(
  accounting: RunAccounting;
  noObligation: NoObligationProvenance;
  factGateActive: bool;
  identityBound: bool = true;
  subjectBound: bool = true;
  evidenceEstablished: bool = false;
  differential: DifferentialObservation = doNone;
  claimOutputs: JsonNode = nil
): RunOutcome {.raises: [].} =
  ## Private run-verdict constructor — the SINGLE run-level PASS production
  ## point (the KAA analogue of makeVerifiedDecision). Only the evaluate*
  ## entry points below may call it.
  ##
  ## `identityBound` is the read-path identity precondition (contract §17.1):
  ## `true` on the execution path, where the state was produced under the
  ## context measured now, and `revalidateRestoredStateIdentity(...).established`
  ## on the read path. `subjectBound` is the run-subject precondition (§17.2):
  ## the run recorded a measurable commit/tree and, on the read path, that
  ## subject still matches the current one. Both gate the PASS branches ONLY —
  ## rules 1-6 and 10 are facts of the run itself and stay reachable whatever
  ## the binding is, so an unbound state can never obtain a MORE favourable
  ## verdict by hiding them.
  ##
  ## `evidenceEstablished` is the replay-confirmed disproof fact (§17 rule 1):
  ## true iff the governed evidence carrier is non-empty and EVERY carrier
  ## unit's §2.4d conjunction holds (row status=failed ∧ claimOutcome=clDisproved
  ## ∧ complete §2.2 quartet — the shared
  ## `machineEstablishedOf(collectUnitQuartet(...))` producer on the execution
  ## path, `findingEvidence` all-entry check on the restored-state read path).
  ## All-carrier (not any) is fail-closed: a state with ANY
  ## `machineEstablished=false` unit never claims DISPROVED and the CI
  ## diagnostic pairing (unit.unresolved, basis=DISPROVED) is impossible. It
  ## gates the BASIS ONLY: `proofFailedCount ≥ 1` still decides `verdict=FAIL`;
  ## `FAIL/DISPROVED` is emitted only when the evidence is established,
  ## otherwise `FAIL/NONE` (fail-closed: `basis` must never claim a refutation
  ## the recorded witness does not establish).
  result = RunOutcome(
    planComplete: accounting.runOutcome.planComplete,
    executionComplete: accounting.runOutcome.executionComplete,
    verificationComplete: accounting.runOutcome.verificationComplete,
    differential: differential
  )
  let aligned = claimOutputsAligned(accounting, claimOutputs)
  # Verdict precedence (decision tree, contract §17 — FAIL 축소: FAIL is
  # exclusively proof-level; everything else classifies down/inconclusive).
  # Differential control SAT: the indictment is the spec injection itself,
  # not the subject (adopted_model_observation_contract §2.6 criterion 6,
  # §4 row 3). Fail-closed and ranked ahead of every other proof-level
  # branch: a SAT control never yields PASS/BLOCKED/INCONCLUSIVE and never
  # claims a subject DISPROOF. VDA assigns basis SPEC_INJECTION here.
  if differential == doControlSat:
    result.verdict = vrFail
    result.basis = rbSpecInjection
  elif accounting.proofFailedCount >= 1:
    result.verdict = vrFail
    if aligned:
      let facts = disproofClassFacts(accounting, evidenceEstablished,
        claimOutputs)
      if facts.established:
        result.basis = rbDisproved
        result.evidenceClass = facts.evidenceClass
      else:
        result.basis = rbNone
    else:
      result.basis = rbNone
  elif accounting.timeoutUnsatCount >= 1:
    # timeout rows are a raw fact — VDA interprets them as INCONCLUSIVE,
    # never as FAIL (the accounting aggregation is left untouched).
    result.verdict = vrInconclusive
  elif accounting.passedUnsealedCount >= 1:
    # PASSED_UNSEALED: the carrier obligations ran and passed (solver unsat)
    # but the canonical kernel seal is absent. Accounted as passed on the
    # result axis (not PENDING), yet VDA never decides PASS without the seal
    # — explicit fail-closed branch, ranked ahead of the PASS rules.
    result.verdict = vrInconclusive
  elif accounting.pendingCount >= 1:
    if accounting.attemptedCount == 0 and factGateActive:
      result.verdict = vrBlocked
    else:
      # attempted-but-unresolved (not_verifiable/vacuous/skipped/…) or a
      # reuse row whose REUSED basis was not established → INCONCLUSIVE;
      # VDA must not decide PASS on it (fail-closed).
      result.verdict = vrInconclusive
  elif accounting.contestedCount >= 1:
    # report-consistency failure (REQUIRED ∧ runtime no_obligation) — never
    # satisfying, never a proof-level failure → INCONCLUSIVE.
    result.verdict = vrInconclusive
  elif accounting.unresolvedDecisionCount >= 1:
    # obligation enumeration incomplete → PASS impossible.
    result.verdict = vrInconclusive
  elif identityBound and subjectBound:
    # Claim-path alignment/positive-evidence guard: claim output satisfaction
    # is established ONLY by the claim-proof predicate against the matching
    # claim accounting unit; any misalignment or unestablished claim
    # satisfaction fails closed INCONCLUSIVE (never PASS on lane-only rows
    # ignoring persisted claimOutputs).
    if not aligned or not claimSatisfactionGuardHolds(accounting, claimOutputs):
      result.verdict = vrInconclusive
    else:
      # REUSED is a provenance/basis, not a decision-maker: the per-row
      # 5-condition re-verification (reducer) established the basis for every
      # reuse row (rejected rows are PENDING and would have hit the branch
      # above); VDA decides the final PASS here. `decideSatisfiedPass`
      # fail-closes an unreachable reducer-invariant violation.
      let pass = decideSatisfiedPass(accounting, noObligation)
      result.verdict = pass.verdict
      result.basis = pass.basis
      result.reusedConditionsMet = pass.conditions
      if result.verdict == vrPass and result.basis == rbProven:
        result.evidenceClass = provenEvidenceClass(accounting)
  else:
    # empty universe, absent enumeration, or an UNBOUND identity/subject —
    # zero units never imply PASS, and an unbound state may not assert a PASS
    # at all (§17.1 identity, §17.2 run subject).
    result.verdict = vrInconclusive

proc evaluateRunOutcome*(
  accounting: RunAccounting;
  noObligation: NoObligationProvenance;
  factGateActive: bool;
  subjectBound: bool = true;
  evidenceEstablished: bool = false;
  differential: DifferentialObservation = doNone;
  claimOutputs: JsonNode = nil
): RunOutcome {.raises: [].} =
  ## Run-level decision boundary (INV-X1 inversion): the ONLY authority that
  ## may produce a run-level PASS. Input = raw accounting state + universe
  ## enumeration provenance + fact-gate signal + run-subject binding +
  ## replay-confirmed disproof evidence (lane units) + persisted claimOutputs
  ## (claim-path evidence predicates: complete solver model for disproof,
  ## digest-verified spec + unsat + empty model for proof). Execution path: the
  ## state was produced under the context measured now, so the identity
  ## precondition of §17.1 holds by construction; `subjectBound` is false when
  ## the run could not record a measurable commit/tree (§17.2).
  ## `evidenceEstablished` defaults to false (fail-closed: a caller without the
  ## witness never obtains DISPROVED); legacy lane callers keep its
  ## replay-confirmed semantics (evidenceClass=replay-confirmed).
  makeRunOutcomeVerdict(accounting, noObligation, factGateActive, true,
    subjectBound, evidenceEstablished, differential, claimOutputs)

# ---------------------------------------------------------------------------
# Read path — restored state (contract §15.3 + §17.1 + §17.2)
# ---------------------------------------------------------------------------
## A persisted run STATE is the other carrier of a verdict: a different process
## reads it back, possibly from a cache that outlived the run that produced it.
## The re-validation itself (`revalidateRestoredStateIdentity`) and the demotion
## (`demoteRestoredReusedUnits`) are pure projections in run_accounting; the
## DECISION they feed belongs here, because this module is the sole run-verdict
## writer (INV-X1 inversion, §9). No other code path may write
## verdict/basis/gateVerdict.
##
## The identity precondition (§17.1) gates the PASS branches ONLY:
##   - rules 1-6 and 10 are unchanged. A proof-level FAIL, a timeout, a PENDING
##     unit, a contested or unresolved enumeration are facts of the run itself
##     and are not identity-dependent — an unbound envelope must never be able
##     to obtain a MORE favourable verdict by hiding them.
##   - the PASS rules (7 PROVEN / 8 REUSED / 9 NO_OBLIGATION) additionally
##     require the state to be bound to the current execution identity. An
##     unbound state cannot assert a PASS: the satisfaction it records was
##     established under an identity that is no longer provably current, which
##     is §15.0's "a cache is acceleration, never evidence and never a verdict
##     input" applied to the state as a whole.
##
## The case that fixes this: a FRESH-ONLY state (demoted == 0 — nothing was
## REUSED, so the demotion is silent) whose envelope cannot be bound reads as
## INCONCLUSIVE, never PASS. `demoted == 0` is a statement about the rows, not
## about the identity: §17 rule 7 (`requiredCount ≥ 1 ∧ fresh ≥ 1 → PASS
## basis PROVEN`) is decided on BOUND state, and the unbound reading of that
## same state is the fail-closed `otherwise` branch. BLOCKED remains reachable
## on its own §17 rule 3 terms (PENDING ∧ nothing attempted ∧ fact-gate), not
## as a synonym for "the envelope did not bind".

func restoredStateEvidenceEstablished(stateJson: JsonNode): bool {.raises: [].} =
  ## Read-path replay-confirmed disproof signal (§17 rule 1): the restored
  ## state's persisted `findingEvidence` carries, per governed unit, the §2.4d
  ## conjunction result (`machineEstablished`) the execution path persisted
  ## from `machineEstablishedOf(collectUnitQuartet(...))`, beside its
  ## `rowStatus` / `claimOutcome` observations.
  ##
  ## Fail-closed ALL-carrier conjunction (the same shape the execution path
  ## requires): the carrier must be a non-empty object and EVERY entry must be
  ## an established disproof — `rowStatus == "failed"`, `claimOutcome ==
  ## "clDisproved"`, and a boolean `machineEstablished == true`. A state with
  ## no `findingEvidence` block (e.g. a Kani-lane state), any entry with
  ## `machineEstablished == false` (a cvUnresolved/cvSpurious demotion), or a
  ## malformed entry → no established disproof → FAIL/NONE, never a claimed
  ## DISPROVED. (Pre-DISPROVED states carrying a replay-confirmed witness
  ## re-decide to DISPROVED from this record; old states whose witness was not
  ## replay-confirmed stay NONE.)
  let ev = stateJson{"findingEvidence"}
  if ev.isNil or ev.kind != JObject or ev.len == 0:
    return false
  for _, entry in ev.pairs:
    if entry.isNil or entry.kind != JObject:
      return false
    if entry{"rowStatus"}.getStr("") != "failed":
      return false
    if entry{"claimOutcome"}.getStr("") != "clDisproved":
      return false
    let me = entry{"machineEstablished"}
    if me.isNil or me.kind != JBool or not me.getBool():
      return false
  true

func restoredStateFactGateActive(stateJson: JsonNode): bool {.raises: [].} =
  ## Read-path fact-gate signal (§17 rule 3): the run recorded blocked nodes.
  ## There is no live gate process on the read path — the recorded
  ## blockedNodes ARE the record that a fact-gate fired.
  let blocked = stateJson{"blockedNodes"}
  not blocked.isNil and blocked.kind == JArray and blocked.len > 0

func evaluateRestoredStateRunOutcome*(
  stateJson: JsonNode;
  reval: RestoredStateRevalidation;
  ctx: ReuseVerificationContext = defaultReuseVerificationContext();
  subjectBound: bool = true
): JsonNode {.raises: [].} =
  ## Restored-state read path — the §17 decision, owned by this module.
  ## Mutates and returns `stateJson`: demotes the REUSED satisfactions the
  ## re-validation could not establish (state-level (b)(c)(e) and per-row
  ## (a)-(e) subject/reuseRecord binding), then writes the authority-decided
  ## `runOutcome` block (raw completeness projections + verdict/basis/
  ## gateVerdict) beside the re-validation telemetry.
  ##
  ## The decision re-runs with both preconditions: the identity binding from
  ## `reval.established` and the run-subject binding from `subjectBound`.
  ## An established, subject-bound envelope with nothing demoted re-decides
  ## to the same verdict without adding read-time telemetry.
  if stateJson.isNil or stateJson.kind != JObject: return stateJson
  let demotedCandidates = demoteRestoredCandidateUnits(stateJson)
  let demoted = demoteRestoredReusedUnits(stateJson, reval, ctx)
  let priorDifferential = stateJson{"runOutcome"}{"differential"}.getStr("")
  let demotedClaims = demoteRestoredClaimUnits(stateJson)
  let outcome = makeRunOutcomeVerdict(
    runAccountingFromJson(stateJson{"runAccounting"}),
    NoObligationProvenance(universeEnumerated: false, source: restoredStateSource),
    restoredStateFactGateActive(stateJson),
    reval.established,
    subjectBound,
    restoredStateEvidenceEstablished(stateJson),
    parseDifferential(priorDifferential),
    stateJson{"claimOutputs"})
  let outcomeJson = runOutcomeToJson(outcome)
  if not reval.established or demoted > 0 or demotedCandidates > 0 or
      demotedClaims > 0 or not subjectBound:
    var reasons = newJArray()
    for reason in reval.reasons: reasons.add(%reason)
    outcomeJson["readTimeRevalidation"] = %*{
      "established": reval.established,
      "demotedReusedUnits": demoted,
      "demotedCandidateUnits": demotedCandidates,
      "demotedClaimUnits": demotedClaims,
      "reasons": reasons
    }
  stateJson["runOutcome"] = outcomeJson
  result = stateJson

func applyRestoredStateSubjectBinding*(
  stateJson: JsonNode;
  subjectBound: bool
): JsonNode {.raises: [].} =
  ## Read-path run-subject admission (§17.2): re-decide the restored state's
  ## PASS branches with the run-subject precondition supplied by the report
  ## path. The identity precondition already recorded by
  ## evaluateRestoredStateRunOutcome is preserved; when that telemetry is absent
  ## the state was returned established, so identity is bound.
  ##
  ## This function can only DEMOTE a PASS (subjectBound=false). It never
  ## upgrades a state that the identity/accounting decision already rejected:
  ## every non-PASS rule precedes the PASS branches, and the recorded identity
  ## telemetry is carried forward. It does not re-demote REUSED units — the
  ## identity read path already did that.
  if stateJson.isNil or stateJson.kind != JObject: return stateJson
  let prior = stateJson{"runOutcome"}
  if prior.isNil or prior.kind != JObject: return stateJson
  let revalidation = prior{"readTimeRevalidation"}
  let identityBound =
    if revalidation.isNil: true
    else: revalidation{"established"}.getBool(false)
  let outcome = makeRunOutcomeVerdict(
    runAccountingFromJson(stateJson{"runAccounting"}),
    NoObligationProvenance(universeEnumerated: false, source: restoredStateSource),
    restoredStateFactGateActive(stateJson),
    identityBound,
    subjectBound,
    restoredStateEvidenceEstablished(stateJson),
    parseDifferential(prior{"differential"}.getStr("")),
    stateJson{"claimOutputs"})
  let outcomeJson = runOutcomeToJson(outcome)
  if not revalidation.isNil:
    outcomeJson["readTimeRevalidation"] = revalidation
  stateJson["runOutcome"] = outcomeJson
  result = stateJson

{.pop.}
