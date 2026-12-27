## Issue #984 - v1.9 f64 `is_finite`, v1.10 f64 `is_nan`, v1.11 f64
## `is_infinite`, v1.12 IEEE-754 binary64 equality, v1.13 f64
## `is_sign_negative`, v1.14 f64-returning identity proof attempt, v1.15
## IEEE-754 f64 spec ordering, v1.16 f64 `is_sign_positive`, v1.17
## IEEE-754 f64 body ordering, v1.18 f64 `is_normal` / `is_subnormal`,
## v1.19 f64 `abs`, and v1.20 f64 `to_bits` / `from_bits` capability
## slices.
##
## Contract under test (end-to-end, the smallest honest IEEE-754 slices):
##   producer (LLBC Call to the opaque core::f64::<impl f64>::is_finite,
##     core::f64::<impl f64>::is_nan, core::f64::<impl f64>::is_infinite,
##     or core::f64::<impl f64>::is_sign_negative)
##     -> canonical rrvIsFinite / rrvIsNan / rrvIsInfinite / rrvIsSignNegative
##     -> rust_ast_wire 0x28 / 0x29 / 0x2A / 0x2B
##     -> INV-4 dual derivation (Nim rustCanonicalToIr + Lean
##        RustReferenceExtractor) -> identical IR bytes (eaAgree)
##     -> closed-template Lean obligation renderer + SMT lowering
##     -> spec grammar `is_finite(<f64 term>)` / `is_nan(<f64 term>)` /
##        `is_infinite(<f64 term>)` / `is_sign_negative(<f64 term>)`.
##   v1.12 adds IEEE-754 binary64 equality: LLBC BinaryOp(Eq) on two f64
##     operands and spec `==`/`!=` between two f64 terms lower to
##     rustF64EqPredicate (NaN != NaN including itself, +0 == -0).
##   v1.13 adds the sign-bit predicate `is_sign_negative` (bit 63 set).
##   v1.14 gives the f64-returning identity fixture function `id_f(x) -> x`
##     a real Lean kernel-accepted obligation under the NaN-honest IEEE-754
##     reflexivity postcondition `is_nan(result) || result == x`, with
##     semantic negative controls (`result == x` and `!is_nan(result)`) refused
##     by the kernel on NaN.
##   v1.15 admits IEEE-754 ordering in the closed spec grammar for two f64
##     terms: `<`/`<=`/`>`/`>=` lower to rustF64LtPredicate /
##     rustF64LePredicate (NaN operands false, +0.0 == -0.0, +-infinity order).
##   v1.16 adds the sign-bit predicate `is_sign_positive` (bit 63 clear):
##     measured `f64::is_sign_positive` intrinsic call -> rrvIsSignPositive ->
##     wire 0x2C -> rustF64IsSignPositivePredicate (x < 0x8000000000000000).
##   v1.17 admits IEEE-754 f64 ordering in the body: the measured BinaryOp
##     Lt/Le/Gt/Ge on two f64 operands (bool destination) lowers to
##     rrvBinaryOp rboLt/rboLe/rboGt/rboGe -> wire form codes 5/6/7 ->
##     rustF64LtPredicate / rustF64LePredicate (Gt/Ge swap the operands).
##   v1.18 adds the exponent-class predicates `is_normal` (exponent bits
##     neither all zeros nor all ones) and `is_subnormal` (exponent bits all
##     zeros, fraction non-zero): measured intrinsic Call -> rrvIsNormal /
##     rrvIsSubnormal -> wire 0x2D / 0x2E -> rustF64IsNormalPredicate /
##     rustF64IsSubnormalPredicate.
##   v1.19 adds the f64-returning absolute value `abs` (sign bit 63
##     cleared): measured intrinsic Call -> rrvF64Abs -> wire 0x2F ->
##     rustF64AbsExpr (ite(x < 0x8000000000000000, x, x - 0x8000000000000000)).
##   v1.21 adds exact representable f64 literal constants, v1.22 exact f64
##     spec literals, v1.23 the `copysign` intrinsic, v1.24 the named f64
##     associated constants, v1.25 the `signum` intrinsic, v1.26 float
##     negation `-x`, v1.27 the `max` / `min` intrinsics, v1.28 the
##     `next_up` / `next_down` intrinsics, v1.29 the `core::f64::consts`
##     module constants, v1.30 the `clamp` intrinsic, v1.31 the closed
##     spec f64 term-call forms (`abs`, `copysign`, `max`, `min`, `clamp`,
##     `next_up`, `next_down`), v1.32 the body f64 inequality form
##     `BinaryOp Ne` (`!=`), v1.33 exact f64 constant operands of the
##     two- and three-argument f64 intrinsic calls (`copysign`, `max`,
##     `min`, `clamp`), and v1.34 the straight-line boolean negation
##     `UnaryOp Not` on a bool operand, v1.35 the `neg(x)` spec term call,
##     v1.36 the exact f64 constant argument of the `signum` intrinsic,
##     v1.37 the exact f64 constant argument of the seven bool-returning
##     predicate intrinsics (`is_finite`, `is_nan`, `is_infinite`,
##     `is_sign_negative`, `is_sign_positive`, `is_normal`, `is_subnormal`),
##     v1.38 the exact constant argument of `to_bits` / `from_bits`, v1.39
##     the exact f64 constant argument of `next_up` / `next_down`, v1.40
##     the exact u32/u64 constant integer-to-f64 cast, v1.41 the exact
##     f64 constant float-to-u32/u64 cast, v1.42 the straight-line
##     `Borrowck` `FakeRead` placeholder statement, v1.43 the exact f64
##     constant argument of the `abs` intrinsic, v1.44 the `Neg`
##     trait-method intrinsic `neg` (place or exact f64 constant operand),
##     v1.45 the `to_bits(x)` / `from_bits(x)` spec conversion term
##     calls (the token identity on the spec side), v1.46 the f64 `Lt`
##     ordering inside a collapsed expression tree (IEEE-754 less-than
##     predicate on both INV-4 legs), and v1.47 the remaining f64 ordering
##     and inequality forms `Le`/`Gt`/`Ge`/`Ne` inside a collapsed
##     expression tree (same IEEE-754 predicates / negated equality as the
##     straight-line forms, on both INV-4 legs), and v1.48 the collapsed-tree
##     boolean negation `UnaryOp Not` (`rexNot`, wire tag `0x3E`) on a bool
##     place bound by the measured short-circuit `&&` Switch collapse,
##     v1.49 the collapsed-tree f64 `is_finite` intrinsic (`rexIsFinite`,
##     wire tag `0x3F`), v1.50 correctly rounded decimal f64 literals (IEEE
##     round to nearest, ties to even), and v1.51 the sidecar spec closure
##     of the last two admitted f64 fixture subjects (no producer, canonical,
##     wire or Lean change: `copysign_inf_const_f` states
##     `is_nan(x) || result == copysign(x, 1.0)` and `abs_const_recv_f`
##     states `is_finite(result)`, 81 -> 83 specs), and v1.52 the
##     collapsed-tree f64 `is_nan` intrinsic (`rexIsNan`, wire tag `0x40`)
##     with the new measured subject `nan_else_id` (84 specs), and v1.53 the
##     collapsed-tree f64 `is_infinite` intrinsic (`rexIsInfinite`, wire tag
##     `0x42`) with the new measured subject `inf_else_neg_f` (85 specs),
##     and v1.54 the collapsed-tree f64 `is_sign_negative` intrinsic
##     (`rexIsSignNegative`, wire tag `0x43`) with the new measured subject
##     `signbit_else_neg_f` (86 specs), and v1.55 the collapsed-tree f64
##     `is_sign_positive` intrinsic (`rexIsSignPositive`, wire tag `0x44`)
##     with the new measured subject `posbit_else_neg_f` (87 specs), and
##     v1.56 the collapsed-tree f64 `is_normal` intrinsic (`rexIsNormal`,
##     wire tag `0x45`) with the new measured subject `normal_else_neg_f`
##     (88 specs), and v1.57 the collapsed-tree f64 `is_subnormal` intrinsic
##     (`rexIsSubnormal`, wire tag `0x46`) with the new measured subject
##     `subnorm_else_neg_f` (89 specs), and v1.58 the collapsed-tree f64
##     negation `-x` (`rexF64Neg`, wire tag `0x47`) with the new measured
##     subject `neg_else_id_f` (90 specs), and v1.59 the collapsed-tree f64
##     `abs` intrinsic returning into the return place (`rexF64Abs`, wire tag
##     `0x48`) with the new measured subject `abs_else_id_f` (91 specs), and
##     v1.60 the collapsed-tree f64 `next_up` intrinsic returning into the
##     return place (`rexF64NextUp`, wire tag `0x49`) with the new measured
##     subject `next_up_else_id_f` (92 specs), and v1.61 the collapsed-tree f64
##     `next_down` intrinsic returning into the return place (`rexF64NextDown`,
##     wire tag `0x4A`) with the new measured subject `next_down_else_id_f`
##     (93 specs), and v1.62 the collapsed-tree f64 `signum` intrinsic
##     returning into the return place (`rexF64Signum`, wire tag `0x4B`) with
##     the new measured subject `signum_else_id_f` (94 specs), and v1.63 the
##     collapsed-tree `Neg` trait-method intrinsic `neg` returning into the
##     return place (`rexF64NegCall`, wire tag `0x4C`) with the new measured
##     subject `neg_call_else_id_f` (95 specs), and v1.64 the collapsed-tree
##     f64 `copysign` intrinsic in the place-plus-constant shape returning into
##     the return place (`rexF64CopySign`, wire tag `0x4D`) with the new
##     measured subject `copysign_else_const_f` (96 specs), and v1.65 the
##     collapsed-tree f64 `max` intrinsic in the place-plus-constant shape
##     returning into the return place (`rexF64Max`, wire tag `0x4E`) with the
##     new measured subject `max_else_half_f` (97 specs), and v1.66 the
##     collapsed-tree f64 `min` intrinsic in the place-plus-constant shape
##     returning into the return place (`rexF64Min`, wire tag `0x4F`) with the
##     new measured subject `min_else_half_f` (98 specs), and v1.67 the
##     collapsed-tree f64 `clamp` intrinsic in the place-plus-two-constants
##     shape returning into the return place (`rexF64Clamp`, wire tag `0x50`)
##     with the new measured subject `clamp_else_const_f` (99 specs), and
##     v1.68 the collapsed-tree f64 `max` intrinsic with two f64 places
##     returning into the return place (`rexF64Max`, wire tag `0x4E`,
##     unchanged) with the new measured subject `max_else_place_f` (100 specs),
##     and v1.69 the collapsed-tree f64 `min` intrinsic with two f64 places
##     returning into the return place (`rexF64Min`, wire tag `0x4F`,
##     unchanged) with the new measured subject `min_else_place_f` (101 specs),
##     and v1.70 the collapsed-tree f64 `copysign` intrinsic with two f64
##     places returning into the return place (`rexF64CopySign`, wire tag
##     `0x4D`, unchanged) with the new measured subject `copysign_else_place_f`
##     (102 specs), and v1.71 the collapsed-tree f64 `clamp` intrinsic with
##     three f64 places returning into the return place (`rexF64Clamp`, wire
##     tag `0x50`, unchanged) with the new measured subject
##     `clamp_else_place_f` (103 specs), and v1.72 the collapsed-tree nested
##     Call whose unary f64 intrinsic binds a fresh non-return f64 place
##     consumed by an outer collapsed Call (`rexF64Abs` inside `rexF64Max`,
##     wire tags `0x48` / `0x4E`, unchanged) with the new measured subject
##     `abs_then_max_f` (104 specs), and v1.73 the collapsed-tree nested Call
##     whose outer unary f64 intrinsic consumes a fresh non-return f64 place
##     bound by an inner collapsed Call (`rexF64Abs` over `rexF64Max`, wire
##     tags `0x48` / `0x4E`, unchanged) with the new measured subject
##     `max_place_then_abs_f` (105 specs), and v1.74 the collapsed-tree
##     three-step chain of nested f64 Calls binding fresh non-return f64
##     places consumed by the next admitted Call (`rexF64NegCall` over
##     `rexF64Abs` over `rexF64Max`, wire tags `0x4C` / `0x48` / `0x4E`,
##     unchanged) with the new measured subject `max_place_then_abs_then_neg_f`
##     (106 specs), and v1.75 the collapsed-tree f64 `max` / `min` Call with
##     an exact f64 constant lhs (`rexF64Max` / `rexF64Min`, wire tags
##     `0x4E` / `0x4F`, unchanged) with the new measured subjects
##     `max_const_lhs_f` and `min_const_lhs_f` (108 specs), and v1.76 the
##     collapsed-tree nested f64 `abs` Call feeding an outer `min` Call with
##     an exact f64 constant rhs (`rexF64Min` over `rexF64Abs`, wire tags
##     `0x4F` / `0x48`, unchanged) with the new measured subject
##     `abs_then_min_f` (109 specs), and v1.77 the collapsed-tree nested f64
##     `abs` Call feeding an outer `clamp` Call with exact f64 constant bounds
##     (`rexF64Clamp` over `rexF64Abs`, wire tags `0x50` / `0x48`, unchanged)
##     with the new measured subject `abs_then_clamp_f` (110 specs), and v1.78
##     the collapsed-tree nested f64 `copysign` Call feeding an outer `neg`
##     Call (`rexF64NegCall` over `rexF64CopySign`, wire tags `0x4C` / `0x4D`,
##     unchanged) with the new measured subject `copysign_const_then_neg_f`
##     (111 specs).
##   v1.20 adds the bit-pattern reinterpretations `to_bits` (f64 -> u64) and
##     `from_bits` (u64 -> f64): measured intrinsic Call -> rrvF64ToBits /
##     rrvF64FromBits -> wire 0x30 / 0x34 -> the operand token itself on
##     both INV-4 legs (the IR representation of f64 IS the bit pattern).
##
## IEEE-754 binary64 semantics: a bit pattern is finite iff exponent bits
## 52..62 are NOT all ones, NaN iff exponent bits 52..62 ARE all ones and
## fraction bits 51..0 are non-zero, and infinite iff exponent bits 52..62
## ARE all ones and fraction bits 51..0 are zero (the sign bit is irrelevant
## in all three). The predicates lower to unsigned comparisons over the
## width-64 token domain [0, 2^64-1] (linear integer arithmetic only, so the
## rendered obligation stays inside the closed omega template family).
## IEEE-754 equality is TRUE iff neither operand is NaN and the bit patterns
## are identical or both are zeros (+0.0 == -0.0).
##
## Runs standalone (not in the gateway feature glob):
##   nim c -r --hints:off tests/unit/test_rust_f64_is_finite.nim

import std/[json, os, strutils, tables, unittest, sets, options]
import std/osproc
import core/results

import cli/rust_lane_cli
import core/trusted/axiom_ir
import core/trusted/axiom_ir_helpers
import core/trusted/ir_to_smt
import core/trusted/rust_canonical
import verification/llbc_to_canonical
import verification/rust_ast_wire
import verification/extraction_agreement
import verification/rust_extraction_agreement
import verification/rust_obligation_render
import verification/obligation/obligation_types
import verification/obligation/canonical_verification
import verification/obligation/lean_kernel_boundary
import verification/counterexample_replay

## The committed measured extraction (CI-reproducible).
let FixturePath =
  currentSourcePath().parentDir().parentDir() / "fixtures" / "rust" /
    "axiom_f64_probe" / "axiom_f64_probe.llbc"
let fixturePresent = fileExists(FixturePath)

proc repoRoot(): string =
  absolutePath("../..", currentSourcePath().parentDir)

let
  RepoRoot = repoRoot()
  lakePresent = findExe("lake").len > 0
  leanProjectBuilt = fileExists(RepoRoot / "proofs" / ".lake" / "build" /
    "lib" / "lean" / "IR" / "AxiomIRExpr.olean")
  z3Present = findExe("z3").len > 0 or
    fileExists(getHomeDir() / ".local" / "bin" / "z3")

if not fixturePresent:
  echo "SKIP: measured f64 probe fixture not found at " & FixturePath &
    " - inline canonical-level suites still run (explicit skip, not a failure)"
if not (lakePresent and leanProjectBuilt):
  echo "SKIP: lake/proofs/.lake unavailable - INV-4 differential suites skip (environment, not a failure)"
if not z3Present:
  echo "SKIP: z3 not found - SMT semantics suites skip (environment, not a failure)"

# ---------------------------------------------------------------------------
# The exact IEEE-754 binary64 finiteness boundaries (the semantics under test)
# ---------------------------------------------------------------------------

const
  BitsPosZero = 0x0000000000000000'u64          # +0.0
  BitsNegZero = 0x8000000000000000'u64          # -0.0
  BitsSubnormalMin = 0x0000000000000001'u64     # smallest positive subnormal
  BitsSubnormalMax = 0x000FFFFFFFFFFFFF'u64     # largest subnormal
  BitsOne = 0x3FF0000000000000'u64              # 1.0
  BitsMaxFinite = 0x7FEFFFFFFFFFFFFF'u64        # largest finite (+)
  BitsMaxFiniteNeg = 0xFFEFFFFFFFFFFFFF'u64     # largest finite magnitude (-)
  BitsPosInf = 0x7FF0000000000000'u64           # +infinity
  BitsNegInf = 0xFFF0000000000000'u64           # -infinity
  BitsQNaN = 0x7FF8000000000000'u64             # quiet NaN
  BitsSNaN = 0x7FF0000000000001'u64             # signaling NaN
  BitsNegQNaN = 0xFFF8000000000000'u64          # negative quiet NaN
  BitsNegSNaN = 0xFFF0000000000001'u64          # negative signaling NaN
  BitsMaxPattern = 0xFFFFFFFFFFFFFFFF'u64       # all ones (NaN)
  BitsPosInfEdge = 0x7FF0000000000001'u64       # lowest sign-0 NaN pattern
  BitsNegInfEdge = 0xFFF0000000000001'u64       # lowest sign-1 NaN pattern

# (name, bit pattern, expected is_nan)
const NanCases = [
  ("quiet NaN (+)", BitsQNaN, true),
  ("quiet NaN (-)", BitsNegQNaN, true),
  ("signaling NaN (+)", BitsSNaN, true),
  ("signaling NaN (-)", BitsNegSNaN, true),
  ("all-ones pattern", BitsMaxPattern, true),
  ("sign-0 max NaN", 0x7FFFFFFFFFFFFFFF'u64, true),
  ("transition +inf -> NaN", BitsPosInfEdge, true),
  ("transition -inf -> NaN", BitsNegInfEdge, true)
]

const NotNanCases = [
  ("+0.0", BitsPosZero, false),
  ("-0.0", BitsNegZero, false),
  ("smallest subnormal", BitsSubnormalMin, false),
  ("largest subnormal", BitsSubnormalMax, false),
  ("1.0", BitsOne, false),
  ("max finite (+)", BitsMaxFinite, false),
  ("max finite (-)", BitsMaxFiniteNeg, false),
  ("smallest negative normal", 0x8010000000000000'u64, false),
  ("+infinity", BitsPosInf, false),
  ("-infinity", BitsNegInf, false)
]

# (name, bit pattern, expected is_finite)
const FiniteCases = [
  ("+0.0", BitsPosZero, true),
  ("-0.0", BitsNegZero, true),
  ("smallest subnormal", BitsSubnormalMin, true),
  ("largest subnormal", BitsSubnormalMax, true),
  ("1.0", BitsOne, true),
  ("max finite (+)", BitsMaxFinite, true),
  ("max finite (-)", BitsMaxFiniteNeg, true),
  ("smallest negative normal", 0x8010000000000000'u64, true)
]

const NonFiniteCases = [
  ("+infinity", BitsPosInf, false),
  ("-infinity", BitsNegInf, false),
  ("quiet NaN", BitsQNaN, false),
  ("signaling NaN", BitsSNaN, false),
  ("negative quiet NaN", BitsNegQNaN, false),
  ("all-ones pattern", BitsMaxPattern, false)
]

# (name, bit pattern, expected is_infinite)
const InfCases = [
  ("+infinity", BitsPosInf, true),
  ("-infinity", BitsNegInf, true)
]

const NonInfCases = [
  ("+0.0", BitsPosZero, false),
  ("-0.0", BitsNegZero, false),
  ("smallest subnormal", BitsSubnormalMin, false),
  ("1.0", BitsOne, false),
  ("max finite (+)", BitsMaxFinite, false),
  ("max finite (-)", BitsMaxFiniteNeg, false),
  ("+infinity low NaN neighbor", BitsPosInfEdge, false),
  ("-infinity low NaN neighbor", BitsNegInfEdge, false),
  ("quiet NaN (+)", BitsQNaN, false),
  ("signaling NaN (+)", BitsSNaN, false),
  ("negative signaling NaN", BitsNegSNaN, false),
  ("all-ones pattern", BitsMaxPattern, false)
]

# (name, bit pattern a, bit pattern b, expected IEEE-754 equality)
const EqCases = [
  ("+0.0 == +0.0", BitsPosZero, BitsPosZero, true),
  ("-0.0 == -0.0", BitsNegZero, BitsNegZero, true),
  ("+0.0 == -0.0", BitsPosZero, BitsNegZero, true),
  ("-0.0 == +0.0", BitsNegZero, BitsPosZero, true),
  ("1.0 == 1.0", BitsOne, BitsOne, true),
  ("1.0 == 2.0", BitsOne, 0x4000000000000000'u64, false),
  ("+inf == +inf", BitsPosInf, BitsPosInf, true),
  ("-inf == -inf", BitsNegInf, BitsNegInf, true),
  ("+inf == -inf", BitsPosInf, BitsNegInf, false),
  ("max finite == max finite", BitsMaxFinite, BitsMaxFinite, true),
  ("max finite == max finite neg", BitsMaxFinite, BitsMaxFiniteNeg, false),
  ("subnormal == subnormal", BitsSubnormalMin, BitsSubnormalMin, true),
  ("subnormal == next", BitsSubnormalMin, BitsSubnormalMin + 1'u64, false),
  ("qNaN == qNaN (same bits)", BitsQNaN, BitsQNaN, false),
  ("qNaN == qNaN (two patterns)", BitsQNaN, 0x7FF8000000000001'u64, false),
  ("qNaN == sNaN", BitsQNaN, BitsSNaN, false),
  ("sNaN == sNaN (same bits)", BitsSNaN, BitsSNaN, false),
  ("-qNaN == -qNaN (same bits)", BitsNegQNaN, BitsNegQNaN, false),
  ("qNaN == +0.0", BitsQNaN, BitsPosZero, false),
  ("qNaN == +inf", BitsQNaN, BitsPosInf, false),
  ("+0.0 == 1.0", BitsPosZero, BitsOne, false),
  ("-0.0 == subnormal", BitsNegZero, BitsSubnormalMin, false)
]

# (name, bit pattern, expected is_sign_negative)
const SignNegCases = [
  ("-0.0", BitsNegZero, true),
  ("-1.0", 0xBFF0000000000000'u64, true),
  ("largest finite magnitude (-)", BitsMaxFiniteNeg, true),
  ("smallest negative normal", 0x8010000000000000'u64, true),
  ("smallest negative subnormal", 0x8000000000000001'u64, true),
  ("-infinity", BitsNegInf, true),
  ("negative quiet NaN", BitsNegQNaN, true),
  ("negative signaling NaN", BitsNegSNaN, true),
  ("lowest sign-1 NaN pattern", BitsNegInfEdge, true),
  ("all-ones pattern", BitsMaxPattern, true)
]

const NotSignNegCases = [
  ("+0.0", BitsPosZero, false),
  ("+1.0", BitsOne, false),
  ("smallest positive subnormal", BitsSubnormalMin, false),
  ("largest subnormal", BitsSubnormalMax, false),
  ("max finite (+)", BitsMaxFinite, false),
  ("+infinity", BitsPosInf, false),
  ("quiet NaN (+)", BitsQNaN, false),
  ("signaling NaN (+)", BitsSNaN, false),
  ("lowest sign-0 NaN pattern", BitsPosInfEdge, false),
  ("highest positive pattern", 0x7FFFFFFFFFFFFFFF'u64, false)
]

# (name, bit pattern, expected is_sign_positive)
const SignPosCases = [
  ("+0.0", BitsPosZero, true),
  ("+1.0", BitsOne, true),
  ("smallest positive subnormal", BitsSubnormalMin, true),
  ("largest subnormal", BitsSubnormalMax, true),
  ("max finite (+)", BitsMaxFinite, true),
  ("+infinity", BitsPosInf, true),
  ("quiet NaN (+)", BitsQNaN, true),
  ("signaling NaN (+)", BitsSNaN, true),
  ("lowest sign-0 NaN pattern", BitsPosInfEdge, true),
  ("highest positive pattern", 0x7FFFFFFFFFFFFFFF'u64, true)
]

const NotSignPosCases = [
  ("-0.0", BitsNegZero, false),
  ("-1.0", 0xBFF0000000000000'u64, false),
  ("largest finite magnitude (-)", BitsMaxFiniteNeg, false),
  ("smallest negative normal", 0x8010000000000000'u64, false),
  ("smallest negative subnormal", 0x8000000000000001'u64, false),
  ("-infinity", BitsNegInf, false),
  ("negative quiet NaN", BitsNegQNaN, false),
  ("negative signaling NaN", BitsNegSNaN, false),
  ("lowest sign-1 NaN pattern", BitsNegInfEdge, false),
  ("all-ones pattern", BitsMaxPattern, false)
]

# (name, bit pattern a, bit pattern b, expected a < b, expected a <= b)
const CmpCases = [
  ("+0 < +0", BitsPosZero, BitsPosZero, false, true),
  ("-0 <= +0", BitsNegZero, BitsPosZero, false, true),
  ("+0 <= -0", BitsPosZero, BitsNegZero, false, true),
  ("-0 <= -0", BitsNegZero, BitsNegZero, false, true),
  ("+0 < 1.0", BitsPosZero, BitsOne, true, true),
  ("1.0 < +0", BitsOne, BitsPosZero, false, false),
  ("-0 < 1.0", BitsNegZero, BitsOne, true, true),
  ("-1.0 < -0", 0xBFF0000000000000'u64, BitsNegZero, true, true),
  ("-0 < -1.0", BitsNegZero, 0xBFF0000000000000'u64, false, false),
  ("1.0 < 2.0", BitsOne, 0x4000000000000000'u64, true, true),
  ("2.0 < 1.0", 0x4000000000000000'u64, BitsOne, false, false),
  ("1.0 <= 1.0", BitsOne, BitsOne, false, true),
  ("-1.0 < -2.0", 0xBFF0000000000000'u64, 0xC000000000000000'u64, false, false),
  ("-2.0 < -1.0", 0xC000000000000000'u64, 0xBFF0000000000000'u64, true, true),
  ("max finite < +inf", BitsMaxFinite, BitsPosInf, true, true),
  ("-inf < -max finite", BitsNegInf, BitsMaxFiniteNeg, true, true),
  ("+inf <= +inf", BitsPosInf, BitsPosInf, false, true),
  ("-inf < +inf", BitsNegInf, BitsPosInf, true, true),
  ("+inf < -inf", BitsPosInf, BitsNegInf, false, false),
  ("+0 < smallest subnormal", BitsPosZero, BitsSubnormalMin, true, true),
  ("smallest subnormal < +0", BitsSubnormalMin, BitsPosZero, false, false),
  ("max finite < pos NaN neighbor", BitsMaxFinite, BitsPosInfEdge, false, false),
  ("qNaN < 1.0", BitsQNaN, BitsOne, false, false),
  ("1.0 < qNaN", BitsOne, BitsQNaN, false, false),
  ("qNaN <= qNaN", BitsQNaN, BitsQNaN, false, false),
  ("sNaN < -inf", BitsSNaN, BitsNegInf, false, false),
  ("-inf < sNaN", BitsNegInf, BitsSNaN, false, false),
  ("neg qNaN < -0", BitsNegQNaN, BitsNegZero, false, false)
]

# The exact lowering the lane produces (mirrors rustF64IsFinitePredicate).
func expectedFinitePredicate(x: IRExpr): IRExpr {.raises: [].} =
  let boolT = irTypeBool()
  func ltU(a, b: IRExpr): IRExpr {.raises: [].} =
    IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: a, binRhs: b)
  let posFinite = ltU(x, irLit(cast[int64](0x7FF0000000000000'u64)))
  let signClear = ltU(x, irLitU64(0x8000000000000000'u64))
  let negBelow = ltU(x, irLitU64(0xFFF0000000000000'u64))
  let negFinite = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
                   unaryArg: signClear),
    binRhs: negBelow)
  IRExpr(typ: boolT, kind: irBinOp, binOp: boOr, binLhs: posFinite,
         binRhs: negFinite)

# The exact NaN lowering the lane produces (mirrors rustF64IsNanPredicate):
# NaN iff exponent bits 52..62 are all ones and the fraction is non-zero.
func expectedNanPredicate(x: IRExpr): IRExpr {.raises: [].} =
  let boolT = irTypeBool()
  func ltU(a, b: IRExpr): IRExpr {.raises: [].} =
    IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: a, binRhs: b)
  func notB(a: IRExpr): IRExpr {.raises: [].} =
    IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot, unaryArg: a)
  let posBelowSign = ltU(x, irLitU64(0x8000000000000000'u64))
  let posAboveLo = notB(ltU(x, irLit(cast[int64](0x7FF0000000000001'u64))))
  let posNan = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: posBelowSign, binRhs: posAboveLo)
  let negNan = notB(ltU(x, irLitU64(0xFFF0000000000001'u64)))
  IRExpr(typ: boolT, kind: irBinOp, binOp: boOr, binLhs: posNan,
         binRhs: negNan)

# The exact infinity lowering the lane produces (mirrors
# rustF64IsInfinitePredicate): +-infinity are the two single patterns
# 0x7FF0000000000000 and 0xFFF0000000000000 (exponent all ones, fraction 0).
func expectedInfinitePredicate(x: IRExpr): IRExpr {.raises: [].} =
  let boolT = irTypeBool()
  func ltU(a, b: IRExpr): IRExpr {.raises: [].} =
    IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: a, binRhs: b)
  func notB(a: IRExpr): IRExpr {.raises: [].} =
    IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot, unaryArg: a)
  let posInf = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: notB(ltU(x, irLit(cast[int64](0x7FF0000000000000'u64)))),
    binRhs: ltU(x, irLit(cast[int64](0x7FF0000000000001'u64))))
  let negInf = IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd,
    binLhs: notB(ltU(x, irLitU64(0xFFF0000000000000'u64))),
    binRhs: ltU(x, irLitU64(0xFFF0000000000001'u64)))
  IRExpr(typ: boolT, kind: irBinOp, binOp: boOr, binLhs: posInf,
         binRhs: negInf)

# The exact sign-bit lowering the lane produces (mirrors
# rustF64IsSignNegativePredicate): not (x < 0x8000000000000000).
func expectedSignNegativePredicate(x: IRExpr): IRExpr {.raises: [].} =
  let boolT = irTypeBool()
  IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot,
    unaryArg: IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU,
      binLhs: x, binRhs: irLitU64(0x8000000000000000'u64)))

# The exact sign-bit lowering the lane produces (mirrors
# rustF64IsSignPositivePredicate): x < 0x8000000000000000.
func expectedSignPositivePredicate(x: IRExpr): IRExpr {.raises: [].} =
  let boolT = irTypeBool()
  IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU,
    binLhs: x, binRhs: irLitU64(0x8000000000000000'u64))

# The exact IEEE-754 equality lowering the lane produces (mirrors
# rustF64EqPredicate): neither operand NaN and (same bits or both zeros).
func expectedF64EqPredicate(a, b: IRExpr): IRExpr {.raises: [].} =
  let boolT = irTypeBool()
  func ltU(x, y: IRExpr): IRExpr {.raises: [].} =
    IRExpr(typ: boolT, kind: irBinOp, binOp: boLtU, binLhs: x, binRhs: y)
  func notB(x: IRExpr): IRExpr {.raises: [].} =
    IRExpr(typ: boolT, kind: irUnaryOp, unaryOp: uoNot, unaryArg: x)
  func andB(x, y: IRExpr): IRExpr {.raises: [].} =
    IRExpr(typ: boolT, kind: irBinOp, binOp: boAnd, binLhs: x, binRhs: y)
  func orB(x, y: IRExpr): IRExpr {.raises: [].} =
    IRExpr(typ: boolT, kind: irBinOp, binOp: boOr, binLhs: x, binRhs: y)
  let ltAB = ltU(a, b)
  let ltBA = ltU(b, a)
  let sameBits = andB(notB(ltAB), notB(ltBA))
  let aZero = orB(ltU(a, irLit(1)),
    andB(notB(ltU(a, irLitU64(0x8000000000000000'u64))),
         ltU(a, irLitU64(0x8000000000000001'u64))))
  let bZero = orB(ltU(b, irLit(1)),
    andB(notB(ltU(b, irLitU64(0x8000000000000000'u64))),
         ltU(b, irLitU64(0x8000000000000001'u64))))
  let notNanA = notB(rustF64IsNanPredicate(a))
  let notNanB = notB(rustF64IsNanPredicate(b))
  andB(andB(notNanA, notNanB), orB(sameBits, andB(aZero, bZero)))

proc z3Query(patternBits: uint64; expected: bool): string =
  ## One SMT query: x = <pattern> implies the lowered predicate equals the
  ## expected boolean. The caller checks that z3 reports `unsat` for the
  ## NEGATED claim (i.e. the predicate is correct at this pattern).
  let bv = irTypeBitVec64()
  let pred = rustF64IsFinitePredicate(irVar("x", bv))
  let hex = "#x" & toHex(cast[int64](patternBits), 16)
  let want = if expected: "#x0000000000000001" else: "#x0000000000000000"
  result = "(set-logic QF_BV)\n"
  result.add("(declare-fun x () (_ BitVec 64))\n")
  result.add("(define-fun is_finite_f ((x (_ BitVec 64))) (_ BitVec 64)\n")
  result.add("  (ite " & irExprToSmt(pred) &
    " #x0000000000000001 #x0000000000000000))\n")
  result.add("(assert (= x " & hex & "))\n")
  # Negated claim: the predicate DISAGREES with the expected value.
  result.add("(assert (not (= (is_finite_f x) " & want & ")))\n")
  result.add("(check-sat)\n")

proc z3QueryNan(patternBits: uint64; expected: bool): string =
  ## Same negated-claim SMT query for the NaN predicate.
  let bv = irTypeBitVec64()
  let pred = rustF64IsNanPredicate(irVar("x", bv))
  let hex = "#x" & toHex(cast[int64](patternBits), 16)
  let want = if expected: "#x0000000000000001" else: "#x0000000000000000"
  result = "(set-logic QF_BV)\n"
  result.add("(declare-fun x () (_ BitVec 64))\n")
  result.add("(define-fun is_nan_f ((x (_ BitVec 64))) (_ BitVec 64)\n")
  result.add("  (ite " & irExprToSmt(pred) &
    " #x0000000000000001 #x0000000000000000))\n")
  result.add("(assert (= x " & hex & "))\n")
  result.add("(assert (not (= (is_nan_f x) " & want & ")))\n")
  result.add("(check-sat)\n")

proc z3QueryInfinite(patternBits: uint64; expected: bool): string =
  ## Same negated-claim SMT query for the infinity predicate.
  let bv = irTypeBitVec64()
  let pred = rustF64IsInfinitePredicate(irVar("x", bv))
  let hex = "#x" & toHex(cast[int64](patternBits), 16)
  let want = if expected: "#x0000000000000001" else: "#x0000000000000000"
  result = "(set-logic QF_BV)\n"
  result.add("(declare-fun x () (_ BitVec 64))\n")
  result.add("(define-fun is_infinite_f ((x (_ BitVec 64))) (_ BitVec 64)\n")
  result.add("  (ite " & irExprToSmt(pred) &
    " #x0000000000000001 #x0000000000000000))\n")
  result.add("(assert (= x " & hex & "))\n")
  result.add("(assert (not (= (is_infinite_f x) " & want & ")))\n")
  result.add("(check-sat)\n")

proc z3QuerySignNegative(patternBits: uint64; expected: bool): string =
  ## Same negated-claim SMT query for the sign-bit predicate.
  let bv = irTypeBitVec64()
  let pred = rustF64IsSignNegativePredicate(irVar("x", bv))
  let hex = "#x" & toHex(cast[int64](patternBits), 16)
  let want = if expected: "#x0000000000000001" else: "#x0000000000000000"
  result = "(set-logic QF_BV)\n"
  result.add("(declare-fun x () (_ BitVec 64))\n")
  result.add("(define-fun is_sign_negative_f ((x (_ BitVec 64))) (_ BitVec 64)\n")
  result.add("  (ite " & irExprToSmt(pred) &
    " #x0000000000000001 #x0000000000000000))\n")
  result.add("(assert (= x " & hex & "))\n")
  result.add("(assert (not (= (is_sign_negative_f x) " & want & ")))\n")
  result.add("(check-sat)\n")

proc z3QuerySignPositive(patternBits: uint64; expected: bool): string =
  ## Same negated-claim SMT query for the sign-bit-clear predicate.
  let bv = irTypeBitVec64()
  let pred = rustF64IsSignPositivePredicate(irVar("x", bv))
  let hex = "#x" & toHex(cast[int64](patternBits), 16)
  let want = if expected: "#x0000000000000001" else: "#x0000000000000000"
  result = "(set-logic QF_BV)\n"
  result.add("(declare-fun x () (_ BitVec 64))\n")
  result.add("(define-fun is_sign_positive_f ((x (_ BitVec 64))) (_ BitVec 64)\n")
  result.add("  (ite " & irExprToSmt(pred) &
    " #x0000000000000001 #x0000000000000000))\n")
  result.add("(assert (= x " & hex & "))\n")
  result.add("(assert (not (= (is_sign_positive_f x) " & want & ")))\n")
  result.add("(check-sat)\n")

proc z3QueryLt(aBits, bBits: uint64; expected: bool): string =
  ## Same negated-claim SMT query for the IEEE-754 less-than predicate.
  let bv = irTypeBitVec64()
  let pred = rustF64LtPredicate(irVar("x", bv), irVar("y", bv))
  let hexA = "#x" & toHex(cast[int64](aBits), 16)
  let hexB = "#x" & toHex(cast[int64](bBits), 16)
  let want = if expected: "#x0000000000000001" else: "#x0000000000000000"
  result = "(set-logic QF_BV)\n"
  result.add("(declare-fun x () (_ BitVec 64))\n")
  result.add("(declare-fun y () (_ BitVec 64))\n")
  result.add("(define-fun lt_f ((x (_ BitVec 64)) (y (_ BitVec 64))) (_ BitVec 64)\n")
  result.add("  (ite " & irExprToSmt(pred) &
    " #x0000000000000001 #x0000000000000000))\n")
  result.add("(assert (= x " & hexA & "))\n")
  result.add("(assert (= y " & hexB & "))\n")
  result.add("(assert (not (= (lt_f x y) " & want & ")))\n")
  result.add("(check-sat)\n")

proc z3QueryLe(aBits, bBits: uint64; expected: bool): string =
  ## Same negated-claim SMT query for the IEEE-754 less-or-equal predicate.
  let bv = irTypeBitVec64()
  let pred = rustF64LePredicate(irVar("x", bv), irVar("y", bv))
  let hexA = "#x" & toHex(cast[int64](aBits), 16)
  let hexB = "#x" & toHex(cast[int64](bBits), 16)
  let want = if expected: "#x0000000000000001" else: "#x0000000000000000"
  result = "(set-logic QF_BV)\n"
  result.add("(declare-fun x () (_ BitVec 64))\n")
  result.add("(declare-fun y () (_ BitVec 64))\n")
  result.add("(define-fun le_f ((x (_ BitVec 64)) (y (_ BitVec 64))) (_ BitVec 64)\n")
  result.add("  (ite " & irExprToSmt(pred) &
    " #x0000000000000001 #x0000000000000000))\n")
  result.add("(assert (= x " & hexA & "))\n")
  result.add("(assert (= y " & hexB & "))\n")
  result.add("(assert (not (= (le_f x y) " & want & ")))\n")
  result.add("(check-sat)\n")

proc z3QueryEq(aBits, bBits: uint64; expected: bool): string =
  ## Same negated-claim SMT query for the IEEE-754 equality predicate.
  let bv = irTypeBitVec64()
  let pred = rustF64EqPredicate(irVar("x", bv), irVar("y", bv))
  let hexA = "#x" & toHex(cast[int64](aBits), 16)
  let hexB = "#x" & toHex(cast[int64](bBits), 16)
  let want = if expected: "#x0000000000000001" else: "#x0000000000000000"
  result = "(set-logic QF_BV)\n"
  result.add("(declare-fun x () (_ BitVec 64))\n")
  result.add("(declare-fun y () (_ BitVec 64))\n")
  result.add("(define-fun eq_f ((x (_ BitVec 64)) (y (_ BitVec 64))) (_ BitVec 64)\n")
  result.add("  (ite " & irExprToSmt(pred) &
    " #x0000000000000001 #x0000000000000000))\n")
  result.add("(assert (= x " & hexA & "))\n")
  result.add("(assert (= y " & hexB & "))\n")
  result.add("(assert (not (= (eq_f x y) " & want & ")))\n")
  result.add("(check-sat)\n")

proc z3QueryExpClass(bits: uint64; predName: string; expected: bool): string =
  ## Negated-claim SMT query for the v1.18 exponent-class predicates.
  let bv = irTypeBitVec64()
  let x = irVar("x", bv)
  let pred = if predName == "is_normal": rustF64IsNormalPredicate(x)
             else: rustF64IsSubnormalPredicate(x)
  let hex = "#x" & toHex(cast[int64](bits), 16)
  let want = if expected: "#x0000000000000001" else: "#x0000000000000000"
  result = "(set-logic QF_BV)\n"
  result.add("(declare-fun x () (_ BitVec 64))\n")
  result.add("(define-fun " & predName & "_f ((x (_ BitVec 64))) (_ BitVec 64)\n")
  result.add("  (ite " & irExprToSmt(pred) &
    " #x0000000000000001 #x0000000000000000))\n")
  result.add("(assert (= x " & hex & "))\n")
  result.add("(assert (not (= (" & predName & "_f x) " & want & ")))\n")
  result.add("(check-sat)\n")

proc z3QueryAbs(inBits, outBits: uint64): string =
  ## Negated-claim SMT query: assert the input pattern, assert the abs result
  ## differs from the expected output token, expect UNSAT.
  let bv = irTypeBitVec64()
  let expr = rustF64AbsExpr(irVar("x", bv))
  let hexIn = "#x" & toHex(cast[int64](inBits), 16)
  let hexOut = "#x" & toHex(cast[int64](outBits), 16)
  result = "(set-logic QF_BV)\n"
  result.add("(declare-fun x () (_ BitVec 64))\n")
  result.add("(define-fun abs_f ((x (_ BitVec 64))) (_ BitVec 64)\n")
  result.add("  " & irExprToSmt(expr) & ")\n")
  result.add("(assert (= x " & hexIn & "))\n")
  result.add("(assert (not (= (abs_f x) " & hexOut & ")))\n")
  result.add("(check-sat)\n")

proc runZ3(script: string): string =
  let z3 = (if findExe("z3").len > 0: findExe("z3")
            else: getHomeDir() / ".local" / "bin" / "z3")
  let path = getTempDir() / ("axiom_f64_isfinite_" & $getCurrentProcessId() &
    ".smt2")
  writeFile(path, script)
  try:
    let (outp, code) = execCmdEx(quoteShell(z3) & " " & quoteShell(path))
    if code != 0: return "z3-exit-" & $code & ": " & outp
    outp.strip()
  finally:
    try: removeFile(path)
    except CatchableError: discard  # axiom:best-effort(test temp cleanup - does not affect verdict)

# ---------------------------------------------------------------------------
# Suite 1: the exact predicate lowering (pure, always runs)
# ---------------------------------------------------------------------------

suite "issue #984 v1.9 - the IEEE-754 is_finite predicate lowering":

  test "the predicate is the exact exponent-bits test over the token domain":
    let bv = irTypeBitVec64()
    let x = irVar("x", bv)
    let pred = rustF64IsFinitePredicate(x)
    # Structure: or(x < 0x7FF0..., and(not(x < 2^63), x < 0xFFF0...))
    check pred.kind == irBinOp
    check pred.binOp == boOr
    check pred.typ != nil and pred.typ.kind == irtBool
    let smt = irExprToSmt(pred)
    check smt == "(or (bvult x #x7FF0000000000000) (and (not (bvult x " &
      "#x8000000000000000)) (bvult x #xFFF0000000000000)))"
    # The lowering must be IDENTICAL to the reference shape used by the
    # Lean extractor (byte agreement is what INV-4 measures).
    check canonicalizePredicate(pred) ==
      canonicalizePredicate(expectedFinitePredicate(x))

  test "SMT semantics: finite values are finite; Inf/NaN are not (real z3)":
    if not z3Present:
      skip()
    for (name, bits, expected) in FiniteCases:
      let outp = runZ3(z3Query(bits, expected))
      check outp == "unsat"
    for (name, bits, expected) in NonFiniteCases:
      let outp = runZ3(z3Query(bits, expected))
      check outp == "unsat"

  test "SMT negative control: a WRONG expected value is SAT (not vacuous)":
    if not z3Present:
      skip()
    # +inf is NOT finite: asserting that it IS finite must be SAT.
    let badFinite = z3Query(BitsPosInf, true)
    check runZ3(badFinite) == "sat"
    # 0.0 IS finite: asserting that it is NOT finite must be SAT.
    let badInf = z3Query(BitsPosZero, false)
    check runZ3(badInf) == "sat"

# ---------------------------------------------------------------------------
# Suite 1b: the v1.10 NaN predicate lowering (pure, always runs)
# ---------------------------------------------------------------------------

suite "issue #984 v1.10 - the IEEE-754 is_nan predicate lowering":

  test "the predicate is the exact exponent+fraction test over the token domain":
    let bv = irTypeBitVec64()
    let x = irVar("x", bv)
    let pred = rustF64IsNanPredicate(x)
    check pred.kind == irBinOp
    check pred.binOp == boOr
    check pred.typ != nil and pred.typ.kind == irtBool
    let smt = irExprToSmt(pred)
    check smt == "(or (and (bvult x #x8000000000000000) (not (bvult x " &
      "#x7FF0000000000001))) (not (bvult x #xFFF0000000000001)))"
    # The lowering must be IDENTICAL to the reference shape used by the
    # Lean extractor (byte agreement is what INV-4 measures).
    check canonicalizePredicate(pred) ==
      canonicalizePredicate(expectedNanPredicate(x))

  test "SMT semantics: NaN patterns are NaN; Inf/finite are not (real z3)":
    if not z3Present:
      skip()
    for (name, bits, expected) in NanCases:
      let outp = runZ3(z3QueryNan(bits, expected))
      check outp == "unsat"
    for (name, bits, expected) in NotNanCases:
      let outp = runZ3(z3QueryNan(bits, expected))
      check outp == "unsat"

  test "SMT negative control: a WRONG expected value is SAT (not vacuous)":
    if not z3Present:
      skip()
    # +inf is NOT NaN: asserting that it IS NaN must be SAT.
    check runZ3(z3QueryNan(BitsPosInf, true)) == "sat"
    # quiet NaN IS NaN: asserting that it is NOT NaN must be SAT.
    check runZ3(z3QueryNan(BitsQNaN, false)) == "sat"
    # +0.0 is NOT NaN: asserting that it IS NaN must be SAT.
    check runZ3(z3QueryNan(BitsPosZero, true)) == "sat"

# ---------------------------------------------------------------------------
# Suite 1c: the v1.11 infinity predicate lowering (pure, always runs)
# ---------------------------------------------------------------------------

suite "issue #984 v1.11 - the IEEE-754 is_infinite predicate lowering":

  test "the predicate is the exact two-pattern test over the token domain":
    let bv = irTypeBitVec64()
    let x = irVar("x", bv)
    let pred = rustF64IsInfinitePredicate(x)
    check pred.kind == irBinOp
    check pred.binOp == boOr
    check pred.typ != nil and pred.typ.kind == irtBool
    let smt = irExprToSmt(pred)
    check smt == "(or (and (not (bvult x #x7FF0000000000000)) (bvult x " &
      "#x7FF0000000000001)) (and (not (bvult x #xFFF0000000000000)) " &
      "(bvult x #xFFF0000000000001)))"
    # The lowering must be IDENTICAL to the reference shape used by the
    # Lean extractor (byte agreement is what INV-4 measures).
    check canonicalizePredicate(pred) ==
      canonicalizePredicate(expectedInfinitePredicate(x))

  test "SMT semantics: +-infinity are infinite; finite and NaN are not (real z3)":
    if not z3Present:
      skip()
    for (name, bits, expected) in InfCases:
      let outp = runZ3(z3QueryInfinite(bits, expected))
      check outp == "unsat"
    for (name, bits, expected) in NonInfCases:
      let outp = runZ3(z3QueryInfinite(bits, expected))
      check outp == "unsat"

  test "SMT negative control: a WRONG expected value is SAT (not vacuous)":
    if not z3Present:
      skip()
    # max finite is NOT infinite: asserting that it IS must be SAT.
    check runZ3(z3QueryInfinite(BitsMaxFinite, true)) == "sat"
    # +infinity IS infinite: asserting that it is NOT must be SAT.
    check runZ3(z3QueryInfinite(BitsPosInf, false)) == "sat"
    # the lowest NaN pattern is NOT infinite: asserting that it IS must be SAT.
    check runZ3(z3QueryInfinite(BitsPosInfEdge, true)) == "sat"

# ---------------------------------------------------------------------------
# Suite 1d: the v1.12 IEEE-754 equality predicate lowering (pure, always runs)
# ---------------------------------------------------------------------------

suite "issue #984 v1.12 - the IEEE-754 equality predicate lowering":

  test "the predicate is the exact IEEE-754 equality test over the token domain":
    let bv = irTypeBitVec64()
    let x = irVar("x", bv)
    let y = irVar("y", bv)
    let pred = rustF64EqPredicate(x, y)
    check pred.kind == irBinOp
    check pred.binOp == boAnd
    check pred.typ != nil and pred.typ.kind == irtBool
    let smt = irExprToSmt(pred)
    check smt.contains("bvult x y")
    check smt.contains("bvult x #x0000000000000001")
    check smt.contains("bvult x #x7FF0000000000001")
    check smt.contains("bvult y #xFFF0000000000001")
    # The lowering must be IDENTICAL to the reference shape used by the
    # Lean extractor (byte agreement is what INV-4 measures).
    check canonicalizePredicate(pred) ==
      canonicalizePredicate(expectedF64EqPredicate(x, y))

  test "SMT semantics: IEEE-754 equality pairs (real z3)":
    if not z3Present:
      skip()
    for (name, aBits, bBits, expected) in EqCases:
      let outp = runZ3(z3QueryEq(aBits, bBits, expected))
      check outp == "unsat"

  test "SMT negative control: a WRONG expected value is SAT (not vacuous)":
    if not z3Present:
      skip()
    # +0.0 == -0.0 is TRUE: asserting NOT equal must be SAT.
    check runZ3(z3QueryEq(BitsPosZero, BitsNegZero, false)) == "sat"
    # a NaN compared with ITSELF is FALSE: asserting equal must be SAT.
    check runZ3(z3QueryEq(BitsQNaN, BitsQNaN, true)) == "sat"
    # 1.0 == 2.0 is FALSE: asserting equal must be SAT.
    check runZ3(z3QueryEq(BitsOne, 0x4000000000000000'u64, true)) == "sat"

# ---------------------------------------------------------------------------
# Suite 1e: the v1.13 sign-bit predicate lowering (pure, always runs)
# ---------------------------------------------------------------------------

suite "issue #984 v1.13 - the IEEE-754 is_sign_negative predicate lowering":

  test "the predicate is the exact sign-bit test over the token domain":
    let bv = irTypeBitVec64()
    let x = irVar("x", bv)
    let pred = rustF64IsSignNegativePredicate(x)
    check pred.kind == irUnaryOp
    check pred.unaryOp == uoNot
    check pred.typ != nil and pred.typ.kind == irtBool
    let smt = irExprToSmt(pred)
    check smt == "(not (bvult x #x8000000000000000))"
    # The lowering must be IDENTICAL to the reference shape used by the
    # Lean extractor (byte agreement is what INV-4 measures).
    check canonicalizePredicate(pred) ==
      canonicalizePredicate(expectedSignNegativePredicate(x))

  test "SMT semantics: negative patterns are negative; positive are not (real z3)":
    if not z3Present:
      skip()
    for (name, bits, expected) in SignNegCases:
      let outp = runZ3(z3QuerySignNegative(bits, expected))
      check outp == "unsat"
    for (name, bits, expected) in NotSignNegCases:
      let outp = runZ3(z3QuerySignNegative(bits, expected))
      check outp == "unsat"

  test "SMT negative control: a WRONG expected value is SAT (not vacuous)":
    if not z3Present:
      skip()
    # -0.0 IS sign-negative: asserting that it is NOT must be SAT.
    check runZ3(z3QuerySignNegative(BitsNegZero, false)) == "sat"
    # +0.0 is NOT sign-negative: asserting that it IS must be SAT.
    check runZ3(z3QuerySignNegative(BitsPosZero, true)) == "sat"
    # max finite (+) is NOT sign-negative: asserting that it IS must be SAT.
    check runZ3(z3QuerySignNegative(BitsMaxFinite, true)) == "sat"

# ---------------------------------------------------------------------------
# Suite 1f: the v1.15 IEEE-754 ordering predicates lowering (pure, always runs)
# ---------------------------------------------------------------------------

suite "issue #984 v1.15 - the IEEE-754 f64 ordering predicates lowering":

  test "the predicates are the exact bit-pattern order tests":
    let bv = irTypeBitVec64()
    let x = irVar("x", bv)
    let y = irVar("y", bv)
    let lt = rustF64LtPredicate(x, y)
    check lt.kind == irBinOp
    check lt.binOp == boAnd
    check lt.typ != nil and lt.typ.kind == irtBool
    let smt = irExprToSmt(lt)
    check smt.contains("bvult x y")
    check smt.contains("bvult y x")
    check smt.contains("bvult x #x8000000000000000")
    check smt.contains("bvult y #x8000000000000000")
    check smt.contains("bvult x #x0000000000000001")
    check smt.contains("bvult y #x0000000000000001")
    let le = rustF64LePredicate(x, y)
    check le.kind == irBinOp
    check le.binOp == boOr
    check irExprToSmt(le) == "(or " & smt & " " &
      irExprToSmt(rustF64EqPredicate(x, y)) & ")"
    # The lowering is IDENTICAL to the reference shape built from the
    # already-proven comparison predicates (byte agreement of both legs).
    let rebuiltLe = IRExpr(typ: irTypeBool(), kind: irBinOp, binOp: boOr,
      binLhs: rustF64LtPredicate(x, y),
      binRhs: rustF64EqPredicate(x, y))
    check canonicalizePredicate(le) == canonicalizePredicate(rebuiltLe)

  test "SMT semantics: IEEE-754 ordering pairs (real z3)":
    if not z3Present:
      skip()
    for (name, aBits, bBits, ltExp, leExp) in CmpCases:
      check runZ3(z3QueryLt(aBits, bBits, ltExp)) == "unsat"
      check runZ3(z3QueryLe(aBits, bBits, leExp)) == "unsat"

  test "SMT negative control: a WRONG expected ordering value is SAT":
    if not z3Present:
      skip()
    # -0.0 is NOT less than +0.0: asserting less must be SAT.
    check runZ3(z3QueryLt(BitsNegZero, BitsPosZero, true)) == "sat"
    # 1.0 is NOT <= qNaN: asserting <= must be SAT.
    check runZ3(z3QueryLe(BitsOne, BitsQNaN, true)) == "sat"
    # +2.0 IS greater than +1.0: asserting +2.0 <= +1.0 must be SAT.
    check runZ3(z3QueryLe(0x4000000000000000'u64, BitsOne, true)) == "sat"

# ---------------------------------------------------------------------------
# Suite 1g: the v1.16 sign-bit-clear predicate lowering (pure, always runs)
# ---------------------------------------------------------------------------

suite "issue #984 v1.16 - the IEEE-754 is_sign_positive predicate lowering":

  test "the predicate is the exact sign-bit-clear test over the token domain":
    let bv = irTypeBitVec64()
    let x = irVar("x", bv)
    let pred = rustF64IsSignPositivePredicate(x)
    check pred.kind == irBinOp
    check pred.binOp == boLtU
    check pred.typ != nil and pred.typ.kind == irtBool
    let smt = irExprToSmt(pred)
    check smt == "(bvult x #x8000000000000000)"
    check canonicalizePredicate(pred) ==
      canonicalizePredicate(expectedSignPositivePredicate(x))

  test "SMT semantics: sign-clear patterns are positive; sign-set are not (real z3)":
    if not z3Present:
      skip()
    for (name, bits, expected) in SignPosCases:
      let outp = runZ3(z3QuerySignPositive(bits, expected))
      check outp == "unsat"
    for (name, bits, expected) in NotSignPosCases:
      let outp = runZ3(z3QuerySignPositive(bits, expected))
      check outp == "unsat"

  test "SMT negative control: a WRONG expected value is SAT (not vacuous)":
    if not z3Present:
      skip()
    # -0.0 is NOT sign-positive: asserting that it IS must be SAT.
    check runZ3(z3QuerySignPositive(BitsNegZero, true)) == "sat"
    # +0.0 IS sign-positive: asserting that it is NOT must be SAT.
    check runZ3(z3QuerySignPositive(BitsPosZero, false)) == "sat"
    # -infinity is NOT sign-positive: asserting that it IS must be SAT.
    check runZ3(z3QuerySignPositive(BitsNegInf, true)) == "sat"

# ---------------------------------------------------------------------------
# Suite 1h: the v1.18 exponent-class predicates (pure, always runs)
# ---------------------------------------------------------------------------

const
  ExpNormalCases = [
    ("1.0", BitsOne),
    ("max finite (+)", BitsMaxFinite),
    ("max finite (-)", BitsMaxFiniteNeg),
    ("smallest positive normal", 0x0010000000000000'u64),
    ("smallest negative normal", 0x8010000000000000'u64),
    ("largest negative normal magnitude", 0xFFEFFFFFFFFFFFFF'u64),
    ("pi-ish normal", 0x400921FB54442D18'u64),
    ("negative 1.0", 0xBFF0000000000000'u64)
  ]

  ExpSubnormalCases = [
    ("smallest positive subnormal", BitsSubnormalMin),
    ("largest positive subnormal", BitsSubnormalMax),
    ("largest negative subnormal magnitude", 0x800FFFFFFFFFFFFF'u64),
    ("smallest negative subnormal", 0x8000000000000001'u64)
  ]

  ExpNeitherCases = [
    ("+0.0", BitsPosZero),
    ("-0.0", BitsNegZero),
    ("+infinity", BitsPosInf),
    ("-infinity", BitsNegInf),
    ("quiet NaN (+)", BitsQNaN),
    ("quiet NaN (-)", BitsNegQNaN),
    ("signaling NaN (+)", BitsSNaN),
    ("signaling NaN (-)", BitsNegSNaN),
    ("all-ones pattern", BitsMaxPattern)
  ]

suite "issue #984 v1.18 - the IEEE-754 is_normal / is_subnormal predicate lowering":

  test "is_subnormal is the exact 0 < x < min-normal or negative-band test":
    let bv = irTypeBitVec64()
    let x = irVar("x", bv)
    let pred = rustF64IsSubnormalPredicate(x)
    check pred.kind == irBinOp and pred.binOp == boOr
    check pred.typ != nil and pred.typ.kind == irtBool
    let smt = irExprToSmt(pred)
    check smt.contains("(bvult x #x0010000000000000)")
    check smt.contains("(not (bvult x #x0000000000000001))")
    check smt.contains("(bvult x #x8010000000000000)")
    check smt.contains("(bvult x #x8000000000000001)")

  test "is_normal is finite and exponent-not-zero (not the bare is_finite)":
    let bv = irTypeBitVec64()
    let x = irVar("x", bv)
    let pred = rustF64IsNormalPredicate(x)
    check pred.kind == irBinOp and pred.binOp == boAnd
    check pred.typ != nil and pred.typ.kind == irtBool
    let smt = irExprToSmt(pred)
    check smt.contains("bvult x #x0010000000000000")
    check smt.contains("bvult x #x8010000000000000")
    # strictly stronger than finiteness alone: is_normal implies is_finite
    check canonicalizePredicate(pred) !=
      canonicalizePredicate(rustF64IsFinitePredicate(x))

  test "SMT semantics: class partition over 20 measured patterns (real z3)":
    if not z3Present:
      skip()
    for (name, bits) in ExpNormalCases:
      check runZ3(z3QueryExpClass(bits, "is_normal", true)) == "unsat"
      check runZ3(z3QueryExpClass(bits, "is_subnormal", false)) == "unsat"
    for (name, bits) in ExpSubnormalCases:
      check runZ3(z3QueryExpClass(bits, "is_subnormal", true)) == "unsat"
      check runZ3(z3QueryExpClass(bits, "is_normal", false)) == "unsat"
    for (name, bits) in ExpNeitherCases:
      check runZ3(z3QueryExpClass(bits, "is_normal", false)) == "unsat"
      check runZ3(z3QueryExpClass(bits, "is_subnormal", false)) == "unsat"

  test "SMT negative control: a WRONG class expectation is SAT":
    if not z3Present:
      skip()
    # +0.0 is neither normal nor subnormal.
    check runZ3(z3QueryExpClass(BitsPosZero, "is_normal", true)) == "sat"
    check runZ3(z3QueryExpClass(BitsPosZero, "is_subnormal", true)) == "sat"
    # smallest subnormal is not normal; 1.0 is not subnormal.
    check runZ3(z3QueryExpClass(BitsSubnormalMin, "is_normal", true)) == "sat"
    check runZ3(z3QueryExpClass(BitsOne, "is_subnormal", true)) == "sat"
    # NaN and infinity are neither.
    check runZ3(z3QueryExpClass(BitsQNaN, "is_normal", true)) == "sat"
    check runZ3(z3QueryExpClass(BitsNegInf, "is_subnormal", true)) == "sat"

# ---------------------------------------------------------------------------
# Suite 1i: the v1.19 f64 abs expression (pure, always runs)
# ---------------------------------------------------------------------------

suite "issue #984 v1.19 - the IEEE-754 f64 abs lowering":

  test "abs is ite(sign bit clear, x, x - 2^63) over the token domain":
    let bv = irTypeBitVec64()
    let x = irVar("x", bv)
    let e = rustF64AbsExpr(x)
    check e.kind == irIf
    check e.typ != nil and e.typ.kind == irtBitVec64
    check e.ifCond.kind == irBinOp and e.ifCond.binOp == boLtU
    check e.ifCond.typ != nil and e.ifCond.typ.kind == irtBool
    check e.ifThen == x
    check e.ifElse.kind == irBinOp and e.ifElse.binOp == boSub
    check canonicalizePredicate(e) ==
      canonicalizePredicate(IRExpr(typ: irTypeBitVec64(), kind: irIf,
        ifCond: IRExpr(typ: irTypeBool(), kind: irBinOp, binOp: boLtU,
          binLhs: x, binRhs: irLitU64(0x8000000000000000'u64)),
        ifThen: x,
        ifElse: IRExpr(typ: irTypeBitVec64(), kind: irBinOp, binOp: boSub,
          binLhs: x, binRhs: irLitU64(0x8000000000000000'u64))))

  test "SMT semantics: abs clears bit 63 on measured patterns (real z3)":
    if not z3Present:
      skip()
    # (pattern, expected abs pattern)
    let absCases = [
      (BitsPosZero, BitsPosZero),
      (BitsNegZero, BitsPosZero),
      (BitsOne, BitsOne),
      (0xBFF0000000000000'u64, BitsOne),
      (BitsSubnormalMin, BitsSubnormalMin),
      (0x8000000000000001'u64, BitsSubnormalMin),
      (BitsMaxFinite, BitsMaxFinite),
      (BitsMaxFiniteNeg, BitsMaxFinite),
      (BitsPosInf, BitsPosInf),
      (BitsNegInf, BitsPosInf),
      (BitsQNaN, BitsQNaN),
      (BitsNegQNaN, BitsQNaN),
      (BitsNegSNaN, BitsSNaN),
      (BitsMaxPattern, 0x7FFFFFFFFFFFFFFF'u64),
      (0x800FFFFFFFFFFFFF'u64, BitsSubnormalMax)
    ]
    for (inBits, outBits) in absCases:
      check runZ3(z3QueryAbs(inBits, outBits)) == "unsat"

  test "SMT negative control: a WRONG abs result is SAT":
    if not z3Present:
      skip()
    # abs(-1.0) is +1.0, not -1.0
    check runZ3(z3QueryAbs(0xBFF0000000000000'u64,
      0xBFF0000000000000'u64)) == "sat"
    # abs(-0.0) is +0.0, not -0.0
    check runZ3(z3QueryAbs(BitsNegZero, BitsNegZero)) == "sat"
    # abs(+1.0) is +1.0, not 0.0
    check runZ3(z3QueryAbs(BitsOne, BitsPosZero)) == "sat"

# ---------------------------------------------------------------------------
# Suite 2: spec grammar - `is_finite(...)` admitted only on f64
# ---------------------------------------------------------------------------

suite "issue #984 v1.9 - spec grammar is_finite(<f64 term>)":

  let f = rustF64Type()
  let envF = @[(name: "x", ty: f)]

  test "is_finite(x) parses to the exact predicate on an f64 operand":
    let r = parseClosedSpecPost("is_finite(x)", envF, rustBoolType())
    check r.ok
    check r.isProp
    check r.sort.kind == rtyBool
    check canonicalizePredicate(r.expr) ==
      canonicalizePredicate(rustF64IsFinitePredicate(irVar("x",
        irTypeBitVec64())))

  test "is_finite composes with ==, !=, !, &&, || and parentheses":
    check parseClosedSpecPost("result == is_finite(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("result != is_finite(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("!is_finite(x)", envF, rustBoolType()).ok
    check parseClosedSpecPost("is_finite(x) && result", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_finite(x) || is_finite(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("(is_finite(x))", envF, rustBoolType()).ok
    check parseClosedSpecPost("is_finite( (x) )", envF,
      rustBoolType()).ok

  test "is_finite on a non-f64 operand fails closed":
    let envU64 = @[(name: "x", ty: rustU64Type())]
    let envBool = @[(name: "x", ty: rustBoolType())]
    check not parseClosedSpecPost("is_finite(x)", envU64,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_finite(x)", envBool,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_finite(1)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_finite(true)", envF,
      rustBoolType()).ok
    # `result` typed f64 IS a valid is_finite operand (the postcondition's
    # result place carries the subject's f64 return type).
    check parseClosedSpecPost("is_finite(result)", envF, f).ok
    # but with a non-f64 result type it fails closed
    check not parseClosedSpecPost("is_finite(result)", envF,
      rustBoolType()).ok
    # unknown identifier / malformed call shapes
    check not parseClosedSpecPost("is_finite(y)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_finite(x", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_finite()", envF,
      rustBoolType()).ok

  test "still-unsupported float operations fail closed in specs":
    check not parseClosedSpecPost("result < 1", envF, f).ok
    check not parseClosedSpecPost("result <= 1", envF, f).ok
    check not parseClosedSpecPost("result + x == x", envF, f).ok
    check not parseClosedSpecPost("result == 0", envF, f).ok
    check not parseClosedSpecPost("is_positive(x)", envF,
      rustBoolType()).ok
    # bitwise identity equality is UNCHANGED by this slice
    check parseClosedSpecPost("result == x", envF, f).ok
    check parseClosedSpecPost("result != x", envF, f).ok
    check not parseClosedSpecPost("result == x", envF,
      rustU64Type()).ok

# ---------------------------------------------------------------------------
# Suite 2b: spec grammar - `is_nan(...)` (v1.10) admitted only on f64
# ---------------------------------------------------------------------------

suite "issue #984 v1.10 - spec grammar is_nan(<f64 term>)":

  let f = rustF64Type()
  let envF = @[(name: "x", ty: f)]

  test "is_nan(x) parses to the exact predicate on an f64 operand":
    let r = parseClosedSpecPost("is_nan(x)", envF, rustBoolType())
    check r.ok
    check r.isProp
    check r.sort.kind == rtyBool
    check canonicalizePredicate(r.expr) ==
      canonicalizePredicate(rustF64IsNanPredicate(irVar("x",
        irTypeBitVec64())))

  test "is_nan composes with ==, !=, !, &&, || and parentheses":
    check parseClosedSpecPost("result == is_nan(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("result != is_nan(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("!is_nan(x)", envF, rustBoolType()).ok
    check parseClosedSpecPost("is_nan(x) && result", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_nan(x) || is_nan(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("(is_nan(x))", envF, rustBoolType()).ok
    check parseClosedSpecPost("is_nan( (x) )", envF, rustBoolType()).ok
    # `is_nan` and `is_finite` compose with each other (disjoint predicates)
    check parseClosedSpecPost("is_nan(x) || is_finite(x)", envF,
      rustBoolType()).ok

  test "is_nan on a non-f64 operand fails closed":
    let envU64 = @[(name: "x", ty: rustU64Type())]
    let envBool = @[(name: "x", ty: rustBoolType())]
    check not parseClosedSpecPost("is_nan(x)", envU64, rustBoolType()).ok
    check not parseClosedSpecPost("is_nan(x)", envBool, rustBoolType()).ok
    check not parseClosedSpecPost("is_nan(1)", envF, rustBoolType()).ok
    check not parseClosedSpecPost("is_nan(true)", envF, rustBoolType()).ok
    # `result` typed f64 IS a valid is_nan operand (the postcondition's
    # result place carries the subject's f64 return type).
    check parseClosedSpecPost("is_nan(result)", envF, f).ok
    # but with a non-f64 result type it fails closed
    check not parseClosedSpecPost("is_nan(result)", envF,
      rustBoolType()).ok
    # unknown identifier / malformed call shapes
    check not parseClosedSpecPost("is_nan(y)", envF, rustBoolType()).ok
    check not parseClosedSpecPost("is_nan(x", envF, rustBoolType()).ok
    check not parseClosedSpecPost("is_nan()", envF, rustBoolType()).ok

  test "still-unsupported float predicate is_positive stays fail-closed":
    check not parseClosedSpecPost("is_positive(x)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("result < 1", envF, f).ok
    check not parseClosedSpecPost("result + x == x", envF, f).ok
    # bitwise identity equality is UNCHANGED by this slice
    check parseClosedSpecPost("result == x", envF, f).ok
    check parseClosedSpecPost("result != x", envF, f).ok

# ---------------------------------------------------------------------------
# Suite 2c: spec grammar - `is_infinite(...)` (v1.11) admitted only on f64
# ---------------------------------------------------------------------------

suite "issue #984 v1.11 - spec grammar is_infinite(<f64 term>)":

  let f = rustF64Type()
  let envF = @[(name: "x", ty: f)]

  test "is_infinite(x) parses to the exact predicate on an f64 operand":
    let r = parseClosedSpecPost("is_infinite(x)", envF, rustBoolType())
    check r.ok
    check r.isProp
    check r.sort.kind == rtyBool
    check canonicalizePredicate(r.expr) ==
      canonicalizePredicate(rustF64IsInfinitePredicate(irVar("x",
        irTypeBitVec64())))

  test "is_infinite composes with ==, !=, !, &&, || and parentheses":
    check parseClosedSpecPost("result == is_infinite(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("result != is_infinite(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("!is_infinite(x)", envF, rustBoolType()).ok
    check parseClosedSpecPost("is_infinite(x) && result", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_infinite(x) || is_infinite(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("(is_infinite(x))", envF, rustBoolType()).ok
    check parseClosedSpecPost("is_infinite( (x) )", envF, rustBoolType()).ok
    check parseClosedSpecPost("is_infinite(x) || is_finite(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_infinite(x) && !is_nan(x)", envF,
      rustBoolType()).ok

  test "is_infinite on a non-f64 operand fails closed":
    let envU64 = @[(name: "x", ty: rustU64Type())]
    let envBool = @[(name: "x", ty: rustBoolType())]
    check not parseClosedSpecPost("is_infinite(x)", envU64,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_infinite(x)", envBool,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_infinite(1)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_infinite(true)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_infinite(result)", envF, f).ok
    check not parseClosedSpecPost("is_infinite(result)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_infinite(y)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_infinite(x", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_infinite()", envF,
      rustBoolType()).ok

  test "still-unsupported float predicate is_positive stays fail-closed":
    check not parseClosedSpecPost("is_positive(x)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("result < 1", envF, f).ok
    check not parseClosedSpecPost("result + x == x", envF, f).ok
    check parseClosedSpecPost("result == x", envF, f).ok
    check parseClosedSpecPost("result != x", envF, f).ok

# ---------------------------------------------------------------------------
# Suite 2d: spec grammar - IEEE-754 f64 equality (v1.12)
# ---------------------------------------------------------------------------

suite "issue #984 v1.12 - spec grammar IEEE-754 f64 equality":

  let f = rustF64Type()
  let envF = @[(name: "x", ty: f), (name: "y", ty: f)]
  let bv = irTypeBitVec64()

  test "x == y lowers to the exact IEEE-754 equality predicate":
    let r = parseClosedSpecPost("x == y", envF, rustBoolType())
    check r.ok
    check r.isProp
    check r.sort.kind == rtyBool
    check canonicalizePredicate(r.expr) ==
      canonicalizePredicate(rustF64EqPredicate(irVar("x", bv),
        irVar("y", bv)))

  test "x != y is the IEEE-754 inequality (complement of equality)":
    let r = parseClosedSpecPost("x != y", envF, rustBoolType())
    check r.ok
    check r.isProp
    check canonicalizePredicate(r.expr) ==
      canonicalizePredicate(irNot(rustF64EqPredicate(irVar("x", bv),
        irVar("y", bv))))

  test "result == (x == y) composes for a bool-returning subject":
    let r = parseClosedSpecPost("result == (x == y)", envF, rustBoolType())
    check r.ok
    check r.isProp
    let r2 = parseClosedSpecPost("result == (x != y)", envF, rustBoolType())
    check r2.ok

  test "non-f64 equality remains the scalar/opaque equality":
    let envU = @[(name: "x", ty: rustU64Type()),
                 (name: "y", ty: rustU64Type())]
    let ri = parseClosedSpecPost("x == y", envU, rustBoolType())
    check ri.ok
    check ri.expr.kind == irBinOp and ri.expr.binOp == boEq
    let envMix = @[(name: "x", ty: f), (name: "y", ty: rustU64Type())]
    check not parseClosedSpecPost("x == y", envMix, rustBoolType()).ok

# ---------------------------------------------------------------------------
# Suite 2e: spec grammar - `is_sign_negative(...)` (v1.13) admitted only on f64
# ---------------------------------------------------------------------------

suite "issue #984 v1.13 - spec grammar is_sign_negative(<f64 term>)":

  let f = rustF64Type()
  let envF = @[(name: "x", ty: f)]

  test "is_sign_negative(x) parses to the exact predicate on an f64 operand":
    let r = parseClosedSpecPost("is_sign_negative(x)", envF, rustBoolType())
    check r.ok
    check r.isProp
    check r.sort.kind == rtyBool
    check canonicalizePredicate(r.expr) ==
      canonicalizePredicate(rustF64IsSignNegativePredicate(irVar("x",
        irTypeBitVec64())))

  test "is_sign_negative composes with ==, !=, !, &&, ||, parentheses and the other predicates":
    check parseClosedSpecPost("result == is_sign_negative(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("result != is_sign_negative(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("!is_sign_negative(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_sign_negative(x) && result", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_sign_negative(x) || is_sign_negative(x)",
      envF, rustBoolType()).ok
    check parseClosedSpecPost("(is_sign_negative(x))", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_sign_negative( (x) )", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_sign_negative(x) || is_finite(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_sign_negative(x) && !is_nan(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_sign_negative(x) && is_infinite(x)", envF,
      rustBoolType()).ok

  test "is_sign_negative on a non-f64 operand fails closed":
    let envU64 = @[(name: "x", ty: rustU64Type())]
    let envBool = @[(name: "x", ty: rustBoolType())]
    check not parseClosedSpecPost("is_sign_negative(x)", envU64,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_sign_negative(x)", envBool,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_sign_negative(1)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_sign_negative(true)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_sign_negative(result)", envF, f).ok
    check not parseClosedSpecPost("is_sign_negative(result)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_sign_negative(y)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_sign_negative(x", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_sign_negative()", envF,
      rustBoolType()).ok

  test "still-unsupported float predicates stay fail-closed":
    check not parseClosedSpecPost("is_positive(x)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("result < 1", envF, f).ok
    check not parseClosedSpecPost("result + x == x", envF, f).ok
    check parseClosedSpecPost("result == x", envF, f).ok
    check parseClosedSpecPost("result != x", envF, f).ok

# ---------------------------------------------------------------------------
# Suite 2f: spec grammar - IEEE-754 f64 ordering (v1.15)
# ---------------------------------------------------------------------------

suite "issue #984 v1.15 - spec grammar IEEE-754 f64 ordering":

  let f = rustF64Type()
  let envF = @[(name: "x", ty: f), (name: "y", ty: f)]
  let bv = irTypeBitVec64()

  test "<, <=, >, >= on two f64 terms lower to the exact IEEE predicates":
    let rlt = parseClosedSpecPost("x < y", envF, rustBoolType())
    check rlt.ok
    check rlt.isProp
    check rlt.sort.kind == rtyBool
    check canonicalizePredicate(rlt.expr) ==
      canonicalizePredicate(rustF64LtPredicate(irVar("x", bv),
        irVar("y", bv)))
    let rle = parseClosedSpecPost("x <= y", envF, rustBoolType())
    check rle.ok
    check canonicalizePredicate(rle.expr) ==
      canonicalizePredicate(rustF64LePredicate(irVar("x", bv),
        irVar("y", bv)))
    let rgt = parseClosedSpecPost("x > y", envF, rustBoolType())
    check rgt.ok
    check canonicalizePredicate(rgt.expr) ==
      canonicalizePredicate(rustF64LtPredicate(irVar("y", bv),
        irVar("x", bv)))
    let rge = parseClosedSpecPost("x >= y", envF, rustBoolType())
    check rge.ok
    check canonicalizePredicate(rge.expr) ==
      canonicalizePredicate(rustF64LePredicate(irVar("y", bv),
        irVar("x", bv)))

  test "f64 ordering composes with equality, predicates, !, &&, ||, parens":
    check parseClosedSpecPost("!(result < x)", @[(name: "x", ty: f)],
      f).ok
    check parseClosedSpecPost("is_nan(x) || result <= x", envF, f).ok
    check parseClosedSpecPost("x < result && result <= y", envF, f).ok
    check parseClosedSpecPost("(x >= y) == (y <= x)", envF, f).ok
    check parseClosedSpecPost("is_finite(x) && !(result < x)", envF, f).ok

  test "f64 ordering fails closed on mixed sorts and non-ordering types":
    check not parseClosedSpecPost("x < 1", envF, f).ok
    check not parseClosedSpecPost("1 <= x", envF, f).ok
    check not parseClosedSpecPost("x < true", envF, f).ok
    let envMix = @[(name: "x", ty: f), (name: "n", ty: rustU64Type())]
    check not parseClosedSpecPost("x < n", envMix, f).ok
    check not parseClosedSpecPost("n <= x", envMix, f).ok
    check not parseClosedSpecPost("x < y < result", envF, f).ok
    check not parseClosedSpecPost("is_finite(x) && x >= 0", envF, f).ok
    let envU = @[(name: "x", ty: rustU64Type()),
                 (name: "y", ty: rustU64Type())]
    let ri = parseClosedSpecPost("x <= y", envU, rustBoolType())
    check ri.ok
    check ri.expr.kind == irBinOp and ri.expr.binOp == boLe
    check not parseClosedSpecPost("is_positive(x)", envF,
      rustBoolType()).ok

# ---------------------------------------------------------------------------
# Suite 2g: spec grammar - `is_sign_positive(...)` (v1.16) admitted only on f64
# ---------------------------------------------------------------------------

suite "issue #984 v1.16 - spec grammar is_sign_positive(<f64 term>)":

  let f = rustF64Type()
  let envF = @[(name: "x", ty: f)]

  test "is_sign_positive(x) parses to the exact predicate on an f64 operand":
    let r = parseClosedSpecPost("is_sign_positive(x)", envF, rustBoolType())
    check r.ok
    check r.isProp
    check r.sort.kind == rtyBool
    check canonicalizePredicate(r.expr) ==
      canonicalizePredicate(rustF64IsSignPositivePredicate(irVar("x",
        irTypeBitVec64())))

  test "is_sign_positive composes with equality, ordering, predicates, !, &&, ||":
    check parseClosedSpecPost("result == is_sign_positive(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("result != is_sign_positive(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("!is_sign_positive(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_sign_positive(x) && result", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_sign_positive(x) || is_sign_positive(x)",
      envF, rustBoolType()).ok
    check parseClosedSpecPost("(is_sign_positive(x))", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_sign_positive( (x) )", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_sign_positive(x) || is_finite(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_sign_positive(x) == is_sign_negative(x)",
      envF, rustBoolType()).ok
    check parseClosedSpecPost("x >= result && is_sign_positive(x)", envF,
      f).ok

  test "is_sign_positive on a non-f64 operand fails closed":
    let envU64 = @[(name: "x", ty: rustU64Type())]
    let envBool = @[(name: "x", ty: rustBoolType())]
    check not parseClosedSpecPost("is_sign_positive(x)", envU64,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_sign_positive(x)", envBool,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_sign_positive(1)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_sign_positive(true)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_sign_positive(result)", envF, f).ok
    check not parseClosedSpecPost("is_sign_positive(result)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_sign_positive(y)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_sign_positive(x", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_sign_positive()", envF,
      rustBoolType()).ok

  test "still-unsupported float predicates stay fail-closed":
    check not parseClosedSpecPost("is_positive(x)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("result + x == x", envF, f).ok
    check parseClosedSpecPost("result == x", envF, f).ok
    check parseClosedSpecPost("result != x", envF, f).ok

# ---------------------------------------------------------------------------
# Suite 2h: spec grammar - `is_normal(...)` / `is_subnormal(...)` (v1.18)
# ---------------------------------------------------------------------------

suite "issue #984 v1.18 - spec grammar is_normal / is_subnormal(<f64 term>)":

  let f = rustF64Type()
  let envF = @[(name: "x", ty: f)]
  let bv = irTypeBitVec64()

  test "both predicates parse to the exact predicate on an f64 operand":
    let rn = parseClosedSpecPost("is_normal(x)", envF, rustBoolType())
    check rn.ok
    check rn.isProp
    check rn.sort.kind == rtyBool
    check canonicalizePredicate(rn.expr) ==
      canonicalizePredicate(rustF64IsNormalPredicate(irVar("x", bv)))
    let rs = parseClosedSpecPost("is_subnormal(x)", envF, rustBoolType())
    check rs.ok
    check rs.isProp
    check rs.sort.kind == rtyBool
    check canonicalizePredicate(rs.expr) ==
      canonicalizePredicate(rustF64IsSubnormalPredicate(irVar("x", bv)))

  test "they compose with equality, ordering, predicates, !, &&, ||, parens":
    check parseClosedSpecPost("result == is_normal(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("result == is_subnormal(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("!(is_normal(x) || is_subnormal(x))", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_normal(x) && is_finite(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("(is_subnormal(x))", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_normal( (x) )", envF, rustBoolType()).ok
    check parseClosedSpecPost("is_normal(x) == is_subnormal(x)", envF,
      rustBoolType()).ok
    check parseClosedSpecPost("is_normal(x) || is_sign_positive(x)", envF,
      rustBoolType()).ok

  test "is_normal / is_subnormal on a non-f64 operand fail closed":
    let envU64 = @[(name: "x", ty: rustU64Type())]
    let envBool = @[(name: "x", ty: rustBoolType())]
    for pred in ["is_normal", "is_subnormal"]:
      check not parseClosedSpecPost(pred & "(x)", envU64,
        rustBoolType()).ok
      check not parseClosedSpecPost(pred & "(x)", envBool,
        rustBoolType()).ok
      check not parseClosedSpecPost(pred & "(1)", envF,
        rustBoolType()).ok
      check not parseClosedSpecPost(pred & "(true)", envF,
        rustBoolType()).ok
      check not parseClosedSpecPost(pred & "()", envF,
        rustBoolType()).ok
      check not parseClosedSpecPost(pred & "(x", envF,
        rustBoolType()).ok
      check not parseClosedSpecPost(pred & "(y)", envF,
        rustBoolType()).ok

  test "still-unsupported float predicates stay fail-closed":
    check not parseClosedSpecPost("is_positive(x)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("is_negative(x)", envF,
      rustBoolType()).ok
    check not parseClosedSpecPost("result + x == x", envF, f).ok
    check parseClosedSpecPost("result == x", envF, f).ok
    check parseClosedSpecPost("result != x", envF, f).ok

# ---------------------------------------------------------------------------
# Suite 3: canonical-level is_finite rvalue (pure, always runs)
# ---------------------------------------------------------------------------

suite "issue #984 v1.9 - canonical rrvIsFinite + wire codec":

  proc mkCanonical(rv: RustRvalue): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
        RustStmt(kind: rskReturn)
      ])

  test "rrvIsFinite round-trips through the wire (tag 0x28, additive)":
    let c = mkCanonical(RustRvalue(kind: rrvIsFinite,
      finiteOperand: RustOperand(kind: ropCopy, place: "x")))
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    # the new tag is present and every pre-existing tag is unchanged: the
    # wire is a pure additive extension (version stays 3)
    check w.bytes.len > 0
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvIsFinite
    check dec.canonical.body[0].rvalue.finiteOperand.place == "x"
    # re-encode must be byte-stable
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "an unknown rvalue tag is rejected fail-closed by the decoder":
    let c = mkCanonical(RustRvalue(kind: rrvIsFinite,
      finiteOperand: RustOperand(kind: ropCopy, place: "x")))
    let w = serializeCanonicalWire(c)
    check w.ok
    # flip the rvalue tag slot to an unknown tag (0x7F) - find the first
    # aligned 8-byte slot whose low byte is 0x28
    var buf = w.bytes
    var flipped = false
    for i in 0 ..< buf.len:
      if buf[i] == 0x28'u8 and (i mod 8) == 0:
        buf[i] = 0x7F'u8
        flipped = true
        break
    check flipped
    let dec = deserializeCanonicalWire(buf)
    check not dec.ok
    check dec.error == rweUnsupportedKind

  test "rrvIsFinite derivation yields the exact predicate (Nim leg)":
    let c = mkCanonical(RustRvalue(kind: rrvIsFinite,
      finiteOperand: RustOperand(kind: ropCopy, place: "x")))
    let der = rustCanonicalToIr(c)
    check der.ok
    # bool return whose body is a Prop -> embedded as ite(prop, 1, 0)
    check der.body.kind == irIf
    check canonicalizePredicate(der.body.ifCond) ==
      canonicalizePredicate(rustF64IsFinitePredicate(irVar("x",
        irTypeBitVec64())))

  test "is_finite on a non-f64 operand is refused by the derivation":
    let c = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustU64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvIsFinite,
            finiteOperand: RustOperand(kind: ropCopy, place: "x"))),
        RustStmt(kind: rskReturn)
      ])
    let der = rustCanonicalToIr(c)
    check not der.ok
    check der.error.contains("is_finite on non-f64 operand")
    # A constant operand is not an f64 place: fail closed at canonical
    # validation before either IR leg.
    let cConst = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvIsFinite,
            finiteOperand: RustOperand(kind: ropConstant,
              value: 0, ty: rustU64Type()))),
        RustStmt(kind: rskReturn)
      ])
    check validateRustCanonical(cConst) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 3b: canonical-level is_nan rvalue (v1.10, pure, always runs)
# ---------------------------------------------------------------------------

suite "issue #984 v1.10 - canonical rrvIsNan + wire codec":

  proc mkCanonical(rv: RustRvalue): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
        RustStmt(kind: rskReturn)
      ])

  test "rrvIsNan round-trips through the wire (tag 0x29, additive)":
    let c = mkCanonical(RustRvalue(kind: rrvIsNan,
      nanOperand: RustOperand(kind: ropCopy, place: "x")))
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvIsNan
    check dec.canonical.body[0].rvalue.nanOperand.place == "x"
    # re-encode must be byte-stable
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "the 0x29 tag byte is present and an unknown tag fails closed":
    let c = mkCanonical(RustRvalue(kind: rrvIsNan,
      nanOperand: RustOperand(kind: ropCopy, place: "x")))
    let w = serializeCanonicalWire(c)
    check w.ok
    var buf = w.bytes
    var flipped = false
    for i in 0 ..< buf.len:
      if buf[i] == 0x29'u8 and (i mod 8) == 0:
        buf[i] = 0x7F'u8
        flipped = true
        break
    check flipped
    let dec = deserializeCanonicalWire(buf)
    check not dec.ok
    check dec.error == rweUnsupportedKind

  test "rrvIsNan derivation yields the exact predicate (Nim leg)":
    let c = mkCanonical(RustRvalue(kind: rrvIsNan,
      nanOperand: RustOperand(kind: ropCopy, place: "x")))
    let der = rustCanonicalToIr(c)
    check der.ok
    check der.body.kind == irIf
    check canonicalizePredicate(der.body.ifCond) ==
      canonicalizePredicate(rustF64IsNanPredicate(irVar("x",
        irTypeBitVec64())))

  test "is_nan on a non-f64 operand is refused by the derivation":
    let c = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustU64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvIsNan,
            nanOperand: RustOperand(kind: ropCopy, place: "x"))),
        RustStmt(kind: rskReturn)
      ])
    let der = rustCanonicalToIr(c)
    check not der.ok
    check der.error.contains("is_nan on non-f64 operand")
    # A constant operand is not an f64 place: fail closed at canonical
    # validation before either IR leg.
    let cConst = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvIsNan,
            nanOperand: RustOperand(kind: ropConstant,
              value: 0, ty: rustU64Type()))),
        RustStmt(kind: rskReturn)
      ])
    check validateRustCanonical(cConst) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 3c: canonical-level is_infinite rvalue (v1.11, pure, always runs)
# ---------------------------------------------------------------------------

suite "issue #984 v1.11 - canonical rrvIsInfinite + wire codec":

  proc mkCanonical(rv: RustRvalue): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
        RustStmt(kind: rskReturn)
      ])

  test "rrvIsInfinite round-trips through the wire (tag 0x2A, additive)":
    let c = mkCanonical(RustRvalue(kind: rrvIsInfinite,
      infiniteOperand: RustOperand(kind: ropCopy, place: "x")))
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvIsInfinite
    check dec.canonical.body[0].rvalue.infiniteOperand.place == "x"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "the 0x2A tag byte is present and an unknown tag fails closed":
    let c = mkCanonical(RustRvalue(kind: rrvIsInfinite,
      infiniteOperand: RustOperand(kind: ropCopy, place: "x")))
    let w = serializeCanonicalWire(c)
    check w.ok
    var buf = w.bytes
    var flipped = false
    for i in 0 ..< buf.len:
      if buf[i] == 0x2A'u8 and (i mod 8) == 0:
        buf[i] = 0x7F'u8
        flipped = true
        break
    check flipped
    let dec = deserializeCanonicalWire(buf)
    check not dec.ok
    check dec.error == rweUnsupportedKind

  test "rrvIsInfinite derivation yields the exact predicate (Nim leg)":
    let c = mkCanonical(RustRvalue(kind: rrvIsInfinite,
      infiniteOperand: RustOperand(kind: ropCopy, place: "x")))
    let der = rustCanonicalToIr(c)
    check der.ok
    check der.body.kind == irIf
    check canonicalizePredicate(der.body.ifCond) ==
      canonicalizePredicate(rustF64IsInfinitePredicate(irVar("x",
        irTypeBitVec64())))

  test "is_infinite on a non-f64 operand is refused by the derivation":
    let c = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustU64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvIsInfinite,
            infiniteOperand: RustOperand(kind: ropCopy, place: "x"))),
        RustStmt(kind: rskReturn)
      ])
    let der = rustCanonicalToIr(c)
    check not der.ok
    check der.error.contains("is_infinite on non-f64 operand")
    let cConst = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvIsInfinite,
            infiniteOperand: RustOperand(kind: ropConstant,
              value: 0, ty: rustU64Type()))),
        RustStmt(kind: rskReturn)
      ])
    check validateRustCanonical(cConst) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 3d: canonical BinaryOp(Eq) on f64 lowers to IEEE-754 equality (v1.12)
# ---------------------------------------------------------------------------

suite "issue #984 v1.12 - canonical BinaryOp(Eq) on f64 lowers to IEEE equality":

  proc mkEqCanonical(aTy, bTy: RustType): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "eq_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: aTy), RustParam(name: "y", ty: bTy)],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvBinaryOp, form: rboEq,
            lhs: RustOperand(kind: ropCopy, place: "x"),
            rhs: RustOperand(kind: ropCopy, place: "y"))),
        RustStmt(kind: rskReturn)
      ])

  test "f64 == f64 validates, round-trips the wire and lowers to eqIEEE":
    let c = mkEqCanonical(rustF64Type(), rustF64Type())
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvBinaryOp
    check dec.canonical.body[0].rvalue.form == rboEq
    let der = rustCanonicalToIr(c)
    check der.ok
    check der.body.kind == irIf
    check canonicalizePredicate(der.body.ifCond) ==
      canonicalizePredicate(rustF64EqPredicate(irVar("x", irTypeBitVec64()),
        irVar("y", irTypeBitVec64())))

  test "integer BinaryOp(Eq) keeps plain boEq":
    let c = mkEqCanonical(rustU64Type(), rustU64Type())
    check validateRustCanonical(c) == rceNone
    let der = rustCanonicalToIr(c)
    check der.ok
    check der.body.kind == irIf
    check der.body.ifCond.kind == irBinOp
    check der.body.ifCond.binOp == boEq

# ---------------------------------------------------------------------------
# Suite 3d2: canonical BinaryOp ordering on f64 (v1.17)
# ---------------------------------------------------------------------------

suite "issue #984 v1.17 - canonical BinaryOp ordering on f64 lowers to IEEE ordering":

  proc mkOrdCanonical(form: RustBinOpForm; aTy, bTy: RustType): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "ord_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: aTy), RustParam(name: "y", ty: bTy)],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvBinaryOp, form: form,
            lhs: RustOperand(kind: ropCopy, place: "x"),
            rhs: RustOperand(kind: ropCopy, place: "y"))),
        RustStmt(kind: rskReturn)
      ])

  test "wire form codes for Le/Gt/Ge are the additive 5/6/7":
    check rwcBinOpLe == 5'u64
    check rwcBinOpGt == 6'u64
    check rwcBinOpGe == 7'u64

  test "f64 <, <=, >, >= validate, round-trip the wire and lower to the predicates":
    let f = rustF64Type()
    let bv = irTypeBitVec64()
    let x = irVar("x", bv)
    let y = irVar("y", bv)
    let cases = [
      (rboLt, rustF64LtPredicate(x, y)),
      (rboLe, rustF64LePredicate(x, y)),
      (rboGt, rustF64LtPredicate(y, x)),
      (rboGe, rustF64LePredicate(y, x))
    ]
    for (form, expectedPred) in cases:
      let c = mkOrdCanonical(form, f, f)
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      check dec.canonical.body[0].rvalue.kind == rrvBinaryOp
      check dec.canonical.body[0].rvalue.form == form
      let der = rustCanonicalToIr(c)
      check der.ok
      check der.body.kind == irIf
      check canonicalizePredicate(der.body.ifCond) ==
        canonicalizePredicate(expectedPred)

  test "an unknown BinaryOp form code (9) on the wire fails closed":
    let c = mkOrdCanonical(rboLe, rustF64Type(), rustF64Type())
    let w = serializeCanonicalWire(c)
    check w.ok
    var buf = w.bytes
    var patched = false
    var i = 0
    while i + 16 <= buf.len:
      if buf[i] == rwBinaryOp and buf[i + 1] == 0'u8 and
          buf[i + 2] == 0'u8 and buf[i + 3] == 0'u8 and
          buf[i + 4] == 0'u8 and buf[i + 5] == 0'u8 and
          buf[i + 6] == 0'u8 and buf[i + 7] == 0'u8:
        buf[i + 8] = 9'u8
        for k in 1 .. 7:
          buf[i + 8 + k] = 0'u8
        patched = true
        break
      i += 8
    check patched
    let dec = deserializeCanonicalWire(buf)
    check not dec.ok
    check dec.error == rweUnsupportedKind

  test "ordering forms on non-f64 operands fail closed in the derivation":
    let f = rustF64Type()
    let u = rustU64Type()
    for form in [rboLe, rboGt, rboGe]:
      check validateRustCanonical(mkOrdCanonical(form, u, u)) == rceNone
      let derU = rustCanonicalToIr(mkOrdCanonical(form, u, u))
      check not derU.ok
      check derU.error.contains("ordering")
    for form in [rboLt, rboLe, rboGt, rboGe]:
      let derMix = rustCanonicalToIr(mkOrdCanonical(form, f, u))
      check not derMix.ok

  test "scalar Lt keeps boLt; scalar Le/Gt/Ge fail closed":
    let u = rustU64Type()
    let derLt = rustCanonicalToIr(mkOrdCanonical(rboLt, u, u))
    check derLt.ok
    check derLt.body.kind == irIf
    check derLt.body.ifCond.kind == irBinOp
    check derLt.body.ifCond.binOp == boLt
    for form in [rboLe, rboGt, rboGe]:
      let der = rustCanonicalToIr(mkOrdCanonical(form, u, u))
      check not der.ok

  test "ordering inside a collapsed Expr tree: f64 Lt admitted, non-f64 Le/Gt/Ge fail closed":
    let f = rustF64Type()
    let u = rustU64Type()
    proc mkExprOrd(form: RustBinOpForm; ty: RustType): RustCanonical =
      RustCanonical(
        modulePath: "synth",
        sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "ord_expr",
        returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: ty),
                  RustParam(name: "y", ty: ty)],
        retType: rustBoolType(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexBinaryOp, form: form,
                lhs: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x")),
                rhs: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "y"))))),
          RustStmt(kind: rskReturn)
        ])
    for form in [rboLe, rboGt, rboGe]:
      let derE = rustCanonicalToIr(mkExprOrd(form, u))
      check not derE.ok
      check derE.error.contains("collapsed expression tree")
    # v1.46: f64 Lt inside a collapsed expression tree is ADMITTED and lowers
    # to the IEEE-754 less-than predicate on both INV-4 legs.
    let derLtF = rustCanonicalToIr(mkExprOrd(rboLt, f))
    check derLtF.ok
    check derLtF.body.kind == irIf
    let xv = irVar("x", irTypeBitVec64())
    let yv = irVar("y", irTypeBitVec64())
    check canonicalizePredicate(derLtF.body.ifCond) ==
      canonicalizePredicate(rustF64LtPredicate(xv, yv))
    # v1.47: f64 Le/Gt/Ge inside a collapsed tree are ADMITTED and lower to
    # the same IEEE-754 predicates the straight-line forms use.
    let derLeF = rustCanonicalToIr(mkExprOrd(rboLe, f))
    check derLeF.ok
    check derLeF.body.kind == irIf
    check canonicalizePredicate(derLeF.body.ifCond) ==
      canonicalizePredicate(rustF64LePredicate(xv, yv))
    let derGtF = rustCanonicalToIr(mkExprOrd(rboGt, f))
    check derGtF.ok
    check canonicalizePredicate(derGtF.body.ifCond) ==
      canonicalizePredicate(rustF64LtPredicate(yv, xv))
    let derGeF = rustCanonicalToIr(mkExprOrd(rboGe, f))
    check derGeF.ok
    check canonicalizePredicate(derGeF.body.ifCond) ==
      canonicalizePredicate(rustF64LePredicate(yv, xv))
    let derLeU = rustCanonicalToIr(mkExprOrd(rboLe, u))
    check not derLeU.ok

# ---------------------------------------------------------------------------
# Suite 3e: canonical-level is_sign_negative rvalue (v1.13, pure, always runs)
# ---------------------------------------------------------------------------

suite "issue #984 v1.13 - canonical rrvIsSignNegative + wire codec":

  proc mkCanonical(rv: RustRvalue): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
        RustStmt(kind: rskReturn)
      ])

  test "rrvIsSignNegative round-trips through the wire (tag 0x2B, additive)":
    let c = mkCanonical(RustRvalue(kind: rrvIsSignNegative,
      signNegativeOperand: RustOperand(kind: ropCopy, place: "x")))
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvIsSignNegative
    check dec.canonical.body[0].rvalue.signNegativeOperand.place == "x"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "the 0x2B tag byte is present and an unknown tag fails closed":
    let c = mkCanonical(RustRvalue(kind: rrvIsSignNegative,
      signNegativeOperand: RustOperand(kind: ropCopy, place: "x")))
    let w = serializeCanonicalWire(c)
    check w.ok
    var buf = w.bytes
    var flipped = false
    for i in 0 ..< buf.len:
      if buf[i] == 0x2B'u8 and (i mod 8) == 0:
        buf[i] = 0x7F'u8
        flipped = true
        break
    check flipped
    let dec = deserializeCanonicalWire(buf)
    check not dec.ok
    check dec.error == rweUnsupportedKind

  test "rrvIsSignNegative derivation yields the exact predicate (Nim leg)":
    let c = mkCanonical(RustRvalue(kind: rrvIsSignNegative,
      signNegativeOperand: RustOperand(kind: ropCopy, place: "x")))
    let der = rustCanonicalToIr(c)
    check der.ok
    check der.body.kind == irIf
    check canonicalizePredicate(der.body.ifCond) ==
      canonicalizePredicate(rustF64IsSignNegativePredicate(irVar("x",
        irTypeBitVec64())))

  test "is_sign_negative on a non-f64 operand is refused by the derivation":
    let c = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustU64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvIsSignNegative,
            signNegativeOperand: RustOperand(kind: ropCopy, place: "x"))),
        RustStmt(kind: rskReturn)
      ])
    let der = rustCanonicalToIr(c)
    check not der.ok
    check der.error.contains("is_sign_negative on non-f64 operand")
    let cConst = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvIsSignNegative,
            signNegativeOperand: RustOperand(kind: ropConstant,
              value: 0, ty: rustU64Type()))),
        RustStmt(kind: rskReturn)
      ])
    check validateRustCanonical(cConst) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 3g: canonical-level is_sign_positive rvalue (v1.16, pure, always runs)
# ---------------------------------------------------------------------------

suite "issue #984 v1.16 - canonical rrvIsSignPositive + wire codec":

  proc mkCanonical(rv: RustRvalue): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
        RustStmt(kind: rskReturn)
      ])

  test "rrvIsSignPositive round-trips through the wire (tag 0x2C, additive)":
    let c = mkCanonical(RustRvalue(kind: rrvIsSignPositive,
      signPositiveOperand: RustOperand(kind: ropCopy, place: "x")))
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvIsSignPositive
    check dec.canonical.body[0].rvalue.signPositiveOperand.place == "x"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "the 0x2C tag byte is present and an unknown tag fails closed":
    let c = mkCanonical(RustRvalue(kind: rrvIsSignPositive,
      signPositiveOperand: RustOperand(kind: ropCopy, place: "x")))
    let w = serializeCanonicalWire(c)
    check w.ok
    var buf = w.bytes
    var flipped = false
    for i in 0 ..< buf.len:
      if buf[i] == 0x2C'u8 and (i mod 8) == 0:
        buf[i] = 0x7F'u8
        flipped = true
        break
    check flipped
    let dec = deserializeCanonicalWire(buf)
    check not dec.ok
    check dec.error == rweUnsupportedKind

  test "rrvIsSignPositive derivation yields the exact predicate (Nim leg)":
    let c = mkCanonical(RustRvalue(kind: rrvIsSignPositive,
      signPositiveOperand: RustOperand(kind: ropCopy, place: "x")))
    let der = rustCanonicalToIr(c)
    check der.ok
    check der.body.kind == irIf
    check canonicalizePredicate(der.body.ifCond) ==
      canonicalizePredicate(rustF64IsSignPositivePredicate(irVar("x",
        irTypeBitVec64())))

  test "is_sign_positive on a non-f64 operand is refused by the derivation":
    let c = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustU64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvIsSignPositive,
            signPositiveOperand: RustOperand(kind: ropCopy, place: "x"))),
        RustStmt(kind: rskReturn)
      ])
    let der = rustCanonicalToIr(c)
    check not der.ok
    check der.error.contains("is_sign_positive on non-f64 operand")
    let cConst = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvIsSignPositive,
            signPositiveOperand: RustOperand(kind: ropConstant,
              value: 0, ty: rustU64Type()))),
        RustStmt(kind: rskReturn)
      ])
    check validateRustCanonical(cConst) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 3h: canonical rrvIsNormal / rrvIsSubnormal + wire codec (v1.18)
# ---------------------------------------------------------------------------

suite "issue #984 v1.18 - canonical rrvIsNormal / rrvIsSubnormal + wire codec":

  proc mkCanonical(rv: RustRvalue): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
        RustStmt(kind: rskReturn)
      ])

  test "rrvIsNormal round-trips through the wire (tag 0x2D, additive)":
    let c = mkCanonical(RustRvalue(kind: rrvIsNormal,
      normalOperand: RustOperand(kind: ropCopy, place: "x")))
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvIsNormal
    check dec.canonical.body[0].rvalue.normalOperand.place == "x"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "rrvIsSubnormal round-trips through the wire (tag 0x2E, additive)":
    let c = mkCanonical(RustRvalue(kind: rrvIsSubnormal,
      subnormalOperand: RustOperand(kind: ropCopy, place: "x")))
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvIsSubnormal
    check dec.canonical.body[0].rvalue.subnormalOperand.place == "x"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "the 0x2D and 0x2E tags are present and an unknown tag fails closed":
    for tag in [0x2D'u8, 0x2Eu8]:
      let rv = if tag == 0x2D'u8:
                 RustRvalue(kind: rrvIsNormal,
                   normalOperand: RustOperand(kind: ropCopy, place: "x"))
               else:
                 RustRvalue(kind: rrvIsSubnormal,
                   subnormalOperand: RustOperand(kind: ropCopy, place: "x"))
      let w = serializeCanonicalWire(mkCanonical(rv))
      check w.ok
      var buf = w.bytes
      var flipped = false
      for i in 0 ..< buf.len:
        if buf[i] == tag and (i mod 8) == 0:
          buf[i] = 0x7F'u8
          flipped = true
          break
      check flipped
      let dec = deserializeCanonicalWire(buf)
      check not dec.ok
      check dec.error == rweUnsupportedKind

  test "rrvIsNormal / rrvIsSubnormal derivation yields the exact predicates":
    let cN = mkCanonical(RustRvalue(kind: rrvIsNormal,
      normalOperand: RustOperand(kind: ropCopy, place: "x")))
    let dN = rustCanonicalToIr(cN)
    check dN.ok
    check dN.body.kind == irIf
    check canonicalizePredicate(dN.body.ifCond) ==
      canonicalizePredicate(rustF64IsNormalPredicate(irVar("x",
        irTypeBitVec64())))
    let cS = mkCanonical(RustRvalue(kind: rrvIsSubnormal,
      subnormalOperand: RustOperand(kind: ropCopy, place: "x")))
    let dS = rustCanonicalToIr(cS)
    check dS.ok
    check dS.body.kind == irIf
    check canonicalizePredicate(dS.body.ifCond) ==
      canonicalizePredicate(rustF64IsSubnormalPredicate(irVar("x",
        irTypeBitVec64())))

  test "is_normal / is_subnormal on a non-f64 operand are refused":
    for (label, errNeedle) in [("is_normal", "is_normal on non-f64 operand"),
                               ("is_subnormal",
                                "is_subnormal on non-f64 operand")]:
      let c = RustCanonical(
        modulePath: "synth",
        sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "f",
        returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustBoolType(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: if label == "is_normal":
                      RustRvalue(kind: rrvIsNormal,
                        normalOperand: RustOperand(kind: ropCopy, place: "x"))
                    else:
                      RustRvalue(kind: rrvIsSubnormal,
                        subnormalOperand: RustOperand(kind: ropCopy,
                          place: "x"))),
          RustStmt(kind: rskReturn)
        ])
      let der = rustCanonicalToIr(c)
      check not der.ok
      check der.error.contains(errNeedle)

  test "a constant operand is refused at canonical validation":
    for (label, rv) in [
        ("is_normal", RustRvalue(kind: rrvIsNormal,
          normalOperand: RustOperand(kind: ropConstant, value: 0,
            ty: rustU64Type()))),
        ("is_subnormal", RustRvalue(kind: rrvIsSubnormal,
          subnormalOperand: RustOperand(kind: ropConstant, value: 0,
            ty: rustU64Type())))]:
      checkpoint(label)
      let c = RustCanonical(
        modulePath: "synth",
        sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "f",
        returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
          RustStmt(kind: rskReturn)
        ])
      check validateRustCanonical(c) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 3i: canonical rrvF64Abs + wire codec (v1.19)
# ---------------------------------------------------------------------------

suite "issue #984 v1.19 - canonical rrvF64Abs + wire codec":

  proc mkAbsCanonical(rv: RustRvalue; retTy: RustType): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "abs_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: retTy,
      body: @[
        RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
        RustStmt(kind: rskReturn)
      ])

  test "rrvF64Abs round-trips through the wire (tag 0x2F, additive)":
    let c = mkAbsCanonical(RustRvalue(kind: rrvF64Abs,
      absOperand: RustOperand(kind: ropCopy, place: "x")), rustF64Type())
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.retType.kind == rtyFloat
    check dec.canonical.body[0].rvalue.kind == rrvF64Abs
    check dec.canonical.body[0].rvalue.absOperand.place == "x"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "the 0x2F tag byte is present and an unknown tag fails closed":
    let c = mkAbsCanonical(RustRvalue(kind: rrvF64Abs,
      absOperand: RustOperand(kind: ropCopy, place: "x")), rustF64Type())
    let w = serializeCanonicalWire(c)
    check w.ok
    var buf = w.bytes
    var flipped = false
    for i in 0 ..< buf.len:
      if buf[i] == 0x2F'u8 and (i mod 8) == 0:
        buf[i] = 0x7F'u8
        flipped = true
        break
    check flipped
    let dec = deserializeCanonicalWire(buf)
    check not dec.ok
    check dec.error == rweUnsupportedKind

  test "rrvF64Abs derivation yields the exact expression (Nim leg)":
    let c = mkAbsCanonical(RustRvalue(kind: rrvF64Abs,
      absOperand: RustOperand(kind: ropCopy, place: "x")), rustF64Type())
    let der = rustCanonicalToIr(c)
    check der.ok
    check der.body.kind == irIf
    check canonicalizePredicate(der.body) ==
      canonicalizePredicate(rustF64AbsExpr(irVar("x", irTypeBitVec64())))

  test "abs on a non-f64 operand is refused by the derivation":
    let c = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "abs_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustU64Type())],
      retType: rustF64Type(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvF64Abs,
            absOperand: RustOperand(kind: ropCopy, place: "x"))),
        RustStmt(kind: rskReturn)
      ])
    let der = rustCanonicalToIr(c)
    check not der.ok
    check der.error.contains("abs on non-f64 operand")
    let cConst = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "abs_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustF64Type(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvF64Abs,
            absOperand: RustOperand(kind: ropConstant, value: 0,
              ty: rustU64Type()))),
        RustStmt(kind: rskReturn)
      ])
    check validateRustCanonical(cConst) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 3k: canonical rrvF64CopySign + wire codec (v1.23)
# ---------------------------------------------------------------------------

suite "issue #984 v1.23 - canonical rrvF64CopySign + wire codec":

  proc mkCopySignCanonical(mag, sgn: RustOperand; paramTy: RustType;
                           retTy: RustType): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "copysign_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: paramTy),
                RustParam(name: "y", ty: paramTy)],
      retType: retTy,
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvF64CopySign,
            copySignMagnitudeOperand: mag, copySignSignOperand: sgn)),
        RustStmt(kind: rskReturn)
      ])

  test "rrvF64CopySign round-trips through the wire (tag 0x35, additive)":
    check rwF64CopySign == 0x35'u8
    let c = mkCopySignCanonical(
      RustOperand(kind: ropCopy, place: "x"),
      RustOperand(kind: ropCopy, place: "y"),
      rustF64Type(), rustF64Type())
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvF64CopySign
    check dec.canonical.body[0].rvalue.copySignMagnitudeOperand.place == "x"
    check dec.canonical.body[0].rvalue.copySignSignOperand.place == "y"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "the 0x35 tag byte is present and an unknown tag fails closed":
    let c = mkCopySignCanonical(
      RustOperand(kind: ropCopy, place: "x"),
      RustOperand(kind: ropCopy, place: "y"),
      rustF64Type(), rustF64Type())
    let w = serializeCanonicalWire(c)
    check w.ok
    var buf = w.bytes
    var flipped = false
    for i in 0 ..< buf.len:
      if buf[i] == 0x35'u8 and (i mod 8) == 0:
        buf[i] = 0x7F'u8
        flipped = true
        break
    check flipped
    let dec = deserializeCanonicalWire(buf)
    check not dec.ok
    check dec.error == rweUnsupportedKind

  test "rrvF64CopySign derivation yields the exact expression (Nim leg)":
    let c = mkCopySignCanonical(
      RustOperand(kind: ropCopy, place: "x"),
      RustOperand(kind: ropCopy, place: "y"),
      rustF64Type(), rustF64Type())
    let der = rustCanonicalToIr(c)
    check der.ok
    check canonicalizePredicate(der.body) ==
      canonicalizePredicate(rustF64CopySignExpr(irVar("x", irTypeBitVec64()),
        irVar("y", irTypeBitVec64())))

  test "copysign on a non-f64 operand is refused by the derivation":
    let c = mkCopySignCanonical(
      RustOperand(kind: ropCopy, place: "x"),
      RustOperand(kind: ropCopy, place: "y"),
      rustU64Type(), rustF64Type())
    let der = rustCanonicalToIr(c)
    check not der.ok
    check der.error.contains("copysign magnitude on non-f64 operand")
    let cConst = mkCopySignCanonical(
      RustOperand(kind: ropConstant, value: 0, ty: rustF64Type()),
      RustOperand(kind: ropCopy, place: "y"),
      rustF64Type(), rustF64Type())
    check validateRustCanonical(cConst) == rceNone
    let cConstBad = mkCopySignCanonical(
      RustOperand(kind: ropConstant, value: 0, ty: rustU64Type()),
      RustOperand(kind: ropCopy, place: "y"),
      rustF64Type(), rustF64Type())
    check validateRustCanonical(cConstBad) == rceUnsupportedGrammar

  test "copysign sign operand typed u64 is refused by the derivation":
    let c = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "copysign_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type()),
                RustParam(name: "y", ty: rustU64Type())],
      retType: rustF64Type(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvF64CopySign,
            copySignMagnitudeOperand: RustOperand(kind: ropCopy, place: "x"),
            copySignSignOperand: RustOperand(kind: ropCopy, place: "y"))),
        RustStmt(kind: rskReturn)
      ])
    let der = rustCanonicalToIr(c)
    check not der.ok
    check der.error.contains("copysign sign on non-f64 operand")

# ---------------------------------------------------------------------------
# Suite 3m: canonical rrvF64Signum + wire codec (v1.25)
# ---------------------------------------------------------------------------

suite "issue #984 v1.25 - canonical rrvF64Signum + wire codec":

  proc mkSignumCanonical(x: RustOperand; paramTy: RustType;
                         retTy: RustType): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "signum_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: paramTy)],
      retType: retTy,
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvF64Signum, signumOperand: x)),
        RustStmt(kind: rskReturn)
      ])

  test "rrvF64Signum round-trips through the wire (tag 0x36, additive)":
    check rwF64Signum == 0x36'u8
    let c = mkSignumCanonical(RustOperand(kind: ropCopy, place: "x"),
      rustF64Type(), rustF64Type())
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvF64Signum
    check dec.canonical.body[0].rvalue.signumOperand.place == "x"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "the 0x36 tag byte is present and an unknown tag fails closed":
    let c = mkSignumCanonical(RustOperand(kind: ropCopy, place: "x"),
      rustF64Type(), rustF64Type())
    let w = serializeCanonicalWire(c)
    check w.ok
    var buf = w.bytes
    var flipped = false
    for i in 0 ..< buf.len:
      if buf[i] == 0x36'u8 and (i mod 8) == 0:
        buf[i] = 0x7F'u8
        flipped = true
        break
    check flipped
    let dec = deserializeCanonicalWire(buf)
    check not dec.ok
    check dec.error == rweUnsupportedKind

  test "rrvF64Signum derivation yields the exact expression (Nim leg)":
    let c = mkSignumCanonical(RustOperand(kind: ropCopy, place: "x"),
      rustF64Type(), rustF64Type())
    let der = rustCanonicalToIr(c)
    check der.ok
    check canonicalizePredicate(der.body) ==
      canonicalizePredicate(rustF64SignumExpr(irVar("x", irTypeBitVec64())))

  test "signum on a non-f64 operand is refused by the derivation":
    let c = mkSignumCanonical(RustOperand(kind: ropCopy, place: "x"),
      rustU64Type(), rustF64Type())
    let der = rustCanonicalToIr(c)
    check not der.ok
    check der.error.contains("signum on non-f64 operand")
    let cConst = mkSignumCanonical(
      RustOperand(kind: ropConstant, value: 0, ty: rustF64Type()),
      rustF64Type(), rustF64Type())
    check validateRustCanonical(cConst) == rceNone
    let cConstU64 = mkSignumCanonical(
      RustOperand(kind: ropConstant, value: 0, ty: rustU64Type()),
      rustF64Type(), rustF64Type())
    check validateRustCanonical(cConstU64) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 3n: canonical rrvF64Neg + wire codec (v1.26)
# ---------------------------------------------------------------------------

suite "issue #984 v1.26 - canonical rrvF64Neg + wire codec":

  proc mkNegCanonical(x: RustOperand; paramTy: RustType;
                      retTy: RustType): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "neg_float_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: paramTy)],
      retType: retTy,
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvF64Neg, negOperand: x)),
        RustStmt(kind: rskReturn)
      ])

  test "rrvF64Neg round-trips through the wire (tag 0x37, additive)":
    check rwF64Neg == 0x37'u8
    let c = mkNegCanonical(RustOperand(kind: ropCopy, place: "x"),
      rustF64Type(), rustF64Type())
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvF64Neg
    check dec.canonical.body[0].rvalue.negOperand.place == "x"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "the 0x37 tag byte is present and an unknown tag fails closed":
    let c = mkNegCanonical(RustOperand(kind: ropCopy, place: "x"),
      rustF64Type(), rustF64Type())
    let w = serializeCanonicalWire(c)
    check w.ok
    var buf = w.bytes
    var flipped = false
    for i in 0 ..< buf.len:
      if buf[i] == 0x37'u8 and (i mod 8) == 0:
        buf[i] = 0x7F'u8
        flipped = true
        break
    check flipped
    let dec = deserializeCanonicalWire(buf)
    check not dec.ok
    check dec.error == rweUnsupportedKind

  test "rrvF64Neg derivation yields the exact expression (Nim leg)":
    let c = mkNegCanonical(RustOperand(kind: ropCopy, place: "x"),
      rustF64Type(), rustF64Type())
    let der = rustCanonicalToIr(c)
    check der.ok
    check canonicalizePredicate(der.body) ==
      canonicalizePredicate(rustF64NegExpr(irVar("x", irTypeBitVec64())))

  test "negation flips the sign bit and is not the identity or signum":
    let x = irVar("x", irTypeBitVec64())
    check canonicalizePredicate(rustF64NegExpr(x)) != canonicalizePredicate(x)
    check canonicalizePredicate(rustF64NegExpr(x)) !=
      canonicalizePredicate(rustF64SignumExpr(x))

  test "negation on a non-f64 operand is refused by the derivation":
    let c = mkNegCanonical(RustOperand(kind: ropCopy, place: "x"),
      rustU64Type(), rustF64Type())
    let der = rustCanonicalToIr(c)
    check not der.ok
    check der.error.contains("neg on non-f64 operand")
    # v1.44 admits an EXACT f64 constant operand for rrvF64Neg (the Neg trait
    # method); a non-f64 constant stays refused.
    let cConst = mkNegCanonical(
      RustOperand(kind: ropConstant, value: 0, ty: rustF64Type()),
      rustF64Type(), rustF64Type())
    check validateRustCanonical(cConst) == rceNone
    let cNonF64 = mkNegCanonical(
      RustOperand(kind: ropConstant, value: 0, ty: rustU64Type()),
      rustF64Type(), rustF64Type())
    check validateRustCanonical(cNonF64) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 3o: canonical rrvF64Max / rrvF64Min + wire codec (v1.27)
# ---------------------------------------------------------------------------

suite "issue #984 v1.27 - canonical rrvF64Max / rrvF64Min + wire codec":

  proc mkMinMaxCanonical(rv: RustRvalue; paramTy: RustType;
                         retTy: RustType): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "max_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: paramTy),
                RustParam(name: "y", ty: paramTy)],
      retType: retTy,
      body: @[
        RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
        RustStmt(kind: rskReturn)
      ])

  test "rrvF64Max round-trips through the wire (tag 0x38, additive)":
    check rwF64Max == 0x38'u8
    check rwF64Min == 0x39'u8
    let rv = RustRvalue(kind: rrvF64Max,
      maxLhsOperand: RustOperand(kind: ropCopy, place: "x"),
      maxRhsOperand: RustOperand(kind: ropMove, place: "y"))
    let c = mkMinMaxCanonical(rv, rustF64Type(), rustF64Type())
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvF64Max
    check dec.canonical.body[0].rvalue.maxLhsOperand.place == "x"
    check dec.canonical.body[0].rvalue.maxRhsOperand.place == "y"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "rrvF64Min round-trips through the wire (tag 0x39, additive)":
    let rv = RustRvalue(kind: rrvF64Min,
      minLhsOperand: RustOperand(kind: ropCopy, place: "x"),
      minRhsOperand: RustOperand(kind: ropCopy, place: "y"))
    let c = mkMinMaxCanonical(rv, rustF64Type(), rustF64Type())
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvF64Min
    check dec.canonical.body[0].rvalue.minLhsOperand.place == "x"
    check dec.canonical.body[0].rvalue.minRhsOperand.place == "y"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "the 0x38 and 0x39 tag bytes are present and an unknown tag fails closed":
    for (tag, rv) in [
        (0x38'u8, RustRvalue(kind: rrvF64Max,
          maxLhsOperand: RustOperand(kind: ropCopy, place: "x"),
          maxRhsOperand: RustOperand(kind: ropCopy, place: "y"))),
        (0x39'u8, RustRvalue(kind: rrvF64Min,
          minLhsOperand: RustOperand(kind: ropCopy, place: "x"),
          minRhsOperand: RustOperand(kind: ropCopy, place: "y")))]:
      let w = serializeCanonicalWire(
        mkMinMaxCanonical(rv, rustF64Type(), rustF64Type()))
      check w.ok
      var buf = w.bytes
      var flipped = false
      for i in 0 ..< buf.len:
        if buf[i] == tag and (i mod 8) == 0:
          buf[i] = 0x7F'u8
          flipped = true
          break
      check flipped
      let dec = deserializeCanonicalWire(buf)
      check not dec.ok
      check dec.error == rweUnsupportedKind

  test "rrvF64Max / rrvF64Min derivations yield the exact expressions (Nim leg)":
    let x = irVar("x", irTypeBitVec64())
    let y = irVar("y", irTypeBitVec64())
    let cMax = mkMinMaxCanonical(RustRvalue(kind: rrvF64Max,
      maxLhsOperand: RustOperand(kind: ropCopy, place: "x"),
      maxRhsOperand: RustOperand(kind: ropCopy, place: "y")),
      rustF64Type(), rustF64Type())
    let dMax = rustCanonicalToIr(cMax)
    check dMax.ok
    check canonicalizePredicate(dMax.body) ==
      canonicalizePredicate(rustF64MaxExpr(x, y))
    let cMin = mkMinMaxCanonical(RustRvalue(kind: rrvF64Min,
      minLhsOperand: RustOperand(kind: ropCopy, place: "x"),
      minRhsOperand: RustOperand(kind: ropCopy, place: "y")),
      rustF64Type(), rustF64Type())
    let dMin = rustCanonicalToIr(cMin)
    check dMin.ok
    check canonicalizePredicate(dMin.body) ==
      canonicalizePredicate(rustF64MinExpr(x, y))
    check canonicalizePredicate(rustF64MaxExpr(x, y)) !=
      canonicalizePredicate(rustF64MinExpr(x, y))

  test "max/min on a non-f64 operand is refused by the derivation":
    for rv in [
        RustRvalue(kind: rrvF64Max,
          maxLhsOperand: RustOperand(kind: ropCopy, place: "x"),
          maxRhsOperand: RustOperand(kind: ropCopy, place: "y")),
        RustRvalue(kind: rrvF64Min,
          minLhsOperand: RustOperand(kind: ropCopy, place: "x"),
          minRhsOperand: RustOperand(kind: ropCopy, place: "y"))]:
      let c = mkMinMaxCanonical(rv, rustU64Type(), rustF64Type())
      let der = rustCanonicalToIr(c)
      check not der.ok
      check der.error.contains("lhs on non-f64 operand")

  test "max/min exact f64 constant operands validate; non-f64 constants refused":
    for rv in [
        RustRvalue(kind: rrvF64Max,
          maxLhsOperand: RustOperand(kind: ropConstant, value: 0,
            ty: rustF64Type()),
          maxRhsOperand: RustOperand(kind: ropCopy, place: "y")),
        RustRvalue(kind: rrvF64Min,
          minLhsOperand: RustOperand(kind: ropCopy, place: "x"),
          minRhsOperand: RustOperand(kind: ropConstant, value: 0,
            ty: rustF64Type()))]:
      let c = mkMinMaxCanonical(rv, rustF64Type(), rustF64Type())
      check validateRustCanonical(c) == rceNone
    for rv in [
        RustRvalue(kind: rrvF64Max,
          maxLhsOperand: RustOperand(kind: ropConstant, value: 0,
            ty: rustU64Type()),
          maxRhsOperand: RustOperand(kind: ropCopy, place: "y")),
        RustRvalue(kind: rrvF64Min,
          minLhsOperand: RustOperand(kind: ropCopy, place: "x"),
          minRhsOperand: RustOperand(kind: ropConstant, value: 0,
            ty: rustU64Type()))]:
      let c = mkMinMaxCanonical(rv, rustF64Type(), rustF64Type())
      check validateRustCanonical(c) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 3p: canonical rrvF64NextUp / rrvF64NextDown + wire codec (v1.28)
# ---------------------------------------------------------------------------

suite "issue #984 v1.28 - canonical rrvF64NextUp / rrvF64NextDown + wire codec":

  proc mkNextCanonical(rv: RustRvalue; paramTy: RustType;
                       retTy: RustType): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "next_up_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: paramTy)],
      retType: retTy,
      body: @[
        RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
        RustStmt(kind: rskReturn)
      ])

  test "rrvF64NextUp round-trips through the wire (tag 0x3A, additive)":
    check rwF64NextUp == 0x3A'u8
    check rwF64NextDown == 0x3B'u8
    let rv = RustRvalue(kind: rrvF64NextUp,
      nextUpOperand: RustOperand(kind: ropCopy, place: "x"))
    let c = mkNextCanonical(rv, rustF64Type(), rustF64Type())
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvF64NextUp
    check dec.canonical.body[0].rvalue.nextUpOperand.place == "x"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "rrvF64NextDown round-trips through the wire (tag 0x3B, additive)":
    let rv = RustRvalue(kind: rrvF64NextDown,
      nextDownOperand: RustOperand(kind: ropCopy, place: "x"))
    let c = mkNextCanonical(rv, rustF64Type(), rustF64Type())
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvF64NextDown
    check dec.canonical.body[0].rvalue.nextDownOperand.place == "x"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "the 0x3A and 0x3B tag bytes are present and an unknown tag fails closed":
    for (tag, rv) in [
        (0x3A'u8, RustRvalue(kind: rrvF64NextUp,
          nextUpOperand: RustOperand(kind: ropCopy, place: "x"))),
        (0x3B'u8, RustRvalue(kind: rrvF64NextDown,
          nextDownOperand: RustOperand(kind: ropCopy, place: "x")))]:
      let w = serializeCanonicalWire(
        mkNextCanonical(rv, rustF64Type(), rustF64Type()))
      check w.ok
      var buf = w.bytes
      var flipped = false
      # Flip the LAST 8-byte-aligned occurrence of the tag (the rvalue tag
      # itself; an earlier byte at a smaller offset can coincide with the
      # tag value inside another field, as 0x3A does here).
      for i in countdown(buf.len - 1, 0):
        if buf[i] == tag and (i mod 8) == 0:
          buf[i] = 0x7F'u8
          flipped = true
          break
      check flipped
      let dec = deserializeCanonicalWire(buf)
      check not dec.ok
      check dec.error == rweUnsupportedKind

  test "rrvF64NextUp / rrvF64NextDown derivations yield the exact expressions (Nim leg)":
    let x = irVar("x", irTypeBitVec64())
    let cUp = mkNextCanonical(RustRvalue(kind: rrvF64NextUp,
      nextUpOperand: RustOperand(kind: ropCopy, place: "x")),
      rustF64Type(), rustF64Type())
    let dUp = rustCanonicalToIr(cUp)
    check dUp.ok
    check canonicalizePredicate(dUp.body) ==
      canonicalizePredicate(rustF64NextUpExpr(x))
    let cDown = mkNextCanonical(RustRvalue(kind: rrvF64NextDown,
      nextDownOperand: RustOperand(kind: ropCopy, place: "x")),
      rustF64Type(), rustF64Type())
    let dDown = rustCanonicalToIr(cDown)
    check dDown.ok
    check canonicalizePredicate(dDown.body) ==
      canonicalizePredicate(rustF64NextDownExpr(x))
    check canonicalizePredicate(rustF64NextUpExpr(x)) !=
      canonicalizePredicate(rustF64NextDownExpr(x))

  test "next_up / next_down on a non-f64 operand is refused by the derivation":
    for rv in [
        RustRvalue(kind: rrvF64NextUp,
          nextUpOperand: RustOperand(kind: ropCopy, place: "x")),
        RustRvalue(kind: rrvF64NextDown,
          nextDownOperand: RustOperand(kind: ropCopy, place: "x"))]:
      let c = mkNextCanonical(rv, rustU64Type(), rustF64Type())
      let der = rustCanonicalToIr(c)
      check not der.ok
      check der.error.contains("on non-f64 operand")

  test "next_up / next_down constant operands: exact f64 admitted, non-f64 refused (v1.39)":
    # v1.39 admits an EXACT f64 constant for next_up / next_down; a non-f64
    # constant is still refused at canonical validation.
    for rv in [
        RustRvalue(kind: rrvF64NextUp,
          nextUpOperand: RustOperand(kind: ropConstant, value: 0,
            ty: rustF64Type())),
        RustRvalue(kind: rrvF64NextDown,
          nextDownOperand: RustOperand(kind: ropConstant, value: 0,
            ty: rustF64Type()))]:
      let c = mkNextCanonical(rv, rustF64Type(), rustF64Type())
      check validateRustCanonical(c) == rceNone
    for rv in [
        RustRvalue(kind: rrvF64NextUp,
          nextUpOperand: RustOperand(kind: ropConstant, value: 0,
            ty: rustU64Type())),
        RustRvalue(kind: rrvF64NextDown,
          nextDownOperand: RustOperand(kind: ropConstant, value: 0,
            ty: rustU64Type()))]:
      let c = mkNextCanonical(rv, rustF64Type(), rustF64Type())
      check validateRustCanonical(c) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 3j: canonical rrvF64ToBits / rrvF64FromBits + wire codec (v1.20)
# ---------------------------------------------------------------------------

suite "issue #984 v1.20 - canonical rrvF64ToBits / rrvF64FromBits + wire codec":

  proc mkConvCanonical(rv: RustRvalue; paramTy, retTy: RustType;
                       fnName = "conv_f"): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: fnName,
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: paramTy)],
      retType: retTy,
      body: @[
        RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
        RustStmt(kind: rskReturn)
      ])

  test "rrvF64ToBits round-trips through the wire (tag 0x30, additive)":
    check rwF64ToBits == 0x30'u8
    check rwF64FromBits == 0x34'u8
    let c = mkConvCanonical(RustRvalue(kind: rrvF64ToBits,
      toBitsOperand: RustOperand(kind: ropCopy, place: "x")),
      rustF64Type(), rustU64Type(), "to_bits_f")
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.retType.kind == rtyInt
    check dec.canonical.retType.widthBits == 64
    check dec.canonical.body[0].rvalue.kind == rrvF64ToBits
    check dec.canonical.body[0].rvalue.toBitsOperand.place == "x"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "rrvF64FromBits round-trips through the wire (tag 0x34, additive)":
    let c = mkConvCanonical(RustRvalue(kind: rrvF64FromBits,
      fromBitsOperand: RustOperand(kind: ropCopy, place: "x")),
      rustU64Type(), rustF64Type(), "from_bits_f")
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.retType.kind == rtyFloat
    check dec.canonical.body[0].rvalue.kind == rrvF64FromBits
    check dec.canonical.body[0].rvalue.fromBitsOperand.place == "x"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "the 0x30 and 0x34 tag bytes are present and an unknown tag fails closed":
    for (tag, rv, inTy, outTy) in [
        (0x30'u8, RustRvalue(kind: rrvF64ToBits,
          toBitsOperand: RustOperand(kind: ropCopy, place: "x")),
         rustF64Type(), rustU64Type()),
        (0x34'u8, RustRvalue(kind: rrvF64FromBits,
          fromBitsOperand: RustOperand(kind: ropCopy, place: "x")),
         rustU64Type(), rustF64Type())]:
      let w = serializeCanonicalWire(mkConvCanonical(rv, inTy, outTy))
      check w.ok
      var buf = w.bytes
      var flipped = false
      for i in 0 ..< buf.len:
        if buf[i] == tag and (i mod 8) == 0:
          buf[i] = 0x7F'u8
          flipped = true
          break
      check flipped
      let dec = deserializeCanonicalWire(buf)
      check not dec.ok
      check dec.error == rweUnsupportedKind

  test "both derivations return the operand token itself (identity on the token)":
    let bv = irTypeBitVec64()
    let x = irVar("x", bv)
    let cTo = mkConvCanonical(RustRvalue(kind: rrvF64ToBits,
      toBitsOperand: RustOperand(kind: ropCopy, place: "x")),
      rustF64Type(), rustU64Type(), "to_bits_f")
    let dTo = rustCanonicalToIr(cTo)
    check dTo.ok
    # u64 return: a token VALUE (not a Prop), so no ite wrap
    check dTo.body.kind == irVar
    check dTo.body.varName == "x"
    check dTo.body.typ != nil and dTo.body.typ.kind == irtBitVec64
    let cFrom = mkConvCanonical(RustRvalue(kind: rrvF64FromBits,
      fromBitsOperand: RustOperand(kind: ropCopy, place: "x")),
      rustU64Type(), rustF64Type(), "from_bits_f")
    let dFrom = rustCanonicalToIr(cFrom)
    check dFrom.ok
    check dFrom.body.kind == irVar
    check dFrom.body.varName == "x"
    check dFrom.body.typ != nil and dFrom.body.typ.kind == irtBitVec64

  test "wrong-sort operands are refused by the derivation":
    let bv = irTypeBitVec64()
    let cToBad = mkConvCanonical(RustRvalue(kind: rrvF64ToBits,
      toBitsOperand: RustOperand(kind: ropCopy, place: "x")),
      rustU64Type(), rustU64Type(), "to_bits_f")
    let dToBad = rustCanonicalToIr(cToBad)
    check not dToBad.ok
    check dToBad.error.contains("to_bits on non-f64 operand")
    let cFromBad = mkConvCanonical(RustRvalue(kind: rrvF64FromBits,
      fromBitsOperand: RustOperand(kind: ropCopy, place: "x")),
      rustF64Type(), rustF64Type(), "from_bits_f")
    let dFromBad = rustCanonicalToIr(cFromBad)
    check not dFromBad.ok
    check dFromBad.error.contains("from_bits on non-u64 operand")

  test "constant operands: wrong-sort constants refused, exact-sort admitted (v1.38)":
    # v1.38 admits an EXACT f64 constant for to_bits and an EXACT u64 constant
    # for from_bits; a wrong-sort constant is still refused.
    for (rv, retTy) in [
        (RustRvalue(kind: rrvF64ToBits,
          toBitsOperand: RustOperand(kind: ropConstant, value: 0,
            ty: rustU64Type())), rustU64Type()),
        (RustRvalue(kind: rrvF64FromBits,
          fromBitsOperand: RustOperand(kind: ropConstant, value: 0,
            ty: rustF64Type())), rustF64Type())]:
      let c = mkConvCanonical(rv, rustF64Type(), retTy)
      check validateRustCanonical(c) == rceUnsupportedGrammar
    let cTo = mkConvCanonical(RustRvalue(kind: rrvF64ToBits,
        toBitsOperand: RustOperand(kind: ropConstant,
          value: cast[int64](0x3FF0000000000000'u64), ty: rustF64Type())),
      rustF64Type(), rustU64Type())
    check validateRustCanonical(cTo) == rceNone
    let cFrom = mkConvCanonical(RustRvalue(kind: rrvF64FromBits,
        fromBitsOperand: RustOperand(kind: ropConstant,
          value: cast[int64](0x3FF0000000000000'u64), ty: rustU64Type())),
      rustF64Type(), rustF64Type())
    check validateRustCanonical(cFrom) == rceNone

# ---------------------------------------------------------------------------
# Suite 4d3: the closed-template renderer for f64 literal-returning subjects (v1.21)
# ---------------------------------------------------------------------------

suite "issue #984 v1.21 - canonical f64 literal constants + wire codec":

  test "the two-part literal form carries the f64 bit pattern":
    # 0.5 = 0x3FE0000000000000 rides `value`; -0.0 = 0x8000000000000000 rides
    # `valueU64` (the u64-domain half of the disjoint split).
    let posHalf = RustCanonical(
      modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "half_f", returnPlace: "_0", failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustF64Type(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvUse,
            operand: RustOperand(kind: ropConstant,
              value: cast[int64](0x3FE0000000000000'u64), ty: rustF64Type()))),
        RustStmt(kind: rskReturn)])
    check validateRustCanonical(posHalf) == rceNone
    let w = serializeCanonicalWire(posHalf)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    let op = dec.canonical.body[0].rvalue.operand
    check op.kind == ropConstant
    check op.ty.kind == rtyFloat
    check cast[uint64](op.value) == 0x3FE0000000000000'u64
    let negZero = RustCanonical(
      modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "neg_zero_f", returnPlace: "_0", failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustF64Type(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvUse,
            operand: RustOperand(kind: ropConstant,
              valueU64: 0x8000000000000000'u64, ty: rustF64Type()))),
        RustStmt(kind: rskReturn)])
    check validateRustCanonical(negZero) == rceNone
    let w2 = serializeCanonicalWire(negZero)
    check w2.ok
    let dec2 = deserializeCanonicalWire(w2.bytes)
    check dec2.ok
    check dec2.canonical.body[0].rvalue.operand.valueU64 ==
      0x8000000000000000'u64
    check dec2.canonical.body[0].rvalue.operand.ty.kind == rtyFloat

  test "an f64 constant carries its exact pattern into the IR token":
    let bv = irTypeBitVec64()
    let c = RustCanonical(
      modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "half_f", returnPlace: "_0", failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustF64Type(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvUse,
            operand: RustOperand(kind: ropConstant,
              value: cast[int64](0x3FE0000000000000'u64), ty: rustF64Type()))),
        RustStmt(kind: rskReturn)])
    let d = rustCanonicalToIr(c)
    check d.ok
    check d.body.kind == irLit
    check cast[uint64](d.body.litVal) == 0x3FE0000000000000'u64
    check d.body.typ.kind == irtBitVec64

  test "an f64 constant with the wrong interned type is refused":
    let bad = RustCanonical(
      modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "bad", returnPlace: "_0", failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustU64Type())],
      retType: rustU64Type(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvUse,
            operand: RustOperand(kind: ropConstant, value: 0,
              ty: rustAdtType("core::option::Option")))),
        RustStmt(kind: rskReturn)])
    check validateRustCanonical(bad) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 4: the closed-template renderer for an is_finite subject
# ---------------------------------------------------------------------------

suite "issue #984 v1.9 - closed-template Lean obligation rendering":

  let c = RustCanonical(
    modulePath: "synth",
    sourceIdentity: "src/lib.rs:1:0-1:1",
    funcName: "is_finite_f",
    returnPlace: "_0",
    failureMode: rfmNoneObserved,
    params: @[RustParam(name: "x", ty: rustF64Type())],
    retType: rustBoolType(),
    body: @[
      RustStmt(kind: rskAssign, dest: "_0",
        rvalue: RustRvalue(kind: rrvIsFinite,
          finiteOperand: RustOperand(kind: ropCopy, place: "x"))),
      RustStmt(kind: rskReturn)
    ])

  test "renders the closed template family with the exact predicate":
    let post = parseClosedSpecPost("result == is_finite(x)",
      @[(name: "x", ty: rustF64Type())], rustBoolType())
    check post.ok
    let r = renderRustObligationLean(c, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)
    check r.leanSource.contains(
      "def is_finite_f : Int \u2192 Int :=")
    check r.leanSource.contains(
      "(if ((x < 9218868437227405312) \u2228 (\u00AC (x < 9223372036854775808) \u2227 " &
      "(x < 18442240474082181120))) then 1 else 0)")
    check r.leanSource.contains(
      "\u2200 (x : Int), ((0 \u2264 x) \u2227 (x \u2264 18446744073709551615)) \u2192")
    check r.leanSource.endsWith("  unfold is_finite_f\n  omega\n")
    check rustPropositionFromSource(r.leanSource) == r.proposition

  test "the is_finite predicate itself is a rendered spec postcondition":
    let post = parseClosedSpecPost("is_finite(x)",
      @[(name: "x", ty: rustF64Type())], rustBoolType())
    check post.ok
    let r = renderRustObligationLean(c, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)

# ---------------------------------------------------------------------------
# Suite 4a: the closed-template renderer for an is_nan subject (v1.10)
# ---------------------------------------------------------------------------

suite "issue #984 v1.10 - closed-template Lean obligation rendering (is_nan)":

  let cNan = RustCanonical(
    modulePath: "synth",
    sourceIdentity: "src/lib.rs:1:0-1:1",
    funcName: "is_nan_f",
    returnPlace: "_0",
    failureMode: rfmNoneObserved,
    params: @[RustParam(name: "x", ty: rustF64Type())],
    retType: rustBoolType(),
    body: @[
      RustStmt(kind: rskAssign, dest: "_0",
        rvalue: RustRvalue(kind: rrvIsNan,
          nanOperand: RustOperand(kind: ropCopy, place: "x"))),
      RustStmt(kind: rskReturn)
    ])

  test "renders the closed template family with the exact NaN predicate":
    let post = parseClosedSpecPost("result == is_nan(x)",
      @[(name: "x", ty: rustF64Type())], rustBoolType())
    check post.ok
    let r = renderRustObligationLean(cNan, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)
    check r.leanSource.contains("def is_nan_f : Int \u2192 Int :=")
    check r.leanSource.contains(
      "(if (((x < 9223372036854775808) \u2227 \u00AC (x < 9218868437227405313)) " &
      "\u2228 \u00AC (x < 18442240474082181121)) then 1 else 0)")
    check r.leanSource.contains(
      "\u2200 (x : Int), ((0 \u2264 x) \u2227 (x \u2264 18446744073709551615)) \u2192")
    check r.leanSource.endsWith("  unfold is_nan_f\n  omega\n")
    check rustPropositionFromSource(r.leanSource) == r.proposition

  test "the is_nan predicate itself is a rendered spec postcondition":
    let post = parseClosedSpecPost("is_nan(x)",
      @[(name: "x", ty: rustF64Type())], rustBoolType())
    check post.ok
    let r = renderRustObligationLean(cNan, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)

# ---------------------------------------------------------------------------
# Suite 4c: the closed-template renderer for an is_infinite subject (v1.11)
# ---------------------------------------------------------------------------

suite "issue #984 v1.11 - closed-template Lean obligation rendering (is_infinite)":

  let cInf = RustCanonical(
    modulePath: "synth",
    sourceIdentity: "src/lib.rs:1:0-1:1",
    funcName: "is_infinite_f",
    returnPlace: "_0",
    failureMode: rfmNoneObserved,
    params: @[RustParam(name: "x", ty: rustF64Type())],
    retType: rustBoolType(),
    body: @[
      RustStmt(kind: rskAssign, dest: "_0",
        rvalue: RustRvalue(kind: rrvIsInfinite,
          infiniteOperand: RustOperand(kind: ropCopy, place: "x"))),
      RustStmt(kind: rskReturn)
    ])

  test "renders the closed template family with the exact infinity predicate":
    let post = parseClosedSpecPost("result == is_infinite(x)",
      @[(name: "x", ty: rustF64Type())], rustBoolType())
    check post.ok
    let r = renderRustObligationLean(cInf, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)
    check r.leanSource.contains("def is_infinite_f : Int \u2192 Int :=")
    check r.leanSource.contains(
      "(if ((\u00AC (x < 9218868437227405312) \u2227 (x < 9218868437227405313)) " &
      "\u2228 (\u00AC (x < 18442240474082181120) \u2227 (x < 18442240474082181121))) then 1 else 0)")
    check r.leanSource.contains(
      "\u2200 (x : Int), ((0 \u2264 x) \u2227 (x \u2264 18446744073709551615)) \u2192")
    check r.leanSource.endsWith("  unfold is_infinite_f\n  omega\n")
    check rustPropositionFromSource(r.leanSource) == r.proposition

  test "the is_infinite predicate itself is a rendered spec postcondition":
    let post = parseClosedSpecPost("is_infinite(x)",
      @[(name: "x", ty: rustF64Type())], rustBoolType())
    check post.ok
    let r = renderRustObligationLean(cInf, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)

# ---------------------------------------------------------------------------
# Suite 4d: the closed-template renderer for an f64 equality subject (v1.12)
# ---------------------------------------------------------------------------

suite "issue #984 v1.12 - closed-template Lean obligation rendering (f64 equality)":

  let cEq = RustCanonical(
    modulePath: "synth",
    sourceIdentity: "src/lib.rs:1:0-1:1",
    funcName: "eq_f",
    returnPlace: "_0",
    failureMode: rfmNoneObserved,
    params: @[RustParam(name: "x", ty: rustF64Type()),
              RustParam(name: "y", ty: rustF64Type())],
    retType: rustBoolType(),
    body: @[
      RustStmt(kind: rskAssign, dest: "_0",
        rvalue: RustRvalue(kind: rrvBinaryOp, form: rboEq,
          lhs: RustOperand(kind: ropCopy, place: "x"),
          rhs: RustOperand(kind: ropCopy, place: "y"))),
      RustStmt(kind: rskReturn)
    ])

  test "renders the closed template family with the exact equality predicate":
    let post = parseClosedSpecPost("result == (x == y)",
      @[(name: "x", ty: rustF64Type()), (name: "y", ty: rustF64Type())],
      rustBoolType())
    check post.ok
    let r = renderRustObligationLean(cEq, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)
    check r.leanSource.contains("def eq_f : Int \u2192 Int \u2192 Int :=")
    check r.leanSource.contains(
      "\u00AC (x < y) \u2227 \u00AC (y < x)")
    check r.leanSource.contains(
      "(x < 1) \u2228 (\u00AC (x < 9223372036854775808) \u2227 (x < 9223372036854775809))")
    check r.leanSource.contains(
      "(y < 1) \u2228 (\u00AC (y < 9223372036854775808) \u2227 (y < 9223372036854775809))")
    check r.leanSource.endsWith("  unfold eq_f\n  omega\n")
    check rustPropositionFromSource(r.leanSource) == r.proposition

  test "the x == y predicate itself is a rendered spec postcondition":
    let post = parseClosedSpecPost("x == y",
      @[(name: "x", ty: rustF64Type()), (name: "y", ty: rustF64Type())],
      rustBoolType())
    check post.ok
    let r = renderRustObligationLean(cEq, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)

# ---------------------------------------------------------------------------
# Suite 4d2: the closed-template renderer for f64 ordering subjects (v1.17)
# ---------------------------------------------------------------------------

suite "issue #984 v1.17 - closed-template Lean obligation rendering (f64 ordering)":

  proc mkOrdSubject(fnName: string; form: RustBinOpForm): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: fnName,
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type()),
                RustParam(name: "y", ty: rustF64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvBinaryOp, form: form,
            lhs: RustOperand(kind: ropCopy, place: "x"),
            rhs: RustOperand(kind: ropCopy, place: "y"))),
        RustStmt(kind: rskReturn)
      ])

  let envXY = @[(name: "x", ty: rustF64Type()),
                (name: "y", ty: rustF64Type())]

  test "renders the closed template family with the exact ordering predicate":
    let cLt = mkOrdSubject("lt_f", rboLt)
    let post = parseClosedSpecPost("result == (x < y)", envXY,
      rustBoolType())
    check post.ok
    let r = renderRustObligationLean(cLt, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)
    check r.leanSource.contains("def lt_f : Int \u2192 Int \u2192 Int :=")
    check r.leanSource.contains("\u00AC (x < 9223372036854775808)")
    check r.leanSource.contains("(y < x)")
    check r.leanSource.contains("(x < y)")
    check r.leanSource.endsWith("  unfold lt_f\n  omega\n")
    check rustPropositionFromSource(r.leanSource) == r.proposition

  test "le_f, gt_f and ge_f render the swapped-operand ordering templates":
    for (fnName, form, opSym) in [("le_f", rboLe, "<="),
                                  ("gt_f", rboGt, ">"),
                                  ("ge_f", rboGe, ">=")]:
      let c = mkOrdSubject(fnName, form)
      let post = parseClosedSpecPost("result == (x " & opSym & " y)",
        envXY, rustBoolType())
      check post.ok
      let r = renderRustObligationLean(c, "0".repeat(64), post.expr)
      check r.ok
      check rustTemplateInFamily(r.leanSource)
      check r.leanSource.contains("def " & fnName & " : Int \u2192 Int \u2192 Int :=")
      check r.leanSource.endsWith("  unfold " & fnName & "\n  omega\n")
      check rustPropositionFromSource(r.leanSource) == r.proposition

  test "the ordering predicate itself is a rendered spec postcondition":
    let cLt = mkOrdSubject("lt_f", rboLt)
    let post = parseClosedSpecPost("x < y", envXY, rustBoolType())
    check post.ok
    let r = renderRustObligationLean(cLt, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)

# ---------------------------------------------------------------------------
# Suite 4h: closed-template renderer for is_normal / is_subnormal (v1.18)
# ---------------------------------------------------------------------------

suite "issue #984 v1.18 - closed-template Lean obligation rendering (exponent class)":

  let cNormal = RustCanonical(
    modulePath: "synth",
    sourceIdentity: "src/lib.rs:1:0-1:1",
    funcName: "is_normal_f",
    returnPlace: "_0",
    failureMode: rfmNoneObserved,
    params: @[RustParam(name: "x", ty: rustF64Type())],
    retType: rustBoolType(),
    body: @[
      RustStmt(kind: rskAssign, dest: "_0",
        rvalue: RustRvalue(kind: rrvIsNormal,
          normalOperand: RustOperand(kind: ropCopy, place: "x"))),
      RustStmt(kind: rskReturn)
    ])

  let cSubnormal = RustCanonical(
    modulePath: "synth",
    sourceIdentity: "src/lib.rs:1:0-1:1",
    funcName: "is_subnormal_f",
    returnPlace: "_0",
    failureMode: rfmNoneObserved,
    params: @[RustParam(name: "x", ty: rustF64Type())],
    retType: rustBoolType(),
    body: @[
      RustStmt(kind: rskAssign, dest: "_0",
        rvalue: RustRvalue(kind: rrvIsSubnormal,
          subnormalOperand: RustOperand(kind: ropCopy, place: "x"))),
      RustStmt(kind: rskReturn)
    ])

  test "renders is_normal in the closed template family with the exponent test":
    let post = parseClosedSpecPost("result == is_normal(x)",
      @[(name: "x", ty: rustF64Type())], rustBoolType())
    check post.ok
    let r = renderRustObligationLean(cNormal, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)
    check r.leanSource.contains("def is_normal_f : Int \u2192 Int :=")
    check r.leanSource.contains(
      "\u2200 (x : Int), ((0 \u2264 x) \u2227 (x \u2264 18446744073709551615)) \u2192")
    check r.leanSource.endsWith("  unfold is_normal_f\n  omega\n")
    check rustPropositionFromSource(r.leanSource) == r.proposition

  test "renders is_subnormal in the closed template family with the band test":
    let post = parseClosedSpecPost("result == is_subnormal(x)",
      @[(name: "x", ty: rustF64Type())], rustBoolType())
    check post.ok
    let r = renderRustObligationLean(cSubnormal, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)
    check r.leanSource.contains("def is_subnormal_f : Int \u2192 Int :=")
    check r.leanSource.contains("(x < 4503599627370496)")
    check r.leanSource.contains("(x < 9227875636482146304)")
    check r.leanSource.endsWith("  unfold is_subnormal_f\n  omega\n")
    check rustPropositionFromSource(r.leanSource) == r.proposition

  test "the predicates themselves are rendered spec postconditions":
    let pn = parseClosedSpecPost("is_normal(x)",
      @[(name: "x", ty: rustF64Type())], rustBoolType())
    check pn.ok
    check renderRustObligationLean(cNormal, "0".repeat(64), pn.expr).ok
    let ps = parseClosedSpecPost("is_subnormal(x)",
      @[(name: "x", ty: rustF64Type())], rustBoolType())
    check ps.ok
    check renderRustObligationLean(cSubnormal, "0".repeat(64), ps.expr).ok

# ---------------------------------------------------------------------------
# Suite 4e: the closed-template renderer for an is_sign_negative subject (v1.13)
# ---------------------------------------------------------------------------

suite "issue #984 v1.13 - closed-template Lean obligation rendering (is_sign_negative)":

  let cSign = RustCanonical(
    modulePath: "synth",
    sourceIdentity: "src/lib.rs:1:0-1:1",
    funcName: "is_sign_negative_f",
    returnPlace: "_0",
    failureMode: rfmNoneObserved,
    params: @[RustParam(name: "x", ty: rustF64Type())],
    retType: rustBoolType(),
    body: @[
      RustStmt(kind: rskAssign, dest: "_0",
        rvalue: RustRvalue(kind: rrvIsSignNegative,
          signNegativeOperand: RustOperand(kind: ropCopy, place: "x"))),
      RustStmt(kind: rskReturn)
    ])

  test "renders the closed template family with the exact sign-bit predicate":
    let post = parseClosedSpecPost("result == is_sign_negative(x)",
      @[(name: "x", ty: rustF64Type())], rustBoolType())
    check post.ok
    let r = renderRustObligationLean(cSign, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)
    check r.leanSource.contains("def is_sign_negative_f : Int \u2192 Int :=")
    check r.leanSource.contains(
      "(if \u00AC (x < 9223372036854775808) then 1 else 0)")
    check r.leanSource.contains(
      "\u2200 (x : Int), ((0 \u2264 x) \u2227 (x \u2264 18446744073709551615)) \u2192")
    check r.leanSource.endsWith("  unfold is_sign_negative_f\n  omega\n")
    check rustPropositionFromSource(r.leanSource) == r.proposition

  test "the is_sign_negative predicate itself is a rendered spec postcondition":
    let post = parseClosedSpecPost("is_sign_negative(x)",
      @[(name: "x", ty: rustF64Type())], rustBoolType())
    check post.ok
    let r = renderRustObligationLean(cSign, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)

# ---------------------------------------------------------------------------
# Suite 4g: the closed-template renderer for an is_sign_positive subject (v1.16)
# ---------------------------------------------------------------------------

suite "issue #984 v1.16 - closed-template Lean obligation rendering (is_sign_positive)":

  let cSignPos = RustCanonical(
    modulePath: "synth",
    sourceIdentity: "src/lib.rs:1:0-1:1",
    funcName: "is_sign_positive_f",
    returnPlace: "_0",
    failureMode: rfmNoneObserved,
    params: @[RustParam(name: "x", ty: rustF64Type())],
    retType: rustBoolType(),
    body: @[
      RustStmt(kind: rskAssign, dest: "_0",
        rvalue: RustRvalue(kind: rrvIsSignPositive,
          signPositiveOperand: RustOperand(kind: ropCopy, place: "x"))),
      RustStmt(kind: rskReturn)
    ])

  test "renders the closed template family with the exact sign-bit predicate":
    let post = parseClosedSpecPost("result == is_sign_positive(x)",
      @[(name: "x", ty: rustF64Type())], rustBoolType())
    check post.ok
    let r = renderRustObligationLean(cSignPos, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)
    check r.leanSource.contains("def is_sign_positive_f : Int \u2192 Int :=")
    check r.leanSource.contains(
      "(if (x < 9223372036854775808) then 1 else 0)")
    check r.leanSource.contains(
      "\u2200 (x : Int), ((0 \u2264 x) \u2227 (x \u2264 18446744073709551615)) \u2192")
    check r.leanSource.endsWith("  unfold is_sign_positive_f\n  omega\n")
    check rustPropositionFromSource(r.leanSource) == r.proposition

  test "the is_sign_positive predicate itself is a rendered spec postcondition":
    let post = parseClosedSpecPost("is_sign_positive(x)",
      @[(name: "x", ty: rustF64Type())], rustBoolType())
    check post.ok
    let r = renderRustObligationLean(cSignPos, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)

# ---------------------------------------------------------------------------
# Suite 4i: closed-template renderer for an abs subject (v1.19)
# ---------------------------------------------------------------------------

suite "issue #984 v1.19 - closed-template Lean obligation rendering (f64 abs)":

  let cAbs = RustCanonical(
    modulePath: "synth",
    sourceIdentity: "src/lib.rs:1:0-1:1",
    funcName: "abs_f",
    returnPlace: "_0",
    failureMode: rfmNoneObserved,
    params: @[RustParam(name: "x", ty: rustF64Type())],
    retType: rustF64Type(),
    body: @[
      RustStmt(kind: rskAssign, dest: "_0",
        rvalue: RustRvalue(kind: rrvF64Abs,
          absOperand: RustOperand(kind: ropCopy, place: "x"))),
      RustStmt(kind: rskReturn)
    ])

  test "renders the closed template family with the sign-clear ite expression":
    let post = parseClosedSpecPost("is_sign_positive(result)",
      @[(name: "x", ty: rustF64Type())], rustF64Type())
    check post.ok
    let r = renderRustObligationLean(cAbs, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)
    check r.leanSource.contains("def abs_f : Int \u2192 Int :=")
    check r.leanSource.contains(
      "(if (x < 9223372036854775808) then x else (x - 9223372036854775808))")
    check r.leanSource.endsWith("  unfold abs_f\n  omega\n")
    check rustPropositionFromSource(r.leanSource) == r.proposition

# ---------------------------------------------------------------------------
# Suite 4j: closed-template renderer for to_bits / from_bits (v1.20)
# ---------------------------------------------------------------------------

suite "issue #984 v1.20 - closed-template Lean obligation rendering (to_bits / from_bits)":

  test "to_bits renders the u64 range template (result >= 0)":
    let cTo = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "to_bits_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustU64Type(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvF64ToBits,
            toBitsOperand: RustOperand(kind: ropCopy, place: "x"))),
        RustStmt(kind: rskReturn)
      ])
    let post = parseClosedSpecPost("result >= 0",
      @[(name: "x", ty: rustF64Type())], rustU64Type())
    check post.ok
    let r = renderRustObligationLean(cTo, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)
    check r.leanSource.contains("def to_bits_f : Int \u2192 Int :=")
    check r.leanSource.endsWith("  unfold to_bits_f\n  omega\n")
    check rustPropositionFromSource(r.leanSource) == r.proposition

  test "from_bits renders the sign-trichotomy template":
    let cFrom = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "from_bits_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustU64Type())],
      retType: rustF64Type(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvF64FromBits,
            fromBitsOperand: RustOperand(kind: ropCopy, place: "x"))),
        RustStmt(kind: rskReturn)
      ])
    let post = parseClosedSpecPost(
      "is_sign_positive(result) || is_sign_negative(result)",
      @[(name: "x", ty: rustU64Type())], rustF64Type())
    check post.ok
    let r = renderRustObligationLean(cFrom, "0".repeat(64), post.expr)
    check r.ok
    check rustTemplateInFamily(r.leanSource)
    check r.leanSource.contains("def from_bits_f : Int \u2192 Int :=")
    check r.leanSource.endsWith("  unfold from_bits_f\n  omega\n")
    check rustPropositionFromSource(r.leanSource) == r.proposition

# ---------------------------------------------------------------------------
# Suite 4b: regression - lowerPostconditionToLean renders u64-domain literals
# ---------------------------------------------------------------------------

suite "issue #984 v1.9 - regression: spec lowering renders u64-domain literals":

  test "lowerPostconditionToLean renders litU64 as its unsigned decimal value":
    # The v1.2 two-part literal form: a u64-domain literal carries litVal=0
    # and litU64=<value>. The spec lowering must render the unsigned value,
    # never the zeroed signed litVal (that was a silent mis-render).
    let bv = irTypeBitVec64()
    let big = irLitU64(0xFFF0000000000000'u64)  # 18442240474082181120
    let post = irEq(irVar("result", bv),
      IRExpr(kind: irIf, ifCond: irBinOp(boLtU, irVar("x", bv), big),
             ifThen: irLit(1), ifElse: irLit(0), typ: bv))
    let names = toHashSet(["x"])
    let lowered = lowerPostconditionToLean(post, "f",
      @[RustParam(name: "x", ty: rustF64Type())], names)
    check lowered.contains("18442240474082181120")
    check not lowered.contains("< 0")

  test "lowerPostconditionToLean renders a signed-domain literal unchanged":
    let bv = irTypeBitVec64()
    let post = irEq(irVar("result", bv), irLit(42'i64))
    let lowered = lowerPostconditionToLean(post, "f",
      @[RustParam(name: "x", ty: rustF64Type())], toHashSet(["x"]))
    check lowered.contains("42")

# ---------------------------------------------------------------------------
# Suite 5: the committed measured fixture (producer end-to-end)
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.21 - measured exact f64 literals (fixture end-to-end)":

    let f = parseLlbcFile(FixturePath)
    check f.ok

    test "half_f: the exact literal 0.5 lowers to the token 0x3FE0000000000000":
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::half_f")
      check r.ok
      if r.ok:
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irLit
        check cast[uint64](d.body.litVal) == 0x3FE0000000000000'u64
        check d.body.typ.kind == irtBitVec64
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok

    test "neg_one_half_f: -1.5 lowers to 0xBFF8000000000000 and -0.0 to 0x800...":
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_one_half_f")
      check r.ok
      if r.ok:
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irLit
        # 0xBFF8000000000000 >= 2^63 rides the u64-domain half of the
        # two-part literal form (never reinterpreted into signed litVal).
        check d.body.litU64 == 0xBFF8000000000000'u64
      let z = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_zero_f")
      check z.ok
      if z.ok:
        let d = rustCanonicalToIr(z.canonical)
        check d.ok
        check d.body.kind == irLit
        check d.body.litU64 == 0x8000000000000000'u64

    test "lt_half_f / eq_half_f: an exact literal ordering operand is admitted":
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::lt_half_f")
      check r.ok
      if r.ok:
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
      let e = llbcFunctionToCanonical(f.root, "axiom_f64_probe::eq_half_f")
      check e.ok
      if e.ok:
        let d = rustCanonicalToIr(e.canonical)
        check d.ok

    test "pick_half_f: both collapsed arms carry exact literals":
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::pick_half_f")
      check r.ok
      if r.ok:
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irIf

    test "tenth_f / big_f: correctly rounded decimal literals are admitted (v1.50)":
      let t = llbcFunctionToCanonical(f.root, "axiom_f64_probe::tenth_f")
      check t.ok
      if t.ok:
        let d = rustCanonicalToIr(t.canonical)
        check d.ok
        check d.body.kind == irLit
        check cast[uint64](d.body.litVal) == 0x3FB999999999999A'u64
      let b = llbcFunctionToCanonical(f.root, "axiom_f64_probe::big_f")
      check b.ok
      if b.ok:
        let d = rustCanonicalToIr(b.canonical)
        check d.ok
        check d.body.kind == irLit
        check cast[uint64](d.body.litVal) == 0x7FE1CCF385EBC8A0'u64

    test "is_finite_then_id: the exact literal 0.0 and the collapsed is_finite Call decode":
      # v1.21 admitted the exact 0.0 literal; v1.49 admits the collapsed
      # f64::is_finite Call inside the boolean Switch collapse (canonical
      # rrvExpr with rexIsFinite), so the measured body is now decoded.
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_finite_then_id")
      check r.ok
      check r.error == rceNone
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat

# ---------------------------------------------------------------------------
# Suite 5b: the committed measured fixture (producer end-to-end)
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.9 - measured charon 0.1.281 fixture (f64::is_finite)":

    let f = parseLlbcFile(FixturePath)
    check f.ok

    test "is_finite_f: the intrinsic Call lowers to rrvIsFinite":
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::is_finite_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 1
        check r.canonical.retType.kind == rtyBool
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawFinite = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvIsFinite:
            sawFinite = true
            check s.rvalue.finiteOperand.kind in {ropCopy, ropMove}
        check sawFinite
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok

    test "is_nan_f: the intrinsic Call lowers to rrvIsNan":
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::is_nan_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 1
        check r.canonical.retType.kind == rtyBool
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawNan = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvIsNan:
            sawNan = true
            check s.rvalue.nanOperand.kind in {ropCopy, ropMove}
        check sawNan
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok

    test "is_nan_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      if not (lakePresent and leanProjectBuilt):
        skip()
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_nan_f")
      check r.ok
      let verdict = runRustExtractionAgreement(r.canonical,
        projectRoot = RepoRoot)
      check verdict.verdict == eaAgree
      check verdict.nimDigest.len == 64
      check verdict.nimDigest == verdict.leanDigest

    test "is_nan_f obligation renders and the differential agrees":
      if not (lakePresent and leanProjectBuilt):
        skip()
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_nan_f")
      check r.ok
      let post = parseClosedSpecPost("result == is_nan(x)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      check rustTemplateInFamily(rend.leanSource)
      check rend.leanSource.contains("def is_nan_f : Int \u2192 Int :=")

    test "is_infinite_f: the intrinsic Call lowers to rrvIsInfinite":
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_infinite_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 1
        check r.canonical.retType.kind == rtyBool
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawInfinite = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvIsInfinite:
            sawInfinite = true
            check s.rvalue.infiniteOperand.kind in {ropCopy, ropMove}
        check sawInfinite
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok

    test "is_infinite_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      if not (lakePresent and leanProjectBuilt):
        skip()
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_infinite_f")
      check r.ok
      let verdict = runRustExtractionAgreement(r.canonical,
        projectRoot = RepoRoot)
      check verdict.verdict == eaAgree
      check verdict.nimDigest.len == 64
      check verdict.nimDigest == verdict.leanDigest

    test "is_infinite_f obligation renders and the differential agrees":
      if not (lakePresent and leanProjectBuilt):
        skip()
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_infinite_f")
      check r.ok
      let post = parseClosedSpecPost("result == is_infinite(x)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      check rustTemplateInFamily(rend.leanSource)
      check rend.leanSource.contains("def is_infinite_f : Int \u2192 Int :=")

    test "is_sign_negative_f: the intrinsic Call lowers to rrvIsSignNegative":
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_sign_negative_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 1
        check r.canonical.retType.kind == rtyBool
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawSign = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvIsSignNegative:
            sawSign = true
            check s.rvalue.signNegativeOperand.kind in {ropCopy, ropMove}
        check sawSign
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok

    test "is_sign_negative_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      if not (lakePresent and leanProjectBuilt):
        skip()
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_sign_negative_f")
      check r.ok
      let verdict = runRustExtractionAgreement(r.canonical,
        projectRoot = RepoRoot)
      check verdict.verdict == eaAgree
      check verdict.nimDigest.len == 64
      check verdict.nimDigest == verdict.leanDigest

    test "is_sign_negative_f obligation renders and the differential agrees":
      if not (lakePresent and leanProjectBuilt):
        skip()
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_sign_negative_f")
      check r.ok
      let post = parseClosedSpecPost("result == is_sign_negative(x)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      check rustTemplateInFamily(rend.leanSource)
      check rend.leanSource.contains("def is_sign_negative_f : Int \u2192 Int :=")

    test "eq_f: f64 BinaryOp(Eq) lowers to rrvBinaryOp rboEq with f64 operands":
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::eq_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 2
        if r.canonical.params.len == 2:
          check r.canonical.params[0].ty.kind == rtyFloat
          check r.canonical.params[1].ty.kind == rtyFloat
        check r.canonical.retType.kind == rtyBool
        var sawEq = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvBinaryOp and
              s.rvalue.form == rboEq:
            sawEq = true
        check sawEq
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok

    test "eq_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      if not (lakePresent and leanProjectBuilt):
        skip()
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::eq_f")
      check r.ok
      let verdict = runRustExtractionAgreement(r.canonical,
        projectRoot = RepoRoot)
      check verdict.verdict == eaAgree
      check verdict.nimDigest.len == 64
      check verdict.nimDigest == verdict.leanDigest

    test "eq_f obligation renders and the differential agrees":
      if not (lakePresent and leanProjectBuilt):
        skip()
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::eq_f")
      check r.ok
      let post = parseClosedSpecPost("result == (x == y)",
        @[(name: "x", ty: r.canonical.params[0].ty),
          (name: "y", ty: r.canonical.params[1].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      check rustTemplateInFamily(rend.leanSource)
      check rend.leanSource.contains("def eq_f : Int \u2192 Int \u2192 Int :=")

    test "is_sign_positive_f: the intrinsic Call lowers to rrvIsSignPositive":
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_sign_positive_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 1
        check r.canonical.retType.kind == rtyBool
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawSignPos = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvIsSignPositive:
            sawSignPos = true
            check s.rvalue.signPositiveOperand.kind in {ropCopy, ropMove}
        check sawSignPos
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok

    test "is_sign_positive_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      if not (lakePresent and leanProjectBuilt):
        skip()
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_sign_positive_f")
      check r.ok
      let verdict = runRustExtractionAgreement(r.canonical,
        projectRoot = RepoRoot)
      check verdict.verdict == eaAgree
      check verdict.nimDigest.len == 64
      check verdict.nimDigest == verdict.leanDigest

    test "is_sign_positive_f obligation renders and the differential agrees":
      if not (lakePresent and leanProjectBuilt):
        skip()
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_sign_positive_f")
      check r.ok
      let post = parseClosedSpecPost("result == is_sign_positive(x)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      check rustTemplateInFamily(rend.leanSource)
      check rend.leanSource.contains("def is_sign_positive_f : Int \u2192 Int :=")

    let ordCases = [("lt_f", "<", rboLt), ("le_f", "<=", rboLe),
                    ("gt_f", ">", rboGt), ("ge_f", ">=", rboGe)]

    test "lt_f/le_f/gt_f/ge_f: f64 BinaryOp ordering lowers to the rrvBinaryOp forms":
      for (ordFn, ordSym, ordForm) in ordCases:
        checkpoint("function " & ordFn)
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & ordFn)
        check r.ok
        if not r.ok:
          echo "    producer reason: ", r.reason
        else:
          check r.error == rceNone
          check validateRustCanonical(r.canonical) == rceNone
          check r.canonical.params.len == 2
          if r.canonical.params.len == 2:
            check r.canonical.params[0].ty.kind == rtyFloat
            check r.canonical.params[1].ty.kind == rtyFloat
          check r.canonical.retType.kind == rtyBool
          var sawOrd = false
          for s in r.canonical.body:
            if s.kind == rskAssign and s.rvalue.kind == rrvBinaryOp and
                s.rvalue.form == ordForm:
              sawOrd = true
          check sawOrd
          let w = serializeCanonicalWire(r.canonical)
          check w.ok
          let dec = deserializeCanonicalWire(w.bytes)
          check dec.ok
          var sawDecOrd = false
          for s in dec.canonical.body:
            if s.kind == rskAssign and s.rvalue.kind == rrvBinaryOp and
                s.rvalue.form == ordForm:
              sawDecOrd = true
          check sawDecOrd

    test "lt_f/le_f/gt_f/ge_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      if not (lakePresent and leanProjectBuilt):
        skip()
      for (ordFn, ordSym, ordForm) in ordCases:
        checkpoint("function " & ordFn)
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & ordFn)
        check r.ok
        let verdict = runRustExtractionAgreement(r.canonical,
          projectRoot = RepoRoot)
        check verdict.verdict == eaAgree
        check verdict.nimDigest.len == 64
        check verdict.nimDigest == verdict.leanDigest

    test "lt_f/le_f/gt_f/ge_f obligations render in the closed template family":
      for (ordFn, ordSym, ordForm) in ordCases:
        checkpoint("function " & ordFn)
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & ordFn)
        check r.ok
        let post = parseClosedSpecPost("result == (x " & ordSym & " y)",
          @[(name: "x", ty: r.canonical.params[0].ty),
            (name: "y", ty: r.canonical.params[1].ty)],
          r.canonical.retType)
        check post.ok
        let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
          post.expr)
        check rend.ok
        check rustTemplateInFamily(rend.leanSource)
        check rend.leanSource.contains("def " & ordFn & " : Int \u2192 Int \u2192 Int :=")

    test "ordering with a mutated non-bool destination fails closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "lt_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("BinaryOp"):
                let op1 = rv["BinaryOp"][1]
                if op1.hasKey("Move"):
                  let srcTy = op1["Move"]["ty"].copy()
                  k["Assign"].elems[0]["ty"] = srcTy
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::lt_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("f64 ordering admits two f64 operands")
      check r.reason.contains("destination type is not bool")

    test "ordering with a mutated non-f64 operand type fails closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "lt_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("BinaryOp"):
                let op1 = rv["BinaryOp"][1]
                if op1.hasKey("Move"):
                  let dstTy = k["Assign"][0]["ty"].copy()
                  op1["Move"]["ty"] = dstTy
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::lt_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("f64 ordering admits two f64 operands")
      check r.reason.contains("operand type is not f64")

    test "an unmeasured BinaryOp form stays fail-closed with the historical reason":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "lt_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("BinaryOp"):
                rv["BinaryOp"].elems[0] = %*"Mul"
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::lt_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason ==
        "BinaryOp form 'Mul' outside the closed v1 grammar (AddChecked and Eq only)"

    test "is_normal_f / is_subnormal_f: the Call lowers to the exponent rvalues":
      for (expFn, expLag) in [("is_normal_f", 0), ("is_subnormal_f", 1)]:
        checkpoint(expFn)
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & expFn)
        check r.ok
        if not r.ok:
          echo "    producer reason: ", r.reason
        else:
          check r.error == rceNone
          check validateRustCanonical(r.canonical) == rceNone
          check r.canonical.params.len == 1
          check r.canonical.retType.kind == rtyBool
          if r.canonical.params.len == 1:
            check r.canonical.params[0].ty.kind == rtyFloat
          var sawExp = false
          for s in r.canonical.body:
            if s.kind == rskAssign and
                ((expLag == 0 and s.rvalue.kind == rrvIsNormal) or
                 (expLag == 1 and s.rvalue.kind == rrvIsSubnormal)):
              sawExp = true
          check sawExp
          let w = serializeCanonicalWire(r.canonical)
          check w.ok
          let dec = deserializeCanonicalWire(w.bytes)
          check dec.ok

    test "is_normal_f / is_subnormal_f INV-4 differential: eaAgree":
      if not (lakePresent and leanProjectBuilt):
        skip()
      for expFn in ["is_normal_f", "is_subnormal_f"]:
        checkpoint(expFn)
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & expFn)
        check r.ok
        let verdict = runRustExtractionAgreement(r.canonical,
          projectRoot = RepoRoot)
        check verdict.verdict == eaAgree
        check verdict.nimDigest.len == 64
        check verdict.nimDigest == verdict.leanDigest

    test "is_normal_f / is_subnormal_f obligations render in the family":
      for expFn in ["is_normal_f", "is_subnormal_f"]:
        checkpoint(expFn)
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & expFn)
        check r.ok
        let predName = if expFn == "is_normal_f": "is_normal" else: "is_subnormal"
        let post = parseClosedSpecPost("result == " & predName & "(x)",
          @[(name: "x", ty: r.canonical.params[0].ty)],
          r.canonical.retType)
        check post.ok
        let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
          post.expr)
        check rend.ok
        check rustTemplateInFamily(rend.leanSource)
        check rend.leanSource.contains("def " & expFn & " : Int \u2192 Int :=")

    test "abs_f: the intrinsic Call lowers to rrvF64Abs":
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 1
        check r.canonical.retType.kind == rtyFloat
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawAbs = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64Abs:
            sawAbs = true
            check s.rvalue.absOperand.kind in {ropCopy, ropMove}
        check sawAbs
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        check dec.canonical.retType.kind == rtyFloat

    test "abs_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      if not (lakePresent and leanProjectBuilt):
        skip()
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_f")
      check r.ok
      let verdict = runRustExtractionAgreement(r.canonical,
        projectRoot = RepoRoot)
      check verdict.verdict == eaAgree
      check verdict.nimDigest.len == 64
      check verdict.nimDigest == verdict.leanDigest

    test "abs_f obligation renders in the closed template family":
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_f")
      check r.ok
      let post = parseClosedSpecPost("is_sign_positive(result)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      check rustTemplateInFamily(rend.leanSource)
      check rend.leanSource.contains("def abs_f : Int \u2192 Int :=")

    test "to_bits_f: the intrinsic Call lowers to rrvF64ToBits (u64 result)":
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::to_bits_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 1
        check r.canonical.retType.kind == rtyInt
        check r.canonical.retType.widthBits == 64
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawToBits = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64ToBits:
            sawToBits = true
            check s.rvalue.toBitsOperand.kind in {ropCopy, ropMove}
        check sawToBits
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        check dec.canonical.retType.kind == rtyInt and
          dec.canonical.retType.widthBits == 64

    test "from_bits_f: the intrinsic Call lowers to rrvF64FromBits (f64 result)":
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::from_bits_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 1
        check r.canonical.retType.kind == rtyFloat
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyInt
          check r.canonical.params[0].ty.widthBits == 64
        var sawFromBits = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64FromBits:
            sawFromBits = true
            check s.rvalue.fromBitsOperand.kind in {ropCopy, ropMove}
        check sawFromBits
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        check dec.canonical.retType.kind == rtyFloat

    test "to_bits_f / from_bits_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      if not (lakePresent and leanProjectBuilt):
        skip()
      for convFn in ["to_bits_f", "from_bits_f"]:
        checkpoint(convFn)
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & convFn)
        check r.ok
        let verdict = runRustExtractionAgreement(r.canonical,
          projectRoot = RepoRoot)
        check verdict.verdict == eaAgree
        check verdict.nimDigest.len == 64
        check verdict.nimDigest == verdict.leanDigest

    test "to_bits_f / from_bits_f obligations render in the closed template family":
      let rt = llbcFunctionToCanonical(f.root, "axiom_f64_probe::to_bits_f")
      check rt.ok
      let postT = parseClosedSpecPost("result >= 0",
        @[(name: "x", ty: rt.canonical.params[0].ty)], rt.canonical.retType)
      check postT.ok
      let rendT = renderRustObligationLean(rt.canonical, "0".repeat(64),
        postT.expr)
      check rendT.ok
      check rustTemplateInFamily(rendT.leanSource)
      check rendT.leanSource.contains("def to_bits_f : Int \u2192 Int :="
      )
      let rf = llbcFunctionToCanonical(f.root, "axiom_f64_probe::from_bits_f")
      check rf.ok
      let postF = parseClosedSpecPost(
        "is_sign_positive(result) || is_sign_negative(result)",
        @[(name: "x", ty: rf.canonical.params[0].ty)], rf.canonical.retType)
      check postF.ok
      let rendF = renderRustObligationLean(rf.canonical, "0".repeat(64),
        postF.expr)
      check rendF.ok
      check rustTemplateInFamily(rendF.leanSource)
      check rendF.leanSource.contains("def from_bits_f : Int \u2192 Int :=")

    test "id_f: the f64-returning identity lowers to rrvUse and validates":
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::id_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 1
        check r.canonical.retType.kind == rtyFloat
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawUse = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvUse:
            sawUse = true
            check s.rvalue.operand.kind in {ropCopy, ropMove}
            check s.rvalue.operand.place == "x"
        check sawUse
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        check dec.canonical.retType.kind == rtyFloat

    test "id_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      if not (lakePresent and leanProjectBuilt):
        skip()
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::id_f")
      check r.ok
      let verdict = runRustExtractionAgreement(r.canonical,
        projectRoot = RepoRoot)
      check verdict.verdict == eaAgree
      check verdict.nimDigest.len == 64
      check verdict.nimDigest == verdict.leanDigest

    test "id_f renders the NaN-honest reflexivity postcondition in the family":
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::id_f")
      check r.ok
      let post = parseClosedSpecPost("is_nan(result) || result == x",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      check rustTemplateInFamily(rend.leanSource)
      check rend.leanSource.contains("def id_f : Int \u2192 Int :=")
      check rend.leanSource.contains(
        "\u2200 (x : Int), ((0 \u2264 x) \u2227 (x \u2264 18446744073709551615)) \u2192")
      check rend.leanSource.endsWith("  unfold id_f\n  omega\n")
      check rustPropositionFromSource(rend.leanSource) == rend.proposition

    test "a mutated callee name (copysign) stays fail-closed":
      # Fail-closed control for the Call admission: renaming the measured
      # opaque callee to an unmeasured intrinsic must return the historical
      # pre-v1.9 reason text byte-for-byte.
      var g = parseLlbcFile(FixturePath)
      check g.ok
      var fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[3].hasKey("Ident") and
            nm[3]["Ident"][0].getStr() == "is_nan":
          fds[i]["item_meta"]["name"] = %*[
            {"Ident": ["core", 0]},
            {"Ident": ["f64", 0]},
            nm[2].copy(),
            {"Ident": ["copysign", 0]}]
          mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::is_nan_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason ==
        "statement kind 'Call' outside the closed v1 grammar " &
        "(never silently dropped)"

    test "is_finite_then_id: the collapsed is_finite Call is admitted (v1.49)":
      # The measured `if x.is_finite() { x } else { 0.0 }` body: v1.49 admits
      # the opaque is_finite Call inside the collapse path (evalCollapseCall
      # binds the fresh bool destination to rexIsFinite -> rrvExpr ite).
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_finite_then_id")
      check r.ok
      check r.error == rceNone
      if r.ok:
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irIf

    test "is_finite_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      if not (lakePresent and leanProjectBuilt):
        skip()
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_finite_f")
      check r.ok
      let verdict = runRustExtractionAgreement(r.canonical,
        projectRoot = RepoRoot)
      check verdict.verdict == eaAgree
      check verdict.nimDigest.len == 64
      check verdict.nimDigest == verdict.leanDigest

    test "is_finite_f obligation renders and the differential agrees":
      if not (lakePresent and leanProjectBuilt):
        skip()
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_finite_f")
      check r.ok
      let post = parseClosedSpecPost("result == is_finite(x)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      check rustTemplateInFamily(rend.leanSource)
      check rend.leanSource.contains("def is_finite_f : Int \u2192 Int :=")

# ---------------------------------------------------------------------------
# Suite 6: the produced Lean artifact is kernel-checked (real Lean, gated)
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.9 - real Lean kernel check of the rendered artifact":

    test "the rendered is_finite_f obligation is accepted by the Lean kernel":
      # The honest spec for `is_finite_f(x)`: result == is_finite(x). The
      # body lowers to ite(is_finite(x), 1, 0) and the spec's RHS lowers to
      # the SAME ite, so after `unfold` the goal is reflexivity - omega
      # closes it. This is the lane-wiring proof, not a semantic claim
      # about specific bit patterns (those are covered by the SMT suite).
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_finite_f")
      check r.ok
      let post = parseClosedSpecPost("result == is_finite(x)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: the false spec 'result == true' is NOT proved":
      # `result == true` is false for +inf/-inf/NaN inputs; the Lean kernel
      # (omega) must REFUSE it - the lane never vacuously accepts.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_finite_f")
      check r.ok
      let post = parseClosedSpecPost("result == true",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

    test "the rendered is_nan_f obligation is accepted by the Lean kernel":
      # The honest spec for `is_nan_f(x)`: result == is_nan(x). The body
      # lowers to ite(is_nan(x), 1, 0) and the spec's RHS lowers to the SAME
      # ite, so after `unfold` the goal is reflexivity - omega closes it.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_nan_f")
      check r.ok
      let post = parseClosedSpecPost("result == is_nan(x)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: the false NaN spec 'result == false' is NOT proved":
      # `result == false` is false for every NaN pattern (is_nan(x) = true),
      # so this semantic negative control must be REFUSED by the kernel.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_nan_f")
      check r.ok
      let post = parseClosedSpecPost("result == false",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

    test "the rendered is_infinite_f obligation is accepted by the Lean kernel":
      # The honest spec for `is_infinite_f(x)`: result == is_infinite(x). The
      # body lowers to ite(is_infinite(x), 1, 0) and the spec's RHS lowers to
      # the SAME ite, so after `unfold` the goal is reflexivity - omega
      # closes it.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_infinite_f")
      check r.ok
      let post = parseClosedSpecPost("result == is_infinite(x)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: the false infinity spec 'result == false' is NOT proved":
      # `result == false` is false for +infinity and -infinity
      # (is_infinite(x) = true), so this semantic negative control must be
      # REFUSED by the kernel.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_infinite_f")
      check r.ok
      let post = parseClosedSpecPost("result == false",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

# ---------------------------------------------------------------------------
# Suite 6b: v1.12 - real Lean kernel check of the rendered eq_f artifact
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.12 - real Lean kernel check of the rendered eq_f artifact":

    test "the rendered eq_f obligation is accepted by the Lean kernel":
      # The honest spec for `eq_f(x, y)`: result == (x == y). The body lowers
      # to ite(eqIEEE(x, y), 1, 0) and the spec's RHS lowers to the SAME
      # predicate, so after `unfold` the goal is reflexivity - omega closes it.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::eq_f")
      check r.ok
      let post = parseClosedSpecPost("result == (x == y)",
        @[(name: "x", ty: r.canonical.params[0].ty),
          (name: "y", ty: r.canonical.params[1].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: the false equality spec 'result == true' is NOT proved":
      # `result == true` is false for pairs such as (1.0, 2.0) or a NaN, so
      # this semantic negative control must be REFUSED by the kernel.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::eq_f")
      check r.ok
      let post = parseClosedSpecPost("result == true",
        @[(name: "x", ty: r.canonical.params[0].ty),
          (name: "y", ty: r.canonical.params[1].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

# ---------------------------------------------------------------------------
# Suite 6c: v1.13 - real Lean kernel check of the rendered is_sign_negative_f
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.13 - real Lean kernel check of the rendered is_sign_negative_f artifact":

    test "the rendered is_sign_negative_f obligation is accepted by the Lean kernel":
      # The honest spec for `is_sign_negative_f(x)`: result ==
      # is_sign_negative(x). The body lowers to ite(is_sign_negative(x), 1, 0)
      # and the spec's RHS lowers to the SAME ite, so after `unfold` the goal
      # is reflexivity - omega closes it.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_sign_negative_f")
      check r.ok
      let post = parseClosedSpecPost("result == is_sign_negative(x)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: the false sign spec 'result == false' is NOT proved":
      # `result == false` is false for -0.0, negative finite values,
      # -infinity and negative NaN payloads (is_sign_negative(x) = true), so
      # this semantic negative control must be REFUSED by the kernel.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_sign_negative_f")
      check r.ok
      let post = parseClosedSpecPost("result == false",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

# ---------------------------------------------------------------------------
# Suite 6d: v1.14 - real Lean kernel check of the rendered id_f artifact
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.14 - real Lean kernel check of the rendered id_f artifact":

    test "the rendered id_f obligation is accepted by the Lean kernel":
      # The honest postcondition for the f64-returning identity
      # `id_f(x) -> x`: `is_nan(result) || result == x`. For a NaN input the
      # is_nan disjunct is true; for every non-NaN input IEEE-754 equality is
      # reflexive. The body lowers to the token `x`; after `unfold id_f` the
      # goal is a Presburger formula over the token domain and omega closes
      # it.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::id_f")
      check r.ok
      let post = parseClosedSpecPost("is_nan(result) || result == x",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: 'result == x' is NOT proved (NaN counterexample)":
      # IEEE-754 equality is NOT reflexive on NaN: `result == x` fails when
      # x is a NaN pattern, so the kernel must REFUSE this spec. The omega
      # counterexample lies in the NaN pattern range.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::id_f")
      check r.ok
      let post = parseClosedSpecPost("result == x",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

    test "negative control: '!is_nan(result)' is NOT proved (NaN is not finite-only)":
      # The identity preserves a NaN input, so claiming the result is never
      # NaN is false for every NaN x; the kernel must REFUSE it.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::id_f")
      check r.ok
      let post = parseClosedSpecPost("!is_nan(result)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

# ---------------------------------------------------------------------------
# Suite 6e: v1.15 - real Lean kernel check with f64 ordering specs on id_f
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.15 - real Lean kernel check with f64 ordering specs":

    test "the ordering-irreflexivity spec '!(result < x)' is accepted":
      # For the identity subject result IS x, and strict IEEE-754 ordering
      # is irreflexive for every token including NaN (NaN < NaN is false).
      # The kernel accepts the rendered closed-template obligation.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::id_f")
      check r.ok
      let post = parseClosedSpecPost("!(result < x)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      check rustTemplateInFamily(rend.leanSource)
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: 'result <= x' is NOT proved (NaN counterexample)":
      # For x a NaN pattern, IEEE-754 <= is false even when both sides are
      # the same NaN token; the kernel must REFUSE the ordering spec.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::id_f")
      check r.ok
      let post = parseClosedSpecPost("result <= x",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

    test "negative control: 'result < x' is NOT proved":
      # Strict IEEE-754 ordering is false on equal tokens for every input,
      # so the kernel must REFUSE the direct ordering spec.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::id_f")
      check r.ok
      let post = parseClosedSpecPost("result < x",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

# ---------------------------------------------------------------------------
# Suite 6f: v1.16 - real Lean kernel check of the rendered is_sign_positive_f
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.16 - real Lean kernel check of the rendered is_sign_positive_f artifact":

    test "the rendered is_sign_positive_f obligation is accepted by the Lean kernel":
      # The honest spec for `is_sign_positive_f(x)`: result ==
      # is_sign_positive(x). The body lowers to
      # ite(is_sign_positive(x), 1, 0) and the spec's RHS lowers to the SAME
      # ite, so after `unfold` the goal is reflexivity - omega closes it.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_sign_positive_f")
      check r.ok
      let post = parseClosedSpecPost("result == is_sign_positive(x)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: the false sign spec 'result == false' is NOT proved":
      # `result == false` is false for +0.0, positive finite values,
      # +infinity and positive NaN payloads (is_sign_positive(x) = true), so
      # this semantic negative control must be REFUSED by the kernel.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_sign_positive_f")
      check r.ok
      let post = parseClosedSpecPost("result == false",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

# ---------------------------------------------------------------------------
# Suite 6g: v1.17 - real Lean kernel check of the rendered ordering artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.17 - real Lean kernel check of the rendered f64 ordering artifacts":

    test "the rendered lt_f/le_f/gt_f/ge_f obligations are accepted by the Lean kernel":
      let f = parseLlbcFile(FixturePath)
      for (ordFn, ordSym) in [("lt_f", "<"), ("le_f", "<="),
                              ("gt_f", ">"), ("ge_f", ">=")]:
        checkpoint("function " & ordFn)
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::" & ordFn)
        check r.ok
        let post = parseClosedSpecPost("result == (x " & ordSym & " y)",
          @[(name: "x", ty: r.canonical.params[0].ty),
            (name: "y", ty: r.canonical.params[1].ty)],
          r.canonical.retType)
        check post.ok
        let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
          post.expr)
        check rend.ok
        let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
          timeoutMs = 180_000)
        check kernelResult.isOk

    test "negative control: lt_f with the <= spec is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::lt_f")
      check r.ok
      let post = parseClosedSpecPost("result == (x <= y)",
        @[(name: "x", ty: r.canonical.params[0].ty),
          (name: "y", ty: r.canonical.params[1].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

    test "negative control: le_f with the < spec is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::le_f")
      check r.ok
      let post = parseClosedSpecPost("result == (x < y)",
        @[(name: "x", ty: r.canonical.params[0].ty),
          (name: "y", ty: r.canonical.params[1].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

# ---------------------------------------------------------------------------
# Suite 6h: v1.18 - real Lean kernel check of the rendered exponent-class artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.18 - real Lean kernel check of the rendered is_normal_f / is_subnormal_f artifacts":

    test "the rendered is_normal_f / is_subnormal_f obligations are kernel-accepted":
      let f = parseLlbcFile(FixturePath)
      for expFn in ["is_normal_f", "is_subnormal_f"]:
        checkpoint(expFn)
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::" & expFn)
        check r.ok
        let predName = if expFn == "is_normal_f": "is_normal" else: "is_subnormal"
        let post = parseClosedSpecPost("result == " & predName & "(x)",
          @[(name: "x", ty: r.canonical.params[0].ty)],
          r.canonical.retType)
        check post.ok
        let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
          post.expr)
        check rend.ok
        let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
          timeoutMs = 180_000)
        check kernelResult.isOk

    test "negative control: is_normal_f with the is_finite spec is NOT proved":
      # is_normal is strictly stronger than is_finite (0.0, subnormals, inf
      # and NaN are finite but not normal), so the kernel must REFUSE it.
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_normal_f")
      check r.ok
      let post = parseClosedSpecPost("result == is_finite(x)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

    test "negative control: is_subnormal_f with the result == true spec is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_subnormal_f")
      check r.ok
      let post = parseClosedSpecPost("result == is_normal(x)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

# ---------------------------------------------------------------------------
# Suite 6i: v1.19 - real Lean kernel check of the rendered abs_f artifact
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.19 - real Lean kernel check of the rendered abs_f artifact":

    test "the sign-clear postcondition 'is_sign_positive(result)' is accepted":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_f")
      check r.ok
      let post = parseClosedSpecPost("is_sign_positive(result)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "the value-preserving disjunction 'is_nan(x) || result == x || is_sign_negative(x)' is accepted":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_f")
      check r.ok
      let post = parseClosedSpecPost(
        "is_nan(x) || result == x || is_sign_negative(x)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: 'is_sign_negative(result)' is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_f")
      check r.ok
      let post = parseClosedSpecPost("is_sign_negative(result)",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

    test "negative control: 'result == x' is NOT proved (negative inputs)":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_f")
      check r.ok
      let post = parseClosedSpecPost("result == x",
        @[(name: "x", ty: r.canonical.params[0].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

# ---------------------------------------------------------------------------
# Suite 6j: v1.20 - real Lean kernel check of the rendered to_bits_f / from_bits_f
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.20 - real Lean kernel check of the rendered to_bits_f / from_bits_f artifacts":

    test "the rendered to_bits_f obligation 'result >= 0' is kernel-accepted":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::to_bits_f")
      check r.ok
      let post = parseClosedSpecPost("result >= 0",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: to_bits_f with 'result == 0' is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::to_bits_f")
      check r.ok
      let post = parseClosedSpecPost("result == 0",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

    test "the rendered from_bits_f sign-trichotomy obligation is kernel-accepted":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::from_bits_f")
      check r.ok
      let post = parseClosedSpecPost(
        "is_sign_positive(result) || is_sign_negative(result)",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: from_bits_f with 'is_sign_positive(result)' alone is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::from_bits_f")
      check r.ok
      let post = parseClosedSpecPost("is_sign_positive(result)",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

# ---------------------------------------------------------------------------
# Suite 6k: v1.21 - real Lean kernel check of the rendered exact-literal artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.21 - real Lean kernel check of the rendered exact-literal artifacts":

    test "the rendered half_f obligation 'is_sign_positive(result)' is kernel-accepted":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::half_f")
      check r.ok
      let post = parseClosedSpecPost("is_sign_positive(result)",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: half_f with 'is_sign_negative(result)' is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::half_f")
      check r.ok
      let post = parseClosedSpecPost("is_sign_negative(result)",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

    test "the rendered neg_one_half_f obligation 'is_sign_negative(result)' is kernel-accepted":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::neg_one_half_f")
      check r.ok
      let post = parseClosedSpecPost("is_sign_negative(result)",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "the rendered neg_zero_f obligation 'is_sign_negative(result)' is kernel-accepted":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_zero_f")
      check r.ok
      let post = parseClosedSpecPost("is_sign_negative(result)",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: neg_zero_f with 'is_sign_positive(result)' is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_zero_f")
      check r.ok
      let post = parseClosedSpecPost("is_sign_positive(result)",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

    test "the rendered pick_half_f obligation 'is_finite(result)' is kernel-accepted":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::pick_half_f")
      check r.ok
      let post = parseClosedSpecPost("is_finite(result)",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "lt_half_f / eq_half_f enter the INV-4 differential against Lean":
      let f = parseLlbcFile(FixturePath)
      for name in ["lt_half_f", "eq_half_f"]:
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & name)
        check r.ok
        let verdict = runRustExtractionAgreement(r.canonical,
          projectRoot = RepoRoot)
        check verdict.verdict == eaAgree
        check verdict.nimDigest.len == 64
        check verdict.nimDigest == verdict.leanDigest

# ---------------------------------------------------------------------------
# Suite 2z: v1.22 - exact f64 decimal literals in the closed spec grammar
# ---------------------------------------------------------------------------

suite "issue #984 v1.22 - closed spec grammar exact f64 literals":

  let f = rustF64Type()
  let envF = @[(name: "x", ty: f), (name: "y", ty: f)]
  let bv = irTypeBitVec64()

  test "exact decimal literals parse to their bit pattern with sort f64":
    # A bare term parses to the width-64 bit pattern in the two-part literal
    # form with sort f64 (the f64 equality/ordering forms wrap it in the
    # IEEE-754 predicates, checked separately).
    let half = parseClosedSpecPost("0.5", envF, f)
    check half.ok and not half.isProp and half.sort.kind == rtyFloat
    check half.expr.kind == irLit
    check cast[uint64](half.expr.litVal) == 0x3FE0000000000000'u64
    let neg = parseClosedSpecPost("-1.5", envF, f)
    check neg.ok and neg.sort.kind == rtyFloat
    check neg.expr.kind == irLit
    check neg.expr.litU64 == 0xBFF8000000000000'u64
    let nz = parseClosedSpecPost("-0.0", envF, f)
    check nz.ok and nz.sort.kind == rtyFloat
    check nz.expr.kind == irLit
    check nz.expr.litU64 == 0x8000000000000000'u64
    let one = parseClosedSpecPost("1.0", envF, f)
    check one.ok and one.sort.kind == rtyFloat
    check one.expr.kind == irLit
    check cast[uint64](one.expr.litVal) == 0x3FF0000000000000'u64
    let r = parseClosedSpecPost("result == 0.5", envF, f)
    check r.ok
    check r.isProp
    check r.sort.kind == rtyBool

  test "the shared conversion rustF64LiteralBits rounds to nearest even":
    let b = rustF64LiteralBits("0.5")
    check b.ok and b.bits == 0x3FE0000000000000'u64
    let b2 = rustF64LiteralBits("1.0")
    check b2.ok and b2.bits == 0x3FF0000000000000'u64
    let b3 = rustF64LiteralBits("0.1")
    check b3.ok and b3.bits == 0x3FB999999999999A'u64
    let b4 = rustF64LiteralBits("1e308")
    check b4.ok and b4.bits == 0x7FE1CCF385EBC8A0'u64
    let b5 = rustF64LiteralBits("0.10000000000000001")
    check b5.ok and b5.bits == 0x3FB999999999999A'u64
    check rustF64LiteralBits("0.2").bits == 0x3FC999999999999A'u64
    check rustF64LiteralBits("0.3").bits == 0x3FD3333333333333'u64
    # ties to even: 2^53+1 -> 2^53, 2^53+3 -> 2^53+4
    check rustF64LiteralBits("9007199254740993").bits == 0x4340000000000000'u64
    check rustF64LiteralBits("9007199254740995").bits == 0x4340000000000002'u64
    # subnormal boundaries and signed zero
    check rustF64LiteralBits("4.9406564584124654E-324").bits == 1'u64
    check rustF64LiteralBits("2.2250738585072011e-308").bits ==
      0x000FFFFFFFFFFFFF'u64
    check rustF64LiteralBits("2.2250738585072014e-308").bits ==
      0x0010000000000000'u64
    check rustF64LiteralBits("2.4703282292062328e-324").bits == 1'u64
    check rustF64LiteralBits("-0.0").bits == 0x8000000000000000'u64
    # overflow and underflow-to-zero fail closed with named reasons
    let ov = rustF64LiteralBits("1e309")
    check not ov.ok
    check ov.reason.contains("rounds outside the finite binary64 range")
    let ov2 = rustF64LiteralBits("1.7976931348623159e308")
    check not ov2.ok
    check ov2.reason.contains("rounds outside the finite binary64 range")
    let un = rustF64LiteralBits("1e-400")
    check not un.ok
    check un.reason.contains("rounds to zero in binary64")
    let un2 = rustF64LiteralBits("2.4703282292062327e-324")
    check not un2.ok
    check un2.reason.contains("rounds to zero in binary64")

  test "literal composes with ordering, equality and the f64 predicates":
    let lt = parseClosedSpecPost("x < 0.5", envF, rustBoolType())
    check lt.ok and lt.isProp and lt.sort.kind == rtyBool
    check canonicalizePredicate(lt.expr) ==
      canonicalizePredicate(rustF64LtPredicate(irVar("x", bv),
        irLit(cast[int64](0x3FE0000000000000'u64))))
    let eq = parseClosedSpecPost("x == 0.5", envF, rustBoolType())
    check eq.ok and eq.isProp
    check canonicalizePredicate(eq.expr) ==
      canonicalizePredicate(rustF64EqPredicate(irVar("x", bv),
        irLit(cast[int64](0x3FE0000000000000'u64))))
    check parseClosedSpecPost("is_finite(0.5)", envF, rustBoolType()).ok
    check parseClosedSpecPost("result == 0.5 || result == 1.5", envF, f).ok

  test "rounded spec literals round to nearest even and bad texts fail closed":
    let ne = parseClosedSpecPost("result == 0.1", envF, f)
    check ne.ok
    check canonicalizePredicate(ne.expr) ==
      canonicalizePredicate(rustF64EqPredicate(irVar("result", bv),
        irLit(cast[int64](0x3FB999999999999A'u64))))
    let big = parseClosedSpecPost("result == 1e308", envF, f)
    check big.ok
    let under = parseClosedSpecPost("result == 1e-400", envF, f)
    check not under.ok
    check under.reason.contains("rounds to zero in binary64")
    let ov = parseClosedSpecPost("result == 1e309", envF, f)
    check not ov.ok
    check ov.reason.contains("rounds outside the finite binary64 range")
    check not parseClosedSpecPost("result == -1", envF, f).ok
    check not parseClosedSpecPost("result == .5", envF, f).ok
    check not parseClosedSpecPost("result == 0.5e", envF, f).ok
    check not parseClosedSpecPost("result == 0.5f", envF, f).ok
    check not parseClosedSpecPost("result == 0.5.5", envF, f).ok

  test "plain integer literals keep their old meaning (no float leak)":
    let r = parseClosedSpecPost("result == 5", envF, f)
    check not r.ok
    let envU = @[(name: "x", ty: rustU64Type())]
    let ri = parseClosedSpecPost("result == 5", envU, rustU64Type())
    check ri.ok
    check ri.expr.kind == irBinOp and ri.expr.binOp == boEq
    check ri.expr.binRhs.kind == irLit
    check ri.expr.binRhs.litVal == 5'i64
    check ri.expr.binRhs.litU64 == 0'u64
    check ri.sort.kind == rtyBool

  test "the committed sidecar specs are admitted by the v1.22 spec grammar":
    let specsPath = FixturePath.parentDir() / "axiom.specs.json"
    if fileExists(specsPath):
      let specs = parseJson(readFile(specsPath))["specs"]
      let f64 = @[(name: "x", ty: rustF64Type())]
      let f64x2 = @[(name: "x", ty: rustF64Type()),
                    (name: "y", ty: rustF64Type())]
      check parseClosedSpecPost(specs["axiom_f64_probe::half_f"]["post"].getStr(),
        f64, rustF64Type()).ok
      check parseClosedSpecPost(
        specs["axiom_f64_probe::neg_one_half_f"]["post"].getStr(),
        f64, rustF64Type()).ok
      check parseClosedSpecPost(
        specs["axiom_f64_probe::neg_zero_f"]["post"].getStr(),
        f64, rustF64Type()).ok
      check parseClosedSpecPost(
        specs["axiom_f64_probe::lt_half_f"]["post"].getStr(),
        f64, rustBoolType()).ok
      check parseClosedSpecPost(
        specs["axiom_f64_probe::eq_half_f"]["post"].getStr(),
        f64, rustBoolType()).ok
      check parseClosedSpecPost(
        specs["axiom_f64_probe::pick_half_f"]["post"].getStr(),
        f64, rustF64Type()).ok
      check parseClosedSpecPost(specs["axiom_f64_probe::eq_f"]["post"].getStr(),
        f64x2, rustBoolType()).ok

# ---------------------------------------------------------------------------
# Suite 6l: v1.22 - real Lean kernel check of the rendered spec-literal artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.22 - real Lean kernel check of the rendered spec-literal artifacts":

    test "the rendered half_f obligation 'result == 0.5' is kernel-accepted":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::half_f")
      check r.ok
      let post = parseClosedSpecPost("result == 0.5",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: half_f with 'result == 1.5' is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::half_f")
      check r.ok
      let post = parseClosedSpecPost("result == 1.5",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

    test "the rendered neg_one_half_f obligation 'result == -1.5' is kernel-accepted":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::neg_one_half_f")
      check r.ok
      let post = parseClosedSpecPost("result == -1.5",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: neg_one_half_f with 'result == -0.5' is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::neg_one_half_f")
      check r.ok
      let post = parseClosedSpecPost("result == -0.5",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

    test "the rendered neg_zero_f obligation 'result == -0.0' is kernel-accepted":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_zero_f")
      check r.ok
      let post = parseClosedSpecPost("result == -0.0",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: neg_zero_f with 'result == 1.5' is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_zero_f")
      check r.ok
      let post = parseClosedSpecPost("result == 1.5",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

    test "the rendered pick_half_f obligation 'result == 0.5 || result == 1.5' is kernel-accepted":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::pick_half_f")
      check r.ok
      let post = parseClosedSpecPost("result == 0.5 || result == 1.5",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check kernelResult.isOk

    test "negative control: pick_half_f with 'result == 0.5' alone is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::pick_half_f")
      check r.ok
      let post = parseClosedSpecPost("result == 0.5",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk

    test "the rendered lt_half_f / eq_half_f spec-literal obligations are kernel-accepted":
      let f = parseLlbcFile(FixturePath)
      let lt = llbcFunctionToCanonical(f.root, "axiom_f64_probe::lt_half_f")
      check lt.ok
      let ltPost = parseClosedSpecPost("result == (x < 0.5)",
        @[(name: "x", ty: lt.canonical.params[0].ty)], lt.canonical.retType)
      check ltPost.ok
      let ltRend = renderRustObligationLean(lt.canonical, "0".repeat(64),
        ltPost.expr)
      check ltRend.ok
      check canonicalLeanKernelCheck(ltRend.leanSource,
        timeoutMs = 180_000).isOk
      let eq = llbcFunctionToCanonical(f.root, "axiom_f64_probe::eq_half_f")
      check eq.ok
      let eqPost = parseClosedSpecPost("result == (x == 0.5)",
        @[(name: "x", ty: eq.canonical.params[0].ty)], eq.canonical.retType)
      check eqPost.ok
      let eqRend = renderRustObligationLean(eq.canonical, "0".repeat(64),
        eqPost.expr)
      check eqRend.ok
      check canonicalLeanKernelCheck(eqRend.leanSource,
        timeoutMs = 180_000).isOk

    test "negative control: lt_half_f with 'result == (x < 1.5)' is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::lt_half_f")
      check r.ok
      let post = parseClosedSpecPost("result == (x < 1.5)",
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      let kernelResult = canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000)
      check not kernelResult.isOk


# ---------------------------------------------------------------------------
# Suite 5c: v1.23 - measured copysign_f through producer and INV-4
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.23 - measured f64::copysign (fixture end-to-end)":

    test "copysign_f: the intrinsic Call lowers to rrvF64CopySign (f64 result)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 2
        check r.canonical.retType.kind == rtyFloat
        if r.canonical.params.len == 2:
          check r.canonical.params[0].ty.kind == rtyFloat
          check r.canonical.params[1].ty.kind == rtyFloat
        var sawCopySign = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64CopySign:
            sawCopySign = true
            check s.rvalue.copySignMagnitudeOperand.kind in {ropCopy, ropMove}
            check s.rvalue.copySignSignOperand.kind in {ropCopy, ropMove}
        check sawCopySign
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok

    test "copysign_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_f")
      check r.ok
      if r.ok:
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irLet
        check d.body.typ.kind == irtBitVec64
        if lakePresent and leanProjectBuilt:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the copysign_f spec":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::copysign_f")
        let post = parseClosedSpecPost(
          specs["axiom_f64_probe::copysign_f"]["post"].getStr(),
          @[(name: "x", ty: rustF64Type()), (name: "y", ty: rustF64Type())],
          rustF64Type())
        check post.ok

# ---------------------------------------------------------------------------
# Suite 4k: v1.23 - closed-template rendering for a copysign subject
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.23 - closed-template Lean obligation rendering (f64 copysign)":

    test "copysign_f renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_f")
      check r.ok
      if r.ok:
        let post = parseClosedSpecPost(
          "(is_sign_positive(y) && is_sign_positive(result)) || " &
          "(is_sign_negative(y) && is_sign_negative(result))",
          @[(name: "x", ty: r.canonical.params[0].ty),
            (name: "y", ty: r.canonical.params[1].ty)],
          r.canonical.retType)
        check post.ok
        let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
          post.expr)
        check rend.ok
        check rustTemplateInFamily(rend.leanSource)
        check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6m: v1.23 - real Lean kernel check of the rendered copysign artifact
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.23 - real Lean kernel check of the rendered copysign artifact":

    test "the rendered copysign_f sign-concordance obligation is kernel-accepted":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_f")
      check r.ok
      let post = parseClosedSpecPost(
        "(is_sign_positive(y) && is_sign_positive(result)) || " &
        "(is_sign_negative(y) && is_sign_negative(result))",
        @[(name: "x", ty: r.canonical.params[0].ty),
          (name: "y", ty: r.canonical.params[1].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      check canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000).isOk

    test "negative control: copysign_f with 'is_sign_positive(result) == is_sign_positive(y)' is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_f")
      check r.ok
      let post = parseClosedSpecPost(
        "is_sign_positive(result) == is_sign_positive(y)",
        @[(name: "x", ty: r.canonical.params[0].ty),
          (name: "y", ty: r.canonical.params[1].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      check not canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000).isOk

    test "negative control: copysign_f with sign-flip claim is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_f")
      check r.ok
      let post = parseClosedSpecPost(
        "(is_sign_negative(y) && is_sign_positive(result)) || " &
        "(is_sign_positive(y) && is_sign_negative(result))",
        @[(name: "x", ty: r.canonical.params[0].ty),
          (name: "y", ty: r.canonical.params[1].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      check not canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000).isOk

    test "negative control: copysign_f with 'is_sign_positive(result) == is_sign_positive(x)' is NOT proved":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_f")
      check r.ok
      let post = parseClosedSpecPost(
        "is_sign_positive(result) == is_sign_positive(x)",
        @[(name: "x", ty: r.canonical.params[0].ty),
          (name: "y", ty: r.canonical.params[1].ty)],
        r.canonical.retType)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        post.expr)
      check rend.ok
      check not canonicalLeanKernelCheck(rend.leanSource,
        timeoutMs = 180_000).isOk


# ---------------------------------------------------------------------------
# Suite 5d: v1.24 - named f64 associated constants through producer and INV-4
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.24 - measured named f64 constants (fixture end-to-end)":

    test "the seven named constants lower to their exact IEEE-754 bit patterns":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let cases = [
        ("inf_const_f", 0x7FF0000000000000'u64),
        ("neg_inf_const_f", 0xFFF0000000000000'u64),
        ("nan_const_f", 0x7FF8000000000000'u64),
        ("max_const_f", 0x7FEFFFFFFFFFFFFF'u64),
        ("min_const_f", 0xFFEFFFFFFFFFFFFF'u64),
        ("min_pos_const_f", 0x0010000000000000'u64),
        ("eps_const_f", 0x3CB0000000000000'u64)]
      for (fn, bits) in cases:
        checkpoint(fn)
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
        check r.ok
        if not r.ok:
          echo "    producer reason: ", r.reason
        else:
          check r.error == rceNone
          check validateRustCanonical(r.canonical) == rceNone
          check r.canonical.retType.kind == rtyFloat
          var sawConst = false
          for s in r.canonical.body:
            if s.kind == rskAssign and s.rvalue.kind == rrvUse and
                s.rvalue.operand.kind == ropConstant:
              sawConst = true
              check s.rvalue.operand.ty.kind == rtyFloat
              let got = if s.rvalue.operand.valueU64 != 0'u64:
                          s.rvalue.operand.valueU64
                        else:
                          cast[uint64](s.rvalue.operand.value)
              check got == bits
          check sawConst
          let d = rustCanonicalToIr(r.canonical)
          check d.ok
          check d.body.kind == irLit
          check d.body.typ.kind == irtBitVec64
          let w = serializeCanonicalWire(r.canonical)
          check w.ok
          let dec = deserializeCanonicalWire(w.bytes)
          check dec.ok

    test "eq_inf_const_f: the named constant is a BinaryOp Eq operand":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::eq_inf_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        var sawEq = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvBinaryOp and
              s.rvalue.form == rboEq:
            sawEq = true
            check s.rvalue.rhs.kind == ropConstant
            check s.rvalue.rhs.ty.kind == rtyFloat
            check cast[uint64](s.rvalue.rhs.value) == 0x7FF0000000000000'u64
        check sawEq
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok

    test "copysign_inf_const_f: the named constant is a BinaryOp/CopySign operand":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::copysign_inf_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        var sawCopySign = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64CopySign:
            sawCopySign = true
            check s.rvalue.copySignSignOperand.kind == ropConstant
            check s.rvalue.copySignSignOperand.ty.kind == rtyFloat
            check s.rvalue.copySignSignOperand.value ==
              cast[int64](0x7FF0000000000000'u64)
        check sawCopySign
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok

    test "INV-4 differential: the named-constant subjects agree byte-for-byte":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      if lakePresent and leanProjectBuilt:
        for fn in ["inf_const_f", "neg_inf_const_f", "nan_const_f",
                   "max_const_f", "min_const_f", "min_pos_const_f",
                   "eps_const_f", "eq_inf_const_f"]:
          checkpoint(fn)
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the eight v1.24 specs":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let f64 = @[(name: "x", ty: rustF64Type())]
        for fn in ["inf_const_f", "neg_inf_const_f", "nan_const_f",
                   "max_const_f", "min_const_f", "min_pos_const_f",
                   "eps_const_f"]:
          checkpoint(fn)
          check specs.hasKey("axiom_f64_probe::" & fn)
          check parseClosedSpecPost(
            specs["axiom_f64_probe::" & fn]["post"].getStr(),
            f64, rustF64Type()).ok
        check specs.hasKey("axiom_f64_probe::eq_inf_const_f")
        check parseClosedSpecPost(
          specs["axiom_f64_probe::eq_inf_const_f"]["post"].getStr(),
          f64, rustBoolType()).ok

# ---------------------------------------------------------------------------
# Suite 4l: v1.24 - closed-template rendering for named-constant subjects
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.24 - closed-template Lean obligation rendering (named constants)":

    test "the named-constant subjects render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for (fn, retTy) in [("inf_const_f", rustF64Type()),
                            ("neg_inf_const_f", rustF64Type()),
                            ("nan_const_f", rustF64Type()),
                            ("max_const_f", rustF64Type()),
                            ("min_const_f", rustF64Type()),
                            ("min_pos_const_f", rustF64Type()),
                            ("eps_const_f", rustF64Type()),
                            ("eq_inf_const_f", rustBoolType())]:
          checkpoint(fn)
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let post = parseClosedSpecPost(
              specs["axiom_f64_probe::" & fn]["post"].getStr(),
              @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
            check post.ok
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)

# ---------------------------------------------------------------------------
# Suite 6n: v1.24 - real Lean kernel check of the rendered named-constant artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.24 - real Lean kernel check of the rendered named-constant artifacts":

    proc kernelAccepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, fn & ": " & r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 180_000).isOk

    test "inf_const_f: is_infinite(result) && is_sign_positive(result) accepted":
      check kernelAccepts("inf_const_f",
        "is_infinite(result) && is_sign_positive(result)")

    test "neg_inf_const_f: is_infinite(result) && is_sign_negative(result) accepted":
      check kernelAccepts("neg_inf_const_f",
        "is_infinite(result) && is_sign_negative(result)")

    test "nan_const_f: is_nan(result) accepted":
      check kernelAccepts("nan_const_f", "is_nan(result)")

    test "max_const_f: is_finite(result) && is_normal(result) && is_sign_positive(result) accepted":
      check kernelAccepts("max_const_f",
        "is_finite(result) && is_normal(result) && is_sign_positive(result)")

    test "min_const_f: is_finite(result) && is_normal(result) && is_sign_negative(result) accepted":
      check kernelAccepts("min_const_f",
        "is_finite(result) && is_normal(result) && is_sign_negative(result)")

    test "min_pos_const_f: is_normal(result) && is_finite(result) && is_sign_positive(result) accepted":
      check kernelAccepts("min_pos_const_f",
        "is_normal(result) && is_finite(result) && is_sign_positive(result)")

    test "eps_const_f: is_normal(result) && is_sign_positive(result) accepted":
      check kernelAccepts("eps_const_f",
        "is_normal(result) && is_sign_positive(result)")

    test "eq_inf_const_f: result == (is_infinite(x) && is_sign_positive(x)) accepted":
      check kernelAccepts("eq_inf_const_f",
        "result == (is_infinite(x) && is_sign_positive(x))")

    test "negative control: inf_const_f is not finite (is_finite(result) refused)":
      check not kernelAccepts("inf_const_f", "is_finite(result)")

    test "negative control: inf_const_f is not NaN (is_nan(result) refused)":
      check not kernelAccepts("inf_const_f", "is_nan(result)")

    test "negative control: neg_inf_const_f is not sign-positive":
      check not kernelAccepts("neg_inf_const_f", "is_sign_positive(result)")

    test "negative control: nan_const_f does not equal itself":
      check not kernelAccepts("nan_const_f", "result == result")

    test "negative control: max_const_f is not infinite":
      check not kernelAccepts("max_const_f", "is_infinite(result)")

    test "negative control: min_pos_const_f is not zero":
      check not kernelAccepts("min_pos_const_f", "result == 0.0")

    test "negative control: eq_inf_const_f is NOT plain is_infinite(x)":
      check not kernelAccepts("eq_inf_const_f",
        "result == is_infinite(x)")

# ---------------------------------------------------------------------------
# Suite 3l: v1.24 - named-constant operand producer fail-closed controls
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.24 - named f64 constant operand fail-closed controls":

    proc mutateGlobal(fn: string; mutator: proc(t: JsonNode): bool): tuple[ok, mutated: bool, reason: string] =
      var g = parseLlbcFile(FixturePath)
      if not g.ok: return (false, false, "parse")
      let tr = g.root["translated"]
      var mutated = false
      for i in 0 ..< tr["fun_decls"].len:
        let nm = tr["fun_decls"][i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == fn:
          mutated = mutator(tr)
          break
      if not mutated: return (false, false, "not mutated")
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::" & fn)
      (r.ok, true, r.reason)

    test "a mutated unknown named constant name fails closed":
      let (ok, mut, reason) = mutateGlobal("inf_const_f", proc(t: JsonNode): bool =
        let g = t["global_decls"][0]
        let nm = g["item_meta"]["name"]
        let el = nm[3]["Ident"]
        el.elems[0] = %*"TAU"
        true)
      check mut
      check not ok
      check reason.contains("outside the closed v1.24 set")

    test "a mutated non-NamedConst global kind fails closed":
      let (ok, mut, reason) = mutateGlobal("inf_const_f", proc(t: JsonNode): bool =
        t["global_decls"][0]["global_kind"] = %*"Static"
        true)
      check mut
      check not ok
      check reason.contains("global_kind")

    test "a mutated nonzero-argument initializer fails closed":
      let (ok, mut, reason) = mutateGlobal("inf_const_f", proc(t: JsonNode): bool =
        let g = t["global_decls"][0]
        let v = g["value"]["Value"][1]
        v[0]["Call"].elems[1] = %*[{"Const": {"Value": [0, [{"Integer": {"Unsigned": ["U64", "1"]}}, {"Deduplicated": 0}]]}}]
        true)
      check mut
      check not ok
      check reason.contains("with arguments")

    test "a mutated non-empty initializer generics fails closed":
      let (ok, mut, reason) = mutateGlobal("inf_const_f", proc(t: JsonNode): bool =
        let g = t["global_decls"][0]
        let v = g["value"]["Value"][1]
        let gen = v[0]["Call"].elems[0]["generics"]
        gen.fields["types"] = %*[{"Deduplicated": 0}]
        true)
      check mut
      check not ok
      check reason.contains("generics")

    proc infStmts(t: JsonNode): JsonNode =
      for i in 0 ..< t["fun_decls"].len:
        let nm = t["fun_decls"][i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "inf_const_f":
          return t["fun_decls"][i]["body"]["Structured"]["body"]["statements"]
      nil

    test "an out-of-range Global id fails closed":
      let (ok, mut, reason) = mutateGlobal("inf_const_f", proc(t: JsonNode): bool =
        let st = infStmts(t)
        for j in 0 ..< st.len:
          let k = st[j]["kind"]
          if k.kind == JObject and k.hasKey("Assign"):
            let rv = k["Assign"][1]
            if rv.hasKey("Use") and rv["Use"][0].hasKey("Copy"):
              rv["Use"][0]["Copy"]["kind"]["Global"]["id"] = %*99
              return true
        false)
      check mut
      check not ok
      check reason.contains("not a translated.global_decls entry")

    test "a mutated non-f64 operand annotation fails closed":
      let (ok, mut, reason) = mutateGlobal("inf_const_f", proc(t: JsonNode): bool =
        let st = infStmts(t)
        for j in 0 ..< st.len:
          let k = st[j]["kind"]
          if k.kind == JObject and k.hasKey("Assign"):
            let rv = k["Assign"][1]
            if rv.hasKey("Use") and rv["Use"][0].hasKey("Copy"):
              rv["Use"][0]["Copy"]["ty"] = %*{"Value": [99999, {"Scalar": {"Integer": {"Unsigned": "U64"}}}]}
              return true
        false)
      check mut
      check not ok
      check reason.contains("not f64")

    test "a mutated Move of a Global fails closed":
      let (ok, mut, reason) = mutateGlobal("inf_const_f", proc(t: JsonNode): bool =
        let st = infStmts(t)
        for j in 0 ..< st.len:
          let k = st[j]["kind"]
          if k.kind == JObject and k.hasKey("Assign"):
            let rv = k["Assign"][1]
            if rv.hasKey("Use") and rv["Use"][0].hasKey("Copy"):
              let payload = rv["Use"][0]["Copy"]
              let useArr = rv["Use"]
              useArr.elems[0] = %*{"Move": payload}
              return true
        false)
      check mut
      check not ok
      check reason.contains("measured Copy only")


# ---------------------------------------------------------------------------
# Suite 5e: v1.25 - measured f64::signum through producer and INV-4
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.25 - measured f64::signum (fixture end-to-end)":

    test "signum_f: the intrinsic Call lowers to rrvF64Signum (f64 result)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::signum_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 1
        check r.canonical.retType.kind == rtyFloat
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawSignum = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64Signum:
            sawSignum = true
            check s.rvalue.signumOperand.kind in {ropCopy, ropMove}
        check sawSignum
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok

    test "signum_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::signum_f")
      check r.ok
      if r.ok:
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irLet
        check d.body.typ.kind == irtBitVec64
        if lakePresent and leanProjectBuilt:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the signum_f spec":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::signum_f")
        let post = parseClosedSpecPost(
          specs["axiom_f64_probe::signum_f"]["post"].getStr(),
          @[(name: "x", ty: rustF64Type())], rustF64Type())
        check post.ok

# ---------------------------------------------------------------------------
# Suite 4m: v1.25 - closed-template rendering for a signum subject
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.25 - closed-template Lean obligation rendering (f64 signum)":

    test "signum_f renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::signum_f")
      check r.ok
      if r.ok:
        let post = parseClosedSpecPost(
          "(is_nan(x) && is_nan(result)) || (result == 1.0 || result == -1.0)",
          @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
        check post.ok
        let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
          post.expr)
        check rend.ok
        check rustTemplateInFamily(rend.leanSource)
        check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6o: v1.25 - real Lean kernel check of the rendered signum artifact
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.25 - real Lean kernel check of the rendered signum artifact":

    proc signumAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::signum_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 180_000).isOk

    test "the rendered signum_f honest obligation is kernel-accepted":
      check signumAccepts(
        "(is_nan(x) && is_nan(result)) || (result == 1.0 || result == -1.0)")

    test "alternative honest form 'is_nan(x) || is_infinite(result) || is_normal(result)' accepted":
      check signumAccepts(
        "is_nan(x) || is_infinite(result) || is_normal(result)")

    test "alternative honest form 'is_nan(x) || (result == 1.0 || result == -1.0)' accepted":
      check signumAccepts("is_nan(x) || (result == 1.0 || result == -1.0)")

    test "negative control: signum_f is NOT always 1.0":
      check not signumAccepts("result == 1.0")

    test "negative control: signum_f is NOT always -1.0":
      check not signumAccepts("result == -1.0")

    test "negative control: signum_f on NaN is not +1.0 or -1.0":
      check not signumAccepts("result == 1.0 || result == -1.0")

    test "negative control: signum_f cannot be +2.0":
      check not signumAccepts(
        "(is_nan(x) && is_nan(result)) || (result == 1.0 || result == 2.0)")

    test "negative control: signum_f is NOT inf/normal-only (NaN excluded)":
      check not signumAccepts("is_infinite(result) || is_normal(result)")


# ---------------------------------------------------------------------------
# Suite 5f: v1.26 - measured float negation through producer and INV-4
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.26 - measured float negation (fixture end-to-end)":

    test "neg_float_f: the UnaryOp Neg(Wrap) lowers to rrvF64Neg (f64 result)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_float_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 1
        check r.canonical.retType.kind == rtyFloat
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawNeg = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64Neg:
            sawNeg = true
            check s.rvalue.negOperand.kind in {ropCopy, ropMove}
        check sawNeg
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok

    test "neg_float_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_float_f")
      check r.ok
      if r.ok:
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irLet
        check d.body.typ.kind == irtBitVec64
        if lakePresent and leanProjectBuilt:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the neg_float_f spec":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::neg_float_f")
        let post = parseClosedSpecPost(
          specs["axiom_f64_probe::neg_float_f"]["post"].getStr(),
          @[(name: "x", ty: rustF64Type())], rustF64Type())
        check post.ok

# ---------------------------------------------------------------------------
# Suite 4n: v1.26 - closed-template rendering for a negation subject
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.26 - closed-template Lean obligation rendering (f64 negation)":

    test "neg_float_f renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_float_f")
      check r.ok
      if r.ok:
        let post = parseClosedSpecPost(
          "(is_nan(x) && is_nan(result)) || ((is_sign_negative(result) && is_sign_positive(x)) || (is_sign_positive(result) && is_sign_negative(x)))",
          @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
        check post.ok
        let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
          post.expr)
        check rend.ok
        check rustTemplateInFamily(rend.leanSource)
        check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6p: v1.26 - real Lean kernel check of the rendered negation artifact
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.26 - real Lean kernel check of the rendered negation artifact":

    proc negAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_float_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 180_000).isOk

    test "the rendered neg_float_f honest obligation is kernel-accepted":
      check negAccepts(
        "(is_nan(x) && is_nan(result)) || ((is_sign_negative(result) && is_sign_positive(x)) || (is_sign_positive(result) && is_sign_negative(x)))")

    test "alternative honest form 'is_nan(x) || (is_sign_negative(result) || is_sign_positive(result))' accepted":
      check negAccepts(
        "is_nan(x) || (is_sign_negative(result) || is_sign_positive(result))")

    test "alternative honest form 'is_nan(x) || (is_infinite(result) || is_normal(result) || is_subnormal(result) || result == 0.0)' accepted":
      check negAccepts(
        "is_nan(x) || (is_infinite(result) || is_normal(result) || is_subnormal(result) || result == 0.0)")

    test "negative control: negation does not preserve the sign":
      check not negAccepts(
        "(is_nan(x) && is_nan(result)) || ((is_sign_positive(result) && is_sign_positive(x)) || (is_sign_negative(result) && is_sign_negative(x)))")

    test "negative control: negation does not have the correlated sign claim":
      check not negAccepts(
        "is_nan(x) || (is_sign_negative(result) == is_sign_positive(x))")

    test "negative control: the sign is not always negative":
      check not negAccepts("(is_nan(x) && is_nan(result)) || is_sign_negative(result)")

    test "negative control: the sign is not always positive":
      check not negAccepts("is_nan(x) || is_sign_positive(result)")

    test "negative control: negation is not NaN-blind":
      check not negAccepts("is_nan(x) || is_nan(result)")

    test "negative control: negation is not the identity":
      check not negAccepts(
        "(is_nan(x) && is_nan(result)) || (is_sign_negative(result) || is_sign_positive(result)) == (is_sign_negative(x) || is_sign_positive(x))")

    test "negative control: negation cannot return zero":
      check not negAccepts("result == 0.0")


# ---------------------------------------------------------------------------
# Suite 5g: v1.27 - measured f64::max / f64::min through producer and INV-4
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.27 - measured f64::max / f64::min (fixture end-to-end)":

    test "max_f: the intrinsic Call lowers to rrvF64Max (two f64 operands)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 2
        check r.canonical.retType.kind == rtyFloat
        if r.canonical.params.len == 2:
          check r.canonical.params[0].ty.kind == rtyFloat
          check r.canonical.params[1].ty.kind == rtyFloat
        var sawMax = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64Max:
            sawMax = true
            check s.rvalue.maxLhsOperand.kind in {ropCopy, ropMove}
            check s.rvalue.maxRhsOperand.kind in {ropCopy, ropMove}
        check sawMax
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok

    test "min_f: the intrinsic Call lowers to rrvF64Min (two f64 operands)":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::min_f")
      check r.ok
      if r.ok:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        var sawMin = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64Min:
            sawMin = true
            check s.rvalue.minLhsOperand.kind in {ropCopy, ropMove}
            check s.rvalue.minRhsOperand.kind in {ropCopy, ropMove}
        check sawMin
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        check deserializeCanonicalWire(w.bytes).ok

    test "max_f / min_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      let f = parseLlbcFile(FixturePath)
      for fn in ["axiom_f64_probe::max_f", "axiom_f64_probe::min_f"]:
        let r = llbcFunctionToCanonical(f.root, fn)
        check r.ok
        if r.ok:
          let d = rustCanonicalToIr(r.canonical)
          check d.ok
          check d.body.kind == irLet
          check d.body.typ.kind == irtBitVec64
          if lakePresent and leanProjectBuilt:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest.len == 64
            check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the max_f and min_f specs":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for fn in ["axiom_f64_probe::max_f", "axiom_f64_probe::min_f"]:
          check specs.hasKey(fn)
          let post = parseClosedSpecPost(specs[fn]["post"].getStr(),
            @[(name: "x", ty: rustF64Type()), (name: "y", ty: rustF64Type())],
            rustF64Type())
          check post.ok

# ---------------------------------------------------------------------------
# Suite 4o: v1.27 - closed-template rendering for max/min subjects
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.27 - closed-template Lean obligation rendering (f64 max/min)":

    test "max_f and min_f render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      for fn in ["axiom_f64_probe::max_f", "axiom_f64_probe::min_f"]:
        let r = llbcFunctionToCanonical(f.root, fn)
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            "is_nan(result) || result == x || result == y",
            @[(name: "x", ty: r.canonical.params[0].ty),
              (name: "y", ty: r.canonical.params[1].ty)],
            r.canonical.retType)
          check post.ok
          let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
            post.expr)
          check rend.ok
          check rustTemplateInFamily(rend.leanSource)
          check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6q: v1.27 - real Lean kernel check of the rendered max/min artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.27 - real Lean kernel check of the rendered max/min artifacts":

    proc minMaxAccepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, fn)
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty),
          (name: "y", ty: r.canonical.params[1].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "the rendered max_f honest obligation is kernel-accepted":
      check minMaxAccepts("axiom_f64_probe::max_f",
        "is_nan(result) || result == x || result == y")

    test "the rendered min_f honest obligation is kernel-accepted":
      check minMaxAccepts("axiom_f64_probe::min_f",
        "is_nan(result) || result == x || result == y")

    test "alternative max_f form (NaN-guarded operands) accepted":
      check minMaxAccepts("axiom_f64_probe::max_f",
        "is_nan(x) || is_nan(y) || result == x || result == y")

    test "alternative max_f form (x <= result && y <= result) accepted":
      check minMaxAccepts("axiom_f64_probe::max_f",
        "is_nan(x) || is_nan(y) || ((x <= result) && (y <= result))")

    test "alternative min_f form (result <= x && result <= y) accepted":
      check minMaxAccepts("axiom_f64_probe::min_f",
        "is_nan(x) || is_nan(y) || ((result <= x) && (result <= y))")

    test "alternative max_f value-class form accepted":
      check minMaxAccepts("axiom_f64_probe::max_f",
        "is_nan(result) || is_infinite(result) || is_normal(result) || is_subnormal(result) || result == 0.0")

    test "negative control: max_f is not always an operand without the NaN guard":
      check not minMaxAccepts("axiom_f64_probe::max_f",
        "result == x || result == y")

    test "negative control: max_f is not bounded by the min direction":
      check not minMaxAccepts("axiom_f64_probe::max_f",
        "is_nan(x) || is_nan(y) || ((result <= x) && (result <= y))")

    test "negative control: min_f is not bounded by the max direction":
      check not minMaxAccepts("axiom_f64_probe::min_f",
        "is_nan(x) || is_nan(y) || ((x <= result) && (y <= result))")

    test "negative control: max_f is not always the second operand on NaN":
      check not minMaxAccepts("axiom_f64_probe::max_f",
        "is_nan(x) || result == y")

    test "negative control: max_f is not always the first operand on NaN":
      check not minMaxAccepts("axiom_f64_probe::max_f",
        "is_nan(y) || result == x")

    test "negative control: max_f is not always x":
      check not minMaxAccepts("axiom_f64_probe::max_f", "result == x")

    test "negative control: max_f is not always y":
      check not minMaxAccepts("axiom_f64_probe::max_f", "result == y")

    test "negative control: max_f is not NaN-only":
      check not minMaxAccepts("axiom_f64_probe::max_f",
        "is_nan(x) || is_nan(y) || is_nan(result)")

# ---------------------------------------------------------------------------
# Suite 6r: v1.27 - concrete IR evaluation against the measured runtime matrix
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.27 - concrete IR evaluation matches the measured max/min matrix":

    proc evalToken(e: IRExpr; a, b: uint64): Option[uint64] =
      var env = initTable[string, ConcreteValue]()
      env["x"] = ConcreteValue(kind: ckInt, i: cast[int64](a))
      env["y"] = ConcreteValue(kind: ckInt, i: cast[int64](b))
      let v = evalConcreteIr(e, env)
      if v.isNone or v.get.kind != ckInt: none(uint64)
      else: some(cast[uint64](v.get.i))

    proc isNanToken(t: uint64): bool =
      (t and 0x7FFFFFFFFFFFFFFF'u64) > 0x7FF0000000000000'u64

    proc ltToken(x, y: uint64): bool =
      if isNanToken(x) or isNanToken(y): return false
      if (x and 0x7FFFFFFFFFFFFFFF'u64) == 0'u64 and
          (y and 0x7FFFFFFFFFFFFFFF'u64) == 0'u64:
        return false
      let sx = (x shr 63) != 0'u64
      let sy = (y shr 63) != 0'u64
      if sx != sy: return sx
      if not sx: return x < y
      y < x

    proc modelMax(a, b: uint64): uint64 =
      if isNanToken(b): return a
      if isNanToken(a): return b
      if ltToken(b, a): return a
      b

    proc modelMin(a, b: uint64): uint64 =
      if isNanToken(b): return a
      if isNanToken(a): return b
      if ltToken(a, b): return a
      b

    test "max_f IR evaluation matches the 81-pair compiler-measured matrix":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_f")
      check r.ok
      if r.ok:
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          const cases = [
            0x0000000000000000'u64, 0x8000000000000000'u64,
            0x3FF0000000000000'u64, 0xBFF0000000000000'u64,
            0x7FF0000000000000'u64, 0xFFF0000000000000'u64,
            0x7FF8000000000001'u64, 0xFFF8000000000001'u64,
            0x7FF0000000000001'u64]
          var mismatches = 0
          for a in cases:
            for b in cases:
              let got = evalToken(d.body, a, b)
              if got.isNone or got.get != modelMax(a, b):
                inc mismatches
          check mismatches == 0

    test "min_f IR evaluation matches the 81-pair compiler-measured matrix":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::min_f")
      check r.ok
      if r.ok:
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          const cases = [
            0x0000000000000000'u64, 0x8000000000000000'u64,
            0x3FF0000000000000'u64, 0xBFF0000000000000'u64,
            0x7FF0000000000000'u64, 0xFFF0000000000000'u64,
            0x7FF8000000000001'u64, 0xFFF8000000000001'u64,
            0x7FF0000000000001'u64]
          var mismatches = 0
          for a in cases:
            for b in cases:
              let got = evalToken(d.body, a, b)
              if got.isNone or got.get != modelMin(a, b):
                inc mismatches
          check mismatches == 0


# ---------------------------------------------------------------------------
# Suite 5h: v1.28 - measured f64::next_up / f64::next_down through producer
# and INV-4
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.28 - measured f64::next_up / f64::next_down (fixture end-to-end)":

    test "next_up_f: the intrinsic Call lowers to rrvF64NextUp (f64 result)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::next_up_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 1
        check r.canonical.retType.kind == rtyFloat
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawNextUp = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64NextUp:
            sawNextUp = true
            check s.rvalue.nextUpOperand.kind in {ropCopy, ropMove}
        check sawNextUp
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok

    test "next_down_f: the intrinsic Call lowers to rrvF64NextDown (f64 result)":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::next_down_f")
      check r.ok
      if r.ok:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        var sawNextDown = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64NextDown:
            sawNextDown = true
            check s.rvalue.nextDownOperand.kind in {ropCopy, ropMove}
        check sawNextDown
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        check deserializeCanonicalWire(w.bytes).ok

    test "next_up_f / next_down_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      let f = parseLlbcFile(FixturePath)
      for fn in ["axiom_f64_probe::next_up_f", "axiom_f64_probe::next_down_f"]:
        let r = llbcFunctionToCanonical(f.root, fn)
        check r.ok
        if r.ok:
          let d = rustCanonicalToIr(r.canonical)
          check d.ok
          check d.body.kind == irLet
          check d.body.typ.kind == irtBitVec64
          if lakePresent and leanProjectBuilt:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest.len == 64
            check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the next_up_f and next_down_f specs":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for fn in ["axiom_f64_probe::next_up_f", "axiom_f64_probe::next_down_f"]:
          check specs.hasKey(fn)
          let post = parseClosedSpecPost(specs[fn]["post"].getStr(),
            @[(name: "x", ty: rustF64Type())], rustF64Type())
          check post.ok

# ---------------------------------------------------------------------------
# Suite 4p: v1.28 - closed-template rendering for next_up/next_down subjects
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.28 - closed-template Lean obligation rendering (f64 next_up/next_down)":

    test "next_up_f and next_down_f render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      for (fn, spec) in [
          ("axiom_f64_probe::next_up_f", "is_nan(x) || x <= result"),
          ("axiom_f64_probe::next_down_f", "is_nan(x) || result <= x")]:
        let r = llbcFunctionToCanonical(f.root, fn)
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(spec,
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
            post.expr)
          check rend.ok
          check rustTemplateInFamily(rend.leanSource)
          check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6s: v1.28 - real Lean kernel check of the rendered next_up/next_down
# artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.28 - real Lean kernel check of the rendered next_up/next_down artifacts":

    proc nextAccepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, fn)
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "the rendered next_up_f honest obligation is kernel-accepted":
      check nextAccepts("axiom_f64_probe::next_up_f",
        "is_nan(x) || x <= result")

    test "the rendered next_down_f honest obligation is kernel-accepted":
      check nextAccepts("axiom_f64_probe::next_down_f",
        "is_nan(x) || result <= x")

    test "alternative next_up form 'is_nan(x) || !(result < x)' accepted":
      check nextAccepts("axiom_f64_probe::next_up_f",
        "is_nan(x) || !(result < x)")

    test "alternative next_down form 'is_nan(x) || !(x < result)' accepted":
      check nextAccepts("axiom_f64_probe::next_down_f",
        "is_nan(x) || !(x < result)")

    test "alternative next_up form (value-class disjunction) accepted":
      check nextAccepts("axiom_f64_probe::next_up_f",
        "is_nan(x) || is_infinite(result) || is_normal(result) || is_subnormal(result) || result == 0.0")

    test "alternative next_down form (value-class disjunction) accepted":
      check nextAccepts("axiom_f64_probe::next_down_f",
        "is_nan(x) || is_infinite(result) || is_normal(result) || is_subnormal(result) || result == 0.0")

    test "negative control: next_up_f is not always <= x":
      check not nextAccepts("axiom_f64_probe::next_up_f",
        "is_nan(x) || result <= x")

    test "negative control: next_down_f is not always >= x":
      check not nextAccepts("axiom_f64_probe::next_down_f",
        "is_nan(x) || x <= result")

    test "negative control: next_up_f is not always the identity":
      check not nextAccepts("axiom_f64_probe::next_up_f", "result == x")

    test "negative control: next_up_f is not NaN-only":
      check not nextAccepts("axiom_f64_probe::next_up_f",
        "is_nan(x) || is_nan(result)")

    test "negative control: next_up_f does not keep NaN inputs NaN-free":
      check not nextAccepts("axiom_f64_probe::next_up_f", "is_nan(result)")

    test "negative control: next_down_f is not always the identity":
      check not nextAccepts("axiom_f64_probe::next_down_f", "result == x")

    test "negative control: next_up_f is not always 1.0":
      check not nextAccepts("axiom_f64_probe::next_up_f", "result == 1.0")

# ---------------------------------------------------------------------------
# Suite 6t: v1.28 - concrete IR evaluation against the measured runtime matrix
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.28 - concrete IR evaluation matches the measured next_up/next_down matrix":

    proc evalToken1(e: IRExpr; a: uint64): Option[uint64] =
      var env = initTable[string, ConcreteValue]()
      env["x"] = ConcreteValue(kind: ckInt, i: cast[int64](a))
      let v = evalConcreteIr(e, env)
      if v.isNone or v.get.kind != ckInt: none(uint64)
      else: some(cast[uint64](v.get.i))

    proc isNanToken(t: uint64): bool =
      (t and 0x7FFFFFFFFFFFFFFF'u64) > 0x7FF0000000000000'u64

    proc modelNextUp(t: uint64): uint64 =
      if isNanToken(t) or t == 0x7FF0000000000000'u64: return t
      let abs = t and 0x7FFFFFFFFFFFFFFF'u64
      if abs == 0'u64: return 1'u64
      if t == abs: return t + 1'u64
      t - 1'u64

    proc modelNextDown(t: uint64): uint64 =
      if isNanToken(t) or t == 0xFFF0000000000000'u64: return t
      let abs = t and 0x7FFFFFFFFFFFFFFF'u64
      if abs == 0'u64: return 0x8000000000000001'u64
      if t == abs: return t - 1'u64
      t + 1'u64

    const MatrixTokens = [
      0x0000000000000000'u64, 0x8000000000000000'u64,
      0x0000000000000001'u64, 0x8000000000000001'u64,
      0x000FFFFFFFFFFFFF'u64, 0x3FF0000000000000'u64,
      0xBFF0000000000000'u64, 0x7FEFFFFFFFFFFFFF'u64,
      0xFFEFFFFFFFFFFFFF'u64, 0x7FF0000000000000'u64,
      0xFFF0000000000000'u64, 0x7FF8000000000001'u64,
      0xFFF8000000000001'u64, 0x7FF0000000000001'u64]

    test "next_up_f IR evaluation matches the compiler-measured 14-token matrix":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::next_up_f")
      check r.ok
      if r.ok:
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          var mismatches = 0
          for a in MatrixTokens:
            let got = evalToken1(d.body, a)
            if got.isNone or got.get != modelNextUp(a):
              inc mismatches
          check mismatches == 0

    test "next_down_f IR evaluation matches the compiler-measured 14-token matrix":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::next_down_f")
      check r.ok
      if r.ok:
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          var mismatches = 0
          for a in MatrixTokens:
            let got = evalToken1(d.body, a)
            if got.isNone or got.get != modelNextDown(a):
              inc mismatches
          check mismatches == 0


# ---------------------------------------------------------------------------
# Suite 5i: v1.29 - core::f64::consts module constants through producer and
# INV-4
# ---------------------------------------------------------------------------

const ConstsV129 = [
  ("pi_const_f", 0x400921FB54442D18'u64),
  ("tau_const_f", 0x401921FB54442D18'u64),
  ("e_const_f", 0x4005BF0A8B145769'u64),
  ("sqrt2_const_f", 0x3FF6A09E667F3BCD'u64),
  ("frac_pi_2_const_f", 0x3FF921FB54442D18'u64),
  ("ln2_const_f", 0x3FE62E42FEFA39EF'u64),
  ("log2_e_const_f", 0x3FF71547652B82FE'u64),
  ("log10_2_const_f", 0x3FD34413509F79FF'u64)]

if fixturePresent:
  suite "issue #984 v1.29 - measured core::f64::consts constants (fixture end-to-end)":

    test "the eight consts-module constants lower to their exact IEEE-754 bit patterns":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      for (fn, bits) in ConstsV129:
        checkpoint(fn)
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
        check r.ok
        if not r.ok:
          echo "    producer reason: ", r.reason
        else:
          check r.error == rceNone
          check validateRustCanonical(r.canonical) == rceNone
          check r.canonical.retType.kind == rtyFloat
          check r.canonical.params.len == 1
          var sawConst = false
          for s in r.canonical.body:
            if s.kind == rskAssign and s.rvalue.kind == rrvUse and
                s.rvalue.operand.kind == ropConstant:
              sawConst = true
              check s.rvalue.operand.ty.kind == rtyFloat
              let got = if s.rvalue.operand.valueU64 != 0'u64:
                          s.rvalue.operand.valueU64
                        else:
                          cast[uint64](s.rvalue.operand.value)
              check got == bits
          check sawConst
          let d = rustCanonicalToIr(r.canonical)
          check d.ok
          check d.body.kind == irLit
          check d.body.typ.kind == irtBitVec64
          let w = serializeCanonicalWire(r.canonical)
          check w.ok
          check deserializeCanonicalWire(w.bytes).ok

    test "INV-4 differential: the consts-module subjects agree byte-for-byte":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      if lakePresent and leanProjectBuilt:
        for (fn, _) in ConstsV129:
          checkpoint(fn)
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the eight v1.29 specs":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let f64 = @[(name: "x", ty: rustF64Type())]
        for (fn, _) in ConstsV129:
          checkpoint(fn)
          check specs.hasKey("axiom_f64_probe::" & fn)
          check parseClosedSpecPost(
            specs["axiom_f64_probe::" & fn]["post"].getStr(),
            f64, rustF64Type()).ok

# ---------------------------------------------------------------------------
# Suite 4q: v1.29 - closed-template rendering for consts-module subjects
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.29 - closed-template Lean obligation rendering (consts constants)":

    test "the consts-module subjects render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      for (fn, _) in ConstsV129:
        checkpoint(fn)
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            "is_normal(result) && is_sign_positive(result)",
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
            post.expr)
          check rend.ok
          check rustTemplateInFamily(rend.leanSource)
          check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6u: v1.29 - real Lean kernel check of the rendered consts artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.29 - real Lean kernel check of the rendered consts artifacts":

    proc constsAccepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, fn & ": " & r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "the rendered consts honest obligation is kernel-accepted for all eight":
      for (fn, _) in ConstsV129:
        checkpoint(fn)
        check constsAccepts(fn,
          "is_normal(result) && is_sign_positive(result)")

    test "alternative consts form (finite + normal + positive) accepted":
      for (fn, _) in ConstsV129:
        checkpoint(fn)
        check constsAccepts(fn,
          "is_finite(result) && is_normal(result) && is_sign_positive(result)")

    test "negative control: consts constants are not negative":
      for (fn, _) in ConstsV129:
        checkpoint(fn)
        check not constsAccepts(fn, "is_sign_negative(result)")

    test "negative control: consts constants are not infinite":
      for (fn, _) in ConstsV129:
        checkpoint(fn)
        check not constsAccepts(fn, "is_infinite(result)")

    test "negative control: consts constants are not NaN":
      for (fn, _) in ConstsV129:
        checkpoint(fn)
        check not constsAccepts(fn, "is_nan(result)")

    test "negative control: consts constants are not subnormal":
      for (fn, _) in ConstsV129:
        checkpoint(fn)
        check not constsAccepts(fn, "is_subnormal(result)")

    test "negative control: consts constants are not zero":
      for (fn, _) in ConstsV129:
        checkpoint(fn)
        check not constsAccepts(fn, "result == 0.0")

    test "negative control: consts constants are not one":
      for (fn, _) in ConstsV129:
        checkpoint(fn)
        check not constsAccepts(fn, "result == 1.0")


# ---------------------------------------------------------------------------
# Suite 3q: canonical rrvF64Clamp + wire codec (v1.30)
# ---------------------------------------------------------------------------

suite "issue #984 v1.30 - canonical rrvF64Clamp + wire codec":

  proc mkClampCanonical(rv: RustRvalue; paramTy: RustType;
                        retTy: RustType): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "clamp_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: paramTy),
                RustParam(name: "lo", ty: paramTy),
                RustParam(name: "hi", ty: paramTy)],
      retType: retTy,
      body: @[
        RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
        RustStmt(kind: rskReturn)
      ])

  test "rrvF64Clamp round-trips through the wire (tag 0x3C, additive)":
    check rwF64Clamp == 0x3C'u8
    let rv = RustRvalue(kind: rrvF64Clamp,
      clampLhsOperand: RustOperand(kind: ropCopy, place: "x"),
      clampLoOperand: RustOperand(kind: ropMove, place: "lo"),
      clampHiOperand: RustOperand(kind: ropCopy, place: "hi"))
    let c = mkClampCanonical(rv, rustF64Type(), rustF64Type())
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvF64Clamp
    check dec.canonical.body[0].rvalue.clampLhsOperand.place == "x"
    check dec.canonical.body[0].rvalue.clampLoOperand.place == "lo"
    check dec.canonical.body[0].rvalue.clampHiOperand.place == "hi"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "the 0x3C tag byte is present and an unknown tag fails closed":
    let rv = RustRvalue(kind: rrvF64Clamp,
      clampLhsOperand: RustOperand(kind: ropCopy, place: "x"),
      clampLoOperand: RustOperand(kind: ropCopy, place: "lo"),
      clampHiOperand: RustOperand(kind: ropCopy, place: "hi"))
    let w = serializeCanonicalWire(
      mkClampCanonical(rv, rustF64Type(), rustF64Type()))
    check w.ok
    var buf = w.bytes
    var flipped = false
    for i in countdown(buf.len - 1, 0):
      if buf[i] == 0x3C'u8 and (i mod 8) == 0:
        buf[i] = 0x7F'u8
        flipped = true
        break
    check flipped
    let dec = deserializeCanonicalWire(buf)
    check not dec.ok
    check dec.error == rweUnsupportedKind

  test "rrvF64Clamp derivation yields the exact expression (Nim leg)":
    let x = irVar("x", irTypeBitVec64())
    let lo = irVar("lo", irTypeBitVec64())
    let hi = irVar("hi", irTypeBitVec64())
    let c = mkClampCanonical(RustRvalue(kind: rrvF64Clamp,
      clampLhsOperand: RustOperand(kind: ropCopy, place: "x"),
      clampLoOperand: RustOperand(kind: ropCopy, place: "lo"),
      clampHiOperand: RustOperand(kind: ropCopy, place: "hi")),
      rustF64Type(), rustF64Type())
    let d = rustCanonicalToIr(c)
    check d.ok
    check canonicalizePredicate(d.body) ==
      canonicalizePredicate(rustF64ClampExpr(x, lo, hi))
    check canonicalizePredicate(rustF64ClampExpr(x, lo, hi)) !=
      canonicalizePredicate(rustF64ClampExpr(lo, hi, x))

  test "clamp on a non-f64 operand is refused by the derivation":
    let rv = RustRvalue(kind: rrvF64Clamp,
      clampLhsOperand: RustOperand(kind: ropCopy, place: "x"),
      clampLoOperand: RustOperand(kind: ropCopy, place: "lo"),
      clampHiOperand: RustOperand(kind: ropCopy, place: "hi"))
    for pos in 0 .. 2:
      var c = mkClampCanonical(rv, rustF64Type(), rustF64Type())
      c.params[pos].ty = rustU64Type()
      let der = rustCanonicalToIr(c)
      check not der.ok
      check der.error.contains("on non-f64 operand")

  test "clamp exact f64 constant operands validate; non-f64 constants refused":
    for pos in [0, 1, 2]:
      var rv = RustRvalue(kind: rrvF64Clamp,
        clampLhsOperand: RustOperand(kind: ropCopy, place: "x"),
        clampLoOperand: RustOperand(kind: ropCopy, place: "lo"),
        clampHiOperand: RustOperand(kind: ropCopy, place: "hi"))
      let cst = RustOperand(kind: ropConstant, value: 0, ty: rustF64Type())
      case pos
      of 0: rv.clampLhsOperand = cst
      of 1: rv.clampLoOperand = cst
      else: rv.clampHiOperand = cst
      let c = mkClampCanonical(rv, rustF64Type(), rustF64Type())
      check validateRustCanonical(c) == rceNone
    for pos in [0, 1, 2]:
      var rv = RustRvalue(kind: rrvF64Clamp,
        clampLhsOperand: RustOperand(kind: ropCopy, place: "x"),
        clampLoOperand: RustOperand(kind: ropCopy, place: "lo"),
        clampHiOperand: RustOperand(kind: ropCopy, place: "hi"))
      let cst = RustOperand(kind: ropConstant, value: 0, ty: rustU64Type())
      case pos
      of 0: rv.clampLhsOperand = cst
      of 1: rv.clampLoOperand = cst
      else: rv.clampHiOperand = cst
      let c = mkClampCanonical(rv, rustF64Type(), rustF64Type())
      check validateRustCanonical(c) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 5j: v1.30 - measured f64::clamp through producer and INV-4
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.30 - measured f64::clamp (fixture end-to-end)":

    test "clamp_f: the intrinsic Call lowers to rrvF64Clamp (f64 result)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::clamp_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 3
        check r.canonical.retType.kind == rtyFloat
        if r.canonical.params.len == 3:
          for i in 0 .. 2:
            check r.canonical.params[i].ty.kind == rtyFloat
        var sawClamp = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64Clamp:
            sawClamp = true
            check s.rvalue.clampLhsOperand.kind in {ropCopy, ropMove}
            check s.rvalue.clampLoOperand.kind in {ropCopy, ropMove}
            check s.rvalue.clampHiOperand.kind in {ropCopy, ropMove}
        check sawClamp
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        check deserializeCanonicalWire(w.bytes).ok

    test "clamp_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::clamp_f")
      check r.ok
      if r.ok:
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irLet
        check d.body.typ.kind == irtBitVec64
        if lakePresent and leanProjectBuilt:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the clamp_f spec":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::clamp_f")
        let post = parseClosedSpecPost(
          specs["axiom_f64_probe::clamp_f"]["post"].getStr(),
          @[(name: "x", ty: rustF64Type()), (name: "lo", ty: rustF64Type()),
            (name: "hi", ty: rustF64Type())], rustF64Type())
        check post.ok

# ---------------------------------------------------------------------------
# Suite 4r: v1.30 - closed-template rendering for the clamp subject
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.30 - closed-template Lean obligation rendering (f64 clamp)":

    test "clamp_f renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::clamp_f")
      check r.ok
      if r.ok:
        let post = parseClosedSpecPost(
          "is_nan(x) || result == lo || result == hi || (!(result < lo) && !(hi < result))",
          @[(name: "x", ty: r.canonical.params[0].ty),
            (name: "lo", ty: r.canonical.params[1].ty),
            (name: "hi", ty: r.canonical.params[2].ty)],
          r.canonical.retType)
        check post.ok
        let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
          post.expr)
        check rend.ok
        check rustTemplateInFamily(rend.leanSource)
        check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6w: v1.30 - real Lean kernel check of the rendered clamp artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.30 - real Lean kernel check of the rendered clamp artifacts":

    proc clampAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::clamp_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty),
          (name: "lo", ty: r.canonical.params[1].ty),
          (name: "hi", ty: r.canonical.params[2].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "the rendered clamp_f honest obligation is kernel-accepted":
      check clampAccepts(
        "is_nan(x) || result == lo || result == hi || (!(result < lo) && !(hi < result))")

    test "alternative clamp form 'is_nan(x) || !(result < lo) || result == hi' accepted":
      check clampAccepts("is_nan(x) || !(result < lo) || result == hi")

    test "alternative clamp form 'is_nan(x) || result == lo || !(hi < result)' accepted":
      check clampAccepts("is_nan(x) || result == lo || !(hi < result)")

    test "alternative clamp form (bound disjunction) accepted":
      check clampAccepts("is_nan(x) || (!(result < lo) || !(hi < result))")

    test "alternative clamp form (value-class disjunction) accepted":
      check clampAccepts(
        "is_nan(x) || is_infinite(result) || is_normal(result) || is_subnormal(result) || result == 0.0")

    test "negative control: clamp_f is not always lo or hi":
      check not clampAccepts("result == lo || result == hi")

    test "negative control: clamp_f is not always x":
      check not clampAccepts("is_nan(x) || result == x")

    test "negative control: clamp_f is not NaN-only":
      check not clampAccepts("is_nan(x) || is_nan(result)")

    test "negative control: clamp_f is not always within [lo, hi] without a bound guard":
      check not clampAccepts("is_nan(x) || (lo <= result && result <= hi)")

    test "negative control: clamp_f is not always <= hi":
      check not clampAccepts("is_nan(x) || result <= hi")

    test "negative control: clamp_f is not always 1.0":
      check not clampAccepts("result == 1.0")

# ---------------------------------------------------------------------------
# Suite 6x: v1.30 - concrete IR evaluation against the measured runtime matrix
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.30 - concrete IR evaluation matches the measured clamp matrix":

    proc evalClamp(e: IRExpr; a, lo, hi: uint64): Option[uint64] =
      var env = initTable[string, ConcreteValue]()
      env["x"] = ConcreteValue(kind: ckInt, i: cast[int64](a))
      env["lo"] = ConcreteValue(kind: ckInt, i: cast[int64](lo))
      env["hi"] = ConcreteValue(kind: ckInt, i: cast[int64](hi))
      let v = evalConcreteIr(e, env)
      if v.isNone or v.get.kind != ckInt: none(uint64)
      else: some(cast[uint64](v.get.i))

    proc isNanToken(t: uint64): bool =
      (t and 0x7FFFFFFFFFFFFFFF'u64) > 0x7FF0000000000000'u64

    proc ltToken(x, y: uint64): bool =
      if isNanToken(x) or isNanToken(y): return false
      if (x and 0x7FFFFFFFFFFFFFFF'u64) == 0'u64 and
          (y and 0x7FFFFFFFFFFFFFFF'u64) == 0'u64:
        return false
      let sx = (x shr 63) != 0'u64
      let sy = (y shr 63) != 0'u64
      if sx != sy: return sx
      if not sx: return x < y
      y < x

    proc modelClamp(a, lo, hi: uint64): uint64 =
      if ltToken(a, lo): return lo
      if ltToken(hi, a): return hi
      a

    test "clamp_f IR evaluation matches the measured token matrix (lo=-1.0, hi=1.0)":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::clamp_f")
      check r.ok
      if r.ok:
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          let lo = 0xBFF0000000000000'u64
          let hi = 0x3FF0000000000000'u64
          let tok = [
            (0x0000000000000000'u64, 0x0000000000000000'u64),
            (0x8000000000000000'u64, 0x8000000000000000'u64),
            (0x3FF0000000000000'u64, 0x3FF0000000000000'u64),
            (0xBFF0000000000000'u64, 0xBFF0000000000000'u64),
            (0x7FF0000000000000'u64, 0x3FF0000000000000'u64),
            (0xFFF0000000000000'u64, 0xBFF0000000000000'u64),
            (0x7FF8000000000001'u64, 0x7FF8000000000001'u64)]
          var mismatches = 0
          for (a, expected) in tok:
            let got = evalClamp(d.body, a, lo, hi)
            if got.isNone or got.get != expected or
                got.get != modelClamp(a, lo, hi):
              inc mismatches
          check mismatches == 0
          # out-of-range values clamp to the bounds
          let gotLow = evalClamp(d.body, 0xC000000000000000'u64, lo, hi)
          let gotHigh = evalClamp(d.body, 0x4000000000000000'u64, lo, hi)
          check gotLow == some(lo)
          check gotHigh == some(hi)


# ---------------------------------------------------------------------------
# Suite 2v1_31: v1.31 - closed spec grammar f64 term-call forms
# ---------------------------------------------------------------------------

suite "issue #984 v1.31 - closed spec grammar f64 term calls":

  let envX = @[(name: "x", ty: rustF64Type())]
  let envXY = @[(name: "x", ty: rustF64Type()), (name: "y", ty: rustF64Type())]
  let envXLoHi = @[(name: "x", ty: rustF64Type()),
                   (name: "lo", ty: rustF64Type()),
                   (name: "hi", ty: rustF64Type())]
  let f64 = rustF64Type()

  test "the one-argument term calls parse with sort f64 and the exact tree":
    let x = irVar("x", irTypeBitVec64())
    for (text, expected) in [
        ("abs(x)", rustF64AbsExpr(x)),
        ("next_up(x)", rustF64NextUpExpr(x)),
        ("next_down(x)", rustF64NextDownExpr(x))]:
      let r = parseClosedSpecPost(text, envX, f64)
      check r.ok
      if r.ok:
        check r.sort.kind == rtyFloat
        check not r.isProp
        check canonicalizePredicate(r.expr) == canonicalizePredicate(expected)

  test "the two-argument term calls parse with sort f64 and the exact tree":
    let x = irVar("x", irTypeBitVec64())
    let y = irVar("y", irTypeBitVec64())
    for (text, expected) in [
        ("copysign(x, y)", rustF64CopySignExpr(x, y)),
        ("max(x, y)", rustF64MaxExpr(x, y)),
        ("min(x, y)", rustF64MinExpr(x, y))]:
      let r = parseClosedSpecPost(text, envXY, f64)
      check r.ok
      if r.ok:
        check r.sort.kind == rtyFloat
        check not r.isProp
        check canonicalizePredicate(r.expr) == canonicalizePredicate(expected)

  test "the three-argument term call clamp(x, lo, hi) parses with sort f64":
    let x = irVar("x", irTypeBitVec64())
    let lo = irVar("lo", irTypeBitVec64())
    let hi = irVar("hi", irTypeBitVec64())
    let r = parseClosedSpecPost("clamp(x, lo, hi)", envXLoHi, f64)
    check r.ok
    if r.ok:
      check r.sort.kind == rtyFloat
      check not r.isProp
      check canonicalizePredicate(r.expr) ==
        canonicalizePredicate(rustF64ClampExpr(x, lo, hi))

  test "term calls compose with equality, ordering and the predicates":
    check parseClosedSpecPost("result == abs(x)", envX, f64).ok
    check parseClosedSpecPost("abs(result) == abs(x)", envX, f64).ok
    check parseClosedSpecPost("is_nan(x) || result == abs(x)", envX, f64).ok
    check parseClosedSpecPost("is_nan(x) || x <= next_up(x)", envX, f64).ok
    check parseClosedSpecPost("is_nan(x) || next_down(x) <= x", envX, f64).ok
    check parseClosedSpecPost("is_nan(x) || is_nan(y) || result == max(x, y)",
      envXY, f64).ok
    check parseClosedSpecPost("is_nan(x) || is_nan(y) || result == min(x, y)",
      envXY, f64).ok
    check parseClosedSpecPost("is_nan(x) || result == copysign(x, y)",
      envXY, f64).ok
    check parseClosedSpecPost("is_nan(result) || result == clamp(x, lo, hi)",
      envXLoHi, f64).ok
    check parseClosedSpecPost("abs(x) <= abs(y)", envXY, f64).ok
    check parseClosedSpecPost("abs(abs(x)) == abs(x)", envX, f64).ok
    check parseClosedSpecPost("max(abs(x), abs(y)) == abs(max(x, y))",
      envXY, f64).ok
    check parseClosedSpecPost("!(abs(x) < 0.0)", envX, f64).ok
    check parseClosedSpecPost("is_sign_positive(abs(x))", envX, f64).ok

  test "term calls with wrong arity or non-f64 arguments fail closed":
    check not parseClosedSpecPost("abs()", envX, f64).ok
    check not parseClosedSpecPost("abs(x, y)", envXY, f64).ok
    check not parseClosedSpecPost("next_up(x, y)", envXY, f64).ok
    check not parseClosedSpecPost("copysign(x)", envX, f64).ok
    check not parseClosedSpecPost("max(x)", envX, f64).ok
    check not parseClosedSpecPost("max(x, y, x)", envXLoHi, f64).ok
    check not parseClosedSpecPost("clamp(x, lo)", envXLoHi, f64).ok
    check not parseClosedSpecPost("clamp(x, lo, hi, x)", envXLoHi, f64).ok
    check not parseClosedSpecPost("abs(1)", envX, f64).ok
    check not parseClosedSpecPost("abs(true)", envX, f64).ok
    check not parseClosedSpecPost("copysign(x, 1)", envXY, f64).ok
    check not parseClosedSpecPost("max(x, 1)", envXY, f64).ok
    check not parseClosedSpecPost("clamp(x, lo, 1)", envXLoHi, f64).ok
    check not parseClosedSpecPost("abs(x", envX, f64).ok
    check not parseClosedSpecPost("max(x y)", envXY, f64).ok
    check not parseClosedSpecPost("abs(x))", envX, f64).ok

  test "the term-call names remain unknown identifiers without a call":
    check not parseClosedSpecPost("abs", envX, f64).ok
    check not parseClosedSpecPost("result == max", envXY, f64).ok
    check not parseClosedSpecPost("clamp", envXLoHi, f64).ok

  test "an unknown call name still fails closed":
    check not parseClosedSpecPost("abs2(x)", envX, f64).ok
    check not parseClosedSpecPost("clone(x)", envX, f64).ok

  test "full postconditions built from term calls lower to the expected tree":
    let x = irVar("x", irTypeBitVec64())
    let r = parseClosedSpecPost("is_nan(x) || result == abs(x)", envX, f64)
    check r.ok
    if r.ok:
      check canonicalizePredicate(r.expr) == canonicalizePredicate(
        irBinOp(boOr, rustF64IsNanPredicate(x),
          rustF64EqPredicate(irVar("result", irTypeBitVec64()),
            rustF64AbsExpr(x))))

# ---------------------------------------------------------------------------
# Suite 4s: v1.31 - closed-template rendering with term-call spec posts
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.31 - closed-template Lean obligation rendering (spec term calls)":

    test "spec-term-call obligations render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      for (fn, post, envNames) in [
          ("axiom_f64_probe::abs_f", "is_nan(x) || result == abs(x)", @["x"]),
          ("axiom_f64_probe::copysign_f",
            "is_nan(x) || result == copysign(x, y)", @["x", "y"]),
          ("axiom_f64_probe::max_f",
            "is_nan(x) || is_nan(y) || result == max(x, y)", @["x", "y"]),
          ("axiom_f64_probe::min_f",
            "is_nan(x) || is_nan(y) || result == min(x, y)", @["x", "y"]),
          ("axiom_f64_probe::clamp_f",
            "is_nan(result) || result == clamp(x, lo, hi)", @["x", "lo", "hi"]),
          ("axiom_f64_probe::next_up_f", "is_nan(x) || result == next_up(x)",
            @["x"]),
          ("axiom_f64_probe::next_down_f",
            "is_nan(x) || result == next_down(x)", @["x"])]:
        checkpoint(fn)
        let r = llbcFunctionToCanonical(f.root, fn)
        check r.ok
        if r.ok:
          var env: seq[tuple[name: string, ty: RustType]] = @[]
          for i, nm in envNames:
            env.add((name: nm, ty: r.canonical.params[i].ty))
          let postE = parseClosedSpecPost(post, env, r.canonical.retType)
          check postE.ok
          if postE.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              postE.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6y: v1.31 - real Lean kernel check of the term-call spec artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.31 - real Lean kernel check of the spec term-call artifacts":

    proc termAccepts(fn, post: string; envNames: seq[string]): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, fn)
      doAssert r.ok, fn & ": " & r.reason
      var env: seq[tuple[name: string, ty: RustType]] = @[]
      for i, nm in envNames:
        env.add((name: nm, ty: r.canonical.params[i].ty))
      let postE = parseClosedSpecPost(post, env, r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "abs_f honest term-call obligation 'is_nan(x) || result == abs(x)' accepted":
      check termAccepts("axiom_f64_probe::abs_f",
        "is_nan(x) || result == abs(x)", @["x"])

    test "copysign_f honest term-call obligation accepted":
      check termAccepts("axiom_f64_probe::copysign_f",
        "is_nan(x) || result == copysign(x, y)", @["x", "y"])

    test "max_f honest term-call obligation accepted":
      check termAccepts("axiom_f64_probe::max_f",
        "is_nan(x) || is_nan(y) || result == max(x, y)", @["x", "y"])

    test "min_f honest term-call obligation accepted":
      check termAccepts("axiom_f64_probe::min_f",
        "is_nan(x) || is_nan(y) || result == min(x, y)", @["x", "y"])

    test "clamp_f honest term-call obligation accepted":
      check termAccepts("axiom_f64_probe::clamp_f",
        "is_nan(result) || result == clamp(x, lo, hi)", @["x", "lo", "hi"])

    test "next_up_f honest term-call obligation accepted":
      check termAccepts("axiom_f64_probe::next_up_f",
        "is_nan(x) || result == next_up(x)", @["x"])

    test "next_down_f honest term-call obligation accepted":
      check termAccepts("axiom_f64_probe::next_down_f",
        "is_nan(x) || result == next_down(x)", @["x"])

    test "abs_f negative control: unguarded 'result == abs(x)' refused":
      check not termAccepts("axiom_f64_probe::abs_f",
        "result == abs(x)", @["x"])

    test "abs_f negative control: 'is_nan(x) || is_nan(result)' refused":
      check not termAccepts("axiom_f64_probe::abs_f",
        "is_nan(x) || is_nan(result)", @["x"])

    test "copysign_f negative control: unguarded term equality refused":
      check not termAccepts("axiom_f64_probe::copysign_f",
        "result == copysign(x, y)", @["x", "y"])

    test "max_f negative control: unguarded max term equality refused":
      check not termAccepts("axiom_f64_probe::max_f",
        "result == max(x, y)", @["x", "y"])

    test "max_f negative control: min term substituted for max refused":
      check not termAccepts("axiom_f64_probe::max_f",
        "is_nan(x) || is_nan(y) || result == min(x, y)", @["x", "y"])

    test "min_f negative control: max term substituted for min refused":
      check not termAccepts("axiom_f64_probe::min_f",
        "is_nan(x) || is_nan(y) || result == max(x, y)", @["x", "y"])

    test "clamp_f negative control: unguarded clamp term equality refused":
      check not termAccepts("axiom_f64_probe::clamp_f",
        "result == clamp(x, lo, hi)", @["x", "lo", "hi"])

    test "next_up_f negative control: unguarded next_up equality refused":
      check not termAccepts("axiom_f64_probe::next_up_f",
        "result == next_up(x)", @["x"])

    test "next_down_f negative control: unguarded next_down equality refused":
      check not termAccepts("axiom_f64_probe::next_down_f",
        "result == next_down(x)", @["x"])

    test "abs_f term-call ordering is NaN-false: '!(abs(x) < 0.0)' accepted":
      check termAccepts("axiom_f64_probe::abs_f",
        "!(abs(x) < 0.0)", @["x"])

    test "abs_f term-call bound 'is_sign_positive(abs(x))' accepted":
      check termAccepts("axiom_f64_probe::abs_f",
        "is_sign_positive(abs(x))", @["x"])

    test "abs_f negative control: 'abs(x) <= 1.0' refused":
      check not termAccepts("axiom_f64_probe::abs_f",
        "is_nan(x) || abs(x) <= 1.0", @["x"])


# ---------------------------------------------------------------------------
# Suite 3r: canonical rboNe on f64 + wire form code 8 (v1.32)
# ---------------------------------------------------------------------------

suite "issue #984 v1.32 - canonical BinaryOp Ne on f64 lowers to the negated IEEE equality":

  proc mkNeCanonical(form: RustBinOpForm; aTy, bTy: RustType): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "ne_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: aTy), RustParam(name: "y", ty: bTy)],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvBinaryOp, form: form,
            lhs: RustOperand(kind: ropCopy, place: "x"),
            rhs: RustOperand(kind: ropCopy, place: "y"))),
        RustStmt(kind: rskReturn)
      ])

  test "the Ne wire form code is the additive 8":
    check rwcBinOpNe == 8'u64

  test "f64 != f64 validates, round-trips the wire and lowers to not(eqIEEE)":
    let c = mkNeCanonical(rboNe, rustF64Type(), rustF64Type())
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvBinaryOp
    check dec.canonical.body[0].rvalue.form == rboNe
    let der = rustCanonicalToIr(c)
    check der.ok
    check der.body.kind == irIf
    let x = irVar("x", irTypeBitVec64())
    let y = irVar("y", irTypeBitVec64())
    check canonicalizePredicate(der.body.ifCond) ==
      canonicalizePredicate(irNot(rustF64EqPredicate(x, y)))

  test "rboNe on non-f64 or mixed operands fails closed in the derivation":
    let u = rustU64Type()
    let f = rustF64Type()
    check validateRustCanonical(mkNeCanonical(rboNe, u, u)) == rceNone
    let derU = rustCanonicalToIr(mkNeCanonical(rboNe, u, u))
    check not derU.ok
    check derU.error.contains("ordering form outside the closed grammar")
    check derU.error.contains("Le/Gt/Ge/Ne")
    let derMix = rustCanonicalToIr(mkNeCanonical(rboNe, f, u))
    check not derMix.ok

  test "Ne inside a collapsed Expr tree: f64 admitted in v1.47, non-f64 stays fail-closed":
    let f = rustF64Type()
    let u = rustU64Type()
    proc mkNeExpr(ty: RustType): RustCanonical =
      RustCanonical(
        modulePath: "synth",
        sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "ne_expr",
        returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: ty),
                  RustParam(name: "y", ty: ty)],
        retType: rustBoolType(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexBinaryOp, form: rboNe,
                lhs: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x")),
                rhs: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "y"))))),
          RustStmt(kind: rskReturn)
        ])
    let derU = rustCanonicalToIr(mkNeExpr(u))
    check not derU.ok
    check derU.error.contains("collapsed expression tree")
    let derF = rustCanonicalToIr(mkNeExpr(f))
    check derF.ok
    check derF.body.kind == irIf
    let xv = irVar("x", irTypeBitVec64())
    let yv = irVar("y", irTypeBitVec64())
    check canonicalizePredicate(derF.body.ifCond) ==
      canonicalizePredicate(irNot(rustF64EqPredicate(xv, yv)))

# ---------------------------------------------------------------------------
# Suite 5k: v1.32 - measured f64 != through producer and INV-4
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.32 - measured f64 body != (BinaryOp Ne) (fixture end-to-end)":

    test "ne_f: the measured BinaryOp(Ne) lowers to rrvBinaryOp rboNe":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::ne_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check r.error == rceNone
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 2
        check r.canonical.retType.kind == rtyBool
        if r.canonical.params.len == 2:
          check r.canonical.params[0].ty.kind == rtyFloat
          check r.canonical.params[1].ty.kind == rtyFloat
        var sawNe = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvBinaryOp and
              s.rvalue.form == rboNe:
            sawNe = true
        check sawNe
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          var decForm = false
          for s in dec.canonical.body:
            if s.kind == rskAssign and s.rvalue.kind == rrvBinaryOp and
                s.rvalue.form == rboNe:
              decForm = true
          check decForm

    test "ne_f INV-4 differential: Nim leg == Lean leg (eaAgree)":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::ne_f")
      check r.ok
      if r.ok:
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irLet
        check d.body.typ.kind == irtBitVec64
        if lakePresent and leanProjectBuilt:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the ne_f spec":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::ne_f")
        let post = parseClosedSpecPost(
          specs["axiom_f64_probe::ne_f"]["post"].getStr(),
          @[(name: "x", ty: rustF64Type()), (name: "y", ty: rustF64Type())],
          rustBoolType())
        check post.ok

    test "a mutated BinaryOp(Ne) on a non-f64 operand stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "ne_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("BinaryOp"):
                let op1 = rv["BinaryOp"][1]
                if op1.hasKey("Move"):
                  let dstTy = k["Assign"][0]["ty"].copy()
                  op1["Move"]["ty"] = dstTy
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::ne_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("f64 inequality admits two f64 operands")
      check r.reason.contains("operand type is not f64")

    test "a mutated BinaryOp(Ne) with a non-bool destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "ne_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("BinaryOp"):
                let op1 = rv["BinaryOp"][1]
                if op1.hasKey("Move"):
                  let srcTy = op1["Move"]["ty"].copy()
                  k["Assign"].elems[0]["ty"] = srcTy
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::ne_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("f64 inequality admits two f64 operands")
      check r.reason.contains("destination type is not bool")

# ---------------------------------------------------------------------------
# Suite 4t: v1.32 - closed-template rendering for the ne_f subject
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.32 - closed-template Lean obligation rendering (f64 body !=)":

    test "ne_f renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::ne_f")
      check r.ok
      if r.ok:
        let post = parseClosedSpecPost("result == (x != y)",
          @[(name: "x", ty: r.canonical.params[0].ty),
            (name: "y", ty: r.canonical.params[1].ty)],
          r.canonical.retType)
        check post.ok
        let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
          post.expr)
        check rend.ok
        check rustTemplateInFamily(rend.leanSource)
        check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6z: v1.32 - real Lean kernel check of the rendered ne_f artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.32 - real Lean kernel check of the rendered ne_f artifacts":

    proc neAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::ne_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty),
          (name: "y", ty: r.canonical.params[1].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "the rendered ne_f honest obligation 'result == (x != y)' is kernel-accepted":
      check neAccepts("result == (x != y)")

    test "alternative ne_f form 'result == !(x == y)' accepted":
      check neAccepts("result == !(x == y)")

    test "NaN-guarded ne_f form 'is_nan(x) || is_nan(y) || result == (x != y)' accepted":
      check neAccepts("is_nan(x) || is_nan(y) || result == (x != y)")

    test "negative control: ne_f is not equality":
      check not neAccepts("result == (x == y)")

    test "negative control: ne_f is not always true":
      check not neAccepts("result == true")

    test "negative control: ne_f is not always false":
      check not neAccepts("result == false")

    test "negative control: 'is_nan(x) || is_nan(y) || result == true' refused":
      check not neAccepts("is_nan(x) || is_nan(y) || result == true")

    test "negative control: '(x == y) || result == false' refused":
      check not neAccepts("(x == y) || result == false")


# ---------------------------------------------------------------------------
# Suite 3s: v1.33 - exact f64 constant operands of intrinsic calls
# ---------------------------------------------------------------------------

suite "issue #984 v1.33 - exact f64 constant operands of the two/three-argument intrinsics":

  const HalfBits = 0x3FE0000000000000'u64
  const OneBits = 0x3FF0000000000000'u64
  const NegOneBits = 0xBFF0000000000000'u64

  proc f64Lit(bits: uint64): RustOperand =
    if bits >= 0x8000000000000000'u64:
      RustOperand(kind: ropConstant, valueU64: bits, ty: rustF64Type())
    else:
      RustOperand(kind: ropConstant, value: cast[int64](bits),
        ty: rustF64Type())

  proc mkConstCallCanonical(fn: string; rv: RustRvalue; retTy: RustType;
                            params: seq[RustParam]): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: fn,
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: params,
      retType: retTy,
      body: @[
        RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
        RustStmt(kind: rskReturn)
      ])

  test "max with an exact f64 constant lowers to the literal token operand":
    let x = irVar("x", irTypeBitVec64())
    let half = irLit(cast[int64](HalfBits))
    let rv = RustRvalue(kind: rrvF64Max,
      maxLhsOperand: RustOperand(kind: ropCopy, place: "x"),
      maxRhsOperand: f64Lit(HalfBits))
    let c = mkConstCallCanonical("max_half_f", rv, rustF64Type(),
      @[RustParam(name: "x", ty: rustF64Type())])
    check validateRustCanonical(c) == rceNone
    let d = rustCanonicalToIr(c)
    check d.ok
    check canonicalizePredicate(d.body) ==
      canonicalizePredicate(rustF64MaxExpr(x, half))
    check canonicalizePredicate(d.body) !=
      canonicalizePredicate(rustF64MaxExpr(half, x))

  test "min with an exact f64 constant lowers to the literal token operand":
    let x = irVar("x", irTypeBitVec64())
    let half = irLit(cast[int64](HalfBits))
    let rv = RustRvalue(kind: rrvF64Min,
      minLhsOperand: f64Lit(HalfBits),
      minRhsOperand: RustOperand(kind: ropCopy, place: "x"))
    let c = mkConstCallCanonical("min_half_lhs_f", rv, rustF64Type(),
      @[RustParam(name: "x", ty: rustF64Type())])
    check validateRustCanonical(c) == rceNone
    let d = rustCanonicalToIr(c)
    check d.ok
    check canonicalizePredicate(d.body) ==
      canonicalizePredicate(rustF64MinExpr(half, x))

  test "clamp with exact f64 constant bounds lowers to the literal tokens":
    let x = irVar("x", irTypeBitVec64())
    let zero = irLit(0'i64)
    let one = irLit(cast[int64](OneBits))
    let rv = RustRvalue(kind: rrvF64Clamp,
      clampLhsOperand: RustOperand(kind: ropCopy, place: "x"),
      clampLoOperand: f64Lit(0'u64),
      clampHiOperand: f64Lit(OneBits))
    let c = mkConstCallCanonical("clamp_range_f", rv, rustF64Type(),
      @[RustParam(name: "x", ty: rustF64Type())])
    check validateRustCanonical(c) == rceNone
    let d = rustCanonicalToIr(c)
    check d.ok
    check canonicalizePredicate(d.body) ==
      canonicalizePredicate(rustF64ClampExpr(x, zero, one))
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    if dec.ok:
      check dec.canonical.body[0].rvalue.clampLoOperand.kind == ropConstant
      check dec.canonical.body[0].rvalue.clampHiOperand.kind == ropConstant
      check dec.canonical.body[0].rvalue.clampHiOperand.ty.kind == rtyFloat

  test "copysign with a negative exact f64 constant sign token validates":
    let x = irVar("x", irTypeBitVec64())
    let negOne = irLitU64(NegOneBits)
    let rv = RustRvalue(kind: rrvF64CopySign,
      copySignMagnitudeOperand: RustOperand(kind: ropCopy, place: "x"),
      copySignSignOperand: f64Lit(NegOneBits))
    let c = mkConstCallCanonical("copysign_neg_f", rv, rustF64Type(),
      @[RustParam(name: "x", ty: rustF64Type())])
    check validateRustCanonical(c) == rceNone
    let d = rustCanonicalToIr(c)
    check d.ok
    check canonicalizePredicate(d.body) ==
      canonicalizePredicate(rustF64CopySignExpr(x, negOne))

  test "a non-f64 constant operand in each of the four rvalues is refused":
    let u = RustOperand(kind: ropConstant, value: 0, ty: rustU64Type())
    let p = RustOperand(kind: ropCopy, place: "x")
    let cases = [
      RustRvalue(kind: rrvF64CopySign,
        copySignMagnitudeOperand: u, copySignSignOperand: p),
      RustRvalue(kind: rrvF64CopySign,
        copySignMagnitudeOperand: p, copySignSignOperand: u),
      RustRvalue(kind: rrvF64Max, maxLhsOperand: u, maxRhsOperand: p),
      RustRvalue(kind: rrvF64Max, maxLhsOperand: p, maxRhsOperand: u),
      RustRvalue(kind: rrvF64Min, minLhsOperand: u, minRhsOperand: p),
      RustRvalue(kind: rrvF64Min, minLhsOperand: p, minRhsOperand: u),
      RustRvalue(kind: rrvF64Clamp, clampLhsOperand: u, clampLoOperand: p,
        clampHiOperand: p),
      RustRvalue(kind: rrvF64Clamp, clampLhsOperand: p, clampLoOperand: u,
        clampHiOperand: p),
      RustRvalue(kind: rrvF64Clamp, clampLhsOperand: p, clampLoOperand: p,
        clampHiOperand: u)]
    for rv in cases:
      let c = mkConstCallCanonical("f", rv, rustF64Type(),
        @[RustParam(name: "x", ty: rustF64Type())])
      check validateRustCanonical(c) == rceUnsupportedGrammar

  test "the 1-argument signum intrinsic admits an exact f64 constant operand (v1.36)":
    # v1.36 admits an exact f64 constant operand for signum; v1.43 admits it
    # for abs too; neg keeps refusing.
    let cst = f64Lit(HalfBits)
    let signumC = mkConstCallCanonical("f",
      RustRvalue(kind: rrvF64Signum, signumOperand: cst), rustF64Type(),
      @[RustParam(name: "x", ty: rustF64Type())])
    check validateRustCanonical(signumC) == rceNone
    # v1.44 admits an exact f64 constant operand for neg (the Neg trait method).
    let negC = mkConstCallCanonical("f",
      RustRvalue(kind: rrvF64Neg, negOperand: cst), rustF64Type(),
      @[RustParam(name: "x", ty: rustF64Type())])
    check validateRustCanonical(negC) == rceNone
    # v1.43 admits an exact f64 constant operand for abs.
    let absC = mkConstCallCanonical("f",
      RustRvalue(kind: rrvF64Abs, absOperand: cst), rustF64Type(),
      @[RustParam(name: "x", ty: rustF64Type())])
    check validateRustCanonical(absC) == rceNone
    # v1.39 admits next_up/next_down exact f64 constants.
    for rv in [
        RustRvalue(kind: rrvF64NextUp, nextUpOperand: cst),
        RustRvalue(kind: rrvF64NextDown, nextDownOperand: cst)]:
      let c = mkConstCallCanonical("f", rv, rustF64Type(),
        @[RustParam(name: "x", ty: rustF64Type())])
      check validateRustCanonical(c) == rceNone

  test "a non-f64 constant operand in the signum rvalue is refused":
    let u = RustOperand(kind: ropConstant, value: 0, ty: rustU64Type())
    let c = mkConstCallCanonical("f",
      RustRvalue(kind: rrvF64Signum, signumOperand: u), rustF64Type(),
      @[RustParam(name: "x", ty: rustF64Type())])
    check validateRustCanonical(c) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 5l: v1.33 - measured constant arguments through producer and INV-4
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.33 - measured f64 constant arguments (fixture end-to-end)":

    test "the five constant-argument subjects lower to their rvalue with a constant operand":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let cases = [
        ("clamp_range_f", rrvF64Clamp),
        ("max_half_f", rrvF64Max),
        ("min_half_f", rrvF64Min),
        ("copysign_neg_f", rrvF64CopySign),
        ("max_half_lhs_f", rrvF64Max)]
      for (fn, wantKind) in cases:
        checkpoint(fn)
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
        check r.ok
        if not r.ok:
          echo "    producer reason: ", r.reason
        else:
          check r.error == rceNone
          check validateRustCanonical(r.canonical) == rceNone
          check r.canonical.params.len == 1
          check r.canonical.retType.kind == rtyFloat
          var saw = false
          var sawConst = false
          proc noteOp(op: RustOperand) =
            if op.kind == ropConstant:
              check op.ty.kind == rtyFloat
              sawConst = true
          for s in r.canonical.body:
            if s.kind == rskAssign and s.rvalue.kind == wantKind:
              saw = true
              let rv = s.rvalue
              case rv.kind
              of rrvF64Clamp:
                noteOp(rv.clampLhsOperand)
                noteOp(rv.clampLoOperand)
                noteOp(rv.clampHiOperand)
              of rrvF64Max:
                noteOp(rv.maxLhsOperand)
                noteOp(rv.maxRhsOperand)
              of rrvF64Min:
                noteOp(rv.minLhsOperand)
                noteOp(rv.minRhsOperand)
              of rrvF64CopySign:
                noteOp(rv.copySignMagnitudeOperand)
                noteOp(rv.copySignSignOperand)
              else:
                discard
          check saw
          check sawConst
          let d = rustCanonicalToIr(r.canonical)
          check d.ok
          let w = serializeCanonicalWire(r.canonical)
          check w.ok
          let dec = deserializeCanonicalWire(w.bytes)
          check dec.ok

    test "INV-4 differential: the constant-argument subjects agree byte-for-byte":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      if lakePresent and leanProjectBuilt:
        for fn in ["clamp_range_f", "max_half_f", "min_half_f",
                   "copysign_neg_f", "max_half_lhs_f"]:
          checkpoint(fn)
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest.len == 64
            check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the five v1.33 specs":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let f64 = @[(name: "x", ty: rustF64Type())]
        for fn in ["clamp_range_f", "max_half_f", "min_half_f",
                   "copysign_neg_f", "max_half_lhs_f"]:
          checkpoint(fn)
          check specs.hasKey("axiom_f64_probe::" & fn)
          check parseClosedSpecPost(
            specs["axiom_f64_probe::" & fn]["post"].getStr(),
            f64, rustF64Type()).ok

    test "abs_const_recv_f is admitted by v1.43 (an exact f64 constant argument of abs)":
      # v1.33 left this subject fail-closed at the constant argument of the
      # 1-argument abs intrinsic; v1.43 (issue #984) admits an exact f64
      # constant argument of abs. The positive suites live in the v1.43 suite.
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::abs_const_recv_f")
      check r.ok

    test "a mutated constant argument with a non-f64 interned type stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      var constId = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "max_half_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              for a in k["Call"]["call"]["args"].elems:
                if a.hasKey("Const") and a["Const"].hasKey("Deduplicated"):
                  constId = a["Const"]["Deduplicated"].getInt()
      check constId >= 0
      proc retype(n: JsonNode): bool =
        if n.kind == JObject:
          if n.fields.len == 1 and n.hasKey("Value"):
            let v = n["Value"]
            if v.kind == JArray and v.elems.len == 2 and
                v.elems[0].kind == JInt and v.elems[0].getInt() == constId and
                v.elems[1].kind == JArray and v.elems[1].elems.len == 2:
              v.elems[1].elems[0] = %* {"Bool": true}
              v.elems[1].elems[1] = %* {"Deduplicated": 1}
              return true
          for _, c in n.fields:
            if retype(c): return true
        elif n.kind == JArray:
          for c in n.elems:
            if retype(c): return true
        false
      mutated = retype(g.root)
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_half_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

# ---------------------------------------------------------------------------
# Suite 4u: v1.33 - closed-template rendering for the constant-argument subjects
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.33 - closed-template Lean obligation rendering (constant arguments)":

    test "the constant-argument subjects render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for fn in ["clamp_range_f", "max_half_f", "min_half_f",
                   "copysign_neg_f", "max_half_lhs_f"]:
          checkpoint(fn)
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let post = parseClosedSpecPost(
              specs["axiom_f64_probe::" & fn]["post"].getStr(),
              @[(name: "x", ty: r.canonical.params[0].ty)],
              r.canonical.retType)
            check post.ok
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rustPropositionFromSource(rend.leanSource) ==
              rend.proposition

# ---------------------------------------------------------------------------
# Suite 6aa: v1.33 - real Lean kernel check of the constant-argument artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.33 - real Lean kernel check of the rendered constant-argument artifacts":

    proc constAccepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, fn & ": " & r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "clamp_range_f honest obligation 'is_nan(result) || result == clamp(x, 0.0, 1.0)' accepted":
      check constAccepts("clamp_range_f",
        "is_nan(result) || result == clamp(x, 0.0, 1.0)")

    test "clamp_range_f value disjunction accepted":
      check constAccepts("clamp_range_f",
        "is_nan(result) || result == x || result == 0.0 || result == 1.0")

    test "clamp_range_f bracket 'is_nan(result) || (0.0 <= result && result <= 1.0)' accepted":
      check constAccepts("clamp_range_f",
        "is_nan(result) || (0.0 <= result && result <= 1.0)")

    test "clamp_range_f negative control: unguarded term-call equality refused":
      check not constAccepts("clamp_range_f",
        "result == clamp(x, 0.0, 1.0)")

    test "clamp_range_f negative control: wrong bound 'clamp(x, 0.0, 2.0)' refused":
      check not constAccepts("clamp_range_f",
        "result == clamp(x, 0.0, 2.0)")

    test "clamp_range_f negative control: identity claim refused":
      check not constAccepts("clamp_range_f", "result == x")

    test "max_half_f honest obligation 'result == max(x, 0.5)' accepted":
      check constAccepts("max_half_f", "result == max(x, 0.5)")

    test "max_half_f value disjunction accepted":
      check constAccepts("max_half_f",
        "is_nan(x) || result == 0.5 || result == x")

    test "max_half_f negative control: wrong constant refused":
      check not constAccepts("max_half_f", "result == max(x, 1.0)")

    test "max_half_f negative control: constant-only claim refused":
      check not constAccepts("max_half_f", "result == 0.5")

    test "min_half_f honest obligation 'result == min(x, 0.5)' accepted":
      check constAccepts("min_half_f", "result == min(x, 0.5)")

    test "min_half_f negative control: max substituted for min refused":
      check not constAccepts("min_half_f", "result == max(x, 0.5)")

    test "min_half_f negative control: wrong constant refused":
      check not constAccepts("min_half_f", "result == min(x, 1.0)")

    test "copysign_neg_f honest obligation 'is_nan(x) || result == copysign(x, -1.0)' accepted":
      check constAccepts("copysign_neg_f",
        "is_nan(x) || result == copysign(x, -1.0)")

    test "copysign_neg_f negative control: unguarded term-call equality refused":
      check not constAccepts("copysign_neg_f",
        "result == copysign(x, -1.0)")

    test "copysign_neg_f negative control: positive sign constant refused":
      check not constAccepts("copysign_neg_f",
        "result == copysign(x, 1.0)")

    test "copysign_neg_f negative control: identity claim refused":
      check not constAccepts("copysign_neg_f", "result == x")

    test "max_half_lhs_f honest obligation 'result == max(0.5, x)' accepted":
      check constAccepts("max_half_lhs_f", "result == max(0.5, x)")

    test "max_half_lhs_f negative control: swapped constant refused":
      check not constAccepts("max_half_lhs_f", "result == max(0.5, 1.0)")

    test "max_half_lhs_f negative control: constant-only claim refused":
      check not constAccepts("max_half_lhs_f", "result == 0.5")

# ---------------------------------------------------------------------------
# Suite 3t: v1.34 - canonical rrvBoolNot + wire codec
# ---------------------------------------------------------------------------

suite "issue #984 v1.34 - canonical rrvBoolNot lowers to the bool complement":

  proc mkNotCanonical(op: RustOperand; paramTy: RustType;
                      retTy: RustType): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "not_param_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "b", ty: paramTy)],
      retType: retTy,
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvBoolNot, notOperand: op)),
        RustStmt(kind: rskReturn)
      ])

  test "rrvBoolNot round-trips through the wire (tag 0x3D, additive)":
    check rwBoolNot == 0x3D'u8
    let c = mkNotCanonical(RustOperand(kind: ropCopy, place: "b"),
      rustBoolType(), rustBoolType())
    check validateRustCanonical(c) == rceNone
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    check dec.canonical.body[0].rvalue.kind == rrvBoolNot
    check dec.canonical.body[0].rvalue.notOperand.place == "b"
    let w2 = serializeCanonicalWire(dec.canonical)
    check w2.ok and w2.bytes == w.bytes

  test "the 0x3D tag byte is present and an unknown tag fails closed":
    let c = mkNotCanonical(RustOperand(kind: ropCopy, place: "b"),
      rustBoolType(), rustBoolType())
    let w = serializeCanonicalWire(c)
    check w.ok
    var buf = w.bytes
    var flipped = false
    for i in 0 ..< buf.len:
      if buf[i] == 0x3D'u8 and (i mod 8) == 0:
        buf[i] = 0x7F'u8
        flipped = true
        break
    check flipped
    let dec = deserializeCanonicalWire(buf)
    check not dec.ok
    check dec.error == rweUnsupportedKind

  test "rrvBoolNot derivation yields the value complement 1 - operand":
    let c = mkNotCanonical(RustOperand(kind: ropCopy, place: "b"),
      rustBoolType(), rustBoolType())
    let der = rustCanonicalToIr(c)
    check der.ok
    check der.body.typ.kind == irtBitVec64
    check der.body.kind == irBinOp
    check der.body.binOp == boSub
    check canonicalizePredicate(der.body) ==
      canonicalizePredicate(IRExpr(typ: irTypeBitVec64(), kind: irBinOp,
        binOp: boSub, binLhs: irLit(1),
        binRhs: irVar("b", irTypeBitVec64())))

  test "rrvBoolNot on a non-bool operand is refused by the derivation":
    let c = mkNotCanonical(RustOperand(kind: ropCopy, place: "b"),
      rustF64Type(), rustBoolType())
    let der = rustCanonicalToIr(c)
    check not der.ok
    check der.error.contains("bool not on non-bool operand")

  test "rrvBoolNot with a constant operand is refused by validation":
    let c = mkNotCanonical(
      RustOperand(kind: ropConstant, value: 1, ty: rustBoolType()),
      rustBoolType(), rustBoolType())
    check validateRustCanonical(c) == rceUnsupportedGrammar

  test "a non-return bool destination bound to a Prop embeds as ite(prop,1,0)":
    let c = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "bool_bind_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type()),
                RustParam(name: "y", ty: rustF64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_1",
          rvalue: RustRvalue(kind: rrvBinaryOp, form: rboEq,
            lhs: RustOperand(kind: ropCopy, place: "x"),
            rhs: RustOperand(kind: ropCopy, place: "y"))),
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvUse,
            operand: RustOperand(kind: ropCopy, place: "_1"))),
        RustStmt(kind: rskReturn)
      ])
    check validateRustCanonical(c) == rceNone
    let der = rustCanonicalToIr(c)
    check der.ok
    check der.body.kind == irLet
    check der.body.letVal.kind == irIf
    check der.body.letVal.ifCond.kind == irBinOp
    check der.body.letVal.ifThen.litVal == 1
    check der.body.letVal.ifElse.litVal == 0

# ---------------------------------------------------------------------------
# Suite 5m: v1.34 - measured bool negation through producer and INV-4
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.34 - measured boolean negation (fixture end-to-end)":

    test "the four negation subjects lower to rrvBoolNot (bool result)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let cases = [
        ("not_bool_f", 1, rtyFloat),
        ("not_eq_f", 2, rtyFloat),
        ("not_lt_f", 2, rtyFloat),
        ("not_param_f", 1, rtyBool)]
      for (fn, nparams, pty) in cases:
        checkpoint(fn)
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
        check r.ok
        if not r.ok:
          echo "    producer reason: ", r.reason
        else:
          check r.error == rceNone
          check validateRustCanonical(r.canonical) == rceNone
          check r.canonical.retType.kind == rtyBool
          check r.canonical.params.len == nparams
          for p in r.canonical.params:
            check p.ty.kind == pty
          var sawNot = false
          for s in r.canonical.body:
            if s.kind == rskAssign and s.rvalue.kind == rrvBoolNot:
              sawNot = true
              check s.rvalue.notOperand.kind in {ropCopy, ropMove}
          check sawNot
          let w = serializeCanonicalWire(r.canonical)
          check w.ok
          let dec = deserializeCanonicalWire(w.bytes)
          check dec.ok

    test "INV-4 differential: the four negation subjects agree byte-for-byte":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      if lakePresent and leanProjectBuilt:
        for fn in ["not_bool_f", "not_eq_f", "not_lt_f", "not_param_f"]:
          checkpoint(fn)
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest.len == 64
            check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the four v1.34 specs":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let cases = [
          ("not_bool_f", @[(name: "x", ty: rustF64Type())]),
          ("not_eq_f", @[(name: "x", ty: rustF64Type()),
                         (name: "y", ty: rustF64Type())]),
          ("not_lt_f", @[(name: "x", ty: rustF64Type()),
                         (name: "y", ty: rustF64Type())]),
          ("not_param_f", @[(name: "b", ty: rustBoolType())])]
        for (fn, env) in cases:
          checkpoint(fn)
          check specs.hasKey("axiom_f64_probe::" & fn)
          check parseClosedSpecPost(
            specs["axiom_f64_probe::" & fn]["post"].getStr(),
            env, rustBoolType()).ok

    test "not_local_f is admitted by v1.42 (straight-line Borrowck FakeRead)":
      # v1.34 left this subject fail-closed at the Borrowck statement; v1.42
      # (issue #984) admits the measured straight-line Borrowck(FakeRead)
      # placeholder on a typed local place. The positive suites live in the
      # v1.42 suite below.
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::not_local_f")
      check r.ok

    test "not_and_param_f is admitted by v1.48 (collapsed-tree UnaryOp Not)":
      # v1.34 left this subject fail-closed at the collapsed UnaryOp; v1.48
      # (issue #984) admits the collapsed-tree boolean negation rexNot. The
      # positive suites live in the v1.48 suite below.
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::not_and_param_f")
      check r.ok
      check r.error == rceNone
      check validateRustCanonical(r.canonical) == rceNone

    test "a mutated non-bool operand type stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      # the f64 type reference, copied from the measured not_bool_f parameter
      var f64Ty: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_bool_f":
          f64Ty = fds[i]["signature"]["inputs"][0].copy()
      check not f64Ty.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_param_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("UnaryOp") and rv["UnaryOp"][0].kind == JString:
                let arg = rv["UnaryOp"][1]
                if arg.hasKey("Move"):
                  arg["Move"]["ty"] = f64Ty.copy()
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::not_param_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("UnaryOp Not outside the closed v1 grammar")
      check r.reason.contains("operand type is not bool")

    test "a mutated non-bool destination type stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var f64Ty: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_bool_f":
          f64Ty = fds[i]["signature"]["inputs"][0].copy()
      check not f64Ty.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_param_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("UnaryOp") and rv["UnaryOp"][0].kind == JString:
                k["Assign"].elems[0]["ty"] = f64Ty.copy()
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::not_param_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("UnaryOp Not outside the closed v1 grammar")
      check r.reason.contains("destination type is not bool")

    test "a mutated float Neg(Wrap) on a bool operand stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_param_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("UnaryOp") and rv["UnaryOp"][0].kind == JString:
                rv["UnaryOp"].elems[0] = %* {"Neg": "Wrap"}
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::not_param_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("UnaryOp outside the closed v1 grammar")
      check r.reason.contains("operand type is not f64")

    test "a mutated unknown UnaryOp operator stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_param_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("UnaryOp") and rv["UnaryOp"][0].kind == JString:
                rv["UnaryOp"].elems[0] = %* "BitNot"
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::not_param_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("operator 'BitNot'")

# ---------------------------------------------------------------------------
# Suite 4v: v1.34 - closed-template rendering for the bool negation subjects
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.34 - closed-template Lean obligation rendering (bool negation)":

    test "the four negation subjects render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for fn in ["not_bool_f", "not_eq_f", "not_lt_f", "not_param_f"]:
          checkpoint(fn)
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            var env: seq[tuple[name: string, ty: RustType]] = @[]
            for p in r.canonical.params:
              env.add((name: p.name, ty: p.ty))
            let post = parseClosedSpecPost(
              specs["axiom_f64_probe::" & fn]["post"].getStr(),
              env, r.canonical.retType)
            check post.ok
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rustPropositionFromSource(rend.leanSource) ==
              rend.proposition

# ---------------------------------------------------------------------------
# Suite 6ab: v1.34 - real Lean kernel check of the bool negation artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.34 - real Lean kernel check of the rendered bool negation artifacts":

    proc notAccepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, fn & ": " & r.reason
      var env: seq[tuple[name: string, ty: RustType]] = @[]
      for p in r.canonical.params:
        env.add((name: p.name, ty: p.ty))
      let postE = parseClosedSpecPost(post, env, r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "not_bool_f honest obligation 'result == !is_finite(x)' accepted":
      check notAccepts("not_bool_f", "result == !is_finite(x)")

    test "not_bool_f alternative 'result == is_nan(x) || result == is_infinite(x)' accepted":
      check notAccepts("not_bool_f",
        "result == is_nan(x) || result == is_infinite(x)")

    test "not_bool_f alternative 'result == (is_nan(x) || is_infinite(x))' accepted":
      check notAccepts("not_bool_f",
        "result == (is_nan(x) || is_infinite(x))")

    test "not_bool_f negative control: NaN-or-sign-negative claim refused":
      check not notAccepts("not_bool_f",
        "result == is_nan(x) || result == is_sign_negative(x)")

    test "not_bool_f negative control: un-negated predicate refused":
      check not notAccepts("not_bool_f", "result == is_finite(x)")

    test "not_bool_f negative control: NaN-only claim refused":
      check not notAccepts("not_bool_f", "result == is_nan(x)")

    test "not_bool_f negative control: always-true claim refused":
      check not notAccepts("not_bool_f", "result == true")

    test "not_bool_f negative control: always-false claim refused":
      check not notAccepts("not_bool_f", "result == false")

    test "not_eq_f honest obligation 'result == !(x == y)' accepted":
      check notAccepts("not_eq_f", "result == !(x == y)")

    test "not_eq_f alternative 'result == (x != y)' accepted":
      check notAccepts("not_eq_f", "result == (x != y)")

    test "not_eq_f negative control: equality claim refused":
      check not notAccepts("not_eq_f", "result == (x == y)")

    test "not_eq_f negative control: always-true claim refused":
      check not notAccepts("not_eq_f", "result == true")

    test "not_lt_f honest obligation 'result == !(x < y)' accepted":
      check notAccepts("not_lt_f", "result == !(x < y)")

    test "not_lt_f negative control: less-than claim refused":
      check not notAccepts("not_lt_f", "result == (x < y)")

    test "not_lt_f negative control: le claim refused":
      check not notAccepts("not_lt_f", "result == (x <= y)")

    test "not_param_f honest obligation 'result == !b' accepted":
      check notAccepts("not_param_f", "result == !b")

    test "not_param_f negative control: identity claim refused":
      check not notAccepts("not_param_f", "result == b")

    test "not_param_f negative control: always-true claim refused":
      check not notAccepts("not_param_f", "result == true")

    test "not_param_f negative control: always-false claim refused":
      check not notAccepts("not_param_f", "result == false")

# ---------------------------------------------------------------------------
# Suite 3u: v1.35 - closed spec grammar neg(x) term call
# ---------------------------------------------------------------------------

suite "issue #984 v1.35 - closed spec grammar neg(x) term call":

  let envX = @[(name: "x", ty: rustF64Type())]
  let f64 = rustF64Type()

  test "neg(x) parses with sort f64 and the exact rustF64NegExpr tree":
    let x = irVar("x", irTypeBitVec64())
    let r = parseClosedSpecPost("neg(x)", envX, f64)
    check r.ok
    if r.ok:
      check r.sort.kind == rtyFloat
      check not r.isProp
      check canonicalizePredicate(r.expr) ==
        canonicalizePredicate(rustF64NegExpr(x))

  test "neg(x) composes with equality, ordering and the predicates":
    check parseClosedSpecPost("is_nan(x) || result == neg(x)", envX, f64).ok
    check parseClosedSpecPost("is_nan(x) || neg(neg(x)) == x", envX, f64).ok
    check parseClosedSpecPost("neg(neg(x)) == x", envX, f64).ok
    check parseClosedSpecPost("is_nan(x) || neg(x) == neg(neg(neg(x)))",
      envX, f64).ok
    check parseClosedSpecPost(
      "is_nan(x) || is_sign_negative(neg(x)) || is_sign_positive(neg(x))",
      envX, f64).ok
    check parseClosedSpecPost("is_nan(result) || result == neg(x)",
      envX, f64).ok

  test "neg(x) with wrong arity or non-f64 argument fails closed":
    check not parseClosedSpecPost("neg()", envX, f64).ok
    check not parseClosedSpecPost("neg(x, x)", envX, f64).ok
    check not parseClosedSpecPost("neg(1)", envX, f64).ok
    check not parseClosedSpecPost("neg(true)", envX, f64).ok
    check not parseClosedSpecPost("neg(x", envX, f64).ok
    check not parseClosedSpecPost("neg x", envX, f64).ok
    check not parseClosedSpecPost("neg(x))", envX, f64).ok

  test "neg remains an unknown identifier without a call":
    check not parseClosedSpecPost("neg", envX, f64).ok
    check not parseClosedSpecPost("result == neg", envX, f64).ok

  test "an unknown call name still fails closed":
    check not parseClosedSpecPost("neg2(x)", envX, f64).ok
    check not parseClosedSpecPost("clone(x)", envX, f64).ok

  test "signum(x) stays outside the closed spec grammar":
    check not parseClosedSpecPost("signum(x)", envX, f64).ok
    check not parseClosedSpecPost("is_nan(x) || result == signum(x)",
      envX, f64).ok

  test "full neg postcondition lowers to the expected tree":
    let x = irVar("x", irTypeBitVec64())
    let r = parseClosedSpecPost("is_nan(x) || result == neg(x)", envX, f64)
    check r.ok
    if r.ok:
      check canonicalizePredicate(r.expr) == canonicalizePredicate(
        irBinOp(boOr, rustF64IsNanPredicate(x),
          rustF64EqPredicate(irVar("result", irTypeBitVec64()),
            rustF64NegExpr(x))))

# ---------------------------------------------------------------------------
# Suite 4w: v1.35 - closed-template rendering with the neg(x) sidecar post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.35 - closed-template Lean obligation rendering (neg(x) term call)":

    test "the neg_float_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_float_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::neg_float_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6ac: v1.35 - real Lean kernel check of the neg(x) term-call artifact
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.35 - real Lean kernel check of the neg(x) term-call obligations":

    proc termAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_float_f")
      doAssert r.ok, "neg_float_f: " & r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "neg_float_f honest term-call obligation 'is_nan(x) || result == neg(x)' accepted":
      check termAccepts("is_nan(x) || result == neg(x)")

    test "neg_float_f alternative 'is_nan(result) || result == neg(x)' accepted":
      check termAccepts("is_nan(result) || result == neg(x)")

    test "neg_float_f alternative 'is_nan(x) || neg(x) == neg(neg(neg(x)))' accepted":
      check termAccepts("is_nan(x) || neg(x) == neg(neg(neg(x)))")

    test "neg_float_f alternative 'is_nan(x) || neg(neg(x)) == x' accepted":
      check termAccepts("is_nan(x) || neg(neg(x)) == x")

    test "neg_float_f alternative 'is_nan(x) || is_sign_negative(neg(x)) || is_sign_positive(neg(x))' accepted":
      check termAccepts(
        "is_nan(x) || is_sign_negative(neg(x)) || is_sign_positive(neg(x))")

    test "neg_float_f negative control: unguarded equality refused":
      check not termAccepts("result == neg(x)")

    test "neg_float_f negative control: unguarded double-negation refused":
      check not termAccepts("neg(neg(x)) == x")

    test "neg_float_f negative control: unguarded sign predicate refused":
      check not termAccepts("is_sign_negative(neg(x))")

    test "neg_float_f negative control: unguarded order claim refused":
      check not termAccepts("!(neg(x) < x)")

    test "neg_float_f negative control: double negated into result refused":
      check not termAccepts("is_nan(x) || result == neg(neg(x))")

# ---------------------------------------------------------------------------
# Suite 5m: v1.36 - measured signum constant argument through producer, INV-4
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.36 - measured f64 constant argument of the signum intrinsic":

    test "signum_const_f lowers to rrvF64Signum with a constant operand":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::signum_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 1
        check r.canonical.retType.kind == rtyFloat
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64Signum:
            saw = true
            check s.rvalue.signumOperand.kind == ropConstant
            check s.rvalue.signumOperand.ty.kind == rtyFloat
        check saw
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          var decSaw = false
          for s in dec.canonical.body:
            if s.kind == rskAssign and s.rvalue.kind == rrvF64Signum:
              decSaw = true
              check s.rvalue.signumOperand.kind == ropConstant
              check s.rvalue.signumOperand.ty.kind == rtyFloat
          check decSaw

    test "the committed sidecar declares the signum_const_f spec":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let f64 = @[(name: "x", ty: rustF64Type())]
        check specs.hasKey("axiom_f64_probe::signum_const_f")
        check parseClosedSpecPost(
          specs["axiom_f64_probe::signum_const_f"]["post"].getStr(),
          f64, rustF64Type()).ok

    test "abs_const_recv_f is admitted by v1.43 (an exact f64 constant argument of abs)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::abs_const_recv_f")
      check r.ok

    test "INV-4 differential: signum_const_f agrees byte-for-byte":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::signum_const_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

# ---------------------------------------------------------------------------
# Suite 4x: v1.36 - closed-template rendering with the signum_const_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.36 - closed-template Lean obligation rendering (signum constant argument)":

    test "the signum_const_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::signum_const_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::signum_const_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6ad: v1.36 - real Lean kernel check of the signum constant artifact
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.36 - real Lean kernel check of the signum constant argument obligations":

    proc signumConstAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::signum_const_f")
      doAssert r.ok, "signum_const_f: " & r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "signum_const_f honest obligation 'result == 1.0' accepted":
      check signumConstAccepts("result == 1.0")

    test "signum_const_f guard disjunction 'is_nan(result) || result == 1.0' accepted":
      check signumConstAccepts("is_nan(result) || result == 1.0")

    test "signum_const_f negative constant refused":
      check not signumConstAccepts("result == -1.0")

    test "signum_const_f negative control: identity claim refused":
      check not signumConstAccepts("result == x")

    test "signum_const_f negative control: wrong sign predicate refused":
      check not signumConstAccepts("is_sign_negative(result)")

    test "signum_const_f negative control: order claim refused":
      check not signumConstAccepts("result < 0.0")


# ---------------------------------------------------------------------------
# Suite 3t: v1.37 - exact f64 constant operand of the bool predicate rvalues
# ---------------------------------------------------------------------------

suite "issue #984 v1.37 - exact f64 constant operands of the predicate intrinsics":

  const V137Half = 0x3FE0000000000000'u64       # 0.5
  const V137OneHalf = 0x3FF8000000000000'u64    # 1.5
  const V137NegOneHalf = 0xBFF8000000000000'u64 # -1.5

  proc predConstF64(bits: uint64): RustOperand =
    if bits >= 0x8000000000000000'u64:
      RustOperand(kind: ropConstant, valueU64: bits, ty: rustF64Type())
    else:
      RustOperand(kind: ropConstant, value: cast[int64](bits),
        ty: rustF64Type())

  proc mkPredCanonical(fn: string; rv: RustRvalue): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: fn,
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
        RustStmt(kind: rskReturn)
      ])

  test "the seven predicate rvalues admit an exact f64 constant operand":
    let cst = predConstF64(V137OneHalf)
    let cases = [
      RustRvalue(kind: rrvIsFinite, finiteOperand: cst),
      RustRvalue(kind: rrvIsNan, nanOperand: cst),
      RustRvalue(kind: rrvIsInfinite, infiniteOperand: cst),
      RustRvalue(kind: rrvIsSignNegative, signNegativeOperand: cst),
      RustRvalue(kind: rrvIsSignPositive, signPositiveOperand: cst),
      RustRvalue(kind: rrvIsNormal, normalOperand: cst),
      RustRvalue(kind: rrvIsSubnormal, subnormalOperand: cst)]
    for rv in cases:
      let c = mkPredCanonical("f", rv)
      check validateRustCanonical(c) == rceNone

  test "the seven predicate rvalues refuse a non-f64 constant operand":
    let u = RustOperand(kind: ropConstant, value: 0, ty: rustU64Type())
    let cases = [
      RustRvalue(kind: rrvIsFinite, finiteOperand: u),
      RustRvalue(kind: rrvIsNan, nanOperand: u),
      RustRvalue(kind: rrvIsInfinite, infiniteOperand: u),
      RustRvalue(kind: rrvIsSignNegative, signNegativeOperand: u),
      RustRvalue(kind: rrvIsSignPositive, signPositiveOperand: u),
      RustRvalue(kind: rrvIsNormal, normalOperand: u),
      RustRvalue(kind: rrvIsSubnormal, subnormalOperand: u)]
    for rv in cases:
      let c = mkPredCanonical("f", rv)
      check validateRustCanonical(c) == rceUnsupportedGrammar

  test "the one-argument f64-returning intrinsics still refuse a constant operand":
    # v1.37 keeps the v1.36 boundary: only signum and the seven predicates
    # admit a constant operand; next_up/next_down stay fail-closed, and
    # v1.43 admits abs, v1.44 admits neg.
    let cst = predConstF64(V137Half)
    let negC = mkPredCanonical("f", RustRvalue(kind: rrvF64Neg, negOperand: cst))
    check validateRustCanonical(negC) == rceNone
    let absC = mkPredCanonical("f", RustRvalue(kind: rrvF64Abs, absOperand: cst))
    check validateRustCanonical(absC) == rceNone
    # v1.39 admits next_up/next_down exact f64 constants.
    for rv in [
        RustRvalue(kind: rrvF64NextUp, nextUpOperand: cst),
        RustRvalue(kind: rrvF64NextDown, nextDownOperand: cst)]:
      let c = mkPredCanonical("f", rv)
      check validateRustCanonical(c) == rceNone

  test "is_finite with an f64 constant operand derives the literal predicate (Nim leg)":
    let c = mkPredCanonical("is_finite_const_f",
      RustRvalue(kind: rrvIsFinite, finiteOperand: predConstF64(V137OneHalf)))
    check validateRustCanonical(c) == rceNone
    let der = rustCanonicalToIr(c)
    check der.ok
    if der.ok:
      # bool return whose body is a Prop -> ite(pred, 1, 0) over the literal
      check der.body.kind == irIf
      check canonicalizePredicate(der.body.ifCond) ==
        canonicalizePredicate(rustF64IsFinitePredicate(
          irLit(cast[int64](V137OneHalf))))

# ---------------------------------------------------------------------------
# Suite 5n: v1.37 - measured predicate constant arguments through producer, INV-4
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.37 - measured f64 constant arguments of the predicate intrinsics":

    test "is_finite_const_f lowers to rrvIsFinite with a constant operand":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_finite_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.params.len == 1
        check r.canonical.retType.kind == rtyBool
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvIsFinite:
            saw = true
            check s.rvalue.finiteOperand.kind == ropConstant
            check s.rvalue.finiteOperand.ty.kind == rtyFloat
        check saw
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          var decSaw = false
          for s in dec.canonical.body:
            if s.kind == rskAssign and s.rvalue.kind == rrvIsFinite:
              decSaw = true
              check s.rvalue.finiteOperand.kind == ropConstant
              check s.rvalue.finiteOperand.ty.kind == rtyFloat
          check decSaw

    test "is_sign_negative_const_f lowers to rrvIsSignNegative with a constant operand":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_sign_negative_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvIsSignNegative:
            saw = true
            check s.rvalue.signNegativeOperand.kind == ropConstant
            check s.rvalue.signNegativeOperand.ty.kind == rtyFloat
            # -1.5 = 0xBFF8000000000000 rides the u64-domain half
            check s.rvalue.signNegativeOperand.valueU64 == 0xBFF8000000000000'u64
        check saw
        check rustCanonicalToIr(r.canonical).ok

    test "is_normal_const_f lowers to rrvIsNormal with a constant operand":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_normal_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvIsNormal:
            saw = true
            check s.rvalue.normalOperand.kind == ropConstant
            check s.rvalue.normalOperand.ty.kind == rtyFloat
        check saw
        check rustCanonicalToIr(r.canonical).ok

    test "the committed sidecar declares the three predicate constant specs":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let f64 = @[(name: "x", ty: rustF64Type())]
        for (fn, post) in [
            ("is_finite_const_f", "result == is_finite(1.5)"),
            ("is_normal_const_f", "result == is_normal(0.5)"),
            ("is_sign_negative_const_f", "result == is_sign_negative(-1.5)")]:
          check specs.hasKey("axiom_f64_probe::" & fn)
          check specs["axiom_f64_probe::" & fn]["post"].getStr() == post
          check parseClosedSpecPost(post, f64, rustBoolType()).ok

    test "INV-4 differential: the three predicate constant subjects agree byte-for-byte":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        for fn in ["is_finite_const_f", "is_sign_negative_const_f",
                   "is_normal_const_f"]:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest.len == 64
            check verdict.nimDigest == verdict.leanDigest

# ---------------------------------------------------------------------------
# Suite 4y: v1.37 - closed-template rendering with the predicate constant posts
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.37 - closed-template Lean obligation rendering (predicate constant arguments)":

    test "the three sidecar posts render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for fn in ["is_finite_const_f", "is_sign_negative_const_f",
                   "is_normal_const_f"]:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let post = parseClosedSpecPost(
              specs["axiom_f64_probe::" & fn]["post"].getStr(),
              @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
            check post.ok
            if post.ok:
              let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
                post.expr)
              check rend.ok
              check rustTemplateInFamily(rend.leanSource)
              check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6ae: v1.37 - real Lean kernel check of the predicate constant artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.37 - real Lean kernel check of the predicate constant argument obligations":

    proc predConstAccepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, fn & ": " & r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "is_finite_const_f honest obligation accepted":
      check predConstAccepts("is_finite_const_f", "result == is_finite(1.5)")

    test "is_sign_negative_const_f honest obligation accepted":
      check predConstAccepts("is_sign_negative_const_f",
        "result == is_sign_negative(-1.5)")

    test "is_normal_const_f honest obligation accepted":
      check predConstAccepts("is_normal_const_f", "result == is_normal(0.5)")

    test "is_finite_const_f negative control: negated claim refused":
      check not predConstAccepts("is_finite_const_f",
        "result == !is_finite(1.5)")

    test "is_finite_const_f negative control: parameter claim refused":
      check not predConstAccepts("is_finite_const_f", "result == is_finite(x)")

    test "is_sign_negative_const_f negative control: opposite sign refused":
      check not predConstAccepts("is_sign_negative_const_f",
        "result == is_sign_negative(1.5)")

    test "is_normal_const_f negative control: subnormal claim refused":
      check not predConstAccepts("is_normal_const_f",
        "result == is_subnormal(0.5)")

    test "is_normal_const_f negative control: parameter claim refused":
      check not predConstAccepts("is_normal_const_f", "result == is_normal(x)")


# ---------------------------------------------------------------------------
# Suite 3u: v1.38 - exact constant operand of to_bits / from_bits rvalues
# ---------------------------------------------------------------------------

suite "issue #984 v1.38 - exact constant operands of to_bits / from_bits":

  const V138OneBits = 0x3FF0000000000000'u64  # 1.0

  test "to_bits admits an exact f64 constant and derives the token literal":
    let c = RustCanonical(
      modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "to_bits_const_f", returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustU64Type(),
      body: @[RustStmt(kind: rskAssign, dest: "_0",
        rvalue: RustRvalue(kind: rrvF64ToBits,
          toBitsOperand: RustOperand(kind: ropConstant,
            value: cast[int64](V138OneBits), ty: rustF64Type()))),
        RustStmt(kind: rskReturn)])
    check validateRustCanonical(c) == rceNone
    let der = rustCanonicalToIr(c)
    check der.ok
    if der.ok:
      check der.body.kind == irLit
      check der.body.litVal == cast[int64](V138OneBits)
      check der.body.typ != nil and der.body.typ.kind == irtBitVec64

  test "from_bits admits an exact u64 constant and derives the token literal":
    let c = RustCanonical(
      modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "from_bits_const_f", returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustF64Type(),
      body: @[RustStmt(kind: rskAssign, dest: "_0",
        rvalue: RustRvalue(kind: rrvF64FromBits,
          fromBitsOperand: RustOperand(kind: ropConstant,
            value: cast[int64](V138OneBits), ty: rustU64Type()))),
        RustStmt(kind: rskReturn)])
    check validateRustCanonical(c) == rceNone
    let der = rustCanonicalToIr(c)
    check der.ok
    if der.ok:
      check der.body.kind == irLit
      check der.body.litVal == cast[int64](V138OneBits)

  test "wrong-sort constants are refused for to_bits / from_bits":
    let cTo = RustCanonical(
      modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "to_bits_bad", returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustU64Type(),
      body: @[RustStmt(kind: rskAssign, dest: "_0",
        rvalue: RustRvalue(kind: rrvF64ToBits,
          toBitsOperand: RustOperand(kind: ropConstant, value: 0,
            ty: rustU64Type()))),
        RustStmt(kind: rskReturn)])
    check validateRustCanonical(cTo) == rceUnsupportedGrammar
    let cFrom = RustCanonical(
      modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "from_bits_bad", returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustF64Type(),
      body: @[RustStmt(kind: rskAssign, dest: "_0",
        rvalue: RustRvalue(kind: rrvF64FromBits,
          fromBitsOperand: RustOperand(kind: ropConstant, value: 0,
            ty: rustF64Type()))),
        RustStmt(kind: rskReturn)])
    check validateRustCanonical(cFrom) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 5o: v1.38 - measured to_bits / from_bits constant arguments
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.38 - measured constant arguments of to_bits / from_bits":

    const V138OneBits = 0x3FF0000000000000'u64  # 1.0

    test "from_bits_const_f lowers to rrvF64FromBits with a u64 constant operand":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::from_bits_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64FromBits:
            saw = true
            check s.rvalue.fromBitsOperand.kind == ropConstant
            check s.rvalue.fromBitsOperand.ty.kind == rtyInt
            check s.rvalue.fromBitsOperand.ty.widthBits == 64
            check s.rvalue.fromBitsOperand.value == cast[int64](V138OneBits)
        check saw
        check rustCanonicalToIr(r.canonical).ok
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone

    test "to_bits_const_f lowers to rrvF64ToBits with an f64 constant operand":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::to_bits_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyInt
        check r.canonical.retType.widthBits == 64
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64ToBits:
            saw = true
            check s.rvalue.toBitsOperand.kind == ropConstant
            check s.rvalue.toBitsOperand.ty.kind == rtyFloat
            check s.rvalue.toBitsOperand.value == cast[int64](V138OneBits)
        check saw
        check rustCanonicalToIr(r.canonical).ok
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone

    test "the committed sidecar declares the two constant-argument specs":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let f64 = @[(name: "x", ty: rustF64Type())]
        for (fn, post, rt) in [
            ("from_bits_const_f", "result == 1.0", rustF64Type()),
            ("to_bits_const_f", "result == 4607182418800017408",
              rustU64Type())]:
          check specs.hasKey("axiom_f64_probe::" & fn)
          check specs["axiom_f64_probe::" & fn]["post"].getStr() == post
          check parseClosedSpecPost(post, f64, rt).ok

    test "INV-4 differential: the two constant-argument subjects agree byte-for-byte":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        for fn in ["from_bits_const_f", "to_bits_const_f"]:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest.len == 64
            check verdict.nimDigest == verdict.leanDigest

# ---------------------------------------------------------------------------
# Suite 4z: v1.38 - closed-template rendering with the constant-argument posts
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.38 - closed-template Lean obligation rendering (to_bits / from_bits constants)":

    test "the two sidecar posts render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for fn in ["from_bits_const_f", "to_bits_const_f"]:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let post = parseClosedSpecPost(
              specs["axiom_f64_probe::" & fn]["post"].getStr(),
              @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
            check post.ok
            if post.ok:
              let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
                post.expr)
              check rend.ok
              check rustTemplateInFamily(rend.leanSource)
              check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6af: v1.38 - real Lean kernel check of the constant-argument artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.38 - real Lean kernel check of the to_bits / from_bits constant obligations":

    proc bitsConstAccepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, fn & ": " & r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "from_bits_const_f honest obligation 'result == 1.0' accepted":
      check bitsConstAccepts("from_bits_const_f", "result == 1.0")

    test "from_bits_const_f negative control: wrong value refused":
      check not bitsConstAccepts("from_bits_const_f", "result == 0.5")

    test "to_bits_const_f honest obligation 'result == 4607182418800017408' accepted":
      check bitsConstAccepts("to_bits_const_f",
        "result == 4607182418800017408")

    test "to_bits_const_f negative control: wrong value refused":
      check not bitsConstAccepts("to_bits_const_f", "result == 0")


# ---------------------------------------------------------------------------
# Suite 3v: v1.39 - exact f64 constant operands of next_up / next_down
# ---------------------------------------------------------------------------

suite "issue #984 v1.39 - exact f64 constant operands of next_up / next_down":

  const V139OneBits = 0x3FF0000000000000'u64  # 1.0

  proc mkNextV139(rv: RustRvalue): RustCanonical =
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustF64Type(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
        RustStmt(kind: rskReturn)
      ])

  test "next_up / next_down admit an exact f64 constant and refuse a non-f64 constant":
    let cst = RustOperand(kind: ropConstant,
      value: cast[int64](V139OneBits), ty: rustF64Type())
    for rv in [RustRvalue(kind: rrvF64NextUp, nextUpOperand: cst),
               RustRvalue(kind: rrvF64NextDown, nextDownOperand: cst)]:
      let c = mkNextV139(rv)
      check validateRustCanonical(c) == rceNone
      check rustCanonicalToIr(c).ok
    let u = RustOperand(kind: ropConstant, value: 0, ty: rustU64Type())
    for rv in [RustRvalue(kind: rrvF64NextUp, nextUpOperand: u),
               RustRvalue(kind: rrvF64NextDown, nextDownOperand: u)]:
      let c = mkNextV139(rv)
      check validateRustCanonical(c) == rceUnsupportedGrammar

  test "next_up(1.0) derives nextUp over the literal token":
    let c = mkNextV139(RustRvalue(kind: rrvF64NextUp,
      nextUpOperand: RustOperand(kind: ropConstant,
        value: cast[int64](V139OneBits), ty: rustF64Type())))
    let der = rustCanonicalToIr(c)
    check der.ok
    if der.ok:
      check der.body.kind == irIf

# ---------------------------------------------------------------------------
# Suite 3w: v1.33-boundary follow-up - abs / neg still refuse constants (v1.39)
# ---------------------------------------------------------------------------

suite "issue #984 v1.39 - abs / neg keep refusing constant operands":

  test "abs and neg admit an exact f64 constant operand; a non-f64 constant is refused (v1.43/v1.44)":
    let cst = RustOperand(kind: ropConstant, value: 0, ty: rustF64Type())
    proc mkAbsNeg(rv: RustRvalue): RustCanonical =
      RustCanonical(
        modulePath: "synth",
        sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "f",
        returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
          RustStmt(kind: rskReturn)
        ])
    check validateRustCanonical(mkAbsNeg(
      RustRvalue(kind: rrvF64Neg, negOperand: cst))) == rceNone
    check validateRustCanonical(mkAbsNeg(
      RustRvalue(kind: rrvF64Abs, absOperand: cst))) == rceNone
    let nonF64 = RustOperand(kind: ropConstant, value: 0, ty: rustU64Type())
    check validateRustCanonical(mkAbsNeg(
      RustRvalue(kind: rrvF64Abs, absOperand: nonF64))) == rceUnsupportedGrammar
    check validateRustCanonical(mkAbsNeg(
      RustRvalue(kind: rrvF64Neg, negOperand: nonF64))) == rceUnsupportedGrammar

# ---------------------------------------------------------------------------
# Suite 5p: v1.39 - measured next_up / next_down constant arguments
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.39 - measured constant arguments of next_up / next_down":

    const V139OneBits = 0x3FF0000000000000'u64  # 1.0

    test "next_up_const_f lowers to rrvF64NextUp with an f64 constant operand":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::next_up_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64NextUp:
            saw = true
            check s.rvalue.nextUpOperand.kind == ropConstant
            check s.rvalue.nextUpOperand.ty.kind == rtyFloat
            check s.rvalue.nextUpOperand.value == cast[int64](V139OneBits)
        check saw
        check rustCanonicalToIr(r.canonical).ok
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone

    test "next_down_const_f lowers to rrvF64NextDown with an f64 constant operand":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::next_down_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64NextDown:
            saw = true
            check s.rvalue.nextDownOperand.kind == ropConstant
            check s.rvalue.nextDownOperand.ty.kind == rtyFloat
            check s.rvalue.nextDownOperand.value == cast[int64](V139OneBits)
        check saw
        check rustCanonicalToIr(r.canonical).ok
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone

    test "the committed sidecar declares the two constant-argument specs":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let f64 = @[(name: "x", ty: rustF64Type())]
        for (fn, post) in [
            ("next_up_const_f", "is_nan(result) || !(result < 1.0)"),
            ("next_down_const_f", "is_nan(result) || !(1.0 < result)")]:
          check specs.hasKey("axiom_f64_probe::" & fn)
          check specs["axiom_f64_probe::" & fn]["post"].getStr() == post
          check parseClosedSpecPost(post, f64, rustF64Type()).ok

    test "INV-4 differential: the two constant-argument subjects agree byte-for-byte":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        for fn in ["next_up_const_f", "next_down_const_f"]:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest.len == 64
            check verdict.nimDigest == verdict.leanDigest

# ---------------------------------------------------------------------------
# Suite 4aa: v1.39 - closed-template rendering with the constant-argument posts
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.39 - closed-template Lean obligation rendering (next_up / next_down constants)":

    test "the two sidecar posts render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for fn in ["next_up_const_f", "next_down_const_f"]:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let post = parseClosedSpecPost(
              specs["axiom_f64_probe::" & fn]["post"].getStr(),
              @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
            check post.ok
            if post.ok:
              let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
                post.expr)
              check rend.ok
              check rustTemplateInFamily(rend.leanSource)
              check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6ag: v1.39 - real Lean kernel check of the constant-argument artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.39 - real Lean kernel check of the next_up / next_down constant obligations":

    proc nextConstAccepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, fn & ": " & r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "next_up_const_f honest obligation accepted":
      check nextConstAccepts("next_up_const_f",
        "is_nan(result) || !(result < 1.0)")

    test "next_up_const_f alternative order form accepted":
      check nextConstAccepts("next_up_const_f",
        "is_nan(result) || (1.0 < result)")

    test "next_down_const_f honest obligation accepted":
      check nextConstAccepts("next_down_const_f",
        "is_nan(result) || !(1.0 < result)")

    test "next_down_const_f alternative order form accepted":
      check nextConstAccepts("next_down_const_f",
        "is_nan(result) || (result < 1.0)")

    test "next_up_const_f negative control: identity claim refused":
      check not nextConstAccepts("next_up_const_f", "result == 1.0")

    test "next_up_const_f negative control: unguarded order claim refused":
      check not nextConstAccepts("next_up_const_f", "!(1.0 < result)")

    test "next_down_const_f negative control: identity claim refused":
      check not nextConstAccepts("next_down_const_f", "result == 1.0")

    test "next_down_const_f negative control: unguarded order claim refused":
      check not nextConstAccepts("next_down_const_f", "!(result < 1.0)")


# ---------------------------------------------------------------------------
# Suite 3x: v1.40 - exact u32/u64 constant integer-to-f64 cast
# ---------------------------------------------------------------------------

suite "issue #984 v1.40 - exact u32/u64 constant integer-to-f64 cast":

  const V140SevenBits = 0x401C000000000000'u64       # 7.0
  const V140U32MaxBits = 0x41EFFFFFFFE00000'u64      # 4294967295.0 (2^32-1)

  test "the exactness helper maps exact integers and refuses rounded ones":
    check f64ExactBitsFromUnsigned(0'u64) == (true, 0'u64)
    check f64ExactBitsFromUnsigned(7'u64) == (true, V140SevenBits)
    check f64ExactBitsFromUnsigned(4294967295'u64) == (true, V140U32MaxBits)
    check f64ExactBitsFromUnsigned(9007199254740992'u64) ==
      (true, 0x4340000000000000'u64)   # 2^53 is exact
    check f64ExactBitsFromUnsigned(9007199254740993'u64)[0] == false  # 2^53+1 rounds
    check f64ExactBitsFromUnsigned(18446744073709551615'u64)[0] == false

# ---------------------------------------------------------------------------
# Suite 5q: v1.40 - measured integer-to-f64 cast constants through the producer
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.40 - measured exact integer-to-f64 cast constants":

    const V140SevenBits = 0x401C000000000000'u64
    const V140U32MaxBits = 0x41EFFFFFFFE00000'u64

    proc castFnStatement(g: LlbcFile; fnName: string): JsonNode =
      let fds = g.root["translated"]["fun_decls"]
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == fnName:
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("UnaryOp"):
                return rv
      nil

    test "u64_to_f64_const_f lowers to the canonical f64 literal 7.0":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::u64_to_f64_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvUse and
              s.rvalue.operand.kind == ropConstant:
            saw = true
            check s.rvalue.operand.ty.kind == rtyFloat
            check s.rvalue.operand.value == cast[int64](V140SevenBits)
        check saw
        check rustCanonicalToIr(r.canonical).ok
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone

    test "u32_to_f64_const_f lowers to the canonical f64 literal 4294967295.0":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::u32_to_f64_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvUse and
              s.rvalue.operand.kind == ropConstant:
            saw = true
            check s.rvalue.operand.ty.kind == rtyFloat
            check s.rvalue.operand.value == cast[int64](V140U32MaxBits)
        check saw
        check rustCanonicalToIr(r.canonical).ok

    test "a non-constant cast operand stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let rv = castFnStatement(g, "u64_to_f64_const_f")
      check not rv.isNil
      rv["UnaryOp"].elems[1] = %* {"Copy": {"kind": {"Local": 1},
        "ty": {"Deduplicated": 2}}}
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::u64_to_f64_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("UnaryOp Cast outside the closed v1 grammar")
      check r.reason.contains("operand kind is not an exact constant")

    test "a rounded integer constant stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let rv = castFnStatement(g, "u64_to_f64_const_f")
      check not rv.isNil
      rv["UnaryOp"].elems[1]["Const"]["Value"].elems[1].elems[0] =
        %* {"Integer": {"Unsigned": ["U64", "9007199254740993"]}}
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::u64_to_f64_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("not exactly representable in binary64")

    test "a signed integer cast source stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let rv = castFnStatement(g, "u64_to_f64_const_f")
      check not rv.isNil
      rv["UnaryOp"].elems[0]["Cast"]["Scalar"].elems[0] =
        %* {"Integer": {"Signed": "I64"}}
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::u64_to_f64_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("source type is not u32/u64")

    test "a non-f64 cast destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let rv = castFnStatement(g, "u64_to_f64_const_f")
      check not rv.isNil
      rv["UnaryOp"].elems[0]["Cast"]["Scalar"].elems[1] = %* {"Float": "F32"}
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::u64_to_f64_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination type is not f64")

    test "the committed sidecar declares the two cast constant specs":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let f64 = @[(name: "x", ty: rustU64Type())]
        for (fn, post) in [
            ("u64_to_f64_const_f", "result == 7.0"),
            ("u32_to_f64_const_f", "result == 4294967295.0")]:
          check specs.hasKey("axiom_f64_probe::" & fn)
          check specs["axiom_f64_probe::" & fn]["post"].getStr() == post
          check parseClosedSpecPost(post, f64, rustF64Type()).ok

    test "INV-4 differential: the two cast subjects agree byte-for-byte":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        for fn in ["u64_to_f64_const_f", "u32_to_f64_const_f"]:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest.len == 64
            check verdict.nimDigest == verdict.leanDigest

# ---------------------------------------------------------------------------
# Suite 4ab: v1.40 - closed-template rendering with the cast constant posts
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.40 - closed-template Lean obligation rendering (integer-to-f64 cast constants)":

    test "the two sidecar posts render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for fn in ["u64_to_f64_const_f", "u32_to_f64_const_f"]:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let post = parseClosedSpecPost(
              specs["axiom_f64_probe::" & fn]["post"].getStr(),
              @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
            check post.ok
            if post.ok:
              let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
                post.expr)
              check rend.ok
              check rustTemplateInFamily(rend.leanSource)
              check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6ah: v1.40 - real Lean kernel check of the cast constant artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.40 - real Lean kernel check of the integer-to-f64 cast constant obligations":

    proc castConstAccepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, fn & ": " & r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "u64_to_f64_const_f honest obligation 'result == 7.0' accepted":
      check castConstAccepts("u64_to_f64_const_f", "result == 7.0")

    test "u64_to_f64_const_f guard form accepted":
      check castConstAccepts("u64_to_f64_const_f",
        "is_nan(result) || result == 7.0")

    test "u64_to_f64_const_f negative control: wrong value refused":
      check not castConstAccepts("u64_to_f64_const_f", "result == 8.0")

    test "u32_to_f64_const_f honest obligation 'result == 4294967295.0' accepted":
      check castConstAccepts("u32_to_f64_const_f", "result == 4294967295.0")

    test "u32_to_f64_const_f negative control: rounded value refused":
      check not castConstAccepts("u32_to_f64_const_f", "result == 4294967294.0")

    test "u32_to_f64_const_f negative control: zero claim refused":
      check not castConstAccepts("u32_to_f64_const_f", "result == 0.0")


# ---------------------------------------------------------------------------
# Suite 3y: v1.41 - exact f64 constant float-to-u32/u64 cast
# ---------------------------------------------------------------------------

suite "issue #984 v1.41 - exact f64 constant float-to-u32/u64 cast":

  const V141SevenBits = 0x401C000000000000'u64        # 7.0
  const V141U32MaxBits = 0x41EFFFFFFFE00000'u64       # 4294967295.0 (2^32-1)
  const V141TwoPow32 = 0x41F0000000000000'u64         # 2^32
  const V141TwoPow63 = 0x43E0000000000000'u64         # 2^63
  const V141TwoPow64 = 0x43F0000000000000'u64         # 2^64

  test "the exactness helper maps exact constants and refuses the rest":
    check f64BitsToExactUnsigned(0'u64, 64) == (true, 0'u64)
    check f64BitsToExactUnsigned(0x8000000000000000'u64, 64) == (true, 0'u64)
    check f64BitsToExactUnsigned(V141SevenBits, 32) == (true, 7'u64)
    check f64BitsToExactUnsigned(V141SevenBits, 64) == (true, 7'u64)
    check f64BitsToExactUnsigned(V141U32MaxBits, 64) == (true, 4294967295'u64)
    check f64BitsToExactUnsigned(V141U32MaxBits, 32) == (true, 4294967295'u64)
    check f64BitsToExactUnsigned(V141TwoPow32, 32)[0] == false
    check f64BitsToExactUnsigned(V141TwoPow63, 64) == (true, 0x8000000000000000'u64)
    check f64BitsToExactUnsigned(V141TwoPow64, 64)[0] == false
    check f64BitsToExactUnsigned(0x3FF8000000000000'u64, 64)[0] == false  # 1.5
    check f64BitsToExactUnsigned(0x3FE0000000000000'u64, 64)[0] == false  # 0.5
    check f64BitsToExactUnsigned(0xBFF0000000000000'u64, 64)[0] == false  # -1.0
    check f64BitsToExactUnsigned(0x7FF0000000000000'u64, 64)[0] == false  # +inf
    check f64BitsToExactUnsigned(0x7FF8000000000000'u64, 64)[0] == false  # NaN
    check f64BitsToExactUnsigned(0x0000000000000001'u64, 64)[0] == false  # subnormal

# ---------------------------------------------------------------------------
# Suite 5r: v1.41 - measured float-to-integer cast constants through the producer
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.41 - measured exact float-to-integer cast constants":

    proc f2iCastStatement(g: LlbcFile; fnName: string): JsonNode =
      let fds = g.root["translated"]["fun_decls"]
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == fnName:
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("UnaryOp"):
                return rv
      nil

    test "f64_to_u32_const_f lowers to the canonical u32 literal 7":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::f64_to_u32_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyInt
        check r.canonical.retType.widthBits == 32
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvUse and
              s.rvalue.operand.kind == ropConstant:
            saw = true
            check s.rvalue.operand.ty.kind == rtyInt
            check s.rvalue.operand.ty.widthBits == 32
            check s.rvalue.operand.value == 7
        check saw
        check rustCanonicalToIr(r.canonical).ok
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone

    test "f64_to_u64_const_f lowers to the canonical u64 literal 4294967295":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::f64_to_u64_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyInt
        check r.canonical.retType.widthBits == 64
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvUse and
              s.rvalue.operand.kind == ropConstant:
            saw = true
            check s.rvalue.operand.ty.kind == rtyInt
            check s.rvalue.operand.ty.widthBits == 64
            check s.rvalue.operand.value == 4294967295
        check saw
        check rustCanonicalToIr(r.canonical).ok

    test "a u64 constant in the high half rides the u64-domain literal form":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let rv = f2iCastStatement(g, "f64_to_u64_const_f")
      check not rv.isNil
      rv["UnaryOp"].elems[1]["Const"]["Value"].elems[1].elems[0]["Float"]["value"] =
        %* "9223372036854775808"
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::f64_to_u64_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.operand.kind == ropConstant:
            saw = true
            check s.rvalue.operand.valueU64 == 0x8000000000000000'u64
        check saw

    test "f64_to_u32_param_f stays fail-closed (place operand)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::f64_to_u32_param_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("UnaryOp Cast outside the closed v1 grammar")
      check r.reason.contains("operand kind is not an exact constant")

    test "a fractional float constant stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let rv = f2iCastStatement(g, "f64_to_u32_const_f")
      check not rv.isNil
      rv["UnaryOp"].elems[1]["Const"]["Value"].elems[1].elems[0]["Float"]["value"] =
        %* "7.5"
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::f64_to_u32_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("not an exact in-range non-negative integer")

    test "a negative float constant stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let rv = f2iCastStatement(g, "f64_to_u32_const_f")
      check not rv.isNil
      rv["UnaryOp"].elems[1]["Const"]["Value"].elems[1].elems[0]["Float"]["value"] =
        %* "-7"
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::f64_to_u32_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("not an exact in-range non-negative integer")

    test "an out-of-range float constant stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let rv = f2iCastStatement(g, "f64_to_u32_const_f")
      check not rv.isNil
      rv["UnaryOp"].elems[1]["Const"]["Value"].elems[1].elems[0]["Float"]["value"] =
        %* "4294967296"
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::f64_to_u32_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("not an exact in-range non-negative integer")

    test "a non-u32/u64 destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let rv = f2iCastStatement(g, "f64_to_u32_const_f")
      check not rv.isNil
      rv["UnaryOp"].elems[0]["Cast"]["Scalar"].elems[1] = %* {"Integer": {"Signed": "I64"}}
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::f64_to_u32_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination type is not u32/u64")

    test "a non-f64 cast source stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let rv = f2iCastStatement(g, "f64_to_u32_const_f")
      check not rv.isNil
      rv["UnaryOp"].elems[0]["Cast"]["Scalar"].elems[0] = %* {"Float": "F32"}
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::f64_to_u32_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("source type is not u64/u32/f64")

    test "the committed sidecar declares the two float-to-integer cast specs":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let f64p = @[(name: "x", ty: rustF64Type())]
        for (fn, post, retTy) in [
            ("f64_to_u32_const_f", "result == 7", rustU32Type()),
            ("f64_to_u64_const_f", "result == 4294967295", rustU64Type())]:
          check specs.hasKey("axiom_f64_probe::" & fn)
          check specs["axiom_f64_probe::" & fn]["post"].getStr() == post
          check parseClosedSpecPost(post, f64p, retTy).ok

    test "INV-4 differential: the two float-to-integer cast subjects agree":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        for fn in ["f64_to_u32_const_f", "f64_to_u64_const_f"]:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest.len == 64
            check verdict.nimDigest == verdict.leanDigest

# ---------------------------------------------------------------------------
# Suite 4ac: v1.41 - closed-template rendering with the float-to-integer cast posts
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.41 - closed-template Lean obligation rendering (float-to-integer cast constants)":

    test "the two sidecar posts render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for fn in ["f64_to_u32_const_f", "f64_to_u64_const_f"]:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let post = parseClosedSpecPost(
              specs["axiom_f64_probe::" & fn]["post"].getStr(),
              @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
            check post.ok
            if post.ok:
              let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
                post.expr)
              check rend.ok
              check rustTemplateInFamily(rend.leanSource)
              check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6ai: v1.41 - real Lean kernel check of the float-to-integer cast artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.41 - real Lean kernel check of the float-to-integer cast constant obligations":

    proc f2iConstAccepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, fn & ": " & r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "f64_to_u32_const_f honest obligation 'result == 7' accepted":
      check f2iConstAccepts("f64_to_u32_const_f", "result == 7")

    test "f64_to_u32_const_f negative control: wrong value refused":
      check not f2iConstAccepts("f64_to_u32_const_f", "result == 8")

    test "f64_to_u64_const_f honest obligation 'result == 4294967295' accepted":
      check f2iConstAccepts("f64_to_u64_const_f", "result == 4294967295")

    test "f64_to_u64_const_f negative control: wrong value refused":
      check not f2iConstAccepts("f64_to_u64_const_f", "result == 4294967294")

    test "f64_to_u64_const_f negative control: zero claim refused":
      check not f2iConstAccepts("f64_to_u64_const_f", "result == 0")


# ---------------------------------------------------------------------------
# Suite 3z: v1.42 - straight-line Borrowck FakeRead placeholder
# ---------------------------------------------------------------------------

suite "issue #984 v1.42 - straight-line Borrowck FakeRead placeholder":

  test "canonical shape of a validated place and the BoolNot result is unchanged":
    # The v1.42 statement emits NO canonical statement: the canonical of
    # not_local_f is exactly the v1.34 straight-line rrvBoolNot chain.
    let c = RustCanonical(
      modulePath: "synth",
      sourceIdentity: "src/lib.rs:1:0-1:1",
      funcName: "not_local_f",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "x", ty: rustF64Type())],
      retType: rustBoolType(),
      body: @[
        RustStmt(kind: rskAssign, dest: "_3", rvalue: RustRvalue(kind: rrvUse,
          operand: RustOperand(kind: ropCopy, place: "x"))),
        RustStmt(kind: rskAssign, dest: "b", rvalue: RustRvalue(kind: rrvIsFinite,
          finiteOperand: RustOperand(kind: ropCopy, place: "_3"))),
        RustStmt(kind: rskAssign, dest: "_4", rvalue: RustRvalue(kind: rrvUse,
          operand: RustOperand(kind: ropCopy, place: "b"))),
        RustStmt(kind: rskAssign, dest: "_0", rvalue: RustRvalue(kind: rrvBoolNot,
          notOperand: RustOperand(kind: ropMove, place: "_4"))),
        RustStmt(kind: rskReturn)])
    check validateRustCanonical(c) == rceNone
    check rustCanonicalToIr(c).ok
    let w = serializeCanonicalWire(c)
    check w.ok
    let dec = deserializeCanonicalWire(w.bytes)
    check dec.ok
    if dec.ok:
      check validateRustCanonical(dec.canonical) == rceNone

# ---------------------------------------------------------------------------
# Suite 5s: v1.42 - measured Borrowck FakeRead placeholder through the producer
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.42 - measured straight-line Borrowck FakeRead placeholder":

    proc borrowckStatement(g: LlbcFile; fnName: string): JsonNode =
      let fds = g.root["translated"]["fun_decls"]
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == fnName:
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Borrowck"):
              return st[j]
      nil

    test "not_local_f lowers to the canonical rrvBoolNot chain without a Borrowck statement":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::not_local_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyBool
        var sawIsFinite = false
        var sawNot = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvIsFinite:
            sawIsFinite = true
          if s.kind == rskAssign and s.rvalue.kind == rrvBoolNot:
            sawNot = true
        check sawIsFinite
        check sawNot
        check rustCanonicalToIr(r.canonical).ok
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone

    test "a Borrowck variant other than FakeRead stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let st = borrowckStatement(g, "not_local_f")
      check not st.isNil
      st["kind"]["Borrowck"] = %* {"Fake": {"kind": {"Local": 2},
        "ty": {"Deduplicated": 1}}}
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::not_local_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("statement kind 'Borrowck' outside the closed v1 grammar")
      check r.reason.contains("FakeRead")

    test "a projection place in FakeRead stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let st = borrowckStatement(g, "not_local_f")
      check not st.isNil
      st["kind"]["Borrowck"]["FakeRead"]["kind"] = %* {"Projection": [
        {"kind": {"Local": 2}, "ty": {"Deduplicated": 1}},
        {"Field": [newJNull(), 0]}]}
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::not_local_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("place is not a plain local")

    test "a missing FakeRead type annotation stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let st = borrowckStatement(g, "not_local_f")
      check not st.isNil
      st["kind"]["Borrowck"]["FakeRead"].delete("ty")
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::not_local_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("without a type annotation")

    test "an unknown local index stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let st = borrowckStatement(g, "not_local_f")
      check not st.isNil
      st["kind"]["Borrowck"]["FakeRead"]["kind"]["Local"] = %* 99
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::not_local_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("unknown local index")

    test "the committed sidecar declares the not_local_f spec":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::not_local_f")
        check specs["axiom_f64_probe::not_local_f"]["post"].getStr() ==
          "result == !is_finite(x)"
        check parseClosedSpecPost("result == !is_finite(x)",
          @[(name: "x", ty: rustF64Type())], rustBoolType()).ok

    test "INV-4 differential: not_local_f agrees byte-for-byte":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::not_local_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

# ---------------------------------------------------------------------------
# Suite 4ad: v1.42 - closed-template rendering with the not_local_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.42 - closed-template Lean obligation rendering (Borrowck FakeRead)":

    test "the not_local_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::not_local_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::not_local_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6aj: v1.42 - real Lean kernel check of the not_local_f artifact
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.42 - real Lean kernel check of the Borrowck FakeRead obligation":

    proc notLocalAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::not_local_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "not_local_f honest obligation 'result == !is_finite(x)' accepted":
      check notLocalAccepts("result == !is_finite(x)")

    test "not_local_f alternative 'result == (is_nan(x) || is_infinite(x))' accepted":
      check notLocalAccepts("result == (is_nan(x) || is_infinite(x))")

    test "not_local_f negative control: un-negated predicate refused":
      check not notLocalAccepts("result == is_finite(x)")

    test "not_local_f negative control: always-true claim refused":
      check not notLocalAccepts("result == true")


# ---------------------------------------------------------------------------
# Suite 5t: v1.43 - measured exact f64 constant argument of abs
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.43 - measured exact f64 constant argument of abs":

    const V143OneHalfBits = 0x3FF8000000000000'u64      # 1.5
    const V143NegOneHalfBits = 0xBFF8000000000000'u64   # -1.5

    proc absCallArg(g: LlbcFile; fnName: string): JsonNode =
      let fds = g.root["translated"]["fun_decls"]
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == fnName:
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              return k["Call"]["call"]["args"].elems[0]
      nil

    test "abs_neg_const_f lowers to rrvF64Abs with the exact f64 constant -1.5":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::abs_neg_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64Abs:
            saw = true
            check s.rvalue.absOperand.kind == ropConstant
            check s.rvalue.absOperand.ty.kind == rtyFloat
            check s.rvalue.absOperand.valueU64 == V143NegOneHalfBits
        check saw
        check rustCanonicalToIr(r.canonical).ok
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone

    test "abs_const_recv_f lowers to rrvF64Abs(1.5) then the float neg":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::abs_const_recv_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        var sawAbs = false
        var sawNeg = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64Abs:
            sawAbs = true
            check s.rvalue.absOperand.kind == ropConstant
            check s.rvalue.absOperand.ty.kind == rtyFloat
            check cast[uint64](s.rvalue.absOperand.value) == V143OneHalfBits
          if s.kind == rskAssign and s.rvalue.kind == rrvF64Neg:
            sawNeg = true
        check sawAbs
        check sawNeg
        check rustCanonicalToIr(r.canonical).ok

    test "a non-f64 constant argument of abs stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let arg = absCallArg(g, "abs_neg_const_f")
      check not arg.isNil
      check arg.hasKey("Const") and arg["Const"].hasKey("Deduplicated")
      let constId = arg["Const"]["Deduplicated"].getInt()
      proc retype(n: JsonNode): bool =
        if n.kind == JObject:
          if n.fields.len == 1 and n.hasKey("Value"):
            let v = n["Value"]
            if v.kind == JArray and v.elems.len == 2 and
                v.elems[0].kind == JInt and v.elems[0].getInt() == constId and
                v.elems[1].kind == JArray and v.elems[1].elems.len == 2:
              v.elems[1].elems[0] = %* {"Bool": true}
              v.elems[1].elems[1] = %* {"Deduplicated": 1}
              return true
          for _, c in n.fields:
            if retype(c): return true
        elif n.kind == JArray:
          for c in n.elems:
            if retype(c): return true
        false
      check retype(g.root)
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_neg_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a parameter argument of abs still lowers to rrvF64Abs(place)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_f")
      check r.ok
      if r.ok:
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64Abs:
            saw = true
            check s.rvalue.absOperand.kind in {ropCopy, ropMove}
        check saw

    test "the committed sidecar declares the abs_neg_const_f spec":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::abs_neg_const_f")
        check specs["axiom_f64_probe::abs_neg_const_f"]["post"].getStr() ==
          "result == 1.5"
        check parseClosedSpecPost("result == 1.5",
          @[(name: "x", ty: rustF64Type())], rustF64Type()).ok

    test "INV-4 differential: the two abs constant subjects agree byte-for-byte":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        for fn in ["abs_neg_const_f", "abs_const_recv_f"]:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest.len == 64
            check verdict.nimDigest == verdict.leanDigest

# ---------------------------------------------------------------------------
# Suite 4ae: v1.43 - closed-template rendering with the abs constant post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.43 - closed-template Lean obligation rendering (abs constant argument)":

    test "the abs_neg_const_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_neg_const_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::abs_neg_const_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6ak: v1.43 - real Lean kernel check of the abs constant artifact
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.43 - real Lean kernel check of the abs constant argument obligation":

    proc absConstAccepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, fn & ": " & r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "abs_neg_const_f honest obligation 'result == 1.5' accepted":
      check absConstAccepts("abs_neg_const_f", "result == 1.5")

    test "abs_neg_const_f guard form accepted":
      check absConstAccepts("abs_neg_const_f",
        "is_nan(result) || result == 1.5")

    test "abs_neg_const_f negative control: the signed value is refused":
      check not absConstAccepts("abs_neg_const_f", "result == -1.5")

    test "abs_neg_const_f negative control: another value is refused":
      check not absConstAccepts("abs_neg_const_f", "result == 0.5")


# ---------------------------------------------------------------------------
# Suite 5u: v1.44 - measured Neg trait-method intrinsic neg
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.44 - measured Neg trait-method intrinsic neg":

    const V144HalfBits = 0x3FE0000000000000'u64        # 0.5
    const V144NegHalfBits = 0xBFE0000000000000'u64     # -0.5

    proc negCallArg(g: LlbcFile; fnName: string): JsonNode =
      let fds = g.root["translated"]["fun_decls"]
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == fnName:
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              return k["Call"]["call"]["args"].elems[0]
      nil

    test "neg_call_f lowers to rrvF64Neg with the place operand":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_call_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64Neg:
            saw = true
            check s.rvalue.negOperand.kind in {ropCopy, ropMove}
        check saw
        check rustCanonicalToIr(r.canonical).ok
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone

    test "neg_call_const_f lowers to rrvF64Neg with the exact f64 constant 0.5":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::neg_call_const_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvF64Neg:
            saw = true
            check s.rvalue.negOperand.kind == ropConstant
            check s.rvalue.negOperand.ty.kind == rtyFloat
            check cast[uint64](s.rvalue.negOperand.value) == V144HalfBits
        check saw
        check rustCanonicalToIr(r.canonical).ok

    test "a non-f64 constant argument of neg stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let arg = negCallArg(g, "neg_call_const_f")
      check not arg.isNil
      check arg.hasKey("Const") and arg["Const"].hasKey("Deduplicated")
      let constId = arg["Const"]["Deduplicated"].getInt()
      proc retype(n: JsonNode): bool =
        if n.kind == JObject:
          if n.fields.len == 1 and n.hasKey("Value"):
            let v = n["Value"]
            if v.kind == JArray and v.elems.len == 2 and
                v.elems[0].kind == JInt and v.elems[0].getInt() == constId and
                v.elems[1].kind == JArray and v.elems[1].elems.len == 2:
              v.elems[1].elems[0] = %* {"Bool": true}
              v.elems[1].elems[1] = %* {"Deduplicated": 1}
              return true
          for _, c in n.fields:
            if retype(c): return true
        elif n.kind == JArray:
          for c in n.elems:
            if retype(c): return true
        false
      check retype(g.root)
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::neg_call_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated callee name other than neg stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 5 and nm[4].hasKey("Ident") and
            nm[4]["Ident"][0].getStr() == "neg":
          nm[4]["Ident"].elems[0] = %* "neg_other"
          mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::neg_call_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("statement kind 'Call' outside the closed v1 grammar")

    test "a non-f64 Self type in the Neg trait impl stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      # replace the Self-only trait reference type with a u64 Self type
      let tr = g.root["translated"]
      var mutated = false
      for i in 0 ..< tr["trait_impls"].len:
        let ti = tr["trait_impls"][i]
        let it = ti["impl_trait"]
        if it.kind == JObject and it.hasKey("generics"):
          let tys = it["generics"]["types"]
          if tys.kind == JArray and tys.elems.len == 1:
            # point the Self type reference at a scalar u64 type defined inline
            tys.elems[0] = %* {"Value": [9999, {"Scalar": {"Integer": {"Unsigned": "U64"}}}]}
            mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::neg_call_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar

    test "the committed sidecar declares the two neg trait-method specs":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::neg_call_f")
        check specs["axiom_f64_probe::neg_call_f"]["post"].getStr() ==
          "is_nan(x) || result == neg(x)"
        check specs.hasKey("axiom_f64_probe::neg_call_const_f")
        check specs["axiom_f64_probe::neg_call_const_f"]["post"].getStr() ==
          "result == -0.5"
        check parseClosedSpecPost("is_nan(x) || result == neg(x)",
          @[(name: "x", ty: rustF64Type())], rustF64Type()).ok
        check parseClosedSpecPost("result == -0.5",
          @[(name: "x", ty: rustF64Type())], rustF64Type()).ok

    test "INV-4 differential: the two neg trait-method subjects agree byte-for-byte":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        for fn in ["neg_call_f", "neg_call_const_f"]:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest.len == 64
            check verdict.nimDigest == verdict.leanDigest

# ---------------------------------------------------------------------------
# Suite 4af: v1.44 - closed-template rendering with the neg trait-method posts
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.44 - closed-template Lean obligation rendering (Neg trait-method intrinsic)":

    test "the two sidecar posts render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for fn in ["neg_call_f", "neg_call_const_f"]:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let post = parseClosedSpecPost(
              specs["axiom_f64_probe::" & fn]["post"].getStr(),
              @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
            check post.ok
            if post.ok:
              let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
                post.expr)
              check rend.ok
              check rustTemplateInFamily(rend.leanSource)
              check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6al: v1.44 - real Lean kernel check of the Neg trait-method artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.44 - real Lean kernel check of the Neg trait-method intrinsic obligations":

    proc negCallAccepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, fn & ": " & r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "neg_call_f honest obligation 'is_nan(x) || result == neg(x)' accepted":
      check negCallAccepts("neg_call_f", "is_nan(x) || result == neg(x)")

    test "neg_call_f negative control: identity claim refused":
      check not negCallAccepts("neg_call_f", "result == x")

    test "neg_call_const_f honest obligation 'result == -0.5' accepted":
      check negCallAccepts("neg_call_const_f", "result == -0.5")

    test "neg_call_const_f guard form accepted":
      check negCallAccepts("neg_call_const_f",
        "is_nan(result) || result == -0.5")

    test "neg_call_const_f negative control: positive value refused":
      check not negCallAccepts("neg_call_const_f", "result == 0.5")


# ---------------------------------------------------------------------------
# Suite 3v: v1.45 - closed spec grammar to_bits(x) / from_bits(x) term calls
# ---------------------------------------------------------------------------

suite "issue #984 v1.45 - closed spec grammar to_bits(x) / from_bits(x) term calls":

  let envX = @[(name: "x", ty: rustF64Type())]
  let envU = @[(name: "x", ty: rustU64Type())]
  let envU32 = @[(name: "x", ty: rustU32Type())]
  let f64 = rustF64Type()
  let u64 = rustU64Type()
  let u32 = rustU32Type()

  test "to_bits(x) parses with sort u64, isProp false and the identity token":
    let x = irVar("x", irTypeBitVec64())
    let r = parseClosedSpecPost("to_bits(x)", envX, u64)
    check r.ok
    if r.ok:
      check r.sort.kind == rtyInt
      check r.sort.widthBits == 64
      check not r.isProp
      check canonicalizePredicate(r.expr) == canonicalizePredicate(x)

  test "from_bits(x) parses with sort f64, isProp false and the identity token":
    let x = irVar("x", irTypeBitVec64())
    let r = parseClosedSpecPost("from_bits(x)", envU, f64)
    check r.ok
    if r.ok:
      check r.sort.kind == rtyFloat
      check not r.isProp
      check canonicalizePredicate(r.expr) == canonicalizePredicate(x)

  test "the conversion term calls compose with equality, ordering and predicates":
    check parseClosedSpecPost("result == to_bits(x)", envX, u64).ok
    check parseClosedSpecPost("is_nan(x) || from_bits(result) == x", envX, u64).ok
    check parseClosedSpecPost("result == from_bits(x)", envU, f64).ok
    check parseClosedSpecPost("is_nan(result) || result == from_bits(x)",
      envU, f64).ok
    check parseClosedSpecPost("to_bits(result) == x", envU, f64).ok
    check parseClosedSpecPost("from_bits(to_bits(x)) == x", envX, u64).ok
    check parseClosedSpecPost("to_bits(from_bits(x)) == x", envU, f64).ok
    check parseClosedSpecPost("result == to_bits(x) + 1", envX, u64).ok
    check parseClosedSpecPost("is_nan(from_bits(to_bits(x)))", envX, u64).ok
    check parseClosedSpecPost("is_nan(x) || from_bits(to_bits(x)) == x",
      envX, u64).ok

  test "the conversion term calls nest and the outer sort drives composition":
    # to_bits(from_bits(x)) is a u64 term (composes with u64 equality)
    check parseClosedSpecPost("to_bits(from_bits(x)) == x", envU, f64).ok
    # from_bits(to_bits(x)) is an f64 term (composes with f64 equality)
    check parseClosedSpecPost("from_bits(to_bits(x)) == x", envX, u64).ok
    # the sort mismatch in the other direction fails closed
    check not parseClosedSpecPost("result == from_bits(to_bits(x))",
      envX, u64).ok
    check not parseClosedSpecPost("result == to_bits(from_bits(x))",
      envU, f64).ok

  test "wrong-sort arguments fail closed":
    check not parseClosedSpecPost("to_bits(1)", envX, u64).ok
    check not parseClosedSpecPost("to_bits(true)", envX, u64).ok
    check not parseClosedSpecPost("to_bits(x)", envU, u64).ok
    check not parseClosedSpecPost("to_bits(x)", envU32, u64).ok
    check not parseClosedSpecPost("from_bits(1.0)", envX, f64).ok
    check not parseClosedSpecPost("from_bits(true)", envU, f64).ok
    check not parseClosedSpecPost("from_bits(x)", envX, f64).ok
    check not parseClosedSpecPost("from_bits(x)", envU32, f64).ok

  test "wrong arity, missing ')' and bare names fail closed":
    check not parseClosedSpecPost("to_bits()", envX, u64).ok
    check not parseClosedSpecPost("to_bits(x, x)", envX, u64).ok
    check not parseClosedSpecPost("from_bits()", envU, f64).ok
    check not parseClosedSpecPost("from_bits(x, x)", envU, f64).ok
    check not parseClosedSpecPost("to_bits(x", envX, u64).ok
    check not parseClosedSpecPost("from_bits(x", envU, f64).ok
    check not parseClosedSpecPost("to_bits", envX, u64).ok
    check not parseClosedSpecPost("result == to_bits", envX, u64).ok
    check not parseClosedSpecPost("from_bits", envU, f64).ok
    check not parseClosedSpecPost("result == from_bits", envU, f64).ok
    check not parseClosedSpecPost("to_bits2(x)", envX, u64).ok
    check not parseClosedSpecPost("from_bits2(x)", envU, f64).ok

# ---------------------------------------------------------------------------
# Suite 4y: v1.45 - sidecar posts and closed-template rendering
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.45 - sidecar conversion term-call posts and closed-template rendering":

    test "the committed sidecar now states the two conversion term-call posts":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      check fileExists(specsPath)
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for (fn, post) in [
            ("to_bits_f", "result == to_bits(x)"),
            ("from_bits_f", "is_nan(result) || result == from_bits(x)")]:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          check specs.hasKey("axiom_f64_probe::" & fn)
          check specs["axiom_f64_probe::" & fn]["post"].getStr() == post
          if r.ok:
            let p = parseClosedSpecPost(post,
              @[(name: "x", ty: r.canonical.params[0].ty)],
              r.canonical.retType)
            check p.ok
            if p.ok:
              let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
                p.expr)
              check rend.ok
              check rustTemplateInFamily(rend.leanSource)
              check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 6am: v1.45 - real Lean kernel check of the conversion term-call posts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.45 - real Lean kernel check of the conversion term-call obligations":

    proc convAccepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, fn & ": " & r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "to_bits_f honest obligation 'result == to_bits(x)' accepted":
      check convAccepts("to_bits_f", "result == to_bits(x)")

    test "to_bits_f negative control: shifted pattern refused":
      check not convAccepts("to_bits_f", "result == to_bits(x) + 1")

    test "to_bits_f negative control: zero pattern refused":
      check not convAccepts("to_bits_f", "result == 0")

    test "to_bits_f composed obligation 'is_nan(x) || from_bits(result) == x' accepted":
      check convAccepts("to_bits_f", "is_nan(x) || from_bits(result) == x")

    test "to_bits_f negative control: unguarded 'from_bits(result) == x' refused":
      check not convAccepts("to_bits_f", "from_bits(result) == x")

    test "from_bits_f honest obligation 'is_nan(result) || result == from_bits(x)' accepted":
      check convAccepts("from_bits_f",
        "is_nan(result) || result == from_bits(x)")

    test "from_bits_f composed obligation 'to_bits(result) == x' accepted":
      check convAccepts("from_bits_f", "to_bits(result) == x")

    test "from_bits_f negative control: 'to_bits(result) == 0' refused":
      check not convAccepts("from_bits_f", "to_bits(result) == 0")

    test "from_bits_f negative control: unguarded IEEE comparison refused":
      # from_bits(x) == x is false on NaN patterns (IEEE equality)
      check not convAccepts("from_bits_f", "result == from_bits(x)")


# ---------------------------------------------------------------------------
# Suite 7a: v1.46 - measured f64 ordering inside a collapsed expression tree
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.46 - measured f64 Lt inside a collapsed expression tree":

    test "pick_lt_half_f lowers to rrvExpr with an f64 Lt comparison":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::pick_lt_half_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        var sawExpr = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte:
            sawExpr = true
            let c = s.rvalue.expr.cond
            check c.kind == rexBinaryOp
            check c.form == rboLt
        check sawExpr
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone

    test "INV-4 differential: pick_lt_half_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::pick_lt_half_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the pick_lt_half_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::pick_lt_half_f")
        check specs["axiom_f64_probe::pick_lt_half_f"]["post"].getStr() ==
          "result == 0.5 || result == 1.5"

# ---------------------------------------------------------------------------
# Suite 7b: v1.46 - closed-template rendering with the pick_lt_half_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.46 - closed-template Lean obligation rendering (collapsed f64 Lt)":

    test "the pick_lt_half_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::pick_lt_half_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::pick_lt_half_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7c: v1.46 - real Lean kernel check of the collapsed f64 Lt artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.46 - real Lean kernel check of the collapsed f64 Lt obligations":

    proc pickLtAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::pick_lt_half_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "pick_lt_half_f honest obligation 'result == 0.5 || result == 1.5' accepted":
      check pickLtAccepts("result == 0.5 || result == 1.5")

    test "pick_lt_half_f guarded branch form accepted":
      check pickLtAccepts("is_nan(x) || x < 0.5 || result == 1.5")
      check pickLtAccepts("is_nan(x) || !(x < 0.5) || result == 0.5")

    test "pick_lt_half_f negative control: single value refused":
      check not pickLtAccepts("result == 0.5")
      check not pickLtAccepts("result == 1.5")

    test "pick_lt_half_f negative control: crossed branch claim refused":
      check not pickLtAccepts("is_nan(x) || x < 0.5 || result == 0.5")


# ---------------------------------------------------------------------------
# Suite 7d: v1.47 - measured f64 Le/Gt/Ge/Ne inside a collapsed expression tree
# ---------------------------------------------------------------------------

const V147PickFunctions = [
  ("pick_le_half_f", rboLe, "result == 0.5 || result == 1.5"),
  ("pick_gt_half_f", rboGt, "result == 0.5 || result == 1.5"),
  ("pick_ge_half_f", rboGe, "result == 0.5 || result == 1.5"),
  ("pick_ne_half_f", rboNe, "result == 0.5 || result == 1.5"),
]

if fixturePresent:
  suite "issue #984 v1.47 - measured f64 Le/Gt/Ge/Ne in a collapsed expression tree":

    test "the four pick functions lower to rrvExpr with the matching comparison form":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      for (fn, form, _) in V147PickFunctions:
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
        check r.ok
        if not r.ok:
          echo "    producer reason for ", fn, ": ", r.reason
          continue
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        var sawExpr = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte:
            let c = s.rvalue.expr.cond
            if c.kind == rexBinaryOp and c.form == form:
              sawExpr = true
        check sawExpr
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone

    test "INV-4 differential: the four pick functions agree byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        for (fn, _, _) in V147PickFunctions:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest.len == 64
            check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the four pick posts":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for (fn, _, post) in V147PickFunctions:
          check specs.hasKey("axiom_f64_probe::" & fn)
          check specs["axiom_f64_probe::" & fn]["post"].getStr() == post

# ---------------------------------------------------------------------------
# Suite 7e: v1.47 - closed-template rendering with the four pick posts
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.47 - closed-template Lean obligation rendering (collapsed Le/Gt/Ge/Ne)":

    test "the four pick sidecar posts render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for (fn, _, _) in V147PickFunctions:
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let post = parseClosedSpecPost(
              specs["axiom_f64_probe::" & fn]["post"].getStr(),
              @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
            check post.ok
            if post.ok:
              let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
                post.expr)
              check rend.ok
              check rustTemplateInFamily(rend.leanSource)
              check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7f: v1.47 - real Lean kernel check of the collapsed Le/Gt/Ge/Ne artifacts
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.47 - real Lean kernel check of the collapsed Le/Gt/Ge/Ne obligations":

    proc pickV147Accepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "the four honest obligations 'result == 0.5 || result == 1.5' accepted":
      for (fn, _, post) in V147PickFunctions:
        check pickV147Accepts(fn, post)

    test "the four guarded branch forms accepted":
      check pickV147Accepts("pick_le_half_f", "is_nan(x) || x <= 0.5 || result == 1.5")
      check pickV147Accepts("pick_le_half_f", "is_nan(x) || !(x <= 0.5) || result == 0.5")
      check pickV147Accepts("pick_gt_half_f", "is_nan(x) || x > 0.5 || result == 1.5")
      check pickV147Accepts("pick_gt_half_f", "is_nan(x) || !(x > 0.5) || result == 0.5")
      check pickV147Accepts("pick_ge_half_f", "is_nan(x) || x >= 0.5 || result == 1.5")
      check pickV147Accepts("pick_ge_half_f", "is_nan(x) || !(x >= 0.5) || result == 0.5")
      check pickV147Accepts("pick_ne_half_f", "is_nan(x) || x != 0.5 || result == 1.5")
      check pickV147Accepts("pick_ne_half_f", "is_nan(x) || !(x != 0.5) || result == 0.5")

    test "negative control: single value refused for all four":
      for (fn, _, _) in V147PickFunctions:
        check not pickV147Accepts(fn, "result == 0.5")
        check not pickV147Accepts(fn, "result == 1.5")

    test "negative control: crossed branch claim refused for all four":
      check not pickV147Accepts("pick_le_half_f", "is_nan(x) || !(x <= 0.5) || result == 1.5")
      check not pickV147Accepts("pick_gt_half_f", "is_nan(x) || x > 0.5 || result == 0.5")
      check not pickV147Accepts("pick_ge_half_f", "is_nan(x) || !(x >= 0.5) || result == 1.5")
      check not pickV147Accepts("pick_ne_half_f", "is_nan(x) || !(x != 0.5) || result == 1.5")

# ---------------------------------------------------------------------------
# Suite 7g: v1.48 - measured collapsed-tree boolean negation (UnaryOp Not)
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.48 - measured collapsed-tree boolean negation (UnaryOp Not)":

    test "not_and_param_f lowers to rrvExpr with rexNot over the and tree":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::not_and_param_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyBool
        var sawNot = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexNot:
            let arg = s.rvalue.expr.notArg
            if arg.kind == rexBinaryOp and arg.form == rboAnd:
              sawNot = true
        check sawNot
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprNot is additive tag 0x3E and an unknown tag fails closed":
      check rwExprNot == 0x3E'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "not_and",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "a", ty: rustBoolType()),
                  RustParam(name: "b", ty: rustBoolType())],
        retType: rustBoolType(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexNot,
                notArg: RustExpr(kind: rexBinaryOp, form: rboAnd,
                  lhs: RustExpr(kind: rexOperand,
                    operand: RustOperand(kind: ropCopy, place: "a")),
                  rhs: RustExpr(kind: rexOperand,
                    operand: RustOperand(kind: ropCopy, place: "b")))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexNot
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in 0 ..< buf.len:
        if buf[i] == 0x3E'u8 and (i mod 8) == 0:
          buf[i] = 0x7F'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexNot derivation: Prop operand negates as Prop, value operand complements":
      let propTree = RustExpr(kind: rexNot,
        notArg: RustExpr(kind: rexBinaryOp, form: rboAnd,
          lhs: RustExpr(kind: rexOperand,
            operand: RustOperand(kind: ropCopy, place: "a")),
          rhs: RustExpr(kind: rexOperand,
            operand: RustOperand(kind: ropCopy, place: "b"))))
      let cProp = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "not_and", returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "a", ty: rustBoolType()),
                  RustParam(name: "b", ty: rustBoolType())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr, expr: propTree)),
                RustStmt(kind: rskReturn)])
      let dProp = rustCanonicalToIr(cProp)
      check dProp.ok
      check dProp.body.kind == irIf
      check canonicalizePredicate(dProp.body.ifCond) ==
        canonicalizePredicate(irNot(irBinOp(boAnd,
          irBinOp(boEq, irVar("a", irTypeBitVec64()), irLit(1)),
          irBinOp(boEq, irVar("b", irTypeBitVec64()), irLit(1)))))
      let cVal = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "not_b", returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "b", ty: rustBoolType())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexNot,
                     notArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "b"))))),
                RustStmt(kind: rskReturn)])
      let dVal = rustCanonicalToIr(cVal)
      check dVal.ok
      check dVal.body.kind == irBinOp
      check dVal.body.binOp == boSub
      check canonicalizePredicate(dVal.body) ==
        canonicalizePredicate(irBinOp(boSub, irLit(1),
          irVar("b", irTypeBitVec64())))

    test "rexNot derivation refuses a non-bool operand":
      let cBad = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "not_x", returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexNot,
                     notArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let der = rustCanonicalToIr(cBad)
      check not der.ok
      check der.error.contains("collapsed boolean not on non-bool operand")

    test "INV-4 differential: not_and_param_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::not_and_param_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the not_and_param_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::not_and_param_f")
        check specs["axiom_f64_probe::not_and_param_f"]["post"].getStr() ==
          "result == !(a && b)"

    test "a mutated non-bool collapsed UnaryOp Not operand stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var f64Ty: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_bool_f":
          f64Ty = fds[i]["signature"]["inputs"][0].copy()
      check not f64Ty.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("UnaryOp") and rv["UnaryOp"][0].kind == JString:
                let arg = rv["UnaryOp"][1]
                if arg.hasKey("Move"):
                  arg["Move"]["ty"] = f64Ty.copy()
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::not_and_param_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("UnaryOp Not operand type is not bool")

    test "a mutated non-bool collapsed UnaryOp Not destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var f64Ty: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_bool_f":
          f64Ty = fds[i]["signature"]["inputs"][0].copy()
      check not f64Ty.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("UnaryOp") and rv["UnaryOp"][0].kind == JString:
                k["Assign"].elems[0]["ty"] = f64Ty.copy()
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::not_and_param_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("UnaryOp Not inside the boolean Switch collapse requires a bool destination")

    test "a mutated non-Not collapsed UnaryOp operator stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("UnaryOp") and rv["UnaryOp"][0].kind == JString:
                rv["UnaryOp"].elems[0] = %* "BitNot"
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::not_and_param_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("operator 'BitNot'")
      check r.reason.contains("(Not or Neg(Wrap) only)")

# ---------------------------------------------------------------------------
# Suite 7h: v1.48 - closed-template rendering with the not_and_param_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.48 - closed-template Lean obligation rendering (collapsed Not)":

    test "the not_and_param_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::not_and_param_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::not_and_param_f"]["post"].getStr(),
            @[(name: "a", ty: r.canonical.params[0].ty),
              (name: "b", ty: r.canonical.params[1].ty)],
            r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7i: v1.48 - real Lean kernel check of the collapsed Not obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.48 - real Lean kernel check of the collapsed Not obligation":

    proc notAndAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::not_and_param_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "a", ty: r.canonical.params[0].ty),
          (name: "b", ty: r.canonical.params[1].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "not_and_param_f honest obligation 'result == !(a && b)' accepted":
      check notAndAccepts("result == !(a && b)")

    test "not_and_param_f negative control: un-negated and-claim refused":
      check not notAndAccepts("result == (a && b)")

    test "not_and_param_f negative control: always-true and always-false refused":
      check not notAndAccepts("result == true")
      check not notAndAccepts("result == false")

    test "not_and_param_f negative control: single-parameter negation refused":
      check not notAndAccepts("result == !a")
      check not notAndAccepts("result == !b")

# ---------------------------------------------------------------------------
# Suite 7j: v1.49 - measured collapsed f64::is_finite Call (rexIsFinite)
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.49 - collapsed f64::is_finite intrinsic Call (rexIsFinite)":

    test "is_finite_then_id lowers to rrvExpr with rexIsFinite under rexIte":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_finite_then_id")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte:
            let e = s.rvalue.expr
            if e.cond.kind == rexIsFinite and
                e.cond.isFiniteArg.kind == rexOperand and
                e.thenExpr.kind == rexOperand and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropConstant and
                e.elseExpr.operand.ty.kind == rtyFloat:
              sawTree = true
              check e.cond.isFiniteArg.operand.kind == ropCopy
              check e.cond.isFiniteArg.operand.place == "x"
              check e.thenExpr.operand.place == "x"
              check e.elseExpr.operand.valueU64 == 0'u64
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irIf
        if d.body.kind == irIf:
          let bv = irTypeBitVec64()
          check canonicalizePredicate(d.body.ifCond) ==
            canonicalizePredicate(rustF64IsFinitePredicate(irVar("x", bv)))
          check canonicalizePredicate(d.body.ifThen) ==
            canonicalizePredicate(irVar("x", bv))
          check canonicalizePredicate(d.body.ifElse) ==
            canonicalizePredicate(irLit(0))
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprIsFinite is additive tag 0x3F and an unknown tag fails closed":
      check rwExprIsFinite == 0x3F'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "finite_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexIsFinite,
                isFiniteArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x"))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexIsFinite
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in 0 ..< buf.len:
        if buf[i] == 0x3F'u8 and (i mod 8) == 0:
          buf[i] = 0x7F'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexIsFinite derivation: Prop predicate and non-f64 operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "finite_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsFinite,
                     isFiniteArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      check canonicalizePredicate(dGood.body.ifCond) ==
        canonicalizePredicate(rustF64IsFinitePredicate(irVar("x",
          irTypeBitVec64())))
      let cBad = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "finite_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsFinite,
                     isFiniteArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBad = rustCanonicalToIr(cBad)
      check not dBad.ok
      check dBad.error.contains("collapsed f64 is_finite on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "finite_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsFinite, isFiniteArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: is_finite_then_id agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::is_finite_then_id")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the is_finite_then_id post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::is_finite_then_id")
        check specs["axiom_f64_probe::is_finite_then_id"]["post"].getStr() ==
          "(is_finite(x) && result == x) || (!is_finite(x) && result == 0.0)"

    test "a mutated non-f64 collapsed is_finite argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "is_finite_then_id":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["args"][0]["Move"]["ty"] = boolTy.copy()
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::is_finite_then_id")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-bool collapsed is_finite destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var f64Ty: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "is_finite_then_id":
          f64Ty = fds[i]["signature"]["inputs"][0].copy()
      check not f64Ty.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "is_finite_then_id":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["dest"]["ty"] = f64Ty.copy()
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::is_finite_then_id")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination type is not bool")

    test "a mutated non-is_finite collapsed callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var isAbsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "abs":
          isAbsIdx = i
      check isAbsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "is_finite_then_id":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* isAbsIdx
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::is_finite_then_id")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("abs destination type is not f64")

    test "a mutated non-Inherit collapsed is_finite safety stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "is_finite_then_id":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["safety"] = %* "Explicit"
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::is_finite_then_id")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("safety 'Explicit'")

    test "a mutated returned-place collapsed is_finite destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "is_finite_then_id":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["dest"]["kind"]["Local"] = %* 0
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::is_finite_then_id")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination is the return place")

    test "a mutated collapsed is_finite argument count stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "is_finite_then_id":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["args"] = %* []
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::is_finite_then_id")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument count outside the measured")

# ---------------------------------------------------------------------------
# Suite 7k: v1.49 - closed-template rendering with the is_finite_then_id post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.49 - closed-template Lean obligation rendering (collapsed is_finite)":

    test "the is_finite_then_id sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::is_finite_then_id")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::is_finite_then_id"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)],
            r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def is_finite_then_id : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7l: v1.49 - real Lean kernel check of the collapsed is_finite obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.49 - real Lean kernel check of the collapsed is_finite obligation":

    proc isFiniteThenIdAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root,
        "axiom_f64_probe::is_finite_then_id")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "is_finite_then_id honest obligation accepted":
      check isFiniteThenIdAccepts(
        "(is_finite(x) && result == x) || (!is_finite(x) && result == 0.0)")

    test "is_finite_then_id negative control: unconditional branch claims refused":
      check not isFiniteThenIdAccepts("result == x")
      check not isFiniteThenIdAccepts("result == 0.0")

    test "is_finite_then_id negative control: NaN result claim refused":
      check not isFiniteThenIdAccepts("is_nan(result)")

    test "is_finite_then_id negative control: crossed branch claim refused":
      check not isFiniteThenIdAccepts(
        "(is_finite(x) && result == 0.0) || (!is_finite(x) && result == x)")

# ---------------------------------------------------------------------------
# Suite 7m: v1.50 - correctly rounded decimal f64 literals (round to nearest)
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.50 - correctly rounded decimal f64 literals":

    test "tenth_f / big_f decode to the correctly rounded binary64 tokens":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let t = llbcFunctionToCanonical(f.root, "axiom_f64_probe::tenth_f")
      check t.ok
      if t.ok:
        check validateRustCanonical(t.canonical) == rceNone
        let d = rustCanonicalToIr(t.canonical)
        check d.ok
        check d.body.kind == irLit
        check cast[uint64](d.body.litVal) == 0x3FB999999999999A'u64
        let w = serializeCanonicalWire(t.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
      let b = llbcFunctionToCanonical(f.root, "axiom_f64_probe::big_f")
      check b.ok
      if b.ok:
        check validateRustCanonical(b.canonical) == rceNone
        let d = rustCanonicalToIr(b.canonical)
        check d.ok
        check d.body.kind == irLit
        check cast[uint64](d.body.litVal) == 0x7FE1CCF385EBC8A0'u64

    test "the committed sidecar declares the tenth_f and big_f rounded posts":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::tenth_f")
        check specs["axiom_f64_probe::tenth_f"]["post"].getStr() ==
          "result == 0.1"
        check specs.hasKey("axiom_f64_probe::big_f")
        check specs["axiom_f64_probe::big_f"]["post"].getStr() ==
          "result == 1e308"

    test "a mutated overflowing literal stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "big_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"].elems[1]
              if rv.hasKey("Use"):
                let c = rv["Use"].elems[0]
                if c.hasKey("Const"):
                  c["Const"]["Value"].elems[1].elems[0]["Float"]["value"] =
                    %* "1.0E+309"
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::big_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("rounds outside the finite binary64 range")

    test "a mutated underflowing literal stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "tenth_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"].elems[1]
              if rv.hasKey("Use"):
                let c = rv["Use"].elems[0]
                if c.hasKey("Const"):
                  c["Const"]["Value"].elems[1].elems[0]["Float"]["value"] =
                    %* "1.0E-400"
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::tenth_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("rounds to zero in binary64")

    test "a mutated over-long significand stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var longLit = "0."
      for _ in 0 ..< 769: longLit.add('1')
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "tenth_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"].elems[1]
              if rv.hasKey("Use"):
                let c = rv["Use"].elems[0]
                if c.hasKey("Const"):
                  c["Const"]["Value"].elems[1].elems[0]["Float"]["value"] =
                    %* longLit
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::tenth_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("exceeds 768 significant digits")

    test "INV-4 differential: tenth_f and big_f agree byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        for fn in ["tenth_f", "big_f"]:
          checkpoint(fn)
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest.len == 64
            check verdict.nimDigest == verdict.leanDigest

# ---------------------------------------------------------------------------
# Suite 7n: v1.50 - closed-template rendering of the rounded literal posts
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.50 - closed-template Lean obligation rendering (rounded literals)":

    test "the tenth_f and big_f sidecar posts render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for fn in ["tenth_f", "big_f"]:
          checkpoint(fn)
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let post = parseClosedSpecPost(
              specs["axiom_f64_probe::" & fn]["post"].getStr(),
              @[(name: "x", ty: r.canonical.params[0].ty)],
              r.canonical.retType)
            check post.ok
            if post.ok:
              let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
                post.expr)
              check rend.ok
              check rustTemplateInFamily(rend.leanSource)
              check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7o: v1.50 - real Lean kernel check of the rounded literal obligations
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.50 - real Lean kernel check of the rounded literal obligations":

    proc roundedLitAccepts(fn: string; post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "tenth_f honest obligation 'result == 0.1' accepted":
      check roundedLitAccepts("tenth_f", "result == 0.1")

    test "big_f honest obligation 'result == 1e308' accepted":
      check roundedLitAccepts("big_f", "result == 1e308")

    test "tenth_f negative control: wrong values refused":
      check not roundedLitAccepts("tenth_f", "result == 0.2")
      check not roundedLitAccepts("tenth_f", "result == 0.0")

    test "big_f negative control: wrong values refused":
      check not roundedLitAccepts("big_f", "result == 1e307")
      check not roundedLitAccepts("big_f", "result == 0.0")

# ---------------------------------------------------------------------------
# Suite 7p: v1.51 - sidecar spec closure for the last two admitted subjects
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.51 - sidecar spec closure for the last two admitted subjects":

    proc fixtureFunNames(root: JsonNode): seq[string] =
      result = @[]
      let fds = root["translated"]["fun_decls"]
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.kind != JArray: continue
        var parts: seq[string] = @[]
        var good = true
        for seg in nm.elems:
          if seg.kind == JObject and seg.hasKey("Ident"):
            parts.add(seg["Ident"][0].getStr())
          else:
            good = false
        if good and parts.len >= 2 and parts[0] == "axiom_f64_probe":
          result.add(parts.join("::"))

    test "the committed sidecar declares the copysign_inf_const_f and abs_const_recv_f specs":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::copysign_inf_const_f")
        check specs["axiom_f64_probe::copysign_inf_const_f"]["post"].getStr() ==
          "is_nan(x) || result == copysign(x, 1.0)"
        check specs.hasKey("axiom_f64_probe::abs_const_recv_f")
        check specs["axiom_f64_probe::abs_const_recv_f"]["post"].getStr() ==
          "is_finite(result)"
        check specs.fields.len == 111

    test "every admitted fixture function has a sidecar spec (111 admitted of 112; the remaining one is the fail-closed control)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if f.ok and fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let names = fixtureFunNames(f.root)
        check names.len == 112
        var admitted = 0
        var refused = 0
        for full in names:
          checkpoint(full)
          let r = llbcFunctionToCanonical(f.root, full)
          if r.ok:
            inc admitted
            check specs.hasKey(full)
          else:
            inc refused
            check not specs.hasKey(full)
        check admitted == 111
        check refused == 1
        let onlyRefused = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::f64_to_u32_param_f")
        check not onlyRefused.ok
        check onlyRefused.error == rceUnsupportedGrammar

    test "both new sidecar posts parse and render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if f.ok and fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for fn in ["copysign_inf_const_f", "abs_const_recv_f"]:
          checkpoint(fn)
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let post = parseClosedSpecPost(
              specs["axiom_f64_probe::" & fn]["post"].getStr(),
              @[(name: "x", ty: r.canonical.params[0].ty)],
              r.canonical.retType)
            check post.ok
            if post.ok:
              let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
                post.expr)
              check rend.ok
              check rustTemplateInFamily(rend.leanSource)
              check rustPropositionFromSource(rend.leanSource) == rend.proposition

    test "INV-4 differential: copysign_inf_const_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::copysign_inf_const_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

# ---------------------------------------------------------------------------
# Suite 7q: v1.51 - real Lean kernel check of the sidecar closure obligations
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.51 - real Lean kernel check of the sidecar closure obligations":

    proc closureAccepts(fn: string; post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "copysign_inf_const_f honest obligation accepted":
      check closureAccepts("copysign_inf_const_f",
        "is_nan(x) || result == copysign(x, 1.0)")

    test "copysign_inf_const_f equivalent guarded abs form accepted":
      check closureAccepts("copysign_inf_const_f",
        "is_nan(x) || result == abs(x)")

    test "copysign_inf_const_f negative controls: wrong claims refused":
      check not closureAccepts("copysign_inf_const_f",
        "is_nan(x) || result == x")
      check not closureAccepts("copysign_inf_const_f",
        "is_nan(x) || result == neg(x)")
      check not closureAccepts("copysign_inf_const_f",
        "result == copysign(x, 1.0)")
      check not closureAccepts("copysign_inf_const_f",
        "is_nan(x) || result == copysign(x, -1.0)")
      check not closureAccepts("copysign_inf_const_f", "is_nan(result)")

    test "abs_const_recv_f honest obligation accepted":
      check closureAccepts("abs_const_recv_f", "is_finite(result)")

    test "abs_const_recv_f equivalent finiteness form accepted":
      check closureAccepts("abs_const_recv_f",
        "!is_nan(result) && !is_infinite(result)")

    test "abs_const_recv_f negative controls: wrong claims refused":
      check not closureAccepts("abs_const_recv_f", "is_sign_negative(result)")
      check not closureAccepts("abs_const_recv_f", "is_normal(result)")
      check not closureAccepts("abs_const_recv_f",
        "is_normal(result) && is_sign_negative(result)")
      check not closureAccepts("abs_const_recv_f", "result == 0.0")
      check not closureAccepts("abs_const_recv_f", "result == 1.5")
      check not closureAccepts("abs_const_recv_f", "is_infinite(result)")

    test "abs_const_recv_f honest limit: the exact token claim is refused by the closed template":
      check not closureAccepts("abs_const_recv_f", "result == -1.5")

# ---------------------------------------------------------------------------
# Suite 7r: v1.52 - measured collapsed f64::is_nan Call (rexIsNan)
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.52 - collapsed f64::is_nan intrinsic Call (rexIsNan)":

    test "nan_else_id lowers to rrvExpr with rexIsNan under rexIte":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::nan_else_id")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte:
            let e = s.rvalue.expr
            if e.cond.kind == rexIsNan and
                e.cond.isNanArg.kind == rexOperand and
                e.thenExpr.kind == rexOperand and
                e.elseExpr.kind == rexOperand and
                e.thenExpr.operand.kind == ropConstant and
                e.thenExpr.operand.ty.kind == rtyFloat:
              sawTree = true
              check e.cond.isNanArg.operand.kind == ropCopy
              check e.cond.isNanArg.operand.place == "x"
              check e.elseExpr.operand.place == "x"
              check e.thenExpr.operand.valueU64 == 0'u64
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irIf
        if d.body.kind == irIf:
          let bv = irTypeBitVec64()
          check canonicalizePredicate(d.body.ifCond) ==
            canonicalizePredicate(rustF64IsNanPredicate(irVar("x", bv)))
          check canonicalizePredicate(d.body.ifThen) ==
            canonicalizePredicate(irLit(0))
          check canonicalizePredicate(d.body.ifElse) ==
            canonicalizePredicate(irVar("x", bv))
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprIsNan is additive tag 0x40 and an unknown tag fails closed":
      check rwExprIsNan == 0x40'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nan_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexIsNan,
                isNanArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x"))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexIsNan
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x40'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexIsNan derivation: Prop predicate and non-f64 operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nan_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsNan,
                     isNanArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      check canonicalizePredicate(dGood.body.ifCond) ==
        canonicalizePredicate(rustF64IsNanPredicate(irVar("x",
          irTypeBitVec64())))
      let cBad = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nan_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsNan,
                     isNanArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBad = rustCanonicalToIr(cBad)
      check not dBad.ok
      check dBad.error.contains("collapsed f64 is_nan on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nan_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsNan, isNanArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: nan_else_id agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::nan_else_id")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the nan_else_id post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::nan_else_id")
        check specs["axiom_f64_probe::nan_else_id"]["post"].getStr() ==
          "(is_nan(x) && result == 0.0) || (!is_nan(x) && result == x)"

    test "a mutated non-f64 collapsed is_nan argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "nan_else_id":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["args"][0]["Move"]["ty"] = boolTy.copy()
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::nan_else_id")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-bool collapsed is_nan destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var f64Ty: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "nan_else_id":
          f64Ty = fds[i]["signature"]["inputs"][0].copy()
      check not f64Ty.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "nan_else_id":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["dest"]["ty"] = f64Ty.copy()
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::nan_else_id")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination type is not bool")

    test "a mutated non-{is_nan,is_finite,is_infinite} collapsed callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var isAbsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "abs":
          isAbsIdx = i
      check isAbsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "nan_else_id":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* isAbsIdx
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::nan_else_id")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("abs destination type is not f64")

    test "a mutated non-Inherit collapsed is_nan safety stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "nan_else_id":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["safety"] = %* "Explicit"
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::nan_else_id")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("safety 'Explicit'")

    test "a mutated returned-place collapsed is_nan destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "nan_else_id":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["dest"]["kind"]["Local"] = %* 0
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::nan_else_id")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination is the return place")

    test "a mutated collapsed is_nan argument count stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "nan_else_id":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["args"] = %* []
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::nan_else_id")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument count outside the measured")

# ---------------------------------------------------------------------------
# Suite 7s: v1.52 - closed-template rendering with the nan_else_id post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.52 - closed-template Lean obligation rendering (collapsed is_nan)":

    test "the nan_else_id sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::nan_else_id")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::nan_else_id"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def nan_else_id : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7t: v1.52 - real Lean kernel check of the collapsed is_nan obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.52 - real Lean kernel check of the collapsed is_nan obligation":

    proc nanElseIdAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::nan_else_id")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "nan_else_id honest obligation accepted":
      check nanElseIdAccepts(
        "(is_nan(x) && result == 0.0) || (!is_nan(x) && result == x)")

    test "nan_else_id negative control: unconditional branch claims refused":
      check not nanElseIdAccepts("result == x")
      check not nanElseIdAccepts("result == 0.0")

    test "nan_else_id negative control: finiteness and crossed branch claims refused":
      check not nanElseIdAccepts("is_finite(result)")
      check not nanElseIdAccepts(
        "(is_nan(x) && result == x) || (!is_nan(x) && result == 0.0)")

# ---------------------------------------------------------------------------
# Suite 7u: v1.53 - measured collapsed f64::is_infinite Call (rexIsInfinite)
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.53 - collapsed f64::is_infinite intrinsic Call (rexIsInfinite)":

    test "inf_else_neg_f lowers to rrvExpr with rexIsInfinite under rexIte":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::inf_else_neg_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte:
            let e = s.rvalue.expr
            if e.cond.kind == rexIsInfinite and
                e.cond.isInfiniteArg.kind == rexOperand and
                e.thenExpr.kind == rexOperand and
                e.elseExpr.kind == rexOperand and
                e.thenExpr.operand.kind == ropConstant and
                e.thenExpr.operand.ty.kind == rtyFloat:
              sawTree = true
              check e.cond.isInfiniteArg.operand.kind == ropCopy
              check e.cond.isInfiniteArg.operand.place == "x"
              check e.elseExpr.operand.place == "x"
              check e.thenExpr.operand.valueU64 == 0'u64
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irIf
        if d.body.kind == irIf:
          let bv = irTypeBitVec64()
          check canonicalizePredicate(d.body.ifCond) ==
            canonicalizePredicate(rustF64IsInfinitePredicate(irVar("x", bv)))
          check canonicalizePredicate(d.body.ifThen) ==
            canonicalizePredicate(irLit(0))
          check canonicalizePredicate(d.body.ifElse) ==
            canonicalizePredicate(irVar("x", bv))
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprIsInfinite is additive tag 0x42 and an unknown tag fails closed":
      check rwExprIsInfinite == 0x42'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "inf_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexIsInfinite,
                isInfiniteArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x"))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexIsInfinite
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x42'u8 and (i mod 8) == 0:
          buf[i] = 0x7F'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexIsInfinite derivation: Prop predicate and non-f64 operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "inf_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsInfinite,
                     isInfiniteArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      check canonicalizePredicate(dGood.body.ifCond) ==
        canonicalizePredicate(rustF64IsInfinitePredicate(irVar("x",
          irTypeBitVec64())))
      let cBad = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "inf_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsInfinite,
                     isInfiniteArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBad = rustCanonicalToIr(cBad)
      check not dBad.ok
      check dBad.error.contains("collapsed f64 is_infinite on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "inf_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsInfinite, isInfiniteArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: inf_else_neg_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::inf_else_neg_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the inf_else_neg_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::inf_else_neg_f")
        check specs["axiom_f64_probe::inf_else_neg_f"]["post"].getStr() ==
          "(is_infinite(x) && result == 0.0) || (is_nan(x) && is_nan(result)) || (!is_infinite(x) && !is_nan(x) && result == x)"

    test "a mutated non-f64 collapsed is_infinite argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "inf_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["args"][0]["Move"]["ty"] = boolTy.copy()
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::inf_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-bool collapsed is_infinite destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var f64Ty: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "inf_else_neg_f":
          f64Ty = fds[i]["signature"]["inputs"][0].copy()
      check not f64Ty.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "inf_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["dest"]["ty"] = f64Ty.copy()
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::inf_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination type is not bool")

    test "a mutated non-admitted collapsed callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var isAbsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "abs":
          isAbsIdx = i
      check isAbsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "inf_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* isAbsIdx
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::inf_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("abs destination type is not f64")

    test "a mutated non-Inherit collapsed is_infinite safety stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "inf_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["safety"] = %* "Explicit"
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::inf_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("safety 'Explicit'")

    test "a mutated returned-place collapsed is_infinite destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "inf_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["dest"]["kind"]["Local"] = %* 0
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::inf_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination is the return place")

    test "a mutated collapsed is_infinite argument count stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "inf_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["args"] = %* []
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::inf_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument count outside the measured")

# ---------------------------------------------------------------------------
# Suite 7v: v1.53 - closed-template rendering with the inf_else_neg_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.53 - closed-template Lean obligation rendering (collapsed is_infinite)":

    test "the inf_else_neg_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::inf_else_neg_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::inf_else_neg_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def inf_else_neg_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7w: v1.53 - real Lean kernel check of the collapsed is_infinite obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.53 - real Lean kernel check of the collapsed is_infinite obligation":

    proc infElseNegAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::inf_else_neg_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "inf_else_neg_f honest obligation accepted":
      check infElseNegAccepts(
        "(is_infinite(x) && result == 0.0) || (is_nan(x) && is_nan(result)) || (!is_infinite(x) && !is_nan(x) && result == x)")

    test "inf_else_neg_f negative control: unconditional branch claims refused":
      check not infElseNegAccepts("result == x")
      check not infElseNegAccepts("result == 0.0")

    test "inf_else_neg_f negative control: finiteness and crossed branch claims refused":
      check not infElseNegAccepts("is_finite(result)")
      check not infElseNegAccepts(
        "(is_infinite(x) && result == x) || (!is_infinite(x) && result == 0.0)")

# ---------------------------------------------------------------------------
# Suite 7x: v1.54 - measured collapsed f64::is_sign_negative Call
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.54 - collapsed f64::is_sign_negative intrinsic Call (rexIsSignNegative)":

    test "signbit_else_neg_f lowers to rrvExpr with rexIsSignNegative under rexIte":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::signbit_else_neg_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte:
            let e = s.rvalue.expr
            if e.cond.kind == rexIsSignNegative and
                e.cond.isSignNegativeArg.kind == rexOperand and
                e.thenExpr.kind == rexOperand and
                e.elseExpr.kind == rexOperand and
                e.thenExpr.operand.kind == ropConstant and
                e.thenExpr.operand.ty.kind == rtyFloat:
              sawTree = true
              check e.cond.isSignNegativeArg.operand.kind == ropCopy
              check e.cond.isSignNegativeArg.operand.place == "x"
              check e.elseExpr.operand.place == "x"
              check e.thenExpr.operand.valueU64 == 0'u64
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irIf
        if d.body.kind == irIf:
          let bv = irTypeBitVec64()
          check canonicalizePredicate(d.body.ifCond) ==
            canonicalizePredicate(rustF64IsSignNegativePredicate(irVar("x", bv)))
          check canonicalizePredicate(d.body.ifThen) ==
            canonicalizePredicate(irLit(0))
          check canonicalizePredicate(d.body.ifElse) ==
            canonicalizePredicate(irVar("x", bv))
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprIsSignNegative is additive tag 0x43 and an unknown tag fails closed":
      check rwExprIsSignNegative == 0x43'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "signbit_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexIsSignNegative,
                isSignNegativeArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x"))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexIsSignNegative
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x43'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexIsSignNegative derivation: Prop predicate and non-f64 operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "signbit_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsSignNegative,
                     isSignNegativeArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      check canonicalizePredicate(dGood.body.ifCond) ==
        canonicalizePredicate(rustF64IsSignNegativePredicate(irVar("x",
          irTypeBitVec64())))
      let cBad = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "signbit_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsSignNegative,
                     isSignNegativeArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBad = rustCanonicalToIr(cBad)
      check not dBad.ok
      check dBad.error.contains("collapsed f64 is_sign_negative on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "signbit_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsSignNegative,
                     isSignNegativeArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: signbit_else_neg_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::signbit_else_neg_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the signbit_else_neg_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::signbit_else_neg_f")
        check specs["axiom_f64_probe::signbit_else_neg_f"]["post"].getStr() ==
          "(is_sign_negative(x) && result == 0.0) || (is_nan(x) && is_nan(result)) || (!is_sign_negative(x) && !is_nan(x) && result == x)"

    test "a mutated non-f64 collapsed is_sign_negative argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "signbit_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["args"][0]["Move"]["ty"] = boolTy.copy()
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::signbit_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-bool collapsed is_sign_negative destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var f64Ty: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "signbit_else_neg_f":
          f64Ty = fds[i]["signature"]["inputs"][0].copy()
      check not f64Ty.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "signbit_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["dest"]["ty"] = f64Ty.copy()
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::signbit_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination type is not bool")

    test "a mutated non-admitted collapsed callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var isAbsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "abs":
          isAbsIdx = i
      check isAbsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "signbit_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* isAbsIdx
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::signbit_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("abs destination type is not f64")

    test "a mutated non-Inherit collapsed is_sign_negative safety stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "signbit_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["safety"] = %* "Explicit"
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::signbit_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("safety 'Explicit'")

    test "a mutated returned-place collapsed is_sign_negative destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "signbit_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["dest"]["kind"]["Local"] = %* 0
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::signbit_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination is the return place")

    test "a mutated collapsed is_sign_negative argument count stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "signbit_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["args"] = %* []
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::signbit_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument count outside the measured")

# ---------------------------------------------------------------------------
# Suite 7y: v1.54 - closed-template rendering with the signbit_else_neg_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.54 - closed-template Lean obligation rendering (collapsed is_sign_negative)":

    test "the signbit_else_neg_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::signbit_else_neg_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::signbit_else_neg_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def signbit_else_neg_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7z: v1.54 - real Lean kernel check of the collapsed is_sign_negative obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.54 - real Lean kernel check of the collapsed is_sign_negative obligation":

    proc signbitElseNegAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::signbit_else_neg_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "signbit_else_neg_f honest obligation accepted":
      check signbitElseNegAccepts(
        "(is_sign_negative(x) && result == 0.0) || (is_nan(x) && is_nan(result)) || (!is_sign_negative(x) && !is_nan(x) && result == x)")

    test "signbit_else_neg_f negative control: unconditional branch claims refused":
      check not signbitElseNegAccepts("result == x")
      check not signbitElseNegAccepts("result == 0.0")

    test "signbit_else_neg_f negative control: finiteness and crossed branch claims refused":
      check not signbitElseNegAccepts("is_finite(result)")
      check not signbitElseNegAccepts(
        "(is_sign_negative(x) && result == x) || (!is_sign_negative(x) && result == 0.0)")

# ---------------------------------------------------------------------------
# Suite 7aa: v1.55 - measured collapsed f64::is_sign_positive Call
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.55 - collapsed f64::is_sign_positive intrinsic Call (rexIsSignPositive)":

    test "posbit_else_neg_f lowers to rrvExpr with rexIsSignPositive under rexIte":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::posbit_else_neg_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte:
            let e = s.rvalue.expr
            if e.cond.kind == rexIsSignPositive and
                e.cond.isSignPositiveArg.kind == rexOperand and
                e.thenExpr.kind == rexOperand and
                e.elseExpr.kind == rexOperand and
                e.thenExpr.operand.kind == ropConstant and
                e.thenExpr.operand.ty.kind == rtyFloat:
              sawTree = true
              check e.cond.isSignPositiveArg.operand.kind == ropCopy
              check e.cond.isSignPositiveArg.operand.place == "x"
              check e.elseExpr.operand.place == "x"
              check e.thenExpr.operand.valueU64 == 0'u64
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irIf
        if d.body.kind == irIf:
          let bv = irTypeBitVec64()
          check canonicalizePredicate(d.body.ifCond) ==
            canonicalizePredicate(rustF64IsSignPositivePredicate(irVar("x", bv)))
          check canonicalizePredicate(d.body.ifThen) ==
            canonicalizePredicate(irLit(0))
          check canonicalizePredicate(d.body.ifElse) ==
            canonicalizePredicate(irVar("x", bv))
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprIsSignPositive is additive tag 0x44 and an unknown tag fails closed":
      check rwExprIsSignPositive == 0x44'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "posbit_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexIsSignPositive,
                isSignPositiveArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x"))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexIsSignPositive
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x44'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexIsSignPositive derivation: Prop predicate and non-f64 operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "posbit_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsSignPositive,
                     isSignPositiveArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      check canonicalizePredicate(dGood.body.ifCond) ==
        canonicalizePredicate(rustF64IsSignPositivePredicate(irVar("x",
          irTypeBitVec64())))
      let cBad = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "posbit_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsSignPositive,
                     isSignPositiveArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBad = rustCanonicalToIr(cBad)
      check not dBad.ok
      check dBad.error.contains("collapsed f64 is_sign_positive on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "posbit_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsSignPositive,
                     isSignPositiveArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: posbit_else_neg_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::posbit_else_neg_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the posbit_else_neg_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::posbit_else_neg_f")
        check specs["axiom_f64_probe::posbit_else_neg_f"]["post"].getStr() ==
          "(is_sign_positive(x) && result == 0.0) || (is_nan(x) && is_nan(result)) || (!is_sign_positive(x) && !is_nan(x) && result == x)"

    test "a mutated non-f64 collapsed is_sign_positive argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "posbit_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["args"][0]["Move"]["ty"] = boolTy.copy()
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::posbit_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-bool collapsed is_sign_positive destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var f64Ty: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "posbit_else_neg_f":
          f64Ty = fds[i]["signature"]["inputs"][0].copy()
      check not f64Ty.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "posbit_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["dest"]["ty"] = f64Ty.copy()
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::posbit_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination type is not bool")

    test "a mutated non-admitted collapsed callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var isAbsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "abs":
          isAbsIdx = i
      check isAbsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "posbit_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* isAbsIdx
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::posbit_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("abs destination type is not f64")

    test "a mutated non-Inherit collapsed is_sign_positive safety stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "posbit_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["safety"] = %* "Explicit"
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::posbit_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("safety 'Explicit'")

    test "a mutated returned-place collapsed is_sign_positive destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "posbit_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["dest"]["kind"]["Local"] = %* 0
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::posbit_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination is the return place")

    test "a mutated collapsed is_sign_positive argument count stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "posbit_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["args"] = %* []
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::posbit_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument count outside the measured")

# ---------------------------------------------------------------------------
# Suite 7ab: v1.55 - closed-template rendering with the posbit_else_neg_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.55 - closed-template Lean obligation rendering (collapsed is_sign_positive)":

    test "the posbit_else_neg_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::posbit_else_neg_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::posbit_else_neg_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def posbit_else_neg_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7ac: v1.55 - real Lean kernel check of the collapsed is_sign_positive obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.55 - real Lean kernel check of the collapsed is_sign_positive obligation":

    proc posbitElseNegAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::posbit_else_neg_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "posbit_else_neg_f honest obligation accepted":
      check posbitElseNegAccepts(
        "(is_sign_positive(x) && result == 0.0) || (is_nan(x) && is_nan(result)) || (!is_sign_positive(x) && !is_nan(x) && result == x)")

    test "posbit_else_neg_f negative control: unconditional branch claims refused":
      check not posbitElseNegAccepts("result == x")
      check not posbitElseNegAccepts("result == 0.0")

    test "posbit_else_neg_f negative control: finiteness and crossed branch claims refused":
      check not posbitElseNegAccepts("is_finite(result)")
      check not posbitElseNegAccepts(
        "(is_sign_positive(x) && result == x) || (!is_sign_positive(x) && result == 0.0)")

# ---------------------------------------------------------------------------
# Suite 7ad: v1.56 - measured collapsed f64::is_normal Call
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.56 - collapsed f64::is_normal intrinsic Call (rexIsNormal)":

    test "normal_else_neg_f lowers to rrvExpr with rexIsNormal under rexIte":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::normal_else_neg_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte:
            let e = s.rvalue.expr
            if e.cond.kind == rexIsNormal and
                e.cond.isNormalArg.kind == rexOperand and
                e.thenExpr.kind == rexOperand and
                e.elseExpr.kind == rexOperand and
                e.thenExpr.operand.kind == ropConstant and
                e.thenExpr.operand.ty.kind == rtyFloat:
              sawTree = true
              check e.cond.isNormalArg.operand.kind == ropCopy
              check e.cond.isNormalArg.operand.place == "x"
              check e.elseExpr.operand.place == "x"
              check e.thenExpr.operand.valueU64 == 0'u64
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irIf
        if d.body.kind == irIf:
          let bv = irTypeBitVec64()
          check canonicalizePredicate(d.body.ifCond) ==
            canonicalizePredicate(rustF64IsNormalPredicate(irVar("x", bv)))
          check canonicalizePredicate(d.body.ifThen) ==
            canonicalizePredicate(irLit(0))
          check canonicalizePredicate(d.body.ifElse) ==
            canonicalizePredicate(irVar("x", bv))
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprIsNormal is additive tag 0x45 and an unknown tag fails closed":
      check rwExprIsNormal == 0x45'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "normal_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexIsNormal,
                isNormalArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x"))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexIsNormal
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x45'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexIsNormal derivation: Prop predicate and non-f64 operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "normal_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsNormal,
                     isNormalArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      check canonicalizePredicate(dGood.body.ifCond) ==
        canonicalizePredicate(rustF64IsNormalPredicate(irVar("x",
          irTypeBitVec64())))
      let cBad = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "normal_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsNormal,
                     isNormalArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBad = rustCanonicalToIr(cBad)
      check not dBad.ok
      check dBad.error.contains("collapsed f64 is_normal on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "normal_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsNormal,
                     isNormalArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: normal_else_neg_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::normal_else_neg_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the normal_else_neg_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::normal_else_neg_f")
        check specs["axiom_f64_probe::normal_else_neg_f"]["post"].getStr() ==
          "(is_normal(x) && result == 0.0) || (is_nan(x) && is_nan(result)) || (!is_normal(x) && !is_nan(x) && result == x)"

    test "a mutated non-f64 collapsed is_normal argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "normal_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["args"][0]["Move"]["ty"] = boolTy.copy()
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::normal_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-bool collapsed is_normal destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var f64Ty: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "normal_else_neg_f":
          f64Ty = fds[i]["signature"]["inputs"][0].copy()
      check not f64Ty.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "normal_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["dest"]["ty"] = f64Ty.copy()
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::normal_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination type is not bool")

    test "a mutated non-admitted collapsed callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var isAbsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "abs":
          isAbsIdx = i
      check isAbsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "normal_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* isAbsIdx
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::normal_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("abs destination type is not f64")

    test "a mutated non-Inherit collapsed is_normal safety stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "normal_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["safety"] = %* "Explicit"
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::normal_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("safety 'Explicit'")

    test "a mutated returned-place collapsed is_normal destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "normal_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["dest"]["kind"]["Local"] = %* 0
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::normal_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination is the return place")

    test "a mutated collapsed is_normal argument count stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "normal_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["args"] = %* []
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::normal_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument count outside the measured")

# ---------------------------------------------------------------------------
# Suite 7ae: v1.56 - closed-template rendering with the normal_else_neg_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.56 - closed-template Lean obligation rendering (collapsed is_normal)":

    test "the normal_else_neg_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::normal_else_neg_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::normal_else_neg_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def normal_else_neg_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7af: v1.56 - real Lean kernel check of the collapsed is_normal obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.56 - real Lean kernel check of the collapsed is_normal obligation":

    proc normalElseNegAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::normal_else_neg_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "normal_else_neg_f honest obligation accepted":
      check normalElseNegAccepts(
        "(is_normal(x) && result == 0.0) || (is_nan(x) && is_nan(result)) || (!is_normal(x) && !is_nan(x) && result == x)")

    test "normal_else_neg_f negative control: unconditional branch claims refused":
      check not normalElseNegAccepts("result == x")
      check not normalElseNegAccepts("result == 0.0")

    test "normal_else_neg_f negative control: finiteness and crossed branch claims refused":
      check not normalElseNegAccepts("is_finite(result)")
      check not normalElseNegAccepts(
        "(is_normal(x) && result == x) || (!is_normal(x) && result == 0.0)")

# ---------------------------------------------------------------------------
# Suite 7ag: v1.57 - measured collapsed f64::is_subnormal Call
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.57 - collapsed f64::is_subnormal intrinsic Call (rexIsSubnormal)":

    test "subnorm_else_neg_f lowers to rrvExpr with rexIsSubnormal under rexIte":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::subnorm_else_neg_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte:
            let e = s.rvalue.expr
            if e.cond.kind == rexIsSubnormal and
                e.cond.isSubnormalArg.kind == rexOperand and
                e.thenExpr.kind == rexOperand and
                e.elseExpr.kind == rexOperand and
                e.thenExpr.operand.kind == ropConstant and
                e.thenExpr.operand.ty.kind == rtyFloat:
              sawTree = true
              check e.cond.isSubnormalArg.operand.kind == ropCopy
              check e.cond.isSubnormalArg.operand.place == "x"
              check e.elseExpr.operand.place == "x"
              check e.thenExpr.operand.valueU64 == 0'u64
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        check d.body.kind == irIf
        if d.body.kind == irIf:
          let bv = irTypeBitVec64()
          check canonicalizePredicate(d.body.ifCond) ==
            canonicalizePredicate(rustF64IsSubnormalPredicate(irVar("x", bv)))
          check canonicalizePredicate(d.body.ifThen) ==
            canonicalizePredicate(irLit(0))
          check canonicalizePredicate(d.body.ifElse) ==
            canonicalizePredicate(irVar("x", bv))
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprIsSubnormal is additive tag 0x46 and an unknown tag fails closed":
      check rwExprIsSubnormal == 0x46'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "subnorm_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexIsSubnormal,
                isSubnormalArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x"))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexIsSubnormal
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x46'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexIsSubnormal derivation: Prop predicate and non-f64 operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "subnorm_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsSubnormal,
                     isSubnormalArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      check canonicalizePredicate(dGood.body.ifCond) ==
        canonicalizePredicate(rustF64IsSubnormalPredicate(irVar("x",
          irTypeBitVec64())))
      let cBad = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "subnorm_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsSubnormal,
                     isSubnormalArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBad = rustCanonicalToIr(cBad)
      check not dBad.ok
      check dBad.error.contains("collapsed f64 is_subnormal on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "subnorm_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustBoolType(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexIsSubnormal,
                     isSubnormalArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: subnorm_else_neg_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::subnorm_else_neg_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the subnorm_else_neg_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::subnorm_else_neg_f")
        check specs["axiom_f64_probe::subnorm_else_neg_f"]["post"].getStr() ==
          "(is_subnormal(x) && result == 0.0) || (is_nan(x) && is_nan(result)) || (!is_subnormal(x) && !is_nan(x) && result == x)"

    test "a mutated non-f64 collapsed is_subnormal argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "subnorm_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["args"][0]["Move"]["ty"] = boolTy.copy()
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::subnorm_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-bool collapsed is_subnormal destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var f64Ty: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "subnorm_else_neg_f":
          f64Ty = fds[i]["signature"]["inputs"][0].copy()
      check not f64Ty.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "subnorm_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["dest"]["ty"] = f64Ty.copy()
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::subnorm_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination type is not bool")

    test "a mutated non-admitted collapsed callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var isAbsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "abs":
          isAbsIdx = i
      check isAbsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "subnorm_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* isAbsIdx
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::subnorm_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("abs destination type is not f64")

    test "a mutated non-Inherit collapsed is_subnormal safety stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "subnorm_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["safety"] = %* "Explicit"
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::subnorm_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("safety 'Explicit'")

    test "a mutated returned-place collapsed is_subnormal destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "subnorm_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["dest"]["kind"]["Local"] = %* 0
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::subnorm_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("destination is the return place")

    test "a mutated collapsed is_subnormal argument count stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "subnorm_else_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              k["Call"]["call"]["args"] = %* []
              mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root,
        "axiom_f64_probe::subnorm_else_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument count outside the measured")

# ---------------------------------------------------------------------------
# Suite 7ah: v1.57 - closed-template rendering with the subnorm_else_neg_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.57 - closed-template Lean obligation rendering (collapsed is_subnormal)":

    test "the subnorm_else_neg_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::subnorm_else_neg_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::subnorm_else_neg_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def subnorm_else_neg_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7ai: v1.57 - real Lean kernel check of the collapsed is_subnormal obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.57 - real Lean kernel check of the collapsed is_subnormal obligation":

    proc subnormElseNegAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::subnorm_else_neg_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "subnorm_else_neg_f honest obligation accepted":
      check subnormElseNegAccepts(
        "(is_subnormal(x) && result == 0.0) || (is_nan(x) && is_nan(result)) || (!is_subnormal(x) && !is_nan(x) && result == x)")

    test "subnorm_else_neg_f negative control: unconditional branch claims refused":
      check not subnormElseNegAccepts("result == x")
      check not subnormElseNegAccepts("result == 0.0")

    test "subnorm_else_neg_f negative control: finiteness and crossed branch claims refused":
      check not subnormElseNegAccepts("is_finite(result)")
      check not subnormElseNegAccepts(
        "(is_subnormal(x) && result == x) || (!is_subnormal(x) && result == 0.0)")

# ---------------------------------------------------------------------------
# Suite 7aj: v1.58 - measured collapsed float negation UnaryOp Neg(Wrap)
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.58 - collapsed f64 negation UnaryOp Neg(Wrap) (rexF64Neg)":

    test "neg_else_id_f lowers to rrvExpr with rexF64Neg under rexIte":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_else_id_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawIte = false
        var sawNeg = false
        proc hasNeg(e: RustExpr): bool =
          if e == nil: return false
          if e.kind == rexF64Neg and e.negArg != nil and
              e.negArg.kind == rexOperand and
              e.negArg.operand.kind == ropCopy and e.negArg.operand.place == "x":
            return true
          if e.kind == rexIte:
            return hasNeg(e.thenExpr) or hasNeg(e.elseExpr)
          if e.kind == rexNot: return hasNeg(e.notArg)
          false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
            let e = s.rvalue.expr
            if e.kind == rexIte:
              sawIte = true
            if hasNeg(e):
              sawNeg = true
        check sawIte
        check sawNeg
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprF64Neg is additive tag 0x47 and an unknown tag fails closed":
      check rwExprF64Neg == 0x47'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "neg_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexF64Neg,
                negArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x"))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexF64Neg
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x47'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexF64Neg derivation: f64 sign flip and non-f64 operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "neg_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Neg,
                     negArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBad = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "neg_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Neg,
                     negArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBad = rustCanonicalToIr(cBad)
      check not dBad.ok
      check dBad.error.contains("collapsed f64 neg on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "neg_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Neg, negArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: neg_else_id_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::neg_else_id_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the neg_else_id_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::neg_else_id_f")
        check specs["axiom_f64_probe::neg_else_id_f"]["post"].getStr() ==
          "!is_finite(x) || result == neg(x)"

    test "a mutated non-f64 collapsed Neg operand stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "neg_else_id_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("UnaryOp"):
                rv["UnaryOp"][1]["Move"]["ty"] = boolTy.copy()
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::neg_else_id_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("UnaryOp Neg operand type is not f64")

    test "a mutated collapsed Neg form stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "neg_else_id_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("UnaryOp"):
                rv["UnaryOp"].elems[0] = %* {"Neg": "Unchecked"}
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::neg_else_id_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("UnaryOp Neg form")
      check r.reason.contains("(Wrap only)")

    test "a mutated collapsed Neg operand kind stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "neg_else_id_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("UnaryOp"):
                rv["UnaryOp"].elems[1] = %* {"Constant": 1}
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::neg_else_id_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("UnaryOp Neg operand kind")

    test "a mutated non-f64 collapsed Neg destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "neg_else_id_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Assign"):
              let rv = k["Assign"][1]
              if rv.hasKey("UnaryOp"):
                k["Assign"].elems[0]["ty"] = boolTy.copy()
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::neg_else_id_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("UnaryOp Neg inside the boolean Switch collapse requires an f64 destination")

# ---------------------------------------------------------------------------
# Suite 7ak: v1.58 - closed-template rendering with the neg_else_id_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.58 - closed-template Lean obligation rendering (collapsed f64 neg)":

    test "the neg_else_id_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_else_id_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::neg_else_id_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def neg_else_id_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7al: v1.58 - real Lean kernel check of the collapsed f64 neg obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.58 - real Lean kernel check of the collapsed f64 neg obligation":

    proc negElseIdAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_else_id_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "neg_else_id_f honest obligation accepted":
      check negElseIdAccepts(
        "!is_finite(x) || result == neg(x)")

    test "neg_else_id_f negative control: unconditional branch claims refused":
      check not negElseIdAccepts("result == x")
      check not negElseIdAccepts("result == 0.0")

# ---------------------------------------------------------------------------
# Suite 7am: v1.59 - measured collapsed f64::abs Call returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.59 - collapsed f64::abs Call returning into the return place (rexF64Abs)":

    test "abs_else_id_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64Abs(x), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_else_id_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte:
            let e = s.rvalue.expr
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64Abs and
                e.thenExpr.absArg.kind == rexOperand and
                e.thenExpr.absArg.operand.kind == ropCopy and
                e.thenExpr.absArg.operand.place == "x" and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprF64Abs is additive tag 0x48 and an unknown tag fails closed":
      check rwExprF64Abs == 0x48'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "abs_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexF64Abs,
                absArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x"))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexF64Abs
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x48'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexF64Abs derivation: f64 absolute value and non-f64 operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "abs_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Abs,
                     absArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBad = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "abs_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Abs,
                     absArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBad = rustCanonicalToIr(cBad)
      check not dBad.ok
      check dBad.error.contains("collapsed f64 abs on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "abs_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Abs, absArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: abs_else_id_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::abs_else_id_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the abs_else_id_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::abs_else_id_f")
        check specs["axiom_f64_probe::abs_else_id_f"]["post"].getStr() ==
          "is_nan(x) || result == abs(x) || result == x"

    test "a mutated non-return abs destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "abs_else_id_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "abs":
                k["Call"]["call"]["dest"]["kind"]["Local"] = %* 2
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_else_id_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_2'")

    test "a mutated non-admitted collapsed abs callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "abs_else_id_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "abs":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_else_id_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7an: v1.59 - closed-template rendering with the abs_else_id_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.59 - closed-template Lean obligation rendering (collapsed f64 abs)":

    test "the abs_else_id_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_else_id_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::abs_else_id_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def abs_else_id_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7ao: v1.59 - real Lean kernel check of the collapsed f64 abs obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.59 - real Lean kernel check of the collapsed f64 abs obligation":

    proc absElseIdAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_else_id_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "abs_else_id_f honest obligation accepted":
      check absElseIdAccepts(
        "is_nan(x) || result == abs(x) || result == x")

    test "abs_else_id_f negative control: unconditional branch claims refused":
      check not absElseIdAccepts("result == x")
      check not absElseIdAccepts("result == 0.0")

# ---------------------------------------------------------------------------
# Suite 7ap: v1.60 - measured collapsed f64::next_up Call returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.60 - collapsed f64::next_up Call returning into the return place (rexF64NextUp)":

    test "next_up_else_id_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64NextUp(x), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::next_up_else_id_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte:
            let e = s.rvalue.expr
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64NextUp and
                e.thenExpr.nextUpArg.kind == rexOperand and
                e.thenExpr.nextUpArg.operand.kind == ropCopy and
                e.thenExpr.nextUpArg.operand.place == "x" and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprF64NextUp is additive tag 0x49 and an unknown tag fails closed":
      check rwExprF64NextUp == 0x49'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "next_up_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexF64NextUp,
                nextUpArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x"))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexF64NextUp
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x49'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexF64NextUp derivation: f64 nextUp and non-f64 operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "next_up_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64NextUp,
                     nextUpArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBad = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "next_up_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64NextUp,
                     nextUpArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBad = rustCanonicalToIr(cBad)
      check not dBad.ok
      check dBad.error.contains("collapsed f64 next_up on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "next_up_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64NextUp, nextUpArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: next_up_else_id_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::next_up_else_id_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the next_up_else_id_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::next_up_else_id_f")
        check specs["axiom_f64_probe::next_up_else_id_f"]["post"].getStr() ==
          "!is_finite(x) || result == next_up(x)"

    test "a mutated non-return next_up destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "next_up_else_id_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "next_up":
                let dk = k["Call"]["call"]["dest"]["kind"]
                if dk.kind == JObject and dk.hasKey("Local"):
                  dk["Local"] = %* 2
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::next_up_else_id_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_2'")

    test "a mutated non-admitted collapsed next_up callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "next_up_else_id_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "next_up":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::next_up_else_id_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7aq: v1.60 - closed-template rendering with the next_up_else_id_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.60 - closed-template Lean obligation rendering (collapsed f64 next_up)":

    test "the next_up_else_id_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::next_up_else_id_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::next_up_else_id_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def next_up_else_id_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7ar: v1.60 - real Lean kernel check of the collapsed f64 next_up obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.60 - real Lean kernel check of the collapsed f64 next_up obligation":

    proc nextUpElseIdAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::next_up_else_id_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "next_up_else_id_f honest obligation accepted":
      check nextUpElseIdAccepts(
        "!is_finite(x) || result == next_up(x)")

    test "next_up_else_id_f negative control: unconditional branch claims refused":
      check not nextUpElseIdAccepts("result == x")
      check not nextUpElseIdAccepts("result == 0.0")
      check not nextUpElseIdAccepts("is_finite(result)")

# ---------------------------------------------------------------------------
# Suite 7as: v1.61 - measured collapsed f64::next_down Call returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.61 - collapsed f64::next_down Call returning into the return place (rexF64NextDown)":

    test "next_down_else_id_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64NextDown(x), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::next_down_else_id_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte:
            let e = s.rvalue.expr
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64NextDown and
                e.thenExpr.nextDownArg.kind == rexOperand and
                e.thenExpr.nextDownArg.operand.kind == ropCopy and
                e.thenExpr.nextDownArg.operand.place == "x" and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprF64NextDown is additive tag 0x4A and an unknown tag fails closed":
      check rwExprF64NextDown == 0x4A'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "next_down_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexF64NextDown,
                nextDownArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x"))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexF64NextDown
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x4A'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexF64NextDown derivation: f64 nextDown and non-f64 operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "next_down_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64NextDown,
                     nextDownArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBad = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "next_down_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64NextDown,
                     nextDownArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBad = rustCanonicalToIr(cBad)
      check not dBad.ok
      check dBad.error.contains("collapsed f64 next_down on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "next_down_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64NextDown, nextDownArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: next_down_else_id_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::next_down_else_id_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the next_down_else_id_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::next_down_else_id_f")
        check specs["axiom_f64_probe::next_down_else_id_f"]["post"].getStr() ==
          "!is_finite(x) || result == next_down(x)"

    test "a mutated non-return next_down destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "next_down_else_id_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "next_down":
                let dk = k["Call"]["call"]["dest"]["kind"]
                if dk.kind == JObject and dk.hasKey("Local"):
                  dk["Local"] = %* 2
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::next_down_else_id_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_2'")

    test "a mutated non-admitted collapsed next_down callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "next_down_else_id_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "next_down":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::next_down_else_id_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7at: v1.61 - closed-template rendering with the next_down_else_id_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.61 - closed-template Lean obligation rendering (collapsed f64 next_down)":

    test "the next_down_else_id_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::next_down_else_id_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::next_down_else_id_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def next_down_else_id_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7au: v1.61 - real Lean kernel check of the collapsed f64 next_down obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.61 - real Lean kernel check of the collapsed f64 next_down obligation":

    proc nextDownElseIdAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::next_down_else_id_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "next_down_else_id_f honest obligation accepted":
      check nextDownElseIdAccepts(
        "!is_finite(x) || result == next_down(x)")

    test "next_down_else_id_f negative control: unconditional branch claims refused":
      check not nextDownElseIdAccepts("result == x")
      check not nextDownElseIdAccepts("result == 0.0")
      check not nextDownElseIdAccepts("is_finite(result)")

# Suite 7av: v1.62 - measured collapsed f64::signum Call returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.62 - collapsed f64::signum Call returning into the return place (rexF64Signum)":

    test "signum_else_id_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64Signum(x), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::signum_else_id_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte:
            let e = s.rvalue.expr
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64Signum and
                e.thenExpr.signumArg.kind == rexOperand and
                e.thenExpr.signumArg.operand.kind == ropCopy and
                e.thenExpr.signumArg.operand.place == "x" and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprF64Signum is additive tag 0x4B and an unknown tag fails closed":
      check rwExprF64Signum == 0x4B'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "signum_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexF64Signum,
                signumArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x"))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexF64Signum
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x4B'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexF64Signum derivation: f64 signum and non-f64 operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "signum_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Signum,
                     signumArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBad = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "signum_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Signum,
                     signumArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBad = rustCanonicalToIr(cBad)
      check not dBad.ok
      check dBad.error.contains("collapsed f64 signum on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "signum_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Signum, signumArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: signum_else_id_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::signum_else_id_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the signum_else_id_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::signum_else_id_f")
        check specs["axiom_f64_probe::signum_else_id_f"]["post"].getStr() ==
          "!is_finite(x) || result == 1.0 || result == -1.0"

    test "a mutated non-return signum destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "signum_else_id_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "signum":
                let dk = k["Call"]["call"]["dest"]["kind"]
                if dk.kind == JObject and dk.hasKey("Local"):
                  dk["Local"] = %* 2
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::signum_else_id_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_2'")

    test "a mutated non-admitted collapsed signum callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "signum_else_id_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "signum":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::signum_else_id_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7aw: v1.62 - closed-template rendering with the signum_else_id_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.62 - closed-template Lean obligation rendering (collapsed f64 signum)":

    test "the signum_else_id_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::signum_else_id_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::signum_else_id_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def signum_else_id_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7ax: v1.62 - real Lean kernel check of the collapsed f64 signum obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.62 - real Lean kernel check of the collapsed f64 signum obligation":

    proc signumElseIdAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::signum_else_id_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "signum_else_id_f honest obligation accepted":
      check signumElseIdAccepts(
        "!is_finite(x) || result == 1.0 || result == -1.0")

    test "signum_else_id_f negative control: unconditional branch claims refused":
      check not signumElseIdAccepts("result == x")
      check not signumElseIdAccepts("result == 0.0")
      check not signumElseIdAccepts("is_finite(result)")

# Suite 7ay: v1.63 - measured collapsed Neg trait-method neg Call returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.63 - collapsed Neg trait-method neg Call returning into the return place (rexF64NegCall)":

    test "neg_call_else_id_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64NegCall(x), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_call_else_id_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte:
            let e = s.rvalue.expr
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64NegCall and
                e.thenExpr.negCallArg.kind == rexOperand and
                e.thenExpr.negCallArg.operand.kind == ropCopy and
                e.thenExpr.negCallArg.operand.place == "x" and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprF64NegCall is additive tag 0x4C and an unknown tag fails closed":
      check rwExprF64NegCall == 0x4C'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "neg_call_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexF64NegCall,
                negCallArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x"))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexF64NegCall
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x4C'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexF64NegCall derivation: f64 sign bit flip and non-f64 operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "neg_call_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64NegCall,
                     negCallArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBad = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "neg_call_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64NegCall,
                     negCallArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBad = rustCanonicalToIr(cBad)
      check not dBad.ok
      check dBad.error.contains("collapsed f64 neg call on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "neg_call_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64NegCall, negCallArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: neg_call_else_id_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::neg_call_else_id_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the neg_call_else_id_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::neg_call_else_id_f")
        check specs["axiom_f64_probe::neg_call_else_id_f"]["post"].getStr() ==
          "!is_finite(x) || result == neg(x)"

    test "a mutated non-return neg call destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "neg_call_else_id_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 5 and cname[4]["Ident"][0].getStr() == "neg":
                let dk = k["Call"]["call"]["dest"]["kind"]
                if dk.kind == JObject and dk.hasKey("Local"):
                  dk["Local"] = %* 2
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::neg_call_else_id_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_2'")

    test "a mutated non-admitted collapsed neg call callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "neg_call_else_id_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 5 and cname[4]["Ident"][0].getStr() == "neg":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::neg_call_else_id_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7az: v1.63 - closed-template rendering with the neg_call_else_id_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.63 - closed-template Lean obligation rendering (collapsed f64 neg call)":

    test "the neg_call_else_id_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_call_else_id_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::neg_call_else_id_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def neg_call_else_id_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7ba: v1.63 - real Lean kernel check of the collapsed f64 neg call obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.63 - real Lean kernel check of the collapsed f64 neg call obligation":

    proc negCallElseIdAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::neg_call_else_id_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "neg_call_else_id_f honest obligation accepted":
      check negCallElseIdAccepts(
        "!is_finite(x) || result == neg(x)")

    test "neg_call_else_id_f negative control: unconditional branch claims refused":
      check not negCallElseIdAccepts("result == x")
      check not negCallElseIdAccepts("result == 0.0")
      check not negCallElseIdAccepts("is_finite(result)")

# ---------------------------------------------------------------------------
# Suite 7bb: v1.64 - measured collapsed f64::copysign Call returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.64 - collapsed f64::copysign Call returning into the return place (rexF64CopySign)":

    const COPYSIGN_POST = "!is_finite(x) || result == copysign(x, 1.0)"

    proc copysignTree(s: RustStmt): RustExpr =
      if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
        s.rvalue.expr
      else:
        nil

    test "copysign_else_const_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64CopySign(x, 1.0), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_else_const_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = copysignTree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64CopySign and
                e.thenExpr.copySignMagArg.kind == rexOperand and
                e.thenExpr.copySignMagArg.operand.kind == ropCopy and
                e.thenExpr.copySignMagArg.operand.place == "x" and
                e.thenExpr.copySignSignArg.kind == rexOperand and
                e.thenExpr.copySignSignArg.operand.kind == ropConstant and
                e.thenExpr.copySignSignArg.operand.value == cast[int64](0x3FF0000000000000'u64) and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprF64CopySign is additive tag 0x4D and an unknown tag fails closed":
      check rwExprF64CopySign == 0x4D'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "copysign_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexF64CopySign,
                copySignMagArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x")),
                copySignSignArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropConstant, value: cast[int64](0x3FF0000000000000'u64),
                    ty: rustF64Type()))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexF64CopySign
        check dec.canonical.body[0].rvalue.expr.copySignSignArg.operand.value == cast[int64](0x3FF0000000000000'u64)
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x4D'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexF64CopySign derivation: f64 copysign and non-f64 operands refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "copysign_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64CopySign,
                     copySignMagArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     copySignSignArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FF0000000000000'u64), ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBadMag = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "copysign_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64CopySign,
                     copySignMagArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     copySignSignArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FF0000000000000'u64), ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      let dBadMag = rustCanonicalToIr(cBadMag)
      check not dBadMag.ok
      check dBadMag.error.contains("collapsed f64 copysign magnitude on non-f64 operand")
      let cBadSign = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "copysign_bad_sign", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64CopySign,
                     copySignMagArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     copySignSignArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: 1'i64, ty: rustU64Type()))))),
                RustStmt(kind: rskReturn)])
      let dBadSign = rustCanonicalToIr(cBadSign)
      check not dBadSign.ok
      check dBadSign.error.contains("collapsed f64 copysign sign on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "copysign_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64CopySign,
                     copySignMagArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     copySignSignArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: copysign_else_const_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::copysign_else_const_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the copysign_else_const_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::copysign_else_const_f")
        check specs["axiom_f64_probe::copysign_else_const_f"]["post"].getStr() ==
          COPYSIGN_POST

    test "a mutated non-return copysign destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "copysign_else_const_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "copysign":
                let dk = k["Call"]["call"]["dest"]["kind"]
                if dk.kind == JObject and dk.hasKey("Local"):
                  dk["Local"] = %* 2
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::copysign_else_const_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_2'")

    test "a mutated non-f64 place sign argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "copysign_else_const_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "copysign":
                var newArgs = newJArray()
                newArgs.add(k["Call"]["call"]["args"][0])
                newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::copysign_else_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-admitted collapsed copysign callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "copysign_else_const_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "copysign":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::copysign_else_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7bc: v1.64 - closed-template rendering with the copysign_else_const_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.64 - closed-template Lean obligation rendering (collapsed f64 copysign)":

    test "the copysign_else_const_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_else_const_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::copysign_else_const_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def copysign_else_const_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7bd: v1.64 - real Lean kernel check of the collapsed f64 copysign obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.64 - real Lean kernel check of the collapsed f64 copysign obligation":

    proc copySignElseConstAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_else_const_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "copysign_else_const_f honest obligation accepted":
      check copySignElseConstAccepts(
        "!is_finite(x) || result == copysign(x, 1.0)")

    test "copysign_else_const_f negative control: unconditional branch claims refused":
      check not copySignElseConstAccepts("result == x")
      check not copySignElseConstAccepts("result == 0.0")

# Suite 7be: v1.65 - measured collapsed f64::max Call returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.65 - collapsed f64::max Call returning into the return place (rexF64Max)":

    const MAX_POST = "!is_finite(x) || result == max(x, 0.5)"

    proc maxTree(s: RustStmt): RustExpr =
      if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
        s.rvalue.expr
      else:
        nil

    test "max_else_half_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64Max(x, 1.0), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_else_half_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = maxTree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64Max and
                e.thenExpr.maxLhsArg.kind == rexOperand and
                e.thenExpr.maxLhsArg.operand.kind == ropCopy and
                e.thenExpr.maxLhsArg.operand.place == "x" and
                e.thenExpr.maxRhsArg.kind == rexOperand and
                e.thenExpr.maxRhsArg.operand.kind == ropConstant and
                e.thenExpr.maxRhsArg.operand.value == cast[int64](0x3FE0000000000000'u64) and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprF64Max is additive tag 0x4E and an unknown tag fails closed":
      check rwExprF64Max == 0x4E'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "max_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexF64Max,
                maxLhsArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x")),
                maxRhsArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropConstant, value: cast[int64](0x3FE0000000000000'u64),
                    ty: rustF64Type()))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexF64Max
        check dec.canonical.body[0].rvalue.expr.maxRhsArg.operand.value == cast[int64](0x3FE0000000000000'u64)
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x4E'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexF64Max derivation: f64 max and non-f64 operands refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "max_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Max,
                     maxLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     maxRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FE0000000000000'u64), ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBadMag = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "max_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Max,
                     maxLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     maxRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FE0000000000000'u64), ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      let dBadMag = rustCanonicalToIr(cBadMag)
      check not dBadMag.ok
      check dBadMag.error.contains("collapsed f64 max lhs on non-f64 operand")
      let cBadSign = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "max_bad_rhs", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Max,
                     maxLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     maxRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: 1'i64, ty: rustU64Type()))))),
                RustStmt(kind: rskReturn)])
      let dBadSign = rustCanonicalToIr(cBadSign)
      check not dBadSign.ok
      check dBadSign.error.contains("collapsed f64 max rhs on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "max_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Max,
                     maxLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     maxRhsArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: max_else_half_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::max_else_half_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the max_else_half_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::max_else_half_f")
        check specs["axiom_f64_probe::max_else_half_f"]["post"].getStr() ==
          MAX_POST

    test "a mutated non-return max destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "max_else_half_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "max":
                let dk = k["Call"]["call"]["dest"]["kind"]
                if dk.kind == JObject and dk.hasKey("Local"):
                  dk["Local"] = %* 2
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_else_half_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_2'")

    test "a mutated non-f64 place rhs argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "max_else_half_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "max":
                var newArgs = newJArray()
                newArgs.add(k["Call"]["call"]["args"][0])
                newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_else_half_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-admitted collapsed max callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "max_else_half_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "max":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_else_half_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7bf: v1.65 - closed-template rendering with the max_else_half_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.65 - closed-template Lean obligation rendering (collapsed f64 max)":

    test "the max_else_half_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_else_half_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::max_else_half_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def max_else_half_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7bg: v1.65 - real Lean kernel check of the collapsed f64 max obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.65 - real Lean kernel check of the collapsed f64 max obligation":

    proc maxElseHalfAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_else_half_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "max_else_half_f honest obligation accepted":
      check maxElseHalfAccepts(
        "!is_finite(x) || result == max(x, 0.5)")

    test "max_else_half_f negative control: unconditional branch claims refused":
      check not maxElseHalfAccepts("result == x")
      check not maxElseHalfAccepts("result == 0.0")

# Suite 7bh: v1.66 - measured collapsed f64::min Call returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.66 - collapsed f64::min Call returning into the return place (rexF64Min)":

    const MAX_POST = "!is_finite(x) || result == min(x, 0.5)"

    proc minTree(s: RustStmt): RustExpr =
      if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
        s.rvalue.expr
      else:
        nil

    test "min_else_half_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64Min(x, 1.0), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::min_else_half_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = minTree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64Min and
                e.thenExpr.minLhsArg.kind == rexOperand and
                e.thenExpr.minLhsArg.operand.kind == ropCopy and
                e.thenExpr.minLhsArg.operand.place == "x" and
                e.thenExpr.minRhsArg.kind == rexOperand and
                e.thenExpr.minRhsArg.operand.kind == ropConstant and
                e.thenExpr.minRhsArg.operand.value == cast[int64](0x3FE0000000000000'u64) and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprF64Min is additive tag 0x4F and an unknown tag fails closed":
      check rwExprF64Min == 0x4F'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "min_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexF64Min,
                minLhsArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x")),
                minRhsArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropConstant, value: cast[int64](0x3FE0000000000000'u64),
                    ty: rustF64Type()))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexF64Min
        check dec.canonical.body[0].rvalue.expr.minRhsArg.operand.value == cast[int64](0x3FE0000000000000'u64)
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x4F'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexF64Min derivation: f64 min and non-f64 operands refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "min_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Min,
                     minLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     minRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FE0000000000000'u64), ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBadMag = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "min_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Min,
                     minLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     minRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FE0000000000000'u64), ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      let dBadMag = rustCanonicalToIr(cBadMag)
      check not dBadMag.ok
      check dBadMag.error.contains("collapsed f64 min lhs on non-f64 operand")
      let cBadSign = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "min_bad_rhs", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Min,
                     minLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     minRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: 1'i64, ty: rustU64Type()))))),
                RustStmt(kind: rskReturn)])
      let dBadSign = rustCanonicalToIr(cBadSign)
      check not dBadSign.ok
      check dBadSign.error.contains("collapsed f64 min rhs on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "min_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Min,
                     minLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     minRhsArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: min_else_half_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::min_else_half_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the min_else_half_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::min_else_half_f")
        check specs["axiom_f64_probe::min_else_half_f"]["post"].getStr() ==
          MAX_POST

    test "a mutated non-return min destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "min_else_half_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "min":
                let dk = k["Call"]["call"]["dest"]["kind"]
                if dk.kind == JObject and dk.hasKey("Local"):
                  dk["Local"] = %* 2
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::min_else_half_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_2'")

    test "a mutated non-f64 place rhs argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "min_else_half_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "min":
                var newArgs = newJArray()
                newArgs.add(k["Call"]["call"]["args"][0])
                newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::min_else_half_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-admitted collapsed min callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "min_else_half_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "min":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::min_else_half_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7bi: v1.66 - closed-template rendering with the min_else_half_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.66 - closed-template Lean obligation rendering (collapsed f64 min)":

    test "the min_else_half_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::min_else_half_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::min_else_half_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def min_else_half_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7bj: v1.66 - real Lean kernel check of the collapsed f64 min obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.66 - real Lean kernel check of the collapsed f64 min obligation":

    proc minElseHalfAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::min_else_half_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "min_else_half_f honest obligation accepted":
      check minElseHalfAccepts(
        "!is_finite(x) || result == min(x, 0.5)")

    test "min_else_half_f negative control: unconditional branch claims refused":
      check not minElseHalfAccepts("result == x")
      check not minElseHalfAccepts("result == 0.0")

# Suite 7bk: v1.67 - measured collapsed f64::clamp Call returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.67 - collapsed f64::clamp Call returning into the return place (rexF64Clamp)":

    const CLAMP_POST = "!is_finite(x) || result == clamp(x, 0.0, 1.0)"

    proc clampTree(s: RustStmt): RustExpr =
      if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
        s.rvalue.expr
      else:
        nil

    test "clamp_else_const_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64Clamp(x, 0.0, 1.0), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::clamp_else_const_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = clampTree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64Clamp and
                e.thenExpr.clampXArg.kind == rexOperand and
                e.thenExpr.clampXArg.operand.kind == ropCopy and
                e.thenExpr.clampXArg.operand.place == "x" and
                e.thenExpr.clampLoArg.kind == rexOperand and
                e.thenExpr.clampLoArg.operand.kind == ropConstant and
                e.thenExpr.clampLoArg.operand.value == 0'i64 and
                e.thenExpr.clampLoArg.operand.ty.kind == rtyFloat and
                e.thenExpr.clampHiArg.kind == rexOperand and
                e.thenExpr.clampHiArg.operand.kind == ropConstant and
                e.thenExpr.clampHiArg.operand.value == cast[int64](0x3FF0000000000000'u64) and
                e.thenExpr.clampHiArg.operand.ty.kind == rtyFloat and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "rwExprF64Clamp is additive tag 0x50 and an unknown tag fails closed":
      check rwExprF64Clamp == 0x50'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "clamp_of_x",
        returnPlace: "_0", failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[
          RustStmt(kind: rskAssign, dest: "_0",
            rvalue: RustRvalue(kind: rrvExpr,
              expr: RustExpr(kind: rexF64Clamp,
                clampXArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropCopy, place: "x")),
                clampLoArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropConstant, value: 0'i64,
                    ty: rustF64Type())),
                clampHiArg: RustExpr(kind: rexOperand,
                  operand: RustOperand(kind: ropConstant, value: cast[int64](0x3FF0000000000000'u64),
                    ty: rustF64Type()))))),
          RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexF64Clamp
        check dec.canonical.body[0].rvalue.expr.clampLoArg.operand.value == 0'i64
        check dec.canonical.body[0].rvalue.expr.clampHiArg.operand.value == cast[int64](0x3FF0000000000000'u64)
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x50'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexF64Clamp derivation: f64 clamp and non-f64 operands refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "clamp_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Clamp,
                     clampXArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     clampLoArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: 0'i64, ty: rustF64Type())),
                     clampHiArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FF0000000000000'u64), ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBadX = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "clamp_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Clamp,
                     clampXArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     clampLoArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: 0'i64, ty: rustF64Type())),
                     clampHiArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FF0000000000000'u64), ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      let dBadX = rustCanonicalToIr(cBadX)
      check not dBadX.ok
      check dBadX.error.contains("collapsed f64 clamp value on non-f64 operand")
      let cBadHi = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "clamp_bad_hi", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Clamp,
                     clampXArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     clampLoArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: 0'i64, ty: rustF64Type())),
                     clampHiArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: 1'i64, ty: rustU64Type()))))),
                RustStmt(kind: rskReturn)])
      let dBadHi = rustCanonicalToIr(cBadHi)
      check not dBadHi.ok
      check dBadHi.error.contains("collapsed f64 clamp hi on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "clamp_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Clamp,
                     clampXArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     clampLoArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: 0'i64, ty: rustF64Type())),
                     clampHiArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: clamp_else_const_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::clamp_else_const_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the clamp_else_const_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::clamp_else_const_f")
        check specs["axiom_f64_probe::clamp_else_const_f"]["post"].getStr() ==
          CLAMP_POST

    test "a mutated non-return clamp destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "clamp_else_const_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "clamp":
                let dk = k["Call"]["call"]["dest"]["kind"]
                if dk.kind == JObject and dk.hasKey("Local"):
                  dk["Local"] = %* 2
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::clamp_else_const_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_2'")

    test "a mutated place value argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "clamp_else_const_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "clamp":
                var newArgs = newJArray()
                newArgs.add(%* {"Const": {"Deduplicated": 1}})
                newArgs.add(k["Call"]["call"]["args"][1])
                newArgs.add(k["Call"]["call"]["args"][2])
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::clamp_else_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("clamp value kind 'Const'")
      check r.reason.contains("typed f64 place only")

    test "a mutated non-f64 place hi bound stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "clamp_else_const_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "clamp":
                var newArgs = newJArray()
                newArgs.add(k["Call"]["call"]["args"][0])
                newArgs.add(k["Call"]["call"]["args"][1])
                newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::clamp_else_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-admitted collapsed clamp callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "clamp_else_const_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "clamp":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::clamp_else_const_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7bl: v1.67 - closed-template rendering with the clamp_else_const_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.67 - closed-template Lean obligation rendering (collapsed f64 clamp)":

    test "the clamp_else_const_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::clamp_else_const_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::clamp_else_const_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def clamp_else_const_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7bm: v1.67 - real Lean kernel check of the collapsed f64 clamp obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.67 - real Lean kernel check of the collapsed f64 clamp obligation":

    proc clampElseConstAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::clamp_else_const_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "clamp_else_const_f honest obligation accepted":
      check clampElseConstAccepts(
        "!is_finite(x) || result == clamp(x, 0.0, 1.0)")

    test "clamp_else_const_f negative control: unconditional branch claims refused":
      check not clampElseConstAccepts("result == x")
      check not clampElseConstAccepts("result == 0.0")

# ---------------------------------------------------------------------------
# Suite 7bn: v1.68 - measured collapsed f64::max two-place Call returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.68 - collapsed f64::max two-place Call returning into the return place (rexF64Max)":

    const MAX_POST = "!is_finite(x) || result == max(x, x)"

    proc maxTree(s: RustStmt): RustExpr =
      if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
        s.rvalue.expr
      else:
        nil

    proc maxTwoPlaceCanonical(): RustCanonical =
      RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "max2_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Max,
                     maxLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     maxRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])

    test "max_else_place_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64Max(x, x), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_else_place_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = maxTree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64Max and
                e.thenExpr.maxLhsArg.kind == rexOperand and
                e.thenExpr.maxLhsArg.operand.kind == ropCopy and
                e.thenExpr.maxLhsArg.operand.place == "x" and
                e.thenExpr.maxRhsArg.kind == rexOperand and
                e.thenExpr.maxRhsArg.operand.kind == ropCopy and
                e.thenExpr.maxRhsArg.operand.place == "x" and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "the two-place rexF64Max reuses tag 0x4E and round-trips on the wire":
      check rwExprF64Max == 0x4E'u8
      let c = maxTwoPlaceCanonical()
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexF64Max
        check dec.canonical.body[0].rvalue.expr.maxRhsArg.operand.kind == ropCopy
        check dec.canonical.body[0].rvalue.expr.maxRhsArg.operand.place == "x"
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x4E'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexF64Max two-place derivation: f64 max and non-f64 operands refused":
      let cGood = maxTwoPlaceCanonical()
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBadLhs = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "max2_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Max,
                     maxLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     maxRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBadLhs = rustCanonicalToIr(cBadLhs)
      check not dBadLhs.ok
      check dBadLhs.error.contains("collapsed f64 max lhs on non-f64 operand")
      let cBadRhs = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "max2_bad_rhs", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Max,
                     maxLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     maxRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: 1'i64, ty: rustU64Type()))))),
                RustStmt(kind: rskReturn)])
      let dBadRhs = rustCanonicalToIr(cBadRhs)
      check not dBadRhs.ok
      check dBadRhs.error.contains("collapsed f64 max rhs on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "max2_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Max,
                     maxLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     maxRhsArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: max_else_place_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::max_else_place_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the max_else_place_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::max_else_place_f")
        check specs["axiom_f64_probe::max_else_place_f"]["post"].getStr() ==
          MAX_POST

    test "a mutated non-return max destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "max_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "max":
                let dk = k["Call"]["call"]["dest"]["kind"]
                if dk.kind == JObject and dk.hasKey("Local"):
                  dk["Local"] = %* 2
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_else_place_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_2'")

    test "a mutated exact f64 constant lhs argument is admitted (v1.75)":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "max_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "max":
                var newArgs = newJArray()
                newArgs.add(%* {"Const": {"Deduplicated": 8}})
                newArgs.add(k["Call"]["call"]["args"][1])
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_else_place_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        var sawConstLhs = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte and
              s.rvalue.expr.thenExpr.kind == rexF64Max:
            let lhs = s.rvalue.expr.thenExpr.maxLhsArg
            if lhs.kind == rexOperand and lhs.operand.kind == ropConstant and
                lhs.operand.value == 4607182418800017408'i64 and
                s.rvalue.expr.thenExpr.maxRhsArg.kind == rexOperand and
                s.rvalue.expr.thenExpr.maxRhsArg.operand.place == "x":
              sawConstLhs = true
        check sawConstLhs

    test "a mutated non-f64 integer constant lhs stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "max_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "max":
                var newArgs = newJArray()
                newArgs.add(%* {"Const": {"Deduplicated": 11}})
                newArgs.add(k["Call"]["call"]["args"][1])
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_else_place_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("max lhs constant type is not f64")

    test "a mutated non-f64 lhs place stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "max_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "max":
                var newArgs = newJArray()
                newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
                newArgs.add(k["Call"]["call"]["args"][1])
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_else_place_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-admitted collapsed max callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "max_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "max":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_else_place_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7bo: v1.68 - closed-template rendering with the max_else_place_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.68 - closed-template Lean obligation rendering (collapsed f64 max two-place)":

    test "the max_else_place_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_else_place_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::max_else_place_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def max_else_place_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7bp: v1.68 - real Lean kernel check of the collapsed f64 max two-place obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.68 - real Lean kernel check of the collapsed f64 max two-place obligation":

    proc maxElsePlaceAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_else_place_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "max_else_place_f honest obligation accepted":
      check maxElsePlaceAccepts(
        "!is_finite(x) || result == max(x, x)")

    test "max_else_place_f negative control: unconditional branch claims refused":
      check not maxElsePlaceAccepts("result == x")
      check not maxElsePlaceAccepts("result == 0.0")
      check not maxElsePlaceAccepts("result == max(x, 0.5)")

# Suite 7bq: v1.69 - measured collapsed f64::min two-place Call returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.69 - collapsed f64::min two-place Call returning into the return place (rexF64Min)":

    const MIN_POST = "!is_finite(x) || result == min(x, x)"

    proc minTree(s: RustStmt): RustExpr =
      if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
        s.rvalue.expr
      else:
        nil

    proc minTwoPlaceCanonical(): RustCanonical =
      RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "min2_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Min,
                     minLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     minRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])

    test "min_else_place_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64Min(x, x), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::min_else_place_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = minTree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64Min and
                e.thenExpr.minLhsArg.kind == rexOperand and
                e.thenExpr.minLhsArg.operand.kind == ropCopy and
                e.thenExpr.minLhsArg.operand.place == "x" and
                e.thenExpr.minRhsArg.kind == rexOperand and
                e.thenExpr.minRhsArg.operand.kind == ropCopy and
                e.thenExpr.minRhsArg.operand.place == "x" and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "the two-place rexF64Min reuses tag 0x4F and round-trips on the wire":
      check rwExprF64Min == 0x4F'u8
      let c = minTwoPlaceCanonical()
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexF64Min
        check dec.canonical.body[0].rvalue.expr.minRhsArg.operand.kind == ropCopy
        check dec.canonical.body[0].rvalue.expr.minRhsArg.operand.place == "x"
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x4F'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexF64Min two-place derivation: f64 min and non-f64 operands refused":
      let cGood = minTwoPlaceCanonical()
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBadLhs = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "min2_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Min,
                     minLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     minRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBadLhs = rustCanonicalToIr(cBadLhs)
      check not dBadLhs.ok
      check dBadLhs.error.contains("collapsed f64 min lhs on non-f64 operand")
      let cBadRhs = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "min2_bad_rhs", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Min,
                     minLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     minRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: 1'i64, ty: rustU64Type()))))),
                RustStmt(kind: rskReturn)])
      let dBadRhs = rustCanonicalToIr(cBadRhs)
      check not dBadRhs.ok
      check dBadRhs.error.contains("collapsed f64 min rhs on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "min2_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Min,
                     minLhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     minRhsArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: min_else_place_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::min_else_place_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the min_else_place_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::min_else_place_f")
        check specs["axiom_f64_probe::min_else_place_f"]["post"].getStr() ==
          MIN_POST

    test "a mutated non-return min destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "min_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "min":
                let dk = k["Call"]["call"]["dest"]["kind"]
                if dk.kind == JObject and dk.hasKey("Local"):
                  dk["Local"] = %* 2
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::min_else_place_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_2'")

    test "a mutated exact f64 constant lhs argument is admitted (v1.75)":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "min_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "min":
                var newArgs = newJArray()
                newArgs.add(%* {"Const": {"Deduplicated": 8}})
                newArgs.add(k["Call"]["call"]["args"][1])
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::min_else_place_f")
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        var sawConstLhs = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvExpr and
              s.rvalue.expr.kind == rexIte and
              s.rvalue.expr.thenExpr.kind == rexF64Min:
            let lhs = s.rvalue.expr.thenExpr.minLhsArg
            if lhs.kind == rexOperand and lhs.operand.kind == ropConstant and
                lhs.operand.value == 4607182418800017408'i64 and
                s.rvalue.expr.thenExpr.minRhsArg.kind == rexOperand and
                s.rvalue.expr.thenExpr.minRhsArg.operand.place == "x":
              sawConstLhs = true
        check sawConstLhs

    test "a mutated non-f64 integer constant lhs stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "min_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "min":
                var newArgs = newJArray()
                newArgs.add(%* {"Const": {"Deduplicated": 11}})
                newArgs.add(k["Call"]["call"]["args"][1])
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::min_else_place_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("min lhs constant type is not f64")

    test "a mutated non-f64 lhs place stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "min_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "min":
                var newArgs = newJArray()
                newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
                newArgs.add(k["Call"]["call"]["args"][1])
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::min_else_place_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-admitted collapsed min callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "min_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "min":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::min_else_place_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7br: v1.69 - closed-template rendering with the min_else_place_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.69 - closed-template Lean obligation rendering (collapsed f64 min two-place)":

    test "the min_else_place_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::min_else_place_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::min_else_place_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def min_else_place_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7bs: v1.69 - real Lean kernel check of the collapsed f64 min two-place obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.69 - real Lean kernel check of the collapsed f64 min two-place obligation":

    proc minElsePlaceAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::min_else_place_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "min_else_place_f honest obligation accepted":
      check minElsePlaceAccepts(
        "!is_finite(x) || result == min(x, x)")

    test "min_else_place_f negative control: unconditional branch claims refused":
      check not minElsePlaceAccepts("result == x")
      check not minElsePlaceAccepts("result == 0.0")
      check not minElsePlaceAccepts("result == min(x, 0.5)")

# Suite 7bt: v1.70 - measured collapsed f64::copysign two-place Call returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.70 - collapsed f64::copysign two-place Call returning into the return place (rexF64CopySign)":

    const COPYSIGN_POST = "!is_finite(x) || result == copysign(x, x)"

    proc copysignTree(s: RustStmt): RustExpr =
      if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
        s.rvalue.expr
      else:
        nil

    proc copysignTwoPlaceCanonical(): RustCanonical =
      RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "copysign2_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64CopySign,
                     copySignMagArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     copySignSignArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])

    test "copysign_else_place_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64CopySign(x, x), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_else_place_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = copysignTree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64CopySign and
                e.thenExpr.copySignMagArg.kind == rexOperand and
                e.thenExpr.copySignMagArg.operand.kind == ropCopy and
                e.thenExpr.copySignMagArg.operand.place == "x" and
                e.thenExpr.copySignSignArg.kind == rexOperand and
                e.thenExpr.copySignSignArg.operand.kind == ropCopy and
                e.thenExpr.copySignSignArg.operand.place == "x" and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "the two-place rexF64CopySign reuses tag 0x4D and round-trips on the wire":
      check rwExprF64CopySign == 0x4D'u8
      let c = copysignTwoPlaceCanonical()
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexF64CopySign
        check dec.canonical.body[0].rvalue.expr.copySignSignArg.operand.kind == ropCopy
        check dec.canonical.body[0].rvalue.expr.copySignSignArg.operand.place == "x"
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x4D'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexF64CopySign two-place derivation: f64 copysign and non-f64 operands refused":
      let cGood = copysignTwoPlaceCanonical()
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBadLhs = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "copysign2_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64CopySign,
                     copySignMagArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     copySignSignArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBadLhs = rustCanonicalToIr(cBadLhs)
      check not dBadLhs.ok
      check dBadLhs.error.contains("collapsed f64 copysign magnitude on non-f64 operand")
      let cBadRhs = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "copysign2_bad_sign", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64CopySign,
                     copySignMagArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     copySignSignArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: 1'i64, ty: rustU64Type()))))),
                RustStmt(kind: rskReturn)])
      let dBadRhs = rustCanonicalToIr(cBadRhs)
      check not dBadRhs.ok
      check dBadRhs.error.contains("collapsed f64 copysign sign on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "copysign2_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64CopySign,
                     copySignMagArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     copySignSignArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: copysign_else_place_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::copysign_else_place_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the copysign_else_place_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::copysign_else_place_f")
        check specs["axiom_f64_probe::copysign_else_place_f"]["post"].getStr() ==
          COPYSIGN_POST

    test "a mutated non-return copysign destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "copysign_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "copysign":
                let dk = k["Call"]["call"]["dest"]["kind"]
                if dk.kind == JObject and dk.hasKey("Local"):
                  dk["Local"] = %* 2
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::copysign_else_place_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_2'")

    test "a mutated constant lhs argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "copysign_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "copysign":
                var newArgs = newJArray()
                newArgs.add(%* {"Const": {"Deduplicated": 1}})
                newArgs.add(k["Call"]["call"]["args"][1])
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::copysign_else_place_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("copysign magnitude kind 'Const'")
      check r.reason.contains("typed f64 place only")

    test "a mutated non-f64 lhs place stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "copysign_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "copysign":
                var newArgs = newJArray()
                newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
                newArgs.add(k["Call"]["call"]["args"][1])
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::copysign_else_place_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-admitted collapsed copysign callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "copysign_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "copysign":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::copysign_else_place_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7bu: v1.70 - closed-template rendering with the copysign_else_place_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.70 - closed-template Lean obligation rendering (collapsed f64 copysign two-place)":

    test "the copysign_else_place_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_else_place_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::copysign_else_place_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def copysign_else_place_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7bv: v1.70 - real Lean kernel check of the collapsed f64 copysign two-place obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.70 - real Lean kernel check of the collapsed f64 copysign two-place obligation":

    proc copysignElsePlaceAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_else_place_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "copysign_else_place_f honest obligation accepted":
      check copysignElsePlaceAccepts(
        "!is_finite(x) || result == copysign(x, x)")

    test "copysign_else_place_f negative control: unconditional branch claims refused":
      check not copysignElsePlaceAccepts("result == x")
      check not copysignElsePlaceAccepts("result == 0.0")
      check not copysignElsePlaceAccepts("result == copysign(x, 1.0)")

# ---------------------------------------------------------------------------
# Suite 7bw: v1.71 - measured collapsed f64::clamp three-place Call returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.71 - collapsed f64::clamp three-place Call returning into the return place (rexF64Clamp)":

    const CLAMP3_POST = "!is_finite(x) || result == clamp(x, x, x)"

    proc clampTree(s: RustStmt): RustExpr =
      if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
        s.rvalue.expr
      else:
        nil

    proc clampThreePlaceCanonical(): RustCanonical =
      RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "clamp3_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Clamp,
                     clampXArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     clampLoArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     clampHiArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])

    test "clamp_else_place_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64Clamp(x, x, x), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::clamp_else_place_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = clampTree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64Clamp and
                e.thenExpr.clampXArg.kind == rexOperand and
                e.thenExpr.clampXArg.operand.kind == ropCopy and
                e.thenExpr.clampXArg.operand.place == "x" and
                e.thenExpr.clampLoArg.kind == rexOperand and
                e.thenExpr.clampLoArg.operand.kind == ropCopy and
                e.thenExpr.clampLoArg.operand.place == "x" and
                e.thenExpr.clampHiArg.kind == rexOperand and
                e.thenExpr.clampHiArg.operand.kind == ropCopy and
                e.thenExpr.clampHiArg.operand.place == "x" and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "the three-place rexF64Clamp reuses tag 0x50 and round-trips on the wire":
      check rwExprF64Clamp == 0x50'u8
      let c = clampThreePlaceCanonical()
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        check dec.canonical.body[0].rvalue.expr.kind == rexF64Clamp
        check dec.canonical.body[0].rvalue.expr.clampLoArg.operand.place == "x"
        check dec.canonical.body[0].rvalue.expr.clampHiArg.operand.place == "x"
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x50'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "rexF64Clamp three-place derivation: f64 clamp and non-f64 operands refused":
      let cGood = clampThreePlaceCanonical()
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBadX = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "clamp3_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Clamp,
                     clampXArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     clampLoArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     clampHiArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x"))))),
                RustStmt(kind: rskReturn)])
      let dBadX = rustCanonicalToIr(cBadX)
      check not dBadX.ok
      check dBadX.error.contains("collapsed f64 clamp value on non-f64 operand")
      let cBadHi = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "clamp3_bad_hi", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Clamp,
                     clampXArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     clampLoArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     clampHiArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: 1'i64, ty: rustU64Type()))))),
                RustStmt(kind: rskReturn)])
      let dBadHi = rustCanonicalToIr(cBadHi)
      check not dBadHi.ok
      check dBadHi.error.contains("collapsed f64 clamp hi on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "clamp3_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Clamp,
                     clampXArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     clampLoArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropCopy, place: "x")),
                     clampHiArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: clamp_else_place_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root,
          "axiom_f64_probe::clamp_else_place_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the clamp_else_place_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::clamp_else_place_f")
        check specs["axiom_f64_probe::clamp_else_place_f"]["post"].getStr() ==
          CLAMP3_POST

    test "a mutated non-return clamp destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "clamp_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "clamp":
                let dk = k["Call"]["call"]["dest"]["kind"]
                if dk.kind == JObject and dk.hasKey("Local"):
                  dk["Local"] = %* 2
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::clamp_else_place_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_2'")

    test "a mutated constant value argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "clamp_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "clamp":
                var newArgs = newJArray()
                newArgs.add(%* {"Const": {"Deduplicated": 1}})
                newArgs.add(k["Call"]["call"]["args"][1])
                newArgs.add(k["Call"]["call"]["args"][2])
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::clamp_else_place_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("clamp value kind 'Const'")
      check r.reason.contains("typed f64 place only")

    test "a mutated non-f64 value place stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "clamp_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "clamp":
                var newArgs = newJArray()
                newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
                newArgs.add(k["Call"]["call"]["args"][1])
                newArgs.add(k["Call"]["call"]["args"][2])
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::clamp_else_place_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-f64 lo bound stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "clamp_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "clamp":
                var newArgs = newJArray()
                newArgs.add(k["Call"]["call"]["args"][0])
                newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
                newArgs.add(k["Call"]["call"]["args"][2])
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::clamp_else_place_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-f64 hi bound stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "clamp_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "clamp":
                var newArgs = newJArray()
                newArgs.add(k["Call"]["call"]["args"][0])
                newArgs.add(k["Call"]["call"]["args"][1])
                newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::clamp_else_place_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-admitted collapsed clamp callee stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "clamp_else_place_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "clamp":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::clamp_else_place_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7bx: v1.71 - closed-template rendering with the clamp_else_place_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.71 - closed-template Lean obligation rendering (collapsed f64 clamp three-place)":

    test "the clamp_else_place_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::clamp_else_place_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::clamp_else_place_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def clamp_else_place_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7by: v1.71 - real Lean kernel check of the collapsed f64 clamp three-place obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.71 - real Lean kernel check of the collapsed f64 clamp three-place obligation":

    proc clampElsePlaceAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::clamp_else_place_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "clamp_else_place_f honest obligation accepted":
      check clampElsePlaceAccepts(
        "!is_finite(x) || result == clamp(x, x, x)")

    test "clamp_else_place_f negative control: unconditional branch claims refused":
      check not clampElsePlaceAccepts("result == x")
      check not clampElsePlaceAccepts("result == 0.0")
      check not clampElsePlaceAccepts("result == clamp(x, 0.0, 1.0)")

# ---------------------------------------------------------------------------
# Suite 7bz: v1.72 - measured collapsed nested Call (abs binding a fresh
# non-return f64 place consumed by max) returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.72 - collapsed nested f64::abs -> f64::max Call returning into the return place (rexF64Max over rexF64Abs)":

    const NESTPOST = "!is_finite(x) || result == max(abs(x), 1.0)"

    proc nestTree(s: RustStmt): RustExpr =
      if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
        s.rvalue.expr
      else:
        nil

    test "abs_then_max_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64Max(rexF64Abs(x), 1.0), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_then_max_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = nestTree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64Max and
                e.thenExpr.maxLhsArg.kind == rexF64Abs and
                e.thenExpr.maxLhsArg.absArg.kind == rexOperand and
                e.thenExpr.maxLhsArg.absArg.operand.kind == ropCopy and
                e.thenExpr.maxLhsArg.absArg.operand.place == "x" and
                e.thenExpr.maxRhsArg.kind == rexOperand and
                e.thenExpr.maxRhsArg.operand.kind == ropConstant and
                e.thenExpr.maxRhsArg.operand.value == cast[int64](0x3FF0000000000000'u64) and
                e.thenExpr.maxRhsArg.operand.ty.kind == rtyFloat and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "the nested rexF64Max(rexF64Abs(x), 1.0) reuses tags 0x4E / 0x48 and round-trips on the wire":
      check rwExprF64Max == 0x4E'u8
      check rwExprF64Abs == 0x48'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_abs_max_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Max,
                     maxLhsArg: RustExpr(kind: rexF64Abs,
                       absArg: RustExpr(kind: rexOperand,
                         operand: RustOperand(kind: ropCopy, place: "x"))),
                     maxRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FF0000000000000'u64),
                         ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        let e = dec.canonical.body[0].rvalue.expr
        check e.kind == rexF64Max
        check e.maxLhsArg.kind == rexF64Abs
        check e.maxLhsArg.absArg.operand.place == "x"
        check e.maxRhsArg.operand.value == cast[int64](0x3FF0000000000000'u64)
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x48'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "nested rexF64Max derivation: f64 nested max over abs and non-f64 inner operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_abs_max_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Max,
                     maxLhsArg: RustExpr(kind: rexF64Abs,
                       absArg: RustExpr(kind: rexOperand,
                         operand: RustOperand(kind: ropCopy, place: "x"))),
                     maxRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FF0000000000000'u64),
                         ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBadInner = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_abs_max_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Max,
                     maxLhsArg: RustExpr(kind: rexF64Abs,
                       absArg: RustExpr(kind: rexOperand,
                         operand: RustOperand(kind: ropCopy, place: "x"))),
                     maxRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FF0000000000000'u64),
                         ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      let dBadInner = rustCanonicalToIr(cBadInner)
      check not dBadInner.ok
      check dBadInner.error.contains("collapsed f64 abs on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_abs_max_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Max,
                     maxLhsArg: RustExpr(kind: rexF64Abs, absArg: nil),
                     maxRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FF0000000000000'u64),
                         ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: abs_then_max_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_then_max_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the abs_then_max_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::abs_then_max_f")
        check specs["axiom_f64_probe::abs_then_max_f"]["post"].getStr() ==
          NESTPOST

    test "a mutated non-f64 inner abs destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "abs_then_max_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "abs":
                k["Call"]["call"]["dest"]["ty"] = boolTy.copy()
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_max_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("abs destination type is not f64")

    test "a mutated re-assigned inner abs destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "abs_then_max_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "abs":
                k["Call"]["call"]["dest"]["kind"]["Local"] = %* 1
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_max_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place 'x'")

    test "a mutated non-return outer max destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "abs_then_max_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "max":
                let dk = k["Call"]["call"]["dest"]["kind"]
                if dk.kind == JObject and dk.hasKey("Local"):
                  dk["Local"] = %* 2
                  mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_max_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_2'")

    test "a mutated non-f64 outer max rhs argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "abs_then_max_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "max":
                var newArgs = newJArray()
                newArgs.add(k["Call"]["call"]["args"][0])
                newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_max_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-admitted collapsed abs callee inside the nested call stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "abs_then_max_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "abs":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_max_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7ca: v1.72 - closed-template rendering with the abs_then_max_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.72 - closed-template Lean obligation rendering (collapsed f64 nested abs-then-max)":

    test "the abs_then_max_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_then_max_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::abs_then_max_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def abs_then_max_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7cb: v1.72 - real Lean kernel check of the collapsed f64 nested abs-then-max obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.72 - real Lean kernel check of the collapsed f64 nested abs-then-max obligation":

    proc absThenMaxAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_then_max_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "abs_then_max_f honest obligation accepted":
      check absThenMaxAccepts(
        "!is_finite(x) || result == max(abs(x), 1.0)")

    test "abs_then_max_f negative control: wrong and unconditional branch claims refused":
      check not absThenMaxAccepts("result == x")
      check not absThenMaxAccepts("result == 0.0")
      check not absThenMaxAccepts("result == abs(x)")
      check not absThenMaxAccepts("result == max(x, 1.0)")

# ---------------------------------------------------------------------------
# Suite 7cc: v1.73 - measured collapsed nested Call (inner max binding a fresh
# non-return f64 place consumed by the outer abs) returning into the return
# place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.73 - collapsed nested f64::max -> f64::abs Call returning into the return place (rexF64Abs over rexF64Max)":

    const NEST2POST = "!is_finite(x) || result == abs(max(x, x))"

    proc nest2Tree(s: RustStmt): RustExpr =
      if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
        s.rvalue.expr
      else:
        nil

    test "max_place_then_abs_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64Abs(rexF64Max(x, x)), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_place_then_abs_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = nest2Tree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64Abs and
                e.thenExpr.absArg.kind == rexF64Max and
                e.thenExpr.absArg.maxLhsArg.kind == rexOperand and
                e.thenExpr.absArg.maxLhsArg.operand.kind == ropCopy and
                e.thenExpr.absArg.maxLhsArg.operand.place == "x" and
                e.thenExpr.absArg.maxRhsArg.kind == rexOperand and
                e.thenExpr.absArg.maxRhsArg.operand.kind == ropCopy and
                e.thenExpr.absArg.maxRhsArg.operand.place == "x" and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "the nested rexF64Abs(rexF64Max(x, x)) reuses tags 0x48 / 0x4E and round-trips on the wire":
      check rwExprF64Abs == 0x48'u8
      check rwExprF64Max == 0x4E'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_max_abs_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Abs,
                     absArg: RustExpr(kind: rexF64Max,
                       maxLhsArg: RustExpr(kind: rexOperand,
                         operand: RustOperand(kind: ropCopy, place: "x")),
                       maxRhsArg: RustExpr(kind: rexOperand,
                         operand: RustOperand(kind: ropCopy, place: "x")))))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        let e = dec.canonical.body[0].rvalue.expr
        check e.kind == rexF64Abs
        check e.absArg.kind == rexF64Max
        check e.absArg.maxLhsArg.operand.place == "x"
        check e.absArg.maxRhsArg.operand.place == "x"
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x4E'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "nested rexF64Abs derivation: f64 abs over max and non-f64 inner operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_max_abs_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Abs,
                     absArg: RustExpr(kind: rexF64Max,
                       maxLhsArg: RustExpr(kind: rexOperand,
                         operand: RustOperand(kind: ropCopy, place: "x")),
                       maxRhsArg: RustExpr(kind: rexOperand,
                         operand: RustOperand(kind: ropCopy, place: "x")))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBadInner = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_max_abs_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Abs,
                     absArg: RustExpr(kind: rexF64Max,
                       maxLhsArg: RustExpr(kind: rexOperand,
                         operand: RustOperand(kind: ropCopy, place: "x")),
                       maxRhsArg: RustExpr(kind: rexOperand,
                         operand: RustOperand(kind: ropCopy, place: "x")))))),
                RustStmt(kind: rskReturn)])
      let dBadInner = rustCanonicalToIr(cBadInner)
      check not dBadInner.ok
      check dBadInner.error.contains("collapsed f64 max lhs on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_max_abs_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Abs,
                     absArg: RustExpr(kind: rexF64Max,
                       maxLhsArg: nil,
                       maxRhsArg: RustExpr(kind: rexOperand,
                         operand: RustOperand(kind: ropCopy, place: "x")))))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: max_place_then_abs_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_place_then_abs_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the max_place_then_abs_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::max_place_then_abs_f")
        check specs["axiom_f64_probe::max_place_then_abs_f"]["post"].getStr() ==
          NEST2POST

    test "a mutated non-f64 inner max destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "max_place_then_abs_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "max":
                k["Call"]["call"]["dest"]["ty"] = boolTy.copy()
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_place_then_abs_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("max destination type is not f64")

    test "a mutated re-assigned inner max destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "max_place_then_abs_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "max":
                k["Call"]["call"]["dest"]["kind"]["Local"] = %* 1
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_place_then_abs_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place 'x'")

    test "a mutated non-f64 outer abs destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "max_place_then_abs_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "abs":
                k["Call"]["call"]["dest"]["ty"] = boolTy.copy()
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_place_then_abs_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("abs destination type is not f64")

    test "a mutated non-f64 inner max rhs argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "max_place_then_abs_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "max":
                var newArgs = newJArray()
                newArgs.add(k["Call"]["call"]["args"][0])
                newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
                k["Call"]["call"]["args"] = newArgs
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_place_then_abs_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-admitted collapsed max callee inside the nested call stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "max_place_then_abs_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let fun = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"]
              let idx = fun.getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len == 4 and cname[3]["Ident"][0].getStr() == "max":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_place_then_abs_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7cd: v1.73 - closed-template rendering with the max_place_then_abs_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.73 - closed-template Lean obligation rendering (collapsed f64 nested max-then-abs)":

    test "the max_place_then_abs_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_place_then_abs_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::max_place_then_abs_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def max_place_then_abs_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7ce: v1.73 - real Lean kernel check of the collapsed f64 nested max-then-abs obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.73 - real Lean kernel check of the collapsed f64 nested max-then-abs obligation":

    proc maxThenAbsAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_place_then_abs_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "max_place_then_abs_f honest obligation accepted":
      check maxThenAbsAccepts(
        "!is_finite(x) || result == abs(max(x, x))")

    test "max_place_then_abs_f negative control: wrong and unconditional branch claims refused":
      check not maxThenAbsAccepts("result == x")
      check not maxThenAbsAccepts("result == abs(x)")
      check not maxThenAbsAccepts("result == max(x, x)")

# ---------------------------------------------------------------------------
# Suite 7cf: v1.74 - measured collapsed three-step chain (inner max binding a
# fresh non-return f64 place, mid abs binding a second fresh non-return f64
# place, outer neg returning into the return place)
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.74 - collapsed three-step nested f64::max -> f64::abs -> Neg neg Call returning into the return place (rexF64NegCall over rexF64Abs over rexF64Max)":

    const NEST3POST = "!is_finite(x) || result == neg(abs(max(x, x)))"

    proc nest3Tree(s: RustStmt): RustExpr =
      if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
        s.rvalue.expr
      else:
        nil

    test "max_place_then_abs_then_neg_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64NegCall(rexF64Abs(rexF64Max(x, x))), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_place_then_abs_then_neg_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = nest3Tree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64NegCall and
                e.thenExpr.negCallArg.kind == rexF64Abs and
                e.thenExpr.negCallArg.absArg.kind == rexF64Max and
                e.thenExpr.negCallArg.absArg.maxLhsArg.kind == rexOperand and
                e.thenExpr.negCallArg.absArg.maxLhsArg.operand.kind == ropCopy and
                e.thenExpr.negCallArg.absArg.maxLhsArg.operand.place == "x" and
                e.thenExpr.negCallArg.absArg.maxRhsArg.kind == rexOperand and
                e.thenExpr.negCallArg.absArg.maxRhsArg.operand.kind == ropCopy and
                e.thenExpr.negCallArg.absArg.maxRhsArg.operand.place == "x" and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "the nested rexF64NegCall(rexF64Abs(rexF64Max(x, x))) reuses tags 0x4C / 0x48 / 0x4E and round-trips on the wire":
      check rwExprF64NegCall == 0x4C'u8
      check rwExprF64Abs == 0x48'u8
      check rwExprF64Max == 0x4E'u8
      let xOp = RustExpr(kind: rexOperand,
        operand: RustOperand(kind: ropCopy, place: "x"))
      let inner = RustExpr(kind: rexF64Max, maxLhsArg: xOp, maxRhsArg: xOp)
      let folded = RustExpr(kind: rexF64Abs, absArg: inner)
      let tree = RustExpr(kind: rexF64NegCall, negCallArg: folded)
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_max_abs_neg_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr, expr: tree)),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        let e = dec.canonical.body[0].rvalue.expr
        check e.kind == rexF64NegCall
        check e.negCallArg.kind == rexF64Abs
        check e.negCallArg.absArg.kind == rexF64Max
        check e.negCallArg.absArg.maxLhsArg.operand.place == "x"
        check e.negCallArg.absArg.maxRhsArg.operand.place == "x"
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      for (oldTag, newTag) in [(0x4C'u8, 0x7C'u8), (0x4E'u8, 0x7E'u8)]:
        var buf = w.bytes
        var flipped = false
        for i in 0 ..< buf.len:
          if (i mod 8) == 0 and buf[i] == oldTag:
            buf[i] = newTag
            flipped = true
            break
        check flipped
        let bad = deserializeCanonicalWire(buf)
        check not bad.ok
        check bad.error == rweUnsupportedKind

    test "nested rexF64NegCall derivation: f64 neg over abs over max and non-f64 inner operand refused":
      let xOp = RustExpr(kind: rexOperand,
        operand: RustOperand(kind: ropCopy, place: "x"))
      let inner = RustExpr(kind: rexF64Max, maxLhsArg: xOp, maxRhsArg: xOp)
      let folded = RustExpr(kind: rexF64Abs, absArg: inner)
      let tree = RustExpr(kind: rexF64NegCall, negCallArg: folded)
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_max_abs_neg_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr, expr: tree)),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let uOp = RustExpr(kind: rexOperand,
        operand: RustOperand(kind: ropCopy, place: "x"))
      let badInner = RustExpr(kind: rexF64Max, maxLhsArg: uOp, maxRhsArg: uOp)
      let badFolded = RustExpr(kind: rexF64Abs, absArg: badInner)
      let badTree = RustExpr(kind: rexF64NegCall, negCallArg: badFolded)
      let cBadInner = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_max_abs_neg_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr, expr: badTree)),
                RustStmt(kind: rskReturn)])
      let dBadInner = rustCanonicalToIr(cBadInner)
      check not dBadInner.ok
      check dBadInner.error.contains("collapsed f64 max lhs on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_max_abs_neg_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64NegCall,
                     negCallArg: RustExpr(kind: rexF64Abs,
                       absArg: RustExpr(kind: rexF64Max,
                         maxLhsArg: nil,
                         maxRhsArg: RustExpr(kind: rexOperand,
                           operand: RustOperand(kind: ropCopy, place: "x"))))))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: max_place_then_abs_then_neg_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_place_then_abs_then_neg_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the max_place_then_abs_then_neg_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::max_place_then_abs_then_neg_f")
        check specs["axiom_f64_probe::max_place_then_abs_then_neg_f"]["post"].getStr() ==
          NEST3POST

    proc fixtureCallByLastIdent(fds: JsonNode; fnName, callee: string): JsonNode =
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == fnName:
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let idx = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"].getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len >= 2 and cname[^1].hasKey("Ident") and
                  cname[^1]["Ident"][0].getStr() == callee:
                return k["Call"]["call"]
      nil

    test "a mutated non-f64 inner max destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      let call = fixtureCallByLastIdent(fds, "max_place_then_abs_then_neg_f", "max")
      check not call.isNil
      call["dest"]["ty"] = boolTy.copy()
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_place_then_abs_then_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("max destination type is not f64")

    test "a mutated re-assigned inner max destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = fixtureCallByLastIdent(fds, "max_place_then_abs_then_neg_f", "max")
      check not call.isNil
      call["dest"]["kind"]["Local"] = %* 1
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_place_then_abs_then_neg_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place 'x'")

    test "a mutated non-f64 intermediate abs destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      let call = fixtureCallByLastIdent(fds, "max_place_then_abs_then_neg_f", "abs")
      check not call.isNil
      call["dest"]["ty"] = boolTy.copy()
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_place_then_abs_then_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("abs destination type is not f64")

    test "a mutated re-assigned intermediate abs destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = fixtureCallByLastIdent(fds, "max_place_then_abs_then_neg_f", "abs")
      check not call.isNil
      call["dest"]["kind"]["Local"] = %* 5
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_place_then_abs_then_neg_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_5'")

    test "a mutated non-f64 outer neg destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      let call = fixtureCallByLastIdent(fds, "max_place_then_abs_then_neg_f", "neg")
      check not call.isNil
      call["dest"]["ty"] = boolTy.copy()
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_place_then_abs_then_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("neg destination type is not f64")

    test "a mutated re-assigned outer neg destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = fixtureCallByLastIdent(fds, "max_place_then_abs_then_neg_f", "neg")
      check not call.isNil
      call["dest"]["kind"]["Local"] = %* 4
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_place_then_abs_then_neg_f")
      check not r.ok
      check r.error == rceMalformed
      check r.reason.contains("re-assignment of place '_4'")

    test "a mutated non-f64 inner max rhs argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = fixtureCallByLastIdent(fds, "max_place_then_abs_then_neg_f", "max")
      check not call.isNil
      var newArgs = newJArray()
      newArgs.add(call["args"][0])
      newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
      call["args"] = newArgs
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_place_then_abs_then_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-f64 outer neg argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = fixtureCallByLastIdent(fds, "max_place_then_abs_then_neg_f", "neg")
      check not call.isNil
      var newArgs = newJArray()
      newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
      call["args"] = newArgs
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_place_then_abs_then_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument type is not f64")

    test "a mutated non-admitted collapsed max callee inside the three-step chain stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      var mutated = false
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "max_place_then_abs_then_neg_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let idx = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"].getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len >= 2 and cname[^1].hasKey("Ident") and
                  cname[^1]["Ident"][0].getStr() == "max":
                k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
                mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::max_place_then_abs_then_neg_f")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7d0: v1.74 - closed-template rendering with the max_place_then_abs_then_neg_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.74 - closed-template Lean obligation rendering (collapsed f64 three-step max-abs-neg chain)":

    test "the max_place_then_abs_then_neg_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_place_then_abs_then_neg_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::max_place_then_abs_then_neg_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def max_place_then_abs_then_neg_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7d1: v1.74 - real Lean kernel check of the collapsed f64 three-step chain obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.74 - real Lean kernel check of the collapsed f64 three-step chain obligation":

    proc maxAbsNegAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_place_then_abs_then_neg_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "max_place_then_abs_then_neg_f honest obligation accepted":
      check maxAbsNegAccepts(
        "!is_finite(x) || result == neg(abs(max(x, x)))")

    test "max_place_then_abs_then_neg_f equivalent guarded form accepted":
      check maxAbsNegAccepts(
        "!is_finite(x) || result == neg(abs(x))")

    test "max_place_then_abs_then_neg_f negative control: wrong and unconditional branch claims refused":
      check not maxAbsNegAccepts("result == x")
      check not maxAbsNegAccepts("result == abs(max(x, x))")
      check not maxAbsNegAccepts("result == neg(max(x, x))")
      check not maxAbsNegAccepts("result == max(x, x)")
      check not maxAbsNegAccepts("result == neg(abs(max(x, x)))")
      check not maxAbsNegAccepts("is_finite(x) || result == neg(abs(max(x, x)))")

# ---------------------------------------------------------------------------
# Suite 7d2: v1.75 - measured collapsed f64::max / f64::min Call with an exact
# f64 constant lhs returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.75 - collapsed f64::max / f64::min Call with an exact f64 constant lhs returning into the return place (rexF64Max / rexF64Min)":

    const MAXL_POST = "!is_finite(x) || result == max(1.0, x)"
    const MINL_POST = "!is_finite(x) || result == min(1.0, x)"

    proc constLhsTree(s: RustStmt): RustExpr =
      if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
        s.rvalue.expr
      else:
        nil

    test "max_const_lhs_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64Max(1.0, x), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::max_const_lhs_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = constLhsTree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64Max and
                e.thenExpr.maxLhsArg.kind == rexOperand and
                e.thenExpr.maxLhsArg.operand.kind == ropConstant and
                e.thenExpr.maxLhsArg.operand.ty.kind == rtyFloat and
                e.thenExpr.maxLhsArg.operand.value == cast[int64](0x3FF0000000000000'u64) and
                e.thenExpr.maxRhsArg.kind == rexOperand and
                e.thenExpr.maxRhsArg.operand.kind == ropCopy and
                e.thenExpr.maxRhsArg.operand.place == "x" and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "min_const_lhs_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64Min(1.0, x), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::min_const_lhs_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = constLhsTree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64Min and
                e.thenExpr.minLhsArg.kind == rexOperand and
                e.thenExpr.minLhsArg.operand.kind == ropConstant and
                e.thenExpr.minLhsArg.operand.ty.kind == rtyFloat and
                e.thenExpr.minLhsArg.operand.value == cast[int64](0x3FF0000000000000'u64) and
                e.thenExpr.minRhsArg.kind == rexOperand and
                e.thenExpr.minRhsArg.operand.kind == ropCopy and
                e.thenExpr.minRhsArg.operand.place == "x" and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "the constant-lhs rexF64Max(1.0, x) / rexF64Min(1.0, x) reuse tags 0x4E / 0x4F and round-trip on the wire":
      check rwExprF64Max == 0x4E'u8
      check rwExprF64Min == 0x4F'u8
      let lit = RustExpr(kind: rexOperand,
        operand: RustOperand(kind: ropConstant,
          value: cast[int64](0x3FF0000000000000'u64), ty: rustF64Type()))
      let xOp = RustExpr(kind: rexOperand,
        operand: RustOperand(kind: ropCopy, place: "x"))
      for kind in [rexF64Max, rexF64Min]:
        let tree = if kind == rexF64Max:
          RustExpr(kind: rexF64Max, maxLhsArg: lit, maxRhsArg: xOp)
        else:
          RustExpr(kind: rexF64Min, minLhsArg: lit, minRhsArg: xOp)
        let c = RustCanonical(
          modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
          funcName: "const_lhs_of_x", returnPlace: "_0",
          failureMode: rfmNoneObserved,
          params: @[RustParam(name: "x", ty: rustF64Type())],
          retType: rustF64Type(),
          body: @[RustStmt(kind: rskAssign, dest: "_0",
                   rvalue: RustRvalue(kind: rrvExpr, expr: tree)),
                  RustStmt(kind: rskReturn)])
        check validateRustCanonical(c) == rceNone
        let w = serializeCanonicalWire(c)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          let e = dec.canonical.body[0].rvalue.expr
          check e.kind == kind
          if kind == rexF64Max:
            check e.maxLhsArg.operand.kind == ropConstant
            check e.maxLhsArg.operand.value == cast[int64](0x3FF0000000000000'u64)
            check e.maxRhsArg.operand.place == "x"
          else:
            check e.minLhsArg.operand.kind == ropConstant
            check e.minLhsArg.operand.value == cast[int64](0x3FF0000000000000'u64)
            check e.minRhsArg.operand.place == "x"
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "INV-4 differential: max_const_lhs_f and min_const_lhs_f agree byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        for fn in ["max_const_lhs_f", "min_const_lhs_f"]:
          checkpoint(fn)
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let verdict = runRustExtractionAgreement(r.canonical,
              projectRoot = RepoRoot)
            check verdict.verdict == eaAgree
            check verdict.nimDigest.len == 64
            check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the max_const_lhs_f and min_const_lhs_f posts":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::max_const_lhs_f")
        check specs["axiom_f64_probe::max_const_lhs_f"]["post"].getStr() == MAXL_POST
        check specs.hasKey("axiom_f64_probe::min_const_lhs_f")
        check specs["axiom_f64_probe::min_const_lhs_f"]["post"].getStr() == MINL_POST

    proc fixtureConstCall(fds: JsonNode; fnName, callee: string): JsonNode =
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == fnName:
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let idx = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"].getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len >= 4 and cname[^1].hasKey("Ident") and
                  cname[^1]["Ident"][0].getStr() == callee:
                return k["Call"]["call"]
      nil

    test "a mutated non-f64 constant lhs stays fail-closed (max and min)":
      for (fn, message) in [("max_const_lhs_f", "max lhs constant type is not f64"),
                            ("min_const_lhs_f", "min lhs constant type is not f64")]:
        checkpoint(fn)
        var g = parseLlbcFile(FixturePath)
        check g.ok
        let fds = g.root["translated"]["fun_decls"]
        let call = fixtureConstCall(fds, fn, if fn == "max_const_lhs_f": "max" else: "min")
        check not call.isNil
        if not call.isNil:
          var newArgs = newJArray()
          newArgs.add(%* {"Const": {"Deduplicated": 11}})
          newArgs.add(call["args"][1])
          call["args"] = newArgs
          let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::" & fn)
          check not r.ok
          check r.error == rceUnsupportedGrammar
          check r.reason.contains(message)

    test "a mutated non-f64 lhs place stays fail-closed (max and min)":
      for fn in ["max_const_lhs_f", "min_const_lhs_f"]:
        checkpoint(fn)
        var g = parseLlbcFile(FixturePath)
        check g.ok
        let fds = g.root["translated"]["fun_decls"]
        let call = fixtureConstCall(fds, fn, if fn == "max_const_lhs_f": "max" else: "min")
        check not call.isNil
        if not call.isNil:
          var newArgs = newJArray()
          newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
          newArgs.add(call["args"][1])
          call["args"] = newArgs
          let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::" & fn)
          check not r.ok
          check r.error == rceUnsupportedGrammar
          check r.reason.contains("argument type is not f64")

    test "a mutated non-f64 rhs place stays fail-closed (max and min)":
      for fn in ["max_const_lhs_f", "min_const_lhs_f"]:
        checkpoint(fn)
        var g = parseLlbcFile(FixturePath)
        check g.ok
        let fds = g.root["translated"]["fun_decls"]
        let call = fixtureConstCall(fds, fn, if fn == "max_const_lhs_f": "max" else: "min")
        check not call.isNil
        if not call.isNil:
          var newArgs = newJArray()
          newArgs.add(call["args"][0])
          newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
          call["args"] = newArgs
          let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::" & fn)
          check not r.ok
          check r.error == rceUnsupportedGrammar
          check r.reason.contains("argument type is not f64")

    test "a mutated non-f64 destination stays fail-closed (max and min)":
      for fn in ["max_const_lhs_f", "min_const_lhs_f"]:
        checkpoint(fn)
        var g = parseLlbcFile(FixturePath)
        check g.ok
        let fds = g.root["translated"]["fun_decls"]
        var boolTy: JsonNode = nil
        for i in 0 ..< fds.len:
          let nm = fds[i]["item_meta"]["name"]
          if nm.len == 2 and nm[1].hasKey("Ident") and
              nm[1]["Ident"][0].getStr() == "not_and_param_f":
            boolTy = fds[i]["signature"]["inputs"][0].copy()
        check not boolTy.isNil
        let call = fixtureConstCall(fds, fn, if fn == "max_const_lhs_f": "max" else: "min")
        check not call.isNil
        if not call.isNil and not boolTy.isNil:
          call["dest"]["ty"] = boolTy.copy()
          let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::" & fn)
          check not r.ok
          check r.error == rceUnsupportedGrammar
          check r.reason.contains("destination type is not f64")

    test "a mutated re-assigned destination stays fail-closed (max and min)":
      for fn in ["max_const_lhs_f", "min_const_lhs_f"]:
        checkpoint(fn)
        var g = parseLlbcFile(FixturePath)
        check g.ok
        let fds = g.root["translated"]["fun_decls"]
        let call = fixtureConstCall(fds, fn, if fn == "max_const_lhs_f": "max" else: "min")
        check not call.isNil
        if not call.isNil:
          call["dest"]["kind"]["Local"] = %* 1
          let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::" & fn)
          check not r.ok
          check r.error == rceMalformed
          check r.reason.contains("re-assignment of place 'x'")

    test "a mutated non-admitted callee stays fail-closed (max and min)":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      for fn in ["max_const_lhs_f", "min_const_lhs_f"]:
        checkpoint(fn)
        var g2 = parseLlbcFile(FixturePath)
        let fds2 = g2.root["translated"]["fun_decls"]
        let call = fixtureConstCall(fds2, fn, if fn == "max_const_lhs_f": "max" else: "min")
        check not call.isNil
        if not call.isNil:
          call["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
          let r = llbcFunctionToCanonical(g2.root, "axiom_f64_probe::" & fn)
          check not r.ok
          check r.error == rceUnsupportedGrammar
          check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7d3: v1.75 - closed-template rendering with the max_const_lhs_f /
# min_const_lhs_f posts
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.75 - closed-template Lean obligation rendering (collapsed f64 constant-lhs max and min)":

    test "the max_const_lhs_f and min_const_lhs_f sidecar posts render inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        for fn in ["max_const_lhs_f", "min_const_lhs_f"]:
          checkpoint(fn)
          let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
          check r.ok
          if r.ok:
            let post = parseClosedSpecPost(
              specs["axiom_f64_probe::" & fn]["post"].getStr(),
              @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
            check post.ok
            if post.ok:
              let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
                post.expr)
              check rend.ok
              check rustTemplateInFamily(rend.leanSource)
              check rend.leanSource.contains("def " & fn & " : Int \u2192 Int :=")
              check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7d4: v1.75 - real Lean kernel check of the collapsed f64 constant-lhs
# max and min obligations
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.75 - real Lean kernel check of the collapsed f64 constant-lhs max and min obligations":

    proc constLhsAccepts(fn, post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::" & fn)
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "max_const_lhs_f honest obligation accepted":
      check constLhsAccepts("max_const_lhs_f",
        "!is_finite(x) || result == max(1.0, x)")

    test "max_const_lhs_f commuted guarded form accepted":
      check constLhsAccepts("max_const_lhs_f",
        "!is_finite(x) || result == max(x, 1.0)")

    test "max_const_lhs_f negative controls: wrong claims refused":
      check not constLhsAccepts("max_const_lhs_f",
        "!is_finite(x) || result == 1.0")
      check not constLhsAccepts("max_const_lhs_f",
        "!is_finite(x) || result == min(1.0, x)")
      check not constLhsAccepts("max_const_lhs_f",
        "!is_finite(x) || result == max(0.0, x)")
      check not constLhsAccepts("max_const_lhs_f",
        "is_finite(x) || result == max(1.0, x)")
      check not constLhsAccepts("max_const_lhs_f",
        "result == max(1.0, x)")

    test "min_const_lhs_f honest obligation accepted":
      check constLhsAccepts("min_const_lhs_f",
        "!is_finite(x) || result == min(1.0, x)")

    test "min_const_lhs_f commuted guarded form accepted":
      check constLhsAccepts("min_const_lhs_f",
        "!is_finite(x) || result == min(x, 1.0)")

    test "min_const_lhs_f negative controls: wrong claims refused":
      check not constLhsAccepts("min_const_lhs_f",
        "!is_finite(x) || result == 1.0")
      check not constLhsAccepts("min_const_lhs_f",
        "!is_finite(x) || result == max(1.0, x)")
      check not constLhsAccepts("min_const_lhs_f",
        "!is_finite(x) || result == min(0.0, x)")
      check not constLhsAccepts("min_const_lhs_f",
        "is_finite(x) || result == min(1.0, x)")
      check not constLhsAccepts("min_const_lhs_f",
        "result == min(1.0, x)")

# ---------------------------------------------------------------------------
# Suite 7d5: v1.76 - measured collapsed nested Call (abs binding a fresh
# non-return f64 place consumed by the outer min with an exact f64 constant
# rhs) returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.76 - collapsed nested f64::abs -> f64::min Call returning into the return place (rexF64Min over rexF64Abs)":

    const ABSMINPOST = "!is_finite(x) || result == min(abs(x), 1.0)"

    proc absMinTree(s: RustStmt): RustExpr =
      if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
        s.rvalue.expr
      else:
        nil

    test "abs_then_min_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64Min(rexF64Abs(x), 1.0), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_then_min_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = absMinTree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64Min and
                e.thenExpr.minLhsArg.kind == rexF64Abs and
                e.thenExpr.minLhsArg.absArg.kind == rexOperand and
                e.thenExpr.minLhsArg.absArg.operand.kind == ropCopy and
                e.thenExpr.minLhsArg.absArg.operand.place == "x" and
                e.thenExpr.minRhsArg.kind == rexOperand and
                e.thenExpr.minRhsArg.operand.kind == ropConstant and
                e.thenExpr.minRhsArg.operand.value == cast[int64](0x3FF0000000000000'u64) and
                e.thenExpr.minRhsArg.operand.ty.kind == rtyFloat and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    test "the nested rexF64Min(rexF64Abs(x), 1.0) reuses tags 0x4F / 0x48 and round-trips on the wire":
      check rwExprF64Min == 0x4F'u8
      check rwExprF64Abs == 0x48'u8
      let c = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_abs_min_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Min,
                     minLhsArg: RustExpr(kind: rexF64Abs,
                       absArg: RustExpr(kind: rexOperand,
                         operand: RustOperand(kind: ropCopy, place: "x"))),
                     minRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FF0000000000000'u64),
                         ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        let e = dec.canonical.body[0].rvalue.expr
        check e.kind == rexF64Min
        check e.minLhsArg.kind == rexF64Abs
        check e.minLhsArg.absArg.operand.place == "x"
        check e.minRhsArg.operand.value == cast[int64](0x3FF0000000000000'u64)
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x48'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "nested rexF64Min derivation: f64 nested min over abs and non-f64 inner operand refused":
      let cGood = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_abs_min_of_x", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Min,
                     minLhsArg: RustExpr(kind: rexF64Abs,
                       absArg: RustExpr(kind: rexOperand,
                         operand: RustOperand(kind: ropCopy, place: "x"))),
                     minRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FF0000000000000'u64),
                         ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      let dGood = rustCanonicalToIr(cGood)
      check dGood.ok
      check dGood.body.kind == irIf
      let cBadInner = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_abs_min_of_u", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustU64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Min,
                     minLhsArg: RustExpr(kind: rexF64Abs,
                       absArg: RustExpr(kind: rexOperand,
                         operand: RustOperand(kind: ropCopy, place: "x"))),
                     minRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FF0000000000000'u64),
                         ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      let dBadInner = rustCanonicalToIr(cBadInner)
      check not dBadInner.ok
      check dBadInner.error.contains("collapsed f64 abs on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_abs_min_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Min,
                     minLhsArg: RustExpr(kind: rexF64Abs, absArg: nil),
                     minRhsArg: RustExpr(kind: rexOperand,
                       operand: RustOperand(kind: ropConstant,
                         value: cast[int64](0x3FF0000000000000'u64),
                         ty: rustF64Type()))))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: abs_then_min_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_then_min_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the abs_then_min_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::abs_then_min_f")
        check specs["axiom_f64_probe::abs_then_min_f"]["post"].getStr() ==
          ABSMINPOST

    proc absMinCall(fds: JsonNode): JsonNode =
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "abs_then_min_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let idx = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"].getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len >= 4 and cname[^1].hasKey("Ident") and
                  cname[^1]["Ident"][0].getStr() == "min":
                return k["Call"]["call"]
      nil

    proc absMinAbsCall(fds: JsonNode): JsonNode =
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "abs_then_min_f":
          let st = fds[i]["body"]["Structured"]["body"]["statements"]
          for j in 0 ..< st.len:
            let k = st[j]["kind"]
            if k.kind == JObject and k.hasKey("Call"):
              let idx = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"].getInt()
              let cname = fds[idx]["item_meta"]["name"]
              if cname.len >= 4 and cname[^1].hasKey("Ident") and
                  cname[^1]["Ident"][0].getStr() == "abs":
                return k["Call"]["call"]
      nil

    test "a mutated non-f64 inner abs destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      let call = absMinAbsCall(fds)
      check not call.isNil
      if not call.isNil and not boolTy.isNil:
        call["dest"]["ty"] = boolTy.copy()
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_min_f")
        check not r.ok
        check r.error == rceUnsupportedGrammar
        check r.reason.contains("abs destination type is not f64")

    test "a mutated re-assigned inner abs destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = absMinAbsCall(fds)
      check not call.isNil
      if not call.isNil:
        call["dest"]["kind"]["Local"] = %* 1
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_min_f")
        check not r.ok
        check r.error == rceMalformed
        check r.reason.contains("re-assignment of place 'x'")

    test "a mutated non-f64 outer min destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var boolTy: JsonNode = nil
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          boolTy = fds[i]["signature"]["inputs"][0].copy()
      check not boolTy.isNil
      let call = absMinCall(fds)
      check not call.isNil
      if not call.isNil and not boolTy.isNil:
        call["dest"]["ty"] = boolTy.copy()
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_min_f")
        check not r.ok
        check r.error == rceUnsupportedGrammar
        check r.reason.contains("min destination type is not f64")

    test "a mutated re-assigned outer min destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = absMinCall(fds)
      check not call.isNil
      if not call.isNil:
        call["dest"]["kind"]["Local"] = %* 1
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_min_f")
        check not r.ok
        check r.error == rceMalformed
        check r.reason.contains("re-assignment of place 'x'")

    test "a mutated non-return outer min destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = absMinCall(fds)
      check not call.isNil
      if not call.isNil:
        call["dest"]["kind"]["Local"] = %* 2
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_min_f")
        check not r.ok
        check r.error == rceMalformed
        check r.reason.contains("re-assignment of place '_2'")

    test "a mutated non-f64 outer min rhs argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = absMinCall(fds)
      check not call.isNil
      if not call.isNil:
        var newArgs = newJArray()
        newArgs.add(call["args"][0])
        newArgs.add(%* {"Move": {"kind": {"Local": 1}, "ty": {"Deduplicated": 1}}})
        call["args"] = newArgs
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_min_f")
        check not r.ok
        check r.error == rceUnsupportedGrammar
        check r.reason.contains("argument type is not f64")

    test "a mutated non-admitted collapsed abs callee inside the nested call stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      let call = absMinAbsCall(fds)
      check not call.isNil
      if not call.isNil:
        call["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_min_f")
        check not r.ok
        check r.error == rceUnsupportedGrammar
        check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7d6: v1.76 - closed-template rendering with the abs_then_min_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.76 - closed-template Lean obligation rendering (collapsed f64 nested abs-then-min)":

    test "the abs_then_min_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_then_min_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::abs_then_min_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def abs_then_min_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7d7: v1.76 - real Lean kernel check of the collapsed f64 nested abs-then-min obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.76 - real Lean kernel check of the collapsed f64 nested abs-then-min obligation":

    proc absThenMinAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_then_min_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "abs_then_min_f honest obligation accepted":
      check absThenMinAccepts(
        "!is_finite(x) || result == min(abs(x), 1.0)")

    test "abs_then_min_f negative control: wrong and unconditional branch claims refused":
      check not absThenMinAccepts("result == x")
      check not absThenMinAccepts("!is_finite(x) || result == abs(x)")
      check not absThenMinAccepts("!is_finite(x) || result == max(abs(x), 1.0)")
      check not absThenMinAccepts("!is_finite(x) || result == min(x, 1.0)")
      check not absThenMinAccepts("!is_finite(x) || result == min(abs(x), 0.5)")
      check not absThenMinAccepts("result == min(abs(x), 1.0)")
      check not absThenMinAccepts("is_finite(x) || result == min(abs(x), 1.0)")

# ---------------------------------------------------------------------------
# Suite 7d8: v1.77 - measured collapsed nested Call (abs binding a fresh
# non-return f64 place consumed by the outer clamp with exact f64 constant
# bounds) returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.77 - collapsed nested f64::abs -> f64::clamp Call returning into the return place (rexF64Clamp over rexF64Abs)":

    const ABSCLAMPPOST = "!is_finite(x) || result == clamp(abs(x), 0.0, 1.0)"

    proc absClampTree(s: RustStmt): RustExpr =
      if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
        s.rvalue.expr
      else:
        nil

    test "abs_then_clamp_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64Clamp(rexF64Abs(x), 0.0, 1.0), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_then_clamp_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = absClampTree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64Clamp and
                e.thenExpr.clampXArg.kind == rexF64Abs and
                e.thenExpr.clampXArg.absArg.kind == rexOperand and
                e.thenExpr.clampXArg.absArg.operand.kind == ropCopy and
                e.thenExpr.clampXArg.absArg.operand.place == "x" and
                e.thenExpr.clampLoArg.kind == rexOperand and
                e.thenExpr.clampLoArg.operand.kind == ropConstant and
                e.thenExpr.clampLoArg.operand.value == 0 and
                e.thenExpr.clampLoArg.operand.ty.kind == rtyFloat and
                e.thenExpr.clampHiArg.kind == rexOperand and
                e.thenExpr.clampHiArg.operand.kind == ropConstant and
                e.thenExpr.clampHiArg.operand.value == cast[int64](0x3FF0000000000000'u64) and
                e.thenExpr.clampHiArg.operand.ty.kind == rtyFloat and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    proc clampCst(v: int64): RustExpr =
      RustExpr(kind: rexOperand, operand: RustOperand(kind: ropConstant, value: v,
        ty: rustF64Type()))

    proc clampX(): RustExpr =
      RustExpr(kind: rexOperand, operand: RustOperand(kind: ropCopy, place: "x"))

    proc nestedAbsClampCanon(name: string; innerTy: RustType): RustCanonical =
      RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: name, returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: innerTy)],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Clamp,
                     clampXArg: RustExpr(kind: rexF64Abs, absArg: clampX()),
                     clampLoArg: clampCst(0),
                     clampHiArg: clampCst(cast[int64](0x3FF0000000000000'u64))))),
                RustStmt(kind: rskReturn)])

    test "the nested rexF64Clamp(rexF64Abs(x), 0.0, 1.0) reuses tags 0x50 / 0x48 and round-trips on the wire":
      check rwExprF64Clamp == 0x50'u8
      check rwExprF64Abs == 0x48'u8
      let c = nestedAbsClampCanon("nested_abs_clamp_of_x", rustF64Type())
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        let e = dec.canonical.body[0].rvalue.expr
        check e.kind == rexF64Clamp
        check e.clampXArg.kind == rexF64Abs
        check e.clampXArg.absArg.operand.place == "x"
        check e.clampLoArg.operand.value == 0
        check e.clampHiArg.operand.value == cast[int64](0x3FF0000000000000'u64)
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x48'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "nested rexF64Clamp derivation: f64 nested clamp over abs and non-f64 inner operand refused":
      let dGood = rustCanonicalToIr(nestedAbsClampCanon("nested_abs_clamp_of_x", rustF64Type()))
      check dGood.ok
      check dGood.body.kind == irIf
      let dBadInner = rustCanonicalToIr(nestedAbsClampCanon("nested_abs_clamp_of_u", rustU64Type()))
      check not dBadInner.ok
      check dBadInner.error.contains("collapsed f64 abs on non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_abs_clamp_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64Clamp,
                     clampXArg: RustExpr(kind: rexF64Abs, absArg: nil),
                     clampLoArg: clampCst(0),
                     clampHiArg: clampCst(cast[int64](0x3FF0000000000000'u64))))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: abs_then_clamp_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_then_clamp_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the abs_then_clamp_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::abs_then_clamp_f")
        check specs["axiom_f64_probe::abs_then_clamp_f"]["post"].getStr() ==
          ABSCLAMPPOST

    proc absClampFnStatements(fds: JsonNode; fn: string): JsonNode =
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == fn:
          return fds[i]["body"]["Structured"]["body"]["statements"]
      nil

    proc absClampCall(fds: JsonNode): JsonNode =
      let st = absClampFnStatements(fds, "abs_then_clamp_f")
      if not st.isNil:
        for j in 0 ..< st.len:
          let k = st[j]["kind"]
          if k.kind == JObject and k.hasKey("Call"):
            let idx = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"].getInt()
            let cname = fds[idx]["item_meta"]["name"]
            if cname.len >= 4 and cname[^1].hasKey("Ident") and
                cname[^1]["Ident"][0].getStr() == "clamp":
              return k["Call"]["call"]
      nil

    proc absClampAbsCall(fds: JsonNode): JsonNode =
      let st = absClampFnStatements(fds, "abs_then_clamp_f")
      if not st.isNil:
        for j in 0 ..< st.len:
          let k = st[j]["kind"]
          if k.kind == JObject and k.hasKey("Call"):
            let idx = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"].getInt()
            let cname = fds[idx]["item_meta"]["name"]
            if cname.len >= 4 and cname[^1].hasKey("Ident") and
                cname[^1]["Ident"][0].getStr() == "abs":
              return k["Call"]["call"]
      nil

    proc boolTyFromFixture(fds: JsonNode): JsonNode =
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          return fds[i]["signature"]["inputs"][0].copy()
      nil

    test "a mutated non-f64 inner abs destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let boolTy = boolTyFromFixture(fds)
      check not boolTy.isNil
      let call = absClampAbsCall(fds)
      check not call.isNil
      if not call.isNil and not boolTy.isNil:
        call["dest"]["ty"] = boolTy.copy()
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_clamp_f")
        check not r.ok
        check r.error == rceUnsupportedGrammar
        check r.reason.contains("abs destination type is not f64")

    test "a mutated re-assigned inner abs destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = absClampAbsCall(fds)
      check not call.isNil
      if not call.isNil:
        call["dest"]["kind"]["Local"] = %* 1
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_clamp_f")
        check not r.ok
        check r.error == rceMalformed
        check r.reason.contains("re-assignment of place 'x'")

    test "a mutated non-return inner abs destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = absClampAbsCall(fds)
      check not call.isNil
      if not call.isNil:
        call["dest"]["kind"]["Local"] = %* 2
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_clamp_f")
        check not r.ok
        check r.error == rceMalformed
        check r.reason.contains("re-assignment of place '_2'")

    test "a mutated non-f64 outer clamp destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let boolTy = boolTyFromFixture(fds)
      check not boolTy.isNil
      let call = absClampCall(fds)
      check not call.isNil
      if not call.isNil and not boolTy.isNil:
        call["dest"]["ty"] = boolTy.copy()
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_clamp_f")
        check not r.ok
        check r.error == rceUnsupportedGrammar
        check r.reason.contains("clamp destination type is not f64")

    test "a mutated re-assigned outer clamp destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = absClampCall(fds)
      check not call.isNil
      if not call.isNil:
        call["dest"]["kind"]["Local"] = %* 1
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_clamp_f")
        check not r.ok
        check r.error == rceMalformed
        check r.reason.contains("re-assignment of place 'x'")

    test "a mutated non-return outer clamp destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = absClampCall(fds)
      check not call.isNil
      if not call.isNil:
        call["dest"]["kind"]["Local"] = %* 2
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_clamp_f")
        check not r.ok
        check r.error == rceMalformed
        check r.reason.contains("re-assignment of place '_2'")

    test "a mutated non-f64 outer clamp bound stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = absClampCall(fds)
      check not call.isNil
      if not call.isNil:
        var newArgs = newJArray()
        for ai in 0 ..< call["args"].len:
          if ai == 1:
            newArgs.add(%* {"Move": {"kind": {"Local": 2}, "ty": {"Deduplicated": 1}}})
          else:
            newArgs.add(call["args"][ai])
        call["args"] = newArgs
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_clamp_f")
        check not r.ok
        check r.error == rceUnsupportedGrammar
        check r.reason.contains("argument type is not f64")

    test "a mutated non-admitted collapsed abs callee inside the nested call stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      let call = absClampAbsCall(fds)
      check not call.isNil
      if not call.isNil:
        call["func"]["Regular"]["kind"]["Fun"] = %* toBitsIdx
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::abs_then_clamp_f")
        check not r.ok
        check r.error == rceUnsupportedGrammar
        check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7d9: v1.77 - closed-template rendering with the abs_then_clamp_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.77 - closed-template Lean obligation rendering (collapsed f64 nested abs-then-clamp)":

    test "the abs_then_clamp_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_then_clamp_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::abs_then_clamp_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def abs_then_clamp_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7da: v1.77 - real Lean kernel check of the collapsed f64 nested abs-then-clamp obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.77 - real Lean kernel check of the collapsed f64 nested abs-then-clamp obligation":

    proc absThenClampAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::abs_then_clamp_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "abs_then_clamp_f honest obligation accepted":
      check absThenClampAccepts(
        "!is_finite(x) || result == clamp(abs(x), 0.0, 1.0)")

    test "abs_then_clamp_f equivalent guarded form min(abs(x), 1.0) accepted":
      check absThenClampAccepts(
        "!is_finite(x) || result == min(abs(x), 1.0)")

    test "abs_then_clamp_f negative control: wrong and unconditional branch claims refused":
      check not absThenClampAccepts("result == x")
      check not absThenClampAccepts("!is_finite(x) || result == abs(x)")
      check not absThenClampAccepts("!is_finite(x) || result == clamp(abs(x), 0.0, 2.0)")
      check not absThenClampAccepts("!is_finite(x) || result == clamp(x, 0.0, 1.0)")
      check not absThenClampAccepts("!is_finite(x) || result == clamp(abs(x), 0.5, 1.0)")
      check not absThenClampAccepts("result == clamp(abs(x), 0.0, 1.0)")
      check not absThenClampAccepts("is_finite(x) || result == clamp(abs(x), 0.0, 1.0)")

# ---------------------------------------------------------------------------
# Suite 7db: v1.78 - measured collapsed nested Call (copysign binding a fresh
# non-return f64 place consumed by the outer Neg trait-method neg Call)
# returning into the return place
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.78 - collapsed nested f64::copysign -> Neg neg Call returning into the return place (rexF64NegCall over rexF64CopySign)":

    const COPYNEGPOST = "!is_finite(x) || result == neg(copysign(x, 1.0))"

    proc copyNegTree(s: RustStmt): RustExpr =
      if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
        s.rvalue.expr
      else:
        nil

    test "copysign_const_then_neg_f lowers to rrvExpr with rexIte(rexIsFinite, rexF64NegCall(rexF64CopySign(x, 1.0)), x)":
      let f = parseLlbcFile(FixturePath)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_const_then_neg_f")
      check r.ok
      if not r.ok:
        echo "    producer reason: ", r.reason
      else:
        check validateRustCanonical(r.canonical) == rceNone
        check r.canonical.retType.kind == rtyFloat
        check r.canonical.params.len == 1
        if r.canonical.params.len == 1:
          check r.canonical.params[0].ty.kind == rtyFloat
        var sawTree = false
        for s in r.canonical.body:
          let e = copyNegTree(s)
          if e != nil and e.kind == rexIte:
            if e.cond.kind == rexIsFinite and
                e.thenExpr.kind == rexF64NegCall and
                e.thenExpr.negCallArg.kind == rexF64CopySign and
                e.thenExpr.negCallArg.copySignMagArg.kind == rexOperand and
                e.thenExpr.negCallArg.copySignMagArg.operand.kind == ropCopy and
                e.thenExpr.negCallArg.copySignMagArg.operand.place == "x" and
                e.thenExpr.negCallArg.copySignSignArg.kind == rexOperand and
                e.thenExpr.negCallArg.copySignSignArg.operand.kind == ropConstant and
                e.thenExpr.negCallArg.copySignSignArg.operand.value == cast[int64](0x3FF0000000000000'u64) and
                e.thenExpr.negCallArg.copySignSignArg.operand.ty.kind == rtyFloat and
                e.elseExpr.kind == rexOperand and
                e.elseExpr.operand.kind == ropCopy and
                e.elseExpr.operand.place == "x":
              sawTree = true
        check sawTree
        let d = rustCanonicalToIr(r.canonical)
        check d.ok
        if d.ok:
          check d.body.kind == irIf
        let w = serializeCanonicalWire(r.canonical)
        check w.ok
        let dec = deserializeCanonicalWire(w.bytes)
        check dec.ok
        if dec.ok:
          check validateRustCanonical(dec.canonical) == rceNone
          check serializeCanonicalWire(dec.canonical).bytes == w.bytes

    proc copyXExpr(): RustExpr =
      RustExpr(kind: rexOperand, operand: RustOperand(kind: ropCopy, place: "x"))

    proc copySignCst(v: int64): RustExpr =
      RustExpr(kind: rexOperand, operand: RustOperand(kind: ropConstant, value: v,
        ty: rustF64Type()))

    proc nestedCopyNegCanon(name: string; innerTy: RustType): RustCanonical =
      RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: name, returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: innerTy)],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64NegCall,
                     negCallArg: RustExpr(kind: rexF64CopySign,
                       copySignMagArg: copyXExpr(),
                       copySignSignArg: copySignCst(cast[int64](0x3FF0000000000000'u64)))))),
                RustStmt(kind: rskReturn)])

    test "the nested rexF64NegCall(rexF64CopySign(x, 1.0)) reuses tags 0x4C / 0x4D and round-trips on the wire":
      check rwExprF64NegCall == 0x4C'u8
      check rwExprF64CopySign == 0x4D'u8
      let c = nestedCopyNegCanon("nested_copy_neg_of_x", rustF64Type())
      check validateRustCanonical(c) == rceNone
      let w = serializeCanonicalWire(c)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      if dec.ok:
        let e = dec.canonical.body[0].rvalue.expr
        check e.kind == rexF64NegCall
        check e.negCallArg.kind == rexF64CopySign
        check e.negCallArg.copySignMagArg.operand.place == "x"
        check e.negCallArg.copySignSignArg.operand.value == cast[int64](0x3FF0000000000000'u64)
        check serializeCanonicalWire(dec.canonical).bytes == w.bytes
      var buf = w.bytes
      var flipped = false
      for i in countdown(buf.len - 1, 0):
        if buf[i] == 0x4D'u8 and (i mod 8) == 0:
          buf[i] = 0x7E'u8
          flipped = true
          break
      check flipped
      let bad = deserializeCanonicalWire(buf)
      check not bad.ok
      check bad.error == rweUnsupportedKind

    test "nested rexF64NegCall derivation: f64 nested neg over copysign and non-f64 inner operand refused":
      let dGood = rustCanonicalToIr(nestedCopyNegCanon("nested_copy_neg_of_x", rustF64Type()))
      check dGood.ok
      check dGood.body.kind == irIf
      let dBadInner = rustCanonicalToIr(nestedCopyNegCanon("nested_copy_neg_of_u", rustU64Type()))
      check not dBadInner.ok
      check dBadInner.error.contains("non-f64 operand")
      let cNil = RustCanonical(
        modulePath: "synth", sourceIdentity: "src/lib.rs:1:0-1:1",
        funcName: "nested_copy_neg_nil", returnPlace: "_0",
        failureMode: rfmNoneObserved,
        params: @[RustParam(name: "x", ty: rustF64Type())],
        retType: rustF64Type(),
        body: @[RustStmt(kind: rskAssign, dest: "_0",
                 rvalue: RustRvalue(kind: rrvExpr,
                   expr: RustExpr(kind: rexF64NegCall, negCallArg: nil))),
                RustStmt(kind: rskReturn)])
      check validateRustCanonical(cNil) == rceMalformed

    test "INV-4 differential: copysign_const_then_neg_f agrees byte-for-byte on both legs":
      if lakePresent and leanProjectBuilt:
        let f = parseLlbcFile(FixturePath)
        check f.ok
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_const_then_neg_f")
        check r.ok
        if r.ok:
          let verdict = runRustExtractionAgreement(r.canonical,
            projectRoot = RepoRoot)
          check verdict.verdict == eaAgree
          check verdict.nimDigest.len == 64
          check verdict.nimDigest == verdict.leanDigest

    test "the committed sidecar declares the copysign_const_then_neg_f post":
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        check specs.hasKey("axiom_f64_probe::copysign_const_then_neg_f")
        check specs["axiom_f64_probe::copysign_const_then_neg_f"]["post"].getStr() ==
          COPYNEGPOST

    proc copyNegFnStatements(fds: JsonNode): JsonNode =
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "copysign_const_then_neg_f":
          return fds[i]["body"]["Structured"]["body"]["statements"]
      nil

    proc copyNegCall(fds: JsonNode): JsonNode =
      let st = copyNegFnStatements(fds)
      if not st.isNil:
        for j in 0 ..< st.len:
          let k = st[j]["kind"]
          if k.kind == JObject and k.hasKey("Call"):
            let idx = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"].getInt()
            let cname = fds[idx]["item_meta"]["name"]
            if cname.len >= 1 and cname[^1].hasKey("Ident") and
                cname[^1]["Ident"][0].getStr() == "neg":
              return k["Call"]["call"]
      nil

    proc copyNegCopySignCall(fds: JsonNode): JsonNode =
      let st = copyNegFnStatements(fds)
      if not st.isNil:
        for j in 0 ..< st.len:
          let k = st[j]["kind"]
          if k.kind == JObject and k.hasKey("Call"):
            let idx = k["Call"]["call"]["func"]["Regular"]["kind"]["Fun"].getInt()
            let cname = fds[idx]["item_meta"]["name"]
            if cname.len >= 4 and cname[^1].hasKey("Ident") and
                cname[^1]["Ident"][0].getStr() == "copysign":
              return k["Call"]["call"]
      nil

    proc copyNegBoolTy(fds: JsonNode): JsonNode =
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 2 and nm[1].hasKey("Ident") and
            nm[1]["Ident"][0].getStr() == "not_and_param_f":
          return fds[i]["signature"]["inputs"][0].copy()
      nil

    test "a mutated non-f64 inner copysign destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let boolTy = copyNegBoolTy(fds)
      check not boolTy.isNil
      let call = copyNegCopySignCall(fds)
      check not call.isNil
      if not call.isNil and not boolTy.isNil:
        call["dest"]["ty"] = boolTy.copy()
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::copysign_const_then_neg_f")
        check not r.ok
        check r.error == rceUnsupportedGrammar
        check r.reason.contains("copysign destination type is not f64")

    test "a mutated re-assigned inner copysign destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = copyNegCopySignCall(fds)
      check not call.isNil
      if not call.isNil:
        call["dest"]["kind"]["Local"] = %* 1
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::copysign_const_then_neg_f")
        check not r.ok
        check r.error == rceMalformed
        check r.reason.contains("re-assignment of place 'x'")

    test "a mutated non-return inner copysign destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = copyNegCopySignCall(fds)
      check not call.isNil
      if not call.isNil:
        call["dest"]["kind"]["Local"] = %* 2
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::copysign_const_then_neg_f")
        check not r.ok
        check r.error == rceMalformed
        check r.reason.contains("re-assignment of place '_2'")

    test "a mutated non-f64 inner copysign sign argument stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = copyNegCopySignCall(fds)
      check not call.isNil
      if not call.isNil:
        var newArgs = newJArray()
        newArgs.add(call["args"][0])
        newArgs.add(%* {"Move": {"kind": {"Local": 2}, "ty": {"Deduplicated": 1}}})
        call["args"] = newArgs
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::copysign_const_then_neg_f")
        check not r.ok
        check r.error == rceUnsupportedGrammar
        check r.reason.contains("argument type is not f64")

    test "a mutated non-f64 outer neg destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let boolTy = copyNegBoolTy(fds)
      check not boolTy.isNil
      let call = copyNegCall(fds)
      check not call.isNil
      if not call.isNil and not boolTy.isNil:
        call["dest"]["ty"] = boolTy.copy()
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::copysign_const_then_neg_f")
        check not r.ok
        check r.error == rceUnsupportedGrammar
        check r.reason.contains("neg destination type is not f64")

    test "a mutated re-assigned outer neg destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = copyNegCall(fds)
      check not call.isNil
      if not call.isNil:
        call["dest"]["kind"]["Local"] = %* 1
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::copysign_const_then_neg_f")
        check not r.ok
        check r.error == rceMalformed
        check r.reason.contains("re-assignment of place 'x'")

    test "a mutated non-return outer neg destination stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      let call = copyNegCall(fds)
      check not call.isNil
      if not call.isNil:
        call["dest"]["kind"]["Local"] = %* 2
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::copysign_const_then_neg_f")
        check not r.ok
        check r.error == rceMalformed
        check r.reason.contains("re-assignment of place '_2'")

    test "a mutated non-admitted collapsed copysign callee inside the nested call stays fail-closed":
      var g = parseLlbcFile(FixturePath)
      check g.ok
      let fds = g.root["translated"]["fun_decls"]
      var toBitsIdx = -1
      for i in 0 ..< fds.len:
        let nm = fds[i]["item_meta"]["name"]
        if nm.len == 4 and nm[0].hasKey("Ident") and nm[1].hasKey("Ident") and
            nm[3].hasKey("Ident") and
            nm[0]["Ident"][0].getStr() == "core" and
            nm[1]["Ident"][0].getStr() == "f64" and
            nm[3]["Ident"][0].getStr() == "to_bits":
          toBitsIdx = i
      check toBitsIdx >= 0
      let call = copyNegCopySignCall(fds)
      check not call.isNil
      if not call.isNil:
        call["func"]["Regular"]["kind"] = %* {"Fun": toBitsIdx}
        let r = llbcFunctionToCanonical(g.root, "axiom_f64_probe::copysign_const_then_neg_f")
        check not r.ok
        check r.error == rceUnsupportedGrammar
        check r.reason.contains("callee intrinsic 'to_bits'")

# ---------------------------------------------------------------------------
# Suite 7dc: v1.78 - closed-template rendering with the copysign_const_then_neg_f post
# ---------------------------------------------------------------------------

if fixturePresent:
  suite "issue #984 v1.78 - closed-template Lean obligation rendering (collapsed f64 nested copysign-then-neg)":

    test "the copysign_const_then_neg_f sidecar post renders inside the closed template family":
      let f = parseLlbcFile(FixturePath)
      let specsPath = FixturePath.parentDir() / "axiom.specs.json"
      if fileExists(specsPath):
        let specs = parseJson(readFile(specsPath))["specs"]
        let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_const_then_neg_f")
        check r.ok
        if r.ok:
          let post = parseClosedSpecPost(
            specs["axiom_f64_probe::copysign_const_then_neg_f"]["post"].getStr(),
            @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
          check post.ok
          if post.ok:
            let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
              post.expr)
            check rend.ok
            check rustTemplateInFamily(rend.leanSource)
            check rend.leanSource.contains("def copysign_const_then_neg_f : Int \u2192 Int :=")
            check rustPropositionFromSource(rend.leanSource) == rend.proposition

# ---------------------------------------------------------------------------
# Suite 7dd: v1.78 - real Lean kernel check of the collapsed f64 nested copysign-then-neg obligation
# ---------------------------------------------------------------------------

if fixturePresent and lakePresent and leanProjectBuilt:
  suite "issue #984 v1.78 - real Lean kernel check of the collapsed f64 nested copysign-then-neg obligation":

    proc copyThenNegAccepts(post: string): bool =
      let f = parseLlbcFile(FixturePath)
      let r = llbcFunctionToCanonical(f.root, "axiom_f64_probe::copysign_const_then_neg_f")
      doAssert r.ok, r.reason
      let postE = parseClosedSpecPost(post,
        @[(name: "x", ty: r.canonical.params[0].ty)], r.canonical.retType)
      doAssert postE.ok, post & ": " & postE.reason
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64),
        postE.expr)
      doAssert rend.ok, rend.reason
      canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 240_000).isOk

    test "copysign_const_then_neg_f honest obligation accepted":
      check copyThenNegAccepts(
        "!is_finite(x) || result == neg(copysign(x, 1.0))")

    test "copysign_const_then_neg_f negative control: wrong and unconditional branch claims refused":
      check not copyThenNegAccepts("result == x")
      check not copyThenNegAccepts("!is_finite(x) || result == neg(x)")
      check not copyThenNegAccepts("!is_finite(x) || result == copysign(x, 1.0)")
      check not copyThenNegAccepts("!is_finite(x) || result == abs(copysign(x, 1.0))")
      check not copyThenNegAccepts("result == neg(copysign(x, 1.0))")
      check not copyThenNegAccepts("is_finite(x) || result == neg(copysign(x, 1.0))")
