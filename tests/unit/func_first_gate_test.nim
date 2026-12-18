## func_first_gate_test — judgment, attribution and ratchet logic of the
## compiler-authority func-first gate.
##
## The gate's authority is the Nim compiler's own effect system
## (`std/effecttraits.hasNoSideEffects`). These tests cover the pure judgment
## core (probe parsing, include-closure attribution, fingerprint
## line-independence, count ratchet) and one end-to-end compiler probe against
## an in-repo fixture module so the oracle path itself is exercised.

import std/[algorithm, os, osproc, sequtils, streams, strutils, tables,
            tempfiles, unittest]
import tools/ci/func_first_gate

const FixtureDir = currentSourcePath().parentDir() / ".." / "fixtures" / "func_first"

func v(rule: Rule, file: string, detailKey: string; line = 1): Violation =
  Violation(rule: rule, file: file, detailKey: detailKey, line: line, detail: detailKey)

func idOf(rule: Rule, file, detailKey: string): string =
  fingerprint(v(rule, file, detailKey))

suite "func first gate — candidate enumeration":
  test "top-level proc names are extracted, operators included, duplicates collapsed":
    let names = extractProcNames(
      "proc alpha*(x: int): int = x\n" &
      "  proc nested(): int = 1\n" &
      "proc alpha*(x: string): string = x\n" &
      "proc `+`*(a, b: int): int = a + b\n" &
      "proc `=sink`*(a, b: int) = discard\n" &
      "func notACandidate(): int = 1\n" &
      "# proc commentedOut(): int = 1\n" &
      "let x = 1\n")
    let expected: seq[string] = @["+", "=sink", "alpha", "nested"]
    check names == expected

  test "indented proc declarations (inline modules) are still candidates":
    check extractProcNames("  proc indented(): int = 1\n") == @["indented"]

  test "a name that merely starts with 'proc' is not a declaration":
    check extractProcNames("procedureCall()\nprocessor = 1\n").len == 0

suite "func first gate — oracle row decoding":
  test "a well-formed oracle row parses all fields":
    let line = OraclePrefix & "pureOne\tnskProc\ttrue\ttrue\t/tree/src/core/a.nim\t12"
    let (ok, row) = parseProbeLine(line)
    check ok
    check row.name == "pureOne"
    check row.symKind == "nskProc"
    check row.noSE
    check row.hasBody
    check row.defFile == "/tree/src/core/a.nim"
    check row.defLine == 12

  test "malformed rows are rejected rather than guessed":
    check parseProbeLine("not an oracle row")[0] == false
    check parseProbeLine(OraclePrefix & "short\trow")[0] == false

  test "a non-numeric line number degrades to zero without losing the row":
    let line = OraclePrefix & "f\tnskProc\ttrue\ttrue\t/tree/a.nim\tNaN"
    let (ok, row) = parseProbeLine(line)
    check ok
    check row.defLine == 0

  test "output with noise around oracle rows yields only oracle rows":
    let output = "hint: something\n" & OraclePrefix & "a\tnskProc\ttrue\ttrue\t/t/a.nim\t1\n" &
                 "warning: other\n"
    check parseOracleOutput(output, "/t").len == 1

  test "compiler-refused candidates are parsed as named skips":
    let output = SkipPrefix & "`poison`\n" & OraclePrefix & "a\tnskProc\tfalse\ttrue\t/t/a.nim\t1\n"
    check parseSkipNames(output) == @["poison"]

suite "func first gate — compiler-authority classification":
  test "only proc + body + compiler-proven no-side-effect is a violation":
    let rows = @[
      OracleRow(name: "pureProc", symKind: "nskProc", noSE: true, hasBody: true,
                defFile: "/tree/src/core/a.nim", defLine: 3),
      OracleRow(name: "impureProc", symKind: "nskProc", noSE: false, hasBody: true,
                defFile: "/tree/src/core/a.nim", defLine: 4),
      OracleRow(name: "alreadyFunc", symKind: "nskFunc", noSE: true, hasBody: true,
                defFile: "/tree/src/core/a.nim", defLine: 5),
      OracleRow(name: "forwardDecl", symKind: "nskProc", noSE: true, hasBody: false,
                defFile: "/tree/src/core/a.nim", defLine: 6),
    ]
    let hits = rowsToViolations(rows, "/tree", @["src/core/a.nim"])
    check hits.len == 1
    check hits[0].rule == rPureProc
    check hits[0].file == "src/core/a.nim"
    check hits[0].detailKey == "pureProc"
    check hits[0].line == 3

  test "stdlib or imported definitions never leak into the violation set":
    let rows = @[
      OracleRow(name: "stdHelper", symKind: "nskProc", noSE: true, hasBody: true,
                defFile: "/opt/nim/lib/pure/os.nim", defLine: 10),
    ]
    check rowsToViolations(rows, "/tree", @["src/core/a.nim"]) == []

  test "an included fragment's pure proc is attributed to the fragment file":
    let rows = @[
      OracleRow(name: "fragPure", symKind: "nskProc", noSE: true, hasBody: true,
                defFile: "/tree/src/core/frag.nim", defLine: 2),
    ]
    let hits = rowsToViolations(rows, "/tree",
                                @["src/core/root.nim", "src/core/frag.nim"])
    check hits.len == 1
    check hits[0].file == "src/core/frag.nim"

  test "firstErrorLine reports the first compiler diagnostic only":
    let output = "hint: x\n/t/a.nim(2, 3) Error: undeclared identifier: 'y'\nmore\n"
    check firstErrorLine(output) == "/t/a.nim(2, 3) Error: undeclared identifier: 'y'"
    check firstErrorLine("hint: clean\n") == ""

