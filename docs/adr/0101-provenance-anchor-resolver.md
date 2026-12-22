# ADR-101: Provenance anchor resolver

## Status

**Accepted - 2026-12-22.** Implements the injected-transport GitHub anchor
resolver for the external `axiom.external-anchor.v1` record consumed by
`provenanceAnchorAxisObservation` for #1174 (evidence capsule contract
sections 2.3, 5.1, and 5.2; following ADR-0082, ADR-0086, ADR-0087,
ADR-0088, ADR-0089, ADR-0092, ADR-0093, ADR-0094, ADR-0095, ADR-0096,
ADR-0097, ADR-0098, ADR-0099, and ADR-0100). The module reads no credentials
and adds no gate, verdict, CLI surface, or authority.

## Context

ADR-0094 landed the consumer-side anchor comparison and ADR-0100 declared the
resolver contract (seven endpoints, caller-side-only, no offline acceptance,
two attempts), but no helper actually resolved the GitHub run, jobs, artifact,
and merge identity facts into an `axiom.external-anchor.v1` record. Without
one, each caller would hand-assemble the record and could drift from the
validator.

## Decision

1. Add `resolveProvenanceAnchor(fetch, repo, runId, runAttempt, artifactId)` to
   the existing closure member `src/verification/admission_artifact.nim`,
   reusing the injectable `JsonFetcher` from `verification/ledger_side_ref`
   (`liveFetcher(token)` for the live GitHub REST API; fakes in tests). The
   helper reads the repository id and full name, the run attempt object, the
   paginated attempt jobs, the paginated run artifacts, and the git commit
   object behind `run.head_sha`.
2. Resolve the mint wrapper conclusions by unique job name
   (`mint-prepare / prepare` and `mint-publish / publish`, with
   `mint-prepare`/`mint-publish` alternates), recording `missing` for zero
   matches and failing closed on ambiguity; normalize
   `referenced_workflows[].path` from `<owner>/<repo>/.github/workflows/<file>@<sha>`
   to `.github/workflows/<file>` after checking the `@sha` suffix equals the
   `sha` field; require the two-parent merge-queue commit shape (`G^1`, `G^2`,
   `tree(G)`); bound pagination at 20 pages and fail closed on an incomplete
   total.
3. Every missing, ambiguous, or malformed external fact returns an error. The
   resolved record is validated only by `provenanceAnchorProblem` and consumed
   only by `provenanceAnchorAxisObservation`; an expired artifact or failed
   mint job still projects `UNKNOWN`/`FAIL` there.
4. Extend the allowlisted `tests/unit/test_cert_writer_v3.nim` with a fake
   fetcher covering the PASS projection, expired and failed-job projections,
   missing/ambiguous jobs, missing artifact, incomplete pagination, bad
   workflow paths, non-merge commits, and malformed request/transport errors.

## Consequences

- Callers get one fail-closed resolver whose output is accepted by
  `provenanceAnchorProblem` and `provenanceAnchorAxisObservation`.
- No credential handling or network client is embedded in the resolver; the
  live `liveFetcher(token)` builder from `ledger_side_ref` stays the transport
  boundary, and offline consumers still get `UNKNOWN`.
- Replay observation producer lanes, the ticket-shaped cross-function witness
  adapter, and full Rust lane binding remain follow-up slices.
