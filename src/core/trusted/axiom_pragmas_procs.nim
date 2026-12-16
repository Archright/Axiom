# nim-check: skip (include fragment — not an independent translation unit)
axiomLayer "trusted.core.pragmas-procs"

import core/crypto/hash_kernel
import core/macros/best_effort
import core/trusted/scope_version

import std/[algorithm, json]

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
    case c
    of '"': result.add("\\\"")
    of '\\': result.add("\\\\")
    of '\n': result.add("\\n")
    of '\r': result.add("\\r")
    of '\t': result.add("\\t")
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
  ## whitespace removed and, for a `fn`, the body-opening `{` (and whitespace
  ## before it) dropped. Multi-line declarations are NOT folded (fail-closed).
  ##
  ## A `const`/`static` declaration ends in `;` (never `{`), so for that kind
  ## canonicalisation reduces to the FULL trimmed line
  ## `[pub|pub(crate)] const NAME: TYPE = VALUE;` / `[static] NAME: TYPE = VALUE;`
  ## — the visibility/`static` prefix and the terminating `;` are part of the
  ## identity, so moving a byte of that line breaks the binding. The `fn`
  ## behaviour is unchanged (the committed locks must keep binding byte-for-byte).
  result = declLine.strip()
  if result.endsWith("{"):
    result = result[0 ..< result.len - 1].strip()

func rustSignatureDigest*(declLine: string): string {.raises: [].} =
  ## sha256 hex of `canonicalRustSignatureLine(declLine)`.
  hash_kernel.sha256Hex(canonicalRustSignatureLine(declLine))

type
  RustDeclKind* = enum
    ## The declaration kinds a `signatureHash` may be bound against. `fn` is the
    ## default so every pre-#1294 lock entry (which has no `kind`) keeps its
    ## exact byte-for-byte behaviour.
    rdFn = "fn"
    rdConst = "const"

func parseRustDeclKind*(s: string): tuple[known: bool, kind: RustDeclKind] {.raises: [].} =
  ## Closed vocabulary: an unrecognised string is NOT coerced to the default —
  ## the caller maps `known == false` to its own distinct fail-closed reason.
  case s
  of "fn": (true, rdFn)
  of "const": (true, rdConst)
  else: (false, rdFn)

func isRustIdentChar(c: char): bool {.raises: [].} =
  c in {'a'..'z', 'A'..'Z', '0'..'9', '_'}

func findRustFnSignatureLine(source, fnName: string): string {.raises: [].} =
  ## The declaration line introducing `fn <fnName>` — "" when absent. Identical
  ## to the pre-#1294 routine: the existing committed locks must keep binding
  ## exactly as before.
  if fnName.len == 0:
    return ""
  let needle = "fn " & fnName
  for rawLine in source.splitLines():
    let line = rawLine.strip()
    if line.len == 0 or line.startsWith("//"):
      continue
    let at = line.find(needle)
    if at < 0:
      continue
    let after = at + needle.len
    if after < line.len and line[after] notin {'(', '<', ' ', '\t'}:
      continue
    return line
  ""

func findRustConstSignatureLine(source, name: string): string {.raises: [].} =
  ## The declaration line introducing `const <name>` (optionally `pub`,
  ## `pub(crate)`, or `static` / `static mut`) — "" when absent. The name must
  ## be a whole identifier immediately followed by `:` so `NAME` never binds
  ## `NAME_EXTRA`, and the keyword must sit on an identifier boundary so
  ## `myconst NAME` is not mistaken for a declaration.
  if name.len == 0:
    return ""
  let needles = ["const " & name, "static " & name, "static mut " & name]
  for rawLine in source.splitLines():
    let line = rawLine.strip()
    if line.len == 0 or line.startsWith("//"):
      continue
    for needle in needles:
      let at = line.find(needle)
      if at < 0:
        continue
      if at > 0 and line[at - 1].isRustIdentChar:
        continue
      let after = at + needle.len
      if after < line.len and line[after] == ':':
        return line
  ""

func findRustSignatureLine*(source, name: string;
    kind: RustDeclKind = rdFn): string {.raises: [].} =
  ## Kind-aware declaration-line lookup. `rdFn` is the default so every existing
  ## two-argument call and every committed lock keeps its exact behaviour.
  case kind
  of rdFn: findRustFnSignatureLine(source, name)
  of rdConst: findRustConstSignatureLine(source, name)

func rustTargetFnName(symbol: string): string {.raises: [].} =
  ## The bare declaration name at the tail of a `module::name` symbol.
  let sep = symbol.rfind("::")
  if sep < 0: symbol else: symbol[sep + 2 ..< symbol.len]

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

func rustDeclKindWord(kind: RustDeclKind): string {.raises: [].} =
  case kind
  of rdFn: "fn"
  of rdConst: "const"

