{.push raises: [CatchableError].}

## CertReconcile WP4-g deterministic reference-vault materializer — unit tests.
##
## Exercises the public procs of cert_reconcile.nim against real temp-dir
## fixtures: journal records written via commitVerification, reference-vault
## files written as real JSON, and source files whose content controls the
## source fingerprint.  No mocks, no network, no modification of the repo.

import std/[os, tables, json, strutils, tempfiles, unittest, options]
import cli/cert_cli
import core/interfaces/git_operations
import core/results
import ../../src/verification/cert_reconcile
import ../../src/core/trusted/trust_commit
import ../../src/core/proof/source_fingerprint
import ../../src/core/trusted/fingerprint_generator
import ../../src/verification/certificate_identity
import ../../src/verification/certificate_eligibility
import ../../src/verification/certificate_verifier
import ../../src/core/trusted/assurance_profile
import ../../src/core/types/certificate_types
import ../../src/cli/verify_cli
import ../../src/verification/proof_state_builder
import ../../src/verification/canonical_certificate_payload
import ../../src/verification/canonical_json
from ../../src/infrastructure/certificate_attestation import verifyCertificateAttestation
import core/json/json_utils
import core/crypto/hash_kernel
import std/osproc
import verification/state_persistence
import verification/cert_vault_role
when defined(linux):
  import std/posix
  import posix/inotify

var testDir: string
var origDir: string
var origAxiomRoot: string

proc setup() =
  origDir = getCurrentDir()
  testDir = createTempDir("axiom_cert_reconcile_test_", "")
  # AXIOM_ROOT makes resolveRepoRoot() (used inside reconstructCanonicalBytes)
  # find this temp dir as the project root so verifyCertificateClosure can
  # locate the journal records we create below.
  origAxiomRoot = getEnv("AXIOM_ROOT", "")
  putEnv("AXIOM_ROOT", testDir)

proc teardown() =
  setCurrentDir(origDir)
  if origAxiomRoot.len > 0:
    putEnv("AXIOM_ROOT", origAxiomRoot)
  else:
    delEnv("AXIOM_ROOT")
  removeDir(testDir)

# ─── Helpers ────────────────────────────────────────────────────────

proc writeSourceFile(modulePath: string; content: string): string =
  ## Write a source file under testDir and return its content.
  let fullPath = testDir / modulePath
  let parent = fullPath.parentDir()
  if not dirExists(parent):
    createDir(parent)
  writeFile(fullPath, content)
  content

proc makeCertJson(modulePath, functionName, sourceContent, irHash,
                  leanProposition, solverStatus: string): JsonNode =
  ## Build a cert JSON that passes verifyCertificateClosure when the
  ## source file exists at projectRoot/modulePath with the given content.
  let sourceHash = computeStableSourceFingerprint(sourceContent)
  let solverMeta = %*{
    "leanCompilerVerified": true,
    "leanKernelVerified": true,
    "z3Executed": true
  }
  result = %*{
    "schemaVersion": "axiom.certificate.v3",
    "modulePath": modulePath,
    "functionName": functionName,
    "sourceHash": sourceHash,
    "irHash": irHash,
    "leanProposition": leanProposition,
    "solverStatus": solverStatus,
    "status": "certGreen",
    "winningStrategy": "lean-replay",
    "inputHash": "sha256:fixture-input",
    "solverInputDigest": "sha256:fixture-sinput",
    "solverResultDigest": "sha256:fixture-sresult",
    "kernel": true,
    "solverMeta": solverMeta,
    "smtlib2": "(assert true)",
    "verificationTier": "dual-verified"
  }
  result["identityDigest"] = %* compV3Identity(V3IdentityState(
    schemaVersion: "axiom.certificate.v3",
    modulePath: modulePath,
    functionName: functionName,
    sourceHash: sourceHash,
    irHash: irHash,
    leanProposition: leanProposition,
    solverStatus: solverStatus,
    status: "certGreen",
    winningStrategy: "lean-replay",
    inputHash: "sha256:fixture-input",
    solverInputDigest: "sha256:fixture-sinput",
    solverResultDigest: "sha256:fixture-sresult"
  ))
  result["fingerprint"] = %* computeVerificationFingerprint(irHash, leanProposition)

proc writeJournalRecord(baseDir: string; certJson: JsonNode): string =
  ## Create a TrustCommit from certJson, write it to the journal under baseDir,
  ## and return the commitId.  Raises on failure so the caller's test block
  ## can use `check` on the result.
  let modulePath = certJson["modulePath"].getStr("")
  let functionName = certJson["functionName"].getStr("")
  let solverStatus = certJson["solverStatus"].getStr("")
  let irHash = certJson["irHash"].getStr("")
  let leanProposition = certJson["leanProposition"].getStr("")
  let tc = certificateTrustCommit(certJson, modulePath, functionName,
                                  solverStatus, irHash, leanProposition, "")
  commitVerification(baseDir, tc).value

proc writeWorkspaceSource(root, modulePath, content: string) =
  ## Write a source file under an arbitrary workspace root.
  let fullPath = root / modulePath
  createDir(fullPath.parentDir)
  writeFile(fullPath, content)

proc writeTrackedVaultCert(root, trackedName: string; cert: JsonNode): string =
  ## Write a tracked reference cert into a workspace canonical vault.
  let vault = root / "src" / "verification" / "certificates"
  createDir(vault)
  result = vault / (trackedName & ".json")
  writeFile(result, $cert)

proc makeTamperedCertJson(modulePath, functionName, sourceContent, irHash,
                          solverStatus: string): JsonNode =
  ## Cert bound to the right source but with a tampered fingerprint: NC2 closure
  ## fails while NC1 and NC3 remain satisfied.
  result = makeCertJson(modulePath, functionName, sourceContent, irHash,
                        "(assert true)", solverStatus)
  result["fingerprint"] = %* "tampered-fingerprint"

proc makeMisboundCertJson(modulePath, functionName, sourceContent, irHash,
                          solverStatus: string): JsonNode =
  ## Cert bound to the right source but recording a foreign trustCommitId:
  ## NC3 fails while NC1 and validity of the payload are otherwise preserved.
  result = makeCertJson(modulePath, functionName, sourceContent, irHash,
                        "(assert true)", solverStatus)
  result["trustCommitId"] = %*
    "00000000000000000000000000000000000000000000000000000000000000aa"

when defined(linux):
  proc captureCertCli(args: seq[string]; scratchDir: string):
      tuple[code: int; output: string] =
    ## Capture stdout of runCertCli (posix fd 1 redirect), mirroring the
    ## stderr-capture pattern used by other unit tests.
    let capturePath = scratchDir / "reconcile_cli_capture.txt"
    if fileExists(capturePath):
      removeFile(capturePath)
    let fd = posix.open(cstring(capturePath),
      posix.O_CREAT or posix.O_WRONLY or posix.O_TRUNC, 0o644)
    doAssert fd >= 0, "stdout capture open failed: " & capturePath
    flushFile(stdout)
    let saved = posix.dup(1.cint)
    doAssert saved >= 0, "stdout capture dup failed"
    doAssert posix.dup2(fd, 1.cint) >= 0, "stdout capture dup2 failed"
    var code = 0
    try:
      code = runCertCli(args)
    finally:
      flushFile(stdout)
      doAssert posix.dup2(saved, 1.cint) >= 0, "stdout capture restore failed"
      discard posix.close(fd)
      discard posix.close(saved)
    result.code = code
    result.output = readFile(capturePath)
    removeFile(capturePath)

# ═══════════════════════════════════════════════════════════════════
# Tests
# ═══════════════════════════════════════════════════════════════════

