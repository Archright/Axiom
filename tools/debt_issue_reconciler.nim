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
  ProductTruthLabels = ["PRODUCT_TRUTH", "PRODUCT_SUPPORT", "NON_PRODUCT",
                        "STALE", "UNKNOWN"]
  SeverityLabels = ["critical", "high", "medium", "low"]
  CanonicalResolutions = ["FIXED", "FALSE_POSITIVE", "WONT_FIX", "ORPHANED",
                          "UNRESOLVED"]

type
  Issue* = object
    number*: int    ## GitHub issue number
    title*: string
    state*: string  ## "OPEN" / "CLOSED" (case-insensitive)
    stateReason*: string
    labels*: seq[string]
    body*: string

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
    dkMissingProductTruth = "missing-product-truth"
    dkConflictingProductTruth = "conflicting-product-truth"
    dkInvalidProductTruth = "invalid-product-truth"
    dkProductTruthBodyMismatch = "product-truth-body-mismatch"
    dkMissingSeverity = "missing-severity"
    dkConflictingSeverity = "conflicting-severity"
    dkInvalidSeverity = "invalid-severity"
    dkSeverityBodyMismatch = "severity-body-mismatch"
    dkMissingStatus = "missing-status"
    dkStateBodyMismatch = "state-body-mismatch"
    dkMissingResolution = "missing-resolution"
    dkStateResolutionConflict = "state-resolution-conflict"
    dkStateReasonMissing = "state-reason-missing"
    dkStateReasonInvalid = "state-reason-invalid"
    dkStateReasonMismatch = "state-reason-mismatch"
    dkNoncanonicalResolution = "noncanonical-resolution"
    dkTheaterLabelAmbiguous = "theater-label-ambiguous"
    dkLifecycleLabelConflict = "lifecycle-label-conflict"
    dkMissingRequiredField = "missing-required-field"
    dkUnexpectedLabel = "unexpected-label"
    dkUnclassified = "unclassified"

  Drift* = object
    kind*: DriftKind
    issue*: int
    detail*: string

  ReconcileReport* = object
    drifts*: seq[Drift]
    unknownClassification*: seq[string]
    markerCount*: int
    debtIssueCount*: int
    debtLabeledCount*: int
    classifiedCount*: int
    unknownCount*: int
    unclassifiedCount*: int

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

func cleanValue(s: string): string {.raises: [].} =
  result = s.strip(chars = {' ', '\t', '\r', '\n', '`'})
  if result == "_none_":
    result = ""

func hasLabel(iss: Issue; label: string): bool {.raises: [].} =
  let want = label.toLowerAscii
  for l in iss.labels:
    if l.toLowerAscii == want:
      return true

func labelValues(iss: Issue; prefix: string): seq[string] {.raises: [].} =
  let p = prefix.toLowerAscii
  for l in iss.labels:
    let low = l.toLowerAscii
    if low.startsWith(p):
      result.add(low[p.len .. ^1].strip())

func normalizeProductTruth(s: string): string {.raises: [].} =
  cleanValue(s).toUpperAscii.replace("-", "_")

func normalizeSeverity(s: string): string {.raises: [].} =
  cleanValue(s).toLowerAscii

func parseBodyField(body, name: string): string {.raises: [].} =
  ## Parse a `| field | value |` row from the issue form. The form is a
  ## markdown table; values are backticked or `_none_`.
  var start = 0
  while start <= body.len:
    var stop = body.find('\n', start)
    if stop < 0:
      stop = body.len
    let line = body[start ..< stop].strip()
    if line.len >= 2 and line[0] == '|' and line[^1] == '|':
      let parts = line.split('|')
      if parts.len >= 3 and parts[1].strip() == name:
        return cleanValue(parts[2])
    if stop == body.len:
      break
    start = stop + 1

func parseResolution(body: string): string {.raises: [].} =
  var start = 0
  var inSection = false
  while start <= body.len:
    var stop = body.find('\n', start)
    if stop < 0:
      stop = body.len
    let line = body[start ..< stop].strip()
    if inSection:
      if line.startsWith("## "):
        break
      if line.len > 0:
        return cleanValue(line)
    elif line == "## Resolution":
      inSection = true
    if stop == body.len:
      break
    start = stop + 1

func resolutionClass(line: string): string {.raises: [].} =
  let v = cleanValue(line)
  var stop = 0
  while stop < v.len and v[stop] notin {' ', '\t', ':', ',', ';', '(', ')',
                                         '[', ']', '{', '}'}:
    inc stop
  v[0 ..< stop].toUpperAscii