func rustDeclarationNotFoundReason(source, name, displayPath: string;
    idx: int; kind: RustDeclKind): string {.raises: [].} =
  ## The distinct "declaration absent" reason. If the same name DOES exist under
  ## the OTHER declaration kind (the #494 diagnostic-confusion class: a const
  ## target whose name is only a fn, or vice versa) say so explicitly rather
  ## than emitting the bare "declares no '<kind> X'" message.
  let other = if kind == rdFn: rdConst else: rdFn
  let otherLine = findRustSignatureLine(source, name, other)
  result = "rust_targets[" & $idx & "] signature line not found: module '" &
           displayPath & "' declares no '" & kind.rustDeclKindWord & " " & name & "'"
  if otherLine.len > 0:
    result.add(" (a " & other.rustDeclKindWord & " declaration with that name exists)")
  result.add(" (fail-closed)")

func verifyRustSignatureBindingFromSources*(moduleSources: Table[string, string];
    lockData: JsonNode;
    modulePaths: Table[string, string] = initTable[string, string]()):
    RustSignatureBinding {.raises: [].} =
  ## Pure signatureHash binding check (issue #223) over pre-loaded module
  ## sources keyed by `moduleRel`. An optional per-entry `kind` selects WHICH
  ## declaration the digest is taken over (`fn` — the default and every
  ## pre-#1294 lock — or `const`); an unrecognised kind is its own fail-closed
  ## class, never coerced to the default.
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
    let kindNode = entry.getOrDefault("kind")
    var kind = rdFn
    if not kindNode.isNil:
      if kindNode.kind != JString:
        return RustSignatureBinding(checked: true, ok: false,
          reason: "rust_targets[" & $i & "].kind malformed: not a string " &
                  "(fail-closed)")
      let parsed = parseRustDeclKind(kindNode.getStr())
      if not parsed.known:
        return RustSignatureBinding(checked: true, ok: false,
          reason: "rust_targets[" & $i & "].kind unknown: '" & kindNode.getStr() &
                  "' is not a recognised declaration kind ('fn'|'const') " &
                  "(fail-closed)")
      kind = parsed.kind
    let symbol = entry.getOrDefault("symbol").getStr()
    let moduleRel = entry.getOrDefault("module").getStr()
    if moduleRel.len == 0 or not moduleSources.hasKey(moduleRel):
      return RustSignatureBinding(checked: true, ok: false,
        reason: "rust_targets[" & $i & "].module unresolvable: '" & moduleRel &
                "' was not loaded (fail-closed)")
    let source = moduleSources.getOrDefault(moduleRel)
    let displayPath = modulePaths.getOrDefault(moduleRel, moduleRel)
    let declName = rustTargetFnName(symbol)
    let declLine = findRustSignatureLine(source, declName, kind)
    if declLine.len == 0:
      return RustSignatureBinding(checked: true, ok: false,
        reason: rustDeclarationNotFoundReason(source, declName, displayPath,
                                               i, kind))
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
  # `kind` is OPTIONAL (absent = "fn", the pre-#1294 behaviour). When present it
  # must be a recognised declaration kind; an unknown value is its own schema
  # violation, never silently defaulted.
  let kindNode = entry.getOrDefault("kind")
  if not kindNode.isNil:
    if kindNode.kind != JString:
      return "rust_targets[" & $idx & "].kind must be a string ('fn'|'const')"
    if not parseRustDeclKind(kindNode.getStr()).known:
      return "rust_targets[" & $idx & "].kind unknown: '" & kindNode.getStr() &
             "' is not a recognised declaration kind ('fn'|'const') (fail-closed)"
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
  RustScopeCheck(checked: true, ok: true, computedVksRust: computed,
                 cargoFeatures: cargoFeatures)

func buildRustScopeJson*(targets: JsonNode; vksRust: int): string {.raises: [].} =
  ## Canonical lock members for a VALIDATED rust_targets array: fields are
  ## re-emitted in a fixed order (commit, module, symbol, signatureHash,
  ## [kind], specRef, conditions, features) so the lock bytes stay deterministic
  ## regardless of the declaration's key or feature order. The optional
  ## `features` member is emitted on every target iff ANY target declared it;
  ## a default-only declaration omits it everywhere (byte-identical
  ## regeneration of pre-features locks). The optional `kind` member is emitted
  ## per-entry only when that entry declared it (absent = `fn`), so a lock with
  ## no explicit kinds regenerates byte-identically and a `const` entry
  ## round-trips its kind instead of being re-read as the `fn` default. Callers
  ## must validateRustScopeSection first.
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
    let kindNode = t.getOrDefault("kind")
    let specRef = t.getOrDefault("specRef").getStr()
    let conds = t.getOrDefault("conditions")
    arr.add("{\"commit\":" & scopeJsonEscape(commit) &
      ",\"module\":" & scopeJsonEscape(module) &
      ",\"symbol\":" & scopeJsonEscape(symbol) &
      ",\"signatureHash\":" & scopeJsonEscape(signatureHash))
    if not kindNode.isNil:
      arr.add(",\"kind\":" & scopeJsonEscape(kindNode.getStr()))
    arr.add(",\"specRef\":" & scopeJsonEscape(specRef) &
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
