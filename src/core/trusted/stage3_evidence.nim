import core/trusted/layer_declaration
axiomLayer "trusted"
{.push raises: [].}

import std/[sets]
import core/crypto/hash_kernel
import core/trusted/axiom_pragmas_lite
import core/trusted/stage3_schema_identity
import core/types/results

type
  Stage3NegativeControlResult* = object
    name*: string
    passed*: bool

  Stage3EvidencePackage* = object
    preregistrationCommit*: string
    schemaId*: string
    schemaRecordDigest*: string
    propertyId*: string
    closureManifestDigest*: string
    subObligationIds*: seq[string]
    compositionObligationId*: string
    compositionEvidenceId*: string
    toolchainIdentities*: seq[string]
    commands*: seq[string]
    outputDigests*: seq[string]
    negativeControlResults*: seq[Stage3NegativeControlResult]
    replayRecordId*: string
    ownerApprovalRef*: string
    stage3Executed*: bool
    originalObligation*: string
    ciCoverage*: string
    casWrite*: bool
    runner*: bool

  Stage3EvidenceError* = enum
    seeMissingField
    seeInvalidDigest
    seeUnknownSchema
    seeSchemaDigestMismatch
    seeDuplicateSubObligation
    seeMissingNegativeControl
    seeFailedNegativeControl
    seeForbiddenClaim
    seeOwnerApprovalMismatch

  Stage3EvidenceConformance* = object
    schemaId*: string
    schemaRecordDigest*: string
    packageDigest*: string
    stage3Executed*: bool
    originalObligation*: string
    ciCoverage*: string
    casWrite*: bool
    runner*: bool

const Stage3EvidencePackageDomain = "AXIOM-STAGE3-EVIDENCE-PACKAGE-V1"

func addField(buf: var string; value: string) {.raises: [].} =
  buf.add($value.len)
  buf.add(':')
  buf.add(value)

func addCount(buf: var string; value: int) {.raises: [].} =
  addField(buf, $value)

func isLowerHexCommit(value: string): bool {.raises: [].} =
  if value.len != 40:
    return false
  for c in value:
    if not ((c >= '0' and c <= '9') or (c >= 'a' and c <= 'f')):
      return false
  true

func stage3EvidencePackageDigest*(pkg: Stage3EvidencePackage): string {.raises: [].} =
  var canonical = Stage3EvidencePackageDomain
  addField(canonical, pkg.preregistrationCommit)
  addField(canonical, pkg.schemaId)
  addField(canonical, pkg.schemaRecordDigest)
  addField(canonical, pkg.propertyId)
  addField(canonical, pkg.closureManifestDigest)
  addCount(canonical, pkg.subObligationIds.len)
  for value in pkg.subObligationIds:
    addField(canonical, value)
  addField(canonical, pkg.compositionObligationId)
  addField(canonical, pkg.compositionEvidenceId)
  addCount(canonical, pkg.toolchainIdentities.len)
  for value in pkg.toolchainIdentities:
    addField(canonical, value)
  addCount(canonical, pkg.commands.len)
  for value in pkg.commands:
    addField(canonical, value)
  addCount(canonical, pkg.outputDigests.len)
  for value in pkg.outputDigests:
    addField(canonical, value)
  addCount(canonical, pkg.negativeControlResults.len)
  for value in pkg.negativeControlResults:
    addField(canonical, value.name)
    addField(canonical, $value.passed)
  addField(canonical, pkg.replayRecordId)
  addField(canonical, pkg.ownerApprovalRef)
  addField(canonical, $pkg.stage3Executed)
  addField(canonical, pkg.originalObligation)
  addField(canonical, pkg.ciCoverage)
  addField(canonical, $pkg.casWrite)
  addField(canonical, $pkg.runner)
  hash_kernel.sha256Hex(canonical)

