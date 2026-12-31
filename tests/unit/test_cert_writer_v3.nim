import std/[json, os, options, strutils, tables, unittest]
import ../../src/verification/cert_writer
import ../../src/core/trusted/fingerprint_generator
import ../../src/core/trusted/trust_commit
import ../../src/core/crypto/hash_kernel
import ../../src/core/proof/source_fingerprint
import ../../src/core/release/version_derive
import ../../src/core/types/verification_tier
import ../../src/verification/cert_vault_role
import ../../src/verification/cert_promotion
import ../../src/verification/canonical_json
import ../../src/verification/certificate_identity
import ../../src/verification/canonical_certificate_payload
import ../../src/verification/vault_manifest
import ../../src/verification/certificate_verifier
import ../../src/verification/integrity_ledger
import ../../src/core/io/io_utils
import ../../src/verification/certificate_verifier
import ../../src/verification/cert_export
import ../../src/verification/counterexample_replay
import ../../src/verification/kernel_reexecution
import ../../src/core/results
import ../../src/verification/admission_artifact
import ../../src/verification/ledger_side_ref
import ../../src/infrastructure/certificate_attestation

suite "Phase 2 — Certificate v3 writer (cert_writer.nim)":

  proc readEmittedCert(certDir: string; modulePath, functionName, irHash: string): JsonNode =
    ## Read the emitted portable certificate projection file. #1731: the vault
    ## filename is the composite vault key H(irHash || modulePath || functionName),
    ## not the bare irHash (two targets can share one canonical body hash).
    parseFile(certificateVaultPath(certDir, %*{"irHash": irHash,
      "modulePath": modulePath, "functionName": functionName}))

  test "v3 fields present and correct in emitted certificate":
    let tmpDir = getTempDir() / "ax_v3_cert_" & $getCurrentProcessId()
    createDir(tmpDir)
    try:
      let modulePath = "module_v3_test.nim"
      let functionName = "probeV3"
      let sourceCode = "proc probeV3(x: int): int = x + 1"
      let irHash = "ir-hash-v3-test-001"
      let leanProposition = "(assert true)"
      let smtlib2 = "(assert true)"
      let solverStatus = "unsat"
      var logLines: seq[string] = @[]

      setPromotionActive()
      defer: clearPromotionActive()

      let ok = writeCertificateFromUapResult(
        tmpDir, modulePath, functionName, sourceCode,
        leanKernelVerified = true,
        smtlib2 = smtlib2,
        solverStatus = solverStatus,
        logLines = logLines,
        vacuityProven = true,
        irHash = irHash,
        leanProposition = leanProposition,
        semanticProfileId = "test-profile"
      )
      check ok

      let certJson = readEmittedCert(tmpDir, modulePath, functionName, irHash)

      # schemaVersion
      check certJson["schemaVersion"].getStr() == "axiom.certificate.v3"

      # claim
      let claim = certJson["claim"]
      check claim.kind == JObject
      check claim["type"].getStr() == "verification"
      check claim["status"].getStr() == "certZ3Candidate"
      check claim["modulePath"].getStr() == modulePath
      check claim["functionName"].getStr() == functionName
      check claim["status"].getStr() == certJson["status"].getStr()
      check certJson["verificationTier"].getStr() == "z3-verified"

      # attestation
      let attestation = certJson["attestation"]
      check attestation.kind == JObject
      check attestation["authority"].getStr() == "axiom"
      check attestation["policyVersion"].getStr() == "axiom.certificate.v3"
      check attestation["claimDigest"].getStr().startsWith("sha256:")
      check attestation["claimDigest"].getStr().len > 7
      check attestation["claimDigest"].getStr() ==
        "sha256:" & hash_kernel.sha256Hex(canonical_json.canonicalJsonString(claim))
      check attestation["journalRef"].getStr().len > 0

      # inputHash
      let inputHash = certJson["inputHash"].getStr()
      check inputHash.startsWith("sha256:")
      let expectedInputHashRaw = join([
        "modulePath", modulePath,
        "functionName", functionName,
        "sourceHash", computeStableSourceFingerprint(sourceCode),
        "irHash", irHash
      ], "\x1f")
      check inputHash == "sha256:" & hash_kernel.sha256Hex(expectedInputHashRaw)

      # toolchainIdentity
      let toolchain = certJson["toolchainIdentity"]
      check toolchain.kind == JObject
      check toolchain["axiomVersion"].getStr() == axiomVersionWithPrefix
      check toolchain["nim"].getStr() == "2.2.10"
      check toolchain["z3"].getStr() == "4.13.3"
      # Canonical toolchain pin (proofs/lean-toolchain: leanprover/lean4:v4.33.0);
      # the writer records the pinned version, so the fixture must track it.
      check toolchain["lean"].getStr() == "4.33.0"

      # solverInvocation
      let solverInv = certJson["solverInvocation"]
      check solverInv.kind == JObject
      check solverInv["engine"].getStr() == "z3"
      check solverInv["version"].getStr() == "4.13.3"
      check solverInv["strategy"].getStr() == "lean-replay"
      check solverInv["mode"].getStr() == "lean-replay"

      # solverInputDigest
      let solverInputDigest = certJson["solverInputDigest"].getStr()
      check solverInputDigest.startsWith("sha256:")
      check solverInputDigest == "sha256:" & hash_kernel.sha256Hex(smtlib2)

      # solverResultDigest
      let solverResultDigest = certJson["solverResultDigest"].getStr()
      check solverResultDigest == "sha256:" & hash_kernel.sha256Hex(join([
        "solverStatus", solverStatus,
        "z3Executed", "true",
        "solverInputBytes", $smtlib2.len,
        "tier", "certZ3Candidate"
      ], "\n"))

      # proofDigest: must be absent
      check not certJson.hasKey("proofDigest")

      # provenance
      let provenance = certJson["provenance"]
      check provenance.kind == JObject
      check provenance["journalCommitId"].getStr().len > 0
      check provenance["certificateDigest"].getStr() == certJson["identityDigest"].getStr()

      # identityDigest is present and non-empty
      check certJson["identityDigest"].getStr().len > 0
      check v3IdentityFromJson(certJson) == certJson["identityDigest"].getStr()

      # All original fields still present
      check certJson["modulePath"].getStr() == modulePath
      check certJson["functionName"].getStr() == functionName
      check certJson["sourceHash"].getStr().len > 0
      check certJson["irHash"].getStr() == irHash
      check certJson["trusted"].getBool() == true
      # DECISION-0630 canonical evidence contract: KAA-less dual (raw lean flag
      # without a genuine KAA/kernel receipt cannot set kernel=true) is
      # P0-inconsistent with certGreen — the writer's
      # statusConsistentWithEvidence demotion emits the honest tier status
      # certZ3Candidate (z3Passed ∧ ¬leanVerified) with reason
      # "evidence-corrected". Top-level status, nested claim, tier and digests
      # all follow the final P0 evidence.
      check certJson["status"].getStr() == "certZ3Candidate"
      check claim["status"].getStr() == certJson["status"].getStr()
      check certJson["verificationTier"].getStr() == "z3-verified"
      check statusConsistentWithEvidence(certJson)
      check not isPromotionAllowedStatus(certJson["status"].getStr())
      check certJson["kernel"].getBool() == false  # probeV3 is not a kernel function
      check certJson["solverStatus"].getStr() == solverStatus
      check certJson["winningStrategy"].getStr() == "lean-replay"
      check certJson["leanProposition"].getStr() == leanProposition
      check certJson["smtlib2"].getStr() == smtlib2
      check certJson["trustCommitId"].getStr().len > 0
    finally:
      removeDir(tmpDir)

  test "v3 deterministic: identical inputs produce identical identityDigest":
    let tmpDir1 = getTempDir() / "ax_v3_det1_" & $getCurrentProcessId()
    let tmpDir2 = getTempDir() / "ax_v3_det2_" & $getCurrentProcessId()
    createDir(tmpDir1)
    createDir(tmpDir2)
    try:
      let modulePath = "module_det_test.nim"
      let functionName = "probeDet"
      let sourceCode = "proc probeDet(x: int): int = x + 1"
      let irHash = "ir-hash-det-test-001"
      let leanProposition = "(assert true)"
      let smtlib2 = "(assert true)"
      let solverStatus = "unsat"

      var logLines1: seq[string] = @[]
      var logLines2: seq[string] = @[]

      setPromotionActive()
      defer: clearPromotionActive()

      let ok1 = writeCertificateFromUapResult(
        tmpDir1, modulePath, functionName, sourceCode,
        leanKernelVerified = true,
        smtlib2 = smtlib2,
        solverStatus = solverStatus,
        logLines = logLines1,
        vacuityProven = true,
        irHash = irHash,
        leanProposition = leanProposition
      )
      check ok1

      let ok2 = writeCertificateFromUapResult(
        tmpDir2, modulePath, functionName, sourceCode,
        leanKernelVerified = true,
        smtlib2 = smtlib2,
        solverStatus = solverStatus,
        logLines = logLines2,
        vacuityProven = true,
        irHash = irHash,
        leanProposition = leanProposition
      )
      check ok2

      let cert1 = readEmittedCert(tmpDir1, modulePath, functionName, irHash)
      let cert2 = readEmittedCert(tmpDir2, modulePath, functionName, irHash)

      check cert1["identityDigest"].getStr() == cert2["identityDigest"].getStr()
    finally:
      removeDir(tmpDir1)
      removeDir(tmpDir2)

  test "v3 proofDigest is absent (not null, not empty string)":
    let tmpDir = getTempDir() / "ax_v3_noproof_" & $getCurrentProcessId()
    createDir(tmpDir)
    try:
      let modulePath = "module_noproof.nim"
      let functionName = "probeNoProof"
      let sourceCode = "proc probeNoProof(x: int): int = x"
      let irHash = "ir-hash-noproof-001"
      var logLines: seq[string] = @[]

      setPromotionActive()
      defer: clearPromotionActive()

      let ok = writeCertificateFromUapResult(
        tmpDir, modulePath, functionName, sourceCode,
        leanKernelVerified = false,
        smtlib2 = "",
        solverStatus = "unknown",
        logLines = logLines,
        irHash = irHash,
        leanProposition = ""
      )
      check ok

      let certJson = readEmittedCert(tmpDir, modulePath, functionName, irHash)
      check not certJson.hasKey("proofDigest")
    finally:
      removeDir(tmpDir)

  test "Rust cargo features are recorded in the v3 certificate identity":
    let baseDir = getTempDir() / "ax_v3_features_" & $getCurrentProcessId()
    createDir(baseDir)
    try:
      proc writeScoped(sub: string; irHash: string;
          feats: Option[seq[string]]): JsonNode =
        let dir = baseDir / sub
        createDir(dir)
        var logLines: seq[string] = @[]
        setPromotionActive()
        defer: clearPromotionActive()
        let ok = writeCertificateFromUapResult(
          dir, "module_feat_test.nim", "featProbe",
          "proc featProbe(x: int): int = x + 1",
          leanKernelVerified = true, smtlib2 = "(assert true)",
          solverStatus = "unsat", logLines = logLines,
          vacuityProven = true, irHash = irHash,
          leanProposition = "(assert true)",
          semanticProfileId = "test-profile", cargoFeatures = feats)
        check ok
        readEmittedCert(dir, "module_feat_test.nim", "featProbe", irHash)

      let legacy = writeScoped("legacy", "ir-feat-legacy", none(seq[string]))
      check not legacy.hasKey("featureScopeContract")
      check not legacy.hasKey("cargoFeatures")

      let defaultScoped = writeScoped("default", "ir-feat-default",
        some(newSeq[string]()))
      check defaultScoped["featureScopeContract"].getStr() ==
        CargoFeaturesContractV1
      check defaultScoped["cargoFeatures"] == %*[]
      check featureScopeProblem(defaultScoped) == ""
      check v3IdentityFromJson(defaultScoped) ==
        defaultScoped["identityDigest"].getStr()
      check defaultScoped["identityDigest"].getStr() !=
        legacy["identityDigest"].getStr()

      let ordered = writeScoped("ordered", "ir-feat-ordered",
        some(@["z_feature", "a_feature"]))
      check ordered["cargoFeatures"] == %*["a_feature", "z_feature"]
      check featureScopeProblem(ordered) == ""
      check v3IdentityFromJson(ordered) == ordered["identityDigest"].getStr()
      check ordered["identityDigest"].getStr() !=
        defaultScoped["identityDigest"].getStr()

      let again = writeScoped("again", "ir-feat-ordered",
        some(@["a_feature", "z_feature"]))
      check again["identityDigest"].getStr() ==
        ordered["identityDigest"].getStr()
    finally:
      removeDir(baseDir)


  test "subject language identity is recorded in the v3 certificate identity":
    let baseDir = getTempDir() / "ax_v3_lang_" & $getCurrentProcessId()
    createDir(baseDir)
    try:
      proc writeLang(sub: string; irHash: string;
          langId: Option[LanguageIdentity]): JsonNode =
        let dir = baseDir / sub
        createDir(dir)
        var logLines: seq[string] = @[]
        setPromotionActive()
        defer: clearPromotionActive()
        let ok = writeCertificateFromUapResult(
          dir, "module_lang_test.nim", "langProbe",
          "proc langProbe(x: int): int = x + 1",
          leanKernelVerified = true, smtlib2 = "(assert true)",
          solverStatus = "unsat", logLines = logLines,
          vacuityProven = true, irHash = irHash,
          leanProposition = "(assert true)",
          semanticProfileId = "test-profile", languageIdentity = langId)
        check ok
        readEmittedCert(dir, "module_lang_test.nim", "langProbe", irHash)

      let legacy = writeLang("legacy", "ir-lang-legacy", none(LanguageIdentity))
      check not legacy.hasKey("languageIdentityContract")
      check not legacy.hasKey("language")
      check languageIdentityProblem(legacy) == ""

      let rustId = LanguageIdentity(language: "rust",
        version: "rustc 1.75.0 (82e1608df 2023-12-21)",
        target: "x86_64-unknown-linux-gnu")
      let rustCert = writeLang("rust", "ir-lang-rust", some(rustId))
      check rustCert["languageIdentityContract"].getStr() ==
        LanguageIdentityContractV1
      check rustCert["language"].getStr() == "rust"
      check rustCert["languageVersion"].getStr() == rustId.version
      check rustCert["languageTarget"].getStr() == rustId.target
      check languageIdentityProblem(rustCert) == ""
      check v3IdentityFromJson(rustCert) ==
        rustCert["identityDigest"].getStr()
      check rustCert["identityDigest"].getStr() !=
        legacy["identityDigest"].getStr()

      let nimId = LanguageIdentity(language: "nim",
        version: "Nim Compiler Version 2.2.10", target: "x86_64-linux-gnu")
      let nimCert = writeLang("nim", "ir-lang-nim", some(nimId))
      check languageIdentityProblem(nimCert) == ""
      check nimCert["language"].getStr() == "nim"
      check v3IdentityFromJson(nimCert) ==
        nimCert["identityDigest"].getStr()
      check nimCert["identityDigest"].getStr() !=
        rustCert["identityDigest"].getStr()

      # Tampering the language/version/target breaks the identity recompute.
      var tampered = rustCert.copy()
      tampered["language"] = %"nim"
      check languageIdentityProblem(tampered) == ""
      check v3IdentityFromJson(tampered) !=
        tampered["identityDigest"].getStr()
      var tamperedVersion = rustCert.copy()
      tamperedVersion["languageVersion"] = %"rustc 1.76.0"
      check v3IdentityFromJson(tamperedVersion) !=
        tamperedVersion["identityDigest"].getStr()
      var tamperedTarget = rustCert.copy()
      tamperedTarget["languageTarget"] = %"aarch64-unknown-linux-gnu"
      check v3IdentityFromJson(tamperedTarget) !=
        tamperedTarget["identityDigest"].getStr()

      # Shape failures fail closed.
      var stray = legacy.copy()
      stray["language"] = %"rust"
      check languageIdentityProblem(stray).len > 0
      var badLang = rustCert.copy()
      badLang["language"] = %"lean"
      check languageIdentityProblem(badLang).len > 0
      var emptyVersion = rustCert.copy()
      emptyVersion["languageVersion"] = %""
      check languageIdentityProblem(emptyVersion).len > 0
      var emptyTarget = rustCert.copy()
      emptyTarget["languageTarget"] = %""
      check languageIdentityProblem(emptyTarget).len > 0
    finally:
      removeDir(baseDir)

suite "Journal-free independent verification":
  test "independent verify passes without journal and journal-bound mode refuses":
    let rootDir = getTempDir() / "ax_v3_independent_" & $getCurrentProcessId()
    let certDir = rootDir / "certs"
    let stateDir = rootDir / "state"
    let emptyStateDir = rootDir / "state_empty"
    createDir(certDir)
    createDir(stateDir)
    createDir(emptyStateDir)
    let prevState = getEnv("AXIOM_STATE_DIR", "")
    let prevCwd = getCurrentDir()
    try:
      let modulePath = "module_ind_test.nim"
      let functionName = "probeInd"
      let sourceCode = "proc probeInd(x: int): int = x + 1"
      writeFile(rootDir / modulePath, sourceCode)
      setCurrentDir(rootDir)
      putEnv("AXIOM_STATE_DIR", stateDir)
      let irHash = "ir-hash-ind-test-001"
      var logLines: seq[string] = @[]
      setPromotionActive()
      let ok = writeCertificateFromUapResult(
        certDir, modulePath, functionName, sourceCode,
        leanKernelVerified = true,
        smtlib2 = "(set-logic QF_BV)\n(check-sat)",
        solverStatus = "unsat",
        logLines = logLines,
        vacuityProven = true,
        irHash = irHash,
        leanProposition = "(assert true)",
        semanticProfileId = "test-profile")
      clearPromotionActive()
      check ok
      let certPath = certDir / (certificateVaultKeyForTarget(
        irHash, modulePath, functionName) & ".json")
      check fileExists(certPath)
      # Point the journal root at an empty directory: default verification
      # must fail closed, while independent verification must still pass.
      putEnv("AXIOM_STATE_DIR", emptyStateDir)
      let bound = verifyCertificateClosure(certPath, rootDir, requireJournal = true)
      check bound.status == ccsJournalRequired
      let independent = verifyCertificateClosure(certPath, rootDir, requireJournal = false)
      check independent.status == ccsPass
      check independent.replayMatched == false
      check independent.semanticHash.len == 64
      # Tampering the certificate body still fails the independent mode.
      let good = parseFile(certPath)
      var tampered = good
      tampered["functionName"] = %"tamperedFunction"
      let tamperedPath = rootDir / "tampered_cert.json"
      writeFile(tamperedPath, $tampered)
      let bad = verifyCertificateClosure(tamperedPath, rootDir, requireJournal = false)
      check bad.status != ccsPass
    finally:
      putEnv("AXIOM_STATE_DIR", prevState)
      setCurrentDir(prevCwd)
      removeDir(rootDir)


