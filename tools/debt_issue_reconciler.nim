## debt_issue_reconciler.nim ??offline issue <-> marker drift observer
##
## Scheduled, NON-required observer. Debt INTENT/lifecycle lives in GitHub
## Issues (`DEBT#<n>` title anchor + labels); in-tree code-state lives in the
## `{.axiomDebt.}` marker. This tool compares the two and reports drift.
##
## It is fully offline and deterministic: both sides are injected JSON files.
## The marker side is the machine-readable output of
## `debt_marker_gate --json`, so the scanner grammar stays a single SSOT and
## this tool never imports a gate module. Nim never invokes `gh` and never
## touches the network.
##
## Reports:
##   (a) markers that resolve to no issue (legacy `DEBT#<n>` via title anchor,
##       canonical `#<n>` / issue URL via GitHub issue number)
##   (b) open debt issues with no marker
##   (c) state mismatches (a marker still points at a closed issue) and alias
##       mismatches (a marker still uses the legacy DEBT#<n> form, whose
##       canonical replacement is the issue-number form `#<n>`)
##
## Exit codes:
##   0 ??in sync
##   1 ??drift
##   2 ??usage / IO / malformed-input error
##
## Usage:
##   debt_issue_reconciler --markers:<file> --issues:<file> [--json]

import std/[algorithm, json, os, strutils, tables]

const
  Tag = "[debt-issue-reconciler]"
  LegacyForm = "DEBT#<int>"

type
  Issue* = object
    number*: int    ## GitHub issue number
    title*: string
    state*: string  ## "OPEN" / "CLOSED" (case-insensitive)

  Marker* = object
    id*: string
    form*: string
    issue*: int
    file*: string
    line*: int

  DriftKind* = enum
    dkMarkerWithoutIssue = "marker-without-issue"
    dkIssueWithoutMarker = "issue-without-marker"
    dkStateMismatch = "state-mismatch"
    dkAliasMismatch = "alias-mismatch"
    dkDuplicateAnchor = "duplicate-anchor"
    dkMalformedMarker = "malformed-marker"

  Drift* = object
    kind*: DriftKind
    issue*: int
    detail*: string

  ReconcileReport* = object
    drifts*: seq[Drift]
    markerCount*: int
    debtIssueCount*: int

# ?�?� Pure helpers ?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�

func parseAnchorNumber(s: string): int {.raises: [].} =
  ## Strict positive decimal for the issue-title anchor. This is the title
  ## grammar, deliberately separate from the marker grammar in the gate.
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

func extractAnchor*(title: string): int {.raises: [].} =
  ## Extract the `DEBT#<n>` title anchor (contract section 2).
  ## Returns 0 when the title carries no anchor (an unrelated issue).
  ## A bare `#<n>` is a marker form (contract section 6), not a debt title
  ## anchor: text such as "landed in PR #366" must not bind a debt id.
  var i = title.find("DEBT#")
  while i >= 0:
    var k = i + "DEBT#".len
    while k < title.len and title[k] in {'0'..'9'}: inc k
    if k > i + "DEBT#".len:
      let n = parseAnchorNumber(title[i + "DEBT#".len ..< k])
      if n > 0: return n
    i = title.find("DEBT#", i + 1)
  0

func isClosed(state: string): bool {.raises: [].} =
  state.toLowerAscii == "closed"

func cmpIssue(a, b: Issue): int {.raises: [].} =
  result = cmp(a.number, b.number)
  if result == 0: result = cmp(a.title, b.title)

func cmpDrift(a, b: Drift): int {.raises: [].} =
  result = cmp(ord(a.kind), ord(b.kind))
  if result == 0: result = cmp(a.issue, b.issue)
  if result == 0: result = cmp(a.detail, b.detail)

func inSync*(r: ReconcileReport): bool {.raises: [].} =
  r.drifts.len == 0

