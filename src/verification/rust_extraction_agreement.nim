import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}

## Rust Extraction Agreement — the INV-4 differential for the Rust subject
## path (feat/rust-subject-v1), mirroring
## src/verification/extraction_agreement.nim.
##
## Per-run differential (contract §4.1, INV-4 —
## docs/spec/certification_continuity_contract.md:249, the different-language
## OR different-derivation clause; SHARED INPUT is allowed — the Nim path
## already shares one canonical between both legs):
##   Rust shared canonical (src/core/trusted/rust_canonical.nim)
##     →(b) rust wire (src/verification/rust_ast_wire.nim)
##     →(c) Lean reference extractor (proofs/IR/RustReferenceExtractor.lean,
##          hand-written from IRExpr + its OWN wire decoder — NOT derived
##          from the Nim leg) → IR_Lean bytes
##   Rust canonical →(a) Nim derivation (rustCanonicalToIr, THIS module) →
##     IR_Nim bytes (ir_binary_codec.serializeIRExprAligned)
##   IR_Nim == IR_Lean byte-for-byte ELSE FAIL CLOSED (no seal).
##
## Verdicts: the EXISTING ea* vocabulary is REUSED
## (verification/extraction_agreement.ExtractionAgreementVerdict — no new
## enum, no new gate, no new authority):
##   eaAgree          — byte-equal serialized IR (the only evidence-carrying
##                      verdict)
##   eaMismatch       — both legs produced IR, bytes differ (fail-closed)
##   eaUnsupported    — the wire codec rejected a canonical node outside the
##                      closed 11-kind grammar (fail-closed, never skip), or
##                      the reference extractor rejected the wire (exit 1)
##   eaReferenceError — Lean worker unavailable (exit -2), Lean project oleans
##                      unbuilt (preflight -3, issue #221), worker IO failure
##                      (exit 2), or no output file
##   eaInternalError  — invalid canonical, wire round-trip failure, Nim-leg
##                      derivation failure, or worker timeout/start failure
##
## Worker channel: the rust wire and the IR output travel via temp FILES —
## only quoted paths appear on argv (QUIRK(quirk#runGitEx-argv-flattening);
## docs/spec/merge_materializer_quirks.md §2). Default worker is the Lean
## source run by the pinned toolchain
## (`lake env lean --run IR/RustReferenceExtractor.lean`, cwd =
## <repoRoot>/proofs); `AXIOM_RUSTCHECK_CMD` or the explicit argument
## override it with a prebuilt binary.

import std/options
import std/os
import core/axiom_pragmas
import core/crypto/hash_kernel
import core/trusted/axiom_ir
import core/trusted/axiom_ir_helpers
import core/trusted/rust_canonical
import core/utils/repo_root
import infrastructure/ir_binary_codec
import infrastructure/process_utils
import verification/extraction_agreement
import verification/rust_ast_wire

axiomIoBoundary()

# ---------------------------------------------------------------------------
# (a) Nim leg — Rust canonical → Axiom IR (own derivation, Rust grammar)
# ---------------------------------------------------------------------------

type
  RustIrDerivation* = object
    ok*: bool
    body*: IRExpr
    error*: string

  RustTypeEnv = seq[tuple[name: string, ty: RustType]]

  RustExprIr = tuple[ok: bool, expr: IRExpr, ty: RustType, isProp: bool,
                     err: string]

func rustIrType*(t: RustType): IRType {.raises: [].} =
  ## Rust type → IR type. Width-uniform lifting (docs/spec/
  ## rust_certified_subset.md §1): Axiom IR has the single machine-integer
  ## representation irtBitVec64, so u8/u32 BOTH map to bitVec64; the subject
  ## width stays preserved in the canonical/wire (explicit widthBits +
  ## signedness) and re-enters verification as range preconditions in specs,
  ## never as an IR construct. bool is embedded as the Int 0/1 value domain
  ## (v1.3 bool-expression row): the IR keeps ONE value sort, the bool
  ## parameter's range precondition `0 ≤ p ∧ p < 2` restores its domain, and
  ## a bool-typed expression used as a value is coerced with
  ## `ite(prop, 1, 0)` — the same embedding the Lean renderer and the SMT
  ## lowerer consume.
  case t.kind
  of rtyInt: irTypeBitVec64()
  of rtyBool: irTypeBitVec64()
  of rtyRef, rtyAdt, rtyFloat, rtyArray: irTypeBitVec64()

func isScalarRustType(t: RustType): bool {.inline.} =
  t.kind in {rtyInt, rtyBool}

func sameRustSort(a, b: RustType): bool {.raises: [].} =
  ## Type-sort compatibility for value nodes: scalars and the v1.8 f64
  ## bit-pattern token compare by kind (the existing rule), opaque v1.7
  ## handles require the same kind AND typeTag so two distinct ADT/reference
  ## types never silently collapse. v2.24 array handles are signature-only
  ## and never form a value-node sort.
  if a.kind != b.kind:
    return false
  case a.kind
  of rtyRef, rtyAdt: a.typeTag == b.typeTag
  of rtyArray: false
  else: true

func sameRustScalarSort(a, b: RustType): bool {.raises: [].} =
  ## Scalar comparison sort/width compatibility (issue #1735): the two
  ## operands must have the same scalar kind, width and signedness.
  a.kind == b.kind and a.widthBits == b.widthBits and
    a.signedness == b.signedness

func rustComparisonTypeLabel(t: RustType): string {.raises: [].} =
  case t.kind
  of rtyInt: "u" & $t.widthBits
  of rtyBool: "bool"
  of rtyFloat: "f64"
  of rtyRef: "ref " & t.typeTag
  of rtyAdt: "adt " & t.typeTag
  of rtyArray: "array " & t.typeTag

func scalarComparisonSortError(form: RustBinOpForm; l, r: RustType):
    string {.raises: [].} =
  ## "" when the straight-line comparison form is admitted for the operand
  ## sorts; otherwise the named fail-closed reason. Mirrors the producer
  ## admission (llbc_to_canonical.comparisonSortAdmission): integer pairs
  ## require the same sort/width, bool admits Eq/Ne only, f64 keeps the
  ## IEEE-754 predicate path, and opaque handles keep same-sort identity Eq.
  if l.kind == rtyFloat and r.kind == rtyFloat:
    return ""
  if l.kind == rtyInt and r.kind == rtyInt:
    if not sameRustScalarSort(l, r):
      return "integer operand sorts/widths differ (" &
        rustComparisonTypeLabel(l) & " vs " & rustComparisonTypeLabel(r) & ")"
    return ""
  if l.kind == rtyBool and r.kind == rtyBool:
    if form notin {rboEq, rboNe}:
      return "ordering is not defined for bool operands (bool admits Eq/Ne only)"
    if not sameRustScalarSort(l, r):
      return "bool operand sorts/widths differ"
    return ""
  if form == rboEq and sameRustSort(l, r):
    return ""
  "mixed operand sorts " & rustComparisonTypeLabel(l) & " and " &
    rustComparisonTypeLabel(r) & " are not admitted"

func envLookup(env: RustTypeEnv; name: string): tuple[found: bool, ty: RustType] {.raises: [].} =
  for entry in env:
    if entry.name == name:
      return (true, entry.ty)
  (false, RustType(kind: rtyInt, widthBits: 8, signedness: rsgUnsigned))

func okIr(e: IRExpr): RustIrDerivation {.inline.} =
  RustIrDerivation(ok: true, body: e, error: "")

func failIr(msg: string): RustIrDerivation {.inline.} =
  RustIrDerivation(ok: false, body: nil, error: msg)

func irLitRust(v: int64): IRExpr {.raises: [].} =
  IRExpr(kind: irLit, litVal: v, typ: irTypeBitVec64())

func irVarRust(name: string; ty: IRType): IRExpr {.raises: [].} =
  IRExpr(kind: irVar, varName: name, varType: ty, typ: ty)

func irBinOpRust(op: BinOpKind; l, r: IRExpr): IRExpr {.raises: [].} =
  ## Smart-constructor typ discipline (recomputeTyp equivalence): comparisons
  ## and boolean combinators are irtBool, arithmetic takes the lhs type.
  let t = case op
          of boEq, boLt, boLe, boGt, boGe, boLtU, boAnd, boOr: irTypeBool()
          else: l.typ
  IRExpr(kind: irBinOp, binOp: op, binLhs: l, binRhs: r, typ: t)

func irLetRust(name: string; v, body: IRExpr): IRExpr {.raises: [].} =
  ## let-binding, isCompileTime=false (irLet tag 0x04 on the IR wire).
  IRExpr(kind: irLet, letName: name, letVal: v, letBody: body,
         isCompileTime: false, typ: body.typ)

# ---------------------------------------------------------------------------
# IEEE-754 binary64 bit-pattern constants and reusable semantic primitives
# (issue #1579, ADR-0125)
# ---------------------------------------------------------------------------
# These constants span the IEEE-754-2008 binary64 encoding of the width-64
# bit-pattern token (bit 63 sign, bits 62..52 exponent, bits 51..0 fraction).
# The rtyFloat domain is [0, 2^64-1] (the width-64 type-derived range
# precondition).
const
  RustF64PosExpAllOnesLo = 0x7FF0000000000000'u64
    ## lowest non-finite pattern with sign bit 0 (+infinity); < 2^63, so the
    ## signed-domain IR literal carries it exactly.
  RustF64SignBit = 0x8000000000000000'u64
    ## 2^63 - the sign bit; patterns >= this are the negative half.
  RustF64NegExpAllOnesLo = 0xFFF0000000000000'u64
    ## lowest non-finite pattern with sign bit 1 (-infinity).
  RustF64PosNanLo = 0x7FF0000000000001'u64
    ## lowest sign-0 NaN pattern (smallest signaling NaN); < 2^63, so the
    ## signed-domain IR literal carries it exactly.
  RustF64NegNanLo = 0xFFF0000000000001'u64
    ## lowest sign-1 NaN pattern.
  RustF64ZeroHigh = 0x8000000000000001'u64
    ## the pattern immediately above -0.0 (sign bit + 1): the single-point
    ## upper bound that makes the zero primitive cover exactly {+0.0, -0.0}.
  RustF64SubnormalLo = 0x0010000000000000'u64
    ## lowest positive normal pattern: patterns below it (excluding zero)
    ## are positive subnormals.
  RustF64NegSubnormalHi = 0x8010000000000000'u64
    ## lowest negative normal pattern: patterns from ZeroHigh up to (not
    ## including) it are negative subnormals.
  RustF64MaxU64 = 0xFFFFFFFFFFFFFFFF'u64
    ## all-ones width-64 token (2^64 - 1): the subtraction identity used by
    ## the subtraction-only set-sign and step primitives.

# Each entry below is the single Nim-side implementation of one contract
# fragment of the language-independent F64 semantic contract (ADR-0125) and
# is reused by every operation that needs it. The Lean reference extractor
# implements the same contract fragments independently (hand-written, no
# shared generator) in proofs/IR/RustReferenceExtractor.lean. The primitives
# emit the same IR trees the operation bodies emitted before this slice, so
# the Canonical IR and Wire contracts do not move.

func rustF64SignBitClearExpr*(x: IRExpr): IRExpr {.raises: [].} =
  ## Semantic primitive SIGN_BIT_CLEAR(x): TRUE iff bit 63 of the width-64
  ## bit-pattern token is clear (unsigned x < 2^63). Reused by the sign,
  ## finiteness, classification, equality, ordering and transformation
  ## operations.
  IRExpr(typ: irTypeBool(), kind: irBinOp, binOp: boLtU, binLhs: x,
    binRhs: irLitU64(RustF64SignBit))

func rustF64SignBitSetExpr*(x: IRExpr): IRExpr {.raises: [].} =
  ## Semantic primitive SIGN_BIT_SET(x): TRUE iff bit 63 is set, i.e.
  ## `not SIGN_BIT_CLEAR(x)`. Reused by the sign, finiteness, classification,
  ## equality, ordering and stepping operations.
  IRExpr(typ: irTypeBool(), kind: irUnaryOp, unaryOp: uoNot,
    unaryArg: rustF64SignBitClearExpr(x))

func rustF64IsZeroExpr*(x: IRExpr): IRExpr {.raises: [].} =
  ## Semantic primitive IS_ZERO(x): TRUE iff the token is exactly +0.0
  ## (x < 1) or exactly -0.0 (sign bit set and x < 0x8000000000000001).
  ## Reused by equality, ordering and the next_up / next_down operations.
  let boolT = irTypeBool()
  IRExpr(typ: boolT, kind: irBinOp, binOp: boOr,
    binLhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
      binRhs: irLit(1)),
    binRhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
      binLhs: rustF64SignBitSetExpr(x),
      binRhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
        binRhs: irLitU64(RustF64ZeroHigh))))

func rustF64ClearSignExpr*(x: IRExpr): IRExpr {.raises: [].} =
  ## Semantic primitive CLEAR_SIGN(x): the token with bit 63 cleared
  ## (if SIGN_BIT_CLEAR(x) then x else x - 2^63). Reused by abs, copysign
  ## and neg.
  let bvT = irTypeBitVec64()
  IRExpr(typ: bvT, kind: irIf, ifCond: rustF64SignBitClearExpr(x),
    ifThen: x,
    ifElse: IRExpr(typ: bvT, kind: irBinOp, binOp: boSub, binLhs: x,
      binRhs: irLitU64(RustF64SignBit)))

func rustF64SetSignExpr*(x: IRExpr): IRExpr {.raises: [].} =
  ## Semantic primitive SET_SIGN(x): the token with bit 63 set, written with
  ## subtraction only (if SIGN_BIT_CLEAR(x) then MAX - ((MAX - x) - 2^63)
  ## else x; MAX = 2^64 - 1). Reused by copysign and neg.
  let bvT = irTypeBitVec64()
  let maxU64 = irLitU64(RustF64MaxU64)
  let signBitLit = irLitU64(RustF64SignBit)
  let maxMinusX = IRExpr(typ: bvT, kind: irBinOp, binOp: boSub,
    binLhs: maxU64, binRhs: x)
  let inner = IRExpr(typ: bvT, kind: irBinOp, binOp: boSub,
    binLhs: maxMinusX, binRhs: signBitLit)
  let xPosHalf = IRExpr(typ: bvT, kind: irBinOp, binOp: boSub,
    binLhs: maxU64, binRhs: inner)
  IRExpr(typ: bvT, kind: irIf, ifCond: rustF64SignBitClearExpr(x),
    ifThen: xPosHalf, ifElse: x)

