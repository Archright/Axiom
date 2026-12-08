import core/trusted/layer_declaration
axiomLayer "trusted"
{.push raises: [].}

## Pure parent-claim composition rule for the Stage 3 property-directed
## reduction schema (docs/spec/stage3_decomposer_expansion_contract.md §2.2).
##
## The rule consumes already-derived child claims and composition evidence. It
## does not re-derive leaf claims, does not create a second semantic authority,
## and never upgrades a child outcome to a parent PASS or FAIL. A composed
## result is a modular result only.

import std/[algorithm, options, sets, tables]
import core/crypto/hash_kernel
import core/proof/proof_dependency_closure
import core/trusted/assurance_profile
import core/trusted/axiom_pragmas_lite
import core/trusted/claim_authority
import core/trusted/evidence_calculus
import core/types/results

type
  ComposeError* = enum
    ceInvalidParentIdentity
    ceNoChildren
    ceDuplicateSubObligation
    ceChildIdentityMismatch
    ceChildEvidenceInvalid
    ceClosureCoverageMismatch
    ceUnaccountedOverlap
    ceNoOpSplit
    ceRecordedMismatch

  ModularVerdict* = enum
    mvComposedVerified   ## modular verified result; never end-to-end proof
    mvComposedRefuted    ## modular refuted result with witness coverage
    mvNoVerdict          ## UNKNOWN/INFEASIBLE/blocked/unsupported/unresolved
    mvInvalid            ## invalid child evidence makes the parent invalid

  ChildOutcomeClass = enum
    cocProved
    cocRefuted
    cocNoVerdict
    cocInvalid

  ChildClaim* = object
    subObligationId*: string
    compositionRole*: string
    closure*: ClosureResult
    context*: ClaimContext
    policy*: AssurancePolicy
    claim*: VerifiedClaim
    infeasible*: bool

  CompositionObligation* = object
    obligationId*: string
    identity*: string
    discharged*: bool
    refinementEvidenceId*: string
    witnessCoverage*: bool
    sharedDependencies*: seq[string]

  CompositionInput* = object
    schemaIdentity*: string
    schemaRecordDigest*: string
    propertyId*: string
    parentClosure*: ClosureResult
    subjectId*: string
    specificationId*: string
    semanticProfileId*: string
    dependencySnapshotId*: string
    policyId*: string
    compositionEvidenceId*: string
    children*: seq[ChildClaim]
    obligation*: CompositionObligation

  ComposedClaim* = object
    schemaIdentity*: string
    schemaRecordDigest*: string
    propertyId*: string
    subjectId*: string
    specificationId*: string
    semanticProfileId*: string
    parentClosureDigest*: string
    orderedChildIdentities*: seq[string]
    compositionObligationId*: string
    compositionEvidenceId*: string
    dependencySnapshotId*: string
    policyId*: string
    verdict*: ModularVerdict
    parentEvidenceId*: string

const childOutcomeClass: array[VerificationOutcomeRef, ChildOutcomeClass] = [
  cocProved,     # clProved
  cocRefuted,    # clDisproved
  cocNoVerdict,  # clUnknown
  cocNoVerdict,  # clUnsupported
  cocNoVerdict,  # clNoSpecification
  cocNoVerdict,  # clDependencyBlocked
  cocInvalid,    # clInvalidEvidence
]

func addField(buf: var string; value: string) {.raises: [].} =
  buf.add($value.len)
  buf.add(':')
  buf.add(value)

func addCount(buf: var string; value: int) {.raises: [].} =
  addField(buf, $value)

func sortedUnique(values: seq[string]): seq[string] {.raises: [].} =
  var sorted = values
  sorted.sort()
  for value in sorted:
    if result.len == 0 or result[^1] != value:
      result.add(value)

func sameSet(a, b: HashSet[string]): bool {.raises: [].} =
  if a.len != b.len:
    return false
  for value in a:
    if not b.contains(value):
      return false
  true

func cmpChild(a, b: ChildClaim): int {.raises: [].} =
  cmp(a.subObligationId, b.subObligationId)

func orderedChildren(children: seq[ChildClaim]): seq[ChildClaim] {.raises: [].} =
  result = children
  result.sort(cmpChild)

func childIdentity(child: ChildClaim): string {.raises: [].} =
  if child.infeasible:
    return "infeasible|" & child.subObligationId
  "claim|" & child.claim.claimId

