import core/trusted/layer_declaration
axiomLayer "verification"
{.push raises: [CatchableError].}

## Execution context capture — the ONE site that measures the current
## execution identity.
##
## The canonical execution contract was previously re-assembled at each call
## site (src/cli/axiom_engine.nim, src/verification/obligation/
## canonical_verification.nim), which let the platform component drift into a
## literal while the rest stayed measured. It is assembled here once, from
## measured inputs only:
##
##   platform  — identity.hostPlatformId (compiled-in hostOs/hostCpu)
##   config    — canonical execution-config digest, conditions (c)
##   bundle    — lean_kernel_boundary.computeBundleDigest, condition (b)
##   toolchain — canonical_verification.captureToolchainIdentity (D2), condition (e)
##   epoch     — sha256(toolchain|config|bundle) = the EXECUTION semantic epoch
##   engineBuild — attestation_orchestrator.verifierEngineBuildId, condition (e):
##                 the content-based verifier build identity, observable for
##                 EVERY verdict class (green/red/refusal) — the state envelope
##                 is the run-level observation surface, so a run that produced
##                 no per-node certificate files (a DISPROVED subject, for
##                 instance) still binds to the verifier build that ran it.
##
## §A3: the value named `executionEpoch` below is the execution semantic epoch.
## It is NOT the CI epoch / cutover generation of docs/agents/ci_epoch_cutover.md;
## a CI generation number must never enter this identity.
##
## Fail-closed: a component that cannot be measured stays empty, so no reuse
## record and no restored state can match it.

import std/[algorithm, json, os, strutils]
import core/axiom_pragmas
import core/crypto/hash_kernel
import core/types/results
import core/trusted/env_access
import generated/build_env
import core/deterministic_cas_key
import core/trusted/semantic_profile
import verification/accounting/run_accounting
import verification/attestation_orchestrator
import verification/obligation/canonical_verification
import verification/obligation/golden_fixture_ir
import verification/obligation/identity
import verification/obligation/lean_kernel_boundary
import verification/obligation/measured_digests
import verification/semantic_set_derivation
import verification/tested_tree_closure

const
  contractInvocation* = "lake env lean --threads=1 <artifact>.lean"
  ## Canonical argv role literal — physical paths never enter the contract.
  contractWorkdirRole* = "<execution>"
  contractFsBoundaryRole* = "<subject>"
  contractNetworkPolicy* = "deny"
  contractResourcePolicy* = "cpu=1,mem=512MB"
  bundleDigestTimeoutMs* = 120_000

func canonicalExecutionContractForRun*(repoRoot: string): ExecutionContract {.raises: [].} =
  ## The run-level execution contract: identical shape on the write path
  ## (`ax prove`) and the read path (`ax report`), so a state written by one
  ## process re-validates against another process on the same host.
  ## `mountedInputs` is empty at run level — the per-unit input binding is
  ## covered by §15.3 condition (a), the subject fingerprint.
  canonicalExecutionContract(
    invocation = contractInvocation,
    platform = hostPlatformId,
    workdir = contractWorkdirRole,
    allowedEnv = @[
      EnvVarSpec(name: "AXIOM_LEAN_CMD", canonicalValue: canonicalizeEnvValue("AXIOM_LEAN_CMD", getAxiomEnv(evLeanCmd, ""), repoRoot)),
      EnvVarSpec(name: "PATH", canonicalValue: canonicalizeEnvValue("PATH", getAxiomEnv(evPath, ""), repoRoot)),
      EnvVarSpec(name: "TMPDIR", canonicalValue: canonicalizeEnvValue("TMPDIR", getAxiomEnv(evTmpDir, ""), repoRoot))
    ],
    fsBoundary = contractFsBoundaryRole,
    networkPolicy = contractNetworkPolicy,
    mountedInputs = "",
    resourcePolicy = contractResourcePolicy
  )

