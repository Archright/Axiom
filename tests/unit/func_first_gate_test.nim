## func_first_gate_test — judgment, attribution, ratchet, baseline schema and
## compiler-probe coverage of the compiler-authority func-first gate.
##
## The gate's authority is the Nim compiler's own effect system
## (`std/effecttraits.hasNoSideEffects` / `getRaisesList`). These tests cover
## the pure judgment core, the baseline binding/schema, and an end-to-end
## compiler-probe tree containing a zero-proc module, a broken zero-proc
## module, a raising func, a cast(noSideEffect) proc, and an intentional
## `{.error.}` poison stub (negative compilation contract).

import std/[algorithm, json, os, osproc, sequtils, sets, streams, strutils,
            tables, tempfiles, unittest]
import ci/func_first_gate

const FixtureDir = currentSourcePath().parentDir() / ".." / "fixtures" / "func_first"

func v(rule: Rule, file: string, detailKey: string; line = 1): Violation =
  Violation(rule: rule, file: file, detailKey: detailKey, line: line, detail: detailKey)

func idOf(rule: Rule, file, detailKey: string): string =
  fingerprint(v(rule, file, detailKey))

func row(name, symKind: string; noSE = true; hasBody = true;
         raises = ""; raisesPragma = "none"; nseCast = false;
         defFile = "/tree/src/core/a.nim"; defLine = 1): OracleRow =
  OracleRow(name: name, symKind: symKind, noSE: noSE, hasBody: hasBody,
            defFile: defFile, defLine: defLine, raises: raises,
            raisesPragma: raisesPragma, nseCast: nseCast)

proc runCheck(tree, nimExe, driverPath, probeDir: string): (int, string) =
  let pkgPaths = injectPackagePaths()
  var args = oracleFlags(tree, nimExe, pkgPaths, probeDir)
  args.add driverPath
  let p = startProcess(nimExe, workingDir = tree, args = args,
                       options = {poStdErrToStdOut, poUsePath})
  let outp = p.outputStream.readAll()
  let code = waitForExit(p)
  p.close()
  (code, outp)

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

  test "routine names include both proc and func for the raises audit":
    let names = extractRoutineNames(
      "proc alpha(): int = 1\n" &
      "func beta(): int = 2\n" &
      "func alpha(): int = 3\n")
    check names == @["alpha", "beta"]

  test "error-pragma stubs are recognized for proc, func and backtick operators":
    let src = "proc normal(x: int): int = x\n" &
              "proc poisonA*() {.error: \"no\".} = discard\n" &
              "proc `=copy`*(a, b: int) {.error.} = discard\n" &
              "proc multiLine*(x = 1) {.error: \"multi\".} =\n  discard\n" &
              "func poisonFunc*() {.error.} = discard\n" &
              "func `=sink`*(a, b: int) {.\n  error: \"wrapped\".}\n"
    check extractErrorStubNames(src) == @["=copy", "=sink", "multiLine", "poisonA", "poisonFunc"]

suite "func first gate — oracle row decoding":
  test "a well-formed oracle row parses all nine fields":
    let line = OraclePrefix & "pureOne\tnskProc\ttrue\ttrue\t/tree/src/core/a.nim\t12\tValueError\tnonempty\ttrue"
    let (ok, r) = parseProbeLine(line)
    check ok
    check r.name == "pureOne"
    check r.symKind == "nskProc"
    check r.noSE
    check r.hasBody
    check r.defFile == "/tree/src/core/a.nim"
    check r.defLine == 12
    check r.raises == "ValueError"
    check r.raisesPragma == "nonempty"
    check r.nseCast

  test "malformed rows are rejected rather than guessed":
    check parseProbeLine("not an oracle row")[0] == false
    check parseProbeLine(OraclePrefix & "short\trow")[0] == false
    check parseProbeLine(OraclePrefix & "a\tnskProc\ttrue\ttrue\t/t/a.nim\t1")[0] == false

  test "a non-numeric line number degrades to zero without losing the row":
    let line = OraclePrefix & "f\tnskProc\ttrue\ttrue\t/tree/a.nim\tNaN\t\tnone\tfalse"
    let (ok, r) = parseProbeLine(line)
    check ok
    check r.defLine == 0

  test "output with noise around oracle rows yields only oracle rows":
    let output = "hint: something\n" & OraclePrefix &
                 "a\tnskProc\ttrue\ttrue\t/t/a.nim\t1\t\tnone\tfalse\nwarning: other\n"
    check parseOracleOutput(output, "/t").len == 1

  test "compiler-refused candidates are parsed as named skips":
    let output = SkipPrefix & "`poison`\n" & OraclePrefix &
                 "a\tnskProc\tfalse\ttrue\t/t/a.nim\t1\t\tnone\tfalse\n"
    check parseSkipNames(output) == @["poison"]

  test "probe output validation accepts attributable judged and skipped candidates":
    let expected = @["a", "poison"]
    let good = OraclePrefix &
               "a\tnskProc\ttrue\ttrue\t/t/a.nim\t1\t\tnone\tfalse\n" &
               SkipPrefix & "`poison`\n"
    check validateProbeOutput(good, expected) == ""
    check validateProbeOutput("hint: noise\n", expected) == ""

  test "probe output validation rejects unknown forged symbols":
    let expected = @["a"]
    check validateProbeOutput(
      OraclePrefix & "ghost\tnskProc\ttrue\ttrue\t/t/a.nim\t1\t\tnone\tfalse\n",
      expected).len > 0
    check validateProbeOutput(SkipPrefix & "`ghost`\n", expected).len > 0

  test "probe output validation rejects malformed and contradictory rows":
    let expected = @["a"]
    check validateProbeOutput(OraclePrefix & "a\tshort\n", expected).len > 0
    check validateProbeOutput(SkipPrefix & "\n", expected).len > 0
    let both = OraclePrefix &
               "a\tnskProc\ttrue\ttrue\t/t/a.nim\t1\t\tnone\tfalse\n" &
               SkipPrefix & "`a`\n"
    check validateProbeOutput(both, expected).len > 0
    check validateProbeOutput(
      OraclePrefix & "a\tnskIterator\ttrue\ttrue\t/t/a.nim\t1\t\tnone\tfalse\n",
      expected).len > 0

suite "func first gate — compiler-authority classification":
  test "only proc + body + compiler-proven no-side-effect is R1":
    let rows = @[
      row("pureProc", "nskProc", defLine = 3),
      row("impureProc", "nskProc", noSE = false, defLine = 4),
      row("alreadyFunc", "nskFunc", defLine = 5),
      row("forwardDecl", "nskProc", hasBody = false, defLine = 6),
    ]
    let hits = rowsToViolations(rows, "/tree", @["src/core/a.nim"])
    check hits.len == 1
    check hits[0].rule == rPureProc
    check hits[0].file == "src/core/a.nim"
    check hits[0].detailKey == "pureProc"
    check hits[0].line == 3

  test "inferred non-empty raises without a contract is R3; explicit contract passes":
    let rows = @[
      row("pureRaisingProc", "nskProc", raises = "ValueError"),
      row("inferredRaisingFunc", "nskFunc", raises = "ValueError"),
      row("explicitRaisingFunc", "nskFunc", raises = "ValueError",
          raisesPragma = "nonempty"),
      row("cleanFunc", "nskFunc", raises = "", raisesPragma = "none"),
    ]
    let hits = rowsToViolations(rows, "/tree", @["src/core/a.nim"])
    check hits.countIt(it.rule == rPureProc and it.detailKey == "pureRaisingProc") == 1
    check hits.countIt(it.rule == rRaisesContract and it.detailKey == "pureRaisingProc") == 1
    check hits.countIt(it.rule == rRaisesContract and it.detailKey == "inferredRaisingFunc") == 1
    check hits.countIt(it.detailKey == "explicitRaisingFunc") == 0
    check hits.countIt(it.detailKey == "cleanFunc") == 0

  test "a proc using cast(noSideEffect) is never laundered into R1/R3":
    let rows = @[
      row("castedPureProc", "nskProc", nseCast = true, raises = "ValueError"),
    ]
    check rowsToViolations(rows, "/tree", @["src/core/a.nim"]) == []

  test "stdlib or imported definitions never leak into the violation set":
    let rows = @[
      row("stdHelper", "nskProc", defFile = "/opt/nim/lib/pure/os.nim", defLine = 10),
    ]
    check rowsToViolations(rows, "/tree", @["src/core/a.nim"]) == []

  test "an included fragment's pure proc is attributed to the fragment file":
    let rows = @[
      row("fragPure", "nskProc", defFile = "/tree/src/core/frag.nim", defLine = 2),
    ]
    let hits = rowsToViolations(rows, "/tree", @["src/core/root.nim", "src/core/frag.nim"])
    check hits.len == 1
    check hits[0].file == "src/core/frag.nim"

  test "firstErrorLine reports the first compiler diagnostic only":
    let output = "hint: x\n/t/a.nim(2, 3) Error: undeclared identifier: 'y'\nmore\n"
    check firstErrorLine(output) == "/t/a.nim(2, 3) Error: undeclared identifier: 'y'"
    check firstErrorLine("hint: clean\n") == ""

