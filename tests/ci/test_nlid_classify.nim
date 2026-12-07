## test_nlid_classify.nim — the #359 NLID adjudication core.
##
## WHY (§0.8/§0.9 no theater): the NLID dimension exists to catch Latin-script
## non-English prose the Script detector allows. If the adjudication core maps a
## below-floor guess, an `und`, a too-short span, or a missing detector answer to
## an implicit `en` PASS, the dimension is a lie. These tests pin the closed
## behaviour: the exact criterion counters and the finding set.
##
## Pure function: no git, no rg, no node, no network. Runs anywhere.

import std/[sets, strutils, unittest]
import tools/ci/publication_nlid_classify

const Floor = 0.90
const MinLen = 40

proc unit(line: int; text: string): NlidUnit =
  NlidUnit(line: line, text: text)

proc det(line: int; lang: string; conf: float): NlidDetection =
  NlidDetection(line: line, lang: lang, confidence: conf)

proc nl(line: int; text: string): NlidLine =
  NlidLine(lineNo: line, text: text)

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

suite "nlid prose-block unit extraction (issue #359 false-positive fix)":

  test "heading is structural, not a unit; consecutive prose lines join":
    let lines = @[nl(1, "## 11. Owner decision"), nl(2, "The gateway owns the"),
                  nl(3, "commit boundary.")]
    let blocks = buildNlidBlocks(lines)
    check blocks.len == 1
    check blocks[0].firstIdx == 1
    check blocks[0].startLineNo == 2
    check blocks[0].text == "The gateway owns the commit boundary."

  test "inline code is stripped, not judged as a language token":
    let lines = @[nl(1, "`src/gate/gateway.nim:445` keeps the door.")]
    let blocks = buildNlidBlocks(lines)
    check blocks.len == 1
    check blocks[0].text == "keeps the door."

  test "markdown link keeps its text, drops the url":
    let lines = @[nl(1, "See [the contract](https://example.com/x) for why.")]
    let blocks = buildNlidBlocks(lines)
    check blocks.len == 1
    check blocks[0].text.contains("contract")
    check not blocks[0].text.contains("https")

  test "fenced code is skipped entirely":
    let lines = @[nl(1, "prose before the fence."),
                  nl(2, "```"), nl(3, "let x = 1"), nl(4, "```"),
                  nl(5, "prose after the fence.")]
    let blocks = buildNlidBlocks(lines)
    check blocks.len == 2
    check blocks[0].text == "prose before the fence."
    check blocks[1].text == "prose after the fence."

  test "blank line splits blocks":
    let lines = @[nl(1, "first paragraph."), nl(2, ""), nl(3, "second paragraph.")]
    let blocks = buildNlidBlocks(lines)
    check blocks.len == 2
    check blocks[0].text == "first paragraph."
    check blocks[1].text == "second paragraph."

  test "pure code/punctuation line is excluded":
    let lines = @[nl(1, "normal prose line here."), nl(2, "=== --- +++"),
                  nl(3, "more prose follows.")]
    let blocks = buildNlidBlocks(lines)
    check blocks.len == 2
    check blocks[0].text == "normal prose line here."
    check blocks[1].text == "more prose follows."

  test "whitespace-free hex digest is not a prose unit":
    let lines = @[nl(1, "4e08b7a60e0547c54f92fa8126366033aee8cd8eac5ce533ce555c720302b651")]
    let blocks = buildNlidBlocks(lines)
    check blocks.len == 0

  test "uppercase hex digest is not a prose unit":
    let lines = @[nl(1, "4E08B7A60E0547C54F92FA8126366033AEE8CD8EAC5CE533CE555C720302B651")]
    let blocks = buildNlidBlocks(lines)
    check blocks.len == 0

  test "a digest line splits surrounding prose blocks":
    let lines = @[nl(1, "prose above the anchor."),
                  nl(2, "c6d0cf958ee224b6cb17ec1318abfe00f273f09bd46e80e46724bb7822ab3200"),
                  nl(3, "prose below the anchor.")]
    let blocks = buildNlidBlocks(lines)
    check blocks.len == 2
    check blocks[0].text == "prose above the anchor."
    check blocks[1].text == "prose below the anchor."

  test "a digest token inside a sentence keeps the line as prose":
    let lines = @[nl(1, "The anchor 4e08b7a60e0547c54f92fa8126366033aee8cd8eac5ce5 is English prose.")]
    let blocks = buildNlidBlocks(lines)
    check blocks.len == 1

  test "a short hex-like token does not exclude the line":
    let lines = @[nl(1, "deadbeef is a short technical token.")]
    let blocks = buildNlidBlocks(lines)
    check blocks.len == 1

  test "leading list markers are stripped, bullets join into one block":
    let lines = @[nl(1, "- first bullet point"), nl(2, "- second bullet point")]
    let blocks = buildNlidBlocks(lines)
    check blocks.len == 1
    check blocks[0].text == "first bullet point second bullet point"

  test "French prose is preserved for detection (not stripped)":
    let lines = @[nl(1, FrLong)]
    let blocks = buildNlidBlocks(lines)
    check blocks.len == 1
    check blocks[0].text == FrLong

  test "fencedCodeLines marks delimiters and interior lines only":
    let doc = "line one\n```\ncode a\ncode b\n```\nafter\n~~~\ntilde\n~~~\nend"
    let f = fencedCodeLines(doc)
    check 1 notin f
    check 2 in f   # ```
    check 3 in f   # code
    check 4 in f   # code
    check 5 in f   # ```
    check 6 notin f
    check 7 in f   # ~~~
    check 8 in f   # code
    check 9 in f   # ~~~
    check 10 notin f

  test "fencedCodeLines ignores non-fence content":
    let f = fencedCodeLines("a\nb\n\nc")
    check f.len == 0
