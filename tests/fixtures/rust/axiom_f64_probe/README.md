# axiom_f64_probe - in-repo Rust subject fixture (issue #984, v2.10)

The Rust subject fixture for the f64 `is_finite` (v1.9), `is_nan` (v1.10),
`is_infinite` (v1.11), IEEE-754 equality (v1.12), `is_sign_negative` (v1.13),
the `f64`-returning identity subject (v1.14), `is_sign_positive` (v1.16),
IEEE-754 f64 body ordering (v1.17), and the exponent-class predicates
`is_normal`/`is_subnormal` (v1.18), the f64-returning absolute
value `abs` (v1.19), the bit-pattern reinterpretations `to_bits` /
`from_bits` (v1.20), and the exact binary64 literal functions (v1.21) capability slices. This tree is a MEASURED Charon 0.1.281 extraction of an
one-hundred-and-forty-two-function probe crate - nothing here is invented; `src/lib.rs` carries
the measured source exactly as extracted.

## Contents

| file | role |
|---|---|
| `src/lib.rs` | the subject source (145 fns: `is_finite_f`, `is_nan_f`, `is_infinite_f`, `is_sign_negative_f`, `is_sign_positive_f`, `eq_f`, `id_f`, `is_finite_then_id`, `lt_f`, `le_f`, `gt_f`, `ge_f`, `is_normal_f`, `is_subnormal_f`, `abs_f`, `to_bits_f`, `from_bits_f`, `half_f`, `neg_one_half_f`, `neg_zero_f`, `lt_half_f`, `eq_half_f`, `pick_half_f`, `tenth_f`, `big_f`, `copysign_f`, `inf_const_f`, `neg_inf_const_f`, `nan_const_f`, `max_const_f`, `min_const_f`, `min_pos_const_f`, `eps_const_f`, `eq_inf_const_f`, `copysign_inf_const_f`, `signum_f`, `neg_float_f`, `max_f`, `min_f`, `next_up_f`, `next_down_f`, `pi_const_f` .. `log10_2_const_f`, `clamp_f`, `ne_f`, `clamp_range_f`, `max_half_f`, `min_half_f`, `copysign_neg_f`, `max_half_lhs_f`, `abs_const_recv_f`, `not_bool_f`, `not_eq_f`, `not_lt_f`, `not_param_f`, `not_local_f`, `not_and_param_f`, `signum_const_f`, `is_finite_const_f`, `is_sign_negative_const_f`, `is_normal_const_f`, `from_bits_const_f`, `to_bits_const_f`, `next_up_const_f`, `next_down_const_f`, `u64_to_f64_const_f`, `u32_to_f64_const_f`, `f64_to_u32_const_f`, `f64_to_u64_const_f`, `f64_to_u32_param_f`, `abs_neg_const_f`, `neg_call_f`, `neg_call_const_f`, `pick_lt_half_f`, `pick_le_half_f`, `pick_gt_half_f`, `pick_ge_half_f`, `pick_ne_half_f`, `nan_else_id`, `inf_else_neg_f`, `signbit_else_neg_f`, `posbit_else_neg_f`, `normal_else_neg_f`, `subnorm_else_neg_f`, `neg_else_id_f`, `abs_else_id_f`, `next_up_else_id_f`, `next_down_else_id_f`, `signum_else_id_f`, `neg_call_else_id_f`, `copysign_else_const_f`, `max_else_half_f`, `min_else_half_f`, `clamp_else_const_f`, `max_else_place_f`, `min_else_place_f`, `copysign_else_place_f`, `clamp_else_place_f`, `abs_then_max_f`, `max_place_then_abs_f`, `max_place_then_abs_then_neg_f`, `max_const_lhs_f`, `min_const_lhs_f`, `abs_then_min_f`, `abs_then_clamp_f`, `copysign_const_then_neg_f`, `min_place_then_abs_f`, `clamp_place_then_abs_f`, `abs_then_copysign_const_f`, `pi_max_f`, `max_pi_f`, `copysign_const_then_abs_f`, `neg_then_abs_f`, `neg_then_abs_then_neg_f`, `abs_then_neg_then_abs_f`, `neg_then_abs_then_neg_then_abs_f`, `abs_then_abs_then_neg_f`, `neg_then_neg_then_abs_f`, `neg_then_neg_then_neg_f`, `abs_then_neg_then_neg_f`, `neg_then_abs_then_abs_f`, `abs_then_neg_then_abs_then_neg_f`, `abs_then_neg_then_abs_then_abs_f`, `neg_then_abs_then_abs_then_abs_f`, `abs_then_abs_then_abs_then_neg_f`, `neg_then_neg_then_abs_then_abs_f`, `neg_then_neg_then_neg_then_abs_f`, `neg_then_abs_then_neg_then_neg_f`, `abs_then_abs_then_neg_then_abs_f`, `abs_then_neg_then_neg_then_abs_f`, `abs_then_abs_then_abs_then_abs_f`, `abs_then_abs_then_neg_then_neg_f`, `neg_then_neg_then_abs_then_neg_f`, `neg_then_neg_then_neg_then_neg_f`, `neg_then_abs_then_neg_then_abs_then_neg_f`, `neg_then_abs_then_abs_then_neg_f`, `number_from_f64_is_some_f`, `number_as_f64_float_f`, `number_from_f64_then_as_f64_f`) |
| `Cargo.toml` / `Cargo.lock` | the crate identity (name `f64-probe`, edition 2021, no dependencies) |
| `axiom_f64_probe.llbc` | the committed Charon extraction (JSON) |
| `axiom.specs.json` | the subject-owned spec declaration (see below) |

## Provenance

- **Measured**: 2026-12-30 for the v2.10 Number contract subjects `number_from_f64_is_some_f`, `number_as_f64_float_f`, `number_from_f64_then_as_f64_f`; the prior run was 2026-12-25 (re-measured for the v1.21 literal functions `half_f` through `big_f` and the v1.23 `copysign_f` and the v1.24 named-constant functions `inf_const_f` through `copysign_inf_const_f`, the v1.25 `signum_f`, the v1.26 `neg_float_f`, the v1.27 `max_f` / `min_f`, the v1.28 `next_up_f` / `next_down_f` and the v1.29 `core::f64::consts` constants `pi_const_f` through `log10_2_const_f`, the v1.30 `clamp_f`, the v1.32 `ne_f` (body `x != y`), the v1.33 constant-argument functions `clamp_range_f` through `abs_const_recv_f`, the v1.34 boolean-negation functions `not_bool_f` through `not_and_param_f`, the v1.36 constant-argument function `signum_const_f`, the v1.37 predicate constant-argument functions `is_finite_const_f`, `is_sign_negative_const_f` and `is_normal_const_f`, the v1.38 constant-argument functions `from_bits_const_f` and `to_bits_const_f`, the v1.39 constant-argument functions `next_up_const_f` and `next_down_const_f`, the v1.40 integer-to-f64 cast constant functions `u64_to_f64_const_f` and `u32_to_f64_const_f`, the v1.41 float-to-integer cast constant functions `f64_to_u32_const_f`, `f64_to_u64_const_f` and `f64_to_u32_param_f`, the v1.43 constant-argument function `abs_neg_const_f`, and the v1.44 `Neg` trait-method functions `neg_call_f` and `neg_call_const_f`, and the v1.46 collapsed-`Lt` function `pick_lt_half_f`, the v1.47 collapsed ordering and inequality functions `pick_le_half_f`, `pick_gt_half_f`, `pick_ge_half_f` and `pick_ne_half_f`, the v1.52 collapsed-nan function `nan_else_id`, and the v1.53 collapsed-infinity function `inf_else_neg_f`, and the v1.54 collapsed-sign function `signbit_else_neg_f`, the v1.55 collapsed-positive-sign function `posbit_else_neg_f`, and the v1.56 collapsed-normal function `normal_else_neg_f`, the v1.57 collapsed-subnormal function `subnorm_else_neg_f`, the v1.58 collapsed-negation function `neg_else_id_f`, the v1.59 collapsed-abs function `abs_else_id_f`, the v1.60 collapsed next_up function `next_up_else_id_f`, the v1.61 collapsed next_down function `next_down_else_id_f`, the v1.62 collapsed signum function `signum_else_id_f`, the v1.63 collapsed neg-call function `neg_call_else_id_f`, the v1.64 collapsed copysign function `copysign_else_const_f`, the v1.65 collapsed max function `max_else_half_f`, the v1.66 collapsed min function `min_else_half_f`, the v1.67 collapsed clamp function `clamp_else_const_f`, the v1.68 collapsed max two-place function `max_else_place_f`, the v1.69 collapsed min two-place function `min_else_place_f`, the v1.70 collapsed copysign two-place function `copysign_else_place_f`, the v1.71 collapsed clamp three-place function `clamp_else_place_f`, the v1.72 collapsed nested abs-then-max function `abs_then_max_f`, the v1.73 collapsed nested max-then-abs function `max_place_then_abs_f`, the v1.74 collapsed nested max-then-abs-then-neg function `max_place_then_abs_then_neg_f`, and the v1.75 collapsed constant-lhs max and min functions `max_const_lhs_f` and `min_const_lhs_f`, the v1.76 collapsed nested abs-then-min function `abs_then_min_f`, the v1.77 collapsed nested abs-then-clamp function `abs_then_clamp_f`, the v1.78 collapsed nested copysign-const-then-neg function `copysign_const_then_neg_f`, the v1.79 collapsed nested min-then-abs function `min_place_then_abs_f`, the v1.80 collapsed nested clamp-then-abs function `clamp_place_then_abs_f`, the v1.81 collapsed nested abs-then-copysign function `abs_then_copysign_const_f`, the v1.82 collapsed named-constant PI max functions `pi_max_f` and `max_pi_f`, the v1.83 collapsed nested copysign-const-then-abs function `copysign_const_then_abs_f`, the v1.84 collapsed nested neg-then-abs function `neg_then_abs_f`, the v1.85 collapsed three-step neg-abs-neg chain function `neg_then_abs_then_neg_f`, the v1.86 collapsed three-step abs-neg-abs chain function `abs_then_neg_then_abs_f`, the v1.87 collapsed four-step neg-abs-neg-abs chain function `neg_then_abs_then_neg_then_abs_f`, the v1.88 collapsed three-step abs-abs-neg chain function `abs_then_abs_then_neg_f`, and the v1.89 collapsed three-step neg-neg-abs chain function `neg_then_neg_then_abs_f`, the v1.90 collapsed three-step neg-neg-neg chain function `neg_then_neg_then_neg_f`, the v1.91 collapsed three-step abs-neg-neg chain function `abs_then_neg_then_neg_f`, the v1.92 collapsed three-step neg-abs-abs chain function `neg_then_abs_then_abs_f`, the v1.93 collapsed four-step abs-neg-abs-neg chain function `abs_then_neg_then_abs_then_neg_f`, the v1.94 collapsed four-step abs-neg-abs-abs chain function `abs_then_neg_then_abs_then_abs_f`, the v1.95 collapsed four-step neg-abs-abs-abs chain function `neg_then_abs_then_abs_then_abs_f`, the v1.96 collapsed four-step abs-abs-abs-neg chain function `abs_then_abs_then_abs_then_neg_f`, the v1.97 collapsed four-step neg-neg-abs-abs chain function `neg_then_neg_then_abs_then_abs_f`, the v1.98 collapsed four-step neg-neg-neg-abs chain function `neg_then_neg_then_neg_then_abs_f`, the v1.99 collapsed four-step neg-abs-neg-neg chain function `neg_then_abs_then_neg_then_neg_f`, the v2.00 collapsed four-step abs-abs-neg-abs chain function `abs_then_abs_then_neg_then_abs_f`, the v2.01 collapsed four-step abs-neg-neg-abs chain function `abs_then_neg_then_neg_then_abs_f`, the v2.02 collapsed four-step abs-abs-abs-abs chain function `abs_then_abs_then_abs_then_abs_f`, the v2.03 collapsed four-step abs-abs-neg-neg chain function `abs_then_abs_then_neg_then_neg_f`, the v2.04 collapsed four-step neg-neg-abs-neg chain function `neg_then_neg_then_abs_then_neg_f`, the v2.05 collapsed four-step neg-neg-neg-neg chain function `neg_then_neg_then_neg_then_neg_f`, the v2.06 collapsed five-step neg-abs-neg-abs-neg chain function `neg_then_abs_then_neg_then_abs_then_neg_f`, and the v2.07 collapsed four-step neg-abs-abs-neg chain function `neg_then_abs_then_abs_then_neg_f`; the earlier functions are unchanged) on the pinned charon (`0.1.281`, commit
  `798016509139eb51f0d764645f76d068d34ba5f6` - the same pin as
  `PinnedCharonVersion` / `PinnedCharonPinCommit`
  (`src/verification/extraction_provenance.nim:65-70`)). The toolchain is
  selected by charon itself (cached sysroot under
  `~/.cache/charon/miri-sysroot/`); the ambient default toolchain on PATH
  is irrelevant to the result.
- **Renamed only at the crate-identity level**: the measured crate was
  named `f64-probe` (Cargo package) / `f64_probe` (LLBC crate name); the
  committed copy is named `axiom_f64_probe` in `translated.crate_name`, the
  subject `files[]` entry's `crate_name`, and the crate `Ident` segment of
  every free-function `fun_decls` name path. The measured `item_names`
  spelling (`f64_probe`) and the measured `Cargo.toml` / `Cargo.lock`
  package name (`f64-probe`) are kept unchanged. No statement, signature,
  type, or body content was altered.

## Fingerprints

- `src/lib.rs` sha256:
  77bba7426e5104ccf4d47b62d969c898888e41657733a3b203d4a16842aacd8a
- `axiom_f64_probe.llbc` sha256:
  182e76d509e5f3c59952a82707b40bad204b9673878c4a4565edf652ed203dbe

## Exact regeneration command

From a TEMP COPY of this crate directory (never run charon inside
`tests/fixtures/` - the run creates `target/` and would dirty the fixture
tree):

```sh
cp -r tests/fixtures/rust/axiom_f64_probe /tmp/fixture-regen-f64 && cd /tmp/fixture-regen-f64
charon cargo        # pinned charon 0.1.281
```

That writes `./f64_probe.llbc` (the crate package name is `f64-probe`, so
charon names the file after it). The committed copy additionally applies the
crate-identity rename described above; any other divergence means the pin
drifted and the committed LLBC must be re-measured, not overwritten
silently.

## `axiom.specs.json` - subject-owned spec declaration

`axiom.specs.json` is the subject-owned spec sidecar (what the CLI lane
reads): `post` + `conditions` per fully-qualified subject function. The
`is_finite_f` entry uses the v1.9 `is_finite(...)` spec predicate over the
f64 bit-pattern token; the `is_nan_f` entry uses the v1.10 `is_nan(...)`
spec predicate (`result == is_nan(x)`); the `is_infinite_f` entry uses the
v1.11 `is_infinite(...)` spec predicate (`result == is_infinite(x)`) and is
admitted by the v1.11 slice; the `is_sign_negative_f` entry uses the v1.13
`is_sign_negative(...)` spec predicate (`result == is_sign_negative(x)`);
the `is_sign_positive_f` entry uses the v1.16 `is_sign_positive(...)` spec
predicate (`result == is_sign_positive(x)`); the `eq_f` entry uses the v1.12
IEEE-754 f64 equality semantics (`result == (x == y)`, `x == y` lowered to
the exact IEEE-754 equality predicate over both f64 operands); the `id_f`
entry is the v1.14
`f64`-returning identity subject with the IEEE-754-reflexive postcondition
`is_nan(result) || result == x` (NaN inputs satisfy the disjunct because IEEE
equality is not reflexive on NaN). The measured function
`is_finite_then_id` was the fail-closed negative control at this slice (the
exact `0.0` literal decodes, so the rejection moved to the `Call` inside the
collapse path; admitted later in v1.49). The v1.21 exact-literal subjects are `half_f` (0.5),
`neg_one_half_f` (-1.5), `neg_zero_f` (-0.0), `lt_half_f` (x < 0.5),
`eq_half_f` (x == 0.5), and `pick_half_f` (if x == 0.5 { 0.5 } else { 1.5 });
`tenth_f` (0.1) and `big_f` (1e308) were the fail-closed negative controls
at this slice whose decimal literals need rounding and are NOT exactly
binary64 (admitted later in v1.50). In
v1.22 the closed spec grammar admits exactly representable decimal f64
literals, so the sidecar postconditions for those six subjects state the
measured literal claims (`result == 0.5`, `result == -1.5`, `result == -0.0`,
`result == (x < 0.5)`, `result == (x == 0.5)`,
`result == 0.5 || result == 1.5`).
 In v1.23 the measured `copysign_f(x: f64, y: f64) -> f64 { x.copysign(y) }`