suite "func first gate — escape hatch (R4)":
  test "unapproved cast(noSideEffect) is reported; SEE + noSideEffect func passes":
    let unapproved = "proc f(x: int): int =\n" &
                     "  {.cast(noSideEffect).}:\n" &
                     "    result = x\n"
    let hits = findUnapprovedCasts("src/core/a.nim", unapproved)
    check hits.len == 1
    check hits[0].rule == rEscapeHatch
    check hits[0].file == "src/core/a.nim"
    let approved = "func f(x: int): int {.noSideEffect.} =\n" &
                   "  ## [SEE: approved structural escape]\n" &
                   "  {.cast(noSideEffect).}:\n" &
                   "    result = x\n"
    check findUnapprovedCasts("src/core/a.nim", approved) == []

  test "a cast inside a plain func without explicit noSideEffect is unapproved":
    let src = "func f(x: int): int =\n" &
              "  ## [SEE: incomplete approval]\n" &
              "  {.cast(noSideEffect).}:\n" &
              "    result = x\n"
    check findUnapprovedCasts("src/core/a.nim", src).len == 1

suite "func first gate — probe source generation":
  test "the probe includes the target and imports raises/cast inspection":
    let src = buildProbeSource("../src/core/a.nim", @["alpha", "`+`"])
    check "include \"../src/core/a.nim\"" in src
    check "import std/strutils" in src
    check "getRaisesList" in src
    check "nseCastIn" in src
    check "when declared(`alpha`):" in src
    check "when compiles(auditOne(`alpha`)):" in src
    check "auditSkip(`alpha`)" in src

  test "an empty candidate list still emits a probe that includes the module":
    let src = buildProbeSource("../src/core/zero.nim", @[])
    check "include \"../src/core/zero.nim\"" in src
    check "when declared" notin src

  test "oracle flags skip user, parent, and project configuration":
    let flags = oracleFlags("/tree", getCurrentCompilerExe(), @[], "/tree/.probe")
    check "--skipUserCfg" in flags
    check "--skipParentCfg" in flags
    check "--skipProjCfg" in flags

suite "func first gate — fingerprint identity":
  test "fingerprint is line-independent and path-normalized":
    check fingerprint(v(rPureProc, "src/core/a.nim", "f", 10)) ==
          fingerprint(v(rPureProc, "src\\core\\a.nim", "f", 99))
    check fingerprint(v(rPureProc, "./src/core/a.nim", "f")) ==
          fingerprint(v(rPureProc, "src/core/a.nim", "f"))

  test "rule and detail key are part of identity":
    check idOf(rPureProc, "a.nim", "f") != idOf(rPureProc, "a.nim", "g")
    check idOf(rPureProc, "a.nim", "module") != idOf(rUnjudgeable, "a.nim", "module")
    check idOf(rRaisesContract, "a.nim", "f") != idOf(rPureProc, "a.nim", "f")

  test "negative-contract fingerprint is distinct and path-normalized":
    check negativeFingerprint("src/core/p.nim", "poison") ==
          negativeFingerprint("src\\core\\p.nim", "poison")
    check negativeFingerprint("src/core/p.nim", "poison") !=
          negativeFingerprint("src/core/p.nim", "other")
    check negativeFingerprint("src/core/p.nim", "poison") !=
          idOf(rUnjudgeable, "src/core/p.nim", "symbol:poison")

  test "foldPath strips the tree prefix and keeps relative paths stable":
    check foldPath("/tree", "/tree/src/core/a.nim") == "src/core/a.nim"
    check foldPath("/tree", "src/core/a.nim") == "src/core/a.nim"

suite "func first gate — count ratchet":
  let cleanAnchors = initTable[string, int]()

  test "an unknown fingerprint is a regression":
    let r = judge(@[v(rPureProc, "src/core/a.nim", "new")], cleanAnchors)
    check r.len == 1
    check r[0].observed == 1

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

suite "func first gate — negative compilation contracts":
  test "exact anchored poison stubs pass; missing or new contracts fail":
    let fp = negativeFingerprint("src/core/p.nim", "poison")
    var observed = initTable[string, int]()
    var anchors = initTable[string, int]()
    var info = initTable[string, NegativeContract]()
    observed[fp] = 1
    anchors[fp] = 1
    info[fp] = NegativeContract(fingerprint: fp, file: "src/core/p.nim", name: "poison")
    check judgeNegativeContracts(observed, anchors, info) == []
    check judgeNegativeContracts(initTable[string, int](), anchors, info).len == 1
    let extra = judgeNegativeContracts(observed, initTable[string, int](), info)
    check extra.len == 1
    check extra[0].rule == rNegativeContract
    check extra[0].observed == 1
    check extra[0].anchored == 0

suite "func first gate — baseline schema and determinism":
  test "canonical baseline is byte-identical, binds provenance, and validates":
    let dir = createTempDir("axiom_func_first_base_", "")
    try:
      let violations = @[
        v(rPureProc, "src/core/a.nim", "f", 10),
        v(rRaisesContract, "src/core/a.nim", "f", 10),
        v(rEscapeHatch, "src/core/b.nim", "cast(noSideEffect)", 7),
      ]
      let fp = negativeFingerprint("src/core/p.nim", "poison")
      let negs = @[NegativeContract(fingerprint: fp, file: "src/core/p.nim",
                                    name: "poison", line: 1)]
      let p1 = dir / "b1.json"
      let p2 = dir / "b2.json"
      let cov = finalizeCoverage(CoverageMetric(enumerated: 12, judged: 10,
                                                poisonContracts: 1, unjudged: 1))
      writeBaseline(p1, "2.2.10", "0123abcd", "deadbeef", violations, negs,
                    10, 8, 2, @["src"], cov)
      writeBaseline(p2, "2.2.10", "0123abcd", "deadbeef", violations, negs,
                    10, 8, 2, @["src"], cov)
      check readFile(p1) == readFile(p2)
      let loaded = loadAnchors(p1, "2.2.10")
      check loaded.error == ""
      check loaded.sourceHead == "0123abcd"
      check loaded.treeDigest == "deadbeef"
      check loaded.anchors.len == 3
      check loaded.negativeAnchors[fp] == 1
      check loaded.scannedRoots == @["src"]
      check loaded.coverage == cov
      check loadAnchors(p1, "2.2.11").error.len > 0
      check loadAnchors(p1, "2.2.10", @["src/core"]).error.len > 0
      var node = parseJson(readFile(p1))
      node["total_violations"] = %999
      writeFile(p1, $node)
      check loadAnchors(p1, "2.2.10").error.len > 0
      var missingRoots = parseJson(readFile(p2))
      missingRoots.delete("scanned_roots")
      writeFile(p1, $missingRoots)
      check loadAnchors(p1, "2.2.10").error.len > 0
      var badCoverage = parseJson(readFile(p2))
      badCoverage["declaration_coverage"]["unjudged"] = %99
      writeFile(p1, $badCoverage)
      check loadAnchors(p1, "2.2.10").error.len > 0
    finally:
      removeDir(dir)

  test "declared roots are canonicalized and default to src":
    check normalizeScanRoots(@[]) == @["src"]
    check normalizeScanRoots(@["./src//", "tools", "src", "../escape",
                               "/abs", "C:/win"]) == @["src", "tools"]
    check normalizeScanRoots(@["src/core"]) == @["src/core"]

  test "coverage ratchet rejects unjudged declaration growth only":
    let anchored = finalizeCoverage(CoverageMetric(enumerated: 10, judged: 7,
                                                   poisonContracts: 1, unjudged: 2))
    let same = finalizeCoverage(CoverageMetric(enumerated: 10, judged: 7,
                                               poisonContracts: 1, unjudged: 2))
    let better = finalizeCoverage(CoverageMetric(enumerated: 10, judged: 8,
                                                 poisonContracts: 1, unjudged: 1))
    let worse = finalizeCoverage(CoverageMetric(enumerated: 11, judged: 7,
                                                poisonContracts: 1, unjudged: 3))
    check judgeCoverage(same, anchored) == ""
    check judgeCoverage(better, anchored) == ""
    check "coverage regressed" in judgeCoverage(worse, anchored)

  test "R2 update guard accepts only anchored or allowlisted unjudgeable entries":
    let r2a = v(rUnjudgeable, "src/core/a.nim", "module")
    let r2b = v(rUnjudgeable, "src/core/b.nim", "symbol:gone")
    let r1 = v(rPureProc, "src/core/c.nim", "pure")
    let fpA = fingerprint(r2a)
    let fpB = fingerprint(r2b)
    var existing = initTable[string, int]()
    existing[fpA] = 1
    var approved = initHashSet[string]()
    check unapprovedUnjudgeable(@[r2a, r2b, r1], existing, approved) ==
      @["oracle_unjudgeable src/core/b.nim key=symbol:gone (observed 1, anchored 0)"]
    approved.incl fpB
    check unapprovedUnjudgeable(@[r2a, r2b, r1], existing, approved).len == 0
    existing[fpA] = 2
    check unapprovedUnjudgeable(@[r2a], existing, initHashSet[string]()).len == 0

  test "unjudgeable allowlist validates fingerprint identity and reason":
    let dir = createTempDir("axiom_func_first_allow_", "")
    try:
      let fp = idOf(rUnjudgeable, "src/core/parser.nim", "module")
      let okPath = dir / "ok.json"
      writeFile(okPath, $(%*{
        "schema": UnjudgeableAllowlistSchema,
        "entries": [{
          "fingerprint": fp,
          "file": "src/core/parser.nim",
          "detail_key": "module",
          "reason": "fixture"
        }]
      }))
      let (approved, err) = loadUnjudgeableAllowlist(okPath)
      check err == ""
      check fp in approved
      let badPath = dir / "bad.json"
      writeFile(badPath, $(%*{
        "schema": UnjudgeableAllowlistSchema,
        "entries": [{
          "fingerprint": fp,
          "file": "src/core/other.nim",
          "detail_key": "module",
          "reason": "mismatch"
        }]
      }))
      check loadUnjudgeableAllowlist(badPath).error.len > 0
      writeFile(badPath, $(%*{
        "schema": UnjudgeableAllowlistSchema,
        "entries": [{
          "fingerprint": fp,
          "file": "src/core/parser.nim",
          "detail_key": "module",
          "reason": ""
        }]
      }))
      check loadUnjudgeableAllowlist(badPath).error.len > 0
    finally:
      removeDir(dir)

  test "tree digest binds paths and contents from a pre-probe snapshot":
    var a = initTable[string, string]()
    a["src/core/a.nim"] = "proc a() = discard\n"
    a["src/core/b.nim"] = "proc b() = discard\n"
    let baseline = computeTreeDigestFromSources(@["src/core/a.nim", "src/core/b.nim"], a)
    a["src/core/b.nim"] = "proc b() = discard # changed\n"
    check computeTreeDigestFromSources(@["src/core/a.nim", "src/core/b.nim"], a) != baseline
    var b = initTable[string, string]()
    b["src/core/a.nim"] = "proc a() = discard\n"
    b["src/core/b.nim"] = "proc b() = discard\n"
    check computeTreeDigestFromSources(@["src/core/a.nim", "src/core/b.nim"], b) == baseline
    check computeTreeDigestFromSources(@["src/core/a.nim"], b) != baseline

