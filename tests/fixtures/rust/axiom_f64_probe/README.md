# axiom_f64_probe - in-repo Rust subject fixture (issue #984, v1.11)

The Rust subject fixture for the f64 `is_finite` (v1.9), `is_nan` (v1.10),
and `is_infinite` (v1.11) capability slices. This tree is a MEASURED Charon
0.1.281 extraction of a four-function probe crate - nothing here is invented;
`src/lib.rs` carries the measured source exactly as extracted.

## Contents

| file | role |
|---|---|
| `src/lib.rs` | the subject source (4 fns: `is_finite_f`, `is_nan_f`, `is_infinite_f`, `is_finite_then_id`) |
| `Cargo.toml` / `Cargo.lock` | the crate identity (name `f64-probe`, edition 2021, no dependencies) |
| `axiom_f64_probe.llbc` | the committed Charon extraction (JSON) |
| `axiom.specs.json` | the subject-owned spec declaration (see below) |

## Provenance

- **Measured**: 2026-12-24 (re-measured for the v1.11 `is_infinite_f` function; the v1.9/v1.10 functions are unchanged) on the pinned charon (`0.1.281`, commit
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
  `d080b060a174dea686f33e3bd606d9e4667efedd1945b2caab982277b89a86a2`
- `axiom_f64_probe.llbc` sha256:
  `6795a8d3d2e385e1e5b21c2cc386a3457d716792c96582639b118d85eb4b87f7`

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
admitted by the v1.11 slice. The remaining measured function
`is_finite_then_id` is the fail-closed negative control (a float-literal
`Switch` still fails closed on `0.0`).