proc captureReuseVerificationContext*(repoRoot: string = ""): ReuseVerificationContext {.
  raises: [CatchableError], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Current reuse-verification context (execution path AND read path). The
  ## measured canonical execution-bundle fingerprint uses the same Lean
  ## resolution as the kernel check, so both sides of a comparison resolve the
  ## same binary (QUIRK(DEBT#427): an elan shim may point elsewhere).
  ## `repoRoot` is the subject root; empty preserves the process-cwd behavior
  ## for the read path. Producer and consumer MUST pass the same root or the
  ## execution-contract digest will not match.
  let contractRoot = if repoRoot.len > 0: repoRoot else: getCurrentDir()
  let leanCmd = getAxiomEnv(evLeanCmd, "")
  let resolvedCmd = if leanCmd.len > 0: leanCmd else: "lake env lean"
  let leanPath = try: resolveLeanBinaryPath() except CatchableError: ""
  let lakePath = findExe("lake")
  let bundleFp = computeBundleDigest(leanPath, lakePath, bundleDigestTimeoutMs, resolvedCmd)
  let configDigest = executionContractDigest(canonicalExecutionContractForRun(contractRoot))
  let toolchainIdentity = captureToolchainIdentity()
  result = ReuseVerificationContext(
    executionBundleFingerprint: bundleFp,
    executionConfigDigest: configDigest,
    toolchainIdentity: toolchainIdentity,
    currentEpoch: sha256Hex(toolchainIdentity & "|" & configDigest & "|" & bundleFp),
    verifierBuildId: verifierEngineBuildId(),
    platform: hostPlatformId
  )

# ---------------------------------------------------------------------------
# Phase 1a identity producers — the four CAS inputs
# ---------------------------------------------------------------------------
## These producers live in this trusted-closure member (not a new module) so the
## trusted-checker path set is unchanged. Pure composition/validation lives in
## `obligation/identity`; this module performs the I/O measurements.

proc captureHeadTreeOid*(repoRoot: string): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomDecision, axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The current tested tree, from git objects only (never the workdir file
  ## contents). The work-unit source closure is derived from this tree.
  let r = runGitOrErr(repoRoot, "rev-parse HEAD^{tree}")
  if r.isErr:
    return err("captureHeadTreeOid: " & r.error)
  let oid = r.get.strip()
  if not isHexLen(oid, 40):
    return err("captureHeadTreeOid: HEAD^{tree} is not a 40-hex tree OID: '" & oid & "'")
  ok(oid)

const runSubjectSchema* = "axiom.run-subject.v1"
  ## State-root provenance envelope: the Git subject a run was bound to.

proc captureRunSubject*(repoRoot: string): Result[JsonNode, string] {.
  raises: [CatchableError, OSError, Exception], axiomDecision, axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The run-level Git subject, measured once at prove start. This is the
  ## commit/tree pair the state document records; it is provenance for the
  ## read path, not a replacement for the per-unit source closure. Any
  ## unmeasured or non-canonical component fails closed, and a dirty tracked
  ## worktree is not bound to a tree that does not contain its bytes.
  let dirty = runGitOrErr(repoRoot, "status --porcelain --untracked-files=no")
  if dirty.isErr:
    return err("captureRunSubject: cannot inspect worktree: " & dirty.error)
  if dirty.get.strip.len > 0:
    return err("captureRunSubject: dirty tracked worktree; refusing to bind the run to a tree that does not contain it")
  let commit = runGitOrErr(repoRoot, "rev-parse HEAD")
  if commit.isErr:
    return err("captureRunSubject: " & commit.error)
  let tree = runGitOrErr(repoRoot, "rev-parse HEAD^{tree}")
  if tree.isErr:
    return err("captureRunSubject: " & tree.error)
  let commitOid = commit.get.strip()
  let treeOid = tree.get.strip()
  if not isHexLen(commitOid, 40):
    return err("captureRunSubject: HEAD is not a 40-hex commit OID: '" & commitOid & "'")
  if not isHexLen(treeOid, 40):
    return err("captureRunSubject: HEAD^{tree} is not a 40-hex tree OID: '" & treeOid & "'")
  ok(%*{
    "schemaVersion": runSubjectSchema,
    "commit": commitOid,
    "tree": treeOid})

func normalizeGitRemoteToSlug*(remoteUrl: string): Result[string, string] {.
    raises: [], axiomDecision.} =
  ## Normalize a git remote URL to `<owner>/<repo>` (execution-bound subject
  ## repository identity, docs/spec/ci_result_contract.md). Accepts
  ## https://host/owner/repo(.git), ssh://git@host/owner/repo(.git),
  ## git://host/owner/repo(.git) and scp-like git@host:owner/repo(.git).
  ## Local paths, file:// URLs and any path that is not exactly two segments
  ## are rejected (fail-closed). The returned spelling preserves the remote's
  ## owner/repo case; comparisons are case-insensitive at call sites.
  var s = remoteUrl.strip()
  if s.len == 0:
    return err("empty git remote URL")
  for c in s:
    if c in {'\r', '\n', '\t', ' '}:
      return err("git remote URL contains whitespace")
  var path = ""
  if "://" in s:
    let schemeEnd = s.find("://")
    let scheme = s[0 ..< schemeEnd].toLowerAscii()
    if scheme notin ["https", "http", "ssh", "git"]:
      return err("unsupported git remote URL scheme (local/file remotes are not a repository identity)")
    let afterScheme = s[schemeEnd + 3 .. ^1]
    let slash = afterScheme.find('/')
    if slash <= 0 or slash + 1 >= afterScheme.len:
      return err("git remote URL has no owner/repo path")
    path = afterScheme[slash + 1 .. ^1]
  elif ':' in s and not s.startsWith("/"):
    # scp-like syntax: [user@]host:owner/repo
    let colon = s.find(':')
    let hostPart = s[0 ..< colon]
    if '@' notin hostPart or colon + 1 >= s.len:
      return err("git remote URL is not a recognized owner/repo remote")
    path = s[colon + 1 .. ^1]
  else:
    return err("git remote URL is not a recognized owner/repo remote (local paths are rejected)")
  while path.endsWith("/"):
    path = path[0 ..< path.len - 1]
  if path.toLowerAscii().endsWith(".git"):
    path = path[0 ..< path.len - 4]
  while path.endsWith("/"):
    path = path[0 ..< path.len - 1]
  let parts = path.split('/')
  if parts.len != 2 or parts[0].len == 0 or parts[1].len == 0:
    return err("git remote owner/repo path must have exactly two segments")
  for part in parts:
    for c in part:
      if c notin {'a'..'z', 'A'..'Z', '0'..'9', '-', '_', '.'}:
        return err("git remote owner/repo contains unsupported characters")
  ok(parts[0] & "/" & parts[1])

proc captureRunSubjectRepository*(repoRoot: string): Result[string, string] {.
    raises: [CatchableError, OSError, Exception], axiomDecision,
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Measure the checkout's repository identity from its `origin` remote.
  ## Missing origin / unparseable URL fails closed.
  let r = runGitOrErr(repoRoot, "remote get-url origin")
  if r.isErr:
    return err("captureRunSubjectRepository: origin remote unmeasurable: " & r.error)
  let normalized = normalizeGitRemoteToSlug(r.get)
  if normalized.isErr:
    return err("captureRunSubjectRepository: " & normalized.error)
  ok(normalized.get)

proc captureExecutionBoundSubjectIdentity*(repoRoot: string):
    Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception],
    axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Execution-bound subject measurement (P1): Core directly measures the
  ## `--project` checkout — clean tracked worktree at the worktree top level,
  ## HEAD commit, HEAD^{tree}, and origin repository identity. Any missing
  ## component fails closed. Returns {repository, commit, tree}.
  let subjectRes = captureRunSubject(repoRoot)
  if subjectRes.isErr:
    return err(subjectRes.error)
  let topRes = runGitOrErr(repoRoot, "rev-parse --show-toplevel")
  if topRes.isErr:
    return err("subject worktree top level unmeasurable: " & topRes.error)
  var topPath = ""
  var rootPath = ""
  try:
    topPath = normalizedPath(absolutePath(topRes.get.strip()))
    rootPath = normalizedPath(absolutePath(repoRoot))
  except CatchableError:
    return err("subject root canonicalization failed (fail-closed)")
  if topPath != rootPath:
    return err("subject root is not the git worktree top level (fail-closed)")
  let repoRes = captureRunSubjectRepository(repoRoot)
  if repoRes.isErr:
    return err(repoRes.error)
  let subject = subjectRes.get
  ok(%*{
    "repository": repoRes.get,
    "commit": subject{"commit"}.getStr(""),
    "tree": subject{"tree"}.getStr("")
  })

proc executionBoundClaimRelation*(repoRoot, claimCommit,
    measuredCommit: string): Result[string, string] {.raises: [CatchableError,
    OSError, Exception], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Relation of the declared subject.commit claim to the measured checkout
  ## commit: `exact` (equal) or `ancestor` (claim is an ancestor of measured,
  ## e.g. a PR head claim verified on the merge / merge_group commit). An
  ## unrelated or absent claim commit fails closed.
  if not isHexLen(claimCommit, 40) or not isHexLen(measuredCommit, 40):
    return err("SUBJECT_MISMATCH: subject commit claim/measurement is not 40-hex (fail-closed)")
  if claimCommit == measuredCommit:
    return ok("exact")
  let r = runGitOrErr(repoRoot, "merge-base --is-ancestor " & claimCommit & " " & measuredCommit)
  if r.isOk:
    return ok("ancestor")
  err("SUBJECT_MISMATCH: declared subject.commit " & claimCommit &
    " is neither the measured checkout commit " & measuredCommit &
    " nor an ancestor of it (commit absent or unrelated; fail-closed)")

proc captureSourceClosureDigest*(
  repoRoot, treeOid, entryPath: string
): Result[SourceClosureDigest, string] {.
  raises: [CatchableError, OSError, Exception], axiomDecision, axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## ADR-0017/P2 source closure for one work unit: the entry source plus its
  ## transitive imports, derived from the tested tree. `nonReusable` findings
  ## fail closed (an unresolved/unpinned dependency never grants a REUSED).
  if entryPath.len == 0:
    return err("captureSourceClosureDigest: empty work-unit entry path")
  let derived = deriveTestedTreeClosure(repoRoot, treeOid, @[entryPath], @[])
  if derived.isErr:
    return err("captureSourceClosureDigest: " & derived.error)
  let closure = derived.get
  if closure.nonReusable.len > 0:
    return err("captureSourceClosureDigest: closure is not reusable — " &
      closure.nonReusable.join(" · "))
  newSourceClosureDigest(closure.sourceDigest)

func canonicalToolchainDigest*(
  axiomExeDigest, axiomSourceDigest, leanVersion, z3Version, lakeVersion, nimVersion: string;
  dependencyDigests: seq[string];
  runtimeDigest, evaluationImplDigest: string
): Result[ToolchainDigest, string] {.raises: [], axiomDecision.} =
  ## Validate every measured component, then compose the canonical execution
  ## bundle fingerprint. An unmeasured component is an error, never a silent
  ## empty segment: reuse must not outrun measurement.
  if not isCanonicalSha256Hex(axiomExeDigest):
    return err("toolchainDigest: axiom executable digest is not 64 lowercase hex")
  if not isCanonicalSha256Hex(axiomSourceDigest):
    return err("toolchainDigest: axiom source digest is not 64 lowercase hex")
  if leanVersion.len == 0:
    return err("toolchainDigest: lean version is unmeasured")
  if z3Version.len == 0:
    return err("toolchainDigest: z3 version is unmeasured")
  if lakeVersion.len == 0:
    return err("toolchainDigest: lake identity is unmeasured")
  if nimVersion.len == 0:
    return err("toolchainDigest: nim version is unmeasured")
  for dep in dependencyDigests:
    if not isCanonicalSha256Hex(dep):
      return err("toolchainDigest: dependency digest is not 64 lowercase hex")
  if not isCanonicalSha256Hex(runtimeDigest):
    return err("toolchainDigest: runtime digest is not 64 lowercase hex")
  if not isCanonicalSha256Hex(evaluationImplDigest):
    return err("toolchainDigest: evaluation implementation digest is not 64 lowercase hex")
  let fp = canonicalExecutionBundleFingerprint(
    axiomExeDigest, axiomSourceDigest, leanVersion, z3Version, lakeVersion,
    nimVersion, dependencyDigests, runtimeDigest, evaluationImplDigest)
  if not isCanonicalSha256Hex(fp):
    return err("toolchainDigest: canonical bundle fingerprint is not 64 lowercase hex")
  ok(ToolchainDigest(fp))

func hexNibble(c: char): int {.raises: [].} =
  if c >= '0' and c <= '9':
    ord(c) - ord('0')
  elif c >= 'a' and c <= 'f':
    ord(c) - ord('a') + 10
  else:
    -1

func hexToBytesLenient(value: string): seq[byte] {.raises: [], axiomDecision.} =
  ## Preserves the historical `canonical_cache.computeWorkUnitFingerprint`
  ## behavior: odd length → empty; non-hex nibbles map to zero.
  if value.len mod 2 != 0:
    return @[]
  result = newSeq[byte](value.len div 2)
  for i in 0 ..< result.len:
    let hi = max(0, hexNibble(value[i * 2]))
    let lo = max(0, hexNibble(value[i * 2 + 1]))
    result[i] = byte((hi shl 4) or lo)

func computeWorkUnitFingerprint*(
  sourceClosureDigest, toolchainDigest, contractDigest, executionConfigDigest: string
): WorkUnitFingerprint {.raises: [].} =
  ## Delegates to the ONE canonical composition in `obligation/identity`.
  ## Callers that hold typed inputs should use `workUnitFingerprint` below; this
  ## string form is kept for the existing CAS API.
  WorkUnitFingerprint(canonicalWorkUnitFingerprint(
    sourceClosureDigest, toolchainDigest, contractDigest, executionConfigDigest))

func workUnitFingerprint*(
  source: SourceClosureDigest;
  toolchain: ToolchainDigest;
  contract: ContractDigest;
  executionConfig: ExecutionConfigDigest
): WorkUnitFingerprint {.raises: [].} =
  computeWorkUnitFingerprint(
    string(source), string(toolchain), string(contract), string(executionConfig))

func makeWorkUnitIdentity*(
  source: SourceClosureDigest;
  toolchain: ToolchainDigest;
  contract: ContractDigest;
  executionConfig: ExecutionConfigDigest
): WorkUnitIdentity {.raises: [].} =
  WorkUnitIdentity(
    sourceClosureDigest: source,
    toolchainDigest: toolchain,
    contractDigest: contract,
    executionConfigDigest: executionConfig,
    fingerprint: workUnitFingerprint(source, toolchain, contract, executionConfig))

func computeExecutionConfigDigest*(
  timeoutMs: int;
  maxTargets: int;
  workdirAssertion: string;
  invocationParameters: seq[string]
): ExecutionConfigDigest {.raises: [].} =
  ## Canonical per-work-unit execution config: timeout, target bound, workdir
  ## assertion, and invocation parameters. Parameters are sorted so source
  ## order cannot move the digest.
  var params = invocationParameters
  params.sort()
  ExecutionConfigDigest(sha256Hex(
    "AXIOM-WORK-UNIT-EXECUTION-CONFIG-V1" &
    "|timeoutMs=" & $timeoutMs &
    "|maxTargets=" & $maxTargets &
    "|workdir=" & workdirAssertion &
    "|params=" & params.join(",")))

proc captureToolchainDigest*(repoRoot: string): Result[ToolchainDigest, string] {.
  raises: [CatchableError], axiomDecision, axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Canonical measured execution-bundle fingerprint. `computeBundleDigest`
  ## supplies the measured composition (binaries, manifests, lowering
  ## implementation, host); `canonicalExecutionBundleFingerprint` supplies the
  ## canonical bundle schema. Any unmeasured component fails closed.
  let leanCmd = getAxiomEnv(evLeanCmd, "")
  let resolvedCmd = if leanCmd.len > 0: leanCmd else: "lake env lean"
  let leanPath = resolveLeanBinaryPath()
  if leanPath.len == 0:
    return err("captureToolchainDigest: cannot resolve lean executable")
  let lakePath = findExe("lake")
  if lakePath.len == 0:
    return err("captureToolchainDigest: cannot resolve lake executable")
  let bundleDigest = computeBundleDigest(
    leanPath, lakePath, bundleDigestTimeoutMs, resolvedCmd)
  let axiomExeDigest = measuredBinaryDigest(getAppFilename())
  let axiomSourceDigest = BuildSourceHash
  var leanVersion = ""
  if fileExists(repoRoot / "lean-toolchain"):
    try:
      leanVersion = parseLeanToolchainPin(readFile(repoRoot / "lean-toolchain"))
    except CatchableError:
      leanVersion = ""
  let lakeVersion = measuredBinaryDigest(lakePath)
  let runtimeDigest = sha256Hex(hostPlatformId)
  let evalImplDigest =
    evaluationImplementationDigest(measureEvaluationImplementationDigests())
  canonicalToolchainDigest(
    axiomExeDigest, axiomSourceDigest, leanVersion, BuildEnvZ3Version,
    lakeVersion, $NimVersion, @[bundleDigest], runtimeDigest, evalImplDigest)

func captureContractDigest*(repoRoot: string): ContractDigest {.raises: [].} =
  ## The hermetic execution-contract digest, typed separately from the
  ## per-work-unit execution config.
  contractDigestOf(canonicalExecutionContractForRun(repoRoot))

func captureExecutionConfigDigest*(
  timeoutMs: int = bundleDigestTimeoutMs;
  maxTargets: int = 1
): ExecutionConfigDigest {.raises: [].} =
  ## Per-work-unit execution parameters outside the ExecutionContract. The
  ## source closure and contract already bind inputs/invocation; this binds the
  ## bounded driver parameters.
  computeExecutionConfigDigest(
    timeoutMs, maxTargets, contractWorkdirRole, @[])

type
  WorkUnitRunContext* = object
    ## Run-level identity measurements shared by every work unit. Toolchain
    ## capture is expensive and host-global; the source closure stays per
    ## entry. Fail-closed: a component that could not be measured is absent
    ## (the capture returns an error and no identity is emitted).
    repoRoot*: string
    treeOid*: string
    toolchainDigest*: ToolchainDigest
    contractDigest*: ContractDigest
    executionConfigDigest*: ExecutionConfigDigest

proc captureWorkUnitRunContext*(
  repoRoot: string;
  timeoutMs: int = bundleDigestTimeoutMs;
  maxTargets: int = 1
): Result[WorkUnitRunContext, string] {.
  raises: [CatchableError, OSError, Exception], axiomDecision, axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Measure the run-level half of the work-unit identity ONCE per run. The
  ## per-entry source closure is added by `captureWorkUnitIdentityForEntry`.
  ## Fail-closed: a dirty tracked worktree means the tested tree OID and the
  ## source bytes under it disagree; no identity may be emitted from that state.
  let dirty = runGitOrErr(repoRoot, "status --porcelain --untracked-files=no")
  if dirty.isErr:
    return err("captureWorkUnitRunContext: cannot inspect worktree: " & dirty.error)
  if dirty.get.strip.len > 0:
    return err("captureWorkUnitRunContext: dirty tracked worktree; " &
      "refusing to bind a source closure to a tree that does not contain it")
  let tree = captureHeadTreeOid(repoRoot)
  if tree.isErr:
    return err(tree.error)
  let toolchain = captureToolchainDigest(repoRoot)
  if toolchain.isErr:
    return err(toolchain.error)
  ok(WorkUnitRunContext(
    repoRoot: repoRoot,
    treeOid: tree.get,
    toolchainDigest: toolchain.get,
    contractDigest: captureContractDigest(repoRoot),
    executionConfigDigest: captureExecutionConfigDigest(timeoutMs, maxTargets)))

proc captureWorkUnitIdentityForEntry*(
  ctx: WorkUnitRunContext;
  entryPath: string
): Result[WorkUnitIdentity, string] {.
  raises: [CatchableError, OSError, Exception], axiomDecision, axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Compose one work unit's full identity from the shared run context and its
  ## own source closure. No partial identity is returned.
  let source = captureSourceClosureDigest(ctx.repoRoot, ctx.treeOid, entryPath)
  if source.isErr:
    return err(source.error)
  ok(makeWorkUnitIdentity(
    source.get,
    ctx.toolchainDigest,
    ctx.contractDigest,
    ctx.executionConfigDigest))

proc captureWorkUnitIdentity*(
  repoRoot, entryPath: string;
  timeoutMs: int = bundleDigestTimeoutMs;
  maxTargets: int = 1
): Result[WorkUnitIdentity, string] {.
  raises: [CatchableError, OSError, Exception], axiomDecision, axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Phase 1a producer entry point: all four CAS inputs, or an error. The
  ## caller must not emit a reuse record from a partial identity. Callers that
  ## bind many entries should capture the run context once and use
  ## `captureWorkUnitIdentityForEntry` instead.
  let runCtx = captureWorkUnitRunContext(repoRoot, timeoutMs, maxTargets)
  if runCtx.isErr:
    return err(runCtx.error)
  captureWorkUnitIdentityForEntry(runCtx.get(), entryPath)

# ---------------------------------------------------------------------------
# I/O boundary - fail-closed closure collection
# ---------------------------------------------------------------------------

proc fileDigestHexOrErr(path: string): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## sha256 over the raw bytes of ONE file - missing/unreadable/empty -> err
  ## (fail-closed). Empty digests are never substituted for missing data.
  if not fileExists(path):
    return err("judgment_cas: file not found (fail-closed): " & path)
  let bytes =
    try: readFile(path)
    except CatchableError as e:
      return err("judgment_cas: file unreadable (fail-closed): " & path & ": " & e.msg)
  if bytes.len == 0:
    return err("judgment_cas: file is empty (fail-closed): " & path)
  ok(sha256Hex(bytes))

proc collectChainedDigest*(paths: openArray[string]): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect], axiomDecision.} =
  ## Chained content digest over a FIXED path set in the given order
  ## (`<rel>:<bytes>\n` per member), fail-closed per member - the
  ## evidence_cas.collectChainedFileDigest pattern.
  var content = ""
  for rel in paths:
    if not fileExists(rel):
      return err("judgment_cas: chained digest input missing (fail-closed): " & rel)
    let bytes =
      try: readFile(rel)
      except CatchableError as e:
        return err("judgment_cas: chained digest input unreadable (fail-closed): " & rel & ": " & e.msg)
    content.add(rel & ":" & bytes & "\n")
  ok(sha256Hex(content))

proc judgmentRecordingPathsExist*(): bool {.raises: [].} =
  fileExists(S1aTestSourcePath)

func subjectFixturePaths*(s: JudgmentSubject): seq[string] {.raises: [].} =
  ## The subject's fixture set - closure component (3)'s input.
  # case-converted: s
  if s == jsS1aGolden:
    for p in GoldenFixturePaths: result.add(p)
  elif s == jsProofIntegrity:
    for p in ProofIntegrityFixturePaths: result.add(p)
  elif s == jsD2Golden:
    for p in D2GoldenFixturePaths: result.add(p)
  elif s == jsD2Persist:
    for p in D2PersistFixturePaths: result.add(p)

proc deriveSubjectTreeClosure*(s: JudgmentSubject; treeOid: string): Result[TestedTreeClosure, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect], axiomDecision.} =
  ## (1) + (3) from the TESTED TREE - the subject's test-source closure and its
  ## fixture set, derived from the tree's git objects (verification/
  ## tested_tree_closure.nim). Workdir-independent: the plan stage and the
  ## attest stage derive the SAME closure from the SAME tree.
  let derived =
    try: deriveTestedTreeClosure(".", treeOid, @[subjectTestSourcePath(s)],
        subjectFixturePaths(s))
    except CatchableError as e:
      return err("judgment_cas: tested-tree closure derivation raised (fail-closed): " & e.msg)
  if derived.isErr:
    return err(derived.error)
  if derived.get.nonReusable.len > 0:
    return err("judgment_cas: the tested-tree closure is not reusable \u{2014} " &
      derived.get.nonReusable.join(" \u{00b7} ") &
      " (fail-closed: an unresolved/unpinned dependency never grants a REUSED)")
  ok(derived.get)

proc collectTestSourceClosure*(treeOid: string): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect], axiomDecision.} =
  ## Closure component (1) - the s1a test source + its transitive import
  ## closure, derived from the TESTED TREE (v5: the v4 walk was a
  ## workdir-relative ONE-HOP measure - package-style imports never resolved,
  ## so the closure was 19 files with depth >= 2 = 0). Fail-closed.
  let derived = deriveSubjectTreeClosure(jsS1aGolden, treeOid)
  if derived.isErr:
    return err(derived.error)
  let h = derived.get.sourceDigest
  if h.len != 64:
    return err("judgment_cas: the tested-tree closure digest of " &
      S1aTestSourcePath & " is not a 64-hex digest (fail-closed): '" & h & "'")
  ok(h)

proc collectGoldenFixturesDigest*(treeOid: string): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect], axiomDecision.} =
  ## Closure component (3) - the 3 golden fixture files' digest, derived from
  ## the TESTED TREE's blob OIDs (v5; the v4 member was a workdir content
  ## digest).
  let derived = deriveSubjectTreeClosure(jsS1aGolden, treeOid)
  if derived.isErr:
    return err(derived.error)
  let h = derived.get.fixturesDigest
  if h.len != 64:
    return err("judgment_cas: the tested-tree fixture digest is not a 64-hex " &
      "digest (fail-closed): '" & h & "'")
  ok(h)

func subjectCompletenessKeys*(s: JudgmentSubject): array[4, string] {.
    raises: [].} =
  ## The closure's narrowing-only 4-key slot, per subject. s1a keeps the
  ## re-derived golden CompletenessEvidence keys (the landed wire). The
  ## extension subjects pin their EVIDENCE-SCHEMA ERA (schema | canonical
  ## member set | verdict vocabulary | fixture root set): a schema revision
  ## moves the key, so a record of the old era can never re-verify as the
  ## new one. Narrowing-only: they can turn a REUSED into an EXECUTED, and
  ## a stale-era record is never resurrected, never the reverse.
  # case-converted: s
  if s == jsS1aGolden:
    goldenCompletenessKeys()
  else:
    var members = ""
    if s == jsProofIntegrity:
      for i, name in CanonicalProofIntegrityCheckpoints:
        members.add(name & "=" & CanonicalProofIntegrityVerdicts[i] & ";")
    elif s == jsD2Golden:
      members = "receipt{executableDigest,inputIdentity,artifactIdentity," &
        "toolchainFingerprint};chain{artifact,execution,kaa,decision,result};"
    elif s == jsD2Persist:
      for name in CanonicalD2PersistLoopCheckpoints:
        members.add(name & "=true;")
    elif s == jsS1aGolden:
      discard
    var fixtures = ""
    if s == jsProofIntegrity:
      for p in ProofIntegrityFixturePaths: fixtures.add(p & ";")
    elif s == jsD2Golden:
      for p in D2GoldenFixturePaths: fixtures.add(p & ";")
    elif s == jsD2Persist:
      for p in D2PersistFixturePaths: fixtures.add(p & ";")
    elif s == jsS1aGolden:
      discard
    let prefix = "axiom.judgment.cas.subject." & subjectName(s)
    [sha256Hex(prefix & "|schema|" & subjectPayloadSchema(s)),
     sha256Hex(prefix & "|members|" & members),
     sha256Hex(prefix & "|verdict|" &
        (if s == jsProofIntegrity: JudgmentVerdictPredicatePassAll
         elif s == jsD2Golden: JudgmentVerdictAcceptAll
         elif s == jsD2Persist: JudgmentVerdictPersistLoopVerified
         else: JudgmentVerdictAcceptAll)),
     sha256Hex(prefix & "|fixtures|" & fixtures)]

proc subjectSourceClosure*(s: JudgmentSubject; treeOid: string): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect], axiomDecision.} =
  ## Closure component (1) for a subject - the subject's own test source +
  ## its transitive import closure, derived from the TESTED TREE (fail-closed).
  let derived = deriveSubjectTreeClosure(s, treeOid)
  if derived.isErr:
    return err(derived.error)
  let h = derived.get.sourceDigest
  if h.len != 64:
    return err("judgment_cas: the tested-tree closure digest of " &
      subjectTestSourcePath(s) & " is not a 64-hex digest (fail-closed): '" & h & "'")
  ok(h)