suite "func first gate — end-to-end compiler probe tree":
  ## Compiler-probe a fixture tree that exercises zero-proc coverage, negative
  ## compilation contracts, raises-contract classification and the escape
  ## hatch exclusion in one run.
  test "probes cover every root, classify poison as contract, and reject broken zero-proc module":
    let tree = createTempDir("axiom_func_first_tree_", "")
    try:
      createDir(tree / "src" / "core" / "lint")
      writeFile(tree / "src" / "core" / "lint" / "discard_result_linter.nim",
                "# empty linter stand-in for the isolated fixture tree\n")
      var modules: seq[string]
      for f in walkDir(FixtureDir):
        if f.path.endsWith(".nim"):
          let name = extractFilename(f.path)
          copyFile(f.path, tree / "src" / "core" / name)
          modules.add "src/core/" & name
      modules.add "src/core/zero_proc_module.nim"
      modules.sort()
      modules = modules.deduplicate()
      let nimExe = getCurrentCompilerExe()
      let probeRoot = tree / ".probes"
      createDir(probeRoot)
      let (jobs, groupMap) = planProbes(tree, modules, probeRoot)
      check jobs.len == modules.len
      check jobs.anyIt(it.relPath == "src/core/zero_proc_module.nim")
      check jobs.anyIt(it.relPath == "src/core/broken_zero_module.nim")
      let res = runProbes(tree, nimExe, jobs, groupMap, 4, 120_000)
      check not res.indeterminate
      check res.violations.countIt(it.rule == rPureProc and
            it.file == "src/core/sample_module.nim" and it.detailKey == "pureAdd") == 1
      check res.violations.countIt(it.rule == rUnjudgeable and
            it.file == "src/core/broken_zero_module.nim") == 1
      check res.violations.countIt(it.rule == rRaisesContract and
            it.detailKey == "inferredRaisingFunc") == 1
      check res.violations.countIt(it.rule == rRaisesContract and
            it.detailKey == "explicitRaisingFunc") == 0
      check res.violations.countIt(it.rule == rRaisesContract and
            it.detailKey == "pureRaisingProc") == 1
      check res.violations.countIt(it.file == "src/core/zero_proc_module.nim") == 0
      check res.violations.countIt(it.file == "src/core/cast_module.nim") == 0
      check res.violations.countIt(it.file == "src/core/poison_module.nim" and
            it.rule == rUnjudgeable) == 0
      check res.violations.countIt(it.file == "src/core/poison_module.nim" and
            it.rule == rPureProc and it.detailKey == "normalPure") == 1
      check res.negativeContracts.len == 1
      check res.negativeContracts[0].name == "poisonStub"
      check res.negativeContracts[0].file == "src/core/poison_module.nim"
      check res.negativeContracts[0].fingerprint ==
            negativeFingerprint("src/core/poison_module.nim", "poisonStub")
      check res.coverage.enumerated > 0
      check res.coverage.poisonContracts == 1
      check res.coverage.judged > 0
      check coverageConsistent(res.coverage)

      # The allowed-use half is above (poison_module probe compiled, result 0).
      # Forbidden-use half: using the poison stub MUST fail to compile with
      # the intended diagnostic (negative compilation contract).
      let negDir = tree / ".neg"
      createDir(negDir)
      let poisonPath = (tree / "src" / "core" / "poison_module.nim").replace('\\', '/')
      writeFile(negDir / "driver.nim",
                "include \"" & poisonPath & "\"\n" &
                "when declared(poisonStub):\n" &
                "  discard poisonStub()\n")
      let (negCode, negOut) = runCheck(tree, nimExe, negDir / "driver.nim", negDir / "nc")
      check negCode != 0
      check "func_first fixture poison stub must not compile" in negOut

      let castSrc = readFile(tree / "src" / "core" / "cast_module.nim")
      check findUnapprovedCasts("src/core/cast_module.nim", castSrc).len == 1
    finally:
      removeDir(tree)

func scopedCov(enumerated, judged, poison, unjudged: int): CoverageMetric =
  finalizeCoverage(CoverageMetric(enumerated: enumerated, judged: judged,
                                   poisonContracts: poison, unjudged: unjudged))

func modRes(rel: string; viols: seq[Violation]; cov: CoverageMetric;
            negs: seq[NegativeContract] = @[]): ModuleProbeResult =
  ModuleProbeResult(relPath: rel, violations: viols, negativeContracts: negs,
                    coverage: cov)

proc currentCompilerVersion(): string =
  let res = execCmdEx(quoteShellCommand(@[getCurrentCompilerExe(), "--version"]))
  parseCompilerVersion(res.output)

proc writeTreeFile(root, rel, content: string) =
  let p = root / rel
  createDir(parentDir(p))
  writeFile(p, content)

