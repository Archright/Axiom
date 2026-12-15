## Integration against real G7-full evidence in a clean, isolated checkout.
## Run via make test-g7-evidence immediately after the producer. Each case
## restores the output it changes; no test creates or seeds a gate journal.
import std/[json, os, osproc, strutils, tempfiles, unittest]
from core/trusted/stdlib_shield import safeMoveFile
import core/crypto/hash_kernel

const
  Target = "verify-contract-release-e2e-consume"
  Report = "logs/verify_contract_e2e_report.json"
  State = "logs/ax_proof_state.json"
  Kernel = "logs/verify_contract_e2e_kernel.out"
  Receipt = "logs/verify_contract_e2e_complete.sha256"
  Exe = "bin/ax"
  Journal = ".axiom/gate_history.jsonl"

if not fileExists(Receipt) or fileExists(Journal):
  quit("Expected a clean isolated checkout with a completed G7-full run and no gate history", 1)

proc consume(): tuple[output: string, exitCode: int] =
  execCmdEx("make --no-print-directory " & Target)

proc expectReject(message: string) =
  let attempt = consume()
  checkpoint(attempt.output)
  check attempt.exitCode == 2
  check message in attempt.output
  check "verify-contract-release-e2e-consume PASSED" notin attempt.output

proc rejectMissing(path, message: string) =
  let backup = genTempPath(".g7-fixture-", ".tmp", path.parentDir())
  safeMoveFile(path, backup)
  defer: safeMoveFile(backup, path)
  expectReject(message)

proc updateReceiptCase(path, original, changed: string) =
  let receipt = readFile(Receipt)
  let oldLine = sha256Hex(original) & "  " & path
  require oldLine in receipt
  writeFile(Receipt, receipt.replace(oldLine, sha256Hex(changed) & "  " & path))

proc rejectReport(variant: string; rehash: bool; message: string) =
  let report = readFile(Report)
  let receipt = readFile(Receipt)
  defer:
    writeFile(Report, report)
    writeFile(Receipt, receipt)
  var changed = parseJson(report)
  case variant
  of "commit", "tree": changed["runSubject"][variant] = %repeat('0', 40)
  of "verdict": changed["runOutcome"]["verdict"] = %"FAIL"
  else: changed["summary"]["symbolCount"] = %0
  let body = $changed
  writeFile(Report, body)
  if rehash:
    updateReceiptCase(Report, report, body)
  expectReject(message)

suite "G7 completed run handoff":
  test "real producer evidence passes with no gate history":
    let attempt = consume()
    checkpoint(attempt.output)
    require attempt.exitCode == 0
    check "G7 evidence OK:" in attempt.output

  test "missing receipt, proof state or kernel transcript cannot pass":
    rejectMissing(Receipt, "missing completion receipt")
    rejectMissing(State, "missing or empty input: " & State)
    rejectMissing(Kernel, "missing or empty input: " & Kernel)

  test "changed report bytes cannot pass":
    rejectReport("summary", false, "producer artifact digest mismatch")

  test "a byte-different executable cannot borrow the proof":
    let backup = genTempPath(".g7-fixture-", ".tmp", Exe.parentDir())
    safeMoveFile(Exe, backup)
    defer: safeMoveFile(backup, Exe)
    writeFile(Exe, readFile(backup) & "\n")
    setFilePermissions(Exe, getFilePermissions(backup))
    expectReject("bin/ax does not match the producer executable")

  test "resealing only the report checksum cannot replace current subject or verdict":
    rejectReport("commit", true, "report/state subject does not match current commit and tree")
    rejectReport("tree", true, "report/state subject does not match current commit and tree")
    rejectReport("verdict", true, "expected canonical PASS for the fresh target run")

  test "a different kernel acceptance receipt cannot use the replayed certificate":
    let state = readFile(State)
    let receipt = readFile(Receipt)
    defer:
      writeFile(State, state)
      writeFile(Receipt, receipt)
    let changed = parseJson(state)
    require changed["unitEvidenceRefs"].len == 1
    for _, evidence in changed["unitEvidenceRefs"]:
      evidence["canonicalEvidence"]["kaaDigest"] = %repeat('0', 64)
    let body = $changed
    writeFile(State, body)
    updateReceiptCase(State, state, body)
    expectReject("certificate does not match the target proof in the produced state")

  test "restored producer evidence still passes":
    let attempt = consume()
    checkpoint(attempt.output)
    check attempt.exitCode == 0
    check not fileExists(Journal)
