import core/trusted/layer_declaration
axiomLayer "presentation"
# axiomIoBoundary — the lane executes the pinned `charon cargo` extraction
# (subprocess), reads subject/state files and, when armed, appends the
# extraction provenance record to the local-git side-ref ledger. Every I/O proc
# carries an explicit axiomEffect pragma — §0.6 permits proc at the I/O
# boundary (the charon_runner.nim / rust_rust_pipeline.nim discipline).
{.push raises: [].}

## Rust subject lane CLI (feat/rust-lane-live-cli) — the delegation target of
## `ax prove --project <cargo-crate>`. When the explicit `--project` subject
## root carries a `Cargo.toml`, the engine hands the run to THIS module and the
## entire Nim pipeline is skipped; with `--project` absent or pointing at a
## non-cargo directory this file is never entered (zero behavior change).
##
## The lane OWNS no verification logic, no verdict vocabulary, no gate and no
## authority — it is CLI plumbing that CHAINS the existing, individually
## verified pieces:
##
##   scope lock (rust_targets, validateRustScopeSection — fail-closed)
##     → pinned charon extraction (charon_runner.runPinnedCharonCargo; the
##       identity gate dominates — a non-matching charon NEVER reaches cargo;
##       the produced LLBC is the ONLY LLBC this lane consumes: no fallback to
##       any pre-existing file, the committed fixture LLBC is test-only input)
##     → LLBC fun_decl enumeration (llbcFunDeclCoverage — the producer's own
##       structured-name SSOT: free functions = the Ident-path join;
##       inherent-impl methods = the owner's nominal Adt path + method,
##       intern-resolved; scalar-owner impls are unaddressable and skipped,
##       Q11). The enumeration's OWN accounting is observable as one
##       `addressability:` log line (`named` / `skipped` / the closed
##       skip-reason breakdown, issue #219): the documented scope limit made
##       COUNTABLE — never widened, and never a report field
##     → per-target classification:
##         a. producer grammar rejection (rustSubjectOutcome →
##            outcomeOutOfScopeUnknown) → "unknown", fail-closed out-of-subset.
##         b. differential not agreed (verdict != eaAgree) → "unknown",
##            fail-closed BEFORE the declared check (no partial evidence).
##         c. symbol not declared in rust_targets → the DECLARATION-FREE
##            guard attempt (rust_rust_pipeline.rustGuardObligationAttempt):
##            one kernel proof attempt per mechanical checked-add goal and,
##            on kernel decline, a Z3 `ranges ∧ ¬goal` query whose model is
##            logged (log lines only). STILL "unknown" — non-claiming by
##            contract (no spec, no certificate, no KAA).
##         d. declared + extraction agreed → closed spec parse (identifiers,
##            non-negative integer literals, binary +, ==, parentheses —
##            anything else fail-closed) → the EXISTING issuance chain
##            (rust_rust_pipeline.rustSubjectIssuance) with extraction
##            provenance armed (subjectRoot + produced llbcPath + EvidenceCas
##            process-local ledger transport when configured).
##         e. issuance blocks surface VERBATIM (honest-failure protocol):
##            issued → "verified"; kernel decline → counterexample
##            confirmation attempted in-pipeline (confirmed → "failed");
##            provenance → PENDING "unknown".
##
## KERNEL-DECLINE COUNTEREXAMPLE PATH — the declared lane attempts
## confirmation INSIDE rustSubjectIssuance: the SMT query (rustCanonicalToIr
## FuncDef + irToSmtScript + Z3) asserts the theorem's hypothesis domain
## (type ranges ∪ body-derived overflow conditions) and negates the spec
## post, so a SAT model is an IN-DOMAIN candidate; its `get-model` bindings
## project into replay input literals (rust_symbolic_test_synth
## .modelToRustTestInputs → rust_replay_adapter.replayConfirmedRustDisproof)
## and only a replay AGREEMENT flips the entry to "failed" (blockReason
## carries the payload; blockStage stays "kernel"). Any unsealed step keeps
## the cvUnresolved precedent (batch_uap/ir_pipeline_runner.nim:1450-1458):
## "unknown", never fabricated literals. The UNDECLARED lane's guard attempt
## replays its SAT candidates only as an OBSERVATION (the overflow-discretion
## class, out-of-subset per §3 of the certified subset): with the subject's
## crate module bound (src/lib.rs), a replayed OVERFLOW panic confirms the
## counterexample in the reason text ("VIOLATED … profile-bound, not language
## semantics") while the entry classification stays "unknown" — non-claiming
## by contract (no spec, no certificate, no KAA) — and the model literals,
## panic report and measured replay toolchain travel ONLY on the log lines,
## never inside a reason.
##
## BATCH MODE (§10.8, v1 amendment 2026-12-13) — `ax prove --project <crate>`
## WITHOUT `--target`: the candidate set is EXACTLY the scope lock's
## `rust_targets` in declaration order (the lock IS the target manifest; no
## separate manifest file and no new CLI flag). `coverage.addressable` is the
## declared batch size while `coverage.total` stays the measured raw
## declaration count, and every declared target owns one report row
## `{name, module, irHash, status, reason, reused?}` — the report is never
## truncated to successful rows. Per-target §6c identity sidecars live under
## `targets/<sha256Hex(module || 0x00 || symbol)>/`; certificates stay in the
## shared content-addressed vault. A re-run reuses a certificate only when the
## certificate, the vault manifest row and the previous sidecar's identity
## section all agree with the freshly measured identity — status/identity stay
## unchanged and the row carries `"reused": true`; a mismatch re-proves, a
## malformed artifact fails that target closed. `--target` keeps the v1
## single-target shape (row schema, sidecar path and identityBundleDigest).
##
## EXIT SEMANTICS — derived, never invented: the report document carries the
## run summary (verified / failedCount / timeoutCount / verifiedRatio /
## statusCounts) and the exit code is the EXISTING single rule
## (wf_runners.axProofShortcutExitCode → decision_algebra.projectRunOutcome →
## cli_outcome.runExitCode), including the AXIOM_REQUIRE_PERFECT_ASI=1 gate.
## Lane-local additions: a spec-decode failure is a per-target "error" entry
## and sets summary.blockingFailure (the existing fail-closed lever inside
## axProofShortcutExitCode → exit 1); target-RESOLUTION failures (missing
## scope lock, --target NotFound/Ambiguous) never produce a report — they are
## CliError INVALID_INPUT (exit 3), the engine's own channel.

import std/[algorithm, json, options, os, strutils, tables, unicode]

import cli/cert_cli  # DefaultLedgerRepo — the ledger repo SSOT constant
import cli/cli_outcome
import cli/wf_runners  # axProofShortcutExitCode — THE run-exit rule
import core/crypto/hash_kernel
import core/json/json_utils
import core/results
import core/trusted/axiom_ir
import core/trusted/axiom_ir_helpers
import core/trusted/axiom_pragmas
  # (also provides validateRustScopeSection — axiom_pragmas_procs is an
  # include fragment of core/axiom_pragmas, never imported directly)
import core/trusted/env_access
  # (re-exports env_types: EnvVar + getAxiomEnv; the direct import is
  # redundant and pushes the layer import count past its anchored budget)
import core/trusted/rust_canonical  # RustCanonical field access (params)
import core/types/vkd_types  # initKernelRatio — the ratio SSOT constructor
import core/context/run_context
  # collectSubjectFileSet + sha256FileT + D1 fingerprint primitives — the
  # §6c v2 subject.sourceFingerprint measurement reuses the ONE D1 discipline
import core/topology/node_filter  # rustSourcePolicy — the D1 `.rs` policy
import core/utils/canonical_projection  # sortedCanonicalJson — THE canonical form
import core/utils/constants  # axiomReportSchemaVersion + §6c v2 constants
import core/utils/repo_root  # resolveRepoRoot — repo anchor for the Lean worker legs
import verification/accounting/execution_context  # executionBoundClaimRelation — external-subject lock commit binding
import verification/attestation_orchestrator  # currentUtcTimestamp
import verification/cert_vault_role  # resolveVaultDirForWrite — DECISION-0622
import verification/charon_runner
import verification/evidence_ledger  # EvidenceCasRefName — the side ref the extraction record lands on
import verification/extraction_agreement  # ea* verdict vocabulary
import verification/extraction_provenance
import verification/rust_input_contract
  # fileSha256Hex + rustToolchainIdentityToken/validate — the §6c v2
  # measurement primitives (cli→verification has existing precedent)
import verification/rust_extraction_agreement  # leanOleanPreflightReason (lane preflight); rustF64IsFinitePredicate / rustF64IsNanPredicate (v1.9/v1.10 spec predicates)
import verification/ledger_side_ref  # liveLedgerTransport / localGitLedgerTransport / LedgerTransport
import verification/llbc_to_canonical
  # RustFileTableRejection — the structured producer rejection facts;
  # llbcFunDeclNamePaths — the enumeration SSOT (the candidate names are the
  # producer's own structured match keys, ONE source of name semantics)
import verification/rust_obligation_render
  # renderRustObligationLean — the §10.8 §4 reuse propositionHash (the SAME
  # renderer the issuance chain calls: one rendered proposition, one digest)
import verification/rust_replay_adapter
  # subjectGitIdentity + rustToolchainFingerprint — §6c v2 measured anchors
import verification/rust_rust_pipeline
import verification/unified_trajectory  # logStage/skReport — the trajectory SSOT the engine's report stage uses
import verification/vault_manifest      # loadManifest / mergeResult / atomicWriteManifest (#247)
import verification/certificate_identity  # certificateVaultKey (#1731)

# ---------------------------------------------------------------------------
# Types
# ---------------------------------------------------------------------------

type RustLaneCliReport* = object
  ## The lane's report, projected by the engine hook into the existing
  ## ProofReport channel (outputJson → stdout block, logLines → stderr block,
  ## exitCode → the single exit boundary). Defined here — NOT ProofReport —
  ## so the lane never imports the engine (no cycle).
  outputJson*: string
  logLines*: seq[string]
  exitCode*: int

type SpecParseResult* = object
  ok*: bool
  expr*: IRExpr
  sort*: RustType          ## the term's type (int kind vs bool kind)
  isProp*: bool            ## bool PROP (comparison/combinator) vs VALUE (0/1)
  reason*: string

type SpecTypeEnvEntry* = tuple[name: string, ty: RustType]

func isSpecIdentStart(c: char): bool {.raises: [].} = c in {'a'..'z', '_'}
func isSpecIdentChar(c: char): bool {.raises: [].} = c in {'a'..'z', '0'..'9', '_'}

type SpecAdmittedFieldRead* = object
  ## v2.21 (issue #1731): one body-inferred typed read-only field projection
  ## admitted as the parse-time identity anchor for spec field selectors.
  receiver*: string
  identity*: RustFieldReadIdentity

type SpecFieldMatch = object
  ok, ambiguous: bool
  identity: RustFieldReadIdentity
  reason: string

func specAdmittedFieldReads*(canonical: RustCanonical):
    seq[SpecAdmittedFieldRead] {.raises: [].} =
  ## v2.21 (issue #1731): collect the body-inferred typed field-read identities
  ## of one canonical body in statement order. A spec field selector is admitted
  ## only when it matches one of these identities exactly.
  for s in canonical.body:
    if s.kind == rskAssign and s.rvalue.kind == rrvFieldRead:
      result.add(SpecAdmittedFieldRead(
        receiver: s.rvalue.fieldReadOperand.place,
        identity: s.rvalue.fieldReadIdentity))

func specFieldIdentityExact(a, b: RustFieldReadIdentity): bool {.raises: [].} =
  a.ownerType.kind == b.ownerType.kind and
    a.ownerType.widthBits == b.ownerType.widthBits and
    a.ownerType.signedness == b.ownerType.signedness and
    a.ownerType.typeTag == b.ownerType.typeTag and
    a.receiverType.kind == b.receiverType.kind and
    a.receiverType.widthBits == b.receiverType.widthBits and
    a.receiverType.signedness == b.receiverType.signedness and
    a.receiverType.typeTag == b.receiverType.typeTag and
    a.ownerAdtId == b.ownerAdtId and a.fieldName == b.fieldName and
    a.fieldPath == b.fieldPath and
    a.fieldType.kind == b.fieldType.kind and
    a.fieldType.widthBits == b.fieldType.widthBits and
    a.fieldType.signedness == b.fieldType.signedness and
    a.fieldType.typeTag == b.fieldType.typeTag

func specSelectAdmittedFieldRead(paramTy: RustType; receiver: string;
    path: seq[string]; admitted: seq[SpecAdmittedFieldRead]): SpecFieldMatch {.
    raises: [].} =
  ## v2.21 (issue #1731): match one dotted spec field selector against the
  ## body-inferred read identities. The receiver parameter must be a declared
  ## shared reference `&Owner` (never `&mut` or a value), the path must be the
  ## admitted single-step field path, and the matched identity must agree on
  ## receiver tag, owner rtyAdt tag, field name, layout index cap, type_decls
  ## id cap and declared scalar sort. Zero matches or conflicting matches fail
  ## closed with named reasons.
  if paramTy.kind != rtyRef:
    return SpecFieldMatch(reason: "spec 'post' field selector receiver '" &
      receiver & "' must be a shared reference &Owner parameter - outside the closed grammar")
  let owner = rustHeapHandleReferent(paramTy.typeTag)
  if owner.len == 0 or not rustFieldSelectorOwnerSupported(owner):
    return SpecFieldMatch(reason: "spec 'post' field selector receiver '" &
      receiver & "' must be a shared reference &Owner parameter (&mut, scalar " &
      "and non-nominal owners fail closed) - outside the closed grammar")
  if path.len != 1:
    return SpecFieldMatch(reason: "spec 'post' field selector '" & receiver &
      "." & path.join(".") & "' field path depth " & $path.len &
      " exceeds the admitted single-step body-read path cap (no admitted " &
      "body-read identity) - fail-closed")
  let field = path[0]
  if not rustFieldSelectorFieldSupported(field):
    return SpecFieldMatch(reason: "spec 'post' field selector field '" & field &
      "' is outside the closed Rust field identifier grammar - fail-closed")
  var found = false
  var ident: RustFieldReadIdentity
  for a in admitted:
    let id = a.identity
    if a.receiver != receiver: continue
    if id.receiverType.kind != rtyRef or
        id.receiverType.typeTag != paramTy.typeTag: continue
    if id.ownerType.kind != rtyAdt or id.ownerType.typeTag != owner: continue
    if id.fieldName != field: continue
    if id.fieldPath.len != 1: continue
    if id.fieldPath[0] < 0 or
        id.fieldPath[0] > rustFieldSelectorMaxFieldIndex: continue
    if id.ownerAdtId < 0 or
        id.ownerAdtId > rustFieldSelectorMaxOwnerDeclId: continue
    if id.receiverType.typeTag != rustRefTypeTag(false, owner): continue
    if not rustFieldSelectorKeySupported(
        rustFieldSelectorKey(owner, field)): continue
    if id.fieldType.kind notin {rtyInt, rtyBool} or
        not isSupportedRustType(id.fieldType): continue
    if not found:
      found = true
      ident = id
    elif not specFieldIdentityExact(ident, id):
      return SpecFieldMatch(ambiguous: true,
        reason: "spec 'post' field selector '" & receiver & "." & field &
          "' matches conflicting admitted body-read identities - fail-closed")
  if not found:
    return SpecFieldMatch(reason: "spec 'post' field selector '" & receiver &
      "." & field & "' does not match any admitted body-read identity " &
      "(owner tag, field name, layout path index or declared field type " &
      "mismatch) - fail-closed")
  SpecFieldMatch(ok: true, identity: ident, reason: "")

func specFieldSelectorResult(receiver: string; path: seq[string];
    paramTy: RustType; admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.
    raises: [].} =
  ## v2.21 (issue #1731): lower an admitted dotted selector to the exact typed
  ## selector IR application the body derivation builds, with the matched
  ## declared field sort (so bool field selectors are bool-valued terms).
  let m = specSelectAdmittedFieldRead(paramTy, receiver, path, admitted)
  if not m.ok:
    return SpecParseResult(ok: false, reason: m.reason)
  let id = m.identity
  let key = rustFieldSelectorKey(id.ownerType.typeTag, id.fieldName)
  SpecParseResult(ok: true,
    expr: IRExpr(kind: irCall, callName: key,
      callArgs: @[irVar(receiver, irTypeBitVec64())],
      typ: irTypeBitVec64()),
    sort: id.fieldType, isProp: false, reason: "")

func specDottedSelector(s: string; pos: var int; receiver: string;
    env: seq[SpecTypeEnvEntry];
    admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.raises: [].} =
  ## v2.21 (issue #1731): the closed dotted field-selector grammar
  ## `<receiver>.<field>` / `<receiver>.<a>.<b>` (at most two field segments).
  ## The receiver must be a declared shared-reference `&Owner` parameter and
  ## the selector must match one admitted body-read identity exactly; a nested
  ## two-segment selector parses as the closed two-segment grammar and is
  ## rejected at parse time against the single-step body-read cap. The term
  ## lowers to the same typed selector application as the body.
  var path: seq[string] = @[]
  while pos < s.len and s[pos] == '.':
    inc pos
    if pos >= s.len or not isSpecIdentStart(s[pos]):
      return SpecParseResult(ok: false, reason:
        "spec 'post' field selector '" & receiver &
        "' requires a bare Rust field identifier after '.' - outside the closed grammar")
    let st = pos
    inc pos
    while pos < s.len and isSpecIdentChar(s[pos]): inc pos
    path.add(s[st ..< pos])
  if path.len == 0:
    return SpecParseResult(ok: false, reason:
      "spec 'post' field selector '" & receiver &
      "' has no field identifier - outside the closed grammar")
  if path.len > 2:
    return SpecParseResult(ok: false, reason:
      "spec 'post' field selector '" & receiver & "." & path.join(".") &
      "' has field path depth " & $path.len &
      " (at most two segments admitted by the closed selector grammar) - fail-closed")
  var found = false
  var paramTy = rustU8Type()
  for e in env:
    if e.name == receiver:
      found = true
      paramTy = e.ty
      break
  if not found:
    return SpecParseResult(ok: false, reason:
      "spec 'post' field selector receiver '" & receiver &
      "' is not a declared subject parameter - outside the closed grammar")
  specFieldSelectorResult(receiver, path, paramTy, admitted)

type LaneClaimIdentity = object
  ## The §6c v3 production-time claim identity of the SINGLE certified-scope
  ## target, measured from the objects the run actually consumes. All-or-
  ## nothing: `measured == false` records the gap reason and NO identity
  ## sidecar is produced.
  measured*: bool
  gapReason*: string
  symbol*: string
  specRef*: string
  postSha256*: string
  moduleAbs*: string
  cargoFeatures*: seq[string] ## canonical run-level feature set (@[] = default)
  rejection*: RustFileTableRejection
    ## the structured producer rejection of this target (zero = none) —
    ## populated ONLY from RustSubjectOutcome.rejection (the validator's own
    ## violation facts), never re-derived here
  embedded*: seq[LlbcEmbeddedEntry]
    ## populated ONLY from RustSubjectOutcome.embeddedFiles (the validator's
    ## own classification), never re-derived here
  leafReason*: string
    ## the EXACT reason string the target entry carries — skeleton material
    ## only (memory), never written into the sidecar

# ---------------------------------------------------------------------------
# Pure helpers (the CLOSED spec grammar)
# ---------------------------------------------------------------------------

func specBoolValueExpr(e: IRExpr; sort: RustType; isProp: bool): IRExpr =
  ## Bool PROP (comparison/combinator) → its Int 0/1 VALUE `ite(prop,1,0)`.
  ## A bool value passes through. Mirrors the derivation's embed rule so the
  ## spec post and the body share one value sort.
  if sort.kind == rtyBool and isProp:
    IRExpr(kind: irIf, ifCond: e, ifThen: irLit(1), ifElse: irLit(0),
           typ: irTypeBitVec64())
  else:
    e