suite "func first gate — scoped claim and dependency scope":
  test "claimed changed list is canonical, duplicate-free, and equals computed diff":
    check validateClaimedList(@["src/a.nim", "src/b.nim"],
                              @["src/a.nim", "src/b.nim"]) == ""
    check validateClaimedList(@["src/b.nim", "src/a.nim"],
                              @["src/a.nim", "src/b.nim"]) == ""
    check "duplicate" in validateClaimedList(@["src/a.nim", "src/a.nim"], @["src/a.nim"])
    check validateClaimedList(@["./src/a.nim"], @["src/a.nim"]).len > 0
    check validateClaimedList(@["src\\a.nim"], @["src/a.nim"]).len > 0
    check validateClaimedList(@["../a.nim"], @["a.nim"]).len > 0
    check validateClaimedList(@["/abs.nim"], @["abs.nim"]).len > 0
    check validateClaimedList(@["src/a.nim "], @["src/a.nim"]).len > 0
    check "missing=1" in validateClaimedList(@["src/a.nim"],
                                             @["src/a.nim", "src/b.nim"])
    check "extra=1" in validateClaimedList(@["src/a.nim", "src/z.nim"],
                                           @["src/a.nim"])

  test "import parser handles common forms and expands bracket groups deterministically":
    check parseImportSpecs("import a, b").specs == @["a", "b"]
    let fromForm = parseImportSpecs("from ./foo/bar import baz")
    check fromForm.isImport and fromForm.ok and fromForm.specs == @["./foo/bar"]
    let exceptForm = parseImportSpecs("import foo except nil")
    check exceptForm.ok and exceptForm.specs == @["foo"]
    check parseImportSpecs("# import ignored").isImport == false
    let groupForm = parseImportSpecs("import std/[os, strutils]")
    check groupForm.isImport and groupForm.ok and
          groupForm.specs == @["std/os", "std/strutils"]
    let prefixGroup = parseImportSpecs("import core/[a, b as c]")
    check prefixGroup.ok and prefixGroup.specs == @["core/a", "core/b"]
    let mixed = parseImportSpecs("import std/[os, strutils], tables")
    check mixed.ok and mixed.specs == @["std/os", "std/strutils", "tables"]
    check not parseImportSpecs("import std/[os, strutils").ok
    check not parseImportSpecs("import a/[]").ok
    check not parseImportSpecs("import {a, b}").ok

  test "scope follows reverse import/include closure, deletions, and fallbacks":
    let base = createTempDir("axiom_ff_scope_b_", "")
    let cand = createTempDir("axiom_ff_scope_g_", "")
    try:
      for t in [base, cand]:
        writeTreeFile(t, "src/a.nim", "import b\nproc a(): int = 1\n")
        writeTreeFile(t, "src/b.nim", "proc b(): int = 1\n")
        writeTreeFile(t, "src/c.nim", "include frag\nproc c(): int = 1\n")
        writeTreeFile(t, "src/frag.nim", "proc fragProc(): int = 1\n")
        writeTreeFile(t, "src/d.nim", "proc d(): int = 1\n")
        writeTreeFile(t, "docs/readme.md", "hello\n")
        writeTreeFile(t, "nimble.lock", "{\"packages\":{}}\n")
      # 1) change an imported leaf -> leaf + its reverse-import consumer
      writeTreeFile(cand, "src/b.nim", "# changed\nproc b(): int = 1\n")
      let d1 = diffTrees(base, cand)
      check d1.error == ""
      check d1.changed == @["src/b.nim"]
      let s1 = computeAffectedScope(base, cand, @["src"], d1.changed)
      check s1.error == "" and s1.fallback == ""
      check s1.affected == @["src/a.nim", "src/b.nim"]
      check s1.baseRoots == @["src/a.nim", "src/b.nim"]
      check s1.candRoots == @["src/a.nim", "src/b.nim"]
      # 2) change an included fragment -> fragment + reverse-include root
      writeTreeFile(cand, "src/b.nim", "proc b(): int = 1\n")
      writeTreeFile(cand, "src/frag.nim", "# changed\nproc fragProc(): int = 1\n")
      let d2 = diffTrees(base, cand)
      check d2.changed == @["src/frag.nim"]
      let s2 = computeAffectedScope(base, cand, @["src"], d2.changed)
      check s2.error == "" and s2.fallback == ""
      check s2.affected == @["src/c.nim", "src/frag.nim"]
      check s2.baseRoots == @["src/c.nim"]
      check s2.candRoots == @["src/c.nim"]
      # 3) delete imported leaf in G -> B-side consumers stay in scope
      writeTreeFile(cand, "src/frag.nim", "proc fragProc(): int = 1\n")
      removeFile(cand / "src" / "b.nim")
      let d3 = diffTrees(base, cand)
      check d3.changed == @["src/b.nim"]
      let s3 = computeAffectedScope(base, cand, @["src"], d3.changed)
      check s3.error == "" and s3.fallback == ""
      check s3.affected == @["src/a.nim", "src/b.nim"]
      check s3.baseRoots == @["src/a.nim", "src/b.nim"]
      check s3.candRoots == @["src/a.nim"]
      # 4) non-src change outside dependency scope -> empty scope, no fallback
      writeTreeFile(cand, "docs/readme.md", "changed\n")
      writeFile(cand / "src" / "b.nim", "proc b(): int = 1\n")
      let d4 = diffTrees(base, cand)
      check d4.changed == @["docs/readme.md"]
      let s4 = computeAffectedScope(base, cand, @["src"], d4.changed)
      check s4.error == "" and s4.fallback == "" and s4.affected.len == 0
      # 5) global/config/toolchain changes fall back to full scan
      writeTreeFile(cand, "docs/readme.md", "hello\n")
      writeTreeFile(cand, "nimble.lock", "{\"packages\":{\"x\":1}}\n")
      let d5 = diffTrees(base, cand)
      let s5 = computeAffectedScope(base, cand, @["src"], d5.changed)
      check "global-config-or-gate-change" in s5.fallback
      writeTreeFile(cand, "nimble.lock", "{\"packages\":{}}\n")
      writeTreeFile(cand, "src/notes.txt", "note\n")
      let d6 = diffTrees(base, cand)
      let s6 = computeAffectedScope(base, cand, @["src"], d6.changed)
      check "non-module-change-under-scan-root" in s6.fallback
      removeFile(cand / "src" / "notes.txt")
      # 6) unparseable import shape falls back
      writeTreeFile(cand, "src/a.nim", "import {os, strutils}\nproc a(): int = 1\n")
      let d7 = diffTrees(base, cand)
      let s7 = computeAffectedScope(base, cand, @["src"], d7.changed)
      check s7.fallback == "dependency-graph-unparsed"
      # 7) a change to an unresolved import candidate outside the scan root falls back
      writeTreeFile(base, "src/a.nim", "import helper\nimport extra\nproc a(): int = 1\n")
      writeTreeFile(cand, "src/a.nim", "import helper\nimport extra\nproc a(): int = 1\n")
      writeTreeFile(base, "src/helper.nim", "proc h(): int = 1\n")
      writeTreeFile(cand, "src/helper.nim", "proc h(): int = 1\n")
      writeTreeFile(base, "tools/extra.nim", "proc x(): int = 1\n")
      writeTreeFile(cand, "tools/extra.nim", "proc x(): int = 2\n")
      let d8 = diffTrees(base, cand)
      check d8.changed == @["tools/extra.nim"]
      let s8 = computeAffectedScope(base, cand, @["src"], d8.changed)
      check "changed-outside-scope-dependency:tools/extra.nim" == s8.fallback
      # 8) bracket group import resolves local modules
      writeTreeFile(cand, "tools/extra.nim", "proc x(): int = 1\n")
      writeTreeFile(base, "src/a.nim", "import helper\nimport extra\nproc a(): int = 1\n")
      writeTreeFile(cand, "src/a.nim", "import core/[b]\nproc a(): int = 1\n")
      writeTreeFile(base, "src/core/b.nim", "proc b(): int = 1\n")
      writeTreeFile(cand, "src/core/b.nim", "# changed\nproc b(): int = 1\n")
      let d9 = diffTrees(base, cand)
      check d9.changed == @["src/a.nim", "src/core/b.nim"]
      let s9 = computeAffectedScope(base, cand, @["src"], d9.changed)
      check s9.error == "" and s9.fallback == ""
      check "src/a.nim" in s9.affected and "src/core/b.nim" in s9.affected
    finally:
      removeDir(base)
      removeDir(cand)

  test "scope hardening: compile inputs fall back, non-compile paths narrow, empty diff full-scans":
    check scopedFallbackReason("Makefile").startsWith("global-config-or-gate-change:")
    check scopedFallbackReason("ci/checker.mk").startsWith("global-config-or-gate-change:")
    check scopedFallbackReason("src/generated/build_env.nim.default").len > 0
    check scopedFallbackReason("src/core/lint/discard_result_linter.nim").len > 0
    check scopedFallbackReason("tools/ci/smoke_test.nim").len > 0
    check scopedFallbackReason("AGENTS.md").len > 0
    check scopedFallbackReason("docs/agents/architecture.md").len > 0
    # compile-time spec doc inputs stay pinned in ScopedFallbackExact
    check scopedFallbackReason("docs/spec/spec_registry.json").len > 0
    check scopedFallbackReason("docs/spec/three_tier_contract_architecture.md").len > 0
    check scopedFallbackReason("docs/spec/solver_infrastructure_spec.md").len > 0
    # an unreferenced docs/spec markdown is non-compile and narrows
    check scopedFallbackReason("docs/spec/ci_admission_budget_contract.md") == ""
    check scopedFallbackReason("lean-toolchain").len > 0
    check scopedFallbackReason("data/policy_manifest.json") ==
          "global-compile-input-change:data/policy_manifest.json"
    check scopedFallbackReason("proofs/lean-toolchain").startsWith("global-compile-input-change:")
    # proofs/ compile-time inputs stay on the full-tree path (the two staticRead
    # pins and the Lean-source hash walk in proof_witness_checker.nim)
    check scopedFallbackReason("proofs/proof_witness.json").startsWith("global-compile-input-change:")
    check scopedFallbackReason("proofs/GateInvariants.lean").startsWith("global-compile-input-change:")
    check scopedFallbackReason("proofs/GateInvariants/DagAcyclicity.lean").startsWith("global-compile-input-change:")
    # other proofs/ inputs (lake project, IR extractors, C shims) are runtime
    # Lean toolchain inputs only; computeAffectedScope narrows them via code-text
    check scopedFallbackReason("proofs/IR/RustReferenceExtractor.lean") == ""
    check scopedFallbackReason("proofs/IR/ReferenceExtractor.lean") == ""
    check scopedFallbackReason("proofs/lakefile.lean") == ""
    check scopedFallbackReason("proofs/lake-manifest.json") == ""
    check scopedFallbackReason("proofs/IR/fork_shim.c") == ""
    check scopedFallbackReason("config/gates.manifest.toml").startsWith("global-compile-input-change:")
    check scopedFallbackReason("src/app.nim") == ""
    let base = createTempDir("axiom_ff_hard_b_", "")
    let cand = createTempDir("axiom_ff_hard_g_", "")
    try:
      for t in [base, cand]:
        writeTreeFile(t, "src/a.nim", "proc a(): int = 1\n")
        writeTreeFile(t, "tests/t.nim", "proc t(): int = 1\n")
        writeTreeFile(t, "README.md", "hello\n")
      # generated build_env.nim materialization is excluded from the judge diff
      writeTreeFile(base, "src/generated/build_env.nim", "const x = 1\n")
      writeTreeFile(cand, "src/generated/build_env.nim", "const x = 2\n")
      let d0 = diffTrees(base, cand)
      check d0.error == "" and d0.changed.len == 0
      # an empty diff (B == G: push/workflow_dispatch on main) full-scans
      let s0 = computeAffectedScope(base, cand, @["src"], d0.changed)
      check s0.fallback == "empty-diff-full-tree"
      # tests/ non-module change stays narrow with empty scope
      writeTreeFile(cand, "tests/t.nim", "# changed\nproc t(): int = 1\n")
      let d1 = diffTrees(base, cand)
      check d1.changed == @["tests/t.nim"]
      let s1 = computeAffectedScope(base, cand, @["src"], d1.changed)
      check s1.fallback == "" and s1.affected.len == 0
      # unknown top-level non-module change falls back (fail-closed)
      writeTreeFile(cand, "README.md", "changed\n")
      let d2 = diffTrees(base, cand)
      check d2.changed == @["README.md", "tests/t.nim"]
      let s2 = computeAffectedScope(base, cand, @["src"], d2.changed)
      check s2.fallback == "non-compile-input-change:README.md"
      # docs/spec is a compile-time input surface (staticRead / spec macros)
      let s3 = computeAffectedScope(base, cand, @["src"], @["docs/spec/spec_registry.json"])
      check s3.fallback.len > 0
      let s3b = computeAffectedScope(base, cand, @["src"],
        @["docs/spec/solver_infrastructure_spec.md"])
      check s3b.fallback.len > 0
      # an unreferenced docs/spec markdown narrows like other non-compile docs
      let s3c = computeAffectedScope(base, cand, @["src"],
        @["docs/spec/ci_admission_budget_contract.md"])
      check s3c.fallback == "" and s3c.affected.len == 0
      # non-markdown docs/spec files stay on the conservative full-tree path
      let s3f = computeAffectedScope(base, cand, @["src"],
        @["docs/spec/certified_patterns/add_loop_invariant.lean"])
      check s3f.fallback ==
        "non-compile-input-change:docs/spec/certified_patterns/add_loop_invariant.lean"
      # a docs/spec markdown named in module code text adds the referencing
      # module to the probed scope (B/G paired probe judges the compile input)
      writeTreeFile(cand, "src/a.nim",
        "proc a(): int = 1\nconst docRef = \"docs/spec/ci_admission_budget_contract.md\"\n")
      let s3d = computeAffectedScope(base, cand, @["src"],
        @["docs/spec/ci_admission_budget_contract.md"])
      check s3d.fallback == "" and s3d.affected == @["src/a.nim"]
      # a comment-only mention is not a compile input and still narrows
      writeTreeFile(cand, "src/a.nim",
        "proc a(): int = 1\n# see docs/spec/ci_admission_budget_contract.md\n")
      let s3e = computeAffectedScope(base, cand, @["src"],
        @["docs/spec/ci_admission_budget_contract.md"])
      check s3e.fallback == "" and s3e.affected.len == 0
      writeTreeFile(cand, "src/a.nim", "proc a(): int = 1\n")
      # an affected closure above the cap falls back to the full-tree scan
      writeTreeFile(base, "src/x.nim", "import y\nproc x(): int = 1\n")
      writeTreeFile(cand, "src/x.nim", "import y\nproc x(): int = 1\n")
      writeTreeFile(base, "src/y.nim", "proc y(): int = 1\n")
      writeTreeFile(cand, "src/y.nim", "# changed\nproc y(): int = 1\n")
      let s4 = computeAffectedScope(base, cand, @["src"], @["src/y.nim"], 1)
      check s4.fallback == "affected-scope-too-large:2/4"
    finally:
      removeDir(base)
      removeDir(cand)

  test "scope narrowing: audited runtime policy records, generated metadata, non-oracle workflows":
    # runtime-only policy/rotation records are non-compile inputs
    check scopedFallbackReason("config/trusted_checker_closure.json") == ""
    check scopedFallbackReason("config/trusted_writer_set.json") == ""
    check scopedFallbackReason("config/executor_authority.json") == ""
    check scopedFallbackReason("config/decision_binding.waiver.json") == ""
    check scopedFallbackReason("config/policy/merge_admission.json") == ""
    check scopedFallbackReason("config/policy/epoch_manifest.json") == ""
    # compile-time config inputs and unknown config paths stay conservative
    check scopedFallbackReason("config/gates.manifest.toml").startsWith("global-compile-input-change:")
    check scopedFallbackReason("config/gates.waiver.toml").startsWith("global-compile-input-change:")
    check scopedFallbackReason("config/templates/good_plan.md").startsWith("global-compile-input-change:")
    check scopedFallbackReason("config/policy/contract_layer.schema.json").startsWith("global-compile-input-change:")
    check scopedFallbackReason("config/unclassified-record.json").startsWith("global-compile-input-change:")
    # non-oracle .github files are CI config; the oracle lane itself stays pinned
    check scopedFallbackReason(".github/workflows/admission-gate-v2.yml") == ""
    check scopedFallbackReason(".github/workflows/runner-pool-acceptance.yml") == ""
    check scopedFallbackReason(".github/workflows/axiom-operational-slice.yml").startsWith("global-config-or-gate-change:")
    check scopedFallbackReason(".github/actions/setup-axiom-toolchain/action.yml").startsWith("global-config-or-gate-change:")
    let base = createTempDir("axiom_ff_narrow_b_", "")
    let cand = createTempDir("axiom_ff_narrow_g_", "")
    try:
      for t in [base, cand]:
        writeTreeFile(t, "src/a.nim", "import b\nproc a(): int = 1\n")
        writeTreeFile(t, "src/b.nim", "proc b(): int = 1\n")
        writeTreeFile(t, "src/generated/type_registry_metadata.json", "{\"entries\":{}}\n")
        writeTreeFile(t, "config/trusted_checker_closure.json", "{\"schemaVersion\":\"v1\"}\n")
      # runtime closure record + generated metadata narrow with the module change
      writeTreeFile(cand, "src/b.nim", "# changed\nproc b(): int = 1\n")
      writeTreeFile(cand, "config/trusted_checker_closure.json", "{\"schemaVersion\":\"v1\",\"x\":1}\n")
      writeTreeFile(cand, "src/generated/type_registry_metadata.json", "{\"entries\":{\"x\":{}}}\n")
      let d1 = diffTrees(base, cand)
      check d1.changed == @["config/trusted_checker_closure.json",
                            "src/b.nim", "src/generated/type_registry_metadata.json"]
      let s1 = computeAffectedScope(base, cand, @["src"], d1.changed)
      check s1.error == "" and s1.fallback == ""
      check s1.affected == @["src/a.nim", "src/b.nim"]
      # a non-oracle workflow change narrows with empty scope
      writeTreeFile(cand, "src/b.nim", "proc b(): int = 1\n")
      writeTreeFile(cand, "src/generated/type_registry_metadata.json", "{\"entries\":{}}\n")
      writeTreeFile(cand, "config/trusted_checker_closure.json", "{\"schemaVersion\":\"v1\"}\n")
      writeTreeFile(cand, ".github/workflows/admission-gate-v2.yml", "# changed\n")
      let d2 = diffTrees(base, cand)
      check d2.changed == @[".github/workflows/admission-gate-v2.yml"]
      let s2 = computeAffectedScope(base, cand, @["src"], d2.changed)
      check s2.error == "" and s2.fallback == "" and s2.affected.len == 0
      # the oracle lane workflow remains pinned even though .github/ narrows
      let s3 = computeAffectedScope(base, cand, @["src"],
        @[".github/workflows/axiom-operational-slice.yml"])
      check s3.fallback ==
        "global-config-or-gate-change:.github/workflows/axiom-operational-slice.yml"
      # the compile-time build_metadata slurp under src/generated still falls back
      let s4 = computeAffectedScope(base, cand, @["src"],
        @["src/generated/build_metadata.json"])
      check s4.fallback == "non-module-change-under-scan-root:src/generated/build_metadata.json"
      # a proofs/ runtime-input change (IR extractor) narrows: no scanned module
      # names it here (a comment-only mention is not code text)
      writeTreeFile(base, ".github/workflows/admission-gate-v2.yml", "# changed\n")
      writeTreeFile(base, "src/a.nim",
        "import b\nproc a(): int = 1\n# proofs/IR/RustReferenceExtractor.lean\n")
      writeTreeFile(cand, "src/a.nim",
        "import b\nproc a(): int = 1\n# proofs/IR/RustReferenceExtractor.lean\n")
      writeTreeFile(cand, "proofs/IR/RustReferenceExtractor.lean", "-- changed\n")
      let d5 = diffTrees(base, cand)
      check d5.changed == @["proofs/IR/RustReferenceExtractor.lean"]
      let s5 = computeAffectedScope(base, cand, @["src"], d5.changed)
      check s5.error == "" and s5.fallback == "" and s5.affected.len == 0
      # when a scanned module's code text names the changed proofs/ file, that
      # module joins the probed scope (B/G paired probe judges the read)
      let rustRefSrc = "const extractorPath = \"proofs/IR/RustReferenceExtractor.lean\"\nproc r(): int = 1\n"
      writeTreeFile(base, "src/rustref.nim", rustRefSrc)
      writeTreeFile(cand, "src/rustref.nim", rustRefSrc)
      let d6 = diffTrees(base, cand)
      check d6.changed == @["proofs/IR/RustReferenceExtractor.lean"]
      let s6 = computeAffectedScope(base, cand, @["src"], d6.changed)
      check s6.error == "" and s6.fallback == ""
      check s6.affected == @["src/rustref.nim"]
      # a proofs/ compile-time input (staticRead pin) still full-falls back
      let s7 = computeAffectedScope(base, cand, @["src"],
        @["proofs/proof_witness.json"])
      check s7.fallback == "global-compile-input-change:proofs/proof_witness.json"
    finally:
      removeDir(base)
      removeDir(cand)

