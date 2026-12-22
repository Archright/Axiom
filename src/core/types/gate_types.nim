import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}

## gate_types.nim — SSOT for architecture gate and certificate directive types.
## Extracted from domain_types.nim (Phase B-4).

import core/types/certificate_types
import core/trusted/axiom_pragmas_lite
import std/[os, strutils, tables]

type
  ArchitectureGateSeverity* = enum
    agWarning
    agBlocking

  ArchitectureViolation* = object
    checkName*: string
    ruleId*: string
    severity*: ArchitectureGateSeverity
    message*: string
    affectedFunctions*: seq[string]

  ArchitecturePrinciplesGate* = object
    warnings*: int
    blockingFailures*: int
    totalPenalty*: float
    violations*: seq[ArchitectureViolation]

  AuditTrailViolation* = object
    functionName*: string
    ruleId*: string
    severity*: ArchitectureGateSeverity
    message*: string

  AuditTrailGate* = object
    violations*: seq[AuditTrailViolation]
    blockingFailures*: int

  GlobalInfluenceViolation* = object
    functionName*: string
    ruleId*: string
    severity*: ArchitectureGateSeverity
    message*: string
    influencer*: string
    affectedNodes*: seq[string]
    reason*: string

  GlobalInfluenceGate* = object
    violations*: seq[GlobalInfluenceViolation]
    blockingFailures*: int

  TypeIntegrityViolation* = object
    functionName*: string
    ruleId*: string
    severity*: ArchitectureGateSeverity
    message*: string
    affectedNodes*: seq[string]

  TypeIntegrityGate* = object
    violations*: seq[TypeIntegrityViolation]
    blockingFailures*: int

  SymbolicInvariantViolation* = object
    functionName*: string
    ruleId*: string
    severity*: ArchitectureGateSeverity
    message*: string
    affectedNodes*: seq[string]

  SymbolicInvariantGate* = object
    violations*: seq[SymbolicInvariantViolation]
    blockingFailures*: int

  SemanticIntegrityViolation* = object
    functionName*: string
    ruleId*: string
    severity*: ArchitectureGateSeverity
    message*: string
    affectedNodes*: seq[string]
    nimInvariant*: string
    leanProposition*: string

  SemanticIntegrityGate* = object
    violations*: seq[SemanticIntegrityViolation]
    blockingFailures*: int
    validatedCount*: int
    semanticHallucinations*: int

  # Gate Layer Purity: Data-Centric Contracts (Phase 2)
  # Gate procs MUST NOT mutate FunctionCertificate directly.
  # They produce read-only GateDirectiveBundle[T] containing:
  #   1. gateResult: the analysis result object (*Gate)
  #   2. directives: seq[CertificateDirective] describing mutations to apply
  # Actual mutation is performed by certificate_applier.nim (Infra layer).
  # See: AGENTS.md §0.3 First-Principles, docs/history/phase2-gate-purity.md

  CertificateDirectiveKind* = enum
    cdkSetStatus       ## Change certificate status + reason
    cdkSetLinkage      ## Change linkageVerified field
    cdkSetField        ## Extension point for future field mutations

  CertificateDirective* = object
    functionName*: string               ## Target function's qualifiedName
    kind*: CertificateDirectiveKind
    status*: CertificateStatus          ## For cdkSetStatus
    reason*: string                     ## For cdkSetStatus
    linkageVerified*: bool              ## For cdkSetLinkage
    fieldName*: string                  ## For cdkSetField (extension)
    fieldValue*: string                 ## For cdkSetField (extension)

  GateDirectiveBundle*[T] = object
    gateResult*: T                      ## The analysis result (*Gate)
    directives*: seq[CertificateDirective]

  # ── Gate Failure Category (shared between core/ and gate/ layers) ──
  # SSOT: failure classification for type-safe cache policy.
  # gate/gate_types.nim re-exports this; core/gate/gate_memo.nim imports directly.
  FailureCategory* = enum
    fcPermanent   ## 영구 실패: 설정 누락, 권한 부족 — 캐시 안 함 (TTL=0)
    fcTransient   ## 일시적 실패: uncommitted changes, 네트워크 — 캐시 가능 (TTL=300)
    fcValidation  ## 검증 실패: 코드 로직 위반 — CAS 영구 캐시 (TTL=0, content-addressed invalidation)
    fcUnknown     ## 알 수 없는 상태: 분류 불가능 — theater detection, 안전 측 실패 (TTL=0)

  # ── Gate Hermeticity (cache policy determinism) ──
  # SSOT: classifies whether a gate's result depends only on declared inputs
  # (hermetic) or on external mutable state (transient).
  # Hermetic gates cache both PASS and FAIL (deterministic given inputs).
  # Transient gates never cache FAIL (external state may change between runs).
  GateHermeticity* = enum
    ghHermetic   ## 결과가 선언된 입력 + 파일 변경에만 의존 — PASS/FAIL 모두 CAS 캐싱
    ghTransient  ## 외부 상태 의존 (네트워크, git config, CLI) — FAIL 캐싱 금지

