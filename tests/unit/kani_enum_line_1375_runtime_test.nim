## Runtime tests for the second admitted Kani profile
## (SPEC-SERDE-ENUM-LINE-1375). The persisted #1375 state must read back only
## through its own raw instrument evidence and must not be confused with the
## C3 profile state.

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
        "harness_id": KaniEnumLineHarness,
        "checks": [{
          "function": KaniEnumLineHarness,
          "status": "Failure",
          "category": "assertion",
          "description": KaniEnumLineExpectedAssertion,
          "location": {"file": "src/lib.rs", "line": "85"}
        }]
      }]
    },
    "error_details": [{
      "harness_id": KaniEnumLineHarness,
      "error_type": "assertion_failure",
      "exit_status": "properties_failed",
      "failed_properties_type": "PanicsOnly",
      "has_errors": true
    }],
    "cbmc": [{
      "harness_id": KaniEnumLineHarness,
      "configuration": {"solver": "cadical"}
    }]
  }

proc main() =
  let root = getTempDir() / ("axiom_kani_1375_runtime_" &
    $getCurrentProcessId())
  if dirExists(root):
    removeDir(root)
  createDir(root)
  defer:
    if dirExists(root):
      removeDir(root)

  let profile = enumLine1375Profile()
  let paths = lanePaths(root, KaniEnumLineHarness, profile)
  doAssert paths.logsDir == root / "logs" / "kani-1375"
  createDir(paths.logsDir)

  let failure = failureReport()
  let rawText = $failure
  let rawSha = sha256Hex(rawText)
  let logText = "VERIFICATION:- FAILED\n"
  let logSha = sha256Hex(logText)
  writeFile(paths.jsonPath, rawText)
  writeFile(paths.kaniLogPath, logText)

  let evidenceRef = %*{
    "path": paths.jsonPath,
    "sha256": rawSha,
    "kaniLogPath": paths.kaniLogPath,
    "kaniLogSha256": logSha,
    "harness": KaniEnumLineHarness,
    "instrument": instrumentIdentity(failure)
  }
  doAssert verifyRawKaniEvidence(evidenceRef).error == "",
    "#1375 raw instrument evidence must verify"

  let assertion = exactAssertionMetadata(failure, KaniEnumLineHarness, profile)
  doAssert not assertion.isNil
  doAssert assertion["location"]["line"].getStr == "85"

  let ctx = defaultReuseVerificationContext()
  let built = buildCanonicalState("failed", ctx, assertion, evidenceRef,
    profile)
  doAssert built.runResult.runOutcome.verdict == vrFail
  doAssert built.runResult.runAccounting.proofFailedCount == 1
  doAssert built.reportJson["nodeReports"][0]["nodeId"].getStr ==
    "SPEC-SERDE-ENUM-LINE-1375"

  var evidence = evidenceJson(KaniEnumLineHarness, "",
    paths.statePath, paths.jsonPath, rawSha, 1, built.runResult, profile)
  doAssert evidence["schemaVersion"].getStr ==
    "axiom.kani-enum-line-1375-evidence.v1"
  doAssert evidence["claimId"].getStr == KaniEnumLineClaimId
  doAssert evidence["claimOverlayPath"].getStr == KaniEnumLineOverlayPath
  doAssert evidence["expectedAssertion"]["line"].getInt == 85

  let persisted = persistKaniArtifacts(paths.statePath, paths.evidencePath,
    built.reportJson, evidence)
  doAssert persisted.isOk(), persisted.error.msg

  let loaded = loadReportProofState(paths.statePath)
  doAssert loaded.isOk(), loaded.error
  let stateJson = loaded.get()
  doAssert validateKaniStateRawEvidence(stateJson) == "",
    "persisted #1375 state must verify against its raw instrument evidence"
  doAssert stateJson["runOutcome"]["verdict"].getStr == "FAIL"
  doAssert stateJson["runOutcome"]["gateVerdict"].getStr == "FAIL"
  doAssert stateJson["runOutcome"]["verificationComplete"].getBool == false
  doAssert computeReportExitCode(stateJson) == 1

  # A tampered raw export must fail the SHA-256 binding.
  writeFile(paths.jsonPath, rawText & "\n")
  doAssert verifyRawKaniEvidence(evidenceRef).error.contains("sha256"),
    "raw JSON tamper must fail the SHA-256 check"
  writeFile(paths.jsonPath, rawText)

  # The C3 profile must not accept a #1375 harness/state as its own.
  let c3ProfileValue = c3Profile()
  let c3Paths = lanePaths(root, KaniC3Harness, c3ProfileValue)
  createDir(c3Paths.logsDir)
  writeFile(c3Paths.jsonPath, rawText)
  writeFile(c3Paths.kaniLogPath, logText)
  let c3EvidenceRef = %*{
    "path": c3Paths.jsonPath,
    "sha256": rawSha,
    "kaniLogPath": c3Paths.kaniLogPath,
    "kaniLogSha256": logSha,
    "harness": KaniC3Harness,
    "instrument": instrumentIdentity(failure)
  }
  let c3Built = buildCanonicalState("failed", ctx, assertion, c3EvidenceRef,
    c3ProfileValue)
  let c3LoadedState = c3Built.reportJson
  doAssert validateKaniStateRawEvidence(c3LoadedState).len > 0,
    "the C3 profile must reject #1375 raw evidence"

  # The control harness path is isolated from the refutation state.
  let controlPaths = lanePaths(root, KaniEnumLineControlHarness, profile)
  doAssert controlPaths.statePath != paths.statePath
  doAssert controlPaths.logsDir == root / "logs" / "kani-1375-control"

  echo "=== Kani #1375 lane runtime OK: raw evidence / persistence / isolation ==="

main()
