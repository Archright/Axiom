## publication_script_eval.nim — script-scan dimension of the
## publication-integrity gate.
##
## EXACT CLAIM: a landing diff may add no Unicode code point whose Unicode
## Script property is outside {ASCII range, Latin, Greek, Common, Inherited},
## except exact-path product i18n exemptions.
##
## NOT THE CLAIM: "English-only". Latin-script non-English prose, Greek prose,
## Common/Inherited punctuation, HTML entities, Unicode escapes, images, and
## GitHub conversation text are outside this stage's detection.
##
## DECODE-BEFORE-JUDGE (issue #359, opt-in via policy `decode`):
##   When the policy declares `decode: enabled: "true"`, every added line is
##   run through the deterministic `publication_decode` transform before the
##   Script judge, so ASCII escape channels (`\uD55C\uAE00`, `&#54620;`, ...)
##   can no longer hide non-Latin content. The transform is fail-closed: an
##   invalid escape is UNKNOWN (blocking), never a pass. With `decode` absent
##   or `enabled: "false"` the evaluator behaves exactly as before (the wire
##   bytes are judged verbatim), so the policy is the single activation switch
##   and no caller/flag change is required.
##
## Adjudication (fail-closed):
##   - added lines only; context/removed lines are never scanned;
##   - a modified non-English line emits a new added line and FAILS;
##   - renames keep debt in place only inside the non-exempt zone; a rename
##     out of an exempt path is fully rescanned at its destination;
##   - invalid UTF-8 is UNKNOWN (rg silently drops invalid bytes, so the
##     evaluator validates strictly itself);
##   - submodule (gitlink) changes, binary document extensions, quoted paths,
##     missing/mismatched tools, bad baseline, and policy errors are UNKNOWN;
##   - UNKNOWN is BLOCKING, never a pass.
##
## Verdicts (closed set): PASS / FAIL / UNKNOWN.
## Exit: 0 = PASS, 1 = FAIL, 2 = UNKNOWN.
##
## Part of the publication-integrity gate (docs/spec/publication_integrity_gate.md,
## ADR-0044). The policy SSOT is compliance/policy/script-scan-policy.yml.

import std/[algorithm, json, options, os, osproc, parseopt, sets, strutils,
            tables, unicode]
import core/trusted/layer_declaration
import core/crypto/hash_kernel
import core/results
import tools/ci/publication_yaml
import tools/ci/publication_origin
import tools/ci/publication_decode
import tools/ci/publication_nlid_classify

axiomLayer "tools"

const
  ToolName = "publication_script_eval"
  ExitPass = 0
  ExitFail = 1
  ExitUnknown = 2
  DefaultPolicy = "compliance/policy/script-scan-policy.yml"
  AllowedScriptNames = ["Latin", "Greek", "Common", "Inherited"]
  MaxDetailChars = 400

# ---------------------------------------------------------------------------
# Inputs
# ---------------------------------------------------------------------------

type
  Inputs = object
    policyPath: string
    rgPath: string
    headSha: string
    baseSha: string
    repoRoot: string
    outPath: string
    ## issue #359 — one binary, a dimension selector. `script-scan` is the
    ## existing behavior; `nlid` is the seventh dimension (Stage A). `mode`
    ## selects scope (diff = added lines, the Phase-1 ratchet; tree = full
    ## in-scope set — later). The NLID detector is an external pinned process
    ## (Node + franc-min) at the I/O boundary, invoked via `nlidRunner`.
    dimension: string
    mode: string
    scanMode: string
    scanModeExplicit: bool
    nlidRunner: string
    nlidModel: string
    nlidEntities: string
    glossaryPath: string
    baselinePath: string
    ## Provenance SSOT used to derive the tree-mode in-scope set. Diff mode
    ## does not consult it (its scope is the changed lines themselves).
    originPath: string

const
  ScanModes = ["migration", "strict"]
  ScopeModes = ["diff", "tree"]

proc parseArgs(): Result[Inputs, string] =
  var inputs = Inputs(policyPath: DefaultPolicy, repoRoot: ".", outPath: "",
                      dimension: "script-scan", mode: "diff",
                      scanMode: "migration",
                      originPath: "compliance/provenance/source-origin.yml")
  var p = initOptParser(commandLineParams())
  while true:
    p.next()
    case p.kind
    of cmdEnd:
      break
    of cmdLongOption, cmdShortOption:
      let key = p.key
      var val = p.val
      if val.len == 0:
        p.next()
        if p.kind != cmdArgument:
          return err("option '--" & key & "' requires a value")
        val = p.key
      case key
      of "policy": inputs.policyPath = val
      of "rg": inputs.rgPath = val
      of "head": inputs.headSha = val
      of "base": inputs.baseSha = val
      of "repo-root": inputs.repoRoot = val
      of "out": inputs.outPath = val
      of "dimension": inputs.dimension = val
      of "mode": inputs.mode = val
      of "scan-mode":
        inputs.scanMode = val
        inputs.scanModeExplicit = true
      of "nlid-runner": inputs.nlidRunner = val
      of "nlid-model": inputs.nlidModel = val
      of "nlid-entities": inputs.nlidEntities = val
      of "glossary": inputs.glossaryPath = val
      of "baseline": inputs.baselinePath = val
      of "origin": inputs.originPath = val
      else: return err("unknown option: --" & key)
    of cmdArgument:
      return err("unexpected argument '" & p.key & "'")
  if inputs.dimension notin ["script-scan", "nlid"]:
    return err("--dimension must be script-scan|nlid")
  if inputs.mode notin ["diff", "tree"]:
    return err("--mode must be diff|tree")
  # ── mode matrix (issue #359): validated BEFORE any I/O. An unsupported or
  # contradictory combination is UNKNOWN (exit 2), never silently ignored.
  if inputs.scanMode notin ScanModes:
    return err("--scan-mode must be migration|strict")
  if inputs.mode == "diff":
    # Diff scope is the added-lines ratchet; a strict adjudication over a diff
    # is not a defined mode. Refuse rather than reinterpret it.
    if inputs.scanMode == "strict":
      return err("--mode diff cannot be combined with --scan-mode strict")
  else:  # tree
    if not inputs.scanModeExplicit:
      return err("--mode tree requires --scan-mode migration|strict")
    if inputs.scanMode == "migration" and inputs.baselinePath.len == 0:
      return err("--mode tree --scan-mode migration requires --baseline")
    if inputs.scanMode == "strict" and inputs.baselinePath.len > 0:
      return err("--mode tree --scan-mode strict forbids --baseline")
  if inputs.dimension == "script-scan" and inputs.rgPath.len == 0:
    return err("--rg <path> is required for --dimension script-scan")
  if inputs.dimension == "nlid" and inputs.nlidRunner.len == 0:
    return err("--nlid-runner <cmd> is required for --dimension nlid")
  if inputs.headSha.len == 0:
    return err("--head <40-hex> is required")
  if inputs.outPath.len == 0:
    return err("--out <report.json> is required")
  ok(inputs)

# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

type
  RunResult = tuple[output: string, exitCode: int]

  Addition = object
    path: string
    lineNo: int
    content: string
    postDecode: bool   ## true when a decode channel produced the non-ASCII
                       ## that the Script judge will see (issue #359)

proc runShell(cmd: string): RunResult =
  try:
    let outp = execCmdEx(cmd)
    (outp.output, outp.exitCode)
  except CatchableError as e:
    ("", 128 + 1)

proc isHexSha(s: string): bool =
  if s.len != 40: return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f', 'A'..'F'}: return false
  true

proc detail(s: string): string =
  if s.len <= MaxDetailChars: s
  else: s[0 ..< MaxDetailChars] & "…"

proc parseSemver(s: string): tuple[major, minor, patch: int] =
  var parts: seq[int] = @[]
  var cur = ""
  for ch in s:
    if ch in {'0'..'9'}:
      cur.add(ch)
    elif ch == '.':
      if cur.len > 0:
        try: parts.add(parseInt(cur))
        except ValueError: return (-1, -1, -1)
        cur = ""
      if parts.len == 3: break
    elif parts.len > 0:
      break
  if cur.len > 0 and parts.len < 3:
    try: parts.add(parseInt(cur))
    except ValueError: return (-1, -1, -1)
  if parts.len >= 3: (parts[0], parts[1], parts[2])
  else: (-1, -1, -1)

proc semverAtLeast(actual, minimum: string): bool =
  let a = parseSemver(actual)
  let m = parseSemver(minimum)
  if a.major < 0 or m.major < 0: return false
  if a.major != m.major: return a.major > m.major
  if a.minor != m.minor: return a.minor > m.minor
  a.patch >= m.patch

proc hasNonAscii(s: string): bool =
  for c in s:
    if ord(c) > 0x7F: return true
  false

