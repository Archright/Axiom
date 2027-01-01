import core/trusted/layer_declaration
axiomLayer "presentation"
{.push raises: [CatchableError].}
# axiomIoBoundary

## Capability CLI — `ax capability`: the machine-readable capability
## disclosure surface (byo_agent_proposition_contract.md §11). The output is
## a runtime PROJECTION of the committed catalog (config/spec — the single
## spec-document authority) + the engine's dispatch truth
## (`laneDispatchEquipped` — flipped adapter path or legacy chain arm path);
## this command never decides a capability, it discloses one. It requires no
## subject and no AXIOM_STATE_DIR — a pure catalog+engine query.
##
## Four concepts are disclosed as DISTINCT machine-readable fields and are
## never conflated (ADR-0107 + 2027-01-01 #1745 amendment):
##   - laneFamily: the reusable lane family discriminator, derived from
##     `entry.capability` (same closed spelling as `laneClass`);
##   - adapterEquipped: the adapter/dispatch truth from
##     `laneDispatchEquipped(entry)`; legacy `status` mirrors it;
##   - subjectReachable / subjectReachableReason: whether the declared
##     subject symbols are reachable by the verification frontier — derived
##     from the document's optional `subject.symbolKinds` declaration through
##     the closed pre-sieve symbol-kind vocabulary (core/parser_utils, the
##     same SSOT `sieve/sieve_rules.evaluateSymbolValidity` consumes).
##     `false` with reason "subject-symbol-kind-unsupported" when a declared
##     symbol is a non-routine kind the pre-sieve blocks; `true` when all
##     declared kinds are executable routines; JSON null when undeclared
##     (never invented). adapterEquipped/status are unchanged — an equipped
##     adapter does not imply the subject symbol is reachable;
##   - subjectInstance: the subject-bound binding identity, projected
##     read-only from the registry entry and its declared `subject` block.
##
## Output: {"axiomVersion": <axiomVersionWithPrefix>, "capabilities": [
##   {"specId": …, "status": "EQUIPPED" | "NOT_EQUIPPED",
##    "laneClass": <capability spelling>, "specRelPath": <registry identity>}]}
## Each entry additionally carries "laneFamily", "adapterEquipped",
## "subjectReachable", "subjectReachableReason", and "subjectInstance"
## (specRelPath, specId, ruleId, precedence, presence, plus the declared
## subject fields repository, commit, module, symbols, sourceLines,
## blobSha256; absent fields are JSON null, never invented).
## Top-level "laneFamilies" groups specRelPath values by family (derived, not
## authoritative); per-entry fields and registry order are authoritative.

import std/[algorithm, json, options]
import cli/axiom_engine
import cli/cli_outcome
import cli/external_subject_registry
import cli/version
import core/axiom_pragmas
import core/parser_utils # classifySymbolKeyword / closed symbol-kind vocabulary SSOT
import core/results

const subjectSymbolKindUnsupported = "subject-symbol-kind-unsupported"
  ## Closed subjectReachableReason code: at least one declared subject symbol
  ## carries a pre-sieve non-routine declaration keyword (template, macro,
  ## type, const, var, let) the verification frontier cannot reach.

const subjectDeclaredFields = ["repository", "commit", "module", "symbols",
                               "sourceLines", "blobSha256"]
  ## The `subject` block fields a spec document may declare. An absent or
  ## wrongly-typed field projects as JSON null; values are never invented.

func declaredSubjectField(subjectNode: JsonNode; field: string): JsonNode {.
    raises: [].} =
  ## Read-only projection of one declared `subject` field from the raw
  ## document. A shape mismatch is null (fail-closed, no coercion).
  result = newJNull()
  if subjectNode.isNil or subjectNode.kind != JObject:
    return
  let value = subjectNode{field}
  if value.isNil:
    return
  if field == "symbols":
    if value.kind == JArray:
      var symbols = newJArray()
      for item in value:
        if item.kind != JString:
          return newJNull()
        symbols.add(%item.getStr())
      return symbols
    return
  if value.kind == JString:
    return %value.getStr()

func subjectInstanceJson(entry: RegistryEntry): JsonNode {.raises: [].} =
  ## Subject-bound instance identity for one registry entry: registry-derived
  ## identity keys first, then the document's own declared subject fields.
  let subjectNode =
    if entry.raw.isNil or entry.raw.kind != JObject: newJNull()
    else: entry.raw{"subject"}
  result = %*{
    "specRelPath": entry.specRelPath,
    "specId": entry.specId,
    "ruleId": entry.ruleId,
    "precedence": entry.precedence,
    "presence": $entry.presence}
  for field in subjectDeclaredFields:
    result[field] = declaredSubjectField(subjectNode, field)