suite "func first gate — scoped paired judgment":
  test "B/G paired comparison rejects new violation, unjudgeable growth and contract loss":
    let clean = scopedCov(1, 1, 0, 0)
    let bOk = @[modRes("src/a.nim", @[v(rPureProc, "src/a.nim", "f")], clean)]
    let cSame = @[modRes("src/a.nim", @[v(rPureProc, "src/a.nim", "f")], clean)]
    let same = judgeScopedModules(bOk, cSame)
    check same.regressed.len == 0 and same.coverageRegressions.len == 0
    let cNew = @[modRes("src/a.nim",
      @[v(rPureProc, "src/a.nim", "f"), v(rPureProc, "src/a.nim", "g")], clean)]
    let added = judgeScopedModules(bOk, cNew)
    check added.regressed.len == 1
    let cFixed = @[modRes("src/a.nim", @[], clean)]
    check judgeScopedModules(bOk, cFixed).regressed.len == 0
    let gap = scopedCov(2, 1, 0, 1)
    let covReg = judgeScopedModules(@[modRes("src/a.nim", @[], scopedCov(2, 2, 0, 0))],
                                    @[modRes("src/a.nim", @[], gap)])
    check covReg.coverageRegressions.len == 1
    let newMod = judgeScopedModules(@[],
      @[modRes("src/new.nim", @[v(rPureProc, "src/new.nim", "h")], scopedCov(1, 0, 0, 1))])
    check newMod.regressed.len == 1
    check newMod.coverageRegressions.len == 1
    let cleanNew = judgeScopedModules(@[], @[modRes("src/new.nim", @[], clean)])
    check cleanNew.regressed.len == 0 and cleanNew.coverageRegressions.len == 0
    let negFp = negativeFingerprint("src/a.nim", "poison")
    let neg = NegativeContract(fingerprint: negFp, file: "src/a.nim",
                               name: "poison", line: 1)
    let contractLost = judgeScopedModules(
      @[modRes("src/a.nim", @[], clean, @[neg])],
      @[modRes("src/a.nim", @[], clean)])
    check contractLost.regressed.len == 1
    let contractNew = judgeScopedModules(
      @[modRes("src/a.nim", @[], clean)],
      @[modRes("src/a.nim", @[], clean, @[neg])])
    check contractNew.regressed.len == 1

  test "scoped R4 comparison is a count ratchet against B":
    let baseCast = findUnapprovedCasts("src/a.nim",
      "proc f(x: int): int =\n  {.cast(noSideEffect).}:\n    result = x\n")
    let none: seq[Violation] = @[]
    check judgeScopedR4(baseCast, baseCast).len == 0
    check judgeScopedR4(none, baseCast).len == 1
    check judgeScopedR4(baseCast, none).len == 0

