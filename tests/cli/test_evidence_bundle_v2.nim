## Evidence Bundle v2 — export → verify end-to-end plus a tamper matrix.
##
## The fixture is synthetic but the artifacts are real: a temp git subject, a
## certificate whose identity fields recompute, a run-scoped proof state, and
## a propositions map. Kernel re-execution runs the pinned Lean/Z3 binaries.
##
## Every tamper case re-seals the digests where the mutation is semantic, so a
## FAIL is attributable to the targeted leg rather than to a stale digest.

import std/json
import std/os
import std/osproc
import std/strutils
import std/times
import std/unittest
import core/crypto/hash_kernel
import core/proof/source_fingerprint
import core/results
import infrastructure/process_utils
import verification/canonical_json
from verification/cert_export import exportToDir
import verification/evidence_bundle/bundle_export
import verification/evidence_bundle/bundle_schema
import verification/evidence_bundle/bundle_toolchain
import verification/evidence_bundle/bundle_verify
import verification/evidence_bundle/lean_replay
import verification/evidence_bundle/strict_json
import verification/kernel_reexecution

const
  TestAttestationSchema = "axiom.evidence-bundle.attestation.v1"
  TestAppId = 5795152
  TestRulesetId = 27097366

type
  Fixture = object
    root: string
    subject: string
    vault: string
    canonicalExport: string
    proofStatePath: string
    propositionsPath: string
    emptyPropositionsPath: string
    bundleDir: string
    commit: string
    proposition: string

proc sh(cmd: string): string =
  let (output, code) = execCmdWithTimeout(cmd, timeoutMs = 120_000)
  if code != 0:
    raise newException(IOError, "command failed (" & $code & "): " & cmd & "\n" & output)
  output

proc writeText(path, text: string) =
  let parent = parentDir(path)
  if parent.len > 0 and not dirExists(parent):
    createDir(parent)
  writeFile(path, text)

proc loadStrict(path: string): JsonNode =
  let parsed = parseStrictJson(readFile(path))
  if parsed.isErr:
    raise newException(ValueError, path & ": " & parsed.error)
  parsed.get

proc legacyEvidenceId(obligationId, propositionHash, leanSourceHash, kaaDigest,
                      toolchainFingerprint, executionContractDigest: string): string =
  evidenceIdFromFields(obligationId, propositionHash, leanSourceHash, kaaDigest,
    toolchainFingerprint, executionContractDigest, "")

proc buildFixture(): Fixture =
  result.root = getTempDir() / ("axiom_ebv2_" & $getCurrentProcessId() & "_" &
    $epochTime().int64)
  if dirExists(result.root):
    removeDir(result.root)
  createDir(result.root)
  result.subject = result.root / "subject"
  createDir(result.subject / "src")
  result.vault = result.root / "vault"
  createDir(result.vault)

  let sourceText = "proc f*(): int = 42\n"
  writeText(result.subject / "src" / "demo.nim", sourceText)
  discard sh("git -C " & quoteShell(result.subject) & " init -q")
  discard sh("git -C " & quoteShell(result.subject) &
    " config user.email evidence-bundle@example.invalid")
  discard sh("git -C " & quoteShell(result.subject) &
    " config user.name evidence-bundle-test")
  discard sh("git -C " & quoteShell(result.subject) & " add -A")
  discard sh("git -C " & quoteShell(result.subject) & " commit -q -m init")
  result.commit = sh("git -C " & quoteShell(result.subject) & " rev-parse HEAD").strip()

  let proposition = "theorem demo_f : True"
  let propositionHash = sha256Hex(proposition)
  let leanSource = "theorem demo_f : True := by trivial\n"
  let leanSourceHash = sha256Hex(leanSource)
  let obligationId = sha256Hex("obligation|demo")
  let toolchainFingerprint = sha256Hex("toolchain|demo")
  let executionContractDigest = sha256Hex("execution|demo")

  var kaa = newJObject()
  kaa["observedAxiomSet"] = newJArray()
  kaa["receiptArtifactIdentity"] = %leanSourceHash
  # `canonicalizeKaa` always projects `receiptTheoremIdentity`; a fixture without
  # it is a malformed projection, and the verifier now rejects exactly that.
  kaa["receiptTheoremIdentity"] = %"demo_f"
  kaa["schema"] = %"axiom.kaa.v1"
  let canonicalKaa = canonicalJsonString(kaa)
  let kaaDigest = sha256Hex(canonicalKaa)
  let evidenceId = legacyEvidenceId(obligationId, propositionHash, leanSourceHash,
    kaaDigest, toolchainFingerprint, executionContractDigest)
  let irHash = sha256Hex("ir|demo")

  let cert = %*{
    "irHash": irHash,
    "modulePath": "src/demo.nim",
    "functionName": "f",
    "propositionHash": propositionHash,
    "leanSourceHash": leanSourceHash,
    "leanSource": leanSource,
    "smtlib2": "(assert false)\n(check-sat)\n",
    "sourceHash": computeStableSourceFingerprint(sourceText),
    "obligationId": obligationId,
    "kaaDigest": kaaDigest,
    "canonicalKaa": canonicalKaa,
    "toolchainFingerprint": toolchainFingerprint,
    "executionContractDigest": executionContractDigest,
    "evidenceId": evidenceId,
    "status": "certGreen",
    "axiomsUsed": newJArray(),
    "backend": "lean+z3",
    "kernel": true,
    "solverStatus": "unsat",
    "solverMeta": {"leanCompilerVerified": true}
  }
  writeText(result.vault / (irHash & ".json"), canonicalJsonString(cert) & "\n")
  # Runtime vault manifest (the canonical exporter's input): one entry matching
  # the certificate's (modulePath, functionName) with the recomputed verified
  # status. `irHash` here may differ from the body CAS key (contract 2.2a).
  var vaultManifest = %*{"version": 2, "entries": newJArray()}
  vaultManifest["entries"].add(%*{
    "modulePath": "src/demo.nim",
    "functionName": "f",
    "status": "certGreen",
    "solverMethod": "z3+lean",
    "lastVerifiedAt": "2026-11-20T00:00:00Z",
    "irHash": irHash
  })
  writeText(result.vault / "manifest.json", canonicalJsonString(vaultManifest) & "\n")
  # Canonical certificate-set export: the only certificate source the bundle
  # exporter consumes (ax cert export -> <root>/vault/vault-manifest.json).
  let canonicalRoot = result.root / "canonical-export"
  let exp = exportToDir(result.vault, canonicalRoot, @["src/demo.nim::f"])
  doAssert exp.ok, "canonical fixture export failed: " & exp.detail
  result.canonicalExport = canonicalRoot / "vault"

  let proofState = %*{
    "executionIdentity": {"verifierBuildId": measuredVerifierBuildId()},
    "unitEvidenceRefs": {
      "src/demo.nim::f": {
        "canonicalEvidence": {
          "propositionHash": propositionHash,
          "evidenceId": evidenceId,
          "leanSourceHash": leanSourceHash,
          "kaaDigest": kaaDigest,
          "toolchainFingerprint": toolchainFingerprint
        }
      }
    },
    "runAccounting": {
      "units": [{
        "unitId": "src/demo.nim::f",
        "verificationOutcome": "SATISFIED",
        "satisfactionSource": "FRESH"
      }]
    }
  }
  result.proofStatePath = result.root / "proof-state.json"
  writeText(result.proofStatePath, canonicalJsonString(proofState) & "\n")

  var props = newJObject()
  props[propositionHash] = %proposition
  result.propositionsPath = result.root / "propositions.json"
  writeText(result.propositionsPath, canonicalJsonString(props) & "\n")

  result.emptyPropositionsPath = result.root / "propositions-empty.json"
  writeText(result.emptyPropositionsPath, "{}\n")
  result.proposition = proposition

  result.bundleDir = result.root / "bundle"

