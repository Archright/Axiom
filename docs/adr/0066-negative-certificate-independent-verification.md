# ADR-0066: Independent verification of negative certificates

## Status

**Accepted - 2026-12-20.** Completes the negative-certificate verification slice
for #1174 on top of the witness schema (ADR-0064) and independent mode
(ADR-0063).

## Context

`ax cert verify` deep verification whitelisted only positive statuses, while
`certRed` is the status of a `clDisproved` claim certificate. A relying party
could inspect a signed negative certificate's attestation but had no
fail-closed verification path requiring the counterexample witness to be
schema-valid and bound to the certificate's own target.

## Decision

1. Allow `certRed` through the status whitelist only via the existing
   status/provenance coherence gate (`leanProvenanceConsistent`).
2. For `certRed`, require `solverStatus == "sat"`, a non-empty `counterExample`
   string array, a clean `propositionDisprovedPayloadProblem` result, and an
   exact `witness.target=<modulePath>::<functionName>` binding.
3. Keep `certRed` non-promotion-eligible and excluded from VKD admission.

## Consequences

- `ax cert verify --independent` accepts a schema-valid negative certificate
  without journal/vault/cache access and rejects re-signed malformed or
  wrong-target witnesses.
- Positive-status behavior is unchanged; legacy red certificates without the
  schema-valid witness remain non-verifiable.
- Spec digest / claim id / adoption provenance binding remains separate work.
