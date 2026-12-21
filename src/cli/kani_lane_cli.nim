import core/trusted/layer_declaration
axiomLayer "presentation"
{.push raises: [].}

import std/[json, os, osproc, streams, strutils]

import cli/cli_outcome
import cli/wf_state
import core/crypto/hash_kernel
import core/io/io_utils
import core/json/json_utils
import core/results
import core/trusted/axiom_pragmas
import core/utils/decision_algebra
import verification/accounting/execution_context
import verification/accounting/run_accounting
import verification/obligation/verification_decision_authority

const
  # ── C3 profile (#1374, ADR-0056 contract) ──────────────────────────────
  KaniClaimId* = "SPEC-SERDE-ISF64-AP"
  KaniClaimOverlayPath* = "config/claims/serde_isf64_ap.json"
  KaniC3Harness* = "harnesses::c3_documented_iff"
  KaniWitnessHarness* = "harnesses::c3_witness_2p64"
  KaniC3Feature* = "arbitrary_precision"
  KaniExpectedAssertion* =
    "assertion failed: n.is_f64() == !n.is_i64() && !n.is_u64()"
  KaniExpectedAssertionFile* = "src/lib.rs"
  KaniExpectedAssertionLine* = 41
  # ── #1375 profile (enum unit-variant position drop) ────────────────────
  KaniEnumLineClaimId* = "SPEC-SERDE-ENUM-LINE-1375"
  KaniEnumLineOverlayPath* = "config/claims/serde_enum_line_1375.json"
  KaniEnumLineHarness* =
    "harnesses::issue_1375_enum_string_drops_position"
  KaniEnumLineControlHarness* =
    "harnesses::control_enum_string_yields_zero_position"
  KaniEnumLineExpectedAssertion* = "assertion failed: err.line() == 1"
  KaniEnumLineExpectedAssertionFile* = "src/lib.rs"
  KaniEnumLineExpectedAssertionLine* = 85
  KaniEnumLineEvidenceSchema* = "axiom.kani-enum-line-1375-evidence.v1"
  # ── shared instrument identity ─────────────────────────────────────────
  KaniExpectedVersion* = "0.68.0"
  KaniExpectedTarget* = "x86_64-unknown-linux-gnu"
  KaniExpectedSchema* = "1.0"
  KaniExpectedCbmc* = "6.11.0 (cbmc-6.11.0)"
  KaniExpectedRustc* = "rustc 1.100.0-nightly (8925ea358 2026-08-20)"
  KaniExpectedSerdeVersion* = "1.0.154"
  KaniExpectedSerdeChecksum* =
    "e7e9cc8b1b85264074fbcc02a88680c4096b1e47df8f739dceb03bf482f04bd6"
  KaniBundleVersion* = "0.68.0"
  KaniBundleAsset* = "kani-0.68.0-x86_64-unknown-linux-gnu.tar.gz"
  KaniBundleUrl* = "https://github.com/model-checking/kani/releases/download/" &
    "kani-0.68.0/" & KaniBundleAsset
  KaniBundleSha256* =
    "32e2b484d73ede0bbf64a2cf0879c4259422497d8aec4ee67d448de9ae7843d3"
  KaniDriverName* = "kani-driver"
  KaniCargoShimName* = "cargo-kani"

type
  KaniProfile* = object
    ## One entry in the closed set of admitted Kani refutation profiles. The
    ## lane is open only to that set returned by `admittedKaniProfiles`; an
    ## unknown harness is an invalid invocation, never a silently generalized
    ## lane.
    claimId*: string
    overlayPath*: string
    harness*: string
    controlHarness*: string
    feature*: string          ## "" means: do not pass --features
    expectedAssertion*: string
    expectedAssertionFile*: string
    expectedAssertionLine*: int
    logsSubdir*: string       ## under <state>/logs
    controlLogsSubdir*: string
    evidenceSchema*: string

  KaniLaneCliReport* = object
    outputJson*: string
    logLines*: seq[string]
    exitCode*: int

  KaniBundle = object
    binDir: string
    bundleSha256: string
    driverSha256: string
    toolchainVersion: string
    toolchainPath: string
    verified: bool

  HarnessHashes = object
    source: string
    cargoToml: string
    cargoLock: string

func jStr(node: JsonNode; key: string): string {.raises: [].} =
  if node.isNil or node.kind != JObject:
    return ""
  let value = node{key}
  if value.isNil or value.kind != JString:
    return ""
  value.getStr()

func jInt(node: JsonNode; key: string; fallback: int = -1): int {.raises: [].} =
  if node.isNil or node.kind != JObject:
    return fallback
  let value = node{key}
  if value.isNil or value.kind != JInt:
    return fallback
  value.getInt()

func jBool(node: JsonNode; key: string; fallback: bool = false): bool {.raises: [].} =
  if node.isNil or node.kind != JObject:
    return fallback
  let value = node{key}
  if value.isNil or value.kind != JBool:
    return fallback
  value.getBool()

func c3Profile*(): KaniProfile {.raises: [].} =
  KaniProfile(
    claimId: KaniClaimId,
    overlayPath: KaniClaimOverlayPath,
    harness: KaniC3Harness,
    controlHarness: KaniWitnessHarness,
    feature: KaniC3Feature,
    expectedAssertion: KaniExpectedAssertion,
    expectedAssertionFile: KaniExpectedAssertionFile,
    expectedAssertionLine: KaniExpectedAssertionLine,
    logsSubdir: "kani-c3",
    controlLogsSubdir: "kani-witness",
    evidenceSchema: "axiom.kani-c3-evidence.v1")

