## Integration test for the launch-evidence manifest against a completed local
## `make verify-contract` run. Run via `make test-evidence-manifest` immediately
## after the producer. Every case restores the file it changes; no case creates
## or seeds a gate journal, and no case re-proves.
import std/[json, os, osproc, strutils, tempfiles, unittest]
from core/trusted/stdlib_shield import safeMoveFile
import core/crypto/hash_kernel

const
  SealTarget = "evidence-manifest-seal"
  VerifyTarget = "evidence-manifest-verify"
  Manifest = "logs/evidence_manifest.json"
  ManifestSha = "logs/evidence_manifest.sha256"
  Report = "logs/verify_contract_e2e_report.json"
  State = "logs/ax_proof_state.json"
  Cert = "logs/verify_contract_e2e_cert_path.txt"
  Reproduction = "logs/evidence_reproduction.json"
  Receipt = "logs/verify_contract_e2e_complete.sha256"

if not fileExists(Receipt):
  quit("Expected a completed G7-full run (missing " & Receipt & "); run make verify-contract first", 1)

proc invoke(target: string): tuple[output: string, exitCode: int] =
  execCmdEx("make --no-print-directory " & target)

proc expectReject(target, message: string) =
  let attempt = invoke(target)
  checkpoint(attempt.output)
  check attempt.exitCode != 0
  check message in attempt.output

proc seal(): tuple[output: string, exitCode: int] = invoke(SealTarget)

proc verdictOf(manifest: string; predicate: string): string =
  result = ""
  if fileExists(manifest):
    result = parseJson(readFile(manifest)){"predicates"}{predicate}{"status"}.getStr("")

proc reseal() =
  ## Publish a seal over intentionally corrupted inputs. The seal path is
  ## allowed to succeed so the negative case isolates the VERIFY decision: a
  ## resealed manifest over corrupted evidence must still not report GO.
  discard seal()

suite "launch evidence manifest":
  test "sealing is deterministic and verification re-derives the same bytes":
    require seal().exitCode == 0
    let first = readFile(Manifest)
    let digest = readFile(ManifestSha)
    check parseJson(first){"launchVerdict"}.getStr("") == "GO"
    require seal().exitCode == 0
    check readFile(Manifest) == first
    check readFile(ManifestSha) == digest
    let attempt = invoke(VerifyTarget)
    checkpoint(attempt.output)
    check attempt.exitCode == 0
    check "evidence manifest OK:" in attempt.output

  test "P1 fails closed when the binary identity no longer matches the state":
    let state = readFile(State)
    defer: writeFile(State, state)
    var changed = parseJson(state)
    changed["executionIdentity"]["verifierBuildId"] = %repeat('0', 64)
    writeFile(State, $changed)
    reseal()
    check verdictOf(Manifest, "P1") == "FAIL"
    check parseJson(readFile(Manifest)){"launchVerdict"}.getStr("") != "GO"
    expectReject(VerifyTarget, "launch verdict is NO-GO")

  test "P2 fails closed when the run is not a fresh canonical PASS":
    let report = readFile(Report)
    defer: writeFile(Report, report)
    var changed = parseJson(report)
    changed["runOutcome"]["verdict"] = %"FAIL"
    writeFile(Report, $changed)
    reseal()
    check verdictOf(Manifest, "P2") == "FAIL"
    expectReject(VerifyTarget, "launch verdict is NO-GO")

  test "P3 fails closed when the TrustCommit journal disagrees with the certificate":
    let certPath = readFile(Cert).strip()
    let journal = "data/trusted/journal/" & parseJson(readFile(certPath)){"trustCommitId"}.getStr("") & ".json"
    let original = readFile(journal)
    defer: writeFile(journal, original)
    var changed = parseJson(original)
    var claim = parseJson(changed["claim"].getStr(""))
    claim["identityDigest"] = %repeat('0', 64)
    changed["claim"] = %($claim)
    writeFile(journal, $changed)
    reseal()
    check verdictOf(Manifest, "P3") == "FAIL"
    expectReject(VerifyTarget, "launch verdict is NO-GO")

  test "P4 is UNMEASURED without a reproduction observation and never passes":
    if fileExists(Reproduction):
      let original = readFile(Reproduction)
      defer: writeFile(Reproduction, original)
      removeFile(Reproduction)
      reseal()
      check verdictOf(Manifest, "P4") == "UNMEASURED"
      check parseJson(readFile(Manifest)){"launchVerdict"}.getStr("") != "GO"
      check "no second canonical execution in this run" in readFile(Manifest)

  test "P4 fails closed when a reproduction observation reproduces a different digest":
    if fileExists(Reproduction):
      let observation = readFile(Reproduction)
      let sealOriginal = readFile(Manifest)
      let shaOriginal = readFile(ManifestSha)
      defer:
        writeFile(Reproduction, observation)
        writeFile(Manifest, sealOriginal)
        writeFile(ManifestSha, shaOriginal)
      var changed = parseJson(observation)
      changed["canonicalDigest"] = %repeat('0', 64)
      changed["equal"] = %false
      writeFile(Reproduction, $changed)
      reseal()
      check verdictOf(Manifest, "P4") == "FAIL"
      expectReject(VerifyTarget, "launch verdict is NO-GO")

  test "P5 fails closed when a product projection no longer matches the runtime artifact":
    let state = readFile(State)
    defer: writeFile(State, state)
    var changed = parseJson(state)
    changed["summary"]["verified"] = %999999
    writeFile(State, $changed)
    reseal()
    check verdictOf(Manifest, "P5") == "FAIL"
    expectReject(VerifyTarget, "launch verdict is NO-GO")

  test "P6 fails closed when the negative control no longer actuates":
    let failure = "logs/verify_contract_e2e_failure_observation.json"
    let observation = readFile(failure)
    defer: writeFile(failure, observation)
    var changed = parseJson(observation)
    changed["proveExit"] = %0
    writeFile(failure, $changed)
    reseal()
    check verdictOf(Manifest, "P6") == "FAIL"
    expectReject(VerifyTarget, "launch verdict is NO-GO")

  test "a changed certificate cannot borrow a sealed manifest":
    let certPath = readFile(Cert).strip()
    let original = readFile(certPath)
    defer: writeFile(certPath, original)
    reseal()
    writeFile(certPath, original & "\n")
    expectReject(VerifyTarget, "certificate changed since the evidence manifest was sealed")

  test "a deleted seal cannot verify":
    let manifest = readFile(Manifest)
    let sha = readFile(ManifestSha)
    defer:
      writeFile(Manifest, manifest)
      writeFile(ManifestSha, sha)
    removeFile(Manifest)
    expectReject(VerifyTarget, "missing or empty input: " & Manifest)

  test "a resealed manifest with a different binary binding cannot verify":
    defer: discard seal()
    require seal().exitCode == 0
    var changed = parseJson(readFile(Manifest))
    changed["bindings"]["binarySha256"] = %repeat('0', 64)
    writeFile(Manifest, $changed & "\n")
    writeFile(ManifestSha, sha256Hex($changed & "\n") & "\n")
    expectReject(VerifyTarget, "bin/ax changed since the evidence manifest was sealed")
