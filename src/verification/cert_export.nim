import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [CatchableError].}

## Admission evidence export — certificate body · canonical projection · set digest.
##
## Implements docs/spec/admission_evidence_export_contract.md:
##   E1  body export (byte-identical) + identity-based lookup (§2.2a)
##   E2  destination inventory exact match
##   E3  v3 export projection (certificateFile/Sha256/recomputedStatus/
##       theoremIdentity/axiomObservation)
##   E4  certificateSetDigest over raw body hashes + canonical projection
##   E5  verdict/record binding fields are produced by the CLI JSON output
##
## Authority: status/tier is the existing engine projection
## (`certificateEvidenceFromJson → tierFromEvidence → tierToCertStatus`).
## This module never re-implements that judgment, and never trusts a status
## string without recomputing it from the body.
##
## Lookup fact (§2.2a): the runtime manifest's `irHash` is the IR pipeline
## digest, while a certificate file's CAS key is the body's `irHash`
## (sha256 of modulePath & functionName & sourceCode) or `subjectId`. The two
## hash spaces differ, so lookup is by identity, and an ambiguous or
## inconsistent binding fails closed.
##
## Identity rule (contract §2.2a, option C): the manifest entry's
## `functionName` is the examined/wave-facing symbol (it is the key in
## `unitEvidenceRefs` and the declared scope target), and its optional
## `carrierName` is the claim/carrier identity when that differs. The
## certificate body and its `claim.functionName` name the carrier. The
## exporter resolves `(modulePath, functionName)` first and falls back to
## `(modulePath, carrierName)` when the direct key has no body; the mapping
## is carried explicitly in the export projection (`carrierName`) and
## verified back against the body's `modulePath`/`functionName`/`claim`.

import std/[algorithm, json, os, strutils, tables, sets]

import core/axiom_pragmas
import core/trusted/env_access
import core/crypto/hash_kernel
import core/types/certificate_types
import core/types/verification_tier
import verification/canonical_json
import verification/certificate_identity
import verification/certificate_verifier
import verification/counterexample_replay
import verification/kernel_reexecution
from infrastructure/certificate_attestation import AxiomAttestationAlgorithm, verifyAttestationMessage

const
  ExportManifestName* = "vault-manifest.json"
  ExportInventoryName* = "vault-certificates.txt"
  ExportSchema* = "axiom.admission.vault-manifest.v3"
  ExportSetSchema* = "axiom.admission.cert-set.v1"
  ExportVerifySchema* = "axiom.cert-verify-export.v1"

type
  ManifestEntryV3* = object
    modulePath*: string
    functionName*: string
    carrierName*: string
    status*: string
    solverMethod*: string
    lastVerifiedAt*: string
    irHash*: string

  BodyRef = object
    file: string
    raw: string
    node: JsonNode

  ExportOutcome* = object
    ok*: bool
    codes*: seq[string]
    detail*: string
    digest*: string
    certCount*: int
      ## number of exported certificate bodies
    bodyCount*: int

  VerifyOutcome* = object
    ok*: bool
    reasonCode*: string
    codes*: seq[string]
    detail*: string
    digest*: string
    bodiesPresent*: bool
    entryCount*: int
    closure*: string
    environmentError*: bool
      ## closure requested but journal/replay artifacts are unavailable → exit 2

# ─── JSON helpers (nil-safe; getOrDefault on a nil node derefs) ─────────

func safeStr(node: JsonNode; key: string): string {.raises: [].} =
  if node.isNil or node.kind != JObject: return ""
  let v = node.getOrDefault(key)
  if v.isNil or v.kind != JString: return ""
  v.getStr("")

func hasString(node: JsonNode; key: string): bool {.raises: [].} =
  if node.isNil or node.kind != JObject: return false
  let v = node.getOrDefault(key)
  not v.isNil and v.kind == JString

func fieldOrNull(node: JsonNode; key: string): JsonNode {.raises: [].} =
  if node.isNil or node.kind != JObject: return newJNull()
  let v = node.getOrDefault(key)
  if v.isNil: newJNull() else: v

func objectField(node: JsonNode; key: string): JsonNode {.raises: [].} =
  if node.isNil or node.kind != JObject: return nil
  let v = node.getOrDefault(key)
  if v.isNil or v.kind != JObject: nil else: v

func arrayField(node: JsonNode; key: string): JsonNode {.raises: [].} =
  if node.isNil or node.kind != JObject: return nil
  let v = node.getOrDefault(key)
  if v.isNil or v.kind != JArray: nil else: v

func stringOrNull(s: string): JsonNode =
  if s.len > 0: %s else: newJNull()

# --- Evidence capsule manifest digest wire (contract sections 3.2 and 8) ---
# Pure structural encoding and digest computation for the portable evidence
# capsule manifest. Library code only: no verdict, gate, CLI surface, or
# authority is added (docs/spec/evidence_capsule_contract.md section 1.2).

const
  CapsuleSchema* = "axiom.evidence-capsule.v1"
  CapsuleDigestDomain* = "axiom.evidence-capsule.v1"

type CapsuleEncField = tuple[key: string, val: string]

func capF(key, val: string): CapsuleEncField {.raises: [].} =
  (key: key, val: val)

