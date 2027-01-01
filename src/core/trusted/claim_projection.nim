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

  PropositionDisprovedSchema* = "axiom.proposition-disproved.v1"
  WitnessAdapterNim* = "nim-replay-v1"
  WitnessAdapterRust* = "rust-replay-v1"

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

func replayEnvDigestNim*(nimVersion, nimHash, stdlibHash, hostPlatform,
    commandDigest: string): string {.raises: [].} =
  sha256Hex(join([
    "nimVersion", nimVersion,
    "nimHash", nimHash,
    "stdlibHash", stdlibHash,
    "hostPlatform", hostPlatform,
    "commandDigest", commandDigest
  ], "\n"))

type WitnessValue = object
  found, duplicate: bool
  value: string

func witnessPayloadValue(payload: seq[string]; key: string): WitnessValue {.raises: [].} =
  ## Exact-key extraction from `key=value` witness lines; duplicates are
  ## reported instead of silently taking one.
  for line in payload:
    let eq = line.find('=')
    if eq <= 0: continue
    if line[0 ..< eq] == key:
      if result.found: result.duplicate = true
      else:
        result.found = true
        result.value = line[eq + 1 .. ^1]

func isWitnessHex(value: string; n: int): bool {.raises: [].} =
  value.len == n and value.allCharsInSet({'0'..'9', 'a'..'f'})

func witnessHexValue(payload: seq[string]; key: string; n: int;
    problem: var string): string {.raises: [].} =
  let v = witnessPayloadValue(payload, key)
  if not v.found: problem = key & " is missing"
  elif v.duplicate: problem = key & " is duplicated"
  elif not isWitnessHex(v.value, n):
    problem = key & " must be " & $n & " lowercase hex"
  else: return v.value
  ""

func witnessTextValue(payload: seq[string]; key: string;
    problem: var string; allowEmpty = false): string {.raises: [].} =
  let v = witnessPayloadValue(payload, key)
  if not v.found: problem = key & " is missing"
  elif v.duplicate: problem = key & " is duplicated"
  elif not allowEmpty and v.value.len == 0: problem = key & " is empty"
  else: return v.value
  ""

func isWitnessIdentifier*(s: string): bool {.raises: [], axiomDecision(
  id = "DECISION-1783-05",
  reason = "issue #1783: shared witness payload identifier grammar validated in the pure core projection module (moved from the replay adapter so claim disproof predicates can validate the witness payload without importing the verification layer)",
  adr = "docs/spec/observation_envelope_contract.md",
  introduced = "v112").} =
  ## Witness call-sequence identifiers: ASCII letter/underscore start, then
  ## ASCII alnum/underscore; the boolean keywords are literals, never names.
  if s.len == 0 or s in ["true", "false", "nil"]:
    return false
  if s[0] notin {'A'..'Z', 'a'..'z', '_'}:
    return false
  for c in s:
    if c notin {'A'..'Z', 'a'..'z', '0'..'9', '_'}:
      return false
  true

func isWitnessLiteral*(s: string): bool {.raises: [], axiomDecision(
  id = "DECISION-1783-05",
  reason = "issue #1783: shared witness payload literal grammar validated in the pure core projection module (moved from the replay adapter)",
  adr = "docs/spec/observation_envelope_contract.md",
  introduced = "v112").} =
  ## Call-sequence argument literals: true/false or an optionally negative
  ## decimal integer (the same decimal literal form the adapters emit).
  if s == "true" or s == "false":
    return true
  var start = 0
  if s.len > 0 and s[0] == '-':
    start = 1
  if start >= s.len:
    return false
  for i in start ..< s.len:
    if s[i] notin {'0'..'9'}:
      return false
  true