func enumLine1375Profile*(): KaniProfile {.raises: [].} =
  KaniProfile(
    claimId: KaniEnumLineClaimId,
    overlayPath: KaniEnumLineOverlayPath,
    harness: KaniEnumLineHarness,
    controlHarness: KaniEnumLineControlHarness,
    feature: "",
    expectedAssertion: KaniEnumLineExpectedAssertion,
    expectedAssertionFile: KaniEnumLineExpectedAssertionFile,
    expectedAssertionLine: KaniEnumLineExpectedAssertionLine,
    logsSubdir: "kani-1375",
    controlLogsSubdir: "kani-1375-control",
    evidenceSchema: KaniEnumLineEvidenceSchema)

func admittedKaniProfiles(): seq[KaniProfile] {.raises: [].} =
  @[c3Profile(), enumLine1375Profile()]

func findKaniProfile*(target: string): tuple[found: bool, profile: KaniProfile]
    {.raises: [].} =
  for profile in admittedKaniProfiles():
    if target == profile.harness or target == profile.controlHarness:
      return (true, profile)
  (false, KaniProfile())

func isControlTarget(profile: KaniProfile; target: string): bool
    {.raises: [].} =
  profile.controlHarness.len > 0 and target == profile.controlHarness

func expectedFeatureText(profile: KaniProfile): string {.raises: [].} =
  if profile.feature.len == 0:
    ""
  else:
    "kani lane requires exactly one feature: " & profile.feature

func validateKaniFeatures*(features: string): string {.raises: [].} =
  var names: seq[string] = @[]
  for part in features.split(','):
    let name = part.strip()
    if name.len > 0:
      names.add(name)
  if names.len != 1 or names[0] != KaniC3Feature:
    return "kani lane requires exactly one feature: " & KaniC3Feature
  ""

func validateProfileFeatures*(profile: KaniProfile; features: string): string
    {.raises: [].} =
  ## A profile with no cargo feature must be invoked without --features; a
  ## profile with a feature requires exactly that one feature.
  var names: seq[string] = @[]
  for part in features.split(','):
    let name = part.strip()
    if name.len > 0:
      names.add(name)
  if profile.feature.len == 0:
    if names.len > 0:
      return "kani lane profile " & profile.claimId &
        " does not take --features (got '" & features & "')"
    return ""
  if names.len != 1 or names[0] != profile.feature:
    return "kani lane requires exactly one feature: " & profile.feature
  ""

type
  KaniLanePaths* = object
    statePath*: string
    logsDir*: string
    targetDir*: string
    jsonPath*: string
    evidencePath*: string
    kaniLogPath*: string

func lanePathsFor(stateRoot: string; profile: KaniProfile;
    target: string): KaniLanePaths {.raises: [].} =
  ## Control runs live in their own state/log tree so a control can never
  ## overwrite the refutation evidence (and vice versa).
  let subdir =
    if isControlTarget(profile, target): profile.controlLogsSubdir
    else: profile.logsSubdir
  let logsDir = stateRoot / "logs" / subdir
  KaniLanePaths(
    statePath:
      (if isControlTarget(profile, target): logsDir / "ax_proof_state.json"
       else: stateRoot / "logs" / "ax_proof_state.json"),
    logsDir: logsDir,
    targetDir: stateRoot / "logs" / (subdir & "-target"),
    jsonPath: logsDir / (if isControlTarget(profile, target):
      "witness-schema.json" else: "c3-schema.json"),
    evidencePath: logsDir / "evidence.json",
    kaniLogPath: logsDir / "kani-output.log")

func lanePaths*(stateRoot, target: string; profile: KaniProfile = KaniProfile()): KaniLanePaths {.raises: [].} =
  var effective = profile
  if effective.harness.len == 0:
    let resolved = findKaniProfile(target)
    effective = if resolved.found: resolved.profile else: c3Profile()
  lanePathsFor(stateRoot, effective, target)

func requireProjectStateRoot*(stateDirValue: string):
    Result[string, CliError] {.raises: [].} =
  let stateDir = stateDirValue.strip()
  if stateDir.len == 0:
    return err(CliError(kind: INVALID_INPUT,
      msg: "[AXIOM] --project requires AXIOM_STATE_DIR (fail-closed, " &
           "§10.3): no state written"))
  ok(stateDir)

func solverIsCadical(tools: JsonNode): bool {.raises: [].} =
  let solvers = tools{"solvers"}
  if solvers.isNil or solvers.kind != JArray:
    return false
  for solver in solvers.elems:
    if jStr(solver, "name") == "cadical":
      return true

func lockField(lockText, key: string): string {.raises: [].} =
  var inPackage = false
  var targetPackage = false
  for line in lockText.splitLines():
    let stripped = line.strip()
    if stripped == "[[package]]":
      inPackage = true
      targetPackage = false
      continue
    if not inPackage:
      continue
    if stripped.startsWith("name = "):
      targetPackage = stripped == "name = \"serde_json\""
      continue
    if targetPackage and stripped.startsWith(key & " = "):
      result = stripped[key.len + 3 .. ^1].strip(chars = {'"', ' '})
      return

func subjectIdentity*(lockText: string): JsonNode {.raises: [].} =
  %*{
    "package": "serde_json",
    "version": lockField(lockText, "version"),
    "checksum": lockField(lockText, "checksum")
  }

func validateLockSubject*(lockText: string): string {.raises: [].} =
  let version = lockField(lockText, "version")
  if version != KaniExpectedSerdeVersion:
    return "Cargo.lock serde_json version mismatch: expected " &
      KaniExpectedSerdeVersion & " got " & version
  let checksum = lockField(lockText, "checksum")
  if checksum != KaniExpectedSerdeChecksum:
    return "Cargo.lock serde_json checksum mismatch: expected " &
      KaniExpectedSerdeChecksum & " got " & checksum
  ""

func instrumentIdentity*(report: JsonNode): JsonNode {.raises: [].} =
  let metadata = report{"metadata"}
  let tools = report{"tools"}
  %*{
    "kani": jStr(metadata, "kani_version"),
    "cbmc": jStr(tools, "cbmc"),
    "rustc": jStr(tools, "rustc"),
    "solver": "cadical",
    "schema": jStr(metadata, "version")
  }