func subjectReachability(entry: RegistryEntry):
    tuple[reachable: JsonNode; reason: JsonNode] {.raises: [].} =
  ## Read-only projection of the declared `subject.symbolKinds` map through
  ## the closed pre-sieve symbol-kind vocabulary. JSON null when the document
  ## declares no kind map (never invented); true when every declared kind is
  ## an executable routine keyword; false with the closed reason code when
  ## any declared kind is a non-routine keyword the pre-sieve blocks.
  result = (newJNull(), newJNull())
  let subjectNode =
    if entry.raw.isNil or entry.raw.kind != JObject: newJNull()
    else: entry.raw{"subject"}
  if subjectNode.isNil or subjectNode.kind != JObject:
    return
  let kindsNode = subjectNode{"symbolKinds"}
  if kindsNode.isNil or kindsNode.kind != JObject or kindsNode.len == 0:
    return
  var allRoutine = true
  for _, kindNode in kindsNode:
    if kindNode.kind != JString:
      return
    let classified = classifySymbolKeyword(kindNode.getStr(""))
    if classified.isNone:
      return
    if not classified.get():
      allRoutine = false
  result.reachable = %allRoutine
  if not allRoutine:
    result.reason = %subjectSymbolKindUnsupported

proc capabilityDisclosureJson*(entries: seq[RegistryEntry]): JsonNode {.
    raises: [].} =
  ## Pure projection of the loaded catalog into the disclosure document.
  ## Registry order is preserved; family grouping is derived from the entries.
  var capabilities = newJArray()
  var familyNames: seq[string] = @[]
  for entry in entries:
    let family = $entry.capability
    let equipped = laneDispatchEquipped(entry)
    # issue #1750 `reachability`: whether the LANE DISPATCH can reach the spec
    # at all (adapter equipped + declared intake). This is a different concept
    # from #1745 `subjectReachable` below (whether the declared subject symbol
    # kinds survive the pre-sieve). Both are disclosed; neither substitutes
    # for the other.
    let reachable = equipped
    let reachReason =
      if not equipped: "adapter not equipped (lane dispatch cannot reach this spec)"
      elif entry.subjectIntake.isSome:
        "constructed-only subject intake declared: " &
          entry.subjectIntake.get.mode
      else: "adapter equipped; default routine subject intake"
    # issue #1745 `subjectReachable`: the declared subject symbol kinds judged
    # against the closed pre-sieve vocabulary (JSON null when no kind map is
    # declared -- never invented).
    let reachability = subjectReachability(entry)
    capabilities.add(%*{
      "specId": entry.specId,
      "status": (if equipped: "EQUIPPED" else: "NOT_EQUIPPED"),
      "laneClass": family,
      "specRelPath": entry.specRelPath,
      "laneFamily": family,
      "adapterEquipped": equipped,
      "reachability": {"reachable": reachable, "reason": reachReason},
      "subjectReachable": reachability.reachable,
      "subjectReachableReason": reachability.reason,
      "subjectInstance": subjectInstanceJson(entry)})
    if family notin familyNames:
      familyNames.add(family)
  familyNames.sort()
  var laneFamilies = newJObject()
  for family in familyNames:
    var members = newJArray()
    for entry in entries:
      if $entry.capability == family:
        members.add(%entry.specRelPath)
    laneFamilies[family] = members
  result = %*{
    "axiomVersion": axiomVersionWithPrefix,
    "laneFamilies": laneFamilies,
    "capabilities": capabilities}

proc runCapabilityCli*(args: seq[string]): int {.
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  for arg in args:
    if arg != "--json":
      stderr.writeLine("[AXIOM] ax capability: unknown argument \"" & arg &
        "\" — usage: ax capability [--json]")
      return exitCode(CliOutcome.INVALID_INPUT)
  let catalogRes = loadExternalSubjectRegistry()
  if catalogRes.isErr():
    stderr.writeLine("[AXIOM] ax capability: committed catalog unavailable " &
      "(fail-closed): " & catalogRes.error)
    return exitCode(CliOutcome.INTERNAL_ERROR)
  let disclosure = capabilityDisclosureJson(catalogRes.get.entries)
  echo $disclosure
  return exitCode(CliOutcome.SUCCESS)
{.pop.}
