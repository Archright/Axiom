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

The measurement date is 2026-12-01 and the scratch crate was `/tmp/reject-probe-run/`.
The Charon pin is version 0.1.281 at commit `798016509139eb51f0d764645f76d068d34ba5f6`.
This matches the boolean switch probe and the pinned constants in
`src/verification/extraction_provenance.nim:65-70`.
The toolchain is selected by Charon itself at nightly 2026-09-17.
The ambient default toolchain on the path is irrelevant to the result.
The translated options set `ullbc` to false and `has_errors` to false.

## Fingerprints

The source digest is `25f1a2960fb81e61231b4684aa5028b84648ea234acbdf78faac043293e038a9`.
The LLBC digest is `45f1b8ec4e95ed74154e64bd1b8a67679f539d1790f473ebc24b3f31ffda4b80`.
Both digests must remain unchanged.

## Exact regeneration command

From a temporary copy of this crate directory (never run charon inside
`tests/fixtures/` — the run creates `target/` and would dirty the fixture
tree):

This crate has no dependencies, so the lockfile resolves offline.
The pinned Charon command then regenerates the LLBC file.

```sh
cp -r tests/fixtures/rust/axiom_guard_reject_probe /tmp/reject-probe-run && cd /tmp/reject-probe-run
cargo generate-lockfile --offline
charon cargo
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
