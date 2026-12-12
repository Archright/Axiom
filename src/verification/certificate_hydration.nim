## Certificate Hydration — Content-Addressed Proof Hydration (Phase 1)
##
## Scans certificate directories and determines which certificates are
## eligible for content-addressed hydration. The hydration check ensures:
##   1. Certificate status is certGreen or certVerifiedAxiom
##   2. A winning strategy is recorded
##   3. Lean compiler verification passed
##   4. Source hash matches the current source code fingerprint
##   5. Transitive fingerprint matches the current dependency closure
##
## Dependency logic (transitive deps, loop driving) lives in loop_driver;
## this module provides the per-node hydration decision only.

import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}

import std/json except parseJson
import std/os
import std/options
import std/tables
import std/algorithm
import std/strutils
import core/crypto/hash_kernel
import core/function_verification_summary
import core/json/json_utils
import core/proof/source_fingerprint
import core/sorter/sorter_core
import core/orchestrator/orchestrator_request_types
import core/orchestrator/orchestrator_report_types
import core/results
import core/utils/io_utils
import verification/accounting/run_accounting
import verification/certificate_identity
import verification/obligation/identity
export identity.WorkUnitIdentity
export run_accounting.ReuseVerificationContext, run_accounting.defaultReuseVerificationContext
# axiomIoBoundary
import core/axiom_pragmas

type
  CertificateArtifactEvidence* = object
    ## Evidence read back from a certificate artifact that was just written.
    ## `verified` is the terminal-verified predicate (Lean-backed green/axiom
    ## status), NOT mere file existence or parse success.
    status*: string
    leanCompilerVerified*: bool
    verified*: bool

  CertificateHydrationRecord* = object
    ## Value type holding the minimal fields needed for hydration decisions.
    modulePath*: string
    functionName*: string
    sourceHash*: string
    transitiveFingerprint*: string
    fingerprint*: string
    status*: string
    winningStrategy*: string
    leanCompilerVerified*: bool
    certificatePath*: string
    trustCommitId*: string
    ## Phase 1b: signed full work-unit identity (empty on legacy certs).
    workUnitFingerprint*: string
    sourceClosureDigest*: string
    toolchainDigest*: string
    contractDigest*: string
    workUnitExecutionConfigDigest*: string
    executionBundleFingerprint*: string
    executionContractDigest*: string
    contentDigest*: string

func certificateArtifactEvidence*(node: JsonNode): CertificateArtifactEvidence {.raises: [].} =
  ## Classify a written certificate's own persisted evidence. Used by the
  ## summary-store path so a successful file write cannot by itself claim
  ## `recordedStatus="verified"` or `leanCompilerVerified=true`.
  if node.isNil or node.kind != JObject:
    return
  result.status = node.getOrDefault("status").getStr("")
  let solverMeta = node.getOrDefault("solverMeta")
  if not solverMeta.isNil and solverMeta.kind == JObject:
    result.leanCompilerVerified =
      solverMeta.getOrDefault("leanCompilerVerified").getBool(false)
  result.verified = result.leanCompilerVerified and
    (result.status == "certGreen" or result.status == "certVerifiedAxiom")

