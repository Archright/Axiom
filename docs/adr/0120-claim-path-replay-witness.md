# ADR-0120: Claim-path replay witness record for DISPROVED claim IR v2 results

## Status

**Accepted - 2026-12-24.** Binds the replay-unsupported rule of the
observation envelope contract (section 7.3) to the structured claim IR v2
claim output (#1174, #1172): every `clDisproved` `claim-output-v1` record
carries an explicit replay witness record with either an observed replay
witness or a closed `replay-unsupported` reason. It adds no verdict, gate,
CLI surface, or authority.

## Context

`claim-output-v1` (ADR-0118) records solver-backed claim outcomes for
`axiom-claim-ir-v2`. A `clDisproved` outcome currently carries the `model`,
`modelComplete`, `smtScriptDigest`, `claimCertificate`, and the identity
bindings (`claimId`, `specDigest`, `subjectRepository`, `subjectCommit`), but
no replay witness record or explicit replay-unsupported reason. The
observation envelope contract section 7.3 states that a `DISPROVED` /
`clDisproved` result without a replay-agreed observed witness must carry one
of the closed replay-unsupported reasons in its observation record and in the
new claim path's witness record; silence is a structural failure and never
confirmation.

Claim IR v2 targets are opaque labels (`serde_json::de::parse_u32`,
`ticketWaitSigningTruncated`, and so on). The claim path has no subject
module binding, call sequence, or replay fixture to execute, so it cannot
fabricate an observed replay and must record replay as unavailable with a
specific closed reason. A future adapter that can replay a model must be able
to attach an observed witness without changing the claim vocabulary.

## Decision

1. Add an additive `replayWitness` object to the `claim-output-v1` record when
   `claimOutcome` is `clDisproved`; non-disproved outputs omit the field.
   Existing `claimCertificate`, verdict projection, and model fields are
   unchanged.
2. The witness record has schema version
   `axiom.claim-replay-witness.v1` and carries exactly: `schemaVersion`,
   `claimId`, `specDigest`, `subjectRepository`, `subjectCommit`,
   `claimOutcome`, `solverStatus`, `modelComplete`, `modelDigest`, `observed`,
   `replayResult`, `unsupportedReason`, `witnessDigest`, and `witnessPayload`.
   `modelDigest` is `sha256:` followed by the SHA-256 of the deterministic
   sorted model JSON.
3. For a claim-path `clDisproved` result, `observed` is false and
   `replayResult` is `unavailable`. `unsupportedReason` is the closed token
   `model-incomplete` when `modelComplete` is false, otherwise `no-adapter`
   (no replay adapter is bound to the opaque claim targets).
   `witnessDigest` is empty and `witnessPayload` is empty; no observed
   payload is fabricated.
4. A future adapter that observes a replay emits `observed=true`,
   `replayResult=agreed`, the `axiom.proposition-disproved.v1` witness payload
   with `witnessDigest = "sha256:" & sha256Hex(payload.join("\n"))`, and an
   empty `unsupportedReason`. Disagreed or unavailable replay stays
   `replay-unsupported` with a closed reason and never upgrades the claim
   outcome or turns a failed observation into `PROVED`.
5. No timing or path field enters the record. `model` is sorted by name, sort,
   and value, and the remaining fields are claim identity strings, so clean
   reruns produce byte-identical `claimOutputs` including the witness record.
6. Document the record in `docs/spec/byo_agent_proposition_contract.md`
   section 14.2 and `docs/spec/cert_lifecycle_contracts.md` section 12.29.

## Consequences

- Every `DISPROVED` result in the new claim path yields an explicit replay
  witness record: an observed replay-agreed witness when an adapter supplies
  one, or a closed `replay-unsupported` reason (never a silent success).
- Claim-path identity remains deterministic and the negative evidence binds
  spec digest, subject commit, claim id, solver status, model completeness,
  and model digest.
- Existing lane replay paths, claim-v1/certificate wires, and the TOML and
  BytesView replay regressions remain unchanged.
