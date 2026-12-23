# ADR-0111: Negative claim-bound certificate emission on IR disproof

## Status

**Accepted - 2026-12-23.** Emits a claim-bound `certRed` v3 certificate for a
replay-agreed IR disproof on both batch UAP lanes, using the existing
negative certificate gate and claim-v1 identity extension. It changes no
verdict vocabulary, no claim derivation, no writer rule, no gate, and no
authority.

## Context

ADR-0110 bound positive kernel-proved claims to certificates on the
sequential batch UAP path. The refuted (`vsDisproved`) terminal still
discarded the replay-agreed PROPOSITION_DISPROVED witness and the pipeline
`clDisproved` claim, so a refuted claim produced no certificate artifact and
downstream evidence consumers had no claim-bound negative certificate to
re-verify. The writer and verifier already support `certRed` claim-v1
certificates when given a schema-valid witness and a `clDisproved` claim.

## Decision

1. In `stage2IrDisproofTerminal` (`loop_driver.nim`), carry the solver input
   `irResult.smtScript` and `solverStatus=sat` (only when the verdict's
   solver status is `solverSat`) in the disproof payload, and attach the
   pipeline claim only through the private pure guard
   `attachableNegativeCertificateClaim(claim, counterExample, modulePath,
   functionName)`: outcome `clDisproved`, non-empty `claimId`,
   `specificationId`, and `policyId`, a witness that passes
   `propositionDisprovedPayloadProblem`, and `witness.target` equal to
   `modulePath::functionName`. The function identity follows
   `irResult.carrierName` when present, else the request function name.
   Guard all later `stage2IrDisproofTerminal` branches with
   `not isDisprovedStatus` so a refuted verdict never falls through.
2. Add `persistNegativeCertificateCore` / `persistNegativeCertificate` in
   `loop_driver.nim`. A bound disproof is written via
   `writeCertificateFromUapResult` with the claim, semantic profile,
   obligation verdict kind, witness payload, and `irHash` equal to
   `sha256Hex(modulePath & functionName & sourceCode)`. Success records the
   path on the failed node report's `vaultPath`; failure is recorded in
   `persistFailures`. An unbound disproof mints nothing and records no
   persist failure.
3. Keep the parallel depth workers I/O-free. After the workers join,
   `runParallelDepthPhase` calls `attachParallelNegativeCertificates`, which
   applies the same guard and writer on the main thread for each freshly
   failed `vsDisproved` report whose `vaultPath` is empty.
4. Extend `tests/unit/test_chc_pipeline_preservation.nim`: two nodes (one
   plain, one wave-faced carrier rename) run through
   `runBatchUapOrchestration` on the sequential lane and the threaded
   parallel lane (asserting `parallelDepthBatchRuns == 1`); both lanes must
   emit claim-v1 `certRed` certificates on `vaultPath` with the same
   `claimId`, recomputed `identityDigest`, `subjectCommit`, attestation, and
   `verifyCertificateClosure(requireJournal=false)` result `ccsPass`. A
   second test pins fail-closed withholding for a witness-less disproof and a
   wrong-target witness.

## Consequences

- A refuted IR claim on either lane now leaves a durable `certRed` claim-v1
  certificate that an independent verifier accepts, while the node verdict
  remains `orchestrationProofFailed` and the certificate is not
  promotion-eligible.
- The attached claim is the pipeline-derived solver `clDisproved` claim
  (`replayability=false`); replay-authority claim derivation
  (`psReplayCounterexample`, `replayability=true`) remains follow-up work
  requiring the replay evidence record to carry observed/expected predicate
  fields.
- No new verdict, gate, authority, CLI surface, or exported procedure is
  introduced.
