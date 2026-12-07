## publication_nlid_classify.nim — pure NLID adjudication core (issue #359,
## Stage A).
##
## WHY: the NLID detector (a pinned Node + franc-min process, ADR-0050 §c) runs
## at the I/O boundary and answers one language/confidence pair per text unit.
## The *judgment* — turning those answers into the closed criterion counters and
## findings of english_only_policy.md §2.3 — is a pure, deterministic function
## with no I/O, no locale, and no environment reads. Keeping it here (the same
## posture as publication_decode.nim) means the adjudication logic is
## test-pinned directly, without a detector runtime, and the external process is
## only ever asked "what language is this line".
##
## EXACT CONTRACT (fixed by english_only_policy.md §2.3 / §10, ADR-0050 §c.3):
##   For each unit, in declaration order:
##     - no detection for the unit's line         -> UNKNOWN (fail-closed: the
##                                                    detector must answer every
##                                                    unit it was given);
##     - rune length < minimumLength              -> UNKNOWN (too short to
##                                                    adjudicate; never `en`);
##     - lang is "" or "und"                      -> UNKNOWN (undetermined is
##                                                    NEVER treated as `en`);
##     - confidence < confidenceFloor             -> belowConfidenceFloor++ and
##                                                    UNKNOWN (a below-floor guess
##                                                    is not evidence);
##     - lang != "en"                             -> nonEnglish++ and a finding;
##     - otherwise                                -> ok (English).
##   The counters (`nonEnglish`, `unknown`, `belowConfidenceFloor`) are reported
##   SEPARATELY and are never summed (english_only_policy.md §2.4).
##
## This is a PURE function: no I/O, no `raises`. The evaluator maps
## `unknown > 0` to an UNKNOWN (blocking) verdict and otherwise `nonEnglish > 0`
## to FAIL.

import std/[sets, strutils, tables]
import core/trusted/layer_declaration

axiomLayer "tools"

type
  NlidUnit* = object
    line*: int       ## 1-based source line of the unit (report localisation)
    text*: string    ## decoded unit text the detector was asked about

  NlidDetection* = object
    line*: int
    lang*: string        ## detector language token ("en", "fr", "und", ...)
    confidence*: float    ## detector confidence in [0.0, 1.0]

  NlidFinding* = object
    line*: int
    lang*: string
    confidence*: float

  NlidClassification* = object
    nonEnglish*: int
    unknown*: int
    belowConfidenceFloor*: int
    findings*: seq[NlidFinding]

proc runeCount(s: string): int =
  ## Total code-point count, tolerant of malformed bytes (each stray byte counts
  ## as one). The evaluator validates UTF-8 before this point; this stays total
  ## so the pure core never raises.
  var i = 0
  while i < s.len:
    let b = uint8(s[i])
    if b < 0x80'u8:
      inc i
    elif b < 0xC0'u8:
      inc i
    elif b < 0xE0'u8:
      i += (if i + 1 < s.len: 2 else: s.len - i)
    elif b < 0xF0'u8:
      i += (if i + 2 < s.len: 3 else: s.len - i)
    else:
      i += (if i + 3 < s.len: 4 else: s.len - i)
    inc result

proc classifyNlid*(units: seq[NlidUnit]; detections: seq[NlidDetection];
                   minimumLength: int; confidenceFloor: float):
                   NlidClassification {.raises: [].} =
  ## Pure judgment over one batch of units and the detector's answers.
  ## See the module contract above. The first detection for a given line wins;
  ## an absent detection is UNKNOWN, never an implicit `en`.
  var byLine = initTable[int, NlidDetection]()
  for d in detections:
    if d.line notin byLine:
      byLine[d.line] = d

  for u in units:
    let d = byLine.getOrDefault(u.line)
    if d.line == 0:            # no detection for this 1-based unit line
      inc result.unknown
      continue
    if runeCount(u.text) < minimumLength:
      inc result.unknown
      continue
    if d.lang.len == 0 or d.lang == "und":
      inc result.unknown
      continue
    if d.confidence < confidenceFloor:
      inc result.belowConfidenceFloor
      inc result.unknown
      continue
    if d.lang != "en":
      inc result.nonEnglish
      result.findings.add(NlidFinding(line: u.line, lang: d.lang,
                                      confidence: d.confidence))

# ---------------------------------------------------------------------------
# Prose-unit extraction (issue #359, false-positive prevention)
# ---------------------------------------------------------------------------
## WHY (measured 2026-12-01): `franc-min` normalizes its top language to
## confidence 1.0, so `confidenceFloor` cannot filter a bad guess. Judged
## per-line, short English fragments — a markdown heading, a bullet, a line
## dominated by inline code — are misclassified as `fra`/`nld`/`tgl` at 1.0 and
## FAIL the dimension. Judged as a contiguous prose block, the same English text
## is classified `en`, while real French/Spanish prose stays non-English.
## Therefore a "unit" is a contiguous block of added prose lines: structural
## lines (headings, fenced code) and pure code/punctuation lines are excluded,
## inline code/link markup is stripped, and consecutive prose lines are joined
## so the detector has the trigram mass it needs. See
## docs/spec/359_nlid_gate_design.md §2.3.

type
  NlidLine* = object
    lineNo*: int    ## 1-based source line of this added prose line
    text*: string   ## the added line's decoded content

  NlidBlock* = object
    startLineNo*: int  ## source line of the block's first prose line
    firstIdx*: int     ## index into the input seq of that first line
    text*: string      ## normalized, space-joined prose text

