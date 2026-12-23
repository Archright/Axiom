{.push raises: [CatchableError].}

## Unit tests for cli/cert_cli — `ax cert show` absence semantics (issue #225).
##
## §0.7 business scenario: listing a proof vault that does not exist (or is
## empty) must not exit 0 as if certificates had been shown. The explicit
## `--allow-missing` opt-in is the only success path for absence.

import std/json
import std/os
import std/posix
import std/strutils
import std/times
import std/unittest

import cli/cert_cli
import cli/verify_cli
import core/proof/source_fingerprint
import core/results
import core/trusted/fingerprint_generator
import core/trusted/trust_commit
import verification/certificate_identity
import verification/certificate_verifier
import verification/cert_export
import core/crypto/hash_kernel

type StdoutCapture = tuple[fd: cint, saved: cint, path: string]

proc beginStdoutCapture(path: string): StdoutCapture =
  flushFile(stdout)
  let fd = posix.open(cstring(path),
    posix.O_CREAT or posix.O_WRONLY or posix.O_TRUNC, 0o644)
  doAssert fd >= 0
  let saved = posix.dup(1.cint)
  doAssert saved >= 0
  doAssert posix.dup2(fd, 1.cint) >= 0
  (fd: fd, saved: saved, path: path)

proc endStdoutCapture(c: StdoutCapture): string =
  flushFile(stdout)
  doAssert posix.dup2(c.saved, 1.cint) >= 0
  discard posix.close(c.fd)
  discard posix.close(c.saved)
  readFile(c.path)

proc runCertVerifyCaptured(args: seq[string]; logPath: string): tuple[code: int, output: string] =
  let cap = beginStdoutCapture(logPath)
  try:
    result.code = runCertCli(args)
  finally:
    result.output = endStdoutCapture(cap)

proc runVerifyCaptured(certPath: string; logPath: string): tuple[code: int, output: string] =
  let cap = beginStdoutCapture(logPath)
  try:
    result.code = runVerifyCli(@[certPath])
  finally:
    result.output = endStdoutCapture(cap)

template withHermeticRoot(root: string; body: untyped) =
  let savedRoot = getEnv("AXIOM_ROOT", "")
  let savedState = getEnv("AXIOM_STATE_DIR", "")
  putEnv("AXIOM_ROOT", root)
  putEnv("AXIOM_STATE_DIR", root)
  try:
    body
  finally:
    if savedRoot.len > 0: putEnv("AXIOM_ROOT", savedRoot) else: delEnv("AXIOM_ROOT")
    if savedState.len > 0: putEnv("AXIOM_STATE_DIR", savedState) else: delEnv("AXIOM_STATE_DIR")

