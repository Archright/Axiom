import core/trusted/layer_declaration
axiomLayer "presentation"
{.push raises: [CatchableError].}
# axiomIoBoundary

## `ax report --upstream` — upstream GitHub issue reporter (trusted executor).
##
## Contract: docs/spec/upstream_reporting_contract.md — the receipt SSOT, the
## report status machine (READY / SUBMITTED / DUPLICATE / BLOCKED / FAILED /
## RECONCILIATION_REQUIRED), the v2 identity model (§4: findingKey over the
## resolved repository + subject + proposition; evidenceDigest over the
## evidence; legacyFingerprints recording the v1 reportFingerprint values),
## the findingEvidence consumption (the engine-produced canonical evidence
## block), the §6 v1 legacy-receipt migration, the §8 error table (429
## included), and the fail-closed input rules are defined there; this module
## is the implementation.
##
## Shape:
##   - PURE parts (`func {.raises: [].}`): state/display parsing (fail-closed),
##     findingEvidence parsing + counterexample normalization, findingKey /
##     evidenceDigest / legacy-v1-fingerprint composition, receipt projection,
##     gh-outcome classification, issue title/body composition, spec-overlay
##     fact extraction. No network, no clock, no filesystem.
##   - IO parts (proc, axiomEffect): the `gh` subprocess adapter (the ONE
##     credential boundary — GitHub credentials are used ONLY through the
##     native `gh` client, AGENTS.md §2.4; no token files, no env scanning),
##     the single-writer ledger data/upstream_reports/<findingKey>.json
##     (atomic tmp+rename), and the phase orchestrator.
##   - The gh boundary is an INJECTED adapter (`GhAdapter`): production wires
##     `liveGhAdapter` (one-shot execCmdEx, poUsePath, fail-closed on
##     non-zero/empty — the tools/merge_ruleset_drift_monitor.nim pattern),
##     tests inject a scripted mock. No network in tests.

import std/[algorithm, base64, json, options, os, osproc, strutils, times]
import cli/cli_types
import cli/cli_outcome
import core/axiom_pragmas
import core/crypto/hash_kernel
import core/parsers/safe_parsers
import core/results
import core/trusted/stdlib_shield
from core/pure/json_parse import pureParseJson
import core/utils/decision_algebra
import core/utils/repo_root
import verification/report_engine
export report_engine.bugVerdictDisplaySchemaVersionV3
export report_engine.upstreamReceiptSchemaVersionV1
export report_engine.upstreamReceiptSchemaVersion
export report_engine.upstreamResultSchemaVersion
export report_engine.upstreamReportabilitySchemaVersion
export report_engine.groundsDirRelative
export report_engine.ledgerDirRelative
export report_engine.defaultIssueSections
export report_engine.blocked403, report_engine.blocked403RateLimited
export report_engine.blocked429, report_engine.blocked404, report_engine.blocked410
export report_engine.blockedGhAuth, report_engine.blockedDupCheck
export report_engine.blockedRepoResolution
export report_engine.blockedEvidenceMissing, report_engine.blockedEvidenceEmpty
export report_engine.blockedLegacyAmbiguous
export report_engine.failedConfirmed, report_engine.failedRemoteUnverifiable
export report_engine.failedReadyPersist, report_engine.failedLegacyPersist
export report_engine.reconciliationLedgerUnverifiable
export report_engine.UpstreamReportStatus, report_engine.GhOutcomeKind
export report_engine.GhResult, report_engine.GhAdapter, report_engine.Clock
export report_engine.UpstreamAttempt, report_engine.UpstreamReceipt
export report_engine.FindingEvidence, report_engine.FindingIdentity
export report_engine.ReportableUnit, report_engine.OverlayFacts
export report_engine.UpstreamRunConfig, report_engine.UpstreamUnitOutcome
export report_engine.UpstreamCliFlags
export report_engine.UnitReportability, report_engine.ReportabilityExplanation
export report_engine.explainDisplayReportability
export report_engine.unitReportabilityToJson
export report_engine.reportabilityExplanationToJson
export report_engine.buildNoReportableFindingError
export report_engine.shellQuote, report_engine.excerptOf, report_engine.allIn
export report_engine.jsonSeqOfStrings, report_engine.extractOwnerRepo
export report_engine.safeSpecRelPath, report_engine.extractInputBindings
export report_engine.normalizeEvidenceCounterexample
export report_engine.bindingKey, report_engine.bindingValue
export report_engine.isReportableUnit, report_engine.parseFindingEvidence
export report_engine.parseReportableUnit, report_engine.selectDisplayBlock
export report_engine.selectReportableUnits, report_engine.clauseCallName
export report_engine.clauseVarName, report_engine.evalLinearRhs
export report_engine.evalClauseValue, report_engine.pinnedByte
export report_engine.defectLawClause
export report_engine.canonicalSpecIrDigest
export report_engine.receiptToJson, report_engine.receiptFromJson
export report_engine.liveGhAdapter, report_engine.systemClock
export report_engine.loadSpecOverlay, report_engine.loadReceipt
export report_engine.saveReceiptAtomic, report_engine.loadLegacyReceipts

# ---------------------------------------------------------------------------
# Contract constants
# ---------------------------------------------------------------------------

const
  blocked403RateLimitedDetail* = "blocked: http 403 — rate limited (transient " &
    "restriction; condition change: rate-limit window reset; retry only as a " &
    "new user-directed submission attempt; no auto-retry)"
  blocked429Detail* = "blocked: http 429 — rate limited (transient restriction; " &
    "condition change: rate-limit window reset; retry only as a new " &
    "user-directed submission attempt; no auto-retry)"

# ---------------------------------------------------------------------------
# Pure: small string/JSON helpers
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Pure: repository descriptor -> owner/repo
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Pure: counterexample normalization (findingEvidence consumption)
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Pure: state / display parsing (fail-closed)
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Pure: overlay facts + clause algebra (the law content stays overlay DATA)
# ---------------------------------------------------------------------------

func extractOverlayFacts*(overlay: JsonNode; unit: ReportableUnit): OverlayFacts {.raises: [].} =
  var facts = OverlayFacts()
  let subject = overlay{"subject"}
  facts.requestedRepository = extractOwnerRepo(subject{"repository"}.getStr(""))
  facts.commit = subject{"commit"}.getStr("")
  facts.blobSha256 = subject{"blobSha256"}.getStr("")
  facts.clauses = jsonSeqOfStrings(overlay{"canonicalSpecIR"})
  let overlaySpecId = overlay{"specId"}.getStr("")
  facts.specId = if overlaySpecId.len > 0: overlaySpecId else: unit.specId
  facts.ruleId = overlay{"ruleId"}.getStr("")
  facts.ruleVersion = overlay{"ruleVersion"}.getStr("")
  let overlayModule = subject{"module"}.getStr("")
  let sepIdx = unit.targetSymbol.rfind("::")
  if sepIdx > 0:
    if overlayModule.len > 0:
      facts.moduleName = overlayModule
    else:
      facts.moduleName = unit.targetSymbol[0 ..< sepIdx]
    facts.symbol = unit.targetSymbol[sepIdx + 2 ..< unit.targetSymbol.len]
  else:
    facts.moduleName = overlayModule
    facts.symbol = unit.targetSymbol
  let carriers = overlay{"carriers"}
  if not carriers.isNil and carriers.kind == JArray:
    for c in carriers.items:
      let name = c{"name"}.getStr("")
      if name.len == 0:
        continue
      facts.carrierNames.add(name)
      let groundingSym = c{"groundingSymbol"}.getStr("")
      if c{"kind"}.getStr("") == "defect" and facts.defectCarrier.len == 0 and
          (groundingSym.len == 0 or groundingSym == facts.symbol):
        facts.defectCarrier = name
        for clause in facts.clauses:
          if clauseCallName(clause) == name:
            facts.actualClause = clause
            break
  var pinnedB = ""
  if facts.defectCarrier.len > 0 and not carriers.isNil and carriers.kind == JArray:
    for c in carriers.items:
      if c{"name"}.getStr("") == facts.defectCarrier:
        pinnedB = pinnedByte(c{"grounding"}.getStr(""))
        break
  facts.lawClause = defectLawClause(facts.clauses, facts.carrierNames, pinnedB)
  facts

# ---------------------------------------------------------------------------
# Pure: identity — findingKey, evidenceDigest, legacy v1 fingerprint
# ---------------------------------------------------------------------------

func composeFindingKey*(resolvedRepository, targetSymbol: string;
    specId, ruleId, ruleVersion, specIrDigest: string): string {.raises: [].} =
  ## The v2 finding identity (contract §4): canonical JSON (sorted keys at
  ## every level — decision_algebra.canonicalSha256) over the RESOLVED
  ## repository, the subject, and the adopted proposition identity. The
  ## counterexample is evidence, not identity — it never enters this
  ## projection — and timestamps, run IDs, paths, claim/evidence IDs, commit
  ## and blob SHAs are structurally excluded. One defect -> one findingKey
  ## across runs and evidence reinforcement.
  canonicalSha256(%*{
    "repository": resolvedRepository,
    "subject": targetSymbol,
    "proposition": {
      "specId": specId,
      "ruleId": ruleId,
      "ruleVersion": ruleVersion,
      "canonicalSpecIRDigest": specIrDigest}})

func composeEvidenceDigest*(claimOutcome, machineVerdict, rowStatus,
    quartetPayloadDigest: string; machineEstablished: bool;
    normalized: seq[string]; subjectCommit, subjectBlob: string): string {.
    raises: [].} =
  ## The evidence integrity projection (contract §4): canonical JSON over the
  ## engine-observed evidence plus the normalized counterexample and the
  ## subject pin. Reinforcing evidence moves THIS digest; the findingKey
  ## above stays invariant.
  canonicalSha256(%*{
    "claimOutcome": claimOutcome,
    "machineVerdict": machineVerdict,
    "rowStatus": rowStatus,
    "quartetPayloadDigest": quartetPayloadDigest,
    "machineEstablished": machineEstablished,
    "counterexample": normalized,
    "subjectCommit": subjectCommit,
    "subjectBlob": subjectBlob})