func expectedStateReason(resolution: string): string {.raises: [].} =
  case resolution
  of "FIXED": "COMPLETED"
  of "FALSE_POSITIVE", "WONT_FIX", "ORPHANED": "NOT_PLANNED"
  else: ""

func bodyStatusMatchesState(bodyStatus, state: string): bool {.raises: [].} =
  let b = bodyStatus.toLowerAscii
  if isClosed(state):
    b == "closed"
  else:
    b in ["open", "accepted", "deferred"]

func cmpIssue(a, b: Issue): int {.raises: [].} =
  result = cmp(a.number, b.number)
  if result == 0: result = cmp(a.title, b.title)

func cmpDrift(a, b: Drift): int {.raises: [].} =
  result = cmp(ord(a.kind), ord(b.kind))
  if result == 0: result = cmp(a.issue, b.issue)
  if result == 0: result = cmp(a.detail, b.detail)

func inSync*(r: ReconcileReport): bool {.raises: [].} =
  r.drifts.len == 0

func classifyIssueForm(iss: Issue):
    tuple[drifts: seq[Drift], unknown, classified: bool,
          unclassified: int] {.raises: [].} =
  ## Classify the issue-form fields/labels. `unknown` means a materialized
  ## product-truth:UNKNOWN classification; it is not counted as classified
  ## product truth and is emitted in its own queue. `unclassified` is the
  ## fail-closed lane for a value outside every known contract class.
  let n = iss.number
  let anchor = extractAnchor(iss.title)
  let idPart = if anchor > 0: " (DEBT#" & $anchor & ")" else: ""
  template addFinding(fk: DriftKind; msg: string) =
    result.drifts.add(Drift(kind: fk, issue: n,
      detail: "issue #" & $n & idPart & ": " & msg))
    if fk == dkUnclassified:
      inc result.unclassified

  let ptLabels = labelValues(iss, "product-truth:")
  let sevLabels = labelValues(iss, "severity:")
  let bodyPt = parseBodyField(iss.body, "productTruthImpact")
  let bodySev = parseBodyField(iss.body, "severity")
  let bodyStatus = parseBodyField(iss.body, "status")
  let category = parseBodyField(iss.body, "category")
  let source = parseBodyField(iss.body, "source")
  let resolution = resolutionClass(parseResolution(iss.body))

  if ptLabels.len == 0:
    addFinding(dkMissingProductTruth, "no product-truth:* label")
  elif ptLabels.len > 1:
    addFinding(dkConflictingProductTruth,
      "multiple product-truth labels: " & ptLabels.join(", "))
  else:
    let labelPt = normalizeProductTruth(ptLabels[0])
    if not ProductTruthLabels.contains(labelPt):
      addFinding(dkInvalidProductTruth,
        "invalid product-truth label: " & ptLabels[0])
    elif bodyPt == "":
      addFinding(dkMissingRequiredField,
        "productTruthImpact body field is missing")
    elif normalizeProductTruth(bodyPt) != labelPt:
      addFinding(dkProductTruthBodyMismatch,
        "label " & labelPt & " != body " & normalizeProductTruth(bodyPt))
    elif labelPt == "UNKNOWN":
      result.unknown = true
    else:
      result.classified = true

  if sevLabels.len == 0:
    addFinding(dkMissingSeverity, "no severity:* label")
  elif sevLabels.len > 1:
    addFinding(dkConflictingSeverity,
      "multiple severity labels: " & sevLabels.join(", "))
  else:
    let labelSev = normalizeSeverity(sevLabels[0])
    if not SeverityLabels.contains(labelSev):
      addFinding(dkInvalidSeverity, "invalid severity label: " & sevLabels[0])
    elif bodySev == "":
      addFinding(dkMissingRequiredField, "severity body field is missing")
    elif normalizeSeverity(bodySev) != labelSev:
      addFinding(dkSeverityBodyMismatch,
        "label " & labelSev & " != body " & normalizeSeverity(bodySev))

  if bodyStatus == "":
    addFinding(dkMissingStatus, "status body field is missing")
  elif not bodyStatusMatchesState(bodyStatus, iss.state):
    addFinding(dkStateBodyMismatch,
      "body status '" & bodyStatus & "' != issue state " & iss.state)
    if bodyStatus.toLowerAscii notin ["open", "closed", "accepted", "deferred"]:
      addFinding(dkUnclassified,
        "body status '" & bodyStatus & "' is outside the known status set")

  if resolution == "":
    addFinding(dkMissingResolution, "no ## Resolution value")
  elif not CanonicalResolutions.contains(resolution):
    addFinding(dkNoncanonicalResolution,
      "resolution '" & resolution & "' is outside the canonical vocabulary")
    if resolution == "OPEN" and isClosed(iss.state):
      addFinding(dkStateResolutionConflict,
        "closed issue carries resolution OPEN")
  elif resolution == "UNRESOLVED" and isClosed(iss.state):
    addFinding(dkStateResolutionConflict,
      "closed issue carries resolution UNRESOLVED")
  # ADR-0052 Amendment A1: open WONT_FIX + status:accepted is canonical.
  elif resolution != "UNRESOLVED" and not isClosed(iss.state) and
      not (resolution == "WONT_FIX" and hasLabel(iss, "status:accepted")):
    addFinding(dkStateResolutionConflict,
      "open issue carries terminal resolution " & resolution)

  if isClosed(iss.state):
    let sr = iss.stateReason.toUpperAscii.strip()
    if sr == "":
      addFinding(dkStateReasonMissing, "closed issue has no stateReason")
    elif sr notin ["COMPLETED", "NOT_PLANNED"]:
      addFinding(dkStateReasonInvalid,
        "closed issue stateReason '" & sr & "'")
    else:
      let expected = expectedStateReason(resolution)
      if expected != "" and sr != expected:
        addFinding(dkStateReasonMismatch,
          "resolution " & resolution & " expects " & expected & ", got " & sr)
  else:
    let sr = iss.stateReason.toUpperAscii.strip()
    if sr != "" and sr != "REOPENED":
      addFinding(dkStateReasonInvalid,
        "open issue stateReason '" & sr & "'")

  let kindTheater = hasLabel(iss, "kind:theater")
  let sourceTheater = hasLabel(iss, "source:theater_audit")
  # ADR-0052 Amendment A1: theater_audit label is required iff the body source
  # is theater_audit.
  if kindTheater and not sourceTheater and source == "theater_audit":
    addFinding(dkTheaterLabelAmbiguous,
      "kind:theater without source:theater_audit")
  elif sourceTheater and not kindTheater and category.startsWith("Theater/"):
    addFinding(dkTheaterLabelAmbiguous,
      "Theater category without kind:theater")

  let deferred = hasLabel(iss, "status:deferred")
  let accepted = hasLabel(iss, "status:accepted")
  if deferred and accepted:
    addFinding(dkLifecycleLabelConflict,
      "status:deferred and status:accepted are mutually exclusive")
  elif bodyStatus.toLowerAscii == "deferred" and not deferred:
    addFinding(dkLifecycleLabelConflict,
      "body status deferred without status:deferred")
  elif bodyStatus.toLowerAscii == "accepted" and not accepted:
    addFinding(dkLifecycleLabelConflict,
      "body status accepted without status:accepted")

  if category == "":
    addFinding(dkMissingRequiredField, "category body field is missing")
  if source == "":
    addFinding(dkMissingRequiredField, "source body field is missing")

  for label in iss.labels:
    let low = label.toLowerAscii
    if low == "debt" or low == "source:theater_audit" or
        low == "kind:theater" or low == "status:deferred" or
        low == "status:accepted" or low.startsWith("severity:") or
        low.startsWith("product-truth:"):
      discard
    else:
      addFinding(dkUnexpectedLabel, "unexpected label '" & label & "'")
      addFinding(dkUnclassified,
        "label '" & label & "' is outside the closed taxonomy")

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

  for iss in sortedIssues:
    if not hasLabel(iss, "debt"):
      continue
    inc result.debtLabeledCount
    let form = classifyIssueForm(iss)
    result.drifts.add(form.drifts)
    inc result.unclassifiedCount, form.unclassified
    if form.unknown:
      inc result.unknownCount
      let anchor = extractAnchor(iss.title)
      result.unknownClassification.add("issue #" & $iss.number &
        (if anchor > 0: " (DEBT#" & $anchor & ")" else: ""))
    if form.classified:
      inc result.classifiedCount

  result.drifts.sort(cmpDrift)
  result.unknownClassification.sort()

