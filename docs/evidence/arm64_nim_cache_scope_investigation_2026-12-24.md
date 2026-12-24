# ARM64 nim A-layer cache scope investigation and seed fix (2026-12-24)

Date: 2026-12-24 (UTC). Repository: Archright/Axiom. All counts and timestamps
are taken from the GitHub Actions runs, jobs, cache REST API and job logs, not
estimates.

## 1. Symptom

After pull request 1542 landed the `nim` provisioning scope for
`candidate-build-arm` and `gateway-identity-gate` (see
`ci_epoch_record_nim_scope_deps_2026-12-24.md`), every ARM64
`candidate-build-arm` job cold-installed its Nim toolchain and saved an A-layer
cache entry, but the next ARM64 job still reported a miss. The ARM64 nim
A-layer key is
`axiom-a-nim-Linux-ARM64-nim2.2.10-1b5fcb595b3871bd-125767a321d6b28f-82f073afd6b7ce3c9f1afd7f005b7eb98971fe67`.

Observed on the merge groups of PR 1544, 1548, 1549, 1550 and 1551: the
`candidate-build-arm` job logs all show `AXIOM_CACHE_A_RESTORE: exact-hit=`
(empty), `AXIOM_CACHE_A_RESTORE: DISCARDED`, `nimble install -y --depsOnly`,
then `AXIOM_CACHE_A_SAVE: nim toolchain verified`, `lock-complete`, save
authority `authority=true scope=nim exact-hit=`, and
`Cache saved with key: axiom-a-nim-Linux-ARM64-nim2.2.10-...`.

## 2. Root cause

`GET /repos/Archright/Axiom/actions/caches?key=axiom-a-nim-Linux-ARM64-nim2.2.10-...`
on 2026-12-24 returned six entries for the key, all under ephemeral merge-queue
refs and none under `refs/heads/main`:

Each entry is listed with the queue reference name, its size in bytes, and the
creation time. The first entry belongs to the queue reference for pull request
1544 on base ecb61c39e: the stored payload is 47,285,788 bytes and it was
created at 07:13:19Z. The second entry is for pull request 1548 on base
51cdab8fc: the payload is 47,290,228 bytes and it was created at 07:50:00Z.
The third entry is for pull request 1549 on base 7d26a0317: the payload is
47,289,345 bytes and it was created at 08:50:57Z. The fourth entry is for pull
request 1550 on base c7e577a61: the payload is 47,288,848 bytes and it was
created at 09:27:07Z. The fifth entry is for pull request 1551 on base
4484f2518: the payload is 47,284,906 bytes and it was created at 09:55:36Z.
The sixth entry is for pull request 1552 on base 15d7d93b9: the payload is
47,284,802 bytes and it was created at 10:35:05Z.

GitHub cache restore scope is the current branch union the default branch (the
same contract documented in the `ci-cache-publisher.yml` header). Each
merge-group candidate runs under its own `gh-readonly-queue/main/pr-NNN-...`
ref, so an entry saved there by one candidate is not restorable by the next
candidate. The action's in-job save is therefore an orphan per candidate.

The same query for the x64 key
`axiom-a-nim-Linux-X64-nim2.2.10-8497f84b2b8334c4-f3590395c77ccf34-82f073afd6b7ce3c9f1afd7f005b7eb98971fe67`
returned three entries, including one under `refs/heads/main`:

- `refs/pull/1542/merge` 226,245,006 bytes, 05:21:55Z
- `refs/heads/gh-readonly-queue/main/pr-1542-288d213b9...` 247,142,723 bytes, 06:44:48Z
- `refs/heads/main` 208,496,753 bytes, created 06:56:21Z, last accessed 10:27:49Z

All five later `gateway-identity-gate` jobs restored the x64 key with
`AXIOM_CACHE_A_RESTORE: exact-hit=true`. That `refs/heads/main` entry was
written by the push-to-main `trusted-writer-set` run `51531030766`, job
`159257161605` (06:55:49Z to 06:56:25Z), which runs `setup-axiom-toolchain` with
`provision-scope: nim` and therefore incidentally seeded the x64 nim A-layer
from the main branch context.

