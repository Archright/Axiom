{.push raises: [CatchableError].}

import std/[json, os, strutils, times, unittest]
import cli/vkd_sync_cli

const
  ReachableSymbol = "src/core/orchestrator/orchestrator_api.nim::normalizeMaxWorkers"
  UnreachableSymbols = @[
    "src/core/json/json_scan_skip.nim::skipJsonValue",
    "src/core/orchestrator/orchestrator_api.nim::enqueueParallelWorkItem",
    "src/core/orchestrator/orchestrator_topology_worker.nim::calcDynamicTimeoutCore",
    "src/core/orchestrator/orchestrator_topology_worker.nim::clampTimeoutMs",
    "src/core/orchestrator/orchestrator_topology_worker.nim::timeoutDiagnosisForNode",
    "src/core/sorter/sorter_core_index_table.nim::hasVaultEntry",
    "src/core/topology/topology_dependency.nim::proximityScore",
    "src/core/topology/topology_engine.nim::findTopologyMetricIndex",
    "src/core/topology/topology_engine.nim::findTopologyNodeContext",
    "src/core/topology/topology_engine.nim::findTopologySymbolIndex",
    "src/core/trusted/private/ir_to_smt_chunk3.nim::generateOverflowAssertions",
    "src/core/trusted/private/ir_to_smt_chunk3.nim::generateOverflowDefines",
    "src/core/vault/vault_manager_spec.nim::axiomSpecToJsonNode",
    "src/gate/gate_rules_normalization.nim::normalizedEntries",
    "src/verification/analyzer/analyzer_shared_json.nim::firstBoolCore",
    "src/verification/analyzer/analyzer_shared_json.nim::firstIntCore"]

proc ledgerPath(root: string): string =
  root / "build" / "vkd_recovery" / "ledger.json"

proc loadLedger(root: string): JsonNode =
  parseJson(readFile(ledgerPath(root)))

proc writeScope(root: string; symbols: seq[string]) =
  createDir(root / "data")
  writeFile(root / "data" / "verification_scope.lock", $ %*{
    "schema_version": 3,
    "kernel_symbols": %symbols,
    "kernel_exempt_symbols": %[]})

proc writeCert(root, modulePath, functionName, irHash, status, sourceHash: string) =
  let vault = root / "src" / "verification" / "certificates"
  createDir(vault)
  writeFile(vault / "manifest.json", $ %*{
    "entries": %*[{
      "modulePath": modulePath,
      "functionName": functionName,
      "irHash": irHash}]})
  writeFile(vault / (irHash & ".json"), $ %*{
    "modulePath": modulePath,
    "functionName": functionName,
    "status": status,
    "sourceHash": sourceHash,
    "toolchainIdentity": %*{}})

template withState(body: untyped) =
  let root {.inject.} = getTempDir() / ("axiom_vkd_recover_" & $getCurrentProcessId() & "_" & $epochTime())
  createDir(root)
  let previousState = getEnv("AXIOM_STATE_DIR")
  putEnv("AXIOM_STATE_DIR", root)
  try:
    body
  finally:
    if previousState.len > 0:
      putEnv("AXIOM_STATE_DIR", previousState)
    else:
      delEnv("AXIOM_STATE_DIR")
    try:
      removeDir(root)
    except CatchableError:
      discard  # axiom:best-effort(temp state directory cleanup is best-effort)

