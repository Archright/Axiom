# ADR-0127: Explicit source-witness negative lane

## Status

**PROPOSED for Architect adoption — 2027-01-02.** The human Architect's #1784
instruction authorizes the bounded contract/ADR/product/runtime/CI work needed
for this lane. This record does not claim a second reviewer or a positive Rust
certification decision.

## Context and decision

The existing Charon certified-subset lane and the two legacy Kani profiles are
not a general source-grounded counterexample lane. A bounded Kani run can only
generate a candidate; it is not a Trust Fact and cannot be promoted by its own
aggregate status. This ADR adopts a separate, explicit **source-witness** lane
with two independent evidence legs:

1. Kani 0.68.0/CBMC candidate generation, including JSON export and
   `concrete-playback=print` only.
2. Independent Cargo execution of the exact reconstructed input against the
   pinned, clean subject, followed by evaluation of the adopted predicate on
   the observed public output.

The lane is negative-only. It may produce canonical `FAIL/DISPROVED` only when
the adopted universal predicate/domain, complete exact input, expected and
observed predicate values, replay agreement, subject/tree/module/toolchain
identity, and raw evidence hashes all agree. Every other outcome is
`INCONCLUSIVE`/`UNKNOWN` (or an operational/input refusal). It never produces
`PASS`, a positive certificate, a universal proof, `BUG_FOUND`, or a claim that
U1–U4 are closed. `verificationComplete=false` is required for a disproof.

Aeneas is not part of this slice. The existing Rust certified lane and
`DECISION-0830` remain untouched. rustc/Cargo own execution semantics; Kani is
only a candidate-generation adapter; Charon remains a Qualified extraction
boundary; claim authority and VDA remain the sole claim/run-verdict authorities.
No Rust semantics are reimplemented by Axiom.

## CLI and profile boundary

The only new invocation is:

```
ax prove --project <subject-root> --backend kani \
  --source-witness <profile.json>
```

`--source-witness` is mutually exclusive with legacy `--target` and
`--features`; the profile owns those values. Existing C3 and enum-line-1375
invocations and their evidence remain byte-stable. The profile is a closed,
versioned declarative document binding repository/commit/tree/module/lock,
harness and replay files and hashes, target/features, adopted overlay/grounds,
input/playback mapping, unwind policy, expected Kani classification, and the
independent Cargo replay projection/predicate. There is no arbitrary-target
fallback and no rust-decimal-specific production constant, symbol, mask,
expected output, or body. Subject-specific profiles are test/fixture data.

The runtime lane value is **`source-witness`**. Core owns the verified Kani
0.68.0 bundle and its cache; the Actions adapter must not download or verify a
second Kani distribution. Cargo replay uses the profile-pinned rustup
toolchain and offline/locked Cargo execution. The runtime-contract amendment
must expose the `source-witness` lane and its Cargo/rustup prerequisites without
making Charon or Lean prerequisites for this negative lane.

## Evidence and assurance ceiling

The persisted common carrier uses `findingEvidence` plus an explicit
`axiom.source-witness-evidence.v1` contract. The contract binds the raw Kani
JSON/log, playback, profile/harness files, Cargo stdout/stderr, exact input,
predicate evaluation, and replay verdict. The report and CI-result read paths
revalidate those references before VDA can restore `DISPROVED`; a missing or
mismatched leg yields `FAIL/NONE` or an input error, never a promoted basis.

The assurance ceiling is deliberately Qualified and conditional: this is a
bounded, replay-confirmed counterexample to an adopted specification at one
exact input. It is not rustc→LLBC preservation, a positive Rust proof,
whole-module correctness, or closure of ADR-0030 U1–U4. U1/U4 still block
positive Rust certification/readiness GO; U2 is not fully landing-gate
enforced; U3 has no rust-decimal target declaration. Fixed-subject Kani
`SUCCESSFUL` is only a bounded no-counterexample observation and remains
`INCONCLUSIVE`/`UNKNOWN`.

## GUARDIAN dimensions

- **Ideal:** closed profile schemas, typed input mappings, explicit evidence
  contracts, and VDA/claim-authority promotion make invalid promotion a
  compile/type or validation refusal rather than a string-only convention.
- **Elegant:** reuse the existing claim envelope, display carrier, canonical
  accounting, VDA, and verified Kani bundle instead of adding a second verdict
  system.
- **Fundamental:** the same admission and fail-closed rules apply to every
  profile; no subject-specific exception is present in production code.
- **Deterministic:** canonical profile/input/predicate serialization, sorted
  evidence fields, pinned files/toolchains, offline locked replay, and hash
  binding make the result reproducible for identical inputs.

## Documentation links

The following upstream references document the verification results and
counterexample behavior, concrete playback, supported Rust features, JSON
export, and Cargo execution used by this lane:

- [Kani verification results](https://model-checking.github.io/kani/verification-results.html)
- [Kani concrete playback reference](https://model-checking.github.io/kani/reference/experimental/concrete-playback.html)
- [Kani Rust feature support](https://model-checking.github.io/kani/rust-feature-support.html)
- [Kani RFC 0015 JSON export](https://model-checking.github.io/kani/rfc/rfcs/0015-export-json.html)
- [Cargo run command reference](https://doc.rust-lang.org/cargo/commands/cargo-run.html)
