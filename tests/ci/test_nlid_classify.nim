## test_nlid_classify.nim — the #359 NLID adjudication core.
##
## WHY (§0.8/§0.9 no theater): the NLID dimension exists to catch Latin-script
## non-English prose the Script detector allows. If the adjudication core maps a
## below-floor guess, an `und`, a too-short span, or a missing detector answer to
## an implicit `en` PASS, the dimension is a lie. These tests pin the closed
## behaviour: the exact criterion counters and the finding set.
##
## Pure function: no git, no rg, no node, no network. Runs anywhere.

import std/unittest
import tools/ci/publication_nlid_classify

const Floor = 0.90
const MinLen = 40

proc unit(line: int; text: string): NlidUnit =
  NlidUnit(line: line, text: text)

proc det(line: int; lang: string; conf: float): NlidDetection =
  NlidDetection(line: line, lang: lang, confidence: conf)

# Long enough (> 40 runes) English / foreign sentences.
const EnLong = "This line is an ordinary English sentence with enough characters."
const FrLong = "Ceci est une phrase francaise qui contient assez de caracteres."

suite "nlid classify — closed criterion counters (issue #359 §2.3)":

  test "English unit -> ok, zero counters, no findings":
    let c = classifyNlid(@[unit(1, EnLong)], @[det(1, "en", 0.99)], MinLen, Floor)
    check c.nonEnglish == 0
    check c.unknown == 0
    check c.belowConfidenceFloor == 0
    check c.findings.len == 0

  test "French unit -> nonEnglish + a finding":
    let c = classifyNlid(@[unit(1, FrLong)], @[det(1, "fr", 0.97)], MinLen, Floor)
    check c.nonEnglish == 1
    check c.unknown == 0
    check c.findings.len == 1
    check c.findings[0].lang == "fr"
    check c.findings[0].line == 1

  test "undetermined ('und') -> UNKNOWN, never en":
    let c = classifyNlid(@[unit(1, FrLong)], @[det(1, "und", 0.99)], MinLen, Floor)
    check c.nonEnglish == 0
    check c.unknown == 1

  test "empty language token -> UNKNOWN":
    let c = classifyNlid(@[unit(1, FrLong)], @[det(1, "", 0.99)], MinLen, Floor)
    check c.unknown == 1
    check c.nonEnglish == 0

  test "below confidence floor -> belowConfidenceFloor AND unknown (not a finding)":
    let c = classifyNlid(@[unit(1, FrLong)], @[det(1, "fr", 0.50)], MinLen, Floor)
    check c.belowConfidenceFloor == 1
    check c.unknown == 1
    check c.nonEnglish == 0
    check c.findings.len == 0

  test "below minimum length -> UNKNOWN even for a confident foreign answer":
    let short = "trop court"   # < 40 runes
    let c = classifyNlid(@[unit(1, short)], @[det(1, "fr", 0.99)], MinLen, Floor)
    check c.unknown == 1
    check c.nonEnglish == 0

  test "missing detection for a unit -> UNKNOWN (fail-closed, never implicit en)":
    let c = classifyNlid(@[unit(1, EnLong)], @[], MinLen, Floor)
    check c.unknown == 1
    check c.nonEnglish == 0

  test "counters are separate and never summed (one of each)":
    let units = @[unit(1, FrLong), unit(2, FrLong), unit(3, "too short")]
    let dets = @[det(1, "fr", 0.97), det(2, "es", 0.60), det(3, "fr", 0.99)]
    let c = classifyNlid(units, dets, MinLen, Floor)
    check c.nonEnglish == 1              # line 1: confident non-en
    check c.belowConfidenceFloor == 1    # line 2: en/es guess below floor
    check c.unknown == 2                 # line 2 (below floor) + line 3 (short)
    check c.findings.len == 1
    check c.findings[0].line == 1

  test "duplicate detection lines: first wins, no double counting":
    let units = @[unit(1, FrLong)]
    let dets = @[det(1, "en", 0.99), det(1, "fr", 0.99)]
    let c = classifyNlid(units, dets, MinLen, Floor)
    check c.nonEnglish == 0
    check c.unknown == 0