suite "VKD recover":
  test "classifies every known barrier as UNREACHABLE and exits 0":
    withState:
      writeScope(root, UnreachableSymbols)
      check cmdVkdRecover(@["--max-targets", "0"]) == 0
      let ledger = loadLedger(root)
      check ledger["summary"]["unreachable"].getInt(0) == UnreachableSymbols.len + 1
      check ledger["summary"]["missing"].getInt(0) == 0
      check ledger["summary"]["stale"].getInt(0) == 0
      check ledger["identityDigest"].getStr("").len == 64

  test "a missing reachable certificate is unresolved and exits 1":
    withState:
      writeScope(root, @[ReachableSymbol])
      check cmdVkdRecover(@["--max-targets", "0"]) == 1
      let ledger = loadLedger(root)
      check ledger["summary"]["missing"].getInt(0) == 1
      check ledger["summary"]["unreachable"].getInt(0) == 0

  test "a certGreen certificate with a stale sourceHash is STALE":
    withState:
      writeScope(root, @[ReachableSymbol])
      writeCert(root, "src/core/orchestrator/orchestrator_api.nim",
        "normalizeMaxWorkers", "abc123", "certGreen", "deadbeef")
      check cmdVkdRecover(@["--max-targets", "0"]) == 1
      let ledger = loadLedger(root)
      check ledger["summary"]["stale"].getInt(0) == 1
      check ledger["entries"][0]["classification"].getStr("") == "STALE"
      check ledger["entries"][0]["reason"].getStr("") == "sourceHash mismatch"

  test "a reachable stale safeSpeedup certificate is STALE, not UNREACHABLE":
    withState:
      writeScope(root, @["src/core/orchestrator/orchestrator_vault.nim::safeSpeedupRatioCore"])
      writeCert(root, "src/core/orchestrator/orchestrator_vault.nim",
        "safeSpeedupRatioCore", "def456", "certGreen", "deadbeef")
      check cmdVkdRecover(@["--max-targets", "0"]) == 1
      let ledger = loadLedger(root)
      check ledger["summary"]["unreachable"].getInt(0) == 0
      check ledger["summary"]["stale"].getInt(0) == 1
      check ledger["entries"][0]["classification"].getStr("") == "STALE"

  test "calcDynamicTimeoutCore certZ3Candidate is UNREACHABLE with a truthful reason":
    withState:
      writeScope(root, @["src/core/orchestrator/orchestrator_topology_worker.nim::calcDynamicTimeoutCore"])
      writeCert(root, "src/core/orchestrator/orchestrator_topology_worker.nim",
        "calcDynamicTimeoutCore", "ghi789", "certZ3Candidate", "deadbeef")
      check cmdVkdRecover(@["--max-targets", "0"]) == 0
      let ledger = loadLedger(root)
      check ledger["entries"][0]["classification"].getStr("") == "UNREACHABLE"
      check "certZ3Candidate" in ledger["entries"][0]["reason"].getStr("")
      check "EA_UNSUPPORTED" notin ledger["entries"][0]["reason"].getStr("")

  test "a dangling manifest entry does not hide an actual certificate":
    withState:
      writeScope(root, @[ReachableSymbol])
      writeCert(root, "src/core/orchestrator/orchestrator_api.nim",
        "normalizeMaxWorkers", "abc123", "certGreen", "deadbeef")
      let manifestPath = root / "src" / "verification" / "certificates" / "manifest.json"
      var manifest = parseJson(readFile(manifestPath))
      manifest["entries"].add %*{
        "modulePath": "src/core/orchestrator/orchestrator_api.nim",
        "functionName": "normalizeMaxWorkers",
        "irHash": "deadbeef"}
      writeFile(manifestPath, $manifest)
      check cmdVkdRecover(@["--max-targets", "0"]) == 1
      let ledger = loadLedger(root)
      check ledger["summary"]["stale"].getInt(0) == 1
      check ledger["summary"]["missing"].getInt(0) == 0
      check ledger["entries"][0]["reason"].getStr("") == "sourceHash mismatch"

  test "--update-baseline is rejected under CI without opt-in":
    withState:
      writeScope(root, @[ReachableSymbol])
      let previousCi = getEnv("AXIOM_CI")
      putEnv("AXIOM_CI", "1")
      try:
        check cmdVkdRecover(@["--update-baseline"]) == 3
      finally:
        if previousCi.len > 0:
          putEnv("AXIOM_CI", previousCi)
        else:
          delEnv("AXIOM_CI")

  test "invalid --max-targets is rejected as invalid input":
    check cmdVkdRecover(@["--max-targets", "not-a-number"]) == 3

  test "the identity digest is stable across runs":
    withState:
      writeScope(root, UnreachableSymbols)
      check cmdVkdRecover(@["--max-targets", "0"]) == 0
      let first = loadLedger(root)["identityDigest"].getStr("")
      check cmdVkdRecover(@["--max-targets", "0"]) == 0
      let second = loadLedger(root)["identityDigest"].getStr("")
      check first.len == 64
      check first == second

{.pop.}