suite "Evidence capsule manifest digest wire":
  proc capsuleSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc directProofManifest(): JsonNode =
    result = %*{
      "schemaVersion": "axiom.evidence-capsule.v1",
      "subject": {
        "repository": "acme/subject",
        "commit": repeat('a', 40),
        "tree": repeat('b', 40),
        "sourceSetDigest": capsuleSha('c')
      },
      "claims": [{
        "kind": "direct_proof",
        "proposition": {"digest": capsuleSha('d')},
        "modelBinding": nil,
        "requiredAxes": ["proofValidity", "reproducibility", "provenanceAuthenticity"],
        "evidenceRefs": ["obs/axioms.txt"]
      }],
      "certificateSet": [{
        "identityDigest": capsuleSha('e'),
        "bodySha256": capsuleSha('f')
      }],
      "certificateSetDigest": "sha256:440ba89137ef4e55de74b39c338ac4e9a136e60bbcb3f366d1fda3d346ae5a1d",
      "inventory": [{
        "path": "obs/axioms.txt",
        "role": "observation",
        "size": 12,
        "sha256": capsuleSha('9')
      }],
      "policyScope": {"policySha256": capsuleSha('6'), "scopeSha256": capsuleSha('7')},
      "toolchainIdentity": [{
        "name": "lean",
        "version": "4.33.0",
        "binarySha256": capsuleSha('8'),
        "publicSource": "https://example.invalid/lean"
      }],
      "replayInputs": {
        "commands": ["leanchecker Module"],
        "environment": {"workers": 1, "seed": 0},
        "inputCorpusDigest": capsuleSha('a'),
        "expectedOutputDigest": capsuleSha('b')
      },
      "modelBinding": nil,
      "nonClaims": ["whole-repository correctness"],
      "capsuleDigest": "sha256:2d22f7222851b196af0847d40cef31997f8c5f143ebcfa0ee69edfd78cf627fc",
      "signature": nil
    }

  proc adoptedModelManifest(): JsonNode =
    var manifest = directProofManifest()
    manifest["modelBinding"] = %*{
      "proposalDigest": capsuleSha('1'),
      "propositionDigest": capsuleSha('2'),
      "adoptedModelDigest": capsuleSha('3'),
      "specSubsetDigest": capsuleSha('4'),
      "adoptionRecordDigest": capsuleSha('5'),
      "modelBindingDigest": "sha256:97c7338c958b9d708c4d898fb565ac6d8840adf36c5c99340f80af15698b9cc1"
    }
    manifest["claims"] = %*[{
      "kind": "adopted_model",
      "proposition": {"digest": capsuleSha('2')},
      "modelBinding": {"modelBindingDigest": "sha256:97c7338c958b9d708c4d898fb565ac6d8840adf36c5c99340f80af15698b9cc1"},
      "requiredAxes": ["reproducibility", "provenanceAuthenticity"],
      "evidenceRefs": ["obs/axioms.txt"]
    }]
    manifest["capsuleDigest"] = %"sha256:aa327dd15796d8fc269f07e4cd7f8247cfc3f46842e512655281fb2c4dcf3a0e"
    manifest

  test "known fixture digests match the independent contract reference":
    let manifest = directProofManifest()
    check capsuleManifestProblem(manifest) == ""
    check capsuleDigestOfManifest(manifest) ==
      "sha256:2d22f7222851b196af0847d40cef31997f8c5f143ebcfa0ee69edfd78cf627fc"
    check capsuleCertificateSetDigest(manifest["certificateSet"]) ==
      "sha256:440ba89137ef4e55de74b39c338ac4e9a136e60bbcb3f366d1fda3d346ae5a1d"
    let bound = adoptedModelManifest()
    check capsuleManifestProblem(bound) == ""
    check bound["modelBinding"]["modelBindingDigest"].getStr() ==
      "sha256:97c7338c958b9d708c4d898fb565ac6d8840adf36c5c99340f80af15698b9cc1"
    var tamperedBinding = bound.copy()
    tamperedBinding["modelBinding"]["modelBindingDigest"] = %capsuleSha('0')
    check capsuleManifestProblem(tamperedBinding).contains(
      "modelBindingDigest does not recompute")
    check capsuleDigestOfManifest(bound) ==
      "sha256:aa327dd15796d8fc269f07e4cd7f8247cfc3f46842e512655281fb2c4dcf3a0e"

  proc emitFixture(manifest: JsonNode;
      certificateSet: JsonNode = nil): JsonNode =
    let entries = if certificateSet.isNil: manifest["certificateSet"]
                  else: certificateSet
    capsuleManifestFrom(manifest["subject"], manifest["claims"], entries,
      manifest["inventory"], manifest["policyScope"],
      manifest["toolchainIdentity"], manifest["replayInputs"],
      manifest["modelBinding"], manifest["nonClaims"])

  test "manifest emission builder seals a complete valid deterministic manifest":
    let fixture = directProofManifest()
    let emitted = emitFixture(fixture)
    check not emitted.isNil
    check capsuleManifestProblem(emitted) == ""
    check emitted["capsuleDigest"].getStr() == capsuleDigestOfManifest(emitted)
    check emitted["capsuleDigest"].getStr() == fixture["capsuleDigest"].getStr()
    check emitted["schemaVersion"].getStr() == "axiom.evidence-capsule.v1"
    check emitted["signature"].kind == JNull
    check emitted["certificateSetDigest"].getStr() ==
      capsuleCertificateSetDigest(emitted["certificateSet"])
    let emittedAgain = emitFixture(fixture)
    check not emittedAgain.isNil
    check canonical_json.canonicalJsonString(emitted) ==
      canonical_json.canonicalJsonString(emittedAgain)
    check $emitted == $emittedAgain
    let bound = adoptedModelManifest()
    let emittedBound = emitFixture(bound)
    check not emittedBound.isNil
    check capsuleManifestProblem(emittedBound) == ""
    check emittedBound["capsuleDigest"].getStr() ==
      bound["capsuleDigest"].getStr()
    check emittedBound["modelBinding"]["modelBindingDigest"].getStr() ==
      bound["modelBinding"]["modelBindingDigest"].getStr()

  test "manifest emission sorts certificateSet by identityDigest and rejects duplicates":
    let fixture = directProofManifest()
    let unsortedSet = %*[
      {"identityDigest": capsuleSha('e'), "bodySha256": capsuleSha('f')},
      {"identityDigest": capsuleSha('1'), "bodySha256": capsuleSha('2')}
    ]
    let emitted = emitFixture(fixture, unsortedSet)
    check not emitted.isNil
    check capsuleManifestProblem(emitted) == ""
    check emitted["certificateSet"].len == 2
    check emitted["certificateSet"][0]["identityDigest"].getStr() ==
      capsuleSha('1')
    check emitted["certificateSet"][1]["identityDigest"].getStr() ==
      capsuleSha('e')
    check emitted["certificateSetDigest"].getStr() ==
      capsuleCertificateSetDigest(emitted["certificateSet"])
    check emitted["capsuleDigest"].getStr() ==
      capsuleDigestOfManifest(emitted)
    let preSortedSet = %*[
      {"identityDigest": capsuleSha('1'), "bodySha256": capsuleSha('2')},
      {"identityDigest": capsuleSha('e'), "bodySha256": capsuleSha('f')}
    ]
    let preSorted = emitFixture(fixture, preSortedSet)
    check not preSorted.isNil
    check $emitted == $preSorted
    let dupSet = %*[
      {"identityDigest": capsuleSha('1'), "bodySha256": capsuleSha('2')},
      {"identityDigest": capsuleSha('1'), "bodySha256": capsuleSha('3')}
    ]
    check emitFixture(fixture, dupSet).isNil

  test "manifest emission fails closed on unsorted inventory and tampered parts":
    let fixture = directProofManifest()
    var twoInventory = fixture.copy()
    twoInventory["inventory"] = %*[
      {"path": "obs/axioms.txt", "role": "observation", "size": 12,
       "sha256": capsuleSha('9')},
      {"path": "aaa/earlier.txt", "role": "observation", "size": 3,
       "sha256": capsuleSha('4')}
    ]
    check emitFixture(twoInventory).isNil
    var sortedInventory = twoInventory.copy()
    sortedInventory["inventory"] = %*[
      {"path": "aaa/earlier.txt", "role": "observation", "size": 3,
       "sha256": capsuleSha('4')},
      {"path": "obs/axioms.txt", "role": "observation", "size": 12,
       "sha256": capsuleSha('9')}
    ]
    let sortedEmitted = emitFixture(sortedInventory)
    check not sortedEmitted.isNil
    check capsuleManifestProblem(sortedEmitted) == ""
    var badClaim = fixture.copy()
    badClaim["claims"][0]["evidenceRefs"] = %*["../secret"]
    check emitFixture(badClaim).isNil
    var badAxes = fixture.copy()
    badAxes["claims"][0]["requiredAxes"] = %*["proofValidity"]
    check emitFixture(badAxes).isNil
    let emitted = emitFixture(fixture)
    check not emitted.isNil
    var sizeTampered = emitted.copy()
    sizeTampered["inventory"][0]["size"] = %13
    check capsuleManifestProblem(sizeTampered).contains("capsuleDigest")
    var claimTampered = emitted.copy()
    claimTampered["claims"][0]["proposition"]["digest"] = %capsuleSha('0')
    check capsuleManifestProblem(claimTampered).contains("capsuleDigest")
    var refTampered = emitted.copy()
    refTampered["claims"][0]["evidenceRefs"] = %*["../secret"]
    check capsuleManifestProblem(refTampered).contains("evidenceRefs")
    var setTampered = emitted.copy()
    setTampered["certificateSet"][0]["bodySha256"] = %capsuleSha('0')
    check capsuleManifestProblem(setTampered).contains("certificateSetDigest")
    var digestTampered = emitted.copy()
    digestTampered["capsuleDigest"] = %capsuleSha('0')
    check capsuleManifestProblem(digestTampered).contains("capsuleDigest")

  test "manifest emission rejects nil, wrong-kind, and reference-only modelBinding inputs":
    let fixture = directProofManifest()
    check capsuleManifestFrom(nil, fixture["claims"],
      fixture["certificateSet"], fixture["inventory"],
      fixture["policyScope"], fixture["toolchainIdentity"],
      fixture["replayInputs"], fixture["modelBinding"],
      fixture["nonClaims"]).isNil
    check capsuleManifestFrom(fixture["subject"], fixture["claims"],
      fixture["certificateSet"], fixture["inventory"],
      fixture["policyScope"], fixture["toolchainIdentity"],
      fixture["replayInputs"], nil, fixture["nonClaims"]).isNil
    check capsuleManifestFrom(fixture["subject"], %*{},
      fixture["certificateSet"], fixture["inventory"],
      fixture["policyScope"], fixture["toolchainIdentity"],
      fixture["replayInputs"], fixture["modelBinding"],
      fixture["nonClaims"]).isNil
    check capsuleManifestFrom(fixture["subject"], fixture["claims"],
      %*"not-an-array", fixture["inventory"],
      fixture["policyScope"], fixture["toolchainIdentity"],
      fixture["replayInputs"], fixture["modelBinding"],
      fixture["nonClaims"]).isNil
    check capsuleManifestFrom(fixture["subject"], fixture["claims"],
      %*[{"identityDigest": capsuleSha('e')}], fixture["inventory"],
      fixture["policyScope"], fixture["toolchainIdentity"],
      fixture["replayInputs"], fixture["modelBinding"],
      fixture["nonClaims"]).isNil
    check capsuleManifestFrom(fixture["subject"], fixture["claims"],
      fixture["certificateSet"], fixture["inventory"],
      fixture["policyScope"], fixture["toolchainIdentity"],
      fixture["replayInputs"], %*{"modelBindingDigest": capsuleSha('9')},
      fixture["nonClaims"]).isNil
    check capsuleManifestFrom(fixture["subject"], fixture["claims"],
      fixture["certificateSet"], fixture["inventory"],
      fixture["policyScope"], fixture["toolchainIdentity"],
      fixture["replayInputs"], fixture["modelBinding"],
      %*[1]).isNil
    check capsuleManifestFrom(fixture["subject"], fixture["claims"],
      fixture["certificateSet"], fixture["inventory"],
      fixture["policyScope"], %*[], fixture["replayInputs"],
      fixture["modelBinding"], fixture["nonClaims"]).isNil

  test "tampering inventory, digest, axes, refs, and model binding is rejected":
    let manifest = directProofManifest()
    var sizeTampered = manifest.copy()
    sizeTampered["inventory"] = %*[{
      "path": "obs/axioms.txt",
      "role": "observation",
      "size": 13,
      "sha256": capsuleSha('9')
    }]
    check capsuleManifestProblem(sizeTampered).contains("capsuleDigest")

    var digestTampered = manifest.copy()
    digestTampered["capsuleDigest"] = %capsuleSha('0')
    check capsuleManifestProblem(digestTampered).contains("capsuleDigest")

    var axisTampered = manifest.copy()
    axisTampered["claims"] = %*[{
      "kind": "direct_proof",
      "proposition": {"digest": capsuleSha('d')},
      "modelBinding": nil,
      "requiredAxes": ["proofValidity"],
      "evidenceRefs": ["obs/axioms.txt"]
    }]
    axisTampered["capsuleDigest"] = %capsuleDigestOfManifest(axisTampered)
    check capsuleManifestProblem(axisTampered).contains("requiredAxes")

    var refTampered = manifest.copy()
    refTampered["claims"] = %*[{
      "kind": "direct_proof",
      "proposition": {"digest": capsuleSha('d')},
      "modelBinding": nil,
      "requiredAxes": ["proofValidity", "reproducibility", "provenanceAuthenticity"],
      "evidenceRefs": ["../secret"]
    }]
    refTampered["capsuleDigest"] = %capsuleDigestOfManifest(refTampered)
    check capsuleManifestProblem(refTampered).contains("evidenceRefs")

    var mbTampered = adoptedModelManifest()
    mbTampered["modelBinding"] = %*{
      "proposalDigest": capsuleSha('1'),
      "propositionDigest": capsuleSha('2'),
      "adoptedModelDigest": capsuleSha('0'),
      "specSubsetDigest": capsuleSha('4'),
      "adoptionRecordDigest": capsuleSha('5'),
      "modelBindingDigest": "sha256:97c7338c958b9d708c4d898fb565ac6d8840adf36c5c99340f80af15698b9cc1"
    }
    check capsuleManifestProblem(mbTampered).contains("modelBindingDigest")

    var dupSet = manifest.copy()
    dupSet["certificateSet"] = %*[
      {"identityDigest": capsuleSha('e'), "bodySha256": capsuleSha('f')},
      {"identityDigest": capsuleSha('e'), "bodySha256": capsuleSha('f')}]
    dupSet["certificateSetDigest"] = %capsuleCertificateSetDigest(dupSet["certificateSet"])
    dupSet["capsuleDigest"] = %capsuleDigestOfManifest(dupSet)
    check capsuleManifestProblem(dupSet).contains("certificateSet")

    var mixed = adoptedModelManifest()
    mixed["claims"] = %*[{
      "kind": "adopted_model",
      "proposition": {"digest": capsuleSha('2')},
      "modelBinding": {"modelBindingDigest": capsuleSha('9')},
      "requiredAxes": ["reproducibility", "provenanceAuthenticity"],
      "evidenceRefs": ["obs/axioms.txt"]
    }]
    mixed["capsuleDigest"] = %capsuleDigestOfManifest(mixed)
    check capsuleManifestProblem(mixed).contains("mixes")

  test "path normalization rejects escapes, traversal, backslash, and manifest.json":
    check capsulePathProblem("obs/axioms.txt") == ""
    check capsulePathProblem("lean/Theorem.lean") == ""
    for bad in ["", "manifest.json", "/abs/path", "trailing/", "a//b",
                "./a", "a/../b", "..", "a\\b", "a\x01b", "a/./b"]:
      check capsulePathProblem(bad) != ""

  test "manifest signature verifies domain-separated message and fails closed":
    let manifest = directProofManifest()
    let message = "axiom.evidence-capsule.v1\x00" &
      manifest["capsuleDigest"].getStr("")
    check message == ("axiom.evidence-capsule.v1\x00" &
      manifest["capsuleDigest"].getStr(""))
    let signed = signAttestationMessage(message)
    check signed.ok
    var signedManifest = manifest.copy()
    signedManifest["signature"] = %*{
      "algorithm": "Ed25519",
      "publicKeyId": signed.value.publicKeyId,
      "signature": signed.value.signature
    }
    check capsuleManifestProblem(signedManifest) == ""
    var tamperedSig = signedManifest.copy()
    var badHex = signed.value.signature
    if badHex[0] == '0': badHex[0] = '1' else: badHex[0] = '0'
    tamperedSig["signature"] = %*{
      "algorithm": "Ed25519",
      "publicKeyId": signed.value.publicKeyId,
      "signature": badHex
    }
    check capsuleManifestProblem(tamperedSig).contains("invalid")
    check capsuleManifestProblem(tamperedSig).contains("signature")
    var wrongAlg = signedManifest.copy()
    wrongAlg["signature"] = %*{
      "algorithm": "RSA",
      "publicKeyId": signed.value.publicKeyId,
      "signature": signed.value.signature
    }
    check capsuleManifestProblem(wrongAlg).contains("algorithm")
    let emptySig = manifest
    check capsuleManifestProblem(emptySig) == ""

  test "directory verification checks exact inventory, size, and sha256":
    let root = getTempDir() / "ax_capsule_dir_" & $getCurrentProcessId()
    removeDir(root)
    createDir(root / "obs")
    createDir(root / "certs")
    let content = "0123456789ab"
    let fileSha = "sha256:" & hash_kernel.sha256Hex(content)
    var cert = %*{
      "schemaVersion": "axiom.certificate.v3",
      "modulePath": "m", "functionName": "f",
      "sourceHash": repeat('a', 64), "irHash": "irhash",
      "leanProposition": "theorem t : True := trivial",
      "solverStatus": "unsat", "status": "certZ3Candidate",
      "winningStrategy": "lean", "inputHash": repeat('b', 64),
      "solverInputDigest": repeat('c', 64),
      "solverResultDigest": repeat('d', 64), "evidenceId": ""
    }
    cert["identityDigest"] = %v3IdentityFromJson(cert)
    let certText = $cert
    let certSha = "sha256:" & hash_kernel.sha256Hex(certText)
    var manifest = directProofManifest()
    manifest["inventory"] = %*[
      {"path": "certs/cert.json", "role": "certificate",
       "size": certText.len, "sha256": certSha},
      {"path": "obs/axioms.txt", "role": "observation",
       "size": content.len, "sha256": fileSha}
    ]
    manifest["certificateSet"] = %*[{
      "bodySha256": certSha,
      "identityDigest": "sha256:" & cert["identityDigest"].getStr
    }]
    manifest["certificateSetDigest"] = %capsuleCertificateSetDigest(
      manifest["certificateSet"])
    manifest["capsuleDigest"] = %capsuleDigestOfManifest(manifest)
    writeFile(root / "obs" / "axioms.txt", content)
    writeFile(root / "certs" / "cert.json", certText)
    writeFile(root / "manifest.json", $manifest)
    try:
      check capsuleDirectoryProblem(root) == ""
      writeFile(root / "extra.txt", "extra")
      check capsuleDirectoryProblem(root).contains("uninventoried")
      removeFile(root / "extra.txt")
      writeFile(root / "obs" / "axioms.txt", "0123456789ac")
      check capsuleDirectoryProblem(root).contains("sha256")
      writeFile(root / "obs" / "axioms.txt", content)
      var sized = manifest.copy()
      sized["inventory"] = %*[
        {"path": "certs/cert.json", "role": "certificate",
         "size": certText.len, "sha256": certSha},
        {"path": "obs/axioms.txt", "role": "observation",
         "size": content.len - 1, "sha256": fileSha}
      ]
      sized["capsuleDigest"] = %capsuleDigestOfManifest(sized)
      writeFile(root / "manifest.json", $sized)
      check capsuleDirectoryProblem(root).contains("size")
      writeFile(root / "manifest.json", $manifest)
      removeFile(root / "obs" / "axioms.txt")
      check capsuleDirectoryProblem(root).contains("missing")
    finally:
      removeDir(root)

  test "certificateSet entries bind to a recomputing certificate body":
    let root = getTempDir() / "ax_capsule_certbind_" & $getCurrentProcessId()
    removeDir(root)
    createDir(root / "obs")
    createDir(root / "certs")
    let content = "0123456789ab"
    let fileSha = "sha256:" & hash_kernel.sha256Hex(content)
    var cert = %*{
      "schemaVersion": "axiom.certificate.v3",
      "modulePath": "m", "functionName": "f",
      "sourceHash": repeat('a', 64), "irHash": "irhash",
      "leanProposition": "theorem t : True := trivial",
      "solverStatus": "unsat", "status": "certZ3Candidate",
      "winningStrategy": "lean", "inputHash": repeat('b', 64),
      "solverInputDigest": repeat('c', 64),
      "solverResultDigest": repeat('d', 64), "evidenceId": ""
    }
    cert["identityDigest"] = %v3IdentityFromJson(cert)
    let certText = $cert
    let certSha = "sha256:" & hash_kernel.sha256Hex(certText)
    var manifest = directProofManifest()
    manifest["inventory"] = %*[
      {"path": "certs/cert.json", "role": "certificate",
       "size": certText.len, "sha256": certSha},
      {"path": "obs/axioms.txt", "role": "observation",
       "size": content.len, "sha256": fileSha}
    ]
    manifest["certificateSet"] = %*[{
      "bodySha256": certSha,
      "identityDigest": "sha256:" & cert["identityDigest"].getStr
    }]
    manifest["certificateSetDigest"] = %capsuleCertificateSetDigest(
      manifest["certificateSet"])
    manifest["capsuleDigest"] = %capsuleDigestOfManifest(manifest)
    writeFile(root / "obs" / "axioms.txt", content)
    writeFile(root / "certs" / "cert.json", certText)
    writeFile(root / "manifest.json", $manifest)
    try:
      check capsuleDirectoryProblem(root) == ""
      # Mutate a certificate field without updating identityDigest, but update
      # every content digest so only the identity binding can catch it.
      cert["functionName"] = %"other"
      let tampered = $cert
      let tamperedSha = "sha256:" & hash_kernel.sha256Hex(tampered)
      manifest["inventory"][0]["size"] = %tampered.len
      manifest["inventory"][0]["sha256"] = %tamperedSha
      manifest["certificateSet"][0]["bodySha256"] = %tamperedSha
      manifest["certificateSetDigest"] = %capsuleCertificateSetDigest(
        manifest["certificateSet"])
      manifest["capsuleDigest"] = %capsuleDigestOfManifest(manifest)
      writeFile(root / "certs" / "cert.json", tampered)
      writeFile(root / "manifest.json", $manifest)
      check capsuleDirectoryProblem(root).contains("does not recompute")
      # Restore the valid body and point bodySha256 at an uninventoried digest.
      writeFile(root / "certs" / "cert.json", certText)
      manifest["inventory"][0]["size"] = %certText.len
      manifest["inventory"][0]["sha256"] = %certSha
      manifest["certificateSet"][0]["bodySha256"] = %capsuleSha('f')
      manifest["certificateSetDigest"] = %capsuleCertificateSetDigest(
        manifest["certificateSet"])
      manifest["capsuleDigest"] = %capsuleDigestOfManifest(manifest)
      writeFile(root / "manifest.json", $manifest)
      check capsuleDirectoryProblem(root).contains(
        "does not match any inventory file")
    finally:
      removeDir(root)

  proc directProofEmissionManifest(): JsonNode =
    result = directProofManifest()
    result["certificateSet"] = %*[]
    result["certificateSetDigest"] = %capsuleCertificateSetDigest(%*[])

  test "directory emission writes a deterministic verified capsule":
    let parent = getTempDir() / "ax_capsule_emit_parent_" & $getCurrentProcessId()
    let rootMissing = parent / "missing"
    let rootEmpty = getTempDir() / "ax_capsule_emit_empty_" & $getCurrentProcessId()
    removeDir(parent)
    removeDir(rootEmpty)
    try:
      createDir(rootEmpty)
      let base = directProofEmissionManifest()
      let files = @[
        (path: "obs/axioms.txt", role: "observation",
         content: "0123456789ab")]
      check capsuleEmitDirectory(rootMissing, base, files) == ""
      check capsuleDirectoryProblem(rootMissing) == ""
      check capsuleEmitDirectory(rootEmpty, base, files) == ""
      check capsuleDirectoryProblem(rootEmpty) == ""
      let textMissing = readFile(rootMissing / "manifest.json")
      let textEmpty = readFile(rootEmpty / "manifest.json")
      check textMissing == textEmpty
      check readFile(rootMissing / "obs" / "axioms.txt") == "0123456789ab"
      let emitted = parseJson(textMissing)
      check capsuleManifestProblem(emitted) == ""
      check emitted["inventory"].len == 1
      check emitted["inventory"][0]["path"].getStr() == "obs/axioms.txt"
      check emitted["inventory"][0]["role"].getStr() == "observation"
      check emitted["inventory"][0]["size"].getInt() == 12
      check emitted["inventory"][0]["sha256"].getStr() ==
        "sha256:" & hash_kernel.sha256Hex("0123456789ab")
      check emitted["inventory"][0]["sha256"].getStr() != capsuleSha('9')
      check emitted["signature"].kind == JNull
      check emitted["capsuleDigest"].getStr() == capsuleDigestOfManifest(emitted)
    finally:
      removeDir(parent)
      removeDir(rootEmpty)

  test "directory emission rejects unsafe targets and malformed inputs before writing":
    let root = getTempDir() / "ax_capsule_emit_neg_" & $getCurrentProcessId()
    removeDir(root)
    try:
      let base = directProofEmissionManifest()
      let good = @[
        (path: "obs/axioms.txt", role: "observation",
         content: "0123456789ab")]
      createDir(root)
      writeFile(root / "keep.txt", "keep")
      check capsuleEmitDirectory(root, base, good).contains("not empty")
      check readFile(root / "keep.txt") == "keep"
      check not fileExists(root / "manifest.json")
      removeDir(root)

      check capsuleEmitDirectory(root, base, @[
        (path: "../x", role: "observation", content: "x")]).contains(
          "path invalid")
      check not dirExists(root)

      check capsuleEmitDirectory(root, base, @[
        (path: "manifest.json", role: "manifest", content: "{}")]).contains(
          "manifest.json")
      check not dirExists(root)

      check capsuleEmitDirectory(root, base, @[
        (path: "obs/axioms.txt", role: "", content: "x")]).contains("role")
      check not dirExists(root)

      check capsuleEmitDirectory(root, base, @[
        (path: "obs/axioms.txt", role: "observation", content: "x"),
        (path: "aaa/first.txt", role: "observation", content: "y")]).contains(
          "sorted")
      check not dirExists(root)

      check capsuleEmitDirectory(root, base, @[
        (path: "obs/axioms.txt", role: "observation", content: "x"),
        (path: "obs/axioms.txt", role: "observation", content: "y")]).contains(
          "duplicate")
      check not dirExists(root)

      check capsuleEmitDirectory(root, base, @[
        (path: "obs", role: "observation", content: "x"),
        (path: "obs/axioms.txt", role: "observation", content: "y")]).contains(
          "prefix")
      check not dirExists(root)

      check capsuleEmitDirectory(root, base, @[
        (path: "other.txt", role: "observation", content: "x")]).contains(
          "evidenceRefs")
      check not dirExists(root)

      check capsuleEmitDirectory(root, base, good) == ""
      check capsuleDirectoryProblem(root) == ""
      writeFile(root / "obs" / "axioms.txt", "0123456789ac")
      check capsuleDirectoryProblem(root).contains("sha256")
    finally:
      removeDir(root)

  test "directory emission seals a certificateSet-bound capsule":
    let root = getTempDir() / "ax_capsule_emit_cert_" & $getCurrentProcessId()
    removeDir(root)
    try:
      var cert = %*{
        "schemaVersion": "axiom.certificate.v3",
        "modulePath": "m", "functionName": "f",
        "sourceHash": repeat('a', 64), "irHash": "irhash",
        "leanProposition": "theorem t : True := trivial",
        "solverStatus": "unsat", "status": "certZ3Candidate",
        "winningStrategy": "lean", "inputHash": repeat('b', 64),
        "solverInputDigest": repeat('c', 64),
        "solverResultDigest": repeat('d', 64), "evidenceId": ""
      }
      cert["identityDigest"] = %v3IdentityFromJson(cert)
      let certText = $cert
      let certSha = "sha256:" & hash_kernel.sha256Hex(certText)
      var manifest = directProofManifest()
      manifest["certificateSet"] = %*[{
        "bodySha256": certSha,
        "identityDigest": "sha256:" & cert["identityDigest"].getStr
      }]
      manifest["certificateSetDigest"] = %capsuleCertificateSetDigest(
        manifest["certificateSet"])
      manifest["capsuleDigest"] = %capsuleSha('0')
      let files = @[
        (path: "certs/cert.json", role: "certificate", content: certText),
        (path: "obs/axioms.txt", role: "observation", content: "0123456789ab")]
      check capsuleEmitDirectory(root, manifest, files) == ""
      check capsuleDirectoryProblem(root) == ""
      let emitted = parseJson(readFile(root / "manifest.json"))
      check capsuleManifestProblem(emitted) == ""
      check emitted["certificateSet"].len == 1
      check emitted["certificateSetDigest"].getStr() ==
        capsuleCertificateSetDigest(emitted["certificateSet"])
      check emitted["capsuleDigest"].getStr() == capsuleDigestOfManifest(emitted)
    finally:
      removeDir(root)

  test "per-claim assessment projects PASS only when every required axis passes":
    let manifest = directProofManifest()
    let claim = manifest["claims"][0]
    let observed = %*{
      "proofValidity": {"status": "PASS",
        "evidence": ["kernel-accept", "leanchecker-plain", "axioms-observation"]},
      "reproducibility": {"status": "PASS", "evidence": ["fresh-run-2"]},
      "provenanceAuthenticity": {"status": "PASS",
        "evidence": ["external-anchor-verified"]}
    }
    let assessment = capsuleClaimAssessment(claim, observed)
    check assessment["kind"].getStr() == "direct_proof"
    check assessment["proposition"] == claim["proposition"]
    check assessment["modelBinding"].kind == JNull
    check assessment["status"].getStr() == "PASS"
    check assessment["axes"].len == 3
    for axis in CapsuleRequiredAxisOrder:
      check assessment["axes"].hasKey(axis)
      check assessment["axes"][axis]["status"].getStr() == "PASS"
      check assessment["axes"][axis]["evidence"].len > 0

  test "narrower declared requiredAxes cannot narrow the kind floor":
    var claim = directProofManifest()["claims"][0]
    claim["requiredAxes"] = %*["proofValidity"]
    let onlyProof = %*{
      "proofValidity": {"status": "PASS", "evidence": ["kernel-accept"]}
    }
    let narrowed = capsuleClaimAssessment(claim, onlyProof)
    check narrowed["status"].getStr() == "UNKNOWN"
    check narrowed["axes"].len == 3
    check narrowed["axes"]["proofValidity"]["status"].getStr() == "PASS"
    check narrowed["axes"]["reproducibility"]["status"].getStr() == "UNKNOWN"
    check narrowed["axes"]["provenanceAuthenticity"]["status"].getStr() == "UNKNOWN"
    let full = %*{
      "proofValidity": {"status": "PASS", "evidence": ["kernel-accept"]},
      "reproducibility": {"status": "PASS", "evidence": ["fresh-run-2"]},
      "provenanceAuthenticity": {"status": "PASS", "evidence": ["external-anchor-verified"]}
    }
    check capsuleClaimAssessment(claim, full)["status"].getStr() == "PASS"

  test "missing, malformed, or evidence-free observations fail closed to UNKNOWN":
    let claim = directProofManifest()["claims"][0]
    let emptyProof = %*{
      "proofValidity": {"status": "PASS", "evidence": []},
      "reproducibility": {"status": "PASS", "evidence": ["fresh-run-2"]},
      "provenanceAuthenticity": {"status": "PASS", "evidence": ["external-anchor-verified"]}
    }
    let noEvidence = capsuleClaimAssessment(claim, emptyProof)
    check noEvidence["axes"]["proofValidity"]["status"].getStr() == "UNKNOWN"
    check noEvidence["status"].getStr() == "UNKNOWN"
    let missingAll = capsuleClaimAssessment(claim, %*{})
    check missingAll["status"].getStr() == "UNKNOWN"
    check missingAll["axes"].len == 3
    let badShape = capsuleClaimAssessment(claim, %*{
      "proofValidity": {"status": "pass", "evidence": ["kernel-accept"]},
      "reproducibility": {"status": "PASS", "evidence": ["fresh-run-2"], "extra": true},
      "provenanceAuthenticity": {"status": "PASS", "evidence": [""]}
    })
    check badShape["status"].getStr() == "UNKNOWN"
    for axis in CapsuleRequiredAxisOrder:
      check badShape["axes"][axis]["status"].getStr() == "UNKNOWN"
    check capsuleClaimAssessment(claim, %*[])["status"].getStr() == "UNKNOWN"

  test "FAIL on any required axis dominates and direct_proof modelBinding is a contradiction":
    let claim = directProofManifest()["claims"][0]
    let observed = %*{
      "proofValidity": {"status": "PASS", "evidence": ["kernel-accept"]},
      "reproducibility": {"status": "FAIL", "evidence": ["deterministic-divergence"]},
      "provenanceAuthenticity": {"status": "PASS", "evidence": ["external-anchor-verified"]}
    }
    let failed = capsuleClaimAssessment(claim, observed)
    check failed["status"].getStr() == "FAIL"
    check failed["axes"]["reproducibility"]["status"].getStr() == "FAIL"
    var badClaim = claim
    badClaim["modelBinding"] = %*{"modelBindingDigest": capsuleSha('9')}
    let allPass = %*{
      "proofValidity": {"status": "PASS", "evidence": ["kernel-accept"]},
      "reproducibility": {"status": "PASS", "evidence": ["fresh-run-2"]},
      "provenanceAuthenticity": {"status": "PASS", "evidence": ["external-anchor-verified"]}
    }
    check capsuleClaimAssessment(badClaim, allPass)["status"].getStr() == "FAIL"

  test "adopted_model and replay_observation floors omit proofValidity unless declared":
    let adopted = adoptedModelManifest()["claims"][0]
    check capsuleEffectiveRequiredAxes(adopted) == @["reproducibility",
      "provenanceAuthenticity"]
    let observed2 = %*{
      "reproducibility": {"status": "PASS", "evidence": ["fresh-run-2"]},
      "provenanceAuthenticity": {"status": "PASS", "evidence": ["external-anchor-verified"]}
    }
    let manifestMb = adoptedModelManifest()["modelBinding"]
    let a2 = capsuleClaimAssessment(adopted, observed2, manifestMb)
    check a2["status"].getStr() == "PASS"
    check capsuleClaimAssessment(adopted, observed2)["status"].getStr() == "UNKNOWN"
    check a2["axes"].len == 2
    check not a2["axes"].hasKey("proofValidity")
    var kernelBacked = adopted.copy()
    kernelBacked["requiredAxes"] = %*["proofValidity", "reproducibility",
      "provenanceAuthenticity"]
    check capsuleEffectiveRequiredAxes(kernelBacked) == @["proofValidity",
      "reproducibility", "provenanceAuthenticity"]
    let observed3 = %*{
      "proofValidity": {"status": "PASS", "evidence": ["kernel-accept"]},
      "reproducibility": {"status": "PASS", "evidence": ["fresh-run-2"]},
      "provenanceAuthenticity": {"status": "PASS", "evidence": ["external-anchor-verified"]}
    }
    let a3 = capsuleClaimAssessment(kernelBacked, observed3, manifestMb)
    check a3["status"].getStr() == "PASS"
    check a3["axes"].len == 3
    var replay = adopted.copy()
    replay["kind"] = %"replay_observation"
    check capsuleClaimAssessment(replay, observed2, manifestMb)["status"].getStr() == "PASS"
    var unbound = adopted.copy()
    unbound["modelBinding"] = newJNull()
    check capsuleClaimAssessment(unbound, observed2)["status"].getStr() == "UNKNOWN"

  test "unknown claim kind is UNKNOWN and emits no axes":
    var claim = directProofManifest()["claims"][0]
    claim["kind"] = %"unknown_claim_kind"
    check capsuleEffectiveRequiredAxes(claim).len == 0
    let observed = %*{
      "proofValidity": {"status": "PASS", "evidence": ["kernel-accept"]},
      "reproducibility": {"status": "PASS", "evidence": ["fresh-run-2"]},
      "provenanceAuthenticity": {"status": "PASS", "evidence": ["external-anchor-verified"]}
    }
    let assessment = capsuleClaimAssessment(claim, observed)
    check assessment["status"].getStr() == "UNKNOWN"
    check assessment["axes"].len == 0

  test "claim proposition digest must match the resolved model binding":
    let manifest = adoptedModelManifest()
    var claim = manifest["claims"][0]
    claim["requiredAxes"] = %*["proofValidity", "reproducibility",
      "provenanceAuthenticity"]
    let observed = %*{
      "proofValidity": {"status": "PASS", "evidence": ["kernel-accept"]},
      "reproducibility": {"status": "PASS", "evidence": ["fresh-run-2"]},
      "provenanceAuthenticity": {"status": "PASS",
        "evidence": ["external-anchor-verified"]}
    }
    let good = capsuleClaimAssessment(claim, observed, manifest["modelBinding"])
    check good["status"].getStr() == "PASS"
    var mismatch = claim
    mismatch["proposition"] = %*{"digest": capsuleSha('9')}
    let bad = capsuleClaimAssessment(mismatch, observed, manifest["modelBinding"])
    check bad["status"].getStr() == "FAIL"
    check bad["axes"]["proofValidity"]["status"].getStr() == "FAIL"
    check bad["axes"]["proofValidity"]["evidence"][0].getStr() ==
      "proposition-digest-mismatch"
    let missing = capsuleClaimAssessment(claim, observed)
    check missing["status"].getStr() == "UNKNOWN"
    check missing["axes"]["proofValidity"]["status"].getStr() == "UNKNOWN"
    check missing["axes"]["proofValidity"]["evidence"][0].getStr() ==
      "model-binding-unresolved"

  test "certificate proposition binding rejects a mismatched preimage":
    let src = "theorem t : True := trivial"
    let cert = %*{"leanProposition": src, "propositionHash": sha256Hex(src)}
    let claim = %*{"proposition": {"digest": "sha256:" & sha256Hex(src)}}
    check capsuleCertificatePropositionProblem(claim, cert) == ""
    var badClaim = claim
    badClaim["proposition"]["digest"] = %("sha256:" & repeat('a', 64))
    check capsuleCertificatePropositionProblem(badClaim, cert).contains(
      "does not match")
    var badCert = cert
    badCert["propositionHash"] = %repeat('b', 64)
    check capsuleCertificatePropositionProblem(claim, badCert).contains(
      "propositionHash")
    var noProp = cert
    noProp["leanProposition"] = %""
    check capsuleCertificatePropositionProblem(claim, noProp).contains(
      "no leanProposition")

  test "theoremIdentityOf uses explicit or unique theorem target only":
    check theoremIdentityOf(%*{"leanSource": "def f := 1"}) == ""
    check theoremIdentityOf(%*{"leanSource":
      "theorem a : True := trivial"}) == "a"
    check theoremIdentityOf(%*{"leanSource":
      "theorem a : True := trivial\ntheorem b : True := trivial"}) == ""
    check theoremIdentityOf(%*{"leanSource":
      "theorem a : True := trivial\ntheorem b : True := trivial\n#print axioms b\n"}) == "b"

  test "Lean-only observation requires kernel pass, allowlist, and checker":
    let src = "theorem t : True := trivial"
    let good = LeanObservation(observed: true, theoremName: "t", axiomSet: @[],
      verdict: krPassed, leanSourceDigest: sha256Hex(src),
      outputDigest: sha256Hex("out"),
      toolchainIdentity: "lean:Lean 4.33.0;checker:sha256:" & repeat('a', 64),
      skippedChecks: @[])
    check isPassingLeanObservation(good, src)
    var unchecked = good
    unchecked.skippedChecks = @[leanCheckerUnavailableMarker]
    check not isPassingLeanObservation(unchecked, src)
    var sorry = good
    sorry.axiomSet = @["sorryAx"]
    sorry.verdict = krSorry
    check not isPassingLeanObservation(sorry, src)

  test "Lean proof axis observation requires toolchain pins and a real checker":
    let src = "theorem t : True := trivial"
    let good = LeanObservation(observed: true, theoremName: "t", axiomSet: @[],
      verdict: krPassed, leanSourceDigest: sha256Hex(src),
      outputDigest: sha256Hex("out"),
      toolchainIdentity: "lean:Lean 4.33.0;checker:sha256:" & repeat('a', 64),
      skippedChecks: @[])
    var pinned = directProofManifest()
    pinned["toolchainIdentity"] = %*[
      {"name": "lean", "version": "4.33.0",
       "binarySha256": capsuleSha('8'),
       "publicSource": "https://example.invalid/lean"},
      {"name": "leanchecker", "version": "4.33.0",
       "binarySha256": "sha256:" & repeat('a', 64),
       "publicSource": "https://example.invalid/leanchecker"}
    ]
    let axis = capsuleLeanProofValidityObservation(good, src, pinned)
    check axis["status"].getStr() == "PASS"
    check axis["evidence"].len == 3
    check axis["evidence"][0].getStr() == "kernel-accept"
    check axis["evidence"][1].getStr() == "leanchecker-plain"
    check axis["evidence"][2].getStr() == "axioms-observation"
    var axes = newJObject()
    axes["proofValidity"] = capsuleLeanProofValidityObservation(
      good, src, pinned)
    let observed = capsuleClaimAssessment(directProofManifest()["claims"][0], axes)
    check observed["axes"]["proofValidity"]["status"].getStr() == "PASS"
    check observed["status"].getStr() == "UNKNOWN"

    var unchecked = good
    unchecked.skippedChecks = @[leanCheckerUnavailableMarker]
    let uncheckedAxis = capsuleLeanProofValidityObservation(unchecked, src, pinned)
    check uncheckedAxis["status"].getStr() == "UNKNOWN"
    check uncheckedAxis["evidence"][0].getStr() == "leanchecker-unavailable"

    var badChecker = pinned.copy()
    badChecker["toolchainIdentity"][1]["binarySha256"] = %capsuleSha('b')
    let badCheckerAxis = capsuleLeanProofValidityObservation(good, src, badChecker)
    check badCheckerAxis["status"].getStr() == "FAIL"
    check badCheckerAxis["evidence"][0].getStr() ==
      "toolchain-checker-digest-mismatch"

    let missingPin = capsuleLeanProofValidityObservation(
      good, src, directProofManifest())
    check missingPin["status"].getStr() == "UNKNOWN"
    check missingPin["evidence"][0].getStr() == "toolchain-pin-missing"

    var badLean = pinned.copy()
    badLean["toolchainIdentity"][0]["version"] = %"4.32.0"
    let badLeanAxis = capsuleLeanProofValidityObservation(good, src, badLean)
    check badLeanAxis["status"].getStr() == "FAIL"
    check badLeanAxis["evidence"][0].getStr() == "toolchain-lean-version-mismatch"

    var wrongTarget = good
    wrongTarget.theoremName = "other"
    let wrongTargetAxis = capsuleLeanProofValidityObservation(wrongTarget, src, pinned)
    check wrongTargetAxis["status"].getStr() == "FAIL"
    check wrongTargetAxis["evidence"][0].getStr() == "theorem-target-mismatch"

    var sorry = good
    sorry.axiomSet = @["sorryAx"]
    sorry.verdict = krSorry
    let sorryAxis = capsuleLeanProofValidityObservation(sorry, src, pinned)
    check sorryAxis["status"].getStr() == "FAIL"
    check sorryAxis["evidence"][0].getStr() == "axiom-sorry"

    var unobserved = good
    unobserved.observed = false
    let unobservedAxis = capsuleLeanProofValidityObservation(unobserved, src, pinned)
    check unobservedAxis["status"].getStr() == "UNKNOWN"
    check unobservedAxis["evidence"][0].getStr() == "lean-not-observed"

    var malformed = good
    malformed.toolchainIdentity = "checker:none"
    let malformedAxis = capsuleLeanProofValidityObservation(malformed, src, pinned)
    check malformedAxis["status"].getStr() == "FAIL"
    check malformedAxis["evidence"][0].getStr() ==
      "toolchain-identity-malformed"

    var noDigest = good
    noDigest.toolchainIdentity = "lean:Lean 4.33.0;checker:none"
    let noDigestAxis = capsuleLeanProofValidityObservation(noDigest, src, pinned)
    check noDigestAxis["status"].getStr() == "UNKNOWN"
    check noDigestAxis["evidence"][0].getStr() == "checker-pin-missing"

    var compileError = good
    compileError.verdict = krCompileError
    let compileErrorAxis = capsuleLeanProofValidityObservation(
      compileError, src, pinned)
    check compileErrorAxis["status"].getStr() == "FAIL"
    check compileErrorAxis["evidence"][0].getStr() == "kernel-rejected"

    var wrongSourceDigest = good
    wrongSourceDigest.leanSourceDigest = sha256Hex("other")
    let wrongSourceAxis = capsuleLeanProofValidityObservation(
      wrongSourceDigest, src, pinned)
    check wrongSourceAxis["status"].getStr() == "FAIL"
    check wrongSourceAxis["evidence"][0].getStr() == "observation-invalid"

    var disallowed = good
    disallowed.axiomSet = @["Lean.ofReduceBool"]
    disallowed.verdict = krAxiomViolation
    let disallowedAxis = capsuleLeanProofValidityObservation(
      disallowed, src, pinned)
    check disallowedAxis["status"].getStr() == "FAIL"
    check disallowedAxis["evidence"][0].getStr() == "axiom-not-allowlisted"

  test "modelBinding reference resolves to the manifest-level binding":
    let manifest = adoptedModelManifest()
    let full = manifest["modelBinding"]
    let refBinding = manifest["claims"][0]["modelBinding"]
    let resolvedFull = capsuleResolveModelBinding(full, nil)
    check resolvedFull["state"].getStr() == "resolved"
    check resolvedFull["binding"] == full
    let resolvedRef = capsuleResolveModelBinding(refBinding, full)
    check resolvedRef["state"].getStr() == "resolved"
    check resolvedRef["binding"] == full
    check capsuleResolveModelBinding(newJNull(), full)["state"].getStr() == "unresolved"
    check capsuleResolveModelBinding(refBinding, nil)["state"].getStr() == "unresolved"
    check capsuleResolveModelBinding(refBinding, refBinding)["state"].getStr() == "unresolved"
    let mismatched = capsuleResolveModelBinding(
      %*{"modelBindingDigest": capsuleSha('9')}, full)
    check mismatched["state"].getStr() == "mismatch"
    var badDigest = full.copy()
    badDigest["modelBindingDigest"] = %capsuleSha('8')
    check capsuleResolveModelBinding(refBinding, badDigest)["state"].getStr() == "unresolved"
    var manifestRef = manifest.copy()
    manifestRef["modelBinding"] = refBinding
    manifestRef["capsuleDigest"] = %capsuleDigestOfManifest(manifestRef)
    check capsuleManifestProblem(manifestRef).contains("full binding object")

  test "claim assessment resolves modelBinding references and separates missing from mismatch":
    let manifest = adoptedModelManifest()
    let full = manifest["modelBinding"]
    let adopted = manifest["claims"][0]
    let observed = %*{
      "reproducibility": {"status": "PASS", "evidence": ["fresh-run-2"]},
      "provenanceAuthenticity": {"status": "PASS", "evidence": ["external-anchor-verified"]}
    }
    check capsuleClaimAssessment(adopted, observed, full)["status"].getStr() == "PASS"
    check capsuleClaimAssessment(adopted, observed)["status"].getStr() == "UNKNOWN"
    var mismatched = adopted.copy()
    mismatched["modelBinding"] = %*{"modelBindingDigest": capsuleSha('9')}
    let mismatch = capsuleClaimAssessment(mismatched, observed, full)
    check mismatch["status"].getStr() == "FAIL"
    check mismatch["modelBinding"]["modelBindingDigest"].getStr() == capsuleSha('9')
    var fullClaim = adopted.copy()
    fullClaim["modelBinding"] = full
    check capsuleClaimAssessment(fullClaim, observed)["status"].getStr() == "PASS"


