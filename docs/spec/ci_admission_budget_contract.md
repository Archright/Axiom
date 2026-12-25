# CI admission budget contract — bounding the marginal cost of adding verification

> **Status**: Normative (v1, 2026-11-26). Answers one question: *can verification capability keep growing without the merge wall growing with it?* This contract defines **placement and admission rules for new verification**. It introduces no new verdict, gate tool, check, required context, or measurement; R2/R3 are enforced as predicates inside the already-required `validate_workflow_shell.sh` (§9.2), which is form (a) — a step in an already-provisioned job.
> **Bounded quantity**: `T_admission` (merge-queue entry → merged) over `merge_group` candidates, as defined by the frozen metric contract.
> **Measurement authority**: [ci_critical_path_metric.md](ci_critical_path_metric.md) (frozen v2, 2026-11-24). This document redefines **none** of its quantities; every term in §2 is inherited verbatim.
> **Required-context authority**: `config/policy/merge_admission.json` (v1.29.0 — six required contexts: five `requiredValidations` jobs plus the `admission-check` verdict published through `requiredWorkflowDetection.verdictJob`). This contract does not amend it.
> **Creates no new verdict** — same discipline as [evidence_capsule_contract.md](evidence_capsule_contract.md) §1.2. Rules here constrain *where* a verification may run; they never decide *whether* a change is admissible.
> **Protection grade**: this document belongs to neither the trust surface manifest, `trustSurface`, nor the checker closure — a revision requires no trust rotation. R2 (banned trigger filters) and R3 (required-job `if:`) are machine-enforced by `tools/ci/validate_workflow_shell.sh` since §9.2; R1 and R2's allow-list coverage are review-enforced and labelled as such at their rule.
> **Amendment (v1.1, 2026-11-27)**: closes an asymmetry in R1 -- form (b) required a measured headroom and form (a) required none, while a step added to the pole costs its full duration just the same. Adds R1(a) as a declaration requirement, one measured case to section 1, and one row each to section 6 and section 8. No verdict, gate, check, context, or configuration is added; R5 and the seven required contexts are unchanged (historical — superseded by the 2026-12-04 erratum below: current count is six); this document remains outside the trust surface, so no rotation is required.
> **Erratum (2026-12-04)**: current required-context count is six — five `requiredValidations` plus `admission-check` (`config/policy/merge_admission.json` v1.27.0). The 7-context references in the v1.1 amendment are historical; the rules, formulas, and budget thresholds are unchanged.
> **Erratum (2026-12-15)**: the count is **seven** — six `requiredValidations` plus `admission-check` (`config/policy/merge_admission.json` v1.28.2; `verify-trusted-writer-set` was promoted on 2026-12-08). The erratum above is historical.
> **Erratum (2026-12-24)**: the count is **six** — five `requiredValidations` plus `admission-check` (`config/policy/merge_admission.json` v1.29.0; the 2026-12-23 Phase F consolidation removal of the duplicate `axiom-operational-slice` context keeps its producer job as a direct, positively asserted `needs:` dependency of `readiness-verdict`; ruleset 27097366 PUT 2026-12-24T06:23:16+09:00). The seven-context erratum above is historical; the rules, formulas, and budget thresholds are unchanged.

---

## §1. The defect this contract bounds

Verification capability in this repository has grown every week and is expected to keep
growing. The merge wall must not grow with it. Those two statements are only compatible if
the marginal wall-clock cost of a new verification is **bounded by something other than the
total number of verifiers**.

They are compatible, because the merge wall is not a sum over verifiers. It is a **maximum
over required contexts**, and the six required workflows that carry those contexts already
have unequal completion times. A new verification that runs inside a workflow which finishes
before the slowest one costs the wall **nothing**; a new verification that runs on the
slowest one costs its full duration. The repository has measured both cases:

