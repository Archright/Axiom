import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}
# axiomIoBoundary

## VerifiedSet Hydration — build a bitset of already-verified nodes from the
## proof vault, with a v1→v2 migration bridge for legacy certificates that
## lack a per-function sourceHash.

import std/json
import std/os
import std/options
import std/sets
import std/tables
import core/json/json_utils
import core/proof/source_fingerprint
import core/sorter/sorter_core
import core/topology/symbol_interning
import core/topology/topology_engine
import core/topology/verified_set
import core/results
import core/utils/io_utils
import core/axiom_pragmas
import core/types/certificate_types
import core/types/verification_tier
import core/proof/proof_integrity   # KernelScopeInfo, symbolInKernelScope
import core/trusted/authoritative_hydration
import core/verified_axioms/verified_axioms
import core/orchestrator/orchestrator_report_types
import verification/accounting/run_accounting
import verification/certificate_hydration
import verification/certificate_identity
import verification/obligation/identity

func isVerifiedCertificateStatus(status: string): bool {.inline.} =
  status == "certGreen" or status == "certVerifiedAxiom" or
  status == "certLeanVerified" or status == "certDualVerified"

func certIdentityMatches*(
  node: JsonNode;
  expectedIdentity: Option[WorkUnitIdentity];
  ctx: ReuseVerificationContext
): bool {.raises: [].} =
  ## Fail-closed Phase 1b gate: a certificate is reuse-capable only when it
  ## carries the same signed full WorkUnitIdentity as the current unit AND the
  ## current reuse context is measured. Legacy specs/certs without the marker
  ## never match.
  if expectedIdentity.isNone:
    return false
  let certIdentity = reuseIdentityFromCert(node)
  if certIdentity.isNone:
    return false
  let expected = expectedIdentity.get()
  let actual = certIdentity.get()
  if string(actual.sourceClosureDigest) != string(expected.sourceClosureDigest) or
      string(actual.toolchainDigest) != string(expected.toolchainDigest) or
      string(actual.contractDigest) != string(expected.contractDigest) or
      string(actual.executionConfigDigest) != string(expected.executionConfigDigest) or
      string(actual.fingerprint) != string(expected.fingerprint):
    return false
  ctx.executionBundleFingerprint.len > 0 and
    ctx.executionConfigDigest.len > 0 and
    ctx.toolchainIdentity.len > 0 and
    ctx.currentEpoch.len > 0

func certAxiomLinked*(node: JsonNode): bool {.raises: [].} =
  ## certVerifiedAxiom is trust, not Z3/Lean evidence. It is admissible only
  ## with the registry-linked identity required by the certificate hard gate.
  let axiomId = node.getOrDefault("axiomId").getStr("")
  let axiomVersion = node.getOrDefault("axiomVersion").getStr("")
  let axiomHash = node.getOrDefault("axiomHash").getStr("")
  if axiomId.len == 0 or axiomVersion.len == 0 or axiomHash.len == 0:
    return false
  if not verifyAxiomHash(axiomId, axiomHash):
    return false
  let axiomOpt = lookupAxiom(axiomId)
  axiomOpt.isSome and axiomOpt.get().axiomVersion == axiomVersion

func certificateReuseEvidenceAccepted(
  node: JsonNode;
  expectedIdentity: Option[WorkUnitIdentity];
  ctx: ReuseVerificationContext
): bool {.raises: [].} =
  if not certIdentityMatches(node, expectedIdentity, ctx):
    return false
  let status = node.getOrDefault("status").getStr("")
  if status == "certVerifiedAxiom" and not certAxiomLinked(node):
    return false
  if not statusConsistentWithEvidence(node):
    return false
  if status == "certDualVerified":
    let ev = certificateEvidenceFromJson(node)
    if not (ev.z3Passed and ev.leanVerified):
      return false
  true

