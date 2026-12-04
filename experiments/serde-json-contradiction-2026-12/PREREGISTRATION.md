# C3 pre-registration — serde_json `is_f64` feature-scope divergence

- Campaign: `serde-json-contradiction-2026-12`
- Frozen: 2026-12-04 (before any Stage 2B proof run)
- Authority: this file is the pre-run decision record. Results must be classified by the rules below; a later observation does not authorize a post-hoc claim.
- Contract basis: `docs/spec/productization_contract.md` §6c v3 (`claim.cargoFeatures`), `docs/spec/rust_certified_subset.md` §2 (`features`, one uniform run-level set).
- Subject: `serde_json` v1.0.154, commit `f51fa15a7015c7d02817a46d2db44c899a0016e8`, tree `a428bd2128316e398abdf3eec298a208833adf3c`; `Cargo.lock` sha256 `719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3`.
- Source under test: `src/number.rs:113` (`is_f64`); related observers `is_i64`, `is_u64`.
- External documentation (documentation-first anchors):
  - <https://docs.rs/serde_json/1.0.154/serde_json/struct.Number.html#method.is_f64>
  - <https://docs.rs/serde_json/1.0.154/serde_json/struct.Number.html#method.is_i64>
  - <https://docs.rs/serde_json/1.0.154/serde_json/struct.Number.html#method.is_u64>
  - <https://doc.rust-lang.org/cargo/reference/features.html>

## Question

Does the same observable `Number` input satisfy the same `is_f64` postcondition under the default feature set and under `arbitrary_precision`?

This is a **feature-scope** question, not a bug hunt. A runtime divergence alone is not a bug; it becomes `CONTRADICTION_CANDIDATE` only when an authoritative, feature-independent postcondition is identified.

## Frozen witness

| Field | Value |
|---|---|
| JSON text | `18446744073709551616` (2^64) |
| Type | `serde_json::Number` parsed from the JSON text |
| Expected default | `is_f64=true`, `is_i64=false`, `is_u64=false` |
| Expected `arbitrary_precision` | `is_f64=false`, `is_i64=false`, `is_u64=false` |

Why this witness: the value is outside `u64` but exactly representable as `f64`; default parsing stores it as a float, while `arbitrary_precision` stores it as a string. The expected booleans were measured before this campaign (2026-12-04, subject pinned above) and are re-measured by the frozen harness; they are not inferred from the implementation in this file.

Harness: `experiments/serde-json-contradiction-2026-12/witness/run.sh` (the script materializes a temporary crate that depends on `$SERDE_JSON_PATH`; it does not modify the subject).

## Pre-registered prediction

If the witness re-measures as frozen and no authoritative feature-independent postcondition exists, the campaign classification is **`AMBIGUOUS_SPEC`**. The prediction is falsifiable by the rules below; it is not evidence by itself.

## Candidate specification

The formal candidate is the implementation-shape predicate:

```text
result == variant(self.n, "Float")
```

This is an **internal prediction**, not a customer contract: the v1 closed grammar cannot express enum variants yet (Stage 2B E2). The campaign therefore treats a proof of this predicate as `NO_CONTRADICTION`, and a grammar refusal as `UNSUPPORTED` — neither is a bug.

The external docs claim is the `Number` method behaviour (links above). If the docs are read as stated only for the default build, the witness is outside their declared feature scope; if they are read as feature-independent, a candidate contradiction exists but still requires an inter-declaration/feature-scope specification (E3) before `REFUTED`.

## Decision rule (deterministic, applied in order)

1. **Harness falsified** — either feature run does not reproduce the frozen booleans, or the subject/toolchain identity differs from the pinned values → `BLOCKED` (no verdict on serde_json).
2. **Both proofs certified** — both feature runs produce a certificate for the candidate predicate and the observed booleans agree with it → `NO_CONTRADICTION`.
3. **Grammar refusal** — the closed grammar or extractor cannot represent the target/predicate in either feature run → `UNSUPPORTED` (not a bug).
4. **Authoritative feature-independent postcondition violated** — an identified authoritative postcondition applies to both feature sets and one run violates it → `CONTRADICTION_CANDIDATE` (still not `REFUTED`).
5. **Divergence without such a postcondition** — the frozen booleans diverge, both runs are reproducible, and no feature-independent postcondition is identified → `AMBIGUOUS_SPEC`.

`REFUTED` is prohibited in this campaign. It requires E3 (String/f64/loop/parse) plus a declared inter-declaration specification, neither of which is in scope here. `UNSUPPORTED` is not a bug.

## Evidence requirements

- Witness output from `run.sh` for both feature invocations, N=3, byte-identical per feature (the script prints canonical sorted JSON).
- Subject pin and `Cargo.lock` digest above; no subject mutation.
- Scope locks with, respectively, no `features` and `features: ["arbitrary_precision"]` on every declared target (v3 uniform-set rule).
- Any Stage 2B lane run must record `claim.cargoFeatures` in the v3 identity sidecar; a default-vs-`arbitrary_precision` comparison must be `identity: not_equal` on that field, not `equal`.
- No product certificate, cert schema v4, or release claim is produced by this campaign.

## Reproduction commands (frozen)

```sh
SERDE_JSON_PATH=/tmp/axiom-serde-json \
  experiments/serde-json-contradiction-2026-12/witness/run.sh
```

Stage 2B proof commands are intentionally not frozen here: the target address must first be resolved by E1, and the predicate requires E2. The campaign record must cite this file's hash before those runs.

## Non-goals

- No serde_json bug claim.
- No product certificate for C3.
- No `REFUTED` classification.
- No E3 String/f64/loop/parse implementation.
- No change to the §6c comparison rules beyond the v3 feature identity.