proc exportWith(f: Fixture; proofStatePath, propositionsPath,
                outDir: string): Result[BundleExportOutcome, string] =
  exportEvidenceBundle(BundleExportOptions(
    proofStatePath: proofStatePath,
    subjectRepo: "Archright/Axiom",
    subjectCommit: f.commit,
    baseSha: f.commit,
    subjectRoot: f.subject,
    outDir: outDir,
    canonicalExportDir: f.canonicalExport,
    propositionsPath: propositionsPath,
    runId: "12345",
    runAttempt: "1",
    workflowPath: ".github/workflows/ci.yml",
    workflowRef: "Archright/Axiom/.github/workflows/ci.yml@refs/heads/main",
    event: "push",
    headSha: f.commit))

proc exportFixture(f: Fixture): BundleExportOutcome =
  let exported = exportWith(f, f.proofStatePath, f.propositionsPath, f.bundleDir)
  if exported.isErr:
    raise newException(IOError, "export failed: " & exported.error)
  exported.get

proc verifyBundle(dir: string; kernel = false; attestation = "";
                  checkRuns = ""; ruleset = ""): BundleVerifyOutcome =
  verifyEvidenceBundle(BundleVerifyOptions(
    bundleDir: dir,
    attestationPath: attestation,
    checkRunsPath: checkRuns,
    rulesetPath: ruleset,
    runKernel: kernel))

func statusOf(outcome: BundleVerifyOutcome; name: string): BundleLegStatus =
  for leg in outcome.legs:
    if leg.name == name: return leg.status
  blsFail

proc dumpOutcome(outcome: BundleVerifyOutcome) =
  for leg in outcome.legs:
    echo "    ", leg.name, " ", legStatusText(leg.status), " — ", leg.detail
  echo "    exit=", outcome.exitCode

proc manifestOf(dir: string): JsonNode =
  loadStrict(dir / "manifest.json")

proc reseal(dir: string; manifest: JsonNode) =
  manifest["evidenceDigest"] = %evidenceDigestFor(manifest)
  manifest["provenanceDigest"] = %provenanceDigestFor(manifest)
  manifest["bundleDigest"] = %bundleDigestFor(manifest)
  writeText(dir / "manifest.json", canonicalManifestText(manifest))

proc certRel(manifest: JsonNode; i: int): string =
  strOf(manifest["certs"][i], "path")

proc readCert(dir: string; manifest: JsonNode; i: int): JsonNode =
  loadStrict(dir / certRel(manifest, i))

proc writeCert(dir: string; manifest: JsonNode; i: int; doc: JsonNode) =
  let rel = certRel(manifest, i)
  let text = canonicalJsonString(doc) & "\n"
  writeText(dir / rel, text)
  manifest["certs"][i]["sha256"] = %sha256Hex(text)

proc copyFixtureBundle(f: Fixture; name: string): string =
  result = f.root / name
  copyDir(f.bundleDir, result)

proc expectFail(f: Fixture; name, legName: string;
                mutate: proc(dir: string)) =
  let dir = copyFixtureBundle(f, name)
  mutate(dir)
  let outcome = verifyBundle(dir)
  check outcome.exitCode == 1
  check statusOf(outcome, legName) == blsFail
  if statusOf(outcome, legName) != blsFail:
    echo "tamper case ", name, " did not fail ", legName
    dumpOutcome(outcome)

proc expectKernelFail(f: Fixture; name: string;
                      mutate: proc(dir: string)) =
  let dir = copyFixtureBundle(f, name)
  mutate(dir)
  let outcome = verifyBundle(dir, kernel = true)
  check outcome.exitCode == 1
  check statusOf(outcome, "kernel") == blsFail
  if statusOf(outcome, "kernel") != blsFail:
    echo "tamper case ", name, " did not fail kernel"
    dumpOutcome(outcome)

# ── real product run: product proof state → export → standalone verify ──────

proc repoRootFromSource(): string =
  absolutePath(currentSourcePath().parentDir / ".." / "..")

