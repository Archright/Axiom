## executor.nim — Gate execution, parallel dispatch for orchestrator hook.
## (domain: executor)

import core/trusted/layer_declaration
axiomLayer "gate"
{.experimental: "codeReordering".}

import core/axiom_pragmas
import core/types/results  # for isErr
import gate/orchestrator_types
import gate/orchestrator/hook/context
import gate/orchestrator/hook/memo
import gate/orchestrator/hook/analyzer
import gate/orchestrator_pure  # for classifyFailure
import core/trusted/env_access
import core/parsers/safe_parsers
import gate/gate_contract  # for GateConfig, PushRef
import gate/gate_utils
import gate/utils/gate_run_logger  # for TelemetryBuffer, logGate
import gate/utils/inprocess_dispatch  # for dispatchGateInProcess, tryDispatchInProcess
import gate/utils/gate_safety_macro  # for InProcessGateContext
import gate/utils/real_git  # for findRealGit
import core/gate/gate_cas  # for resolveCasBinaryPath
import infrastructure/logging_facade  # for logInfo, logError, logWarn
import core/gate/merkle_vfs  # for MerkleVfs
import gate/daemon/salsa_memo  # for SalsaMemoDb
import gate/daemon/gate_daemon_client  # for isDaemonRunning, startDaemon
import gate/daemon/symbol_cas
import gate/config_loader  # axiom:gate-config — Phase 3-C runtime config
import gate/types
import core/crypto/hash_kernel  # for sha256Hex
import core/gate/git_snapshot
import core/gate/hash_types
import core/gate/state_ledger
import core/gate/gate_memo  # for garbageCollectOldEpochs, computeBuildEnvHash
import core/gate/file_hash_cache
import core/gate/vfs_hasher  # for hashFiles, discoverFiles, diffAgainstCache, buildVfsFromCache
import gate/attestation
import gate/gate_dag
import core/topology/import_graph  # for buildImportGraph
import infrastructure/cas_index  # for CasEntry, persistCas
import core/trusted/bypass_verify  # for isEmergencyBypass
import malebolgia  # for createMaster
import infrastructure/vfs_intern
import std/[algorithm, cpuinfo, json, monotimes, options, os, osproc, posix, sequtils, sets, streams, strformat, strutils, tables, times]

