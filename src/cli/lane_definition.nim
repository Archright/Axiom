import core/trusted/layer_declaration
axiomLayer "presentation"
{.push raises: [].}

## Lane definition and subject binding instantiation (#1175).
##
## A reusable, language-neutral lane definition (`axiom.lane-definition.v1`)
## is separated from the subject-bound record (`axiom.lane-binding.v1`),
## which carries a declared `axiom.subject-binding.v1` and an explicit
## `axiom.adoption-record.v1`. Instantiating one lane definition with one
## binding yields a deterministic `axiom.lane-instance.v1` identity bound to
## the subject commit and module blob pins; changing a binding without a
## matching re-adoption record fails closed with a specific reason. A lane
## definition with two or more obligations is a composed lane: every claim
## keeps its own claimId while sharing the definition targets and assumptions.
##
## Pure JSON-in/JSON-out: no I/O, no state, no authority, no fallback.

import std/[json, strutils]
import core/crypto/hash_kernel
import core/trusted/specification_artifact
import core/utils/canonical_projection
from infrastructure/external_ir_materializer import declaredSubjectBindingDigest

const
  LaneDefinitionSchemaVersion = "axiom.lane-definition.v1"
  LaneBindingSchemaVersion = "axiom.lane-binding.v1"
  LaneInstanceSchemaVersion = "axiom.lane-instance.v1"
  SubjectBindingSchemaVersion = "axiom.subject-binding.v1"
  AdoptionRecordSchemaVersion = "axiom.adoption-record.v1"
  LaneClaimDomain = "axiom.lane-claim.v1"
  nimLaneAdapterId = "nim-pnode-canon-v1"
  rustLaneAdapterId = "rust-charon-llbc-v1"
  laneFamilies = ["constructed-gate", "arithmetic-law", "body-carry",
    "term-splice", "beta-composition", "jrpc-errclass", "ticket-wait"]
  laneSolverStrategies = ["smt-qf-bv", "smt-qf-lia"]
  laneCarrierKinds = ["constructed", "extracted"]
  laneObservationKinds = ["single-call-int", "single-call-bool", "raise-bool"]
  laneDefinitionKeys = ["schemaVersion", "laneId", "laneFamily", "ruleId",
    "ruleVersion", "specOrigin", "canonicalSpecIR", "targets", "assumptions",
    "obligations", "solverStrategy", "replayContract", "semanticCaveats",
    "nonClaims"]
  laneObligationKeys = ["obligationId", "kind", "pre", "post"]
  laneReplayContractKeys = ["carrierKind", "templateId", "observationKind"]
  laneBindingKeys = ["schemaVersion", "laneId", "laneDefinitionDigest",
    "adapter", "subjectBinding", "adoptionRecord"]
  laneAdapterKeys = ["language", "adapterId"]
  laneAdoptionRecordKeys = ["schemaVersion", "adoptedSpecHash",
    "subjectBindingDigest", "adopter", "adoptedAt", "basis", "grammarVersion",
    "provenance"]

func laneIsNonEmptyStr(node: JsonNode): bool {.raises: [].} =
  not node.isNil and node.kind == JString and node.getStr().len > 0

func laneStr(node: JsonNode; key: string): string {.raises: [].} =
  result = ""
  if not node.isNil and node.kind == JObject:
    let value = node{key}
    if not value.isNil and value.kind == JString:
      result = value.getStr()

func laneHasString(node: JsonNode; key: string): bool {.raises: [].} =
  result = false
  if not node.isNil and node.kind == JObject:
    let value = node{key}
    result = not value.isNil and value.kind == JString

func laneExactKeys(node: JsonNode; keys: openArray[string]): bool {.raises: [].} =
  result = not node.isNil and node.kind == JObject and node.len == keys.len
  if result:
    for key in keys:
      if not node.hasKey(key):
        result = false

func laneKeysAllowed(node: JsonNode; required, optional: openArray[string]): bool {.
    raises: [].} =
  result = not node.isNil and node.kind == JObject
  if result:
    for key in required:
      if not node.hasKey(key):
        result = false
    if result:
      for key in node.keys():
        if key notin required and key notin optional:
          result = false

