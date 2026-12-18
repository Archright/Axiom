## func_first_gate.nim — compiler-authority `func`-first ratchet.
##
## Trust Fact enforced: every routine the Nim compiler proves side-effect free
## is declared `func`. The compiler's effect system is the single authority:
## the judge asks the pinned compiler (`std/effecttraits.hasNoSideEffects`) for
## each `proc` declaration in the scanned tree, and a `proc` for which the
## compiler succeeds in proving `tfNoSideEffect` is a violation — it must be a
## `func` so that the compiler rejects any future edit that introduces a side
## effect at the declaration itself.
##
## No source text, comment, pragma marker, whitelist or call-graph heuristic
## decides purity. Text is used only to enumerate candidate routine names and
## `include` edges; the verdict on every candidate comes from the compiler's
## own semantic pass. An `include` fragment is not probed standalone: it is
## audited inside its including module's probe and its symbols are attributed
## back to the fragment file by their definition site. A module the probe
## cannot compile is not silently skipped: it is a visible `oracle_unjudgeable`
## violation anchored in the baseline (count ratchet, like every other debt
## item), so a new unjudgeable module is a regression.
##
## Rules (the complete set — no others):
##   R1 pure_proc_must_be_func — a `proc` with a body whose symbol the compiler
##                                proves `hasNoSideEffects == true` must be
##                                declared `func`
##   R2 oracle_unjudgeable      — the module's compiler probe failed to compile,
##                                so its `proc`s could not be judged
##
## Approval is the baseline, and only the baseline:
## `data/func_first_baseline.json` anchors every pre-existing violation by a
## SHA-256 fingerprint over (rule, tree-relative file, routine name) and its
## observed occurrence count. Line numbers are normalized out, so moving code is
## not a regression; a changed declaration line is not identity churn either.
##
## The anchor is a COUNT ratchet, not a membership set:
##   observed > anchored  → regression (exit 1)
##   unknown fingerprint  → regression (exit 1)
##   observed < anchored  → PASS (paying debt down is always allowed)
##
## Compiler identity is part of the policy: the baseline records the compiler
## version it was anchored under (`compiler_version`) and a mismatch is
## INDETERMINATE (exit 2), so a different compiler can never silently grade the
## tree with a different effect oracle.
##
## Tree and policy are separate by construction: the scanned tree comes from
## `--tree` (default: cwd) so CI can judge a candidate checkout, while the
## baseline is ALWAYS read from cwd — the judge and its policy come from the
## base commit, the payload from the head. NOTE: probing a tree invokes the
## Nim compiler on that tree's sources, which runs their compile-time code; this
## gate is a build-time gate for trees that are already eligible to be built
## (it is NOT a data-only attest-stage judge).
##
## Exit codes: 0 = no regression · 1 = regression · 2 = judgment impossible
## (missing or unopenable tree, absent or malformed baseline, compiler
## version mismatch, missing compiler, probe timeout, bad argument).
##
## Usage:
##   nim c --hints:off -d:release -o:bin/func_first_gate tools/ci/func_first_gate.nim
##   bin/func_first_gate                     # --check (default), cwd tree
##   bin/func_first_gate --tree _candidate   # judge a candidate checkout, cwd baseline
##   bin/func_first_gate --update-baseline   # re-anchor current violations
##   bin/func_first_gate --nim /path/to/nim --jobs 4

import core/trusted/layer_declaration
axiomLayer "tools"
{.push raises: [CatchableError].}

import core/trusted/axiom_pragmas ## axiomEffect / tags pragmas
import std/[algorithm, json, monotimes, os, osproc, sequtils, streams,
            strutils, tables, times]
import checksums/sha2

const
  ScannedRoot* = "src/core"
  BaselineRelPath* = "data/func_first_baseline.json"
  BaselineVersion* = 1
  RuleVersion* = 1
  GateId* = "func_first"
  OraclePrefix* = "AXIOM_FUNC_FIRST\t"
  SkipPrefix* = "AXIOM_FUNC_FIRST_SKIP\t"
  DefaultTimeoutMs* = 180_000
  NimPackages* = ["checksums", "ed25519", "fusion", "malebolgia", "nimcrypto"]

type
  Rule* = enum
    rPureProc, rUnjudgeable

  Violation* = object
    rule*: Rule
    file*: string       ## tree-relative, forward slashes
    detailKey*: string  ## proc name for R1, "module" for R2
    line*: int
    detail*: string     ## human-readable, never part of identity

  Regressed* = object
    fingerprint*: string
    rule*: Rule
    file*: string
    detail*: string
    observed*: int
    anchored*: int
    extraLines*: seq[int]

  OracleRow* = object
    name*: string
    symKind*: string
    noSE*: bool
    hasBody*: bool
    defFile*: string
    defLine*: int

  ProbeJob* = object
    relPath*: string      ## tree-relative module path
    probeDir*: string
    driverPath*: string
    owners*: Table[string, string]  ## candidate name -> declaring file