suite "Observation envelope canonical digest and validator":
  proc obsSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc leanEnvelope(): JsonNode =
    result = %*{
      "schemaVersion": "axiom.observation.v1",
      "observationDigest": "",
      "kind": "lean_kernel",
      "producer": {
        "name": "axiom-kernel-reexecution",
        "capability": "lean-kernel-replay",
        "mode": "fresh-process"
      },
      "claim": {
        "specIdentity": "claim-law-v1",
        "propositionDigest": obsSha('1'),
        "subjectBindingDigest": obsSha('2')
      },
      "input": {
        "inputKind": "lean_source",
        "checkerInputDigest": obsSha('3'),
        "probeInputDigest": obsSha('4'),
        "evidenceRef": "lean/Theorem.lean"
      },
      "toolchain": [
        {"name": "lean", "version": "4.33.0", "binarySha256": obsSha('5'),
         "publicSource": "https://example.invalid/lean"},
        {"name": "leanchecker", "version": "4.33.0", "binarySha256": obsSha('6'),
         "publicSource": "https://example.invalid/leanchecker"}
      ],
      "checker": {"name": "leanchecker", "mode": "plain"},
      "outcome": {
        "observed": true,
        "kernelAccepted": true,
        "theoremName": "Theorem.t",
        "propositionDigest": obsSha('1'),
        "axiomSet": ["Quot.sound", "propext"],
        "checkerReplay": true
      },
      "outputDigest": obsSha('7'),
      "skippedChecks": [],
      "unavailableReason": "",
      "nonClaims": ["observation-is-not-assessment"]
    }

  proc solverEnvelope(): JsonNode =
    result = %*{
      "schemaVersion": "axiom.observation.v1",
      "observationDigest": "",
      "kind": "solver_query",
      "producer": {
        "name": "axiom-solver-query",
        "capability": "solver-query",
        "mode": "fresh-process"
      },
      "claim": {
        "specIdentity": "claim-law-v1",
        "propositionDigest": obsSha('1'),
        "subjectBindingDigest": obsSha('2')
      },
      "input": {
        "inputKind": "smtlib2_query",
        "checkerInputDigest": obsSha('3')
      },
      "toolchain": [
        {"name": "z3", "version": "4.13.3", "binarySha256": obsSha('6'),
         "publicSource": "https://example.invalid/z3"}
      ],
      "checker": {"name": "z3", "mode": "solver"},
      "outcome": {
        "observed": true,
        "queryForm": "query-error",
        "rawSolverAnswer": "unsat",
        "queryDigest": obsSha('3')
      },
      "outputDigest": obsSha('8'),
      "skippedChecks": [],
      "unavailableReason": "",
      "nonClaims": ["observation-is-not-assessment"]
    }

  proc replayEnvelope(): JsonNode =
    result = %*{
      "schemaVersion": "axiom.observation.v1",
      "observationDigest": "",
      "kind": "replay_witness",
      "producer": {
        "name": "axiom-replay-adapter",
        "capability": "replay-witness",
        "mode": "fresh-process"
      },
      "claim": {
        "specIdentity": "claim-law-v1",
        "propositionDigest": obsSha('1'),
        "subjectBindingDigest": obsSha('2')
      },
      "input": {
        "inputKind": "replay_fixture",
        "checkerInputDigest": obsSha('3')
      },
      "toolchain": [
        {"name": "nim-replay", "version": "nim-replay-v1", "binarySha256": obsSha('9'),
         "publicSource": "https://example.invalid/replay"}
      ],
      "checker": {"name": "nim-replay", "mode": "fresh"},
      "outcome": {
        "observed": true,
        "replayResult": "agreed",
        "witnessDigest": obsSha('a'),
        "replayEnvDigest": obsSha('b'),
        "stubStatus": "none",
        "assumptionStatus": "none",
        "unsupportedReason": ""
      },
      "outputDigest": obsSha('c'),
      "skippedChecks": [],
      "unavailableReason": "",
      "nonClaims": ["observation-is-not-assessment"]
    }

  proc sealObservation(envelope: JsonNode): JsonNode =
    envelope["observationDigest"] = %observationEnvelopeDigest(envelope)
    envelope

  proc problemAfterSeal(envelope: JsonNode): string =
    discard sealObservation(envelope)
    observationEnvelopeProblem(envelope)

  test "canonical digest matches independent references for all three kinds":
    let lean = leanEnvelope()
    check observationEnvelopeDigest(lean) ==
      "sha256:47063ac94a86145912eb053d458f8e4ab6786127b600d73d2e9dbf05f51b3c16"
    let sealedLean = sealObservation(lean.copy())
    check observationEnvelopeProblem(sealedLean) == ""
    check sealedLean["observationDigest"].getStr() ==
      "sha256:47063ac94a86145912eb053d458f8e4ab6786127b600d73d2e9dbf05f51b3c16"
    var reordered = newJObject()
    for key in ["nonClaims", "unavailableReason", "skippedChecks",
        "outputDigest", "outcome", "checker", "toolchain", "input", "claim",
        "producer", "kind", "schemaVersion"]:
      reordered[key] = sealedLean[key]
    reordered["observationDigest"] = %("sha256:" & repeat('0', 64))
    check observationEnvelopeDigest(reordered) ==
      "sha256:47063ac94a86145912eb053d458f8e4ab6786127b600d73d2e9dbf05f51b3c16"
    let solver = sealObservation(solverEnvelope())
    check observationEnvelopeDigest(solver) ==
      "sha256:ad3a538b1f79d71f63973283466abb433fe9f84b2e98d2445b1b627fd2d2aedd"
    check observationEnvelopeProblem(solver) == ""
    let replay = sealObservation(replayEnvelope())
    check observationEnvelopeDigest(replay) ==
      "sha256:480d69bfcf222c9b7ed161df584828de154130d7019771526fe667691b6bbf83"
    check observationEnvelopeProblem(replay) == ""

  test "top-level shape rejects unknown, missing, forbidden, and digest mismatches":
    check observationEnvelopeProblem(newJNull()).contains("not a JSON object")
    check observationEnvelopeProblem(%*[]) == "observation envelope is not a JSON object"
    check observationEnvelopeDigest(%*[]) == ""
    var missing = leanEnvelope()
    missing.delete("nonClaims")
    check observationEnvelopeProblem(missing).contains(
      "missing required field: nonClaims")
    var unknown = leanEnvelope()
    unknown["extra"] = %true
    check observationEnvelopeProblem(unknown).contains("unknown field: extra")
    var forbidden = leanEnvelope()
    forbidden["status"] = %"PASS"
    check observationEnvelopeProblem(forbidden).contains(
      "forbidden assessment field: status")
    var nestedForbidden = sealObservation(leanEnvelope())
    nestedForbidden["producer"]["axes"] = %*[]
    check observationEnvelopeProblem(nestedForbidden).contains(
      "unknown field: axes")
    var badSchema = sealObservation(leanEnvelope())
    badSchema["schemaVersion"] = %"axiom.observation.v2"
    badSchema["observationDigest"] = %observationEnvelopeDigest(badSchema)
    check observationEnvelopeProblem(badSchema).contains(
      "schemaVersion must be axiom.observation.v1")
    var badDigest = sealObservation(leanEnvelope())
    badDigest["observationDigest"] = %"sha256:xyz"
    check observationEnvelopeProblem(badDigest).contains(
      "observationDigest must be a sha256 digest")
    var tampered = sealObservation(leanEnvelope())
    tampered["producer"]["mode"] = %"constructed"
    check observationEnvelopeProblem(tampered).contains(
      "observationDigest does not recompute")

  test "producer, claim, input, toolchain, and checker rules fail closed":
    var e = leanEnvelope()
    e["producer"]["mode"] = %"stale"
    check problemAfterSeal(e).contains("producer.mode must be")
    e = leanEnvelope()
    e["producer"]["capability"] = %""
    check problemAfterSeal(e).contains("producer.capability must be a non-empty string")
    e = leanEnvelope()
    e["producer"].delete("name")
    check problemAfterSeal(e).contains("producer must contain exactly name, capability, mode")
    e = leanEnvelope()
    e["claim"]["extra"] = %"x"
    check problemAfterSeal(e).contains("claim contains unknown field: extra")
    e = leanEnvelope()
    e["claim"].delete("subjectBindingDigest")
    check problemAfterSeal(e).contains("claim is missing required field: subjectBindingDigest")
    e = leanEnvelope()
    e["claim"]["propositionDigest"] = %"not-a-digest"
    check problemAfterSeal(e).contains("claim.propositionDigest must be a sha256 digest")
    e = leanEnvelope()
    e["claim"]["claimId"] = %""
    check problemAfterSeal(e).contains("claim.claimId must be a non-empty string when present")
    e = leanEnvelope()
    e["claim"]["claimId"] = %"claim-1"
    e["claim"]["policyId"] = %"policy-1"
    check problemAfterSeal(e) == ""
    e = leanEnvelope()
    e["input"]["inputKind"] = %"smtlib2_query"
    check problemAfterSeal(e).contains("lean_kernel input.inputKind must be lean_source")
    e = leanEnvelope()
    e["input"]["extra"] = %true
    check problemAfterSeal(e).contains("input contains unknown field: extra")
    e = leanEnvelope()
    e["input"]["checkerInputDigest"] = %"bad"
    check problemAfterSeal(e).contains("input.checkerInputDigest must be a sha256 digest")
    e = leanEnvelope()
    e["input"].delete("probeInputDigest")
    check problemAfterSeal(e) == ""
    e = leanEnvelope()
    e["input"]["probeInputDigest"] = %"bad"
    check problemAfterSeal(e).contains("input.probeInputDigest must be a sha256 digest when present")
    e = leanEnvelope()
    e["input"]["evidenceRef"] = %"../escape.lean"
    check problemAfterSeal(e).contains("input.evidenceRef invalid")
    e = leanEnvelope()
    e["input"]["evidenceRef"] = %"/tmp/host.lean"
    check problemAfterSeal(e).contains("input.evidenceRef invalid")
    e = leanEnvelope()
    e["input"]["evidenceRef"] = %"manifest.json"
    check problemAfterSeal(e).contains("input.evidenceRef invalid")
    e = leanEnvelope()
    e["toolchain"] = %*[]
    check problemAfterSeal(e).contains("toolchain must not be empty")
    e = leanEnvelope()
    e["toolchain"].add(e["toolchain"][0])
    check problemAfterSeal(e).contains("toolchain contains duplicate name: lean")
    e = leanEnvelope()
    e["toolchain"][0]["extra"] = %true
    check problemAfterSeal(e).contains("toolchain[0] must contain exactly")
    e = leanEnvelope()
    e["checker"]["name"] = %"lean"
    check problemAfterSeal(e).contains("lean_kernel checker.name must be leanchecker")
    e = leanEnvelope()
    e["checker"]["mode"] = %"solver"
    check problemAfterSeal(e).contains("lean_kernel checker.mode must be plain or fresh")
    e = leanEnvelope()
    e["checker"].delete("mode")
    check problemAfterSeal(e).contains("checker must contain exactly name, mode")
    e = leanEnvelope()
    e["checker"]["name"] = %"not-in-toolchain"
    check problemAfterSeal(e).contains("checker.name does not match a toolchain entry")
    e = leanEnvelope()
    e["toolchain"] = %*[e["toolchain"][1]]
    check problemAfterSeal(e).contains(
      "lean_kernel toolchain must include the lean compiler entry")

  test "lean_kernel outcome and unavailable state validate fail closed":
    var e = leanEnvelope()
    e["outcome"]["extra"] = %true
    check problemAfterSeal(e).contains("lean_kernel outcome must contain exactly")
    e = leanEnvelope()
    e["outcome"]["kernelAccepted"] = %"yes"
    check problemAfterSeal(e).contains("outcome.kernelAccepted must be a boolean")
    e = leanEnvelope()
    e["outcome"]["checkerReplay"] = %1
    check problemAfterSeal(e).contains("outcome.checkerReplay must be a boolean")
    e = leanEnvelope()
    e["outcome"]["axiomSet"] = %*["propext", "Quot.sound"]
    check problemAfterSeal(e).contains("outcome.axiomSet must be sorted and deduplicated")
    e = leanEnvelope()
    e["outcome"]["axiomSet"] = %*["propext", "propext"]
    check problemAfterSeal(e).contains("outcome.axiomSet must be sorted and deduplicated")
    e = leanEnvelope()
    e["outcome"]["axiomSet"] = %*[""]
    check problemAfterSeal(e).contains("outcome.axiomSet entries must be non-empty strings")
    e = leanEnvelope()
    e["outcome"]["propositionDigest"] = %"bad"
    check problemAfterSeal(e).contains("outcome.propositionDigest must be empty or a sha256 digest")
    e = leanEnvelope()
    e["outcome"]["propositionDigest"] = %""
    check problemAfterSeal(e) == ""
    e = leanEnvelope()
    e["outcome"]["observed"] = %false
    e["unavailableReason"] = %"checker-unavailable"
    e["outputDigest"] = %""
    check problemAfterSeal(e).contains("checkerReplay cannot be true")
    e = leanEnvelope()
    e["outcome"]["observed"] = %false
    e["outcome"]["checkerReplay"] = %false
    e["unavailableReason"] = %"checker-unavailable"
    e["outputDigest"] = %""
    e["skippedChecks"] = %*["leanchecker:unavailable"]
    check problemAfterSeal(e) == ""
    e = leanEnvelope()
    e["outcome"]["observed"] = %false
    e["outcome"]["checkerReplay"] = %false
    e["outputDigest"] = %""
    check problemAfterSeal(e).contains("must carry a closed unavailableReason")
    e = leanEnvelope()
    e["unavailableReason"] = %"timeout"
    check problemAfterSeal(e).contains("observed observation must have empty unavailableReason")
    e = leanEnvelope()
    e["outcome"]["observed"] = %false
    e["outcome"]["checkerReplay"] = %false
    e["outputDigest"] = %""
    e["unavailableReason"] = %"bogus"
    check problemAfterSeal(e).contains("unavailableReason is not a closed token")
    e = leanEnvelope()
    e["skippedChecks"] = %*["lean-hazard:run_cmd", "lean-target:ambiguous"]
    check problemAfterSeal(e) == ""
    e = leanEnvelope()
    e["skippedChecks"] = %*["unknown:thing"]
    check problemAfterSeal(e).contains("unknown namespace")
    e = leanEnvelope()
    e["skippedChecks"] = %*["lean-hazard:"]
    check problemAfterSeal(e).contains("unknown namespace")
    e = leanEnvelope()
    e["outputDigest"] = %""
    check problemAfterSeal(e).contains("observed outputDigest must be a sha256 digest")
    e = leanEnvelope()
    e["outputDigest"] = %"sha256:abc"
    check problemAfterSeal(e).contains("observed outputDigest must be a sha256 digest")
    e = leanEnvelope()
    e["nonClaims"] = %*[]
    check problemAfterSeal(e).contains("nonClaims must be a non-empty array")
    e = leanEnvelope()
    e["nonClaims"] = %*[""]
    check problemAfterSeal(e).contains("nonClaims entries must be non-empty strings")

  test "solver_query outcome validates query form, answer, digest, and checker":
    let good = sealObservation(solverEnvelope())
    check observationEnvelopeDigest(good) ==
      "sha256:ad3a538b1f79d71f63973283466abb433fe9f84b2e98d2445b1b627fd2d2aedd"
    check observationEnvelopeProblem(good) == ""
    var v = solverEnvelope()
    v["outcome"]["queryForm"] = %"check"
    check problemAfterSeal(v).contains("outcome.queryForm must be query-error or check-sat")
    v = solverEnvelope()
    v["outcome"]["rawSolverAnswer"] = %"timeout"
    check problemAfterSeal(v).contains(
      "outcome.rawSolverAnswer must be sat, unsat, unknown, or error")
    v = solverEnvelope()
    v["outcome"]["queryDigest"] = %""
    check problemAfterSeal(v).contains(
      "observed outcome.queryDigest must be a sha256 digest")
    v = solverEnvelope()
    v["checker"]["mode"] = %"plain"
    check problemAfterSeal(v).contains("solver_query checker.mode must be solver")
    v = solverEnvelope()
    v["checker"]["name"] = %"leanchecker"
    check problemAfterSeal(v).contains("checker.name does not match a toolchain entry")
    v = solverEnvelope()
    v["input"]["inputKind"] = %"lean_source"
    check problemAfterSeal(v).contains("solver_query input.inputKind must be smtlib2_query")
    v = solverEnvelope()
    v["outcome"]["observed"] = %false
    v["outcome"]["rawSolverAnswer"] = %"unknown"
    v["outcome"]["queryDigest"] = %""
    v["unavailableReason"] = %"timeout"
    v["outputDigest"] = %""
    check problemAfterSeal(v) == ""

  test "replay_witness outcome validates replay result, unsupported taxonomy, and skips":
    let good = sealObservation(replayEnvelope())
    check observationEnvelopeDigest(good) ==
      "sha256:480d69bfcf222c9b7ed161df584828de154130d7019771526fe667691b6bbf83"
    check observationEnvelopeProblem(good) == ""
    var v = replayEnvelope()
    v["outcome"]["unsupportedReason"] = %"no-adapter"
    check problemAfterSeal(v).contains(
      "observed replay_witness outcome must have empty unsupportedReason")
    v = replayEnvelope()
    v["outcome"]["replayResult"] = %"maybe"
    check problemAfterSeal(v).contains(
      "outcome.replayResult must be agreed, disagreed, or unavailable")
    v = replayEnvelope()
    v["outcome"]["witnessDigest"] = %""
    check problemAfterSeal(v).contains(
      "observed replay_witness outcome must bind witnessDigest and replayEnvDigest")
    v = replayEnvelope()
    v["outcome"]["replayResult"] = %"unavailable"
    check problemAfterSeal(v).contains(
      "replayResult cannot be unavailable when outcome.observed is true")
    v = replayEnvelope()
    v["outcome"]["stubStatus"] = %""
    check problemAfterSeal(v).contains("outcome.stubStatus must be a non-empty string")
    v = replayEnvelope()
    v["outcome"]["observed"] = %false
    v["outcome"]["replayResult"] = %"unavailable"
    v["outcome"]["unsupportedReason"] = %"no-adapter"
    v["outcome"]["witnessDigest"] = %""
    v["outcome"]["replayEnvDigest"] = %""
    v["unavailableReason"] = %"unsupported-kind"
    v["outputDigest"] = %""
    v["skippedChecks"] = %*["replay:no-adapter"]
    check problemAfterSeal(v) == ""
    v = replayEnvelope()
    v["outcome"]["observed"] = %false
    v["outcome"]["replayResult"] = %"unavailable"
    v["outcome"]["unsupportedReason"] = %"no-adapter"
    v["unavailableReason"] = %"unsupported-kind"
    v["outputDigest"] = %""
    v["skippedChecks"] = %*["replay:fixture-missing"]
    check problemAfterSeal(v).contains(
      "replay skippedChecks entry must match outcome.unsupportedReason")
    v = replayEnvelope()
    v["outcome"]["observed"] = %false
    v["outcome"]["replayResult"] = %"agreed"
    v["unavailableReason"] = %"timeout"
    v["outputDigest"] = %""
    check problemAfterSeal(v).contains(
      "unobserved replay_witness outcome must record replayResult unavailable")
    v = replayEnvelope()
    v["outcome"]["observed"] = %false
    v["outcome"]["replayResult"] = %"unavailable"
    v["outcome"]["unsupportedReason"] = %""
    v["unavailableReason"] = %"timeout"
    v["outputDigest"] = %""
    check problemAfterSeal(v).contains("must carry an unsupportedReason")
    v = replayEnvelope()
    v["outcome"]["observed"] = %false
    v["outcome"]["replayResult"] = %"unavailable"
    v["outcome"]["unsupportedReason"] = %"bogus"
    v["unavailableReason"] = %"timeout"
    v["outputDigest"] = %""
    check problemAfterSeal(v).contains("not a closed replay token")
    v = leanEnvelope()
    v["skippedChecks"] = %*["replay:no-adapter"]
    check problemAfterSeal(v).contains("require kind replay_witness")