proc subjectFixturesDigest*(s: JudgmentSubject; treeOid: string): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect], axiomDecision.} =
  ## Closure component (3) for a subject - the fixture set's digest from the
  ## TESTED TREE's blob OIDs (an empty set is a valid, deterministic member).
  let derived = deriveSubjectTreeClosure(s, treeOid)
  if derived.isErr:
    return err(derived.error)
  let h = derived.get.fixturesDigest
  if h.len != 64:
    return err("judgment_cas: the tested-tree fixture digest for " &
      subjectName(s) & " is not a 64-hex digest (fail-closed): '" & h & "'")
  ok(h)

proc collectRecipeDigest*(): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect], axiomDecision.} =
  ## Closure component (6) - chained digest over the build-recipe set.
  collectChainedDigest(JudgmentRecipePaths)

func compilerPinsDigest*(): Result[string, string] {.raises: [], axiomDecision.} =
  ## Closure component (7) - NimVersion | SemanticProfileV1Hash | the Z3 pin,
  ## all compile-time constants of the executing binary. The Z3 pin is
  ## fail-closed (an identity that cannot name its Z3 pin is never derived),
  ## mirroring evidence_cas.collectZ3Pin.
  if BuildEnvZ3Version.len == 0:
    return err("judgment_cas: Z3 pin unavailable in build metadata (fail-closed)")
  ok(sha256Hex(
    "nim=" & $NimVersion &
    "|semanticProfile=" & SemanticProfileV1Hash &
    "|z3=" & BuildEnvZ3Version))

