# ADR-0111: Fresh-process reproducibility record producer

## Status

**Accepted - 2026-12-23.** Implements the sealed
`axiom.reproducibility-record.v1` record producer and validator over two
fresh-process `axiom.observation.v1` envelopes for #1174 (observation envelope
contract sections 5.2 and 6, following ADR-0082, ADR-0086, ADR-0087, ADR-0088,
ADR-0089, ADR-0092 through ADR-0103, and ADR-0106). It runs no process and
adds no gate, verdict, CLI surface, or authority.

## Context

ADR-0088 landed the pure reproducibility projection and
`reproducibilityAxisObservation` over two observation envelopes, and the
per-kind observation producers (Lean, solver, replay lane) emit sealed
envelopes. No record shape bound the two fresh runs, their distinct evidence
references, their projection digests, and the derived axis into one
digest-sealed artifact, and the axis helper did not reject the same sealed
observation record supplied twice. A consumer had to glue those parts together
and could pass one record twice to satisfy the two-run rule.

## Decision

1. Add `reproducibilityRecordFrom(first, second, firstRef, secondRef)` and
   `reproducibilityRecordProblem(record)` to the existing closure member
   `src/verification/cert_export.nim`. The record has exactly `schemaVersion`,
   `recordDigest`, `claim`, `runs`, and `axis`. `runs` has exactly two entries
   with exactly `evidenceRef`, `observation`, and `projectionDigest`.
   `recordDigest` is `sha256:` plus the SHA-256 of
   `"axiom.reproducibility-record.v1\n"` followed by the canonical JSON of the
   record without `recordDigest`.
2. The producer validates both envelopes with `observationEnvelopeProblem`,
   requires fresh-process producer mode, valid non-empty distinct
   capsule-relative evidence references, the same claim triple, and distinct
   sealed observation digests. The axis is derived through
   `reproducibilityAxisObservation`; PASS requires equal identity-bearing
   projections, a deterministic divergence is FAIL, and unobserved or skipped
   evidence stays UNKNOWN. Any inadmissible pair or invalid assembled record
   returns nil.
3. The validator recomputes the claim binding, projection digest,
   distinctness, axis, and record digest for each run and rejects unknown
   fields, non-fresh evidence, an unresolved or copied observation, and a
   mismatched axis or digest.
4. Extend `reproducibilityAxisObservation` so two inputs carrying the same
   sealed `observationDigest` return UNKNOWN with evidence
   `observation-records-not-distinct`, closing the copied-record case of
   observation envelope contract section 6 rule 1.
5. To stay within the verification layer exported-function ceiling of 40,
   unexport the test-only `observationReproducibilityProjection` and
   `capsuleObservedAxesFromAssessment` helpers; both stay module-internal and
   the reproducibility digest and capsule assessment projection remain exported.
6. Extend the allowlisted `tests/unit/test_cert_writer_v3.nim` with the record
   producer (valid PASS record, determinism, downstream assessment binding),
   divergence and incomplete-evidence records, inadmissible pair controls, and
   malformed or tampered record controls.

## Consequences

- Two fresh-process observations of one claim get one deterministic,
  digest-sealed record whose axis the consumer can feed into
  `assessmentRecordFromAxes` and whose observations bind through
  `assessmentObservationBindingsProblem`.
- The producer is pure data-model emission only: it runs no process, reads no
  filesystem, produces no verdict, and changes no existing certificate or
  capsule bytes or digests.
- Wiring the three assessment axes into one `ax prove` execution path and a
  live capsule emission remain follow-up slices.
