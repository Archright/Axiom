# ADR-0105: Rust ticket-shaped call-sequence witness adapter

## Status

**Accepted - 2026-12-23.** Binds the language-neutral ticket-shaped
call-sequence witness (ADR-0103) to the Rust replay lane for #1174 (following
ADR-0064, ADR-0093, ADR-0095, ADR-0096, ADR-0102, and ADR-0103; observation
envelope contract sections 3.2 and 7.3). It performs no automatic claim
discovery, adds no gate, verdict, CLI surface, or authority, and changes no
existing single-call witness bytes.

## Context

ADR-0103 added the optional canonical cross-function call-sequence extension
to `axiom.proposition-disproved.v1` and the Nim replay adapter
`replayConfirmedCallSequence`. The shared validator (`propositionDisprovedPayloadProblem`,
via `witnessCallSequenceProblem`) is language-neutral and already accepts a
call-sequence witness with either adapter identifier, but the Rust replay
adapter had no entry point that rendered a call-sequence harness, replayed it
through the measured Rust toolchain, or emitted the extended witness payload.
The Rust replay path therefore could not bind a ticket-shaped cross-function
claim.

## Decision

1. Reuse the shared `CallSequenceStep` data model and the pure witness
   helpers (`isWitnessIdentifier`, `isWitnessLiteral`, `renderCallSequenceCall`,
   `witnessModulePath`) from `counterexample_replay.nim`. They become exported;
   the internal-only helpers `depPathEnvOverride`, `evalConcreteUnaryOp`, and
   `nimbleStoreRoots` are unexported so the module stays at 40 exports.
2. Add an optional `harnessSource` field to `RustReplayConfig`. A non-empty
   value supplies the replay harness verbatim instead of the single-call
   `renderRustReplayHarness` wrapper and folds its digest into the harness
   directory seed; an empty value is byte-identical to the existing behavior.
3. Add `normalizeRustCallSequenceSteps` (validation plus boolean call-site
   normalization), the pure `rustCallSequenceHarnessSource` renderer (an
   `include!` splice, ordered `let` bindings with collision-free local names,
   and the final value echoed between the shared replay markers), and the
   `replayConfirmedRustCallSequence` adapter in
   `src/verification/rust_replay_adapter.nim`. The adapter reuses
   `runRustCounterexampleReplay` so the measured Rust toolchain identity,
   pinned compile profile, worktree-stability predicate v2, and record digests
   are the existing ones; the final observed value is bound to `result` and
   the supplied postconditions are evaluated concretely.
4. Agreement emits the shared `axiom.proposition-disproved.v1` payload with
   `witness.adapter=rust-replay-v1` and the call-sequence lines
   (`witness.targets`, `witness.callSequence.<n>`, `witness.observedVar`,
   `input.<step>.<param>`). A malformed or non-replayable sequence returns
   `rvUnavailable:call sequence witness is not replayable`, which
   `replayLaneObservation` classifies as `unsupported-call-shape`.
5. Extend `tests/unit/test_counterexample_validator.nim` with the Rust
   call-sequence witness validation and tamper controls, and
   `tests/unit/test_rust_replay_adapter.nim` with harness render,
   boolean-normalization, real-toolchain ticket-shaped replay, known-good
   control, and malformed-sequence controls.

## Consequences

- A ticket-shaped cross-function claim can be replayed through the Rust replay
  adapter without a hand-written per-case repro, and the resulting witness
  shares the free function's schema with the Nim path.
- Existing single-call Rust replays and witness payloads keep their exact
  bytes; `RustReplayConfig` defaults preserve every existing caller.
- Automatic claim discovery, relational SMT/Lean lowering, certificate binding
  of the cross-function claim, the TOML/BytesView regression rerun, and the
  remaining #1174 slices remain follow-up work.