suite "func first gate — scoped end-to-end":
  test "scoped run rejects a new pure proc in a changed module and passes empty scope":
    let base = createTempDir("axiom_ff_e2e_b_", "")
    let cand = createTempDir("axiom_ff_e2e_g_", "")
    let work = createTempDir("axiom_ff_e2e_w_", "")
    try:
      let linter = "# stand-in for the isolated fixture tree\n"
      writeTreeFile(base, "src/core/lint/discard_result_linter.nim", linter)
      writeTreeFile(cand, "src/core/lint/discard_result_linter.nim", linter)
      writeTreeFile(base, "src/app.nim",
        "proc pureOne(): int = 1\nproc impureOne(): int =\n  echo \"x\"\n  1\n")
      writeTreeFile(cand, "src/app.nim",
        "proc pureOne(): int = 1\nproc pureTwo(): int = 2\n")
      let nimExe = getCurrentCompilerExe()
      let compilerVersion = currentCompilerVersion()
      let baselinePath = work / "baseline.json"
      writeBaseline(baselinePath, compilerVersion, "base", "digest", @[], @[],
                    2, 1, 1, @["src"], scopedCov(0, 0, 0, 0))
      let loaded = loadAnchors(baselinePath, compilerVersion, @["src"])
      check loaded.error == ""
      let d = diffTrees(base, cand)
      check d.error == "" and d.changed == @["src/app.nim"]
      let scope = computeAffectedScope(base, cand, @["src"], d.changed)
      check scope.error == "" and scope.fallback == ""
      check scope.affected == @["src/app.nim"]
      let claimedPath = work / "claimed.txt"
      writeFile(claimedPath, "src/app.nim\n")
      let (claimedFiles, claimErr) = loadClaimedChanged(claimedPath)
      check claimErr == ""
      check validateClaimedList(claimedFiles, d.changed) == ""
      let baseHash = sha256Hex(readFile(baselinePath))
      let code = runScopedCheck(cand, base, baselinePath, nimExe, @["src"],
        loaded, d.changed, scope.affected, scope.baseRoots, scope.candRoots,
        d.baseTreeDigest, d.candTreeDigest, d.diffDigest, baseHash, 4, 120_000,
        "base-sha", "cand-sha")
      check code == 1
      let d0 = diffTrees(cand, cand)
      check d0.error == "" and d0.changed.len == 0
      let rec = newTimingRecorder(true, 4)
      let code0 = runScopedCheck(cand, cand, baselinePath, nimExe, @["src"],
        loaded, @[], @[], @[], @[], d0.baseTreeDigest, d0.candTreeDigest,
        d0.diffDigest, sha256Hex(readFile(baselinePath)), 4, 120_000,
        "cand-sha", "cand-sha", rec)
      check code0 == 0
      check rec.mode == "scoped" and rec.fallbackReason == ""
      check rec.probeCalls.len == 2
      check rec.probeCalls[0].tag == "scoped_base" and rec.probeCalls[1].tag == "scoped_cand"
      check rec.probeCalls[0].launches == 0 and rec.probeCalls[0].samples.len == 0
      var sawCollect = false
      for ph in rec.phases:
        if ph.name == "scoped_collect_and_read": sawCollect = true
      check sawCollect
    finally:
      removeDir(base)
      removeDir(cand)
      removeDir(work)

suite "func first gate ??timing observation (non-authoritative)":
  test "timing recorder phases are stable and the JSON carries the schema":
    let off = newTimingRecorder(false, 4)
    off.setPhase("ignored", 9)
    let offDoc = buildTimingJson(off, 3)
    check offDoc["schema"].getStr == TimingSchema
    check offDoc["phases_ms"].len == 0
    check offDoc["probe_calls"].len == 0
    let on = newTimingRecorder(true, 4)
    on.setPhase("load_baseline", 5)
    on.setPhase("run_probes", 12)
    on.setPhase("run_probes", 15)
    on.mode = "full-fallback"
    on.fallbackReason = "global-config-or-gate-change:Makefile"
    on.scanRoots = @["src"]
    on.modulesScanned = 3
    on.rootsProbed = 2
    on.fragments = 1
    on.zeroCandidateRoots = 1
    let doc = buildTimingJson(on, 21)
    check doc["schema"].getStr == TimingSchema
    check doc["mode"].getStr == "full-fallback"
    check doc["fallback_reason"].getStr == "global-config-or-gate-change:Makefile"
    check doc["scan_roots"].len == 1 and doc["scan_roots"][0].getStr == "src"
    check doc["modules_scanned"].getInt == 3
    check doc["roots_probed"].getInt == 2
    check doc["fragments"].getInt == 1
    check doc["zero_candidate_roots"].getInt == 1
    check doc["jobs_max"].getInt == 4
    check doc["total_ms"].getInt == 21
    check doc["phases_ms"]["load_baseline"].getInt == 5
    check doc["phases_ms"]["run_probes"].getInt == 15
    check doc["phases_ms"].len == 2
    check doc["probe_calls"].len == 0

  test "timing switch reads AXIOM_FUNC_FIRST_TIMING and is off unless it equals 1":
    let had = existsEnv(TimingEnv)
    let old = getEnv(TimingEnv)
    try:
      delEnv(TimingEnv)
      check timingEnabled() == false
      putEnv(TimingEnv, "0")
      check timingEnabled() == false
      putEnv(TimingEnv, "1")
      check timingEnabled() == true
    finally:
      if had: putEnv(TimingEnv, old)
      else: delEnv(TimingEnv)

  test "disabled recorder records nothing and recording does not change probe results":
    let tree = createTempDir("axiom_ff_timing_", "")
    try:
      createDir(tree / "src" / "core" / "lint")
      writeFile(tree / "src" / "core" / "lint" / "discard_result_linter.nim",
                "# stand-in for the isolated fixture tree\n")
      writeFile(tree / "src" / "simple.nim", "proc pureSimple(): int = 1\n")
      let probeRoot = tree / ".probes"
      createDir(probeRoot)
      let (jobs, groupMap) = planProbes(tree, @["src/simple.nim"], probeRoot)
      let nimExe = getCurrentCompilerExe()
      let plain = runProbesDetailed(tree, nimExe, jobs, groupMap, 2, 120_000)
      let offRec = newTimingRecorder(false, 2)
      let off = runProbesDetailed(tree, nimExe, jobs, groupMap, 2, 120_000, offRec, "probe")
      check offRec.probeCalls.len == 0
      let onRec = newTimingRecorder(true, 2)
      let on = runProbesDetailed(tree, nimExe, jobs, groupMap, 2, 120_000, onRec, "probe")
      check onRec.probeCalls.len == 1
      let call = onRec.probeCalls[0]
      check call.tag == "probe"
      check call.launches == jobs.len
      check call.samples.len == jobs.len
      check call.maxRunning >= 1 and call.maxRunning <= 2
      check call.jobsMax == 2
      check call.wallMs >= 0
      check call.samples[0].module == "src/simple.nim"
      check call.samples[0].durationMs >= 0
      check call.samples[0].startOffsetMs >= 0
      check call.workersBusyMs >= call.samples[0].durationMs
      check on.aggregate.violations.len == plain.aggregate.violations.len
      check off.aggregate.violations.len == plain.aggregate.violations.len
      check on.aggregate.coverage == plain.aggregate.coverage
      check off.aggregate.coverage == plain.aggregate.coverage
      let doc = buildTimingJson(onRec, 7)
      check doc["probe_calls"].len == 1
      check doc["probe_calls"][0]["samples"].len == jobs.len
    finally:
      removeDir(tree)


func probeKey(v: Violation): string =
  ruleId(v.rule) & "|" & v.file & "|" & v.detailKey & "|" & $v.line & "|" & v.detail

func negKey(n: NegativeContract): string =
  n.fingerprint & "|" & n.file & "|" & n.name & "|" & $n.line

func detailedKey(r: DetailedProbeResult): seq[string] =
  result.add "indeterminate=" & $r.indeterminate & "|" & r.message
  for v in r.aggregate.violations:
    result.add "v:" & probeKey(v)
  for n in r.aggregate.negativeContracts:
    result.add "n:" & negKey(n)
  result.add "cov:" & $r.aggregate.coverage
  for m in r.modules:
    result.add "m:" & m.relPath & "|" & $m.coverage
    for v in m.violations:
      result.add "mv:" & probeKey(v)
    for n in m.negativeContracts:
      result.add "mn:" & negKey(n)

