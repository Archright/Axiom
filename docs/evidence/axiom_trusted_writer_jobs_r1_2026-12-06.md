# TrustedWriterJobs R1 (empty array) -- execution evidence

> **Date**: 2026-12-06. All timestamps in this record are UTC.
> **Scope**: issue #385 step 1 (R1) and ADR-0049 Amendment A1.
> **Lane**: normal execution, with no ruleset bypass and no epoch rotation.
> **Merge authority**: the GitHub native merge commit `5baaa292c45dd398407fe0c79308e2a936dbdb00`.

## Change

PR #1069 (`workstream/385-r1-empty-jobs`) added exactly:

```json
"trustedWriterJobs": [],
```

to `config/trusted_writer_set.json`, after `trustedAdmissionWorkflowSha` and before
`pathSetDigest`. The diff is +4 lines (field plus two comment lines and a separator).
No other path changed.

- The pull request head commit was `008a70d63d1ce376e95f9b5c6941b2ea0bba8f4a`.
- The base commit was `742734101307420cde01cfc627995f728c941edd`.
- The merge commit is `5baaa292c45dd398407fe0c79308e2a936dbdb00`.
- GitHub merged it at `2026-12-06T16:24:48Z`.
- The merge commit parents are `7427341` and `008a70d6`.

## App observation (pull_request)

Check run `47671595862` attempt 1, conclusion `success`, App `5795152`:

```text
venue=pull_request
head=008a70d63d1ce376e95f9b5c6941b2ea0bba8f4a
base=742734101307420cde01cfc627995f728c941edd
run=47671595862 attempt=1 conclusion=success
evaluated_commit=008a70d63d1ce376e95f9b5c6941b2ea0bba8f4a
trust_surface=PASS ??venue=pull_request manifest_ref=7427341 touched=1 manifest_touched=1 diff_base=7427341 reasons=none
reasons=none
ledger=not-required(preflight venue)
delivery=65d38922-f190-11f1-9a9c-4b0cd32531fe
```

## App observation (merge_group, final merge commit)

Check run on `5baaa292...`, conclusion `success`, App `5795152`:

```text
G=5baaa292c45dd398407fe0c79308e2a936dbdb00
base=742734101307420cde01cfc627995f728c941edd
pr_head=008a70d63d1ce376e95f9b5c6941b2ea0bba8f4a
ledger_baseline=eb45a37eb263d591efcc283bdcf814977089c28b
run=47672286161 attempt=1 conclusion=success
evaluated_commit=5baaa292c45dd398407fe0c79308e2a936dbdb00
trust_surface=PASS ??venue=merge_group manifest_ref=7427341 touched=16 reasons=none
ledger=PASS ??1 entry bound to (base, pr_head)
reasons=none
delivery=8a8f4d22-f191-11f1-9189-5c5bf70a642d
```

## Required checks

PR #1069: 49 checks total, 30 `SUCCESS`, 19 `SKIPPED`, 0 failures.
`admission-check` and `verify-trusted-writer-set` are `SUCCESS`.

The merge queue produced these merge_group workflow runs at `2026-12-06T16:19:09Z`,
all `success`: `47672285926` (publication-integrity), `47672286161` (admission-gate),
`47672285932` (axiom-operational-slice), `47672285930` (bsec-integrity),
`47672285995` (generation-acceptance), `47672285972` (probe-merge-queue),
`47672286013` (observer-manifest-consistency).

`trusted-writer-set.yml` still has no `merge_group` trigger, so no
`trusted-writer-set` merge_group run exists. The required-context promotion remains
step 6 work; this R1 merge did not depend on it.

## Local gate observation

Command: `bash tools/ci/verify_trusted_writer_set.sh` (WSL, at PR head).

```text
verify_trusted_writer_set: OK — .github/workflows/certificate-mint.yml is the declared trusted writer
verify_trusted_writer_set: OK — .github/workflows/admission-check.yml@81829f829af9ebc09b2d8396a93946f5850a26ef == trustedAdmissionWorkflowSha
verify_trusted_writer_set: NOTE — job-level contents:write holders observed without a declared trustedWriterJobs set (3; absolute closure requires trustedWriterJobs; --require-declared-jobs enables fixture mode)
  .github/workflows/admission-gate-v2.yml#mint-prepare
  .github/workflows/admission-gate-v2.yml#mint-publish
  .github/workflows/certificate-mint.yml#publish
verify_trusted_writer_set: PASS — contents:write holders == TrustedWriterSet = { .github/workflows/certificate-mint.yml@81829f829af9ebc09b2d8396a93946f5850a26ef }
```

## Post-merge state

- `config/trusted_writer_set.json` on `5baaa292...` contains `"trustedWriterJobs": []`.
- `trustedAdmissionWorkflowSha` is unchanged: `81829f829af9ebc09b2d8396a93946f5850a26ef`.
- `pathSetDigest` is unchanged: `axiom.trusted-checker-closure.path-set.v1:3eac53b8f46ff66a940694918b71efefc69a534a11be27f12a90525a03455076`.
- Ruleset `27097366`: six required contexts, `bypass_actors` 0.
- Ruleset `27525972`: one required context, `bypass_actors` 0.
- No epoch rotation, no ruleset PUT, no bypass actor was used.

## Non-effects

- The empty array grants zero per-job writer authority.
- R3 remains dormant (`declared.writerJobs.len > 0` is false).
- DEBT#557 stays open; #385 remains open for R3 and required-check promotion.

## Unknowns

- Exact queue enqueue time is not recorded; merge_group runs started at
  `2026-12-06T16:19:09Z` and the merge completed at `2026-12-06T16:24:48Z`.

## Erratum (2026-12-07)

- At `:28`, `47671595862` is the workflow run id, not the App check-run id. The App check-run id is `146151760401` (App `5795152`, conclusion `success`, head SHA `008a70d63d1ce376e95f9b5c6941b2ea0bba8f4a`), verified with `gh api repos/Archright/Axiom/check-runs/146151760401` and `gh pr checks 1069 --repo Archright/Axiom`.
- The statement at `:70-72` that `trusted-writer-set.yml` has no `merge_group` trigger was true at the R1 merge. PR #1073 (merge `fa9d3401`) later added the trigger; the observed merge-group run is `47678071339`. This does not alter the R1 observation.
