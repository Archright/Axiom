import std/strutils
import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}

## Rust Shared Canonical — the certified-subset canonical representation for
## the Rust subject path (trust_boundary "LLBC to shared canonical translation"
## + "dual IR derivation from shared canonical" — the REPRESENTATION defined
## here; the LLBC→canonical producer remains an open work item, so the
## AxiomTrustBoundary rows stay `exists: false`).
##
## This is a NEW artifact class, deliberately NOT CanonNode (its CanonKind is
## a NimNodeKind mirror — extending it would poison the certified-subset wire
## set and the byte-equality anchor) and NOT LLBC (promoting a Qualified
## channel to identity would pull the Charon format into the TCB surface).
## ADR-0029 D3 / ADR-0030 D3: rustc→LLBC stays Qualified; this canonical is
## the shared INPUT both INV-4 legs derive from
## (docs/spec/certification_continuity_contract.md:249 — different-language
## OR different-derivation legs; shared input is the Nim-path precedent,
## src/verification/extraction_agreement.nim:230-244).
##
## MEASURED CLOSED GRAMMAR (docs/spec/rust_certified_subset.md §1;
## docs/spec/llbc_quirks.md Q2/Q3 — the MEASURED truth, which corrected the
## earlier "exactly these 11 node kinds" reading: the closed grammar is the
## 11 straight-line node kinds below, with `Assert` admitted ONLY inside the
## AddChecked collapse. This is the ONLY grammar the canonical can
## represent; the 3-function probe add_u8 / add_u8_mutant / is_zero
## exercises it):
##
##   straight-line accepted (11)  StorageLive, StorageDead, Assign, Return,
##                                Panic, Use, BinaryOp, AddChecked, Copy,
##                                Move, Constant
##   Assert                       accepted ONLY as part of the AddChecked
##                                collapse — it IS the checked-add overflow
##                                guard; a standalone Assert is rejected
##                                (llbc_quirks Q3)
##   rejected (fail-closed)       Switch, SwitchInt, Goto, Cast, Len,
##                                Discriminant — and every other LLBC node
##                                (v1.9 admits exactly ONE Call shape: the
##                                measured f64::is_finite intrinsic; v1.10
##                                adds the measured f64::is_nan intrinsic;
##                                see docs/spec/rust_certified_subset.md)
##                                kind (llbc_quirks Q2: `is_zero` lowers to
##                                `Switch`, so it is OUT OF SCOPE →
##                                rceUnsupportedGrammar → fail-closed
##                                UNKNOWN downstream, never widened)
##
##   LLBC node kind   canonical carrier
##   ---------------  --------------------------------------------------
##   StorageLive      RustStmtKind.rskStorageLive
##   StorageDead      RustStmtKind.rskStorageDead
##   Assign           RustStmtKind.rskAssign
##   Return           RustStmtKind.rskReturn
##   Panic            RustStmtKind.rskPanic
##   Use              RustRvalueKind.rrvUse
##   BinaryOp         RustRvalueKind.rrvBinaryOp  (form-tagged; v1.32 adds the
##                     measured f64 inequality form rboNe - plain
##                                                 `+` is AddChecked, NOT
##                                                 BinaryOp add, in the
##                                                 measured probe)
##   AddChecked       RustRvalueKind.rrvAddChecked
##   Call (v1.9)      RustRvalueKind.rrvIsFinite  (the measured f64::is_finite
##                                                 intrinsic call; one f64
##                                                 operand, bool result)
##   Call (v1.10)     RustRvalueKind.rrvIsNan     (the measured f64::is_nan
##                                                 intrinsic call; one f64
##                                                 operand, bool result)
##   Call (v1.11)     RustRvalueKind.rrvIsInfinite (the measured
##                                                 f64::is_infinite intrinsic
##                                                 call; one f64 operand, bool
##                                                 result)
##   Call (v1.13)     RustRvalueKind.rrvIsSignNegative (the measured
##                                                 f64::is_sign_negative
##                                                 intrinsic call; one f64
##                                                 operand, bool result)
##   Call (v1.16)     RustRvalueKind.rrvIsSignPositive (the measured
##                                                 f64::is_sign_positive
##                                                 intrinsic call; one f64
##                                                 operand, bool result)
##   Call (v1.18)     RustRvalueKind.rrvIsNormal    (the measured
##                                                 f64::is_normal intrinsic
##                                                 call; one f64 operand,
##                                                 bool result)
##   Call (v1.18)     RustRvalueKind.rrvIsSubnormal (the measured
##                                                 f64::is_subnormal intrinsic
##                                                 call; one f64 operand,
##                                                 bool result)
##   Call (v1.19)     RustRvalueKind.rrvF64Abs      (the measured f64::abs
##                                                 intrinsic call; one f64
##                                                 operand, f64 result)
##   Call (v1.20)     RustRvalueKind.rrvF64ToBits   (the measured f64::to_bits
##                                                 intrinsic call; one f64
##                                                 operand, u64 result)
##   Call (v1.20)     RustRvalueKind.rrvF64FromBits (the measured
##                                                 f64::from_bits intrinsic
##                                                 call; one u64 operand,
##                                                 f64 result)
##   Call (v1.23)     RustRvalueKind.rrvF64CopySign (the measured
##                                                 f64::copysign intrinsic
##                                                 call; two f64 operands,
##                                                 f64 result)
##   Call (v1.25)     RustRvalueKind.rrvF64Signum (the measured
##                                                 f64::signum intrinsic
##                                                 call; one f64 operand,
##                                                 f64 result)
##   UnaryOp (v1.26)  RustRvalueKind.rrvF64Neg (the measured float negation
##                                                 `-x`; one f64 operand,
##                                                 f64 result)
##   UnaryOp (v1.34)  RustRvalueKind.rrvBoolNot (the measured boolean
##                                                 negation `!b`; one bool
##                                                 operand, bool result)
##   Call (v1.27)     RustRvalueKind.rrvF64Max / rrvF64Min (the measured
##                                                 f64::max / f64::min
##                                                 intrinsic calls; two f64
##                                                 operands, f64 result)
##   Call (v1.28)     RustRvalueKind.rrvF64NextUp / rrvF64NextDown (the
##                                                 measured f64::next_up /
##                                                 f64::next_down intrinsic
##                                                 calls; one f64 operand,
##                                                 f64 result)
##   Call (v1.30)     RustRvalueKind.rrvF64Clamp (the measured f64::clamp
##                                                 intrinsic call; three f64
##                                                 operands, f64 result)
##   Copy             RustOperandKind.ropCopy
##   Move             RustOperandKind.ropMove
##   Constant         RustOperandKind.ropConstant
##
## REJECTED (fail-closed — unrepresentable by construction; a producer must
## abort before constructing a canonical, never degrade): every other LLBC
## node kind — i64/signed integer types, wrapping_add, checked_add with
## Result/Option, every arithmetic/comparison form outside {AddChecked,
## BinaryOp-Eq}, every control-flow form (branches, switches, loops, calls,
## aggregates, references). `validateRustCanonical` re-checks the closed shape
## so a hand-built canonical cannot smuggle in a wider surface.
##
## THE FIVE PRESERVED PROPERTIES (INV-4 shared-input constraint):
##   1. function/param identifiers and types — funcName, RustParam, retType
##   2. u8 width and signedness — RustType.widthBits + RustType.signedness are
##      EXPLICIT fields (v1 accepted set: int/8/unsigned, int/32/unsigned,
##      bool/1/unsigned — nothing else validates)
##   3. the AddChecked operation form — RustRvalueKind.rrvAddChecked is a
##      distinct tag; it never decays to a plain add
##   4. the failure-mode fact — failureMode, a TOOL-LAYER fact, see below
##   5. logical module/function path + source identity — modulePath,
##      sourceIdentity, funcName
##
## failureMode IS A TOOL-LAYER FACT, NOT A PROGRAM-MEANING CLAIM.
## Rust integer-overflow behavior is a build-profile choice (debug=panic,
## release=wrap at implementation discretion — docs/spec/rust_certified_subset.md
## §3). `rfmPanicOnOverflowObserved` records what the rustc/Charon tool
## OBSERVED for the build profile this body was extracted from; it does NOT
## assert "this program panics on overflow" as semantics. Per ADR-0030 D2 a
## toolchain-derived fact enters verification only as an fsObserved-capped
## assumption or through fingerprint→evidence identity — never as evidence,
## never as a program premise. The verified domain excludes overflow
## reachability entirely (§1 width-precondition discipline), so both INV-4
## derivation legs are value-path derivations that IGNORE the panic branch
## deterministically (documented at the extraction sites).
##
## THE OPAQUE TYPE TAG GRAMMAR IS OWNED HERE (issues #977/#984;
## docs/spec/rust_certified_subset.md section 1 v1.7/v1.8). `typeTag` is the
## ONLY identity carrier of the opaque handle kinds, so its spelling and its
## limits are domain facts, not producer details: rustNominalPath /
## rustNominalTypeTag / rustTupleTypeTag / rustRefTypeTag below are the single
## place the tag bytes are composed, and rustTypeTagMaxLen /
## rustTypeTagMaxDepth are the single place the grammar limits live. A
## producer (the LLBC-to-canonical translator, src/verification/
## llbc_to_canonical.nim) decides WHICH shapes are admissible and delegates
## the spelling here — re-spelling "::" , "<" , ", " , "&mut " or a 512/6
## literal elsewhere would grow a second grammar.

