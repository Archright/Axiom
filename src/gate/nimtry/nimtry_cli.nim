import core/trusted/layer_declaration
axiomLayer "gate"
{.push raises: [].}

## Nimtry standalone CLI entry point — unified Tier 2d gate.
##
## Runs all nimtry queries (soc-transitive, solid-lsp, solid-srp) PLUS
## the core architecture rules (layer import violations, SSOT type placement,
## SOLID forbidden calls, SSOT forbidden assignments, surface area limits,
## DRY duplicate detection) that were previously in architecture_gate.
##
## Usage: nimtry [--full-tree] [file1.nim file2.nim ...]

import std/os
import std/strutils
import std/options
import std/sequtils
import std/osproc
import std/json
import std/tables
import std/algorithm
import std/sets
import std/times
import core/axiom_pragmas
{.pop.}

import core/parsers/safe_parsers
import core/results
import gate/architecture_ast_facts
import core/gate/architecture_policy
import gate/rule_patterns
import gate/nimtry/nimtry_query
import gate/nimtry/nimtry_cache
import gate/nimtry/nimtry_extract_part3_part2
import gate/nimtry/nimtry_policy_lock
import core/utils/file_utils
import core/utils/repo_root
import checksums/sha2
import infrastructure/logger
import infrastructure/logging_facade

type
  Baseline* = object
    totalViolations*: int
    errorCount*: int
  NimtryMeasurement* = object
    ## Measurement ledger record for one stable violation identity.
    metric*: string
    observed*: float
    threshold*: float
    hasThreshold*: bool
    direction*: string
    unit*: string
    occurrences*: int

  NimtryIdentity* = object
    ## Identity ledger record: stable across measurement-only changes.
    id*: string
    rule*: string
    family*: string
    file*: string
    subject*: string
    severity*: string
    anchorCount*: int
    measurement*: NimtryMeasurement
    hasMeasurement*: bool
    detail*: string

  NimtryLedgerVerdict* = object
    valid*: bool
    newIds*: seq[string]
    worseIds*: seq[string]
    improvedIds*: seq[string]
    resolvedIds*: seq[string]
    stableCount*: int

  ViolationBaseline* = object
    version*: int
    schema*: string
    state*: string
    created*: string
    totalViolations*: int
    uniqueIdentities*: int
    bySeverity*: Table[string, int]
    anchors*: Table[string, NimtryIdentity]
    valid*: bool

  ParsedViolation = object
    family: string
    file: string
    baseSubject: string
    metric: string
    observed: float
    threshold: float
    hasThreshold: bool
    direction: string
    unit: string
    ordinalKey: string
    ordinalLine: int
    needsOrdinal: bool

  NimtryStatus* = enum
    nsPass = "PASS"
    nsFail = "FAIL"
    nsQuarantined = "QUARANTINED"

  NimtryResult* = object
    status*: NimtryStatus
    message*: string
    exitCode*: int  ## 0 = pass, 1 = fail

  NimtryContext* = object
    ## Isolated execution context for in-process nimtry.
    ## Created fresh on every call to prevent state contamination.
    errorCount*: int
    cacheHits*: int
    cacheMisses*: int
    allModuleFacts*: seq[ModuleFacts]
    violations*: seq[ArchitectureViolationArtifact]

const
  ## Purity/effect query rules retired in favor of the compiler-authority
  ## `func_first_gate` (R1-R4). The query modules remain untouched as frozen
  ## closure members; the CLI filters their findings so nimtry no longer gates
  ## on text/call-graph heuristics.
  RetiredOracleQueryRules* = [
    "SAFETY-proc-purity",
    "PURITY-new-code-must-be-func",
    "EFFECT-pragma-consistency",
    "EFFECT-transitive-io",
    "EFFECT-enforce-proc-purity",
    "EFFECT-triple-annotation"
  ]

func isRetiredOracleQueryRule*(rule: string): bool {.raises: [].} =
  rule in RetiredOracleQueryRules

const
  NimtryLedgerVersion* = 3
  NimtryLedgerSchema* = "nimtry.baseline.v3"
  NimtryIdentityPolicy* = "nimtry-identity-v1"
  NimtryMeasurementEpsilon = 1e-9

