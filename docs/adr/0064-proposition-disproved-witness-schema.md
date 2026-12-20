# ADR-0064: Language-neutral PROPOSITION_DISPROVED witness schema

## Status

**Accepted - 2026-12-20.** Implements the T4 witness-contract slice for #1174.

## Context

Nim and Rust replay adapters both emit a replay-agreed PROPOSITION_DISPROVED
payload into the signed `counterExample` certificate field, but the payload had
no schema marker, no explicit target/call/fixture identity, and the two
adapters duplicated environment-digest folds. The Rust payload included
`compileProfile` in its `replay.envDigest` preimage without emitting a
`replay.compileProfile` line, so an independent verifier could not recompute
the environment digest from the witness. The negative certificate writer also
only checked that `counterExample` was non-empty.

## Decision

1. Define the shared schema marker `axiom.proposition-disproved.v1`, adapter
   identifiers `nim-replay-v1` / `rust-replay-v1`, and a shared envelope builder
   (`witness.schema`, `witness.adapter`, `witness.target`, `witness.call`,
   `witness.fixture`) in `verification/counterexample_replay.nim`.
2. Prefix every new Nim and Rust replay-agreed payload with that envelope.
   `witness.target` uses a repo-relative module path; producer-local absolute
   paths never enter the witness.
3. Emit `replay.compileProfile` in the Rust record payload and recompute the
   witness environment digest from the recorded fields in a single strict
   validator (`propositionDisprovedPayloadProblem`).
4. The negative certificate writer refuses a `clDisproved` claim unless the
   payload passes the strict validator. Authority remains 0: validation never
   creates or promotes a verdict.

## Consequences

- Negative certificates carry a self-describing witness that can be validated
  without the producer's language adapter or local state.
- Legacy minimal `counterExample` payloads are no longer accepted at new
  negative-certificate mint; historical certificates are not rewritten.
- Workspace and replay identity remain explicit and deterministic.