func parseWitnessCallText(text: string; resultVar, symbol: var string;
    params, args: var seq[string]): string {.raises: [].} =
  ## Parse one call-sequence step `<var> = <symbol>(<param>=<value>, ...)`.
  ## Returns "" only for the canonical shaping; the caller checks literal or
  ## earlier-variable argument binding.
  resultVar = ""
  symbol = ""
  params = @[]
  args = @[]
  let sep = text.find(" = ")
  if sep <= 0:
    return "call sequence step must be <var> = <symbol>(<args>)"
  let v = text[0 ..< sep]
  if not isWitnessIdentifier(v):
    return "call sequence step variable is not an identifier"
  let rest = text[sep + 3 .. ^1]
  if rest.len < 3 or not rest.endsWith(")"):
    return "call sequence step call is malformed"
  let paren = rest.find('(')
  if paren <= 0:
    return "call sequence step call is malformed"
  let sym = rest[0 ..< paren]
  if not isWitnessIdentifier(sym):
    return "call sequence step symbol is not an identifier"
  let argText = rest[paren + 1 .. ^2]
  var ps: seq[string] = @[]
  var avals: seq[string] = @[]
  if argText.len > 0:
    for part in argText.split(", "):
      let eq = part.find('=')
      if eq <= 0 or eq == part.len - 1:
        return "call sequence argument must be <param>=<value>"
      let pn = part[0 ..< eq]
      let vv = part[eq + 1 .. ^1]
      if not isWitnessIdentifier(pn):
        return "call sequence parameter name is not an identifier"
      if pn in ps:
        return "call sequence parameter is duplicated in a step"
      if '=' in vv or vv.len == 0:
        return "call sequence argument value is malformed"
      ps.add(pn)
      avals.add(vv)
  resultVar = v
  symbol = sym
  params = ps
  args = avals
  ""

func witnessTargetParts(text: string; modulePath, symbol: var string): bool {.
    raises: [].} =
  ## Parse one <module>::<symbol> witness target without conflating modules.
  modulePath = ""
  symbol = ""
  let sep = text.find("::")
  if sep <= 0 or sep + 2 >= text.len:
    return false
  let modPart = text[0 ..< sep]
  let symPart = text[sep + 2 .. ^1]
  if modPart.len == 0 or modPart.startsWith("/") or modPart.startsWith("\\") or
      modPart.find(':') >= 0 or modPart.find(',') >= 0 or
      not isWitnessIdentifier(symPart):
    return false
  for c in modPart:
    if c in {' ', '\t', '\n', '\r'}:
      return false
  for seg in modPart.replace('\\', '/').split('/'):
    if seg.len == 0 or seg == "." or seg == "..":
      return false
  modulePath = modPart
  symbol = symPart
  true

func callSequenceTargetsProblem(payload: seq[string]; symbols: seq[string];
    lastSymbol: string; stepTargets: seq[string] = @[]): string {.raises: [].} =
  ## Bind witness.targets and witness.target to the distinct step targets
  ## (first-use order) and the final observed root target. Relational payloads
  ## carry one explicit target per step; legacy payloads retain the same-module
  ## rule and byte-for-byte validation behavior.
  let targetsLine = witnessPayloadValue(payload, "witness.targets")
  if not targetsLine.found or targetsLine.duplicate:
    return "call sequence witness witness.targets is missing or duplicated"
  if targetsLine.value.len == 0 or ' ' in targetsLine.value:
    return "call sequence witness witness.targets is malformed"
  let targetParts = targetsLine.value.split(',')
  if targetParts.len != symbols.len:
    return "call sequence witness witness.targets must list the distinct step targets in first-use order"
  if stepTargets.len > 0:
    var expectedTargets: seq[string] = @[]
    for target in stepTargets:
      var modulePath, symbol: string
      if not witnessTargetParts(target, modulePath, symbol):
        return "call sequence witness step target is malformed"
      let canonical = modulePath & "::" & symbol
      if canonical notin expectedTargets:
        expectedTargets.add(canonical)
    if targetParts != expectedTargets:
      return "call sequence witness witness.targets must list the distinct step targets in first-use order"
    let targetLine = witnessPayloadValue(payload, "witness.target")
    if targetLine.value != stepTargets[^1]:
      return "call sequence witness witness.target must equal the final observed target"
    return ""
  var modulePath = ""
  for i, t in targetParts:
    let sep = t.find("::")
    if sep <= 0 or sep + 2 >= t.len:
      return "call sequence witness witness.targets entry must be <module>::<symbol>"
    let modPart = t[0 ..< sep]
    let symPart = t[sep + 2 .. ^1]
    if modPart.len == 0 or not isWitnessIdentifier(symPart):
      return "call sequence witness witness.targets entry is malformed"
    if modulePath.len == 0:
      modulePath = modPart
    elif modPart != modulePath:
      return "call sequence witness witness.targets entries must share one module"
    if symPart != symbols[i]:
      return "call sequence witness witness.targets must list the distinct step targets in first-use order"
  let expectedTarget = modulePath & "::" & lastSymbol
  let targetLine = witnessPayloadValue(payload, "witness.target")
  if targetLine.value != expectedTarget:
    return "call sequence witness witness.target must equal the final observed target"
  ""