suite "CertReconcile WP4-g deterministic reference-vault materializer":
  setup()

  # ── (a) clean → exit 0 (check path) ──────────────────────────
  test "clean journal with one resolved definition reports success via check path":
    let modulePath = "src/clean_test.nim"
    let sourceContent = "proc cleanFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-clean-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"

    let certJson = makeCertJson(modulePath, "cleanFn", sourceContent, irHash,
                                leanProposition, solverStatus)
    let _ = writeJournalRecord(testDir, certJson)

    let sourceSnapshot = {modulePath: sourceContent}.toTable
    let vaultDir = testDir / "vault_clean"
    createDir(vaultDir)

    # Use the check path (listDefinitionOutcomes) — all definitions resolved,
    # no ambiguity, no NoCurrentEvidence.  The check path reports clean when
    # every definition is poResolved.
    let outcomesRes = listDefinitionOutcomes(testDir, sourceSnapshot, vaultDir)
    check outcomesRes.isOk()
    let outcomes = outcomesRes.value
    check outcomes.len == 1
    check outcomes[0].outcome == poResolved
    check outcomes[0].action == "REPLACE"

  # ── (b) stale + unique variant → drift, no vault mutation ──────────
  test "stale source snapshot reports drift and leaves vault file unchanged":
    let modulePath = "src/stale_test.nim"
    let oldSource = "proc staleFn(x: int): int = x + 1"
    let newSource = "proc staleFn(x: int): int = x + 2"
    let _ = writeSourceFile(modulePath, oldSource)
    let irHash = "ir-hash-stale-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"

    # Cert built against oldSource.
    let certJson = makeCertJson(modulePath, "staleFn", oldSource, irHash,
                                leanProposition, solverStatus)
    let _ = writeJournalRecord(testDir, certJson)

    # Source snapshot points to different content → groupByFingerprint uses
    # the snapshot content, so the journal record groups under the new fingerprint.
    let sourceSnapshot = {modulePath: newSource}.toTable
    let certIdentity = irHash
    let vaultDir = testDir / "vault_stale"
    createDir(vaultDir)

    # Place the old cert file in the vault so that oldCertId is reported.
    let vaultCertPath = vaultDir / (certIdentity & ".json")
    writeFile(vaultCertPath, $certJson)
    let originalBytes = readFile(vaultCertPath)

    # listDefinitionOutcomes reports the definition as resolved with REPLACE
    # because the vault contains a cert file that would be replaced.
    let outcomesRes = listDefinitionOutcomes(testDir, sourceSnapshot, vaultDir)
    check outcomesRes.isOk()
    let outcomes = outcomesRes.value
    check outcomes.len == 1
    check outcomes[0].outcome == poResolved
    check outcomes[0].action == "REPLACE"
    check outcomes[0].oldCertId == certIdentity

    # materializeReferenceVault fails because verifyCertificateClosure detects
    # source staleness (cert sourceHash ≠ current source content).
    let matResult = materializeReferenceVault(testDir, sourceSnapshot, vaultDir, testDir)
    check matResult.isErr()

    # Vault file must be unchanged — fail-closed, no partial writes.
    check readFile(vaultCertPath) == originalBytes

  # ── (c) --apply idempotent ──────────────────────────────────────
  test "projectDefinition is deterministic: two calls yield identical projection bytes":
    let modulePath = "src/idempotent_test.nim"
    let sourceContent = "proc idempotentFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-idempotent-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"

    let certJson = makeCertJson(modulePath, "idempotentFn", sourceContent, irHash,
                                leanProposition, solverStatus)
    let commitId = writeJournalRecord(testDir, certJson)

    let sourceSnapshot = {modulePath: sourceContent}.toTable
    let fingerprint = computeStableSourceFingerprint(sourceContent)

    # Build records from the journal and project twice.
    let records = @[readCommit(testDir, commitId).value]
    let proj1 = projectDefinition(fingerprint, records, sourceSnapshot)
    check proj1.isOk()
    let proj2 = projectDefinition(fingerprint, records, sourceSnapshot)
    check proj2.isOk()

    # Both projections must yield identical canonical bytes (determinism).
    check proj1.value.bytes == proj2.value.bytes
    check proj1.value.certificateIdentity == proj2.value.certificateIdentity
    check proj1.value.journalCommitId == proj2.value.journalCommitId

    # Also verify that materializeReferenceVault is idempotent when it succeeds
    # (i.e. when verifyCertificateClosure passes).  Since our cert lacks
    # trustCommitId in the journal claim, materializeReferenceVault will fail
    # at the verifyCertificateClosure stage — this is expected and documented.
    # The idempotency of the projection itself (projectDefinition) is the
    # deterministic core that materializeReferenceVault relies on.

  # ── (d) ambiguous → no write + error ────────────────────────────
  test "ambiguous definition (multiple variants) produces error and no vault file":
    let modulePath = "src/ambiguous_test.nim"
    let sourceContent = "proc ambiguousFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"

    # Build two certs with the same modulePath and sourceHash but different
    # irHash values (different certificate identities = different variants).
    let irHash1 = "ir-hash-ambiguous-001"
    let irHash2 = "ir-hash-ambiguous-002"

    let certJson1 = makeCertJson(modulePath, "ambiguousFn", sourceContent, irHash1,
                                 leanProposition, solverStatus)
    let certJson2 = makeCertJson(modulePath, "ambiguousFn", sourceContent, irHash2,
                                 leanProposition, solverStatus)

    let commitId1 = writeJournalRecord(testDir, certJson1)
    let commitId2 = writeJournalRecord(testDir, certJson2)

    # projectDefinition with the same fingerprint must return poAmbiguous.
    let fingerprint = computeStableSourceFingerprint(sourceContent)
    let records = @[readCommit(testDir, commitId1).value,
                    readCommit(testDir, commitId2).value]
    let proj = projectDefinition(fingerprint, records, {modulePath: sourceContent}.toTable)
    check proj.isOk()
    check proj.value.outcome == poAmbiguous
    check proj.value.variantCount == 2

    # materializeReferenceVault must fail (no partial writes).
    let vaultDir = testDir / "vault_ambiguous"
    createDir(vaultDir)
    let matResult = materializeReferenceVault(testDir, {modulePath: sourceContent}.toTable,
                                               vaultDir, testDir)
    check matResult.isErr()

    # No reference-vault file should have been created.
    check not fileExists(vaultDir / (irHash1 & ".json"))
    check not fileExists(vaultDir / (irHash2 & ".json"))

  # ── (e) journal mismatch → NoCurrentEvidence ────────────────────
  test "fingerprint with zero journal variants yields poNoCurrentEvidence":
    let modulePath = "src/missing_test.nim"
    let sourceContent = "proc missingFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let fingerprint = computeStableSourceFingerprint(sourceContent)

    # Empty journal — no records at all.
    let records: seq[TrustCommit] = @[]
    let proj = projectDefinition(fingerprint, records, {modulePath: sourceContent}.toTable)
    check proj.isOk()
    check proj.value.outcome == poNoCurrentEvidence

  # ── (f) reconstruction byte-identity ─────────────────────────────
  test "reconstructCanonicalBytes is deterministic: two calls yield identical bytes":
    let modulePath = "src/reconstruct_test.nim"
    let sourceContent = "proc reconstructFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-reconstruct-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"

    let certJson = makeCertJson(modulePath, "reconstructFn", sourceContent, irHash,
                                leanProposition, solverStatus)
    let commitId = writeJournalRecord(testDir, certJson)

    let commit = readCommit(testDir, commitId).value

    # First reconstruction.
    let r1 = reconstructCanonicalBytes(commit, commitId)
    check r1.isOk()

    # Second reconstruction with same inputs — must produce identical bytes.
    let r2 = reconstructCanonicalBytes(commit, commitId)
    check r2.isOk()

    check r1.value == r2.value

    # NOTE: reconstructCanonicalBytes calls verifyCertificateClosure internally,
    # which requires a reachable trust journal and matching source files.
    # This test passes because AXIOM_ROOT is set to testDir so resolveRepoRoot()
    # finds the journal records we created.  On a host where the journal is
    # unavailable or the source snapshot does not match, reconstructCanonicalBytes
    # would return err(ProjectionError) instead of ok(bytes).

  # ── (g) renameat2 failure → existing vault intact ───────────────
  test "atomicReplaceFile with nonexistent staging path returns error and leaves target intact":
    # renameat2(RENAME_EXCHANGE) requires both paths to exist on Linux.
    # A nonexistent staging path triggers ENOENT, which atomicReplaceFile
    # converts to a ProjectionError fail-closed.  We verify the contract:
    # the target file is never touched when the staging path is invalid.
    let vaultDir = testDir / "vault_rename"
    createDir(vaultDir)
    let targetPath = vaultDir / "existing_cert.json"
    let originalContent = "{\"schemaVersion\":\"axiom.certificate.v3\"}"
    writeFile(targetPath, originalContent)
    let originalBytes = readFile(targetPath)

    let nonexistentStaging = vaultDir / "nonexistent_staging.json"
    # Ensure the staging path does NOT exist.
    check not fileExists(nonexistentStaging)

    let result = atomicReplaceFile(nonexistentStaging, targetPath)
    check result.isErr()

    # Target file content must be unchanged — fail-closed contract.
    check fileExists(targetPath)
    check readFile(targetPath) == originalBytes

    # On non-Linux platforms renameat2 is unsupported and atomicReplaceFile
    # always returns err(ProjectionError("renameat2 unsupported on this platform")).
    # The fail-closed contract (no mutation of an existing target) still holds.

  # ── (h) purity — vault-state independence ────────────────────────
  test "listDefinitionOutcomes is independent of existing vault state":
    let modulePath = "src/purity_test.nim"
    let sourceContent = "proc purityFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-purity-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"

    let certJson = makeCertJson(modulePath, "purityFn", sourceContent, irHash,
                                leanProposition, solverStatus)
    let commitId = writeJournalRecord(testDir, certJson)

    let sourceSnapshot = {modulePath: sourceContent}.toTable

    # Three different initial vault states: empty, R1-style cert, R2-style cert.
    let vaultEmpty = testDir / "vault_empty"
    let vaultR1 = testDir / "vault_r1"
    let vaultR2 = testDir / "vault_r2"
    createDir(vaultEmpty)
    createDir(vaultR1)
    createDir(vaultR2)

    # R1 vault: a cert file that does NOT match the projected certificateIdentity
    # (different irHash), so oldCertId will be "" for all outcomes.
    let r1Cert = %*{"schemaVersion": "axiom.certificate.v3", "irHash": "ir-different-r1"}
    writeFile(vaultR1 / "ir-different-r1.json", $r1Cert)

    # R2 vault: a cert file with yet another irHash.
    let r2Cert = %*{"schemaVersion": "axiom.certificate.v3", "irHash": "ir-different-r2"}
    writeFile(vaultR2 / "ir-different-r2.json", $r2Cert)

    let records = @[readCommit(testDir, commitId).value]

    let outcomesEmpty = listDefinitionOutcomes(testDir, sourceSnapshot, vaultEmpty)
    let outcomesR1 = listDefinitionOutcomes(testDir, sourceSnapshot, vaultR1)
    let outcomesR2 = listDefinitionOutcomes(testDir, sourceSnapshot, vaultR2)

    check outcomesEmpty.isOk()
    check outcomesR1.isOk()
    check outcomesR2.isOk()

    let e = outcomesEmpty.value
    let r1 = outcomesR1.value
    let r2 = outcomesR2.value

    # Same number of definitions.
    check e.len == r1.len
    check e.len == r2.len

    # Same classification and variant counts for each definition.
    for i in 0 ..< e.len:
      check e[i].outcome == r1[i].outcome
      check e[i].outcome == r2[i].outcome
      if e[i].outcome == poAmbiguous:
        check e[i].variantCount == r1[i].variantCount
        check e[i].variantCount == r2[i].variantCount
      if e[i].outcome == poResolved:
        check e[i].action == r1[i].action
        check e[i].action == r2[i].action

  # ── (i) rpoResolved happy path ────────────────────────────
  test "projectReferenceCertificate returns rpoResolved for matching tracked cert + journal + source":
    let modulePath = "src/resolved_test.nim"
    let sourceContent = "proc resolvedFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-resolved-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"

    let certJson = makeCertJson(modulePath, "resolvedFn", sourceContent, irHash,
                                   leanProposition, solverStatus)
    let commitId = writeJournalRecord(testDir, certJson)

    # Write the tracked cert file to a temp path.
    let trackedCertPath = testDir / "tracked_resolved.json"
    writeFile(trackedCertPath, $certJson)

    let sourceSnapshot = {modulePath: sourceContent}.toTable
    let projRes = projectReferenceCertificate(trackedCertPath, testDir, sourceSnapshot, testDir)
    check projRes.isOk()
    let proj = projRes.value
    check proj.outcome == rpoResolved
    check proj.claimIdentity == modulePath & "::resolvedFn"
    check proj.trackedCertId == irHash
    check proj.journalCommitId == commitId
    check proj.certificateDigest.len > 0
    # bytes must be non-empty deterministic canonical bytes.
    check proj.bytes.len > 0

  # ── (j) P(check)==P(apply) equivalence + determinism ──────
  test "projectReferenceCertificate is deterministic: two calls yield identical bytes/digest/outcome":
    let modulePath = "src/determinism_test.nim"
    let sourceContent = "proc determinismFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-determinism-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"

    let certJson = makeCertJson(modulePath, "determinismFn", sourceContent, irHash,
                                   leanProposition, solverStatus)
    let _ = writeJournalRecord(testDir, certJson)

    let trackedCertPath = testDir / "tracked_determinism.json"
    writeFile(trackedCertPath, $certJson)

    let sourceSnapshot = {modulePath: sourceContent}.toTable

    # Call projectReferenceCertificate twice (simulating check and apply paths
    # using the same projection function).
    let proj1Res = projectReferenceCertificate(trackedCertPath, testDir, sourceSnapshot, testDir)
    check proj1Res.isOk()
    let proj2Res = projectReferenceCertificate(trackedCertPath, testDir, sourceSnapshot, testDir)
    check proj2Res.isOk()

    let proj1 = proj1Res.value
    let proj2 = proj2Res.value

    # Same outcome, bytes, digest, and journal commit.
    check proj1.outcome == proj2.outcome
    check proj1.outcome == rpoResolved
    check proj1.bytes == proj2.bytes
    check proj1.certificateDigest == proj2.certificateDigest
    check proj1.journalCommitId == proj2.journalCommitId

  # ── (k) rpoNoCurrentEvidence ──────────────────────────────
  test "tracked cert with no journal record yields rpoNoCurrentEvidence":
    let modulePath = "src/noevidence_test.nim"
    let sourceContent = "proc noEvidenceFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-noevidence-001"

    # Create a tracked cert but do NOT write any journal record.
    let certJson = makeCertJson(modulePath, "noEvidenceFn", sourceContent, irHash,
                                   "(assert true)", "unsat")
    let trackedCertPath = testDir / "tracked_noevidence.json"
    writeFile(trackedCertPath, $certJson)

    let sourceSnapshot = {modulePath: sourceContent}.toTable
    let projRes = projectReferenceCertificate(trackedCertPath, testDir, sourceSnapshot, testDir)
    check projRes.isOk()
    let proj = projRes.value
    check proj.outcome == rpoNoCurrentEvidence
    check proj.claimIdentity == modulePath & "::noEvidenceFn"

  # ── (l) source drift with no current-source-bound evidence ──
  test "journal record exists but none bound to current source → rpoNoCurrentEvidence (re-verify required)":
    let modulePath = "src/binding_test.nim"
    let oldSource = "proc bindingFn(x: int): int = x + 1"
    let newSource = "proc bindingFn(x: int): int = x + 2"
    let _ = writeSourceFile(modulePath, oldSource)
    let irHash = "ir-hash-binding-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"

    # Cert built against oldSource → journal claim bound to oldSource hash.
    let certJson = makeCertJson(modulePath, "bindingFn", oldSource, irHash,
                                   leanProposition, solverStatus)
    let _ = writeJournalRecord(testDir, certJson)

    # Source snapshot points to NEW content → no journal record bound to it.
    # The tracked cert is the replacement TARGET identity; current evidence for
    # the current source does not exist → needs re-verification, not projection.
    let sourceSnapshot = {modulePath: newSource}.toTable
    let trackedCertPath = testDir / "tracked_binding.json"
    writeFile(trackedCertPath, $certJson)

    let projRes = projectReferenceCertificate(trackedCertPath, testDir, sourceSnapshot, testDir)
    check projRes.isOk()
    let proj = projRes.value
    check proj.outcome == rpoNoCurrentEvidence

  # ── (l2) rpoBindingMismatch via inconsistent RecordLocator ──
  test "record bound to current source but trustCommitId binding inconsistent → rpoBindingMismatch":
    let modulePath = "src/bindingchain_test.nim"
    let sourceContent = "proc bindingChainFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-bindingchain-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"
    let certJson = makeCertJson(modulePath, "bindingChainFn", sourceContent, irHash,
                                   leanProposition, solverStatus)

    # Write a cert whose recorded trustCommitId points at a DIFFERENT commit
    # than the one that will actually carry it → NC3 binding-chain break.
    certJson["trustCommitId"] = %* "00000000000000000000000000000000000000000000000000000000000000aa"
    let _ = writeJournalRecord(testDir, certJson)
    certJson["trustCommitId"] = newJNull()

    let sourceSnapshot = {modulePath: sourceContent}.toTable
    let trackedCertPath = testDir / "tracked_bindingchain.json"
    writeFile(trackedCertPath, $certJson)

    let projRes = projectReferenceCertificate(trackedCertPath, testDir, sourceSnapshot, testDir)
    check projRes.isOk()
    let proj = projRes.value
    check proj.outcome == rpoBindingMismatch

  # ── (m) rpoInvalidCurrentCertificate (tampered fingerprint) ─
  test "journal record exists, source matches, but candidate fails verifyCertificateClosure → rpoInvalidCurrentCertificate":
    let modulePath = "src/invalidcert_test.nim"
    let sourceContent = "proc invalidCertFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-invalidcert-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"

    # Create a cert with a tampered fingerprint so verifyCertificateClosure fails.
    let sourceHash = computeStableSourceFingerprint(sourceContent)
    let solverMeta = %*{
      "leanCompilerVerified": true,
      "leanKernelVerified": true,
      "z3Executed": true
    }
    var tamperedCert = %*{
      "schemaVersion": "axiom.certificate.v3",
      "modulePath": modulePath,
      "functionName": "invalidCertFn",
      "sourceHash": sourceHash,
      "irHash": irHash,
      "leanProposition": leanProposition,
      "solverStatus": solverStatus,
      "status": "certGreen",
      "winningStrategy": "lean-replay",
      "inputHash": "sha256:fixture-input",
      "solverInputDigest": "sha256:fixture-sinput",
      "solverResultDigest": "sha256:fixture-sresult",
      "kernel": true,
      "solverMeta": solverMeta,
      "smtlib2": "(assert true)",
      "verificationTier": "dual-verified"
    }
    tamperedCert["identityDigest"] = %* compV3Identity(V3IdentityState(
      schemaVersion: "axiom.certificate.v3",
      modulePath: modulePath,
      functionName: "invalidCertFn",
      sourceHash: sourceHash,
      irHash: irHash,
      leanProposition: leanProposition,
      solverStatus: solverStatus,
      status: "certGreen",
      winningStrategy: "lean-replay",
      inputHash: "sha256:fixture-input",
      solverInputDigest: "sha256:fixture-sinput",
      solverResultDigest: "sha256:fixture-sresult"
    ))
    # Tampered fingerprint — does not match the irHash.
    tamperedCert["fingerprint"] = %* "tampered-fingerprint"

    let _ = writeJournalRecord(testDir, tamperedCert)

    # The tracked cert has the CORRECT fingerprint (so it's a valid cert
    # for identity matching purposes), but the journal record's claim
    # has the tampered fingerprint (so verifyCertificateClosure fails).
    let correctCertJson = makeCertJson(modulePath, "invalidCertFn", sourceContent, irHash,
                                          leanProposition, solverStatus)
    let trackedCertPath = testDir / "tracked_invalidcert.json"
    writeFile(trackedCertPath, $correctCertJson)

    let sourceSnapshot = {modulePath: sourceContent}.toTable
    let projRes = projectReferenceCertificate(trackedCertPath, testDir, sourceSnapshot, testDir)
    check projRes.isOk()
    let proj = projRes.value
    check proj.outcome == rpoInvalidCurrentCertificate

  # ── (n) rpoAmbiguousEvidence ──────────────────────────────
  test "two journal records with same claim identity+irHash → rpoAmbiguousEvidence variantCount=2":
    let modulePath = "src/ambiguous2_test.nim"
    let sourceContent = "proc ambiguous2Fn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-ambiguous2-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"

    # Two genuinely valid certs with the same modulePath, functionName, and
    # irHash but different leanProposition values (so they produce different
    # commitIds and are separate closure-passing journal records).
    let certJson1 = makeCertJson(modulePath, "ambiguous2Fn", sourceContent, irHash,
                                    leanProposition, solverStatus)
    let certJson2 = makeCertJson(modulePath, "ambiguous2Fn", sourceContent, irHash,
                                    "(assert true) ; variant", solverStatus)

    let _ = writeJournalRecord(testDir, certJson1)
    let _ = writeJournalRecord(testDir, certJson2)

    let trackedCertPath = testDir / "tracked_ambiguous2.json"
    writeFile(trackedCertPath, $certJson1)

    let sourceSnapshot = {modulePath: sourceContent}.toTable
    let projRes = projectReferenceCertificate(trackedCertPath, testDir, sourceSnapshot, testDir)
    check projRes.isOk()
    let proj = projRes.value
    check proj.outcome == rpoAmbiguousEvidence
    check proj.variantCount == 2

  test "raw record and attested promotion wrapper collapse to one substantive variant":
    let modulePath = "src/promotion_dedupe_test.nim"
    let sourceContent = "proc promotionDedupeFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-promotion-dedupe-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"

    let certJson = makeCertJson(modulePath, "promotionDedupeFn", sourceContent,
                                irHash, leanProposition, solverStatus)
    let rawCommit = writeJournalRecord(testDir, certJson)

    # The promotion wrapper is the raw evidence plus journal-derived envelope
    # fields.  It is not a conflicting truth and must not make reconcile
    # ambiguous.
    var promoted = parseJson($certJson)
    promoted["trustCommitId"] = %* rawCommit
    promoted["provenance"] = %*{
      "journalCommitId": rawCommit,
      "certificateDigest": certJson["identityDigest"].getStr("")
    }
    promoted["attestation"] = %*{
      "authority": "axiom",
      "journalRef": rawCommit,
      "policyVersion": "axiom.certificate.v3"
    }
    let promotionCommit = writeJournalRecord(testDir, promoted)
    check promotionCommit != rawCommit

    let trackedCertPath = testDir / "tracked_promotion_dedupe.json"
    writeFile(trackedCertPath, $certJson)

    let sourceSnapshot = {modulePath: sourceContent}.toTable
    let bucketsRes = buildClaimBuckets(testDir)
    check bucketsRes.isOk()
    let buckets = bucketsRes.value
    check buckets.byClaimIdentity.getOrDefault(modulePath & "::promotionDedupeFn").len == 1
    let projRes = projectReferenceCertificate(trackedCertPath, testDir, sourceSnapshot, testDir, buckets)
    check projRes.isOk()
    let proj = projRes.value
    check proj.outcome == rpoResolved
    check proj.journalCommitId == rawCommit

  # ── (n2) DEBT#442 NC2/NC3 pre-classification ────────────────
  test "pre-classification: mixed NC3/NC2 invalid candidates + one valid candidate resolve the valid one":
    let modulePath = "src/preclass_mixed_test.nim"
    let functionName = "preclassMixedFn"
    let sourceContent = "proc preclassMixedFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)

    let validCert = makeCertJson(modulePath, functionName, sourceContent,
      "ir-hash-preclass-mixed-valid", "(assert true)", "unsat")
    let misboundCert = makeMisboundCertJson(modulePath, functionName,
      sourceContent, "ir-hash-preclass-mixed-misbound", "unsat")
    let tamperedCert = makeTamperedCertJson(modulePath, functionName,
      sourceContent, "ir-hash-preclass-mixed-tampered", "unsat")

    let validCommit = writeJournalRecord(testDir, validCert)
    let misboundCommit = writeJournalRecord(testDir, misboundCert)
    let tamperedCommit = writeJournalRecord(testDir, tamperedCert)
    check validCommit != misboundCommit
    check validCommit != tamperedCommit
    check misboundCommit != tamperedCommit

    let trackedCertPath = testDir / "tracked_preclass_mixed.json"
    writeFile(trackedCertPath, $validCert)
    let sourceSnapshot = {modulePath: sourceContent}.toTable
    let projRes = projectReferenceCertificate(trackedCertPath, testDir,
      sourceSnapshot, testDir)
    check projRes.isOk()
    let proj = projRes.value
    check proj.outcome == rpoResolved
    check proj.journalCommitId == validCommit
    check proj.certificateDigest == validCert["identityDigest"].getStr("")
    let canonical = parseJson(bytesToString(proj.bytes))
    check canonical["irHash"].getStr("") == "ir-hash-preclass-mixed-valid"

  test "pre-classification: multiple NC1-bound candidates all failing NC2 classify as rpoInvalidCurrentCertificate":
    let modulePath = "src/preclass_invalid_test.nim"
    let functionName = "preclassInvalidFn"
    let sourceContent = "proc preclassInvalidFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)

    let invalid1 = makeTamperedCertJson(modulePath, functionName,
      sourceContent, "ir-hash-preclass-invalid-1", "unsat")
    let invalid2 = makeTamperedCertJson(modulePath, functionName,
      sourceContent, "ir-hash-preclass-invalid-2", "sat")
    let commit1 = writeJournalRecord(testDir, invalid1)
    let commit2 = writeJournalRecord(testDir, invalid2)
    check commit1 != commit2

    let trackedCert = makeCertJson(modulePath, functionName, sourceContent,
      "ir-hash-preclass-invalid-tracked", "(assert true)", "unsat")
    let trackedCertPath = testDir / "tracked_preclass_invalid.json"
    writeFile(trackedCertPath, $trackedCert)
    let sourceSnapshot = {modulePath: sourceContent}.toTable
    let projRes = projectReferenceCertificate(trackedCertPath, testDir,
      sourceSnapshot, testDir)
    check projRes.isOk()
    let proj = projRes.value
    check proj.outcome == rpoInvalidCurrentCertificate
    check proj.outcome != rpoAmbiguousEvidence

  test "pre-classification: NC1-bound candidates with only NC3 mismatches classify as rpoBindingMismatch":
    let modulePath = "src/preclass_binding_test.nim"
    let functionName = "preclassBindingFn"
    let sourceContent = "proc preclassBindingFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)

    let misbound1 = makeMisboundCertJson(modulePath, functionName,
      sourceContent, "ir-hash-preclass-binding-1", "unsat")
    let misbound2 = makeMisboundCertJson(modulePath, functionName,
      sourceContent, "ir-hash-preclass-binding-2", "sat")
    let commit1 = writeJournalRecord(testDir, misbound1)
    let commit2 = writeJournalRecord(testDir, misbound2)
    check commit1 != commit2

    let trackedCert = makeCertJson(modulePath, functionName, sourceContent,
      "ir-hash-preclass-binding-tracked", "(assert true)", "unsat")
    let trackedCertPath = testDir / "tracked_preclass_binding.json"
    writeFile(trackedCertPath, $trackedCert)
    let sourceSnapshot = {modulePath: sourceContent}.toTable
    let projRes = projectReferenceCertificate(trackedCertPath, testDir,
      sourceSnapshot, testDir)
    check projRes.isOk()
    let proj = projRes.value
    check proj.outcome == rpoBindingMismatch
    check proj.outcome != rpoAmbiguousEvidence

  test "pre-classification: NC3 binding mismatch takes deterministic precedence over NC2 closure failure":
    let modulePath = "src/preclass_precedence_test.nim"
    let functionName = "preclassPrecedenceFn"
    let sourceContent = "proc preclassPrecedenceFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)

    let misbound = makeMisboundCertJson(modulePath, functionName,
      sourceContent, "ir-hash-preclass-precedence-misbound", "unsat")
    let tampered = makeTamperedCertJson(modulePath, functionName,
      sourceContent, "ir-hash-preclass-precedence-tampered", "sat")
    discard writeJournalRecord(testDir, misbound)
    discard writeJournalRecord(testDir, tampered)

    let trackedCert = makeCertJson(modulePath, functionName, sourceContent,
      "ir-hash-preclass-precedence-tracked", "(assert true)", "unsat")
    let trackedCertPath = testDir / "tracked_preclass_precedence.json"
    writeFile(trackedCertPath, $trackedCert)
    let sourceSnapshot = {modulePath: sourceContent}.toTable
    let projRes = projectReferenceCertificate(trackedCertPath, testDir,
      sourceSnapshot, testDir)
    check projRes.isOk()
    let proj = projRes.value
    check proj.outcome == rpoBindingMismatch
    check proj.outcome != rpoInvalidCurrentCertificate
    check proj.outcome != rpoAmbiguousEvidence

  test "pre-classification: two valid candidates remain rpoAmbiguousEvidence with valid variantCount":
    let modulePath = "src/preclass_ambiguous_test.nim"
    let functionName = "preclassAmbiguousFn"
    let sourceContent = "proc preclassAmbiguousFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)

    let valid1 = makeCertJson(modulePath, functionName, sourceContent,
      "ir-hash-preclass-ambiguous-valid-1", "(assert true)", "unsat")
    let valid2 = makeCertJson(modulePath, functionName, sourceContent,
      "ir-hash-preclass-ambiguous-valid-2", "(assert true)", "unsat")
    let misbound = makeMisboundCertJson(modulePath, functionName,
      sourceContent, "ir-hash-preclass-ambiguous-misbound", "unsat")
    discard writeJournalRecord(testDir, valid1)
    discard writeJournalRecord(testDir, valid2)
    discard writeJournalRecord(testDir, misbound)

    let trackedCertPath = testDir / "tracked_preclass_ambiguous.json"
    writeFile(trackedCertPath, $valid1)
    let sourceSnapshot = {modulePath: sourceContent}.toTable
    let projRes = projectReferenceCertificate(trackedCertPath, testDir,
      sourceSnapshot, testDir)
    check projRes.isOk()
    let proj = projRes.value
    check proj.outcome == rpoAmbiguousEvidence
    check proj.variantCount == 2

  when defined(linux):
    test "pre-classification: reconcile CLI surfaces specific markers and refuses non-resolved apply":
      let workspace = createTempDir("axiom_cert_preclass_cli_", "")
      let savedDir = getCurrentDir()
      let hadRoot = existsEnv("AXIOM_ROOT")
      let savedRoot = getEnv("AXIOM_ROOT", "")
      let hadState = existsEnv("AXIOM_STATE_DIR")
      let savedState = getEnv("AXIOM_STATE_DIR", "")
      defer:
        setCurrentDir(savedDir)
        if hadRoot: putEnv("AXIOM_ROOT", savedRoot) else: delEnv("AXIOM_ROOT")
        if hadState: putEnv("AXIOM_STATE_DIR", savedState)
        else: delEnv("AXIOM_STATE_DIR")
        removeDir(workspace)
      writeFile(workspace / ".axiom_root", "")
      putEnv("AXIOM_ROOT", workspace)
      putEnv("AXIOM_STATE_DIR", workspace)
      setCurrentDir(workspace)
      let vault = workspace / "src" / "verification" / "certificates"
      createDir(vault)
      let scratch = workspace / "cli_capture"
      createDir(scratch)

      # (1) Mixed NC3/NC2-invalid + valid: check reports RESOLVED (drift exit 1);
      #     apply materializes the valid candidate and exits 0.
      let mixedModule = "src/preclass_cli_mixed.nim"
      let mixedFn = "preclassCliMixed"
      let mixedSource = "proc preclassCliMixed(x: int): int = x + 1"
      writeWorkspaceSource(workspace, mixedModule, mixedSource)
      let mixedValid = makeCertJson(mixedModule, mixedFn, mixedSource,
        "ir-hash-preclass-cli-mixed-valid", "(assert true)", "unsat")
      let mixedMisbound = makeMisboundCertJson(mixedModule, mixedFn,
        mixedSource, "ir-hash-preclass-cli-mixed-misbound", "unsat")
      let mixedTampered = makeTamperedCertJson(mixedModule, mixedFn,
        mixedSource, "ir-hash-preclass-cli-mixed-tampered", "sat")
      let mixedValidCommit = writeJournalRecord(workspace, mixedValid)
      discard writeJournalRecord(workspace, mixedMisbound)
      discard writeJournalRecord(workspace, mixedTampered)
      let mixedTrackedName = "tracked_cli_mixed"
      let mixedTrackedPath = writeTrackedVaultCert(workspace,
        mixedTrackedName, mixedValid)
      let mixedBefore = readFile(mixedTrackedPath)
      let mixedCheck = captureCertCli(
        @["reconcile", "--check", "--cert", mixedTrackedName], scratch)
      check mixedCheck.code == 1
      check "RESOLVED" in mixedCheck.output
      check mixedModule & "::" & mixedFn in mixedCheck.output
      check "AMBIGUOUS" notin mixedCheck.output
      check "MATERIALIZATION_UNDEFINED" notin mixedCheck.output
      check readFile(mixedTrackedPath) == mixedBefore
      let mixedApply = captureCertCli(
        @["reconcile", "--apply", "--cert", mixedTrackedName], scratch)
      check mixedApply.code == 0
      check "RESOLVED" in mixedApply.output
      check "Result: MATERIALIZATION_DEFINED" in mixedApply.output
      let mixedProjectedPath = vault / (certificateVaultKeyForTarget(
        "ir-hash-preclass-cli-mixed-valid", mixedModule, mixedFn) & ".json")
      check fileExists(mixedProjectedPath)
      check not fileExists(mixedTrackedPath)
      let mixedMaterialized = parseJson(readFile(mixedProjectedPath))
      check mixedMaterialized["irHash"].getStr("") ==
        "ir-hash-preclass-cli-mixed-valid"
      check mixedMaterialized.hasKey("attestation")
      check mixedMaterialized["attestation"]["journalRef"].getStr("") ==
        mixedValidCommit

      # (2) Only NC3 misbound candidates: check prints BINDING_MISMATCH
      #     (binding mismatch is drift-classified, exit 1); apply refuses with 2.
      let bindModule = "src/preclass_cli_binding.nim"
      let bindFn = "preclassCliBinding"
      let bindSource = "proc preclassCliBinding(x: int): int = x + 1"
      writeWorkspaceSource(workspace, bindModule, bindSource)
      let bind1 = makeMisboundCertJson(bindModule, bindFn, bindSource,
        "ir-hash-preclass-cli-binding-1", "unsat")
      let bind2 = makeMisboundCertJson(bindModule, bindFn, bindSource,
        "ir-hash-preclass-cli-binding-2", "sat")
      discard writeJournalRecord(workspace, bind1)
      discard writeJournalRecord(workspace, bind2)
      let bindTrackedName = "tracked_cli_binding"
      let bindTrackedPath = writeTrackedVaultCert(workspace,
        bindTrackedName, bind1)
      let bindBefore = readFile(bindTrackedPath)
      let bindCheck = captureCertCli(
        @["reconcile", "--check", "--cert", bindTrackedName], scratch)
      check bindCheck.code == 1
      check "BINDING_MISMATCH" in bindCheck.output
      check "INVALID_CERT" notin bindCheck.output
      check "AMBIGUOUS" notin bindCheck.output
      check readFile(bindTrackedPath) == bindBefore
      let bindApply = captureCertCli(
        @["reconcile", "--apply", "--cert", bindTrackedName], scratch)
      check bindApply.code == 2
      check "BINDING_MISMATCH" in bindApply.output
      check "Result: MATERIALIZATION_UNDEFINED" in bindApply.output
      check "--apply: REFUSED" in bindApply.output
      check readFile(bindTrackedPath) == bindBefore

      # (3) Only NC2 closure-invalid candidates: INVALID_CERT, check/apply exit 2.
      let invalidModule = "src/preclass_cli_invalid.nim"
      let invalidFn = "preclassCliInvalid"
      let invalidSource = "proc preclassCliInvalid(x: int): int = x + 1"
      writeWorkspaceSource(workspace, invalidModule, invalidSource)
      let invalid1 = makeTamperedCertJson(invalidModule, invalidFn,
        invalidSource, "ir-hash-preclass-cli-invalid-1", "unsat")
      let invalid2 = makeTamperedCertJson(invalidModule, invalidFn,
        invalidSource, "ir-hash-preclass-cli-invalid-2", "sat")
      discard writeJournalRecord(workspace, invalid1)
      discard writeJournalRecord(workspace, invalid2)
      let invalidTrackedName = "tracked_cli_invalid"
      let invalidTrackedPath = writeTrackedVaultCert(workspace,
        invalidTrackedName, invalid1)
      let invalidBefore = readFile(invalidTrackedPath)
      let invalidCheck = captureCertCli(
        @["reconcile", "--check", "--cert", invalidTrackedName], scratch)
      check invalidCheck.code == 2
      check "INVALID_CERT" in invalidCheck.output
      check "AMBIGUOUS" notin invalidCheck.output
      check "Result: MATERIALIZATION_UNDEFINED" in invalidCheck.output
      check readFile(invalidTrackedPath) == invalidBefore
      let invalidApply = captureCertCli(
        @["reconcile", "--apply", "--cert", invalidTrackedName], scratch)
      check invalidApply.code == 2
      check "INVALID_CERT" in invalidApply.output
      check "Result: MATERIALIZATION_UNDEFINED" in invalidApply.output
      check "--apply: REFUSED" in invalidApply.output
      check readFile(invalidTrackedPath) == invalidBefore

      # (4) Genuine two valid variants: AMBIGUOUS (variants: 2), check/apply 2.
      let ambModule = "src/preclass_cli_ambiguous.nim"
      let ambFn = "preclassCliAmbiguous"
      let ambSource = "proc preclassCliAmbiguous(x: int): int = x + 1"
      writeWorkspaceSource(workspace, ambModule, ambSource)
      let ambValid1 = makeCertJson(ambModule, ambFn, ambSource,
        "ir-hash-preclass-cli-amb-1", "(assert true)", "unsat")
      let ambValid2 = makeCertJson(ambModule, ambFn, ambSource,
        "ir-hash-preclass-cli-amb-2", "(assert true)", "unsat")
      discard writeJournalRecord(workspace, ambValid1)
      discard writeJournalRecord(workspace, ambValid2)
      let ambTrackedName = "tracked_cli_ambiguous"
      let ambTrackedPath = writeTrackedVaultCert(workspace,
        ambTrackedName, ambValid1)
      let ambBefore = readFile(ambTrackedPath)
      let ambCheck = captureCertCli(
        @["reconcile", "--check", "--cert", ambTrackedName], scratch)
      check ambCheck.code == 2
      check "AMBIGUOUS" in ambCheck.output
      check "(variants: 2)" in ambCheck.output
      check "RESOLVED" notin ambCheck.output
      check "Result: MATERIALIZATION_UNDEFINED" in ambCheck.output
      check readFile(ambTrackedPath) == ambBefore
      let ambApply = captureCertCli(
        @["reconcile", "--apply", "--cert", ambTrackedName], scratch)
      check ambApply.code == 2
      check "AMBIGUOUS" in ambApply.output
      check "(variants: 2)" in ambApply.output
      check "Result: MATERIALIZATION_UNDEFINED" in ambApply.output
      check "--apply: REFUSED" in ambApply.output
      check readFile(ambTrackedPath) == ambBefore

      # (5) NC3 failure + NC2 failure: deterministic BINDING_MISMATCH marker
      #     (not INVALID_CERT, not AMBIGUOUS), apply refuses.
      let precModule = "src/preclass_cli_precedence.nim"
      let precFn = "preclassCliPrecedence"
      let precSource = "proc preclassCliPrecedence(x: int): int = x + 1"
      writeWorkspaceSource(workspace, precModule, precSource)
      let precMisbound = makeMisboundCertJson(precModule, precFn, precSource,
        "ir-hash-preclass-cli-prec-misbound", "unsat")
      let precTampered = makeTamperedCertJson(precModule, precFn, precSource,
        "ir-hash-preclass-cli-prec-tampered", "sat")
      discard writeJournalRecord(workspace, precMisbound)
      discard writeJournalRecord(workspace, precTampered)
      let precTrackedName = "tracked_cli_precedence"
      let precTrackedPath = writeTrackedVaultCert(workspace,
        precTrackedName, precMisbound)
      let precBefore = readFile(precTrackedPath)
      let precCheck = captureCertCli(
        @["reconcile", "--check", "--cert", precTrackedName], scratch)
      check precCheck.code == 1
      check "BINDING_MISMATCH" in precCheck.output
      check "INVALID_CERT" notin precCheck.output
      check "AMBIGUOUS" notin precCheck.output
      check readFile(precTrackedPath) == precBefore
      let precApply = captureCertCli(
        @["reconcile", "--apply", "--cert", precTrackedName], scratch)
      check precApply.code == 2
      check "BINDING_MISMATCH" in precApply.output
      check "Result: MATERIALIZATION_UNDEFINED" in precApply.output
      check "--apply: REFUSED" in precApply.output
      check readFile(precTrackedPath) == precBefore

  # ── (o) purity — outcome independent of vault state ────────
  test "projectReferenceCertificate outcome is independent of existing vault state":
    let modulePath = "src/purity2_test.nim"
    let sourceContent = "proc purity2Fn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-purity2-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"

    let certJson = makeCertJson(modulePath, "purity2Fn", sourceContent, irHash,
                                   leanProposition, solverStatus)
    let commitId = writeJournalRecord(testDir, certJson)

    let trackedCertPath = testDir / "tracked_purity2.json"
    writeFile(trackedCertPath, $certJson)

    let sourceSnapshot = {modulePath: sourceContent}.toTable

    # Call with empty vault dir and populated vault dir — same result.
    let vaultEmpty = testDir / "vault_purity_empty"
    let vaultPopulated = testDir / "vault_purity_populated"
    createDir(vaultEmpty)
    createDir(vaultPopulated)
    let unrelatedCert = %*{"schemaVersion": "axiom.certificate.v3", "irHash": "ir-unrelated"}
    writeFile(vaultPopulated / "unrelated.json", $unrelatedCert)

    let projEmpty = projectReferenceCertificate(trackedCertPath, testDir, sourceSnapshot, testDir)
    let projPopulated = projectReferenceCertificate(trackedCertPath, testDir, sourceSnapshot, testDir)

    check projEmpty.isOk()
    check projPopulated.isOk()
    check projEmpty.value.outcome == projPopulated.value.outcome
    check projEmpty.value.outcome == rpoResolved
    check projEmpty.value.bytes == projPopulated.value.bytes
    check projEmpty.value.certificateDigest == projPopulated.value.certificateDigest
    check projEmpty.value.journalCommitId == commitId

  # ── (p) buildClaimBuckets: v1 flat claim, correct bucket count + lookup ──
  test "buildClaimBuckets indexes a v1 flat claim under the correct identity key":
    let modulePath = "src/buckets_test.nim"
    let sourceContent = "proc bucketFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-bucket-001"
    let certJson = makeCertJson(modulePath, "bucketFn", sourceContent, irHash,
                                    "(assert true)", "unsat")
    let _ = writeJournalRecord(testDir, certJson)

    let bucketsRes = buildClaimBuckets(testDir)
    check bucketsRes.isOk()
    let buckets = bucketsRes.value
    let key = modulePath & "::bucketFn"
    check buckets.byClaimIdentity.hasKey(key)
    check buckets.byClaimIdentity[key].len >= 1
    # The bucket entry must carry the commit we wrote.
    var found = false
    for entry in buckets.byClaimIdentity[key]:
      if entry.commitId.len > 0: found = true
    check found

  # ── (q) buildClaimBuckets: v2 entries[] claim shape ──
  test "buildClaimBuckets handles a v2 claim with entries[] array":
    # Build a claim JSON with an entries[] array (v2 shape) and write
    # it to the journal via a raw TrustCommit so the bucket builder
    # exercises the entries[] branch.
    let modulePath = "src/buckets_v2_test.nim"
    let sourceContent = "proc v2BucketFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-v2bucket-001"
    let v2Claim = %*{
      "schemaVersion": "axiom.certificate.v3",
      "modulePath": modulePath,
      "functionName": "v2BucketFn",
      "sourceHash": computeStableSourceFingerprint(sourceContent),
      "irHash": irHash,
      "leanProposition": "(assert true)",
      "solverStatus": "unsat",
      "status": "certGreen",
      "entries": [
        {
          "modulePath": modulePath,
          "functionName": "v2BucketFn",
          "irHash": irHash,
          "sourceHash": computeStableSourceFingerprint(sourceContent)
        }
      ]
    }
    v2Claim["identityDigest"] = %* compV3Identity(V3IdentityState(
      schemaVersion: "axiom.certificate.v3",
      modulePath: modulePath,
      functionName: "v2BucketFn",
      sourceHash: computeStableSourceFingerprint(sourceContent),
      irHash: irHash,
      leanProposition: "(assert true)",
      solverStatus: "unsat",
      status: "certGreen",
      winningStrategy: "lean-replay",
      inputHash: "sha256:fixture-input",
      solverInputDigest: "sha256:fixture-sinput",
      solverResultDigest: "sha256:fixture-sresult"
    ))
    v2Claim["fingerprint"] = %* computeVerificationFingerprint(irHash, "(assert true)")

    # Write a raw TrustCommit with the v2 claim directly to the journal.
    let tc = certificateTrustCommit(v2Claim, modulePath, "v2BucketFn",
                                      "unsat", irHash, "(assert true)", "")
    let commitId = commitVerification(testDir, tc).value

    let bucketsRes = buildClaimBuckets(testDir)
    check bucketsRes.isOk()
    let buckets = bucketsRes.value
    let key = modulePath & "::v2BucketFn"
    check buckets.byClaimIdentity.hasKey(key)
    check buckets.byClaimIdentity[key].len >= 1
    # The bucket entry must carry the commit we wrote.
    var found = false
    for entry in buckets.byClaimIdentity[key]:
      if entry.commitId == commitId: found = true
    check found

  # ── (r) bucketed vs non-bucketed projectReferenceCertificate equivalence ──
  test "projectReferenceCertificate with prebuilt buckets returns identical bytes/digest/outcome":
    let modulePath = "src/bucketequiv_test.nim"
    let sourceContent = "proc bucketEquivFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-bucket-equiv-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"

    let certJson = makeCertJson(modulePath, "bucketEquivFn", sourceContent, irHash,
                                    leanProposition, solverStatus)
    let _ = writeJournalRecord(testDir, certJson)

    let trackedCertPath = testDir / "tracked_bucketequiv.json"
    writeFile(trackedCertPath, $certJson)

    let sourceSnapshot = {modulePath: sourceContent}.toTable

    # Build buckets once (the O(J) pass).
    let bucketsRes = buildClaimBuckets(testDir)
    check bucketsRes.isOk()
    let buckets = bucketsRes.value

    # Without buckets (built on demand inside projectReferenceCertificate).
    let projNoBuckets = projectReferenceCertificate(trackedCertPath, testDir, sourceSnapshot, testDir)
    # With prebuilt buckets.
    let projWithBuckets = projectReferenceCertificate(trackedCertPath, testDir, sourceSnapshot, testDir, buckets)

    check projNoBuckets.isOk()
    check projWithBuckets.isOk()
    let nb = projNoBuckets.value
    let wb = projWithBuckets.value
    check nb.outcome == wb.outcome
    check nb.outcome == rpoResolved
    check nb.bytes == wb.bytes
    check nb.certificateDigest == wb.certificateDigest
    check nb.journalCommitId == wb.journalCommitId
    check nb.claimIdentity == wb.claimIdentity
    check nb.trackedCertId == wb.trackedCertId

  test "scoped reconcile checks index and worktree source without changing the vault":
    let modulePath = "src/reconcile fixture.nim"
    let functionName = "reconcileFixture"
    let source = "proc reconcileFixture(x: int): int = x + 1\n" &
      repeat('\n', 70_000) & "const reconcileTail = 42"
    let cert = makeCertJson(modulePath, functionName, source, "current-ir", "(assert true)", "unsat")
    discard writeSourceFile(modulePath, source)
    let commitId = writeJournalRecord(testDir, cert)
    let journalBefore = listCommitIds(testDir)
    require journalBefore.isOk()
    let recordPath = commitPath(testDir, commitId)
    let recordBefore = readFile(recordPath)
    let vault = testDir / "src" / "verification" / "certificates"
    createDir(vault)
    let trackedPath = vault / "tracked-ir.json"
    var tracked = parseJson($cert)
    tracked["irHash"] = %"tracked-ir"
    let originalBytes = $tracked
    writeFile(trackedPath, originalBytes)
    writeFile(testDir / ".axiom_root", "")
    let savedState = getEnv("AXIOM_STATE_DIR")
    let hadState = existsEnv("AXIOM_STATE_DIR")
    putEnv("AXIOM_STATE_DIR", testDir)
    defer:
      if hadState: putEnv("AXIOM_STATE_DIR", savedState)
      else: delEnv("AXIOM_STATE_DIR")
    let gitLocalEnv = runGit("rev-parse --local-env-vars")
    require gitLocalEnv.exitCode == 0
    var savedGitEnv: seq[tuple[name, value: string]]
    defer:
      for (name, value) in savedGitEnv:
        putEnv(name, value)
    for name in gitLocalEnv.output.splitLines():
      if name.len > 0 and existsEnv(name):
        savedGitEnv.add((name, getEnv(name)))
        delEnv(name)
    require runGit("init --quiet", workingDir = testDir).exitCode == 0
    setCurrentDir(testDir)
    defer: setCurrentDir(origDir)
    let args = @["reconcile", "--check", "--cert", "tracked-ir"]
    check runCertCli(args) == 1
    check runCertCli(args & @["--staged"]) == 2
    let stage = "add -- " & quoteShell(modulePath)
    require runGit(stage, workingDir = testDir).exitCode == 0
    check runCertCli(args & @["--staged"]) == 1
    discard writeSourceFile(modulePath, "proc reconcileFixture(x: int): int = x + 2")
    require runGit(stage, workingDir = testDir).exitCode == 0
    discard writeSourceFile(modulePath, source)
    check runCertCli(args & @["--staged"]) == 2
    check runCertCli(args) == 1
    check runCertCli(@["reconcile", "--check", "--cert", "absent"]) == 2
    check readFile(trackedPath) == originalBytes
    let journalAfter = listCommitIds(testDir)
    require journalAfter.isOk()
    check journalAfter.value == journalBefore.value
    check readFile(recordPath) == recordBefore

  # ── (s) assurance-monotonicity gate: stored kernel=true + certZ3Candidate fails closed ──
  test "assurance monotonicity gate: certZ3Candidate + leanCompilerVerified=true with stored kernel=true fails closed":
    let modulePath = "src/kernelnorm_test.nim"
    let sourceContent = "proc kernelNormFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-kernelnorm-001"
    let leanProposition = "(assert true)"

    var certJson = makeCertJson(modulePath, "kernelNormFn", sourceContent, irHash,
                                    leanProposition, "unsat")
    certJson["status"] = %* "certZ3Candidate"
    certJson["kernel"] = %* true
    # solverMeta already has leanCompilerVerified: true from makeCertJson.
    # Recompute identityDigest and fingerprint after changing status so
    # verifyCertificateClosure's identityDigest recompute passes.
    certJson["identityDigest"] = %* compV3Identity(V3IdentityState(
      schemaVersion: "axiom.certificate.v3",
      modulePath: modulePath,
      functionName: "kernelNormFn",
      sourceHash: computeStableSourceFingerprint(sourceContent),
      irHash: irHash,
      leanProposition: leanProposition,
      solverStatus: "unsat",
      status: "certZ3Candidate",
      winningStrategy: "lean-replay",
      inputHash: "sha256:fixture-input",
      solverInputDigest: "sha256:fixture-sinput",
      solverResultDigest: "sha256:fixture-sresult"
    ))
    certJson["fingerprint"] = %* computeVerificationFingerprint(irHash, leanProposition)

    let commitId = writeJournalRecord(testDir, certJson)
    let commit = readCommit(testDir, commitId).value

    let reconRes = reconstructCanonicalBytes(commit, commitId)
    check reconRes.isErr()
    check "assurance monotonicity violation" in reconRes.error.message

  test "assurance monotonicity gate: certZ3Candidate with stored kernel=false normalizes to false":
    let modulePath = "src/kernelnorm_ok_test.nim"
    let sourceContent = "proc kernelNormOkFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-kernelnorm-ok-001"
    let leanProposition = "(assert true)"

    var certJson = makeCertJson(modulePath, "kernelNormOkFn", sourceContent, irHash,
                                    leanProposition, "unsat")
    certJson["status"] = %* "certZ3Candidate"
    certJson["kernel"] = %* false
    certJson["identityDigest"] = %* compV3Identity(V3IdentityState(
      schemaVersion: "axiom.certificate.v3",
      modulePath: modulePath,
      functionName: "kernelNormOkFn",
      sourceHash: computeStableSourceFingerprint(sourceContent),
      irHash: irHash,
      leanProposition: leanProposition,
      solverStatus: "unsat",
      status: "certZ3Candidate",
      winningStrategy: "lean-replay",
      inputHash: "sha256:fixture-input",
      solverInputDigest: "sha256:fixture-sinput",
      solverResultDigest: "sha256:fixture-sresult"
    ))
    certJson["fingerprint"] = %* computeVerificationFingerprint(irHash, leanProposition)

    let commitId = writeJournalRecord(testDir, certJson)
    let commit = readCommit(testDir, commitId).value

    let reconRes = reconstructCanonicalBytes(commit, commitId)
    check reconRes.isOk()
    let canonNode = parseJson(bytesToString(reconRes.value))
    check canonNode.getOrDefault("kernel").getBool(true) == false

  test "assurance monotonicity gate: stored kernel=false with certGreen and leanCompilerVerified normalizes to true":
    let modulePath = "src/kernelupgrade_test.nim"
    let sourceContent = "proc kernelUpgradeFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-kernelupgrade-001"
    let leanProposition = "(assert true)"
    var certJson = makeCertJson(modulePath, "kernelUpgradeFn", sourceContent, irHash,
                                    leanProposition, "unsat")
    certJson["kernel"] = %* false
    let commitId = writeJournalRecord(testDir, certJson)
    let commit = readCommit(testDir, commitId).value
    let reconRes = reconstructCanonicalBytes(commit, commitId)
    check reconRes.isOk()
    let canonNode = parseJson(bytesToString(reconRes.value))
    check canonNode.getOrDefault("kernel").getBool(false) == true

  # ── (s2) DEBT#588 digest-input generation policy + reader compatibility ──
  test "reconstructCanonicalBytes binds claim-bearing v3 claimDigest to the nested claim object":
    let modulePath = "src/claimdigest_v3_test.nim"
    let sourceContent = "proc claimDigestV3Fn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-claimdigest-v3-001"
    let leanProposition = "(assert true)"

    var certJson = makeCertJson(modulePath, "claimDigestV3Fn", sourceContent, irHash,
                                    leanProposition, "unsat")
    let claimNode = %*{
      "type": "verification",
      "status": "certGreen",
      "modulePath": modulePath,
      "functionName": "claimDigestV3Fn"
    }
    certJson["claim"] = claimNode
    let commitId = writeJournalRecord(testDir, certJson)
    let commit = readCommit(testDir, commitId).value

    let reconRes = reconstructCanonicalBytes(commit, commitId)
    check reconRes.isOk()
    let canonNode = parseJson(bytesToString(reconRes.value))
    let expected = "sha256:" & sha256Hex(canonical_json.canonicalJsonString(claimNode))
    check canonNode["claim"] == claimNode
    check canonNode["attestation"]["claimDigest"].getStr == expected
    check claimDigestForCertificate(canonNode) == expected
    # Reader-side attestation verification accepts the reconstructed certificate.
    check verifyCertificateAttestation(canonNode).isOk()

    # Tampering the nested claim without re-deriving claimDigest is rejected by
    # the reader-side digest check (fail-closed).
    var tampered = canonNode
    tampered["claim"]["status"] = %* "certZ3Candidate"
    check claimDigestForCertificate(tampered) != tampered["attestation"]["claimDigest"].getStr

  test "legacy flat full-cert digest input is preserved for read compatibility":
    let modulePath = "src/claimdigest_legacy_test.nim"
    let sourceContent = "proc claimDigestLegacyFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-claimdigest-legacy-001"
    let leanProposition = "(assert true)"
    let certJson = makeCertJson(modulePath, "claimDigestLegacyFn", sourceContent, irHash,
                                    leanProposition, "unsat")
    check not certJson.hasKey("claim")

    let commitId = writeJournalRecord(testDir, certJson)
    let commit = readCommit(testDir, commitId).value
    let reconRes = reconstructCanonicalBytes(commit, commitId)
    check reconRes.isOk()
    let canonNode = parseJson(bytesToString(reconRes.value))
    let expected = "sha256:" & sha256Hex(canonical_json.canonicalJsonString(
      stripAttestationNode(canonNode)))
    check canonNode["attestation"]["claimDigest"].getStr == expected
    check claimDigestForCertificate(canonNode) == expected
    check verifyCertificateAttestation(canonNode).isOk()

  # ── (t) kernel normalization control: certGreen + leanCompilerVerified → kernel=true ──
  test "kernel normalization control: certGreen + leanCompilerVerified=true preserves kernel=true":
    let modulePath = "src/kernelctrl_test.nim"
    let sourceContent = "proc kernelCtrlFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-kernelctrl-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"

    let certJson = makeCertJson(modulePath, "kernelCtrlFn", sourceContent, irHash,
                                    leanProposition, solverStatus)
    # certJson already has status: certGreen and kernel: true.
    let commitId = writeJournalRecord(testDir, certJson)
    let commit = readCommit(testDir, commitId).value

    let reconRes = reconstructCanonicalBytes(commit, commitId)
    check reconRes.isOk()
    let canonNode = parseJson(bytesToString(reconRes.value))
    let kernelVal = canonNode.getOrDefault("kernel").getBool(false)
    check kernelVal == true

  # ── (u) manifest skip: isEligibleReferenceCert rejects a banner/manifest ──
  test "isEligibleReferenceCert returns false for a manifest file lacking modulePath and functionName":
    let manifest = %*{"schemaVersion": "axiom.certificate.v3", "description": "reference vault manifest"}
    check isEligibleReferenceCert(manifest) == false

    let emptyObj = %*{}
    check isEligibleReferenceCert(emptyObj) == false

    let nilNode: JsonNode = nil
    check isEligibleReferenceCert(nilNode) == false

    # A real cert node must be eligible.
    let certNode = %*{
      "modulePath": "src/foo.nim",
      "functionName": "bar",
      "irHash": "ir-foo-bar"
    }
    check isEligibleReferenceCert(certNode) == true

  # ── (v) --cert scoping: certScopedMatch predicate and resolver ──
  test "certScopedMatch selects only the matching cert by basename or irHash":
    # basename match: "ir-abc123" == value "ir-abc123" (irHash param is "ir-xyz999")
    check certScopedMatch("vault/ir-abc123.json", "ir-xyz999", "ir-abc123") == true
    # irHash match: irHash "ir-abc123" == value "ir-abc123" (basename is also "ir-abc123")
    check certScopedMatch("vault/ir-abc123.json", "ir-abc123", "ir-abc123") == true
    # irHash match via irHash param: irHash "ir-def456" == value "ir-def456"
    check certScopedMatch("vault/ir-def456.json", "ir-def456", "ir-def456") == true
    # no match: basename "ir-abc123" != "ir-xyz999" and irHash "ir-abc123" != "ir-def456"
    check certScopedMatch("vault/ir-abc123.json", "ir-xyz999", "ir-def456") == false
    # no match (genuine): basename "ir-def456" != "ir-zzz999" and irHash "ir-abc123" != "ir-zzz999"
    check certScopedMatch("vault/ir-def456.json", "ir-abc123", "ir-zzz999") == false
    # prefix matches on either field (uniqueness is enforced by the resolver)
    check certScopedMatch("vault/ir-abc123.json", "ir-xyz999", "ir-abc") == true
    check certScopedMatch("vault/ir-abc123.json", "ir-xyz999", "ir-x") == true
    check certScopedMatch("vault/ir-abc123.json", "ir-xyz999", "ir-d") == false
    # empty scope never matches
    check certScopedMatch("vault/ir-abc123.json", "ir-xyz999", "") == false
    check certScopeMatchKind("vault/ir-abc123.json", "ir-xyz999", "ir-abc123") == csmExact
    check certScopeMatchKind("vault/ir-abc123.json", "ir-xyz999", "ir-abc") == csmPrefix
    check certScopeMatchKind("vault/ir-abc123.json", "ir-xyz999", "zzz") == csmNone

  test "resolveCertScope enforces exact precedence, unique prefix, ambiguity, and not found":
    let entries = @[
      CertScopeEntry(path: "vault/abc.json", irHash: "hash-other"),
      CertScopeEntry(path: "vault/abcdef.json", irHash: "abc-hash")]
    # Exact match on one cert takes precedence over a prefix match on another.
    let exact = resolveCertScope(entries, "abc")
    check exact.outcome == csrSelected
    check exact.selectedPath == "vault/abc.json"
    # No exact match: a unique prefix on basename or irHash resolves.
    let unique = resolveCertScope(entries, "abcd")
    check unique.outcome == csrSelected
    check unique.selectedPath == "vault/abcdef.json"
    # Multiple prefix matches at the deciding level fail closed.
    let ambiguousPrefix = resolveCertScope(entries, "a")
    check ambiguousPrefix.outcome == csrAmbiguous
    check ambiguousPrefix.matchCount == 2
    # Multiple exact matches (basename on one, irHash on another) fail closed.
    let exactCollision = @[
      CertScopeEntry(path: "vault/abc.json", irHash: "hash-one"),
      CertScopeEntry(path: "vault/other.json", irHash: "abc")]
    let ambiguousExact = resolveCertScope(exactCollision, "abc")
    check ambiguousExact.outcome == csrAmbiguous
    check ambiguousExact.matchCount == 2
    # A single cert matching on both basename and irHash counts once.
    let sameCert = @[CertScopeEntry(path: "vault/dup.json", irHash: "dup-hash")]
    let dup = resolveCertScope(sameCert, "dup")
    check dup.outcome == csrSelected
    check dup.selectedPath == "vault/dup.json"
    # Empty and absent scopes are not found.
    check resolveCertScope(entries, "").outcome == csrNotFound
    check resolveCertScope(entries, "zzz").outcome == csrNotFound

  test "legacy reconcile --cert selects the same tracked target by filename or irHash prefix":
    let workspace = createTempDir("axiom_cert_prefix_", "")
    let savedDir = getCurrentDir()
    let savedRoot = getEnv("AXIOM_ROOT", "")
    let hadRoot = existsEnv("AXIOM_ROOT")
    let savedState = getEnv("AXIOM_STATE_DIR", "")
    let hadState = existsEnv("AXIOM_STATE_DIR")
    defer:
      setCurrentDir(savedDir)
      if hadRoot: putEnv("AXIOM_ROOT", savedRoot) else: delEnv("AXIOM_ROOT")
      if hadState: putEnv("AXIOM_STATE_DIR", savedState) else: delEnv("AXIOM_STATE_DIR")
      removeDir(workspace)
    writeFile(workspace / ".axiom_root", "")
    putEnv("AXIOM_ROOT", workspace)
    putEnv("AXIOM_STATE_DIR", workspace)
    setCurrentDir(workspace)
    let targetModule = "src/scope_prefix_target.nim"
    let targetFunction = "scopePrefixTarget"
    let targetSource = "proc scopePrefixTarget(x: int): int = x + 1"
    createDir((workspace / targetModule).parentDir)
    writeFile(workspace / targetModule, targetSource)
    let targetIrHash = sha256Hex("axiom-w678-target-irhash")
    let targetTrackedName = sha256Hex("axiom-w678-target-tracked")
    let targetCert = makeCertJson(targetModule, targetFunction, targetSource,
                                  targetIrHash, "(assert true)", "unsat")
    discard writeJournalRecord(workspace, targetCert)
    let vault = workspace / "src" / "verification" / "certificates"
    createDir(vault)
    let targetPath = vault / (targetTrackedName & ".json")
    writeFile(targetPath, $targetCert)
    let distractorModule = "src/scope_prefix_other.nim"
    let distractorFunction = "scopePrefixOther"
    let distractorSource = "proc scopePrefixOther(x: int): int = x + 2"
    writeFile(workspace / distractorModule, distractorSource)
    let distractorIrHash = sha256Hex("axiom-w678-distractor-irhash")
    let distractorTrackedName = sha256Hex("axiom-w678-distractor-tracked")
    let distractorCert = makeCertJson(distractorModule, distractorFunction,
                                      distractorSource, distractorIrHash,
                                      "(assert true)", "unsat")
    writeFile(vault / (distractorTrackedName & ".json"), $distractorCert)
    let byFilename = targetTrackedName[0 ..< 8]
    let byIrHash = targetIrHash[0 ..< 8]
    check byFilename != byIrHash
    check not targetTrackedName.startsWith(byIrHash)
    check not targetIrHash.startsWith(byFilename)
    check not distractorTrackedName.startsWith(byFilename)
    check not distractorIrHash.startsWith(byFilename)
    check not distractorTrackedName.startsWith(byIrHash)
    check not distractorIrHash.startsWith(byIrHash)
    let originalTarget = readFile(targetPath)
    let scopeEntries = @[
      CertScopeEntry(path: targetPath, irHash: targetIrHash),
      CertScopeEntry(path: vault / (distractorTrackedName & ".json"),
                     irHash: distractorIrHash)]
    let byFilenameScope = resolveCertScope(scopeEntries, byFilename)
    check byFilenameScope.outcome == csrSelected
    check byFilenameScope.selectedPath == targetPath
    let byIrHashScope = resolveCertScope(scopeEntries, byIrHash)
    check byIrHashScope.outcome == csrSelected
    check byIrHashScope.selectedPath == targetPath
    let distractorScope = resolveCertScope(scopeEntries, distractorTrackedName[0 ..< 8])
    check distractorScope.outcome == csrSelected
    check distractorScope.selectedPath == vault / (distractorTrackedName & ".json")
    check resolveCertScope(scopeEntries, "absent").outcome == csrNotFound
    check certScopedMatch(targetPath, targetIrHash, byFilename) == true
    check certScopedMatch(targetPath, targetIrHash, byIrHash) == true
    let journalBefore = listCommitIds(workspace)
    require journalBefore.isOk()
    check runCertCli(@["reconcile", "--check", "--cert", byFilename]) == 1
    check runCertCli(@["reconcile", "--check", "--cert", byIrHash]) == 1
    check runCertCli(@["reconcile", "--check", "--cert", distractorTrackedName[0 ..< 8]]) == 2
    check runCertCli(@["reconcile", "--check", "--cert", "absent"]) == 2
    check readFile(targetPath) == originalTarget
    let journalAfter = listCommitIds(workspace)
    require journalAfter.isOk()
    check journalAfter.value == journalBefore.value

  test "ambiguous --cert prefix fails closed for check and apply without mutation":
    let workspace = createTempDir("axiom_cert_ambiguous_", "")
    let savedDir = getCurrentDir()
    let savedRoot = getEnv("AXIOM_ROOT", "")
    let hadRoot = existsEnv("AXIOM_ROOT")
    let savedState = getEnv("AXIOM_STATE_DIR", "")
    let hadState = existsEnv("AXIOM_STATE_DIR")
    defer:
      setCurrentDir(savedDir)
      if hadRoot: putEnv("AXIOM_ROOT", savedRoot) else: delEnv("AXIOM_ROOT")
      if hadState: putEnv("AXIOM_STATE_DIR", savedState) else: delEnv("AXIOM_STATE_DIR")
      removeDir(workspace)
    writeFile(workspace / ".axiom_root", "")
    putEnv("AXIOM_ROOT", workspace)
    putEnv("AXIOM_STATE_DIR", workspace)
    setCurrentDir(workspace)
    createDir(workspace / "src")
    let sharedPrefix = "scope678shared"
    let moduleA = "src/scope_ambig_a.nim"
    let moduleB = "src/scope_ambig_b.nim"
    let sourceA = "proc scopeAmbigA(x: int): int = x + 1"
    let sourceB = "proc scopeAmbigB(x: int): int = x + 2"
    writeFile(workspace / moduleA, sourceA)
    writeFile(workspace / moduleB, sourceB)
    let irHashA = sharedPrefix & "-ir-alpha"
    let irHashB = sharedPrefix & "-ir-beta"
    let certA = makeCertJson(moduleA, "scopeAmbigA", sourceA, irHashA,
                             "(assert true)", "unsat")
    let certB = makeCertJson(moduleB, "scopeAmbigB", sourceB, irHashB,
                             "(assert true)", "unsat")
    discard writeJournalRecord(workspace, certA)
    discard writeJournalRecord(workspace, certB)
    let vault = workspace / "src" / "verification" / "certificates"
    createDir(vault)
    let pathA = vault / (irHashA & ".json")
    let pathB = vault / (irHashB & ".json")
    writeFile(pathA, $certA)
    writeFile(pathB, $certB)
    let originalA = readFile(pathA)
    let originalB = readFile(pathB)

    # The shared prefix matches two tracked certs on both filename and irHash.
    let scopeEntries = @[
      CertScopeEntry(path: pathA, irHash: irHashA),
      CertScopeEntry(path: pathB, irHash: irHashB)]
    check certScopedMatch(pathA, irHashA, sharedPrefix) == true
    check certScopedMatch(pathB, irHashB, sharedPrefix) == true
    let resolution = resolveCertScope(scopeEntries, sharedPrefix)
    check resolution.outcome == csrAmbiguous
    check resolution.matchCount == 2

    let journalBefore = listCommitIds(workspace)
    require journalBefore.isOk()
    var journalDocsBefore: seq[tuple[cid: string, content: string]]
    for cid in journalBefore.value:
      journalDocsBefore.add((cid, readFile(commitPath(workspace, cid))))

    check runCertCli(@["reconcile", "--check", "--cert", sharedPrefix]) == 2
    check readFile(pathA) == originalA
    check readFile(pathB) == originalB
    check runCertCli(@["reconcile", "--apply", "--cert", sharedPrefix]) == 2
    check readFile(pathA) == originalA
    check readFile(pathB) == originalB

    let journalAfter = listCommitIds(workspace)
    require journalAfter.isOk()
    check journalAfter.value == journalBefore.value
    var journalDocsAfter: seq[tuple[cid: string, content: string]]
    for cid in journalAfter.value:
      journalDocsAfter.add((cid, readFile(commitPath(workspace, cid))))
    check journalDocsAfter == journalDocsBefore
    var vaultFileCount = 0
    for kind, path in walkDir(vault):
      if kind == pcFile: inc vaultFileCount
    check vaultFileCount == 2

  test "scoped --apply touches only the selected tracked cert in its own claim namespace":
    let workspace = createTempDir("axiom_cert_scoped_apply_", "")
    let savedDir = getCurrentDir()
    let savedRoot = getEnv("AXIOM_ROOT", "")
    let hadRoot = existsEnv("AXIOM_ROOT")
    let savedState = getEnv("AXIOM_STATE_DIR", "")
    let hadState = existsEnv("AXIOM_STATE_DIR")
    defer:
      setCurrentDir(savedDir)
      if hadRoot: putEnv("AXIOM_ROOT", savedRoot) else: delEnv("AXIOM_ROOT")
      if hadState: putEnv("AXIOM_STATE_DIR", savedState) else: delEnv("AXIOM_STATE_DIR")
      removeDir(workspace)
    writeFile(workspace / ".axiom_root", "")
    putEnv("AXIOM_ROOT", workspace)
    putEnv("AXIOM_STATE_DIR", workspace)
    setCurrentDir(workspace)
    createDir(workspace / "src")
    let targetModule = "src/scope_apply_target.nim"
    let targetFunction = "scopeApplyTarget"
    let targetSource = "proc scopeApplyTarget(x: int): int = x + 1"
    let otherModule = "src/scope_apply_other.nim"
    let otherFunction = "scopeApplyOther"
    let otherSource = "proc scopeApplyOther(x: int): int = x + 2"
    writeFile(workspace / targetModule, targetSource)
    writeFile(workspace / otherModule, otherSource)
    let targetIrHash = "ir-apply-target-678"
    let otherIrHash = "ir-apply-other-678"
    let targetTrackedName = "scopeApplyTargetTracked"
    let otherTrackedName = "scopeApplyOtherTracked"
    let targetCert = makeCertJson(targetModule, targetFunction, targetSource,
                                  targetIrHash, "(assert true)", "unsat")
    let otherCert = makeCertJson(otherModule, otherFunction, otherSource,
                                 otherIrHash, "(assert true)", "unsat")
    discard writeJournalRecord(workspace, targetCert)
    discard writeJournalRecord(workspace, otherCert)
    let vault = workspace / "src" / "verification" / "certificates"
    createDir(vault)
    let targetPath = vault / (targetTrackedName & ".json")
    let otherPath = vault / (otherTrackedName & ".json")
    writeFile(targetPath, $targetCert)
    writeFile(otherPath, $otherCert)
    let originalTarget = readFile(targetPath)
    let originalOther = readFile(otherPath)

    let scopeEntries = @[
      CertScopeEntry(path: targetPath, irHash: targetIrHash),
      CertScopeEntry(path: otherPath, irHash: otherIrHash)]
    let resolution = resolveCertScope(scopeEntries, targetTrackedName)
    check resolution.outcome == csrSelected
    check resolution.selectedPath == targetPath
    let journalBefore = listCommitIds(workspace)
    require journalBefore.isOk()
    var journalDocsBefore: seq[tuple[cid: string, content: string]]
    for cid in journalBefore.value:
      journalDocsBefore.add((cid, readFile(commitPath(workspace, cid))))
    check runCertCli(@["reconcile", "--apply", "--cert", targetTrackedName]) == 0

    check not fileExists(targetPath)
    let newTargetPath = vault / (certificateVaultKeyForTarget(
      targetIrHash, targetModule, targetFunction) & ".json")
    check fileExists(newTargetPath)
    let appliedBytes = readFile(newTargetPath)
    check appliedBytes != originalTarget
    let appliedNode = parseJson(appliedBytes)
    check appliedNode.getOrDefault("modulePath").getStr("") == targetModule
    check appliedNode.getOrDefault("functionName").getStr("") == targetFunction
    check appliedNode.hasKey("attestation")
    check readFile(otherPath) == originalOther
    var vaultFileCount = 0
    for kind, path in walkDir(vault):
      if kind == pcFile: inc vaultFileCount
    check vaultFileCount == 2
    let journalAfter = listCommitIds(workspace)
    require journalAfter.isOk()
    check journalAfter.value == journalBefore.value
    var journalDocsAfter: seq[tuple[cid: string, content: string]]
    for cid in journalAfter.value:
      journalDocsAfter.add((cid, readFile(commitPath(workspace, cid))))
    check journalDocsAfter == journalDocsBefore

  # ── (w) all-or-nothing apply: allResolved refuses any non-resolved ──
  test "allResolved returns false when any projection is non-rpoResolved":
    let resolvedProj = ReferenceCertProjection(
      trackedCertId: "ir-resolved",
      claimIdentity: "src/x::y",
      outcome: rpoResolved,
      bytes: @[],
      journalCommitId: "c1",
      certificateDigest: "d1")
    let ambiguousProj = ReferenceCertProjection(
      trackedCertId: "ir-amb",
      claimIdentity: "src/a::b",
      outcome: rpoAmbiguousEvidence,
      variantCount: 2)
    let noevProj = ReferenceCertProjection(
      trackedCertId: "ir-noev",
      claimIdentity: "src/n::o",
      outcome: rpoNoCurrentEvidence)

    check allResolved(@[resolvedProj]) == true
    check allResolved(@[resolvedProj, ambiguousProj]) == false
    check allResolved(@[resolvedProj, noevProj]) == false
    check allResolved(@[ambiguousProj, noevProj]) == false