proc collectToolchainBundleDigest*(): Result[string, string] {.
  raises: [CatchableError], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect], axiomDecision.} =
  ## Closure component (3) - the measured toolchain bundle digest, resolved
  ## through the SAME resolution the kernel check uses (QUIRK(DEBT#427): an
  ## elan shim may point elsewhere - both sides of a comparison must resolve
  ## the same binary).
  let leanCmd = getEnv("AXIOM_LEAN_CMD", "")
  let resolvedCmd = if leanCmd.len > 0: leanCmd else: "lake env lean"
  let leanPath = resolveLeanBinaryPath()
  if leanPath.len == 0:
    return err("judgment_cas: cannot resolve lean executable (fail-closed)")
  let lakePath = findExe("lake")
  if lakePath.len == 0:
    return err("judgment_cas: cannot resolve lake executable (fail-closed)")
  ok(computeBundleDigest(leanPath, lakePath, bundleDigestTimeoutMs, resolvedCmd))

func judgmentWitnessPaths*(s: JudgmentSubject): seq[string] {.raises: [].} =
  ## The subject's known-input witness set W (contract sec.4.1 inclusion-witness):
  ## the recipe members, the subject's own test source + fixtures, and the
  ## declared computed staticRead targets (the k12 compile-input face -
  ## semantic_set_derivation.ComputedStaticReadTargets). The derivation
  ## authority refuses the whole closure when any member is absent from the
  ## tested tree or excluded by the no-effect table (W subset S and W intersect N = empty).
  result = @[]
  for p in JudgmentRecipePaths:
    result.add(p)
  result.add(subjectTestSourcePath(s))
  # case-converted: s
  if s == jsS1aGolden:
    for p in GoldenFixturePaths: result.add(p)
  elif s == jsProofIntegrity:
    for p in ProofIntegrityFixturePaths: result.add(p)
  elif s in {jsD2Golden, jsD2Persist}:
    discard
  for t in ComputedStaticReadTargets:
    result.add(t)