const AllRules: array[2, Rule] = [rPureProc, rUnjudgeable]

func ruleId*(r: Rule): string {.raises: [].} =
  case r
  of rPureProc: "pure_proc_must_be_func"
  of rUnjudgeable: "oracle_unjudgeable"

# ── Pure judgment core ───────────────────────────────────────────────────────

func normalizeRel*(p: string): string {.raises: [].} =
  ## Tree-relative identity: forward slashes only, no leading "./".
  result = p.replace('\\', '/')
  while result.startsWith("./"):
    result = result[2 .. ^1]

func foldPath*(tree, p: string): string {.raises: [].} =
  ## Normalize an absolute path produced by the compiler to a tree-relative
  ## forward-slash path. Absolute temp paths never become part of identity.
  let a = p.replace('\\', '/')
  let t = tree.replace('\\', '/').strip(leading = false, trailing = true, chars = {'/'})
  if t.len > 0 and a.len > t.len and a.startsWith(t) and a[t.len] == '/':
    result = normalizeRel(a[t.len + 1 .. ^1])
  else:
    result = normalizeRel(p)

func fingerprint*(v: Violation): string {.raises: [].} =
  ## Rule + tree-relative file + normalized detail key. Line numbers and
  ## absolute paths never enter identity: identical tree → identical
  ## fingerprint in any checkout.
  var hasher = initSha_256()
  hasher.update(ruleId(v.rule) & "::" & normalizeRel(v.file) & "::" & v.detailKey)
  $hasher.digest()

func compareViolations(a, b: Violation): int {.raises: [].} =
  result = cmp(a.file, b.file)
  if result == 0: result = cmp(ruleId(a.rule), ruleId(b.rule))
  if result == 0: result = cmp(a.detailKey, b.detailKey)
  if result == 0: result = cmp(a.line, b.line)

func sortViolations*(violations: var seq[Violation]) {.raises: [].} =
  violations.sort(compareViolations)

func anchorCounts*(violations: seq[Violation]): Table[string, int] {.raises: [].} =
  result = initTable[string, int]()
  for v in violations:
    let fp = fingerprint(v)
    result[fp] = result.getOrDefault(fp) + 1

func judge*(violations: seq[Violation], anchors: Table[string, int]): seq[Regressed] {.raises: [].} =
  ## Count ratchet, not a membership test. Group the observed violations by
  ## fingerprint and compare each group's size with its anchor:
  ##   observed > anchored → regression (a second copy of an anchored defect
  ##                          is caught, not absorbed)
  ##   unknown fingerprint → regression
  ##   observed < anchored → pass (paying debt down is never a failure)
  var order: seq[string]
  var groups = initTable[string, seq[Violation]]()
  for v in violations:
    let fp = fingerprint(v)
    if fp notin groups:
      order.add fp
    groups[fp] = groups.getOrDefault(fp) & @[v]
  for fp in order:
    var group = groups.getOrDefault(fp)
    group.sort(compareViolations)
    let anchored = anchors.getOrDefault(fp)
    if group.len <= anchored:
      continue
    var extra: seq[int]
    for i in anchored ..< group.len:
      extra.add group[i].line
    result.add Regressed(fingerprint: fp, rule: group[0].rule, file: group[0].file,
                         detail: group[0].detail, observed: group.len,
                         anchored: anchored, extraLines: extra)
  result.sort(proc (a, b: Regressed): int {.raises: [].} =
    result = cmp(a.file, b.file)
    if result == 0: result = cmp(ruleId(a.rule), ruleId(b.rule))
    if result == 0: result = cmp(a.fingerprint, b.fingerprint))

# ── Probe source generation (pure string building) ───────────────────────────

func extractProcNames*(source: string): seq[string] {.raises: [].} =
  ## Enumerate candidate `proc` declaration names from source text. This is
  ## only a name list for the compiler probe — never a purity judgment. Both
  ## identifier names and operator names in backticks are recognized.
  var seen = initTable[string, bool]()
  for line in source.splitLines():
    var i = 0
    while i < line.len and line[i] in {' ', '\t'}: inc i
    if i + 5 >= line.len or line[i .. i + 3] != "proc":
      continue
    let after = i + 4
    if after < line.len and line[after] notin {' ', '\t', '`'}:
      continue
    var j = after
    while j < line.len and line[j] in {' ', '\t'}: inc j
    if j >= line.len: continue
    var name = ""
    if line[j] == '`':
      inc j
      let start = j
      while j < line.len and line[j] != '`': inc j
      if j >= line.len or j == start: continue
      name = line[start ..< j]
      inc j
    else:
      if not (line[j].isAlphaAscii or line[j] == '_'): continue
      let start = j
      while j < line.len and (line[j].isAlphaNumeric or line[j] == '_'): inc j
      name = line[start ..< j]
    if name.len > 0 and name notin seen:
      seen[name] = true
      result.add name
  result.sort()

