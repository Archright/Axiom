import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}

import core/trusted/axiom_pragmas_lite
import core/trusted/stage3_schema_identity
import core/types/results
import verification/canonical_cache

type
  Stage3BindingError* = enum
    sbeInvalidSourceClosureDigest
    sbeInvalidToolchainDigest
    sbeInvalidContractDigest
    sbeInvalidBaseExecutionConfigDigest
    sbeInvalidSchemaBinding

func stage3WorkUnitFingerprint*(
    sourceClosureDigest: string;
    toolchainDigest: string;
    contractDigest: string;
    baseExecutionConfigDigest: string;
    schemaId: string;
    propertyId: string;
    subObligationId: string;
    compositionRole: string
): Result[WorkUnitFingerprint, Stage3BindingError] {.raises: [], axiomDecision.} =
  if not isLowerHexDigest(sourceClosureDigest):
    return err(sbeInvalidSourceClosureDigest)
  if not isLowerHexDigest(toolchainDigest):
    return err(sbeInvalidToolchainDigest)
  if not isLowerHexDigest(contractDigest):
    return err(sbeInvalidContractDigest)
  if not isLowerHexDigest(baseExecutionConfigDigest):
    return err(sbeInvalidBaseExecutionConfigDigest)
  let executionConfigDigest = stage3ExecutionConfigDigest(
    baseExecutionConfigDigest,
    schemaId,
    propertyId,
    subObligationId,
    compositionRole)
  if executionConfigDigest.isErr:
    return err(sbeInvalidSchemaBinding)
  ok(computeWorkUnitFingerprint(
    sourceClosureDigest,
    toolchainDigest,
    contractDigest,
    executionConfigDigest.get()))