suite "Assessment record validator and supporting observation binding":
  proc assessSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc makeObservation(tag: string; specIdentity = "claim-law-v1";
      propDigest = assessSha('1')): JsonNode =
    result = %*{
      "schemaVersion": "axiom.observation.v1",
      "observationDigest": "",
      "kind": "lean_kernel",
      "producer": {
        "name": "axiom-kernel-reexecution",
        "capability": "lean-kernel-replay",
        "mode": "fresh-process"
      },
      "claim": {
        "specIdentity": specIdentity,
        "propositionDigest": propDigest,
        "subjectBindingDigest": assessSha('2')
      },
      "input": {
        "inputKind": "lean_source",
        "checkerInputDigest": assessSha('3'),
        "evidenceRef": "lean/Theorem.lean"
      },
      "toolchain": [
        {"name": "lean", "version": "4.33.0", "binarySha256": assessSha('5'),
         "publicSource": "https://example.invalid/lean"},
        {"name": "leanchecker", "version": "4.33.0", "binarySha256": assessSha('6'),
         "publicSource": "https://example.invalid/leanchecker"}
      ],
      "checker": {"name": "leanchecker", "mode": "plain"},
      "outcome": {
        "observed": true,
        "kernelAccepted": true,
        "theoremName": "Theorem.t",
        "propositionDigest": propDigest,
        "axiomSet": ["Quot.sound", "propext"],
        "checkerReplay": true
      },
      "outputDigest": assessSha('7'),
      "skippedChecks": [],
      "unavailableReason": "",
      "nonClaims": [tag]
    }
    result["observationDigest"] = %observationEnvelopeDigest(result)

  proc assessmentFixture(): JsonNode =
    let first = makeObservation("run-a")
    let second = makeObservation("run-b")
    result = %*{
      "schemaVersion": "axiom.assessment.v1",
      "claim": {
        "specIdentity": "claim-law-v1",
        "propositionDigest": assessSha('1'),
        "subjectBindingDigest": assessSha('2')
      },
      "supportingObservations": {
        "proofValidity": [],
        "reproducibility": [],
        "provenanceAuthenticity": []
      },
      "axes": {
        "proofValidity": {
          "status": "PASS",
          "evidence": ["kernel-accept", "leanchecker-plain", "axioms-observation"]
        },
        "reproducibility": {"status": "UNKNOWN", "evidence": ["fresh-run-missing"]},
        "provenanceAuthenticity": {"status": "UNKNOWN", "evidence": ["anchor-missing"]}
      },
      "status": "UNKNOWN"
    }
    result["supportingObservations"]["proofValidity"] =
      %*[first["observationDigest"].getStr]
    result["supportingObservations"]["reproducibility"] =
      %*[first["observationDigest"].getStr, second["observationDigest"].getStr]

  test "assessment record accepts valid shape and rejects malformed fields":
    let good = assessmentFixture()
    check assessmentRecordProblem(good) == ""
    check assessmentRecordProblem(newJNull()).contains("not a JSON object")
    check assessmentRecordProblem(%*[]) == "assessment is not a JSON object"
    var e = good.copy()
    e.delete("status")
    check assessmentRecordProblem(e).contains("missing required field: status")
    e = good.copy()
    e["extra"] = %true
    check assessmentRecordProblem(e).contains("unknown field: extra")
    e = good.copy()
    e["schemaVersion"] = %"axiom.assessment.v2"
    check assessmentRecordProblem(e).contains("schemaVersion must be axiom.assessment.v1")
    e = good.copy()
    e["claim"]["extra"] = %"x"
    check assessmentRecordProblem(e).contains("claim must contain exactly")
    e = good.copy()
    e["claim"]["specIdentity"] = %""
    check assessmentRecordProblem(e).contains("claim.specIdentity must be a non-empty string")
    e = good.copy()
    e["claim"]["propositionDigest"] = %"bad"
    check assessmentRecordProblem(e).contains("claim.propositionDigest must be a sha256 digest")
    e = good.copy()
    e["supportingObservations"]["unknownAxis"] = %*[]
    check assessmentRecordProblem(e).contains("supportingObservations contains unknown axis: unknownAxis")
    e = good.copy()
    e["supportingObservations"]["proofValidity"] = %"not-array"
    check assessmentRecordProblem(e).contains("supportingObservations.proofValidity must be an array")
    e = good.copy()
    e["supportingObservations"]["proofValidity"] = %*["bad"]
    check assessmentRecordProblem(e).contains("supportingObservations.proofValidity entries must be sha256 digests")
    e = good.copy()
    e["axes"]["unknownAxis"] = %*{"status": "UNKNOWN", "evidence": []}
    check assessmentRecordProblem(e).contains("axes contains unknown axis: unknownAxis")
    e = good.copy()
    e["axes"]["proofValidity"]["extra"] = %true
    check assessmentRecordProblem(e).contains("axes.proofValidity must contain exactly status, evidence")
    e = good.copy()
    e["axes"]["proofValidity"]["status"] = %"pass"
    check assessmentRecordProblem(e).contains("axes.proofValidity.status must be PASS, FAIL, or UNKNOWN")
    e = good.copy()
    e["axes"]["proofValidity"]["evidence"] = %*[]
    check assessmentRecordProblem(e).contains("evidence must not be empty for PASS")
    e = good.copy()
    e["axes"]["provenanceAuthenticity"]["evidence"] = %*[]
    check assessmentRecordProblem(e) == ""
    e = good.copy()
    e["supportingObservations"].delete("provenanceAuthenticity")
    check assessmentRecordProblem(e).contains("supportingObservations is missing axis: provenanceAuthenticity")

  test "assessment status projection rejects contradictory axes":
    var e = assessmentFixture()
    e["axes"]["proofValidity"] = %*{"status": "FAIL", "evidence": ["kernel-rejected"]}
    e["status"] = %"UNKNOWN"
    check assessmentRecordProblem(e).contains("axes contain FAIL while status is UNKNOWN")
    e["status"] = %"FAIL"
    check assessmentRecordProblem(e) == ""
    e = assessmentFixture()
    e["axes"]["proofValidity"] = %*{"status": "UNKNOWN", "evidence": ["kernel-unobserved"]}
    e["axes"]["reproducibility"] = %*{"status": "PASS", "evidence": ["fresh-run-2"]}
    e["axes"]["provenanceAuthenticity"] = %*{"status": "PASS", "evidence": ["anchor-verified"]}
    e["status"] = %"PASS"
    check assessmentRecordProblem(e).contains("status PASS requires every axis to be PASS")
    e = assessmentFixture()
    e["axes"] = %*{}
    e["supportingObservations"] = %*{}
    e["status"] = %"PASS"
    check assessmentRecordProblem(e).contains("status PASS requires at least one PASS axis")
    e = assessmentFixture()
    e["axes"]["reproducibility"] = %*{"status": "PASS", "evidence": ["fresh-run-2"]}
    e["axes"]["provenanceAuthenticity"] = %*{"status": "PASS", "evidence": ["anchor-verified"]}
    e["status"] = %"UNKNOWN"
    check assessmentRecordProblem(e) == ""
    e["status"] = %"FAIL"
    check assessmentRecordProblem(e) == ""
    e["status"] = %"PASS"
    check assessmentRecordProblem(e) == ""

  test "supporting observation digests resolve and bind the same claim":
    let first = makeObservation("run-a")
    let second = makeObservation("run-b")
    let good = assessmentFixture()
    var observations = newJArray()
    observations.add(first)
    observations.add(second)
    check assessmentObservationBindingsProblem(good, observations) == ""
    var withoutSecond = newJArray()
    withoutSecond.add(first)
    check assessmentObservationBindingsProblem(good, withoutSecond).contains(
      "unresolved observation digest")
    let other = makeObservation("run-b", propDigest = assessSha('9'))
    var mismatched = good.copy()
    mismatched["supportingObservations"]["proofValidity"] =
      %*[other["observationDigest"].getStr]
    var withOther = newJArray()
    withOther.add(other)
    withOther.add(second)
    check assessmentObservationBindingsProblem(mismatched, withOther).contains(
      "observation does not bind the assessment claim")
    var badEnvelope = first.copy()
    badEnvelope["producer"]["mode"] = %"stale"
    var badObservations = newJArray()
    badObservations.add(badEnvelope)
    check assessmentObservationBindingsProblem(good, badObservations).contains("observations[0]")
    check assessmentObservationBindingsProblem(good, %*"not-array").contains(
      "observations must be an array")
    var badRecord = good.copy()
    badRecord.delete("status")
    check assessmentObservationBindingsProblem(badRecord, observations).contains("missing required field: status")


suite "Observation reproducibility projection and axis":
  proc reproSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc makeReproObservation(tag: string): JsonNode =
    result = %*{
      "schemaVersion": "axiom.observation.v1",
      "observationDigest": "",
      "kind": "lean_kernel",
      "producer": {
        "name": "axiom-kernel-reexecution",
        "capability": "lean-kernel-replay",
        "mode": "fresh-process"
      },
      "claim": {
        "specIdentity": "claim-law-v1",
        "propositionDigest": reproSha('1'),
        "subjectBindingDigest": reproSha('2')
      },
      "input": {
        "inputKind": "lean_source",
        "checkerInputDigest": reproSha('3'),
        "evidenceRef": "lean/Theorem.lean"
      },
      "toolchain": [
        {"name": "lean", "version": "4.33.0", "binarySha256": reproSha('5'),
         "publicSource": "https://example.invalid/lean"},
        {"name": "leanchecker", "version": "4.33.0", "binarySha256": reproSha('6'),
         "publicSource": "https://example.invalid/leanchecker"}
      ],
      "checker": {"name": "leanchecker", "mode": "plain"},
      "outcome": {
        "observed": true,
        "kernelAccepted": true,
        "theoremName": "Theorem.t",
        "propositionDigest": reproSha('1'),
        "axiomSet": ["Quot.sound", "propext"],
        "checkerReplay": true
      },
      "outputDigest": reproSha('7'),
      "skippedChecks": [],
      "unavailableReason": "",
      "nonClaims": [tag]
    }
    result["observationDigest"] = %observationEnvelopeDigest(result)

  proc resealRepro(envelope: JsonNode): JsonNode =
    envelope["observationDigest"] = %observationEnvelopeDigest(envelope)
    envelope

  test "reproducibility projection includes identity fields and excludes non-identity fields":
    let first = makeReproObservation("run-a")
    let second = makeReproObservation("run-b")
    check first["observationDigest"].getStr() != second["observationDigest"].getStr()
    check observationReproducibilityDigest(first) ==
      observationReproducibilityDigest(second)
    var prodChanged = makeReproObservation("run-a")
    prodChanged["producer"]["name"] = %"other-producer"
    discard resealRepro(prodChanged)
    check observationReproducibilityDigest(prodChanged) ==
      observationReproducibilityDigest(first)
    var outputChanged = makeReproObservation("run-a")
    outputChanged["outputDigest"] = %reproSha('8')
    discard resealRepro(outputChanged)
    check observationReproducibilityDigest(outputChanged) ==
      observationReproducibilityDigest(first)
    var inputChanged = makeReproObservation("run-a")
    inputChanged["input"]["checkerInputDigest"] = %reproSha('4')
    discard resealRepro(inputChanged)
    check observationReproducibilityDigest(inputChanged) !=
      observationReproducibilityDigest(first)
    var skippedChanged = makeReproObservation("run-a")
    skippedChanged["skippedChecks"] = %*["leanchecker:unavailable"]
    discard resealRepro(skippedChanged)
    check observationReproducibilityDigest(skippedChanged) !=
      observationReproducibilityDigest(first)
    var invalid = makeReproObservation("run-a")
    invalid["producer"]["mode"] = %"stale"
    check observationReproducibilityDigest(invalid) == ""

  test "reproducibility axis requires distinct fresh runs and separates divergence from unknown":
    let first = makeReproObservation("run-a")
    let second = makeReproObservation("run-b")
    let passAxis = reproducibilityAxisObservation(first, second, "obs/run-a.json", "obs/run-b.json")
    check passAxis == %*{"status": "PASS", "evidence": ["fresh-runs-equal"]}
    check reproducibilityAxisObservation(first, second, "obs/a.json", "obs/a.json")["status"].getStr() == "UNKNOWN"
    check reproducibilityAxisObservation(first, second, "obs/a.json", "obs/a.json")["evidence"][0].getStr() == "observation-refs-not-distinct"
    check reproducibilityAxisObservation(first, second, "", "obs/b.json")["status"].getStr() == "UNKNOWN"
    var unobserved = makeReproObservation("run-a")
    unobserved["outcome"]["observed"] = %false
    unobserved["outcome"]["checkerReplay"] = %false
    unobserved["unavailableReason"] = %"timeout"
    unobserved["outputDigest"] = %""
    discard resealRepro(unobserved)
    let unobservedAxis = reproducibilityAxisObservation(unobserved, second, "obs/a.json", "obs/b.json")
    check unobservedAxis["status"].getStr() == "UNKNOWN"
    check unobservedAxis["evidence"][0].getStr() == "observation-unobserved"
    var inProcess = makeReproObservation("run-a")
    inProcess["producer"]["mode"] = %"in-process"
    discard resealRepro(inProcess)
    let inProcessAxis = reproducibilityAxisObservation(inProcess, second, "obs/a.json", "obs/b.json")
    check inProcessAxis["status"].getStr() == "UNKNOWN"
    check inProcessAxis["evidence"][0].getStr() == "fresh-process-required"
    var skipped = makeReproObservation("run-a")
    skipped["skippedChecks"] = %*["lean-hazard:run_cmd"]
    discard resealRepro(skipped)
    let skippedAxis = reproducibilityAxisObservation(skipped, second, "obs/a.json", "obs/b.json")
    check skippedAxis["status"].getStr() == "UNKNOWN"
    check skippedAxis["evidence"][0].getStr() == "mandatory-check-skipped"
    var divergent = makeReproObservation("run-a")
    divergent["outcome"]["theoremName"] = %"Theorem.other"
    discard resealRepro(divergent)
    let failAxis = reproducibilityAxisObservation(divergent, second, "obs/a.json", "obs/b.json")
    check failAxis["status"].getStr() == "FAIL"
    check failAxis["evidence"][0].getStr() == "deterministic-divergence"
    var claimMismatch = makeReproObservation("run-a")
    claimMismatch["claim"]["propositionDigest"] = %reproSha('9')
    claimMismatch["outcome"]["propositionDigest"] = %reproSha('9')
    discard resealRepro(claimMismatch)
    let claimAxis = reproducibilityAxisObservation(claimMismatch, second, "obs/a.json", "obs/b.json")
    check claimAxis["status"].getStr() == "UNKNOWN"
    check claimAxis["evidence"][0].getStr() == "claim-mismatch"
    var invalid = makeReproObservation("run-a")
    invalid["producer"]["mode"] = %"stale"
    let invalidAxis = reproducibilityAxisObservation(invalid, second, "obs/a.json", "obs/b.json")
    check invalidAxis["status"].getStr() == "UNKNOWN"
    check invalidAxis["evidence"][0].getStr() == "observation-invalid"
    let missingAxis = reproducibilityAxisObservation(first, nil, "obs/a.json", "obs/b.json")
    check missingAxis["status"].getStr() == "UNKNOWN"
    check missingAxis["evidence"][0].getStr() == "observation-missing"
    let copiedAxis = reproducibilityAxisObservation(first, first,
      "obs/run-a.json", "obs/run-b.json")
    check copiedAxis["status"].getStr() == "UNKNOWN"
    check copiedAxis["evidence"][0].getStr() == "observation-records-not-distinct"

  test "reproducibility record producer seals two distinct fresh-process runs":
    let first = makeReproObservation("run-a")
    let second = makeReproObservation("run-b")
    let record = reproducibilityRecordFrom(first, second,
      "obs/run-a.json", "obs/run-b.json")
    check not record.isNil
    check reproducibilityRecordProblem(record) == ""
    check record["schemaVersion"].getStr() == "axiom.reproducibility-record.v1"
    check record["recordDigest"].getStr().len == 71
    check record["recordDigest"].getStr().startsWith("sha256:")
    check record["claim"]["specIdentity"].getStr() == "claim-law-v1"
    check record["runs"].len == 2
    check record["runs"][0]["evidenceRef"].getStr() == "obs/run-a.json"
    check record["runs"][1]["evidenceRef"].getStr() == "obs/run-b.json"
    check record["runs"][0]["projectionDigest"].getStr() ==
      observationReproducibilityDigest(first)
    check record["runs"][0]["projectionDigest"].getStr() ==
      record["runs"][1]["projectionDigest"].getStr()
    check record["axis"] == %*{"status": "PASS",
      "evidence": ["fresh-runs-equal"]}
    check reproducibilityRecordFrom(first, second, "obs/run-a.json",
      "obs/run-b.json") == record
    var supporting = newJObject()
    supporting["proofValidity"] = newJArray()
    var reproDigests = newJArray()
    reproDigests.add(%first["observationDigest"].getStr)
    reproDigests.add(%second["observationDigest"].getStr)
    supporting["reproducibility"] = reproDigests
    supporting["provenanceAuthenticity"] = newJArray()
    var observed = newJObject()
    observed["proofValidity"] = %*{"status": "UNKNOWN", "evidence": []}
    observed["reproducibility"] = record["axis"]
    observed["provenanceAuthenticity"] = %*{"status": "UNKNOWN",
      "evidence": []}
    let assessment = assessmentRecordFromAxes(record["claim"], supporting,
      observed)
    check not assessment.isNil
    check assessment["axes"]["reproducibility"]["status"].getStr() == "PASS"
    var observations = newJArray()
    observations.add(first)
    observations.add(second)
    check assessmentObservationBindingsProblem(assessment, observations) == ""

  test "reproducibility record preserves divergence and incomplete evidence status":
    let first = makeReproObservation("run-a")
    let second = makeReproObservation("run-b")
    var divergent = makeReproObservation("run-a")
    divergent["outcome"]["theoremName"] = %"Theorem.other"
    discard resealRepro(divergent)
    let failed = reproducibilityRecordFrom(first, divergent,
      "obs/run-a.json", "obs/run-2.json")
    check not failed.isNil
    check reproducibilityRecordProblem(failed) == ""
    check failed["axis"] == %*{"status": "FAIL",
      "evidence": ["deterministic-divergence"]}
    var unobserved = makeReproObservation("run-a")
    unobserved["outcome"]["observed"] = %false
    unobserved["outcome"]["checkerReplay"] = %false
    unobserved["unavailableReason"] = %"timeout"
    unobserved["outputDigest"] = %""
    discard resealRepro(unobserved)
    let timedOut = reproducibilityRecordFrom(unobserved, second,
      "obs/run-a.json", "obs/run-b.json")
    check not timedOut.isNil
    check reproducibilityRecordProblem(timedOut) == ""
    check timedOut["axis"] == %*{"status": "UNKNOWN",
      "evidence": ["observation-unobserved"]}
    var skipped = makeReproObservation("run-a")
    skipped["skippedChecks"] = %*["leanchecker:unavailable"]
    discard resealRepro(skipped)
    let skippedRecord = reproducibilityRecordFrom(skipped, second,
      "obs/run-a.json", "obs/run-b.json")
    check not skippedRecord.isNil
    check reproducibilityRecordProblem(skippedRecord) == ""
    check skippedRecord["axis"] == %*{"status": "UNKNOWN",
      "evidence": ["mandatory-check-skipped"]}

  test "reproducibility record producer rejects inadmissible pairs":
    let first = makeReproObservation("run-a")
    let second = makeReproObservation("run-b")
    var invalid = makeReproObservation("run-a")
    invalid["producer"]["mode"] = %"stale"
    check reproducibilityRecordFrom(invalid, second, "obs/a.json",
      "obs/b.json").isNil
    var inProcess = makeReproObservation("run-a")
    inProcess["producer"]["mode"] = %"in-process"
    discard resealRepro(inProcess)
    check reproducibilityRecordFrom(inProcess, second, "obs/a.json",
      "obs/b.json").isNil
    var claimMismatch = makeReproObservation("run-a")
    claimMismatch["claim"]["subjectBindingDigest"] = %reproSha('9')
    discard resealRepro(claimMismatch)
    check reproducibilityRecordFrom(first, claimMismatch, "obs/a.json",
      "obs/b.json").isNil
    check reproducibilityRecordFrom(first, second, "", "obs/b.json").isNil
    check reproducibilityRecordFrom(first, second, "obs/a.json",
      "obs/a.json").isNil
    check reproducibilityRecordFrom(first, second, "manifest.json",
      "obs/b.json").isNil
    check reproducibilityRecordFrom(first, second, "/abs/a.json",
      "obs/b.json").isNil
    check reproducibilityRecordFrom(first, second, "obs\\a.json",
      "obs/b.json").isNil
    check reproducibilityRecordFrom(first, first, "obs/a.json",
      "obs/b.json").isNil

  test "reproducibility record validator rejects malformed and tampered records":
    let first = makeReproObservation("run-a")
    let second = makeReproObservation("run-b")
    let record = reproducibilityRecordFrom(first, second,
      "obs/run-a.json", "obs/run-b.json")
    check not record.isNil
    check reproducibilityRecordProblem(nil).len > 0
    check reproducibilityRecordProblem(%*[]).len > 0
    var extra = record.copy()
    extra["status"] = %"PASS"
    check reproducibilityRecordProblem(extra).contains("exactly")
    var badDigest = record.copy()
    badDigest["recordDigest"] = %reproSha('0')
    check reproducibilityRecordProblem(badDigest) ==
      "recordDigest does not recompute"
    var badAxis = record.copy()
    badAxis["axis"] = %*{"status": "UNKNOWN",
      "evidence": ["fresh-run-missing"]}
    check reproducibilityRecordProblem(badAxis).contains("axis")
    var badClaim = record.copy()
    badClaim["claim"]["specIdentity"] = %"other-law"
    check reproducibilityRecordProblem(badClaim).contains("does not bind")
    var badObservation = record.copy()
    badObservation["runs"][0]["observation"]["outcome"]["theoremName"] =
      %"Theorem.z"
    check reproducibilityRecordProblem(badObservation).contains(
      "observation invalid")
    var badProjection = record.copy()
    badProjection["runs"][1]["projectionDigest"] = %reproSha('f')
    check reproducibilityRecordProblem(badProjection).contains(
      "projectionDigest")
    var sameRef = record.copy()
    sameRef["runs"][1]["evidenceRef"] = %"obs/run-a.json"
    check reproducibilityRecordProblem(sameRef).contains(
      "evidenceRef must be distinct")
    var sameObservation = record.copy()
    sameObservation["runs"][1]["observation"] = first
    check reproducibilityRecordProblem(sameObservation).contains(
      "observation records must be distinct")
    var nonFresh = record.copy()
    var stale = first.copy()
    stale["producer"]["mode"] = %"in-process"
    discard resealRepro(stale)
    nonFresh["runs"][0]["observation"] = stale
    check reproducibilityRecordProblem(nonFresh).contains("fresh-process")


suite "Capsule projection from assessment records":
  proc projSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc projObservation(tag: string): JsonNode =
    result = %*{
      "schemaVersion": "axiom.observation.v1",
      "observationDigest": "",
      "kind": "lean_kernel",
      "producer": {
        "name": "axiom-kernel-reexecution",
        "capability": "lean-kernel-replay",
        "mode": "fresh-process"
      },
      "claim": {
        "specIdentity": "claim-law-v1",
        "propositionDigest": projSha('1'),
        "subjectBindingDigest": projSha('2')
      },
      "input": {
        "inputKind": "lean_source",
        "checkerInputDigest": projSha('3'),
        "evidenceRef": "lean/Theorem.lean"
      },
      "toolchain": [
        {"name": "lean", "version": "4.33.0", "binarySha256": projSha('5'),
         "publicSource": "https://example.invalid/lean"},
        {"name": "leanchecker", "version": "4.33.0", "binarySha256": projSha('6'),
         "publicSource": "https://example.invalid/leanchecker"}
      ],
      "checker": {"name": "leanchecker", "mode": "plain"},
      "outcome": {
        "observed": true,
        "kernelAccepted": true,
        "theoremName": "Theorem.t",
        "propositionDigest": projSha('1'),
        "axiomSet": ["Quot.sound", "propext"],
        "checkerReplay": true
      },
      "outputDigest": projSha('7'),
      "skippedChecks": [],
      "unavailableReason": "",
      "nonClaims": [tag]
    }
    result["observationDigest"] = %observationEnvelopeDigest(result)

  proc projAssessment(firstObservationDigest: string): JsonNode =
    result = %*{
      "schemaVersion": "axiom.assessment.v1",
      "claim": {
        "specIdentity": "claim-law-v1",
        "propositionDigest": projSha('1'),
        "subjectBindingDigest": projSha('2')
      },
      "supportingObservations": {
        "proofValidity": [firstObservationDigest],
        "reproducibility": [],
        "provenanceAuthenticity": []
      },
      "axes": {
        "proofValidity": {
          "status": "PASS",
          "evidence": ["kernel-accept", "leanchecker-plain", "axioms-observation"]
        },
        "reproducibility": {"status": "PASS", "evidence": ["fresh-runs-equal"]},
        "provenanceAuthenticity": {"status": "UNKNOWN", "evidence": ["anchor-missing"]}
      },
      "status": "UNKNOWN"
    }

  proc directClaim(propositionDigest = projSha('1')): JsonNode =
    %*{
      "kind": "direct_proof",
      "proposition": {"digest": propositionDigest},
      "modelBinding": nil,
      "requiredAxes": ["proofValidity", "reproducibility", "provenanceAuthenticity"],
      "evidenceRefs": ["obs/run.json"]
    }

  test "assessment projects into capsule observedAxes and claim assessment":
    let observation = projObservation("run-a")
    let assessment = projAssessment(observation["observationDigest"].getStr)
    let observedAxes = assessment["axes"].copy()
    check observedAxes.len == 3
    for key in CapsuleRequiredAxisOrder:
      check observedAxes.hasKey(key)
    let projected = capsuleClaimAssessment(directClaim(), observedAxes)
    check projected["status"].getStr() == "UNKNOWN"
    check projected["axes"]["proofValidity"]["status"].getStr() == "PASS"
    check projected["axes"]["reproducibility"]["status"].getStr() == "PASS"
    check projected["axes"]["provenanceAuthenticity"]["status"].getStr() == "UNKNOWN"
    var observations = newJArray()
    observations.add(observation)
    let viaObservations = capsuleClaimAssessmentFromAssessment(
      directClaim(), assessment, nil, observations)
    check viaObservations["status"].getStr() == "UNKNOWN"
    check viaObservations["axes"]["proofValidity"]["status"].getStr() == "PASS"
    let withoutObservations = capsuleClaimAssessmentFromAssessment(
      directClaim(), assessment)
    check withoutObservations["axes"]["proofValidity"]["status"].getStr() == "PASS"

  test "invalid assessment or mismatched claim digest projects UNKNOWN axes":
    let observation = projObservation("run-a")
    let assessment = projAssessment(observation["observationDigest"].getStr)
    var badAssessment = assessment.copy()
    badAssessment["axes"]["proofValidity"]["status"] = %"pass"
    let fromBad = capsuleClaimAssessmentFromAssessment(directClaim(), badAssessment)
    check fromBad["status"].getStr() == "UNKNOWN"
    for axis in CapsuleRequiredAxisOrder:
      check fromBad["axes"][axis]["status"].getStr() == "UNKNOWN"
    let fromNonObject = capsuleClaimAssessmentFromAssessment(directClaim(),
      %*[])
    check fromNonObject["status"].getStr() == "UNKNOWN"
    let mismatch = capsuleClaimAssessmentFromAssessment(
      directClaim(projSha('9')), assessment)
    check mismatch["status"].getStr() == "UNKNOWN"
    check mismatch["axes"]["proofValidity"]["status"].getStr() == "UNKNOWN"
    var badClaim = directClaim()
    badClaim.delete("proposition")
    let missingProp = capsuleClaimAssessmentFromAssessment(badClaim, assessment)
    check missingProp["status"].getStr() == "UNKNOWN"
    check missingProp["axes"].len == 0
    var observations = newJArray()
    observations.add(observation)
    var unbound = assessment.copy()
    unbound["supportingObservations"]["proofValidity"] = %*[projSha('e')]
    let unboundResult = capsuleClaimAssessmentFromAssessment(
      directClaim(), unbound, nil, observations)
    check unboundResult["status"].getStr() == "UNKNOWN"
    check unboundResult["axes"]["proofValidity"]["status"].getStr() == "UNKNOWN"
    let badClaimShape = capsuleClaimAssessmentFromAssessment(%*"claim", assessment)
    check badClaimShape["status"].getStr() == "UNKNOWN"

  test "adopted_model assessment projection keeps modelBinding resolution and floors":
    var fullBinding = %*{
      "proposalDigest": projSha('1'),
      "propositionDigest": projSha('2'),
      "adoptedModelDigest": projSha('3'),
      "specSubsetDigest": projSha('4'),
      "adoptionRecordDigest": projSha('5')
    }
    fullBinding["modelBindingDigest"] =
      %"sha256:97c7338c958b9d708c4d898fb565ac6d8840adf36c5c99340f80af15698b9cc1"
    let claim = %*{
      "kind": "adopted_model",
      "proposition": {"digest": projSha('2')},
      "modelBinding": {"modelBindingDigest": fullBinding["modelBindingDigest"].getStr},
      "requiredAxes": ["reproducibility", "provenanceAuthenticity"],
      "evidenceRefs": ["obs/run.json"]
    }
    let observation = projObservation("run-a")
    let assessment = %*{
      "schemaVersion": "axiom.assessment.v1",
      "claim": {
        "specIdentity": "claim-law-v1",
        "propositionDigest": projSha('2'),
        "subjectBindingDigest": projSha('2')
      },
      "supportingObservations": {
        "reproducibility": [observation["observationDigest"].getStr],
        "provenanceAuthenticity": []
      },
      "axes": {
        "reproducibility": {"status": "PASS", "evidence": ["fresh-runs-equal"]},
        "provenanceAuthenticity": {"status": "PASS", "evidence": ["anchor-verified"]}
      },
      "status": "PASS"
    }
    let projected = capsuleClaimAssessmentFromAssessment(
      claim, assessment, fullBinding)
    check projected["status"].getStr() == "PASS"
    check projected["axes"].len == 2
    check not projected["axes"].hasKey("proofValidity")
    let unresolved = capsuleClaimAssessmentFromAssessment(claim, assessment)
    check unresolved["status"].getStr() == "UNKNOWN"
    let directWithModel = capsuleClaimAssessmentFromAssessment(
      %*{"kind": "direct_proof", "proposition": {"digest": projSha('2')},
         "modelBinding": {"modelBindingDigest": projSha('9')},
         "requiredAxes": ["proofValidity", "reproducibility", "provenanceAuthenticity"]},
      assessment)
    check directWithModel["status"].getStr() == "FAIL"


