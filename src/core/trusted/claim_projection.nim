import core/trusted/layer_declaration
axiomLayer "trusted"
{.push raises: [].}

import std/algorithm
import std/json
import std/strutils
import core/crypto/hash_kernel
import core/trusted/axiom_pragmas_lite
import core/trusted/assurance_profile
import core/trusted/claim_authority
import core/trusted/cert_v2

func legacyStatus(outcome: VerificationOutcomeRef; kernelChecking: bool): string {.raises: [].} =
  # case-converted: outcome
  if outcome == clProved:
    if kernelChecking: result = "certGreen"
    else: result = "certZ3Verified"
  elif outcome == clDisproved: result = "certRed"
  elif outcome == clNoSpecification: result = "certNoObligation"
  elif outcome in {clUnsupported, clUnknown, clDependencyBlocked}: result = "certPending"
  elif outcome == clInvalidEvidence: result = "certRed"

func legacyProjection*(claim: VerifiedClaim): JsonNode {.raises: [].} =
  let parts = claim.subjectId.split("::")
  let modulePath = if parts.len > 0: parts[0] else: ""
  let functionName = if parts.len > 1: parts[1] else: ""
  let status = legacyStatus(claim.outcome, claim.assurance.kernelChecking)
  %*{
    "modulePath": modulePath,
    "functionName": functionName,
    "status": status,
    "schemaVersion": "1",
    "sourceHash": "",
    "specificationId": claim.specificationId,
    "semanticProfileId": claim.semanticProfileId,
    "policyId": claim.policyId,
    "claimId": claim.claimId
  }

func v2Projection*(claim: VerifiedClaim; semanticProfileId: string): JsonNode {.raises: [].} =
  cert_v2.serialize(cert_v2.persist(claim, semanticProfileId))

func projectionInvariant*(claim: VerifiedClaim; semanticProfileId: string): bool {.raises: [].} =
  let legacy = legacyProjection(claim)
  let v2 = v2Projection(claim, semanticProfileId)
  let expectedStatus = legacyStatus(claim.outcome, claim.assurance.kernelChecking)
  if legacy.getOrDefault("status").getStr() != expectedStatus:
    return false
  if v2.getOrDefault("outcome").getStr() != $claim.outcome:
    return false
  if legacy.getOrDefault("specificationId").getStr() != v2.getOrDefault("specificationId").getStr():
    return false
  if legacy.getOrDefault("policyId").getStr() != v2.getOrDefault("policyId").getStr():
    return false
  if legacy.getOrDefault("claimId").getStr() != claim.claimId:
    return false
  true

const
  claimOutputSchemaVersion* = "claim-output-v1"
  claimLogicV2* = "axiom-claim-ir-v2"
  claimV2RuleId* = "axiom-claim-ir-v2"
  claimUnitIdPrefix* = "claim:"
  claimReplayWitnessSchemaVersion* = "axiom.claim-replay-witness.v1"
  claimV2SmtLogicLine* = "(set-logic QF_BV)"
  claimV2RlimitLine* = "(set-option :rlimit 30000000)"

type
  ClaimOutputAssessment* = object
    unitId*: string                ## deterministic accounting unit id
    commonValid*: bool             ## internal identity/digest consistency
    outcome*: string               ## claimOutcome spelling when commonValid
    disproofEstablished*: bool    ## complete solver model + solver-only witness
    proofEstablished*: bool        ## unsat + digest-verified spec identity
    reason*: string                ## "" when commonValid, else fail-closed token

func field(node: JsonNode; key: string): JsonNode {.raises: [].} =
  if node.isNil or node.kind != JObject: return nil
  let v = node{key}
  if v.isNil: return nil
  v

func strField(node: JsonNode; key: string): string {.raises: [].} =
  let v = field(node, key)
  if v.isNil or v.kind != JString: return ""
  v.getStr()

func isStringField(node: JsonNode; key: string): bool {.raises: [].} =
  let v = field(node, key)
  not v.isNil and v.kind == JString