func composeReportFingerprint*(resolvedRepository, targetSymbol: string;
    specId, ruleId, ruleVersion, specIrDigest: string;
    normalized: seq[string]): string {.raises: [].} =
  ## The v1 report fingerprint expression (contract §4 legacyFingerprints:
  ## the findingKey identity plus the counterexample member) — RETAINED only
  ## as the legacy identity definition: the §6 migration recomputes it when a
  ## legacy receipt carries no reportFingerprint field. The ledger identity
  ## is composeFindingKey; no live reporting path keys on this value.
  canonicalSha256(%*{
    "repository": resolvedRepository,
    "subject": targetSymbol,
    "proposition": {
      "specId": specId,
      "ruleId": ruleId,
      "ruleVersion": ruleVersion,
      "canonicalSpecIRDigest": specIrDigest},
    "counterexample": normalized})

func legacySubjectIdentity*(r: UpstreamReceipt): string {.raises: [].} =
  ## A receipt's subject identity reconstructed in the findingKey `subject`
  ## spelling (`module::symbol`; bare symbol when the module is absent).
  if r.module.len > 0 and r.symbol.len > 0:
    r.module & "::" & r.symbol
  else:
    r.symbol

func legacyReceiptMatchesIdentity*(r: UpstreamReceipt; resolvedRepository,
    targetSymbol, specId, ruleId, ruleVersion, specIrDigest: string): bool {.
    raises: [].} =
  ## §6: the legacy lookup's identity triple — resolved repository, subject,
  ## and proposition (specId/ruleId/ruleVersion/canonicalSpecIRDigest) in
  ## canonical (exact) equality. v1 receipts only: a v2-schema receipt keyed
  ## under a legacy filename would contradict its own findingKey-named file.
  r.schemaVersion == upstreamReceiptSchemaVersionV1 and
    r.resolvedRepository == resolvedRepository and
    legacySubjectIdentity(r) == targetSymbol and
    r.specId == specId and
    r.ruleId == ruleId and
    r.ruleVersion == ruleVersion and
    r.canonicalSpecIrDigest == specIrDigest

func mergeLegacyFingerprints*(existing, additional: seq[string]): seq[string] {.
    raises: [].} =
  ## Sorted, deduped union — deterministic across runs regardless of
  ## directory-scan order (§0.2 determinism).
  result = existing
  for fp in additional:
    if fp.len > 0 and fp notin result:
      result.add(fp)
  result.sort(cmp)

func legacyReceiptFingerprints*(legacy: UpstreamReceipt; resolvedRepository,
    targetSymbol, specId, ruleId, ruleVersion, specIrDigest: string): seq[string] {.
    raises: [].} =
  ## The v1 fingerprint(s) a matched legacy receipt carries: the parsed
  ## reportFingerprint field (mapped at v1 parse time), with a deterministic
  ## recomputation as the fallback for a receipt missing the field.
  if legacy.legacyFingerprints.len > 0:
    return legacy.legacyFingerprints
  @[composeReportFingerprint(resolvedRepository, legacySubjectIdentity(legacy),
    specId, ruleId, ruleVersion, specIrDigest, legacy.normalized)]

func identityAnchors*(findingKeyVal: string; legacyFingerprints: seq[string]):
    seq[string] {.raises: [].} =
  ## The remote identity anchors of one finding: the findingKey first, then
  ## every legacy v1 fingerprint — pre-v2 issues embed the
  ## `reportFingerprint:` line, so dedup must search those values too.
  if findingKeyVal.len > 0:
    result.add(findingKeyVal)
  for fp in legacyFingerprints:
    if fp.len > 0 and fp != findingKeyVal and fp notin result:
      result.add(fp)

func bodyCarriesIdentity*(body: string; anchors: seq[string]): bool {.raises: [].} =
  ## True when the issue body embeds ANY of the finding's identity anchors —
  ## the confirmation that a remote hit is OUR finding (findingKey for v2
  ## bodies, the v1 reportFingerprint line for pre-v2 bodies).
  for anchor in anchors:
    if body.contains(anchor):
      return true
  false

# ---------------------------------------------------------------------------
# Pure: gh outcome classification + URL parsing
# ---------------------------------------------------------------------------

func looksLikeTimeout*(output: string): bool {.raises: [].} =
  let low = output.toLowerAscii()
  low.contains("timed out") or low.contains("timeout") or
    low.contains("context deadline") or low.contains("client.timeout")

func classifyGhOutcome*(exitCode: int; output: string): GhOutcomeKind {.raises: [].} =
  ## The gh failure table: 127 -> missing binary; HTTP 401 -> auth;
  ## 403/404/410/429 -> the contract's blocked reasons; any other 4xx ->
  ## rejected (confirmed non-creation); 5xx / timeout / anything else
  ## ambiguous -> creation state unknown (never read as confirmed
  ## non-creation).
  if exitCode == 0:
    return gokOk
  if exitCode == 127:
    return gokGhMissing
  let low = output.toLowerAscii()
  if low.contains("http 401"):
    return gokAuth
  if low.contains("http 403"):
    return gokHttp403
  if low.contains("http 404"):
    return gokHttp404
  if low.contains("http 410"):
    return gokHttp410
  if low.contains("http 429"):
    ## §8: 429 = rate limited (primary/secondary) — classified BEFORE the
    ## generic "http 4" rejection catch: the status code is itself the
    ## throttle signal, so it is a transient restriction even without
    ## rate-limit tokens in the output, never confirmed non-creation.
    return gokHttp429
  if low.contains("http 4"):
    return gokRejected
  if low.contains("http 5"):
    return gokAmbiguous
  if looksLikeTimeout(low):
    return gokTimeout
  gokAmbiguous

func ghOutputIndicatesRateLimit*(output: string): bool {.raises: [].} =
  ## The rate-limit indicators in gh output, case-insensitive: "rate limit"
  ## (also covering the "secondary rate limit" / "api rate limit" spellings
  ## it is a substring of), "too many requests", "retry after". GitHub's
  ## official REST docs state a primary/secondary rate limit answers 403 or
  ## 429 (docs.github.com/en/rest/using-the-rest-api/
  ## rate-limits-for-the-rest-api), so a 403 carrying these tokens is a
  ## rate-limit restriction — recorded honestly, never as a permission denial.
  let low = output.toLowerAscii()
  low.contains("rate limit") or low.contains("too many requests") or
    low.contains("retry after")

func blockedReasonFor*(kind: GhOutcomeKind; output = ""): string {.raises: [].} =
  ## The contract's blocked reason for a classified gh outcome. `output`
  ## (the merged gh stdout+stderr) sharpens 403 honesty: with rate-limit
  ## tokens it records the rate-limit restriction; without them (or with
  ## no output) it stays the permission/creation-restriction reason. A 429
  ## is always the rate-limit restriction (§8) — tokens in the output are
  ## not required.
  # case-converted: kind
  result = if kind == gokOk: ""
  elif kind in {gokGhMissing, gokAuth}: blockedGhAuth
  elif kind == gokHttp403:
    (if ghOutputIndicatesRateLimit(output): blocked403RateLimited else: blocked403)
  elif kind == gokHttp404: blocked404
  elif kind == gokHttp410: blocked410
  elif kind == gokHttp429: blocked429
  elif kind == gokRejected: failedConfirmed
  else: ""

func extractIssueUrl*(output: string): tuple[number: int; url: string] {.raises: [].} =
  ## The created-issue URL gh prints to stdout:
  ## https://github.com/<owner>/<repo>/issues/<N>.
  result = (0, "")
  const marker = "/issues/"
  var idx = 0
  while true:
    let m = output.find(marker, idx)
    if m < 0:
      return
    let start = output.rfind("http", 0, m)
    if start < 0:
      idx = m + marker.len
      continue
    var stop = m + marker.len
    while stop < output.len and output[stop] in {'0'..'9'}:
      inc stop
    if stop == m + marker.len:
      idx = m + marker.len
      continue
    let numStr = output[m + marker.len ..< stop]
    let n = safeParseInt(numStr)
    if n.isOk():
      result = (n.get(), output[start ..< stop])
    else:
      result = (0, "")
    return

func issueNumberFromUrl*(url: string): int {.raises: [].} =
  extractIssueUrl(url).number

func parseIssueView*(output: string): Result[tuple[number: int; url: string;
    state: string; body: string; createdAt: string], string] {.raises: [].} =
  ## `gh issue view --json number,url,state[,body],createdAt` payload. The
  ## createdAt timestamp is the §6 backfill source for a migrated legacy
  ## receipt's submittedAt (GitHub is the authority for that instant).
  try:
    let n = pureParseJson(output)
    if n.isNil or n.kind != JObject:
      return err("issue view payload is not a JSON object")
    ok((n{"number"}.getInt(0), n{"url"}.getStr(""),
        n{"state"}.getStr(""), n{"body"}.getStr(""),
        n{"createdAt"}.getStr("")))
  except CatchableError as e:
    err("unparsable issue view payload: " & e.msg)

func parseIssueRefList*(output: string): Result[seq[tuple[number: int; url: string]], string] {.raises: [].} =
  ## `gh search issues --json number,url` / `gh issue list --json number,url,state`
  ## payload (a JSON array of issue references).
  try:
    let n = pureParseJson(output)
    if n.isNil or n.kind != JArray:
      return err("issue list payload is not a JSON array")
    var refs: seq[tuple[number: int; url: string]] = @[]
    for it in n.items:
      refs.add((it{"number"}.getInt(0), it{"url"}.getStr("")))
    ok(refs)
  except CatchableError as e:
    err("unparsable issue list payload: " & e.msg)