const FailCacheTtlSec* = 300  ## Cache TTL for transient failures (seconds)

func cacheTtl*(cat: FailureCategory): int =
  ## Cache TTL by failure category.
  ## Used in gate_contract.nim for failure category caching.
  # case-converted: cat
  if cat == fcPermanent: result = 0
  elif cat == fcTransient: result = FailCacheTtlSec
  elif cat == fcValidation: result = 0
  elif cat == fcUnknown: result = 0

{.push raises: [CatchableError].}
# ---------------------------------------------------------------------------
# Memo outcome axis and evidence types (moved from gate_memo.nim)
# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# Outcome axis: verdict vs. execution state
# ---------------------------------------------------------------------------
# `result: bool` alone conflates two different claims: "this gate FAILED" (a
# verdict about the property it checks) and "this gate could not be evaluated"
# (a statement about the tool). Only the first may be memoized as durable truth
# - a tool that failed to run says nothing about the property it was asked to
# check, so promoting it to a verdict is false authority.
#
# A FAIL therefore carries a verdict only when it carries failure evidence. The
# evidence test is the same fail-closed reading the decision algebra applies to
# an absent summary count (`src/core/utils/decision_algebra.nim` `countOrUnset`):
# "no failures recorded" is a claim that must be readable to be believed.
# ---------------------------------------------------------------------------
type
  MemoOutcome* = enum
    moVerdictPass   ## the gate was evaluated and passed - durable verdict
    moVerdictFail   ## the gate was evaluated and rejected with evidence - durable verdict
    moNotEvaluated  ## no evaluable result - execution state, never a verdict

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func classifyMemoOutcome*(passed: bool; category: FailureCategory;
                          reason: string): MemoOutcome {.inline, raises: [].} =
  ## Split a recorded gate outcome into the verdict axis and the execution-state
  ## axis. Total and deterministic: every (result, category, reason) triple lands
  ## on exactly one outcome, and anything unreadable as a verdict fails closed to
  ## moNotEvaluated.
  if passed:
    return moVerdictPass
  if category in {fcPermanent, fcUnknown}:
    return moNotEvaluated
  if reason.strip().len == 0:
    return moNotEvaluated
  moVerdictFail

type
  MemoFinding* = tuple[file: string, line: int, detail: string]
    ## Structured decision-finding coordinates - the durable evidence shape of
    ## a memoized FAIL (DEBT#471). Quoted stdout prose is never the reason of
    ## record; the coordinate tuple (file, line, rule/detail) is.

  GateMemoEntry* = tuple[
    compositeLockHash: string,
    result: bool,
    timestamp: int64,
    failureCategory: FailureCategory,
    failureReason: string,
    findings: seq[MemoFinding]]
  MemoIndex* = object
    entries*: Table[string, GateMemoEntry]

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func classifyStructuredMemoOutcome*(passed: bool; category: FailureCategory;
                                    reason: string;
                                    findings: seq[MemoFinding]): MemoOutcome {.inline, raises: [].} =
  ## classifyMemoOutcome extended with structured evidence: finding coordinates
  ## are failure evidence, so a FAIL that carries findings but no prose is
  ## still a durable verdict (DEBT#471 value closure). Total and deterministic
  ## - anything unreadable as a verdict fails closed to moNotEvaluated.
  if passed:
    return moVerdictPass
  if category in {fcPermanent, fcUnknown}:
    return moNotEvaluated
  if reason.strip().len == 0 and findings.len == 0:
    return moNotEvaluated
  moVerdictFail

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func renderMemoFindings*(findings: seq[MemoFinding]): string {.raises: [].} =
  ## Current-vocabulary replay renderer (DEBT#471 read-time closure): a memo
  ## HIT is rendered from stored finding coordinates by TODAY's formatter -
  ## never by echoing the prose that was current when the entry was written.
  ## Empty findings (legacy entries) render to "".
  if findings.len == 0:
    return ""
  var parts: seq[string] = @[]
  for f in findings:
    if f.detail.len > 0:
      parts.add(f.file & ":" & $f.line & " (" & f.detail & ")")
    else:
      parts.add(f.file & ":" & $f.line)
  parts.join("; ")