func boolField(node: JsonNode; key: string; value: var bool): bool {.raises: [].} =
  let v = field(node, key)
  if v.isNil or v.kind != JBool: return false
  value = v.getBool()
  true

func isHexLower(s: string; n: int): bool {.raises: [].} =
  if s.len != n: return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f'}: return false
  true

func isDigest64(s: string): bool {.raises: [].} =
  isHexLower(s, 64)

func claimSmtSortFor(sortName: string): string {.raises: [].} =
  if sortName == "BV64": "(_ BitVec 64)"
  elif sortName == "BOOL": "Bool"
  else: ""

func claimOutputUnitId*(claimOutput: JsonNode; index: int): string {.raises: [].} =
  ## Deterministic accounting unit id for one claim output: `claim:<id>` when
  ## the output carries a non-empty string `id`, else a deterministic
  ## index-based fallback (`claim:index-<i>`) so a malformed persisted record
  ## still maps to one fail-closed unit and never vanishes from accounting.
  let id = if not claimOutput.isNil and claimOutput.kind == JObject:
    let v = claimOutput{"id"}
    if not v.isNil and v.kind == JString: v.getStr() else: ""
  else: ""
  if id.len > 0:
    claimUnitIdPrefix & id
  else:
    claimUnitIdPrefix & "index-" & $index

func claimOutputForUnit*(claimOutputs: JsonNode; unitId: string): JsonNode {.raises: [].} =
  ## Unique claim output owning `unitId`; nil when absent or when more than
  ## one output maps to the same unit (ambiguous → fail-closed).
  if claimOutputs.isNil or claimOutputs.kind != JArray: return nil
  var matches = 0
  var found: JsonNode = nil
  for i, co in claimOutputs.elems:
    if claimOutputUnitId(co, i) == unitId:
      inc matches
      found = co
  if matches == 1: found else: nil

func claimOutcomeSpellingKnown(outcome: string): bool {.raises: [].} =
  outcome in ["clProved", "clDisproved", "clUnknown", "clUnsupported",
    "clNoSpecification", "clDependencyBlocked", "clInvalidEvidence"]

func claimSolverStatusKnown(status: string): bool {.raises: [].} =
  status in ["sat", "unsat", "unknown", "timeout", "resourceLimit",
    "processError", "parseError"]

func claimLegacyStatusExpected(outcome: string): string {.raises: [].} =
  ## claim_projection.legacyStatus with the solver-only assurance profile
  ## (kernelChecking=false).
  if outcome == "clProved": "certZ3Verified"
  elif outcome in ["clDisproved", "clInvalidEvidence"]: "certRed"
  elif outcome == "clNoSpecification": "certNoObligation"
  elif outcome in ["clUnsupported", "clUnknown", "clDependencyBlocked"]:
    "certPending"
  else: ""

type ClaimFreeVar = object
  name: string
  sort: string

func parseFreeVariables(co: JsonNode): tuple[ok: bool; vars: seq[ClaimFreeVar]]
    {.raises: [].} =
  let fvNode = field(co, "freeVariables")
  if fvNode.isNil or fvNode.kind != JArray:
    return (false, @[])
  var vars: seq[ClaimFreeVar] = @[]
  var prevName = ""
  for entry in fvNode.elems:
    if entry.isNil or entry.kind != JObject:
      return (false, @[])
    if entry.len != 2 or not entry.hasKey("name") or not entry.hasKey("sort"):
      return (false, @[])
    let name = strField(entry, "name")
    let sort = strField(entry, "sort")
    if name.len == 0 or claimSmtSortFor(sort).len == 0:
      return (false, @[])
    if vars.len > 0 and not (name > prevName):
      return (false, @[])
    prevName = name
    vars.add(ClaimFreeVar(name: name, sort: sort))
  (true, vars)

