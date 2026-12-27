## pre_pr_preflight.nim -- local, advisory, pre-PR preflight for the checks that
## historically forced push/fix/merge-queue re-entry cycles (docs nlid rework,
## workflow lint, closure reanchor, callee pin rotation).
##
## NOT a gate, NOT wired into CI, NOT a required check and NOT an authority:
## GitHub merge queue + required contexts + the B-owned judge remain the only
## admission authority. This tool only re-runs locally, before opening a PR,
## the deterministic checks that CI also runs.
##
## STATUS MODEL (no ambiguity between a missing tool and a skipped check):
##   required checks are implemented natively here (no external tool can be
##   missing) EXCEPT `nlid`, which needs the pinned franc-min runtime and a
##   committed range:
##     - a required check whose tool/input is missing, or that cannot be judged
##       for a missing prerequisite, is FAIL with the reason (never a pass)
##     - an explicitly optional delegated check whose tool is missing is
##       SKIPPED_OPTIONAL; the overall verdict is then PASS_WITH_OPTIONAL_SKIP,
##       never a plain PASS
##     - a check that ran but produced no verdict is UNKNOWN (exit 2)
##
## CHECKS
##   whitespace              git diff --check <range>                       required
##   forbidden-extension     new non-allowlisted files (Language Ban)       required
##   closure-anchor          config/trusted_checker_closure.json records    required
##                           match the effective blob of every member
##   callee-pin              admission-gate-v2.yml callee pin is a commit,  required
##                           its callee blob == the callee blob at HEAD, and
##                           it is an ancestor of HEAD
##   check-nim-theater       bin/check_nim_theater (compiled into a temp   required
##                           dir when not built) over src/ tests/ tools/
##                           with tools/ci/nim_theater_allowlist.json; a
##                           missing binary, allowlist, or compiler is FAIL
##   docs-text               docs_text_preflight.py rules (synthetic cache   required
##                           key, long hex near key words, nlid low-prose)
##   nlid                    publication_script_eval --dimension nlid       required when
##                           (the exact CI evaluator + policy + glossary)     prose changed
##   reanchor-pin            bin/reanchor_pin --ref HEAD (full derivation)  optional
##   workflow-shell          tools/ci/validate_workflow_shell.sh            optional
##   workflow-poison-jq      poison-lint + jq-contract workflow tests       optional
##   script-scan             bin/preflight_script_scan                      optional
##
## Usage:
##   pre_pr_preflight [--base-ref <ref>] [--repo-root <dir>] [--committed]
##                    [--nlid-vsi <path>] [--nlid-root <dir>] [--json <path>]
##
##   --base-ref <ref>  Base ref (default origin/main). Working-tree mode diffs
##                     <base> against the working tree; --committed diffs
##                     <base>...HEAD (what a PR shows).
##   --committed       Judge committed changes only (required for nlid).
##   --nlid-vsi        publication_script_eval binary (default: env
##                     AXIOM_NLID_VSI, then bin/vsi_nlid, then build/vsi_nlid).
##   --nlid-root       Directory holding the pinned nlid runtime: run-nlid,
##                     node_modules/franc-min/data.js, entities.json (default:
##                     env AXIOM_NLID_ROOT).
##   --json <path>     Optional machine-readable report.
##
## Verdicts: PASS / PASS_WITH_OPTIONAL_SKIP / FAIL / UNKNOWN.
## Exit: 0 PASS or PASS_WITH_OPTIONAL_SKIP, 1 FAIL, 2 UNKNOWN (or input error).

import std/[algorithm, json, os, osproc, parseopt, strutils, tables]
import core/trusted/layer_declaration

axiomLayer "tools"

const
  ToolName = "pre_pr_preflight"
  ExitPass = 0
  ExitFail = 1
  ExitUnknown = 2
  DefaultBaseRef = "origin/main"
  ClosureDocPath = "config/trusted_checker_closure.json"
  AdmissionGatePath = ".github/workflows/admission-gate-v2.yml"
  CalleeFileRel = ".github/workflows/runner-pool-acceptance.yml"
  CalleeNeedle = "runner-pool-acceptance.yml@"
  TheaterAllowlistPath = "tools/ci/nim_theater_allowlist.json"
  TheaterSourcePath = "tools/ci/check_nim_theater.nim"
  TheaterScanPaths = ["src/", "tests/", "tools/"]
  PolicyPath = "compliance/policy/script-scan-policy.yml"
  GlossaryPath = "data/translation_lineage/glossary-en-v1.yml"
  ProseSuffixes = [".md", ".mdx", ".txt", ".rst", ".adoc"]
  # language_ban_gate.nim AllowedExtensions / AllowedPrefixes / AllowedExact
  AllowedExtensions = ["nim", "lean", "md", "toml", "nims", "lock", "feature",
    "json", "yaml", "yml", "gitignore", "gitattributes", "editorconfig",
    "nimble"]
  AllowedPrefixes = ["vendor/", ".", "LICENSE", "README", "lakefile",
    "lean-toolchain"]
  AllowedExact = ["Makefile", "lean-toolchain", "Dockerfile.build",
    "logs/bypass_audit.jsonl", "bin/sync-branch", "bin/sync-main-worktree",
    "data/expected_invariant_hash.txt"]

