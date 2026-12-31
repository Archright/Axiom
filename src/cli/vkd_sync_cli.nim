import core/trusted/layer_declaration
axiomLayer "presentation"
{.push raises: [CatchableError].}
# axiomIoBoundary

## VKD Sync CLI — atomic composite VKD lifecycle command (Phase D2).
##
##   ax vkd sync — atomically: prove (regenerate certs, limit 25, updateLock)
##                 → safe orphan cleanup → baseline update.
##
## Replaces the manual 3-step SOP (prove --limit 25 --update-lock; safe orphan
## cleanup; baseline update) with a single command. Mirrors the exact prove
## entry used by the CLI (`runAxiomEngineCli`) and delegates baseline update to
## `cmdBaselineUpdate` (which respects the monotonic VKD ratchet, ADR-0011).

import std/algorithm
import std/json
import std/os
import std/sets
import std/strutils
import std/tables
import std/times
import core/axiom_pragmas
import core/crypto/hash_kernel
import core/parsers/safe_parsers
import core/proof/source_fingerprint
import core/types/results
import cli/axiom_engine
import cli/baseline_cli
import cli/cli_outcome
import cli/scope_cli
import cli/shared/baseline_snapshot_core
import core/utils/repo_root
import verification/cert_reconcile
import verification/vault_manifest
import verification/certificate_identity
import infrastructure/logging_facade

const
  VkdSyncProveLimit = 25
  VkdRecoverySchemaVersion = "axiom.vkd.recovery.v1"
  VkdRecoveryLedgerDir = "vkd_recovery"
  VkdRecoveryLedgerFileName = "ledger.json"
  VkdRecoveryDefaultMaxTargets = 1
  VkdRecoveryDefaultTimeoutMs = 120000
  VkdRecoveryMaxTargetsLimit = 64
  VkdRecoveryMaxTimeoutMs = 3600000

type
  RecoveryEntry = object
    symbol: string
    modulePath: string
    functionName: string
    classification: string
    reason: string
    certStatus: string
    proofAttempted: bool

  RecoverOptions = object
    maxTargets: int
    timeoutMs: int
    emitJson: bool
    updateBaseline: bool
    help: bool
    valid: bool
    error: string

