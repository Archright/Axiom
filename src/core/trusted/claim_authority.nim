import core/trusted/layer_declaration
axiomLayer "trusted"
{.push raises: [].}

import std/strutils
import std/sequtils
import core/crypto/hash_kernel
import core/trusted/specification_artifact
import core/trusted/evidence_calculus
import core/trusted/dependency_snapshot
import core/trusted/assurance_profile

## Phase 3 — Claim Authority.
##
## The single and pure answer to "who decides the verification result":
##
##   EvidenceBundle -> deriveClaim(context, policy) -> VerifiedClaim
##
## Certificate / VerifiedSet / VKD / CI are projections of a Claim and NEVER
## determine one. A certificate status/label is NOT an input to deriveClaim.

type
  EvidenceValidity* = enum
    evValid       ## required artifacts consistent & complete enough to judge
    evIncomplete  ## valid but insufficient info for proof judgment -> UNKNOWN
    evInvalid     ## internal invariant violated / identity-content mismatch -> INVALID_EVIDENCE

  InputClassification* = enum
    icEvidenceInvalid
    icDependencyBlocked
    icUnsupported
    icNoSpecification
    icInconclusive
    icCounterexample
    icProofSuccess

  ClaimSignal* = enum
    psUnsat
    psCounterexample
    psReplayCounterexample ## Deterministic replay observed an exact in-domain
                            ## input violating an explicitly adopted universal
                            ## specification. NOT a solver proof and NOT a
                            ## whole-module correctness claim.
    psUnknown
    psNotEncodable
    psKernelAccepted  ## Lean kernel accepted the sealed obligation (KAA).
                      ## Distinct from psUnsat: no SMT solver produced it.

  ClaimContext* = object
    subjectId*: string
    sourceIdentity*: string
    specification*: SpecificationArtifact
    semanticProfileId*: string
    obligationGenerated*: bool
    supported*: bool
    dependenciesSatisfied*: bool
    proofSignal*: ClaimSignal
    evidenceBundle*: EvidenceBundle
    policyId*: string

  VerifiedClaim* = object
    subjectId*: string
    outcome*: VerificationOutcomeRef
    assurance*: AssuranceProfile
    specificationId*: SpecID
    semanticProfileId*: string
    obligationId*: string
    evidenceId*: string
    dependencySnapshotId*: string
    policyId*: string
    claimId*: string

func isHexOfLen(s: string; n: int): bool {.raises: [].} =
  if s.len != n:
    return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f', 'A'..'F'}:
      return false
  true

func replayWitnessValid*(r: ReplayEvidence): bool {.raises: [].} =
  ## Structural admission for the replay-refutation signal. This deliberately
  ## does NOT establish the truth of the predicate: it only proves that the
  ## observation is a complete, exact-input, replay-agreed refutation of an
  ## explicitly adopted universal specification. The observed/expected
  ## inequality and the universal spec itself are checked by deriveClaim.
  r.checker.len > 0 and
    r.artifactDigest.len > 0 and
    r.result == "valid" and
    r.universalSpec and
    r.domainDeclared and
    r.featureScope.len > 0 and
    r.exactInput.len > 0 and
    r.declaredPredicate.len > 0 and
    r.replayVerdict == "rvAgree" and
    r.observedOutput.len > 0 and
    r.replayCommand.len > 0 and
    r.toolchain.len > 0 and
    r.hostPlatform.len > 0 and
    r.source.len > 0 and
    isHexOfLen(r.subjectGitRef, 40) and
    isHexOfLen(r.subjectTreeMerkle, 40) and
    isHexOfLen(r.moduleSha256, 64)

func validateEvidence*(bundle: EvidenceBundle): EvidenceValidity {.raises: [].} =
  ## Pure gate BEFORE outcome derivation. NEVER reads a certificate label.
  let spec = bundle.specificationArtifact
  if spec.canonicalSpecIR.len == 0:
    return evInvalid          # corrupt/missing spec identity -> INVALID_EVIDENCE
  if bundle.facts.replay.result.len > 0:
    let r = bundle.facts.replay
    if replayWitnessValid(r) and r.declaredPredicate in spec.canonicalSpecIR:
      return evValid
    return evInvalid
  if bundle.facts.solver.solverIdentity.len == 0 and bundle.facts.solver.smtHash.len == 0:
    return evIncomplete       # valid but insufficient (no solver identity) -> UNKNOWN
  evValid