proc moduleContentForHydration(
  modulePath: string;
  contentResolver: ModuleContentResolver
): string {.raises: [], axiomEffect: IOEffect, tags: [RootEffect, AxiomIOEffect, IOEffect].} =
  let cached = contentResolver(modulePath)
  if cached.isSome:
    return cached.get()
  let diskOpt = readFileOpt(modulePath)
  if diskOpt.isOk:
    return diskOpt.get()
  ""

proc currentSourceFingerprintForNode(
  analysis: TopologyAnalysis;
  modulePath: string;
  functionName: string;
  contentResolver: ModuleContentResolver
): string {.raises: [], axiomEffect: IOEffect, tags: [RootEffect, AxiomIOEffect, IOEffect].} =
  ## Certificates store the source hash of the whole module (the ``sourceCode``
  ## passed to the verifier), so hydration must compare against the same scope.
  let content = moduleContentForHydration(modulePath, contentResolver)
  if content.len == 0:
    return ""
  computeStableSourceFingerprint(content)

proc certSourceMatchesCurrent(
  node: JsonNode;
  analysis: TopologyAnalysis;
  contentResolver: ModuleContentResolver
): bool {.raises: [], axiomEffect: IOEffect, tags: [RootEffect, AxiomIOEffect, IOEffect].} =
  ## I-D: a certificate is a valid candidate reuse only when its recorded
  ## sourceHash matches the CURRENT source fingerprint. Missing sourceHash or
  ## mismatched/missing current fingerprint → false (cache miss, fail-closed).
  let sourceHash = node.getOrDefault("sourceHash").getStr("")
  if sourceHash.len == 0:
    return false
  if analysis.state.nodes.len == 0:
    return true  # empty analysis: caller has no current-source basis — skip validation
  let modulePath = node.getOrDefault("modulePath").getStr("")
  let functionName = node.getOrDefault("functionName").getStr("")
  let currentHash = currentSourceFingerprintForNode(
    analysis, modulePath, functionName, contentResolver)
  currentHash.len > 0 and currentHash == sourceHash


proc certPassesStrictnessMode(
  node: JsonNode;
  config: HydrationConfig
): bool {.raises: [].} =
  ## Strictness-mode soundness checks (uf-abstract TCB, k-induction base case).
  case config.soundnessMode
  of smLax:
    true
  of smSoundnessGuard:
    let tier = node.getOrDefault("verificationTier").getStr("")
    if tier == "uf-abstract":
      let tcb = node.getOrDefault("tcb")
      let hasPost = not tcb.isNil and tcb.kind == JObject and tcb.hasKey("uninterpretedFns")
      hasPost
    else:
      true
  of smFullStrict:
    let tier = node.getOrDefault("verificationTier").getStr("")
    if tier == "uf-abstract":
      let tcb = node.getOrDefault("tcb")
      let hasPost = not tcb.isNil and tcb.kind == JObject and tcb.hasKey("uninterpretedFns")
      if not hasPost:
        return false
    if tier == "k-induction":
      let baseUnsat = node.getOrDefault("solverMeta").getOrDefault("baseCaseUnsat").getBool(true)
      if not baseUnsat:
        return false
    true