# ?�?� IO boundaries ?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�?�

proc loadIssuesFromJson*(content: string):
    tuple[ok: bool, error: string, issues: seq[Issue]] {.raises: [].} =
  ## Parse `gh issue list --json number,title,state,stateReason,labels,body`
  ## output. Structural problems are usage errors (caller maps to exit 2),
  ## never silent empty input.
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
    let stateReasonNode = node{"stateReason"}
    let bodyNode = node{"body"}
    var labels: seq[string] = @[]
    let labelsNode = node{"labels"}
    if not isNil(labelsNode):
      if labelsNode.kind != JArray:
        result.error = "issue[" & $i & "].labels must be an array"
        return
      for j in 0 ..< labelsNode.len:
        let labelNode = labelsNode[j]
        if labelNode.kind != JObject:
          result.error = "issue[" & $i & "].labels[" & $j &
            "] must be an object"
          return
        let nameNode = labelNode{"name"}
        if isNil(nameNode) or nameNode.kind != JString:
          result.error = "issue[" & $i & "].labels[" & $j &
            "].name must be a string"
          return
        labels.add(nameNode.getStr)
    result.issues.add(Issue(
      number: numNode.getInt,
      title: if isNil(titleNode) or titleNode.kind != JString: ""
             else: titleNode.getStr,
      state: if isNil(stateNode) or stateNode.kind != JString: ""
             else: stateNode.getStr,
      stateReason: if isNil(stateReasonNode) or
                       stateReasonNode.kind != JString: ""
                   else: stateReasonNode.getStr,
      labels: labels,
      body: if isNil(bodyNode) or bodyNode.kind != JString: ""
            else: bodyNode.getStr))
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
  result["debtLabeledCount"] = newJInt(r.debtLabeledCount)
  result["classifiedCount"] = newJInt(r.classifiedCount)
  result["unknownCount"] = newJInt(r.unknownCount)
  result["unclassifiedCount"] = newJInt(r.unclassifiedCount)
  var unknown = newJArray()
  for item in r.unknownClassification:
    unknown.add(newJString(item))
  result["unknownClassification"] = unknown
  result["markerWithoutIssue"] = bucket(dkMarkerWithoutIssue)
  result["issueWithoutMarker"] = bucket(dkIssueWithoutMarker)
  result["stateMismatch"] = bucket(dkStateMismatch)
  result["aliasMismatch"] = bucket(dkAliasMismatch)
  result["duplicateAnchor"] = bucket(dkDuplicateAnchor)
  result["malformedMarker"] = bucket(dkMalformedMarker)
  result["missingProductTruth"] = bucket(dkMissingProductTruth)
  result["conflictingProductTruth"] = bucket(dkConflictingProductTruth)
  result["invalidProductTruth"] = bucket(dkInvalidProductTruth)
  result["productTruthBodyMismatch"] = bucket(dkProductTruthBodyMismatch)
  result["missingSeverity"] = bucket(dkMissingSeverity)
  result["conflictingSeverity"] = bucket(dkConflictingSeverity)
  result["invalidSeverity"] = bucket(dkInvalidSeverity)
  result["severityBodyMismatch"] = bucket(dkSeverityBodyMismatch)
  result["missingStatus"] = bucket(dkMissingStatus)
  result["stateBodyMismatch"] = bucket(dkStateBodyMismatch)
  result["missingResolution"] = bucket(dkMissingResolution)
  result["stateResolutionConflict"] = bucket(dkStateResolutionConflict)
  result["stateReasonMissing"] = bucket(dkStateReasonMissing)
  result["stateReasonInvalid"] = bucket(dkStateReasonInvalid)
  result["stateReasonMismatch"] = bucket(dkStateReasonMismatch)
  result["noncanonicalResolution"] = bucket(dkNoncanonicalResolution)
  result["theaterLabelAmbiguous"] = bucket(dkTheaterLabelAmbiguous)
  result["lifecycleLabelConflict"] = bucket(dkLifecycleLabelConflict)
  result["missingRequiredField"] = bucket(dkMissingRequiredField)
  result["unexpectedLabel"] = bucket(dkUnexpectedLabel)
  result["unclassified"] = bucket(dkUnclassified)

proc printHuman(r: ReconcileReport) {.raises: [CatchableError].} =
  stdout.writeLine(Tag & " markers: " & $r.markerCount &
    ", debt issues: " & $r.debtIssueCount &
    ", debt-labeled: " & $r.debtLabeledCount)
  stdout.writeLine(Tag & " product truth: classified=" & $r.classifiedCount &
    ", unknown=" & $r.unknownCount &
    ", unclassified=" & $r.unclassifiedCount)
  for d in r.drifts:
    stdout.writeLine(Tag & " " & $d.kind & ": " & d.detail)
  if r.inSync:
    stdout.writeLine(Tag & " PASS (in sync)")
  else:
    stdout.writeLine(Tag & " FAIL: " & $r.drifts.len & " drift(s), " &
      $r.unclassifiedCount & " unclassified")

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