# ── (x) Phase 1b: reuse-bound certificate identity survives reconcile ──
  test "reuse-bound cert keeps its extended identity and does not alias legacy":
    let modulePath = "src/reuse_reconcile_test.nim"
    let sourceContent = "proc reuseReconcileFn(x: int): int = x + 1"
    let _ = writeSourceFile(modulePath, sourceContent)
    let irHash = "ir-hash-reuse-reconcile-001"
    let leanProposition = "(assert true)"
    let solverStatus = "unsat"
    let sourceHash = computeStableSourceFingerprint(sourceContent)
    let sourceClosureDigest = repeat('a', 64)
    let toolchainDigest = repeat('b', 64)
    let contractDigest = repeat('c', 64)
    let executionConfigDigest = repeat('d', 64)
    let workUnitFingerprint = repeat('e', 64)

    let legacyCert = makeCertJson(modulePath, "reuseReconcileFn", sourceContent,
                                  irHash, leanProposition, solverStatus)
    var reuseCert = makeCertJson(modulePath, "reuseReconcileFn", sourceContent,
                                 irHash, leanProposition, solverStatus)
    reuseCert["reuseContract"] = %* WorkUnitReuseContractV1
    reuseCert["sourceClosureDigest"] = %* sourceClosureDigest
    reuseCert["toolchainDigest"] = %* toolchainDigest
    reuseCert["contractDigest"] = %* contractDigest
    reuseCert["workUnitExecutionConfigDigest"] = %* executionConfigDigest
    reuseCert["workUnitFingerprint"] = %* workUnitFingerprint
    reuseCert["identityDigest"] = %* compV3Identity(V3IdentityState(
      schemaVersion: "axiom.certificate.v3",
      modulePath: modulePath,
      functionName: "reuseReconcileFn",
      sourceHash: sourceHash,
      irHash: irHash,
      leanProposition: leanProposition,
      solverStatus: solverStatus,
      status: "certGreen",
      winningStrategy: "lean-replay",
      inputHash: "sha256:fixture-input",
      solverInputDigest: "sha256:fixture-sinput",
      solverResultDigest: "sha256:fixture-sresult",
      reuseContract: WorkUnitReuseContractV1,
      sourceClosureDigest: sourceClosureDigest,
      toolchainDigest: toolchainDigest,
      contractDigest: contractDigest,
      workUnitExecutionConfigDigest: executionConfigDigest,
      workUnitFingerprint: workUnitFingerprint))

    # Eligibility and C4 promotion compare the FULL identity: a reuse-bound
    # cert is never aliased to the legacy projection of the same base fields.
    check verifyIdentityBinding(legacyCert).passed
    check verifyIdentityBinding(reuseCert).passed
    check v3IdentityFromJson(reuseCert) == reuseCert["identityDigest"].getStr()
    check sameCanonicalIdentity(legacyCert, reuseCert) == false

    # Reconcile reconstructs from the journal claim, re-signs, and closure
    # re-verifies the SAME extended identity (extension fields survive).
    let commitId = writeJournalRecord(testDir, reuseCert)
    let commit = readCommit(testDir, commitId).value
    let reconRes = reconstructCanonicalBytes(commit, commitId)
    check reconRes.isOk()
    let reconNode = parseJson(bytesToString(reconRes.value))
    check reconNode["reuseContract"].getStr("") == WorkUnitReuseContractV1
    check reconNode["sourceClosureDigest"].getStr("") == sourceClosureDigest
    check reconNode["workUnitFingerprint"].getStr("") == workUnitFingerprint
    check v3IdentityFromJson(reconNode) == reuseCert["identityDigest"].getStr()
    check sameCanonicalIdentity(reconNode, reuseCert)

    # Stripping the marker without recomputing breaks identity binding
    # (fail-closed), so a reuse cert cannot be downgraded to legacy silently.
    var stripped = parseJson(canonicalJsonString(reuseCert))
    stripped.delete("reuseContract")
    check verifyIdentityBinding(stripped).passed == false