func decodeGhContentsJson*(output: string): Result[string, string] {.raises: [].} =
  ## `gh api repos/<r>/contents/<path>` payload (base64 content) -> file bytes.
  try:
    let n = pureParseJson(output)
    if n.isNil or n.kind != JObject:
      return err("contents payload is not a JSON object")
    if n{"encoding"}.getStr("") != "base64":
      return err("unsupported contents encoding: " & n{"encoding"}.getStr(""))
    let content = n{"content"}.getStr("").replace("\n", "").replace("\r", "")
    if content.len == 0:
      return err("empty contents payload")
    ok(decode(content))
  except CatchableError as e:
    err("unparsable contents payload: " & e.msg)

func extractTemplateSections*(body: string): seq[string] {.raises: [].} =
  ## "## <header>" lines, in document order — the target repo's bug-report
  ## structure the composed body mirrors.
  for line in body.splitLines():
    let t = line.strip()
    if t.startsWith("## ") and t.len > 3:
      result.add(t[3 ..< t.len].strip())

# ---------------------------------------------------------------------------
# Pure: issue title/body composition
# ---------------------------------------------------------------------------

func deriveReproSnippet*(facts: OverlayFacts; normalized: seq[string]): seq[string] {.raises: [].} =
  ## The "To reproduce" snippet. The committed bytesview overlay family gets a
  ## concrete runnable snippet whose numbers are projected from the overlay's
  ## own clauses at the recorded binding; every other subject gets a
  ## self-contained replay block quoting the overlay data verbatim. No
  ## proposition content is hardcoded — the law/model clauses stay DATA.
  let binding = if normalized.len > 0: normalized[0] else: ""
  let varName = clauseVarName(facts.actualClause)
  var eVal = none(int)
  if varName.len > 0 and binding.len > 0 and bindingKey(binding) == varName:
    let pv = strictParseInt(bindingValue(binding))
    if pv.isOk():
      eVal = some(pv.get())
  if facts.moduleName.endsWith("bytesview.nim") and eVal.isSome:
    let e = $eVal.get()
    let observed =
      if facts.actualClause.len > 0:
        evalClauseValue(facts.actualClause, varName, eVal.get())
      else:
        none(int)
    let expected =
      if facts.lawClause.len > 0:
        evalClauseValue(facts.lawClause, varName, eVal.get())
      else:
        none(int)
    var lines: seq[string] = @[]
    lines.add("```nim")
    lines.add("import " & facts.moduleName.replace(".nim", ""))
    lines.add("")
    lines.add("let bv = BytesView.init(@[byte 1, 2, 3, 4, 5, 6])")
    lines.add("let sliced = bv.toOpenArray(1, " & e & ")  # view-relative slice, e = " & e)
    lines.add("echo sliced.len")
    if observed.isSome and expected.isSome:
      lines.add("# observed: " & $observed.get() & "  expected: " & $expected.get() &
        " (inclusive view-relative slice convention)")
    lines.add("```")
    return lines
  var lines: seq[string] = @[]
  lines.add("```")
  lines.add("pinned replay of the recorded counterexample:")
  lines.add("  module: " & facts.moduleName & " :: " & facts.symbol)
  if facts.commit.len > 0:
    lines.add("  commit: " & facts.commit)
  if binding.len > 0:
    lines.add("  binding: " & binding)
  if facts.actualClause.len > 0:
    lines.add("  observed model: " & facts.actualClause)
  if facts.lawClause.len > 0:
    lines.add("  adopted law: " & facts.lawClause)
  lines.add("```")
  lines

func composeIssueTitle*(facts: OverlayFacts; normalized: seq[string]): string {.raises: [].} =
  ## Concise deterministic title. When the overlay's law/model clauses are
  ## evaluable at the recorded binding, the observed-vs-expected numbers are
  ## projected from overlay DATA.
  let binding = if normalized.len > 0: normalized[0] else: ""
  let varName = clauseVarName(facts.actualClause)
  var title = ""
  if varName.len > 0 and binding.len > 0 and bindingKey(binding) == varName:
    var eVal = none(int)
    let pv = strictParseInt(bindingValue(binding))
    if pv.isOk():
      eVal = some(pv.get())
    if eVal.isSome and facts.actualClause.len > 0 and facts.lawClause.len > 0:
      let observed = evalClauseValue(facts.actualClause, varName, eVal.get())
      let expected = evalClauseValue(facts.lawClause, varName, eVal.get())
      if observed.isSome and expected.isSome:
        title = facts.symbol & ": observed " & $observed.get() &
          " where the adopted law expects " & $expected.get() &
          " at " & binding & " (" & facts.ruleId & ")"
  if title.len == 0:
    let bindings = normalized.join(", ")
    title = facts.symbol & ": adopted proposition violated" &
      (if bindings.len > 0: " under binding " & bindings else: "") &
      " (" & facts.ruleId & ")"
  if title.len > 140:
    title = title[0 ..< 137] & "..."
  title

func composeIssueBody*(facts: OverlayFacts; unit: ReportableUnit;
    requestedRepository, resolvedRepository: string; identity: FindingIdentity;
    sections: seq[string]): string {.raises: [].} =
  ## The self-contained issue body: the target repo's bug-report structure
  ## (mirrored from its template when present), the violated proposition
  ## stated plainly, an EXPLICIT requirement basis (the INFERRED disclaimer
  ## for BUG_SUSPECTED — never a claimed project promise), uncertainty, and
  ## the machine-searchable identity lines — findingKey (§9 anchor),
  ## evidenceDigest, and the legacy v1 fingerprints when present (pre-v2
  ## dedup searches those values). No Axiom engine/certificate internals
  ## (display digests, machine-state spellings, grounds validation prose)
  ## ever enter the body.
  var b = ""
  for section in sections:
    let key = section.toLowerAscii()
    if key in ["problem", "description"]:
      b.add("## " & section & "\n\n")
      b.add("Subject: `" & facts.moduleName & "::" & facts.symbol & "`\n")
      b.add("Repository: " & resolvedRepository)
      if requestedRepository.len > 0 and requestedRepository != resolvedRepository:
        b.add(" (requested as " & requestedRepository & " — canonical after redirect)")
      b.add("\n")
      if facts.commit.len > 0:
        b.add("Commit: " & facts.commit & "\n")
      if facts.moduleName.len > 0 and facts.blobSha256.len > 0:
        b.add("Module: " & facts.moduleName & " (sha256: " & facts.blobSha256 & ")\n")
      b.add("Adopted proposition (spec " & facts.specId & ", rule " & facts.ruleId & "):\n")
      if facts.actualClause.len > 0:
        b.add("- observed model: `" & facts.actualClause & "`\n")
      if facts.lawClause.len > 0:
        b.add("- adopted law: `" & facts.lawClause & "`\n")
      if unit.normalized.len > 0:
        b.add("- recorded binding: " & unit.normalized.join(", ") & "\n")
      b.add("\n")
    elif key == "impact":
      b.add("## " & section & "\n\n")
      b.add("Behavior at the recorded binding differs from the adopted law " &
        "without any error signal; callers relying on the law's convention " &
        "receive a wrong result silently.\n\n")
    elif key in ["to reproduce", "steps to reproduce", "reproduction steps"]:
      b.add("## " & section & "\n\n")
      for line in deriveReproSnippet(facts, unit.normalized):
        b.add(line & "\n")
      b.add("\n")
    elif key in ["expected behavior", "expected"]:
      b.add("## " & section & "\n\n")
      if facts.lawClause.len > 0:
        b.add("Under the adopted law `" & facts.lawClause & "` the expected " &
          "result at the recorded binding is fixed by the law; the observed " &
          "model deviates (see " & sections[0] & ").\n\n")
      else:
        b.add("The adopted proposition (spec " & facts.specId & ") is " &
          "violated at the recorded binding.\n\n")
    else:
      b.add("## " & section & "\n\n")
      b.add("Adopted proposition (spec " & facts.specId & ", rule " &
        facts.ruleId & ") violated at the recorded binding.\n\n")
  b.add("## Requirement basis\n\n")
  if unit.bugAttribution == "BUG_SUSPECTED":
    b.add("The expected behavior stated in this report is INFERRED and " &
      "adopted by the verifying run. The project has NOT been shown to " &
      "guarantee this behavior — this report does not claim such a promise. " &
      "Requirement source status: " & unit.requirementSourceStatus & ".\n\n")
  else:
    b.add("The violated proposition was measured against the project's own " &
      "recorded requirement basis (status: " & unit.requirementSourceStatus &
      ") and confirmed by a replayed counterexample on the pinned commit.\n\n")
  b.add("## Uncertainty\n\n")
  if unit.uncertaintyKinds.len > 0:
    b.add("- uncertainty kinds: " & unit.uncertaintyKinds.join(", ") & "\n")
  b.add("- requirement source status: " & unit.requirementSourceStatus & "\n")
  b.add("\n")
  b.add("findingKey: " & identity.findingKey & "\n")
  b.add("evidenceDigest: " & identity.evidenceDigest & "\n")
  if identity.legacyFingerprints.len > 0:
    b.add("legacyFingerprints: " & identity.legacyFingerprints.join(", ") & "\n")
  b

# ---------------------------------------------------------------------------
# Pure: receipt projection (the ledger SSOT record)
# ---------------------------------------------------------------------------

func baseReceipt*(unit: ReportableUnit; facts: OverlayFacts;
    identity: FindingIdentity; requested, resolved, specIrDigest: string):
    UpstreamReceipt {.raises: [].} =
  ## The fresh v2 receipt projection. The identity block (findingKey,
  ## evidenceDigest, legacyFingerprints) comes from the caller's
  ## FindingIdentity; the subject pin (commit + blob) is supplied by the
  ## findingEvidence block, not the overlay. The status starts READY — every
  ## caller overrides it before persistence.
  UpstreamReceipt(
    schemaVersion: upstreamReceiptSchemaVersion,
    findingKey: identity.findingKey,
    evidenceDigest: identity.evidenceDigest,
    legacyFingerprints: identity.legacyFingerprints,
    status: ursReady,
    propositionVerdict: unit.propositionVerdict,
    requirementSourceStatus: unit.requirementSourceStatus,
    bugAttribution: unit.bugAttribution,
    requestedRepository: requested,
    resolvedRepository: resolved,
    commit: unit.subjectCommit,
    module: facts.moduleName,
    symbol: facts.symbol,
    blobSha256: unit.subjectBlob,
    specId: facts.specId,
    ruleId: facts.ruleId,
    ruleVersion: facts.ruleVersion,
    specRelPath: unit.specRelPath,
    canonicalSpecIrDigest: specIrDigest,
    normalized: unit.normalized,
    rawQuartet: unit.rawQuartet)