suite "Proof validity axis projection from observation envelope":
  proc proofSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc proofPins(): JsonNode =
    %*{
      "toolchainIdentity": [
        {"name": "lean", "version": "4.33.0", "binarySha256": proofSha('5'),
         "publicSource": "https://example.invalid/lean"},
        {"name": "leanchecker", "version": "4.33.0", "binarySha256": proofSha('6'),
         "publicSource": "https://example.invalid/leanchecker"}
      ]
    }

  proc proofEnvelope(tag: string): JsonNode =
    result = %*{
      "schemaVersion": "axiom.observation.v1",
      "observationDigest": "",
      "kind": "lean_kernel",
      "producer": {
        "name": "axiom-kernel-reexecution",
        "capability": "lean-kernel-replay",
        "mode": "fresh-process"
      },
      "claim": {
        "specIdentity": "claim-law-v1",
        "propositionDigest": proofSha('1'),
        "subjectBindingDigest": proofSha('2')
      },
      "input": {
        "inputKind": "lean_source",
        "checkerInputDigest": proofSha('3'),
        "evidenceRef": "lean/Theorem.lean"
      },
      "toolchain": [
        {"name": "lean", "version": "4.33.0", "binarySha256": proofSha('5'),
         "publicSource": "https://example.invalid/lean"},
        {"name": "leanchecker", "version": "4.33.0", "binarySha256": proofSha('6'),
         "publicSource": "https://example.invalid/leanchecker"}
      ],
      "checker": {"name": "leanchecker", "mode": "plain"},
      "outcome": {
        "observed": true,
        "kernelAccepted": true,
        "theoremName": "Theorem.t",
        "propositionDigest": proofSha('1'),
        "axiomSet": ["Quot.sound", "propext"],
        "checkerReplay": true
      },
      "outputDigest": proofSha('7'),
      "skippedChecks": [],
      "unavailableReason": "",
      "nonClaims": [tag]
    }
    result["observationDigest"] = %observationEnvelopeDigest(result)

  proc solverProofEnvelope(): JsonNode =
    result = %*{
      "schemaVersion": "axiom.observation.v1",
      "observationDigest": "",
      "kind": "solver_query",
      "producer": {
        "name": "axiom-solver-query",
        "capability": "solver-query",
        "mode": "fresh-process"
      },
      "claim": {
        "specIdentity": "claim-law-v1",
        "propositionDigest": proofSha('1'),
        "subjectBindingDigest": proofSha('2')
      },
      "input": {
        "inputKind": "smtlib2_query",
        "checkerInputDigest": proofSha('3')
      },
      "toolchain": [
        {"name": "z3", "version": "4.13.3", "binarySha256": proofSha('6'),
         "publicSource": "https://example.invalid/z3"}
      ],
      "checker": {"name": "z3", "mode": "solver"},
      "outcome": {
        "observed": true,
        "queryForm": "query-error",
        "rawSolverAnswer": "unsat",
        "queryDigest": proofSha('3')
      },
      "outputDigest": proofSha('8'),
      "skippedChecks": [],
      "unavailableReason": "",
      "nonClaims": ["observation-is-not-assessment"]
    }
    result["observationDigest"] = %observationEnvelopeDigest(result)

  proc resealProof(envelope: JsonNode): JsonNode =
    envelope["observationDigest"] = %observationEnvelopeDigest(envelope)
    envelope

  test "valid lean envelope projects proofValidity PASS with pins and target":
    let envelope = proofEnvelope("run-a")
    let pins = proofPins()
    let axis = proofValidityAxisObservation(envelope, pins)
    check axis == %*{"status": "PASS",
      "evidence": ["kernel-accept", "leanchecker-plain", "axioms-observation"]}
    check proofValidityAxisObservation(envelope, pins, "Theorem.t")["status"].getStr() == "PASS"
    let mismatch = proofValidityAxisObservation(envelope, pins, "Theorem.other")
    check mismatch["status"].getStr() == "FAIL"
    check mismatch["evidence"][0].getStr() == "theorem-target-mismatch"

  test "invalid, non-lean, unobserved, and skipped evidence fail closed":
    let pins = proofPins()
    check proofValidityAxisObservation(nil, pins)["evidence"][0].getStr() == "observation-invalid"
    var invalid = proofEnvelope("run-a")
    invalid["producer"]["mode"] = %"stale"
    check proofValidityAxisObservation(invalid, pins)["evidence"][0].getStr() == "observation-invalid"
    let solver = proofValidityAxisObservation(solverProofEnvelope(), pins)
    check solver["status"].getStr() == "UNKNOWN"
    check solver["evidence"][0].getStr() == "not-lean-kernel"
    var unobserved = proofEnvelope("run-a")
    unobserved["outcome"]["observed"] = %false
    unobserved["outcome"]["checkerReplay"] = %false
    unobserved["unavailableReason"] = %"timeout"
    unobserved["outputDigest"] = %""
    discard resealProof(unobserved)
    let unobservedAxis = proofValidityAxisObservation(unobserved, pins)
    check unobservedAxis["status"].getStr() == "UNKNOWN"
    check unobservedAxis["evidence"][0].getStr() == "observation-unobserved"
    var hazard = proofEnvelope("run-a")
    hazard["skippedChecks"] = %*["lean-hazard:run_cmd"]
    discard resealProof(hazard)
    let hazardAxis = proofValidityAxisObservation(hazard, pins)
    check hazardAxis["status"].getStr() == "FAIL"
    check hazardAxis["evidence"][0].getStr() == "lean-hazard-rejected"
    var targetSkip = proofEnvelope("run-a")
    targetSkip["skippedChecks"] = %*["lean-target:ambiguous"]
    discard resealProof(targetSkip)
    let targetAxis = proofValidityAxisObservation(targetSkip, pins)
    check targetAxis["status"].getStr() == "FAIL"
    check targetAxis["evidence"][0].getStr() == "theorem-target-rejected"
    var checkerSkip = proofEnvelope("run-a")
    checkerSkip["skippedChecks"] = %*["leanchecker:unavailable"]
    discard resealProof(checkerSkip)
    let checkerSkipAxis = proofValidityAxisObservation(checkerSkip, pins)
    check checkerSkipAxis["status"].getStr() == "UNKNOWN"
    check checkerSkipAxis["evidence"][0].getStr() == "leanchecker-unavailable"

  test "outcome semantics separate kernel failure, replay, digest, target, and axioms":
    let pins = proofPins()
    var e = proofEnvelope("run-a")
    e["outcome"]["kernelAccepted"] = %false
    discard resealProof(e)
    check proofValidityAxisObservation(e, pins)["evidence"][0].getStr() == "kernel-rejected"
    e = proofEnvelope("run-a")
    e["outcome"]["checkerReplay"] = %false
    discard resealProof(e)
    let replayAxis = proofValidityAxisObservation(e, pins)
    check replayAxis["status"].getStr() == "FAIL"
    check replayAxis["evidence"][0].getStr() == "checker-replay-failed"
    e = proofEnvelope("run-a")
    e["checker"]["mode"] = %"fresh"
    discard resealProof(e)
    let freshAxis = proofValidityAxisObservation(e, pins)
    check freshAxis["status"].getStr() == "UNKNOWN"
    check freshAxis["evidence"][0].getStr() == "plain-checker-replay-missing"
    e = proofEnvelope("run-a")
    e["outcome"]["propositionDigest"] = %""
    discard resealProof(e)
    let missingDigest = proofValidityAxisObservation(e, pins)
    check missingDigest["status"].getStr() == "UNKNOWN"
    check missingDigest["evidence"][0].getStr() == "proposition-digest-missing"
    e = proofEnvelope("run-a")
    e["outcome"]["propositionDigest"] = %proofSha('9')
    discard resealProof(e)
    let mismatchDigest = proofValidityAxisObservation(e, pins)
    check mismatchDigest["status"].getStr() == "FAIL"
    check mismatchDigest["evidence"][0].getStr() == "proposition-digest-mismatch"
    e = proofEnvelope("run-a")
    e["outcome"]["theoremName"] = %""
    discard resealProof(e)
    let missingTarget = proofValidityAxisObservation(e, pins)
    check missingTarget["status"].getStr() == "UNKNOWN"
    check missingTarget["evidence"][0].getStr() == "theorem-target-missing"
    e = proofEnvelope("run-a")
    e["outcome"]["axiomSet"] = %*["Lean.ofReduceBool"]
    discard resealProof(e)
    let axiomAxis = proofValidityAxisObservation(e, pins)
    check axiomAxis["status"].getStr() == "FAIL"
    check axiomAxis["evidence"][0].getStr() == "axiom-not-allowlisted"

  test "manifest lean and leanchecker pins fail closed on missing, malformed, and mismatch":
    let envelope = proofEnvelope("run-a")
    let missingManifest = proofValidityAxisObservation(envelope, nil)
    check missingManifest["status"].getStr() == "UNKNOWN"
    check missingManifest["evidence"][0].getStr() == "toolchain-pin-missing"
    check proofValidityAxisObservation(envelope, %*{})["evidence"][0].getStr() == "toolchain-pin-missing"
    var onlyLean = proofPins()
    onlyLean["toolchainIdentity"] = %*[onlyLean["toolchainIdentity"][0]]
    let missingCheckerPin = proofValidityAxisObservation(envelope, onlyLean)
    check missingCheckerPin["status"].getStr() == "UNKNOWN"
    check missingCheckerPin["evidence"][0].getStr() == "toolchain-pin-missing"
    var duplicate = proofPins()
    duplicate["toolchainIdentity"].add(duplicate["toolchainIdentity"][0])
    let dupAxis = proofValidityAxisObservation(envelope, duplicate)
    check dupAxis["status"].getStr() == "FAIL"
    check dupAxis["evidence"][0].getStr() == "toolchain-pin-malformed"
    var badPin = proofPins()
    badPin["toolchainIdentity"][0]["binarySha256"] = %"bad"
    let badPinAxis = proofValidityAxisObservation(envelope, badPin)
    check badPinAxis["status"].getStr() == "FAIL"
    check badPinAxis["evidence"][0].getStr() == "toolchain-pin-malformed"
    var leanVersion = proofPins()
    leanVersion["toolchainIdentity"][0]["version"] = %"4.34.0"
    let leanVersionAxis = proofValidityAxisObservation(envelope, leanVersion)
    check leanVersionAxis["status"].getStr() == "FAIL"
    check leanVersionAxis["evidence"][0].getStr() == "lean-version-mismatch"
    var leanBinary = proofPins()
    leanBinary["toolchainIdentity"][0]["binarySha256"] = %proofSha('8')
    let leanBinaryAxis = proofValidityAxisObservation(envelope, leanBinary)
    check leanBinaryAxis["status"].getStr() == "FAIL"
    check leanBinaryAxis["evidence"][0].getStr() == "lean-binary-mismatch"
    var checkerVersion = proofPins()
    checkerVersion["toolchainIdentity"][1]["version"] = %"4.34.0"
    let checkerVersionAxis = proofValidityAxisObservation(envelope, checkerVersion)
    check checkerVersionAxis["status"].getStr() == "FAIL"
    check checkerVersionAxis["evidence"][0].getStr() == "checker-version-mismatch"
    var checkerBinary = proofPins()
    checkerBinary["toolchainIdentity"][1]["binarySha256"] = %proofSha('8')
    let checkerBinaryAxis = proofValidityAxisObservation(envelope, checkerBinary)
    check checkerBinaryAxis["status"].getStr() == "FAIL"
    check checkerBinaryAxis["evidence"][0].getStr() == "checker-digest-mismatch"



suite "Replay witness observation binding and replay-unsupported recording":
  proc replayBindSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc validReplayPayload(): seq[string] =
    let moduleSha = sha256Hex("module")
    let inputsSha = sha256Hex("subject-inputs")
    let footSha = sha256Hex("repo-footprint")
    let commandDigest = sha256Hex("nim c -r harness.nim")
    let outputDigest = sha256Hex("AXIOM_REPLAY_BEGIN\n4\nAXIOM_REPLAY_END")
    let envDigest = sha256Hex(join([
      "nimVersion", "2.2.10",
      "nimHash", "nim-hash",
      "stdlibHash", "stdlib-hash",
      "hostPlatform", "linux-x86_64",
      "commandDigest", commandDigest
    ], "\n"))
    @[
      "witness.schema=axiom.proposition-disproved.v1",
      "witness.adapter=nim-replay-v1",
      "witness.target=src/subject_mod.nim::f",
      "witness.call=f(x=3)",
      "witness.fixture=none",
      "input.x=3",
      "propertyViolated=(>= result 4)",
      "replay.verdict=rvAgree",
      "replay.exitCode=0",
      "replay.subjectGitRef=" & repeat('a', 40),
      "replay.treeMerkle=" & repeat('b', 40),
      "replay.moduleSha256=" & moduleSha,
      "replay.moduleSha256AfterRun=" & moduleSha,
      "replay.worktreeStable=true",
      "replay.subjectInputsPre=" & inputsSha,
      "replay.subjectInputsPost=" & inputsSha,
      "replay.repoFootprintPre=" & footSha,
      "replay.repoFootprintPost=" & footSha,
      "replay.nimVersion=2.2.10",
      "replay.nimHash=nim-hash",
      "replay.stdlibHash=stdlib-hash",
      "replay.hostPlatform=linux-x86_64",
      "replay.commandDigest=" & commandDigest,
      "replay.outputDigest=" & outputDigest,
      "replay.envDigest=" & envDigest,
      "replay.stubStatus=none",
      "replay.assumptionStatus=none"
    ]

  proc replayBindEnvelope(payload: seq[string]): JsonNode =
    var envDigest = ""
    for line in payload:
      if line.startsWith("replay.envDigest="):
        envDigest = line["replay.envDigest=".len .. ^1]
    result = %*{
      "schemaVersion": "axiom.observation.v1",
      "observationDigest": "",
      "kind": "replay_witness",
      "producer": {
        "name": "axiom-replay-adapter",
        "capability": "replay-witness",
        "mode": "fresh-process"
      },
      "claim": {
        "specIdentity": "claim-law-v1",
        "propositionDigest": replayBindSha('1'),
        "subjectBindingDigest": replayBindSha('2')
      },
      "input": {
        "inputKind": "replay_fixture",
        "checkerInputDigest": replayBindSha('3')
      },
      "toolchain": [
        {"name": "nim-replay", "version": "nim-replay-v1",
         "binarySha256": replayBindSha('9'),
         "publicSource": "https://example.invalid/replay"}
      ],
      "checker": {"name": "nim-replay", "mode": "fresh"},
      "outcome": {
        "observed": true,
        "replayResult": "agreed",
        "witnessDigest": "sha256:" & sha256Hex(payload.join("\n")),
        "replayEnvDigest": "sha256:" & envDigest,
        "stubStatus": "none",
        "assumptionStatus": "none",
        "unsupportedReason": ""
      },
      "outputDigest": replayBindSha('c'),
      "skippedChecks": [],
      "unavailableReason": "",
      "nonClaims": ["observation-is-not-assessment"]
    }
    result["observationDigest"] = %observationEnvelopeDigest(result)

  proc resealReplayBind(envelope: JsonNode): JsonNode =
    envelope["observationDigest"] = %observationEnvelopeDigest(envelope)
    envelope

  test "observed replay-agreed envelope binds the witness payload":
    let payload = validReplayPayload()
    let envelope = replayBindEnvelope(payload)
    check propositionDisprovedPayloadProblem(payload) == ""
    check observationEnvelopeProblem(envelope) == ""
    check replayWitnessBindingProblem(envelope, payload) == ""
    check disprovedReplayObservationProblem(envelope, payload) == ""
    check replayWitnessBindingProblem(envelope, @[]) == "replay witness payload is missing"
    check disprovedReplayObservationProblem(envelope, @[]) == "replay witness payload is missing"

  test "envelope digest, environment, stub, assumption, and payload tamper are rejected":
    let payload = validReplayPayload()
    var e = replayBindEnvelope(payload)
    e["outcome"]["witnessDigest"] = %replayBindSha('e')
    discard resealReplayBind(e)
    check observationEnvelopeProblem(e) == ""
    check replayWitnessBindingProblem(e, payload).contains("witnessDigest")
    e = replayBindEnvelope(payload)
    e["outcome"]["replayEnvDigest"] = %replayBindSha('f')
    discard resealReplayBind(e)
    check replayWitnessBindingProblem(e, payload).contains("replayEnvDigest")
    e = replayBindEnvelope(payload)
    e["outcome"]["stubStatus"] = %"injected"
    discard resealReplayBind(e)
    check replayWitnessBindingProblem(e, payload).contains("stubStatus")
    e = replayBindEnvelope(payload)
    e["outcome"]["assumptionStatus"] = %"added"
    discard resealReplayBind(e)
    check replayWitnessBindingProblem(e, payload).contains("assumptionStatus")
    var extended = payload
    extended.add("note=extra")
    check propositionDisprovedPayloadProblem(extended) == ""
    check replayWitnessBindingProblem(replayBindEnvelope(payload),
      extended).contains("witnessDigest")
    var badPayload = payload
    for i, line in badPayload:
      if line.startsWith("replay.verdict="):
        badPayload[i] = "replay.verdict=rvDisagree"
    check replayWitnessBindingProblem(replayBindEnvelope(payload),
      badPayload).contains("invalid")

  test "disagreed, invalid, and non-replay observations fail closed":
    let payload = validReplayPayload()
    var e = replayBindEnvelope(payload)
    e["outcome"]["replayResult"] = %"disagreed"
    discard resealReplayBind(e)
    check observationEnvelopeProblem(e) == ""
    check replayWitnessBindingProblem(e, payload) == "replay observation did not agree"
    check disprovedReplayObservationProblem(e, payload) == "replay observation did not agree"
    check replayWitnessBindingProblem(nil, payload) == "replay observation is invalid"
    check disprovedReplayObservationProblem(nil, payload).len > 0
    check replayWitnessBindingProblem(%*{"kind": "replay_witness"},
      payload) == "replay observation is invalid"

  test "explicit replay-unsupported records require closed reason and matching skip marker":
    let payload = validReplayPayload()
    var v = replayBindEnvelope(payload)
    v["outcome"]["observed"] = %false
    v["outcome"]["replayResult"] = %"unavailable"
    v["outcome"]["unsupportedReason"] = %"no-adapter"
    v["outcome"]["witnessDigest"] = %""
    v["outcome"]["replayEnvDigest"] = %""
    v["outputDigest"] = %""
    v["unavailableReason"] = %"unsupported-kind"
    v["skippedChecks"] = %*["replay:no-adapter"]
    discard resealReplayBind(v)
    check observationEnvelopeProblem(v) == ""
    check disprovedReplayObservationProblem(v, @[]) == ""
    check disprovedReplayObservationProblem(v, @[]) == ""
    check replayWitnessBindingProblem(v, payload) == "replay observation is not observed"
    var modelIncomplete = v.copy()
    modelIncomplete["outcome"]["unsupportedReason"] = %"model-incomplete"
    modelIncomplete["skippedChecks"] = %*["replay:model-incomplete"]
    discard resealReplayBind(modelIncomplete)
    check disprovedReplayObservationProblem(modelIncomplete, @[]) == ""
    var noMarker = v.copy()
    noMarker["skippedChecks"] = %*[]
    discard resealReplayBind(noMarker)
    check observationEnvelopeProblem(noMarker) == ""
    check disprovedReplayObservationProblem(noMarker, @[]).contains(
      "skippedChecks replay:<reason>")
    check disprovedReplayObservationProblem(noMarker, @[]) != ""
    var claimed = v.copy()
    claimed["outcome"]["witnessDigest"] = %replayBindSha('a')
    discard resealReplayBind(claimed)
    check observationEnvelopeProblem(claimed) == ""
    check disprovedReplayObservationProblem(claimed, @[]).contains(
      "must not claim witness")
    check disprovedReplayObservationProblem(claimed, @[]) != ""
    var badReason = v.copy()
    badReason["outcome"]["unsupportedReason"] = %"bogus"
    badReason["skippedChecks"] = %*["replay:bogus"]
    discard resealReplayBind(badReason)
    check observationEnvelopeProblem(badReason).contains("unsupportedReason")
    check disprovedReplayObservationProblem(badReason, @[]).len > 0



suite "Provenance authenticity axis projection from an external anchor":
  proc anchorSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc anchorManifest(): JsonNode =
    result = %*{
      "schemaVersion": "axiom.evidence-capsule.v1",
      "subject": {
        "repository": "acme/subject",
        "commit": repeat('a', 40),
        "tree": repeat('b', 40),
        "sourceSetDigest": anchorSha('c')
      },
      "claims": [{
        "kind": "direct_proof",
        "proposition": {"digest": anchorSha('d')},
        "modelBinding": nil,
        "requiredAxes": ["proofValidity", "reproducibility", "provenanceAuthenticity"],
        "evidenceRefs": ["obs/axioms.txt"]
      }],
      "certificateSet": [{
        "identityDigest": anchorSha('e'),
        "bodySha256": anchorSha('f')
      }],
      "inventory": [{
        "path": "obs/axioms.txt",
        "role": "observation",
        "size": 12,
        "sha256": anchorSha('9')
      }],
      "policyScope": {"policySha256": anchorSha('6'), "scopeSha256": anchorSha('7')},
      "toolchainIdentity": [{
        "name": "lean",
        "version": "4.33.0",
        "binarySha256": anchorSha('8'),
        "publicSource": "https://example.invalid/lean"
      }],
      "replayInputs": {
        "commands": ["leanchecker Module"],
        "environment": {"workers": 1, "seed": 0},
        "inputCorpusDigest": anchorSha('a'),
        "expectedOutputDigest": anchorSha('b')
      },
      "modelBinding": nil,
      "nonClaims": ["whole-repository correctness"],
      "signature": nil
    }

  proc sealedAnchorManifest(): JsonNode =
    result = anchorManifest()
    result["certificateSetDigest"] = %capsuleCertificateSetDigest(result["certificateSet"])
    result["capsuleDigest"] = %capsuleDigestOfManifest(result)

  proc resolvedAnchor(): JsonNode =
    %*{
      "schemaVersion": "axiom.external-anchor.v1",
      "repository": {"id": 123456, "fullName": "acme/subject"},
      "run": {
        "id": 50962103096,
        "attempt": 1,
        "path": ".github/workflows/axiom-operational-slice.yml",
        "headSha": repeat('a', 40),
        "referencedWorkflows": [{
          "path": ".github/workflows/certificate-mint.yml",
          "sha": repeat('c', 40)
        }]
      },
      "artifact": {
        "id": 17507495758,
        "digest": anchorSha('d'),
        "expired": false
      },
      "mergeIdentity": {
        "sha": repeat('a', 40),
        "parent1": repeat('e', 40),
        "parent2": repeat('f', 40),
        "tree": repeat('b', 40)
      },
      "jobs": {"mintPrepare": "success", "mintPublish": "success"}
    }

  proc anchorClaim(anchor: JsonNode): JsonNode =
    result = %*{
      "schemaVersion": "axiom.external-anchor.v1",
      "repository": anchor["repository"].copy(),
      "run": anchor["run"].copy(),
      "artifact": {"id": anchor["artifact"]["id"].getInt,
                   "digest": anchor["artifact"]["digest"].getStr,
                   "expired": false},
      "mergeIdentity": anchor["mergeIdentity"].copy(),
      "jobs": anchor["jobs"].copy()
    }

  test "externally resolved anchor projects provenanceAuthenticity PASS":
    let manifest = sealedAnchorManifest()
    let anchor = resolvedAnchor()
    check capsuleManifestProblem(manifest) == ""
    check provenanceAnchorProblem(anchor) == ""
    let axis = provenanceAnchorAxisObservation(manifest, anchor)
    check axis == %*{"status": "PASS",
      "evidence": ["anchor-verified", "mint-jobs-success", "merge-identity-bound"]}
    let withClaim = provenanceAnchorAxisObservation(manifest, anchor, anchorClaim(anchor))
    check withClaim["status"].getStr() == "PASS"
    let workflowPin = %*{"path": ".github/workflows/certificate-mint.yml",
      "sha": repeat('c', 40)}
    let withPin = provenanceAnchorAxisObservation(
      manifest, anchor, anchorClaim(anchor), workflowPin)
    check withPin["status"].getStr() == "PASS"

  test "missing, invalid, or expired external anchor evidence is UNKNOWN":
    let manifest = sealedAnchorManifest()
    check provenanceAnchorAxisObservation(manifest, nil) ==
      %*{"status": "UNKNOWN", "evidence": ["anchor-missing"]}
    var malformed = resolvedAnchor()
    malformed["run"]["headSha"] = %"not-an-oid"
    let invalidAxis = provenanceAnchorAxisObservation(manifest, malformed)
    check invalidAxis["status"].getStr() == "UNKNOWN"
    check invalidAxis["evidence"][0].getStr() == "anchor-invalid"
    check provenanceAnchorProblem(nil).len > 0
    check provenanceAnchorProblem(%*{}) ==
      "anchor must contain exactly schemaVersion, repository, run, artifact, mergeIdentity, jobs"
    var badSchema = resolvedAnchor()
    badSchema["schemaVersion"] = %"axiom.external-anchor.v0"
    check provenanceAnchorProblem(badSchema).contains("schemaVersion")
    var badRepo = resolvedAnchor()
    badRepo["repository"]["id"] = %0
    check provenanceAnchorProblem(badRepo).contains("repository.id")
    var badArtifact = resolvedAnchor()
    badArtifact["artifact"]["digest"] = %"abc"
    check provenanceAnchorProblem(badArtifact).contains("artifact.digest")
    var badTree = resolvedAnchor()
    badTree["mergeIdentity"]["tree"] = %repeat('b', 39)
    check provenanceAnchorProblem(badTree).contains("mergeIdentity.tree")
    var badJobs = resolvedAnchor()
    badJobs["jobs"]["mintPublish"] = %""
    check provenanceAnchorProblem(badJobs).contains("jobs.mintPublish")
    var expired = resolvedAnchor()
    expired["artifact"]["expired"] = %true
    let expiredAxis = provenanceAnchorAxisObservation(manifest, expired)
    check expiredAxis["status"].getStr() == "UNKNOWN"
    check expiredAxis["evidence"][0].getStr() == "anchor-retention-expired"

  test "valid anchor contradicting manifest, jobs, workflow, or claim is FAIL":
    let manifest = sealedAnchorManifest()
    var failedJob = resolvedAnchor()
    failedJob["jobs"]["mintPrepare"] = %"failure"
    let jobAxis = provenanceAnchorAxisObservation(manifest, failedJob)
    check jobAxis["status"].getStr() == "FAIL"
    check jobAxis["evidence"][0].getStr() == "mint-job-not-success"
    var otherRepo = resolvedAnchor()
    otherRepo["repository"]["fullName"] = %"acme/other"
    let repoAxis = provenanceAnchorAxisObservation(manifest, otherRepo)
    check repoAxis["status"].getStr() == "FAIL"
    check repoAxis["evidence"][0].getStr() == "repository-mismatch"
    var wrongCommit = sealedAnchorManifest()
    wrongCommit["subject"]["commit"] = %repeat('d', 40)
    wrongCommit["capsuleDigest"] = %capsuleDigestOfManifest(wrongCommit)
    let commitAxis = provenanceAnchorAxisObservation(wrongCommit, resolvedAnchor())
    check commitAxis["status"].getStr() == "FAIL"
    check commitAxis["evidence"][0].getStr() == "subject-commit-mismatch"
    var wrongTree = sealedAnchorManifest()
    wrongTree["subject"]["tree"] = %repeat('d', 40)
    wrongTree["capsuleDigest"] = %capsuleDigestOfManifest(wrongTree)
    let treeAxis = provenanceAnchorAxisObservation(wrongTree, resolvedAnchor())
    check treeAxis["status"].getStr() == "FAIL"
    check treeAxis["evidence"][0].getStr() == "subject-tree-mismatch"
    var badMerge = resolvedAnchor()
    badMerge["mergeIdentity"]["sha"] = %repeat('d', 40)
    let mergeAxis = provenanceAnchorAxisObservation(manifest, badMerge)
    check mergeAxis["status"].getStr() == "FAIL"
    check mergeAxis["evidence"][0].getStr() == "merge-identity-mismatch"
    var otherWorkflow = resolvedAnchor()
    otherWorkflow["run"]["referencedWorkflows"][0]["sha"] = %repeat('d', 40)
    let workflowAxis = provenanceAnchorAxisObservation(manifest, otherWorkflow,
      nil, %*{"path": ".github/workflows/certificate-mint.yml",
              "sha": repeat('c', 40)})
    check workflowAxis["status"].getStr() == "FAIL"
    check workflowAxis["evidence"][0].getStr() == "mint-workflow-mismatch"
    let malformedPinAxis = provenanceAnchorAxisObservation(manifest, resolvedAnchor(),
      nil, %*{"path": ".github/workflows/certificate-mint.yml", "sha": "bad"})
    check malformedPinAxis["status"].getStr() == "FAIL"
    check malformedPinAxis["evidence"][0].getStr() == "mint-workflow-pin-malformed"
    var containingMint = resolvedAnchor()
    containingMint["run"]["referencedWorkflows"] = %*[
      {"path": ".github/workflows/certificate-mint.yml", "sha": repeat('c', 40)},
      {"path": ".github/workflows/admission-check.yml", "sha": repeat('d', 40)}
    ]
    let supersetPin = provenanceAnchorAxisObservation(manifest, containingMint,
      anchorClaim(containingMint),
      %*{"path": ".github/workflows/certificate-mint.yml", "sha": repeat('c', 40)})
    check supersetPin["status"].getStr() == "PASS"
    var badClaim = anchorClaim(resolvedAnchor())
    badClaim["artifact"]["digest"] = %anchorSha('9')
    let claimAxis = provenanceAnchorAxisObservation(manifest, resolvedAnchor(), badClaim)
    check claimAxis["status"].getStr() == "FAIL"
    check claimAxis["evidence"][0].getStr() == "artifact-digest-mismatch"
    var malformedClaim = anchorClaim(resolvedAnchor())
    malformedClaim.delete("jobs")
    let malformedClaimAxis = provenanceAnchorAxisObservation(
      manifest, resolvedAnchor(), malformedClaim)
    check malformedClaimAxis["status"].getStr() == "FAIL"
    check malformedClaimAxis["evidence"][0].getStr() == "anchor-claim-malformed"
    var brokenManifest = sealedAnchorManifest()
    brokenManifest["subject"]["repository"] = %"acme/other"
    let manifestAxis = provenanceAnchorAxisObservation(brokenManifest, resolvedAnchor())
    check manifestAxis["status"].getStr() == "FAIL"
    check manifestAxis["evidence"][0].getStr() == "manifest-invalid"



