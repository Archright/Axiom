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
import verification/accounting/run_accounting
import verification/attestation_orchestrator
import verification/obligation/canonical_verification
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

{.pop.}