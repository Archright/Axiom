# ADR-0082: Observation envelope and assessment boundary

## Status

**Accepted - 2026-12-21.** Defines the producer-side observation envelope and
consumer-side assessment boundary for the generalized claim path (#1174,
consumed by #1172, #1173, #1175, #1176). It adds no runtime behavior, no wire
change to existing certificates or capsules, and no authority.

## Context

Evidence runs currently use separate shapes: `KernelObservation` inside
certificates, capsule axis observations supplied to `capsuleClaimAssessment`,
and the `PROPOSITION_DISPROVED` replay payload. They work for their current
wires, but the generalized claim path needs one producer-agnostic record that
keeps raw observed facts separate from consumer assessment and from claim
specification, subject binding, adoption, and certificate identity.

The capsule contract already requires the Lean checker binary to be pinned, the
exact checker input to be bound, the theorem target to resolve fail-closed, and
observation to stay distinct from assessment. Without one envelope contract,
each new language adapter would invent its own fields and each consumer would
need to re-derive those distinctions.

## Decision

1. Define `axiom.observation.v1` in
   `docs/spec/observation_envelope_contract.md` as one JSON envelope per
   execution observation, with exact fields: schema version, canonical
   `observationDigest`, closed `kind` (`lean_kernel`, `solver_query`,
   `replay_witness`), producer claim, claim references (opaque `specIdentity`,
   `propositionDigest`, `subjectBindingDigest`), exact input digests, measured
   toolchain entries, `checker` name and mode, raw kind-specific `outcome`,
   output digest, skipped-check namespaces, unavailable reason, and non-claims.
2. Forbid assessment fields (`status`, `verdict`, `axes`, `requiredAxes`,
   `trusted`) inside an observation. Define `axiom.assessment.v1` as the
   consumer-computed three-axis record with `supportingObservations` digests and
   the existing `PASS | FAIL | UNKNOWN` axis vocabulary.
3. Bind Lean observations to both the exact checker input digest and the probe
   input digest when `#print axioms` appends a line, to the resolved theorem
   target, to the proposition/type digest, to the measured `leanchecker`
   binary SHA-256 (plain mandatory, fresh opt-in), and to the canonical axiom
   allowlist.
4. Define reproducibility as equality of the identity-bearing observation
   projection across two distinct fresh-process runs, excluding timestamps,
   run IDs, hostnames, and producer-local paths. Define provenance authenticity
   as requiring an external anchor; no observation envelope or signature
   self-authenticates.
5. Define closed unavailable reasons and a language-neutral replay-unsupported
   taxonomy (`no-adapter`, `unsupported-call-shape`, `unsupported-type`,
   `unsupported-toolchain`, `fixture-missing`, `subject-unavailable`,
   `model-incomplete`). A `DISPROVED` result without a replay-agreed witness
   must carry an explicit reason; silence is a structural failure.
6. Keep existing v3 certificate payloads, `KernelObservation`,
   `observationDigest`, `axiom.proposition-disproved.v1`, and the capsule
   manifest wire byte-compatible. The envelope is opt-in for the new claim path
   and future producers.

## Consequences

- Observation producers and consumers have one shared vocabulary across Nim,
  Rust, Lean, and solver adapters without creating a second verdict authority.
- A producer status, capability string, or required-axis list is a claim that a
  consumer must recompute; a single observation cannot establish
  reproducibility and an unanchored capsule cannot establish provenance
  authenticity.
- Follow-up implementation slices are the envelope type/canonical digest and
  validator, Lean and solver producer adapters, consumer projection into
  assessment and capsule output, external anchor resolution, and
  replay-unsupported plumbing.