func rustF64StepPlusOneExpr*(x: IRExpr): IRExpr {.raises: [].} =
  ## Semantic primitive STEP_PLUS_ONE(x): x + 1 over the unsigned token,
  ## written with subtraction only as MAX - ((MAX - x) - 1). Reused by
  ## next_up and next_down.
  let bvT = irTypeBitVec64()
  let maxU64 = irLitU64(RustF64MaxU64)
  let tiny = irLit(1)
  let maxMinusX = IRExpr(typ: bvT, kind: irBinOp, binOp: boSub,
    binLhs: maxU64, binRhs: x)
  let inner = IRExpr(typ: bvT, kind: irBinOp, binOp: boSub,
    binLhs: maxMinusX, binRhs: tiny)
  IRExpr(typ: bvT, kind: irBinOp, binOp: boSub, binLhs: maxU64,
    binRhs: inner)

func rustF64StepMinusOneExpr*(x: IRExpr): IRExpr {.raises: [].} =
  ## Semantic primitive STEP_MINUS_ONE(x): x - 1 over the unsigned token.
  ## Reused by next_up and next_down.
  IRExpr(typ: irTypeBitVec64(), kind: irBinOp, binOp: boSub, binLhs: x,
    binRhs: irLit(1))

# IEEE-754 binary64 finiteness (v1.9, issue #984) over the width-64 bit-pattern
# token. A pattern is finite iff the exponent bits are not all ones; the sign
# bit and the fraction are irrelevant. Over that domain the finite patterns are
# exactly
#     x < 0x7FF0000000000000                            (sign 0)
#     or 0x8000000000000000 <= x < 0xFFF0000000000000   (sign 1)
# stated with UNSIGNED less-than (boLtU -> bvult in SMT, Int `<` in the Lean
# token model where 0 <= x < 2^64 makes it exact). `0x8000000000000000 <= x`
# is `not (x < 0x8000000000000000)`. Linear integer arithmetic only, so the
# rendered obligation stays inside the closed omega template family.
func rustF64IsFinitePredicate*(x: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 finiteness predicate over the bit-pattern token
  ## `x`: TRUE iff exponent bits 52..62 are NOT all ones. Comparison nodes
  ## carry typ Bool explicitly (boLtU is a Bool-valued comparison; the generic
  ## irBinOp helper does not classify boLtU as a comparison), so the SMT
  ## encoder reads the and/or operands as Bool and emits and/or, never
  ## bvand/bvor.
  let boolT = irTypeBool()
  let posFinite = IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
    binRhs: irLit(cast[int64](RustF64PosExpAllOnesLo)))
  let negBelow = IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
    binRhs: irLitU64(RustF64NegExpAllOnesLo))
  let negFinite = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: rustF64SignBitSetExpr(x),
    binRhs: negBelow)
  IRExpr(typ: boolT, kind: irBinOp, binOp: boOr, binLhs: posFinite,
         binRhs: negFinite)

# IEEE-754 binary64 NaN (v1.10, issue #984) over the width-64 bit-pattern
# token. The rtyFloat domain is [0, 2^64-1]: a pattern is NaN iff the exponent
# bits are all ones AND the fraction is non-zero; the sign bit is irrelevant.
# Over that domain the NaN patterns are exactly
#     0x7FF0000000000001 <= x < 0x8000000000000000      (sign 0)
#     or 0xFFF0000000000001 <= x                        (sign 1; x <= 2^64-1)
# stated with UNSIGNED less-than (boLtU -> bvult in SMT, Int `<` in the Lean
# token model where 0 <= x < 2^64 makes it exact). The lower bounds are
# `not (x < lo)` with lo above the infinity pattern (0x7FF0000000000000 /
# 0xFFF0000000000000), so +-infinity stays excluded. Linear integer arithmetic
# only, so the rendered obligation stays inside the closed omega template
# family.
func rustF64IsNanPredicate*(x: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 NaN predicate over the bit-pattern token `x`:
  ## TRUE iff exponent bits 52..62 are all ones AND fraction bits 51..0 are
  ## non-zero (the sign bit is irrelevant). Comparison nodes carry typ Bool
  ## explicitly, so the SMT encoder reads the and/or operands as Bool and
  ## emits and/or, never bvand/bvor.
  let boolT = irTypeBool()
  let posBelowSign = rustF64SignBitClearExpr(x)
  let posAboveLo = IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
    unaryArg: IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
      binRhs: irLit(cast[int64](RustF64PosNanLo))))
  let posNan = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: posBelowSign, binRhs: posAboveLo)
  let negNan = IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
    unaryArg: IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
      binRhs: irLitU64(RustF64NegNanLo)))
  IRExpr(typ: boolT, kind: irBinOp, binOp: boOr, binLhs: posNan,
         binRhs: negNan)

# IEEE-754 binary64 infinity (v1.11, issue #984) over the width-64
# bit-pattern token. Over the domain [0, 2^64-1] the infinity patterns are
# exactly the two single patterns 0x7FF0000000000000 (+infinity) and
# 0xFFF0000000000000 (-infinity):
#     not (x < 0x7FF0000000000000) and (x < 0x7FF0000000000001)
#     or not (x < 0xFFF0000000000000) and (x < 0xFFF0000000000001)
# stated with UNSIGNED less-than (boLtU -> bvult in SMT, Int `<` in the Lean
# token model where 0 <= x < 2^64 makes it exact). The upper bounds are the
# lowest NaN pattern of each sign, so NaN patterns stay excluded. Linear
# integer arithmetic only, so the rendered obligation stays inside the closed
# omega template family.
func rustF64IsInfinitePredicate*(x: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 infinity predicate over the bit-pattern token `x`:
  ## TRUE iff exponent bits 52..62 are all ones AND fraction bits 51..0 are
  ## zero (the sign bit is irrelevant). Comparison nodes carry typ Bool
  ## explicitly, so the SMT encoder reads the and/or operands as Bool and
  ## emits and/or, never bvand/bvor.
  let boolT = irTypeBool()
  let posGe = IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
    unaryArg: IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
      binRhs: irLit(cast[int64](RustF64PosExpAllOnesLo))))
  let posLtNext = IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
    binRhs: irLit(cast[int64](RustF64PosNanLo)))
  let posInf = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd, binLhs: posGe,
    binRhs: posLtNext)
  let negGe = IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
    unaryArg: IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
      binRhs: irLitU64(RustF64NegExpAllOnesLo)))
  let negLtNext = IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
    binRhs: irLitU64(RustF64NegNanLo))
  let negInf = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd, binLhs: negGe,
    binRhs: negLtNext)
  IRExpr(typ: boolT, kind: irBinOp, binOp: boOr, binLhs: posInf,
         binRhs: negInf)

# IEEE-754 binary64 sign-bit test (v1.13, issue #984) over the width-64
# bit-pattern token: TRUE iff the sign bit (bit 63) is set, i.e. the token is
# at least 0x8000000000000000. Over the unsigned token domain [0, 2^64-1]:
#     signBitSet(x) = not (x < 0x8000000000000000)      (unsigned ltU)
# Covers -0.0, negative finite values, -infinity and negative NaN payloads;
# false for +0.0, positive values, +infinity and positive NaN payloads.
# Unsigned less-than and boolean negation only (linear integer arithmetic),
# so the rendered obligation stays inside the closed omega template family.
func rustF64IsSignNegativePredicate*(x: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 sign-bit predicate over the bit-pattern token `x`:
  ## TRUE iff bit 63 is set. The negation node carries typ Bool explicitly, so
  ## the SMT encoder reads the operand as Bool and emits not, never bvnot.
  rustF64SignBitSetExpr(x)

# IEEE-754 binary64 sign-bit test (v1.16, issue #984) over the width-64
# bit-pattern token: TRUE iff the sign bit (bit 63) is clear, i.e. the token is
# below 0x8000000000000000. Over the unsigned token domain [0, 2^64-1]:
#     signBitClear(x) = x < 0x8000000000000000      (unsigned ltU)
# Covers +0.0, positive finite values, +infinity and positive NaN payloads;
# false for -0.0, negative values, -infinity and negative NaN payloads.
# Unsigned less-than only (linear integer arithmetic), so the rendered
# obligation stays inside the closed omega template family.
func rustF64IsSignPositivePredicate*(x: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 sign-bit predicate over the bit-pattern token `x`:
  ## TRUE iff bit 63 is clear. The comparison node carries typ Bool explicitly,
  ## so the SMT encoder reads it as Bool and emits bvult, never bvand.
  rustF64SignBitClearExpr(x)

# IEEE-754 binary64 equality (v1.12, issue #984) over two width-64 bit-pattern
# tokens. TRUE iff neither operand is NaN and the compared values are equal:
# bit-identical patterns OR both are zeros (+0.0 == -0.0). Over the unsigned
# token domain [0, 2^64-1]:
#     sameBits(a, b) = not (a < b) and not (b < a)      (unsigned ltU)
#     isZero(z)      = z < 1  or  (not (z < 0x8000000000000000) and
#                                  z < 0x8000000000000001)
#     eqIEEE(a, b)   = notNaN(a) and notNaN(b) and
#                      (sameBits(a, b) or (isZero(a) and isZero(b)))
# NaN patterns compare UNEQUAL even to themselves; +0.0 and -0.0 compare
# EQUAL; +-infinity compare equal to themselves and unequal to each other;
# every other pair compares by its bits. Unsigned less-than and boolean
# connectives only (linear integer arithmetic), so the SMT lowering is the
# exact bit-pattern test and the rendered obligation stays inside the closed
# omega template family.
# IEEE-754 binary64 exponent-class predicates (v1.18, issue #984) over the
# width-64 bit-pattern token:
#   isSubnormal(x) = (0 < x < 0x0010000000000000)
#                    or (0x8000000000000001 <= x < 0x8010000000000000)
#   isNormal(x)    = isFinite(x) and not (x < 0x0010000000000000
#                                          or 0x8000000000000000 <= x
#                                             < 0x8010000000000000)
# i.e. isSubnormal: exponent bits all zero and fraction non-zero (zeroes,
# normals, infinity and NaN are false); isNormal: exponent bits neither all
# zeros nor all ones (zeroes, subnormals, infinity and NaN are false).
# Unsigned less-than and boolean connectives only (linear integer arithmetic),
# so the rendered obligation stays inside the closed omega template family.
func rustF64IsSubnormalPredicate*(x: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 subnormal predicate over the bit-pattern token
  ## `x`. Comparison nodes carry typ Bool explicitly, so the SMT encoder reads
  ## the and/or/not operands as Bool and emits and/or/not, never bvand/bvor.
  let boolT = irTypeBool()
  let posAboveZero = IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
    unaryArg: IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
      binRhs: irLit(1)))
  let posSub = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
      binRhs: irLit(cast[int64](RustF64SubnormalLo))),
    binRhs: posAboveZero)
  let negBelow = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: rustF64SignBitSetExpr(x),
    binRhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
      binRhs: irLitU64(RustF64NegSubnormalHi)))
  let negSub = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: negBelow,
    binRhs: IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
      unaryArg: IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
        binRhs: irLitU64(RustF64ZeroHigh))))
  IRExpr(typ: boolT, kind: irBinOp, binOp: boOr, binLhs: posSub,
    binRhs: negSub)

# IEEE-754 binary64 absolute value (v1.19, issue #984) over the width-64
# bit-pattern token: clear the sign bit (bit 63).
#   abs(x) = if x < 0x8000000000000000 then x else x - 0x8000000000000000
# i.e. the identity on the non-negative half (sign bit clear: +0.0, positive
# finite values, +infinity, positive NaN payloads) and the 2^63-pattern
# subtraction on the negative half (-0.0 -> +0.0, -1.0 -> +1.0, -infinity ->
# +infinity, negative NaN payloads -> the same payload with the sign bit
# clear), matching the measured hardware f64::abs bit semantics on every
# one of the 2^64 tokens. Unsigned less-than, linear subtraction and
# if-then-else only, so the rendered obligation stays inside the closed
# omega template family.
func rustF64AbsExpr*(x: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 absolute value over the bit-pattern token `x`:
  ## the token with bit 63 cleared. The comparison node carries typ Bool
  ## explicitly; both branches are width-64 tokens.
  rustF64ClearSignExpr(x)

func rustF64CopySignExpr*(magnitude, sign: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 copy-sign (v1.23, issue #984) over two width-64
  ## bit-pattern tokens: keep the magnitude bits (fraction and exponent) of
  ## `magnitude` and take the sign bit (bit 63) of `sign`.
  ##   signClear(s)  = s < 0x8000000000000000
  ##   clearSign(x)  = if signClear(x) then x else x - 0x8000000000000000
  ##   setSign(x)    = if signClear(x) then x + 0x8000000000000000 else x
  ##                 = if signClear(x) then MAX - ((MAX - x) - 0x8000000000000000)
  ##                   else x            (MAX = 2^64 - 1)
  ##   copysign(x,y) = if signClear(y) then clearSign(x) else setSign(x)
  ## The set-sign arm is written with SUBTRACTION ONLY (MAX - ((MAX - x) - 2^63)
  ## equals x + 2^63 for every x < 2^63), so a body with no integer operand
  ## carries no `+` node and the renderer never enters the integer overflow
  ## precondition channel. Unsigned less-than, linear subtraction and
  ## if-then-else only, so the rendered obligation stays inside the closed
  ## omega template family.
  let bvT = irTypeBitVec64()
  let magClearSign = rustF64ClearSignExpr(magnitude)
  let magSetSign = rustF64SetSignExpr(magnitude)
  let ySignClear = rustF64SignBitClearExpr(sign)
  IRExpr(typ: bvT, kind: irIf, ifCond: ySignClear,
    ifThen: magClearSign, ifElse: magSetSign)

func rustF64SignumExpr*(x: IRExpr): IRExpr {.raises: [].} =
  ## Exact Rust `f64::signum` (v1.25, issue #984) over the width-64
  ## bit-pattern token `x`: a NaN operand yields the canonical quiet NaN
  ## 0x7FF8000000000000 and every other token yields copysign(1.0, x), i.e.
  ## +1.0 (0x3FF0000000000000) when the sign bit is clear and -1.0
  ## (0xBFF0000000000000) when it is set. Measured against the compiler's own
  ## signum for +0.0, -0.0, +/-1.0, +/-infinity and NaN/sNaN payloads.
  ## Unsigned less-than, subtraction and if-then-else only, so the rendered
  ## obligation stays inside the closed omega template family.
  let bvT = irTypeBitVec64()
  let nanBits = irLit(cast[int64](0x7FF8000000000000'u64))
  let oneBits = irLit(cast[int64](0x3FF0000000000000'u64))
  IRExpr(typ: bvT, kind: irIf, ifCond: rustF64IsNanPredicate(x),
    ifThen: nanBits, ifElse: rustF64CopySignExpr(oneBits, x))

func rustF64NegExpr*(x: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 sign flip (v1.26, issue #984): flip the sign bit
  ## (bit 63) of the width-64 bit-pattern token `x` and keep every other bit:
  ##   signClear(x) = x < 0x8000000000000000
  ##   setSign(x)   = if signClear(x) then MAX - ((MAX - x) - 0x8000000000000000)
  ##                  else x            (MAX = 2^64 - 1)
  ##   clearSign(x) = if signClear(x) then x else x - 0x8000000000000000
  ##   neg(x)       = if signClear(x) then setSign(x) else clearSign(x)
  ## The set-sign arm is subtraction-only (MAX - ((MAX - x) - 2^63) = x + 2^63
  ## for x < 2^63), so a float-only body carries no `+` node and the renderer
  ## never enters the integer overflow precondition channel. Unsigned
  ## less-than, linear subtraction and if-then-else only, so the rendered
  ## obligation stays inside the closed omega template family. -0.0 maps to
  ## +0.0 and back; NaN payloads keep their bits with the sign flipped.
  let bvT = irTypeBitVec64()
  IRExpr(typ: bvT, kind: irIf, ifCond: rustF64SignBitClearExpr(x),
    ifThen: rustF64SetSignExpr(x), ifElse: rustF64ClearSignExpr(x))

func rustF64IsNormalPredicate*(x: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 normal-number predicate over the bit-pattern
  ## token `x`: TRUE iff exponent bits 52..62 are neither all zeros nor all
  ## ones. Comparison nodes carry typ Bool explicitly.
  let boolT = irTypeBool()
  let finite = rustF64IsFinitePredicate(x)
  let tinyPos = IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
    binRhs: irLit(cast[int64](RustF64SubnormalLo)))
  let tinyNeg = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: rustF64SignBitSetExpr(x),
    binRhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x,
      binRhs: irLitU64(RustF64NegSubnormalHi)))
  let allZeroExp = IRExpr(typ: boolT, kind: irBinOp, binOp: boOr,
    binLhs: tinyPos, binRhs: tinyNeg)
  IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd, binLhs: finite,
    binRhs: IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
      unaryArg: allZeroExp))

func rustF64EqPredicate*(a, b: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 equality predicate (v1.12, issue #984) over two
  ## width-64 bit-pattern tokens `a` and `b`. Comparison nodes carry typ Bool
  ## explicitly, so the SMT encoder reads the and/or operands as Bool and
  ## emits and/or, never bvand/bvor.
  let boolT = irTypeBool()
  let ltAB = IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU,
    binLhs: a, binRhs: b)
  let ltBA = IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU,
    binLhs: b, binRhs: a)
  let sameBits = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
      unaryArg: ltAB),
    binRhs: IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
      unaryArg: ltBA))
  let aZero = rustF64IsZeroExpr(a)
  let bZero = rustF64IsZeroExpr(b)
  let notNanA = IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
    unaryArg: rustF64IsNanPredicate(a))
  let notNanB = IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
    unaryArg: rustF64IsNanPredicate(b))
  IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
      binLhs: notNanA, binRhs: notNanB),
    binRhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boOr,
      binLhs: sameBits,
      binRhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
        binLhs: aZero, binRhs: bZero)))