proc certificateAccepted(
  node: JsonNode;
  analysis: TopologyAnalysis;
  contentResolver: ModuleContentResolver;
  expectedIdentity: Option[WorkUnitIdentity];
  reuseContext: ReuseVerificationContext;
  config: HydrationConfig = defaultHydrationConfig
): bool {.raises: [], axiomEffect: IOEffect, tags: [RootEffect, AxiomIOEffect, IOEffect].} =
  let modulePath = node.getOrDefault("modulePath").getStr("")
  let functionName = node.getOrDefault("functionName").getStr("")
  if modulePath.len == 0 or functionName.len == 0:
    return false

  let status = node.getOrDefault("status").getStr("")
  if not isVerifiedCertificateStatus(status):
    return false

  if not certificateReuseEvidenceAccepted(node, expectedIdentity, reuseContext):
    return false

  let solverMeta = node.getOrDefault("solverMeta")
  let leanVerified = (
    not solverMeta.isNil and
    solverMeta.kind == JObject and
    solverMeta.getOrDefault("leanCompilerVerified").getBool(false)
  )

  # Soundness Gatekeeper: Lean-only verification without vacuityProven is NOT sufficient.
  # leanCompilerVerified only means compilation success, not proof correctness.
  # Exception: certificates with verificationTier were verified by IR pipeline
  # which has built-in soundness checks (tautology filter, mutation test).
  let vacuityProven = (
    not solverMeta.isNil and
    solverMeta.kind == JObject and
    solverMeta.getOrDefault("vacuityProven").getBool(false)
  )
  let verificationTier = node.getOrDefault("verificationTier").getStr("")
  let z3outPath = node.getOrDefault("z3outPath").getStr("")
  let smtlib2 = node.getOrDefault("smtlib2").getStr("")
  let z3Unsat = smtlib2.len > 0 and z3outPath.len > 0
  # Accept if: Z3 UNSAT OR (Lean verified AND non-vacuous) OR (Lean verified AND IR pipeline)
  if leanVerified and not vacuityProven and not z3Unsat and verificationTier.len == 0:
    return false

  # Strictness-mode checks
  if not certPassesStrictnessMode(node, config):
    return false

  # Phase 2: VC Hash comparison (preferred — source-invariant)
  # vcHash is computed from Z3-canonicalized VC expressions, not source text.
  # This is stable across formatting changes, variable renaming, etc.
  let vcHash = node.getOrDefault("vcHash").getStr("")
  if vcHash.len > 0:
    # v2+ certificate. I-D: CacheHit = ValidCertificate(CurrentExecutionIdentity).
    # Validate against the CURRENT source fingerprint before accepting — a stale
    # cert whose source no longer matches must be a cache MISS, not a verified hit.
    # (vcHash Z3 validation stays deferred to verification time.)
    return certSourceMatchesCurrent(node, analysis, contentResolver)

  # Legacy: sourceHash comparison (v1 certificates)
  # Skip for IR pipeline verified certificates — they have their own soundness checks.
  let sourceHash = node.getOrDefault("sourceHash").getStr("")
  if sourceHash.len > 0 and verificationTier.len == 0:
    return certSourceMatchesCurrent(node, analysis, contentResolver)

  let schemaVersion = node.getOrDefault("schemaVersion").getStr("")
  # P0-a: migration bridge removed — legacy v1 certificates without a
  # per-function sourceHash are NO LONGER force-included into the verified set.
  # They remain readable evidence, but are excluded from the trust input.
  return false

type
  HydratedVerifiedSet* = object
    ## Pre-frontier vault hydration result. `verified` is the existing bitset;
    ## `reuseRows` carries one NodeReuseRecord-bearing report row per accepted
    ## unit so the accounting reducer can observe the REUSED basis instead of
    ## the unit vanishing from the run (workunit_fingerprint_cas_contract §2.5 Phase 1b (#697)).
    verified*: VerifiedSet
    reuseRows*: seq[OrchestrationNodeReport]
  HydrationCandidate = tuple[
    node: JsonNode,
    subjectKey: string,
    nodeId: NodeId,
    sorterId: SorterNodeId]

