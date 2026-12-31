import core/trusted/layer_declaration
axiomLayer "verification"
{.push raises: [].}

## Six-axis evidence accounting projection (issues #1750/#1753/#1745).
##
## PURE additive projection over the persisted prove-state facts:
##   execution        — not_started | running | passed | failed | unavailable
##   canonicalization — sealed | extraction_declined | not_applicable
##   replay           — not_run | counterexample_confirmed | mismatch | unavailable
##   proposition      — PROVED | DISPROVED | UNKNOWN
##   attribution      — grounds_confirmed | grounds_absent | suspect
##   reporting        — reportable | grounds_insufficient | target_mismatch
##
## The projection is EVIDENCE, never a verdict authority: it consumes
## `verdict` spellings from the persisted display/finding evidence (never
## writes a guarded outcome key) and it never upgrades a DISPROVED
## proposition to an upstream-reportable one without validated grounds
## (a replay-confirmed counterexample keeps proposition=DISPROVED even when
## grounds are absent; reporting stays grounds_insufficient).

import std/[algorithm, json, strutils, tables]
import verification/accounting/run_accounting

const evidenceAxesSchemaVersion* = "evidence-axes-v1"

const
  axExecutionNotStarted* = "not_started"
  axExecutionRunning* = "running"
  axExecutionPassed* = "passed"
  axExecutionFailed* = "failed"
  axExecutionUnavailable* = "unavailable"

  axCanonSealed* = "sealed"
  axCanonExtractionDeclined* = "extraction_declined"
  axCanonNotApplicable* = "not_applicable"

  axReplayNotRun* = "not_run"
  axReplayCounterexampleConfirmed* = "counterexample_confirmed"
  axReplayMismatch* = "mismatch"
  axReplayUnavailable* = "unavailable"

  axPropositionProved* = "PROVED"
  axPropositionDisproved* = "DISPROVED"
  axPropositionUnknown* = "UNKNOWN"

  axAttributionGroundsConfirmed* = "grounds_confirmed"
  axAttributionGroundsAbsent* = "grounds_absent"
  axAttributionSuspect* = "suspect"

  axReportingReportable* = "reportable"
  axReportingGroundsInsufficient* = "grounds_insufficient"
  axReportingTargetMismatch* = "target_mismatch"

func safeStr(node: JsonNode; key: string): string {.raises: [].} =
  if node.isNil or node.kind != JObject: return ""
  let v = node{key}
  if v.isNil or v.kind != JString: "" else: v.getStr()

func jsonSeqStrings(node: JsonNode): seq[string] {.raises: [].} =
  result = @[]
  if node.isNil or node.kind != JArray: return
  for item in node.elems:
    if item.kind == JString: result.add(item.getStr())

func replayAxisFromCounterexample(lines: seq[string]): string {.raises: [].} =
  ## Replay axis from the persisted counterexample lines: a replay-agreed
  ## observation is a confirmed counterexample; a disagreement/mismatch keeps
  ## mismatch; explicit unavailable keeps unavailable; absent lines = not_run.
  var sawReplay = false
  for line in lines:
    if line.startsWith("replay.verdict="):
      sawReplay = true
      let v = line["replay.verdict=".len .. ^1].strip
      if v == "rvAgree":
        return axReplayCounterexampleConfirmed
      elif v == "rvDisagree" or v == "rvMismatch":
        return axReplayMismatch
      elif v == "rvUnavailable":
        return axReplayUnavailable
  if sawReplay:
    return axReplayUnavailable
  axReplayNotRun

func replayInFindingEvidence(ev: JsonNode): string {.raises: [].} =
  if ev.isNil or ev.kind != JObject: return axReplayNotRun
  replayAxisFromCounterexample(jsonSeqStrings(ev{"counterExample"}))

func rowHasSolverUnsat(row: JsonNode): bool {.raises: [].} =
  let logText = safeStr(row, "evidenceLogJson")
  if logText.len == 0 or logText[0] != '{': return false
  var parsed: JsonNode = nil
  try:
    {.cast(noSideEffect).}:
      parsed = parseJson(logText)
  except CatchableError:
    return false
  if parsed.isNil or parsed.kind != JObject: return false
  safeStr(parsed, "solverStatus") == "unsat"