func parseProbeLine*(line: string): (bool, OracleRow) {.raises: [].} =
  ## Parse one ORACLE row: prefix already matched by caller. Returns (ok, row).
  ## Fields: name, symKind, noSE, hasBody, defFile, defLine.
  if not line.startsWith(OraclePrefix):
    return (false, OracleRow())
  let parts = line[OraclePrefix.len .. ^1].split('\t')
  if parts.len < 6:
    return (false, OracleRow())
  var row = OracleRow(name: parts[0], symKind: parts[1], noSE: parts[2] == "true",
                      hasBody: parts[3] == "true", defFile: parts[4], defLine: 0)
  try:
    row.defLine = parseInt(parts[5])
  except ValueError:
    row.defLine = 0
  (true, row)

func rowsToViolations*(rows: seq[OracleRow]; tree: string;
                       group: seq[string]): seq[Violation] {.raises: [].} =
  ## Compiler-authority classification: a row is a violation iff the compiler
  ## itself says `proc` (not `func`) with a body and `hasNoSideEffects` true,
  ## and its definition site belongs to this probe's module/include group.
  ## Every other row is silent. Attribution is by definition file, so procs
  ## declared in an included fragment count for the fragment file.
  var groupSet = initTable[string, bool]()
  for g in group:
    groupSet[normalizeRel(g)] = true
  for row in rows:
    let defRel = foldPath(tree, row.defFile)
    if defRel.len == 0 or defRel notin groupSet:
      continue
    if row.symKind != "nskProc" or not row.noSE or not row.hasBody:
      continue
    result.add Violation(
      rule: rPureProc,
      file: defRel,
      detailKey: row.name,
      line: row.defLine,
      detail: "compiler proves proc '" & row.name & "' has no side effects; declare it func"
    )

func parseOracleOutput*(output: string; tree: string): seq[OracleRow] {.raises: [].} =
  discard tree
  for line in output.splitLines():
    if line.startsWith(OraclePrefix):
      let (ok, row) = parseProbeLine(line)
      if ok:
        result.add row

func parseSkipNames*(output: string): seq[string] {.raises: [].} =
  ## Candidate names the compiler refused to type-check (for example an
  ## `{.error.}` poison stub). They are surfaced as visible unjudgeable debt,
  ## never silently dropped.
  var seen = initTable[string, bool]()
  for line in output.splitLines():
    if line.startsWith(SkipPrefix):
      let name = line[SkipPrefix.len .. ^1].strip().strip(chars = {'`'})
      if name.len > 0 and name notin seen:
        seen[name] = true
        result.add name
  result.sort()

func firstErrorLine*(output: string): string {.raises: [].} =
  for line in output.splitLines():
    if "Error:" in line:
      return line.strip()
  ""

func buildProbeSource*(includeRelPath: string; groupNames: seq[string]): string {.raises: [].} =
  ## Deterministic probe source. `include` splices the target module into the
  ## probe so private and exported symbols alike are visible to the typed
  ## macro; `when declared` skips names in inactive conditional branches and
  ## local declarations that are not module-scope.
  result = "import std/macros\n" &
           "import std/effecttraits\n" &
           "import std/strutils\n\n" &
           "macro auditOne(sym: typed): untyped =\n" &
           "  var procs: seq[NimNode]\n" &
           "  if sym.kind == nnkSym:\n" &
           "    procs.add sym\n" &
           "  elif sym.kind in {nnkOpenSymChoice, nnkClosedSymChoice}:\n" &
           "    for i in 0..<sym.len: procs.add sym[i]\n" &
           "  for s in procs:\n" &
           "    if s.kind == nnkSym and s.symKind in {nskProc, nskFunc}:\n" &
           "      var fname = \"\"\n" &
           "      var fline = 0\n" &
           "      var hasBody = false\n" &
           "      try:\n" &
           "        let impl = s.getImpl\n" &
           "        if impl.kind in {nnkProcDef, nnkFuncDef}:\n" &
           "          let li = impl.lineInfoObj\n" &
           "          fname = li.filename\n" &
           "          fline = li.line\n" &
           "          hasBody = impl.len > 6 and impl[6].kind != nnkEmpty\n" &
           "      except CatchableError:\n" &
           "        discard\n" &
           "      echo \"AXIOM_FUNC_FIRST\\t\", s.repr, \"\\t\", s.symKind, \"\\t\", " &
           "hasNoSideEffects(s), \"\\t\", hasBody, \"\\t\", fname, \"\\t\", fline\n" &
           "  result = newEmptyNode()\n\n" &
           "macro auditSkip(name: untyped): untyped =\n" &
           "  echo \"" & SkipPrefix & "\", name.repr.strip(chars = {'`'})\n" &
           "  result = newEmptyNode()\n" &
           "include \"" & includeRelPath.replace('\\', '/') & "\"\n"
  for name in groupNames:
    result.add "when declared(`" & name & "`):\n"
    result.add "  when compiles(auditOne(`" & name & "`)):\n"
    result.add "    auditOne(`" & name & "`)\n"
    result.add "  else:\n"
    result.add "    auditSkip(`" & name & "`)\n"

