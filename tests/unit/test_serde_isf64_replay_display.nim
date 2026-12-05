# Docs-only display projection for the serde is_f64 AP replay claim.
# The machine/claim half is already decided; this test proves the display
# layer projects DISPROVED + BUG_SUSPECTED for a recordedDisclaiming source
# without a BUG_FOUND E1 basis.

import std/json
import cli/verdict_display

proc main() =
  let ownership = %*{
    "owner": "software-requirement",
    "contract": "docs/spec/external_replay_claim_contract.md",
    "adoptionRef": "experiments/serde-json-contradiction-2026-12/docs-only-classification.md"
  }

  let input = BugVerdictDisplayInput(
    machineEstablished: true,
    machineTuple: %*{
      "verdict": "FAIL",
      "claimOutcome": "clDisproved",
      "verificationDecision": ""
    },
    ruleId: "serde-isf64-doc-contract",
    ownership: ownership,
    groundsRefs: @[
      "serde_json f51fa15 src/number.rs:106-113#recorddigest"
    ],
    groundsRawDigest: "recorddigest",
    assessment: GroundsAssessment(
      aValid: true,
      cValid: false,
      cClaimed: false,
      cQuartetComplete: false,
      dualUse: false,
      e1Present: false,
      e1Effective: false,
      e2e3Present: false,
      requirementSourceStatus: "recordedDisclaiming",
      validationReason: ""
    ),
    targetSymbol: "serde_json::number::Number::is_f64",
    rowStatus: "failed",
    scopeStatus: scopeVerifiedMatch,
    claimOutcome: "clDisproved",
    quartetPayloadDigest: "quartetdigest",
    quartetComplete: true,
    subjectCommit: "f51fa15a7015c7d02817a46d2db44c899a0016e8",
    subjectBlob: "5cf1e7e46001fd46860c906d9c353d950632af742cbb7c154049ca22d3925073",
    specId: "SPEC-SERDE-ISF64-AP",
    specRelPath: "config/spec/serde_isf64_ap.json"
  )

  let display = displayBugVerdict(input)
  doAssert display.propositionVerdict == propositionDisprovedSpelling
  doAssert display.bugAttribution == bugSuspectedLabel
  doAssert display.requirementSourceStatus == "recordedDisclaiming"
  doAssert "upstream-spec" in display.uncertaintyKinds
  doAssert display.adoptedSpecId == "SPEC-SERDE-ISF64-AP"
  echo "=== serde is_f64 replay display OK: DISPROVED / BUG_SUSPECTED ==="

main()
