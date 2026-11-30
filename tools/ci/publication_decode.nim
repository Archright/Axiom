## publication_decode.nim — decode-before-judge transform for the
## publication-integrity script-scan / NLID dimensions (issue #359, Stage A).
##
## WHY: the Unicode Script detector (and the future NLID detector) judge the
## bytes on the wire. ASCII escape channels hide non-Latin / non-English
## content from that judge: `\uD55C\uAE00`, `&#54620;`, etc. are pure ASCII yet
## decode to Hangul. This module is the single, pure, deterministic
## `string -> string` transform that closes that channel BEFORE adjudication.
##
## EXACT CONTRACT:
##   - one left-to-right pass; output is never rescanned (no double decoding,
##     so `&amp;lt;` decodes once to `&lt;`, not twice);
##   - decoded channels:
##       * Unicode escapes: `\uHHHH` (4 hex), `\u{HEX}` (1..6 hex),
##         `\UHHHHHHHH` (8 hex), `\xHH` (2 hex -> U+00HH);
##         an adjacent high/low surrogate pair combines into one code point;
##       * HTML numeric character references: `&#DDD;` and `&#xHH;`/`&#XHH;`;
##       * HTML named character references: `&name;` resolved against a
##         caller-supplied pinned table (WHATWG entities.json). An unknown
##         name is left LITERAL (not a live reference);
##   - a bare backslash / ampersand not opening a recognised sequence passes
##     through verbatim (ASCII either way);
##   - HTML numeric replacement follows the HTML Standard: U+0000, out of
##     range, and surrogate code points become U+FFFD; otherwise the code
##     point is emitted. (The 0x80..0x9F windows-1252 remap is part of the
##     pinned-table wiring and is declared in the evaluator report, not here.)
##
## FAIL-CLOSED: an invalid escape (lone surrogate, `\u{}` with no hex, a
## value > U+10FFFF, truncated) is an Err. The caller maps Err -> UNKNOWN,
## which is blocking, never a pass (english_only_policy.md §10).
##
## This is a PURE function: no I/O, no locale, no environment reads. It is the
## deterministic seam the evaluator calls; tests pin it directly.

import std/[strutils, unicode, tables]
import core/trusted/layer_declaration
import core/results
export results

axiomLayer "tools"

const DecodeMaxCodePoint* = 0x10FFFF
const ReplacementChar* = 0xFFFD

proc isHex(c: char): bool {.inline.} =
  c in {'0'..'9', 'a'..'f', 'A'..'F'}

proc hexVal(c: char): int {.inline.} =
  case c
  of '0'..'9': ord(c) - ord('0')
  of 'a'..'f': ord(c) - ord('a') + 10
  of 'A'..'F': ord(c) - ord('A') + 10
  else: -1

proc isSurrogate(cp: int): bool {.inline.} =
  cp >= 0xD800 and cp <= 0xDFFF

proc isHighSurrogate(cp: int): bool {.inline.} =
  cp >= 0xD800 and cp <= 0xDBFF

proc isLowSurrogate(cp: int): bool {.inline.} =
  cp >= 0xDC00 and cp <= 0xDFFF

proc appendRune(outp: var string, cp: int) =
  ## Append `cp` as UTF-8. Callers guarantee cp is a valid scalar.
  if cp < 0x80:
    outp.add(char(cp))
  elif cp < 0x800:
    outp.add(char(0xC0 or (cp shr 6)))
    outp.add(char(0x80 or (cp and 0x3F)))
  elif cp < 0x10000:
    outp.add(char(0xE0 or (cp shr 12)))
    outp.add(char(0x80 or ((cp shr 6) and 0x3F)))
    outp.add(char(0x80 or (cp and 0x3F)))
  else:
    outp.add(char(0xF0 or (cp shr 18)))
    outp.add(char(0x80 or ((cp shr 12) and 0x3F)))
    outp.add(char(0x80 or ((cp shr 6) and 0x3F)))
    outp.add(char(0x80 or (cp and 0x3F)))

proc readHex(s: string, start, count: int): int =
  ## Parse `count` hex digits beginning at `start`; -1 on any non-hex or short
  ## run. `count == -1` means "as many as available" (braced form).
  var n = 0
  var i = start
  var hi = 0
  while i < s.len and (count < 0 or hi < count):
    if not isHex(s[i]): break
    n = (n shl 4) or hexVal(s[i])
    inc hi
    inc i
  if count >= 0 and hi != count:
    return -1
  if hi == 0:
    return -1
  if n > DecodeMaxCodePoint:
    return -1
  n