func carryForwardReceiptEvidence*(fresh: var UpstreamReceipt;
    prior: UpstreamReceipt) {.raises: [].} =
  ## A re-run replaces the fingerprint-keyed ledger receipt (contract §10),
  ## but the replacement must never destroy prior evidence: the recorded
  ## submission timestamp, the structured issue identity (number+URL — the
  ## direct re-query anchor for every later transition, BLOCKED/RR/FAILED
  ## included), the full attempt history (incl. the reconciliation
  ## candidateUrl recovery input), and the verdict record of the ORIGINAL
  ## submission (contract §6 verdict succession — a migrated v1 record or
  ## the create-time projection; the fresh display projection can drift and
  ## never rewrites it) carry forward. A freshly verified submission
  ## timestamp (set by this run) wins over the prior one.
  if fresh.submittedAt.len == 0 and prior.submittedAt.len > 0:
    fresh.submittedAt = prior.submittedAt
  if fresh.issueNumber == 0 and prior.issueNumber > 0:
    fresh.issueNumber = prior.issueNumber
    fresh.issueUrl = prior.issueUrl
  if prior.propositionVerdict.len > 0:
    fresh.propositionVerdict = prior.propositionVerdict
  if prior.requirementSourceStatus.len > 0:
    fresh.requirementSourceStatus = prior.requirementSourceStatus
  if prior.bugAttribution.len > 0:
    fresh.bugAttribution = prior.bugAttribution
  fresh.attempts = prior.attempts & fresh.attempts

# ---------------------------------------------------------------------------
# Pure: CLI flag parsing + result projection
# ---------------------------------------------------------------------------

func parseUpstreamFlags*(args: seq[string]): Result[UpstreamCliFlags, string] {.raises: [].} =
  ## `ax report --upstream [--state-file <path>] [--dry-run] [--json]
  ## [--explain]` — fail-closed on unknown options (never silently ignored).
  ## `--explain` is read-only: it prints every display unit's
  ## `isReportableUnit` inputs (bugAttribution, propositionVerdict) and the
  ## attribution context (requirementSourceStatus, groundsValidation, grounds
  ## record path, findingEvidence summary) without any `gh` call or write.
  var flags = UpstreamCliFlags()
  var i = 0
  while i < args.len:
    if args[i] == "--upstream":
      inc i
    elif args[i] == "--json":
      flags.emitJson = true
      inc i
    elif args[i] == "--dry-run":
      flags.dryRun = true
      inc i
    elif args[i] == "--explain":
      flags.explain = true
      inc i
    elif args[i] == "--state-file":
      if i + 1 >= args.len:
        return err("--state-file requires a path argument")
      flags.stateFilePath = args[i + 1]
      inc i, 2
    else:
      return err("unknown option for `ax report --upstream`: " & args[i])
  ok(flags)

func renderReportabilityExplanationLines*(e: ReportabilityExplanation): seq[string] {.raises: [].} =
  ## Human-readable `--explain` lines (also used when the JSON result carries
  ## the reportability block).
  result = @[]
  result.add("upstream reportability: " & $e.reportableCount & " of " &
    $e.totalUnits & " unit(s) satisfy isReportableUnit " &
    "(bugAttribution in {BUG_FOUND, BUG_SUSPECTED} and propositionVerdict == DISPROVED)")
  for u in e.units:
    var name = if u.targetSymbol.len > 0: u.targetSymbol else: "<unnamed>"
    var spec = ""
    if u.specId.len > 0: spec = " [" & u.specId & "]"
    result.add("  unit '" & name & "'" & spec & ": " &
      (if u.reportable: "REPORTABLE" else: "NOT REPORTABLE"))
    result.add("    isReportableUnit inputs: bugAttribution=" &
      u.bugAttribution & ", propositionVerdict=" & u.propositionVerdict)
    result.add("    requirementSourceStatus=" & u.requirementSourceStatus &
      ", groundsValidation=\"" & u.groundsValidation & "\", ruleJudgment=\"" &
      u.ruleJudgment & "\"")
    if u.groundsRecordPath.len > 0:
      result.add("    grounds record path: " & u.groundsRecordPath)
    for b in u.blockedBy:
      result.add("    blocked by: " & b)
    result.add("    conclusion: " & u.detail)
    let ev = u.findingEvidence
    if not ev.isNil and ev.kind == JObject:
      let blocked = ev{"blockedReason"}.getStr("")
      result.add("    findingEvidence: present=" &
        (if ev{"present"}.getBool(false): "true" else: "false") &
        ", machineEstablished=" &
        (if ev{"machineEstablished"}.getBool(false): "true" else: "false") &
        ", counterExampleLines=" & $ev{"counterExampleLines"}.getInt(0) &
        ", inputBindings=" & $ev{"inputBindings"}.getInt(0) &
        (if blocked.len > 0: ", §11 gate=" & blocked else: ", §11 gate=pass"))

func unitOutcomeToJson*(o: UpstreamUnitOutcome): JsonNode {.raises: [].} =
  var issue: JsonNode = newJNull()
  if o.issueNumber > 0:
    issue = %*{"number": o.issueNumber, "url": o.issueUrl}
  %*{
    "targetSymbol": o.targetSymbol,
    "findingKey": o.findingKey,
    "status": $o.status,
    "blockedReason": o.blockedReason,
    "detail": o.detail,
    "issue": issue,
    "requestedRepository": o.requestedRepository,
    "resolvedRepository": o.resolvedRepository}

func upstreamExitCode*(outcomes: seq[UpstreamUnitOutcome]): int {.raises: [].} =
  ## 0 iff every unit reached a terminal-success state (READY preview,
  ## SUBMITTED, or DUPLICATE-link); BLOCKED / FAILED / RECONCILIATION_REQUIRED
  ## are reported truthfully with exit 1.
  for o in outcomes:
    # case-converted: o.status
    if o.status in {ursReady, ursSubmitted, ursDuplicate}:
      discard
    else:
      return 1
  0

# ---------------------------------------------------------------------------
# gh command builders (pure — unit-tested shapes)
# ---------------------------------------------------------------------------

func ghRepoCmd*(requested: string): string {.raises: [].} =
  "gh api repos/" & shellQuote(requested)

func ghIssueViewCmd*(number: int; repo: string; includeBody: bool): string {.raises: [].} =
  ## createdAt is fetched on every view: the §6 legacy-migration backfill
  ## reuses the verification view's payload for the submittedAt source.
  let fields = if includeBody: "number,url,state,body,createdAt"
               else: "number,url,state,createdAt"
  "gh issue view " & $number & " -R " & shellQuote(repo) & " --json " & fields

func ghSearchCmd*(repo: string; fingerprint: string): string {.raises: [].} =
  "gh search issues --repo " & shellQuote(repo) & " --json number,url " &
    shellQuote(fingerprint)

func ghListCmd*(repo: string; fingerprint: string): string {.raises: [].} =
  "gh issue list -R " & shellQuote(repo) & " --search " & shellQuote(fingerprint) &
    " --json number,url,state"

func ghTemplateCmd*(resolved: string): string {.raises: [].} =
  "gh api repos/" & shellQuote(resolved) & "/contents/.github/ISSUE_TEMPLATE/bug_report.md"

func ghCreateCmd*(resolved: string; title: string; bodyFile: string): string {.raises: [].} =
  ## Non-interactive create: --title + --body-file skip the interactive
  ## template prompts.
  "gh issue create -R " & shellQuote(resolved) & " --title " & shellQuote(title) &
    " --body-file " & shellQuote(bodyFile)

# ---------------------------------------------------------------------------
# IO: adapters, clock, overlay, ledger
# ---------------------------------------------------------------------------

func ledgerReceiptPath*(ledgerDir: string; findingKey: string): string {.raises: [].} =
  ## §10: the authoritative receipt location — data/upstream_reports/<findingKey>.json.
  joinPath(ledgerDir, findingKey & ".json")

# ---------------------------------------------------------------------------
# Orchestrator
# ---------------------------------------------------------------------------

type
  UpstreamAbort = object of CatchableError

  UpstreamRunContext = object
    cfg: UpstreamRunConfig
    gh: GhAdapter
    clock: Clock
    repoRoot: string

  UpstreamRunState = object
    outcomes: seq[UpstreamUnitOutcome]
    preflighted: bool
    preflightOk: bool

  UpstreamUnitFrame = object
    unit: ReportableUnit
    attempts: seq[UpstreamAttempt]
    facts: OverlayFacts
    specIrDigest: string
    resolved: string
    hasIssues: bool
    identity: FindingIdentity
    ledgerPath: string
    prior: Option[UpstreamReceipt]
    migratedFromLegacy: bool
    priorReceipt: UpstreamReceipt
    priorUnresolved: bool
    anchors: seq[string]

template upstreamRecordAttempt(frame, ctx: untyped; attemptPhase,
    attemptOutcome: untyped; attemptCandidateUrl: untyped = "") =
  frame.attempts.add(UpstreamAttempt(
    ts: ctx.clock(),
    phase: attemptPhase,
    outcome: excerptOf(attemptOutcome),
    candidateUrl: attemptCandidateUrl))

