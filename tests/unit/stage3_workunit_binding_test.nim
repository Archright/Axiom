import std/unittest
import core/crypto/hash_kernel
import core/trusted/stage3_schema_identity
import core/types/results
import verification/canonical_cache
import verification/stage3_workunit_binding

func fingerprintText(fp: WorkUnitFingerprint): string =
  string(fp)

suite "stage3 workunit binding":
  let source = sha256Hex("source-closure")
  let toolchain = sha256Hex("toolchain")
  let contract = sha256Hex("contract")
  let baseConfig = sha256Hex("base-execution-config")

  test "valid binding returns a deterministic fingerprint":
    let first = stage3WorkUnitFingerprint(
      source, toolchain, contract, baseConfig,
      Stage3PropertyDirectedReductionV1Id, "property:one", "sub:one", "role:one")
    let second = stage3WorkUnitFingerprint(
      source, toolchain, contract, baseConfig,
      Stage3PropertyDirectedReductionV1Id, "property:one", "sub:one", "role:one")
    check first.isOk()
    check second.isOk()
    check fingerprintText(first.get()) == fingerprintText(second.get())
    check isLowerHexDigest(fingerprintText(first.get()))

  test "schema, property, sub-obligation, role, and base config are all bound":
    let original = stage3WorkUnitFingerprint(
      source, toolchain, contract, baseConfig,
      Stage3PropertyDirectedReductionV1Id, "property:one", "sub:one", "role:one")
    check original.isOk()
    let changedSchema = stage3WorkUnitFingerprint(
      source, toolchain, contract, baseConfig,
      "stage3.unknown.v1", "property:one", "sub:one", "role:one")
    let changedProperty = stage3WorkUnitFingerprint(
      source, toolchain, contract, baseConfig,
      Stage3PropertyDirectedReductionV1Id, "property:two", "sub:one", "role:one")
    let changedSub = stage3WorkUnitFingerprint(
      source, toolchain, contract, baseConfig,
      Stage3PropertyDirectedReductionV1Id, "property:one", "sub:two", "role:one")
    let changedRole = stage3WorkUnitFingerprint(
      source, toolchain, contract, baseConfig,
      Stage3PropertyDirectedReductionV1Id, "property:one", "sub:one", "role:two")
    let changedConfig = stage3WorkUnitFingerprint(
      source, toolchain, contract, sha256Hex("other-base"),
      Stage3PropertyDirectedReductionV1Id, "property:one", "sub:one", "role:one")
    check changedSchema.isErr()
    check changedProperty.isOk()
    check changedSub.isOk()
    check changedRole.isOk()
    check changedConfig.isOk()
    check fingerprintText(changedProperty.get()) != fingerprintText(original.get())
    check fingerprintText(changedSub.get()) != fingerprintText(original.get())
    check fingerprintText(changedRole.get()) != fingerprintText(original.get())
    check fingerprintText(changedConfig.get()) != fingerprintText(original.get())

  test "malformed digests fail closed before hashing":
    let badSource = stage3WorkUnitFingerprint(
      "bad", toolchain, contract, baseConfig,
      Stage3PropertyDirectedReductionV1Id, "property:one", "sub:one", "role:one")
    let badToolchain = stage3WorkUnitFingerprint(
      source, "bad", contract, baseConfig,
      Stage3PropertyDirectedReductionV1Id, "property:one", "sub:one", "role:one")
    let badContract = stage3WorkUnitFingerprint(
      source, toolchain, "bad", baseConfig,
      Stage3PropertyDirectedReductionV1Id, "property:one", "sub:one", "role:one")
    let badConfig = stage3WorkUnitFingerprint(
      source, toolchain, contract, "bad",
      Stage3PropertyDirectedReductionV1Id, "property:one", "sub:one", "role:one")
    check badSource.error == sbeInvalidSourceClosureDigest
    check badToolchain.error == sbeInvalidToolchainDigest
    check badContract.error == sbeInvalidContractDigest
    check badConfig.error == sbeInvalidBaseExecutionConfigDigest

  test "unknown schema and empty binding fields fail closed":
    let unknownSchema = stage3WorkUnitFingerprint(
      source, toolchain, contract, baseConfig,
      "stage3.unknown.v1", "property:one", "sub:one", "role:one")
    let emptyProperty = stage3WorkUnitFingerprint(
      source, toolchain, contract, baseConfig,
      Stage3PropertyDirectedReductionV1Id, "", "sub:one", "role:one")
    let emptySub = stage3WorkUnitFingerprint(
      source, toolchain, contract, baseConfig,
      Stage3PropertyDirectedReductionV1Id, "property:one", "", "role:one")
    let emptyRole = stage3WorkUnitFingerprint(
      source, toolchain, contract, baseConfig,
      Stage3PropertyDirectedReductionV1Id, "property:one", "sub:one", "")
    check unknownSchema.error == sbeInvalidSchemaBinding
    check emptyProperty.error == sbeInvalidSchemaBinding
    check emptySub.error == sbeInvalidSchemaBinding
    check emptyRole.error == sbeInvalidSchemaBinding