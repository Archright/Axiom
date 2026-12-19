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
##   R1 pure_proc_must_be_func   — a `proc` with a body whose symbol the compiler
##                                  proves `hasNoSideEffects == true` must be
##                                  declared `func` (unless it uses an escape
##                                  hatch, which is never laundered into `func`)
##   R2 oracle_unjudgeable       — the module's compiler probe failed to compile,
##                                  or a non-poison candidate could not be
##                                  type-checked, so it could not be judged
##   R3 missing_raises_contract  — a body-bearing routine the compiler proves
##                                  side-effect free can raise (non-empty
##                                  `getRaisesList`) without an explicit
##                                  `{.raises: [...].}` contract
##   R4 no_side_effect_escape    — an unapproved `{.cast(noSideEffect).}` site;
##                                  approval reuses the authoritative
##                                  `core_purity_gate.escapeHatchApproved`
##
## Every module under the scan root is probed, including modules with zero
## `proc` declarations: a probe that only includes the module still checks
## module-level compilation soundness, so a zero-`proc` module cannot hide a
## broken import or failed compile behind the candidate-name list.
##
## Intentional `{.error.}` poison stubs are NOT debt. A skipped candidate whose
## declaration carries `{.error.}` is classified as a negative compilation
## contract, anchored separately in the baseline; the contract is "this symbol
## must stay uncompilable to use". If an anchored poison stub becomes
## compilable (or a new unanchored poison stub appears) the gate fails.
##
## Approval is the baseline, and only the baseline:
## `data/func_first_baseline.json` anchors every pre-existing violation by a
## SHA-256 fingerprint over (rule, tree-relative file, routine name) and its
## observed occurrence count. Line numbers are normalized out, so moving code is
## not a regression; a changed declaration line is not identity churn either.
## The baseline also records the compiler version, `source_head` and a
## `tree_digest` over every scanned module, binding the anchor to the measured
## tree; `rule_version` / `scanned_root` / `version` mismatches are
## INDETERMINATE (exit 2).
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
## baseline is read from cwd by default (or from a separate `--baseline <path>`
## for an explicit base checkout). NOTE: probing a tree invokes the Nim
## compiler on that tree's sources, which runs their compile-time code; this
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
##   bin/func_first_gate --baseline <path>   # read the anchor from another checkout
##   bin/func_first_gate --update-baseline   # re-anchor current violations
##   bin/func_first_gate --nim /path/to/nim --jobs 4

import core/trusted/layer_declaration
axiomLayer "tools"
{.push raises: [CatchableError].}

import core/trusted/axiom_pragmas ## axiomEffect / tags pragmas
import std/[algorithm, json, monotimes, os, osproc, sequtils, sets, streams,
            strutils, tables, times]
import checksums/sha2
from ci/core_purity_gate import stripCode, escapeHatchApproved

const
  DefaultScannedRoots* = ["src"]
  BaselineRelPath* = "data/func_first_baseline.json"
  UnjudgeableAllowlistRelPath* = "data/func_first_unjudgeable_allowlist.json"
  UnjudgeableAllowlistSchema* = "axiom.func-first-unjudgeable-allowlist.v1"
  BaselineVersion* = 3
  RuleVersion* = 2
  GateId* = "func_first"
  OraclePrefix* = "AXIOM_FUNC_FIRST\t"
  SkipPrefix* = "AXIOM_FUNC_FIRST_SKIP\t"
  CastPattern* = "cast(noSideEffect)"
  DefaultTimeoutMs* = 180_000
  NimPackages* = ["checksums", "ed25519", "fusion", "malebolgia", "nimcrypto"]

type
  Rule* = enum
    rPureProc, rUnjudgeable, rRaisesContract, rEscapeHatch, rNegativeContract

  Violation* = object
    rule*: Rule
    file*: string       ## tree-relative, forward slashes
    detailKey*: string  ## proc name for R1/R3, "module" for R2, cast pattern for R4
    line*: int
    detail*: string     ## human-readable, never part of identity

  NegativeContract* = object
    fingerprint*: string
    file*: string       ## tree-relative, forward slashes
    name*: string       ## poison-stub symbol name
    line*: int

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
    raises*: string        ## comma-separated compiler `getRaisesList` names
    raisesPragma*: string  ## "none" | "empty" | "nonempty"
    nseCast*: bool         ## body contains `{.cast(noSideEffect).}`

  ProbeJob* = object
    relPath*: string      ## tree-relative module path
    probeDir*: string
    driverPath*: string
    owners*: Table[string, string]     ## candidate name -> declaring file
    errorStubs*: Table[string, string] ## poison-stub name -> declaring file
    candidateCount*: int

  CoverageMetric* = object
    enumerated*: int
    judged*: int
    poisonContracts*: int
    unjudged*: int
    coveragePermille*: int

  ProbeResult* = object
    indeterminate*: bool
    message*: string
    violations*: seq[Violation]
    negativeContracts*: seq[NegativeContract]
    coverage*: CoverageMetric

  BaselineData* = object
    anchors*: Table[string, int]
    negativeAnchors*: Table[string, int]
    error*: string
    sourceHead*: string
    treeDigest*: string
    compilerVersion*: string
    scannedRoots*: seq[string]
    coverage*: CoverageMetric

const AllRules: array[4, Rule] = [rPureProc, rUnjudgeable, rRaisesContract, rEscapeHatch]

func ruleId*(r: Rule): string {.raises: [].} =
  case r
  of rPureProc: "pure_proc_must_be_func"
  of rUnjudgeable: "oracle_unjudgeable"
  of rRaisesContract: "missing_raises_contract"
  of rEscapeHatch: "no_side_effect_escape"
  of rNegativeContract: "negative_contract_changed"

func finalizeCoverage*(c: CoverageMetric): CoverageMetric {.raises: [].} =
  ## Coverage denominator is every enumerated declaration. `judged` counts
  ## declarations the compiler actually audited; poison stubs are intentionally
  ## refused (negative contracts), everything else is unjudged debt.
  result = c
  result.coveragePermille =
    if result.enumerated <= 0: 1000
    else: (result.judged * 1000) div result.enumerated

func coverageConsistent*(c: CoverageMetric): bool {.raises: [].} =
  c.enumerated >= 0 and c.judged >= 0 and c.poisonContracts >= 0 and
    c.unjudged >= 0 and c.judged + c.poisonContracts + c.unjudged == c.enumerated and
    c.coveragePermille == (if c.enumerated == 0: 1000
                           else: (c.judged * 1000) div c.enumerated)

func judgeCoverage*(observed, anchored: CoverageMetric): string {.raises: [].} =
  ## Unjudged declarations are debt: an observed increase is a regression even
  ## when the module-level R2 fingerprint is unchanged (for example an already
  ## broken root gaining new candidate declarations).
  if observed.unjudged > anchored.unjudged:
    return "declaration coverage regressed: unjudged " & $observed.unjudged &
           " > anchored " & $anchored.unjudged &
           " (judged " & $observed.judged & "/" & $observed.enumerated &
           ", anchored " & $anchored.judged & "/" & $anchored.enumerated & ")"
  ""

