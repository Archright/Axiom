import core/trusted/layer_declaration
axiomLayer "trusted"
{.push raises: [].}

## SpecificationArtifact is the spec's identity/authority record.
## Its identity (SpecID) is INDEPENDENT of source/IR/semantic-profile hashes —
## each is its own artifact's identity. Derived as
## SpecID = H(canonicalSpecIR, origin, ruleVersion).
##
## soMined (LLM/auto) specs are NOT authorized for V1 verification input
## (per policy). Only soExplicit and soCanonicalDerived are authorized.
##
## canonicalSpecIR uses seq[string] (a canonical serialization of
## pre/postcondition IR expressions) rather than importing the heavy IR
## module. This keeps the module self-contained and compilable as a
## CONTRACT/view type; real IRExpr threading happens in Phase 3.

import std/algorithm
import std/json
import std/strutils
import core/crypto/hash_kernel
import core/results
import core/trusted/axiom_ir

type
  SpecOrigin* = enum
    ## Maps to CandidateEvidenceSource:
    ##   soExplicit         -> cesUser
    ##   soCanonicalDerived -> cesSynthesizer
    ##   soMined            -> cesSolver (LLM/auto — NOT authorized for V1)
    soExplicit
    soCanonicalDerived
    soMined

  SpecificationArtifact* = object
    canonicalSpecIR*: seq[string]   ## canonical serialized pre/post conditions (identity)
    rawPreConditions*: seq[IRExpr]  ## ORIGINAL IRExpr preserved (no reconstruction)
    rawPostConditions*: seq[IRExpr] ## ORIGINAL IRExpr preserved (no reconstruction)
    typedClaimRoleDigest*: string   ## role-aware digest over typedClaims ("" = legacy overlay)
    origin*: SpecOrigin
    ruleId*: string
    ruleVersion*: string

  SpecID* = string                 ## SHA-256 hex digest of canonical spec identity

func specIdentity*(spec: SpecificationArtifact): SpecID {.raises: [].} =
  let sortedIR = spec.canonicalSpecIR.sorted()
  var data = sortedIR.join("|") & "|" & $ord(spec.origin) & "|" & spec.ruleVersion
  if spec.typedClaimRoleDigest.len > 0:
    data.add("|typedRole=" & spec.typedClaimRoleDigest)
  sha256Hex(data)

func isAuthorizedForVerification*(origin: SpecOrigin): bool {.raises: [].} =
  ## true only for soExplicit and soCanonicalDerived; soMined is NOT
  ## authorized for V1 verification input per policy.
  origin in {soExplicit, soCanonicalDerived}

func `==`*(a, b: SpecificationArtifact): bool {.raises: [].} =
  a.canonicalSpecIR == b.canonicalSpecIR and
  a.typedClaimRoleDigest == b.typedClaimRoleDigest and
  a.origin == b.origin and
  a.ruleId == b.ruleId and
  a.ruleVersion == b.ruleVersion

func `$`*(spec: SpecificationArtifact): string {.raises: [].} =
  "SpecificationArtifact(ruleId=" & spec.ruleId &
  ", ruleVersion=" & spec.ruleVersion &
  ", origin=" & $spec.origin &
  ", specIdentity=" & spec.specIdentity &
  ")"

type TypedClaimSpec = object
  canonicalSpecIR: seq[string]
  rawPreConditions: seq[IRExpr]
  rawPostConditions: seq[IRExpr]
  typedClaimRoleDigest: string

func parseTypedClaimNode(node: JsonNode; index: int;
    role: var string; expr: var IRExpr): string {.raises: [].} =
  ## Validate one typedClaims entry; returns "" on success, error text on refusal.
  if node.kind != JObject:
    return "spec overlay: typedClaims[" & $index & "] must be an object"
  role = node{"role"}.getStr("")
  if role != "pre" and role != "post":
    return "spec overlay: typedClaims[" & $index & "].role must be pre or post"
  let item = node{"ir"}
  if item.isNil or item.kind != JString or item.getStr("").len == 0:
    return "spec overlay: typedClaims[" & $index & "].ir must be a non-empty string"
  let text = item.getStr("")
  var pos = 0
  expr = parseIRExpr(text, pos)
  if expr == nil or pos != text.len:
    return "spec overlay: typedClaims[" & $index & "].ir is not a complete canonical IRExpr (quantifiers are unsupported in axiom_ir)"
  recomputeTyp(expr)
  if expr.typ == nil or expr.typ.kind != irtBool:
    return "spec overlay: typedClaims[" & $index & "].ir must be Bool-typed"
  if serializeIRExpr(expr) != text:
    return "spec overlay: typedClaims[" & $index & "].ir must be canonical serializeIRExpr output"
  if text.contains("boUnsupported"):
    return "spec overlay: typedClaims[" & $index & "].ir uses unsupported operator boUnsupported"
  ""

