## Regression tests for the nimtry v3 Identity Ledger + Measurement Ledger.
##
## Invariants under test:
##   1. A measurement-only change never changes the identity id.
##   2. A worsened measurement or an extra occurrence is a regression.
##   3. An improved measurement is accepted and reported.
##   4. A disappeared identity is resolved, never a regression.
##   5. Same-subject occurrences aggregate without colliding identities.

import std/[json, tables, unittest]
import gate/rule_patterns
import gate/nimtry/nimtry_cli

const
  TestHead = "0123456789abcdef0123456789abcdef01234567"
  TestCreated = "2026-12-20T00:00:00+09:00"

proc art(rule, detail: string; file = "src/example.nim";
         severity = "warning"): ArchitectureViolationArtifact =
  ArchitectureViolationArtifact(rule: rule, detail: detail,
    files: @[file], severity: severity)

proc sloc(file: string; line: int; name: string; n: int;
          severity = "warning"): ArchitectureViolationArtifact =
  art("SOLID", "[soc-surface-area] " & file & ":" & $line & " function " &
    name & " spans " & $n & " effective SLOC (max 50)", file, severity)

proc bareExcept(file: string; line: int): ArchitectureViolationArtifact =
  art("SAFETY-bare-except", "[safety-forbidden-patterns] " & file & ":" & $line &
    " bare 'except:' without exception type. Use 'except CatchableError: ' or specific type.",
    file, "error")

suite "nimtry v3 identity ledger":

  test "measurement-only changes keep the identity stable":
    let a = buildNimtryLedger(@[sloc("src/a.nim", 10, "f", 80)])
    let b = buildNimtryLedger(@[sloc("src/a.nim", 42, "f", 79)])
    check a.len == 1
    check b.len == 1
    check a[0].id == b[0].id
    check a[0].measurement.observed == 80.0
    check b[0].measurement.observed == 79.0

  test "same-name functions in one file stay distinct via ordinal":
    let ledger = buildNimtryLedger(@[
      sloc("src/a.nim", 100, "walk", 90),
      sloc("src/a.nim", 20, "walk", 60)])
    check ledger.len == 2
    check ledger[0].subject != ledger[1].subject
    check ledger[0].id != ledger[1].id

  test "repeated line-site violations aggregate into one counted identity":
    let ledger = buildNimtryLedger(@[
      bareExcept("src/a.nim", 10),
      bareExcept("src/a.nim", 20),
      bareExcept("src/a.nim", 30)])
    check ledger.len == 1
    check ledger[0].anchorCount == 3
    check ledger[0].measurement.metric == "occurrences"
    check ledger[0].measurement.occurrences == 3
    check ledger[0].measurement.observed == 3.0

  test "improved measurement is accepted and reported as improvement":
    let base = parseNimtryBaselineV3(renderNimtryBaselineV3(
      @[sloc("src/a.nim", 10, "f", 80)], TestCreated, 1321, TestHead))
    check base.valid
    let current = buildNimtryLedger(@[sloc("src/a.nim", 11, "f", 65)])
    let verdict = judgeNimtryLedger(base, current)
    check verdict.newIds.len == 0
    check verdict.worseIds.len == 0
    check verdict.improvedIds.len == 1
    check verdict.resolvedIds.len == 0

  test "worsened measurement is a regression":
    let base = parseNimtryBaselineV3(renderNimtryBaselineV3(
      @[sloc("src/a.nim", 10, "f", 80)], TestCreated, 1321, TestHead))
    let current = buildNimtryLedger(@[sloc("src/a.nim", 10, "f", 90)])
    let verdict = judgeNimtryLedger(base, current)
    check verdict.worseIds.len == 1
    check verdict.newIds.len == 0

  test "extra occurrence of an aggregated identity is a regression":
    let base = parseNimtryBaselineV3(renderNimtryBaselineV3(
      @[bareExcept("src/a.nim", 10), bareExcept("src/a.nim", 20)],
      TestCreated, 1321, TestHead))
    let current = buildNimtryLedger(@[
      bareExcept("src/a.nim", 10), bareExcept("src/a.nim", 20),
      bareExcept("src/a.nim", 30)])
    let verdict = judgeNimtryLedger(base, current)
    check verdict.newIds.len == 0
    check verdict.worseIds.len == 1

  test "new identity is a regression and absent identity is resolved":
    let base = parseNimtryBaselineV3(renderNimtryBaselineV3(
      @[sloc("src/a.nim", 10, "f", 80)], TestCreated, 1321, TestHead))
    let current = buildNimtryLedger(@[sloc("src/b.nim", 10, "g", 80)])
    let verdict = judgeNimtryLedger(base, current)
    check verdict.newIds.len == 1
    check verdict.resolvedIds.len == 1
    check verdict.worseIds.len == 0

  test "rendered active baseline parses and self-verifies":
    let rendered = renderNimtryBaselineV3(@[
      sloc("src/a.nim", 10, "f", 80),
      bareExcept("src/a.nim", 20)], TestCreated, 1321, TestHead)
    let parsed = parseNimtryBaselineV3(rendered)
    check parsed.valid
    check parsed.version == 3
    check parsed.state == "active"
    check parsed.totalViolations == 2
    check parsed.uniqueIdentities == 2
    check len(parsed.anchors) == 2
    # deterministic serialization for the same inputs
    check renderNimtryBaselineV3(@[
      sloc("src/a.nim", 10, "f", 80),
      bareExcept("src/a.nim", 20)], TestCreated, 1321, TestHead) == rendered

  test "tampered identity id is rejected":
    let rendered = renderNimtryBaselineV3(@[sloc("src/a.nim", 10, "f", 80)],
      TestCreated, 1321, TestHead)
    var node = parseJson(rendered)
    node["violations"][0]["id"] = %"0000000000000000000000000000000000000000000000000000000000000000"
    check not parseNimtryBaselineV3(node.pretty).valid

  test "tampered anchor sum is rejected":
    let rendered = renderNimtryBaselineV3(@[sloc("src/a.nim", 10, "f", 80)],
      TestCreated, 1321, TestHead)
    var node = parseJson(rendered)
    node["total_violations"] = %999
    check not parseNimtryBaselineV3(node.pretty).valid

  test "zero state requires a positive extent and a 40-hex measured head":
    let zero = renderNimtryBaselineV3(@[], TestCreated, 1321, TestHead)
    let parsed = parseNimtryBaselineV3(zero)
    check parsed.valid
    check parsed.state == "zero"
    check len(parsed.anchors) == 0
    let verdict = judgeNimtryLedger(parsed, @[])
    check verdict.valid
    check verdict.newIds.len == 0
    let withViolation = judgeNimtryLedger(parsed,
      buildNimtryLedger(@[sloc("src/a.nim", 10, "f", 80)]))
    check withViolation.newIds.len == 1
    check not parseNimtryBaselineV3(
      renderNimtryBaselineV3(@[], TestCreated, 0, TestHead)).valid
    check not parseNimtryBaselineV3(
      renderNimtryBaselineV3(@[], TestCreated, 1321, "")).valid

  test "legacy v2 baseline is rejected":
    let legacy = $(%*{"version": 2, "total_violations": 1,
      "violations": [{"id": "abc"}]})
    check not parseNimtryBaselineV3(legacy).valid