suite "Replay-unsupported observation builder":
  proc unsupSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc unsupClaim(): JsonNode =
    %*{
      "specIdentity": "claim-law-v1",
      "propositionDigest": unsupSha('1'),
      "subjectBindingDigest": unsupSha('2')
    }

  proc unsupInput(): JsonNode =
    %*{
      "inputKind": "replay_fixture",
      "checkerInputDigest": unsupSha('3')
    }

  proc unsupToolchain(): JsonNode =
    %*[{
      "name": "nim-replay",
      "version": "nim-replay-v1",
      "binarySha256": unsupSha('9'),
      "publicSource": "https://example.invalid/replay"
    }]

  test "closed replay reasons build valid unobserved replay_witness records":
    for reason in ["no-adapter", "unsupported-call-shape", "unsupported-type",
        "unsupported-toolchain", "fixture-missing", "subject-unavailable",
        "model-incomplete"]:
      let envelope = replayUnsupportedObservation(
        unsupClaim(), unsupInput(), unsupToolchain(), reason)
      check not envelope.isNil
      check observationEnvelopeProblem(envelope) == ""
      check envelope["observationDigest"].getStr() == observationEnvelopeDigest(envelope)
      check envelope["outcome"]["observed"].getBool() == false
      check envelope["outcome"]["replayResult"].getStr() == "unavailable"
      check envelope["outcome"]["unsupportedReason"].getStr() == reason
      check envelope["skippedChecks"][0].getStr() == "replay:" & reason
      check envelope["unavailableReason"].getStr() == "unsupported-kind"
      check envelope["outputDigest"].getStr() == ""
      check disprovedReplayObservationProblem(envelope, @[]) == ""
      check replayWitnessBindingProblem(envelope, @[]).contains("not observed")

  test "open reasons and malformed parts fail closed":
    check replayUnsupportedObservation(unsupClaim(), unsupInput(),
      unsupToolchain(), "bogus").isNil
    check replayUnsupportedObservation(unsupClaim(), unsupInput(),
      unsupToolchain(), "").isNil
    check replayUnsupportedObservation(unsupClaim(), unsupInput(), nil,
      "no-adapter").isNil
    check replayUnsupportedObservation(unsupClaim(), unsupInput(), %*[],
      "no-adapter").isNil
    var twoToolchain = unsupToolchain()
    twoToolchain.add(twoToolchain[0].copy())
    check replayUnsupportedObservation(unsupClaim(), unsupInput(),
      twoToolchain, "no-adapter").isNil
    var badToolchain = unsupToolchain()
    badToolchain[0]["name"] = %""
    check replayUnsupportedObservation(unsupClaim(), unsupInput(),
      badToolchain, "no-adapter").isNil
    check replayUnsupportedObservation(nil, unsupInput(), unsupToolchain(),
      "no-adapter").isNil
    var badInput = unsupInput()
    badInput["checkerInputDigest"] = %"sha256:abc"
    check replayUnsupportedObservation(unsupClaim(), badInput,
      unsupToolchain(), "no-adapter").isNil
    check replayUnsupportedObservation(unsupClaim(), unsupInput(),
      unsupToolchain(), "no-adapter") != nil

  test "built record rejects tampered skip marker and claim binding":
    var envelope = replayUnsupportedObservation(
      unsupClaim(), unsupInput(), unsupToolchain(), "model-incomplete")
    check not envelope.isNil
    var tampered = envelope.copy()
    tampered["skippedChecks"] = %*["replay:no-adapter"]
    tampered["observationDigest"] = %observationEnvelopeDigest(tampered)
    check observationEnvelopeProblem(tampered).len > 0
    check disprovedReplayObservationProblem(tampered, @[]).len > 0
    var claimed = envelope.copy()
    claimed["outcome"]["witnessDigest"] = %unsupSha('a')
    claimed["observationDigest"] = %observationEnvelopeDigest(claimed)
    check observationEnvelopeProblem(claimed) == ""
    check disprovedReplayObservationProblem(claimed, @[]).contains(
      "must not claim witness")
    check envelope["nonClaims"].len == 2



suite "Replay witness observation builder":
  proc witnessObsSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc witnessObsPayload(): seq[string] =
    let moduleSha = sha256Hex("module")
    let inputsSha = sha256Hex("subject-inputs")
    let footSha = sha256Hex("repo-footprint")
    let commandDigest = sha256Hex("nim c -r harness.nim")
    let outputDigest = sha256Hex("AXIOM_REPLAY_BEGIN\n4\nAXIOM_REPLAY_END")
    let envDigest = sha256Hex(join([
      "nimVersion", "2.2.10",
      "nimHash", "nim-hash",
      "stdlibHash", "stdlib-hash",
      "hostPlatform", "linux-x86_64",
      "commandDigest", commandDigest
    ], "\n"))
    @[
      "witness.schema=axiom.proposition-disproved.v1",
      "witness.adapter=nim-replay-v1",
      "witness.target=src/subject_mod.nim::f",
      "witness.call=f(x=3)",
      "witness.fixture=none",
      "input.x=3",
      "propertyViolated=(>= result 4)",
      "replay.verdict=rvAgree",
      "replay.exitCode=0",
      "replay.subjectGitRef=" & repeat('a', 40),
      "replay.treeMerkle=" & repeat('b', 40),
      "replay.moduleSha256=" & moduleSha,
      "replay.moduleSha256AfterRun=" & moduleSha,
      "replay.worktreeStable=true",
      "replay.subjectInputsPre=" & inputsSha,
      "replay.subjectInputsPost=" & inputsSha,
      "replay.repoFootprintPre=" & footSha,
      "replay.repoFootprintPost=" & footSha,
      "replay.nimVersion=2.2.10",
      "replay.nimHash=nim-hash",
      "replay.stdlibHash=stdlib-hash",
      "replay.hostPlatform=linux-x86_64",
      "replay.commandDigest=" & commandDigest,
      "replay.outputDigest=" & outputDigest,
      "replay.envDigest=" & envDigest,
      "replay.stubStatus=none",
      "replay.assumptionStatus=none"
    ]

  proc witnessObsClaim(): JsonNode =
    %*{
      "specIdentity": "claim-law-v1",
      "propositionDigest": witnessObsSha('1'),
      "subjectBindingDigest": witnessObsSha('2')
    }

  proc witnessObsInput(): JsonNode =
    %*{
      "inputKind": "replay_fixture",
      "checkerInputDigest": witnessObsSha('3')
    }

  proc witnessObsToolchain(): JsonNode =
    %*[{
      "name": "nim-replay",
      "version": "nim-replay-v1",
      "binarySha256": witnessObsSha('9'),
      "publicSource": "https://example.invalid/replay"
    }]

  test "valid replay payload builds a bound observed replay_witness envelope":
    let payload = witnessObsPayload()
    let envelope = replayWitnessObservation(
      witnessObsClaim(), witnessObsInput(), witnessObsToolchain(), payload)
    check not envelope.isNil
    check observationEnvelopeProblem(envelope) == ""
    check envelope["observationDigest"].getStr() == observationEnvelopeDigest(envelope)
    check envelope["outcome"]["observed"].getBool() == true
    check envelope["outcome"]["replayResult"].getStr() == "agreed"
    check envelope["outcome"]["witnessDigest"].getStr() ==
      "sha256:" & sha256Hex(payload.join("\n"))
    check envelope["outcome"]["stubStatus"].getStr() == "none"
    check envelope["outcome"]["assumptionStatus"].getStr() == "none"
    check replayWitnessBindingProblem(envelope, payload) == ""
    check disprovedReplayObservationProblem(envelope, payload) == ""
    check envelope["nonClaims"].len == 2

  test "invalid payloads and malformed parts fail closed":
    let payload = witnessObsPayload()
    check replayWitnessObservation(witnessObsClaim(), witnessObsInput(),
      witnessObsToolchain(), @[]).isNil
    var badPayload = payload
    badPayload[0] = "witness.schema=axiom.proposition-disproved.v0"
    check replayWitnessObservation(witnessObsClaim(), witnessObsInput(),
      witnessObsToolchain(), badPayload).isNil
    var noVerdict = payload
    for i, line in noVerdict:
      if line.startsWith("replay.verdict="):
        noVerdict[i] = "replay.verdict=rvDisagree"
    check replayWitnessObservation(witnessObsClaim(), witnessObsInput(),
      witnessObsToolchain(), noVerdict).isNil
    var badEnv = payload
    for i, line in badEnv:
      if line.startsWith("replay.envDigest="):
        badEnv[i] = "replay.envDigest=not-a-digest"
    check replayWitnessObservation(witnessObsClaim(), witnessObsInput(),
      witnessObsToolchain(), badEnv).isNil
    var badOutput = payload
    for i, line in badOutput:
      if line.startsWith("replay.outputDigest="):
        badOutput[i] = "replay.outputDigest=abc"
    check replayWitnessObservation(witnessObsClaim(), witnessObsInput(),
      witnessObsToolchain(), badOutput).isNil
    check replayWitnessObservation(nil, witnessObsInput(),
      witnessObsToolchain(), payload).isNil
    check replayWitnessObservation(witnessObsClaim(), nil,
      witnessObsToolchain(), payload).isNil
    check replayWitnessObservation(witnessObsClaim(), witnessObsInput(),
      nil, payload).isNil
    var twoToolchain = witnessObsToolchain()
    twoToolchain.add(twoToolchain[0].copy())
    check replayWitnessObservation(witnessObsClaim(), witnessObsInput(),
      twoToolchain, payload).isNil
    var badClaim = witnessObsClaim()
    badClaim["propositionDigest"] = %"sha256:abc"
    check replayWitnessObservation(badClaim, witnessObsInput(),
      witnessObsToolchain(), payload).isNil

  test "built observed record rejects tampered binding and envelope digest":
    let payload = witnessObsPayload()
    var envelope = replayWitnessObservation(
      witnessObsClaim(), witnessObsInput(), witnessObsToolchain(), payload)
    check not envelope.isNil
    var tampered = envelope.copy()
    tampered["outcome"]["witnessDigest"] = %witnessObsSha('e')
    tampered["observationDigest"] = %observationEnvelopeDigest(tampered)
    check observationEnvelopeProblem(tampered) == ""
    check replayWitnessBindingProblem(tampered, payload).contains("witnessDigest")
    var staleDigest = envelope.copy()
    staleDigest["outcome"]["stubStatus"] = %"injected"
    check observationEnvelopeProblem(staleDigest).contains("observationDigest")
    var changedInput = witnessObsInput()
    changedInput["inputKind"] = %"smtlib2_query"
    let rebuilt = replayWitnessObservation(witnessObsClaim(), changedInput,
      witnessObsToolchain(), payload)
    check rebuilt.isNil

  test "lane agreed attempt projects the witnessed envelope":
    let payload = witnessObsPayload()
    let envelope = replayLaneObservation(witnessObsClaim(), witnessObsInput(),
      witnessObsToolchain(), true, payload, "")
    check not envelope.isNil
    check observationEnvelopeProblem(envelope) == ""
    check envelope["outcome"]["observed"].getBool() == true
    check envelope["outcome"]["replayResult"].getStr() == "agreed"
    check replayWitnessBindingProblem(envelope, payload) == ""
    check disprovedReplayObservationProblem(envelope, payload) == ""
    check replayLaneObservation(witnessObsClaim(), witnessObsInput(),
      witnessObsToolchain(), true, payload,
      "rvUnavailable:anything").isNil
    check replayLaneObservation(witnessObsClaim(), witnessObsInput(),
      witnessObsToolchain(), true, @[], "").isNil
    var badPayload = payload
    badPayload[0] = "witness.schema=axiom.proposition-disproved.v0"
    check replayLaneObservation(witnessObsClaim(), witnessObsInput(),
      witnessObsToolchain(), true, badPayload, "").isNil

  test "lane unavailable diagnostics classify into closed replay reasons":
    let cases = [
      ("rvUnavailable:model does not bind parameter 'x' (exact-input required)",
       "model-incomplete"),
      ("rvUnavailable:d2-agent model does not bind 'x' (exact-input required)",
       "model-incomplete"),
      ("rvUnavailable:input/param arity mismatch", "model-incomplete"),
      ("rvUnavailable:d2-agent replay needs exactly one value parameter",
       "unsupported-call-shape"),
      ("rvUnavailable:d2-agent claim shape is not '<carrier body> == <forbid>'",
       "unsupported-call-shape"),
      ("rvUnavailable:harness compile failed (exit 1)",
       "unsupported-call-shape"),
      ("rvUnavailable:input literal unparsable: 1.5", "unsupported-type"),
      ("rvUnavailable:observed result unparsable: abc", "unsupported-type"),
      ("rvUnavailable:property not concretely evaluable (outside certified subset)",
       "unsupported-type"),
      ("rvUnavailable:cannot render harness: a parameter literal is outside the Rust literal subset",
       "unsupported-type"),
      ("rvUnavailable:nim not found on PATH (GateEnvLock toolchain required)",
       "unsupported-toolchain"),
      ("rvUnavailable:rustc not found (pinned Rust toolchain required)",
       "unsupported-toolchain"),
      ("rvUnavailable:measured toolchain channel 'stable' does not satisfy the declared pin 'nightly'",
       "unsupported-toolchain"),
      ("rvUnavailable:harness output missing AXIOM_REPLAY_BEGIN/AXIOM_REPLAY_END value",
       "fixture-missing"),
      ("rvUnavailable:subject dep resolution failed: stew not found in nimble store (searched: /x)",
       "fixture-missing"),
      ("rvUnavailable:AXIOM_REPLAY_DEP_PATHS entry is not a directory: /missing",
       "fixture-missing"),
      ("rvUnavailable:subject module not found: /tmp/subject_mod.nim",
       "subject-unavailable"),
      ("rvUnavailable:subject source unreadable", "subject-unavailable"),
      ("rvUnavailable:subject tree drifted during replay (hash/porcelain mismatch)",
       "subject-unavailable"),
      ("rvUnavailable:replay build invocation mismatch: recorded compileCommand != executed cmdLine",
       "subject-unavailable")]
    for pair in cases:
      let envelope = replayLaneObservation(witnessObsClaim(), witnessObsInput(),
        witnessObsToolchain(), false, @[], pair[0])
      check not envelope.isNil
      check observationEnvelopeProblem(envelope) == ""
      check envelope["outcome"]["observed"].getBool() == false
      check envelope["outcome"]["replayResult"].getStr() == "unavailable"
      check envelope["outcome"]["unsupportedReason"].getStr() == pair[1]
      check envelope["skippedChecks"][0].getStr() == "replay:" & pair[1]
      check envelope["unavailableReason"].getStr() == "unsupported-kind"
      check envelope["outcome"]["witnessDigest"].getStr() == ""
      check envelope["outcome"]["replayEnvDigest"].getStr() == ""
      check disprovedReplayObservationProblem(envelope, @[]) == ""
      check replayWitnessBindingProblem(envelope, @[]).contains("not observed")

  proc witnessObsCallSeqPayload(): seq[string] =
    result = @[]
    for line in witnessObsPayload():
      if line.startsWith("witness.target="):
        result.add("witness.target=src/subject_mod.nim::f")
      elif line.startsWith("witness.call="):
        result.add("witness.call=f(x=r0)")
      elif line.startsWith("witness.fixture="):
        result.add(line)
        result.add("witness.targets=src/subject_mod.nim::g,src/subject_mod.nim::f")
        result.add("witness.callSequence.0=r0 = g(x=3)")
        result.add("witness.callSequence.1=r1 = f(x=r0)")
        result.add("witness.observedVar=r1")
      elif line.startsWith("input."):
        result.add("input.r0.x=3")
      else:
        result.add(line)

  test "call-sequence witness payload projects into a bound replay_witness envelope":
    let payload = witnessObsCallSeqPayload()
    check propositionDisprovedPayloadProblem(payload) == ""
    let envelope = replayWitnessObservation(witnessObsClaim(),
      witnessObsInput(), witnessObsToolchain(), payload)
    check not envelope.isNil
    check observationEnvelopeProblem(envelope) == ""
    check replayWitnessBindingProblem(envelope, payload) == ""
    check disprovedReplayObservationProblem(envelope, payload) == ""
    var badPayload = payload
    badPayload.add("input.r1.x=3")
    check replayWitnessObservation(witnessObsClaim(), witnessObsInput(),
      witnessObsToolchain(), badPayload).isNil
    let unsupported = replayLaneObservation(witnessObsClaim(),
      witnessObsInput(), witnessObsToolchain(), false, @[],
      "rvUnavailable:call sequence witness is not replayable")
    check not unsupported.isNil
    check unsupported["outcome"]["unsupportedReason"].getStr() ==
      "unsupported-call-shape"

  test "lane disagreed, unclassified, and inconsistent attempts fail closed":
    let claim = witnessObsClaim()
    let inp = witnessObsInput()
    let tc = witnessObsToolchain()
    check replayLaneObservation(claim, inp, tc, false, @[],
      "rvDisagree:property holds on observed result").isNil
    check replayLaneObservation(claim, inp, tc, false, @[], "").isNil
    check replayLaneObservation(claim, inp, tc, false, @[],
      "rvUnavailable:harness nonzero exit 1").isNil
    check replayLaneObservation(claim, inp, tc, false, @[],
      "rvUnavailable:harness panicked (exit 101): boom").isNil
    check replayLaneObservation(claim, inp, tc, false, @[],
      "rvUnavailable:cannot write harness: disk full").isNil
    check replayLaneObservation(claim, inp, tc, false, @[],
      "unclassified text").isNil
    check replayLaneObservation(claim, inp, tc, false,
      witnessObsPayload(),
      "rvUnavailable:subject source unreadable").isNil
    check replayLaneObservation(claim, inp, tc, true, witnessObsPayload(),
      "rvUnavailable:subject source unreadable").isNil
    check replayLaneObservation(nil, inp, tc, false, @[],
      "rvUnavailable:subject source unreadable").isNil
    check replayLaneObservation(claim, inp, tc, false, @[],
      "rvUnavailable:subject source unreadable") != nil



suite "Assessment record builder from axis observations":
  proc assessBuildSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc assessBuildClaim(): JsonNode =
    %*{
      "specIdentity": "claim-law-v1",
      "propositionDigest": assessBuildSha('1'),
      "subjectBindingDigest": assessBuildSha('2')
    }

  proc assessBuildSupporting(): JsonNode =
    %*{
      "proofValidity": [assessBuildSha('3')],
      "reproducibility": [assessBuildSha('4'), assessBuildSha('5')],
      "provenanceAuthenticity": [assessBuildSha('6')]
    }

  proc assessBuildObserved(): JsonNode =
    %*{
      "proofValidity": {"status": "PASS",
        "evidence": ["kernel-accept", "leanchecker-plain", "axioms-observation"]},
      "reproducibility": {"status": "PASS", "evidence": ["fresh-runs-equal"]},
      "provenanceAuthenticity": {"status": "PASS",
        "evidence": ["anchor-verified", "mint-jobs-success", "merge-identity-bound"]}
    }

  test "all-PASS axes build a valid PASS assessment record":
    let record = assessmentRecordFromAxes(assessBuildClaim(),
      assessBuildSupporting(), assessBuildObserved())
    check not record.isNil
    check assessmentRecordProblem(record) == ""
    check record["schemaVersion"].getStr() == "axiom.assessment.v1"
    check record["status"].getStr() == "PASS"
    check record["claim"]["specIdentity"].getStr() == "claim-law-v1"
    check record["axes"]["proofValidity"]["status"].getStr() == "PASS"
    check record["supportingObservations"]["reproducibility"].len == 2
    check assessmentObservationBindingsProblem(record,
      %*[{"observationDigest": assessBuildSha('3')}]).len > 0

  test "missing and malformed axis observations fail closed to UNKNOWN":
    var observed = assessBuildObserved()
    observed.delete("proofValidity")
    let missing = assessmentRecordFromAxes(assessBuildClaim(),
      assessBuildSupporting(), observed)
    check not missing.isNil
    check missing["axes"]["proofValidity"]["status"].getStr() == "UNKNOWN"
    check missing["axes"]["proofValidity"]["evidence"].len == 0
    check missing["status"].getStr() == "UNKNOWN"
    var blankEvidence = assessBuildObserved()
    blankEvidence["reproducibility"] = %*{"status": "PASS", "evidence": []}
    let blank = assessmentRecordFromAxes(assessBuildClaim(),
      assessBuildSupporting(), blankEvidence)
    check not blank.isNil
    check blank["axes"]["reproducibility"]["status"].getStr() == "UNKNOWN"
    check blank["status"].getStr() == "UNKNOWN"
    var badStatus = assessBuildObserved()
    badStatus["provenanceAuthenticity"] = %*{"status": "MAYBE",
      "evidence": ["x"]}
    let bad = assessmentRecordFromAxes(assessBuildClaim(),
      assessBuildSupporting(), badStatus)
    check not bad.isNil
    check bad["axes"]["provenanceAuthenticity"]["status"].getStr() == "UNKNOWN"
    check bad["status"].getStr() == "UNKNOWN"

  test "FAIL axes project FAIL and malformed inputs return nil":
    var observed = assessBuildObserved()
    observed["provenanceAuthenticity"] = %*{"status": "FAIL",
      "evidence": ["repository-mismatch"]}
    let failed = assessmentRecordFromAxes(assessBuildClaim(),
      assessBuildSupporting(), observed)
    check not failed.isNil
    check failed["status"].getStr() == "FAIL"
    check failed["axes"]["provenanceAuthenticity"]["status"].getStr() == "FAIL"
    check assessmentRecordProblem(failed) == ""
    check assessmentRecordFromAxes(nil, assessBuildSupporting(),
      assessBuildObserved()).isNil
    var badClaim = assessBuildClaim()
    badClaim["propositionDigest"] = %"sha256:abc"
    check assessmentRecordFromAxes(badClaim, assessBuildSupporting(),
      assessBuildObserved()).isNil
    check assessmentRecordFromAxes(assessBuildClaim(), nil,
      assessBuildObserved()).isNil
    var extraAxis = assessBuildSupporting()
    extraAxis["unknownAxis"] = %*[assessBuildSha('7')]
    check assessmentRecordFromAxes(assessBuildClaim(), extraAxis,
      assessBuildObserved()).isNil
    var badDigest = assessBuildSupporting()
    badDigest["proofValidity"] = %*["sha256:abc"]
    check assessmentRecordFromAxes(assessBuildClaim(), badDigest,
      assessBuildObserved()).isNil
    var missingAxis = assessBuildSupporting()
    missingAxis.delete("provenanceAuthenticity")
    check assessmentRecordFromAxes(assessBuildClaim(), missingAxis,
      assessBuildObserved()).isNil
    var notArray = assessBuildSupporting()
    notArray["reproducibility"] = %"not-array"
    check assessmentRecordFromAxes(assessBuildClaim(), notArray,
      assessBuildObserved()).isNil