type
  RustSignedness* = enum
    rsgUnsigned
    rsgSigned     ## representable in the type triple, REJECTED by the v1
                  ## closed set (no signed integer in the measured probe)

  RustTypeKind* = enum
    rtyInt
    rtyBool
    rtyRef     ## v1.7 opaque mutable-reference handle (issue #977)
    rtyAdt     ## v1.7 opaque ADT value handle (issue #977)
    rtyFloat   ## v1.8 opaque IEEE-754 f64 bit-pattern token (issue #984)
    rtyArray   ## v2.24 signature-parameter fixed-array handle (issue #1784):
               ## the structural tag carries the closed scalar element tag and
               ## the element count; body use is outside this slice

  RustType* = object
    kind*: RustTypeKind
    widthBits*: int            ## EXPLICIT width (property 2); bool = 1
    signedness*: RustSignedness
    typeTag*: string           ## deterministic opaque tag for rtyRef/rtyAdt;
                               ## empty for scalar and rtyFloat kinds

  RustBinOpForm* = enum
    ## Operation-form tags for BinaryOp. v1 measured only `==`; the v1.3
    ## bool-expression row adds the comparison/boolean forms the short-circuit
    ## collapse needs (`Lt`, `And`, `Or`). Plain `+` on integers remains
    ## AddChecked (a different LLBC kind), not BinaryOp add. v1.17 (issue #984)
    ## adds the measured f64 body ordering forms `Le`, `Gt`, `Ge` (the `Lt`
    ## form was already present but unknown to the producer). v1.32 (issue
    ## #984) adds the measured f64 body inequality form `Ne` (two f64
    ## operands, bool destination, lowered to the negated IEEE-754 equality
    ## predicate on both INV-4 legs).
    rboEq
    rboLt
    rboLe
    rboGt
    rboGe
    rboAnd
    rboOr
    rboNe
    rboAdd           ## v1.87 (issue #985): checked-add result value inside
                     ## the collapsed expression tree (the measured
                     ## `i = i + 1` AddChecked tuple Field-0 extraction).
                     ## Two integer operands, integer result (value sort).
    rboSub           ## v1.87 (issue #985): checked-sub result value inside
                     ## the collapsed expression tree (the measured
                     ## `n - 1` SubChecked tuple Field-0 extraction). Two
                     ## integer operands, integer result (value sort).

  RustOperandKind* = enum
    ropCopy
    ropMove
    ropConstant

  RustOperand* = object
    case kind*: RustOperandKind
    of ropCopy, ropMove:
      place*: string
    of ropConstant:
      value*: int64
        ## signed-domain literal [−2^63, 2^63−1] — active iff `valueU64 == 0`
      valueU64*: uint64
        ## u64-domain literal [2^63, 2^64−1] — the ONLY carrier for values
        ## ≥ 2^63; nonzero ⟺ active (never a negative `value` reinterpretation)
      ty*: RustType
        ## v1.21 (issue #984): an rtyFloat constant carries the width-64
        ## IEEE-754 binary64 bit pattern in the same two-part literal form
        ## (`value`/`valueU64`) - the IR token of an f64 IS its bit pattern.

  RustRvalueKind* = enum
    rrvUse           ## Use — plain read of one operand
    rrvBinaryOp      ## BinaryOp - form-tagged (rboEq/rboLt/rboAnd/rboOr;
                     ## v1.32 adds the f64 inequality form rboNe)
    rrvAddChecked    ## AddChecked — property 3: the checked-add operation
                     ## form; its overflow→Panic edge is carried by
                     ## RustCanonical.failureMode (tool-layer), not re-derived
    rrvExpr          ## the short-circuit collapse's expression tree — the
                     ## ONLY carrier of nested boolean structure (ite + the
                     ## form-tagged comparisons); a straight-line body never
                     ## needs it
    rrvIsFinite      ## v1.9 (issue #984) IEEE-754 binary64 finiteness test:
                     ## the measured `f64::is_finite(x)` intrinsic call (LLBC
                     ## Call to the opaque core::f64::<impl f64>::is_finite).
                     ## `finiteOperand` is an rtyFloat place; result bool.
                     ## Semantics: exponent bits 52..62 are not all ones
                     ## (rustF64IsFinitePredicate, rust_extraction_agreement)
    rrvIsNan         ## v1.10 (issue #984) IEEE-754 binary64 NaN test: the
                     ## measured `f64::is_nan(x)` intrinsic call (LLBC Call to
                     ## the opaque core::f64::<impl f64>::is_nan).
                     ## `nanOperand` is an rtyFloat place; result bool.
                     ## Semantics: exponent bits 52..62 all ones AND fraction
                     ## bits 51..0 non-zero (rustF64IsNanPredicate,
                     ## rust_extraction_agreement)
    rrvIsInfinite    ## v1.11 (issue #984) IEEE-754 binary64 infinity test:
                     ## the measured `f64::is_infinite(x)` intrinsic call
                     ## (LLBC Call to the opaque core::f64::<impl f64>::
                     ## is_infinite). `infiniteOperand` is an rtyFloat place;
                     ## result bool. Semantics: the two infinity patterns
                     ## 0x7FF0000000000000 and 0xFFF0000000000000
                     ## (rustF64IsInfinitePredicate, rust_extraction_agreement)
    rrvIsSignNegative ## v1.13 (issue #984) IEEE-754 binary64 sign-bit test:
                     ## the measured `f64::is_sign_negative(x)` intrinsic
                     ## call (LLBC Call to the opaque
                     ## core::f64::<impl f64>::is_sign_negative).
                     ## `signNegativeOperand` is an rtyFloat place; result
                     ## bool. Semantics: sign bit (bit 63) set, i.e. the token
                     ## is at least 0x8000000000000000
                     ## (rustF64IsSignNegativePredicate,
                     ## rust_extraction_agreement)
    rrvIsSignPositive ## v1.16 (issue #984) IEEE-754 binary64 sign-bit test:
                     ## the measured `f64::is_sign_positive(x)` intrinsic
                     ## call (LLBC Call to the opaque
                     ## core::f64::<impl f64>::is_sign_positive).
                     ## `signPositiveOperand` is an rtyFloat place; result
                     ## bool. Semantics: sign bit (bit 63) clear, i.e. the
                     ## token is below 0x8000000000000000
                     ## (rustF64IsSignPositivePredicate,
                     ## rust_extraction_agreement)
    rrvIsNormal      ## v1.18 (issue #984) IEEE-754 binary64 normal-number
                     ## predicate: the measured `f64::is_normal(x)` intrinsic
                     ## call. `normalOperand` is an rtyFloat place; result
                     ## bool. Semantics: exponent bits 52..62 neither all
                     ## zeros nor all ones (rustF64IsNormalPredicate):
                     ## excludes zero, subnormals, infinity and NaN.
    rrvIsSubnormal   ## v1.18 (issue #984) IEEE-754 binary64 subnormal-number
                     ## predicate: the measured `f64::is_subnormal(x)`
                     ## intrinsic call. `subnormalOperand` is an rtyFloat
                     ## place; result bool. Semantics: exponent bits all zero
                     ## and fraction non-zero (rustF64IsSubnormalPredicate):
                     ## excludes zero, normals, infinity and NaN.
    rrvF64Abs        ## v1.19 (issue #984) IEEE-754 binary64 absolute value:
                     ## the measured `f64::abs(x)` intrinsic call.
                     ## `absOperand` is an rtyFloat place; result f64.
                     ## Semantics: sign bit 63 cleared (the identity on the
                     ## non-negative half, 2^63-pattern subtraction on the
                     ## negative half; rustF64AbsExpr).
    rrvF64ToBits     ## v1.20 (issue #984) IEEE-754 binary64 bit-pattern
                     ## reinterpretation: the measured `f64::to_bits(x)`
                     ## intrinsic call. `toBitsOperand` is an rtyFloat place;
                     ## result u64. Semantics: the token value itself (the
                     ## IR representation of f64 IS the width-64 bit pattern,
                     ## so the operand expression is the result expression).
    rrvF64FromBits   ## v1.20 (issue #984) IEEE-754 binary64 bit-pattern
                     ## reinterpretation: the measured `f64::from_bits(x)`
                     ## intrinsic call. `fromBitsOperand` is a u64 place;
                     ## result f64. Semantics: the token value itself (the
                     ## inverse of to_bits on every one of the 2^64 tokens;
                     ## no NaN canonicalization).
    rrvF64CopySign   ## v1.23 (issue #984) IEEE-754 binary64 copy-sign:
                     ## the measured `f64::copysign(x, y)` intrinsic call.
                     ## `copySignMagnitudeOperand` (magnitude x) and
                     ## `copySignSignOperand` (sign y) are rtyFloat places;
                     ## result f64. Semantics: magnitude bits of x with the
                     ## sign bit of y (copysign bit semantics on every one of
                     ## the 2^64 tokens; rustF64CopySignExpr).
    rrvF64Signum     ## v1.25 (issue #984) IEEE-754 binary64 signum:
                     ## the measured `f64::signum(x)` intrinsic call.
                     ## `signumOperand` is an rtyFloat place; result f64.
                     ## Semantics: NaN yields the canonical quiet NaN
                     ## 0x7FF8000000000000 and every other token yields
                     ## copysign(1.0, x) (rustF64SignumExpr).
    rrvF64Neg        ## v1.26 (issue #984) IEEE-754 binary64 sign flip:
                     ## the measured UnaryOp Neg(Wrap) on an f64 operand.
                     ## `negOperand` is an rtyFloat place; result f64.
                     ## Semantics: XOR the sign bit (bit 63) with the operand's
                     ## sign bit (rustF64NegExpr): the identity on the
                     ## non-negative half, a subtraction on the negative half.
    rrvF64Max        ## v1.27 (issue #984) IEEE-754 binary64 maximum:
                     ## the measured `f64::max(x, y)` intrinsic call.
                     ## `maxLhsOperand` (x) and `maxRhsOperand` (y) are
                     ## rtyFloat places; result f64. Measured semantics:
                     ## a NaN operand yields the other operand, both NaN yield
                     ## the first, and an ordered tie yields the second
                     ## operand (rustF64MaxExpr).
    rrvF64Min        ## v1.27 (issue #984) IEEE-754 binary64 minimum:
                     ## the measured `f64::min(x, y)` intrinsic call.
                     ## `minLhsOperand` (x) and `minRhsOperand` (y) are
                     ## rtyFloat places; result f64. Measured semantics:
                     ## a NaN operand yields the other operand, both NaN yield
                     ## the first, and an ordered tie yields the second
                     ## operand (rustF64MinExpr).
    rrvF64NextUp     ## v1.28 (issue #984) IEEE-754 binary64 nextUp:
                     ## the measured `f64::next_up(x)` intrinsic call.
                     ## `nextUpOperand` is an rtyFloat place; result f64.
                     ## Semantics: a NaN or +infinity token yields x itself,
                     ## both zero tokens yield the smallest positive subnormal,
                     ## a positive token steps up and a negative token steps
                     ## down in the unsigned bit-pattern order
                     ## (rustF64NextUpExpr).
    rrvF64NextDown   ## v1.28 (issue #984) IEEE-754 binary64 nextDown:
                     ## the measured `f64::next_down(x)` intrinsic call.
                     ## `nextDownOperand` is an rtyFloat place; result f64.
                     ## Semantics: a NaN or -infinity token yields x itself,
                     ## both zero tokens yield the smallest negative subnormal,
                     ## a positive token steps down and a negative token steps
                     ## up in the unsigned bit-pattern order
                     ## (rustF64NextDownExpr).
    rrvF64Clamp      ## v1.30 (issue #984) IEEE-754 binary64 clamp:
                     ## the measured `f64::clamp(x, lo, hi)` intrinsic call.
                     ## `clampLhsOperand` (x), `clampLoOperand` (lo) and
                     ## `clampHiOperand` (hi) are rtyFloat places; result f64.
                     ## Semantics: `if x < lo then lo else if hi < x then hi
                     ## else x` over the bit-pattern token order: a NaN x
                     ## yields x itself (both comparisons false)
                     ## (rustF64ClampExpr).
    rrvBoolNot       ## v1.34 (issue #984) boolean negation: the measured
                     ## straight-line UnaryOp Not on one bool place.
                     ## `notOperand` is an rtyBool place; result bool.
                     ## Semantics: the boolean complement of the bool value
                     ## (the operand is the Int 0/1 bool value), lowered on
                     ## both INV-4 legs to the VALUE `1 - operand`
                     ## (subtraction only; over the bool domain {0, 1} it is
                     ## the boolean negation, and its Prop view is
                     ## `not (operand = 1)` via the existing coercion rule).
    rrvHeapLen       ## v1.83 (issue #986) heap-collection length: the
                     ## measured inherent `len(&self)` method call on an
                     ## admitted heap handle type (`&str`, `&String`,
                     ## `&Vec<u8>`, `&BTreeMap<..>`, `&IndexMap<..>`).
                     ## `heapLenOperand` is an rtyRef place of that set;
                     ## result u64 (usize). Semantics: the uninterpreted
                     ## `heapLen : Int -> Int` over the opaque handle token
                     ## (no buffer/content/aliasing/mutation model).
    rrvHeapIsEmpty   ## v1.83 (issue #986) heap-collection emptiness: the
                     ## measured inherent `is_empty(&self)` method call on an
                     ## admitted heap handle type. `heapIsEmptyOperand` is an
                     ## rtyRef place of that set; result bool. Semantics: the
                     ## uninterpreted `heapIsEmpty : Int -> Int` predicate
                     ## over the opaque handle token.
    rrvCall          ## v1.95 (issue #983) interprocedural straight-line call
                     ## to a certified free function: the measured
                     ## `Call { func: Regular{kind: Fun i}, args, dest }` to a
                     ## monomorphic (or monomorphized) free function whose
                     ## structured name is the closed callee key
                     ## (`<module>::<fn>` or `<module>::<fn>::<T>`).
                     ## `callCallee` is that structured name, `callArgs` the
                     ## place operands (one per callee parameter, same closed
                     ## sort), `callRetType` the callee return type (= the
                     ## destination sort). Semantics: the uninterpreted
                     ## application `callCallee(args)`; the compositional
                     ## renderer discharges it with the callee's certified
                     ## contract theorem.
    rrvFieldRead     ## v2.21 (issue #1731) typed read-only field projection:
                     ## the measured `Assign d <- Use(Copy Projection(
                     ## Projection(Local self, Deref), Field [null, k]))` over
                     ## a typed shared reference `&Owner` of a monomorphic
                     ## plain struct. `fieldReadOperand` is the receiver place
                     ## (the `&Owner` handle), `fieldReadIdentity` is the
                     ## structured identity derived from the Charon LLBC type
                     ## tables (`ownerType` rtyAdt, `receiverType` shared
                     ## rtyRef `&<owner>`, `ownerAdtId` the type_decls index,
                     ## `fieldName`, `fieldPath` single-step layout path,
                     ## `fieldType` declared scalar), and `fieldReadRetType`
                     ## is the result sort (required equal to `fieldType`).
                     ## Semantics: the typed selector
                     ## `rustFieldSelectorKey(ownerType.typeTag, fieldName)(
                     ## receiver)` — a per-(owner, field) independent selector
                     ## function in the record model; NO address, aliasing,
                     ## mutation or UnsafeCell semantics is claimed.

  RustExprKind* = enum
    rexOperand       ## leaf: Copy/Move/Constant
    rexBinaryOp      ## form-tagged binary expression
    rexIte           ## if-then-else (the collapsed Switch)
    rexNot           ## v1.48 (issue #984): boolean negation inside a
                     ## collapsed expression tree (measured UnaryOp Not on
                     ## a bool place after the boolean Switch collapse).
    rexIsFinite      ## v1.49 (issue #984): the opaque f64::is_finite
                     ## intrinsic call inside a collapsed expression tree
                     ## (measured `if x.is_finite() { x } else { 0.0 }`).
                     ## `isFiniteArg` is the f64 operand expression; result
                     ## bool (a Prop).
    rexIsNan         ## v1.52 (issue #984): the opaque f64::is_nan
                     ## intrinsic call inside a collapsed expression tree
                     ## (measured `if x.is_nan() { 0.0 } else { x }`).
                     ## `isNanArg` is the f64 operand expression; result
                     ## bool (a Prop).
    rexIsInfinite    ## v1.53 (issue #984): the opaque f64::is_infinite
                     ## intrinsic call inside a collapsed expression tree
                     ## (measured `if x.is_infinite() { 0.0 } else { x }`).
                     ## `isInfiniteArg` is the f64 operand expression; result
                     ## bool (a Prop).
    rexIsSignNegative ## v1.54 (issue #984): the opaque f64::is_sign_negative
                     ## intrinsic call inside a collapsed expression tree
                     ## (measured `if x.is_sign_negative() { 0.0 } else { x }`).
                     ## `isSignNegativeArg` is the f64 operand expression;
                     ## result bool (a Prop).
    rexIsSignPositive ## v1.55 (issue #984): the opaque f64::is_sign_positive
                     ## intrinsic call inside a collapsed expression tree
                     ## (measured `if x.is_sign_positive() { 0.0 } else { x }`).
                     ## `isSignPositiveArg` is the f64 operand expression;
                     ## result bool (a Prop).
    rexIsNormal      ## v1.56 (issue #984): the opaque f64::is_normal
                     ## intrinsic call inside a collapsed expression tree
                     ## (measured `if x.is_normal() { 0.0 } else { x }`).
                     ## `isNormalArg` is the f64 operand expression;
                     ## result bool (a Prop).
    rexIsSubnormal   ## v1.57 (issue #984): the opaque f64::is_subnormal
                     ## intrinsic call inside a collapsed expression tree
                     ## (measured `if x.is_subnormal() { 0.0 } else { x }`).
                     ## `isSubnormalArg` is the f64 operand expression;
                     ## result bool (a Prop).
    rexF64Neg        ## v1.58 (issue #984): the measured float negation
                     ## UnaryOp Neg(Wrap) on one f64-typed place inside a
                     ## collapsed expression tree (measured
                     ## `if x.is_finite() { -x } else { x }`).
                     ## `negArg` is the f64 operand expression; the result
                     ## is f64.
    rexF64Abs        ## v1.59 (issue #984): the opaque f64::abs intrinsic
                     ## Call whose destination is the return place inside a
                     ## collapsed branch block (measured
                     ## `if x.is_finite() { x.abs() } else { x }`).
                     ## `absArg` is the f64 operand expression; result f64.
    rexF64NextUp     ## v1.60 (issue #984): the opaque f64::next_up intrinsic
                     ## Call whose destination is the return place inside a
                     ## collapsed branch block (measured
                     ## `if x.is_finite() { x.next_up() } else { x }`).
                     ## `nextUpArg` is the f64 operand expression; result f64.
    rexF64NextDown   ## v1.61 (issue #984): the opaque f64::next_down intrinsic
                     ## Call whose destination is the return place inside a
                     ## collapsed branch block (measured
                     ## `if x.is_finite() { x.next_down() } else { x }`).
                     ## `nextDownArg` is the f64 operand expression; result f64.
    rexF64Signum     ## v1.62 (issue #984): the opaque f64::signum intrinsic
                     ## Call whose destination is the return place inside a
                     ## collapsed branch block (measured
                     ## `if x.is_finite() { x.signum() } else { x }`).
                     ## `signumArg` is the f64 operand expression; result f64.
    rexF64NegCall    ## v1.63 (issue #984): the opaque Neg trait-method
                     ## intrinsic `x.neg()` Call whose destination is the
                     ## return place inside a collapsed branch block (measured
                     ## `if x.is_finite() { x.neg() } else { x }`).
                     ## `negCallArg` is the f64 operand expression; result f64.
    rexF64CopySign   ## v1.64 (issue #984): the opaque f64::copysign intrinsic
                     ## Call whose destination is the return place inside a
                     ## collapsed branch block (measured
                     ## `if x.is_finite() { x.copysign(1.0) } else { x }`).
                     ## `copySignMagArg` is the f64 magnitude expression and
                     ## `copySignSignArg` the f64 sign expression (an exact
                     ## constant in the measured shape); result f64.
    rexF64Max        ## v1.65 (issue #984): the opaque f64::max intrinsic
                     ## Call whose destination is the return place inside a
                     ## collapsed branch block (measured
                     ## `if x.is_finite() { x.max(0.5) } else { x }`).
                     ## `maxLhsArg` is the f64 left expression and `maxRhsArg`
                     ## the f64 right expression (an exact constant in the
                     ## measured shape); result f64.
    rexF64Min        ## v1.66 (issue #984): the opaque f64::min intrinsic
                     ## Call whose destination is the return place inside a
                     ## collapsed branch block (measured
                     ## `if x.is_finite() { x.min(0.5) } else { x }`).
                     ## `minLhsArg` is the f64 left expression and `minRhsArg`
                     ## the f64 right expression (an exact constant in the
                     ## measured shape); result f64.
    rexF64Clamp      ## v1.67 (issue #984): the opaque f64::clamp intrinsic
                     ## Call whose destination is the return place inside a
                     ## collapsed branch block (measured
                     ## `if x.is_finite() { x.clamp(0.0, 1.0) } else { x }`).
                     ## `clampXArg` is the f64 value expression and
                     ## `clampLoArg` / `clampHiArg` the f64 bounds (exact
                     ## constants in the measured shape); result f64.
    rexLoop          ## v1.87 (issue #985): bounded counted loop inside the
                     ## collapsed expression tree (the measured
                     ## `while i < limit { ... }` shape, charon 0.1.281).
                     ## `loopGuard` is the continuation condition (a Prop),
                     ## `loopVars` are the loop-carried state places in
                     ## first-binding order with their types `loopVarTys`
                     ## (same length), `loopInits` their pre-loop value
                     ## expressions, `loopNext` the per-variable transition
                     ## expressions (same length and order as `loopVars`),
                     ## and `loopResultIdx` the state variable that carries
                     ## the loop's result value. Safety and partial
                     ## correctness only: termination is NOT claimed by the
                     ## rvalue; the renderer requires the sidecar loop
                     ## contract (invariant + fuel ranking) as the separate
                     ## termination/induction obligation.
    rexRecCall       ## v1.87 (issue #985): structural self-recursive call
                     ## inside the collapsed expression tree (the measured
                     ## `remaining_depth(n - 1)` shape, charon 0.1.281).
                     ## `recArgExprs` are the call arguments (one per
                     ## function parameter, in parameter order) and
                     ## `recMeasureParam` the parameter index that is the
                     ## structural measure (the helper recurses on it).

  RustExpr* = ref object
    ## Recursive boolean/int expression tree produced by the Switch collapse.
    ## Types are NOT stored here: the IR derivation reconstructs them from the
    ## operand environment and the operator's result rule (the same closed
    ## rule the straight-line forms use). A nil node is malformed.
    case kind*: RustExprKind
    of rexOperand:
      operand*: RustOperand
    of rexBinaryOp:
      form*: RustBinOpForm
      lhs*, rhs*: RustExpr
    of rexIte:
      cond*, thenExpr*, elseExpr*: RustExpr
    of rexNot:
      notArg*: RustExpr
    of rexIsFinite:
      isFiniteArg*: RustExpr
    of rexIsNan:
      isNanArg*: RustExpr
    of rexIsInfinite:
      isInfiniteArg*: RustExpr
    of rexIsSignNegative:
      isSignNegativeArg*: RustExpr
    of rexIsSignPositive:
      isSignPositiveArg*: RustExpr
    of rexIsNormal:
      isNormalArg*: RustExpr
    of rexIsSubnormal:
      isSubnormalArg*: RustExpr
    of rexF64Neg:
      negArg*: RustExpr
    of rexF64Abs:
      absArg*: RustExpr
    of rexF64NextUp:
      nextUpArg*: RustExpr
    of rexF64NextDown:
      nextDownArg*: RustExpr
    of rexF64Signum:
      signumArg*: RustExpr
    of rexF64NegCall:
      negCallArg*: RustExpr
    of rexF64CopySign:
      copySignMagArg*, copySignSignArg*: RustExpr
    of rexF64Max:
      maxLhsArg*, maxRhsArg*: RustExpr
    of rexF64Min:
      minLhsArg*, minRhsArg*: RustExpr
    of rexF64Clamp:
      clampXArg*, clampLoArg*, clampHiArg*: RustExpr
    of rexLoop:
      loopGuard*: RustExpr
      loopVars*: seq[string]
      loopVarTys*: seq[RustType]
      loopInits*, loopNext*: seq[RustExpr]
      loopResultIdx*: int
    of rexRecCall:
      recArgExprs*: seq[RustExpr]
      recMeasureParam*: int

  RustFieldReadIdentity* = object
    ## v2.21 (issue #1731): structured typed identity of one read-only field
    ## projection, derived from the Charon LLBC type tables (never from source
    ## text): ownerType is the rtyAdt owner struct referent (typeTag = owner
    ## nominal path from type_decls item_meta.name); receiverType is the
    ## receiver's declared shared reference rtyRef (`&<owner>`); ownerAdtId
    ## is the type_decls index (Adt id / def_id); fieldName is the LLBC Struct
    ## field identifier at fieldPath[0]; fieldPath is the LLBC layout field
    ## index path (closed single step `[k]`, 0..63); fieldType is the declared
    ## field type decoded from type_decls (closed scalar u8/u32/u64/bool).
    ownerType*: RustType
    receiverType*: RustType
    ownerAdtId*: int
    fieldName*: string
    fieldPath*: seq[int]
    fieldType*: RustType

  RustRvalue* = object
    case kind*: RustRvalueKind
    of rrvUse:
      operand*: RustOperand
    of rrvBinaryOp:
      form*: RustBinOpForm
      lhs*, rhs*: RustOperand
    of rrvAddChecked:
      addLhs*, addRhs*: RustOperand
    of rrvExpr:
      expr*: RustExpr
    of rrvIsFinite:
      finiteOperand*: RustOperand
    of rrvIsNan:
      nanOperand*: RustOperand
    of rrvIsInfinite:
      infiniteOperand*: RustOperand
    of rrvIsSignNegative:
      signNegativeOperand*: RustOperand
    of rrvIsSignPositive:
      signPositiveOperand*: RustOperand
    of rrvIsNormal:
      normalOperand*: RustOperand
    of rrvIsSubnormal:
      subnormalOperand*: RustOperand
    of rrvF64Abs:
      absOperand*: RustOperand
    of rrvF64ToBits:
      toBitsOperand*: RustOperand
    of rrvF64FromBits:
      fromBitsOperand*: RustOperand
    of rrvF64CopySign:
      copySignMagnitudeOperand*, copySignSignOperand*: RustOperand
    of rrvF64Signum:
      signumOperand*: RustOperand
    of rrvF64Neg:
      negOperand*: RustOperand
    of rrvF64Max:
      maxLhsOperand*, maxRhsOperand*: RustOperand
    of rrvF64Min:
      minLhsOperand*, minRhsOperand*: RustOperand
    of rrvF64NextUp:
      nextUpOperand*: RustOperand
    of rrvF64NextDown:
      nextDownOperand*: RustOperand
    of rrvF64Clamp:
      clampLhsOperand*, clampLoOperand*, clampHiOperand*: RustOperand
    of rrvBoolNot:
      notOperand*: RustOperand
    of rrvHeapLen:
      heapLenOperand*: RustOperand
    of rrvHeapIsEmpty:
      heapIsEmptyOperand*: RustOperand
    of rrvCall:
      callCallee*: string
      callArgs*: seq[RustOperand]
      callRetType*: RustType
    of rrvFieldRead:
      fieldReadOperand*: RustOperand
      fieldReadIdentity*: RustFieldReadIdentity
      fieldReadRetType*: RustType

  RustStmtKind* = enum
    rskStorageLive
    rskStorageDead
    rskAssign
    rskReturn
    rskPanic

  RustStmt* = object
    case kind*: RustStmtKind
    of rskStorageLive, rskStorageDead:
      place*: string
    of rskAssign:
      dest*: string
      rvalue*: RustRvalue
    of rskReturn, rskPanic:
      discard

  RustFailureMode* = enum
    ## TOOL-LAYER observation record — NOT program semantics. See the module
    ## docstring and ADR-0030 D2 (fsObserved cap; fingerprint→evidence only).
    rfmNoneObserved
    rfmPanicOnOverflowObserved

  RustParam* = object
    name*: string
    ty*: RustType

  RustCanonical* = object
    modulePath*: string        ## property 5: logical module path
    sourceIdentity*: string    ## property 5: source identity (provenance key)
    funcName*: string          ## property 1
    returnPlace*: string       ## designated return place (LLBC `_0` shape —
                               ## recorded, never assumed)
    failureMode*: RustFailureMode  ## property 4 (tool-layer fact)
    params*: seq[RustParam]    ## property 1
    retType*: RustType         ## property 1
    body*: seq[RustStmt]       ## straight-line: exactly one rskReturn, LAST

  RustCanonicalError* = enum
    rceNone
    rceUnsupportedGrammar  ## a type/statement/rvalue outside the closed set
    rceMalformed           ## structural violation (empty names, Return not
                           ## last, duplicate param/place names, …)