func callSequenceInputsProblem(payload: seq[string]; stepVars: seq[string];
    stepParams, stepArgs: seq[seq[string]]): string {.raises: [].} =
  ## Require the exact set of input.<step>.<param>=<literal> lines for the
  ## literal arguments; variable-referencing arguments take no input line.
  var expected: seq[string] = @[]
  for i in 0 ..< stepVars.len:
    for j, pn in stepParams[i]:
      let a = stepArgs[i][j]
      if isWitnessLiteral(a):
        expected.add("input." & stepVars[i] & "." & pn & "=" & a)
  var actual: seq[string] = @[]
  for line in payload:
    if not line.startsWith("input."):
      continue
    let eq = line.find('=')
    if eq <= "input.".len:
      return "call sequence witness input line is malformed"
    let name = line["input.".len ..< eq]
    let dot = name.find('.')
    if dot <= 0 or dot == name.len - 1:
      return "call sequence witness input lines must be input.<step>.<param>=<literal>"
    actual.add(line)
  if actual.len != expected.len:
    return "call sequence witness input lines must match the literal arguments exactly"
  for a in actual:
    if a notin expected:
      return "call sequence witness input line does not match a literal argument"
  for e in expected:
    if e notin actual:
      return "call sequence witness literal argument lacks its input line"
  ""