func parseTypedClaims(typedNode, irNode: JsonNode):
    Result[TypedClaimSpec, string] {.raises: [].} =
  if typedNode.kind != JArray or typedNode.len == 0:
    return err("spec overlay: typedClaims must be a non-empty array")
  var collected = TypedClaimSpec()
  var roleLines: seq[string] = @[]
  for i in 0 ..< typedNode.len:
    var role = ""
    var expr: IRExpr = nil
    let problem = parseTypedClaimNode(typedNode[i], i, role, expr)
    if problem.len > 0:
      return err(problem)
    if role == "pre": collected.rawPreConditions.add(expr)
    else: collected.rawPostConditions.add(expr)
    let canon = serializeIRExpr(expr)
    collected.canonicalSpecIR.add(canon)
    roleLines.add(role & ":" & canon)
  roleLines.sort()
  collected.typedClaimRoleDigest = sha256Hex(roleLines.join("|"))
  if not irNode.isNil:
    if irNode.kind != JArray or irNode.len != collected.canonicalSpecIR.len:
      return err("spec overlay: canonicalSpecIR must match typedClaims when both are present")
    for i in 0 ..< irNode.len:
      let node = irNode[i]
      if node.kind != JString or node.getStr("") != collected.canonicalSpecIR[i]:
        return err("spec overlay: canonicalSpecIR[" & $i & "] must equal the typedClaims canonical serialization")
  ok(collected)

func parseLegacySpecIR(irNode: JsonNode): Result[seq[string], string] {.raises: [].} =
  if irNode.isNil or irNode.kind != JArray or irNode.len == 0:
    return err("spec overlay: canonicalSpecIR must be a non-empty array")
  var ir: seq[string] = @[]
  for node in irNode:
    if node.kind != JString or node.getStr("").len == 0:
      return err("spec overlay: canonicalSpecIR entries must be non-empty strings")
    ir.add(node.getStr(""))
  ok(ir)

func explicitSpecFromOverlay*(overlay: JsonNode): Result[SpecificationArtifact, string] {.
  raises: [].} =
  ## Out-of-tree spec overlay (config/spec/*.json, Axiom-owned) ->
  ## SpecificationArtifact. The origin is PINNED to soExplicit.
  ##
  ## Legacy overlays carry canonicalSpecIR strings. Typed overlays add
  ## typedClaims: [{role: "pre"|"post", ir: "<canonical serializeIRExpr>"}].
  ## Each typed claim must parse as one complete canonical Bool-typed IRExpr
  ## (quantifiers and boUnsupported are rejected) and populates raw pre/post;
  ## the role-aware digest enters specIdentity so pre/post swaps cannot collide.
  if overlay.isNil or overlay.kind != JObject:
    return err("spec overlay: not a JSON object")
  if overlay{"specOrigin"}.getStr("") != $soExplicit:
    return err("spec overlay: specOrigin must be soExplicit (fail-closed)")
  let ruleId = overlay{"ruleId"}.getStr("")
  let ruleVersion = overlay{"ruleVersion"}.getStr("")
  if ruleId.len == 0 or ruleVersion.len == 0:
    return err("spec overlay: ruleId and ruleVersion are required")
  let typedNode = overlay{"typedClaims"}
  let irNode = overlay{"canonicalSpecIR"}
  var ir: seq[string] = @[]
  var rawPre: seq[IRExpr] = @[]
  var rawPost: seq[IRExpr] = @[]
  var roleDigest = ""
  if not typedNode.isNil:
    let typedRes = parseTypedClaims(typedNode, irNode)
    if typedRes.isErr(): return err(typedRes.error)
    ir = typedRes.get().canonicalSpecIR
    rawPre = typedRes.get().rawPreConditions
    rawPost = typedRes.get().rawPostConditions
    roleDigest = typedRes.get().typedClaimRoleDigest
  else:
    let legacyRes = parseLegacySpecIR(irNode)
    if legacyRes.isErr(): return err(legacyRes.error)
    ir = legacyRes.get()
  ok(SpecificationArtifact(
    canonicalSpecIR: ir,
    rawPreConditions: rawPre,
    rawPostConditions: rawPost,
    typedClaimRoleDigest: roleDigest,
    origin: soExplicit,
    ruleId: ruleId,
    ruleVersion: ruleVersion))
{.pop.}