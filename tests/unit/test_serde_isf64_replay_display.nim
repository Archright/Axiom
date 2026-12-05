# Docs-only display projection for the serde is_f64 AP replay claim.
# This test consumes the REAL adoption overlay and grounds record: the
# machine/claim half is already decided, and the display layer must project
# DISPROVED + BUG_SUSPECTED for a recordedDisclaiming source without a
# BUG_FOUND E1 basis.

import std/[json, os, strutils]
import cli/verdict_display
import core/crypto/hash_kernel
import core/trusted/bug_attribution_grounds
import core/trusted/specification_artifact
import core/types/results
import core/utils/repo_root

const
  OverlayRel = "config/claims/serde_isf64_ap.json"
  GroundsRel = "data/bug_attribution/SPEC-SERDE-ISF64-AP.json"

proc loadRepoJson(rel: string): JsonNode =
  parseJson(readFile(repoRootConst() / rel))

proc main() =
  let overlay = loadRepoJson(OverlayRel)
  let grounds = loadRepoJson(GroundsRel)

  # Real-record gate: the adoption overlay's claimOwnership validates against
  # the closed owner set, and the grounds record validates against the cited
  # overlay (subject binding, quartet, all-false E-categories, digest).
  let ownershipRes = validateClaimOwnership(overlay)
  doAssert ownershipRes.isOk(), ownershipRes.err
  doAssert ownershipRes.get() == "software-requirement"

  # The overlay is an authorized explicit spec (PR-B consumes this path).
  let specRes = explicitSpecFromOverlay(overlay)
  doAssert specRes.isOk(), specRes.err
  doAssert specRes.get().ruleId == overlay["ruleId"].getStr

  let assessment = assessGrounds(grounds, overlay)
  doAssert assessment.aValid, assessment.validationReason
  doAssert assessment.validationReason.len == 0
  doAssert not assessment.cValid
  doAssert not assessment.e1Present
  doAssert not assessment.e1Effective
  doAssert assessment.requirementSourceStatus == "recordedDisclaiming"

  let reproduction = grounds["anomaly"]["observationQuartet"]["reproduction"]
  let input = BugVerdictDisplayInput(
    machineEstablished: true,
    machineTuple: %*{
      "verdict": "FAIL",
      "claimOutcome": "clDisproved",
      "verificationDecision": ""
    },
    ruleId: overlay["ruleId"].getStr,
    ownership: overlay["claimOwnership"],
    groundsRefs: groundsRefEntries(grounds),
    groundsRawDigest: sha256Hex(readFile(repoRootConst() / GroundsRel)),
    assessment: assessment,
    targetSymbol: "serde_json::number::Number::is_f64",
    rowStatus: "failed",
    scopeStatus: scopeVerifiedMatch,
    claimOutcome: "clDisproved",
    quartetPayloadDigest: sha256Hex($reproduction),
    quartetComplete: true,
    subjectCommit: overlay["subject"]["commit"].getStr,
    subjectBlob: overlay["subject"]["blobSha256"].getStr,
    specId: overlay["specId"].getStr,
    specRelPath: OverlayRel
  )

  let display = displayBugVerdict(input)
  doAssert display.propositionVerdict == propositionDisprovedSpelling
  doAssert display.bugAttribution == bugSuspectedLabel
  doAssert display.requirementSourceStatus == "recordedDisclaiming"
  doAssert "upstream-spec" in display.uncertaintyKinds
  doAssert display.adoptedSpecId == "SPEC-SERDE-ISF64-AP"
  doAssert display.adoptedSpecRelPath == OverlayRel
  doAssert "software requirement" in display.ruleJudgment
  doAssert "unverified" notin display.groundsValidation
  echo "=== serde is_f64 real-record display OK: DISPROVED / BUG_SUSPECTED ==="

main()