type
  Status* = enum
    stPass
    stFail
    stSkippedOptional
    stNotApplicable
    stUnknown

  CheckResult* = object
    name*: string
    status*: Status
    detail*: string
    required*: bool

  Inputs = object
    baseRef: string
    repoRoot: string
    committed: bool
    nlidVsi: string
    nlidRoot: string
    jsonPath: string

  NlidRuntime = object
    vsi: string
    root: string

# ---------------------------------------------------------------------------
# Pure helpers (unit-tested in tests/ci/test_pre_pr_preflight.nim)
# ---------------------------------------------------------------------------

func isHexChar(c: char): bool = c in {'0'..'9', 'a'..'f', 'A'..'F'}

func isHexRun(s: string, a, b: int): bool =
  ## True when s[a ..< b] is a non-empty hex run.
  if b <= a: return false
  for i in a ..< b:
    if not isHexChar(s[i]): return false
  true

func hasSyntheticCacheKey*(line: string): bool =
  ## docs_text_preflight.py CACHE_KEY_RE: axiom-b-<40hex>-<64hex>.
  const prefix = "axiom-b-"
  var i = 0
  while true:
    let p = line.find(prefix, i)
    if p < 0: return false
    let h1 = p + prefix.len
    if h1 + 40 < line.len and isHexRun(line, h1, h1 + 40) and
       line[h1 + 40] == '-' and h1 + 41 + 64 <= line.len and
       isHexRun(line, h1 + 41, h1 + 41 + 64):
      return true
    i = p + 1

func isWordChar(c: char): bool =
  c in {'a'..'z', 'A'..'Z', '0'..'9', '_'}

func containsWordCI*(line, word: string): bool =
  ## Case-insensitive whole-word search (KEYWORD_RE words, RISK_MARK PASS).
  let l = line.toLowerAscii
  let w = word.toLowerAscii
  var i = 0
  while true:
    let p = l.find(w, i)
    if p < 0: return false
    let beforeOk = p == 0 or not isWordChar(l[p - 1])
    let after = p + w.len
    let afterOk = after >= l.len or not isWordChar(l[after])
    if beforeOk and afterOk: return true
    i = p + 1

func hasLongHexNearKeyword*(line: string): bool =
  ## docs_text_preflight.py: a >=20-char hex run next to a key/cache word.
  var hasKey = false
  for w in ["key", "keys", "cache", "token", "secret"]:
    if containsWordCI(line, w):
      hasKey = true
      break
  if not hasKey: return false
  var i = 0
  while i < line.len:
    if isHexChar(line[i]):
      var j = i
      while j < line.len and isHexChar(line[j]): inc j
      if j - i >= 20: return true
      i = j
    else:
      inc i
  false

func stripInlineCode(s: string): string =
  ## Remove `...` spans (INLINE_CODE_RE.sub("", line)).
  result = ""
  var inCode = false
  for c in s:
    if c == '`':
      inCode = not inCode
    elif not inCode:
      result.add(c)

func countAsciiWords*(s: string): int =
  ## WORD_RE = [A-Za-z]{2,}
  var i = 0
  while i < s.len:
    if s[i] in {'a'..'z', 'A'..'Z'}:
      var j = i
      while j < s.len and s[j] in {'a'..'z', 'A'..'Z'}: inc j
      if j - i >= 2: inc result
      i = j
    else:
      inc i

func nlidRisk*(line: string): bool =
  ## docs_text_preflight.py nlid_risk: stripped prose < 20 chars is never a
  ## risk; <= 6 ASCII words plus a status mark is (seen: qug misclassification).
  let stripped = stripInlineCode(line).strip()
  if stripped.len < 20: return false
  if countAsciiWords(stripped) > 6: return false
  if containsWordCI(stripped, "PASS"): return true
  for mark in ["\xe2\x86\x92", "\xe2\x9c\x85", "\xe2\x9d\x8c"]:
    if mark in stripped: return true
  false

func isProsePath*(p: string): bool =
  let l = p.toLowerAscii
  for suf in ProseSuffixes:
    if l.endsWith(suf): return true
  false

func isDocSurface*(p: string): bool =
  p.startsWith("docs/") or isProsePath(p)

func extOf*(path: string): string =
  let slash = max(path.rfind('/'), path.rfind('\\'))
  let dot = path.rfind('.')
  if dot < 0 or dot < slash + 1: return ""
  path[dot + 1 .. ^1].toLowerAscii

