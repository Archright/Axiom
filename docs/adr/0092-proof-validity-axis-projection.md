# ADR-0092: Proof validity axis projection from Lean observation envelopes

## Status

**Accepted - 2026-12-22.** Implements the `proofValidity` axis projection from
a Lean `axiom.observation.v1` envelope for #1174 (contract
`docs/spec/observation_envelope_contract.md` sections 4 and 5.2, following
ADR-0082, ADR-0086, ADR-0087, ADR-0088, and ADR-0089). It adds no producer
adapter, CLI surface, verdict, gate, or authority, and changes no existing
certificate, observation, assessment, or capsule manifest wire.

## Context

The observation envelope validator, assessment record validator,
reproducibility projection, and capsule projection existed, but no helper
projected a `lean_kernel` observation envelope into the `proofValidity` axis
while enforcing the contract binding rules: plain checker replay, axiom
allowlist, proposition/type digest equality, resolved theorem target, hazard
and target rejection, and manifest lean/leanchecker binary pins.

## Decision

1. Add `proofValidityAxisObservation(envelope, manifest,
   expectedTheoremName = "")` to `src/verification/cert_export.nim`. It
   validates the envelope with `observationEnvelopeProblem` and requires
   `kind = "lean_kernel"`.
2. Project `PASS` (evidence `kernel-accept`, `leanchecker-plain`,
   `axioms-observation`) only when the run is observed, kernel accepted,
   `checkerReplay = true`, `checker.mode = "plain"`, `skippedChecks` has no
   `lean-hazard:`/`lean-target:`/`leanchecker:unavailable` markers, claim and
   outcome `propositionDigest` are equal and non-empty, `theoremName` is
   non-empty and matches `expectedTheoremName` when supplied, every
   `axiomSet` member is in `{propext, Classical.choice, Quot.sound}`, and the
   capsule manifest carries exactly one valid `lean` and `leanchecker`
   toolchain pin whose version and binary SHA-256 match the envelope's
   measured toolchain entries.
3. Project `FAIL` for hazard/target rejection, kernel rejection, checker replay
   failure, proposition/target mismatch, disallowed axioms, malformed or
   duplicate pins, and pin version/digest mismatches. Project `UNKNOWN` for
   invalid, non-lean, unobserved, checker-unavailable, missing-digest,
   missing-target, fresh-only checker mode, or missing-pin evidence. Solver and
   replay observations never receive `proofValidity = PASS`.
4. Keep the helper in the existing closure member
   `src/verification/cert_export.nim` so no new production module or closure
   path-set change is introduced. Tests extend the allowlisted
   `tests/unit/test_cert_writer_v3.nim` with PASS and all fail-closed branches.

## Consequences

- A `PROVED`-style proof axis cannot be derived from a missing, unobserved,
  fresh-only, digest-incomplete, disallowed-axiom, or unpinned Lean
  observation.
- Existing certificate, observation, assessment, and capsule manifest wires,
  digests, and gates are unchanged; no producer emits observation envelopes
  yet.
- Observation producer adapters (Lean/solver), external GitHub anchor
  resolution, ticket-shaped witness/replay adapter, replay-unsupported
  plumbing, and full Rust lane binding remain follow-up slices.
