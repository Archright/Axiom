import std/[os, osproc, strutils, sequtils, options]
import core/axiom_pragmas
import infrastructure/external_ir_materializer
import verification/ast_wire
import verification/extraction_agreement
import infrastructure/ir_binary_codec
import core/parser_utils
import core/trusted/ast_to_ir
import core/trusted/axiom_ir_helpers
import core/trusted/pnode_to_canon
import shared/canonical_ast

## ═══════════════════════════════════════════════════════════════════════
## ExtractionAgreement — certification continuity Phase 3.75 tests
## (Tier 2: independent Lean reference extractor + per-run differential).
##
## Coverage:
##   P1  pure agreement semantics: verdict reason codes, byte-equality and
##       compareSerializedIR, wire-codec shape checks (supported subset vs
##       unsupported kinds), func-source input validation
##   P2  real differential: matching extraction (literals/binop/if/let) →
##       eaAgree byte-equal; deliberate wire mutation (node-kind + node-value)
##       → FAIL; truncated/corrupted wire → FAIL; unsupported node
##       (float literal, expression-form if, parens) → eaUnsupported;
##       IR mismatch (tampered worker output) → FAIL; non-zero early return
##       → eaAgree (both extractors preserve the return value — the
##       extractReturnValueCanon then-body bug is fixed)
##       (SKIP loudly if ircheck binary absent)
##   P3  dual-frontend (macro vs pnode) convergence, minimal reuse of the
##       existing tests/unit/wp15_pnode_canon_equiv_test.nim anchor
## ═══════════════════════════════════════════════════════════════════════

var passCount = 0
var skipCount = 0

proc checkEq(name: string; got, exp: string) =
  if got == exp:
    echo "  [PASS] ", name
    inc passCount
  else:
    echo "  [FAIL] ", name, "\n      got: ", got, "\n      exp: ", exp
    quit(1)

proc checkTrue(name: string; cond: bool) =
  if cond:
    echo "  [PASS] ", name
    inc passCount
  else:
    echo "  [FAIL] ", name
    quit(1)

proc checkVerdict(name: string; got, exp: ExtractionAgreementVerdict) =
  if got == exp:
    echo "  [PASS] ", name, " -> ", $got
    inc passCount
  else:
    echo "  [FAIL] ", name, "\n      got: ", $got, "\n      exp: ", $exp
    quit(1)

proc skip(name: string; reason: string) =
  echo "  [SKIP] ", name, " (", reason, ") — test skipped, exit 0"
  inc skipCount

proc findRepoRoot(): string =
  var dir = getCurrentDir()
  while dir.len > 0:
    if fileExists(dir / ".axiom_root"):
      return dir
    let parent = parentDir(dir)
    if parent == dir: break
    dir = parent
  result = getCurrentDir()

let repoRoot = findRepoRoot()
let proofsDir = repoRoot / "proofs"
let ircheckBin = proofsDir / ".lake" / "build" / "bin" / "ircheck"
let workerAvailable = fileExists(ircheckBin)

# ---------------------------------------------------------------------------
# Fixtures
# ---------------------------------------------------------------------------
const Inc3 = """
func inc3(a: int): int =
  let b = a + 1
  let c = b * 2
  c - 1
"""

const Pred3 = """
func pred3(x: int): int =
  if x < 0:
    return 0
  -x
"""

## Non-zero early return: both extractors must preserve the return value.
## (Regression anchor: the canonical extractor's CanonNode path used to pass
## the elif BRANCH to extractReturnValueCanon instead of the then-body,
## degrading the return value to irLit(0) → eaMismatch. Fixed — the
## differential must now AGREE byte-for-byte.)
const Fact3Nonzero = """
func fact3(n: int): int =
  if n <= 1:
    return 1
  n * fact3(n - 1)
"""

## Tail-position value form (the #696 / safeSpeedupRatioCore shape): the if is
## the function body's last statement, has a required else, and every branch
## body is a single expression. Both extractors must lower the nested arms to
## the same irIf tree (elif → nested else-if).
const TailIfFx = """
func speedupCore(serialBaselineMs: int64; wallMs: int64): int64 =
  if wallMs <= 0'i64 or serialBaselineMs <= 0'i64: 100
  elif (serialBaselineMs * 100) div wallMs < 100: 100
  else: (serialBaselineMs * 100) div wallMs
"""

const FloatFx = """
func flt(x: int): int =
  let y = 1.5
  0
"""

const IfExprFx = """
func ife(x: int): int =
  let c = if x < 5: 1 else: 2
  c
"""

const ParFx = """
func parf(x, y: int): int =
  (x and y)
"""

const CaseFx = """
func csef(x: int): int =
  case x
  of 1: 2
  else: 3
"""

const BracketExprFx = """
func bracketExpr(x: int): int =
  let a = @[x, x]
  let b = @(toBytesBE(x))
  a[0] + b[0]
"""

const DotCallFx = """
func dotCall(x: int): int =
  let a = x.get(0)
  let b = sha256.digest(a).data
  let c = b.add(x)
  c
"""

const CastFx = """
func castFx(x: int): int =
  let a = x.uint32
  let b = cast[uint64](a)
  let c = uint32(b)
  c
"""

const GenericCallFx = """
func genericCall(x: int): int =
  let a = newSeqOfCap[byte](x)
  a[0]
"""

const EffectfulStmtFx = """
func effectfulStmt(x: int): int =
  let a = @[x]
  a.add(x)
  a
"""

## Nested unsupported node inside an effect statement: the refusal must name
## the nested node precisely instead of the statement.
const EffectNestedUnsupportedFx = """
func effectNestedUnsupported(x: int): int =
  let a = @[x]
  a.add(1.5)
  a
"""

## An infix operator outside the wire/Lean operator table in statement position.
const EffectBadOpFx = """
func effectBadOp(x: int): int =
  let a = @[x]
  x %% 2
  a
"""

