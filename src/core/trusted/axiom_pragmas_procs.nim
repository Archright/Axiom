## Runtime registry and scope-lock procedures for Axiom pragmas.
{.experimental: "codeReordering".}
import core/trusted/layer_declaration
axiomLayer "trusted.core.pragmas-procs"

import core/crypto/hash_kernel
import core/macros/best_effort
import core/trusted/axiom_pragmas_lite
import core/trusted/axiom_pragmas_types
import core/trusted/scope_version
import std/[algorithm, options, os, strutils, tables]
import std/json

func isKernelScopeMember*(x: RuntimeAxiomEntry): bool {.axiomDecision(
  id = "DECISION-0410",
  reason = "Single SSOT predicate for kernel-scope membership — encapsulates the 4-condition filter (isKernel, non-opaque IR, Pure effect, non-BMC-skippable) used by countKernelFunctions and collectKernelSymbols",
  adr = "docs/spec/verification_density.md",
  introduced = "v35").} =
  x.isKernel and x.irSerialized != "__opaque__" and x.effectKind == Pure and not x.bmcSkippable

proc countKernelFunctions*(): int {.raises: [].} =
  for entry in runtimeAxiomRegistry:
    if entry.isKernelScopeMember:
      inc result

proc registerAxiom*(name, irStr, smtSrc, leanSrc, srcPath: string; isKern: bool = true; irHash: string = ""; effectKind: AxiomEffectKind = Pure; bmcSkippable: bool = false; origin: AxiomEntryOrigin = soAxiomSupport) {.raises: [].} =
  runtimeAxiomRegistry.add(RuntimeAxiomEntry(
    name: name, irSerialized: irStr,
    smtSource: smtSrc, leanSource: leanSrc,
    sourcePath: srcPath, isKernel: isKern, irHash: irHash,
    effectKind: effectKind, bmcSkippable: bmcSkippable,
    origin: origin))