proc captureHarnessHashes(projectAbs: string): HarnessHashes {.
    raises: [CatchableError].} =
  HarnessHashes(
    source: sha256Hex(readFile(projectAbs / "src" / "lib.rs").replace(
      "\r\n", "\n").replace("\r", "\n")),
    cargoToml: sha256Hex(readFile(projectAbs / "Cargo.toml").replace(
      "\r\n", "\n").replace("\r", "\n")),
    cargoLock: sha256Hex(readFile(projectAbs / "Cargo.lock").replace(
      "\r\n", "\n").replace("\r", "\n"))
  )

proc ensureKaniBundle(stateRoot: string; log: var seq[string]):
    Result[KaniBundle, CliError] {.raises: [CatchableError, OSError, Exception],
    axiomDecision.} =
  let cacheRoot = stateRoot / "kani-cache"
  if not dirExists(cacheRoot):
    createDir(cacheRoot)
  let tarballPath = cacheRoot / KaniBundleAsset
  let extractRoot = cacheRoot / "extract" / ("kani-" & KaniBundleVersion)
  if not fileExists(tarballPath):
    let partial = tarballPath & ".part"
    if fileExists(partial):
      removeFile(partial)
    log.add("[AXIOM][kani-lane] bundle-download=" & KaniBundleUrl)
    let download = execCmdEx("timeout 900 curl -sSfL --retry 4 --retry-all-errors " &
      "--retry-delay 2 --retry-max-time 600 --connect-timeout 20 --max-time 300 -o " &
      quoteShell(partial) & " " & quoteShell(KaniBundleUrl))
    if download.exitCode != 0:
      return err(CliError(kind: INTERNAL_ERROR,
        msg: "[AXIOM][kani-lane] bundle download failed: " &
             download.output.strip()))
    moveFile(partial, tarballPath)
  let actualSha = sha256Hex(readFile(tarballPath))
  if actualSha != KaniBundleSha256:
    return err(CliError(kind: INTERNAL_ERROR,
      msg: "[AXIOM][kani-lane] bundle sha256 mismatch: expected " &
           KaniBundleSha256 & " got " & actualSha))
  log.add("[AXIOM][kani-lane] bundle-sha256=" & actualSha & " verified=true")
  let staging = cacheRoot / "extract.tmp"
  if dirExists(staging):
    removeDir(staging)
  createDir(staging)
  createDir(cacheRoot / "extract")
  let extracted = execCmdEx("tar -xzf " & quoteShell(tarballPath) &
    " -C " & quoteShell(staging))
  if extracted.exitCode != 0:
    return err(CliError(kind: INTERNAL_ERROR,
      msg: "[AXIOM][kani-lane] bundle extract failed: " &
           extracted.output.strip()))
  let top = staging / ("kani-" & KaniBundleVersion)
  if not dirExists(top):
    return err(CliError(kind: INTERNAL_ERROR,
      msg: "[AXIOM][kani-lane] bundle archive layout is not kani-" &
           KaniBundleVersion))
  if dirExists(extractRoot):
    removeDir(extractRoot)
  moveDir(top, extractRoot)
  removeDir(staging)
  let binDir = extractRoot / "bin"
  let driverPath = binDir / KaniDriverName
  if not fileExists(driverPath):
    return err(CliError(kind: INTERNAL_ERROR,
      msg: "[AXIOM][kani-lane] verified bundle has no kani driver"))
  let kaniLink = binDir / "kani"
  if not fileExists(kaniLink):
    createSymlink(driverPath, kaniLink)
  if not fileExists(kaniLink):
    return err(CliError(kind: INTERNAL_ERROR,
      msg: "[AXIOM][kani-lane] verified bundle has no kani shim"))
  let cargoKaniLink = binDir / KaniCargoShimName
  if not fileExists(cargoKaniLink):
    createSymlink(driverPath, cargoKaniLink)
  if not fileExists(cargoKaniLink):
    return err(CliError(kind: INTERNAL_ERROR,
      msg: "[AXIOM][kani-lane] verified bundle has no cargo-kani shim"))
  let toolchainVersion =
    readFile(extractRoot / "rust-toolchain-version").strip()
  if toolchainVersion.len == 0:
    return err(CliError(kind: INTERNAL_ERROR,
      msg: "[AXIOM][kani-lane] verified bundle has no rust-toolchain-version"))
  if findExe("rustup").len == 0:
    return err(CliError(kind: INTERNAL_ERROR,
      msg: "[AXIOM][kani-lane] rustup is required for the Kani toolchain"))
  let sysroot = execCmdEx("rustup run " & quoteShell(toolchainVersion) &
    " rustc --print sysroot")
  let toolchainPath = sysroot.output.strip()
  if sysroot.exitCode != 0 or toolchainPath.len == 0 or
     not dirExists(toolchainPath):
    return err(CliError(kind: INTERNAL_ERROR,
      msg: "[AXIOM][kani-lane] Kani toolchain unavailable: " &
           toolchainVersion & ": " & sysroot.output.strip()))
  let toolchainLink = extractRoot / "toolchain"
  if not symlinkExists(toolchainLink):
    createSymlink(toolchainPath, toolchainLink)
  if not fileExists(toolchainLink / "bin" / "rustc"):
    return err(CliError(kind: INTERNAL_ERROR,
      msg: "[AXIOM][kani-lane] Kani toolchain link is incomplete: " &
           toolchainLink))
  let driverSha = sha256Hex(readFile(driverPath))
  log.add("[AXIOM][kani-lane] bundle-driver-sha256=" & driverSha)
  log.add("[AXIOM][kani-lane] bundle-toolchain=" & toolchainVersion)
  ok(KaniBundle(binDir: binDir, bundleSha256: actualSha,
    driverSha256: driverSha, toolchainVersion: toolchainVersion,
    toolchainPath: toolchainPath, verified: true))