func validateRequiredFields(pkg: Stage3EvidencePackage): Result[void, Stage3EvidenceError] {.
    raises: [], axiomDecision.} =
  if pkg.preregistrationCommit.len == 0 or pkg.schemaId.len == 0 or
      pkg.schemaRecordDigest.len == 0 or pkg.propertyId.len == 0 or
      pkg.closureManifestDigest.len == 0 or pkg.compositionObligationId.len == 0 or
      pkg.compositionEvidenceId.len == 0 or pkg.replayRecordId.len == 0 or
      pkg.ownerApprovalRef.len == 0 or pkg.toolchainIdentities.len == 0 or
      pkg.commands.len == 0 or pkg.outputDigests.len == 0 or
      pkg.negativeControlResults.len == 0 or pkg.subObligationIds.len == 0:
    return err(seeMissingField)
  if not isLowerHexCommit(pkg.preregistrationCommit) or
      not isLowerHexDigest(pkg.schemaRecordDigest) or
      not isLowerHexDigest(pkg.closureManifestDigest):
    return err(seeInvalidDigest)
  for digest in pkg.outputDigests:
    if not isLowerHexDigest(digest):
      return err(seeInvalidDigest)
  Result[void, Stage3EvidenceError](ok: true)

func validateSchemaBinding(pkg: Stage3EvidencePackage): Result[Stage3SchemaRegistryEntry, Stage3EvidenceError] {.
    raises: [], axiomDecision.} =
  let lookup = lookupStage3SchemaRecord(pkg.schemaId)
  if lookup.isErr:
    return err(seeUnknownSchema)
  let entry = lookup.get()
  if entry.recordDigest != pkg.schemaRecordDigest:
    return err(seeSchemaDigestMismatch)
  if entry.record.ownerApprovalRef != pkg.ownerApprovalRef:
    return err(seeOwnerApprovalMismatch)
  ok(entry)

func validateSubObligations(pkg: Stage3EvidencePackage): Result[void, Stage3EvidenceError] {.
    raises: [], axiomDecision.} =
  var seen = initHashSet[string]()
  for value in pkg.subObligationIds:
    if value.len == 0 or seen.contains(value):
      return err(seeDuplicateSubObligation)
    seen.incl(value)
  Result[void, Stage3EvidenceError](ok: true)

func validateNegativeControls(
    pkg: Stage3EvidencePackage;
    entry: Stage3SchemaRegistryEntry
): Result[void, Stage3EvidenceError] {.raises: [], axiomDecision.} =
  var controls = initHashSet[string]()
  for control in pkg.negativeControlResults:
    if control.name.len == 0 or controls.contains(control.name):
      return err(seeMissingNegativeControl)
    controls.incl(control.name)
    if not control.passed:
      return err(seeFailedNegativeControl)
  for required in entry.record.requiredNegativeControls:
    if not controls.contains(required):
      return err(seeMissingNegativeControl)
  Result[void, Stage3EvidenceError](ok: true)

func validateOutcomeBoundary(pkg: Stage3EvidencePackage): Result[void, Stage3EvidenceError] {.
    raises: [], axiomDecision.} =
  if pkg.stage3Executed or pkg.casWrite or pkg.runner or
      pkg.originalObligation != "INFEASIBLE" or pkg.ciCoverage != "none":
    return err(seeForbiddenClaim)
  Result[void, Stage3EvidenceError](ok: true)

func validateStage3ConformancePackage*(pkg: Stage3EvidencePackage): Result[Stage3EvidenceConformance, Stage3EvidenceError] {.
    raises: [], axiomDecision.} =
  let required = validateRequiredFields(pkg)
  if required.isErr:
    return err(required.error)
  let binding = validateSchemaBinding(pkg)
  if binding.isErr:
    return err(binding.error)
  let entry = binding.get()
  let subs = validateSubObligations(pkg)
  if subs.isErr:
    return err(subs.error)
  let controls = validateNegativeControls(pkg, entry)
  if controls.isErr:
    return err(controls.error)
  let boundary = validateOutcomeBoundary(pkg)
  if boundary.isErr:
    return err(boundary.error)
  ok(Stage3EvidenceConformance(
    schemaId: entry.record.schemaId,
    schemaRecordDigest: entry.recordDigest,
    packageDigest: stage3EvidencePackageDigest(pkg),
    stage3Executed: pkg.stage3Executed,
    originalObligation: pkg.originalObligation,
    ciCoverage: pkg.ciCoverage,
    casWrite: pkg.casWrite,
    runner: pkg.runner))