type
  JudgmentClosureBundle* = object
    ## The closure + the dependency audit trail. The plan stage records the
    ## notes in its decision file - every (b)/(c)/(d) dependency hit is
    ## recorded, never silently skipped.
    closure*: JudgmentClosure
    notes*: seq[string]
    diagnostics*: JudgmentClosureDiagnostics
      ## The same collection's per-component projection. A BY-PRODUCT of the
      ## values the closure was built with (no member is re-measured), for
      ## naming a diverging component at the armed attest.

proc collectJudgmentClosureBundle*(s: JudgmentSubject;
    probeTreeOid: string): Result[JudgmentClosureBundle, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The 9-component closure for ONE subject, plus the dependency audit
  ## trail. (1) (the subject's test-source closure) and (3) (its fixture set)
  ## are derived from the TESTED TREE's git objects (v5 - workdir-
  ## independent: the plan and the attest derive the same closure from the
  ## same tree); (5) is the SEMANTIC SET digest of the probe tree, derived by
  ## the single derivation authority; (4)(6)(7)(8)(9) stay executor/process-measured
  ## (unchanged). The probe OID never enters the key (b-probe-tree p2) and no
  ## base-tree OID does either (v1.0.4 p2 - no tree OID anywhere in the
  ## wire). An unresolvable probe, a witness violation, an unparsable source
  ## or a non-reusable dependency is an err (fail-closed -> EXECUTED, p4).
  let sem =
    try: deriveSemanticSet(".", probeTreeOid, judgmentWitnessPaths(s))
    except CatchableError as e:
      return err("judgment_cas: semantic set derivation raised (fail-closed): " & e.msg)
  if sem.isErr: return err(sem.error)
  let treeClosure = deriveSubjectTreeClosure(s, probeTreeOid)
  if treeClosure.isErr: return err(treeClosure.error)
  var c = JudgmentClosure(
    testSourceClosure: treeClosure.get.sourceDigest,
    goldenFixtures: treeClosure.get.fixturesDigest,
    toolchainBundle: "",
    semanticSetDigest: sem.get.semanticDigest,
    envSnapshot: "",
    recipe: "",
    compilerPins: "",
    executionConfig: "",
    completenessKeys: subjectCompletenessKeys(s),
    schemaVersion: $VERIFICATION_SCHEMA_VERSION,
    pinIdentity: treeClosure.get.pinIdentity)
  let bundle = collectToolchainBundleDigest()
  if bundle.isErr: return err(bundle.error)
  c.toolchainBundle = bundle.get
  let recipe = collectRecipeDigest()
  if recipe.isErr: return err(recipe.error)
  c.recipe = recipe.get
  let pins = compilerPinsDigest()
  if pins.isErr: return err(pins.error)
  c.compilerPins = pins.get
  c.executionConfig = executionContractDigest(
    canonicalExecutionContractForRun(getCurrentDir()))
  let envParts = envSnapshotParts(
    getEnv("PATH", ""), getEnv("TMPDIR", ""), getEnv("AXIOM_LEAN_CMD", ""),
    getEnv("AXIOM_IRCHECK_CMD", ""), getEnv("AXIOM_STATE_DIR", ""),
    getCurrentDir())
  c.envSnapshot = envSnapshotDigestFromParts(envParts)
  let problem = validateJudgmentClosure(c)
  if problem.len > 0:
    return err(problem)
  var diagnostics = closureDiagnosticsOf(c)
  for i in 0 ..< envParts.len:
    diagnostics.envPartDigests[i] = sha256Hex(envParts[i])
  ok(JudgmentClosureBundle(closure: c, notes: treeClosure.get.notes,
    diagnostics: diagnostics))

proc collectJudgmentClosure*(probeTreeOid: string): Result[JudgmentClosure, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect], axiomDecision.} =
  ## The s1a closure (the landed subject) - the bundle's closure.
  let bundle = collectJudgmentClosureBundle(jsS1aGolden, probeTreeOid)
  if bundle.isErr: return err(bundle.error)
  ok(bundle.get.closure)

proc collectJudgmentClosureFor*(s: JudgmentSubject;
    probeTreeOid: string): Result[JudgmentClosure, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The same 9-component machine, per subject: the subject's own test-source
  ## transitive closure ((1)+(2)), its own fixture set ((3)), and its own
  ## narrowing-only completeness keys. Component (5) is the SHARED semantic
  ## set digest of the probe tree (the subject's witness set still spans its
  ## own known inputs). Every other component ((4) toolchain bundle, (6) env
  ## snapshot, (7) recipe, (8) compiler pins, (9) execution config) is SHARED
  ## machinery - the same measured values the s1a closure carries. The probe
  ## OID never enters the key (b-probe-tree p2) and no base-tree OID does
  ## either (v1.0.4 p2 - no tree OID anywhere in the wire).
  let bundle = collectJudgmentClosureBundle(s, probeTreeOid)
  if bundle.isErr: return err(bundle.error)
  ok(bundle.get.closure)

{.pop.}