func reconcile*(markers: seq[Marker], issues: seq[Issue];
                violations: seq[string] = @[];
                markerTotal = -1): ReconcileReport {.raises: [].} =
  ## Pure drift computation. Deterministic regardless of input ordering.
  result = ReconcileReport(
    markerCount: if markerTotal >= 0: markerTotal
                 else: markers.len + violations.len)

  for v in violations:
    result.drifts.add(Drift(kind: dkMalformedMarker, issue: -1, detail: v))

  var sortedIssues = issues
  sortedIssues.sort(cmpIssue)

  var issueByNumber = initTable[int, Issue]()
  var issueByAnchor = initTable[int, Issue]()
  for iss in sortedIssues:
    if not issueByNumber.hasKey(iss.number):
      issueByNumber[iss.number] = iss
    let anchor = extractAnchor(iss.title)
    if anchor <= 0: continue
    inc result.debtIssueCount
    if issueByAnchor.hasKey(anchor):
      result.drifts.add(Drift(kind: dkDuplicateAnchor, issue: anchor,
        detail: "issue #" & $iss.number & " and #" &
          $issueByAnchor.getOrDefault(anchor).number &
          " share title anchor DEBT#" & $anchor))
    else:
      issueByAnchor[anchor] = iss

  var markerSeen = initTable[int, bool]()
  for m in markers:
    if m.issue <= 0:
      result.drifts.add(Drift(kind: dkMalformedMarker, issue: -1,
        detail: m.file & ":" & $m.line & ": invalid axiomDebt '" & m.id &
          "' (no issue number)"))
      continue
    let legacy = m.form == LegacyForm
    var resolved: Issue
    var found = false
    if legacy:
      if issueByAnchor.hasKey(m.issue):
        resolved = issueByAnchor.getOrDefault(m.issue)
        found = true
    elif issueByNumber.hasKey(m.issue):
      resolved = issueByNumber.getOrDefault(m.issue)
      found = true
    if not found:
      result.drifts.add(Drift(kind: dkMarkerWithoutIssue, issue: m.issue,
        detail: "marker for " & (if legacy: "DEBT#" else: "#") & $m.issue &
          " at " & m.file & ":" & $m.line & " ('" & m.id &
          "') resolves to no issue"))
      continue
    markerSeen[resolved.number] = true
    if isClosed(resolved.state):
      result.drifts.add(Drift(kind: dkStateMismatch, issue: m.issue,
        detail: "marker at " & m.file & ":" & $m.line &
          " references closed issue #" & $resolved.number))
    if legacy:
      result.drifts.add(Drift(kind: dkAliasMismatch, issue: m.issue,
        detail: "marker at " & m.file & ":" & $m.line &
          " uses legacy DEBT# alias; canonical form is #" & $resolved.number))

  for anchor, iss in issueByAnchor:
    if not isClosed(iss.state) and not markerSeen.hasKey(iss.number):
      result.drifts.add(Drift(kind: dkIssueWithoutMarker, issue: anchor,
        detail: "open issue #" & $iss.number & " (anchor DEBT#" & $anchor &
          ") has no {.axiomDebt.} marker"))

  result.drifts.sort(cmpDrift)

# ?�?� IO boundaries ?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�

proc loadIssuesFromJson*(content: string):
    tuple[ok: bool, error: string, issues: seq[Issue]] {.raises: [].} =
  ## Parse `gh issue list --json number,title,state,labels` output. Labels are
  ## ignored here; matching is by the title anchor. Structural problems are
  ## usage errors (caller maps to exit 2), never silent empty input.
  result = (false, "", @[])
  var root: JsonNode
  try:
    root = parseJson(content)
  except CatchableError as e:
    result.error = "issues file is not valid JSON: " & e.msg
    return
  if root.kind != JArray:
    result.error = "issues JSON must be an array (gh issue list --json ...)"
    return
  for i in 0 ..< root.len:
    let node = root[i]
    if node.kind != JObject:
      result.error = "issue[" & $i & "] is not an object"
      return
    let numNode = node{"number"}
    if isNil(numNode) or numNode.kind != JInt:
      result.error = "issue[" & $i & "].number must be an integer"
      return
    let titleNode = node{"title"}
    let stateNode = node{"state"}
    result.issues.add(Issue(
      number: numNode.getInt,
      title: if isNil(titleNode) or titleNode.kind != JString: ""
             else: titleNode.getStr,
      state: if isNil(stateNode) or stateNode.kind != JString: ""
             else: stateNode.getStr))
  result.ok = true

proc loadMarkersFromJson*(content: string):
    tuple[ok: bool, error: string, markers: seq[Marker],
          violations: seq[string], total: int] {.raises: [].} =
  ## Parse the `debt_marker_gate --json` projection. The gate already validated
  ## the grammar, so the reconciler only checks the transport shape.
  result = (false, "", @[], @[], 0)
  var root: JsonNode
  try:
    root = parseJson(content)
  except CatchableError as e:
    result.error = "markers file is not valid JSON: " & e.msg
    return
  if root.kind != JObject:
    result.error = "markers JSON must be the debt_marker_gate --json object"
    return
  let totalNode = root{"total"}
  if not isNil(totalNode) and totalNode.kind == JInt:
    result.total = totalNode.getInt
  let findingsNode = root{"findings"}
  if isNil(findingsNode) or findingsNode.kind != JArray:
    result.error = "markers JSON missing findings array"
    return
  for i in 0 ..< findingsNode.len:
    let node = findingsNode[i]
    if node.kind != JObject:
      result.error = "finding[" & $i & "] is not an object"
      return
    let issueNode = node{"issue"}
    if isNil(issueNode) or issueNode.kind != JInt:
      result.error = "finding[" & $i & "].issue must be an integer"
      return
    let idNode = node{"id"}
    let formNode = node{"form"}
    let fileNode = node{"file"}
    let lineNode = node{"line"}
    result.markers.add(Marker(
      id: if isNil(idNode) or idNode.kind != JString: "" else: idNode.getStr,
      form: if isNil(formNode) or formNode.kind != JString: ""
            else: formNode.getStr,
      issue: issueNode.getInt,
      file: if isNil(fileNode) or fileNode.kind != JString: ""
            else: fileNode.getStr,
      line: if isNil(lineNode) or lineNode.kind != JInt: 0
            else: lineNode.getInt))
  let violationsNode = root{"violations"}
  if not isNil(violationsNode) and violationsNode.kind == JArray:
    for v in violationsNode:
      if v.kind == JString: result.violations.add(v.getStr)
  if result.total == 0:
    result.total = result.markers.len + result.violations.len
  result.ok = true