# IEEE-754 binary64 ordering (v1.15, issue #984) over two width-64 bit-pattern
# tokens. The closed spec grammar admits `<`/`<=`/`>`/`>=` (v1.15); v1.17
# admits the measured body BinaryOp Lt/Le/Gt/Ge on two f64 operands as well
# (Gt/Ge swap the operands). Every other body ordering form stays fail-closed.
#   sign(z) = not (z < 0x8000000000000000)        (bit 63 set)
#   zero(z) = z < 1 or (sign(z) and z < 0x8000000000000001)
#   ltIEEE(a, b) = notNaN(a) and notNaN(b) and not bothZero and
#       ((sign(a) and not sign(b))
#        or (sign(a) and sign(b) and bits(b) < bits(a) unsigned)
#        or (not sign(a) and not sign(b) and bits(a) < bits(b) unsigned))
# TRUE iff neither operand is NaN, the operands are not both zeros, and either
# a is negative while b is not, or both are negative and b has the smaller
# unsigned magnitude pattern (negative magnitude order is reversed), or both
# are non-negative and a has the smaller unsigned pattern. So -0.0 and +0.0
# are equal (never less), NaN operands are always false, +-infinity order as
# expected, and every finite pair follows the IEEE-754 magnitude order. Only
# unsigned less-than, boolean connectives and linear integer arithmetic are
# used (closed omega template family).
func rustF64LtPredicate*(a, b: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 less-than predicate over the bit-pattern tokens
  ## `a` and `b`. Comparison nodes carry typ Bool explicitly, so the SMT
  ## encoder reads the and/or/not operands as Bool and emits and/or/not,
  ## never bvand/bvor.
  let boolT = irTypeBool()
  let ltASign = rustF64SignBitClearExpr(a)
  let ltBSign = rustF64SignBitClearExpr(b)
  let signA = rustF64SignBitSetExpr(a)
  let signB = rustF64SignBitSetExpr(b)
  let aZero = rustF64IsZeroExpr(a)
  let bZero = rustF64IsZeroExpr(b)
  let notBothZero = IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
    unaryArg: IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
      binLhs: aZero, binRhs: bZero))
  let negVsNonNeg = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: signA, binRhs: ltBSign)
  let bothNegCmp = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
      binLhs: signA, binRhs: signB),
    binRhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU,
      binLhs: b, binRhs: a))
  let bothNonNegCmp = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
      binLhs: ltASign, binRhs: ltBSign),
    binRhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU,
      binLhs: a, binRhs: b))
  let rawOrder = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: notBothZero,
    binRhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boOr,
      binLhs: negVsNonNeg,
      binRhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boOr,
        binLhs: bothNegCmp, binRhs: bothNonNegCmp)))
  IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
      binLhs: IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
        unaryArg: rustF64IsNanPredicate(a)),
      binRhs: IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
        unaryArg: rustF64IsNanPredicate(b))),
    binRhs: rawOrder)

