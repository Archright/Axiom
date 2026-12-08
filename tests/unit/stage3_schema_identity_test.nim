import std/[algorithm, unittest]
import core/crypto/hash_kernel
import core/trusted/stage3_schema_identity
import core/types/results

func repeat(value: char; count: int): string =
  for _ in 0 ..< count:
    result.add(value)

suite "stage3 schema identity - record and registry":
  test "the first schema record validates":
    let validation = validateStage3SchemaRecord(Stage3PropertyDirectedReductionV1)
    check validation.isOk()

  test "known schema lookup returns a stable digest":
    let first = lookupStage3SchemaRecord(Stage3PropertyDirectedReductionV1Id)
    let second = lookupStage3SchemaRecord(Stage3PropertyDirectedReductionV1Id)
    check first.isOk()
    check second.isOk()
    check first.get().record.schemaId == Stage3PropertyDirectedReductionV1Id
    check first.get().recordDigest == second.get().recordDigest
    check isLowerHexDigest(first.get().recordDigest)

  test "unknown schema lookup fails closed":
    let lookup = lookupStage3SchemaRecord("stage3.unknown.v1")
    check lookup.isErr()
    check lookup.error == sseUnknownSchema

  test "canonical record is stable":
    let first = canonicalStage3SchemaRecord(Stage3PropertyDirectedReductionV1)
    let second = canonicalStage3SchemaRecord(Stage3PropertyDirectedReductionV1)
    check first == second
    check stage3SchemaRecordDigest(Stage3PropertyDirectedReductionV1) ==
      stage3SchemaRecordDigest(Stage3PropertyDirectedReductionV1)

  test "ordered set fields do not change the digest":
    var reordered = Stage3PropertyDirectedReductionV1
    reordered.requiredPreregistrationFields.reverse()
    reordered.requiredNegativeControls.reverse()
    check stage3SchemaRecordDigest(reordered) ==
      stage3SchemaRecordDigest(Stage3PropertyDirectedReductionV1)

  test "a semantic field change changes the digest":
    var changed = Stage3PropertyDirectedReductionV1
    changed.schemaVersion = 2
    check stage3SchemaRecordDigest(changed) !=
      stage3SchemaRecordDigest(Stage3PropertyDirectedReductionV1)

  test "invalid records fail closed":
    var record = Stage3PropertyDirectedReductionV1
    record.schemaId = ""
    check validateStage3SchemaRecord(record).isErr()
    record = Stage3PropertyDirectedReductionV1
    record.subObligationRoleScheme = ""
    check validateStage3SchemaRecord(record).isErr()
    record = Stage3PropertyDirectedReductionV1
    record.requiredNegativeControls = @[]
    check validateStage3SchemaRecord(record).isErr()

  test "digest validation rejects malformed values":
    check isLowerHexDigest(sha256Hex("base"))
    check not isLowerHexDigest("")
    check not isLowerHexDigest("abc")
    check not isLowerHexDigest(repeat('a', 63))
    check not isLowerHexDigest(repeat('a', 65))
    check not isLowerHexDigest("A" & repeat('a', 63))
    check not isLowerHexDigest("g" & repeat('a', 63))

suite "stage3 schema identity - execution config binding":
  let base = sha256Hex("base-execution-config")

  test "execution config digest is deterministic":
    let first = stage3ExecutionConfigDigest(
      base, Stage3PropertyDirectedReductionV1Id, "property:one", "sub:one", "role:one")
    let second = stage3ExecutionConfigDigest(
      base, Stage3PropertyDirectedReductionV1Id, "property:one", "sub:one", "role:one")
    check first.isOk()
    check second.isOk()
    check first.get() == second.get()
    check isLowerHexDigest(first.get())

  test "every binding field changes the digest":
    let original = stage3ExecutionConfigDigest(
      base, Stage3PropertyDirectedReductionV1Id, "property:one", "sub:one", "role:one")
    check original.isOk()
    let changedBase = stage3ExecutionConfigDigest(
      sha256Hex("other-base"), Stage3PropertyDirectedReductionV1Id,
      "property:one", "sub:one", "role:one")
    let changedProperty = stage3ExecutionConfigDigest(
      base, Stage3PropertyDirectedReductionV1Id, "property:two", "sub:one", "role:one")
    let changedSub = stage3ExecutionConfigDigest(
      base, Stage3PropertyDirectedReductionV1Id, "property:one", "sub:two", "role:one")
    let changedRole = stage3ExecutionConfigDigest(
      base, Stage3PropertyDirectedReductionV1Id, "property:one", "sub:one", "role:two")
    check changedBase.get() != original.get()
    check changedProperty.get() != original.get()
    check changedSub.get() != original.get()
    check changedRole.get() != original.get()

  test "unknown schema and malformed inputs fail closed":
    check stage3ExecutionConfigDigest(
      base, "stage3.unknown.v1", "property:one", "sub:one", "role:one").isErr()
    check stage3ExecutionConfigDigest(
      "not-a-digest", Stage3PropertyDirectedReductionV1Id,
      "property:one", "sub:one", "role:one").isErr()
    check stage3ExecutionConfigDigest(
      base, Stage3PropertyDirectedReductionV1Id, "", "sub:one", "role:one").isErr()
    check stage3ExecutionConfigDigest(
      base, Stage3PropertyDirectedReductionV1Id, "property:one", "", "role:one").isErr()
    check stage3ExecutionConfigDigest(
      base, Stage3PropertyDirectedReductionV1Id, "property:one", "sub:one", "").isErr()