suite "evidence bundle v2 — real product run":
  test "certificate backend is derived from stored evidence when no legacy field exists":
    # The current writer emits no flat `backend` field; export/verify derive
    # the observable backend label from the stored evidence (z3Passed /
    # leanVerified + embedded leanSource) while an explicit field still wins.
    let dual = %*{
      "solverStatus": "unsat",
      "kernel": true,
      "solverMeta": {"leanCompilerVerified": true},
      "leanSource": "theorem demo_f : True := by trivial\n"
    }
    check certificateBackend(dual) == "lean+z3"
    check certificateBackend(%*{"backend": "custom"}) == "custom"
    check certificateBackend(%*{"solverStatus": "unsat"}) == "z3-only"
    check certificateBackend(%*{
      "kernel": true,
      "solverMeta": {"leanCompilerVerified": true},
      "leanSource": "x"
    }) == "lean-only"
    check certificateBackend(%*{}) == ""

  test "product run state exports and verifies standalone; missing refs and foreign subject are refused":
    let repo = repoRootFromSource()
    let ax = repo / "bin" / "ax"
    if not fileExists(ax):
      skip()
      echo "SKIP: bin/ax absent — the real product run test requires the CLI binary"
    else:
      let root = getTempDir() / ("axiom_ebv2_product_" & $getCurrentProcessId() & "_" &
        $epochTime().int64)
      if dirExists(root): removeDir(root)
      createDir(root)
      defer:
        try:
          removeDir(root)
        except CatchableError as e:
          echo "[cleanup] removeDir failed for ", root, ": ", e.msg

      let state = root / "state"
      createDir(state / "data")
      copyFile(repo / "data" / "verification_scope.lock",
        state / "data" / "verification_scope.lock")
      copyFile(repo / "data" / "baseline.json", state / "data" / "baseline.json")

      let savedRoot = getEnv("AXIOM_ROOT", "")
      let hadRoot = existsEnv("AXIOM_ROOT")
      let savedState = getEnv("AXIOM_STATE_DIR", "")
      let hadState = existsEnv("AXIOM_STATE_DIR")
      defer:
        if hadRoot: putEnv("AXIOM_ROOT", savedRoot) else: delEnv("AXIOM_ROOT")
        if hadState: putEnv("AXIOM_STATE_DIR", savedState)
        else: delEnv("AXIOM_STATE_DIR")
      putEnv("AXIOM_ROOT", repo)
      putEnv("AXIOM_STATE_DIR", state)

      let proveCmd = quoteShell(ax) &
        " prove --fresh --target normalizeMaxWorkers --limit 1 --run-id 12345 --run-attempt 1"
      let (proveOut, proveCode) = execCmdWithTimeout(proveCmd, timeoutMs = 300_000)
      check proveCode in [0, 1]
      if proveCode notin [0, 1]:
        echo proveOut
      let statePath = state / "logs" / "ax_proof_state.json"
      check fileExists(statePath)
      doAssert fileExists(statePath), "ax prove did not emit a proof state"

      # The producer's run-unit key is the normalized subject-relative
      # `module::function` (same key as runAccounting.units[].unitId), and the
      # sealed canonical evidence ID is carried beside the claim refs.
      let stateDoc = loadStrict(statePath)
      let unitKey = "src/core/orchestrator/orchestrator_api.nim::normalizeMaxWorkers"
      check stateDoc{"unitEvidenceRefs"}.kind == JObject
      check stateDoc{"unitEvidenceRefs"}.hasKey(unitKey)
      let ce = stateDoc{"unitEvidenceRefs"}{unitKey}{"canonicalEvidence"}
      check ce.kind == JObject
      check ce{"evidenceId"}.kind == JString
      check ce{"evidenceId"}.getStr().len == 64
      check ce{"propositionHash"}.getStr().len == 64
      check ce{"canonicalProposition"}.getStr().len > 0

      var runUnits: seq[string] = @[]
      for row in stateDoc{"runAccounting"}{"units"}:
        runUnits.add(strOf(row, "unitId"))
      check unitKey in runUnits

      let vaultDir = state / "build" / "certificates"
      var certDoc: JsonNode = nil
      for kind, path in walkDir(vaultDir):
        if kind != pcFile or not path.endsWith(".json") or
            extractFilename(path) == "manifest.json":
          continue
        let doc = loadStrict(path)
        if strOf(doc, "modulePath") == "src/core/orchestrator/orchestrator_api.nim" and
            strOf(doc, "functionName") == "normalizeMaxWorkers":
          certDoc = doc
      check not certDoc.isNil
      doAssert not certDoc.isNil, "no normalizeMaxWorkers certificate found"

      # Canonical export in-run: `ax cert export` over the runtime vault is the
      # ONLY certificate source the bundle exporter consumes (round-1).
      let canonicalRoot = root / "canonical-export"
      let (exportOut, exportCode) = execCmdWithTimeout(
        "AXIOM_ROOT=" & quoteShell(repo) & " " & quoteShell(ax) &
        " cert export --vault " & quoteShell(vaultDir) & " --out " &
        quoteShell(canonicalRoot) & " --target src/core/orchestrator/orchestrator_api.nim::normalizeMaxWorkers --json",
        timeoutMs = 120_000)
      check exportCode == 0
      if exportCode != 0:
        echo exportOut
      let canonicalExportDir = canonicalRoot / "vault"
      var certExportDoc: JsonNode = nil
      try:
        certExportDoc = parseJson(exportOut)
      except CatchableError as e:
        echo "cert export JSON parse failed: ", e.msg, "\n", exportOut
      check not certExportDoc.isNil
      if not certExportDoc.isNil:
        check strOf(certExportDoc, "verdict") == "PASS"
        check strOf(certExportDoc, "schema") == "axiom.cert-export.v1"
      let (verifyExportOut, verifyExportCode) = execCmdWithTimeout(
        "AXIOM_ROOT=" & quoteShell(repo) & " " & quoteShell(ax) &
        " cert verify-export --bundle " & quoteShell(canonicalExportDir) & " --json",
        timeoutMs = 120_000)
      check verifyExportCode == 0
      if verifyExportCode != 0:
        echo verifyExportOut
      check ce{"evidenceId"}.getStr() == strOf(certDoc, "evidenceId")
      check ce{"propositionHash"}.getStr() == strOf(certDoc, "propositionHash")
      check ce{"leanSourceHash"}.getStr() == strOf(certDoc, "leanSourceHash")
      check ce{"kaaDigest"}.getStr() == strOf(certDoc, "kaaDigest")
      check ce{"toolchainFingerprint"}.getStr() == strOf(certDoc, "toolchainFingerprint")

      # A minimal subject commit carrying the actual proven source blob at the
      # engine-recorded module path (the full Axiom tree exceeds the bundle's
      # 64 MiB source bound). The bundle binds bytes, not a remote repo identity.
      let subject = root / "subject"
      let relSource = "src/core/orchestrator/orchestrator_api.nim"
      createDir(subject / parentDir(relSource))
      writeText(subject / relSource, readFile(repo / relSource))
      discard sh("git -C " & quoteShell(subject) & " init -q")
      discard sh("git -C " & quoteShell(subject) &
        " config user.email evidence-bundle@example.invalid")
      discard sh("git -C " & quoteShell(subject) &
        " config user.name evidence-bundle-test")
      discard sh("git -C " & quoteShell(subject) & " add -A")
      discard sh("git -C " & quoteShell(subject) & " commit -q -m init")
      let commit = sh("git -C " & quoteShell(subject) & " rev-parse HEAD").strip()

      let emptyProps = root / "propositions.json"
      writeText(emptyProps, "{}\n")
      let outDir = root / "bundle"

      proc exportReal(proofStatePath, canonicalExport: string; outPath: string):
          Result[BundleExportOutcome, string] =
        exportEvidenceBundle(BundleExportOptions(
          proofStatePath: proofStatePath,
          subjectRepo: "Archright/Axiom",
          subjectCommit: commit,
          baseSha: commit,
          subjectRoot: subject,
          outDir: outPath,
          canonicalExportDir: canonicalExport,
          propositionsPath: emptyProps,
          runId: "12345",
          runAttempt: "1",
          workflowPath: ".github/workflows/ci.yml",
          workflowRef: "Archright/Axiom/.github/workflows/ci.yml@refs/heads/main",
          event: "push",
          headSha: commit))

      let exported = exportReal(statePath, canonicalExportDir, outDir)
      check exported.isOk
      doAssert exported.isOk, "real export failed: " & exported.error
      check exported.get.certCount == 1
      check exported.get.sourceCount == 1
      let manifest = manifestOf(outDir)
      check strOf(manifest["certs"][0], "backend") == "lean+z3"

      let clean = verifyEvidenceBundle(BundleVerifyOptions(bundleDir: outDir))
      check clean.exitCode == 0
      check statusOf(clean, "bundleContent") == blsPass
      check statusOf(clean, "certEvidence") == blsPass
      check statusOf(clean, "subjectBinding") == blsPass
      if clean.exitCode != 0: dumpOutcome(clean)

      # Negative: a different expected subject commit is refused.
      let foreign = verifyEvidenceBundle(BundleVerifyOptions(
        bundleDir: outDir, expectCommit: repeat('0', 40)))
      check foreign.exitCode == 1
      check statusOf(foreign, "subjectBinding") == blsFail

      # Negative: a missing sealed-evidence reference in the product state.
      var missingField = loadStrict(statePath)
      missingField["unitEvidenceRefs"][unitKey]["canonicalEvidence"].delete("evidenceId")
      let missingFieldPath = root / "state-missing-evidence-id.json"
      writeText(missingFieldPath, $missingField & "\n")
      let missingFieldExport = exportReal(missingFieldPath, canonicalExportDir,
        root / "bundle-missing-evidence-id")
      check missingFieldExport.isErr
      if missingFieldExport.isErr:
        check missingFieldExport.error.contains("evidenceId")

      # Negative: a canonical export set without the run's certificate is refused
      # (0 matches = fail-closed; the bundle exporter never walks a vault).
      let emptyExport = root / "empty-canonical-export"
      createDir(emptyExport)
      # an empty canonical export dir is not a valid export set (verify-export fails)
      let missingVaultExport = exportReal(statePath, emptyExport,
        root / "bundle-missing-vault-cert")
      check missingVaultExport.isErr
      if missingVaultExport.isErr:
        check missingVaultExport.error.contains("canonical export")