func witnessCallSequenceProblem(payload: seq[string]): string {.raises: [].} =
  ## Validate the optional cross-function call-sequence witness extension.
  ## Relational payloads additionally carry one explicit target per step;
  ## legacy payloads retain their original same-module validation.
  var stepTexts: seq[string] = @[]
  var stepTargetTexts: seq[string] = @[]
  var sawSeqPrefix = false
  var sawTargetPrefix = false
  for line in payload:
    if line.startsWith("witness.callSequenceTarget"):
      sawTargetPrefix = true
      let eq = line.find('=')
      if eq <= 0:
        return "call sequence witness callSequenceTarget line is malformed"
      let key = line[0 ..< eq]
      if not key.startsWith("witness.callSequenceTarget."):
        return "call sequence witness callSequenceTarget lines must be indexed from 0"
      let idxText = key["witness.callSequenceTarget.".len .. ^1]
      if idxText.len == 0 or idxText.len > 6:
        return "call sequence witness callSequenceTarget index is malformed"
      var idx = 0
      for c in idxText:
        if c notin {'0'..'9'}:
          return "call sequence witness callSequenceTarget index is malformed"
        idx = idx * 10 + (ord(c) - ord('0'))
      if idx != stepTargetTexts.len:
        return "call sequence witness callSequenceTarget indices must be contiguous from 0"
      stepTargetTexts.add(line[eq + 1 .. ^1])
    elif line.startsWith("witness.callSequence."):
      sawSeqPrefix = true
      let eq = line.find('=')
      if eq <= 0:
        return "call sequence witness callSequence line is malformed"
      let key = line[0 ..< eq]
      let idxText = key["witness.callSequence.".len .. ^1]
      if idxText.len == 0 or idxText.len > 6:
        return "call sequence witness callSequence index is malformed"
      var idx = 0
      for c in idxText:
        if c notin {'0'..'9'}:
          return "call sequence witness callSequence index is malformed"
        idx = idx * 10 + (ord(c) - ord('0'))
      if idx != stepTexts.len:
        return "call sequence witness callSequence indices must be contiguous from 0"
      stepTexts.add(line[eq + 1 .. ^1])
  let observedLine = witnessPayloadValue(payload, "witness.observedVar")
  let targetsLine = witnessPayloadValue(payload, "witness.targets")
  if not sawSeqPrefix and not sawTargetPrefix and not observedLine.found and
      not targetsLine.found:
    return ""
  if stepTexts.len < 2:
    return "call sequence witness requires at least two steps"
  if not observedLine.found or observedLine.duplicate:
    return "call sequence witness witness.observedVar is missing or duplicated"
  var vars: seq[string] = @[]
  var symbols: seq[string] = @[]
  var stepSymbols: seq[string] = @[]
  var stepVars: seq[string] = @[]
  var stepParams: seq[seq[string]] = @[]
  var stepArgs: seq[seq[string]] = @[]
  var lastSymbol = ""
  for text in stepTexts:
    var v = ""
    var sym = ""
    var ps: seq[string] = @[]
    var avals: seq[string] = @[]
    let problem = parseWitnessCallText(text, v, sym, ps, avals)
    if problem.len > 0:
      return "call sequence witness: " & problem
    if v in vars:
      return "call sequence witness step variable is duplicated"
    for a in avals:
      if not isWitnessLiteral(a) and a notin vars:
        return "call sequence witness argument references an unknown or forward variable"
    vars.add(v)
    if sym notin symbols:
      symbols.add(sym)
    stepSymbols.add(sym)
    lastSymbol = sym
    stepVars.add(v)
    stepParams.add(ps)
    stepArgs.add(avals)
  if observedLine.value != stepVars[^1]:
    return "call sequence witness witness.observedVar must equal the final step variable"
  var targetsProblem = ""
  if sawTargetPrefix:
    if stepTargetTexts.len != stepTexts.len:
      return "call sequence witness must carry one target per step"
    var distinctTargets: seq[string] = @[]
    for i, target in stepTargetTexts:
      var modulePath, symbol: string
      if not witnessTargetParts(target, modulePath, symbol):
        return "call sequence witness step target is malformed"
      if symbol != stepSymbols[i]:
        return "call sequence witness step target does not match its call"
      let canonical = modulePath & "::" & symbol
      if canonical notin distinctTargets:
        distinctTargets.add(canonical)
    if distinctTargets.len < 2:
      return "call sequence witness requires at least two distinct targets"
    targetsProblem = callSequenceTargetsProblem(payload, distinctTargets,
      lastSymbol, stepTargetTexts)
  else:
    if symbols.len < 2:
      return "call sequence witness requires at least two distinct target symbols"
    targetsProblem = callSequenceTargetsProblem(payload, symbols, lastSymbol)
  if targetsProblem.len > 0:
    return targetsProblem
  var lastParts: seq[string] = @[]
  for j, pn in stepParams[^1]:
    lastParts.add(pn & "=" & stepArgs[^1][j])
  let expectedCall = lastSymbol & "(" & lastParts.join(", ") & ")"
  let callLine = witnessPayloadValue(payload, "witness.call")
  if callLine.value != expectedCall:
    return "call sequence witness witness.call must equal the final step call"
  callSequenceInputsProblem(payload, stepVars, stepParams, stepArgs)

func witnessEnvelopeProblem(payload: seq[string]): string {.raises: [].} =
  let schema = witnessPayloadValue(payload, "witness.schema")
  if not schema.found: return "witness.schema is missing (strict witness schema required)"
  if schema.duplicate: return "witness.schema is duplicated"
  if schema.value != PropositionDisprovedSchema:
    return "witness.schema must be '" & PropositionDisprovedSchema & "'"
  let adapter = witnessPayloadValue(payload, "witness.adapter")
  if adapter.duplicate: return "witness.adapter is duplicated"
  if not adapter.found or adapter.value notin [WitnessAdapterNim, WitnessAdapterRust]:
    return "witness.adapter must be '" & WitnessAdapterNim & "' or '" & WitnessAdapterRust & "'"
  let target = witnessPayloadValue(payload, "witness.target")
  if not target.found or target.duplicate:
    return "witness.target is missing or duplicated"
  let sep = target.value.find("::")
  if sep <= 0 or sep + 2 >= target.value.len:
    return "witness.target must be <module>::<symbol>"
  let targetSymbol = target.value[sep + 2 .. ^1]
  let call = witnessPayloadValue(payload, "witness.call")
  if not call.found or call.duplicate or call.value.len == 0 or
      not call.value.endsWith(")"):
    return "witness.call is missing or malformed"
  let fixture = witnessPayloadValue(payload, "witness.fixture")
  if not fixture.found or fixture.duplicate or fixture.value.len == 0:
    return "witness.fixture is missing or empty"
  var inputCount = 0
  var seenInputs: seq[string] = @[]
  for line in payload:
    if line.startsWith("input."):
      let eq = line.find('=')
      if eq <= "input.".len: return "input.<param>=<value> line is malformed"
      let name = line["input.".len ..< eq]
      if name.len == 0 or name in seenInputs:
        return "input.<param>=<value> has an empty or duplicate parameter"
      seenInputs.add(name)
      inputCount.inc
  if inputCount == 0 and call.value != targetSymbol & "()":
    return "witness has no input.<param>=<value> valuation"
  let property = witnessPayloadValue(payload, "propertyViolated")
  if not property.found or property.duplicate or property.value.strip().len == 0:
    return "propertyViolated is missing or empty"
  ""