func isBannedNewFile*(path: string): bool =
  ## Mirrors language_ban_gate.isBanned for a newly ADDED path (git index
  ## paths use '/'). True when the file is forbidden as new source.
  if path.len == 0: return false
  for pre in AllowedPrefixes:
    if path.startsWith(pre): return false
  let bn = path.split('/')[^1]
  for exact in AllowedExact:
    if bn == exact: return false
  let ext = extOf(path)
  if ext == "rs":
    return not (path.startsWith("src/frontend/rust/") or
                path.startsWith("tests/fixtures/rust/"))
  if ext.len > 0 and ext in AllowedExtensions: return false
  true

func parseCalleePin*(admissionGateYaml: string): string =
  ## Extract the 40-hex callee pin of runner-pool-acceptance.yml from the
  ## `uses:` line of admission-gate-v2.yml. Empty when absent/malformed.
  for raw in admissionGateYaml.splitLines():
    let t = raw.strip()
    if not t.startsWith("#") and CalleeNeedle in t and "uses:" in t:
      let idx = t.find(CalleeNeedle)
      var sha = ""
      var i = idx + CalleeNeedle.len
      while i < t.len and isHexChar(t[i]):
        sha.add(t[i])
        inc i
      if sha.len == 40: return sha
  ""

type
  ClosureEntry* = object
    path*: string
    sha*: string

proc parseClosureDoc*(docText: string): seq[ClosureEntry] =
  ## Parse trustedCheckerTreeClosure { path: { mode, type, sha } }.
  result = @[]
  try:
    let j = parseJson(docText)
    if j.kind != JObject or not j.hasKey("trustedCheckerTreeClosure"): return
    let c = j["trustedCheckerTreeClosure"]
    if c.kind != JObject: return
    for k, v in c:
      if v.kind == JObject and v.hasKey("sha") and v["sha"].kind == JString:
        result.add ClosureEntry(path: k, sha: v["sha"].getStr)
  except CatchableError: # axiom:best-effort(unparseable closure document is reported by the caller as zero entries, which closure-anchor turns into FAIL)
    discard
  result.sort(proc(a, b: ClosureEntry): int = cmp(a.path, b.path))

func closureDrift*(doc: seq[ClosureEntry];
                   effectiveBlob: Table[string, string]): seq[string] =
  ## Members whose recorded sha differs from the effective blob at the tree
  ## being judged (absent from the effective table is not drift here).
  result = @[]
  for e in doc:
    let actual = effectiveBlob.getOrDefault(e.path, "")
    if actual.len > 0 and actual != e.sha:
      result.add e.path

func theaterFindingLines*(output: string): seq[string] =
  ## check_nim_theater prints `<path>:<line>: [<rule>] <message>` per finding
  ## and a trailing `FAIL: N theater pattern(s) detected`. Keep only the
  ## finding lines so the preflight detail names the file and rule.
  result = @[]
  for raw in output.splitLines():
    let t = raw.strip()
    if t.len == 0 or t.startsWith("PASS:") or t.startsWith("FAIL:"):
      continue
    if ": [" in t and "] " in t:
      result.add t

func theaterVerdict*(exitCode: int, findings: seq[string]): Status =
  ## Mirrors the CI Makefile target: exit 0 is PASS, exit 1 is FAIL. A PASS
  ## exit with finding lines (unexpected output) is still a failure because
  ## the scanner contract says zero findings on exit 0.
  if exitCode == 0 and findings.len == 0: stPass
  elif exitCode == 1 or findings.len > 0: stFail
  else: stUnknown

func overallVerdict*(checks: openArray[CheckResult]): string =
  ## PASS requires every required check PASS/NOT_APPLICABLE and no UNKNOWN.
  ## Optional skips yield PASS_WITH_OPTIONAL_SKIP. Any required check that
  ## failed, could not run (missing tool/input), or produced no verdict is
  ## never a pass.
  var optSkip = false
  var sawUnknown = false
  var sawFail = false
  for c in checks:
    case c.status
    of stFail:
      sawFail = true
    of stUnknown:
      sawUnknown = true
    of stSkippedOptional:
      if c.required: sawFail = true
      else: optSkip = true
    of stNotApplicable:
      if c.required: sawFail = true
    of stPass:
      discard
  if sawFail: "FAIL"
  elif sawUnknown: "UNKNOWN"
  elif optSkip: "PASS_WITH_OPTIONAL_SKIP"
  else: "PASS"

func verdictExit*(verdict: string): int =
  case verdict
  of "PASS", "PASS_WITH_OPTIONAL_SKIP": ExitPass
  of "FAIL": ExitFail
  else: ExitUnknown

# ---------------------------------------------------------------------------
# Process helpers
# ---------------------------------------------------------------------------

type RunResult = tuple[output: string, exitCode: int]

proc runCmd(cmd: string): RunResult =
  try:
    let r = execCmdEx(cmd, options = {poUsePath, poStdErrToStdOut})
    (r.output, r.exitCode)
  except CatchableError: # axiom:best-effort(a process that cannot be spawned is reported as exit code 127 and every caller fails closed on it)
    ("", 127)

proc git(repo: string, args: string): RunResult =
  runCmd("git -C " & quoteShell(repo) & " " & args)