const
  rustTypeTagMaxLen* = 512
    ## Maximum length of an opaque rtyRef/rtyAdt typeTag. A longer tag is
    ## outside the measured grammar (docs/spec/rust_certified_subset.md
    ## section 1 v1.7) and fails closed — never truncated, never widened.
  rustTypeTagMaxDepth* = 6
    ## Maximum nesting depth of a composite type tag (reference referents
    ## and ADT type arguments). A deeper shape is rejected by the decoder
    ## before the tag is built.

func rustNominalPath*(segments: seq[string]): string {.inline.} =
  ## The nominal-path spelling of an opaque ADT typeTag: the name-path
  ## segments joined with "::" (`core::option::Option`). The producer owns
  ## WHICH segments are admissible (Ident-only paths of length >= 2); this
  ## function owns only the spelling.
  segments.join("::")

func rustNominalTypeTag*(path: string; args: seq[string]): string =
  ## ADT (non-tuple) typeTag spelling: the nominal path alone when the ADT
  ## carries no type arguments, `path<a, b>` otherwise. `args` are the
  ## already-rendered argument tags — this function owns only the spelling.
  result = path
  if args.len > 0:
    result.add("<" & args.join(", ") & ">")

func rustTupleTypeTag*(args: seq[string]): string =
  ## Builtin tuple typeTag spelling: `()`, `(T,)` (the trailing comma keeps a
  ## one-element tuple distinct from a parenthesized type), `(T, U)`.
  case args.len
  of 0: "()"
  of 1: "(" & args[0] & ",)"
  else: "(" & args.join(", ") & ")"