func witnessReplayCoreProblem(payload: seq[string]): string {.raises: [].} =
  let verdict = witnessPayloadValue(payload, "replay.verdict")
  if not verdict.found or verdict.duplicate or verdict.value != "rvAgree":
    return "replay.verdict must be rvAgree for a replay-agreed witness"
  var problem = ""
  discard witnessHexValue(payload, "replay.subjectGitRef", 40, problem)
  if problem.len > 0: return problem
  discard witnessHexValue(payload, "replay.treeMerkle", 40, problem)
  if problem.len > 0: return problem
  let moduleSha = witnessHexValue(payload, "replay.moduleSha256", 64, problem)
  if problem.len > 0: return problem
  let moduleAfter = witnessHexValue(payload, "replay.moduleSha256AfterRun", 64, problem)
  if problem.len > 0: return problem
  if moduleSha != moduleAfter:
    return "replay.moduleSha256AfterRun differs from replay.moduleSha256"
  let stable = witnessPayloadValue(payload, "replay.worktreeStable")
  if not stable.found or stable.duplicate or stable.value != "true":
    return "replay.worktreeStable must be true"
  let inputsPre = witnessHexValue(payload, "replay.subjectInputsPre", 64, problem)
  if problem.len > 0: return problem
  let inputsPost = witnessHexValue(payload, "replay.subjectInputsPost", 64, problem)
  if problem.len > 0: return problem
  if inputsPre != inputsPost: return "replay.subjectInputsPre/Post differ (worktree drift)"
  let footPre = witnessHexValue(payload, "replay.repoFootprintPre", 64, problem)
  if problem.len > 0: return problem
  let footPost = witnessHexValue(payload, "replay.repoFootprintPost", 64, problem)
  if problem.len > 0: return problem
  if footPre != footPost: return "replay.repoFootprintPre/Post differ (worktree drift)"
  discard witnessHexValue(payload, "replay.commandDigest", 64, problem)
  if problem.len > 0: return problem
  discard witnessHexValue(payload, "replay.outputDigest", 64, problem)
  if problem.len > 0: return problem
  discard witnessTextValue(payload, "replay.hostPlatform", problem)
  if problem.len > 0: return problem
  discard witnessTextValue(payload, "replay.stubStatus", problem)
  if problem.len > 0: return problem
  discard witnessTextValue(payload, "replay.assumptionStatus", problem)
  if problem.len > 0: return problem
  ""

func witnessNimEnvProblem(payload: seq[string]): string {.raises: [].} =
  var problem = ""
  let nimVersion = witnessTextValue(payload, "replay.nimVersion", problem)
  if problem.len > 0: return problem
  let nimHash = witnessTextValue(payload, "replay.nimHash", problem)
  if problem.len > 0: return problem
  let stdlibHash = witnessTextValue(payload, "replay.stdlibHash", problem)
  if problem.len > 0: return problem
  let host = witnessTextValue(payload, "replay.hostPlatform", problem)
  if problem.len > 0: return problem
  let commandDigest = witnessHexValue(payload, "replay.commandDigest", 64, problem)
  if problem.len > 0: return problem
  let envDigest = witnessHexValue(payload, "replay.envDigest", 64, problem)
  if problem.len > 0: return problem
  if envDigest != replayEnvDigestNim(nimVersion, nimHash, stdlibHash, host, commandDigest):
    return "replay.envDigest does not recompute from the recorded Nim environment"
  ""

