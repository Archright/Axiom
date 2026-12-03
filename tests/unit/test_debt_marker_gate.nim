## Unit tests for gate/runners/debt_marker_gate — offline marker grammar gate.
##
## Covers the accepted grammar (#<int>, DEBT#<int>, full issue URL), the
## rejected forms (empty, unknown prefix, malformed number, padded id), a clean
## tree, and deterministic ordering. Uses temp dirs; no network.
##
## Run: nim c --hints:off -r tests/unit/test_debt_marker_gate.nim

import std/[os, strutils, unittest]
import gate/runners/debt_marker_gate

proc freshRoot(tag: string): string =
  result = getTempDir() / ("axiom_debt_marker_" & tag & "_" & $getCurrentProcessId())
  if dirExists(result): removeDir(result)
  createDir(result / "src")

proc drop(root: string) =
  if dirExists(root): removeDir(root)

suite "marker grammar — accepted forms":
  test "#123 is canonical":
    let v = validateMarker("#123")
    check v.ok
    check v.form == mfCanonical
    check v.issue == 123

  test "DEBT#123 is the legacy alias":
    let v = validateMarker("DEBT#123")
    check v.ok
    check v.form == mfLegacy
    check v.issue == 123

  test "full issue URL is accepted":
    let v = validateMarker("https://github.com/Archright/Axiom/issues/456")
    check v.ok
    check v.form == mfUrl
    check v.issue == 456

suite "marker grammar — rejected forms":
  test "empty id":
    check not validateMarker("").ok

  test "unknown prefix":
    check not validateMarker("FOO#1").ok
    check not validateMarker("DEBT-CI#1").ok
    check not validateMarker("#1junk").ok

  test "garbage number after canonical prefix":
    check not validateMarker("#").ok
    check not validateMarker("#abc").ok
    check not validateMarker("#12x").ok

  test "garbage number after legacy prefix":
    check not validateMarker("DEBT#").ok
    check not validateMarker("DEBT#abc").ok

  test "leading zero is malformed":
    check not validateMarker("#0123").ok
    check not validateMarker("DEBT#0123").ok
    check not validateMarker("https://github.com/Archright/Axiom/issues/0123").ok

  test "wrong repository URL":
    check not validateMarker("https://github.com/Other/Repo/issues/1").ok

  test "padded id is rejected":
    check not validateMarker(" #123").ok
    check not validateMarker("#123 ").ok

suite "tree scan — clean and violating trees":
  test "clean tree has no violations and exits 0":
    let root = freshRoot("clean")
    defer: drop(root)
    writeFile(root / "src" / "ok.nim", """
proc a() {.axiomDebt: "#123".} =
  discard

proc b() {.axiomDebt: "DEBT#124".} =
  discard

proc c() {.axiomDebt: "https://github.com/Archright/Axiom/issues/125".} =
  discard
""")
    let report = analyzeMarkers(scanDebtPragmas(root / "src"))
    check report.total == 3
    check report.findings.len == 3
    check report.violations.len == 0
    check runMarkerGate(root) == 0

  test "invalid markers are violations and exit non-zero":
    let root = freshRoot("invalid")
    defer: drop(root)
    writeFile(root / "src" / "bad.nim", """
proc a() {.axiomDebt: "".} =
  discard

proc b() {.axiomDebt: "FOO#1".} =
  discard

proc c() {.axiomDebt: "#abc".} =
  discard

proc d() {.axiomDebt: "#0123".} =
  discard
""")
    let report = analyzeMarkers(scanDebtPragmas(root / "src"))
    check report.violations.len == 4
    check runMarkerGate(root) == 1

  test "duplicate issue numbers are warnings, not violations":
    let root = freshRoot("dup")
    defer: drop(root)
    writeFile(root / "src" / "dup.nim", """
proc a() {.axiomDebt: "#42".} =
  discard

proc b() {.axiomDebt: "#42".} =
  discard
""")
    let report = analyzeMarkers(scanDebtPragmas(root / "src"))
    check report.violations.len == 0
    check report.warnings.len == 1
    check "duplicate marker for issue #42" in report.warnings[0]
    check runMarkerGate(root) == 0

  test "findings are in deterministic order":
    let root = freshRoot("order")
    defer: drop(root)
    writeFile(root / "src" / "b.nim", """
proc z() {.axiomDebt: "#9".} =
  discard
""")
    writeFile(root / "src" / "a.nim", """
proc y() {.axiomDebt: "#5".} =
  discard
""")
    let first = analyzeMarkers(scanDebtPragmas(root / "src"))
    let second = analyzeMarkers(scanDebtPragmas(root / "src"))
    var order1, order2: seq[string]
    for f in first.findings: order1.add(f.file & ":" & $f.line)
    for f in second.findings: order2.add(f.file & ":" & $f.line)
    check order1 == order2
    check first.findings.len == 2