func parentIdentityComplete(input: CompositionInput): bool {.raises: [].} =
  input.schemaIdentity.len > 0 and
    input.schemaRecordDigest.len > 0 and
    input.propertyId.len > 0 and
    input.parentClosure.closureDigest.len > 0 and
    input.parentClosure.members.len > 0 and
    input.subjectId.len > 0 and
    input.specificationId.len > 0 and
    input.semanticProfileId.len > 0 and
    input.dependencySnapshotId.len > 0 and
    input.policyId.len > 0 and
    input.compositionEvidenceId.len > 0 and
    input.obligation.obligationId.len > 0 and
    input.obligation.identity.len > 0

func childIdentityComplete(child: ChildClaim): bool {.raises: [].} =
  if child.subObligationId.len == 0 or
      child.compositionRole.len == 0 or
      child.closure.closureDigest.len == 0 or
      child.closure.members.len == 0:
    return false
  if child.infeasible:
    return true
  child.claim.claimId.len > 0 and
    child.claim.evidenceId.len > 0 and
    child.claim.subjectId.len > 0 and
    child.claim.specificationId.len > 0 and
    child.claim.semanticProfileId.len > 0 and
    child.claim.dependencySnapshotId.len > 0 and
    child.claim.policyId.len > 0

func childMatchesParent(child: ChildClaim; input: CompositionInput): bool {.raises: [].} =
  if child.infeasible:
    return true
  child.claim.subjectId == input.subjectId and
    child.claim.specificationId == input.specificationId and
    child.claim.semanticProfileId == input.semanticProfileId and
    child.claim.dependencySnapshotId == input.dependencySnapshotId and
    child.claim.policyId == input.policyId

func childEvidenceValid(child: ChildClaim): bool {.raises: [], axiomDecision.} =
  if child.infeasible:
    return true
  deriveClaim(child.context, child.policy) == child.claim

func coverageError(input: CompositionInput): Option[ComposeError] {.raises: [], axiomDecision.} =
  var parentMembers = initHashSet[string]()
  for member in input.parentClosure.members:
    if member.len == 0 or parentMembers.contains(member):
      return some(ceClosureCoverageMismatch)
    parentMembers.incl(member)

  var unionMembers = initHashSet[string]()
  var memberCounts = initTable[string, int]()
  for child in input.children:
    var childMembers = initHashSet[string]()
    for member in child.closure.members:
      if member.len == 0 or childMembers.contains(member):
        return some(ceClosureCoverageMismatch)
      childMembers.incl(member)
      unionMembers.incl(member)
      memberCounts[member] = memberCounts.getOrDefault(member, 0) + 1

  if not sameSet(unionMembers, parentMembers):
    return some(ceClosureCoverageMismatch)

  var shared = initHashSet[string]()
  for member in input.obligation.sharedDependencies:
    if member.len == 0:
      return some(ceUnaccountedOverlap)
    shared.incl(member)

  for member, count in memberCounts:
    if count > 1 and not shared.contains(member):
      return some(ceUnaccountedOverlap)

  if input.children.len == 1 and
      sortedUnique(input.children[0].closure.members) ==
        sortedUnique(input.parentClosure.members):
    return some(ceNoOpSplit)

  none(ComposeError)

func inputError(input: CompositionInput): Option[ComposeError] {.raises: [], axiomDecision.} =
  if not parentIdentityComplete(input):
    return some(ceInvalidParentIdentity)
  if input.children.len == 0:
    return some(ceNoChildren)

  var seen = initHashSet[string]()
  for child in input.children:
    if not childIdentityComplete(child):
      return some(ceChildEvidenceInvalid)
    if not childEvidenceValid(child):
      return some(ceChildEvidenceInvalid)
    if not childMatchesParent(child, input):
      return some(ceChildIdentityMismatch)
    if seen.contains(child.subObligationId):
      return some(ceDuplicateSubObligation)
    seen.incl(child.subObligationId)

  coverageError(input)

