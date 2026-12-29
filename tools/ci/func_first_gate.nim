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
  ScopeSummaryPrefix* = "AXIOM_FUNC_FIRST_SCOPE\t"
  ScopeSummarySchema* = "axiom.func-first-scope.v1"
  TimingEnv* = "AXIOM_FUNC_FIRST_TIMING"
  TimingPrefix* = "AXIOM_FUNC_FIRST_TIMING\t"
  TimingSchema* = "axiom.func-first-timing.v1"
  BatchEnv* = "AXIOM_FUNC_FIRST_BATCH_COUNT"
  BatchBeginPrefix* = "AXIOM_FUNC_FIRST_BATCH_BEGIN\t"
  BatchEndPrefix* = "AXIOM_FUNC_FIRST_BATCH_END\t"
  MaxProbeSamples* = 4096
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

  ModuleProbeResult* = object
    relPath*: string
    violations*: seq[Violation]
    negativeContracts*: seq[NegativeContract]
    coverage*: CoverageMetric

  DetailedProbeResult* = object
    indeterminate*: bool
    message*: string
    aggregate*: ProbeResult
    modules*: seq[ModuleProbeResult]

  ProbeSample* = object
    idx*: int
    module*: string
    startOffsetMs*: int
    durationMs*: int
    exitCode*: int

  ProbeCall* = object
    tag*: string
    wallMs*: int
    launches*: int
    maxRunning*: int
    jobsMax*: int
    workersBusyMs*: int
    samplesTruncated*: bool
    samples*: seq[ProbeSample]

  PhaseSample* = object
    name*: string
    ms*: int

  TimingRecorder* = ref object
    enabled*: bool
    t0*: MonoTime
    mode*: string
    fallbackReason*: string
    scanRoots*: seq[string]
    modulesScanned*: int
    rootsProbed*: int
    fragments*: int
    zeroCandidateRoots*: int
    jobsMax*: int
    phases*: seq[PhaseSample]
    probeCalls*: seq[ProbeCall]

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

# ── Non-authoritative timing observation (slice 8A) ──────────────────────────
# Only produces an extra stdout line when AXIOM_FUNC_FIRST_TIMING=1. It never
# feeds the verdict, the scope decision, the baseline or the evidence schema,
# and an emission failure is swallowed so the exit code cannot change.

func timingEnabled*(): bool {.raises: [].} =
  getEnv(TimingEnv) == "1"

