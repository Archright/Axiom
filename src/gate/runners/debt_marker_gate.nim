## debt_marker_gate.nim — Offline {.axiomDebt.} Marker Grammar Gate
##
## Standalone, deterministic, network-free replacement for the retired
## merge-blocking debt-registry-gate. It does not read data/debt_registry.json
## and never touches the network: debt INTENT lives in GitHub Issues, while the
## in-tree code-state stays in the `{.axiomDebt.}` marker.
##
## Marker grammar (accepted forms, one canonical issue number each):
##   #<int>                                              canonical
##   DEBT#<int>                                          legacy alias (migration)
##   https://github.com/Archright/Axiom/issues/<int>     full issue URL
## `<int>` = one or more ASCII digits, no leading zero, value >= 1.
##
## Violations (non-zero exit): empty id, unknown prefix, malformed number,
## whitespace padded id. Duplicate markers (the same issue number on more than
## one declaration) are WARNINGS only, matching the existing scanner semantics
## where one debt id may legitimately appear at more than one code site; they
## do not change the exit code.
##
## Usage:
##   debt_marker_gate [--root:<path>]
##
## `--root` defaults to the repo root resolved by core/utils/repo_root.

import core/trusted/layer_declaration
axiomLayer "gate"
{.push raises: [CatchableError].}

import std/[algorithm, json, os, strutils, tables]
import core/axiom_pragmas
import core/utils/repo_root
import gate/lib/debt_scanner
export debt_scanner

axiomIoBoundary()

const
  GateTag = "[debt-marker-gate]"
  IssueUrlPrefix* = "https://github.com/Archright/Axiom/issues/"
  LegacyPrefix* = "DEBT#"

type
  MarkerForm* = enum
    mfCanonical = "#<int>"
    mfLegacy = "DEBT#<int>"
    mfUrl = "issue-url"

  MarkerVerdict* = object
    ok*: bool
    form*: MarkerForm
    issue*: int          ## canonical issue number, -1 when not ok
    reason*: string      ## human-readable rejection reason ("" when ok)

  MarkerFinding* = object
    id*: string
    form*: MarkerForm
    issue*: int
    file*: string
    line*: int
    declaration*: string

  MarkerReport* = object
    total*: int            ## markers seen
    findings*: seq[MarkerFinding]  ## valid markers, deterministic order
    violations*: seq[string]       ## invalid grammar, deterministic order
    warnings*: seq[string]         ## duplicate issue numbers

# ── Pure grammar ─────────────────────────────────────────────────────────────

func parseIssueNumber*(s: string): int {.raises: [], axiomDecision(id = "DECISION-0839", reason = "Strict issue-number grammar rejects empty, leading-zero, non-decimal and overflow-length ids before a marker can bind to an issue", adr = "docs/spec/debt_issue_registry_contract.md", introduced = "v35").} =
  ## Strict positive decimal: digits only, no leading zero, bounded length so
  ## the manual accumulation cannot overflow. Returns -1 on any rejection.
  if s.len == 0 or s.len > 18:
    return -1
  if s.len > 1 and s[0] == '0':
    return -1
  var n = 0
  for c in s:
    if c notin {'0'..'9'}:
      return -1
    n = n * 10 + (ord(c) - ord('0'))
  if n < 1: -1 else: n

func validateMarker*(id: string): MarkerVerdict {.raises: [], axiomDecision(id = "DECISION-0839", reason = "Closed marker grammar maps one canonical issue number to each accepted form and rejects malformed ids deterministically", adr = "docs/spec/debt_issue_registry_contract.md", introduced = "v35").} =
  ## Validate one marker id against the closed grammar. Pure and total.
  if id.len == 0:
    return MarkerVerdict(ok: false, issue: -1, reason: "empty marker id")
  if id != id.strip():
    return MarkerVerdict(ok: false, issue: -1,
      reason: "marker id has leading/trailing whitespace")

  if id.startsWith(IssueUrlPrefix):
    let tail = id[IssueUrlPrefix.len .. ^1]
    let n = parseIssueNumber(tail)
    if n < 0:
      return MarkerVerdict(ok: false, form: mfUrl, issue: -1,
        reason: "malformed issue number in URL: '" & tail & "'")
    return MarkerVerdict(ok: true, form: mfUrl, issue: n)

  if id.startsWith(LegacyPrefix):
    let tail = id[LegacyPrefix.len .. ^1]
    let n = parseIssueNumber(tail)
    if n < 0:
      return MarkerVerdict(ok: false, form: mfLegacy, issue: -1,
        reason: "malformed number after DEBT#: '" & tail & "'")
    return MarkerVerdict(ok: true, form: mfLegacy, issue: n)

  if id.startsWith("#"):
    let tail = id[1 .. ^1]
    let n = parseIssueNumber(tail)
    if n < 0:
      return MarkerVerdict(ok: false, form: mfCanonical, issue: -1,
        reason: "malformed number after '#': '" & tail & "'")
    return MarkerVerdict(ok: true, form: mfCanonical, issue: n)

  MarkerVerdict(ok: false, issue: -1,
    reason: "unknown marker prefix: '" & id &
      "' (expected #<int>, DEBT#<int>, or " & IssueUrlPrefix & "<int>)")

