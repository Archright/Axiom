import core/trusted/layer_declaration
axiomLayer "trusted"
{.push raises: [].}

import std/[algorithm, strutils]
import core/crypto/hash_kernel
import core/trusted/axiom_pragmas_lite
import core/types/results

type
  Stage3SchemaError* = enum
    sseUnknownSchema
    sseInvalidSchemaId
    sseInvalidDigest
    sseInvalidBinding
    sseInvalidRoleScheme
    sseMissingNegativeControl

  Stage3SchemaRecord* = object
    schemaId*: string
    schemaVersion*: int
    splitRuleKind*: string
    requiredPreregistrationFields*: seq[string]
    subObligationRoleScheme*: string
    requiredNegativeControls*: seq[string]
    ownerApprovalRef*: string

  Stage3SchemaRegistryEntry* = object
    record*: Stage3SchemaRecord
    recordDigest*: string

const
  Stage3SchemaRecordDomain* = "AXIOM-STAGE3-SCHEMA-RECORD-V1"
  Stage3ExecutionConfigDomain* = "AXIOM-STAGE3-EXECUTION-CONFIG-V1"
  Stage3PropertyDirectedReductionV1Id* = "stage3.property-directed-reduction.v1"
  Stage3PropertyDirectedReductionV1* = Stage3SchemaRecord(
    schemaId: Stage3PropertyDirectedReductionV1Id,
    schemaVersion: 1,
    splitRuleKind: "property-directed-reduction",
    requiredPreregistrationFields: @[
      "schemaIdentity",
      "propertyIdentity",
      "closureManifest",
      "subObligations",
      "compositionObligation",
      "envelopePolicy",
      "boundsOrAtomicPredicate",
      "negativeControls",
      "ownerApproval"
    ],
    subObligationRoleScheme: "stage3.sub-obligation-role.v1",
    requiredNegativeControls: @[
      "crossSchemaReuse",
      "missingExclusionGround",
      "mutationFailure",
      "noOpSplit",
      "sameInputReplay",
      "statusConversion"
    ],
    ownerApprovalRef: "docs/evidence/stage3_identity_evidence_alignment_owner_approval_2026-12-08.md"
  )
  Stage3SchemaRegistry* = [Stage3PropertyDirectedReductionV1]

func addField(buf: var string; value: string) {.raises: [].} =
  buf.add($value.len)
  buf.add(':')
  buf.add(value)

func addCount(buf: var string; value: int) {.raises: [].} =
  addField(buf, $value)

func sortedUnique(values: openArray[string]): seq[string] {.raises: [].} =
  result = newSeq[string](values.len)
  for i, value in values:
    result[i] = value
  result.sort()
  var writeIndex = 0
  for value in result:
    if writeIndex == 0 or result[writeIndex - 1] != value:
      result[writeIndex] = value
      inc writeIndex
  result.setLen(writeIndex)

func isLowerHexDigest*(value: string): bool {.raises: [], axiomDecision.} =
  if value.len != 64:
    return false
  for c in value:
    if not ((c >= '0' and c <= '9') or (c >= 'a' and c <= 'f')):
      return false
  true

func canonicalStage3SchemaRecord*(record: Stage3SchemaRecord): string {.raises: [].} =
  result = Stage3SchemaRecordDomain
  addField(result, record.schemaId)
  addField(result, $record.schemaVersion)
  addField(result, record.splitRuleKind)
  let fields = sortedUnique(record.requiredPreregistrationFields)
  addCount(result, fields.len)
  for value in fields:
    addField(result, value)
  addField(result, record.subObligationRoleScheme)
  let controls = sortedUnique(record.requiredNegativeControls)
  addCount(result, controls.len)
  for value in controls:
    addField(result, value)
  addField(result, record.ownerApprovalRef)

func stage3SchemaRecordDigest*(record: Stage3SchemaRecord): string {.raises: [].} =
  hash_kernel.sha256Hex(canonicalStage3SchemaRecord(record))

func validateStage3SchemaRecord*(record: Stage3SchemaRecord): Result[void, Stage3SchemaError] {.
    raises: [], axiomDecision.} =
  if record.schemaId.len == 0 or record.schemaVersion <= 0 or
      record.splitRuleKind.len == 0:
    return err(sseInvalidSchemaId)
  if record.subObligationRoleScheme.len == 0:
    return err(sseInvalidRoleScheme)
  if record.requiredNegativeControls.len == 0:
    return err(sseMissingNegativeControl)
  if record.requiredPreregistrationFields.len == 0:
    return err(sseInvalidSchemaId)
  Result[void, Stage3SchemaError](ok: true)

func lookupStage3SchemaRecord*(schemaId: string): Result[Stage3SchemaRegistryEntry, Stage3SchemaError] {.
    raises: [], axiomDecision.} =
  for record in Stage3SchemaRegistry:
    if record.schemaId == schemaId:
      let validation = validateStage3SchemaRecord(record)
      if validation.isErr:
        return err(validation.error)
      return ok(Stage3SchemaRegistryEntry(
        record: record,
        recordDigest: stage3SchemaRecordDigest(record)))
  err(sseUnknownSchema)

func stage3ExecutionConfigDigest*(
    baseExecutionConfigDigest: string;
    schemaId: string;
    propertyId: string;
    subObligationId: string;
    compositionRole: string
): Result[string, Stage3SchemaError] {.raises: [], axiomDecision.} =
  if not isLowerHexDigest(baseExecutionConfigDigest):
    return err(sseInvalidDigest)
  if propertyId.len == 0 or subObligationId.len == 0 or compositionRole.len == 0:
    return err(sseInvalidBinding)
  let lookup = lookupStage3SchemaRecord(schemaId)
  if lookup.isErr:
    return err(lookup.error)
  let entry = lookup.get()
  var canonical = Stage3ExecutionConfigDomain
  addField(canonical, baseExecutionConfigDigest)
  addField(canonical, entry.record.schemaId)
  addField(canonical, entry.recordDigest)
  addField(canonical, propertyId)
  addField(canonical, subObligationId)
  addField(canonical, compositionRole)
  ok(hash_kernel.sha256Hex(canonical))