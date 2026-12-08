import std/[algorithm, strutils, unittest]
import core/proof/proof_dependency_closure
import core/trusted/assurance_profile
import core/trusted/claim_authority
import core/trusted/dependency_snapshot
import core/trusted/evidence_calculus
import core/trusted/parent_claim_composition
import core/trusted/specification_artifact
import core/trusted/stage3_schema_identity
import core/types/results

const
  Subject = "subject:parent"
  Policy = "apV1"
  Schema = Stage3PropertyDirectedReductionV1Id

func schemaDigest(): string =
  stage3SchemaRecordDigest(Stage3PropertyDirectedReductionV1)

func makeSpec(corrupt = false; origin = soCanonicalDerived): SpecificationArtifact =
  if corrupt:
    return SpecificationArtifact(
      canonicalSpecIR: @[],
      origin: origin,
      ruleId: "stage3-spec",
      ruleVersion: "v1")
  SpecificationArtifact(
    canonicalSpecIR: @["(>= result x)"],
    origin: origin,
    ruleId: "stage3-spec",
    ruleVersion: "v1")

func makeSnapshot(): DependencySnapshot =
  captureDependencySnapshot(@["dep:shared", "dep:leaf"], "src/parent.nim")

func makeBundle(
    spec: SpecificationArtifact;
    snapshot: DependencySnapshot;
    suffix: string
): EvidenceBundle =
  EvidenceBundle(
    specificationArtifact: spec,
    dependencySnapshot: snapshot,
    facts: EvidenceFact(
      solver: SolverEvidence(
        solverIdentity: "z3:" & suffix,
        smtHash: "smt:" & suffix)))

func makeContext(
    spec: SpecificationArtifact;
    snapshot: DependencySnapshot;
    signal: ClaimSignal;
    suffix: string;
    supported = true;
    depsOk = true
): ClaimContext =
  ClaimContext(
    subjectId: Subject,
    sourceIdentity: "source:" & suffix,
    specification: spec,
    semanticProfileId: spec.specIdentity,
    obligationGenerated: true,
    supported: supported,
    dependenciesSatisfied: depsOk,
    proofSignal: signal,
    evidenceBundle: makeBundle(spec, snapshot, suffix),
    policyId: Policy)

func closureFor(propositionId: string; members: seq[string]): ClosureResult =
  ClosureResult(
    propositionId: propositionId,
    artifactIdentity: "artifact:" & propositionId,
    members: members,
    closureDigest: "closure:" & propositionId & ":" & members.join(","))

func makeChild(
    subObligationId: string;
    members: seq[string];
    signal: ClaimSignal;
    spec: SpecificationArtifact;
    snapshot: DependencySnapshot;
    supported = true;
    depsOk = true;
    infeasible = false
): ChildClaim =
  result.subObligationId = subObligationId
  result.compositionRole = "role:" & subObligationId
  result.closure = closureFor("prop:" & subObligationId, members)
  result.infeasible = infeasible
  if not infeasible:
    result.policy = apV1
    result.context = makeContext(spec, snapshot, signal, subObligationId, supported, depsOk)
    result.claim = deriveClaim(result.context, result.policy)

func makeInput(
    children: seq[ChildClaim];
    spec: SpecificationArtifact;
    snapshot: DependencySnapshot;
    shared = @["ty:shared"];
    witness = true;
    discharged = true;
    refinement = "refinement:evidence";
    parentMembers = @["fn:a", "fn:b", "ty:shared"]
): CompositionInput =
  CompositionInput(
    schemaIdentity: Schema,
    schemaRecordDigest: schemaDigest(),
    propertyId: "prop:parent",
    parentClosure: closureFor("prop:parent", parentMembers),
    subjectId: Subject,
    specificationId: spec.specIdentity,
    semanticProfileId: spec.specIdentity,
    dependencySnapshotId: snapshot.snapshotHash,
    policyId: Policy,
    compositionEvidenceId: "composition:evidence",
    children: children,
    obligation: CompositionObligation(
      obligationId: "obligation:1",
      identity: "obligation:identity:1",
      discharged: discharged,
      refinementEvidenceId: refinement,
      witnessCoverage: witness,
      sharedDependencies: shared))

func validChildren(
    spec: SpecificationArtifact;
    snapshot: DependencySnapshot
): seq[ChildClaim] =
  @[
    makeChild("sub:a", @["fn:a", "ty:shared"], psUnsat, spec, snapshot),
    makeChild("sub:b", @["fn:b", "ty:shared"], psUnsat, spec, snapshot)]