proc certificateHydrationRecord*(
  node: JsonNode;
  path: string
): tuple[nodeId: string, record: CertificateHydrationRecord] {.
  raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let modulePath = node.getOrDefault("modulePath").getStr("")
  let functionName = node.getOrDefault("functionName").getStr("")
  if modulePath.len == 0 or functionName.len == 0:
    return
  let solverMeta = node.getOrDefault("solverMeta")
  let leanVerified = if not solverMeta.isNil and solverMeta.kind == JObject:
    solverMeta.getOrDefault("leanCompilerVerified").getBool(false)
  else:
    false
  let reuseIdentity = reuseIdentityFromCert(node)
  var contentDigest = ""
  try:
    contentDigest = sha256Hex(readFile(path))
  except CatchableError:
    contentDigest = ""
  result.nodeId = modulePath & "::" & functionName
  result.record = CertificateHydrationRecord(
    modulePath: modulePath,
    functionName: functionName,
    sourceHash: node.getOrDefault("sourceHash").getStr(""),
    transitiveFingerprint: node.getOrDefault("transitiveFingerprint").getStr(""),
    fingerprint: node.getOrDefault("fingerprint").getStr(""),
    status: node.getOrDefault("status").getStr(""),
    winningStrategy: node.getOrDefault("winningStrategy").getStr(""),
    leanCompilerVerified: leanVerified,
    certificatePath: path,
    trustCommitId: node.getOrDefault("trustCommitId").getStr(""),
    workUnitFingerprint: (if reuseIdentity.isSome:
      string(reuseIdentity.get().fingerprint) else: ""),
    sourceClosureDigest: (if reuseIdentity.isSome:
      string(reuseIdentity.get().sourceClosureDigest) else: ""),
    toolchainDigest: (if reuseIdentity.isSome:
      string(reuseIdentity.get().toolchainDigest) else: ""),
    contractDigest: (if reuseIdentity.isSome:
      string(reuseIdentity.get().contractDigest) else: ""),
    workUnitExecutionConfigDigest: (if reuseIdentity.isSome:
      string(reuseIdentity.get().executionConfigDigest) else: ""),
    executionBundleFingerprint: node.getOrDefault("executionBundleFingerprint").getStr(""),
    executionContractDigest: node.getOrDefault("executionContractDigest").getStr(""),
    contentDigest: contentDigest
  )

proc scanCertificateDir*(certDir: string): Table[string, CertificateHydrationRecord] {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Scan ``certDir/*.json`` exactly once and build a table keyed by
  ## canonical node ID (``modulePath & "::" & functionName``).
  ## Best-effort: files that fail to parse are silently skipped.
  result = initTable[string, CertificateHydrationRecord]()
  let pattern = joinPath(certDir, "*.json")
  # First pass: count files for pre-sizing the table
  var fileCount = 0
  try:
    for path in walkPattern(pattern):
      inc fileCount
  except CatchableError:
    discard  # axiom:best-effort(ioboundary catch)
  if fileCount > 0:
    result = initTable[string, CertificateHydrationRecord](fileCount)
  # Second pass: parse and populate
  try:
    for path in walkPattern(pattern):
      let nodeOpt = readJsonFile(path)
      if nodeOpt.isNone: continue
      let node = nodeOpt.get()
      if node.kind != JObject: continue
      let parsed = certificateHydrationRecord(node, path)
      if parsed.nodeId.len == 0: continue
      result[parsed.nodeId] = parsed.record
  except CatchableError:
    discard  # axiom:best-effort(ioboundary catch)

func findNodeByIdString*(state: SorterState; nodeIdStr: string): Option[SorterNode] {.raises: [].} =
  for node in state.nodes:
    if sorterNodeIdString(node.id) == nodeIdStr:
      return some(node)
  none(SorterNode)

proc collectTransitiveSourceHashes(
  state: SorterState;
  nodeIdStr: string;
  sourceCache: var Table[string, string];
  memo: var Table[string, string]
): string {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Compute a stable transitive source fingerprint for ``nodeIdStr`` by
  ## combining its own source hash with the sorted source hashes of all
  ## transitive dependencies. Iterative post-order traversal eliminates
  ## stack overflow on deep dependency chains.
  if memo.hasKey(nodeIdStr):
    return memo.getOrDefault(nodeIdStr, "")

  type
    FrameKind = enum fkUnvisited, fkVisited
    StackFrame = object
      nodeId: string
      kind: FrameKind

  var stack: seq[StackFrame] = @[StackFrame(nodeId: nodeIdStr, kind: fkUnvisited)]
  var onStack: Table[string, bool]  # cycle guard

  while stack.len > 0:
    let frame = stack.pop()

    if frame.kind == fkVisited:
      # All dependencies processed — compute result for this node
      var hashes: seq[string] = @[]

      # Single lookup for this node
      let nodeOpt = findNodeByIdString(state, frame.nodeId)

      # Compute own source hash (populate sourceCache)
      var ownHash = ""
      if sourceCache.hasKey(frame.nodeId):
        ownHash = sourceCache.getOrDefault(frame.nodeId, "")
      elif nodeOpt.isSome:
        let srcRes = readFileOpt(nodeOpt.get().modulePath)
        if srcRes.isOk:
          ownHash = computeStableSourceFingerprint(srcRes.get())
        sourceCache[frame.nodeId] = ownHash
      hashes.add(ownHash)

      # Collect dependency hashes already written to memo
      if nodeOpt.isSome:
        for dep in nodeOpt.get().dependencyIds:
          let depStr = sorterNodeIdString(dep)
          if memo.hasKey(depStr):
            hashes.add(memo.getOrDefault(depStr, ""))

      sort(hashes)
      let combined = hashes.join("|")
      memo[frame.nodeId] = computeStableSourceFingerprint(combined)
    else:
      # First visit — check memo, then push VISITED marker + dependencies
      if memo.hasKey(frame.nodeId):
        continue

      # Mark as in-progress (cycle guard: prevents re-pushing)
      onStack[frame.nodeId] = true
      stack.add(StackFrame(nodeId: frame.nodeId, kind: fkVisited))
      let nodeOpt = findNodeByIdString(state, frame.nodeId)
      if nodeOpt.isSome:
        for dep in nodeOpt.get().dependencyIds:
          let depStr = sorterNodeIdString(dep)
          if not memo.hasKey(depStr) and not onStack.hasKey(depStr):
            stack.add(StackFrame(nodeId: depStr, kind: fkUnvisited))

  memo.getOrDefault(nodeIdStr, "")

proc computeNodeTransitiveFingerprint*(
  state: SorterState;
  nodeIdStr: string;
  requests: seq[OrchestrationProofRequest]
): string {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Compute the transitive source fingerprint for a node, seeding the
  ## source cache with the source code from the request table.
  var sourceCache = initTable[string, string]()
  for r in requests:
    sourceCache[sorterNodeIdString(r.nodeId)] = computeStableSourceFingerprint(r.sourceCode)
  var memo = initTable[string, string]()
  collectTransitiveSourceHashes(state, nodeIdStr, sourceCache, memo)

func summaryReusable*(
  summary: FunctionVerificationSummary;
  expectedIdentity: Option[WorkUnitIdentity];
  ctx: ReuseVerificationContext
): bool {.raises: [], axiomDecision.} =
  ## A process-local summary is a reusable cache hit only when it carries the
  ## SAME full WorkUnitIdentity and a concrete certificate artifact verified on
  ## write. No artifact → no hit (a dependency hint only).
  if expectedIdentity.isNone:
    return false
  let expected = expectedIdentity.get()
  if summary.workUnitFingerprint.len == 0 or
      summary.workUnitFingerprint != string(expected.fingerprint):
    return false
  if summary.sourceClosureDigest != string(expected.sourceClosureDigest) or
      summary.toolchainDigest != string(expected.toolchainDigest) or
      summary.contractDigest != string(expected.contractDigest) or
      summary.workUnitExecutionConfigDigest != string(expected.executionConfigDigest):
    return false
  if summary.artifactRef.len == 0 or
      not isCanonicalSha256Hex(summary.contentDigest) or
      not summary.artifactVerified or
      summary.recordedStatus != "verified" or
      not summary.leanCompilerVerified:
    return false
  ctx.executionBundleFingerprint.len > 0 and
    ctx.executionConfigDigest.len > 0 and
    ctx.toolchainIdentity.len > 0 and
    ctx.currentEpoch.len > 0

func summaryReuseRecord*(
  summary: FunctionVerificationSummary;
  nodeTf: string;
  expectedIdentity: WorkUnitIdentity;
  ctx: ReuseVerificationContext
): NodeReuseRecord {.raises: [].} =
  NodeReuseRecord(
    hasRecord: true,
    subjectFingerprint: nodeTf,
    workUnitFingerprint: string(expectedIdentity.fingerprint),
    sourceClosureDigest: string(expectedIdentity.sourceClosureDigest),
    toolchainDigest: string(expectedIdentity.toolchainDigest),
    contractDigest: string(expectedIdentity.contractDigest),
    workUnitExecutionConfigDigest: string(expectedIdentity.executionConfigDigest),
    executionBundleFingerprint: ctx.executionBundleFingerprint,
    executionConfigDigest: ctx.executionConfigDigest,
    toolchainIdentity: ctx.toolchainIdentity,
    artifactRef: summary.artifactRef,
    contentDigest: summary.contentDigest,
    artifactVerified: summary.artifactVerified,
    recordedStatus: summary.recordedStatus,
    leanCompilerVerified: summary.leanCompilerVerified,
    validatedAtEpoch: ctx.currentEpoch
  )

func certReuseRecord*(
  cert: CertificateHydrationRecord;
  currentTransitiveFingerprint: string;
  expectedIdentity: WorkUnitIdentity;
  ctx: ReuseVerificationContext
): NodeReuseRecord {.raises: [].} =
  ## Build the full node reuse record from a certificate that has already
  ## passed `isCertificateHydratable`. The consumer's legacy
  ## `executionConfigDigest` condition remains the execution-contract digest
  ## carried by the certificate; the true per-work-unit config is recorded
  ## separately as `workUnitExecutionConfigDigest`.
  NodeReuseRecord(
    hasRecord: true,
    subjectFingerprint: currentTransitiveFingerprint,
    workUnitFingerprint: string(expectedIdentity.fingerprint),
    sourceClosureDigest: string(expectedIdentity.sourceClosureDigest),
    toolchainDigest: string(expectedIdentity.toolchainDigest),
    contractDigest: string(expectedIdentity.contractDigest),
    workUnitExecutionConfigDigest: string(expectedIdentity.executionConfigDigest),
    executionBundleFingerprint: cert.executionBundleFingerprint,
    executionConfigDigest: cert.executionContractDigest,
    toolchainIdentity: ctx.toolchainIdentity,
    artifactRef: cert.certificatePath,
    contentDigest: cert.contentDigest,
    artifactVerified: true,
    recordedStatus: "verified",
    leanCompilerVerified: cert.leanCompilerVerified,
    validatedAtEpoch: ctx.currentEpoch
  )

func isCertificateHydratable*(
  cert: CertificateHydrationRecord;
  request: OrchestrationProofRequest;
  currentTransitiveFingerprint: string = "";
  expectedIdentity: Option[WorkUnitIdentity] = none(WorkUnitIdentity);
  ctx: ReuseVerificationContext = defaultReuseVerificationContext()
): bool {.raises: [].} =
  ## A certificate is hydratable only if ALL conditions hold:
  ##   1. Status is ``certGreen`` or ``certVerifiedAxiom``
  ##   2. Winning strategy is non-empty
  ##   3. Lean compiler verified
  ##   4. Transitive fingerprint (if present in cert and supplied by caller)
  ##      matches the current dependency closure
  ##   5. Source hash (legacy) matches the request source fingerprint
  ##   6. Phase 1b: the certificate carries the SAME full WorkUnitIdentity as
  ##      the current work unit, and the current reuse context is measured.
  if cert.status != "certGreen" and cert.status != "certVerifiedAxiom":
    return false
  if cert.winningStrategy.len == 0:
    return false
  if not cert.leanCompilerVerified:
    return false
  if expectedIdentity.isNone:
    return false
  let expected = expectedIdentity.get()
  if cert.workUnitFingerprint.len == 0 or
      cert.workUnitFingerprint != string(expected.fingerprint):
    return false
  if cert.sourceClosureDigest != string(expected.sourceClosureDigest) or
      cert.toolchainDigest != string(expected.toolchainDigest) or
      cert.contractDigest != string(expected.contractDigest) or
      cert.workUnitExecutionConfigDigest != string(expected.executionConfigDigest):
    return false
  if cert.executionBundleFingerprint.len == 0 or
      cert.executionBundleFingerprint != ctx.executionBundleFingerprint:
    return false
  if cert.executionContractDigest.len == 0 or
      cert.executionContractDigest != ctx.executionConfigDigest:
    return false
  if ctx.toolchainIdentity.len == 0 or ctx.currentEpoch.len == 0:
    return false
  if cert.contentDigest.len == 0:
    return false
  # P0 invariant (statusConsistentWithEvidence) is enforced at the
  # shared helper / certificate_verifier read-path level; this typed-record
  # path already requires leanCompilerVerified explicitly for certGreen.

  if cert.transitiveFingerprint.len > 0 and currentTransitiveFingerprint.len > 0:
    if cert.transitiveFingerprint != currentTransitiveFingerprint:
      return false
  elif cert.sourceHash.len > 0:
    let currentFingerprint = computeStableSourceFingerprint(request.sourceCode)
    if cert.sourceHash != currentFingerprint:
      return false
  else:
    # Neither transitive nor source hash available: not hydratable.
    return false

  true

func findHydratableCertificate*(
  certs: Table[string, CertificateHydrationRecord];
  nodeIdStr: string;
  request: OrchestrationProofRequest;
  currentTransitiveFingerprint: string = "";
  expectedIdentity: Option[WorkUnitIdentity] = none(WorkUnitIdentity);
  ctx: ReuseVerificationContext = defaultReuseVerificationContext()
): Option[CertificateHydrationRecord] {.raises: [].} =
  ## Look up ``nodeIdStr`` in the certificate table. Return ``some(cert)``
  ## if the certificate is hydratable, ``none`` otherwise.
  if not certs.hasKey(nodeIdStr):
    return none(CertificateHydrationRecord)
  let cert = certs.getOrDefault(nodeIdStr, CertificateHydrationRecord())
  if isCertificateHydratable(cert, request, currentTransitiveFingerprint,
      expectedIdentity, ctx):
    some(cert)
  else:
    none(CertificateHydrationRecord)

func allDependenciesInVerifiedSet*(
  dependencyIds: seq[SorterNodeId];
  verifiedSet: Table[string, bool]
): bool {.raises: [].} =
  ## Dependency gate: return true only if every ID in ``dependencyIds``
  ## is present as a key in ``verifiedSet``.  An empty dependency list
  ## trivially passes (leaf nodes are always eligible).
  for depId in dependencyIds:
    if not verifiedSet.hasKey(sorterNodeIdString(depId)):
      return false
  true

proc computeTransitiveFingerprintWithCaches*(
  state: SorterState;
  nodeIdStr: string;
  sourceCache, memo: var Table[string, string];
 engineSalt: string = ""
): string {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Compute a transitive source fingerprint reusing caller-owned caches.
  ## The caller should seed ``sourceCache`` with known source codes (e.g.
  ## from ``OrchestrationProofRequest``) before calling this for a batch.
  ## engineSalt: when non-empty, appended to the result for cache isolation.
  let base = collectTransitiveSourceHashes(state, nodeIdStr, sourceCache, memo)
  if engineSalt.len > 0:
    base & "||SALT:" & engineSalt
  else:
    base

{.pop.}