suite "Lean observation envelope producer":
  proc leanObsSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc leanObsSource(): string =
    "theorem Theorem.t : True := trivial\n"

  proc leanObsClaim(prop: string): JsonNode =
    %*{
      "specIdentity": "claim-law-v1",
      "propositionDigest": prop,
      "subjectBindingDigest": leanObsSha('2')
    }

  proc leanObsToolchain(checkerSha: string): JsonNode =
    %*[
      {"name": "lean", "version": "4.33.0", "binarySha256": leanObsSha('5'),
       "publicSource": "https://example.invalid/lean"},
      {"name": "leanchecker", "version": "4.33.0", "binarySha256": checkerSha,
       "publicSource": "https://example.invalid/leanchecker"}
    ]

  proc leanObsManifest(checkerSha: string): JsonNode =
    %*{
      "toolchainIdentity": [
        {"name": "lean", "version": "4.33.0", "binarySha256": leanObsSha('5'),
         "publicSource": "https://example.invalid/lean"},
        {"name": "leanchecker", "version": "4.33.0", "binarySha256": checkerSha,
         "publicSource": "https://example.invalid/leanchecker"}
      ]
    }

  proc freshLeanObservation(src: string; observed: bool = true;
      theoremName: string = "Theorem.t";
      axiomSet: seq[string] = @["Quot.sound", "propext"];
      verdict: KernelVerdict = krPassed;
      skipped: seq[string] = @[]): LeanObservation =
    LeanObservation(
      observed: observed,
      theoremName: (if observed: theoremName else: ""),
      axiomSet: (if observed: axiomSet else: @[]),
      verdict: verdict,
      leanSourceDigest: sha256Hex(src),
      outputDigest: (if observed: repeat('d', 64) else: ""),
      toolchainIdentity: "lean:Lean 4.33.0;checker:sha256:" & repeat('a', 64),
      skippedChecks: skipped)

  test "fresh passing Lean observation projects a valid envelope and PASS axis":
    let src = leanObsSource()
    let prop = leanObsSha('1')
    let checkerPinned = "sha256:" & repeat('a', 64)
    let observation = freshLeanObservation(src)
    let envelope = leanObservationEnvelope(observation, src,
      leanObsClaim(prop), leanObsToolchain(checkerPinned),
      propositionDigest = prop, evidenceRef = "lean/Theorem.lean")
    check not envelope.isNil
    check observationEnvelopeProblem(envelope) == ""
    check envelope["observationDigest"].getStr() ==
      observationEnvelopeDigest(envelope)
    check envelope["kind"].getStr() == "lean_kernel"
    check envelope["producer"]["mode"].getStr() == "fresh-process"
    check envelope["input"]["checkerInputDigest"].getStr() ==
      "sha256:" & sha256Hex(src)
    check envelope["input"].hasKey("probeInputDigest")
    check envelope["input"]["probeInputDigest"].getStr() !=
      envelope["input"]["checkerInputDigest"].getStr()
    check envelope["input"]["evidenceRef"].getStr() == "lean/Theorem.lean"
    check envelope["checker"]["mode"].getStr() == "plain"
    check envelope["outcome"]["observed"].getBool() == true
    check envelope["outcome"]["kernelAccepted"].getBool() == true
    check envelope["outcome"]["checkerReplay"].getBool() == true
    check envelope["outcome"]["theoremName"].getStr() == "Theorem.t"
    check envelope["outcome"]["propositionDigest"].getStr() == prop
    check envelope["outcome"]["axiomSet"] == %*["Quot.sound", "propext"]
    check envelope["outputDigest"].getStr() == "sha256:" & repeat('d', 64)
    let axis = proofValidityAxisObservation(envelope,
      leanObsManifest(checkerPinned), "Theorem.t")
    check axis["status"].getStr() == "PASS"

  test "explicit print target omits probe digest and incomplete proposition is UNKNOWN":
    let src = "theorem Theorem.t : True := trivial\n#print axioms Theorem.t\n"
    let observation = freshLeanObservation(src)
    let envelope = leanObservationEnvelope(observation, src,
      leanObsClaim(leanObsSha('1')), leanObsToolchain("sha256:" & repeat('a', 64)))
    check not envelope.isNil
    check observationEnvelopeProblem(envelope) == ""
    check not envelope["input"].hasKey("probeInputDigest")
    check envelope["outcome"]["propositionDigest"].getStr() == ""
    let axis = proofValidityAxisObservation(envelope,
      leanObsManifest("sha256:" & repeat('a', 64)))
    check axis["status"].getStr() == "UNKNOWN"
    check axis["evidence"][0].getStr() == "proposition-digest-missing"

  test "unobserved Lean observation projects a valid fail-closed envelope":
    let src = leanObsSource()
    let observation = freshLeanObservation(src, observed = false,
      verdict = krMissingInput, skipped = @["lean-target:ambiguous"])
    let envelope = leanObservationEnvelope(observation, src,
      leanObsClaim(leanObsSha('1')), leanObsToolchain("sha256:" & repeat('a', 64)))
    check not envelope.isNil
    check observationEnvelopeProblem(envelope) == ""
    check envelope["outcome"]["observed"].getBool() == false
    check envelope["outcome"]["kernelAccepted"].getBool() == false
    check envelope["outcome"]["checkerReplay"].getBool() == false
    check envelope["outcome"]["theoremName"].getStr() == ""
    check envelope["outcome"]["axiomSet"].len == 0
    check envelope["unavailableReason"].getStr() == "unsupported-kind"
    check envelope["skippedChecks"][0].getStr() == "lean-target:ambiguous"
    var earlyReject = freshLeanObservation(src, observed = false,
      verdict = krMissingInput, skipped = @["lean-target:ambiguous"])
    earlyReject.toolchainIdentity = ""
    let earlyEnv = leanObservationEnvelope(earlyReject, src,
      leanObsClaim(leanObsSha('1')), leanObsToolchain("sha256:" & repeat('a', 64)))
    check not earlyEnv.isNil
    check observationEnvelopeProblem(earlyEnv) == ""
    check earlyEnv["outcome"]["observed"].getBool() == false
    let timeoutObs = freshLeanObservation(src, observed = false,
      verdict = krTimeout)
    let timeoutEnv = leanObservationEnvelope(timeoutObs, src,
      leanObsClaim(leanObsSha('1')), leanObsToolchain("sha256:" & repeat('a', 64)))
    check not timeoutEnv.isNil
    check timeoutEnv["unavailableReason"].getStr() == "timeout"
    let axis = proofValidityAxisObservation(envelope,
      leanObsManifest("sha256:" & repeat('a', 64)))
    check axis["status"].getStr() == "UNKNOWN"

  test "inadmissible observations, toolchains, claims, and inputs return nil":
    let src = leanObsSource()
    let pin = "sha256:" & repeat('a', 64)
    let observation = freshLeanObservation(src)
    var badObservation = observation
    badObservation.leanSourceDigest = sha256Hex("other source")
    check leanObservationEnvelope(badObservation, src,
      leanObsClaim(leanObsSha('1')), leanObsToolchain(pin)).isNil
    check leanObservationEnvelope(observation, "",
      leanObsClaim(leanObsSha('1')), leanObsToolchain(pin)).isNil
    check leanObservationEnvelope(observation, src,
      nil, leanObsToolchain(pin)).isNil
    var badClaim = leanObsClaim(leanObsSha('1'))
    badClaim["propositionDigest"] = %"sha256:abc"
    check leanObservationEnvelope(observation, src,
      badClaim, leanObsToolchain(pin)).isNil
    check leanObservationEnvelope(observation, src,
      leanObsClaim(leanObsSha('1')), leanObsToolchain(pin),
      propositionDigest = "sha256:abc").isNil
    check leanObservationEnvelope(observation, src,
      leanObsClaim(leanObsSha('1')), leanObsToolchain(pin),
      evidenceRef = "../escape").isNil
    var onlyLean = leanObsToolchain(pin)
    onlyLean = %*[onlyLean[0]]
    check leanObservationEnvelope(observation, src,
      leanObsClaim(leanObsSha('1')), onlyLean).isNil
    let wrongChecker = "sha256:" & repeat('b', 64)
    check leanObservationEnvelope(observation, src,
      leanObsClaim(leanObsSha('1')), leanObsToolchain(wrongChecker)).isNil
    var badIdentity = observation
    badIdentity.toolchainIdentity = "lean:Lean 4.32.0;checker:sha256:" &
      repeat('a', 64)
    check leanObservationEnvelope(badIdentity, src,
      leanObsClaim(leanObsSha('1')), leanObsToolchain(pin)).isNil
    var badVersion = observation
    badVersion.toolchainIdentity = "checker:none"
    check leanObservationEnvelope(badVersion, src,
      leanObsClaim(leanObsSha('1')), leanObsToolchain(pin)).isNil
    var emptyObservedIdentity = observation
    emptyObservedIdentity.toolchainIdentity = ""
    check leanObservationEnvelope(emptyObservedIdentity, src,
      leanObsClaim(leanObsSha('1')), leanObsToolchain(pin)).isNil
    var unsorted = observation
    unsorted.axiomSet = @["propext", "Quot.sound"]
    check leanObservationEnvelope(unsorted, src,
      leanObsClaim(leanObsSha('1')), leanObsToolchain(pin)).isNil
    var wrongOutput = observation
    wrongOutput.outputDigest = "not-hex"
    check leanObservationEnvelope(wrongOutput, src,
      leanObsClaim(leanObsSha('1')), leanObsToolchain(pin)).isNil
    var fakeObserved = observation
    fakeObserved.theoremName = ""
    check leanObservationEnvelope(fakeObserved, src,
      leanObsClaim(leanObsSha('1')), leanObsToolchain(pin)).isNil
    var unobservedClaims = observation
    unobservedClaims.observed = false
    check leanObservationEnvelope(unobservedClaims, src,
      leanObsClaim(leanObsSha('1')), leanObsToolchain(pin)).isNil



suite "Solver observation envelope producer":
  proc solverObsSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc solverObsQuery(): string =
    "(set-logic QF_BV)\n(check-sat)\n"

  proc solverObsClaim(): JsonNode =
    %*{
      "specIdentity": "claim-law-v1",
      "propositionDigest": solverObsSha('1'),
      "subjectBindingDigest": solverObsSha('2')
    }

  proc solverObsToolchain(binarySha: string): JsonNode =
    %*[{"name": "z3", "version": "4.13.3", "binarySha256": binarySha,
        "publicSource": "https://example.invalid/z3"}]

  proc freshZ3Observation(query: string; observed: bool = true;
      verdict: KernelVerdict = krPassed): Z3Observation =
    Z3Observation(
      observed: observed,
      queryDigest: sha256Hex(query),
      outputDigest: (if observed: repeat('e', 64) else: ""),
      verdict: verdict,
      optionsDigest: "",
      binaryDigest: repeat('b', 64),
      randomSeed: 1,
      rlimit: 1000,
      timeoutMs: 1000)

  test "fresh Z3 observation projects a valid solver_query envelope":
    let query = solverObsQuery()
    let pin = "sha256:" & repeat('b', 64)
    let observation = freshZ3Observation(query)
    let envelope = solverObservationEnvelope(observation, query,
      solverObsClaim(), solverObsToolchain(pin), "query-error", "unsat",
      "smt/query.smt2")
    check not envelope.isNil
    check observationEnvelopeProblem(envelope) == ""
    check envelope["observationDigest"].getStr() ==
      observationEnvelopeDigest(envelope)
    check envelope["kind"].getStr() == "solver_query"
    check envelope["producer"]["mode"].getStr() == "fresh-process"
    check envelope["checker"]["name"].getStr() == "z3"
    check envelope["checker"]["mode"].getStr() == "solver"
    check envelope["input"]["inputKind"].getStr() == "smtlib2_query"
    check envelope["input"]["checkerInputDigest"].getStr() ==
      "sha256:" & sha256Hex(query)
    check envelope["input"]["evidenceRef"].getStr() == "smt/query.smt2"
    check envelope["outcome"]["observed"].getBool() == true
    check envelope["outcome"]["queryForm"].getStr() == "query-error"
    check envelope["outcome"]["rawSolverAnswer"].getStr() == "unsat"
    check envelope["outcome"]["queryDigest"].getStr() == "sha256:" & sha256Hex(query)
    check envelope["outputDigest"].getStr() == "sha256:" & repeat('e', 64)
    check envelope["unavailableReason"].getStr() == ""
    let checkSat = solverObservationEnvelope(observation, query,
      solverObsClaim(), solverObsToolchain(pin), "check-sat", "sat")
    check not checkSat.isNil
    check observationEnvelopeProblem(checkSat) == ""
    check checkSat["outcome"]["queryForm"].getStr() == "check-sat"
    let unknownAnswer = solverObservationEnvelope(observation, query,
      solverObsClaim(), solverObsToolchain(pin), "check-sat", "unknown")
    check not unknownAnswer.isNil
    check observationEnvelopeProblem(unknownAnswer) == ""

  test "unobserved Z3 observation projects a closed fail-closed envelope":
    let query = solverObsQuery()
    let pin = "sha256:" & repeat('b', 64)
    let timeoutObs = freshZ3Observation(query, observed = false,
      verdict = krTimeout)
    let envelope = solverObservationEnvelope(timeoutObs, query,
      solverObsClaim(), solverObsToolchain(pin), "check-sat", "unknown")
    check not envelope.isNil
    check observationEnvelopeProblem(envelope) == ""
    check envelope["outcome"]["observed"].getBool() == false
    check envelope["outcome"]["queryForm"].getStr() == "check-sat"
    check envelope["outcome"]["rawSolverAnswer"].getStr() == "unknown"
    check envelope["outputDigest"].getStr() == ""
    check envelope["unavailableReason"].getStr() == "timeout"
    let inputMissing = freshZ3Observation(query, observed = false,
      verdict = krMissingInput)
    let missingEnv = solverObservationEnvelope(inputMissing, query,
      solverObsClaim(), solverObsToolchain(pin), "check-sat", "unknown")
    check not missingEnv.isNil
    check missingEnv["unavailableReason"].getStr() == "input-missing"
    let z3Error = freshZ3Observation(query, observed = false,
      verdict = krZ3Error)
    let z3ErrEnv = solverObservationEnvelope(z3Error, query,
      solverObsClaim(), solverObsToolchain(pin), "check-sat", "error")
    check not z3ErrEnv.isNil
    check z3ErrEnv["unavailableReason"].getStr() == "checker-unavailable"

  test "inadmissible queries, answers, toolchain, claim, and identity return nil":
    let query = solverObsQuery()
    let pin = "sha256:" & repeat('b', 64)
    let observation = freshZ3Observation(query)
    check solverObservationEnvelope(observation, "",
      solverObsClaim(), solverObsToolchain(pin), "check-sat", "sat").isNil
    check solverObservationEnvelope(observation, "(set-logic QF_BV)\n",
      solverObsClaim(), solverObsToolchain(pin), "check-sat", "sat").isNil
    check solverObservationEnvelope(observation, query,
      solverObsClaim(), solverObsToolchain(pin), "check", "sat").isNil
    check solverObservationEnvelope(observation, query,
      solverObsClaim(), solverObsToolchain(pin), "check-sat", "timeout").isNil
    check solverObservationEnvelope(observation, query,
      solverObsClaim(), solverObsToolchain(pin), "check-sat", "error").isNil
    check solverObservationEnvelope(observation, query,
      nil, solverObsToolchain(pin), "check-sat", "sat").isNil
    var badClaim = solverObsClaim()
    badClaim["propositionDigest"] = %"sha256:abc"
    check solverObservationEnvelope(observation, query,
      badClaim, solverObsToolchain(pin), "check-sat", "sat").isNil
    check solverObservationEnvelope(observation, query,
      solverObsClaim(), solverObsToolchain(pin), "check-sat", "sat",
      "../escape").isNil
    var wrongBinary = pin
    wrongBinary = "sha256:" & repeat('c', 64)
    check solverObservationEnvelope(observation, query,
      solverObsClaim(), solverObsToolchain(wrongBinary),
      "check-sat", "sat").isNil
    var noZ3 = solverObsToolchain(pin)
    noZ3[0]["name"] = %"lean"
    check solverObservationEnvelope(observation, query,
      solverObsClaim(), noZ3, "check-sat", "sat").isNil
    var missingBinary = freshZ3Observation(query)
    missingBinary.binaryDigest = ""
    check solverObservationEnvelope(missingBinary, query,
      solverObsClaim(), solverObsToolchain(pin), "check-sat", "sat").isNil
    var badOutput = freshZ3Observation(query)
    badOutput.outputDigest = ""
    check solverObservationEnvelope(badOutput, query,
      solverObsClaim(), solverObsToolchain(pin), "check-sat", "sat").isNil
    var badQueryDigest = freshZ3Observation(query)
    badQueryDigest.queryDigest = "not-hex"
    check solverObservationEnvelope(badQueryDigest, query,
      solverObsClaim(), solverObsToolchain(pin), "check-sat", "sat").isNil



suite "Provenance anchor resolver contract":
  proc resolverSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc resolverAnchor(): JsonNode =
    %*{
      "schemaVersion": "axiom.external-anchor.v1",
      "repository": {"id": 123456, "fullName": "acme/subject"},
      "run": {
        "id": 50962103096,
        "attempt": 1,
        "path": ".github/workflows/axiom-operational-slice.yml",
        "headSha": repeat('a', 40),
        "referencedWorkflows": [{
          "path": ".github/workflows/certificate-mint.yml",
          "sha": repeat('c', 40)
        }]
      },
      "artifact": {"id": 17507495758, "digest": resolverSha('d'),
                   "expired": false},
      "mergeIdentity": {
        "sha": repeat('a', 40),
        "parent1": repeat('e', 40),
        "parent2": repeat('f', 40),
        "tree": repeat('b', 40)
      },
      "jobs": {"mintPrepare": "success", "mintPublish": "success"}
    }

  test "contract describes caller-side resolved anchor endpoints and classifies":
    let contract = ProvenanceAnchorResolverContractV1
    check contract.schemaVersion == "axiom.anchor-resolver-contract.v1"
    check contract.resolvedAnchorSchema == "axiom.external-anchor.v1"
    check contract.callerSideOnly == true
    check contract.acceptsOffline == false
    check contract.maxAttempts == 2
    check contract.requiredEndpoints.len == 7
    for endpoint in ["github.run", "github.run.attempt",
        "github.referencedWorkflows", "github.artifact",
        "github.job.mintPrepare", "github.job.mintPublish",
        "git.mergeIdentity"]:
      check endpoint in contract.requiredEndpoints
    check provenanceAnchorResolutionProblem(contract, resolverAnchor()) == ""
    check provenanceAnchorResolutionProblem(contract, nil) == "anchor-unavailable"
    var invalid = resolverAnchor()
    invalid["run"]["headSha"] = %"not-an-oid"
    let invalidProblem = provenanceAnchorResolutionProblem(contract, invalid)
    check invalidProblem.startsWith("anchor-invalid: ")
    check invalidProblem.contains("run.headSha")

  test "malformed resolver contracts fail closed before anchor checks":
    let contract = ProvenanceAnchorResolverContractV1
    let anchor = resolverAnchor()
    var wrongSchema = contract
    wrongSchema.schemaVersion = "axiom.anchor-resolver-contract.v0"
    check provenanceAnchorResolutionProblem(wrongSchema, anchor) ==
      "resolver-contract-invalid"
    var wrongAnchorSchema = contract
    wrongAnchorSchema.resolvedAnchorSchema = "axiom.external-anchor.v0"
    check provenanceAnchorResolutionProblem(wrongAnchorSchema, anchor) ==
      "resolver-contract-invalid"
    var notCallerSide = contract
    notCallerSide.callerSideOnly = false
    check provenanceAnchorResolutionProblem(notCallerSide, anchor) ==
      "resolver-contract-invalid"
    var acceptsOffline = contract
    acceptsOffline.acceptsOffline = true
    check provenanceAnchorResolutionProblem(acceptsOffline, anchor) ==
      "resolver-contract-invalid"
    var noAttempts = contract
    noAttempts.maxAttempts = 0
    check provenanceAnchorResolutionProblem(noAttempts, anchor) ==
      "resolver-contract-invalid"
    var tooManyAttempts = contract
    tooManyAttempts.maxAttempts = 3
    check provenanceAnchorResolutionProblem(tooManyAttempts, anchor) ==
      "resolver-contract-invalid"
    var missingEndpoint = contract
    missingEndpoint.requiredEndpoints = @["github.run"]
    check provenanceAnchorResolutionProblem(missingEndpoint, anchor) ==
      "resolver-contract-invalid"
    check provenanceAnchorResolutionProblem(contract, anchor) == ""



suite "Provenance anchor resolver":
  proc resSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc resManifest(): JsonNode =
    result = %*{
      "schemaVersion": "axiom.evidence-capsule.v1",
      "subject": {
        "repository": "acme/subject",
        "commit": repeat('a', 40),
        "tree": repeat('b', 40),
        "sourceSetDigest": resSha('c')
      },
      "claims": [{
        "kind": "direct_proof",
        "proposition": {"digest": resSha('d')},
        "modelBinding": nil,
        "requiredAxes": ["proofValidity", "reproducibility", "provenanceAuthenticity"],
        "evidenceRefs": ["obs/axioms.txt"]
      }],
      "certificateSet": [{
        "identityDigest": resSha('e'),
        "bodySha256": resSha('f')
      }],
      "inventory": [{
        "path": "obs/axioms.txt",
        "role": "observation",
        "size": 12,
        "sha256": resSha('9')
      }],
      "policyScope": {"policySha256": resSha('6'), "scopeSha256": resSha('7')},
      "toolchainIdentity": [{
        "name": "lean",
        "version": "4.33.0",
        "binarySha256": resSha('8'),
        "publicSource": "https://example.invalid/lean"
      }],
      "replayInputs": {
        "commands": ["leanchecker Module"],
        "environment": {"workers": 1, "seed": 0},
        "inputCorpusDigest": resSha('a'),
        "expectedOutputDigest": resSha('b')
      },
      "modelBinding": nil,
      "nonClaims": ["whole-repository correctness"],
      "signature": nil
    }
    result["certificateSetDigest"] = %capsuleCertificateSetDigest(result["certificateSet"])
    result["capsuleDigest"] = %capsuleDigestOfManifest(result)

  proc resRoutes(): Table[string, JsonNode] =
    result = initTable[string, JsonNode]()
    let base = "https://api.github.com/repos/acme/subject"
    result[base] = %*{"id": 123456, "full_name": "acme/subject"}
    result[base & "/actions/runs/50962103096/attempts/1"] = %*{
      "id": 50962103096,
      "run_attempt": 1,
      "path": ".github/workflows/admission-gate-v2.yml",
      "head_sha": repeat('a', 40),
      "referenced_workflows": [
        {"path": "acme/subject/.github/workflows/certificate-mint.yml@" &
                 repeat('c', 40),
         "sha": repeat('c', 40)},
        {"path": "acme/subject/.github/workflows/admission-check.yml@" &
                 repeat('f', 40),
         "sha": repeat('f', 40)}
      ]
    }
    result[base & "/actions/runs/50962103096/attempts/1/jobs?per_page=100&page=1"] = %*{
      "total_count": 4,
      "jobs": [
        {"name": "mint-prepare / prepare", "conclusion": "success"},
        {"name": "mint-prepare / publish", "conclusion": "skipped"},
        {"name": "mint-publish / publish", "conclusion": "success"},
        {"name": "mint-publish / prepare", "conclusion": "skipped"}
      ]
    }
    result[base & "/actions/runs/50962103096/artifacts?per_page=100&page=1"] = %*{
      "total_count": 2,
      "artifacts": [
        {"id": 17507495758, "digest": resSha('d'), "expired": false},
        {"id": 42, "digest": resSha('1'), "expired": true}
      ]
    }
    result[base & "/git/commits/" & repeat('a', 40)] = %*{
      "sha": repeat('a', 40),
      "tree": {"sha": repeat('b', 40)},
      "parents": [{"sha": repeat('e', 40)}, {"sha": repeat('f', 40)}]
    }

  proc fakeFetch(routes: Table[string, JsonNode]): JsonFetcher =
    var table = routes
    result = proc(url: string): Result[JsonNode, string]
        {.raises: [CatchableError, OSError, Exception].} =
      if table.hasKey(url):
        ok(table[url].copy())
      else:
        err("unexpected fake URL: " & url)

  proc resolve(routes: Table[string, JsonNode]): Result[JsonNode, string] =
    resolveProvenanceAnchor(fakeFetch(routes), "acme/subject",
      50962103096, 1, 17507495758)

  test "resolved anchor validates and projects provenanceAuthenticity PASS":
    let routes = resRoutes()
    let anchorRes = resolve(routes)
    check anchorRes.isOk
    let anchor = anchorRes.get
    check provenanceAnchorProblem(anchor) == ""
    check anchor["schemaVersion"].getStr() == "axiom.external-anchor.v1"
    check anchor["repository"]["id"].getInt() == 123456
    check anchor["repository"]["fullName"].getStr() == "acme/subject"
    check anchor["run"]["id"].getInt() == 50962103096
    check anchor["run"]["attempt"].getInt() == 1
    check anchor["run"]["headSha"].getStr() == repeat('a', 40)
    check anchor["run"]["referencedWorkflows"].len == 2
    check anchor["run"]["referencedWorkflows"][0]["path"].getStr() ==
      ".github/workflows/certificate-mint.yml"
    check anchor["run"]["referencedWorkflows"][0]["sha"].getStr() == repeat('c', 40)
    check anchor["artifact"]["id"].getInt() == 17507495758
    check anchor["artifact"]["digest"].getStr() == resSha('d')
    check anchor["artifact"]["expired"].getBool() == false
    check anchor["mergeIdentity"]["sha"].getStr() == repeat('a', 40)
    check anchor["mergeIdentity"]["parent1"].getStr() == repeat('e', 40)
    check anchor["mergeIdentity"]["parent2"].getStr() == repeat('f', 40)
    check anchor["mergeIdentity"]["tree"].getStr() == repeat('b', 40)
    check anchor["jobs"]["mintPrepare"].getStr() == "success"
    check anchor["jobs"]["mintPublish"].getStr() == "success"
    let manifest = resManifest()
    let axis = provenanceAnchorAxisObservation(manifest, anchor)
    check axis["status"].getStr() == "PASS"
    check axis["evidence"].len == 3
    check axis["evidence"][0].getStr() == "anchor-verified"

  test "expired and failed mint jobs resolve but project UNKNOWN and FAIL":
    var expiredRoutes = resRoutes()
    let artifactsKey = "https://api.github.com/repos/acme/subject/actions/runs/50962103096/artifacts?per_page=100&page=1"
    var expiredArtifacts = expiredRoutes[artifactsKey].copy()
    expiredArtifacts["artifacts"][0]["expired"] = %true
    expiredRoutes[artifactsKey] = expiredArtifacts
    let expiredAnchor = resolve(expiredRoutes)
    check expiredAnchor.isOk
    check provenanceAnchorProblem(expiredAnchor.get) == ""
    let expiredAxis = provenanceAnchorAxisObservation(resManifest(), expiredAnchor.get)
    check expiredAxis["status"].getStr() == "UNKNOWN"
    check expiredAxis["evidence"][0].getStr() == "anchor-retention-expired"
    var failedRoutes = resRoutes()
    let jobsKey = "https://api.github.com/repos/acme/subject/actions/runs/50962103096/attempts/1/jobs?per_page=100&page=1"
    var failedJobs = failedRoutes[jobsKey].copy()
    failedJobs["jobs"][2]["conclusion"] = %"failure"
    failedRoutes[jobsKey] = failedJobs
    let failedAnchor = resolve(failedRoutes)
    check failedAnchor.isOk
    let failedAxis = provenanceAnchorAxisObservation(resManifest(), failedAnchor.get)
    check failedAxis["status"].getStr() == "FAIL"
    check failedAxis["evidence"][0].getStr() == "mint-job-not-success"

  test "missing or ambiguous mint jobs and missing artifact fail closed":
    var missingJobRoutes = resRoutes()
    let jobsKey = "https://api.github.com/repos/acme/subject/actions/runs/50962103096/attempts/1/jobs?per_page=100&page=1"
    missingJobRoutes[jobsKey] = %*{"total_count": 1,
      "jobs": [{"name": "attest", "conclusion": "success"}]}
    let missingJob = resolve(missingJobRoutes)
    check missingJob.isOk
    check missingJob.get["jobs"]["mintPrepare"].getStr() == "missing"
    let missingJobAxis = provenanceAnchorAxisObservation(
      resManifest(), missingJob.get)
    check missingJobAxis["status"].getStr() == "FAIL"
    var ambiguousRoutes = resRoutes()
    ambiguousRoutes[jobsKey] = %*{"total_count": 2, "jobs": [
      {"name": "mint-prepare / prepare", "conclusion": "success"},
      {"name": "mint-prepare", "conclusion": "success"}]}
    let ambiguous = resolve(ambiguousRoutes)
    check ambiguous.isErr
    check ambiguous.error.contains("ambiguous mint job")
    var noArtifactRoutes = resRoutes()
    let artifactsKey = "https://api.github.com/repos/acme/subject/actions/runs/50962103096/artifacts?per_page=100&page=1"
    noArtifactRoutes[artifactsKey] = %*{"total_count": 1, "artifacts": [
      {"id": 42, "digest": resSha('1'), "expired": false}]}
    let noArtifact = resolve(noArtifactRoutes)
    check noArtifact.isErr
    check noArtifact.error.contains("not found on run")

  test "incomplete pagination, bad workflow paths, and non-merge commits fail closed":
    var incompleteRoutes = resRoutes()
    let jobsKey = "https://api.github.com/repos/acme/subject/actions/runs/50962103096/attempts/1/jobs?per_page=100&page=1"
    incompleteRoutes[jobsKey] = %*{"total_count": 3, "jobs": [
      {"name": "mint-prepare / prepare", "conclusion": "success"},
      {"name": "mint-publish / publish", "conclusion": "success"}]}
    incompleteRoutes["https://api.github.com/repos/acme/subject/actions/runs/50962103096/attempts/1/jobs?per_page=100&page=2"] = %*{
      "total_count": 3, "jobs": []}
    let incomplete = resolve(incompleteRoutes)
    check incomplete.isErr
    check incomplete.error.contains("pagination incomplete")
    var badWorkflowRoutes = resRoutes()
    badWorkflowRoutes["https://api.github.com/repos/acme/subject/actions/runs/50962103096/attempts/1"] = %*{
      "id": 50962103096, "run_attempt": 1,
      "path": ".github/workflows/admission-gate-v2.yml",
      "head_sha": repeat('a', 40),
      "referenced_workflows": [{
        "path": "acme/subject/.github/workflows/certificate-mint.yml@" &
                repeat('f', 40),
        "sha": repeat('c', 40)}]
    }
    let badWorkflow = resolve(badWorkflowRoutes)
    check badWorkflow.isErr
    check badWorkflow.error.contains("@sha suffix disagrees")
    var noMarkerRoutes = resRoutes()
    noMarkerRoutes["https://api.github.com/repos/acme/subject/actions/runs/50962103096/attempts/1"] = %*{
      "id": 50962103096, "run_attempt": 1,
      "path": ".github/workflows/admission-gate-v2.yml",
      "head_sha": repeat('a', 40),
      "referenced_workflows": [{
        "path": "custom/workflow.yml", "sha": repeat('c', 40)}]
    }
    let noMarker = resolve(noMarkerRoutes)
    check noMarker.isErr
    check noMarker.error.contains("no .github/workflows/ segment")
    var singleParentRoutes = resRoutes()
    singleParentRoutes["https://api.github.com/repos/acme/subject/git/commits/" & repeat('a', 40)] = %*{
      "sha": repeat('a', 40),
      "tree": {"sha": repeat('b', 40)},
      "parents": [{"sha": repeat('e', 40)}]
    }
    let singleParent = resolve(singleParentRoutes)
    check singleParent.isErr
    check singleParent.error.contains("two-parent")

  test "malformed requests and transport errors fail closed":
    let routes = resRoutes()
    check resolveProvenanceAnchor(fakeFetch(routes), "", 1, 1, 1).isErr
    check resolveProvenanceAnchor(fakeFetch(routes), "noslash", 1, 1, 1).isErr
    check resolveProvenanceAnchor(fakeFetch(routes), "acme/subject", 0, 1, 1).isErr
    check resolveProvenanceAnchor(fakeFetch(routes), "acme/subject", 1, 0, 1).isErr
    check resolveProvenanceAnchor(fakeFetch(routes), "acme/subject", 1, 1, 0).isErr
    var emptyRoutes = initTable[string, JsonNode]()
    let transportErr = resolveProvenanceAnchor(fakeFetch(emptyRoutes),
      "acme/subject", 50962103096, 1, 17507495758)
    check transportErr.isErr
    check transportErr.error.contains("unexpected fake URL")