func normalizeScanRoots*(roots: seq[string]): seq[string] {.raises: [].} =
  ## Canonical declared-root list recorded in the baseline. Rejects absolute
  ## paths and parent traversal; empty input falls back to the default root.
  var seen = initTable[string, bool]()
  for raw in roots:
    var r = raw.replace('\\', '/').strip()
    while r.startsWith("./"):
      r = r[2 .. ^1]
    r = r.strip(leading = false, trailing = true, chars = {'/'})
    if r.len == 0 or r.startsWith("/") or ':' in r:
      continue
    var bad = false
    for part in r.split('/'):
      if part.len == 0 or part == "." or part == "..":
        bad = true
        break
    if bad or r in seen:
      continue
    seen[r] = true
    result.add r
  if result.len == 0:
    for r in DefaultScannedRoots:
      result.add r
  result.sort()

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

func unapprovedUnjudgeable*(violations: seq[Violation];
                            existingAnchors: Table[string, int];
                            approved: HashSet[string]): seq[string] {.raises: [].} =
  ## Pure policy for `--update-baseline`: R2 fingerprints already anchored at
  ## the same or higher count may be re-anchored, and explicitly allowlisted
  ## fingerprints are accepted; every other R2 item is refused.
  var counts = initTable[string, int]()
  var byFp = initTable[string, Violation]()
  for v in violations:
    if v.rule == rUnjudgeable:
      let fp = fingerprint(v)
      byFp[fp] = v
      counts[fp] = counts.getOrDefault(fp) + 1
  for fp, v in byFp:
    let anchored = existingAnchors.getOrDefault(fp)
    let observed = counts.getOrDefault(fp)
    if observed > anchored and fp notin approved:
      result.add ruleId(v.rule) & " " & v.file & " key=" & v.detailKey &
                 " (observed " & $observed & ", anchored " & $anchored & ")"
  result.sort()

func negativeFingerprint*(file, name: string): string {.raises: [].} =
  ## Identity of an intentional `{.error.}` poison stub. This is a contract,
  ## not debt: it is anchored separately from violation fingerprints.
  var hasher = initSha_256()
  hasher.update("negative_compilation_contract::" & normalizeRel(file) & "::" & name)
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

func judgeNegativeContracts*(observed, anchors: Table[string, int];
                             observedInfo: Table[string, NegativeContract]):
                            seq[Regressed] {.raises: [].} =
  ## Negative compilation contracts are exact, not a debt ratchet: an anchored
  ## `{.error.}` stub that stops failing to compile weakens a safety contract,
  ## and an unanchored new poison stub must be anchored explicitly.
  var keys = initTable[string, bool]()
  for k in observed.keys(): keys[k] = true
  for k in anchors.keys(): keys[k] = true
  var ordered: seq[string]
  for k in keys.keys(): ordered.add k
  ordered.sort()
  for fp in ordered:
    let obs = observed.getOrDefault(fp)
    let anc = anchors.getOrDefault(fp)
    if obs == anc: continue
    var file = "negative_contracts"
    var detail = "negative compilation contract count changed"
    let info = observedInfo.getOrDefault(fp)
    if info.file.len > 0:
      file = info.file
      detail = "poison stub '" & info.name & "' contract changed"
    result.add Regressed(fingerprint: fp, rule: rNegativeContract, file: file,
                         detail: detail, observed: obs, anchored: anc)
  result.sort(proc (a, b: Regressed): int {.raises: [].} =
    result = cmp(a.file, b.file)
    if result == 0: result = cmp(ruleId(a.rule), ruleId(b.rule))
    if result == 0: result = cmp(a.fingerprint, b.fingerprint))

func negativeCounts*(contracts: seq[NegativeContract]): Table[string, int] {.raises: [].} =
  result = initTable[string, int]()
  for c in contracts:
    result[c.fingerprint] = result.getOrDefault(c.fingerprint) + 1

# ── Probe source generation (pure string building) ───────────────────────────

func declName*(line: string; keyword: string): string {.raises: [].} =
  ## Extract the declared routine name when `line` starts with `keyword`
  ## (after indentation). Identifier names and backtick operators are accepted.
  var i = 0
  while i < line.len and line[i] in {' ', '\t'}: inc i
  if i + keyword.len > line.len or line[i ..< i + keyword.len] != keyword:
    return ""
  let after = i + keyword.len
  if after >= line.len or line[after] notin {' ', '\t', '`'}:
    return ""
  var j = after
  while j < line.len and line[j] in {' ', '\t'}: inc j
  if j >= line.len: return ""
  if line[j] == '`':
    inc j
    let start = j
    while j < line.len and line[j] != '`': inc j
    if j >= line.len or j == start: return ""
    return line[start ..< j]
  if not (line[j].isAlphaAscii or line[j] == '_'): return ""
  let start = j
  while j < line.len and (line[j].isAlphaNumeric or line[j] == '_'): inc j
  line[start ..< j]

func extractProcNames*(source: string): seq[string] {.raises: [].} =
  ## Enumerate candidate `proc` declaration names from source text. This is
  ## only a name list for the compiler probe — never a purity judgment. Both
  ## identifier names and operator names in backticks are recognized.
  var seen = initTable[string, bool]()
  for line in source.splitLines():
    let name = declName(line, "proc")
    if name.len > 0 and name notin seen:
      seen[name] = true
      result.add name
  result.sort()

func extractRoutineNames*(source: string): seq[string] {.raises: [].} =
  ## Candidate `proc` and `func` names for the compiler probe. `func` rows are
  ## needed for the raises-contract rule (R3); R1 still applies only to
  ## `nskProc` rows. Text is only an enumeration; the compiler judges effects.
  var seen = initTable[string, bool]()
  for line in source.splitLines():
    for kw in ["proc", "func"]:
      let name = declName(line, kw)
      if name.len > 0 and name notin seen:
        seen[name] = true
        result.add name
  result.sort()