func laneStringArray(node: JsonNode; requireItems: bool): bool {.raises: [].} =
  result = not node.isNil and node.kind == JArray
  if result and requireItems and node.len == 0:
    result = false
  if result:
    for item in node:
      if not laneIsNonEmptyStr(item):
        result = false

func laneUniqueSortedStrings(node: JsonNode; requireItems: bool): bool {.
    raises: [].} =
  result = not node.isNil and node.kind == JArray
  if result and requireItems and node.len == 0:
    result = false
  if result:
    var previous = ""
    var first = true
    for item in node:
      if not laneIsNonEmptyStr(item):
        result = false
      elif not first and not (previous < item.getStr()):
        result = false
      else:
        previous = item.getStr()
        first = false

func laneHexDigest(value: string; length: int): bool {.raises: [].} =
  result = value.len == length
  if result:
    for ch in value:
      if ch notin {'0'..'9', 'a'..'f'}:
        result = false

func laneRelativeModulePath(path: string): bool {.raises: [].} =
  result = path.len > 0 and path[0] != '/' and '\\' notin path
  if result:
    for segment in path.split('/'):
      if segment.len == 0 or segment == "." or segment == "..":
        result = false

func laneDefinitionDigest*(definition: JsonNode): string {.raises: [].} =
  ## Canonical digest of a lane definition (domain
  ## `axiom.lane-definition.v1`). Empty for a non-object document.
  result = if definition.isNil or definition.kind != JObject: ""
           else: sha256Hex(LaneDefinitionSchemaVersion & "|" &
             sortedCanonicalJson(definition))

func laneSymbolsProblem(symbolsNode: JsonNode): string {.raises: [].} =
  if symbolsNode.isNil or symbolsNode.kind != JArray or symbolsNode.len == 0:
    return "lane-binding-subject-malformed"
  var previous = ""
  var first = true
  for symbolNode in symbolsNode:
    if not laneExactKeys(symbolNode, ["name", "sourceLines"]):
      return "lane-binding-subject-malformed"
    if not laneIsNonEmptyStr(symbolNode{"name"}):
      return "lane-binding-subject-malformed"
    if not laneHasString(symbolNode, "sourceLines"):
      return "lane-binding-subject-malformed"
    let name = laneStr(symbolNode, "name")
    if not first and not (previous < name):
      return "lane-binding-subject-malformed"
    previous = name
    first = false
  ""

func laneModulesProblem(modulesNode: JsonNode): string {.raises: [].} =
  if modulesNode.isNil or modulesNode.kind != JArray or modulesNode.len == 0:
    return "lane-binding-subject-malformed"
  var previous = ""
  var first = true
  for moduleNode in modulesNode:
    if not laneExactKeys(moduleNode, ["module", "symbols", "blobSha256"]):
      return "lane-binding-subject-malformed"
    let modulePath = laneStr(moduleNode, "module")
    if not laneRelativeModulePath(modulePath):
      return "lane-binding-subject-malformed"
    if not first and not (previous < modulePath):
      return "lane-binding-subject-malformed"
    previous = modulePath
    first = false
    if not laneHexDigest(laneStr(moduleNode, "blobSha256"), 64):
      return "lane-binding-subject-malformed"
    let symbolsProblem = laneSymbolsProblem(moduleNode{"symbols"})
    if symbolsProblem.len > 0:
      return symbolsProblem
  ""

func laneSubjectBindingProblem(node: JsonNode): string {.raises: [].} =
  if not laneKeysAllowed(node,
      ["schemaVersion", "repository", "commit", "language", "version",
       "target", "features", "modules"], ["tree"]):
    return "lane-binding-subject-malformed"
  if laneStr(node, "schemaVersion") != SubjectBindingSchemaVersion:
    return "lane-binding-subject-malformed"
  if not laneIsNonEmptyStr(node{"repository"}):
    return "lane-binding-subject-malformed"
  let commit = laneStr(node, "commit")
  if not (laneHexDigest(commit, 40) or laneHexDigest(commit, 64)):
    return "lane-binding-subject-malformed"
  if node.hasKey("tree"):
    let tree = laneStr(node, "tree")
    if not laneHasString(node, "tree") or
       not (laneHexDigest(tree, 40) or laneHexDigest(tree, 64)):
      return "lane-binding-subject-malformed"
  if not laneHasString(node, "language"):
    return "lane-binding-subject-malformed"
  let language = laneStr(node, "language")
  if language != "nim" and language != "rust":
    return "lane-binding-subject-language-unsupported"
  if not laneIsNonEmptyStr(node{"version"}):
    return "lane-binding-subject-malformed"
  if not laneHasString(node, "target"):
    return "lane-binding-subject-malformed"
  if not laneUniqueSortedStrings(node{"features"}, false):
    return "lane-binding-subject-malformed"
  let modulesProblem = laneModulesProblem(node{"modules"})
  if modulesProblem.len > 0:
    return modulesProblem
  ""

