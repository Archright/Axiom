import std/[json, os, parseopt, strutils]

const
  ClaimId* = "SPEC-SERDE-ISF64-AP"
  Harness* = "harnesses::c3_documented_iff"
  Features* = "arbitrary_precision"
  ExpectedAssertion* =
    "assertion failed: n.is_f64() == !n.is_i64() && !n.is_u64()"
  ExpectedAssertionFile* = "src/lib.rs"
  ExpectedAssertionLine* = "41"
  ExpectedKani* = "0.68.0"
  ExpectedCbmc* = "6.11.0 (cbmc-6.11.0)"
  ExpectedRustc* = "rustc 1.100.0-nightly (8925ea358 2026-08-20)"
  ExpectedSolver* = "cadical"
  ExpectedSchema* = "1.0"
  ExpectedTarget* = "x86_64-unknown-linux-gnu"
  ExpectedBundleVersion* = "0.68.0"
  ExpectedBundleSha256* =
    "32e2b484d73ede0bbf64a2cf0879c4259422497d8aec4ee67d448de9ae7843d3"
  ExpectedDriverSha256* =
    "a0f84272664e45a6b9f1ad7671c2e20aa4523676fb57f5310c18b0a359278a6d"
  ExpectedToolchain* = "nightly-2026-08-21-x86_64-unknown-linux-gnu"
  ExpectedSubjectPackage* = "serde_json"
  ExpectedSubjectVersion* = "1.0.154"
  ExpectedSubjectChecksum* =
    "e7e9cc8b1b85264074fbcc02a88680c4096b1e47df8f739dceb03bf482f04bd6"
  ExpectedSrcLibRsSha256* =
    "787781748057519862d86da3885419536774bf4b290856f6960f3e7613d3ee0d"
  ExpectedCargoTomlSha256* =
    "4278775c067806042a8ea6adca4c165fc92e066e6b6899c1133c95ddc5cff8bb"
  ExpectedCargoLockSha256* =
    "1d6cfceb777a30a6ea22fcc49db04287b6635066f3e287e7a2470dba7d59600f"
  OverlayRel* = "config/claims/serde_isf64_ap.json"

  # ── #1375 profile (SPEC-SERDE-ENUM-LINE-1375) ──────────────────────────
  EnumLineClaimId* = "SPEC-SERDE-ENUM-LINE-1375"
  EnumLineHarness* = "harnesses::issue_1375_enum_string_drops_position"
  EnumLineFeatures* = ""
  EnumLineExpectedAssertion* = "assertion failed: err.line() == 1"
  EnumLineExpectedAssertionFile* = "src/lib.rs"
  EnumLineExpectedAssertionLine* = "85"
  EnumLineEvidenceSchema* = "axiom.kani-enum-line-1375-evidence.v1"
  EnumLineOverlayRel* = "config/claims/serde_enum_line_1375.json"

  HexChars = {'0'..'9', 'a'..'f'}

  Sha256InitialHash: array[8, uint32] = [
    0x6a09e667'u32, 0xbb67ae85'u32, 0x3c6ef372'u32, 0xa54ff53a'u32,
    0x510e527f'u32, 0x9b05688c'u32, 0x1f83d9ab'u32, 0x5be0cd19'u32
  ]

  Sha256RoundConstants: array[64, uint32] = [
    0x428a2f98'u32, 0x71374491'u32, 0xb5c0fbcf'u32, 0xe9b5dba5'u32,
    0x3956c25b'u32, 0x59f111f1'u32, 0x923f82a4'u32, 0xab1c5ed5'u32,
    0xd807aa98'u32, 0x12835b01'u32, 0x243185be'u32, 0x550c7dc3'u32,
    0x72be5d74'u32, 0x80deb1fe'u32, 0x9bdc06a7'u32, 0xc19bf174'u32,
    0xe49b69c1'u32, 0xefbe4786'u32, 0x0fc19dc6'u32, 0x240ca1cc'u32,
    0x2de92c6f'u32, 0x4a7484aa'u32, 0x5cb0a9dc'u32, 0x76f988da'u32,
    0x983e5152'u32, 0xa831c66d'u32, 0xb00327c8'u32, 0xbf597fc7'u32,
    0xc6e00bf3'u32, 0xd5a79147'u32, 0x06ca6351'u32, 0x14292967'u32,
    0x27b70a85'u32, 0x2e1b2138'u32, 0x4d2c6dfc'u32, 0x53380d13'u32,
    0x650a7354'u32, 0x766a0abb'u32, 0x81c2c92e'u32, 0x92722c85'u32,
    0xa2bfe8a1'u32, 0xa81a664b'u32, 0xc24b8b70'u32, 0xc76c51a3'u32,
    0xd192e819'u32, 0xd6990624'u32, 0xf40e3585'u32, 0x106aa070'u32,
    0x19a4c116'u32, 0x1e376c08'u32, 0x2748774c'u32, 0x34b0bcb5'u32,
    0x391c0cb3'u32, 0x4ed8aa4a'u32, 0x5b9cca4f'u32, 0x682e6ff3'u32,
    0x748f82ee'u32, 0x78a5636f'u32, 0x84c87814'u32, 0x8cc70208'u32,
    0x90befffa'u32, 0xa4506ceb'u32, 0xbef9a3f7'u32, 0xc67178f2'u32
  ]