subject is added, and the sidecar states its honest postcondition
`is_nan(x) || result == copysign(x, y)` (v1.31 term-call form; the earlier
sign-concordance form `(is_sign_positive(y) && is_sign_positive(result)) ||
(is_sign_negative(y) && is_sign_negative(result))` is still admitted).
 In v1.24 the measured named f64 associated constants are added as eight
new subjects: `inf_const_f` (f64::INFINITY), `neg_inf_const_f`
(f64::NEG_INFINITY), `nan_const_f` (f64::NAN), `max_const_f` (f64::MAX),
`min_const_f` (f64::MIN), `min_pos_const_f` (f64::MIN_POSITIVE),
`eps_const_f` (f64::EPSILON) and `eq_inf_const_f` (x == f64::INFINITY), plus
`copysign_inf_const_f` (x.copysign(f64::INFINITY), the fail-closed negative
control of this slice; the v1.33 slice later admits exact f64 constant
arguments and v1.51 declares its closed sidecar postcondition); the sidecar states their honest postconditions
(`is_infinite(result) && is_sign_positive(result)`,
`is_infinite(result) && is_sign_negative(result)`, `is_nan(result)`,
`is_finite(result) && is_normal(result) && is_sign_positive(result)`,
`is_finite(result) && is_normal(result) && is_sign_negative(result)`,
`is_normal(result) && is_finite(result) && is_sign_positive(result)`,
`is_normal(result) && is_sign_positive(result)`, and
`result == (is_infinite(x) && is_sign_positive(x))`).
 In v1.25 the measured `signum_f(x: f64) -> f64 { x.signum() }` subject is
added; the sidecar states its honest postcondition
`(is_nan(x) && is_nan(result)) || (result == 1.0 || result == -1.0)`.
 In v1.26 the measured `neg_float_f(x: f64) -> f64 { -x }` subject is
added; the sidecar states its honest postcondition
`is_nan(x) || result == neg(x)` (the v1.35 term-call form; the earlier
sign-concordance postcondition over `result` is still admitted).
 In v1.27 the measured `max_f(x: f64, y: f64) -> f64 { x.max(y) }` and
`min_f(x: f64, y: f64) -> f64 { x.min(y) }` subjects are added; the sidecar
states the honest postcondition `is_nan(x) || is_nan(y) || result == max(x, y)`
and `is_nan(x) || is_nan(y) || result == min(x, y)` (v1.31 term-call form; the
earlier `is_nan(result) || result == x || result == y` is still admitted).
 In v1.28 the measured `next_up_f(x: f64) -> f64 { x.next_up() }` and
`next_down_f(x: f64) -> f64 { x.next_down() }` subjects are added; the sidecar
states the honest postconditions `is_nan(x) || result == next_up(x)` and
`is_nan(x) || result == next_down(x)` (v1.31 term-call form; the earlier
order forms `is_nan(x) || x <= result` and `is_nan(x) || result <= x` are still
admitted).
 In v1.29 the eight measured `core::f64::consts` module constants
`pi_const_f` through `log10_2_const_f` are added; the sidecar states the
honest postcondition `is_normal(result) && is_sign_positive(result)` for all
eight.
 In v1.30 the measured `clamp_f` subject (`x: f64, lo: f64, hi: f64 -> f64`,
body `x.clamp(lo, hi)`) is added; the sidecar states the honest postcondition
`is_nan(result) || result == clamp(x, lo, hi)` (v1.31 term-call form; the
earlier `is_nan(x) || result == lo || result == hi || (!(result < lo) &&
!(hi < result))` is still admitted).
 In v1.31 the closed spec grammar admits the f64 term-call forms `abs(x)`,
`copysign(x, y)`, `max(x, y)`, `min(x, y)`, `clamp(x, lo, hi)`, `next_up(x)`
and `next_down(x)`, lowering each to the same expression tree the body
derivation uses; the sidecar states the seven term-call postconditions for
`abs_f`, `copysign_f`, `max_f`, `min_f`, `clamp_f`, `next_up_f` and
`next_down_f`.
 In v1.32 the measured `ne_f(x: f64, y: f64) -> bool { x != y }` subject is
added; the sidecar states the honest postcondition `result == (x != y)`.
 In v1.33 the measured two- and three-argument intrinsic calls with exact f64