func laneObligationsProblem(obligationsNode: JsonNode): string {.raises: [].} =
  if obligationsNode.isNil or obligationsNode.kind != JArray or
     obligationsNode.len == 0:
    return "lane-definition-malformed"
  var seen: seq[string] = @[]
  for obligation in obligationsNode:
    if not laneExactKeys(obligation, laneObligationKeys):
      return "lane-definition-malformed"
    let obligationId = laneStr(obligation, "obligationId")
    if obligationId.len == 0 or obligationId in seen:
      return "lane-definition-malformed"
    if not laneIsNonEmptyStr(obligation{"pre"}) or
       not laneIsNonEmptyStr(obligation{"post"}):
      return "lane-definition-malformed"
    let kind = laneStr(obligation, "kind")
    if kind != "defect" and kind != "control":
      return "lane-obligation-kind-unsupported"
    seen.add(obligationId)
  ""

func laneReplayContractProblem(node: JsonNode): string {.raises: [].} =
  if not laneExactKeys(node, laneReplayContractKeys):
    return "lane-replay-contract-unsupported"
  if laneStr(node, "carrierKind") notin laneCarrierKinds:
    return "lane-replay-contract-unsupported"
  if not laneIsNonEmptyStr(node{"templateId"}):
    return "lane-replay-contract-unsupported"
  if laneStr(node, "observationKind") notin laneObservationKinds:
    return "lane-replay-contract-unsupported"
  ""

func laneDefinitionProblemImpl(definition: JsonNode): string {.raises: [].} =
  if not laneExactKeys(definition, laneDefinitionKeys):
    return "lane-definition-malformed"
  if laneStr(definition, "schemaVersion") != LaneDefinitionSchemaVersion:
    return "lane-definition-malformed"
  if not laneIsNonEmptyStr(definition{"laneId"}) or
     not laneIsNonEmptyStr(definition{"ruleId"}) or
     not laneIsNonEmptyStr(definition{"ruleVersion"}):
    return "lane-definition-malformed"
  if not laneHasString(definition, "laneFamily"):
    return "lane-definition-malformed"
  if laneStr(definition, "laneFamily") notin laneFamilies:
    return "lane-family-unsupported"
  if not laneHasString(definition, "specOrigin"):
    return "lane-definition-malformed"
  if laneStr(definition, "specOrigin") != "soExplicit":
    return "lane-origin-unsupported"
  if not laneStringArray(definition{"canonicalSpecIR"}, true):
    return "lane-definition-malformed"
  if not laneUniqueSortedStrings(definition{"targets"}, true):
    return "lane-definition-malformed"
  if not laneStringArray(definition{"assumptions"}, true):
    return "lane-definition-malformed"
  let obligationsProblem = laneObligationsProblem(definition{"obligations"})
  if obligationsProblem.len > 0:
    return obligationsProblem
  if not laneHasString(definition, "solverStrategy"):
    return "lane-definition-malformed"
  if laneStr(definition, "solverStrategy") notin laneSolverStrategies:
    return "lane-solver-strategy-unsupported"
  let replayProblem = laneReplayContractProblem(definition{"replayContract"})
  if replayProblem.len > 0:
    return replayProblem
  if not laneStringArray(definition{"semanticCaveats"}, true) or
     not laneStringArray(definition{"nonClaims"}, true):
    return "lane-definition-malformed"
  ""

