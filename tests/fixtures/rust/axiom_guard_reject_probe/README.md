# axiom_guard_reject_probe — out-of-grammar rejection fixture

The Rust fixture for the guard-obligation lane's **closed-grammar rejection**
class: one `pub fn` whose MIR lowers to an integer-pattern `Switch`, which the
v1 canonical grammar rejects before any proof attempt runs. It is deliberately
separate from `tests/fixtures/rust/axiom_guard_probe/` so that measured
boolean-Switch probe stays byte-identical (DEBT#551 resolution (a)).

## Contents

| file | role |
|---|---|
| `src/lib.rs` | the subject source (`pick(a, b)` — integer-pattern `match`) |
| `Cargo.toml` / `Cargo.lock` | the crate identity (name `axiom_guard_reject_probe`, edition 2021, no dependencies) |
| `axiom_guard_reject_probe.llbc` | the committed Charon extraction (7,513 B, JSON) |

## Provenance

- **Measured**: 2026-12-01 (scratch crate `/tmp/reject-probe-run/`).
- **Charon pin**: `0.1.281` (commit `798016509139eb51f0d764645f76d068d34ba5f6`)
  — the same pin as the boolean-Switch probe and `PinnedCharonVersion` /
  `PinnedCharonPinCommit` (`src/verification/extraction_provenance.nim:65-70`).
- **Toolchain**: selected by charon itself (`nightly-2026-09-17`); the ambient
  default toolchain on PATH is irrelevant to the result.
- `translated.options.ullbc: false`, `has_errors: false`.

## Fingerprints

- `src/lib.rs` sha256:
  `25f1a2960fb81e61231b4684aa5028b84648ea234acbdf78faac043293e038a9`
- `axiom_guard_reject_probe.llbc` sha256:
  `45f1b8ec4e95ed74154e64bd1b8a67679f539d1790f473ebc24b3f31ffda4b80`

## Exact regeneration command

From a TEMP COPY of this crate directory (never run charon inside
`tests/fixtures/` — the run creates `target/` and would dirty the fixture
tree):

```sh
cp -r tests/fixtures/rust/axiom_guard_reject_probe /tmp/reject-probe-run && cd /tmp/reject-probe-run
cargo generate-lockfile --offline   # no dependencies: resolves offline, no registry/index fetch
charon cargo                        # pinned charon 0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)
```

With all defaults it writes `./axiom_guard_reject_probe.llbc` (JSON
serialization format, `ullbc=false`). The output sha256 must equal the LLBC
fingerprint above; any divergence means the pin drifted and the committed LLBC
must be re-measured, not overwritten silently.

## Expected classification

| fn | source body | LLBC evidence (measured) | classification |
|---|---|---|---|
| `pick` | `match a { 0 => b, 1 => a, _ => b }` | `Switch` with **two integer patterns** (`Integer (U8 0)`, `Integer (U8 1)`) plus an integer fallback | **OUT of grammar** — the closed collapse admits exactly ONE bool pattern per Switch; integer/enum patterns are rejected (`src/verification/llbc_to_canonical.nim:1165-1170`) |

The rejection is the load-bearing assertion: `rustGuardObligationAttempt` must
return `attempted = false` with the out-of-scope outcome, never an internal
error and never a silently widened grammar.