# ---------------------------------------------------------------------------
# CAS (Content-Addressed Storage) addressing (moved from gate_memo.nim)
# ---------------------------------------------------------------------------
# =============================================================================
# CAS (Content-Addressed Storage) Addressing for Memo Entries
# =============================================================================
# True CAS: filenames ARE the SHA-256 hash of their content.
# Directory layout: epoch_<N>/<hash[:2]>/<hash[2:]>
# File existence IS integrity proof - no sidecar files needed.
# =============================================================================

const GateMemoBaseDir* = ".axiom/cache/gate_memo"
  ## Single source of truth for gate memo storage location.
  ## DEBT#237: Unified with binary CAS at .axiom/cache/ to eliminate split-brain.
type CasAddress* = distinct string
  ## A 64-char hex SHA-256 hash that uniquely identifies content.
  ## The first 2 chars form the subdirectory, the remaining 62 form the filename.
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
# -- Context-token wire format `<treeHash>_<nonce>` ----------------------------
# The pre-commit gates may be skipped when the same staged index was already
# verified in this session. Only the tree half of the token carries meaning; the
# nonce keeps every run's token distinct so a token can never be mistaken for one
# from an earlier run. The writer (`axiom-gate commit`) and both readers
# (`axiom-gate hook`, `bin/gate_hook`) share this predicate - before it existed the
# writer emitted a bare tree id while the readers parsed a two-field composite, so
# the skip was unreachable on one lane and would have disagreed with the other had
# it ever fired.

func receiptConfirmsPass*(contextId, currentTree, receiptTree: string;
                          receiptFailedCount: int): bool {.raises: [].} =
  ## Fail-closed short-circuit predicate (Theater Section 0.9). The gates may be skipped
  ## ONLY when the token names the staged index that is on disk now AND the
  ## receipt was written for that same tree by a run that reported zero failures.
  ## Anything stale, missing, corrupt or unmatched evaluates false, which leaves
  ## the caller on the gate path.
  ##
  ## The token's tree half is its leading `_`-separated field; a legacy bare tree
  ## id has no separator and so resolves to itself.
  let tree = contextId.split("_", maxSplit = 1)[0]
  currentTree.len > 0 and tree == currentTree and
    tree == receiptTree and receiptFailedCount == 0

func casSubdir*(ca: CasAddress): string {.inline, raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The 2-char directory prefix (hash[:2]).
  string(ca)[0..1]
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func casFilename*(ca: CasAddress): string {.inline, raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The 62-char filename portion (hash[2:]).
  string(ca)[2..^1]
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func casPath*(epochDir: string; ca: CasAddress): string {.inline, raises: [].} =
  ## Full CAS path: epochDir / hash[:2] / hash[2:]
  epochDir / ca.casSubdir() / ca.casFilename()
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func isValid*(ca: CasAddress): bool {.inline, raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## True if the address is a valid 64-char hex string.
  string(ca).len == 64

# ---------------------------------------------------------------------------
# Composite hash comparison constants and helpers (moved from gate_memo.nim)
# ---------------------------------------------------------------------------
type
  HashDiffReport* = object
    changed*: seq[string]
    details*: seq[tuple[name, oldHash, newHash: string]]

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func compareCompositeComponents*(
    oldComposite, newComposite: string;
    oldComponents, newComponents: seq[tuple[name, hash: string]]): HashDiffReport {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Compare two composite hash states component by component.
  ## Returns which components changed.
  result.changed = @[]
  result.details = @[]
  if oldComposite == newComposite:
    return  # Identical
  for i in 0 ..< min(oldComponents.len, newComponents.len):
    if oldComponents[i].hash != newComponents[i].hash:
      result.changed.add(oldComponents[i].name)
      result.details.add((oldComponents[i].name, oldComponents[i].hash, newComponents[i].hash))

const HashComponents* = [
  "inputFiles",
  "gateSource",
  "repoRoot",
  "buildEnv",
  "subtreeRoot",
  "binaryHash",
  "envHash",
  "toolchainSalt",
  "transitiveHash",
]


{.pop.}
