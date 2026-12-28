# ACCEPTANCE - serde_json C2 recursion-limit concrete target (2026-12-28, issue #985 v1.91)

- **Status**: observation record only. No product certificate, no claim beyond the recorded machine outcome.
- **Issue**: #985 acceptance criterion 3 (`serde_json` recursion-limit C2 behaviour stated as a spec with a concrete target and the machine outcome recorded).
- **Subject**: serde_json v1.0.154 at commit `f51fa15a7015c7d02817a46d2db44c899a0016e8`, tree `a428bd2128316e398abdf3eec298a208833adf3c`, default features, `Cargo.lock` sha256 `719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3`.
- **Branch**: `feat/rust-loop-recursion-control-flow` (base `origin/main` `aa7cd8477`).
- **Toolchain**: Nim 2.2.10; Lean 4.33.0; Z3 4.13.3; charon `0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)`.

## C2 contract as stated

In serde_json `src/de.rs` the recursion limit is an instance field `remaining_depth: u8`
initialized to `128` at `src/de.rs:63` (`Deserializer::new`), decremented by the
`check_recursion!` macro at `src/de.rs:1375`, erroring with
`ErrorCode::RecursionLimitExceeded` when it reaches zero at `src/de.rs:1376-1378`, and
restored at `src/de.rs:1384` (call sites `src/de.rs:1434, 1445, 1750, 1801, 1838, 1849,
1882`). The C2 contract is: with `remaining_depth` starting at 128, the nested container
paths (`deserialize_seq` / `deserialize_map` / `deserialize_struct` / `deserialize_enum` /
`deserialize_any`, reached from `check_recursion!` at `:1434`/`:1445`) accept a nesting
depth of at most 127 and return `Err(RecursionLimitExceeded)` at depth 128 when the
`unbounded_depth` feature is not enabled (`src/de.rs:38, :215`).

The closed spec grammar has no `Result` / variant / error-code sort and no field
projection, so the C2 contract cannot be written as a closed-grammar predicate; it is
declared in prose in `axiom.specs.json` for the concrete target. The closed-grammar
mirror of the same recursion-limit shape is the admitted fixture `remaining_depth`
(`tests/fixtures/rust/axiom_loop_probe/src/lib.rs`, v1.91 v1.91 recursion slice), whose
contract `(128 <= n && result == 0) || (n < 128 && result + n == 128)` is proved by the
Lean 4 kernel induction (see `docs/spec/rust_certified_subset.md` v1.91).

## Declared concrete target

`experiments/serde-json-c2-recursion-limit-2026-12-28/axiom.specs.json` declares
`serde_json::de::Deserializer::new` (the `remaining_depth: 128` initialization site,
`src/de.rs:41-69`, signature hash `d65af87b64082cb6db47e9c167f77364f510730b0375c5cf304600e78a415527`)
and records the trait-impl declaration-site mirror `serde_json::de::Deserializer::deserialize_seq`
as a non-addressable declaration only (the lane's full-name rule requires an inherent
`<impl>` at the penultimate path position; trait impls are unaddressable).

The scope lock `experiments/serde-json-c2-recursion-limit-2026-12-28/inputs/verification_scope.c2.lock`
is the Stage 2B lock `experiments/serde-json-stage2b-2026-12/inputs/verification_scope.isf64.lock`
with `rust_targets` replaced by the one C2 target above and `vksRust = 1`.

## Machine outcome (verbatim)

Run command (`experiments/serde-json-c2-recursion-limit-2026-12-28/run.sh`):

```text
AXIOM_STATE_DIR=experiments/serde-json-c2-recursion-limit-2026-12-28/state_c2 \
AXIOM_PROVE_VAULT_DIR=experiments/serde-json-c2-recursion-limit-2026-12-28/vault_c2 \
AXIOM_CHARON_BIN=/home/wintr/.local/bin/charon CARGO_NET_OFFLINE=true \
  ax prove --project /tmp/axiom-serde-json \
  --target serde_json::de::Deserializer::new
```

Recorded outputs in `runs/c2_deserializer_new/`:

- `exit_code.txt`: `1`
- `stderr.txt` (tail): coverage `total=2134 addressable=1 guardAttempted=0 verified=0
  unknown=1 error=0`; `done: verified=0/1 failed=0 unknown=1 error=0`
- `ax_prove_trajectory.jsonl` (`rust subject lane completed` report entry): target status
  `unknown`, reason verbatim:
  `out-of-subset grammar (fail-closed): out-of-scope subject grammar - fail-closed UNKNOWN (not verified, not an internal error): named lifetime parameter ''de' outside the closed v1 grammar (anonymous regions only)`
- `vault_files.txt`: empty (no certificate)

The first recorded attempt with the trait-impl target `serde_json::de::Deserializer::deserialize_seq`
returned the named resolution refusal
`producer: subject canonical producer failed: function 'serde_json::de::Deserializer::deserialize_seq' not found in fun_decls`
(the trait impl is unaddressable; this is why the addressable constructor target is the
declared concrete target above).

## Judgment

C2 is stated as a spec with a concrete target and the machine outcome recorded here:
`status = unknown`, `verified = 0`, no certificate, the fail-closed signature-gate reason
verbatim. This is a grammar-scope refusal, not a contradiction and not a serde_json bug.
No C2 product certificate is produced; the closed-grammar mirror is the admitted fixture
`remaining_depth` in `tests/fixtures/rust/axiom_loop_probe/` (v1.91).

Subject integrity: the subject `Cargo.lock` sha256 is unchanged before and after the run
(`719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3`).