func rustF64LePredicate*(a, b: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 less-or-equal predicate (v1.15, issue #984):
  ## TRUE iff `a < b` or `a == b` under IEEE-754. NaN operands make both
  ## disjuncts false, and the two signed zeros are equal. Reuses the exact
  ## bit-pattern predicates rustF64LtPredicate and rustF64EqPredicate.
  let boolT = irTypeBool()
  IRExpr(typ: boolT, kind: irBinOp, binOp: boOr,
    binLhs: rustF64LtPredicate(a, b),
    binRhs: rustF64EqPredicate(a, b))

func rustF64MaxExpr*(a, b: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 `f64::max(a, b)` (v1.27, issue #984) over the
  ## width-64 bit-pattern tokens `a` and `b`, matching the compiler's own
  ## `f64::max` measured over 81 operand pairs (including NaN and both zeros):
  ##   - one NaN operand yields the other operand;
  ##   - both NaN operands yield the FIRST operand (a);
  ##   - otherwise: `if b < a then a else b` (an ordered tie yields b, which
  ##     for +0.0/-0.0 means the second operand's sign is kept).
  ## Reuses rustF64IsNanPredicate and rustF64LtPredicate, so unsigned
  ## less-than, boolean connectives, linear arithmetic and if-then-else only
  ## (closed omega template family).
  let bvT = irTypeBitVec64()
  let bNan = rustF64IsNanPredicate(b)
  let aNan = rustF64IsNanPredicate(a)
  let bLtA = rustF64LtPredicate(b, a)
  let ordered = IRExpr(typ: bvT, kind: irIf, ifCond: bLtA, ifThen: a,
    ifElse: b)
  IRExpr(typ: bvT, kind: irIf, ifCond: bNan, ifThen: a,
    ifElse: IRExpr(typ: bvT, kind: irIf, ifCond: aNan, ifThen: b,
      ifElse: ordered))

func rustF64MinExpr*(a, b: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 `f64::min(a, b)` (v1.27, issue #984) over the
  ## width-64 bit-pattern tokens `a` and `b`, matching the compiler's own
  ## `f64::min` measured over 81 operand pairs (including NaN and both zeros):
  ##   - one NaN operand yields the other operand;
  ##   - both NaN operands yield the FIRST operand (a);
  ##   - otherwise: `if a < b then a else b` (an ordered tie yields b, which
  ##     for +0.0/-0.0 means the second operand's sign is kept).
  ## Reuses rustF64IsNanPredicate and rustF64LtPredicate, so unsigned
  ## less-than, boolean connectives, linear arithmetic and if-then-else only
  ## (closed omega template family).
  let bvT = irTypeBitVec64()
  let bNan = rustF64IsNanPredicate(b)
  let aNan = rustF64IsNanPredicate(a)
  let aLtB = rustF64LtPredicate(a, b)
  let ordered = IRExpr(typ: bvT, kind: irIf, ifCond: aLtB, ifThen: a,
    ifElse: b)
  IRExpr(typ: bvT, kind: irIf, ifCond: bNan, ifThen: a,
    ifElse: IRExpr(typ: bvT, kind: irIf, ifCond: aNan, ifThen: b,
      ifElse: ordered))

func rustF64ClampExpr*(x, lo, hi: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 `f64::clamp(x, lo, hi)` (v1.30, issue #984) over
  ## the width-64 bit-pattern tokens, matching the compiler's own clamp
  ## measured over `+0.0`, `-0.0`, `+/-1.0`, both infinities and a NaN payload
  ## with the range [-1.0, 1.0]:
  ##   clamp(x, lo, hi) = if x < lo then lo else if hi < x then hi else x
  ## A NaN x yields x itself (both comparisons are false). Reuses the v1.17
  ## rustF64LtPredicate, so unsigned less-than, boolean connectives, linear
  ## arithmetic and if-then-else only (closed omega template family).
  let bvT = irTypeBitVec64()
  let xBelow = rustF64LtPredicate(x, lo)
  let xAbove = rustF64LtPredicate(hi, x)
  IRExpr(typ: bvT, kind: irIf, ifCond: xBelow, ifThen: lo,
    ifElse: IRExpr(typ: bvT, kind: irIf, ifCond: xAbove, ifThen: hi,
      ifElse: x))

func rustF64NextUpExpr*(x: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 `f64::next_up(x)` (v1.28, issue #984) over the
  ## width-64 bit-pattern token `x`, matching the compiler's own next_up
  ## measured over zeroes, subnormals, normals, infinity and NaN payloads:
  ##   - a NaN token or +infinity (0x7FF0000000000000) yields x itself;
  ##   - both zero tokens (+0.0 and -0.0) yield the smallest positive subnormal
  ##     (0x0000000000000001);
  ##   - a positive token (sign bit clear) steps up: x + 1;
  ##   - a negative token (sign bit set) steps down: x - 1.
  ## Written with subtraction only on the negative half and the set-sign
  ## subtraction form on the positive half, so a float-only body carries no
  ## `+` node and the renderer never enters the integer overflow precondition
  ## channel. Unsigned less-than, linear subtraction and if-then-else only
  ## (closed omega template family).
  let boolT = irTypeBool()
  let bvT = irTypeBitVec64()
  let posInfBits = irLit(cast[int64](RustF64PosExpAllOnesLo))
  let tinyBits = irLit(1)
  let xNan = rustF64IsNanPredicate(x)
  let xPosInf = IRExpr(typ: boolT, kind: irBinOp, binOp: boEq, binLhs: x,
    binRhs: posInfBits)
  let xSignClear = rustF64SignBitClearExpr(x)
  let xZero = rustF64IsZeroExpr(x)
  # positive step: x + 1 = MAX - ((MAX - x) - 1)  (subtraction only)
  let xPlusOne = rustF64StepPlusOneExpr(x)
  let xMinusOne = rustF64StepMinusOneExpr(x)
  let stepped = IRExpr(typ: bvT, kind: irIf, ifCond: xSignClear,
    ifThen: xPlusOne, ifElse: xMinusOne)
  let zeroStep = IRExpr(typ: bvT, kind: irIf, ifCond: xZero, ifThen: tinyBits,
    ifElse: stepped)
  let keep = IRExpr(typ: boolT, kind: irBinOp, binOp: boOr, binLhs: xNan,
    binRhs: xPosInf)
  IRExpr(typ: bvT, kind: irIf, ifCond: keep, ifThen: x, ifElse: zeroStep)

func rustF64NextDownExpr*(x: IRExpr): IRExpr {.raises: [].} =
  ## Exact IEEE-754 binary64 `f64::next_down(x)` (v1.28, issue #984) over the
  ## width-64 bit-pattern token `x`, matching the compiler's own next_down
  ## measured over zeroes, subnormals, normals, infinity and NaN payloads:
  ##   - a NaN token or -infinity (0xFFF0000000000000) yields x itself;
  ##   - both zero tokens (+0.0 and -0.0) yield the smallest negative subnormal
  ##     (0x8000000000000001);
  ##   - a positive token (sign bit clear) steps down: x - 1;
  ##   - a negative token (sign bit set) steps up: x + 1 (subtraction-only
  ##     form MAX - ((MAX - x) - 1)).
  ## Unsigned less-than, linear subtraction and if-then-else only (closed
  ## omega template family).
  let boolT = irTypeBool()
  let bvT = irTypeBitVec64()
  let negInfBits = irLitU64(RustF64NegExpAllOnesLo)
  let negTinyBits = irLitU64(RustF64ZeroHigh)
  let tinyBits = irLit(1)
  let xNan = rustF64IsNanPredicate(x)
  let xNegInf = IRExpr(typ: boolT, kind: irBinOp, binOp: boEq, binLhs: x,
    binRhs: negInfBits)
  let xSignClear = rustF64SignBitClearExpr(x)
  let xZero = rustF64IsZeroExpr(x)
  # negative step up: x + 1 = MAX - ((MAX - x) - 1)  (subtraction only)
  let xPlusOne = rustF64StepPlusOneExpr(x)
  let xMinusOne = rustF64StepMinusOneExpr(x)
  let stepped = IRExpr(typ: bvT, kind: irIf, ifCond: xSignClear,
    ifThen: xMinusOne, ifElse: xPlusOne)
  let zeroStep = IRExpr(typ: bvT, kind: irIf, ifCond: xZero,
    ifThen: negTinyBits, ifElse: stepped)
  let keep = IRExpr(typ: boolT, kind: irBinOp, binOp: boOr, binLhs: xNan,
    binRhs: xNegInf)
  IRExpr(typ: bvT, kind: irIf, ifCond: keep, ifThen: x, ifElse: zeroStep)

func operandExpr(env: RustTypeEnv; op: RustOperand): tuple[ok: bool, expr: IRExpr, ty: RustType, err: string] {.raises: [].} =
  ## Operand → IR. Copy and Move are reads of the same value: memory
  ## discipline (borrow/drop order) has NO IR image — both legs decode them
  ## to the identical irVar (documented closed decision, not a default).
  case op.kind
  of ropCopy, ropMove:
    let (found, ty) = envLookup(env, op.place)
    if not found:
      return (false, nil, ty, "reference to unbound place '" & op.place & "'")
    if ty.kind == rtyArray:
      return (false, nil, ty, "array operand use is outside the closed " &
        "v2.24 signature-only slice")
    (true, irVarRust(op.place, rustIrType(ty)), ty, "")
  of ropConstant:
    ## The disjoint two-part literal split (rust_canonical u64DomainLow): the
    ## u64-domain carrier [2^63, 2^64−1] rides litU64, the signed carrier
    ## [−2^63, 2^63−1] rides litVal — the Lean extractor decodes the identical
    ## split, so byte agreement requires the same IR image here. v1.7 opaque
    ## handle kinds never carry a constant value (fail-closed, both legs).
    ## v1.21 (issue #984): the f64 bit-pattern token DOES carry a constant -
    ## its EXACT binary64 bit pattern in the same two-part literal form; the
    ## IR image is the token value itself (the IR representation of f64 IS the
    ## width-64 bit pattern).
    if not isScalarRustType(op.ty) and op.ty.kind != rtyFloat:
      return (false, nil, op.ty, "constant operand with non-scalar type " &
              $op.ty.kind & " is outside the closed grammar")
    (true, if op.valueU64 != 0'u64: irLitU64(op.valueU64)
           else: irLitRust(op.value), op.ty, "")

func asBoolProp(e: IRExpr; ty: RustType; isProp: bool): IRExpr {.raises: [].} =
  ## Coerce a bool-typed VALUE (Int 0/1) to a Prop (`e = 1`). A node that is
  ## already a Prop (comparison / boolean combinator) passes through. This is
  ## the single coercion rule both INV-4 legs implement.
  if ty.kind == rtyBool and not isProp:
    irBinOpRust(boEq, e, irLitRust(1))
  else:
    e

func f64BinaryOpFormExpr(form: RustBinOpForm; a, b: IRExpr):
    tuple[ok: bool, expr: IRExpr] {.raises: [].} =
  ## v1.12/v1.17/v1.32 (issue #984): the f64 BinaryOp form map over the
  ## width-64 bit-pattern tokens. Eq -> rustF64EqPredicate; Ne -> its
  ## negation (v1.32: IEEE-754 inequality, true iff the operands are not
  ## IEEE-equal, so a NaN pair is unequal and +0.0 == -0.0); Lt/Le -> the
  ## ordering predicates; Gt/Ge -> the swapped ordering predicates. The
  ## boolean forms (And/Or) are not f64 comparisons and return ok=false.
  case form
  of rboEq: (true, rustF64EqPredicate(a, b))
  of rboNe: (true, irNot(rustF64EqPredicate(a, b)))
  of rboLt: (true, rustF64LtPredicate(a, b))
  of rboLe: (true, rustF64LePredicate(a, b))
  of rboGt: (true, rustF64LtPredicate(b, a))
  of rboGe: (true, rustF64LePredicate(b, a))
  of rboAnd, rboOr, rboAdd, rboSub: (false, nil)

func rustDiscriminantHandleEq(form: RustBinOpForm; l, r: RustExprIr): bool {.
    raises: [].} =
  ## issue #977 (typed shared ref): identity equality between a typed reference handle
  ## (`rtyRef`, shared `&T` or mutable `&mut T`) and a scalar integer
  ## discriminant literal (the enum-tag read: the tag place compared against
  ## the variant tag constant u8/u32/u64/usize). The handle value is the
  ## opaque discriminant token, NOT an address: the comparison is the same
  ## token equality the legacy erased-u64 `&self` shape used, now carrying
  ## the structural referent tag. Admitted pairings (form Eq only):
  ##   - a handle operand (rtyRef irVar) against a scalar integer literal
  ##     (rtyInt irLit); or
  ##   - two handles of the same kind AND tag (the v1.7 sameRustSort rule).
  ## Every other non-scalar pairing fails closed.
  if form != rboEq: return false
  if sameRustSort(l.ty, r.ty):
    return true
  let lHandle = l.ty.kind == rtyRef and l.expr.kind == irVar
  let rHandle = r.ty.kind == rtyRef and r.expr.kind == irVar
  let lIntLit = l.ty.kind == rtyInt and l.expr.kind == irLit
  let rIntLit = r.ty.kind == rtyInt and r.expr.kind == irLit
  (lHandle and rIntLit) or (rHandle and lIntLit)

func combineBinaryOp(form: RustBinOpForm; l, r: RustExprIr): RustExprIr {.
    raises: [].} =
  ## BinaryOp forms over already-evaluated operands. Scalar pairs admit Eq
  ## and Lt; opaque handles admit ONLY identity Eq between the same sort
  ## (ordering stays scalar-only); f64 pairs admit Eq and (v1.46, issue #984)
  ## Lt, lowered to the IEEE-754 binary64 equality / less-than predicates
  ## (v1.12: NaN unequal to everything including itself, +0.0 == -0.0; v1.46:
  ## NaN operands make Lt false). The v1.17 ordering forms Le/Gt/Ge are
  ## admitted as the measured straight-line BinaryOp rvalue shape
  ## (rrvBinaryOp, rvalueExpr) and (v1.47, issue #984) inside a collapsed
  ## expression tree on two f64 operands, lowered to the same IEEE-754
  ## predicates (Gt/Ge swap operands; Ne is the negated equality predicate);
  ## inside a collapsed expression tree on non-f64 operands they stay
  ## fail-closed on both INV-4 legs.
  case form
  of rboEq, rboLt:
    if l.ty.kind == rtyFloat and r.ty.kind == rtyFloat:
      if form == rboEq:
        return (true, rustF64EqPredicate(l.expr, r.expr), rustBoolType(), true,
                "")
      return (true, rustF64LtPredicate(l.expr, r.expr), rustBoolType(), true,
              "")
    if not isScalarRustType(l.ty) or not isScalarRustType(r.ty):
      if not rustDiscriminantHandleEq(form, l, r):
        return (false, nil, rustBoolType(), true,
                "non-scalar handle comparison outside the closed grammar")
    let op = if form == rboEq: boEq else: boLt
    (true, irBinOpRust(op, l.expr, r.expr), rustBoolType(), true, "")
  of rboAnd, rboOr:
    let op = if form == rboAnd: boAnd else: boOr
    let lp = asBoolProp(l.expr, l.ty, l.isProp)
    let rp = asBoolProp(r.expr, r.ty, r.isProp)
    (true, irBinOpRust(op, lp, rp), rustBoolType(), true, "")
  of rboAdd, rboSub:
    ## v1.87 (issue #985): the checked-add / checked-sub RESULT VALUE inside
    ## the collapsed expression tree (the measured loop-body `i = i + 1`
    ## AddChecked Field-0 extraction and the structural-recursion `n - 1`
    ## SubChecked Field-0 extraction). Two scalar integer operands only
    ## (f64 arithmetic stays fail-closed on both INV-4 legs); the overflow
    ## edge is the tool-layer failureMode fact, exactly like the straight-line
    ## rrvAddChecked path, and the value path is plain boAdd / boSub.
    if l.ty.kind != rtyInt or r.ty.kind != rtyInt:
      return (false, nil, l.ty, false,
              "checked add/sub result value on non-integer operands " &
              $l.ty.kind & "/" & $r.ty.kind & " outside the closed grammar")
    let op = if form == rboAdd: boAdd else: boSub
    (true, irBinOpRust(op, l.expr, r.expr), l.ty, false, "")
  of rboLe, rboGt, rboGe, rboNe:
    ## v1.47 (issue #984): f64 pairs admit the collapsed-tree ordering and
    ## inequality forms Le/Gt/Ge/Ne, lowered to the SAME IEEE-754 predicates
    ## the v1.15/v1.17/v1.32 straight-line forms use (Gt/Ge swap operands;
    ## Ne is the negated IEEE equality predicate).
    ## v1.91 (issue #985): scalar INTEGER pairs admit the collapsed-tree
    ## inequality `Ne` (the measured loop guard `i != needle`), lowered to
    ## the negated integer equality `not (l = r)`. Ordering on integers
    ## stays fail-closed on both INV-4 legs.
    if l.ty.kind == rtyInt and r.ty.kind == rtyInt and form == rboNe:
      return (true, irNot(irBinOpRust(boEq, l.expr, r.expr)), rustBoolType(),
              true, "")
    if l.ty.kind == rtyFloat and r.ty.kind == rtyFloat:
      case form
      of rboLe:
        return (true, rustF64LePredicate(l.expr, r.expr), rustBoolType(), true,
                "")
      of rboGt:
        return (true, rustF64LtPredicate(r.expr, l.expr), rustBoolType(), true,
                "")
      of rboGe:
        return (true, rustF64LePredicate(r.expr, l.expr), rustBoolType(), true,
                "")
      else:
        return (true, irNot(rustF64EqPredicate(l.expr, r.expr)), rustBoolType(),
                true, "")
    (false, nil, rustBoolType(), true,
     "ordering or inequality form " & $form &
     " inside a collapsed expression tree outside the closed grammar")

func collapsedF64NegArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].}
func collapsedF64AbsArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].}
func collapsedF64NextUpArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].}
func collapsedF64NextDownArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].}
func collapsedF64SignumArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].}
func collapsedF64NegCallArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].}
func collapsedF64CopySignArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].}
func collapsedF64MaxArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].}
func collapsedF64MinMaxArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].}
func collapsedF64ClampArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].}
func collapsedF64CallArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].}
func collapsedF64PredArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].}
func collapsedLoopArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].}
func collapsedRecCallArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].}
func collapsedLoopOrRecArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].}

func exprToIr(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].} =
  ## Collapsed expression tree → IR. `isProp` distinguishes a Prop-valued
  ## bool node (comparison/combinator) from a bool VALUE (operand/ite, Int
  ## 0/1). The distinction is what makes the coercion explicit and identical
  ## on both legs.
  if e == nil:
    return (false, nil, rustBoolType(), false, "nil expression node")
  case e.kind
  of rexOperand:
    let o = operandExpr(env, e.operand)
    if not o.ok:
      return (false, nil, o.ty, false, o.err)
    (true, o.expr, o.ty, false, "")
  of rexBinaryOp:
    let l = exprToIr(env, e.lhs)
    if not l.ok: return l
    let r = exprToIr(env, e.rhs)
    if not r.ok: return r
    combineBinaryOp(e.form, l, r)
  of rexIte:
    let c = exprToIr(env, e.cond)
    if not c.ok: return c
    let t = exprToIr(env, e.thenExpr)
    if not t.ok: return t
    let el = exprToIr(env, e.elseExpr)
    if not el.ok: return el
    if c.ty.kind != rtyBool:
      return (false, nil, t.ty, false, "ite condition is not bool-typed")
    if not sameRustSort(t.ty, el.ty):
      return (false, nil, t.ty, false, "ite branch type mismatch")
    let cond = asBoolProp(c.expr, c.ty, c.isProp)
    # Bool branches are VALUES (0/1); int branches are values. A Prop branch
    # is coerced to its 0/1 value so the ite stays single-sorted.
    let tv = if t.ty.kind == rtyBool and t.isProp:
               IRExpr(kind: irIf, ifCond: t.expr, ifThen: irLitRust(1),
                      ifElse: irLitRust(0), typ: irTypeBitVec64())
             else: t.expr
    let ev = if el.ty.kind == rtyBool and el.isProp:
               IRExpr(kind: irIf, ifCond: el.expr, ifThen: irLitRust(1),
                      ifElse: irLitRust(0), typ: irTypeBitVec64())
             else: el.expr
    (true, IRExpr(kind: irIf, ifCond: cond, ifThen: tv, ifElse: ev,
                  typ: tv.typ), t.ty, false, "")
  of rexNot:
    ## v1.48 (issue #984): collapsed-tree boolean negation. A Prop-valued
    ## operand negates in Prop form (`irNot`, so the bool return embedding
    ## yields the same `ite(prop, 1, 0)` value the spec post lowers to); a
    ## bool VALUE operand uses the v1.34 value complement `1 - value`
    ## (subtraction only, closed omega template family). Both results are
    ## bool typed, mirroring the Lean leg's `RExpr.not_` arm.
    let inner = exprToIr(env, e.notArg)
    if not inner.ok: return inner
    if inner.ty.kind != rtyBool:
      return (false, nil, rustBoolType(), false,
              "collapsed boolean not on non-bool operand " &
              $inner.ty.kind & " outside the closed grammar")
    if inner.isProp:
      return (true, irNot(inner.expr), rustBoolType(), true, "")
    (true, irBinOpRust(boSub, irLitRust(1), inner.expr), rustBoolType(), false,
     "")
  of rexIsFinite, rexIsNan, rexIsInfinite, rexIsSignNegative,
     rexIsSignPositive, rexIsNormal, rexIsSubnormal:
    return collapsedF64PredArm(env, e)
  of rexF64Neg: return collapsedF64NegArm(env, e)
  of rexF64Abs: return collapsedF64AbsArm(env, e)
  of rexF64NextUp: return collapsedF64NextUpArm(env, e)
  of rexF64NextDown: return collapsedF64NextDownArm(env, e)
  of rexF64Signum: return collapsedF64SignumArm(env, e)
  of rexF64NegCall: return collapsedF64NegCallArm(env, e)
  of rexF64CopySign: return collapsedF64CopySignArm(env, e)
  of rexF64Max, rexF64Min, rexF64Clamp: return collapsedF64CallArm(env, e)
  of rexLoop, rexRecCall: return collapsedLoopOrRecArm(env, e)

func collapsedLoopOrRecArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.
    raises: [].} =
  ## v1.91 (issue #985): shared dispatch for the two collapsed control-flow
  ## arms (bounded loop and structural self-call) so exprToIr keeps one arm.
  if e.kind == rexLoop:
    return collapsedLoopArm(env, e)
  collapsedRecCallArm(env, e)

func collapsedLoopArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].} =
  ## v1.87 (issue #985): collapsed-tree bounded loop. The loop state variables
  ## are Int-sorted (width-uniform lifting), every init / next / guard must
  ## evaluate in the enclosing environment, the guard must be bool, and the
  ## loop lowers to the EXISTING irLoop node (lkWhile, loopCond = guard,
  ## loopStep = nil, loopInvariants = @[], loopVariant = nil, loopBody = the
  ## per-variable transition results as an irLet chain ending in the LAST
  ## variable's next expression). The result is the state variable at
  ## loopResultIdx (the last variable in the measured shape). Limits: the
  ## fuel ranking and the loop invariant are NOT carried by the rvalue; the
  ## renderer requires the sidecar loop contract. Mirrors the Lean leg's
  ## RExpr.loop_ arm (same IR shape, same field order, same result variable).
  if e.loopVars.len == 0 or e.loopVars.len != e.loopInits.len or
      e.loopVars.len != e.loopNext.len or
      e.loopResultIdx < 0 or e.loopResultIdx >= e.loopVars.len:
    return (false, nil, rustU8Type(), false,
            "collapsed loop state shape is inconsistent")
  var nextEnv = env
  for i, v in e.loopVars:
    nextEnv.add((name: v, ty: e.loopVarTys[i]))
  let g = exprToIr(nextEnv, e.loopGuard)
  if not g.ok: return g
  if g.ty.kind != rtyBool:
    return (false, nil, rustU8Type(), false,
            "collapsed loop guard is not bool-typed")
  var inits: seq[IRExpr] = @[]
  for x in e.loopInits:
    let v = exprToIr(env, x)
    if not v.ok: return v
    if v.ty.kind != rtyInt:
      return (false, nil, rustU8Type(), false,
              "collapsed loop init is not integer-typed")
    inits.add(v.expr)
  var nexts: seq[IRExpr] = @[]
  for x in e.loopNext:
    let v = exprToIr(nextEnv, x)
    if not v.ok: return v
    if v.ty.kind != rtyInt:
      return (false, nil, rustU8Type(), false,
              "collapsed loop transition is not integer-typed")
    nexts.add(v.expr)
  let stateTy = e.loopVarTys[e.loopResultIdx]
  var body = nexts[nexts.len - 1]
  for i in countdown(nexts.len - 2, 0):
    body = IRExpr(kind: irLet, letName: e.loopVars[i], letVal: nexts[i],
                  letBody: body, isCompileTime: false, typ: body.typ)
  let loopNode = IRExpr(kind: irLoop, typ: rustIrType(stateTy),
                        loopKind: lkWhile, loopVars: e.loopVars,
                        loopInits: inits, loopCond: g.expr, loopStep: nil,
                        loopBody: body, loopInvariants: @[],
                        loopVariant: nil)
  (true, loopNode, stateTy, false, "")

func collapsedRecCallArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].} =
  ## v1.87 (issue #985): collapsed-tree structural self-recursive call. Each
  ## argument must evaluate to an integer-typed expression; the result is the
  ## EXISTING irRecCall node (recArgs in parameter order). Mirrors the Lean
  ## leg's RExpr.recCall_ arm byte-for-byte (same argument order, same node).
  if e.recArgExprs.len == 0 or e.recMeasureParam < 0 or
      e.recMeasureParam >= e.recArgExprs.len:
    return (false, nil, rustU8Type(), false,
            "collapsed recursive call measure index is out of range")
  var args: seq[IRExpr] = @[]
  var ty = rustU8Type()
  for a in e.recArgExprs:
    let v = exprToIr(env, a)
    if not v.ok: return v
    if v.ty.kind != rtyInt:
      return (false, nil, v.ty, false,
              "collapsed recursive call argument is not integer-typed")
    args.add(v.expr)
    ty = v.ty
  (true, IRExpr(kind: irRecCall, recArgs: args, typ: rustIrType(ty)), ty,
   false, "")

func collapsedF64CallArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].} =
  ## v1.65-v1.67 (issue #984): the shared dispatch for the collapsed-tree
  ## f64 Call arms (max, min, clamp) so exprToIr stays inside the
  ## effective-SLOC limit.
  if e.kind == rexF64Clamp:
    return collapsedF64ClampArm(env, e)
  collapsedF64MinMaxArm(env, e)

func collapsedF64ClampArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].} =
  ## v1.67 (issue #984): collapsed-tree f64::clamp Call returning into the
  ## return place (`if x.is_finite() { x.clamp(0.0, 1.0) } else { x }`). All
  ## three operands must be f64-typed; the result is the v1.30
  ## `rustF64ClampExpr(x, lo, hi)` expression, mirroring the Lean leg's
  ## `RExpr.f64Clamp_` arm and the straight-line rrvF64Clamp lowering.
  let x = exprToIr(env, e.clampXArg)
  if not x.ok: return x
  if x.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(), false,
            "collapsed f64 clamp value on non-f64 operand " &
            $x.ty.kind & " outside the closed grammar")
  let lo = exprToIr(env, e.clampLoArg)
  if not lo.ok: return lo
  if lo.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(), false,
            "collapsed f64 clamp lo on non-f64 operand " &
            $lo.ty.kind & " outside the closed grammar")
  let hi = exprToIr(env, e.clampHiArg)
  if not hi.ok: return hi
  if hi.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(), false,
            "collapsed f64 clamp hi on non-f64 operand " &
            $hi.ty.kind & " outside the closed grammar")
  (true, rustF64ClampExpr(x.expr, lo.expr, hi.expr), rustF64Type(), false, "")

func collapsedF64MinMaxArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].} =
  ## v1.65/v1.66 (issue #984): collapsed-tree f64::max / f64::min Call
  ## returning into the return place (`if x.is_finite() { x.max(0.5) } else
  ## { x }` / `x.min(0.5)`). Both operands must be f64-typed; the result is
  ## the v1.27 bit-pattern maximum / minimum `rustF64MaxExpr` /
  ## `rustF64MinExpr`, mirroring the Lean leg's `RExpr.f64Max_` /
  ## `RExpr.f64Min_` arms and the straight-line rrvF64Max / rrvF64Min
  ## lowering. Shares one arm so exprToIr stays inside the effective-SLOC
  ## limit.
  let isMax = e.kind == rexF64Max
  let name = if isMax: "max" else: "min"
  let lhsArg = if isMax: e.maxLhsArg else: e.minLhsArg
  let rhsArg = if isMax: e.maxRhsArg else: e.minRhsArg
  let lhs = exprToIr(env, lhsArg)
  if not lhs.ok: return lhs
  if lhs.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(), false,
            "collapsed f64 " & name & " lhs on non-f64 operand " &
            $lhs.ty.kind & " outside the closed grammar")
  let rhs = exprToIr(env, rhsArg)
  if not rhs.ok: return rhs
  if rhs.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(), false,
            "collapsed f64 " & name & " rhs on non-f64 operand " &
            $rhs.ty.kind & " outside the closed grammar")
  if isMax:
    return (true, rustF64MaxExpr(lhs.expr, rhs.expr), rustF64Type(), false, "")
  (true, rustF64MinExpr(lhs.expr, rhs.expr), rustF64Type(), false, "")

func collapsedF64MaxArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].} =
  ## v1.65 (issue #984): collapsed-tree f64::max Call returning into the
  ## return place (`if x.is_finite() { x.max(0.5) } else { x }`). Both
  ## operands must be f64-typed; the result is the v1.27 bit-pattern maximum
  ## `rustF64MaxExpr`, mirroring the Lean leg's `RExpr.f64Max_` arm and the
  ## straight-line rrvF64Max lowering.
  let lhs = exprToIr(env, e.maxLhsArg)
  if not lhs.ok: return lhs
  if lhs.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(), false,
            "collapsed f64 max lhs on non-f64 operand " &
            $lhs.ty.kind & " outside the closed grammar")
  let rhs = exprToIr(env, e.maxRhsArg)
  if not rhs.ok: return rhs
  if rhs.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(), false,
            "collapsed f64 max rhs on non-f64 operand " &
            $rhs.ty.kind & " outside the closed grammar")
  (true, rustF64MaxExpr(lhs.expr, rhs.expr), rustF64Type(), false, "")

func collapsedF64CopySignArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].} =
  ## v1.64 (issue #984): collapsed-tree f64::copysign Call returning into the
  ## return place (`if x.is_finite() { x.copysign(1.0) } else { x }`). Both
  ## operands must be f64-typed; the result is the v1.23 bit-pattern copysign
  ## `rustF64CopySignExpr`, mirroring the Lean leg's `RExpr.f64CopySign_` arm
  ## and the straight-line rrvF64CopySign lowering.
  let mag = exprToIr(env, e.copySignMagArg)
  if not mag.ok: return mag
  if mag.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(), false,
            "collapsed f64 copysign magnitude on non-f64 operand " &
            $mag.ty.kind & " outside the closed grammar")
  let sign = exprToIr(env, e.copySignSignArg)
  if not sign.ok: return sign
  if sign.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(), false,
            "collapsed f64 copysign sign on non-f64 operand " &
            $sign.ty.kind & " outside the closed grammar")
  (true, rustF64CopySignExpr(mag.expr, sign.expr), rustF64Type(), false, "")

func collapsedF64NegCallArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].} =
  ## v1.63 (issue #984): collapsed-tree `x.neg()` Neg trait-method Call
  ## returning into the return place (`if x.is_finite() { x.neg() } else
  ## { x }`). The operand must be f64-typed; the result is the v1.26
  ## bit-pattern sign flip `rustF64NegExpr`, mirroring the Lean leg's
  ## `RExpr.f64NegCall_` arm and the straight-line rrvF64Neg lowering.
  let inner = exprToIr(env, e.negCallArg)
  if not inner.ok: return inner
  if inner.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(), false,
            "collapsed f64 neg call on non-f64 operand " &
            $inner.ty.kind & " outside the closed grammar")
  (true, rustF64NegExpr(inner.expr), rustF64Type(), false, "")

func collapsedF64SignumArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].} =
  ## v1.62 (issue #984): collapsed-tree f64::signum Call returning into the
  ## return place (`if x.is_finite() { x.signum() } else { x }`). The operand
  ## must be f64-typed; the result is the v1.25 bit-pattern signum
  ## `rustF64SignumExpr`, mirroring the Lean leg's `RExpr.f64Signum_` arm and
  ## the straight-line rrvF64Signum lowering.
  let inner = exprToIr(env, e.signumArg)
  if not inner.ok: return inner
  if inner.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(), false,
            "collapsed f64 signum on non-f64 operand " &
            $inner.ty.kind & " outside the closed grammar")
  (true, rustF64SignumExpr(inner.expr), rustF64Type(), false, "")

func collapsedF64NextDownArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].} =
  ## v1.61 (issue #984): collapsed-tree f64::next_down Call returning into the
  ## return place (`if x.is_finite() { x.next_down() } else { x }`). The
  ## operand must be f64-typed; the result is the v1.28 bit-pattern nextDown
  ## `rustF64NextDownExpr`, mirroring the Lean leg's `RExpr.f64NextDown_` arm
  ## and the straight-line rrvF64NextDown lowering.
  let inner = exprToIr(env, e.nextDownArg)
  if not inner.ok: return inner
  if inner.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(), false,
            "collapsed f64 next_down on non-f64 operand " &
            $inner.ty.kind & " outside the closed grammar")
  (true, rustF64NextDownExpr(inner.expr), rustF64Type(), false, "")

func collapsedF64NextUpArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].} =
  ## v1.60 (issue #984): collapsed-tree f64::next_up Call returning into the
  ## return place (`if x.is_finite() { x.next_up() } else { x }`). The operand
  ## must be f64-typed; the result is the v1.28 bit-pattern nextUp
  ## `rustF64NextUpExpr`, mirroring the Lean leg's `RExpr.f64NextUp_` arm and
  ## the straight-line rrvF64NextUp lowering.
  let inner = exprToIr(env, e.nextUpArg)
  if not inner.ok: return inner
  if inner.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(), false,
            "collapsed f64 next_up on non-f64 operand " &
            $inner.ty.kind & " outside the closed grammar")
  (true, rustF64NextUpExpr(inner.expr), rustF64Type(), false, "")

func collapsedF64AbsArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].} =
  ## v1.59 (issue #984): collapsed-tree f64::abs Call returning into the
  ## return place (`if x.is_finite() { x.abs() } else { x }`). The operand
  ## must be f64-typed; the result is the v1.19 bit-pattern absolute value
  ## `rustF64AbsExpr`, mirroring the Lean leg's `RExpr.f64Abs_` arm and the
  ## straight-line rrvF64Abs lowering.
  let inner = exprToIr(env, e.absArg)
  if not inner.ok: return inner
  if inner.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(), false,
            "collapsed f64 abs on non-f64 operand " &
            $inner.ty.kind & " outside the closed grammar")
  (true, rustF64AbsExpr(inner.expr), rustF64Type(), false, "")

func collapsedF64PredArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.
    raises: [].} =
  ## v1.49 .. v1.57 (issue #984): collapsed-tree f64 predicate calls
  ## (is_finite / is_nan / is_infinite / is_sign_negative / is_sign_positive /
  ## is_normal / is_subnormal). The operand must be f64-typed; each result is
  ## the matching Prop-valued bool predicate, mirroring the Lean leg and the
  ## straight-line rrv* lowering.
  var arg: RustExpr
  var predName: string
  case e.kind
  of rexIsFinite:
    arg = e.isFiniteArg; predName = "is_finite"
  of rexIsNan:
    arg = e.isNanArg; predName = "is_nan"
  of rexIsInfinite:
    arg = e.isInfiniteArg; predName = "is_infinite"
  of rexIsSignNegative:
    arg = e.isSignNegativeArg; predName = "is_sign_negative"
  of rexIsSignPositive:
    arg = e.isSignPositiveArg; predName = "is_sign_positive"
  of rexIsNormal:
    arg = e.isNormalArg; predName = "is_normal"
  of rexIsSubnormal:
    arg = e.isSubnormalArg; predName = "is_subnormal"
  else:
    return (false, nil, rustBoolType(), false,
            "collapsed f64 predicate dispatch: unexpected expression kind")
  let inner = exprToIr(env, arg)
  if not inner.ok: return inner
  if inner.ty.kind != rtyFloat:
    return (false, nil, rustBoolType(), false,
            "collapsed f64 " & predName & " on non-f64 operand " &
            $inner.ty.kind & " outside the closed grammar")
  case e.kind
  of rexIsFinite:
    return (true, rustF64IsFinitePredicate(inner.expr), rustBoolType(), true, "")
  of rexIsNan:
    return (true, rustF64IsNanPredicate(inner.expr), rustBoolType(), true, "")
  of rexIsInfinite:
    return (true, rustF64IsInfinitePredicate(inner.expr), rustBoolType(), true, "")
  of rexIsSignNegative:
    return (true, rustF64IsSignNegativePredicate(inner.expr), rustBoolType(),
            true, "")
  of rexIsSignPositive:
    return (true, rustF64IsSignPositivePredicate(inner.expr), rustBoolType(),
            true, "")
  of rexIsNormal:
    return (true, rustF64IsNormalPredicate(inner.expr), rustBoolType(), true, "")
  else:
    return (true, rustF64IsSubnormalPredicate(inner.expr), rustBoolType(),
            true, "")

func collapsedF64NegArm(env: RustTypeEnv; e: RustExpr): RustExprIr {.raises: [].} =
  ## v1.58 (issue #984): collapsed-tree f64 negation (UnaryOp Neg(Wrap) on one
  ## f64-typed place). The operand must be f64-typed; the result is the v1.26
  ## bit-pattern sign flip `rustF64NegExpr`, mirroring the Lean leg's
  ## `RExpr.f64Neg_` arm and the straight-line rrvF64Neg lowering. Kept out of
  ## exprToIr to stay within the 150 effective-SLOC limit.
  let inner = exprToIr(env, e.negArg)
  if not inner.ok: return inner
  if inner.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(), false,
            "collapsed f64 neg on non-f64 operand " &
            $inner.ty.kind & " outside the closed grammar")
  (true, rustF64NegExpr(inner.expr), rustF64Type(), false, "")