func compositionVerdict(input: CompositionInput): ModularVerdict {.raises: [], axiomDecision.} =
  var anyInvalid = false
  var anyNoVerdict = false
  var anyRefuted = false
  var anyProved = false

  for child in input.children:
    if child.infeasible:
      anyNoVerdict = true
      continue
    let outcomeClass = childOutcomeClass[child.claim.outcome]
    anyInvalid = anyInvalid or outcomeClass == cocInvalid
    anyNoVerdict = anyNoVerdict or outcomeClass == cocNoVerdict
    anyRefuted = anyRefuted or outcomeClass == cocRefuted
    anyProved = anyProved or outcomeClass == cocProved
    if outcomeClass == cocRefuted and not input.obligation.witnessCoverage:
      anyNoVerdict = true

  if anyInvalid:
    return mvInvalid
  if anyNoVerdict:
    return mvNoVerdict
  if anyRefuted:
    if input.obligation.discharged:
      return mvComposedRefuted
    return mvNoVerdict
  if anyProved and input.obligation.discharged and
      input.obligation.refinementEvidenceId.len > 0:
    return mvComposedVerified
  mvNoVerdict

func computeParentEvidenceId(input: CompositionInput): string {.raises: [].} =
  let children = orderedChildren(input.children)
  var canonical = "AXIOM-STAGE3-PARENT-EVIDENCE-V1"
  addField(canonical, input.schemaIdentity)
  addField(canonical, input.schemaRecordDigest)
  addField(canonical, input.propertyId)
  addField(canonical, input.parentClosure.closureDigest)
  addField(canonical, input.compositionEvidenceId)
  addField(canonical, input.dependencySnapshotId)
  addField(canonical, input.policyId)
  addField(canonical, input.obligation.obligationId)
  addField(canonical, input.obligation.identity)
  addField(canonical, input.obligation.refinementEvidenceId)
  addCount(canonical, children.len)
  for child in children:
    addField(canonical, child.subObligationId)
    addField(canonical, childIdentity(child))
    addField(canonical, child.closure.closureDigest)
  sha256Hex(canonical)

func composeParentClaim*(input: CompositionInput): Result[ComposedClaim, ComposeError] {.raises: [], axiomDecision.} =
  ## Pure composition of already-derived child claims. Structural integrity
  ## violations fail closed; propagation terminals are represented as a
  ## modular verdict, never as a parent PASS or FAIL.
  let failure = inputError(input)
  if failure.isSome:
    return err(failure.get())

  let children = orderedChildren(input.children)
  var identities: seq[string] = @[]
  for child in children:
    identities.add(childIdentity(child))

  result = ok(ComposedClaim(
    schemaIdentity: input.schemaIdentity,
    schemaRecordDigest: input.schemaRecordDigest,
    propertyId: input.propertyId,
    subjectId: input.subjectId,
    specificationId: input.specificationId,
    semanticProfileId: input.semanticProfileId,
    parentClosureDigest: input.parentClosure.closureDigest,
    orderedChildIdentities: identities,
    compositionObligationId: input.obligation.obligationId,
    compositionEvidenceId: input.compositionEvidenceId,
    dependencySnapshotId: input.dependencySnapshotId,
    policyId: input.policyId,
    verdict: compositionVerdict(input),
    parentEvidenceId: computeParentEvidenceId(input)))

func verifyComposition*(
    input: CompositionInput;
    recorded: ComposedClaim
): Result[ComposedClaim, ComposeError] {.raises: [], axiomDecision.} =
  ## Recompute the composition and reject any recorded mismatch.
  let recomputed = composeParentClaim(input)
  if recomputed.isErr:
    return err(recomputed.error)
  let actual = recomputed.get()
  if recorded.parentEvidenceId != actual.parentEvidenceId or
      recorded.verdict != actual.verdict or
      recorded.orderedChildIdentities != actual.orderedChildIdentities or
      recorded.parentClosureDigest != actual.parentClosureDigest or
      recorded.compositionObligationId != actual.compositionObligationId or
      recorded.compositionEvidenceId != actual.compositionEvidenceId or
      recorded.dependencySnapshotId != actual.dependencySnapshotId or
      recorded.policyId != actual.policyId or
      recorded.schemaIdentity != actual.schemaIdentity or
      recorded.schemaRecordDigest != actual.schemaRecordDigest or
      recorded.propertyId != actual.propertyId or
      recorded.subjectId != actual.subjectId or
      recorded.specificationId != actual.specificationId or
      recorded.semanticProfileId != actual.semanticProfileId:
    return err(ceRecordedMismatch)
  ok(actual)

{.pop.}