suite "parent claim composition — exact coverage":
  test "two proved children compose to a modular verified result":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let input = makeInput(validChildren(spec, snapshot), spec, snapshot)
    let composed = composeParentClaim(input)
    check composed.isOk()
    check composed.get().verdict == mvComposedVerified
    check composed.get().orderedChildIdentities.len == 2
    check composed.get().orderedChildIdentities[0].startsWith("claim|")
    check composed.get().parentEvidenceId != input.children[0].claim.claimId
    check composed.get().parentEvidenceId != input.children[0].claim.evidenceId

  test "child order does not change the parent evidence identity":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    var reversed = validChildren(spec, snapshot)
    reversed.reverse()
    let forward = composeParentClaim(makeInput(validChildren(spec, snapshot), spec, snapshot))
    let backward = composeParentClaim(makeInput(reversed, spec, snapshot))
    check forward.isOk()
    check backward.isOk()
    check forward.get().parentEvidenceId == backward.get().parentEvidenceId
    check forward.get().orderedChildIdentities == backward.get().orderedChildIdentities

  test "a missing parent closure member is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let input = makeInput(
      validChildren(spec, snapshot),
      spec,
      snapshot,
      parentMembers = @["fn:a", "fn:b", "ty:shared", "fn:missing"])
    check composeParentClaim(input).error == ceClosureCoverageMismatch

  test "an extra child closure member is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    var children = validChildren(spec, snapshot)
    children[0].closure.members.add("fn:extra")
    check composeParentClaim(makeInput(children, spec, snapshot)).error ==
      ceClosureCoverageMismatch

  test "a duplicate sub-obligation id is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    var children = validChildren(spec, snapshot)
    children[1].subObligationId = "sub:a"
    check composeParentClaim(makeInput(children, spec, snapshot)).error ==
      ceDuplicateSubObligation

  test "an undeclared overlap is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let input = makeInput(validChildren(spec, snapshot), spec, snapshot, shared = @[])
    check composeParentClaim(input).error == ceUnaccountedOverlap

  test "a declared shared dependency is accepted":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let input = makeInput(validChildren(spec, snapshot), spec, snapshot)
    check composeParentClaim(input).isOk()

  test "a no-op split is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let child = makeChild(
      "sub:a", @["fn:a", "fn:b", "ty:shared"], psUnsat, spec, snapshot)
    check composeParentClaim(makeInput(@[child], spec, snapshot)).error == ceNoOpSplit

  test "an empty child set is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    check composeParentClaim(makeInput(@[], spec, snapshot)).error == ceNoChildren

  test "an incomplete parent identity is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    var input = makeInput(validChildren(spec, snapshot), spec, snapshot)
    input.schemaIdentity = ""
    check composeParentClaim(input).error == ceInvalidParentIdentity

suite "parent claim composition — child evidence":
  test "a tampered child claim id is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    var children = validChildren(spec, snapshot)
    children[0].claim.claimId = "00"
    check composeParentClaim(makeInput(children, spec, snapshot)).error ==
      ceChildEvidenceInvalid

  test "a tampered child outcome is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    var children = validChildren(spec, snapshot)
    children[0].claim.outcome = clDisproved
    check composeParentClaim(makeInput(children, spec, snapshot)).error ==
      ceChildEvidenceInvalid

  test "a child claim derived for another subject is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    var children = validChildren(spec, snapshot)
    children[0].context.subjectId = "subject:other"
    children[0].claim = deriveClaim(children[0].context, children[0].policy)
    check composeParentClaim(makeInput(children, spec, snapshot)).error ==
      ceChildIdentityMismatch

  test "a child claim derived for another specification is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let otherSpec = makeSpec(corrupt = true)
    var children = validChildren(spec, snapshot)
    children[0].context.specification = otherSpec
    children[0].claim = deriveClaim(children[0].context, children[0].policy)
    check composeParentClaim(makeInput(children, spec, snapshot)).error ==
      ceChildIdentityMismatch

  test "a child claim derived for another policy is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    var children = validChildren(spec, snapshot)
    children[0].context.policyId = "other-policy"
    children[0].claim = deriveClaim(children[0].context, children[0].policy)
    check composeParentClaim(makeInput(children, spec, snapshot)).error ==
      ceChildIdentityMismatch

  test "a child claim derived for another dependency snapshot is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let otherSnapshot = captureDependencySnapshot(@["dep:other"], "src/other.nim")
    var children = validChildren(spec, snapshot)
    children[0].context.evidenceBundle.dependencySnapshot = otherSnapshot
    children[0].claim = deriveClaim(children[0].context, children[0].policy)
    check composeParentClaim(makeInput(children, spec, snapshot)).error ==
      ceChildIdentityMismatch