func extractErrorStubNames*(source: string): seq[string] {.raises: [].} =
  ## Names of `proc`/`func` declarations whose signature carries an `{.error.}`
  ## pragma before the body. This is only used to classify a compiler skip as
  ## an intentional poison stub (negative compilation contract) rather than
  ## generic unjudgeable debt; purity is still decided by the compiler.
  var seen = initTable[string, bool]()
  let lines = source.splitLines()
  for i in 0 ..< lines.len:
    let name =
      if declName(lines[i], "proc").len > 0: declName(lines[i], "proc")
      else: declName(lines[i], "func")
    if name.len == 0 or name in seen: continue
    var sig = lines[i].strip()
    proc hasTopLevelEq(s: string): bool {.raises: [].} =
      var inBacktick = false
      for ch in s:
        if ch == '`': inBacktick = not inBacktick
        elif ch == '=' and not inBacktick: return true
      false
    var j = i + 1
    while not hasTopLevelEq(sig) and j < min(lines.len, i + 8):
      let nxt = lines[j].strip()
      if nxt.startsWith("proc ") or nxt.startsWith("proc`") or
         nxt.startsWith("func ") or nxt.startsWith("func`") or
         nxt.startsWith("type ") or nxt.startsWith("const ") or
         nxt.startsWith("var ") or nxt.startsWith("template ") or
         nxt.startsWith("macro "):
        break
      sig.add " " & nxt
      inc j
    let compact = sig.replace(" ", "").replace("\t", "").replace("\r", "").replace("\n", "")
    if "{.error" in compact:
      seen[name] = true
      result.add name
  result.sort()

func findUnapprovedCasts*(relPath, source: string): seq[Violation] {.raises: [].} =
  ## R4: unapproved `{.cast(noSideEffect).}` sites. Structural approval is the
  ## same authority as `tools/ci/core_purity_gate.nim` (SEE annotation on the
  ## immediately preceding line AND minimal enclosing `func` carrying
  ## `{.noSideEffect`), reused rather than re-implemented.
  let lines = source.splitLines()
  for i, line in lines:
    if CastPattern in stripCode(line) and not escapeHatchApproved(lines, i):
      result.add Violation(
        rule: rEscapeHatch,
        file: normalizeRel(relPath),
        detailKey: CastPattern,
        line: i + 1,
        detail: "unapproved cast(noSideEffect): missing ## [SEE: annotation or enclosing func {.noSideEffect.}"
      )

func parseProbeLine*(line: string): (bool, OracleRow) {.raises: [].} =
  ## Parse one ORACLE row: prefix already matched by caller. Returns (ok, row).
  ## Fields: name, symKind, noSE, hasBody, defFile, defLine, raises,
  ## raisesPragma, nseCast.
  if not line.startsWith(OraclePrefix):
    return (false, OracleRow())
  let parts = line[OraclePrefix.len .. ^1].split('\t')
  if parts.len < 9:
    return (false, OracleRow())
  var row = OracleRow(name: parts[0], symKind: parts[1], noSE: parts[2] == "true",
                      hasBody: parts[3] == "true", defFile: parts[4], defLine: 0,
                      raises: parts[6], raisesPragma: parts[7], nseCast: parts[8] == "true")
  try:
    row.defLine = parseInt(parts[5])
  except ValueError:
    row.defLine = 0
  (true, row)

func rowsToViolations*(rows: seq[OracleRow]; tree: string;
                       group: seq[string]): seq[Violation] {.raises: [].} =
  ## Compiler-authority classification. R1: a `proc` with a body whose symbol
  ## the compiler proves `hasNoSideEffects` must be `func`. Rows carrying an
  ## explicit noSideEffect cast are excluded from R1 so conversion cannot
  ## launder an escape hatch (R4 judges the cast site separately). R3: any
  ## body-bearing routine the compiler proves side-effect free whose inferred
  ## `getRaisesList` is non-empty must carry an explicit `raises` pragma.
  ## Attribution is by definition file, so included fragments count for the
  ## fragment file.
  var groupSet = initTable[string, bool]()
  for g in group:
    groupSet[normalizeRel(g)] = true
  for row in rows:
    let defRel = foldPath(tree, row.defFile)
    if defRel.len == 0 or defRel notin groupSet:
      continue
    if (row.symKind != "nskProc" and row.symKind != "nskFunc") or
       not row.hasBody or not row.noSE:
      continue
    if row.nseCast:
      continue
    if row.symKind == "nskProc":
      result.add Violation(
        rule: rPureProc,
        file: defRel,
        detailKey: row.name,
        line: row.defLine,
        detail: "compiler proves proc '" & row.name & "' has no side effects; declare it func"
      )
    if row.raises.len > 0 and row.raisesPragma == "none":
      result.add Violation(
        rule: rRaisesContract,
        file: defRel,
        detailKey: row.name,
        line: row.defLine,
        detail: "compiler proves '" & row.name & "' side-effect free but it can raise [" &
                row.raises & "] without an explicit raises contract"
      )

func parseOracleOutput*(output: string; tree: string): seq[OracleRow] {.raises: [].} =
  discard tree
  for line in output.splitLines():
    if line.startsWith(OraclePrefix):
      let (ok, row) = parseProbeLine(line)
      if ok:
        result.add row

func validateProbeOutput*(output: string; expectedNames: seq[string]): string {.raises: [].} =
  ## Fail-closed validation of one probe's captured stdout. Candidate
  ## compile-time code executes inside the same compiler process and can echo
  ## arbitrary text, so every oracle-prefixed line must be attributable to an
  ## expected candidate: no unknown symbols, no malformed rows, and no
  ## candidate that is both judged and skipped.
  var expected = initTable[string, bool]()
  for name in expectedNames:
    expected[name] = true
  var rowNames = initTable[string, bool]()
  var skipNames = initTable[string, bool]()
  for line in output.splitLines():
    if line.startsWith(OraclePrefix):
      let (ok, row) = parseProbeLine(line)
      if not ok:
        return "malformed oracle row"
      if row.name.len == 0 or row.name notin expected:
        return "oracle row for unexpected symbol '" & row.name & "'"
      if row.symKind notin ["nskProc", "nskFunc"]:
        return "oracle row for '" & row.name & "' has unexpected symKind '" & row.symKind & "'"
      rowNames[row.name] = true
    elif line.startsWith(SkipPrefix):
      let name = line[SkipPrefix.len .. ^1].strip().strip(chars = {'`'})
      if name.len == 0:
        return "malformed oracle skip row"
      if name notin expected:
        return "oracle skip for unexpected symbol '" & name & "'"
      skipNames[name] = true
  for name in rowNames.keys():
    if name in skipNames:
      return "candidate '" & name & "' was both judged and skipped"
  ""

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
           "proc nseCastIn(n: NimNode): bool =\n" &
           "  if n.kind == nnkPragma:\n" &
           "    for c in n:\n" &
           "      if c.kind == nnkCast and c.len >= 2 and c[1].kind in {nnkIdent, nnkSym} and c[1].repr == \"noSideEffect\":\n" &
           "        return true\n" &
           "  for c in n:\n" &
           "    if nseCastIn(c): return true\n" &
           "  false\n\n" &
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
           "      var raisesStr = \"\"\n" &
           "      var raisesPragma = \"none\"\n" &
           "      var nseCast = false\n" &
           "      try:\n" &
           "        let rl = getRaisesList(s)\n" &
           "        if rl.kind in {nnkBracket, nnkTupleConstr}:\n" &
           "          var parts = \"\"\n" &
           "          for c in rl:\n" &
           "            if parts.len > 0: parts.add \",\"\n" &
           "            parts.add c.repr\n" &
           "          raisesStr = parts\n" &
           "        else:\n" &
           "          raisesStr = rl.repr\n" &
           "        let impl = s.getImpl\n" &
           "        if impl.kind in {nnkProcDef, nnkFuncDef}:\n" &
           "          let li = impl.lineInfoObj\n" &
           "          fname = li.filename\n" &
           "          fline = li.line\n" &
           "          hasBody = impl.len > 6 and impl[6].kind != nnkEmpty\n" &
           "          if impl.len > 4 and impl[4].kind == nnkPragma:\n" &
           "            for p in impl[4]:\n" &
           "              if p.kind == nnkExprColonExpr and p.len >= 2 and p[0].kind in {nnkIdent, nnkSym} and p[0].repr == \"raises\":\n" &
           "                if p[1].kind == nnkBracket and p[1].len == 0:\n" &
           "                  raisesPragma = \"empty\"\n" &
           "                else:\n" &
           "                  raisesPragma = \"nonempty\"\n" &
           "          if impl.len > 6:\n" &
           "            nseCast = nseCastIn(impl[6])\n" &
           "      except CatchableError:\n" &
           "        discard\n" &
           "      let raisesSafe = raisesStr.replace(\"\\t\", \" \").replace(\"\\n\", \" \").replace(\"\\r\", \" \")\n" &
           "      echo \"AXIOM_FUNC_FIRST\\t\", s.repr, \"\\t\", s.symKind, \"\\t\", " &
           "hasNoSideEffects(s), \"\\t\", hasBody, \"\\t\", fname, \"\\t\", fline, \"\\t\", " &
           "raisesSafe, \"\\t\", raisesPragma, \"\\t\", nseCast\n" &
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