func validateEnvelope*(report: JsonNode): string {.raises: [], axiomDecision.} =
  if report.isNil or report.kind != JObject:
    return "kani json root is not an object"
  let metadata = report{"metadata"}
  if jStr(metadata, "version") != KaniExpectedSchema:
    return "unexpected kani json schema version: " & jStr(metadata, "version")
  if jStr(metadata, "kani_version") != KaniExpectedVersion:
    return "unexpected kani version: " & jStr(metadata, "kani_version")
  if jStr(metadata, "target") != KaniExpectedTarget:
    return "unexpected kani target: " & jStr(metadata, "target")
  let tools = report{"tools"}
  if jStr(tools, "kani") != KaniExpectedVersion:
    return "unexpected kani tool identity: " & jStr(tools, "kani")
  if jStr(tools, "cbmc") != KaniExpectedCbmc:
    return "unexpected cbmc identity: " & jStr(tools, "cbmc")
  if jStr(tools, "rustc") != KaniExpectedRustc:
    return "unexpected kani rustc identity: " & jStr(tools, "rustc")
  if not solverIsCadical(tools):
    return "unexpected kani solver: cadical not reported"
  ""

func validateSuccess*(report: JsonNode; target: string): string {.raises: [], axiomDecision.} =
  let envelope = validateEnvelope(report)
  if envelope.len > 0:
    return envelope
  let verification = report{"verification_results"}
  let summary = verification{"summary"}
  if jInt(summary, "failed") != 0:
    return "kani summary.failed != 0"
  if jInt(summary, "successful") != 1:
    return "kani summary.successful != 1"
  if jInt(summary, "executed") != 1:
    return "kani summary.executed != 1"
  let results = verification{"results"}
  if results.isNil or results.kind != JArray or results.len != 1:
    return "kani verification_results.results is not exactly one result"
  let resultNode = results.elems[0]
  if jStr(resultNode, "status") != "Success":
    return "kani result status is not Success"
  if jStr(resultNode, "harness_id") != target:
    return "kani result harness_id mismatch"
  let errors = report{"error_details"}
  if not errors.isNil and errors.kind == JArray:
    for item in errors.elems:
      if jBool(item, "has_errors"):
        return "kani success result carries error_details.has_errors"
      if jStr(item, "error_type").len > 0:
        return "kani success result carries error_details.error_type"
  ""

func validateFailureFor(report: JsonNode; profile: KaniProfile;
    target: string): string {.raises: [], axiomDecision.} =
  let envelope = validateEnvelope(report)
  if envelope.len > 0:
    return envelope
  let verification = report{"verification_results"}
  let summary = verification{"summary"}
  if jInt(summary, "failed") != 1:
    return "kani summary.failed != 1"
  if jInt(summary, "successful") != 0:
    return "kani summary.successful != 0"
  if jInt(summary, "executed") != 1:
    return "kani summary.executed != 1"
  let results = verification{"results"}
  if results.isNil or results.kind != JArray or results.len != 1:
    return "kani verification_results.results is not exactly one result"
  let runResultNode = results.elems[0]
  if jStr(runResultNode, "status") != "Failure":
    return "kani result status is not Failure"
  if jStr(runResultNode, "harness_id") != target:
    return "kani result harness_id mismatch"
  if isControlTarget(profile, target):
    return "a control harness must not be admitted as a refutation"
  let expectedLine = $profile.expectedAssertionLine
  let checks = runResultNode{"checks"}
  var assertionSeen = false
  var locationSeen = false
  var failureCheckCount = 0
  var undeterminedSeen = false
  var unwindFailureSeen = false
  if not checks.isNil and checks.kind == JArray:
    for check in checks.elems:
      let status = jStr(check, "status")
      if status == "Undetermined":
        undeterminedSeen = true
        continue
      if status != "Failure":
        continue
      inc failureCheckCount
      let category = jStr(check, "category")
      if category == "unwind":
        unwindFailureSeen = true
      if jStr(check, "description") == profile.expectedAssertion:
        if jStr(check, "function") != target:
          continue
        assertionSeen = true
        if category != "assertion":
          return "expected check category assertion not found"
        let location = check{"location"}
        if jStr(location, "file") == profile.expectedAssertionFile and
           jStr(location, "line") == expectedLine:
          locationSeen = true
  if undeterminedSeen:
    return "kani refutation carries an Undetermined check"
  if unwindFailureSeen:
    return "kani refutation carries an unwind failure check"
  if failureCheckCount != 1:
    return "kani refutation must carry exactly one failing check (got " &
      $failureCheckCount & ")"
  if not assertionSeen:
    return "expected assertion failure not found"
  if not locationSeen:
    return "expected assertion location " & profile.expectedAssertionFile &
      ":" & expectedLine & " not found"
  let errors = report{"error_details"}
  var errorSeen = false
  if not errors.isNil and errors.kind == JArray:
    for item in errors.elems:
      if jStr(item, "harness_id") != target:
        continue
      if jStr(item, "error_type") != "assertion_failure":
        continue
      if jStr(item, "exit_status") != "properties_failed":
        continue
      if jStr(item, "failed_properties_type") != "PanicsOnly":
        continue
      if jBool(item, "has_errors"):
        errorSeen = true
  if not errorSeen:
    return "expected assertion_failure/PanicsOnly error detail not found"
  let cbmc = report{"cbmc"}
  var solverSeen = false
  if not cbmc.isNil and cbmc.kind == JArray:
    for item in cbmc.elems:
      if jStr(item, "harness_id") == target and
         jStr(item{"configuration"}, "solver") == "cadical":
        solverSeen = true
  if not solverSeen:
    return "expected cbmc cadical configuration not found"
  ""

func validateFailure*(report: JsonNode; target: string;
    profile: KaniProfile = KaniProfile()): string {.raises: [], axiomDecision.} =
  if profile.harness.len > 0:
    return validateFailureFor(report, profile, target)
  let resolved = findKaniProfile(target)
  if not resolved.found:
    return "unsupported --target: " & target
  validateFailureFor(report, resolved.profile, target)

