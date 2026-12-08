import std/unittest
import core/crypto/hash_kernel
import core/trusted/stage3_evidence
import core/trusted/stage3_schema_identity
import core/types/results

func negativeControls(record: Stage3SchemaRecord): seq[Stage3NegativeControlResult] =
  for name in record.requiredNegativeControls:
    result.add(Stage3NegativeControlResult(name: name, passed: true))

func validPackage(entry: Stage3SchemaRegistryEntry): Stage3EvidencePackage =
  Stage3EvidencePackage(
    preregistrationCommit: "0123456789abcdef0123456789abcdef01234567",
    schemaId: entry.record.schemaId,
    schemaRecordDigest: entry.recordDigest,
    propertyId: "property:one",
    closureManifestDigest: sha256Hex("closure-manifest"),
    subObligationIds: @["sub:one", "sub:two"],
    compositionObligationId: "composition:obligation",
    compositionEvidenceId: "composition:evidence",
    toolchainIdentities: @["nim:2.2.10", "z3:4.13.0"],
    commands: @["make test-fast-one T=tests/unit/stage3_evidence_test.nim"],
    outputDigests: @[sha256Hex("output:one"), sha256Hex("output:two")],
    negativeControlResults: negativeControls(entry.record),
    replayRecordId: "replay:one",
    ownerApprovalRef: entry.record.ownerApprovalRef,
    stage3Executed: false,
    originalObligation: "INFEASIBLE",
    ciCoverage: "none",
    casWrite: false,
    runner: false)

suite "stage3 evidence conformance":
  let lookup = lookupStage3SchemaRecord(Stage3PropertyDirectedReductionV1Id)
  check lookup.isOk()
  let entry = lookup.get()

  test "a complete synthetic package conforms without claiming a Stage 3 run":
    let package = validPackage(entry)
    let result = validateStage3ConformancePackage(package)
    check result.isOk()
    check result.get().schemaId == Stage3PropertyDirectedReductionV1Id
    check result.get().schemaRecordDigest == entry.recordDigest
    check result.get().stage3Executed == false
    check result.get().originalObligation == "INFEASIBLE"
    check result.get().ciCoverage == "none"
    check result.get().casWrite == false
    check result.get().runner == false
    check isLowerHexDigest(result.get().packageDigest)

  test "package digest is deterministic and field-sensitive":
    let first = stage3EvidencePackageDigest(validPackage(entry))
    let second = stage3EvidencePackageDigest(validPackage(entry))
    check first == second
    var changed = validPackage(entry)
    changed.propertyId = "property:two"
    check stage3EvidencePackageDigest(changed) != first

  test "missing required fields fail closed":
    var package = validPackage(entry)
    package.preregistrationCommit = ""
    check validateStage3ConformancePackage(package).error == seeMissingField
    package = validPackage(entry)
    package.outputDigests = @[]
    check validateStage3ConformancePackage(package).error == seeMissingField

  test "malformed digests fail closed":
    var package = validPackage(entry)
    package.preregistrationCommit = "bad"
    check validateStage3ConformancePackage(package).error == seeInvalidDigest
    package = validPackage(entry)
    package.closureManifestDigest = "bad"
    check validateStage3ConformancePackage(package).error == seeInvalidDigest
    package = validPackage(entry)
    package.outputDigests = @["bad"]
    check validateStage3ConformancePackage(package).error == seeInvalidDigest

  test "schema and owner approval bindings are checked":
    var package = validPackage(entry)
    package.schemaId = "stage3.unknown.v1"
    check validateStage3ConformancePackage(package).error == seeUnknownSchema
    package = validPackage(entry)
    package.schemaRecordDigest = sha256Hex("wrong-schema")
    check validateStage3ConformancePackage(package).error == seeSchemaDigestMismatch
    package = validPackage(entry)
    package.ownerApprovalRef = "docs/evidence/other.md"
    check validateStage3ConformancePackage(package).error == seeOwnerApprovalMismatch

  test "duplicate sub-obligations fail closed":
    var package = validPackage(entry)
    package.subObligationIds = @["sub:one", "sub:one"]
    check validateStage3ConformancePackage(package).error == seeDuplicateSubObligation

  test "missing or failed negative controls fail closed":
    var package = validPackage(entry)
    package.negativeControlResults = package.negativeControlResults[1 .. ^1]
    check validateStage3ConformancePackage(package).error == seeMissingNegativeControl
    package = validPackage(entry)
    package.negativeControlResults[0].passed = false
    check validateStage3ConformancePackage(package).error == seeFailedNegativeControl

  test "forbidden Stage 3 claims fail closed":
    var package = validPackage(entry)
    package.stage3Executed = true
    check validateStage3ConformancePackage(package).error == seeForbiddenClaim
    package = validPackage(entry)
    package.originalObligation = "PASS"
    check validateStage3ConformancePackage(package).error == seeForbiddenClaim
    package = validPackage(entry)
    package.ciCoverage = "ci"
    check validateStage3ConformancePackage(package).error == seeForbiddenClaim
    package = validPackage(entry)
    package.casWrite = true
    check validateStage3ConformancePackage(package).error == seeForbiddenClaim
    package = validPackage(entry)
    package.runner = true
    check validateStage3ConformancePackage(package).error == seeForbiddenClaim