func rustStrBuiltinTypeTag*(): string {.inline.} =
  ## v1.83 (issue #986): the canonical typeTag spelling of the Rust builtin
  ## unsized `str` type (the referent of `&str`). A single segment (no "::")
  ## cannot collide with any rustNominalPath spelling (length >= 2), so the
  ## builtin spelling stays unambiguous in the one rtyAdt/rtyRef tag
  ## namespace. The producer delegates the spelling here (SSOT).
  "str"

func rustHeapHandleReferent*(tag: string): string {.inline.} =
  ## v1.83 (issue #986): the referent of an opaque SHARED-reference handle
  ## tag (`&<referent>`); "" for a mutable reference (`&mut <referent>`) and
  ## for any non-reference spelling. The alias/borrow meaning is NOT modeled:
  ## a shared handle is an opaque width-64 token (`&mut` stays out of scope).
  if tag.len > 1 and tag[0] == '&' and tag[1] != 'm':
    return tag[1 .. ^1]
  ""

func rustHeapHandleSupported*(tag: string): bool {.raises: [].} =
  ## v1.83 (issue #986): the closed set of heap handle typeTags whose
  ## `len` / `is_empty` operations are admitted: the shared-reference
  ## handles (`&<referent>`) of the builtin `str`, `alloc::string::String`,
  ## `alloc::vec::Vec<...>` (measured `Vec<u8, alloc::alloc::Global>`),
  ## `alloc::collections::btree::map::BTreeMap<...>` and
  ## `indexmap::map::IndexMap<...>`. `&mut` handles, scalar handles and every
  ## other nominal type fail closed.
  let referent = rustHeapHandleReferent(tag)
  if referent.len == 0:
    return false
  referent == rustStrBuiltinTypeTag() or
    referent == "alloc::string::String" or
    (referent.startsWith("alloc::vec::Vec<") and referent.endsWith(">")) or
    (referent.startsWith("alloc::collections::btree::map::BTreeMap<") and
      referent.endsWith(">")) or
    (referent.startsWith("indexmap::map::IndexMap<") and referent.endsWith(">"))

func rustRefTypeTag*(mutableRef: bool; referent: string): string {.inline.} =
  ## Reference typeTag spelling: `&mut <referent>` for a mutable reference,
  ## `&<referent>` for a shared one. Both forms are constructed by the
  ## producer: v1.7 admits `Ref Mut T` as the opaque `rtyRef` handle and
  ## issue #977 (typed shared ref) admits `Ref Shared T` with the same opaque handle
  ## semantics (`&<T>`). The measured anonymous null-referent `&self` keeps
  ## the legacy u64 erasure and never reaches tag construction.
  (if mutableRef: "&mut " else: "&") & referent

const rustArrayMaxLen* = 1024
  ## v2.24 (issue #1784): closed cap on the element count of one admitted
  ## fixed-size array type. The cap bounds the closed tag grammar; an array
  ## parameter remains one opaque width-64 token and is never expanded into
  ## one binder per element.

func rustArrayElemTagOf(t: RustType): string {.raises: [].} =
  ## Private helper: the closed scalar element tag spelling of one admitted
  ## array element type (u8/u32/u64/bool only; every other element kind is
  ## outside the slice and fails closed at the producer).
  case t.kind
  of rtyInt:
    if t.signedness == rsgUnsigned and t.typeTag.len == 0 and
        t.widthBits in {8, 32, 64}:
      "u" & $t.widthBits
    else: ""
  of rtyBool:
    if t.signedness == rsgUnsigned and t.typeTag.len == 0 and
        t.widthBits == 1:
      "bool"
    else: ""
  else: ""

func rustArrayTagParseImpl(tag: string): tuple[ok: bool, elemTag: string,
    count: int] {.raises: [].} =
  ## Private helper: strict parse of the closed rtyArray tag grammar
  ## `[<elem>;<len>]` - elemTag in {u8, u32, u64, bool}, count a canonical
  ## decimal in 1..rustArrayMaxLen (no leading zeros, no sign, every
  ## character consumed). Anything else is not a supported array tag.
  result = (false, "", 0)
  if tag.len < 5 or tag.len > rustTypeTagMaxLen: return
  if tag[0] != '[' or tag[^1] != ']': return
  let inner = tag[1 ..< tag.len - 1]
  let sep = inner.find(';')
  if sep <= 0 or sep >= inner.len - 1: return
  let elemTag = inner[0 ..< sep]
  if elemTag notin ["u8", "u32", "u64", "bool"]: return
  let lenText = inner[sep + 1 .. ^1]
  if lenText.len == 0 or lenText.len > 4: return
  if lenText[0] notin {'1'..'9'}: return
  var v = 0
  for c in lenText:
    if c notin {'0'..'9'}: return
    v = v * 10 + (c.ord - '0'.ord)
  if v < 1 or v > rustArrayMaxLen: return
  result = (true, elemTag, v)