- `publication-integrity` grew to six landing dimensions while remaining the last finisher in
  **zero** observed cycles; its slack was 139 s (#415) and 208 s (#416).
  Authority: `docs/evidence/ci_admission_measurement_2026-11-24.md` §"The correction does not
  rescue #421".
- `axiom-operational-slice` → `readiness-verdict` was a two-job serial chain in one workflow,
  and it was the last finisher in **4 of 5** observed cycles.
  Authority: same document, §"Post-landing re-measurement on canonical main (n=5)".
  That chain became three-stage on 2026-11-28 (`readiness-payload` inserted) and the readiness
  decision suite left the payload on 2026-12-15 (`readiness-tests` sibling lane — §9.1).

- A **step** inside the workflow that is already the pole costs its full duration on
  `T_admission` and is invisible to both cases above. On 2026-11-27, `#535` added
  `Enforce the declared static gate set (GATES_FAST + GATES_STATIC)` as one step of the
  already-provisioned `axiom-operational-slice` producer job. Measured step spans were 78 s,
  110 s and 132 s; the producer job moved from 114 s to 197-265 s; the merge-group wall moved
  from 285 s to 373-433 s. The pole changed owner over the same boundary: `admission-gate` was
  the last required finisher in 45 of 47 pre-change merge groups, and
  `axiom-operational-slice` was the last finisher in 4 of 4 post-change ones.
  Authority: `docs/evidence/merge_queue_build_serialization_2026-11-27.md` section 10.

The contract therefore does not budget *compute*. It budgets **placement**.

This is not a new invention here. ADR-0017 and ADR-0019 already define an incremental
verification engine over work units W1–W11 with a provable-skip rule, and an impact-closure
selector implementing it survives — but it runs in **shadow mode**, writing a report and
executing no gate (`tools/ci/IMPACT_CLOSURE.md`). This contract constrains the part that
selector does not touch: **where new verification may be placed on the required path**. It
forbids (§4 R2/R3) exactly the two workflow-level constructs that would turn a sound selector
into a deadlock or a silent pass, and it requires any reuse to stay inside an always-running
adjudicator emitting an explicit per-unit basis.

## §2. Inherited quantities (no redefinition)

All terms below are used exactly as their owner defines them. A statement that mixes two of
them is invalid by construction.

| term | definition | owner |
|---|---|---|
| `T_admission` | queue entry → merged, per candidate | `docs/evidence/ci_admission_measurement_2026-11-24.md` §"What was measured" |
| `T_queue`, `T_verify`, `T_publication`, `T_merge` | the four non-overlapping phases of `T_admission`; `T_exec = T_verify + T_publication` is **not** a fifth phase | same |
| `wallSeconds` | per-workflow span over a terminal attempt | [ci_critical_path_metric.md](ci_critical_path_metric.md) §2.1 |
| `wall` / `floor` / `ceiling` / `headroom` / `recoverable` | 8-run cohort max, slowest other required workflow, `wall − floor`, gap between 1st and 2nd required finisher, `wall − max(agCF after change, floor)` | `data/ci_optimization/admission_latency_2026-11-24/slack_reconciliation.md` §1 |
| `provisioningFamilySeconds` | sum of `setup-axiom-toolchain` spans in a run | `data/ci_optimization/ci_provisioning_decomposition_2026-11-20/summary.json` |

**Hard rule (inherited, not restated as new)**: `wallSeconds` values from different workflows
are never added or max-folded into an admission wall (metric §2.1). A per-job step span is not
an edge cost (metric §6).

## §3. Two laws

**L-W (maximum, not sum).** `T_admission` is bounded below by the slowest required context.
Work on a context that is not the slowest recovers `min(internal saving, headroom)`, which is
**0** whenever `headroom = 0`. Measured: admission-gate-scoped work had a ceiling of 0 s in
**2 of 10** runs (`slack_reconciliation.md` §2).

**L-M (fixed provisioning dominates the marginal cost).** The cost of adding a verification is
not its verification work; it is the fixed per-job provisioning needed to run it.
Measured: the provisioning composite accounted for **84 %** of `runnerSeconds` on run
`44521587339` (1080 s / 1286 s), and `install_extract` was **899.5 s of 1076.6 s** of that
composite. Cohort-level, the provisioning family was **2574 s of 4669 step-seconds (55.1 %)**
over 5 runs (`data/ci_optimization/ci_critical_path_baseline_2026-11-20/summary.json:145-147`). An A-layer restore costs **~28 s even on an exact key hit**.

Consequence, and the whole point of this contract: **"new verification = new job" is the path
by which CI time accumulates**, not "new verification = new checks". Adding a step to an
already-provisioned job costs approximately its work; adding a job costs provisioning + work.

## §4. Placement rules (normative)

**R1 — Venue admission.** A new verification may be added only in one of these forms:

| form | condition |
|---|---|
| (a) step inside an already-provisioned job | preferred; cost ≈ work |
| (b) job in a required workflow | the workflow's **measured** headroom must be ≥ the job's measured p50 |
| (c) off-chain venue (`schedule`, `push@main`, `workflow_dispatch`) | always admissible; cost is not on `T_admission` |
| (d) coverage plane (`tests/gateway_coverage/`, not consumed by CI gates) | always admissible; see `ci/checker.mk` LANDING_POLICY / coverage split |

**R1(a) headroom declaration.** Form (a) is preferred only while it is off the pole. When the
host job belongs to the workflow that was the last required finisher in the most recent
recorded cohort, form (a) costs its full step duration on `T_admission`, exactly as a new job
would, so the declaration of form (b) applies unchanged: the change must state the host
workflow's measured headroom and the step's measured p50, per metric section 1.2. Without both
numbers the admission is **not made**.

`#535` is the case that required this clause. It was a compliant form-(a) change under R1 as
originally written, because form (a) carried no headroom condition, and it still moved the wall
by 78-132 s. The escape from a breached ceiling (section 6) is meant to be growth *off* the
critical chain; form (a) is off the chain only when its host job is not the pole, and nothing
in R1 tested that.

Enforcement locus: review only, covered by the annotation already on R1 in the protection-grade
line above. A machine rule would need a second configuration recording which workflow is the
current pole, which R2 forbids as a second configuration and R5 would make a second authority.
The residual failure mode is a declared headroom number that is wrong, which is visible in the
same PR body that carries it: never a silent pass, and never a merge-verdict input (section 5.3).

A form-(b) admission requires a recorded measurement of the added job's p50 and of the target
workflow's headroom, per metric §1.2 (`n≥5` to decide). Without both numbers the admission is
**not made** — absence of measurement is not evidence of headroom.

**R2 — A required workflow must not be filterable away from a merge candidate.** For every
workflow that publishes a required context:

| trigger key | verdict | enforced by | why |
|---|---|---|---|
| `paths`, `paths-ignore` (either venue) | **FAIL** | `validate_workflow_shell.sh` (R2) | no admissible use on a required context |
| `branches-ignore` (either venue) | **FAIL** | `validate_workflow_shell.sh` (R2) | a deny-list can exclude the trunk |
| `pull_request.branches` allow-list | **admissible iff it covers the trunk** | **review only** (locus, below) | measured present use: `bsec-integrity.yml` declares `branches: [main]`. A literal "no `branches` key" rule would red the tree today and is therefore wrong |
| `merge_group.branches` | **admissible iff it equals the trunk** | **review only** (locus, below) | the queue only carries trunk candidates |

The failure mode is a deadlock, not a silent pass: GitHub leaves the associated checks in
**"Pending"** when a filter skips the run, and a pull request requiring those checks is
**blocked from merging**
(https://docs.github.com/en/actions/how-tos/manage-workflow-runs/skip-workflow-runs). A
diff-scoped required workflow costs queue time; it saves none. The trunk set must be read from
the required-context policy, not from a second configuration.

**R2 locus — what the gate does not decide.** The policy records no trunk branch, and
introducing one (or a second configuration) is exactly what this rule forbids, so allow-list
*coverage* is **review-enforced, not machine-decided**. That is stated rather than faked
because the residual failure mode is the same visible **Pending** deadlock as the two banned
keys — never a silent pass. The two banned keys have no legitimate use on a required workflow
at all, which is why they can be banned unconditionally without a trunk.

**R3 — No skip-as-success on a required check.** A **required job** — the job id the policy
names, not every job in the workflow — MUST NOT be conditionally skippable. The admissible
`jobs.<id>.if` values are exactly: **absent**, `always()`, `!cancelled()`, or a `&&`-conjunction
of those. Anything else, including `always() && inputs.stage == 'attest'`, is **FAIL**, because
a job skipped by `jobs.<id>.if` reports its status as **"Success"** and does not block merging
even when it is a required check
(https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-jobs-with-conditions).
**Absent is admissible only for a job that declares no `needs:`** - an absent `if:` on a job
with dependencies is the implicit `success()` gate, so the job is skipped whenever a dependency
fails or is skipped, and the skipped required check reports the same **"Success"**. A required
job carrying a non-empty `needs:` MUST therefore pin `always()` or `!cancelled()`; the second
route to the same silent pass is not a separate rule, it is the dependency-driven half of this
one (docs/adr/0036-generation-promotion-acceptance.md MUST#3, "an upstream dependency that
skips", docs/design/workflow_parse_poison_lint_wiring_design_2026-10-14.md section 4).
Venue selection is decided **inside** the job from `github.event_name`, never by skipping it.
Enforced by `validate_workflow_shell.sh` (R3), keyed by the **(workflowPath, job) pair** — never
by job name, which would false-fail the non-required callee job of the same name in
`admission-check.yml`, and never by workflow, because sub-jobs (`go-critical-rollup`, the attest
lanes) are legitimately conditional.

Reuse and scoping are still permitted in principle, but only inside an always-running
adjudicator that emits an **explicit per-unit basis** (`EXECUTED | REUSED`), and a skipped
lane MUST fail the rollup. The current admission lane does not reuse: it always executes
fresh and emits `PASS — EXECUTED N/N`, and `go-critical-rollup` fails closed on a skipped or
cancelled lane. The same prohibition is stated for the publication venue as the
"skipped-job = success" platform trap.

**R4 — Cache is acceleration, never evidence.** Verification-result reuse requires the
existing evidence ledger, not a build cache. `src/verification/evidence_ledger.nim` states the
rule ("cache is acceleration, never evidence"), and `admission-check.yml` records it at the
B cache carrier. The GitHub Actions cache is additionally unsuitable as an evidence store on
its own terms: 10 GB per repository default, entries evicted after 7 days without access, a
pull-request cache is created for the merge ref and is restorable **only by re-runs of that same
pull request** — never by the base branch or by another pull request targeting it — and restored
content must be treated as **untrusted input**. (A PR run *can* restore a default-branch cache;
that is what makes the toolchain cache work, and it is also why evidence reuse must not ride it:
the direction of trust is wrong.)
(https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching)

**R5 — No second authority.** This contract adds no verdict producer, no check, and no
required context. The required set stays exactly the 6 contexts declared in
`config/policy/merge_admission.json` — five `requiredValidations` entries plus the
`admission-check` verdict job. Per-output authority is unchanged: GitHub owns merge
admission, and a missing or unverifiable fact is `UNKNOWN`/`FAIL`, never `PASS`
(`docs/spec/merge_admission_controller.md` §2 "missing ≠ valid empty").

## §5. Budget

**§5.1 SLO of record — unchanged.** The merge wall SLO of record is **480 s (8 min) P95**, and
it is **policy, not a constitutional invariant**
(`docs/evidence/ci_wall_clock_optimization_acceptance_2026-10-07.md` §"The 8-minute P95 is a
policy SLO"). This contract does not replace it, loosen it, or attach a new optimization claim
to it. It was already breached **on its own cohort** — registered baseline p50 923 s and live
p50 1000 s (n=101) against a 480 s *p95* ceiling
(`docs/evidence/p95_attribution_2026-10-16.md:14`). That cohort is a different quantity from
the `T_admission` samples in §5.2 and the two must not be compared as one series.

**§5.2 Admission ceiling — 600 s, and it is not an SLO.** An operator-declared ceiling of
**600 s** on `T_admission` p50 governs **whether new verification may be admitted to the merge
path**. It is deliberately above the SLO of record: breaching the ceiling blocks *growth*;
breaching the SLO is a policy matter with an owner. The ceiling is stated as a count of
seconds for human communication only — see §5.3 for why it can never be a verdict input.

**§5.3 The ceiling is never a verdict input.** Hardware-dependent wall clock must not flip
`PASS`/`FAIL`/`UNKNOWN`: `docs/spec/productization_contract.md:177` states this for the
readiness axis, and the same reasoning applies here — the repository has measured a
**1.4–1.5×** spread between runner VMs on identical work. A seconds-based budget may therefore
produce an **observation** (`OVER_BUDGET`) and a **growth block**, but never a merge verdict.
This is the reason this contract adds no gate: a wall-clock gate would be a hardware-dependent
verdict authority.

**§5.4 The admission test is relative, not absolute.** A candidate verifier is admissible only
if a paired pre/post measurement shows **no increase** in `T_admission` p50 beyond the
measurement noise floor, on the cohort defined by metric §1.2 (`n≥20` for a claim). Comparing
against an absolute number is forbidden, because the three quantities in circulation
(`wallSeconds`, `wall`, `T_admission`) are different objects with different cohorts.

**§5.5 Build concurrency times per-batch peak concurrency must fit the concurrent job slots.**
The invariant is arithmetic, not statistical:

    build concurrency x per-batch peak concurrency <= concurrent job slots

`build concurrency` is the merge queue's "Build concurrency" parameter, the number of
concurrently dispatched `merge_group` webhooks, 1..100
(https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue).
`per-batch peak concurrency` is the maximum number of simultaneously running jobs inside one
batch, read from the job spans of a single `merge_group` dispatch. `concurrent job slots` is
the plan's concurrent-job limit; on Free it is 20, and a job beyond the limit does not fail, it
queues (https://docs.github.com/en/actions/reference/limits). This is an **admission condition
on the slot budget**, not a verdict: §5.3 applies to it unchanged, so the product can produce an
observation and a growth block, never a merge verdict. It adds no gate, check, or required
context (R5).

Measured at the time of writing: `1 x 19 = 19 <= 20`. Exactly one slot is spare.

**Re-measured 2026-12-15 (post-`readiness-tests` landing): `1 x 20 = 20 <= 20`.** The measured
per-batch peak is now **20**, so **no slot is spare**. The same 20 was already reached by the
pre-change batch (`3f49b038`), so the sibling lane did not raise the peak; it consumed the last
spare slot. Queue wait stayed at 1-3 s on both batches (`created_at -> started_at` of every job
in the `merge_group` runs of the batches `3f49b038` and `0c3f29c5`), so the product is at its
ceiling but not yet in the queueing regime. Any further job that overlaps the peak will queue.

**The margin is one job, which is why this clause exists.** Raising build concurrency to `2`
makes the product `38` against `20`. Adding one new job that overlaps the peak makes it exactly
`20`, with nothing spare. The first violates the product outright; the second consumes the last
slot, after which any further overlap queues instead of running. Both leave the "no slot
contention" regime for the overlapping one, whose measured `wallSeconds` was p50 `536.5 s` and
p95 `944.1 s` over `n=32`
(`data/ci_optimization/merge_queue_concurrency_2026-11-21_after_n10/summary.json`
`statistics.wallSeconds.p50` / `.p95`; success stratum `statistics.strata.success.wallSeconds`
p50 `479.5 s` / p95 `669.8 s`; `statistics.queuedSecondsSum.p50` `291 s`). The 600 s ceiling of
§5.2 is therefore governed by this product, not by the number of verifications.
The 2026-12-15 re-measurement above is the second case realised: the product is exactly `20`.

**Wall clock is a maximum over the critical path, never a sum over verifiers.** The six-stage
serial chain measured today is `build-base-artifacts 49 s -> go-critical-lane shard 121 s ->
attest/admission-check 76 s -> mint-prepare 15 s -> mint-publish 57 s -> admission-check 4 s`,
plus `13 s` of scheduling gaps, for `336 s`. That chain, not the job count, is what a new
verification must not lengthen: a stage added inside a sharded or slack-bearing stage costs
nothing on the wall, and a stage added in series costs its full duration.

**The pole is content-dependent: the chain above is one instance, not the shape of the
pipeline.** On the same merge queue on the same day, a docs-only batch (PR #568, merge
`3ce5a79f`) had a batch wall of `346 s` with `admission-gate` as the last finisher, while a
code batch (PR #569, merge `7090fc1f`) had `568 s` with `axiom-operational-slice` as the last
finisher, on the serial chain `axiom-operational-slice 259 s -> readiness-payload 274 s ->
readiness-verdict 11 s` plus `24 s` of scheduling gaps; the `admission-gate` chain in that
batch was `371 s` and not the binding path. A verification added to that serial chain costs its
full duration, while `static-gates` carried `322 s` of slack on the parallel branch. That is a
measurement under §5.3, so it produces an observation and never a merge verdict, and it adds no
gate, check, or required context.

## §6. Overrun semantics

| observation | meaning | what it does | what it does not do |
|---|---|---|---|
| `T_admission` p50 > 600 s | the ceiling is breached | blocks **form-(b)** admission of new verification until a measured reduction lands | does not fail a merge; does not demote a verification to nightly |
| a step is added to a required job that is the pole | the wall grows by the step's own duration | requires a declared headroom and step p50 (R1(a)); blocks form-(a) admission onto the pole while the ceiling is breached | does not fail a merge; does not move the step to an off-chain venue by itself |
| a required workflow is the last finisher | this workflow defines the wall | moves the wall only by shortening it | does not authorize skipping its checks |
| a verifier has no recorded measurement | unknown, not zero | blocks form-(b) admission | is not read as "fits in slack" |

At the time of writing the measured p50 is **639 s** (n=5) and **718 s** max, so the ceiling is
**already breached**. Under this contract, no new form-(b) verifier is admissible until the
Phase 2 reduction lands. Forms (a), (c), and (d) remain open — which is the whole point: the
capability can keep growing off the critical chain immediately.

## §7. Forbidden

- Diff-scoped skip sets for a required context (R2, R3). The repository already refuses
  automatic affected-test selection as nondeterministic (`Makefile:1515`).
- Any new hash scheme, evidence CAS, or planner. `docs/spec/verification_dag_contract.md:19`
  lists "building a zero-base planner/CAS anew" as a **non-goal**, and `:125` forbids starting
  frontier reuse before Phase 4 closure. Existing reuse surfaces (the process-local
  evidence ledger, the judgment validator library, gate memo) are consumed, not
  re-derived.
- `ciGeneration` (the CI cutover generation number) as an identity input. Existing identity
  wires purge it by contract.
- Treating a cache hit, a workflow conclusion, or a timing metric as evidence.

## §8. Evidence basis

| claim | source |
|---|---|
| `T_admission` p50 639 s / p90 694.8 s / max 718 s; `T_verify` = 94 % | `docs/evidence/ci_admission_measurement_2026-11-24.md` |
| `readiness-verdict` last finisher 4/5; `publication-integrity` never last | same |
| step inside the pole: 78-132 s step, 285 s -> 373-433 s wall; pole 45/47 admission-gate -> 4/4 opslice | `docs/evidence/merge_queue_build_serialization_2026-11-27.md` section 10 |
| `wall` mean 513 s, floor 85 % of wall, ceiling 0 s in 2/10 | `data/ci_optimization/admission_latency_2026-11-24/slack_reconciliation.md` |
| provisioning = 84 % of `runnerSeconds`; `install_extract` 899.5/1076.6 s | `data/ci_optimization/ci_provisioning_decomposition_2026-11-20/summary.json` |
| lane rebalance rejected; ~110 s fixed per lane; 2–4 s max gain | `data/ci_optimization/vs_ci_01_lane_rebalance_decision_2026-11-22.json` |
| 480 s P95 is policy, not invariant | `docs/evidence/ci_wall_clock_optimization_acceptance_2026-10-07.md` |
| skipped job reports Success; path filter leaves Pending | GitHub Actions documentation (URLs in R2/R3) |
| undeclared inputs make incremental builds incorrect; a bad shared-cache entry poisons everyone | Bazel `docs/sandboxing` |

## §9. Follow-ups (not part of this contract)

1. **Phase 2 — the serial slice chain.** Of the measured **114 s / 21.4 %** of the #415 chain,
   **54.1 s** is two `libpcre3` install steps that a six-tier supply ladder already in the tree
   is expected to remove, and **no run of that ladder has ever been observed**. The first action
   is therefore an **acceptance measurement**, not new provisioning code — the falsifiable
   predictions and the epoch-cutover step list are already recorded in
   `data/ci_optimization/admission_latency_2026-11-24/toolchain_ledger.md`. Remaining residuals
   after that: `provision-scope: nim` on the second job (~18–23 s, but a **two-generation**
   change because a scope switch invalidates the B key and needs a seeded lane), and
   parallelizing the readiness decision test suite (**LANDED 2026-12-15** — the 143-166 s suite
   now runs in the parallel sibling `readiness-tests` lane with an explicit fail-closed
   positive-equality assertion in `readiness-verdict`; the measured batch wall moved
   393 s -> 377 s and the operational-slice chain 390 s -> 299 s on the two sampled batches).
   **Forbidden here**: merging the two jobs — it deletes the `readiness-verdict` context and
   trips the 7-tuple producer closure, i.e. it removes a verification; and a container image —
   the runner is a hosted VM resolved through `vars.CI_RUNNER_MAP`, so there is no image to bake.
   Both files are trust-surface entries; this is an architect/rotation change.

   **Erratum (2026-12-15, same day): the remaining producer serial steps moved to the
   same lane.** Four independent checks were still producer steps: VS-0
   (`tests/ci/test_vs0_admission_aggregate_fail_closed.nim`, 5 s), the L4
   observation-reuse reader (`tests/ci/test_landing_observe_acceptance.nim`, 3 s),
   G2 (`make verify-contract-unit`, 33 s), and the VKD recovery unit leg
   (`tests/cli/test_vkd_recover.nim`, 31 s) — 72 s of producer serial time on
   `merge_group` run 49490294420. None of them consumes a producer artifact, so
   all four now run in `readiness-tests` beside the decision suite, and
   `readiness-verdict` asserts that job by the same positive equality. The
   producer keeps only the steps that genuinely depend on the E2E run: prove,
   the provenance manifest, the determinism ratchet, the fresh full-scope
   verdict (it consumes `build/tmp/r5_failure/*` and
   `logs/verify_contract_e2e_failure_observation.json`), the certificate alias,
   and PR-E2.

   **Erratum (2026-12-25): the determinism ratchet and PR-E2 moved to the
   `static-gates` lane.** Both ran after the E2E run and neither consumed a
   producer artifact. On pull_request run 51748756564 the determinism ratchet
   took 31 s and PR-E2 took 24 s (producer 289 s, readiness-payload 100 s,
   readiness-verdict 4 s: the producer chain was the venue pole); on run
   51735155540 they took 41 s and 32 s (producer 356 s, payload 106 s). They now
   run at the end of the `static-gates` sibling lane, after its declared static
   gate set and a lane-local `lake build ircheck`, and `readiness-verdict`
   already asserts that lane's result by positive equality. The
   required-context set and the workflow triggers are unchanged. PR-E2's
   records upload from that lane as `axiom-operational-slice-pr-e2-evidence`;
   the producer evidence artifact no longer lists them, and no consumer of
   `axiom-operational-slice-evidence` required them. The producer keeps prove,
   the provenance manifest, the fresh full-scope verdict, and the
   certificate/journal aliases. The gain is bounded by the runner-up lane and
   by venue: a pull_request wall drops by the removed serial tail only when
   the producer chain is the pole (scoped `func-first-oracle` 222-295 s on the
   sampled runs); merge_group remains policed by `admission-gate` (445 s), and
   push(main) remains policed by the full-tree `func-first-oracle` (602 s). A
   pull_request that itself edits this workflow takes the full-tree
   `func-first-oracle` fallback (`global-config-or-gate-change`), so the gain
   is observed on subsequent scoped pull requests.

   The measured effect is bounded by the runner-up lane, not by the 72 s. Across
   the **18** distinct `merge_group` head SHAs available (2026-12-14T15:21Z ..
   2026-12-15T07:41Z) the pole alternates between `axiom-operational-slice` and
   `admission-gate`; the wall p50 is **406 s** and a fixed -72 s projection
   (applied to the slice chain only, then re-taken as a max over workflows) gives
   **350 s**, a median gain of **38 s** and a **zero** gain in 5 of 18 batches
   where `admission-gate` alone ran 552-681 s. So this change is a real but
   partial reduction, and `admission-gate` is now the next binding candidate
   (its floor is ~311-320 s). No claim of a fixed bottleneck follows from this
   table; §5.4 forbids one below n>=20.
2. **Phase 3 — mechanical enforcement of R2/R3: LANDED in this tree.** Host:
   `tools/ci/validate_workflow_shell.sh`, already invoked from `bsec-integrity.yml` as the
   **BASE copy against the candidate tree**, inside a job that is itself a required context, so
   the marginal wall cost is zero (form (a)) — no new gate, check, context, or Makefile target.
   The predicates read the required set from `config/policy/merge_admission.json` in **BASE**;
   the candidate is never asked what is required. The self-test carries a decision
   matrix (banned filter → FAIL, disjunctive `if:` → FAIL, `needs:` with no `if:` → FAIL,
   `always() && !cancelled()` / bare `always()` / `!cancelled()` / absent-without-`needs:` /
   `needs:` + `!cancelled()` → PASS, non-required filename with the same filter →
   PASS), and an external mutation of the real `bsec-integrity.yml` (adding `paths:`,
   conditioning the required job on `github.event_name`, or giving it a `needs:` with no
   `if:`) fails with the `<required-context-rules>` attribution.
   **Amended scope, stated rather than overstated**: R2's allow-list *coverage* rows and R1's
   headroom condition are **not** machine-decided (see the R2 locus paragraph) — R1 needs a
   trust-surface headroom record and R2 coverage needs a trunk authority, neither of which
   exists; both stay review-enforced.
   **Remaining prerequisite (not a rule, a protection grade)**: the script is **not** in
   `trustSurface`. It is self-protecting only in the weak sense that the BASE copy judges the
   candidate — a landed weakening would govern the *next* PR. Registering it is a policy
   amendment (`config/policy/merge_admission.json` is itself a trust-surface entry) that lands
   through the architect/rotation lane, and is deliberately not bundled here.
3. **Phase 4** — grow capability through forms (a), (c), (d), each judged by a paired
   `T_admission` measurement. Recovery is `min(saving, headroom)` and is **0** in any cycle
   where another required context finishes last, so a chain that shrinks does not by itself
   prove that admission improved.

4. **§9.2 (2026-12-15) — the scancode install is cached at the pip layer only.**
   `license-scan-shards` re-downloaded the hash-pinned scancode wheel set on every
   batch: the `[tool]` step measured 17 s / 29 s / 19 s / 18 s / 17 s across the five
   shards of `merge_group` run 49490294371. The job now restores `~/.cache/pip`
   with `actions/cache/restore` under a key derived from
   `hashFiles('tools/ci/requirements-scancode.txt')`, installs with the same
   `--require-hashes`, and saves with `actions/cache/save` under
   `if: always() && cache-hit != 'true'`.
   This is a **dependency-fetch** cache and nothing else: the lock still verifies
   every distribution, `scancode --version` still runs, the scan input is still
   the HEAD tree, and the shard report is still produced fresh. A lock edit
   changes the key, so a stale wheel set cannot be reused. It adds no step to
   any required job's serial path (the five shards already ran in parallel) and
   no required context. It is not evidence of any wall-clock reduction until a
   paired post-landing batch is measured, and per §5.4 it can never be a
   comparison against an absolute number.