func validateModelShallow(co: JsonNode; freeVars: seq[ClaimFreeVar]):
    tuple[ok: bool; complete: bool; modelNode: JsonNode] {.raises: [].} =
  ## Validate the persisted `model` array shape and binding sorts; report
  ## whether it is an exact complete binding for every free variable.
  let modelNode = field(co, "model")
  if modelNode.isNil or modelNode.kind != JArray:
    return (false, false, modelNode)
  var modelVars: seq[ClaimFreeVar] = @[]
  var prevName = ""
  for entry in modelNode.elems:
    if entry.isNil or entry.kind != JObject:
      return (false, false, modelNode)
    if entry.len != 3 or not entry.hasKey("name") or
        not entry.hasKey("sort") or not entry.hasKey("value"):
      return (false, false, modelNode)
    let name = strField(entry, "name")
    let sort = strField(entry, "sort")
    let value = strField(entry, "value")
    if name.len == 0 or sort.len == 0 or value.len == 0:
      return (false, false, modelNode)
    if modelVars.len > 0 and not (name > prevName):
      return (false, false, modelNode)
    prevName = name
    var matched = false
    for fv in freeVars:
      if fv.name == name:
        if sort != claimSmtSortFor(fv.sort):
          return (false, false, modelNode)
        matched = true
        break
    if not matched:
      return (false, false, modelNode)
    modelVars.add(ClaimFreeVar(name: name, sort: sort))
  var complete = modelVars.len == freeVars.len
  if complete:
    for i in 0 ..< freeVars.len:
      if modelVars[i].name != freeVars[i].name or
          modelVars[i].sort != claimSmtSortFor(freeVars[i].sort):
        complete = false
        break
  (true, complete, modelNode)

func validateClaimScript(co: JsonNode; freeVars: seq[ClaimFreeVar]):
    tuple[ok: bool; scriptDigest: string] {.raises: [].} =
  let script = field(co, "smtScript")
  if script.isNil or script.kind != JString:
    return (false, "")
  let text = script.getStr()
  if text.len == 0:
    return (false, "")
  let digest = strField(co, "smtScriptDigest")
  if not isDigest64(digest) or digest != sha256Hex(text):
    return (false, "")
  var lines = text.splitLines()
  if lines.len < 2 + freeVars.len + 2:
    return (false, "")
  if lines[0] != claimV2SmtLogicLine or lines[1] != claimV2RlimitLine:
    return (false, "")
  if lines[^1] != "(check-sat)":
    return (false, "")
  # The lowering emits exactly one declare-fun per free variable, in sorted
  # free-variable order, immediately after the logic/rlimit preamble.
  for i, fv in freeVars:
    let expected = "(declare-fun " & fv.name & " () " & claimSmtSortFor(fv.sort) & ")"
    if lines[2 + i] != expected:
      return (false, "")
  var sawAssert = false
  for i in (2 + freeVars.len) ..< (lines.len - 1):
    let line = lines[i]
    if line.startsWith("(declare-fun "):
      return (false, "")
    if line.startsWith("(assert "):
      sawAssert = true
  if not sawAssert:
    return (false, "")
  (true, digest)