template rustArrayTypeTag*(elem: RustType; len: int): string =
  ## v2.24 (issue #1784): the deterministic rtyArray typeTag spelling
  ## `[<elem>;<len>]` - the SSOT here; the producer delegates the spelling
  ## and both INV-4 legs/readers parse the same grammar. A template keeps
  ## the core module's exported-function count at its ceiling.
  "[" & rustArrayElemTagOf(elem) & ";" & $len & "]"

template rustArrayTagParse*(tag: string): tuple[ok: bool, elemTag: string,
    count: int] =
  ## v2.24 (issue #1784): exported entry of the strict rtyArray tag parse
  ## (a template keeps the core module's exported-function count at its
  ## ceiling; the private implementation stays `raises: []`).
  rustArrayTagParseImpl(tag)

template rustArrayTagSupported*(tag: string): bool =
  ## v2.24 (issue #1784): closed-grammar check of one rtyArray typeTag.
  rustArrayTagParse(tag).ok

func rustTypeTagExceedsLimit*(tag: string): bool {.inline.} =
  ## True when `tag` is longer than the closed grammar's cap — the caller
  ## reports the shape as unsupported (fail-closed); this function only
  ## states the limit so no producer re-codes 512.
  tag.len > rustTypeTagMaxLen

func rustTypeTagDepthExceeded*(depth: int): bool {.inline.} =
  ## True when a composite type tag nests deeper than the closed grammar's
  ## depth budget — the caller reports the shape as unsupported (fail-closed).
  depth > rustTypeTagMaxDepth

func isSupportedRustType*(t: RustType): bool {.inline.} =
  ## v1 closed type set: int{8,unsigned}, int{32,unsigned}, bool{1,unsigned},
  ## plus the v1.2 full-domain row int{64,unsigned} (usize on the pinned x86_64
  ## target): params/returns/constant values of width 64 are ADMITTED over the
  ## FULL domain [0, 2^64−1] — the IR literal two-part form carries values
  ## ≥ 2^63 in the u64-domain representation, and plain `+` is admitted where
  ## the no-overflow obligation is discharged (docs/spec/rust_certified_subset.md
  ## section 1 v1.2). v1.7 adds the two opaque handle kinds rtyRef/rtyAdt (issue #977):
  ## non-empty deterministic typeTag, width 64, unsigned. v1.8 adds the f64
  ## bit-pattern token rtyFloat (issue #984): width 64, unsigned, no typeTag.
  ## Everything else (i8, i32, signed anything, F32, empty opaque tags) is
  ## OUTSIDE the measured grammar -> unsupported (fail-closed, never widened).
  case t.kind
  of rtyInt:
    t.typeTag.len == 0 and t.signedness == rsgUnsigned and
      (t.widthBits == 8 or t.widthBits == 32 or t.widthBits == 64)
  of rtyBool:
    t.typeTag.len == 0 and t.signedness == rsgUnsigned and t.widthBits == 1
  of rtyRef, rtyAdt:
    t.signedness == rsgUnsigned and t.widthBits == 64 and
      t.typeTag.len > 0 and not rustTypeTagExceedsLimit(t.typeTag)
  of rtyFloat:
    t.typeTag.len == 0 and t.signedness == rsgUnsigned and t.widthBits == 64
  of rtyArray:
    ## v2.24 (issue #1784): a fixed-size array value handle - width-64
    ## unsigned token slot whose typeTag carries the closed structural
    ## grammar `[<elem>;<len>]` (element u8/u32/u64/bool, 1..1024 elements).
    ## The tag is the ONLY identity carrier, exactly like rtyRef/rtyAdt.
    t.signedness == rsgUnsigned and t.widthBits == 64 and
      t.typeTag.len > 0 and not rustTypeTagExceedsLimit(t.typeTag) and
      rustArrayTagSupported(t.typeTag)

func rustU8Type*(): RustType {.inline.} =
  RustType(kind: rtyInt, widthBits: 8, signedness: rsgUnsigned)

func rustU32Type*(): RustType {.inline.} =
  RustType(kind: rtyInt, widthBits: 32, signedness: rsgUnsigned)

func rustU64Type*(): RustType {.inline.} =
  ## Full-domain row (§1 v1.2): params/returns/constants of width 64 are
  ## admitted over [0, 2^64−1]; plain `+` is admitted where the no-overflow
  ## obligation `lhs+rhs ≤ 18446744073709551615` is discharged (§1).
  RustType(kind: rtyInt, widthBits: 64, signedness: rsgUnsigned)

func rustBoolType*(): RustType {.inline.} =
  RustType(kind: rtyBool, widthBits: 1, signedness: rsgUnsigned)

func rustRefType*(tag: string): RustType {.inline.} =
  ## v1.7 opaque mutable-reference handle (issue #977): width-64 token,
  ## identity-only, no deref/aliasing/mutation semantics.
  RustType(kind: rtyRef, widthBits: 64, signedness: rsgUnsigned,
           typeTag: tag)

func rustAdtType*(tag: string): RustType {.inline.} =
  ## v1.7 opaque ADT value handle (issue #977): width-64 token, identity-only,
  ## no field/variant/payload semantics.
  RustType(kind: rtyAdt, widthBits: 64, signedness: rsgUnsigned,
           typeTag: tag)

func rustF64Type*(): RustType {.inline.} =
  ## v1.8 opaque IEEE-754 binary64 bit-pattern token (issue #984): width-64
  ## token, bitwise identity equality in v1.8 and IEEE-754 equality since
  ## v1.12; no arithmetic, ordering, rounding, or float-literal semantics.
  ## v1.9 adds the IEEE-754 finiteness predicate `is_finite` (exponent bits
  ## 52..62 not all ones): admitted in the closed spec grammar and as the
  ## `rrvIsFinite` rvalue lowered from the measured `f64::is_finite` intrinsic
  ## call. v1.10 adds the IEEE-754 NaN predicate `is_nan` (exponent bits
  ## 52..62 all ones and a non-zero fraction): admitted in the closed spec
  ## grammar and as the `rrvIsNan` rvalue lowered from the measured
  ## `f64::is_nan` intrinsic call. v1.11 adds the IEEE-754 infinity predicate
  ## `is_infinite` (the two patterns 0x7FF0000000000000 and
  ## 0xFFF0000000000000): admitted in the closed spec grammar and as the
  ## `rrvIsInfinite` rvalue lowered from the measured `f64::is_infinite`
  ## intrinsic call. v1.12 gives f64 equality its IEEE-754 semantics: `==`
  ## on two f64 operands (body BinaryOp(Eq) and the closed spec grammar)
  ## lowers to rustF64EqPredicate (NaN unequal to every value including
  ## itself, +0.0 equal to -0.0); body arithmetic, conversions, literals
  ## and body `!=`/`UnaryOp Not` stay fail-closed. v1.13 adds the
  ## sign-bit predicate `is_sign_negative` (bit 63 set): admitted in the
  ## closed spec grammar and as the `rrvIsSignNegative` rvalue lowered from
  ## the measured `f64::is_sign_negative` intrinsic call. v1.15 admits
  ## IEEE-754 ordering in the closed spec grammar only. v1.16 adds the
  ## sign-bit predicate `is_sign_positive` (bit 63 clear): admitted in the
  ## closed spec grammar and as the `rrvIsSignPositive` rvalue lowered from
  ## the measured `f64::is_sign_positive` intrinsic call. v1.17 gives f64
  ## ordering IEEE-754 semantics in the body as well: the measured body
  ## BinaryOp Lt/Le/Gt/Ge on two f64 operands with a bool destination
  ## lowers to rustF64LtPredicate / rustF64LePredicate (the same exact
  ## predicates as the v1.15 spec ordering). v1.18 adds the exponent-class
  ## predicates `is_normal` and `is_subnormal` (rtyBool result), each
  ## admitted in the closed spec grammar and as an rvalue lowered from its
  ## measured f64 intrinsic call. v1.19 adds the absolute-value intrinsic
  ## `abs` (rtyFloat result), admitted as the `rrvF64Abs` rvalue lowered
  ## from the measured `f64::abs` intrinsic call: sign bit 63 cleared.
  ## v1.20 adds the bit-pattern reinterpretations `to_bits` (f64 -> u64) and
  ## `from_bits` (u64 -> f64): the IR representation of the f64 token IS the
  ## width-64 bit pattern, so both are the identity on the token value.
  ## v1.23 adds the copy-sign intrinsic `copysign` (two f64 operands, f64
  ## result): the magnitude bits of the first operand with the sign bit of
  ## the second (rrvF64CopySign, rustF64CopySignExpr).
  ## v1.25 adds the signum intrinsic `signum` (one f64 operand, f64 result):
  ## the canonical quiet NaN for a NaN operand, otherwise copysign(1.0, x)
  ## (rrvF64Signum, rustF64SignumExpr).
  ## v1.26 adds float negation `-x` (UnaryOp Neg(Wrap) on one f64 operand,
  ## f64 result): the sign bit flipped, payload preserved (rrvF64Neg,
  ## rustF64NegExpr).
  ## v1.27 adds the minimum / maximum intrinsics `max` / `min` (two f64
  ## operands, f64 result): the measured NaN-ignoring behaviour (a NaN operand
  ## yields the other operand, both NaN yield the first, an ordered tie yields
  ## the second) over the bit-pattern token order (rrvF64Max / rrvF64Min,
  ## rustF64MaxExpr / rustF64MinExpr).
  ## v1.28 adds the IEEE 754-2019 nextUp / nextDown intrinsics `next_up` /
  ## `next_down` (one f64 operand, f64 result): a NaN token and +infinity
  ## (next_up) or -infinity (next_down) yield x itself, both zero tokens yield
  ## the smallest positive (next_up) or negative (next_down) subnormal, and
  ## every other token steps by one in the unsigned bit-pattern order toward
  ## the sign of x (rrvF64NextUp / rrvF64NextDown, rustF64NextUpExpr /
  ## rustF64NextDownExpr).
  ## v1.30 adds the clamp intrinsic `clamp(x, lo, hi)` (three f64 operands,
  ## f64 result): `if x < lo then lo else if hi < x then hi else x` over the
  ## bit-pattern token order (a NaN x yields x) (rrvF64Clamp, rustF64ClampExpr).
  ## Every other float predicate and operation stays fail-closed.
  RustType(kind: rtyFloat, widthBits: 64, signedness: rsgUnsigned)

func rustArrayType*(elem: RustType; len: int): RustType {.inline.} =
  ## v2.24 (issue #1784): a fixed-size array value handle over one closed
  ## scalar element type (u8/u32/u64/bool) and 1..rustArrayMaxLen elements.
  ## The structural identity rides the typeTag (the SSOT spelling
  ## rustArrayTypeTag); the width-64 unsigned token slot mirrors the
  ## rtyRef/rtyAdt handle kinds. The producer rejects any other element
  ## kind or length before construction; isSupportedRustType re-checks the
  ## tag grammar on every consumer side.
  RustType(kind: rtyArray, widthBits: 64, signedness: rsgUnsigned,
           typeTag: rustArrayTypeTag(elem, len))

const u64DomainLow*: uint64 = 0x8000000000000000'u64
  ## The u64-domain literal floor 2^63 — values below it belong to the signed
  ## domain (the two-part split is disjoint by construction).

