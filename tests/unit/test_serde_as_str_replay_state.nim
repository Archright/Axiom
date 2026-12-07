# External replay claim → prove state carrier (as_str, common envelope).
# The claim projection is already decided (clDisproved); the engine projects it
# into the existing display v3 + findingEvidence shapes. This test consumes the
# REAL as_str adoption overlay and grounds record and a synthetic projection
# carrying the common envelope schema and the overlay's own specification identity.

import std/[json, os, strutils]
import cli/axiom_engine
import cli/verdict_display
import core/trusted/specification_artifact
import core/types/results
import core/utils/repo_root
import verification/accounting/run_accounting

const
  OverlayRel = "config/claims/serde_as_str_ap.json"
  GroundsRel = "data/bug_attribution/SPEC-SERDE-AS-STR-AP.json"
  UnitKey = "serde_json::number::Number::as_str"
  PinnedCommit = "f51fa15a7015c7d02817a46d2db44c899a0016e8"
  PinnedTree = "a428bd2128316e398abdf3eec298a208833adf3c"
  PinnedBlob = "5cf1e7e46001fd46860c906d9c353d950632af742cbb7c154049ca22d3925073"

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
      "exactInput": "1E5"},
    "observation": {
      "json_number_literal": "1E5",
      "as_str": "1e+5",
      "expected": true, "observed": false,
      "body": "as_str=1e+5"},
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

  # The closed envelope set: the legacy target-named schema stays accepted; the
  # common schema is the only one new targets emit.
  doAssert externalReplayClaimSchema == "axiom.serde-isf64-replay-claim.v1"
  doAssert externalReplayClaimCommonSchema == "axiom.external-replay-claim.v1"
  doAssert externalReplayClaimSchemas.len == 2
  doAssert externalReplayClaimSchema in externalReplayClaimSchemas
  doAssert externalReplayClaimCommonSchema in externalReplayClaimSchemas

  let overlay = loadRepoJson(OverlayRel)
  let grounds = loadRepoJson(GroundsRel)
  let projection = projectionFixture(overlay)

  # Positive: the real record projects through ONE carrier assembly into the
  # display v3 unit + the fixed state-root findingEvidence shape.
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
  doAssert unit{"adoptedSpecRef"}{"specId"}.getStr == "SPEC-SERDE-AS-STR-AP"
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
    if line.getStr == "input.json_number_literal=1E5":
      hasInputBinding = true
    if "tests/test.rs:1072-1079" in line.getStr:
      hasHonestyNote = true
  doAssert hasInputBinding
  doAssert hasHonestyNote

  # The state write is the exported renderPersist path (same one the engine
  # uses): display and findingEvidence land at the document ROOT.
  let statePath = getTempDir() / ("ax_serde_as_str_claim_state_" &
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

  # Negative 1: the overlay pin is not the observed subject.
  let wrongProbe = BugVerdictSubjectIdentity(probeOk: true,
    commit: repeat("ab", 20), blob: PinnedBlob)
  let mismatch = buildExternalReplayClaimCarrier(projection, grounds, overlay,
    wrongProbe, OverlayRel, overlay["specId"].getStr, UnitKey)
  doAssert mismatch.isErr

  # Negative 2: grounds without the C-carried quartet never completes.
  var stripped = grounds
  stripped["anomaly"] = newJObject()
  let incomplete = buildExternalReplayClaimCarrier(projection, stripped,
    overlay, pinnedProbe(), OverlayRel, overlay["specId"].getStr, UnitKey)
  doAssert incomplete.isErr

  echo "=== serde as_str external replay claim state OK: DISPROVED / BUG_SUSPECTED ==="

main()