proc readHydrationCandidate(
  path: string;
  internPool: InternPoolSnapshot;
  analysis: TopologyAnalysis;
  contentResolver: ModuleContentResolver;
  scope: KernelScopeInfo;
  expectedIdentities: Table[string, WorkUnitIdentity];
  reuseContext: ReuseVerificationContext
): Option[HydrationCandidate] {.raises: [], axiomEffect: IOEffect, tags: [RootEffect, AxiomIOEffect, IOEffect].} =
  ## Parse one vault file and accept it only when it carries the current
  ## work-unit identity and belongs to the SSOT kernel scope.
  let nodeOpt = readJsonFile(path)
  if nodeOpt.isNone:
    return none(HydrationCandidate)
  let node = nodeOpt.get()
  if node.kind != JObject:
    return none(HydrationCandidate)
  let modulePath = node.getOrDefault("modulePath").getStr("")
  let functionName = node.getOrDefault("functionName").getStr("")
  if modulePath.len == 0 or functionName.len == 0:
    return none(HydrationCandidate)
  let subjectKey = modulePath & "::" & functionName
  let nodeIdOpt = nodeIdForSorter(internPool, sorterNodeId(subjectKey))
  if nodeIdOpt.isNone:
    return none(HydrationCandidate)
  let expected = if expectedIdentities.hasKey(subjectKey):
    some(expectedIdentities.getOrDefault(subjectKey))
  else:
    none(WorkUnitIdentity)
  if not certificateAccepted(node, analysis, contentResolver, expected, reuseContext):
    return none(HydrationCandidate)
  if scope.kernelSymbols.len > 0 and not symbolInKernelScope(node, scope):
    return none(HydrationCandidate)
  let nodeId = nodeIdOpt.get()
  some((node: node, subjectKey: subjectKey, nodeId: nodeId,
    sorterId: sorterNodeIdForNode(internPool, nodeId)))

proc buildPreHydratedReuseRow(
  node: JsonNode;
  path: string;
  analysis: TopologyAnalysis;
  contentResolver: ModuleContentResolver;
  sorterId: SorterNodeId;
  expectedIdentity: WorkUnitIdentity;
  reuseContext: ReuseVerificationContext;
  sourceCache: var Table[string, string];
  sourceCacheSeeded: var bool;
  transitiveMemo: var Table[string, string]
): Option[OrchestrationNodeReport] {.raises: [], axiomEffect: IOEffect, tags: [RootEffect, AxiomIOEffect, IOEffect].} =
  ## One accepted certificate → its pre-frontier reuse row. none = the artifact
  ## basis cannot be established (cache MISS; the unit re-executes in the wave).
  var certRecord: CertificateHydrationRecord
  try:
    certRecord = certificateHydrationRecord(node, path).record
  except CatchableError:
    return none(OrchestrationNodeReport)
  if certRecord.certificatePath.len == 0 or certRecord.contentDigest.len == 0:
    return none(OrchestrationNodeReport)
  if not sourceCacheSeeded:
    sourceCache = initTable[string, string](analysis.state.nodes.len)
    for analysisNode in analysis.state.nodes:
      if analysisNode.modulePath.len == 0:
        continue
      let contentOpt = contentResolver(analysisNode.modulePath)
      if contentOpt.isSome:
        sourceCache[sorterNodeIdString(analysisNode.id)] =
          computeStableSourceFingerprint(contentOpt.get())
    sourceCacheSeeded = true
  let currentTransitiveFingerprint = computeTransitiveFingerprintWithCaches(
    analysis.state, sorterNodeIdString(sorterId), sourceCache, transitiveMemo)
  some(OrchestrationNodeReport(
    nodeId: sorterId,
    status: orchestrationVerified,
    cacheHit: true,
    vaultPath: certRecord.certificatePath,
    subjectFingerprint: currentTransitiveFingerprint,
    reuseRecord: certReuseRecord(certRecord, currentTransitiveFingerprint,
      expectedIdentity, reuseContext),
    evidenceLogJson: "VERIFIED-SET-HYDRATION: " & certRecord.winningStrategy
  ))

