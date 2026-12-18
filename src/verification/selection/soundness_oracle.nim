import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [CatchableError].}

## Independent SoundnessOracle - expected affectedness via three axes.
##
## Axis 1: Catalog-based - reads expectedAffected from the mutation catalog
##         JSON (mutation_catalog.json for W-units, symbol_mutation_catalog.json
##         for VKS symbols).
## Axis 2: Makefile dependency - parses the GNU Make program (Makefile plus
##         recursive includes) and maps declared work-unit targets to W-unit ids
##         when a Makefile change is present in the delta.
## Axis 3: Independent reference implementation - computes affected separately
##         from the selector implementation (no selector import, no selector
##         output): a fixed-point closure over an independent semantic rule
##         model for W-units, and edge-list relaxation over symbol dependency
##         edges for VKS symbols.
##
## Contract sentence 1 (docs/spec/canonical_execution_semantics.md): the oracle
## is implementation- and data-path-independent from the selector and computes
## ExpectedAffected(delta) without sharing closure code with it. Containment
## check: ExpectedAffected subset Selected must hold for selector soundness
## (canonical_execution_semantics.md section 4.2; Appendix D erratum 2026-12-19).

import std/[json, sequtils, strutils, sets, algorithm]

# ---------------------------------------------------------------------------
# expectedAffected - catalog axis (axis 1)
# ---------------------------------------------------------------------------

func expectedAffected*(catalog: JsonNode, changedFiles: seq[string]): seq[string] =
  ## Oracle from mutation catalog JSON: collect expectedAffected for matching
  ## triggerFiles. Deterministic: sorted results.
  ##
  ## catalog: root JsonNode of mutation_catalog.json or
  ##          symbol_mutation_catalog.json (JSON array)
  ## changedFiles: git diff --name-status output (file paths only)
  ## Returns: sorted seq[string] of expected affected unit/symbol ids.
  if catalog.kind != JArray:
    return @[]  # malformed catalog

  var affected = initHashSet[string]()
  let changedFileSet = toHashSet(changedFiles)

  for entry in catalog.items:
    if entry.kind != JObject:
      continue
    if not entry.hasKey("triggerFile"):
      continue
    let triggerFile = entry["triggerFile"].getStr()
    if triggerFile.len > 0 and triggerFile in changedFileSet:
      if not entry.hasKey("expectedAffected"):
        continue
      let expected = entry["expectedAffected"]
      if expected.kind == JArray:
        for symbolNode in expected.items:
          if symbolNode.kind == JString:
            let symbol = symbolNode.getStr()
            if symbol.len > 0:
              affected.incl(symbol)

  result = toSeq(affected)
  result.sort(cmp)

# ---------------------------------------------------------------------------
# Makefile dependency axis (axis 2)
# ---------------------------------------------------------------------------

type
  MakefileSource* = object
    path*: string
    content*: string

func isMakefileChangePath*(path: string): bool {.raises: [].} =
  ## True when the changed path is a Makefile program input under the
  ## Makefile-pervasive invocation class.
  path == "Makefile" or path.endsWith("/Makefile")

func makefileIncludes*(content: string): seq[string] {.raises: [].} =
  ## Extract literal include file paths from GNU Make source text.
  ## Deterministic: first-seen order, duplicate-free; variable-bearing include
  ## tokens are ignored (only literal repository paths are returned).
  result = @[]
  var seen = initHashSet[string]()
  for rawLine in content.splitLines():
    var line = rawLine.strip()
    if line.len == 0 or line.startsWith("#"):
      continue
    let hashPos = line.find('#')
    if hashPos >= 0:
      line = line[0 ..< hashPos].strip()
    if line.len == 0:
      continue
    var rest = ""
    if line.startsWith("include "):
      rest = line[8 .. ^1].strip()
    elif line.startsWith("-include "):
      rest = line[9 .. ^1].strip()
    elif line.startsWith("sinclude "):
      rest = line[9 .. ^1].strip()
    else:
      continue
    for tok in rest.splitWhitespace():
      if tok.len == 0 or '$' in tok:
        continue
      if tok notin seen:
        seen.incl(tok)
        result.add(tok)

func joinMakefileLogicalLines(content: string): seq[string] {.raises: [].} =
  ## Join backslash continuations; keep recipe lines (leading tab) intact.
  var current = ""
  for rawLine in content.splitLines():
    if rawLine.startsWith("\t"):
      if current.len > 0:
        result.add(current)
        current = ""
      result.add(rawLine)
      continue
    if current.len > 0:
      current.add(" ")
    let stripped = rawLine.strip()
    if stripped.endsWith("\\"):
      current.add(stripped[0 ..< stripped.len - 1].strip())
    else:
      current.add(stripped)
      result.add(current)
      current = ""
  if current.len > 0:
    result.add(current)