proc gitOut(repo: string, args: string): string =
  let r = git(repo, args)
  if r.exitCode == 0: r.output.strip() else: ""

proc shortDetail(s: string, maxLen = 300): string =
  let t = s.strip().replace("\r", "")
  if t.len <= maxLen: t
  else: t[0 ..< maxLen] & "..."

proc which(tool: string): string =
  let probe = if defined(windows): "where " & tool else: "command -v " & tool
  let r = runCmd(probe)
  if r.exitCode != 0: return ""
  for ln in r.output.splitLines():
    let l = ln.strip()
    if l.len > 0: return l
  ""

# ---------------------------------------------------------------------------
# Diff parsing
# ---------------------------------------------------------------------------

type
  DiffEntry = object
    status: string
    path: string

proc diffRange(inputs: Inputs, base: string): string =
  if inputs.committed: base & "...HEAD" else: base

proc nameStatus(inputs: Inputs, base: string): seq[DiffEntry] =
  ## git diff --name-status --diff-filter=AMR for the selected mode.
  ## Working-tree mode `git diff <base>` compares base against the working tree
  ## (commits + staged + unstaged); committed mode `base...HEAD` is the PR diff.
  result = @[]
  let r = git(inputs.repoRoot, "--no-pager diff --name-status --diff-filter=AMR " &
              quoteShell(diffRange(inputs, base)))
  for ln in r.output.splitLines():
    let t = ln.strip()
    if t.len == 0: continue
    let parts = t.split('\t')
    if parts.len >= 2:
      let p = parts[^1]
      if p.len > 0: result.add DiffEntry(status: parts[0], path: p)

proc addedPaths(entries: seq[DiffEntry]): seq[string] =
  result = @[]
  for e in entries:
    if e.status.startsWith("A"):
      result.add e.path

proc changedPaths(entries: seq[DiffEntry]): seq[string] =
  result = @[]
  for e in entries: result.add e.path

proc addedLinesFor(path, diffText: string): seq[string] =
  ## Added lines of one path from a unified=0 diff.
  result = @[]
  var cur = ""
  for raw in diffText.splitLines():
    if raw.startsWith("+++ "):
      let t = raw[4.. ^1]
      cur = if t.startsWith("b/"): t[2.. ^1] else: t
      continue
    if raw.startsWith("---") or raw.startsWith("@@") or raw.startsWith("diff --git"):
      continue
    if raw.startsWith("+") and cur == path:
      result.add raw[1.. ^1]

# ---------------------------------------------------------------------------
# Checks
# ---------------------------------------------------------------------------

proc checkWhitespace(inputs: Inputs, base: string): CheckResult =
  result = CheckResult(name: "whitespace", required: true)
  let r = git(inputs.repoRoot, "--no-pager diff --check " & quoteShell(diffRange(inputs, base)))
  if r.exitCode == 0:
    result.status = stPass
  else:
    result.status = stFail
    result.detail = shortDetail(r.output)

proc checkForbiddenExtensions(inputs: Inputs, entries: seq[DiffEntry]): CheckResult =
  result = CheckResult(name: "forbidden-extension", required: true)
  var bad: seq[string] = @[]
  for p in addedPaths(entries):
    if isBannedNewFile(p): bad.add p
  if bad.len == 0:
    result.status = stPass
  else:
    result.status = stFail
    result.detail = "new non-allowlisted file(s): " & bad.join(", ") &
      " (Language Ban: new .sh/.py/.js are banned; write Nim)"

proc effectiveBlobs(inputs: Inputs): Table[string, string] =
  ## HEAD tree blobs, overridden in working-tree mode by the worktree blob for
  ## paths that differ from HEAD (so an uncommitted reanchor is judged
  ## consistently). Filters are applied the same way git add does.
  result = initTable[string, string]()
  let ls = git(inputs.repoRoot, "ls-tree -r HEAD")
  if ls.exitCode == 0:
    for ln in ls.output.splitLines():
      let tab = ln.find('\t')
      if tab < 0: continue
      let meta = ln[0 ..< tab].splitWhitespace()
      if meta.len == 3 and meta[1] == "blob":
        result[ln[tab + 1 .. ^1]] = meta[2]
  if inputs.committed: return
  let st = git(inputs.repoRoot, "status --porcelain=v1")
  if st.exitCode != 0: return
  for ln in st.output.splitLines():
    if ln.len < 4: continue
    var p = ln[3.. ^1]
    if " -> " in p: p = p.split(" -> ")[^1]
    if p.len == 0: continue
    let full = inputs.repoRoot / p
    if dirExists(full):
      result.del(p)
    elif fileExists(full):
      let h = gitOut(inputs.repoRoot, "hash-object --path=" & quoteShell(p) &
                     " " & quoteShell(full))
      if h.len == 40: result[p] = h
    else:
      result.del(p)