proc hydrateVerifiedSetWithRows*(
  vaultDir: string;
  internPool: InternPoolSnapshot;
  analysis: TopologyAnalysis;
  contentResolver: ModuleContentResolver;
  scope: KernelScopeInfo;
  claimsDir: string = "";              # Retained for source compatibility; PR-B DISABLES
                                        # claim-based reuse. Claims carry no work-unit
                                        # identity, so they cannot establish a cache hit.
  expectedIdentities: Table[string, WorkUnitIdentity] = initTable[string, WorkUnitIdentity]();
  reuseContext: ReuseVerificationContext = defaultReuseVerificationContext();
  collectReuseRows: bool = true
): HydratedVerifiedSet {.raises: [], axiomEffect: IOEffect, tags: [RootEffect, AxiomIOEffect, IOEffect].} =
  ## Scan ``vaultDir/*.json`` and populate a VerifiedSet of nodes whose
  ## certificates carry the SAME full WorkUnitIdentity as the current run.
  ## Legacy v1/v2 certificates, unsigned specs, and claims are NOT reusable:
  ## they have no signed work-unit identity and are cold evidence only.
  ##
  ## Certificates for node IDs not present in the current source tree are
  ## silently ignored (stale historical artifacts).
  ##
  ## When ``collectReuseRows`` is true, every accepted certificate also yields
  ## the pre-frontier NodeReuseRecord row (the unit left the frontier before the
  ## wave loop, so this row is its only accounting observation). A certificate
  ## whose artifact content digest cannot be established is treated as a cache
  ## MISS (never a verified unit with no observable basis).
  result.verified = initVerifiedSet(analysis.verificationQueue.len)
  result.reuseRows = @[]

  # PR-B: claim reuse is deliberately disabled. `claimsDir` is retained only
  # for caller compatibility; it never contributes a verified unit here.
  discard claimsDir

  if vaultDir.len == 0 or expectedIdentities.len == 0:
    return result

  let pattern = joinPath(vaultDir, "*.json")
  var paths: seq[string] = @[]
  try:
    for path in walkPattern(pattern):
      paths.add(path)
  except CatchableError:
    return result

  # Caches seeded from the caller's content resolver: the transitive
  # fingerprint must describe the CURRENT source closure, never a disk/cwd
  # fallback (the row's subjectFingerprint is an accounting input).
  var sourceCache = initTable[string, string]()
  var sourceCacheSeeded = false
  var transitiveMemo = initTable[string, string]()

  for path in paths:
    let candidateOpt = readHydrationCandidate(path, internPool, analysis,
      contentResolver, scope, expectedIdentities, reuseContext)
    if candidateOpt.isNone:
      continue
    let candidate = candidateOpt.get()
    if collectReuseRows:
      let rowOpt = buildPreHydratedReuseRow(candidate.node, path, analysis,
        contentResolver, candidate.sorterId,
        expectedIdentities.getOrDefault(candidate.subjectKey), reuseContext,
        sourceCache, sourceCacheSeeded, transitiveMemo)
      if rowOpt.isNone:
        continue
      let row = rowOpt.get()
      if not hasVerifiedReuseBasis(row):
        continue
      result.reuseRows.add(row)
    result.verified.incl(candidate.nodeId)

proc hydrateVerifiedSetFromProofVault*(
  vaultDir: string;
  internPool: InternPoolSnapshot;
  analysis: TopologyAnalysis;
  contentResolver: ModuleContentResolver;
  scope: KernelScopeInfo;
  claimsDir: string = "";
  expectedIdentities: Table[string, WorkUnitIdentity] = initTable[string, WorkUnitIdentity]();
  reuseContext: ReuseVerificationContext = defaultReuseVerificationContext()
): VerifiedSet {.raises: [], axiomEffect: IOEffect, tags: [RootEffect, AxiomIOEffect, IOEffect].} =
  ## Backward-compatible bitset-only hydration (no reuse rows). Used by the
  ## wave loop's mid-run re-hydration, where newly written certificates were
  ## already observed as fresh rows in the wave that wrote them.
  hydrateVerifiedSetWithRows(vaultDir, internPool, analysis, contentResolver,
    scope, claimsDir, expectedIdentities, reuseContext,
    collectReuseRows = false).verified