func deriveAssurance*(ctx: ClaimContext): AssuranceProfile {.raises: [].} =
  AssuranceProfile(
    specificationAuthority: isAuthorizedForVerification(ctx.specification.origin),
    translationTrust: ctx.supported,
    solverEvidence: ctx.proofSignal in {psUnsat, psCounterexample},
    replayability: ctx.proofSignal == psReplayCounterexample,
    kernelChecking: ctx.proofSignal == psKernelAccepted
  )

const signalOutcomes: array[ClaimSignal, VerificationOutcomeRef] = [
  clProved,       # psUnsat
  clDisproved,    # psCounterexample
  clDisproved,    # psReplayCounterexample (conditional below)
  clUnknown,      # psUnknown
  clUnsupported,  # psNotEncodable
  clProved        # psKernelAccepted
]

func deriveClaim*(ctx: ClaimContext; policy: AssurancePolicy): VerifiedClaim {.raises: [].} =
  ## The single semantic authority. NEVER reads a certificate label/metric.
  let v = validateEvidence(ctx.evidenceBundle)

  result.subjectId = ctx.subjectId
  result.policyId = ctx.policyId

  # --- outcome (condition-based; mutually exclusive by construction) ---
  if v == evInvalid:
    result.outcome = clInvalidEvidence
  elif not isAuthorizedForVerification(ctx.specification.origin):
    result.outcome = clNoSpecification       # MINED / LLM spec -> NOT PROVED
  elif not ctx.supported:
    result.outcome = clUnsupported
  elif not ctx.dependenciesSatisfied:
    result.outcome = clDependencyBlocked
  elif v == evIncomplete:
    result.outcome = clUnknown               # valid-but-insufficient -> inconclusive
  else:
    result.outcome = signalOutcomes[ctx.proofSignal]
    if ctx.proofSignal == psReplayCounterexample and
        ctx.evidenceBundle.facts.replay.observedBool ==
          ctx.evidenceBundle.facts.replay.expectedBool:
      # A replay observation is a refutation only if it actually disagrees
      # with the adopted universal predicate. Agreement is inconclusive.
      result.outcome = clUnknown

  # PROVED additionally requires an actual (non-vacuous) obligation.
  if result.outcome == clProved and not ctx.obligationGenerated:
    result.outcome = clUnknown

  result.assurance = deriveAssurance(ctx)
  result.specificationId = ctx.specification.specIdentity
  result.semanticProfileId = ctx.semanticProfileId
  result.obligationId = (if ctx.obligationGenerated: "obl:" & ctx.semanticProfileId else: "none")
  result.dependencySnapshotId = ctx.evidenceBundle.dependencySnapshot.snapshotHash
  if ctx.proofSignal == psReplayCounterexample:
    let r = ctx.evidenceBundle.facts.replay
    result.evidenceId = sha256Hex(
      "replay|" & r.checker & "|" & r.artifactDigest & "|" &
      r.subjectGitRef & "|" & r.subjectTreeMerkle & "|" & r.moduleSha256 &
      "|" & r.featureScope & "|" & r.exactInput & "|" & r.declaredPredicate &
      "|" & $r.observedBool & "|" & $r.expectedBool & "|" & r.replayVerdict)
  else:
    result.evidenceId = sha256Hex(
      string(ctx.evidenceBundle.facts.solver.solverIdentity) & "|" &
      ctx.evidenceBundle.facts.solver.smtHash)

  result.claimId = sha256Hex(
    result.subjectId & "|" & $result.outcome &
    "|" & $result.assurance.specificationAuthority & $result.assurance.translationTrust &
        $result.assurance.solverEvidence & $result.assurance.replayability & $result.assurance.kernelChecking &
    "|" & result.specificationId & "|" & result.semanticProfileId &
    "|" & result.obligationId & "|" & result.evidenceId &
    "|" & result.dependencySnapshotId & "|" & result.policyId)

{.pop.}