constant arguments are added as five new subjects and one fail-closed negative
control. The first subject `clamp_range_f` clamps a value between the constant
bounds zero and one. The second and third subjects `max_half_f` and
`min_half_f` take the larger and the smaller of the argument and the constant
half, respectively. The fourth subject `copysign_neg_f` copies the sign from
the constant negative one, and the fifth `max_half_lhs_f` places the constant
half as the receiver. The control `abs_const_recv_f` passes a
constant to the one-argument absolute value intrinsic, so it stays
fail-closed at this slice (admitted later in v1.43, see below). The sidecar states the honest postconditions over these subjects
using the closed term-call grammar.
 In v1.34 the measured straight-line boolean negation is added as four new
 positive subjects and two fail-closed negative controls. The subject
 `not_bool_f` negates the finiteness predicate of the argument, the subjects
 `not_eq_f` and `not_lt_f` negate the IEEE-754 equality and less-than
 comparisons of two arguments, and `not_param_f` negates a bool parameter.
 The control `not_local_f` reads the predicate result from a local binding,
 which lowers through a `Borrowck` statement outside the straight-line grammar
 (admitted later in v1.42, see below), and the negative control
 `not_and_param_f` negates a short-circuit
 `&&` expression, which lowers through a `Switch` collapse that has no `Not`
 rvalue at that slice (admitted later in v1.48, see below). The sidecar states
 the honest postconditions `result == !is_finite(x)`,
 `result == !(x == y)`, `result == !(x < y)` and `result == !b` over these
 subjects using the closed spec grammar.
 In v1.35 the closed spec grammar admits the one-argument f64 term-call form
 `neg(x)`, lowering it to the same expression tree the v1.26 float negation
 body derivation uses; the sidecar states the term-call postcondition
 `is_nan(x) || result == neg(x)` for `neg_float_f`. A `signum(x)` term call
 stays outside the closed grammar because its lowering does not close under
 the `omega` template in a proposition.
 In v1.36 the measured one-argument `signum` intrinsic with an exact f64
 constant argument is added as the new subject `signum_const_f(x: f64) -> f64`
 (body `1.5_f64.signum()`, ignoring `x`). The sidecar states the honest
 postcondition `result == 1.0`; the derivation lowers the constant argument
 to `rrvF64Signum` with a `ropConstant` f64 operand and the real Lean kernel
 accepts the honest postcondition while refusing wrong claims. The
 `abs_const_recv_f` control remains fail-closed at this slice (admitted later in
 v1.43), and the constant argument of `abs`, `neg`, `next_up` and `next_down`
 stays outside the admitted grammar.
 In v1.37 the measured one-argument bool-returning predicate intrinsics with
 an exact f64 constant argument are added as three new subjects
 `is_finite_const_f(x: f64) -> bool` (body `1.5_f64.is_finite()`),
 `is_sign_negative_const_f(x: f64) -> bool` (body
 `(-1.5_f64).is_sign_negative()`) and `is_normal_const_f(x: f64) -> bool`
 (body `0.5_f64.is_normal()`), each ignoring `x`. The sidecar states the
 honest postconditions `result == is_finite(1.5)`,
 `result == is_sign_negative(-1.5)` and `result == is_normal(0.5)`; the
 derivation lowers each constant argument to its predicate rvalue with a
 `ropConstant` f64 operand and the real Lean kernel accepts the honest
 postcondition while refusing wrong claims. The `abs_const_recv_f` control
 remains fail-closed at this slice (admitted later in v1.43), and the constant
 argument of `abs`, `neg`, `next_up` and `next_down` stays outside the admitted
 grammar.
 In v1.38 the measured one-argument `to_bits` / `from_bits` intrinsics with
 an exact constant argument are added as two new subjects
 `from_bits_const_f(x: f64) -> f64` (body `f64::from_bits(0x3FF0000000000000)`,
 the u64 `Const` value `4607182418800017408`) and
 `to_bits_const_f(x: f64) -> u64` (body `1.0_f64.to_bits()`), each ignoring
 `x`. The sidecar states the honest postconditions `result == 1.0` and
 `result == 4607182418800017408`; the derivation lowers each constant
 argument to its reinterpretation rvalue with a `ropConstant` operand of the
 operand's own sort and the real Lean kernel accepts the honest
 postcondition while refusing wrong values.
 In v1.39 the measured one-argument `next_up` / `next_down` intrinsics with
 an exact f64 constant argument are added as two new subjects
 `next_up_const_f(x: f64) -> f64` (body `1.0_f64.next_up()`) and
 `next_down_const_f(x: f64) -> f64` (body `1.0_f64.next_down()`), each
 ignoring `x`. The sidecar states the honest postconditions
 `is_nan(result) || !(result < 1.0)` and `is_nan(result) || !(1.0 < result)`
 (an exact decimal literal for the neighbour of one is not representable in
 binary64). The derivation lowers each constant argument to its rvalue with
 a `ropConstant` f64 operand and the real Lean kernel accepts the honest
 postcondition while refusing wrong claims.
 In v1.40 the measured integer-to-f64 cast of an exact constant is added as
 two new subjects `u64_to_f64_const_f(x: u64) -> f64` (body `7_u64 as f64`)
 and `u32_to_f64_const_f(x: u64) -> f64` (body `4294967295_u32 as f64`), each
 ignoring `x`. The sidecar states the honest postconditions `result == 7.0`
 and `result == 4294967295.0`; the derivation lowers each exact constant cast
 to the canonical f64 literal operand (the v1.21 literal path) and the real
 Lean kernel accepts the honest postcondition while refusing wrong values. A
 rounded integer, a signed source, a non-f64 destination and a non-constant
 operand stay fail-closed.
 In v1.41 the measured mirror float-to-integer cast of an exact constant is
 added as two new subjects `f64_to_u32_const_f(x: f64) -> u32` (body
 `7.0_f64 as u32`) and `f64_to_u64_const_f(x: f64) -> u64` (body
 `4294967295.0_f64 as u64`), each ignoring `x`, plus the fail-closed
 parameter-cast control `f64_to_u32_param_f(x: f64) -> u32` (body `x as u32`).
 The sidecar states the honest postconditions `result == 7` and
 `result == 4294967295`; the derivation lowers each exact constant cast to
 the canonical integer literal operand and the real Lean kernel accepts the
 honest postcondition while refusing wrong values. A place operand, a
 fractional, negative, non-finite or out-of-range constant stays fail-closed.
 In v1.42 no new function is added: the measured borrow-checker placeholder
 statement `Borrowck(FakeRead)` on a typed local place is admitted on the
 straight-line path (validated and emitted as no canonical statement), which
 promotes the earlier negative control `not_local_f` (body `let b =
 x.is_finite(); !b`) to an admitted subject. The sidecar now states its honest
 postcondition `result == !is_finite(x)`; the derivation lowers the subject to
 the canonical `rrvBoolNot` rvalue and the real Lean kernel accepts the honest
 postcondition while refusing `result == is_finite(x)`. A projection place, a
 `Borrowck` variant other than `FakeRead`, a missing type annotation and an
 unsupported place type stay fail-closed.
 In v1.43 the measured exact f64 constant argument of the one-argument `abs`
 intrinsic is admitted (`oneArgConstSortOk` admits the constant for `abs` and
 the canonical `rrvF64Abs` operand rule accepts an exact f64 constant). The
 earlier control `abs_const_recv_f` (body `-1.5_f64.abs()`, the constant `1.5`
 argument to `abs` followed by the float negation) is promoted to an admitted
 subject and the new subject `abs_neg_const_f(x: f64) -> f64` (body
 `(-1.5_f64).abs()`, the constant `-1.5` argument) is added. The sidecar states
 the honest postcondition `result == 1.5` for `abs_neg_const_f`; the
 derivation lowers the constant argument to `rrvF64Abs` with a `ropConstant`
 f64 operand and the real Lean kernel accepts the honest postcondition while
 refusing `result == -1.5` and `result == 0.5`. The `neg` intrinsic and a
 non-f64 constant argument stay fail-closed at this slice (the `neg` trait
 method is admitted later in v1.44, see below).
 In v1.44 the measured `f64::neg()` `Neg` trait-method call is admitted (the
 opaque `core::ops::arith::<impl Neg for f64>::neg` with the pinned trait impl
 entry and the Self-only trait reference whose Self type is f64, lowered to
 the existing canonical `rrvF64Neg` rvalue and wire tag `0x37`). Two new
 subjects are added: `neg_call_f(x: f64) -> f64` (body `x.neg()`, the place
 operand) and `neg_call_const_f(x: f64) -> f64` (body `0.5_f64.neg()`, the
 exact f64 constant `0.5`). The sidecar states the honest postconditions
 `is_nan(x) || result == neg(x)` and `result == -0.5`; the real Lean kernel
 accepts both and refuses `result == x` and `result == 0.5`. A non-neg trait
 method, a different trait path, a non-f64 Self type and a non-f64 argument
 stay fail-closed.
 In v1.45 the closed spec grammar admits the two bit-pattern conversion term
 calls `to_bits(<f64 term>)` (sort u64) and `from_bits(<u64 term>)` (sort
 f64), the spec-side twins of the v1.20 body intrinsics. Both lower to the
 identity on the token expression the body derivation uses (the IR token of
 an f64 value IS its width-64 bit pattern, and the two conversions are exact
 inverses on every one of the 2^64 tokens with no NaN canonicalization), so a
 postcondition can name the conversion directly. The sidecar now states
 `result == to_bits(x)` for `to_bits_f` and
 `is_nan(result) || result == from_bits(x)` for `from_bits_f`; the real Lean
 kernel accepts both and refuses `result == to_bits(x) + 1` and the unguarded
 `result == from_bits(x)`. A wrong-sort argument, a wrong arity and a bare
 conversion name stay fail-closed. No new fixture function is added (the
 measured fixture stays at seventy-nine functions, seventy-two specs).
 In v1.46 the collapsed expression-tree f64 less-than comparison is admitted:
 the measured subject `pick_lt_half_f(x: f64) -> f64` (body
 `if x < 0.5 { 0.5 } else { 1.5 }`) lowers to the canonical `rrvExpr` tree
 with the `rboLt` form on two f64 operands, and both INV-4 derivations lower
 it to the same exact IEEE-754 less-than predicate the v1.15/v1.17 ordering
 uses (the producer, canonical and wire layers are unchanged; no new wire tag
 is added). The sidecar states the honest postcondition
 `result == 0.5 || result == 1.5` (seventy-three specs); the real Lean kernel
 accepts it and the branch forms and refuses `result == 0.5`, `result == 1.5`
 and the crossed branch claim. Collapsed `Le`/`Gt`/`Ge`/`Ne` and a scalar tree
 comparison on non-scalar non-f64 handles stay fail-closed.
 In v1.47 the remaining collapsed expression-tree f64 ordering and inequality
 forms are admitted: the measured subjects `pick_le_half_f`, `pick_gt_half_f`,
 `pick_ge_half_f` and `pick_ne_half_f` (bodies `if x <= 0.5 { ... }`,
 `if x > 0.5 { ... }`, `if x >= 0.5 { ... }` and `if x != 0.5 { ... }`) lower
 to the canonical `rrvExpr` tree with the `rboLe`/`rboGt`/`rboGe`/`rboNe` forms
 on two f64 operands, and both INV-4 derivations lower them to the same exact
 IEEE-754 predicates the straight-line forms use (`Le`/`Ge` are the
 less-or-equal predicate, `Gt` swaps the less-than operands, `Ne` is the
 negated equality predicate). The producer collapse gate now admits the four
 form names; the wire encoding is the existing tree tag `0x26` with form codes
 `5`/`6`/`7`/`8`, and no new wire tag is added. The sidecar states the honest
 postcondition `result == 0.5 || result == 1.5` (seventy-seven specs); the
 real Lean kernel accepts it and the guarded branch forms and refuses
 `result == 0.5`, `result == 1.5` and the crossed branch claims. Non-f64
 operands inside a collapsed tree stay fail-closed.
 In v1.48 the collapsed-tree boolean negation is admitted: the earlier
 negative control `not_and_param_f(a: bool, b: bool) -> bool` (body
 `!(a && b)`) is promoted to an admitted subject. The producer collapse
 evaluator now evaluates a boolean `Switch` whose branch blocks each bind one
 fresh non-return bool local and fall through as a conditional local binding,
 and the later `UnaryOp Not` on that bool place lowers to the additive
 canonical expression node `rexNot`, serialised as the new tree tag `0x3E`.
 Both INV-4 derivations lower `rexNot` to the same bool negation (a Prop
 operand negates in Prop form, a bool VALUE operand uses the v1.34 value
 complement `1 - operand`). The sidecar states the honest postcondition
 `result == !(a && b)` (seventy-eight specs); the real Lean kernel accepts it
 and refuses `result == (a && b)` and `result == true`. Non-bool operands and
 every other `UnaryOp` shape inside a collapsed tree stay fail-closed.
 In v1.49 the collapsed expression-tree f64 `is_finite` intrinsic is
 admitted: the earlier negative control `is_finite_then_id(x: f64) -> f64`
 (body `if x.is_finite() { x } else { 0.0 }`) is promoted to an admitted
 subject. The producer collapse evaluator now evaluates the opaque
 `core::f64::<impl f64>::is_finite` `Call` on one f64 place with a fresh
 non-return bool destination and binds that local to the additive canonical
 expression node `rexIsFinite`, serialised as the new tree tag `0x3F`. Both
 INV-4 derivations lower `rexIsFinite` to the same f64 bit-pattern finiteness
 predicate. The sidecar states the honest postcondition
 `(is_finite(x) && result == x) || (!is_finite(x) && result == 0.0)`
 (seventy-nine specs); the real Lean kernel accepts it and refuses
 `result == x`, `result == 0.0`, `is_nan(result)` and the crossed branch
 claim. Non-f64 operands and every other `Call` shape inside a collapsed
 tree stay fail-closed.
 In v1.50 the decimal f64 literal conversion is correctly rounded (IEEE-754
 round to nearest, ties to even): the earlier negative controls `tenth_f`
 (body `0.1`, LLBC decimal text `0.10000000000000001`) and `big_f` (body
 `1e308`, LLBC decimal text `1.0E+308`) are promoted to admitted subjects.
 The producer and the closed spec grammar share the one integer-arithmetic
 conversion, which now locates the binary exponent with a small big unsigned
 integer, divides out the 53-bit significand (or the subnormal quantum)
 exactly, and rounds by the exact remainder. The sidecar states the honest
 postconditions `result == 0.1` (0x3FB999999999999A) and `result == 1e308`
 (0x7FE1CCF385EBC8A0) (seventy-nine -> eighty-one specs); the real Lean
 kernel accepts both and refuses `result == 0.2`, `result == 0.0`,
 `result == 1e307` and `result == 0.0` for `big_f`. Overflow to infinity
 (`1e309`) and underflow-to-zero of a nonzero literal (`1e-400`) stay
 fail-closed with named reasons; runtime arithmetic and rounding remain
 outside the closed subset.
 In v1.51 the two last admitted-but-undeclared functions receive sidecar
 postconditions inside the existing closed grammar (no producer, canonical,
 wire or Lean change; no new wire tag). `copysign_inf_const_f` (body
 `x.copysign(f64::INFINITY)`, the v1.24 negative control admitted by v1.33)
 states `is_nan(x) || result == copysign(x, 1.0)` (magnitude `abs(x)`, sign
 bit from the exact constant `1.0`, so the sign is never negative off NaN).
 `abs_const_recv_f` (body `-1.5_f64.abs()`, the v1.33 control admitted by
 v1.43, which lowers to `abs(1.5)` then the float negation) states
 `is_finite(result)` (the exact constant argument is finite and negation
 preserves finiteness; its token value is below the closed omega template
 family, so the sidecar declares the provable finiteness claim instead of an
 equality claim). The sidecar moves from eighty-one to eighty-three specs
 (eighty-three of the eighty-four functions measured at that slice; only
the fail-closed producer control `f64_to_u32_param_f` still had no spec at
that slice). Real Lean kernel
 evidence: `copysign_inf_const_f` accepts the honest post and the guarded
 equality `is_nan(x) || result == abs(x) || result == x` and refuses `is_nan(x) || result ==
 x`, `is_nan(x) || result == neg(x)`, unguarded `result == copysign(x, 1.0)`,
 `is_nan(x) || result == copysign(x, -1.0)` and `is_nan(result)`;
 `abs_const_recv_f` accepts the honest post and `!is_nan(result) &&
 !is_infinite(result)` and refuses `is_sign_negative(result)`,
 `is_normal(result) && is_sign_negative(result)`, `is_normal(result)`,
 `result == 0.0`, `result == 1.5` and `is_infinite(result)`. Honest limits:
 sidecar closure only, never runtime arithmetic, conversions or a non-finite
 literal.

 In v1.52 the collapsed expression-tree f64 `is_nan` intrinsic is admitted:
 the new measured subject `nan_else_id(x: f64) -> f64` (body `if x.is_nan()
 { 0.0 } else { x }`) is added to the fixture and the producer collapse
 evaluator now evaluates the opaque `core::f64::<impl f64>::is_nan` `Call` on
 one f64 place with a fresh non-return bool destination and binds that local
 to the additive canonical expression node `rexIsNan`, serialised as the new
 tree tag `0x40`. Both INV-4 derivations lower `rexIsNan` to the same f64
 bit-pattern NaN predicate. The sidecar states the honest postcondition
 `(is_nan(x) && result == 0.0) || (!is_nan(x) && result == x)` (eighty-four
 specs at that slice; eighty-four of the then eighty-five measured functions,
 only the fail-closed control `f64_to_u32_param_f` still had no spec); the real Lean
 kernel accepts it and refuses `result == x`, `result == 0.0`,
 `is_finite(result)` and the crossed branch claim. Non-f64 operands and every
 other `Call` shape inside a collapsed tree stay fail-closed.

 In v1.53 the collapsed expression-tree f64 `is_infinite` intrinsic is
 admitted: the new measured subject `inf_else_neg_f(x: f64) -> f64` (body
 `if x.is_infinite() { 0.0 } else { x }`) is added to the fixture and the
 producer collapse evaluator now evaluates the opaque
 `core::f64::<impl f64>::is_infinite` `Call` on one f64 place with a fresh
 non-return bool destination and binds that local to the additive canonical
 expression node `rexIsInfinite`, serialised as the new tree tag `0x42`. Both
 INV-4 derivations lower `rexIsInfinite` to the same f64 bit-pattern infinity
 predicate. The sidecar states the honest postcondition
 `(is_infinite(x) && result == 0.0) || (is_nan(x) && is_nan(result)) || (!is_infinite(x) && !is_nan(x) && result == x)`
 (eighty-five specs at that slice; eighty-five of the then eighty-six
 measured functions, only the fail-closed control `f64_to_u32_param_f` still
 had no spec). Honest
 limit: the else branch returns the input token unchanged, so a NaN input
 passes through; the disjunct `is_nan(x) && is_nan(result)` covers that
 case and the sidecar states the three-way obligation. The real Lean kernel
 accepts it and refuses `result == x`, `result == 0.0`, `is_finite(result)`
 and the crossed branch claim. Non-f64 operands and every other `Call` shape
 inside a collapsed tree stay fail-closed.

 In v1.54 the collapsed expression-tree f64 `is_sign_negative` intrinsic is
 admitted: the new measured subject `signbit_else_neg_f(x: f64) -> f64`
 (body `if x.is_sign_negative() { 0.0 } else { x }`) is added to the fixture
 and the producer collapse evaluator now evaluates the opaque
 `core::f64::<impl f64>::is_sign_negative` `Call` on one f64 place with a
 fresh non-return bool destination and binds that local to the additive
 canonical expression node `rexIsSignNegative`, serialised as the new tree
 tag `0x43`. Both INV-4 derivations lower `rexIsSignNegative` to the same f64
 bit-pattern sign predicate. The sidecar states the honest postcondition
 `(is_sign_negative(x) && result == 0.0) || (is_nan(x) && is_nan(result))
 || (!is_sign_negative(x) && !is_nan(x) && result == x)` (eighty-six specs at that slice;
 eighty-six of the then eighty-seven measured functions, only the fail-closed
 control `f64_to_u32_param_f` still had no spec). The real Lean kernel
 accepts it and refuses `result == x`, `result == 0.0`, `is_finite(result)`
 and the crossed branch claim. Non-f64 operands and every other `Call` shape
 inside a collapsed tree stay fail-closed.

 In v1.55 the collapsed expression-tree f64 `is_sign_positive` intrinsic is
 admitted: the new measured subject `posbit_else_neg_f(x: f64) -> f64`
 (body `if x.is_sign_positive() { 0.0 } else { x }`) is added to the fixture
 and the producer collapse evaluator now evaluates the opaque
 `core::f64::<impl f64>::is_sign_positive` `Call` on one f64 place with a
 fresh non-return bool destination and binds that local to the additive
 canonical expression node `rexIsSignPositive`, serialised as the new tree
 tag `0x44`. Both INV-4 derivations lower `rexIsSignPositive` to the same f64
 bit-pattern sign predicate. The sidecar states the honest postcondition
 `(is_sign_positive(x) && result == 0.0) || (is_nan(x) && is_nan(result))
 || (!is_sign_positive(x) && !is_nan(x) && result == x)` (eighty-seven specs at that slice;
 eighty-seven of the then eighty-eight measured functions, only the fail-closed
 control `f64_to_u32_param_f` still had no spec). The real Lean kernel
 accepts it and refuses `result == x`, `result == 0.0`, `is_finite(result)`
 and the crossed branch claim. Non-f64 operands and every other `Call` shape
 inside a collapsed tree stay fail-closed.

 In v1.56 the collapsed expression-tree f64 `is_normal` intrinsic is
 admitted: the new measured subject `normal_else_neg_f(x: f64) -> f64`
 (body `if x.is_normal() { 0.0 } else { x }`) is added to the fixture
 and the producer collapse evaluator now evaluates the opaque
 `core::f64::<impl f64>::is_normal` `Call` on one f64 place with a
 fresh non-return bool destination and binds that local to the additive
 canonical expression node `rexIsNormal`, serialised as the new tree
 tag `0x45`. Both INV-4 derivations lower `rexIsNormal` to the same f64
 bit-pattern exponent-class predicate. The sidecar states the honest postcondition
 `(is_normal(x) && result == 0.0) || (is_nan(x) && is_nan(result))
 || (!is_normal(x) && !is_nan(x) && result == x)` (eighty-eight specs at that slice;
 eighty-eight of the then eighty-nine measured functions, only the fail-closed
 control `f64_to_u32_param_f` still had no spec). The real Lean kernel
 accepts it and refuses `result == x`, `result == 0.0`, `is_finite(result)`
 and the crossed branch claim. Non-f64 operands and every other `Call` shape
 inside a collapsed tree stay fail-closed.

 In v1.57 the collapsed expression-tree f64 `is_subnormal` intrinsic is
 admitted: the new measured subject `subnorm_else_neg_f(x: f64) -> f64`
 (body `if x.is_subnormal() { 0.0 } else { x }`) is added to the fixture
 and the producer collapse evaluator now evaluates the opaque
 `core::f64::<impl f64>::is_subnormal` `Call` on one f64 place with a
 fresh non-return bool destination and binds that local to the additive
 canonical expression node `rexIsSubnormal`, serialised as the new tree
 tag `0x46`. Both INV-4 derivations lower `rexIsSubnormal` to the same f64
 bit-pattern exponent-class predicate. The sidecar states the honest postcondition
 `(is_subnormal(x) && result == 0.0) || (is_nan(x) && is_nan(result))
 || (!is_subnormal(x) && !is_nan(x) && result == x)` (eighty-nine specs at that slice;
 eighty-nine of the then ninety measured functions, only the fail-closed
 control `f64_to_u32_param_f` still had no spec). The real Lean kernel
 accepts it and refuses `result == x`, `result == 0.0`, `is_finite(result)`
 and the crossed branch claim. Non-f64 operands and every other `Call` shape
 inside a collapsed tree stay fail-closed.

 In v1.58 the measured float negation `UnaryOp Neg(Wrap)` on one f64 place
 inside a collapsed expression tree is admitted: the new measured subject
 `neg_else_id_f(x: f64) -> f64` (body `if x.is_finite() { -x } else { x }`)
 is added to the fixture and the collapse evaluator now wraps the f64 operand
 in the additive canonical expression node `rexF64Neg`, serialised as the new
 tree tag `0x47`. Both INV-4 derivations lower `rexF64Neg` to the v1.26
 bit-pattern sign flip (`rustF64NegExpr` / `f64NegExpr`). The sidecar states
 `!is_finite(x) || result == neg(x)` (ninety specs at that slice; ninety of the then ninety-one
 measured functions, only the fail-closed control `f64_to_u32_param_f` still
 had no spec). Honest limit: the else branch returns the input token
 unchanged, so a non-finite input passes through unconstrained; the exact
 two-branch form is refused by the real Lean kernel because `omega` does not
 case-split on `is_finite`. Non-f64 operands, other UnaryOp operators and
 every other `Call` shape inside a collapsed tree stay fail-closed.

 In v1.59 the opaque f64 `abs` intrinsic `Call` whose destination is the
 return place inside a collapsed branch block is admitted: the new measured
 subject `abs_else_id_f(x: f64) -> f64` (body `if x.is_finite() { x.abs() }
 else { x }`) is added to the fixture and the collapse evaluator binds the
 return-place destination to the additive canonical expression node
 `rexF64Abs`, serialised as the new tree tag `0x48`. Both INV-4 derivations
 lower `rexF64Abs` to the v1.19 bit-pattern absolute value
 (`rustF64AbsExpr` / `f64AbsExpr`). The sidecar states `is_nan(x) || result
 == abs(x)` (ninety-one specs at that slice; ninety-one of the then ninety-two
 measured functions, only the fail-closed control `f64_to_u32_param_f` still
 had no spec). Honest limit: the else branch returns the input token unchanged,
 so a non-finite input passes through; `is_nan(x)` covers NaN and the
 third disjunct `result == x` covers the infinite pass-through (the two-way
 form `is_nan(x) || result == abs(x) || result == x` is refused by the real Lean kernel).
 Non-return destinations, other intrinsics and every other `Call` shape
 inside a collapsed tree stay fail-closed.

 In v1.60 the opaque f64 `next_up` intrinsic `Call` whose destination is the
 return place inside a collapsed branch block is admitted: the new measured
 subject `next_up_else_id_f(x: f64) -> f64` (body `if x.is_finite() {
 x.next_up() } else { x }`) is added to the fixture and the collapse evaluator
 binds the return-place destination to the additive canonical expression node
 `rexF64NextUp`, serialised as the new tree tag `0x49`. Both INV-4 derivations
 lower `rexF64NextUp` to the v1.28 bit-pattern nextUp (`rustF64NextUpExpr` /
 `f64NextUpExpr`). The sidecar states `!is_finite(x) || result == next_up(x)`
 (ninety-two specs at that slice; ninety-two of the then ninety-three measured
 functions, only the fail-closed control `f64_to_u32_param_f` still had no
 spec). Honest limit: the else branch returns the input token unchanged, so a
 non-finite
 input passes through and the sidecar states the `!is_finite(x) || result ==
 next_up(x)` obligation (the branch is only entered for a finite operand,
 where `next_up` keeps the sign and steps the token; the `is_nan(x) ||
 result == next_up(x)` form is refused by the real Lean kernel). Non-return
 destinations, other intrinsics and every other `Call` shape inside a
 collapsed tree stay fail-closed.

 In v1.61 the opaque f64 `next_down` intrinsic `Call` whose destination is the
 return place inside a collapsed branch block is admitted: the new measured
 subject `next_down_else_id_f(x: f64) -> f64` (body `if x.is_finite() {
 x.next_down() } else { x }`) is added to the fixture and the collapse evaluator
 binds the return-place destination to the additive canonical expression node
 `rexF64NextDown`, serialised as the new tree tag `0x4A`. Both INV-4
 derivations lower `rexF64NextDown` to the v1.28 bit-pattern nextDown
 (`rustF64NextDownExpr` / `f64NextDownExpr`). The sidecar states `!is_finite(x)
 || result == next_down(x)` (ninety-three specs at that slice; ninety-three of the then
 ninety-four measured functions, only the fail-closed control
 `f64_to_u32_param_f` still had no spec). Honest limit: the else branch
 returns the input token unchanged, so a non-finite input passes through and
 the sidecar states the `!is_finite(x) || result == next_down(x)` obligation
 (the branch is only entered for a finite operand, where `next_down` keeps the
 sign and steps the token; the `is_nan(x) || result == next_down(x)` form is
 refused by the real Lean kernel). Non-return destinations, other intrinsics
 and every other `Call` shape inside a collapsed tree stay fail-closed.

 In v1.62 the opaque f64 `signum` intrinsic `Call` whose destination is the
 return place inside a collapsed branch block is admitted: the new measured
 subject `signum_else_id_f(x: f64) -> f64` (body `if x.is_finite() {
 x.signum() } else { x }`) is added to the fixture and the collapse evaluator
 binds the return-place destination to the additive canonical expression node
 `rexF64Signum`, serialised as the new tree tag `0x4B`. Both INV-4 derivations
 lower `rexF64Signum` to the v1.25 bit-pattern signum (`rustF64SignumExpr` /
 `f64SignumExpr`). The sidecar states `!is_finite(x) || result == 1.0 || result == -1.0`
 (ninety-four specs at that slice; ninety-four of the then ninety-five
 measured functions, only the fail-closed control `f64_to_u32_param_f` still
 had no spec). Honest
 limit: the else branch returns the input token unchanged, so a non-finite
 input passes through and the sidecar states the `!is_finite(x) || result ==
 1.0 || result == -1.0` obligation (the branch is only entered for a finite operand, where
 `signum` returns 1.0 or -1.0 by the sign of the token; the spec grammar has
 no `signum(x)` term call, so the post spells the two result values out and the
 unguarded `result == 1.0 || result == -1.0` form is refused by the real Lean
 kernel on a non-finite pass-through). Non-return
 destinations, other intrinsics and every other `Call` shape inside a
 collapsed tree stay fail-closed.

 In v1.63 the opaque Neg trait-method intrinsic `x.neg()` `Call` whose
 destination is the return place inside a collapsed branch block is admitted:
 the new measured subject `neg_call_else_id_f(x: f64) -> f64` (body `if
 x.is_finite() { x.neg() } else { x }`) is added to the fixture and the
 collapse evaluator binds the return-place destination to the additive
 canonical expression node `rexF64NegCall`, serialised as the new tree tag
 `0x4C`. Both INV-4 derivations lower `rexF64NegCall` to the v1.26 bit-pattern
 sign flip (`rustF64NegExpr` / `f64NegExpr`). The sidecar states `!is_finite(x)
 || result == neg(x)` (ninety-five specs at that slice; ninety-five of the then ninety-six
 measured functions, only the fail-closed control `f64_to_u32_param_f` still
 had no spec). Honest limit: the else branch returns the input token unchanged,
 so a non-finite input passes through and the sidecar states the
 `!is_finite(x) || result == neg(x)` obligation (the branch is only entered
 for a finite operand, where the `Neg` trait method flips the sign bit; the
 unguarded `result == neg(x)` form is refused by the real Lean kernel on a
 non-finite pass-through). Non-return destinations, other intrinsics and every
 other `Call` shape inside a collapsed tree stay fail-closed.

 In v1.64 the opaque f64 `copysign` intrinsic `Call` whose destination is the
 return place inside a collapsed branch block is admitted: the new measured
 subject `copysign_else_const_f(x: f64) -> f64` (body `if x.is_finite() {
 x.copysign(1.0) } else { x }`, a place magnitude and an exact f64 constant
 sign) is added to the fixture and the collapse evaluator binds the
 return-place destination to the additive canonical expression node
 `rexF64CopySign`, serialised as the new tree tag `0x4D`. Both INV-4
 derivations lower `rexF64CopySign` to the v1.23 bit-pattern copysign
 (`rustF64CopySignExpr` / `f64CopySignExpr`). The sidecar states `!is_finite(x)
 || result == copysign(x, 1.0)` (ninety-six specs at that slice; ninety-six of the then
 ninety-seven measured functions, only the fail-closed control
 `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns
 the input token unchanged, so a non-finite input passes through and the
 sidecar states the `!is_finite(x) || result == copysign(x, 1.0)` obligation
 (the branch is only entered for a finite operand, where copysign keeps the
 magnitude and takes the sign of the constant; the unguarded
 `result == copysign(x, 1.0)` form is refused by the real Lean kernel on a
 non-finite pass-through). Non-return destinations, other argument shapes and
 every other `Call` shape inside a collapsed tree stay fail-closed.

 In v1.65 the opaque f64 `max` intrinsic `Call` whose destination is the
 return place inside a collapsed branch block is admitted: the new measured
 subject `max_else_half_f(x: f64) -> f64` (body `if x.is_finite() {
 x.max(0.5) } else { x }`, a place lhs and an exact f64 constant rhs) is added
 to the fixture and the collapse evaluator binds the return-place destination
 to the additive canonical expression node `rexF64Max`, serialised as the new
 tree tag `0x4E`. Both INV-4 derivations lower `rexF64Max` to the v1.27
 bit-pattern maximum (`rustF64MaxExpr` / `f64MaxExpr`). The sidecar states
 `!is_finite(x) || result == max(x, 0.5)` (ninety-seven specs at that slice; ninety-seven of the then
 ninety-eight measured functions, only the fail-closed control
 `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns
 the input token unchanged, so a non-finite input passes through and the
 sidecar states the `!is_finite(x) || result == max(x, 0.5)` obligation (the
 branch is only entered for a finite operand; the unguarded
 `result == max(x, 0.5)` form is refused by the real Lean kernel on a
 non-finite pass-through). Non-return destinations, other argument shapes and
 every other `Call` shape inside a collapsed tree stay fail-closed.

 In v1.66 the opaque f64 `min` intrinsic `Call` whose destination is the
 return place inside a collapsed branch block is admitted: the new measured
 subject `min_else_half_f(x: f64) -> f64` (body `if x.is_finite() {
 x.min(0.5) } else { x }`, a place lhs and an exact f64 constant rhs) is added
 to the fixture and the collapse evaluator binds the return-place destination
 to the additive canonical expression node `rexF64Min`, serialised as the new
 tree tag `0x4F`. Both INV-4 derivations lower `rexF64Min` to the v1.27
 bit-pattern minimum (`rustF64MinExpr` / `f64MinExpr`). The sidecar states
 `!is_finite(x) || result == min(x, 0.5)` (ninety-eight specs at that slice; ninety-eight of the then
 ninety-nine measured functions, only the fail-closed control
 `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns
 the input token unchanged, so a non-finite input passes through and the
 sidecar states the `!is_finite(x) || result == min(x, 0.5)` obligation (the
 branch is only entered for a finite operand; the unguarded
 `result == min(x, 0.5)` form is refused by the real Lean kernel on a
 non-finite pass-through). Non-return destinations, other argument shapes and
 every other `Call` shape inside a collapsed tree stay fail-closed.

 In v1.67 the opaque f64 `clamp` intrinsic `Call` whose destination is the
 return place inside a collapsed branch block is admitted: the new measured
 subject `clamp_else_const_f(x: f64) -> f64` (body `if x.is_finite() {
 x.clamp(0.0, 1.0) } else { x }`, a place value and two exact f64 constant
 bounds) is added to the fixture and the collapse evaluator binds the
 return-place destination to the additive canonical expression node
 `rexF64Clamp`, serialised as the new tree tag `0x50`. Both INV-4 derivations
 lower `rexF64Clamp` to the v1.30 clamp expression (`rustF64ClampExpr` /
 `f64ClampExpr`). The sidecar states `!is_finite(x) || result == clamp(x, 0.0,
 1.0)` (ninety-nine specs at that slice; ninety-nine of the then one hundred
 measured functions, only the fail-closed control `f64_to_u32_param_f` still
 had no spec). Honest
 limit: the else branch returns the input token unchanged, so a non-finite
 input passes through and the sidecar states the `!is_finite(x) || result ==
 clamp(x, 0.0, 1.0)` obligation (the branch is only entered for a finite
 operand; the unguarded `result == clamp(x, 0.0, 1.0)` form is refused by the
 real Lean kernel on a non-finite pass-through). Non-return destinations, other
 argument shapes and every other `Call` shape inside a collapsed tree stay
 fail-closed.

 In v1.68 the opaque f64 `max` intrinsic in the two-place shape whose
 destination is the return place inside a collapsed branch block is admitted:
 the new measured subject `max_else_place_f(x: f64) -> f64` (body `if
 x.is_finite() { x.max(x) } else { x }`, two f64 places) is added to the
 fixture and the collapse evaluator binds the return-place destination to the
 existing `rexF64Max` node (wire tag `0x4E`, unchanged). Both INV-4
 derivations lower the two-place `rexF64Max` to the v1.27 bit-pattern maximum
 (`rustF64MaxExpr` / `f64MaxExpr`). The sidecar states `!is_finite(x) ||
 result == max(x, x)` (one hundred specs at that slice; one hundred of the then
 one hundred and one measured functions, only the fail-closed control
 `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns the input token
 unchanged, so a non-finite input passes through and the sidecar states the
 `!is_finite(x) || result == max(x, x)` obligation (the unguarded
 `result == max(x, x)` form is refused by the real Lean kernel on a
 non-finite pass-through). The two-place shape is admitted for `max` only;
 `min`/`copysign`/`clamp` keep their place-plus-constant shapes and every
 other `Call` shape inside a collapsed tree stays fail-closed.

 In v1.69 the opaque f64 `min` intrinsic in the two-place shape whose
 destination is the return place inside a collapsed branch block is admitted:
 the new measured subject `min_else_place_f(x: f64) -> f64` (body `if
 x.is_finite() { x.min(x) } else { x }`, two f64 places) is added to the
 fixture and the collapse evaluator binds the return-place destination to the
 existing `rexF64Min` node (wire tag `0x4F`, unchanged). Both INV-4
 derivations lower the two-place `rexF64Min` to the v1.27 bit-pattern minimum
 (`rustF64MinExpr` / `f64MinExpr`). The sidecar states `!is_finite(x) ||
 result == min(x, x)` (one hundred and one specs at that slice; one hundred and one
 of the then one hundred and two measured functions, only the fail-closed
 control `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns
 the input token unchanged, so a non-finite input passes through and the
 sidecar states the `!is_finite(x) || result == min(x, x)` obligation (the
 unguarded `result == min(x, x)` form is refused by the real Lean kernel on a
 non-finite pass-through). The two-place shape is admitted for `max` and `min`
 only; `copysign`/`clamp` keep their place-plus-constant shapes and every
 other `Call` shape inside a collapsed tree stays fail-closed.

 In v1.70 the opaque f64 `copysign` intrinsic in the two-place shape whose
 destination is the return place inside a collapsed branch block is admitted:
 the new measured subject `copysign_else_place_f(x: f64) -> f64` (body `if
 x.is_finite() { x.copysign(x) } else { x }`, two f64 places) is added to the
 fixture and the collapse evaluator binds the return-place destination to the
 existing `rexF64CopySign` node (wire tag `0x4D`, unchanged). Both INV-4
 derivations lower the two-place `rexF64CopySign` to the v1.23 copysign
 expression (`rustF64CopySignExpr` / `f64CopySignExpr`). The sidecar states
 `!is_finite(x) || result == copysign(x, x)` (one hundred and two specs at that slice;
 one hundred and two of the then one hundred and three measured functions, only
 the fail-closed control `f64_to_u32_param_f` still had no spec). Honest limit: the
 else branch returns the input token unchanged, so a non-finite input passes
 through and the sidecar states the `!is_finite(x) || result == copysign(x,
 x)` obligation (the unguarded `result == copysign(x, x)` form is refused by
 the real Lean kernel on a non-finite pass-through). The two-place shape is
 admitted for `copysign` / `max` / `min`; `clamp` keeps its
 place-plus-two-constants shape and every other `Call` shape inside a collapsed
 tree stays fail-closed.

 In v1.71 the opaque f64 `clamp` intrinsic in the three-place shape whose
 destination is the return place inside a collapsed branch block is admitted:
 the new measured subject `clamp_else_place_f(x: f64) -> f64` (body `if
 x.is_finite() { x.clamp(x, x) } else { x }`, three f64 places) is added to the
 fixture and the collapse evaluator binds the return-place destination to the
 existing `rexF64Clamp` node (wire tag `0x50`, unchanged). Both INV-4
 derivations lower the three-place `rexF64Clamp` to the v1.30 clamp expression
 (`rustF64ClampExpr` / `f64ClampExpr`). The sidecar states `!is_finite(x) ||
 result == clamp(x, x, x)` (one hundred and three specs at that slice;
 one hundred and three of the then one hundred and four measured functions, only
 the fail-closed control `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns
 the input token unchanged, so a non-finite input passes through and the
 sidecar states the `!is_finite(x) || result == clamp(x, x, x)` obligation (the
 unguarded `result == clamp(x, x, x)` form is refused by the real Lean kernel
 on a non-finite pass-through). The three-place shape is admitted for `clamp`
 only; `copysign` / `max` / `min` keep their place-plus-constant and two-place
 shapes and every other `Call` shape inside a collapsed tree stays fail-closed.

 In v1.72 the collapsed-tree nested Call is admitted: the new measured subject
 `abs_then_max_f(x: f64) -> f64` (body `if x.is_finite() { x.abs().max(1.0) }
 else { x }`) is added to the fixture. The opaque f64 `abs` intrinsic Call binds
 a FRESH non-return f64 place inside the collapsed branch block and the outer
 opaque f64 `max` Call consumes that place as its lhs (return-place
 destination, exact f64 constant rhs `1.0`), so the collapse evaluator admits
 the five unary f64 intrinsics `abs`, `next_up`, `next_down`, `signum` and
 `neg` with either the return-place destination or a fresh non-return f64
 place and binds the destination to `rexF64Abs(x tree)`; the outer `max` binds
 the return place to the existing `rexF64Max(rexF64Abs(x), 1.0)` tree (wire
 tags `0x48` and `0x4E`, unchanged). Both INV-4 derivations lower the nested
 tree to the v1.27 maximum over the v1.19 absolute value
 (`rustF64MaxExpr` / `f64MaxExpr` over `rustF64AbsExpr` / `f64AbsExpr`). The
 sidecar states `!is_finite(x) || result == max(abs(x), 1.0)` (one hundred and
 four specs at that slice; one hundred and four of the then one hundred and
 five measured functions, only the fail-closed control `f64_to_u32_param_f`
 still had no spec). Honest limit: the else branch returns the input token unchanged, so a
 non-finite input passes through and the sidecar states the `!is_finite(x) ||
 result == max(abs(x), 1.0)` obligation (the unguarded form is refused by the
 real Lean kernel on a non-finite pass-through). The nested shape is admitted
 for the five unary f64 intrinsics binding a fresh non-return f64 place that
 an outer collapsed Call of any admitted shape consumes in one of its f64
 place positions; a re-assigned or non-f64 destination and every other `Call`
 shape inside a collapsed tree stay fail-closed.

 In v1.73 the symmetric nesting is admitted: the new measured subject
 `max_place_then_abs_f(x: f64) -> f64` (body `if x.is_finite() {
 x.max(x).abs() } else { x }`) is added to the fixture. The opaque two-place
 f64 `max` Call binds a FRESH non-return f64 local `Local4` inside the
 collapsed branch block and the outer opaque f64 `abs` Call (return-place
 destination) consumes that place, so the destination of the four collapsed
 Call adapters `copysign` / `max` / `min` / `clamp` may now be the return
 place OR a fresh non-return f64 place (a re-assigned place or a non-f64
 destination type stays rejected) and the return place is bound to the
 existing nested canonical expression node `rexF64Abs(rexF64Max(x, x))` (wire
 tags `0x48` and `0x4E`, unchanged). Both INV-4 derivations lower the nested
 tree to the v1.19 absolute value over the v1.27 maximum (`rustF64AbsExpr` /
 `f64AbsExpr` over `rustF64MaxExpr` / `f64MaxExpr`). The sidecar states
 `!is_finite(x) || result == abs(max(x, x))` (one hundred and five specs at
 that slice; one hundred and five of the then one hundred and six measured
 functions, only the fail-closed control `f64_to_u32_param_f` still had no
 spec). Honest limit:
 the else branch returns the input token unchanged, so a non-finite input
 passes through and the sidecar states the `!is_finite(x) || result ==
 abs(max(x, x))` obligation (the unguarded form is refused by the real Lean
 kernel on a non-finite pass-through). The nested shape is admitted where an
 outer unary f64 intrinsic (or another collapsed Call) consumes a fresh
 non-return f64 place bound by a collapsed `copysign` / `max` / `min` / `clamp`
 Call; a re-assigned or non-f64 destination and every other `Call` shape
 inside a collapsed tree stay fail-closed.

 In v1.74 a three-step nesting is admitted without any source change: the new
 measured subject `max_place_then_abs_then_neg_f(x: f64) -> f64` (body `if
 x.is_finite() { x.max(x).abs().neg() } else { x }`) is added to the fixture.
 The opaque two-place `max` Call binds the fresh non-return f64 local `Local5`,
 the opaque `abs` Call binds the fresh non-return f64 local `Local4` from that
 place, and the outer opaque `Neg` trait-method `neg` Call (return-place
 destination) consumes `Local4`, so the return place is bound to the existing
 three-level nested canonical expression node
 `rexF64NegCall(rexF64Abs(rexF64Max(x, x)))` (wire tags `0x4C`, `0x48` and
 `0x4E`, unchanged). Both INV-4 derivations lower the nested tree to the v1.63
 collapsed `Neg` trait-method negation over the v1.19 absolute value over the
 v1.27 maximum (`rustF64NegExpr` / `f64NegExpr` over `rustF64AbsExpr` /
 `f64AbsExpr` over `rustF64MaxExpr` / `f64MaxExpr`). The sidecar states
 `!is_finite(x) || result == neg(abs(max(x, x)))` (one hundred and six specs
 at that slice; one hundred and six of the then one hundred and seven measured
 functions, only the fail-closed control `f64_to_u32_param_f` still had no
 spec). Honest limit: the else branch returns the input token unchanged, so a non-finite
 input passes through and the sidecar states the `!is_finite(x) || result ==
 neg(abs(max(x, x)))` obligation (the unguarded form is refused by the real
 Lean kernel on a non-finite pass-through). The chain shape is admitted only
 where each inner collapsed Call binds a fresh non-return f64 place consumed
 by the next admitted Call; a re-assigned or non-f64 destination and every
 other `Call` shape inside a collapsed tree stay fail-closed.

 In v1.75 the constant-lhs shape of the collapsed f64 `max` / `min` Call is
 admitted: the new measured subjects `max_const_lhs_f(x: f64) -> f64` (body
 `if x.is_finite() { 1.0_f64.max(x) } else { x }`) and `min_const_lhs_f(x:
 f64) -> f64` (body `if x.is_finite() { 1.0_f64.min(x) } else { x }`) are
 added to the fixture. The lhs of the collapsed `max` / `min` adapter may now
 be an EXACT f64 constant (or a re-used f64 place); the rhs keeps its v1.65 /
 v1.66 / v1.68 / v1.69 shapes and the destination keeps its return-place or
 fresh non-return f64 place shapes. Both subjects lower to the existing
 canonical nodes `rexF64Max(1.0, x)` / `rexF64Min(1.0, x)` (wire tags `0x4E` /
 `0x4F`, unchanged). The sidecar states `!is_finite(x) || result ==
 max(1.0, x)` and `!is_finite(x) || result == min(1.0, x)` (one hundred and
 eight specs at that slice; one hundred and eight of the then one hundred and
 nine measured functions, only the fail-closed control `f64_to_u32_param_f`
 still had no spec). Honest limit: the else branch returns the input token unchanged, so a
 non-finite input passes through and the sidecar states the
 `!is_finite(x) || result == max(1.0, x)` / `min(1.0, x)` obligation (the
 unguarded form is refused by the real Lean kernel on a non-finite
 pass-through). A non-f64 constant lhs, a non-f64 lhs place, a non-f64 rhs
 and every other `Call` shape inside a collapsed tree stay fail-closed.

 In v1.76 the nested abs-then-min shape is admitted without any source change:
 the new measured subject `abs_then_min_f(x: f64) -> f64` (body `if
 x.is_finite() { x.abs().min(1.0) } else { x }`) is added to the fixture, the
 min counterpart of the v1.72 `abs_then_max_f` subject. The opaque unary `abs`
 Call binds the fresh non-return f64 local `Local4` and the outer opaque `min`
 Call (f64 place lhs `Local4`, exact f64 constant rhs `1.0`) binds the return
 place, so the return place is bound to the existing nested canonical
 expression node `rexF64Min(rexF64Abs(x), 1.0)` (wire tags `0x48` and `0x4F`,
 unchanged). Both INV-4 derivations lower the nested tree to the v1.19
 absolute value under the v1.27 minimum (`rustF64AbsExpr` / `f64AbsExpr`
 under `rustF64MinExpr` / `f64MinExpr`). The sidecar states `!is_finite(x) ||
 result == min(abs(x), 1.0)` (one hundred and nine specs at that slice; one
 hundred and nine of the then one hundred and ten measured functions, only the
 fail-closed control `f64_to_u32_param_f` still had no spec). Honest limit: the else
 branch returns the input token unchanged, so a non-finite input passes
 through and the sidecar states the `!is_finite(x) || result == min(abs(x),
 1.0)` obligation (the unguarded form is refused by the real Lean kernel on a
 non-finite pass-through). The nested shape is admitted only where an outer
 unary f64 intrinsic (or another collapsed Call) consumes a fresh non-return
 f64 place bound by a collapsed `copysign` / `max` / `min` / `clamp` Call; a
 re-assigned or non-f64 destination and every other `Call` shape inside a
 collapsed tree stay fail-closed.

 In v1.77 the nested abs-then-clamp shape is admitted without any source change:
 the new measured subject `abs_then_clamp_f(x: f64) -> f64` (body `if
 x.is_finite() { x.abs().clamp(0.0, 1.0) } else { x }`) is added to the
 fixture, the clamp counterpart of the v1.72 `abs_then_max_f` and v1.76
 `abs_then_min_f` subjects. The opaque unary `abs` Call binds the fresh
 non-return f64 local `Local4` and the outer opaque `clamp` Call (f64 place
 value `Local4`, exact f64 constant bounds `0.0` and `1.0`) binds the return
 place, so the return place is bound to the existing nested canonical
 expression node `rexF64Clamp(rexF64Abs(x), 0.0, 1.0)` (wire tags `0x48` and
 `0x50`, unchanged). Both INV-4 derivations lower the nested tree to the v1.19
 absolute value under the v1.30 three-place clamp (`rustF64AbsExpr` /
 `f64AbsExpr` under `rustF64ClampExpr` / `f64ClampExpr`). The sidecar states
 `!is_finite(x) || result == clamp(abs(x), 0.0, 1.0)` (one hundred and ten
 specs at that slice; one hundred and ten of the then one hundred and eleven
 measured functions, only the fail-closed control `f64_to_u32_param_f` still
 had no spec). Honest
 limit: the else branch returns the input token unchanged, so a non-finite
 input passes through and the sidecar states the `!is_finite(x) || result ==
 clamp(abs(x), 0.0, 1.0)` obligation (the unguarded form is refused by the real
 Lean kernel on a non-finite pass-through; the equivalent guarded form
 `!is_finite(x) || result == min(abs(x), 1.0)` is accepted). The nested shape is admitted only
 where an outer collapsed Call consumes a fresh non-return f64 place bound by
 an inner collapsed `abs` / `copysign` / `max` / `min` / `clamp` Call; a
 re-assigned or non-f64 destination and every other `Call` shape inside a
 collapsed tree stay fail-closed.

 In v1.78 the nested copysign-const-then-neg shape is admitted without any
 source change: the new measured subject `copysign_const_then_neg_f(x: f64) ->
 f64` (body `if x.is_finite() { x.copysign(1.0).neg() } else { x }`) is added
 to the fixture. The opaque binary `copysign` Call (f64 place magnitude
 `Local5`, exact f64 constant sign `1.0`) binds the fresh non-return f64 local
 `Local4`, and the outer opaque `Neg` trait-method `neg` Call (return-place
 destination) consumes `Local4`, so the return place is bound to the existing
 nested canonical expression node `rexF64NegCall(rexF64CopySign(x, 1.0))`
 (wire tags `0x4C` and `0x4D`, unchanged). Both INV-4 derivations lower the
 nested tree to the v1.26 negation over the v1.64 copysign
 (`rustF64NegExpr` / `f64NegExpr` over `rustF64CopySignExpr` /
 `f64CopySignExpr`). The sidecar states `!is_finite(x) || result ==
 neg(copysign(x, 1.0))` (one hundred and eleven specs at that slice; one
 hundred and eleven of the then one hundred and twelve measured functions, only
 the fail-closed control `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns
 the input token unchanged, so a non-finite input passes through and the
 sidecar states the `!is_finite(x) || result == neg(copysign(x, 1.0))`
 obligation (the unguarded form is refused by the real Lean kernel on a
 non-finite pass-through). The nested shape is admitted only where an outer
 collapsed Call consumes a fresh non-return f64 place bound by an inner
 collapsed `abs` / `copysign` / `max` / `min` / `clamp` Call; a re-assigned or
 non-f64 destination and every other `Call` shape inside a collapsed tree stay
 fail-closed.

 In v1.79 the nested min-then-abs shape is admitted without any source change:
 the new measured subject `min_place_then_abs_f(x: f64) -> f64` (body `if
 x.is_finite() { x.min(x).abs() } else { x }`) is added to the fixture, the
 max counterpart `max_place_then_abs_f` (v1.73) with the min operator. The
 opaque binary `min` Call (both operands the f64 place `x`) binds the fresh
 non-return f64 local `Local4`, and the outer opaque `abs` Call (return-place
 destination) consumes `Local4`, so the return place is bound to the existing
 nested canonical expression node `rexF64Abs(rexF64Min(x, x))` (wire tags
 `0x48` and `0x4F`, unchanged). Both INV-4 derivations lower the nested tree to
 the v1.27 minimum under the v1.19 absolute value (`rustF64MinExpr` /
 `f64MinExpr` under `rustF64AbsExpr` / `f64AbsExpr`). The sidecar states
 `!is_finite(x) || result == abs(min(x, x))` (one hundred and twelve specs at
 that slice; one hundred and twelve of the then one hundred and thirteen measured
 functions, only the fail-closed control `f64_to_u32_param_f` still had no
 spec). Honest limit:
 the else branch returns the input token unchanged, so a non-finite input
 passes through and the sidecar states the `!is_finite(x) || result ==
 abs(min(x, x))` obligation (the unguarded form is refused by the real Lean
 kernel on a non-finite pass-through; the equivalent guarded form
 `!is_finite(x) || result == abs(x)` is accepted). The nested shape is admitted
 only where an outer collapsed Call consumes a fresh non-return f64 place bound
 by an inner collapsed `abs` / `copysign` / `max` / `min` / `clamp` Call; a
 re-assigned or non-f64 destination and every other `Call` shape inside a
 collapsed tree stay fail-closed.

 In v1.80 the nested clamp-then-abs shape is admitted without any source change:
 the new measured subject `clamp_place_then_abs_f(x: f64) -> f64` (body `if
 x.is_finite() { x.clamp(x, x).abs() } else { x }`) is added to the fixture. The
 opaque three-place `clamp` Call (all three operands the f64 place `x`) binds
 the fresh non-return f64 local `Local4`, and the outer opaque `abs` Call
 (return-place destination) consumes `Local4`, so the return place is bound to
 the existing nested canonical expression node `rexF64Abs(rexF64Clamp(x, x,
 x))` (wire tags `0x48` and `0x50`, unchanged). Both INV-4 derivations lower
 the nested tree to the v1.30 three-place clamp under the v1.19 absolute value
 (`rustF64ClampExpr` / `f64ClampExpr` under `rustF64AbsExpr` / `f64AbsExpr`).
 The sidecar states `!is_finite(x) || result == abs(clamp(x, x, x))` (one
 hundred and thirteen specs at that slice; one hundred and thirteen of the then
 one hundred and fourteen measured functions, only the fail-closed control
 `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns the input token
 unchanged, so a non-finite input passes through and the sidecar states the
 `!is_finite(x) || result == abs(clamp(x, x, x))` obligation (the unguarded form
 is refused by the real Lean kernel on a non-finite pass-through; the
 equivalent guarded forms `!is_finite(x) || result == abs(x)` and
 `!is_finite(x) || result == abs(min(x, x))` are accepted). The nested shape is
 admitted only where an outer collapsed Call consumes a fresh non-return f64
 place bound by an inner collapsed `abs` / `copysign` / `max` / `min` / `clamp`
 Call; a re-assigned or non-f64 destination and every other `Call` shape inside
 a collapsed tree stay fail-closed.

 In v1.81 the nested abs-then-copysign shape is admitted without any source
 change: the new measured subject `abs_then_copysign_const_f(x: f64) -> f64`
 (body `if x.is_finite() { x.abs().copysign(1.0) } else { x }`) is added to the
 fixture. The opaque unary `abs` Call binds the fresh non-return f64 local
 `Local4`, and the outer opaque `copysign` Call (f64 place magnitude `Local4`,
 exact f64 constant sign `1.0`) binds the return place, so the return place is
 bound to the existing nested canonical expression node
 `rexF64CopySign(rexF64Abs(x), 1.0)` (wire tags `0x4D` and `0x48`, unchanged).
 Both INV-4 derivations lower the nested tree to the v1.19 absolute value under
 the v1.64 copysign (`rustF64AbsExpr` / `f64AbsExpr` under
 `rustF64CopySignExpr` / `f64CopySignExpr`). The sidecar states `!is_finite(x)
 || result == copysign(abs(x), 1.0)` (one hundred and fourteen specs at that
 slice; one hundred and fourteen of the then one hundred and fifteen measured
 functions, only the fail-closed control `f64_to_u32_param_f` still had no
 spec). Honest limit:
 the else branch returns the input token unchanged, so a non-finite input
 passes through and the sidecar states the `!is_finite(x) || result ==
 copysign(abs(x), 1.0)` obligation (the unguarded form is refused by the real
 Lean kernel on a non-finite pass-through; the equivalent guarded forms
 `!is_finite(x) || result == copysign(x, 1.0)` and `!is_finite(x) || result ==
 abs(x)` are accepted). The nested shape is admitted only where an outer
 collapsed Call consumes a fresh non-return f64 place bound by an inner
 collapsed `abs` / `copysign` / `max` / `min` / `clamp` Call; a re-assigned or
 non-f64 destination and every other `Call` shape inside a collapsed tree stay
 fail-closed.

 In v1.82 the collapsed named-constant PI max shape is admitted without any
 source change: the new measured subjects `pi_max_f(x: f64) -> f64` (body `if
 x.is_finite() { core::f64::consts::PI.max(x) } else { x }`) and
 `max_pi_f(x: f64) -> f64` (body `if x.is_finite() { x.max(core::f64::consts::PI)
 } else { x }`) are added to the fixture. The opaque `core::f64::consts::PI`
 Global constant is a `Copy` of a Global named f64 constant whose bit pattern
 is resolved by the v1.24 named-constant decoder, and the opaque binary `max`
 Call binds the return place to the existing canonical expression node
 `rexF64Max(3.141592653589793, x)` / `rexF64Max(x, 3.141592653589793)` (wire
 tag `0x4E`, unchanged). Both INV-4 derivations lower the tree to the v1.27
 maximum (`rustF64MaxExpr` / `f64MaxExpr`). The sidecar states `!is_finite(x)
 || result == max(3.141592653589793, x)` and `!is_finite(x) || result ==
 max(x, 3.141592653589793)` (one hundred and sixteen specs; one hundred and
 sixteen of the one hundred and seventeen measured functions, only the
 fail-closed control `f64_to_u32_param_f` still has no spec). Honest limit:
 the else branch returns the input token unchanged, so a non-finite input
 passes through and the sidecar states the guarded obligation (the unguarded
 form is refused by the real Lean kernel on a non-finite pass-through). The
 tests pinning this slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.83 the nested copysign-const-then-abs shape is admitted without any
 source change: the new measured subject `copysign_const_then_abs_f(x: f64) ->
 f64` (body `if x.is_finite() { x.copysign(1.0).abs() } else { x }`) is added
 to the fixture. The opaque binary `copysign` Call (f64 place magnitude
 `Local5`, exact f64 constant sign `1.0`) binds the fresh non-return f64 local
 `Local4`, and the outer opaque `abs` Call (return-place destination) consumes
 `Local4`, so the return place is bound to the existing nested canonical
 expression node `rexF64Abs(rexF64CopySign(x, 1.0))` (wire tags `0x48` and
 `0x4D`, unchanged). Both INV-4 derivations lower the nested tree to the v1.64
 copysign under the v1.19 absolute value (`rustF64CopySignExpr` /
 `f64CopySignExpr` under `rustF64AbsExpr` / `f64AbsExpr`). The sidecar states
 `!is_finite(x) || result == abs(copysign(x, 1.0))` (one hundred and seventeen
 specs at that slice; one hundred and seventeen of the then one hundred and eighteen
 measured functions, only the fail-closed control `f64_to_u32_param_f` still
 had no spec). Honest limit: the else branch returns the input token unchanged, so a
 non-finite input passes through and the sidecar states the `!is_finite(x) ||
 result == abs(copysign(x, 1.0))` obligation (the unguarded form is refused by
 the real Lean kernel on a non-finite pass-through; the equivalent guarded
 forms `!is_finite(x) || result == abs(x)` and `!is_finite(x) || result ==
 copysign(x, 1.0)` are accepted). The nested shape is admitted only where an
 outer collapsed Call consumes a fresh non-return f64 place bound by an inner
 collapsed `abs` / `copysign` / `max` / `min` / `clamp` Call; a re-assigned or
 non-f64 destination and every other `Call` shape inside a collapsed tree stay
 fail-closed.

 In v1.84 the nested neg-then-abs shape is admitted without any source change:
 the new measured subject `neg_then_abs_f(x: f64) -> f64` (body `if
 x.is_finite() { x.neg().abs() } else { x }`) is added to the fixture. The
 opaque `Neg` trait-method `neg` Call binds a fresh non-return f64 local, and
 the outer opaque `abs` Call (return-place destination) consumes that local, so
 the return place is bound to the existing nested canonical expression node
 `rexF64Abs(rexF64NegCall(x))` (wire tags `0x48` and `0x4C`, unchanged). Both
 INV-4 derivations lower the nested tree to the v1.63 neg call under the v1.19
 absolute value (`rustF64NegCallExpr` / `f64NegCallExpr` under
 `rustF64AbsExpr` / `f64AbsExpr`). The sidecar states `!is_finite(x) || result
 == abs(neg(x))` (one hundred and eighteen specs at that slice; one hundred
 and eighteen of the then one hundred and nineteen measured functions, only
 the fail-closed control `f64_to_u32_param_f` still had no spec). Honest
 limit: the else branch
 returns the input token unchanged, so a non-finite input passes through and
 the sidecar states the `!is_finite(x) || result == abs(neg(x))` obligation
 (the unguarded form is refused by the real Lean kernel when the input is a
 non-finite pass-through, while the equivalent guarded form
 `!is_finite(x) || result == abs(x)` is accepted). The tests pinning this
 slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.85 the collapsed three-step neg-abs-neg chain is admitted without any
 source change: the new measured subject `neg_then_abs_then_neg_f(x: f64) ->
 f64` (body `if x.is_finite() { x.neg().abs().neg() } else { x }`) is added to
 the fixture. Three opaque `neg` / `abs` / `neg` Calls bind fresh non-return
 f64 locals and the return place in sequence, so the return place is bound to
 the existing nested canonical expression node
 `rexF64NegCall(rexF64Abs(rexF64NegCall(x)))` (wire tags `0x4C`, `0x48`,
 `0x4C`, unchanged). Both INV-4 derivations lower the nested tree to the v1.63
 neg call over the v1.19 absolute value over the v1.63 neg call
 (`rustF64NegCallExpr` / `f64NegCallExpr` over `rustF64AbsExpr` /
 `f64AbsExpr` over `rustF64NegCallExpr` / `f64NegCallExpr`). The sidecar states
 `!is_finite(x) || result == neg(abs(neg(x)))` (one hundred and nineteen specs
 at that slice; one hundred and nineteen of the then one hundred and twenty
 measured functions, only the fail-closed control `f64_to_u32_param_f` still
 had no spec). Honest limit:
 the else branch returns the input token unchanged, so a non-finite input
 passes through and the sidecar states the `!is_finite(x) || result ==
 neg(abs(neg(x)))` obligation (the unguarded form is refused by the real Lean
 kernel on a non-finite pass-through; the guarded form is accepted). The
 three-step chain shape is admitted only where each inner collapsed Call binds
 a fresh non-return f64 place consumed by the next admitted Call, and every
 other Call shape stays fail-closed. The tests pinning this slice live in the
 file `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.86 the collapsed three-step abs-neg-abs chain is admitted without any
 source change: the new measured subject `abs_then_neg_then_abs_f(x: f64) ->
 f64` (body `if x.is_finite() { x.abs().neg().abs() } else { x }`) is added to
 the fixture. Three opaque `abs` / `neg` / `abs` Calls bind fresh non-return
 f64 locals and the return place in sequence, so the return place is bound to
 the existing nested canonical expression node
 `rexF64Abs(rexF64NegCall(rexF64Abs(x)))` (wire tags `0x48`, `0x4C`, `0x48`,
 unchanged). Both INV-4 derivations lower the nested tree to the v1.19
 absolute value over the v1.63 neg call over the v1.19 absolute value
 (`rustF64AbsExpr` / `f64AbsExpr` over `rustF64NegCallExpr` / `f64NegCallExpr`
 over `rustF64AbsExpr` / `f64AbsExpr`). The sidecar states `!is_finite(x) ||
 result == abs(neg(abs(x)))` (one hundred and twenty specs at that slice; one
 hundred and twenty of the then one hundred and twenty-one measured functions,
 only the fail-closed control `f64_to_u32_param_f` still had no spec). Honest
 limit: the
 else branch returns the input token unchanged, so a non-finite input passes
 through and the sidecar states the `!is_finite(x) || result ==
 abs(neg(abs(x)))` obligation (the unguarded form is refused by the real Lean
 kernel on a non-finite pass-through; the guarded forms `!is_finite(x) ||
 result == abs(x)` and `!is_finite(x) || result == abs(neg(x))` are accepted).
 The three-step chain shape is admitted only where each inner collapsed Call
 binds a fresh non-return f64 place consumed by the next admitted Call, and
 every other Call shape stays fail-closed. The tests pinning this slice live in
 the file `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.87 the collapsed four-step neg-abs-neg-abs chain is admitted without any
 source change: the new measured subject
 `neg_then_abs_then_neg_then_abs_f(x: f64) -> f64` (body `if x.is_finite() {
 x.neg().abs().neg().abs() } else { x }`) is added to the fixture. Four opaque
 `neg` / `abs` / `neg` / `abs` Calls bind fresh non-return f64 locals and the
 return place in sequence, so the return place is bound to the existing nested
 canonical expression node `rexF64Abs(rexF64NegCall(rexF64Abs(rexF64NegCall(x))))`
 (wire tags `0x48`, `0x4C`, `0x48`, `0x4C`, unchanged). Both INV-4 derivations
 lower the nested tree to the v1.19 absolute value over the v1.63 neg call
 over the v1.19 absolute value over the v1.63 neg call (`rustF64AbsExpr` /
 `f64AbsExpr` over `rustF64NegCallExpr` / `f64NegCallExpr` over
 `rustF64AbsExpr` / `f64AbsExpr` over `rustF64NegCallExpr` / `f64NegCallExpr`).
 The sidecar states `!is_finite(x) || result == abs(neg(abs(neg(x))))` (one
 hundred and twenty-one specs at that slice; one hundred and twenty-one of the
 then one hundred and twenty-two measured functions, only the fail-closed
 control `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns
 the input token unchanged, so a non-finite input passes through and the
 sidecar states the `!is_finite(x) || result == abs(neg(abs(neg(x))))`
 obligation (the unguarded form is refused by the real Lean kernel on a
 non-finite pass-through; the guarded forms `!is_finite(x) || result ==
 abs(neg(abs(x)))`, `!is_finite(x) || result == abs(neg(x))` and
 `!is_finite(x) || result == abs(x)` are accepted). The four-step chain shape
 is admitted only where each inner collapsed Call binds a fresh non-return f64
 place consumed by the next admitted Call, and every other Call shape stays
 fail-closed. The tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.88 the collapsed three-step abs-abs-neg chain is admitted without any
 source change: the new measured subject `abs_then_abs_then_neg_f(x: f64) ->
 f64` (body `if x.is_finite() { x.abs().abs().neg() } else { x }`) is added to
 the fixture. Three opaque `abs` / `abs` / `neg` Calls bind fresh non-return
 f64 locals and the return place in sequence, so the return place is bound to
 the existing nested canonical expression node
 `rexF64NegCall(rexF64Abs(rexF64Abs(x)))` (wire tags `0x4C`, `0x48`, `0x48`,
 unchanged). Both INV-4 derivations lower the nested tree to the v1.63 neg call
 over the v1.19 absolute value over the v1.19 absolute value
 (`rustF64NegCallExpr` / `f64NegCallExpr` over `rustF64AbsExpr` / `f64AbsExpr`
 over `rustF64AbsExpr` / `f64AbsExpr`). The sidecar states `!is_finite(x) ||
 result == neg(abs(abs(x)))` (one hundred and twenty-two specs at that slice;
 one hundred and twenty-two of the then one hundred and twenty-three measured
 functions, only the fail-closed control `f64_to_u32_param_f` still had no
 spec). Honest limit: the
 else branch returns the input token unchanged, so a non-finite input passes
 through and the sidecar states the `!is_finite(x) || result ==
 neg(abs(abs(x)))` obligation (the unguarded form is refused by the real Lean
 kernel on a non-finite pass-through; the equivalent guarded form `!is_finite(x)
 || result == neg(abs(x))` is accepted). The three-step chain shape is admitted
 only where each inner collapsed Call binds a fresh non-return f64 place
 consumed by the next admitted Call, and every other Call shape stays
 fail-closed. The tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.89 the collapsed three-step neg-neg-abs chain is admitted without any
 source change: the new measured subject `neg_then_neg_then_abs_f(x: f64) ->
 f64` (body `if x.is_finite() { x.neg().neg().abs() } else { x }`) is added to
 the fixture. Three opaque `neg` / `neg` / `abs` Calls bind fresh non-return
 f64 locals and the return place in sequence, so the return place is bound to
 the existing nested canonical expression node
 `rexF64Abs(rexF64NegCall(rexF64NegCall(x)))` (wire tags `0x48`, `0x4C`, `0x4C`,
 unchanged). Both INV-4 derivations lower the nested tree to the v1.19 absolute
 value over the v1.63 neg call over the v1.63 neg call (`rustF64AbsExpr` /
 `f64AbsExpr` over `rustF64NegCallExpr` / `f64NegCallExpr` over
 `rustF64NegCallExpr` / `f64NegCallExpr`). The sidecar states `!is_finite(x) ||
 result == abs(neg(neg(x)))` (one hundred and twenty-three specs at that slice;
 one hundred and twenty-three of the then one hundred and twenty-four measured
 functions, only the fail-closed control `f64_to_u32_param_f` still had no
 spec). Honest limit:
 the else branch returns the input token unchanged, so a non-finite input
 passes through and the sidecar states the `!is_finite(x) || result ==
 abs(neg(neg(x)))` obligation (the unguarded form is refused by the real Lean
 kernel on a non-finite pass-through; the equivalent guarded forms `!is_finite(x)
 || result == abs(neg(x))` and `!is_finite(x) || result == abs(x)` are
 accepted). The three-step chain shape is admitted only where each inner
 collapsed Call binds a fresh non-return f64 place consumed by the next
 admitted Call, and every other Call shape stays fail-closed. The tests pinning
 this slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.90 the collapsed three-step neg-neg-neg chain is admitted without any
 source change: the new measured subject `neg_then_neg_then_neg_f(x: f64) ->
 f64` (body `if x.is_finite() { x.neg().neg().neg() } else { x }`) is added to
 the fixture. Three opaque `neg` / `neg` / `neg` Calls bind fresh non-return
 f64 locals and the return place in sequence, so the return place is bound to
 the existing nested canonical expression node
 `rexF64NegCall(rexF64NegCall(rexF64NegCall(x)))` (wire tags `0x4C`, `0x4C`,
 `0x4C`, unchanged). Both INV-4 derivations lower the nested tree to the v1.63
 neg call over the v1.63 neg call over the v1.63 neg call
 (`rustF64NegCallExpr` / `f64NegCallExpr` over `rustF64NegCallExpr` /
 `f64NegCallExpr` over `rustF64NegCallExpr` / `f64NegCallExpr`). The sidecar
 states `!is_finite(x) || result == neg(neg(neg(x)))` (one hundred and
 twenty-four specs at that slice; one hundred and twenty-four of the then one
 hundred and twenty-five measured functions, only the fail-closed control
 `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns
 the input token unchanged, so a non-finite input passes through and the
 sidecar states the `!is_finite(x) || result == neg(neg(neg(x)))` obligation
 (the unguarded form is refused by the real Lean kernel on a non-finite
 pass-through; the equivalent guarded form `!is_finite(x) || result ==
 neg(x)` is accepted). The three-step chain shape is admitted only where each
 inner collapsed Call binds a fresh non-return f64 place consumed by the next
 admitted Call, and every other Call shape stays fail-closed. The tests pinning
 this slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.91 the collapsed three-step abs-neg-neg chain is admitted without any
 source change: the new measured subject `abs_then_neg_then_neg_f(x: f64) ->
 f64` (body `if x.is_finite() { x.abs().neg().neg() } else { x }`) is added to
 the fixture. Three opaque `abs` / `neg` / `neg` Calls bind fresh non-return
 f64 locals and the return place in sequence, so the return place is bound to
 the existing nested canonical expression node
 `rexF64NegCall(rexF64NegCall(rexF64Abs(x)))` (wire tags `0x4C`, `0x4C`, `0x48`,
 unchanged). Both INV-4 derivations lower the nested tree to the v1.63 neg call
 over the v1.63 neg call over the v1.19 absolute value (`rustF64NegCallExpr` /
 `f64NegCallExpr` over `rustF64NegCallExpr` / `f64NegCallExpr` over
 `rustF64AbsExpr` / `f64AbsExpr`). The sidecar states `!is_finite(x) || result ==
 abs(neg(neg(x)))` (one hundred and twenty-five specs at that slice; one
 hundred and twenty-five of the then one hundred and twenty-six measured
 functions, only the fail-closed control `f64_to_u32_param_f` still had no
 spec). Honest limit: the
 else branch returns the input token unchanged, so a non-finite input passes
 through and the sidecar states the `!is_finite(x) || result == abs(neg(neg(x)))`
 obligation (the unguarded form is refused by the real Lean kernel on a
 non-finite pass-through; the equivalent guarded forms `!is_finite(x) || result
 == abs(neg(x))` and `!is_finite(x) || result == abs(x)` are accepted). The
 three-step chain shape is admitted only where each inner collapsed Call binds a
 fresh non-return f64 place consumed by the next admitted Call, and every other
 Call shape stays fail-closed. The tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.92 the collapsed three-step neg-abs-abs chain is admitted without any
 source change: the new measured subject `neg_then_abs_then_abs_f(x: f64) ->
 f64` (body `if x.is_finite() { x.neg().abs().abs() } else { x }`) is added to
 the fixture. Three opaque `neg` / `abs` / `abs` Calls bind fresh non-return
 f64 locals and the return place in sequence, so the return place is bound to
 the existing nested canonical expression node
 `rexF64Abs(rexF64Abs(rexF64NegCall(x)))` (wire tags `0x48`, `0x48`, `0x4C`,
 unchanged). Both INV-4 derivations lower the nested tree to the v1.19 absolute
 value over the v1.19 absolute value over the v1.63 neg call (`rustF64AbsExpr` /
 `f64AbsExpr` over `rustF64AbsExpr` / `f64AbsExpr` over `rustF64NegCallExpr` /
 `f64NegCallExpr`). The sidecar states `!is_finite(x) || result ==
 abs(abs(neg(x)))` (one hundred and twenty-six specs at that slice; one
 hundred and twenty-six of the then one hundred and twenty-seven measured
 functions, only the fail-closed control `f64_to_u32_param_f` still had no
 spec). Honest limit: the
 else branch returns the input token unchanged, so a non-finite input passes
 through and the sidecar states the `!is_finite(x) || result ==
 abs(abs(neg(x)))` obligation (the unguarded form is refused by the real Lean
 kernel on a non-finite pass-through; the equivalent guarded forms `!is_finite(x)
 || result == abs(x)`, `!is_finite(x) || result == abs(neg(x))` and
 `!is_finite(x) || result == abs(abs(x))` are accepted). The three-step chain
 shape is admitted only where each inner collapsed Call binds a fresh non-return
 f64 place consumed by the next admitted Call, and every other Call shape stays
 fail-closed. The tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.93 the collapsed four-step abs-neg-abs-neg chain is admitted without any
 source change: the new measured subject `abs_then_neg_then_abs_then_neg_f(x:
 f64) -> f64` (body `if x.is_finite() { x.abs().neg().abs().neg() } else { x
 }`) is added to the fixture. Four opaque `abs` / `neg` / `abs` / `neg` Calls
 bind fresh non-return f64 locals and the return place in sequence, so the
 return place is bound to the existing nested canonical expression node
 `rexF64NegCall(rexF64Abs(rexF64NegCall(rexF64Abs(x))))` (wire tags `0x4C`,
 `0x48`, `0x4C`, `0x48`, unchanged). Both INV-4 derivations lower the nested
 tree to the v1.63 neg call over the v1.19 absolute value over the v1.63 neg
 call over the v1.19 absolute value (`rustF64NegCallExpr` / `f64NegCallExpr`
 over `rustF64AbsExpr` / `f64AbsExpr` over `rustF64NegCallExpr` /
 `f64NegCallExpr` over `rustF64AbsExpr` / `f64AbsExpr`). The sidecar states
 `!is_finite(x) || result == neg(abs(neg(abs(x))))` (one hundred and
 twenty-seven specs at that slice; one hundred and twenty-seven of the then
 one hundred and twenty-eight measured functions, only the fail-closed control
 `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns
 the input token unchanged, so a non-finite input passes through and the
 sidecar states the `!is_finite(x) || result == neg(abs(neg(abs(x))))`
 obligation (the unguarded form is refused by the real Lean kernel on a
 non-finite pass-through; the equivalent guarded form `!is_finite(x) || result
 == neg(abs(x))` is accepted). The four-step chain shape is admitted only where
 each inner collapsed Call binds a fresh non-return f64 place consumed by the
 next admitted Call, and every other Call shape stays fail-closed. The tests
 pinning this slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.94 the collapsed four-step abs-neg-abs-abs chain is admitted without any
 source change: the new measured subject `abs_then_neg_then_abs_then_abs_f(x:
 f64) -> f64` (body `if x.is_finite() { x.abs().neg().abs().abs() } else { x
 }`) is added to the fixture. Four opaque `abs` / `neg` / `abs` / `abs` Calls
 bind fresh non-return f64 locals and the return place in sequence, so the
 return place is bound to the existing nested canonical expression node
 `rexF64Abs(rexF64Abs(rexF64NegCall(rexF64Abs(x))))` (wire tags `0x48`, `0x48`,
 `0x4C`, `0x48`, unchanged). Both INV-4 derivations lower the nested tree to the
 v1.19 abs call over the v1.19 abs call over the v1.63 neg call over the v1.19
 abs call (`rustF64AbsExpr` / `f64AbsExpr` over `rustF64AbsExpr` / `f64AbsExpr`
 over `rustF64NegCallExpr` / `f64NegCallExpr` over `rustF64AbsExpr` /
 `f64AbsExpr`). The sidecar states `!is_finite(x) || result ==
 abs(abs(neg(abs(x))))` (one hundred and twenty-eight specs at that slice; one
 hundred and twenty-eight of the then one hundred and twenty-nine measured
 functions, only the fail-closed control `f64_to_u32_param_f` still had no
 spec). Honest limit: the
 else branch returns the input token unchanged, so a non-finite input passes
 through and the sidecar states the `!is_finite(x) || result ==
 abs(abs(neg(abs(x))))` obligation (the unguarded form is refused by the real
 Lean kernel on a non-finite pass-through; the equivalent guarded forms
 `!is_finite(x) || result == abs(x)` and `!is_finite(x) || result ==
 abs(neg(abs(x)))` are accepted). The four-step chain shape is admitted only
 where each inner collapsed Call binds a fresh non-return f64 place consumed by
 the next admitted Call, and every other Call shape stays fail-closed. The tests
 pinning this slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.95 the collapsed four-step neg-abs-abs-abs chain is admitted without any
 source change: the new measured subject `neg_then_abs_then_abs_then_abs_f(x:
 f64) -> f64` (body `if x.is_finite() { x.neg().abs().abs().abs() } else { x
 }`) is added to the fixture. Four opaque `neg` / `abs` / `abs` / `abs` Calls
 bind fresh non-return f64 locals and the return place in sequence, so the
 return place is bound to the existing nested canonical expression node
 `rexF64Abs(rexF64Abs(rexF64Abs(rexF64NegCall(x))))` (wire tags `0x48`, `0x48`,
 `0x48`, `0x4C`, unchanged). Both INV-4 derivations lower the nested tree to the
 v1.19 abs call over the v1.19 abs call over the v1.19 abs call over the v1.63
 neg call (`rustF64AbsExpr` / `f64AbsExpr` over `rustF64AbsExpr` / `f64AbsExpr`
 over `rustF64AbsExpr` / `f64AbsExpr` over `rustF64NegCallExpr` /
 `f64NegCallExpr`). The sidecar states `!is_finite(x) || result ==
 abs(abs(abs(neg(x))))` (one hundred and twenty-nine specs at that slice; one
 hundred and twenty-nine of the then one hundred and thirty measured functions,
 only the fail-closed control `f64_to_u32_param_f` still had no spec). Honest
 limit: the
 else branch returns the input token unchanged, so a non-finite input passes
 through and the sidecar states the `!is_finite(x) || result ==
 abs(abs(abs(neg(x))))` obligation (the unguarded form is refused by the real
 Lean kernel on a non-finite pass-through; the equivalent guarded forms
 `!is_finite(x) || result == abs(x)`, `!is_finite(x) || result == abs(neg(x))`
 and `!is_finite(x) || result == abs(abs(x))` are accepted). The four-step chain
 shape is admitted only where each inner collapsed Call binds a fresh non-return
 f64 place consumed by the next admitted Call, and every other Call shape stays
 fail-closed. The tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.96 the collapsed four-step abs-abs-abs-neg chain is admitted without any
 source change: the new measured subject `abs_then_abs_then_abs_then_neg_f(x:
 f64) -> f64` (body `if x.is_finite() { x.abs().abs().abs().neg() } else { x
 }`) is added to the fixture. Four opaque `abs` / `abs` / `abs` / `neg` Calls
 bind fresh non-return f64 locals and the return place in sequence, so the
 return place is bound to the existing nested canonical expression node
 `rexF64NegCall(rexF64Abs(rexF64Abs(rexF64Abs(x))))` (wire tags `0x4C`, `0x48`,
 `0x48`, `0x48`, unchanged). Both INV-4 derivations lower the nested tree to the
 v1.63 neg call over the v1.19 abs call over the v1.19 abs call over the v1.19
 abs call (`rustF64NegCallExpr` / `f64NegCallExpr` over `rustF64AbsExpr` /
 `f64AbsExpr` over `rustF64AbsExpr` / `f64AbsExpr` over `rustF64AbsExpr` /
 `f64AbsExpr`). The sidecar states `!is_finite(x) || result ==
 neg(abs(abs(abs(x))))` (one hundred and thirty specs at that slice; one hundred
 and thirty of the then one hundred and thirty-one measured functions, only the
 fail-closed control `f64_to_u32_param_f` still had no spec). Honest limit: the
 else branch returns the input token unchanged, so a non-finite input passes through and the
 sidecar states the `!is_finite(x) || result == neg(abs(abs(abs(x))))`
 obligation (the unguarded form is refused by the real Lean kernel on a
 non-finite pass-through; the equivalent guarded forms `!is_finite(x) || result
 == neg(abs(x))` and `!is_finite(x) || result == neg(abs(abs(x)))` are
 accepted). The four-step chain shape is admitted only where each inner
 collapsed Call binds a fresh non-return f64 place consumed by the next admitted
 Call, and every other Call shape stays fail-closed. The tests pinning this
 slice live in the file `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.97 the collapsed four-step neg-neg-abs-abs chain is admitted without any
 source change: the new measured subject `neg_then_neg_then_abs_then_abs_f(x:
 f64) -> f64` (body `if x.is_finite() { x.neg().neg().abs().abs() } else { x
 }`) is added to the fixture. Four opaque `neg` / `neg` / `abs` / `abs` Calls
 bind fresh non-return f64 locals and the return place in sequence, so the
 return place is bound to the existing nested canonical expression node
 `rexF64Abs(rexF64Abs(rexF64NegCall(rexF64NegCall(x))))` (wire tags `0x48`,
 `0x48`, `0x4C`, `0x4C`, unchanged). Both INV-4 derivations lower the nested
 tree to the v1.19 abs call over the v1.19 abs call over the v1.63 neg call
 over the v1.63 neg call (`rustF64AbsExpr` / `f64AbsExpr` over `rustF64AbsExpr`
 / `f64AbsExpr` over `rustF64NegCallExpr` / `f64NegCallExpr` over
 `rustF64NegCallExpr` / `f64NegCallExpr`). The sidecar states `!is_finite(x) ||
 result == abs(abs(neg(neg(x))))` (one hundred and thirty-one specs at that
 slice; one hundred and thirty-one of the then one hundred and thirty-two
 measured functions, only the fail-closed control `f64_to_u32_param_f` still
 had no spec). Honest
 limit: the else branch returns the input token unchanged, so a non-finite
 input passes through and the sidecar states the `!is_finite(x) || result ==
 abs(abs(neg(neg(x))))` obligation (the unguarded form is refused by the real
 Lean kernel on a non-finite pass-through; the equivalent guarded forms
 `!is_finite(x) || result == abs(x)`, `!is_finite(x) || result == abs(neg(x))`
 and `!is_finite(x) || result == abs(abs(x))` are accepted). The four-step chain
 shape is admitted only where each inner collapsed Call binds a fresh non-return
 f64 place consumed by the next admitted Call, and every other Call shape stays
 fail-closed. The tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.98 the collapsed four-step neg-neg-neg-abs chain is admitted without any
 source change: the new measured subject `neg_then_neg_then_neg_then_abs_f(x:
 f64) -> f64` (body `if x.is_finite() { x.neg().neg().neg().abs() } else { x
 }`) is added to the fixture. Three opaque `neg` Calls and one opaque `abs` Call
 bind fresh non-return f64 locals and the return place in sequence, so the
 return place is bound to the existing nested canonical expression node
 `rexF64Abs(rexF64NegCall(rexF64NegCall(rexF64NegCall(x))))` (wire tags `0x48`,
 `0x4C`, `0x4C`, `0x4C`, unchanged). Both INV-4 derivations lower the nested
 tree to the v1.19 abs call over three v1.63 neg calls
 (`rustF64AbsExpr` / `f64AbsExpr` over `rustF64NegCallExpr` / `f64NegCallExpr`
 over `rustF64NegCallExpr` / `f64NegCallExpr` over `rustF64NegCallExpr` /
 `f64NegCallExpr`). The sidecar states `!is_finite(x) || result ==
 abs(neg(neg(neg(x))))` (one hundred and thirty-two specs at that slice; one
 hundred and thirty-two of the then one hundred and thirty-three measured
 functions, only the fail-closed control `f64_to_u32_param_f` still had no
 spec). Honest limit: the
 else branch returns the input token unchanged, so a non-finite input passes
 through and the sidecar states the `!is_finite(x) || result ==
 abs(neg(neg(neg(x))))` obligation (the unguarded form is refused by the real
 Lean kernel on a non-finite pass-through; the equivalent guarded forms
 `!is_finite(x) || result == abs(x)`, `!is_finite(x) || result == abs(neg(x))`
 and `!is_finite(x) || result == abs(abs(x))` are accepted). The four-step chain
 shape is admitted only where each inner collapsed Call binds a fresh non-return
 f64 place consumed by the next admitted Call, and every other Call shape stays
 fail-closed. The tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.

 In v1.99 the collapsed four-step neg-abs-neg-neg chain is admitted without any
 source change: the new measured subject `neg_then_abs_then_neg_then_neg_f(x:
 f64) -> f64` (body `if x.is_finite() { x.neg().abs().neg().neg() } else { x
 }`) is added to the fixture. Two opaque `neg` Calls, one opaque `abs` Call and
 one opaque `neg` Call bind fresh non-return f64 locals and the return place in
 sequence, so the return place is bound to the existing nested canonical
 expression node `rexF64NegCall(rexF64NegCall(rexF64Abs(rexF64NegCall(x))))`
 (wire tags `0x4C`, `0x4C`, `0x48`, `0x4C`, unchanged). Both INV-4 derivations
 lower the nested tree to two v1.63 neg calls over the v1.19 abs call over the
 v1.63 neg call (`rustF64NegCallExpr` / `f64NegCallExpr` over
 `rustF64NegCallExpr` / `f64NegCallExpr` over `rustF64AbsExpr` / `f64AbsExpr`
 over `rustF64NegCallExpr` / `f64NegCallExpr`). The sidecar states
 `!is_finite(x) || result == neg(neg(abs(neg(x))))` (one hundred and thirty-three
 specs at that slice; one hundred and thirty-three of the then one hundred and
 thirty-four measured functions, only the fail-closed control
 `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns the input token unchanged, so a
 non-finite input passes through and the sidecar states the `!is_finite(x) ||
 result == neg(neg(abs(neg(x))))` obligation (the unguarded form is refused by
 the real Lean kernel on a non-finite pass-through; the equivalent guarded forms
 `!is_finite(x) || result == abs(x)`, `!is_finite(x) || result == abs(neg(x))`
 and `!is_finite(x) || result == abs(abs(x))` are accepted). The four-step chain
 shape is admitted only where each inner collapsed Call binds a fresh non-return
 f64 place consumed by the next admitted Call, and every other Call shape stays
 fail-closed. The tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.

 In v2.00 the collapsed four-step abs-abs-neg-abs chain is admitted without any
 source change: the new measured subject `abs_then_abs_then_neg_then_abs_f(x:
 f64) -> f64` (body `if x.is_finite() { x.abs().abs().neg().abs() } else { x
 }`) is added to the fixture. Two opaque `abs` Calls, one opaque `neg` Call and
 one opaque `abs` Call bind fresh non-return f64 locals and the return place in
 sequence, so the return place is bound to the existing nested canonical
 expression node `rexF64Abs(rexF64NegCall(rexF64Abs(rexF64Abs(x))))`
 (wire tags `0x48`, `0x4C`, `0x48`, `0x48`, unchanged). Both INV-4 derivations
 lower the nested tree to the v1.19 abs call over the v1.63 neg call over the
 v1.19 abs call over the v1.19 abs call (`rustF64AbsExpr` / `f64AbsExpr` over
 `rustF64NegCallExpr` / `f64NegCallExpr` over `rustF64AbsExpr` / `f64AbsExpr`
 over `rustF64AbsExpr` / `f64AbsExpr`). The sidecar states
 `!is_finite(x) || result == abs(neg(abs(abs(x))))` (one hundred and thirty-four
 specs at that slice; one hundred and thirty-four of the then one hundred and
 thirty-five measured functions, only the fail-closed control
 `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns the input token unchanged, so a
 non-finite input passes through and the sidecar states the `!is_finite(x) ||
 result == abs(neg(abs(abs(x))))` obligation (the unguarded form is refused by
 the real Lean kernel on a non-finite pass-through; the equivalent guarded forms
 `!is_finite(x) || result == abs(x)`, `!is_finite(x) || result == abs(neg(x))`
 and `!is_finite(x) || result == abs(abs(x))` are accepted). The four-step chain
 shape is admitted only where each inner collapsed Call binds a fresh non-return
 f64 place consumed by the next admitted Call, and every other Call shape stays
 fail-closed. The tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.

 In v2.01 the collapsed four-step abs-neg-neg-abs chain is admitted without any
 source change: the new measured subject `abs_then_neg_then_neg_then_abs_f(x:
 f64) -> f64` (body `if x.is_finite() { x.abs().neg().neg().abs() } else { x
 }`) is added to the fixture. Two opaque `abs` Calls and two opaque `neg` Calls
 bind fresh non-return f64 locals and the return place in sequence, so the
 return place is bound to the existing nested canonical
 expression node `rexF64Abs(rexF64NegCall(rexF64NegCall(rexF64Abs(x))))`
 (wire tags `0x48`, `0x4C`, `0x4C`, `0x48`, unchanged). Both INV-4 derivations
 lower the nested tree to the v1.19 abs call over the v1.63 neg call over the
 v1.63 neg call over the v1.19 abs call (`rustF64AbsExpr` / `f64AbsExpr` over
 `rustF64NegCallExpr` / `f64NegCallExpr` over `rustF64NegCallExpr` /
 `f64NegCallExpr` over `rustF64AbsExpr` / `f64AbsExpr`). The sidecar states
 `!is_finite(x) || result == abs(neg(neg(abs(x))))` (one hundred and thirty-five
 specs at that slice; one hundred and thirty-five of the then one hundred and
 thirty-six measured functions, only the fail-closed control
 `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns the input token unchanged, so a
 non-finite input passes through and the sidecar states the `!is_finite(x) ||
 result == abs(neg(neg(abs(x))))` obligation (the unguarded form is refused by
 the real Lean kernel on a non-finite pass-through; the equivalent guarded forms
 `!is_finite(x) || result == abs(x)`, `!is_finite(x) || result == abs(neg(x))`
 and `!is_finite(x) || result == abs(abs(x))` are accepted). The four-step chain
 shape is admitted only where each inner collapsed Call binds a fresh non-return
 f64 place consumed by the next admitted Call, and every other Call shape stays
 fail-closed. The tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.

 In v2.02 the collapsed four-step abs-abs-abs-abs chain is admitted without any
 source change: the new measured subject `abs_then_abs_then_abs_then_abs_f(x:
 f64) -> f64` (body `if x.is_finite() { x.abs().abs().abs().abs() } else { x
 }`) is added to the fixture. Four opaque `abs` Calls bind fresh non-return f64
 locals and the return place in sequence, so the return place is bound to the
 existing nested canonical expression node `rexF64Abs(rexF64Abs(rexF64Abs(rexF64Abs(x))))`
 (wire tags `0x48`, `0x48`, `0x48`, `0x48`, unchanged). Both INV-4 derivations
 lower the nested tree to four v1.19 abs calls (`rustF64AbsExpr` / `f64AbsExpr`
 over `rustF64AbsExpr` / `f64AbsExpr` over `rustF64AbsExpr` / `f64AbsExpr` over
 `rustF64AbsExpr` / `f64AbsExpr`). The sidecar states
 `!is_finite(x) || result == abs(abs(abs(abs(x))))` (one hundred and thirty-six
 specs at that slice; one hundred and thirty-six of the then one hundred and
 thirty-seven measured functions, only the fail-closed control
 `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns the input token unchanged, so a
 non-finite input passes through and the sidecar states the `!is_finite(x) ||
 result == abs(abs(abs(abs(x))))` obligation (the unguarded form is refused by
 the real Lean kernel on a non-finite pass-through; the equivalent guarded forms
 `!is_finite(x) || result == abs(x)`, `!is_finite(x) || result == abs(neg(x))`
 and `!is_finite(x) || result == abs(abs(x))` are accepted). The four-step chain
 shape is admitted only where each inner collapsed Call binds a fresh non-return
 f64 place consumed by the next admitted Call, and every other Call shape stays
 fail-closed. The tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.

 In v2.03 the collapsed four-step abs-abs-neg-neg chain is admitted without any
 source change: the new measured subject `abs_then_abs_then_neg_then_neg_f(x:
 f64) -> f64` (body `if x.is_finite() { x.abs().abs().neg().neg() } else { x
 }`) is added to the fixture. Two opaque `abs` Calls and two opaque `neg` Calls
 bind fresh non-return f64 locals and the return place in sequence, so the
 return place is bound to the existing nested canonical expression node
 `rexF64NegCall(rexF64NegCall(rexF64Abs(rexF64Abs(x))))`
 (wire tags `0x4C`, `0x4C`, `0x48`, `0x48`, unchanged). Both INV-4 derivations
 lower the nested tree to the v1.63 neg call over the v1.63 neg call over the
 v1.19 abs call over the v1.19 abs call (`rustF64NegCallExpr` / `f64NegCallExpr`
 over `rustF64NegCallExpr` / `f64NegCallExpr` over `rustF64AbsExpr` /
 `f64AbsExpr` over `rustF64AbsExpr` / `f64AbsExpr`). The sidecar states
 `!is_finite(x) || result == neg(neg(abs(abs(x))))` (one hundred and thirty-seven
 specs at that slice; one hundred and thirty-seven of the then one hundred and
 thirty-eight measured functions, only the fail-closed control
 `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns the input token unchanged, so a
 non-finite input passes through and the sidecar states the `!is_finite(x) ||
 result == neg(neg(abs(abs(x))))` obligation (the unguarded form is refused by
 the real Lean kernel on a non-finite pass-through; the equivalent guarded forms
 `!is_finite(x) || result == abs(x)`, `!is_finite(x) || result == abs(neg(x))`
 and `!is_finite(x) || result == abs(abs(x))` are accepted). The four-step chain
 shape is admitted only where each inner collapsed Call binds a fresh non-return
 f64 place consumed by the next admitted Call, and every other Call shape stays
 fail-closed. The tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.

 In v2.04 the collapsed four-step neg-neg-abs-neg chain is admitted without any
 source change: the new measured subject `neg_then_neg_then_abs_then_neg_f(x:
 f64) -> f64` (body `if x.is_finite() { x.neg().neg().abs().neg() } else { x
 }`) is added to the fixture. Two opaque `neg` Calls, one opaque `abs` Call and
 one opaque `neg` Call bind fresh non-return f64 locals and the return place in
 sequence, so the return place is bound to the existing nested canonical
 expression node `rexF64NegCall(rexF64Abs(rexF64NegCall(rexF64NegCall(x))))`
 (wire tags `0x4C`, `0x48`, `0x4C`, `0x4C`, unchanged). Both INV-4 derivations
 lower the nested tree to the v1.63 neg call over the v1.19 abs call over the
 v1.63 neg call over the v1.63 neg call (`rustF64NegCallExpr` / `f64NegCallExpr`
 over `rustF64AbsExpr` / `f64AbsExpr` over `rustF64NegCallExpr` /
 `f64NegCallExpr` over `rustF64NegCallExpr` / `f64NegCallExpr`). The sidecar
 states `!is_finite(x) || result == neg(abs(neg(neg(x))))` (one hundred and
 thirty-eight specs at that slice; one hundred and thirty-eight of the then one
 hundred and thirty-nine measured functions, only the fail-closed control
 `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns the input token
 unchanged, so a non-finite input passes through and the sidecar states the
 `!is_finite(x) || result == neg(abs(neg(neg(x))))` obligation (the unguarded
 form is refused by the real Lean kernel on a non-finite pass-through; the
 equivalent guarded forms `!is_finite(x) || result == neg(abs(x))` and
 `!is_finite(x) || result == neg(abs(neg(x)))` are accepted). The four-step
 chain shape is admitted only where each inner collapsed Call binds a fresh
 non-return f64 place consumed by the next admitted Call, and every other Call
 shape stays fail-closed. The tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.

 In v2.05 the collapsed four-step neg-neg-neg-neg chain is admitted without any
 source change: the new measured subject `neg_then_neg_then_neg_then_neg_f(x:
 f64) -> f64` (body `if x.is_finite() { x.neg().neg().neg().neg() } else { x
 }`) is added to the fixture. Four opaque `neg` Calls bind fresh non-return f64
 locals and the return place in sequence, so the return place is bound to the
 existing nested canonical expression node
 `rexF64NegCall(rexF64NegCall(rexF64NegCall(rexF64NegCall(x))))` (wire tags
 `0x4C`, `0x4C`, `0x4C`, `0x4C`, unchanged). Both INV-4 derivations lower the
 nested tree to the v1.63 neg call over the v1.63 neg call over the v1.63 neg
 call over the v1.63 neg call (`rustF64NegCallExpr` / `f64NegCallExpr` over
 `rustF64NegCallExpr` / `f64NegCallExpr` over `rustF64NegCallExpr` /
 `f64NegCallExpr` over `rustF64NegCallExpr` / `f64NegCallExpr`). The sidecar
 states `!is_finite(x) || result == neg(neg(neg(neg(x))))` (one hundred and
 thirty-nine specs at that slice; one hundred and thirty-nine of the then one
 hundred and forty measured functions, only the fail-closed control
 `f64_to_u32_param_f` still had no spec). Honest limit: the else branch returns the input token unchanged,
 so a non-finite input passes through and the sidecar states the
 `!is_finite(x) || result == neg(neg(neg(neg(x))))` obligation (the unguarded
 form is refused by the real Lean kernel on a non-finite pass-through; the
 equivalent guarded forms `!is_finite(x) || result == neg(neg(x))` and
 `!is_finite(x) || result == x` are accepted). The four-step chain shape is
 admitted only where each inner collapsed Call binds a fresh non-return f64
 place consumed by the next admitted Call, and every other Call shape stays
 fail-closed. The tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.

 In v2.06 the collapsed five-step neg-abs-neg-abs-neg chain is admitted without
 any source change: the new measured subject
 `neg_then_abs_then_neg_then_abs_then_neg_f(x: f64) -> f64` (body `if
 x.is_finite() { x.neg().abs().neg().abs().neg() } else { x }`) is added to the
 fixture. Five opaque Calls (neg, abs, neg, abs, neg) bind fresh non-return f64
 locals and the return place in sequence, so the return place is bound to the
 existing nested canonical expression node
 `rexF64NegCall(rexF64Abs(rexF64NegCall(rexF64Abs(rexF64NegCall(x)))))` (wire
 tags `0x4C`, `0x48`, `0x4C`, `0x48`, `0x4C`, unchanged). Both INV-4 derivations
 lower the nested tree to the v1.63 neg call over the v1.19 abs call over the
 v1.63 neg call over the v1.19 abs call over the v1.63 neg call
 (`rustF64NegCallExpr` / `f64NegCallExpr` over `rustF64AbsExpr` / `f64AbsExpr`
 over `rustF64NegCallExpr` / `f64NegCallExpr` over `rustF64AbsExpr` /
 `f64AbsExpr` over `rustF64NegCallExpr` / `f64NegCallExpr`). The sidecar states
 `!is_finite(x) || result == neg(abs(neg(abs(neg(x)))))` (one hundred and forty
 specs at that slice; one hundred and forty of the then one hundred and
 forty-one measured functions, only the fail-closed control `f64_to_u32_param_f`
 still had no spec). Honest limit: the else branch returns the input token unchanged, so a
 non-finite input passes through and the sidecar states the
 `!is_finite(x) || result == neg(abs(neg(abs(neg(x)))))` obligation (the
 unguarded form is refused by the real Lean kernel on a non-finite
 pass-through; the equivalent guarded forms `!is_finite(x) || result ==
 neg(abs(x))` and `!is_finite(x) || result == neg(abs(neg(x)))` are accepted).
 The five-step chain shape is admitted only where each inner collapsed Call
 binds a fresh non-return f64 place consumed by the next admitted Call, and
 every other Call shape stays fail-closed. The tests pinning this slice live in
 the file `tests/unit/test_rust_f64_is_finite.nim`.

 In v2.07 the collapsed four-step neg-abs-abs-neg chain is admitted without any
 source change: the new measured subject `neg_then_abs_then_abs_then_neg_f(x:
 f64) -> f64` (body `if x.is_finite() { x.neg().abs().abs().neg() } else { x
 }`) is added to the fixture. Four opaque Calls (neg, abs, abs, neg) bind fresh
 non-return f64 locals and the return place in sequence, so the return place is
 bound to the existing nested canonical expression node
 `rexF64NegCall(rexF64Abs(rexF64Abs(rexF64NegCall(x))))` (wire tags `0x4C`,
 `0x48`, `0x48`, `0x4C`, unchanged). Both INV-4 derivations lower the nested
 tree to the v1.63 neg call over the v1.19 abs call over the v1.19 abs call over
 the v1.63 neg call (`rustF64NegCallExpr` / `f64NegCallExpr` over
 `rustF64AbsExpr` / `f64AbsExpr` over `rustF64AbsExpr` / `f64AbsExpr` over
 `rustF64NegCallExpr` / `f64NegCallExpr`). The sidecar states `!is_finite(x) ||
 result == neg(abs(abs(neg(x))))` (one hundred and forty-one specs; one hundred
 and forty-one of the one hundred and forty-two measured functions, only the
 fail-closed control `f64_to_u32_param_f` still has no spec). Honest limit: the
 else branch returns the input token unchanged, so a non-finite input passes
 through and the sidecar states the `!is_finite(x) || result ==
 neg(abs(abs(neg(x))))` obligation (the unguarded form is refused by the real
 Lean kernel on a non-finite pass-through; the equivalent guarded forms
 `!is_finite(x) || result == neg(abs(x))` and `!is_finite(x) || result ==
 neg(abs(neg(x)))` are accepted). The four-step chain shape is admitted only
 where each inner collapsed Call binds a fresh non-return f64 place consumed by
 the next admitted Call, and every other Call shape stays fail-closed. The
 tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.

 In v2.10 the serde_json `Number` f64 contract model is admitted without any
 source change: the new measured subjects `number_from_f64_is_some_f(x: f64) ->
 bool` (body `x.is_finite()`, the `Number::from_f64` acceptance guard),
 `number_as_f64_float_f(x: f64) -> f64` (body `x`, the `N::Float(n)` branch of
 `Number::as_f64`, exact bit pattern) and `number_from_f64_then_as_f64_f(x:
 f64) -> f64` (body `if x.is_finite() { x } else { 0.0 }`, the finite
 `from_f64` -> `as_f64` round-trip with the explicit `0.0` fallback for the
 non-finite `None` case) are added to the fixture (one hundred and
 forty-five functions). The sidecar states `result == is_finite(x)` for the
 guard, the bit-exact `to_bits(result) == to_bits(x)` for the Float branch,
 and `(is_finite(x) && to_bits(result) == to_bits(x)) || (!is_finite(x) &&
 result == 0.0)` for the round-trip (one hundred and forty-four specs; only
 the fail-closed control `f64_to_u32_param_f` has none). The real Lean kernel
 accepts the three honest posts and the invariant `is_finite(result)` on the
 round-trip subject, and refuses the wrong-guard, IEEE-equality-on-NaN and
 unguarded round-trip claims. The tests pinning this slice live in the file
 `tests/unit/test_rust_f64_is_finite.nim`.