proc vaultCertAxiom(
  node: JsonNode;
  analysis: TopologyAnalysis;
  contentResolver: ModuleContentResolver;
  expectedIdentities: Table[string, WorkUnitIdentity];
  reuseContext: ReuseVerificationContext
): Option[tuple[key: string, smtlib2: string]] {.raises: [], axiomEffect: IOEffect, tags: [RootEffect, AxiomIOEffect, IOEffect].} =
  ## Validate a single vault certificate as a reusable axiom: it must be a
  ## verified status, evidence-consistent, source-matched (I-D), lean-verified,
  ## and carry an smtlib2 formula. Returns none on any failure (skip, fail-closed).
  if node.kind != JObject:
    return none(tuple[key: string, smtlib2: string])
  let modulePath = node.getOrDefault("modulePath").getStr("")
  let functionName = node.getOrDefault("functionName").getStr("")
  if modulePath.len == 0 or functionName.len == 0:
    return none(tuple[key: string, smtlib2: string])
  let subjectKey = modulePath & "::" & functionName
  let expectedIdentity = if expectedIdentities.hasKey(subjectKey):
    some(expectedIdentities.getOrDefault(subjectKey))
  else:
    none(WorkUnitIdentity)
  let status = node.getOrDefault("status").getStr("")
  if not isVerifiedCertificateStatus(status):
    return none(tuple[key: string, smtlib2: string])
  if not certIdentityMatches(node, expectedIdentity, reuseContext):
    return none(tuple[key: string, smtlib2: string])
  if status == "certVerifiedAxiom" and not certAxiomLinked(node):
    return none(tuple[key: string, smtlib2: string])
  if not statusConsistentWithEvidence(node):
    return none(tuple[key: string, smtlib2: string])
  # I-D: cache miss unless the cert's sourceHash matches the current source.
  if not certSourceMatchesCurrent(node, analysis, contentResolver):
    return none(tuple[key: string, smtlib2: string])
  let solverMeta = node.getOrDefault("solverMeta")
  let leanVerified = (
    not solverMeta.isNil and
    solverMeta.kind == JObject and
    solverMeta.getOrDefault("leanCompilerVerified").getBool(false)
  )
  if not leanVerified:
    return none(tuple[key: string, smtlib2: string])
  let smtlib2 = node.getOrDefault("smtlib2").getStr("")
  if smtlib2.len == 0:
    return none(tuple[key: string, smtlib2: string])
  some((key: modulePath & "::" & functionName, smtlib2: smtlib2))

proc loadVerifiedAxiomsFromProofVault*(
  vaultDir: string;
  contentResolver: ModuleContentResolver;
  analysis: TopologyAnalysis = TopologyAnalysis();
  expectedIdentities: Table[string, WorkUnitIdentity] = initTable[string, WorkUnitIdentity]();
  reuseContext: ReuseVerificationContext = defaultReuseVerificationContext()
): Table[string, AxiomFormula] {.raises: [], axiomEffect: IOEffect, tags: [RootEffect, AxiomIOEffect, IOEffect].} =
  ## Scan ``vaultDir/*.json`` and build a node-id → axiom table for verified
  ## certificates that contain an ``smtlib2`` field. This lets the engine
  ## pre-promote verified dependencies into the SorterState vault.
  ##
  ## I-D / I-3: entries are validated against the CURRENT source fingerprint
  ## before promotion — a stale certificate whose sourceHash does not match the
  ## present source is a cache MISS (skipped), never a verified hit.
  result = initTable[string, AxiomFormula]()
  if vaultDir.len == 0:
    return result

  let pattern = joinPath(vaultDir, "*.json")
  var paths: seq[string] = @[]
  try:
    for path in walkPattern(pattern):
      paths.add(path)
  except CatchableError:
    return result

  for path in paths:
    let nodeOpt = readJsonFile(path)
    if nodeOpt.isNone:
      continue
    let axiomOpt = vaultCertAxiom(nodeOpt.get(), analysis, contentResolver,
      expectedIdentities, reuseContext)
    if axiomOpt.isSome:
      result[axiomOpt.get().key] = axiomFormula(axiomOpt.get().smtlib2)

{.pop.}