func exactAssertionMetadataFor(report: JsonNode; profile: KaniProfile;
    target: string): JsonNode {.raises: [], axiomDecision.} =
  if report.isNil or report.kind != JObject:
    return nil
  let results = report{"verification_results"}{"results"}
  if results.isNil or results.kind != JArray or results.len != 1:
    return nil
  let checks = results.elems[0]{"checks"}
  if checks.isNil or checks.kind != JArray:
    return nil
  let expectedLine = $profile.expectedAssertionLine
  for check in checks.elems:
    if jStr(check, "status") != "Failure":
      continue
    if jStr(check, "function") != target:
      continue
    if jStr(check, "description") != profile.expectedAssertion:
      continue
    if jStr(check, "category") != "assertion":
      continue
    let location = check{"location"}
    if jStr(location, "file") != profile.expectedAssertionFile or
       jStr(location, "line") != expectedLine:
      continue
    return %*{
      "function": target,
      "status": "Failure",
      "description": profile.expectedAssertion,
      "category": "assertion",
      "location": {
        "file": profile.expectedAssertionFile,
        "line": expectedLine
      }
    }
  nil

func exactAssertionMetadata*(report: JsonNode; target: string;
    profile: KaniProfile = KaniProfile()): JsonNode
    {.raises: [], axiomDecision.} =
  if profile.harness.len > 0:
    return exactAssertionMetadataFor(report, profile, target)
  let resolved = findKaniProfile(target)
  if not resolved.found:
    return nil
  exactAssertionMetadataFor(report, resolved.profile, target)

proc verifyRawKaniEvidence*(evidence: JsonNode):
    tuple[error: string, parsed: JsonNode] {.raises: [].} =
  if evidence.isNil or evidence.kind != JObject:
    return ("raw instrument evidence missing", nil)
  let path = jStr(evidence, "path")
  let sha = jStr(evidence, "sha256")
  let logPath = jStr(evidence, "kaniLogPath")
  let logSha = jStr(evidence, "kaniLogSha256")
  if path.len == 0:
    return ("raw instrument evidence path missing", nil)
  if sha.len == 0:
    return ("raw instrument evidence sha256 missing", nil)
  if logPath.len == 0:
    return ("raw instrument evidence log path missing", nil)
  if logSha.len == 0:
    return ("raw instrument evidence log sha256 missing", nil)
  var raw = ""
  try:
    if not fileExists(path):
      return ("raw kani json not found: " & path, nil)
    raw = readFile(path)
  except CatchableError as e:
    return ("raw kani json unreadable: " & e.msg, nil)
  if sha256Hex(raw) != sha:
    return ("raw kani json sha256 mismatch", nil)
  var logText = ""
  try:
    if not fileExists(logPath):
      return ("raw kani log not found: " & logPath, nil)
    logText = readFile(logPath)
  except CatchableError as e:
    return ("raw kani log unreadable: " & e.msg, nil)
  if sha256Hex(logText) != logSha:
    return ("raw kani log sha256 mismatch", nil)
  var parsed: JsonNode = nil
  try:
    parsed = parseJson(raw)
  except CatchableError as e:
    return ("raw kani json parse failed: " & e.msg, nil)
  let envelope = validateEnvelope(parsed)
  if envelope.len > 0:
    return ("raw instrument identity rejected: " & envelope, nil)
  let stored = evidence{"instrument"}
  if stored.isNil or stored.kind != JObject:
    return ("raw instrument evidence identity missing", nil)
  let observed = instrumentIdentity(parsed)
  for key in ["kani", "cbmc", "rustc", "solver", "schema"]:
    if jStr(stored, key) != jStr(observed, key):
      return ("raw instrument evidence " & key & " mismatch", nil)
  ("", parsed)

proc validateKaniStateRawEvidence*(stateJson: JsonNode): string
    {.raises: [], axiomDecision.} =
  if stateJson.isNil or stateJson.kind != JObject:
    return ""
  let rows = stateJson{"nodeReports"}
  if rows.isNil or rows.kind != JArray:
    return ""
  for row in rows.elems:
    if row.isNil or row.kind != JObject:
      continue
    let nodeId = jStr(row, "nodeId")
    var resolved = findKaniProfile(nodeId)
    if not resolved.found:
      # nodeIds are claim ids, not harnesses: resolve by claimId instead.
      for profile in admittedKaniProfiles():
        if profile.claimId == nodeId:
          resolved = (true, profile)
          break
    if not resolved.found:
      continue
    let evidence = row{"rawInstrumentEvidence"}
    if evidence.isNil or evidence.kind != JObject:
      return "kani claim state is missing rawInstrumentEvidence"
    let verified = verifyRawKaniEvidence(evidence)
    if verified.error.len > 0:
      return verified.error
    let target = jStr(evidence, "harness")
    if target.len == 0:
      return "raw instrument evidence harness missing"
    if target != resolved.profile.harness and
       target != resolved.profile.controlHarness:
      return "raw instrument evidence harness unsupported: " & target
    if jStr(row, "status") == "failed":
      let outcome = validateFailureFor(verified.parsed, resolved.profile, target)
      if outcome.len > 0:
        return "raw instrument outcome rejected: " & outcome
    return ""
  ""

