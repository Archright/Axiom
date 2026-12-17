import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}
# axiomIoBoundary

import std/algorithm
import std/os
import std/options
import std/tempfiles
import core/crypto/hash_kernel
from core/proof/proof_integrity import KernelScopeInfo
from core/trusted/scope_identity import CanonicalScopeInput, canonicalScopeDigest
from core/trusted/semantic_profile import SemanticProfileV1Hash
import core/trusted/claim_authority
from core/trusted/assurance_profile import clProved
import verification/obligation/kernel_acceptance_authority
import verification/accounting/run_accounting
import verification/obligation/identity
import verification/canonical_json
import std/json
import std/strutils
import std/tables
import core/types/asi_types
import core/utils/io_utils
import core/json/json_utils
import core/results
import core/telemetry/metrics
import verification/state_manager
import verification/proof_state_projection
import core/axiom_pragmas

## Atomic Write Proof State.
## Convenience wrapper: serialises a JsonNode and writes it atomically to path.
proc atomicWriteProofState*(path: string; content: string): bool {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Atomically writes proof-state JSON to disk. Returns true on success.
  ## Creates parent directory if it does not exist.
  let dir = parentDir(path)
  if dir.len > 0 and not dirExists(dir):
    try:
      discard existsOrCreateDir(dir)
    except CatchableError:
      discard  # axiom:best-effort(ioboundary catch)
  let res = atomicWriteText(path, content)
  res.isOk()

const AttemptReceiptSchema* = "axiom.nim-fresh-attempt.v1"

type
  AttemptLabel* = object
    runId, attempt: string
  AttemptInput = tuple[unitId, sha256: string]
  AttemptWrite = tuple[unitId, commitId, body, journalSha256: string]
  AttemptReceipt* = object
    doc: JsonNode
  AttemptCapture* = ref object
    label: AttemptLabel
    requests, irInputs: seq[AttemptInput]
    writes: seq[AttemptWrite]
    claims: seq[JsonNode]

func attemptLabel*(id, number: string): Result[AttemptLabel, string] {.axiomDecision.} =
  const alnum = Letters + Digits
  if id.len notin 1..80 or id[0] notin alnum or id[^1] notin alnum or
      not id.allCharsInSet(alnum + {'-', '_'}):
    return err("invalid run ID")
  if number.len notin 1..20 or number[0] == '0' or not number.allCharsInSet(Digits):
    return err("invalid run attempt")
  ok(AttemptLabel(runId: id, attempt: number))

func beginAttempt*(label: AttemptLabel): AttemptCapture = AttemptCapture(label: label)

func observeAttemptInput*(capture: AttemptCapture; unitId, bytes: string; ir: bool) =
  let input = (unitId, if bytes.len > 0: sha256Hex(bytes) else: "")
  if ir: capture.irInputs.add(input)
  else: capture.requests.add(input)

func observeAttemptClaim*(capture: AttemptCapture; unitId, sourceDigest: string; claim: VerifiedClaim;
    evidence: Option[CanonicalLeanEvidence]) =
  if claim.outcome == clProved:
    capture.claims.add(%*{"unitId": unitId, "sourceSha256": sourceDigest, "claimId": claim.claimId,
      "outcome": $claim.outcome, "claimEvidenceId": claim.evidenceId,
      "canonicalEvidenceId": (if evidence.isSome: evidence.get.evidenceId else: "")})

func observeAttemptWrite*(capture: AttemptCapture; unitId, commitId, body, journalSha256: string) =
  capture.writes.add((unitId, commitId, body, journalSha256))

func attemptScopeDigest*(scope: KernelScopeInfo): string =
  canonicalScopeDigest(CanonicalScopeInput(kernelSymbols: scope.kernelSymbols,
    kernelExemptSymbols: scope.kernelExemptSymbols, kernelTotal: scope.kernelTotal,
    vksTotal: scope.vksTotal, profileIdentity: SemanticProfileV1Hash,
    protocolVersion: AttemptReceiptSchema))

func attemptReceiptPath*(root: string; label: AttemptLabel): string =
  root / ".axiom" / "runs" / label.runId / (label.attempt & ".json")

func `%`(input: AttemptInput): JsonNode =
  %*{"unitId": input.unitId, "sha256": input.sha256}

func `%`(write: AttemptWrite): JsonNode =
  %*{"unitId": write.unitId, "commitId": write.commitId, "journalSha256": write.journalSha256,
     "body": write.body, "bodySha256": sha256Hex(write.body)}

func renderAttempt(capture: AttemptCapture; selected: seq[string]; scopeDigest: string;
                   run: CanonicalRunResult; subject: JsonNode): string =
  let node = %*{"schema": AttemptReceiptSchema, "runId": capture.label.runId,
    "attempt": capture.label.attempt, "selected": selected, "requests": capture.requests,
    "irInputs": capture.irInputs, "writes": capture.writes, "claims": capture.claims,
    "scopeDigest": scopeDigest, "dispatched": run.executionEvidence.dispatchedPerWave,
    "runAccounting": run.runAccounting.toJson, "runOutcome": run.runOutcome.runOutcomeToJson}
  if subject != nil: node["runSubject"] = subject
  canonicalJsonString(node)

proc publishAttempt*(root: string; capture: AttemptCapture; selected: seq[string];
    scopeDigest: string; run: CanonicalRunResult; subject: JsonNode): Result[string, string] {.
    axiomDecision, axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if capture.isNil or capture.label.runId.len == 0: return err("absent attempt")
  let path = attemptReceiptPath(root, capture.label)
  let dir = path.parentDir
  if not isCanonicalSha256Hex(scopeDigest): return err("unmeasured proof scope")
  let raw = renderAttempt(capture, selected, scopeDigest, run, subject)
  try:
    createDir(dir)
    if expandFilename(dir) != expandFilename(root) / ".axiom" / "runs" / capture.label.runId:
      return err("redirected receipt directory")
    let (file, staging) = createTempFile(".attempt-", ".tmp", dir)
    defer: discard tryRemoveFile(staging)
    block:
      defer: file.close()
      file.write(raw)
      file.flushFile()
    if readFile(staging) != raw: return err("receipt staging read-back mismatch")
    setFilePermissions(staging, {fpUserRead})
    createHardlink(staging, path)
    ok(sha256Hex(raw))
  except CatchableError as e:
    err("attempt publication refused: " & e.msg)

proc loadAttempt*(root: string; label: AttemptLabel; seal: string): Result[AttemptReceipt, string] {.
    axiomDecision, axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if label.runId.len == 0 or not isCanonicalSha256Hex(seal): return err("invalid attempt locator")
  let path = attemptReceiptPath(root, label)
  try:
    if not fileExists(path) or getFileInfo(path).isSpecial or
        expandFilename(path) != attemptReceiptPath(expandFilename(root), label):
      return err("missing or redirected receipt")
    let raw = readFile(path)
    if sha256Hex(raw) != seal: return err("attempt seal mismatch")
    let doc = parseJson(raw)
    if doc.kind != JObject or doc{"schema"}.getStr != AttemptReceiptSchema or
        doc{"runId"}.getStr != label.runId or doc{"attempt"}.getStr != label.attempt or
        canonicalJsonString(doc) != raw:
      return err("receipt identity or canonical form mismatch")
    for field in ["selected", "requests", "irInputs", "claims", "writes", "dispatched"]:
      if doc{field}.isNil or doc{field}.kind != JArray: return err("missing receipt " & field)
    if doc{"runAccounting"}{"satisfiedByReused"}.getInt(-1) != 0:
      return err("attempt accounting is not fresh")
    ok(AttemptReceipt(doc: doc))
  except CatchableError as e:
    err("cannot read selected receipt: " & e.msg)

func matchingUnitRows(rows: JsonNode; unit: string): seq[JsonNode] =
  if rows != nil and rows.kind == JArray:
    for row in rows:
      if row{"unitId"}.getStr == unit: result.add(row)

func selectedWrite*(receipt: AttemptReceipt; unit, rawSource, scopeDigest: string):
    Result[tuple[write: JsonNode, evidenceId: string], string] {.axiomDecision.} =
  let doc = receipt.doc
  if doc.isNil: return err("missing selected receipt")
  if doc{"scopeDigest"}.getStr != scopeDigest: return err("stale proof scope")
  var selected, dispatched = 0
  for id in doc{"selected"}.elems:
    if id.getStr == unit: inc selected
  for wave in doc{"dispatched"}.elems:
    if wave.kind != JArray: return err("invalid dispatch")
    for id in wave:
      if id.getStr == unit: inc dispatched
  if selected != 1 or dispatched != 1: return err("unit not uniquely selected and dispatched")
  let rows = matchingUnitRows(doc{"runAccounting"}{"units"}, unit)
  if rows.len != 1 or rows[0]{"requirementDecision"}.getStr != $rdRequired or
      rows[0]{"verificationOutcome"}.getStr != $voSatisfied or rows[0]{"consistency"}.getStr != $csConsistent or
      rows[0]{"executionEvidence"}.getStr != $eeAttempted or rows[0]{"satisfactionSource"}.getStr != $ssFresh:
    return err("unit lacks a consistent fresh success in final accounting")
  let digest = sha256Hex(rawSource)
  for field in ["requests", "irInputs"]:
    let inputs = matchingUnitRows(doc{field}, unit)
    if inputs.len != 1 or rawSource.len == 0 or inputs[0]{"sha256"}.getStr != digest:
      return err("missing, ambiguous or stale proof input: " & field)
  let claims = matchingUnitRows(doc{"claims"}, unit)
  if claims.len != 1: return err("expected one successful claim; observed " & $claims.len)
  let claim = claims[0]
  if claim{"sourceSha256"}.getStr != digest or claim{"outcome"}.getStr != $clProved or
      not isCanonicalSha256Hex(claim{"claimId"}.getStr) or
      not isCanonicalSha256Hex(claim{"claimEvidenceId"}.getStr) or
      not isCanonicalSha256Hex(claim{"canonicalEvidenceId"}.getStr):
    return err("unbound proof claim")
  let writes = matchingUnitRows(doc{"writes"}, unit)
  if writes.len != 1: return err("expected one issuance; observed " & $writes.len)
  ok((write: writes[0], evidenceId: claim{"canonicalEvidenceId"}.getStr))

## Reconstruct Proof State From Certificates.
## Self-healing fallback: when ax_proof_state.json is missing or corrupt,
## scan the certificate directory and build a minimal valid state object.
## Evidence-only degraded projection (contract G2 / DEBT#429): the canonical
## authority for summary.verified is node outcomes (see
## verification/state_manager). This fallback deduplicates verified certificates
## per modulePath::functionName and marks the result as not VKD-eligible.

type
  ReconstructCounts = object
    verified: int
    pseudoVerified: int
    vacuous: int
    timeout: int
    counterExample: int

proc appendRejectedCertificateEntry(node: JsonNode; label: string;
                                    entries: JsonNode;
                                    counts: var ReconstructCounts): int =
  let modulePath = node.getOrDefault("modulePath").getStr("")
  let functionName = node.getOrDefault("functionName").getStr("")
  let status = node.getOrDefault("status").getStr("")
  let reason = node.getOrDefault("reason").getStr("").toLowerAscii()
  var projectedStatus = ""
  if status == "certPseudoVerified":
    inc counts.pseudoVerified
    projectedStatus = "pseudo_verified"
  elif status == "certRed" or status == "red" or status == "failed":
    if reason.contains("counter"):
      inc counts.counterExample
      projectedStatus = "counter_example_found"
    elif reason.contains("vacuous"):
      inc counts.vacuous
      projectedStatus = "vacuous_contradiction"
    elif reason.contains("timeout"):
      inc counts.timeout
      projectedStatus = "timed_out"
  if projectedStatus.len == 0:
    return 0
  entries.add(%*{
    "nodeId": label,
    "modulePath": modulePath,
    "functionName": functionName,
    "status": projectedStatus,
    "attempted": true,
    "attemptCount": 0
  })
  result = 1

proc collectCertificateEntries(paths: seq[string]; entries: JsonNode;
                               counts: var ReconstructCounts): int {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  var seenVerified = initTable[string, bool]()
  for path in paths:
    let contentRes = readFileOpt(path)
    if contentRes.isErr: continue
    let parsedOpt = parseJsonOpt(contentRes.get())
    if parsedOpt.isNone: continue
    let node = parsedOpt.get()
    if node.kind != JObject: continue
    let modulePath = node.getOrDefault("modulePath").getStr("")
    let functionName = node.getOrDefault("functionName").getStr("")
    if modulePath.len == 0 or functionName.len == 0: continue
    let label = modulePath & "::" & functionName
    if appendRejectedCertificateEntry(node, label, entries, counts) != 0: continue
    let status = node.getOrDefault("status").getStr("")
    let solverMeta = node.getOrDefault("solverMeta")
    let leanVerified = (not solverMeta.isNil and solverMeta.kind == JObject and
                        solverMeta.getOrDefault("leanCompilerVerified").getBool(false))
    let verifiedClass = status == "certGreen" or status == "certVerifiedAxiom" or
                        status == "certLeanVerified" or status == "certDualVerified"
    if not (verifiedClass and leanVerified): continue
    if seenVerified.hasKey(label): continue
    seenVerified[label] = true
    inc counts.verified
    entries.add(%*{
      "nodeId": label,
      "modulePath": modulePath,
      "functionName": functionName,
      "status": certificateStatusToProofStateStatus(status),
      "attempted": true,
      "attemptCount": 0
    })
  result = entries.len

proc reconstructProofStateFromCertificates*(certDir: string; totalSourceFunctions: int): JsonNode {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect]} =
  ## Scans ``certDir/*.json`` and counts genuine lean-verified certificates.
  ## Evidence-only and degraded: deduplicated per modulePath::functionName.
  var counts: ReconstructCounts
  var entries = newJArray()
  var paths: seq[string] = @[]
  try:
    for path in walkPattern(joinPath(certDir, "*.json")):
      paths.add(path)
    paths.sort()
    discard collectCertificateEntries(paths, entries, counts)
  except CatchableError:
    discard  # axiom:best-effort(ioboundary catch)
  let effectiveTotal = max(totalSourceFunctions, 1)
  let asiRatio = initAsiRatio(counts.verified.float / effectiveTotal.float).get(defaultAsiRatio())
  let asiVal = asString(metrics.exportAsiFixed4(asiRatio))
  %*{
    "summary": {
      "totalNodes": entries.len,
      "attemptedNodes": entries.len,
      "verified": counts.verified,
      "counterExamples": counts.counterExample,
      "vacuousContradictions": counts.vacuous,
      "timedOut": counts.timeout,
      "failedCount": 0,
      "unverifiable": 0,
      "pseudoVerified": counts.pseudoVerified,
      "certifiedExempt": 0,
      "unattempted": 0,
      "engineAsiFixed4": asiVal,
      "totalSourceFunctions": totalSourceFunctions
    },
    "entries": entries,
    "reconstructedFromCertificates": true,
    "verifiedProjection": evidenceOnlyProjection,
    "vkdEligible": false
  }

{.pop.}