proc isValidUtf8(s: string): bool =
  ## Strict UTF-8 validator (overlong, surrogate, and >U+10FFFF rejected).
  var i = 0
  while i < s.len:
    let b = uint8(s[i])
    if b < 0x80'u8:
      inc i
    elif b >= 0xC2'u8 and b <= 0xDF'u8:
      if i + 1 >= s.len: return false
      if (uint8(s[i+1]) and 0xC0'u8) != 0x80'u8: return false
      i += 2
    elif b == 0xE0'u8:
      if i + 2 >= s.len: return false
      if uint8(s[i+1]) < 0xA0'u8 or uint8(s[i+1]) > 0xBF'u8: return false
      if (uint8(s[i+2]) and 0xC0'u8) != 0x80'u8: return false
      i += 3
    elif b >= 0xE1'u8 and b <= 0xEC'u8:
      if i + 2 >= s.len: return false
      if (uint8(s[i+1]) and 0xC0'u8) != 0x80'u8: return false
      if (uint8(s[i+2]) and 0xC0'u8) != 0x80'u8: return false
      i += 3
    elif b == 0xED'u8:
      if i + 2 >= s.len: return false
      if uint8(s[i+1]) < 0x80'u8 or uint8(s[i+1]) > 0x9F'u8: return false
      if (uint8(s[i+2]) and 0xC0'u8) != 0x80'u8: return false
      i += 3
    elif b >= 0xEE'u8 and b <= 0xEF'u8:
      if i + 2 >= s.len: return false
      if (uint8(s[i+1]) and 0xC0'u8) != 0x80'u8: return false
      if (uint8(s[i+2]) and 0xC0'u8) != 0x80'u8: return false
      i += 3
    elif b == 0xF0'u8:
      if i + 3 >= s.len: return false
      if uint8(s[i+1]) < 0x90'u8 or uint8(s[i+1]) > 0xBF'u8: return false
      if (uint8(s[i+2]) and 0xC0'u8) != 0x80'u8: return false
      if (uint8(s[i+3]) and 0xC0'u8) != 0x80'u8: return false
      i += 4
    elif b >= 0xF1'u8 and b <= 0xF3'u8:
      if i + 3 >= s.len: return false
      if (uint8(s[i+1]) and 0xC0'u8) != 0x80'u8: return false
      if (uint8(s[i+2]) and 0xC0'u8) != 0x80'u8: return false
      if (uint8(s[i+3]) and 0xC0'u8) != 0x80'u8: return false
      i += 4
    elif b == 0xF4'u8:
      if i + 3 >= s.len: return false
      if uint8(s[i+1]) < 0x80'u8 or uint8(s[i+1]) > 0x8F'u8: return false
      if (uint8(s[i+2]) and 0xC0'u8) != 0x80'u8: return false
      if (uint8(s[i+3]) and 0xC0'u8) != 0x80'u8: return false
      i += 4
    else:
      return false
  true

proc isQuotedOrAmbiguous(p: string): bool =
  ## Git C-quotes paths that contain whitespace/quotes/backslashes or, with
  ## quotePath=true, non-ASCII. A quoted path is fail-closed UNKNOWN.
  if p.len == 0: return false
  if p[0] == '"' or p.contains('"') or p.contains('\\'): return true
  if p.contains(' ') or p.contains('\t'): return true
  false

proc extensionOf(path: string): string =
  let ext = splitFile(path).ext
  if ext.len > 0 and ext[0] == '.': ext[1 .. ^1].toLowerAscii()
  else: ext.toLowerAscii()

# ---------------------------------------------------------------------------
# Policy (restricted YAML SSOT)
# ---------------------------------------------------------------------------

type
  Policy = object
    path: string
    sha256: string
    baselineCommit: string
    allowedScripts: seq[string]
    exemptPaths: seq[string]
    exemptReasons: seq[string]
    documentExtensions: seq[string]
    ripgrepVersion: string
    gitMinVersion: string
    claim: string
    limitations: seq[string]
    ## Modes the policy authorizes (issue #359). Optional: absent means only
    ## the historical diff scope. The values are validated against `ScanModes`.
    modes: seq[string]
    ## decode-before-judge (issue #359). Optional: absent in the policy means
    ## disabled, so the pre-existing behavior is the default and no other code
    ## path needs to change when the switch is turned on.
    decodeEnabled: bool
    ## NLID dimension (issue #359 Stage A). Optional `nlid:` block; required when
    ## the CLI selects --dimension nlid (validated in main, fail-closed).
    nlidPresent: bool
    nlidDetector: string
    nlidVersion: string
    nlidModelSha: string
    nlidEntitiesSha: string
    nlidGlossaryPath: string
    nlidGlossarySha: string
    nlidConfidenceFloor: float
    nlidMinimumLength: int
    nlidBaseline: string

proc decodeEnabledFrom(root: YNode): tuple[enabled: bool, parseErr: string] =
  ## Parse the optional top-level `decode:` map. Missing map -> disabled.
  let dOpt = yGet(root, "decode")
  if dOpt.isNone:
    return (false, "")
  let d = dOpt.get
  if d.kind != yMap:
    return (false, "policy decode block must be a mapping")
  let en = d.yStr("enabled")
  if en.len == 0:
    return (false, "policy decode.enabled is required when decode is present")
  if en != "true" and en != "false":
    return (false, "policy decode.enabled must be \"true\" or \"false\"")
  # Named HTML entity references (&name;) need the pinned WHATWG table, which is
  # a separate supply decision; they stay literal here and are a declared
  # limitation. The numeric (&#DDD; / &#xHH;) and Unicode-escape channels are
  # fully covered by this switch.
  (en == "true", "")

proc loadPolicy(path: string): Result[Policy, string] =
  var text: string
  try:
    text = readFile(path)
  except CatchableError as e:
    return err("cannot read policy " & path & ": " & e.msg)
  let parsed = parseRestrictedYaml(text)
  if parsed.isErr:
    return err("policy parse error: " & parsed.error)
  let root = parsed.get
  if root.kind != yMap:
    return err("policy root is not a mapping")
  let dups = yHasDuplicateKeys(root)
  if dups.len > 0:
    return err("policy has duplicate keys: " & dups.join(","))

  var p = Policy(path: path)
  p.sha256 = sha256Hex(text)
  if yStr(root, "schemaVersion") != "1":
    return err("policy schemaVersion must be \"1\"")
  if yStr(root, "policyId").len == 0:
    return err("policy policyId is required")
  if yStr(root, "dimension") != "script-scan":
    return err("policy dimension must be \"script-scan\"")
  if yStr(root, "stage") != "1":
    return err("policy stage must be \"1\"")
  if yStr(root, "scope") != "added-lines":
    return err("policy scope must be \"added-lines\"")
  p.baselineCommit = yStr(root, "baselineCommit")
  if not isHexSha(p.baselineCommit):
    return err("policy baselineCommit must be a 40-hex commit sha")
  p.claim = yStr(root, "claim")
  if p.claim.len == 0:
    return err("policy claim is required")
  p.limitations = yListStrs(root, "declaredLimitations")
  if p.limitations.len == 0:
    return err("policy declaredLimitations is required")

  p.modes = yListStrs(root, "modes")
  for m in p.modes:
    if m notin ScopeModes:
      return err("policy modes contains an unknown mode: " & m)

  p.allowedScripts = yListStrs(root, "allowedScripts")
  var seen: seq[string] = @[]
  for s in p.allowedScripts:
    if s notin AllowedScriptNames:
      return err("policy allowedScripts contains an unknown script: " & s)
    if s in seen:
      return err("policy allowedScripts contains a duplicate: " & s)
    seen.add(s)
  for s in AllowedScriptNames:
    if s notin seen:
      return err("policy allowedScripts must list exactly: " &
        AllowedScriptNames.join(","))

  let exemptNodes = yListMaps(root, "exemptPaths")
  for n in exemptNodes:
    let ep = yStr(n, "path")
    let reason = yStr(n, "reason")
    if ep.len == 0 or reason.len == 0:
      return err("policy exemptPaths entries need path and reason")
    if ep.contains('*') or ep.contains('?'):
      return err("policy exemptPaths must be exact paths, no wildcards: " & ep)
    p.exemptPaths.add(ep)
    p.exemptReasons.add(reason)

  p.documentExtensions = yListStrs(root, "documentExtensions")
  for i in 0 ..< p.documentExtensions.len:
    p.documentExtensions[i] = p.documentExtensions[i].toLowerAscii()
    if p.documentExtensions[i].startsWith("."):
      p.documentExtensions[i] = p.documentExtensions[i][1 .. ^1]

  let tc = yGet(root, "toolContract")
  if tc.isNone:
    return err("policy toolContract is required")
  p.ripgrepVersion = yStr(tc.get, "ripgrepVersion")
  p.gitMinVersion = yStr(tc.get, "gitMinVersion")
  if p.ripgrepVersion.len == 0 or p.gitMinVersion.len == 0:
    return err("policy toolContract needs ripgrepVersion and gitMinVersion")

  let dec = decodeEnabledFrom(root)
  if dec.parseErr.len > 0:
    return err(dec.parseErr)
  p.decodeEnabled = dec.enabled

  # ── optional NLID block (issue #359). Absent here; the CLI decides whether it
  # is required (--dimension nlid validates presence in main, fail-closed).
  let nOpt = yGet(root, "nlid")
  if nOpt.isSome:
    let n = nOpt.get
    if n.kind != yMap:
      return err("policy nlid block must be a mapping")
    p.nlidPresent = true
    p.nlidDetector = yStr(n, "detector")
    p.nlidVersion = yStr(n, "version")
    p.nlidModelSha = yStr(n, "modelSha256")
    p.nlidEntitiesSha = yStr(n, "entitiesSha256")
    p.nlidGlossaryPath = yStr(n, "glossaryPath")
    p.nlidGlossarySha = yStr(n, "glossarySha256")
    p.nlidBaseline = yStr(n, "baseline")
    let floorStr = yStr(n, "confidenceFloor")
    let minLenStr = yStr(n, "minimumLength")
    if p.nlidDetector.len == 0 or p.nlidVersion.len == 0:
      return err("policy nlid needs detector and version")
    if p.nlidModelSha.len == 0 or p.nlidEntitiesSha.len == 0:
      return err("policy nlid needs modelSha256 and entitiesSha256")
    if p.nlidGlossaryPath.len == 0 or p.nlidGlossarySha.len == 0:
      return err("policy nlid needs glossaryPath and glossarySha256")
    if floorStr.len == 0 or minLenStr.len == 0:
      return err("policy nlid needs confidenceFloor and minimumLength")
    try:
      p.nlidConfidenceFloor = parseFloat(floorStr)
    except ValueError:
      return err("policy nlid confidenceFloor is not a number: " & floorStr)
    if p.nlidConfidenceFloor <= 0.0 or p.nlidConfidenceFloor > 1.0:
      return err("policy nlid confidenceFloor must be in (0,1]")
    try:
      p.nlidMinimumLength = parseInt(minLenStr)
    except ValueError:
      return err("policy nlid minimumLength is not an integer: " & minLenStr)
    if p.nlidMinimumLength <= 0:
      return err("policy nlid minimumLength must be > 0")

  ok(p)

# ---------------------------------------------------------------------------
# Git (environment-isolated, deterministic)
# ---------------------------------------------------------------------------

proc gitCmd(repoRoot: string, args: seq[string]): string =
  result = "env GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null " &
    "GIT_CONFIG_NOSYSTEM=1 LC_ALL=C git -C " & quoteShell(repoRoot)
  for a in args:
    result.add(" " & quoteShell(a))

proc gitRun(repoRoot: string, args: seq[string]): RunResult =
  let errPath = getTempDir() / ("script_eval_git_" & $getCurrentProcessId() & ".err")
  let cmd = gitCmd(repoRoot, args) & " 2>" & quoteShell(errPath)
  let r = runShell(cmd)
  var errText = ""
  try:
    if fileExists(errPath):
      errText = readFile(errPath)
      removeFile(errPath)
  except CatchableError as exc:
    errText = "stderr unreadable: " & exc.msg
  if r.exitCode != 0 and errText.len > 0:
    (detail(r.output & errText), r.exitCode)
  else:
    (r.output, r.exitCode)

proc resolveBase(inputs: Inputs, policy: Policy): Result[string, string] =
  let base = if inputs.baseSha.len > 0: inputs.baseSha else: policy.baselineCommit
  if not isHexSha(base):
    return err("base is not a 40-hex commit sha")
  let head = inputs.headSha
  if not isHexSha(head):
    return err("head is not a 40-hex commit sha")
  let baseExists = gitRun(inputs.repoRoot, @["cat-file", "-e", base & "^{commit}"])
  if baseExists.exitCode != 0:
    return err("base commit not found: " & base)
  let headExists = gitRun(inputs.repoRoot, @["cat-file", "-e", head & "^{commit}"])
  if headExists.exitCode != 0:
    return err("head commit not found: " & head)
  let anc = gitRun(inputs.repoRoot, @["merge-base", "--is-ancestor", base, head])
  if anc.exitCode == 1:
    return err("base is not an ancestor of head: " & base & ".." & head)
  if anc.exitCode != 0:
    return err("ancestry check failed: " & anc.output)
  let mb = gitRun(inputs.repoRoot, @["merge-base", base, head])
  if mb.exitCode != 0:
    return err("merge-base failed: " & mb.output)
  let mergeBase = mb.output.strip()
  if mergeBase != base:
    return err("merge-base differs from the declared base (" & mergeBase &
      " != " & base & ")")
  ok(base)

proc gitShowBlob(repoRoot, head, path: string): Result[string, string] =
  let r = gitRun(repoRoot, @["show", head & ":" & path])
  if r.exitCode != 0:
    return err("cannot read blob " & path & " at " & head & ": " & detail(r.output))
  ok(r.output)

# ---------------------------------------------------------------------------
# Tree scope (issue #359): full in-scope set at <head>, Migration/Strict
# ---------------------------------------------------------------------------
## `--mode tree` enumerates the blobs of `<head>` (`git ls-tree -r -l -z`),
## derives the in-scope set from the provenance SSOT (ORIGINAL minus
## THIRD_PARTY and declared NON_PROSE assets), reads each blob once, decodes it
## once when decoding is enabled, and judges the whole tree. The report binds a
## deterministic `treeDigestSha256` over the sorted (path, blob-oid,
## sha256(decodedContent)) tuples plus the git `treeSha`.
##
## DECLARED OUT OF SCOPE (decision 2): images, declared document formats, and
## Git-LFS pointer blobs are assets, never prose. An LFS pointer is a text file
## in the git tree but it points at a binary stored elsewhere; scanning it as
## prose is meaningless, so it is recorded as an asset and skipped.
##
## A path that matches no provenance class is UNKNOWN (never AXIOM_OWNED by
## default). A submodule/gitlink in the tree is UNKNOWN.

const
  ## Asset extensions that are declared non-prose (no OCR). The policy's
  ## `documentExtensions` is unioned with this closed set.
  TreeAssetExtensions = [
    "pdf", "docx", "xlsx", "pptx", "odt", "ods", "odp", "epub",
    "png", "jpg", "jpeg", "gif", "bmp", "ico", "webp", "tif", "tiff",
    "avif", "heic", "svg",
    "zip", "gz", "tgz", "tar", "bz2", "xz", "7z", "rar", "jar", "war",
    "woff", "woff2", "ttf", "otf", "eot",
    "mp3", "mp4", "wav", "ogg", "webm", "mov", "avi", "flac", "m4a",
    "so", "dll", "exe", "bin", "o", "a", "class", "pyc"]

type
  TreeEntry = object
    path: string
    oid: string

  TreeFinding = object
    path: string
    line: int
    codePoint: string
    content: string

  Baseline = object
    dimension: string
    originCommit: string
    detectorName: string
    detectorVersion: string
    detectorModelSha: string
    files: Table[string, seq[string]]

proc gitTreeSha(repoRoot, head: string): Result[string, string] =
  let r = gitRun(repoRoot, @["rev-parse", head & "^{tree}"])
  if r.exitCode != 0:
    return err("cannot resolve tree sha for " & head & ": " & detail(r.output))
  ok(r.output.strip())

proc enumerateTree(repoRoot, head: string;
                   unknowns: var seq[string]): seq[TreeEntry] =
  ## NUL-delimited so paths with spaces/quotes stay unambiguous. `-l` adds the
  ## size field but we only consume mode/type/oid/path.
  let r = gitRun(repoRoot, @["ls-tree", "-r", "-l", "-z", head])
  if r.exitCode != 0:
    unknowns.add("git ls-tree failed: " & detail(r.output))
    return @[]
  for rec in r.output.split({'\0'}):
    if rec.strip().len == 0: continue   # trailing NUL/newline artifact
    let tab = rec.find('\t')
    if tab < 0:
      unknowns.add("unparseable ls-tree record: " & detail(rec))
      continue
    let meta = rec[0 ..< tab]
    let path = rec[tab + 1 .. ^1]
    let parts = strutils.splitWhitespace(meta)
    if parts.len < 3:
      unknowns.add("unparseable ls-tree meta: " & detail(rec))
      continue
    let typ = parts[1]
    let oid = parts[2]
    if typ != "blob":
      unknowns.add("non-blob (submodule/gitlink) in tree: " & path)
      continue
    result.add(TreeEntry(path: path, oid: oid))
  result.sort(proc(a, b: TreeEntry): int = cmp(a.path, b.path))

proc isLfsPointer(content: string): bool {.raises: [].} =
  ## A Git-LFS pointer is stored in the tree as a small ASCII text blob. It is
  ## a declared asset, not prose (decision 2).
  content.startsWith("version https://git-lfs.github.com/spec/v1")

proc isDeclaredAsset(path: string; policy: Policy): bool {.raises: [].} =
  let ext = extensionOf(path)
  if ext in policy.documentExtensions: return true
  for e in TreeAssetExtensions:
    if ext == e: return true
  false

proc loadOriginDeclarations(path: string): Result[seq[Declaration], string] =
  var text: string
  try:
    text = readFile(path)
  except CatchableError as e:
    return err("cannot read origin declarations " & path & ": " & e.msg)
  let parsed = parseRestrictedYaml(text)
  if parsed.isErr:
    return err("origin declarations parse error: " & parsed.error)
  let decls = loadDeclarations(parsed.get)
  if decls.isErr:
    return err("origin declarations error: " & decls.error)
  ok(decls.get)

proc rgScanTree(inputs: Inputs; policy: Policy; additions: seq[Addition];
                unknowns: var seq[string]): seq[TreeFinding] =
  ## Same pinned ripgrep as the diff path, over the collected tree lines. The
  ## scan file line number maps back to the `additions` record.
  if additions.len == 0: return @[]
  let scanPath = getTempDir() / ("script_eval_tree_" & $getCurrentProcessId() & ".txt")
  try:
    var f = open(scanPath, fmWrite)
    for a in additions:
      f.write(a.content)
      f.write("\n")
    f.close()
  except CatchableError as e:
    unknowns.add("cannot write tree scan file: " & e.msg)
    return @[]
  var pattern = "[^\\x00-\\x7F"
  for s in policy.allowedScripts:
    pattern.add("\\p{" & s & "}")
  pattern.add("]")
  let cmd = quoteShell(inputs.rgPath) & " --no-config -o -n --text -e " &
    quoteShell(pattern) & " -- " & quoteShell(scanPath)
  let r = runShell(cmd)
  var keys = initHashSet[string]()
  if r.exitCode == 0:
    for line in r.output.splitLines():
      if line.len == 0: continue
      let idx = line.find(':')
      if idx < 0:
        unknowns.add("unparseable ripgrep output: " & detail(line))
        continue
      var recNo = 0
      try: recNo = parseInt(line[0 ..< idx])
      except ValueError:
        unknowns.add("unparseable ripgrep line number: " & detail(line))
        continue
      if recNo < 1 or recNo > additions.len:
        unknowns.add("ripgrep line number out of range: " & $recNo)
        continue
      let m = line[idx + 1 .. ^1]
      if m.len == 0:
        unknowns.add("empty ripgrep match on line " & $recNo)
        continue
      let rec = additions[recNo - 1]
      var cp = ""
      try:
        let rune = runeAt(m, 0)
        cp = "U+" & toHex(ord(rune), 4)
      except CatchableError:
        unknowns.add("cannot decode matched code point at " & rec.path & ":" &
          $rec.lineNo)
        continue
      let key = rec.path & ":" & $rec.lineNo & ":" & cp
      if key notin keys:
        keys.incl(key)
        result.add(TreeFinding(path: rec.path, line: rec.lineNo,
                               codePoint: cp, content: rec.content))
  elif r.exitCode == 1:
    discard
  else:
    unknowns.add("ripgrep exited " & $r.exitCode & ": " & detail(r.output))
  try: removeFile(scanPath)
  except CatchableError: discard  # axiom:best-effort(temp scan cleanup — verdict already fixed)

proc loadBaseline(path: string): Result[Baseline, string] =
  var text: string
  try:
    text = readFile(path)
  except CatchableError as e:
    return err("cannot read baseline " & path & ": " & e.msg)
  var node: JsonNode
  try:
    node = parseJson(text)
  except CatchableError as e:
    return err("baseline is not valid JSON: " & e.msg)
  if node.kind != JObject or node{"files"} == nil or
     node{"files"}.kind != JObject:
    return err("baseline root must carry a `files` object")
  var b = Baseline()
  b.dimension = node{"dimension"}.getStr("")
  b.originCommit = node{"originCommit"}.getStr("")
  let det = node{"detector"}
  if det != nil and det.kind == JObject:
    b.detectorName = det{"name"}.getStr("")
    b.detectorVersion = det{"version"}.getStr("")
    b.detectorModelSha = det{"modelSha256"}.getStr("")
  if not isHexSha(b.originCommit):
    return err("baseline originCommit must be a 40-hex commit sha")
  for k, v in node{"files"}:
    if v.kind != JArray:
      return err("baseline files[" & k & "] must be an array")
    var digs: seq[string] = @[]
    for x in v:
      if x.kind != JString:
        return err("baseline digest for " & k & " must be a string")
      digs.add(x.getStr())
    b.files[k] = digs
  ok(b)

proc validateBaseline(inputs: Inputs; policy: Policy; base: Baseline;
                      unknowns: var seq[string]): bool =
  ## Detector pin + ancestry. Any mismatch is a blocking UNKNOWN (decision 3).
  result = false
  if base.dimension != inputs.dimension:
    unknowns.add("baseline dimension '" & base.dimension & "' != " &
      inputs.dimension)
    return
  if inputs.dimension == "script-scan":
    if base.detectorName.len == 0 or base.detectorVersion.len == 0:
      unknowns.add("baseline script-scan detector pin is missing")
      return
    if base.detectorName != "ripgrep":
      unknowns.add("baseline detector '" & base.detectorName & "' != ripgrep")
      return
    if base.detectorVersion != policy.ripgrepVersion:
      unknowns.add("baseline ripgrep version " & base.detectorVersion &
        " != policy " & policy.ripgrepVersion)
      return
  else:
    if base.detectorName.len == 0 or base.detectorVersion.len == 0 or
       base.detectorModelSha.len == 0:
      unknowns.add("baseline nlid detector pin is missing")
      return
    if base.detectorName != policy.nlidDetector:
      unknowns.add("baseline nlid detector " & base.detectorName &
        " != policy " & policy.nlidDetector)
      return
    if base.detectorVersion != policy.nlidVersion:
      unknowns.add("baseline nlid version " & base.detectorVersion &
        " != policy " & policy.nlidVersion)
      return
    if base.detectorModelSha != policy.nlidModelSha:
      unknowns.add("baseline nlid modelSha256 mismatch")
      return
  let anc = gitRun(inputs.repoRoot,
    @["merge-base", "--is-ancestor", base.originCommit, inputs.headSha])
  if anc.exitCode == 1:
    unknowns.add("baseline originCommit " & base.originCommit &
      " is not an ancestor of head")
    return
  if anc.exitCode != 0:
    unknowns.add("baseline ancestry check failed: " & detail(anc.output))
    return
  result = true

proc findingIdentity(dimension, content: string; codePoint = ""): string =
  ## Content-based finding identity (decision 3). A finding is identified by the
  ## decoded text it arises from plus the disallowed code point (Script only),
  ## so a line move that keeps the text does not count as a new identity.
  sha256Hex(dimension & "\0" & content & "\0" & codePoint)

proc compareBaseline(current: Table[string, seq[string]]; base: Baseline):
    tuple[newCount: int; perFile: seq[JsonNode]] =
  ## Multiset comparison per path. `current ⊆ baseline` passes (resolved
  ## findings are allowed); any current identity above its baseline multiplicity
  ## is a new/changed identity -> FAIL.
  var paths: seq[string] = @[]
  for k in current.keys: paths.add(k)
  for k in base.files.keys:
    if k notin current: paths.add(k)
  paths.sort()
  for p in paths:
    let cur = current.getOrDefault(p)
    let bas = base.files.getOrDefault(p)
    var bt = initTable[string, int]()
    for x in bas:
      bt[x] = bt.getOrDefault(x) + 1
    var newCount = 0
    for x in cur:
      let remaining = bt.getOrDefault(x)
      if remaining > 0:
        bt[x] = remaining - 1
      else:
        inc newCount
    if cur.len > 0 or bas.len > 0:
      result.perFile.add(%*{"path": p, "baseline": bas.len,
                            "current": cur.len, "new": newCount})
    result.newCount += newCount

# ---------------------------------------------------------------------------
# Deterministic diff command
# ---------------------------------------------------------------------------

proc diffCommand(repoRoot, base, head: string): string =
  ## copy detection is never enabled (`-C`/`--find-copies` absent); the
  ## deprecated-looking `--no-find-copies` is NOT a copy switch (it is an
  ## abbreviation of --no-find-copies-harder) and is deliberately not used.
  result = "env GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null " &
    "GIT_CONFIG_NOSYSTEM=1 LC_ALL=C git -C " & quoteShell(repoRoot) &
    " -c core.quotePath=false -c diff.renames=true" &
    " diff -U0 --no-prefix --no-color --no-ext-diff --no-textconv" &
    " --find-renames=50% --diff-algorithm=myers --submodule=short" &
    " --ignore-submodules=none " & quoteShell(base & ".." & head)
  let errPath = getTempDir() / ("script_eval_diff_" & $getCurrentProcessId() & ".err")
  result.add(" 2>" & quoteShell(errPath))

# ---------------------------------------------------------------------------
# Diff parser
# ---------------------------------------------------------------------------

type
  FileSection = object
    oldPath: string
    newPath: string
    isNew: bool
    isDeleted: bool
    isRename: bool
    isCopy: bool
    isBinary: bool
    submoduleLog: bool
    oldMode: string
    newMode: string
    renameFrom: string
    renameTo: string
    additions: seq[Addition]

proc parseHunkNewStart(line: string): int =
  let plus = line.find('+')
  if plus < 0: return -1
  var i = plus + 1
  var num = ""
  while i < line.len and line[i] in {'0'..'9'}:
    num.add(line[i])
    inc i
  if num.len == 0: return -1
  try: parseInt(num)
  except ValueError: -1

proc parseDiff(text: string): seq[FileSection] =
  var sections: seq[FileSection] = @[]
  var cur: FileSection
  var haveCur = false
  var inHunk = false
  var newLineNo = 0

  proc flush() =
    if haveCur:
      sections.add(cur)

  for line in text.splitLines():
    if line.startsWith("diff --git "):
      flush()
      cur = FileSection()
      haveCur = true
      inHunk = false
      newLineNo = 0
      let rest = line["diff --git ".len .. ^1]
      let sp = rest.find(' ')
      if sp < 0:
        cur.oldPath = rest
        cur.newPath = rest
      else:
        cur.oldPath = rest[0 ..< sp]
        cur.newPath = rest[sp+1 .. ^1]
    elif not haveCur:
      continue
    elif line.startsWith("new file mode "):
      cur.isNew = true
      cur.newMode = line["new file mode ".len .. ^1].strip()
    elif line.startsWith("deleted file mode "):
      cur.isDeleted = true
      cur.oldMode = line["deleted file mode ".len .. ^1].strip()
    elif line.startsWith("old mode "):
      cur.oldMode = line["old mode ".len .. ^1].strip()
    elif line.startsWith("new mode "):
      cur.newMode = line["new mode ".len .. ^1].strip()
    elif line.startsWith("index "):
      let parts = strutils.splitWhitespace(line)
      if parts.len >= 3:
        if cur.oldMode.len == 0: cur.oldMode = parts[2]
        if cur.newMode.len == 0: cur.newMode = parts[2]
    elif line.startsWith("similarity index "):
      discard
    elif line.startsWith("rename from "):
      cur.isRename = true
      cur.renameFrom = line["rename from ".len .. ^1]
    elif line.startsWith("rename to "):
      cur.isRename = true
      cur.renameTo = line["rename to ".len .. ^1]
    elif line.startsWith("copy from ") or line.startsWith("copy to "):
      cur.isCopy = true
    elif line.startsWith("--- ") and not inHunk:
      let p = line[4 .. ^1]
      if p != "/dev/null": cur.oldPath = p
    elif line.startsWith("+++ ") and not inHunk:
      let p = line[4 .. ^1]
      if p != "/dev/null": cur.newPath = p
    elif line.startsWith("@@ "):
      inHunk = true
      newLineNo = parseHunkNewStart(line)
    elif inHunk:
      if line.len == 0:
        continue
      case line[0]
      of '+':
        cur.additions.add(Addition(path: cur.newPath, lineNo: newLineNo,
          content: line[1 .. ^1]))
        inc newLineNo
      of '-':
        discard
      of ' ':
        inc newLineNo
      of '\\':
        discard
      else:
        discard
    elif line.startsWith("Binary files ") or line.startsWith("GIT binary patch"):
      cur.isBinary = true
    elif line.startsWith("Submodule "):
      cur.submoduleLog = true
  flush()
  sections

# ---------------------------------------------------------------------------
# NLID adjudication (issue #359 Stage A, diff scope)
# ---------------------------------------------------------------------------
## Phase-1 units are per-line spans of prose files (the NLID dimension targets
## Latin-script non-English PROSE the Script detector allows; code is not prose).
## The detector is an external pinned process (Node + franc-min): it reads
## `{"line":N,"text":"..."}` JSON lines on stdin and answers
## `{"line":N,"lang":"..","confidence":X}` JSON lines on stdout. All judgment is
## the pure `classifyNlid` core; a detector failure is a blocking UNKNOWN.

const NlidProseExtensions = ["md", "mdx", "txt", "rst", "adoc"]

proc isProsePath(path: string): bool {.raises: [].} =
  extensionOf(path) in NlidProseExtensions

proc collectNlidUnits(additions: seq[Addition];
                      fencedByPath: Table[string, HashSet[int]]):
    tuple[units: seq[NlidUnit]; toAdd: seq[int]] {.raises: [].} =
  ## Group consecutive added prose lines of one file into paragraph blocks (see
  ## buildNlidBlocks) before the detector runs. A per-line unit made short
  ## English fragments (headings, bullets, code-dominated lines) a measured
  ## false-positive source; a contiguous block restores the trigram mass.
  ## Added lines that the full head blob shows to be inside a fenced code block
  ## are skipped: a diff does not carry unchanged fence delimiters, so the diff
  ## alone cannot tell code from prose.
  var runLines: seq[NlidLine] = @[]
  var runIdx: seq[int] = @[]
  var prevPath = ""
  var prevLineNo = -1
  template flush() =
    if runLines.len > 0:
      for b in buildNlidBlocks(runLines):
        result.units.add(NlidUnit(line: result.units.len + 1, text: b.text))
        result.toAdd.add(runIdx[b.firstIdx])
      runLines = @[]
      runIdx = @[]
  for i in 0 ..< additions.len:
    if not isProsePath(additions[i].path):
      continue
    let a = additions[i]
    let inFence = a.lineNo in fencedByPath.getOrDefault(a.path)
    if inFence:
      flush()
      prevPath = ""
      prevLineNo = -1
      continue
    if runLines.len > 0 and (a.path != prevPath or a.lineNo != prevLineNo + 1):
      flush()
    runLines.add(NlidLine(lineNo: a.lineNo, text: a.content))
    runIdx.add(i)
    prevPath = a.path
    prevLineNo = a.lineNo
  flush()

proc runNlidDetector(inputs: Inputs; units: seq[NlidUnit];
                     unknowns: var seq[string]): seq[NlidDetection] =
  let pid = $getCurrentProcessId()
  let unitsPath = getTempDir() / ("nlid_units_" & pid & ".jsonl")
  let detPath = getTempDir() / ("nlid_det_" & pid & ".jsonl")
  let errPath = getTempDir() / ("nlid_err_" & pid & ".txt")
  try:
    var f = open(unitsPath, fmWrite)
    for u in units:
      f.write($(%*{"line": u.line, "text": u.text}) & "\n")
    f.close()
  except CatchableError as e:
    unknowns.add("cannot write nlid units: " & e.msg)
    return @[]
  let cmd = quoteShell(inputs.nlidRunner) & " < " & quoteShell(unitsPath) &
    " > " & quoteShell(detPath) & " 2> " & quoteShell(errPath)
  let r = runShell(cmd)
  var errText = ""
  try:
    if fileExists(errPath): errText = readFile(errPath)
  except CatchableError: discard  # axiom:best-effort(nlid stderr is diagnostic; the runner exit code owns the verdict)
  if r.exitCode != 0:
    unknowns.add("nlid runner failed (" & $r.exitCode & "): " &
      detail(errText & r.output))
    return @[]
  var dets: seq[NlidDetection] = @[]
  try:
    for line in readFile(detPath).splitLines():
      if line.strip().len == 0: continue
      let node = parseJson(line)
      let ln = node{"line"}.getInt(-1)
      let lang = node{"lang"}.getStr("")
      var conf = 0.0
      try: conf = node{"confidence"}.getFloat(0.0)
      except CatchableError: conf = 0.0
      if ln <= 0:
        unknowns.add("nlid runner emitted an invalid line id: " & detail(line))
        continue
      dets.add(NlidDetection(line: ln, lang: lang, confidence: conf))
  except CatchableError as e:
    unknowns.add("nlid runner output unreadable: " & e.msg)
    return @[]
  dets

proc optionalFileSha(path: string): string {.raises: [].} =
  if path.len == 0: return ""
  try: sha256Hex(readFile(path))
  except CatchableError: ""

# ---------------------------------------------------------------------------
# Tree-mode adjudication (issue #359): enumerate, judge, baseline, digest
# ---------------------------------------------------------------------------

proc runTree(inputs: Inputs; policy: Policy; unknowns: var seq[string]):
    tuple[verdict: string, report: JsonNode, echoLines: seq[string]] =
  var additions: seq[Addition] = @[]
  var assetsOut: seq[string] = @[]
  var thirdPartyOut: seq[string] = @[]
  var unclassified: seq[string] = @[]
  var inScopeFiles = 0
  var digestInput = ""

  let treeRes = gitTreeSha(inputs.repoRoot, inputs.headSha)
  var treeSha = ""
  if treeRes.isErr:
    unknowns.add(treeRes.error)
  else:
    treeSha = treeRes.get

  # Provenance SSOT: the in-scope set is derived, never re-declared.
  var originPath = inputs.originPath
  if not fileExists(originPath) and not originPath.isAbsolute:
    originPath = inputs.repoRoot / originPath
  let declsRes = loadOriginDeclarations(originPath)
  var decls: seq[Declaration] = @[]
  if declsRes.isErr:
    unknowns.add(declsRes.error)
  else:
    decls = declsRes.get

  if unknowns.len == 0:
    let entries = enumerateTree(inputs.repoRoot, inputs.headSha, unknowns)
    for e in entries:
      let origin = firstMatch(decls, e.path)
      if origin.isNone:
        unknowns.add("path in no provenance class: " & e.path)
        unclassified.add(e.path)
        continue
      let d = origin.get
      if d.origin == "THIRD_PARTY":
        thirdPartyOut.add(e.path)
        continue
      if d.origin notin ["ORIGINAL", "AI_GENERATED"]:
        unknowns.add("path has a non-text provenance class: " & e.path &
          " (" & d.origin & ")")
        unclassified.add(e.path)
        continue
      if isDeclaredAsset(e.path, policy):
        assetsOut.add(e.path)
        continue
      let blob = gitShowBlob(inputs.repoRoot, inputs.headSha, e.path)
      if blob.isErr:
        unknowns.add(blob.error)
        continue
      let raw = blob.get
      if isLfsPointer(raw):
        assetsOut.add(e.path)
        continue
      var content = raw
      var postDecode = false
      if policy.decodeEnabled:
        let decoded = decodeText(raw)
        if decoded.isErr:
          unknowns.add("decode failed in tree at " & e.path & ": " & decoded.error)
          continue
        content = decoded.get
        if not hasNonAscii(raw) and hasNonAscii(content):
          postDecode = true
      if not isValidUtf8(content):
        unknowns.add("invalid UTF-8 in tree: " & e.path)
        continue
      inc inScopeFiles
      # Deterministic tree identity (sorted paths): path NUL oid NUL
      # sha256(decodedContent) LF.
      digestInput.add(e.path & "\0" & e.oid & "\0" & sha256Hex(content) & "\n")
      var ln = 1
      for l in content.splitLines():
        additions.add(Addition(path: e.path, lineNo: ln, content: l,
                               postDecode: postDecode))
        inc ln
  let treeDigest = sha256Hex(digestInput)

  var findingsNodes: seq[JsonNode] = @[]
  var criteria = %*{"disallowedScript": 0, "nonEnglish": 0, "unknown": 0,
                    "belowConfidenceFloor": 0, "koreanLocaleAssets": 0}
  var metrics = %*{"scannedFiles": inScopeFiles, "matchedFiles": 0,
                   "findings": 0, "codePoints": 0}
  var perFileNodes: seq[JsonNode] = @[]
  var findingCount = 0
  var matchedPaths = initHashSet[string]()
  var current = initTable[string, seq[string]]()
  var strictUnknown = false

  if inputs.dimension == "script-scan":
    let viol = rgScanTree(inputs, policy, additions, unknowns)
    findingCount = viol.len
    for v in viol:
      let idDig = findingIdentity("script-scan", v.content, v.codePoint)
      findingsNodes.add(%*{"path": v.path, "line": v.line,
                           "codePoint": v.codePoint, "postDecode": false,
                           "identityDigest": idDig})
      matchedPaths.incl(v.path)
      current.mgetOrPut(v.path, newSeq[string]()).add(idDig)
    criteria["disallowedScript"] = %viol.len
    metrics["codePoints"] = %viol.len
  else:
    if not policy.nlidPresent:
      unknowns.add("policy has no nlid block (required for --dimension nlid)")
    for pair in [("--nlid-model", inputs.nlidModel, policy.nlidModelSha),
                 ("--nlid-entities", inputs.nlidEntities, policy.nlidEntitiesSha),
                 ("--glossary", inputs.glossaryPath, policy.nlidGlossarySha)]:
      let got = optionalFileSha(pair[1])
      if pair[1].len > 0 and got.len > 0 and got != pair[2]:
        unknowns.add(pair[0] & " sha256 " & got & " != policy " & pair[2])
    let collected = collectNlidUnits(additions,
      initTable[string, HashSet[int]]())
    var dets: seq[NlidDetection] = @[]
    if collected.units.len > 0 and unknowns.len == 0:
      dets = runNlidDetector(inputs, collected.units, unknowns)
    let cls = classifyNlid(collected.units, dets, policy.nlidMinimumLength,
                           policy.nlidConfidenceFloor)
    criteria["nonEnglish"] = %cls.nonEnglish
    criteria["unknown"] = %cls.unknown
    criteria["belowConfidenceFloor"] = %cls.belowConfidenceFloor
    findingCount = cls.findings.len
    for fnd in cls.findings:
      let ai = collected.toAdd[fnd.line - 1]
      let blockText = collected.units[fnd.line - 1].text
      let idDig = findingIdentity("nlid", blockText)
      findingsNodes.add(%*{"path": additions[ai].path, "unit": fnd.line,
                           "line": additions[ai].lineNo, "detected": fnd.lang,
                           "confidenceFloor": policy.nlidConfidenceFloor,
                           "textDigest": sha256Hex(blockText),
                           "identityDigest": idDig,
                           "postDecode": additions[ai].postDecode})
      matchedPaths.incl(additions[ai].path)
      current.mgetOrPut(additions[ai].path, newSeq[string]()).add(idDig)
    if inputs.scanMode == "strict" and cls.unknown > 0:
      strictUnknown = true

  metrics["matchedFiles"] = %matchedPaths.len
  metrics["findings"] = %findingCount

  var baselineSha = ""
  var baselineOrigin = ""
  var verdict = ""
  if inputs.scanMode == "migration":
    let baseRes = loadBaseline(inputs.baselinePath)
    if baseRes.isErr:
      unknowns.add(baseRes.error)
    else:
      let base = baseRes.get
      try: baselineSha = sha256Hex(readFile(inputs.baselinePath))
      except CatchableError: baselineSha = ""
      baselineOrigin = base.originCommit
      if validateBaseline(inputs, policy, base, unknowns):
        let cmp = compareBaseline(current, base)
        perFileNodes = cmp.perFile
        verdict = if cmp.newCount > 0: "FAIL" else: "PASS"
  else:
    if strictUnknown:
      verdict = "UNKNOWN"
    elif findingCount > 0:
      verdict = "FAIL"
    else:
      verdict = "PASS"

  if unknowns.len > 0:
    verdict = "UNKNOWN"

  var unknownNodes: seq[JsonNode] = @[]
  for u in unknowns: unknownNodes.add(%u)

  var report = newJObject()
  report["schemaVersion"] = %2
  report["dimension"] = %inputs.dimension
  report["claim"] = %policy.claim
  report["verdict"] = %verdict
  report["mode"] = %*{"scope": "tree", "scanMode": inputs.scanMode}
  report["policy"] = %*{"path": policy.path, "sha256": policy.sha256}
  report["binding"] = %*{
    "baseSha": (if inputs.scanMode == "migration": baselineOrigin else: ""),
    "headSha": inputs.headSha,
    "treeSha": treeSha,
    "treeDigestSha256": treeDigest,
  }
  report["metrics"] = metrics
  report["criteria"] = criteria
  report["findings"] = %findingsNodes
  report["unknowns"] = %unknownNodes
  report["assetsOutOfScope"] = %assetsOut
  report["thirdPartyOutOfScope"] = %thirdPartyOut
  report["unclassifiedPaths"] = %unclassified
  report["perFileCounts"] = %perFileNodes
  report["declaredLimitations"] = %policy.limitations
  if inputs.scanMode == "migration" and baselineSha.len > 0:
    report["binding"]["baselineSha256"] = %baselineSha
    report["binding"]["baselineOriginCommit"] = %baselineOrigin
    report["baseline"] = %*{"path": inputs.baselinePath, "sha256": baselineSha,
                            "originCommit": baselineOrigin,
                            "dimension": inputs.dimension}

  var echoLines: seq[string] = @[]
  echoLines.add(ToolName & ": " & verdict & " (dimension=" & inputs.dimension &
    ", mode=tree/" & inputs.scanMode & ", files=" & $inScopeFiles &
    ", findings=" & $findingCount & ", unknowns=" & $unknowns.len & ")")
  (verdict, report, echoLines)

# ---------------------------------------------------------------------------
# Report assembly
# ---------------------------------------------------------------------------

proc main() {.raises: [].} =
  let inputsRes = parseArgs()
  if inputsRes.isErr:
    echo ToolName & " INPUT ERROR: " & inputsRes.error
    quit(ExitUnknown)
  let inputs = inputsRes.get

  let policyRes = loadPolicy(inputs.policyPath)
  if policyRes.isErr:
    echo ToolName & " POLICY ERROR: " & policyRes.error
    quit(ExitUnknown)
  let policy = policyRes.get

  var unknowns: seq[string] = @[]
  var violations: seq[JsonNode] = @[]
  var violationKeys = initHashSet[string]()
  var additions: seq[Addition] = @[]
  var exempted: seq[string] = @[]
  var binarySkipped: seq[string] = @[]
  var submoduleChanged: seq[string] = @[]
  var renamedPaths: seq[string] = @[]

  # ── tool contract ─────────────────────────────────────────────────────
  var rgVersion = ""
  var rgSha = ""
  # ripgrep is the Script detector; the NLID dimension uses its own pinned
  # process and must not require an --rg it was never given.
  if inputs.dimension == "script-scan":
    if not fileExists(inputs.rgPath):
      unknowns.add("ripgrep binary not found: " & inputs.rgPath)
    else:
      try: rgSha = sha256Hex(readFile(inputs.rgPath))
      except CatchableError: rgSha = ""
      let v = runShell(quoteShell(inputs.rgPath) & " --version")
      if v.exitCode != 0:
        unknowns.add("ripgrep --version failed: " & detail(v.output))
      else:
        let first = v.output.splitLines()[0]
        if first.startsWith("ripgrep "):
          # Upstream release builds print "ripgrep 14.1.0 (rev <sha>)"; distro
          # builds print "ripgrep 14.1.0". The policy pins the release number,
          # not the build revision, so compare the first whitespace token.
          let rest = first["ripgrep ".len .. ^1].strip()
          let tokens = strutils.splitWhitespace(rest)
          if tokens.len > 0:
            rgVersion = tokens[0]
        if rgVersion != policy.ripgrepVersion:
          unknowns.add("ripgrep version mismatch: policy=" & policy.ripgrepVersion &
            " actual=" & rgVersion)

  var gitVersion = ""
  let gv = gitRun(inputs.repoRoot, @["--version"])
  if gv.exitCode != 0:
    unknowns.add("git --version failed: " & detail(gv.output))
  else:
    let first = gv.output.splitLines()[0]
    if first.startsWith("git version "):
      gitVersion = first["git version ".len .. ^1].strip()
    if not semverAtLeast(gitVersion, policy.gitMinVersion):
      unknowns.add("git version below policy floor: policy>=" & policy.gitMinVersion &
        " actual=" & gitVersion)

  # ── exempt path liveness ─────────────────────────────────────────────
  for ep in policy.exemptPaths:
    let tracked = gitRun(inputs.repoRoot, @["ls-files", "--error-unmatch", ep])
    if tracked.exitCode != 0:
      unknowns.add("exempt path is not tracked: " & ep)

  # ── tree scope (issue #359): full in-scope set, Migration/Strict ──────
  # A separate pipeline from the diff path below. It never resolves a diff
  # base; Migration binds the baseline origin, Strict binds no baseline.
  if inputs.mode == "tree":
    try:
      if not isHexSha(inputs.headSha):
        unknowns.add("head is not a 40-hex commit sha")
      let tr = runTree(inputs, policy, unknowns)
      var treeUnknownNodes: seq[JsonNode] = @[]
      for u in unknowns: treeUnknownNodes.add(%u)
      tr.report["unknowns"] = %treeUnknownNodes
      if unknowns.len > 0:
        tr.report["verdict"] = %"UNKNOWN"
      let treeVerdict = tr.report{"verdict"}.getStr("UNKNOWN")
      try:
        writeFile(inputs.outPath, tr.report.pretty() & "\n")
      except CatchableError as e:
        echo ToolName & " OUTPUT ERROR: " & e.msg
        quit(ExitUnknown)
      for line in tr.echoLines: echo line
      for f in tr.report{"findings"}.getElems():
        if inputs.dimension == "nlid":
          echo "  NON-ENGLISH: " & f{"path"}.getStr() & ":" &
            $f{"line"}.getInt() & " " & f{"detected"}.getStr()
        else:
          echo "  VIOLATION: " & f{"path"}.getStr() & ":" &
            $f{"line"}.getInt() & " " & f{"codePoint"}.getStr()
      for u in unknowns: echo "  UNKNOWN: " & u
      quit(case treeVerdict
           of "PASS": ExitPass
           of "FAIL": ExitFail
           else: ExitUnknown)
    except CatchableError as e:
      echo ToolName & " TREE ERROR: " & e.msg
      quit(ExitUnknown)

  # ── baseline and diff ────────────────────────────────────────────────
  var base = ""
  let baseRes = resolveBase(inputs, policy)
  if baseRes.isErr:
    unknowns.add(baseRes.error)
  else:
    base = baseRes.get

  var diffText = ""
  var mergeBase = ""
  if base.len > 0:
    let mb = gitRun(inputs.repoRoot, @["merge-base", base, inputs.headSha])
    if mb.exitCode == 0: mergeBase = mb.output.strip()
    diffText = ""
    let errPath = getTempDir() / ("script_eval_diff_" & $getCurrentProcessId() & ".err")
    let diffRun = runShell("env GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null " &
      "GIT_CONFIG_NOSYSTEM=1 LC_ALL=C git -C " & quoteShell(inputs.repoRoot) &
      " -c core.quotePath=false -c diff.renames=true" &
      " diff -U0 --no-prefix --no-color --no-ext-diff --no-textconv" &
      " --find-renames=50% --diff-algorithm=myers --submodule=short" &
      " --ignore-submodules=none " & quoteShell(base & ".." & inputs.headSha) &
      " 2>" & quoteShell(errPath))
    if diffRun.exitCode != 0:
      var errText = ""
      try:
        if fileExists(errPath):
          errText = readFile(errPath)
          removeFile(errPath)
      except CatchableError as exc:
        errText = "stderr unreadable: " & exc.msg
      unknowns.add("git diff failed (" & $diffRun.exitCode & "): " & detail(errText))
    else:
      diffText = diffRun.output

  let diffDigest = sha256Hex(diffText)
  let sections = parseDiff(diffText)

  for s in sections:
    let dst = if s.newPath.len > 0: s.newPath else: s.oldPath
    if isQuotedOrAmbiguous(s.oldPath) or isQuotedOrAmbiguous(s.newPath) or
       isQuotedOrAmbiguous(s.renameFrom) or isQuotedOrAmbiguous(s.renameTo):
      unknowns.add("quoted or ambiguous path: " & dst)
      continue
    if s.isCopy:
      unknowns.add("copy header present for " & dst &
        " (copy detection must stay disabled)")
      continue
    if s.submoduleLog:
      unknowns.add("submodule output in non-short format: " & dst)
      continue
    if s.oldMode == "160000" or s.newMode == "160000":
      submoduleChanged.add(dst)
      unknowns.add("submodule change: " & dst)
      continue
    if s.isBinary:
      if extensionOf(dst) in policy.documentExtensions:
        unknowns.add("binary document extension: " & dst)
      else:
        binarySkipped.add(dst)
      continue
    if s.isRename:
      let src = s.renameFrom
      let dstp = s.renameTo
      if src.len == 0 or dstp.len == 0:
        unknowns.add("rename without from/to: " & dst)
        continue
      let srcExempt = src in policy.exemptPaths
      let dstExempt = dstp in policy.exemptPaths
      if srcExempt and not dstExempt:
        let blob = gitShowBlob(inputs.repoRoot, inputs.headSha, dstp)
        if blob.isErr:
          unknowns.add("rename out of exempt path cannot be scanned: " & blob.error)
        else:
          let content = blob.get
          if not isValidUtf8(content):
            unknowns.add("invalid UTF-8 in renamed destination: " & dstp)
          else:
            var ln = 1
            for l in content.splitLines():
              additions.add(Addition(path: dstp, lineNo: ln, content: l))
              inc ln
            renamedPaths.add(src & " -> " & dstp & " (full destination scan)")
      elif not srcExempt and dstExempt:
        if dstp.endsWith(".json"):
          let blob = gitShowBlob(inputs.repoRoot, inputs.headSha, dstp)
          if blob.isErr:
            unknowns.add("renamed exempt JSON unreadable: " & blob.error)
          else:
            try:
              discard parseJson(blob.get)
            except CatchableError:
              unknowns.add("renamed exempt JSON does not parse: " & dstp)
        renamedPaths.add(src & " -> " & dstp & " (exempt destination)")
      else:
        renamedPaths.add(src & " -> " & dstp)
      continue
    if dst in policy.exemptPaths:
      exempted.add(dst)
      continue
    for a in s.additions:
      if not isValidUtf8(a.content):
        unknowns.add("invalid UTF-8: " & dst & ":" & $a.lineNo)
        continue
      additions.add(Addition(path: dst, lineNo: a.lineNo, content: a.content))

  # ── decode-before-judge (issue #359, opt-in) ─────────────────────────
  # When the policy enables `decode`, transform every added line through the
  # deterministic decoder so ASCII escape channels cannot hide non-Latin
  # content from the Script judge. Fail-closed: a malformed escape is a
  # blocking UNKNOWN, never a pass. When disabled this is a no-op and the
  # wire bytes are judged verbatim (pre-existing behavior).
  if policy.decodeEnabled and unknowns.len == 0:
    for i in 0 ..< additions.len:
      let decoded = decodeText(additions[i].content)
      if decoded.isErr:
        unknowns.add("decode failed at " & additions[i].path & ":" &
          $additions[i].lineNo & ": " & decoded.error)
        continue
      let outStr = decoded.get
      # postDecode is true only when decoding INTRODUCED a non-ASCII code point
      # that the wire bytes did not already carry; a literal Hangul line is
      # judged as before, so the provenance bit answers "did an escape channel
      # smuggle this in".
      if not hasNonAscii(additions[i].content) and hasNonAscii(outStr):
        additions[i].postDecode = true
      additions[i].content = outStr

  # ── NLID dimension (issue #359 Stage A): judge decoded prose units ────
  # Reuses the diff/decode pipeline above; only the detector and adjudication
  # differ. Wrapped so any unexpected error is a blocking UNKNOWN, never a
  # crash or a pass.
  if inputs.dimension == "nlid":
    try:
      # Tree scope is adjudicated earlier (runTree); reaching here means diff.
      if not policy.nlidPresent:
        unknowns.add("policy has no nlid block (required for --dimension nlid)")
      # optional binding verification when the caller supplies the artifacts
      for pair in [("--nlid-model", inputs.nlidModel, policy.nlidModelSha),
                   ("--nlid-entities", inputs.nlidEntities, policy.nlidEntitiesSha),
                   ("--glossary", inputs.glossaryPath, policy.nlidGlossarySha)]:
        let got = optionalFileSha(pair[1])
        if pair[1].len > 0 and got.len > 0 and got != pair[2]:
          unknowns.add(pair[0] & " sha256 " & got & " != policy " & pair[2])
      # A diff carries only added lines; unchanged fence delimiters are absent,
      # so read the head blob to learn which added lines are fenced code and
      # never judge those as prose (issue #359 FP: a diagram inside a fence was
      # classified nld/fra when only its middle lines were added).
      var fencedByPath = initTable[string, HashSet[int]]()
      for a in additions:
        if isProsePath(a.path) and not fencedByPath.hasKey(a.path):
          let blob = gitShowBlob(inputs.repoRoot, inputs.headSha, a.path)
          if blob.isOk:
            fencedByPath[a.path] = fencedCodeLines(blob.get)
      let collected = collectNlidUnits(additions, fencedByPath)
      let units = collected.units
      let unitToAdd = collected.toAdd
      var dets: seq[NlidDetection] = @[]
      if units.len > 0 and unknowns.len == 0:
        dets = runNlidDetector(inputs, units, unknowns)
      let cls = classifyNlid(units, dets, policy.nlidMinimumLength,
                             policy.nlidConfidenceFloor)
      var findingNodes: seq[JsonNode] = @[]
      for fnd in cls.findings:
        let ai = unitToAdd[fnd.line - 1]
        findingNodes.add(%*{"path": additions[ai].path, "unit": fnd.line,
                            "line": additions[ai].lineNo, "detected": fnd.lang,
                            "confidenceFloor": policy.nlidConfidenceFloor,
                            "postDecode": additions[ai].postDecode})
      var unknownNodes: seq[JsonNode] = @[]
      for u in unknowns: unknownNodes.add(%u)
      let verdict =
        if unknowns.len > 0: "UNKNOWN"
        elif cls.nonEnglish > 0: "FAIL"
        else: "PASS"
      let report = %*{
        "schemaVersion": 2,
        "dimension": "nlid",
        "claim": policy.claim,
        "verdict": verdict,
        "mode": {"scope": inputs.mode, "scanMode": inputs.scanMode},
        "policy": {"path": policy.path, "sha256": policy.sha256},
        "detectors": [
          {"id": "nlid", "name": policy.nlidDetector, "version": policy.nlidVersion,
           "modelSha256": policy.nlidModelSha, "entitiesSha256": policy.nlidEntitiesSha,
           "glossarySha256": policy.nlidGlossarySha}
        ],
        "binding": {"baseSha": base, "headSha": inputs.headSha,
                    "mergeBaseSha": mergeBase, "diffDigestSha256": diffDigest},
        "criteria": {"nonEnglish": cls.nonEnglish, "unknown": cls.unknown,
                     "belowConfidenceFloor": cls.belowConfidenceFloor,
                     "disallowedScript": 0, "koreanLocaleAssets": 0},
        "findings": findingNodes,
        "unknowns": unknownNodes,
        "declaredLimitations": policy.limitations,
      }
      try:
        writeFile(inputs.outPath, report.pretty() & "\n")
      except CatchableError as e:
        echo ToolName & " OUTPUT ERROR: " & e.msg
        quit(ExitUnknown)
      echo ToolName & ": " & verdict & " (dimension=nlid, units=" & $units.len &
        ", nonEnglish=" & $cls.nonEnglish & ", unknown=" & $cls.unknown & ")"
      for f in findingNodes:
        echo "  NON-ENGLISH: " & f{"path"}.getStr() & ":" &
          $f{"line"}.getInt() & " " & f{"detected"}.getStr()
      for u in unknowns: echo "  UNKNOWN: " & u
      quit(case verdict
           of "PASS": ExitPass
           of "FAIL": ExitFail
           else: ExitUnknown)
    except CatchableError as e:
      echo ToolName & " NLID ERROR: " & e.msg
      quit(ExitUnknown)

  # ── scan the collected added lines with the pinned detector ──────────
  var scanPath = ""
  if additions.len > 0 and unknowns.len == 0:
    scanPath = getTempDir() / ("script_eval_scan_" & $getCurrentProcessId() & ".txt")
    try:
      var f = open(scanPath, fmWrite)
      for a in additions:
        f.write(a.content)
        f.write("\n")
      f.close()
    except CatchableError as e:
      unknowns.add("cannot write scan file: " & e.msg)

  if scanPath.len > 0:
    var pattern = "[^\\x00-\\x7F"
    for s in policy.allowedScripts:
      pattern.add("\\p{" & s & "}")
    pattern.add("]")
    let cmd = quoteShell(inputs.rgPath) & " --no-config -o -n --text -e " &
      quoteShell(pattern) & " -- " & quoteShell(scanPath)
    let r = runShell(cmd)
    if r.exitCode == 0:
      for line in r.output.splitLines():
        if line.len == 0: continue
        let idx = line.find(':')
        if idx < 0:
          unknowns.add("unparseable ripgrep output: " & detail(line))
          continue
        var recNo = 0
        try: recNo = parseInt(line[0 ..< idx])
        except ValueError:
          unknowns.add("unparseable ripgrep line number: " & detail(line))
          continue
        if recNo < 1 or recNo > additions.len:
          unknowns.add("ripgrep line number out of range: " & $recNo)
          continue
        let m = line[idx+1 .. ^1]
        if m.len == 0:
          unknowns.add("empty ripgrep match on line " & $recNo)
          continue
        let rec = additions[recNo-1]
        var cp = ""
        try:
          let rune = runeAt(m, 0)
          cp = "U+" & toHex(ord(rune), 4)
        except CatchableError:
          unknowns.add("cannot decode matched code point at " & rec.path & ":" & $rec.lineNo)
          continue
        let key = rec.path & ":" & $rec.lineNo & ":" & cp
        if key notin violationKeys:
          violationKeys.incl(key)
          violations.add(%*{"path": rec.path, "line": rec.lineNo,
                            "codePoint": cp, "postDecode": rec.postDecode})
    elif r.exitCode == 1:
      discard
    else:
      unknowns.add("ripgrep exited " & $r.exitCode & ": " & detail(r.output))

  if scanPath.len > 0:
    try: removeFile(scanPath)
    except CatchableError: discard  # axiom:best-effort(temp scan file cleanup — verdict already fixed)

  let verdict =
    if unknowns.len > 0: "UNKNOWN"
    elif violations.len > 0: "FAIL"
    else: "PASS"

  var scannedPaths = initHashSet[string]()
  for a in additions: scannedPaths.incl(a.path)

  var violationNodes: seq[JsonNode] = @[]
  for v in violations: violationNodes.add(v)
  var unknownNodes: seq[JsonNode] = @[]
  for u in unknowns: unknownNodes.add(%u)

  let report = %*{
    "schemaVersion": 1,
    "dimension": "script-scan",
    "claim": policy.claim,
    "verdict": verdict,
    "policy": {"path": policy.path, "sha256": policy.sha256},
    "tool": {"name": "ripgrep", "version": rgVersion, "sha256": rgSha,
             "path": inputs.rgPath},
    "git": {"version": gitVersion, "minVersion": policy.gitMinVersion},
    "decode": {"enabled": policy.decodeEnabled},
    "binding": {
      "baseSha": base,
      "headSha": inputs.headSha,
      "mergeBaseSha": mergeBase,
      "baselineCommit": policy.baselineCommit,
      "diffDigestSha256": diffDigest,
    },
    "addedLineCount": additions.len,
    "scannedFileCount": scannedPaths.len,
    "exemptedChangedPaths": exempted,
    "binarySkipped": binarySkipped,
    "submoduleChanged": submoduleChanged,
    "renamedPaths": renamedPaths,
    "violations": violationNodes,
    "unknowns": unknownNodes,
    "declaredLimitations": policy.limitations,
  }

  try:
    writeFile(inputs.outPath, report.pretty() & "\n")
  except CatchableError as e:
    echo ToolName & " OUTPUT ERROR: " & e.msg
    quit(ExitUnknown)

  echo ToolName & ": " & verdict & " (added=" & $additions.len &
    ", violations=" & $violations.len & ", unknowns=" & $unknowns.len & ")"
  for v in violations:
    echo "  VIOLATION: " & v{"path"}.getStr() & ":" &
      $v{"line"}.getInt() & " " & v{"codePoint"}.getStr()
  for u in unknowns:
    echo "  UNKNOWN: " & u
  quit(case verdict
       of "PASS": ExitPass
       of "FAIL": ExitFail
       else: ExitUnknown)

when isMainModule:
  main()