proc reportToJson*(r: ReconcileReport): JsonNode {.raises: [].} =
  proc bucket(kind: DriftKind): JsonNode =
    result = newJArray()
    for d in r.drifts:
      if d.kind == kind:
        result.add(newJString(d.detail))
  result = newJObject()
  result["inSync"] = newJBool(r.inSync)
  result["markerCount"] = newJInt(r.markerCount)
  result["debtIssueCount"] = newJInt(r.debtIssueCount)
  result["markerWithoutIssue"] = bucket(dkMarkerWithoutIssue)
  result["issueWithoutMarker"] = bucket(dkIssueWithoutMarker)
  result["stateMismatch"] = bucket(dkStateMismatch)
  result["aliasMismatch"] = bucket(dkAliasMismatch)
  result["duplicateAnchor"] = bucket(dkDuplicateAnchor)
  result["malformedMarker"] = bucket(dkMalformedMarker)

proc printHuman(r: ReconcileReport) {.raises: [CatchableError].} =
  stdout.writeLine(Tag & " markers: " & $r.markerCount &
    ", debt issues: " & $r.debtIssueCount)
  for d in r.drifts:
    stdout.writeLine(Tag & " " & $d.kind & ": " & d.detail)
  if r.inSync:
    stdout.writeLine(Tag & " PASS (in sync)")
  else:
    stdout.writeLine(Tag & " FAIL: " & $r.drifts.len & " drift(s)")

proc run*(markersPath, issuesPath: string,
          jsonMode: bool): int {.raises: [CatchableError].} =
  if markersPath.len == 0 or issuesPath.len == 0:
    stderr.writeLine(Tag & " usage: debt_issue_reconciler " &
      "--markers:<file> --issues:<file> [--json]")
    return 2
  if not fileExists(markersPath):
    stderr.writeLine(Tag & " markers file not found: " & markersPath)
    return 2
  if not fileExists(issuesPath):
    stderr.writeLine(Tag & " issues file not found: " & issuesPath)
    return 2
  var markersContent, issuesContent: string
  try:
    markersContent = readFile(markersPath)
    issuesContent = readFile(issuesPath)
  except CatchableError as e:
    stderr.writeLine(Tag & " cannot read input: " & e.msg)
    return 2
  let markersLoaded = loadMarkersFromJson(markersContent)
  if not markersLoaded.ok:
    stderr.writeLine(Tag & " " & markersLoaded.error)
    return 2
  let issuesLoaded = loadIssuesFromJson(issuesContent)
  if not issuesLoaded.ok:
    stderr.writeLine(Tag & " " & issuesLoaded.error)
    return 2
  let report = reconcile(markersLoaded.markers, issuesLoaded.issues,
    markersLoaded.violations, markersLoaded.total)
  if jsonMode:
    stdout.writeLine($reportToJson(report))
  else:
    printHuman(report)
  if report.inSync: 0 else: 1

proc main() {.raises: [CatchableError].} =
  var markersPath = ""
  var issuesPath = ""
  var jsonMode = false
  for arg in commandLineParams():
    if arg == "--help" or arg == "-h":
      stdout.writeLine("Usage: debt_issue_reconciler " &
        "--markers:<file> --issues:<file> [--json]")
      return
    elif arg == "--json":
      jsonMode = true
    elif arg.startsWith("--markers:"):
      markersPath = arg["--markers:".len .. ^1]
    elif arg.startsWith("--markers="):
      markersPath = arg["--markers=".len .. ^1]
    elif arg.startsWith("--issues:"):
      issuesPath = arg["--issues:".len .. ^1]
    elif arg.startsWith("--issues="):
      issuesPath = arg["--issues=".len .. ^1]
    else:
      stderr.writeLine(Tag & " unknown option: " & arg)
      quit(2)
  quit(run(markersPath, issuesPath, jsonMode))

when isMainModule:
  main()
