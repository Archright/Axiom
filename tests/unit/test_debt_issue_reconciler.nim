## Unit tests for tools/debt_issue_reconciler ??offline issue/marker drift.
##
## Covers in-sync, marker-without-issue, issue-without-marker, legacy alias,
## state mismatch, malformed markers, and malformed input JSON. It also pins
## the identity split from contract 6: legacy `DEBT#<n>` resolves through the
## issue title anchor, canonical `#<n>` names the GitHub issue number. The marker side
## is the `debt_marker_gate --json` projection, so these tests exercise the
## transport contract without importing a gate module. Uses temp dirs; no
## network and no `gh`.
##
## Run: nim c --hints:off -r tests/unit/test_debt_issue_reconciler.nim

import std/[json, os, unittest]
import ../../tools/debt_issue_reconciler

proc freshDir(tag: string): string =
  result = getTempDir() / ("axiom_debt_reconcile_" & tag & "_" &
    $getCurrentProcessId())
  if dirExists(result): removeDir(result)
  createDir(result)

proc drop(root: string) =
  if dirExists(root): removeDir(root)

func issue(number: int; title, state: string): Issue =
  Issue(number: number, title: title, state: state)

proc markerJson(id, form: string; issue: int): string =
  $ %*{
    "total": 1,
    "findings": [{
      "id": id,
      "form": form,
      "issue": issue,
      "file": "src/a.nim",
      "line": 1
    }],
    "violations": [],
    "warnings": []
  }

func kindsOf(r: ReconcileReport): seq[DriftKind] =
  for d in r.drifts: result.add(d.kind)

suite "reconcile ??drift classification":
  test "in sync: canonical marker matches an open anchored issue":
    let loaded = loadMarkersFromJson(markerJson("#123", "#<int>", 123))
    check loaded.ok
    let report = reconcile(loaded.markers, @[issue(123, "DEBT#123 leak", "OPEN")],
      loaded.violations, loaded.total)
    check report.inSync
    check report.drifts.len == 0

  test "marker without a matching issue anchor":
    let loaded = loadMarkersFromJson(markerJson("#999", "#<int>", 999))
    check loaded.ok
    let report = reconcile(loaded.markers, @[issue(123, "DEBT#123 leak", "OPEN")],
      loaded.violations, loaded.total)
    check not report.inSync
    check dkMarkerWithoutIssue in kindsOf(report)

  test "open issue with no marker":
    let loaded = loadMarkersFromJson(
      """{"total":0,"findings":[],"violations":[],"warnings":[]}""")
    check loaded.ok
    let report = reconcile(loaded.markers, @[issue(5, "DEBT#5 pending", "OPEN")],
      loaded.violations, loaded.total)
    check not report.inSync
    check dkIssueWithoutMarker in kindsOf(report)

  test "legacy DEBT# alias is reported as alias drift":
    let loaded = loadMarkersFromJson(markerJson("DEBT#123", "DEBT#<int>", 123))
    check loaded.ok
    let report = reconcile(loaded.markers, @[issue(123, "DEBT#123 leak", "OPEN")],
      loaded.violations, loaded.total)
    check not report.inSync
    check dkAliasMismatch in kindsOf(report)

  test "marker pointing at a closed issue is a state mismatch":
    let loaded = loadMarkersFromJson(markerJson("#123", "#<int>", 123))
    check loaded.ok
    let report = reconcile(loaded.markers, @[issue(123, "DEBT#123 done", "CLOSED")],
      loaded.violations, loaded.total)
    check dkStateMismatch in kindsOf(report)

  test "gate grammar violation is reported as a malformed marker":
    let loaded = loadMarkersFromJson(
      """{"total":1,"findings":[],"violations":["src/a.nim:1: invalid axiomDebt '#abc': malformed"],"warnings":[]}""")
    check loaded.ok
    check loaded.markers.len == 0
    check loaded.violations.len == 1
    let report = reconcile(loaded.markers, @[], loaded.violations, loaded.total)
    check dkMalformedMarker in kindsOf(report)

  test "unrelated issues without an anchor are ignored":
    let loaded = loadMarkersFromJson(
      """{"total":0,"findings":[],"violations":[],"warnings":[]}""")
    check loaded.ok
    let report = reconcile(loaded.markers,
      @[issue(7, "chore: release v1.2.3", "OPEN")], loaded.violations, loaded.total)
    check report.inSync
    check report.debtIssueCount == 0

  test "legacy marker resolves through the title anchor when numbers differ":
    let loaded = loadMarkersFromJson(markerJson("DEBT#554", "DEBT#<int>", 554))
    check loaded.ok
    let report = reconcile(loaded.markers,
      @[issue(384, "leak (DEBT#554)", "OPEN")], loaded.violations, loaded.total)
    check report.drifts.len == 1
    check dkAliasMismatch in kindsOf(report)

  test "canonical marker names the issue number, not the debt id":
    let loaded = loadMarkersFromJson(markerJson("#384", "#<int>", 384))
    check loaded.ok
    let report = reconcile(loaded.markers,
      @[issue(384, "leak (DEBT#554)", "OPEN")], loaded.violations, loaded.total)
    check report.inSync

  test "canonical marker does not resolve through the debt anchor":
    let loaded = loadMarkersFromJson(markerJson("#554", "#<int>", 554))
    check loaded.ok
    let report = reconcile(loaded.markers,
      @[issue(384, "leak (DEBT#554)", "OPEN")], loaded.violations, loaded.total)
    check not report.inSync
    check dkMarkerWithoutIssue in kindsOf(report)
    check dkIssueWithoutMarker in kindsOf(report)

  test "bare #<n> text is not a debt title anchor":
    check extractAnchor("landed in PR #366") == 0
    let loaded = loadMarkersFromJson(
      """{"total":0,"findings":[],"violations":[],"warnings":[]}""")
    check loaded.ok
    let report = reconcile(loaded.markers,
      @[issue(375, "[english-only] landed in PR #366", "OPEN")],
      loaded.violations, loaded.total)
    check report.inSync
    check report.debtIssueCount == 0

  test "two issues sharing a real DEBT# anchor are duplicate drift":
    let loaded = loadMarkersFromJson(
      """{"total":0,"findings":[],"violations":[],"warnings":[]}""")
    check loaded.ok
    let report = reconcile(loaded.markers,
      @[issue(1, "first (DEBT#318)", "OPEN"),
        issue(2, "second (DEBT#318)", "OPEN")], loaded.violations, loaded.total)
    check dkDuplicateAnchor in kindsOf(report)

