import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [CatchableError].}

## Report Engine — Business logic for `ax report`.
##
## Extracted from src/cli/report_cli.nim to decouple CLI flag parsing
## (Presentation) from proof-state analysis (Infrastructure).

import std/[algorithm, json, options, os, osproc, strutils, times]
import core/crypto/hash_kernel
import core/parsers/safe_parsers
import core/results
import core/trusted/stdlib_shield
import core/trusted/axiom_pragmas
import core/utils/constants
import core/utils/decision_algebra
import verification/accounting/execution_context
import verification/accounting/run_accounting
import verification/obligation/verification_decision_authority
import verification/semantic_set_derivation
import core/topology/topology_symbol_scanner
import core/topology/topology_types
# axiomIoBoundary

proc loadReportProofState*(stateFilePath: string; repoRoot: string = ""): Result[JsonNode, string] {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Load a proof-state JSON file and re-validate its recorded verdict against
  ## the CURRENT execution context before handing it out.
  ##
  ## A proof state is cache-derived state: it can be restored from a vault that
  ## outlived the run that produced it, and the file carries the run's own
  ## numbers — so reading it as-is would let a restored `[VERIFIED]` reach the
  ## verdict while the tree that would produce it fails. Read-time identity
  ## re-validation (execution_accounting_contract.md §15.3) is the gate: the
  ## state must carry the execution identity it was produced under AND that
  ## identity must equal the one measured now.
  ##
  ## Failure is NOT an error — the document is returned fail-closed by
  ## verification_decision_authority.evaluateRestoredStateRunOutcome: its
  ## REUSED-sourced units are demoted to PENDING, an anomaly is recorded, and
  ## the run verdict is re-decided there under §17 with the identity-binding
  ## precondition of §17.1. That authority — not this module — writes
  ## verdict/basis/gateVerdict; a state whose envelope cannot be bound reads
  ## INCONCLUSIVE even when it reused nothing, because an unbound identity can
  ## assert a satisfaction but never a PASS. Genuine fresh-execution rows are
  ## untouched, so a real fresh run still reads exactly as it recorded.
  ##
  ## The re-measurement is the IO half; the re-validation is a pure projection
  ## (revalidateRestoredStateIdentity) and the exit code stays the single §7
  ## run-exit rule over the summary — the verdict itself is carried by
  ## `runOutcome.gateVerdict`.
  if not fileExists(stateFilePath):
    return err("proof state not found: " & stateFilePath)
  var stateJson: JsonNode
  try:
    stateJson = parseFile(stateFilePath)
  except CatchableError as e:
    return err("failed to parse proof state: " & e.msg)
  # Fail-closed measurement: an unmeasurable context re-validates nothing, so a
  # catch here leaves the envelope unpinned and the state demoted below.
  let currentCtx = try: captureReuseVerificationContext(repoRoot)
                     except CatchableError: defaultReuseVerificationContext()
  let reval = revalidateRestoredStateIdentity(stateJson, currentCtx)
  # PR-C: an established STATE envelope is necessary but not sufficient for a
  # persisted REUSED satisfaction. The authority re-verifies each REUSED unit
  # against its persisted subject/reuseRecord (the cache-hit node report row
  # the reducer consumed); an established document with nothing demoted is
  # returned exactly as recorded, while unbound rows are demoted and re-decided
  # there — never in this module.
  ok(evaluateRestoredStateRunOutcome(stateJson, reval, currentCtx))

type RunSubjectStatus* = object
  matchesCurrent*: bool
  reasons*: seq[string]

func parseRunSubjectFields(n: JsonNode): tuple[ok: bool; commit, tree: string] {.raises: [].} =
  if n.isNil or n.kind != JObject:
    return
  if n{"schemaVersion"}.getStr("") != runSubjectSchema:
    return
  result.commit = n{"commit"}.getStr("")
  result.tree = n{"tree"}.getStr("")
  result.ok = isHexLen(result.commit, 40) and isHexLen(result.tree, 40)

func compareRunSubject*(recorded, current: JsonNode): RunSubjectStatus {.raises: [].} =
  ## Pure read-path comparison. A missing or malformed recorded subject never
  ## becomes a match; a missing current subject is an explicit unbound status.
  let recordedFields = parseRunSubjectFields(recorded)
  if recorded.isNil:
    result.reasons.add("state carries no run subject")
  elif not recordedFields.ok:
    result.reasons.add("state run subject is not a valid " & runSubjectSchema & " envelope")
  let currentFields = parseRunSubjectFields(current)
  if current.isNil:
    result.reasons.add("current run subject unmeasurable")
  elif not currentFields.ok:
    result.reasons.add("current run subject is not a valid " & runSubjectSchema & " envelope")
  if recordedFields.ok and currentFields.ok:
    if recordedFields.commit != currentFields.commit:
      result.reasons.add("run subject commit mismatch")
    if recordedFields.tree != currentFields.tree:
      result.reasons.add("run subject tree mismatch")
  result.matchesCurrent = result.reasons.len == 0

proc attachRunSubjectStatus*(state: JsonNode; repoRoot: string): JsonNode {.
  raises: [CatchableError], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Attach the read-path subject observation to a report document. The
  ## recorded subject stays untouched; the status carries the current measured
  ## subject and every reason it could not bind. Measurement failure is a
  ## reported UNBOUND state, not an exception that erases the rest of the report.
  var currentRes: Result[JsonNode, string]
  try:
    currentRes = captureRunSubject(repoRoot)
  except Exception as e:
    currentRes = Result[JsonNode, string](
      ok: false, err: "current run subject measurement failed: " & e.msg)
  let current =
    if currentRes.isOk: currentRes.get else: nil
  let comparison = compareRunSubject(state{"runSubject"}, current)
  var status = newJObject()
  status["matchesCurrent"] = %comparison.matchesCurrent
  var reasons = newJArray()
  for reason in comparison.reasons:
    reasons.add(%reason)
  if currentRes.isErr:
    reasons.add(%currentRes.error)
  status["reasons"] = reasons
  status["current"] = if current.isNil: newJNull() else: current
  state["subjectStatus"] = status
  state

func computeReportExitCode*(stateJson: JsonNode): int {.raises: [].} =
  ## Thin exit-axis projection over the single run-exit rule.
  ## THE RULE is core/utils/decision_algebra.projectRunOutcome — a missing or
  ## malformed summary is UNRESOLVED there (fail-closed), so this function does
  ## not re-check it. The 3-value → exit-code case below is an adapter only:
  ## src/verification/ may not import src/cli/ (data/import_rules.json), so the
  ## mapping is expressed as int instead of calling cli/cli_outcome.
  ##
  ## Identity re-validation is NOT re-derived here: it produced the document
  ## (see loadReportProofState) and is carried by `runOutcome.verdict` /
  ## `gateVerdict`. `summary` stays raw telemetry — a stale state leaves the
  ## counts it recorded and reports them, while the verdict beside them reads
  ## FAIL.
  case projectRunOutcome(stateJson)
  of OutcomeContinue: 0
  of OutcomeBlock, OutcomeUnresolved: 1
  else: 1

# ---------------------------------------------------------------------------
# Canonical external-subject CI result document (`axiom.ci-result.v1`)
#
# Contract: docs/spec/ci_result_contract.md. This is a PROJECTION of the
# canonical proof-state document after the same read-time re-validation
# (`loadReportProofState`) and run-subject re-binding
# (`attachRunSubjectStatus` + `applyRestoredStateSubjectBinding`) that
# `ax report` already performs. Verdict semantics are never re-implemented
# here: `runOutcome.verdict`/`gateVerdict`/`basis` come verbatim from the
# VDA-decided state block, and the exit-axis decision comes from
# `projectRunOutcome` (never `summary`/telemetry).
# ---------------------------------------------------------------------------

type
  CiResultFacts* = object
    ## Measured facts the CI result projection needs. The caller (CLI layer)
    ## supplies axiomVersion, binarySha256, subjectRoot; everything else is
    ## read from the already re-validated canonical proof-state document.
    axiomVersion*: string
    binarySha256*: string
    subjectRoot*: string

func jsonOrNull(v: JsonNode): JsonNode {.raises: [].} =
  if v.isNil: newJNull() else: v

func jsonStringOrNull(s: string): JsonNode {.raises: [].} =
  if s.len > 0: %s else: newJNull()

func ciResultStateProblem(stateJson: JsonNode): string {.raises: [].} =
  ## Fail-closed shape gate on the canonical proof-state document before it
  ## is projected into the CI result. Returns "" when the document is a valid
  ## `axiom.report.v1` state carrying the VDA-decided runOutcome block and the
  ## execution identity envelope; otherwise a machine-readable reason.
  if stateJson.isNil or stateJson.kind != JObject:
    return "proof state document is not a JSON object"
  let schemaVersion = stateJson{"schemaVersion"}
  if schemaVersion.isNil or schemaVersion.kind != JString:
    return "proof state carries no schemaVersion"
  if schemaVersion.getStr("") != axiomReportSchemaVersion:
    return "proof state schemaVersion '" & schemaVersion.getStr("") &
      "' != contract '" & axiomReportSchemaVersion & "'"
  let runOutcome = stateJson{"runOutcome"}
  if runOutcome.isNil or runOutcome.kind != JObject:
    return "proof state carries no runOutcome block"
  let verdict = runOutcome{"verdict"}
  if verdict.isNil or verdict.kind != JString or
      verdict.getStr("") notin ["PASS", "FAIL", "BLOCKED", "INCONCLUSIVE"]:
    return "proof state runOutcome.verdict is missing or not in the canonical vocabulary"
  let gateVerdict = runOutcome{"gateVerdict"}
  if gateVerdict.isNil or gateVerdict.kind != JString:
    return "proof state runOutcome.gateVerdict is missing"
  let identity = stateJson{executionIdentityKey}
  if identity.isNil or identity.kind != JObject:
    return "proof state carries no execution identity envelope"
  let digest = stateJson{"canonicalRunDigest"}
  if digest.isNil or digest.kind != JString or not isHexLen(digest.getStr(""), 64):
    return "proof state canonicalRunDigest is missing or not 64-hex"
  ""

func ciResultSubjectView(stateJson: JsonNode): JsonNode {.raises: [].} =
  ## Canonical subject identity block of the CI result: the measured
  ## runSubject (when present), the per-mode subjectBinding record (when the
  ## run came from --proposals), and the proposals metadata (when present).
  let binding = stateJson{"subjectBinding"}
  let proposals = stateJson{"proposals"}
  var declaredRepo = ""
  var declaredCommit = ""
  if not binding.isNil and binding.kind == JObject:
    declaredRepo = binding{"declared"}{"repository"}.getStr("")
    declaredCommit = binding{"declared"}{"commit"}.getStr("")
  elif not proposals.isNil and proposals.kind == JObject:
    declaredRepo = proposals{"declaredSubject"}{"repository"}.getStr("")
    declaredCommit = proposals{"declaredSubject"}{"commit"}.getStr("")
  let runSubject = stateJson{"runSubject"}
  var repository = ""
  var commit = ""
  var tree = ""
  if not binding.isNil and binding.kind == JObject:
    repository = binding{"measured"}{"repository"}.getStr("")
    commit = binding{"measured"}{"commit"}.getStr("")
    tree = binding{"measured"}{"tree"}.getStr("")
  if commit.len == 0 and not runSubject.isNil and runSubject.kind == JObject:
    commit = runSubject{"commit"}.getStr("")
    tree = runSubject{"tree"}.getStr("")
    if repository.len == 0 and not binding.isNil and binding.kind == JObject:
      repository = binding{"declared"}{"repository"}.getStr("")
  var repoNode = jsonStringOrNull(repository)
  if not binding.isNil and binding.kind == JObject:
    repoNode = jsonOrNull(binding{"measured"}{"repository"})
  %*{
    "repository": repoNode,
    "commit": jsonStringOrNull(commit),
    "tree": jsonStringOrNull(tree),
    "declared": {
      "repository": jsonStringOrNull(declaredRepo),
      "commit": jsonStringOrNull(declaredCommit)
    },
    "bindingMode": (if not binding.isNil and binding.kind == JObject:
                      jsonOrNull(binding{"mode"}) else: newJNull()),
    "subjectBinding": jsonOrNull(binding),
    "proposals": jsonOrNull(proposals)
  }

# ---------------------------------------------------------------------------
# P6 — Optional Core-resolved diagnostics (axiom.ci-diagnostics.v1)
#
# Contract: docs/spec/ci_result_contract.md §3.8. This is a pure, fail-closed
# projection of the VDA-decided state plus a read-only resolution of each
# governed unit's declaration location against the MEASURED subject checkout
# bytes (subjectBlob digest bound). Diagnostics are non-authority: they never
# enter runOutcome, exit or subjectStatus decisions.
# ---------------------------------------------------------------------------

const
  ciDiagnosticsSchemaVersion* = "axiom.ci-diagnostics.v1"
  ciDiagnosticsMaxItems* = 100
  ciDiagnosticMessageMaxLen* = 400

func ciDiagnosticSanitize(s: string; maxLen: int = ciDiagnosticMessageMaxLen): string {.raises: [].} =
  ## Single-line deterministic text: control characters become a space and the
  ## result is capped at maxLen characters.
  result = ""
  for ch in s:
    let o = ord(ch)
    if o < 0x20 or o == 0x7f:
      result.add(' ')
    else:
      result.add(ch)
    if result.len >= maxLen:
      break

func ciDiagnosticSeverity(code: string): string {.raises: [].} =
  ## Fixed Core severity pairing for the closed code vocabulary.
  if code == "unit.disproved": "error"
  elif code == "unit.verified": "info"
  else: "warning"

func ciSafeRelativeModulePath(path: string): bool {.raises: [].} =
  ## Safe workspace-relative path: non-empty, no leading '/', no backslash, no
  ## NUL, no empty/'.'/'..' segments, and a '.nim' module suffix (v1 resolves
  ## Nim modules only; other languages fail closed to a null location).
  if path.len == 0 or path[0] == '/' or '\\' in path or '\0' in path:
    return false
  if not path.endsWith(".nim"):
    return false
  for seg in path.split('/'):
    if seg.len == 0 or seg == "." or seg == "..":
      return false
  let name = path.split('/')[^1]
  name.len > ".nim".len

func ciNormalizedAbsolute(path: string): string {.raises: [].} =
  ## Lexical normalization: collapse '/' runs, resolve '.' and '..' segments.
  let raw = path.replace('\\', '/')
  let rooted = raw.startsWith("/")
  var stack: seq[string] = @[]
  for seg in raw.split('/'):
    if seg.len == 0 or seg == ".":
      continue
    elif seg == "..":
      if stack.len > 0 and stack[^1] != "..":
        discard stack.pop()
      elif not rooted:
        stack.add("..")
    else:
      stack.add(seg)
  result = (if rooted: "/" else: "") & stack.join("/")

proc ciSymlinkComponent(subjectRoot, relPath: string): bool {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## True when any existing path component of relPath under subjectRoot is a
  ## symbolic link (a resolution must never leave the measured checkout).
  var cur = subjectRoot
  for seg in relPath.split('/'):
    cur = cur / seg
    try:
      let info = getFileInfo(cur, followSymlink = false)
      if info.kind in {pcLinkToFile, pcLinkToDir}:
        return true
    except CatchableError:
      return true
  false

proc ciResolveUnitLocation(subjectRoot, unit, expectedBlob: string;
    subjectMatchesCurrent: bool): JsonNode {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Resolve one governed unit's declaration location from the measured
  ## checkout bytes. Every precondition fails closed to JSON null (the item is
  ## still emitted): matching current subject identity, a safe relative .nim
  ## module path, a regular non-symlink file inside the subject root, a
  ## measured SHA-256 equal to the recorded subjectBlob digest, and exactly one
  ## scanner symbol match with a 1-based declaration/body-end range. Declared
  ## source_location/sourceLines are never consulted here.
  if not subjectMatchesCurrent or subjectRoot.len == 0:
    return newJNull()
  if expectedBlob.len != 64:
    return newJNull()
  for ch in expectedBlob:
    if ch notin {'0'..'9', 'a'..'f'}:
      return newJNull()
  let sep = unit.find("::")
  if sep <= 0 or sep + 2 >= unit.len:
    return newJNull()
  let modulePath = unit[0 ..< sep]
  let symbol = unit[sep + 2 .. ^1]
  if symbol.len == 0 or "::" in symbol:
    return newJNull()
  if not ciSafeRelativeModulePath(modulePath):
    return newJNull()
  let rootAbs = ciNormalizedAbsolute(absolutePath(subjectRoot))
  let full = ciNormalizedAbsolute(absolutePath(subjectRoot / modulePath))
  if full.len <= rootAbs.len or not full.startsWith(rootAbs & "/"):
    return newJNull()
  if ciSymlinkComponent(subjectRoot, modulePath):
    return newJNull()
  var content = ""
  try:
    let info = getFileInfo(full, followSymlink = false)
    if info.kind != pcFile:
      return newJNull()
    content = readFile(full)
  except CatchableError:
    return newJNull()
  if sha256Hex(content) != expectedBlob:
    return newJNull()
  var matches: seq[TopologySymbol] = @[]
  for sym in scanTopologySource(modulePath, content):
    if sym.functionName == symbol:
      matches.add(sym)
  if matches.len != 1:
    return newJNull()
  let line = matches[0].declarationLine
  var endLine = matches[0].bodyEndLine
  if endLine < line:
    endLine = line
  if line < 1:
    return newJNull()
  %*{
    "file": modulePath,
    "line": line,
    "endLine": endLine,
    "symbol": symbol,
    "blobSha256": expectedBlob
  }

proc buildCiDiagnostics*(stateJson: JsonNode; subjectRoot: string;
    runOutcome, subjectStatus: JsonNode): JsonNode {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Build the optional `diagnostics` block (§3.8). Returns nil when the state
  ## carries no governed unit. Pure projection: no timestamps, run IDs or
  ## absolute paths; items sorted by unit and capped at ciDiagnosticsMaxItems.
  if stateJson.isNil or stateJson.kind != JObject:
    return nil
  var unitSeen: seq[string] = @[]
  let findingEvidence = stateJson{"findingEvidence"}
  if not findingEvidence.isNil and findingEvidence.kind == JObject:
    for unit, _ in findingEvidence:
      if unit.len > 0 and unit notin unitSeen:
        unitSeen.add(unit)
  let display = stateJson{"display"}
  if not display.isNil and display.kind == JObject:
    let units = display{"units"}
    if not units.isNil and units.kind == JArray:
      for u in units:
        if u.isNil or u.kind != JObject:
          continue
        let unit = u{"targetSymbol"}.getStr("")
        if unit.len > 0 and unit notin unitSeen:
          unitSeen.add(unit)
  if unitSeen.len == 0:
    return nil
  unitSeen.sort()
  let verdict = runOutcome{"verdict"}.getStr("")
  let matchesCurrent = subjectStatus{"matchesCurrent"}.getBool(false)
  var items = newJArray()
  for unit in unitSeen:
    let ev = findingEvidence{unit}
    let evObj = (not ev.isNil and ev.kind == JObject)
    let machineEstablished = evObj and ev{"machineEstablished"}.getBool(false)
    let claimOutcome = ciDiagnosticSanitize(
      if evObj: ev{"claimOutcome"}.getStr("") else: "", 80)
    let rowStatus = ciDiagnosticSanitize(
      if evObj: ev{"rowStatus"}.getStr("") else: "", 80)
    let subjectBlob = if evObj: ev{"subjectBlob"}.getStr("") else: ""
    let unitText = ciDiagnosticSanitize(unit)
    let verdictText = ciDiagnosticSanitize(verdict, 40)
    var code = "unit.unresolved"
    var message = ""
    if machineEstablished:
      code = "unit.disproved"
      message = "Axiom unit " & unitText & ": disproof established (run verdict " &
        verdictText & "; claimOutcome=" & claimOutcome & ", rowStatus=" &
        rowStatus & ", machineEstablished=true)"
    elif verdict == "PASS":
      code = "unit.verified"
      message = "Axiom unit " & unitText & ": verified under canonical PASS (" &
        "run verdict PASS; claimOutcome=" & claimOutcome & ", rowStatus=" &
        rowStatus & ", machineEstablished=false)"
    else:
      code = "unit.unresolved"
      message = "Axiom unit " & unitText & ": verification unresolved (run verdict " &
        verdictText & "; claimOutcome=" & claimOutcome & ", rowStatus=" &
        rowStatus & ", machineEstablished=false)"
    let location = ciResolveUnitLocation(subjectRoot, unit, subjectBlob,
      matchesCurrent)
    items.add(%*{
      "unit": unit,
      "code": code,
      "severity": ciDiagnosticSeverity(code),
      "message": ciDiagnosticSanitize(message),
      "location": location
    })
  let total = items.len
  var capped = newJArray()
  for i in 0 ..< min(total, ciDiagnosticsMaxItems):
    capped.add(items[i])
  %*{
    "schemaVersion": ciDiagnosticsSchemaVersion,
    "totalCount": total,
    "truncated": total > ciDiagnosticsMaxItems,
    "items": capped,
  }


proc buildCiResultDocument*(stateFilePath: string; facts: CiResultFacts): Result[JsonNode, string] {.
    raises: [CatchableError], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Build the canonical CI result document from a persisted proof state.
  ## Lookup/validation failures return err (the CLI maps them to INVALID_INPUT
  ## exit 3; they are NOT verification results). A valid state always yields a
  ## document; the verification axis is carried by `runOutcome`/`gateVerdict`
  ## and the document's `exitCode` projection.
  let subjectRoot = if facts.subjectRoot.len > 0: absolutePath(facts.subjectRoot) else: ""
  var stateRes: Result[JsonNode, string]
  try:
    stateRes = loadReportProofState(stateFilePath, subjectRoot)
  except CatchableError as e:
    return err("proof state load failed: " & e.msg)
  if stateRes.isErr:
    return err(stateRes.error)
  let stateJson = stateRes.get
  let shapeProblem = ciResultStateProblem(stateJson)
  if shapeProblem.len > 0:
    return err("ci-result rejected proof state (fail-closed): " & shapeProblem)
  # Run-subject read-path admission (VDA §17.2): current identity is measured
  # at the subject checkout when one was supplied; without a subject root the
  # read-path cannot re-bind and the state's PASS is demoted fail-closed
  # inside the authority (never re-derived here).
  var subjectBound = false
  var subjectStatus: JsonNode = newJNull()
  if subjectRoot.len > 0:
    let statusRes = try: attachRunSubjectStatus(stateJson, subjectRoot)
                    except CatchableError:
                      var s = newJObject()
                      s["matchesCurrent"] = %false
                      s["reasons"] = %*["current run subject measurement failed"]
                      s["current"] = newJNull()
                      stateJson["subjectStatus"] = s
                      s
    # statusRes IS stateJson (attachRunSubjectStatus returns the mutated state
    # and writes stateJson["subjectStatus"]); read the bound flag from it.
    discard statusRes
    subjectBound = stateJson{"subjectStatus"}{"matchesCurrent"}.getBool(false)
  else:
    var s = newJObject()
    s["matchesCurrent"] = %false
    s["reasons"] = %*["no subject root supplied for current-identity re-measurement"]
    s["current"] = newJNull()
    stateJson["subjectStatus"] = s
  let rebound = applyRestoredStateSubjectBinding(stateJson, subjectBound)
  subjectStatus = stateJson{"subjectStatus"}
  let runOutcome = rebound{"runOutcome"}
  let exitAxis = projectRunOutcome(stateJson)
  # Same 3-value projection as computeReportExitCode (adapter only; no second
  # exit rule). Expressed as if/else so this projection adds no case dispatch.
  let exitCode = if exitAxis == OutcomeContinue: 0 else: 1
  let executionStatus = %*{
    "planComplete": runOutcome{"planComplete"},
    "executionComplete": runOutcome{"executionComplete"},
    "verificationComplete": runOutcome{"verificationComplete"}
  }
  let binarySha = facts.binarySha256.strip()
  var doc = %*{
    "schemaVersion": ciResultSchemaVersion,
    "producer": {
      "name": "ax",
      "axiomVersion": facts.axiomVersion,
      "binarySha256": jsonStringOrNull(binarySha)
    },
    "state": {
      "schemaVersion": stateJson{"schemaVersion"},
      "canonicalRunDigest": stateJson{"canonicalRunDigest"}
    },
    "subject": ciResultSubjectView(stateJson),
    "runOutcome": %*{
      "verdict": runOutcome{"verdict"},
      "basis": runOutcome{"basis"},
      "evidenceClass": runOutcome{"evidenceClass"},
      "gateVerdict": runOutcome{"gateVerdict"},
      "planComplete": runOutcome{"planComplete"},
      "executionComplete": runOutcome{"executionComplete"},
      "verificationComplete": runOutcome{"verificationComplete"},
      "reuseConditions": runOutcome{"reuseConditions"}
    },
    "executionIdentity": stateJson{executionIdentityKey},
    "subjectStatus": subjectStatus,
    "exit": {
      "axis": exitAxis,
      "exitCode": exitCode
    }
  }
  if runOutcome.hasKey("readTimeRevalidation"):
    doc["runOutcome"]["readTimeRevalidation"] = runOutcome{"readTimeRevalidation"}
  if runOutcome.hasKey("differential"):
    doc["runOutcome"]["differential"] = runOutcome{"differential"}
  if not stateJson{"display"}.isNil:
    doc["display"] = stateJson{"display"}
  if not stateJson{"claimOutputs"}.isNil:
    doc["claimOutputs"] = stateJson{"claimOutputs"}
  if not stateJson{"proposals"}.isNil and stateJson{"proposals"}.kind == JObject:
    doc["proposals"] = stateJson{"proposals"}
  let diagnostics = buildCiDiagnostics(stateJson, subjectRoot, runOutcome,
    subjectStatus)
  if not diagnostics.isNil:
    doc["diagnostics"] = diagnostics
  ok(doc)


# ---------------------------------------------------------------------------
# Upstream reporting logic (moved from cli/upstream_report_cli.nim)
# ---------------------------------------------------------------------------

const
  bugVerdictDisplaySchemaVersionV3* = "bug-verdict-display-v3"
    ## Consumption-side closed spelling (docs/spec/upstream_reporting_contract.md).
    ## The producer lives in the display projection; this module only reads v3
    ## and fails closed on anything else.
  upstreamReceiptSchemaVersionV1* = "upstream-report-receipt-v1"
    ## Legacy receipt schema (Section 10) - read-only migration source; never written.
  upstreamReceiptSchemaVersion* = "upstream-report-receipt-v2"
  upstreamResultSchemaVersion* = "upstream-report-cli-result-v2"
  upstreamReportabilitySchemaVersion* = "upstream-reportability-v1"
    ## Per-unit reportability diagnosis (`--explain` / the `reportability` JSON
    ## member) — shows the exact `isReportableUnit` inputs and blocked reasons;
    ## it never reports and never weakens the gate.
  groundsDirRelative* = "data/bug_attribution"
  ledgerDirRelative* = "data/upstream_reports"
  defaultIssueSections* = @["Problem", "Impact", "To reproduce", "Expected behavior"]
  blocked403* = "403-permission-or-interaction-limit"
  blocked403RateLimited* = "403-rate-limit-transient-restriction"
  blocked429* = "429-rate-limit-transient-restriction"
  blocked404* = "404-target-unresolvable"
  blocked410* = "410-issues-disabled"
  blockedGhAuth* = "gh-auth"
  blockedDupCheck* = "duplicate-check-unavailable"
  blockedRepoResolution* = "repo-resolution-unresolved"
  blockedEvidenceMissing* = "finding-evidence-missing"
    ## Section 11: the common four evidence elements are a reporting precondition -
    ## a reportable-attribution unit without a findingEvidence block never
    ## reaches READY (its counterexample is honestly recorded as empty).
  blockedEvidenceEmpty* = "counterexample-empty"
    ## findingEvidence present but its counterexample lines carry no
    ## `input.<key>=<value>` bindings - same Section 11 precondition, same gate.
  blockedLegacyAmbiguous* = "legacy-receipt-identity-ambiguous"
    ## Section 6: more than one legacy receipt matches the identity triple - the
    ## migration is fail-closed BLOCKED until a human removes the ambiguity
    ## source; it re-derives every run (the original v1 files stay immutable).
  failedConfirmed* = "submission-failed-confirmed-non-creation"
  failedRemoteUnverifiable* = "remote-state-unverifiable"
  failedReadyPersist* = "ready-receipt-persist-failed"
  failedLegacyPersist* = "legacy-migration-receipt-persist-failed"
  reconciliationLedgerUnverifiable* = "ledger-submission-unverifiable"

# ---------------------------------------------------------------------------
# Types
# ---------------------------------------------------------------------------

type
  UpstreamReportStatus* = enum
    ursReady = "READY"
    ursSubmitted = "SUBMITTED"
    ursDuplicate = "DUPLICATE"
    ursBlocked = "BLOCKED"
    ursFailed = "FAILED"
    ursReconciliationRequired = "RECONCILIATION_REQUIRED"

  GhOutcomeKind* = enum
    gokOk
    gokGhMissing
    gokAuth
    gokHttp403
    gokHttp404
    gokHttp410
    gokHttp429      ## Section 8: rate limited (primary/secondary) - transient
                    ## restriction (BLOCKED), never confirmed non-creation
    gokRejected     ## other 4xx - client rejected, confirmed non-creation
    gokTimeout      ## timeout / deadline tokens - creation state unknown
    gokAmbiguous    ## anything else non-zero - creation state unknown

  GhResult* = object
    exitCode*: int
    output*: string   ## merged stdout+stderr (execCmdEx semantics)

  GhAdapter* = proc (command: string): GhResult
    ## The injected `gh` boundary. Production wires `liveGhAdapter`; tests
    ## inject a scripted mock (no network in tests).

  Clock* = proc (): string

  UpstreamAttempt* = object
    ts*: string
    phase*: string
    outcome*: string
    candidateUrl*: string  ## tentative issue URL from an ambiguous create -
                           ## the NEXT run's direct `gh issue view` recovery input

  UpstreamReceipt* = object
    schemaVersion*: string
    findingKey*: string
      ## Section 4: SHA-256 of the canonical identity triple - the ledger filename
      ## and the issue-body anchor; counterexample-independent (v2).
    evidenceDigest*: string
      ## Section 4: SHA-256 of the evidence projection - changes as evidence is
      ## reinforced; findingKey stays invariant.
    legacyFingerprints*: seq[string]
      ## Section 4/Section 6: the v1 reportFingerprint value(s) inherited at migration -
      ## the re-linking record for issues created before v2.
    status*: UpstreamReportStatus
    propositionVerdict*: string
    requirementSourceStatus*: string
    bugAttribution*: string
    requestedRepository*: string
    resolvedRepository*: string
    commit*: string
    module*: string
    symbol*: string
    blobSha256*: string
    specId*: string
    ruleId*: string
    ruleVersion*: string
    specRelPath*: string
    canonicalSpecIrDigest*: string
    normalized*: seq[string]
    rawQuartet*: seq[string]
    issueNumber*: int
    issueUrl*: string
    blockedReason*: string
    attempts*: seq[UpstreamAttempt]
    submittedAt*: string

  FindingEvidence* = object
    ## The state document's canonical evidence block for one unit
    ## (root key "findingEvidence", keyed by targetSymbol) - the reporter
    ## consumes THIS as the canonical counterexample/subject-pin evidence;
    ## display-unit reverse parsing is no longer an evidence source.
    claimOutcome*: string
    rowStatus*: string
    machineVerdict*: string
    machineEstablished*: bool
    counterExampleRaw*: seq[string]
    quartetPayloadDigest*: string
    subjectCommit*: string
    subjectBlob*: string

  FindingIdentity* = object
    ## The per-unit v2 identity the whole pipeline keys on: the findingKey
    ## (ledger filename + body anchor), the evidenceDigest (evidence
    ## integrity projection), and the legacy v1 fingerprints (migration
    ## record - folded in from the matched legacy receipt / prior v2 receipt).
    findingKey*: string
    evidenceDigest*: string
    legacyFingerprints*: seq[string]

  ReportableUnit* = object
    targetSymbol*: string
    bugAttribution*: string
    propositionVerdict*: string
    requirementSourceStatus*: string
    uncertaintyKinds*: seq[string]
    machineStates*: seq[string]
    groundsRefs*: seq[string]
    ruleJudgment*: string
    groundsValidation*: string
    displayInputDigest*: string
    evidenceMissing*: bool
      ## true when the state document carries no findingEvidence block for
      ## this unit - the counterexample is then honestly empty and the Section 11
      ## gate blocks READY (never a blind report).
    claimOutcome*: string
    rowStatus*: string
    machineVerdict*: string
    machineEstablished*: bool
    subjectCommit*: string
    subjectBlob*: string
    specId*: string
    specRelPath*: string
    normalized*: seq[string]
      ## the findingEvidence counterExample lines normalized into the
      ## key-sorted, deduped `input.<key>=<value>` binding list
    rawQuartet*: seq[string]
      ## the findingEvidence counterExample lines, in document order
    quartetPayloadDigest*: string

  OverlayFacts* = object
    ## Deterministic projection of the committed spec overlay - the law
    ## content stays DATA here (the reporter hardcodes no proposition content).
    requestedRepository*: string
    commit*: string
    moduleName*: string
    symbol*: string
    blobSha256*: string
    specId*: string
    ruleId*: string
    ruleVersion*: string
    clauses*: seq[string]
    carrierNames*: seq[string]
    defectCarrier*: string
    lawClause*: string
    actualClause*: string

  UpstreamRunConfig* = object
    stateFilePath*: string
    repoRoot*: string
    ledgerDir*: string
    dryRun*: bool
    emitJson*: bool

  UpstreamUnitOutcome* = object
    targetSymbol*: string
    findingKey*: string
    status*: UpstreamReportStatus
    blockedReason*: string
    detail*: string
    issueNumber*: int
    issueUrl*: string
    requestedRepository*: string
    resolvedRepository*: string

  UpstreamCliFlags* = object
    stateFilePath*: string
    dryRun*: bool
    emitJson*: bool
    explain*: bool

  UnitReportability* = object
    ## One display unit's §11 reportability diagnosis — the exact two
    ## `isReportableUnit` inputs (bugAttribution, propositionVerdict) plus
    ## the attribution context (requirementSourceStatus, groundsValidation,
    ## groundsRefs, uncertaintyKinds) and the blocked reasons. Pure projection
    ## over the persisted display block — never fabricates a missing record.
    targetSymbol*: string
    specId*: string
    specRelPath*: string
    bugAttribution*: string
    propositionVerdict*: string
    requirementSourceStatus*: string
    ruleJudgment*: string
    groundsValidation*: string
    displayInputDigest*: string
    uncertaintyKinds*: seq[string]
    groundsRefs*: seq[string]
    groundsRecordPath*: string
    reportable*: bool
    blockedBy*: seq[string]
    detail*: string
    findingEvidence*: JsonNode

  ReportabilityExplanation* = object
    totalUnits*: int
    reportableCount*: int
    units*: seq[UnitReportability]


func shellQuote*(s: string): string {.raises: [].} =
  ## POSIX single-quote shell quoting (execCmdEx evaluates through the shell).
  "'" & s.replace("'", "'\\''") & "'"


func excerptOf*(s: string; maxLen: int = 200): string {.raises: [].} =
  ## Single-line bounded excerpt - receipts never embed full gh payloads.
  let flat = s.replace("\r", " ").replace("\n", " ").strip()
  if flat.len <= maxLen:
    flat
  else:
    flat[0 ..< maxLen] & "..."


func allIn*(s: string; cs: set[char]): bool {.raises: [].} =
  for c in s:
    if c notin cs:
      return false
  true


func jsonSeqOfStrings*(n: JsonNode): seq[string] {.raises: [].} =
  result = @[]
  if not n.isNil and n.kind == JArray:
    for v in n.items:
      if v.kind == JString:
        result.add(v.getStr())


func extractOwnerRepo*(repositoryDescriptor: string): string {.raises: [].} =
  ## First `owner/repo` token in the overlay's descriptive repository string
  ## (e.g. "status-im/nim-libp2p (local READ-ONLY clone /home/x; origin
  ## iftech/nim-libp2p fork of status-im/nim-libp2p)" -> "status-im/nim-libp2p").
  ## The token charset is restricted so the extracted value is always
  ## shell-safe and unambiguous (multi-slash path tokens are rejected).
  const ownerChars = {'A'..'Z', 'a'..'z', '0'..'9', '_', '.', '-'}
  for tok in repositoryDescriptor.split({' ', '\t', '(', ')', ';', ','}):
    let slash = tok.find('/')
    if slash <= 0 or slash == tok.len - 1:
      continue
    if allIn(tok, ownerChars + {'/'}):
      return tok
  ""


func safeSpecRelPath*(rel: string): bool {.raises: [].} =
  ## The overlay path must stay inside config/spec (no traversal, no escapes).
  if rel.len == 0 or rel.startsWith("/") or rel.contains("\\"):
    return false
  for part in rel.split('/'):
    if part == "..":
      return false
  true


func extractInputBindings*(line: string): seq[string] {.raises: [].} =
  ## `input.<key>=<value>` tokens from one counterexample/quartet line.
  const stopChars = {' ', '\t', '\n', '\r', ',', '"', ')', ']', ';', '\''}
  const keyChars = {'A'..'Z', 'a'..'z', '0'..'9', '_', '.', '-'}
  result = @[]
  var i = 0
  while true:
    let p = line.find("input.", i)
    if p < 0:
      return
    var j = p + "input.".len
    var key = ""
    while j < line.len and line[j] in keyChars:
      key.add(line[j])
      inc j
    if key.len > 0 and j < line.len and line[j] == '=':
      var k = j + 1
      var value = ""
      while k < line.len and line[k] notin stopChars:
        value.add(line[k])
        inc k
      if value.len > 0:
        result.add(key & "=" & value)
        i = k
        continue
    i = p + "input.".len


func normalizeEvidenceCounterexample*(lines: seq[string]): tuple[
    normalized: seq[string]; raw: seq[string]] {.raises: [].} =
  ## The findingEvidence `counterExample` lines -> the key-sorted, deduped
  ## `input.<key>=<value>` binding list (the evidenceDigest/receipt's
  ## counterexample input) plus the raw source lines in document order (the
  ## receipt's rawQuartet). Lines without bindings are dropped from
  ## `normalized` but kept in `raw` - never silently rewritten.
  for line in lines:
    let bindings = extractInputBindings(line)
    if bindings.len > 0:
      result.raw.add(line)
      for b in bindings:
        if b notin result.normalized:
          result.normalized.add(b)
  result.normalized.sort(cmp)


func bindingKey*(binding: string): string {.raises: [].} =
  let eq = binding.find('=')
  if eq > 0:
    binding[0 ..< eq]
  else:
    ""


func bindingValue*(binding: string): string {.raises: [].} =
  let eq = binding.find('=')
  if eq > 0:
    binding[eq + 1 ..< binding.len]
  else:
    ""


func isReportableUnit*(bugAttribution, propositionVerdict: string): bool {.raises: [].} =
  ## UNKNOWN / NOT_DISPROVED units are never reported upstream (contract).
  (bugAttribution == "BUG_FOUND" or bugAttribution == "BUG_SUSPECTED") and
    propositionVerdict == "DISPROVED"


func parseFindingEvidence*(node: JsonNode): Result[FindingEvidence, string] {.raises: [].} =
  ## One unit's canonical evidence entry: `stateJson.findingEvidence[<targetSymbol>]`
  ## with the fixed producer interface (claimOutcome, rowStatus, machineVerdict,
  ## machineEstablished, counterExample, quartetPayloadDigest, subjectCommit,
  ## subjectBlob). Shape violations fail closed - the evidence block is the
  ## reporting precondition (Section 11), never guessed around.
  if node.isNil or node.kind != JObject:
    return err("findingEvidence entry is not a JSON object")
  let cxNode = node{"counterExample"}
  if not cxNode.isNil and cxNode.kind != JArray:
    return err("findingEvidence.counterExample is not an array")
  let meNode = node{"machineEstablished"}
  if not meNode.isNil and meNode.kind != JBool:
    return err("findingEvidence.machineEstablished is not a boolean")
  ok(FindingEvidence(
    claimOutcome: node{"claimOutcome"}.getStr(""),
    rowStatus: node{"rowStatus"}.getStr(""),
    machineVerdict: node{"machineVerdict"}.getStr(""),
    machineEstablished: (if meNode.isNil: false else: meNode.getBool()),
    counterExampleRaw: jsonSeqOfStrings(cxNode),
    quartetPayloadDigest: node{"quartetPayloadDigest"}.getStr(""),
    subjectCommit: node{"subjectCommit"}.getStr(""),
    subjectBlob: node{"subjectBlob"}.getStr("")))


func parseReportableUnit*(unitNode: JsonNode): ReportableUnit {.raises: [].} =
  ## The display unit's attribution/proposition fields. The counterexample and
  ## the subject pin are NOT read here - they arrive only through the state
  ## document's findingEvidence block (merged in selectReportableUnits).
  ReportableUnit(
    targetSymbol: unitNode{"targetSymbol"}.getStr(""),
    bugAttribution: unitNode{"bugAttribution"}.getStr(""),
    propositionVerdict: unitNode{"propositionVerdict"}.getStr(""),
    requirementSourceStatus: unitNode{"requirementSourceStatus"}.getStr(""),
    uncertaintyKinds: jsonSeqOfStrings(unitNode{"uncertaintyKinds"}),
    machineStates: jsonSeqOfStrings(unitNode{"machineStates"}),
    groundsRefs: jsonSeqOfStrings(unitNode{"groundsRefs"}),
    ruleJudgment: unitNode{"ruleJudgment"}.getStr(""),
    groundsValidation: unitNode{"groundsValidation"}.getStr(""),
    displayInputDigest: unitNode{"displayInputDigest"}.getStr(""),
    specId: unitNode{"adoptedSpecRef"}{"specId"}.getStr(""),
    specRelPath: unitNode{"adoptedSpecRef"}{"specRelPath"}.getStr(""))


func selectDisplayBlock*(stateJson: JsonNode): Result[JsonNode, string] {.raises: [].} =
  ## The persisted display block: `reportJson.display` (the writer's
  ## placement), with the root-level `display` accepted as the same
  ## contract's historical placement. Neither -> fail-closed error.
  if stateJson.isNil or stateJson.kind != JObject:
    return err("proof state is not a JSON object")
  let nested = stateJson{"reportJson"}{"display"}
  if not nested.isNil and nested.kind == JObject:
    return ok(nested)
  let flat = stateJson{"display"}
  if not flat.isNil and flat.kind == JObject:
    return ok(flat)
  err("missing reportJson.display block (fail-closed)")


func quotedValue(s: string): string {.raises: [].} =
  "\"" & s.replace("\"", "'") & "\""

func blockedReasonList(blockedBy: seq[string]): string {.raises: [].} =
  result = ""
  for i, b in blockedBy:
    if i > 0: result.add("; ")
    result.add(b)

const
  explainPredicate* = "(bugAttribution == \"BUG_FOUND\" or bugAttribution == " &
    "\"BUG_SUSPECTED\") and propositionVerdict == \"DISPROVED\""

func findingEvidenceSummary(stateJson: JsonNode; targetSymbol: string): JsonNode {.raises: [].} =
  ## Compact summary of one unit's findingEvidence block for the diagnosis
  ## (existence, claim/machine facts, counterexample binding count, and the
  ## §11 evidence-gate outcome). Never fabricates missing evidence.
  result = newJObject()
  result["present"] = %false
  if targetSymbol.len == 0:
    result["blockedReason"] = %blockedEvidenceMissing
    return
  let evNode = stateJson{"findingEvidence"}{targetSymbol}
  if evNode.isNil:
    result["blockedReason"] = %blockedEvidenceMissing
    return
  result["present"] = %true
  if evNode.kind != JObject:
    result["malformed"] = %"findingEvidence entry is not a JSON object"
    result["blockedReason"] = %blockedEvidenceMissing
    return
  let parsed = parseFindingEvidence(evNode)
  if parsed.isErr:
    result["malformed"] = %parsed.error
    result["blockedReason"] = %blockedEvidenceMissing
    return
  let ev = parsed.get()
  let (norm, raw) = normalizeEvidenceCounterexample(ev.counterExampleRaw)
  result["claimOutcome"] = %ev.claimOutcome
  result["rowStatus"] = %ev.rowStatus
  result["machineVerdict"] = %ev.machineVerdict
  result["machineEstablished"] = %ev.machineEstablished
  result["subjectCommit"] = %ev.subjectCommit
  result["subjectBlob"] = %ev.subjectBlob
  result["quartetPayloadDigest"] = %ev.quartetPayloadDigest
  result["counterExampleLines"] = %ev.counterExampleRaw.len
  result["inputBindings"] = %norm.len
  result["rawQuartetLines"] = %raw.len
  result["blockedReason"] = %(if norm.len == 0: blockedEvidenceEmpty else: "")
  result["role"] = %"corroboration-only (M) — never a substitute for the grounds record (C)"

func unitReportabilityToJson*(o: UnitReportability): JsonNode {.raises: [].} =
  ## One unit's reportability diagnosis: the exact `isReportableUnit` inputs
  ## (`bugAttribution`, `propositionVerdict`), the attribution context, the
  ## blocked reasons, and the findingEvidence summary.
  let evBlocked =
    if not o.findingEvidence.isNil: o.findingEvidence{"blockedReason"}.getStr("")
    else: blockedEvidenceMissing
  let evidencePasses = evBlocked.len == 0
  %*{
    "schemaVersion": upstreamReportabilitySchemaVersion,
    "targetSymbol": o.targetSymbol,
    "adoptedSpecRef": {"specId": o.specId, "specRelPath": o.specRelPath},
    "reportable": o.reportable,
    "readyEligible": (o.reportable and evidencePasses),
    "isReportableUnit": {
      "inputs": {
        "bugAttribution": o.bugAttribution,
        "propositionVerdict": o.propositionVerdict},
      "conjuncts": {
        "attributionIsBugFoundOrBugSuspected":
          (o.bugAttribution == "BUG_FOUND" or
           o.bugAttribution == "BUG_SUSPECTED"),
        "propositionVerdictIsDisproved":
          (o.propositionVerdict == "DISPROVED")},
      "predicate": "(bugAttribution == \"BUG_FOUND\" or bugAttribution == " &
        "\"BUG_SUSPECTED\") and propositionVerdict == \"DISPROVED\"",
      "satisfied": o.reportable},
    "evidenceGate": {
      "precondition": "common four evidence elements (glossary §2.2; §11)",
      "passes": evidencePasses,
      "blockedReason": evBlocked},
    "attribution": {
      "requirementSourceStatus": o.requirementSourceStatus,
      "groundsValidation": o.groundsValidation,
      "groundsRefs": o.groundsRefs,
      "groundsRecordPath": o.groundsRecordPath,
      "ruleJudgment": o.ruleJudgment,
      "uncertaintyKinds": o.uncertaintyKinds,
      "displayInputDigest": o.displayInputDigest},
    "blockedBy": o.blockedBy,
    "conclusion": o.detail,
    "findingEvidence": o.findingEvidence}

func reportabilityExplanationToJson*(e: ReportabilityExplanation): JsonNode {.raises: [].} =
  var arr = newJArray()
  for u in e.units:
    arr.add(unitReportabilityToJson(u))
  %*{
    "schemaVersion": upstreamReportabilitySchemaVersion,
    "totalUnits": e.totalUnits,
    "reportableCount": e.reportableCount,
    "units": arr}

func explainDisplayReportability*(stateJson: JsonNode): Result[ReportabilityExplanation, string] {.raises: [].} =
  ## Per-unit reportability diagnosis over the persisted display block. Shows
  ## the exact `isReportableUnit` inputs and every blocked reason — never
  ## reports and never weakens the gate: `reportable == true` only when the
  ## same `isReportableUnit` function passes. Display schema violations fail
  ## closed exactly as `selectReportableUnits`.
  let displayRes = selectDisplayBlock(stateJson)
  if displayRes.isErr:
    return err(displayRes.error)
  let display = displayRes.get()
  let version = display{"schemaVersion"}.getStr("")
  if version != bugVerdictDisplaySchemaVersionV3:
    return err("display schemaVersion '" & version & "' != contract '" &
      bugVerdictDisplaySchemaVersionV3 & "' (fail-closed)")
  let unitsNode = display{"units"}
  if unitsNode.isNil or unitsNode.kind != JArray:
    return err("display.units is missing or not an array (fail-closed)")
  var units: seq[UnitReportability] = @[]
  var reportableCount = 0
  for unitNode in unitsNode.items:
    if unitNode.isNil or unitNode.kind != JObject:
      continue
    let unit = parseReportableUnit(unitNode)
    let reportable = isReportableUnit(unit.bugAttribution,
      unit.propositionVerdict)
    let gv = unit.groundsValidation
    let sourceStatus =
      if unit.requirementSourceStatus.len > 0: unit.requirementSourceStatus
      else: "unknown"
    let groundsPath =
      if unit.specId.len > 0: groundsDirRelative & "/" & unit.specId & ".json"
      else: ""
    let evidence = findingEvidenceSummary(stateJson, unit.targetSymbol)
    var blockedBy: seq[string] = @[]
    if not reportable:
      blockedBy.add("bugAttribution=" & quotedValue(unit.bugAttribution) &
        ", propositionVerdict=" & quotedValue(unit.propositionVerdict) &
        " fails isReportableUnit (requires " & explainPredicate & ")")
      if unit.propositionVerdict == "DISPROVED" and
          unit.bugAttribution != "BUG_FOUND" and
          unit.bugAttribution != "BUG_SUSPECTED":
        # The attribution gate — the actual block, never blamed on the verdict.
        if "ownership: unrecorded" in gv:
          blockedBy.add("ownership=unrecorded (the spec overlay declares no " &
            "valid claimOwnership block; an unowned claim never gets an " &
            "attribution label)")
        if "grounds: unverified" in gv:
          blockedBy.add("attribution=" & unit.bugAttribution &
            ": grounds record rejected (" & gv & ")")
        elif "grounds: absent" in gv or
            (unit.groundsRefs.len == 0 and gv.len == 0):
          var line = "attribution=" & unit.bugAttribution &
            ": no grounds record (sourceStatus=" & sourceStatus & ")"
          if groundsPath.len > 0:
            line.add("; expected record at " & groundsPath)
          blockedBy.add(line & " — a DISPROVED unit stays unreportable " &
            "until a validated bug-attribution-grounds-v1 record exists " &
            "(separate record-layer authoring step, never auto-derived from " &
            "the replay quartet: glossary §2.4a/§2.4c)")
        elif "DISPROVED without a BUG_FOUND E1 basis" in gv:
          blockedBy.add("attribution=" & unit.bugAttribution &
            ": requirementSourceStatus=recordedBinding without an effective " &
            "E1 ground")
        elif "suspected without an uncertainty kind" in gv:
          blockedBy.add("attribution=" & unit.bugAttribution &
            ": requirementSourceStatus outside the closed set")
        elif unit.bugAttribution == "Unknown":
          blockedBy.add("attribution=Unknown: no grounds record (sourceStatus=" &
            sourceStatus & ") — no validated grounds record supporting " &
            "BUG_FOUND/BUG_SUSPECTED")
    let evBlocked = evidence{"blockedReason"}.getStr("")
    let evPresent = evidence{"present"}.getBool(false)
    var detail = ""
    if reportable:
      detail = "isReportableUnit satisfied (bugAttribution=" &
        unit.bugAttribution & ", propositionVerdict=" &
        unit.propositionVerdict & ")"
      if evBlocked.len > 0:
        detail.add("; §11 findingEvidence gate blocks READY: " & evBlocked)
      else:
        detail.add("; §11 findingEvidence gate passes")
      inc reportableCount
    else:
      detail = "not reportable: " & blockedReasonList(blockedBy)
      if unit.propositionVerdict == "DISPROVED" and
          unit.bugAttribution == "Unknown":
        detail.add(" (the block is the attribution gate, not the " &
          "proposition verdict)")
      if evPresent and evidence{"machineEstablished"}.getBool(false):
        detail.add("; replay quartet present (machineEstablished=true, " &
          "inputBindings=" & $evidence{"inputBindings"}.getInt(0) &
          ") is M corroboration only — never a substitute for the authored " &
          "grounds record (C)")
    units.add(UnitReportability(
      targetSymbol: unit.targetSymbol,
      specId: unit.specId,
      specRelPath: unit.specRelPath,
      bugAttribution: unit.bugAttribution,
      propositionVerdict: unit.propositionVerdict,
      requirementSourceStatus: unit.requirementSourceStatus,
      ruleJudgment: unit.ruleJudgment,
      groundsValidation: unit.groundsValidation,
      displayInputDigest: unit.displayInputDigest,
      uncertaintyKinds: unit.uncertaintyKinds,
      groundsRefs: unit.groundsRefs,
      groundsRecordPath: groundsPath,
      reportable: reportable,
      blockedBy: blockedBy,
      detail: detail,
      findingEvidence: evidence))
  ok(ReportabilityExplanation(totalUnits: units.len,
    reportableCount: reportableCount, units: units))

func buildNoReportableFindingError*(stateJson: JsonNode): string {.raises: [].} =
  ## The fail-closed "no reportable finding" wording: names the exact
  ## `isReportableUnit` inputs of every unit (never the misleading
  ## "UNKNOWN/NOT_DISPROVED" paraphrase) plus the attribution context and the
  ## grounds-record path. Pure over the persisted display block — a state
  ## without a readable display falls back to the bare fail-closed message.
  result = "no reportable finding (fail-closed: no unit satisfies " &
    "isReportableUnit — " & explainPredicate & ")"
  let explained = explainDisplayReportability(stateJson)
  if explained.isErr:
    return
  let e = explained.get()
  if e.units.len == 0:
    result.add("; display.units is empty")
    return
  var parts: seq[string] = @[]
  for u in e.units:
    var unitText = u.targetSymbol & ": " & u.detail
    if u.requirementSourceStatus.len > 0:
      unitText.add("; requirementSourceStatus=" & quotedValue(u.requirementSourceStatus))
    if u.groundsValidation.len > 0:
      unitText.add("; groundsValidation=" & quotedValue(u.groundsValidation))
    if u.groundsRecordPath.len > 0 and
        "grounds: absent" in u.groundsValidation:
      unitText.add("; grounds record=" & u.groundsRecordPath & " (absent)")
    parts.add(unitText)
  result.add(" — " & parts.join(" | "))

func selectReportableUnits*(stateJson: JsonNode): Result[seq[ReportableUnit], string] {.raises: [].} =
  ## The full fail-closed input gate: display presence, display schema
  ## identity, the reportability conjunction, and the findingEvidence
  ## consumption. The counterexample, the quartet payload digest and the
  ## subject pin come ONLY from the state root's findingEvidence block keyed
  ## by targetSymbol - a reportable unit without that block keeps an honestly
  ## empty counterexample (evidenceMissing) and is gated before READY by the
  ## orchestrator (Section 11: the common four evidence elements are a reporting
  ## precondition). A malformed evidence block fails closed.
  let displayRes = selectDisplayBlock(stateJson)
  if displayRes.isErr:
    return err(displayRes.error)
  let display = displayRes.get()
  let version = display{"schemaVersion"}.getStr("")
  if version != bugVerdictDisplaySchemaVersionV3:
    return err("display schemaVersion '" & version & "' != contract '" &
      bugVerdictDisplaySchemaVersionV3 & "' (fail-closed)")
  let unitsNode = display{"units"}
  if unitsNode.isNil or unitsNode.kind != JArray:
    return err("display.units is missing or not an array (fail-closed)")
  var reportable: seq[ReportableUnit] = @[]
  for unitNode in unitsNode.items:
    if unitNode.isNil or unitNode.kind != JObject:
      continue
    var unit = parseReportableUnit(unitNode)
    if isReportableUnit(unit.bugAttribution, unit.propositionVerdict):
      let evNode = stateJson{"findingEvidence"}{unit.targetSymbol}
      if evNode.isNil:
        unit.evidenceMissing = true
      else:
        let evidenceRes = parseFindingEvidence(evNode)
        if evidenceRes.isErr:
          return err("findingEvidence for '" & unit.targetSymbol & "': " &
            evidenceRes.error)
        let evidence = evidenceRes.get()
        unit.claimOutcome = evidence.claimOutcome
        unit.rowStatus = evidence.rowStatus
        unit.machineVerdict = evidence.machineVerdict
        unit.machineEstablished = evidence.machineEstablished
        unit.subjectCommit = evidence.subjectCommit
        unit.subjectBlob = evidence.subjectBlob
        unit.quartetPayloadDigest = evidence.quartetPayloadDigest
        let (norm, raw) = normalizeEvidenceCounterexample(evidence.counterExampleRaw)
        unit.normalized = norm
        unit.rawQuartet = raw
      reportable.add(unit)
  if reportable.len == 0:
    return err(buildNoReportableFindingError(stateJson))
  ok(reportable)


func clauseCallName*(clause: string): string {.raises: [].} =
  ## The identifier immediately before the clause's first '(' - e.g.
  ## "bvSliceLenActual(e) == (e - 1)" -> "bvSliceLenActual"; "" when the
  ## clause is not a named call form.
  let open = clause.find('(')
  if open <= 0:
    return ""
  var start = open
  while start > 0 and clause[start - 1] in {'A'..'Z', 'a'..'z', '0'..'9', '_'}:
    dec start
  if start == open:
    return ""
  clause[start ..< open]


func clauseVarName*(clause: string): string {.raises: [].} =
  let open = clause.find('(')
  if open < 0:
    return ""
  let close = clause.find(')', open + 1)
  if close < 0:
    return ""
  clause[open + 1 ..< close].strip()


func evalLinearRhs*(rhs: string; varName: string; value: int): Option[int] {.raises: [].} =
  ## Evaluates the single-variable linear forms the overlay IR uses:
  ## "<v>", "<v> - K", "<v> + K" (optionally parenthesized). Anything else
  ## evaluates to none - never guessed.
  let s = rhs.strip()
  let inner =
    if s.startsWith("(") and s.endsWith(")"):
      s[1 ..< s.len - 1].strip()
    else:
      s
  if inner == varName:
    return some(value)
  for op in [" - ", " + "]:
    let prefix = varName & op
    if inner.startsWith(prefix):
      let tail = inner[prefix.len ..< inner.len].strip()
      let k = strictParseInt(tail)
      if k.isErr():
        return none(int)
      if op == " - ":
        return some(value - k.get())
      return some(value + k.get())
  none(int)


func evalClauseValue*(clause: string; varName: string; value: int): Option[int] {.raises: [].} =
  ## "bvSliceLenActual(e) == (e - 1)" at e=4 -> some(3).
  let sep = "=="
  let p = clause.find(sep)
  if p < 0:
    return none(int)
  evalLinearRhs(clause[p + sep.len ..< clause.len], varName, value)


func pinnedByte*(grounding: string): string {.raises: [].} =
  ## "b pinned at 1" -> "1" (first integer after the marker; "" when absent).
  const marker = "pinned at "
  let p = grounding.find(marker)
  if p < 0:
    return ""
  var i = p + marker.len
  var digits = ""
  while i < grounding.len and grounding[i] in {'0'..'9'}:
    digits.add(grounding[i])
    inc i
  digits


func defectLawClause*(clauses: seq[string]; carrierNames: seq[string];
    pinnedB: string): string {.raises: [].} =
  ## The adopted law for the defect carrier: a non-carrier named clause. When
  ## the carrier grounding pins a byte value, the law whose name ends with
  ## that value is selected (the overlay family's Law<b> convention);
  ## otherwise the unique law clause; otherwise "" (never guessed).
  var laws: seq[string] = @[]
  for clause in clauses:
    let name = clauseCallName(clause)
    if name.len == 0:
      continue
    var isCarrier = false
    for cn in carrierNames:
      if cn == name:
        isCarrier = true
        break
    if not isCarrier:
      laws.add(clause)
  if laws.len == 1:
    return laws[0]
  if pinnedB.len > 0:
    for clause in laws:
      if clauseCallName(clause).endsWith(pinnedB):
        return clause
  ""


func canonicalSpecIrDigest*(clauses: seq[string]): string {.raises: [].} =
  ## sha256 over the canonicalSpecIR clause array joined canonically
  ## (docs/spec/upstream_reporting_contract.md). Clause order is semantic.
  sha256Hex(clauses.join("\n"))


func receiptToJson*(r: UpstreamReceipt): JsonNode {.raises: [].} =
  var attempts = newJArray()
  for a in r.attempts:
    attempts.add(%*{
      "ts": a.ts,
      "phase": a.phase,
      "outcome": a.outcome,
      "candidateUrl": a.candidateUrl})
  var issue: JsonNode = newJNull()
  if r.issueNumber > 0:
    issue = %*{"number": r.issueNumber, "url": r.issueUrl}
  var blocked: JsonNode = newJNull()
  if r.blockedReason.len > 0:
    blocked = %r.blockedReason
  var submittedAt: JsonNode = newJNull()
  if r.submittedAt.len > 0:
    submittedAt = %r.submittedAt
  %*{
    "schemaVersion": r.schemaVersion,
    "findingKey": r.findingKey,
    "evidenceDigest": r.evidenceDigest,
    "legacyFingerprints": r.legacyFingerprints,
    "status": $r.status,
    "verdict": {
      "propositionVerdict": r.propositionVerdict,
      "requirementSourceStatus": r.requirementSourceStatus,
      "bugAttribution": r.bugAttribution},
    "subject": {
      "requestedRepository": r.requestedRepository,
      "resolvedRepository": r.resolvedRepository,
      "commit": r.commit,
      "module": r.module,
      "symbol": r.symbol,
      "blobSha256": r.blobSha256},
    "proposition": {
      "specId": r.specId,
      "ruleId": r.ruleId,
      "ruleVersion": r.ruleVersion,
      "specRelPath": r.specRelPath,
      "canonicalSpecIRDigest": r.canonicalSpecIrDigest},
    "counterexample": {
      "normalized": r.normalized,
      "rawQuartet": r.rawQuartet},
    "issue": issue,
    "blockedReason": blocked,
    "attempts": attempts,
    "submittedAt": submittedAt}


func receiptFromJson*(n: JsonNode): Result[UpstreamReceipt, string] {.raises: [].} =
  ## Accepts the v2 authoritative receipt and the v1 schema (Section 10: a v1
  ## receipt is a read-only migration source). A v1 payload's
  ## `reportFingerprint` maps into `legacyFingerprints` (Section 6 re-linking
  ## record); anything else fails closed.
  if n.isNil or n.kind != JObject:
    return err("receipt is not a JSON object")
  let schemaVersion = n{"schemaVersion"}.getStr("")
  if schemaVersion != upstreamReceiptSchemaVersion and
      schemaVersion != upstreamReceiptSchemaVersionV1:
    return err("receipt schemaVersion '" & schemaVersion &
      "' is neither '" & upstreamReceiptSchemaVersion & "' nor '" &
      upstreamReceiptSchemaVersionV1 & "'")
  var legacyFingerprints: seq[string] = @[]
  if schemaVersion == upstreamReceiptSchemaVersionV1:
    let v1Fingerprint = n{"reportFingerprint"}.getStr("")
    if v1Fingerprint.len > 0:
      legacyFingerprints.add(v1Fingerprint)
  else:
    legacyFingerprints = jsonSeqOfStrings(n{"legacyFingerprints"})
  let statusStr = n{"status"}.getStr("")
  var status: UpstreamReportStatus
  try:
    status = parseEnum[UpstreamReportStatus](statusStr)
  except CatchableError:
    return err("unknown receipt status: " & statusStr)
  var attempts: seq[UpstreamAttempt] = @[]
  let attemptsNode = n{"attempts"}
  if not attemptsNode.isNil and attemptsNode.kind == JArray:
    for a in attemptsNode.items:
      attempts.add(UpstreamAttempt(
        ts: a{"ts"}.getStr(""),
        phase: a{"phase"}.getStr(""),
        outcome: a{"outcome"}.getStr(""),
        candidateUrl: a{"candidateUrl"}.getStr("")))
  var issueNumber = 0
  var issueUrl = ""
  let issue = n{"issue"}
  if not issue.isNil and issue.kind == JObject:
    issueNumber = issue{"number"}.getInt(0)
    issueUrl = issue{"url"}.getStr("")
  var blockedReason = ""
  let blocked = n{"blockedReason"}
  if not blocked.isNil and blocked.kind == JString:
    blockedReason = blocked.getStr("")
  var submittedAt = ""
  let submittedNode = n{"submittedAt"}
  if not submittedNode.isNil and submittedNode.kind == JString:
    submittedAt = submittedNode.getStr("")
  ok(UpstreamReceipt(
    schemaVersion: schemaVersion,
    findingKey: n{"findingKey"}.getStr(""),
    evidenceDigest: n{"evidenceDigest"}.getStr(""),
    legacyFingerprints: legacyFingerprints,
    status: status,
    propositionVerdict: n{"verdict"}{"propositionVerdict"}.getStr(""),
    requirementSourceStatus: n{"verdict"}{"requirementSourceStatus"}.getStr(""),
    bugAttribution: n{"verdict"}{"bugAttribution"}.getStr(""),
    requestedRepository: n{"subject"}{"requestedRepository"}.getStr(""),
    resolvedRepository: n{"subject"}{"resolvedRepository"}.getStr(""),
    commit: n{"subject"}{"commit"}.getStr(""),
    module: n{"subject"}{"module"}.getStr(""),
    symbol: n{"subject"}{"symbol"}.getStr(""),
    blobSha256: n{"subject"}{"blobSha256"}.getStr(""),
    specId: n{"proposition"}{"specId"}.getStr(""),
    ruleId: n{"proposition"}{"ruleId"}.getStr(""),
    ruleVersion: n{"proposition"}{"ruleVersion"}.getStr(""),
    specRelPath: n{"proposition"}{"specRelPath"}.getStr(""),
    canonicalSpecIrDigest: n{"proposition"}{"canonicalSpecIRDigest"}.getStr(""),
    normalized: jsonSeqOfStrings(n{"counterexample"}{"normalized"}),
    rawQuartet: jsonSeqOfStrings(n{"counterexample"}{"rawQuartet"}),
    issueNumber: issueNumber,
    issueUrl: issueUrl,
    blockedReason: blockedReason,
    attempts: attempts,
    submittedAt: submittedAt))


proc liveGhAdapter*(command: string): GhResult {.axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## One-shot gh execution, fail-closed semantics exactly like
  ## tools/merge_ruleset_drift_monitor.nim: merged stdout+stderr, exit code
  ## judged by the caller. An exec-environment failure (gh missing through
  ## the shell, fork failure) surfaces as exit 127.
  var output = ""
  var code = 127
  try:
    (output, code) = execCmdEx(command,
      options = {poStdErrToStdOut, poUsePath, poEvalCommand})
  except CatchableError:
    output = "gh exec failure: " & command
    code = 127
  GhResult(exitCode: code, output: output)


proc systemClock*(): string {.raises: [].} =
  try:
    now().utc.format("yyyy-MM-dd'T'HH:mm:ss'Z'")
  except CatchableError:
    "1970-01-01T00:00:00Z"


proc loadSpecOverlay*(repoRoot: string; specRelPath: string): Result[JsonNode, string] {.axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Resolve the adopted overlay document named by the display's
  ## `adoptedSpecRef.specRelPath`. Registry overlays name a basename under
  ## config/spec (historical form); adoption claim overlays name their
  ## repo-relative config/claims path (external_replay_claim_contract Section 9/Section 10).
  ## Traversal is rejected; the claims form is restricted to the canonical
  ## config/claims root.
  if not safeSpecRelPath(specRelPath):
    return err("unsafe spec overlay path (fail-closed): " & specRelPath)
  let path =
    if specRelPath.startsWith("config/claims/"):
      joinPath(repoRoot, specRelPath)
    else:
      joinPath(joinPath(repoRoot, "config"), joinPath("spec", specRelPath))
  if not fileExists(path):
    return err("spec overlay not found (fail-closed): " & path)
  try:
    ok(parseFile(path))
  except CatchableError as e:
    err("spec overlay unparsable (fail-closed): " & e.msg)


proc loadReceipt*(path: string): Result[Option[UpstreamReceipt], string] {.axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## None when absent; fail-closed error when present but unreadable (the
  ## single-writer dedup contract must never degrade into a blind create).
  if not fileExists(path):
    return ok(none(UpstreamReceipt))
  try:
    let parsed = parseFile(path)
    let receipt = receiptFromJson(parsed)
    if receipt.isErr:
      return err("ledger receipt unreadable (fail-closed): " & receipt.error)
    ok(some(receipt.get()))
  except CatchableError as e:
    err("ledger receipt unreadable (fail-closed): " & e.msg)


proc saveReceiptAtomic*(receipt: UpstreamReceipt; path: string): Result[void, string] {.axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Atomic single-writer receipt persistence: tmp + rename (the
  ## vault_manifest.nim / selection_state.nim pattern).
  let tmpPath = path & ".tmp"
  try:
    createDir(path.parentDir())
    writeFile(tmpPath, receiptToJson(receipt).pretty() & "\n")
    safeMoveFile(tmpPath, path)
    Result[void, string](ok: true)
  except CatchableError as e:
    try:
      if fileExists(tmpPath):
        removeFile(tmpPath)
    except CatchableError:
      discard  # axiom:best-effort(ioboundary catch)
    err("receipt write failed: " & e.msg)


proc loadLegacyReceipts*(ledgerDir: string; excludePath: string):
    Result[seq[tuple[path: string; receipt: UpstreamReceipt]], string] {.
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Section 6 legacy lookup candidates: every readable receipt file in the ledger
  ## directory except the authoritative `<findingKey>.json` itself, sorted
  ## by path (deterministic scan order). An unreadable entry is a hard
  ## error (fail-closed) - a corrupt legacy receipt could carry the matching
  ## identity, and skipping it silently would license a duplicate create.
  var found: seq[tuple[path: string; receipt: UpstreamReceipt]] = @[]
  if not dirExists(ledgerDir):
    return ok(found)
  try:
    for kind, path in walkDir(ledgerDir):
      if kind != pcFile or path == excludePath or not path.endsWith(".json"):
        continue
      let loaded = loadReceipt(path)
      if loaded.isErr:
        return err(extractFilename(path) & ": " & loaded.error)
      if loaded.get().isSome:
        found.add((path, loaded.get().get()))
  except CatchableError as e:
    return err("legacy receipt scan failed: " & e.msg)
  found.sort(proc (a, b: tuple[path: string; receipt: UpstreamReceipt]): int =
    cmp(a.path, b.path))
  ok(found)

{.pop.}