proc writeClosureFixture(tmpDir: string): tuple[certPath, sourcePath: string] =
  let modulePath = "module_target.nim"
  let sourcePath = tmpDir / modulePath
  let sourceContent = "proc probe(x: int): int = x + 1"
  writeFile(sourcePath, sourceContent)
  let irHash = "ir-hash-test-001"
  var cert = %*{
    "modulePath": modulePath,
    "functionName": "probe",
    "fingerprint": computeVerificationFingerprint(irHash, ""),
    "sourceHash": computeStableSourceFingerprint(sourceContent),
    "trusted": true,
    "status": "certZ3Candidate",
    "reason": "z3-verified",
    "claimId": "claim-test-1",
    "specificationId": "spec-test-1",
    "policyId": "policy-test-1",
    "schemaVersion": "1",
    "kernel": false,
    "solverStatus": "unsat",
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
  let commitRes = commitVerification(tmpDir, certificateTrustCommit(
    cert, modulePath, "probe", "unsat", irHash, "", ""))
  if not commitRes.ok:
    raise newException(IOError, "fixture journal commit failed: " & commitRes.error)
  cert["trustCommitId"] = newJString(commitRes.value)
  let certPath = tmpDir / "cert_probe.json"
  writeFile(certPath, $cert)
  (certPath: certPath, sourcePath: sourcePath)

proc makeTempWorkspace(): string =
  let base = getTempDir() / "axiom_cert_cli_test_" & $getCurrentProcessId() &
             "_" & $epochTime().int
  createDir(base)
  result = base

proc removeWorkspace(dir: string) =
  if dirExists(dir):
    removeDir(dir)

template withWorkspace(body: untyped) =
  let ws = makeTempWorkspace()
  let savedDir = getCurrentDir()
  try:
    setCurrentDir(ws)
    body
  finally:
    setCurrentDir(savedDir)
    removeWorkspace(ws)

suite "cert_cli — show absence (§0.7: proof vault missing)":
  test "missing vault exits 1":
    withWorkspace():
      check runCertCli(@["show"]) == 1

  test "missing vault with --allow-missing exits 0":
    withWorkspace():
      check runCertCli(@["show", "--allow-missing"]) == 0

  test "empty vault exits 1":
    withWorkspace():
      createDir(".axiom/vault")
      check runCertCli(@["show"]) == 1

  test "empty vault with --allow-missing exits 0":
    withWorkspace():
      createDir(".axiom/vault")
      check runCertCli(@["show", "--allow-missing"]) == 0

  test "vault with a certificate exits 0":
    withWorkspace():
      createDir(".axiom/vault")
      writeFile(".axiom/vault/abc123.json", "{}")
      check runCertCli(@["show"]) == 0

suite "cert_cli — show argument surface":
  test "show with a certificate id is rejected as invalid input":
    ## `show` lists the vault and has no id lookup — the id must not be
    ## silently ignored.
    withWorkspace():
      check runCertCli(@["show", "abc123"]) == 3

  test "show with an unknown flag is rejected as invalid input":
    withWorkspace():
      check runCertCli(@["show", "--bogus"]) == 3

  test "no subcommand exits 1":
    check runCertCli(@[]) == 1

suite "cert_cli / verify_cli — closure status preservation":
  test "valid certificate passes and missing journal remains non-success":
    let ws = makeTempWorkspace()
    let savedDir = getCurrentDir()
    try:
      setCurrentDir(ws)
      withHermeticRoot(ws):
        let fixture = writeClosureFixture(ws)
        let outPath = ws / "out.log"
        let validCert = runCertVerifyCaptured(@["verify", fixture.certPath], outPath)
        check validCert.code == 0
        check "PASS" in validCert.output
        let validVerify = runVerifyCaptured(fixture.certPath, outPath)
        check validVerify.code == 0
        check "VERIFIED" in validVerify.output
        for kind, path in walkDir(journalDir(ws)):
          if kind == pcFile and path.endsWith(".json"):
            removeFile(path)
        let missingCert = runCertVerifyCaptured(@["verify", fixture.certPath], outPath)
        check missingCert.code == 2
        check "JOURNAL_REQUIRED" in missingCert.output
        let missingVerify = runVerifyCaptured(fixture.certPath, outPath)
        check missingVerify.code == 1
        check "ccsJournalRequired" in missingVerify.output
    finally:
      setCurrentDir(savedDir)
      removeWorkspace(ws)

  test "stale normal source reports currentness-only wording in both CLIs":
    let ws = makeTempWorkspace()
    let savedDir = getCurrentDir()
    try:
      setCurrentDir(ws)
      withHermeticRoot(ws):
        let fixture = writeClosureFixture(ws)
        writeFile(fixture.sourcePath, "proc probe(x: int): int = x + 2")
        let outPath = ws / "out.log"
        let staleCert = runCertVerifyCaptured(@["verify", fixture.certPath], outPath)
        check staleCert.code == 4
        check "[cert] NOT CURRENT — " in staleCert.output
        check "currentness check returned dvcNotCurrent" in staleCert.output
        check "identity, attestation, journal, and replay checks were not run" in staleCert.output
        check "artifact is valid" notin staleCert.output
        let staleVerify = runVerifyCaptured(fixture.certPath, outPath)
        check staleVerify.code == 4
        check "[verify] NOT CURRENT — " in staleVerify.output
        check "currentness check returned dvcNotCurrent" in staleVerify.output
        check "identity, attestation, journal, and replay checks were not run" in staleVerify.output
        check "artifact is valid" notin staleVerify.output
        for kind, path in walkDir(journalDir(ws)):
          if kind == pcFile and path.endsWith(".json"):
            removeFile(path)
        let staleNoJournalCert = runCertVerifyCaptured(@["verify", fixture.certPath], outPath)
        check staleNoJournalCert.code == 4
        let staleNoJournalVerify = runVerifyCaptured(fixture.certPath, outPath)
        check staleNoJournalVerify.code == 4
    finally:
      setCurrentDir(savedDir)
      removeWorkspace(ws)

suite "cert_cli - capsule-verify (fresh-process capsule directory verification)":
  proc capsuleSha(c: char): string = "sha256:" & repeat(c, 64)

  proc writeValidCapsule(root: string) =
    createDir(root / "obs")
    let content = "0123456789ab"
    let fileSha = "sha256:" & hash_kernel.sha256Hex(content)
    var manifest = %*{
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
      "certificateSet": [],
      "certificateSetDigest": capsuleCertificateSetDigest(%*[]),
      "inventory": [{
        "path": "obs/axioms.txt",
        "role": "observation",
        "size": content.len,
        "sha256": fileSha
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
      "signature": nil
    }
    manifest["capsuleDigest"] = %capsuleDigestOfManifest(manifest)
    writeFile(root / "obs" / "axioms.txt", content)
    writeFile(root / "manifest.json", $manifest)

  test "valid capsule PASSes; tampered capsule FAILs; usage exits 2":
    let root = getTempDir() / "ax_capsule_cli_" & $getCurrentProcessId()
    removeDir(root)
    try:
      writeValidCapsule(root)
      let ok = runCertVerifyCaptured(@["capsule-verify", "--capsule", root],
        root & ".log")
      check ok.code == 0
      check "[cert] Capsule-verify: PASS" in ok.output
      let js = runCertVerifyCaptured(@["capsule-verify", "--capsule", root,
        "--json"], root & ".json.log")
      check js.code == 0
      let doc = parseJson(js.output)
      check doc["schema"].getStr() == "axiom.cert-capsule-verify.v1"
      check doc["verdict"].getStr() == "PASS"
      writeFile(root / "obs" / "axioms.txt", "0123456789ac")
      let bad = runCertVerifyCaptured(@["capsule-verify", "--capsule", root],
        root & ".bad.log")
      check bad.code == 1
      check "[cert] Capsule-verify: FAIL" in bad.output
      check "sha256" in bad.output
      let missing = runCertVerifyCaptured(@["capsule-verify", "--capsule",
        root & "_missing"], root & ".missing.log")
      check missing.code == 1
      check runCertCli(@["capsule-verify"]) == 2
      check runCertCli(@["capsule-verify", "--bogus"]) == 2
    finally:
      removeDir(root)
      for suffix in [".log", ".json.log", ".bad.log", ".missing.log"]:
        if fileExists(root & suffix): removeFile(root & suffix)

{.pop.}