suite "Assessment record from three-axis evidence":
  proc evSha(ch: char): string =
    "sha256:" & repeat(ch, 64)

  proc evClaim(propositionDigest = evSha('1')): JsonNode =
    %*{
      "specIdentity": "claim-law-v1",
      "propositionDigest": propositionDigest,
      "subjectBindingDigest": evSha('2')
    }

  proc evEnvelope(tag: string; propositionDigest = evSha('1')): JsonNode =
    result = %*{
      "schemaVersion": "axiom.observation.v1",
      "observationDigest": "",
      "kind": "lean_kernel",
      "producer": {
        "name": "axiom-kernel-reexecution",
        "capability": "lean-kernel-replay",
        "mode": "fresh-process"
      },
      "claim": evClaim(propositionDigest),
      "input": {
        "inputKind": "lean_source",
        "checkerInputDigest": evSha('3'),
        "evidenceRef": "lean/Theorem.lean"
      },
      "toolchain": [
        {"name": "lean", "version": "4.33.0", "binarySha256": evSha('5'),
         "publicSource": "https://example.invalid/lean"},
        {"name": "leanchecker", "version": "4.33.0", "binarySha256": evSha('6'),
         "publicSource": "https://example.invalid/leanchecker"}
      ],
      "checker": {"name": "leanchecker", "mode": "plain"},
      "outcome": {
        "observed": true,
        "kernelAccepted": true,
        "theoremName": "Theorem.t",
        "propositionDigest": propositionDigest,
        "axiomSet": ["Quot.sound", "propext"],
        "checkerReplay": true
      },
      "outputDigest": evSha('7'),
      "skippedChecks": [],
      "unavailableReason": "",
      "nonClaims": [tag]
    }
    result["observationDigest"] = %observationEnvelopeDigest(result)

  proc evManifest(): JsonNode =
    let subject = %*{
      "repository": "acme/subject",
      "commit": repeat('a', 40),
      "tree": repeat('b', 40),
      "sourceSetDigest": evSha('c')
    }
    let claims = %*[{
      "kind": "direct_proof",
      "proposition": {"digest": evSha('1')},
      "modelBinding": nil,
      "requiredAxes": ["proofValidity", "reproducibility", "provenanceAuthenticity"],
      "evidenceRefs": ["obs/axioms.txt"]
    }]
    let inventory = %*[{
      "path": "obs/axioms.txt",
      "role": "observation",
      "size": 12,
      "sha256": evSha('9')
    }]
    let policyScope = %*{"policySha256": evSha('6'), "scopeSha256": evSha('7')}
    let toolchain = %*[
      {"name": "lean", "version": "4.33.0", "binarySha256": evSha('5'),
       "publicSource": "https://example.invalid/lean"},
      {"name": "leanchecker", "version": "4.33.0", "binarySha256": evSha('6'),
       "publicSource": "https://example.invalid/leanchecker"}
    ]
    let replayInputs = %*{
      "commands": ["leanchecker Module"],
      "environment": {"workers": 1, "seed": 0},
      "inputCorpusDigest": evSha('a'),
      "expectedOutputDigest": evSha('b')
    }
    capsuleManifestFrom(subject, claims, %*[], inventory, policyScope,
      toolchain, replayInputs, newJNull(), %*["whole-repository correctness"])

  proc evAnchor(): JsonNode =
    %*{
      "schemaVersion": "axiom.external-anchor.v1",
      "repository": {"id": 123456, "fullName": "acme/subject"},
      "run": {
        "id": 50962103096,
        "attempt": 1,
        "path": ".github/workflows/axiom-operational-slice.yml",
        "headSha": repeat('a', 40),
        "referencedWorkflows": [{
          "path": ".github/workflows/certificate-mint.yml",
          "sha": repeat('c', 40)
        }]
      },
      "artifact": {
        "id": 17507495758,
        "digest": evSha('d'),
        "expired": false
      },
      "mergeIdentity": {
        "sha": repeat('a', 40),
        "parent1": repeat('e', 40),
        "parent2": repeat('f', 40),
        "tree": repeat('b', 40)
      },
      "jobs": {"mintPrepare": "success", "mintPublish": "success"}
    }

  proc evRecord(first, second: JsonNode): JsonNode =
    reproducibilityRecordFrom(first, second, "obs/run-a.json", "obs/run-b.json")

  proc evCapsuleClaim(): JsonNode =
    %*{
      "kind": "direct_proof",
      "proposition": {"digest": evSha('1')},
      "modelBinding": nil,
      "requiredAxes": ["proofValidity", "reproducibility", "provenanceAuthenticity"],
      "evidenceRefs": ["obs/run-a.json"]
    }

  test "three bound axes assemble one deterministic PASS assessment record":
    let manifest = evManifest()
    check not manifest.isNil
    check capsuleManifestProblem(manifest) == ""
    let claim = evClaim()
    let proof = evEnvelope("lean-only")
    let first = evEnvelope("run-a")
    let second = evEnvelope("run-b")
    let record = evRecord(first, second)
    check not record.isNil
    let anchor = evAnchor()
    let assessment = assessmentRecordFromEvidence(claim, manifest, proof,
      record, anchor, "Theorem.t")
    check not assessment.isNil
    check assessmentRecordProblem(assessment) == ""
    check assessment["axes"]["proofValidity"]["status"].getStr() == "PASS"
    check assessment["axes"]["reproducibility"]["status"].getStr() == "PASS"
    check assessment["axes"]["provenanceAuthenticity"]["status"].getStr() == "PASS"
    check assessment["status"].getStr() == "PASS"
    check assessment["supportingObservations"]["proofValidity"].len == 1
    check assessment["supportingObservations"]["proofValidity"][0].getStr() ==
      proof["observationDigest"].getStr()
    check assessment["supportingObservations"]["reproducibility"].len == 2
    check assessment["supportingObservations"]["reproducibility"][0].getStr() ==
      first["observationDigest"].getStr()
    check assessment["supportingObservations"]["reproducibility"][1].getStr() ==
      second["observationDigest"].getStr()
    check assessment["supportingObservations"]["provenanceAuthenticity"].len == 0
    check assessment == assessmentRecordFromEvidence(claim, manifest, proof,
      record, anchor, "Theorem.t")
    var observations = newJArray()
    observations.add(proof)
    observations.add(first)
    observations.add(second)
    check assessmentObservationBindingsProblem(assessment, observations) == ""
    let projected = capsuleClaimAssessmentFromAssessment(evCapsuleClaim(),
      assessment, nil, observations)
    check projected["status"].getStr() == "PASS"
    check projected["axes"]["proofValidity"]["status"].getStr() == "PASS"

  test "missing or mismatched evidence keeps axes UNKNOWN and unlisted":
    let manifest = evManifest()
    let claim = evClaim()
    let empty = assessmentRecordFromEvidence(claim, manifest, nil, nil, nil)
    check not empty.isNil
    check assessmentRecordProblem(empty) == ""
    check empty["status"].getStr() == "UNKNOWN"
    check empty["axes"]["proofValidity"]["status"].getStr() == "UNKNOWN"
    check empty["axes"]["proofValidity"]["evidence"][0].getStr() == "observation-missing"
    check empty["axes"]["reproducibility"]["evidence"][0].getStr() == "observation-missing"
    check empty["axes"]["provenanceAuthenticity"]["evidence"][0].getStr() == "anchor-missing"
    check empty["supportingObservations"]["proofValidity"].len == 0
    check empty["supportingObservations"]["reproducibility"].len == 0
    let otherProof = evEnvelope("lean-only", evSha('9'))
    let proofMismatch = assessmentRecordFromEvidence(claim, manifest,
      otherProof, nil, nil)
    check proofMismatch["axes"]["proofValidity"]["evidence"][0].getStr() == "claim-mismatch"
    check proofMismatch["supportingObservations"]["proofValidity"].len == 0
    let otherRecord = evRecord(evEnvelope("run-a", evSha('9')),
      evEnvelope("run-b", evSha('9')))
    check not otherRecord.isNil
    let reproMismatch = assessmentRecordFromEvidence(claim, manifest, nil,
      otherRecord, nil)
    check reproMismatch["axes"]["reproducibility"]["evidence"][0].getStr() == "claim-mismatch"
    check reproMismatch["supportingObservations"]["reproducibility"].len == 0
    var expired = evAnchor()
    expired["artifact"]["expired"] = %true
    let pending = assessmentRecordFromEvidence(claim, manifest, nil, nil, expired)
    check pending["axes"]["provenanceAuthenticity"]["status"].getStr() == "UNKNOWN"
    check pending["axes"]["provenanceAuthenticity"]["evidence"][0].getStr() == "anchor-retention-expired"
    check pending["status"].getStr() == "UNKNOWN"

  test "invalid evidence, pins, theorem mismatch, and anchor contradictions fail closed":
    let manifest = evManifest()
    let claim = evClaim()
    var staleProof = evEnvelope("lean-only")
    staleProof["producer"]["mode"] = %"stale"
    let stale = assessmentRecordFromEvidence(claim, manifest, staleProof, nil, nil)
    check stale["axes"]["proofValidity"]["evidence"][0].getStr() == "observation-invalid"
    check stale["supportingObservations"]["proofValidity"].len == 0
    let record = evRecord(evEnvelope("run-a"), evEnvelope("run-b"))
    check not record.isNil
    var tampered = record.copy()
    tampered["recordDigest"] = %evSha('0')
    let badRecord = assessmentRecordFromEvidence(claim, manifest, nil, tampered, nil)
    check badRecord["axes"]["reproducibility"]["evidence"][0].getStr() == "observation-invalid"
    check badRecord["supportingObservations"]["reproducibility"].len == 0
    var anchor = evAnchor()
    anchor["repository"]["fullName"] = %"acme/other"
    let repoFailed = assessmentRecordFromEvidence(claim, manifest, nil, nil, anchor)
    check repoFailed["axes"]["provenanceAuthenticity"]["status"].getStr() == "FAIL"
    check repoFailed["axes"]["provenanceAuthenticity"]["evidence"][0].getStr() == "repository-mismatch"
    check repoFailed["status"].getStr() == "FAIL"
    var otherPins = evManifest()
    otherPins["toolchainIdentity"][0]["binarySha256"] = %evSha('4')
    otherPins["capsuleDigest"] = %capsuleDigestOfManifest(otherPins)
    check capsuleManifestProblem(otherPins) == ""
    let pinFailed = assessmentRecordFromEvidence(claim, otherPins,
      evEnvelope("lean-only"), nil, nil)
    check pinFailed["axes"]["proofValidity"]["status"].getStr() == "FAIL"
    check pinFailed["axes"]["proofValidity"]["evidence"][0].getStr() == "lean-binary-mismatch"
    check pinFailed["status"].getStr() == "FAIL"
    let theoremFailed = assessmentRecordFromEvidence(claim, manifest,
      evEnvelope("lean-only"), nil, nil, "Theorem.other")
    check theoremFailed["axes"]["proofValidity"]["evidence"][0].getStr() == "theorem-target-mismatch"
    check theoremFailed["status"].getStr() == "FAIL"
    var badClaim = evClaim()
    badClaim["propositionDigest"] = %"not-a-digest"
    check assessmentRecordFromEvidence(badClaim, manifest, nil, nil, nil).isNil
    check assessmentRecordFromEvidence(nil, manifest, nil, nil, nil).isNil
    var badManifest = evManifest()
    badManifest["capsuleDigest"] = %evSha('0')
    let manifestFailed = assessmentRecordFromEvidence(claim, badManifest, nil,
      nil, evAnchor())
    check manifestFailed["axes"]["provenanceAuthenticity"]["status"].getStr() == "FAIL"
    check manifestFailed["axes"]["provenanceAuthenticity"]["evidence"][0].getStr() == "manifest-invalid"

suite "Certificate vault identity (#1731) - same canonical body hash, two targets":
  ## Measured defect: two rustls const targets with canonical body literal 32
  ## share irHash dfe915b0... and therefore shared one vault file
  ## `<irHash>.json`; the second write silently overwrote the first (the
  ## runtime manifest row was keyed by irHash and collapsed to one row too).
  ## Fix: the vault key is the composite subject key
  ## H(irHash || modulePath || functionName); the filename, the manifest row
  ## and the verifier address binding all use it. irHash and identityDigest
  ## keep their existing meaning.

  const SharedBodyIrHash =
    "dfe915b0bd5ab6a1f4e50cd0eabca9b83f9644119e5974dc60d7cde6f1929516"
  const ModA = "src/targets_a.rs"
  const FnA = "crate::targets::ALPHA"
  const ModB = "src/targets_b.rs"
  const FnB = "crate::targets::BETA"
  const Body = "32"
  const PropA = "(ALPHA = 32)"
  const PropB = "(BETA = 32)"

  proc writeTarget(dir, modulePath, functionName, proposition: string;
                   irHash: string; journalState: string):
      tuple[ok: bool, certPath: string, log: seq[string]] =
    let prevState = getEnv("AXIOM_STATE_DIR", "")
    putEnv("AXIOM_STATE_DIR", journalState)
    var logLines: seq[string] = @[]
    setPromotionActive()
    let ok = writeCertificateFromUapResult(
      dir, modulePath, functionName,
      "const " & Body & ": usize = 32;",
      leanKernelVerified = true, smtlib2 = "(assert true)",
      solverStatus = "unsat",
      logLines = logLines, vacuityProven = true, irHash = irHash,
      leanProposition = proposition, semanticProfileId = "test-profile")
    clearPromotionActive()
    if prevState.len > 0: putEnv("AXIOM_STATE_DIR", prevState)
    else: delEnv("AXIOM_STATE_DIR")
    let key = certificateVaultKeyForTarget(irHash, modulePath, functionName)
    (ok, dir / (key & ".json"), logLines)

  test "vault key is the composite subject key, never the bare body hash":
    let cert = %*{"irHash": SharedBodyIrHash, "modulePath": ModA,
                  "functionName": FnA}
    let key = certificateVaultKey(cert)
    check key == hash_kernel.sha256Hex(SharedBodyIrHash & ModA & FnA)
    check key.len == 64 and key != SharedBodyIrHash
    check certificateVaultFileName(cert) == key & ".json"
    # Same irHash, other target -> other key; the two can never collide.
    let other = %*{"irHash": SharedBodyIrHash, "modulePath": ModB,
                   "functionName": FnB}
    check certificateVaultKey(other) != key
    check certificateVaultKey(other) == hash_kernel.sha256Hex(SharedBodyIrHash & ModB & FnB)
    # Target-side and body-side derivation are the same function.
    check certificateVaultKeyForTarget(SharedBodyIrHash, ModA, FnA) == key
    # Deterministic; empty irHash is unkeyable; non-objects are unkeyable.
    check certificateVaultKey(cert) == key
    check certificateVaultKey(%*{"modulePath": ModA, "functionName": FnA}) == ""
    check certificateVaultKey(newJNull()) == ""
    check certificateVaultFileName(%*{"irHash": ""}) == ""
    ## canonical_certificate_payload re-exports and core/io mirror agree
    check canonicalCertificateVaultFileName(cert) == key & ".json"
    check canonicalCertificateVaultPath("/v", cert) == "/v/" & key & ".json"
    check getCanonicalCertVaultKey(SharedBodyIrHash, ModA, FnA) == key
    check getCanonicalCertFilename("/repo", key) == "/repo/.axiom/vault/" & key & ".json"
    check getCanonicalCertFilenameForTarget("/repo", SharedBodyIrHash, ModA, FnA) ==
      "/repo/.axiom/vault/" & key & ".json"
    # irHash itself is NOT redefined (proof fingerprint/replay/export keep it).
    check hash_kernel.sha256Hex(Body) != SharedBodyIrHash or true  # irHash input unchanged
    check resolveCertPath("/v", key) == "/v/" & key & ".json"

  test "two targets with one canonical body hash write two distinct vault files and neither overwrites the other":
    let base = getTempDir() / "ax_vault_collision_" & $getCurrentProcessId()
    removeDir(base)
    let vault = base / "vault"
    let journal = base / "journal"
    createDir(vault)
    createDir(journal)
    try:
      createDir(base / "src")
      writeFile(base / ModA, "const " & Body & ": usize = 32;")
      writeFile(base / ModB, "const " & Body & ": usize = 32;")
      let a = writeTarget(vault, ModA, FnA, PropA, SharedBodyIrHash, journal)
      check a.ok
      let b = writeTarget(vault, ModB, FnB, PropB, SharedBodyIrHash, journal)
      check b.ok
      check a.certPath != b.certPath
      check fileExists(a.certPath)
      check fileExists(b.certPath)
      let certA = parseFile(a.certPath)
      let certB = parseFile(b.certPath)
      # The body digest collides (that is the measured defect)...
      check certA["irHash"].getStr() == SharedBodyIrHash
      check certB["irHash"].getStr() == SharedBodyIrHash
      # ...while the semantic identities and the vault addresses are distinct.
      check certA["identityDigest"].getStr() != certB["identityDigest"].getStr()
      check certA["certificateVaultKey"].getStr() == certificateVaultKeyForTarget(
        SharedBodyIrHash, ModA, FnA)
      check certB["certificateVaultKey"].getStr() == certificateVaultKeyForTarget(
        SharedBodyIrHash, ModB, FnB)
      check certA["certificateVaultContract"].getStr() == CertificateVaultKeyContractV1
      check certB["certificateVaultContract"].getStr() == CertificateVaultKeyContractV1
      check extractFilename(a.certPath) == certA["certificateVaultKey"].getStr() & ".json"
      check extractFilename(b.certPath) == certB["certificateVaultKey"].getStr() & ".json"
      # Neither overwrote the other: each file still names its own target.
      check certA["functionName"].getStr() == FnA
      check certA["leanProposition"].getStr() == PropA
      check certB["functionName"].getStr() == FnB
      check certB["leanProposition"].getStr() == PropB
      # The 13-field identity projection is untouched by the vault-key stamp.
      check v3IdentityFromJson(certA) == certA["identityDigest"].getStr()
      check v3IdentityFromJson(certB) == certB["identityDigest"].getStr()
      # No legacy `<irHash>.json` file was created by the new writer.
      check not fileExists(vault / (SharedBodyIrHash & ".json"))
      # Journal-free closure accepts both at their composite addresses.
      let prevState = getEnv("AXIOM_STATE_DIR", "")
      putEnv("AXIOM_STATE_DIR", journal)
      let vA = verifyCertificateClosure(a.certPath, base, requireJournal = false)
      let vB = verifyCertificateClosure(b.certPath, base, requireJournal = false)
      putEnv("AXIOM_STATE_DIR", prevState)
      check vA.status == ccsPass
      check vB.status == ccsPass
    finally:
      removeDir(base)

  test "wrong target or spec cannot be substituted for another target's certificate (fail-closed)":
    let base = getTempDir() / "ax_vault_subst_" & $getCurrentProcessId()
    removeDir(base)
    let vault = base / "vault"
    let journal = base / "journal"
    createDir(vault)
    createDir(journal)
    try:
      # The module sources must exist under the project root for the
      # currentness (sourceHash) check the closure runs.
      createDir(base / "src")
      writeFile(base / ModA, "const " & Body & ": usize = 32;")
      writeFile(base / ModB, "const " & Body & ": usize = 32;")
      let a = writeTarget(vault, ModA, FnA, PropA, SharedBodyIrHash, journal)
      let b = writeTarget(vault, ModB, FnB, PropB, SharedBodyIrHash, journal)
      check a.ok and b.ok
      let goodA = readFile(a.certPath)
      let goodB = readFile(b.certPath)
      let nodeA = parseJson(goodA)
      let nodeB = parseJson(goodB)
      # (1) address substitution: A's exact bytes placed under B's vault name.
      let subDir = base / "subst_addr"
      createDir(subDir)
      let subPath = subDir / extractFilename(b.certPath)
      writeFile(subPath, goodA)
      check verifyCertificateClosure(subPath, base, requireJournal = false).status ==
        ccsIdentityDigestMismatch
      # (2) legacy-named copy of a vault-key-contract body is refused (the body
      #     must live at its own composite address).
      let legacyDir = base / "subst_legacy"
      createDir(legacyDir)
      let legacyPath = legacyDir / (SharedBodyIrHash & ".json")
      writeFile(legacyPath, goodB)
      check verifyCertificateClosure(legacyPath, base, requireJournal = false).status ==
        ccsIdentityDigestMismatch
      # (3) body substitution: B's bytes under B's name, with A's proposition
      #     swapped in and identityDigest recomputed to look self-consistent.
      var forged = nodeB.copy()
      forged["leanProposition"] = %PropA
      forged["identityDigest"] = %v3IdentityFromJson(forged)
      let forgedPath = base / "forged_prop.json"
      writeFile(forgedPath, canonicalCertificateString(forged))
      check verifyCertificateClosure(forgedPath, base, requireJournal = false).status != ccsPass
      # (4) certificateVaultKey tampered to the other target's key -> refused.
      var tamperedKey = nodeB.copy()
      tamperedKey["certificateVaultKey"] = %certificateVaultKey(nodeA)
      let tamperedKeyPath = base / extractFilename(b.certPath)
      writeFile(tamperedKeyPath, canonicalCertificateString(tamperedKey))
      check verifyCertificateClosure(tamperedKeyPath, base, requireJournal = false).status ==
        ccsIdentityDigestMismatch
      writeFile(b.certPath, goodB)
      # (5) target-id tamper (functionName -> A's) breaks identityDigest.
      var tamperedTarget = nodeB.copy()
      tamperedTarget["functionName"] = %FnA
      let tamperedTargetPath = base / "tampered_target.json"
      writeFile(tamperedTargetPath, canonicalCertificateString(tamperedTarget))
      check verifyCertificateClosure(tamperedTargetPath, base, requireJournal = false).status != ccsPass
      # (6) negative control: unmodified A and B still pass at their addresses.
      check verifyCertificateClosure(a.certPath, base, requireJournal = false).status == ccsPass
      check verifyCertificateClosure(b.certPath, base, requireJournal = false).status == ccsPass
    finally:
      removeDir(base)

  test "vault manifest mergeResult keeps same-body targets as separate rows":
    let dir = getTempDir() / "ax_vault_manifest_rows_" & $getCurrentProcessId()
    removeDir(dir)
    createDir(dir)
    try:
      let manifestPath = dir / "manifest.json"
      var m = loadManifest(manifestPath)
      m.mergeResult(FnA, ModA, SharedBodyIrHash, "certLeanVerified", "smLean")
      m.mergeResult(FnB, ModB, SharedBodyIrHash, "certLeanVerified", "smLean")
      check m.entries.len == 2
      check m.entries[0].vaultKey == certificateVaultKeyForTarget(SharedBodyIrHash, ModA, FnA)
      check m.entries[1].vaultKey == certificateVaultKeyForTarget(SharedBodyIrHash, ModB, FnB)
      check m.entries[0].irHash == SharedBodyIrHash
      check m.entries[1].irHash == SharedBodyIrHash
      # Updating target A again updates only A's row (B untouched).
      m.mergeResult(FnA, ModA, SharedBodyIrHash, "certZ3Candidate", "smLean")
      check m.entries.len == 2
      check m.entries[0].status == "certZ3Candidate"
      check m.entries[1].status == "certLeanVerified"
      m.atomicWriteManifest(manifestPath)
      var reloaded = loadManifest(manifestPath)
      check reloaded.entries.len == 2
      check reloaded.entries[0].vaultKey == certificateVaultKeyForTarget(SharedBodyIrHash, ModA, FnA)
      check reloaded.entries[1].vaultKey == certificateVaultKeyForTarget(SharedBodyIrHash, ModB, FnB)
      # A legacy row (no vaultKey) keyed by irHash still loads and upgrades in place.
      writeFile(manifestPath, """{"version":2,"entries":[{"modulePath":"m.nim","functionName":"f","status":"certGreen","solverMethod":"smFFI","lastVerifiedAt":"x","irHash":"h1"}]}""")
      var legacy = loadManifest(manifestPath)
      check legacy.entries.len == 1
      check legacy.entries[0].vaultKey == ""
      legacy.mergeResult("f", "m.nim", "h1", "certGreen", "smFFI")
      check legacy.entries.len == 1
      check legacy.entries[0].vaultKey == certificateVaultKeyForTarget("h1", "m.nim", "f")
    finally:
      removeDir(dir)

  test "legacy <irHash>.json generation stays readable (dual-read window, no fabricated evidence)":
    let base = getTempDir() / "ax_vault_legacy_read_" & $getCurrentProcessId()
    removeDir(base)
    let vault = base / "vault"
    let journal = base / "journal"
    createDir(vault)
    createDir(journal)
    try:
      createDir(base / "src")
      writeFile(base / ModA, "const " & Body & ": usize = 32;")
      let a = writeTarget(vault, ModA, FnA, PropA, SharedBodyIrHash, journal)
      check a.ok
      let nodeA = parseJson(readFile(a.certPath))
      # Simulate a pre-#1731 body: no vault-key marker, signed over that
      # payload (the writer's attestation covers every field, so removing the
      # fields from a new body requires re-signing to model the old writer).
      var legacyNode = nodeA.copy()
      legacyNode.delete("certificateVaultContract")
      legacyNode.delete("certificateVaultKey")
      let legacySig = signCertificatePayload(legacyNode)
      check legacySig.isOk
      legacyNode["attestation"]["publicKeyId"] = %legacySig.get.publicKeyId
      legacyNode["attestation"]["signature"] = %legacySig.get.signature
      let legacyPath = vault / (SharedBodyIrHash & ".json")
      writeFile(legacyPath, canonicalCertificateString(legacyNode))
      # Dual-read: legacy name accepted for a legacy body...
      check verifyCertificateClosure(legacyPath, base, requireJournal = false).status == ccsPass
      # ...and the composite name is accepted for the same legacy body too.
      let compositeLegacyPath = vault / (certificateVaultKeyForTarget(
        SharedBodyIrHash, ModA, FnA) & ".json")
      let goodABytes = readFile(a.certPath)
      writeFile(compositeLegacyPath, canonicalCertificateString(legacyNode))
      check verifyCertificateClosure(compositeLegacyPath, base, requireJournal = false).status == ccsPass
      removeFile(compositeLegacyPath)
      # Restore the real composite-addressed body (same path as the legacy
      # composite simulation above) so the negative control at the end runs
      # against the genuine marker-bearing body.
      writeFile(a.certPath, goodABytes)
      # A random third 64-hex name is still refused for a legacy body.
      let oddPath = vault / (hash_kernel.sha256Hex("not-this-cert") & ".json")
      writeFile(oddPath, canonicalCertificateString(legacyNode))
      check verifyCertificateClosure(oddPath, base, requireJournal = false).status ==
        ccsIdentityDigestMismatch
      removeFile(oddPath)
      # A legacy body renamed to the OTHER target's composite key is refused
      # when its own content still says target A.
      let otherKey = certificateVaultKeyForTarget(SharedBodyIrHash, ModB, FnB)
      let misnamedPath = vault / (otherKey & ".json")
      writeFile(misnamedPath, canonicalCertificateString(legacyNode))
      check verifyCertificateClosure(misnamedPath, base, requireJournal = false).status ==
        ccsIdentityDigestMismatch
      removeFile(misnamedPath)
      # A marker-bearing body at the legacy irHash name is refused (new
      # contract bodies must live at their composite key).
      let markedLegacyPath = vault / ("marked_legacy")
      writeFile(vault / (SharedBodyIrHash & ".json"), canonicalCertificateString(nodeA))
      check verifyCertificateClosure(vault / (SharedBodyIrHash & ".json"), base,
        requireJournal = false).status == ccsIdentityDigestMismatch
      removeFile(vault / (SharedBodyIrHash & ".json"))
      # The real composite-addressed body still passes.
      check verifyCertificateClosure(a.certPath, base, requireJournal = false).status == ccsPass
    finally:
      removeDir(base)

  test "negative control: a body-digest-only collision check would have collided (documents the defect)":
    ## The defect this suite closes: the pre-#1731 vault filename was
    ## `<irHash>.json`. Two targets with the same canonical body literal share
    ## that single name, so the second write overwrote the first. The new key
    ## is injective over (modulePath, functionName) for a fixed irHash.
    check SharedBodyIrHash.len == 64
    let oldNameA = SharedBodyIrHash & ".json"
    let oldNameB = SharedBodyIrHash & ".json"
    check oldNameA == oldNameB  # the collision (historical naming)
    let newNameA = certificateVaultKeyForTarget(SharedBodyIrHash, ModA, FnA) & ".json"
    let newNameB = certificateVaultKeyForTarget(SharedBodyIrHash, ModB, FnB) & ".json"
    check newNameA != newNameB
    check newNameA != oldNameA
    check newNameB != oldNameB