func witnessRustEnvProblem(payload: seq[string]): string {.raises: [].} =
  var problem = ""
  let rustVersion = witnessTextValue(payload, "replay.rustVersion", problem)
  if problem.len > 0: return problem
  let rustcHash = witnessTextValue(payload, "replay.rustcHash", problem)
  if problem.len > 0: return problem
  let componentsHash = witnessTextValue(payload, "replay.componentsHash", problem)
  if problem.len > 0: return problem
  let channel = witnessTextValue(payload, "replay.rustChannel", problem)
  if problem.len > 0: return problem
  let profile = witnessTextValue(payload, "replay.rustProfile", problem)
  if problem.len > 0: return problem
  let components = witnessTextValue(payload, "replay.rustComponents", problem, allowEmpty = true)
  if problem.len > 0: return problem
  let declaredPin = witnessTextValue(payload, "replay.rustDeclaredPin", problem, allowEmpty = true)
  if problem.len > 0: return problem
  let compileProfile = witnessTextValue(payload, "replay.compileProfile", problem)
  if problem.len > 0: return problem
  let host = witnessTextValue(payload, "replay.hostPlatform", problem)
  if problem.len > 0: return problem
  let commandDigest = witnessHexValue(payload, "replay.commandDigest", 64, problem)
  if problem.len > 0: return problem
  let envDigest = witnessHexValue(payload, "replay.envDigest", 64, problem)
  if problem.len > 0: return problem
  let expected = sha256Hex(join([
    "rustVersion", rustVersion,
    "rustcHash", rustcHash,
    "componentsHash", componentsHash,
    "rustChannel", channel,
    "rustProfile", profile,
    "rustComponents", components,
    "rustDeclaredPin", declaredPin,
    "compileProfile", compileProfile,
    "hostPlatform", host,
    "commandDigest", commandDigest
  ], "\n"))
  if envDigest != expected:
    return "replay.envDigest does not recompute from the recorded Rust environment"
  ""

func propositionDisprovedPayloadProblem*(payload: seq[string]): string {.raises: [].} =
  ## Strict, language-neutral validator for a schema-marked PROPOSITION_DISPROVED
  ## witness payload. Returns "" only when the shared envelope, exact input
  ## valuation(s), violated property, replay agreement, subject/worktree
  ## binding, toolchain digests and adapter-specific measured environment all
  ## agree. Legacy payloads without witness.schema are rejected: new negative
  ## certificates must carry the replayable witness schema.
  if payload.len == 0: return "witness payload is empty"
  let envProblem = witnessEnvelopeProblem(payload)
  if envProblem.len > 0: return envProblem
  let seqProblem = witnessCallSequenceProblem(payload)
  if seqProblem.len > 0: return seqProblem
  let coreProblem = witnessReplayCoreProblem(payload)
  if coreProblem.len > 0: return coreProblem
  let adapter = witnessPayloadValue(payload, "witness.adapter").value
  if adapter == WitnessAdapterNim:
    return witnessNimEnvProblem(payload)
  witnessRustEnvProblem(payload)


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
  var observed = false
  if not boolField(rw, "observed", observed):
    return false
  if observed:
    # Replay-agreed observed witness (issue #1783): the solver-only refusal
    # does not apply when the record binds an observed replay agreement. The
    # shared schema-marked payload must pass the strict witness validator and
    # witnessDigest must bind its exact line bytes; empty payloads and any
    # tampered binding stay fail-closed.
    if strField(rw, "replayResult") != "agreed":
      return false
    if not isStringField(rw, "unsupportedReason") or
        strField(rw, "unsupportedReason").len > 0:
      return false
    let payload = field(rw, "witnessPayload")
    if payload.isNil or payload.kind != JArray or payload.len == 0:
      return false
    var lines: seq[string] = @[]
    for item in payload.elems:
      if item.isNil or item.kind != JString:
        return false
      lines.add(item.getStr())
    if propositionDisprovedPayloadProblem(lines).len > 0:
      return false
    let digest = strField(rw, "witnessDigest")
    if not isStringField(rw, "witnessDigest") or
        digest != "sha256:" & sha256Hex(lines.join("\n")):
      return false
    return true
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