func claimCertificateProblem(co: JsonNode; id, subjectRepository,
    subjectCommit, outcome, specId, semanticProfileId, policyId, obligationId,
    evidenceId, dependencySnapshotId, claimId: string): string {.raises: [].} =
  ## Certificate half of the claim-output-v1 consistency check: v2 projection
  ## identity, assurance profile and claimId recomputation.
  # certificate: v2 projection + claimId recomputation
  let cert = field(co, "claimCertificate")
  if cert.isNil or cert.kind != JObject:
    return "claimCertificate"
  if strField(cert, "schemaVersion") != "2":
    return "claimCertificate.schemaVersion"
  let subjectId = subjectRepository & "@" & subjectCommit & "#" & id
  if strField(cert, "subjectId") != subjectId:
    return "claimCertificate.subjectId"
  if strField(cert, "outcome") != outcome:
    return "claimCertificate.outcome"
  if strField(cert, "specificationId") != specId:
    return "claimCertificate.specificationId"
  if strField(cert, "semanticProfileId") != semanticProfileId:
    return "claimCertificate.semanticProfileId"
  if strField(cert, "obligationId") != obligationId:
    return "claimCertificate.obligationId"
  if strField(cert, "evidenceId") != evidenceId:
    return "claimCertificate.evidenceId"
  if strField(cert, "dependencySnapshotId") != dependencySnapshotId:
    return "claimCertificate.dependencySnapshotId"
  if strField(cert, "policyId") != policyId:
    return "claimCertificate.policyId"
  if not isStringField(cert, "smtHash") or strField(cert, "smtHash").len > 0:
    return "claimCertificate.smtHash"
  if not isStringField(cert, "proofArtifactDigest") or
      strField(cert, "proofArtifactDigest").len > 0:
    return "claimCertificate.proofArtifactDigest"
  let identityDigest = strField(cert, "identityDigest")
  let expectedIdentity = sha256Hex(specId & "|" & semanticProfileId & "|" & policyId)
  if identityDigest != expectedIdentity:
    return "claimCertificate.identityDigest"
  let assurance = field(cert, "assurance")
  if assurance.isNil or assurance.kind != JObject:
    return "claimCertificate.assurance"
  if assurance.len != 5 or not assurance.hasKey("specificationAuthority") or
      not assurance.hasKey("translationTrust") or
      not assurance.hasKey("solverEvidence") or
      not assurance.hasKey("replayability") or
      not assurance.hasKey("kernelChecking"):
    return "claimCertificate.assurance"
  var specAuth, translationTrust, solverEvidence, replayability, kernelChecking: bool
  if not boolField(assurance, "specificationAuthority", specAuth) or
      not boolField(assurance, "translationTrust", translationTrust) or
      not boolField(assurance, "solverEvidence", solverEvidence) or
      not boolField(assurance, "replayability", replayability) or
      not boolField(assurance, "kernelChecking", kernelChecking):
    return "claimCertificate.assurance"
  if not specAuth or not translationTrust or not solverEvidence or
      replayability or kernelChecking:
    return "claimCertificate.assurance"
  if strField(cert, "claimId") != claimId:
    return "claimCertificate.claimId"
  if strField(cert, "legacyStatus") != claimLegacyStatusExpected(outcome):
    return "claimCertificate.legacyStatus"
  let bits = "truetruetruefalsefalse"
  let expectedClaimId = sha256Hex(
    subjectId & "|" & outcome & "|" & bits & "|" & specId & "|" &
    semanticProfileId & "|" & obligationId & "|" & evidenceId & "|" &
    dependencySnapshotId & "|" & policyId)
  if claimId != expectedClaimId:
    return "claimId"
  ""