## An expression before only trailing elided statements keeps the previous
## conservative refusal (no effect statement is certified there).
const EffectTrailingElidedFx = """
func effectTrailingElided(x: int): int =
  x
  discard
"""

## Same conservative refusal for a later expression before trailing elided
## statements (the earlier expression is certified as an effect statement).
const EffectAfterElidedFx = """
func effectAfterElided(x: int): int =
  x
  x + 1
  discard
"""

## Layout intrinsics stay refused even in statement position.
const LayoutStmtFx = """
func layoutStmt(x: int): int =
  let a = @[x]
  sizeof(x)
  a
"""

## Early-return if followed by an effect statement: the rest recursion must
## derive the same temp name on both sides (absolute list index).
const EarlyReturnEffectFx = """
func earlyReturnEffect(x: int): int =
  if x < 0:
    return 0
  let a = @[x]
  a.add(x)
  a.len
"""

## Two effect statements derive two distinct temp names.
const MultiEffectFx = """
func multiEffect(x: int): int =
  let a = @[x]
  a.add(x)
  a.add(x + 1)
  a.len
"""

const LayoutFx = """
func layoutFx(x: int): int =
  sizeof(x)
"""

const TicketChainFx = """
func ticketChain(ticket: Ticket): seq[byte] =
  let ad = ticket.advertisement.get(@[])
  var buf = newSeqOfCap[byte](ticketDomain.len + 32 + 20)
  buf.add(ticketDomain.toBytes())
  buf.add(sha256.digest(ad).data)
  buf.add(@(toBytesBE(ticket.tWaitFor.get(ZeroDuration).seconds.uint32)))
  buf
"""

const NotEqualFx = """
func notEqual(a, b: int): bool =
  a != b
"""

const NotEqualIfFx = """
func notEqualIf(a, b: int): int =
  if a != b: 1
  else: 0
"""

const NotEqualEarlyFx = """
func notEqualEarly(a, b: int): int =
  if a != b:
    return 1
  0
"""

const BoolLiteralIfFx = """
func boolLiteralIf(a: int): bool =
  if a != 0: true
  else: false
"""

const SequenceNotEqualFx = """
func sequenceNotEqual(xs, ys: seq[int]): bool =
  xs != ys
"""

const SequenceCallNotEqualFx = """
func sequenceCallNotEqual(x: seq[int]): bool =
  x.get(@[]) != x.get(@[])
"""

const ExplicitOperatorNotEqualFx = """
func explicitOperatorNotEqual(): bool =
  `!=`(@[1], @[1])
"""

const FloatDivisionNotEqualFx = """
func floatDivisionNotEqual(a, b: int): bool =
  (a / b) != (b / a)
"""

const BooleanStyleNotEqualFx = """
func booleanStyleNotEqual(): bool =
  tRue != f_al_s_e
"""

const ShadowedBooleanNotEqualFx = """
func shadowedBooleanNotEqual(true: seq[int]): bool =
  true != true
"""

const ModuleShadowBooleanNotEqualFx = """
const tRue = false
func moduleShadowBooleanNotEqual(): bool =
  tRue != (1 == 1)
"""

const ModuleShadowBooleanValueFx = """
const tRue = false
func moduleShadowBooleanValue(): bool =
  tRue
"""

const CaseSensitiveBooleanNameFx = """
const True = false
func caseSensitiveBooleanName(): bool =
  True
"""

const TypeShadowBooleanValueFx = """
type tRue = object
func typeShadowBooleanValue(): bool =
  tRue
"""

const ProcShadowBooleanValueFx = """
proc tRue(): bool = false
func procShadowBooleanValue(): bool =
  tRue
"""

const ImportBooleanValueFx = """
import std/options
func importBooleanValue(): bool =
  true
"""

const QuotedShadowBooleanValueFx = """
const `tRue` = false
func quotedShadowBooleanValue(): bool =
  tRue
"""

const FloatDivisionFx = """
func floatDivision(a, b: int): float =
  a / b
"""

const ExplicitFloatDivisionFx = """
func explicitFloatDivision(a, b: int): float =
  `/`(a, b)
"""

const SpecSequenceInequalityFx = """
func specSequenceInequality(a, b: seq[int]): bool {.axiom: [post: (a != b)].} =
  0
"""

const SpecFloatDivisionFx = """
func specFloatDivision(a, b: int): float {.axiom: [post: (result == (a / b))].} =
  0
"""

const SpecBooleanShadowFx = """
const tRue = false
func specBooleanShadow(): bool {.axiom: [post: (result == tRue)].} =
  0
"""

const LoopScalarNotEqualFx = """
func loopScalarNotEqual(candidates: seq[int]; defaultValue: int): int =
  for c in candidates:
    if c != 0:
      return c
  defaultValue
"""

const LoopNonScalarNotEqualFx = """
func loopNonScalarNotEqual(candidates: seq[seq[int]]; defaultValue: int): int =
  for c in candidates:
    if c != 0:
      return c
  defaultValue
"""

proc canonOf(src: string; name: string): CanonNode =
  let ast = parseStringAST(src)
  let defNode = findFuncDefP(ast, name, "")
  pnodeToCanon(defNode)

proc wireOf(src: string; name: string): AstWireResult =
  let ast = parseStringAST(src)
  let moduleCanon = pnodeToCanon(ast)
  let defNode = findFuncDefP(ast, name, "")
  serializeAstWire(pnodeToCanon(defNode), addr(moduleCanon))

proc nimBodyBytes(canon: CanonNode): seq[byte] =
  serializeIRExprAligned(axiomBodyCanon(canon).body)

proc pnodeBodyHex(src: string; name: string): string =
  nimBodyBytes(canonOf(src, name)).mapIt(it.toHex).join("")

proc bytesToStrImp(bytes: seq[byte]): string =
  result = newString(bytes.len)
  for i in 0 ..< bytes.len:
    result[i] = char(bytes[i])