func buildCanonicalStateFor(profile: KaniProfile; status: string;
    reuseContext: ReuseVerificationContext; assertion: JsonNode = nil;
    rawEvidence: JsonNode = nil):
    tuple[runResult: CanonicalRunResult, reportJson: JsonNode] {.raises: [].} =
  let claimId = profile.claimId
  var eligibility = newJObject()
  eligibility[claimId] = %"ogrGenerated"
  var row = newJObject()
  row["nodeId"] = %claimId
  row["status"] = %status
  row["cacheHit"] = %false
  if not assertion.isNil:
    row["assertion"] = assertion
  if not rawEvidence.isNil:
    row["rawInstrumentEvidence"] = rawEvidence
  var rows = newJArray()
  rows.add(row)
  var wave = newJObject()
  wave["nodeReports"] = rows
  wave["summary"] = %*{"totalNodes": 1}
  var waves = @[wave]
  var dispatched = @[@[claimId]]
  var runResult = buildCanonicalRunResult(
    waves, eligibility, dispatched, reuseContext)
  runResult.runOutcome = evaluateRunOutcome(
    runResult.runAccounting, NoObligationProvenance(), false)
  var preRun = newJObject()
  preRun["summary"] = %*{"totalNodes": 1}
  preRun["eligibility"] = eligibility
  preRun["declaredRequired"] = %*[claimId]
  let reportJson = renderLegacyReport(
    runResult, preRun, %*{"scopeObservability": %*{}})
  result = (runResult, reportJson)

func buildCanonicalState*(status: string; reuseContext: ReuseVerificationContext;
    assertion: JsonNode = nil; rawEvidence: JsonNode = nil;
    profile: KaniProfile = KaniProfile()):
    tuple[runResult: CanonicalRunResult, reportJson: JsonNode] {.raises: [].} =
  let effective = if profile.harness.len > 0: profile else: c3Profile()
  buildCanonicalStateFor(effective, status, reuseContext, assertion,
    rawEvidence)

proc persistKaniArtifacts*(statePath, evidencePath: string;
    reportJson, evidence: JsonNode):
    Result[string, CliError] {.raises: [CatchableError], axiomDecision.} =
  let evidenceDir = parentDir(evidencePath)
  let stateDir = parentDir(statePath)
  let tempEvidencePath = evidencePath & ".tmp"
  let stagedStatePath = statePath & ".staged"
  var hadEvidence = false
  var oldEvidence = ""
  try:
    if evidenceDir.len > 0 and not dirExists(evidenceDir):
      createDir(evidenceDir)
    if stateDir.len > 0 and not dirExists(stateDir):
      createDir(stateDir)
    if fileExists(evidencePath):
      hadEvidence = true
      oldEvidence = readFile(evidencePath)
    writeFile(tempEvidencePath, renderJsonMultiline(evidence))
    let staged = persistAxProofState(stagedStatePath, reportJson)
    if staged.isErr():
      if fileExists(tempEvidencePath):
        removeFile(tempEvidencePath)
      if fileExists(stagedStatePath):
        removeFile(stagedStatePath)
      return err(CliError(kind: INTERNAL_ERROR, msg: staged.error))
    let evidenceMove = moveFileOpt(tempEvidencePath, evidencePath)
    if evidenceMove.isErr():
      if fileExists(tempEvidencePath):
        removeFile(tempEvidencePath)
      if fileExists(stagedStatePath):
        removeFile(stagedStatePath)
      return err(CliError(kind: INTERNAL_ERROR,
        msg: "kani evidence commit failed: " & evidenceMove.error))
    let stateMove = moveFileOpt(stagedStatePath, statePath)
    if stateMove.isErr():
      if hadEvidence and oldEvidence.len > 0:
        try:
          writeFile(evidencePath, oldEvidence)
        except CatchableError: # axiom:best-effort(rollback restore is best-effort; the original commit error is returned)
          discard
      elif fileExists(evidencePath):
        removeFile(evidencePath)
      if fileExists(stagedStatePath):
        removeFile(stagedStatePath)
      return err(CliError(kind: INTERNAL_ERROR,
        msg: "kani state commit failed: " & stateMove.error))
  except CatchableError as e:
    if fileExists(tempEvidencePath):
      removeFile(tempEvidencePath)
    if fileExists(stagedStatePath):
      removeFile(stagedStatePath)
    return err(CliError(kind: INTERNAL_ERROR,
      msg: "kani evidence persistence failed: " & e.msg))
  ok(statePath)

func evidenceJsonFor(profile: KaniProfile; target, features, statePath,
    jsonPath, rawSha: string; processExit: int;
    runResult: CanonicalRunResult): JsonNode {.raises: [].} =
  var evidence = newJObject()
  evidence["schemaVersion"] = %profile.evidenceSchema
  evidence["claimId"] = %profile.claimId
  evidence["claimOverlayPath"] = %profile.overlayPath
  evidence["backend"] = %"kani-cbmc"
  evidence["harness"] = %target
  evidence["features"] = %features
  evidence["statePath"] = %statePath
  evidence["rawJsonPath"] = %jsonPath
  evidence["rawJsonSha256"] = %rawSha
  evidence["processExitCode"] = %processExit
  evidence["expectedAssertion"] = %*{
    "description": profile.expectedAssertion,
    "file": profile.expectedAssertionFile,
    "line": profile.expectedAssertionLine
  }
  evidence["canonicalVerdict"] = %($runResult.runOutcome.verdict)
  evidence["gateVerdict"] = %($gateVerdictProjection(runResult.runOutcome))
  evidence["verificationComplete"] = %runResult.runOutcome.verificationComplete
  evidence["proofFailedCount"] = %runResult.runAccounting.proofFailedCount
  evidence["unitCount"] = %runResult.runAccounting.units.len
  result = evidence

func evidenceJson*(target, features, statePath, jsonPath, rawSha: string;
                  processExit: int; runResult: CanonicalRunResult;
                  profile: KaniProfile = KaniProfile()): JsonNode
    {.raises: [].} =
  let effective = if profile.harness.len > 0: profile
    else:
      let resolved = findKaniProfile(target)
      if resolved.found: resolved.profile else: c3Profile()
  evidenceJsonFor(effective, target, features, statePath, jsonPath, rawSha,
    processExit, runResult)