# ---------------------------------------------------------------------------
# Command execution helpers
# ---------------------------------------------------------------------------
proc execCmdExWithBond*(cmd: string): tuple[output: string, exitCode: int] {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let prev = getAxiomEnv(evGateBond)
  putEnv("AXIOM_GATE_BOND", "1")
  var p = startProcess("/bin/sh", args = @["-c", cmd], options = {poStdErrToStdOut, poUsePath})
  var outp = outputStream(p)
  close inputStream(p)
  result.output = ""
  var line = ""
  while true:
    if outp.readLine(line):
      result.output.add(line)
      result.output.add("\n")
    else:
      result.exitCode = peekExitCode(p)
      if result.exitCode != -1:
        break
  close(p)
  if prev.len == 0:
    delEnv("AXIOM_GATE_BOND")
  else:
    putEnv("AXIOM_GATE_BOND", prev)

proc wrapWithCgroupsIfAvailable*(cmd: string): string {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  # Low-overhead mode: skip cgroup wrapping entirely
  if getAxiomEnv(evLowOverhead) == "1":
    return cmd
  let systemdRun = findExe("systemd-run")
  if systemdRun.len == 0:
    return cmd
  result = systemdRun &
    " --user --scope --slice=axiom-gate" &
    " --property=CPUQuota=50%" &
    " --property=IOWeight=10" &
    " --property=MemoryHigh=6G" &
    " --property=MemoryMax=8G" &
    " --property=RuntimeMaxSec=300s" &
    " --quiet --collect" &
    " -- " & cmd

# ---------------------------------------------------------------------------
# Single gate execution
# ---------------------------------------------------------------------------
proc runSingleGateImpl*(gate: GateConfig; repoRoot: string;
                       changedFiles: seq[string]; stage: GateStage;
                       mode: GateRunMode; maxJobs: int;
                       effectiveTimeoutMs: int; updateBaseline: bool = false): GateResult {.gcsafe, raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let start = getTime()

  if gate.layer == glMeta and
     (gate.entry.contains("gate_hook") or gate.entry.contains("pre-commit")):
    logError("", "[gate-hook] BLOCKED: Meta gate " & gate.id &
                     " references orchestrator entry point: " & gate.entry)
    stderr.flushFile()
    return GateResult(
      ok: false, name: gate.name,
      stdout: "", stderr: "Meta gate references orchestrator entry point: " & gate.entry,
      duration: initDuration())

  var entry = gate.entry
  if entry.len == 0:
    return GateResult(
      ok: false, name: gate.name,
      stdout: "Gate entry is empty: " & gate.id,
      stderr: "", duration: initDuration())

  # DEBT#471: in-process dispatch first. registerGate-only runners (e.g.
  # trust-commit-scope) have no standalone main — their AOT CAS binary is an
  # empty shell that exits 0, so the subprocess path below cannot enforce
  # them. Allowlisted light gates execute their real judgment here; every
  # other gate falls through unchanged (allowlist miss → dispatched=false).
  let inProcCtx = InProcessGateContext(
    repoRoot: repoRoot,
    stagedFiles: changedFiles,
    gateId: gate.id,
    epoch: 0,
    subtreeRoot: "",
    stage: ord(stage),
    maxJobs: maxJobs,
    passFilenames: gate.passFilenames,
    effectiveTimeoutMs: effectiveTimeoutMs)
  # cast(gcsafe): the in-process registry is written once at init and only
  # read afterwards (inprocess_dispatch.nim contract) — reads are safe from
  # malebolgia worker threads that reach runSingleGateImpl.
  let inProcDispatch = block:
    {.cast(gcsafe).}:
      tryDispatchInProcess(gate, inProcCtx)
  if inProcDispatch.dispatched:
    return inProcDispatch.gateResult

  let srcPath = context.resolveGateSourcePath(entry)
  var execPath = entry

  # If entry is an already-existing prebuilt binary (bin/ etc.), run it as-is - bypass JIT.
  # The source-first policy, on a CAS miss, tries to JIT-compile broken runner sources (lost .nim body)
  # and fails, so trust the prebuilt entry when one exists (2026-07 timeout fix).
  let entryAbs = if entry.isAbsolute: entry else: repoRoot / entry
  let hasPrebuiltEntry = fileExists(entryAbs) and fpUserExec in getFilePermissions(entryAbs)

  if hasPrebuiltEntry:
    execPath = entryAbs
  elif srcPath.len > 0:
    let casBinPath = gate_cas.resolveCasBinaryPath(gate.id, srcPath, repoRoot)
    if casBinPath.len > 0:
      execPath = casBinPath
    else:
      let nimcacheDir = repoRoot / ".axiom" / "cache" / "nimcache" / gate.id
      # AOT enforcement: hook/CI stages (pre-commit/pre-push/ci) MUST fail-fast
      # on CAS miss instead of JIT-compiling; only manual CLI mode may JIT.
      # Interpreted-mode gates are excluded from the AOT precompile contract
      # (precompile_gates skips them: "no AOT"), so they must JIT-compile at
      # every stage or CI can never run them (CAS MISS fail-fast).
      let allowJit = (stage == gsManual) or gate.executionMode == "interpreted"
      let compiledPath = gate_cas.compileGateToCas(
        gate.id, entry, srcPath, nimcacheDir, repoRoot, allowJit = allowJit)
      if compiledPath.len == 0:
        return GateResult(
          ok: false, name: gate.name,
          stdout: "CAS compile failed for " & gate.id,
          stderr: "", duration: getTime() - start)
      execPath = compiledPath
  elif not fileExists(entry):
    return GateResult(
      ok: false, name: gate.name,
      stdout: "Gate entry not found and no source: " & entry,
      stderr: "", duration: initDuration())

  # Quote only execPath - wrapping the whole cmd including args with quoteShell
  # attempts exec with a single filename "binary --stdin-files" and fails immediately
  # (910cfafca regression, 2026-07 fix).
  var cmd = quoteShell(execPath)
  for arg in gate.argsTemplate:
    if arg == "$repoRoot":
      cmd.add(" " & quoteShell(repoRoot))
    elif arg == "$mode":
      cmd.add(" " & $mode)
    elif arg == "$maxJobs":
      cmd.add(" " & $maxJobs)
    else:
      cmd.add(" " & quoteShell(arg))
  if stage == gsPreCommit and gate.id == "external-cli-smoke":
    cmd.add(" --skip-heavy")
  if gate.id == "integrity-workflow":
    cmd.add(" --allow-jit=" & $(stage == gsManual))
  # DEBT#493: passFilenames gates receive the changed-file list as positional
  # argv tokens that follow argsTemplate - the contract form that every passFilenames
  # gate binary actually parses (language_ban_gate: "orchestrator provides staged file paths as args",
  # import_encapsulation_gate usage "[files...]"). The previous literal '--stdin-files' token +
  # stdin write reached binaries that do not read stdin, scanned nonexistent paths, and
  # produced a vacuous PASS. If argv exceeds the limit, exec fails loudly with E2BIG
  # (nonzero exit -> gate FAIL) - deterministic fail-closed, no silent misdelivery.
  if gate.passFilenames and changedFiles.len > 0:
    for f in changedFiles:
      cmd.add(" " & quoteShell(f))

  if updateBaseline:
    cmd.add(" --update-baseline")

  var p = startProcess("/bin/sh", args = @["-c", "exec setsid " & cmd], workingDir = repoRoot,
                       options = {poStdErrToStdOut, poUsePath})
  close inputStream(p)
  let exitCode = p.waitForExit(timeout = effectiveTimeoutMs)
  if exitCode == -1:
    var timeoutOutput = ""
    try:
      timeoutOutput = p.outputStream.readAll()
    except CatchableError:
      discard  # axiom:best-effort(ioboundary catch)
    p.kill()
    p.close()
    logError("", &"  FAIL  {gate.name} ({gate.id}) (TIMEOUT: {effectiveTimeoutMs}ms exceeded)")
    return GateResult(
      ok: false, name: gate.name,
      stdout: timeoutOutput, stderr: "TIMEOUT: " & $effectiveTimeoutMs & "ms exceeded",
      duration: getTime() - start)

  let outp = outputStream(p)
  let output = outp.readAll()
  p.close()
  return GateResult(ok: exitCode == 0, name: gate.name,
                    stdout: output, stderr: "",
                    duration: getTime() - start)

# ---------------------------------------------------------------------------
# Gate dispatch (single gate)
# ---------------------------------------------------------------------------
proc dispatchGate*(gate: GateConfig; repoRootParam: string;
                  cf: seq[string]; maxJobs: int; stage: GateStage;
                  effectiveTimeoutMs: int; telemetry: var TelemetryBuffer;
                  updateBaseline: bool = false): GateResult {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let monoStart = getMonoTime()
  let ctx = InProcessGateContext(
    repoRoot: repoRootParam,
    stagedFiles: cf,
    gateId: gate.id,
    epoch: 0,
    subtreeRoot: "",
    stage: ord(stage),
    maxJobs: maxJobs,
    passFilenames: gate.passFilenames,
    effectiveTimeoutMs: effectiveTimeoutMs)
  let (dispatched, inProcResult) = tryDispatchInProcess(gate, ctx)
  if dispatched:
    let durationNs = (getMonoTime() - monoStart).inNanoseconds
    logGate(telemetry, gate.id,
            if inProcResult.ok: "pass" else: "fail",
            durationNs, tier = gate.tier)
    return inProcResult

  let mode = if stage == gsPreCommit: grmIncremental else: grmExhaustive
  let res = runSingleGateImpl(gate, repoRootParam, cf, stage, mode, maxJobs, effectiveTimeoutMs,
                              updateBaseline)
  let durationNs = (getMonoTime() - monoStart).inNanoseconds
  logGate(telemetry, gate.id,
          if res.ok: "pass" else: "fail",
          durationNs, tier = gate.tier)
  res

proc finalizeExitedL2Gate(
  rg: RunningGate;
  gate: GateConfig;
  gateId: string;
  exitCode: int;
  changedFiles: seq[string];
  repoRoot: string;
  epoch: int;
  telemetry: var TelemetryBuffer;
  vfs: MerkleVfs;
  journal: SessionJournal
): bool {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let gateTier = gate.tier
  result = true
  var capturedOutput = ""
  try:
    capturedOutput = rg.process.outputStream.readAll()
  except CatchableError: discard  # axiom:best-effort(ioboundary catch)
  close(rg.process)
  let duration = getTime() - rg.startTime
  let durationNs = duration.inNanoseconds
  let label = &"{gate.name} ({gateId})"
  let gateSubtreeRoot = if vfs != nil: vfs.computeSubtreeRoot(gate.filesPattern) else: ""
  if exitCode == 0:
    memo.persistGateMemo(gate, changedFiles, true, repoRoot, epoch, gateSubtreeRoot)
    memo.deleteGateOutputFile(gateId)
    logGate(telemetry, gateId, "pass", durationNs, tier = gateTier)
    logInfo("", &"  PASS  {label}  ({duration.inMilliseconds}ms)")
    if journal != nil:
      context.recordResult(journal, gateId, orchestrator_types.GateRunRecord(
        status: grsSuccess, elapsedMs: duration.inMilliseconds.int))
  else:
    let (failCat, failReason) = classifyFailure(exitCode, capturedOutput)
    # DEBT#471 value closure: the memo stores finding coordinates mined
    # from the output - quoted stdout prose is not the reason of record.
    # The live journal keeps the prose for this session only.
    memo.persistGateMemo(gate, changedFiles, false, repoRoot, epoch, gateSubtreeRoot,
                    failCat, "", gateOutput = capturedOutput)
    if capturedOutput.len > 0:
      memo.writeGateOutputToFile(gateId, capturedOutput)
    logGate(telemetry, gateId, "fail", durationNs, tier = gateTier,
            outputFile = ".axiom/cache/gate_output/" & gateId & ".log",
            exitCode = exitCode, terminationReason = "error")
    logError("", &"  FAIL  {label}  ({duration.inMilliseconds}ms) [{failCat}]")
    result = false
    if journal != nil:
      context.recordResult(journal, gateId, orchestrator_types.GateRunRecord(
        status: grsFailed, elapsedMs: duration.inMilliseconds.int,
        failCategory: failCat, failReason: failReason))
  stderr.flushFile()


# ---------------------------------------------------------------------------
# L2 gate polling with timeout
# ---------------------------------------------------------------------------
proc pollL2GatesWithTimeout*(
  running: seq[RunningGate],
  l2Gates: seq[GateConfig],
  timeoutMs: int,
  changedFiles: seq[string],
  repoRoot: string,
  epoch: int,
  telemetry: var TelemetryBuffer,
  vfs: MerkleVfs = nil;
  journal: SessionJournal = nil
): tuple[stillRunning: seq[RunningGate], allOk: bool] {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  var stillRunning: seq[RunningGate]
  var allOk = true
  for rg in running:
    let gateId = l2Gates[rg.gateIdx].id
    let gateTier = l2Gates[rg.gateIdx].tier
    let effectiveTimeoutMs = context.loadGateSla(gateId)
    when defined(posix):
      let ws = peekWaitStatus(rg.process)
      # case-converted: ws.kind
      if ws.kind == wskRunning:
        if (getTime() - rg.startTime).inMilliseconds > effectiveTimeoutMs:
          var timeoutOutput = ""
          try:
            timeoutOutput = rg.process.outputStream.readAll()
          except CatchableError: discard  # axiom:best-effort(ioboundary catch)
          rg.process.kill()
          rg.process.close()
          let label = &"{l2Gates[rg.gateIdx].name} ({gateId})"
          logError("", &"  FAIL  {label}  (TIMEOUT: {effectiveTimeoutMs}ms exceeded)")
          if timeoutOutput.len > 0:
            memo.writeGateOutputToFile(gateId, timeoutOutput)
          logGate(telemetry, gateId, "timeout",
                  effectiveTimeoutMs.int64 * 1_000_000, tier = gateTier,
                  outputFile = ".axiom/cache/gate_output/" & gateId & ".log",
                  terminationReason = "timeout")
          allOk = false
          if journal != nil:
            context.recordResult(journal, gateId, orchestrator_types.GateRunRecord(
              status: grsTimeout, elapsedMs: effectiveTimeoutMs,
              failCategory: fcPermanent, failReason: "TIMEOUT"))
          stderr.flushFile()
        else:
          stillRunning.add(rg)
      elif ws.kind == wskExited:
        if not finalizeExitedL2Gate(rg, l2Gates[rg.gateIdx], gateId,
            ws.code, changedFiles, repoRoot, epoch, telemetry, vfs, journal):
          allOk = false
      elif ws.kind == wskSignalKilled:
        var capturedOutput = ""
        try: capturedOutput = rg.process.outputStream.readAll()
        except CatchableError: discard  # axiom:best-effort(ioboundary catch)
        close(rg.process)
        let duration = getTime() - rg.startTime
        let label = &"{l2Gates[rg.gateIdx].name} ({gateId})"
        logInfo("", &"  CRASH  {label}  (signal {ws.code}: {signalName(ws.code)})")
        memo.writeGateOutputToFile(gateId, capturedOutput)
        logGate(telemetry, gateId, "crash", duration.inNanoseconds, tier = gateTier,
                outputFile = ".axiom/cache/gate_output/" & gateId & ".log",
                exitCode = ws.code, terminationReason = "signal")
        allOk = false
        if journal != nil:
          context.recordResult(journal, gateId, orchestrator_types.GateRunRecord(
            status: grsCrash, elapsedMs: duration.inMilliseconds.int,
            failCategory: fcPermanent,
            failReason: "SIGNAL " & $ws.code & " (" & signalName(ws.code) & ")"))
        stderr.flushFile()
    else:
      let exitCode = peekExitCode(rg.process)
      if exitCode == -1:
        if (getTime() - rg.startTime).inMilliseconds > effectiveTimeoutMs:
          var timeoutOutput = ""
          try: timeoutOutput = rg.process.outputStream.readAll()
          except CatchableError: discard  # axiom:best-effort(ioboundary catch)
          rg.process.kill()
          rg.process.close()
          let label = &"{l2Gates[rg.gateIdx].name} ({gateId})"
          logError("", &"  FAIL  {label}  (TIMEOUT: {effectiveTimeoutMs}ms exceeded)")
          if timeoutOutput.len > 0:
            memo.writeGateOutputToFile(gateId, timeoutOutput)
          logGate(telemetry, gateId, "timeout",
                  effectiveTimeoutMs.int64 * 1_000_000, tier = gateTier,
                  outputFile = ".axiom/cache/gate_output/" & gateId & ".log",
                  terminationReason = "timeout")
          allOk = false
          if journal != nil:
            context.recordResult(journal, gateId, orchestrator_types.GateRunRecord(
              status: grsTimeout, elapsedMs: effectiveTimeoutMs,
              failCategory: fcPermanent, failReason: "TIMEOUT"))
        else:
          stillRunning.add(rg)
      else:
        if not finalizeExitedL2Gate(rg, l2Gates[rg.gateIdx], gateId,
            exitCode, changedFiles, repoRoot, epoch, telemetry, vfs, journal):
          allOk = false
  result = (stillRunning, allOk)

# ---------------------------------------------------------------------------
# Merkle VFS Cache (runtime-once)
# ---------------------------------------------------------------------------
var cachedVfs {.threadvar.}: MerkleVfs
var vfsCacheValid {.threadvar.}: bool
proc getOrBuildVfs*(repoRoot: string): MerkleVfs {.raises: [CatchableError].} =
  if vfsCacheValid and cachedVfs != nil:
    return cachedVfs

  let files = discoverFiles(repoRoot)
  if files.isErr:
    return nil

  let cacheRes = loadVfsCache(repoRoot)
  var cache = if cacheRes.isOk: cacheRes.get else: VfsCache()
  let (_, workQueue) = diffAgainstCache(files.get, cache)

  if workQueue.len > 0:
    var queue: seq[tuple[path: string, size: int64, mtime: int64]] = @[]
    for f in workQueue:
      queue.add((path: f.path, size: f.size, mtime: f.mtime))
    let (newHashes, errors) = hashFiles(repoRoot, queue)
    for relPath, hexHash in newHashes:
      var hashBytes: array[32, byte]
      for i in 0..<32:
        let hi = "0123456789abcdef".find(hexHash[i*2])
        let lo = "0123456789abcdef".find(hexHash[i*2+1])
        hashBytes[i] = byte((hi shl 4) or lo)
      for f in workQueue:
        if f.path == relPath:
          cache.entries[relPath] = VfsCacheEntry(
            mtime: f.mtime, size: f.size, hash: hashBytes)
          break
    cache.dirty = true
    if errors.len > 0:
      logError("", "[VFS] Warning: " & $errors.len & " files failed to hash")

  if cache.dirty:
    try:
      flushCache(cache, repoRoot)
    except CatchableError:
      discard  # axiom:best-effort(ioboundary catch)

  cachedVfs = buildVfsFromCache(cache, repoRoot)
  vfsCacheValid = true
  cachedVfs

# ---------------------------------------------------------------------------
# Malebolgia L2 Gate Worker (Phase Φ3-A)
# ---------------------------------------------------------------------------
type
  L2GateWorkerCtx* = object
    gate: GateConfig
    repoRoot: string
    stagedFiles: seq[string]
    maxJobs: int
    effectiveTimeoutMs: int
    stageOrd: int
    updateBaseline: bool

  L2GateWorkerResult* = object
    gateId: string
    ok: bool
    exitCode: int
    stdout: string
    durationMs: int

  HeavyGateContext* = object
    process*: Process
    pid*: int
    gateId*: string
    startTime*: times.Time

proc runL2GateWorker*(ctx: ptr L2GateWorkerCtx): L2GateWorkerResult {.used, axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  {.cast(gcsafe).}:
    {.push warning[BareExcept]:off.}
    try:
      let stage = cast[GateStage](ctx.stageOrd)
      let mode = if stage == gsPreCommit: grmIncremental else: grmExhaustive
      let res = runSingleGateImpl(ctx.gate, ctx.repoRoot, ctx.stagedFiles,
                                   stage, mode, ctx.maxJobs, ctx.effectiveTimeoutMs,
                                   ctx.updateBaseline)
      let elapsedMs = res.duration.inMilliseconds
      result = L2GateWorkerResult(
        gateId: ctx.gate.id,
        ok: res.ok,
        exitCode: if res.ok: 0 else: 1,
        stdout: res.stdout,
        durationMs: elapsedMs)
    except CatchableError:
      result = L2GateWorkerResult(gateId: ctx.gate.id, ok: false, exitCode: -1,
                         stdout: "", durationMs: 0)
    except Exception:
      result = L2GateWorkerResult(gateId: ctx.gate.id, ok: false, exitCode: -1,
                         stdout: "", durationMs: 0)
    {.pop.}

proc cancelHeavyGates*(ctxs: var seq[HeavyGateContext]) {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  for g in ctxs.mitems:
    if g.process != nil and g.process.running:
      try:
        g.process.terminate()
        discard g.process.waitForExit(200)
      except CatchableError: discard  # axiom:best-effort(ioboundary catch)
      if g.process.running:
        g.process.kill()
      g.process.close()
      try:
        discard execCmd("kill -9 -" & $g.pid)
      except CatchableError: discard  # axiom:best-effort(ioboundary catch)
    g.process = nil

# ---------------------------------------------------------------------------
# runAllGatesParallel — Layer-aware parallel dispatcher
# ---------------------------------------------------------------------------
var cachedPushRefs: seq[PushRef] = @[]

proc setPushRefs*(refs: seq[PushRef]) =
  cachedPushRefs = refs

func normalizeScopePath*(path: string): string {.raises: [], noSideEffect.} =
  path.replace('\\', '/')

func normalizeScopePattern*(pattern: string): string {.raises: [], noSideEffect.} =
  normalizeScopePath(pattern.strip())

func conservativeWildcardMatch*(pattern: string; path: string): bool {.raises: [], noSideEffect.} =
  var pi = 0
  var fi = 0
  var star = -1
  var match = 0
  while fi < path.len:
    if pi < pattern.len and (pattern[pi] == '?' or pattern[pi] == path[fi]):
      inc pi
      inc fi
    elif pi < pattern.len and pattern[pi] == '*':
      star = pi
      inc pi
      match = fi
    elif star != -1:
      pi = star + 1
      inc match
      fi = match
    else:
      return false
  while pi < pattern.len and pattern[pi] == '*':
    inc pi
  result = pi == pattern.len

func pathMatchesScopePattern*(pattern: string; path: string): bool {.raises: [], noSideEffect.} =
  let p = normalizeScopePattern(pattern)
  let f = normalizeScopePath(path)
  if p.len == 0:
    return false
  if p == "**" or p == "**/*":
    return true
  if p.startsWith("**/"):
    let suffix = p[3 .. ^1]
    return f.endsWith(suffix) or f.contains("/" & suffix)
  if p.endsWith("/**"):
    let prefix = p[0 .. ^3]
    return f == prefix or f.startsWith(prefix & "/")
  if p.contains("/**/"):
    let first = p.find("/**/")
    let before = p[0 ..< first]
    let after = p[first + 4 .. ^1]
    return f.contains(before) and f.contains(after)
  if p.contains("**"):
    let parts = p.split("**")
    if parts.len == 2:
      return f.contains(parts[0]) and f.contains(parts[1])
    if parts.len == 3:
      return f.contains(parts[0]) and f.contains(parts[1]) and f.contains(parts[2])
  if p.contains('*') or p.contains('?'):
    return conservativeWildcardMatch(p, f)
  f.contains(p)

func routeByScope*(gates: seq[GateConfig]; changedFiles: seq[string]): HashSet[string] {.raises: [].} =
  if changedFiles.len == 0:
    return initHashSet[string]()
  for g in gates:
    if g.scope.len == 0:
      return initHashSet[string]()
  var matched = initHashSet[string]()
  for g in gates:
    for pat in g.scope:
      if pathMatchesScopePattern(pat, g.id) or pathMatchesScopePattern(pat, g.entry):
        matched.incl(g.id)
        break
      for f in changedFiles:
        if pathMatchesScopePattern(pat, f):
          matched.incl(g.id)
          break
      if g.id in matched:
        break
  result = matched

func isMandatoryIntegrityOrProofGate*(gate: GateConfig): bool {.raises: [], noSideEffect.} =
  gate.id in ["integrity-test", "manifest-integrity-gate", "proof-universe-lock-gate"] or
  gate.id.contains("integrity") or gate.id.contains("proof")

proc ensureAntiVacuityGates*(gates: var seq[GateConfig]; routedIds: HashSet[string]) {.raises: [].} =
  var hasIntegrityOrProof = false
  for g in gates:
    if g.id in routedIds and isMandatoryIntegrityOrProofGate(g):
      hasIntegrityOrProof = true
      break
  if hasIntegrityOrProof:
    return
  for g in gates:
    if g.id in routedIds and g.tier == 1:
      gates.add(g)
      return

let gitExe = findRealGit()

# A2: pure scheduler progress predicate — can any ready gate dispatch under the
# current token budget? If a scheduler iteration dispatches nothing, has nothing
# in flight, and this returns false, the loop is in a deterministic no-progress
# spin (cost > availableTokens forever). Extracted as a top-level pure function
# so the no-spin invariant is unit-testable in isolation.
func canDispatchAnyQueue(readyQueue: seq[GateConfig]; availableTokens: int): bool =
  var i = readyQueue.len
  while i > 0:
    dec i
    if readyQueue[i].weight.int <= availableTokens:
      return true
  false

# ---------------------------------------------------------------------------
# Parallel run state and phase helpers
# ---------------------------------------------------------------------------
const MaxConcurrentL2 = 6

type
  ParallelRunContext = object
    stage: GateStage
    repoRoot: string
    maxJobs: int
    epoch: int
    pushRefs: seq[PushRef]
    forCommit: bool
    updateBaseline: bool
    stageName: string
    snap: GitSnapshot
    changedFiles: seq[string]
    vfs: MerkleVfs
    telemetry: TelemetryBuffer
    log: OrchestratorLog
    reports: seq[GateReport]
    reportedGates: HashSet[string]

  L2State = object
    dag: GateDag
    dagLayers: seq[seq[string]]
    artifactTracker: ArtifactTracker
    tier1Affected: HashSet[string]
    failedGates: HashSet[string]
    skippedGates: HashSet[string]
    remainingDeps: Table[string, int]
    depToGates: Table[string, seq[string]]
    gateLookup: Table[string, GateConfig]
    gateIdToIdx: Table[string, int]
    critPath: Table[string, int]
    readyQueue: seq[GateConfig]
    availableTokens: int
    running: seq[RunningGate]
    lightBatch: seq[GateConfig]
    heavyContexts: seq[HeavyGateContext]
    journal: SessionJournal
    stageStr: string
    allOk: bool

proc internAndTrackChanges(repoRoot: string; changedFiles: seq[string];
                           salsaDb: var SalsaMemoDb; symbolRegistry: var SymbolRegistry;
                           log: var OrchestratorLog) =
  var inheritedVfsRoot = getEnv("AXIOM_VFS_ROOT_HASH")
  var skipVfsIntern = false
  if inheritedVfsRoot.len > 0:
    skipVfsIntern = true
    log.log("[GATE] Inherited VFS root hash from parent \u{2014} skipping re-intern")

  var vfsIntern: VfsTable
  if not skipVfsIntern and changedFiles.len > 0:
    try:
      let vfsStats = internFromRepo(vfsIntern, repoRoot, changedFiles)
      log.log(&"[VFS-INTERN] {vfsStats.blobsInterned}/{vfsStats.blobsRequested} blobs interned, " &
              &"{vfsStats.totalContentBytes} bytes, {vfsStats.batchProcessTimeMs}ms")
    except CatchableError as e:
      log.log("[VFS-INTERN] WARN: batch interning failed (" & e.msg & "), falling back to per-file")

  if not skipVfsIntern:
    for f in changedFiles:
      try:
        let oldContent = if vfsExists(vfsIntern, f):
          readFromVfs(vfsIntern, f)
        else:
          execProcess("git show HEAD:" & quoteShell(f))
        let newContent = readFile(f)
        let report = processFileChange(salsaDb, symbolRegistry, f, oldContent, newContent)
        if report.affectedGates.len > 0:
          log.log(&"[SALSA] {f}: {report.affectedGates.len} gates affected by symbol changes")
      except CatchableError:
        discard  # axiom:best-effort(ioboundary catch)

proc writeAttestationReport(stageName: string; snap: GitSnapshot;
                            reports: seq[GateReport]; repoRoot: string) =
  try:
    var att = AttestationManifest(
      version: 1, stage: stageName, commitHash: snap.head,
      treeHash: snap.treeHash,
      branch: execProcess(gitExe & " rev-parse --abbrev-ref HEAD").strip(),
      timestamp: int64(epochTime()),
      totalDurationNs: 0, gateCount: reports.len,
      passedCount: reports.countIt(it.ok),
      failedCount: reports.countIt(not it.ok),
      cachedCount: reports.countIt(it.category.contains("CACHED")),
      bottleneckId: "", bottleneckNs: 0,
      contextId: getAxiomEnv(evGateContextId),
      receiptHash: "", binaryFreshnessOk: true, manifestHash: "")
    var maxMs: int = 0
    for r in reports:
      if r.elapsedMs > maxMs: maxMs = r.elapsedMs; att.bottleneckId = r.id
    att.bottleneckNs = maxMs.int64 * 1_000_000
    discard writeAttestation(att, repoRoot)
  except CatchableError as e:
    logError("", "[GATE] Attestation write failed: " & e.msg)

proc loadRuleHashHex(repoRoot: string): string =
  result = ""
  try:
    var ruleContent = ""
    let configPath = repoRoot / "config.nims"
    let debtPath = repoRoot / "data/architecture_debt.json"
    if fileExists(configPath):
      ruleContent &= readFile(configPath)
    if fileExists(debtPath):
      ruleContent &= readFile(debtPath)
    result = hash_kernel.sha256Hex(ruleContent)
  except CatchableError:
    discard  # axiom:best-effort(ioboundary catch)

proc selectGatesForRun(stage: GateStage; repoRoot: string; changedFiles: seq[string];
                       epoch: int; ruleHashHex, baseCommitHex: string;
                       log: var OrchestratorLog):
                       tuple[allGatesDefs, active, l1Gates, l2Gates: seq[GateConfig]] =
  let allGatesDefs = allGates()
  var stageMatched = allGatesDefs.filterIt(shouldRun(it, stage, changedFiles))

  # -- Phase 3-C: Runtime config filtering (axiom:gate-config) --
  # Disabled gates are removed before any further processing.
  let runtimeCfg = loadGateRuntimeConfig()
  var disabledCount = 0
  for g in stageMatched:
    if not runtimeCfg.isEnabled(g.id):
      disabledCount += 1
      log.log(&"[GATE-CONFIG] DISABLED {g.name} ({g.id}) \u{2014} enabled=false in runtime config")
  if disabledCount > 0:
    stageMatched = stageMatched.filterIt(runtimeCfg.isEnabled(it.id))
    log.log(&"[GATE-CONFIG] Filtered {disabledCount} disabled gate(s), {stageMatched.len} remaining")

  let scopeRoutingMode = getAxiomEnv(evScopeRouting)
  if scopeRoutingMode != "off" and scopeRoutingMode != "full":
    let routedIds = routeByScope(stageMatched, changedFiles)
    if routedIds.len > 0:
      var routedGates: seq[GateConfig]
      for g in stageMatched:
        if g.id in routedIds:
          routedGates.add(g)
      ensureAntiVacuityGates(routedGates, routedIds)
      stageMatched = routedGates
      log.log(&"[GATE-SCOPE] routed {routedIds.len}/{stageMatched.len} gate(s) by scope routing")

  block filesPatternPruning:
    # Deterministic scope routing (Lefthook/pre-commit pattern):
    # a gate with a filesPattern that matches nothing in the change-set is skipped,
    # regardless of layer. only alwaysRun gates survive an empty change-set.
    var retainedIds: HashSet[string]
    for g in stageMatched:
      if matchesFilesPattern(g, changedFiles) or g.alwaysRun:
        retainedIds.incl(g.id)
      else:
        log.log(&"[GATE-DAG] SKIP (filesPattern): {g.name} ({g.id}) pattern=\"{g.filesPattern}\"")
    if retainedIds.len < stageMatched.len:
      var kept: seq[GateConfig]
      for g in stageMatched:
        if g.id in retainedIds:
          kept.add(g)
      stageMatched = kept

  block createLedgerBlock:
    try:
      let stageId =
        if stage == gsPreCommit: 0'u8
        elif stage == gsPrePush: 1'u8
        elif stage == gsManual: 0'u8
        else: 3'u8
      let ledgerEntries = buildLedgerEntries(allGatesDefs, epoch, stage)
      createLedger(
        repoRoot,
        uint32(epoch),
        H_VOID,
        hashValueFromHex(ruleHashHex),
        computeBuildEnvHash(),
        H_VOID,
        sha1HexToBytes(baseCommitHex),
        stageId, 0'u8,
        ledgerEntries
      )
      putEnv("AXIOM_STATE_LEDGER_PATH", getLedgerPath(repoRoot))
    except CatchableError:
      discard  # axiom:best-effort(ioboundary catch)

  let (active, _) = filterDeferredGates(stageMatched)
  var (l1Gates, l2Gates) = partitionByLayer(active)

  block l1FilesPatternPruning:
    var l1Active: seq[GateConfig]
    for g in l1Gates:
      if matchesFilesPattern(g, changedFiles):
        l1Active.add(g)
      else:
        log.log(&"[GATE] SKIP (filesPattern): {g.name} ({g.id}) pattern=\"{g.filesPattern}\"")
    if l1Active.len < l1Gates.len:
      log.log(&"[GATE] L1 filesPattern pruning: {l1Active.len}/{l1Gates.len} L1 gates retained")
    l1Gates = l1Active

  result = (allGatesDefs, active, l1Gates, l2Gates)

proc runL1Gates(ctx: var ParallelRunContext; l1Gates: seq[GateConfig]): bool =
  for g in l1Gates:
    let subtreeRoot = if ctx.vfs != nil: ctx.vfs.computeSubtreeRoot(g.filesPattern) else: ""
    let skip = memo.trySkipGate(g, ctx.changedFiles, ctx.repoRoot, ctx.epoch, subtreeRoot)
    if skip.isSome:
      let label = &"{g.name} ({g.id})"
      if skip.get.result:
        ctx.log.log(&"  PASS  {label}  (cached)")
        ctx.reports.add(GateReport(id: g.id, ok: true, exitCode: 0,
                               category: "PASS_CACHED", reason: "",
                               elapsedMs: 0, failureCategory: fcTransient))
        ctx.reportedGates.incl(g.id)
      else:
        let reasonStr = if skip.get.reason.len > 0: &" ({skip.get.reason})" else: ""
        ctx.log.log(&"  FAIL  {label}  (cached, {skip.get.category}){reasonStr}")
        ctx.reports.add(GateReport(id: g.id, ok: false, exitCode: 1,
                               category: "FAIL_CACHED",
                               reason: skip.get.reason,
                               elapsedMs: 0,
                               failureCategory: skip.get.category))
        ctx.reportedGates.incl(g.id)
        if analyzer.resolveEffectiveSeverity(g) == gsWarn:
          ctx.log.log(&"  WARN  {label}  (cached) [{skip.get.category}] \u{2014} gsWarn, continuing")
          continue
        ctx.log.flushSummary()
        printDiagnosticMatrix(ctx.reports)
        ctx.log.log(&"[GATE] L1 Meta gate {g.id} FAILED (cached, {skip.get.category}). Aborting L2 dispatch.")
        writeAttestationReport(ctx.stageName, ctx.snap, ctx.reports, ctx.repoRoot)
        return false
      continue

    let res = dispatchGate(g, ctx.repoRoot, ctx.changedFiles, ctx.maxJobs, ctx.stage,
                           context.loadGateSla(g.id, forCommit = ctx.forCommit), ctx.telemetry,
                           ctx.updateBaseline)
    let label = &"{res.name} ({g.id})"
    if res.ok:
      memo.persistGateMemo(g, ctx.changedFiles, true, ctx.repoRoot, ctx.epoch, subtreeRoot)
      ctx.log.log(&"  PASS  {label}  ({res.duration.inMilliseconds}ms)")
      ctx.reports.add(GateReport(id: g.id, ok: true, exitCode: 0,
                             category: "PASS", reason: "",
                             elapsedMs: res.duration.inMilliseconds,
                             failureCategory: fcTransient))
      ctx.reportedGates.incl(g.id)
    else:
      # DEBT#471 value closure: the gate's own structured verdict fields are
      # authoritative when present; otherwise classifyFailure still supplies
      # the category, but stdout FAIL lines are never persisted as the reason.
      let (failCat, failReason) = if res.failureReason.len > 0:
          (res.failureCategory, res.failureReason)
        else:
          (classifyFailure(1, res.stdout).category, "")
      memo.persistGateMemo(g, ctx.changedFiles, false, ctx.repoRoot, ctx.epoch, subtreeRoot,
                      failCat, failReason, gateOutput = res.stdout)
      ctx.log.log(&"  FAIL  {label}  ({res.duration.inMilliseconds}ms) [{failCat}]")
      const maxL1OutputLen = 2048
      try:
        if res.stdout.len > 0:
          let truncated = if res.stdout.len > maxL1OutputLen:
            res.stdout[0 ..< maxL1OutputLen] & &"\n  ... (truncated {res.stdout.len - maxL1OutputLen} bytes)"
          else:
            res.stdout
          for line in truncated.splitLines():
            if line.len > 0:
              ctx.log.log("    " & line)
      except system.IOError:
        discard
      ctx.reports.add(GateReport(id: g.id, ok: false, exitCode: 1,
                             category: "FAIL", reason: failReason,
                             elapsedMs: res.duration.inMilliseconds,
                             failureCategory: failCat))
      ctx.reportedGates.incl(g.id)
      if analyzer.resolveEffectiveSeverity(g) == gsWarn:
        ctx.log.log(&"  WARN  {label}  ({res.duration.inMilliseconds}ms) [{failCat}] \u{2014} gsWarn, continuing")
        continue
      ctx.log.flushSummary()
      printDiagnosticMatrix(ctx.reports)
      ctx.log.log(&"[GATE] L1 Meta gate {g.id} FAILED [{failCat}]. Aborting L2 dispatch.")
      writeAttestationReport(ctx.stageName, ctx.snap, ctx.reports, ctx.repoRoot)
      return false
  true

proc prepareL2Plan(ctx: var ParallelRunContext; l2Gates: seq[GateConfig]):
                   tuple[proceed: bool; st: L2State] =
  var st: L2State
  st.dag = buildGateDag(l2Gates)
  st.dagLayers = topologicalLayers(st.dag)

  st.artifactTracker = buildArtifactTracker(l2Gates)
  let artifactLines = logArtifactSubscriptions(st.artifactTracker)
  if artifactLines.len > 0:
    ctx.log.log(&"[GATE-ARTIFACT] {artifactLines.len} subscription(s):")
    for line in artifactLines:
      ctx.log.log(&"[GATE-ARTIFACT]{line}")

  var affected: HashSet[string]
  block importTreeBlock:
    try:
      let coreDir = ctx.repoRoot / "src" / "core"
      let importGraph = buildImportGraph(coreDir)
      affected = findAffectedByImportTree(st.dag, ctx.changedFiles, importGraph, l2Gates)
      ctx.log.log(&"[GATE-IMPORT-TREE] {affected.len} gate(s) affected via import tree analysis")
    except CatchableError:
      affected = findAffectedGates(st.dag, ctx.changedFiles, l2Gates)
      ctx.log.log("[GATE-IMPORT-TREE] Import graph unavailable, falling back to filesPattern matching")

  st.tier1Affected = initHashSet[string]()
  for g in l2Gates:
    if g.id in affected and g.tier == 1:
      st.tier1Affected.incl(g.id)

  st.failedGates = initHashSet[string]()
  st.skippedGates = initHashSet[string]()

  ctx.log.log(&"[GATE-DAG] {st.dagLayers.len} layer(s), {st.tier1Affected.len}/{l2Gates.len} gates affected (tier 1)")
  for li, layer in st.dagLayers:
    var layerNames: seq[string]
    for gateId in layer:
      if gateId in st.tier1Affected:
        layerNames.add(gateId)
    if layerNames.len > 0:
      ctx.log.log(&"[GATE-DAG] Layer {li}: {layerNames.join(\", \")}")
  for g in l2Gates:
    if g.id notin st.tier1Affected:
      ctx.log.log(&"[GATE-DAG] SKIP (unaffected): {g.name} ({g.id})")

  if st.tier1Affected.len == 0:
    ctx.log.log("[GATE-DAG] No tier-1 affected gates \u{2014} all L2 gates skipped/unaffected")
    garbageCollectOldEpochs()
    flushFileHashCache(ctx.repoRoot)
    ctx.log.flushSummary()
    printDiagnosticMatrix(ctx.reports)
    writeAttestationReport(ctx.stageName, ctx.snap, ctx.reports, ctx.repoRoot)
    return (false, st)

  result = (true, st)

proc initL2Scheduler(ctx: var ParallelRunContext; l2Gates: seq[GateConfig];
                     st: var L2State) =
  const stageStrs = [gsPreCommit: "pre-commit", gsPrePush: "pre-push", gsManual: "manual", gsCI: "ci", gsAnyCi: "ci"]
  st.stageStr = stageStrs[ctx.stage]

  let globalConcurrencyBudget = computeGlobalConcurrencyBudget()
  ctx.log.log(&"[GATE] Global concurrency budget: {globalConcurrencyBudget} workers (CPU cores: {cpuinfo.countProcessors()})")

  st.allOk = true
  st.journal = context.newSessionJournal()

  let critPath = computeCriticalPath(st.dag, l2Gates)
  st.critPath = critPath

  st.remainingDeps = initTable[string, int]()
  st.depToGates = initTable[string, seq[string]]()
  st.gateLookup = initTable[string, GateConfig]()
  st.gateIdToIdx = initTable[string, int]()
  for i, g in l2Gates:
    st.gateLookup[g.id] = g
    st.gateIdToIdx[g.id] = i
    st.remainingDeps[g.id] = 0
  for g in l2Gates:
    for depId in g.after:
      if depId in st.tier1Affected:
        st.remainingDeps[g.id] = st.remainingDeps.getOrDefault(g.id, 0) + 1
        if depId notin st.depToGates:
          st.depToGates[depId] = @[]
        st.depToGates[depId].add(g.id)

  st.readyQueue = @[]
  for g in l2Gates:
    if g.id in st.tier1Affected and st.remainingDeps.getOrDefault(g.id, 0) == 0:
      st.readyQueue.add(g)

  st.readyQueue.sort(proc(a, b: GateConfig): int =
    cmp(critPath.getOrDefault(b.id, 0), critPath.getOrDefault(a.id, 0)))

  let maxCp = if st.readyQueue.len > 0: critPath.getOrDefault(st.readyQueue[0].id, 0) else: 0
  ctx.log.log(&"[GATE-DAG] Eager scheduling: {st.readyQueue.len} gate(s) initially ready, " &
          &"{st.dagLayers.len} topological layer(s), critical path max={maxCp}")

  st.availableTokens = GlobalMaxTokens
  st.running = @[]
  st.lightBatch = @[]
  st.heavyContexts = @[]

proc dispatchReadyL2Gates(ctx: var ParallelRunContext; st: var L2State):
                          tuple[dispatchedAny, breakOuter: bool] =
  var dispatchedAny = false
  let critPath = st.critPath
  while st.readyQueue.len > 0 and st.running.len < MaxConcurrentL2:
    let g = st.readyQueue[^1]
    st.readyQueue.setLen(st.readyQueue.len - 1)

    if g.id in st.skippedGates or g.id in st.failedGates:
      ctx.log.log(&"  SKIP  {g.name} ({g.id})  (upstream failed)")
      ctx.reports.add(GateReport(id: g.id, ok: false, exitCode: -1,
                             category: "SKIPPED",
                             reason: "upstream failed", elapsedMs: 0,
                             failureCategory: fcTransient))
      ctx.reportedGates.incl(g.id)
      continue

    let subtreeRoot = if ctx.vfs != nil: ctx.vfs.computeSubtreeRoot(g.filesPattern) else: ""
    let skip = memo.trySkipGate(g, ctx.changedFiles, ctx.repoRoot, ctx.epoch, subtreeRoot)
    if skip.isSome:
      let label = &"{g.name} ({g.id})"
      if skip.get.result:
        ctx.log.log(&"  PASS  {label}  (cached)")
        logGate(ctx.telemetry, g.id, "cached", 0, cached = true, tier = g.tier, dagLayer = -1)
        ctx.reports.add(GateReport(id: g.id, ok: true, exitCode: 0,
                               category: "PASS_CACHED", reason: "",
                               elapsedMs: 0, failureCategory: fcTransient))
        ctx.reportedGates.incl(g.id)
        for depId in st.depToGates.getOrDefault(g.id, @[]):
          st.remainingDeps[depId] = max(0, st.remainingDeps.getOrDefault(depId, 1) - 1)
          if st.remainingDeps[depId] == 0 and depId in st.tier1Affected and
             depId notin st.skippedGates and depId notin st.failedGates:
            st.readyQueue.add(st.gateLookup[depId])
      else:
        let reasonStr = if skip.get.reason.len > 0: &" ({skip.get.reason})" else: ""
        ctx.log.log(&"  FAIL  {label}  (cached, {skip.get.category}){reasonStr}")
        logGate(ctx.telemetry, g.id, "cached", 0, cached = true, tier = g.tier, dagLayer = -1)
        ctx.reports.add(GateReport(id: g.id, ok: false, exitCode: 1,
                               category: "FAIL_CACHED",
                               reason: skip.get.reason,
                               elapsedMs: 0,
                               failureCategory: skip.get.category))
        ctx.reportedGates.incl(g.id)
        if analyzer.resolveEffectiveSeverity(g) != gsWarn:
          st.failedGates.incl(g.id)
          st.allOk = false
      continue

    let cost = g.weight.int
    if cost > st.availableTokens:
      st.readyQueue.add(g)
      st.readyQueue.sort(proc(a, b: GateConfig): int =
        cmp(critPath.getOrDefault(b.id, 0), critPath.getOrDefault(a.id, 0)))
      break
    dispatchedAny = true
    st.availableTokens -= cost

    if g.weight >= gwHeavy:
      let activeGateCount = st.running.len + 1
      let childJobs = globalThrottledMaxJobs(cost, activeGateCount)
      putEnv("AXIOM_JOBS", $childJobs)
      putEnv("AXIOM_SINGLE_GATE_ID", g.id)
      putEnv("AXIOM_STAGED_FILES", ctx.changedFiles.join(","))
      if ctx.pushRefs.len > 0:
        putEnv("AXIOM_PUSH_COMMITS", ctx.pushRefs.mapIt(it.localSha).join(" "))
      if ctx.vfs != nil:
        putEnv("AXIOM_VFS_ROOT_HASH", ctx.vfs.vfsRootHash())
      putEnv("AXIOM_CI_EPOCH", $ctx.epoch)

      let childCmd = "bin/gate_hook " & quoteShell(st.stageStr) & " < /dev/null"
      let wrappedCmd = wrapWithCgroupsIfAvailable(childCmd)
      # A1: subprocess-launch can raise independently of gate logic. The heavy
      # gate's tokens were already deducted; restore them exactly once
      # so a launch failure cannot leak the token pool and strand the scheduler.
      var launched: Process
      try:
        launched = startProcess("/bin/sh", args = @["-c", wrappedCmd],
                                workingDir = ctx.repoRoot,
                                options = {poStdErrToStdOut, poUsePath})
      except CatchableError:
        st.availableTokens += cost
        ctx.log.log(&"SCHEDULER_DISPATCH_FAILURE: startProcess failed for {g.name} ({g.id}); " &
                &"restored {cost} tokens")
        st.failedGates.incl(g.id)
        st.allOk = false
        break
      let p = launched
      let stableIdx = st.gateIdToIdx.getOrDefault(g.id, 0)
      st.running.add(RunningGate(process: p, gateIdx: stableIdx, startTime: getTime(),
                              allocatedTokens: cost, outputLog: ""))
      st.heavyContexts.add(HeavyGateContext(
        process: p, pid: p.processID(), gateId: g.id, startTime: getTime()))
      ctx.log.log(&"[GATE-\u{03a6}3A] HEAVY\u{2192}subprocess: {g.name} ({g.id}) pid={p.processID()}")
    else:
      st.lightBatch.add(g)
      ctx.log.log(&"[GATE-\u{03a6}3A] LIGHT/MEDIUM\u{2192}batch: {g.name} ({g.id}) weight={g.weight}")

  # A2: no-progress deadlock -- nothing dispatched, nothing in flight, gates still
  # queued, and none of them can dispatch with the current token budget. Fail
  # closed with structured diagnostics instead of spinning until CI timeout.
  if not dispatchedAny and st.running.len == 0 and st.lightBatch.len == 0 and
     st.readyQueue.len > 0 and not canDispatchAnyQueue(st.readyQueue, st.availableTokens):
    let nextRequired = st.readyQueue[^1].weight.int
    ctx.log.log(&"SCHEDULER_DEADLOCK: ready={st.readyQueue.len} running=0 " &
            &"availableTokens={st.availableTokens} nextRequired={nextRequired}")
    st.allOk = false
    return (dispatchedAny, true)
  (dispatchedAny, false)

proc runLightGateBatch(ctx: var ParallelRunContext; l2Gates: seq[GateConfig];
                       st: var L2State) =
  ctx.log.log(&"[GATE-\u{03a6}3A] Malebolgia batch: {st.lightBatch.len} light/medium gate(s)")
  let batchStart = getTime()
  let lightBatch = st.lightBatch
  let runningCount = st.running.len

  # A1: exception-safe token accounting. The batch loop restores each light gate's
  # tokens on the normal path, but an exception mid-loop (memo persist,
  # logging, report append, or the malebolgia master itself) would leak the tokens
  # of every unhandled gate in the batch and leave ctxPtr allocations unfreed.
  # Wrap the whole batch in try/finally so exactly once, on any path, every
  # not-yet-restored gate is returned and every ctxPtr is deallocated. The
  # handledLightGates cursor prevents double-restore on the normal path.
  var handledLightGates = 0
  var ctxPtrs: seq[ptr L2GateWorkerCtx]
  try:
    var batchResults: seq[L2GateWorkerResult]
    batchResults.setLen(lightBatch.len)
    var master = createMaster()
    master.awaitAll:
      for i, g in lightBatch:
        let workerCtx = create(L2GateWorkerCtx)
        workerCtx[] = L2GateWorkerCtx(
          gate: g,
          repoRoot: ctx.repoRoot,
          stagedFiles: ctx.changedFiles,
          maxJobs: globalThrottledMaxJobs(g.weight.int, runningCount + 1),
          effectiveTimeoutMs: context.loadGateSla(g.id),
          stageOrd: ord(ctx.stage),
          updateBaseline: ctx.updateBaseline)
        ctxPtrs.add(workerCtx)
        master.spawn runL2GateWorker(workerCtx) -> batchResults[i]

    for i, ctxPtr in ctxPtrs:
      let res = batchResults[i]
      let g = lightBatch[i]
      let subtreeRoot = if ctx.vfs != nil: ctx.vfs.computeSubtreeRoot(g.filesPattern) else: ""

      if res.ok:
        memo.persistGateMemo(g, ctx.changedFiles, true, ctx.repoRoot, ctx.epoch, subtreeRoot)
        logGate(ctx.telemetry, g.id, "pass", res.durationMs.int64 * 1_000_000,
                tier = g.tier, dagLayer = -1)
        ctx.log.log(&"  PASS  {g.name} ({g.id})  ({res.durationMs}ms) [\u{03a6}3A-malebolgia]")
        ctx.reports.add(GateReport(id: g.id, ok: true, exitCode: 0,
                               category: "PASS", reason: "",
                               elapsedMs: res.durationMs,
                               failureCategory: fcTransient))
        ctx.reportedGates.incl(g.id)

        for depId in st.depToGates.getOrDefault(g.id, @[]):
          st.remainingDeps[depId] = max(0, st.remainingDeps.getOrDefault(depId, 1) - 1)
          if st.remainingDeps[depId] == 0 and depId in st.tier1Affected and
             depId notin st.skippedGates and depId notin st.failedGates:
            if depId in st.gateLookup:
              st.readyQueue.add(st.gateLookup[depId])

        var completedSet = initHashSet[string]()
        completedSet.incl(g.id)
        let invalidated = findAffectedByArtifacts(st.artifactTracker, completedSet, l2Gates)
        for invId in invalidated:
          if invId notin st.tier1Affected and invId notin st.skippedGates and
             invId notin st.failedGates and invId notin ctx.reportedGates:
            st.tier1Affected.incl(invId)
            ctx.log.log(&"[GATE-ARTIFACT] Invalidated {invId} (subscribes to artifact produced by {g.id})")
            if invId in st.gateLookup:
              st.remainingDeps[invId] = 0
              st.readyQueue.add(st.gateLookup[invId])
      else:
        # DEBT#471 value closure: category only + findings mining -- the
        # worker result carries raw stdout, which is never the memo reason.
        let failCat = classifyFailure(res.exitCode, res.stdout).category
        memo.persistGateMemo(g, ctx.changedFiles, false, ctx.repoRoot, ctx.epoch, subtreeRoot,
                        failCat, "", gateOutput = res.stdout)
        logGate(ctx.telemetry, g.id, "fail", res.durationMs.int64 * 1_000_000,
                tier = g.tier, dagLayer = -1)
        if res.stdout.len > 0:
          memo.writeGateOutputToFile(g.id, res.stdout)
        ctx.log.log(&"  FAIL  {g.name} ({g.id})  ({res.durationMs}ms) [{failCat}] [\u{03a6}3A-malebolgia]")
        ctx.reports.add(GateReport(id: g.id, ok: false, exitCode: res.exitCode,
                               category: "FAIL", reason: "",
                               elapsedMs: res.durationMs,
                               failureCategory: failCat))
        ctx.reportedGates.incl(g.id)
        if analyzer.resolveEffectiveSeverity(g) != gsWarn:
          st.failedGates.incl(g.id)
          st.allOk = false

        if analyzer.resolveEffectiveSeverity(g) == gsWarn:
          for depId in st.depToGates.getOrDefault(g.id, @[]):
            st.remainingDeps[depId] = max(0, st.remainingDeps.getOrDefault(depId, 1) - 1)
            if st.remainingDeps[depId] == 0 and depId in st.tier1Affected and
               depId notin st.skippedGates and depId notin st.failedGates:
              if depId in st.gateLookup:
                st.readyQueue.add(st.gateLookup[depId])

      # Restore the tokens this light (malebolgia) gate consumed while enqueued,
      # mirroring the heavy subprocess path (availableTokens += rg.allocatedTokens
      # in the poll loop below). Without this, all tokens are permanently consumed
      # by the first wave of L2 gates and any later readyQueue gate is re-enqueued
      # forever (cost > availableTokens) with nothing running -> infinite spin
      # -> CI step timeout (EXIT=124). FAIL-CLOSED: token accounting only.
      st.availableTokens += g.weight.int
      dealloc(ctxPtr)
      inc handledLightGates
  finally:
    # On any exception path, restore the tokens of light gates not yet handled
    # in the loop above, and free every worker context allocation. Exactly-once:
    # the handledLightGates cursor excludes gates already restored above.
    for idx in handledLightGates ..< lightBatch.len:
      st.availableTokens += lightBatch[idx].weight.int
    for ctxPtr in ctxPtrs:
      dealloc(ctxPtr)

  let batchMs = (getTime() - batchStart).inMilliseconds
  ctx.log.log(&"[GATE-\u{03a6}3A] Malebolgia batch completed: {lightBatch.len} gate(s) in {batchMs}ms")
  st.lightBatch.setLen(0)

  if st.failedGates.len > 0:
    let prevSkipped = st.skippedGates
    st.skippedGates = propagateFailures(st.dag, st.failedGates)
    for gId in st.skippedGates:
      if gId notin prevSkipped and gId notin st.failedGates and gId in st.tier1Affected:
        ctx.log.log(&"[GATE-DAG] SKIP (upstream failed): {gId}")
        ctx.reports.add(GateReport(id: gId, ok: false, exitCode: -1,
                               category: "SKIPPED",
                               reason: "upstream dependency failed", elapsedMs: 0,
                               failureCategory: fcTransient))
        ctx.reportedGates.incl(gId)
    var filteredQueue: seq[GateConfig]
    for g in st.readyQueue:
      if g.id notin st.skippedGates and g.id notin st.failedGates:
        filteredQueue.add(g)
    st.readyQueue = filteredQueue

proc pollAndAdvanceL2Gates(ctx: var ParallelRunContext; l2Gates: seq[GateConfig];
                           st: var L2State): bool =
  let prevRunning = st.running
  var nextRunning: seq[RunningGate]
  try:
    nextRunning = pollL2GatesWithTimeout(st.running, l2Gates, L2GateTimeoutMs,
      ctx.changedFiles, ctx.repoRoot, ctx.epoch, ctx.telemetry, ctx.vfs, journal = st.journal)[0]
  except CatchableError:
    # A1: subprocess-poll infrastructure failure. Every in-flight heavy gate still
    # holds allocatedTokens that were never returned on the normal completion path.
    # Restore them all and fail closed with a distinct structured error --
    # never leak the tokens and spin the caller, and never mask the infra failure.
    var held = 0
    for rg in prevRunning:
      st.availableTokens += rg.allocatedTokens
      held += rg.allocatedTokens
    ctx.log.log(&"SCHEDULER_POLL_FAILURE: pollL2GatesWithTimeout raised; " &
            &"restored {prevRunning.len} in-flight heavy gate(s) totaling {held} tokens")
    st.allOk = false
    return true

  for rg in prevRunning:
    var stillActive = false
    for nr in nextRunning:
      if nr.gateIdx == rg.gateIdx:
        stillActive = true
        break
    if not stillActive:
      st.availableTokens += rg.allocatedTokens
      let completedId = l2Gates[rg.gateIdx].id

      if st.journal.isFailed(completedId):
        let completedGate = l2Gates[rg.gateIdx]
        if analyzer.resolveEffectiveSeverity(completedGate) == gsWarn:
          ctx.log.log(&"[GATE-DAG] WARN (non-blocking): {completedGate.name} ({completedId})")
        else:
          st.failedGates.incl(completedId)
          st.allOk = false

      for depId in st.depToGates.getOrDefault(completedId, @[]):
        st.remainingDeps[depId] = max(0, st.remainingDeps.getOrDefault(depId, 1) - 1)
        if st.remainingDeps[depId] == 0 and depId in st.tier1Affected and
           depId notin st.skippedGates and depId notin st.failedGates:
          if depId in st.gateLookup:
            st.readyQueue.add(st.gateLookup[depId])

      if completedId notin st.failedGates:
        var completedSet = initHashSet[string]()
        completedSet.incl(completedId)
        let invalidated = findAffectedByArtifacts(st.artifactTracker, completedSet, l2Gates)
        for invId in invalidated:
          if invId notin st.tier1Affected and invId notin st.skippedGates and
             invId notin st.failedGates and invId notin ctx.reportedGates:
            st.tier1Affected.incl(invId)
            ctx.log.log(&"[GATE-ARTIFACT] Invalidated {invId} (subscribes to artifact produced by {completedId})")
            if invId in st.gateLookup:
              st.remainingDeps[invId] = 0
              st.readyQueue.add(st.gateLookup[invId])

  if st.failedGates.len > 0:
    let prevSkipped = st.skippedGates
    st.skippedGates = propagateFailures(st.dag, st.failedGates)
    for gId in st.skippedGates:
      if gId notin prevSkipped and gId notin st.failedGates and gId in st.tier1Affected:
        ctx.log.log(&"[GATE-DAG] SKIP (upstream failed): {gId}")
        ctx.reports.add(GateReport(id: gId, ok: false, exitCode: -1,
                               category: "SKIPPED",
                               reason: "upstream dependency failed", elapsedMs: 0,
                               failureCategory: fcTransient))
        ctx.reportedGates.incl(gId)
    var filteredQueue: seq[GateConfig]
    for g in st.readyQueue:
      if g.id notin st.skippedGates and g.id notin st.failedGates:
        filteredQueue.add(g)
    st.readyQueue = filteredQueue

  let critPath = st.critPath
  st.readyQueue.sort(proc(a, b: GateConfig): int =
    cmp(critPath.getOrDefault(b.id, 0), critPath.getOrDefault(a.id, 0)))

  st.running = nextRunning
  if st.running.len > 0 and st.readyQueue.len > 0:
    sleep(10)
  false

proc finalizeL2Run(ctx: var ParallelRunContext; l2Gates: seq[GateConfig];
                   st: var L2State): bool =
  garbageCollectOldEpochs()
  flushFileHashCache(ctx.repoRoot)
  memo.gcVerificationReceipts()

  for g in l2Gates:
    if g.id in st.tier1Affected and g.id notin ctx.reportedGates:
      let rec = st.journal.entries.getOrDefault(g.id)
      if g.id in st.failedGates:
        ctx.reports.add(GateReport(id: g.id, ok: false, exitCode: 1,
                               category: "FAIL", reason: rec.failReason,
                               elapsedMs: rec.elapsedMs,
                               failureCategory: rec.failCategory))
      elif g.id in st.skippedGates:
        ctx.reports.add(GateReport(id: g.id, ok: false, exitCode: -1,
                               category: "SKIPPED",
                               reason: "downstream dependency failed", elapsedMs: 0,
                               failureCategory: fcTransient))
        logGate(ctx.telemetry, g.id, "skip", 0, tier = g.tier)
      elif rec.status == grsSuccess:
        ctx.reports.add(GateReport(id: g.id, ok: true, exitCode: 0,
                               category: "PASS", reason: "",
                               elapsedMs: rec.elapsedMs,
                               failureCategory: fcTransient))
      else:
        logError("", &"[GATE] UNKNOWN STATUS for gate {g.id} \u{2014} category not recognized; reporting as FAIL per \u{00a7}0.9")
        ctx.reports.add(GateReport(id: g.id, ok: false, exitCode: 1,
                                category: "FAIL_UNKNOWN_STATUS",
                                reason: "status category not recognized",
                                elapsedMs: 0, failureCategory: fcUnknown))
        st.allOk = false
      ctx.reportedGates.incl(g.id)

  ctx.log.flushSummary()
  flushToDisk(ctx.telemetry)
  printDiagnosticMatrix(ctx.reports)
  # writeTreeReceipt removed -- verification receipt system deleted

  writeAttestationReport(ctx.stageName, ctx.snap, ctx.reports, ctx.repoRoot)

  if st.allOk:
    try:
      let transHash = computeTransitiveHash(ctx.repoRoot)
      if transHash.len > 0:
        var gateResults: Table[string, bool]
        for r in ctx.reports:
          gateResults[r.id] = r.ok
        let buildEnvHash = computeBuildEnvHash(ctx.repoRoot)
        let entry = CasEntry(
          transitiveHash: transHash,
          artifacts: @["bin/axiom"],
          timestamp: epochTime(),
          gateResults: gateResults,
          buildEnvHash: buildEnvHash
        )
        persistCas(entry)
        ctx.log.log(&"[GATE-CAS] Persisted CAS entry: transitiveHash={transHash[0..15]}... ({ctx.reports.len} gates)")
    except CatchableError:
      discard  # axiom:best-effort(ioboundary catch)

  st.allOk

proc runAllGatesParallel*(stage: GateStage; repoRoot: string;
                           maxJobs: int; epoch: int;
                           pushRefs: seq[PushRef] = @[];
                           forCommit: bool = false;
                           updateBaseline: bool = false): bool {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, ExecIOEffect, RootEffect].} =
  var ctx = ParallelRunContext(
    stage: stage, repoRoot: repoRoot, maxJobs: maxJobs, epoch: epoch,
    pushRefs: pushRefs, forCommit: forCommit, updateBaseline: updateBaseline)
  ctx.reports = @[]
  ctx.reportedGates = initHashSet[string]()
  ctx.log = analyzer.initOrchestratorLog()

  ctx.snap = newGitSnapshot()
  # Deterministic change-set: a real commit operates on staged files, while a
  # --dry-run inspects the unstaged working tree (what would be committed next).
  ctx.changedFiles = if forCommit: ctx.snap.stagedFiles else: ctx.snap.unstagedFiles
  ctx.stageName =
    if stage == gsPreCommit: "pre-commit"
    elif stage == gsPrePush: "pre-push"
    elif stage == gsManual: "manual"
    else: "ci"
  ctx.telemetry = initTelemetry(initContext(ctx.stageName, ctx.changedFiles.len, epoch))
  ctx.log.log(&"[GATE] HEAD: {ctx.snap.headShort()}  staged: {ctx.snap.stagedFiles.len}  unstaged: {ctx.snap.unstagedFiles.len}")

  if not isDaemonRunning(repoRoot):
    discard startDaemon(repoRoot)

  var salsaDb = initSalsaMemoDb()
  var symbolRegistry = initSymbolRegistry()
  internAndTrackChanges(repoRoot, ctx.changedFiles, salsaDb, symbolRegistry, ctx.log)
  context.setSalsaDbPtr(addr salsaDb)
  defer: context.setSalsaDbPtr(nil)
  ctx.log.log(&"[SALSA] Initialized: {salsaDb.nodes.len} entries, " &
          &"{salsaDb.dependents.len} dependency edges")

  initFileHashCache(repoRoot)

  ctx.vfs = getOrBuildVfs(repoRoot)
  ctx.log.log(&"[GATE] Merkle VFS: {ctx.vfs.fileCount()} files indexed, root={ctx.vfs.vfsRootHash()[0..15]}...")

  let ruleHashHex = loadRuleHashHex(repoRoot)
  let sel = selectGatesForRun(stage, repoRoot, ctx.changedFiles, epoch, ruleHashHex,
                              ctx.snap.head, ctx.log)

  if sel.active.len == 0:
    ctx.log.log("[GATE] No applicable gates for stage " & $stage)
    writeAttestationReport(ctx.stageName, ctx.snap, ctx.reports, repoRoot)
    return true

  ctx.log.log(&"[GATE] Running {sel.active.len} gate(s) \u{2014} L1={sel.l1Gates.len} sequential, L2={sel.l2Gates.len} parallel (maxJobs={maxJobs})...")

  if not runL1Gates(ctx, sel.l1Gates):
    return false

  if sel.l2Gates.len == 0:
    ctx.log.flushSummary()
    printDiagnosticMatrix(ctx.reports)
    writeAttestationReport(ctx.stageName, ctx.snap, ctx.reports, repoRoot)
    return true

  let planRes = prepareL2Plan(ctx, sel.l2Gates)
  if not planRes.proceed:
    return true

  var st = planRes.st
  initL2Scheduler(ctx, sel.l2Gates, st)

  while st.readyQueue.len > 0 or st.running.len > 0:
    let dispatchRes = dispatchReadyL2Gates(ctx, st)
    if dispatchRes.breakOuter:
      break

    if st.running.len == 0 and st.readyQueue.len == 0 and st.lightBatch.len == 0:
      break

    if st.lightBatch.len > 0:
      runLightGateBatch(ctx, sel.l2Gates, st)

    if pollAndAdvanceL2Gates(ctx, sel.l2Gates, st):
      break

  finalizeL2Run(ctx, sel.l2Gates, st)

# ---------------------------------------------------------------------------
# Exported entry points for gate_hook.nim
# ---------------------------------------------------------------------------
proc runPreCommit*(epoch: int; forCommit: bool = false; updateBaseline: bool = false) {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, ExecIOEffect, RootEffect].} =
  let repoRoot = getCurrentDir()
  let maxJobs = safeParseInt(getAxiomEnv(evJobs, $GlobalMaxTokens)).getOrDefault(GlobalMaxTokens)
  let exitCode = if runAllGatesParallel(gsPreCommit, repoRoot, maxJobs, epoch, forCommit = forCommit,
                                       updateBaseline = updateBaseline): 0 else: 1
  quit(exitCode)

proc runPrePush*(epoch: int; updateBaseline: bool = false) {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, ExecIOEffect, RootEffect].} =
  let repoRoot = getCurrentDir()
  let maxJobs = safeParseInt(getAxiomEnv(evJobs, $GlobalMaxTokens)).getOrDefault(GlobalMaxTokens)
  let exitCode = if runAllGatesParallel(gsPrePush, repoRoot, maxJobs, epoch,
                                         cachedPushRefs, updateBaseline = updateBaseline): 0 else: 1
  quit(exitCode)

proc runCi*(epoch: int; updateBaseline: bool = false) {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, ExecIOEffect, RootEffect].} =
  let repoRoot = getCurrentDir()
  let maxJobs = safeParseInt(getAxiomEnv(evJobs, $GlobalMaxTokens)).getOrDefault(GlobalMaxTokens)
  let ok = runAllGatesParallel(gsAnyCi, repoRoot, maxJobs, epoch, updateBaseline = updateBaseline)
  quit(if ok: 0 else: 1)

proc runPrepareCommitMsg*() =
  if isEmergencyBypass():
    logInfo("", "[AXIOM GUARD] Emergency bypass acknowledged. Must be documented post-hoc.")
  quit(0)

# ---------------------------------------------------------------------------