# ── Filesystem / process boundary ────────────────────────────────────────────

proc log(msg: string) {.raises: [IOError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  echo msg

proc warn(msg: string) {.raises: [IOError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  stderr.writeLine(msg)

proc resolveScanRoot*(tree, cwd: string): (string, string) {.raises: [IOError, OSError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Returns (treeAbs, scanRoot) on success, or ("", reason) on failure.
  let base = if tree.len > 0: tree else: cwd
  if base.len == 0:
    return ("", "no scan tree given and cwd is empty")
  let baseAbs = if isAbsolute(base): normalizedPath(base)
               else: normalizedPath(getCurrentDir() / base)
  if not dirExists(baseAbs):
    return ("", "scan tree does not exist or is not a directory: " & base)
  let scanRoot = normalizedPath(baseAbs / ScannedRoot)
  if not dirExists(scanRoot):
    return ("", "scan universe is not closed — no " & ScannedRoot &
                " under: " & base)
  (baseAbs, scanRoot)

proc collectModules(treeAbs, scanRoot: string): seq[string] {.raises: [OSError, IOError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Tree-relative paths of every module under the scan root, lexicographically
  ## sorted so filesystem iteration order can never reach the output.
  let treeNorm = treeAbs.replace('\\', '/').strip(leading = false, trailing = true, chars = {'/'})
  for path in walkDirRec(scanRoot):
    if path.endsWith(".nim"):
      let p = path.replace('\\', '/')
      let rel = if p.startsWith(treeNorm & "/"): p[(treeNorm.len + 1) .. ^1] else: p
      result.add normalizeRel(rel)
  result.sort()

proc resolveInclude(tree, includerRel, rawSpec: string): string {.raises: [].} =
  ## Resolve one `include` target to a tree-relative `.nim` path, or "" when
  ## unresolvable. Search order is deterministic (includer directory, src,
  ## tools, root).
  var spec = rawSpec.strip().strip(chars = {'"', '\''})
  if spec.len == 0: return ""
  let incDir = tree / parentDir(includerRel)
  var bases = @[incDir, tree / "src", tree / "tools", tree]
  var candidates: seq[string]
  for b in bases:
    if spec.endsWith(".nim"):
      candidates.add b / spec
    else:
      candidates.add b / (spec & ".nim")
  for c in candidates:
    if fileExists(c):
      return foldPath(tree, c)
  ""

proc parseIncludeSpecs(line: string): seq[string] {.raises: [].} =
  ## Parse the operand of an `include` statement (quoted form or comma list).
  var rest = line.strip()
  if not rest.startsWith("include"): return @[]
  if rest.len > 7 and rest[7] notin {' ', '\t'}: return @[]
  rest = rest[7 .. ^1].strip()
  # Drop trailing comment and a trailing ':' (pragmas are not include targets).
  let hashPos = rest.find('#')
  if hashPos >= 0: rest = rest[0 ..< hashPos].strip()
  if rest.endsWith(":"): rest = rest[0 ..< ^1].strip()
  if rest.len == 0: return @[]
  if rest.startsWith("\"") or rest.startsWith("'"):
    return @[rest]
  for part in rest.split(','):
    let p = part.strip()
    if p.len > 0:
      result.add p

proc includeClosure(tree: string; files: Table[string, string];
                    start: string): seq[string] {.raises: [].} =
  ## Transitive `include` closure of `start` restricted to discovered modules,
  ## sorted and de-duplicated (deterministic).
  var seen = initTable[string, bool]()
  var stack = @[start]
  while stack.len > 0:
    let cur = stack.pop()
    if cur in seen: continue
    seen[cur] = true
    let src = files.getOrDefault(cur)
    if src.len == 0: continue
    for line in src.splitLines():
      let stripped = line.strip()
      if not stripped.startsWith("include"): continue
      for spec in parseIncludeSpecs(line):
        let res = resolveInclude(tree, cur, spec)
        if res.len > 0 and res in files and res notin seen:
          stack.add res
  for k in seen.keys():
    result.add k
  result.sort()

proc directIncludes(tree: string; files: Table[string, string];
                    rel: string): seq[string] {.raises: [].} =
  let src = files.getOrDefault(rel)
  if src.len == 0: return @[]
  for line in src.splitLines():
    let stripped = line.strip()
    if not stripped.startsWith("include"): continue
    for spec in parseIncludeSpecs(line):
      let res = resolveInclude(tree, rel, spec)
      if res.len > 0 and res in files:
        result.add res

proc safeFindExe(name: string): string {.raises: [].} =
  try:
    result = findExe(name)
  except OSError:
    result = ""

proc findNimToolchainRoot(nimExe: string): string {.raises: [CatchableError].} =
  ## Locate the toolchain root that contains `compiler/*.nim`. A symlinked
  ## compiler shim (e.g. /usr/local/bin/nim -> /opt/nim-x/bin/nim) must be
  ## followed to its real target before taking parentDir twice.
  let fromEnv = getEnv("NIM_TOOLCHAIN_ROOT")
  if fromEnv.len > 0 and fileExists(fromEnv / "compiler" / "ast.nim"):
    return fromEnv
  let resolved = safeFindExe(nimExe)
  if resolved.len == 0:
    return ""
  var exes = @[resolved]
  try:
    let real = expandSymlink(resolved)
    if real.len > 0 and real != resolved:
      if isAbsolute(real): exes.add real
      else: exes.add parentDir(resolved) / real
  except CatchableError:
    discard  # axiom:best-effort(expandSymlink unavailable — try the unresolved shim path next)
  for exe in exes:
    try:
      let root = parentDir(parentDir(absolutePath(exe)))
      if fileExists(root / "compiler" / "ast.nim"):
        return root
    except CatchableError:
      discard  # axiom:best-effort(relative path cannot be absolutized — try next candidate)
  ""

proc injectPackagePaths*(): seq[string] {.raises: [OSError].} =
  ## Mirror config/paths.nims `injectAxiomDependencies`: locate each pinned
  ## package under $HOME/.nimble/pkgs2 deterministically (sorted directory
  ## names, first prefix match).
  let home = if getEnv("HOME").len > 0: getEnv("HOME") else: getHomeDir()
  let pkgs2 = home / ".nimble" / "pkgs2"
  if not dirExists(pkgs2): return @[]
  var dirs: seq[string]
  for kind, path in walkDir(pkgs2):
    if kind == pcDir:
      dirs.add path
  dirs.sort()
  for name in NimPackages:
    for d in dirs:
      if extractFilename(d).startsWith(name & "-"):
        result.add d
        break

proc oracleFlags*(tree, nimExe: string; pkgPaths: seq[string];
                 probeDir: string): seq[string] {.raises: [CatchableError].} =
  result = @[
    "check", "--hints:off", "--warnings:off", "--warningAsError:off",
    "--skipParentCfg", "--skipProjCfg", "--styleCheck:off", "--errorMax:20",
    "--experimental:caseStmtMacros", "--maxLoopIterationsVM:100000000",
    "--threads:on", "--mm:arc", "-d:ssl",
    "--path:" & tree, "--path:" & (tree / "src"), "--path:" & (tree / "tools"),
    "--define:AXIOM_ENFORCE_GATE_PRAGMAS=1",
    "--define:axiomProjectPath=" & tree,
    "--import:core/lint/discard_result_linter",
  ]
  let tc = findNimToolchainRoot(nimExe)
  if tc.len > 0:
    result.add "--path:" & tc
  for p in pkgPaths:
    result.add "--path:" & p
  result.add "--nimcache:" & probeDir

proc readCompilerVersion(nimExe: string): string
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let cmd = quoteShellCommand(@[nimExe, "--version"])
  let res = execCmdEx(cmd)
  for line in res.output.splitLines():
    let idx = line.find("Version")
    if idx >= 0:
      let rest = line[idx + 7 .. ^1].strip()
      var ver = ""
      for c in rest:
        if c in {'0'..'9', '.'}: ver.add c
        else: break
      if ver.len > 0:
        return ver
  ""

proc runProbes(treeAbs, nimExe: string; jobs: seq[ProbeJob];
               groupMap: Table[string, seq[string]];
               jobsMax: int; timeoutMs: int
              ): (bool, string, seq[Violation])
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Run up to jobsMax compiler probes concurrently. Returns
  ## (indeterminate, message, violations); deterministic output comes from
  ## sorting violations afterward, never from completion order.
  var results = newSeq[(int, string)](jobs.len)
  for i in 0 ..< results.len:
    results[i] = (-999, "")
  let pkgPaths = injectPackagePaths()
  type Running = object
    idx: int
    p: Process
    started: MonoTime
  var running: seq[Running]
  var nextJob = 0
  var timedOut = false
  template launch(jobSlot: int) =
    let job = jobs[jobSlot]
    var args = oracleFlags(treeAbs, nimExe, pkgPaths, job.probeDir)
    args.add "--path:" & parentDir(treeAbs / job.relPath)
    args.add job.driverPath
    let p = startProcess(nimExe, workingDir = treeAbs, args = args,
                         options = {poStdErrToStdOut, poUsePath})
    running.add Running(idx: jobSlot, p: p, started: getMonoTime())
  while nextJob < jobs.len or running.len > 0:
    while running.len < max(1, jobsMax) and nextJob < jobs.len:
      launch(nextJob)
      inc nextJob
    var progressed = false
    var k = running.len - 1
    while k >= 0:
      let code = peekExitCode(running[k].p)
      if code != -1:
        let idx = running[k].idx
        let outp = running[k].p.outputStream.readAll()
        discard waitForExit(running[k].p)
        running[k].p.close()
        results[idx] = (code, outp)
        running.delete(k)
        progressed = true
      elif (getMonoTime() - running[k].started).inMilliseconds > int64(timeoutMs):
        terminate(running[k].p)
        discard waitForExit(running[k].p, 5000)
        running[k].p.close()
        let idx = running[k].idx
        results[idx] = (-2, "timeout")
        running.delete(k)
        progressed = true
        timedOut = true
      dec k
    if not progressed and (nextJob < jobs.len or running.len > 0):
      sleep(5)
  if timedOut:
    return (true, "a compiler probe timed out after " & $timeoutMs & " ms", @[])
  var violations: seq[Violation]
  for i in 0 ..< jobs.len:
    let (code, outp) = results[i]
    let rel = jobs[i].relPath
    if code != 0:
      let first = firstErrorLine(outp)
      violations.add Violation(
        rule: rUnjudgeable,
        file: rel,
        detailKey: "module",
        line: 1,
        detail: "compiler probe failed (exit " & $code & ")" &
                (if first.len > 0: ": " & first.replace(treeAbs, "").replace(jobs[i].probeDir, "<probe>") else: "")
      )
    else:
      let rows = parseOracleOutput(outp, treeAbs)
      violations.add rowsToViolations(rows, treeAbs, groupMap.getOrDefault(rel))
      for name in parseSkipNames(outp):
        let owner = if jobs[i].owners.hasKey(name): jobs[i].owners[name] else: rel
        violations.add Violation(
          rule: rUnjudgeable,
          file: owner,
          detailKey: "symbol:" & name,
          line: 1,
          detail: "compiler cannot type candidate '" & name &
                  "' (e.g. {.error.} poison stub); oracle cannot judge it"
        )
  violations.sortViolations()
  (false, "", violations)

proc planProbes(treeAbs: string; modules: seq[string];
                probeRoot: string): (seq[ProbeJob], Table[string, seq[string]])
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Build the include graph across the scanned modules, exclude fragments
  ## from root probing, and emit one probe per root module with all candidate
  ## names from its include closure.
  var files = initTable[string, string]()
  for rel in modules:
    files[rel] = readFile(treeAbs / rel)
  var included = initTable[string, bool]()
  for rel in modules:
    for inc in directIncludes(treeAbs, files, rel):
      included[inc] = true
  var groupMap = initTable[string, seq[string]]()
  var jobs: seq[ProbeJob]
  var idx = 0
  for rel in modules:
    if rel in included: continue
    let group = includeClosure(treeAbs, files, rel)
    groupMap[rel] = group
    var names: seq[string]
    var owners = initTable[string, string]()
    var seen = initTable[string, bool]()
    for member in group:
      for n in extractProcNames(files.getOrDefault(member)):
        if n notin seen:
          seen[n] = true
          names.add n
          owners[n] = member
    names.sort()
    if names.len == 0:
      continue
    let d = probeRoot / ("p" & $idx)
    createDir(d)
    let targetAbs = treeAbs / rel
    var includeRel = relativePath(targetAbs, d).replace('\\', '/')
    if isAbsolute(includeRel):
      includeRel = targetAbs.replace('\\', '/')
    let probeSrc = buildProbeSource(includeRel, names)
    writeFile(d / "probe.nim", probeSrc)
    writeFile(d / "driver.nim", "import probe\n")
    jobs.add ProbeJob(relPath: rel, probeDir: d, driverPath: d / "driver.nim",
                      owners: owners)
    inc idx
  (jobs, groupMap)

proc loadAnchors(path, expectedCompiler: string): (Table[string, int], string)
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  result[0] = initTable[string, int]()
  if not fileExists(path):
    result[1] = "baseline missing: " & BaselineRelPath
    return
  let node = try: parseJson(readFile(path))
             except JsonParsingError as e:
               result[1] = "baseline is not valid JSON: " & e.msg
               return
  if not node.hasKey("fingerprints") or node["fingerprints"].kind != JArray:
    result[1] = "baseline has no 'fingerprints' array"
    return
  if not node.hasKey("compiler_version") or node["compiler_version"].kind != JString:
    result[1] = "baseline has no 'compiler_version'"
    return
  let baseCompiler = node["compiler_version"].getStr
  if expectedCompiler.len > 0 and baseCompiler != expectedCompiler:
    result[1] = "compiler version mismatch: baseline anchored under " &
                baseCompiler & ", current compiler is " & expectedCompiler
    return
  for entry in node["fingerprints"].elems:
    if entry.kind != JObject or not entry.hasKey("fingerprint") or
       not entry.hasKey("count"):
      result[1] = "baseline anchor lacks 'fingerprint'/'count'"
      return
    let fp = entry["fingerprint"].getStr
    let n = entry["count"].getInt
    if n < 0:
      result[1] = "baseline anchor has a negative count"
      return
    result[0][fp] = result[0].getOrDefault(fp) + n

proc baselineByRule(violations: seq[Violation]): Table[string, int] {.raises: [].} =
  result = initTable[string, int]()
  for r in AllRules:
    result[ruleId(r)] = 0
  for v in violations:
    let key = ruleId(v.rule)
    result[key] = result.getOrDefault(key) + 1

proc ruleBreakdown(violations: seq[Violation]): string {.raises: [].} =
  var counts = baselineByRule(violations)
  var parts: seq[string]
  for r in AllRules:
    parts.add ruleId(r) & "=" & $counts.getOrDefault(ruleId(r))
  parts.join(" ")

proc writeBaseline(path, compilerVersion: string; violations: seq[Violation])
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Canonical, timestamp-free, path-free serialization — byte-identical for
  ## identical inputs (tree, compiler version, policy).
  var anchors = anchorCounts(violations)
  var ordered = toSeq(anchors.keys())
  ordered.sort()
  var anchorsJson = newJArray()
  for fp in ordered:
    var entry = newJObject()
    entry["fingerprint"] = %fp
    entry["count"] = %anchors[fp]
    anchorsJson.add entry
  var byRule = newJObject()
  var counts = baselineByRule(violations)
  for r in AllRules:
    byRule[ruleId(r)] = %counts.getOrDefault(ruleId(r))
  var root = newJObject()
  root["version"] = %BaselineVersion
  root["rule_version"] = %RuleVersion
  root["gate"] = %GateId
  root["scanned_root"] = %ScannedRoot
  root["compiler_version"] = %compilerVersion
  root["total_violations"] = %violations.len
  root["unique_fingerprints"] = %ordered.len
  root["by_rule"] = byRule
  root["fingerprints"] = anchorsJson
  let parent = path.parentDir()
  if parent.len > 0 and not dirExists(parent):
    createDir(parent)
  writeFile(path, pretty(root, indent = 2) & "\n")

proc run(treeAbs, scanRoot, baselinePath, nimExe: string; jobsMax, timeoutMs: int;
         updateBaseline: bool): int
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if nimExe.len == 0:
    warn("[" & GateId & "] INDETERMINATE: no Nim compiler found")
    return 2
  let compilerVersion = readCompilerVersion(nimExe)
  if compilerVersion.len == 0:
    warn("[" & GateId & "] INDETERMINATE: cannot determine compiler version from " & nimExe)
    return 2
  if not dirExists(treeAbs / "src/core"):
    warn("[" & GateId & "] INDETERMINATE: tree has no src/core: " & treeAbs)
    return 2
  let modules = collectModules(treeAbs, scanRoot)
  let probeRoot = getTempDir() / ("axiom_func_first_gate_" & $getCurrentProcessId())
  if dirExists(probeRoot):
    removeDir(probeRoot)
  createDir(probeRoot)
  var violations: seq[Violation]
  var indeterminate = false
  var indetMsg = ""
  try:
    let (jobs, groupMap) = planProbes(treeAbs, modules, probeRoot)
    let (ind, msg, found) = runProbes(treeAbs, nimExe, jobs, groupMap,
                                      jobsMax, timeoutMs)
    indeterminate = ind
    indetMsg = msg
    violations = found
  finally:
    try:
      removeDir(probeRoot)
    except CatchableError:
      discard  # axiom:best-effort(probe scratch cleanup — host temp dir, judgment already complete)
  if indeterminate:
    warn("[" & GateId & "] INDETERMINATE: " & indetMsg)
    return 2

  if updateBaseline:
    writeBaseline(baselinePath, compilerVersion, violations)
    var anchors = anchorCounts(violations)
    log("[" & GateId & "] Baseline updated: " & BaselineRelPath)
    log("[" & GateId & "] Compiler: nim " & compilerVersion)
    log("[" & GateId & "] Modules scanned: " & $modules.len)
    log("[" & GateId & "] Violations anchored: " & $violations.len &
        " (" & $anchors.len & " unique fingerprints)")
    log("[" & GateId & "] By rule: " & ruleBreakdown(violations))
    return 0

  let (anchors, loadError) = loadAnchors(baselinePath, compilerVersion)
  if loadError.len > 0:
    warn("[" & GateId & "] INDETERMINATE: " & loadError)
    warn("[" & GateId & "] Generate it with: func_first_gate --update-baseline")
    return 2

  let regressed = judge(violations, anchors)
  log("[" & GateId & "] Compiler: nim " & compilerVersion)
  log("[" & GateId & "] Modules scanned: " & $modules.len)
  log("[" & GateId & "] Violations found: " & $violations.len & " (" &
      ruleBreakdown(violations) & ")")
  log("[" & GateId & "] Baseline anchors: " & $anchors.len & " fingerprints")

  if regressed.len == 0:
    log("[" & GateId & "] PASS: no new compiler-proven pure proc; debt does not increase.")
    return 0

  log("[" & GateId & "] FAIL: " & $regressed.len & " func-first regression(s).")
  for r in regressed:
    let lines = r.extraLines.mapIt($it).join(", ")
    log("  " & r.file & ":" & lines & ": " & ruleId(r.rule) & " — " & r.detail &
        " (observed " & $r.observed & ", anchored " & $r.anchored & ")")
  return 1

proc main(): int
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  var updateBaseline = false
  var tree = ""
  var nimExe = ""
  var jobsMax = min(4, max(1, countProcessors()))
  var timeoutMs = DefaultTimeoutMs
  let params = commandLineParams()
  var i = 0
  while i < params.len:
    let arg = params[i]
    if arg.startsWith("--tree="):
      tree = arg["--tree=".len .. ^1]
    elif arg.startsWith("--nim="):
      nimExe = arg["--nim=".len .. ^1]
    elif arg.startsWith("--jobs="):
      try: jobsMax = parseInt(arg["--jobs=".len .. ^1])
      except ValueError:
        warn("[" & GateId & "] --jobs requires an integer")
        return 2
    elif arg.startsWith("--timeout="):
      try: timeoutMs = parseInt(arg["--timeout=".len .. ^1])
      except ValueError:
        warn("[" & GateId & "] --timeout requires an integer (ms)")
        return 2
    else:
      case arg
      of "--check": discard
      of "--update-baseline": updateBaseline = true
      of "--tree":
        if i + 1 >= params.len:
          warn("[" & GateId & "] --tree requires a path argument")
          return 2
        inc i
        tree = params[i]
      of "--nim":
        if i + 1 >= params.len:
          warn("[" & GateId & "] --nim requires a path argument")
          return 2
        inc i
        nimExe = params[i]
      of "--jobs":
        if i + 1 >= params.len:
          warn("[" & GateId & "] --jobs requires a number")
          return 2
        inc i
        try: jobsMax = parseInt(params[i])
        except ValueError:
          warn("[" & GateId & "] --jobs requires an integer")
          return 2
      else:
        warn("[" & GateId & "] Unknown argument: " & arg)
        warn("Usage: func_first_gate [--check | --update-baseline] [--tree <path>] [--nim <exe>] [--jobs <n>]")
        return 2
    inc i

  if nimExe.len == 0:
    nimExe = getEnv("AXIOM_NIM")
  if nimExe.len == 0:
    nimExe = "nim"
  var foundNim = ""
  if nimExe.isAbsolute and fileExists(nimExe):
    foundNim = nimExe
  elif '/' notin nimExe and '\\' notin nimExe:
    foundNim = safeFindExe(nimExe)
  elif fileExists(getCurrentDir() / nimExe):
    foundNim = getCurrentDir() / nimExe
  if foundNim.len == 0:
    warn("[" & GateId & "] INDETERMINATE: Nim compiler not found: " & nimExe)
    return 2
  nimExe = foundNim
  if jobsMax < 1:
    warn("[" & GateId & "] --jobs must be >= 1")
    return 2

  let cwd = getCurrentDir()
  let (treeAbs, scanRoot) = resolveScanRoot(tree, cwd)
  if treeAbs.len == 0:
    warn("[" & GateId & "] INDETERMINATE: " & scanRoot)
    return 2
  run(treeAbs, scanRoot, cwd / BaselineRelPath, nimExe, jobsMax, timeoutMs, updateBaseline)

when isMainModule:
  quit(main())

{.pop.}
