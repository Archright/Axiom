## Runtime tests for the bounded Kani C3 lane persistence/read-back boundary.
## The persisted canonical state must remain readable only through verified raw
## instrument evidence, and the witness control must never overwrite it.

import std/[json, os, strutils]
import cli/kani_lane_cli
import core/crypto/hash_kernel
import core/results
import verification/accounting/run_accounting
import verification/report_engine

proc failureReport(): JsonNode =
  %*{
    "metadata": {
      "version": KaniExpectedSchema,
      "kani_version": KaniExpectedVersion,
      "target": KaniExpectedTarget
    },
    "tools": {
      "kani": KaniExpectedVersion,
      "cbmc": KaniExpectedCbmc,
      "rustc": KaniExpectedRustc,
      "solvers": [{"name": "cadical", "version": nil}]
    },
    "verification_results": {
      "summary": {"failed": 1, "successful": 0, "executed": 1},
      "results": [{
        "status": "Failure",
        "harness_id": KaniC3Harness,
        "checks": [{
          "function": KaniC3Harness,
          "status": "Failure",
          "category": "assertion",
          "description": KaniExpectedAssertion,
          "location": {"file": "src/lib.rs", "line": "41"}
        }]
      }]
    },
    "error_details": [{
      "harness_id": KaniC3Harness,
      "error_type": "assertion_failure",
      "exit_status": "properties_failed",
      "failed_properties_type": "PanicsOnly",
      "has_errors": true
    }],
    "cbmc": [{
      "harness_id": KaniC3Harness,
      "configuration": {"solver": "cadical"}
    }]
  }

proc main() =
  let root = getTempDir() / ("axiom_kani_lane_runtime_" &
    $getCurrentProcessId())
  if dirExists(root):
    removeDir(root)
  createDir(root)
  defer:
    if dirExists(root):
      removeDir(root)

  let c3Paths = lanePaths(root, KaniC3Harness)
  let witnessPaths = lanePaths(root, KaniWitnessHarness)
  createDir(c3Paths.logsDir)
  let rawPath = c3Paths.jsonPath
  let logPath = c3Paths.kaniLogPath
  let failure = failureReport()
  let rawText = $failure
  let logText = "VERIFICATION:- FAILED\n"
  writeFile(rawPath, rawText)
  writeFile(logPath, logText)
  let rawSha = sha256Hex(rawText)
  let logSha = sha256Hex(logText)
  let evidenceRef = %*{
    "path": rawPath,
    "sha256": rawSha,
    "kaniLogPath": logPath,
    "kaniLogSha256": logSha,
    "harness": KaniC3Harness,
    "instrument": instrumentIdentity(failure)
  }
  doAssert verifyRawKaniEvidence(evidenceRef).error == "",
    "intact raw instrument evidence must verify"

  let wrongInstrument = parseJson($evidenceRef)
  wrongInstrument["instrument"]["rustc"] =
    %"rustc 1.100.0-nightly (8925ea358 2026-08-21)"
  doAssert verifyRawKaniEvidence(wrongInstrument).error.len > 0,
    "a state-side instrument mismatch must be rejected"

  writeFile(rawPath, rawText & "\n")
  doAssert verifyRawKaniEvidence(evidenceRef).error.contains("sha256"),
    "raw JSON tamper must fail the SHA-256 check"
  writeFile(rawPath, rawText)

  let assertion = exactAssertionMetadata(failure, KaniC3Harness)
  doAssert not assertion.isNil
  let ctx = defaultReuseVerificationContext()
  let built = buildCanonicalState("failed", ctx, assertion, evidenceRef)
  var evidence = evidenceJson(KaniC3Harness, KaniC3Feature,
    c3Paths.statePath, rawPath, rawSha, 1, built.runResult)
  doAssert evidence["claimOverlayPath"].getStr == KaniClaimOverlayPath
  let persisted = persistKaniArtifacts(c3Paths.statePath,
    c3Paths.evidencePath, built.reportJson, evidence)
  doAssert persisted.isOk(), persisted.error.msg

  let loaded = loadReportProofState(c3Paths.statePath)
  doAssert loaded.isOk(), loaded.error
  let stateJson = loaded.get()
  doAssert validateKaniStateRawEvidence(stateJson) == "",
    "persisted state must verify against its raw instrument evidence"
  doAssert stateJson["runOutcome"]["verdict"].getStr == "FAIL"
  doAssert stateJson["runOutcome"]["gateVerdict"].getStr == "FAIL"
  doAssert stateJson["runOutcome"]["verificationComplete"].getBool == false
  doAssert computeReportExitCode(stateJson) == 1

  let c3StateBefore = readFile(c3Paths.statePath)
  let c3EvidenceBefore = readFile(c3Paths.evidencePath)
  let witnessReport = %*{
    "nodeReports": [],
    "runAccounting": {},
    "runOutcome": {"verdict": "INCONCLUSIVE"}
  }
  let witnessPersist = persistKaniArtifacts(witnessPaths.statePath,
    witnessPaths.evidencePath, witnessReport, %*{"schemaVersion": "witness"})
  doAssert witnessPersist.isOk(), witnessPersist.error.msg
  doAssert readFile(c3Paths.statePath) == c3StateBefore,
    "witness persistence must not overwrite the C3 canonical state"
  doAssert readFile(c3Paths.evidencePath) == c3EvidenceBefore,
    "witness persistence must not overwrite the C3 canonical evidence"
  doAssert fileExists(witnessPaths.statePath)
  doAssert fileExists(witnessPaths.evidencePath)

  let blockedRoot = root / "blocked"
  createDir(blockedRoot)
  writeFile(blockedRoot / "not_a_dir", "x")
  let blockedStatePath = root / "blocked-state.json"
  let failedPersist = persistKaniArtifacts(blockedStatePath,
    blockedRoot / "not_a_dir" / "evidence.json",
    %*{"nodeReports": []}, %*{})
  doAssert failedPersist.isErr(),
    "evidence persistence failure must fail the lane"
  doAssert not fileExists(blockedStatePath),
    "no canonical terminal state may remain when evidence persistence fails"

  echo "=== Kani C3 lane runtime OK: raw evidence / persistence / witness ==="

main()