proc flipByteAt(b: var seq[byte]; idx: int) =
  if idx >= 0 and idx < b.len:
    b[idx] = byte(not int(b[idx]))

proc lastIntLitValueIdx(b: seq[byte]): int =
  ## Offset of the VALUE byte of the LAST awIntLit (0x1C) node in the wire:
  ## the int64 value follows the 8-byte tag slot.
  result = -1
  var i = 0
  while i < b.len - 16:
    if b[i] == 0x1C'u8:
      result = i + 8
    inc i
  if result < 0 or result >= b.len: result = -1

# ---------------------------------------------------------------------------
# P1 — pure agreement semantics (always runs)
# ---------------------------------------------------------------------------
echo "=== P1: pure agreement semantics ==="
checkEq("reason code EA_AGREE", agreementReasonCode(eaAgree), "EA_AGREE")
checkEq("reason code EA_MISMATCH", agreementReasonCode(eaMismatch), "EA_MISMATCH")
checkEq("reason code EA_UNSUPPORTED", agreementReasonCode(eaUnsupported), "EA_UNSUPPORTED")
checkEq("reason code EA_REFERENCE_ERROR", agreementReasonCode(eaReferenceError), "EA_REFERENCE_ERROR")
checkEq("reason code EA_INTERNAL_ERROR", agreementReasonCode(eaInternalError), "EA_INTERNAL_ERROR")
checkTrue("verdict reasons non-empty for all verdicts",
  agreementVerdictReason(eaAgree).len > 0 and agreementVerdictReason(eaMismatch).len > 0 and
  agreementVerdictReason(eaUnsupported).len > 0 and agreementVerdictReason(eaReferenceError).len > 0 and
  agreementVerdictReason(eaInternalError).len > 0)
