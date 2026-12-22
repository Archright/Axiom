import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [CatchableError].}

import core/crypto/hash_kernel
import core/gate/file_hash_cache  # mtime-based per-file hash cache
import core/json/json_utils
import core/json/std_redirect
import core/parsers/safe_parsers
import core/trusted/axiom_pragmas_lite
import core/types/gate_types  # FailureCategory for type-safe cache policy
export gate_types.GateMemoBaseDir, gate_types.CasAddress
export gate_types.receiptConfirmsPass, gate_types.casSubdir, gate_types.casFilename
export gate_types.casPath, gate_types.isValid
export gate_types.HashDiffReport, gate_types.HashComponents
export gate_types.compareCompositeComponents
export gate_types.MemoOutcome, gate_types.MemoFinding
export gate_types.GateMemoEntry, gate_types.MemoIndex
export gate_types.classifyMemoOutcome, gate_types.classifyStructuredMemoOutcome
export gate_types.renderMemoFindings
export file_hash_cache.initFileHashCache, file_hash_cache.flushFileHashCache
export file_hash_cache.computeMerkleRoot, file_hash_cache.computeCodeHash
export file_hash_cache.computeEnvVarHash, file_hash_cache.computeToolchainSalt
export file_hash_cache.computeBuildEnvHash, file_hash_cache.computeCompositeLockHash
export file_hash_cache.auditHashCompleteness, file_hash_cache.computeMerkleRootFromPaths
import core/types/results
import core/utils/io_utils
import std/algorithm
import std/options
import std/os
import std/osproc
import std/posix
import std/sets
import std/strutils
import std/tables
import std/times
import core/interfaces/logging_hub
# axiomIoBoundary

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func computeCasAddress*(content: string): CasAddress {.inline, axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Compute SHA-256 of content and return as CasAddress.
  CasAddress(hash_kernel.sha256Hex(content))
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func memoPath*(gateId: string; epoch: int): string {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  GateMemoBaseDir / "epoch_" & $epoch & "/" & gateId & ".json"
var cachedEpoch {.threadvar.}: int
var epochInitialized {.threadvar.}: bool
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc currentCacheEpoch*(): int {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Returns current cache epoch. Reads .epoch file once, caches in memory.
  if not epochInitialized:
    let epochPath = GateMemoBaseDir / ".epoch"
    if fileExists(epochPath):
      let parsed = safeParseInt(readFile(epochPath).strip())
      cachedEpoch = if parsed.isOk: parsed.get() else: 0
    else:
      cachedEpoch = 0
    epochInitialized = true
  cachedEpoch

# ============================================================================ {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
# Legacy Location Migration (DEBT#237)
# =============================================================================
# One-time migration: move gate memo from logs/.gate_memo/ to .axiom/cache/gate_memo/.
# This eliminates the split-brain between binary CAS (.axiom/cache/) and memo cache.
var legacyMigrationDone {.threadvar.}: bool
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc migrateFromLegacyLocation*() {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## One-time migration: move gate memo from logs/.gate_memo/ to .axiom/cache/gate_memo/.
  ## Fixes DEBT#237: split-brain between CAS and memo cache locations.
  ## When CAS (.axiom/cache/) is cleared, gate memo is now also cleared.
  if legacyMigrationDone:
    return
  legacyMigrationDone = true
  let legacyDir = "logs/.gate_memo"
  if not dirExists(legacyDir):
    return
  discard existsOrCreateDirOpt(GateMemoBaseDir)
  try:
    for kind, path in walkDir(legacyDir):
      let name = path.extractFilename()
      if name == ".migration_lock":
        continue  # Skip lock files
      let dest = GateMemoBaseDir / name
      case kind
      of pcFile, pcLinkToFile:
        if not fileExists(dest):
          copyFile(path, dest)
      of pcDir, pcLinkToDir:
        discard existsOrCreateDirOpt(dest)
  except IOError, OSError:
    discard  # Best-effort migration; legacy dir will be cleaned up on next run.

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc advanceCacheEpoch*(): int {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Atomically advance the cache epoch. Returns the new epoch value.
  migrateFromLegacyLocation()
  let old = currentCacheEpoch()
  let newEpoch = old + 1
  let epochPath = GateMemoBaseDir / ".epoch"
  ## intentional-discard: epoch cache is recomputed on restart; write is best-effort
  discard writeFileOpt(epochPath, $newEpoch & "\n")
  cachedEpoch = newEpoch
  epochInitialized = true
  newEpoch

const MigrationLockStaleSec* = 60
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc isLockStale*(lockPath: string): bool {.tags: [ReadIOEffect, TimeEffect], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Check if a migration lock file is stale (old process or timed out).
  try:
    let content = readFile(lockPath).strip()
    let parts = content.split('|')
    if parts.len < 2: return true
    let lockPid = safeParseInt(parts[0])
    let lockTime = safeParseInt(parts[1])
    if lockPid.isErr or lockTime.isErr: return true
    let now = getTime().toUnix()
    if now - lockTime.get() > MigrationLockStaleSec: return true
    # Check process alive (POSIX kill(pid, 0))
    try:
      let ret = kill(Pid(lockPid.get()), 0)
      if ret != 0: return true
    except OSError:
      return true
    return false
  except CatchableError:
    return true
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc acquireMigrationLock*(): bool {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, ReadIOEffect, RootEffect, TimeEffect].} =
  ## Acquire migration lock. Returns true if lock acquired.
  let lockDir = GateMemoBaseDir
  discard existsOrCreateDirOpt(lockDir)
  let lockPath = lockDir / ".migration_lock"
  if fileExists(lockPath):
    if not isLockStale(lockPath):
      return false
  let lockContent = $getCurrentProcessId() & "|" & $getTime().toUnix()
  ## intentional-discard: lock file write is idempotent; conflicts resolved by PID comparison
  discard writeFileOpt(lockPath, lockContent & "\n")
  true
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc releaseMigrationLock*() {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Release migration lock.
  let lockPath = GateMemoBaseDir / ".migration_lock"
  if fileExists(lockPath):
    try:
      removeFile(lockPath)
    except CatchableError:
      discard  # axiom:best-effort(ioboundary catch)
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc migrateFromFlat*() {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, ReadIOEffect, RootEffect, TimeEffect].} =
  ## Migrate existing flat memo files into epoch_0 directory.
  ## Uses stale-aware lock to prevent concurrent migrations.
  if not acquireMigrationLock():
    return
  try:
    let memoDir = GateMemoBaseDir
    let epochDir = memoDir / "epoch_0"
    discard existsOrCreateDirOpt(epochDir)
    for kind, path in walkDir(memoDir):
      if kind == pcFile:
        let name = path.extractFilename()
        if name.endsWith(".json") and not name.startsWith("."):
          let dest = epochDir / name
          if not fileExists(dest):
            copyFile(path, dest)
    # Create .epoch file if not present (do NOT touch module cache here;
    # currentCacheEpoch() must read the file fresh on first use).
    let epochPath = memoDir / ".epoch"
    if not fileExists(epochPath):
      ## intentional-discard: zero epoch is a sentinel; write is best-effort
      discard writeFileOpt(epochPath, "0\n")
  finally:
    releaseMigrationLock()

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc garbageCollectOldEpochs*(maxRetained: int = 3) {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Remove epoch directories older than maxRetained from current epoch.
  ##
  ## Epoch contract (docs/spec/cache_policy.md): epoch dirs exist only as
  ## "epoch_" & $int at the current epoch, and the counter advances explicitly
  ## by +1 (advanceCacheEpoch). Consequences enforced here:
  ## - a non-numeric suffix cannot come from the memo layer -> foreign
  ##   garbage, reclaimed (observed: test wrote cast[int](epochTime())
  ##   bit-pattern epochs; see docs/spec/nim_2_2_10_stdlib_quirks.md);
  ## - a numeric epoch above `current` is foreign or the documented
  ##   manual-rollback state -> detected + logged, never removed (removal
  ##   could also race a concurrent process's legitimate epoch advance).
  let current = currentCacheEpoch()
  let memoDir = GateMemoBaseDir
  for kind, path in walkDir(memoDir):
    if kind == pcDir:
      let name = path.extractFilename()
      if name.startsWith("epoch_"):
        let epochNum = safeParseInt(name[6..^1])
        if epochNum.isErr:
          try:
            removeDir(path)
            logError("[gate_memo] GC: reclaimed non-numeric epoch dir " & name)
          except CatchableError:
            logError("[gate_memo] GC: failed to remove " & name)
        elif current - epochNum.get() >= maxRetained:
          try:
            removeDir(path)
            logInfo("[gate_memo] GC: removed " & name)
          except CatchableError:
            logError("[gate_memo] GC: failed to remove " & name)
        elif epochNum.get() > current:
          logError("[gate_memo] GC: epoch dir " & name & " is above current epoch " &
                   $current & " — foreign or manual-rollback state; kept, not removed")

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func parseFindingsFromOutput*(output: string): seq[MemoFinding] {.raises: [].} =
  ## Extract structured finding coordinates from gate output at memo-write
  ## time (DEBT#471). Recognizes coordinate lines of the shape
  ##   <path>:<line>[:<col>] [separator] [detail]
  ## where path looks like a file ('/' or '.' present). Prose headers, FAIL
  ## banners, and lines without a coordinate anchor are ignored — the parser
  ## is deliberately conservative: a finding must be locatable.
  result = @[]
  for raw in output.splitLines():
    let line = raw.strip()
    if line.len == 0:
      continue
    # Locate the coordinate anchor: first ':' that is followed by digits.
    var colonIdx = -1
    for i in 0 ..< line.len:
      if line[i] == ':' and i + 1 < line.len and line[i + 1] in {'0'..'9'}:
        colonIdx = i
        break
    if colonIdx <= 0:
      continue
    let file = line[0 ..< colonIdx]
    if file.len == 0 or ('/' notin file and '.' notin file):
      continue
    var rest = line[colonIdx + 1 ..^ 1]
    # Line number: leading digits.
    var numEnd = 0
    while numEnd < rest.len and rest[numEnd] in {'0'..'9'}:
      inc numEnd
    if numEnd == 0:
      continue
    var lineNo = 0
    for k in 0 ..< numEnd:
      lineNo = lineNo * 10 + (rest[k].ord - '0'.ord)
    rest = rest[numEnd ..^ 1]
    # Optional :<col> — skipped, not part of the finding shape.
    if rest.startsWith(":"):
      var colEnd = 1
      while colEnd < rest.len and rest[colEnd] in {'0'..'9'}:
        inc colEnd
      if colEnd > 1:
        rest = rest[colEnd ..^ 1]
    # Single separator between coordinates and detail (" — ", " - ", ": ", " | ").
    var detail = rest.strip()
    for sep in ["—", "-", ":", "|"]:
      if detail.len > sep.len and detail.startsWith(sep):
        detail = detail[sep.len ..^ 1].strip()
        break
    if lineNo <= 0:
      continue
    result.add((file, lineNo, detail))
    if result.len >= 64:
      return

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc loadLegacyGateMemo*(gateId: string; epoch: int): Option[GateMemoEntry] =
  ## Legacy lookup: flat file at epochDir/gateId.json. Used for migration fallback.
  ## Phase B: Pure content-addressed caching — no time-based expiry.
  ## Cache invalidation is driven solely by compositeLockHash change.
  ## Legacy entries carry no findings (pre-DEBT#471 layout): they are read
  ## under the prose-evidence rule (classifyMemoOutcome) and surface with an
  ## empty findings sequence.
  let path = memoPath(gateId, epoch)
  if not fileExists(path):
    return none(GateMemoEntry)
  try:
    let readRes = readFileOpt(path)
    if readRes.isErr: return
    let j = parseJsonOpt(readRes.get).get(newJObject())
    let hash = j["compositeLockHash"].getStr()
    let res = j["result"].getBool()
    let ts = j["timestamp"].getBiggestInt().int64
    # Parse failure category (backward compat: missing field → fcTransient)
    let category = parseEnum(j{"failureCategory"}.getStr("fcTransient"), fcTransient)
    let reason = j{"failureReason"}.getStr("")
    if classifyMemoOutcome(res, category, reason) == moNotEvaluated:
      return none(GateMemoEntry)
    var entry: GateMemoEntry
    entry.compositeLockHash = hash
    entry.result = res
    entry.timestamp = ts
    entry.failureCategory = category
    entry.failureReason = reason
    entry.findings = @[]
    return some(entry)
  except CatchableError:
    return none(GateMemoEntry)

# ---------------------------------------------------------------------------
# Internal: parse GateMemoEntry from JSON content (shared by CAS and legacy)
# ---------------------------------------------------------------------------
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func parseMemoEntry(j: JsonNode): Option[GateMemoEntry] {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Parse a memo entry from JSON. Pure content-addressed: no time-based expiry.
  ## Cache validity is determined solely by compositeLockHash match in the caller.
  ## Only outcomes on the verdict axis are reusable; moNotEvaluated (an
  ## unclassifiable or unevidenced failure — e.g. the gate tool itself failed)
  ## is dropped here, so a memo persisted by any producer, in any past layout,
  ## can never re-enter the index as a verdict.
  ## Entries carrying a findings array (DEBT#471 structured layout) are judged
  ## by classifyStructuredMemoOutcome — coordinates count as evidence; legacy
  ## layouts keep the prose-evidence rule (classifyMemoOutcome).
  let hash = j["compositeLockHash"].getStr()
  let res = j["result"].getBool()
  let ts = j["timestamp"].getBiggestInt().int64
  let category = parseEnum(j{"failureCategory"}.getStr("fcTransient"), fcTransient)
  let reason = j{"failureReason"}.getStr("")
  var findings: seq[MemoFinding] = @[]
  var hasFindings = false
  let findingsNode = j{"findings"}  # {} returns nil when the key is absent
  if findingsNode != nil and findingsNode.kind == JArray:
    hasFindings = true
    for f in findingsNode:
      findings.add((f{"file"}.getStr(""), f{"line"}.getInt(0), f{"detail"}.getStr("")))
  let outcome = if hasFindings:
    classifyStructuredMemoOutcome(res, category, reason, findings)
  else:
    classifyMemoOutcome(res, category, reason)
  if outcome == moNotEvaluated:
    return none(GateMemoEntry)
  # Named-variable construction: Nim 2.2.10 liftdestructors asserts on
  # anonymous tuple literals carrying a seq into Option[...].
  var entry: GateMemoEntry
  entry.compositeLockHash = hash
  entry.result = res
  entry.timestamp = ts
  entry.failureCategory = category
  entry.failureReason = reason
  entry.findings = findings
  some(entry)

# ---------------------------------------------------------------------------
# O(1) MemoIndex lookup
# ---------------------------------------------------------------------------
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc loadMemoIndex*(epochDir: string): MemoIndex {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Load all CAS entries into an O(1) lookup table.
  ## Called once at pipeline start.
  result.entries = initTable[string, GateMemoEntry]()
  if not dirExists(epochDir): return
  for subdir in walkDir(epochDir):
    if subdir.kind != pcDir: continue
    for file in walkDir(subdir.path):
      if file.kind != pcFile: continue
      try:
        let readRes = readFileOpt(file.path)
        if readRes.isErr: continue
        let content = readRes.get
        let nodeOpt = parseJsonOpt(content)
        if nodeOpt.isNone: continue
        let entry = parseMemoEntry(nodeOpt.get())
        if entry.isSome:
          let gateId = nodeOpt.get(){"gateId"}.getStr("")
          if gateId.len > 0:
            # Multi-entry index: key = (gateId, compositeLockHash) so that
            # SEVERAL distinct cache keys for the same gateId coexist in one
            # epoch (e.g. experiment replays with different canonical
            # VerificationIdentity digests). Previously the last-walked file
            # silently overwrote earlier entries (single entry per gateId).
            # Separator \x1f cannot appear in gateIds or sha256-hex lockHashes.
            let compoundKey = gateId & "\x1f" & entry.get().compositeLockHash
            result.entries[compoundKey] = entry.get()
      except CatchableError:
        continue

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func lookupMemo*(index: MemoIndex; gateId, compositeLockHash: string): Option[GateMemoEntry] {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## O(1) lookup by (gateId, compositeLockHash) compound key.
  ## Multi-entry: each distinct (gateId, lockHash) pair is independently
  ## addressable within one epoch (no last-walk-wins collapse).
  let compoundKey = gateId & "\x1f" & compositeLockHash
  if compoundKey in index.entries: some(index.entries[compoundKey])
  else: none(GateMemoEntry)

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc pruneStaleEntries*(epochDir: string; activeGateIds: HashSet[string]) {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Remove CAS entries not in the active set.
  if not dirExists(epochDir): return
  for subdir in walkDir(epochDir):
    if subdir.kind != pcDir: continue
    for file in walkDir(subdir.path):
      if file.kind != pcFile: continue
      try:
        let readRes = readFileOpt(file.path)
        if readRes.isErr:
          removeFile(file.path)
          continue
        let content = readRes.get
        let nodeOpt = parseJsonOpt(content)
        if nodeOpt.isNone:
          removeFile(file.path)
          continue
        let gateId = nodeOpt.get(){"gateId"}.getStr("")
        if gateId.len > 0 and gateId notin activeGateIds:
          removeFile(file.path)
      except CatchableError:
        try:
          removeFile(file.path)
        except CatchableError:
          discard  # axiom:best-effort(ioboundary catch)

# ---------------------------------------------------------------------------
# CAS-aware loadGateMemo
# ---------------------------------------------------------------------------
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc loadGateMemo*(gateId, compositeLockHash: string; epoch: int): Option[GateMemoEntry] =
  ## CAS-aware lookup: scan epoch directory for content-addressed entries.
  ## Verifies SHA-256(content) == filename (CAS integrity) and gateId match.
  ## Falls back to legacy flat-file path for migration.
  let epochDir = GateMemoBaseDir / "epoch_" & $epoch
  if dirExists(epochDir):
    for kind, subdir in walkDir(epochDir):
      if kind != pcDir: continue
      let dirName = subdir.extractFilename()
      if dirName.len != 2: continue  # CAS subdirectories are exactly 2 hex chars
      for fileKind, filePath in walkDir(subdir):
        if fileKind != pcFile: continue
        try:
          let readRes = readFileOpt(filePath)
          if readRes.isErr: continue
          let content = readRes.get
          # CAS integrity: SHA-256(content) must match the directory + filename
          let expectedAddr = computeCasAddress(content)
          if dirName != expectedAddr.casSubdir():
            continue
          if filePath.extractFilename() != expectedAddr.casFilename():
            continue
          let j = parseJsonOpt(content).get(newJObject())
          # Verify gateId and compositeLockHash match
          if j{"gateId"}.getStr() != gateId:
            continue
          if j{"compositeLockHash"}.getStr() != compositeLockHash:
            continue
          return parseMemoEntry(j)
        except CatchableError:
          continue
  # Fallback: legacy flat-file lookup
  loadLegacyGateMemo(gateId, epoch)
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc saveGateMemo*(gateId, compositeLockHash: string; result: bool; epoch: int;
                   failureCategory: FailureCategory = fcTransient;
                   failureReason: string = "";
                   findings: seq[MemoFinding] = @[]) {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## Save gate memo using True CAS addressing.
  ## The filename IS the SHA-256 hash of the file content.
  ## Directory layout: epoch_<N>/<hash[:2]>/<hash[2:]>
  ## Phase B: Pure content-addressed caching — expiresAt is written for backward
  ## compat but is NOT used for cache policy. Invalidation is purely via
  ## compositeLockHash change (input files, gate binary, build env).
  ##
  ## Only outcomes on the verdict axis are durable. A moNotEvaluated outcome is
  ## not written at all: persisting it would durably assert "this gate FAILED"
  ## for a run that never evaluated the gate (compile/tool failure, crash, or an
  ## exit code that carries no failure evidence). Re-running is the only sound
  ## answer, and a gate that produced no evidence has no verdict to preserve.
  ## DEBT#471 value closure: a FAIL entry carries structured finding
  ## coordinates; failureReason prose is auxiliary at most (the gate's own
  ## summary field), never quoted stdout. Structured entries are judged by
  ## classifyStructuredMemoOutcome — coordinates are evidence.
  let outcome = if findings.len > 0:
    classifyStructuredMemoOutcome(result, failureCategory, failureReason, findings)
  else:
    classifyMemoOutcome(result, failureCategory, failureReason)
  if outcome == moNotEvaluated:
    return
  let epochDir = GateMemoBaseDir / "epoch_" & $epoch
  discard existsOrCreateDirOpt(epochDir)
  let now = getTime().toUnix()
  var j = %*{
    "gateId": gateId,
    "compositeLockHash": compositeLockHash,
    "result": result,
    "timestamp": now,
    "epoch": epoch
  }
  # Phase B: Pure content-addressed caching policy.
  # Reached only for verdict-axis outcomes (see the outcome guard above),
  # so every FAIL recorded here uses compositeLockHash as its sole invalidation
  # mechanism. expiresAt is still written for backward compatibility with older
  # cache readers but is NOT checked during cache lookup.
  if not result:
    j["expiresAt"] = %*(0)
    j["failureCategory"] = %*($failureCategory)
    j["failureReason"] = %*(failureReason)
    if findings.len > 0:
      var findingsArr = newJArray()
      for f in findings:
        findingsArr.add(%*{"file": f.file, "line": f.line, "detail": f.detail})
      j["findings"] = findingsArr
  else:
    j["expiresAt"] = %*(0)
  let jsonContent = $j & "\n"
  let casAddr = computeCasAddress(jsonContent)
  let casFilePath = casPath(epochDir, casAddr)
  discard existsOrCreateDirOpt(casFilePath.parentDir())
  ## intentional-discard: CAS entry is content-addressed and re-derivable; write is best-effort
  discard writeFileOpt(casFilePath, jsonContent)

{.pop.}