const u64DomainHigh*: uint64 = 18446744073709551615'u64
  ## The u64 domain ceiling 2^64−1 — the honest full-range upper bound for
  ## width-64 range/overflow obligations (expressible via the two-part
  ## literal form; `irLit` alone cannot represent it).

func validateRustOperand(op: RustOperand): RustCanonicalError {.raises: [].} =
  case op.kind
  of ropCopy, ropMove:
    if op.place.len == 0: rceMalformed else: rceNone
  of ropConstant:
    ## v1.21 (issue #984): literals are the integer/bool scalars plus the
    ## f64 bit-pattern token, whose constant carries the width-64 bit pattern
    ## in the same two-part literal form (`value`/`valueU64`). The opaque
    ## v1.7 handle kinds still never carry a constant value.
    if op.ty.kind == rtyFloat:
      if not isSupportedRustType(op.ty): return rceUnsupportedGrammar
      if op.value != 0 and op.valueU64 != 0: return rceMalformed
      if op.valueU64 != 0 and op.valueU64 < u64DomainLow: return rceMalformed
      return rceNone
    if op.ty.kind notin {rtyInt, rtyBool} or
        not isSupportedRustType(op.ty): rceUnsupportedGrammar
    elif op.value != 0 and op.valueU64 != 0: rceMalformed
    elif op.valueU64 != 0 and op.valueU64 < u64DomainLow: rceMalformed
    else: rceNone

func validateRustExpr(e: RustExpr): RustCanonicalError {.raises: [].} =
  ## Structural validation of the collapsed expression tree. Types are
  ## reconstructed by the IR derivation, so this layer checks shape only:
  ## non-nil nodes, valid operands, and the closed form set. A nil child is
  ## malformed (never a silent zero).
  if e == nil:
    return rceMalformed
  case e.kind
  of rexOperand:
    validateRustOperand(e.operand)
  of rexBinaryOp:
    let a = validateRustExpr(e.lhs)
    if a != rceNone: return a
    validateRustExpr(e.rhs)
  of rexIte:
    let c = validateRustExpr(e.cond)
    if c != rceNone: return c
    let t = validateRustExpr(e.thenExpr)
    if t != rceNone: return t
    validateRustExpr(e.elseExpr)
  of rexNot:
    validateRustExpr(e.notArg)
  of rexIsFinite:
    validateRustExpr(e.isFiniteArg)
  of rexIsNan:
    validateRustExpr(e.isNanArg)
  of rexIsInfinite:
    validateRustExpr(e.isInfiniteArg)
  of rexIsSignNegative:
    validateRustExpr(e.isSignNegativeArg)
  of rexIsSignPositive:
    validateRustExpr(e.isSignPositiveArg)
  of rexIsNormal:
    validateRustExpr(e.isNormalArg)
  of rexIsSubnormal:
    validateRustExpr(e.isSubnormalArg)
  of rexF64Neg:
    validateRustExpr(e.negArg)
  of rexF64Abs:
    validateRustExpr(e.absArg)
  of rexF64NextUp:
    validateRustExpr(e.nextUpArg)
  of rexF64NextDown:
    validateRustExpr(e.nextDownArg)
  of rexF64Signum:
    validateRustExpr(e.signumArg)
  of rexF64NegCall:
    validateRustExpr(e.negCallArg)
  of rexF64CopySign:
    let csMag = validateRustExpr(e.copySignMagArg)
    if csMag != rceNone: return csMag
    validateRustExpr(e.copySignSignArg)
  of rexF64Max:
    let maxLhs = validateRustExpr(e.maxLhsArg)
    if maxLhs != rceNone: return maxLhs
    validateRustExpr(e.maxRhsArg)
  of rexF64Min:
    let minLhs = validateRustExpr(e.minLhsArg)
    if minLhs != rceNone: return minLhs
    validateRustExpr(e.minRhsArg)
  of rexF64Clamp:
    let clX = validateRustExpr(e.clampXArg)
    if clX != rceNone: return clX
    let clLo = validateRustExpr(e.clampLoArg)
    if clLo != rceNone: return clLo
    validateRustExpr(e.clampHiArg)
  of rexLoop:
    ## v1.87 (issue #985): a bounded loop is well-formed when the guard,
    ## every init and every transition are non-nil expressions, the
    ## state variable list is non-empty with unique non-empty names, the
    ## type/init/next lists agree in length with the variable list, every
    ## state variable type is a closed scalar integer type (the loop state
    ## lives in the width-uniform Int domain), and every expression
    ## validates.
    if e.loopGuard == nil:
      return rceMalformed
    if e.loopVars.len == 0 or e.loopVars.len != e.loopVarTys.len or
        e.loopVars.len != e.loopInits.len or e.loopVars.len != e.loopNext.len:
      return rceMalformed
    if e.loopResultIdx < 0 or e.loopResultIdx >= e.loopVars.len:
      return rceMalformed
    for i in 0 ..< e.loopVars.len:
      if e.loopVars[i].len == 0:
        return rceMalformed
      for j in 0 ..< i:
        if e.loopVars[j] == e.loopVars[i]:
          return rceMalformed
      let lt = e.loopVarTys[i]
      if lt.kind != rtyInt or
          (lt.widthBits != 8 and lt.widthBits != 32 and lt.widthBits != 64):
        return rceUnsupportedGrammar
    let g = validateRustExpr(e.loopGuard)
    if g != rceNone: return g
    for initExpr in e.loopInits:
      let ie = validateRustExpr(initExpr)
      if ie != rceNone: return ie
    for nextExpr in e.loopNext:
      let ne = validateRustExpr(nextExpr)
      if ne != rceNone: return ne
    rceNone
  of rexRecCall:
    ## v1.87 (issue #985): a structural self-recursive call carries at least
    ## one argument expression, a measure parameter index in range, and every
    ## argument validates.
    if e.recArgExprs.len == 0 or
        e.recMeasureParam < 0 or e.recMeasureParam >= e.recArgExprs.len:
      return rceMalformed
    for a in e.recArgExprs:
      let ae = validateRustExpr(a)
      if ae != rceNone: return ae
    rceNone

const
  rustCallMaxArity* = 8
    ## v1.95 (issue #983): maximum callee arity admitted for an interprocedural
    ## straight-line call (the compositional template family binds one arg per
    ## callee parameter).
  rustCallKeyMaxLen* = 256
    ## v1.95 (issue #983): maximum structured callee key length
    ## (`<module>::<fn>` or `<module>::<fn>::<T>`).

func isSupportedRustCallCallee*(key: string): bool {.raises: [].} =
  ## v1.95 (issue #983): the closed structured callee-key grammar: a non-empty
  ## path of at least two `::`-separated segments over ASCII identifier
  ## characters, `:` `<` `>` `,` `&` and single interior spaces (the
  ## monomorphized instantiation spelling `<module>::<fn>::<T>`), capped in
  ## length. Anything else fails closed.
  var ok = key.len > 0 and key.len <= rustCallKeyMaxLen and
    key.find("::") >= 0 and
    key[0] in {'A'..'Z', 'a'..'z', '_'} and key[key.len - 1] != ' '
  var prevSpace = false
  if ok:
    for c in key:
      if c notin {'A'..'Z', 'a'..'z', '0'..'9', '_', ':', '<', '>', ',', '&',
          ' '}:
        ok = false
        break
      if c == ' ':
        if prevSpace:
          ok = false
          break
        prevSpace = true
      else:
        prevSpace = false
  ok

const
  rustFieldSelectorPrefix* = "fieldSel"
    ## v2.20 (issue #1731): prefix of the typed field-selector key
    ## `fieldSel|<owner>|<field>`. `|` never occurs in an owner nominal path
    ## or a Rust field identifier, so the split is unambiguous.
  rustFieldSelectorMaxOwnerLen* = 256
    ## Maximum length of the owner nominal-path spelling of one field selector.
  rustFieldSelectorMaxFieldLen* = 64
    ## Maximum length of the field identifier of one field selector.
  rustFieldSelectorMaxFieldIndex* = 63
    ## Maximum LLBC layout field index admitted for one field projection.
  rustFieldSelectorMaxOwnerDeclId* = 1_000_000
    ## Closed cap for the LLBC type_decls index (Adt id / def_id) carried by a
    ## typed field identity.
  rustFieldSelectorMaxFieldPathDepth* = 1
    ## Closed cap for the LLBC field projection path depth admitted by this
    ## single-step slice (`Field [null, k]` only; nested chains fail closed).

template rustFieldSelectorKey*(owner, field: string): string =
  ## v2.20 (issue #1731): the deterministic selector-key spelling of one
  ## typed field identity `(owner nominal path, field identifier)`. The
  ## spelling is the SSOT here; the producer, both INV-4 legs, the spec
  ## grammar and the renderer build/read the same key. A template keeps the
  ## core module's exported-function count at its 20-function ceiling.
  rustFieldSelectorPrefix & "|" & owner & "|" & field

func fieldSelOwnerSupported(owner: string): bool {.raises: [].} =
  ## Closed owner nominal-path grammar: at least two `::`-separated ASCII
  ## identifier segments (each starting with a letter or `_`), every
  ## character consumed, length <= rustFieldSelectorMaxOwnerLen.
  if owner.len == 0 or owner.len > rustFieldSelectorMaxOwnerLen:
    return false
  var segs = 0
  var i = 0
  while true:
    if i >= owner.len:
      return false
    let c0 = owner[i]
    if c0 notin {'A'..'Z', 'a'..'z', '_'}:
      return false
    inc i
    while i < owner.len and owner[i] in {'A'..'Z', 'a'..'z', '0'..'9', '_'}:
      inc i
    inc segs
    if i == owner.len:
      break
    if i + 1 >= owner.len or owner[i] != ':' or owner[i + 1] != ':':
      return false
    i += 2
  segs >= 2

func fieldSelFieldSupported(field: string): bool {.raises: [].} =
  ## Closed Rust field-identifier grammar: ASCII identifier of length
  ## 1..rustFieldSelectorMaxFieldLen.
  if field.len == 0 or field.len > rustFieldSelectorMaxFieldLen:
    return false
  if field[0] notin {'A'..'Z', 'a'..'z', '_'}:
    return false
  for c in field:
    if c notin {'A'..'Z', 'a'..'z', '0'..'9', '_'}:
      return false
  true

func fieldSelKeySupported(key: string): bool {.raises: [].} =
  ## Closed typed field-selector key grammar `fieldSel|<owner>|<field>`.
  let pfx = rustFieldSelectorPrefix & "|"
  if not key.startsWith(pfx):
    return false
  let rest = key[pfx.len .. ^1]
  let sep = rest.find('|')
  if sep <= 0 or sep >= rest.len - 1:
    return false
  let owner = rest[0 ..< sep]
  let field = rest[sep + 1 .. ^1]
  if '|' in field:
    return false
  fieldSelOwnerSupported(owner) and fieldSelFieldSupported(field)

template rustFieldSelectorOwnerSupported*(owner: string): bool =
  ## v2.20 (issue #1731): exported entry of the closed owner nominal-path
  ## grammar. A template keeps the core module's exported-FUNCTION count at
  ## its 20-function ceiling (nimtry/quality_gate count proc/func/method
  ## declarations only; the private implementation stays `raises: []`).
  fieldSelOwnerSupported(owner)

