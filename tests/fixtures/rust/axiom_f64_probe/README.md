# axiom_f64_probe - in-repo Rust subject fixture (issue #984, v1.20)

The Rust subject fixture for the f64 `is_finite` (v1.9), `is_nan` (v1.10),
`is_infinite` (v1.11), IEEE-754 equality (v1.12), `is_sign_negative` (v1.13),
the `f64`-returning identity subject (v1.14), `is_sign_positive` (v1.16),
IEEE-754 f64 body ordering (v1.17), and the exponent-class predicates
`is_normal`/`is_subnormal` (v1.18), the f64-returning absolute
value `abs` (v1.19), and the bit-pattern reinterpretations `to_bits` /
`from_bits` (v1.20) capability slices. This tree is a MEASURED Charon 0.1.281 extraction of an
seventeen-function probe crate - nothing here is invented; `src/lib.rs` carries
the measured source exactly as extracted.

## Contents

| file | role |
|---|---|
| `src/lib.rs` | the subject source (17 fns: `is_finite_f`, `is_nan_f`, `is_infinite_f`, `is_sign_negative_f`, `is_sign_positive_f`, `eq_f`, `id_f`, `is_finite_then_id`, `lt_f`, `le_f`, `gt_f`, `ge_f`, `is_normal_f`, `is_subnormal_f`, `abs_f`, `to_bits_f`, `from_bits_f`) |
| `Cargo.toml` / `Cargo.lock` | the crate identity (name `f64-probe`, edition 2021, no dependencies) |
| `axiom_f64_probe.llbc` | the committed Charon extraction (JSON) |
| `axiom.specs.json` | the subject-owned spec declaration (see below) |

## Provenance

- **Measured**: 2026-12-24 (re-measured for the v1.11 `is_infinite_f`, v1.12 `eq_f`, v1.13 `is_sign_negative_f`, v1.14 `id_f`, and v1.16 `is_sign_positive_f` functions; the earlier functions are unchanged) on the pinned charon (`0.1.281`, commit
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
  `c10f6a9bb267ebb312b9e18ab08006a4545958bcb9fd3bd308a59111fbd0998b`
- `axiom_f64_probe.llbc` sha256:
  `63e33c6048ec7e89bfdaad68191372e96bbc07e3bfc7768478d90d7954b92651`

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
equality is not reflexive on NaN). The remaining measured function
`is_finite_then_id` is the fail-closed negative control (a float-literal
`Switch` still fails closed on `0.0`).
