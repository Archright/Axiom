# Phase-4b: writeCertificateFromUapResult is projection-only when a VerifiedClaim
# is present — status comes from the CLAIM, never recomputed from Z3.

import std/json
import std/os
import std/options
import std/strutils
import std/sequtils
import core/crypto/hash_kernel
import core/trusted/layer_declaration
import core/trusted/specification_artifact
import core/trusted/evidence_calculus
import core/trusted/assurance_profile
import core/trusted/claim_authority
import core/trusted/claim_projection
import core/trusted/trust_commit
import core/utils/io_utils
import verification/cert_writer
import verification/counterexample_replay
import verification/certificate_identity
import verification/certificate_verifier
import infrastructure/certificate_attestation
import verification/canonical_json
import verification/batch_uap/stages
import verification/obligation/identity
import verification/obligation/obligation_ir

proc validNegativeWitness(): seq[string] =
  let moduleSha = sha256Hex("module-f")
  let inputSha = sha256Hex("inputs-pre")
  let footprintSha = sha256Hex("footprint-pre")
  let commandDigest = sha256Hex("nim c -r harness.nim")
  let outputDigest = sha256Hex("AXIOM_REPLAY_BEGIN\n4\nAXIOM_REPLAY_END")
  let envDigest = sha256Hex(join([
    "nimVersion", "2.2.10",
    "nimHash", "nim-hash",
    "stdlibHash", "stdlib-hash",
    "hostPlatform", "linux-x86_64",
    "commandDigest", commandDigest
  ], "\n"))
  witnessEnvelopePayload(WitnessAdapterNim, "acme/subject", "src/mod.nim",
    "f", @["x"], @["3"], "none") &
    inputLiteralsPayload(@["x"], @["3"]) &
    @[
      "propertyViolated=(>= result 4)",
      "replay.verdict=rvAgree",
      "replay.exitCode=0",
      "replay.subjectGitRef=" & repeat('a', 40),
      "replay.treeMerkle=" & repeat('b', 40),
      "replay.moduleSha256=" & moduleSha,
      "replay.moduleSha256AfterRun=" & moduleSha,
      "replay.worktreeStable=true",
      "replay.subjectInputsPre=" & inputSha,
      "replay.subjectInputsPost=" & inputSha,
      "replay.repoFootprintPre=" & footprintSha,
      "replay.repoFootprintPost=" & footprintSha,
      "replay.nimVersion=2.2.10",
      "replay.nimHash=nim-hash",
      "replay.stdlibHash=stdlib-hash",
      "replay.hostPlatform=linux-x86_64",
      "replay.commandDigest=" & commandDigest,
      "replay.outputDigest=" & outputDigest,
      "replay.envDigest=" & envDigest,
      "replay.stubStatus=none",
      "replay.assumptionStatus=none"
    ]

template withHermeticJournalRoot(dir: string; body: untyped) =
  ## DECISION-0673: `activeJournalRoot()` resolves AXIOM_STATE_DIR before the
  ## repo anchor, so the writer's batch-uap-loop mint and this test's journal
  ## reads only meet when the state dir points at the scenario's temp root.
  ## Point it at `dir` for the writer call, then restore the caller's setting.
  let prevStateDir = getEnv("AXIOM_STATE_DIR", "")
  putEnv("AXIOM_STATE_DIR", dir)
  try:
    body
  finally:
    if prevStateDir.len > 0: putEnv("AXIOM_STATE_DIR", prevStateDir)
    else: delEnv("AXIOM_STATE_DIR")

proc disprovedClaim(): VerifiedClaim =
  ## A claim whose outcome is clDisproved - legacyProjection renders "certRed".
  ## The negative certificate gate requires a replay-agreed counterExample payload.
  let s = SpecificationArtifact(canonicalSpecIR: @["(>= result x)"], origin: soExplicit,
                                ruleId: "s", ruleVersion: "v1")
  var ctx = ClaimContext(
    subjectId: "src/mod.nim::f", sourceIdentity: "h", specification: s,
    semanticProfileId: "SPV1", obligationGenerated: true, supported: true,
    dependenciesSatisfied: true, proofSignal: psCounterexample, policyId: "apV1")
  ctx.evidenceBundle.specificationArtifact = s
  ctx.evidenceBundle.facts.solver.solverIdentity = "z3"
  deriveClaim(ctx, apV1)