func specBoolPropExpr(e: IRExpr; sort: RustType; isProp: bool): IRExpr =
  ## Bool VALUE → its Prop form `e = 1`; a Prop passes through. Mirrors
  ## rust_extraction_agreement.asBoolProp (the single coercion rule).
  if sort.kind == rtyBool and not isProp:
    irBinOp(boEq, e, irLit(1))
  else:
    e

proc specPrimary(s: string; pos: var int; env: seq[SpecTypeEnvEntry];
                 resultTy: RustType;
                 admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.raises: [].}
proc specAdditive(s: string; pos: var int; env: seq[SpecTypeEnvEntry];
                  resultTy: RustType;
                  admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.raises: [].}
proc specComparison(s: string; pos: var int; env: seq[SpecTypeEnvEntry];
                    resultTy: RustType;
                    admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.raises: [].}
proc specAnd(s: string; pos: var int; env: seq[SpecTypeEnvEntry];
             resultTy: RustType;
             admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.raises: [].}
proc specOr(s: string; pos: var int; env: seq[SpecTypeEnvEntry];
            resultTy: RustType;
            admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.raises: [].}
proc specSub(s: string; pos: var int; env: seq[SpecTypeEnvEntry];
             resultTy: RustType;
             admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.raises: [].} =
  ## v1.91 (issue #985): subtraction at the additive precedence level.
  ## Integer operands only, lowered to irBinOp(boSub, lhs, rhs) (Int `-`);
  ## the measured loop / recursion fixture specs use subtraction
  ## (`result == limit - i`, `n - 1`). Left-associative with `+`.
  var lhs = specPrimary(s, pos, env, resultTy, admitted)
  if not lhs.ok:
    return lhs
  while true:
    while pos < s.len and s[pos] in {' ', '\t'}: inc pos
    if pos < s.len and (s[pos] == '+' or s[pos] == '-'):
      let op = s[pos]
      inc pos
      let rhs = specPrimary(s, pos, env, resultTy, admitted)
      if not rhs.ok:
        return rhs
      if lhs.sort.kind != rtyInt or rhs.sort.kind != rtyInt:
        return SpecParseResult(ok: false, reason:
          "spec 'post' '" & $op & "' requires integer operands - outside the closed grammar")
      let e = if op == '+': irAdd(lhs.expr, rhs.expr)
              else: irBinOp(boSub, lhs.expr, rhs.expr)
      lhs = SpecParseResult(ok: true, expr: e, sort: lhs.sort, isProp: false,
                            reason: "")
    else:
      return lhs

func specIntLiteral(s: string; pos: var int): SpecParseResult {.raises: [].} =
  let start = pos
  while pos < s.len and s[pos] in {'0'..'9'}: inc pos
  var value: uint64 = 0
  for i in start ..< pos:
    let digit = uint64(s[i].ord - '0'.ord)
    if value > (uint64.high - digit) div 10:
      return SpecParseResult(ok: false, reason: "spec 'post' integer literal overflow - outside the closed grammar")
    value = value * 10 + digit
  # Two-part literal form: [0, 2^63) in the signed domain, [2^63, 2^64-1]
  # in the u64 domain - never a truncated reinterpretation.
  let expr = if value < 0x8000000000000000'u64: irLit(cast[int64](value))
             else: irLitU64(value)
  SpecParseResult(ok: true, expr: expr, sort: rustU64Type(),
                  isProp: false, reason: "")

func specFloatLiteral(s: string; pos: var int; neg: bool): SpecParseResult {.
    raises: [].} =
  ## v1.22/v1.50 (issue #984): a decimal f64 literal in the closed spec
  ## grammar. Accepted only when the text is a finite decimal number whose
  ## correctly rounded (round to nearest, ties to even) value is a finite
  ## binary64 value (the producer's one shared conversion rustF64LiteralBits;
  ## overflow and underflow-to-zero fail closed). The literal lowers to the
  ## width-64 bit pattern in the two-part literal form and has sort f64.
  let start = pos
  if neg: inc pos
  while pos < s.len and s[pos] in {'0'..'9'}: inc pos
  if pos < s.len and s[pos] == '.':
    inc pos
    while pos < s.len and s[pos] in {'0'..'9'}: inc pos
  if pos < s.len and (s[pos] == 'e' or s[pos] == 'E'):
    inc pos
    if pos < s.len and (s[pos] == '+' or s[pos] == '-'): inc pos
    while pos < s.len and s[pos] in {'0'..'9'}: inc pos
  let text = s[start ..< pos]
  let converted = rustF64LiteralBits(text)
  if not converted.ok:
    return SpecParseResult(ok: false, reason:
      "spec 'post' float literal '" & text & "' is outside the closed " &
      "grammar: " & converted.reason)
  let bits = converted.bits
  let expr = if bits >= 0x8000000000000000'u64: irLitU64(bits)
             else: irLit(cast[int64](bits))
  SpecParseResult(ok: true, expr: expr, sort: rustF64Type(),
                  isProp: false, reason: "")

func specIdent(name: string; env: seq[SpecTypeEnvEntry];
               resultTy: RustType): SpecParseResult {.raises: [].} =
  if name == "true" or name == "false":
    return SpecParseResult(ok: true,
      expr: irLit(if name == "true": 1'i64 else: 0'i64),
      sort: rustBoolType(), isProp: false, reason: "")
  if name == "result":
    return SpecParseResult(ok: true, expr: irVar(name, irTypeBitVec64()),
                           sort: resultTy, isProp: false, reason: "")
  for entry in env:
    if entry.name == name:
      return SpecParseResult(ok: true, expr: irVar(name, irTypeBitVec64()),
                             sort: entry.ty, isProp: false, reason: "")
  SpecParseResult(ok: false, reason:
    "spec 'post' references unknown identifier '" & name &
    "' (neither 'result' nor a declared subject parameter) - fail-closed")

proc specF64TermCall(s: string; pos: var int; env: seq[SpecTypeEnvEntry];
                      resultTy: RustType; name: string;
                      admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.raises: [].} =
  ## v1.31 (issue #984): the closed f64 TERM-CALL forms of the spec grammar.
  ## One-argument forms: `abs(x)`, `next_up(x)`, `next_down(x)`; two-argument
  ## forms: `copysign(x, y)`, `max(x, y)`, `min(x, y)`; three-argument form:
  ## `clamp(x, lo, hi)`. v1.35 (issue #984) adds the one-argument form
  ## `neg(x)`. Each argument is itself a closed spec term of
  ## sort f64, and the call lowers to the SAME rustF64*Expr tree the body
  ## derivation uses (v1.19 abs, v1.23 copysign, v1.26 neg,
  ## v1.27 max/min, v1.28 next_up/next_down, v1.30 clamp), with sort rtyFloat
  ## and isProp false so the result composes with `==`, ordering and the
  ## predicates. Every other arity or non-f64 argument fails closed.
  let arity = if name in ["abs", "next_up", "next_down", "neg"]: 1
              elif name in ["copysign", "max", "min"]: 2
              else: 3
  var args: seq[IRExpr] = @[]
  for i in 0 ..< arity:
    if i > 0:
      while pos < s.len and s[pos] in {' ', '\t'}: inc pos
      if pos >= s.len or s[pos] != ',':
        return SpecParseResult(ok: false, reason:
          "spec 'post' " & name & "(...) expected ',' - outside the closed grammar")
      inc pos
    let arg = specOr(s, pos, env, resultTy, admitted)
    if not arg.ok:
      return arg
    if arg.sort.kind != rtyFloat:
      return SpecParseResult(ok: false, reason:
        "spec 'post' " & name & "(...) requires f64 operands - outside the closed grammar")
    args.add(arg.expr)
  while pos < s.len and s[pos] in {' ', '\t'}: inc pos
  if pos >= s.len or s[pos] != ')':
    return SpecParseResult(ok: false, reason:
      "spec 'post' " & name & "(...) expected ')' - outside the closed grammar")
  inc pos
  let expr = if name == "abs": rustF64AbsExpr(args[0])
             elif name == "next_up": rustF64NextUpExpr(args[0])
             elif name == "next_down": rustF64NextDownExpr(args[0])
             elif name == "neg": rustF64NegExpr(args[0])
             elif name == "copysign": rustF64CopySignExpr(args[0], args[1])
             elif name == "max": rustF64MaxExpr(args[0], args[1])
             elif name == "min": rustF64MinExpr(args[0], args[1])
             else: rustF64ClampExpr(args[0], args[1], args[2])
  SpecParseResult(ok: true, expr: expr, sort: rustF64Type(), isProp: false,
                  reason: "")

proc specBitsTermCall(s: string; pos: var int; env: seq[SpecTypeEnvEntry];
                      resultTy: RustType; name: string;
                      admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.
    raises: [].} =
  ## v1.45 (issue #984): the closed BIT-PATTERN CONVERSION term calls of the
  ## spec grammar: `to_bits(<f64 term>)` (sort u64) and
  ## `from_bits(<u64 term>)` (sort f64), the spec-side twins of the v1.20 body
  ## intrinsics. Both lower to the SAME identity-on-the-token expression the
  ## body derivation uses (the canonical/IR representation of an f64 token IS
  ## its width-64 bit pattern, and `to_bits`/`from_bits` are exact inverses on
  ## every one of the 2^64 tokens with no NaN canonicalization): the call
  ## result is the argument expression itself, with sort u64 / f64 and
  ## `isProp` false so it composes with `==`, ordering and the predicates. A
  ## wrong-sort argument (`to_bits` requires sort f64, `from_bits` requires a
  ## width-64 integer sort), a wrong arity and a missing `)` fail closed.
  let arg = specOr(s, pos, env, resultTy, admitted)
  if not arg.ok:
    return arg
  while pos < s.len and s[pos] in {' ', '\t'}: inc pos
  if pos >= s.len or s[pos] != ')':
    return SpecParseResult(ok: false, reason:
      "spec 'post' " & name & "(...) expected ')' - outside the closed grammar")
  inc pos
  if name == "to_bits":
    if arg.sort.kind != rtyFloat:
      return SpecParseResult(ok: false, reason:
        "spec 'post' to_bits(...) requires an f64 operand - outside the closed grammar")
    return SpecParseResult(ok: true, expr: arg.expr, sort: rustU64Type(),
                           isProp: false, reason: "")
  if arg.sort.kind != rtyInt or arg.sort.widthBits != 64:
    return SpecParseResult(ok: false, reason:
      "spec 'post' from_bits(...) requires a u64 operand - outside the closed grammar")
  SpecParseResult(ok: true, expr: arg.expr, sort: rustF64Type(), isProp: false,
                  reason: "")

func specHeapTermCall(name: string; arg: SpecParseResult):
    SpecParseResult {.raises: [].} =
  ## v1.83 (issue #986): the closed heap-handle TERM CALLS of the spec
  ## grammar: `len(<handle term>)` (sort u64) and `is_empty(<handle term>)`
  ## (bool Prop). The argument must be a term of sort rtyRef whose typeTag is
  ## an admitted SHARED heap handle (rustHeapHandleSupported: &str, &String,
  ## &Vec<..>, &BTreeMap<..>, &IndexMap<..>); `&mut` handles and every other
  ## sort fail closed. The call lowers to the SAME uninterpreted heapLen /
  ## heapIsEmpty IR calls the body derivation uses (no aliasing, borrow,
  ## content or mutation meaning is modeled).
  if arg.sort.kind != rtyRef or not rustHeapHandleSupported(arg.sort.typeTag):
    return SpecParseResult(ok: false, reason:
      "spec 'post' " & name & "(...) requires a shared heap handle operand " &
      "(&str, &String, &Vec, &BTreeMap, &IndexMap) - outside the closed grammar")
  if name == "len":
    return SpecParseResult(ok: true,
      expr: IRExpr(kind: irCall, callName: "heapLen", callArgs: @[arg.expr],
                   typ: irTypeBitVec64()),
      sort: rustU64Type(), isProp: false, reason: "")
  SpecParseResult(ok: true,
    expr: IRExpr(kind: irBinOp, binOp: boEq,
                 binLhs: IRExpr(kind: irCall, callName: "heapIsEmpty",
                                callArgs: @[arg.expr],
                                typ: irTypeBitVec64()),
                 binRhs: irLit(1), typ: irTypeBool()),
    sort: rustBoolType(), isProp: true, reason: "")

func specFieldTermCall(s: string; pos: var int; env: seq[SpecTypeEnvEntry];
                       resultTy: RustType;
                       admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.raises: [].} =
  ## v2.21 (issue #1731): the closed typed FIELD-SELECTOR term of the spec
  ## grammar: `field(<param-ident>, <field-ident>)`. The first argument must
  ## be a bare parameter identifier declared in the environment whose sort is
  ## a SHARED reference `&<owner>` (an owner nominal path satisfying the closed
  ## selector grammar); the second a bare Rust field identifier. The selector
  ## must match one admitted body-read identity exactly (receiver place, shared
  ## reference tag, owner path, field name, single-step path and declared
  ## scalar sort) and lowers through the domain SSOT (`rustFieldSelectorKey`)
  ## to the SAME typed selector IR application the body derivation produces
  ## (`fieldSel|<owner>|<field>(param)`), with the matched declared field sort.
  ## A non-parameter / non-shared-reference first argument, a `&mut` owner, a
  ## non-identifier field, an unadmitted identity and a missing `,`/`)` fail
  ## closed with named reasons.
  while pos < s.len and s[pos] in {' ', '\t'}: inc pos
  let pStart = pos
  if pos >= s.len or not (s[pos] in {'a'..'z'} or s[pos] in {'A'..'Z'} or
      s[pos] == '_'):
    return SpecParseResult(ok: false, reason:
      "spec 'post' field(...) first argument must be a declared parameter " &
      "identifier - outside the closed grammar")
  inc pos
  while pos < s.len and (s[pos] in {'a'..'z'} or s[pos] in {'A'..'Z'} or
      s[pos] in {'0'..'9'} or s[pos] == '_'):
    inc pos
  let paramName = s[pStart ..< pos]
  var found = false
  var paramTy = rustU8Type()
  for e in env:
    if e.name == paramName:
      found = true
      paramTy = e.ty
      break
  if not found:
    return SpecParseResult(ok: false, reason:
      "spec 'post' field(" & paramName & ", ...) first argument is not a " &
      "declared subject parameter - outside the closed grammar")
  let owner = if paramTy.kind == rtyRef:
                rustHeapHandleReferent(paramTy.typeTag)
              else: ""
  if paramTy.kind != rtyRef or owner.len == 0 or
      not rustFieldSelectorOwnerSupported(owner):
    return SpecParseResult(ok: false, reason:
      "spec 'post' field(" & paramName & ", ...) first argument must be a " &
      "shared reference &Owner parameter (&mut and value parameters fail " &
      "closed) - outside the closed grammar")
  while pos < s.len and s[pos] in {' ', '\t'}: inc pos
  if pos >= s.len or s[pos] != ',':
    return SpecParseResult(ok: false, reason:
      "spec 'post' field(...) expected ',' - outside the closed grammar")
  inc pos
  while pos < s.len and s[pos] in {' ', '\t'}: inc pos
  let fStart = pos
  if pos >= s.len or not (s[pos] in {'a'..'z'} or s[pos] in {'A'..'Z'} or
      s[pos] == '_'):
    return SpecParseResult(ok: false, reason:
      "spec 'post' field(...) second argument must be a bare Rust field " &
      "identifier - outside the closed grammar")
  inc pos
  while pos < s.len and (s[pos] in {'a'..'z'} or s[pos] in {'A'..'Z'} or
      s[pos] in {'0'..'9'} or s[pos] == '_'):
    inc pos
  let fieldName = s[fStart ..< pos]
  while pos < s.len and s[pos] in {' ', '\t'}: inc pos
  if pos >= s.len or s[pos] != ')':
    return SpecParseResult(ok: false, reason:
      "spec 'post' field(...) expected ')' - outside the closed grammar")
  inc pos
  if not rustFieldSelectorFieldSupported(fieldName):
    return SpecParseResult(ok: false, reason:
      "spec 'post' field(" & paramName & ", " & fieldName &
      ") owner/field outside the closed typed selector grammar - fail-closed")
  specFieldSelectorResult(paramName, @[fieldName], paramTy, admitted)

