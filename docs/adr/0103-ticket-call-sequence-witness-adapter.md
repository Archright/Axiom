# ADR-0103: Ticket-shaped cross-function call-sequence witness adapter

## Status

**Accepted - 2026-12-22.** Implements the ticket-shaped cross-function
call-sequence witness extension and Nim replay adapter for #1174 (following
ADR-0064, ADR-0067, ADR-0093, ADR-0095, ADR-0096, ADR-0102, and the
observation envelope contract sections 3.2 and 7.3). It performs no automatic
claim discovery, adds no gate, verdict, CLI surface, or authority, and changes
no existing single-call witness bytes.

## Context

The `axiom.proposition-disproved.v1` witness carried one target, one call, and
one input valuation set. A ticket-shaped cross-function claim such as the
nim-libp2p `t_wait_for` case relates a signing call, a second call with a
different semantic value that truncates to the same signing bytes, and an
acceptance predicate over both results. Such a claim could not be written as a
single-call witness without a hand-written Nim repro, and the shared validator
had no way to bind a step result variable to a later step argument.

## Decision

1. Extend the shared witness with an optional canonical call sequence carried
   by `witness.targets`, `witness.callSequence.<n>`, `witness.observedVar`, and
   `input.<step>.<param>` lines. An absent extension passes unchanged.
2. Validate the extension in `propositionDisprovedPayloadProblem`: at least two
   steps and two distinct target symbols, contiguous indices, identifier
   variable and parameter names, unique variables and parameters, literal or
   earlier-variable arguments, first-use target order within one module,
   final-step agreement for `witness.call` and `witness.target`, and exact
   literal input lines. Any partial or tampered extension fails closed.
3. Add `CallSequenceStep`, the pure `callSequenceHarnessSource` renderer, and
   the `replayConfirmedCallSequence` replay adapter to
   `src/verification/counterexample_replay.nim`. The harness is an
   `include <module>` splice with ordered `let` bindings and the final value
   echoed between the existing replay markers; the adapter reuses
   `runCounterexampleReplay` for subject binding, toolchain identity,
   worktree stability, and record digests. No hand-written per-case Nim repro
   is added to the proof path.
4. Classify the non-replayable sequence diagnostic
   `rvUnavailable:call sequence witness is not replayable` as
   `unsupported-call-shape` through `replayLaneObservation`.
5. Unexport the internal-only helpers `tokenNamesPackage` and
   `pkgRootProvidesModule` to stay within the verification layer
   exported-function ceiling of 40 (39 minus 2 plus 2 new exports).
6. Extend `tests/unit/test_counterexample_validator.nim` with validation and
   real-toolchain replay suites (violated sequence, known-good control, and
   malformed/non-replayable controls) and `tests/unit/test_cert_writer_v3.nim`
   with envelope projection and lane classification tests.

## Consequences

- A ticket-shaped cross-function witness can be validated and replayed
  through the shared adapter without a hand-written Nim repro.
- Existing single-call witnesses keep their exact bytes and validation.
- Automatic claim discovery, relational SMT/Lean lowering, certificate
  binding of the cross-function claim, the TOML/BytesView regression rerun, and
  the full Rust lane binding remain follow-up slices.