proc solverProvedClaim(): VerifiedClaim =
  ## Solver-only clProved: psUnsat binds solverEvidence but NOT kernelChecking.
  let s = SpecificationArtifact(canonicalSpecIR: @["(>= result x)"], origin: soExplicit,
                                ruleId: "s", ruleVersion: "v1")
  var ctx = ClaimContext(
    subjectId: "src/mod.nim::f", sourceIdentity: "h", specification: s,
    semanticProfileId: "SPV1", obligationGenerated: true, supported: true,
    dependenciesSatisfied: true, proofSignal: psUnsat, policyId: "apV1")
  ctx.evidenceBundle.specificationArtifact = s
  ctx.evidenceBundle.facts.solver.solverIdentity = "z3"
  deriveClaim(ctx, apV1)

proc invalidEvidenceClaim(): VerifiedClaim =
  ## Empty canonical spec -> validateEvidence evInvalid -> clInvalidEvidence.
  let s = SpecificationArtifact(canonicalSpecIR: @[], origin: soExplicit,
                                ruleId: "s", ruleVersion: "v1")
  var ctx = ClaimContext(
    subjectId: "src/mod.nim::f", sourceIdentity: "h", specification: s,
    semanticProfileId: "SPV1", obligationGenerated: true, supported: true,
    dependenciesSatisfied: true, proofSignal: psUnsat, policyId: "apV1")
  ctx.evidenceBundle.facts.solver.solverIdentity = "z3"
  deriveClaim(ctx, apV1)

proc noSpecClaim(): VerifiedClaim =
  ## A claim whose outcome is clNoSpecification (MINED spec => no authorized spec).
  ## legacyProjection renders it as "certNoObligation" (a legacy-write-gate-allowed status).
  let s = SpecificationArtifact(canonicalSpecIR: @["(>= result x)"], origin: soMined,
                                ruleId: "s", ruleVersion: "v1")
  var ctx = ClaimContext(
    subjectId: "src/mod.nim::f", sourceIdentity: "h", specification: s,
    semanticProfileId: "SPV1", obligationGenerated: true, supported: true,
    dependenciesSatisfied: true, proofSignal: psUnsat, policyId: "apV1")
  ctx.evidenceBundle.specificationArtifact = s
  ctx.evidenceBundle.facts.solver.solverIdentity = "z3"
  deriveClaim(ctx, apV1)