proc specPrimary(s: string; pos: var int; env: seq[SpecTypeEnvEntry];
                 resultTy: RustType;
                 admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.raises: [].} =
  ## primary := ident | is_finite "(" specOr ")" | is_nan "(" specOr ")" |
  ##            is_infinite "(" specOr ")" | is_sign_negative "(" specOr ")" |
  ##            true | false | non-negative-integer | "(" specOr ")"
  ## The grammar is CLOSED: no operators beyond the lane's spec family, no
  ## negative literals, no user function calls. The predicate calls are the
  ## v1.9 `is_finite(<f64 term>)`, the v1.10 `is_nan(<f64 term>)`, the v1.11
  ## `is_infinite(<f64 term>)`, the v1.13 `is_sign_negative(<f64 term>)`, and
  ## the v1.16 `is_sign_positive(<f64 term>)` (issue #984), and the v1.18
  ## `is_normal(<f64 term>)` / `is_subnormal(<f64 term>)` (issue #984),
  ## lowered to the exact IEEE-754 bit-pattern tests
  ## rustF64IsFinitePredicate / rustF64IsNanPredicate /
  ## rustF64IsInfinitePredicate / rustF64IsSignNegativePredicate /
  ## rustF64IsSignPositivePredicate / rustF64IsNormalPredicate /
  ## rustF64IsSubnormalPredicate. v1.31 (issue #984) adds the closed f64
  ## term calls `abs(x)`, `copysign(x, y)`, `max(x, y)`, `min(x, y)`,
  ## `clamp(x, lo, hi)`, `next_up(x)` and `next_down(x)`, and v1.35 (issue
  ## #984) adds `neg(x)` (each argument an f64 spec term;
  ## specF64TermCall). v1.45 (issue #984) adds the bit-pattern conversion
  ## term calls `to_bits(<f64 term>)` (sort u64) and `from_bits(<u64 term>)`
  ## (sort f64) (specBitsTermCall). Anything else is an explicit not-ok.
  while pos < s.len and s[pos] in {' ', '\t'}: inc pos
  if pos >= s.len:
    return SpecParseResult(ok: false, reason: "spec 'post' ended where a term was expected")
  let c = s[pos]
  if c == '!':
    ## unary boolean negation (issue #977): `!` on a bool value/prop only.
    inc pos
    let inner = specPrimary(s, pos, env, resultTy, admitted)
    if not inner.ok:
      return inner
    if inner.sort.kind != rtyBool:
      return SpecParseResult(ok: false, reason:
        "spec 'post' '!' requires a boolean operand - outside the closed grammar")
    return SpecParseResult(ok: true,
      expr: irNot(specBoolPropExpr(inner.expr, inner.sort, inner.isProp)),
      sort: rustBoolType(), isProp: true, reason: "")
  if c == '(':
    inc pos
    let inner = specOr(s, pos, env, resultTy, admitted)
    if not inner.ok:
      return inner
    while pos < s.len and s[pos] in {' ', '\t'}: inc pos
    if pos >= s.len or s[pos] != ')':
      return SpecParseResult(ok: false, reason: "spec 'post' expected ')' - outside the closed grammar")
    inc pos
    return inner
  if c in {'0'..'9'}:
    # v1.22 (issue #984): a decimal float literal is a token containing a
    # decimal point or an exponent marker; a plain digit run stays the
    # non-negative integer literal.
    var p = pos
    while p < s.len and s[p] in {'0'..'9'}: inc p
    if p < s.len and (s[p] == '.' or s[p] == 'e' or s[p] == 'E'):
      return specFloatLiteral(s, pos, false)
    return specIntLiteral(s, pos)
  if c == '-':
    # v1.22 (issue #984): '-' is admitted ONLY as the sign of a decimal float
    # literal (a following digit run with a decimal point or exponent);
    # negative integer literals stay outside the closed grammar.
    var p = pos + 1
    while p < s.len and s[p] in {'0'..'9'}: inc p
    if p > pos + 1 and p < s.len and (s[p] == '.' or s[p] == 'e' or s[p] == 'E'):
      return specFloatLiteral(s, pos, true)
    return SpecParseResult(ok: false, reason:
      "spec 'post' '-' is admitted only as the sign of a decimal float " &
      "literal - outside the closed grammar")
  if isSpecIdentStart(c):
    let start = pos
    inc pos
    while pos < s.len and isSpecIdentChar(s[pos]): inc pos
    let name = s[start ..< pos]
    if pos < s.len and s[pos] == '.':
      return specDottedSelector(s, pos, name, env, admitted)
    if name == "is_finite" or name == "is_nan" or name == "is_infinite" or
        name == "is_sign_negative" or name == "is_sign_positive" or
        name == "is_normal" or name == "is_subnormal":
      var p = pos
      while p < s.len and s[p] in {' ', '\t'}: inc p
      if p < s.len and s[p] == '(':
        pos = p + 1
        let arg = specOr(s, pos, env, resultTy, admitted)
        if not arg.ok: return arg
        while pos < s.len and s[pos] in {' ', '\t'}: inc pos
        if pos >= s.len or s[pos] != ')':
          return SpecParseResult(ok: false, reason:
            "spec 'post' " & name & "(...) expected ')' - outside the closed grammar")
        inc pos
        if arg.sort.kind != rtyFloat:
          return SpecParseResult(ok: false, reason:
            "spec 'post' " & name & "(...) requires an f64 operand - outside the closed grammar")
        let pred = if name == "is_nan": rustF64IsNanPredicate(arg.expr)
                   elif name == "is_infinite":
                     rustF64IsInfinitePredicate(arg.expr)
                   elif name == "is_sign_negative":
                     rustF64IsSignNegativePredicate(arg.expr)
                   elif name == "is_sign_positive":
                     rustF64IsSignPositivePredicate(arg.expr)
                   elif name == "is_normal":
                     rustF64IsNormalPredicate(arg.expr)
                   elif name == "is_subnormal":
                     rustF64IsSubnormalPredicate(arg.expr)
                   else: rustF64IsFinitePredicate(arg.expr)
        return SpecParseResult(ok: true, expr: pred,
          sort: rustBoolType(), isProp: true, reason: "")
    if name in ["abs", "next_up", "next_down", "copysign", "max", "min",
        "clamp", "neg"]:
      var p = pos
      while p < s.len and s[p] in {' ', '\t'}: inc p
      if p < s.len and s[p] == '(':
        pos = p + 1
        return specF64TermCall(s, pos, env, resultTy, name, admitted)
    if name in ["to_bits", "from_bits"]:
      ## v1.45 (issue #984): the bit-pattern conversion term calls.
      var p = pos
      while p < s.len and s[p] in {' ', '\t'}: inc p
      if p < s.len and s[p] == '(':
        pos = p + 1
        return specBitsTermCall(s, pos, env, resultTy, name, admitted)
    if name in ["len", "is_empty"]:
      ## v1.83 (issue #986): the heap-handle length / emptiness term calls.
      var p = pos
      while p < s.len and s[p] in {' ', '\t'}: inc p
      if p < s.len and s[p] == '(':
        pos = p + 1
        let arg = specOr(s, pos, env, resultTy, admitted)
        if not arg.ok: return arg
        while pos < s.len and s[pos] in {' ', '\t'}: inc pos
        if pos >= s.len or s[pos] != ')':
          return SpecParseResult(ok: false, reason:
            "spec 'post' " & name & "(...) expected ')' - outside the closed grammar")
        inc pos
        return specHeapTermCall(name, arg)
    if name == "field":
      ## v2.20 (issue #1731): the typed field-selector term.
      var p = pos
      while p < s.len and s[p] in {' ', '\t'}: inc p
      if p < s.len and s[p] == '(':
        pos = p + 1
        return specFieldTermCall(s, pos, env, resultTy, admitted)
    return specIdent(name, env, resultTy)
  SpecParseResult(ok: false, reason:
    "spec 'post' character '" & c & "' is outside the closed grammar " &
    "(identifiers, non-negative integer literals, exact decimal f64 literals, is_finite(...), is_nan(...), is_infinite(...), is_sign_negative(...), is_sign_positive(...), is_normal(...), is_subnormal(...), '+', " &
    "'==', '!=', '<', '<=', '>', '>=', '!', '&&', '||', parentheses)")

proc specAdditive(s: string; pos: var int; env: seq[SpecTypeEnvEntry];
                  resultTy: RustType;
                  admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.raises: [].} =
  ## additive := primary (("+" | "-") primary)* - integer operands only.
  ## v1.91 (issue #985) extends the closed spec grammar with subtraction on
  ## integer terms; delegates to specSub.
  specSub(s, pos, env, resultTy, admitted)

func specRefDiscriminantLiteral(handle, lit: SpecParseResult): bool {.
    raises: [].} =
  ## issue #977 (typed shared ref): one side is a typed reference handle (rtyRef, the
  ## measured `&self` tag token) and the other is a scalar integer LITERAL
  ## (the variant tag constant 0/1/2). The handle value is the opaque
  ## discriminant token, NOT an address; an integer variable or any other
  ## sort is outside this pairing.
  handle.sort.kind == rtyRef and lit.sort.kind == rtyInt and
    lit.expr.kind == irLit and handle.expr.kind == irVar

func specEquality(lhs, rhs: SpecParseResult; negated: bool): SpecParseResult {.
    raises: [].} =
  ## Equality family (== / !=, issue #977): int, bool, opaque same-tag handles,
  ## and f64. `!=` is the irNot of the same Eq. f64 equality (v1.12, issue
  ## #984) is the exact IEEE-754 binary64 equality predicate
  ## rustF64EqPredicate (NaN unequal to everything including itself, +0.0
  ## equal to -0.0), so `!=` is IEEE inequality.
  var expr: IRExpr
  if lhs.sort.kind == rtyInt and rhs.sort.kind == rtyInt:
    expr = irEq(lhs.expr, rhs.expr)
  elif lhs.sort.kind == rtyBool and rhs.sort.kind == rtyBool:
    expr = irEq(specBoolValueExpr(lhs.expr, lhs.sort, lhs.isProp),
                specBoolValueExpr(rhs.expr, rhs.sort, rhs.isProp))
  elif lhs.sort.kind in {rtyRef, rtyAdt} and
      lhs.sort.kind == rhs.sort.kind and
      lhs.sort.typeTag == rhs.sort.typeTag:
    expr = irEq(lhs.expr, rhs.expr)
  elif specRefDiscriminantLiteral(lhs, rhs) or
      specRefDiscriminantLiteral(rhs, lhs):
    ## issue #977 (typed shared ref): the enum-tag read compares the typed shared
    ## reference handle (rtyRef, the opaque discriminant token) against a
    ## scalar integer discriminant LITERAL only (never an int variable).
    expr = irEq(lhs.expr, rhs.expr)
  elif lhs.sort.kind == rtyFloat and rhs.sort.kind == rtyFloat:
    expr = rustF64EqPredicate(lhs.expr, rhs.expr)
  else:
    return SpecParseResult(ok: false, reason:
      "spec 'post' equality compares incompatible sorts - outside the closed grammar")
  if negated:
    expr = irNot(expr)
  SpecParseResult(ok: true, expr: expr, sort: rustBoolType(), isProp: true,
                  reason: "")

proc specOrdering(s: string; pos: var int; env: seq[SpecTypeEnvEntry];
                  resultTy: RustType; lhs: SpecParseResult; opText: string;
                  op: BinOpKind;
                  admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.raises: [].} =
  ## Ordering family (issue #977; f64 added by v1.15, issue #984): integer
  ## operands lower to boLt/boLe/boGt/boGe as before; two f64 operands lower
  ## to the exact IEEE-754 binary64 predicates rustF64LtPredicate /
  ## rustF64LePredicate (NaN operands make every comparison false, +0.0 and
  ## -0.0 compare equal, +-infinity order as expected). Mixed sorts, bool,
  ## and opaque handles fail closed.
  let rhs = specAdditive(s, pos, env, resultTy, admitted)
  if not rhs.ok:
    return rhs
  if lhs.sort.kind == rtyInt and rhs.sort.kind == rtyInt:
    return SpecParseResult(ok: true, expr: irBinOp(op, lhs.expr, rhs.expr),
                           sort: rustBoolType(), isProp: true, reason: "")
  if lhs.sort.kind == rtyFloat and rhs.sort.kind == rtyFloat:
    var pred: IRExpr
    if op == boLt:
      pred = rustF64LtPredicate(lhs.expr, rhs.expr)
    elif op == boLe:
      pred = rustF64LePredicate(lhs.expr, rhs.expr)
    elif op == boGt:
      pred = rustF64LtPredicate(rhs.expr, lhs.expr)
    else:
      pred = rustF64LePredicate(rhs.expr, lhs.expr)
    return SpecParseResult(ok: true, expr: pred, sort: rustBoolType(),
                           isProp: true, reason: "")
  return SpecParseResult(ok: false, reason:
    "spec 'post' '" & opText &
    "' requires integer or f64 operands - outside the closed grammar")

proc specComparison(s: string; pos: var int; env: seq[SpecTypeEnvEntry];
                    resultTy: RustType;
                    admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.raises: [].} =
  ## comparison := additive (("==" | "!=" | "<" | "<=" | ">" | ">=") additive)?
  ## Equality covers int/bool/opaque/f64; ordering covers int and (v1.15,
  ## issue #984) f64.
  let lhs = specAdditive(s, pos, env, resultTy, admitted)
  if not lhs.ok:
    return lhs
  while pos < s.len and s[pos] in {' ', '\t'}: inc pos
  if pos + 1 < s.len and s[pos] == '=' and s[pos + 1] == '=':
    pos += 2
    let rhs = specAdditive(s, pos, env, resultTy, admitted)
    if not rhs.ok:
      return rhs
    return specEquality(lhs, rhs, false)
  if pos + 1 < s.len and s[pos] == '!' and s[pos + 1] == '=':
    pos += 2
    let rhs = specAdditive(s, pos, env, resultTy, admitted)
    if not rhs.ok:
      return rhs
    return specEquality(lhs, rhs, true)
  if pos < s.len and s[pos] == '<':
    inc pos
    if pos < s.len and s[pos] == '=':
      inc pos
      return specOrdering(s, pos, env, resultTy, lhs, "<=", boLe, admitted)
    return specOrdering(s, pos, env, resultTy, lhs, "<", boLt, admitted)
  if pos < s.len and s[pos] == '>':
    inc pos
    if pos < s.len and s[pos] == '=':
      inc pos
      return specOrdering(s, pos, env, resultTy, lhs, ">=", boGe, admitted)
    return specOrdering(s, pos, env, resultTy, lhs, ">", boGt, admitted)
  lhs

proc specAnd(s: string; pos: var int; env: seq[SpecTypeEnvEntry];
             resultTy: RustType;
             admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.raises: [].} =
  ## conjunction := comparison ("&&" comparison)* — bool operands only.
  var lhs = specComparison(s, pos, env, resultTy, admitted)
  if not lhs.ok:
    return lhs
  while true:
    while pos < s.len and s[pos] in {' ', '\t'}: inc pos
    if pos + 1 < s.len and s[pos] == '&' and s[pos + 1] == '&':
      pos += 2
      let rhs = specComparison(s, pos, env, resultTy, admitted)
      if not rhs.ok:
        return rhs
      if lhs.sort.kind != rtyBool or rhs.sort.kind != rtyBool:
        return SpecParseResult(ok: false, reason:
          "spec 'post' '&&' requires boolean operands — outside the closed grammar")
      lhs = SpecParseResult(ok: true,
        expr: irBinOp(boAnd,
                      specBoolPropExpr(lhs.expr, lhs.sort, lhs.isProp),
                      specBoolPropExpr(rhs.expr, rhs.sort, rhs.isProp)),
        sort: rustBoolType(), isProp: true, reason: "")
    else:
      return lhs

proc specOr(s: string; pos: var int; env: seq[SpecTypeEnvEntry];
            resultTy: RustType;
            admitted: seq[SpecAdmittedFieldRead]): SpecParseResult {.raises: [].} =
  ## disjunction := conjunction ("||" conjunction)* — bool operands only.
  var lhs = specAnd(s, pos, env, resultTy, admitted)
  if not lhs.ok:
    return lhs
  while true:
    while pos < s.len and s[pos] in {' ', '\t'}: inc pos
    if pos + 1 < s.len and s[pos] == '|' and s[pos + 1] == '|':
      pos += 2
      let rhs = specAnd(s, pos, env, resultTy, admitted)
      if not rhs.ok:
        return rhs
      if lhs.sort.kind != rtyBool or rhs.sort.kind != rtyBool:
        return SpecParseResult(ok: false, reason:
          "spec 'post' '||' requires boolean operands — outside the closed grammar")
      lhs = SpecParseResult(ok: true,
        expr: irBinOp(boOr,
                      specBoolPropExpr(lhs.expr, lhs.sort, lhs.isProp),
                      specBoolPropExpr(rhs.expr, rhs.sort, rhs.isProp)),
        sort: rustBoolType(), isProp: true, reason: "")
    else:
      return lhs

proc parseClosedSpecPost*(text: string; env: seq[SpecTypeEnvEntry];
                          resultTy: RustType;
                          admitted: seq[SpecAdmittedFieldRead] = @[]):
    SpecParseResult {.raises: [].} =
  ## The CLOSED spec-post parser: `disjunction`. Builds the lane's IRExpr
  ## family: "result"/params -> irVar(BV64), "+" -> irAdd, "==" -> irEq,
  ## "!=" -> irNot(irEq), "<" -> boLt, "<=" -> boLe, ">" -> boGt,
  ## ">=" -> boGe, "!" -> irNot, "&&" -> boAnd, "||" -> boOr, true/false -> 1/0,
  ## is_finite(<f64 term>) -> rustF64IsFinitePredicate (v1.9, issue #984);
  ## is_nan(<f64 term>) -> rustF64IsNanPredicate (v1.10, issue #984);
  ## is_infinite(<f64 term>) -> rustF64IsInfinitePredicate (v1.11, issue #984);
  ## is_sign_negative(<f64 term>) -> rustF64IsSignNegativePredicate (v1.13,
  ## issue #984); is_sign_positive(<f64 term>) ->
  ## rustF64IsSignPositivePredicate (v1.16, issue #984); is_normal(<f64
  ## term>) -> rustF64IsNormalPredicate and is_subnormal(<f64 term>) ->
  ## rustF64IsSubnormalPredicate (v1.18, issue #984); v1.31 (issue #984)
  ## admits the closed f64 term calls `abs(x)`, `copysign(x, y)`, `max(x, y)`,
  ## `min(x, y)`, `clamp(x, lo, hi)`, `next_up(x)` and `next_down(x)`, and
  ## v1.35 (issue #984) adds `neg(x)`, which
  ## lower to the SAME rustF64*Expr trees the body derivation uses; f64 ordering
  ## `<`/`<=`/`>`/`>=` between two f64 terms lowers to rustF64LtPredicate /
  ## rustF64LePredicate (v1.15, issue #984). Bool typing is
  ## explicit (sort + isProp) so `result == (ch == 34 || …)` lowers to
  ## `result == ite(prop, 1, 0)` — the SAME embed the body derivation uses.
  ## Exactly the specAddAdd shape and the v1.3 bool-expression shape; anything
  ## else fails closed. proc, not func — the mutually recursive descent
  ## defeats the effect inference (the parseLlbcFile purity precedent);
  ## raises: [] still holds.
  var pos = 0
  let r = specOr(text, pos, env, resultTy, admitted)
  if not r.ok:
    return r
  while pos < text.len and text[pos] in {' ', '\t'}: inc pos
  if pos != text.len:
    return SpecParseResult(ok: false, reason:
      "spec 'post' has trailing input — outside the closed grammar")
  r

# ---------------------------------------------------------------------------
# I/O boundary
# ---------------------------------------------------------------------------

func laneLedgerRepo*(): string {.raises: [].} =
  ## Mirror of cert_cli.ledgerRepo() (the side-ref ledger repo projection):
  ## AXIOM_REPO env override, else the DefaultLedgerRepo constant — imported
  ## from cli/cert_cli so the default lives in exactly one place.
  let r = getAxiomEnv(evAxiomRepo, "")
  if r.len > 0: r else: DefaultLedgerRepo