# ── required-leg profile (B2, contract section 7) ───────────────────────────

suite "evidence bundle v2 — required-leg profile":
  test "profile names and required leg sets are the contract table":
    check ProfileNames == @["structure", "kernel", "admission"]
    check profileLegsFor("structure") == @["bundleContent", "certEvidence", "subjectBinding"]
    check profileLegsFor("kernel") == @["bundleContent", "certEvidence", "subjectBinding", "kernel"]
    check profileLegsFor("admission") == @["bundleContent", "certEvidence", "subjectBinding",
      "kernel", "provenance", "mergeAuthority"]
    check profileLegsFor("bogus").len == 0

  test "a required NOT_CHECKED leg is incomplete and is never relabeled":
    let legs = @[
      BundleLeg(name: "bundleContent", status: blsPass, detail: ""),
      BundleLeg(name: "certEvidence", status: blsPass, detail: ""),
      BundleLeg(name: "subjectBinding", status: blsPass, detail: ""),
      BundleLeg(name: "kernel", status: blsNotChecked, detail: "not requested"),
      BundleLeg(name: "provenance", status: blsNotChecked, detail: ""),
      BundleLeg(name: "mergeAuthority", status: blsNotChecked, detail: ""),
    ]
    let structure = evaluateProfile("structure", legs)
    check structure.complete
    check structure.missing.len == 0
    let kernel = evaluateProfile("kernel", legs)
    check not kernel.complete
    check kernel.missing == @["kernel"]
    # as-reported status: NOT_CHECKED stays NOT_CHECKED
    var sawNotChecked = false
    for st in kernel.requiredStatus:
      if st.name == "kernel":
        check st.status == "NOT_CHECKED"
        sawNotChecked = true
    check sawNotChecked
    let admission = evaluateProfile("admission", legs)
    check not admission.complete
    check admission.missing == @["kernel", "provenance", "mergeAuthority"]

  test "a required SKIPPED leg is incomplete":
    let legs = @[
      BundleLeg(name: "bundleContent", status: blsPass, detail: ""),
      BundleLeg(name: "certEvidence", status: blsPass, detail: ""),
      BundleLeg(name: "subjectBinding", status: blsPass, detail: ""),
      BundleLeg(name: "kernel", status: blsSkipped, detail: "prerequisites absent"),
    ]
    let kernel = evaluateProfile("kernel", legs)
    check not kernel.complete
    check kernel.missing == @["kernel"]
    for st in kernel.requiredStatus:
      if st.name == "kernel":
        check st.status == "SKIPPED"

  test "structure profile passes on the clean fixture; kernel/admission profiles fail closed":
    let f = buildFixture()
    defer:
      try:
        removeDir(f.root)
      except CatchableError as e:
        echo "[cleanup] removeDir failed for ", f.root, ": ", e.msg
    let exported = exportFixture(f)
    check exported.certCount == 1
    let noProfile = verifyBundle(f.bundleDir)
    check noProfile.exitCode == 0
    check noProfile.profile.name.len == 0

    let structure = verifyEvidenceBundle(BundleVerifyOptions(
      bundleDir: f.bundleDir, profile: "structure"))
    check structure.exitCode == 0
    check structure.profile.complete
    check structure.profile.name == "structure"
    if not structure.profile.complete: dumpOutcome(structure)

    let kernel = verifyEvidenceBundle(BundleVerifyOptions(
      bundleDir: f.bundleDir, profile: "kernel"))
    check kernel.exitCode == 1
    check not kernel.profile.complete
    check "kernel" in kernel.profile.missing
    # the leg itself stays NOT_CHECKED (never relabeled PASS)
    check statusOf(kernel, "kernel") == blsNotChecked

    let admission = verifyEvidenceBundle(BundleVerifyOptions(
      bundleDir: f.bundleDir, profile: "admission"))
    check admission.exitCode == 1
    check not admission.profile.complete
    check "provenance" in admission.profile.missing
    check "mergeAuthority" in admission.profile.missing

  test "profile JSON carries the reported leg statuses":
    let f = buildFixture()
    defer:
      try:
        removeDir(f.root)
      except CatchableError as e:
        echo "[cleanup] removeDir failed for ", f.root, ": ", e.msg
    let exported = exportFixture(f)
    check exported.certCount == 1
    let outcome = verifyEvidenceBundle(BundleVerifyOptions(
      bundleDir: f.bundleDir, profile: "kernel"))
    let doc = verifyOutcomeJson(outcome)
    check strOf(doc{"profile"}, "name") == "kernel"
    check strOf(doc{"profile"}, "verdict") == "INCOMPLETE"
    var found = false
    for row in doc{"profile"}{"requiredLegStatus"}:
      if strOf(row, "leg") == "kernel" and strOf(row, "status") == "NOT_CHECKED":
        found = true
    check found

  test "a failing bundle still exits 1 under the structure profile":
    let f = buildFixture()
    defer:
      try:
        removeDir(f.root)
      except CatchableError as e:
        echo "[cleanup] removeDir failed for ", f.root, ": ", e.msg
    let exported = exportFixture(f)
    check exported.certCount == 1
    let dir = copyFixtureBundle(f, "profile-fail")
    writeText(dir / "unlisted.txt", "x\n")
    let outcome = verifyEvidenceBundle(BundleVerifyOptions(
      bundleDir: dir, profile: "structure"))
    check outcome.exitCode == 1
    check statusOf(outcome, "bundleContent") == blsFail
    check not outcome.profile.complete

