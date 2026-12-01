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

import std/tables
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