func capsuleLe64(n: uint64): string {.raises: [].} =
  result = newString(8)
  var v = n
  for i in 0 ..< 8:
    result[i] = chr(int(v and 0xff'u64))
    v = v shr 8

func capsuleEncNull(): string {.raises: [].} =
  "\x00"

func capsuleEncBool(b: bool): string {.raises: [].} =
  if b: "\x01\x01" else: "\x01\x00"

func capsuleEncUint(n: uint64): string {.raises: [].} =
  "\x02" & capsuleLe64(n)

func capsuleEncString(s: string): string {.raises: [].} =
  "\x03" & capsuleLe64(uint64(s.len)) & s

func capsuleEncArray(items: seq[string]): string {.raises: [].} =
  for item in items:
    if item.len == 0: return ""
  result = "\x05" & capsuleLe64(uint64(items.len))
  for item in items:
    result.add(item)

func capsuleEncObject(fields: seq[CapsuleEncField]): string {.raises: [].} =
  for field in fields:
    if field.val.len == 0: return ""
  result = "\x06" & capsuleLe64(uint64(fields.len))
  for field in fields:
    result.add(capsuleLe64(uint64(field.key.len)))
    result.add(field.key)
    result.add(field.val)

func capsuleEncGeneric(value: JsonNode): string {.raises: [].} =
  if value.isNil: return capsuleEncNull()
  case value.kind
  of JNull: capsuleEncNull()
  of JBool: capsuleEncBool(value.getBool())
  of JInt:
    let n = value.getBiggestInt()
    if n < 0: return ""
    capsuleEncUint(uint64(n))
  of JString: capsuleEncString(value.getStr(""))
  of JArray:
    var parts: seq[string] = @[]
    for item in value.items:
      let encoded = capsuleEncGeneric(item)
      if encoded.len == 0: return ""
      parts.add(encoded)
    capsuleEncArray(parts)
  of JObject:
    var fields: seq[CapsuleEncField] = @[]
    for key, item in value.pairs:
      let encoded = capsuleEncGeneric(item)
      if encoded.len == 0: return ""
      fields.add(capF(key, encoded))
    capsuleEncObject(fields)
  else: ""

func capsuleStrField(node: JsonNode; key: string): string {.raises: [].} =
  if node.isNil or node.kind != JObject: return ""
  let value = node.getOrDefault(key)
  if value.isNil or value.kind != JString: return ""
  capsuleEncString(value.getStr(""))

func capsuleUintField(node: JsonNode; key: string): string {.raises: [].} =
  if node.isNil or node.kind != JObject: return ""
  let value = node.getOrDefault(key)
  if value.isNil or value.kind != JInt: return ""
  let n = value.getBiggestInt()
  if n < 0: return ""
  capsuleEncUint(uint64(n))

func capsuleStringArray(value: JsonNode): string {.raises: [].} =
  if value.isNil or value.kind != JArray: return ""
  var items: seq[string] = @[]
  for item in value.items:
    if item.isNil or item.kind != JString: return ""
    items.add(capsuleEncString(item.getStr("")))
  capsuleEncArray(items)

func capsuleEncModelBinding(value: JsonNode): string {.raises: [].} =
  if value.isNil: return ""
  if value.kind == JNull: return capsuleEncNull()
  if value.kind != JObject: return ""
  if value.hasKey("modelBindingDigest") and not value.hasKey("proposalDigest"):
    return capsuleEncObject(@[
      capF("modelBindingDigest", capsuleStrField(value, "modelBindingDigest"))])
  capsuleEncObject(@[
    capF("proposalDigest", capsuleStrField(value, "proposalDigest")),
    capF("propositionDigest", capsuleStrField(value, "propositionDigest")),
    capF("adoptedModelDigest", capsuleStrField(value, "adoptedModelDigest")),
    capF("specSubsetDigest", capsuleStrField(value, "specSubsetDigest")),
    capF("adoptionRecordDigest", capsuleStrField(value, "adoptionRecordDigest")),
    capF("modelBindingDigest", capsuleStrField(value, "modelBindingDigest"))
  ])

func capsuleEncClaim(claim: JsonNode): string {.raises: [].} =
  if claim.isNil or claim.kind != JObject: return ""
  let prop = claim.getOrDefault("proposition")
  if prop.isNil or prop.kind != JObject: return ""
  let propEnc = capsuleEncObject(@[capF("digest", capsuleStrField(prop, "digest"))])
  capsuleEncObject(@[
    capF("kind", capsuleStrField(claim, "kind")),
    capF("proposition", propEnc),
    capF("modelBinding", capsuleEncModelBinding(claim.getOrDefault("modelBinding"))),
    capF("requiredAxes", capsuleStringArray(claim.getOrDefault("requiredAxes"))),
    capF("evidenceRefs", capsuleStringArray(claim.getOrDefault("evidenceRefs")))
  ])

func capsuleEncSubject(subject: JsonNode): string {.raises: [].} =
  capsuleEncObject(@[
    capF("repository", capsuleStrField(subject, "repository")),
    capF("commit", capsuleStrField(subject, "commit")),
    capF("tree", capsuleStrField(subject, "tree")),
    capF("sourceSetDigest", capsuleStrField(subject, "sourceSetDigest"))
  ])

func capsuleEncCertificateEntry(entry: JsonNode): string {.raises: [].} =
  capsuleEncObject(@[
    capF("identityDigest", capsuleStrField(entry, "identityDigest")),
    capF("bodySha256", capsuleStrField(entry, "bodySha256"))
  ])

func capsuleEncCertificateSet(value: JsonNode): string {.raises: [].} =
  if value.isNil or value.kind != JArray: return ""
  var parts: seq[string] = @[]
  for entry in value.items:
    let encoded = capsuleEncCertificateEntry(entry)
    if encoded.len == 0: return ""
    parts.add(encoded)
  capsuleEncArray(parts)

func capsuleEncInventoryEntry(entry: JsonNode): string {.raises: [].} =
  capsuleEncObject(@[
    capF("path", capsuleStrField(entry, "path")),
    capF("role", capsuleStrField(entry, "role")),
    capF("size", capsuleUintField(entry, "size")),
    capF("sha256", capsuleStrField(entry, "sha256"))
  ])

func capsuleEncInventory(value: JsonNode): string {.raises: [].} =
  if value.isNil or value.kind != JArray: return ""
  var parts: seq[string] = @[]
  for entry in value.items:
    let encoded = capsuleEncInventoryEntry(entry)
    if encoded.len == 0: return ""
    parts.add(encoded)
  capsuleEncArray(parts)

func capsuleEncPolicyScope(value: JsonNode): string {.raises: [].} =
  capsuleEncObject(@[
    capF("policySha256", capsuleStrField(value, "policySha256")),
    capF("scopeSha256", capsuleStrField(value, "scopeSha256"))
  ])

func capsuleEncToolchainEntry(entry: JsonNode): string {.raises: [].} =
  capsuleEncObject(@[
    capF("name", capsuleStrField(entry, "name")),
    capF("version", capsuleStrField(entry, "version")),
    capF("binarySha256", capsuleStrField(entry, "binarySha256")),
    capF("publicSource", capsuleStrField(entry, "publicSource"))
  ])

func capsuleEncToolchain(value: JsonNode): string {.raises: [].} =
  if value.isNil or value.kind != JArray: return ""
  var parts: seq[string] = @[]
  for entry in value.items:
    let encoded = capsuleEncToolchainEntry(entry)
    if encoded.len == 0: return ""
    parts.add(encoded)
  capsuleEncArray(parts)

func capsuleEncReplayInputs(value: JsonNode): string {.raises: [].} =
  if value.isNil or value.kind != JObject: return ""
  let env = value.getOrDefault("environment")
  if env.isNil or env.kind != JObject: return ""
  let envEnc = capsuleEncGeneric(env)
  if envEnc.len == 0: return ""
  capsuleEncObject(@[
    capF("commands", capsuleStringArray(value.getOrDefault("commands"))),
    capF("environment", envEnc),
    capF("inputCorpusDigest", capsuleStrField(value, "inputCorpusDigest")),
    capF("expectedOutputDigest", capsuleStrField(value, "expectedOutputDigest"))
  ])

func capsuleEncClaims(value: JsonNode): string {.raises: [].} =
  if value.isNil or value.kind != JArray: return ""
  var parts: seq[string] = @[]
  for claim in value.items:
    let encoded = capsuleEncClaim(claim)
    if encoded.len == 0: return ""
    parts.add(encoded)
  capsuleEncArray(parts)

func capsuleManifestBodyEnc(manifest: JsonNode): string {.raises: [].} =
  if manifest.isNil or manifest.kind != JObject: return ""
  capsuleEncObject(@[
    capF("schemaVersion", capsuleStrField(manifest, "schemaVersion")),
    capF("subject", capsuleEncSubject(manifest.getOrDefault("subject"))),
    capF("claims", capsuleEncClaims(manifest.getOrDefault("claims"))),
    capF("certificateSet", capsuleEncCertificateSet(manifest.getOrDefault("certificateSet"))),
    capF("certificateSetDigest", capsuleStrField(manifest, "certificateSetDigest")),
    capF("inventory", capsuleEncInventory(manifest.getOrDefault("inventory"))),
    capF("policyScope", capsuleEncPolicyScope(manifest.getOrDefault("policyScope"))),
    capF("toolchainIdentity", capsuleEncToolchain(manifest.getOrDefault("toolchainIdentity"))),
    capF("replayInputs", capsuleEncReplayInputs(manifest.getOrDefault("replayInputs"))),
    capF("modelBinding", capsuleEncModelBinding(manifest.getOrDefault("modelBinding"))),
    capF("nonClaims", capsuleStringArray(manifest.getOrDefault("nonClaims")))
  ])

func capsuleModelBindingBodyEnc(modelBinding: JsonNode): string {.raises: [].} =
  if modelBinding.isNil or modelBinding.kind != JObject: return ""
  capsuleEncObject(@[
    capF("proposalDigest", capsuleStrField(modelBinding, "proposalDigest")),
    capF("propositionDigest", capsuleStrField(modelBinding, "propositionDigest")),
    capF("adoptedModelDigest", capsuleStrField(modelBinding, "adoptedModelDigest")),
    capF("specSubsetDigest", capsuleStrField(modelBinding, "specSubsetDigest")),
    capF("adoptionRecordDigest", capsuleStrField(modelBinding, "adoptionRecordDigest"))
  ])

func capsuleDomainDigest(tag: string; payload: string): string {.raises: [].} =
  if tag.len == 0 or tag.find('\0') >= 0: return ""
  "sha256:" & sha256Hex(CapsuleDigestDomain & "\x00" & tag & "\x00" & payload)

func capsuleDigestOfManifest*(manifest: JsonNode): string {.raises: [].} =
  let payload = capsuleManifestBodyEnc(manifest)
  if payload.len == 0: return ""
  capsuleDomainDigest("capsule", payload)

func capsuleCertificateSetDigest*(certificateSet: JsonNode): string {.raises: [].} =
  if certificateSet.isNil or certificateSet.kind != JArray: return ""
  let payload = capsuleEncCertificateSet(certificateSet)
  if payload.len == 0: return ""
  capsuleDomainDigest("certificate-set", payload)

func capsuleModelBindingDigest(modelBinding: JsonNode): string {.raises: [].} =
  let payload = capsuleModelBindingBodyEnc(modelBinding)
  if payload.len == 0: return ""
  capsuleDomainDigest("model-binding", payload)

func capsulePathProblem*(path: string): string {.raises: [].} =
  if path.len == 0: return "path is empty"
  if path == "manifest.json": return "manifest.json is not an inventory member"
  if path[0] == '/': return "path must not start with '/'"
  if path[^1] == '/': return "path must not end with '/'"
  if path.find('\\') >= 0: return "path must use POSIX separators"
  for c in path:
    let o = ord(c)
    if o < 32 or o == 127:
      return "path contains a control character"
  var start = 0
  while true:
    let idx = path.find('/', start)
    let seg = if idx < 0: path[start .. ^1] else: path[start ..< idx]
    if seg.len == 0 or seg == "." or seg == "..":
      return "path contains an empty, '.' or '..' segment"
    if idx < 0: break
    start = idx + 1

func isCapsuleDigest(s: string): bool {.raises: [].} =
  if s.len != 71 or not s.startsWith("sha256:"): return false
  for i in 7 ..< s.len:
    if s[i] notin {'0'..'9', 'a'..'f'}: return false
  true

func capsuleExactKeys(node: JsonNode; keys: openArray[string]): bool {.raises: [].} =
  if node.isNil or node.kind != JObject or node.len != keys.len: return false
  for key in keys:
    if not node.hasKey(key): return false
  true

func capsuleHasStr(node: JsonNode; key: string): bool {.raises: [].} =
  if node.isNil or node.kind != JObject: return false
  let value = node.getOrDefault(key)
  not value.isNil and value.kind == JString and value.getStr("").len > 0

func capsuleHasDigest(node: JsonNode; key: string): bool {.raises: [].} =
  if node.isNil or node.kind != JObject: return false
  let value = node.getOrDefault(key)
  not value.isNil and value.kind == JString and isCapsuleDigest(value.getStr(""))

func capsuleSubjectProblem(subject: JsonNode): string {.raises: [].} =
  if not capsuleExactKeys(subject, ["repository", "commit", "tree", "sourceSetDigest"]):
    return "subject must contain exactly repository, commit, tree, sourceSetDigest"
  for key in ["repository", "commit", "tree"]:
    if not capsuleHasStr(subject, key):
      return "subject." & key & " must be a non-empty string"
  if not capsuleHasDigest(subject, "sourceSetDigest"):
    return "subject.sourceSetDigest must be a sha256 digest"
  ""

func capsuleResolveModelBinding*(claimBinding, manifestBinding: JsonNode): JsonNode {.raises: [].} =
  ## Resolve a claim-level modelBinding against the manifest-level binding
  ## (contract section 3.3). Returns {"state", "binding"}:
  ##   "resolved" - a full binding object, or a reference object whose
  ##                digest equals the recomputing manifest-level binding
  ##   "unresolved" - null, malformed, or a reference with no resolvable
  ##                manifest-level full binding
  ##   "mismatch" - a reference whose digest disagrees with the resolved
  ##                manifest-level binding
  result = %*{"state": "unresolved", "binding": newJNull()}
  if claimBinding.isNil or claimBinding.kind == JNull:
    return
  if claimBinding.kind != JObject:
    return
  if claimBinding.hasKey("proposalDigest"):
    if capsuleModelBindingDigest(claimBinding) ==
        claimBinding.getOrDefault("modelBindingDigest").getStr(""):
      result = %*{"state": "resolved", "binding": claimBinding}
    return
  if not capsuleExactKeys(claimBinding, ["modelBindingDigest"]):
    return
  let refDigest = claimBinding.getOrDefault("modelBindingDigest").getStr("")
  if not capsuleHasDigest(claimBinding, "modelBindingDigest"):
    return
  if manifestBinding.isNil or manifestBinding.kind != JObject or
      not manifestBinding.hasKey("proposalDigest"):
    return
  let manifestDigest = manifestBinding.getOrDefault("modelBindingDigest").getStr("")
  if manifestDigest.len == 0 or
      capsuleModelBindingDigest(manifestBinding) != manifestDigest:
    return
  if refDigest == manifestDigest:
    result = %*{"state": "resolved", "binding": manifestBinding}
  else:
    result = %*{"state": "mismatch", "binding": newJNull()}

func capsuleModelBindingShapeProblem(modelBinding: JsonNode): string {.raises: [].} =
  if modelBinding.isNil: return "modelBinding is missing"
  if modelBinding.kind == JNull: return ""
  if modelBinding.kind != JObject: return "modelBinding must be null or an object"
  if modelBinding.hasKey("proposalDigest"):
    if not capsuleExactKeys(modelBinding, ["proposalDigest", "propositionDigest",
        "adoptedModelDigest", "specSubsetDigest", "adoptionRecordDigest",
        "modelBindingDigest"]):
      return "modelBinding full object has unexpected fields"
    for key in ["proposalDigest", "propositionDigest", "adoptedModelDigest",
        "specSubsetDigest", "adoptionRecordDigest", "modelBindingDigest"]:
      if not capsuleHasDigest(modelBinding, key):
        return "modelBinding." & key & " must be a sha256 digest"
    if capsuleModelBindingDigest(modelBinding) !=
        modelBinding.getOrDefault("modelBindingDigest").getStr(""):
      return "modelBindingDigest does not recompute"
    return ""
  if capsuleExactKeys(modelBinding, ["modelBindingDigest"]):
    if not capsuleHasDigest(modelBinding, "modelBindingDigest"):
      return "modelBinding.modelBindingDigest must be a sha256 digest"
    return ""
  "modelBinding must be null, a full binding object, or a modelBindingDigest reference"

func capsuleInventoryProblem(inventory: JsonNode; paths: var seq[string]): string {.raises: [].} =
  paths = @[]
  if inventory.isNil or inventory.kind != JArray:
    return "inventory must be an array"
  var prev = ""
  for i in 0 ..< inventory.len:
    let entry = inventory[i]
    if not capsuleExactKeys(entry, ["path", "role", "size", "sha256"]):
      return "inventory[" & $i & "] must contain exactly path, role, size, sha256"
    if not capsuleHasStr(entry, "path"):
      return "inventory[" & $i & "].path must be a non-empty string"
    let path = entry.getOrDefault("path").getStr("")
    let pathProblem = capsulePathProblem(path)
    if pathProblem.len > 0:
      return "inventory[" & $i & "].path invalid: " & pathProblem
    if i > 0 and path <= prev:
      return "inventory must be strictly sorted by unique path"
    prev = path
    if not capsuleHasStr(entry, "role"):
      return "inventory[" & $i & "].role must be a non-empty string"
    let sizeNode = entry.getOrDefault("size")
    if sizeNode.isNil or sizeNode.kind != JInt or sizeNode.getBiggestInt() < 0:
      return "inventory[" & $i & "].size must be a non-negative integer"
    if not capsuleHasDigest(entry, "sha256"):
      return "inventory[" & $i & "].sha256 must be a sha256 digest"
    paths.add(path)
  ""

func capsuleClaimsProblem(claims: JsonNode; inventoryPaths: seq[string]): string {.raises: [].} =
  if claims.isNil or claims.kind != JArray:
    return "claims must be an array"
  if claims.len == 0:
    return "claims must contain at least one claim declaration"
  let axisVocabulary = ["proofValidity", "reproducibility", "provenanceAuthenticity"]
  for i in 0 ..< claims.len:
    let claim = claims[i]
    if not capsuleExactKeys(claim, ["kind", "proposition", "modelBinding",
        "requiredAxes", "evidenceRefs"]):
      return "claims[" & $i & "] must contain exactly kind, proposition, modelBinding, requiredAxes, evidenceRefs"
    if not capsuleHasStr(claim, "kind"):
      return "claims[" & $i & "].kind must be a non-empty string"
    let kind = claim.getOrDefault("kind").getStr("")
    let prop = claim.getOrDefault("proposition")
    if not capsuleExactKeys(prop, ["digest"]) or not capsuleHasDigest(prop, "digest"):
      return "claims[" & $i & "].proposition must be an object with a sha256 digest"
    let modelBinding = claim.getOrDefault("modelBinding")
    let mbProblem = capsuleModelBindingShapeProblem(modelBinding)
    if mbProblem.len > 0:
      return "claims[" & $i & "]." & mbProblem
    if kind == "direct_proof" and not modelBinding.isNil and modelBinding.kind != JNull:
      return "claims[" & $i & "].modelBinding must be null for direct_proof"
    let axes = claim.getOrDefault("requiredAxes")
    if axes.isNil or axes.kind != JArray or axes.len == 0:
      return "claims[" & $i & "].requiredAxes must be a non-empty array"
    var seenAxes: seq[string] = @[]
    for axisNode in axes.items:
      if axisNode.isNil or axisNode.kind != JString or axisNode.getStr("") notin axisVocabulary:
        return "claims[" & $i & "].requiredAxes contains an unknown axis"
      let axisName = axisNode.getStr("")
      if axisName in seenAxes:
        return "claims[" & $i & "].requiredAxes contains a duplicate axis"
      seenAxes.add(axisName)
    if kind == "direct_proof":
      for required in axisVocabulary:
        if required notin seenAxes:
          return "claims[" & $i & "].requiredAxes omits required axis " & required
    elif kind in ["adopted_model", "replay_observation"]:
      for required in ["reproducibility", "provenanceAuthenticity"]:
        if required notin seenAxes:
          return "claims[" & $i & "].requiredAxes omits required axis " & required
    let refs = claim.getOrDefault("evidenceRefs")
    if refs.isNil or refs.kind != JArray:
      return "claims[" & $i & "].evidenceRefs must be an array"
    for refNode in refs.items:
      if refNode.isNil or refNode.kind != JString:
        return "claims[" & $i & "].evidenceRefs entries must be strings"
      let refPath = refNode.getStr("")
      let pathProblem = capsulePathProblem(refPath)
      if pathProblem.len > 0:
        return "claims[" & $i & "].evidenceRefs path invalid: " & pathProblem
      if refPath notin inventoryPaths:
        return "claims[" & $i & "].evidenceRefs references an uninventoried path: " & refPath
  ""

func capsuleCertificateSetProblem(certificateSet, declaredDigest: JsonNode): string {.raises: [].} =
  if certificateSet.isNil or certificateSet.kind != JArray:
    return "certificateSet must be an array"
  var prev = ""
  for i in 0 ..< certificateSet.len:
    let entry = certificateSet[i]
    if not capsuleExactKeys(entry, ["identityDigest", "bodySha256"]):
      return "certificateSet[" & $i & "] must contain exactly identityDigest, bodySha256"
    if not capsuleHasDigest(entry, "identityDigest") or not capsuleHasDigest(entry, "bodySha256"):
      return "certificateSet[" & $i & "] digests must be sha256"
    let idDigest = entry.getOrDefault("identityDigest").getStr("")
    if i > 0 and idDigest <= prev:
      return "certificateSet must be strictly sorted by unique identityDigest"
    prev = idDigest
  if declaredDigest.isNil or declaredDigest.kind != JString or
      not isCapsuleDigest(declaredDigest.getStr("")):
    return "certificateSetDigest must be a sha256 digest"
  if capsuleCertificateSetDigest(certificateSet) != declaredDigest.getStr(""):
    return "certificateSetDigest does not recompute from certificateSet"
  ""

func capsulePolicyScopeProblem(policyScope: JsonNode): string {.raises: [].} =
  if not capsuleExactKeys(policyScope, ["policySha256", "scopeSha256"]):
    return "policyScope must contain exactly policySha256, scopeSha256"
  if not capsuleHasDigest(policyScope, "policySha256") or
      not capsuleHasDigest(policyScope, "scopeSha256"):
    return "policyScope digests must be sha256"
  ""

func capsuleToolchainProblem(toolchain: JsonNode): string {.raises: [].} =
  if toolchain.isNil or toolchain.kind != JArray:
    return "toolchainIdentity must be an array"
  if toolchain.len == 0:
    return "toolchainIdentity must not be empty"
  for i in 0 ..< toolchain.len:
    let entry = toolchain[i]
    if not capsuleExactKeys(entry, ["name", "version", "binarySha256", "publicSource"]):
      return "toolchainIdentity[" & $i & "] must contain exactly name, version, binarySha256, publicSource"
    for key in ["name", "version", "publicSource"]:
      if not capsuleHasStr(entry, key):
        return "toolchainIdentity[" & $i & "]." & key & " must be a non-empty string"
    if not capsuleHasDigest(entry, "binarySha256"):
      return "toolchainIdentity[" & $i & "].binarySha256 must be a sha256 digest"
  ""

func capsuleReplayInputsProblem(replayInputs: JsonNode): string {.raises: [].} =
  if not capsuleExactKeys(replayInputs, ["commands", "environment",
      "inputCorpusDigest", "expectedOutputDigest"]):
    return "replayInputs must contain exactly commands, environment, inputCorpusDigest, expectedOutputDigest"
  let commands = replayInputs.getOrDefault("commands")
  if commands.isNil or commands.kind != JArray or commands.len == 0:
    return "replayInputs.commands must be a non-empty array"
  for command in commands.items:
    if command.isNil or command.kind != JString or command.getStr("").len == 0:
      return "replayInputs.commands entries must be non-empty strings"
  let env = replayInputs.getOrDefault("environment")
  if env.isNil or env.kind != JObject:
    return "replayInputs.environment must be an object"
  if capsuleEncGeneric(env).len == 0:
    return "replayInputs.environment contains an unsupported value"
  if not capsuleHasDigest(replayInputs, "inputCorpusDigest") or
      not capsuleHasDigest(replayInputs, "expectedOutputDigest"):
    return "replayInputs digests must be sha256"
  ""

func capsuleModelBindingMixProblem(manifestMb, claims: JsonNode): string {.raises: [].} =
  var digests: seq[string] = @[]
  if not manifestMb.isNil and manifestMb.kind == JObject:
    let digest = manifestMb.getOrDefault("modelBindingDigest").getStr("")
    if digest.len > 0: digests.add(digest)
  if not claims.isNil and claims.kind == JArray:
    for claim in claims.items:
      let mb = claim.getOrDefault("modelBinding")
      if not mb.isNil and mb.kind == JObject:
        let digest = mb.getOrDefault("modelBindingDigest").getStr("")
        if digest.len > 0 and digest notin digests:
          digests.add(digest)
  if digests.len > 1:
    return "capsule mixes claims with different modelBindingDigest values"
  ""

func capsuleSignatureMessage(capsuleDigest: string): string {.raises: [].} =
  ## Contract section 5.5 domain-separated message:
  ## UTF8("axiom.evidence-capsule.v1") || 0x00 || UTF8(capsuleDigest).
  CapsuleDigestDomain & "\x00" & capsuleDigest

func capsuleSignatureProblem(manifest: JsonNode): string {.raises: [], axiomDecision.} =
  ## Verify an optional manifest signature (section 5.5). Missing or null is
  ## valid; a present signature must be an attestation-shaped object over the
  ## exact domain-separated capsuleDigest message with the pinned key.
  if manifest.isNil or manifest.kind != JObject:
    return "manifest is not a JSON object"
  let signature = manifest.getOrDefault("signature")
  if signature.isNil or signature.kind == JNull:
    return ""
  if signature.kind != JObject:
    return "manifest signature must be null or an object"
  if not capsuleExactKeys(signature, ["algorithm", "publicKeyId", "signature"]):
    return "manifest signature must contain exactly algorithm, publicKeyId, signature"
  if not capsuleHasStr(signature, "algorithm") or
      signature.getOrDefault("algorithm").getStr("") != AxiomAttestationAlgorithm:
    return "manifest signature.algorithm must be " & AxiomAttestationAlgorithm
  if not capsuleHasStr(signature, "publicKeyId"):
    return "manifest signature.publicKeyId must be a non-empty string"
  if not capsuleHasStr(signature, "signature"):
    return "manifest signature.signature must be a non-empty string"
  let digestNode = manifest.getOrDefault("capsuleDigest")
  if digestNode.isNil or digestNode.kind != JString or not isCapsuleDigest(digestNode.getStr("")):
    return "manifest signature cannot verify without a valid capsuleDigest"
  let message = capsuleSignatureMessage(digestNode.getStr(""))
  if not verifyAttestationMessage(message,
      signature.getOrDefault("publicKeyId").getStr(""),
      signature.getOrDefault("signature").getStr("")):
    return "manifest signature is invalid"
  ""

func capsuleManifestProblem*(manifest: JsonNode): string {.raises: [], axiomDecision.} =
  if manifest.isNil or manifest.kind != JObject:
    return "manifest is not a JSON object"
  let allowedKeys = ["schemaVersion", "subject", "claims", "certificateSet",
    "certificateSetDigest", "inventory", "policyScope", "toolchainIdentity",
    "replayInputs", "modelBinding", "nonClaims", "capsuleDigest", "signature"]
  for key, _ in manifest.pairs:
    if key notin allowedKeys:
      return "manifest contains unknown field: " & key
  for key in ["schemaVersion", "subject", "claims", "certificateSet",
      "certificateSetDigest", "inventory", "policyScope", "toolchainIdentity",
      "replayInputs", "modelBinding", "nonClaims", "capsuleDigest"]:
    if not manifest.hasKey(key):
      return "manifest is missing required field: " & key
  let signature = manifest.getOrDefault("signature")
  if not signature.isNil and signature.kind != JNull:
    let signatureProblem = capsuleSignatureProblem(manifest)
    if signatureProblem.len > 0:
      return signatureProblem
  if not capsuleHasStr(manifest, "schemaVersion") or
      manifest.getOrDefault("schemaVersion").getStr("") != CapsuleSchema:
    return "schemaVersion must be " & CapsuleSchema
  let subjectProblem = capsuleSubjectProblem(manifest.getOrDefault("subject"))
  if subjectProblem.len > 0: return subjectProblem
  var inventoryPaths: seq[string] = @[]
  let inventoryProblem = capsuleInventoryProblem(manifest.getOrDefault("inventory"), inventoryPaths)
  if inventoryProblem.len > 0: return inventoryProblem
  let claims = manifest.getOrDefault("claims")
  let claimsProblem = capsuleClaimsProblem(claims, inventoryPaths)
  if claimsProblem.len > 0: return claimsProblem
  let certProblem = capsuleCertificateSetProblem(manifest.getOrDefault("certificateSet"),
    manifest.getOrDefault("certificateSetDigest"))
  if certProblem.len > 0: return certProblem
  let policyProblem = capsulePolicyScopeProblem(manifest.getOrDefault("policyScope"))
  if policyProblem.len > 0: return policyProblem
  let toolchainProblem = capsuleToolchainProblem(manifest.getOrDefault("toolchainIdentity"))
  if toolchainProblem.len > 0: return toolchainProblem
  let replayProblem = capsuleReplayInputsProblem(manifest.getOrDefault("replayInputs"))
  if replayProblem.len > 0: return replayProblem
  let manifestMb = manifest.getOrDefault("modelBinding")
  let mbProblem = capsuleModelBindingShapeProblem(manifestMb)
  if mbProblem.len > 0: return mbProblem
  if not manifestMb.isNil and manifestMb.kind == JObject and
      not manifestMb.hasKey("proposalDigest"):
    return "manifest.modelBinding must be null or a full binding object"
  let mixProblem = capsuleModelBindingMixProblem(manifestMb, claims)
  if mixProblem.len > 0: return mixProblem
  let nonClaims = manifest.getOrDefault("nonClaims")
  if nonClaims.isNil or nonClaims.kind != JArray:
    return "nonClaims must be an array"
  for item in nonClaims.items:
    if item.isNil or item.kind != JString:
      return "nonClaims entries must be strings"
  if not capsuleHasDigest(manifest, "capsuleDigest"):
    return "capsuleDigest must be a sha256 digest"
  let recomputed = capsuleDigestOfManifest(manifest)
  if recomputed.len == 0 or recomputed != manifest.getOrDefault("capsuleDigest").getStr(""):
    return "capsuleDigest does not recompute from the manifest body"
  ""

# --- Evidence capsule manifest emission builder (contract sections 3.2, 4, 8) ---
# Pure, deterministic data-model assembly of the portable evidence capsule
# manifest. Library code only: no filesystem write, no capsule writer or
# verifier change, no verdict, gate, CLI surface, or authority is added
# (docs/spec/evidence_capsule_contract.md section 1.2; ADR-0106).

func capsuleCertEntryId(entry: JsonNode): string {.raises: [].} =
  if entry.isNil or entry.kind != JObject: return ""
  let value = entry.getOrDefault("identityDigest")
  if value.isNil or value.kind != JString: return ""
  value.getStr("")

func capsuleCertEntryCmp(a, b: tuple[id: string, entry: JsonNode]): int {.raises: [].} =
  cmp(a.id, b.id)

func capsuleManifestFrom*(subject, claims, certificateSet, inventory,
    policyScope, toolchainIdentity, replayInputs, modelBinding,
    nonClaims: JsonNode): JsonNode {.raises: [].} =
  ## Assemble a complete `axiom.evidence-capsule.v1` manifest from its parts.
  ## `certificateSet` is normalized to the contract order (ascending by the
  ## raw bytes of `identityDigest`) before `certificateSetDigest` is
  ## recomputed; duplicate identity digests are rejected, never deduplicated.
  ## `inventory` is NOT reordered: the caller must supply entries already
  ## strictly sorted by unique path, and an unsorted or duplicate inventory
  ## fails closed. `signature` is always emitted as null. Returns nil when any
  ## part is nil, the certificate set is malformed, or the assembled manifest
  ## fails `capsuleManifestProblem` (which also recomputes `capsuleDigest`).
  if subject.isNil or claims.isNil or certificateSet.isNil or inventory.isNil or
      policyScope.isNil or toolchainIdentity.isNil or replayInputs.isNil or
      modelBinding.isNil or nonClaims.isNil:
    return nil
  if subject.kind != JObject or certificateSet.kind != JArray:
    return nil
  var keyed: seq[tuple[id: string, entry: JsonNode]] = @[]
  for entry in certificateSet.items:
    keyed.add((id: capsuleCertEntryId(entry), entry: entry))
  keyed.sort(capsuleCertEntryCmp)
  var sortedSet = newJArray()
  for item in keyed:
    sortedSet.add(item.entry)
  let setDigest = capsuleCertificateSetDigest(sortedSet)
  if setDigest.len == 0:
    return nil
  result = newJObject()
  result["schemaVersion"] = %CapsuleSchema
  result["subject"] = subject
  result["claims"] = claims
  result["certificateSet"] = sortedSet
  result["certificateSetDigest"] = %setDigest
  result["inventory"] = inventory
  result["policyScope"] = policyScope
  result["toolchainIdentity"] = toolchainIdentity
  result["replayInputs"] = replayInputs
  if modelBinding.kind == JNull:
    result["modelBinding"] = newJNull()
  else:
    result["modelBinding"] = modelBinding
  result["nonClaims"] = nonClaims
  let manifestDigest = capsuleDigestOfManifest(result)
  if manifestDigest.len == 0:
    result = nil
    return
  result["capsuleDigest"] = %manifestDigest
  result["signature"] = newJNull()
  if capsuleManifestProblem(result).len > 0:
    result = nil
    return

# --- Evidence capsule per-claim axis assessment (contract sections 4.1-4.3) ---
# Pure projection only: no verdict, gate, CLI surface, or authority is added.
# The caller supplies verifier-recomputed per-axis observations; this helper
# fails closed on malformed or incomplete observations and never promotes
# absence to PASS.

const CapsuleRequiredAxisOrder*: array[3, string] = [
  "proofValidity", "reproducibility", "provenanceAuthenticity"]

func capsuleFloorAxes(kind: string): seq[string] {.raises: [].} =
  if kind == "direct_proof":
    @["proofValidity", "reproducibility", "provenanceAuthenticity"]
  elif kind == "adopted_model" or kind == "replay_observation":
    @["reproducibility", "provenanceAuthenticity"]
  else:
    @[]

func capsuleEffectiveRequiredAxes*(claim: JsonNode): seq[string] {.raises: [], axiomDecision.} =
  ## Floor from the claim kind, plus proofValidity only when the declaration
  ## already asks for it (a narrower declared list never narrows the floor).
  if claim.isNil or claim.kind != JObject:
    return @[]
  let kindNode = claim.getOrDefault("kind")
  if kindNode.isNil or kindNode.kind != JString:
    return @[]
  result = capsuleFloorAxes(kindNode.getStr(""))
  if result.len == 0:
    return @[]
  let declared = claim.getOrDefault("requiredAxes")
  if not declared.isNil and declared.kind == JArray:
    var asksProof = false
    for axis in declared.items:
      if not axis.isNil and axis.kind == JString:
        if axis.getStr("") == "proofValidity":
          asksProof = true
    if asksProof and "proofValidity" notin result:
      result.insert("proofValidity", 0)

func capsuleAxisObservation(observed: JsonNode; axis: string): JsonNode {.raises: [].} =
  ## Validate one verifier-recomputed axis observation. Malformed shapes are
  ## reported as UNKNOWN with no evidence; a PASS with empty evidence is not
  ## positive evidence and is also UNKNOWN.
  result = %*{"status": "UNKNOWN", "evidence": []}
  if observed.isNil or observed.kind != JObject:
    return
  let entry = observed.getOrDefault(axis)
  if entry.isNil or entry.kind != JObject:
    return
  if not capsuleExactKeys(entry, ["status", "evidence"]):
    return
  let statusNode = entry.getOrDefault("status")
  if statusNode.isNil or statusNode.kind != JString:
    return
  let status = statusNode.getStr("")
  if status notin ["PASS", "FAIL", "UNKNOWN"]:
    return
  let evidenceNode = entry.getOrDefault("evidence")
  if evidenceNode.isNil or evidenceNode.kind != JArray:
    return
  var evidence = newJArray()
  for item in evidenceNode.items:
    if item.isNil or item.kind != JString or item.getStr("").len == 0:
      return
    evidence.add(%item.getStr(""))
  if status in ["PASS", "FAIL"] and evidence.len == 0:
    return
  result = %*{"status": status, "evidence": evidence}

func capsuleCertificatePropositionProblem*(claim, cert: JsonNode): string {.raises: [], axiomDecision.} =
  ## Bind a capsule claim's proposition digest to the certificate proposition
  ## it is supposed to denote. A digest that matches nothing, or a certificate
  ## `propositionHash` that does not recompute from its `leanProposition`, is
  ## rejected fail-closed. The digest is the contract's `sha256:` form over the
  ## raw `leanProposition` bytes (the same preimage as `propositionHash`).
  if claim.isNil or claim.kind != JObject:
    return "claim is not an object"
  let prop = claim.getOrDefault("proposition")
  if not capsuleExactKeys(prop, ["digest"]) or not capsuleHasDigest(prop, "digest"):
    return "claim proposition must be an object with a sha256 digest"
  if cert.isNil or cert.kind != JObject:
    return "certificate is not an object"
  let leanProp = safeStr(cert, "leanProposition")
  if leanProp.len == 0:
    return "certificate has no leanProposition to bind the claim digest"
  let recomputedHex = sha256Hex(leanProp)
  let declaredHash = safeStr(cert, "propositionHash")
  if declaredHash.len > 0 and declaredHash != recomputedHex:
    return "certificate propositionHash does not recompute from leanProposition"
  let declared = prop.getOrDefault("digest").getStr("")
  if declared != "sha256:" & recomputedHex:
    return "claim proposition digest does not match the certificate proposition"
  ""

func isPassingLeanObservation*(o: LeanObservation; leanSource: string): bool {.raises: [],
    axiomDecision(id = "DECISION-VS188-09",
      reason = "A capsule proofValidity observation must be fresh, allowlisted, digest-bound, and plain-leanchecker replayed; absence or skipped checks fail closed",
      adr = "docs/spec/evidence_capsule_contract.md",
      introduced = "v34-capsule-evbind").} =
  ## Lean-only certificate-grade check for capsule `proofValidity`: observed,
  ## passed, allowlisted axioms, self-consistent digests, and the mandatory
  ## plain `leanchecker` replay actually ran. Z3 is deliberately not required
  ## here (a Lean theorem does not need a solver observation). The self-check
  ## reuses `kernelObservationValidationError` with an absent Z3 observation so
  ## the two paths cannot drift.
  let pair = KernelObservation(lean: o, z3: Z3Observation(), verificationMode: "lean-only")
  if kernelObservationValidationError(pair, leanSource, "").len > 0:
    return false
  if leanCheckerUnavailableMarker in o.skippedChecks:
    return false
  o.observed and o.verdict == krPassed

func capsuleAxisEvidence(status: string; evidence: openArray[string]): JsonNode {.raises: [].} =
  var items = newJArray()
  for token in evidence:
    items.add(%token)
  result = %*{"status": status, "evidence": items}

func capsuleIsLowerHex64(s: string): bool {.raises: [].} =
  if s.len != 64:
    return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f'}:
      return false
  result = true

func parseCapsuleLeanToolchainIdentity(raw: string):
    tuple[valid: bool, leanVersion: string, checkerSha256: string] {.raises: [].} =
  ## Parse the one-line Lean observation toolchain identity emitted by
  ## `leanToolchainIdentity`: `lean:<version>;checker:sha256:<64hex>` or
  ## `lean:<version>;checker:none|missing|unreadable`.
  result = (valid: false, leanVersion: "", checkerSha256: "")
  const prefix = "lean:"
  const sep = ";checker:"
  if not raw.startsWith(prefix):
    return
  let sepIdx = raw.find(sep)
  if sepIdx < 0:
    return
  let leanVersion = raw[prefix.len ..< sepIdx]
  let checkerPart = raw[sepIdx + sep.len .. ^1]
  if leanVersion.len == 0:
    return
  var checkerSha = ""
  if checkerPart.startsWith("sha256:"):
    let digest = checkerPart["sha256:".len .. ^1]
    if not capsuleIsLowerHex64(digest):
      return
    checkerSha = digest
  elif checkerPart notin ["none", "missing", "unreadable"]:
    return
  result = (valid: true, leanVersion: leanVersion, checkerSha256: checkerSha)

func capsuleContainsVersionToken(haystack, needle: string): bool {.raises: [].} =
  if needle.len == 0 or haystack.len < needle.len:
    return false
  var start = 0
  while start + needle.len <= haystack.len:
    let idx = haystack.find(needle, start)
    if idx < 0:
      return false
    let beforeOk = idx == 0 or haystack[idx - 1] in {' ', '\t', '(', ','}
    let afterIdx = idx + needle.len
    let afterOk = afterIdx == haystack.len or
      haystack[afterIdx] in {' ', '\t', ',', ')', ';'}
    if beforeOk and afterOk:
      return true
    start = idx + 1
  result = false

func capsuleToolchainPinEntry(manifest: JsonNode; name: string):
    tuple[state: string, entry: JsonNode] {.raises: [].} =
  ## Locate one `toolchainIdentity` entry by exact name. `state` is one of
  ## "ok", "missing", "duplicate", or "malformed".
  result = (state: "malformed", entry: nil)
  if manifest.isNil or manifest.kind != JObject:
    return
  let toolchain = manifest.getOrDefault("toolchainIdentity")
  if toolchain.isNil or toolchain.kind != JArray:
    return
  var found = 0
  var entry: JsonNode = nil
  for item in toolchain.items:
    if item.isNil or item.kind != JObject:
      return
    if safeStr(item, "name") == name:
      found.inc
      entry = item
  if found == 0:
    return (state: "missing", entry: nil)
  if found > 1:
    return (state: "duplicate", entry: nil)
  if safeStr(entry, "version").len == 0 or safeStr(entry, "binarySha256").len == 0:
    return
  result = (state: "ok", entry: entry)

func capsuleLeanProofValidityObservation*(o: LeanObservation; leanSource: string;
    manifest: JsonNode): JsonNode {.raises: [],
    axiomDecision(id = "DECISION-CAPSULE-LEAN-AXIS-01",
      reason = "Capsule proofValidity PASS is projected only from a self-consistent fresh Lean observation with allowlisted axioms, plain leanchecker replay, a resolved theorem target, and matching manifest Lean version and leanchecker SHA-256 pins",
      adr = "docs/spec/evidence_capsule_contract.md",
      introduced = "v34-capsule-axis").} =
  ## Derive the capsule `proofValidity` axis observation from a FRESH Lean
  ## kernel observation and the capsule manifest toolchain pins (contract
  ## sections 2.1 and 4.3). PASS requires kernel acceptance, allowlisted
  ## axioms, the mandatory plain leanchecker replay, a resolved theorem
  ## target, the manifest Lean version pin, and the manifest leanchecker
  ## SHA-256 pin. Missing or unavailable evidence is UNKNOWN; contradictory or
  ## mismatched evidence is FAIL. The caller pairs this with
  ## `capsuleCertificatePropositionProblem` and `capsuleClaimAssessment`.
  if leanSource.len == 0:
    return capsuleAxisEvidence("UNKNOWN", ["lean-source-missing"])
  if not o.observed:
    return capsuleAxisEvidence("UNKNOWN", ["lean-not-observed"])
  case o.verdict
  of krSorry:
    return capsuleAxisEvidence("FAIL", ["axiom-sorry"])
  of krAxiomViolation:
    return capsuleAxisEvidence("FAIL", ["axiom-not-allowlisted"])
  of krCompileError:
    return capsuleAxisEvidence("FAIL", ["kernel-rejected"])
  of krTimeout:
    return capsuleAxisEvidence("UNKNOWN", ["kernel-timeout"])
  of krMissingInput:
    return capsuleAxisEvidence("UNKNOWN", ["kernel-input-missing"])
  of krInternalError:
    return capsuleAxisEvidence("UNKNOWN", ["kernel-internal-error"])
  of krZ3Mismatch, krZ3Error:
    return capsuleAxisEvidence("FAIL", ["observation-invalid"])
  of krPassed:
    discard
  let pair = KernelObservation(lean: o, z3: Z3Observation(), verificationMode: "lean-only")
  if kernelObservationValidationError(pair, leanSource, "").len > 0:
    return capsuleAxisEvidence("FAIL", ["observation-invalid"])
  if leanCheckerUnavailableMarker in o.skippedChecks:
    return capsuleAxisEvidence("UNKNOWN", ["leanchecker-unavailable"])
  let target = leanObservationTarget(leanSource)
  if target.problem.len > 0 or o.theoremName != target.target:
    return capsuleAxisEvidence("FAIL", ["theorem-target-mismatch"])
  let toolchain = parseCapsuleLeanToolchainIdentity(o.toolchainIdentity)
  if not toolchain.valid:
    return capsuleAxisEvidence("FAIL", ["toolchain-identity-malformed"])
  if toolchain.checkerSha256.len == 0:
    return capsuleAxisEvidence("UNKNOWN", ["checker-pin-missing"])
  let leanPin = capsuleToolchainPinEntry(manifest, "lean")
  if leanPin.state == "malformed" or leanPin.state == "duplicate":
    return capsuleAxisEvidence("FAIL", ["toolchain-pin-malformed"])
  if leanPin.state != "ok":
    return capsuleAxisEvidence("UNKNOWN", ["toolchain-pin-missing"])
  let leanVersion = safeStr(leanPin.entry, "version")
  if not capsuleContainsVersionToken(toolchain.leanVersion, leanVersion):
    return capsuleAxisEvidence("FAIL", ["toolchain-lean-version-mismatch"])
  let checkerPin = capsuleToolchainPinEntry(manifest, "leanchecker")
  if checkerPin.state == "malformed" or checkerPin.state == "duplicate":
    return capsuleAxisEvidence("FAIL", ["toolchain-pin-malformed"])
  if checkerPin.state != "ok":
    return capsuleAxisEvidence("UNKNOWN", ["toolchain-pin-missing"])
  let expectedCheckerSha = safeStr(checkerPin.entry, "binarySha256")
  if expectedCheckerSha != "sha256:" & toolchain.checkerSha256:
    return capsuleAxisEvidence("FAIL", ["toolchain-checker-digest-mismatch"])
  capsuleAxisEvidence("PASS",
    ["kernel-accept", "leanchecker-plain", "axioms-observation"])

func capsuleObservedAxesFromLean(o: LeanObservation; leanSource: string;
    manifest: JsonNode): JsonNode {.raises: [].} =
  ## Build the verifier-recomputed `observedAxes` subset for a fresh Lean
  ## observation: only the `proofValidity` axis is produced here. The
  ## reproducibility and provenance axes remain separate observations from
  ## their own producers before `capsuleClaimAssessment`.
  result = newJObject()
  result["proofValidity"] = capsuleLeanProofValidityObservation(o, leanSource, manifest)

func capsuleClaimAssessment*(claim: JsonNode;
                             observedAxes: JsonNode;
                             manifestBinding: JsonNode = nil): JsonNode {.raises: [].} =
  ## Recompute one claim's per-axis assessment from verifier observations
  ## (contract sections 4.1-4.3). Axes not required by the claim kind are not
  ## emitted. Status is PASS only when every required axis is PASS; FAIL when
  ## any required axis is FAIL or the claim is structurally unusable; UNKNOWN
  ## otherwise. A claim modelBinding reference is resolved against
  ## manifestBinding (contract section 3.3): an unresolvable reference is
  ## missing required evidence (UNKNOWN), a digest mismatch is FAIL. The
  ## result carries no new verdict or authority.
  result = %*{"kind": "", "proposition": newJNull(), "modelBinding": newJNull(),
    "axes": newJObject(), "status": "UNKNOWN"}
  if claim.isNil or claim.kind != JObject:
    return
  let kindNode = claim.getOrDefault("kind")
  if kindNode.isNil or kindNode.kind != JString:
    return
  let kind = kindNode.getStr("")
  let required = capsuleEffectiveRequiredAxes(claim)
  result["kind"] = %kind
  if not claim.hasKey("proposition") or not claim.hasKey("modelBinding"):
    return
  result["proposition"] = claim.getOrDefault("proposition")
  result["modelBinding"] = claim.getOrDefault("modelBinding")
  if required.len == 0:
    return
  let declared = claim.getOrDefault("requiredAxes")
  if declared.isNil or declared.kind != JArray:
    return
  for axis in declared.items:
    if axis.isNil or axis.kind != JString or
        axis.getStr("") notin CapsuleRequiredAxisOrder:
      return
  var axes = newJObject()
  var anyFail = false
  var allPass = true
  for axis in required:
    let obs = capsuleAxisObservation(observedAxes, axis)
    axes[axis] = obs
    let st = obs.getOrDefault("status").getStr("")
    if st == "FAIL": anyFail = true
    if st != "PASS": allPass = false
  let mbNode = claim.getOrDefault("modelBinding")
  let mbIsNull = mbNode.isNil or mbNode.kind == JNull
  let kindContradiction = kind == "direct_proof" and not mbIsNull
  var kindIncomplete = false
  var kindMismatch = false
  var bindingProblem = ""
  if kindContradiction:
    bindingProblem = "direct-proof-model-binding"
  if kind in ["adopted_model", "replay_observation"]:
    let resolved = capsuleResolveModelBinding(mbNode, manifestBinding)
    let state = resolved.getOrDefault("state").getStr("")
    if state == "mismatch":
      kindMismatch = true
      bindingProblem = "model-binding-digest-mismatch"
    elif state != "resolved":
      kindIncomplete = true
      bindingProblem = "model-binding-unresolved"
    else:
      let binding = resolved.getOrDefault("binding")
      let claimProp = claim.getOrDefault("proposition")
      let claimDigest =
        if not claimProp.isNil and claimProp.kind == JObject and
            capsuleHasDigest(claimProp, "digest"):
          claimProp.getOrDefault("digest").getStr("")
        else: ""
      let bindingDigest = safeStr(binding, "propositionDigest")
      if claimDigest.len == 0 or bindingDigest.len == 0:
        kindIncomplete = true
        bindingProblem = "proposition-binding-missing"
      elif claimDigest != bindingDigest:
        kindMismatch = true
        bindingProblem = "proposition-digest-mismatch"
  let existingProof = axes.getOrDefault("proofValidity")
  if bindingProblem.len > 0 and not existingProof.isNil:
    if kindMismatch or kindContradiction:
      axes["proofValidity"] = %*{"status": "FAIL", "evidence": [bindingProblem]}
    elif safeStr(existingProof, "status") != "FAIL":
      axes["proofValidity"] = %*{"status": "UNKNOWN", "evidence": [bindingProblem]}
  result["axes"] = axes
  if anyFail or kindContradiction or kindMismatch:
    result["status"] = %"FAIL"
  elif allPass and not kindIncomplete:
    result["status"] = %"PASS"
  else:
    result["status"] = %"UNKNOWN"

# --- Observation envelope validator (observation_envelope_contract.md) ---
# Pure data-model validation only: no gate, verdict, CLI surface, or authority
# is added. Producers emit axiom.observation.v1; consumers recompute assessment
# from raw facts.

const
  ObservationEnvelopeSchema* = "axiom.observation.v1"
  ObservationDigestDomain* = "axiom.observation.v1"

func obsExactKeys(node: JsonNode; keys: openArray[string]): bool {.raises: [].} =
  if node.isNil or node.kind != JObject or node.len != keys.len: return false
  for key in keys:
    if not node.hasKey(key): return false
  true

func obsAllowedKeys(node: JsonNode; allowed: openArray[string]): string {.raises: [].} =
  if node.isNil or node.kind != JObject:
    return "must be an object"
  for key, _ in node.pairs:
    var known = false
    for item in allowed:
      if key == item:
        known = true
        break
    if not known:
      return "contains unknown field: " & key
  ""

func obsDigestString(node: JsonNode; key: string): bool {.raises: [].} =
  node.hasKey(key) and capsuleHasDigest(node, key)

func obsProducerProblem(producer: JsonNode): string {.raises: [].} =
  let allowed = obsAllowedKeys(producer, ["name", "capability", "mode"])
  if allowed.len > 0: return "producer " & allowed
  if not obsExactKeys(producer, ["name", "capability", "mode"]):
    return "producer must contain exactly name, capability, mode"
  for key in ["name", "capability"]:
    if not capsuleHasStr(producer, key):
      return "producer." & key & " must be a non-empty string"
  if safeStr(producer, "mode") notin
      ["fresh-process", "in-process", "constructed"]:
    return "producer.mode must be fresh-process, in-process, or constructed"
  ""

func obsClaimProblem(claim: JsonNode): string {.raises: [].} =
  let allowed = obsAllowedKeys(claim, ["specIdentity", "propositionDigest",
    "subjectBindingDigest", "claimId", "policyId"])
  if allowed.len > 0: return "claim " & allowed
  for key in ["specIdentity", "propositionDigest", "subjectBindingDigest"]:
    if not claim.hasKey(key):
      return "claim is missing required field: " & key
  if not capsuleHasStr(claim, "specIdentity"):
    return "claim.specIdentity must be a non-empty string"
  for key in ["propositionDigest", "subjectBindingDigest"]:
    if not obsDigestString(claim, key):
      return "claim." & key & " must be a sha256 digest"
  for key in ["claimId", "policyId"]:
    if claim.hasKey(key) and not capsuleHasStr(claim, key):
      return "claim." & key & " must be a non-empty string when present"
  ""

func obsInputProblem(inp: JsonNode; kind: string): string {.raises: [].} =
  let allowed = obsAllowedKeys(inp, ["inputKind", "checkerInputDigest",
    "probeInputDigest", "evidenceRef"])
  if allowed.len > 0: return "input " & allowed
  if not inp.hasKey("inputKind") or not inp.hasKey("checkerInputDigest"):
    return "input must contain inputKind and checkerInputDigest"
  let inputKind = safeStr(inp, "inputKind")
  if inputKind notin ["lean_source", "smtlib2_query", "replay_fixture"]:
    return "input.inputKind must be lean_source, smtlib2_query, or replay_fixture"
  if kind == "lean_kernel" and inputKind != "lean_source":
    return "lean_kernel input.inputKind must be lean_source"
  if kind == "solver_query" and inputKind != "smtlib2_query":
    return "solver_query input.inputKind must be smtlib2_query"
  if kind == "replay_witness" and inputKind != "replay_fixture":
    return "replay_witness input.inputKind must be replay_fixture"
  if not obsDigestString(inp, "checkerInputDigest"):
    return "input.checkerInputDigest must be a sha256 digest"
  if inp.hasKey("probeInputDigest") and not obsDigestString(inp, "probeInputDigest"):
    return "input.probeInputDigest must be a sha256 digest when present"
  if inp.hasKey("evidenceRef"):
    if not capsuleHasStr(inp, "evidenceRef"):
      return "input.evidenceRef must be a non-empty string when present"
    let pathProblem = capsulePathProblem(safeStr(inp, "evidenceRef"))
    if pathProblem.len > 0:
      return "input.evidenceRef invalid: " & pathProblem
  ""

func obsToolchainProblem(toolchain: JsonNode): string {.raises: [].} =
  if toolchain.isNil or toolchain.kind != JArray:
    return "toolchain must be an array"
  if toolchain.len == 0:
    return "toolchain must not be empty"
  var names: seq[string] = @[]
  for i in 0 ..< toolchain.len:
    let entry = toolchain[i]
    if not obsExactKeys(entry, ["name", "version", "binarySha256", "publicSource"]):
      return "toolchain[" & $i & "] must contain exactly name, version, binarySha256, publicSource"
    for key in ["name", "version", "publicSource"]:
      if not capsuleHasStr(entry, key):
        return "toolchain[" & $i & "]." & key & " must be a non-empty string"
    if not obsDigestString(entry, "binarySha256"):
      return "toolchain[" & $i & "].binarySha256 must be a sha256 digest"
    let name = safeStr(entry, "name")
    if name in names:
      return "toolchain contains duplicate name: " & name
    names.add(name)
  ""

func obsCheckerProblem(checker: JsonNode; kind: string;
    toolchain: JsonNode): string {.raises: [].} =
  if not obsExactKeys(checker, ["name", "mode"]):
    return "checker must contain exactly name, mode"
  if not capsuleHasStr(checker, "name") or not capsuleHasStr(checker, "mode"):
    return "checker.name and checker.mode must be non-empty strings"
  let name = safeStr(checker, "name")
  let mode = safeStr(checker, "mode")
  if mode notin ["plain", "fresh", "solver"]:
    return "checker.mode must be plain, fresh, or solver"
  var matches = 0
  for entry in toolchain.items:
    if safeStr(entry, "name") == name:
      matches.inc
  if matches == 0:
    return "checker.name does not match a toolchain entry"
  if matches > 1:
    return "checker.name matches more than one toolchain entry"
  case kind
  of "lean_kernel":
    if name != "leanchecker":
      return "lean_kernel checker.name must be leanchecker"
    if mode notin ["plain", "fresh"]:
      return "lean_kernel checker.mode must be plain or fresh"
    var hasLean = false
    for entry in toolchain.items:
      if safeStr(entry, "name") == "lean":
        hasLean = true
    if not hasLean:
      return "lean_kernel toolchain must include the lean compiler entry"
  of "solver_query":
    if name != "z3":
      return "solver_query checker.name must be z3"
    if mode != "solver":
      return "solver_query checker.mode must be solver"
  else:
    discard
  ""

func obsAxiomSetProblem(axiomSet: JsonNode): string {.raises: [].} =
  if axiomSet.isNil or axiomSet.kind != JArray:
    return "outcome.axiomSet must be an array"
  var sortedNames: seq[string] = @[]
  for item in axiomSet.items:
    if item.isNil or item.kind != JString or item.getStr("").len == 0:
      return "outcome.axiomSet entries must be non-empty strings"
    sortedNames.add(item.getStr(""))
  sortedNames.sort()
  for i in 0 ..< sortedNames.len:
    if i > 0 and sortedNames[i] == sortedNames[i - 1]:
      return "outcome.axiomSet must be sorted and deduplicated"
    if axiomSet[i].getStr("") != sortedNames[i]:
      return "outcome.axiomSet must be sorted and deduplicated"
  ""

func obsLeanOutcomeProblem(outcome: JsonNode; isObserved: bool): string {.raises: [].} =
  if not obsExactKeys(outcome, ["observed", "kernelAccepted", "theoremName",
      "propositionDigest", "axiomSet", "checkerReplay"]):
    return "lean_kernel outcome must contain exactly observed, kernelAccepted, theoremName, propositionDigest, axiomSet, checkerReplay"
  for key in ["kernelAccepted", "checkerReplay"]:
    let v = outcome.getOrDefault(key)
    if v.isNil or v.kind != JBool:
      return "outcome." & key & " must be a boolean"
  let theorem = outcome.getOrDefault("theoremName")
  if theorem.isNil or theorem.kind != JString:
    return "outcome.theoremName must be a string"
  let prop = outcome.getOrDefault("propositionDigest")
  if prop.isNil or prop.kind != JString:
    return "outcome.propositionDigest must be a string"
  let propText = prop.getStr("")
  if propText.len > 0 and not isCapsuleDigest(propText):
    return "outcome.propositionDigest must be empty or a sha256 digest"
  let axiomProblem = obsAxiomSetProblem(outcome.getOrDefault("axiomSet"))
  if axiomProblem.len > 0: return axiomProblem
  if outcome.getOrDefault("checkerReplay").getBool(false) and not isObserved:
    return "outcome.checkerReplay cannot be true when outcome.observed is false"
  ""

func obsSolverOutcomeProblem(outcome: JsonNode; isObserved: bool): string {.raises: [].} =
  if not obsExactKeys(outcome, ["observed", "queryForm", "rawSolverAnswer",
      "queryDigest"]):
    return "solver_query outcome must contain exactly observed, queryForm, rawSolverAnswer, queryDigest"
  if safeStr(outcome, "queryForm") notin ["query-error", "check-sat"]:
    return "outcome.queryForm must be query-error or check-sat"
  if safeStr(outcome, "rawSolverAnswer") notin ["sat", "unsat", "unknown", "error"]:
    return "outcome.rawSolverAnswer must be sat, unsat, unknown, or error"
  let qd = outcome.getOrDefault("queryDigest")
  if qd.isNil or qd.kind != JString:
    return "outcome.queryDigest must be a string"
  let qdText = qd.getStr("")
  if qdText.len == 0:
    if isObserved:
      return "observed outcome.queryDigest must be a sha256 digest"
  elif not isCapsuleDigest(qdText):
    return "outcome.queryDigest must be a sha256 digest"
  ""

func obsReplayOutcomeProblem(outcome: JsonNode; isObserved: bool): string {.raises: [].} =
  if not obsExactKeys(outcome, ["observed", "replayResult", "witnessDigest",
      "replayEnvDigest", "stubStatus", "assumptionStatus", "unsupportedReason"]):
    return "replay_witness outcome must contain exactly observed, replayResult, witnessDigest, replayEnvDigest, stubStatus, assumptionStatus, unsupportedReason"
  let replayResult = safeStr(outcome, "replayResult")
  if replayResult notin ["agreed", "disagreed", "unavailable"]:
    return "outcome.replayResult must be agreed, disagreed, or unavailable"
  for key in ["stubStatus", "assumptionStatus"]:
    if not capsuleHasStr(outcome, key):
      return "outcome." & key & " must be a non-empty string"
  let unsupportedNode = outcome.getOrDefault("unsupportedReason")
  if unsupportedNode.isNil or unsupportedNode.kind != JString:
    return "outcome.unsupportedReason must be a string"
  let unsupported = unsupportedNode.getStr("")
  if unsupported.len > 0 and unsupported notin
      ["no-adapter", "unsupported-call-shape", "unsupported-type",
       "unsupported-toolchain", "fixture-missing", "subject-unavailable",
       "model-incomplete"]:
    return "outcome.unsupportedReason is not a closed replay token"
  for key in ["witnessDigest", "replayEnvDigest"]:
    let v = outcome.getOrDefault(key)
    if v.isNil or v.kind != JString:
      return "outcome." & key & " must be a string"
    let digest = v.getStr("")
    if digest.len > 0 and not isCapsuleDigest(digest):
      return "outcome." & key & " must be empty or a sha256 digest"
  if isObserved:
    if replayResult == "unavailable":
      return "outcome.replayResult cannot be unavailable when outcome.observed is true"
    if unsupported.len > 0:
      return "observed replay_witness outcome must have empty unsupportedReason"
    if not obsDigestString(outcome, "witnessDigest") or
        not obsDigestString(outcome, "replayEnvDigest"):
      return "observed replay_witness outcome must bind witnessDigest and replayEnvDigest"
  else:
    if replayResult != "unavailable":
      return "unobserved replay_witness outcome must record replayResult unavailable"
    if unsupported.len == 0:
      return "replay_witness unavailable outcome must carry an unsupportedReason"
  ""

func obsOutcomeProblem(outcome: JsonNode; kind: string): string {.raises: [].} =
  if outcome.isNil or outcome.kind != JObject:
    return "outcome must be an object"
  let observedNode = outcome.getOrDefault("observed")
  if observedNode.isNil or observedNode.kind != JBool:
    return "outcome.observed must be a boolean"
  let isObserved = observedNode.getBool(false)
  case kind
  of "lean_kernel": obsLeanOutcomeProblem(outcome, isObserved)
  of "solver_query": obsSolverOutcomeProblem(outcome, isObserved)
  of "replay_witness": obsReplayOutcomeProblem(outcome, isObserved)
  else: ""

func obsSkippedChecksProblem(skipped: JsonNode): string {.raises: [].} =
  if skipped.isNil or skipped.kind != JArray:
    return "skippedChecks must be an array"
  for item in skipped.items:
    if item.isNil or item.kind != JString or item.getStr("").len == 0:
      return "skippedChecks entries must be non-empty strings"
    let s = item.getStr("")
    if s == "leanchecker:unavailable":
      continue
    if s.startsWith("lean-hazard:") and s.len > "lean-hazard:".len:
      continue
    if s.startsWith("lean-target:") and s.len > "lean-target:".len:
      continue
    if s.startsWith("replay:") and s.len > "replay:".len:
      continue
    return "skippedChecks contains unknown namespace: " & s
  ""

func obsNonClaimsProblem(nonClaims: JsonNode): string {.raises: [].} =
  if nonClaims.isNil or nonClaims.kind != JArray or nonClaims.len == 0:
    return "nonClaims must be a non-empty array"
  for item in nonClaims.items:
    if item.isNil or item.kind != JString or item.getStr("").len == 0:
      return "nonClaims entries must be non-empty strings"
  ""

func obsReplaySkipProblem(skipped: JsonNode; kind: string; outcome: JsonNode): string {.raises: [].} =
  for item in skipped.items:
    let s = item.getStr("")
    if not s.startsWith("replay:"):
      continue
    if kind != "replay_witness":
      return "replay: skippedChecks entries require kind replay_witness"
    if s["replay:".len .. ^1] != safeStr(outcome, "unsupportedReason"):
      return "replay skippedChecks entry must match outcome.unsupportedReason"
  ""

func observationEnvelopeDigest*(envelope: JsonNode): string {.raises: [].} =
  ## Contract section 3.1 digest: "sha256:" plus SHA-256 of
  ## "axiom.observation.v1\n" followed by the canonical JSON of the envelope
  ## without observationDigest. Returns "" for a non-object.
  if envelope.isNil or envelope.kind != JObject:
    return ""
  var body = newJObject()
  for key, value in envelope.pairs:
    if key != "observationDigest":
      body[key] = value
  "sha256:" & sha256Hex(ObservationDigestDomain & "\n" & canonicalJsonString(body))

func observationEnvelopeProblem*(envelope: JsonNode): string {.raises: [].} =
  ## Structural validator for axiom.observation.v1 (contract sections 3 and 7).
  ## Rejects unknown/assessment fields, malformed tokens, forbidden host paths,
  ## missing pins, inconsistent observation/unavailability state, and digest
  ## mismatches. Returns "" only when the envelope is structurally valid.
  if envelope.isNil or envelope.kind != JObject:
    return "observation envelope is not a JSON object"
  let allowedKeys = ["schemaVersion", "observationDigest", "kind", "producer",
    "claim", "input", "toolchain", "checker", "outcome", "outputDigest",
    "skippedChecks", "unavailableReason", "nonClaims"]
  let forbiddenKeys = ["status", "verdict", "axes", "proofValidity",
    "reproducibility", "provenanceAuthenticity", "trusted", "requiredAxes"]
  for key, _ in envelope.pairs:
    if key in forbiddenKeys:
      return "observation envelope contains forbidden assessment field: " & key
    if key notin allowedKeys:
      return "observation envelope contains unknown field: " & key
  for key in allowedKeys:
    if not envelope.hasKey(key):
      return "observation envelope is missing required field: " & key
  if safeStr(envelope, "schemaVersion") != ObservationEnvelopeSchema:
    return "schemaVersion must be " & ObservationEnvelopeSchema
  if not obsDigestString(envelope, "observationDigest"):
    return "observationDigest must be a sha256 digest"
  let kind = safeStr(envelope, "kind")
  if kind notin ["lean_kernel", "solver_query", "replay_witness"]:
    return "kind must be lean_kernel, solver_query, or replay_witness"
  let producerProblem = obsProducerProblem(envelope.getOrDefault("producer"))
  if producerProblem.len > 0: return producerProblem
  let claimProblem = obsClaimProblem(envelope.getOrDefault("claim"))
  if claimProblem.len > 0: return claimProblem
  let inputProblem = obsInputProblem(envelope.getOrDefault("input"), kind)
  if inputProblem.len > 0: return inputProblem
  let toolchain = envelope.getOrDefault("toolchain")
  let toolchainProblem = obsToolchainProblem(toolchain)
  if toolchainProblem.len > 0: return toolchainProblem
  let checkerProblem = obsCheckerProblem(
    envelope.getOrDefault("checker"), kind, toolchain)
  if checkerProblem.len > 0: return checkerProblem
  let outcome = envelope.getOrDefault("outcome")
  let outcomeProblem = obsOutcomeProblem(outcome, kind)
  if outcomeProblem.len > 0: return outcomeProblem
  let isObserved = outcome.getOrDefault("observed").getBool(false)
  let outputDigest = envelope.getOrDefault("outputDigest")
  if outputDigest.isNil or outputDigest.kind != JString:
    return "outputDigest must be a string"
  if isObserved:
    if not obsDigestString(envelope, "outputDigest"):
      return "observed outputDigest must be a sha256 digest"
  else:
    let outText = outputDigest.getStr("")
    if outText.len > 0 and not isCapsuleDigest(outText):
      return "unobserved outputDigest must be empty or a sha256 digest"
  let skipped = envelope.getOrDefault("skippedChecks")
  let skippedProblem = obsSkippedChecksProblem(skipped)
  if skippedProblem.len > 0: return skippedProblem
  let replaySkipProblem = obsReplaySkipProblem(skipped, kind, outcome)
  if replaySkipProblem.len > 0: return replaySkipProblem
  let unavailableNode = envelope.getOrDefault("unavailableReason")
  if unavailableNode.isNil or unavailableNode.kind != JString:
    return "unavailableReason must be a string"
  let unavailable = unavailableNode.getStr("")
  if unavailable.len > 0 and unavailable notin
      ["checker-unavailable", "toolchain-unavailable", "input-missing",
       "timeout", "internal-error", "unsupported-kind"]:
    return "unavailableReason is not a closed token"
  if isObserved and unavailable.len > 0:
    return "observed observation must have empty unavailableReason"
  if (not isObserved) and unavailable.len == 0:
    return "unobserved observation must carry a closed unavailableReason"
  let nonClaimsProblem = obsNonClaimsProblem(envelope.getOrDefault("nonClaims"))
  if nonClaimsProblem.len > 0: return nonClaimsProblem
  let recomputed = observationEnvelopeDigest(envelope)
  if recomputed.len == 0 or recomputed != safeStr(envelope, "observationDigest"):
    return "observationDigest does not recompute"
  ""

# --- Assessment record validator (observation_envelope_contract.md) ---
# Consumer-side axiom.assessment.v1 shape and supporting-observation binding
# checks. Pure data-model validation only: no gate, verdict, CLI surface, or
# authority is added.

const AssessmentSchema* = "axiom.assessment.v1"

func assessAxisEvidenceProblem(status: string; evidence: JsonNode): string {.raises: [].} =
  if evidence.isNil or evidence.kind != JArray:
    return "evidence must be an array"
  for item in evidence.items:
    if item.isNil or item.kind != JString or item.getStr("").len == 0:
      return "evidence entries must be non-empty strings"
  if status in ["PASS", "FAIL"] and evidence.len == 0:
    return "evidence must not be empty for " & status
  ""

func assessAxisObjectProblem(axis: JsonNode; name: string): string {.raises: [].} =
  if not obsExactKeys(axis, ["status", "evidence"]):
    return "axes." & name & " must contain exactly status, evidence"
  let statusNode = axis.getOrDefault("status")
  if statusNode.isNil or statusNode.kind != JString:
    return "axes." & name & ".status must be a string"
  let status = statusNode.getStr("")
  if status notin ["PASS", "FAIL", "UNKNOWN"]:
    return "axes." & name & ".status must be PASS, FAIL, or UNKNOWN"
  let evidenceProblem = assessAxisEvidenceProblem(
    status, axis.getOrDefault("evidence"))
  if evidenceProblem.len > 0:
    return "axes." & name & ": " & evidenceProblem
  ""

func assessClaimProblem(claim: JsonNode): string {.raises: [].} =
  if not obsExactKeys(claim, ["specIdentity", "propositionDigest",
      "subjectBindingDigest"]):
    return "claim must contain exactly specIdentity, propositionDigest, subjectBindingDigest"
  if not capsuleHasStr(claim, "specIdentity"):
    return "claim.specIdentity must be a non-empty string"
  for key in ["propositionDigest", "subjectBindingDigest"]:
    if not obsDigestString(claim, key):
      return "claim." & key & " must be a sha256 digest"
  ""

func assessSupportingProblem(supporting: JsonNode): string {.raises: [].} =
  if supporting.isNil or supporting.kind != JObject:
    return "supportingObservations must be an object"
  for key, list in supporting.pairs:
    if key notin CapsuleRequiredAxisOrder:
      return "supportingObservations contains unknown axis: " & key
    if list.isNil or list.kind != JArray:
      return "supportingObservations." & key & " must be an array"
    for item in list.items:
      if item.isNil or item.kind != JString or not isCapsuleDigest(item.getStr("")):
        return "supportingObservations." & key & " entries must be sha256 digests"
  ""

func assessAxesProblem(axes: JsonNode; overall: string): string {.raises: [].} =
  if axes.isNil or axes.kind != JObject:
    return "axes must be an object"
  var anyFail = false
  var allPass = true
  for key, axis in axes.pairs:
    if key notin CapsuleRequiredAxisOrder:
      return "axes contains unknown axis: " & key
    let axisProblem = assessAxisObjectProblem(axis, key)
    if axisProblem.len > 0: return axisProblem
    let st = safeStr(axis, "status")
    if st == "FAIL": anyFail = true
    if st != "PASS": allPass = false
  if anyFail and overall != "FAIL":
    return "axes contain FAIL while status is " & overall
  if overall == "PASS":
    if axes.len == 0:
      return "status PASS requires at least one PASS axis"
    if not allPass:
      return "status PASS requires every axis to be PASS"
  ""

func assessmentRecordProblem*(assessment: JsonNode): string {.raises: [].} =
  ## Structural validator for axiom.assessment.v1 (contract sections 5 and 6).
  ## Rejects unknown/missing fields, malformed axis objects, non-sha256
  ## supporting observation digests, unknown axis names, and contradictory
  ## status projections. Returns "" only when structurally valid.
  if assessment.isNil or assessment.kind != JObject:
    return "assessment is not a JSON object"
  let allowedKeys = ["schemaVersion", "claim", "supportingObservations", "axes",
    "status"]
  for key, _ in assessment.pairs:
    if key notin allowedKeys:
      return "assessment contains unknown field: " & key
  for key in allowedKeys:
    if not assessment.hasKey(key):
      return "assessment is missing required field: " & key
  if safeStr(assessment, "schemaVersion") != AssessmentSchema:
    return "schemaVersion must be " & AssessmentSchema
  let claimProblem = assessClaimProblem(assessment.getOrDefault("claim"))
  if claimProblem.len > 0: return claimProblem
  let supporting = assessment.getOrDefault("supportingObservations")
  let supportingProblem = assessSupportingProblem(supporting)
  if supportingProblem.len > 0: return supportingProblem
  let axes = assessment.getOrDefault("axes")
  let statusNode = assessment.getOrDefault("status")
  if statusNode.isNil or statusNode.kind != JString:
    return "status must be a string"
  let overall = statusNode.getStr("")
  if overall notin ["PASS", "FAIL", "UNKNOWN"]:
    return "status must be PASS, FAIL, or UNKNOWN"
  let axesProblem = assessAxesProblem(axes, overall)
  if axesProblem.len > 0: return axesProblem
  for key, _ in axes.pairs:
    if not supporting.hasKey(key):
      return "supportingObservations is missing axis: " & key
  ""

func assessmentObservationBindingsProblem*(assessment, observations: JsonNode): string {.raises: [].} =
  ## Verify every supporting observation digest in an axiom.assessment.v1 record
  ## resolves to one of the supplied valid axiom.observation.v1 envelopes whose
  ## claim triple (specIdentity, propositionDigest, subjectBindingDigest) equals
  ## the assessment claim (contract section 5.1). A non-empty result is
  ## fail-closed: the affected axis must project to UNKNOWN, never PASS or FAIL.
  let recordProblem = assessmentRecordProblem(assessment)
  if recordProblem.len > 0: return "assessment: " & recordProblem
  if observations.isNil or observations.kind != JArray:
    return "observations must be an array"
  var digests: seq[string] = @[]
  var claims: seq[tuple[spec, prop, subj: string]] = @[]
  for i in 0 ..< observations.len:
    let envelope = observations[i]
    let envProblem = observationEnvelopeProblem(envelope)
    if envProblem.len > 0:
      return "observations[" & $i & "]: " & envProblem
    let digest = safeStr(envelope, "observationDigest")
    let claim = envelope.getOrDefault("claim")
    let spec = safeStr(claim, "specIdentity")
    let prop = safeStr(claim, "propositionDigest")
    let subj = safeStr(claim, "subjectBindingDigest")
    var foundAt = -1
    for j in 0 ..< digests.len:
      if digests[j] == digest:
        foundAt = j
        break
    if foundAt >= 0:
      if claims[foundAt].spec != spec or claims[foundAt].prop != prop or
          claims[foundAt].subj != subj:
        return "observations[" & $i & "] duplicates a digest with a different claim"
    else:
      digests.add(digest)
      claims.add((spec: spec, prop: prop, subj: subj))
  let claim = assessment.getOrDefault("claim")
  let spec = safeStr(claim, "specIdentity")
  let prop = safeStr(claim, "propositionDigest")
  let subj = safeStr(claim, "subjectBindingDigest")
  let supporting = assessment.getOrDefault("supportingObservations")
  for axis, list in supporting.pairs:
    for item in list.items:
      let digest = item.getStr("")
      var foundAt = -1
      for j in 0 ..< digests.len:
        if digests[j] == digest:
          foundAt = j
          break
      if foundAt < 0:
        return "supportingObservations." & axis & " has an unresolved observation digest: " & digest
      if claims[foundAt].spec != spec or claims[foundAt].prop != prop or
          claims[foundAt].subj != subj:
        return "supportingObservations." & axis & " observation does not bind the assessment claim"
  ""

# --- Assessment record builder from axis observations ---
# Pure consumer-side constructor for axiom.assessment.v1 over validated axis
# observations and supporting observation digests. No gate, verdict, CLI
# surface, or authority is added.

func assessmentRecordFromAxes*(claim, supportingObservations,
    observedAxes: JsonNode): JsonNode {.raises: [].} =
  ## Build a structurally valid axiom.assessment.v1 record
  ## (observation_envelope_contract.md section 5.1) from a claim triple,
  ## supporting observation digest lists, and verifier-recomputed axis
  ## observations. Returns nil when the claim or supportingObservations object
  ## is malformed. Each of the three closed axes is emitted with
  ## capsuleAxisObservation semantics: a missing, malformed, or non-positive
  ## axis observation projects to UNKNOWN with empty evidence; otherwise the
  ## supplied status and evidence are copied. The projected status is FAIL when
  ## any axis is FAIL, PASS only when all three axes are PASS, and UNKNOWN
  ## otherwise. The result is re-validated with assessmentRecordProblem and nil
  ## is returned if it would be structurally invalid. This helper computes no
  ## axis observation itself and adds no verdict or authority.
  if assessClaimProblem(claim).len > 0:
    return nil
  if supportingObservations.isNil or
      supportingObservations.kind != JObject:
    return nil
  for key, _ in supportingObservations.pairs:
    if key notin CapsuleRequiredAxisOrder:
      return nil
  var supporting = newJObject()
  for axis in CapsuleRequiredAxisOrder:
    if not supportingObservations.hasKey(axis):
      return nil
    let list = supportingObservations.getOrDefault(axis)
    if list.isNil or list.kind != JArray:
      return nil
    for item in list.items:
      if item.isNil or item.kind != JString or
          not isCapsuleDigest(item.getStr("")):
        return nil
    supporting[axis] = list
  var axes = newJObject()
  var anyFail = false
  var allPass = true
  var axisCount = 0
  for axis in CapsuleRequiredAxisOrder:
    let obs = capsuleAxisObservation(observedAxes, axis)
    axes[axis] = obs
    axisCount.inc
    let st = safeStr(obs, "status")
    if st == "FAIL": anyFail = true
    if st != "PASS": allPass = false
  var overall = "UNKNOWN"
  if anyFail:
    overall = "FAIL"
  elif allPass and axisCount > 0:
    overall = "PASS"
  result = %*{
    "schemaVersion": AssessmentSchema,
    "claim": {
      "specIdentity": safeStr(claim, "specIdentity"),
      "propositionDigest": safeStr(claim, "propositionDigest"),
      "subjectBindingDigest": safeStr(claim, "subjectBindingDigest")
    },
    "supportingObservations": supporting,
    "axes": axes,
    "status": overall
  }
  if assessmentRecordProblem(result).len > 0:
    return nil

# --- Observation reproducibility comparison (contract sections 5.2 and 6) ---
# Pure projection and axis helper over validated axiom.observation.v1 records.
# No gate, verdict, CLI surface, or authority is added.

func observationClaimTripleEqual(a, b: JsonNode): bool {.raises: [].} =
  let ca = a.getOrDefault("claim")
  let cb = b.getOrDefault("claim")
  safeStr(ca, "specIdentity") == safeStr(cb, "specIdentity") and
    safeStr(ca, "propositionDigest") == safeStr(cb, "propositionDigest") and
    safeStr(ca, "subjectBindingDigest") == safeStr(cb, "subjectBindingDigest")

func observationReproducibilityProjection(envelope: JsonNode): JsonNode {.raises: [].} =
  ## Identity-bearing projection for reproducibility comparison (contract
  ## section 6): schemaVersion, kind, claim, input, toolchain, checker, raw
  ## kind-specific outcome, and skippedChecks. Excludes observationDigest,
  ## producer, outputDigest, unavailableReason, nonClaims, timestamps, run IDs,
  ## hostnames, and producer-local paths. Invalid envelopes return nil.
  if observationEnvelopeProblem(envelope).len > 0:
    return nil
  result = newJObject()
  for key in ["schemaVersion", "kind", "claim", "input", "toolchain", "checker",
      "outcome", "skippedChecks"]:
    result[key] = envelope.getOrDefault(key)

func observationReproducibilityDigest*(envelope: JsonNode): string {.raises: [].} =
  ## Canonical digest of the reproducibility projection; empty for an invalid
  ## envelope. Equality of this digest means the identity-bearing projections
  ## are equal.
  let projection = observationReproducibilityProjection(envelope)
  if projection.isNil:
    return ""
  "sha256:" & sha256Hex(canonicalJsonString(projection))

func reproducibilityAxisObservation*(first, second: JsonNode;
    firstRef, secondRef: string): JsonNode {.raises: [].} =
  ## Derive the reproducibility axis observation from two axiom.observation.v1
  ## records (contract sections 5.2 and 6). PASS requires two distinct
  ## fresh-process observed runs of the same claim with distinct sealed
  ## observation records and equal identity-bearing projection. Deterministic
  ## divergence is FAIL. Missing, invalid, unobserved, non-fresh, skipped,
  ## copied-record, or indistinct evidence is UNKNOWN and can never satisfy
  ## reproducibility; PASS never implies proofValidity.
  if first.isNil or second.isNil:
    return capsuleAxisEvidence("UNKNOWN", ["observation-missing"])
  if observationEnvelopeProblem(first).len > 0 or
      observationEnvelopeProblem(second).len > 0:
    return capsuleAxisEvidence("UNKNOWN", ["observation-invalid"])
  let firstOutcome = first.getOrDefault("outcome")
  let secondOutcome = second.getOrDefault("outcome")
  if not firstOutcome.getOrDefault("observed").getBool(false) or
      not secondOutcome.getOrDefault("observed").getBool(false):
    return capsuleAxisEvidence("UNKNOWN", ["observation-unobserved"])
  if safeStr(first.getOrDefault("producer"), "mode") != "fresh-process" or
      safeStr(second.getOrDefault("producer"), "mode") != "fresh-process":
    return capsuleAxisEvidence("UNKNOWN", ["fresh-process-required"])
  let firstSkipped = first.getOrDefault("skippedChecks")
  let secondSkipped = second.getOrDefault("skippedChecks")
  if firstSkipped.isNil or secondSkipped.isNil or
      firstSkipped.len > 0 or secondSkipped.len > 0:
    return capsuleAxisEvidence("UNKNOWN", ["mandatory-check-skipped"])
  if firstRef.len == 0 or secondRef.len == 0 or firstRef == secondRef:
    return capsuleAxisEvidence("UNKNOWN", ["observation-refs-not-distinct"])
  if not observationClaimTripleEqual(first, second):
    return capsuleAxisEvidence("UNKNOWN", ["claim-mismatch"])
  if safeStr(first, "observationDigest") ==
      safeStr(second, "observationDigest"):
    return capsuleAxisEvidence("UNKNOWN", ["observation-records-not-distinct"])
  let firstProjection = observationReproducibilityDigest(first)
  let secondProjection = observationReproducibilityDigest(second)
  if firstProjection.len == 0 or secondProjection.len == 0:
    return capsuleAxisEvidence("UNKNOWN", ["observation-invalid"])
  if firstProjection == secondProjection:
    capsuleAxisEvidence("PASS", ["fresh-runs-equal"])
  else:
    capsuleAxisEvidence("FAIL", ["deterministic-divergence"])

# --- Fresh-process reproducibility record producer ---
# Pure data-model producer and validator for axiom.reproducibility-record.v1
# (observation envelope contract section 6). It binds two sealed fresh-process
# observation envelopes with distinct capsule-relative evidence references and
# the derived reproducibility axis. No process execution, gate, verdict, CLI
# surface, or authority is added.

const
  ReproducibilityRecordSchema* = "axiom.reproducibility-record.v1"
  ReproducibilityRecordDomain = "axiom.reproducibility-record.v1"

func reproducibilityRecordDigest(record: JsonNode): string {.raises: [].} =
  ## Record digest: "sha256:" plus SHA-256 of
  ## "axiom.reproducibility-record.v1\n" followed by the canonical JSON of the
  ## record without recordDigest. Returns "" for a non-object.
  if record.isNil or record.kind != JObject:
    return ""
  var body = newJObject()
  for key, value in record.pairs:
    if key != "recordDigest":
      body[key] = value
  "sha256:" & sha256Hex(ReproducibilityRecordDomain & "\n" &
    canonicalJsonString(body))

func reproducibilityRunProblem(run: JsonNode; claim: JsonNode): string {.raises: [].} =
  if not capsuleExactKeys(run, ["evidenceRef", "observation",
      "projectionDigest"]):
    return "run must contain exactly evidenceRef, observation, projectionDigest"
  let refProblem = capsulePathProblem(safeStr(run, "evidenceRef"))
  if refProblem.len > 0:
    return "evidenceRef invalid: " & refProblem
  let observation = run.getOrDefault("observation")
  let observationProblem = observationEnvelopeProblem(observation)
  if observationProblem.len > 0:
    return "observation invalid: " & observationProblem
  if safeStr(observation.getOrDefault("producer"), "mode") != "fresh-process":
    return "observation producer mode must be fresh-process"
  let obsClaim = observation.getOrDefault("claim")
  if safeStr(obsClaim, "specIdentity") != safeStr(claim, "specIdentity") or
      safeStr(obsClaim, "propositionDigest") !=
        safeStr(claim, "propositionDigest") or
      safeStr(obsClaim, "subjectBindingDigest") !=
        safeStr(claim, "subjectBindingDigest"):
    return "observation claim does not bind the record claim"
  let expectedProjection = observationReproducibilityDigest(observation)
  if expectedProjection.len == 0 or
      safeStr(run, "projectionDigest") != expectedProjection:
    return "projectionDigest does not match the observation projection"
  ""

func reproducibilityRecordProblem*(record: JsonNode): string {.raises: [].} =
  ## Structural and semantic validator for axiom.reproducibility-record.v1.
  ## Requires the exact record fields, a valid claim triple, exactly two runs
  ## with distinct valid capsule-relative evidence references, sealed
  ## fresh-process observation envelopes bound to the record claim with
  ## distinct observation digests, matching projection digests, an axis equal
  ## to the recomputed reproducibility comparison, and a recomputing
  ## recordDigest. Returns "" only when the record is valid.
  if record.isNil or record.kind != JObject:
    return "reproducibility record is not a JSON object"
  if not capsuleExactKeys(record, ["schemaVersion", "recordDigest", "claim",
      "runs", "axis"]):
    return "record must contain exactly schemaVersion, recordDigest, claim, runs, axis"
  if safeStr(record, "schemaVersion") != ReproducibilityRecordSchema:
    return "schemaVersion must be " & ReproducibilityRecordSchema
  if not capsuleHasDigest(record, "recordDigest"):
    return "recordDigest must be a sha256 digest"
  let claim = record.getOrDefault("claim")
  let claimProblem = assessClaimProblem(claim)
  if claimProblem.len > 0:
    return claimProblem
  let runs = record.getOrDefault("runs")
  if runs.isNil or runs.kind != JArray or runs.len != 2:
    return "runs must be an array of exactly two entries"
  for i in 0 ..< 2:
    let runProblem = reproducibilityRunProblem(runs[i], claim)
    if runProblem.len > 0:
      return "runs[" & $i & "]: " & runProblem
  let firstRef = safeStr(runs[0], "evidenceRef")
  let secondRef = safeStr(runs[1], "evidenceRef")
  if firstRef == secondRef:
    return "runs evidenceRef must be distinct"
  let firstObs = runs[0].getOrDefault("observation")
  let secondObs = runs[1].getOrDefault("observation")
  if safeStr(firstObs, "observationDigest") ==
      safeStr(secondObs, "observationDigest"):
    return "runs observation records must be distinct"
  let expectedAxis = reproducibilityAxisObservation(firstObs, secondObs,
    firstRef, secondRef)
  let axis = record.getOrDefault("axis")
  if axis.isNil or axis.kind != JObject or axis != expectedAxis:
    return "axis does not match the recomputed reproducibility comparison"
  if reproducibilityRecordDigest(record) != safeStr(record, "recordDigest"):
    return "recordDigest does not recompute"
  ""

func reproducibilityRecordFrom*(first, second: JsonNode;
    firstRef, secondRef: string): JsonNode {.raises: [].} =
  ## Produce a sealed axiom.reproducibility-record.v1 record from two sealed
  ## fresh-process observation envelopes and distinct capsule-relative
  ## evidence references (observation envelope contract section 6). Both
  ## envelopes must be valid, declare producer mode fresh-process, bind the
  ## same claim triple, and be distinct observation records. The axis is
  ## derived by reproducibilityAxisObservation: PASS requires two observed
  ## fresh-process runs with equal identity-bearing projection, deterministic
  ## divergence is FAIL, and unobserved or skipped evidence stays UNKNOWN.
  ## Returns nil on any inadmissible pairing or when the assembled record
  ## fails reproducibilityRecordProblem. No process is run and no gate,
  ## verdict, CLI surface, or authority is added.
  if observationEnvelopeProblem(first).len > 0 or
      observationEnvelopeProblem(second).len > 0:
    return nil
  if safeStr(first.getOrDefault("producer"), "mode") != "fresh-process" or
      safeStr(second.getOrDefault("producer"), "mode") != "fresh-process":
    return nil
  if capsulePathProblem(firstRef).len > 0 or
      capsulePathProblem(secondRef).len > 0:
    return nil
  if firstRef == secondRef:
    return nil
  if not observationClaimTripleEqual(first, second):
    return nil
  if safeStr(first, "observationDigest") ==
      safeStr(second, "observationDigest"):
    return nil
  let firstProjection = observationReproducibilityDigest(first)
  let secondProjection = observationReproducibilityDigest(second)
  if firstProjection.len == 0 or secondProjection.len == 0:
    return nil
  let firstClaim = first.getOrDefault("claim")
  var runs = newJArray()
  runs.add(%*{
    "evidenceRef": firstRef,
    "observation": first,
    "projectionDigest": firstProjection
  })
  runs.add(%*{
    "evidenceRef": secondRef,
    "observation": second,
    "projectionDigest": secondProjection
  })
  result = %*{
    "schemaVersion": ReproducibilityRecordSchema,
    "recordDigest": "",
    "claim": {
      "specIdentity": safeStr(firstClaim, "specIdentity"),
      "propositionDigest": safeStr(firstClaim, "propositionDigest"),
      "subjectBindingDigest": safeStr(firstClaim, "subjectBindingDigest")
    },
    "runs": runs,
    "axis": reproducibilityAxisObservation(first, second, firstRef, secondRef)
  }
  result["recordDigest"] = %reproducibilityRecordDigest(result)
  if reproducibilityRecordProblem(result).len > 0:
    return nil

# --- Capsule projection from axiom.assessment.v1 (contract section 5.4) ---
# Pure projection into the existing capsule claim output wire. No gate,
# verdict, CLI surface, or authority is added.

func capsuleObservedAxesFromAssessment(assessment: JsonNode): JsonNode {.raises: [].} =
  ## Project a structurally valid axiom.assessment.v1 record into the
  ## observedAxes shape consumed by capsuleClaimAssessment. Invalid records
  ## project to an empty object so every required axis stays UNKNOWN.
  result = newJObject()
  if assessmentRecordProblem(assessment).len > 0:
    return
  let axes = assessment.getOrDefault("axes")
  if axes.isNil or axes.kind != JObject:
    return
  for key in CapsuleRequiredAxisOrder:
    let axis = axes.getOrDefault(key)
    if not axis.isNil and axis.kind == JObject:
      result[key] = axis

func capsuleClaimAssessmentFromAssessment*(claim, assessment: JsonNode;
    manifestBinding: JsonNode = nil;
    observations: JsonNode = nil): JsonNode {.raises: [].} =
  ## Project an axiom.assessment.v1 record into the existing capsule claim
  ## output shape (contract section 5.4). Invalid assessments, malformed
  ## claims, a mismatched claim proposition digest, or (when observations are
  ## supplied) any supporting-observation binding failure project empty
  ## observedAxes so required axes fail closed to UNKNOWN. The existing
  ## capsuleClaimAssessment helper recomputes the required-axis floor, model
  ## binding checks, and projected status; this helper adds no authority.
  if claim.isNil or claim.kind != JObject:
    return capsuleClaimAssessment(claim, newJObject(), manifestBinding)
  if assessmentRecordProblem(assessment).len > 0:
    return capsuleClaimAssessment(claim, newJObject(), manifestBinding)
  if not observations.isNil and
      assessmentObservationBindingsProblem(assessment, observations).len > 0:
    return capsuleClaimAssessment(claim, newJObject(), manifestBinding)
  let claimProp = claim.getOrDefault("proposition")
  let claimDigest =
    if not claimProp.isNil and claimProp.kind == JObject and
        capsuleHasDigest(claimProp, "digest"):
      claimProp.getOrDefault("digest").getStr("")
    else:
      ""
  let assessmentDigest = safeStr(assessment.getOrDefault("claim"), "propositionDigest")
  if claimDigest.len == 0 or assessmentDigest.len == 0 or
      claimDigest != assessmentDigest:
    return capsuleClaimAssessment(claim, newJObject(), manifestBinding)
  capsuleClaimAssessment(claim, capsuleObservedAxesFromAssessment(assessment),
    manifestBinding)

# --- Proof validity axis projection from Lean observation envelope ---
# Implements the lean_kernel leg of observation_envelope_contract.md sections 4
# and 5.2. Pure data-model projection: no producer, CLI, gate, or authority is
# added.

const LeanProofAllowlist = ["propext", "Classical.choice", "Quot.sound"]

func obsToolchainEntry(envelope: JsonNode; name: string): JsonNode {.raises: [].} =
  let toolchain = envelope.getOrDefault("toolchain")
  if toolchain.isNil or toolchain.kind != JArray:
    return nil
  for entry in toolchain.items:
    if not entry.isNil and entry.kind == JObject and
        safeStr(entry, "name") == name:
      return entry
  nil

func proofValidityAxisObservation*(envelope, manifest: JsonNode;
    expectedTheoremName: string = ""): JsonNode {.raises: [].} =
  ## Project one axiom.observation.v1 envelope into the proofValidity axis
  ## observation shape {status, evidence} (contract sections 4 and 5.2). PASS
  ## requires a valid observed plain-mode lean_kernel observation with
  ## kernelAcceptance, checkerReplay, matching claim/outcome proposition
  ## digests, a resolved theorem target, allowlisted axioms, and matching
  ## manifest lean/leanchecker version and binary SHA-256 pins. Hazard/target
  ## rejections, kernel rejection, checker replay failure, proposition or
  ## target mismatch, disallowed axioms, and pin mismatches are FAIL; missing,
  ## unobserved, checker-unavailable, incomplete, fresh-only, or missing-pin
  ## evidence is UNKNOWN. Solver and replay observations never receive
  ## proofValidity PASS.
  if envelope.isNil or observationEnvelopeProblem(envelope).len > 0:
    return capsuleAxisEvidence("UNKNOWN", ["observation-invalid"])
  if safeStr(envelope, "kind") != "lean_kernel":
    return capsuleAxisEvidence("UNKNOWN", ["not-lean-kernel"])
  let outcome = envelope.getOrDefault("outcome")
  if not outcome.getOrDefault("observed").getBool(false):
    return capsuleAxisEvidence("UNKNOWN", ["observation-unobserved"])
  var checkerUnavailable = false
  for item in envelope.getOrDefault("skippedChecks").items:
    let s = item.getStr("")
    if s.startsWith("lean-hazard:"):
      return capsuleAxisEvidence("FAIL", ["lean-hazard-rejected"])
    if s.startsWith("lean-target:"):
      return capsuleAxisEvidence("FAIL", ["theorem-target-rejected"])
    if s == "leanchecker:unavailable":
      checkerUnavailable = true
  if checkerUnavailable:
    return capsuleAxisEvidence("UNKNOWN", ["leanchecker-unavailable"])
  if not outcome.getOrDefault("kernelAccepted").getBool(false):
    return capsuleAxisEvidence("FAIL", ["kernel-rejected"])
  if not outcome.getOrDefault("checkerReplay").getBool(false):
    return capsuleAxisEvidence("FAIL", ["checker-replay-failed"])
  if safeStr(envelope.getOrDefault("checker"), "mode") != "plain":
    return capsuleAxisEvidence("UNKNOWN", ["plain-checker-replay-missing"])
  let claim = envelope.getOrDefault("claim")
  let claimProp = safeStr(claim, "propositionDigest")
  let outcomeProp = safeStr(outcome, "propositionDigest")
  if outcomeProp.len == 0:
    return capsuleAxisEvidence("UNKNOWN", ["proposition-digest-missing"])
  if outcomeProp != claimProp:
    return capsuleAxisEvidence("FAIL", ["proposition-digest-mismatch"])
  let theoremName = safeStr(outcome, "theoremName")
  if theoremName.len == 0:
    return capsuleAxisEvidence("UNKNOWN", ["theorem-target-missing"])
  if expectedTheoremName.len > 0 and theoremName != expectedTheoremName:
    return capsuleAxisEvidence("FAIL", ["theorem-target-mismatch"])
  for item in outcome.getOrDefault("axiomSet").items:
    if item.getStr("") notin LeanProofAllowlist:
      return capsuleAxisEvidence("FAIL", ["axiom-not-allowlisted"])
  if manifest.isNil or manifest.kind != JObject:
    return capsuleAxisEvidence("UNKNOWN", ["toolchain-pin-missing"])
  let toolchainIdentity = manifest.getOrDefault("toolchainIdentity")
  if toolchainIdentity.isNil or toolchainIdentity.kind != JArray:
    return capsuleAxisEvidence("UNKNOWN", ["toolchain-pin-missing"])
  let leanPin = capsuleToolchainPinEntry(manifest, "lean")
  if leanPin.state == "missing":
    return capsuleAxisEvidence("UNKNOWN", ["toolchain-pin-missing"])
  if leanPin.state != "ok" or not capsuleHasDigest(leanPin.entry, "binarySha256"):
    return capsuleAxisEvidence("FAIL", ["toolchain-pin-malformed"])
  let checkerPin = capsuleToolchainPinEntry(manifest, "leanchecker")
  if checkerPin.state == "missing":
    return capsuleAxisEvidence("UNKNOWN", ["toolchain-pin-missing"])
  if checkerPin.state != "ok" or
      not capsuleHasDigest(checkerPin.entry, "binarySha256"):
    return capsuleAxisEvidence("FAIL", ["toolchain-pin-malformed"])
  let leanEntry = obsToolchainEntry(envelope, "lean")
  let checkerEntry = obsToolchainEntry(envelope, "leanchecker")
  if leanEntry.isNil or checkerEntry.isNil:
    return capsuleAxisEvidence("FAIL", ["observation-invalid"])
  if safeStr(leanEntry, "version") != safeStr(leanPin.entry, "version"):
    return capsuleAxisEvidence("FAIL", ["lean-version-mismatch"])
  if safeStr(leanEntry, "binarySha256") != safeStr(leanPin.entry, "binarySha256"):
    return capsuleAxisEvidence("FAIL", ["lean-binary-mismatch"])
  if safeStr(checkerEntry, "version") != safeStr(checkerPin.entry, "version"):
    return capsuleAxisEvidence("FAIL", ["checker-version-mismatch"])
  if safeStr(checkerEntry, "binarySha256") != safeStr(checkerPin.entry, "binarySha256"):
    return capsuleAxisEvidence("FAIL", ["checker-digest-mismatch"])
  capsuleAxisEvidence("PASS",
    ["kernel-accept", "leanchecker-plain", "axioms-observation"])

# --- Replay witness observation binding and replay-unsupported recording ---
# Implements the replay_witness negative-evidence binding legs of
# observation_envelope_contract.md sections 3.2, 7.2, and 7.3. Pure data-model
# validation only: no gate, verdict, CLI surface, or authority is added.

const ReplayUnsupportedTokens = [
  "no-adapter", "unsupported-call-shape", "unsupported-type",
  "unsupported-toolchain", "fixture-missing", "subject-unavailable",
  "model-incomplete"]

type ReplayWitnessLineValue = object
  found, duplicate: bool
  value: string

func replayWitnessLineValue(payload: seq[string]; key: string): ReplayWitnessLineValue {.raises: [].} =
  ## Exact-key extraction from `key=value` witness payload lines; duplicates
  ## are reported instead of silently taking one.
  for line in payload:
    let eq = line.find('=')
    if eq <= 0:
      continue
    if line[0 ..< eq] == key:
      if result.found:
        result.duplicate = true
      else:
        result.found = true
        result.value = line[eq + 1 .. ^1]

func replayWitnessBindingProblem*(envelope: JsonNode;
    witnessPayload: seq[string]): string {.raises: [].} =
  ## Bind an observed replay_witness observation envelope to the referenced
  ## axiom.proposition-disproved.v1 witness payload (contract sections 3.2,
  ## 5.2, and 7.3). Returns "" only when the envelope is a structurally valid
  ## replay_witness record whose observed replay result is agreed, the payload
  ## passes the shared witness validator, and outcome.witnessDigest,
  ## outcome.replayEnvDigest, outcome.stubStatus, and outcome.assumptionStatus
  ## bind the payload bytes. No verdict or authority is added.
  if envelope.isNil or observationEnvelopeProblem(envelope).len > 0:
    return "replay observation is invalid"
  if safeStr(envelope, "kind") != "replay_witness":
    return "replay observation kind must be replay_witness"
  let outcome = envelope.getOrDefault("outcome")
  if not outcome.getOrDefault("observed").getBool(false):
    return "replay observation is not observed"
  if safeStr(outcome, "replayResult") != "agreed":
    return "replay observation did not agree"
  if witnessPayload.len == 0:
    return "replay witness payload is missing"
  let payloadProblem = propositionDisprovedPayloadProblem(witnessPayload)
  if payloadProblem.len > 0:
    return "replay witness payload is invalid: " & payloadProblem
  let expectedWitnessDigest = "sha256:" & sha256Hex(witnessPayload.join("\n"))
  if safeStr(outcome, "witnessDigest") != expectedWitnessDigest:
    return "outcome.witnessDigest does not bind the replay witness payload"
  let envLine = replayWitnessLineValue(witnessPayload, "replay.envDigest")
  if not envLine.found or envLine.duplicate or
      not capsuleIsLowerHex64(envLine.value):
    return "replay witness env digest line is missing or malformed"
  if safeStr(outcome, "replayEnvDigest") != "sha256:" & envLine.value:
    return "outcome.replayEnvDigest does not bind the replay environment"
  for pair in [("replay.stubStatus", "stubStatus"),
               ("replay.assumptionStatus", "assumptionStatus")]:
    let line = replayWitnessLineValue(witnessPayload, pair[0])
    if not line.found or line.duplicate or line.value.len == 0:
      return "replay witness " & pair[0] & " line is missing or malformed"
    if safeStr(outcome, pair[1]) != line.value:
      return "outcome." & pair[1] & " does not bind the replay witness payload"
  ""

func replayUnsupportedRecordingProblem(envelope: JsonNode): string {.raises: [].} =
  ## Validate an explicit replay-unsupported observation (contract sections
  ## 3.2, 7.2, and 7.3). Returns "" only when the envelope is a structurally
  ## valid unobserved replay_witness record whose replayResult is unavailable,
  ## unsupportedReason is one of the closed tokens, skippedChecks carries the
  ## matching replay:<reason> marker, and witnessDigest/replayEnvDigest are
  ## empty. This records an unavailable replay; it never confirms DISPROVED.
  let envProblem = observationEnvelopeProblem(envelope)
  if envProblem.len > 0:
    return "replay observation is invalid: " & envProblem
  if safeStr(envelope, "kind") != "replay_witness":
    return "replay observation kind must be replay_witness"
  let outcome = envelope.getOrDefault("outcome")
  if outcome.getOrDefault("observed").getBool(false):
    return "replay-unsupported record must be unobserved"
  if safeStr(outcome, "replayResult") != "unavailable":
    return "replay-unsupported record must record replayResult unavailable"
  let reason = safeStr(outcome, "unsupportedReason")
  if reason.len == 0 or reason notin ReplayUnsupportedTokens:
    return "replay-unsupported record must carry a closed unsupportedReason"
  if safeStr(outcome, "witnessDigest").len > 0 or
      safeStr(outcome, "replayEnvDigest").len > 0:
    return "replay-unsupported record must not claim witness or environment digests"
  var foundMarker = false
  for item in envelope.getOrDefault("skippedChecks").items:
    if item.isNil or item.kind != JString:
      continue
    if item.getStr("") == "replay:" & reason:
      foundMarker = true
  if not foundMarker:
    return "replay-unsupported record must carry skippedChecks replay:<reason>"
  ""

func disprovedReplayObservationProblem*(envelope: JsonNode;
    witnessPayload: seq[string] = @[]): string {.raises: [].} =
  ## Structural negative-result evidence rule (contract section 7.3). A
  ## DISPROVED/clDisproved result must carry either an observed replay-agreed
  ## replay_witness observation bound to its replayable witness payload (empty
  ## return from this helper) or an explicit replay-unsupported observation
  ## with a closed reason and matching replay skip marker (also empty). Missing,
  ## invalid, disagreed, or silent records return a non-empty reason and are
  ## never confirmation. An empty return for an unobserved record records
  ## replay-unsupported only; it confirms nothing.
  if envelope.isNil or observationEnvelopeProblem(envelope).len > 0:
    return "disproved result requires a valid replay_witness observation"
  if safeStr(envelope, "kind") != "replay_witness":
    return "disproved result requires a replay_witness observation"
  let outcome = envelope.getOrDefault("outcome")
  if outcome.getOrDefault("observed").getBool(false):
    return replayWitnessBindingProblem(envelope, witnessPayload)
  replayUnsupportedRecordingProblem(envelope)

func replayUnsupportedObservation*(claim, input, toolchain: JsonNode;
    unsupportedReason: string): JsonNode {.raises: [].} =
  ## Build a sealed unobserved replay_witness observation envelope recording
  ## that replay was unavailable for a closed reason (observation envelope
  ## contract sections 3.1, 3.2, 7.2, and 7.3). The envelope binds the supplied
  ## claim, input, and single-entry toolchain (the entry name becomes the
  ## fresh-mode checker name), carries the closed unsupportedReason, the
  ## matching replay:<reason> skippedChecks marker, an empty outputDigest, and
  ## the fixed unsupported-kind unavailableReason. Returns nil when the reason
  ## is not a closed replay token or when the parts do not form a structurally
  ## valid envelope. This records replay-unsupported only; it confirms nothing
  ## and adds no verdict, gate, or authority.
  if unsupportedReason notin ReplayUnsupportedTokens:
    return nil
  if claim.isNil or claim.kind != JObject:
    return nil
  if input.isNil or input.kind != JObject:
    return nil
  if toolchain.isNil or toolchain.kind != JArray or toolchain.len != 1:
    return nil
  if toolchain[0].isNil or toolchain[0].kind != JObject:
    return nil
  let checkerName = safeStr(toolchain[0], "name")
  if checkerName.len == 0:
    return nil
  result = %*{
    "schemaVersion": ObservationEnvelopeSchema,
    "observationDigest": "",
    "kind": "replay_witness",
    "producer": {
      "name": "axiom-replay-adapter",
      "capability": "replay-witness",
      "mode": "fresh-process"
    },
    "claim": claim,
    "input": input,
    "toolchain": toolchain,
    "checker": {"name": checkerName, "mode": "fresh"},
    "outcome": {
      "observed": false,
      "replayResult": "unavailable",
      "witnessDigest": "",
      "replayEnvDigest": "",
      "stubStatus": "none",
      "assumptionStatus": "none",
      "unsupportedReason": unsupportedReason
    },
    "outputDigest": "",
    "skippedChecks": ["replay:" & unsupportedReason],
    "unavailableReason": "unsupported-kind",
    "nonClaims": ["observation-is-not-assessment",
                  "producer-identity-is-not-authority"]
  }
  result["observationDigest"] = %observationEnvelopeDigest(result)
  if observationEnvelopeProblem(result).len > 0:
    return nil

func replayWitnessObservation*(claim, input, toolchain: JsonNode;
    witnessPayload: seq[string]): JsonNode {.raises: [].} =
  ## Build a sealed observed replay_witness observation envelope from a replay
  ## witness payload (observation envelope contract sections 3.1, 3.2, and 7.3;
  ## witness schema axiom.proposition-disproved.v1). The payload must pass the
  ## shared witness validator; the envelope binds its digest, replay
  ## environment digest, stub and assumption status, and output digest. Returns
  ## nil when the payload or parts are inadmissible. This projects an existing
  ## replay-agreed record into the observation wire; it performs no replay and
  ## adds no verdict, gate, or authority.
  if claim.isNil or claim.kind != JObject:
    return nil
  if input.isNil or input.kind != JObject:
    return nil
  if toolchain.isNil or toolchain.kind != JArray or toolchain.len != 1:
    return nil
  if toolchain[0].isNil or toolchain[0].kind != JObject:
    return nil
  let checkerName = safeStr(toolchain[0], "name")
  if checkerName.len == 0:
    return nil
  if witnessPayload.len == 0:
    return nil
  if propositionDisprovedPayloadProblem(witnessPayload).len > 0:
    return nil
  let envLine = replayWitnessLineValue(witnessPayload, "replay.envDigest")
  if not envLine.found or envLine.duplicate or
      not capsuleIsLowerHex64(envLine.value):
    return nil
  let stubLine = replayWitnessLineValue(witnessPayload, "replay.stubStatus")
  let assumptionLine = replayWitnessLineValue(
    witnessPayload, "replay.assumptionStatus")
  if not stubLine.found or stubLine.duplicate or stubLine.value.len == 0:
    return nil
  if not assumptionLine.found or assumptionLine.duplicate or
      assumptionLine.value.len == 0:
    return nil
  let outputLine = replayWitnessLineValue(witnessPayload, "replay.outputDigest")
  if not outputLine.found or outputLine.duplicate or
      not capsuleIsLowerHex64(outputLine.value):
    return nil
  result = %*{
    "schemaVersion": ObservationEnvelopeSchema,
    "observationDigest": "",
    "kind": "replay_witness",
    "producer": {
      "name": "axiom-replay-adapter",
      "capability": "replay-witness",
      "mode": "fresh-process"
    },
    "claim": claim,
    "input": input,
    "toolchain": toolchain,
    "checker": {"name": checkerName, "mode": "fresh"},
    "outcome": {
      "observed": true,
      "replayResult": "agreed",
      "witnessDigest": "sha256:" & sha256Hex(witnessPayload.join("\n")),
      "replayEnvDigest": "sha256:" & envLine.value,
      "stubStatus": stubLine.value,
      "assumptionStatus": assumptionLine.value,
      "unsupportedReason": ""
    },
    "outputDigest": "sha256:" & outputLine.value,
    "skippedChecks": [],
    "unavailableReason": "",
    "nonClaims": ["observation-is-not-assessment",
                  "producer-identity-is-not-authority"]
  }
  result["observationDigest"] = %observationEnvelopeDigest(result)
  if observationEnvelopeProblem(result).len > 0:
    return nil

# --- Replay lane observation producer ---
# Pure language-neutral bridge from a replay lane attempt result to the
# replay_witness observation envelope (observation envelope contract sections
# 3.1, 3.2, and 7.3; ADR-0102). No replay execution, gate, verdict, CLI
# surface, or authority is added.

func replayUnsupportedReason(diagnostics: string): string {.raises: [].} =
  ## Deterministically classify a replay lane diagnostic string into the
  ## closed replay-unsupported taxonomy of observation envelope contract
  ## section 7.3. Returns "" for an empty diagnostic, a disagreed replay
  ## (rvDisagree), or any diagnostic outside the closed mapping, so an
  ## unrecognized failure is never mislabeled as unsupported.
  if diagnostics.len == 0:
    return ""
  if diagnostics.startsWith("rvDisagree:"):
    return ""
  if "model does not bind" in diagnostics or
      "has no model binding" in diagnostics or
      "input/param arity mismatch" in diagnostics:
    return "model-incomplete"
  if "d2-agent replay needs exactly one value parameter" in diagnostics or
      "d2-agent claim shape is not" in diagnostics or
      "harness compile failed" in diagnostics or
      "call sequence witness is not replayable" in diagnostics:
    return "unsupported-call-shape"
  if "input literal unparsable" in diagnostics or
      "observed result unparsable" in diagnostics or
      "property not concretely evaluable" in diagnostics or
      "cannot render harness" in diagnostics:
    return "unsupported-type"
  if "not found on PATH" in diagnostics or
      "not found (pinned Rust toolchain required)" in diagnostics or
      "declared toolchain pin" in diagnostics or
      "measured toolchain channel" in diagnostics:
    return "unsupported-toolchain"
  if "harness output missing" in diagnostics or
      "subject dep resolution failed" in diagnostics or
      "entry is not a directory" in diagnostics:
    return "fixture-missing"
  if "subject module not found" in diagnostics or
      "subject module unreadable" in diagnostics or
      "subject source not found" in diagnostics or
      "subject source unreadable" in diagnostics or
      "subject repo root not discoverable" in diagnostics or
      "subject git identity unavailable" in diagnostics or
      "subject tree drifted during replay" in diagnostics or
      "replay build invocation mismatch" in diagnostics:
    return "subject-unavailable"
  ""

func replayLaneObservation*(claim, input, toolchain: JsonNode; agreed: bool;
    witnessPayload: seq[string]; diagnostics: string): JsonNode {.raises: [].} =
  ## Build the producer-side replay_witness observation envelope for one
  ## replay lane attempt result. An agreed attempt must carry no diagnostics
  ## and is projected through replayWitnessObservation (the payload-bound
  ## observed replay-agreed record). A non-agreed attempt must carry no
  ## witness payload; its diagnostics are classified into the closed
  ## replay-unsupported taxonomy and the explicit unobserved record is built
  ## through replayUnsupportedObservation. Disagreed attempts, empty or
  ## unclassified diagnostics, and inconsistent attempt inputs return nil
  ## (fail-closed); no verdict, gate, or authority is added.
  if agreed:
    if diagnostics.len > 0:
      return nil
    return replayWitnessObservation(claim, input, toolchain, witnessPayload)
  if witnessPayload.len > 0:
    return nil
  let reason = replayUnsupportedReason(diagnostics)
  if reason.len == 0:
    return nil
  replayUnsupportedObservation(claim, input, toolchain, reason)

# --- Lean observation envelope producer ---
# Pure data-model projection from an existing fresh LeanObservation into the
# producer-side axiom.observation.v1 lean_kernel envelope (contract sections 3
# and 4). No process execution, gate, verdict, CLI surface, or authority is
# added.

func leanObservationEnvelope*(o: LeanObservation; leanSource: string;
    claim, toolchain: JsonNode; propositionDigest: string = "";
    evidenceRef: string = ""): JsonNode {.raises: [].} =
  ## Project a fresh LeanObservation into a sealed producer-side
  ## axiom.observation.v1 lean_kernel envelope (observation envelope contract
  ## sections 3 and 4). The caller supplies the claim triple object and the
  ## measured toolchain array (exact entries {name, version, binarySha256,
  ## publicSource}); the measured checker SHA-256 and Lean version recorded in
  ## the observation's toolchainIdentity must agree with those entries. The
  ## optional propositionDigest is the measured digest of the exact
  ## proposition/type text bound to the declared theorem; empty records an
  ## incomplete observation that consumers cannot use for proofValidity PASS.
  ## The optional evidenceRef is a capsule-relative inventory path. Returns
  ## nil when the source digest, toolchain, claim, proposition digest, or
  ## evidence path is inadmissible, or when the assembled envelope would fail
  ## observationEnvelopeProblem. No verdict or authority is added.
  if leanSource.len == 0:
    return nil
  if not capsuleIsLowerHex64(o.leanSourceDigest) or
      o.leanSourceDigest != sha256Hex(leanSource):
    return nil
  if obsClaimProblem(claim).len > 0:
    return nil
  if propositionDigest.len > 0 and not isCapsuleDigest(propositionDigest):
    return nil
  if evidenceRef.len > 0 and capsulePathProblem(evidenceRef).len > 0:
    return nil
  if obsToolchainProblem(toolchain).len > 0:
    return nil
  var leanEntry: JsonNode = nil
  var checkerEntry: JsonNode = nil
  for entry in toolchain.items:
    if safeStr(entry, "name") == "lean":
      leanEntry = entry
    elif safeStr(entry, "name") == "leanchecker":
      checkerEntry = entry
  if leanEntry.isNil or checkerEntry.isNil:
    return nil
  if o.observed or o.toolchainIdentity.len > 0:
    let observedToolchain =
      parseCapsuleLeanToolchainIdentity(o.toolchainIdentity)
    if not observedToolchain.valid:
      return nil
    if not capsuleContainsVersionToken(observedToolchain.leanVersion,
        safeStr(leanEntry, "version")):
      return nil
    if observedToolchain.checkerSha256.len > 0 and
        safeStr(checkerEntry, "binarySha256") !=
          "sha256:" & observedToolchain.checkerSha256:
      return nil
  for skipped in o.skippedChecks:
    if skipped.len == 0:
      return nil
  if o.observed:
    if o.theoremName.len == 0:
      return nil
    if o.axiomSet != normalizeAxiomSet(o.axiomSet):
      return nil
    if not capsuleIsLowerHex64(o.outputDigest):
      return nil
  else:
    if o.theoremName.len > 0 or o.axiomSet.len > 0:
      return nil
    if o.outputDigest.len > 0 and not capsuleIsLowerHex64(o.outputDigest):
      return nil
  let unavailableReason =
    if o.observed:
      ""
    elif o.verdict == krTimeout:
      "timeout"
    elif o.verdict == krMissingInput:
      (if o.skippedChecks.len > 0: "unsupported-kind" else: "input-missing")
    elif o.verdict == krInternalError:
      "internal-error"
    elif o.verdict == krCompileError:
      "unsupported-kind"
    else:
      "internal-error"
  let checkerReplay = o.observed and o.verdict == krPassed and
    leanCheckerUnavailableMarker notin o.skippedChecks
  var axiomSetJson = newJArray()
  if o.observed:
    for name in o.axiomSet:
      axiomSetJson.add(%name)
  var skippedJson = newJArray()
  for skipped in o.skippedChecks:
    skippedJson.add(%skipped)
  var inputJson = %*{
    "inputKind": "lean_source",
    "checkerInputDigest": "sha256:" & o.leanSourceDigest
  }
  if evidenceRef.len > 0:
    inputJson["evidenceRef"] = %evidenceRef
  if o.observed and explicitAxiomPrintTarget(leanSource).len == 0:
    let probeSource = leanSource & "\n#print axioms " & o.theoremName & "\n"
    let probeDigest = "sha256:" & sha256Hex(probeSource)
    if probeDigest != "sha256:" & o.leanSourceDigest:
      inputJson["probeInputDigest"] = %probeDigest
  let outcomePropDigest =
    if o.observed: propositionDigest else: ""
  let outputDigest =
    if o.observed: "sha256:" & o.outputDigest
    elif o.outputDigest.len > 0: "sha256:" & o.outputDigest
    else: ""
  result = %*{
    "schemaVersion": ObservationEnvelopeSchema,
    "observationDigest": "",
    "kind": "lean_kernel",
    "producer": {
      "name": "axiom-kernel-reexecution",
      "capability": "lean-kernel-replay",
      "mode": "fresh-process"
    },
    "claim": claim,
    "input": inputJson,
    "toolchain": toolchain,
    "checker": {"name": "leanchecker", "mode": "plain"},
    "outcome": {
      "observed": o.observed,
      "kernelAccepted": o.observed,
      "theoremName": (if o.observed: o.theoremName else: ""),
      "propositionDigest": outcomePropDigest,
      "axiomSet": axiomSetJson,
      "checkerReplay": checkerReplay
    },
    "outputDigest": outputDigest,
    "skippedChecks": skippedJson,
    "unavailableReason": unavailableReason,
    "nonClaims": ["observation-is-not-assessment",
                  "producer-identity-is-not-authority"]
  }
  result["observationDigest"] = %observationEnvelopeDigest(result)
  if observationEnvelopeProblem(result).len > 0:
    return nil

# --- Solver query observation envelope producer ---
# Pure data-model projection from an existing fresh Z3Observation into the
# producer-side axiom.observation.v1 solver_query envelope (contract sections
# 3 and 4). No process execution, gate, verdict, CLI surface, or authority is
# added.

const SolverQueryRawAnswers = ["sat", "unsat", "unknown", "error"]

func solverObservationEnvelope*(o: Z3Observation; smtlib2Query: string;
    claim, toolchain: JsonNode; queryForm, rawSolverAnswer: string;
    evidenceRef: string = ""): JsonNode {.raises: [].} =
  ## Project a fresh Z3Observation into a sealed producer-side
  ## axiom.observation.v1 solver_query envelope (observation envelope contract
  ## sections 3 and 4). The queryForm ("query-error" or "check-sat") and
  ## rawSolverAnswer ("sat", "unsat", "unknown", "error") are measured facts
  ## supplied by the caller; the answer is never interpreted into a global
  ## polarity here. The checker input digest binds the exact smtlib2 query
  ## bytes and must equal the observation queryDigest; the toolchain array
  ## must contain the z3 entry whose binarySha256 equals the measured
  ## observation binaryDigest. Observed runs require a non-empty query digest
  ## and output digest; unobserved runs carry a closed unavailableReason and
  ## never claim a decision. Returns nil on any inadmissible input or when the
  ## assembled envelope would fail observationEnvelopeProblem. No verdict,
  ## gate, or authority is added.
  if o.observed and smtlib2Query.len == 0:
    return nil
  if smtlib2Query.len == 0 and o.queryDigest.len == 0:
    return nil
  if o.queryDigest.len > 0:
    if not capsuleIsLowerHex64(o.queryDigest):
      return nil
    if smtlib2Query.len > 0 and sha256Hex(smtlib2Query) != o.queryDigest:
      return nil
  if obsClaimProblem(claim).len > 0:
    return nil
  if evidenceRef.len > 0 and capsulePathProblem(evidenceRef).len > 0:
    return nil
  if queryForm notin ["query-error", "check-sat"]:
    return nil
  if rawSolverAnswer notin SolverQueryRawAnswers:
    return nil
  if o.binaryDigest.len > 0 and not capsuleIsLowerHex64(o.binaryDigest):
    return nil
  if o.outputDigest.len > 0 and not capsuleIsLowerHex64(o.outputDigest):
    return nil
  if o.observed and o.binaryDigest.len == 0:
    return nil
  if o.observed and (o.queryDigest.len == 0 or o.outputDigest.len == 0):
    return nil
  if obsToolchainProblem(toolchain).len > 0:
    return nil
  var z3Entry: JsonNode = nil
  for entry in toolchain.items:
    if safeStr(entry, "name") == "z3":
      z3Entry = entry
  if z3Entry.isNil:
    return nil
  if o.binaryDigest.len > 0 and
      safeStr(z3Entry, "binarySha256") != "sha256:" & o.binaryDigest:
    return nil
  if o.observed:
    if rawSolverAnswer == "error":
      return nil
  else:
    if rawSolverAnswer notin ["unknown", "error"]:
      return nil
  let unavailableReason =
    if o.observed:
      ""
    elif o.verdict == krTimeout:
      "timeout"
    elif o.verdict == krMissingInput:
      "input-missing"
    elif o.verdict == krInternalError:
      "internal-error"
    elif o.verdict == krZ3Error or o.verdict == krZ3Mismatch:
      "checker-unavailable"
    else:
      "internal-error"
  let queryDigest = if o.queryDigest.len > 0: "sha256:" & o.queryDigest else: ""
  let outputDigest = if o.outputDigest.len > 0: "sha256:" & o.outputDigest else: ""
  var inputJson = %*{
    "inputKind": "smtlib2_query",
    "checkerInputDigest": (if queryDigest.len > 0: queryDigest
                           else: "sha256:" & sha256Hex(smtlib2Query))
  }
  if evidenceRef.len > 0:
    inputJson["evidenceRef"] = %evidenceRef
  result = %*{
    "schemaVersion": ObservationEnvelopeSchema,
    "observationDigest": "",
    "kind": "solver_query",
    "producer": {
      "name": "axiom-z3-query",
      "capability": "solver-query",
      "mode": "fresh-process"
    },
    "claim": claim,
    "input": inputJson,
    "toolchain": toolchain,
    "checker": {"name": "z3", "mode": "solver"},
    "outcome": {
      "observed": o.observed,
      "queryForm": queryForm,
      "rawSolverAnswer": rawSolverAnswer,
      "queryDigest": queryDigest
    },
    "outputDigest": outputDigest,
    "skippedChecks": [],
    "unavailableReason": unavailableReason,
    "nonClaims": ["observation-is-not-assessment",
                  "producer-identity-is-not-authority"]
  }
  result["observationDigest"] = %observationEnvelopeDigest(result)
  if observationEnvelopeProblem(result).len > 0:
    return nil

# --- Provenance authenticity axis projection from an external anchor ---
# Implements the pure consumer-side anchor comparison leg of the evidence
# capsule contract sections 2.3, 5.1, and 5.2 and the observation envelope
# contract section 5.2. The caller resolves the anchor externally (GitHub API
# or a pinned policy); these helpers only validate the record shape, compare
# the capsule's anchor claim and repository/subject binding, and project the
# provenanceAuthenticity axis observation. No network call, gate, verdict, or
# authority is added.

const
  ProvenanceAnchorSchema* = "axiom.external-anchor.v1"

func provAnchorNonEmptyStr(node: JsonNode; key: string): bool {.raises: [].} =
  if node.isNil or node.kind != JObject or not node.hasKey(key):
    return false
  let value = node.getOrDefault(key)
  not value.isNil and value.kind == JString and value.getStr("").len > 0

func provAnchorPositiveInt(node: JsonNode; key: string): bool {.raises: [].} =
  if node.isNil or node.kind != JObject or not node.hasKey(key):
    return false
  let value = node.getOrDefault(key)
  not value.isNil and value.kind == JInt and value.getBiggestInt() > 0

func provAnchorLowerHex(s: string; n: int): bool {.raises: [].} =
  if s.len != n:
    return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f'}:
      return false
  true

func provAnchorOid(node: JsonNode; key: string): bool {.raises: [].} =
  if node.isNil or node.kind != JObject or not node.hasKey(key):
    return false
  let value = node.getOrDefault(key)
  not value.isNil and value.kind == JString and
    provAnchorLowerHex(value.getStr(""), 40)

func provAnchorArtifactDigest(node: JsonNode): bool {.raises: [].} =
  if node.isNil or node.kind != JObject or not node.hasKey("digest"):
    return false
  let value = node.getOrDefault("digest")
  if value.isNil or value.kind != JString:
    return false
  let raw = value.getStr("")
  if raw.startsWith("sha256:"):
    return isCapsuleDigest(raw) and capsuleIsLowerHex64(raw["sha256:".len .. ^1])
  capsuleIsLowerHex64(raw)

func provenanceAnchorProblem*(anchor: JsonNode): string {.raises: [].} =
  ## Structural validator for an externally resolved anchor record
  ## (contract sections 2.3 and 5.1): exact fields repository{id, fullName},
  ## run{id, attempt, path, headSha, referencedWorkflows[]}, artifact{id,
  ## digest, expired}, mergeIdentity{sha, parent1, parent2, tree}, and
  ## jobs{mintPrepare, mintPublish}. The record is caller-supplied external
  ## evidence; this validator adds no authority.
  if anchor.isNil or anchor.kind != JObject:
    return "anchor is not a JSON object"
  if not obsExactKeys(anchor, ["schemaVersion", "repository", "run", "artifact",
      "mergeIdentity", "jobs"]):
    return "anchor must contain exactly schemaVersion, repository, run, artifact, mergeIdentity, jobs"
  if safeStr(anchor, "schemaVersion") != ProvenanceAnchorSchema:
    return "anchor.schemaVersion must be " & ProvenanceAnchorSchema
  let repository = anchor.getOrDefault("repository")
  if not obsExactKeys(repository, ["id", "fullName"]):
    return "anchor.repository must contain exactly id, fullName"
  if not provAnchorPositiveInt(repository, "id"):
    return "anchor.repository.id must be a positive integer"
  if not provAnchorNonEmptyStr(repository, "fullName"):
    return "anchor.repository.fullName must be a non-empty string"
  let run = anchor.getOrDefault("run")
  if not obsExactKeys(run, ["id", "attempt", "path", "headSha",
      "referencedWorkflows"]):
    return "anchor.run must contain exactly id, attempt, path, headSha, referencedWorkflows"
  for key in ["id", "attempt"]:
    if not provAnchorPositiveInt(run, key):
      return "anchor.run." & key & " must be a positive integer"
  if not provAnchorNonEmptyStr(run, "path"):
    return "anchor.run.path must be a non-empty string"
  if not provAnchorOid(run, "headSha"):
    return "anchor.run.headSha must be 40 lowercase hex"
  let workflows = run.getOrDefault("referencedWorkflows")
  if workflows.isNil or workflows.kind != JArray:
    return "anchor.run.referencedWorkflows must be an array"
  for i in 0 ..< workflows.len:
    let wf = workflows[i]
    if not obsExactKeys(wf, ["path", "sha"]):
      return "anchor.run.referencedWorkflows[" & $i & "] must contain exactly path, sha"
    if not provAnchorNonEmptyStr(wf, "path") or not provAnchorOid(wf, "sha"):
      return "anchor.run.referencedWorkflows[" & $i & "] has invalid path or sha"
  let artifact = anchor.getOrDefault("artifact")
  if not obsExactKeys(artifact, ["id", "digest", "expired"]):
    return "anchor.artifact must contain exactly id, digest, expired"
  if not provAnchorPositiveInt(artifact, "id"):
    return "anchor.artifact.id must be a positive integer"
  if not provAnchorArtifactDigest(artifact):
    return "anchor.artifact.digest must be a sha256 digest"
  let expired = artifact.getOrDefault("expired")
  if expired.isNil or expired.kind != JBool:
    return "anchor.artifact.expired must be a boolean"
  let mergeIdentity = anchor.getOrDefault("mergeIdentity")
  if not obsExactKeys(mergeIdentity, ["sha", "parent1", "parent2", "tree"]):
    return "anchor.mergeIdentity must contain exactly sha, parent1, parent2, tree"
  for key in ["sha", "parent1", "parent2"]:
    if not provAnchorOid(mergeIdentity, key):
      return "anchor.mergeIdentity." & key & " must be 40 lowercase hex"
  let tree = mergeIdentity.getOrDefault("tree")
  if tree.isNil or tree.kind != JString or not provAnchorLowerHex(tree.getStr(""), 40):
    return "anchor.mergeIdentity.tree must be 40 lowercase hex"
  let jobs = anchor.getOrDefault("jobs")
  if not obsExactKeys(jobs, ["mintPrepare", "mintPublish"]):
    return "anchor.jobs must contain exactly mintPrepare, mintPublish"
  for key in ["mintPrepare", "mintPublish"]:
    if not provAnchorNonEmptyStr(jobs, key):
      return "anchor.jobs." & key & " must be a non-empty string"
  ""

func provAnchorIntEq(a, b: JsonNode; key: string): bool {.raises: [].} =
  if a.isNil or a.kind != JObject or b.isNil or b.kind != JObject:
    return false
  let va = a.getOrDefault(key)
  let vb = b.getOrDefault(key)
  not va.isNil and va.kind == JInt and not vb.isNil and vb.kind == JInt and
    va.getBiggestInt() == vb.getBiggestInt()

func provenanceAnchorFieldDifference(claim, resolved: JsonNode): string {.raises: [].} =
  ## Compare an anchorRef claim against the externally resolved anchor. Returns
  ## the first differing identity field, or "" when every identity-bearing
  ## field agrees (repository id/fullName, run id/attempt/path/headSha and the
  ## referencedWorkflows path+sha set, artifact id/digest, and mint job
  ## conclusions). mergeIdentity and artifact.expired are resolved-only facts.
  let repoA = claim.getOrDefault("repository")
  let repoB = resolved.getOrDefault("repository")
  if safeStr(repoA, "fullName") != safeStr(repoB, "fullName") or
      not provAnchorIntEq(repoA, repoB, "id"):
    return "repository-mismatch"
  let runA = claim.getOrDefault("run")
  let runB = resolved.getOrDefault("run")
  for key in ["id", "attempt"]:
    if not provAnchorIntEq(runA, runB, key):
      return "run-" & key & "-mismatch"
  for key in ["path", "headSha"]:
    if safeStr(runA, key) != safeStr(runB, key):
      return "run-" & key & "-mismatch"
  let wfA = runA.getOrDefault("referencedWorkflows")
  let wfB = runB.getOrDefault("referencedWorkflows")
  if wfA.isNil or wfB.isNil or wfA.kind != JArray or wfB.kind != JArray:
    return "referenced-workflows-mismatch"
  var setA: seq[string] = @[]
  var setB: seq[string] = @[]
  for wf in wfA.items:
    setA.add(safeStr(wf, "path") & "@" & safeStr(wf, "sha"))
  for wf in wfB.items:
    setB.add(safeStr(wf, "path") & "@" & safeStr(wf, "sha"))
  setA.sort()
  setB.sort()
  if setA != setB:
    return "referenced-workflows-mismatch"
  let artA = claim.getOrDefault("artifact")
  let artB = resolved.getOrDefault("artifact")
  if not provAnchorIntEq(artA, artB, "id"):
    return "artifact-id-mismatch"
  if safeStr(artA, "digest") != safeStr(artB, "digest"):
    return "artifact-digest-mismatch"
  let jobsA = claim.getOrDefault("jobs")
  let jobsB = resolved.getOrDefault("jobs")
  for key in ["mintPrepare", "mintPublish"]:
    if safeStr(jobsA, key) != safeStr(jobsB, key):
      return "mint-job-mismatch"
  ""

func provenanceAnchorAxisObservation*(manifest, resolvedAnchor: JsonNode;
    anchorClaim: JsonNode = nil;
    expectedMintWorkflow: JsonNode = nil): JsonNode {.raises: [].} =
  ## Project the provenanceAuthenticity axis observation shape {status,
  ## evidence} from an externally resolved anchor (contract sections 2.3,
  ## 5.1, and 5.2). PASS requires a structurally valid manifest and anchor, a
  ## non-expired artifact, successful mint-prepare and mint-publish job
  ## conclusions, a merge identity whose sha equals run.headSha and whose tree
  ## equals manifest.subject.tree, a matching repository fullName and
  ## manifest.subject.commit == run.headSha, an expected mint workflow
  ## {path, sha} present in referencedWorkflows when supplied, and (when
  ## anchorClaim is supplied) equality of every identity-bearing anchor field.
  ## Missing or structurally invalid resolved anchor evidence is UNKNOWN; a
  ## valid anchor that contradicts the manifest, claim, workflow, jobs, or
  ## merge relation is FAIL. A signature never yields PASS, and this helper
  ## performs no network resolution.
  if resolvedAnchor.isNil:
    return capsuleAxisEvidence("UNKNOWN", ["anchor-missing"])
  let anchorProblem = provenanceAnchorProblem(resolvedAnchor)
  if anchorProblem.len > 0:
    return capsuleAxisEvidence("UNKNOWN", ["anchor-invalid"])
  let manifestProblem = capsuleManifestProblem(manifest)
  if manifestProblem.len > 0:
    return capsuleAxisEvidence("FAIL", ["manifest-invalid"])
  let artifact = resolvedAnchor.getOrDefault("artifact")
  if artifact.getOrDefault("expired").getBool(false):
    return capsuleAxisEvidence("UNKNOWN", ["anchor-retention-expired"])
  if not anchorClaim.isNil:
    if provenanceAnchorProblem(anchorClaim).len > 0:
      return capsuleAxisEvidence("FAIL", ["anchor-claim-malformed"])
    let difference = provenanceAnchorFieldDifference(anchorClaim, resolvedAnchor)
    if difference.len > 0:
      return capsuleAxisEvidence("FAIL", [difference])
  let jobs = resolvedAnchor.getOrDefault("jobs")
  if safeStr(jobs, "mintPrepare") != "success" or
      safeStr(jobs, "mintPublish") != "success":
    return capsuleAxisEvidence("FAIL", ["mint-job-not-success"])
  let run = resolvedAnchor.getOrDefault("run")
  let subject = manifest.getOrDefault("subject")
  if safeStr(resolvedAnchor.getOrDefault("repository"), "fullName") !=
      safeStr(subject, "repository"):
    return capsuleAxisEvidence("FAIL", ["repository-mismatch"])
  if safeStr(subject, "commit") != safeStr(run, "headSha"):
    return capsuleAxisEvidence("FAIL", ["subject-commit-mismatch"])
  let mergeIdentity = resolvedAnchor.getOrDefault("mergeIdentity")
  if safeStr(mergeIdentity, "sha") != safeStr(run, "headSha"):
    return capsuleAxisEvidence("FAIL", ["merge-identity-mismatch"])
  if safeStr(mergeIdentity, "tree") != safeStr(subject, "tree"):
    return capsuleAxisEvidence("FAIL", ["subject-tree-mismatch"])
  if not expectedMintWorkflow.isNil:
    let wantPath = safeStr(expectedMintWorkflow, "path")
    let wantSha = safeStr(expectedMintWorkflow, "sha")
    if wantPath.len == 0 or not provAnchorLowerHex(wantSha, 40):
      return capsuleAxisEvidence("FAIL", ["mint-workflow-pin-malformed"])
    var found = false
    for wf in run.getOrDefault("referencedWorkflows").items:
      if safeStr(wf, "path") == wantPath and safeStr(wf, "sha") == wantSha:
        found = true
        break
    if not found:
      return capsuleAxisEvidence("FAIL", ["mint-workflow-mismatch"])
  capsuleAxisEvidence("PASS",
    ["anchor-verified", "mint-jobs-success", "merge-identity-bound"])

# --- Claim assessment assembly from three-axis evidence ---
# Pure consumer-side assembly of axiom.assessment.v1 from the three axis
# evidence inputs: a sealed observation envelope for proofValidity, a sealed
# reproducibility record for reproducibility, and an externally resolved anchor
# for provenanceAuthenticity. No process execution, gate, verdict, CLI
# surface, or authority is added.

func assessmentEvidenceClaimBinds(namedClaim, triple: JsonNode): bool {.raises: [].} =
  safeStr(namedClaim, "specIdentity") == safeStr(triple, "specIdentity") and
    safeStr(namedClaim, "propositionDigest") ==
      safeStr(triple, "propositionDigest") and
    safeStr(namedClaim, "subjectBindingDigest") ==
      safeStr(triple, "subjectBindingDigest")

func assessmentRecordFromEvidence*(claim, manifest, leanEnvelope,
    reproducibilityRecord, anchor: JsonNode;
    expectedTheoremName: string = ""): JsonNode {.raises: [].} =
  ## Assemble the consumer-side axiom.assessment.v1 record (observation
  ## envelope contract section 5) from the three axis evidence inputs: a sealed
  ## axiom.observation.v1 envelope for proofValidity, a sealed
  ## axiom.reproducibility-record.v1 record for reproducibility, and an
  ## externally resolved axiom.external-anchor.v1 record for
  ## provenanceAuthenticity. Each axis is projected by its existing helper, and
  ## supporting observation digests are listed only when the sealing envelope
  ## or record binds the assessment claim triple. Missing, invalid, or
  ## mismatched evidence leaves the axis UNKNOWN (never PASS) and unlisted.
  ## provenanceAuthenticity lists no observation digest because an external
  ## anchor is not an observation envelope. Returns nil for a malformed claim
  ## triple or when the assembled record fails assessmentRecordProblem; adds
  ## no verdict or authority.
  if assessClaimProblem(claim).len > 0:
    return nil

  var proofDigests = newJArray()
  var reproDigests = newJArray()
  var axes = newJObject()

  var proofAxis: JsonNode
  if leanEnvelope.isNil:
    proofAxis = capsuleAxisEvidence("UNKNOWN", ["observation-missing"])
  elif observationEnvelopeProblem(leanEnvelope).len > 0:
    proofAxis = capsuleAxisEvidence("UNKNOWN", ["observation-invalid"])
  elif not assessmentEvidenceClaimBinds(leanEnvelope.getOrDefault("claim"), claim):
    proofAxis = capsuleAxisEvidence("UNKNOWN", ["claim-mismatch"])
  else:
    proofDigests.add(%safeStr(leanEnvelope, "observationDigest"))
    proofAxis = proofValidityAxisObservation(leanEnvelope, manifest,
      expectedTheoremName)
  axes["proofValidity"] = proofAxis

  var reproAxis: JsonNode
  if reproducibilityRecord.isNil:
    reproAxis = capsuleAxisEvidence("UNKNOWN", ["observation-missing"])
  elif reproducibilityRecordProblem(reproducibilityRecord).len > 0:
    reproAxis = capsuleAxisEvidence("UNKNOWN", ["observation-invalid"])
  elif not assessmentEvidenceClaimBinds(
      reproducibilityRecord.getOrDefault("claim"), claim):
    reproAxis = capsuleAxisEvidence("UNKNOWN", ["claim-mismatch"])
  else:
    for run in reproducibilityRecord.getOrDefault("runs").items:
      let digest = safeStr(run.getOrDefault("observation"), "observationDigest")
      if digest.len > 0:
        reproDigests.add(%digest)
    reproAxis = reproducibilityRecord.getOrDefault("axis")
  axes["reproducibility"] = reproAxis

  axes["provenanceAuthenticity"] = provenanceAnchorAxisObservation(manifest, anchor)

  var supporting = newJObject()
  supporting["proofValidity"] = proofDigests
  supporting["reproducibility"] = reproDigests
  supporting["provenanceAuthenticity"] = newJArray()

  result = assessmentRecordFromAxes(claim, supporting, axes)
  if result.isNil or assessmentRecordProblem(result).len > 0:
    return nil
  var observations = newJArray()
  if not leanEnvelope.isNil and observationEnvelopeProblem(leanEnvelope).len == 0:
    observations.add(leanEnvelope)
  if not reproducibilityRecord.isNil and
      reproducibilityRecordProblem(reproducibilityRecord).len == 0:
    for run in reproducibilityRecord.getOrDefault("runs").items:
      let obs = run.getOrDefault("observation")
      if not obs.isNil and observationEnvelopeProblem(obs).len == 0:
        observations.add(obs)
  if observations.len > 0 and
      assessmentObservationBindingsProblem(result, observations).len > 0:
    return nil

# --- Provenance anchor resolver request/result descriptions ---
# Pure data-model descriptions and a result classifier for the caller-side
# external anchor resolution. No network call, file read, credential access,
# gate, verdict, or authority is added.

const ProvenanceAnchorResolverEndpoints* = [
  "github.run",
  "github.run.attempt",
  "github.referencedWorkflows",
  "github.artifact",
  "github.job.mintPrepare",
  "github.job.mintPublish",
  "git.mergeIdentity"]

type ProvenanceAnchorResolverContract* = object
  schemaVersion*: string
  resolvedAnchorSchema*: string
  requiredEndpoints*: seq[string]
  callerSideOnly*: bool
  acceptsOffline*: bool
  maxAttempts*: int

const ProvenanceAnchorResolverContractV1* = ProvenanceAnchorResolverContract(
  schemaVersion: "axiom.anchor-resolver-contract.v1",
  resolvedAnchorSchema: "axiom.external-anchor.v1",
  requiredEndpoints: @ProvenanceAnchorResolverEndpoints,
  callerSideOnly: true,
  acceptsOffline: false,
  maxAttempts: 2)

func provenanceAnchorResolutionProblem*(contract: ProvenanceAnchorResolverContract;
    resolvedAnchor: JsonNode): string {.raises: [].} =
  ## Classify caller-supplied anchor resolution output against the resolver
  ## contract. Returns "" only when the contract declares the expected schema,
  ## caller-side-only resolution, no offline acceptance, the full required
  ## endpoint set, and a valid resolved anchor. A missing anchor is
  ## "anchor-unavailable" (offline or unavailable resolution stays UNKNOWN in
  ## provenanceAnchorAxisObservation); an invalid record is
  ## "anchor-invalid: <provenanceAnchorProblem>"; a malformed contract is
  ## "resolver-contract-invalid". The classifier decides nothing about
  ## authenticity; provenanceAnchorAxisObservation remains the only axis
  ## projection. The contract value describes the endpoints a caller (a GitHub
  ## API client or pinned policy store) must resolve for an
  ## axiom.external-anchor.v1 record; this module performs no network call and
  ## adds no gate, verdict, or authority.
  if contract.schemaVersion != "axiom.anchor-resolver-contract.v1" or
      contract.resolvedAnchorSchema != "axiom.external-anchor.v1" or
      not contract.callerSideOnly or contract.acceptsOffline or
      contract.maxAttempts < 1 or contract.maxAttempts > 2:
    return "resolver-contract-invalid"
  for endpoint in ProvenanceAnchorResolverEndpoints:
    if endpoint notin contract.requiredEndpoints:
      return "resolver-contract-invalid"
  if resolvedAnchor.isNil:
    return "anchor-unavailable"
  let anchorProblem = provenanceAnchorProblem(resolvedAnchor)
  if anchorProblem.len > 0:
    return "anchor-invalid: " & anchorProblem
  ""

proc capsuleCertificateSetBindingProblem(capsuleRoot: string; manifest: JsonNode): string {.
    raises: [CatchableError], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Bind each manifest `certificateSet` entry to an on-disk inventory file.
  ## `bodySha256` must match at least one readable inventory file whose bytes
  ## recompute that digest; the parsed certificate's stored `identityDigest`
  ## must equal `v3IdentityFromJson(cert)`; and that digest must equal the
  ## manifest entry's `identityDigest`. Fails closed on unmatched, ambiguous
  ## malformed, or mutated bodies. Reads only capsule-relative paths.
  if manifest.isNil or manifest.kind != JObject:
    return "manifest is not an object"
  let inventory = manifest.getOrDefault("inventory")
  if inventory.isNil or inventory.kind != JArray:
    return "manifest inventory is not an array"
  let certSet = manifest.getOrDefault("certificateSet")
  if certSet.isNil or certSet.kind != JArray:
    return "certificateSet is not an array"
  for i in 0 ..< certSet.len:
    let entry = certSet[i]
    if entry.isNil or entry.kind != JObject:
      return "certificateSet[" & $i & "] is not an object"
    let bodySha = safeStr(entry, "bodySha256")
    let expectedId = safeStr(entry, "identityDigest")
    if not bodySha.startsWith("sha256:") or not expectedId.startsWith("sha256:"):
      return "certificateSet[" & $i & "] digests must be sha256"
    var matched = 0
    for inv in inventory.items:
      if inv.isNil or inv.kind != JObject:
        continue
      if safeStr(inv, "sha256") != bodySha:
        continue
      matched.inc
      let path = safeStr(inv, "path")
      let pathProblem = capsulePathProblem(path)
      if pathProblem.len > 0:
        return "certificateSet[" & $i & "] inventory path invalid: " & pathProblem
      let absPath = capsuleRoot / path
      if not fileExists(absPath) or symlinkExists(absPath):
        return "certificateSet[" & $i & "] bound file is missing or not regular: " & path
      var content = ""
      try:
        content = readFile(absPath)
      except CatchableError as e:
        return "certificateSet[" & $i & "] bound file unreadable: " & e.msg
      if "sha256:" & sha256Hex(content) != bodySha:
        return "certificateSet[" & $i & "] bodySha256 does not match " & path
      var cert: JsonNode
      try:
        cert = parseJson(content)
      except CatchableError as e:
        return "certificateSet[" & $i & "] bound file is not valid JSON: " & e.msg
      if cert.isNil or cert.kind != JObject:
        return "certificateSet[" & $i & "] bound file is not a JSON object"
      let declared = safeStr(cert, "identityDigest")
      let recomputed = v3IdentityFromJson(cert)
      if recomputed.len == 0 or declared != recomputed:
        return "certificateSet[" & $i & "] certificate identityDigest does not recompute"
      if "sha256:" & recomputed != expectedId:
        return "certificateSet[" & $i & "] certificate does not match manifest identityDigest"
    if matched == 0:
      return "certificateSet[" & $i & "].bodySha256 does not match any inventory file"
  ""

proc capsuleDirectoryProblem*(capsuleRoot: string): string {.
    raises: [CatchableError], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Verify one on-disk capsule directory against its manifest.json:
  ## structural manifest validity, exact regular-file inventory match (only
  ## manifest.json is unlisted), no symlinks or non-regular files, every
  ## inventory file's byte size and SHA-256, and every certificateSet entry's
  ## body identity binding. Returns "" only when all checks pass. Reads only
  ## capsule-relative paths; never writes.
  if capsuleRoot.len == 0 or not dirExists(capsuleRoot):
    return "capsule root does not exist"
  let manifestPath = capsuleRoot / "manifest.json"
  if not fileExists(manifestPath) or symlinkExists(manifestPath):
    return "manifest.json is missing or not a regular file"
  var manifest: JsonNode
  try:
    manifest = parseJson(readFile(manifestPath))
  except CatchableError as e:
    return "manifest.json is not valid JSON: " & e.msg
  let structural = capsuleManifestProblem(manifest)
  if structural.len > 0:
    return structural
  var listed: seq[string] = @[]
  for entry in manifest.getOrDefault("inventory").items:
    listed.add(entry.getOrDefault("path").getStr(""))
  listed.sort()
  var found: seq[string] = @[]
  var stack: seq[string] = @["."]
  while stack.len > 0:
    let rel = stack[^1]
    stack.setLen(stack.len - 1)
    let dirPath = if rel == ".": capsuleRoot else: capsuleRoot / rel
    for kind, child in walkDir(dirPath, relative = true):
      let childRel = if rel == ".": child else: rel / child
      let normalized = childRel.replace('\\', '/')
      let absChild = dirPath / child
      if symlinkExists(absChild):
        return "capsule contains a symlink: " & normalized
      case kind
      of pcDir:
        stack.add(childRel)
      of pcFile:
        if normalized != "manifest.json":
          found.add(normalized)
      else:
        return "capsule contains a non-regular file: " & normalized
  found.sort()
  for path in listed:
    if path notin found:
      return "inventory path missing from capsule: " & path
  for path in found:
    if path notin listed:
      return "capsule contains an uninventoried file: " & path
  for entry in manifest.getOrDefault("inventory").items:
    let path = entry.getOrDefault("path").getStr("")
    let absPath = capsuleRoot / path
    var content = ""
    try:
      content = readFile(absPath)
    except CatchableError as e:
      return "cannot read capsule inventory file " & path & ": " & e.msg
    if int64(content.len) != entry.getOrDefault("size").getBiggestInt():
      return "inventory size mismatch for " & path
    let expected = entry.getOrDefault("sha256").getStr("")
    if not expected.startsWith("sha256:") or sha256Hex(content) != expected[7 .. ^1]:
      return "inventory sha256 mismatch for " & path
  let certBinding = capsuleCertificateSetBindingProblem(capsuleRoot, manifest)
  if certBinding.len > 0:
    return certBinding
  ""


proc capsuleEmitDirectory*(capsuleRoot: string; manifest: JsonNode;
    files: openArray[tuple[path, role, content: string]]): string {.
    raises: [CatchableError], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Emit one portable evidence capsule directory (contract sections 3.1,
  ## 3.2, and 8). `capsuleRoot` must be a non-empty path that does not exist
  ## yet or is an existing empty directory; an existing non-empty root, a
  ## symlink, or a non-directory is rejected without touching it. `files`
  ## must be supplied already strictly sorted ascending by `path`, with valid
  ## capsule-relative paths, non-empty roles, no duplicates, and no
  ## directory-prefix conflicts. The inventory in the caller-provided
  ## `manifest` is ignored and rebuilt from `files` itself (byte length and
  ## SHA-256 of `content`); `capsuleDigest` is recomputed over the rebuilt
  ## manifest and `signature` is reset to null, so callers cannot smuggle a
  ## precomputed inventory or signature. The manifest is validated with
  ## `capsuleManifestProblem` before anything is written. On success the
  ## files and `manifest.json` are written and the directory is verified with
  ## `capsuleDirectoryProblem`; if post-write verification fails, the emitted
  ## tree is removed (or the pre-existing empty root is restored empty) and
  ## the problem is returned. Returns "" only on success.
  if capsuleRoot.len == 0:
    return "capsule root is empty"
  if symlinkExists(capsuleRoot):
    return "capsule root must not be a symlink"
  if fileExists(capsuleRoot) and not dirExists(capsuleRoot):
    return "capsule root exists and is not a directory"
  let rootExisted = dirExists(capsuleRoot)
  if rootExisted:
    for _ in walkDir(capsuleRoot):
      return "capsule root already exists and is not empty"
  var seen: HashSet[string] = initHashSet[string]()
  var prevPath = ""
  var inventory = newJArray()
  for i in 0 ..< files.len:
    let entry = files[i]
    let pathProblem = capsulePathProblem(entry.path)
    if pathProblem.len > 0:
      return "files[" & $i & "].path invalid: " & pathProblem
    if entry.role.len == 0:
      return "files[" & $i & "].role must be non-empty"
    if i > 0 and entry.path == prevPath:
      return "files contains duplicate path: " & entry.path
    if i > 0 and entry.path < prevPath:
      return "files must be strictly sorted ascending by path"
    var slash = entry.path.find('/')
    while slash >= 0:
      let candidate = entry.path[0 ..< slash]
      if candidate in seen:
        return "files path has a directory-prefix conflict: " & candidate &
          " and " & entry.path
      slash = entry.path.find('/', slash + 1)
    seen.incl(entry.path)
    prevPath = entry.path
    var manifestEntry = newJObject()
    manifestEntry["path"] = %entry.path
    manifestEntry["role"] = %entry.role
    manifestEntry["size"] = %entry.content.len
    manifestEntry["sha256"] = %("sha256:" & sha256Hex(entry.content))
    inventory.add(manifestEntry)
  if manifest.isNil or manifest.kind != JObject:
    return "manifest is not a JSON object"
  var validated = manifest.copy()
  validated["inventory"] = inventory
  validated["signature"] = newJNull()
  validated["capsuleDigest"] = %capsuleDigestOfManifest(validated)
  let manifestProblem = capsuleManifestProblem(validated)
  if manifestProblem.len > 0:
    return manifestProblem
  try:
    if not rootExisted:
      createDir(capsuleRoot)
    for i in 0 ..< files.len:
      let entry = files[i]
      let absPath = capsuleRoot / entry.path
      let parent = parentDir(absPath)
      if parent.len > 0 and not dirExists(parent):
        createDir(parent)
      writeFile(absPath, entry.content)
    writeFile(capsuleRoot / "manifest.json", pretty(validated))
    let verifyProblem = capsuleDirectoryProblem(capsuleRoot)
    if verifyProblem.len > 0:
      try:
        removeDir(capsuleRoot)
        if rootExisted:
          createDir(capsuleRoot)
      except CatchableError: # axiom:best-effort(cleanup of the failed capsule tree)
        discard
      return verifyProblem
  except CatchableError as e:
    try:
      removeDir(capsuleRoot)
      if rootExisted:
        createDir(capsuleRoot)
    except CatchableError: # axiom:best-effort(cleanup of the failed capsule tree)
      discard
    return "capsule emission failed: " & e.msg
  ""


# ─── identity / projection helpers ──────────────────────────────────────

func isLowerHex64(s: string): bool {.raises: [].} =
  if s.len != 64: return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f'}: return false
  true

func certCasKey(node: JsonNode): string {.raises: [].} =
  ## The certificate's own address key: the composite vault key (#1731) for a
  ## UAP/IR cert that carries a certificateVaultContract marker, `irHash` for
  ## pre-#1731 UAP certs (the legacy `<irHash>.json` address), and `subjectId`
  ## for subject-continuity certs. Two UAP targets with the same canonical body
  ## hash therefore have two distinct address keys and never collide.
  if node.isNil or node.kind != JObject: return ""
  let ir = safeStr(node, "irHash")
  if ir.len > 0:
    if certificateHasVaultKeyMarker(node):
      let key = certificateVaultKey(node)
      if key.len == 64: return key
      return ""
    return ir
  safeStr(node, "subjectId")

func leanEvidencePresent(node: JsonNode): bool {.raises: [].} =
  ## Lean-dependent claim: either an embedded source or a proposition exists.
  ## Z3-only certificates carry neither (contract §2.4 not-applicable).
  if node.isNil or node.kind != JObject: return false
  safeStr(node, "leanSource").len > 0 or safeStr(node, "leanProposition").len > 0

func axiomObservationStatus(node: JsonNode): string {.raises: [].} =
  ## observed := mint-time `#print axioms` observation is recorded
  ## (`axiomsUsed` key exists — an empty array is kernel-pure, still observed).
  ## not-observed := Lean-dependent claim without an observation record.
  ## not-applicable := no Lean evidence (Z3-only).
  if not leanEvidencePresent(node): return "not-applicable"
  let arr = node.getOrDefault("axiomsUsed")
  if not arr.isNil and arr.kind == JArray:
    return "observed"
  "not-observed"

func axiomObservationNames(node: JsonNode): seq[string] {.raises: [].} =
  if node.isNil or node.kind != JObject: return @[]
  let arr = node.getOrDefault("axiomsUsed")
  if arr.isNil or arr.kind != JArray: return @[]
  for item in arr:
    if item.kind == JString:
      result.add(item.getStr(""))

func theoremIdentityOf*(node: JsonNode): string {.raises: [].} =
  ## The declaration observed by the kernel re-execution's `#print axioms`.
  ## Uses the same fail-closed target resolver as fresh kernel execution:
  ## explicit `#print axioms <name>` or exactly one theorem/lemma; never a
  ## `def` and never the first of multiple declarations.
  if node.isNil or node.kind != JObject: return ""
  let source = safeStr(node, "leanSource")
  if source.len == 0: return ""
  leanObservationTarget(source).target

func recomputedStatusOf(node: JsonNode): string {.raises: [].} =
  ## The single tier authority: existing engine projection, not a reimplementation.
  tierToStatusString(tierFromEvidence(certificateEvidenceFromJson(node)))

# ─── runtime manifest loading ───────────────────────────────────────────

proc loadRuntimeManifest(path: string; outcome: var ExportOutcome):
    seq[ManifestEntryV3] {.raises: [CatchableError].} =
  ## Strict reader (fail-closed). `vault_manifest.loadManifest` silently
  ## degrades to an empty manifest on parse errors; an exporter must not turn
  ## that into an empty PASS, so the raw JSON is validated here.
  if not fileExists(path):
    outcome.codes.add("CERT_INVENTORY_MISMATCH")
    outcome.detail = "runtime manifest not found: " & path
    return @[]
  var root: JsonNode
  try:
    root = parseJson(readFile(path))
  except CatchableError as e:
    outcome.codes.add("CERT_INVENTORY_MISMATCH")
    outcome.detail = "runtime manifest unreadable: " & e.msg
    return @[]
  let entriesNode = arrayField(root, "entries")
  if root.isNil or root.kind != JObject or entriesNode.isNil:
    outcome.codes.add("CERT_INVENTORY_MISMATCH")
    outcome.detail = "runtime manifest is not a {version, entries[]} object"
    return @[]
  for e in entriesNode:
    if e.kind != JObject:
      outcome.codes.add("CERT_INVENTORY_MISMATCH")
      outcome.detail = "runtime manifest entry is not an object"
      return @[]
    result.add ManifestEntryV3(
      modulePath: safeStr(e, "modulePath"),
      functionName: safeStr(e, "functionName"),
      carrierName: safeStr(e, "carrierName"),
      status: safeStr(e, "status"),
      solverMethod: safeStr(e, "solverMethod"),
      lastVerifiedAt: safeStr(e, "lastVerifiedAt"),
      irHash: safeStr(e, "irHash"))

# ─── source vault body scan ─────────────────────────────────────────────

proc scanBodies(vaultDir: string; outcome: var ExportOutcome): seq[BodyRef] {.
    raises: [CatchableError], axiomEffect: IOEffect.} =
  if not dirExists(vaultDir):
    outcome.codes.add("CERT_INVENTORY_MISMATCH")
    outcome.detail = "source vault not found: " & vaultDir
    return @[]
  for kind, path in walkDir(vaultDir):
    if kind != pcFile: continue
    let name = extractFilename(path)
    if not name.endsWith(".json"): continue
    if name == "manifest.json" or name == ExportManifestName: continue
    var raw: string
    try:
      raw = readFile(path)
    except CatchableError:
      continue
    var node: JsonNode
    try:
      node = parseJson(raw)
    except CatchableError:
      continue
    if node.isNil or node.kind != JObject: continue
    result.add BodyRef(file: name, raw: raw, node: node)

# ─── E1–E4 export ───────────────────────────────────────────────────────

func resolveEntryBodyCandidates(e: ManifestEntryV3;
    index: Table[string, seq[int]]): seq[int] {.raises: [], axiomDecision.} =
  ## Option C identity resolution: direct (modulePath, functionName) first,
  ## carrierName fallback only when the direct identity has no body.
  let direct = index.getOrDefault(e.modulePath & "\x1f" & e.functionName, @[])
  if direct.len > 0:
    return direct
  if e.carrierName.len > 0 and e.carrierName != e.functionName:
    let viaCarrier = index.getOrDefault(e.modulePath & "\x1f" & e.carrierName, @[])
    if viaCarrier.len > 0:
      return viaCarrier
  @[]

func claimIdentityProblem(body: JsonNode): string {.raises: [], axiomDecision.} =
  ## A body carrying `claim` must not introduce a second unmapped identity:
  ## claim.modulePath / claim.functionName must agree with the body's own
  ## modulePath / functionName.
  let claim = objectField(body, "claim")
  if claim.isNil:
    return ""
  let bodyMp = safeStr(body, "modulePath")
  let bodyFn = safeStr(body, "functionName")
  let claimMp = safeStr(claim, "modulePath")
  let claimFn = safeStr(claim, "functionName")
  if claimMp.len > 0 and claimMp != bodyMp:
    return "certificate claim.modulePath does not match body modulePath"
  if claimFn.len > 0 and claimFn != bodyFn:
    return "certificate claim.functionName does not match body functionName"
  ""

func bodyIdentityMatchesEntry(e: ManifestEntryV3; body: JsonNode): bool {.raises: [], axiomDecision.} =
  if safeStr(body, "modulePath") != e.modulePath:
    return false
  let bf = safeStr(body, "functionName")
  if bf == e.functionName:
    return true
  if e.carrierName.len > 0 and e.carrierName != e.functionName and
      bf == e.carrierName:
    return true
  false

func resolveExportScope(declaredTargets: seq[string]; entries: seq[ManifestEntryV3];
    bodies: seq[BodyRef]; index: Table[string, seq[int]]):
    tuple[ok: bool; code: string; detail: string; scopeNode: JsonNode;
          selected: seq[ManifestEntryV3]; outOfScope: seq[JsonNode]] {.raises: [CatchableError].} =
  result.ok = true
  result.scopeNode = newJNull()
  result.selected = entries
  result.outOfScope = @[]
  if declaredTargets.len == 0:
    return
  var targets: seq[string] = @[]
  for t in declaredTargets:
    let trimmed = t.strip()
    if trimmed.len == 0 or trimmed.find("::") <= 0:
      result.ok = false
      result.code = "CERT_INVENTORY_MISMATCH"
      result.detail = "declared target is not <modulePath>::<functionName>: " & t
      return
    if trimmed notin targets: targets.add trimmed
  targets.sort(proc(a, b: string): int = cmp(a, b))
  var selectedEntries: seq[ManifestEntryV3] = @[]
  for t in targets:
    let sep = t.rfind("::")
    let mp = t[0 ..< sep]
    let fn = t[sep + 2 .. ^1]
    var found = false
    for e in entries:
      if e.modulePath == mp and e.functionName == fn:
        let cands = resolveEntryBodyCandidates(e, index)
        if cands.len == 0:
          result.ok = false
          result.code = "CERT_NO_BODY_FOR_TARGET"
          result.detail = "declared target resolves to zero certificate bodies: " & t
          return
        if cands.len > 1:
          result.ok = false
          result.code = "CERT_INVENTORY_MISMATCH"
          result.detail = "ambiguous certificate identity for " & t & " (" &
            $cands.len & " bodies)"
          return
        selectedEntries.add e
        found = true
        break
    if not found:
      result.ok = false
      result.code = "CERT_INVENTORY_MISMATCH"
      result.detail = "declared target is absent from the vault manifest: " & t
      return
  let targetSet = targets.toHashSet()
  for e in entries:
    if (e.modulePath & "::" & e.functionName) in targetSet: continue
    if not isVerifiedCertificateStatus(e.status): continue
    var row = newJObject()
    row["modulePath"] = %e.modulePath
    row["functionName"] = %e.functionName
    if e.carrierName.len > 0:
      row["carrierName"] = %e.carrierName
    row["status"] = %e.status
    let cands = resolveEntryBodyCandidates(e, index)
    row["certificateFile"] =
      if cands.len == 1: %bodies[cands[0]].file else: newJNull()
    row["reason"] = %"not-declared"
    result.outOfScope.add row
  result.outOfScope.sort(proc(a, b: JsonNode): int =
    let ka = safeStr(a, "modulePath") & "\x1f" & safeStr(a, "functionName")
    let kb = safeStr(b, "modulePath") & "\x1f" & safeStr(b, "functionName")
    cmp(ka, kb))
  result.selected = selectedEntries
  var targetsArr = newJArray()
  for t in targets: targetsArr.add(%t)
  result.scopeNode = %*{
    "schema": "axiom.admission.cert-scope.v1",
    "targets": targetsArr
  }

func projectExportEntry(e: ManifestEntryV3; bodies: seq[BodyRef];
    index: Table[string, seq[int]]; usedFiles: var HashSet[string];
    declared: bool):
    tuple[ok: bool; code: string; detail: string; entryOut: JsonNode;
          digestNode: JsonNode; digestFile: string] {.raises: [CatchableError].} =
  result.ok = true
  result.entryOut = newJObject()
  result.entryOut["modulePath"] = %e.modulePath
  result.entryOut["functionName"] = %e.functionName
  if e.carrierName.len > 0:
    result.entryOut["carrierName"] = %e.carrierName
  result.entryOut["status"] = %e.status
  result.entryOut["solverMethod"] = %e.solverMethod
  result.entryOut["lastVerifiedAt"] = %e.lastVerifiedAt
  result.entryOut["irHash"] = %e.irHash
  let verified = isVerifiedCertificateStatus(e.status)
  let cands = resolveEntryBodyCandidates(e, index)
  if cands.len > 1:
    result.ok = false
    result.code = "CERT_INVENTORY_MISMATCH"
    result.detail = "ambiguous certificate identity for " & e.modulePath & "::" &
      e.functionName & " (" & $cands.len & " bodies)"
    return
  if cands.len == 0:
    if declared:
      result.ok = false
      result.code = "CERT_NO_BODY_FOR_TARGET"
      result.detail = "declared target resolves to zero certificate bodies: " &
        e.modulePath & "::" & e.functionName & " status=" & e.status
      return
    if verified:
      result.ok = false
      result.code = "CERT_BODY_MISSING"
      result.detail = "verified entry has no certificate body: " & e.modulePath &
        "::" & e.functionName & " status=" & e.status
      return
    result.entryOut["certificateFile"] = newJNull()
    result.entryOut["certificateSha256"] = newJNull()
    result.entryOut["recomputedStatus"] = newJNull()
    result.entryOut["theoremIdentity"] = newJNull()
    var obs = newJObject()
    obs["status"] = %"not-applicable"
    obs["names"] = newJNull()
    result.entryOut["axiomObservation"] = obs
    return
  let b = bodies[cands[0]]
  let cas = certCasKey(b.node)
  if cas.len == 0 or b.file != cas & ".json":
    result.ok = false
    result.code = "CERT_INVENTORY_MISMATCH"
    result.detail = "certificate CAS key does not match its basename: " & b.file &
      " (key='" & cas & "')"
    return
  if usedFiles.contains(b.file):
    result.ok = false
    result.code = "CERT_INVENTORY_MISMATCH"
    result.detail = "certificate file bound to more than one manifest entry: " & b.file
    return
  usedFiles.incl(b.file)
  if not bodyIdentityMatchesEntry(e, b.node):
    result.ok = false
    result.code = "CERT_INVENTORY_MISMATCH"
    result.detail = "certificate identity does not match manifest entry: " & b.file
    return
  let claimProblem = claimIdentityProblem(b.node)
  if claimProblem.len > 0:
    result.ok = false
    result.code = "CERT_INVENTORY_MISMATCH"
    result.detail = claimProblem & ": " & b.file
    return
  let sha = sha256Hex(b.raw)
  let recomputed = recomputedStatusOf(b.node)
  if verified and recomputed != e.status:
    result.ok = false
    result.code = "CERT_STATUS_MISMATCH"
    result.detail = "recomputed status " & recomputed & " != manifest status " &
      e.status & " for " & e.modulePath & "::" & e.functionName
    return
  if verified and leanEvidencePresent(b.node) and
      axiomObservationStatus(b.node) != "observed":
    result.ok = false
    result.code = "AXIOM_OBSERVATION_MISSING"
    result.detail = "Lean-dependent verified entry has no axiom observation: " &
      e.modulePath & "::" & e.functionName
    return
  let theorem = theoremIdentityOf(b.node)
  let obsStatus = axiomObservationStatus(b.node)
  let obsNames = axiomObservationNames(b.node)
  result.entryOut["certificateFile"] = %b.file
  result.entryOut["certificateSha256"] = %sha
  result.entryOut["recomputedStatus"] = %recomputed
  result.entryOut["theoremIdentity"] = stringOrNull(theorem)
  var obs = newJObject()
  obs["status"] = %obsStatus
  if obsStatus == "observed":
    var namesArr = newJArray()
    for n in obsNames: namesArr.add(%n)
    obs["names"] = namesArr
  else:
    obs["names"] = newJNull()
  result.entryOut["axiomObservation"] = obs
  var d = newJObject()
  d["file"] = %b.file
  d["sha256"] = %sha
  d["modulePath"] = %e.modulePath
  d["functionName"] = %e.functionName
  if e.carrierName.len > 0:
    d["carrierName"] = %e.carrierName
  d["status"] = %e.status
  d["recomputedStatus"] = %recomputed
  d["theoremIdentity"] = stringOrNull(theorem)
  d["axiomObservation"] = %obsStatus
  result.digestNode = d
  result.digestFile = b.file

proc exportToDir*(vaultDir, outRoot: string;
                  declaredTargets: seq[string] = @[]): ExportOutcome {.
    raises: [CatchableError], axiomEffect: IOEffect.} =
  ## E1–E4 export. Writes `<outRoot>/vault/` only when every check passes.
  ##
  ## `declaredTargets` (contract §2.2b) is the admission claim set: the
  ## `modulePath::functionName` targets of the propositions the run declared.
  ## When supplied, only those manifest entries are part of the exported
  ## certificate set; every other verified row is disclosed under
  ## `outOfScope` but is NOT a claim of this bundle (it is engine-internal
  ## model evidence without a canonical certificate body). Without targets
  ## the whole manifest is exported (legacy unscoped behaviour). In both
  ## modes an export that resolves zero certificate bodies fails closed with
  ## `CERT_NO_BODY_FOR_TARGET` (a PASS with certificateCount=0 is unreachable).
  result = ExportOutcome(ok: false, codes: @[], detail: "", digest: "",
    certCount: 0, bodyCount: 0)
  let vaultOut = outRoot / "vault"
  if dirExists(vaultOut):
    var nonEmpty = false
    for _ in walkDir(vaultOut):
      nonEmpty = true
      break
    if nonEmpty:
      result.codes.add("CERT_INVENTORY_MISMATCH")
      result.detail = "output directory already exists and is not empty: " & vaultOut
      return

  var loadOutcome = ExportOutcome(ok: false)
  let entries = loadRuntimeManifest(vaultDir / "manifest.json", loadOutcome)
  if loadOutcome.codes.len > 0:
    result.codes = loadOutcome.codes
    result.detail = loadOutcome.detail
    return

  var scanOutcome = ExportOutcome(ok: false)
  let bodies = scanBodies(vaultDir, scanOutcome)
  if scanOutcome.codes.len > 0:
    result.codes = scanOutcome.codes
    result.detail = scanOutcome.detail
    return

  var index = initTable[string, seq[int]]()
  for i, b in bodies:
    let mp = safeStr(b.node, "modulePath")
    let fn = safeStr(b.node, "functionName")
    if mp.len == 0 or fn.len == 0: continue
    index.mgetOrPut(mp & "\x1f" & fn, @[]).add i

  # ─── claim scope (contract §2.2b) ──────────────────────────────────────
  # A declared target that the vault does not contain, or that maps to more
  # than one body, or resolves to zero bodies, is a claim the engine cannot
  # substantiate: fail closed before any file is written. Non-declared
  # verified rows are disclosed, never counted.
  let scope = resolveExportScope(declaredTargets, entries, bodies, index)
  if not scope.ok:
    result.codes.add(scope.code)
    result.detail = scope.detail
    return
  var scopeNode = scope.scopeNode
  var selected = scope.selected
  var outOfScope = scope.outOfScope

  var usedFiles = initHashSet[string]()
  var projections: seq[JsonNode] = @[]
  var digestFiles: seq[string] = @[]
  var digestNodes = initTable[string, JsonNode]()

  for e in selected:
    let projected = projectExportEntry(e, bodies, index, usedFiles,
      declaredTargets.len > 0)
    if not projected.ok:
      result.codes.add(projected.code)
      result.detail = projected.detail
      return
    projections.add projected.entryOut
    if projected.digestFile.len > 0:
      digestNodes[projected.digestFile] = projected.digestNode
      digestFiles.add projected.digestFile

  # Fail-closed invariant (unconditional): an export that resolves zero
  # certificate bodies can never report PASS with certificateCount=0. The
  # invariant holds for a declared scope (a target whose identity lookup ends
  # with zero bodies) AND for an unscoped export of a vault whose entries
  # resolve to no body (for example a verified/carrier row whose identity
  # mapping is absent): restating the scope is not a precondition of
  # fail-closed behaviour.
  if digestFiles.len == 0:
    result.codes.add("CERT_NO_BODY_FOR_TARGET")
    result.detail = "export resolved to zero certificate bodies (declared targets=" &
      $declaredTargets.len & ")"
    return

  # E4 — canonical certificate-set digest, sorted by file bytes.
  digestFiles.sort(proc(a, b: string): int = cmp(a, b))
  var digestArr = newJArray()
  for f in digestFiles:
    digestArr.add digestNodes[f]
  var digestInput = newJObject()
  digestInput["schema"] = %ExportSetSchema
  if scopeNode.kind == JObject:
    digestInput["scope"] = scopeNode
  digestInput["certificates"] = digestArr
  let digest = sha256Hex(canonicalJsonString(digestInput))

  var manifestNode = newJObject()
  manifestNode["schema"] = %ExportSchema
  manifestNode["version"] = %3
  if scopeNode.kind == JObject:
    manifestNode["scope"] = scopeNode
  manifestNode["certificateSetDigest"] = %digest
  var entriesArr = newJArray()
  for p in projections:
    entriesArr.add p
  manifestNode["entries"] = entriesArr
  if outOfScope.len > 0:
    var outArr = newJArray()
    for row in outOfScope: outArr.add row
    manifestNode["outOfScope"] = outArr

  # Write only after all checks passed.
  try:
    createDir(vaultOut)
    for b in bodies:
      if usedFiles.contains(b.file):
        writeFile(vaultOut / b.file, b.raw)
    writeFile(vaultOut / ExportManifestName, canonicalJsonString(manifestNode) & "\n")
    var names = @[ExportManifestName]
    for f in digestFiles: names.add f
    names.add ExportInventoryName
    names.sort(proc(a, b: string): int = cmp(a, b))
    writeFile(vaultOut / ExportInventoryName, names.join("\n") & "\n")
  except CatchableError as e:
    result.codes.add("CERT_INVENTORY_MISMATCH")
    result.detail = "export write failed: " & e.msg
    return

  result.ok = true
  result.digest = digest
  result.certCount = digestFiles.len
  result.bodyCount = digestFiles.len

# ─── verifier ───────────────────────────────────────────────────────────

type ParsedExport = object
  digest: string
  entries: seq[JsonNode]
  scopeNode: JsonNode  ## nil when the bundle carries no scope (legacy whole-vault export)

proc parseExportManifest(bundleDir: string; outcome: var VerifyOutcome): ParsedExport {.
    raises: [CatchableError], axiomEffect: IOEffect.} =
  let path = bundleDir / ExportManifestName
  if not fileExists(path):
    outcome.codes.add("CERT_BODY_MISSING")
    outcome.reasonCode = "CERT_BODY_MISSING"
    outcome.detail = "export manifest not found: " & path
    return
  var root: JsonNode
  try:
    root = parseJson(readFile(path))
  except CatchableError as e:
    outcome.codes.add("CERT_INVENTORY_MISMATCH")
    outcome.reasonCode = "CERT_INVENTORY_MISMATCH"
    outcome.detail = "export manifest unreadable: " & e.msg
    return
  let entriesNode = arrayField(root, "entries")
  if root.isNil or root.kind != JObject or entriesNode.isNil or
      safeStr(root, "schema") != ExportSchema:
    outcome.codes.add("CERT_INVENTORY_MISMATCH")
    outcome.reasonCode = "CERT_INVENTORY_MISMATCH"
    outcome.detail = "export manifest schema mismatch (expected " & ExportSchema & ")"
    return
  result.digest = safeStr(root, "certificateSetDigest")
  let scope = root.getOrDefault("scope")
  if not scope.isNil:
    if scope.kind != JObject or scope.getOrDefault("schema").kind != JString or
        scope["schema"].getStr("") != "axiom.admission.cert-scope.v1" or
        arrayField(scope, "targets").isNil:
      outcome.codes.add("CERT_INVENTORY_MISMATCH")
      outcome.reasonCode = "CERT_INVENTORY_MISMATCH"
      outcome.detail = "export manifest scope block is malformed"
      return
    result.scopeNode = scope
  for e in entriesNode:
    if e.kind != JObject:
      outcome.codes.add("CERT_INVENTORY_MISMATCH")
      outcome.reasonCode = "CERT_INVENTORY_MISMATCH"
      outcome.detail = "export manifest entry is not an object"
      return
    result.entries.add e

proc listBundleFiles(bundleDir: string; outcome: var VerifyOutcome): HashSet[string] {.
    raises: [CatchableError], axiomEffect: IOEffect.} =
  result = initHashSet[string]()
  for kind, path in walkDir(bundleDir):
    let name = extractFilename(path)
    if kind != pcFile:
      outcome.codes.add("CERT_INVENTORY_MISMATCH")
      outcome.reasonCode = "CERT_INVENTORY_MISMATCH"
      outcome.detail = "non-regular file in export set: " & name
      return
    if name == ExportManifestName or name == ExportInventoryName:
      result.incl name
    elif name.endsWith(".json") and name.len > 5 and
        isLowerHex64(name[0 ..< name.len - 5]):
      result.incl name
    else:
      outcome.codes.add("CERT_INVENTORY_MISMATCH")
      outcome.reasonCode = "CERT_INVENTORY_MISMATCH"
      outcome.detail = "unexpected file in export set: " & name
      return

proc readInventory(bundleDir: string; outcome: var VerifyOutcome): seq[string] {.
    raises: [CatchableError], axiomEffect: IOEffect.} =
  let path = bundleDir / ExportInventoryName
  if not fileExists(path):
    outcome.codes.add("CERT_INVENTORY_MISMATCH")
    outcome.reasonCode = "CERT_INVENTORY_MISMATCH"
    outcome.detail = "inventory not found: " & path
    return @[]
  var seen = initHashSet[string]()
  var prev = ""
  for line in readFile(path).splitLines():
    if line.len == 0: continue
    if seen.contains(line):
      outcome.codes.add("CERT_INVENTORY_MISMATCH")
      outcome.reasonCode = "CERT_INVENTORY_MISMATCH"
      outcome.detail = "duplicate inventory entry: " & line
      return @[]
    if prev.len > 0 and cmp(prev, line) >= 0:
      outcome.codes.add("CERT_INVENTORY_MISMATCH")
      outcome.reasonCode = "CERT_INVENTORY_MISMATCH"
      outcome.detail = "inventory is not sorted: " & prev & " >= " & line
      return @[]
    seen.incl line
    result.add line
    prev = line

func verifyBundleReferences(parsed: ParsedExport; files: HashSet[string]):
    tuple[ok: bool; code: string; detail: string] {.raises: [CatchableError].} =
  result.ok = true
  var referenced = initHashSet[string]()
  for e in parsed.entries:
    let f = e.getOrDefault("certificateFile")
    if f.isNil or f.kind == JNull: continue
    if f.kind != JString:
      result.ok = false
      result.code = "CERT_INVENTORY_MISMATCH"
      result.detail = "certificateFile is not a string/null"
      return
    let name = f.getStr("")
    if not files.contains(name):
      result.ok = false
      result.code = "CERT_INVENTORY_MISMATCH"
      result.detail = "manifest references a missing body: " & name
      return
    if referenced.contains(name):
      result.ok = false
      result.code = "CERT_INVENTORY_MISMATCH"
      result.detail = "body referenced by more than one entry: " & name
      return
    referenced.incl name
  for name in files:
    if name == ExportManifestName or name == ExportInventoryName: continue
    if not referenced.contains(name):
      result.ok = false
      result.code = "CERT_INVENTORY_MISMATCH"
      result.detail = "body is not referenced by the manifest: " & name
      return

func verifyBundleScope(parsed: ParsedExport; declaredTargets: seq[string]):
    tuple[ok: bool; code: string; detail: string] {.raises: [CatchableError].} =
  result.ok = true
  var effectiveScope: seq[string] = @[]
  if not parsed.scopeNode.isNil:
    for t in arrayField(parsed.scopeNode, "targets"):
      if t.kind != JString or t.getStr("").len == 0:
        result.ok = false
        result.code = "CERT_INVENTORY_MISMATCH"
        result.detail = "scope target is not a non-empty string"
        return
      effectiveScope.add t.getStr("")
  if declaredTargets.len > 0:
    var expected: seq[string] = @[]
    for t in declaredTargets:
      let trimmed = t.strip()
      if trimmed.len == 0 or trimmed.find("::") <= 0:
        result.ok = false
        result.code = "CERT_INVENTORY_MISMATCH"
        result.detail = "declared target is not <modulePath>::<functionName>: " & t
        return
      if trimmed notin expected: expected.add trimmed
    expected.sort(proc(a, b: string): int = cmp(a, b))
    var actual = effectiveScope
    actual.sort(proc(a, b: string): int = cmp(a, b))
    if actual != expected:
      result.ok = false
      result.code = "CERT_SCOPE_MISMATCH"
      result.detail = "bundle scope does not equal the declared target set"
      return
    for t in expected:
      let sep = t.rfind("::")
      let mp = t[0 ..< sep]
      let fn = t[sep + 2 .. ^1]
      var entry: JsonNode = nil
      for e in parsed.entries:
        if safeStr(e, "modulePath") == mp and safeStr(e, "functionName") == fn:
          entry = e
          break
      if entry.isNil:
        result.ok = false
        result.code = "CERT_SCOPE_MISMATCH"
        result.detail = "declared target is absent from the bundle: " & t
        return
      let status = safeStr(entry, "status")
      # A scoped claim is either a verified-status entry or a claim-bound
      # negative certificate (certRed). The negative body is validated as a
      # real witness after body load (pass 4); candidates such as
      # certZ3Candidate are never claims.
      if not isVerifiedCertificateStatus(status):
        if status != "certRed":
          result.ok = false
          result.code = "CERT_STATUS_MISMATCH"
          result.detail = "declared target is not a verified claim: " & t
          return
        let cf = entry.getOrDefault("certificateFile")
        if cf.isNil or cf.kind != JString or cf.getStr("").len == 0:
          result.ok = false
          result.code = "CERT_BODY_MISSING"
          result.detail = "declared negative target has no certificate body: " & t
          return

proc loadBundleBodies(bundleDir: string; parsed: ParsedExport;
    bodyCache: var Table[string, tuple[raw: string; node: JsonNode]]):
    tuple[ok: bool; code: string; detail: string] {.raises: [CatchableError], axiomEffect: IOEffect.} =
  result.ok = true
  for e in parsed.entries:
    let f = e.getOrDefault("certificateFile")
    if f.isNil or f.kind == JNull: continue
    let name = f.getStr("")
    if bodyCache.hasKey(name): continue
    let raw = readFile(bundleDir / name)
    var node: JsonNode
    try:
      node = parseJson(raw)
    except CatchableError:
      result.ok = false
      result.code = "CERT_INVENTORY_MISMATCH"
      result.detail = "certificate body is not valid JSON: " & name
      return
    if node.isNil or node.kind != JObject:
      result.ok = false
      result.code = "CERT_INVENTORY_MISMATCH"
      result.detail = "certificate body is not a JSON object: " & name
      return
    bodyCache[name] = (raw: raw, node: node)
    let recorded = safeStr(e, "certificateSha256")
    if recorded.len == 0 or recorded != sha256Hex(raw):
      result.ok = false
      result.code = "CERT_DIGEST_MISMATCH"
      result.detail = "certificate body hash mismatch: " & name
      return

func verifyBundleProjections(parsed: ParsedExport;
    bodyCache: Table[string, tuple[raw: string; node: JsonNode]]):
    tuple[ok: bool; code: string; detail: string] {.raises: [CatchableError].} =
  result.ok = true
  for e in parsed.entries:
    let name = safeStr(e, "certificateFile")
    if name.len == 0:
      if hasString(e, "recomputedStatus") or hasString(e, "certificateSha256"):
        result.ok = false
        result.code = "CERT_PROJECTION_MISMATCH"
        result.detail = "entry without body carries a body projection"
        return
      continue
    if not bodyCache.hasKey(name): continue
    let node = bodyCache[name].node
    let entryMp = safeStr(e, "modulePath")
    let entryFn = safeStr(e, "functionName")
    let carrier = safeStr(e, "carrierName")
    let bodyMp = safeStr(node, "modulePath")
    let bodyFn = safeStr(node, "functionName")
    let fnMatches = bodyFn == entryFn or
      (carrier.len > 0 and carrier != entryFn and bodyFn == carrier)
    if bodyMp != entryMp or not fnMatches:
      result.ok = false
      result.code = "CERT_INVENTORY_MISMATCH"
      result.detail = "certificate body identity does not match manifest entry: " &
        name & " (entry=" & entryMp & "::" & entryFn &
        (if carrier.len > 0: " carrier=" & carrier else: "") &
        " body=" & bodyMp & "::" & bodyFn & ")"
      return
    let claimNode = objectField(node, "claim")
    if not claimNode.isNil:
      let claimMp = safeStr(claimNode, "modulePath")
      let claimFn = safeStr(claimNode, "functionName")
      if (claimMp.len > 0 and claimMp != safeStr(node, "modulePath")) or
          (claimFn.len > 0 and claimFn != safeStr(node, "functionName")):
        result.ok = false
        result.code = "CERT_INVENTORY_MISMATCH"
        result.detail = "certificate claim identity does not match body identity: " & name
        return
    if safeStr(e, "status") == "certRed":
      let witnessProblem = negativeCertificateProblem(node)
      if witnessProblem.len > 0:
        result.ok = false
        result.code = "CERT_STATUS_MISMATCH"
        result.detail = "certRed negative certificate body is invalid: " & name &
          ": " & witnessProblem
        return
    let recomputed = recomputedStatusOf(node)
    let recorded = safeStr(e, "recomputedStatus")
    if recorded != recomputed:
      result.ok = false
      result.code = "CERT_STATUS_MISMATCH"
      result.detail = "recomputedStatus mismatch for " & name & ": recorded='" &
        recorded & "' recomputed='" & recomputed & "'"
      return
    let status = safeStr(e, "status")
    if isVerifiedCertificateStatus(status) and status != recomputed:
      result.ok = false
      result.code = "CERT_STATUS_MISMATCH"
      result.detail = "verified status " & status & " != recomputed " & recomputed &
        " for " & name
      return
    let recordedTheorem = e.getOrDefault("theoremIdentity")
    let theorem = theoremIdentityOf(node)
    let theoremMatches =
      if recordedTheorem.isNil or recordedTheorem.kind == JNull:
        theorem.len == 0
      else:
        recordedTheorem.kind == JString and recordedTheorem.getStr("") == theorem
    if not theoremMatches:
      result.ok = false
      result.code = "CERT_PROJECTION_MISMATCH"
      result.detail = "theoremIdentity projection mismatch for " & name
      return

func verifyBundleObservations(verifiedEntries: seq[JsonNode];
    bodyCache: Table[string, tuple[raw: string; node: JsonNode]]):
    tuple[ok: bool; code: string; detail: string] {.raises: [CatchableError].} =
  result.ok = true
  for e in verifiedEntries:
    let name = safeStr(e, "certificateFile")
    if not bodyCache.hasKey(name): continue
    let node = bodyCache[name].node
    let recorded = objectField(e, "axiomObservation")
    let recordedStatus = if recorded.isNil: "" else: safeStr(recorded, "status")
    let recomputed = axiomObservationStatus(node)
    if recordedStatus != recomputed:
      result.ok = false
      result.code = "AXIOM_OBSERVATION_MISSING"
      result.detail = "axiomObservation projection mismatch for " & name & ": recorded='" &
        recordedStatus & "' recomputed='" & recomputed & "'"
      return
    if leanEvidencePresent(node) and recomputed != "observed":
      result.ok = false
      result.code = "AXIOM_OBSERVATION_MISSING"
      result.detail = "Lean-dependent verified entry has no axiom observation: " & name
      return
    if not recorded.isNil and recomputed == "observed":
      let recNames = recorded.getOrDefault("names")
      let names = axiomObservationNames(node)
      var matches = not recNames.isNil and recNames.kind == JArray and
        recNames.len == names.len
      if matches:
        for i in 0 ..< names.len:
          if recNames[i].kind != JString or recNames[i].getStr("") != names[i]:
            matches = false
            break
      if not matches:
        result.ok = false
        result.code = "CERT_PROJECTION_MISMATCH"
        result.detail = "axiomObservation names projection mismatch for " & name
        return

proc verifyBundle*(bundleDir: string; closureMode: bool = false;
                   projectRoot: string = "";
                   declaredTargets: seq[string] = @[]): VerifyOutcome {.
    raises: [CatchableError], axiomEffect: IOEffect.} =
  ## Contract sec 3.1 priority order. The first failing pass is the reasonCode;
  ## later passes are not evaluated (targeted negative controls need a
  ## deterministic code, not the first incidental digest error).
  result = VerifyOutcome(ok: false, reasonCode: "", codes: @[], detail: "",
    digest: "", bodiesPresent: false, entryCount: 0, closure: "not-claimed",
    environmentError: false)

  var parsed = parseExportManifest(bundleDir, result)
  if result.reasonCode.len > 0: return
  result.entryCount = parsed.entries.len
  result.digest = parsed.digest

  # Pass 1 - inventory exact match (files vs manifest references vs inventory).
  var files = listBundleFiles(bundleDir, result)
  if result.reasonCode.len > 0: return
  var inventory = readInventory(bundleDir, result)
  if result.reasonCode.len > 0: return
  var invSet = initHashSet[string]()
  for line in inventory: invSet.incl line
  if invSet != files:
    result.codes.add("CERT_INVENTORY_MISMATCH")
    result.reasonCode = "CERT_INVENTORY_MISMATCH"
    result.detail = "inventory does not match export set"
    return
  let refCheck = verifyBundleReferences(parsed, files)
  if not refCheck.ok:
    result.codes.add(refCheck.code)
    result.reasonCode = refCheck.code
    result.detail = refCheck.detail
    return

  # Pass 1a - claim scope (contract sec 2.2b). When the consumer knows the
  # declared proposition set, the bundle must claim exactly that set; a
  # bundle that silently narrows or widens the claim fails closed. Every
  # declared target must resolve to a body-backed verified entry.
  let scopeCheck = verifyBundleScope(parsed, declaredTargets)
  if not scopeCheck.ok:
    result.codes.add(scopeCheck.code)
    result.reasonCode = scopeCheck.code
    result.detail = scopeCheck.detail
    return

  var verifiedEntries: seq[JsonNode] = @[]

  # Pass 2 - verified entries require a body.
  for e in parsed.entries:
    let status = safeStr(e, "status")
    if isVerifiedCertificateStatus(status):
      verifiedEntries.add e
      let f = e.getOrDefault("certificateFile")
      if f.isNil or f.kind == JNull or f.getStr("").len == 0:
        result.codes.add("CERT_BODY_MISSING")
        result.reasonCode = "CERT_BODY_MISSING"
        result.detail = "verified entry without certificate body: " &
          safeStr(e, "modulePath") & "::" & safeStr(e, "functionName")
        return

  # Pass 2b - a bundle whose entries carry zero certificate bodies is never a
  # claim. The producer invariant forbids emitting one (CERT_NO_BODY_FOR_TARGET
  # on export); the consumer rejects the same shape with the same code.
  var bodyBackedEntries = 0
  for e in parsed.entries:
    let f = e.getOrDefault("certificateFile")
    if not f.isNil and f.kind == JString and f.getStr("").len > 0:
      inc bodyBackedEntries
  if bodyBackedEntries == 0:
    result.codes.add("CERT_NO_BODY_FOR_TARGET")
    result.reasonCode = "CERT_NO_BODY_FOR_TARGET"
    result.detail = "export bundle carries zero certificate bodies"
    return
  result.bodiesPresent = true

  # Pass 3 - raw body bytes hash.
  var bodyCache = initTable[string, tuple[raw: string; node: JsonNode]]()
  let bodyLoad = loadBundleBodies(bundleDir, parsed, bodyCache)
  if not bodyLoad.ok:
    result.codes.add(bodyLoad.code)
    result.reasonCode = bodyLoad.code
    result.detail = bodyLoad.detail
    return

  # Pass 4 - status/tier projection + recorded projection consistency.
  let projectionCheck = verifyBundleProjections(parsed, bodyCache)
  if not projectionCheck.ok:
    result.codes.add(projectionCheck.code)
    result.reasonCode = projectionCheck.code
    result.detail = projectionCheck.detail
    return

  # Pass 5 - engine closure (producer-only; consumer checks the recorded binding).
  if closureMode:
    result.closure = "executed"
    for e in verifiedEntries:
      let name = safeStr(e, "certificateFile")
      let res = verifyCertificateClosure(bundleDir / name, projectRoot)
      case res.status
      of ccsPass:
        discard
      of ccsJournalBindingAbsent, ccsJournalRequired:
        result.codes.add("CERT_INTEGRITY_FAILED")
        result.reasonCode = "CERT_INTEGRITY_FAILED"
        result.environmentError = true
        result.detail = "closure unavailable for " & name & ": " & res.detail
        return
      else:
        result.codes.add("CERT_INTEGRITY_FAILED")
        result.reasonCode = "CERT_INTEGRITY_FAILED"
        result.detail = "closure failed for " & name & ": " & res.detail
        return

  # Pass 6 - axiom observation policy.
  let observationCheck = verifyBundleObservations(verifiedEntries, bodyCache)
  if not observationCheck.ok:
    result.codes.add(observationCheck.code)
    result.reasonCode = observationCheck.code
    result.detail = observationCheck.detail
    return

  # Pass 7 — certificate-set digest.
  if result.digest.len == 0:
    result.codes.add("CERT_SET_DIGEST_ABSENT")
    result.reasonCode = "CERT_SET_DIGEST_ABSENT"
    result.detail = "certificateSetDigest is absent"
    return
  var digestNodes = initTable[string, JsonNode]()
  for e in parsed.entries:
    let name = safeStr(e, "certificateFile")
    if name.len == 0: continue
    var d = newJObject()
    d["file"] = %name
    d["sha256"] = fieldOrNull(e, "certificateSha256")
    d["modulePath"] = fieldOrNull(e, "modulePath")
    d["functionName"] = fieldOrNull(e, "functionName")
    if hasString(e, "carrierName"):
      d["carrierName"] = fieldOrNull(e, "carrierName")
    d["status"] = fieldOrNull(e, "status")
    d["recomputedStatus"] = fieldOrNull(e, "recomputedStatus")
    d["theoremIdentity"] = fieldOrNull(e, "theoremIdentity")
    let obs = objectField(e, "axiomObservation")
    d["axiomObservation"] = if obs.isNil: newJNull() else: fieldOrNull(obs, "status")
    digestNodes[name] = d
  var digestFiles: seq[string] = @[]
  for name in digestNodes.keys: digestFiles.add name
  digestFiles.sort(proc(a, b: string): int = cmp(a, b))
  var digestArr = newJArray()
  for f in digestFiles: digestArr.add digestNodes[f]
  var digestInput = newJObject()
  digestInput["schema"] = %ExportSetSchema
  if not parsed.scopeNode.isNil:
    digestInput["scope"] = parsed.scopeNode
  digestInput["certificates"] = digestArr
  let recomputedDigest = sha256Hex(canonicalJsonString(digestInput))
  if recomputedDigest != result.digest:
    result.codes.add("CERT_SET_DIGEST_MISMATCH")
    result.reasonCode = "CERT_SET_DIGEST_MISMATCH"
    result.detail = "certificateSetDigest mismatch: recorded='" & result.digest &
      "' recomputed='" & recomputedDigest & "'"
    return

  result.digest = recomputedDigest
  result.ok = true

# ─── CLI surfaces ───────────────────────────────────────────────────────

proc loadProposalTargets(path: string; targets: var seq[string]): string {.
    raises: [CatchableError].} =
  ## Reads the admission proposals artifact and returns its declared
  ## `propositions[].target` set (`modulePath::functionName`). Fail-closed:
  ## an unreadable file, a non-array propositions field, or an empty target
  ## set is an error the caller must report (never a silent unscoped export).
  if not fileExists(path):
    return "proposals file not found: " & path
  var root: JsonNode
  try:
    root = parseJson(readFile(path))
  except CatchableError as e:
    return "proposals file unreadable: " & e.msg
  let props = arrayField(root, "propositions")
  if props.isNil:
    return "proposals file has no propositions[] array"
  for p in props:
    if p.kind != JObject: continue
    let t = safeStr(p, "target")
    if t.len == 0: continue
    if t.find("::") <= 0:
      return "proposals target is not <modulePath>::<functionName>: " & t
    if t notin targets: targets.add t
  if targets.len == 0:
    return "proposals file declares no targets"
  ""

func defaultVaultDir(): string {.raises: [].} =
  let state = getAxiomEnv(evStateDir, "")
  if state.len > 0: state / "build" / "certificates"
  else: "build" / "certificates"

proc runCertExportCli*(args: seq[string]): int {.
    raises: [CatchableError], axiomEffect: IOEffect.} =
  ## `ax cert export --vault <dir> --out <artifact-root> [--json]`
  var vaultDir = ""
  var outRoot = ""
  var asJson = false
  var targets: seq[string] = @[]
  var i = 0
  while i < args.len:
    if args[i] == "--vault" and i + 1 < args.len:
      vaultDir = args[i + 1]
      inc i
    elif args[i] == "--out" and i + 1 < args.len:
      outRoot = args[i + 1]
      inc i
    elif args[i] == "--proposals" and i + 1 < args.len:
      let err = loadProposalTargets(args[i + 1], targets)
      if err.len > 0:
        echo "[cert] Export: FAIL — CERT_INVENTORY_MISMATCH: " & err
        return 2
      inc i
    elif args[i] == "--target" and i + 1 < args.len:
      let t = args[i + 1].strip()
      if t.len == 0 or t.find("::") <= 0:
        echo "[cert] Export: FAIL — CERT_INVENTORY_MISMATCH: declared target is not <modulePath>::<functionName>: " & args[i + 1]
        return 2
      if t notin targets: targets.add t
      inc i
    elif args[i] == "--json":
      asJson = true
    else:
      echo "Usage: ax cert export [--vault <dir>] --out <artifact-root> [--proposals <file> | --target <module::function> ...] [--json]"
      return 2
    inc i
  if outRoot.len == 0:
    echo "Usage: ax cert export [--vault <dir>] --out <artifact-root> [--proposals <file> | --target <module::function> ...] [--json]"
    return 2
  if vaultDir.len == 0: vaultDir = defaultVaultDir()

  let outcome = exportToDir(vaultDir, outRoot, targets)
  if asJson:
    var j = newJObject()
    j["schema"] = %"axiom.cert-export.v1"
    j["verdict"] = %(if outcome.ok: "PASS" else: "FAIL")
    j["certificateSetDigest"] = stringOrNull(outcome.digest)
    j["certificateCount"] = %outcome.certCount
    var diags = newJArray()
    for c in outcome.codes: diags.add(%c)
    j["diagnostics"] = diags
    echo $j
  elif outcome.ok:
    echo "[cert] Export: PASS — " & $outcome.certCount & " certificate(s), digest " &
      outcome.digest
  else:
    echo "[cert] Export: FAIL — " & outcome.codes.join(", ") & ": " & outcome.detail
  if outcome.ok: 0 else: 1

proc runCertVerifyExportCli*(args: seq[string]): int {.
    raises: [CatchableError], axiomEffect: IOEffect.} =
  ## `ax cert verify-export --bundle <artifact-root>/vault [--closure --project <subject>] [--json]`
  var bundleDir = ""
  var projectRoot = ""
  var closureMode = false
  var asJson = false
  var targets: seq[string] = @[]
  var i = 0
  while i < args.len:
    if args[i] == "--bundle" and i + 1 < args.len:
      bundleDir = args[i + 1]
      inc i
    elif args[i] == "--project" and i + 1 < args.len:
      projectRoot = args[i + 1]
      inc i
    elif args[i] == "--proposals" and i + 1 < args.len:
      let err = loadProposalTargets(args[i + 1], targets)
      if err.len > 0:
        echo "[cert] Verify-export: FAIL — CERT_INVENTORY_MISMATCH: " & err
        return 2
      inc i
    elif args[i] == "--target" and i + 1 < args.len:
      let t = args[i + 1].strip()
      if t.len == 0 or t.find("::") <= 0:
        echo "[cert] Verify-export: FAIL — CERT_INVENTORY_MISMATCH: declared target is not <modulePath>::<functionName>: " & args[i + 1]
        return 2
      if t notin targets: targets.add t
      inc i
    elif args[i] == "--closure":
      closureMode = true
    elif args[i] == "--json":
      asJson = true
    else:
      echo "Usage: ax cert verify-export --bundle <dir> [--closure --project <dir>] [--proposals <file> | --target <module::function> ...] [--json]"
      return 2
    inc i
  if bundleDir.len == 0:
    echo "Usage: ax cert verify-export --bundle <dir> [--closure --project <dir>] [--proposals <file> | --target <module::function> ...] [--json]"
    return 2

  let outcome = verifyBundle(bundleDir, closureMode, projectRoot, targets)
  if asJson:
    var j = newJObject()
    j["schema"] = %ExportVerifySchema
    j["verdict"] = %(if outcome.ok: "PASS" else: "FAIL")
    j["reasonCode"] = stringOrNull(outcome.reasonCode)
    var codes = newJArray()
    for c in outcome.codes: codes.add(%c)
    j["codes"] = codes
    j["certificateSetDigest"] = stringOrNull(outcome.digest)
    j["certificateBodiesPresent"] = %outcome.bodiesPresent
    j["entryCount"] = %outcome.entryCount
    j["closure"] = %outcome.closure
    echo $j
  elif outcome.ok:
    echo "[cert] Verify-export: PASS — " & $outcome.entryCount & " entries, digest " &
      outcome.digest & " (closure=" & outcome.closure & ")"
  else:
    echo "[cert] Verify-export: FAIL — " & outcome.reasonCode & ": " & outcome.detail
  if outcome.ok: 0
  elif outcome.environmentError: 2
  else: 1

{.pop.}