template upstreamPersistAndRecord(ctx, run, frame: untyped; receipt,
    ledgerPath, outcomeBlocked, outcomeIssueNumber, outcomeIssueUrl,
    outcomeDetail: untyped) =
  block:
    var detailLine = outcomeDetail
    var persistError = ""
    if ctx.cfg.dryRun:
      detailLine.add(" (dry-run — receipt not persisted)")
    else:
      let saved = saveReceiptAtomic(receipt, ledgerPath)
      if saved.isErr:
        persistError = saved.error
        detailLine.add(" (receipt persist failed: " & saved.error & ")")
    run.outcomes.add(UpstreamUnitOutcome(
      targetSymbol: frame.unit.targetSymbol,
      findingKey: receipt.findingKey,
      status: receipt.status,
      blockedReason: outcomeBlocked,
      detail: detailLine,
      issueNumber: outcomeIssueNumber,
      issueUrl: outcomeIssueUrl,
      requestedRepository: receipt.requestedRepository,
      resolvedRepository: receipt.resolvedRepository))
    if persistError.len > 0:
      var issueDesc = ""
      if receipt.issueNumber > 0 and receipt.issueUrl.len > 0:
        issueDesc = ", issue " & $receipt.issueNumber & " " & receipt.issueUrl
      raise newException(UpstreamAbort, "upstream report: receipt persistence FAILED (" &
        $receipt.status & ", findingKey " & receipt.findingKey &
        issueDesc & "): " & persistError)

