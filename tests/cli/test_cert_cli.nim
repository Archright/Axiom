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

suite "cert_cli - replay capsule emission + extended fresh-process recomputation":
  const replayCommit = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  const replayTree = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  const replayOut = "AXIOM_REPLAY_BEGIN\n4\nAXIOM_REPLAY_END"
  const replayCommand = "sh -c \"printf 'AXIOM_REPLAY_BEGIN\\n4\\nAXIOM_REPLAY_END'\""
  const replayTemplate = "\"<nim>\" c -r --hints:off --warnings:off --nimcache:\"<capsule-root>/replay/nimcache\" -o:\"<capsule-root>/replay/replay_harness_bin\" \"<capsule-root>/inputs/replay_harness.nim\""

  proc replayPayload(): seq[string] =
    let moduleSha = hash_kernel.sha256Hex("module")
    let inputsSha = hash_kernel.sha256Hex("subject-inputs")
    let footSha = hash_kernel.sha256Hex("repo-footprint")
    let commandDigest = hash_kernel.sha256Hex(replayCommand)
    let outputDigest = hash_kernel.sha256Hex(replayOut)
    let nimVersion = "Nim Compiler Version 2.2.10 [Linux: amd64]"
    let nimHash = repeat('d', 64)
    let stdlibHash = repeat('e', 64)
    let host = "linux-amd64"
    let envDigest = hash_kernel.sha256Hex(join(["nimVersion", nimVersion,
      "nimHash", nimHash, "stdlibHash", stdlibHash, "hostPlatform", host,
      "commandDigest", commandDigest], "\n"))
    @[
      "witness.schema=axiom.proposition-disproved.v1",
      "witness.adapter=nim-replay-v1",
      "witness.target=mod.nim::fn",
      "witness.call=fn(x=3)",
      "witness.fixture=none",
      "input.x=3",
      "propertyViolated=(>= result 4)",
      "replay.verdict=rvAgree",
      "replay.exitCode=0",
      "replay.subjectGitRef=" & replayCommit,
      "replay.treeMerkle=" & replayTree,
      "replay.moduleSha256=" & moduleSha,
      "replay.moduleSha256AfterRun=" & moduleSha,
      "replay.worktreeStable=true",
      "replay.subjectInputsPre=" & inputsSha,
      "replay.subjectInputsPost=" & inputsSha,
      "replay.repoFootprintPre=" & footSha,
      "replay.repoFootprintPost=" & footSha,
      "replay.nimVersion=" & nimVersion,
      "replay.nimHash=" & nimHash,
      "replay.stdlibHash=" & stdlibHash,
      "replay.hostPlatform=" & host,
      "replay.commandDigest=" & commandDigest,
      "replay.outputDigest=" & outputDigest,
      "replay.envDigest=" & envDigest,
      "replay.stubStatus=none",
      "replay.assumptionStatus=none"
    ]

  proc writeReplayFixture(root: string; payload: seq[string]): tuple[
      stateFile, stateRoot, capsuleOut, proposalPath, policyPath, scopePath: string] =
    let stateRoot = root / "state"
    let capsuleOut = root / "capsule"
    let proposalPath = stateRoot / "proposals" / "document.json"
    let policyPath = root / "config" / "policy" / "merge_admission.json"
    let scopePath = root / "data" / "verification_scope.lock"
    createDir(stateRoot / "logs")
    createDir(stateRoot / "build" / "certificates")
    createDir(stateRoot / "specs")
    createDir(stateRoot / "proposals")
    createDir(stateRoot / "capsule-replay")
    createDir(root / "config" / "policy")
    createDir(root / "data")
    writeFile(policyPath, "{\"schemaVersion\":1,\"policyId\":\"test-policy\"}\n")
    writeFile(scopePath, "{\"schema_version\":3,\"kernel_total\":1}\n")
    let specId = hash_kernel.sha256Hex("ok|0|1.0.0")
    let claimId = repeat('c', 64)
    let specNode = %*{
      "specId": "SPEC-TEST",
      "specOrigin": "soExplicit",
      "ruleId": "r",
      "ruleVersion": "1.0.0",
      "canonicalSpecIR": ["ok"],
      "carriers": [],
      "replay": {},
      "claimOwnership": {"owner": "test-owner"},
      "subject": {
        "repository": "acme/subject",
        "commit": replayCommit,
        "module": "mod.nim",
        "symbols": ["fn"],
        "sourceLines": "1-2",
        "blobSha256": hash_kernel.sha256Hex("module")
      }
    }
    writeFile(stateRoot / "specs" / "test_spec.json", $specNode)
    let proposalNode = %*{
      "schema_version": 2,
      "subject": {"repository": "acme/subject", "commit": replayCommit},
      "propositions": []
    }
    writeFile(proposalPath, $proposalNode)
    var payloadNode = newJArray()
    for line in payload: payloadNode.add(%line)
    var cert = %*{
      "schemaVersion": "axiom.certificate.v3",
      "modulePath": "mod.nim",
      "functionName": "fn",
      "sourceHash": repeat('1', 64),
      "irHash": repeat('2', 64),
      "leanProposition": "",
      "solverStatus": "sat",
      "status": "certRed",
      "winningStrategy": "none",
      "inputHash": "sha256:" & repeat('3', 64),
      "solverInputDigest": "sha256:" & repeat('4', 64),
      "solverResultDigest": "sha256:" & repeat('5', 64),
      "evidenceId": "",
      "claimBindingContract": "claim-v1",
      "claimId": claimId,
      "specificationId": specId,
      "policyId": "apV1",
      "subjectCommit": replayCommit,
      "counterExample": payloadNode,
      "toolchainIdentity": {"nim": "2.2.10"},
      "semanticProfileId": repeat('6', 64),
      "attestation": nil
    }
    let identity = v3IdentityFromJson(cert)
    cert["identityDigest"] = %identity
    writeFile(stateRoot / "build" / "certificates" / (identity & ".json"), $cert)
    let state = %*{
      "runSubject": {"commit": replayCommit, "tree": replayTree},
      "unitEvidenceRefs": {
        "mod.nim::fn": {
          "claimId": claimId,
          "claimOutcome": "clDisproved",
          "specificationId": specId,
          "counterExample": payloadNode
        }
      },
      "display": {
        "units": [{
          "targetSymbol": "mod.nim::fn",
          "adoptedSpecRef": {"specId": "SPEC-TEST", "specRelPath": "test_spec.json"}
        }]
      }
    }
    let stateFile = stateRoot / "logs" / "ax_proof_state.json"
    writeFile(stateFile, $state)
    let unitKeyHash = hash_kernel.sha256Hex("mod.nim::fn")
    let material = %*{
      "schemaVersion": "axiom.capsule-replay-material.v1",
      "unitKey": "mod.nim::fn",
      "subjectRepoRoot": root,
      "sourcePath": "mod.nim",
      "payload": payloadNode,
      "harnessSource": "echo \"AXIOM_REPLAY_BEGIN\"\necho \"4\"\necho \"AXIOM_REPLAY_END\"\n",
      "commandTemplate": replayTemplate,
      "replayCommand": replayCommand,
      "depSearchPaths": [],
      "nimVersion": "Nim Compiler Version 2.2.10 [Linux: amd64]",
      "nimHash": repeat('d', 64),
      "stdlibHash": repeat('e', 64),
      "hostPlatform": "linux-amd64",
      "subjectGitRef": replayCommit,
      "exitCode": 0
    }
    writeFile(stateRoot / "capsule-replay" / (unitKeyHash & ".json"), $material)
    writeFile(stateRoot / "capsule-replay" / "subject-fingerprint", repeat('f', 64) & "\n")
    (stateFile, stateRoot, capsuleOut, proposalPath, policyPath, scopePath)

  proc rehashManifest(capsuleRoot: string) =
    let manifestPath = capsuleRoot / "manifest.json"
    var manifest = parseJson(readFile(manifestPath))
    for entry in manifest["inventory"].items:
      let path = entry["path"].getStr()
      let content = readFile(capsuleRoot / path)
      entry["size"] = %content.len
      entry["sha256"] = %("sha256:" & hash_kernel.sha256Hex(content))
    manifest["capsuleDigest"] = %capsuleDigestOfManifest(manifest)
    writeFile(manifestPath, $manifest)

  test "capsule-export emits a replay capsule that PASSes recomputation; tamper FAILs; missing material fails closed":
    let root = getTempDir() / "ax_capsule_replay_" & $getCurrentProcessId()
    removeDir(root)
    createDir(root)
    let savedRoot = getEnv("AXIOM_ROOT", "")
    try:
      putEnv("AXIOM_ROOT", root)
      let payload = replayPayload()
      let fixture = writeReplayFixture(root, payload)
      let problem = emitCapsuleFromState(fixture.stateFile, fixture.capsuleOut, "")
      check problem == ""
      let manifest = parseJson(readFile(fixture.capsuleOut / "manifest.json"))
      check manifest["claims"][0]["kind"].getStr() == "replay_observation"
      check manifest["claims"][0]["requiredAxes"].len == 2
      check manifest["replayInputs"]["commands"][0].getStr() == replayTemplate
      let policyBytes = readFile(fixture.policyPath)
      let scopeBytes = readFile(fixture.scopePath)
      check manifest["policyScope"]["policySha256"].getStr() ==
        "sha256:" & hash_kernel.sha256Hex(policyBytes)
      check manifest["policyScope"]["scopeSha256"].getStr() ==
        "sha256:" & hash_kernel.sha256Hex(scopeBytes)
      check fileExists(fixture.capsuleOut / "inputs" / "policy.json")
      check fileExists(fixture.capsuleOut / "inputs" / "verification_scope.lock")
      check fileExists(fixture.capsuleOut / "inputs" / "replay_harness.nim")
      check fileExists(fixture.capsuleOut / "inputs" / "replay-dependencies.json")
      let ok = runCertVerifyCaptured(@["capsule-verify", "--capsule",
        fixture.capsuleOut, "--json"], root / ".ok.log")
      check ok.code == 0
      let doc = parseJson(ok.output)
      check doc["verdict"].getStr() == "PASS"
      check doc["capsuleIntegrity"].getStr() == "PASS"
      check doc["claimStatus"].getStr() == "UNKNOWN"
      check doc["assessmentCompleteness"].getStr() == "COMPLETE"
      check doc["provenanceAnchorStatus"].getStr() == "UNKNOWN"
      check doc["assessments"].len == 1
      check doc["assessments"][0]["schemaVersion"].getStr() == "axiom.assessment.v1"
      check doc["claims"].len == 1
      check doc["claimAssessments"].len == 1
      check doc["claimAssessments"][0]["status"].getStr() == "UNKNOWN"
      check doc["claimAssessments"][0]["axes"]["reproducibility"]["status"].getStr() == "PASS"
      check doc["claimAssessments"][0]["axes"]["provenanceAuthenticity"]["status"].getStr() == "UNKNOWN"
      check doc["claimAssessments"][0]["axes"].hasKey("proofValidity") == false
      check doc["assessments"][0]["axes"]["proofValidity"]["status"].getStr() == "UNKNOWN"
      # Sidecar-shaped overlay (adoption.subject + singular symbol; no
      # top-level subject, no repository slug): exporter derives the subject
      # binding from adoption.subject and the proposal's repository slug, and
      # capsule-verify recomputes it (absent claimOwnership == absent).
      let primarySpecContent = readFile(fixture.stateRoot / "specs" / "test_spec.json")
      let sidecarSpecNode = %*{
        "specId": "SPEC-SIDECAR-SHAPE",
        "specOrigin": "soExplicit",
        "ruleId": "r-sidecar",
        "ruleVersion": "1.0.0",
        "canonicalSpecIR": ["ok"],
        "adoption": {
          "adoptedSpecHash": hash_kernel.sha256Hex("ok|0|1.0.0"),
          "subject": {
            "source": "acme/subject prose",
            "module": "mod.nim",
            "symbol": "fn",
            "commit": replayCommit,
            "blobSha256": hash_kernel.sha256Hex("module")
          }
        }
      }
      writeFile(fixture.stateRoot / "specs" / "test_spec.json", $sidecarSpecNode)
      let sidecarOut = root / "capsule-sidecar"
      let sidecarProblem = emitCapsuleFromState(fixture.stateFile, sidecarOut, "")
      check sidecarProblem == ""
      let sidecarCheck = runCertVerifyCaptured(@["capsule-verify", "--capsule",
        sidecarOut, "--json"], root / ".sidecar.log")
      check sidecarCheck.code == 0
      let sidecarDoc = parseJson(sidecarCheck.output)
      check sidecarDoc["verdict"].getStr() == "PASS"
      check sidecarDoc["capsuleIntegrity"].getStr() == "PASS"
      let sidecarBinding = parseJson(readFile(sidecarOut / "claims" /
        "subject-binding.json"))
      check sidecarBinding["repository"].getStr() == "acme/subject"
      check sidecarBinding["modules"][0]["symbols"][0]["name"].getStr() == "fn"
      # Restore the primary fixture overlay before the remaining checks.
      writeFile(fixture.stateRoot / "specs" / "test_spec.json", primarySpecContent)
      # CLI surface dispatch works.
      let cliOut = root / "capsule-cli"
      let cli = runCertVerifyCaptured(@["capsule-export", "--state-file",
        fixture.stateFile, "--out", cliOut, "--json"], root / ".export.log")
      check cli.code == 0
      let cliDoc = parseJson(cli.output)
      check cliDoc["schema"].getStr() == "axiom.cert-capsule-export.v1"
      check cliDoc["verdict"].getStr() == "PASS"
      check runCertCli(@["capsule-export"]) == 2
      check runCertCli(@["capsule-export", "--state-file", fixture.stateFile]) == 2
      # Tampered assessment record must fail recomputation.
      let assessmentPath = fixture.capsuleOut / "assessments" / "assessment.json"
      var assessment = parseJson(readFile(assessmentPath))
      assessment["axes"]["reproducibility"]["evidence"] = %*["tampered"]
      writeFile(assessmentPath, $assessment)
      rehashManifest(fixture.capsuleOut)
      let tampered = runCertVerifyCaptured(@["capsule-verify", "--capsule",
        fixture.capsuleOut, "--json"], root / ".tampered.log")
      check tampered.code == 1
      let badDoc = parseJson(tampered.output)
      check badDoc["verdict"].getStr() == "FAIL"
      check "does not match consumer-recomputed" in badDoc["detail"].getStr()
      # Unsupported claim kind is refused explicitly.
      let kindPath = fixture.capsuleOut / "manifest.json"
      var kindManifest = parseJson(readFile(kindPath))
      kindManifest["claims"][0]["kind"] = %"adopted_model"
      kindManifest["capsuleDigest"] = %capsuleDigestOfManifest(kindManifest)
      writeFile(kindPath, $kindManifest)
      let unsupported = runCertVerifyCaptured(@["capsule-verify", "--capsule",
        fixture.capsuleOut, "--json"], root / ".unsupported.log")
      check unsupported.code == 1
      check "unsupported claim kind" in parseJson(unsupported.output)["detail"].getStr()
      # Missing replay material fails closed on export.
      removeDir(fixture.stateRoot / "capsule-replay")
      let missing = emitCapsuleFromState(fixture.stateFile,
        root / "capsule-missing", "")
      check "replay material" in missing
    finally:
      if savedRoot.len > 0: putEnv("AXIOM_ROOT", savedRoot) else: delEnv("AXIOM_ROOT")
      removeDir(root)
      for suffix in [".ok.log", ".tampered.log", ".unsupported.log", ".export.log"]:
        if fileExists(root & suffix): removeFile(root & suffix)

{.pop.}
