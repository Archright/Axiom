# Phase-3 replay claim authority — admission boundary.
# psReplayCounterexample is a refutation of an explicitly adopted UNIVERSAL
# specification at one exact in-domain input. It is NOT a solver proof and NOT
# a whole-module correctness claim. Labels never feed deriveClaim.

import std/json
import core/results
import core/trusted/specification_artifact
import core/trusted/evidence_calculus
import core/trusted/assurance_profile
import core/trusted/claim_authority

const
  SubjectCommit = "f51fa15a7015c7d02817a46d2db44c899a0016e8"
  SubjectTree = "a428bd2128316e398abdf3eec298a208833adf3c"
  ModuleSha = "5cf1e7e46001fd46860c906d9c353d950632af742cbb7c154049ca22d3925073"

proc typedOverlay(ir: string; role = "post"): JsonNode =
  %*{"specOrigin": "soExplicit", "ruleId": "typed-ir-bad",
     "ruleVersion": "v1",
     "typedClaims": [{"role": role, "ir": ir}]}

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
    # Typed claim overlay: canonical Bool IRExpr clauses populate raw pre/post
    # and contribute a role-aware digest to specIdentity.
    let typed = %*{
      "specOrigin": "soExplicit", "ruleId": "typed-ir-test", "ruleVersion": "v1",
      "typedClaims": [
        {"role": "pre", "ir": "BIN(boLe,L(0),V(n:BV64))"},
        {"role": "post", "ir": "BIN(boEq,V(n:BV64),L(5))"}
      ]}
    let tsRes = explicitSpecFromOverlay(typed)
    doAssert tsRes.isOk
    let ts = tsRes.get()
    doAssert ts.canonicalSpecIR == @[
      "BIN(boLe,L(0),V(n:BV64))", "BIN(boEq,V(n:BV64),L(5))"]
    doAssert ts.rawPreConditions.len == 1 and ts.rawPostConditions.len == 1
    doAssert ts.typedClaimRoleDigest.len == 64
    let swapped = %*{
      "specOrigin": "soExplicit", "ruleId": "typed-ir-test", "ruleVersion": "v1",
      "typedClaims": [
        {"role": "post", "ir": "BIN(boLe,L(0),V(n:BV64))"},
        {"role": "pre", "ir": "BIN(boEq,V(n:BV64),L(5))"}
      ]}
    let ss = explicitSpecFromOverlay(swapped).get()
    doAssert ss.canonicalSpecIR == ts.canonicalSpecIR
    doAssert ss.typedClaimRoleDigest != ts.typedClaimRoleDigest
    doAssert ss.specIdentity != ts.specIdentity
    # Typed canonical clause is the replay predicate binding.
    var typedReplay = good
    typedReplay.declaredPredicate = "BIN(boEq,V(n:BV64),L(5))"
    let typedClaim = deriveClaim(ctx(makeBundle(ts, typedReplay), ts, psReplayCounterexample), apV1)
    doAssert typedClaim.outcome == clDisproved

  block:
    # Typed claims fail closed: malformed, trailing, non-Bool, non-canonical,
    # quantifier syntax, and unsupported IR operator are rejected.
    for bad in [
      "BIN(boEq,V(n:BV64),L(5)) trailing",
      "(forall ((n BV64)) true)",
      "L(5)",
      "BIN(boEq, V(n:BV64), L(5))",
      "UN(uoNot,BIN(boUnsupported,L(0),L(1)))"]:
      doAssert explicitSpecFromOverlay(typedOverlay(bad)).isErr(), bad
    var mismatch = %*{
      "specOrigin": "soExplicit", "ruleId": "typed-ir-mismatch", "ruleVersion": "v1",
      "canonicalSpecIR": ["BIN(boEq,V(n:BV64),L(5))"],
      "typedClaims": [{"role": "post", "ir": "BIN(boEq,V(n:BV64),L(6))"}]}
    doAssert explicitSpecFromOverlay(mismatch).isErr()
    # Legacy untyped overlay path remains accepted with no typed digest.
    var legacy = %*{
      "specOrigin": "soExplicit", "ruleId": "legacy-ir", "ruleVersion": "v1",
      "canonicalSpecIR": ["0 <= n", "n <= 7"]}
    let ls = explicitSpecFromOverlay(legacy).get()
    doAssert ls.rawPreConditions.len == 0 and ls.rawPostConditions.len == 0
    doAssert ls.typedClaimRoleDigest.len == 0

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
