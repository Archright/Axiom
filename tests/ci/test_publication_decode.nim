## test_publication_decode.nim — the #359 decode-before-judge transform.
##
## WHY (§0.8/§0.9 no theater): the escape channel (`\uD55C\uAE00`, `&#54620;`)
## is exactly what lets non-Latin content pass the Script detector as ASCII.
## A decoder that silently passes bad input, double-decodes, or drops an escape
## is a hole. These tests pin the closed behaviour: what decodes, what is left
## literal, and what is a blocking error (UNKNOWN).
##
## Pure function: no git, no rg, no node, no network. Runs anywhere.

import std/[unittest, tables, strutils]
import tools/ci/publication_decode

proc dec(s: string): string =
  let r = decodeText(s)
  if r.isErr:
    "<ERR>"
  else:
    r.get

proc isDecodeErr(s: string): bool =
  decodeText(s).isErr

suite "publication_decode — Unicode escapes":

  test "\\uHHHH decodes to the code point":
    check dec("a\\u0041b") == "aAb"
    # U+C548 and U+B155 are Hangul syllables.
    check dec("\\uC548\\uB155") == "\xEC\x95\x88\xEB\x85\x95"

  test "surrogate pair combines into one code point (U+1F600)":
    check dec("\\uD83D\\uDE00") == "\xF0\x9F\x98\x80"

  test "braced \\u{...} and 8-digit \\U forms":
    check dec("\\u{1F600}") == "\xF0\x9F\x98\x80"
    check dec("\\U0001F600") == "\xF0\x9F\x98\x80"
    check dec("\\u{41}") == "A"

  test "\\xHH decodes as U+00HH":
    check dec("\\x41\\xE9") == "A\xC3\xA9"

  test "lone high surrogate is a blocking error":
    check isDecodeErr("\\uD83Dx")
  test "lone low surrogate is a blocking error":
    check isDecodeErr("\\uDE00")

  test "malformed \\u{...} (no closing brace) is a blocking error":
    check isDecodeErr("\\u{1234")
  test "\\u{...} over U+10FFFF is a blocking error":
    check isDecodeErr("\\u{110000}")

  test "bare backslash passes through verbatim":
    check dec("a\\b") == "a\\b"
    check dec("C:\\temp\\file") == "C:\\temp\\file"

suite "publication_decode — HTML character references":

  test "decimal numeric reference":
    check dec("&#54620;") == "\xED\x95\x9C"   # U+D55C
  test "hex numeric reference (lower and upper x)":
    check dec("&#xc548;") == "\xEC\x95\x88"   # U+C548
    check dec("&#XC548;") == "\xEC\x95\x88"

  test "NUL, out-of-range and surrogate -> U+FFFD":
    check dec("&#0;") == "\xEF\xBF\xBD"
    check dec("&#x110000;") == "\xEF\xBF\xBD"
    check dec("&#xD800;") == "\xEF\xBF\xBD"

  test "unknown named reference is left literal":
    check dec("&notarealentity;") == "&notarealentity;"

  test "named reference resolves against the pinned table":
    var t = initTable[string, string]()
    t["amp"] = "&"
    t["lt"] = "<"
    check decodeText("a &amp; b &lt; c", t).get == "a & b < c"

  test "no double decoding: &amp;lt; -> &lt; (once)":
    var t = initTable[string, string]()
    t["amp"] = "&"
    check decodeText("&amp;lt;", t).get == "&lt;"

  test "unterminated numeric reference is literal":
    check dec("&#54") == "&#54"

suite "publication_decode — provenance and composition":

  test "postDecode bit: escaped Hangul becomes non-ASCII":
    let decoded = dec("\\uD55C\\uAE00")
    check decoded == "\xED\x95\x9C\xEA\xB8\x80"   # U+D55C U+AE00
    var nonAscii = false
    for ch in decoded:
      if ord(ch) > 0x7F: nonAscii = true
    check nonAscii

  test "mixing an escape and a literal passes both through":
    check dec("ok \\uC548 done") == "ok \xEC\x95\x88 done"

  test "empty input is empty output":
    check dec("") == ""

  test "identical input -> identical output (determinism)":
    let a = dec("x\\uC548y&#54620;z")
    let b = dec("x\\uC548y&#54620;z")
    check a == b

  test "trailing backslash is a bare backslash (verbatim), not an error":
    check dec("abc\\") == "abc\\"
  test "truncated \\uHHHH is a blocking error (never silent)":
    check isDecodeErr("abc\\u12")