proc checkClosureAnchor(inputs: Inputs): CheckResult =
  result = CheckResult(name: "closure-anchor", required: true)
  let docPath = inputs.repoRoot / ClosureDocPath
  if not fileExists(docPath):
    result.status = stFail
    result.detail = ClosureDocPath & " missing"
    return
  let doc = parseClosureDoc(readFile(docPath))
  if doc.len == 0:
    result.status = stFail
    result.detail = ClosureDocPath & " has no trustedCheckerTreeClosure entries"
    return
  let blobs = effectiveBlobs(inputs)
  let drift = closureDrift(doc, blobs)
  if drift.len == 0:
    result.status = stPass
    result.detail = $doc.len & " members anchored"
  else:
    result.status = stFail
    result.detail = "closure drift (recorded sha != blob): " &
      drift[0 ..< min(8, drift.len)].join(", ") &
      " (run reanchor_pin --ref HEAD --write and commit)"

proc checkCalleePin(inputs: Inputs): CheckResult =
  result = CheckResult(name: "callee-pin", required: true)
  let gatePath = inputs.repoRoot / AdmissionGatePath
  if not fileExists(gatePath):
    result.status = stFail
    result.detail = AdmissionGatePath & " missing"
    return
  let pin = parseCalleePin(readFile(gatePath))
  if pin.len == 0:
    result.status = stFail
    result.detail = "callee pin not found in " & AdmissionGatePath
    return
  let typ = gitOut(inputs.repoRoot, "cat-file -t " & pin)
  if typ != "commit":
    result.status = stFail
    result.detail = "pin " & pin & " is not a local commit object (type='" & typ & "')"
    return
  let pinBlob = gitOut(inputs.repoRoot, "rev-parse " & pin & ":" & CalleeFileRel)
  let blobs = effectiveBlobs(inputs)
  let effBlob = blobs.getOrDefault(CalleeFileRel, "")
  if pinBlob.len != 40 or effBlob.len != 40 or pinBlob != effBlob:
    result.status = stFail
    result.detail = "callee pin " & pin & " blob " & pinBlob[0 ..< min(10, pinBlob.len)] &
      " != " & CalleeFileRel & " blob " & effBlob[0 ..< min(10, effBlob.len)] &
      " (rotate the admission-gate-v2.yml pin to the callee commit in the same PR)"
    return
  let anc = git(inputs.repoRoot, "merge-base --is-ancestor " & pin & " HEAD")
  if anc.exitCode != 0:
    result.status = stFail
    result.detail = "callee pin " & pin & " is not an ancestor of HEAD"
    return
  result.status = stPass
  result.detail = pin

proc theaterBinary(inputs: Inputs, how: var string, tmpDir: var string): string =
  ## Locate bin/check_nim_theater, else compile tools/ci/check_nim_theater.nim
  ## into a private temp directory (never writes into the worktree). Returns
  ## an empty string with the reason in `how` when the tool cannot be
  ## produced; the caller reports that as a required-check FAIL.
  for cand in [inputs.repoRoot / "bin/check_nim_theater", inputs.repoRoot / "bin/check_nim_theater.exe"]:
    if fileExists(cand):
      how = "bin/check_nim_theater"
      return cand
  let src = inputs.repoRoot / TheaterSourcePath
  if not fileExists(src):
    how = TheaterSourcePath & " missing and bin/check_nim_theater not built"
    return ""
  let nimBin = which("nim")
  if nimBin.len == 0:
    how = "bin/check_nim_theater not built and nim compiler not on PATH"
    return ""
  tmpDir = getTempDir() / ("pre_pr_preflight_theater_" & $getCurrentProcessId())
  try:
    createDir(tmpDir)
  except CatchableError: # axiom:best-effort(a temp dir that cannot be created makes the compile step fail closed with no binary)
    discard
  let outBin = tmpDir / (when defined(windows): "check_nim_theater.exe" else: "check_nim_theater")
  let cmd = "cd " & quoteShell(inputs.repoRoot) & " && " & quoteShell(nimBin) &
    " c --hints:off --skipParentCfg --skipProjCfg --skipUserCfg --noNimblePath" &
    " --path:src --path:tools --nimcache:" & quoteShell(tmpDir / "nimcache") &
    " -o:" & quoteShell(outBin) & " " & TheaterSourcePath & " 2>&1"
  let r = runCmd(cmd)
  if r.exitCode != 0 or not fileExists(outBin):
    how = "compile of " & TheaterSourcePath & " failed: " & shortDetail(r.output, 200)
    return ""
  how = "compiled from " & TheaterSourcePath
  return outBin