# ── Pure report assembly ─────────────────────────────────────────────────────

func cmpMarker(a, b: MarkerFinding): int {.raises: [].} =
  result = cmp(a.file, b.file)
  if result == 0: result = cmp(a.line, b.line)
  if result == 0: result = cmp(a.id, b.id)
  if result == 0: result = cmp(a.issue, b.issue)

func cmpDupKey(a, b: (int, seq[MarkerFinding])): int {.raises: [].} =
  cmp(a[0], b[0])

func analyzeMarkers*(markers: seq[ScannedDebt]): MarkerReport {.raises: [].} =
  ## Classify every scanned marker into valid findings / grammar violations
  ## and warn on a duplicated issue number. Deterministic: input order from the
  ## filesystem is discarded by sorting both result sets.
  result = MarkerReport(total: markers.len)
  for m in markers:
    let v = validateMarker(m.id)
    if not v.ok:
      result.violations.add(m.file & ":" & $m.line & ": invalid axiomDebt '" &
        m.id & "': " & v.reason)
    else:
      result.findings.add(MarkerFinding(
        id: m.id, form: v.form, issue: v.issue,
        file: m.file, line: m.line, declaration: m.declaration))

  result.findings.sort(cmpMarker)
  result.violations.sort()

  var byIssue = initTable[int, seq[MarkerFinding]]()
  for f in result.findings:
    byIssue.mgetOrPut(f.issue, @[]).add(f)
  var dupEntries: seq[(int, seq[MarkerFinding])]
  for k, entries in byIssue:
    if entries.len > 1:
      dupEntries.add((k, entries))
  dupEntries.sort(cmpDupKey)
  for (k, entries) in dupEntries:
    var locs: seq[string]
    for f in entries:
      let decl = if f.declaration.len > 0: " (" & f.declaration & ")" else: ""
      locs.add(f.file & ":" & $f.line & decl)
    result.warnings.add("duplicate marker for issue #" & $k &
      " at " & locs.join(", "))

# ── Entry ────────────────────────────────────────────────────────────────────

func reportToJson*(r: MarkerReport): JsonNode {.raises: [].} =
  ## Machine-readable projection consumed by tools/debt_issue_reconciler.nim.
  ## The reconciler never imports this module, so the scanner stays the single
  ## grammar SSOT while the two stages remain layer-clean.
  var findings = newJArray()
  for f in r.findings:
    findings.add(%*{
      "id": f.id,
      "form": $f.form,
      "issue": f.issue,
      "file": f.file,
      "line": f.line,
      "declaration": f.declaration
    })
  result = %*{
    "total": r.total,
    "findings": findings,
    "violations": r.violations,
    "warnings": r.warnings
  }

proc scanTree*(root: string): seq[ScannedDebt] {.raises: [CatchableError].} =
  ## Scan {.axiomDebt.} markers under `<root>/src` through the shared scanner.
  scanDebtPragmas(root / "src")

proc runMarkerGate*(root: string; jsonMode = false): int
    {.raises: [CatchableError].} =
  ## Returns 0 when no grammar violation was found, 1 otherwise.
  let report = analyzeMarkers(scanTree(root))
  if jsonMode:
    stdout.writeLine($reportToJson(report))
    return (if report.violations.len > 0: 1 else: 0)
  for v in report.violations:
    stdout.writeLine(GateTag & " VIOLATION " & v)
  for w in report.warnings:
    stdout.writeLine(GateTag & " WARN " & w)
  stdout.writeLine(GateTag & " scanned " & $report.total & " marker(s): " &
    $report.findings.len & " valid, " & $report.violations.len &
    " violation(s), " & $report.warnings.len & " warning(s)")
  if report.violations.len > 0: 1 else: 0

proc main() {.raises: [CatchableError].} =
  var root = ""
  var jsonMode = false
  for arg in commandLineParams():
    if arg == "--help" or arg == "-h":
      stdout.writeLine("Usage: debt_marker_gate [--root:<path>] [--json]")
      return
    elif arg == "--json":
      jsonMode = true
    elif arg.startsWith("--root:"):
      root = arg["--root:".len .. ^1]
    elif arg.startsWith("--root="):
      root = arg["--root=".len .. ^1]
    else:
      stderr.writeLine(GateTag & " unknown option: " & arg)
      quit(2)
  if root.len == 0:
    root = findRepoRoot()
  quit(runMarkerGate(root, jsonMode))

when isMainModule:
  main()

{.pop.}