func f64UnaryRvalueArm(env: RustTypeEnv; rv: RustRvalue):
    tuple[ok: bool, expr: IRExpr, ty: RustType, err: string] {.raises: [].} =
  ## v1.25/v1.26/v1.28 (issue #984): the shared one-f64-operand arm of
  ## rvalueExpr for rrvF64Signum ("signum" -> rustF64SignumExpr), rrvF64Neg
  ## ("neg" -> rustF64NegExpr), rrvF64NextUp ("next_up" -> rustF64NextUpExpr)
  ## and rrvF64NextDown ("next_down" -> rustF64NextDownExpr), kept out of the
  ## dispatcher to stay within the 150 effective-SLOC limit. The operand must
  ## be an rtyFloat place; the result is the matching f64 expression.
  let label = case rv.kind
    of rrvF64Signum: "signum"
    of rrvF64Neg: "neg"
    of rrvF64NextUp: "next_up"
    else: "next_down"
  let op = case rv.kind
    of rrvF64Signum: rv.signumOperand
    of rrvF64Neg: rv.negOperand
    of rrvF64NextUp: rv.nextUpOperand
    else: rv.nextDownOperand
  let o = operandExpr(env, op)
  if not o.ok: return o
  if o.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(),
            label & " on non-f64 operand " &
            $o.ty.kind & " outside the closed grammar")
  let e = case rv.kind
    of rrvF64Signum: rustF64SignumExpr(o.expr)
    of rrvF64Neg: rustF64NegExpr(o.expr)
    of rrvF64NextUp: rustF64NextUpExpr(o.expr)
    else: rustF64NextDownExpr(o.expr)
  (true, e, rustF64Type(), "")

func f64ClampRvalueArm(env: RustTypeEnv; rv: RustRvalue):
    tuple[ok: bool, expr: IRExpr, ty: RustType, err: string] {.raises: [].} =
  ## v1.30 (issue #984): the rrvF64Clamp arm of rvalueExpr. All three operands
  ## (x, lo, hi) must be rtyFloat places; the result is rustF64ClampExpr(x, lo,
  ## hi), f64. Kept out of the dispatcher to stay within the 150 effective-SLOC
  ## limit.
  let x = operandExpr(env, rv.clampLhsOperand)
  if not x.ok: return x
  if x.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(),
            "clamp lhs on non-f64 operand " &
            $x.ty.kind & " outside the closed grammar")
  let lo = operandExpr(env, rv.clampLoOperand)
  if not lo.ok: return lo
  if lo.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(),
            "clamp lo on non-f64 operand " &
            $lo.ty.kind & " outside the closed grammar")
  let hi = operandExpr(env, rv.clampHiOperand)
  if not hi.ok: return hi
  if hi.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(),
            "clamp hi on non-f64 operand " &
            $hi.ty.kind & " outside the closed grammar")
  (true, rustF64ClampExpr(x.expr, lo.expr, hi.expr), rustF64Type(), "")

func f64MinMaxRvalueArm(env: RustTypeEnv; rv: RustRvalue):
    tuple[ok: bool, expr: IRExpr, ty: RustType, err: string] {.raises: [].} =
  ## v1.27 (issue #984): the rrvF64Max / rrvF64Min arm of rvalueExpr. Both
  ## operands must be rtyFloat places; the result is rustF64MaxExpr(l, r) or
  ## rustF64MinExpr(l, r), f64. Kept out of the dispatcher to stay within the
  ## 150 effective-SLOC limit.
  let isMax = rv.kind == rrvF64Max
  let label = if isMax: "max" else: "min"
  let lhsOp = if isMax: rv.maxLhsOperand else: rv.minLhsOperand
  let rhsOp = if isMax: rv.maxRhsOperand else: rv.minRhsOperand
  let l = operandExpr(env, lhsOp)
  if not l.ok: return l
  if l.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(),
            label & " lhs on non-f64 operand " &
            $l.ty.kind & " outside the closed grammar")
  let r = operandExpr(env, rhsOp)
  if not r.ok: return r
  if r.ty.kind != rtyFloat:
    return (false, nil, rustF64Type(),
            label & " rhs on non-f64 operand " &
            $r.ty.kind & " outside the closed grammar")
  let e = if isMax: rustF64MaxExpr(l.expr, r.expr)
          else: rustF64MinExpr(l.expr, r.expr)
  (true, e, rustF64Type(), "")

func boolNotRvalueArm(env: RustTypeEnv; rv: RustRvalue):
    tuple[ok: bool, expr: IRExpr, ty: RustType, err: string] {.raises: [].} =
  ## v1.34 (issue #984): the rrvBoolNot arm of rvalueExpr. The operand must
  ## be an rtyBool place holding the Int 0/1 bool value; the result is the
  ## VALUE complement `1 - operand` (subtraction only, closed omega template
  ## family; over the bool domain {0, 1} it is the boolean negation), typed
  ## Bool. The Prop view `not (operand = 1)` is the existing asBoolProp rule
  ## when a bool context needs it. Kept out of the dispatcher to stay within
  ## the 150 effective-SLOC limit.
  let o = operandExpr(env, rv.notOperand)
  if not o.ok: return o
  if o.ty.kind != rtyBool:
    return (false, nil, rustBoolType(),
            "bool not on non-bool operand " &
            $o.ty.kind & " outside the closed grammar")
  (true, irBinOpRust(boSub, irLitRust(1), o.expr), rustBoolType(), "")

func heapLenCallExpr(arg: IRExpr): IRExpr {.raises: [].} =
  ## v1.83 (issue #986): the Nim-leg semantic contract fragment HEAP_LEN:
  ## the uninterpreted `heapLen : Int -> Int` call over the opaque heap
  ## handle token (one argument, result u64). The Lean leg implements the
  ## same fragment independently (RustReferenceExtractor.rvalueExpr).
  IRExpr(kind: irCall, callName: "heapLen", callArgs: @[arg],
         typ: irTypeBitVec64())

func heapIsEmptyCallExpr(arg: IRExpr): IRExpr {.raises: [].} =
  ## v1.83 (issue #986): the Nim-leg semantic contract fragment HEAP_IS_EMPTY:
  ## the uninterpreted `heapIsEmpty : Int -> Int` call over the opaque heap
  ## handle token, viewed as the PROP `heapIsEmpty(arg) = 1` (true iff the
  ## handle is empty). The Lean leg builds the identical comparison.
  IRExpr(kind: irBinOp, binOp: boEq,
         binLhs: IRExpr(kind: irCall, callName: "heapIsEmpty",
                        callArgs: @[arg], typ: irTypeBitVec64()),
         binRhs: irLitRust(1), typ: irTypeBool())

func heapHandleRvalueArm(env: RustTypeEnv; rv: RustRvalue):
    tuple[ok: bool, expr: IRExpr, ty: RustType, err: string] {.raises: [].} =
  ## v1.83 (issue #986): the rrvHeapLen / rrvHeapIsEmpty arm of rvalueExpr.
  ## The operand must be an rtyRef place whose typeTag is an admitted SHARED
  ## heap handle (`rustHeapHandleSupported`: &str, &String, &Vec<..>,
  ## &BTreeMap<..>, &IndexMap<..>); `&mut` handles and every other sort fail
  ## closed. heapLen yields u64; heapIsEmpty yields a bool PROP (no aliasing,
  ## borrow, content or mutation meaning is modeled).
  let isLen = rv.kind == rrvHeapLen
  let label = if isLen: "heap len" else: "heap is_empty"
  let op = if isLen: rv.heapLenOperand else: rv.heapIsEmptyOperand
  let o = operandExpr(env, op)
  if not o.ok: return o
  if o.ty.kind != rtyRef or not rustHeapHandleSupported(o.ty.typeTag):
    return (false, nil, rustU64Type(),
            label & " on non-admitted handle type " & $o.ty.kind &
            " outside the closed grammar")
  if isLen:
    return (true, heapLenCallExpr(o.expr), rustU64Type(), "")
  (true, heapIsEmptyCallExpr(o.expr), rustBoolType(), "")

func callRvalueArm(env: RustTypeEnv; rv: RustRvalue):
    tuple[ok: bool, expr: IRExpr, ty: RustType, err: string] {.raises: [].} =
  ## v1.95 (issue #983): interprocedural straight-line call to a certified
  ## free function. The callee key must be in the closed structured grammar,
  ## every argument is a place operand of the callee-vs-argument sort check
  ## the renderer re-derives (the operand sorts are preserved in the IR as
  ## irVars; the return sort rides on the canonical type). The IR image is
  ## the uninterpreted application `callCallee(args)`.
  if not isSupportedRustCallCallee(rv.callCallee):
    return (false, nil, rv.callRetType,
            "interprocedural call callee key outside the closed grammar")
  if rv.callArgs.len > rustCallMaxArity:
    return (false, nil, rv.callRetType,
            "interprocedural call arity outside the closed grammar")
  var argExprs: seq[IRExpr] = @[]
  for a in rv.callArgs:
    if a.kind == ropConstant:
      return (false, nil, rv.callRetType,
              "interprocedural call argument constant outside the closed grammar")
    let ao = operandExpr(env, a)
    if not ao.ok: return ao
    argExprs.add(ao.expr)
  let rt = rustIrType(rv.callRetType)
  (true, irCall(rv.callCallee, argExprs, rt), rv.callRetType, "")

func fieldReadRvalueArm(env: RustTypeEnv; rv: RustRvalue):
    tuple[ok: bool, expr: IRExpr, ty: RustType, err: string] {.raises: [].} =
  ## v2.21 (issue #1731): the rrvFieldRead arm of rvalueExpr. Every typed
  ## component of the structured identity is re-checked here against the
  ## receiver place: the receiver operand must be a place of the SHARED
  ## reference `&<owner>` whose type tag equals the identity's receiverType
  ## and the owner type tag; the owner type must be a closed rtyAdt, the
  ## receiver type the shared rtyRef of that owner, the type_decls id bounded,
  ## the field name/path/index within the closed grammar and caps, the declared
  ## field type a closed scalar equal to the result sort. The IR image is the
  ## typed selector application `fieldSel|<owner>|<field>(receiver)`; the Lean
  ## leg builds the identical irCall (INV-4 byte agreement). Distinct
  ## (owner, field) selectors are distinct functions in the record model; no
  ## address, aliasing, mutation or UnsafeCell meaning exists.
  let o = operandExpr(env, rv.fieldReadOperand)
  if not o.ok: return o
  let id = rv.fieldReadIdentity
  if id.ownerType.kind != rtyAdt or not isSupportedRustType(id.ownerType):
    return (false, nil, rv.fieldReadRetType,
      "field read owner type is not a closed rtyAdt nominal type")
  if not rustFieldSelectorOwnerSupported(id.ownerType.typeTag):
    return (false, nil, rv.fieldReadRetType,
      "field read owner nominal path outside the closed selector grammar")
  if id.receiverType.kind != rtyRef or not isSupportedRustType(id.receiverType):
    return (false, nil, rv.fieldReadRetType,
      "field read receiver type is not a closed shared reference rtyRef")
  if id.receiverType.typeTag != rustRefTypeTag(false, id.ownerType.typeTag):
    return (false, nil, rv.fieldReadRetType,
      "field read receiver type tag does not match the owner type tag")
  if id.ownerAdtId < 0 or id.ownerAdtId > rustFieldSelectorMaxOwnerDeclId:
    return (false, nil, rv.fieldReadRetType,
      "field read owner type_decls id outside the closed cap")
  if not rustFieldSelectorFieldSupported(id.fieldName):
    return (false, nil, rv.fieldReadRetType,
      "field read field name outside the closed selector grammar")
  if id.fieldPath.len != rustFieldSelectorMaxFieldPathDepth:
    return (false, nil, rv.fieldReadRetType,
      "field read field path depth outside the closed single-step cap")
  if id.fieldPath[0] < 0 or id.fieldPath[0] > rustFieldSelectorMaxFieldIndex:
    return (false, nil, rv.fieldReadRetType,
      "field read field index outside the closed layout cap")
  if id.fieldType.kind notin {rtyInt, rtyBool} or
      not isSupportedRustType(id.fieldType):
    return (false, nil, rv.fieldReadRetType,
      "field read declared field type is not a closed scalar")
  if id.fieldType.kind != rv.fieldReadRetType.kind or
      id.fieldType.widthBits != rv.fieldReadRetType.widthBits or
      id.fieldType.signedness != rv.fieldReadRetType.signedness:
    return (false, nil, rv.fieldReadRetType,
      "field read result sort does not match the declared field type")
  if not rustFieldSelectorKeySupported(rustFieldSelectorKey(
      id.ownerType.typeTag, id.fieldName)):
    return (false, nil, rv.fieldReadRetType,
      "field read owner/field outside the closed selector grammar")
  if o.ty.kind != rtyRef or o.ty.typeTag != id.receiverType.typeTag:
    return (false, nil, rv.fieldReadRetType,
      "field read receiver place type is not the shared reference of the " &
      "declared owner type")
  (true, irCall(rustFieldSelectorKey(id.ownerType.typeTag, id.fieldName),
    @[o.expr], rustIrType(rv.fieldReadRetType)), rv.fieldReadRetType, "")

