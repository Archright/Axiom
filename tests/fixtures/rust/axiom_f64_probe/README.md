# axiom_f64_probe - in-repo Rust subject fixture (issue #984, v1.9)

The Rust subject fixture for the f64 `is_finite` capability slice
(`feat/rust-f64-is-finite`). This tree is a MEASURED Charon 0.1.281
extraction of a three-function probe crate - nothing here is invented;
`src/lib.rs` carries the measured source exactly as extracted.

## Contents

| file | role |
|---|---|
| `src/lib.rs` | the subject source (3 fns: `is_finite_f`, `is_nan_f`, `is_finite_then_id`) |
| `Cargo.toml` / `Cargo.lock` | the crate identity (name `f64-probe`, edition 2021, no dependencies) |
| `axiom_f64_probe.llbc` | the committed Charon extraction (JSON) |
| `axiom.specs.json` | the subject-owned spec declaration (see below) |

## Provenance

- **Measured**: 2026-12-22 on the pinned charon (`0.1.281`, commit
  `798016509139eb51f0d764645f76d068d34ba5f6` - the same pin as
  `PinnedCharonVersion` / `PinnedCharonPinCommit`
  (`src/verification/extraction_provenance.nim:65-70`)). The toolchain is
  selected by charon itself (cached sysroot under
  `~/.cache/charon/miri-sysroot/`); the ambient default toolchain on PATH
  is irrelevant to the result.
- **Renamed only at the crate-identity level**: the measured crate was
  named `f64-probe` (package) / `f64_probe` (LLBC crate name); the
  committed copy is named `axiom_f64_probe` in `Cargo.toml`,
  `translated.crate_name`, the subject `files[]` entry's `crate_name`, and
  the subject-module `Ident` segment of every free-function name path. No
  statement, signature, type, or body content was altered.

## Fingerprints

- `src/lib.rs` sha256:
  `01dd75eea74db63782e00482a8ab21710651db82ad2b9415776c64c97ac21f28`
- `axiom_f64_probe.llbc` sha256:
  `66e40e6e4ee61663bc3ccc867eb89daa00a264f4afea5da0cfad31174ff73108`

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
spec predicate (`result == is_nan(x)`) and is admitted by the v1.10 slice.
The remaining measured function `is_finite_then_id` is the fail-closed
negative control (a float-literal `Switch` still fails closed on `0.0`).