proc loadBaseline*(path: string): Option[Baseline] {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Load ratchet baseline from JSON file.
  ## Returns none if file missing or malformed — graceful degradation.
  if not fileExists(path):
    return none(Baseline)
  let content = try: readFile(path) except CatchableError: return none(Baseline)
  let node = try: parseJson(content) except CatchableError: return none(Baseline)
  try:
    let total = node["total_violations"].getInt()
    let bySev = node["by_severity"]
    let errors = if bySev.hasKey("error"): bySev["error"].getInt() else: total
    return some(Baseline(totalViolations: total, errorCount: errors))
  except CatchableError:
    return none(Baseline)

func normalizeDetail(detail: string): string {.raises: [].} =
  ## Strip line:col numbers from detail to make fingerprints stable across edits.
  ## "src/foo.nim:42:5: message" → "src/foo.nim::: message"
  result = detail
  var i = 0
  while i < result.len:
    if result[i] == ':' and i + 1 < result.len and result[i+1].isDigit:
      # Check if this follows a .nim path
      var j = i - 1
      var hasNimExt = false
      while j >= 4:
        if result[j-3..j] == ".nim":
          hasNimExt = true
          break
        dec j
      if hasNimExt:
        # Skip :digits or :digits:digits pattern (line or line:col)
        var endIdx = i
        var segments = 0
        while endIdx < result.len and segments < 2:
          if result[endIdx] == ':':
            inc endIdx
            while endIdx < result.len and result[endIdx].isDigit:
              inc endIdx
            inc segments
          else:
            break
        if segments >= 1:
          result = result[0..<i] & "::" & result[endIdx..^1]
          i += 2
          continue
    inc i

proc resolveRepoRoot*(fallback = ""): string {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The engine's single root-resolution convention.
  ##
  ## `findRepoRoot()` anchors on the `.axiom_root` file (and honours `AXIOM_ROOT`),
  ## so the answer does not depend on the process working directory. Two call sites
  ## used `getCurrentDir()` instead, which made the scanned tree, the sidecar path
  ## and the stripped path identity depend on where the binary was invoked from:
  ## the same input produced two different measurements. `fallback` is only reached
  ## when both the anchor walk and the CWD read fail.
  result = findRepoRoot()
  if result.len == 0:
    try:
      result = getCurrentDir()
    except OSError:
      result = fallback

func safeInt(s: string; defaultVal = 0): int {.raises: [].} =
  let r = strictParseInt(s.strip())
  if r.isOk: r.get else: defaultVal

func safeFloat(s: string; defaultVal = 0.0): float {.raises: [].} =
  let r = safeParseFloat(s.strip())
  if r.isOk: r.get else: defaultVal

func findBetween(s, a, b: string; defaultVal = ""): string {.raises: [].} =
  let i = s.find(a)
  if i < 0:
    return defaultVal
  let st = i + a.len
  let j = s.find(b, st)
  if j < 0:
    return defaultVal
  result = s[st ..< j]

func tokenAfter(s, marker: string): string {.raises: [].} =
  let i = s.find(marker)
  if i < 0:
    return ""
  let st = i + marker.len
  if st >= s.len:
    return ""
  var e = st
  while e < s.len and s[e] notin {' ', '\t', '\n', '\r'}:
    inc e
  result = s[st ..< e]

func lineAfterNimColon(prefix: string): int {.raises: [].} =
  let i = prefix.rfind(".nim:")
  if i < 0:
    return 0
  let st = i + ".nim:".len
  if st >= prefix.len:
    return 0
  var e = st
  while e < prefix.len and prefix[e] in {'0'..'9'}:
    inc e
  result = safeInt(prefix[st ..< e])

func splitFamily(detail: string): (string, string) {.raises: [].} =
  let lb = detail.find('[')
  let rb = detail.find(']')
  if lb == 0 and rb > lb:
    return (detail[1 ..< rb], detail[rb + 1 .. ^1].strip)
  ("", detail)

func initParsed(family, file: string): ParsedViolation {.raises: [].} =
  ParsedViolation(
    family: family,
    file: file.replace("\\", "/"),
    baseSubject: "",
    metric: "occurrences",
    observed: 1.0,
    threshold: 0.0,
    hasThreshold: false,
    direction: "higher_is_worse",
    unit: "occurrences",
    ordinalKey: "",
    ordinalLine: 0,
    needsOrdinal: false)

func applySurfaceSloc(p: var ParsedViolation; rule, body: string) {.raises: [].} =
  let name = findBetween(body, " function ", " spans ")
  let nStr = findBetween(body, " spans ", " effective SLOC")
  let tStr = findBetween(body, "(max ", ")")
  let fi = body.find(" function ")
  let prefix = if fi > 0: body[0 ..< fi] else: ""
  p.ordinalLine = lineAfterNimColon(prefix)
  if p.file.len == 0:
    let ci = prefix.rfind(".nim:")
    if ci >= 0:
      p.file = prefix[0 ..< ci + 4]
  p.baseSubject = "function:" & name
  p.needsOrdinal = true
  p.ordinalKey = p.family & "::" & rule & "::" & p.file & "::" & name
  p.metric = "effective_sloc"
  p.observed = float(safeInt(nStr))
  p.threshold = float(safeInt(tStr))
  p.hasThreshold = true
  p.unit = "SLOC"

func applySurfaceCount(p: var ParsedViolation; body: string) {.raises: [].} =
  if " imports (layer " in body:
    p.baseSubject = "module:imports"
    p.metric = "import_count"
    p.observed = float(safeInt(findBetween(body, " has ", " imports")))
    p.threshold = float(safeInt(findBetween(body, "max ", ")")))
    p.hasThreshold = true
    p.unit = "imports"
  elif " exported functions (layer " in body:
    p.baseSubject = "module:exported_functions"
    p.metric = "exported_function_count"
    p.observed = float(safeInt(findBetween(body, " has ", " exported functions")))
    p.threshold = float(safeInt(findBetween(body, "max ", ")")))
    p.hasThreshold = true
    p.unit = "functions"

func applySolidOcp(p: var ParsedViolation; body: string) {.raises: [].} =
  p.baseSubject = "module:ocp"
  p.metric = "case_branches_without_registry"
  p.observed = float(safeInt(findBetween(body, " has ", " case branches")))
  p.unit = "branches"

func applySolidSrp(p: var ParsedViolation; body: string) {.raises: [].} =
  if "LCOM=" in body:
    p.baseSubject = "metric:lcom"
    p.metric = "lcom"
    p.observed = safeFloat(tokenAfter(body, "LCOM="))
    p.threshold = safeFloat(tokenAfter(body, "threshold "))
    p.hasThreshold = true
    p.direction = "higher_is_worse"
    p.unit = "LCOM"
  elif "TCC=" in body:
    p.baseSubject = "metric:tcc"
    p.metric = "tcc"
    p.observed = safeFloat(tokenAfter(body, "TCC="))
    p.threshold = safeFloat(tokenAfter(body, "threshold "))
    p.hasThreshold = true
    p.direction = "lower_is_worse"
    p.unit = "TCC"

func applyFeature(p: var ParsedViolation; rule, body: string) {.raises: [].} =
  let sp = body.find(' ')
  let path = if sp > 0: body[0 ..< sp] else: body
  p.file = path.replace("\\", "/")
  if rule == "FEATURE-missing-runner":
    p.baseSubject = "missing-runner"
  elif rule == "FEATURE-zombie-runner":
    p.baseSubject = "zombie-runner"
  else:
    p.baseSubject = "feature:" & rule

func applyTypeDup(p: var ParsedViolation; body: string) {.raises: [].} =
  let name = findBetween(body, "Type '", "'")
  var nStr = findBetween(body, "defined in ", " files")
  if nStr.len == 0:
    nStr = findBetween(body, "defined in ", " file")
  p.baseSubject = "type:" & name
  p.metric = "definition_files"
  p.observed = float(safeInt(nStr))
  p.threshold = 1.0
  p.hasThreshold = true
  p.unit = "files"

func applyPatternRules(p: var ParsedViolation; rule, family, body: string) {.raises: [].} =
  if family == "safety-forbidden-patterns":
    p.baseSubject = "pattern:" & rule
  elif family == "hygiene-when-isMainModule-in-test":
    p.baseSubject = "when-isMainModule"
  elif family == "safety-language-ban":
    p.baseSubject = "extension:" & findBetween(body, "extension '", "'")
  elif family == "safety-duplicate-import":
    p.baseSubject = "duplicate-import:" & findBetween(body, "duplicate import of '", "'")
  elif family == "solid-forbidden-pragmas":
    let pragmaName = findBetween(body, "{.", ".}")
    let target = findBetween(body, ".} on ", " from ")
    p.baseSubject = "pragma:" & pragmaName & ":" & target
  elif family == "solid-forbidden-calls":
    p.baseSubject = "call:" & findBetween(body, " calls concrete backend ", " from ")
  elif family == "dry-duplicates":
    let idx = body.find("duplicate: ")
    if idx >= 0:
      let st = idx + "duplicate: ".len
      p.baseSubject = "duplicate:" & (if st < body.len: body[st .. ^1] else: "")
    else:
      p.baseSubject = "duplicate:" & body

func applyStructureRules(p: var ParsedViolation; family, body: string) {.raises: [].} =
  if family == "soc-leaf-module-imports":
    let fi = body.find("Found: ")
    let found = if fi >= 0 and fi + 7 < body.len: body[fi + 7 .. ^1].strip else: ""
    var cnt = 0
    if found.len > 0:
      cnt = 1
      for c in found:
        if c == ',':
          inc cnt
    p.baseSubject = "leaf-imports"
    p.metric = "imported_non_stdlib_modules"
    p.observed = float(cnt)
    p.unit = "imports"
  elif family == "ssot-ratio-owner":
    p.baseSubject = "ratio-division"
  elif family == "soc-layer-imports":
    const marker = "imports from forbidden layer "
    let idx = body.find(marker)
    let tail = if idx >= 0 and idx + marker.len < body.len:
      body[idx + marker.len .. ^1].strip
    else:
      body.strip
    p.baseSubject = "layer-import:" & tail
  elif family == "soc-domain-placement":
    p.baseSubject = "domain-placement"

func analyzeViolation(rule, file, detail: string): ParsedViolation {.raises: [].} =
  let parts = splitFamily(detail)
  let family = parts[0]
  let body = parts[1]
  result = initParsed(family, file)
  if family == "soc-surface-area":
    if " spans " in body and " effective SLOC " in body:
      applySurfaceSloc(result, rule, body)
    else:
      applySurfaceCount(result, body)
  elif family == "solid-ocp":
    applySolidOcp(result, body)
  elif family == "solid-srp":
    applySolidSrp(result, body)
  elif family == "feature-cardinality":
    applyFeature(result, rule, body)
  elif family == "ssot-type-duplication":
    applyTypeDup(result, body)
  else:
    applyPatternRules(result, rule, family, body)
    applyStructureRules(result, family, body)
  if result.baseSubject.len == 0:
    result.baseSubject = "legacy:" & normalizeDetail(detail)
    result.metric = "occurrences"
    result.observed = 1.0
    result.hasThreshold = false
    result.direction = "higher_is_worse"
    result.unit = "occurrences"

func identityHash(family, rule, file, subject: string): string {.raises: [].} =
  var hasher = initSha_256()
  hasher.update("nimtry-identity-v3::" & family & "::" & rule & "::" & file & "::" & subject)
  result = $hasher.digest()

func cmpIdentity(a, b: NimtryIdentity): int {.raises: [].} =
  result = cmp(a.family, b.family)
  if result == 0: result = cmp(a.file, b.file)
  if result == 0: result = cmp(a.subject, b.subject)
  if result == 0: result = cmp(a.id, b.id)

func assignOrdinals(parsed: var seq[ParsedViolation]) {.raises: [].} =
  var ordTuples: seq[(string, int, int)] = @[]
  for i in 0 ..< parsed.len:
    if parsed[i].needsOrdinal:
      ordTuples.add((parsed[i].ordinalKey, parsed[i].ordinalLine, i))
  ordTuples.sort()
  var lastKey = ""
  var rank = 0
  for t in ordTuples:
    if t[0] != lastKey:
      lastKey = t[0]
      rank = 0
    inc rank
    parsed[t[2]].baseSubject = parsed[t[2]].baseSubject & "@" & $rank

func mergeIdentity(result: var seq[NimtryIdentity]; index: var Table[string, int];
                   v: ArchitectureViolationArtifact; p: ParsedViolation) {.raises: [].} =
  let id = identityHash(p.family, v.rule, p.file, p.baseSubject)
  let existing = index.getOrDefault(id, -1)
  if existing < 0:
    index[id] = result.len
    let observed = if p.metric == "occurrences": 1.0 else: p.observed
    result.add(NimtryIdentity(
      id: id, rule: v.rule, family: p.family, file: p.file,
      subject: p.baseSubject, severity: v.severity, anchorCount: 1,
      measurement: NimtryMeasurement(
        metric: p.metric, observed: observed, threshold: p.threshold,
        hasThreshold: p.hasThreshold, direction: p.direction, unit: p.unit,
        occurrences: 1),
      hasMeasurement: true, detail: v.detail))
  else:
    let k = existing
    inc result[k].anchorCount
    inc result[k].measurement.occurrences
    if result[k].measurement.metric == "occurrences":
      result[k].measurement.observed = float(result[k].anchorCount)
    elif p.direction == "lower_is_worse":
      if p.observed < result[k].measurement.observed:
        result[k].measurement.observed = p.observed
    elif p.observed > result[k].measurement.observed:
      result[k].measurement.observed = p.observed
    if v.severity == "error":
      result[k].severity = "error"

func buildNimtryLedger*(violations: seq[ArchitectureViolationArtifact]): seq[NimtryIdentity] {.raises: [].} =
  ## Build the Identity Ledger and Measurement Ledger from raw violations.
  ## Identity = family + rule + canonical file + stable subject (+ ordinal for
  ## same-name functions). Multiple raw occurrences with the same identity are
  ## aggregated into one entry whose occurrence count and observed value are
  ## tracked in the measurement.
  let n = violations.len
  var parsed = newSeq[ParsedViolation](n)
  for i in 0 ..< n:
    let file = if violations[i].files.len > 0: violations[i].files[0] else: ""
    parsed[i] = analyzeViolation(violations[i].rule, file, violations[i].detail)
  assignOrdinals(parsed)
  var index = initTable[string, int]()
  for i in 0 ..< n:
    mergeIdentity(result, index, violations[i], parsed[i])
  result.sort(cmpIdentity)

func measurementToJson(m: NimtryMeasurement): JsonNode {.raises: [].} =
  result = newJObject()
  result["metric"] = %m.metric
  result["observed"] = %m.observed
  if m.hasThreshold:
    result["threshold"] = %m.threshold
  result["direction"] = %m.direction
  result["unit"] = %m.unit
  result["occurrences"] = %m.occurrences

func renderNimtryBaselineV3*(violations: seq[ArchitectureViolationArtifact];
                             created: string;
                             sourceFileCount = 0;
                             measuredHead = "",
                             compilerVersion = ""): string {.raises: [].} =
  ## Serialize the current ledger as schema nimtry.baseline.v3.
  let ledger = buildNimtryLedger(violations)
  var total = 0
  var counts = initTable[string, int]()
  for e in ledger:
    total += e.anchorCount
    counts.mgetOrPut(e.severity, 0).inc(e.anchorCount)
  var j = newJObject()
  j["version"] = %NimtryLedgerVersion
  j["schema"] = %NimtryLedgerSchema
  j["fingerprint_policy"] = %NimtryIdentityPolicy
  j["state"] = %(if ledger.len == 0: "zero" else: "active")
  j["created"] = %created
  j["total_violations"] = %total
  j["unique_identities"] = %ledger.len
  var bySev = newJObject()
  for k, c in counts:
    bySev[k] = %c
  j["by_severity"] = bySev
  var arr = newJArray()
  for e in ledger:
    var o = newJObject()
    o["id"] = %e.id
    o["rule"] = %e.rule
    o["family"] = %e.family
    o["file"] = %e.file
    o["subject"] = %e.subject
    o["severity"] = %e.severity
    o["anchor_count"] = %e.anchorCount
    o["measurement"] = measurementToJson(e.measurement)
    o["detail"] = %e.detail
    arr.add(o)
  j["violations"] = arr
  if ledger.len == 0:
    var zp = newJObject()
    zp["source_file_count"] = %sourceFileCount
    zp["compiler_version"] = %(if compilerVersion.len > 0: compilerVersion else: NimVersion)
    zp["measured_at"] = %created
    zp["measured_head_sha"] = %measuredHead
    j["zero_proof"] = zp
  result = j.pretty

func jsonNumberToFloat(n: JsonNode; outVal: var float): bool {.raises: [].} =
  if n == nil:
    return false
  if n.kind == JInt:
    outVal = float(n.getInt)
    return true
  if n.kind == JFloat:
    outVal = n.getFloat
    return true
  false

func jsonStrField(n: JsonNode; key: string): string {.raises: [].} =
  if n == nil or n.kind != JObject:
    return ""
  let v = n{key}
  if v != nil and v.kind == JString:
    result = v.getStr

func isHexSha(s: string): bool {.raises: [].} =
  if s.len != 40:
    return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f'}:
      return false
  true

func zeroProofValid(zp: JsonNode): bool {.raises: [].} =
  if zp == nil or zp.kind != JObject:
    return false
  let sfc = zp{"source_file_count"}
  if sfc == nil or sfc.kind != JInt or sfc.getInt <= 0:
    return false
  if jsonStrField(zp, "compiler_version").len == 0 or
     jsonStrField(zp, "measured_at").len == 0:
    return false
  isHexSha(jsonStrField(zp, "measured_head_sha"))

func parseMeasurementNode(mNode: JsonNode; outM: var NimtryMeasurement): bool {.raises: [].} =
  if mNode == nil or mNode.kind != JObject:
    return false
  let metric = jsonStrField(mNode, "metric")
  let direction = jsonStrField(mNode, "direction")
  if metric.len == 0 or
     (direction != "higher_is_worse" and direction != "lower_is_worse"):
    return false
  var observed = 0.0
  if not jsonNumberToFloat(mNode{"observed"}, observed):
    return false
  var threshold = 0.0
  var hasThreshold = false
  let thrNode = mNode{"threshold"}
  if thrNode != nil and thrNode.kind != JNull:
    if not jsonNumberToFloat(thrNode, threshold):
      return false
    hasThreshold = true
  let occNode = mNode{"occurrences"}
  if occNode == nil or occNode.kind != JInt or occNode.getInt <= 0:
    return false
  outM = NimtryMeasurement(metric: metric, observed: observed,
    threshold: threshold, hasThreshold: hasThreshold, direction: direction,
    unit: jsonStrField(mNode, "unit"), occurrences: occNode.getInt)
  true

func parseAnchor(v: JsonNode): Option[NimtryIdentity] {.raises: [].} =
  if v == nil or v.kind != JObject:
    return none(NimtryIdentity)
  let id = jsonStrField(v, "id")
  let rule = jsonStrField(v, "rule")
  let family = jsonStrField(v, "family")
  let file = jsonStrField(v, "file")
  let subject = jsonStrField(v, "subject")
  let severity = jsonStrField(v, "severity")
  if id.len == 0 or rule.len == 0 or family.len == 0 or subject.len == 0 or
     severity.len == 0:
    return none(NimtryIdentity)
  let acNode = v{"anchor_count"}
  if acNode == nil or acNode.kind != JInt or acNode.getInt <= 0:
    return none(NimtryIdentity)
  var m: NimtryMeasurement
  if not parseMeasurementNode(v{"measurement"}, m):
    return none(NimtryIdentity)
  some(NimtryIdentity(
    id: id, rule: rule, family: family, file: file, subject: subject,
    severity: severity, anchorCount: acNode.getInt, measurement: m,
    hasMeasurement: true, detail: jsonStrField(v, "detail")))

func rootStateValid(root: JsonNode; state: string; vs: JsonNode): bool {.raises: [].} =
  if jsonStrField(root, "fingerprint_policy") != NimtryIdentityPolicy:
    return false
  let totalNode = root{"total_violations"}
  let uniqNode = root{"unique_identities"}
  if totalNode == nil or totalNode.kind != JInt or
     uniqNode == nil or uniqNode.kind != JInt:
    return false
  if uniqNode.getInt != vs.len or totalNode.getInt < 0:
    return false
  if state == "active":
    return vs.len > 0 and totalNode.getInt > 0
  if vs.len != 0 or totalNode.getInt != 0:
    return false
  zeroProofValid(root{"zero_proof"})

func countAnchor(v: JsonNode; sevSum: var Table[string, int]; sum: var int): bool {.raises: [].} =
  if v == nil or v.kind != JObject:
    return false
  let id = jsonStrField(v, "id")
  let family = jsonStrField(v, "family")
  let rule = jsonStrField(v, "rule")
  let file = jsonStrField(v, "file")
  let subject = jsonStrField(v, "subject")
  let severity = jsonStrField(v, "severity")
  if id.len == 0 or family.len == 0 or rule.len == 0 or subject.len == 0 or
     severity.len == 0:
    return false
  let acNode = v{"anchor_count"}
  if acNode == nil or acNode.kind != JInt or acNode.getInt <= 0:
    return false
  if id != identityHash(family, rule, file, subject):
    return false
  var m: NimtryMeasurement
  if not parseMeasurementNode(v{"measurement"}, m):
    return false
  if m.observed < 0.0:
    return false
  if m.occurrences != acNode.getInt:
    return false
  if m.metric == "occurrences":
    if m.observed < float(acNode.getInt) - NimtryMeasurementEpsilon or
       m.observed > float(acNode.getInt) + NimtryMeasurementEpsilon:
      return false
  sum += acNode.getInt
  sevSum.mgetOrPut(severity, 0).inc(acNode.getInt)
  true

func severityTotalsMatch(root: JsonNode; sevSum: Table[string, int]; sum: int): bool {.raises: [].} =
  let bs = root{"by_severity"}
  if bs == nil or bs.kind != JObject:
    return false
  var total = 0
  for k, v in bs:
    if v.kind != JInt or v.getInt != sevSum.getOrDefault(k, 0):
      return false
    total += v.getInt
  total == sum

proc parseNimtryBaselineV3*(content: string): ViolationBaseline {.raises: [].} =
  result = ViolationBaseline(version: 0, valid: false,
    bySeverity: initTable[string, int](), anchors: initTable[string, NimtryIdentity]())
  var root: JsonNode
  try:
    root = parseJson(content)
  except CatchableError:
    return
  if root == nil or root.kind != JObject:
    return
  let vNode = root{"version"}
  if vNode == nil or vNode.kind != JInt or vNode.getInt != NimtryLedgerVersion:
    return
  if jsonStrField(root, "schema") != NimtryLedgerSchema:
    return
  let state = jsonStrField(root, "state")
  if state != "active" and state != "zero":
    return
  let vs = root{"violations"}
  if vs == nil or vs.kind != JArray or not rootStateValid(root, state, vs):
    return
  var sum = 0
  var sevSum = initTable[string, int]()
  var items = newSeq[NimtryIdentity]()
  for iv in vs:
    if not countAnchor(iv, sevSum, sum):
      return
    let parsed = parseAnchor(iv)
    if parsed.isNone:
      return
    items.add(parsed.get)
  let total = root{"total_violations"}.getInt
  if sum != total or not severityTotalsMatch(root, sevSum, sum):
    return
  for item in items:
    if item.id in result.anchors:
      return
    result.anchors[item.id] = item
  for k, v in root{"by_severity"}:
    result.bySeverity[k] = v.getInt
  result.version = NimtryLedgerVersion
  result.schema = NimtryLedgerSchema
  result.state = state
  result.created = jsonStrField(root, "created")
  result.totalViolations = total
  result.uniqueIdentities = vs.len
  result.valid = true

proc loadBaselineV3(path: string): ViolationBaseline {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if not fileExists(path):
    return ViolationBaseline(version: 0, valid: false,
      bySeverity: initTable[string, int](), anchors: initTable[string, NimtryIdentity]())
  var content = ""
  try:
    content = readFile(path)
  except CatchableError:
    return ViolationBaseline(version: 0, valid: false,
      bySeverity: initTable[string, int](), anchors: initTable[string, NimtryIdentity]())
  result = parseNimtryBaselineV3(content)

func isWorseMeasurement(cur, base: NimtryIdentity): bool {.raises: [].} =
  if cur.measurement.metric != base.measurement.metric:
    return true
  if cur.measurement.direction != base.measurement.direction:
    return true
  if cur.anchorCount > base.anchorCount:
    return true
  if cur.measurement.direction == "lower_is_worse":
    if cur.measurement.observed < base.measurement.observed - NimtryMeasurementEpsilon:
      return true
  else:
    if cur.measurement.observed > base.measurement.observed + NimtryMeasurementEpsilon:
      return true
  if cur.measurement.occurrences > base.measurement.occurrences:
    return true
  false

func isBetterMeasurement(cur, base: NimtryIdentity): bool {.raises: [].} =
  if cur.measurement.metric != base.measurement.metric:
    return false
  if cur.measurement.direction != base.measurement.direction:
    return false
  if cur.measurement.direction == "lower_is_worse":
    if cur.measurement.observed > base.measurement.observed + NimtryMeasurementEpsilon:
      return true
  else:
    if cur.measurement.observed < base.measurement.observed - NimtryMeasurementEpsilon:
      return true
  if cur.anchorCount < base.anchorCount:
    return true
  if cur.measurement.occurrences < base.measurement.occurrences:
    return true
  false

func judgeNimtryLedger*(baseline: ViolationBaseline; current: seq[NimtryIdentity]): NimtryLedgerVerdict {.raises: [].} =
  result.valid = baseline.valid
  if not baseline.valid:
    return
  var seen = initHashSet[string]()
  for cur in current:
    seen.incl(cur.id)
    if cur.id notin baseline.anchors:
      result.newIds.add(cur.id)
    else:
      let base = baseline.anchors.getOrDefault(cur.id)
      if isWorseMeasurement(cur, base):
        result.worseIds.add(cur.id)
      elif isBetterMeasurement(cur, base):
        result.improvedIds.add(cur.id)
      else:
        inc result.stableCount
  for id in baseline.anchors.keys:
    if id notin seen:
      result.resolvedIds.add(id)
  result.newIds.sort()
  result.worseIds.sort()
  result.improvedIds.sort()
  result.resolvedIds.sort()

proc saveBaselineV3(path: string; violations: seq[ArchitectureViolationArtifact];
                    sourceFileCount: int; measuredHead: string) {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let ts = try: now().format("yyyy-MM-dd'T'HH:mm:sszzz") except CatchableError: ""
  let text = renderNimtryBaselineV3(violations, ts, sourceFileCount, measuredHead, NimVersion)
  try:
    writeFile(path, text)
  except CatchableError:
    discard  # axiom:best-effort(ioboundary catch)

proc normalizedPath(path: string): string {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  var p = path.replace("\\", "/")
  # Resolve symlinks to canonical path for DRY detection
  try:
    if symlinkExists(p):
      let target = expandSymlink(p)
      if target.len > 0:
        p = target.replace("\\", "/")
  except OSError:
    discard
  # Strip repo root prefix for consistent comparison
  let repoRoot = resolveRepoRoot()
  if repoRoot.len > 0:
    let prefix = repoRoot.replace("\\", "/") & "/"
    if p.startsWith(prefix):
      p = p[prefix.len .. ^1]
  p

proc collectSourceFiles(repoRoot: string; fullTree: bool; stagedFiles: seq[
    string]): seq[string] {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if fullTree:
    try:
      for path in walkDirRec(repoRoot / "src"):
        if path.endsWith(".nim"):
          result.add(normalizedPath(path))
    except CatchableError:
      discard  # axiom:best-effort(ioboundary catch)
  else:
    for rawPath in stagedFiles:
      if rawPath.endsWith(".nim"):
        result.add(normalizedPath(rawPath))
      elif dirExists(repoRoot / rawPath):
        try:
          for path in walkDirRec(if isAbsolute(rawPath): rawPath else: repoRoot / rawPath):
            if path.endsWith(".nim"):
              result.add(normalizedPath(path))
        except CatchableError:
          discard  # axiom:best-effort(ioboundary catch)
  # walkDirRec yields filesystem(readdir) order, which is NOT deterministic
  # across machines (ext4/xfs vs local). Sorting at the collection entry makes
  # allModuleFacts order deterministic so last-write-wins bare-name resolution
  # in call_graph/effect_queries/purity_queries never flips on CI.
  algorithm.sort(result)

proc shellQuote(s: string): string {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Simple POSIX shell single-quote escaping.
  "'" & s.replace("'", "'\\''") & "'"

proc measuredHeadSha(root: string): string {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## HEAD of the checkout this measurement ran in (#474 Gap 2). Acquired at RUN
  ## time, never at compile time: bin/nimtry is a cached binary rebuilt only when
  ## src/gate/nimtry* sources change, so a compile-time constant would name the
  ## BUILD's commit while claiming to name the MEASUREMENT's.
  ## Empty when git is unavailable — the consumer fails closed on an empty
  ## identity rather than treating an unassertable subject as a match.
  let (output, exitCode) = try:
    execCmdEx("git -C " & shellQuote(root) & " rev-parse HEAD")
  except CatchableError:
    return ""
  if exitCode != 0:
    return ""
  result = output.strip()

proc parseAddedLineRanges(baseRef: string; filePath: string): seq[tuple[
    startLine, endLine: int]] {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Run git diff --unified=0 against baseRef for the given file and
  ## extract line ranges of added code.
  if baseRef.len == 0:
    return @[]
  let cmd = "git -C " & shellQuote(resolveRepoRoot(".")) & " diff --unified=0 --no-color " & shellQuote(baseRef) & " -- " &
      shellQuote(filePath)
  let (output, exitCode) = try:
    execCmdEx(cmd)
  except CatchableError:
    return @[]
  if exitCode != 0:
    return @[]
  if output.len == 0:
    return @[]
  var ranges: seq[tuple[startLine, endLine: int]] = @[]
  for line in output.splitLines():
    # Parse hunk header: @@ -oldLine,oldCount +newLine,newCount @@
    if line.len >= 4 and line[0] == '@' and line[1] == '@':
      # Extract +newLine,newCount part
      let plusIdx = line.find("+", 3)
      if plusIdx < 0:
        continue
      let commaIdx = line.find(',', plusIdx)
      let spaceAfter = line.find(' ', plusIdx)
      var newLine: int
      var newCount: int
      if commaIdx > 0 and (spaceAfter < 0 or commaIdx < spaceAfter):
        # format: +newLine,newCount
        let newLineStr = line[plusIdx + 1 .. commaIdx - 1]
        # find end of newCount
        var endPos = commaIdx + 1
        while endPos < line.len and line[endPos] in {'0'..'9'}:
          endPos += 1
        let newCountStr = line[commaIdx + 1 .. endPos - 1]
        let newLineRes = safeParseInt(newLineStr)
        let newCountRes = safeParseInt(newCountStr)
        if newLineRes.isErr or newCountRes.isErr:
          continue
        newLine = newLineRes.get
        newCount = newCountRes.get
      else:
        # format: +newLine (count = 1)
        let endPos = if spaceAfter > 0: spaceAfter - 1 else: line.high
        let newLineStr = line[plusIdx + 1 .. endPos]
        let newLineRes = safeParseInt(newLineStr)
        if newLineRes.isErr:
          continue
        newLine = newLineRes.get
        newCount = 1
      if newCount > 0:
        ranges.add((newLine, newLine + newCount - 1))
  result = ranges

func parseNimtryArgs(params: seq[string]): tuple[
    files: seq[string], fullTree, updateLock: bool, baseRef: string,
    listViolations, strictMode, updateBaseline, diffBaseline: bool] {.raises: [].} =
  if params.len == 0:
    result.fullTree = true
    return
  var i = 0
  while i < params.len:
    let p = params[i]
    # case-converted: p
    if p == "--full-tree":
      result.fullTree = true
    elif p == "--update-lock":
      result.updateLock = true
    elif p == "--strict":
      result.strictMode = true
    elif p == "--update-baseline":
      result.updateBaseline = true
    elif p == "--diff-baseline":
      result.diffBaseline = true
    elif p == "--base-ref":
      if i + 1 < params.len:
        inc i
        result.baseRef = params[i]
    else:
      if p == "--list":
        result.listViolations = true
      elif not p.startsWith("-"):
        result.files.add(p)
    inc i

proc writeLiveCountSidecar(repoRoot: string;
    violations: seq[ArchitectureViolationArtifact]; moduleCount: int) {.raises: [].} =
  let livePath = repoRoot / "data/nimtry_live_count.json"
  try:
    let liveCount = %*{"total_violations": violations.len,
                       "error_violations": violations.filterIt(it.severity == "error").len,
                       "warning_violations": violations.filterIt(it.severity == "warning").len,
                       "source_file_count": moduleCount,
                       "measured_head_sha": measuredHeadSha(repoRoot),
                       "generated_at": now().format("yyyy-MM-dd'T'HH:mm:ss'Z'")}
    discard writeFileSafe(livePath, liveCount.pretty()) # axiom:best-effort(live-count sidecar - informational, gating uses baseline cap)
  except CatchableError:
    discard  # axiom:best-effort(ioboundary catch)

proc logBaselineDiff(verdict: NimtryLedgerVerdict;
    byId: Table[string, NimtryIdentity]; baselineV3: ViolationBaseline) {.raises: [].} =
  try:
    logger.info("=== Baseline Diff ===")
    logger.info "New: " & $verdict.newIds.len
    logger.info "Worsened: " & $verdict.worseIds.len
    logger.info "Improved: " & $verdict.improvedIds.len
    logger.info "Resolved: " & $verdict.resolvedIds.len
    logger.info "Stable: " & $verdict.stableCount
    for id in verdict.newIds:
      if id in byId:
        let e = byId.getOrDefault(id)
        logger.info "  NEW: [" & e.severity & "] " & e.rule & " - " & e.detail
    for id in verdict.worseIds:
      if id in byId:
        let e = byId.getOrDefault(id)
        logger.info "  WORSE: " & e.family & " " & e.file & " " & e.subject &
          " observed=" & $e.measurement.observed & " anchored=" &
          $baselineV3.anchors.getOrDefault(id).measurement.observed
  except IOError: # axiom:best-effort(logging failure must not block gate result)
    discard

proc logNewIdentityFailure(verdict: NimtryLedgerVerdict;
    byId: Table[string, NimtryIdentity]) {.raises: [].} =
  try:
    logError("nimtry_cli", "[nimtry] FAIL: " & $verdict.newIds.len &
      " new identities not in baseline (identity ledger)")
    for id in verdict.newIds:
      if id in byId:
        let e = byId.getOrDefault(id)
        logError("nimtry_cli", "  [" & e.severity & "] " & e.rule & " - " & e.detail)
  except IOError: # axiom:best-effort(logging failure must not block gate result)
    discard

proc logWorseIdentityFailure(verdict: NimtryLedgerVerdict;
    byId: Table[string, NimtryIdentity]; baselineV3: ViolationBaseline) {.raises: [].} =
  try:
    logError("nimtry_cli", "[nimtry] FAIL: " & $verdict.worseIds.len &
      " identities worsened beyond anchored measurement")
    for id in verdict.worseIds:
      if id in byId:
        let e = byId.getOrDefault(id)
        let b = baselineV3.anchors.getOrDefault(id)
        logError("nimtry_cli", "  [worse] " & e.family & " " & e.file &
          " " & e.subject & " (" & e.measurement.metric & " observed " &
          $e.measurement.observed & " > anchored " & $b.measurement.observed & ")")
  except IOError: # axiom:best-effort(logging failure must not block gate result)
    discard

proc runNimtryInProcess*(args: seq[string]): NimtryResult {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## In-process entry point for nimtry scan.
  ## Takes explicit args instead of reading commandLineParams().
  ## All state is local — safe for in-process calls from the pipeline orchestrator.

  # ── Compiler Version Lock (Phase 5B) ─────────────────────────────────────
  let compilerLockPath = "data/nimtry_compiler_lock.json"
  if fileExists(compilerLockPath):
    let lockData = try: parseFile(compilerLockPath) except CatchableError: newJObject()
    let expected = lockData{"expected_version"}.getStr("")
    if expected.len > 0 and NimVersion != expected:
      try:
        logInfo("nimtry_cli", "⚠ [nimtry] Compiler version mismatch: expected " & expected &
                         ", got " & NimVersion & ". Results may be unreliable.")
      except IOError: # axiom:best-effort(logging failure must not block gate result)
        discard

  # ── Version / Canary ──
  for p in args:
    if p == "--version" or p == "-v":
      try:
        logger.info("nimtry 1.0.0")
      except IOError: # axiom:best-effort(logging failure must not block gate result)
        discard
      return NimtryResult(status: nsPass, message: "nimtry 1.0.0", exitCode: 0)

  let flags = parseNimtryArgs(args)
  let fullTree = flags.fullTree or flags.files.len == 0

  let repoRoot = resolveRepoRoot(".")
  let sourceFiles = collectSourceFiles(repoRoot, fullTree, flags.files)

  # policyHash: only files that affect nimtry analysis results.
  # architecture_debt.json is SRP-only (config.nims SRP block) — excluded to prevent
  # full cache invalidation when debt registry changes.
  let policyHash = nimtry_cache.computeMultiFileHash(@[repoRoot / "src/gate/architecture_policy.lock", repoRoot / "config.nims"])
  let binaryHash = nimtry_cache.computeFileHash(getAppFilename())

  var allModuleFacts: seq[ModuleFacts] = @[]
  var cacheHits = 0
  var cacheMisses = 0
  for path in sourceFiles:
    if not fileExists(path): continue

    let cached = loadCachedFacts(path, policyHash, binaryHash)
    if cached.isSome:
      var facts = cached.get
      if flags.baseRef.len > 0:
        facts.addedLineRanges = parseAddedLineRanges(flags.baseRef, path)
      allModuleFacts.add(facts)
      cacheHits += 1
      continue

    let source = try: readFileSafe(path) except CatchableError: continue
    var facts = extractModuleFactsV4(path, source)
    if flags.baseRef.len > 0:
      facts.addedLineRanges = parseAddedLineRanges(flags.baseRef, path)
    allModuleFacts.add(facts)
    saveCachedFacts(path, facts, policyHash, binaryHash)
    cacheMisses += 1

  # Zero-yield guard (#474): an empty collection is not a clean tree. Absent
  # evidence is already fatal one level up (DEBT#563); empty evidence must not
  # be able to write `total_violations: 0`, and must not be able to derive an
  # empty policy lock or baseline from a scan that read nothing.
  if sourceFiles.len == 0 or allModuleFacts.len == 0:
    try:
      logError("nimtry_cli", "[nimtry] FAILED - zero-yield scan: " &
        $sourceFiles.len & " source files collected, " & $allModuleFacts.len &
        " module facts extracted. An empty scan is not a clean tree (#474)")
    except IOError: # axiom:best-effort(logging failure must not block gate result)
      discard
    return NimtryResult(status: nsFail, message: "zero-yield scan", exitCode: 1)

  if flags.updateLock:
    ## Ground Truth mode: skip policy validation, derive directly from codebase
    let lockContent = generatePolicyLock(allModuleFacts, loadArchitecturePolicy(repoRoot / architecturePolicyPath).policy)
    if not writeFileSafe(repoRoot / "src/gate/architecture_policy.lock", lockContent):
      try:
        logError("nimtry_cli", "[nimtry] FAILED — could not write lock file")
      except IOError: # axiom:best-effort(logging failure must not block gate result)
        discard
      return NimtryResult(status: nsFail, message: "lock update failed", exitCode: 1)
    logger.info("[nimtry] LOCK UPDATED — Ground Truth written to architecture_policy.lock")
    return NimtryResult(status: nsPass, message: "lock updated", exitCode: 0)

  let parsedPolicy = loadArchitecturePolicy(repoRoot / architecturePolicyPath)
  if not parsedPolicy.ok:
    try:
      logError("nimtry_cli", "[nimtry] FAILED — policy invalid: " &
          parsedPolicy.diagnostics.join("; "))
    except IOError:
      discard
    return NimtryResult(status: nsFail, message: "policy invalid", exitCode: 1)
  let policy = parsedPolicy.policy

  let allViolations = runAllQueries(allModuleFacts, policy)
  let violations = allViolations.filterIt(not isRetiredOracleQueryRule(it.rule))

  # Live-count sidecar: current measured violations, consumed by
  # debt_integrity_gate.nim for the "Active Violations" metric. This is the
  # authoritative runtime number — the baseline total is the Historical Cap.
  #
  # PAYLOAD CONTRACT (6 keys, #474 Gap 2). The counts alone could be produced by
  # any commit on any machine; these two add the subject and the extent, which is
  # what makes the reduction ratchet an assertion instead of an assumption:
  #   * source_file_count — modules actually measured, not files requested. The
  #     consumer rejects a non-positive extent; a zero-yield scan is not "clean".
  #   * measured_head_sha — the commit this measurement ran in. Empty when git is
  #     unavailable; the consumer fails closed on empty.
  # Scope of the claim, stated so it is not overread: this binds the sidecar to a
  # COMMIT, not to a clean working tree. Under CI both sides are the same
  # checkout by construction, so the check is conservatively redundant there; its
  # non-vacuous value is the local stale-sidecar path and the negative tests.
  writeLiveCountSidecar(repoRoot, violations, allModuleFacts.len)

  if flags.listViolations:
    try:
      for v in violations:
        let sev = v.severity.toUpperAscii()
        logInfo("nimtry_cli", "  [" & sev & "] " & v.rule & ": " & v.detail)
    except IOError:
      discard

  # Identity Ledger + Measurement Ledger protocol (v3).
  let baselinePath = repoRoot / "data/nimtry_baseline.json"

  # Update baseline: freeze current violations as new baseline
  if flags.updateBaseline:
    saveBaselineV3(baselinePath, violations, allModuleFacts.len, measuredHeadSha(repoRoot))
    try:
      logger.info("[nimtry] Baseline v3 updated: " & $violations.len & " violations.")
    except IOError:
      discard
    return NimtryResult(status: nsPass, message: "baseline updated", exitCode: 0)

  # Identity Ledger + Measurement Ledger protocol (v3).
  # Identity stability is independent of measurement values; measurement
  # worsening and new identities are both regressions.
  let baselineV3 = loadBaselineV3(baselinePath)
  if not baselineV3.valid:
    try:
      logError("nimtry_cli", "[nimtry] UNMEASURED - baseline unavailable or not schema " &
        NimtryLedgerSchema & " (" & baselinePath & "); refusing to report a clean tree")
    except IOError: # axiom:best-effort(logging failure must not block gate result)
      discard
    return NimtryResult(status: nsFail, message: "baseline unavailable (UNMEASURED)", exitCode: 1)

  let currentLedger = buildNimtryLedger(violations)
  let verdict = judgeNimtryLedger(baselineV3, currentLedger)

  var byId = initTable[string, NimtryIdentity]()
  for e in currentLedger:
    byId[e.id] = e

  if flags.diffBaseline:
    logBaselineDiff(verdict, byId, baselineV3)
    return NimtryResult(status: nsPass, message: "diff shown", exitCode: 0)

  if verdict.newIds.len > 0:
    logNewIdentityFailure(verdict, byId)
    return NimtryResult(status: nsFail, message: "new violations", exitCode: 1)

  if verdict.worseIds.len > 0:
    logWorseIdentityFailure(verdict, byId, baselineV3)
    return NimtryResult(status: nsFail, message: "measurement regression", exitCode: 1)

  let total = violations.len
  let errorCount = violations.filterIt(it.severity == "error").len
  let warningCount = total - errorCount
  if total > 0:
    let improved = if verdict.improvedIds.len > 0: ", " & $verdict.improvedIds.len & " improved" else: ""
    let resolved = if verdict.resolvedIds.len > 0: ", " & $verdict.resolvedIds.len & " resolved" else: ""
    try:
      logError("nimtry_cli", "[nimtry] PASS - " & $total & " violations (debt anchored)" &
        " (identities: " & $currentLedger.len & ", errors: " & $errorCount &
        ", warnings: " & $warningCount & improved & resolved & ")" &
        " (cache: " & $cacheHits & " hits, " & $cacheMisses & " misses)")
    except IOError: # axiom:best-effort(logging failure must not block gate result)
      discard
  else:
    try:
      logger.info "[nimtry] PASSED - no violations. (cache: " & $cacheHits &
          " hits, " & $cacheMisses & " misses)"
    except IOError: # axiom:best-effort(logging failure must not block gate result)
      discard
  return NimtryResult(status: nsPass, message: "pass", exitCode: 0)

proc runNimtry*(): NimtryResult {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## CLI entry point. Delegates to runNimtryInProcess with command-line args.
  ## Kept for backward compatibility with nimtry_gate.nim and standalone usage.
  runNimtryInProcess(commandLineParams())

proc main*() {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Thin wrapper for backward compatibility. Delegates to runNimtry().
  let res = runNimtry()
  quit(res.exitCode)
