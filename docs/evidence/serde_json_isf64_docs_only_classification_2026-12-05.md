# serde_json `is_f64` — docs-only classification (2026-12-05)

- **Subject**: `serde-rs/json` v1.0.154, commit
  `f51fa15a7015c7d02817a46d2db44c899a0016e8`, tree
  `a428bd2128316e398abdf3eec298a208833adf3c`, `src/number.rs` sha256
  `5cf1e7e46001fd46860c906d9c353d950632af742cbb7c154049ca22d3925073`.
- **Classification authority**: `docs/spec/bug_verdict_glossary.md`. This note
  is an observation record, not a new verdict producer.
- **Contract**: `docs/spec/external_replay_claim_contract.md`.

## 1. Two propositions

| Proposition | Statement | Verdict |
|---|---|---|
| `P_docs` | `∀ n ∈ Number_AP. is_f64(n) ↔ (not is_i64(n) and not is_u64(n))` | **DISPROVED** at `x0` |
| `P_impl` | a code/behavior defect beyond the pinned documentation sentence | **UNKNOWN** |

`P_docs` is the adopted documentation-contract proposition. `P_impl` is not
claimed: the observation is one exact input, not a whole-module correctness
result.

## 2. Pinned documentation

The documentation attached to the pinned subject commit, at `src/number.rs:106-113`, states the following sentence:

> Returns true if the Number can be represented by f64.
> For any Number on which is_f64 returns true, as_f64 is guaranteed to return
> the floating point value.
> Currently this function returns true if and only if both is_i64 and is_u64
> return false but this is not a guarantee in the future.

The sentence carries a disclaimer. The pinned `arbitrary_precision` branch
does not contain the later note that the predicate is true only for finite
floats.

## 3. Observation

Environment: `rustc 1.100.0-nightly (923c95cdf 2026-09-16)`, `cargo
1.100.0-nightly (495c385d0 2026-09-16)`, `CARGO_NET_OFFLINE=true`,
`serde_json 1.0.154` path dependency with `arbitrary_precision`.

Probe (`/tmp/serde_probe/src/main.rs`):

```rust
let n: Number = "18446744073709551616".parse().unwrap();
println!("n={n} is_i64={} is_u64={} is_f64={} as_f64={:?} as_u128={:?}",
  n.is_i64(), n.is_u64(), n.is_f64(), n.as_f64(), n.as_u128());

let n2: Number = "18446744073709551615".parse().unwrap();
println!("n2={n2} is_i64={} is_u64={} is_f64={} as_f64={:?}",
  n2.is_i64(), n2.is_u64(), n2.is_f64(), n2.as_f64());
```

Observed output:

```text
n=18446744073709551616 is_i64=false is_u64=false is_f64=false as_f64=Some(1.8446744073709552e19) as_u128=Some(18446744073709551616)
n2=18446744073709551615 is_i64=false is_u64=true is_f64=false as_f64=Some(1.8446744073709552e19)
```

At `x0 = 18446744073709551616` (2^64):

```text
is_i64(x0) = false
is_u64(x0) = false
expected P_docs(x0) = true
observed is_f64(x0) = false
observedBool != expectedBool
```

The pinned `arbitrary_precision` `is_f64` branch scans for `.`, `e`, or `E`
and otherwise returns `false`; it does not evaluate the documentation's
`not is_i64 and not is_u64` sentence. `as_f64` still returns a value, so the
observation is a documentation-contract mismatch, not a claim that
`as_f64` is broken.

## 4. Classification

| Field | Value |
|---|---|
| `propositionVerdict` | `DISPROVED` (for `P_docs` at `x0`) |
| `requirementSourceStatus` | `recordedDisclaiming` |
| `bugAttribution` | `BUG_SUSPECTED` |
| `P_impl` | `UNKNOWN` |
| `BUG_FOUND` | not claimed (no `recordedBinding`; no effective E1) |

This follows the B36 precedence shape: a docs-contract proposition can be
`DISPROVED` while the code-defect proposition remains `UNKNOWN`; the
reportable label is `BUG_SUSPECTED`, not `BUG_FOUND`.

## 5. Next-slice trigger

The next target is selected only when an observed mismatch survives
docs-contract clarification and has:

```text
requirementSourceStatus == "recordedBinding"
confirmation.grounds.E1.present == true
```

i.e. a real behavior/contract violation requiring a code change. A
docs-contract mismatch with a recorded disclaimer remains `BUG_SUSPECTED` and
does not open the next slice.

## 6. Non-conclusions

- This note does not produce a canonical display row or a certificate.
- This note does not claim upstream acknowledgment, E1, or `BUG_FOUND`.
- This note does not claim that the current upstream documentation is wrong;
  the pinned subject commit is the subject of record.
- The `arbitrary_precision` body remains outside the closed v1.5 Rust grammar;
  `ax prove` still reports `unknown`.

## 7. Reproduce

```bash
# Subject (read-only)
cd /tmp/axiom-serde-json
git rev-parse HEAD
git rev-parse HEAD^{tree}
sha256sum src/number.rs

# Probe (offline; path dependency)
cd /tmp/serde_probe
CARGO_NET_OFFLINE=true cargo run --release --quiet
```

The executable preflight is:

```bash
CARGO_NET_OFFLINE=true /tmp/serde_isf64_preflight \
  --subject /tmp/axiom-serde-json-clean \
  --state-root /tmp/serde_isf64_preflight_state \
  --charon /home/wintr/.local/bin/charon --json
```

The replay claim projection is produced outside the subject by
`tools/verification/serde_isf64_replay_claim.nim`; the observation runs a
scratch Cargo probe against the pinned subject with `arbitrary_precision`.
`deriveClaim` (not the probe) maps the observation to `clDisproved` with
`solverEvidence=false` and `replayability=true`.

Two-cold-run acceptance:

```bash
CARGO_NET_OFFLINE=true /tmp/serde_isf64_acceptance \
  --preflight /tmp/serde_isf64_preflight \
  --claim /tmp/serde_isf64_replay_claim \
  --subject /tmp/axiom-serde-json-clean \
  --work /tmp/serde_isf64_acceptance_work \
  --lock /home/wintr/axiom-prb/experiments/serde-json-contradiction-2026-12/locks/verification_scope.is_f64.arbitrary_precision.lock
```

Observed:

```text
PASS: preflight PASS; two cold runs byte-identical;
claim/projection clDisproved; solverEvidence=false; replayability=true
```

The subject tree remained at
`f51fa15a7015c7d02817a46d2db44c899a0016e8` /
`a428bd2128316e398abdf3eec298a208833adf3c` with an empty porcelain before
and after.