func enrichEvidence(evidence: var JsonNode; bundle: KaniBundle;
    hashes: HarnessHashes; subject, instrument: JsonNode) {.raises: [].} =
  evidence["bundle"] = %*{
    "version": KaniBundleVersion,
    "sha256": bundle.bundleSha256,
    "driverSha256": bundle.driverSha256,
    "verified": bundle.verified,
    "source": "github-release"
  }
  evidence["toolchain"] = %*{
    "version": bundle.toolchainVersion,
    "path": bundle.toolchainPath
  }
  evidence["harnessHashes"] = %*{
    "srcLibRs": hashes.source,
    "cargoToml": hashes.cargoToml,
    "cargoLock": hashes.cargoLock
  }
  evidence["subject"] = subject
  evidence["instrument"] = instrument
  evidence["zeroFootprint"] = %true
  evidence["formalVerificationComplete"] = %false
  evidence["attributionCeiling"] = %"BUG_SUSPECTED"

proc runKaniProcess(projectAbs, jsonPath, target, bundleBin,
    toolchainVersion, feature: string; log: var seq[string]):
    tuple[output: string, exitCode: int, started: bool] {.
    raises: [CatchableError, OSError].} =
  let exe = bundleBin / KaniCargoShimName
  if not fileExists(exe) or not fileExists(bundleBin / KaniDriverName):
    log.add("[AXIOM][kani-lane] verified kani bundle driver unavailable")
    return ("", -1, false)
  let oldPath = getEnv("PATH", "")
  let oldKaniHome = getEnv("KANI_HOME", "")
  let oldRustupToolchain = getEnv("RUSTUP_TOOLCHAIN", "")
  putEnv("PATH", bundleBin & ":" & oldPath)
  putEnv("RUSTUP_TOOLCHAIN", toolchainVersion)
  delEnv("KANI_HOME")
  defer:
    putEnv("PATH", oldPath)
    if oldKaniHome.len > 0:
      putEnv("KANI_HOME", oldKaniHome)
    if oldRustupToolchain.len > 0:
      putEnv("RUSTUP_TOOLCHAIN", oldRustupToolchain)
    else:
      delEnv("RUSTUP_TOOLCHAIN")
  var args = @["kani"]
  if feature.len > 0:
    args.add("--features")
    args.add(feature)
  args.add("--lib")
  args.add("--harness")
  args.add(target)
  args.add("--exact")
  args.add("--output-format")
  args.add("terse")
  args.add("-Z")
  args.add("unstable-options")
  args.add("--export-json")
  args.add(jsonPath)
  log.add("[AXIOM][kani-lane] command: " & exe & " " & args.join(" "))
  var process: Process
  try:
    process = startProcess(exe, workingDir = projectAbs, args = args,
      options = {poStdErrToStdOut, poUsePath})
  except OSError as e:
    log.add("[AXIOM][kani-lane] spawn failed: " & e.msg)
    return ("", -1, false)
  defer: process.close()
  var output = ""
  while not process.outputStream.atEnd:
    output.add(process.outputStream.readLine() & "\n")
  let code = process.waitForExit()
  result = (output, code, true)

func buildKaniRawEvidence(raw, jsonPath, kaniLogPath, kaniLogSha,
    target: string; instrument: JsonNode):
    tuple[rawSha: string, rawEvidence: JsonNode] {.raises: [].} =
  var rawSha = ""
  if raw.len > 0:
    rawSha = sha256Hex(raw)
  let rawEvidence = %*{
    "path": jsonPath,
    "sha256": rawSha,
    "kaniLogPath": kaniLogPath,
    "kaniLogSha256": kaniLogSha,
    "harness": target,
    "instrument": instrument
  }
  (rawSha: rawSha, rawEvidence: rawEvidence)