proc lookupAxiomIR*(name: string): Option[string] {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  for entry in runtimeAxiomRegistry:
    if entry.name == name:
      return some(entry.irSerialized)
  none(string)

proc lookupAxiomLeanSource*(name: string): Option[string] {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  for entry in runtimeAxiomRegistry:
    if entry.name == name and entry.leanSource.len > 0:
      return some(entry.leanSource)
  none(string)

proc initRegistryLookup*() {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  registryLookup = initTable[string, RuntimeAxiomEntry](runtimeAxiomRegistry.len)
  for entry in runtimeAxiomRegistry:
    registryLookup[entry.name] = entry

# ─── WS-P2-B: Kernel scope lock derivation (runtime) ─────────────────────────
# Replaces the compile-time `writeFile` previously performed by the
# `generateAxiomInit` macro (Hermetic violation). The kernel scope JSON is now
# derived deterministically at runtime from `runtimeAxiomRegistry` — the same
# data the macro previously serialized — and written by `ax scope lock`.

func scopeJsonEscape(s: string): string {.raises: [].} =
  ## Minimal JSON string escaping for scope symbol names (runtime twin of the
  ## compile-time jsonEscape in axiom_pragmas_macros.nim).
  result = "\""
  for c in s:
    # case-converted: c
    if c == '"': result.add("\\\"")
    elif c == '\\': result.add("\\\\")
    elif c == '\n': result.add("\\n")
    elif c == '\r': result.add("\\r")
    elif c == '\t': result.add("\\t")
    else: result.add(c)
  result.add("\"")

proc collectKernelSymbols*(projectRoot: string): tuple[kernelTotal: int, kernelSymbols: seq[string]] {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Mirrors the legacy macro kernel-scope filter via isKernelScopeMember predicate.
  var count = 0
  var symbols: seq[string] = @[]
  for entry in runtimeAxiomRegistry:
    if entry.isKernelScopeMember:
      inc count
      var modulePath = entry.sourcePath
      if modulePath.startsWith("src/"):
        discard
      elif modulePath.startsWith("/"):
        try:
          let rel = relativePath(modulePath, projectRoot, '/')
          modulePath = if rel.startsWith("src/"): rel else: ""
        except CatchableError:
          modulePath = ""
      elif modulePath.find('/') >= 0:
        discard
      else:
        modulePath = ""
      if modulePath.len > 0:
        symbols.add(modulePath & "::" & entry.name)
      else:
        symbols.add(entry.name)
  (count, symbols)

proc loadKernelExemptSymbols*(projectRoot: string): seq[string] {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect], bestEffort("""read kernel_exempt_symbols.json — empty exempt set on missing/corrupt file (fail-closed, schema v3)""").} =
  ## Curated proof-exempt kernel symbols (schema v3). Read-only SSOT from
  ## `data/kernel_exempt_symbols.json`; missing/invalid file → empty (no exemptions).
  var exempt: seq[string] = @[]
  let p = projectRoot / "data" / "kernel_exempt_symbols.json"
  if not fileExists(p):
    return exempt
  try:
    let node = parseJson(readFile(p))
    if node.kind == JArray:
      for s in node:
        if s.kind == JString and s.getStr.len > 0:
          exempt.add(s.getStr)
    elif node.kind == JObject:
      let arr = node.getOrDefault("kernel_exempt_symbols")
      if arr.kind == JArray:
        for s in arr:
          if s.kind == JString and s.getStr.len > 0:
            exempt.add(s.getStr)
  except CatchableError:
    discard  # axiom:best-effort(kernel exempt symbols read — empty on missing/corrupt file, fail-closed)
  exempt

# ─── vks_rust — Rust subject scope declaration (schema v3, additive) ─────────
# The Rust counterpart of the Nim kernel denominator (docs/spec/
# rust_certified_subset.md §2): `rust_targets` declares the Rust scope entries
# and `vksRust` the Rust denominator. It is NOT added to the Nim `vksTotal`
# (docs/spec/verification_density.md:168-169) — the two denominators stay
# separate. The declaration lives IN the lock (no separate registry exists for
# Rust in v1) and is carried forward verbatim by the lock builder; the checker
# validates it fail-closed.

const rustTargetFields* = ["commit", "module", "symbol", "signatureHash",
                           "specRef", "conditions"]
  ## Required rust_targets entry fields. A missing field (e.g. specRef) is a
  ## fail-closed schema violation.

type
  RustScopeCheck* = object
    ## Result of validating the rust_targets / vksRust section of a
    ## verification_scope.lock. `checked` is false for a legacy Nim-only lock
    ## declaring neither field — the Nim invariants are unaffected by it.
    checked*: bool
    ok*: bool
    reason*: string
    computedVksRust*: int
      ## Independently derived from the rust_targets ENTRIES themselves
      ## (structural validation walk + uniqueness). The ok verdict requires
      ## computedVksRust == the DECLARED `vksRust` integer — two different
      ## JSON members derived separately, so editing one side without the
      ## other fails closed (a real comparison, not a tautology).
    cargoFeatures*: seq[string]
      ## The uniform, canonical (sorted) cargo feature set declared by every
      ## rust_targets entry (absent = @[] = the default invocation). One
      ## `charon cargo` extraction serves the whole crate, so a lock with
      ## differing feature sets is rejected rather than silently collapsed.
    monomorphize*: bool
      ## v1.95 (issue #983): the run-level `rustMonomorphize` boolean scope
      ## member (absent = false = the default extraction). When true the
      ## lane passes `--monomorphize` to charon cargo so generic functions
      ## are emitted instantiated (`Instantiated` name-path elements, admitted
      ## by the monomorphized slice). Must be a JSON boolean when present.

  RustSignatureBinding* = object
    ## Result of binding the declared `rust_targets[].signatureHash` values to
    ## the signatures those entries NAME (issue #223). `checked` is false for a
    ## lock declaring no rust_targets — nothing declared, nothing to bind.
    checked*: bool
    ok*: bool
    reason*: string
    boundTargets*: int
      ## entries whose declared digest equals the recomputed one

func isLowerHexOfLen(s: string; n: int): bool {.raises: [].} =
  if s.len != n:
    return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f'}:
      return false
  true

func canonicalRustSignatureLine*(declLine: string): string {.raises: [].} =
  ## The canonical serialisation a `signatureHash` is taken over: surrounding
  ## whitespace removed and the body-opening `{` (and whitespace before it)
  ## dropped. Multi-line declarations are NOT folded (fail-closed).
  result = declLine.strip()
  if result.endsWith("{"):
    result = result[0 ..< result.len - 1].strip()

func rustSignatureDigest*(declLine: string): string {.raises: [].} =
  ## sha256 hex of `canonicalRustSignatureLine(declLine)`.
  hash_kernel.sha256Hex(canonicalRustSignatureLine(declLine))

func findRustSignatureLine*(source, itemName: string): string {.raises: [].} =
  ## The declaration line introducing `fn <itemName>`, `const <itemName>` or
  ## `static <itemName>` — "" when absent. The v1 subset admits const/static
  ## items on equal footing with functions (#1294), so the lookup is
  ## declaration-kind agnostic instead of matching `fn ` only.
  if itemName.len == 0:
    return ""
  for rawLine in source.splitLines():
    let line = rawLine.strip()
    if line.len == 0 or line.startsWith("//"):
      continue
    for kw in ["fn ", "const ", "static "]:
      let at = line.find(kw & itemName)
      if at < 0:
        continue
      let after = at + kw.len + itemName.len
      if after < line.len and line[after] notin {'(', '<', ' ', '\t', ':', '='}:
        continue
      # `fn` accepts `(`/`<`; const/static require the type/value separator.
      return line
  ""

func rustTargetFnName(symbol: string): string {.raises: [].} =
  let sep = symbol.rfind("::")
  if sep < 0: symbol else: symbol[sep + 2 ..< symbol.len]

# ── Structured Rust signature path resolution (issue #1733) ───────────────
#
# A scope-lock `symbol` is a Rust path: crate/module prefix, optional impl or
# trait owner, then the item name (e.g. `rust_decimal::decimal::flags` for the
# free function, `rust_decimal::decimal::Decimal::flags` for the method). The
# old resolver used only the last segment and took the first textual match,
# so a method and a free function with the same name in one module bound to
# the same declaration. The pure scanner below parses the module source into
# declarations with their module/impl/trait context; resolution binds the
# full path and refuses ambiguity instead of choosing the first match.

type
  RustSigTokenKind = enum rskWord, rskPunct

  RustSigToken = object
    kind: RustSigTokenKind
    text: string
    line: int

  RustSigDeclKind = enum rdkFn, rdkConst, rdkStatic

  RustSigDecl = object
    name: string
    kind: RustSigDeclKind
    line: int
    signatureLine: string
    modulePath: seq[string]
    ownerPath: seq[string]
    traitPath: seq[string]

  RustSigResolveStatus = enum rrsFound, rrsNotFound, rrsAmbiguous, rrsMalformed

  RustSigResolveResult = object
    status: RustSigResolveStatus
    decl: RustSigDecl
    candidates: seq[string]

func isRustSigWordStart(c: char): bool {.raises: [].} =
  c in {'a'..'z', 'A'..'Z', '_'}

func isRustSigWordContinue(c: char): bool {.raises: [].} =
  c in {'a'..'z', 'A'..'Z', '0'..'9', '_'}

func rustRawStringPrefix(src: string; i: int):
    tuple[ok: bool, quoteAt, hashes: int] {.raises: [].} =
  var j = i
  if j < src.len and src[j] in {'b', 'c'}:
    inc j
  if j >= src.len or src[j] != 'r':
    return (false, -1, 0)
  inc j
  var hashes = 0
  while j < src.len and src[j] == '#':
    inc hashes
    inc j
  if j < src.len and src[j] == '"':
    return (true, j, hashes)
  (false, -1, 0)

func lexRustSource(src: string): seq[RustSigToken] {.raises: [].} =
  ## Comment/string-aware tokenizer for declaration structure. Comments,
  ## string literals (including raw strings) and char literals are skipped so
  ## braces or keywords inside them never affect the item parser.
  var i = 0
  var line = 1
  let n = src.len
  while i < n:
    let ch = src[i]
    if ch == '\n':
      inc line
      inc i
      continue
    if ch in {' ', '\t', '\r'}:
      inc i
      continue
    if ch == '/' and i + 1 < n and src[i + 1] == '/':
      i += 2
      while i < n and src[i] != '\n':
        inc i
      continue
    if ch == '/' and i + 1 < n and src[i + 1] == '*':
      var depth = 1
      i += 2
      while i < n and depth > 0:
        if src[i] == '\n':
          inc line
          inc i
        elif src[i] == '/' and i + 1 < n and src[i + 1] == '*':
          inc depth
          i += 2
        elif src[i] == '*' and i + 1 < n and src[i + 1] == '/':
          dec depth
          i += 2
        else:
          inc i
      continue
    let raw = rustRawStringPrefix(src, i)
    if raw.ok:
      var j = raw.quoteAt + 1
      while j < n:
        if src[j] == '\n':
          inc line
        if src[j] == '"':
          var k = j + 1
          var hashes = 0
          while hashes < raw.hashes and k < n and src[k] == '#':
            inc hashes
            inc k
          if hashes == raw.hashes:
            j = k
            break
        inc j
      i = j
      continue
    if ch == '"':
      inc i
      while i < n:
        if src[i] == '\\':
          if i + 1 < n:
            if src[i + 1] == '\n':
              inc line
            i += 2
          else:
            inc i
        elif src[i] == '"':
          inc i
          break
        else:
          if src[i] == '\n':
            inc line
          inc i
      continue
    if ch == '\'':
      if i + 1 < n and src[i + 1] == '\\':
        var j = i + 2
        while j < n and src[j] != '\'':
          if src[j] == '\n':
            inc line
          inc j
        i = if j < n: j + 1 else: j
        continue
      if i + 2 < n and src[i + 2] == '\'':
        i += 3
        continue
      result.add(RustSigToken(kind: rskPunct, text: "'", line: line))
      inc i
      continue
    if isRustSigWordStart(ch):
      let start = i
      inc i
      while i < n and isRustSigWordContinue(src[i]):
        inc i
      result.add(RustSigToken(kind: rskWord, text: src[start ..< i], line: line))
      continue
    if ch in {'0'..'9'}:
      let start = i
      inc i
      while i < n and src[i] in {'0'..'9', 'a'..'z', 'A'..'Z', '_'}:
        inc i
      result.add(RustSigToken(kind: rskWord, text: src[start ..< i], line: line))
      continue
    if ch == ':' and i + 1 < n and src[i + 1] == ':':
      result.add(RustSigToken(kind: rskPunct, text: "::", line: line))
      i += 2
      continue
    result.add(RustSigToken(kind: rskPunct, text: $ch, line: line))
    inc i

func rustTokIs(tokens: seq[RustSigToken]; pos: int; text: string): bool {.raises: [].} =
  pos >= 0 and pos < tokens.len and tokens[pos].text == text

func skipRustDelimited(tokens: seq[RustSigToken]; pos: int): int {.raises: [].} =
  if pos < 0 or pos >= tokens.len:
    return pos
  let open = tokens[pos].text
  var close = ""
  if open == "{":
    close = "}"
  elif open == "(":
    close = ")"
  elif open == "[":
    close = "]"
  else:
    return pos + 1
  var depth = 1
  var i = pos + 1
  while i < tokens.len and depth > 0:
    if tokens[i].text == open:
      inc depth
    elif tokens[i].text == close:
      dec depth
    inc i
  i

func skipRustAngles(tokens: seq[RustSigToken]; pos: int): int {.raises: [].} =
  if not rustTokIs(tokens, pos, "<"):
    return pos
  var depth = 1
  var i = pos + 1
  while i < tokens.len and depth > 0:
    let t = tokens[i].text
    if t == "<":
      inc depth
    elif t == ">" and not (i > pos and tokens[i - 1].text == "-"):
      dec depth
    inc i
  i

func skipRustItemBody(tokens: seq[RustSigToken]; pos: int): int {.raises: [].} =
  var parenDepth = 0
  var bracketDepth = 0
  var i = pos
  while i < tokens.len:
    let t = tokens[i].text
    if t == "(":
      inc parenDepth
    elif t == ")":
      if parenDepth > 0:
        dec parenDepth
    elif t == "[":
      inc bracketDepth
    elif t == "]":
      if bracketDepth > 0:
        dec bracketDepth
    elif t == "{" and parenDepth == 0 and bracketDepth == 0:
      return skipRustDelimited(tokens, i)
    elif t == ";" and parenDepth == 0 and bracketDepth == 0:
      return i + 1
    inc i
  i

func extractRustNominalPath(tokens: seq[RustSigToken]; startPos, endPos: int):
    seq[string] {.raises: [].} =
  var i = startPos
  while i < endPos:
    let t = tokens[i].text
    if t == "'":
      i += 2
    elif t in ["&", "*", "mut", "dyn", "impl", "const"]:
      inc i
    else:
      break
  if i >= endPos:
    return @[]
  if tokens[i].text in ["[", "(", "!", "fn"]:
    return @[]
  var parts: seq[string] = @[]
  var expectIdent = true
  while i < endPos:
    if tokens[i].kind == rskWord:
      if not expectIdent:
        break
      parts.add(tokens[i].text)
      expectIdent = false
      inc i
      if i < endPos and tokens[i].text == "<":
        i = skipRustAngles(tokens, i)
        break
    elif tokens[i].text == "::":
      expectIdent = true
      inc i
    else:
      break
  var drop = 0
  while drop < parts.len and parts[drop] in ["crate", "self", "super"]:
    inc drop
  if drop > 0:
    parts = parts[drop ..< parts.len]
  parts

func scanRustImplHeader(tokens: seq[RustSigToken]; startPos: int):
    tuple[openPos, semiPos: int, ownerPath, traitPath: seq[string]]
    {.raises: [].} =
  var pos = startPos
  if rustTokIs(tokens, pos, "<"):
    pos = skipRustAngles(tokens, pos)
  let headerStart = pos
  var angleDepth = 0
  var parenDepth = 0
  var bracketDepth = 0
  var forPos = -1
  var wherePos = -1
  var openPos = -1
  var semiPos = -1
  while pos < tokens.len:
    let t = tokens[pos].text
    if t == "<":
      inc angleDepth
    elif t == ">" and not (pos > headerStart and tokens[pos - 1].text == "-"):
      if angleDepth > 0:
        dec angleDepth
    elif t == "(":
      inc parenDepth
    elif t == ")":
      if parenDepth > 0:
        dec parenDepth
    elif t == "[":
      inc bracketDepth
    elif t == "]":
      if bracketDepth > 0:
        dec bracketDepth
    elif angleDepth == 0 and parenDepth == 0 and bracketDepth == 0:
      if t == "for" and forPos < 0 and wherePos < 0:
        forPos = pos
      elif t == "where" and wherePos < 0:
        wherePos = pos
      elif t == "{":
        openPos = pos
        break
      elif t == ";":
        semiPos = pos
        break
    inc pos
  let headerEnd =
    if wherePos >= 0: wherePos
    elif openPos >= 0: openPos
    elif semiPos >= 0: semiPos
    else: tokens.len
  var ownerStart = headerStart
  var ownerEnd = headerEnd
  var traitStart = -1
  var traitEnd = -1
  if forPos >= 0 and forPos < headerEnd:
    traitStart = headerStart
    traitEnd = forPos
    ownerStart = forPos + 1
  let owner = extractRustNominalPath(tokens, ownerStart, ownerEnd)
  let trait =
    if traitStart >= 0: extractRustNominalPath(tokens, traitStart, traitEnd)
    else: @[]
  (openPos, semiPos, owner, trait)

func scanRustTraitHeader(tokens: seq[RustSigToken]; startPos: int):
    tuple[openPos, semiPos: int] {.raises: [].} =
  var pos = startPos
  var angleDepth = 0
  var parenDepth = 0
  var bracketDepth = 0
  var openPos = -1
  var semiPos = -1
  while pos < tokens.len:
    let t = tokens[pos].text
    if t == "<":
      inc angleDepth
    elif t == ">" and not (pos > 0 and tokens[pos - 1].text == "-"):
      if angleDepth > 0:
        dec angleDepth
    elif t == "(":
      inc parenDepth
    elif t == ")":
      if parenDepth > 0:
        dec parenDepth
    elif t == "[":
      inc bracketDepth
    elif t == "]":
      if bracketDepth > 0:
        dec bracketDepth
    elif angleDepth == 0 and parenDepth == 0 and bracketDepth == 0:
      if t == "{":
        openPos = pos
        break
      elif t == ";":
        semiPos = pos
        break
    inc pos
  (openPos, semiPos)

func parseRustFnItem(tokens: seq[RustSigToken]; lines: seq[string];
    pos: var int; modulePath, ownerPath, traitPath: seq[string];
    decls: var seq[RustSigDecl]) {.raises: [].} =
  let declLineNo = tokens[pos].line
  inc pos
  var name = ""
  if pos < tokens.len and tokens[pos].kind == rskWord:
    name = tokens[pos].text
    inc pos
  if name.len > 0:
    let sigLine =
      if declLineNo >= 1 and declLineNo <= lines.len:
        lines[declLineNo - 1].strip()
      else: ""
    decls.add(RustSigDecl(name: name, kind: rdkFn, line: declLineNo,
      signatureLine: sigLine, modulePath: modulePath,
      ownerPath: ownerPath, traitPath: traitPath))
  var parenDepth = 0
  var bracketDepth = 0
  while pos < tokens.len:
    let t = tokens[pos].text
    if t == "(":
      inc parenDepth
      inc pos
    elif t == ")":
      if parenDepth > 0:
        dec parenDepth
      inc pos
    elif t == "[":
      inc bracketDepth
      inc pos
    elif t == "]":
      if bracketDepth > 0:
        dec bracketDepth
      inc pos
    elif t == "{":
      pos = skipRustDelimited(tokens, pos)
      if parenDepth == 0 and bracketDepth == 0:
        break
    elif t == ";" and parenDepth == 0 and bracketDepth == 0:
      inc pos
      break
    else:
      inc pos

func parseRustConstItem(tokens: seq[RustSigToken]; lines: seq[string];
    pos: var int; modulePath, ownerPath, traitPath: seq[string];
    decls: var seq[RustSigDecl]) {.raises: [].} =
  let isStatic = tokens[pos].text == "static"
  let declLineNo = tokens[pos].line
  inc pos
  if isStatic and rustTokIs(tokens, pos, "mut"):
    inc pos
  var name = ""
  if pos < tokens.len and tokens[pos].kind == rskWord:
    name = tokens[pos].text
    inc pos
  if name.len > 0:
    let sigLine =
      if declLineNo >= 1 and declLineNo <= lines.len:
        lines[declLineNo - 1].strip()
      else: ""
    decls.add(RustSigDecl(name: name,
      kind: if isStatic: rdkStatic else: rdkConst, line: declLineNo,
      signatureLine: sigLine, modulePath: modulePath,
      ownerPath: ownerPath, traitPath: traitPath))
  var parenDepth = 0
  var bracketDepth = 0
  while pos < tokens.len:
    let t = tokens[pos].text
    if t == "(":
      inc parenDepth
    elif t == ")":
      if parenDepth > 0:
        dec parenDepth
    elif t == "[":
      inc bracketDepth
    elif t == "]":
      if bracketDepth > 0:
        dec bracketDepth
    elif t == "{":
      pos = skipRustDelimited(tokens, pos)
      continue
    elif t == ";" and parenDepth == 0 and bracketDepth == 0:
      inc pos
      break
    inc pos

func parseRustItems(tokens: seq[RustSigToken]; lines: seq[string];
    pos: var int; modulePath, ownerPath, traitPath: seq[string];
    decls: var seq[RustSigDecl]) {.raises: [].} =
  while pos < tokens.len:
    let tok = tokens[pos]
    if tok.text == "}":
      break
    if tok.text == ";":
      inc pos
      continue
    if tok.text == "#":
      inc pos
      if rustTokIs(tokens, pos, "!"):
        inc pos
      if rustTokIs(tokens, pos, "["):
        pos = skipRustDelimited(tokens, pos)
      continue
    if tok.kind == rskWord and tok.text == "pub":
      inc pos
      if rustTokIs(tokens, pos, "("):
        pos = skipRustDelimited(tokens, pos)
      continue
    if tok.kind == rskWord and tok.text in ["unsafe", "async", "default", "auto"]:
      inc pos
      continue
    if tok.kind == rskWord and tok.text == "extern":
      inc pos
      if rustTokIs(tokens, pos, "{"):
        pos = skipRustDelimited(tokens, pos)
      elif rustTokIs(tokens, pos, "crate"):
        pos = skipRustItemBody(tokens, pos)
      continue
    if tok.kind == rskWord and tok.text == "const":
      let nxtPos = pos + 1
      if nxtPos < tokens.len and tokens[nxtPos].kind == rskWord and
          tokens[nxtPos].text in ["fn", "unsafe", "async", "extern"]:
        inc pos
        continue
    if tok.kind == rskWord and tok.text == "mod":
      inc pos
      if pos < tokens.len and tokens[pos].kind == rskWord:
        let modName = tokens[pos].text
        inc pos
        if rustTokIs(tokens, pos, "{"):
          inc pos
          parseRustItems(tokens, lines, pos, modulePath & @[modName],
                         ownerPath, traitPath, decls)
          if rustTokIs(tokens, pos, "}"):
            inc pos
        else:
          while pos < tokens.len and tokens[pos].text != ";":
            inc pos
          if pos < tokens.len:
            inc pos
      continue
    if tok.kind == rskWord and tok.text == "impl":
      inc pos
      let header = scanRustImplHeader(tokens, pos)
      if header.openPos >= 0:
        pos = header.openPos + 1
        parseRustItems(tokens, lines, pos, modulePath,
                       header.ownerPath, header.traitPath, decls)
        if rustTokIs(tokens, pos, "}"):
          inc pos
      elif header.semiPos >= 0:
        pos = header.semiPos + 1
      else:
        pos = tokens.len
      continue
    if tok.kind == rskWord and tok.text == "trait":
      inc pos
      var traitName = ""
      if pos < tokens.len and tokens[pos].kind == rskWord:
        traitName = tokens[pos].text
        inc pos
      let header = scanRustTraitHeader(tokens, pos)
      if header.openPos >= 0:
        pos = header.openPos + 1
        parseRustItems(tokens, lines, pos, modulePath, @[traitName], @[], decls)
        if rustTokIs(tokens, pos, "}"):
          inc pos
      elif header.semiPos >= 0:
        pos = header.semiPos + 1
      else:
        pos = tokens.len
      continue
    if tok.kind == rskWord and tok.text == "fn":
      parseRustFnItem(tokens, lines, pos, modulePath, ownerPath, traitPath,
                      decls)
      continue
    if tok.kind == rskWord and tok.text in ["const", "static"]:
      parseRustConstItem(tokens, lines, pos, modulePath, ownerPath, traitPath,
                         decls)
      continue
    # Unknown item or macro invocation: skip its body so declarations inside
    # macro definitions/invocations are never mistaken for module items.
    let before = pos
    if tok.kind == rskWord:
      pos = skipRustItemBody(tokens, pos + 1)
    else:
      inc pos
    if pos <= before:
      pos = before + 1

func parseRustSignatureDecls(source: string): seq[RustSigDecl] {.raises: [].} =
  let tokens = lexRustSource(source)
  let lines = source.splitLines()
  var pos = 0
  parseRustItems(tokens, lines, pos, @[], @[], @[], result)

func rustDeclDisplayPath(d: RustSigDecl): string {.raises: [].} =
  var parts: seq[string] = @[]
  for s in d.modulePath:
    parts.add(s)
  for s in d.ownerPath:
    parts.add(s)
  for s in d.traitPath:
    parts.add(s)
  parts.add(d.name)
  parts.join("::")

func rustDeclKindLabel(k: RustSigDeclKind): string {.raises: [].} =
  case k
  of rdkFn: "fn"
  of rdkConst: "const"
  of rdkStatic: "static"

func rustDeclDescriptor(d: RustSigDecl): string {.raises: [].} =
  rustDeclDisplayPath(d) & " (" & rustDeclKindLabel(d.kind) &
    " at line " & $d.line & ")"

func rustSeqEndsWith(hay, needle: seq[string]): bool {.raises: [].} =
  if needle.len > hay.len:
    return false
  let off = hay.len - needle.len
  for i in 0 ..< needle.len:
    if hay[off + i] != needle[i]:
      return false
  true

func rustModulePathFromRel(moduleRel: string): seq[string] {.raises: [].} =
  ## Derive the module path from a crate-relative source path: `src/lib.rs`
  ## and `src/main.rs` are the crate root; `src/foo.rs` and `src/foo/mod.rs`
  ## are `foo`; `src/foo/bar.rs` is `foo::bar`. A path outside a `src/` tree
  ## falls back to its file stem.
  let rel = moduleRel.replace("\\", "/")
  var tail = rel
  let srcAt = rel.rfind("/src/")
  if srcAt >= 0:
    tail = rel[srcAt + 5 ..< rel.len]
  elif rel.startsWith("src/"):
    tail = rel[4 ..< rel.len]
  else:
    let slash = rel.rfind('/')
    tail = if slash >= 0: rel[slash + 1 ..< rel.len] else: rel
  if tail.endsWith(".rs"):
    tail = tail[0 ..< tail.len - 3]
  if tail in ["lib", "main"]:
    return @[]
  var parts: seq[string] = @[]
  for p in tail.split('/'):
    if p.len > 0:
      parts.add(p)
  if parts.len > 0 and parts[^1] == "mod":
    parts = parts[0 ..< parts.len - 1]
  parts

func rustDeclMatchDepth(d: RustSigDecl; qualifier: seq[string];
    fileModulePath: seq[string]): int {.raises: [].} =
  let base = fileModulePath & d.modulePath & d.ownerPath
  if d.traitPath.len == 0:
    if not rustSeqEndsWith(qualifier, base):
      return -1
    let prefixLen = qualifier.len - base.len
    # The only segment allowed before module+owner is the optional crate name.
    if prefixLen > 1:
      return -1
    return base.len
  if not rustSeqEndsWith(qualifier, d.traitPath):
    return -1
  let traitStart = qualifier.len - d.traitPath.len
  let preTrait = qualifier[0 ..< traitStart]
  if base.len == 0:
    return if preTrait.len <= 1: d.traitPath.len else: -1
  if base.len > preTrait.len:
    return -1
  for start in 0 .. 1:
    if start + base.len > preTrait.len:
      continue
    var ok = true
    for i in 0 ..< base.len:
      if preTrait[start + i] != base[i]:
        ok = false
        break
    if ok:
      return base.len + d.traitPath.len
  -1

func splitRustSymbolPath(symbol: string): seq[string] {.raises: [].} =
  if symbol.len == 0:
    return @[]
  var cur = ""
  var i = 0
  while i < symbol.len:
    if i + 1 < symbol.len and symbol[i] == ':' and symbol[i + 1] == ':':
      if cur.len == 0:
        return @[]
      result.add(cur)
      cur = ""
      i += 2
    else:
      if symbol[i] == ':':
        return @[]
      cur.add(symbol[i])
      inc i
  if cur.len == 0:
    return @[]
  result.add(cur)

func resolveRustSignatureDecl(source, symbol, moduleRel: string):
    RustSigResolveResult {.raises: [].} =
  let segments = splitRustSymbolPath(symbol)
  if segments.len == 0:
    return RustSigResolveResult(status: rrsMalformed)
  let itemName = segments[segments.len - 1]
  let qualifier =
    if segments.len > 1: segments[0 ..< segments.len - 1]
    else: @[]
  let fileModulePath = rustModulePathFromRel(moduleRel)
  let decls = parseRustSignatureDecls(source)
  var nameMatches: seq[RustSigDecl] = @[]
  for d in decls:
    if d.name == itemName:
      nameMatches.add(d)
  if nameMatches.len == 0:
    return RustSigResolveResult(status: rrsNotFound)
  if qualifier.len == 0:
    if nameMatches.len == 1:
      return RustSigResolveResult(status: rrsFound, decl: nameMatches[0])
    var cands: seq[string] = @[]
    for d in nameMatches:
      cands.add(rustDeclDescriptor(d))
    return RustSigResolveResult(status: rrsAmbiguous, candidates: cands)
  var bestDepth = -1
  var best: seq[RustSigDecl] = @[]
  for d in nameMatches:
    let depth = rustDeclMatchDepth(d, qualifier, fileModulePath)
    if depth < 0:
      continue
    if depth > bestDepth:
      bestDepth = depth
      best = @[d]
    elif depth == bestDepth:
      best.add(d)
  if best.len == 0:
    var cands: seq[string] = @[]
    for d in nameMatches:
      cands.add(rustDeclDescriptor(d))
    return RustSigResolveResult(status: rrsNotFound, candidates: cands)
  if best.len == 1:
    return RustSigResolveResult(status: rrsFound, decl: best[0])
  var cands: seq[string] = @[]
  for d in best:
    cands.add(rustDeclDescriptor(d))
  RustSigResolveResult(status: rrsAmbiguous, candidates: cands)

const
  RustFeatureNameStartChars = {'a'..'z', 'A'..'Z', '0'..'9', '_'}
  RustFeatureNameChars = {'a'..'z', 'A'..'Z', '0'..'9', '_', '-', '.', '+', '/'}

func isRustCargoFeatureToken*(s: string): bool {.raises: [].} =
  ## The closed v1 cargo feature-token grammar: non-empty ASCII, first
  ## character alphanumeric/underscore, then alphanumeric plus `-`, `_`,
  ## `.`, `+`, `/`. Commas and whitespace are excluded because the lane
  ## joins the set into ONE `--features` argument. Cargo's own feature-value
  ## semantics are not re-implemented here.
  if s.len == 0:
    return false
  if s[0] notin RustFeatureNameStartChars:
    return false
  for c in s:
    if c notin RustFeatureNameChars:
      return false
  true

func rustTargetFeatures(entry: JsonNode): seq[string] {.raises: [].} =
  ## The entry's declared feature set in canonical (sorted) order. Absent =
  ## @[] (the default invocation). The caller must have validated the entry
  ## first: non-string elements are ignored here, duplicates are not deduped.
  let node = entry.getOrDefault("features")
  if node.isNil or node.kind != JArray:
    return @[]
  for item in node.elems:
    if item.kind == JString:
      result.add(item.getStr())
  result.sort()

func verifyRustSignatureBindingFromSources*(moduleSources: Table[string, string];
    lockData: JsonNode;
    modulePaths: Table[string, string] = initTable[string, string]()):
    RustSignatureBinding {.raises: [].} =
  ## Pure signatureHash binding check (issue #223) over pre-loaded module
  ## sources keyed by `moduleRel`.
  let targetsNode = lockData.getOrDefault("rust_targets")
  if targetsNode.isNil:
    return RustSignatureBinding(checked: false, ok: true)
  if targetsNode.kind != JArray:
    return RustSignatureBinding(checked: true, ok: false,
      reason: "rust_targets must be an array")
  var bound = 0
  for i in 0 ..< targetsNode.len:
    let entry = targetsNode[i]
    if entry.kind != JObject:
      return RustSignatureBinding(checked: true, ok: false,
        reason: "rust_targets[" & $i & "] is not an object")
    let declaredNode = entry.getOrDefault("signatureHash")
    if declaredNode.isNil:
      return RustSignatureBinding(checked: true, ok: false,
        reason: "rust_targets[" & $i & "].signatureHash missing: the field is " &
                "mandatory and must equal the digest of the declared signature " &
                "(fail-closed)")
    if declaredNode.kind != JString:
      return RustSignatureBinding(checked: true, ok: false,
        reason: "rust_targets[" & $i & "].signatureHash malformed: not a string " &
                "(fail-closed)")
    let declared = declaredNode.getStr()
    if not isLowerHexOfLen(declared, 64):
      return RustSignatureBinding(checked: true, ok: false,
        reason: "rust_targets[" & $i & "].signatureHash malformed: '" & declared &
                "' is not 64-char lowercase hex (sha256) (fail-closed)")
    let symbol = entry.getOrDefault("symbol").getStr()
    let moduleRel = entry.getOrDefault("module").getStr()
    if moduleRel.len == 0 or not moduleSources.hasKey(moduleRel):
      return RustSignatureBinding(checked: true, ok: false,
        reason: "rust_targets[" & $i & "].module unresolvable: '" & moduleRel &
                "' was not loaded (fail-closed)")
    let source = moduleSources.getOrDefault(moduleRel)
    let displayPath = modulePaths.getOrDefault(moduleRel, moduleRel)
    let fnName = rustTargetFnName(symbol)
    let resolved = resolveRustSignatureDecl(source, symbol, moduleRel)
    case resolved.status
    of rrsMalformed:
      return RustSignatureBinding(checked: true, ok: false,
        reason: "rust_targets[" & $i & "] symbol malformed: '" & symbol &
                "' is not a '::'-separated item path (fail-closed)")
    of rrsNotFound:
      # Diagnose the real absence instead of claiming a missing fn: the v1
      # subset admits const/static items, so "no 'fn X'" was factually wrong
      # for a symbol the lock declares as a constant (#1294, #494 class).
      var reason = "rust_targets[" & $i & "] signature line not found: module '" &
        displayPath & "' declares no 'fn|const|static " & fnName & "' matching '" &
        symbol & "'"
      if resolved.candidates.len > 0:
        reason.add(" (declarations with that item name exist but none matches " &
          "the structured path: " & resolved.candidates.join(", ") & ")")
      reason.add(" (fail-closed)")
      return RustSignatureBinding(checked: true, ok: false, reason: reason)
    of rrsAmbiguous:
      return RustSignatureBinding(checked: true, ok: false,
        reason: "rust_targets[" & $i & "] signature path ambiguous: " &
          $resolved.candidates.len & " declarations match '" & symbol &
          "' in module '" & displayPath & "': " &
          resolved.candidates.join(", ") &
          " — first-match is never taken silently (fail-closed)")
    of rrsFound:
      let declLine = resolved.decl.signatureLine
      if declLine.len == 0:
        return RustSignatureBinding(checked: true, ok: false,
          reason: "rust_targets[" & $i & "] signature line not found: module '" &
                  displayPath & "' declares no 'fn|const|static " & fnName &
                  "' (fail-closed)")
      let recomputed = rustSignatureDigest(declLine)
      if recomputed != declared:
        return RustSignatureBinding(checked: true, ok: false,
          reason: "rust_targets[" & $i & "].signatureHash mismatch: declared '" &
                  declared & "' != recomputed '" & recomputed & "' for " & symbol &
                  " at " & displayPath & " (canonical line: \"" &
                  canonicalRustSignatureLine(declLine) & "\")")
      inc bound
  RustSignatureBinding(checked: true, ok: true, boundTargets: bound)

func validateRustTargetEntry(entry: JsonNode; idx: int): string {.raises: [].} =
  ## "" when the entry is well-formed; otherwise the fail-closed reason.
  ## All accessors are nil-safe (getOrDefault/getStr) so the verdict is total.
  if entry.kind != JObject:
    return "rust_targets[" & $idx & "] is not an object"
  for field in rustTargetFields:
    if entry.getOrDefault(field).isNil:
      return "rust_targets[" & $idx & "] missing required field: " & field
  for strField in ["commit", "module", "symbol", "signatureHash", "specRef"]:
    let v = entry.getOrDefault(strField)
    if v.kind != JString or v.getStr().len == 0:
      return "rust_targets[" & $idx & "]." & strField & " must be a non-empty string"
  let commit = entry.getOrDefault("commit").getStr()
  if not isLowerHexOfLen(commit, 40) and not isLowerHexOfLen(commit, 64):
    return "rust_targets[" & $idx & "].commit must be 40/64-char lowercase hex (git commit-or-tree)"
  if not isLowerHexOfLen(entry.getOrDefault("signatureHash").getStr(), 64):
    return "rust_targets[" & $idx & "].signatureHash must be 64-char lowercase hex (sha256)"
  let conds = entry.getOrDefault("conditions")
  if conds.kind != JArray:
    return "rust_targets[" & $idx & "].conditions must be an array"
  for i in 0 ..< conds.len:
    if conds[i].kind != JString or conds[i].getStr().len == 0:
      return "rust_targets[" & $idx & "].conditions[" & $i & "] must be a non-empty string"
  let features = entry.getOrDefault("features")
  if not features.isNil:
    if features.kind != JArray:
      return "rust_targets[" & $idx & "].features must be an array of cargo feature tokens"
    var seenFeatures: seq[string] = @[]
    for i in 0 ..< features.len:
      if features[i].kind != JString or
          not isRustCargoFeatureToken(features[i].getStr()):
        return "rust_targets[" & $idx & "].features[" & $i &
               "] is not a valid cargo feature token (fail-closed)"
      let token = features[i].getStr()
      if token in seenFeatures:
        return "rust_targets[" & $idx & "].features duplicate token '" &
               token & "' (fail-closed)"
      seenFeatures.add(token)
  ""

func validateRustScopeSection*(lockData: JsonNode): RustScopeCheck {.raises: [].} =
  ## Validate the additive vks_rust section of a verification_scope.lock:
  ## every rust_targets entry must be present and well-formed, (module, symbol)
  ## pairs unique, and the DECLARED `vksRust` integer must equal the count
  ## derived from the entries. A lock with neither field is a legacy Nim-only
  ## lock (checked=false, ok=true). Any violation is fail-closed.
  let hasTargets = not lockData.getOrDefault("rust_targets").isNil
  let hasDeclared = not lockData.getOrDefault("vksRust").isNil
  if not hasTargets and not hasDeclared:
    return RustScopeCheck(checked: false, ok: true, computedVksRust: 0)
  if hasTargets != hasDeclared:
    return RustScopeCheck(checked: true, ok: false, computedVksRust: 0,
      reason: "partial rust scope declaration: rust_targets and vksRust must both be present")
  let targets = lockData.getOrDefault("rust_targets")
  if targets.kind != JArray:
    return RustScopeCheck(checked: true, ok: false,
      reason: "rust_targets must be an array")
  var seen: seq[string] = @[]
  var cargoFeatures: seq[string] = @[]
  for i in 0 ..< targets.len:
    let reason = validateRustTargetEntry(targets[i], i)
    if reason.len > 0:
      return RustScopeCheck(checked: true, ok: false, reason: reason)
    let key = targets[i].getOrDefault("module").getStr() & "::" &
              targets[i].getOrDefault("symbol").getStr()
    if key in seen:
      return RustScopeCheck(checked: true, ok: false,
        reason: "duplicate rust target: " & key)
    seen.add(key)
    let features = rustTargetFeatures(targets[i])
    if i == 0:
      cargoFeatures = features
    elif features != cargoFeatures:
      return RustScopeCheck(checked: true, ok: false,
        reason: "rust_targets feature sets differ: rust_targets[0] declares [" &
                cargoFeatures.join(",") & "] but rust_targets[" & $i &
                "] declares [" & features.join(",") & "] — one extraction " &
                "run carries ONE feature set (fail-closed)")
  let declared = lockData.getOrDefault("vksRust")
  if declared.kind != JInt or declared.getInt() < 0:
    return RustScopeCheck(checked: true, ok: false, computedVksRust: 0,
      reason: "vksRust must be a non-negative integer")
  let computed = targets.len
  if declared.getInt() != computed:
    return RustScopeCheck(checked: true, ok: false, computedVksRust: computed,
      reason: "vksRust mismatch: declared " & $declared.getInt() &
              " vs computed " & $computed & " from rust_targets")
  var monomorphize = false
  let monoNode = lockData.getOrDefault("rustMonomorphize")
  if not monoNode.isNil:
    if monoNode.kind != JBool:
      return RustScopeCheck(checked: true, ok: false, computedVksRust: computed,
        reason: "rustMonomorphize must be a boolean (fail-closed)")
    monomorphize = monoNode.getBool()
  RustScopeCheck(checked: true, ok: true, computedVksRust: computed,
                 cargoFeatures: cargoFeatures, monomorphize: monomorphize)

func buildRustScopeJson*(targets: JsonNode; vksRust: int): string {.raises: [].} =
  ## Canonical lock members for a VALIDATED rust_targets array: fields are
  ## re-emitted in a fixed order (commit, module, symbol, signatureHash,
  ## specRef, conditions, features) so the lock bytes stay deterministic
  ## regardless of the declaration's key or feature order. The optional
  ## `features` member is emitted on every target iff ANY target declared it;
  ## a default-only declaration omits it everywhere (byte-identical
  ## regeneration of pre-features locks). Callers must validateRustScopeSection
  ## first.
  var anyFeatures = false
  for t in targets.elems:
    if not t.getOrDefault("features").isNil:
      anyFeatures = true
      break
  var arr = "["
  for i in 0 ..< targets.len:
    if i > 0: arr.add(",")
    let t = targets[i]
    let commit = t.getOrDefault("commit").getStr()
    let module = t.getOrDefault("module").getStr()
    let symbol = t.getOrDefault("symbol").getStr()
    let signatureHash = t.getOrDefault("signatureHash").getStr()
    let specRef = t.getOrDefault("specRef").getStr()
    let conds = t.getOrDefault("conditions")
    arr.add("{\"commit\":" & scopeJsonEscape(commit) &
      ",\"module\":" & scopeJsonEscape(module) &
      ",\"symbol\":" & scopeJsonEscape(symbol) &
      ",\"signatureHash\":" & scopeJsonEscape(signatureHash) &
      ",\"specRef\":" & scopeJsonEscape(specRef) &
      ",\"conditions\":[")
    for j in 0 ..< conds.len:
      if j > 0: arr.add(",")
      arr.add(scopeJsonEscape(conds[j].getStr()))
    arr.add("]")
    if anyFeatures:
      let features = rustTargetFeatures(t)
      arr.add(",\"features\":[")
      for j in 0 ..< features.len:
        if j > 0: arr.add(",")
        arr.add(scopeJsonEscape(features[j]))
      arr.add("]")
    arr.add("}")
  arr.add("]")
  "\"rust_targets\":" & arr & ",\"vksRust\":" & $vksRust

proc buildScopeLockJson*(projectRoot: string; existingLock: JsonNode = nil;
    moduleSources: Table[string, string] = initTable[string, string]()): string {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Deterministic verification_scope.lock JSON (schema v3, additively extended
  ## with the vks_rust members `rust_targets` + `vksRust`) derived from the
  ## runtime kernel registry. Must be called after `generateAxiomInit()` so the
  ## registry is populated.
  ## The existing-lock Rust declaration and pre-loaded `moduleSources` are
  ## passed in by the caller (core purity: zero new file reads in src/core/).
  ## An invalid or unbound Rust declaration returns "" (regeneration refused).
  let kernelExemptSymbols = loadKernelExemptSymbols(projectRoot)
  let (kernelTotal, kernelSymbols) = collectKernelSymbols(projectRoot)
  var rustCheck = RustScopeCheck(checked: false, ok: true, computedVksRust: 0)
  var rustTargets = newJArray()
  if existingLock != nil:
    rustCheck = validateRustScopeSection(existingLock)
    if rustCheck.checked and rustCheck.ok:
      if not verifyRustSignatureBindingFromSources(moduleSources, existingLock).ok:
        return ""
      rustTargets = existingLock.getOrDefault("rust_targets")
  if not rustCheck.ok:
    return ""
  var symJson = "["
  for i, s in kernelSymbols:
    if i > 0: symJson.add(",")
    symJson.add(scopeJsonEscape(s))
  symJson.add("]")
  var exemptJson = "["
  for i, s in kernelExemptSymbols:
    if i > 0: exemptJson.add(",")
    exemptJson.add(scopeJsonEscape(s))
  exemptJson.add("]")
  let rustJson = if rustCheck.checked:
      buildRustScopeJson(rustTargets, rustCheck.computedVksRust)
    else:
      "\"rust_targets\":[],\"vksRust\":0"
  "{\"schema_version\":" & $VERIFICATION_SCOPE_SCHEMA_VERSION & ",\"kernel_total\":" & $kernelTotal &
    ",\"kernel_symbols\":" & symJson &
    ",\"vksTotal\":" & $(kernelTotal - kernelExemptSymbols.len) &
    ",\"kernel_exempt_symbols\":" & exemptJson &
    "," & rustJson &
    ",\"last_updated\":\"runtime-auto\",\"updated_by\":\"ax scope lock\"}"