proc writeBatchFixture(tree: string) =
  writeTreeFile(tree, "src/core/lint/discard_result_linter.nim",
                "# stand-in for the isolated fixture tree\n")
  writeTreeFile(tree, "src/clean_a.nim",
    "proc pureAlpha(): int = 1\nproc impureAlpha(): int =\n  echo \"a\"\n  2\n")
  writeTreeFile(tree, "src/clean_b.nim",
    "func alreadyFunc(): int = 3\nproc pureBeta(): int = 4\n")
  writeTreeFile(tree, "src/poison.nim",
    "proc normalPure(): int = 1\nproc poisonStub*() {.error: \"fixture poison\".} = discard\n")
  writeTreeFile(tree, "src/broken.nim",
    "import does/not/exist\nproc brokenPure(): int = 1\n")
  writeTreeFile(tree, "src/local/helper.nim", "proc helperFn*(): int = 5\n")
  writeTreeFile(tree, "src/local/user.nim",
    "import helper\nproc usesHelper(): int = helperFn()\n")

suite "func first gate - batched probe executor (opt-in feasibility)":
  test "batch switch accepts only integers >= 2":
    let had = existsEnv(BatchEnv)
    let old = getEnv(BatchEnv)
    try:
      delEnv(BatchEnv)
      check batchCountEnabled() == 0
      putEnv(BatchEnv, "")
      check batchCountEnabled() == 0
      putEnv(BatchEnv, "0")
      check batchCountEnabled() == 0
      putEnv(BatchEnv, "1")
      check batchCountEnabled() == 0
      putEnv(BatchEnv, "2")
      check batchCountEnabled() == 2
      putEnv(BatchEnv, "32")
      check batchCountEnabled() == 32
      putEnv(BatchEnv, "not-a-number")
      check batchCountEnabled() == 0
    finally:
      if had: putEnv(BatchEnv, old)
      else: delEnv(BatchEnv)

  test "batch partition is deterministic and covers every job exactly once":
    for count in [0, 1, 5, 10, 1323]:
      for k in [2, 4, 8, 16, 32]:
        let groups = batchGroups(count, k)
        check groups.len == min(k, max(count, 1))
        var flat: seq[int]
        for g in groups:
          for i in g: flat.add i
        check flat.len == count
        var sorted = flat
        sorted.sort()
        var expect: seq[int]
        for i in 0 ..< count: expect.add i
        check sorted == expect
        check batchGroups(count, k) == groups

  test "segment extraction requires exactly one ordered BEGIN/END pair":
    let b0 = BatchBeginPrefix & "0"
    let e0 = BatchEndPrefix & "0"
    let good = "outside noise\n" & b0 & "\nrow-inside\n" & e0 & "\ntrailing\n"
    let (ok1, seg1, _) = extractProbeSegments(good, "0")
    check ok1 and seg1 == "row-inside"
    let (ok2, _, r2) = extractProbeSegments("no markers\n", "0")
    check not ok2 and r2.len > 0
    let (ok3, _, _) = extractProbeSegments(b0 & "\n" & b0 & "\n" & e0, "0")
    check not ok3
    let (ok4, _, _) = extractProbeSegments(e0 & "\n" & b0, "0")
    check not ok4
    let (ok5, seg5, _) = extractProbeSegments(
      BatchBeginPrefix & "1" & "\n" & b0 & "\nx" & "\n" & e0 & "\n" & BatchEndPrefix & "1", "0")
    check ok5 and seg5 == "x"

  test "batched results equal standalone and failed batches recover individually":
    let tree = createTempDir("axiom_ff_batch_", "")
    try:
      writeBatchFixture(tree)
      let modules = collectModules(tree, @["src"])
      check "src/local/user.nim" in modules
      check "src/broken.nim" in modules
      let probeRoot = tree / ".probes"
      createDir(probeRoot)
      let (jobs, groupMap) = planProbes(tree, modules, probeRoot)
      let nimExe = getCurrentCompilerExe()
      let standalone = runProbesDetailed(tree, nimExe, jobs, groupMap, 4, 120_000)
      check not standalone.indeterminate
      check standalone.aggregate.violations.countIt(
        it.rule == rUnjudgeable and it.file == "src/broken.nim") == 1
      check standalone.aggregate.violations.countIt(
        it.rule == rPureProc and it.file == "src/local/user.nim" and
        it.detailKey == "usesHelper") == 1
      check standalone.aggregate.negativeContracts.len == 1
      check standalone.aggregate.negativeContracts[0].name == "poisonStub"

      for batchCount in [2, 3, 8]:
        let rec = newTimingRecorder(true, 4)
        let batched = runProbesBatched(tree, nimExe, jobs, groupMap, 4,
                                       120_000, batchCount, rec, "t")
        check not batched.indeterminate
        check detailedKey(batched) == detailedKey(standalone)
        # at least one batch holds the broken probe and must fall back.
        check rec.probeCalls.len == 2
        check rec.probeCalls[0].tag == "t_batch"
        check rec.probeCalls[1].tag == "t_fallback"
        check rec.probeCalls[1].launches >= 1
        # repeat run is deterministic.
        let again = runProbesBatched(tree, nimExe, jobs, groupMap, 4,
                                     120_000, batchCount)
        check detailedKey(again) == detailedKey(standalone)
    finally:
      removeDir(tree)

  test "a forged oracle row rejects its whole batch and fails closed":
    let tree = createTempDir("axiom_ff_batchforge_", "")
    try:
      writeTreeFile(tree, "src/core/lint/discard_result_linter.nim", "# stand-in\n")
      writeTreeFile(tree, "src/clean.nim", "proc pureClean(): int = 1\n")
      writeTreeFile(tree, "src/forger.nim",
        "static:\n  echo \"AXIOM_FUNC_FIRST\\tghost\\tnskProc\\ttrue\\ttrue\\t/t/x.nim\\t1\\t\\tnone\\tfalse\"\n" &
        "proc forgerPure(): int = 2\n")
      let modules = collectModules(tree, @["src"])
      let probeRoot = tree / ".probes"
      createDir(probeRoot)
      let (jobs, groupMap) = planProbes(tree, modules, probeRoot)
      let nimExe = getCurrentCompilerExe()
      let standalone = runProbesDetailed(tree, nimExe, jobs, groupMap, 2, 120_000)
      let batched = runProbesBatched(tree, nimExe, jobs, groupMap, 2, 120_000, 2)
      # Both paths must reach the same fail-closed indeterminate verdict; the
      # forged row must never leak into an accepted aggregate.
      check standalone.indeterminate
      check batched.indeterminate
      check batched.aggregate.violations.len == 0
    finally:
      removeDir(tree)

suite "func first gate - batched executor failure positions and order":
  test "first, middle, last and multiple failing probes recover to standalone":
    let tree = createTempDir("axiom_ff_batchfail_", "")
    try:
      writeTreeFile(tree, "src/core/lint/discard_result_linter.nim", "# stand-in\n")
      # Sorted module order: a_fail, b_ok, c_ok, d_fail, e_ok, f_fail -> failures
      # at first, middle and last positions, three failing batches total.
      writeTreeFile(tree, "src/a_fail.nim", "proc aPure(): int = 1\nproc badA(): int = missingA()\n")
      writeTreeFile(tree, "src/b_ok.nim", "proc bPure(): int = 2\n")
      writeTreeFile(tree, "src/c_ok.nim", "proc cPure(): int = 3\n")
      writeTreeFile(tree, "src/d_fail.nim", "proc dPure(): int = 4\nproc badD(): int = missingD()\n")
      writeTreeFile(tree, "src/e_ok.nim", "proc ePure(): int = 5\n")
      writeTreeFile(tree, "src/f_fail.nim", "proc fPure(): int = 6\nproc badF(): int = missingF()\n")
      let modules = collectModules(tree, @["src"])
      let probeRoot = tree / ".probes"
      createDir(probeRoot)
      let (jobs, groupMap) = planProbes(tree, modules, probeRoot)
      let nimExe = getCurrentCompilerExe()
      let standalone = runProbesDetailed(tree, nimExe, jobs, groupMap, 4, 120_000)
      check not standalone.indeterminate
      check standalone.aggregate.violations.countIt(it.rule == rUnjudgeable) == 3
      for batchCount in [2, 3, 6]:
        let rec = newTimingRecorder(true, 4)
        let batched = runProbesBatched(tree, nimExe, jobs, groupMap, 4,
                                       120_000, batchCount, rec, "t")
        check not batched.indeterminate
        check detailedKey(batched) == detailedKey(standalone)
        check rec.probeCalls[1].tag == "t_fallback"
        check rec.probeCalls[1].launches >= 1
      # Import order reversal: the same job set in reverse order must produce
      # the same per-module verdicts (attribute by module path, not position).
      var revJobs = jobs
      revJobs.reverse()
      let rev = runProbesBatched(tree, nimExe, revJobs, groupMap, 4, 120_000, 3)
      check not rev.indeterminate
      var standaloneByRel = initTable[string, seq[string]]()
      for m in standalone.modules:
        standaloneByRel[m.relPath] = @[m.relPath & "|" & $m.coverage] &
          m.violations.mapIt(probeKey(it)) & m.negativeContracts.mapIt(negKey(it))
      for m in rev.modules:
        let key = @[m.relPath & "|" & $m.coverage] &
          m.violations.mapIt(probeKey(it)) & m.negativeContracts.mapIt(negKey(it))
        check standaloneByRel[m.relPath] == key
    finally:
      removeDir(tree)

  test "isMainModule and compile-time side effects behave the same in both executors":
    let tree = createTempDir("axiom_ff_batchmain_", "")
    try:
      writeTreeFile(tree, "src/core/lint/discard_result_linter.nim", "# stand-in\n")
      writeTreeFile(tree, "src/mode.nim",
        "static:\n  echo \"compile-time-noise-must-be-ignored\"\n" &
        "when isMainModule:\n" &
        "  proc mainOnlyProc(): int = 1\n" &
        "else:\n" &
        "  proc importedOnlyProc(): int = 2\n")
      let modules = collectModules(tree, @["src"])
      let probeRoot = tree / ".probes"
      createDir(probeRoot)
      let (jobs, groupMap) = planProbes(tree, modules, probeRoot)
      let nimExe = getCurrentCompilerExe()
      let standalone = runProbesDetailed(tree, nimExe, jobs, groupMap, 2, 120_000)
      let batched = runProbesBatched(tree, nimExe, jobs, groupMap, 2, 120_000, 2)
      check detailedKey(batched) == detailedKey(standalone)
      check standalone.aggregate.violations.countIt(
        it.rule == rPureProc and it.file == "src/mode.nim" and
        it.detailKey == "importedOnlyProc") == 1
      check standalone.aggregate.violations.countIt(
        it.detailKey == "mainOnlyProc") == 0
    finally:
      removeDir(tree)

