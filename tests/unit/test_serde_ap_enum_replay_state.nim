# External replay claim → prove state carrier (AP enum, common envelope).
# The claim projection is already decided (clDisproved); the engine projects it
# into the existing display v3 + findingEvidence shapes. This test consumes the
# REAL AP-enum adoption overlay and grounds record and a synthetic projection
# carrying the common envelope schema and the overlay's own specification identity.

import std/[json, os, strutils]
import cli/axiom_engine
import cli/verdict_display
import core/trusted/specification_artifact
import core/types/results
import core/utils/repo_root
import verification/accounting/run_accounting

const
  OverlayRel = "config/claims/serde_ap_enum_ap.json"
  GroundsRel = "data/bug_attribution/SPEC-SERDE-AP-ENUM.json"
  UnitKey = "serde_json::de::ParserNumber::visit"
  PinnedCommit = "f51fa15a7015c7d02817a46d2db44c899a0016e8"
  PinnedTree = "a428bd2128316e398abdf3eec298a208833adf3c"
  PinnedBlob = "cb55666913c47d86130e7bd48a9c35081ea9a4bb0e2c45ab6429912d905629c5"

proc loadRepoJson(rel: string): JsonNode =
  parseJson(readFile(repoRootConst() / rel))

proc projectionFixture(overlay: JsonNode): JsonNode =
  let spec = explicitSpecFromOverlay(overlay).get()
  %*{
    "schema": externalReplayClaimCommonSchema,
    "subject": {
      "commit": PinnedCommit,
      "tree": PinnedTree,
      "moduleSha256": PinnedBlob,
      "featureScope": "arbitrary_precision",
      "exactInput": "E::F(159.1f32)"},
    "observation": {
      "rust_value": "E::F(159.1f32)",
      "serialized_json": "159.1",
      "untagged_roundtrip": false,
      "tagged_roundtrip": false,
      "expected": true, "observed": false,
      "body": "untagged.roundtrip=false"},
    "claim": {
      "outcome": "clDisproved",
      "claimId": repeat("1a", 32),
      "evidenceId": repeat("2b", 32),
      "solverEvidence": false,
      "replayability": true},
    "projection": {
      "schemaVersion": "2",
      "subjectId": UnitKey,
      "outcome": "clDisproved",
      "specificationId": spec.specIdentity}}

proc pinnedProbe(): BugVerdictSubjectIdentity =
  BugVerdictSubjectIdentity(probeOk: true, commit: PinnedCommit, blob: PinnedBlob)

proc main() =
  putEnv("AXIOM_ROOT", repoRootConst())

  let overlay = loadRepoJson(OverlayRel)
  let grounds = loadRepoJson(GroundsRel)
  let projection = projectionFixture(overlay)

  let carrierRes = buildExternalReplayClaimCarrier(projection, grounds,
    overlay, pinnedProbe(), OverlayRel, overlay["specId"].getStr, UnitKey)
  doAssert carrierRes.isOk(), carrierRes.err
  let carrier = carrierRes.get()
  doAssert carrier.runResult.runOutcome.verdict == vrFail
  doAssert carrier.display{"schemaVersion"}.getStr ==
    bugVerdictDisplaySchemaVersion
  let units = carrier.display{"units"}
  doAssert units.kind == JArray and units.len == 1
  let unit = units[0]
  doAssert unit{"targetSymbol"}.getStr == UnitKey
  doAssert unit{"adoptedSpecRef"}{"specId"}.getStr == "SPEC-SERDE-AP-ENUM"
  doAssert unit{"adoptedSpecRef"}{"specRelPath"}.getStr == OverlayRel
  doAssert unit{"propositionVerdict"}.getStr == propositionDisprovedSpelling
  doAssert unit{"bugAttribution"}.getStr == bugSuspectedLabel
  doAssert unit{"requirementSourceStatus"}.getStr == "recordedDisclaiming"
  var hasUpstreamSpec = false
  for kind in unit{"uncertaintyKinds"}:
    if kind.kind == JString and kind.getStr == "upstream-spec":
      hasUpstreamSpec = true
  doAssert hasUpstreamSpec
  doAssert "software requirement" in unit{"ruleJudgment"}.getStr
  doAssert unit{"groundsRefs"}.len == 3
  doAssert unit{"displayInputDigest"}.getStr.len == 64

  let evidence = carrier.findingEvidence{UnitKey}
  doAssert evidence{"claimOutcome"}.getStr == "clDisproved"
  doAssert evidence{"rowStatus"}.getStr == "failed"
  doAssert evidence{"machineVerdict"}.getStr == "FAIL"
  doAssert evidence{"machineEstablished"}.getBool
  doAssert evidence{"quartetPayloadDigest"}.getStr.len == 64
  doAssert evidence{"subjectCommit"}.getStr == PinnedCommit
  doAssert evidence{"subjectBlob"}.getStr == PinnedBlob
  doAssert evidence{"counterExample"}.len == 10
  var hasInputBinding = false
  var hasHonestyNote = false
  for line in evidence{"counterExample"}:
    doAssert line.kind == JString
    if line.getStr == "input.rust_value=E::F(159.1f32)":
      hasInputBinding = true
    if "tests/test.rs:593-601" in line.getStr:
      hasHonestyNote = true
  doAssert hasInputBinding
  doAssert hasHonestyNote

  let statePath = getTempDir() / ("ax_serde_ap_enum_claim_state_" &
    $getCurrentProcessId() & ".json")
  defer:
    try:
      removeFile(statePath)
    except CatchableError:
      discard  # axiom:best-effort(test temp file cleanup — a leftover tmp file is harmless to the verdict)
  let persisted = renderPersist(statePath, carrier.runResult,
    %*{"summary": {"totalNodes": 1}}, %*{"scopeObservability": {}},
    carrier.display, carrier.findingEvidence)
  doAssert persisted.isOk(), persisted.error
  let stateDoc = parseJson(readFile(statePath))
  doAssert stateDoc{"display"}{"schemaVersion"}.getStr ==
    bugVerdictDisplaySchemaVersion
  doAssert stateDoc{"findingEvidence"}{UnitKey}{"machineEstablished"}.getBool

  let wrongProbe = BugVerdictSubjectIdentity(probeOk: true,
    commit: repeat("ab", 20), blob: PinnedBlob)
  let mismatch = buildExternalReplayClaimCarrier(projection, grounds, overlay,
    wrongProbe, OverlayRel, overlay["specId"].getStr, UnitKey)
  doAssert mismatch.isErr

  var stripped = grounds
  stripped["anomaly"] = newJObject()
  let incomplete = buildExternalReplayClaimCarrier(projection, stripped,
    overlay, pinnedProbe(), OverlayRel, overlay["specId"].getStr, UnitKey)
  doAssert incomplete.isErr

  echo "=== serde AP enum external replay claim state OK: DISPROVED / BUG_SUSPECTED ==="

main()