proc laneVaultDir(): string {.raises: [CatchableError],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## DECISION-0622 write-side vault resolution with an empty task vault (the
  ## lane branch runs before buildProofTask, so no axiom.toml vault_dir is in
  ## scope): AXIOM_PROVE_VAULT_DIR env, else <state>/build/certificates.
  ## Raises on the canonical-write guard — the caller fails closed on it.
  var env = initTable[string, string]()
  env["AXIOM_PROVE_VAULT_DIR"] = getAxiomEnv(evProveVaultDir)
  resolveVaultDirForWrite("", env)

proc findDepInfo(workDir, crateName: string): string {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Locate the rustc dep-info for the extracted crate under the lane's
  ## charon work dir (`charon-target/**/lib<crate>.d`). "" = not found — the
  ## input contract then fails closed (the authoritative input set is
  ## unavailable). Deterministic: the first byte-lex path wins.
  if crateName.len == 0:
    return ""
  let target = "lib" & crateName & ".d"
  var hits: seq[string] = @[]
  for path in walkDirRec(workDir / "charon-target"):
    let (dir, name, ext) = splitFile(path)
    if name & ext == target:
      hits.add(path)
  if hits.len == 0:
    return ""
  hits.sort()
  hits[0]

proc loadScopeLock(stateRoot: string; bindingRoots: openArray[string]):
    Result[JsonNode, CliError] {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The scope lock follows the STATE root (resolveScopeLockPath discipline:
  ## with --project the lock lives at $AXIOM_STATE_DIR/data). Missing,
  ## unreadable, or rust-section-invalid → INVALID_INPUT, fail-closed.
  ## The declared `signatureHash` values must BIND to the signatures the
  ## entries name (issue #223): the digest is recomputed from the module each
  ## entry declares, resolved against `bindingRoots` (repo root, then subject
  ## root — the same order resolveLaneModule applies).
  let lockPath = stateRoot / "data" / "verification_scope.lock"
  if not fileExists(lockPath):
    return err(CliError(kind: CliOutcome.INVALID_INPUT, msg:
      "[AXIOM] rust lane requires the verification scope lock (fail-closed): " &
      "not found at '" & lockPath & "' — with --project the lock is resolved " &
      "from the state root ($AXIOM_STATE_DIR/data/verification_scope.lock)"))
  var lockData: JsonNode
  try:
    lockData = parseJson(readFile(lockPath))
  except CatchableError as e:
    return err(CliError(kind: CliOutcome.INVALID_INPUT, msg:
      "[AXIOM] rust lane cannot read the verification scope lock (fail-closed): " &
      lockPath & ": " & e.msg))
  let rustCheck = validateRustScopeSection(lockData)
  if rustCheck.checked and not rustCheck.ok:
    return err(CliError(kind: CliOutcome.INVALID_INPUT, msg:
      "[AXIOM] rust lane refuses an invalid vks_rust scope declaration " &
      "(fail-closed): " & rustCheck.reason))
  if rustCheck.checked:
    let binding = verifyRustSignatureBinding(bindingRoots, lockData)
    if not binding.ok:
      return err(CliError(kind: CliOutcome.INVALID_INPUT, msg:
        "[AXIOM] rust lane refuses a scope declaration whose signatureHash does " &
        "not bind to the declared signature (fail-closed): " & binding.reason))
  ok(lockData)

type RustTargetCommitBinding* = object
  ## External-subject scope lock commit binding outcome. `checked == false`
  ## means the lock declares no rust_targets section (legacy Nim-only lock).
  ## `relation` lists the per-target relation in declaration order
  ## (`exact` / `ancestor`), comma-joined.
  checked*: bool
  ok*: bool
  relation*: string
  reason*: string

proc verifyRustTargetCommitBinding*(projectAbs: string; lockData: JsonNode):
    RustTargetCommitBinding {.raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## External-subject scope lock commit binding (fail-closed): every declared
  ## `rust_targets[].commit` must name a commit that exists in the measured
  ## subject repository and is either the measured HEAD (`exact`) or an
  ## ancestor of it (`ancestor`) — the same relation discipline as the
  ## execution-bound propositions claimRelation. A lock file committed in the
  ## subject cannot declare the commit that adds the lock itself (hash cycle),
  ## so exact-only would block every committed lock; an unrelated or absent
  ## commit fails closed. A 64-char commit-or-tree is refused (a tree is not a
  ## commit claim). Applied only on the external-subject path (execution-bound
  ## subject binding): the repo-fixture lock keeps its historical fixture
  ## commits on the existing path.
  let targets = lockData{"rust_targets"}
  if targets.isNil or targets.kind != JArray:
    return RustTargetCommitBinding(checked: false, ok: true)
  let measured = subjectGitIdentity(projectAbs).gitRef
  if measured.len != 40:
    return RustTargetCommitBinding(checked: true, ok: false,
      reason: "measured subject HEAD is unmeasurable (not a git checkout or rev-parse failed)")
  var relations: seq[string] = @[]
  for i, entry in targets.elems:
    let declared = entry{"commit"}.getStr("").toLowerAscii()
    let sym = entry{"symbol"}.getStr("")
    if declared.len != 40:
      return RustTargetCommitBinding(checked: true, ok: false,
        reason: "rust_targets[" & $i & "] (" & sym & ").commit '" & declared &
          "' is not a 40-char commit; the external subject binding requires a " &
          "commit, not a tree (fail-closed)")
    var relationRes: Result[string, string]
    try:
      relationRes = executionBoundClaimRelation(projectAbs, declared, measured)
    except Exception as e:
      relationRes = Result[string, string](ok: false, err: e.msg)
    if relationRes.isErr:
      return RustTargetCommitBinding(checked: true, ok: false,
        reason: "rust_targets[" & $i & "] (" & sym & "): " & relationRes.error)
    relations.add(relationRes.get)
  RustTargetCommitBinding(checked: true, ok: true,
    relation: relations.join(","))

proc resolveSpecsFile(specRefPath: string; projectAbs: string;
    repoRoot: string; stateRoot: string = ""): Result[string, string] {.raises: [],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Resolve the specRef's path half against the anchors it can honestly name:
  ## the repo root (the committed, repo-relative form), the subject root, the
  ## subject root's bare sidecar name, and (issue #1731, zero-footprint clean
  ## subjects) the state root's `data/` directory next to the scope lock
  ## (`$AXIOM_STATE_DIR/data/<specRef>` / its bare sidecar name). First
  ## existing path wins; none → explicit not-ok (fail-closed — no silent spec
  ## substitution).
  var candidates = @[repoRoot / specRefPath, projectAbs / specRefPath,
                     projectAbs / splitFile(specRefPath).name]
  if stateRoot.len > 0:
    candidates.add(stateRoot / "data" / specRefPath)
    candidates.add(stateRoot / "data" / splitFile(specRefPath).name)
  for c in candidates:
    if fileExists(c):
      return ok(c)
  err("specRef path '" & specRefPath &
      "' does not resolve against the repo root, the subject root, or the " &
      "state root data directory (fail-closed)")

## ---------------------------------------------------------------------------
## v1.93 (issue #977): signature-stage declared-spec decode attempt
## ---------------------------------------------------------------------------
## When a declared target's LLBC signature is admitted but its BODY fails
## closed, the lane still runs the closed spec-post decoder against the
## admitted signature (parameters + return type). The result is recorded as
## the named spec-decode outcome; it NEVER changes the status, never mints a
## certificate, and never claims a proof (fail-closed UNKNOWN stays).
## Pure: no IO, no engine state.

type SignatureStageDecode* = object
  ok*: bool
  sort*: RustType
  isProp*: bool
  reason*: string

func signatureTypeLabel*(ty: RustType): string {.raises: [].} =
  ## Diagnostic-only readable label of an admitted signature type.
  case ty.kind
  of rtyInt: "u" & $ty.widthBits
  of rtyBool: "bool"
  of rtyFloat: "f64"
  of rtyRef: "ref " & ty.typeTag
  of rtyAdt: "adt " & ty.typeTag
  of rtyArray: "array " & ty.typeTag

proc signatureStageDecode*(postText: string; params: seq[RustParam];
    retType: RustType): SignatureStageDecode {.raises: [].} =
  ## Decode the sidecar `post` in the closed spec grammar against the admitted
  ## signature environment (parameter names/types + `result` of the return
  ## type). Reports whether the closed spec decoder accepted it, the term sort,
  ## and the exact decoder reason when it refused. A type the closed spec
  ## grammar cannot express stays a refusal with the decoder's own reason.
  var env: seq[SpecTypeEnvEntry] = @[]
  for p in params:
    env.add((name: p.name, ty: p.ty))
  let parsed = parseClosedSpecPost(postText, env, retType)
  if not parsed.ok:
    return SignatureStageDecode(ok: false, sort: parsed.sort,
      isProp: parsed.isProp, reason: parsed.reason)
  if parsed.sort.kind != rtyBool or not parsed.isProp:
    let lbl = signatureTypeLabel(parsed.sort)
    return SignatureStageDecode(ok: false, sort: parsed.sort,
      isProp: parsed.isProp,
      reason: "spec 'post' decoded to sort " & lbl &
        " (not a boolean proposition - fail-closed)")
  SignatureStageDecode(ok: true, sort: parsed.sort, isProp: parsed.isProp,
    reason: "")

proc signatureStageReason*(bodyReason: string;
    postText: string; params: seq[RustParam]; retType: RustType): string {.raises: [].} =
  ## Compose the lane reason for a declared target whose signature was admitted
  ## and whose body failed closed: the unchanged body rejection plus the exact
  ## spec-decode outcome against the admitted signature. The prefix is the
  ## historical lane prefix; the status stays `unknown` (never verified).
  let decoded = signatureStageDecode(postText, params, retType)
  var parts = "signature-stage spec-decode attempt: signature admitted (" & $params.len &
    " param[s], return " & signatureTypeLabel(retType) & ")"
  if decoded.ok:
    parts.add("; spec 'post' decoded (sort bool, prop)")
  else:
    parts.add("; spec 'post' NOT expressible in the closed grammar: " & decoded.reason)
  parts.add("; body: " & bodyReason)
  "out-of-subset grammar (fail-closed): " & parts

proc specEntryFor(specRef: string; symbol: string; projectAbs: string;
    repoRoot: string; stateRoot: string = ""): Result[JsonNode, string] {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## "<path>#<symbol>" → the subject-owned spec object in axiom.specs.json.
  ## The fragment must name EXACTLY the declared symbol; the specs file must
  ## carry a "post" string for it. Every deviation is an explicit not-ok.
  let hash = specRef.find('#')
  if hash < 0:
    return err("specRef '" & specRef & "' has no '#symbol' fragment (fail-closed)")
  let pathPart = specRef[0 ..< hash]
  let frag = specRef[(hash + 1) ..< specRef.len]
  if frag != symbol:
    return err("specRef fragment '" & frag & "' does not match the declared symbol '" &
               symbol & "' (fail-closed)")
  let fileRes = resolveSpecsFile(pathPart, projectAbs, repoRoot, stateRoot)
  if fileRes.isErr:
    return err(fileRes.error)
  var specs: JsonNode
  try:
    specs = parseJson(readFile(fileRes.get()))
  except CatchableError as e:
    return err("spec sidecar unreadable: " & fileRes.get() & ": " & e.msg)
  let specsObj = specs{"specs"}
  if specsObj.isNil or specsObj.kind != JObject:
    return err("spec sidecar has no 'specs' object: " & fileRes.get() & " (fail-closed)")
  let entry = specsObj{frag}
  if entry.isNil or entry.kind != JObject:
    return err("spec sidecar has no entry for '" & frag & "': " &
               fileRes.get() & " (fail-closed)")
  let post = entry{"post"}
  if post.isNil or post.kind != JString or post.getStr().len == 0:
    return err("spec entry '" & frag & "' has no non-empty string 'post' (fail-closed)")
  ok(entry)

proc resolveLaneModule*(lockModule: string; projectAbs: string;
    repoRoot: string; packageDir: string = ""): string {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The declaration's own scope-lock module entry, resolved; the subject's
  ## src/lib.rs is the fallback (the crate's only module). "" = unresolvable
  ## (fail-closed). The §6c v2 claim measurement reuses the SAME resolution
  ## walk as the declared issuance path — one module identity, one discipline.
  ## Audit F4 (fail-closed): a lock module relative path that exists as
  ## DISTINCT files in BOTH the repo tree and the subject tree is an
  ## ambiguous subject binding — no candidate is chosen, the identity bundle
  ## gaps. Only an unambiguous owner (exactly one tree holds the file, or
  ## both joins name the SAME file) resolves.
  ## issue #1731 (workspace subjects): `packageDir` is the selected workspace
  ## member directory — a member-relative lock module (`src/conn/mod.rs`)
  ## resolves there, while a workspace-relative lock module
  ## (`rustls/src/conn/mod.rs`) resolves against the workspace-root subject.
  var roots: seq[string] = @[repoRoot, projectAbs]
  if packageDir.len > 0 and packageDir != projectAbs:
    roots.add(packageDir)
  var hit = ""
  for root in roots:
    let candidate = normalizePathEnd(root / lockModule)
    if fileExists(candidate):
      if hit.len == 0:
        hit = candidate
      elif hit != candidate:
        return ""  # ambiguous owner across distinct trees (audit F4)
  if hit.len > 0:
    return hit
  let fallback = projectAbs / "src" / "lib.rs"
  if fileExists(fallback):
    return fallback
  if packageDir.len > 0 and packageDir != projectAbs:
    let memberFallback = packageDir / "src" / "lib.rs"
    if fileExists(memberFallback):
      return memberFallback
  ""

proc subjectSourceFingerprint*(subjectRoot: string): string {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The D1 fingerprint over the subject `.rs` set — the SAME construction
  ## the rust subject input contract's (c1) half uses (rustSourcePolicy
  ## collection + encodeFingerprintRecord + finalizeSourceFingerprint), so
  ## the §6c v2 bundle binds exactly what the contract would bind. "" = the
  ## measurement gap (fail-closed): an unreadable file, an invalid UTF-8
  ## name, or a degenerate empty set is never folded into a passable digest.
  var records: seq[seq[byte]]
  let collected = collectSubjectFileSet(subjectRoot, rustSourcePolicy)
  for relEntry in collected.paths:
    if validateUtf8(relEntry) >= 0:
      return ""
    let digestInfo = sha256FileT(subjectRoot / relEntry)
    if digestInfo.isErr():
      return ""
    records.add(encodeFingerprintRecord(relEntry, digestInfo.value))
  if records.len == 0:
    return ""
  finalizeSourceFingerprint(records)

type LaneIdentityMeasurement = object
  ## The §6c v3 production-time identity measurement outcome. `gap == ""` iff
  ## the identity document is fully measured (all-or-nothing — a partial
  ## sidecar is never written).
  gap*: string
  doc*: JsonNode

proc measureSkReportIdentity*(projectAbs, stateRoot, repoRoot,
                              charonMeasured: string;
                              claim: LaneClaimIdentity): LaneIdentityMeasurement {.
    raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## THE §6c v3 production-time identity measurement (bundle production
  ## authority: the lane — productization_contract.md §6c v3). Every field
  ## comes from an EXISTING primitive over the objects the run actually
  ## consumed; the first unmeasurable field fails the WHOLE bundle
  ## (all-or-nothing) with a verbatim gap reason — no partial sidecar, no
  ## default value, never a fabricated identity. Local state only: no
  ## GITHUB_TOKEN dependency (the remote ledger stays on the issuance path).
  if not claim.measured:
    result.gap = "claim identity unmeasurable: " & claim.gapReason
    return
  let git = subjectGitIdentity(projectAbs)
  if git.gitRef.len == 0:
    result.gap = "subject git identity unmeasurable (rev-parse failed or not a git repo)"
    return
  let moduleRel = try: relativePath(claim.moduleAbs, projectAbs)
                  except CatchableError: ""
  if moduleRel.len == 0 or isAbsolute(moduleRel) or moduleRel.startsWith(".."):
    result.gap = "resolved module '" & claim.moduleAbs &
      "' has no subject-relative form (fail-closed)"
    return
  let moduleSha = fileSha256Hex(claim.moduleAbs)
  if moduleSha.isErr:
    result.gap = "module digest unmeasurable: " &
      moduleSha.error
    return
  let srcFp = subjectSourceFingerprint(projectAbs)
  if srcFp.len == 0:
    result.gap = "subject source fingerprint unmeasurable (empty or unreadable `.rs` set)"
    return
  let lockSha = fileSha256Hex(stateRoot / "data" / "verification_scope.lock")
  if lockSha.isErr:
    result.gap = "scope lock digest unmeasurable: " & lockSha.error
    return
  if charonMeasured.len == 0:
    result.gap = "charon measured identity absent"
    return
  let token = rustToolchainIdentityToken(rustToolchainFingerprint(""))
  let tokenProblem = validateRustToolchainIdentityToken(token)
  if tokenProblem.len > 0:
    result.gap = "rust toolchain identity unmeasurable: " & tokenProblem
    return
  let cargoLock = fileSha256Hex(projectAbs / "Cargo.lock")
  if cargoLock.isErr:
    result.gap = "Cargo.lock digest unmeasurable (a comparable run requires " &
      "the placed lock — dependencies unpinned otherwise): " & cargoLock.error
    return
  let cargoMan = fileSha256Hex(projectAbs / "Cargo.toml")
  if cargoMan.isErr:
    result.gap = "Cargo.toml digest unmeasurable: " & cargoMan.error
    return
  var rejectionNode: JsonNode = newJNull()
  if claim.rejection.rule.len > 0:
    var skeletonSha = ""
    if claim.rejection.rawPath.len > 0 and claim.leafReason.len > 0:
      skeletonSha = sha256Hex(claim.leafReason.replace(
        claim.rejection.rawPath, axiomSkReportSkeletonMarker))
    rejectionNode = %*{
      "rule": %claim.rejection.rule,
      "index": %claim.rejection.index,
      "crateName": %claim.rejection.crateName,
      "contentSha256": %claim.rejection.contentSha256,
      "skeletonSha256": %skeletonSha,
    }
  result.doc = %*{
    "schemaVersion": %axiomSkReportIdentitySchemaVersion,
    "identity": %*{
      "subject": %*{
        "commit": %git.gitRef,
        "modulePath": %moduleRel,
        "moduleSha256": %moduleSha.get(),
        "sourceFingerprint": %srcFp,
      },
      "claim": %*{
        "symbol": %claim.symbol,
        "specRef": %claim.specRef,
        "postSha256": %claim.postSha256,
      },
      "scope": %*{
        "rustTargetsSha256": %lockSha.get(),
      },
      "toolchain": %*{
        "charon": %charonMeasured,
        "rustc": %token,
        "cargoLockSha256": %cargoLock.get(),
        "cargoManifestSha256": %cargoMan.get(),
        "nim": %("Nim " & NimVersion),
      },
      "rejection": rejectionNode,
    },
  }
  # §6c v3 — the run-level extraction feature set (empty = default).
  let featureArr = %claim.cargoFeatures
  result.doc{"identity"}{"claim"}["cargoFeatures"] = featureArr
  if claim.embedded.len > 0:
    var embeddedArr: seq[JsonNode] = @[]
    for e in claim.embedded:
      embeddedArr.add(%*{
        "index": %e.index,
        "crateName": %e.crateName,
        "contentSha256": %e.contentSha256,
      })
    result.doc{"identity"}["embeddedContentAttested"] = %embeddedArr

proc classifyIssuanceBlock(rec: RustIssuanceRecord): tuple[status: string; reason: string] {.
    raises: [].} =
  ## The honest-failure projection of one issuance record (issued handled by
  ## the caller). Provenance is the PENDING family (network/ledger
  ## unavailable is not a verification verdict); a CONFIRMED kernel decline
  ## is the "failed" branch (the counterexample was replayed against the
  ## real subject — an observed disagreement, not a pending question); the
  ## unconfirmed kernel decline stays the cvUnresolved "unknown" precedent;
  ## the writer's refusal is OUR mint failing (error-class); every other
  ## stage is PENDING "unknown".
  if rec.counterexampleConfirmed:
    return ("failed", rec.blockReason)
  if rec.blockStage == "provenance":
    ("unknown", "provenance unavailable: " & rec.blockReason)
  elif rec.blockStage == "kernel":
    # Kernel decline. A CONFIRMED decline was already returned as "failed"
    # above (the replay observed an in-domain counterexample); this branch is
    # the UNCONFIRMED residue — the Lean kernel yields no solver model by
    # itself, so without the in-pipeline SMT+replay confirmation there are no
    # replay input literals to project (see the module docstring).
    # cvUnresolved precedent — fail-closed "unknown", never "failed".
    ("unknown", "spec declined by kernel; counterexample unconfirmed " &
      "(cvUnresolved precedent, ir_pipeline_runner.nim:1450-1458): " &
      rec.blockReason)
  elif rec.blockStage == "writer":
    ("error", "certificate writer refused (" & rec.blockStage & "): " & rec.blockReason)
  else:
    ("unknown", rec.blockStage & ": " & rec.blockReason)

const rustLaneExitContract* = "axiom.rust-lane.exit.v1"

func llbcRawFunDeclCount(root: JsonNode): Option[int] {.raises: [].} =
  ## The discovery denominator: every `fun_decl` in the document, addressable
  ## or not. `llbcFunDeclNamePaths` filters by construction (unadmitted trait
  ## impl shapes, scalar/primitive owners, non-Ident name elements), so its
  ## length can never
  ## stand in for this number — the two would be identical by arithmetic and
  ## the "discovered vs addressable" distinction would be vacuous.
  ##
  ## `none` = not measurable from the document (no `translated`, or no
  ## `fun_decls` array). Callers must report that as `enumerated: false` rather
  ## than asserting enumeration it did not perform. An `Option` rather than a
  ## `-1` sentinel: a numeric sentinel invites readers (and the generated type
  ## registry's numeric template) to treat the value as a count.
  ##
  ## (issue #219) A PROJECTION of `llbcFunDeclCoverage`, never a second count:
  ## the addressability ledger's `funDecls - names.len` must close against the
  ## SAME number this reports, so both are read from one walk of the document.
  let coverage = llbcFunDeclCoverage(root)
  if coverage.measured: some(coverage.funDecls) else: none(int)

func intFieldOr(node: JsonNode; fallback: int): int {.raises: [].} =
  ## The node's value when it is an integer, `fallback` otherwise. Callers pass
  ## a value outside their own domain (every count here is >= 0), so "absent or
  ## mistyped" collapses into the same rejection as "out of range".
  if node != nil and node.kind == JInt: node.getInt() else: fallback

func laneCoverageSelfConsistent(report: JsonNode; verified, failed, unknown,
                                errors, timeouts: int): bool {.raises: [].} =
  ## Can this report's own `coverage` block support its own `summary`? Both
  ## blocks are written by the same producer (`runRustLaneCli` §⑦), so these are
  ## self-consistency conditions on one document — not a second verdict
  ## authority. A document that cannot measure its denominator, or that carries
  ## two disagreeing views of the same counters, proves nothing: fail closed.
  let coverage = report.getOrDefault("coverage")
  let enumerated = coverage.getOrDefault("enumerated")
  let total = intFieldOr(coverage.getOrDefault("total"), -1)
  let addressable = intFieldOr(coverage.getOrDefault("addressable"), -1)
  let outcomeSum = verified + failed + unknown + errors
  # The denominator must be MEASURED and carried: `enumerated: false` (or a
  # missing/negative `total`) makes "no targets" indistinguishable from "not
  # measurable", and absence must never be read as emptiness.
  let measured = coverage != nil and coverage.kind == JObject and
    enumerated != nil and enumerated.kind == JBool and enumerated.getBool()
  let denominatorOk = total >= 0 and addressable >= 0
  # Declared but unaddressable: a coverage hole, not an empty run.
  let noHole = not (verified == 0 and total > 0 and addressable == 0)
  # Nothing declared yet outcomes recorded: the counters describe no document.
  let describesRun = not (total == 0 and outcomeSum > 0)
  let agrees = intFieldOr(coverage.getOrDefault("verified"), -1) == verified and
    intFieldOr(coverage.getOrDefault("failed"), -1) == failed and
    intFieldOr(coverage.getOrDefault("unknown"), -1) == unknown and
    intFieldOr(coverage.getOrDefault("error"), -1) == errors
  # Funnel arithmetic: every addressable target lands in exactly one of the four
  # outcome counters. `timeoutCount` is not one of them (this lane emits it as a
  # literal 0 and never increments `failed` on a timeout), so a nonzero timeout
  # suspends the identity — such a report is already failed closed by the
  # `timeouts > 0` rule in the caller.
  let funnelHolds = timeouts > 0 or outcomeSum == addressable
  measured and denominatorOk and noHole and describesRun and agrees and
    funnelHolds

func rustLaneExitCode*(report: JsonNode; requirePerfectAsi: bool = false): int {.
    raises: [], axiomDecision(id = "DECISION-0830", reason = "Rust lane exit projection consumes the lane's own summary and coverage block as its declared contract (axiom.rust-lane.exit.v1); unknown/error/blocking are unresolved and fail closed. The lane module does not write canonical runOutcome itself: the engine persists canonical proof state whose VDA-decided runOutcome (PASS for verified-only, FAIL for failed, INCONCLUSIVE for unknown/error) agrees with this exit code, so this projection must not route through projectRunOutcome", adr = "docs/adr/0001-fail-closed-result-type.md", introduced = "v34").} =
  ## Explicit, versioned exit contract for the rust subject lane
  ## (`axiom.rust-lane.exit.v1`). This lane module produces extraction/issuance
  ## observations and no canonical run accounting of its own, so it does NOT
  ## route through projectRunOutcome — a summary inside the shared run rule
  ## would be a second verdict authority. The engine (`axiom_engine.nim`
  ## `persistRustLaneCanonicalState`) projects the same lane report into the
  ## canonical proof state read by `ax report --json`/`--ci-result`; the
  ## VDA-decided runOutcome there agrees with this exit code (verified-only ->
  ## PASS/0, failed -> FAIL/1, unknown/error -> INCONCLUSIVE/1).
  ##
  ## Fail-closed: success requires that every declared target either satisfied
  ## its claim or produced no unresolved claim (`unknown`/`error` are
  ## unresolved, never success), that no failure/timeout/blocking failure was
  ## recorded, and that at least one target was verified (or the lane had no
  ## targets at all). Undeclared guard-probe targets are non-claiming and land
  ## in `unknown` today — this contract keeps them fail-closed until the lane
  ## emits a `NOT_REQUIRED` decision for zero-goal probes.
  ##
  ## Issue #404 — the report's own `coverage` block is checked for
  ## self-consistency before any success return: it is the same producer's
  ## second view of the same counters (`runRustLaneCli` §⑦), not a new verdict
  ## authority — the check only asks whether this document proves its claim.
  let summary = report.getOrDefault("summary")
  if summary.isNil or summary.kind != JObject:
    return 1
  let verifiedNode = summary.getOrDefault("verified")
  let failedNode = summary.getOrDefault("failedCount")
  let timeoutNode = summary.getOrDefault("timeoutCount")
  let statusCounts = summary.getOrDefault("statusCounts")
  if verifiedNode.isNil or verifiedNode.kind != JInt or
     failedNode.isNil or failedNode.kind != JInt or
     timeoutNode.isNil or timeoutNode.kind != JInt or
     statusCounts.isNil or statusCounts.kind != JObject:
    return 1
  let verified = verifiedNode.getInt()
  let failed = failedNode.getInt()
  let timeouts = timeoutNode.getInt()
  let unknownNode = statusCounts.getOrDefault("unknown")
  let errorNode = statusCounts.getOrDefault("error")
  if unknownNode.isNil or unknownNode.kind != JInt or
     errorNode.isNil or errorNode.kind != JInt:
    return 1
  let unknown = unknownNode.getInt()
  let errors = errorNode.getInt()
  if verified < 0 or failed < 0 or timeouts < 0 or unknown < 0 or errors < 0:
    return 1
  # ── Report self-consistency (issue #404) ───────────────────────────────
  # Reads ONLY the document this lane already produced (`coverage` and
  # `summary` are written together in `runRustLaneCli` §⑦), so it adds no
  # authority: the question is whether the report proves its own claim, never
  # what the claim should have been.
  if not laneCoverageSelfConsistent(report, verified, failed, unknown, errors,
                                    timeouts):
    return 1
  if failed > 0 or timeouts > 0 or errors > 0:
    return 1
  let blocking = summary.getOrDefault("blockingFailure")
  if not blocking.isNil and blocking.kind == JBool and blocking.getBool():
    return 1
  if requirePerfectAsi:
    let ratio = summary.getOrDefault("verifiedRatio")
    let ratioValue =
      if ratio.isNil: 0.0
      elif ratio.kind == JFloat: ratio.getFloat()
      elif ratio.kind == JInt: toFloat(ratio.getInt())
      else: 0.0
    if ratioValue < 1.0:
      return 1
  if unknown > 0:
    return 1
  # verified > 0 with no unresolved/error/failed target is the only
  # claim-establishing success. verified == 0 with nothing unresolved is the
  # empty (no declared target) run — nothing was claimed, so nothing failed.
  0

func rustLaneCoverageLine*(coverage: LlbcFunDeclCoverage): string {.
    raises: [].} =
  ## (issue #219) THE lane's ADDRESSABILITY observable — ONE log line on the
  ## EXISTING log channel (logLines → ProofReport.logLines → stderr), never a
  ## report field: the schema stays `axiom.report.v1`
  ## (docs/spec/replay_evidence_policy.md §8 "no new JSON fields";
  ## docs/spec/productization_contract.md §6c compares payload leaves —
  ## a summary key would be a new payload leaf).
  ##
  ## `named=<names.len> skipped=<n - names.len>` is the producer's OWN ledger
  ## (llbcFunDeclCoverage — nothing is re-derived here), and the parenthesized
  ## suffix names WHICH structured-name filter dropped each skipped decl (the
  ## closed LlbcSkipReasons vocabulary).
  ##
  ## WHAT IS NEW HERE, and what is deliberately NOT: that run-coverage line
  ## already reports `total` (the document's measured fun_decl count) and
  ## `addressable` (the SELECTED candidate set, post `--target`), but it cannot
  ## say how many enumerated decls carry a structured name nor WHY the rest do
  ## not. This line carries exactly those two facts: `named` = the
  ## enumeration's addressable decls (the set the candidate stage selects
  ## from) and `skipped` = their complement. It does NOT re-print the raw
  ## fun_decl count — `coverage: total=` owns that number — and it does NOT
  ## reuse the word `addressable` for a different quantity. Read together,
  ## `named + skipped == coverage total`.
  ##
  ## The addressability LIMIT is documented intentional scope
  ## (docs/spec/rust_certified_subset.md §1 "honest limits", repeated in this
  ## module's docstring): the line makes it COUNTABLE, it never widens it.
  result = "[AXIOM][rust-lane] addressability: named=" & $coverage.names.len &
    " skipped=" & $(coverage.funDecls - coverage.names.len)
  var buckets: seq[string] = @[]
  for s in coverage.skippedByReason:
    if s.count > 0:
      buckets.add(s.reason & "=" & $s.count)
  if buckets.len > 0:
    result.add(" (" & buckets.join(", ") & ")")

proc preflightExeAvailable(exe: string): bool {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Existence probing only (charon_runner's Q4 discipline): a bare name keeps
  ## PATH dispatch, an explicit path is honored as given. Never executes.
  try:
    if exe.len == 0:
      return false
    if exe.contains('/') or exe.contains('\\'):
      fileExists(exe)
    else:
      findExe(exe).len > 0
  except CatchableError:
    false

func firstCommandToken(cmd: string): string {.raises: [].} =
  ## First argv token of a configured command string (quote-aware), for
  ## existence probing of `AXIOM_RUSTCHECK_CMD` without executing it.
  let t = cmd.strip()
  if t.len == 0:
    return ""
  if t[0] == '"':
    var i = 1
    while i < t.len and t[i] != '"':
      inc i
    return t[1 ..< i]
  var i = 0
  while i < t.len and t[i] notin {' ', '\t'}:
    inc i
  t[0 ..< i]

proc rustLanePreflight(lockData: JsonNode; projectAbs, repoRoot, charonExe: string;
    log: var seq[string]; packageDir: string = ""): Result[bool, CliError] {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## (issues #669/#668) Fail closed BEFORE any vault/extraction side effect:
  ## every reference the DECLARED lock makes must resolve in THIS environment.
  ##
  ## Fatal classes (a malformed declaration is not a verification claim):
  ##   (1) a declared `rust_targets[].module` resolves in neither the repo nor
  ##       the subject root — the lock→file binding (#669);
  ##   (2) an explicitly set `AXIOM_RUSTCHECK_CMD` names no executable — the
  ##       pipeline→extractor binding (#668).
  ## Advisory classes (logged only, never renumbered): charon/cargo/lake and
  ## the built Lean olean are ENVIRONMENT-provided, and the lane's own pin gate
  ## (crNotFound/crPinMismatch) and extractor sentinel (-2/-3) already fail
  ## closed per target. Preflight must not change that declared exit contract
  ## (verify-rust-lane-live's unknown-only exit 1 is the negative control); it
  ## only keeps the deficiency visible in the lane log instead of in the dark.
  for entry in lockData{"rust_targets"}.elems:
    let sym = entry{"symbol"}.getStr()
    if sym.len == 0:
      continue
    let modName = entry{"module"}.getStr()
    if resolveLaneModule(modName, projectAbs, repoRoot, packageDir).len == 0:
      return err(CliError(kind: CliOutcome.INVALID_INPUT, msg:
        "[AXIOM] rust lane preflight (fail-closed): declared target '" & sym &
        "' names module '" & modName & "' which resolves in neither the repo " &
        "nor the subject root (lock->file binding, issue #669)"))
  # issue #1732: the subject input contract's Cargo identity must hold BEFORE
  # extraction. Checking it after `charon cargo` let Cargo create a missing
  # Cargo.lock in the subject checkout, mutating the subject (zero-footprint
  # violation) and laundering the lock-absent refusal into a pass.
  let cargoPreflight = rustSubjectCargoPreflight(projectAbs)
  if not cargoPreflight.ok:
    return err(CliError(kind: CliOutcome.INVALID_INPUT, msg:
      "[AXIOM] rust lane preflight (fail-closed): subject input contract: " &
      cargoPreflight.reason))
  let rcheckCmd = getEnv("AXIOM_RUSTCHECK_CMD", "").strip()
  if rcheckCmd.len > 0:
    let tok = firstCommandToken(rcheckCmd)
    if not preflightExeAvailable(tok):
      return err(CliError(kind: CliOutcome.INVALID_INPUT, msg:
        "[AXIOM] rust lane preflight (fail-closed): AXIOM_RUSTCHECK_CMD names " &
        "no executable ('" & tok & "') — pipeline->extractor binding, issue #668"))
  else:
    let leanSource = repoRoot / "proofs" / "IR" / "RustReferenceExtractor.lean"
    if not fileExists(leanSource):
      log.add("[AXIOM][rust-lane] preflight: extractor source absent (" &
        leanSource & ") and AXIOM_RUSTCHECK_CMD unset — extractor legs fail closed")
    else:
      let oleanReason = leanOleanPreflightReason(repoRoot / "proofs")
      if oleanReason.len > 0:
        log.add("[AXIOM][rust-lane] preflight: " & oleanReason)
  if not preflightExeAvailable(charonExe):
    log.add("[AXIOM][rust-lane] preflight: charon unavailable ('" & charonExe &
      "') — the identity pin gate fails closed")
  if not preflightExeAvailable("cargo"):
    log.add("[AXIOM][rust-lane] preflight: cargo unavailable — " &
      "'charon cargo' extraction cannot run")
  ok(true)

const
  RustFeatureMarker = ".axiom-rust-features-v1"
  RustFeatureScopeRecovery = ". Use separate state and write vault roots for different Cargo feature sets."

type RustFeatureRootState = enum
  frEmpty, frBound

proc inspectFeatureRoot(root, digest: string): Result[RustFeatureRootState, string] {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if not dirExists(root):
    if fileExists(root) or symlinkExists(root):
      return err("output root is not a directory: " & root)
    return ok(frEmpty)
  let marker = root / RustFeatureMarker
  if symlinkExists(marker):
    return err("binding is a symbolic link: " & marker)
  if not dirExists(marker):
    for _ in walkDir(root, checkDir = true):
      return err("nonempty output root has no valid binding: " & root)
    return ok(frEmpty)
  var matched = false
  for kind, name in walkDir(marker, relative = true, checkDir = true):
    if kind != pcDir or name != digest or matched:
      return err("different or malformed feature binding: " & marker)
    for _ in walkDir(marker / name, checkDir = true):
      return err("malformed feature binding: " & marker)
    matched = true
  if not matched:
    return err("incomplete feature binding: " & marker)
  ok(frBound)

proc bindRustFeatureRoots(stateNamespace, vault: string; features: seq[string]): Result[bool, string] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let roots = [stateNamespace, vault]
  let digest = sha256Hex(sortedCanonicalJson(%features))
  var states: array[2, RustFeatureRootState]
  try:
    for i, root in roots:
      let state = inspectFeatureRoot(root, digest)
      if state.isErr: return err(state.error)
      states[i] = state.get()
    for i, root in roots:
      if states[i] == frBound: continue
      createDir(root)
      let marker = root / RustFeatureMarker
      if not existsOrCreateDir(marker):
        createDir(marker / digest)
      let state = inspectFeatureRoot(root, digest)
      if state.isErr: return err(state.error)
      if state.get() != frBound:
        return err("missing feature binding after reservation: " & root)
    ok(true)
  except CatchableError as e:
    err(e.msg)

func batchTargetDirKey*(module, symbol: string): string {.raises: [].} =
  ## §10.8 §3 — the deterministic per-target state-root key
  ## sha256Hex(module || 0x00 || symbol). The NUL separator makes the
  ## (module, symbol) pair unambiguous under concatenation.
  sha256Hex(module & "\x00" & symbol)

func batchSidecarPath(workDir, module, symbol: string): string {.raises: [].} =
  ## §10.8 §3 — where THIS target's §6c identity sidecar lives.
  workDir / "targets" / batchTargetDirKey(module, symbol) /
    "skreport-identity.json"

func declaredSymbolList(lockData: JsonNode): seq[string] {.raises: [].} =
  ## §10.8 §1 — the declared batch manifest: `rust_targets` in declaration
  ## order. The lock IS the manifest (no separate file, no new CLI flag).
  ## Empty symbols are impossible under a valid lock but are skipped here so
  ## an invalid one can never inject an empty candidate name.
  result = @[]
  for entry in lockData{"rust_targets"}.elems:
    let sym = entry{"symbol"}.getStr()
    if sym.len > 0:
      result.add(sym)

func laneTargetCandidates*(declNames: seq[LlbcFunDeclNamePath];
    target: string): seq[string] {.raises: [].} =
  ## Candidate fullNames for one `--target` spelling (issue #977): an exact
  ## owner-qualified structured name, an exact documented `<impl>` alias, or
  ## a bare last segment. The returned candidate is always the owner-qualified
  ## fullName (the canonical structured address consumed by the declared
  ## lock and the report).
  result = @[]
  for d in declNames:
    if d.fullName == target or
        (d.implSpelling.len > 0 and d.implSpelling == target) or
        d.lastSegment == target:
      result.add(d.fullName)

type
  RustLaneTargetSelectionKind* = enum
    rltsSingle, rltsBatch

  RustLaneTargetSelection* = object
    ## The target request mode and its candidate set are ONE value (issue
    ## #1725). Constructed only through the module-private validated
    ## constructors (`singleTargetSelection` / `batchTargetSelection`; the
    ## batch branch refuses an empty declared manifest). The variant fields
    ## are NOT exported, so callers cannot fabricate an empty batch selection
    ## or rebind a single-target request to the batch manifest — they read
    ## the value through `selectionKind` / `singleTarget` / `batchTargets`.
    case kind: RustLaneTargetSelectionKind
    of rltsSingle:
      target: string        ## owner-qualified LLBC fullName (resolved)
    of rltsBatch:
      targets: seq[string]  ## declared `rust_targets` manifest (non-empty)

  RustLaneTargetErrorKind* = enum
    rlteEmptyTarget, rlteNotFound, rlteAmbiguous, rlteEmptyBatch

  RustLaneTargetError* = object
    kind*: RustLaneTargetErrorKind
    target*: string
    candidates*: seq[string]

type RustLaneRunState = object
  selection: RustLaneTargetSelection
  declaredModules: Table[string, string]
  log: seq[string]
  report: JsonNode
  entries: JsonNode
  verified: int
  failed: int
  errorCount: int
  unknownCount: int
  attemptedCount: int
  batchSidecars: seq[tuple[dir: string, doc: JsonNode]]
  laneClaim: LaneClaimIdentity
  vaultManifest: VaultManifest
  vaultManifestDirty: bool

type RustLaneSweepConfig = object
  projectAbs: string
  packageDir: string
  stateRoot: string
  repoRoot: string
  vaultDir: string
  workDir: string
  features: seq[string]
  declared: Table[string, JsonNode]
  declaredModules: Table[string, string]
  llbcText: string
  llbcRoot: JsonNode
  preparedDoc: LlbcDeclDocument
  precomputedContract: RustInputContractResult
  depInfoPath: string
  llbcPath: string
  extractionLedger: Option[LedgerTransport]
  ledgerRepo: string
  manifestPath: string
  charonVersionLine: string
  footprintPre: RustSubjectFootprint
func rustLaneEntryFor(name, status, reason: string): JsonNode {.raises: [].} =
  %*{"name": %name, "status": %status, "reason": %reason}

func rustLaneDeclaredEntryFor(st: RustLaneRunState; name, status,
                             reason: string): JsonNode {.raises: [].} =
  result = rustLaneEntryFor(name, status, reason)
  if st.selection.kind == rltsBatch:
    result["module"] = %st.declaredModules.getOrDefault(name, "")
    result["irHash"] = %""
proc finishRustLaneRun(st: var RustLaneRunState;
    projectAbs, stateRoot, repoRoot, workDir: string;
    run: CharonRunResult): RustLaneCliReport {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  # section 6c v3 - the production-time identity sidecar at THE report production
  # point (the lane is the bundle production authority,
  # productization_contract.md section 6c v3; all-or-nothing). A measurement gap
  # writes NOTHING: the payload then carries no identityBundleDigest key
  # and the section 6c comparison records identity unknown (fail-closed), with
  # the gap logged verbatim on the existing lane log channel. Local state
  # only - no GITHUB_TOKEN dependency (the remote ledger stays where it
  # is: the issuance path). Any unexpected failure is a gap too - the
  # sidecar is best-effort local state, never a crash channel. section 10.8 batch
  # mode takes the per-target branch (collected `batchSidecars`, one per
  # declared target) and adds no root identityBundleDigest.
  try:
    if st.selection.kind == rltsBatch:
      # section 10.8 section 3 - one section 6c sidecar per target under its own state root
      # (`targets/<sha256Hex(module || 0x00 || symbol)>/`). The aggregate
      # report's payload digest binds every sidecar to the SAME document.
      # No root `identityBundleDigest` here: the section 6c v3 self-binding chain
      # is the single-target shape; the batch identity axis is per-row
      # (section 10.8 section 2) and no new payload leaf is introduced (R5).
      let payloadSha = sha256Hex(sortedCanonicalJson(st.report))
      for item in st.batchSidecars:
        var doc = item.doc
        doc["binding"] = %*{"payloadSha256": %payloadSha}
        createDir(item.dir)
        writeFile(item.dir / "skreport-identity.json",
                  sortedCanonicalJson(doc) & "\n")
    else:
      let identity = measureSkReportIdentity(projectAbs, stateRoot, repoRoot,
                                             run.versionLine, st.laneClaim)
      if identity.gap.len == 0:
        st.report["identityBundleDigest"] = %identityBindingDigest(identity.doc)
        let payloadSha = sha256Hex(sortedCanonicalJson(st.report))
        var doc = identity.doc
        doc["binding"] = %*{"payloadSha256": %payloadSha}
        if st.laneClaim.rejection.rule.len > 0:
          doc{"binding"}["rejection"] = %*{
            "reasonLeaf": %axiomSkReportRejectionReasonLeaf,
            "rawPath": %st.laneClaim.rejection.rawPath,
          }
        createDir(workDir)
        writeFile(workDir / "skreport-identity.json",
                  sortedCanonicalJson(doc) & "\n")
      else:
        st.log.add("[AXIOM][rust-lane] §6c identity sidecar skipped: " & identity.gap)
  except Exception as e:
    if st.selection.kind == rltsSingle and not st.report{"identityBundleDigest"}.isNil:
      st.report.delete("identityBundleDigest")
    st.log.add("[AXIOM][rust-lane] §6c identity sidecar failed (gap): " & e.msg)
  let exitCode = rustLaneExitCode(st.report,
    requirePerfectAsi = getAxiomEnv(evRequirePerfectAsi) == "1")
  # The report document's durable observable: the SAME trajectory sink the
  # engine's report stage writes (logStage(skReport, extra) ->
  # <state>/logs/ax_prove_trajectory.jsonl, state-root routed). The stdout
  # channel is the engine's own emitAxShortcutResult discipline (flag-gated
  # for prove) - the lane changes neither.
  logStage(skReport, "", "rust subject lane completed", extra = st.report)
  RustLaneCliReport(outputJson: renderJsonMultiline(st.report),
                    logLines: st.log, exitCode: exitCode)

func emitRustLaneExtractionFailure(st: var RustLaneRunState;
    lockData: JsonNode; run: CharonRunResult) {.raises: [].} =
  st.entries = newJArray()
  var declCount = 0
  for entry in lockData{"rust_targets"}.elems:
    st.entries.add(rustLaneDeclaredEntryFor(st, entry{"symbol"}.getStr(), "unknown",
      "pinned charon extraction unavailable (" & $run.error & "): " & run.reason))
    inc declCount
  st.report["targets"] = st.entries
  st.report["summary"] = %*{
    "verified": %0, "failedCount": %0, "timeoutCount": %0,
    "verifiedRatio": %0.0,
    "statusCounts": %*{"verified": %0, "failed": %0, "unknown": %declCount, "error": %0}
  }
  st.log.add("[AXIOM][rust-lane] extraction failed: " & run.reason)

func emitRustLaneUnreadableLlbc(st: var RustLaneRunState;
    lockData: JsonNode; errMsg: string) {.raises: [].} =
  st.entries = newJArray()
  var declCount = 0
  for entry in lockData{"rust_targets"}.elems:
    st.entries.add(rustLaneDeclaredEntryFor(st, entry{"symbol"}.getStr(), "error",
      "produced LLBC unreadable after a successful extraction (fail-closed): " & errMsg))
    inc declCount
  st.report["targets"] = st.entries
  st.report["summary"] = %*{
    "verified": %0, "failedCount": %0, "timeoutCount": %0,
    "verifiedRatio": %0.0, "blockingFailure": %true,
    "statusCounts": %*{"verified": %0, "failed": %0, "unknown": %0, "error": %declCount}
  }

func singleTargetSelection(target: string): Option[RustLaneTargetSelection] {.raises: [].} =
  if target.len == 0:
    return none(RustLaneTargetSelection)
  some(RustLaneTargetSelection(kind: rltsSingle, target: target))

func batchTargetSelection(targets: seq[string]): Option[RustLaneTargetSelection] {.raises: [].} =
  ## THE only batch constructor: an empty declared manifest is not
  ## representable as a batch selection (fail-closed).
  if targets.len == 0:
    return none(RustLaneTargetSelection)
  some(RustLaneTargetSelection(kind: rltsBatch, targets: targets))

func selectionKind*(sel: RustLaneTargetSelection): RustLaneTargetSelectionKind {.
    raises: [].} =
  sel.kind

func singleTarget*(sel: RustLaneTargetSelection): string {.raises: [].} =
  ## The resolved owner-qualified fullName; "" for a batch selection.
  case sel.kind
  of rltsSingle: sel.target
  of rltsBatch: ""

func batchTargets*(sel: RustLaneTargetSelection): seq[string] {.raises: [].} =
  ## The declared manifest (non-empty by construction); @[] for a single
  ## selection.
  case sel.kind
  of rltsSingle: @[]
  of rltsBatch: sel.targets

func selectionCandidates(sel: RustLaneTargetSelection): seq[string] {.raises: [].} =
  case sel.kind
  of rltsSingle: @[sel.target]
  of rltsBatch: sel.targets

func selectionLen(sel: RustLaneTargetSelection): int {.raises: [].} =
  case sel.kind
  of rltsSingle: 1
  of rltsBatch: sel.targets.len

func resolveRustLaneTargets*(req: Option[string]; batch: seq[string]; decls: seq[LlbcFunDeclNamePath]): Result[RustLaneTargetSelection, RustLaneTargetError]
    {.raises: [], axiomDecision.} =
  ## PURE target-resolution authority (issue #1725): LLBC names + the request +
  ## the declared batch manifest decide the candidate set. The request mode is
  ## the discriminant: an absent request (`none`) is the ONLY batch path; a
  ## present request (`some`) must resolve to exactly one LLBC declaration and
  ## can never fall back to `batch`. Diagnostics (workspace hint) are
  ## projected at the CLI boundary, not here.
  if req.isNone:
    let batchSel = batchTargetSelection(batch)
    if batchSel.isNone:
      return err(RustLaneTargetError(kind: rlteEmptyBatch))
    return ok(batchSel.get())
  let requested = req.get()
  if requested.len == 0:
    return err(RustLaneTargetError(kind: rlteEmptyTarget, target: requested))
  let matches = laneTargetCandidates(decls, requested)
  if matches.len == 0:
    return err(RustLaneTargetError(kind: rlteNotFound, target: requested))
  if matches.len > 1:
    return err(RustLaneTargetError(kind: rlteAmbiguous, target: requested,
      candidates: matches))
  let single = singleTargetSelection(matches[0])
  if single.isNone:
    return err(RustLaneTargetError(kind: rlteNotFound, target: requested))
  ok(single.get())

func rustLaneTargetRefusalMessage*(e: RustLaneTargetError;
    lockPath: string = ""): string {.raises: [].} =
  ## Pure refusal-text projection, byte-identical to the pre-refactor wording.
  case e.kind
  of rlteEmptyBatch:
    "[AXIOM] rust lane batch mode (no --target) requires a non-empty " &
      "declared rust_targets manifest (fail-closed): " &
      (if lockPath.len > 0: lockPath else: "data/verification_scope.lock") &
      " declares no batch targets"
  of rlteEmptyTarget:
    "[AXIOM] --target requires a non-empty symbol name (fail-closed)"
  of rlteNotFound:
    "[AXIOM] --target " & e.target & " resolved to no extraction targets " &
      "(NotFound or Ambiguous). The rust lane requires exactly one match; " &
      "0 matches = NotFound, >1 = Ambiguous. Refusing an implicit " &
      "verification run on an unresolved target."
  of rlteAmbiguous:
    "[AXIOM] --target " & e.target & " resolved to more than one extraction " &
      "target (Ambiguous): " & e.candidates.join(", ") &
      ". The rust lane requires exactly one match."

func rustLaneWorkspaceHint*(text: string): string {.raises: [].} =
  ## Pure #1292 failure-mode-3 diagnostic text (diagnostic only; never widens
  ## acceptance). "" when the manifest declares no [workspace] table.
  ## issue #1731: a workspace root IS a supported subject root — the lane
  ## selects one workspace package and extracts it with `-p <package> --lib`.
  ## The hint now names that selection when a target still resolves to no
  ## extraction declaration.
  if declaresWorkspaceTable(text):
    " The subject root declares a [workspace] table (issue #1292 follow-up): " &
      "the extraction is pinned to ONE workspace package with " &
      "`-p <package> --lib`, selected from the declared rust_targets module " &
      "paths / symbol crate prefix. The requested target was not found in " &
      "that package's LLBC — name the full structured target path, or a " &
      "module under the member directory that declares it."
  else:
    ""

proc rustLaneWorkspaceSubjectHint(projectAbs: string): string {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Presentation-boundary I/O wrapper for the workspace hint: reads only the
  ## subject Cargo.toml, never subject source. Best-effort diagnostic.
  let subjManifest = projectAbs / "Cargo.toml"
  if not fileExists(subjManifest):
    return ""
  var manText = ""
  try:
    manText = readFile(subjManifest)
  except CatchableError:
    return ""
  rustLaneWorkspaceHint(manText)

proc measureSingleRustLaneClaim(selection: RustLaneTargetSelection;
    declared: Table[string, JsonNode]; projectAbs, repoRoot, stateRoot: string;
    features: seq[string]; packageDir: string = ""): LaneClaimIdentity {.
    raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  result = LaneClaimIdentity(
    gapReason: "run ended before single-target claim measurement")
  if selection.kind != rltsSingle:
    result.gapReason = "candidate count is " & $selectionLen(selection) &
      " — the §6c single-target claim scope is exactly one target"
    return
  let name = selection.target
  if not declared.hasKey(name):
    result.gapReason = "target '" & name &
      "' is not declared in vks_rust (no spec identity to bind)"
    return
  let lockEntry = declared[name]
  let specRefTxt = lockEntry{"specRef"}.getStr()
  if specRefTxt.len == 0:
    result.gapReason = "scope-lock entry has an empty specRef"
    return
  let specRes = specEntryFor(specRefTxt, name, projectAbs, repoRoot, stateRoot)
  if specRes.isErr:
    result.gapReason = "spec sidecar unmeasurable: " & specRes.error
    return
  let postTxt = specRes.get(){"post"}.getStr()
  if postTxt.len == 0:
    result.gapReason = "spec entry has an empty 'post'"
    return
  let moduleAbs = resolveLaneModule(lockEntry{"module"}.getStr(),
                                    projectAbs, repoRoot, packageDir)
  if moduleAbs.len == 0:
    result.gapReason = "subject module not found (fail-closed): declared '" &
      lockEntry{"module"}.getStr() & "'"
    return
  result = LaneClaimIdentity(measured: true, symbol: name,
    specRef: specRefTxt, postSha256: sha256Hex(postTxt),
    moduleAbs: moduleAbs, cargoFeatures: features)

proc logRustLaneProgress(st: var RustLaneRunState; idx, candLen: int;
    name: string) {.
    raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  if candLen > 1 and (((idx + 1) mod 25 == 0) or (idx + 1 == candLen)):
    logStage(skReport, "", "rust subject lane progress", extra = %*{
      "completed": %(idx + 1), "total": %candLen, "target": %name,
      "verified": %st.verified, "failed": %st.failed,
      "unknown": %st.unknownCount, "error": %st.errorCount
    })
proc prepareRustLaneCandidateIdentity(cfg: RustLaneSweepConfig;
    st: var RustLaneRunState; name: string; candLen: int):
    tuple[outcome: RustSubjectOutcome, batchIdentity: LaneIdentityMeasurement] {.
    raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  result.outcome = rustSubjectOutcomePrepared(
    cfg.preparedDoc, cfg.precomputedContract, name,
    rcheckExe = "", projectRoot = cfg.repoRoot, timeoutMs = 60_000)
  if st.selection.kind == rltsSingle:
    st.laneClaim.embedded = result.outcome.embeddedFiles
  # section 10.8 section 3 - measure THIS target's production-time claim identity with the
  # SAME primitive the single-target path uses, and collect its sidecar;
  # finish() binds it to the final aggregate payload. All-or-nothing per
  # target: a gap writes no sidecar for this target (others are unaffected).
  result.batchIdentity = LaneIdentityMeasurement(
    gap: "batch target identity not measured")
  if st.selection.kind == rltsBatch:
    var tclaim = LaneClaimIdentity(
      gapReason: "batch target claim identity unmeasurable")
    if cfg.declared.hasKey(name):
      let lockEntry = cfg.declared[name]
      let specRefTxt = lockEntry{"specRef"}.getStr()
      let modAbs = resolveLaneModule(lockEntry{"module"}.getStr(),
                                     cfg.projectAbs, cfg.repoRoot, cfg.packageDir)
      if specRefTxt.len == 0:
        tclaim.gapReason = "scope-lock entry has an empty specRef"
      elif modAbs.len == 0:
        tclaim.gapReason = "subject module not found (fail-closed): declared '" &
          lockEntry{"module"}.getStr() & "'"
      else:
        let specRes = specEntryFor(specRefTxt, name, cfg.projectAbs, cfg.repoRoot,
                                   cfg.stateRoot)
        if specRes.isErr:
          tclaim.gapReason = "spec sidecar unmeasurable: " & specRes.error
        else:
          tclaim = LaneClaimIdentity(measured: true, symbol: name,
            specRef: specRefTxt,
            postSha256: sha256Hex(specRes.get(){"post"}.getStr()),
            moduleAbs: modAbs,
            cargoFeatures: cfg.features)
    tclaim.embedded = result.outcome.embeddedFiles
    if result.outcome.rejection.rule.len > 0:
      # The validator's own structured refusal facts + the EXACT reason the
      # row will carry (skeleton material only, never a rewrite) - the same
      # binding the single-target path records.
      tclaim.rejection = result.outcome.rejection
      let stage = if result.outcome.producer.ok: "extraction" else: "producer"
      tclaim.leafReason = stage & ": " & result.outcome.agreement.reason
    result.batchIdentity = measureSkReportIdentity(cfg.projectAbs, cfg.stateRoot, cfg.repoRoot,
                                            cfg.charonVersionLine, tclaim)
    if result.batchIdentity.gap.len == 0:
      st.batchSidecars.add((
        dir: cfg.workDir / "targets" / batchTargetDirKey(
          cfg.declaredModules.getOrDefault(name, ""), name),
        doc: result.batchIdentity.doc))
    else:
      st.log.add("[AXIOM][rust-lane] " & name &
              " §6c identity sidecar skipped: " & result.batchIdentity.gap)
  (result.outcome, result.batchIdentity)

proc handleUndeclaredRustCandidate(cfg: RustLaneSweepConfig;
    st: var RustLaneRunState; name: string; outcome: RustSubjectOutcome;
    idx, candLen: int) {.
    raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  var guardModulePath = ""
  let guardModuleCandidate = cfg.projectAbs / "src" / "lib.rs"
  if fileExists(guardModuleCandidate):
    guardModulePath = guardModuleCandidate
  elif cfg.packageDir.len > 0 and
      fileExists(cfg.packageDir / "src" / "lib.rs"):
    guardModulePath = cfg.packageDir / "src" / "lib.rs"
  let rec = rustGuardObligationAttempt(cfg.llbcText, name,
                                       projectRoot = cfg.repoRoot,
                                       timeoutMs = 60_000,
                                       subjectRoot = cfg.projectAbs,
                                       subjectModulePath = guardModulePath,
                                       depInfoPath = cfg.depInfoPath,
                                       precomputedOutcome = some(outcome))
  if rec.attempted:
    inc st.attemptedCount
  st.entries.add(rustLaneDeclaredEntryFor(st, name, "unknown", rec.reason))
  inc st.unknownCount
  for i, g in rec.goalOutcomes:
    st.log.add("[AXIOM][rust-lane] guard " & name & " goal[" & $i & "/" &
            $rec.goalCount & "] proved=" & $g.proved &
            " declinedByKernel=" & $g.declinedByKernel &
            " z3Sat=" & $g.z3Sat & " scriptDigest=" & g.z3ScriptDigest &
            " modelRaw=<<<" & g.z3ModelRaw & ">>>" &
            " confirmed=" & $g.confirmed &
            " replayInputs=<<<" & g.replayInputs & ">>>" &
            " panicEvidence=<<<" & g.panicEvidence & ">>>" &
            " admissionNote=<<<" & g.admissionNote & ">>>" &
            " replayToolchain=" & g.replayToolchain &
            " extraction=" & pinnedCharonIdentity())
  logRustLaneProgress(st, idx, candLen, name)

proc parseSidecarLoopContract(entry: JsonNode; canonical: RustCanonical;
    name: string): tuple[ok: bool, lc: Option[RustLoopContract],
                         err: string] {.raises: [].} =
  ## v1.91 (issue #985): the optional sidecar loop contract for a loop
  ## function: `"loop": {"invariant": "<closed spec expr>", "fuel": "<closed
  ## spec expr>"}`. The expressions may reference the function parameters and
  ## the loop-carried state variables. A function whose canonical carries a
  ## bounded loop REQUIRES the contract (the renderer refuses without it).
  ## A malformed contract fails closed with a named reason.
  result = (true, none(RustLoopContract), "")
  let loopNode = entry{"loop"}
  if loopNode.isNil:
    return
  if loopNode.kind != JObject:
    return (false, none(RustLoopContract),
            "spec sidecar 'loop' contract is not an object (fail-closed)")
  var loopExpr: RustExpr = nil
  for s in canonical.body:
    if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
      loopExpr = s.rvalue.expr
  if loopExpr == nil or loopExpr.kind != rexLoop:
    return (false, none(RustLoopContract),
            "spec sidecar declares a 'loop' contract but the canonical " &
            "carries no bounded loop (fail-closed)")
  var env: seq[SpecTypeEnvEntry] = @[]
  for p in canonical.params:
    env.add((name: p.name, ty: p.ty))
  for i, v in loopExpr.loopVars:
    env.add((name: v, ty: loopExpr.loopVarTys[i]))
  let invNode = loopNode{"invariant"}
  let fuelNode = loopNode{"fuel"}
  if invNode.isNil or invNode.kind != JString or invNode.getStr().len == 0:
    return (false, none(RustLoopContract),
            "spec sidecar 'loop.invariant' is missing or empty (fail-closed)")
  if fuelNode.isNil or fuelNode.kind != JString or fuelNode.getStr().len == 0:
    return (false, none(RustLoopContract),
            "spec sidecar 'loop.fuel' is missing or empty (fail-closed)")
  let admitted = specAdmittedFieldReads(canonical)
  let invParsed = parseClosedSpecPost(invNode.getStr(), env, rustBoolType(),
    admitted)
  if not invParsed.ok:
    return (false, none(RustLoopContract),
            "spec sidecar 'loop.invariant' decode failed (fail-closed): " &
            invParsed.reason)
  if invParsed.sort.kind != rtyBool:
    return (false, none(RustLoopContract),
            "spec sidecar 'loop.invariant' is not a boolean proposition " &
            "(fail-closed)")
  let fuelParsed = parseClosedSpecPost(fuelNode.getStr(), env,
                                       canonical.retType, admitted)
  if not fuelParsed.ok:
    return (false, none(RustLoopContract),
            "spec sidecar 'loop.fuel' decode failed (fail-closed): " &
            fuelParsed.reason)
  if fuelParsed.sort.kind != rtyInt:
    return (false, none(RustLoopContract),
            "spec sidecar 'loop.fuel' is not an integer expression " &
            "(fail-closed)")
  result.ok = true
  result.lc = some(RustLoopContract(invariant: invParsed.expr,
                                    fuel: fuelParsed.expr))
  result.err = ""

proc prepareDeclaredRustCalleeContracts(cfg: RustLaneSweepConfig;
    st: var RustLaneRunState; name: string; canonical: RustCanonical):
    tuple[ok: bool, callees: seq[RustCalleeContract], err: string] {.
    raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## v1.95 (issue #983): for a canonical whose body carries an interprocedural
  ## `rrvCall`, resolve the callee's certified contract from the SAME prepared
  ## LLBC document (the callee named by the structured key must be a declared
  ## target in the scope lock, so its sidecar `post` exists and is the callee's
  ## own declared contract; the callee is extracted with the identical
  ## producer/INV-4 path). `ok = true, callees = @[]` for a call-free canonical.
  ## A missing/undeclared callee or a callee outside the subset is an explicit
  ## fail-closed error naming the callee.
  result = (true, @[], "")
  var callKey = ""
  for s in canonical.body:
    if s.kind == rskAssign and s.rvalue.kind == rrvCall:
      callKey = s.rvalue.callCallee
      break
  if callKey.len == 0:
    return
  var calleeFound = false
  for k in cfg.declared.keys:
    if k == callKey:
      calleeFound = true
      break
  if not calleeFound:
    return (false, @[], "wrapper calls callee '" & callKey &
      "' which is not a declared rust_targets entry (no callee contract " &
      "available — fail-closed)")
  let calleeRes = llbcFunctionToCanonicalIn(cfg.preparedDoc, callKey)
  if not calleeRes.ok:
    return (false, @[], "callee '" & callKey &
      "' is not a certified inner function (fail-closed): " & calleeRes.reason)
  let calleeSpec = specEntryFor(cfg.declared[callKey]{"specRef"}.getStr(),
    callKey, cfg.projectAbs, cfg.repoRoot, cfg.stateRoot)
  if calleeSpec.isErr:
    return (false, @[], "callee '" & callKey & "' contract unresolvable " &
      "(fail-closed): " & calleeSpec.error)
  var calleeEnv: seq[SpecTypeEnvEntry] = @[]
  for p in calleeRes.canonical.params:
    calleeEnv.add((name: p.name, ty: p.ty))
  let calleeAdmitted = specAdmittedFieldReads(calleeRes.canonical)
  let calleePost = parseClosedSpecPost(calleeSpec.get(){"post"}.getStr(),
    calleeEnv, calleeRes.canonical.retType, calleeAdmitted)
  if not calleePost.ok:
    return (false, @[], "callee '" & callKey &
      "' contract post decode failed (fail-closed): " & calleePost.reason)
  result = (true, @[RustCalleeContract(canonical: calleeRes.canonical,
                                       post: calleePost.expr)], "")

proc prepareDeclaredRustCandidate(cfg: RustLaneSweepConfig;
    st: var RustLaneRunState; name: string; outcome: RustSubjectOutcome):
    tuple[ok: bool, parsed: SpecParseResult, modulePath, sourceCode: string,
          loopContract: Option[RustLoopContract],
          callees: seq[RustCalleeContract]] {.
    raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  var specEnv: seq[SpecTypeEnvEntry] = @[]
  for p in outcome.producer.canonical.params:
    specEnv.add((name: p.name, ty: p.ty))
  let specRes = specEntryFor(cfg.declared[name]{"specRef"}.getStr(), name,
                             cfg.projectAbs, cfg.repoRoot, cfg.stateRoot)
  if specRes.isErr:
    st.entries.add(rustLaneDeclaredEntryFor(st, name, "error", specRes.error))
    inc st.errorCount
    return (false, SpecParseResult(), "", "", none(RustLoopContract), @[])
  let postText = specRes.get(){"post"}.getStr()
  let admitted = specAdmittedFieldReads(outcome.producer.canonical)
  let parsed = parseClosedSpecPost(postText, specEnv,
                                   outcome.producer.canonical.retType, admitted)
  if not parsed.ok:
    st.entries.add(rustLaneDeclaredEntryFor(st, name, "error",
      "spec 'post' decode failed (fail-closed): " & parsed.reason))
    inc st.errorCount
    return (false, SpecParseResult(), "", "", none(RustLoopContract), @[])
  let loopCtr = parseSidecarLoopContract(specRes.get(),
                                         outcome.producer.canonical, name)
  if not loopCtr.ok:
    st.entries.add(rustLaneDeclaredEntryFor(st, name, "error", loopCtr.err))
    inc st.errorCount
    return (false, SpecParseResult(), "", "", none(RustLoopContract), @[])
  let calleePrep = prepareDeclaredRustCalleeContracts(cfg, st, name,
                                                      outcome.producer.canonical)
  if not calleePrep.ok:
    st.entries.add(rustLaneDeclaredEntryFor(st, name, "error", calleePrep.err))
    inc st.errorCount
    return (false, SpecParseResult(), "", "", none(RustLoopContract), @[])
  let lockModule = cfg.declared[name]{"module"}.getStr()
  let modulePath = resolveLaneModule(lockModule, cfg.projectAbs, cfg.repoRoot,
                                     cfg.packageDir)
  if modulePath.len == 0:
    st.entries.add(rustLaneDeclaredEntryFor(st, name, "error",
      "subject module not found (fail-closed): declared '" & lockModule & "'"))
    inc st.errorCount
    return (false, SpecParseResult(), "", "", none(RustLoopContract), @[])
  var sourceCode = ""
  try:
    sourceCode = readFile(modulePath)
  except CatchableError as e:
    st.entries.add(rustLaneDeclaredEntryFor(st, name, "error",
      "subject module unreadable (fail-closed): " & modulePath & ": " & e.msg))
    inc st.errorCount
    return (false, SpecParseResult(), "", "", none(RustLoopContract), @[])
  (true, parsed, modulePath, sourceCode, loopCtr.lc, calleePrep.callees)
proc tryReuseBatchRustCertificate(cfg: RustLaneSweepConfig;
    st: RustLaneRunState; name, modulePath: string;
    outcome: RustSubjectOutcome; parsed: SpecParseResult;
    batchIdentity: LaneIdentityMeasurement; targetIrHash: string;
    loopContract: Option[RustLoopContract];
    callees: seq[RustCalleeContract] = @[]):
    tuple[reuse: bool, failClosedReason: string, targetCertPath: string] {.
    raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  # Vault key (#1731): the composite subject key H(irHash || modulePath ||
  # functionName), so two targets sharing one canonical body hash never reuse
  # or overwrite each other's file. A pre-#1731 vault (`<irHash>.json`) is
  # still readable in the dual-read window; the identity checks below refuse a
  # legacy file that belongs to another target.
  let targetModule = cfg.declaredModules.getOrDefault(name, "")
  let compositeKey = certificateVaultKeyForTarget(targetIrHash, modulePath, name)
  let legacyPath = cfg.vaultDir / (targetIrHash & ".json")
  let compositePath = cfg.vaultDir / (compositeKey & ".json")
  result.targetCertPath =
    if fileExists(compositePath): compositePath
    elif fileExists(legacyPath): legacyPath
    else: compositePath
  result.reuse = false
  result.failClosedReason = ""
  if fileExists(result.targetCertPath):
    try:
      let cert = parseJson(readFile(result.targetCertPath))
      if cert{"schemaVersion"}.getStr() != "axiom.certificate.v3":
        result.failClosedReason = "existing certificate has an unrecognized " &
          "schemaVersion (fail-closed): '" &
          cert{"schemaVersion"}.getStr() & "'"
      elif result.targetCertPath == legacyPath and compositeKey != targetIrHash and
          cert.getOrDefault("certificateVaultContract").getStr("").len > 0:
        # The legacy-named file carries a vault-key-contract marker: it is not
        # the canonical address of this target any more (a misnamed projection).
        # Re-prove instead of reusing a file whose address disagrees.
        result.reuse = false
      else:
        let rendered = renderRustObligationLean(
          outcome.producer.canonical, targetIrHash, parsed.expr,
          loopContract, callees)
        if not rendered.ok:
          result.reuse = false
        elif cert{"functionName"}.getStr() != name or
             cert{"modulePath"}.getStr() != modulePath or
             cert{"propositionHash"}.getStr() !=
               sha256Hex(rendered.proposition):
          result.reuse = false
        else:
          var manifestHit = false
          for e in st.vaultManifest.entries:
            if e.irHash == targetIrHash and e.functionName == name and
               e.modulePath == modulePath:
              manifestHit = true
              break
          if not manifestHit:
            result.reuse = false
          else:
            let sidecarPath = batchSidecarPath(
              cfg.workDir, cfg.declaredModules.getOrDefault(name, ""), name)
            if fileExists(sidecarPath):
              try:
                let prior = parseJson(readFile(sidecarPath))
                if prior{"identity"}.isNil or
                   prior{"identity"}.kind != JObject:
                  result.failClosedReason = "existing §6c sidecar has no " &
                    "identity section (fail-closed)"
                elif batchIdentity.gap.len > 0:
                  result.reuse = false
                elif sortedCanonicalJson(prior{"identity"}) ==
                    sortedCanonicalJson(batchIdentity.doc{"identity"}):
                  result.reuse = true
                else:
                  result.reuse = false
              except CatchableError as e:
                result.failClosedReason = "existing §6c sidecar unreadable " &
                  "(fail-closed): " & e.msg
    except CatchableError as e:
      result.failClosedReason = "existing certificate unreadable " &
        "(fail-closed): " & e.msg

proc recordRustLaneIssuance(cfg: RustLaneSweepConfig;
    st: var RustLaneRunState; name, modulePath, sourceCode: string;
    outcome: RustSubjectOutcome; parsed: SpecParseResult;
    loopContract: Option[RustLoopContract] = none(RustLoopContract);
    callees: seq[RustCalleeContract] = @[]) {.
    raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  # issue #1737 zero-footprint guard: never mint a certificate after the
  # subject tree has drifted from the pre-run snapshot. The post-extraction
  # guard already refused any charon/cargo mutation; this pre-issuance guard
  # covers drift during the sweep itself, and the post-sweep rollback in
  # runRustLaneCli removes any certificate written before a drift was seen.
  let footprintNow = captureRustSubjectFootprint(cfg.projectAbs)
  let issuanceDrift = rustFootprintDriftReason(cfg.footprintPre, footprintNow)
  if issuanceDrift.len > 0:
    var entry = rustLaneDeclaredEntryFor(st, name, "error", issuanceDrift)
    entry["blockStage"] = %"zero-footprint"
    st.entries.add(entry)
    inc st.errorCount
    st.log.add("[AXIOM][rust-lane] " & name &
      " → error (stage=zero-footprint): " & issuanceDrift)
    return
  let rec = rustSubjectIssuance(
    cfg.llbcText, name, parsed.expr,
    certDir = cfg.vaultDir,
    modulePath = modulePath,
    sourceCode = sourceCode,
    projectRoot = cfg.repoRoot,
    timeoutMs = 60_000,
    subjectRoot = cfg.projectAbs,
    depInfoPath = cfg.depInfoPath,
    llbcPath = cfg.llbcPath,
    extractionLedger = cfg.extractionLedger,
    extractionLedgerRepo = cfg.ledgerRepo,
    precomputedOutcome = some(outcome),
    precomputedLlbcRoot = cfg.llbcRoot,
    cargoFeatures = some(cfg.features),
    loopContract = loopContract,
    callees = callees)
  if rec.issued:
    # Sync the vault manifest row BEFORE declaring success (#247). Fail-open
    # removed: a certificate whose inventory row cannot be recorded is exactly
    # the CERT_INVENTORY_MISMATCH that `ax cert export` rejects downstream, so
    # it must classify this target as an `error` (run exits non-zero), never as
    # a clean `verified`. The body already exists on disk, so the honesty
    # contract is to surface the gap, not to hide it behind a log warning.
    var manifestSynced = true
    var manifestFailReason = ""
    try:
      let certNode = parseJson(readFile(rec.certPath))
      st.vaultManifest.mergeResult(
        certNode.getOrDefault("functionName").getStr(name),
        certNode.getOrDefault("modulePath").getStr(modulePath),
        rec.irHash,
        certNode.getOrDefault("status").getStr("certLeanVerified"),
        "smLean", vaultKey = certificateVaultKey(certNode))
      st.vaultManifestDirty = true
    except CatchableError as e:
      manifestSynced = false
      manifestFailReason = e.msg
    if manifestSynced:
      var entry = rustLaneDeclaredEntryFor(st, name, "verified", "")
      entry["certPath"] = %rec.certPath
      entry["irHash"] = %rec.irHash
      st.entries.add(entry)
      inc st.verified
      st.log.add("[AXIOM][rust-lane] verified: " & name & " → " & rec.certPath)
    else:
      var entry = rustLaneDeclaredEntryFor(st, name, "error",
        "certificate issued to " & rec.certPath &
        " but vault manifest row could not be recorded (fail-closed, #247): " &
        manifestFailReason)
      if st.selection.kind == rltsBatch and rec.irHash.len > 0:
        entry["irHash"] = %rec.irHash
      st.entries.add(entry)
      inc st.errorCount
      st.log.add("[AXIOM][rust-lane] error: " & name & " → manifest sync failed: " &
              manifestFailReason)
    return
  let (status, reason) = classifyIssuanceBlock(rec)
  var entry = rustLaneDeclaredEntryFor(st, name, status, reason)
  entry["blockStage"] = %rec.blockStage
  if st.selection.kind == rltsBatch and rec.irHash.len > 0:
    entry["irHash"] = %rec.irHash
  if rec.disproofCertPath.len > 0:
    entry["disproofCertPath"] = %rec.disproofCertPath
  if rec.disproofCertProblem.len > 0:
    entry["disproofCertProblem"] = %rec.disproofCertProblem
  st.entries.add(entry)
  if status == "failed":
    inc st.failed
  elif status == "error":
    inc st.errorCount
  else:
    inc st.unknownCount
  st.log.add("[AXIOM][rust-lane] " & name & " → " & status &
          " (stage=" & rec.blockStage & "): " & reason)
  if rec.disproofCertPath.len > 0:
    st.log.add("[AXIOM][rust-lane] DISPROVED certificate persisted: " &
      name & " -> " & rec.disproofCertPath)

proc processRustLaneCandidate(cfg: RustLaneSweepConfig;
    st: var RustLaneRunState; selection: RustLaneTargetSelection; idx: int; name: string) {.
    raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  let candLen = selectionLen(selection)
  let prepared = prepareRustLaneCandidateIdentity(cfg, st, name, candLen)
  let outcome = prepared.outcome
  let batchIdentity = prepared.batchIdentity
  if outcomeOutOfScopeUnknown(outcome):
    if outcome.producer.sigAdmitted and cfg.declared.hasKey(name):
      ## v1.93 (issue #977): the declared target's signature was admitted and
      ## only the body failed closed. Run the closed spec-post decoder against
      ## the admitted signature (a spec-decode attempt); the status stays
      ## `unknown` and the reason carries the exact decode outcome.
      let specRefTxt = cfg.declared[name]{"specRef"}.getStr()
      let specRes = if specRefTxt.len > 0:
                      specEntryFor(specRefTxt, name, cfg.projectAbs, cfg.repoRoot,
                                   cfg.stateRoot)
                    else:
                      Result[JsonNode, string](ok: false,
                        err: "scope-lock entry has an empty specRef")
      if specRes.isOk:
        let stageReason = signatureStageReason(outcome.agreement.reason,
          specRes.get(){"post"}.getStr(), outcome.producer.sigParams,
          outcome.producer.sigRetType)
        let stageEntry = rustLaneDeclaredEntryFor(st, name, "unknown",
          stageReason)
        st.entries.add(stageEntry)
      else:
        st.entries.add(rustLaneDeclaredEntryFor(st, name, "unknown",
          "out-of-subset grammar (fail-closed): " & outcome.agreement.reason))
    else:
      st.entries.add(rustLaneDeclaredEntryFor(st, name, "unknown",
        "out-of-subset grammar (fail-closed): " & outcome.agreement.reason))
    inc st.unknownCount
    logRustLaneProgress(st, idx, candLen, name)
    return
  if outcome.agreement.verdict != eaAgree:
    let stage = if outcome.producer.ok: "extraction" else: "producer"
    let reasonTxt = stage & ": " & outcome.agreement.reason
    st.entries.add(rustLaneDeclaredEntryFor(st, name, "unknown", reasonTxt))
    if st.selection.kind == rltsSingle:
      st.laneClaim.rejection = outcome.rejection
      st.laneClaim.leafReason = reasonTxt
    inc st.unknownCount
    logRustLaneProgress(st, idx, candLen, name)
    return
  if not cfg.declared.hasKey(name):
    handleUndeclaredRustCandidate(cfg, st, name, outcome, idx, candLen)
    return
  let declPrep = prepareDeclaredRustCandidate(cfg, st, name, outcome)
  if not declPrep.ok:
    return
  if st.selection.kind == rltsBatch:
    let targetIrHash = outcome.agreement.nimDigest
    let reuseRes = tryReuseBatchRustCertificate(cfg, st, name,
      declPrep.modulePath, outcome, declPrep.parsed, batchIdentity,
      targetIrHash, declPrep.loopContract, declPrep.callees)
    if reuseRes.failClosedReason.len > 0:
      st.entries.add(rustLaneDeclaredEntryFor(st, name, "error",
        reuseRes.failClosedReason))
      inc st.errorCount
      return
    if reuseRes.reuse:
      var entry = rustLaneDeclaredEntryFor(st, name, "verified", "")
      entry["certPath"] = %reuseRes.targetCertPath
      entry["irHash"] = %targetIrHash
      entry["reused"] = %true
      st.entries.add(entry)
      inc st.verified
      st.log.add("[AXIOM][rust-lane] reused: " & name & " → " &
        reuseRes.targetCertPath)
      return
  recordRustLaneIssuance(cfg, st, name, declPrep.modulePath,
    declPrep.sourceCode, outcome, declPrep.parsed, declPrep.loopContract,
    declPrep.callees)
proc runRustLaneSweep(cfg: RustLaneSweepConfig; st: var RustLaneRunState;
    selection: RustLaneTargetSelection) {.
    raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  st.entries = newJArray()
  st.vaultManifest = loadManifest(cfg.manifestPath)
  st.vaultManifestDirty = false
  for idx, name in selectionCandidates(selection):
    processRustLaneCandidate(cfg, st, selection, idx, name)
  if st.vaultManifestDirty:
    st.vaultManifest.atomicWriteManifest(cfg.manifestPath)
func applyRustLaneReportSummary(st: var RustLaneRunState;
    candidatesLen: int; rawDeclCount: Option[int];
    declCoverage: LlbcFunDeclCoverage) {.raises: [].} =
  # ⑦ The report + the pinned exit projection.
  let total = candidatesLen
  let ratio = toFloat(getKernelRatioOr(initKernelRatio(st.verified, total), defaultKernelRatio()))
  st.report["targets"] = st.entries
  var summary = %*{
    "verified": %st.verified,
    "failedCount": %st.failed,
    "timeoutCount": %0,
    "verifiedRatio": %ratio,
    "statusCounts": %*{
      "verified": %st.verified, "failed": %st.failed,
      "unknown": %st.unknownCount, "error": %st.errorCount
    }
  }
  if st.errorCount > 0:
    summary["blockingFailure"] = %true
  st.report["summary"] = summary
  # Coverage honesty. Each key names exactly one stage and none is a synonym
  # for another:
  #   `total`          — every fun_decl in the document (measured raw count).
  #     `declNames.len` is NOT this number: `llbcFunDeclNamePaths` skips
  #     unresolvable declarations by construction (unadmitted trait impl
  #     shapes, scalar/primitive owners, non-Ident name elements), so its
  #     length is
  #     the ADDRESSABLE count. Reporting it as the discovery count would make
  #     the two keys identical by arithmetic and the distinction vacuous.
  #   `addressable`    — the selected candidate set (`--target` filtered; in
  #     §10.8 batch mode the declared manifest size, in declaration order).
  #   `guardAttempted` — candidates that reached the undeclared guard lane.
  #     Deliberately not called `attempted`: declared targets stop at the
  #     provenance/issuance stage, so they are never guard attempts and a
  #     bare `attempted` would under-count the funnel's second stage while
  #     `verified` could exceed it.
  #   `enumerated`     — whether `total` was measurable at all. It is derived
  #     from the document, never asserted: an LLBC with no `translated` /
  #     `fun_decls` reports `false` and omits `total`.
  var coverage = %*{
    "enumerated": %rawDeclCount.isSome,
    "addressable": %total,
    "guardAttempted": %st.attemptedCount,
    "verified": %st.verified,
    "failed": %st.failed,
    "unknown": %st.unknownCount,
    "error": %st.errorCount
  }
  if rawDeclCount.isSome:
    coverage["total"] = %rawDeclCount.get
  st.report["coverage"] = coverage
  st.log.add("[AXIOM][rust-lane] coverage: total=" &
          (if rawDeclCount.isSome: $rawDeclCount.get else: "unmeasurable") &
          " addressable=" & $total & " guardAttempted=" & $st.attemptedCount &
          " verified=" & $st.verified & " unknown=" & $st.unknownCount &
          " error=" & $st.errorCount)
  # (issue #219) The ENUMERATION's own ledger, next to the run-coverage line:
  # of the document's fun_decls, how many carry a resolvable structured name
  # (`named`) and WHICH closed-label filter dropped each of the rest. Emitted
  # only when the walk actually ran (`measured`) — an LLBC with no `fun_decls`
  # array has nothing to account for, and the coverage line above already says
  # `total=unmeasurable`. Log-only: the addressability limit is documented
  # intentional scope (docs/spec/rust_certified_subset.md §1) and no report
  # field is added for it.
  if declCoverage.measured:
    st.log.add(rustLaneCoverageLine(declCoverage))
  st.log.add("[AXIOM][rust-lane] done: verified=" & $st.verified & "/" & $total &
          " failed=" & $st.failed & " unknown=" & $st.unknownCount & " error=" & $st.errorCount)

type RustLaneWorkspaceBinding = object
  subjectRoot: string
  packageName: string
  packageDir: string
  memberRel: string
  isWorkspace: bool

func resolveRustLaneWorkspace(wsInfo: RustWorkspaceInfo; projectAbs: string;
    lockData: JsonNode; target: string):
    Result[RustLaneWorkspaceBinding, CliError] {.raises: [].} =
  ## issue #1731: select the ONE workspace package for the extraction from the
  ## declared rust_targets (module prefix / symbol crate prefix; a single
  ## --target disambiguates a multi-package lock). Fail-closed on any
  ## unresolvable or multi-package selection.
  var mods: seq[string] = @[]
  var syms: seq[string] = @[]
  for entry in lockData{"rust_targets"}.elems:
    mods.add(entry{"module"}.getStr())
    syms.add(entry{"symbol"}.getStr())
  let sel = selectRustWorkspacePackage(wsInfo, projectAbs, mods, syms, target)
  if not sel.ok:
    return err(CliError(kind: CliOutcome.INVALID_INPUT, msg:
      "[AXIOM] rust lane workspace package selection failed (fail-closed): " &
      sel.reason))
  let subjectRoot = if sel.isWorkspace: sel.workspaceRoot else: projectAbs
  let packageDir = if sel.isWorkspace and sel.packageDir.len > 0:
                     sel.packageDir
                   else: subjectRoot
  ok(RustLaneWorkspaceBinding(subjectRoot: subjectRoot,
    packageName: sel.packageName, packageDir: packageDir,
    memberRel: sel.memberRel, isWorkspace: sel.isWorkspace))

type RustLaneWorkspacePrep = object
  lockData: JsonNode
  declared: Table[string, JsonNode]
  declaredModules: Table[string, string]
  subjectRoot: string
  packageDir: string
  packageName: string
  memberRel: string
  isWorkspace: bool

proc prepareRustLaneWorkspaceRun(projectAbs, stateRoot, repoRoot, target: string;
    bindSubjectCommit: bool; log: var seq[string]):
    Result[RustLaneWorkspacePrep, CliError] {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## issue #1731: workspace-aware subject preparation. A clean workspace root
  ## (or a member directory) resolves through `cargo metadata --no-deps`; a
  ## non-workspace subject keeps the legacy single-crate path (no cargo probe,
  ## no package flag). The effective subject root is the workspace root: LLBC
  ## local paths, dep-info paths, the Cargo.lock/Cargo.toml identity and the
  ## source fingerprint all bind against it. Also loads the scope lock (signature
  ## binding over repo + workspace + subject roots), binds the external-subject
  ## commit and selects the ONE workspace package for the extraction.
  let wsInfo = discoverRustWorkspace(projectAbs)
  if not wsInfo.ok:
    return err(CliError(kind: CliOutcome.INVALID_INPUT, msg:
      "[AXIOM] rust lane workspace subject resolution failed (fail-closed): " &
      wsInfo.reason))
  let wsSubjectRoot = if wsInfo.isWorkspace: wsInfo.workspaceRoot else: projectAbs
  let lockRes = loadScopeLock(stateRoot, [repoRoot, wsSubjectRoot, projectAbs])
  if lockRes.isErr:
    return err(lockRes.error)
  let lockData = lockRes.get()
  if bindSubjectCommit:
    let commitBinding = verifyRustTargetCommitBinding(wsSubjectRoot, lockData)
    if commitBinding.checked and not commitBinding.ok:
      return err(CliError(kind: CliOutcome.INVALID_INPUT, msg:
        "[AXIOM] rust lane refuses an external subject scope lock whose " &
        "rust_targets[].commit does not bind to the measured subject " &
        "(fail-closed): " & commitBinding.reason))
    if commitBinding.checked:
      log.add("[AXIOM][rust-lane] scope lock commit binding: targets=" &
        $lockData{"rust_targets"}.len & " relations=" & commitBinding.relation)
  var declared = initTable[string, JsonNode]()
  var declaredModules = initTable[string, string]()
  for entry in lockData{"rust_targets"}.elems:
    declared[entry{"symbol"}.getStr()] = entry
    declaredModules[entry{"symbol"}.getStr()] = entry{"module"}.getStr()
  let wsBindRes = resolveRustLaneWorkspace(wsInfo, projectAbs, lockData, target)
  if wsBindRes.isErr:
    return err(wsBindRes.error)
  let wsBind = wsBindRes.get()
  if wsBind.isWorkspace:
    log.add("[AXIOM][rust-lane] workspace subject: root=" & wsBind.subjectRoot &
      " package=" & wsBind.packageName & " member=" &
      (if wsBind.memberRel.len > 0: wsBind.memberRel else: ".") &
      " extraction=-p " & wsBind.packageName & " --lib")
  ok(RustLaneWorkspacePrep(lockData: lockData, declared: declared,
    declaredModules: declaredModules, subjectRoot: wsBind.subjectRoot,
    packageDir: wsBind.packageDir, packageName: wsBind.packageName,
    memberRel: wsBind.memberRel, isWorkspace: wsBind.isWorkspace))

proc snapshotRustVaultFiles(vaultDir: string):
    tuple[ok: bool, files: seq[tuple[rel: string, bytes: string]]] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## Capture the vault's pre-sweep file bytes so a post-sweep zero-footprint
  ## violation can roll back every certificate/manifest write made during the
  ## sweep (issue #1737: no certificate on subject change).
  result.ok = true
  result.files = @[]
  if vaultDir.len == 0 or not dirExists(vaultDir):
    return
  try:
    for rel in walkDirRec(vaultDir, relative = true):
      let abs = vaultDir / rel
      if not fileExists(abs):
        continue
      try:
        result.files.add((rel, readFile(abs)))
      except CatchableError:
        result.ok = false
        return
  except CatchableError:
    result.ok = false

proc restoreRustVaultFiles(vaultDir: string;
    snap: seq[tuple[rel: string, bytes: string]]) {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## Best-effort rollback to the captured snapshot: remove files created during
  ## the sweep and restore overwritten bytes (including manifest.json).
  if vaultDir.len == 0 or not dirExists(vaultDir):
    return
  var before = initTable[string, string]()
  for e in snap:
    before[e.rel] = e.bytes
  try:
    var current: seq[string] = @[]
    for rel in walkDirRec(vaultDir, relative = true):
      let abs = vaultDir / rel
      if fileExists(abs):
        current.add(rel)
    for rel in current:
      if not before.hasKey(rel):
        try:
          removeFile(vaultDir / rel)
        except CatchableError: # axiom:best-effort(vault rollback cleanup; drift refusal is the authority, rollback is defense-in-depth)
          discard
    for e in snap:
      let abs = vaultDir / e.rel
      var same = false
      if fileExists(abs):
        try:
          same = readFile(abs) == e.bytes
        except CatchableError:
          same = false
      if not same:
        try:
          createDir(parentDir(abs))
          writeFile(abs, e.bytes)
        except CatchableError: # axiom:best-effort(vault rollback restore; drift refusal is the authority, rollback is defense-in-depth)
          discard
  except CatchableError: # axiom:best-effort(vault rollback sweep; drift refusal is the authority, rollback is defense-in-depth)
    discard


func rustLaneFootprintRefusal(reason: string): CliError {.raises: [].} =
  ## Named fail-closed refusal for the issue #1737 zero-footprint guard.
  CliError(kind: CliOutcome.INVALID_INPUT, msg:
    "[AXIOM] rust lane zero-footprint guard (fail-closed): " & reason)

proc captureRustLanePreFootprint(subjectRoot: string):
    tuple[ok: bool, fp: RustSubjectFootprint, reason: string] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  let fp = captureRustSubjectFootprint(subjectRoot)
  (fp.ok, fp, fp.reason)

proc rustLanePostFootprintDrift(subjectRoot: string;
    pre: RustSubjectFootprint): string {.raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## Re-measure the subject footprint and return the named drift reason
  ## ("" iff unchanged).
  let post = captureRustSubjectFootprint(subjectRoot)
  rustFootprintDriftReason(pre, post)

func resolveRustLaneSelection(request: Option[string]; batchSymbols: seq[string];
    stateRoot: string): Result[RustLaneTargetSelection, CliError] {.raises: [].} =
  if request.isNone:
    let batchSel = batchTargetSelection(batchSymbols)
    if batchSel.isNone:
      return err(CliError(kind: CliOutcome.INVALID_INPUT, msg:
        rustLaneTargetRefusalMessage(RustLaneTargetError(kind: rlteEmptyBatch),
          stateRoot / "data" / "verification_scope.lock")))
    return ok(batchSel.get())
  let singleSel = singleTargetSelection(request.get())
  if singleSel.isNone:
    return err(CliError(kind: CliOutcome.INVALID_INPUT, msg:
      rustLaneTargetRefusalMessage(RustLaneTargetError(
        kind: rlteEmptyTarget, target: request.get()))))
  ok(singleSel.get())

proc buildRustLaneSweepConfig(subjectRoot, packageDir, stateRoot, repoRoot,
    vaultDir, workDir: string; features: seq[string];
    declared: Table[string, JsonNode]; declaredModules: Table[string, string];
    llbcText: string; llbcRoot: JsonNode; depInfoPath, llbcPath: string;
    extractionLedger: Option[LedgerTransport]; ledgerRepo,
    charonVersionLine: string; footprintPre: RustSubjectFootprint):
    RustLaneSweepConfig {.raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## Assemble the sweep configuration (extracted from runRustLaneCli to keep
  ## its effective SLOC under the SOLID soc-surface-area ratchet).
  result.projectAbs = subjectRoot
  result.packageDir = packageDir
  result.stateRoot = stateRoot
  result.repoRoot = repoRoot
  result.vaultDir = vaultDir
  result.workDir = workDir
  result.features = features
  result.declared = declared
  result.declaredModules = declaredModules
  result.llbcText = llbcText
  result.llbcRoot = llbcRoot
  result.preparedDoc = prepareLlbcDocument(llbcRoot)
  result.precomputedContract = rustSubjectInputContract(llbcRoot, subjectRoot,
    depInfoPath)
  result.depInfoPath = depInfoPath
  result.llbcPath = llbcPath
  result.extractionLedger = extractionLedger
  result.ledgerRepo = ledgerRepo
  result.manifestPath = vaultDir / "manifest.json"
  result.charonVersionLine = charonVersionLine
  result.footprintPre = footprintPre

proc runRustLaneCli*(projectAbs: string; stateRoot: string; target: string;
    bindSubjectCommit: bool = false):
    Result[RustLaneCliReport, CliError] {.
    raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## THE lane. See the module docstring for the staged contract.
  ## `bindSubjectCommit` is the external-subject path (execution-bound subject
  ## binding): every rust_targets[].commit must bind to the measured subject
  ## HEAD (exact or ancestor) before any extraction side effect. The
  ## repo-fixture path keeps the historical fixture commits (default false).
  var st: RustLaneRunState
  let repoRoot = resolveRepoRoot()
  let prepRes = prepareRustLaneWorkspaceRun(projectAbs, stateRoot, repoRoot,
                                            target, bindSubjectCommit, st.log)
  if prepRes.isErr:
    return err(prepRes.error)
  let prep = prepRes.get()
  let lockData = prep.lockData
  let declared = prep.declared
  let declaredModules = prep.declaredModules
  let subjectRoot = prep.subjectRoot
  let packageDir = prep.packageDir
  let wsPackageName = prep.packageName
  let wsIsWorkspace = prep.isWorkspace

  let request = if target.len > 0: some(target) else: none(string)
  st.declaredModules = declaredModules
  let batchSymbols = declaredSymbolList(lockData)
  # The request mode is fixed before extraction (early extraction-failure rows
  # and the section 6c sidecar branch read st.selection.kind). The batch branch
  # is the ONLY path that may bind the declared manifest, and an empty manifest
  # is not representable as a batch selection (fail-closed before any side
  # effect — Suite 10 ordering).
  let selectionRes = resolveRustLaneSelection(request, batchSymbols, stateRoot)
  if selectionRes.isErr:
    return err(selectionRes.error)
  st.selection = selectionRes.get()

  # issue #1737 zero-footprint guard: capture the effective subject root
  # footprint (Cargo.lock/Cargo.toml digests + full tree status) BEFORE the
  # preflight cargo probe / extraction / sweep. Re-measured after preflight,
  # after extraction and after the sweep; any drift fails closed with a named
  # reason and no report/certificate. Pre-existing tree noise sits on both
  # sides of the relative comparison.
  var footprintPre: RustSubjectFootprint
  var haveFootprintPre = false
  if dirExists(subjectRoot):
    let preCap = captureRustLanePreFootprint(subjectRoot)
    if not preCap.ok:
      return err(rustLaneFootprintRefusal(
        "subject footprint unmeasurable before the run: " & preCap.reason))
    footprintPre = preCap.fp
    haveFootprintPre = true

  let charonExe = getEnv("AXIOM_CHARON_BIN", "charon")
  let preflight = rustLanePreflight(lockData, subjectRoot, repoRoot, charonExe,
                                    st.log, packageDir)
  if preflight.isErr:
    return err(preflight.error)
  if not haveFootprintPre:
    let preCap = captureRustLanePreFootprint(subjectRoot)
    if not preCap.ok:
      return err(rustLaneFootprintRefusal(
        "subject footprint unmeasurable before the run: " & preCap.reason))
    footprintPre = preCap.fp
  let preflightDrift = rustLanePostFootprintDrift(subjectRoot, footprintPre)
  if preflightDrift.len > 0:
    return err(rustLaneFootprintRefusal(preflightDrift))

  var vaultDir = ""
  try:
    vaultDir = laneVaultDir()
  except CatchableError as e:
    return err(CliError(kind: CliOutcome.INVALID_INPUT, msg:
      "[AXIOM] rust lane cannot resolve the certificate vault (fail-closed): " & e.msg))
  let features = validateRustScopeSection(lockData).cargoFeatures
  let rustScope = validateRustScopeSection(lockData)
  let stateNamespace = stateRoot / ".axiom" / "rust-lane"
  let binding = bindRustFeatureRoots(stateNamespace, vaultDir, features)
  if binding.isErr:
    return err(CliError(kind: CliOutcome.INVALID_INPUT, msg:
      "[AXIOM] Rust feature scope: " & binding.error & RustFeatureScopeRecovery))

  let workDir = stateNamespace / sha256Hex(subjectRoot)[0 ..< 16]
  let run = runPinnedCharonCargo(subjectRoot, workDir, charonExe, features,
                                 rustScope.monomorphize,
                                 package = wsPackageName,
                                 libTarget = wsIsWorkspace)
  st.log.add("[AXIOM][rust-lane] charon pinned='" & pinnedCharonIdentity() &
          "' measured='" & run.versionLine & "' ok=" & $run.ok)
  let extractDrift = rustLanePostFootprintDrift(subjectRoot, footprintPre)
  if extractDrift.len > 0:
    return err(rustLaneFootprintRefusal(extractDrift))

  st.report = %*{
    "schemaVersion": %axiomReportSchemaVersion,
    "subjectLane": %"rust",
    "charon": %*{
      "pinned": %pinnedCharonIdentity(),
      "measured": %run.versionLine,
      "ok": %run.ok,
      "reason": %run.reason
    }
  }
  st.laneClaim = LaneClaimIdentity(
    gapReason: "run ended before single-target claim measurement")

  if not run.ok:
    emitRustLaneExtractionFailure(st, lockData, run)
    return ok(finishRustLaneRun(st, subjectRoot, stateRoot, repoRoot, workDir, run))

  var llbcText = ""
  var llbcRoot: JsonNode = nil
  try:
    llbcText = readFile(run.llbcPath)
    llbcRoot = parseJson(llbcText)
  except CatchableError as e:
    emitRustLaneUnreadableLlbc(st, lockData, e.msg)
    return ok(finishRustLaneRun(st, subjectRoot, stateRoot, repoRoot, workDir, run))
  let declCoverage = llbcFunDeclCoverage(llbcRoot)
  let declNames = declCoverage.names
  let rawDeclCount = llbcRawFunDeclCount(llbcRoot)
  let llbcPath = run.llbcPath
  let crateName = llbcRoot{"translated"}{"crate_name"}.getStr()
  let depInfoPath = findDepInfo(workDir, crateName)
  st.log.add("[AXIOM][rust-lane] dep-info " &
          (if depInfoPath.len > 0: depInfoPath
           else: "absent (legacy exact-set contract mode)"))

  let selRes = resolveRustLaneTargets(request, batchSymbols, declNames)
  if selRes.isErr:
    let targetErr = selRes.error
    var msg = rustLaneTargetRefusalMessage(targetErr)
    if targetErr.kind == rlteNotFound:
      msg.add(rustLaneWorkspaceSubjectHint(subjectRoot))
    return err(CliError(kind: CliOutcome.INVALID_INPUT, msg: msg))
  let resolved = selRes.get()
  st.selection = resolved
  st.laneClaim = measureSingleRustLaneClaim(resolved, declared,
    subjectRoot, repoRoot, stateRoot, features, packageDir)

  let localLedgerDir = resolveEvidenceCasLocalDir()
  var extractionLedger = none(LedgerTransport)
  var ledgerMode = "absent — provenance will fail closed"
  if localLedgerDir.len > 0:
    extractionLedger = some(localGitLedgerTransport(localLedgerDir, EvidenceCasRefName))
    ledgerMode = "armed (local-git '" & localLedgerDir & "')"
  let ledgerRepo = laneLedgerRepo()
  st.log.add("[AXIOM][rust-lane] ledger transport " & ledgerMode &
          "; repo=" & ledgerRepo)

  let cfg = buildRustLaneSweepConfig(subjectRoot, packageDir, stateRoot,
    repoRoot, vaultDir, workDir, features, declared, declaredModules, llbcText,
    llbcRoot, depInfoPath, llbcPath, extractionLedger, ledgerRepo,
    run.versionLine, footprintPre)
  let vaultSnap = snapshotRustVaultFiles(vaultDir)
  if not vaultSnap.ok:
    return err(CliError(kind: CliOutcome.INVALID_INPUT, msg:
      "[AXIOM] rust lane zero-footprint guard (fail-closed): certificate " &
      "vault snapshot unmeasurable before the sweep"))
  runRustLaneSweep(cfg, st, resolved)
  applyRustLaneReportSummary(st, selectionLen(resolved), rawDeclCount, declCoverage)
  let runDrift = rustLanePostFootprintDrift(subjectRoot, footprintPre)
  if runDrift.len > 0:
    restoreRustVaultFiles(vaultDir, vaultSnap.files)
    return err(rustLaneFootprintRefusal(runDrift))
  st.log.add("[AXIOM][rust-lane] zero-footprint: subject tree unchanged " &
    "pre/post (Cargo.lock/Cargo.toml digests + tree status)")
  return ok(finishRustLaneRun(st, subjectRoot, stateRoot, repoRoot, workDir, run))

{.pop.}