proc checkNimTheater(inputs: Inputs): CheckResult =
  result = CheckResult(name: "check-nim-theater", required: true)
  if not fileExists(inputs.repoRoot / TheaterAllowlistPath):
    result.status = stFail
    result.detail = "required allowlist missing: " & TheaterAllowlistPath
    return
  var how = ""
  var tmpDir = ""
  let bin = theaterBinary(inputs, how, tmpDir)
  if bin.len == 0:
    result.status = stFail
    result.detail = "required tool missing: " & how
    return
  let cmd = "cd " & quoteShell(inputs.repoRoot) & " && " & quoteShell(bin) &
    " --allowlist " & quoteShell(TheaterAllowlistPath) & " " &
    TheaterScanPaths.join(" ")
  let r = runCmd(cmd)
  if tmpDir.len > 0:
    try:
      removeDir(tmpDir)
    except CatchableError: # axiom:best-effort(the temp compile dir is disposable; a failed cleanup never changes the verdict)
      discard
  let findings = theaterFindingLines(r.output)
  result.status = theaterVerdict(r.exitCode, findings)
  case result.status
  of stPass:
    result.detail = "clean (" & how & ")"
  of stFail:
    if findings.len > 0:
      result.detail = $findings.len & " finding(s): " &
        findings[0 ..< min(4, findings.len)].join(" | ")
    else:
      result.detail = "exit " & $r.exitCode & ": " & shortDetail(r.output, 200)
  else:
    result.detail = "exit " & $r.exitCode & ": " & shortDetail(r.output, 160)

proc checkDocsText(inputs: Inputs, entries: seq[DiffEntry], base: string): CheckResult =
  result = CheckResult(name: "docs-text", required: true)
  let diffText = git(inputs.repoRoot, "--no-pager diff --unified=0 --no-color " &
                     quoteShell(diffRange(inputs, base))).output
  var errors: seq[string] = @[]
  var warnings: seq[string] = @[]
  for e in entries:
    if not isDocSurface(e.path): continue
    for line in addedLinesFor(e.path, diffText):
      if hasSyntheticCacheKey(line):
        errors.add e.path & ": synthetic cache key (may trip generic-api-key)"
        continue
      if hasLongHexNearKeyword(line):
        errors.add e.path & ": >=20-hex value next to a key/cache word"
      if isProsePath(e.path) and nlidRisk(line):
        warnings.add e.path & ": low-prose status/inline-code line may be misclassified by nlid"
  if errors.len > 0 or warnings.len > 0:
    let all = errors & warnings
    result.status = stFail
    result.detail = all[0 ..< min(6, all.len)].join(" | ")
  else:
    result.status = stPass

proc nlidDefaults(inputs: Inputs): NlidRuntime =
  result.vsi = inputs.nlidVsi
  if result.vsi.len == 0: result.vsi = getEnv("AXIOM_NLID_VSI")
  if result.vsi.len == 0:
    for cand in [inputs.repoRoot / "bin/vsi_nlid", inputs.repoRoot / "build/vsi_nlid"]:
      if fileExists(cand): result.vsi = cand
  result.root = inputs.nlidRoot
  if result.root.len == 0: result.root = getEnv("AXIOM_NLID_ROOT")

proc checkNlid(inputs: Inputs, entries: seq[DiffEntry], baseRef: string): CheckResult =
  result = CheckResult(name: "nlid", required: true)
  var proseChanged = false
  for p in changedPaths(entries):
    if isProsePath(p): proseChanged = true
  if not proseChanged:
    result.status = stPass
    result.detail = "no prose path changed"
    return
  if not inputs.committed:
    result.status = stFail
    result.detail = "prose changed; nlid judges commits only -- commit and run with --committed"
    return
  let rt = nlidDefaults(inputs)
  let model = rt.root / "node_modules/franc-min/data.js"
  let entities = rt.root / "entities.json"
  let runner = rt.root / "run-nlid"
  var missing: seq[string] = @[]
  if rt.vsi.len == 0 or not fileExists(rt.vsi): missing.add "vsi_nlid (--nlid-vsi or AXIOM_NLID_VSI)"
  if rt.root.len == 0 or not dirExists(rt.root): missing.add "nlid root (--nlid-root or AXIOM_NLID_ROOT)"
  else:
    if not fileExists(runner): missing.add runner
    if not fileExists(model): missing.add model
    if not fileExists(entities): missing.add entities
  if not fileExists(inputs.repoRoot / GlossaryPath): missing.add GlossaryPath
  if missing.len > 0:
    result.status = stFail
    result.detail = "required nlid runtime missing: " & missing.join(", ")
    return
  let mb = git(inputs.repoRoot, "merge-base " & quoteShell(baseRef) & " HEAD")
  if mb.exitCode != 0:
    result.status = stUnknown
    result.detail = "merge-base failed: " & shortDetail(mb.output, 120)
    return
  let baseSha = mb.output.strip()
  let headSha = gitOut(inputs.repoRoot, "rev-parse HEAD")
  let outPath = getTempDir() / ("pre_pr_preflight_nlid_" & $getCurrentProcessId() & ".json")
  let cmd = "cd " & quoteShell(inputs.repoRoot) & " && " &
    quoteShell(rt.vsi) & " --dimension nlid --mode diff --policy " & quoteShell(PolicyPath) &
    " --repo-root . --head " & headSha & " --base " & baseSha &
    " --nlid-runner " & quoteShell(runner) &
    " --nlid-model " & quoteShell(model) &
    " --nlid-entities " & quoteShell(entities) &
    " --glossary " & quoteShell(GlossaryPath) &
    " --out " & quoteShell(outPath) & " 2>&1"
  let r = runCmd(cmd)
  let lines = r.output.strip().splitLines()
  let lastLine = if lines.len > 0: lines[^1] else: ""
  if r.exitCode == 0:
    result.status = stPass
    result.detail = shortDetail(lastLine, 160)
  elif r.exitCode == 1:
    result.status = stFail
    result.detail = shortDetail(lastLine, 200)
  else:
    result.status = stUnknown
    result.detail = "exit " & $r.exitCode & ": " & shortDetail(lastLine, 160)