func extractMakefileTargets(content: string): seq[string] {.raises: [].} =
  ## Extract target names declared by explicit rules in GNU Make source text.
  ## Recipes, comments, variable assignments, directives, special dot-targets
  ## and variable/pattern targets are skipped; first-seen order, unique.
  result = @[]
  const DirectiveHeads = ["include", "-include", "sinclude", "ifeq", "ifneq",
                          "ifdef", "ifndef", "else", "endif", "define", "endef",
                          "export", "unexport", "override", "undefine", "vpath"]
  var seen = initHashSet[string]()
  for line in joinMakefileLogicalLines(content):
    if line.len == 0 or line.startsWith("\t"):
      continue
    var text = line
    let hashPos = text.find('#')
    if hashPos >= 0:
      text = text[0 ..< hashPos]
    text = text.strip()
    if text.len == 0:
      continue
    let toks = text.splitWhitespace()
    if toks.len == 0 or toks[0] in DirectiveHeads:
      continue
    let colonPos = text.find(':')
    let eqPos = text.find('=')
    if colonPos < 0:
      continue
    if eqPos >= 0 and (eqPos < colonPos or eqPos == colonPos + 1):
      continue  # variable assignment, not a rule
    let lhs = text[0 ..< colonPos].strip()
    if lhs.len == 0:
      continue
    for t in lhs.splitWhitespace():
      if t.len == 0 or t.startsWith(".") or '$' in t or '%' in t:
        continue
      if t notin seen:
        seen.incl(t)
        result.add(t)

func makefileDependencyAffected*(
    changedFiles: seq[string];
    sources: seq[MakefileSource];
    unitTargets: seq[(string, string)]): seq[string] =
  ## Axis 2 (Makefile dependency axis): when the delta contains a Makefile
  ## program change, ExpectedAffected is every work unit whose declared
  ## invocation target occurs in the parsed Makefile target graph. Implemented
  ## independently of the selector's hardcoded Makefile rule.
  ##
  ## changedFiles: git diff --name-status output (file paths only)
  ## sources: parsed Makefile program sources (root plus recursive includes)
  ## unitTargets: (unitId, unitTargetName) pairs from the W-unit catalog
  ## Returns: sorted seq[string] of affected W-unit ids (empty when the delta
  ##          contains no Makefile change or no sources are supplied).
  var changedMakefile = false
  for f in changedFiles:
    if isMakefileChangePath(f):
      changedMakefile = true
      break
  if not changedMakefile or sources.len == 0:
    return @[]

  var targets = initHashSet[string]()
  for src in sources:
    for t in extractMakefileTargets(src.content):
      targets.incl(t)

  var affected = initHashSet[string]()
  for (unitId, unitName) in unitTargets:
    if unitName.len == 0:
      continue
    var matched = false
    for t in targets:
      if t == unitName or t == "local-" & unitName or
         t.startsWith("local-" & unitName & "-"):
        matched = true
        break
    if matched:
      affected.incl(unitId)
  result = toSeq(affected)
  result.sort(cmp)

# ---------------------------------------------------------------------------
# Independent reference implementation (axis 3) - symbol level
# ---------------------------------------------------------------------------

func independentReferenceAffected*(
    changedFiles: seq[string];
    universe: seq[string];
    dependencyEdges: seq[(string, string)] = @[]): seq[string] =
  ## Independent reference: transitive affected symbols computed by iterative
  ## edge-list relaxation (not the selector's BFS queue/predecessor algorithm).
  ##
  ## changedFiles: git diff --name-status output (file paths only)
  ## universe: VKS symbols in modulePath::functionName format
  ## dependencyEdges: (dependency, dependent) pairs; when a dependency is
  ##                  affected its dependent becomes affected (fixed point)
  ## Returns: sorted seq[string] of symbols whose sourceFile matches a changed
  ## file or that are transitively reachable through dependencyEdges.
  var universeSet = initHashSet[string]()
  for symbol in universe:
    universeSet.incl(symbol)
  let changedFileSet = toHashSet(changedFiles)

  var affected = initHashSet[string]()
  for symbol in universeSet:
    let pos = symbol.find("::")
    if pos >= 0:
      let sourceFile = symbol[0 ..< pos]
      if sourceFile in changedFileSet:
        affected.incl(symbol)

  if dependencyEdges.len > 0:
    var changed = true
    while changed:
      changed = false
      for (dependency, dependent) in dependencyEdges:
        if dependency in affected and dependent in universeSet and
           dependent notin affected:
          affected.incl(dependent)
          changed = true

  result = toSeq(affected)
  result.sort(cmp)