proc runKaniLaneCli*(projectAbs, stateRoot, target, features: string):
    Result[KaniLaneCliReport, CliError] {.
    raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  var log: seq[string] = @[]
  let resolved = findKaniProfile(target)
  if not resolved.found:
    return err(CliError(kind: INVALID_INPUT,
      msg: "[AXIOM][kani-lane] unsupported --target: " & target &
           " (expected one of the admitted Kani profile harnesses)"))
  let profile = resolved.profile
  let featureError = validateProfileFeatures(profile, features)
  if featureError.len > 0:
    return err(CliError(kind: INVALID_INPUT,
      msg: "[AXIOM][kani-lane] " & featureError))
  let stateRootRes = requireProjectStateRoot(stateRoot)
  if stateRootRes.isErr():
    return err(stateRootRes.error)
  let resolvedStateRoot = stateRootRes.get()
  if not fileExists(projectAbs / "Cargo.toml"):
    return err(CliError(kind: INVALID_INPUT,
      msg: "[AXIOM][kani-lane] --project is not a cargo project: " & projectAbs))
  if not fileExists(projectAbs / "Cargo.lock"):
    return err(CliError(kind: INVALID_INPUT,
      msg: "[AXIOM][kani-lane] Cargo.lock is required: " & projectAbs))
  let lockText = try: readFile(projectAbs / "Cargo.lock")
    except CatchableError as e:
      return err(CliError(kind: INVALID_INPUT,
        msg: "[AXIOM][kani-lane] cannot read Cargo.lock: " & e.msg))
  let lockError = validateLockSubject(lockText)
  if lockError.len > 0:
    return err(CliError(kind: INVALID_INPUT,
      msg: "[AXIOM][kani-lane] " & lockError))
  let beforeHashes = captureHarnessHashes(projectAbs)
  let bundleRes = ensureKaniBundle(resolvedStateRoot, log)
  if bundleRes.isErr():
    return err(bundleRes.error)
  let bundle = bundleRes.get()
  let paths = lanePathsFor(resolvedStateRoot, profile, target)
  if not dirExists(paths.logsDir):
    createDir(paths.logsDir)
  if not dirExists(paths.targetDir):
    createDir(paths.targetDir)
  let jsonPath = paths.jsonPath
  if fileExists(jsonPath):
    removeFile(jsonPath)
  let oldTargetDir = getEnv("CARGO_TARGET_DIR", "")
  putEnv("CARGO_TARGET_DIR", paths.targetDir)
  defer:
    if oldTargetDir.len > 0:
      putEnv("CARGO_TARGET_DIR", oldTargetDir)
    else:
      delEnv("CARGO_TARGET_DIR")
  let run = runKaniProcess(projectAbs, jsonPath, target, bundle.binDir,
    bundle.toolchainVersion, profile.feature, log)
  if not run.started:
    return err(CliError(kind: INVALID_INPUT,
      msg: "[AXIOM][kani-lane] verified kani bundle driver unavailable"))
  let afterHashes = captureHarnessHashes(projectAbs)
  if afterHashes != beforeHashes:
    log.add("[AXIOM][kani-lane] KANI_ZERO_FOOTPRINT=FAIL")
    return err(CliError(kind: INTERNAL_ERROR,
      msg: "[AXIOM][kani-lane] harness source changed during verification"))
  log.add("[AXIOM][kani-lane] KANI_ZERO_FOOTPRINT=OK")
  let kaniLogPath = paths.kaniLogPath
  writeFile(kaniLogPath, run.output)
  let kaniLogSha = sha256Hex(run.output)
  var raw = ""
  if fileExists(jsonPath):
    raw = readFile(jsonPath)
  var failureReason = ""
  var parsed: JsonNode = nil
  if raw.len > 0:
    try:
      parsed = parseJson(raw)
    except CatchableError as e:
      failureReason = "kani json parse failed: " & e.msg
  else:
    failureReason = "kani json export missing"
  let isControl = isControlTarget(profile, target)
  let subject = subjectIdentity(lockText)
  let instrument = if parsed.isNil: newJObject() else: instrumentIdentity(parsed)
  if failureReason.len == 0:
    let envelopeError = validateEnvelope(parsed)
    if envelopeError.len > 0:
      let label = if isControl: "KANI_CONTROL" else: "KANI_C3"
      log.add("[AXIOM][kani-lane] " & label & "=INVALID envelope=" &
        envelopeError)
      return err(CliError(kind: INVALID_INPUT,
        msg: "[AXIOM][kani-lane] " & envelopeError))
    if isControl:
      failureReason = validateSuccess(parsed, target)
    else:
      failureReason = validateFailureFor(parsed, profile, target)
  let (rawSha, rawEvidence) = buildKaniRawEvidence(raw, jsonPath,
    kaniLogPath, kaniLogSha, target, instrument)
  let reuseContext = try: captureReuseVerificationContext()
                     except CatchableError: defaultReuseVerificationContext()
  if failureReason.len == 0 and not isControl:
    let assertion = exactAssertionMetadataFor(parsed, profile, target)
    if assertion.isNil:
      return err(CliError(kind: INTERNAL_ERROR,
        msg: "[AXIOM][kani-lane] exact assertion metadata missing"))
    let built = buildCanonicalStateFor(profile, "failed", reuseContext,
      assertion, rawEvidence)
    if $built.runResult.runOutcome.verdict != "FAIL" or
       built.runResult.runAccounting.proofFailedCount != 1:
      return err(CliError(kind: INTERNAL_ERROR,
        msg: "[AXIOM][kani-lane] VDA did not decide canonical FAIL"))
    var evidence = evidenceJsonFor(profile, target, profile.feature,
      paths.statePath, jsonPath, rawSha, run.exitCode, built.runResult)
    enrichEvidence(evidence, bundle, beforeHashes, subject, instrument)
    evidence["kaniLogPath"] = %kaniLogPath
    evidence["kaniLogSha256"] = %kaniLogSha
    let persisted = persistKaniArtifacts(paths.statePath, paths.evidencePath,
      built.reportJson, evidence)
    if persisted.isErr():
      return err(persisted.error)
    log.add("[AXIOM][kani-lane] KANI_C3=FAIL harness=" & target)
    log.add("[AXIOM][kani-lane] evidence=" & paths.evidencePath)
    log.add("[AXIOM][kani-lane] raw-json=" & jsonPath & " sha256=" & rawSha)
    log.add("[AXIOM][kani-lane] state=" & paths.statePath)
    return ok(KaniLaneCliReport(
      outputJson: renderJsonMultiline(evidence),
      logLines: log,
      exitCode: runExitCode(projectRunOutcome(built.reportJson))))
  if isControl and failureReason.len == 0:
    log.add("[AXIOM][kani-lane] KANI_CONTROL=SUCCESS harness=" & target)
  elif isControl:
    log.add("[AXIOM][kani-lane] KANI_CONTROL=INCONCLUSIVE reason=" & failureReason)
  else:
    log.add("[AXIOM][kani-lane] KANI_C3=INCONCLUSIVE reason=" & failureReason)
  log.add("[AXIOM][kani-lane] process-exit=" & $run.exitCode)
  let built = buildCanonicalStateFor(profile, "unknown", reuseContext, nil,
    rawEvidence)
  var evidence = evidenceJsonFor(profile, target, profile.feature,
    paths.statePath, jsonPath, rawSha, run.exitCode, built.runResult)
  enrichEvidence(evidence, bundle, beforeHashes, subject, instrument)
  evidence["kaniLogPath"] = %kaniLogPath
  evidence["kaniLogSha256"] = %kaniLogSha
  let persisted = persistKaniArtifacts(paths.statePath, paths.evidencePath,
    built.reportJson, evidence)
  if persisted.isErr():
    return err(persisted.error)
  log.add("[AXIOM][kani-lane] evidence=" & paths.evidencePath)
  log.add("[AXIOM][kani-lane] state=" & paths.statePath)
  return ok(KaniLaneCliReport(
    outputJson: renderJsonMultiline(evidence),
    logLines: log,
    exitCode: runExitCode(projectRunOutcome(built.reportJson))))

{.pop.}