func claimCommonProblem(co: JsonNode): string {.raises: [].} =
  ## Internal consistency/digest binding check for one claim-output-v1 record.
  ## Returns "" when consistent, else a short fail-closed reason token.
  if co.isNil or co.kind != JObject:
    return "not-an-object"
  if strField(co, "schemaVersion") != claimOutputSchemaVersion:
    return "schemaVersion"
  let id = strField(co, "id")
  if id.len == 0:
    return "id"
  if strField(co, "logic") != claimLogicV2:
    return "logic"
  # targets: unique non-empty strings
  let targetsNode = field(co, "targets")
  if targetsNode.isNil or targetsNode.kind != JArray or targetsNode.len == 0:
    return "targets"
  var targets: seq[string] = @[]
  for t in targetsNode.elems:
    if t.isNil or t.kind != JString:
      return "targets"
    let s = t.getStr()
    if s.len == 0 or s in targets:
      return "targets"
    targets.add(s)
  let freeParsed = parseFreeVariables(co)
  if not freeParsed.ok:
    return "freeVariables"
  let modelShallow = validateModelShallow(co, freeParsed.vars)
  if not modelShallow.ok:
    return "model"
  let claimId = strField(co, "claimId")
  let specDigest = strField(co, "specDigest")
  let specId = strField(co, "specificationId")
  let semanticProfileId = strField(co, "semanticProfileId")
  let policyId = strField(co, "policyId")
  let obligationId = strField(co, "obligationId")
  let evidenceId = strField(co, "evidenceId")
  let dependencySnapshotId = strField(co, "dependencySnapshotId")
  if not isDigest64(claimId): return "claimId"
  if not isDigest64(specDigest): return "specDigest"
  if not isDigest64(specId): return "specificationId"
  if specDigest != specId: return "specDigest!=specificationId"
  if semanticProfileId.len == 0: return "semanticProfileId"
  if policyId.len == 0: return "policyId"
  if obligationId.len == 0: return "obligationId"
  if not isDigest64(evidenceId): return "evidenceId"
  if not isDigest64(dependencySnapshotId): return "dependencySnapshotId"
  let subjectRepository = strField(co, "subjectRepository")
  let subjectCommit = strField(co, "subjectCommit")
  if subjectRepository.len == 0: return "subjectRepository"
  if subjectCommit.len == 0: return "subjectCommit"
  # adoptionProvenance: claim-form is never an adoption
  let prov = field(co, "adoptionProvenance")
  if prov.isNil or prov.kind != JObject:
    return "adoptionProvenance"
  if strField(prov, "kind") != "claim-form-agent-proposition":
    return "adoptionProvenance.kind"
  var adopted = true
  if not boolField(prov, "adopted", adopted) or adopted:
    return "adoptionProvenance.adopted"
  if strField(prov, "propositionId") != id:
    return "adoptionProvenance.propositionId"
  # outcome / solverStatus vocabulary + consistency
  let outcome = strField(co, "claimOutcome")
  let solverStatus = strField(co, "solverStatus")
  if not claimOutcomeSpellingKnown(outcome):
    return "claimOutcome"
  if not claimSolverStatusKnown(solverStatus):
    return "solverStatus"
  if outcome == "clProved" and solverStatus != "unsat":
    return "claimOutcome/solverStatus"
  if outcome == "clDisproved" and solverStatus != "sat":
    return "claimOutcome/solverStatus"
  if solverStatus == "sat" and outcome != "clDisproved":
    return "claimOutcome/solverStatus"
  if solverStatus == "unsat" and outcome != "clProved":
    return "claimOutcome/solverStatus"
  if not isStringField(co, "claimReason"):
    return "claimReason"
  let claimReason = strField(co, "claimReason")
  if solverStatus in ["sat", "unsat"]:
    if claimReason.len > 0: return "claimReason"
  else:
    if claimReason.len == 0: return "claimReason"
  var modelComplete = false
  if not boolField(co, "modelComplete", modelComplete):
    return "modelComplete"
  # script digest + deterministic lowering shape bound to declared free vars
  let scriptCheck = validateClaimScript(co, freeParsed.vars)
  if not scriptCheck.ok:
    return "smtScript"
  let scriptDigest = scriptCheck.scriptDigest
  # dependencySnapshotId = H(sorted targets | ruleId)
  var sortedTargets = targets
  sortedTargets.sort()
  let expectedDep = sha256Hex(sortedTargets.join("|") & "|" & claimV2RuleId)
  if dependencySnapshotId != expectedDep:
    return "dependencySnapshotId"
  # evidenceId: solver identity is "z3" except on processError (empty).
  let solverIdentity = if solverStatus == "processError": "" else: "z3"
  let expectedEvidence = sha256Hex(solverIdentity & "|" & scriptDigest)
  if evidenceId != expectedEvidence:
    return "evidenceId"
  claimCertificateProblem(co, id, subjectRepository, subjectCommit, outcome,
    specId, semanticProfileId, policyId, obligationId, evidenceId,
    dependencySnapshotId, claimId)

func claimCommonValid*(co: JsonNode): bool {.raises: [].} =
  claimCommonProblem(co).len == 0