# ── fixture setup + positive paths ──────────────────────────────────────────

suite "evidence bundle v2":
  test "export, verify, and tamper matrix":
    let f = buildFixture()
    defer:
      try:
        removeDir(f.root)
      except CatchableError as e:
        echo "[cleanup] removeDir failed for ", f.root, ": ", e.msg

    let exported = exportFixture(f)
    check exported.certCount == 1
    check exported.sourceCount == 1
    check exported.evidenceDigest.len == 64
    check exported.provenanceDigest.len == 64
    check exported.bundleDigest.len == 64
    check fileExists(f.bundleDir / "manifest.json")
    check fileExists(f.bundleDir / "certs" / (exported.bundleDigest & ".json")) == false

    let clean = verifyBundle(f.bundleDir)
    check clean.exitCode == 0
    check statusOf(clean, "bundleContent") == blsPass
    check statusOf(clean, "certEvidence") == blsPass
    check statusOf(clean, "subjectBinding") == blsPass
    check statusOf(clean, "kernel") == blsNotChecked
    check statusOf(clean, "provenance") == blsNotChecked
    check statusOf(clean, "mergeAuthority") == blsNotChecked
    if clean.exitCode != 0: dumpOutcome(clean)

    let manifest = manifestOf(f.bundleDir)
    check manifest["schema"].getStr() == "axiom.evidence-bundle.v2"
    check manifest["counts"]["certs"].getInt() == 1
    check manifest["counts"]["kernelSymbols"].getInt() == 1

    # ── canonicalProposition fallback (§6): proof state, not the map ──────
    # The engine persists the sealed CLE's proposition into
    # canonicalEvidence.canonicalProposition. Export must succeed with an
    # EMPTY propositions map (the file is still required by the CLI contract)
    # and the verifier must accept the resulting bundle.
    proc stateWithCanonicalProposition(text: string): JsonNode =
      result = loadStrict(f.proofStatePath)
      let unit = result["unitEvidenceRefs"]["src/demo.nim::f"]
      unit["canonicalEvidence"]["canonicalProposition"] = %text

    let stateWithPropPath = f.root / "proof-state-with-proposition.json"
    writeText(stateWithPropPath,
      canonicalJsonString(stateWithCanonicalProposition(f.proposition)) & "\n")

    let fromStateDir = f.root / "bundle-from-state-proposition"
    let fromState = exportWith(f, stateWithPropPath,
      f.emptyPropositionsPath, fromStateDir)
    check fromState.isOk
    if fromState.isOk:
      check fromState.get.certCount == 1
      let fromStateClean = verifyBundle(fromStateDir)
      check fromStateClean.exitCode == 0
      if fromStateClean.exitCode != 0: dumpOutcome(fromStateClean)
    else:
      echo "    export from state proposition failed: ", fromState.error

    # Tampering the proposition (it no longer hashes to propositionHash)
    # must still fail, even with the fallback path.
    let tamperedStatePath = f.root / "proof-state-tampered-proposition.json"
    writeText(tamperedStatePath,
      canonicalJsonString(stateWithCanonicalProposition(
        "theorem demo_f : False")) & "\n")
    let tampered = exportWith(f, tamperedStatePath,
      f.emptyPropositionsPath, f.root / "bundle-tampered-proposition")
    check tampered.isErr
    if tampered.isErr:
      check tampered.error.contains("does not hash to propositionHash")
    else:
      echo "    tampered proposition unexpectedly exported"

    # Without either source the export is refused (the fallback is the state
    # field, never an implicit empty proposition).
    let noProp = exportWith(f, f.proofStatePath, f.emptyPropositionsPath,
      f.root / "bundle-empty-propositions")
    check noProp.isErr
    if noProp.isErr:
      check noProp.error.contains("canonicalProposition is missing")
    else:
      echo "    empty propositions unexpectedly exported"

    # ── kernel re-execution (real Lean + Z3) ──────────────────────────────
    let kernel = verifyBundle(f.bundleDir, kernel = true)
    check kernel.exitCode == 0
    check statusOf(kernel, "kernel") == blsPass
    if kernel.exitCode != 0: dumpOutcome(kernel)

    # ── provenance + merge authority positive path ───────────────────────
    var attestation = %*{
      "schema": TestAttestationSchema,
      "signerRepository": "Archright/Axiom",
      "verified": true,
      "subjectDigestSha256": exported.evidenceDigest
    }
    attestation["run"] = manifest["run"]
    let attPath = f.root / "attestation.json"
    writeText(attPath, canonicalJsonString(attestation) & "\n")

    let runs = %*{
      "total_count": 1,
      "check_runs": [{
        "id": 1,
        "name": "admission-check",
        "status": "completed",
        "conclusion": "success",
        "head_sha": f.commit,
        "app": {"id": TestAppId}
      }]
    }
    let runsPath = f.root / "check-runs.json"
    writeText(runsPath, canonicalJsonString(runs) & "\n")

    let ruleset = %*{
      "id": TestRulesetId,
      "name": "main",
      "target": "branch",
      "enforcement": "active",
      "bypass_actors": newJArray(),
      "rules": [{
        "type": "required_status_checks",
        "parameters": {
          "strict_required_status_checks_policy": true,
          "required_status_checks": [{
            "context": "admission-check",
            "integration_id": TestAppId
          }]
        }
      }]
    }
    let rulesetPath = f.root / "ruleset.json"
    writeText(rulesetPath, canonicalJsonString(ruleset) & "\n")

    let external = verifyBundle(f.bundleDir, attestation = attPath,
      checkRuns = runsPath, ruleset = rulesetPath)
    check external.exitCode == 0
    check statusOf(external, "provenance") == blsPass
    check statusOf(external, "mergeAuthority") == blsPass
    if external.exitCode != 0: dumpOutcome(external)

    # ── negative external observations ───────────────────────────────────
    var badAttestation = %*{
      "schema": TestAttestationSchema,
      "signerRepository": "attacker/repo",
      "verified": true,
      "subjectDigestSha256": exported.evidenceDigest
    }
    badAttestation["run"] = manifest["run"]
    let badAttPath = f.root / "attestation-bad.json"
    writeText(badAttPath, canonicalJsonString(badAttestation) & "\n")
    let badProvenance = verifyBundle(f.bundleDir, attestation = badAttPath)
    check badProvenance.exitCode == 1
    check statusOf(badProvenance, "provenance") == blsFail

    var failedRuns = %*{
      "total_count": 1,
      "check_runs": [{
        "id": 2,
        "name": "admission-check",
        "status": "completed",
        "conclusion": "failure",
        "head_sha": f.commit,
        "app": {"id": TestAppId}
      }]
    }
    let failedRunsPath = f.root / "check-runs-failed.json"
    writeText(failedRunsPath, canonicalJsonString(failedRuns) & "\n")
    let failedAuthority = verifyBundle(f.bundleDir, checkRuns = failedRunsPath)
    check failedAuthority.exitCode == 1
    check statusOf(failedAuthority, "mergeAuthority") == blsFail

    var bypassRuleset = ruleset
    bypassRuleset["bypass_actors"] = %*[{"actor_id": 1}]
    let bypassPath = f.root / "ruleset-bypass.json"
    writeText(bypassPath, canonicalJsonString(bypassRuleset) & "\n")
    let bypassed = verifyBundle(f.bundleDir, ruleset = bypassPath)
    check bypassed.exitCode == 1
    check statusOf(bypassed, "mergeAuthority") == blsFail

    # ── tamper matrix ────────────────────────────────────────────────────
    expectFail(f, "t_missing_field", "bundleContent", proc(dir: string) =
      let m = manifestOf(dir)
      var stripped = newJObject()
      for k, v in m:
        if k != "sourceVault": stripped[k] = v
      reseal(dir, stripped))

    expectFail(f, "t_unknown_field", "bundleContent", proc(dir: string) =
      let m = manifestOf(dir)
      m["extraField"] = %true
      reseal(dir, m))

    expectFail(f, "t_duplicate_key", "bundleContent", proc(dir: string) =
      let text = readFile(dir / "manifest.json")
      writeText(dir / "manifest.json", text[0 .. 0] &
        "\"schema\":\"axiom.evidence-bundle.v2\"," & text[1 .. ^1]))

    expectFail(f, "t_evidence_digest", "bundleContent", proc(dir: string) =
      let m = manifestOf(dir)
      var digest = m["evidenceDigest"].getStr()
      digest[0] = if digest[0] == 'a': 'b' else: 'a'
      m["evidenceDigest"] = %digest
      writeText(dir / "manifest.json", canonicalManifestText(m)))

    expectFail(f, "t_subject_id", "bundleContent", proc(dir: string) =
      let m = manifestOf(dir)
      m["subject"]["subjectId"] = %sha256Hex("wrong subject")
      reseal(dir, m))

    expectFail(f, "t_cert_file_sha", "bundleContent", proc(dir: string) =
      let m = manifestOf(dir)
      writeText(dir / certRel(m, 0), readFile(dir / certRel(m, 0)) & " "))

    expectFail(f, "t_missing_cert", "bundleContent", proc(dir: string) =
      let m = manifestOf(dir)
      removeFile(dir / certRel(m, 0)))

    expectFail(f, "t_symlink_source", "bundleContent", proc(dir: string) =
      let target = dir / "sources" / "src" / "demo.nim"
      removeFile(target)
      createSymlink("/etc/hostname", target))

    expectFail(f, "t_cert_path", "bundleContent", proc(dir: string) =
      let m = manifestOf(dir)
      m["certs"][0]["path"] = %"../evil.json"
      reseal(dir, m))

    expectFail(f, "t_cert_proposition", "certEvidence", proc(dir: string) =
      let m = manifestOf(dir)
      let wrongHash = sha256Hex("wrong proposition")
      var doc = readCert(dir, m, 0)
      doc["propositionHash"] = %wrongHash
      m["certs"][0]["propositionHash"] = %wrongHash
      writeCert(dir, m, 0, doc)
      reseal(dir, m))

    expectFail(f, "t_axiom_allowlist", "certEvidence", proc(dir: string) =
      let m = manifestOf(dir)
      var doc = readCert(dir, m, 0)
      var kaa = parseStrictJson(doc["canonicalKaa"].getStr()).get
      kaa["observedAxiomSet"] = %*["sorryAx"]
      let canonicalKaa = canonicalJsonString(kaa)
      let kaaDigest = sha256Hex(canonicalKaa)
      doc["canonicalKaa"] = %canonicalKaa
      doc["kaaDigest"] = %kaaDigest
      doc["axiomsUsed"] = %*["sorryAx"]
      doc["evidenceId"] = %legacyEvidenceId(doc["obligationId"].getStr(),
        doc["propositionHash"].getStr(), doc["leanSourceHash"].getStr(), kaaDigest,
        doc["toolchainFingerprint"].getStr(), doc["executionContractDigest"].getStr())
      writeCert(dir, m, 0, doc)
      reseal(dir, m))

    expectFail(f, "t_source_blob", "bundleContent", proc(dir: string) =
      writeText(dir / "sources" / "src" / "demo.nim", "proc f*(): int = 43\n"))

    expectFail(f, "t_source_index_duplicate", "bundleContent", proc(dir: string) =
      let index = loadStrict(dir / "sources" / "source-index.json")
      index["entries"].add(index["entries"][0])
      let m = manifestOf(dir)
      m["subject"]["treeDigest"] = %treeDigestFor(index["entries"])
      m["subject"]["subjectId"] = %subjectIdFor(
        m["subject"]["repository"].getStr(), m["subject"]["commit"].getStr(),
        m["subject"]["treeDigest"].getStr(), m["subject"]["baseSha"].getStr())
      writeText(dir / "sources" / "source-index.json",
        canonicalJsonString(index) & "\n")
      reseal(dir, m))

    expectFail(f, "t_tree_digest", "bundleContent", proc(dir: string) =
      let index = loadStrict(dir / "sources" / "source-index.json")
      var sha = index["entries"][0]["sha256"].getStr()
      sha[0] = if sha[0] == 'a': 'b' else: 'a'
      index["entries"][0]["sha256"] = %sha
      writeText(dir / "sources" / "source-index.json",
        canonicalJsonString(index) & "\n"))

    expectFail(f, "t_source_hash", "subjectBinding", proc(dir: string) =
      let m = manifestOf(dir)
      var doc = readCert(dir, m, 0)
      doc["sourceHash"] = %sha256Hex("not the shipped blob")
      writeCert(dir, m, 0, doc)
      reseal(dir, m))

    # A certificate may claim a different axiom set; the fresh Lean run is the
    # surface that catches it (cert/KAA/manifest agree with each other).
    expectKernelFail(f, "t_kernel_axioms", proc(dir: string) =
      let m = manifestOf(dir)
      var doc = readCert(dir, m, 0)
      var kaa = parseStrictJson(doc["canonicalKaa"].getStr()).get
      kaa["observedAxiomSet"] = %*["propext"]
      let canonicalKaa = canonicalJsonString(kaa)
      let kaaDigest = sha256Hex(canonicalKaa)
      doc["canonicalKaa"] = %canonicalKaa
      doc["kaaDigest"] = %kaaDigest
      doc["axiomsUsed"] = %*["propext"]
      doc["evidenceId"] = %legacyEvidenceId(doc["obligationId"].getStr(),
        doc["propositionHash"].getStr(), doc["leanSourceHash"].getStr(), kaaDigest,
        doc["toolchainFingerprint"].getStr(), doc["executionContractDigest"].getStr())
      m["certs"][0]["axiomsUsed"] = %*["propext"]
      m["certs"][0]["evidenceId"] = doc["evidenceId"]
      writeCert(dir, m, 0, doc)
      reseal(dir, m))

    # ── theorem identity (DEBT#572) ────────────────────────────────────────
    # The declaration the kernel printed axioms FOR is the axis a decoy source
    # attacks. `CertKeys` admits no flat `theoremName` and no `observation`, so
    # a bundle certificate's ONLY claim carrier is `canonicalKaa.
    # receiptTheoremIdentity`; the previous comparison read the flat field,
    # which is always "" here, and therefore never ran.
    proc mutateKaaTheorem(dir: string; claimed: string) =
      let m = manifestOf(dir)
      var doc = readCert(dir, m, 0)
      var kaa = parseStrictJson(doc["canonicalKaa"].getStr()).get
      kaa["receiptTheoremIdentity"] = %claimed
      let canonicalKaa = canonicalJsonString(kaa)
      doc["canonicalKaa"] = %canonicalKaa
      doc["kaaDigest"] = %sha256Hex(canonicalKaa)
      doc["evidenceId"] = %legacyEvidenceId(doc["obligationId"].getStr(),
        doc["propositionHash"].getStr(), doc["leanSourceHash"].getStr(),
        doc["kaaDigest"].getStr(), doc["toolchainFingerprint"].getStr(),
        doc["executionContractDigest"].getStr())
      m["certs"][0]["evidenceId"] = doc["evidenceId"]
      writeCert(dir, m, 0, doc)
      reseal(dir, m)

    # An absent claim is a malformed projection, not "nothing to check".
    expectFail(f, "t_kaa_theorem_absent", "certEvidence", proc(dir: string) =
      mutateKaaTheorem(dir, ""))

    # The measured 8.2 forgery: every recorded field stays self-consistent and
    # the claim is simply a theorem the embedded source never states, so only a
    # fresh run can tell the difference.
    expectKernelFail(f, "t_kernel_theorem", proc(dir: string) =
      mutateKaaTheorem(dir, "inc3_correct"))

    # The resolver itself, without Lean or a bundle: carriers must agree, and
    # absence is an error rather than a skipped comparison.
    check claimedTheoremIdentity(%*{"theoremName": "decoy_true"}).get == "decoy_true"
    check claimedTheoremIdentity(%*{"theoremName": "inc3_correct",
      "observation": {"lean": {"theoremName": "decoy_true"}}}).isErr
    check claimedTheoremIdentity(%*{}).isErr
    check theoremIdentityBindingError("inc3_correct", "decoy_true").len > 0
    check theoremIdentityBindingError("decoy_true", "decoy_true").len == 0
    check theoremIdentityBindingError("", "decoy_true").len > 0
    check theoremIdentityBindingError("decoy_true", "").len > 0

    # The shape predicate is what separates "never made a claim" from "made a
    # claim we cannot read". Both are `canonicalKaa` strings, so the
    # discriminator is whether the value parses to a projection — not whether
    # the field is non-empty. The legacy vault certificate
    # (axiom.certificate.v3, src/verification/certificates/) stores a bare
    # digest: it carries no projection, so `ax cert verify --kernel` must not
    # invent a theorem requirement for it. A projection that parses but omits
    # `receiptTheoremIdentity` is the malformed case and still denies.
    let legacyShape = %*{"canonicalKaa": sha256Hex("legacy")}
    check not kaaProjectionPresent(legacyShape)
    check claimedTheoremIdentity(legacyShape).isErr   # nothing to read ...
    check not kaaProjectionPresent(%*{"canonicalKaa": ""})
    check not kaaProjectionPresent(%*{"canonicalKaa": "not json at all"})
    check not kaaProjectionPresent(%*{"canonicalKaa": "[1, 2]"})
    var projection = newJObject()
    projection["schema"] = %"axiom.kaa.v1"
    check kaaProjectionPresent(%*{"canonicalKaa": canonicalJsonString(projection)})
    check claimedTheoremIdentity(
      %*{"canonicalKaa": canonicalJsonString(projection)}).isErr  # ... malformed projection denies
    projection["receiptTheoremIdentity"] = %"demo_f"
    check claimedTheoremIdentity(
      %*{"canonicalKaa": canonicalJsonString(projection)}).get == "demo_f"

  test "standalone replay binds the theorem in a def+theorem source":
    let pureDefClassicalThm =
      "def bundlePureDef : Nat := 1\n" &
      "theorem bundleClassicalThm : True ∨ ¬True := Classical.em True\n"
    let classicalDefPureThm =
      "noncomputable def bundleClassicalDef : True ∨ ¬True := Classical.em True\n" &
      "theorem bundlePureThm : True := trivial\n"
    let defOnly = reexecuteLeanObserved(
      %*{"leanSource": "def bundleOnlyDef : Nat := 1"},
      "/nonexistent/lean", 1_000)
    check defOnly.verdict == krMissingInput
    check defOnly.theoremName == ""
    if findExe("lake").len == 0 or findExe("lean").len == 0:
      echo "SKIP: lean/lake not found"
    else:
      let defFirst = reexecuteLeanObserved(
        %*{"leanSource": pureDefClassicalThm}, "", 120_000)
      check defFirst.verdict == krPassed
      check defFirst.theoremName == "bundleClassicalThm"
      check defFirst.axes.len == 3
      check "Classical.choice" in defFirst.axes
      check "Quot.sound" in defFirst.axes
      check "propext" in defFirst.axes
      let thmFirst = reexecuteLeanObserved(
        %*{"leanSource": classicalDefPureThm}, "", 120_000)
      check thmFirst.verdict == krPassed
      check thmFirst.theoremName == "bundlePureThm"
      check thmFirst.axes.len == 0