suite "func first gate — probe source generation":
  test "the probe includes the target, imports strutils, and guards each name":
    let src = buildProbeSource("../src/core/a.nim", @["alpha", "`+`"])
    check "include \"../src/core/a.nim\"" in src
    check "import std/strutils" in src
    check "when declared(`alpha`):" in src
    check "when compiles(auditOne(`alpha`)):" in src
    check "auditSkip(`alpha`)" in src

suite "func first gate — fingerprint identity":
  test "fingerprint is line-independent and path-normalized":
    check fingerprint(v(rPureProc, "src/core/a.nim", "f", 10)) ==
          fingerprint(v(rPureProc, "src\\core\\a.nim", "f", 99))
    check fingerprint(v(rPureProc, "./src/core/a.nim", "f")) ==
          fingerprint(v(rPureProc, "src/core/a.nim", "f"))

  test "rule and detail key are part of identity":
    check idOf(rPureProc, "a.nim", "f") != idOf(rPureProc, "a.nim", "g")
    check idOf(rPureProc, "a.nim", "module") != idOf(rUnjudgeable, "a.nim", "module")

  test "foldPath strips the tree prefix and keeps relative paths stable":
    check foldPath("/tree", "/tree/src/core/a.nim") == "src/core/a.nim"
    check foldPath("/tree", "src/core/a.nim") == "src/core/a.nim"

suite "func first gate — count ratchet":
  let cleanAnchors = initTable[string, int]()

  test "an unknown fingerprint is a regression":
    let r = judge(@[v(rPureProc, "src/core/a.nim", "new")], cleanAnchors)
    check r.len == 1
    check r[0].observed == 1
    check r[0].anchored == 0

  test "observed equal to anchored passes; below anchored passes too":
    let fp = idOf(rPureProc, "src/core/a.nim", "f")
    var anchors = initTable[string, int]()
    anchors[fp] = 2
    check judge(@[v(rPureProc, "src/core/a.nim", "f"), v(rPureProc, "src/core/a.nim", "f")],
                anchors) == []
    check judge(@[v(rPureProc, "src/core/a.nim", "f")], anchors) == []

  test "a second copy of an anchored defect is caught":
    let fp = idOf(rPureProc, "src/core/a.nim", "f")
    var anchors = initTable[string, int]()
    anchors[fp] = 1
    let r = judge(@[v(rPureProc, "src/core/a.nim", "f", 10),
                    v(rPureProc, "src/core/a.nim", "f", 40)], anchors)
    check r.len == 1
    check r[0].observed == 2
    check r[0].anchored == 1
    check r[0].extraLines == @[40]

  test "anchorCounts and judge agree on grouping":
    let vs = @[v(rPureProc, "a.nim", "f"), v(rPureProc, "a.nim", "f"),
               v(rUnjudgeable, "b.nim", "module")]
    let counts = anchorCounts(vs)
    check counts.len == 2
    check counts[idOf(rPureProc, "a.nim", "f")] == 2
    check counts[idOf(rUnjudgeable, "b.nim", "module")] == 1

  test "judge output is sorted deterministically regardless of input order":
    let ja = judge(@[v(rPureProc, "z.nim", "f"), v(rPureProc, "a.nim", "f")], cleanAnchors)
    let jb = judge(@[v(rPureProc, "a.nim", "f"), v(rPureProc, "z.nim", "f")], cleanAnchors)
    check ja.mapIt(it.fingerprint) == jb.mapIt(it.fingerprint)
    check ja[0].file == "a.nim"

suite "func first gate — end-to-end compiler probe":
  ## The judge is the compiler itself. Run the built-in probe machinery over
  ## the fixture module (a pure proc, an impure proc and a func) and demand
  ## exactly the compiler's verdict, not a text heuristic.
  test "the compiler probe classifies the fixture by its effect system":
    let tree = createTempDir("axiom_func_first_test_", "")
    try:
      createDir(tree / "src" / "core" / "lint")
      writeFile(tree / "src" / "core" / "lint" / "discard_result_linter.nim",
                "# empty linter stand-in for the isolated fixture tree\n")
      for f in walkDir(FixtureDir):
        if f.path.endsWith(".nim"):
          copyFile(f.path, tree / "src" / "core" / extractFilename(f.path))
      let nimExe = getCurrentCompilerExe()
      let want = extractProcNames(readFile(FixtureDir / "sample_module.nim"))
      let probeDir = tree / ".probe"
      createDir(probeDir)
      let targetAbs = tree / "src" / "core" / "sample_module.nim"
      let includeRel = relativePath(targetAbs, probeDir).replace('\\', '/')
      writeFile(probeDir / "probe.nim", buildProbeSource(includeRel, want))
      writeFile(probeDir / "driver.nim", "import probe\n")
      let pkgPaths = injectPackagePaths()
      var args = oracleFlags(tree, nimExe, pkgPaths, probeDir / "nc")
      args.add probeDir / "driver.nim"
      let p = startProcess(nimExe, workingDir = tree, args = args,
                           options = {poStdErrToStdOut, poUsePath})
      let outp = p.outputStream.readAll()
      discard waitForExit(p)
      p.close()
      let rows = parseOracleOutput(outp, tree)
      let hits = rowsToViolations(rows, tree, @["src/core/sample_module.nim"])
      check rows.len == 2
      check hits.len == 1
      check hits[0].rule == rPureProc
      check hits[0].file == "src/core/sample_module.nim"
      check hits[0].detailKey == "pureAdd"
      check rows.anyIt(it.name == "impureLog" and not it.noSE)
    finally:
      removeDir(tree)