func rvalueExpr(env: RustTypeEnv; rv: RustRvalue): tuple[ok: bool, expr: IRExpr, ty: RustType, err: string] {.raises: [].} =
  ## Rvalue → IR + result type.
  ##   Use          → the operand's expression
  ##   BinaryOp(Eq) -> irBinOp(boEq, l, r) for same-sort scalar/opaque
  ##                  operands; for two f64 operands (v1.12, issue #984) the
  ##                  exact IEEE-754 equality predicate rustF64EqPredicate(l, r)
  ##   BinaryOp(Ne) -> irNot(boEq(l, r)) for same-sort scalar operands, and
  ##                  the negated IEEE equality for two f64 operands
  ##   BinaryOp(Lt/Le/Gt/Ge) -> (v1.17, issue #984) on two f64 operands the
  ##                  exact IEEE-754 ordering predicates rustF64LtPredicate /
  ##                  rustF64LePredicate (operands swapped for Gt/Ge); issue
  ##                  #1735 admits same-sort/width integers as boLt/boLe/boGt/
  ##                  boGe; bool ordering, mixed sorts/widths and every other
  ##                  operand sort stay fail-closed.
  ##   IsFinite     -> rustF64IsFinitePredicate(operand); result bool (v1.9,
  ##                  issue #984: the measured f64::is_finite intrinsic call;
  ##                  operand MUST be an rtyFloat place)
  ##   IsNan        -> rustF64IsNanPredicate(operand); result bool (v1.10,
  ##                  issue #984: the measured f64::is_nan intrinsic call;
  ##                  operand MUST be an rtyFloat place)
  ##   IsInfinite   -> rustF64IsInfinitePredicate(operand); result bool
  ##                  (v1.11, issue #984: the measured f64::is_infinite
  ##                  intrinsic call; operand MUST be an rtyFloat place)
  ##   IsSignNegative -> rustF64IsSignNegativePredicate(operand); result bool
  ##                  (v1.13, issue #984: the measured f64::is_sign_negative
  ##                  intrinsic call; operand MUST be an rtyFloat place)
  ##   IsSignPositive -> rustF64IsSignPositivePredicate(operand); result bool
  ##                  (v1.16, issue #984: the measured f64::is_sign_positive
  ##                  intrinsic call; operand MUST be an rtyFloat place)
  ##   IsNormal     -> rustF64IsNormalPredicate(operand); result bool (v1.18,
  ##                  issue #984: the measured f64::is_normal intrinsic call)
  ##   IsSubnormal  -> rustF64IsSubnormalPredicate(operand); result bool
  ##                  (v1.18, issue #984: the measured f64::is_subnormal call)
  ##   F64Abs       -> rustF64AbsExpr(operand); result f64 (v1.19, issue
  ##                  #984: the measured f64::abs intrinsic call; operand
  ##                  MUST be an rtyFloat place; sign bit 63 cleared)
  ##   F64ToBits    -> the operand expression itself; result u64 (v1.20,
  ##                  issue #984: the measured f64::to_bits intrinsic call;
  ##                  operand MUST be an rtyFloat place). The IR token of an
  ##                  f64 IS its width-64 bit pattern, so the reinterpretation
  ##                  has no IR image beyond the sort change.
  ##   F64FromBits  -> the operand expression itself; result f64 (v1.20,
  ##                  issue #984: the measured f64::from_bits intrinsic call;
  ##                  operand MUST be a u64 place). Exact inverse of to_bits
  ##                  on every one of the 2^64 tokens (no NaN canonicalization).
  ##   AddChecked   → irBinOp(boAdd, l, r); result = lhs type. The checked
  ##                  operation form is preserved by the canonical/wire tag;
  ##                  its overflow→Panic edge is the tool-layer failureMode
  ##                  fact, NOT program semantics — the value path is plain
  ##                  BV64 add, and overflow-reachable inputs are outside the
  ##                  certified domain (rust_certified_subset §1/§3).
  case rv.kind
  of rrvUse:
    operandExpr(env, rv.operand)
  of rrvBinaryOp:
    let l = operandExpr(env, rv.lhs)
    if not l.ok: return l
    let r = operandExpr(env, rv.rhs)
    if not r.ok: return r
    if rv.form notin {rboEq, rboNe, rboLt, rboLe, rboGt, rboGe}:
      return (false, nil, rustBoolType(),
              "BinaryOp form " & $rv.form &
              " outside the straight-line comparison grammar")
    let sortErr = scalarComparisonSortError(rv.form, l.ty, r.ty)
    if sortErr.len > 0:
      return (false, nil, rustBoolType(), sortErr)
    if l.ty.kind == rtyFloat and r.ty.kind == rtyFloat:
      let fx = f64BinaryOpFormExpr(rv.form, l.expr, r.expr)
      if fx.ok:
        return (true, fx.expr, rustBoolType(), "")
      return (false, nil, rustBoolType(),
              "f64 BinaryOp form outside the comparison grammar")
    if rv.form == rboNe:
      return (true, irNot(irBinOpRust(boEq, l.expr, r.expr)),
              rustBoolType(), "")
    let op = case rv.form
             of rboEq: boEq
             of rboLt: boLt
             of rboLe: boLe
             of rboGt: boGt
             else: boGe
    (true, irBinOpRust(op, l.expr, r.expr), rustBoolType(), "")
  of rrvAddChecked:
    let l = operandExpr(env, rv.addLhs)
    if not l.ok: return l
    let r = operandExpr(env, rv.addRhs)
    if not r.ok: return r
    if not isScalarRustType(l.ty) or not isScalarRustType(r.ty):
      return (false, nil, l.ty, "AddChecked on non-scalar type " &
              $l.ty.kind & " is outside the closed grammar")
    (true, irBinOpRust(boAdd, l.expr, r.expr), l.ty, "")
  of rrvExpr:
    let e = exprToIr(env, rv.expr)
    if not e.ok:
      return (false, nil, e.ty, e.err)
    (true, e.expr, e.ty, "")
  of rrvIsFinite:
    let o = operandExpr(env, rv.finiteOperand)
    if not o.ok: return o
    if o.ty.kind != rtyFloat:
      return (false, nil, rustBoolType(), "is_finite on non-f64 operand " &
              $o.ty.kind & " outside the closed grammar")
    (true, rustF64IsFinitePredicate(o.expr), rustBoolType(), "")
  of rrvIsNan:
    let o = operandExpr(env, rv.nanOperand)
    if not o.ok: return o
    if o.ty.kind != rtyFloat:
      return (false, nil, rustBoolType(), "is_nan on non-f64 operand " &
              $o.ty.kind & " outside the closed grammar")
    (true, rustF64IsNanPredicate(o.expr), rustBoolType(), "")
  of rrvIsInfinite:
    let o = operandExpr(env, rv.infiniteOperand)
    if not o.ok: return o
    if o.ty.kind != rtyFloat:
      return (false, nil, rustBoolType(), "is_infinite on non-f64 operand " &
              $o.ty.kind & " outside the closed grammar")
    (true, rustF64IsInfinitePredicate(o.expr), rustBoolType(), "")
  of rrvIsSignNegative:
    let o = operandExpr(env, rv.signNegativeOperand)
    if not o.ok: return o
    if o.ty.kind != rtyFloat:
      return (false, nil, rustBoolType(),
              "is_sign_negative on non-f64 operand " &
              $o.ty.kind & " outside the closed grammar")
    (true, rustF64IsSignNegativePredicate(o.expr), rustBoolType(), "")
  of rrvIsSignPositive:
    let o = operandExpr(env, rv.signPositiveOperand)
    if not o.ok: return o
    if o.ty.kind != rtyFloat:
      return (false, nil, rustBoolType(),
              "is_sign_positive on non-f64 operand " &
              $o.ty.kind & " outside the closed grammar")
    (true, rustF64IsSignPositivePredicate(o.expr), rustBoolType(), "")
  of rrvIsNormal:
    let o = operandExpr(env, rv.normalOperand)
    if not o.ok: return o
    if o.ty.kind != rtyFloat:
      return (false, nil, rustBoolType(),
              "is_normal on non-f64 operand " &
              $o.ty.kind & " outside the closed grammar")
    (true, rustF64IsNormalPredicate(o.expr), rustBoolType(), "")
  of rrvIsSubnormal:
    let o = operandExpr(env, rv.subnormalOperand)
    if not o.ok: return o
    if o.ty.kind != rtyFloat:
      return (false, nil, rustBoolType(),
              "is_subnormal on non-f64 operand " &
              $o.ty.kind & " outside the closed grammar")
    (true, rustF64IsSubnormalPredicate(o.expr), rustBoolType(), "")
  of rrvF64Abs:
    let o = operandExpr(env, rv.absOperand)
    if not o.ok: return o
    if o.ty.kind != rtyFloat:
      return (false, nil, rustF64Type(),
              "abs on non-f64 operand " &
              $o.ty.kind & " outside the closed grammar")
    (true, rustF64AbsExpr(o.expr), rustF64Type(), "")
  of rrvF64ToBits:
    let o = operandExpr(env, rv.toBitsOperand)
    if not o.ok: return o
    if o.ty.kind != rtyFloat:
      return (false, nil, rustU64Type(),
              "to_bits on non-f64 operand " &
              $o.ty.kind & " outside the closed grammar")
    (true, o.expr, rustU64Type(), "")
  of rrvF64FromBits:
    let o = operandExpr(env, rv.fromBitsOperand)
    if not o.ok: return o
    if o.ty.kind != rtyInt or o.ty.widthBits != 64:
      return (false, nil, rustF64Type(),
              "from_bits on non-u64 operand " &
              $o.ty.kind & " outside the closed grammar")
    (true, o.expr, rustF64Type(), "")
  of rrvF64CopySign:
    let m = operandExpr(env, rv.copySignMagnitudeOperand)
    if not m.ok: return m
    if m.ty.kind != rtyFloat:
      return (false, nil, rustF64Type(),
              "copysign magnitude on non-f64 operand " &
              $m.ty.kind & " outside the closed grammar")
    let s = operandExpr(env, rv.copySignSignOperand)
    if not s.ok: return s
    if s.ty.kind != rtyFloat:
      return (false, nil, rustF64Type(),
              "copysign sign on non-f64 operand " &
              $s.ty.kind & " outside the closed grammar")
    (true, rustF64CopySignExpr(m.expr, s.expr), rustF64Type(), "")
  of rrvF64Signum, rrvF64Neg, rrvF64NextUp, rrvF64NextDown:
    f64UnaryRvalueArm(env, rv)
  of rrvF64Max, rrvF64Min:
    f64MinMaxRvalueArm(env, rv)
  of rrvF64Clamp:
    f64ClampRvalueArm(env, rv)
  of rrvBoolNot:
    boolNotRvalueArm(env, rv)
  of rrvHeapLen, rrvHeapIsEmpty:
    heapHandleRvalueArm(env, rv)
  of rrvCall: callRvalueArm(env, rv)
  of rrvFieldRead: fieldReadRvalueArm(env, rv)

func rustCanonicalToIr*(c: RustCanonical): RustIrDerivation {.raises: [].} =
  ## Derive the function body IRExpr from the shared canonical (Nim leg).
  ## Closed decisions, mirrored EXACTLY by the Lean reference extractor:
  ##   StorageLive / StorageDead — memory bookkeeping, no IR image (decoded,
  ##     checked, emitted as nothing — explicit, both legs identical)
  ##   Panic — the divergence target of AddChecked; carries no value into the
  ##     body expression, and the verified domain excludes overflow
  ##     reachability (§3 coincidence-domain) → no IR image on the value path
  ##   Assign(dest == returnPlace) → sets the body expression (single
  ##     assignment; re-assignment fails)
  ##   Assign(other) → appends a let-binding (single assignment; v1 places
  ##     are SSA-fresh, measured probe shape)
  ##   Return — exactly one, LAST statement (validateRustCanonical enforces);
  ##     the body expression MUST have been assigned
  ##   Bindings fold outermost-first in statement order (first binding is the
  ##     outermost let), matching the Nim-path fold discipline.
  let v = validateRustCanonical(c)
  if v != rceNone:
    return failIr("canonical failed validation: " & rustCanonicalErrorReason(v))
  var env: RustTypeEnv = @[]
  for p in c.params:
    env.add((name: p.name, ty: p.ty))
  var bindings: seq[tuple[name: string, val: IRExpr]] = @[]
  var hasBody = false
  var bodyExpr: IRExpr = nil
  for i in 0 ..< c.body.len:
    let s = c.body[i]
    case s.kind
    of rskStorageLive, rskStorageDead, rskPanic:
      discard  # documented no-ops — see function docstring
    of rskReturn:
      if i != c.body.len - 1:
        return failIr("Return before end of body (straight-line v1 only)")
    of rskAssign:
      let rv = rvalueExpr(env, s.rvalue)
      if not rv.ok:
        return failIr(rv.err)
      if s.dest == c.returnPlace:
        if hasBody:
          return failIr("re-assignment of return place '" & s.dest & "'")
        hasBody = true
        bodyExpr = rv.expr
      else:
        if envLookup(env, s.dest).found:
          return failIr("re-assignment of place '" & s.dest & "' (v1 is single-assignment)")
        env.add((name: s.dest, ty: rv.ty))
        # v1.34 bool value discipline: a non-return bool destination bound to
        # a Prop-valued rvalue is embedded as the Int 0/1 value ite(prop,1,0)
        # - the SAME embedding the bool return and the Lean convertStmts leg
        # apply - so a later bool operand reads a well-sorted Int value.
        var boundVal = rv.expr
        if rv.ty.kind == rtyBool and boundVal != nil and
            boundVal.typ != nil and boundVal.typ.kind == irtBool:
          boundVal = IRExpr(kind: irIf, ifCond: boundVal,
                            ifThen: irLitRust(1), ifElse: irLitRust(0),
                            typ: irTypeBitVec64())
        bindings.add((name: s.dest, val: boundVal))
  if not hasBody:
    return failIr("return place '" & c.returnPlace & "' never assigned")
  # v1.3 bool-expression row: the IR keeps one value sort. A bool return
  # whose body is a Prop (comparison/combinator) is embedded as the Int 0/1
  # value `ite(prop, 1, 0)` — the SAME expression the spec post's bool RHS
  # lowers to, so the rendered theorem closes by unfold+omega.
  var bodyValue = bodyExpr
  if c.retType.kind == rtyBool and bodyValue != nil and
      bodyValue.typ != nil and bodyValue.typ.kind == irtBool:
    bodyValue = IRExpr(kind: irIf, ifCond: bodyValue,
                       ifThen: irLitRust(1), ifElse: irLitRust(0),
                       typ: irTypeBitVec64())
  var bodyAcc = bodyValue
  for i in countdown(bindings.len - 1, 0):
    bodyAcc = irLetRust(bindings[i].name, bindings[i].val, bodyAcc)
  okIr(bodyAcc)

# ---------------------------------------------------------------------------
# SSA let-inlining (Rust derivation shapes) + source-level-name funcDef
# ---------------------------------------------------------------------------

func substVar(e: IRExpr; name: string; value: IRExpr): IRExpr {.raises: [].} =
  ## Replace every free occurrence of the variable `name` by `value`.
  ## `irLet` with the same binder SHADOWS the substitution: its body is kept
  ## (the let's value is still substituted). Rebuilds preserve each node's
  ## construction-time `typ` — the substitution changes no types.
  if e.isNil:
    return e
  case e.kind
  of irLit:
    e
  of irVar:
    if e.varName == name: value else: e
  of irLet:
    let val = substVar(e.letVal, name, value)
    if e.letName == name:
      IRExpr(kind: irLet, letName: e.letName, letVal: val, letBody: e.letBody,
             isCompileTime: e.isCompileTime, typ: e.typ)
    else:
      IRExpr(kind: irLet, letName: e.letName, letVal: val,
             letBody: substVar(e.letBody, name, value),
             isCompileTime: e.isCompileTime, typ: e.typ)
  of irIf:
    IRExpr(kind: irIf, ifCond: substVar(e.ifCond, name, value),
           ifThen: substVar(e.ifThen, name, value),
           ifElse: substVar(e.ifElse, name, value), typ: e.typ)
  of irUnaryOp:
    IRExpr(kind: irUnaryOp, unaryOp: e.unaryOp,
           unaryArg: substVar(e.unaryArg, name, value), typ: e.typ)
  of irBinOp:
    IRExpr(kind: irBinOp, binOp: e.binOp,
           binLhs: substVar(e.binLhs, name, value),
           binRhs: substVar(e.binRhs, name, value), typ: e.typ)
  of irCall:
    ## v1.95 (issue #983): interprocedural call arguments may reference an
    ## inlined SSA binding — substitute into every argument, keep the name and
    ## return sort.
    var newArgs: seq[IRExpr] = @[]
    for a in e.callArgs:
      newArgs.add(substVar(a, name, value))
    IRExpr(kind: irCall, callName: e.callName, callArgs: newArgs, typ: e.typ)
  else:
    # irFloatLit / irCase / irRecCall / irLoop / irStringLit /
    # irCast — outside the Rust straight-line derivation, kept verbatim
    # (the bounded-subset lowering downstream fails closed on them).
    e