func laneDefinitionSpecIdentityImpl(definition: JsonNode): string {.raises: [].} =
  if definition.isNil or definition.kind != JObject:
    return ""
  let clausesNode = definition{"canonicalSpecIR"}
  if not laneStringArray(clausesNode, true):
    return ""
  if not laneHasString(definition, "ruleId") or
     not laneHasString(definition, "ruleVersion"):
    return ""
  if laneStr(definition, "specOrigin") != "soExplicit":
    return ""
  var clauses: seq[string] = @[]
  for item in clausesNode:
    clauses.add(item.getStr())
  let spec = SpecificationArtifact(
    canonicalSpecIR: clauses,
    origin: soExplicit,
    ruleId: laneStr(definition, "ruleId"),
    ruleVersion: laneStr(definition, "ruleVersion"))
  specIdentity(spec)

func laneAdoptionProblem(record: JsonNode; definition: JsonNode;
    subjectBinding: JsonNode): string {.raises: [].} =
  if record.isNil:
    return "lane-binding-adoption-missing"
  if not laneExactKeys(record, laneAdoptionRecordKeys):
    return "lane-binding-adoption-malformed"
  if laneStr(record, "schemaVersion") != AdoptionRecordSchemaVersion:
    return "lane-binding-adoption-malformed"
  for key in ["adoptedSpecHash", "subjectBindingDigest", "adopter", "adoptedAt",
              "basis", "grammarVersion", "provenance"]:
    if not laneIsNonEmptyStr(record{key}):
      return "lane-binding-adoption-malformed"
  if laneStr(record, "adoptedSpecHash") != laneDefinitionSpecIdentityImpl(definition):
    return "lane-binding-adoption-spec-mismatch"
  if laneStr(record, "subjectBindingDigest") !=
     declaredSubjectBindingDigest(subjectBinding):
    return "lane-binding-adoption-subject-mismatch"
  ""

func laneBindingProblemImpl(definition, binding: JsonNode): string {.
    raises: [].} =
  let definitionProblem = laneDefinitionProblemImpl(definition)
  if definitionProblem.len > 0:
    return definitionProblem
  if binding.isNil or binding.kind != JObject:
    return "lane-binding-malformed"
  if not binding.hasKey("adoptionRecord"):
    return "lane-binding-adoption-missing"
  if not laneExactKeys(binding, laneBindingKeys):
    return "lane-binding-malformed"
  if laneStr(binding, "schemaVersion") != LaneBindingSchemaVersion:
    return "lane-binding-malformed"
  if not laneIsNonEmptyStr(binding{"laneId"}):
    return "lane-binding-malformed"
  if laneStr(binding, "laneId") != laneStr(definition, "laneId"):
    return "lane-binding-lane-mismatch"
  if not laneIsNonEmptyStr(binding{"laneDefinitionDigest"}):
    return "lane-binding-malformed"
  if laneStr(binding, "laneDefinitionDigest") != laneDefinitionDigest(definition):
    return "lane-binding-definition-mismatch"
  let adapter = binding{"adapter"}
  if not laneExactKeys(adapter, laneAdapterKeys):
    return "lane-binding-malformed"
  if not laneHasString(adapter, "language") or
     not laneHasString(adapter, "adapterId"):
    return "lane-binding-malformed"
  let adapterLanguage = laneStr(adapter, "language")
  let adapterId = laneStr(adapter, "adapterId")
  if adapterLanguage != "nim" and adapterLanguage != "rust":
    return "lane-binding-adapter-unsupported"
  if (adapterLanguage == "nim" and adapterId != nimLaneAdapterId) or
     (adapterLanguage == "rust" and adapterId != rustLaneAdapterId):
    return "lane-binding-adapter-mismatch"
  let subjectBinding = binding{"subjectBinding"}
  let subjectProblem = laneSubjectBindingProblem(subjectBinding)
  if subjectProblem.len > 0:
    return subjectProblem
  if laneStr(subjectBinding, "language") != adapterLanguage:
    return "lane-binding-language-mismatch"
  let adoptionProblem = laneAdoptionProblem(binding{"adoptionRecord"},
    definition, subjectBinding)
  if adoptionProblem.len > 0:
    return adoptionProblem
  ""