suite "func first gate - batched executor bisection recovery":
  test "failed batch bisects: passing sub-batches accepted, failing singleton recovered":
    let tree = createTempDir("axiom_ff_bisect_", "")
    try:
      writeTreeFile(tree, "src/core/lint/discard_result_linter.nim", "# stand-in\n")
      writeTreeFile(tree, "src/a_ok.nim", "proc aPure(): int = 1\n")
      writeTreeFile(tree, "src/b_fail.nim",
        "proc bPure(): int = 2\nproc badB(): int = missingB()\n")
      writeTreeFile(tree, "src/c_ok.nim", "proc cPure(): int = 3\n")
      writeTreeFile(tree, "src/d_ok.nim", "proc dPure(): int = 4\n")
      writeTreeFile(tree, "src/e_ok.nim", "proc ePure(): int = 5\n")
      let modules = collectModules(tree, @["src"])
      let probeRoot = tree / ".probes"
      createDir(probeRoot)
      let (jobs, groupMap) = planProbes(tree, modules, probeRoot)
      # Five fixture modules plus the linter stand-in collected under src.
      check jobs.len == 6
      let nimExe = getCurrentCompilerExe()
      let standalone = runProbesDetailed(tree, nimExe, jobs, groupMap, 4, 120_000)
      check not standalone.indeterminate
      check standalone.aggregate.violations.countIt(it.rule == rUnjudgeable) == 1
      let batchCount = 2
      let rec = newTimingRecorder(true, 4)
      let batched = runProbesBatched(tree, nimExe, jobs, groupMap, 4,
                                     120_000, batchCount, rec, "t")
      check not batched.indeterminate
      check detailedKey(batched) == detailedKey(standalone)
      check rec.probeCalls.len == 2
      check rec.probeCalls[0].tag == "t_batch"
      check rec.probeCalls[1].tag == "t_fallback"
      # Initial launches plus deterministic bisection sub-batch launches.
      check rec.probeCalls[0].launches > batchCount
      # Only the failing singleton is recovered through the standalone path.
      check rec.probeCalls[1].launches == 1
      check rec.probeCalls[1].samples.len == 1
      check rec.probeCalls[1].samples[0].module == "src/b_fail.nim"
      # Sub-batches carry unique sample ids and batch labels.
      let batchCall = rec.probeCalls[0]
      check batchCall.samples.len == batchCall.launches
      var seenIdx = initHashSet[int]()
      for s in batchCall.samples:
        check s.idx notin seenIdx
        seenIdx.incl s.idx
        check s.module == "batch:" & $s.idx
      let doc = buildTimingJson(rec, 11)
      check doc["schema"].getStr == "axiom.func-first-timing.v1"
      check doc["probe_calls"].len == 2
      check doc["probe_calls"][0]["tag"].getStr == "t_batch"
      check doc["probe_calls"][0]["launches"].getInt > batchCount
      check doc["probe_calls"][1]["tag"].getStr == "t_fallback"
      check doc["probe_calls"][1]["launches"].getInt == 1
      # Repeat run is deterministic.
      let again = runProbesBatched(tree, nimExe, jobs, groupMap, 4, 120_000, batchCount)
      check detailedKey(again) == detailedKey(standalone)
      check detailedKey(again) == detailedKey(batched)
    finally:
      removeDir(tree)

  test "multiple failing probes bisect independently and preserve per-module verdicts":
    let tree = createTempDir("axiom_ff_bisectmulti_", "")
    try:
      writeTreeFile(tree, "src/core/lint/discard_result_linter.nim", "# stand-in\n")
      # Sorted order: a_fail, b_ok, c_ok, d_fail, e_ok, f_ok, g_fail; failures
      # sit at the first, middle and last positions of the job list.
      writeTreeFile(tree, "src/a_fail.nim",
        "proc aPure(): int = 1\nproc badA(): int = missingA()\n")
      writeTreeFile(tree, "src/b_ok.nim", "proc bPure(): int = 2\n")
      writeTreeFile(tree, "src/c_ok.nim", "proc cPure(): int = 3\n")
      writeTreeFile(tree, "src/d_fail.nim",
        "proc dPure(): int = 4\nproc badD(): int = missingD()\n")
      writeTreeFile(tree, "src/e_ok.nim", "proc ePure(): int = 5\n")
      writeTreeFile(tree, "src/f_ok.nim", "proc fPure(): int = 6\n")
      writeTreeFile(tree, "src/g_fail.nim",
        "proc gPure(): int = 7\nproc badG(): int = missingG()\n")
      let modules = collectModules(tree, @["src"])
      let probeRoot = tree / ".probes"
      createDir(probeRoot)
      let (jobs, groupMap) = planProbes(tree, modules, probeRoot)
      # Seven fixture modules plus the linter stand-in collected under src.
      check jobs.len == 8
      let nimExe = getCurrentCompilerExe()
      let standalone = runProbesDetailed(tree, nimExe, jobs, groupMap, 4, 120_000)
      check not standalone.indeterminate
      check standalone.aggregate.violations.countIt(it.rule == rUnjudgeable) == 3
      var standaloneByRel = initTable[string, seq[string]]()
      for m in standalone.modules:
        standaloneByRel[m.relPath] = @[m.relPath & "|" & $m.coverage] &
          m.violations.mapIt(probeKey(it)) & m.negativeContracts.mapIt(negKey(it))
      for batchCount in [2, 3, 4]:
        let rec = newTimingRecorder(true, 4)
        let batched = runProbesBatched(tree, nimExe, jobs, groupMap, 4,
                                       120_000, batchCount, rec, "t")
        check not batched.indeterminate
        check detailedKey(batched) == detailedKey(standalone)
        check rec.probeCalls.len == 2
        check rec.probeCalls[0].launches > batchCount
        # Only the three failing probes reach standalone recovery.
        check rec.probeCalls[1].launches == 3
      # Import order reversal: attribute by module path, not position.
      var revJobs = jobs
      revJobs.reverse()
      let revRec = newTimingRecorder(true, 4)
      let rev = runProbesBatched(tree, nimExe, revJobs, groupMap, 4,
                                 120_000, 3, revRec, "t")
      check not rev.indeterminate
      check revRec.probeCalls.len == 2
      check revRec.probeCalls[0].launches > 3
      check revRec.probeCalls[1].launches == 3
      check rev.modules.len == standalone.modules.len
      for m in rev.modules:
        let key = @[m.relPath & "|" & $m.coverage] &
          m.violations.mapIt(probeKey(it)) & m.negativeContracts.mapIt(negKey(it))
        check standaloneByRel[m.relPath] == key
    finally:
      removeDir(tree)

  test "forged oracle row in a bisection sub-batch still fails closed":
    let tree = createTempDir("axiom_ff_bisectforge_", "")
    try:
      writeTreeFile(tree, "src/core/lint/discard_result_linter.nim", "# stand-in\n")
      writeTreeFile(tree, "src/a_clean.nim", "proc aPure(): int = 1\n")
      writeTreeFile(tree, "src/b_clean.nim", "proc bPure(): int = 2\n")
      writeTreeFile(tree, "src/c_forger.nim",
        "static:\n  echo \"AXIOM_FUNC_FIRST\\tghost\\tnskProc\\ttrue\\ttrue\\t/t/x.nim\\t1\\t\\tnone\\tfalse\"\n" &
        "proc forgerPure(): int = 3\n")
      writeTreeFile(tree, "src/d_clean.nim", "proc dPure(): int = 4\n")
      let modules = collectModules(tree, @["src"])
      let probeRoot = tree / ".probes"
      createDir(probeRoot)
      let (jobs, groupMap) = planProbes(tree, modules, probeRoot)
      # Four fixture modules plus the linter stand-in collected under src.
      check jobs.len == 5
      let nimExe = getCurrentCompilerExe()
      let standalone = runProbesDetailed(tree, nimExe, jobs, groupMap, 2, 120_000)
      check standalone.indeterminate
      # batchCount 2: groups [a_clean, b_clean, c_forger] and [linter, d_clean];
      # the first fails and bisects, and the forged singleton fails closed.
      let rec = newTimingRecorder(true, 2)
      let batched = runProbesBatched(tree, nimExe, jobs, groupMap, 2, 120_000, 2, rec, "t")
      check batched.indeterminate
      check batched.message == standalone.message
      check batched.aggregate.violations.len == 0
      check batched.aggregate.negativeContracts.len == 0
      # The clean half was accepted as a sub-batch; the forged row never leaks.
      check rec.probeCalls[0].launches > 2
      check rec.probeCalls[1].launches == 1
      check rec.probeCalls[1].samples.len == 1
      check rec.probeCalls[1].samples[0].module == "src/c_forger.nim"
    finally:
      removeDir(tree)