func executionAxis(row: JsonNode; accountingRow: JsonNode): string {.raises: [].} =
  if row.isNil or row.kind != JObject:
    # Fall back to the accounting evidence axis when no node row exists.
    if not accountingRow.isNil and accountingRow.kind == JObject:
      if safeStr(accountingRow, "executionEvidence") == "ATTEMPTED":
        return axExecutionRunning
    return axExecutionNotStarted
  let status = safeStr(row, "status")
  case status
  of "verified", "inductive_valid", "vacuous_contradiction":
    axExecutionPassed
  of "failed", "timeout":
    axExecutionFailed
  of "not_verifiable":
    if rowHasSolverUnsat(row): axExecutionPassed else: axExecutionUnavailable
  of "pre_sieved", "blocked", "skipped_by_theory", "no_obligation":
    axExecutionNotStarted
  else:
    axExecutionUnavailable

func canonicalizationAxis(unitEvidence, displayUnit, finding: JsonNode): string {.raises: [].} =
  ## sealed: the unit carries the canonical verification decision/canonical
  ## evidence. extraction_declined: a claim outcome was recorded but no
  ## canonical seal exists (e.g. a constructed-only template subject whose
  ## body extraction declined). not_applicable otherwise (e.g. a replay
  ## counterexample lane that needs no extraction seal).
  if not unitEvidence.isNil and unitEvidence.kind == JObject:
    if safeStr(unitEvidence, "verificationDecision").len > 0 or
        (not unitEvidence{"canonicalEvidence"}.isNil):
      return axCanonSealed
    if safeStr(unitEvidence, "claimOutcome").len > 0:
      return axCanonExtractionDeclined
  let claimOutcome =
    if not finding.isNil: safeStr(finding, "claimOutcome") else: ""
  if claimOutcome.len > 0:
    if claimOutcome == "clProved":
      return axCanonExtractionDeclined
    return axCanonNotApplicable
  if not displayUnit.isNil and displayUnit.kind == JObject:
    if safeStr(displayUnit, "propositionVerdict") == "DISPROVED":
      return axCanonNotApplicable
  axCanonNotApplicable

func propositionAxis(execution, canonicalization, replay: string;
    unitEvidence, finding, displayUnit: JsonNode): string {.raises: [].} =
  ## Replay-confirmed counterexample => DISPROVED regardless of grounds.
  ## A positive carrier-obligation pass (clProved / positive conformance)
  ## => PROVED even when the canonical seal is missing (canonicalization is
  ## recorded separately). Otherwise UNKNOWN.
  if replay == axReplayCounterexampleConfirmed:
    return axPropositionDisproved
  var claimOutcome = ""
  if not unitEvidence.isNil and unitEvidence.kind == JObject:
    claimOutcome = safeStr(unitEvidence, "claimOutcome")
  if claimOutcome.len == 0 and not finding.isNil and finding.kind == JObject:
    claimOutcome = safeStr(finding, "claimOutcome")
  if claimOutcome == "clProved" and execution == axExecutionPassed:
    return axPropositionProved
  if not displayUnit.isNil and displayUnit.kind == JObject:
    let pv = safeStr(displayUnit, "propositionVerdict")
    if pv == "DISPROVED": return axPropositionDisproved
    if pv == "NOT_DISPROVED" and execution == axExecutionPassed:
      return axPropositionProved
  axPropositionUnknown

func attributionAxis(displayUnit: JsonNode): string {.raises: [].} =
  # Grounds attribution consumes the display attribution label (a projection
  # of validated grounds + ownership); absent/unrecognized => grounds_absent.
  if not displayUnit.isNil and displayUnit.kind == JObject:
    let attr = safeStr(displayUnit, "bugAttribution")
    if attr == "BUG_FOUND": return axAttributionGroundsConfirmed
    if attr == "BUG_SUSPECTED": return axAttributionSuspect
  axAttributionGroundsAbsent

func reportingAxis(proposition, attribution: string): string {.raises: [].} =
  ## Reportable iff the proposition is DISPROVED AND grounds disposition is
  ## confirmed/suspect. A disproof without grounds is grounds_insufficient;
  ## any non-DISPROVED proposition is target_mismatch (no upstream report).
  if proposition != axPropositionDisproved:
    return axReportingTargetMismatch
  if attribution == axAttributionGroundsConfirmed or
      attribution == axAttributionSuspect:
    return axReportingReportable
  axReportingGroundsInsufficient