func rotr32(x: uint32; n: int): uint32 {.raises: [].} =
  (x shr n) or (x shl (32 - n))

func sha256Hex(data: string): string {.raises: [].} =
  var message = data
  let bitLen = uint64(data.len) * 8'u64
  message.add('\x80')
  while (message.len mod 64) != 56:
    message.add('\0')
  for shift in countdown(56, 0, 8):
    message.add(char(int((bitLen shr shift) and 0xff'u64)))

  var hash = Sha256InitialHash
  var schedule: array[64, uint32]
  var offset = 0
  while offset < message.len:
    for i in 0 ..< 16:
      let j = offset + i * 4
      schedule[i] =
        (uint32(uint8(ord(message[j]))) shl 24) or
        (uint32(uint8(ord(message[j + 1]))) shl 16) or
        (uint32(uint8(ord(message[j + 2]))) shl 8) or
        uint32(uint8(ord(message[j + 3])))
    for i in 16 ..< 64:
      let s0 = rotr32(schedule[i - 15], 7) xor
        rotr32(schedule[i - 15], 18) xor (schedule[i - 15] shr 3)
      let s1 = rotr32(schedule[i - 2], 17) xor
        rotr32(schedule[i - 2], 19) xor (schedule[i - 2] shr 10)
      schedule[i] = schedule[i - 16] + s0 + schedule[i - 7] + s1

    var a = hash[0]
    var b = hash[1]
    var c = hash[2]
    var d = hash[3]
    var e = hash[4]
    var f = hash[5]
    var g = hash[6]
    var h = hash[7]
    for i in 0 ..< 64:
      let bigS1 = rotr32(e, 6) xor rotr32(e, 11) xor rotr32(e, 25)
      let ch = (e and f) xor ((not e) and g)
      let t1 = h + bigS1 + ch + Sha256RoundConstants[i] + schedule[i]
      let bigS0 = rotr32(a, 2) xor rotr32(a, 13) xor rotr32(a, 22)
      let maj = (a and b) xor (a and c) xor (b and c)
      let t2 = bigS0 + maj
      h = g
      g = f
      f = e
      e = d + t1
      d = c
      c = b
      b = a
      a = t1 + t2
    hash[0] = hash[0] + a
    hash[1] = hash[1] + b
    hash[2] = hash[2] + c
    hash[3] = hash[3] + d
    hash[4] = hash[4] + e
    hash[5] = hash[5] + f
    hash[6] = hash[6] + g
    hash[7] = hash[7] + h
    offset += 64

  const digits = "0123456789abcdef"
  result = newStringOfCap(64)
  for word in hash:
    for shift in countdown(28, 0, 4):
      result.add(digits[int((word shr shift) and 0xf)])

proc sha256File(path: string): string =
  sha256Hex(readFile(path))

func jObj(node: JsonNode; key: string): JsonNode {.raises: [].} =
  if node.isNil or node.kind != JObject:
    return nil
  let value = node{key}
  if value.isNil or value.kind != JObject:
    return nil
  value

func jArr(node: JsonNode; key: string): JsonNode {.raises: [].} =
  if node.isNil or node.kind != JObject:
    return nil
  let value = node{key}
  if value.isNil or value.kind != JArray:
    return nil
  value

type
  GateProfile = object
    name: string
    claimId: string
    harness: string
    features: string
    expectedAssertion: string
    expectedAssertionFile: string
    expectedAssertionLine: string
    evidenceSchema: string
    overlayRel: string
    srcLibRsSha256: string
    cargoTomlSha256: string
    cargoLockSha256: string

func c3GateProfile(): GateProfile =
  GateProfile(
    name: "c3",
    claimId: ClaimId,
    harness: Harness,
    features: Features,
    expectedAssertion: ExpectedAssertion,
    expectedAssertionFile: ExpectedAssertionFile,
    expectedAssertionLine: ExpectedAssertionLine,
    evidenceSchema: "axiom.kani-c3-evidence.v1",
    overlayRel: OverlayRel,
    srcLibRsSha256: ExpectedSrcLibRsSha256,
    cargoTomlSha256: ExpectedCargoTomlSha256,
    cargoLockSha256: ExpectedCargoLockSha256)

func enumLineGateProfile(): GateProfile =
  GateProfile(
    name: "enum-line-1375",
    claimId: EnumLineClaimId,
    harness: EnumLineHarness,
    features: EnumLineFeatures,
    expectedAssertion: EnumLineExpectedAssertion,
    expectedAssertionFile: EnumLineExpectedAssertionFile,
    expectedAssertionLine: EnumLineExpectedAssertionLine,
    evidenceSchema: EnumLineEvidenceSchema,
    overlayRel: EnumLineOverlayRel,
    srcLibRsSha256: "",
    cargoTomlSha256: "",
    cargoLockSha256: "")

func resolveGateProfile(name: string): GateProfile =
  case name
  of "c3", "":
    c3GateProfile()
  of "enum-line-1375":
    enumLineGateProfile()
  else:
    c3GateProfile()

func jStr(node: JsonNode; key: string): string {.raises: [].} =
  if node.isNil or node.kind != JObject:
    return ""
  let value = node{key}
  if value.isNil or value.kind != JString:
    return ""
  value.getStr()

var activeProfile: GateProfile = c3GateProfile()

func underRoot(path, root: string): bool {.raises: [].} =
  let p = normalizedPath(path)
  let r = normalizedPath(root)
  p == r or p.startsWith(r & $DirSep)

func solverIsCadical(tools: JsonNode): bool {.raises: [].} =
  let solvers = jArr(tools, "solvers")
  if solvers.isNil:
    return false
  for solver in solvers.elems:
    if jStr(solver, "name") == ExpectedSolver:
      return true

proc hasExpectedAssertionCheck(raw: JsonNode): bool {.raises: [].} =
  let results = jArr(jObj(raw, "verification_results"), "results")
  if results.isNil or results.len != 1:
    return false
  let checks = jArr(results.elems[0], "checks")
  if checks.isNil:
    return false
  for check in checks.elems:
    if jStr(check, "status") != "Failure":
      continue
    if jStr(check, "function") != activeProfile.harness:
      continue
    if jStr(check, "description") != activeProfile.expectedAssertion:
      continue
    if jStr(check, "category") != "assertion":
      continue
    let location = jObj(check, "location")
    if jStr(location, "file") == activeProfile.expectedAssertionFile and
       jStr(location, "line") == activeProfile.expectedAssertionLine:
      return true

proc gateFail(message: string) {.noreturn.} =
  stderr.writeLine("KANI_C3_EVIDENCE_GATE: FAIL: " & message)
  quit(1)

proc inputFail(message: string) {.noreturn.} =
  stderr.writeLine("KANI_C3_EVIDENCE_GATE: ERROR: " & message)
  quit(2)

proc usage() {.noreturn.} =
  stderr.writeLine(
    "usage: kani_c3_evidence_gate --repo-root <dir> --state-root <dir> " &
    "--state <ax_proof_state.json> --report <report.json> " &
    "--evidence <evidence.json> " &
    "[--profile c3|enum-line-1375] [--overlay <rel>]")
  quit(2)

proc requireString(node: JsonNode; key, label: string): string =
  if node.isNil or node.kind != JObject:
    gateFail(label & " is not a JSON object")
  let value = node{key}
  if value.isNil or value.kind != JString:
    gateFail(label & "." & key & " missing or not a string")
  value.getStr()

proc eqStr(node: JsonNode; key, expected, label: string) =
  let actual = requireString(node, key, label)
  if actual != expected:
    gateFail(label & "." & key & " expected '" & expected &
      "' got '" & actual & "'")

proc eqInt(node: JsonNode; key: string; expected: int; label: string) =
  if node.isNil or node.kind != JObject:
    gateFail(label & " is not a JSON object")
  let value = node{key}
  if value.isNil or value.kind != JInt:
    gateFail(label & "." & key & " missing or not an integer")
  if value.getInt() != expected:
    gateFail(label & "." & key & " expected " & $expected &
      " got " & $value.getInt())

proc eqBool(node: JsonNode; key: string; expected: bool; label: string) =
  if node.isNil or node.kind != JObject:
    gateFail(label & " is not a JSON object")
  let value = node{key}
  if value.isNil or value.kind != JBool:
    gateFail(label & "." & key & " missing or not a boolean")
  if value.getBool() != expected:
    gateFail(label & "." & key & " expected " & $expected &
      " got " & $value.getBool())

proc requireObject(node: JsonNode; key, label: string): JsonNode =
  let value = jObj(node, key)
  if value.isNil:
    gateFail(label & "." & key & " missing or not an object")
  value

proc requireArray(node: JsonNode; key, label: string): JsonNode =
  let value = jArr(node, key)
  if value.isNil:
    gateFail(label & "." & key & " missing or not an array")
  value

proc requireSha256(value, label: string) =
  if value.len != 64:
    gateFail(label & " is not a 64-character SHA-256")
  for ch in value:
    if ch notin HexChars:
      gateFail(label & " is not lowercase hexadecimal")

proc loadJson(path, label: string): JsonNode =
  if not fileExists(path):
    inputFail(label & " missing: " & path)
  var raw = ""
  try:
    raw = readFile(path)
  except CatchableError as exc:
    inputFail(label & " unreadable: " & exc.msg)
  try:
    result = parseJson(raw)
  except CatchableError as exc:
    inputFail(label & " is not valid JSON: " & exc.msg)
  if result.isNil or result.kind != JObject:
    inputFail(label & " root is not a JSON object")

proc rejectPositiveClaimKeys(doc: JsonNode; label: string) =
  for key in ["certificate", "certificatePath", "certificateSha256",
              "claimCertificate", "proofCertificate"]:
    if not doc.isNil and doc.kind == JObject and doc{key} != nil:
      gateFail(label & " carries positive-claim key '" & key & "'")

proc validateEvidence(evidence: JsonNode) =
  eqStr(evidence, "schemaVersion", activeProfile.evidenceSchema, "evidence")
  eqStr(evidence, "claimId", activeProfile.claimId, "evidence")
  eqStr(evidence, "backend", "kani-cbmc", "evidence")
  eqStr(evidence, "harness", activeProfile.harness, "evidence")
  eqStr(evidence, "features", activeProfile.features, "evidence")
  eqStr(evidence, "canonicalVerdict", "FAIL", "evidence")
  eqStr(evidence, "gateVerdict", "FAIL", "evidence")
  eqBool(evidence, "verificationComplete", false, "evidence")
  eqInt(evidence, "proofFailedCount", 1, "evidence")
  eqInt(evidence, "unitCount", 1, "evidence")
  eqBool(evidence, "zeroFootprint", true, "evidence")
  eqBool(evidence, "formalVerificationComplete", false, "evidence")
  eqStr(evidence, "attributionCeiling", "BUG_SUSPECTED", "evidence")

  let assertion = requireObject(evidence, "expectedAssertion", "evidence")
  eqStr(assertion, "description", activeProfile.expectedAssertion,
    "evidence.expectedAssertion")
  eqStr(assertion, "file", activeProfile.expectedAssertionFile,
    "evidence.expectedAssertion")
  eqInt(assertion, "line", parseInt(activeProfile.expectedAssertionLine),
    "evidence.expectedAssertion")

  let bundle = requireObject(evidence, "bundle", "evidence")
  eqStr(bundle, "version", ExpectedBundleVersion, "evidence.bundle")
  eqStr(bundle, "sha256", ExpectedBundleSha256, "evidence.bundle")
  eqStr(bundle, "driverSha256", ExpectedDriverSha256, "evidence.bundle")
  eqBool(bundle, "verified", true, "evidence.bundle")
  eqStr(bundle, "source", "github-release", "evidence.bundle")

  let toolchain = requireObject(evidence, "toolchain", "evidence")
  eqStr(toolchain, "version", ExpectedToolchain, "evidence.toolchain")

  let subject = requireObject(evidence, "subject", "evidence")
  eqStr(subject, "package", ExpectedSubjectPackage, "evidence.subject")
  eqStr(subject, "version", ExpectedSubjectVersion, "evidence.subject")
  eqStr(subject, "checksum", ExpectedSubjectChecksum, "evidence.subject")

  let instrument = requireObject(evidence, "instrument", "evidence")
  eqStr(instrument, "kani", ExpectedKani, "evidence.instrument")
  eqStr(instrument, "cbmc", ExpectedCbmc, "evidence.instrument")
  eqStr(instrument, "rustc", ExpectedRustc, "evidence.instrument")
  eqStr(instrument, "solver", ExpectedSolver, "evidence.instrument")
  eqStr(instrument, "schema", ExpectedSchema, "evidence.instrument")

  # The harness source hashes are only pinned for the C3 profile; the #1375
  # fixture is a separate checked-in project with its own source bytes.
  if activeProfile.srcLibRsSha256.len > 0:
    let hashes = requireObject(evidence, "harnessHashes", "evidence")
    eqStr(hashes, "srcLibRs", activeProfile.srcLibRsSha256,
      "evidence.harnessHashes")
    eqStr(hashes, "cargoToml", activeProfile.cargoTomlSha256,
      "evidence.harnessHashes")
    eqStr(hashes, "cargoLock", activeProfile.cargoLockSha256,
      "evidence.harnessHashes")

  rejectPositiveClaimKeys(evidence, "evidence")

proc validateRunOutcome(doc: JsonNode; label: string) =
  ## The Kani C3 refutation is a validated expected-assertion failure WITHOUT
  ## a replay-confirmed §2.2 quartet (`findingEvidence` absent): the canonical
  ## basis stays NONE (FAIL is proof-level; DISPROVED requires the
  ## replay-confirmed evidence conjunction). FAIL/NONE is the honest record.
  let outcome = requireObject(doc, "runOutcome", label)
  eqStr(outcome, "verdict", "FAIL", label & ".runOutcome")
  eqStr(outcome, "basis", "NONE", label & ".runOutcome")
  eqStr(outcome, "gateVerdict", "FAIL", label & ".runOutcome")
  eqBool(outcome, "verificationComplete", false, label & ".runOutcome")
  eqBool(outcome, "planComplete", true, label & ".runOutcome")
  eqBool(outcome, "executionComplete", true, label & ".runOutcome")

proc validateAccounting(doc: JsonNode; label: string) =
  let accounting = requireObject(doc, "runAccounting", label)
  eqInt(accounting, "requiredCount", 1, label & ".runAccounting")
  eqInt(accounting, "notRequiredCount", 0, label & ".runAccounting")
  eqInt(accounting, "unresolvedDecisionCount", 0, label & ".runAccounting")
  eqInt(accounting, "satisfiedCount", 0, label & ".runAccounting")
  eqInt(accounting, "unsatisfiedCount", 1, label & ".runAccounting")
  eqInt(accounting, "pendingCount", 0, label & ".runAccounting")
  eqInt(accounting, "contestedCount", 0, label & ".runAccounting")
  eqInt(accounting, "satisfiedByFresh", 0, label & ".runAccounting")
  eqInt(accounting, "satisfiedByReused", 0, label & ".runAccounting")
  eqInt(accounting, "attemptedCount", 1, label & ".runAccounting")
  eqInt(accounting, "notAttemptedCount", 0, label & ".runAccounting")
  eqInt(accounting, "proofFailedCount", 1, label & ".runAccounting")
  eqInt(accounting, "timeoutUnsatCount", 0, label & ".runAccounting")

  let anomalies = requireArray(accounting, "anomalies", label & ".runAccounting")
  if anomalies.len != 0:
    gateFail(label & ".runAccounting.anomalies expected [] got " &
      $anomalies.len & " entries")

  let units = requireArray(accounting, "units", label & ".runAccounting")
  if units.len != 1:
    gateFail(label & ".runAccounting.units expected 1 got " & $units.len)
  let unit = units.elems[0]
  eqStr(unit, "unitId", activeProfile.claimId, label & ".runAccounting.units[0]")
  eqStr(unit, "requirementDecision", "REQUIRED",
    label & ".runAccounting.units[0]")
  eqStr(unit, "verificationOutcome", "UNSATISFIED",
    label & ".runAccounting.units[0]")
  eqStr(unit, "consistency", "CONSISTENT",
    label & ".runAccounting.units[0]")
  eqStr(unit, "executionEvidence", "ATTEMPTED",
    label & ".runAccounting.units[0]")
  eqStr(unit, "satisfactionSource", "NONE",
    label & ".runAccounting.units[0]")

proc validateNodeReports(doc: JsonNode; label: string):
    tuple[rawPath, rawSha, logPath, logSha: string] =
  let nodes = requireArray(doc, "nodeReports", label)
  if nodes.len != 1:
    gateFail(label & ".nodeReports expected 1 got " & $nodes.len)
  let node = nodes.elems[0]
  eqStr(node, "nodeId", activeProfile.claimId, label & ".nodeReports[0]")
  eqStr(node, "status", "failed", label & ".nodeReports[0]")
  eqBool(node, "cacheHit", false, label & ".nodeReports[0]")

  let assertion = requireObject(node, "assertion", label & ".nodeReports[0]")
  eqStr(assertion, "function", activeProfile.harness,
    label & ".nodeReports[0].assertion")
  eqStr(assertion, "status", "Failure", label & ".nodeReports[0].assertion")
  eqStr(assertion, "description", activeProfile.expectedAssertion,
    label & ".nodeReports[0].assertion")
  eqStr(assertion, "category", "assertion",
    label & ".nodeReports[0].assertion")
  let location = requireObject(assertion, "location",
    label & ".nodeReports[0].assertion")
  eqStr(location, "file", activeProfile.expectedAssertionFile,
    label & ".nodeReports[0].assertion.location")
  eqStr(location, "line", activeProfile.expectedAssertionLine,
    label & ".nodeReports[0].assertion.location")

  let raw = requireObject(node, "rawInstrumentEvidence",
    label & ".nodeReports[0]")
  result.rawPath = requireString(raw, "path",
    label & ".nodeReports[0].rawInstrumentEvidence")
  result.rawSha = requireString(raw, "sha256",
    label & ".nodeReports[0].rawInstrumentEvidence")
  result.logPath = requireString(raw, "kaniLogPath",
    label & ".nodeReports[0].rawInstrumentEvidence")
  result.logSha = requireString(raw, "kaniLogSha256",
    label & ".nodeReports[0].rawInstrumentEvidence")
  requireSha256(result.rawSha,
    label & ".nodeReports[0].rawInstrumentEvidence.sha256")
  requireSha256(result.logSha,
    label & ".nodeReports[0].rawInstrumentEvidence.kaniLogSha256")

proc validateSummary(doc: JsonNode; label: string) =
  let summary = requireObject(doc, "summary", label)
  eqInt(summary, "verified", 0, label & ".summary")
  eqInt(summary, "failedCount", 1, label & ".summary")

proc validateRawExport(raw: JsonNode) =
  let metadata = requireObject(raw, "metadata", "raw")
  eqStr(metadata, "version", ExpectedSchema, "raw.metadata")
  eqStr(metadata, "kani_version", ExpectedKani, "raw.metadata")
  eqStr(metadata, "target", ExpectedTarget, "raw.metadata")

  let tools = requireObject(raw, "tools", "raw")
  eqStr(tools, "kani", ExpectedKani, "raw.tools")
  eqStr(tools, "cbmc", ExpectedCbmc, "raw.tools")
  eqStr(tools, "rustc", ExpectedRustc, "raw.tools")
  if not solverIsCadical(tools):
    gateFail("raw.tools.solvers does not report cadical")

  let resultsRoot = requireObject(raw, "verification_results", "raw")
  let summary = requireObject(resultsRoot, "summary", "raw.verification_results")
  eqInt(summary, "failed", 1, "raw.verification_results.summary")
  eqInt(summary, "successful", 0, "raw.verification_results.summary")
  eqInt(summary, "executed", 1, "raw.verification_results.summary")
  let results = requireArray(resultsRoot, "results", "raw.verification_results")
  if results.len != 1:
    gateFail("raw.verification_results.results expected 1 got " & $results.len)
  eqStr(results.elems[0], "status", "Failure",
    "raw.verification_results.results[0]")
  eqStr(results.elems[0], "harness_id", activeProfile.harness,
    "raw.verification_results.results[0]")
  if not hasExpectedAssertionCheck(raw):
    gateFail("raw export lacks the exact assertion at " &
      activeProfile.expectedAssertionFile & ":" &
      activeProfile.expectedAssertionLine)

proc setOption(key, value: string; repoRoot, stateRoot, statePath,
    reportPath, evidencePath, overlayRel, profileName: var string) =
  case key
  of "repo-root":
    repoRoot = value
  of "state-root":
    stateRoot = value
  of "state":
    statePath = value
  of "report":
    reportPath = value
  of "evidence":
    evidencePath = value
  of "overlay":
    overlayRel = value
  of "profile":
    profileName = value
  of "help":
    usage()
  else:
    usage()

proc main() =
  var repoRoot = ""
  var stateRoot = ""
  var statePath = ""
  var reportPath = ""
  var evidencePath = ""
  var overlayRel = ""
  var profileName = ""

  var parser = initOptParser()
  var pending = ""
  while true:
    parser.next()
    case parser.kind
    of cmdEnd:
      break
    of cmdShortOption, cmdLongOption:
      if parser.key == "help":
        usage()
      if parser.val.len > 0:
        setOption(parser.key, parser.val, repoRoot, stateRoot, statePath,
          reportPath, evidencePath, overlayRel, profileName)
      else:
        pending = parser.key
    of cmdArgument:
      if pending.len == 0:
        usage()
      setOption(pending, parser.key, repoRoot, stateRoot, statePath,
        reportPath, evidencePath, overlayRel, profileName)
      pending = ""
  if pending.len > 0:
    usage()

  if profileName.len == 0:
    profileName = "c3"
  activeProfile = resolveGateProfile(profileName)
  if overlayRel.len == 0:
    overlayRel = activeProfile.overlayRel

  if repoRoot.len == 0 or stateRoot.len == 0 or statePath.len == 0 or
     reportPath.len == 0 or evidencePath.len == 0 or overlayRel.len == 0:
    usage()

  let repoAbs = normalizedPath(absolutePath(repoRoot))
  let stateRootAbs = normalizedPath(absolutePath(stateRoot))
  let stateAbs = normalizedPath(absolutePath(statePath))
  let reportAbs = normalizedPath(absolutePath(reportPath))
  let evidenceAbs = normalizedPath(absolutePath(evidencePath))

  if not dirExists(repoAbs):
    inputFail("--repo-root is not a directory: " & repoAbs)
  if not dirExists(stateRootAbs):
    inputFail("--state-root is not a directory: " & stateRootAbs)
  if not underRoot(stateAbs, stateRootAbs):
    gateFail("--state is outside --state-root")
  if not underRoot(reportAbs, stateRootAbs):
    gateFail("--report is outside --state-root")
  if not underRoot(evidenceAbs, stateRootAbs):
    gateFail("--evidence is outside --state-root")
  if overlayRel != activeProfile.overlayRel:
    gateFail("--overlay must be exactly " & activeProfile.overlayRel)

  let evidence = loadJson(evidenceAbs, "evidence")
  let state = loadJson(stateAbs, "state")
  let report = loadJson(reportAbs, "report")

  validateEvidence(evidence)
  eqStr(state, "schemaVersion", "axiom.report.v1", "state")
  eqStr(report, "schemaVersion", "axiom.report.v1", "report")
  validateRunOutcome(state, "state")
  validateRunOutcome(report, "report")
  validateAccounting(state, "state")
  validateAccounting(report, "report")
  validateSummary(state, "state")
  validateSummary(report, "report")
  rejectPositiveClaimKeys(state, "state")
  rejectPositiveClaimKeys(report, "report")

  let stateDigest = requireString(state, "canonicalRunDigest", "state")
  requireSha256(stateDigest, "state.canonicalRunDigest")
  if requireString(report, "canonicalRunDigest", "report") != stateDigest:
    gateFail("report.canonicalRunDigest does not equal state.canonicalRunDigest")

  let stateRaw = validateNodeReports(state, "state")
  let reportRaw = validateNodeReports(report, "report")
  if stateRaw.rawPath != reportRaw.rawPath or
     stateRaw.rawSha != reportRaw.rawSha or
     stateRaw.logPath != reportRaw.logPath or
     stateRaw.logSha != reportRaw.logSha:
    gateFail("state and report rawInstrumentEvidence bindings differ")

  if not isAbsolute(stateRaw.rawPath):
    gateFail("state rawInstrumentEvidence.path is not absolute")
  if not isAbsolute(stateRaw.logPath):
    gateFail("state rawInstrumentEvidence.kaniLogPath is not absolute")
  let rawAbs = normalizedPath(stateRaw.rawPath)
  let logAbs = normalizedPath(stateRaw.logPath)
  if not underRoot(rawAbs, stateRootAbs):
    gateFail("raw instrument export is outside --state-root")
  if not underRoot(logAbs, stateRootAbs):
    gateFail("kani log is outside --state-root")
  if not fileExists(rawAbs):
    inputFail("raw instrument export missing: " & rawAbs)
  if not fileExists(logAbs):
    inputFail("kani log missing: " & logAbs)

  if normalizedPath(requireString(evidence, "statePath", "evidence")) != stateAbs:
    gateFail("evidence.statePath does not equal --state")
  if normalizedPath(requireString(evidence, "rawJsonPath", "evidence")) != rawAbs:
    gateFail("evidence.rawJsonPath does not equal state rawInstrumentEvidence.path")
  if requireString(evidence, "rawJsonSha256", "evidence") != stateRaw.rawSha:
    gateFail("evidence.rawJsonSha256 does not equal state raw sha256")
  if normalizedPath(requireString(evidence, "kaniLogPath", "evidence")) != logAbs:
    gateFail("evidence.kaniLogPath does not equal state kaniLogPath")
  if requireString(evidence, "kaniLogSha256", "evidence") != stateRaw.logSha:
    gateFail("evidence.kaniLogSha256 does not equal state kaniLogSha256")

  let actualRawSha = sha256File(rawAbs)
  if actualRawSha != stateRaw.rawSha:
    gateFail("raw instrument export sha256 mismatch: expected " &
      stateRaw.rawSha & " got " & actualRawSha)
  let actualLogSha = sha256File(logAbs)
  if actualLogSha != stateRaw.logSha:
    gateFail("kani log sha256 mismatch: expected " &
      stateRaw.logSha & " got " & actualLogSha)
  if actualRawSha != sha256File(rawAbs):
    gateFail("raw instrument export is not stable within the validation run")

  let raw = loadJson(rawAbs, "raw instrument export")
  validateRawExport(raw)

  let overlayAbs = normalizedPath(repoAbs / overlayRel)
  if not underRoot(overlayAbs, repoAbs):
    gateFail("claim overlay escapes --repo-root")
  let overlay = loadJson(overlayAbs, "claim overlay")
  eqStr(overlay, "specId", activeProfile.claimId, "overlay")
  eqStr(overlay, "requirementSourceStatus", "recordedDisclaiming", "overlay")
  eqStr(overlay, "attributionCeiling", "BUG_SUSPECTED", "overlay")

  echo "KANI_C3_EVIDENCE_GATE: PASS profile=" & activeProfile.name
  echo "verdict=FAIL gateVerdict=FAIL verificationComplete=false " &
    "required=1 unsatisfied=1 attempted=1 proofFailed=1 anomalies=0"
  echo "subject=" & ExpectedSubjectPackage & " " & ExpectedSubjectVersion &
    " checksum=" & ExpectedSubjectChecksum
  echo "bundle=" & ExpectedBundleSha256
  echo "raw=" & rawAbs & " sha256=" & actualRawSha
  echo "overlay=" & overlayRel

main()