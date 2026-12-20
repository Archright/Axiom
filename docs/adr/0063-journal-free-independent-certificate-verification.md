# ADR-0063: Journal-free independent certificate verification

## Status

**Accepted - 2026-12-20.** Implements the local independent verification slice
of the evidence-capsule direction without adding a new verdict or authority.

## Context

`ax cert verify` always required the local TrustCommit journal after the
structural stages. A relying party that only has a certificate file and the
subject source could not verify identityDigest, attestation integrity,
status-vs-evidence consistency, or the subject-continuity observation binding
without producer-local vault/journal state.

## Decision

1. `verifyCertificateClosureNode` and `verifyCertificateClosure` take
   `requireJournal: bool = true`. With `false`, the existing pre-journal stages
   run unchanged (deep verification, identityDigest recompute, attestation,
   observation gate) and the journal binding/replay stages are skipped.
2. `ax cert verify --independent` selects this mode and prints
   `independent=true, replayMatched=false`.
3. The mode is structural only: it does not establish provenance authenticity
   and does not replace the default journal-bound verdict.

## Consequences

- Independent verification is journal/vault/cache-free while preserving all
  fail-closed structural checks.
- Existing default `ax cert verify` behavior and exit codes are unchanged.
- Portable capsule packaging and external GitHub anchor verification remain
  separate work.