proc decodeHtmlNumeric(cp: int): int {.inline.} =
  ## HTML Standard numeric-reference replacement.
  if cp == 0 or cp > DecodeMaxCodePoint or isSurrogate(cp):
    ReplacementChar
  else:
    cp

proc decodeText*(input: string,
                 namedEntities: Table[string, string] = initTable[string, string]()):
    Result[string, string] {.raises: [].} =
  ## Decode Unicode escapes and HTML character references in one pass.
  ## `namedEntities` maps a named HTML reference (without `&`/`;`) to its
  ## replacement string; pass the pinned WHATWG table. Unknown names are left
  ## literal.
  var outp = ""
  var i = 0
  while i < input.len:
    let c = input[i]
    if c == '\\':
      # \uHHHH | \u{HEX} | \UHHHHHHHH | \xHH
      if i + 1 < input.len and input[i+1] == 'u':
        if i + 2 < input.len and input[i+2] == '{':
          # braced form: find closing '}'
          var j = i + 3
          while j < input.len and input[j] != '}':
            if not isHex(input[j]):
              break
            inc j
          if j < input.len and input[j] == '}' and j > i + 3:
            let cp = readHex(input, i + 3, j - (i + 3))
            if cp < 0 or isSurrogate(cp):
              return err("invalid \\u{...} escape at byte " & $i)
            outp.appendRune(cp)
            i = j + 1
            continue
          else:
            return err("malformed \\u{...} escape at byte " & $i)
        else:
          let cp = readHex(input, i + 2, 4)
          if cp < 0:
            return err("invalid \\uHHHH escape at byte " & $i)
          if isHighSurrogate(cp):
            # a high surrogate must be followed by \uLLLL (low surrogate)
            if i + 6 + 2 <= input.len and input[i+6] == '\\' and input[i+7] == 'u':
              let lo = readHex(input, i + 8, 4)
              if lo >= 0 and isLowSurrogate(lo):
                let combined = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
                outp.appendRune(combined)
                i += 12
                continue
            return err("lone high surrogate \\u" & input[i+2 .. i+5] &
              " at byte " & $i)
          elif isLowSurrogate(cp):
            return err("lone low surrogate \\u" & input[i+2 .. i+5] &
              " at byte " & $i)
          else:
            outp.appendRune(cp)
            i += 6
            continue
      elif i + 1 < input.len and input[i+1] == 'U':
        let cp = readHex(input, i + 2, 8)
        if cp < 0 or isSurrogate(cp):
          return err("invalid \\UHHHHHHHH escape at byte " & $i)
        outp.appendRune(cp)
        i += 10
        continue
      elif i + 1 < input.len and input[i+1] == 'x':
        let cp = readHex(input, i + 2, 2)
        if cp < 0 or cp > 0xFF:
          return err("invalid \\xHH escape at byte " & $i)
        outp.appendRune(cp)
        i += 4
        continue
      else:
        # bare backslash: pass through
        outp.add(c)
        inc i
        continue
    elif c == '&':
      # &#DDD; | &#xHH; | &name;
      if i + 1 < input.len and input[i+1] == '#':
        var j = i + 2
        var hexMode = false
        if j < input.len and (input[j] == 'x' or input[j] == 'X'):
          hexMode = true
          inc j
        let digitsStart = j
        var val = 0
        var ndig = 0
        while j < input.len and input[j] != ';':
          let d = if hexMode: hexVal(input[j]) else: (if input[j] in {'0'..'9'}: ord(input[j]) - ord('0') else: -1)
          if d < 0:
            break
          val = val * (if hexMode: 16 else: 10) + d
          inc ndig
          inc j
          if val > DecodeMaxCodePoint: break
        if j < input.len and input[j] == ';' and ndig > 0:
          let cp = decodeHtmlNumeric(
            if val > DecodeMaxCodePoint: DecodeMaxCodePoint + 1 else: val)
          outp.appendRune(cp)
          i = j + 1
          continue
        else:
          # malformed numeric reference: literal '&'
          outp.add(c)
          inc i
          continue
      else:
        # named reference: read up to ';'
        var j = i + 1
        while j < input.len and input[j] != ';':
          if input[j] in {' ', '\t', '\n', '\r', '&', '<', '#'}:
            break
          inc j
        if j < input.len and input[j] == ';' and j > i + 1:
          let name = input[i+1 ..< j]
          if namedEntities.hasKey(name):
            outp.add(namedEntities.getOrDefault(name, ""))
            i = j + 1
            continue
        # unknown / unterminated: literal '&'
        outp.add(c)
        inc i
        continue
    else:
      outp.add(c)
      inc i
  ok(outp)