# ── obligation theorem binding (DEBT#585): real product run ──────────────────

type ProductTargetRun = object
  state: JsonNode
  report: JsonNode
  cert: JsonNode
  certPath: string
  unitKey: string

proc runProductTarget(repo, root, target, moduleRelPath, runId: string): ProductTargetRun =
  let ax = repo / "bin" / "ax"
  let state = root / ("state_" & target)
  createDir(state / "data")
  copyFile(repo / "data" / "verification_scope.lock",
    state / "data" / "verification_scope.lock")
  copyFile(repo / "data" / "baseline.json", state / "data" / "baseline.json")
  let hadRoot = existsEnv("AXIOM_ROOT")
  let savedRoot = getEnv("AXIOM_ROOT", "")
  let hadState = existsEnv("AXIOM_STATE_DIR")
  let savedState = getEnv("AXIOM_STATE_DIR", "")
  putEnv("AXIOM_ROOT", repo)
  putEnv("AXIOM_STATE_DIR", state)
  try:
    let proveCmd = quoteShell(ax) & " prove --fresh --target " & target &
      " --limit 1 --run-id " & runId & " --run-attempt 1"
    let (proveOut, proveCode) = execCmdWithTimeout(proveCmd, timeoutMs = 300_000)
    check proveCode in [0, 1]
    if proveCode notin [0, 1]:
      echo proveOut
    let statePath = state / "logs" / "ax_proof_state.json"
    check fileExists(statePath)
    doAssert fileExists(statePath), "ax prove did not emit a proof state"

    let (reportOut, reportCode) = execCmdWithTimeout(
      quoteShell(ax) & " report --json", timeoutMs = 120_000)
    check reportCode in [0, 1]
    var reportDoc: JsonNode = nil
    try:
      reportDoc = parseJson(reportOut)
    except CatchableError as e:
      echo "report JSON parse failed: ", e.msg, "\n", reportOut
    check not reportDoc.isNil

    let vaultDir = state / "build" / "certificates"
    var certPath = ""
    var certDoc: JsonNode = nil
    for kind, path in walkDir(vaultDir):
      if kind != pcFile or not path.endsWith(".json") or
          extractFilename(path) == "manifest.json":
        continue
      let doc = loadStrict(path)
      if strOf(doc, "modulePath") == moduleRelPath and
          strOf(doc, "functionName") == target:
        certPath = path
        certDoc = doc
    check certPath.len > 0
    check not certDoc.isNil
    if certPath.len > 0:
      let (verifyOut, verifyCode) = execCmdWithTimeout(
        quoteShell(ax) & " cert verify " & quoteShell(certPath), timeoutMs = 120_000)
      check verifyCode == 0
      check "PASS" in verifyOut
      let (kernelOut, kernelCode) = execCmdWithTimeout(
        quoteShell(ax) & " cert verify --kernel " & quoteShell(certPath),
        timeoutMs = 180_000)
      check kernelCode == 0
      check "PASS" in kernelOut
      if kernelCode != 0:
        echo kernelOut
    result = ProductTargetRun(
      state: loadStrict(statePath),
      report: reportDoc,
      cert: certDoc,
      certPath: certPath,
      unitKey: moduleRelPath & "::" & target)
  finally:
    if hadRoot: putEnv("AXIOM_ROOT", savedRoot) else: delEnv("AXIOM_ROOT")
    if hadState: putEnv("AXIOM_STATE_DIR", savedState) else: delEnv("AXIOM_STATE_DIR")