func inlineLets*(e: IRExpr): IRExpr {.raises: [].} =
  ## Inline every `irLet` binding into its body (SSA: each binder is assigned
  ## exactly once, so substitution is unambiguous and terminating). The
  ## result is let-free for any `rustCanonicalToIr` derivation.
  if e.isNil:
    return e
  case e.kind
  of irLet:
    let val = inlineLets(e.letVal)
    inlineLets(substVar(e.letBody, e.letName, val))
  of irIf:
    IRExpr(kind: irIf, ifCond: inlineLets(e.ifCond),
           ifThen: inlineLets(e.ifThen), ifElse: inlineLets(e.ifElse),
           typ: e.typ)
  of irUnaryOp:
    IRExpr(kind: irUnaryOp, unaryOp: e.unaryOp,
           unaryArg: inlineLets(e.unaryArg), typ: e.typ)
  of irBinOp:
    IRExpr(kind: irBinOp, binOp: e.binOp, binLhs: inlineLets(e.binLhs),
           binRhs: inlineLets(e.binRhs), typ: e.typ)
  of irCall:
    var newArgs: seq[IRExpr] = @[]
    for a in e.callArgs:
      newArgs.add(inlineLets(a))
    IRExpr(kind: irCall, callName: e.callName, callArgs: newArgs, typ: e.typ)
  else:
    e

func rustGuardWidthBound(widthBits: int): Option[int64] {.raises: [].} =
  ## 2^widthBits for the closed width set (8/32); none marks "not
  ## representable" — for width 64 no 2^64 bound exists in the int64 literal
  ## domain (the width-64 forms bound at 2^64−1 instead, a different shape).
  ## The render-side twin is rust_obligation_render.widthBound. Duplicated,
  ## not imported: the render module sits ABOVE this one in the import graph
  ## (it imports us).
  case widthBits
  of 8: some(256'i64)
  of 32: some(4294967296'i64)
  else: none(int64)

func rustTypeRangePred(paramName: string; ty: RustType): IRExpr {.raises: [].} =
  ## Type-derived range `0 ≤ p ∧ p < 2^width` — the render-side twin is
  ## rust_obligation_render.rustTypeRangePrecondition; plain IRExpr here
  ## because the origin-carrying RustWidthPrecondition record lives above
  ## this module.
  ## Width-64 (v1.2): the two-part literal form carries the 2^64−1 ceiling,
  ## so the hypothesis is the honest FULL range
  ## `0 ≤ p ∧ p ≤ 18446744073709551615` again — the v1.1 lower-bound-only
  ## shape (which proved a stronger, vacuously-falsifying statement above
  ## 2^64−1) is retired with the wall that forced it.
  let bv = irTypeBitVec64()
  if ty.widthBits == 64:
    return irAnd(irLe(irLit(0), irVar(paramName, bv)),
                 irLe(irVar(paramName, bv), irLitU64(u64DomainHigh)))
  irAnd(irLe(irLit(0), irVar(paramName, bv)),
        irLt(irVar(paramName, bv),
             irLit(rustGuardWidthBound(ty.widthBits).get(0'i64))))

func rustBoolRangePred(paramName: string): IRExpr {.raises: [].} =
  ## The bool parameter's domain in the Int 0/1 embedding: `0 ≤ p ∧ p < 2`.
  ## Signed/unsigned comparisons coincide on this domain, so the existing
  ## `boLt` lowering is exact.
  let bv = irTypeBitVec64()
  irAnd(irLe(irLit(0), irVar(paramName, bv)),
        irLt(irVar(paramName, bv), irLit(2)))

func rustCanonicalToIrFuncDef*(canonical: RustCanonical; post: IRExpr;
                               preExtra: seq[IRExpr] = @[]): IRFuncDef {.
    raises: [].} =
  ## The canonical as a source-level-name IRFuncDef for SMT counterexample
  ## queries (guard attempts + declared-lane confirmation). Params keep the
  ## SOURCE-LEVEL names — Z3 model bindings match by name and the replay
  ## exact-input gate is name-based (rust_replay_adapter.nim:603). Body is
  ## the let-inlined Nim-leg derivation; preconditions are the type ranges
  ## per int param ∪ preExtra (the theorem-hypothesis domain — a SAT model
  ## is in-domain by construction); postconditions = @[post]. `irFuncDef`
  ## sets no pre/post — assigned after construction (the spike S5 pattern,
  ## tmp/guard_spike/s5_smt.nim:12-15).
  let derivation = rustCanonicalToIr(canonical)
  if not derivation.ok:
    # Unreachable post-eaAgree (the differential proves the Nim leg); the
    # documented failure sentinel is the empty name (axiom_ir.nim:670-672)
    # and the stub body keeps any downstream traversal non-nil.
    return irFuncDef("", @[], rustIrType(canonical.retType), irLit(0))
  var params: seq[(string, IRType)] = @[]
  var pres: seq[IRExpr] = @[]
  for p in canonical.params:
    params.add((p.name, rustIrType(p.ty)))
    if p.ty.kind == rtyInt and (rustGuardWidthBound(p.ty.widthBits).isSome or
                                p.ty.widthBits == 64):
      pres.add(rustTypeRangePred(p.name, p.ty))
    elif p.ty.kind == rtyBool:
      pres.add(rustBoolRangePred(p.name))
    elif p.ty.kind in {rtyRef, rtyAdt, rtyFloat, rtyArray}:
      pres.add(rustTypeRangePred(p.name, p.ty))
  for pre in preExtra:
    if pre != nil:
      pres.add(pre)
  var f = irFuncDef(canonical.funcName, params, rustIrType(canonical.retType),
                    inlineLets(derivation.body))
  f.preConditions = pres
  if post != nil:
    f.postConditions = @[post]
  f

# ---------------------------------------------------------------------------
# (c) Lean reference-extractor leg (worker channel)
# ---------------------------------------------------------------------------

func bytesToStr(bytes: openArray[byte]): string {.raises: [].} =
  result = newString(bytes.len)
  for i in 0 ..< bytes.len:
    result[i] = char(bytes[i])

proc leanOleanPreflightReason*(proofsDir: string): string {.raises: [].} =
  ## Preflight for the Lean-source worker path (issue #221). The extractor is
  ## launched as `lake env lean --run IR/RustReferenceExtractor.lean` from
  ## proofs/ and imports `IR.AxiomIRExpr`, so Lean must resolve the BUILT
  ## project olean from `.lake/build/lib/lean/`. Without it Lean reports
  ## `unknown module prefix 'IR'` — an environment deficiency that the
  ## differential would otherwise misread as an extractor rejection.
  ## "" = the olean is present; otherwise an actionable reason naming the
  ## missing artifact and the command that produces it. Read-only.
  let artifact = proofsDir & "/.lake/build/lib/lean/IR/AxiomIRExpr.olean"
  if fileExists(artifact):
    return ""
  result = "Lean oleans not built: missing " & artifact &
    " — run `lake build` in proofs/ before `ax prove`"

proc runRustReferenceExtractorOnWire*(
  wireBytes: seq[byte];
  rcheckExe: string = "";
  projectRoot: string = "";
  timeoutMs: int = 60_000
): tuple[exitCode: int, output: string, outBytes: seq[byte]] {.
  raises: [CatchableError], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## (c) Reference-extractor leg: write the rust wire to a temp FILE, invoke
  ## the Lean reference extractor (`--ast <file> --out <file>`; temp-FILE
  ## channel for BOTH payloads — QUIRK(quirk#runGitEx-argv-flattening)), read
  ## the IR output. exitCode: -3 = Lean project oleans unbuilt (environment
  ## preflight, issue #221), -2 = worker unavailable, -1 = timeout / failed
  ## to start, 0 = OK, 1 = extraction failure (unsupported/malformed),
  ## 2 = worker IO failure. outBytes empty on any non-zero exit.
  result = (exitCode: -1, output: "", outBytes: @[])
  let root = if projectRoot.len > 0: projectRoot else: resolveRepoRoot()
  var cmd: string = ""
  if rcheckExe.len > 0:
    cmd = rcheckExe
  elif getEnv("AXIOM_RUSTCHECK_CMD", "").len > 0:
    cmd = getEnv("AXIOM_RUSTCHECK_CMD", "")
  else:
    let leanSource = root / "proofs" / "IR" / "RustReferenceExtractor.lean"
    if not fileExists(leanSource):
      # Sentinel -2: worker unavailable (distinct from timeout -1).
      result.exitCode = -2
      result.output = "RustReferenceExtractor.lean not found: " & leanSource
      return
    # The source-run path consumes the project library: without the built
    # olean the toolchain never reaches the extractor (fail-closed, but a
    # DISTINCT environment reason instead of "rejected the wire").
    let oleanReason = leanOleanPreflightReason(root / "proofs")
    if oleanReason.len > 0:
      result.exitCode = -3
      result.output = oleanReason
      return
    # Run by the pinned toolchain from the proofs/ project root (lake needs
    # its lakefile directory to resolve IR/*.olean; the .lean path is
    # relative to it).
    cmd = "lake env lean --run IR/RustReferenceExtractor.lean"
  var payload = bytesToStr(wireBytes)
  var astPath = ""
  var outPath = ""
  try:
    astPath = getTempDir() / ("axiom_rustwire_" & sha256Hex(payload) & ".bin")
    outPath = getTempDir() / ("axiom_irlean_rust_" & sha256Hex(payload) & ".bin")
    writeFile(astPath, payload)
    let (output, code) = execCmdWithTimeout(
      cmd & " --ast " & quoteShell(astPath) & " --out " &
      quoteShell(outPath), workingDir = root / "proofs",
      timeoutMs = timeoutMs)
    result.output = output
    result.exitCode = code
    if code == 0 and fileExists(outPath):
      let text = readFile(outPath)
      var bytes: seq[byte] = @[]
      for i in 0 ..< text.len:
        bytes.add(byte(text[i]))
      result.outBytes = bytes
  except CatchableError:
    result.output = "RustReferenceExtractor invocation failed"
  finally:
    if astPath.len > 0:
      try: removeFile(astPath)
      except CatchableError: discard # axiom:best-effort(ioboundary catch) temp cleanup
    if outPath.len > 0:
      try: removeFile(outPath)
      except CatchableError: discard # axiom:best-effort(ioboundary catch) temp cleanup

# ---------------------------------------------------------------------------
# (a)+(b)+(c)+(d) — the differential driver
# ---------------------------------------------------------------------------

proc runRustExtractionAgreement*(
  canon: RustCanonical;
  rcheckExe: string = "";
  projectRoot: string = "";
  timeoutMs: int = 60_000
): ExtractionAgreementResult {.
  raises: [CatchableError], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Full per-run differential for ONE Rust function (INV-4). Steps:
  ## (validation) closed-grammar + structural validation;
  ## (b) wire the canonical (unsupported → eaUnsupported) + round-trip
  ##     consistency of OUR codec (failure → eaInternalError);
  ## (a) Nim derivation → IR_Nim bytes; (c) Lean reference via the worker;
  ## (d) byte-compare (eaAgree ONLY on byte equality). Fail-closed at every
  ## step — nothing but eaAgree seals.
  result = ExtractionAgreementResult(verdict: eaInternalError, reason: "",
                                     nimDigest: "", leanDigest: "")
  let v = validateRustCanonical(canon)
  if v != rceNone:
    result.reason = "invalid canonical: " & rustCanonicalErrorReason(v)
    return
  let wire = serializeCanonicalWire(canon)
  if not wire.ok:
    result.verdict = eaUnsupported
    result.reason = "unsupported canonical content (" & wire.kindName & ") " &
      "outside the certified-subset wire set"
    return
  let decoded = deserializeCanonicalWire(wire.bytes)
  if not decoded.ok:
    result.reason = "our codec produced a wire our own decoder rejects (" &
      decoded.kindName & ") — fail-closed"
    return
  let reencoded = serializeCanonicalWire(decoded.canonical)
  if not reencoded.ok or reencoded.bytes != wire.bytes:
    result.reason = "wire round-trip is not byte-stable — fail-closed"
    return
  let nimLeg = rustCanonicalToIr(canon)
  if not nimLeg.ok:
    result.reason = "Nim derivation failed: " & nimLeg.error
    return
  let nimBytes = serializeIRExprAligned(nimLeg.body)
  if nimBytes.len == 0:
    result.reason = "Nim derivation produced no serialized IR"
    return
  result.nimDigest = sha256Hex(bytesToStr(nimBytes))
  let lean = runRustReferenceExtractorOnWire(wire.bytes, rcheckExe,
                                             projectRoot, timeoutMs)
  if lean.exitCode == -3:
    # Environment deficiency (issue #221): the Lean project oleans are not
    # built. Fail closed with a DISTINCT classification — never the
    # "rejected the wire" reason class.
    result.verdict = eaReferenceError
    result.reason = "leanOleanMissing: " & lean.output
    return
  if lean.exitCode == -2:
    result.verdict = eaReferenceError
    result.reason = "reference extractor unavailable: " & lean.output
    return
  if lean.exitCode == -1:
    result.reason = "rust reference extractor timed out or failed to start: " &
      lean.output
    return
  if lean.exitCode == 2:
    result.verdict = eaReferenceError
    result.reason = "reference extractor IO failure: " & lean.output
    return
  if lean.exitCode != 0:
    result.verdict = eaUnsupported
    result.reason = "reference extractor rejected the wire (unsupported " &
      "construct or malformed bytes): " & lean.output
    return
  if lean.outBytes.len == 0:
    result.verdict = eaReferenceError
    result.reason = "reference extractor produced no output file"
    return
  result.leanDigest = sha256Hex(bytesToStr(lean.outBytes))
  result.verdict = compareSerializedIR(nimBytes, lean.outBytes)
  result.reason = agreementVerdictReason(result.verdict)

{.pop.}
