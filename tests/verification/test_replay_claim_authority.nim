# Phase-3 replay claim authority — admission boundary.
# psReplayCounterexample is a refutation of an explicitly adopted UNIVERSAL
# specification at one exact in-domain input. It is NOT a solver proof and NOT
# a whole-module correctness claim. Labels never feed deriveClaim.

import core/trusted/specification_artifact
import core/trusted/evidence_calculus
import core/trusted/assurance_profile
import core/trusted/claim_authority

const
  SubjectCommit = "f51fa15a7015c7d02817a46d2db44c899a0016e8"
  SubjectTree = "a428bd2128316e398abdf3eec298a208833adf3c"
  ModuleSha = "5cf1e7e46001fd46860c906d9c353d950632af742cbb7c154049ca22d3925073"

proc makeSpec(): SpecificationArtifact =
  SpecificationArtifact(
    canonicalSpecIR: @[
      "(iff (is_f64 n) (and (not (is_i64 n)) (not (is_u64 n))))"
    ],
    origin: soExplicit,
    ruleId: "serde-isf64-doc-contract",
    ruleVersion: "v1")

proc replayEvidence(): ReplayEvidence =
  ReplayEvidence(
    checker: "serde-isf64-probe",
    artifactDigest: "artifact-digest",
    result: "valid",
    universalSpec: true,
    domainDeclared: true,
    featureScope: "arbitrary_precision",
    exactInput: "18446744073709551616",
    declaredPredicate: "(iff (is_f64 n) (and (not (is_i64 n)) (not (is_u64 n))))",
    observedBool: false,
    expectedBool: true,
    replayVerdict: "rvAgree",
    observedOutput: "is_f64=false; as_f64=Some(1.8446744073709552e19)",
    replayCommand: "cargo run --release --offline --features arbitrary_precision",
    toolchain: "serde_json 1.0.154; rustc pinned",
    hostPlatform: "linux-x86_64",
    source: "serde_json f51fa15 src/number.rs:106-113",
    subjectGitRef: SubjectCommit,
    subjectTreeMerkle: SubjectTree,
    moduleSha256: ModuleSha)

proc makeBundle(spec: SpecificationArtifact; replay: ReplayEvidence): EvidenceBundle =
  result.specificationArtifact = spec
  result.facts.replay = replay

proc ctx(bundle: EvidenceBundle; spec: SpecificationArtifact;
         signal: ClaimSignal; supported = true; depsOk = true;
         obligation = true): ClaimContext =
  ClaimContext(
    subjectId: "serde_json::number::Number::is_f64",
    sourceIdentity: "serde-json-f51fa15",
    specification: spec,
    semanticProfileId: spec.specIdentity,
    obligationGenerated: obligation,
    supported: supported,
    dependenciesSatisfied: depsOk,
    proofSignal: signal,
    evidenceBundle: bundle,
    policyId: "apV1")

proc main() =
  echo "=== Replay Claim Authority ==="
  let spec = makeSpec()
  let good = replayEvidence()
  doAssert replayWitnessValid(good)

  block:
    let claim = deriveClaim(ctx(makeBundle(spec, good), spec, psReplayCounterexample), apV1)
    doAssert claim.outcome == clDisproved
    doAssert not claim.assurance.solverEvidence
    doAssert claim.assurance.replayability
    doAssert not claim.assurance.kernelChecking

  block:
    # A replay observation that agrees with the declared predicate is
    # inconclusive, not a counterexample.
    var agree = good
    agree.observedBool = true
    let claim = deriveClaim(ctx(makeBundle(spec, agree), spec, psReplayCounterexample), apV1)
    doAssert claim.outcome == clUnknown

  block:
    var nonUniversal = good
    nonUniversal.universalSpec = false
    let claim = deriveClaim(ctx(makeBundle(spec, nonUniversal), spec, psReplayCounterexample), apV1)
    doAssert claim.outcome == clInvalidEvidence

  block:
    var noDomain = good
    noDomain.domainDeclared = false
    let claim = deriveClaim(ctx(makeBundle(spec, noDomain), spec, psReplayCounterexample), apV1)
    doAssert claim.outcome == clInvalidEvidence

  block:
    # The replay predicate must be the adopted canonical clause, not an
    # arbitrary string supplied by the replay producer.
    var wrongPredicate = good
    wrongPredicate.declaredPredicate = "(iff (is_f64 n) true)"
    let claim = deriveClaim(ctx(makeBundle(spec, wrongPredicate), spec, psReplayCounterexample), apV1)
    doAssert claim.outcome == clInvalidEvidence

  block:
    var disagree = good
    disagree.replayVerdict = "rvDisagree"
    let claim = deriveClaim(ctx(makeBundle(spec, disagree), spec, psReplayCounterexample), apV1)
    doAssert claim.outcome == clInvalidEvidence

  block:
    var noInput = good
    noInput.exactInput = ""
    let claim = deriveClaim(ctx(makeBundle(spec, noInput), spec, psReplayCounterexample), apV1)
    doAssert claim.outcome == clInvalidEvidence

  block:
    var badCommit = good
    badCommit.subjectGitRef = "f51fa15"
    let claim = deriveClaim(ctx(makeBundle(spec, badCommit), spec, psReplayCounterexample), apV1)
    doAssert claim.outcome == clInvalidEvidence

  block:
    # The replay signal cannot be minted from solver-only evidence.
    let bundle = makeBundle(spec, ReplayEvidence())
    let claim = deriveClaim(ctx(bundle, spec, psReplayCounterexample), apV1)
    doAssert claim.outcome == clUnknown

  block:
    # Normal solver path is unchanged.
    var bundle = makeBundle(spec, ReplayEvidence())
    bundle.facts.solver.solverIdentity = "z3"
    bundle.facts.solver.smtHash = "abc123"
    let claim = deriveClaim(ctx(bundle, spec, psCounterexample), apV1)
    doAssert claim.outcome == clDisproved
    doAssert claim.assurance.solverEvidence
    doAssert not claim.assurance.replayability

  block:
    let replayClaim = deriveClaim(ctx(makeBundle(spec, good), spec, psReplayCounterexample), apV1)
    var bundle = makeBundle(spec, ReplayEvidence())
    bundle.facts.solver.solverIdentity = "z3"
    bundle.facts.solver.smtHash = "abc123"
    let solverClaim = deriveClaim(ctx(bundle, spec, psCounterexample), apV1)
    doAssert replayClaim.claimId != solverClaim.claimId
    doAssert replayClaim.evidenceId != solverClaim.evidenceId

  echo "=== Replay Claim Authority OK (9 conditions) ==="

main()