suite "parent claim composition — terminal propagation":
  test "UNKNOWN child makes the parent no-verdict":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let children = @[
      makeChild("sub:a", @["fn:a", "ty:shared"], psUnsat, spec, snapshot),
      makeChild("sub:b", @["fn:b", "ty:shared"], psUnknown, spec, snapshot)]
    let composed = composeParentClaim(makeInput(children, spec, snapshot))
    check composed.isOk()
    check composed.get().verdict == mvNoVerdict

  test "INFEASIBLE child makes the parent no-verdict":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let children = @[
      makeChild("sub:a", @["fn:a", "ty:shared"], psUnsat, spec, snapshot),
      makeChild("sub:b", @["fn:b", "ty:shared"], psUnsat, spec, snapshot, infeasible = true)]
    let composed = composeParentClaim(makeInput(children, spec, snapshot))
    check composed.isOk()
    check composed.get().verdict == mvNoVerdict

  test "blocked child makes the parent no-verdict":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let children = @[
      makeChild("sub:a", @["fn:a", "ty:shared"], psUnsat, spec, snapshot),
      makeChild("sub:b", @["fn:b", "ty:shared"], psUnsat, spec, snapshot, depsOk = false)]
    let composed = composeParentClaim(makeInput(children, spec, snapshot))
    check composed.isOk()
    check composed.get().verdict == mvNoVerdict

  test "unsupported child makes the parent no-verdict":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let children = @[
      makeChild("sub:a", @["fn:a", "ty:shared"], psUnsat, spec, snapshot),
      makeChild("sub:b", @["fn:b", "ty:shared"], psNotEncodable, spec, snapshot,
        supported = false)]
    let composed = composeParentClaim(makeInput(children, spec, snapshot))
    check composed.isOk()
    check composed.get().verdict == mvNoVerdict

  test "unauthorized specification makes the parent no-verdict":
    let spec = makeSpec(origin = soMined)
    let snapshot = makeSnapshot()
    let children = @[
      makeChild("sub:a", @["fn:a", "ty:shared"], psUnsat, spec, snapshot),
      makeChild("sub:b", @["fn:b", "ty:shared"], psUnsat, spec, snapshot)]
    let composed = composeParentClaim(makeInput(children, spec, snapshot))
    check composed.isOk()
    check composed.get().verdict == mvNoVerdict

  test "invalid child evidence makes the parent invalid":
    let spec = makeSpec(corrupt = true)
    let snapshot = makeSnapshot()
    let children = @[
      makeChild("sub:a", @["fn:a", "ty:shared"], psUnsat, spec, snapshot),
      makeChild("sub:b", @["fn:b", "ty:shared"], psUnsat, spec, snapshot)]
    let composed = composeParentClaim(makeInput(children, spec, snapshot))
    check composed.isOk()
    check composed.get().verdict == mvInvalid

  test "refutation without witness coverage is no-verdict":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let children = @[
      makeChild("sub:a", @["fn:a", "ty:shared"], psUnsat, spec, snapshot),
      makeChild("sub:b", @["fn:b", "ty:shared"], psCounterexample, spec, snapshot)]
    let composed = composeParentClaim(makeInput(children, spec, snapshot, witness = false))
    check composed.isOk()
    check composed.get().verdict == mvNoVerdict

  test "refutation with witness coverage is modular refuted":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let children = @[
      makeChild("sub:a", @["fn:a", "ty:shared"], psUnsat, spec, snapshot),
      makeChild("sub:b", @["fn:b", "ty:shared"], psCounterexample, spec, snapshot)]
    let composed = composeParentClaim(makeInput(children, spec, snapshot))
    check composed.isOk()
    check composed.get().verdict == mvComposedRefuted

  test "all proved without refinement evidence is no-verdict":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let composed = composeParentClaim(
      makeInput(validChildren(spec, snapshot), spec, snapshot, refinement = ""))
    check composed.isOk()
    check composed.get().verdict == mvNoVerdict

  test "all proved without a discharged obligation is no-verdict":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let composed = composeParentClaim(
      makeInput(validChildren(spec, snapshot), spec, snapshot, discharged = false))
    check composed.isOk()
    check composed.get().verdict == mvNoVerdict

suite "parent claim composition — recorded evidence":
  test "recomputation verifies the recorded composition":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let input = makeInput(validChildren(spec, snapshot), spec, snapshot)
    let recorded = composeParentClaim(input)
    check recorded.isOk()
    check verifyComposition(input, recorded.get()).isOk()

  test "a tampered recorded verdict is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let input = makeInput(validChildren(spec, snapshot), spec, snapshot)
    var recorded = composeParentClaim(input).get()
    recorded.verdict = mvNoVerdict
    check verifyComposition(input, recorded).error == ceRecordedMismatch

  test "a tampered recorded parent evidence id is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let input = makeInput(validChildren(spec, snapshot), spec, snapshot)
    var recorded = composeParentClaim(input).get()
    recorded.parentEvidenceId = "00"
    check verifyComposition(input, recorded).error == ceRecordedMismatch

  test "a reordered recorded child identity list is rejected":
    let spec = makeSpec()
    let snapshot = makeSnapshot()
    let input = makeInput(validChildren(spec, snapshot), spec, snapshot)
    var recorded = composeParentClaim(input).get()
    recorded.orderedChildIdentities.reverse()
    check verifyComposition(input, recorded).error == ceRecordedMismatch