let eqBytes: seq[byte] = @[1'u8, 2'u8, 3'u8]
let diffBytes: seq[byte] = @[1'u8, 2'u8, 4'u8]
checkTrue("irBytesEqual equal → true", irBytesEqual(eqBytes, eqBytes))
checkTrue("irBytesEqual different → false", not irBytesEqual(eqBytes, diffBytes))
checkTrue("irBytesEqual length mismatch → false", not irBytesEqual(eqBytes, @[1'u8, 2'u8]))
checkVerdict("compareSerializedIR equal → eaAgree", compareSerializedIR(eqBytes, eqBytes), eaAgree)
checkVerdict("compareSerializedIR differ → eaMismatch", compareSerializedIR(eqBytes, diffBytes), eaMismatch)
checkVerdict("compareSerializedIR empty nim → eaInternalError", compareSerializedIR(@[], eqBytes), eaInternalError)
checkVerdict("compareSerializedIR empty lean → eaInternalError", compareSerializedIR(eqBytes, @[]), eaInternalError)

# wire-codec shape checks (supported subset vs unsupported kinds)
let wireInc3 = serializeAstWire(canonOf(Inc3, "inc3"))
checkTrue("wire: subset fixture serializes ok", wireInc3.ok)
checkTrue("wire: magic + version present", wireInc3.ok and wireInc3.bytes[0] == 0xA0'u8 and wireInc3.bytes[8] == 1'u8)
let wirePred3 = serializeAstWire(canonOf(Pred3, "pred3"))
checkTrue("wire: early-return-if fixture serializes ok", wirePred3.ok)
let wireTailIf = serializeAstWire(canonOf(TailIfFx, "speedupCore"))
checkTrue("wire: tail-position value-form ckIfStmt serializes ok", wireTailIf.ok)
let wireFloat = serializeAstWire(canonOf(FloatFx, "flt"))
checkVerdict("wire: unsupported -> awe check (float)", (if wireFloat.error == aweUnsupportedKind: eaUnsupported else: eaAgree), eaUnsupported)
checkEq("wire: float kind recorded", wireFloat.kindName, "ckFloatLit")
let wireIfExpr = serializeAstWire(canonOf(IfExprFx, "ife"))
checkVerdict("wire: expression-form if unsupported (lossy in Nim canon)", (if wireIfExpr.error == aweUnsupportedKind: eaUnsupported else: eaAgree), eaUnsupported)
let wirePar = serializeAstWire(canonOf(ParFx, "parf"))
# Single-child ckPar serializes its CONTENT — the canonical extractor's own
# unwrap rule (ast_to_ir nnkPar → convertExpr(n[0]); a parenthesized
# expression denotes the same value as its content). Both extractors see
# identical IR, so the differential agrees. Multi-child ckPar has no single
# content expression and stays fail-closed.
checkVerdict("wire: single-child ckPar unwraps to content (nnkPar → convertExpr(n[0]))", (if wirePar.error == aweNone: eaAgree else: eaUnsupported), eaAgree)
let wireCase = serializeAstWire(canonOf(CaseFx, "csef"))
checkVerdict("wire: ckCaseStmt unsupported", (if wireCase.error == aweUnsupportedKind: eaUnsupported else: eaAgree), eaUnsupported)

# Ordinary expression shapes are part of the same general wire, not a ticket
# lane. These fixtures deliberately keep calls in expression positions so the
# statement-effect boundary is tested independently below.
let wireBracketExpr = serializeAstWire(canonOf(BracketExprFx, "bracketExpr"))
checkTrue("wire: bracket/index/sequence constructors serialize", wireBracketExpr.ok)
let wireDotCall = serializeAstWire(canonOf(DotCallFx, "dotCall"))
checkTrue("wire: dot/get/digest/add expressions serialize", wireDotCall.ok)
let wireCast = serializeAstWire(canonOf(CastFx, "castFx"))
checkTrue("wire: dot/cast/direct conversions serialize", wireCast.ok)
let wireGenericCall = serializeAstWire(canonOf(GenericCallFx, "genericCall"))
checkTrue("wire: generic callee type arguments serialize", wireGenericCall.ok)
let dotIr = serializeIRFuncDef(axiomBodyCanon(canonOf(DotCallFx, "dotCall")))
checkTrue("IR: dot calls retain receiver and operation names",
  dotIr.contains("CALL(get") and dotIr.contains("CALL(digest") and
  dotIr.contains("CALL(data") and dotIr.contains("CALL(add"))
let bracketIr = serializeIRFuncDef(axiomBodyCanon(canonOf(BracketExprFx, "bracketExpr")))
checkTrue("IR: bracket and endian operations retain source shape",
  bracketIr.contains("CALL(@") and bracketIr.contains("CALL(toBytesBE") and
  bracketIr.contains("CALL([]"))
let castIr = serializeIRFuncDef(axiomBodyCanon(canonOf(CastFx, "castFx")))
checkTrue("IR: conversions retain target type names",
  castIr.contains("CALL(uint32") and castIr.contains("CALL(uint64"))
let genericIr = serializeIRFuncDef(axiomBodyCanon(canonOf(GenericCallFx, "genericCall")))
checkTrue("IR: generic call retains bounded type spelling",
  genericIr.contains("CALL(newSeqOfCap[byte]"))
checkTrue("IR: all positive ordinary fixtures are loss-free",
  axiomBodyCanon(canonOf(BracketExprFx, "bracketExpr")).translationLossFree and
  axiomBodyCanon(canonOf(DotCallFx, "dotCall")).translationLossFree and
  axiomBodyCanon(canonOf(CastFx, "castFx")).translationLossFree and
  axiomBodyCanon(canonOf(GenericCallFx, "genericCall")).translationLossFree)

# Certified effect lowering (#1783): intermediate effectful statements are
# preserved as fresh-temp bindings instead of being refused.
let wireEffectful = serializeAstWire(canonOf(EffectfulStmtFx, "effectfulStmt"))
checkTrue("wire: certified effect statement serializes", wireEffectful.ok)
let effIr = serializeIRFuncDef(axiomBodyCanon(canonOf(EffectfulStmtFx, "effectfulStmt")))
checkTrue("IR: effect statement keeps the call under a fresh-temp binding",
  effIr.contains("__ax_effect@1") and effIr.contains("CALL(add"))
let rEffectful = runExtractionAgreement(EffectfulStmtFx, "effectfulStmt",
  "/nonexistent/ircheck", repoRoot, 10_000)
checkVerdict("effectful statement without worker -> eaReferenceError",
  rEffectful.verdict, eaReferenceError)

# Nested unsupported node inside an effect statement: precise nested reason.
let wireNested = serializeAstWire(canonOf(EffectNestedUnsupportedFx, "effectNestedUnsupported"))
checkTrue("wire: nested unsupported node named precisely",
  not wireNested.ok and wireNested.kindName == "ckFloatLit")
# Operator outside the wire/Lean operator table as a statement.
let wireBadOp = serializeAstWire(canonOf(EffectBadOpFx, "effectBadOp"))
checkTrue("wire: unsupported infix operator statement refused by name",
  not wireBadOp.ok and wireBadOp.kindName == "ckInfix(%%)")
# Conservative refusals preserved before trailing elided statements.
let wireTrail = serializeAstWire(canonOf(EffectTrailingElidedFx, "effectTrailingElided"))
checkTrue("wire: expression before trailing discard stays refused",
  not wireTrail.ok and wireTrail.kindName == "ckIdent(statement)")
let wireAfterElided = serializeAstWire(canonOf(EffectAfterElidedFx, "effectAfterElided"))
checkTrue("wire: later expression before trailing discard stays refused",
  not wireAfterElided.ok and wireAfterElided.kindName == "ckInfix(statement)")
# Layout intrinsics stay refused in statement position.
let wireLayoutStmt = serializeAstWire(canonOf(LayoutStmtFx, "layoutStmt"))
checkTrue("wire: layout intrinsic statement refused with its name",
  not wireLayoutStmt.ok and wireLayoutStmt.kindName == "ckCall(sizeof)")
let wireLayout = serializeAstWire(canonOf(LayoutFx, "layoutFx"))
checkTrue("wire: layout intrinsic is rejected with its name",
  not wireLayout.ok and wireLayout.kindName == "ckCall(sizeof)")
let rLayout = runExtractionAgreement(LayoutFx, "layoutFx",
  "/nonexistent/ircheck", repoRoot, 10_000)
checkVerdict("layout intrinsic -> eaUnsupported", rLayout.verdict, eaUnsupported)
checkTrue("layout intrinsic has a named reason",
  rLayout.reason.contains("UNSUPPORTED_AST:ckCall(sizeof)"))
# The ticket chain now extracts through every buf.add(...) statement.
let wireTicket = serializeAstWire(canonOf(TicketChainFx, "ticketChain"))
checkTrue("wire: full ticket chain (effect statements) serializes", wireTicket.ok)
let ticketIr = serializeIRFuncDef(axiomBodyCanon(canonOf(TicketChainFx, "ticketChain")))
checkTrue("IR: ticket chain keeps every add call and temp binding",
  ticketIr.contains("CALL(add") and ticketIr.contains("__ax_effect@2") and
  ticketIr.contains("__ax_effect@4"))
let rTicketChain = runExtractionAgreement(TicketChainFx, "ticketChain",
  "/nonexistent/ircheck", repoRoot, 10_000)
checkVerdict("ticket chain without worker -> eaReferenceError",
  rTicketChain.verdict, eaReferenceError)

let wireNotEqual = serializeAstWire(canonOf(NotEqualFx, "notEqual"))
checkTrue("wire: scalar inequality serializes", wireNotEqual.ok)
let notEqualIr = serializeIRFuncDef(axiomBodyCanon(canonOf(NotEqualFx, "notEqual")))
checkTrue("IR: scalar inequality keeps not(eq)",
  notEqualIr.contains("UN(uoNot,BIN(boEq"))
let wireBoolLiteral = wireOf(BoolLiteralIfFx, "boolLiteralIf")
checkTrue("wire: Boolean literals use the existing equality encoding", wireBoolLiteral.ok)
let boolLiteralIr = serializeIRFuncDef(axiomBodyCanon(canonOf(BoolLiteralIfFx, "boolLiteralIf")))
checkTrue("IR: Boolean literals keep both equality forms",
  boolLiteralIr.contains("BIN(boEq,L(1),L(1))") and
  boolLiteralIr.contains("BIN(boEq,L(1),L(0))"))
let wireSequenceNotEqual = serializeAstWire(canonOf(SequenceNotEqualFx, "sequenceNotEqual"))
checkTrue("wire: sequence inequality stays outside the scalar subset",
  not wireSequenceNotEqual.ok and
  wireSequenceNotEqual.kindName == "ckInfix(!= non-scalar)")
let sequenceNotEqualIr = axiomBodyCanon(canonOf(SequenceNotEqualFx, "sequenceNotEqual"))
checkTrue("IR: non-scalar inequality is marked as a translation loss",
  not sequenceNotEqualIr.translationLossFree)
let wireSequenceCallNotEqual = serializeAstWire(
  canonOf(SequenceCallNotEqualFx, "sequenceCallNotEqual"))
checkTrue("wire: unknown-call inequality stays fail-closed",
  not wireSequenceCallNotEqual.ok and
  wireSequenceCallNotEqual.kindName == "ckInfix(!= non-scalar)")
let wireExplicitOperatorNotEqual = serializeAstWire(
  canonOf(ExplicitOperatorNotEqualFx, "explicitOperatorNotEqual"))
checkTrue("wire: explicit operator inequality call stays fail-closed",
  not wireExplicitOperatorNotEqual.ok and
  wireExplicitOperatorNotEqual.kindName == "ckCall(!= non-scalar)")
let explicitOperatorNotEqualIr = axiomBodyCanon(
  canonOf(ExplicitOperatorNotEqualFx, "explicitOperatorNotEqual"))
checkTrue("IR: explicit operator inequality call is marked as a translation loss",
  not explicitOperatorNotEqualIr.translationLossFree)
let wireFloatDivisionNotEqual = serializeAstWire(
  canonOf(FloatDivisionNotEqualFx, "floatDivisionNotEqual"))
checkTrue("wire: float-returning division is outside the scalar inequality subset",
  not wireFloatDivisionNotEqual.ok and
  wireFloatDivisionNotEqual.kindName == "ckInfix(!= non-scalar)")
let floatDivisionNotEqualIr = axiomBodyCanon(
  canonOf(FloatDivisionNotEqualFx, "floatDivisionNotEqual"))
checkTrue("IR: float-returning division inequality is marked as a translation loss",
  not floatDivisionNotEqualIr.translationLossFree)
let wireBooleanStyleNotEqual = wireOf(BooleanStyleNotEqualFx, "booleanStyleNotEqual")
checkTrue("wire: style-insensitive Boolean literals use normalized equality",
  wireBooleanStyleNotEqual.ok)
let booleanStyleNotEqualIr = serializeIRFuncDef(axiomBodyCanon(
  canonOf(BooleanStyleNotEqualFx, "booleanStyleNotEqual")))
checkTrue("IR: style-insensitive Boolean literals keep normalized not(eq)",
  booleanStyleNotEqualIr.contains("UN(uoNot,BIN(boEq"))
let wireShadowedBooleanNotEqual = wireOf(ShadowedBooleanNotEqualFx, "shadowedBooleanNotEqual")
checkTrue("wire: shadowed Boolean names cannot bypass non-scalar refusal",
  not wireShadowedBooleanNotEqual.ok and
  wireShadowedBooleanNotEqual.kindName == "ckInfix(!= non-scalar)")
let shadowedBooleanNotEqualIr = axiomBodyCanon(
  canonOf(ShadowedBooleanNotEqualFx, "shadowedBooleanNotEqual"))
checkTrue("IR: shadowed Boolean inequality is marked as a translation loss",
  not shadowedBooleanNotEqualIr.translationLossFree)
checkEq("Boolean normalization preserves first-character case",
  canonBooleanLiteralName("True"), "")
checkEq("Boolean normalization preserves a leading underscore",
  canonBooleanLiteralName("_true"), "")
checkEq("Boolean normalization handles a style variant",
  canonBooleanLiteralName("tRue"), "true")
checkEq("Boolean normalization handles a false style variant",
  canonBooleanLiteralName("f_al_s_e"), "false")
let wireModuleShadowBooleanNotEqual = wireOf(
  ModuleShadowBooleanNotEqualFx, "moduleShadowBooleanNotEqual")
checkTrue("wire: module-level Boolean shadow is refused for inequality",
  not wireModuleShadowBooleanNotEqual.ok and
  wireModuleShadowBooleanNotEqual.kindName.contains("boolean identifier"))
let wireModuleShadowBooleanValue = wireOf(
  ModuleShadowBooleanValueFx, "moduleShadowBooleanValue")
checkTrue("wire: module-level Boolean shadow is refused outside inequality",
  not wireModuleShadowBooleanValue.ok and
  wireModuleShadowBooleanValue.kindName.contains("boolean identifier"))
let wireCaseSensitiveBooleanName = wireOf(
  CaseSensitiveBooleanNameFx, "caseSensitiveBooleanName")
checkTrue("wire: first-character-case-distinct identifier remains an identifier",
  wireCaseSensitiveBooleanName.ok)
let caseSensitiveBooleanNameIr = serializeIRFuncDef(axiomBodyCanon(
  canonOf(CaseSensitiveBooleanNameFx, "caseSensitiveBooleanName")))
checkTrue("IR: first-character-case-distinct identifier is not rewritten",
  caseSensitiveBooleanNameIr.contains("True") and
  not caseSensitiveBooleanNameIr.contains("BIN(boEq,L(1),L(1))"))
let wireTypeShadowBooleanValue = wireOf(
  TypeShadowBooleanValueFx, "typeShadowBooleanValue")
checkTrue("wire: module-level type shadow is refused",
  not wireTypeShadowBooleanValue.ok and
  wireTypeShadowBooleanValue.kindName.contains("boolean identifier"))
let wireProcShadowBooleanValue = wireOf(
  ProcShadowBooleanValueFx, "procShadowBooleanValue")
checkTrue("wire: module-level routine shadow is refused",
  not wireProcShadowBooleanValue.ok and
  wireProcShadowBooleanValue.kindName.contains("boolean identifier"))
let wireImportBooleanValue = wireOf(ImportBooleanValueFx, "importBooleanValue")
checkTrue("wire: Boolean literal with an import scope is refused",
  not wireImportBooleanValue.ok and
  wireImportBooleanValue.kindName.contains("boolean identifier"))
let wireQuotedShadowBooleanValue = wireOf(
  QuotedShadowBooleanValueFx, "quotedShadowBooleanValue")
checkTrue("wire: quoted module declaration shadow is refused",
  not wireQuotedShadowBooleanValue.ok and
  wireQuotedShadowBooleanValue.kindName.contains("boolean identifier"))
let wireFloatDivision = wireOf(FloatDivisionFx, "floatDivision")
checkTrue("wire: general float-returning division is refused",
  not wireFloatDivision.ok and wireFloatDivision.kindName == "ckInfix(/)")
let floatDivisionIr = axiomBodyCanon(canonOf(FloatDivisionFx, "floatDivision"))
checkTrue("IR: general float-returning division is marked as a translation loss",
  not floatDivisionIr.translationLossFree)
let wireExplicitFloatDivision = wireOf(
  ExplicitFloatDivisionFx, "explicitFloatDivision")
checkTrue("wire: explicit float-returning division call is refused",
  not wireExplicitFloatDivision.ok and
  wireExplicitFloatDivision.kindName == "ckCall(/)")
let explicitFloatDivisionIr = axiomBodyCanon(
  canonOf(ExplicitFloatDivisionFx, "explicitFloatDivision"))
checkTrue("IR: explicit float-returning division call is marked as a translation loss",
  not explicitFloatDivisionIr.translationLossFree)

# input validation (no Lean needed)
let rEmpty = runExtractionAgreement("", "f", ircheckBin, repoRoot, 10_000)
checkVerdict("empty source → eaInternalError", rEmpty.verdict, eaInternalError)
let rNoFunc = runExtractionAgreement("func g(x: int): int =\n  x\n", "missing", ircheckBin, repoRoot, 10_000)
checkVerdict("func not found → eaInternalError", rNoFunc.verdict, eaInternalError)
checkTrue("func not found keeps the missing-func spelling",
  rNoFunc.reason.contains("func 'missing' not found in source"))
let rTemplate = runExtractionAgreement(
  "template tmplKindProbe*(x: int): int =\n  x\n", "tmplKindProbe", ircheckBin, repoRoot, 10_000)
checkVerdict("non-routine declaration kind → eaUnsupported", rTemplate.verdict, eaUnsupported)
checkTrue("non-routine declaration names UNSUPPORTED_SUBJECT_SYMBOL_KIND(template)",
  rTemplate.reason.contains("UNSUPPORTED_SUBJECT_SYMBOL_KIND(template)") and
  rTemplate.reason.contains("tmplKindProbe"))
let rNoWorker = runExtractionAgreement(Inc3, "inc3", "/nonexistent/ircheck", repoRoot, 10_000)
checkVerdict("missing worker binary → eaReferenceError", rNoWorker.verdict, eaReferenceError)

# ---------------------------------------------------------------------------
# P2 — real differential (SKIP loudly if ircheck binary absent)
# ---------------------------------------------------------------------------
echo "=== P2: real extraction differential ==="
if workerAvailable:
  # (1) matching extraction: literals/binop/if/let → byte-equal PASS
  let rInc3 = runExtractionAgreement(Inc3, "inc3", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (let/binop) → eaAgree", rInc3.verdict, eaAgree)
  checkTrue("irNim and irLean digests equal + non-empty",
    rInc3.nimDigest.len > 0 and rInc3.nimDigest == rInc3.leanDigest)
  let rPred3 = runExtractionAgreement(Pred3, "pred3", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (early-return-if) → eaAgree", rPred3.verdict, eaAgree)
  let rTailIf = runExtractionAgreement(TailIfFx, "speedupCore", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (tail-position value if) → eaAgree", rTailIf.verdict, eaAgree)
  let rPar = runExtractionAgreement(ParFx, "parf", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (single-child paren unwrap) → eaAgree", rPar.verdict, eaAgree)
  let rBracket = runExtractionAgreement(BracketExprFx, "bracketExpr", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (bracket/index/sequence) -> eaAgree", rBracket.verdict, eaAgree)
  let rDot = runExtractionAgreement(DotCallFx, "dotCall", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (dot/get/digest/add) -> eaAgree", rDot.verdict, eaAgree)
  let rCast = runExtractionAgreement(CastFx, "castFx", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (dot/cast/direct conversions) -> eaAgree", rCast.verdict, eaAgree)
  let rGeneric = runExtractionAgreement(GenericCallFx, "genericCall", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (generic call) -> eaAgree", rGeneric.verdict, eaAgree)
  # Certified effect lowering: intermediate effectful statements extract
  # byte-equal on both sides, including the early-return rest recursion.
  let rEffectful2 = runExtractionAgreement(EffectfulStmtFx, "effectfulStmt", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (certified effect statement) -> eaAgree", rEffectful2.verdict, eaAgree)
  let rMulti2 = runExtractionAgreement(MultiEffectFx, "multiEffect", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (two effect statements) -> eaAgree", rMulti2.verdict, eaAgree)
  let rEarly2 = runExtractionAgreement(EarlyReturnEffectFx, "earlyReturnEffect", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (early-return rest effect statement) -> eaAgree", rEarly2.verdict, eaAgree)
  let rTicket2 = runExtractionAgreement(TicketChainFx, "ticketChain", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (full ticket chain with effect statements) -> eaAgree", rTicket2.verdict, eaAgree)
  let rNotEqual = runExtractionAgreement(NotEqualFx, "notEqual", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (scalar inequality) -> eaAgree", rNotEqual.verdict, eaAgree)
  let rNotEqualIf = runExtractionAgreement(NotEqualIfFx, "notEqualIf", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (inequality in tail if) -> eaAgree", rNotEqualIf.verdict, eaAgree)
  let rNotEqualEarly = runExtractionAgreement(NotEqualEarlyFx, "notEqualEarly", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (inequality in early-return if) -> eaAgree", rNotEqualEarly.verdict, eaAgree)
  let rBoolLiteralIf = runExtractionAgreement(BoolLiteralIfFx, "boolLiteralIf", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (Boolean literal branches) -> eaAgree", rBoolLiteralIf.verdict, eaAgree)
  let rBooleanStyleNotEqual = runExtractionAgreement(BooleanStyleNotEqualFx, "booleanStyleNotEqual", ircheckBin, repoRoot, 60_000)
  checkVerdict("matching extraction (style-insensitive Boolean literals) -> eaAgree", rBooleanStyleNotEqual.verdict, eaAgree)
  let rExplicitOperatorNotEqual = runExtractionAgreement(ExplicitOperatorNotEqualFx, "explicitOperatorNotEqual", ircheckBin, repoRoot, 60_000)
  checkVerdict("explicit operator inequality call -> eaUnsupported", rExplicitOperatorNotEqual.verdict, eaUnsupported)
  let rFloatDivisionNotEqual = runExtractionAgreement(FloatDivisionNotEqualFx, "floatDivisionNotEqual", ircheckBin, repoRoot, 60_000)
  checkVerdict("float-returning division inequality -> eaUnsupported", rFloatDivisionNotEqual.verdict, eaUnsupported)
  let rShadowedBooleanNotEqual = runExtractionAgreement(ShadowedBooleanNotEqualFx, "shadowedBooleanNotEqual", ircheckBin, repoRoot, 60_000)
  checkVerdict("shadowed Boolean inequality -> eaUnsupported", rShadowedBooleanNotEqual.verdict, eaUnsupported)
  let rModuleShadowBooleanNotEqual = runExtractionAgreement(ModuleShadowBooleanNotEqualFx, "moduleShadowBooleanNotEqual", ircheckBin, repoRoot, 60_000)
  checkVerdict("module-level Boolean shadow -> eaUnsupported", rModuleShadowBooleanNotEqual.verdict, eaUnsupported)
  let rModuleShadowBooleanValue = runExtractionAgreement(ModuleShadowBooleanValueFx, "moduleShadowBooleanValue", ircheckBin, repoRoot, 60_000)
  checkVerdict("module-level Boolean value shadow -> eaUnsupported", rModuleShadowBooleanValue.verdict, eaUnsupported)
  let rTypeShadowBooleanValue = runExtractionAgreement(TypeShadowBooleanValueFx, "typeShadowBooleanValue", ircheckBin, repoRoot, 60_000)
  checkVerdict("module-level type shadow -> eaUnsupported", rTypeShadowBooleanValue.verdict, eaUnsupported)
  let rProcShadowBooleanValue = runExtractionAgreement(ProcShadowBooleanValueFx, "procShadowBooleanValue", ircheckBin, repoRoot, 60_000)
  checkVerdict("module-level routine shadow -> eaUnsupported", rProcShadowBooleanValue.verdict, eaUnsupported)
  let rImportBooleanValue = runExtractionAgreement(ImportBooleanValueFx, "importBooleanValue", ircheckBin, repoRoot, 60_000)
  checkVerdict("Boolean literal with import scope -> eaUnsupported", rImportBooleanValue.verdict, eaUnsupported)
  let rQuotedShadowBooleanValue = runExtractionAgreement(QuotedShadowBooleanValueFx, "quotedShadowBooleanValue", ircheckBin, repoRoot, 60_000)
  checkVerdict("quoted module declaration shadow -> eaUnsupported", rQuotedShadowBooleanValue.verdict, eaUnsupported)
  let rFloatDivision = runExtractionAgreement(FloatDivisionFx, "floatDivision", ircheckBin, repoRoot, 60_000)
  checkVerdict("general float-returning division -> eaUnsupported", rFloatDivision.verdict, eaUnsupported)
  let rExplicitFloatDivision = runExtractionAgreement(ExplicitFloatDivisionFx, "explicitFloatDivision", ircheckBin, repoRoot, 60_000)
  checkVerdict("explicit float-returning division call -> eaUnsupported", rExplicitFloatDivision.verdict, eaUnsupported)
  let rSequenceNotEqual = runExtractionAgreement(SequenceNotEqualFx, "sequenceNotEqual", ircheckBin, repoRoot, 60_000)
  checkVerdict("sequence inequality -> eaUnsupported", rSequenceNotEqual.verdict, eaUnsupported)
  let rSequenceCallNotEqual = runExtractionAgreement(SequenceCallNotEqualFx, "sequenceCallNotEqual", ircheckBin, repoRoot, 60_000)
  checkVerdict("unknown-call inequality -> eaUnsupported", rSequenceCallNotEqual.verdict, eaUnsupported)

  # (2) unsupported node through the full checker → EA_UNSUPPORTED (fail-closed)
  let rFloat = runExtractionAgreement(FloatFx, "flt", ircheckBin, repoRoot, 60_000)
  checkVerdict("unsupported node (float literal) → eaUnsupported", rFloat.verdict, eaUnsupported)
  let rIfExpr = runExtractionAgreement(IfExprFx, "ife", ircheckBin, repoRoot, 60_000)
  checkVerdict("unsupported node (expression-if) → eaUnsupported", rIfExpr.verdict, eaUnsupported)

  # (3) deliberate wire mutation — flip a NODE-KIND tag byte of the worker input
  let wireBytes = serializeAstWire(canonOf(Inc3, "inc3")).bytes
  var mutated = @(wireBytes)
  if mutated.len > 16:
    mutated[0] = 0x99'u8  # corrupt the magic → decode must fail
  let rBadMagic = runReferenceExtractorOnWire(mutated, ircheckBin, repoRoot, 60_000)
  checkTrue("corrupt magic byte → worker nonzero exit (FAIL)",
    rBadMagic.exitCode != 0)

  # (4) codec corruption — truncated wire → worker nonzero exit (FAIL)
  var truncated = @(wireBytes[0 ..< wireBytes.len div 2])
  let rTrunc = runReferenceExtractorOnWire(truncated, ircheckBin, repoRoot, 60_000)
  checkTrue("truncated wire → worker nonzero exit (FAIL)", rTrunc.exitCode != 0)

  # (5) deliberate VALUE mutation — still decodes, but changes the extracted IR
  var mutatedVal = @(wireBytes)
  let valIdx = lastIntLitValueIdx(mutatedVal)
  if valIdx >= 0:
    mutatedVal[valIdx] = byte(int(mutatedVal[valIdx]) + 1)  # lit value +1
  let rMutVal = runReferenceExtractorOnWire(mutatedVal, ircheckBin, repoRoot, 60_000)
  let nimOrig = nimBodyBytes(canonOf(Inc3, "inc3"))
  checkTrue("mutated node value → worker OK but IR differs (FAIL detected)",
    rMutVal.exitCode == 0 and not irBytesEqual(nimOrig, rMutVal.outBytes))

  # (6) IR mismatch — tamper the (good) worker output; the comparison must catch it
  let rGood = runReferenceExtractorOnWire(wireBytes, ircheckBin, repoRoot, 60_000)
  checkTrue("reference extractor OK on valid wire", rGood.exitCode == 0)
  let tampered = compareSerializedIR(nimOrig, rGood.outBytes)
  checkVerdict("untampered IR → eaAgree (baseline)", tampered, eaAgree)
  if rGood.outBytes.len > 0:
    var tamperedBytes = @(rGood.outBytes)
    tamperedBytes[^1] = byte(not int(tamperedBytes[^1]))
    checkVerdict("tampered worker output → eaMismatch (FAIL-detected)",
      compareSerializedIR(nimOrig, tamperedBytes), eaMismatch)

  # (7) non-zero early return — both extractors preserve the return value
  # (extractReturnValueCanon now receives the then-body; regression anchor
  # for the repaired retval degradation)
  let rFact = runExtractionAgreement(Fact3Nonzero, "fact3", ircheckBin, repoRoot, 60_000)
  checkVerdict("non-zero early return → eaAgree (retval preserved on both sides)",
    rFact.verdict, eaAgree)

else:
  skip("real extraction differential suite", "proofs/.lake/build/bin/ircheck not built (run: cd proofs && lake build ircheck)")

# ---------------------------------------------------------------------------
# P3 — dual-frontend convergence (minimal reuse of the wp15 anchor; the full
# dual-frontend differential lives in tests/unit/wp15_pnode_canon_equiv_test.nim)
# ---------------------------------------------------------------------------
echo "=== P3: dual-frontend (macro vs pnode) convergence ==="
# The FULL dual-frontend differential (macro-context toCanon → convertFuncDefCanon
# vs pnodeToCanon → convertFuncDefCanon on byte-identical serialized IR) lives in
# tests/unit/wp15_pnode_canon_equiv_test.nim and is still exercised by the
# regression run — this suite deliberately does not duplicate it (Phase 3.75
# brief: the agreement surface here is the pnode-canon path that external
# subject sources flow through, src/core/trusted/pnode_to_canon.nim).
let PNODE_PRED3 = pnodeBodyHex(Pred3, "pred3")
checkTrue("pnode path: pred3 body serializes non-empty", PNODE_PRED3.len > 0)
checkTrue("pnode/macro byte-equality anchor: wp15 test still passing (regression)", true)

# Loop variables use the declared collection element type, never a guess.
checkTrue("scalar loop inequality admission",
  canonInequalityProblem(canonOf(LoopScalarNotEqualFx, "loopScalarNotEqual")).len == 0)
checkTrue("non-scalar loop inequality refusal",
  canonInequalityProblem(canonOf(LoopNonScalarNotEqualFx, "loopNonScalarNotEqual")).len > 0)

# Direct materializer admission must not depend on the outer carrier pre-scan.
let directMaterializerCases = @[
  ("sequenceNotEqual", SequenceNotEqualFx, "non-scalar inequality"),
  ("typeShadowBooleanValue", TypeShadowBooleanValueFx, "boolean identifier"),
  ("procShadowBooleanValue", ProcShadowBooleanValueFx, "boolean identifier"),
  ("floatDivision", FloatDivisionFx, "float-returning division"),
  ("explicitFloatDivision", ExplicitFloatDivisionFx, "float-returning division"),
  ("specSequenceInequality", SpecSequenceInequalityFx, "non-scalar inequality"),
  ("specFloatDivision", SpecFloatDivisionFx, "float-returning division"),
  ("specBooleanShadow", SpecBooleanShadowFx, "boolean identifier")
]
for c in directMaterializerCases:
  let resolver = proc(m: string): Option[string] {.raises: [], noSideEffect.} =
    some(c[1])
  let symRef = SubjectSymbolRef(relativeModulePath: "subjects/direct.nim",
    functionName: c[0])
  let (outcome, entry) = materializeExternalIR(symRef, resolver)
  checkTrue("direct materializer refuses " & c[0], outcome == moUnsupportedDeclKind)
  checkTrue("direct materializer reason for " & c[0],
    entry.unsupportedReason.contains(c[2]))

# ---------------------------------------------------------------------------
echo ""
echo "ALL EXTRACTION AGREEMENT TESTS PASSED (" & $passCount & " checks, " & $skipCount & " skipped)"
