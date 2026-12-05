# CI Epoch Record - merge-queue checkout and job timeout bounds (2026-12-05)

> **Nature**: AGENTS.md section 2.5 (CI Epoch Cutover Protocol) FREEZE / RECORD /
> ROLLBACK record for a workflow-only `ciGeneration` cutover that bounds checkout
> and job hangs in the five App-17 required workflows. The required context names,
> workflow paths, producers, rulesets, `ciEpochId`, production execution pin, and
> trust-surface manifest do not change.
> **Date**: 2026-12-05.
> **Work branch**: `workstream/ci-merge-queue-timeout-bound` (clone-first,
> AGENTS.md section 2.7).
> **Worktree**: `/home/wintr/axiom-timeout-bound` (WSL-native worktree; Linux
> Nim 2.2.10 is the pinned toolchain).
> **Decision binding**: AGENTS.md section 2.5, section 2.6;
> `docs/agents/ci_epoch_cutover.md`; `docs/spec/ci_critical_path_metric.md`;
> `docs/evidence/merge_wall_budget_2026-11-27.md`.

---

## 1. FREEZE (AGENTS.md section 2.5 step 1)

| Item | Value |
|---|---|
| freeze tag | `ci-frozen-2026-12-05-merge-queue-timeout-bound` - pushed to origin |
| tag object | `2414bb29539e645cd830fcd9054da183bdc12ebe` |
| peeled tag target | `ec48c642687f71533220007bcd07ea974cb7ee19` |
| freeze target commit = branch base | `ec48c642687f71533220007bcd07ea974cb7ee19` |
| remote readback | tag `2414bb29...`; peeled `ec48c642...` (`git ls-remote`) |
| frozen `axiom-operational-slice.yml` blob | `03f3782d959af0b1fab72a49b90db2f934ff2ab8` |
| frozen `publication-integrity.yml` blob | `9ab658c692b0addfc657699c18bf459f8c66d99f` |
| frozen `admission-gate-v2.yml` blob | `200756a424cc693a2a4f19a9b328130beeaad7ef` |
| frozen `generation-acceptance.yml` blob | `6c6ee064ebd5d7f3250a77f8a2494ce549d2a06c` |
| frozen `bsec-integrity.yml` blob | `b079841e45598fd03094b121b02bbd315b7274a9` |
| frozen `admission-check.yml` blob = production pin | `29a99e9aa8017e43485082ed5e85384906c1ac58` |
| frozen `epoch_manifest.json` blob | `23bd9b94bb94be9f2a0cc8037c6e89c62c08b067` |
| frozen `trusted_writer_set.json` blob | `9ed596f9abb68e42688e345ea681c6fb95206304` |
| frozen `merge_admission.json` blob | `c4c647b74577d10f8491994e7b032b5781574f6f` |
| rollback basis | the frozen workflow blobs above; a rollback restores exactly these contents |

The freeze target is the branch base because this change is a native MERGE whose
first parent is live `main` at merge time. The five changed workflows are on the
App-17 trust surface (`config/policy/trust_surface_manifest.json`), so the
normal external admission check compares blobs and denies the PR; landing uses
the audited break-glass lane with a per-PR human approval (MUST-T2a).

## 2. RECORD (step 2)

### 2.1 Change summary

| Surface | Change |
|---|---|
| `.github/workflows/axiom-operational-slice.yml` | jobs 60 -> 20 min at the producer, `static-gates`, and `readiness-payload`; `readiness-verdict` 60 -> 10 min; 3 checkout steps bounded at 6 min |
| `.github/workflows/publication-integrity.yml` | `license-scan-shards` and `license-scan` 45 -> 30 min; 9 checkout steps bounded at 6 min |
| `.github/workflows/admission-gate-v2.yml` | `closure-deriver` 30 -> 20 min; its direct checkout bounded at 6 min |
| `.github/workflows/generation-acceptance.yml` | job 30 -> 15 min; 2 checkout steps bounded at 6 min |
| `.github/workflows/bsec-integrity.yml` | job stays 10 min; 3 checkout steps bounded at 6 min |

Total: 8 job timeout reductions and 18 checkout step bounds. The change does not
touch concurrency keys, `cancel-in-progress`, job DAG edges, required-check
names, the admission App, artifacts, caches, or the merge-queue configuration.

### 2.2 Authority invariant - what does not change

| Element | State |
|---|---|
| Required context count | 6 - no context added or removed |
| Required context set | `admission-check`, `bsec-integrity`, `generation-acceptance`, `axiom-operational-slice`, `publication-integrity`, `readiness-verdict` |
| Producers | `admission-check` = App `5795152`; the other five = GitHub Actions `15368` |
| Workflow paths / job IDs | unchanged (the five files above) |
| Ruleset `27097366` (`main`) | active; `MERGE` / `ALLGREEN`; `max_entries_to_build: 1`; `max_entries_to_merge: 1`; `check_response_timeout_minutes: 120`; `bypass_actors: []` |
| Ruleset `27525972` (`main-admission`) | active; one required context `admission-check`; `bypass_actors: []` |
| `ciEpochId` / production pin | unchanged - `N+19` / `29a99e9aa8017e43485082ed5e85384906c1ac58` |
| Trust-surface manifest | unchanged - 16 paths |