suite "issues JSON loading":
  test "valid array of issues loads":
    let loaded = loadIssuesFromJson("""[
      {"number": 123, "title": "DEBT#123 leak", "state": "OPEN", "labels": []}
    ]""")
    check loaded.ok
    check loaded.issues.len == 1
    check loaded.issues[0].number == 123
    check loaded.issues[0].state == "OPEN"

  test "malformed JSON is a usage/IO error":
    let loaded = loadIssuesFromJson("{ not json")
    check not loaded.ok
    check loaded.error.len > 0

  test "non-array JSON is a usage/IO error":
    let loaded = loadIssuesFromJson("""{"number": 1}""")
    check not loaded.ok

suite "markers JSON loading":
  test "missing findings array is a usage/IO error":
    let loaded = loadMarkersFromJson("""{"total":0}""")
    check not loaded.ok

  test "malformed JSON is a usage/IO error":
    let loaded = loadMarkersFromJson("{ not json")
    check not loaded.ok

  test "finding without an integer issue is a usage/IO error":
    let loaded = loadMarkersFromJson(
      """{"total":1,"findings":[{"id":"#1","form":"#<int>","file":"a.nim","line":1}]}""")
    check not loaded.ok

suite "run":
  test "run exits 2 on malformed issues file":
    let root = freshDir("run_bad")
    defer: drop(root)
    let markersPath = root / "markers.json"
    let issuesPath = root / "issues.json"
    writeFile(markersPath,
      """{"total":0,"findings":[],"violations":[],"warnings":[]}""")
    writeFile(issuesPath, "{ not json")
    check run(markersPath, issuesPath, false) == 2

  test "run exits 0 when in sync":
    let root = freshDir("run_sync")
    defer: drop(root)
    let markersPath = root / "markers.json"
    let issuesPath = root / "issues.json"
    writeFile(markersPath, markerJson("#123", "#<int>", 123))
    writeFile(issuesPath, """[
      {"number": 123, "title": "DEBT#123 leak", "state": "OPEN"}
    ]""")
    check run(markersPath, issuesPath, false) == 0

  test "run exits 1 on drift":
    let root = freshDir("run_drift")
    defer: drop(root)
    let markersPath = root / "markers.json"
    let issuesPath = root / "issues.json"
    writeFile(markersPath, markerJson("#999", "#<int>", 999))
    writeFile(issuesPath, """[
      {"number": 123, "title": "DEBT#123 leak", "state": "OPEN"}
    ]""")
    check run(markersPath, issuesPath, false) == 1

  test "json report exposes the drift buckets":
    let loaded = loadMarkersFromJson(markerJson("#999", "#<int>", 999))
    let report = reconcile(loaded.markers,
      @[issue(123, "DEBT#123 leak", "OPEN")], loaded.violations, loaded.total)
    let node = reportToJson(report)
    check node{"inSync"}.getBool == false
    check node{"markerWithoutIssue"}.len == 1