proc newTimingRecorder*(enabled: bool; jobsMax: int): TimingRecorder
    {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  TimingRecorder(enabled: enabled, t0: getMonoTime(), jobsMax: jobsMax)

proc elapsedMs*(since: MonoTime): int
    {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  (getMonoTime() - since).inMilliseconds

proc setPhase*(rec: TimingRecorder; name: string; ms: int) {.raises: [].} =
  if not rec.enabled:
    return
  for i in 0 ..< rec.phases.len:
    if rec.phases[i].name == name:
      rec.phases[i].ms = ms
      return
  rec.phases.add(PhaseSample(name: name, ms: ms))

proc noteProbeCall*(rec: TimingRecorder; call: ProbeCall) {.raises: [].} =
  if rec.enabled:
    rec.probeCalls.add(call)

func buildTimingJson*(rec: TimingRecorder; totalMs: int): JsonNode {.raises: [].} =
  ## Deterministic JSON of measured phase and probe durations. Pure observation:
  ## no field is read by any verdict path.
  result = newJObject()
  result["schema"] = %TimingSchema
  result["mode"] = %rec.mode
  result["fallback_reason"] = %rec.fallbackReason
  var roots = newJArray()
  for r in rec.scanRoots:
    roots.add %r
  result["scan_roots"] = roots
  result["modules_scanned"] = %rec.modulesScanned
  result["roots_probed"] = %rec.rootsProbed
  result["fragments"] = %rec.fragments
  result["zero_candidate_roots"] = %rec.zeroCandidateRoots
  result["jobs_max"] = %rec.jobsMax
  result["total_ms"] = %totalMs
  var phases = newJObject()
  for p in rec.phases:
    phases[p.name] = %p.ms
  result["phases_ms"] = phases
  var calls = newJArray()
  for c in rec.probeCalls:
    var o = newJObject()
    o["tag"] = %c.tag
    o["wall_ms"] = %c.wallMs
    o["launches"] = %c.launches
    o["max_running"] = %c.maxRunning
    o["jobs_max"] = %c.jobsMax
    o["workers_busy_ms"] = %c.workersBusyMs
    o["samples_truncated"] = %c.samplesTruncated
    var arr = newJArray()
    for s in c.samples:
      var so = newJObject()
      so["idx"] = %s.idx
      so["module"] = %s.module
      so["start_offset_ms"] = %s.startOffsetMs
      so["duration_ms"] = %s.durationMs
      so["exit_code"] = %s.exitCode
      arr.add so
    o["samples"] = arr
    calls.add o
  result["probe_calls"] = calls

proc emitTimingSummary*(rec: TimingRecorder; totalMs: int)
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if not rec.enabled:
    return
  try:
    log(TimingPrefix & $buildTimingJson(rec, totalMs))
  except CatchableError: # axiom:best-effort(non-authoritative timing line emission must never change the verdict)
    discard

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

proc collectModules*(treeAbs: string; scanRoots: seq[string]): seq[string] {.raises: [OSError, IOError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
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

proc parseCompilerVersion*(output: string): string {.raises: [].} =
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

proc classifyProbeResults*(treeAbs: string; jobs: seq[ProbeJob];
                           groupMap: Table[string, seq[string]];
                           results: seq[(int, string)]): DetailedProbeResult
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Turn per-job (exitCode, captured stdout) pairs into the aggregate and
  ## per-module judgment. Shared by the standalone and batched executors so
  ## both paths reach the identical verdict through identical code.
  if results.len != jobs.len:
    let msg = "internal probe result count mismatch"
    return DetailedProbeResult(indeterminate: true, message: msg,
                               aggregate: ProbeResult(indeterminate: true, message: msg))
  var violations: seq[Violation]
  var negativeContracts: seq[NegativeContract]
  var coverage = CoverageMetric()
  var modules: seq[ModuleProbeResult]
  for i in 0 ..< jobs.len:
    let (code, outp) = results[i]
    let rel = jobs[i].relPath
    var jobViolations: seq[Violation]
    var jobNegs: seq[NegativeContract]
    var jobCoverage = CoverageMetric()
    coverage.enumerated += jobs[i].candidateCount
    jobCoverage.enumerated += jobs[i].candidateCount
    if code != 0:
      coverage.unjudged += jobs[i].candidateCount
      jobCoverage.unjudged += jobs[i].candidateCount
      let first = firstErrorLine(outp)
      let v = Violation(
        rule: rUnjudgeable,
        file: rel,
        detailKey: "module",
        line: 1,
        detail: "compiler probe failed (exit " & $code & ")" &
                (if first.len > 0: ": " & first.replace(treeAbs, "").replace(jobs[i].probeDir, "<probe>") else: "")
      )
      violations.add v
      jobViolations.add v
    else:
      let validation = validateProbeOutput(outp, toSeq(jobs[i].owners.keys()))
      if validation.len > 0:
        let msg = "probe output integrity failure in " & rel & ": " & validation
        return DetailedProbeResult(indeterminate: true, message: msg,
                                   aggregate: ProbeResult(indeterminate: true, message: msg))
      let rows = parseOracleOutput(outp, treeAbs)
      var judgedNames = initHashSet[string]()
      for row in rows:
        judgedNames.incl row.name
      coverage.judged += judgedNames.len
      jobCoverage.judged += judgedNames.len
      var skippedCount = 0
      for name in parseSkipNames(outp):
        inc skippedCount
        if jobs[i].errorStubs.hasKey(name):
          inc coverage.poisonContracts
          inc jobCoverage.poisonContracts
          let stubFile = jobs[i].errorStubs[name]
          let neg = NegativeContract(
            fingerprint: negativeFingerprint(stubFile, name),
            file: stubFile, name: name, line: 1
          )
          negativeContracts.add neg
          jobNegs.add neg
        else:
          inc coverage.unjudged
          inc jobCoverage.unjudged
          let owner = if jobs[i].owners.hasKey(name): jobs[i].owners[name] else: rel
          let v = Violation(
            rule: rUnjudgeable,
            file: owner,
            detailKey: "symbol:" & name,
            line: 1,
            detail: "compiler cannot type candidate '" & name &
                    "' (not an {.error.} poison stub); oracle cannot judge it"
          )
          violations.add v
          jobViolations.add v
      # Candidates enumerated from source but absent from both oracle rows and
      # skip rows (for example declarations inside an inactive `when` branch)
      # are still unjudged coverage gaps; never silently count them as covered.
      if judgedNames.len + skippedCount < jobs[i].candidateCount:
        let gap = jobs[i].candidateCount - judgedNames.len - skippedCount
        coverage.unjudged += gap
        jobCoverage.unjudged += gap
      let rowViolations = rowsToViolations(rows, treeAbs, groupMap.getOrDefault(rel))
      for v in rowViolations:
        violations.add v
        jobViolations.add v
    jobViolations.sortViolations()
    jobNegs.sort(proc (a, b: NegativeContract): int {.raises: [].} =
      result = cmp(a.file, b.file)
      if result == 0: result = cmp(a.name, b.name)
      if result == 0: result = cmp(a.fingerprint, b.fingerprint))
    modules.add ModuleProbeResult(relPath: rel, violations: jobViolations,
      negativeContracts: jobNegs, coverage: finalizeCoverage(jobCoverage))
  violations.sortViolations()
  negativeContracts.sort(proc (a, b: NegativeContract): int {.raises: [].} =
    result = cmp(a.file, b.file)
    if result == 0: result = cmp(a.name, b.name)
    if result == 0: result = cmp(a.fingerprint, b.fingerprint))
  DetailedProbeResult(
    indeterminate: false,
    aggregate: ProbeResult(indeterminate: false, violations: violations,
      negativeContracts: negativeContracts, coverage: finalizeCoverage(coverage)),
    modules: modules)

proc runProbesDetailed*(treeAbs, nimExe: string; jobs: seq[ProbeJob];
                        groupMap: Table[string, seq[string]];
                        jobsMax: int; timeoutMs: int;
                        rec: TimingRecorder = nil; tag = "full"): DetailedProbeResult
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Run up to jobsMax compiler probes concurrently and keep both the aggregate
  ## result and per-root outcomes. Deterministic output comes from sorting
  ## afterward, never from completion order. When `rec` is enabled, per-probe
  ## durations and worker occupancy are recorded for observation only.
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
  let recOn = rec != nil and rec.enabled
  let wallStart = getMonoTime()
  var callWallMs = 0
  var callLaunches = 0
  var callMaxRunning = 0
  var callBusyMs = 0
  var callSamples: seq[ProbeSample]
  var callTruncated = false
  template launch(jobSlot: int) =
    let job = jobs[jobSlot]
    var args = oracleFlags(treeAbs, nimExe, pkgPaths, job.probeDir)
    args.add "--path:" & parentDir(treeAbs / job.relPath)
    args.add job.driverPath
    let p = startProcess(nimExe, workingDir = treeAbs, args = args,
                         options = {poStdErrToStdOut, poUsePath})
    running.add Running(idx: jobSlot, p: p, started: getMonoTime())
    if recOn:
      inc callLaunches
      if running.len > callMaxRunning:
        callMaxRunning = running.len
  template finishSample(slot: int; code: int) =
    if recOn:
      let dur = (getMonoTime() - running[slot].started).inMilliseconds
      callBusyMs += dur
      if callSamples.len < MaxProbeSamples:
        callSamples.add ProbeSample(idx: running[slot].idx,
          module: jobs[running[slot].idx].relPath,
          startOffsetMs: (running[slot].started - wallStart).inMilliseconds,
          durationMs: dur, exitCode: code)
      else:
        callTruncated = true
  template noteCall() =
    if recOn:
      callWallMs = (getMonoTime() - wallStart).inMilliseconds
      rec.noteProbeCall(ProbeCall(tag: tag, wallMs: callWallMs,
        launches: callLaunches, maxRunning: callMaxRunning, jobsMax: jobsMax,
        workersBusyMs: callBusyMs, samplesTruncated: callTruncated,
        samples: callSamples))
  while nextJob < jobs.len or running.len > 0:
    while running.len < max(1, jobsMax) and nextJob < jobs.len:
      launch(nextJob)
      inc nextJob
    var progressed = false
    var k = running.len - 1
    while k >= 0:
      let code = peekExitCode(running[k].p)
      if code != -1:
        finishSample(k, code)
        let idx = running[k].idx
        let outp = running[k].p.outputStream.readAll()
        discard waitForExit(running[k].p)
        running[k].p.close()
        results[idx] = (code, outp)
        running.delete(k)
        progressed = true
      elif (getMonoTime() - running[k].started).inMilliseconds > int64(timeoutMs):
        finishSample(k, -2)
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
  noteCall()
  if timedOut:
    let msg = "compiler probe timed out after " & $timeoutMs & " ms: " & timedOutRel
    return DetailedProbeResult(indeterminate: true, message: msg,
                               aggregate: ProbeResult(indeterminate: true, message: msg))
  classifyProbeResults(treeAbs, jobs, groupMap, results)

proc runProbes*(treeAbs, nimExe: string; jobs: seq[ProbeJob];
                groupMap: Table[string, seq[string]];
                jobsMax: int; timeoutMs: int): ProbeResult
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  runProbesDetailed(treeAbs, nimExe, jobs, groupMap, jobsMax, timeoutMs).aggregate

proc planProbesForRoots*(treeAbs: string; modules, rootFilter: seq[string];
                         probeRoot: string; restrictRoots: bool = false):
                (seq[ProbeJob], Table[string, seq[string]])
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Build the include graph across the scanned modules, exclude fragments from
  ## root probing, and emit one probe per root module — including roots whose
  ## include closure has zero candidate `proc` names, so module-level compile
  ## soundness is still checked. `include` fragments are audited inside their
  ## including module's probe. A non-empty rootFilter restricts the emitted
  ## roots to that exact set (used by scoped mode); include resolution still
  ## sees every module in `modules`.
  var files = initTable[string, string]()
  for rel in modules:
    files[rel] = readFile(treeAbs / rel)
  var included = initTable[string, bool]()
  for rel in modules:
    for inc in directIncludes(treeAbs, files, rel):
      included[inc] = true
  var filterSet = initTable[string, bool]()
  for rel in rootFilter:
    filterSet[rel] = true
  var groupMap = initTable[string, seq[string]]()
  var jobs: seq[ProbeJob]
  var idx = 0
  for rel in modules:
    if rel in included: continue
    if restrictRoots and rel notin filterSet: continue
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

proc planProbes*(treeAbs: string; modules: seq[string]; probeRoot: string):
                (seq[ProbeJob], Table[string, seq[string]])
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  planProbesForRoots(treeAbs, modules, @[], probeRoot, false)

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

func sha256Hex*(data: string): string {.raises: [].} =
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

# ── Scoped judgment core (B/G paired comparison) ─────────────────────────────

type
  TreeHash = object
    files: seq[string]
    hashes: Table[string, string]
    treeDigest: string
    error: string

  DiffResult* = object
    changed*: seq[string]
    diffDigest*: string
    baseTreeDigest*: string
    candTreeDigest*: string
    error*: string

  ScopeParseResult* = object
    specs*: seq[string]
    isImport*: bool
    ok*: bool

func jStrArray(xs: seq[string]): JsonNode {.raises: [].} =
  result = newJArray()
  for x in xs:
    result.add(%x)

func jCoverage(c: CoverageMetric): JsonNode {.raises: [].} =
  result = newJObject()
  result["enumerated"] = %c.enumerated
  result["judged"] = %c.judged
  result["poison_contracts"] = %c.poisonContracts
  result["unjudged"] = %c.unjudged
  result["coverage_permille"] = %c.coveragePermille

func validateClaimedList*(claimed, computed: seq[string]): string {.raises: [].} =
  ## The B-built judge must never trust a workflow-supplied changed-file list.
  ## The claim is bound to the judge's own full-tree diff: every entry must be
  ## already canonical (relative, forward slashes, no '.'/'..'/empty segments,
  ## no duplicates), and the normalized claim must equal the computed diff set.
  var seen = initTable[string, bool]()
  for raw in claimed:
    if raw.len == 0:
      return "claimed changed list contains an empty path"
    if raw != raw.strip():
      return "claimed changed list contains an unnormalized path: " & raw
    if '\\' in raw:
      return "claimed changed list contains a backslash path: " & raw
    if raw.startsWith("./") or raw.startsWith("/") or ':' in raw:
      return "claimed changed list contains a non-relative or unnormalized path: " & raw
    var badPart = false
    for part in raw.split('/'):
      if part.len == 0 or part == "." or part == "..":
        badPart = true
        break
    if badPart:
      return "claimed changed list contains a non-normalized path: " & raw
    if raw in seen:
      return "claimed changed list contains a duplicate path: " & raw
    seen[raw] = true
  var sortedClaim = claimed
  sortedClaim.sort()
  if sortedClaim != computed:
    var missing: seq[string]
    var extra: seq[string]
    var computedSet = initTable[string, bool]()
    for x in computed: computedSet[x] = true
    var claimSet = initTable[string, bool]()
    for x in sortedClaim: claimSet[x] = true
    for x in computed:
      if x notin claimSet: missing.add x
    for x in sortedClaim:
      if x notin computedSet: extra.add x
    result = "claimed changed list does not match the independently computed diff" &
      " (claimed=" & $sortedClaim.len & ", computed=" & $computed.len &
      ", missing=" & $missing.len & ", extra=" & $extra.len & ")"
    if missing.len > 0: result.add("; first missing=" & missing[0])
    if extra.len > 0: result.add("; first extra=" & extra[0])

proc listTreeFiles(treeAbs: string): seq[string]
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let treeNorm = treeAbs.replace('\\', '/').strip(leading = false, trailing = true, chars = {'/'})
  for path in walkDirRec(treeAbs, yieldFilter = {pcFile, pcLinkToFile}, followFilter = {pcDir}):
    let p = path.replace('\\', '/')
    let rel = if p.startsWith(treeNorm & "/"): p[(treeNorm.len + 1) .. ^1] else: p
    if rel == ".git" or rel.startsWith(".git/") or rel.startsWith("build/") or
       rel.startsWith("bin/") or rel.startsWith(".verify-contract-logs/") or
       rel == "src/generated/build_env.nim":
      continue
    result.add normalizeRel(rel)
  result.sort()
  result = result.deduplicate()

proc hashTree(treeAbs: string): TreeHash
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  result.hashes = initTable[string, string]()
  try:
    result.files = listTreeFiles(treeAbs)
    var hasher = initSha_256()
    hasher.update("axiom.func-first-tree.v1\n")
    for rel in result.files:
      let h = sha256Hex(readFile(treeAbs / rel))
      result.hashes[rel] = h
      hasher.update(rel & "\t" & h & "\n")
    result.treeDigest = $hasher.digest()
  except CatchableError as e:
    result.error = e.msg

proc diffTrees*(baseAbs, candAbs: string): DiffResult
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Independent full-tree diff computed by the judge itself. Both trees are
  ## pristine archives of the B and G commits; no workflow-supplied file list is
  ## consulted here.
  let b = hashTree(baseAbs)
  if b.error.len > 0:
    result.error = "base tree hash failed: " & b.error
    return
  let c = hashTree(candAbs)
  if c.error.len > 0:
    result.error = "candidate tree hash failed: " & c.error
    return
  result.baseTreeDigest = b.treeDigest
  result.candTreeDigest = c.treeDigest
  var keys = initTable[string, bool]()
  for k in b.hashes.keys(): keys[k] = true
  for k in c.hashes.keys(): keys[k] = true
  var ordered: seq[string]
  for k in keys.keys(): ordered.add k
  ordered.sort()
  var hasher = initSha_256()
  hasher.update("axiom.func-first-diff.v1\n")
  for rel in ordered:
    let bh = b.hashes.getOrDefault(rel)
    let ch = c.hashes.getOrDefault(rel)
    if bh == ch:
      continue
    result.changed.add rel
    let kind = if bh.len == 0: "A" elif ch.len == 0: "D" else: "M"
    hasher.update(kind & "\t" & rel & "\t" & bh & "\t" & ch & "\n")
  result.diffDigest = $hasher.digest()

proc loadClaimedChanged*(path: string): tuple[files: seq[string], error: string]
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if path.len == 0:
    return (@[], "claimed changed list path is empty")
  if not fileExists(path):
    return (@[], "claimed changed list not found: " & path)
  var files: seq[string]
  for line in readFile(path).splitLines():
    var s = line
    if s.endsWith("\r"):
      s = s[0 ..< ^1]
    if s.len == 0:
      continue
    files.add s
  (files, "")

const ScopedFallbackExact = [
  "tools/ci/func_first_gate.nim",
  "tools/ci/core_purity_gate.nim",
  "data/func_first_baseline.json",
  "data/func_first_unjudgeable_allowlist.json",
  "nimble.lock",
  "axiom.nimble",
  "axiom.lock",
  "Makefile",
  "ci/checker.mk",
  "config.nims",
  "nim.cfg",
  "config/effects.nims",
  "config/paths.nims",
  # The probe oracle implicitly imports this linter for every module.
  "src/core/lint/discard_result_linter.nim",
  # Build-environment materialization source (constants imported by src/core).
  "src/generated/build_env.nim.default",
  # Compile-time inputs read via staticRead/macros by scanned modules.
  "AGENTS.md",
  "docs/agents/architecture.md",
  "docs/agents/rules_workflow.md",
  "docs/spec/solver_infrastructure_spec.md",
  "docs/spec/spec_registry.json",
  "docs/spec/three_tier_contract_architecture.md",
  "lean-toolchain",
  "tools/ci/smoke_test.nim",
  ".github/workflows/axiom-operational-slice.yml",
  ".github/actions/setup-axiom-toolchain/action.yml",
]

const ScopedRuntimeOnlyExact = [
  # Runtime-read policy/rotation records. They are NOT compile-time inputs of
  # the `nim check` probes: the compile-time read audit of src modules (literal
  # and computed staticRead/slurp sites, summarized by
  # src/verification/semantic_set_derivation.nim ComputedStaticReadTargets)
  # resolves only config/gates.manifest.toml, config/gates.waiver.toml, the
  # compile-time config/policy schema/example JSONs and config/templates/*.md
  # under config/. These records are read at runtime by admission/closure
  # tooling; a change to them narrows the scope instead of forcing a full-tree
  # scan. Unknown config/ paths stay on the conservative full-tree path.
  "config/trusted_checker_closure.json",
  "config/trusted_writer_set.json",
  "config/executor_authority.json",
  "config/decision_binding.waiver.json",
  "config/decision_binding.waiver.toml",
  "config/policy/merge_admission.json",
  "config/policy/epoch_manifest.json",
  "config/policy/landing_required_gateway_tests.json",
  "config/policy/trust_surface_manifest.json",
  "config/policy/metric_specs.json",
  "config/policy/observation_gates.json",
  "config/policy/policy_revisions.json",
  "config/policy/contract_revisions.json",
  "config/policy/baseline_current.json",
  "config/policy/baseline_revisions.json",
]

const ScopedNonCompileExact = [
  # Runtime-loaded generated type registry metadata (parseFile in
  # src/core/encoding/type_logic_registry.nim), not a compile-time staticRead
  # input. The .nim files under src/generated remain scanned modules; the
  # compile-time `build_metadata.json` slurp stays on the full-tree path via
  # non-module-change-under-scan-root.
  "src/generated/type_registry_metadata.json",
]

func scopedFallbackReason*(path: string): string {.raises: [].} =
  let p = normalizeRel(path)
  for exact in ScopedFallbackExact:
    if p == exact:
      return "global-config-or-gate-change:" & p
  if p.endsWith(".nims") or p == "nim.cfg" or p.endsWith("/nim.cfg"):
    return "global-config-or-gate-change:" & p
  # Audited runtime-only policy records are non-compile inputs (the exact
  # ScopedFallbackExact list above wins first, so a path pinned there can never
  # be exempted here).
  for exact in ScopedRuntimeOnlyExact:
    if p == exact:
      return ""
  # Compile-time data/config inputs (staticRead/macros/registries) are global
  # for the whole probe universe: any change narrows to a full-tree scan.
  for prefix in ["data/", "config/"]:
    if p.startsWith(prefix):
      return "global-compile-input-change:" & p
  # proofs/ is NOT a blanket compile-time input. The only proofs/ bytes read
  # by the `nim check` probes are the two staticRead pins and the Lean-source
  # hash walk in src/core/proof/proof_witness_checker.nim (walkDir over
  # proofs/GateInvariants plus proofs/GateInvariants.lean); those stay on the
  # full-tree path. Every other proofs/ file (the lake project, the IR
  # extractors run via `lake env lean --run`, the C shims) is consumed by the
  # runtime Lean toolchain only and never feeds a Nim compile. computeAffectedScope
  # still seeds any scanned module whose code text names the changed file
  # (tree-derived, comments excluded), matching the docs/spec narrowing rule.
  if p.startsWith("proofs/"):
    if p == "proofs/proof_witness.json" or p == "proofs/lean-toolchain" or
       p == "proofs/GateInvariants.lean" or p.startsWith("proofs/GateInvariants/"):
      return "global-compile-input-change:" & p
    return ""
  ""

proc stripLineComment(s: string): string {.raises: [].} =
  var quote = '\0'
  for i, ch in s:
    if quote != '\0':
      if ch == quote:
        quote = '\0'
    elif ch == '"' or ch == '\'':
      quote = ch
    elif ch == '#':
      return s[0 ..< i]
  s

func codeTextOfLine(s: string): string {.raises: [].} =
  ## Line text with comments removed (quote- and escape-aware), keeping string
  ## literals so a path named in source text stays visible to the scope guard.
  var quote = '\0'
  var i = 0
  while i < s.len:
    let ch = s[i]
    if quote != '\0':
      if ch == '\\' and quote == '"' and i + 1 < s.len:
        inc i, 2
        continue
      if ch == quote:
        quote = '\0'
    elif ch == '"' or ch == '\'':
      quote = ch
    elif ch == '#':
      return s[0 ..< i]
    inc i
  s

func codeTextMentioningModules(files: Table[string, string]; needle: string): seq[string] {.raises: [].} =
  ## Tree-relative scanned modules whose code text (string literals included,
  ## comments excluded) names `needle`, sorted deterministically. These are the
  ## modules a changed docs/spec markdown or proofs/ input could feed at
  ## compile time, so the scoped B/G probe must include them.
  if needle.len == 0:
    return
  for rel, src in files:
    for line in src.splitLines():
      if needle in codeTextOfLine(line):
        result.add rel
        break
  result.sort()

proc stripImportQualifiers(body: string): string {.raises: [].} =
  ## Drop a top-level `except ...` / `as ...` suffix while leaving bracket
  ## groups intact (`import std/[os, strutils] except ...`).
  var depth = 0
  var i = 0
  while i < body.len:
    case body[i]
    of '[': inc depth
    of ']': dec depth
    else: discard
    if depth == 0:
      for marker in [" except ", " as "]:
        if i + marker.len <= body.len and body[i ..< i + marker.len] == marker:
          return body[0 ..< i].strip()
    inc i
  body.strip()

proc expandImportBody(body: string): tuple[specs: seq[string], ok: bool] {.raises: [].} =
  ## Expand bracket groups (`import core/[a, b]`) and comma lists into exact
  ## module specifiers. Unbalanced, nested or otherwise ambiguous groups mark
  ## the graph unparsed so scoped mode falls back to a full-tree scan.
  result.ok = true
  let cleaned = stripImportQualifiers(body)
  if cleaned.len == 0:
    result.ok = false
    return
  var parts: seq[string]
  var depth = 0
  var start = 0
  for i, ch in cleaned:
    if ch == '[':
      inc depth
    elif ch == ']':
      dec depth
      if depth < 0:
        result.ok = false
        return
    elif ch == ',' and depth == 0:
      parts.add cleaned[start ..< i].strip()
      start = i + 1
  if depth != 0:
    result.ok = false
    return
  parts.add cleaned[start .. ^1].strip()
  for part in parts:
    if part.len == 0:
      result.ok = false
      result.specs = @[]
      return
    let lb = part.find('[')
    if lb >= 0:
      if not part.endsWith("]"):
        result.ok = false
        result.specs = @[]
        return
      let prefix = part[0 ..< lb].strip()
      let inner = part[lb + 1 ..< part.len - 1]
      if prefix.len == 0 or '[' in inner or ']' in inner or
         '{' in inner or '}' in inner or '(' in inner or ')' in inner:
        result.ok = false
        result.specs = @[]
        return
      let sep = if prefix.endsWith("/"): "" else: "/"
      for item in inner.split(','):
        var it = item.strip()
        let asIdx = it.find(" as ")
        if asIdx >= 0:
          it = it[0 ..< asIdx].strip()
        if it.len == 0:
          result.ok = false
          result.specs = @[]
          return
        result.specs.add prefix & sep & it
    else:
      if '[' in part or ']' in part or '{' in part or '}' in part or
         '(' in part or ')' in part:
        result.ok = false
        result.specs = @[]
        return
      let s = part.strip(chars = {'"', '\''})
      if s.len == 0:
        result.ok = false
        result.specs = @[]
        return
      result.specs.add s

proc parseImportSpecs*(line: string): ScopeParseResult {.raises: [].} =
  ## Conservative parser for Nim import/from statements. Any line that begins
  ## like an import but cannot be parsed deterministically marks the graph
  ## unresolved so scoped mode falls back to a full-tree scan.
  result = ScopeParseResult(isImport: false, ok: true)
  var i = 0
  while i < line.len and line[i] in {' ', '\t'}: inc i
  if i >= line.len: return
  let rest = line[i .. ^1]
  if rest.startsWith("from ") or rest.startsWith("from\t"):
    result.isImport = true
    let body = stripLineComment(rest[5 .. ^1]).strip()
    if body.len == 0:
      result.ok = false
      return
    var spec = body
    let idx = body.find(" import ")
    let tabIdx = body.find("\timport")
    if idx >= 0:
      spec = body[0 ..< idx].strip()
    elif tabIdx >= 0:
      spec = body[0 ..< tabIdx].strip()
    elif body.endsWith(" import"):
      spec = body[0 ..< body.len - 7].strip()
    else:
      result.ok = false
      return
    if '[' in spec or ']' in spec or '{' in spec or '}' in spec or '(' in spec or ')' in spec:
      result.ok = false
      return
    spec = spec.strip(chars = {'"', '\''})
    if spec.len == 0:
      result.ok = false
      return
    result.specs.add spec
    return
  if rest.startsWith("import ") or rest.startsWith("import\t"):
    result.isImport = true
    let body = stripLineComment(rest[6 .. ^1]).strip()
    if body.len == 0:
      result.ok = false
      return
    let expanded = expandImportBody(body)
    result.ok = expanded.ok
    result.specs = expanded.specs
    return

proc resolveImportPath(treeAbs, includerRel, rawSpec: string;
                       files: Table[string, string]): tuple[rel: string, kind: string]
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  var spec = rawSpec.strip().strip(chars = {'"', '\''})
  if spec.len == 0:
    return ("", "external")
  let bases = @[treeAbs / parentDir(includerRel), treeAbs / "src", treeAbs / "tools", treeAbs]
  for b in bases:
    var candidates: seq[string]
    if spec.endsWith(".nim"):
      candidates.add b / spec
    else:
      candidates.add b / (spec & ".nim")
      candidates.add b / spec
    for cand in candidates:
      let abs = normalizedPath(cand)
      if fileExists(abs):
        let rel = foldPath(treeAbs, abs)
        if rel in files:
          return (rel, "local")
        return (rel, "outside")
  ("", "external")

proc unresolvedCandidates(treeAbs, includerRel, spec: string): seq[string]
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Tree-relative candidate paths for an import that did not resolve to a
  ## scanned module. Recording them means a change to a file the compiler could
  ## have imported (even if it sits outside the scanned roots) forces the
  ## full-tree fallback instead of being silently out of scope.
  let bases = @[treeAbs / parentDir(includerRel), treeAbs / "src",
                treeAbs / "tools", treeAbs]
  for b in bases:
    var names: seq[string]
    if spec.endsWith(".nim"):
      names.add spec
    else:
      names.add(spec & ".nim")
      names.add spec
    for nm in names:
      let abs = normalizedPath(b / nm)
      let rel = foldPath(treeAbs, abs)
      if rel.len > 0:
        result.add normalizeRel(rel)
  result.sort()
  result = result.deduplicate()

proc directDependencies(treeAbs: string; files: Table[string, string]; rel: string;
                        outside: var HashSet[string]; malformed: var bool): seq[string]
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  for inc in directIncludes(treeAbs, files, rel):
    result.add inc
  let src = files.getOrDefault(rel)
  for line in src.splitLines():
    let stripped = line.strip()
    if stripped.startsWith("include") and
       (stripped.len == 7 or stripped[7] in {' ', '\t'}):
      for spec in parseIncludeSpecs(line):
        let res = resolveInclude(treeAbs, rel, spec)
        if res.len > 0 and res notin files:
          outside.incl res
  for line in src.splitLines():
    let parsed = parseImportSpecs(line)
    if not parsed.isImport:
      continue
    if not parsed.ok:
      malformed = true
      continue
    for spec in parsed.specs:
      let r = resolveImportPath(treeAbs, rel, spec, files)
      if r.kind == "local":
        result.add r.rel
      elif r.kind == "outside":
        outside.incl r.rel
      else:
        for cand in unresolvedCandidates(treeAbs, rel, spec):
          outside.incl cand
  result.sort()
  result = result.deduplicate()

func reverseDependencyClosure(modules: seq[string];
                              edges: Table[string, seq[string]];
                              seeds: seq[string]): seq[string] {.raises: [].} =
  var reverse = initTable[string, seq[string]]()
  for consumer in modules:
    for dep in edges.getOrDefault(consumer):
      reverse[dep] = reverse.getOrDefault(dep) & @[consumer]
  var seen = initHashSet[string]()
  var stack = seeds
  while stack.len > 0:
    let cur = stack.pop()
    if cur in seen:
      continue
    seen.incl cur
    for consumer in reverse.getOrDefault(cur):
      if consumer notin seen:
        stack.add consumer
  for k in seen:
    result.add k
  result.sort()

proc scopedIncludeTargets(treeAbs: string; modules: seq[string];
                          files: Table[string, string]): HashSet[string]
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  result = initHashSet[string]()
  for rel in modules:
    for inc in directIncludes(treeAbs, files, rel):
      result.incl inc

const MaxScopedAffectedModules* = 512

proc computeAffectedScope*(baseAbs, candAbs: string; scanRoots, changed: seq[string];
                           maxAffected = MaxScopedAffectedModules):
    tuple[affected: seq[string], baseRoots: seq[string], candRoots: seq[string],
          fallback: string, error: string]
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Scope(G) = Changed(G) ∪ ReverseDependencyClosure(B ∪ G) over both the
  ## include and import graphs of B and G. Any global configuration, toolchain,
  ## baseline or scanner change (and any non-.nim change under a scan root, or a
  ## dependency graph that cannot be parsed deterministically) falls back to the
  ## full-tree scan instead of narrowing the judgment. An empty diff (B == G,
  ## e.g. push/workflow_dispatch on main) is never a free pass: it full-scans.
  if changed.len == 0:
    result.fallback = "empty-diff-full-tree"
    return
  for p in changed:
    let r = scopedFallbackReason(p)
    if r.len > 0:
      result.fallback = r
      return
    if p in ScopedNonCompileExact:
      continue
    for root in scanRoots:
      if p.startsWith(root & "/") and not p.endsWith(".nim"):
        result.fallback = "non-module-change-under-scan-root:" & p
        return
  let modulesB = collectModules(baseAbs, scanRoots)
  let modulesC = collectModules(candAbs, scanRoots)
  if modulesB.len == 0 or modulesC.len == 0:
    result.error = "scan universe is empty in base or candidate tree"
    return
  let filesB = readModuleSources(baseAbs, modulesB)
  let filesC = readModuleSources(candAbs, modulesC)
  var outsideB = initHashSet[string]()
  var outsideC = initHashSet[string]()
  var malformedB = false
  var malformedC = false
  var edgesB = initTable[string, seq[string]]()
  var edgesC = initTable[string, seq[string]]()
  for rel in modulesB:
    edgesB[rel] = directDependencies(baseAbs, filesB, rel, outsideB, malformedB)
  for rel in modulesC:
    edgesC[rel] = directDependencies(candAbs, filesC, rel, outsideC, malformedC)
  if malformedB or malformedC:
    result.fallback = "dependency-graph-unparsed"
    return
  var modSetB = initTable[string, bool]()
  for rel in modulesB: modSetB[rel] = true
  var modSetC = initTable[string, bool]()
  for rel in modulesC: modSetC[rel] = true
  # Changed files that are not scanned modules can still be compile inputs.
  # Only paths that provably never feed `nim check` probes may be ignored
  # (tests/experiments/compliance/tools/.github plus docs). The doc paths read
  # at compile time are pinned in ScopedFallbackExact and fall back earlier. A
  # docs/spec markdown or unpinned proofs/ input not pinned there is narrowed;
  # any scanned module whose code text names its file name is added to the
  # probed scope so the B/G paired probe judges that read instead of forcing a
  # full-tree scan. The audited runtime-only policy records
  # (ScopedRuntimeOnlyExact) and generated runtime metadata
  # (ScopedNonCompileExact) narrow explicitly; the oracle lane's own workflow
  # and toolchain action stay pinned in ScopedFallbackExact, so other .github
  # workflow/action files are CI configuration and not probe compile inputs.
  # Anything else falls back to the full-tree scan instead of being silently
  # out of scope.
  var docSeedsB: seq[string]
  var docSeedsC: seq[string]
  for p in changed:
    let isModule = p in modSetB or p in modSetC
    if isModule:
      continue
    if p in outsideB or p in outsideC:
      result.fallback = "changed-outside-scope-dependency:" & p
      return
    var nonCompile = p.startsWith("docs/") and
                     (not p.startsWith("docs/spec/") or p.endsWith(".md"))
    for pre in ["tests/", "experiments/", "compliance/", "tools/", ".github/"]:
      if p.startsWith(pre):
        nonCompile = true
    if p in ScopedRuntimeOnlyExact or p in ScopedNonCompileExact:
      nonCompile = true
    # proofs/ runtime-only inputs (not pinned above as compile inputs) narrow
    # like docs/spec markdown: the lake project, IR extractors and C shims
    # feed the runtime Lean toolchain, never the `nim check` probes.
    if p.startsWith("proofs/"):
      nonCompile = true
    if nonCompile and (p.startsWith("docs/spec/") or p.startsWith("proofs/")):
      let docName = extractFilename(p)
      for rel in codeTextMentioningModules(filesB, docName):
        if rel notin docSeedsB:
          docSeedsB.add rel
      for rel in codeTextMentioningModules(filesC, docName):
        if rel notin docSeedsC:
          docSeedsC.add rel
    if not nonCompile:
      result.fallback = "non-compile-input-change:" & p
      return
  var seedsB: seq[string]
  var seedsC: seq[string]
  for p in changed:
    if p in modSetB: seedsB.add p
    if p in modSetC: seedsC.add p
  for rel in docSeedsB:
    if rel notin seedsB:
      seedsB.add rel
  for rel in docSeedsC:
    if rel notin seedsC:
      seedsC.add rel
  let accB = reverseDependencyClosure(modulesB, edgesB, seedsB)
  let accC = reverseDependencyClosure(modulesC, edgesC, seedsC)
  var affectedSet = initHashSet[string]()
  for x in accB: affectedSet.incl x
  for x in accC: affectedSet.incl x
  # A near-full reverse closure means the B/G paired probe (B roots + G roots)
  # would be strictly more expensive than the anchored full-tree scan; the
  # full-tree ratchet is the stronger authority, so fall back to it.
  if affectedSet.len > maxAffected:
    result.fallback = "affected-scope-too-large:" & $affectedSet.len & "/" & $modulesC.len
    return
  for k in affectedSet: result.affected.add k
  result.affected.sort()
  let incB = scopedIncludeTargets(baseAbs, modulesB, filesB)
  let incC = scopedIncludeTargets(candAbs, modulesC, filesC)
  for rel in modulesB:
    if rel in affectedSet and rel notin incB:
      result.baseRoots.add rel
  for rel in modulesC:
    if rel in affectedSet and rel notin incC:
      result.candRoots.add rel
  result.baseRoots.sort()
  result.candRoots.sort()

func judgeScopedModules*(base, cand: seq[ModuleProbeResult]):
    tuple[regressed: seq[Regressed], coverageRegressions: seq[string]] {.raises: [].} =
  ## Paired B/G judgment over the same affected root set: compare per-root
  ## violation fingerprints/counts, declaration coverage, and negative
  ## compilation contracts. B is the approved base; G may not increase debt or
  ## lose a contract.
  var bMap = initTable[string, ModuleProbeResult]()
  for m in base: bMap[m.relPath] = m
  var cMap = initTable[string, ModuleProbeResult]()
  for m in cand: cMap[m.relPath] = m
  var keySet = initTable[string, bool]()
  for k in bMap.keys(): keySet[k] = true
  for k in cMap.keys(): keySet[k] = true
  var ordered: seq[string]
  for k in keySet.keys(): ordered.add k
  ordered.sort()
  for rel in ordered:
    let bOut = bMap.getOrDefault(rel)
    let cOut = cMap.getOrDefault(rel)
    for r in judge(cOut.violations, anchorCounts(bOut.violations)):
      result.regressed.add r
    let covMsg = judgeCoverage(cOut.coverage, bOut.coverage)
    if covMsg.len > 0:
      result.coverageRegressions.add rel & ": " & covMsg
    let negAnc = negativeCounts(bOut.negativeContracts)
    let negObs = negativeCounts(cOut.negativeContracts)
    var info = initTable[string, NegativeContract]()
    for n in bOut.negativeContracts: info[n.fingerprint] = n
    for n in cOut.negativeContracts: info[n.fingerprint] = n
    for r in judgeNegativeContracts(negObs, negAnc, info):
      result.regressed.add r
  result.regressed.sort(proc (a, b: Regressed): int {.raises: [].} =
    result = cmp(a.file, b.file)
    if result == 0: result = cmp(ruleId(a.rule), ruleId(b.rule))
    if result == 0: result = cmp(a.fingerprint, b.fingerprint))
  result.coverageRegressions.sort()

func judgeScopedR4*(baseViolations, candViolations: seq[Violation]): seq[Regressed] {.raises: [].} =
  judge(candViolations, anchorCounts(baseViolations))

func scopeClosureDigest*(scanRoots, affected: seq[string]): string {.raises: [].} =
  var hasher = initSha_256()
  hasher.update("axiom.func-first-scope.v1\n")
  hasher.update("roots=" & scanRoots.join(",") & "\n")
  for rel in affected:
    hasher.update(rel & "\n")
  $hasher.digest()

proc buildScopeSummary(mode, fallbackReason, baseCommit, candidateCommit: string;
                       scanRoots, changedFiles, affected, baseRoots, candRoots: seq[string];
                       baseTreeDigest, candTreeDigest, diffDigest, baselineDigest,
                       compilerVersion, verdict: string;
                       baseCoverage, candCoverage: CoverageMetric;
                       moduleCounts: JsonNode;
                       regressed: seq[Regressed];
                       coverageRegressions: seq[string]): JsonNode
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  result = newJObject()
  result["schema"] = %ScopeSummarySchema
  result["mode"] = %mode
  result["fallback_reason"] = %fallbackReason
  result["base_commit"] = %baseCommit
  result["candidate_commit"] = %candidateCommit
  result["base_tree_digest"] = %baseTreeDigest
  result["candidate_tree_digest"] = %candTreeDigest
  result["diff_digest"] = %diffDigest
  result["changed_files"] = jStrArray(changedFiles)
  result["affected_closure_digest"] = %scopeClosureDigest(scanRoots, affected)
  result["affected_modules"] = jStrArray(affected)
  result["base_roots_probed"] = jStrArray(baseRoots)
  result["candidate_roots_probed"] = jStrArray(candRoots)
  result["base_coverage"] = jCoverage(baseCoverage)
  result["candidate_coverage"] = jCoverage(candCoverage)
  result["module_counts"] = moduleCounts
  result["compiler_version"] = %compilerVersion
  result["baseline_sha256"] = %baselineDigest
  result["verdict"] = %verdict
  var regArr = newJArray()
  for r in regressed:
    var o = newJObject()
    o["rule"] = %ruleId(r.rule)
    o["file"] = %r.file
    o["fingerprint"] = %r.fingerprint
    o["observed"] = %r.observed
    o["anchored"] = %r.anchored
    o["detail"] = %r.detail
    regArr.add o
  result["regressions"] = regArr
  result["coverage_regressions"] = jStrArray(coverageRegressions)

proc emitScopeSummary(summary: JsonNode)
    {.raises: [IOError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  log(ScopeSummaryPrefix & $summary)

proc moduleCountsJson(baseMods, candMods: seq[ModuleProbeResult]): JsonNode {.raises: [].} =
  var bMap = initTable[string, ModuleProbeResult]()
  for m in baseMods: bMap[m.relPath] = m
  var cMap = initTable[string, ModuleProbeResult]()
  for m in candMods: cMap[m.relPath] = m
  var keys = initTable[string, bool]()
  for k in bMap.keys(): keys[k] = true
  for k in cMap.keys(): keys[k] = true
  var ordered: seq[string]
  for k in keys.keys(): ordered.add k
  ordered.sort()
  result = newJArray()
  for rel in ordered:
    let bOut = bMap.getOrDefault(rel)
    let cOut = cMap.getOrDefault(rel)
    var entry = newJObject()
    entry["module"] = %rel
    entry["base_coverage"] = jCoverage(bOut.coverage)
    entry["candidate_coverage"] = jCoverage(cOut.coverage)
    entry["base_violations"] = %bOut.violations.len
    entry["candidate_violations"] = %cOut.violations.len
    entry["base_negative_contracts"] = %bOut.negativeContracts.len
    entry["candidate_negative_contracts"] = %cOut.negativeContracts.len
    result.add entry

func buildBatchWrapperSource(probeRel: string; boundary: string): string {.raises: [].} =
  ## A batch wrapper module: emits a boundary marker, imports one standalone
  ## probe module (never `include`s it, so the probe keeps its own module
  ## namespace and isMainModule value), then emits the closing marker.
  "static:\n" &
  "  echo \"" & BatchBeginPrefix & "\", \"" & boundary & "\"\n" &
  "import " & probeRel & "\n" &
  "static:\n" &
  "  echo \"" & BatchEndPrefix & "\", \"" & boundary & "\"\n"

func batchGroups*(count, batchCount: int): seq[seq[int]] {.raises: [].} =
  ## Deterministic contiguous partition of the job list. Jobs stay in probe
  ## order, so a batch sees the same module sequence a standalone run would.
  let k = max(1, min(batchCount, count))
  result = newSeq[seq[int]](k)
  for i in 0 ..< count:
    result[(i * k) div count].add i

func extractProbeSegments*(output, boundary: string):
    tuple[ok: bool, segment: string, reason: string] {.raises: [].} =
  ## Slice the batch output between this probe's BEGIN and END markers. The
  ## segment must contain exactly one BEGIN and one END for the job, in order;
  ## anything else (stdout noise, compile errors, other probes' rows) cannot
  ## be attributed and is rejected unless it sits between matching markers.
  let bMark = BatchBeginPrefix & boundary
  let eMark = BatchEndPrefix & boundary
  let lines = output.splitLines()
  var bIdx = -1
  var eIdx = -1
  var bCount = 0
  var eCount = 0
  for i, line in lines:
    if line == bMark:
      inc bCount
      if bIdx < 0: bIdx = i
    elif line == eMark:
      inc eCount
      if eIdx < 0: eIdx = i
  if bCount != 1 or eCount != 1:
    return (false, "", "boundary marker missing or duplicated")
  if eIdx <= bIdx:
    return (false, "", "boundary markers out of order")
  var segLines: seq[string]
  for i in bIdx + 1 ..< eIdx:
    if lines[i].startsWith(BatchBeginPrefix) or lines[i].startsWith(BatchEndPrefix):
      continue
    segLines.add lines[i]
  (true, segLines.join("\n"), "")

proc startBatchProcess(nimExe: string; args: seq[string];
                       workingDir, outPath: string): Process
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Start a batch `nim check` whose combined stdout/stderr is redirected to a
  ## file instead of a pipe. A batch emits the output of every probe it
  ## imports (hundreds of KB for the full tree), which would fill a pipe
  ## buffer and keep the compiler blocked if the parent only read after exit.
  when defined(posix):
    let cmd = "exec " & quoteShellCommand(@[nimExe] & args) &
              " > " & quoteShell(outPath) & " 2>&1"
    startProcess("/bin/sh", workingDir = workingDir, args = ["-c", cmd],
                 options = {poUsePath})
  else:
    let cmd = quoteShellCommand(@[nimExe] & args) &
              " > " & quoteShell(outPath) & " 2>&1"
    startProcess("cmd", workingDir = workingDir, args = ["/c", cmd],
                 options = {poUsePath})

proc closureNeedsLocalParentPath(treeAbs: string; group: seq[string]): bool
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## True when any module in the job's include closure imports a bare module
  ## that exists only beside that member (not under tree, tree/src or
  ## tree/tools). Standalone probes add the job module's parent directory to
  ## --path; a batch shares one --path list, so such jobs stay standalone.
  for member in group:
    let rel = treeAbs / member
    if not fileExists(rel):
      continue
    let src = readFile(rel)
    let memberDir = parentDir(rel)
    for line in src.splitLines():
      let parsed = parseImportSpecs(line)
      if not parsed.isImport or not parsed.ok:
        continue
      for spec in parsed.specs:
        if spec.len == 0 or '/' in spec or '\\' in spec or spec.startsWith("."):
          continue
        let localCand = memberDir / (spec & ".nim")
        if fileExists(localCand) and
           not fileExists(treeAbs / (spec & ".nim")) and
           not fileExists(treeAbs / "src" / (spec & ".nim")) and
           not fileExists(treeAbs / "tools" / (spec & ".nim")):
          return true
  false

proc runProbesBatched*(treeAbs, nimExe: string; jobs: seq[ProbeJob];
                       groupMap: Table[string, seq[string]];
                       jobsMax: int; timeoutMs: int; batchCount: int;
                       rec: TimingRecorder = nil; tag = "full"): DetailedProbeResult
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Opt-in feasibility executor: group standalone probe modules into a small
  ## number of batch `nim check` processes so shared dependencies are compiled
  ## once per batch instead of once per probe. A batch is accepted only when
  ## every expected probe produced exactly one BEGIN/END boundary pair in
  ## order and its segment passes the same validation as a standalone probe.
  ## Any failure rejects the whole (sub-)batch and discards all its partial
  ## rows; a group with more than one job is bisected deterministically into
  ## two contiguous halves that are retried as independent sub-batches, so
  ## only singleton failures reach the unchanged standalone executor.
  if jobs.len == 0:
    return classifyProbeResults(treeAbs, jobs, groupMap, @[])
  let k = max(1, min(batchCount, jobs.len))
  let probeRoot = parentDir(jobs[0].probeDir)
  for j in jobs:
    if parentDir(j.probeDir) != probeRoot:
      return DetailedProbeResult(indeterminate: true,
        message: "batch executor requires a common probe root",
        aggregate: ProbeResult(indeterminate: true,
          message: "batch executor requires a common probe root"))
  let batchRoot = getTempDir() / ("axiom_func_first_batch_" & $getCurrentProcessId() & "_" &
                                  extractFilename(probeRoot))
  if dirExists(batchRoot):
    removeDir(batchRoot)
  createDir(batchRoot)
  let pkgPaths = injectPackagePaths()
  # A job whose include closure has a bare import that only resolves through the
  # job module's own directory is run standalone: the standalone executor adds
  # that one directory to --path, while a batch can only share one --path set
  # across all its members and must never change import resolution.
  var needsLocal = newSeq[bool](jobs.len)
  for i, j in jobs:
    needsLocal[i] = closureNeedsLocalParentPath(treeAbs, groupMap.getOrDefault(j.relPath))
  # Jobs that need a local parent path are never placed in a batch; they go
  # straight to the standalone fallback set.
  var batchableSlots: seq[int]
  for i in 0 ..< jobs.len:
    if not needsLocal[i]: batchableSlots.add i
  # Pending groups start as the deterministic contiguous partition and grow
  # only by deterministic contiguous bisection of failed groups.
  var pending = batchGroups(batchableSlots.len, k).mapIt(it.mapIt(batchableSlots[it]))
  var pendingHead = 0
  var nextBatchId = 0
  type Running = object
    batch: int
    group: seq[int]
    p: Process
    started: MonoTime
    outPath: string
  var results = newSeq[(int, string)](jobs.len)
  for i in 0 ..< results.len:
    results[i] = (-999, "")
  var running: seq[Running]
  let recOn = rec != nil and rec.enabled
  let wallStart = getMonoTime()
  var callLaunches = 0
  var callMaxRunning = 0
  var callBusyMs = 0
  var callSamples: seq[ProbeSample]
  var callTruncated = false
  template launch(grp: seq[int]) =
    let b = nextBatchId
    inc nextBatchId
    let bDir = batchRoot / ("b" & $b)
    createDir(bDir)
    var rootSrc = ""
    for slot in grp:
      let job = jobs[slot]
      let wname = "w" & $slot
      let spec = extractFilename(job.probeDir) & "/probe"
      writeFile(bDir / (wname & ".nim"), buildBatchWrapperSource(spec, $slot))
      rootSrc.add "import " & wname & "\n"
    let rootPath = bDir / "root.nim"
    writeFile(rootPath, rootSrc)
    var args = oracleFlags(treeAbs, nimExe, pkgPaths, batchRoot / ("cache_b" & $b))
    args.add "--path:" & probeRoot
    args.add "--path:" & bDir
    args.add rootPath
    let outPath = bDir / "batch.log"
    let p = startBatchProcess(nimExe, args, treeAbs, outPath)
    running.add Running(batch: b, group: grp, p: p, started: getMonoTime(),
                        outPath: outPath)
    if recOn:
      inc callLaunches
      if running.len > callMaxRunning:
        callMaxRunning = running.len
  template finishSample(slot: int; code: int) =
    if recOn:
      let dur = (getMonoTime() - running[slot].started).inMilliseconds
      callBusyMs += dur
      if callSamples.len < MaxProbeSamples:
        callSamples.add ProbeSample(idx: running[slot].batch,
          module: "batch:" & $running[slot].batch,
          startOffsetMs: (running[slot].started - wallStart).inMilliseconds,
          durationMs: dur, exitCode: code)
      else:
        callTruncated = true
  proc finishBatch(group: seq[int]; code: int; outp: string) =
    var batchOk = code == 0
    var segments: seq[string]
    if batchOk:
      segments = newSeq[string](group.len)
      for gi, slot in group:
        let (ok, seg, reason) = extractProbeSegments(outp, $slot)
        if not ok:
          batchOk = false
          break
        segments[gi] = seg
    if batchOk:
      # Validate every segment with the same output integrity rules as the
      # standalone classifier before accepting any row from this (sub-)batch.
      for gi, slot in group:
        let validation = validateProbeOutput(segments[gi], toSeq(jobs[slot].owners.keys()))
        if validation.len > 0:
          batchOk = false
          break
    if batchOk:
      for gi, slot in group:
        results[slot] = (0, segments[gi])
    elif group.len > 1:
      # Discard every partial row and bisect deterministically into two
      # contiguous halves; both halves are retried as sub-batches.
      let mid = group.len div 2
      pending.add group[0 ..< mid]
      pending.add group[mid .. ^1]
  try:
    while pendingHead < pending.len or running.len > 0:
      while running.len < max(1, jobsMax) and pendingHead < pending.len:
        let grp = pending[pendingHead]
        inc pendingHead
        launch(grp)
      var progressed = false
      var slot = running.len - 1
      while slot >= 0:
        let code = peekExitCode(running[slot].p)
        if code != -1:
          finishSample(slot, code)
          discard waitForExit(running[slot].p)
          running[slot].p.close()
          let grp = running[slot].group
          let outp = if fileExists(running[slot].outPath):
                       readFile(running[slot].outPath)
                     else:
                       ""
          running.delete(slot)
          finishBatch(grp, code, outp)
          progressed = true
        elif (getMonoTime() - running[slot].started).inMilliseconds > int64(timeoutMs):
          finishSample(slot, -2)
          terminate(running[slot].p)
          discard waitForExit(running[slot].p, 5000)
          running[slot].p.close()
          let grp = running[slot].group
          running.delete(slot)
          # A timed-out group is a failed group: its partial rows are dropped
          # and it is bisected like any other failure. A genuinely hung probe
          # reaches the standalone executor as a singleton with the same
          # per-probe timeout, where it still yields the authoritative
          # indeterminate outcome.
          finishBatch(grp, -2, "")
          progressed = true
        dec slot
      if not progressed and (pendingHead < pending.len or running.len > 0):
        sleep(5)
  finally:
    if recOn:
      let wallMs = (getMonoTime() - wallStart).inMilliseconds
      rec.noteProbeCall(ProbeCall(tag: tag & "_batch", wallMs: wallMs,
        launches: callLaunches, maxRunning: callMaxRunning, jobsMax: jobsMax,
        workersBusyMs: callBusyMs, samplesTruncated: callTruncated,
        samples: callSamples))
    try:
      removeDir(batchRoot)
    except CatchableError:
      discard  # axiom:best-effort(batch scratch cleanup — host temp dir, judgment already complete)
  # Restore every failed singleton (and local-parent job) through the unchanged
  # standalone executor.
  var acceptedSlots: seq[int]
  var acceptedResults: seq[(int, string)]
  var fallbackJobsSeq: seq[ProbeJob]
  for slot in 0 ..< jobs.len:
    if results[slot][0] == -999:
      fallbackJobsSeq.add jobs[slot]
    else:
      acceptedSlots.add slot
      acceptedResults.add results[slot]
  var acceptedResult: DetailedProbeResult
  if acceptedSlots.len > 0:
    var accJobs: seq[ProbeJob]
    var accGroupMap = initTable[string, seq[string]]()
    for slot in acceptedSlots:
      accJobs.add jobs[slot]
      accGroupMap[jobs[slot].relPath] = groupMap.getOrDefault(jobs[slot].relPath)
    let acc = classifyProbeResults(treeAbs, accJobs, accGroupMap, acceptedResults)
    if acc.indeterminate:
      return acc
    acceptedResult = acc
  var fbResult: DetailedProbeResult
  if fallbackJobsSeq.len > 0:
    var fbGroupMap = initTable[string, seq[string]]()
    for j in fallbackJobsSeq:
      fbGroupMap[j.relPath] = groupMap.getOrDefault(j.relPath)
    fbResult = runProbesDetailed(treeAbs, nimExe, fallbackJobsSeq, fbGroupMap,
                                 jobsMax, timeoutMs, rec, tag & "_fallback")
    if fbResult.indeterminate:
      return fbResult
  # Reassemble per-module results in the original job order so the aggregate
  # and per-root outcomes are identical to a standalone run.
  var accIdx = initTable[string, int]()
  for i, slot in acceptedSlots:
    accIdx[jobs[slot].relPath] = i
  var fbIdx = initTable[string, int]()
  for i, m in fbResult.modules:
    fbIdx[m.relPath] = i
  var allViolations: seq[Violation]
  var allNegs: seq[NegativeContract]
  var totalCoverage = CoverageMetric()
  var modules: seq[ModuleProbeResult]
  for j in jobs:
    var m: ModuleProbeResult
    var found = false
    if j.relPath in accIdx:
      m = acceptedResult.modules[accIdx[j.relPath]]
      found = true
    elif j.relPath in fbIdx:
      m = fbResult.modules[fbIdx[j.relPath]]
      found = true
    if not found:
      let msg = "batch result assembly lost job " & j.relPath
      return DetailedProbeResult(indeterminate: true, message: msg,
        aggregate: ProbeResult(indeterminate: true, message: msg))
    modules.add m
    for v in m.violations: allViolations.add v
    for n in m.negativeContracts: allNegs.add n
    totalCoverage.enumerated += m.coverage.enumerated
    totalCoverage.judged += m.coverage.judged
    totalCoverage.poisonContracts += m.coverage.poisonContracts
    totalCoverage.unjudged += m.coverage.unjudged
  allViolations.sortViolations()
  allNegs.sort(proc (a, b: NegativeContract): int {.raises: [].} =
    result = cmp(a.file, b.file)
    if result == 0: result = cmp(a.name, b.name)
    if result == 0: result = cmp(a.fingerprint, b.fingerprint))
  DetailedProbeResult(indeterminate: false,
    aggregate: ProbeResult(indeterminate: false, violations: allViolations,
      negativeContracts: allNegs, coverage: finalizeCoverage(totalCoverage)),
    modules: modules)

func batchCountEnabled*(): int {.raises: [].} =
  ## Opt-in feasibility switch: `AXIOM_FUNC_FIRST_BATCH_COUNT=<n>` with n >= 2
  ## selects the batched executor; unset, empty, invalid or < 2 keeps the
  ## standalone executor (the default and authoritative path).
  let raw = getEnv(BatchEnv)
  if raw.len == 0:
    return 0
  try:
    let n = parseInt(raw)
    if n >= 2: n else: 0
  except ValueError:
    0

proc runProbesWithBatch(treeAbs, nimExe: string; jobs: seq[ProbeJob];
                        groupMap: Table[string, seq[string]];
                        jobsMax: int; timeoutMs: int; batchCount: int;
                        rec: TimingRecorder = nil; tag = "full"): DetailedProbeResult
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if batchCount >= 2:
    runProbesBatched(treeAbs, nimExe, jobs, groupMap, jobsMax, timeoutMs,
                     batchCount, rec, tag)
  else:
    runProbesDetailed(treeAbs, nimExe, jobs, groupMap, jobsMax, timeoutMs, rec, tag)

proc runScopedCheck*(treeAbs, baseTreeAbs, baselinePath, nimExe: string;
                    scanRoots: seq[string]; loaded: BaselineData;
                    scopeChanged, scopeAffected, baseRoots, candRoots: seq[string];
                    baseTreeDigest, candTreeDigest, diffDigest, baselineHashBefore: string;
                    jobsMax, timeoutMs: int;
                    baseCommit, candidateCommit: string;
                    rec: TimingRecorder = nil): int
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if rec != nil:
    rec.mode = "scoped"
    rec.fallbackReason = ""
  defer:
    if rec != nil:
      let total = elapsedMs(rec.t0)
      rec.setPhase("total_before_emit", total)
      emitTimingSummary(rec, total)
  let phaseStart = getMonoTime()
  let modulesB = collectModules(baseTreeAbs, scanRoots)
  let modulesC = collectModules(treeAbs, scanRoots)
  let filesB = readModuleSources(baseTreeAbs, modulesB)
  let filesC = readModuleSources(treeAbs, modulesC)
  if rec != nil:
    rec.setPhase("scoped_collect_and_read", elapsedMs(phaseStart))
  let probeRoot = getTempDir() / ("axiom_func_first_gate_scoped_" & $getCurrentProcessId())
  if dirExists(probeRoot):
    removeDir(probeRoot)
  createDir(probeRoot)
  var resB: DetailedProbeResult
  var resC: DetailedProbeResult
  try:
    createDir(probeRoot / "b")
    createDir(probeRoot / "c")
    let planBStart = getMonoTime()
    let (jobsB, groupMapB) = planProbesForRoots(baseTreeAbs, modulesB, baseRoots, probeRoot / "b", true)
    if rec != nil:
      rec.setPhase("scoped_plan_base", elapsedMs(planBStart))
    resB = runProbesWithBatch(baseTreeAbs, nimExe, jobsB, groupMapB, jobsMax, timeoutMs, batchCountEnabled(), rec, "scoped_base")
    if resB.indeterminate:
      warn("[" & GateId & "] INDETERMINATE: base scoped probe: " & resB.message)
      return 2
    let planCStart = getMonoTime()
    let (jobsC, groupMapC) = planProbesForRoots(treeAbs, modulesC, candRoots, probeRoot / "c", true)
    if rec != nil:
      rec.setPhase("scoped_plan_cand", elapsedMs(planCStart))
    resC = runProbesWithBatch(treeAbs, nimExe, jobsC, groupMapC, jobsMax, timeoutMs, batchCountEnabled(), rec, "scoped_cand")
    if resC.indeterminate:
      warn("[" & GateId & "] INDETERMINATE: candidate scoped probe: " & resC.message)
      return 2
  finally:
    try:
      removeDir(probeRoot)
    except CatchableError:
      discard  # axiom:best-effort(scoped probe scratch cleanup — judgment already complete)
  let afterStart = getMonoTime()
  let after = diffTrees(baseTreeAbs, treeAbs)
  if after.error.len > 0 or after.diffDigest != diffDigest or after.changed != scopeChanged:
    warn("[" & GateId & "] INDETERMINATE: scoped tree changed during compiler probes")
    return 2
  let baselineHashAfter = sha256Hex(readFile(baselinePath))
  if baselineHashAfter != baselineHashBefore:
    warn("[" & GateId & "] INDETERMINATE: baseline changed during compiler probes")
    return 2
  if rec != nil:
    rec.setPhase("scoped_post_probe_verify", elapsedMs(afterStart))
  var affectedB = initTable[string, bool]()
  for rel in scopeAffected: affectedB[rel] = true
  var baseR4: seq[Violation]
  var candR4: seq[Violation]
  for rel in scopeAffected:
    let bSrc = filesB.getOrDefault(rel)
    if bSrc.len > 0:
      for v in findUnapprovedCasts(rel, bSrc): baseR4.add v
    let cSrc = filesC.getOrDefault(rel)
    if cSrc.len > 0:
      for v in findUnapprovedCasts(rel, cSrc): candR4.add v
  baseR4.sortViolations()
  candR4.sortViolations()
  var cmp = judgeScopedModules(resB.modules, resC.modules)
  for r in judgeScopedR4(baseR4, candR4):
    cmp.regressed.add r
  cmp.regressed.sort(proc (a, b: Regressed): int {.raises: [].} =
    result = cmp(a.file, b.file)
    if result == 0: result = cmp(ruleId(a.rule), ruleId(b.rule))
    if result == 0: result = cmp(a.fingerprint, b.fingerprint))
  let candViolationCount = resC.aggregate.violations.len + candR4.len
  let baseViolationCount = resB.aggregate.violations.len + baseR4.len
  log("[" & GateId & "] Compiler: nim " & loaded.compilerVersion)
  log("[" & GateId & "] Scanned roots: " & scanRoots.join(", "))
  log("[" & GateId & "] Scope mode: scoped")
  log("[" & GateId & "] Changed files: " & $scopeChanged.len & " (diff digest " & diffDigest & ")")
  log("[" & GateId & "] Affected modules: " & $scopeAffected.len & " (closure digest " &
      scopeClosureDigest(scanRoots, scopeAffected) & ")")
  log("[" & GateId & "] Base roots probed: " & $resB.modules.len &
      " (scope roots: " & $baseRoots.len & "); candidate roots probed: " &
      $resC.modules.len & " (scope roots: " & $candRoots.len & ")")
  log("[" & GateId & "] Base violations in scope: " & $baseViolationCount &
      "; candidate violations in scope: " & $candViolationCount)
  let verdict = if cmp.regressed.len == 0 and cmp.coverageRegressions.len == 0: "PASS" else: "FAIL"
  let summary = buildScopeSummary("scoped", "", baseCommit, candidateCommit, scanRoots,
    scopeChanged, scopeAffected, baseRoots, candRoots, baseTreeDigest, candTreeDigest,
    diffDigest, baselineHashBefore, loaded.compilerVersion, verdict,
    resB.aggregate.coverage, resC.aggregate.coverage,
    moduleCountsJson(resB.modules, resC.modules), cmp.regressed, cmp.coverageRegressions)
  emitScopeSummary(summary)
  if verdict == "PASS":
    log("[" & GateId & "] PASS: no func-first regression in the affected scope; B/G coverage and negative contracts non-regressing.")
    return 0
  log("[" & GateId & "] FAIL: " & $cmp.regressed.len &
      " func-first regression(s) in scoped judgment, coverage regression: " &
      (if cmp.coverageRegressions.len > 0: "yes" else: "no") & ".")
  for r in cmp.regressed:
    let lines = r.extraLines.mapIt($it).join(", ")
    log("  " & r.file & ":" & lines & ": " & ruleId(r.rule) & " - " & r.detail &
        " (observed " & $r.observed & ", anchored " & $r.anchored & ")")
  for c in cmp.coverageRegressions:
    log("  coverage: " & c)
  1

proc run(treeAbs: string; scanRoots: seq[string]; baselinePath, allowlistPath,
         nimExe: string; jobsMax, timeoutMs: int;
         updateBaseline, verbose: bool; scoped: bool = false;
         baseTreeAbs: string = ""; claimedChangedPath: string = "";
         baseCommit: string = ""; candidateCommit: string = "";
         rec: TimingRecorder = nil): int
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if rec != nil:
    rec.scanRoots = scanRoots
    rec.jobsMax = jobsMax
    rec.mode = if scoped: "scope-pending" else: "full"
  let pCollect = getMonoTime()
  if nimExe.len == 0:
    warn("[" & GateId & "] INDETERMINATE: no Nim compiler found")
    return 2
  let compilerVersion = readCompilerVersion(nimExe)
  if rec != nil:
    rec.setPhase("compiler_version", elapsedMs(pCollect))
  if compilerVersion.len == 0:
    warn("[" & GateId & "] INDETERMINATE: cannot determine compiler version from " & nimExe)
    return 2
  let pModules = getMonoTime()
  let modules = collectModules(treeAbs, scanRoots)
  if rec != nil:
    rec.setPhase("collect_modules", elapsedMs(pModules))
    rec.modulesScanned = modules.len
  if modules.len == 0:
    warn("[" & GateId & "] INDETERMINATE: scan universe is empty: [" &
         scanRoots.join(", ") & "]")
    return 2
  var loaded: BaselineData
  var baselineHashBefore = ""
  if not updateBaseline:
    let pBase = getMonoTime()
    loaded = loadAnchors(baselinePath, compilerVersion, scanRoots)
    if rec != nil:
      rec.setPhase("load_baseline", elapsedMs(pBase))
    if loaded.error.len > 0:
      warn("[" & GateId & "] INDETERMINATE: " & loaded.error)
      warn("[" & GateId & "] Generate it with: func_first_gate --update-baseline")
      return 2
    baselineHashBefore = sha256Hex(readFile(baselinePath))
  var scopeFallback = ""
  var scopeMode = "full"
  var scopeChanged: seq[string]
  var scopeAffected: seq[string]
  var scopeBaseRoots: seq[string]
  var scopeCandRoots: seq[string]
  var scopeBaseTreeDigest = ""
  var scopeCandTreeDigest = ""
  var scopeDiffDigest = ""
  if scoped:
    if updateBaseline:
      warn("[" & GateId & "] INDETERMINATE: --scoped cannot be combined with --update-baseline")
      return 2
    if baseTreeAbs.len == 0:
      warn("[" & GateId & "] INDETERMINATE: --scoped requires --base-tree")
      return 2
    if claimedChangedPath.len == 0:
      warn("[" & GateId & "] INDETERMINATE: --scoped requires --claimed-changed")
      return 2
    let pDiff = getMonoTime()
    let diff = diffTrees(baseTreeAbs, treeAbs)
    if diff.error.len > 0:
      warn("[" & GateId & "] INDETERMINATE: " & diff.error)
      return 2
    scopeChanged = diff.changed
    scopeDiffDigest = diff.diffDigest
    scopeBaseTreeDigest = diff.baseTreeDigest
    scopeCandTreeDigest = diff.candTreeDigest
    let (claimed, claimErr) = loadClaimedChanged(claimedChangedPath)
    if claimErr.len > 0:
      warn("[" & GateId & "] INDETERMINATE: " & claimErr)
      return 2
    let claimProblem = validateClaimedList(claimed, diff.changed)
    if claimProblem.len > 0:
      warn("[" & GateId & "] INDETERMINATE: " & claimProblem)
      return 2
    if rec != nil:
      rec.setPhase("diff_and_claim", elapsedMs(pDiff))
    let pScope = getMonoTime()
    let scope = computeAffectedScope(baseTreeAbs, treeAbs, scanRoots, diff.changed)
    if rec != nil:
      rec.setPhase("scope_decision", elapsedMs(pScope))
    if scope.error.len > 0:
      warn("[" & GateId & "] INDETERMINATE: " & scope.error)
      return 2
    scopeAffected = scope.affected
    scopeBaseRoots = scope.baseRoots
    scopeCandRoots = scope.candRoots
    scopeFallback = scope.fallback
    if scopeFallback.len > 0:
      scopeMode = "full-fallback"
      # The summary reports what was actually judged: every scanned module.
      scopeAffected = modules
      warn("[" & GateId & "] scoped mode falling back to full-tree scan: " & scopeFallback)
    else:
      if rec != nil:
        rec.mode = "scoped"
        rec.fallbackReason = ""
      return runScopedCheck(treeAbs, baseTreeAbs, baselinePath, nimExe, scanRoots,
        loaded, scopeChanged, scopeAffected, scopeBaseRoots, scopeCandRoots,
        scopeBaseTreeDigest, scopeCandTreeDigest, scopeDiffDigest, baselineHashBefore,
        jobsMax, timeoutMs, baseCommit, candidateCommit, rec)
  if rec != nil:
    rec.mode = scopeMode
    rec.fallbackReason = scopeFallback
  defer:
    if rec != nil:
      let total = elapsedMs(rec.t0)
      rec.setPhase("total_before_emit", total)
      emitTimingSummary(rec, total)
  let pSources = getMonoTime()
  let sources = readModuleSources(treeAbs, modules)
  let treeDigest = computeTreeDigestFromSources(modules, sources)
  let head = sourceHead(treeAbs)
  if rec != nil:
    rec.setPhase("read_sources_and_digest", elapsedMs(pSources))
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
    let pPlan = getMonoTime()
    let (jobs, groupMap) = planProbes(treeAbs, modules, probeRoot)
    rootsProbed = jobs.len
    zeroCandidateRoots = jobs.countIt(it.candidateCount == 0)
    if rec != nil:
      rec.setPhase("plan_probes", elapsedMs(pPlan))
      rec.rootsProbed = rootsProbed
      rec.zeroCandidateRoots = zeroCandidateRoots
      rec.fragments = modules.len - rootsProbed
    let pRun = getMonoTime()
    let detailed = runProbesWithBatch(treeAbs, nimExe, jobs, groupMap, jobsMax, timeoutMs, batchCountEnabled(), rec, "full")
    let res = detailed.aggregate
    if rec != nil:
      rec.setPhase("run_probes", elapsedMs(pRun))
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
    if scoped:
      let summary = buildScopeSummary(scopeMode, scopeFallback, baseCommit,
        candidateCommit, scanRoots, scopeChanged, scopeAffected, scopeBaseRoots,
        scopeCandRoots, scopeBaseTreeDigest, scopeCandTreeDigest, scopeDiffDigest,
        baselineHashBefore, compilerVersion, "PASS", loaded.coverage, coverage,
        newJArray(), regressed, @[])
      emitScopeSummary(summary)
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
  if scoped:
    var covMsgs: seq[string]
    if coverageRegression.len > 0:
      covMsgs.add coverageRegression
    let summary = buildScopeSummary(scopeMode, scopeFallback, baseCommit,
      candidateCommit, scanRoots, scopeChanged, scopeAffected, scopeBaseRoots,
      scopeCandRoots, scopeBaseTreeDigest, scopeCandTreeDigest, scopeDiffDigest,
      baselineHashBefore, compilerVersion, "FAIL", loaded.coverage, coverage,
      newJArray(), regressed, covMsgs)
    emitScopeSummary(summary)
  return 1

proc main(): int
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  var updateBaseline = false
  var verbose = false
  var scoped = false
  var tree = ""
  var baseTree = ""
  var claimedChanged = ""
  var baseCommit = ""
  var candidateCommit = ""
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
    elif arg.startsWith("--base-tree="):
      baseTree = arg["--base-tree=".len .. ^1]
    elif arg.startsWith("--claimed-changed="):
      claimedChanged = arg["--claimed-changed=".len .. ^1]
    elif arg.startsWith("--base-commit="):
      baseCommit = arg["--base-commit=".len .. ^1]
    elif arg.startsWith("--candidate-commit="):
      candidateCommit = arg["--candidate-commit=".len .. ^1]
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
      of "--scoped": scoped = true
      of "--tree":
        if i + 1 >= params.len:
          warn("[" & GateId & "] --tree requires a path argument")
          return 2
        inc i
        tree = params[i]
      of "--base-tree":
        if i + 1 >= params.len:
          warn("[" & GateId & "] --base-tree requires a path argument")
          return 2
        inc i
        baseTree = params[i]
      of "--claimed-changed":
        if i + 1 >= params.len:
          warn("[" & GateId & "] --claimed-changed requires a path argument")
          return 2
        inc i
        claimedChanged = params[i]
      of "--base-commit":
        if i + 1 >= params.len:
          warn("[" & GateId & "] --base-commit requires a value")
          return 2
        inc i
        baseCommit = params[i]
      of "--candidate-commit":
        if i + 1 >= params.len:
          warn("[" & GateId & "] --candidate-commit requires a value")
          return 2
        inc i
        candidateCommit = params[i]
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
        warn("Usage: func_first_gate [--check | --update-baseline] [--tree <path>] [--scan-root <path>]... [--baseline <path>] [--unjudgeable-allowlist <path>] [--nim <exe>] [--jobs <n>] [--timeout <ms>] [--scoped --base-tree <path> --claimed-changed <path> [--base-commit <sha>] [--candidate-commit <sha>]]")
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
  var baseTreeAbs = ""
  if scoped:
    if baseTree.len == 0:
      warn("[" & GateId & "] INDETERMINATE: --scoped requires --base-tree")
      return 2
    baseTreeAbs = if baseTree.isAbsolute: normalizedPath(baseTree)
                  else: normalizedPath(cwd / baseTree)
    if not dirExists(baseTreeAbs):
      warn("[" & GateId & "] INDETERMINATE: base tree does not exist or is not a directory: " & baseTree)
      return 2
    if claimedChanged.len > 0 and not claimedChanged.isAbsolute:
      claimedChanged = cwd / claimedChanged
  var timing = newTimingRecorder(timingEnabled(), jobsMax)
  run(treeAbs, canonicalRoots, baselinePath, allowlistPath, nimExe, jobsMax,
      timeoutMs, updateBaseline, verbose, scoped, baseTreeAbs, claimedChanged,
      baseCommit, candidateCommit, timing)

when isMainModule:
  quit(main())

{.pop.}