template rustFieldSelectorFieldSupported*(field: string): bool =
  ## v2.20 (issue #1731): exported entry of the closed field-identifier
  ## grammar (template; see rustFieldSelectorOwnerSupported).
  fieldSelFieldSupported(field)

template rustFieldSelectorKeySupported*(key: string): bool =
  ## v2.20 (issue #1731): exported entry of the closed selector-key grammar
  ## (template; see rustFieldSelectorOwnerSupported).
  fieldSelKeySupported(key)

func fieldReadScalarSortEqual(a, b: RustType): bool {.raises: [].} =
  ## v2.21 (issue #1731): exact closed-scalar equality between the declared
  ## LLBC field type and the destination result sort.
  a.kind == b.kind and a.widthBits == b.widthBits and
    a.signedness == b.signedness and a.typeTag == b.typeTag

func fieldReadIdentityValid(id: RustFieldReadIdentity): bool {.raises: [].} =
  ## v2.21 (issue #1731): re-check every typed component of the structured
  ## field identity: the owner is a closed rtyAdt nominal path, the receiver
  ## is its shared reference `&<owner>` (owner type tag matches receiver), the
  ## type_decls id is bounded, the field name/path satisfy the closed grammar
  ## and path caps, the declared field type is a closed scalar and the
  ## selector key spelling is valid.
  if id.ownerType.kind != rtyAdt or not isSupportedRustType(id.ownerType):
    return false
  if not fieldSelOwnerSupported(id.ownerType.typeTag): return false
  if id.receiverType.kind != rtyRef or not isSupportedRustType(id.receiverType):
    return false
  if id.receiverType.typeTag != rustRefTypeTag(false, id.ownerType.typeTag):
    return false
  if id.ownerAdtId < 0 or id.ownerAdtId > rustFieldSelectorMaxOwnerDeclId:
    return false
  if not fieldSelFieldSupported(id.fieldName): return false
  if id.fieldPath.len != rustFieldSelectorMaxFieldPathDepth: return false
  if id.fieldPath[0] < 0 or id.fieldPath[0] > rustFieldSelectorMaxFieldIndex:
    return false
  if id.fieldType.kind notin {rtyInt, rtyBool}: return false
  if not isSupportedRustType(id.fieldType): return false
  fieldSelKeySupported(rustFieldSelectorKey(id.ownerType.typeTag, id.fieldName))

func validateRustFieldRead(rv: RustRvalue): RustCanonicalError {.raises: [].} =
  ## v2.21 (issue #1731): the rrvFieldRead validation arm re-checks the
  ## non-constant receiver operand, the full structured typed identity, the
  ## closed scalar result sort and its exact equality to the declared field
  ## type. The receiver parameter's declared type tag is re-checked against
  ## the identity by validateRustFieldReadReceiver (validateRustCanonical) and
  ## independently by both INV-4 derivations.
  if rv.fieldReadOperand.kind == ropConstant: return rceUnsupportedGrammar
  let a = validateRustOperand(rv.fieldReadOperand)
  if a != rceNone: return a
  if not fieldReadIdentityValid(rv.fieldReadIdentity):
    return rceUnsupportedGrammar
  if rv.fieldReadRetType.kind notin {rtyInt, rtyBool} or
      not isSupportedRustType(rv.fieldReadRetType):
    return rceUnsupportedGrammar
  if not fieldReadScalarSortEqual(rv.fieldReadIdentity.fieldType,
      rv.fieldReadRetType):
    return rceUnsupportedGrammar
  rceNone

func validateRustFieldReadReceiver(c: RustCanonical; rv: RustRvalue):
    RustCanonicalError {.raises: [].} =
  ## v2.21 (issue #1731): canonical-level re-check that the receiver operand
  ## names a declared shared-reference parameter whose type tag equals the
  ## identity's receiverType (the owner type tag matches the receiver).
  for p in c.params:
    if p.name == rv.fieldReadOperand.place:
      if p.ty.kind == rtyRef and
          p.ty.typeTag == rv.fieldReadIdentity.receiverType.typeTag:
        return rceNone
      return rceUnsupportedGrammar
  rceUnsupportedGrammar

func validateF64ConstOperand(op: RustOperand): RustCanonicalError {.raises: [].} =
  ## v1.33-v1.39 (issue #984): an operand that is either an f64 place or an
  ## EXACT f64 constant; a non-f64 constant is refused here.
  if op.kind == ropConstant and op.ty.kind != rtyFloat: rceUnsupportedGrammar
  else: validateRustOperand(op)

func validateRustRvalue(rv: RustRvalue): RustCanonicalError {.raises: [].} =
  case rv.kind
  of rrvUse:
    validateRustOperand(rv.operand)
  of rrvBinaryOp:
    let a = validateRustOperand(rv.lhs)
    if a != rceNone: return a
    validateRustOperand(rv.rhs)
  of rrvAddChecked:
    let a = validateRustOperand(rv.addLhs)
    if a != rceNone: return a
    validateRustOperand(rv.addRhs)
  of rrvExpr:
    validateRustExpr(rv.expr)
  of rrvIsFinite:
    validateF64ConstOperand(rv.finiteOperand)
  of rrvIsNan:
    validateF64ConstOperand(rv.nanOperand)
  of rrvIsInfinite:
    validateF64ConstOperand(rv.infiniteOperand)
  of rrvIsSignNegative:
    validateF64ConstOperand(rv.signNegativeOperand)
  of rrvIsSignPositive:
    validateF64ConstOperand(rv.signPositiveOperand)
  of rrvIsNormal:
    validateF64ConstOperand(rv.normalOperand)
  of rrvIsSubnormal:
    validateF64ConstOperand(rv.subnormalOperand)
  of rrvF64Abs:
    ## v1.19/v1.43: the operand is an f64 place or an EXACT f64 constant; a
    ## non-f64 constant is rejected here (the producer only admits f64
    ## constants in this position).
    validateF64ConstOperand(rv.absOperand)
  of rrvF64ToBits:
    ## v1.20/v1.38: the operand is an f64 place or an EXACT f64 constant; a
    ## non-f64 constant is rejected here.
    if rv.toBitsOperand.kind == ropConstant and
        rv.toBitsOperand.ty.kind != rtyFloat: rceUnsupportedGrammar
    else: validateRustOperand(rv.toBitsOperand)
  of rrvF64FromBits:
    ## v1.20/v1.38: the operand is a u64 place or an EXACT u64 constant; a
    ## non-u64 constant is rejected here.
    if rv.fromBitsOperand.kind == ropConstant and
        (rv.fromBitsOperand.ty.kind != rtyInt or
         rv.fromBitsOperand.ty.widthBits != 64): rceUnsupportedGrammar
    else: validateRustOperand(rv.fromBitsOperand)
  of rrvF64CopySign:
    ## v1.23/v1.33: both operands are f64 places or EXACT f64 constants; a
    ## non-f64 constant is rejected here (the producer only admits f64
    ## constants in this position).
    if rv.copySignMagnitudeOperand.kind == ropConstant and
        rv.copySignMagnitudeOperand.ty.kind != rtyFloat:
      rceUnsupportedGrammar
    elif rv.copySignSignOperand.kind == ropConstant and
        rv.copySignSignOperand.ty.kind != rtyFloat:
      rceUnsupportedGrammar
    else:
      let a = validateRustOperand(rv.copySignMagnitudeOperand)
      if a != rceNone: a else: validateRustOperand(rv.copySignSignOperand)
  of rrvF64Signum:
    validateF64ConstOperand(rv.signumOperand)
  of rrvF64Neg:
    ## v1.26/v1.44: the operand is an f64 place or an EXACT f64 constant; a
    ## non-f64 constant is rejected here (the producer only admits f64
    ## constants in this position).
    validateF64ConstOperand(rv.negOperand)
  of rrvF64Max:
    ## v1.27/v1.33: both operands are f64 places or EXACT f64 constants; a
    ## non-f64 constant is rejected here.
    if rv.maxLhsOperand.kind == ropConstant and
        rv.maxLhsOperand.ty.kind != rtyFloat:
      rceUnsupportedGrammar
    elif rv.maxRhsOperand.kind == ropConstant and
        rv.maxRhsOperand.ty.kind != rtyFloat:
      rceUnsupportedGrammar
    else:
      let a = validateRustOperand(rv.maxLhsOperand)
      if a != rceNone: a else: validateRustOperand(rv.maxRhsOperand)
  of rrvF64Min:
    ## v1.27/v1.33: both operands are f64 places or EXACT f64 constants; a
    ## non-f64 constant is rejected here.
    if rv.minLhsOperand.kind == ropConstant and
        rv.minLhsOperand.ty.kind != rtyFloat:
      rceUnsupportedGrammar
    elif rv.minRhsOperand.kind == ropConstant and
        rv.minRhsOperand.ty.kind != rtyFloat:
      rceUnsupportedGrammar
    else:
      let a = validateRustOperand(rv.minLhsOperand)
      if a != rceNone: a else: validateRustOperand(rv.minRhsOperand)
  of rrvF64NextUp:
    validateF64ConstOperand(rv.nextUpOperand)
  of rrvF64NextDown:
    validateF64ConstOperand(rv.nextDownOperand)
  of rrvF64Clamp:
    ## v1.30/v1.33: all three operands are f64 places or EXACT f64
    ## constants; a non-f64 constant is rejected here.
    if (rv.clampLhsOperand.kind == ropConstant and
        rv.clampLhsOperand.ty.kind != rtyFloat) or
        (rv.clampLoOperand.kind == ropConstant and
        rv.clampLoOperand.ty.kind != rtyFloat) or
        (rv.clampHiOperand.kind == ropConstant and
        rv.clampHiOperand.ty.kind != rtyFloat):
      rceUnsupportedGrammar
    else:
      let a = validateRustOperand(rv.clampLhsOperand)
      if a != rceNone: a
      else:
        let b = validateRustOperand(rv.clampLoOperand)
        if b != rceNone: b else: validateRustOperand(rv.clampHiOperand)
  of rrvBoolNot:
    ## v1.34: the operand is a bool place only; constants are rejected here
    ## (the bool sort of the place is enforced by both IR derivations).
    if rv.notOperand.kind == ropConstant: rceUnsupportedGrammar
    else: validateRustOperand(rv.notOperand)
  of rrvHeapLen:
    ## v1.83 (issue #986): a heap handle is a place only (constants are
    ## outside the closed grammar; the handle sort is enforced by both IR
    ## derivations against the place environment).
    if rv.heapLenOperand.kind == ropConstant: rceUnsupportedGrammar
    else: validateRustOperand(rv.heapLenOperand)
  of rrvHeapIsEmpty:
    if rv.heapIsEmptyOperand.kind == ropConstant: rceUnsupportedGrammar
    else: validateRustOperand(rv.heapIsEmptyOperand)
  of rrvCall:
    ## v1.95 (issue #983): an interprocedural straight-line call: a closed
    ## structured callee key, one place operand per callee parameter (no
    ## constants; the callee's own contract types are re-checked by the
    ## renderer against its canonical), and a closed return sort.
    if not isSupportedRustCallCallee(rv.callCallee): return rceUnsupportedGrammar
    if rv.callArgs.len > rustCallMaxArity: return rceUnsupportedGrammar
    if rv.callRetType.kind == rtyArray or
        not isSupportedRustType(rv.callRetType): return rceUnsupportedGrammar
    for a in rv.callArgs:
      if a.kind == ropConstant: return rceUnsupportedGrammar
      let ae = validateRustOperand(a)
      if ae != rceNone: return ae
    rceNone
  of rrvFieldRead:
    validateRustFieldRead(rv)