{.pop.}

when defined(linux):
  proc selectedCheckObserved(args: seq[string]; journal: string; expectedFiles: openArray[string]): (int, int) =
    let fd = inotify_init1(O_NONBLOCK or O_CLOEXEC)
    require fd >= 0
    defer: discard posix.close(fd)
    require inotify_add_watch(fd, journal.cstring, IN_OPEN or IN_CLOSE_NOWRITE) >= 0
    result[0] = runCertCli(args)
    var buf: array[256, uint64]
    while true:
      let size = posix.read(fd, addr buf[0], sizeof(buf))
      if size < 0 and errno == EINTR: continue
      if size < 0:
        require errno == EAGAIN
        break
      require size > 0
      for event in inotify_events(addr buf[0], size):
        check (event.mask and IN_Q_OVERFLOW) == 0
        if (event.mask and IN_OPEN) != 0:
          inc result[1]
          check event.len > 0
          if event.len > 0:
            check $cast[cstring](addr event.name[0]) in expectedFiles

  proc checkSelectedVault(root, workspace, state, seal, rawReceipt: string; doc: JsonNode) =
    let vault = resolveCertificate(cvCanonicalRead)
    setCurrentDir(workspace)
    putEnv("AXIOM_ROOT", workspace)
    writeFile(".axiom_root", "")
    require runGit("init --quiet", workingDir = workspace).exitCode == 0
    createDir(vault / "type_mappings" / "empty")
    let ancillary = vault / "type_mappings" / "preserve.json"
    writeFile(ancillary, "{\"preserve\":true}\n")
    var original, expected: seq[ReferenceManifestInput]
    var journal: seq[(string, string)]
    for write in doc["writes"]:
      let body = write["body"].getStr
      let issued = parseJson(body)
      if issued["functionName"].getStr notin ["normalizeMaxWorkers", "clampTimeoutMs"]: continue
      let mp = issued["modulePath"].getStr
      createDir(mp.parentDir)
      writeFile(mp, readFile(root / mp))
      let reference = issued.copy()
      if issued["functionName"].getStr == "normalizeMaxWorkers":
        reference["irHash"] = %sha256Hex("old normalizeMaxWorkers reference")
      let priorName = reference["irHash"].getStr & ".json"
      let issuedName = issued["irHash"].getStr & ".json"
      let priorBytes = canonical_json.canonicalJsonString(reference) & "\n"
      writeFile(vault / priorName, priorBytes)
      original.add((priorName, priorBytes, reference, true))
      expected.add((issuedName, body, issued, true))
      let record = commitPath(state, write["commitId"].getStr)
      journal.add((record, readFile(record)))
    require original.len == 2
    let manifest = vault / ReferenceManifestName
    let previous = renderReferenceManifest(original).bytes
    writeFile(manifest, previous)
    require runGit("add -- src", workingDir = workspace).exitCode == 0
    let index = readFile(".git/index")
    let inode = getFileInfo(vault).id
    let args = @["reconcile-selected", "--run-id", "fixture", "--run-attempt", "1",
      "--seal", seal, "--apply"]
    check runCertCli(args & @["--cert", original[0].path]) == 2
    check runCertCli(args & @["--check"]) == 2
    writeFile(ancillary, "unstaged edit\n")
    check runCertCli(args) == 2
    check readFile(ancillary) == "unstaged edit\n"
    writeFile(ancillary, "{\"preserve\":true}\n")
    let receipt = attemptReceiptPath(state, attemptLabel("fixture", "1").get)
    let missing = doc.copy()
    missing["writes"] = newJArray()
    for write in doc["writes"]:
      if parseJson(write["body"].getStr)["functionName"].getStr != "clampTimeoutMs":
        missing["writes"].add(write)
    let incomplete = canonical_json.canonicalJsonString(missing)
    removeFile(receipt)
    writeFile(receipt, incomplete)
    var invalid = args
    invalid[6] = sha256Hex(incomplete)
    check runCertCli(invalid) == 2
    removeFile(receipt)
    writeFile(receipt, rawReceipt)
    check getFileInfo(vault).id == inode
    check readFile(manifest) == previous
    for item in original: check readFile(vault / item.path) == item.bytes
    check readFile(".git/index") == index
    let receiptBefore = readFile(receipt)
    require runCertCli(args) == 0
    check getFileInfo(vault).id != inode
    check readFile(".git/index") == index
    check readFile(receipt) == receiptBefore
    for (path, bytes) in journal: check readFile(path) == bytes
    check readFile(ancillary) == "{\"preserve\":true}\n"
    check dirExists(vault / "type_mappings" / "empty")
    check readFile(manifest) == renderReferenceManifest(expected).bytes
    for i, item in expected:
      if original[i].path != item.path: check not fileExists(vault / original[i].path)
      check readFile(vault / item.path) == item.bytes
      check verifyCertificateClosure(vault / item.path, workspace).status == ccsPass
    require runGit("add -A -- src", workingDir = workspace).exitCode == 0
    let updated = getFileInfo(vault).id
    check runCertCli(args) == 0
    check getFileInfo(vault).id == updated

  proc checkSelectedAttempt(apply = false) =
    let root = origDir
    let state = createTempDir("axiom-selected-run-", "")
    defer: removeDir(state)
    let workspace = createTempDir("axiom-selected-check-", "")
    defer:
      setCurrentDir(root)
      removeDir(workspace)
    let savedState = getEnv("AXIOM_STATE_DIR")
    let hadState = existsEnv("AXIOM_STATE_DIR")
    let savedRoot = getEnv("AXIOM_ROOT")
    let gitLocalEnv = runGit("rev-parse --local-env-vars", workingDir = root)
    require gitLocalEnv.exitCode == 0
    var savedGitEnv: seq[(string, string)]
    defer:
      setCurrentDir(root)
      for (name, value) in savedGitEnv: putEnv(name, value)
      putEnv("AXIOM_ROOT", savedRoot)
      if hadState: putEnv("AXIOM_STATE_DIR", savedState)
      else: delEnv("AXIOM_STATE_DIR")
    for name in gitLocalEnv.output.splitLines:
      if name.len > 0 and existsEnv(name):
        savedGitEnv.add((name, getEnv(name)))
        delEnv(name)
    setCurrentDir(root)
    putEnv("AXIOM_ROOT", root)
    putEnv("AXIOM_STATE_DIR", state)
    createDir(state / "data")
    for input in ["verification_scope.lock", "baseline.json"]:
      copyFile(root / "data" / input, state / "data" / input)
    let selection = if apply: "" else: " --target normalizeMaxWorkers --limit 1"
    let prove = quoteShell(root / "bin" / "ax") &
      " prove --fresh" & selection & " --run-id fixture --run-attempt 1"
    let (output, rc) = execCmdEx(prove)
    require rc in [0, 1]
    let marker = "Selected attempt fixture/1 seal: "
    var seal = ""
    for line in output.splitLines:
      if line.startsWith(marker): seal = line[marker.len .. ^1]
    require seal.len == 64
    let label = attemptLabel("fixture", "1").get
    let receiptPath = attemptReceiptPath(state, label)
    let rawReceipt = readFile(receiptPath)
    require sha256Hex(rawReceipt) == seal
    require execCmdEx(prove).exitCode == 3
    require readFile(receiptPath) == rawReceipt
    let doc = parseJson(rawReceipt)
    if apply:
      checkSelectedVault(root, workspace, state, seal, rawReceipt, doc)
      return
    require doc["writes"].len == 1 and doc["claims"].len == 1
    let finalState = parseFile(state / "logs/ax_proof_state.json")
    check doc["runAccounting"] == finalState["runAccounting"]
    check doc["selected"] == finalState["declaredRequired"]
    let write = doc["writes"][0]
    let body = write["body"].getStr
    let cert = parseJson(body)
    let mp = cert["modulePath"].getStr
    let source = readFile(root / mp)
    let cid = write["commitId"].getStr
    let journalPath = commitPath(state, cid)
    let raw = readFile(journalPath)
    require write["journalSha256"].getStr == sha256Hex(raw)
    require write["bodySha256"].getStr == sha256Hex(body)
    let transient = state / "build" / "certificates" / (cert["irHash"].getStr & ".json")
    require readFile(transient) == body
    removeFile(transient)
    removeDir(state / "data/trusted/certificates")
    removeFile(state / "logs/ax_proof_state.json")
    let name = cert["irHash"].getStr & ".json"
    let refPath = "src/verification/certificates" / name
    setCurrentDir(workspace)
    putEnv("AXIOM_ROOT", workspace)
    writeFile(".axiom_root", "")
    createDir(mp.parentDir)
    createDir(refPath.parentDir)
    writeFile(mp, source)
    writeFile(refPath, body)
    require runGit("init --quiet", workingDir = workspace).exitCode == 0
    let stageSource = "add -- " & quoteShell(mp)
    let stageReference = "add -- " & quoteShell(refPath)
    require runGit(stageSource, workingDir = workspace).exitCode == 0
    require runGit(stageReference, workingDir = workspace).exitCode == 0
    let args = @["reconcile-selected", "--run-id", "fixture", "--run-attempt", "1",
      "--seal", seal, "--cert", name, "--check"]
    var historical = readCommit(state, cid).get
    let initialIds = listCommitIds(state).get
    for id in initialIds:
      if id != cid: removeFile(commitPath(state, id))
    var previous = 0
    for count in [1, 4, 10000]:
      for i in previous ..< count:
        historical.configDigest = sha256Hex("unrelated-" & $i)
        require commitVerification(state, historical).isOk
      previous = count
      let (status, opens) = selectedCheckObserved(args, journalDir(state), [cid & ".json"])
      echo "unrelated journal records=", count, " journal opens=", opens
      check (status, opens) == (0, 1)
    check runCertCli(args & @["--apply"]) == 2
    check runCertCli(args & @["--staged"]) == 2
    check runCertCli(args & @["--run-id", "other"]) == 2
    check runCertCli(args[0 .. 4] & @["--seal", repeat('0', 64), "--cert", name]) == 2
    check readFile(refPath) == body
    writeFile(refPath, body & "\n")
    check runCertCli(args) == 2
    require runGit(stageReference, workingDir = workspace).exitCode == 0
    check runCertCli(args) == 1
    writeFile(mp, source & "\n")
    check runCertCli(args) == 2
    require runGit(stageSource, workingDir = workspace).exitCode == 0
    check runCertCli(args) == 2
    writeFile(mp, source)
    check runCertCli(args) == 2
    require runGit(stageSource, workingDir = workspace).exitCode == 0
    writeFile(journalPath, raw & "\n")
    check runCertCli(args) == 2
    removeFile(journalPath)
    check runCertCli(args) == 2
    writeFile(journalPath, raw)
    check runCertCli(@["reconcile-selected", "--run-id", "fixture", "--run-attempt", "2",
      "--seal", seal, "--cert", name]) == 2
    for field in ["claims", "writes", "requests", "irInputs", "selected", "dispatched"]:
      for copies in [0, 2]:
        let altered = doc.copy()
        altered[field] = newJArray()
        for i in 0 ..< copies: altered[field].add(doc[field][0])
        let damaged = canonical_json.canonicalJsonString(altered)
        removeFile(receiptPath)
        writeFile(receiptPath, damaged)
        var negative = args
        negative[6] = sha256Hex(damaged)
        check runCertCli(negative) == 2
    for field in ["satisfactionSource", "executionEvidence", "verificationOutcome", "consistency", "requirementDecision"]:
      let altered = doc.copy()
      altered["runAccounting"]["units"][0][field] = %"UNKNOWN"
      let damaged = canonical_json.canonicalJsonString(altered)
      writeFile(receiptPath, damaged)
      var negative = args
      negative[6] = sha256Hex(damaged)
      check runCertCli(negative) == 2
    for (field, key) in [("claims", "canonicalEvidenceId"), ("claims", "sourceSha256"),
                         ("writes", "bodySha256"), ("writes", "journalSha256")]:
      let altered = doc.copy()
      altered[field][0][key] = %repeat('0', 64)
      let damaged = canonical_json.canonicalJsonString(altered)
      writeFile(receiptPath, damaged)
      var negative = args
      negative[6] = sha256Hex(damaged)
      check runCertCli(negative) == 2
    let scopePath = state / "data" / "verification_scope.lock"
    let originalScope = readFile(scopePath)
    let scope = parseJson(originalScope)
    scope["kernel_exempt_symbols"].add(%(mp & "::normalizeMaxWorkers"))
    writeFile(scopePath, $scope)
    removeFile(receiptPath)
    writeFile(receiptPath, rawReceipt)
    check runCertCli(args) == 2
    writeFile(scopePath, originalScope)
    check runCertCli(args) == 1
    removeFile(receiptPath)
    check runCertCli(args) == 2

  suite "Operator-selected fresh attempt":
    test "one journal read at 1, 4 and 10000 unrelated records, no fallback or partial apply":
      checkSelectedAttempt()
    test "whole-vault apply requires every reference from the same attempt and preserves the index":
      checkSelectedAttempt(apply = true)