proc upstreamAdmitUnit(ctx: UpstreamRunContext; run: var UpstreamRunState;
    frame: var UpstreamUnitFrame): bool {.raises: [CatchableError],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  # -- findingEvidence gate (section 11: the common four evidence elements are a --
  # -- reporting precondition; a gated unit performs NO gh call and writes --
  # -- NOTHING - the state re-derives the gate on every run) --
  if frame.unit.evidenceMissing:
    run.outcomes.add(UpstreamUnitOutcome(
      targetSymbol: frame.unit.targetSymbol,
      status: ursBlocked,
      blockedReason: blockedEvidenceMissing,
      detail: "no findingEvidence block for '" & frame.unit.targetSymbol &
        "' — the common four evidence elements (bug_verdict_glossary.md " &
        "§2.2) are a reporting precondition; the counterexample is " &
        "recorded as empty and READY is unreachable"))
    return true
  if frame.unit.normalized.len == 0:
    run.outcomes.add(UpstreamUnitOutcome(
      targetSymbol: frame.unit.targetSymbol,
      status: ursBlocked,
      blockedReason: blockedEvidenceEmpty,
      detail: "findingEvidence present but its counterExample lines carry " &
        "no `input.<key>=<value>` bindings — the common four evidence " &
        "elements (bug_verdict_glossary.md §2.2) are a reporting " &
        "precondition; READY is unreachable"))
    return true

  # -- gh preflight (once; section 2.4 - credentials ONLY via the native gh client) --
  if not run.preflighted:
    let pf = ctx.gh("gh auth status")
    run.preflightOk = classifyGhOutcome(pf.exitCode, pf.output) == gokOk
    run.preflighted = true
  if not run.preflightOk:
    run.outcomes.add(UpstreamUnitOutcome(
      targetSymbol: frame.unit.targetSymbol,
      status: ursBlocked,
      blockedReason: blockedGhAuth,
      detail: "gh auth preflight failed (gh missing or unauthenticated)"))
    return true

  # -- spec overlay (committed, repo-local; fail-closed) --
  let overlayRes = loadSpecOverlay(ctx.repoRoot, frame.unit.specRelPath)
  if overlayRes.isErr:
    raise newException(UpstreamAbort, overlayRes.error)
  frame.facts = extractOverlayFacts(overlayRes.get(), frame.unit)
  if frame.facts.requestedRepository.len == 0:
    raise newException(UpstreamAbort, "upstream report: repository not resolvable from spec " &
      "overlay " & frame.unit.specRelPath & " (fail-closed)")
  frame.specIrDigest = canonicalSpecIrDigest(frame.facts.clauses)

  # -- resolve the target repository through GitHub (redirect-following) --
  let repoApi = ctx.gh(ghRepoCmd(frame.facts.requestedRepository))
  upstreamRecordAttempt(frame, ctx, "resolve-repository", "exit=" & $repoApi.exitCode & " " & repoApi.output)
  let repoKind = classifyGhOutcome(repoApi.exitCode, repoApi.output)
  var resolved = ""
  var hasIssues = true
  if repoKind == gokOk and repoApi.output.strip().len > 0:
    try:
      let repoJson = parseJson(repoApi.output)
      resolved = repoJson{"full_name"}.getStr("")
      let hi = repoJson{"has_issues"}
      if not hi.isNil and hi.kind == JBool:
        hasIssues = hi.getBool(false)
    except CatchableError:
      resolved = ""
  if resolved.len == 0:
    let reason =
      if repoKind == gokOk or blockedReasonFor(repoKind, repoApi.output).len == 0:
        blockedRepoResolution
      else:
        blockedReasonFor(repoKind, repoApi.output)
    run.outcomes.add(UpstreamUnitOutcome(
      targetSymbol: frame.unit.targetSymbol,
      status: ursBlocked,
      blockedReason: reason,
      detail: "repository " & frame.facts.requestedRepository &
        " not resolvable through GitHub",
      requestedRepository: frame.facts.requestedRepository))
    return true
  frame.resolved = resolved
  frame.hasIssues = hasIssues
  return false

proc upstreamLoadPrior(ctx: UpstreamRunContext; run: var UpstreamRunState;
    frame: var UpstreamUnitFrame): bool {.raises: [CatchableError],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  # -- findingKey + evidenceDigest (v2 identity; deterministic, section 4) --
  let findingKey = composeFindingKey(frame.resolved, frame.unit.targetSymbol,
    frame.facts.specId, frame.facts.ruleId, frame.facts.ruleVersion, frame.specIrDigest)
  frame.identity = FindingIdentity(
    findingKey: findingKey,
    evidenceDigest: composeEvidenceDigest(frame.unit.claimOutcome,
      frame.unit.machineVerdict, frame.unit.rowStatus, frame.unit.quartetPayloadDigest,
      frame.unit.machineEstablished, frame.unit.normalized, frame.unit.subjectCommit,
      frame.unit.subjectBlob))
  frame.ledgerPath = ledgerReceiptPath(ctx.cfg.ledgerDir, frame.identity.findingKey)

  # -- ledger read (single-writer idempotency; fail-closed) --
  let existingRes = loadReceipt(frame.ledgerPath)
  if existingRes.isErr:
    raise newException(UpstreamAbort, existingRes.error)
  frame.prior = existingRes.get()
  frame.migratedFromLegacy = false
  if frame.prior.isNone:
    # -- section 6 legacy receipt lookup (v1 migration) --
    # <findingKey>.json missed: scan the ledger's legacy receipts (file
    # name = v1 fingerprint) and inherit the evidence of the ONE receipt
    # whose identity triple (resolved repository + subject + proposition)
    # matches. The original v1 file stays immutable; the inherited state is
    # rewritten as a v2 receipt at the authoritative <findingKey>.json.
    let legacyRes = loadLegacyReceipts(ctx.cfg.ledgerDir, frame.ledgerPath)
    if legacyRes.isErr:
      raise newException(UpstreamAbort, "upstream report: legacy receipt scan failed (" &
        legacyRes.error & ") — fail-closed, no create")
    var legacyMatches: seq[tuple[path: string; receipt: UpstreamReceipt]] = @[]
    for entry in legacyRes.get():
      if legacyReceiptMatchesIdentity(entry.receipt, frame.resolved,
          frame.unit.targetSymbol, frame.facts.specId, frame.facts.ruleId, frame.facts.ruleVersion,
          frame.specIrDigest):
        legacyMatches.add(entry)
    if legacyMatches.len > 1:
      # Multiple receipts claim this identity - fail-closed BLOCKED. The
      # verdict is recorded WITHOUT persisting (a persisted BLOCKED receipt
      # would fall through to create on a later run); the ambiguity
      # re-derives every run until the ambiguous legacy files are resolved
      # by a human (the v1 originals stay immutable).
      var matchedNames = ""
      for m in legacyMatches:
        if matchedNames.len > 0:
          matchedNames.add(", ")
        matchedNames.add(extractFilename(m.path))
      run.outcomes.add(UpstreamUnitOutcome(
        targetSymbol: frame.unit.targetSymbol,
        findingKey: frame.identity.findingKey,
        status: ursBlocked,
        blockedReason: blockedLegacyAmbiguous,
        detail: $legacyMatches.len & " legacy receipts match the identity " &
          "triple (" & matchedNames & ") — migration is ambiguous; " &
          "resolve the conflicting legacy receipts before reporting " &
          "(no create, nothing persisted)"))
      return true
    if legacyMatches.len == 1:
      let legacy = legacyMatches[0].receipt
      upstreamRecordAttempt(frame, ctx, "legacy-migrate", "inherited legacy receipt " &
        extractFilename(legacyMatches[0].path) &
        (if legacy.issueNumber > 0: " (issue " & $legacy.issueNumber & " " &
          legacy.issueUrl & ")" else: "") &
        (if ctx.cfg.dryRun: " (dry-run — migrated receipt not persisted)"
         else: ""))
      var migrated = baseReceipt(frame.unit, frame.facts, frame.identity,
        frame.facts.requestedRepository, frame.resolved, frame.specIrDigest)
      migrated.status = legacy.status
      carryForwardReceiptEvidence(migrated, legacy)
      # verdict succession: the receipt records the verdict the original
      # submission observed - the v1 record wins over the fresh display
      # projection only as the historical record of that submission.
      if legacy.propositionVerdict.len > 0:
        migrated.propositionVerdict = legacy.propositionVerdict
      if legacy.requirementSourceStatus.len > 0:
        migrated.requirementSourceStatus = legacy.requirementSourceStatus
      if legacy.bugAttribution.len > 0:
        migrated.bugAttribution = legacy.bugAttribution
      frame.identity.legacyFingerprints = mergeLegacyFingerprints(
        frame.identity.legacyFingerprints,
        legacyReceiptFingerprints(legacy, frame.resolved, frame.unit.targetSymbol,
          frame.facts.specId, frame.facts.ruleId, frame.facts.ruleVersion, frame.specIrDigest))
      migrated.legacyFingerprints = frame.identity.legacyFingerprints
      if not ctx.cfg.dryRun:
        let migratedSaved = saveReceiptAtomic(migrated, frame.ledgerPath)
        if migratedSaved.isErr:
          raise newException(UpstreamAbort, "upstream report: legacy migration receipt persist " &
            "FAILED (" & failedLegacyPersist & ", " & $migrated.status &
            ", findingKey " & frame.identity.findingKey & "): " &
            migratedSaved.error)
      frame.prior = some(migrated)
      frame.migratedFromLegacy = true
  # Legacy fingerprints survive every later transition: fold the prior
  # receipt's record into the identity every receipt in this run is built
  # from (the section 6 re-linking record is durable, not per-run).
  if frame.prior.isSome:
    frame.identity.legacyFingerprints = mergeLegacyFingerprints(
      frame.identity.legacyFingerprints, frame.prior.get().legacyFingerprints)
  frame.anchors = identityAnchors(frame.identity.findingKey,
    frame.identity.legacyFingerprints)
  frame.priorReceipt = if frame.prior.isSome: frame.prior.get() else: UpstreamReceipt()
  # A READY receipt in the ledger can only be the pre-create intent (dry-run
  # never persists, and no other transition persists READY): the process may
  # have died between the intent save and the create, so its creation state
  # is unresolved exactly like RR / FAILED(remote-unverifiable).
  frame.priorUnresolved = frame.prior.isSome and
    (frame.prior.get().status == ursReady or
    frame.prior.get().status == ursReconciliationRequired or
    (frame.prior.get().status == ursFailed and
      frame.prior.get().blockedReason == failedRemoteUnverifiable))
  return false

proc upstreamHandlePriorState(ctx: UpstreamRunContext;
    run: var UpstreamRunState; frame: var UpstreamUnitFrame): bool {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if not frame.hasIssues:
    if frame.priorUnresolved:
      # An unresolved creation (RR, or FAILED remote-unverifiable) must not
      # lose its reconciliation safety while issues are disabled - demoting
      # it to BLOCKED would let a later has_issues=true run regenerate over
      # the still-unverified candidate. The state stays
      # RECONCILIATION_REQUIRED with the attempt evidence carried forward.
      upstreamRecordAttempt(frame, ctx, "reconcile", "issues disabled while a creation stays unresolved")
      var recReceipt = baseReceipt(frame.unit, frame.facts, frame.identity,
        frame.facts.requestedRepository, frame.resolved, frame.specIrDigest)
      recReceipt.status = ursReconciliationRequired
      recReceipt.attempts = frame.attempts
      carryForwardReceiptEvidence(recReceipt, frame.priorReceipt)
      upstreamPersistAndRecord(ctx, run, frame, recReceipt, frame.ledgerPath, "", 0, "",
        "issues are disabled on " & frame.resolved &
        " — the unresolved prior creation keeps " & $ursReconciliationRequired &
        "; create stays forbidden")
      return true
    var blockedReceipt = baseReceipt(frame.unit, frame.facts, frame.identity,
      frame.facts.requestedRepository, frame.resolved, frame.specIrDigest)
    blockedReceipt.status = ursBlocked
    blockedReceipt.blockedReason = blocked410
    blockedReceipt.attempts = frame.attempts
    carryForwardReceiptEvidence(blockedReceipt, frame.priorReceipt)
    upstreamPersistAndRecord(ctx, run, frame, blockedReceipt, frame.ledgerPath, blocked410, 0, "",
      "issues are disabled on " & frame.resolved)
    return true

  if frame.prior.isSome:
    let receipt = frame.prior.get()
    if receipt.issueNumber > 0:
      # The ledger carries a structured issue identity (SUBMITTED,
      # DUPLICATE, or one carried through a BLOCKED/RR/FAILED transition):
      # verify it through a DIRECT gh issue view before linking - a search
      # index is never trusted for an identity we already observed, and a
      # re-create is forbidden while it cannot be re-verified.
      let viewRes = ctx.gh(ghIssueViewCmd(receipt.issueNumber, frame.resolved, false))
      upstreamRecordAttempt(frame, ctx, "verify-ledger-submission",
        "exit=" & $viewRes.exitCode & " " & viewRes.output)
      var verified = false
      var viewCreatedAt = ""
      if classifyGhOutcome(viewRes.exitCode, viewRes.output) == gokOk:
        let parsed = parseIssueView(viewRes.output)
        if parsed.isOk and parsed.get().number == receipt.issueNumber:
          verified = true
          viewCreatedAt = parsed.get().createdAt
      if verified:
        var dupReceipt = baseReceipt(frame.unit, frame.facts, frame.identity,
          frame.facts.requestedRepository, frame.resolved, frame.specIrDigest)
        dupReceipt.status = ursDuplicate
        dupReceipt.issueNumber = receipt.issueNumber
        dupReceipt.issueUrl = receipt.issueUrl
        if frame.priorReceipt.submittedAt.len == 0 and viewCreatedAt.len > 0:
          # section 6: a receipt whose submittedAt was never observed (a migrated
          # legacy record, or a later recovery of it) backfills from the
          # GitHub issue's created_at - GitHub is the authority for that
          # instant; an observation is recorded, never invented.
          upstreamRecordAttempt(frame, ctx, "legacy-backfill",
            "submittedAt <- issue created_at " & viewCreatedAt)
        elif frame.migratedFromLegacy and frame.priorReceipt.submittedAt.len == 0:
          upstreamRecordAttempt(frame, ctx, "legacy-backfill",
            "created_at unavailable in the issue view payload — " &
            "submittedAt stays unset")
        dupReceipt.attempts = frame.attempts
        carryForwardReceiptEvidence(dupReceipt, frame.priorReceipt)
        if dupReceipt.submittedAt.len == 0 and viewCreatedAt.len > 0:
          dupReceipt.submittedAt = viewCreatedAt
        upstreamPersistAndRecord(ctx, run, frame, dupReceipt, frame.ledgerPath, "", receipt.issueNumber,
          receipt.issueUrl, "duplicate of ledger-recorded submission")
        return true
      else:
        var recReceipt = baseReceipt(frame.unit, frame.facts, frame.identity,
          frame.facts.requestedRepository, frame.resolved, frame.specIrDigest)
        recReceipt.status = ursReconciliationRequired
        upstreamRecordAttempt(frame, ctx, "reconcile", reconciliationLedgerUnverifiable)
        if frame.migratedFromLegacy and frame.priorReceipt.submittedAt.len == 0:
          upstreamRecordAttempt(frame, ctx, "legacy-backfill",
            "skipped — the ledger issue could not be re-verified (no " &
            "created_at observation; submittedAt stays unset)")
        recReceipt.attempts = frame.attempts
        carryForwardReceiptEvidence(recReceipt, frame.priorReceipt)
        upstreamPersistAndRecord(ctx, run, frame, recReceipt, frame.ledgerPath, "",
          0, "", reconciliationLedgerUnverifiable &
          " — next run must re-query before any re-create")
        return true
    elif receipt.status == ursReconciliationRequired or
        (receipt.status == ursFailed and
          receipt.blockedReason == failedRemoteUnverifiable):
      # NEVER blind-retry: recover the recorded candidate first (an
      # ambiguous create outcome, or a create whose remote verification
      # failed - both leave a candidateUrl attempt record).
      var candidateUrl = ""
      for a in receipt.attempts:
        if a.candidateUrl.len > 0:
          candidateUrl = a.candidateUrl
      if candidateUrl.len > 0:
        let candidateNumber = issueNumberFromUrl(candidateUrl)
        if candidateNumber > 0:
          let viewRes = ctx.gh(ghIssueViewCmd(candidateNumber, frame.resolved, true))
          upstreamRecordAttempt(frame, ctx, "reconcile-candidate",
            "exit=" & $viewRes.exitCode & " " & viewRes.output, candidateUrl)
          if classifyGhOutcome(viewRes.exitCode, viewRes.output) == gokOk:
            let parsed = parseIssueView(viewRes.output)
            if parsed.isOk and bodyCarriesIdentity(parsed.get().body, frame.anchors):
              var dupReceipt = baseReceipt(frame.unit, frame.facts, frame.identity,
                frame.facts.requestedRepository, frame.resolved, frame.specIrDigest)
              dupReceipt.status = ursDuplicate
              dupReceipt.issueNumber = parsed.get().number
              dupReceipt.issueUrl = parsed.get().url
              dupReceipt.attempts = frame.attempts
              carryForwardReceiptEvidence(dupReceipt, frame.priorReceipt)
              upstreamPersistAndRecord(ctx, run, frame, dupReceipt, frame.ledgerPath, "",
                parsed.get().number, parsed.get().url,
                "duplicate — recovered from a previous ambiguous attempt")
              return true
  return false

proc upstreamDuplicateGate(ctx: UpstreamRunContext;
    run: var UpstreamRunState; frame: var UpstreamUnitFrame): bool {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  # -- mandatory remote duplicate check (ALWAYS before any create) --
  # The identity anchors (findingKey + every legacy v1 fingerprint) are all
  # queried - pre-v2 issues embed the reportFingerprint line, so a v2 run
  # must find them too.
  var dupUrl = ""
  var dupNumber = 0
  var dupCheckBlocked = ""
  block anchorSearch:
    for anchor in frame.anchors:
      for cmd in [ghSearchCmd(frame.resolved, anchor), ghListCmd(frame.resolved, anchor)]:
        let res = ctx.gh(cmd)
        upstreamRecordAttempt(frame, ctx, "duplicate-check", "exit=" & $res.exitCode & " " & res.output)
        let kind = classifyGhOutcome(res.exitCode, res.output)
        if kind != gokOk:
          let reason = blockedReasonFor(kind, res.output)
          dupCheckBlocked = if reason.len > 0: reason else: blockedDupCheck
          break anchorSearch
        let refs = parseIssueRefList(res.output)
        if refs.isErr:
          dupCheckBlocked = blockedDupCheck
          break anchorSearch
        for r in refs.get():
          if r.url.len > 0 and r.number > 0:
            dupUrl = r.url
            dupNumber = r.number
            break
        if dupUrl.len > 0:
          break anchorSearch
  if dupCheckBlocked.len == 0 and dupNumber > 0:
    # Confirm the hit actually carries OUR identity before linking.
    let viewRes = ctx.gh(ghIssueViewCmd(dupNumber, frame.resolved, true))
    upstreamRecordAttempt(frame, ctx, "duplicate-verify", "exit=" & $viewRes.exitCode & " " & viewRes.output)
    if classifyGhOutcome(viewRes.exitCode, viewRes.output) == gokOk:
      let parsed = parseIssueView(viewRes.output)
      if parsed.isOk and bodyCarriesIdentity(parsed.get().body, frame.anchors):
        var dupReceipt = baseReceipt(frame.unit, frame.facts, frame.identity,
          frame.facts.requestedRepository, frame.resolved, frame.specIrDigest)
        dupReceipt.status = ursDuplicate
        dupReceipt.issueNumber = dupNumber
        dupReceipt.issueUrl = dupUrl
        dupReceipt.attempts = frame.attempts
        carryForwardReceiptEvidence(dupReceipt, frame.priorReceipt)
        upstreamPersistAndRecord(ctx, run, frame, dupReceipt, frame.ledgerPath, "", dupNumber, dupUrl,
          "duplicate of an existing upstream issue")
        return true
      # a hit without our fingerprint is not ours - keep going
    else:
      dupCheckBlocked = blockedDupCheck
  if dupCheckBlocked.len > 0:
    if frame.priorUnresolved:
      # An ambiguous/unverifiable creation is already on record - demoting
      # it to BLOCKED would bury the candidate recovery input under a
      # status the next run does not reconcile from. The state stays
      # RECONCILIATION_REQUIRED with the failed re-query recorded in the
      # attempt history.
      upstreamRecordAttempt(frame, ctx, "reconcile", "duplicate check unavailable during reconciliation")
      var recReceipt = baseReceipt(frame.unit, frame.facts, frame.identity,
        frame.facts.requestedRepository, frame.resolved, frame.specIrDigest)
      recReceipt.status = ursReconciliationRequired
      recReceipt.attempts = frame.attempts
      carryForwardReceiptEvidence(recReceipt, frame.priorReceipt)
      upstreamPersistAndRecord(ctx, run, frame, recReceipt, frame.ledgerPath, "", 0, "",
        "duplicate check unavailable during reconciliation — state stays " &
        $ursReconciliationRequired &
        " (candidate recovery input preserved); create forbidden")
      return true
    var blockedReceipt = baseReceipt(frame.unit, frame.facts, frame.identity,
      frame.facts.requestedRepository, frame.resolved, frame.specIrDigest)
    blockedReceipt.status = ursBlocked
    blockedReceipt.blockedReason = dupCheckBlocked
    blockedReceipt.attempts = frame.attempts
    carryForwardReceiptEvidence(blockedReceipt, frame.priorReceipt)
    upstreamPersistAndRecord(ctx, run, frame, blockedReceipt, frame.ledgerPath, dupCheckBlocked, 0, "",
      "duplicate check unavailable — creating is forbidden (would risk a duplicate)")
    return true

  if frame.priorUnresolved:
    # The remote re-query observed no issue carrying our fingerprint: section 5
    # allows RECONCILIATION_REQUIRED -> SUBMITTED | DUPLICATE only, and a
    # search index is not authoritative for freshly created issues -
    # regeneration stays forbidden while the ambiguity is unresolved.
    upstreamRecordAttempt(frame, ctx, "reconcile", "remote re-query found no confirmed issue")
    var recReceipt = baseReceipt(frame.unit, frame.facts, frame.identity,
      frame.facts.requestedRepository, frame.resolved, frame.specIrDigest)
    recReceipt.status = ursReconciliationRequired
    recReceipt.attempts = frame.attempts
    carryForwardReceiptEvidence(recReceipt, frame.priorReceipt)
    upstreamPersistAndRecord(ctx, run, frame, recReceipt, frame.ledgerPath, "", 0, "",
      "reconciliation unresolved — the remote re-query did not confirm the " &
      "issue; regeneration is forbidden (state stays " &
      $ursReconciliationRequired & ")")
    return true
  return false

proc upstreamPrepareIssueBodyAndReady(ctx: UpstreamRunContext;
    frame: var UpstreamUnitFrame): tuple[title, tmpBody: string] {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  # -- issue body: mirror the target repo's bug-report template when present --
  var sections = defaultIssueSections
  let tplRes = ctx.gh(ghTemplateCmd(frame.resolved))
  upstreamRecordAttempt(frame, ctx, "fetch-issue-template", "exit=" & $tplRes.exitCode & " " & tplRes.output)
  if classifyGhOutcome(tplRes.exitCode, tplRes.output) == gokOk:
    let decoded = decodeGhContentsJson(tplRes.output)
    if decoded.isOk:
      let tplSections = extractTemplateSections(decoded.get())
      if tplSections.len > 0:
        sections = tplSections
    # template absent (404) -> default sections: the normal path
  let title = composeIssueTitle(frame.facts, frame.unit.normalized)
  let body = composeIssueBody(frame.facts, frame.unit, frame.facts.requestedRepository,
    frame.resolved, frame.identity, sections)
  let tmpBody = joinPath(getTempDir(), "axiom-upstream-body-" &
    frame.identity.findingKey & ".md")
  try:
    writeFile(tmpBody, body)
  except CatchableError as e:
    raise newException(UpstreamAbort, "upstream report: cannot write issue body tmpfile: " & e.msg)
  # Persist the READY intent BEFORE the external write - a crash mid-create
  # still leaves a findingKey-keyed receipt the next run reconciles from.
  var readyReceipt = baseReceipt(frame.unit, frame.facts, frame.identity,
    frame.facts.requestedRepository, frame.resolved, frame.specIrDigest)
  readyReceipt.attempts = frame.attempts
  carryForwardReceiptEvidence(readyReceipt, frame.priorReceipt)
  let readySaved = saveReceiptAtomic(readyReceipt, frame.ledgerPath)
  if readySaved.isErr:
    # fail-closed: the READY intent could not be recorded, so the external
    # write is forbidden - an ambiguous create outcome would leave no
    # ledger state to reconcile from. (Persisting a FAILED receipt instead
    # would hit the same broken ledger: report the refusal as a hard error.)
    upstreamRecordAttempt(frame, ctx, "ready-intent", "receipt persist failed: " & readySaved.error)
    try:
      removeFile(tmpBody)
    except CatchableError:
      discard  # axiom:best-effort(ioboundary catch)
    raise newException(UpstreamAbort, "upstream report: READY intent persistence FAILED (" &
      failedReadyPersist & ", findingKey " & frame.identity.findingKey & "): " &
      readySaved.error & " — the external create is forbidden (fail-closed)")
  return (title, tmpBody)

proc upstreamCreateAndClassify(ctx: UpstreamRunContext;
    frame: var UpstreamUnitFrame; tmpBody, title: string):
    tuple[receipt: UpstreamReceipt, detail: string] {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  # -- the external write --
  let createRes = ctx.gh(ghCreateCmd(frame.resolved, title, tmpBody))
  upstreamRecordAttempt(frame, ctx, "create-issue", "exit=" & $createRes.exitCode & " " & createRes.output)
  try:
    removeFile(tmpBody)
  except CatchableError:
    discard  # axiom:best-effort(ioboundary catch)

  let createKind = classifyGhOutcome(createRes.exitCode, createRes.output)
  var receipt = baseReceipt(frame.unit, frame.facts, frame.identity,
    frame.facts.requestedRepository, frame.resolved, frame.specIrDigest)
  var detail = ""
  # case-converted: createKind
  if createKind == gokOk:
    let found = extractIssueUrl(createRes.output)
    if found.number > 0:
      let viewRes = ctx.gh(ghIssueViewCmd(found.number, frame.resolved, false))
      upstreamRecordAttempt(frame, ctx, "verify-submission", "exit=" & $viewRes.exitCode & " " & viewRes.output,
        attemptCandidateUrl = found.url)
      if classifyGhOutcome(viewRes.exitCode, viewRes.output) == gokOk:
        let parsed = parseIssueView(viewRes.output)
        if parsed.isOk:
          receipt.status = ursSubmitted
          receipt.issueNumber = parsed.get().number
          receipt.issueUrl = parsed.get().url
          receipt.submittedAt = ctx.clock()
          detail = "issue created and verified"
        else:
          receipt.status = ursFailed
          receipt.blockedReason = failedRemoteUnverifiable
          detail = "failed: " & failedRemoteUnverifiable
      else:
        receipt.status = ursFailed
        receipt.blockedReason = failedRemoteUnverifiable
        detail = "failed: " & failedRemoteUnverifiable
    else:
      # exit 0 without a printed URL: the creation state is unknown.
      upstreamRecordAttempt(frame, ctx, "create-outcome", "exit=0 without an issue URL — ambiguous")
      receipt.status = ursReconciliationRequired
      detail = "creation state unresolved — next run must re-query before re-create"
  elif createKind in {gokGhMissing, gokAuth}:
    receipt.status = ursBlocked
    receipt.blockedReason = blockedGhAuth
    detail = "blocked: " & blockedGhAuth
  elif createKind == gokHttp403:
    let reason = blockedReasonFor(createKind, createRes.output)
    receipt.status = ursBlocked
    receipt.blockedReason = reason
    detail =
      if reason == blocked403RateLimited:
        blocked403RateLimitedDetail
      else:
        "blocked: " & reason
  elif createKind == gokHttp404:
    receipt.status = ursBlocked
    receipt.blockedReason = blocked404
    detail = "blocked: " & blocked404
  elif createKind == gokHttp410:
    receipt.status = ursBlocked
    receipt.blockedReason = blocked410
    detail = "blocked: " & blocked410
  elif createKind == gokHttp429:
    # section 8: rate limited (primary/secondary) - a transient restriction in its
    # own right (the status code is the throttle signal), BLOCKED with the
    # honest rate-limit reason; no auto-retry.
    receipt.status = ursBlocked
    receipt.blockedReason = blocked429
    detail = blocked429Detail
  elif createKind == gokRejected:
    receipt.status = ursFailed
    receipt.blockedReason = failedConfirmed
    detail = "failed: " & failedConfirmed
  elif createKind in {gokTimeout, gokAmbiguous}:
    # timeout / ambiguous: the creation state is unknown - the NEXT run
    # must re-query (ledger reconciliation + direct candidate recovery)
    # before any re-create.
    let found = extractIssueUrl(createRes.output)
    upstreamRecordAttempt(frame, ctx, "create-outcome", "exit=" & $createRes.exitCode & " " & createRes.output,
      attemptCandidateUrl = (if found.number > 0: found.url else: ""))
    receipt.status = ursReconciliationRequired
    detail = "creation state unresolved — next run must re-query before re-create"
  receipt.attempts = frame.attempts
  carryForwardReceiptEvidence(receipt, frame.priorReceipt)
  return (receipt, detail)

proc runUpstreamReport*(stateJson: JsonNode; cfg: UpstreamRunConfig; gh: GhAdapter;
    clock: Clock): Result[seq[UpstreamUnitOutcome], string] {.raises: [CatchableError],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The full pipeline per reportable unit:
  ##   units (fail-closed) -> findingEvidence gate (§11: no evidence, no
  ##   report — no gh call, no write) -> overlay -> gh preflight -> repository
  ##   resolution (redirect-following; requested+resolved recorded) ->
  ##   findingKey + evidenceDigest (§4 v2 identity) -> ledger read at
  ##   <findingKey>.json (§6 miss: legacy v1 receipt lookup by identity
  ##   triple — evidence succession, legacyFingerprints record, v2 rewrite;
  ##   multi-match -> fail-closed BLOCKED) -> prior-state safety (a READY
  ##   receipt can only be the pre-create intent left before a possible
  ##   crash — it never regenerates on an unconfirmed re-query, nor do
  ##   RR / FAILED(remote-unverifiable)) -> prior-identity re-query (direct
  ##   `gh issue view` of ANY recorded structured issue or attempt candidate
  ##   — search indexes are never trusted for dedup; regeneration is
  ##   forbidden while a prior identity stays unverifiable; a migrated
  ##   receipt's submittedAt backfills from the issue's created_at) -> remote
  ##   duplicate check over ALL identity anchors (findingKey + legacy
  ##   fingerprints; search + list; ALWAYS before any create) -> [dry-run:
  ##   truthful preview, NOTHING persisted] -> compose -> create -> verify ->
  ##   persist immediately.
  ## The state document arrives already loaded (the CLI wrapper owns the
  ## loadReportProofState identity re-validation); tests inject fixtures.
  let unitsRes = selectReportableUnits(stateJson)
  if unitsRes.isErr:
    return err("upstream report: " & unitsRes.error)
  let units = unitsRes.get()

  let repoRoot = cfg.repoRoot
  if repoRoot.len == 0 or not fileExists(joinPath(repoRoot, ".axiom_root")):
    return err("upstream report must be executed within an Axiom repository " &
      "worktree (.axiom_root not found at " & repoRoot & ")")

  let ctx = UpstreamRunContext(cfg: cfg, gh: gh, clock: clock, repoRoot: repoRoot)
  var run: UpstreamRunState
  try:
    for u in units:
      var frame = UpstreamUnitFrame(unit: u, hasIssues: true)
      if upstreamAdmitUnit(ctx, run, frame):
        continue
      if upstreamLoadPrior(ctx, run, frame):
        continue
      if upstreamHandlePriorState(ctx, run, frame):
        continue
      if upstreamDuplicateGate(ctx, run, frame):
        continue
      if ctx.cfg.dryRun:
        upstreamRecordAttempt(frame, ctx, "dry-run",
          "READY preview — no external write performed")
        let title = composeIssueTitle(frame.facts, frame.unit.normalized)
        run.outcomes.add(UpstreamUnitOutcome(
          targetSymbol: frame.unit.targetSymbol,
          findingKey: frame.identity.findingKey,
          status: ursReady,
          detail: "READY (dry-run preview): " & title,
          requestedRepository: frame.facts.requestedRepository,
          resolvedRepository: frame.resolved))
        continue
      let bodyPrep = upstreamPrepareIssueBodyAndReady(ctx, frame)
      let created = upstreamCreateAndClassify(ctx, frame, bodyPrep.tmpBody,
        bodyPrep.title)
      upstreamPersistAndRecord(ctx, run, frame, created.receipt,
        frame.ledgerPath, created.receipt.blockedReason,
        created.receipt.issueNumber, created.receipt.issueUrl,
        created.detail)
  except UpstreamAbort as e:
    return err(e.msg)
  ok(run.outcomes)
# ---------------------------------------------------------------------------
# CLI surface
# ---------------------------------------------------------------------------

proc runUpstreamReportCli*(args: seq[string]; stateFilePath: string):
    Result[AxCommandCliResult, string] {.raises: [CatchableError],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## CLI surface for `ax report --upstream`, called from runReportCli after
  ## the shared --state-file resolution (single resolution authority).
  let flagsRes = parseUpstreamFlags(args)
  if flagsRes.isErr:
    return err(flagsRes.error)
  let flags = flagsRes.get()
  let statePath =
    if flags.stateFilePath.len > 0: flags.stateFilePath
    else: stateFilePath
  let repoRoot = findRepoRoot()
  if repoRoot.len == 0 or not fileExists(joinPath(repoRoot, ".axiom_root")):
    return err("ax report --upstream must be executed within an Axiom " &
      "repository worktree. Set AXIOM_ROOT env var or run from project root.")
  let cfg = UpstreamRunConfig(
    stateFilePath: statePath,
    repoRoot: repoRoot,
    ledgerDir: joinPath(repoRoot, ledgerDirRelative),
    dryRun: flags.dryRun,
    emitJson: flags.emitJson)
  let stateRes = loadReportProofState(statePath)
  if stateRes.isErr:
    return err("upstream report: " & stateRes.error)
  let stateJson = stateRes.get()
  let explainRes = explainDisplayReportability(stateJson)

  # `--explain`: read-only per-unit reportability inspection. No gh call, no
  # receipt write. Exit 0 only when at least one unit satisfies
  # isReportableUnit; otherwise the same fail-closed exit 3 as reporting.
  if flags.explain:
    if explainRes.isErr:
      return err("upstream report: " & explainRes.error)
    let explanation = explainRes.get()
    var outputJson = ""
    if flags.emitJson:
      var doc = reportabilityExplanationToJson(explanation)
      doc["dryRun"] = %flags.dryRun
      outputJson = $doc
    return ok(AxCommandCliResult(
      outputJson: outputJson,
      logLines: renderReportabilityExplanationLines(explanation),
      exitCode: (if explanation.reportableCount > 0: 0
                 else: exitCode(CliOutcome.INVALID_INPUT)),
      emitJson: flags.emitJson))

  # No reportable unit: the gate stays fail-closed (exit 3), but the
  # diagnosis now names the real blocking inputs instead of blaming
  # "UNKNOWN/NOT_DISPROVED". With --json the structured reportability block
  # is emitted on stdout (the per-unit isReportableUnit inputs); without
  # --json the detailed error goes through the error logger as before.
  if explainRes.isOk and explainRes.get().reportableCount == 0:
    let explanation = explainRes.get()
    if flags.emitJson:
      let doc = %*{
        "schemaVersion": upstreamResultSchemaVersion,
        "dryRun": flags.dryRun,
        "results": newJArray(),
        "reportability": reportabilityExplanationToJson(explanation),
        "error": buildNoReportableFindingError(stateJson)}
      return ok(AxCommandCliResult(
        outputJson: $doc,
        logLines: renderReportabilityExplanationLines(explanation),
        exitCode: exitCode(CliOutcome.INVALID_INPUT),
        emitJson: true))
    return err("upstream report: " & buildNoReportableFindingError(stateJson))

  let outcomesRes = runUpstreamReport(stateJson, cfg, liveGhAdapter, systemClock)
  if outcomesRes.isErr:
    return err(outcomesRes.error)
  let outcomes = outcomesRes.get()
  var logLines: seq[string] = @[]
  logLines.add("upstream report: " & $outcomes.len & " reportable finding(s)" &
    (if flags.dryRun: " (dry-run — no external write)" else: ""))
  for o in outcomes:
    var line = "  " & o.targetSymbol & " -> " & $o.status
    if o.issueUrl.len > 0:
      line.add(" " & o.issueUrl)
    if o.blockedReason.len > 0:
      line.add(" (" & o.blockedReason & ")")
    logLines.add(line)
  var outputJson = ""
  if flags.emitJson:
    var arr = newJArray()
    for o in outcomes:
      arr.add(unitOutcomeToJson(o))
    var doc = %*{
      "schemaVersion": upstreamResultSchemaVersion,
      "dryRun": flags.dryRun,
      "results": arr}
    if explainRes.isOk:
      doc["reportability"] = reportabilityExplanationToJson(explainRes.get())
    outputJson = $doc
  ok(AxCommandCliResult(
    outputJson: outputJson,
    logLines: logLines,
    exitCode: upstreamExitCode(outcomes),
    emitJson: flags.emitJson))

{.pop.}