The cache publisher workflow `ci-cache-publisher.yml` has a deliberately
structured default-branch A-layer seed job, `seed-toolchain` (x64, default
branch checkout): it seeded only `full` and `runtime` scopes. It had no `nim`
seed, and no arm64 seed job at all. The arm64 runners
(`vars.CI_RUNNER_MAP.arm64 = ubuntu-24.04-arm`) have no push-to-main job that
uses `provision-scope: nim`, and the A key binds `RUNNER_ARCH` and the
gcc/glibc fingerprints, so the arm64 key can only be derived on an arm64
runner. There was therefore no default-branch producer for the arm64 nim
A-layer, and the x64 nim seed depended on an incidental push-event save.

## 3. Fix: pull request 1553

Change: `.github/workflows/ci-cache-publisher.yml` only, commit `b0254a67f0bdb4d147e78b12e6dea3b8853694a7`
on `fix/ci-publisher-arm64-nim-seed`, one file changed, 57 insertions. No
change to `.github/actions/setup-axiom-toolchain/action.yml`, `TOOLCHAIN_PIN`,
required contexts, trust-surface paths, or the single cache-publisher writer
model.

- `seed-toolchain` (x64, default-branch tree) gains an explicit
  `provision-scope: nim` step (`id: a-seed-nim`, `continue-on-error: true`) and
  a `[seed-toolchain] nim: hit=... outcome=...` observation line.
- New job `seed-toolchain-arm64-nim`: `runs-on:
  vars.CI_RUNNER_MAP.arm64`, `timeout-minutes: 30`, `cache-mode: write`, job
  condition `workflow_run.conclusion == 'success' &&
  workflow_run.event == 'merge_group'` and the admission-gate-v2 path
  predicate; `actions/checkout` pinned to
  `with.ref: ${{ github.event.repository.default_branch }}` (the same
  exec-boundary contract as `seed-toolchain`, so the local action and
  `nimble install` run default-branch bytes); resolves the default-branch HEAD;
  runs `./.github/actions/setup-axiom-toolchain` with `provision-scope: nim`
  and `continue-on-error: true` (J3: cache failure never turns the publisher
  red); emits `[seed-toolchain-arm64]` observation lines.

Local validation parsed the workflow YAML file and found four jobs named
`publish`, `skip-report`, `seed-toolchain`, and `seed-toolchain-arm64-nim`.
The shell validator script `tools/ci/validate_workflow_shell.sh` reported PASS
for 311 run blocks and zero failures, with zero lane-guard violations, zero
required-context violations, and zero libpcre violations; this check includes
the publisher execution-boundary rule.

PR 1553 checks on head `b0254a67f`: all six required contexts success
(`admission-check` App 5795152 and 15368, `bsec-integrity`,
`generation-acceptance`, `publication-integrity`, `readiness-verdict`,
`verify-trusted-writer-set`). The PR-venue App check-run `159378015893`
completed `success` at 10:44:25Z with `trust_surface=PASS`, `touched=1`,
`manifest_touched=0`, `reasons=none`, `auto_admitted=false` (the changed
publisher workflow is not a trust-surface path), clean state, enqueued
2026-12-24T10:45:04Z. Merge group run `51568489145` admission-gate success
(created 10:45:23Z, updated 10:50:43Z; App check-run `159381037140` success
with `trust_surface=PASS`, `reasons=none`, `ledger=PASS`, `auto_admitted=false`).
Merged at 2026-12-24T10:50:59Z as merge commit
`7f3f76b34c9a3a531b05410b13acb054eb503d71`. No break-glass, no `--admin`, no
manual merge.

## 4. Post-merge acceptance (to be observed)

The merge-group admission-gate run that triggered the publisher for PR 1553
completed at 10:50:43Z, before the merge landed at 10:50:59Z, so its publisher
still used the pre-change workflow and did not run the arm64 seed job. The
first post-change observation points are therefore:

1. The first successful merge_group admission-gate completion after the merge:
   `ci-cache-publisher` `seed-toolchain-arm64-nim` logs
   `[seed-toolchain-arm64] nim: hit=... outcome=success`, and
   `actions/caches?key=axiom-a-nim-Linux-ARM64-nim2.2.10-...` shows an entry
   with `ref: refs/heads/main`.
2. The following source-changing merge group's `candidate-build-arm` job logs
   `AXIOM_CACHE_A_RESTORE: exact-hit=true`, `AXIOM_CACHE_A_VERIFY: OK ...`, and
   the save step is skipped; the arm64 `gateway-shard` jobs hit the same key.
3. No new orphan queue-ref entry for the arm key is created after a warm hit.

These observations are not claimed here until they are recorded; the current
state is that the fix has landed and the default-branch producer exists.