# ---------------------------------------------------------------------------
# Independent reference implementation (axis 3) - W-unit level
# ---------------------------------------------------------------------------

func referencePatternMatches(filePath, pattern: string): bool {.raises: [].} =
  ## Independent simple pattern matcher written separately from the selector:
  ## trailing '/' is a directory prefix, a single '*' matches prefix+suffix,
  ## and a bare token matches exact or path-suffix form.
  if pattern.endsWith("/"):
    return filePath.startsWith(pattern)
  if '*' in pattern:
    let parts = pattern.split('*')
    if parts.len == 2:
      return filePath.startsWith(parts[0]) and filePath.endsWith(parts[1])
    return pattern in filePath
  result = filePath == pattern or filePath.endsWith("/" & pattern)

func independentReferenceWorkUnits*(
    changedFiles: seq[string];
    unitPatterns: seq[(string, seq[string])]): seq[string] =
  ## Axis 3 (independent reference implementation, W-units): computes affected
  ## work units separately from the selector using a fixed-point closure over
  ## direct input-closure patterns plus an independent semantic implication
  ## model derived from the P1 avoidable-work matrix input-closure map.
  ##
  ## changedFiles: git diff --name-status output (file paths only)
  ## unitPatterns: (unitId, pathPatterns) pairs from the W-unit catalog
  ## Returns: sorted seq[string] of affected W-unit ids. Does not import or
  ##          call the selector implementation.
  var universe = initHashSet[string]()
  for (unitId, _) in unitPatterns:
    universe.incl(unitId)
  var affected = initHashSet[string]()
  for cf in changedFiles:
    for (unitId, patterns) in unitPatterns:
      for pat in patterns:
        if referencePatternMatches(cf, pat):
          affected.incl(unitId)
          break
    if isMakefileChangePath(cf):
      for u in ["W1", "W2", "W3", "W4", "W5", "W6", "W7", "W8", "W9"]:
        if u in universe:
          affected.incl(u)
    if cf.startsWith("src/generated/"):
      for u in ["W1", "W2", "W3", "W4", "W5", "W6", "W7", "W8", "W10"]:
        if u in universe:
          affected.incl(u)
    if cf.startsWith("src/"):
      for u in ["W4", "W5", "W6", "W7", "W8", "W10"]:
        if u in universe:
          affected.incl(u)
    if cf.startsWith("src/core/"):
      for u in ["W4", "W11"]:
        if u in universe:
          affected.incl(u)
    if cf.startsWith("docs/spec/"):
      for u in ["W4", "W7"]:
        if u in universe:
          affected.incl(u)
    if cf == "config/readiness_policy.json" and "W7" in universe:
      affected.incl("W7")
  var changed = true
  while changed:
    changed = false
    if "W2" in affected and "W3" in universe and "W3" notin affected:
      affected.incl("W3")
      changed = true
  result = @[]
  for u in affected:
    if u in universe:
      result.add(u)
  result.sort(cmp)

# ---------------------------------------------------------------------------
# checkContainment - ExpectedAffected subset Selected
# ---------------------------------------------------------------------------

func checkContainment*(expectedAffected: seq[string], selected: seq[string]): tuple[ok: bool, missing: seq[string]] =
  ## Verify soundness containment: ExpectedAffected subset Selected.
  ## Returns (ok, missing) where ok=true iff every expected unit is selected.
  ##
  ## expectedAffected: oracle output (sorted, no duplicates)
  ## selected: selector output (sorted, no duplicates)
  ## Returns: ok=true if ExpectedAffected subset Selected, missing=list of
  ## expected but not selected. Output missing is sorted.
  ##
  ## This is the core soundness check: if the selector's Selected set contains
  ## all units that the independent oracle expects to be affected, the selector
  ## is sound for this change (modulo the oracle being a conservative lower-bound).

  if expectedAffected.len == 0:
    return (ok: true, missing: @[])

  var selectedSet = initHashSet[string]()
  for s in selected:
    selectedSet.incl(s)

  var missing = initHashSet[string]()
  for symbol in expectedAffected:
    if symbol notin selectedSet:
      missing.incl(symbol)

  (ok: missing.len == 0, missing: toSeq(missing).sorted(cmp))

{.pop.}