func unitAxesJson(unitId, execution, canonicalization, replay, proposition,
    attribution, reporting: string): JsonNode {.raises: [].} =
  %*{
    "unitId": unitId,
    "execution": execution,
    "canonicalization": canonicalization,
    "replay": replay,
    "proposition": proposition,
    "attribution": attribution,
    "reporting": reporting
  }

proc projectEvidenceAxes*(stateJson: JsonNode): JsonNode {.raises: [].} =
  ## Project the six-axis evidence view for every unit in the persisted state.
  ## Deterministic: units sorted by unitId. Never fabricates a verdict or a
  ## seal; a missing fact reads as its bottom axis value.
  var unitIds: seq[string] = @[]
  var seen = initTable[string, bool]()
  proc addId(id: string) =
    if id.len > 0 and not seen.hasKey(id):
      seen[id] = true
      unitIds.add(id)
  if stateJson.isNil or stateJson.kind != JObject:
    return %*{"schemaVersion": evidenceAxesSchemaVersion, "units": newJArray()}
  let display = stateJson{"display"}
  if not display.isNil and display.kind == JObject:
    let units = display{"units"}
    if not units.isNil and units.kind == JArray:
      for u in units.elems:
        if not u.isNil and u.kind == JObject:
          addId(safeStr(u, "targetSymbol"))
  let finding = stateJson{"findingEvidence"}
  if not finding.isNil and finding.kind == JObject:
    for k in finding.keys: addId(k)
  let unitEv = stateJson{"unitEvidenceRefs"}
  if not unitEv.isNil and unitEv.kind == JObject:
    for k in unitEv.keys: addId(k)
  let accounting = stateJson{"runAccounting"}
  if not accounting.isNil and accounting.kind == JObject:
    let units = accounting{"units"}
    if not units.isNil and units.kind == JArray:
      for u in units.elems:
        if not u.isNil and u.kind == JObject:
          addId(safeStr(u, "unitId"))
  unitIds.sort()

  # Index rows.
  var acctByUnit = initTable[string, JsonNode]()
  if not accounting.isNil and accounting.kind == JObject:
    let units = accounting{"units"}
    if not units.isNil and units.kind == JArray:
      for u in units.elems:
        if not u.isNil and u.kind == JObject:
          acctByUnit[safeStr(u, "unitId")] = u
  var rowByUnit = initTable[string, JsonNode]()
  let rows = stateJson{"nodeReports"}
  if not rows.isNil and rows.kind == JArray:
    for r in rows.elems:
      if not r.isNil and r.kind == JObject:
        let id = safeStr(r, "nodeId")
        if id.len > 0 and not rowByUnit.hasKey(id):
          rowByUnit[id] = r
  # Also consider observedRows in executionEvidence when nodeReports absent.
  if rowByUnit.len == 0:
    let ev = stateJson{"executionEvidence"}{"observedRows"}
    if not ev.isNil and ev.kind == JArray:
      for r in ev.elems:
        if not r.isNil and r.kind == JObject:
          let id = safeStr(r, "nodeId")
          if id.len > 0 and not rowByUnit.hasKey(id):
            rowByUnit[id] = r
  var displayByUnit = initTable[string, JsonNode]()
  if not display.isNil and display.kind == JObject:
    let units = display{"units"}
    if not units.isNil and units.kind == JArray:
      for u in units.elems:
        if not u.isNil and u.kind == JObject:
          displayByUnit[safeStr(u, "targetSymbol")] = u

  var outUnits = newJArray()
  for uid in unitIds:
    let acctRow = acctByUnit.getOrDefault(uid)
    let row = rowByUnit.getOrDefault(uid)
    let du = displayByUnit.getOrDefault(uid)
    let f = if not finding.isNil and finding.kind == JObject: finding{uid} else: nil
    let ue = if not unitEv.isNil and unitEv.kind == JObject: unitEv{uid} else: nil
    let execution = executionAxis(row, acctRow)
    let replay = replayInFindingEvidence(f)
    let canonicalization = canonicalizationAxis(ue, du, f)
    let proposition = propositionAxis(execution, canonicalization, replay,
      ue, f, du)
    let attribution = attributionAxis(du)
    let reporting = reportingAxis(proposition, attribution)
    outUnits.add(unitAxesJson(uid, execution, canonicalization, replay,
      proposition, attribution, reporting))
  result = %*{
    "schemaVersion": evidenceAxesSchemaVersion,
    "units": outUnits
  }

{.pop.}