proc main() =
  echo "=== Phase-4b claim-authoritative writer ==="
  let tmp = getTempDir() / "ax_writer_claim" & $getCurrentProcessId()
  try:
    removeDir(tmp)
  except CatchableError:
    # axiom:best-effort(temp dir pre-cleanup is non-fatal; test asserts on writeCertificate output)
    discard
  discard existsOrCreateDirOpt(tmp)
  let claim = noSpecClaim()
  doAssert claim.outcome == clNoSpecification
  var logLines: seq[string] = @[]
  # solverStatus="unsat" would (without a claim) yield a verified tier — but the claim
  # (clNoSpecification) must WIN and render as certNoObligation (projection only).
  withHermeticJournalRoot(tmp):
    let ok = writeCertificateFromUapResult(
      certDir = tmp,
      modulePath = "src/mod.nim",
      functionName = "f",
      sourceCode = "func f(x:int):int = x",
      leanKernelVerified = false,
      smtlib2 = "(set-logic QF_BV)",
      solverStatus = "unsat",
      logLines = logLines,
      irHash = "irhash123",
      verifiedClaim = some(claim),
      semanticProfileId = "SPV1")
    doAssert ok, "writeCertificateFromUapResult(claim) must succeed, logs: " & logLines.join("; ")

    let certNode = parseFile(tmp / certificateVaultFileName(%*{
      "irHash": "irhash123", "modulePath": "src/mod.nim", "functionName": "f"}))
    doAssert certNode["status"].getStr == "certNoObligation"
    doAssert certNode["claim"]["status"].getStr == certNode["status"].getStr()
    doAssert certNode["verificationTier"].getStr == "z3-verified"
    doAssert certNode["claimBindingContract"].getStr == "claim-v1"
    doAssert certNode["claimId"].getStr == claim.claimId
    doAssert certNode["specificationId"].getStr == claim.specificationId
    doAssert certNode["policyId"].getStr == claim.policyId
    doAssert certNode["subjectCommit"].getStr == ""
    doAssert v3IdentityFromJson(certNode) == certNode["identityDigest"].getStr,
      "claim-bound identityDigest must recompute through the shared projection"
    doAssert certNode["attestation"]["claimDigest"].getStr ==
      "sha256:" & sha256Hex(canonical_json.canonicalJsonString(certNode["claim"]))

    let idsRes = listCommitIds(tmp)
    doAssert idsRes.ok, "journal ids available"
    var solverInvocations: seq[string] = @[]
    var foundUapCommit = false
    var foundV2Commit = false
    for id in idsRes.value:
      let c = readCommit(tmp, id)
      doAssert c.ok, "journal commit reads: " & id
      doAssert validateCommit(c.value).ok, "journal commit validates: " & id
      solverInvocations.add(c.value.solverInvocation)
      if c.value.solverInvocation == "batch-uap-loop" and c.value.claim.len > 0:
        let commitNode = parseJson(commitToJson(c.value))
        let claimNode = parseJson(c.value.claim)
        doAssert commitNode["kind"].getStr == "tcVerifiedProof"
        doAssert claimNode["status"].getStr == "certNoObligation",
          "status must come from claim projection (not Z3), got: " & claimNode["status"].getStr
        doAssert claimNode["reason"].getStr == "claim-derived"
        doAssert claimNode["claimId"].getStr == claim.claimId
        doAssert c.value.claim.len > 0
        doAssert c.value.solverInvocation == "batch-uap-loop"
        doAssert c.value.certificateDigest == hash_kernel.sha256Hex(c.value.claim)
        doAssert c.value.evidenceId == computeEvidenceId(c.value.claim, c.value.solverInvocation, c.value.certificateDigest)
        doAssert c.value.scopeDigest.len > 0
        doAssert c.value.configDigest.len > 0
        foundUapCommit = true
      elif c.value.solverInvocation == "v2-verified" and c.value.claim.len > 0:
        let v2Node = parseJson(c.value.claim)
        doAssert v2Node["schemaVersion"].getStr == "2"
        doAssert v2Node["outcome"].getStr == "clNoSpecification"
        foundV2Commit = true
    doAssert solverInvocations.len >= 3, "journal contains z3out + batch-uap-loop + v2 commits"
    doAssert "z3out" in solverInvocations, "journal includes z3out solverInvocation"
    doAssert "batch-uap-loop" in solverInvocations, "journal includes batch-uap-loop solverInvocation"
    doAssert "v2-verified" in solverInvocations, "journal includes v2-verified solverInvocation"
    doAssert not fileExists(tmp / "irhash123.z3out"), "legacy .z3out sidecar removed"
    doAssert not fileExists(tmp / "irhash123.v2.json"), "legacy .v2.json sidecar removed"
    # v3 provenance contract: the writer emits the canonical certificate projection
    # file (provenance_contract_v3.md — journal = ledger, certificate = projection);
    # the TrustCommit journal above remains the authoritative SSOT.
    doAssert fileExists(tmp / certificateVaultFileName(%*{
      "irHash": "irhash123", "modulePath": "src/mod.nim", "functionName": "f"})),
      "v3 canonical certificate projection emitted"
    doAssert foundUapCommit, "journal includes batch-uap-loop commit"
    doAssert foundV2Commit, "journal includes v2-verified commit"
  echo "  OK: claim-authoritative status + TrustCommit journal"

  # Negative certificate: clDisproved without a witness is refused fail-closed;
  # with the replay-agreed payload it is serialized inside the signed cert.
  let negTmp = getTempDir() / "ax_writer_neg" & $getCurrentProcessId()
  try:
    removeDir(negTmp)
  except CatchableError:
    # axiom:best-effort(cleanup of a temp directory from an earlier run; outcome asserted below)
    discard
  discard existsOrCreateDirOpt(negTmp)
  let dclaim = disprovedClaim()
  doAssert dclaim.outcome == clDisproved
  var negLog: seq[string] = @[]
  withHermeticJournalRoot(negTmp):
    let refusedOk = writeCertificateFromUapResult(
      certDir = negTmp, modulePath = "src/mod.nim", functionName = "f",
      sourceCode = "func f(x:int):int = x", leanKernelVerified = false,
      smtlib2 = "(set-logic QF_BV)", solverStatus = "sat", logLines = negLog,
      irHash = "neghash123", verifiedClaim = some(dclaim),
      semanticProfileId = "SPV1")
    doAssert not refusedOk,
      "clDisproved without counterExample must be refused fail-closed"
    doAssert negLog.anyIt("negative certificate gate" in it),
      "refusal must be logged: " & negLog.join("; ")
    doAssert not fileExists(negTmp / "neghash123.json"),
      "refused negative certificate must not be persisted"
    let negPayload = validNegativeWitness()
    doAssert propositionDisprovedPayloadProblem(negPayload) == "",
      "fixture witness must validate: " & propositionDisprovedPayloadProblem(negPayload)
    var badWitness = negPayload
    badWitness[0] = "witness.schema=axiom.proposition-disproved.v0"
    let badWrote = writeCertificateFromUapResult(
      certDir = negTmp, modulePath = "src/mod.nim", functionName = "f",
      sourceCode = "func f(x:int):int = x", leanKernelVerified = false,
      smtlib2 = "(set-logic QF_BV)", solverStatus = "sat", logLines = negLog,
      irHash = "negbad123", verifiedClaim = some(dclaim),
      semanticProfileId = "SPV1", counterExample = badWitness)
    doAssert not badWrote,
      "clDisproved with a malformed witness schema must be refused fail-closed"
    doAssert not fileExists(negTmp / "negbad123.json"),
      "refused malformed negative certificate must not be persisted"
    let wrote = writeCertificateFromUapResult(
      certDir = negTmp, modulePath = "src/mod.nim", functionName = "f",
      sourceCode = "func f(x:int):int = x", leanKernelVerified = false,
      smtlib2 = "(set-logic QF_BV)", solverStatus = "sat", logLines = negLog,
      irHash = "neghash123", verifiedClaim = some(dclaim),
      semanticProfileId = "SPV1", counterExample = negPayload)
    doAssert wrote, "clDisproved with counterExample must write"
    let negCertPath = negTmp / certificateVaultFileName(%*{
      "irHash": "neghash123", "modulePath": "src/mod.nim", "functionName": "f"})
    let negCert = parseFile(negCertPath)
    doAssert negCert["status"].getStr == "certRed"
    doAssert negCert["counterExample"].kind == JArray
    doAssert negCert["counterExample"].len == negPayload.len
    for i, line in negPayload:
      doAssert negCert["counterExample"][i].getStr == line
    doAssert verifyCertificateAttestation(negCert).ok,
      "negative certificate attestation must verify over the full payload"
    var tampered = negCert.copy()
    tampered["counterExample"] = %*["input.x=999", "propertyViolated=(>= result 4)", "replay.verdict=rvAgree"]
    doAssert not verifyCertificateAttestation(tampered).ok,
      "tampering the counterExample payload must break the attestation"
    # Journal-free independent verification accepts the schema-valid negative
    # certificate and refuses a re-signed malformed/mismatched witness.
    try:
      createDir(negTmp / "src")
    except CatchableError:
      # axiom:best-effort(temp dir creation; assertion below catches failure)
      discard
    writeFile(negTmp / "src" / "mod.nim", "func f(x:int):int = x")
    let negPath = negCertPath
    let validVerify = verifyCertificateClosure(negPath, negTmp, requireJournal = false)
    doAssert validVerify.status == ccsPass,
      "schema-valid certRed must pass independent verification, got " &
        $validVerify.status & " (" & validVerify.detail & ")"
    var badWitnessCert = negCert.copy()
    var changedWitness = false
    var badLines = newJArray()
    for item in badWitnessCert["counterExample"].items:
      let line = item.getStr("")
      if line.startsWith("replay.verdict="):
        badLines.add(%"replay.verdict=rvDisagree")
        changedWitness = true
      else:
        badLines.add(%line)
    doAssert changedWitness, "fixture must contain a replay.verdict line"
    badWitnessCert["counterExample"] = badLines
    let reSign = signCertificatePayload(badWitnessCert)
    doAssert reSign.ok, "re-signing tampered cert for negative control"
    badWitnessCert["attestation"]["publicKeyId"] = %reSign.value.publicKeyId
    badWitnessCert["attestation"]["signature"] = %reSign.value.signature
    let badPath = negTmp / "badwitness.json"
    writeFile(badPath, $badWitnessCert)
    let badVerify = verifyCertificateClosure(badPath, negTmp, requireJournal = false)
    doAssert badVerify.status == ccsNotDeepVerified,
      "re-signed tampered witness must fail deep verification, got " & $badVerify.status
    # A witness for another target must also be refused after re-signing.
    var wrongTargetCert = negCert.copy()
    var wrongTargetLines = newJArray()
    for item in wrongTargetCert["counterExample"].items:
      let line = item.getStr("")
      if line.startsWith("witness.target="):
        wrongTargetLines.add(%"witness.target=src/mod.nim::other")
      else:
        wrongTargetLines.add(%line)
    wrongTargetCert["counterExample"] = wrongTargetLines
    let reSignTarget = signCertificatePayload(wrongTargetCert)
    doAssert reSignTarget.ok
    wrongTargetCert["attestation"]["publicKeyId"] = %reSignTarget.value.publicKeyId
    wrongTargetCert["attestation"]["signature"] = %reSignTarget.value.signature
    let wrongTargetPath = negTmp / "wrongtarget.json"
    writeFile(wrongTargetPath, $wrongTargetCert)
    let wrongTargetVerify = verifyCertificateClosure(wrongTargetPath, negTmp, requireJournal = false)
    doAssert wrongTargetVerify.status == ccsNotDeepVerified,
      "re-signed witness for another target must fail, got " & $wrongTargetVerify.status
    # Claim-bound identity: certRed binds claim id, spec digest, policy id,
    # witness subject commit, and the witness payload digest.
    doAssert negCert["claimBindingContract"].getStr == "claim-v1"
    doAssert negCert["claimId"].getStr == dclaim.claimId
    doAssert negCert["specificationId"].getStr == dclaim.specificationId
    doAssert negCert["policyId"].getStr == dclaim.policyId
    doAssert negCert["subjectCommit"].getStr.len == 40
    var witnessCommit = ""
    for item in negCert["counterExample"].items:
      let line = item.getStr("")
      if line.startsWith("replay.subjectGitRef="):
        witnessCommit = line["replay.subjectGitRef=".len .. ^1]
    doAssert negCert["subjectCommit"].getStr == witnessCommit
    doAssert v3IdentityFromJson(negCert) == negCert["identityDigest"].getStr
    # Re-signed claim-id tamper must break identityDigest recompute specifically.
    var claimTampered = negCert.copy()
    claimTampered["claimId"] = %repeat('c', 64)
    let reSignClaim = signCertificatePayload(claimTampered)
    doAssert reSignClaim.ok
    claimTampered["attestation"]["publicKeyId"] = %reSignClaim.value.publicKeyId
    claimTampered["attestation"]["signature"] = %reSignClaim.value.signature
    let claimTamperedPath = negTmp / "claimtampered.json"
    writeFile(claimTamperedPath, $claimTampered)
    let claimTamperedVerify = verifyCertificateClosure(claimTamperedPath, negTmp, requireJournal = false)
    doAssert claimTamperedVerify.status == ccsIdentityDigestMismatch,
      "re-signed claim id tamper must fail identityDigest recompute, got " & $claimTamperedVerify.status
    # Re-signed witness-text tamper that still passes the witness schema must
    # break identityDigest recompute via the bound witness digest.
    var witnessTampered = negCert.copy()
    var witnessTamperedLines = newJArray()
    var changedProperty = false
    for item in witnessTampered["counterExample"].items:
      let line = item.getStr("")
      if line.startsWith("propertyViolated="):
        witnessTamperedLines.add(%"propertyViolated=(>= result 5)")
        changedProperty = true
      else:
        witnessTamperedLines.add(%line)
    doAssert changedProperty, "fixture witness must contain propertyViolated"
    witnessTampered["counterExample"] = witnessTamperedLines
    let reSignWitness = signCertificatePayload(witnessTampered)
    doAssert reSignWitness.ok
    witnessTampered["attestation"]["publicKeyId"] = %reSignWitness.value.publicKeyId
    witnessTampered["attestation"]["signature"] = %reSignWitness.value.signature
    let witnessTamperedPath = negTmp / "witnesstampered.json"
    writeFile(witnessTamperedPath, $witnessTampered)
    let witnessTamperedVerify = verifyCertificateClosure(witnessTamperedPath, negTmp, requireJournal = false)
    doAssert witnessTamperedVerify.status == ccsIdentityDigestMismatch,
      "re-signed witness payload tamper must fail identityDigest recompute, got " & $witnessTamperedVerify.status
    # Re-signed subject-commit tamper must fail the claim binding shape gate.
    var commitTampered = negCert.copy()
    commitTampered["subjectCommit"] = %repeat('d', 40)
    let reSignCommit = signCertificatePayload(commitTampered)
    doAssert reSignCommit.ok
    commitTampered["attestation"]["publicKeyId"] = %reSignCommit.value.publicKeyId
    commitTampered["attestation"]["signature"] = %reSignCommit.value.signature
    let commitTamperedPath = negTmp / "committampered.json"
    writeFile(commitTamperedPath, $commitTampered)
    let commitTamperedVerify = verifyCertificateClosure(commitTamperedPath, negTmp, requireJournal = false)
    doAssert commitTamperedVerify.status == ccsIdentityDigestMismatch,
      "re-signed subject commit tamper must fail claim binding gate, got " & $commitTamperedVerify.status
  echo "  OK: negative certificate gate + signed counterExample payload"

  # VS-1.3 solver-only claim projection: a solver-only clProved claim is a
  # candidate (certZ3Candidate), never certGreen / certZ3Verified, and demands
  # an actually executed unsat solver run. clInvalidEvidence is always refused.
  let solTmp = getTempDir() / "ax_writer_solver" & $getCurrentProcessId()
  try:
    removeDir(solTmp)
  except CatchableError:
    # axiom:best-effort(temp dir teardown is cleanup before fixture creation)
    discard
  discard existsOrCreateDirOpt(solTmp)
  let sclaim = solverProvedClaim()
  doAssert sclaim.outcome == clProved
  doAssert sclaim.assurance.solverEvidence
  doAssert not sclaim.assurance.kernelChecking
  doAssert sclaim.obligationId.startsWith("obl:")
  var solLog: seq[string] = @[]
  withHermeticJournalRoot(solTmp):
    let noRun = writeCertificateFromUapResult(
      certDir = solTmp, modulePath = "src/mod.nim", functionName = "f",
      sourceCode = "func f(x:int):int = x", leanKernelVerified = false,
      smtlib2 = "", solverStatus = "unsat", logLines = solLog,
      irHash = "solvornorun", verifiedClaim = some(sclaim),
      semanticProfileId = "SPV1")
    doAssert not noRun,
      "solver-only clProved without an executed solver run must be refused"
    doAssert solLog.anyIt("solver-only clProved claim without an executed unsat solver run" in it),
      "solver gate refusal must be logged: " & solLog.join("; ")
    doAssert not fileExists(solTmp / "solvornorun.json")
    let solOk = writeCertificateFromUapResult(
      certDir = solTmp, modulePath = "src/mod.nim", functionName = "f",
      sourceCode = "func f(x:int):int = x", leanKernelVerified = false,
      smtlib2 = "(set-logic QF_BV)\n(check-sat)", solverStatus = "unsat",
      logLines = solLog, irHash = "solverok", verifiedClaim = some(sclaim),
      semanticProfileId = "SPV1")
    doAssert solOk, "solver-only clProved with executed unsat must write: " & solLog.join("; ")
    let solCert = parseFile(solTmp / certificateVaultFileName(%*{
      "irHash": "solverok", "modulePath": "src/mod.nim", "functionName": "f"}))
    doAssert solCert["status"].getStr == "certZ3Candidate",
      "solver-only clProved must project to certZ3Candidate, got " & solCert["status"].getStr
    doAssert solCert["status"].getStr != "certZ3Verified"
    doAssert solCert["reason"].getStr == "claim-derived"
    doAssert solCert["kernel"].getBool == false
    doAssert solCert["solverMeta"]["z3Executed"].getBool == true
    doAssert solCert["claimBindingContract"].getStr == "claim-v1"
    doAssert solCert["claimId"].getStr == sclaim.claimId
    doAssert v3IdentityFromJson(solCert) == solCert["identityDigest"].getStr
    let invClaim = invalidEvidenceClaim()
    doAssert invClaim.outcome == clInvalidEvidence
    let invOk = writeCertificateFromUapResult(
      certDir = solTmp, modulePath = "src/mod.nim", functionName = "f",
      sourceCode = "func f(x:int):int = x", leanKernelVerified = false,
      smtlib2 = "(set-logic QF_BV)\n(check-sat)", solverStatus = "unsat",
      logLines = solLog, irHash = "invalidclaim", verifiedClaim = some(invClaim),
      semanticProfileId = "SPV1")
    doAssert not invOk, "clInvalidEvidence must never back a certificate"
    doAssert solLog.anyIt("clInvalidEvidence claim cannot back a certificate" in it),
      "clInvalidEvidence refusal must be logged: " & solLog.join("; ")
    doAssert not fileExists(solTmp / "invalidclaim.json")
  echo "  OK: solver-only claim gate + certZ3Candidate + clInvalidEvidence refusal"
  try:
    removeDir(solTmp)
  except CatchableError:
    # axiom:best-effort(temp dir teardown is cleanup; assertions already completed)
    discard

  # VS-1.3 shared negative-certificate helper: a witness target that differs
  # from the carrier request (ticket-wait carrier rename) selects the
  # certificate target so negativeCertificateProblem and claim binding agree.
  let tgtTmp = getTempDir() / "ax_writer_target" & $getCurrentProcessId()
  try:
    removeDir(tgtTmp)
  except CatchableError:
    # axiom:best-effort(temp dir teardown is cleanup before fixture creation)
    discard
  discard existsOrCreateDirOpt(tgtTmp)
  createDir(tgtTmp / "src")
  writeFile(tgtTmp / "src" / "other.nim", "func g(x:int):int = x")
  var targetWitness: seq[string] = @[]
  for line in validNegativeWitness():
    if line.startsWith("witness.target="):
      targetWitness.add("witness.target=src/other.nim::g")
    else:
      targetWitness.add(line)
  doAssert propositionDisprovedPayloadProblem(targetWitness) == ""
  withHermeticJournalRoot(tgtTmp):
    var tgtLog: seq[string] = @[]
    let written = writeDisprovedCertificate(
      certDir = tgtTmp, sourceRoot = tgtTmp,
      modulePath = "src/mod.nim", functionName = "f",
      sourceCode = "func f(x:int):int = x", smtlib2 = "(set-logic QF_BV)\n(check-sat)",
      obligationVerdict = none(ObligationGenerationResultKind),
      verifiedClaim = some(dclaim), counterExample = targetWitness,
      workUnitIdentity = none(WorkUnitIdentity), onWritten = nil, logLines = tgtLog)
    doAssert written.wroteOk, "shared negative cert helper must write: " & tgtLog.join("; ")
    doAssert written.modulePath == "src/other.nim"
    doAssert written.functionName == "g"
    let tgtPath = tgtTmp / (certificateVaultKeyForTarget(
      written.irHash, written.modulePath, written.functionName) & ".json")
    doAssert fileExists(tgtPath), "target certificate must persist: " & tgtPath
    let tgtCert = parseFile(tgtPath)
    doAssert tgtCert["modulePath"].getStr == "src/other.nim"
    doAssert tgtCert["functionName"].getStr == "g"
    doAssert tgtCert["status"].getStr == "certRed"
    doAssert tgtCert["claimId"].getStr == dclaim.claimId
    let tgtVerify = verifyCertificateClosure(tgtPath, tgtTmp, requireJournal = false)
    doAssert tgtVerify.status == ccsPass,
      "witness-target negative certificate must pass closure, got " &
        $tgtVerify.status & " (" & tgtVerify.detail & ")"
  echo "  OK: negative certificate helper binds witness target identity"
  try:
    removeDir(tgtTmp)
  except CatchableError:
    # axiom:best-effort(temp dir teardown is cleanup; assertions already completed)
    discard
  try:
    removeDir(negTmp)
  except CatchableError:
    # axiom:best-effort(temp dir teardown is cleanup; test outcome already asserted above)
    discard
  try:
    removeDir(tmp)
  except CatchableError:
    # axiom:best-effort(temp dir teardown is cleanup; test outcome already asserted above)
    discard
  echo "=== Phase-4b claim-authoritative writer OK ==="
main()