func isAsciiLetter(c: char): bool {.raises: [].} =
  (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z')

func hasAsciiLetter(s: string): bool {.raises: [].} =
  for c in s:
    if isAsciiLetter(c):
      return true
  false

func isDigestToken(s: string): bool {.raises: [].} =
  ## A whitespace-free hexadecimal digest is machine data, not prose. National
  ## language identification guesses a language from letter-frequency trigrams,
  ## so a 64-hex sha256 anchor (for example `data/expected_merkle_root.txt`)
  ## is misread as Romanian or Somali prose. Judge it as a code token, the same
  ## way other whitespace-free symbol runs are excluded from prose units.
  if s.len < 32:
    return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f', 'A'..'F'}:
      return false
  true

func collapseSpaces(s: string): string {.raises: [].} =
  var acc = ""
  var prevSpace = true
  for c in s:
    if c == ' ' or c == '\t':
      if not prevSpace:
        acc.add(' ')
      prevSpace = true
    else:
      acc.add(c)
      prevSpace = false
  acc.strip()

func stripInlineProse(s: string): string {.raises: [].} =
  ## Remove markdown inline code spans and link targets so code tokens do not
  ## skew the language model. `[text](url)` keeps `text`; `` `code` `` is
  ## dropped. Pure, total over any bytes.
  var res = ""
  var i = 0
  while i < s.len:
    let c = s[i]
    if c == '`':
      inc i
      while i < s.len and s[i] != '`':
        inc i
      if i < s.len:
        inc i
      res.add(' ')
    elif c == '[':
      var j = i + 1
      while j < s.len and s[j] != ']':
        inc j
      if j + 1 < s.len and s[j + 1] == '(':
        res.add(s[i + 1 ..< j])
        var k = j + 2
        while k < s.len and s[k] != ')':
          inc k
        i = if k < s.len: k + 1 else: k
      else:
        res.add(c)
        inc i
    else:
      res.add(c)
      inc i
  res

func normalizeProseLine(s: string): string {.raises: [].} =
  ## Strip leading structural markers (blockquote, list bullet, ordered list,
  ## table pipes) and inline code/link markup, then collapse whitespace.
  var t = s.strip()
  while t.startsWith(">"):
    t = t[1 .. ^1].strip()
  var stripping = true
  while stripping:
    stripping = false
    if t.len >= 2 and t[0] in {'-', '*', '+'} and t[1] == ' ':
      t = t[2 .. ^1].strip()
      stripping = true
    else:
      var d = 0
      while d < t.len and t[d] in {'0'..'9'}:
        inc d
      if d > 0 and d < t.len and t[d] == '.':
        t = t[d + 1 .. ^1].strip()
        stripping = true
  if t.len > 0 and t[0] == '|':
    t = t[1 .. ^1]
  if t.len > 0 and t[^1] == '|':
    t = t[0 ..< t.len - 1]
  collapseSpaces(stripInlineProse(t))

func isStructuralProseLine(s: string): bool {.raises: [].} =
  ## A line that is never a prose unit: blank, markdown heading, or a code
  ## fence delimiter. Fenced code *content* is handled by the fence state.
  let t = s.strip()
  if t.len == 0:
    return true
  if t.startsWith("#"):
    return true
  if t.startsWith("```") or t.startsWith("~~~"):
    return true
  false

func buildNlidBlocks*(lines: seq[NlidLine]): seq[NlidBlock] {.raises: [].} =
  ## Pure: segment one contiguous run of added lines (consecutive source lines
  ## of one file) into prose blocks. Blocks break at blank/heading/fence lines
  ## and at lines with no alphabetic prose; fenced code is skipped; consecutive
  ## prose lines are joined so the detector has enough trigram mass.
  var cur: seq[string] = @[]
  var curFirst = -1
  var curStart = 0
  var inFence = false
  template flush() =
    if cur.len > 0:
      result.add(NlidBlock(startLineNo: curStart, firstIdx: curFirst,
                           text: cur.join(" ")))
      cur = @[]
      curFirst = -1
  for idx in 0 ..< lines.len:
    let raw = lines[idx].text
    let t = raw.strip()
    if t.startsWith("```") or t.startsWith("~~~"):
      flush()
      inFence = not inFence
      continue
    if inFence:
      continue
    if isStructuralProseLine(raw):
      flush()
      continue
    let norm = normalizeProseLine(raw)
    if norm.len == 0 or not hasAsciiLetter(norm):
      flush()
      continue
    if isDigestToken(norm):
      flush()
      continue
    if cur.len == 0:
      curFirst = idx
      curStart = lines[idx].lineNo
    cur.add(norm)
  flush()

func fencedCodeLines*(content: string): HashSet[int] {.raises: [].} =
  ## 1-based line numbers that are fenced-code delimiters or lie inside a
  ## fenced code block. A diff carries only added lines, so a line whose fence
  ## delimiters are unchanged context must still be excluded from prose units;
  ## the caller derives this from the full head blob, not the diff, so code
  ## inside a fence is never judged as prose (issue #359 FP, e.g. a diagram in
  ## `docs/spec/publication_integrity_gate.md`).
  result = initHashSet[int]()
  var inFence = false
  var ln = 0
  for line in content.splitLines():
    inc ln
    let t = line.strip()
    if t.startsWith("```") or t.startsWith("~~~"):
      result.incl(ln)
      inFence = not inFence
    elif inFence:
      result.incl(ln)