proc cmdVkdSync*(): int {.raises: [CatchableError, IOEffect], axiomDecision, axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Atomic VKD lifecycle: prove → safe orphan cleanup → baseline update.
  ## Returns 0 on success; non-zero with logged messages on any step failure.
  echo "=== Axiom VKD Sync ==="

  # Step 0a: Regenerate verification_scope.lock BEFORE prove so it stays in
  # sync with the certificate vault across the prove + baseline update cycle.
  # runAxiomEngineCli calls generateAxiomInit internally, but the scope lock
  # must be derived from the compile-time kernel registry here, so we hydrate
  # it explicitly.
  echo "Step 0a: regenerate verification_scope.lock"
  generateAxiomInit()
  let scopeRoot = findRepoRoot()
  let (scopeOk, _) = writeScopeLockFromRegistry(scopeRoot)
  if not scopeOk:
    logError("vkd_sync", "[vkd sync] scope lock generation error")
    return 1
  logInfo("vkd_sync", "[vkd sync] verification_scope.lock regenerated")

  # Step 0b: Write-ahead snapshot of baseline.json for rollback. If a later
  # step fails (e.g. the VKD ratchet rejects the update), we restore this
  # snapshot so certificates/lock written by prove are not left inconsistent
  # with a stale baseline.
  let baselinePath = getCurrentDir() / BaselineDataDir / BaselineFileName
  let baselineSnapshot =
    if fileExists(baselinePath):
      try: readFile(baselinePath)
      except CatchableError: ""
    else: ""

  echo "Step 1/3: prove (limit " & $VkdSyncProveLimit & ", update lock)"
  let proveRes = try:
    runAxiomEngineCli(@["--limit", $VkdSyncProveLimit], updateLock = true)
  except Exception as e:
    logError("vkd_sync", "[vkd sync] prove failed: " & e.msg)
    return 1  # No rollback needed — prove failed, no certs written
  if proveRes.isErr():
    logError("vkd_sync", "[vkd sync] prove failed: " & proveRes.error.msg)
    return proveRes.error.kind.exitCode  # canonical exit code for the failure class

  echo "Step 2/3: orphan check (non-destructive)"
  let manifestPath = getCurrentDir() / ProofVaultDir / "manifest.json"
  var expectedIrHashes: seq[string] = @[]
  try:
    if fileExists(manifestPath):
      let manifest = loadManifest(manifestPath)
      for e in manifest.entries:
        if e.irHash.len > 0:
          expectedIrHashes.add(e.irHash)
  except CatchableError as e:
    logError("vkd_sync", "[vkd sync] failed to read manifest: " & e.msg)
    return 1
  # NOTE: orphan cleanup is deliberately NON-DESTRUCTIVE here. The per-run vault
  # manifest only lists certificates produced by THIS prove batch, so it does not
  # cover the full committed proof set — deleting by that set would destroy
  # committed certificates (integrity hazard). Destructive orphan removal remains
  # available only via the writeCertificates full-rebuild path, which derives the
  # expected set from the complete function list (cert_builder.nim).
  if expectedIrHashes.len == 0:
    logError("vkd_sync", "[vkd sync] manifest empty — skipping orphan check (fail-safe)")
  else:
    logInfo("vkd_sync", "[vkd sync] manifest references " & $expectedIrHashes.len &
      " certificate(s); orphan removal skipped (non-destructive by design)")

  echo "Step 3/3: baseline update"
  let baselineExit = cmdBaselineUpdate()
  if baselineExit != 0:
    # Rollback: restore the write-ahead baseline snapshot so the vault/certificates
    # and lock written by prove are not left inconsistent with a rejected
    # baseline. Full certificate-vault rollback is out of scope for this phase;
    # baseline restoration is the minimum viable consistency restoration.
    if baselineSnapshot.len > 0:
      try:
        writeFile(baselinePath, baselineSnapshot)
        logInfo("vkd_sync", "[vkd sync] baseline.json rolled back to previous state")
      except CatchableError as e:
        logError("vkd_sync", "[vkd sync] rollback of baseline.json failed: " & e.msg)
    logError("vkd_sync", "[vkd sync] baseline update failed with exit code " & $baselineExit &
      " — VKD sync failed, baseline rolled back to previous state")
    return baselineExit

  echo "=== Axiom VKD Sync complete ==="
  result = 0

proc recoveryRoot(): string =
  let explicit = getEnv("AXIOM_STATE_DIR")
  if explicit.len > 0: explicit else: getCurrentDir()

proc splitSymbol(symbol: string): tuple[modulePath, functionName: string] =
  let idx = symbol.rfind("::")
  if idx < 0:
    ("", symbol)
  else:
    (symbol[0 ..< idx], symbol[idx + 2 .. ^1])

proc unreachableReason(symbol: string): string =
  # case-converted: symbol
  result = if symbol in ["hasVaultEntry", "findTopologyNodeContext", "enqueueParallelWorkItem", "skipJsonValue"]:
    "frontier-exclusion: target not in pre-eligibility frontier (vs_vkd1 §2.2-A)"
  elif symbol in ["axiomSpecToJsonNode", "generateOverflowDefines", "generateOverflowAssertions", "findTopologyMetricIndex", "findTopologySymbolIndex", "normalizedEntries", "clampTimeoutMs", "timeoutDiagnosisForNode"]:
    "elNoObligation: nonTrivialObligationCount=0 (vs_vkd1 §2.2-B)"
  elif symbol == "firstIntCore":
    "semantic.unresolved-fact: obligations=1 nonTrivial=1 (vs_vkd1 §2.2-C)"
  elif symbol in ["firstBoolCore", "calcDynamicTimeoutCore"]:
    if symbol == "calcDynamicTimeoutCore":
      "uap-post-entry-no-promotion: certZ3Candidate (Z3-only, not promotion-eligible); node=orchestrationNotVerifiable (vs_vkd1 §2.2-D)"
    else:
      "uap-post-entry-no-promotion: certNoObligation/EA_UNSUPPORTED ckIfStmt (vs_vkd1 §2.2-D)"
  elif symbol == "proximityScore":
    "out-of-scope: PR-E1 recovery excludes proximityScore (owner decision 2026-12-12)"
  else:
    ""

proc loadScopeSymbols(scopePath: string): seq[string] =
  let root = parseJson(readFile(scopePath))
  let kernel = root.getOrDefault("kernel_symbols")
  if kernel.kind != JArray:
    raise newException(ValueError, "verification_scope.lock has no kernel_symbols array")
  var exempt = initHashSet[string]()
  let exemptNode = root.getOrDefault("kernel_exempt_symbols")
  if exemptNode.kind == JArray:
    for e in exemptNode:
      exempt.incl(e.getStr(""))
  for e in kernel:
    let symbol = e.getStr("")
    if symbol.len == 0:
      continue
    if symbol notin exempt:
      result.add(symbol)
  result.sort()

proc normalizeVaultManifest(vaultDir: string) =
  let manifestPath = vaultDir / "manifest.json"
  if not fileExists(manifestPath):
    return
  let root = parseJson(readFile(manifestPath))
  let entries = root.getOrDefault("entries")
  if entries.kind != JArray:
    return
  var changed = false
  for i in 0 ..< entries.len:
    let entry = entries[i]
    if entry.kind != JObject:
      continue
    if not entry.hasKey("solverMethod"):
      entry["solverMethod"] = %"smNone"
      changed = true
    if not entry.hasKey("lastVerifiedAt"):
      entry["lastVerifiedAt"] = %""
      changed = true
  if changed:
    writeFile(manifestPath, pretty(root) & "\n")

proc loadCertIndex(vaultDir: string): Table[string, string] =
  result = initTable[string, string]()
  let manifestPath = vaultDir / "manifest.json"
  if fileExists(manifestPath):
    try:
      let root = parseJson(readFile(manifestPath))
      let entries = root.getOrDefault("entries")
      if entries.kind == JArray:
        for e in entries:
          let modulePath = e.getOrDefault("modulePath").getStr("")
          let functionName = e.getOrDefault("functionName").getStr("")
          let irHash = e.getOrDefault("irHash").getStr("")
          # Vault key (#1731): the row's explicit vaultKey when present, else
          # the composite subject key of the target, else the legacy irHash
          # name for pre-#1731 vaults. The value stored here is the FILENAME
          # STEM used by classifySymbol below (not the body hash).
          let vaultKey =
            if e.getOrDefault("vaultKey").getStr("").len > 0:
              e.getOrDefault("vaultKey").getStr("")
            elif modulePath.len > 0 and functionName.len > 0 and irHash.len > 0:
              certificateVaultKeyForTarget(irHash, modulePath, functionName)
            else: ""
          if modulePath.len > 0 and functionName.len > 0 and irHash.len > 0 and
              vaultKey.len > 0 and
              (fileExists(vaultDir / (vaultKey & ".json")) or
               fileExists(vaultDir / (irHash & ".json"))):
            result[modulePath & "::" & functionName] =
              (if fileExists(vaultDir / (vaultKey & ".json")): vaultKey else: irHash)
    except CatchableError:
      discard  # axiom:best-effort(unreadable or malformed manifest is skipped; the actual certificate scan below supplies the visible set)
  if not dirExists(vaultDir):
    return
  var actual = initTable[string, string]()
  for kind, path in walkDir(vaultDir):
    if kind != pcFile or not path.endsWith(".json"):
      continue
    try:
      let node = parseJson(readFile(path))
      if node.kind != JObject:
        continue
      let modulePath = node.getOrDefault("modulePath").getStr("")
      let functionName = node.getOrDefault("functionName").getStr("")
      if modulePath.len == 0 or functionName.len == 0:
        continue
      let fileStem = path.extractFilename().changeFileExt("")
      if fileStem.len == 0:
        continue
      let key = modulePath & "::" & functionName
      let vaultKey =
        if fileStem == node.getOrDefault("irHash").getStr(""): fileStem
        else: certificateVaultKey(node)
      if vaultKey.len == 0:
        continue
      if not actual.hasKey(key) or vaultKey < actual[key]:
        actual[key] = vaultKey
    except CatchableError:
      discard  # axiom:best-effort(unreadable or malformed certificate file is skipped from the informational scan)
  for key, irHash in actual:
    if not result.hasKey(key):
      result[key] = irHash

proc certSourceHashCurrent(cert: JsonNode; projectRoot: string): bool =
  let recorded = cert.getOrDefault("sourceHash").getStr("")
  let modulePath = cert.getOrDefault("modulePath").getStr("")
  if recorded.len == 0 or modulePath.len == 0:
    return false
  let sourcePath =
    if isAbsolute(modulePath): modulePath
    else: projectRoot / modulePath
  if not fileExists(sourcePath):
    return false
  try:
    result = computeStableSourceFingerprint(readFile(sourcePath)) == recorded
  except CatchableError:
    result = false

proc classifySymbol(symbol: string; certIndex: Table[string, string];
    vaultDir, projectRoot: string): RecoveryEntry =
  let (modulePath, functionName) = splitSymbol(symbol)
  result = RecoveryEntry(
    symbol: symbol,
    modulePath: modulePath,
    functionName: functionName,
    classification: "MISSING",
    reason: "no certificate in reference vault",
    certStatus: "missing",
    proofAttempted: false)
  let irHash = certIndex.getOrDefault(symbol)
  if irHash.len == 0:
    let barrier = unreachableReason(functionName)
    if barrier.len > 0:
      result.classification = "UNREACHABLE"
      result.reason = barrier
    return
  let certPath = vaultDir / (irHash & ".json")
  if not fileExists(certPath):
    let barrier = unreachableReason(functionName)
    if barrier.len > 0:
      result.classification = "UNREACHABLE"
      result.reason = barrier
    return
  let cert = parseJson(readFile(certPath))
  result.certStatus = cert.getOrDefault("status").getStr("unknown")
  let sourceCurrent = certSourceHashCurrent(cert, projectRoot)
  let toolchainCurrent =
    toolchainIdentityMatchesPin(cert.getOrDefault("toolchainIdentity"))
  if result.certStatus == "certGreen" and sourceCurrent and toolchainCurrent:
    result.classification = "ADMITTED"
    result.reason = "certGreen with current sourceHash and toolchain pin"
    return
  let barrier = unreachableReason(functionName)
  if barrier.len > 0:
    result.classification = "UNREACHABLE"
    result.reason = barrier & "; certStatus=" & result.certStatus
    return
  result.classification = "STALE"
  if result.certStatus != "certGreen":
    result.reason = "status " & result.certStatus & " is not certGreen"
  elif not sourceCurrent:
    result.reason = "sourceHash mismatch"
  else:
    result.reason = "toolchain pin mismatch"

proc classifyAll(symbols: seq[string]; vaultDir, projectRoot: string): seq[RecoveryEntry] =
  let certIndex = loadCertIndex(vaultDir)
  for symbol in symbols:
    result.add(classifySymbol(symbol, certIndex, vaultDir, projectRoot))

proc runRecoveryProof(entry: RecoveryEntry; stateRoot, vaultDir: string; timeoutMs: int): tuple[ok: bool, reason: string] {.raises: [CatchableError, IOEffect].} =
  let previousVault = getEnv("AXIOM_PROVE_VAULT_DIR")
  let previousState = getEnv("AXIOM_STATE_DIR")
  putEnv("AXIOM_PROVE_VAULT_DIR", vaultDir)
  putEnv("AXIOM_STATE_DIR", stateRoot)
  defer:
    if previousVault.len > 0:
      putEnv("AXIOM_PROVE_VAULT_DIR", previousVault)
    else:
      delEnv("AXIOM_PROVE_VAULT_DIR")
    if previousState.len > 0:
      putEnv("AXIOM_STATE_DIR", previousState)
    else:
      delEnv("AXIOM_STATE_DIR")
  var args = @["--fresh", "--target", entry.functionName, "--limit", "1"]
  if timeoutMs > 0:
    args.add("--smt-timeout")
    args.add($timeoutMs)
  try:
    let proofRes = runAxiomEngineCli(args)
    if proofRes.isErr():
      return (false, "engine: " & proofRes.error.msg)
    let report = proofRes.get()
    if report.exitCode != 0:
      return (false, "engine exit " & $report.exitCode)
    (true, "")
  except Exception as e:
    (false, "engine exception: " & e.msg)

proc isResolved(classification: string): bool =
  classification in ["ADMITTED", "RECOVERED", "UNREACHABLE"]

proc ledgerJson(entries: seq[RecoveryEntry]): JsonNode =
  var sortedEntries = entries
  sortedEntries.sort(proc(a, b: RecoveryEntry): int = cmp(a.symbol, b.symbol))
  var entryNodes = newJArray()
  var admitted = 0
  var recovered = 0
  var stale = 0
  var missing = 0
  var unreachable = 0
  var unresolved = 0
  for entry in sortedEntries:
    # case-converted: entry.classification
    if entry.classification == "ADMITTED": inc admitted
    elif entry.classification == "RECOVERED": inc recovered
    elif entry.classification == "STALE": inc stale
    elif entry.classification == "MISSING": inc missing
    elif entry.classification == "UNREACHABLE": inc unreachable
    else: inc unresolved
    entryNodes.add(%*{
      "symbol": entry.symbol,
      "modulePath": entry.modulePath,
      "functionName": entry.functionName,
      "classification": entry.classification,
      "reason": entry.reason,
      "certStatus": entry.certStatus,
      "proofAttempted": entry.proofAttempted})
  let summary = %*{
    "admitted": admitted,
    "recovered": recovered,
    "stale": stale,
    "missing": missing,
    "unreachable": unreachable,
    "unresolved": unresolved,
    "total": sortedEntries.len}
  let identity = %*{
    "entries": entryNodes,
    "schemaVersion": VkdRecoverySchemaVersion,
    "summary": summary}
  result = %*{
    "schemaVersion": VkdRecoverySchemaVersion,
    "generatedAt": now().utc.format("yyyy-MM-dd'T'HH:mm:ss'Z'"),
    "identityDigest": sha256Hex($identity),
    "entries": entryNodes,
    "summary": summary}

proc parseRecoverArgs(args: seq[string]): RecoverOptions =
  result.maxTargets = VkdRecoveryDefaultMaxTargets
  result.timeoutMs = VkdRecoveryDefaultTimeoutMs
  result.valid = true
  var i = 0
  while i < args.len:
    let arg = args[i]
    # case-converted: arg
    if arg in ["--help", "-h"]:
      result.help = true
    elif arg == "--json":
      result.emitJson = true
    elif arg == "--update-baseline":
      result.updateBaseline = true
    elif arg == "--max-targets":
      if i + 1 >= args.len:
        result.valid = false
        result.error = "--max-targets requires a value"
        return
      let parsedMaxTargets = strictParseInt(args[i + 1])
      if parsedMaxTargets.isErr():
        result.valid = false
        result.error = "--max-targets must be an integer"
        return
      result.maxTargets = parsedMaxTargets.get()
      if result.maxTargets < 0 or result.maxTargets > VkdRecoveryMaxTargetsLimit:
        result.valid = false
        result.error = "--max-targets must be between 0 and " & $VkdRecoveryMaxTargetsLimit
        return
      inc i
    elif arg == "--timeout":
      if i + 1 >= args.len:
        result.valid = false
        result.error = "--timeout requires a value"
        return
      let parsedTimeout = strictParseInt(args[i + 1])
      if parsedTimeout.isErr():
        result.valid = false
        result.error = "--timeout must be an integer"
        return
      result.timeoutMs = parsedTimeout.get()
      if result.timeoutMs < 0 or result.timeoutMs > VkdRecoveryMaxTimeoutMs:
        result.valid = false
        result.error = "--timeout must be between 0 and " & $VkdRecoveryMaxTimeoutMs
        return
      inc i
    else:
      result.valid = false
      result.error = "unknown argument: " & arg
      return
    inc i

proc vkdRecoverUsage() =
  echo "Usage: ax vkd recover [--max-targets N] [--timeout MS] [--json] [--update-baseline]"
  echo "  --max-targets N     re-prove at most N stale/missing reachable targets (default 1)"
  echo "  --timeout MS        solver timeout per target in ms (default 120000, 0 = engine default)"
  echo "  --json              print the deterministic recovery ledger to stdout"
  echo "  --update-baseline   update data/baseline.json after every target is resolved"

proc cmdVkdRecover*(args: seq[string]): int {.raises: [CatchableError, IOEffect], axiomDecision, axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let options = parseRecoverArgs(args)
  if options.help:
    vkdRecoverUsage()
    return 0
  if not options.valid:
    echo "error: " & options.error
    vkdRecoverUsage()
    return 3
  if options.updateBaseline and getEnv("AXIOM_CI") == "1" and
      getEnv("AXIOM_RECOVER_ALLOW_BASELINE") != "1":
    echo "error: --update-baseline is rejected under CI; set AXIOM_RECOVER_ALLOW_BASELINE=1 to opt in"
    return 3

  let stateRoot = absolutePath(recoveryRoot())
  let projectRoot = findRepoRoot()
  let scopePath = stateRoot / BaselineDataDir / "verification_scope.lock"
  let vaultDir = stateRoot / ProofVaultDir
  let baselinePath = stateRoot / BaselineDataDir / BaselineFileName
  let ledgerDir = stateRoot / "build" / VkdRecoveryLedgerDir
  let ledgerPath = ledgerDir / VkdRecoveryLedgerFileName

  if not fileExists(scopePath):
    echo "error: missing " & scopePath
    return 3

  var entries: seq[RecoveryEntry]
  try:
    let symbols = loadScopeSymbols(scopePath)
    if symbols.len == 0:
      echo "error: verification_scope.lock has no in-scope symbols"
      return 3
    entries = classifyAll(symbols, vaultDir, projectRoot)
  except CatchableError as e:
    logError("vkd_recover", "[vkd recover] invalid input: " & e.msg)
    return 3

  if options.maxTargets > 0:
    var hasProvable = false
    for entry in entries:
      if entry.classification in ["STALE", "MISSING"]:
        hasProvable = true
        break
    if hasProvable:
      try:
        normalizeVaultManifest(vaultDir)
      except CatchableError as e:
        logError("vkd_recover", "[vkd recover] manifest normalization failed: " & e.msg)
        return 2

  var attempted = 0
  for entry in entries.mitems:
    if entry.classification notin ["STALE", "MISSING"]:
      continue
    if attempted >= options.maxTargets:
      break
    inc attempted
    entry.proofAttempted = true
    let (proofOk, proofReason) = runRecoveryProof(entry, stateRoot, vaultDir, options.timeoutMs)
    if not proofOk:
      entry.classification = "UNRESOLVED"
      entry.reason = proofReason
      continue
    try:
      let after = classifySymbol(entry.symbol, loadCertIndex(vaultDir), vaultDir, projectRoot)
      entry.certStatus = after.certStatus
      if after.classification == "ADMITTED":
        entry.classification = "RECOVERED"
        entry.reason = "re-proved: " & after.reason
      else:
        entry.classification = "UNRESOLVED"
        entry.reason = "proof completed but certificate is not admitted: " & after.reason
    except CatchableError as e:
      entry.classification = "UNRESOLVED"
      entry.reason = "post-proof classification failed: " & e.msg

  let ledger = ledgerJson(entries)
  try:
    createDir(ledgerDir)
    writeFile(ledgerPath, $ledger & "\n")
  except CatchableError as e:
    logError("vkd_recover", "[vkd recover] ledger write failed: " & e.msg)
    return 2

  if options.emitJson:
    echo $ledger
  else:
    for entry in entries:
      echo "[" & entry.classification & "] " & entry.symbol & " — " & entry.reason
    let summary = ledger.getOrDefault("summary")
    echo "summary: admitted=" & $summary.getOrDefault("admitted").getInt(0) &
      " recovered=" & $summary.getOrDefault("recovered").getInt(0) &
      " stale=" & $summary.getOrDefault("stale").getInt(0) &
      " missing=" & $summary.getOrDefault("missing").getInt(0) &
      " unreachable=" & $summary.getOrDefault("unreachable").getInt(0) &
      " unresolved=" & $summary.getOrDefault("unresolved").getInt(0)
    echo "ledger: " & ledgerPath

  var allResolved = true
  for entry in entries:
    if not isResolved(entry.classification):
      allResolved = false
      break
  if not allResolved:
    return 1

  if options.updateBaseline:
    let baselineSnapshot =
      if fileExists(baselinePath):
        try: readFile(baselinePath)
        except CatchableError: ""
      else: ""
    let previousCwd = getCurrentDir()
    let previousState = getEnv("AXIOM_STATE_DIR")
    var baselineExit = 1
    try:
      putEnv("AXIOM_STATE_DIR", stateRoot)
      setCurrentDir(stateRoot)
      baselineExit = cmdBaselineUpdate()
    except CatchableError as e:
      logError("vkd_recover", "[vkd recover] baseline update failed: " & e.msg)
    finally:
      setCurrentDir(previousCwd)
      if previousState.len > 0:
        putEnv("AXIOM_STATE_DIR", previousState)
      else:
        delEnv("AXIOM_STATE_DIR")
    if baselineExit != 0:
      if baselineSnapshot.len > 0:
        try:
          writeFile(baselinePath, baselineSnapshot)
          logInfo("vkd_recover", "[vkd recover] baseline.json rolled back to previous state")
        except CatchableError as e:
          logError("vkd_recover", "[vkd recover] rollback of baseline.json failed: " & e.msg)
      logError("vkd_recover", "[vkd recover] baseline update failed with exit code " & $baselineExit)
      return baselineExit

  result = 0

proc runVkdCli*(args: seq[string]): int {.raises: [CatchableError, IOEffect], axiomDecision, axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let cmd = if args.len > 0: args[0] else: ""
  # case-converted: cmd
  if cmd == "sync":
    result = cmdVkdSync()
  elif cmd == "recover":
    let rest = if args.len > 1: args[1 .. ^1] else: @[]
    result = cmdVkdRecover(rest)
  else:
    echo "Usage: ax vkd <sync|recover>"
    echo "  sync     prove (limit 25, update lock) → safe orphan cleanup → baseline update"
    echo "  recover  classify VKD certificates and re-prove stale/missing reachable targets"
    result = 1

{.pop.}