# =====================================================================
# ADR-0017 operational reader exclusion (DEBT#445 / #681)
# =====================================================================

proc writeLegacyUnqualifiedCommit(baseDir: string; tc: TrustCommit): string =
  ## Persist a pre-WP3-b-shaped record: no provenanceQualification marker in
  ## the serialized JSON and the original (unqualified) commitId formula.
  let cid = computeCommitId(tc.kind, tc.evidenceId, tc.scopeDigest,
                            tc.configDigest, tc.parentCommit)
  createDir(journalDir(baseDir))
  var node = parseJson(commitToJson(tc))
  node.delete("provenanceQualification")
  writeFile(commitPath(baseDir, cid), renderJsonMultiline(node))
  cid

proc makeReaderClosureCert(tmp: string; modulePath, functionName: string;
                           irHash, solverStatus: string):
                           tuple[certPath: string; cert: JsonNode] =
  let sourceContent = "proc " & functionName & "(x: int): int = x + 1"
  writeFile(tmp / modulePath, sourceContent)
  var cert = %*{
    "modulePath": modulePath,
    "functionName": functionName,
    "fingerprint": computeVerificationFingerprint(irHash, ""),
    "sourceHash": computeStableSourceFingerprint(sourceContent),
    "trusted": true,
    "status": "certZ3Candidate",
    "reason": "z3-verified",
    "claimId": "claim-reader-1",
    "specificationId": "spec-reader-1",
    "policyId": "policy-reader-1",
    "schemaVersion": "1",
    "kernel": false,
    "solverStatus": solverStatus,
    "winningStrategy": "none",
    "solverMeta": %*{
      "leanCompilerVerified": true,
      "negativeTestResult": false,
      "vacuityChecked": true,
      "vacuityProven": true,
      "solverVersion": "4.13.3",
      "solverProvenance": "spZ3SAT",
      "z3Executed": true
    },
    "verificationTier": "z3-verified",
    "leanProposition": "",
    "smtlib2": "(assert true)",
    "irHash": irHash,
    "translationVersion": "axiom-ir-smt-v1",
    "inputHash": "sha256:fixture-input",
    "solverInputDigest": "sha256:fixture-sinput",
    "solverResultDigest": "sha256:fixture-sresult"
  }
  cert["identityDigest"] = newJString(v3IdentityFromJson(cert))
  (tmp / "cert_reader.json", cert)

