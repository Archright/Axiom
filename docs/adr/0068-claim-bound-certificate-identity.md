# ADR-0068: Claim-bound certificate identity (claim-v1)

## Status

**Accepted - 2026-12-20.** Extends the v3 certificate identity with an opt-in
claim-binding extension for #1174.

## Context

Claim-derived v3 certificates carried top-level `claimId`,
`specificationId`, and `policyId` fields, and `certRed` certificates carried a
schema-validated witness, but the shared `identityDigest` projection covered
only the 13 base fields (plus opt-in completeness, work-unit reuse, and Cargo
feature extensions). Identity recomputation therefore did not bind the claim
id, specification digest, policy id, subject commit, or witness bytes.

## Decision

1. Add an opt-in `claimBindingContract = "claim-v1"` extension. Writer and
   verifier project `claimId`, `specificationId`, `policyId`, `subjectCommit`,
   and `witnessDigest` in one canonical order through `compV3Identity`.
2. The writer emits the marker for `VerifiedClaim`-derived certificates.
   `subjectCommit` is read from the validated `certRed` witness
   `replay.subjectGitRef` line (empty for non-witness claims);
   `witnessDigest` is the SHA-256 of the counterexample witness lines.
3. The verifier checks the extension shape fail-closed before recomputing
   `identityDigest`. Legacy certificates without the marker are unchanged;
   a stray `subjectCommit` without the marker is rejected.

## Consequences

- Re-signing a tampered claim id, witness payload, or subject commit no longer
  keeps the certificate closure valid: identity recomputation fails with
  `ccsIdentityDigestMismatch` (or the witness deep-verification gate).
- Independent verification now binds the exact claim identity, spec digest,
  subject commit, solver result (base identity), and witness bytes.
- `certRed` remains non-promotion-eligible and excluded from VKD.
