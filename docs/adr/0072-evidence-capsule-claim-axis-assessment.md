# ADR-0072: Evidence capsule per-claim axis assessment

## Status

**Accepted - 2026-12-21.** Implements the per-claim status projection from
`docs/spec/evidence_capsule_contract.md` sections 4.1-4.3 for #1174.

## Context

The capsule contract defines three separate assessment axes
(`proofValidity`, `reproducibility`, `provenanceAuthenticity`) and a per-claim
status projection. The manifest digest wire (ADR-0069), directory inventory
verification (ADR-0070), and optional manifest signature verification
(ADR-0071) are implemented, but no code computed a claim assessment from
verifier-recomputed axis observations.

## Decision

1. Add pure functions to the existing closure-member module
   `src/verification/cert_export.nim`:
   `capsuleEffectiveRequiredAxes(claim)` and
   `capsuleClaimAssessment(claim, observedAxes)`.
2. The effective required-axis set is the contract table floor for the claim
   kind (`direct_proof`: all three axes; `adopted_model` and
   `replay_observation`: `reproducibility` and `provenanceAuthenticity`), plus
   `proofValidity` when the declaration asks for it. A narrower declared
   `requiredAxes` list never narrows the floor.
3. Each required axis observation is a closed object with exactly `status`
   (`PASS`, `FAIL`, or `UNKNOWN`) and a non-empty string array `evidence`.
   Malformed shapes, missing axes, and evidence-free `PASS` or `FAIL` entries
   project to `UNKNOWN`.
4. Claim status is `FAIL` when any required axis is `FAIL`, or when a
   `direct_proof` carries a non-null `modelBinding`; `PASS` only when every
   required axis is `PASS` and the kind-specific binding is complete; `UNKNOWN`
   otherwise. Unknown claim kinds are `UNKNOWN` and emit no axes.
5. Do not add a CLI surface, verdict, gate, or authority. Observation
   production (kernel replay, fresh-process reproduction, external GitHub
   anchor resolution) and capsule emission remain separate work.

## Consequences

- Capsule claims have a deterministic, fail-closed per-axis assessment
  projection matching the contract vocabulary; no aggregate run-level verdict
  is introduced.
- Absence, malformed evidence, or a narrowed declaration cannot produce a
  vacuous `PASS`.
- External anchor resolution and capsule emission remain separate work.