proc resolveScanRoots*(tree, cwd: string; roots: seq[string]): (string, seq[string], string) {.raises: [IOError, OSError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Returns (treeAbs, canonicalRoots, "") on success, or ("", @[], reason).
  ## Every declared root must exist; a missing root makes the scan universe
  ## open, so the gate is indeterminate instead of silently shrinking scope.
  let base = if tree.len > 0: tree else: cwd
  if base.len == 0:
    return ("", @[], "no scan tree given and cwd is empty")
  let baseAbs = if isAbsolute(base): normalizedPath(base)
               else: normalizedPath(getCurrentDir() / base)
  if not dirExists(baseAbs):
    return ("", @[], "scan tree does not exist or is not a directory: " & base)
  let canonical = normalizeScanRoots(roots)
  for root in canonical:
    let absRoot = normalizedPath(baseAbs / root)
    if not dirExists(absRoot):
      return ("", @[], "scan universe is not closed - no declared root '" &
                       root & "' under: " & base)
  (baseAbs, canonical, "")

proc collectModules(treeAbs: string; scanRoots: seq[string]): seq[string] {.raises: [OSError, IOError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Tree-relative paths of every module under every declared root, deduplicated
  ## and lexicographically sorted so filesystem iteration order can never reach
  ## the output.
  let treeNorm = treeAbs.replace('\\', '/').strip(leading = false, trailing = true, chars = {'/'})
  var seen = initTable[string, bool]()
  for root in scanRoots:
    let scanRoot = normalizedPath(treeAbs / root)
    for path in walkDirRec(scanRoot):
      if path.endsWith(".nim"):
        let p = path.replace('\\', '/')
        let rel = normalizeRel(if p.startsWith(treeNorm & "/"): p[(treeNorm.len + 1) .. ^1] else: p)
        if rel notin seen:
          seen[rel] = true
          result.add rel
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

proc parseCompilerVersion(output: string): string {.raises: [].} =
  for line in output.splitLines():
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

proc compilerVersionOf(nimExe: string): string
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let cmd = quoteShellCommand(@[nimExe, "--version"])
  let res = execCmdEx(cmd)
  parseCompilerVersion(res.output)

proc findNimToolchainRootUncached(nimExe: string): string {.raises: [CatchableError].} =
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
  # CI's `nim` on PATH can be the choosenim shim under ~/.nimble/bin, whose
  # parent tree has no compiler/*.nim. Fall back to the installed toolchains
  # whose directory name matches the exact compiler version reported by the
  # binary (never pick a different installed version such as nim-2.4.4).
  let version = compilerVersionOf(resolved)
  let home = if getEnv("HOME").len > 0: getEnv("HOME") else: getHomeDir()
  for base in [home / ".choosenim" / "toolchains", home / ".nimble" / "toolchains"]:
    try:
      if dirExists(base):
        var dirs: seq[string]
        for kind, path in walkDir(base):
          if kind != pcDir or not fileExists(path / "compiler" / "ast.nim"):
            continue
          let name = extractFilename(path)
          if version.len > 0 and
             name != "nim-" & version and not name.startsWith("nim-" & version & "-"):
            continue
          dirs.add path
        dirs.sort()
        if dirs.len > 0:
          return dirs[^1]
    except CatchableError:
      discard  # axiom:best-effort(toolchain fallback — report empty root if none found)
  ""

var nimToolchainCacheKey = ""
var nimToolchainCacheRoot = ""

proc findNimToolchainRoot(nimExe: string): string {.raises: [CatchableError].} =
  if nimExe == nimToolchainCacheKey:
    return nimToolchainCacheRoot
  let root = findNimToolchainRootUncached(nimExe)
  nimToolchainCacheKey = nimExe
  nimToolchainCacheRoot = root
  root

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
    "--skipParentCfg", "--skipProjCfg", "--skipUserCfg", "--styleCheck:off", "--errorMax:20",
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
  compilerVersionOf(nimExe)

proc runProbes*(treeAbs, nimExe: string; jobs: seq[ProbeJob];
                groupMap: Table[string, seq[string]];
                jobsMax: int; timeoutMs: int): ProbeResult
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Run up to jobsMax compiler probes concurrently. Deterministic output comes
  ## from sorting afterward, never from completion order.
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
  var timedOutRel = ""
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
        if not timedOut:
          timedOutRel = jobs[idx].relPath
        timedOut = true
      dec k
    if not progressed and (nextJob < jobs.len or running.len > 0):
      sleep(5)
  if timedOut:
    return ProbeResult(indeterminate: true,
                       message: "compiler probe timed out after " & $timeoutMs &
                                " ms: " & timedOutRel)
  var violations: seq[Violation]
  var negativeContracts: seq[NegativeContract]
  var coverage = CoverageMetric()
  for i in 0 ..< jobs.len:
    let (code, outp) = results[i]
    let rel = jobs[i].relPath
    coverage.enumerated += jobs[i].candidateCount
    if code != 0:
      coverage.unjudged += jobs[i].candidateCount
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
      let validation = validateProbeOutput(outp, toSeq(jobs[i].owners.keys()))
      if validation.len > 0:
        return ProbeResult(indeterminate: true,
                           message: "probe output integrity failure in " & rel & ": " &
                                    validation)
      let rows = parseOracleOutput(outp, treeAbs)
      var judgedNames = initHashSet[string]()
      for row in rows:
        judgedNames.incl row.name
      coverage.judged += judgedNames.len
      var skippedCount = 0
      for name in parseSkipNames(outp):
        inc skippedCount
        if jobs[i].errorStubs.hasKey(name):
          inc coverage.poisonContracts
          let stubFile = jobs[i].errorStubs[name]
          negativeContracts.add NegativeContract(
            fingerprint: negativeFingerprint(stubFile, name),
            file: stubFile, name: name, line: 1
          )
        else:
          inc coverage.unjudged
          let owner = if jobs[i].owners.hasKey(name): jobs[i].owners[name] else: rel
          violations.add Violation(
            rule: rUnjudgeable,
            file: owner,
            detailKey: "symbol:" & name,
            line: 1,
            detail: "compiler cannot type candidate '" & name &
                    "' (not an {.error.} poison stub); oracle cannot judge it"
          )
      # Candidates enumerated from source but absent from both oracle rows and
      # skip rows (for example declarations inside an inactive `when` branch)
      # are still unjudged coverage gaps; never silently count them as covered.
      if judgedNames.len + skippedCount < jobs[i].candidateCount:
        coverage.unjudged += jobs[i].candidateCount - judgedNames.len - skippedCount
      violations.add rowsToViolations(rows, treeAbs, groupMap.getOrDefault(rel))
  violations.sortViolations()
  negativeContracts.sort(proc (a, b: NegativeContract): int {.raises: [].} =
    result = cmp(a.file, b.file)
    if result == 0: result = cmp(a.name, b.name)
    if result == 0: result = cmp(a.fingerprint, b.fingerprint))
  ProbeResult(indeterminate: false, violations: violations,
              negativeContracts: negativeContracts,
              coverage: finalizeCoverage(coverage))

proc planProbes*(treeAbs: string; modules: seq[string]; probeRoot: string):
                (seq[ProbeJob], Table[string, seq[string]])
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Build the include graph across the scanned modules, exclude fragments from
  ## root probing, and emit one probe per root module — including roots whose
  ## include closure has zero candidate `proc` names, so module-level compile
  ## soundness is still checked. `include` fragments are audited inside their
  ## including module's probe.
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
    var errorStubs = initTable[string, string]()
    var seen = initTable[string, bool]()
    for member in group:
      let src = files.getOrDefault(member)
      for n in extractErrorStubNames(src):
        if n notin errorStubs:
          errorStubs[n] = member
      for n in extractRoutineNames(src):
        if n notin seen:
          seen[n] = true
          names.add n
          owners[n] = member
    names.sort()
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
                      owners: owners, errorStubs: errorStubs,
                      candidateCount: names.len)
    inc idx
  (jobs, groupMap)

func computeTreeDigestFromSources*(modules: seq[string];
                                   sources: Table[string, string]): string {.raises: [].} =
  ## Deterministic content digest over the exact scanned module set (path +
  ## content, sorted) from a pre-probe source snapshot.
  var hasher = initSha_256()
  hasher.update($modules.len & "\n")
  for rel in modules:
    hasher.update(normalizeRel(rel) & "\n")
    let content = sources.getOrDefault(rel)
    hasher.update($content.len & "\n")
    hasher.update(content)
  $hasher.digest()

proc readModuleSources*(treeAbs: string; modules: seq[string]): Table[string, string]
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  result = initTable[string, string]()
  for rel in modules:
    result[rel] = readFile(treeAbs / rel)

proc computeTreeDigest*(treeAbs: string; modules: seq[string]): string
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Deterministic content digest over the exact scanned module set (path +
  ## content, sorted). Binds a baseline to what was actually measured.
  computeTreeDigestFromSources(modules, readModuleSources(treeAbs, modules))

func sha256Hex(data: string): string {.raises: [].} =
  var hasher = initSha_256()
  hasher.update(data)
  $hasher.digest()

proc sourceHead(treeAbs: string): string
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Best-effort git HEAD of the measured tree; empty when the tree is not a
  ## git checkout (e.g. unit-test temp fixtures).
  try:
    let cmd = quoteShellCommand(@["git", "-C", treeAbs, "rev-parse", "HEAD"])
    let res = execCmdEx(cmd)
    if res.exitCode == 0:
      return res.output.strip()
  except CatchableError:
    discard  # axiom:best-effort(source HEAD is provenance, not judgment)
  ""

proc loadUnjudgeableAllowlist*(path: string): tuple[approved: HashSet[string], error: string]
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Explicit approvals for `oracle_unjudgeable` fingerprints. Baseline updates
  ## may only anchor R2 debt that was already anchored or that appears here with
  ## a verified identity and a non-empty reason. Missing file = no approvals.
  result.approved = initHashSet[string]()
  if not fileExists(path):
    return
  let node = try: parseJson(readFile(path))
             except JsonParsingError as e:
               result.error = "unjudgeable allowlist is not valid JSON: " & e.msg
               return
  if node.kind != JObject:
    result.error = "unjudgeable allowlist root is not a JSON object"
    return
  if not node.hasKey("schema") or node["schema"].kind != JString or
     node["schema"].getStr != UnjudgeableAllowlistSchema:
    result.error = "unjudgeable allowlist schema mismatch: expected " &
                   UnjudgeableAllowlistSchema
    return
  if not node.hasKey("entries") or node["entries"].kind != JArray:
    result.error = "unjudgeable allowlist has no 'entries' array"
    return
  for entry in node["entries"].elems:
    if entry.kind != JObject or not entry.hasKey("fingerprint") or
       not entry.hasKey("file") or not entry.hasKey("detail_key") or
       not entry.hasKey("reason"):
      result.error = "unjudgeable allowlist entry lacks required fields"
      return
    for field in ["fingerprint", "file", "detail_key", "reason"]:
      if entry[field].kind != JString:
        result.error = "unjudgeable allowlist entry field '" & field & "' is not a string"
        return
    let fp = entry["fingerprint"].getStr
    let file = normalizeRel(entry["file"].getStr)
    let detailKey = entry["detail_key"].getStr
    let reason = entry["reason"].getStr.strip()
    if reason.len == 0:
      result.error = "unjudgeable allowlist entry has an empty reason: " & fp
      return
    let expectedFp = fingerprint(Violation(rule: rUnjudgeable, file: file,
                                           detailKey: detailKey))
    if fp != expectedFp:
      result.error = "unjudgeable allowlist fingerprint does not match its file/detail_key: " & fp
      return
    if fp in result.approved:
      result.error = "unjudgeable allowlist contains duplicate fingerprint: " & fp
      return
    result.approved.incl fp

proc loadAnchors*(path, expectedCompiler: string;
                  expectedRoots: seq[string] = @[]): BaselineData
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  result.anchors = initTable[string, int]()
  result.negativeAnchors = initTable[string, int]()
  let canonicalRoots = normalizeScanRoots(expectedRoots)
  if not fileExists(path):
    result.error = "baseline missing: " & BaselineRelPath
    return
  let node = try: parseJson(readFile(path))
             except JsonParsingError as e:
               result.error = "baseline is not valid JSON: " & e.msg
               return
  if node.kind != JObject:
    result.error = "baseline root is not a JSON object"
    return
  if not node.hasKey("version") or node["version"].kind != JInt or
     node["version"].getInt != BaselineVersion:
    result.error = "baseline version mismatch: expected " & $BaselineVersion
    return
  if not node.hasKey("rule_version") or node["rule_version"].kind != JInt or
     node["rule_version"].getInt != RuleVersion:
    result.error = "baseline rule_version mismatch: expected " & $RuleVersion
    return
  if not node.hasKey("gate") or node["gate"].kind != JString or
     node["gate"].getStr != GateId:
    result.error = "baseline gate mismatch: expected " & GateId
    return
  if not node.hasKey("scanned_roots") or node["scanned_roots"].kind != JArray or
     node["scanned_roots"].elems.len == 0:
    result.error = "baseline has no non-empty 'scanned_roots' array"
    return
  var declaredRoots: seq[string]
  for entry in node["scanned_roots"].elems:
    if entry.kind != JString:
      result.error = "baseline scanned_roots contains a non-string entry"
      return
    declaredRoots.add entry.getStr
  if declaredRoots != canonicalRoots:
    result.error = "baseline scanned_roots mismatch: expected [" &
                   canonicalRoots.join(", ") & "]"
    return
  result.scannedRoots = declaredRoots
  for field in ["compiler_version", "source_head", "tree_digest"]:
    if not node.hasKey(field) or node[field].kind != JString:
      result.error = "baseline has no string '" & field & "'"
      return
  for field in ["modules_scanned", "roots_probed", "total_violations", "unique_fingerprints"]:
    if not node.hasKey(field) or node[field].kind != JInt:
      result.error = "baseline has no integer '" & field & "'"
      return
  if not node.hasKey("declaration_coverage") or
     node["declaration_coverage"].kind != JObject:
    result.error = "baseline has no 'declaration_coverage' object"
    return
  var covNode = node["declaration_coverage"]
  for field in ["enumerated", "judged", "poison_contracts", "unjudged", "coverage_permille"]:
    if not covNode.hasKey(field) or covNode[field].kind != JInt:
      result.error = "baseline declaration_coverage has no integer '" & field & "'"
      return
  let cov = CoverageMetric(
    enumerated: covNode["enumerated"].getInt,
    judged: covNode["judged"].getInt,
    poisonContracts: covNode["poison_contracts"].getInt,
    unjudged: covNode["unjudged"].getInt,
    coveragePermille: covNode["coverage_permille"].getInt)
  if not coverageConsistent(cov):
    result.error = "baseline declaration_coverage is inconsistent"
    return
  result.coverage = cov
  if not node.hasKey("fingerprints") or node["fingerprints"].kind != JArray:
    result.error = "baseline has no 'fingerprints' array"
    return
  if not node.hasKey("negative_contracts") or node["negative_contracts"].kind != JArray:
    result.error = "baseline has no 'negative_contracts' array"
    return
  let baseCompiler = node["compiler_version"].getStr
  result.compilerVersion = baseCompiler
  result.sourceHead = node["source_head"].getStr
  result.treeDigest = node["tree_digest"].getStr
  if expectedCompiler.len > 0 and baseCompiler != expectedCompiler:
    result.error = "compiler version mismatch: baseline anchored under " &
                   baseCompiler & ", current compiler is " & expectedCompiler
    return
  var total = 0
  for entry in node["fingerprints"].elems:
    if entry.kind != JObject or not entry.hasKey("fingerprint") or
       not entry.hasKey("count"):
      result.error = "baseline anchor lacks 'fingerprint'/'count'"
      return
    let fp = entry["fingerprint"].getStr
    let n = entry["count"].getInt
    if n < 0:
      result.error = "baseline anchor has a negative count"
      return
    result.anchors[fp] = result.anchors.getOrDefault(fp) + n
    total += n
  if total != node["total_violations"].getInt:
    result.error = "baseline total_violations inconsistent with anchor counts"
    return
  if node["fingerprints"].elems.len != node["unique_fingerprints"].getInt:
    result.error = "baseline unique_fingerprints inconsistent with fingerprints array"
    return
  if not node.hasKey("by_rule") or node["by_rule"].kind != JObject:
    result.error = "baseline has no 'by_rule' object"
    return
  var byRuleSum = 0
  for r in AllRules:
    let key = ruleId(r)
    if not node["by_rule"].hasKey(key) or node["by_rule"][key].kind != JInt or
       node["by_rule"][key].getInt < 0:
      result.error = "baseline by_rule missing/non-integer for " & key
      return
    byRuleSum += node["by_rule"][key].getInt
  if byRuleSum != total:
    result.error = "baseline by_rule sum inconsistent with total_violations"
    return
  var negTotal = 0
  for entry in node["negative_contracts"].elems:
    if entry.kind != JObject or not entry.hasKey("fingerprint") or
       not entry.hasKey("count"):
      result.error = "baseline negative_contract lacks 'fingerprint'/'count'"
      return
    let fp = entry["fingerprint"].getStr
    let n = entry["count"].getInt
    if n < 0:
      result.error = "baseline negative_contract has a negative count"
      return
    result.negativeAnchors[fp] = result.negativeAnchors.getOrDefault(fp) + n
    negTotal += n
  if not node.hasKey("negative_contracts_total") or
     node["negative_contracts_total"].kind != JInt or
     node["negative_contracts_total"].getInt != negTotal:
    result.error = "baseline negative_contracts_total inconsistent"
    return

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

proc writeBaseline*(path, compilerVersion, head, treeDigest: string;
                    violations: seq[Violation]; negativeContracts: seq[NegativeContract];
                    modulesScanned, rootsProbed, fragments: int;
                    scannedRoots: seq[string]; coverage: CoverageMetric)
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Canonical, timestamp-free, path-free serialization — byte-identical for
  ## identical inputs (tree, compiler version, policy, observed violations).
  var anchors = anchorCounts(violations)
  var ordered = toSeq(anchors.keys())
  ordered.sort()
  var anchorsJson = newJArray()
  for fp in ordered:
    var entry = newJObject()
    entry["fingerprint"] = %fp
    entry["count"] = %anchors[fp]
    anchorsJson.add entry
  var negAnchors = negativeCounts(negativeContracts)
  var negOrdered = toSeq(negAnchors.keys())
  negOrdered.sort()
  var negJson = newJArray()
  for fp in negOrdered:
    var entry = newJObject()
    entry["fingerprint"] = %fp
    entry["count"] = %negAnchors[fp]
    negJson.add entry
  var byRule = newJObject()
  var counts = baselineByRule(violations)
  for r in AllRules:
    byRule[ruleId(r)] = %counts.getOrDefault(ruleId(r))
  var rootsJson = newJArray()
  for r in normalizeScanRoots(scannedRoots):
    rootsJson.add %r
  let cov = finalizeCoverage(coverage)
  var covJson = newJObject()
  covJson["enumerated"] = %cov.enumerated
  covJson["judged"] = %cov.judged
  covJson["poison_contracts"] = %cov.poisonContracts
  covJson["unjudged"] = %cov.unjudged
  covJson["coverage_permille"] = %cov.coveragePermille
  var root = newJObject()
  root["version"] = %BaselineVersion
  root["rule_version"] = %RuleVersion
  root["gate"] = %GateId
  root["scanned_roots"] = rootsJson
  root["declaration_coverage"] = covJson
  root["compiler_version"] = %compilerVersion
  root["source_head"] = %head
  root["tree_digest"] = %treeDigest
  root["modules_scanned"] = %modulesScanned
  root["roots_probed"] = %rootsProbed
  root["fragments_included"] = %fragments
  root["total_violations"] = %violations.len
  root["unique_fingerprints"] = %ordered.len
  root["by_rule"] = byRule
  root["negative_contracts_total"] = %negativeContracts.len
  root["negative_contracts"] = negJson
  root["fingerprints"] = anchorsJson
  let parent = path.parentDir()
  if parent.len > 0 and not dirExists(parent):
    createDir(parent)
  writeFile(path, pretty(root, indent = 2) & "\n")

proc run(treeAbs: string; scanRoots: seq[string]; baselinePath, allowlistPath,
         nimExe: string; jobsMax, timeoutMs: int;
         updateBaseline, verbose: bool): int
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if nimExe.len == 0:
    warn("[" & GateId & "] INDETERMINATE: no Nim compiler found")
    return 2
  let compilerVersion = readCompilerVersion(nimExe)
  if compilerVersion.len == 0:
    warn("[" & GateId & "] INDETERMINATE: cannot determine compiler version from " & nimExe)
    return 2
  let modules = collectModules(treeAbs, scanRoots)
  if modules.len == 0:
    warn("[" & GateId & "] INDETERMINATE: scan universe is empty: [" &
         scanRoots.join(", ") & "]")
    return 2
  var loaded: BaselineData
  var baselineHashBefore = ""
  if not updateBaseline:
    loaded = loadAnchors(baselinePath, compilerVersion, scanRoots)
    if loaded.error.len > 0:
      warn("[" & GateId & "] INDETERMINATE: " & loaded.error)
      warn("[" & GateId & "] Generate it with: func_first_gate --update-baseline")
      return 2
    baselineHashBefore = sha256Hex(readFile(baselinePath))
  let sources = readModuleSources(treeAbs, modules)
  let treeDigest = computeTreeDigestFromSources(modules, sources)
  let head = sourceHead(treeAbs)
  let probeRoot = getTempDir() / ("axiom_func_first_gate_" & $getCurrentProcessId())
  if dirExists(probeRoot):
    removeDir(probeRoot)
  createDir(probeRoot)
  var violations: seq[Violation]
  var negativeContracts: seq[NegativeContract]
  var coverage = CoverageMetric()
  var rootsProbed = 0
  var zeroCandidateRoots = 0
  var indeterminate = false
  var indetMsg = ""
  try:
    let (jobs, groupMap) = planProbes(treeAbs, modules, probeRoot)
    rootsProbed = jobs.len
    zeroCandidateRoots = jobs.countIt(it.candidateCount == 0)
    let res = runProbes(treeAbs, nimExe, jobs, groupMap, jobsMax, timeoutMs)
    indeterminate = res.indeterminate
    indetMsg = res.message
    violations = res.violations
    negativeContracts = res.negativeContracts
    coverage = res.coverage
  finally:
    try:
      removeDir(probeRoot)
    except CatchableError:
      discard  # axiom:best-effort(probe scratch cleanup — host temp dir, judgment already complete)
  if indeterminate:
    warn("[" & GateId & "] INDETERMINATE: " & indetMsg)
    return 2
  for rel in modules:
    violations.add findUnapprovedCasts(rel, sources.getOrDefault(rel))
  violations.sortViolations()
  let treeDigestAfter = computeTreeDigest(treeAbs, modules)
  if treeDigestAfter != treeDigest:
    warn("[" & GateId & "] INDETERMINATE: scanned tree changed during compiler probes")
    return 2
  if not updateBaseline:
    let baselineHashAfter = sha256Hex(readFile(baselinePath))
    if baselineHashAfter != baselineHashBefore:
      warn("[" & GateId & "] INDETERMINATE: baseline changed during compiler probes")
      return 2
  let fragments = modules.len - rootsProbed
  if verbose:
    for v in violations:
      log("  observed " & ruleId(v.rule) & " " & v.file & ":" & $v.line &
          " key=" & v.detailKey & " — " & v.detail)
    for c in negativeContracts:
      log("  negative-contract " & c.file & " symbol=" & c.name & " fp=" & c.fingerprint)

  if updateBaseline:
    let allowPath =
      if allowlistPath.len > 0: allowlistPath
      elif baselinePath.parentDir.len > 0:
        baselinePath.parentDir / "func_first_unjudgeable_allowlist.json"
      else: UnjudgeableAllowlistRelPath
    let (approved, allowErr) = loadUnjudgeableAllowlist(allowPath)
    if allowErr.len > 0:
      warn("[" & GateId & "] REFUSING baseline update: " & allowErr)
      return 2
    var existingAnchors = initTable[string, int]()
    if fileExists(baselinePath):
      let existing = loadAnchors(baselinePath, compilerVersion, scanRoots)
      if existing.error.len == 0:
        existingAnchors = existing.anchors
    var refused = unapprovedUnjudgeable(violations, existingAnchors, approved)
    if refused.len > 0:
      refused.sort()
      warn("[" & GateId & "] REFUSING baseline update: " & $refused.len &
           " unapproved oracle_unjudgeable declaration(s) would be auto-anchored; " &
           "fix the probe or add a verified entry with reason to the allowlist")
      for line in refused:
        warn(line)
      return 2
    writeBaseline(baselinePath, compilerVersion, head, treeDigest, violations,
                  negativeContracts, modules.len, rootsProbed, fragments,
                  scanRoots, coverage)
    var anchors = anchorCounts(violations)
    log("[" & GateId & "] Baseline updated: " & BaselineRelPath)
    log("[" & GateId & "] Compiler: nim " & compilerVersion)
    log("[" & GateId & "] Scanned roots: " & scanRoots.join(", "))
    log("[" & GateId & "] Modules scanned: " & $modules.len & " (roots probed: " &
        $rootsProbed & ", fragments: " & $fragments & ", zero-candidate roots: " &
        $zeroCandidateRoots & ")")
    log("[" & GateId & "] Declaration coverage: judged " & $coverage.judged & "/" &
        $coverage.enumerated & " (" & $coverage.coveragePermille &
        " permille), poison contracts " & $coverage.poisonContracts &
        ", unjudged " & $coverage.unjudged)
    log("[" & GateId & "] Tree digest: " & treeDigest & " (source_head: " &
        (if head.len > 0: head else: "unknown") & ")")
    log("[" & GateId & "] Violations anchored: " & $violations.len &
        " (" & $anchors.len & " unique fingerprints)")
    log("[" & GateId & "] By rule: " & ruleBreakdown(violations))
    log("[" & GateId & "] Negative compilation contracts anchored: " &
        $negativeContracts.len & " (" & $negativeCounts(negativeContracts).len &
        " unique fingerprints)")
    return 0

  var regressed = judge(violations, loaded.anchors)
  let coverageRegression = judgeCoverage(coverage, loaded.coverage)
  let negObserved = negativeCounts(negativeContracts)
  var negInfo = initTable[string, NegativeContract]()
  for c in negativeContracts:
    negInfo[c.fingerprint] = c
  regressed.add judgeNegativeContracts(negObserved, loaded.negativeAnchors, negInfo)
  regressed.sort(proc (a, b: Regressed): int {.raises: [].} =
    result = cmp(a.file, b.file)
    if result == 0: result = cmp(ruleId(a.rule), ruleId(b.rule))
    if result == 0: result = cmp(a.fingerprint, b.fingerprint))
  log("[" & GateId & "] Compiler: nim " & compilerVersion)
  log("[" & GateId & "] Scanned roots: " & scanRoots.join(", "))
  log("[" & GateId & "] Modules scanned: " & $modules.len & " (roots probed: " &
      $rootsProbed & ", fragments: " & $fragments & ", zero-candidate roots: " &
      $zeroCandidateRoots & ")")
  log("[" & GateId & "] Declaration coverage: judged " & $coverage.judged & "/" &
      $coverage.enumerated & " (" & $coverage.coveragePermille &
      " permille), poison contracts " & $coverage.poisonContracts &
      ", unjudged " & $coverage.unjudged &
      " (anchored unjudged: " & $loaded.coverage.unjudged & ")")
  log("[" & GateId & "] Tree digest: " & treeDigest & " (baseline: " &
      (if loaded.treeDigest == treeDigest: "same" else: "changed") &
      "; source_head: " & (if head.len > 0: head else: "unknown") &
      ", baseline_head: " & (if loaded.sourceHead.len > 0: loaded.sourceHead else: "unknown") & ")")
  log("[" & GateId & "] Violations found: " & $violations.len & " (" &
      ruleBreakdown(violations) & ")")
  log("[" & GateId & "] Negative compilation contracts observed: " &
      $negativeContracts.len & " (anchored: " & $loaded.negativeAnchors.len & " fingerprints)")
  log("[" & GateId & "] Baseline anchors: " & $loaded.anchors.len & " fingerprints")

  if regressed.len == 0 and coverageRegression.len == 0:
    log("[" & GateId & "] PASS: no new compiler-proven pure proc, raises/escape violation, or broken contract; declaration coverage and debt do not increase.")
    return 0

  log("[" & GateId & "] FAIL: " & $regressed.len &
      " func-first regression(s), coverage regression: " &
      (if coverageRegression.len > 0: "yes" else: "no") & ".")
  for r in regressed:
    let lines = r.extraLines.mapIt($it).join(", ")
    log("  " & r.file & ":" & lines & ": " & ruleId(r.rule) & " - " & r.detail &
        " (observed " & $r.observed & ", anchored " & $r.anchored & ")")
  if coverageRegression.len > 0:
    log("  coverage: " & coverageRegression)
  return 1

proc main(): int
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  var updateBaseline = false
  var verbose = false
  var tree = ""
  var baselinePath = ""
  var allowlistPath = ""
  var scanRoots: seq[string] = @[]
  var nimExe = ""
  var jobsMax = min(8, max(1, countProcessors()))
  var timeoutMs = DefaultTimeoutMs
  let params = commandLineParams()
  var i = 0
  while i < params.len:
    let arg = params[i]
    if arg.startsWith("--tree="):
      tree = arg["--tree=".len .. ^1]
    elif arg.startsWith("--baseline="):
      baselinePath = arg["--baseline=".len .. ^1]
    elif arg.startsWith("--scan-root="):
      scanRoots.add arg["--scan-root=".len .. ^1]
    elif arg.startsWith("--unjudgeable-allowlist="):
      allowlistPath = arg["--unjudgeable-allowlist=".len .. ^1]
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
      of "--verbose": verbose = true
      of "--tree":
        if i + 1 >= params.len:
          warn("[" & GateId & "] --tree requires a path argument")
          return 2
        inc i
        tree = params[i]
      of "--baseline":
        if i + 1 >= params.len:
          warn("[" & GateId & "] --baseline requires a path argument")
          return 2
        inc i
        baselinePath = params[i]
      of "--scan-root":
        if i + 1 >= params.len:
          warn("[" & GateId & "] --scan-root requires a path argument")
          return 2
        inc i
        scanRoots.add params[i]
      of "--unjudgeable-allowlist":
        if i + 1 >= params.len:
          warn("[" & GateId & "] --unjudgeable-allowlist requires a path argument")
          return 2
        inc i
        allowlistPath = params[i]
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
        warn("Usage: func_first_gate [--check | --update-baseline] [--tree <path>] [--scan-root <path>]... [--baseline <path>] [--unjudgeable-allowlist <path>] [--nim <exe>] [--jobs <n>] [--timeout <ms>]")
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
  let (treeAbs, canonicalRoots, rootErr) = resolveScanRoots(tree, cwd, scanRoots)
  if treeAbs.len == 0:
    warn("[" & GateId & "] INDETERMINATE: " & rootErr)
    return 2
  if baselinePath.len == 0:
    baselinePath = cwd / BaselineRelPath
  elif not baselinePath.isAbsolute:
    baselinePath = cwd / baselinePath
  if allowlistPath.len > 0 and not allowlistPath.isAbsolute:
    allowlistPath = cwd / allowlistPath
  run(treeAbs, canonicalRoots, baselinePath, allowlistPath, nimExe, jobsMax,
      timeoutMs, updateBaseline, verbose)

when isMainModule:
  quit(main())

{.pop.}