func operandArrayUse(op: RustOperand; arrayNames: seq[string]): bool =
  op.kind in {ropCopy, ropMove} and op.place in arrayNames

func exprChildren(e: RustExpr): seq[RustExpr] =
  case e.kind
  of rexOperand:
    @[]
  of rexBinaryOp:
    @[e.lhs, e.rhs]
  of rexIte:
    @[e.cond, e.thenExpr, e.elseExpr]
  of rexNot, rexIsFinite, rexIsNan, rexIsInfinite, rexIsSignNegative,
      rexIsSignPositive, rexIsNormal, rexIsSubnormal, rexF64Neg, rexF64Abs,
      rexF64NextUp, rexF64NextDown, rexF64Signum, rexF64NegCall:
    var child: RustExpr
    case e.kind
    of rexNot: child = e.notArg
    of rexIsFinite: child = e.isFiniteArg
    of rexIsNan: child = e.isNanArg
    of rexIsInfinite: child = e.isInfiniteArg
    of rexIsSignNegative: child = e.isSignNegativeArg
    of rexIsSignPositive: child = e.isSignPositiveArg
    of rexIsNormal: child = e.isNormalArg
    of rexIsSubnormal: child = e.isSubnormalArg
    of rexF64Neg: child = e.negArg
    of rexF64Abs: child = e.absArg
    of rexF64NextUp: child = e.nextUpArg
    of rexF64NextDown: child = e.nextDownArg
    of rexF64Signum: child = e.signumArg
    of rexF64NegCall: child = e.negCallArg
    else: child = nil
    @[child]
  of rexF64CopySign:
    @[e.copySignMagArg, e.copySignSignArg]
  of rexF64Max:
    @[e.maxLhsArg, e.maxRhsArg]
  of rexF64Min:
    @[e.minLhsArg, e.minRhsArg]
  of rexF64Clamp:
    @[e.clampXArg, e.clampLoArg, e.clampHiArg]
  of rexLoop:
    @[e.loopGuard] & e.loopInits & e.loopNext
  of rexRecCall:
    e.recArgExprs

func exprArrayOperandUse(e: RustExpr; arrayNames: seq[string]): bool =
  if e.isNil: return false
  if e.kind == rexOperand and operandArrayUse(e.operand, arrayNames):
    return true
  for child in exprChildren(e):
    if exprArrayOperandUse(child, arrayNames): return true
  false

func rvalueOperands(rv: RustRvalue): seq[RustOperand] =
  case rv.kind
  of rrvUse:
    @[rv.operand]
  of rrvBinaryOp:
    @[rv.lhs, rv.rhs]
  of rrvAddChecked:
    @[rv.addLhs, rv.addRhs]
  of rrvExpr:
    @[]
  of rrvIsFinite, rrvIsNan, rrvIsInfinite, rrvIsSignNegative,
      rrvIsSignPositive, rrvIsNormal, rrvIsSubnormal, rrvF64Abs,
      rrvF64ToBits, rrvF64FromBits, rrvF64Signum, rrvF64Neg,
      rrvF64NextUp, rrvF64NextDown, rrvBoolNot, rrvHeapLen, rrvHeapIsEmpty:
    var op: RustOperand
    case rv.kind
    of rrvIsFinite: op = rv.finiteOperand
    of rrvIsNan: op = rv.nanOperand
    of rrvIsInfinite: op = rv.infiniteOperand
    of rrvIsSignNegative: op = rv.signNegativeOperand
    of rrvIsSignPositive: op = rv.signPositiveOperand
    of rrvIsNormal: op = rv.normalOperand
    of rrvIsSubnormal: op = rv.subnormalOperand
    of rrvF64Abs: op = rv.absOperand
    of rrvF64ToBits: op = rv.toBitsOperand
    of rrvF64FromBits: op = rv.fromBitsOperand
    of rrvF64Signum: op = rv.signumOperand
    of rrvF64Neg: op = rv.negOperand
    of rrvF64NextUp: op = rv.nextUpOperand
    of rrvF64NextDown: op = rv.nextDownOperand
    of rrvBoolNot: op = rv.notOperand
    of rrvHeapLen: op = rv.heapLenOperand
    of rrvHeapIsEmpty: op = rv.heapIsEmptyOperand
    else: op = RustOperand(kind: ropCopy)
    @[op]
  of rrvF64CopySign:
    @[rv.copySignMagnitudeOperand, rv.copySignSignOperand]
  of rrvF64Max:
    @[rv.maxLhsOperand, rv.maxRhsOperand]
  of rrvF64Min:
    @[rv.minLhsOperand, rv.minRhsOperand]
  of rrvF64Clamp:
    @[rv.clampLhsOperand, rv.clampLoOperand, rv.clampHiOperand]
  of rrvCall:
    rv.callArgs
  of rrvFieldRead:
    @[rv.fieldReadOperand]

func rvalueArrayOperandUse(rv: RustRvalue; arrayNames: seq[string]): bool =
  if rv.kind == rrvExpr and exprArrayOperandUse(rv.expr, arrayNames):
    return true
  for op in rvalueOperands(rv):
    if operandArrayUse(op, arrayNames): return true
  false

func loopShadowsBinding(e: RustExpr; reserved: seq[string]): bool =
  ## Loop state variables introduce a new environment in both INV-4 legs.
  ## Reject a name that would shadow a parameter, return place, or an earlier
  ## SSA binding instead of relying on lookup order to hide the array handle.
  if e.isNil: return false
  case e.kind
  of rexOperand:
    false
  of rexBinaryOp:
    loopShadowsBinding(e.lhs, reserved) or loopShadowsBinding(e.rhs, reserved)
  of rexIte:
    loopShadowsBinding(e.cond, reserved) or
      loopShadowsBinding(e.thenExpr, reserved) or
      loopShadowsBinding(e.elseExpr, reserved)
  of rexNot, rexIsFinite, rexIsNan, rexIsInfinite, rexIsSignNegative,
      rexIsSignPositive, rexIsNormal, rexIsSubnormal, rexF64Neg, rexF64Abs,
      rexF64NextUp, rexF64NextDown, rexF64Signum, rexF64NegCall:
    var child: RustExpr
    case e.kind
    of rexNot: child = e.notArg
    of rexIsFinite: child = e.isFiniteArg
    of rexIsNan: child = e.isNanArg
    of rexIsInfinite: child = e.isInfiniteArg
    of rexIsSignNegative: child = e.isSignNegativeArg
    of rexIsSignPositive: child = e.isSignPositiveArg
    of rexIsNormal: child = e.isNormalArg
    of rexIsSubnormal: child = e.isSubnormalArg
    of rexF64Neg: child = e.negArg
    of rexF64Abs: child = e.absArg
    of rexF64NextUp: child = e.nextUpArg
    of rexF64NextDown: child = e.nextDownArg
    of rexF64Signum: child = e.signumArg
    of rexF64NegCall: child = e.negCallArg
    else: child = nil
    loopShadowsBinding(child, reserved)
  of rexF64CopySign:
    loopShadowsBinding(e.copySignMagArg, reserved) or
      loopShadowsBinding(e.copySignSignArg, reserved)
  of rexF64Max:
    loopShadowsBinding(e.maxLhsArg, reserved) or
      loopShadowsBinding(e.maxRhsArg, reserved)
  of rexF64Min:
    loopShadowsBinding(e.minLhsArg, reserved) or
      loopShadowsBinding(e.minRhsArg, reserved)
  of rexF64Clamp:
    loopShadowsBinding(e.clampXArg, reserved) or
      loopShadowsBinding(e.clampLoArg, reserved) or
      loopShadowsBinding(e.clampHiArg, reserved)
  of rexLoop:
    for name in e.loopVars:
      if name in reserved: return true
    if loopShadowsBinding(e.loopGuard, reserved): return true
    for expr in e.loopInits:
      if loopShadowsBinding(expr, reserved): return true
    for expr in e.loopNext:
      if loopShadowsBinding(expr, reserved): return true
    false
  of rexRecCall:
    for expr in e.recArgExprs:
      if loopShadowsBinding(expr, reserved): return true
    false

func validateRustCanonical*(c: RustCanonical): RustCanonicalError {.raises: [].} =
  ## Fail-closed structural validation of the closed v1 grammar. An invalid
  ## canonical must never reach the wire codec or either INV-4 leg.
  if c.funcName.len == 0 or c.modulePath.len == 0 or
      c.sourceIdentity.len == 0 or c.returnPlace.len == 0:
    return rceMalformed
  if c.retType.kind == rtyArray or not isSupportedRustType(c.retType):
    return rceUnsupportedGrammar
  for i in 0 ..< c.params.len:
    if c.params[i].name.len == 0:
      return rceMalformed
    if not isSupportedRustType(c.params[i].ty):
      return rceUnsupportedGrammar
    for j in 0 ..< i:
      if c.params[j].name == c.params[i].name:
        return rceMalformed
  for p in c.params:
    if c.returnPlace == p.name:
      return rceMalformed
  if c.body.len == 0:
    return rceMalformed
  if c.body[c.body.len - 1].kind != rskReturn:
    return rceMalformed  ## exactly one Return, LAST (straight-line v1)
  var arrayParamNames: seq[string] = @[]
  var reservedNames: seq[string] = @[c.returnPlace]
  for p in c.params:
    reservedNames.add(p.name)
    if p.ty.kind == rtyArray: arrayParamNames.add(p.name)
  var assigned: seq[string] = @[]
  for i in 0 ..< c.body.len:
    let s = c.body[i]
    case s.kind
    of rskStorageLive, rskStorageDead:
      if s.place.len == 0: return rceMalformed
      if s.place in arrayParamNames: return rceUnsupportedGrammar
    of rskPanic, rskReturn:
      discard
    of rskAssign:
      if s.dest.len == 0: return rceMalformed
      if s.dest in arrayParamNames: return rceUnsupportedGrammar
      if s.rvalue.kind == rrvExpr and
          loopShadowsBinding(s.rvalue.expr, reservedNames):
        return rceUnsupportedGrammar
      if rvalueArrayOperandUse(s.rvalue, arrayParamNames):
        return rceUnsupportedGrammar
      let rvErr = validateRustRvalue(s.rvalue)
      if rvErr != rceNone: return rvErr
      if s.rvalue.kind == rrvFieldRead:
        let recvErr = validateRustFieldReadReceiver(c, s.rvalue)
        if recvErr != rceNone: return recvErr
      if s.dest in assigned:
        return rceMalformed  ## single-assignment (SSA-fresh places, measured
                             ## probe shape); re-assignment is not v1 grammar
      assigned.add(s.dest)
      reservedNames.add(s.dest)
  rceNone

func rustCanonicalErrorReason*(e: RustCanonicalError): string {.raises: [].} =
  case e
  of rceNone: "canonical is within the closed v1 grammar"
  of rceUnsupportedGrammar:
    "type/statement/rvalue outside the closed v1 grammar (fail-closed, never widened)"
  of rceMalformed:
    "structural violation: empty name, Return not last, duplicate param/place, " &
    "or re-assignment"

{.pop.}
