## Contract tests for the bounded Kani C3 backend.
## The lane is allowed to produce FAIL only for the exact admitted C3
## assertion, and must never turn a control success into a positive verdict.

import std/[json, strutils]
import cli/cli_outcome
import cli/kani_lane_cli
import core/results
import verification/accounting/run_accounting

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
      "rustc": "rustc 1.100.0-nightly (8925ea358 2026-08-20)",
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

proc successReport(): JsonNode =
  %*{
    "metadata": {
      "version": KaniExpectedSchema,
      "kani_version": KaniExpectedVersion,
      "target": KaniExpectedTarget
    },
    "tools": {
      "kani": KaniExpectedVersion,
      "cbmc": KaniExpectedCbmc,
      "rustc": "rustc 1.100.0-nightly (8925ea358 2026-08-20)",
      "solvers": [{"name": "cadical", "version": nil}]
    },
    "verification_results": {
      "summary": {"failed": 0, "successful": 1, "executed": 1},
      "results": [{
        "status": "Success",
        "harness_id": KaniWitnessHarness,
        "checks": []
      }]
    },
    "error_details": [{
      "harness_id": KaniWitnessHarness,
      "has_errors": false
    }]
  }

proc main() =
  let failure = failureReport()
  doAssert validateFailure(failure, KaniC3Harness) == "",
    "exact C3 failure must validate"
  doAssert validateFailure(failure, KaniWitnessHarness).len > 0,
    "C3 failure must not validate as the witness target"

  let success = successReport()
  doAssert validateFailure(success, KaniC3Harness).len > 0,
    "a successful run must not be admitted as a C3 refutation"
  doAssert validateSuccess(success, KaniWitnessHarness) == "",
    "witness success must validate as a control success"
  doAssert validateSuccess(success, KaniC3Harness).len > 0,
    "a C3-target success must not validate"

  let loweredFailure = failureReport()
  loweredFailure["verification_results"]["results"][0]["status"] = %"Success"
  doAssert validateFailure(loweredFailure, KaniC3Harness).len > 0,
    "status mismatch must be INCONCLUSIVE, not FAIL"
  doAssert validateEnvelope(loweredFailure).len == 0,
    "status mismatch is an outcome mismatch, not an envelope mismatch"

  let wrongAssertion = failureReport()
  wrongAssertion["verification_results"]["results"][0]["checks"][0]["description"] =
    %"assertion failed: something_else"
  doAssert validateFailure(wrongAssertion, KaniC3Harness).len > 0,
    "non-C3 assertion must not be admitted"

  let wrongFailureTarget = failureReport()
  wrongFailureTarget["metadata"]["target"] = %"x86_64-unknown-linux-musl"
  doAssert validateFailure(wrongFailureTarget, KaniC3Harness).len > 0,
    "wrong metadata.target must not be admitted as a C3 refutation"
  doAssert validateEnvelope(wrongFailureTarget).len > 0,
    "wrong metadata.target must be an envelope mismatch"

  let missingFailureTarget = failureReport()
  missingFailureTarget["metadata"].delete("target")
  doAssert validateFailure(missingFailureTarget, KaniC3Harness).len > 0,
    "missing metadata.target must not be admitted as a C3 refutation"

  let wrongFailureKani = failureReport()
  wrongFailureKani["tools"]["kani"] = %"0.67.0"
  doAssert validateFailure(wrongFailureKani, KaniC3Harness).len > 0,
    "wrong tools.kani must not be admitted as a C3 refutation"

  let wrongFailureRustc = failureReport()
  wrongFailureRustc["tools"]["rustc"] =
    %"rustc 1.100.0-nightly (8925ea358 2026-08-21)"
  doAssert validateFailure(wrongFailureRustc, KaniC3Harness).len > 0,
    "a rustc identity with the wrong date must not be admitted"

  let fragmentOnlyRustc = failureReport()
  fragmentOnlyRustc["tools"]["rustc"] = %"rustc 1.100.0-nightly (8925ea358)"
  doAssert validateEnvelope(fragmentOnlyRustc).len > 0,
    "a rustc fragment alone is not the full instrument identity"

  let missingFailureKani = failureReport()
  missingFailureKani["tools"].delete("kani")
  doAssert validateFailure(missingFailureKani, KaniC3Harness).len > 0,
    "missing tools.kani must not be admitted as a C3 refutation"

  let wrongFailureCategory = failureReport()
  wrongFailureCategory["verification_results"]["results"][0]["checks"][0]["category"] =
    %"unwind"
  doAssert validateFailure(wrongFailureCategory, KaniC3Harness).len > 0,
    "non-assertion check category must not be admitted"

  let missingFailureCategory = failureReport()
  missingFailureCategory["verification_results"]["results"][0]["checks"][0].delete("category")
  doAssert validateFailure(missingFailureCategory, KaniC3Harness).len > 0,
    "missing check category must not be admitted"

  let wrongFailureFunction = failureReport()
  wrongFailureFunction["verification_results"]["results"][0]["checks"][0]["function"] =
    %"harnesses::other"
  doAssert validateFailure(wrongFailureFunction, KaniC3Harness).len > 0,
    "a check from a different harness function must not be admitted"

  let assertion = exactAssertionMetadata(failure, KaniC3Harness)
  doAssert not assertion.isNil
  doAssert assertion["function"].getStr == KaniC3Harness
  doAssert assertion["category"].getStr == "assertion"
  doAssert assertion["location"]["file"].getStr == "src/lib.rs"
  doAssert assertion["location"]["line"].getStr == "41"

  let wrongSuccessTarget = successReport()
  wrongSuccessTarget["metadata"]["target"] = %"x86_64-unknown-linux-musl"
  doAssert validateSuccess(wrongSuccessTarget, KaniWitnessHarness).len > 0,
    "wrong metadata.target must not be admitted as a control success"

  let wrongSuccessKani = successReport()
  wrongSuccessKani["tools"]["kani"] = %"0.67.0"
  doAssert validateSuccess(wrongSuccessKani, KaniWitnessHarness).len > 0,
    "wrong tools.kani must not be admitted as a control success"

  let lockText = """
[[package]]
name = "other_crate"
version = "4"
checksum = "bad"

[[package]]
name = "serde_json"
version = "1.0.154"
checksum = "e7e9cc8b1b85264074fbcc02a88680c4096b1e47df8f739dceb03bf482f04bd6"
"""
  let subject = subjectIdentity(lockText)
  doAssert subject["package"].getStr == "serde_json"
  doAssert subject["version"].getStr == "1.0.154"
  doAssert subject["checksum"].getStr ==
    "e7e9cc8b1b85264074fbcc02a88680c4096b1e47df8f739dceb03bf482f04bd6"
  doAssert validateLockSubject(lockText) == ""
  let badChecksumLock = lockText.replace(KaniExpectedSerdeChecksum,
    "0000000000000000000000000000000000000000000000000000000000000000")
  doAssert validateLockSubject(badChecksumLock).len > 0,
    "a Cargo.lock checksum mismatch must be rejected"
  let badVersionLock = lockText.replace("version = \"1.0.154\"",
    "version = \"1.0.155\"")
  doAssert validateLockSubject(badVersionLock).len > 0,
    "a Cargo.lock version mismatch must be rejected"

  doAssert validateKaniFeatures(KaniC3Feature) == ""
  doAssert validateKaniFeatures(" arbitrary_precision ") == ""
  doAssert validateKaniFeatures(KaniC3Feature & ",extra").len > 0,
    "extra features must be rejected"
  doAssert validateKaniFeatures("extra").len > 0,
    "a different feature must be rejected"

  let missingRoot = requireProjectStateRoot("")
  doAssert missingRoot.isErr()
  doAssert missingRoot.error.kind == INVALID_INPUT
  doAssert exitCode(missingRoot.error.kind) == 3
  let goodRoot = requireProjectStateRoot(" /tmp/axiom-state ")
  doAssert goodRoot.isOk()
  doAssert goodRoot.get() == "/tmp/axiom-state"

  let c3Paths = lanePaths("/tmp/axiom-state", KaniC3Harness)
  let witnessPaths = lanePaths("/tmp/axiom-state", KaniWitnessHarness)
  doAssert c3Paths.statePath == "/tmp/axiom-state/logs/ax_proof_state.json"
  doAssert witnessPaths.statePath != c3Paths.statePath
  doAssert witnessPaths.evidencePath != c3Paths.evidencePath
  doAssert witnessPaths.jsonPath != c3Paths.jsonPath

  let ctx = defaultReuseVerificationContext()
  let rawEvidence = %*{"path": "/tmp/c3-schema.json", "sha256": "abc"}
  let failedRun = buildCanonicalState("failed", ctx, assertion, rawEvidence)
  doAssert failedRun.runResult.runOutcome.verdict == vrFail
  doAssert failedRun.runResult.runAccounting.proofFailedCount == 1
  doAssert failedRun.runResult.runAccounting.requiredCount == 1
  let failedRow = failedRun.reportJson["nodeReports"][0]
  doAssert failedRow["assertion"] == assertion
  doAssert failedRow["rawInstrumentEvidence"] == rawEvidence

  let inconclusiveRun = buildCanonicalState("unknown", ctx, nil, rawEvidence)
  doAssert inconclusiveRun.runResult.runOutcome.verdict == vrInconclusive
  doAssert inconclusiveRun.runResult.runAccounting.attemptedCount == 1
  doAssert inconclusiveRun.runResult.runAccounting.unsatisfiedCount == 0
  doAssert inconclusiveRun.reportJson["nodeReports"][0]["rawInstrumentEvidence"] ==
    rawEvidence

  let evidence = evidenceJson(KaniC3Harness, KaniC3Feature,
    "/tmp/axiom-state/logs/ax_proof_state.json",
    "/tmp/axiom-state/logs/kani-c3/c3-schema.json", "abc", 1,
    failedRun.runResult)
  doAssert evidence["claimOverlayPath"].getStr == KaniClaimOverlayPath
  doAssert evidence["claimOverlayPath"].getStr ==
    "config/claims/serde_isf64_ap.json"
  doAssert evidence["features"].getStr == KaniC3Feature

  echo "=== Kani C3 lane contract OK: exact FAIL / control INCONCLUSIVE ==="

main()