suite "obligation theorem binding — real product run":
  test "proximityScore records the theorem conclusion, never the guard; closure and replay agree":
    let repo = repoRootFromSource()
    let ax = repo / "bin" / "ax"
    if not fileExists(ax):
      skip()
      echo "SKIP: bin/ax absent — the real product run test requires the CLI binary"
    else:
      let root = getTempDir() / ("axiom_1316_proximity_" &
        $getCurrentProcessId() & "_" & $epochTime().int64)
      removeDir(root)
      createDir(root)
      defer:
        try:
          removeDir(root)
        except CatchableError as e:
          echo "[cleanup] removeDir failed for ", root, ": ", e.msg
      let r = runProductTarget(repo, root, "proximityScore",
        "src/core/topology/topology_dependency.nim", "31316")
      check r.state{"unitEvidenceRefs"}.kind == JObject
      check r.state{"unitEvidenceRefs"}.hasKey(r.unitKey)
      let ce = r.state{"unitEvidenceRefs"}{r.unitKey}{"canonicalEvidence"}
      check ce.kind == JObject
      let canon = strOf(ce, "canonicalProposition")
      let guardCanon = "5:uoNot(4:boEq(5:boAdd(var(17:interfaceDistance,BV64),lit(1:1)),lit(1:0)))"
      check canon.len > 0
      check canon != guardCanon
      check "var(6:result" in canon
      check strOf(ce, "propositionHash") == sha256Hex(canon)
      check strOf(ce, "propositionHash") != sha256Hex(guardCanon)
      # Report projects the same conclusion; the guard is not recorded as verified.
      let repCe = r.report{"unitEvidenceRefs"}{r.unitKey}{"canonicalEvidence"}
      check strOf(repCe, "canonicalProposition") == canon
      let refsJson = $r.report{"unitEvidenceRefs"}
      check guardCanon notin refsJson
      # Certificate/SMT/receipt all bind the same conclusion + hypotheses.
      check strOf(r.cert, "propositionHash") == strOf(ce, "propositionHash")
      check strOf(r.cert, "leanSourceHash") == strOf(ce, "leanSourceHash")
      let kaa = parseJson(strOf(r.cert, "canonicalKaa"))
      check strOf(kaa, "receiptTheoremIdentity") == "proximityScore_post"
      check "theorem proximityScore_post" in strOf(r.cert, "leanSource")
      check "¬ ((interfaceDistance + 1) = 0) →" in strOf(r.cert, "leanSource")
      check "(not (= (bvadd interfaceDistance #x0000000000000001) #x0000000000000000))" in
        strOf(r.cert, "smtlib2")
      check "(not (and (bvsge result #x0000000000000000) (bvsle result #x000000000000003C)))" in
        strOf(r.cert, "smtlib2")

  test "normalizeMaxWorkers positive control remains verified through report/closure/replay":
    let repo = repoRootFromSource()
    let ax = repo / "bin" / "ax"
    if not fileExists(ax):
      skip()
      echo "SKIP: bin/ax absent — the real product run test requires the CLI binary"
    else:
      let root = getTempDir() / ("axiom_1316_nmw_" &
        $getCurrentProcessId() & "_" & $epochTime().int64)
      removeDir(root)
      createDir(root)
      defer:
        try:
          removeDir(root)
        except CatchableError as e:
          echo "[cleanup] removeDir failed for ", root, ": ", e.msg
      let r = runProductTarget(repo, root, "normalizeMaxWorkers",
        "src/core/orchestrator/orchestrator_api.nim", "31317")
      check r.state{"unitEvidenceRefs"}.hasKey(r.unitKey)
      let ce = r.state{"unitEvidenceRefs"}{r.unitKey}{"canonicalEvidence"}
      let canon = strOf(ce, "canonicalProposition")
      check canon == "4:boGe(var(6:result,BV64),lit(1:1))"
      check strOf(ce, "propositionHash") == sha256Hex(canon)
      check strOf(r.cert, "status") == "certGreen"
      let kaa = parseJson(strOf(r.cert, "canonicalKaa"))
      check strOf(kaa, "receiptTheoremIdentity") == "normalizeMaxWorkers_post"
      check strOf(r.report{"unitEvidenceRefs"}{r.unitKey}, "claimOutcome") == "clProved"