proc checkReanchorOptional(inputs: Inputs): CheckResult =
  result = CheckResult(name: "reanchor-pin", required: false)
  var bin = ""
  for cand in [inputs.repoRoot / "bin/reanchor_pin", inputs.repoRoot / "bin/reanchor_pin.exe"]:
    if fileExists(cand): bin = cand
  if bin.len == 0:
    result.status = stSkippedOptional
    result.detail = "bin/reanchor_pin not built (optional delegated check)"
    return
  let r = runCmd(quoteShell(bin) & " --ref HEAD --repo " & quoteShell(inputs.repoRoot))
  if r.exitCode == 0:
    result.status = stPass
  else:
    result.status = stFail
    result.detail = shortDetail(r.output, 200)

proc hasBash(): bool = which("bash").len > 0

proc checkWorkflowOptional(inputs: Inputs, entries: seq[DiffEntry]): CheckResult =
  result = CheckResult(name: "workflow-shell", required: false)
  var wfChanged = false
  for p in changedPaths(entries):
    if p.startsWith(".github/workflows/") and (p.endsWith(".yml") or p.endsWith(".yaml")):
      wfChanged = true
  if not wfChanged:
    result.status = stNotApplicable
    result.required = false
    result.detail = "no workflow changed"
    return
  let script = inputs.repoRoot / "tools/ci/validate_workflow_shell.sh"
  if not fileExists(script) or not hasBash() or which("python3").len == 0:
    result.status = stSkippedOptional
    result.detail = "bash+python3 or validator absent (optional delegated check)"
    return
  let r = runCmd("cd " & quoteShell(inputs.repoRoot) & " && bash tools/ci/validate_workflow_shell.sh")
  if r.exitCode == 0:
    result.status = stPass
  else:
    result.status = stFail
    result.detail = shortDetail(r.output, 200)

proc checkPoisonJqOptional(inputs: Inputs, entries: seq[DiffEntry]): CheckResult =
  result = CheckResult(name: "workflow-poison-jq", required: false)
  var wfChanged = false
  for p in changedPaths(entries):
    if p.startsWith(".github/workflows/") and (p.endsWith(".yml") or p.endsWith(".yaml")):
      wfChanged = true
  if not wfChanged:
    result.status = stNotApplicable
    result.required = false
    result.detail = "no workflow changed"
    return
  let s1 = inputs.repoRoot / "tools/ci/test_workflow_poison_lint.sh"
  let s2 = inputs.repoRoot / "tools/ci/test_workflow_jq_contracts.sh"
  if not fileExists(s1) or not fileExists(s2) or not hasBash() or which("jq").len == 0:
    result.status = stSkippedOptional
    result.detail = "bash/jq or workflow test scripts absent (optional delegated check)"
    return
  let r1 = runCmd("cd " & quoteShell(inputs.repoRoot) & " && bash tools/ci/test_workflow_poison_lint.sh")
  if r1.exitCode != 0:
    result.status = stFail
    result.detail = "poison-lint: " & shortDetail(r1.output, 160)
    return
  let r2 = runCmd("cd " & quoteShell(inputs.repoRoot) & " && bash tools/ci/test_workflow_jq_contracts.sh")
  if r2.exitCode != 0:
    result.status = stFail
    result.detail = "jq-contracts: " & shortDetail(r2.output, 160)
    return
  result.status = stPass

proc checkScriptScanOptional(inputs: Inputs, baseRef: string): CheckResult =
  result = CheckResult(name: "script-scan", required: false)
  var bin = ""
  for cand in [inputs.repoRoot / "bin/preflight_script_scan", inputs.repoRoot / "bin/preflight_script_scan.exe"]:
    if fileExists(cand): bin = cand
  if bin.len == 0:
    result.status = stSkippedOptional
    result.detail = "bin/preflight_script_scan not built (optional delegated check)"
    return
  let mb = gitOut(inputs.repoRoot, "merge-base " & quoteShell(baseRef) & " HEAD")
  if mb.len != 40:
    result.status = stSkippedOptional
    result.detail = "merge-base unavailable"
    return
  let r = runCmd("cd " & quoteShell(inputs.repoRoot) & " && " & quoteShell(bin) &
                 " --repo-root . --base " & mb & " --head HEAD")
  if r.exitCode == 0:
    result.status = stPass
  elif r.exitCode == 1:
    result.status = stFail
    result.detail = shortDetail(r.output, 200)
  else:
    result.status = stUnknown
    result.detail = "exit " & $r.exitCode & ": " & shortDetail(r.output, 160)

# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

proc usage() =
  echo ToolName & " -- local, advisory, pre-PR preflight (not an authority)"
  echo "Usage:"
  echo "  " & ToolName & " [--base-ref <ref>] [--repo-root <dir>] [--committed]"
  echo "                 [--nlid-vsi <path>] [--nlid-root <dir>] [--json <path>]"
  echo "Verdicts: PASS / PASS_WITH_OPTIONAL_SKIP / FAIL / UNKNOWN"
  echo "Exit: 0 PASS or PASS_WITH_OPTIONAL_SKIP, 1 FAIL, 2 UNKNOWN"

proc parseArgs(): Inputs =
  result = Inputs(baseRef: DefaultBaseRef, repoRoot: ".", committed: false,
                  nlidVsi: "", nlidRoot: "", jsonPath: "")
  var p = initOptParser(commandLineParams())
  while true:
    p.next()
    case p.kind
    of cmdEnd: break
    of cmdLongOption, cmdShortOption:
      let key = p.key
      if key in ["help", "h"]:
        usage()
        quit(ExitPass)
      if key == "committed":
        result.committed = true
        continue
      var val = p.val
      if val.len == 0:
        p.next()
        if p.kind != cmdArgument:
          echo ToolName & " INPUT ERROR: option '--" & key & "' requires a value"
          quit(ExitUnknown)
        val = p.key
      case key
      of "base-ref": result.baseRef = val
      of "repo-root": result.repoRoot = val
      of "nlid-vsi": result.nlidVsi = val
      of "nlid-root": result.nlidRoot = val
      of "json": result.jsonPath = val
      else:
        echo ToolName & " INPUT ERROR: unknown option '--" & key & "'"
        quit(ExitUnknown)
    of cmdArgument:
      echo ToolName & " INPUT ERROR: unexpected argument '" & p.key & "'"
      quit(ExitUnknown)

proc statusName(s: Status): string =
  case s
  of stPass: "PASS"
  of stFail: "FAIL"
  of stSkippedOptional: "SKIPPED_OPTIONAL"
  of stNotApplicable: "NOT_APPLICABLE"
  of stUnknown: "UNKNOWN"

proc main() =
  let inputs = parseArgs()
  let repo = absolutePath(inputs.repoRoot)
  let gd = git(repo, "rev-parse --git-dir")
  if gd.exitCode != 0:
    echo ToolName & " INPUT ERROR: not a git repository: " & repo
    quit(ExitUnknown)
  let bref = git(repo, "rev-parse --verify --quiet " & quoteShell(inputs.baseRef))
  if bref.exitCode != 0:
    echo ToolName & " INPUT ERROR: base ref not found: " & inputs.baseRef
    quit(ExitUnknown)
  let base = bref.output.strip()
  let entries = nameStatus(inputs, base)

  var checks: seq[CheckResult] = @[]
  checks.add checkWhitespace(inputs, base)
  checks.add checkForbiddenExtensions(inputs, entries)
  checks.add checkClosureAnchor(inputs)
  checks.add checkCalleePin(inputs)
  checks.add checkNimTheater(inputs)
  checks.add checkDocsText(inputs, entries, base)
  checks.add checkNlid(inputs, entries, inputs.baseRef)
  checks.add checkReanchorOptional(inputs)
  checks.add checkWorkflowOptional(inputs, entries)
  checks.add checkPoisonJqOptional(inputs, entries)
  checks.add checkScriptScanOptional(inputs, inputs.baseRef)

  for c in checks:
    let req = if c.required: "required" else: "optional"
    var line = "[" & statusName(c.status) & "] " & c.name & " (" & req & ")"
    if c.detail.len > 0: line.add ": " & c.detail
    echo line

  let verdict = overallVerdict(checks)
  echo "PRE_PR_PREFLIGHT: " & verdict & " (advisory only; GitHub merge queue + required contexts remain the authority)"

  if inputs.jsonPath.len > 0:
    var nodes: seq[JsonNode] = @[]
    for c in checks:
      nodes.add %*{"name": c.name, "status": statusName(c.status),
                   "required": c.required, "detail": c.detail}
    let report = %*{
      "schemaVersion": 1,
      "tool": ToolName,
      "advisoryOnly": true,
      "base": base,
      "baseRef": inputs.baseRef,
      "mode": (if inputs.committed: "committed" else: "working-tree"),
      "verdict": verdict,
      "checks": nodes
    }
    try:
      writeFile(inputs.jsonPath, report.pretty() & "\n")
    except CatchableError as e:
      echo ToolName & " OUTPUT ERROR: " & e.msg
      quit(ExitUnknown)

  quit(verdictExit(verdict))

when isMainModule:
  main()