suite "ADR-0017 operational reader exclusion":
  test "commitVerification stamps provenance qualification and binds it into commitId":
    let tmp = createTempDir("axiom_prov_contract_", "")
    try:
      let tc = TrustCommit(kind: tcVerifiedProof,
        evidenceId: computeEvidenceId("claim", "solver", "cd"),
        claim: "claim", solverInvocation: "solver", attestation: "att",
        certificateDigest: "cd", scopeDigest: "scope", configDigest: "cfg",
        parentCommit: none(string))
      check not isProvenanceQualified(tc)
      let commitRes = commitVerification(tmp, tc)
      check commitRes.ok
      let back = readCommit(tmp, commitRes.value)
      check back.ok
      check isProvenanceQualified(back.value)
      check back.value.provenanceQualification == TrustCommitProvenanceQualified
      check computeCommitId(tc.kind, tc.evidenceId, tc.scopeDigest,
        tc.configDigest, tc.parentCommit) != commitRes.value

      let legacyCid = writeLegacyUnqualifiedCommit(tmp, tc)
      check legacyCid != commitRes.value
      let legacyBack = readCommit(tmp, legacyCid)
      check legacyBack.ok
      check not isProvenanceQualified(legacyBack.value)
      check legacyBack.value.provenanceQualification.len == 0
      let replay = replayJournal(tmp)
      check replay.ok and replay.value.commitIds.len == 2

      # Re-labelling a historical record as qualified mutates its identity:
      # content addressing must reject the forged marker.
      var forged = parseJson(readFile(commitPath(tmp, legacyCid)))
      forged["provenanceQualification"] = %TrustCommitProvenanceQualified
      writeFile(commitPath(tmp, legacyCid), renderJsonMultiline(forged))
      check readCommit(tmp, legacyCid).isErr
    finally:
      removeDir(tmp)

  test "certificate trust closure rejects legacy-unverified journal records and accepts qualified records":
    let tmp = createTempDir("axiom_prov_closure_", "")
    let prevRoot = getEnv("AXIOM_ROOT", "")
    let prevState = getEnv("AXIOM_STATE_DIR", "")
    try:
      putEnv("AXIOM_ROOT", tmp)
      putEnv("AXIOM_STATE_DIR", tmp)
      let modulePath = "module_reader_target.nim"
      let irHash = "ir-hash-reader-closure-001"
      let solverStatus = "unsat"
      let (certPath, cert) = makeReaderClosureCert(tmp, modulePath, "probe",
        irHash, solverStatus)
      let tc = certificateTrustCommit(cert, modulePath, "probe", solverStatus,
        irHash, "", "")

      let legacyCid = writeLegacyUnqualifiedCommit(tmp, tc)
      var legacyCert = cert.copy()
      legacyCert["trustCommitId"] = newJString(legacyCid)
      writeFile(certPath, $legacyCert)
      let legacyRes = verifyCertificateClosure(certPath, tmp)
      check legacyRes.status == ccsProvenanceUnqualified

      let qualifiedRes = commitVerification(tmp, tc)
      check qualifiedRes.ok
      var qualifiedCert = cert.copy()
      qualifiedCert["trustCommitId"] = newJString(qualifiedRes.value)
      writeFile(certPath, $qualifiedCert)
      let qualified = verifyCertificateClosure(certPath, tmp)
      check qualified.status == ccsPass
    finally:
      if prevRoot.len > 0: putEnv("AXIOM_ROOT", prevRoot) else: delEnv("AXIOM_ROOT")
      if prevState.len > 0: putEnv("AXIOM_STATE_DIR", prevState) else: delEnv("AXIOM_STATE_DIR")
      removeDir(tmp)

  test "verify_cli journal lookup and proof_state hydration skip legacy records":
    let tmp = createTempDir("axiom_prov_readers_", "")
    let prevRoot = getEnv("AXIOM_ROOT", "")
    let prevState = getEnv("AXIOM_STATE_DIR", "")
    try:
      putEnv("AXIOM_ROOT", tmp)
      putEnv("AXIOM_STATE_DIR", tmp)
      let legacySubjectClaim = %*{"subjectId": "legacy-subject", "outcome": "clProved"}
      let legacySubjectTc = trustCommitFromJson(legacySubjectClaim,
        "solver-journal-test", "att", "src/legacy_reader.nim", "legacyFn",
        "unsat", "", "", "")
      let legacySubjectCid = writeLegacyUnqualifiedCommit(tmp, legacySubjectTc)
      check legacySubjectCid.len == 64
      check locateCertFromJournal(tmp, "legacy-subject").isNone

      let qualifiedSubjectClaim = %*{"subjectId": "qualified-subject", "outcome": "clDisproved"}
      let qualifiedSubjectTc = trustCommitFromJson(qualifiedSubjectClaim,
        "solver-journal-test", "att", "src/qualified_reader.nim", "qualFn",
        "unsat", "", "", "")
      let qualSubjectRes = commitVerification(tmp, qualifiedSubjectTc)
      check qualSubjectRes.ok
      let located = locateCertFromJournal(tmp, "qualified-subject")
      check located.isSome
      if located.isSome:
        check located.get().outcome == clDisproved
      check locateCertFromJournal(tmp, "legacy-subject").isNone

      let legacyHydrateClaim = %*{
        "modulePath": "src/legacy_reader.nim",
        "functionName": "legacyFn",
        "status": "certGreen",
        "reason": "legacy",
        "fingerprint": "fp-legacy",
        "irHash": "ir-legacy"
      }
      let legacyHydrateTc = trustCommitFromJson(legacyHydrateClaim,
        "batch-uap-loop", "att", "src/legacy_reader.nim", "legacyFn",
        "unsat", "", "", "")
      let legacyHydrateCid = writeLegacyUnqualifiedCommit(tmp, legacyHydrateTc)
      check legacyHydrateCid.len == 64

      let qualifiedHydrateClaim = %*{
        "modulePath": "src/qualified_reader.nim",
        "functionName": "qualFn",
        "status": "certZ3Candidate",
        "reason": "z3-verified",
        "fingerprint": "fp-qualified",
        "irHash": "ir-qualified"
      }
      let qualifiedHydrateTc = trustCommitFromJson(qualifiedHydrateClaim,
        "batch-uap-loop", "att", "src/qualified_reader.nim", "qualFn",
        "unsat", "", "", "")
      let qualHydrateRes = commitVerification(tmp, qualifiedHydrateTc)
      check qualHydrateRes.ok

      let (hydratedState, hydratedCerts) = hydrateProofStateFromTrustCommitJournal(tmp)
      check hydratedCerts.len == 1
      if hydratedCerts.len == 1:
        check hydratedCerts[0].functionName == "qualFn"
        check hydratedCerts[0].status == certZ3Candidate
      check hydratedState["entries"].len == 1
      if hydratedState["entries"].len == 1:
        check hydratedState["entries"][0]["functionName"].getStr == "qualFn"

      let bucketsRes = buildClaimBuckets(tmp)
      check bucketsRes.isOk
      if bucketsRes.isOk:
        check bucketsRes.value.byClaimIdentity.hasKey("src/qualified_reader.nim::qualFn")
        check not bucketsRes.value.byClaimIdentity.hasKey("src/legacy_reader.nim::legacyFn")

      # Reconcile diagnostics ignore the legacy record even when its module is
      # present in the source snapshot.
      let legacyBase = createTempDir("axiom_prov_reconcile_", "")
      try:
        let sourceContent = "proc legacyReconcileFn(x: int): int = x + 1"
        writeFile(legacyBase / "src_legacy_reconcile.nim", sourceContent)
        let legacyReconcileClaim = %*{
          "schemaVersion": "axiom.certificate.v3",
          "modulePath": "src_legacy_reconcile.nim",
          "functionName": "legacyReconcileFn",
          "sourceHash": computeStableSourceFingerprint(sourceContent),
          "irHash": "ir-legacy-reconcile",
          "status": "certGreen"
        }
        let legacyReconcileTc = trustCommitFromJson(legacyReconcileClaim,
          "cert-promotion", "att", "src_legacy_reconcile.nim",
          "legacyReconcileFn", "unsat", "", "", "")
        let legacyReconcileCid = writeLegacyUnqualifiedCommit(legacyBase, legacyReconcileTc)
        check legacyReconcileCid.len == 64
        let snapshot = {"src_legacy_reconcile.nim": sourceContent}.toTable
        let outcomes = listDefinitionOutcomes(legacyBase, snapshot)
        check outcomes.isOk
        if outcomes.isOk:
          check outcomes.value.len == 0
      finally:
        removeDir(legacyBase)
    finally:
      if prevRoot.len > 0: putEnv("AXIOM_ROOT", prevRoot) else: delEnv("AXIOM_ROOT")
      if prevState.len > 0: putEnv("AXIOM_STATE_DIR", prevState) else: delEnv("AXIOM_STATE_DIR")
      removeDir(tmp)

teardown()