The timeout values are execution-adapter bounds, not a trust-fact change. The
external App still reads the base blobs and still denies a merge-group candidate
whose required workflow blob differs from the base.

### 2.3 Live pre-change readback (2026-12-05)

| Item | Value |
|---|---|
| live `main` | `ec48c642687f71533220007bcd07ea974cb7ee19` |
| open PRs | none at the time of readback |
| ruleset `27097366` contexts | the 6 contexts above with integration IDs `5795152` and `15368` |
| ruleset `27097366` bypass | `[]` |
| ruleset `27525972` bypass | `[]` |
| freeze tag remote readback | tag `2414bb29539e645cd830fcd9054da183bdc12ebe`; peeled `ec48c642687f71533220007bcd07ea974cb7ee19` |

Both rulesets had no standing bypass at the snapshot. The audited break-glass
lane will add a temporary `pull_request` bypass only after a human writes the
per-PR MUST-T2a approval naming the exact PR and head, and will restore the
pre-change body in a `finally` path.

### 2.4 Baseline observation

- The target failure is a direct checkout hang in a required workflow:
  PR #1030 run `47341373939`, `static-gates` checkout `in_progress` from
  13:11:48 to 14:10:48 UTC = **59m01s**. The job has a 60-minute bound, so the
  checkout consumed the entire job and held the queue slot. The replacement
  generation succeeded in 13:31:30-13:36:53 and merged at 13:39:21.
- Live sample of 241 checkout steps on `merge_group` runs: average 2.43s,
  maximum 10s, none at or above 60s. A 6-minute step bound is therefore far
  above the normal distribution while still bounding the 59-minute tail.
- A separate 307s (5m07s) checkout stall was observed in run `45863436934`,
  `admission-gate / attest / build-base-artifacts`, step `[build] Checkout B
  only`. That checkout belongs to a `uses:` callee, not to one of the five
  edited workflow files. It is evidence of the platform checkout tail and is a
  separate follow-up; the 6-minute edits do not claim to bound callee steps.
- Queue-slot symptoms: PR #1029 required a manual rearm at **15m46s**; PR #1032
  waited **354s** in queue. The merge-wall measurement records p50 walls of
  351s (`admission-gate`), 307s (`axiom-operational-slice`), and 268s
  (`publication-integrity`).

### 2.5 Scope boundary

- In scope: the five App-17 required workflows above.
- Out of scope: `observation.yml` and `probe-merge-queue.yml` (not on App-17);
  their 6-minute checkout bounds are a separate normal PR.
- Out of scope: callee checkout steps in `admission-check.yml` and
  `certificate-mint.yml`; their job/step timeouts remain unchanged.
- Out of scope: concurrency keys, cancellation semantics, queue parallelism,
  plan capacity, ADR-0032, and any trust-surface or pin rotation.

### 2.6 Acceptance metric (defined here, not yet measured)

- `checkoutSeconds` = checkout step `completed_at - started_at` from the GitHub
  jobs/steps API.
- `jobSpanSeconds` = job `completed_at - started_at` from the GitHub jobs API.
- `wallSeconds` keeps the canonical definition in
  `docs/spec/ci_critical_path_metric.md` section 2.1; this record does not
  redefine it.
- n=1-2 smoke: all six required contexts green, native MERGE, two parents
  (`parent1` = live base, `parent2` = PR head), and the post-merge `main` run
  green. No in-scope checkout above 360s; no in-scope job above its new bound.
- n>=5 decision: report max and median `checkoutSeconds`, `jobSpanSeconds`,
  `wallSeconds`, and queue wait for the new generation. p95 is `INCOMPLETE`
  below n=20.
- n>=20 SLO: report p95 `checkoutSeconds`, `jobSpanSeconds`, and `wallSeconds`.
  No SLO claim is made at n>=5.
- A run is a failure of the bound if any in-scope job's `jobSpanSeconds` exceeds
  its new timeout or any in-scope `checkoutSeconds` exceeds 360s.

### 2.7 Rollback (step 3)

1. A per-PR human delegation comment is recorded before any privileged command
   runs (MUST-T2a). A blanket or standing delegation is void.
2. Create a revert branch from live `main` and revert the gate merge commit with
   `git revert -m 1 <merge>`.
3. Land the revert through the same audited break-glass lane as the original
   PR (the workflow blobs differ from the frozen blobs, so the external App
   denies the normal queue path). No `ciEpochId`, production pin, or
   trust-surface rotation is required.
4. The freeze tag and the five frozen workflow blobs above are the rollback
   basis. No pre-authorized script performs the break-glass.

## 3. LANDING RECORD (append-only; to be completed after merge)

The following fields are intentionally pending at freeze time and will be
appended after the audited merge and the observation windows.

- The pull request number is pending.
- The pull request head commit is pending.
- The native merge commit is pending.
- The merge-group run identifiers are pending.
- The post-merge main run is pending.
- The one-to-two-run smoke observations are pending.
- The five-run decision sample is pending.
- The twenty-run SLO sample is pending.
- The bypass ledger entry is pending.
