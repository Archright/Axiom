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

  # ── #1375 profile (SPEC-SERDE-ENUM-LINE-1375) ──────────────────────────
  let resolved1375 = findKaniProfile(KaniEnumLineHarness)
  doAssert resolved1375.found
  doAssert resolved1375.profile.claimId == "SPEC-SERDE-ENUM-LINE-1375"
  doAssert resolved1375.profile.feature == ""
  doAssert not findKaniProfile(KaniEnumLineHarness).profile.controlHarness
    .contains("documented_iff")
  doAssert findKaniProfile("harnesses::nope").found == false
  doAssert validateProfileFeatures(enumLine1375Profile(), "") == ""
  doAssert validateProfileFeatures(enumLine1375Profile(), "arbitrary_precision")
    .len > 0,
    "a featureless profile must reject --features"
  doAssert validateProfileFeatures(c3Profile(), "") .len > 0,
    "the C3 profile must require arbitrary_precision"

  proc enumLineFailureReport(): JsonNode =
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

  let enumLineFailure = enumLineFailureReport()
  doAssert validateFailure(enumLineFailure, KaniEnumLineHarness) == "",
    "the exact #1375 refutation must validate"
  doAssert validateFailure(enumLineFailure, KaniC3Harness).len > 0,
    "the #1375 report must not validate as the C3 target"

  let enumLineCrossAssertion = enumLineFailureReport()
  enumLineCrossAssertion["verification_results"]["results"][0]["checks"][0]["description"] =
    %KaniExpectedAssertion
  doAssert validateFailure(enumLineCrossAssertion, KaniEnumLineHarness).len > 0,
    "the C3 assertion must not validate under the #1375 profile"

  let enumLineWrongLine = enumLineFailureReport()
  enumLineWrongLine["verification_results"]["results"][0]["checks"][0]["location"]["line"] =
    %"41"
  doAssert validateFailure(enumLineWrongLine, KaniEnumLineHarness).len > 0,
    "a wrong assertion line must not validate"

  let enumLineUndetermined = enumLineFailureReport()
  enumLineUndetermined["verification_results"]["results"][0]["checks"] =
    %*[
      {"function": KaniEnumLineHarness, "status": "Undetermined",
       "category": "assertion",
       "description": KaniEnumLineExpectedAssertion,
       "location": {"file": "src/lib.rs", "line": "85"}},
      {"function": KaniEnumLineHarness, "status": "Failure",
       "category": "assertion",
       "description": KaniEnumLineExpectedAssertion,
       "location": {"file": "src/lib.rs", "line": "85"}}
    ]
  doAssert validateFailure(enumLineUndetermined, KaniEnumLineHarness).len > 0,
    "a refutation carrying an Undetermined check must be rejected"

  let enumLineUnwind = enumLineFailureReport()
  enumLineUnwind["verification_results"]["results"][0]["checks"] =
    %*[
      {"function": KaniEnumLineHarness, "status": "Failure",
       "category": "assertion",
       "description": KaniEnumLineExpectedAssertion,
       "location": {"file": "src/lib.rs", "line": "85"}},
      {"function": "memcmp", "status": "Failure",
       "category": "unwind",
       "description": "unwinding assertion loop 0",
       "location": {"file": "src/lib.rs", "line": "85"}}
    ]
  doAssert validateFailure(enumLineUnwind, KaniEnumLineHarness).len > 0,
    "a refutation carrying an unwind failure must be rejected"

  let enumLineDoubleFailure = enumLineFailureReport()
  enumLineDoubleFailure["verification_results"]["results"][0]["checks"] =
    %*[
      {"function": KaniEnumLineHarness, "status": "Failure",
       "category": "assertion",
       "description": KaniEnumLineExpectedAssertion,
       "location": {"file": "src/lib.rs", "line": "85"}},
      {"function": KaniEnumLineHarness, "status": "Failure",
       "category": "assertion",
       "description": "assertion failed: other",
       "location": {"file": "src/lib.rs", "line": "86"}}
    ]
  doAssert validateFailure(enumLineDoubleFailure, KaniEnumLineHarness).len > 0,
    "two failing checks must not be admitted as one refutation"

  let enumLineAsControl = enumLineFailureReport()
  enumLineAsControl["verification_results"]["results"][0]["harness_id"] =
    %KaniEnumLineControlHarness
  enumLineAsControl["error_details"][0]["harness_id"] = %KaniEnumLineControlHarness
  enumLineAsControl["cbmc"][0]["harness_id"] = %KaniEnumLineControlHarness
  doAssert validateFailure(enumLineAsControl, KaniEnumLineControlHarness).len > 0,
    "a control harness must never be admitted as a refutation"

  let enumLineAssertion = exactAssertionMetadata(enumLineFailure,
    KaniEnumLineHarness)
  doAssert not enumLineAssertion.isNil
  doAssert enumLineAssertion["description"].getStr ==
    KaniEnumLineExpectedAssertion
  doAssert enumLineAssertion["location"]["line"].getStr == "85"

  doAssert exactAssertionMetadata(enumLineFailure, KaniC3Harness).isNil

  let enumLinePaths = lanePaths("/tmp/axiom-state", KaniEnumLineHarness)
  doAssert enumLinePaths.logsDir == "/tmp/axiom-state/logs/kani-1375"
  doAssert enumLinePaths.statePath == "/tmp/axiom-state/logs/ax_proof_state.json"
  doAssert enumLinePaths.jsonPath ==
    "/tmp/axiom-state/logs/kani-1375/c3-schema.json"
  let enumLineControlPaths = lanePaths("/tmp/axiom-state",
    KaniEnumLineControlHarness)
  doAssert enumLineControlPaths.logsDir ==
    "/tmp/axiom-state/logs/kani-1375-control"
  doAssert enumLineControlPaths.statePath ==
    "/tmp/axiom-state/logs/kani-1375-control/ax_proof_state.json"
  doAssert enumLineControlPaths.statePath != enumLinePaths.statePath

  let enumLineEvidence = evidenceJson(KaniEnumLineHarness, "",
    enumLinePaths.statePath, enumLinePaths.jsonPath, "abc", 1,
    failedRun.runResult)
  doAssert enumLineEvidence["schemaVersion"].getStr ==
    "axiom.kani-enum-line-1375-evidence.v1"
  doAssert enumLineEvidence["claimId"].getStr == KaniEnumLineClaimId
  doAssert enumLineEvidence["claimOverlayPath"].getStr ==
    "config/claims/serde_enum_line_1375.json"
  doAssert enumLineEvidence["features"].getStr == ""
  doAssert enumLineEvidence["expectedAssertion"]["line"].getInt == 85

  echo "=== Kani C3 lane contract OK: exact FAIL / control INCONCLUSIVE ==="

main()