func laneDefinitionSpecIdentity*(definition: JsonNode): string {.raises: [].} =
  ## Law SpecID of the lane definition: the existing SpecificationArtifact
  ## identity over canonicalSpecIR, origin soExplicit, and ruleVersion.
  ## Empty when the definition does not carry those fields.
  result = laneDefinitionSpecIdentityImpl(definition)

func laneDefinitionProblem*(definition: JsonNode): string {.raises: [].} =
  ## Closed fail-closed validation: "" when valid, otherwise a specific reason.
  result = laneDefinitionProblemImpl(definition)

func laneBindingProblem*(definition, binding: JsonNode): string {.raises: [].} =
  ## Closed fail-closed validation of one binding against its lane definition:
  ## "" when valid, otherwise a specific reason (including a missing or stale
  ## explicit re-adoption record).
  result = laneBindingProblemImpl(definition, binding)

func instantiateLane*(definition, binding: JsonNode): JsonNode {.raises: [].} =
  ## Deterministic instantiation of one lane definition with one subject
  ## binding. Unsupported combinations fail closed as status UNSUPPORTED with
  ## a specific reason and no claims (never a fallback subject or implicit
  ## adoption).
  let definitionProblem = laneDefinitionProblemImpl(definition)
  let bindingProblem = if definitionProblem.len == 0:
    laneBindingProblemImpl(definition, binding)
  else:
    ""
  let reason = if definitionProblem.len > 0: definitionProblem else: bindingProblem
  if reason.len > 0:
    result = %*{
      "schemaVersion": LaneInstanceSchemaVersion,
      "status": "UNSUPPORTED",
      "reason": reason,
      "claims": newJArray()}
  else:
    let subjectBinding = binding{"subjectBinding"}
    let adapter = binding{"adapter"}
    let definitionDigest = laneDefinitionDigest(definition)
    let specId = laneDefinitionSpecIdentityImpl(definition)
    let subjectDigest = declaredSubjectBindingDigest(subjectBinding)
    let adoptionDigest = sha256Hex(AdoptionRecordSchemaVersion & "|" &
      sortedCanonicalJson(binding{"adoptionRecord"}))
    let instanceDigest = sha256Hex(LaneInstanceSchemaVersion & "|" &
      definitionDigest & "|" & specId & "|" & subjectDigest & "|" &
      adoptionDigest)
    var modules = newJArray()
    for moduleNode in subjectBinding{"modules"}:
      modules.add(%*{
        "module": laneStr(moduleNode, "module"),
        "blobSha256": laneStr(moduleNode, "blobSha256")})
    var claims = newJArray()
    for obligation in definition{"obligations"}:
      let obligationId = laneStr(obligation, "obligationId")
      claims.add(%*{
        "claimId": sha256Hex(LaneClaimDomain & "|" & instanceDigest & "|" &
          obligationId),
        "obligationId": obligationId,
        "kind": laneStr(obligation, "kind"),
        "pre": laneStr(obligation, "pre"),
        "post": laneStr(obligation, "post"),
        "targets": definition{"targets"},
        "assumptions": definition{"assumptions"},
        "instanceDigest": instanceDigest,
        "specIdentity": specId})
    let adapterNode = %*{
      "language": laneStr(adapter, "language"),
      "adapterId": laneStr(adapter, "adapterId")}
    let subjectNode = %*{
      "repository": laneStr(subjectBinding, "repository"),
      "commit": laneStr(subjectBinding, "commit"),
      "language": laneStr(subjectBinding, "language"),
      "modules": modules}
    result = %*{
      "schemaVersion": LaneInstanceSchemaVersion,
      "status": "INSTANTIATED",
      "reason": "",
      "laneId": laneStr(definition, "laneId"),
      "laneFamily": laneStr(definition, "laneFamily"),
      "ruleId": laneStr(definition, "ruleId"),
      "ruleVersion": laneStr(definition, "ruleVersion"),
      "laneDefinitionDigest": definitionDigest,
      "specIdentity": specId,
      "subjectBindingDigest": subjectDigest,
      "adoptionRecordDigest": adoptionDigest,
      "instanceDigest": instanceDigest,
      "adapter": adapterNode,
      "subject": subjectNode,
      "sharedTargets": definition{"targets"},
      "sharedAssumptions": definition{"assumptions"},
      "claims": claims}