func claimProofEstablished*(co: JsonNode): bool {.raises: [], axiomDecision.} =
  ## Claim-path proof predicate: common digest/identity validity + clProved
  ## with solverStatus=unsat, modelComplete=false, empty model, and no
  ## replayWitness (the claim authority derived a solver proof, not a replay
  ## observation). The digest-verified spec identity is enforced by the common
  ## check (specDigest == specificationId == certificate.specificationId,
  ## identityDigest/claimId recomputation, smtScriptDigest, evidenceId).
  if claimCommonProblem(co).len > 0:
    return false
  if strField(co, "claimOutcome") != "clProved": return false
  if strField(co, "solverStatus") != "unsat": return false
  var modelComplete = true
  if not boolField(co, "modelComplete", modelComplete) or modelComplete:
    return false
  let modelNode = field(co, "model")
  if modelNode.isNil or modelNode.kind != JArray or modelNode.len != 0:
    return false
  if co.hasKey("replayWitness") and not co{"replayWitness"}.isNil:
    return false
  true

func claimDisproofEstablished*(co: JsonNode): bool {.raises: [], axiomDecision.} =
  ## Claim-path disproof predicate: common digest/identity validity + a
  ## clDisproved result with solverStatus=sat, modelComplete=true, an exact
  ## complete binding for every free variable (matching sort), and the exact
  ## solver-only replayWitness shape bound to the model digest. No subject
  ## replay observation is pretended (observed=false, unavailable/no-adapter).
  if claimCommonProblem(co).len > 0:
    return false
  if strField(co, "claimOutcome") != "clDisproved": return false
  if strField(co, "solverStatus") != "sat": return false
  var modelComplete = false
  if not boolField(co, "modelComplete", modelComplete) or not modelComplete:
    return false
  let freeParsed = parseFreeVariables(co)
  if not freeParsed.ok: return false
  let modelShallow = validateModelShallow(co, freeParsed.vars)
  if not modelShallow.ok or not modelShallow.complete:
    return false
  let rw = field(co, "replayWitness")
  if rw.isNil or rw.kind != JObject:
    return false
  if strField(rw, "schemaVersion") != claimReplayWitnessSchemaVersion:
    return false
  if strField(rw, "claimId") != strField(co, "claimId"):
    return false
  if strField(rw, "specDigest") != strField(co, "specDigest"):
    return false
  if strField(rw, "subjectRepository") != strField(co, "subjectRepository"):
    return false
  if strField(rw, "subjectCommit") != strField(co, "subjectCommit"):
    return false
  if strField(rw, "claimOutcome") != "clDisproved":
    return false
  if strField(rw, "solverStatus") != "sat":
    return false
  var rwComplete = false
  if not boolField(rw, "modelComplete", rwComplete) or not rwComplete:
    return false
  let expectedModelDigest = "sha256:" & sha256Hex($modelShallow.modelNode)
  if strField(rw, "modelDigest") != expectedModelDigest:
    return false
  var observed = true
  if not boolField(rw, "observed", observed) or observed:
    return false
  if strField(rw, "replayResult") != "unavailable":
    return false
  if strField(rw, "unsupportedReason") != "no-adapter":
    return false
  if not isStringField(rw, "witnessDigest") or strField(rw, "witnessDigest").len > 0:
    return false
  let payload = field(rw, "witnessPayload")
  if payload.isNil or payload.kind != JArray or payload.len != 0:
    return false
  true

func assessClaimOutput*(co: JsonNode; index: int): ClaimOutputAssessment {.raises: [].} =
  ## One pure pass over a persisted claim output for accounting/VDA: identifies
  ## its accounting unit and whether the claim-path evidence predicate holds.
  result.unitId = claimOutputUnitId(co, index)
  let problem = claimCommonProblem(co)
  result.commonValid = problem.len == 0
  result.reason = problem
  if not result.commonValid:
    return
  result.outcome = strField(co, "claimOutcome")
  result.disproofEstablished = claimDisproofEstablished(co)
  result.proofEstablished = claimProofEstablished(co)

{.pop.}
