# #385 / DEBT#557 — TrustedWriterJobs Design

> **Status**: DRAFT — implementation design and operator runbook. This document itself changes no code, gate, contract, workflow, ruleset, or trust surface.
> **Date**: 2026-12-06
> **Base**: originally drafted at `origin/main = 79303f0b69ddd877ae1c4381cdecd3bbed417bf8`; R1 lane correction and R1 landing applied at `fa9d340160c5775413dbc3ba4ff0d187c9f35482`; `ciEpochId = N+20` (`config/policy/epoch_manifest.json:2`).
> **Issue**: #385, tracked as `DEBT#557` (reopened 2026-12-03)
> **Relationship to #710**: independent vertical slice. This slice does not require the SL-09 promotion. The one guard is the reverse direction: #710 must preserve the three effective writer identities, and step 4 re-measures the set at grant time.
> **Related SSOT**: [`docs/adr/0049-trusted-writer-jobs-field-decision.md`](../adr/0049-trusted-writer-jobs-field-decision.md), [`docs/adr/0042-trust-epoch-closure-split.md`](../adr/0042-trust-epoch-closure-split.md), [`docs/adr/0052-github-issues-debt-authority.md`](../adr/0052-github-issues-debt-authority.md), `config/trusted_writer_set.json`, `tools/ci/trusted_writer_set_gate.nim`, `tools/ci/verify_trusted_writer_set.sh`, `.github/workflows/trusted-writer-set.yml`.

---

## 0. Human Operator Runbook (top)

This runbook is the only execution authority for the human-only steps below. The agent prepares the PRs, fixtures, measurements, and rollback commands. The human architect executes the out-of-tree App change, the two audited break-glass rotations (`#710` and R3), and the final ruleset PUT; R1 (step 1) is normal-lane.

The program has exactly **two audited break-glass/epoch rotations**, one normal-lane field admission, and one App schema approval:

1. `#385` step 1 (R1) — admit `trustedWriterJobs: []` (**normal lane**; no ruleset bypass, no epoch rotation). App schema acceptance is already observed (2026-12-06).
2. `#710` — one A+B PR with two commits: Commit 1 lands the executed-jobs contract, B2 exact set, and L2 dual contract while SL-09 remains `notYetImplemented`; Commit 2 promotes SL-09 to `N+21` and pins Commit 1 (audited rotation 1).
3. `#385` step 4 (R3) — grant the measured three jobs (audited rotation 2).
4. App `5795152` accepted-schema extension (completed 2026-12-06, out-of-tree; before R1).

Steps 3, 5, 6, 7, and the `merge_group` trigger are normal-lane changes and must not be counted as rotations.

### 0.1 Preconditions — stop if any fails

- [x] The configuration file `config/trusted_writer_set.json` carries the empty `trustedWriterJobs` array. R1 landed in commit `5baaa292`, and the evidence record is `docs/evidence/axiom_trusted_writer_jobs_r1_2026-12-06.md`.
- [ ] The observed effective job-writer set is exactly the three identities in §4.3, or the set is re-measured and the new set is explicitly accepted before step 4.
- [x] The App `5795152` accepted schema is extended for `trustedWriterJobs` (array of strings). Observed 2026-12-06: App check run `146068052021` = success, `reasons=none`; evidence `docs/evidence/axiom_admission_verifier_tws_schema_deploy_2026-12-06.md`. This is out-of-tree; the owner is not in this repository (ADM-01).
- [x] `tools/ci/trusted_writer_set_gate.nim` and `tools/ci/verify_trusted_writer_set.sh` are on current `main`.
- [x] Ruleset `27097366` is active with seven required contexts and `bypass_actors: []`; the promotion of `verify-trusted-writer-set` landed 2026-12-08 (`config/policy/merge_admission.json` v1.28.0, "6 -> 7"). The earlier count of six followed the 2026-12-03 ADR-0052 epoch cutover that removed the historical `debt-registry-gate` ("7 -> 6"); the historical seven with `debt-registry-gate` is a different set from the current seven. Ruleset `27525972` is active with one required context (`admission-check`) and `bypass_actors: []`.
- [x] The live tree is green. The shell gate prints a NOTE, not FAIL, while the field is empty and the three grants are not yet declared (observed on the `fa9d3401` merge-group run `47678071339`).

### 0.2 App accepted-schema approval (completed 2026-12-06; before R1)

This was an App-owner action, not a repository edit. The owner of App `5795152` (`axiom-admission-verifier`) extended the accepted schema so a string-array `trustedWriterJobs` is accepted rather than reported as `tws_new_field`.

Completed observation (recorded in `docs/evidence/axiom_admission_verifier_tws_schema_deploy_2026-12-06.md`):

- Probe PR #1064 changed only `config/trusted_writer_set.json` by adding `trustedWriterJobs: []`.
- App check run `146068052021` concluded `success` with
  `trust_surface=PASS -- venue=pull_request manifest_ref=45db999 touched=1 manifest_touched=1 diff_base=45db999 reasons=none`.
- `tws_new_field:trustedWriterJobs` is absent. The probe was closed unmerged.

The probe demonstrates schema acceptance, not merge authority; it grants no writer authority.

### 0.3 Step 1 (R1) — admit the empty expression slot (normal lane)

Prepare a normal PR from `main` that adds, after `trustedAdmissionWorkflowSha` and before `pathSetDigest`:

```json
"trustedWriterJobs": [],
```

The empty array is intentionally indistinguishable from an absent field to the gate verdict: R3 activates only when `writerJobs.len > 0` (`tools/ci/trusted_writer_set_gate.nim:336`). Do not add a named job in this step.

Open the PR and wait for the required checks and the merge queue. Do **not** snapshot or modify rulesets; no bypass actor and no epoch rotation are needed because the deployed App comparator admits this field addition (ADR-0049 Amendment A1). Landing must still be GitHub's native merge commit; do not use a local merge.

Expected App check on the R1 PR:

```text
trust_surface=PASS -- venue=pull_request ... manifest_touched=1 ... reasons=none
```

Verify after merge:

```bash
bash tools/ci/verify_trusted_writer_set.sh
# Expected: PASS; the job-level grants are a NOTE while the empty field is present.
```

### 0.4 Normal-lane preparation (no rotation)

Steps 3, 7, and the tests have already landed; the `merge_group` trigger has landed (PR #1073, merge `fa9d3401`) independently of App schema acceptance (already observed); step 5 follows it. Step 1 (R1) and step 4 (R3) require it. None of the steps in this subsection is a break-glass event:

- **Step 3** — append-only ADR-0042 amendment for the third fact class (already landed; `docs/adr/0042-trust-epoch-closure-split.md:138-161`). Verify it against the before table; do not rewrite the existing body.
- **Step 7** — the job-level scanner is already present on `main` as of 2026-12-06 (explicit `jobs.<id>.permissions` observation). Remaining work is fixture/declared-jobs and live-safety test evidence; keep the live tree green while the field is empty.
- **Tests** — already landed in `tests/ci/test_trusted_writer_set_gate.nim` (28 cases, including loader, exact-set, direction-specific, shell-fixture, and live-safety); extend only if R1/R3 exposes a gap.
- **Step 5** — #301 is closed; record it as superseded by the R1 field admission and the App probe. Do not reopen it.
- **`merge_group` trigger** — landed in `fa9d3401` (PR #1073). `verify-trusted-writer-set` now runs on `merge_group` (observed run `47678071339`). The required context is the job name `verify-trusted-writer-set`.

### 0.5 Rotation 3 (R3) — grant the measured three jobs

This is the second audited break-glass rotation (the first is #710). R1 is normal-lane.

Re-measure immediately before editing. Do not copy the ADR's historical 6+2+1 set: the current tree has three effective job writers.

```bash
# Build and run the Nim gate, or use the shell gate's observation output.
nim c --hints:off -d:release \
  --skipParentCfg --skipProjCfg --skipUserCfg --noNimblePath \
  -o:build/trusted_writer_set_gate tools/ci/trusted_writer_set_gate.nim
./build/trusted_writer_set_gate --root . --json | jq '.jobWriters'
```

The current expected set is:

```text
.github/workflows/admission-gate-v2.yml#mint-prepare
.github/workflows/admission-gate-v2.yml#mint-publish
.github/workflows/certificate-mint.yml#publish
```

Set `trustedWriterJobs` to exactly that sorted set. R3 requires exact equality in both directions: a declared-but-missing job fails `tws_declared_job_not_observed:<id>`; an observed-but-extra job fails `tws_job_not_declared:<id>`.

Open the PR, execute the same ruleset snapshot/bypass/merge/restore window as §0.3, and verify after restore:

```bash
bash tools/ci/verify_trusted_writer_set.sh
# Expected: PASS with no NOTE; trustedWriterJobs is non-empty and exact.
./build/trusted_writer_set_gate --root . --json | jq '{ok,reasons,notes,jobWriters}'
# Expected: ok=true, reasons=[], notes=[], jobWriters=the three identities.
```

If #710 has landed first, re-measure here anyway. If #710 changed certificate-mint job permissions or introduced a fourth effective job writer, stop; do not silently expand the set.

### 0.6 Final required-check promotion (human ruleset PUT)

The required context is `verify-trusted-writer-set` (the job name), **not** `trusted-writer-set` (the workflow name). Evidence: `docs/evidence/ci_acceptance_state_2026-11-19.md:185`, `:187`.

Snapshots first:

```bash
gh api repos/Archright/Axiom/rulesets/27097366 > live-27097366.json
jq -r '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[].context] | sort | join(",")' live-27097366.json
# Expected before promotion: admission-check,axiom-operational-slice,bsec-integrity,generation-acceptance,publication-integrity,readiness-verdict
```

Add only the one missing context, preserving every other field:

```bash
jq '(.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks) |= (
      if any(.[]; .context == "verify-trusted-writer-set")
      then .
      else . + [{"context":"verify-trusted-writer-set","integration_id":15368}]
      end)' live-27097366.json > live-27097366-desired.json

jq -r '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[]] | length' live-27097366-desired.json
# Expected: 7 (six current + verify-trusted-writer-set; not the historical debt-registry-gate seven)
jq -r '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[].context] | sort | join(",")' live-27097366-desired.json
# Expected: admission-check,axiom-operational-slice,bsec-integrity,generation-acceptance,publication-integrity,readiness-verdict,verify-trusted-writer-set
```

Then the human admin PUT:

```bash
gh api --method PUT repos/Archright/Axiom/rulesets/27097366 --input live-27097366-desired.json
gh api repos/Archright/Axiom/rulesets/27097366 > live-27097366-after.json
jq -r '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[].context] | sort | join(",")' live-27097366-after.json
jq -r '.bypass_actors | length' live-27097366-after.json
# Expected: the seven contexts (six current + verify-trusted-writer-set; not the historical debt-registry-gate seven); bypass_actors length 0.
```

Do not add the context to `27525972`; that ruleset intentionally requires only `admission-check`.

Verify a `merge_group` run produces `verify-trusted-writer-set` and that the job is green. A required context with no merge-group producer is UNKNOWN / NOT READY, not SUCCESS.

### 0.7 Closure

- [x] App schema probe shows no `tws_new_field` (check run `146068052021`, 2026-12-06).
- [x] R1 normal-lane merge commit `5baaa292c45dd398407fe0c79308e2a936dbdb00` is recorded; no ruleset was modified (`docs/evidence/axiom_trusted_writer_jobs_r1_2026-12-06.md`).
- [x] Empty field has no R3 effect; gate PASS with NOTE (merge-group run `47678071339`).
- [ ] The human architect lands R3 (the second audited rotation) and records the merge commit, the exact three-item set, and the R3 PASS result.
- [x] Shell gate observes job-level writes and the live tree stays green before step 4.
- [ ] `verify-trusted-writer-set` is required on `27097366`. The `merge_group` producer has landed and is observed (run `47678071339`); the ruleset promotion is the remaining human PUT.
- [ ] `#385` is closed with evidence. Do **not** resurrect the historical DEBT registry file (it is absent from the current tree); GitHub Issues is the debt authority under ADR-0052. The old ADR-0049 step 6 reference is historical.

---

## 1. Ultimate Purpose

Close the gap between the declared `TrustedWriterSet` and the jobs that can actually push. The declared set must be able to express per-job writer authority, and an observed job-level writer must be either exactly declared or fail closed. The empty expression slot and the named grant are separate authority decisions.

## 2. Terminal Outcome

After this slice:

1. The App accepted schema accepts `trustedWriterJobs` (array of strings); `tws_new_field:trustedWriterJobs` no longer occurs.
2. `config/trusted_writer_set.json` contains `trustedWriterJobs` and, after R3, exactly the three measured identities.
3. R3 is active; an undeclared observed job fails `tws_job_not_declared:<id>`; a declared but unobserved job fails `tws_declared_job_not_observed:<id>`.
4. An empty array and an absent field remain identical to the gate verdict; an empty array makes no job a writer.
5. The shell scanner observes explicit `jobs.<id>.permissions` writes, while a job that merely inherits the top-level block is not double-counted.
6. The live tree is green before step 4 and the shell gate begins enforcing only when the declaration is non-empty.
7. The required context `verify-trusted-writer-set` is on ruleset `27097366` and is produced on `merge_group`.
8. Issue #385 is closed with the App probe, the R1 normal-lane merge record, the #710 and R3 rotation records, and the required-check run.

## 3. Decision

ADR-0049 Option 2 is adopted in stages:

- **Step 1**: admit the field with an empty array (normal lane after App acceptance). This creates the expression slot with zero authority grants.
- **Step 2**: extend the out-of-tree App accepted schema (completed 2026-12-06). Steps 1 and 2 are a pair; the App was the rejecting party, not the in-tree gate.
- **Step 3**: append the third fact class to ADR-0042. `trustedWriterJobs` is neither an anchor, nor a path set summarized by `pathSetDigest`, nor a value closure.
- **Step 4 (R3)**: grant the measured three jobs. This is a separate authority decision and the second break-glass rotation.
- **Step 5**: rebase/re-run #301 as a schema/landing probe, or record it as superseded.
- **Step 6**: close #385 through GitHub Issues; do not resurrect the retired registry.
- **Step 7**: observe the shell at job level (already present on `main` as of 2026-12-06). ADR-0049 called this optional; this slice treats it as closure-required because the original DEBT#557 defect otherwise survives.

Step 1 and step 4 are not bundled. Bundling them would require an architect waiver and would erase the distinction between “mechanism” and “authority grant.”

## 4. Measured facts

### 4.1 The field is present as an empty array and R3 is dormant

`config/trusted_writer_set.json` currently carries `schemaVersion`, `trustedWriterWorkflow`, `trustedAdmissionWorkflowSha`, `trustedWriterJobs`, and `pathSetDigest` (`:2`, `:40`, `:41`, `:45`, `:52`). `trustedWriterJobs` is present as an empty array on `main` (R1 via PR #1069, merge `5baaa292`). The loader tolerates the field (`tools/ci/trusted_writer_set_gate.nim:372-374`), but R3 activates only when `declared.writerJobs.len > 0` (`:336`), so it stays dormant while the array is empty.

Before the App accepted-schema extension, the App, not the in-tree gate, rejected the field on PR #301:

```text
trust_surface=FAIL — ... reasons=tws_new_field:trustedWriterJobs
```

The deployed App now admits a new `trustedWriterJobs` key whose value is an array of strings (R1 evidence `docs/evidence/axiom_trusted_writer_jobs_r1_2026-12-06.md`), while changing an existing value remains `tws_protected_field`.

The in-repository measurement is `data/ci_optimization/ancestry_three_state_gate_2026-11-22/measurement.json:35`.

### 4.2 Empty and absent are identical to the gate verdict

This is the mechanical meaning of Option 2. `trustedWriterJobs: []` loads with zero elements and does not enter the R3 branch. The empty array is an expression slot, not enforcement. Do not “fix” this by making an empty array fail or by activating R3 on field presence; that would change the decision.

### 4.3 The current three effective job writers

Measured on the current tree:

```text
.github/workflows/admission-gate-v2.yml#mint-prepare
.github/workflows/admission-gate-v2.yml#mint-publish
.github/workflows/certificate-mint.yml#publish
```

The historical 6+2+1 record in DEBT#557 is stale. The named set is bound to measurement time, and a copied historical set fails `tws_declared_job_not_observed:`.

The `jobWriterId` format is `<workflow-rel>#<job>` (`tools/ci/trusted_writer_set_gate.nim:288-289`). A job block overrides the workflow block; a job that inherits the top-level write is not a separate job-level writer.

### 4.4 The shell scanner was top-level-only

The original `.sh` parser entered only a column-0 `permissions:` block. It printed PASS while reporting only `certificate-mint.yml`, so the two admission-gate job writers were invisible. That is the original DEBT#557 defect. The repaired scanner (already landed) observes explicit job blocks separately and has a fixture/required-declared mode; the live tree remains green while the field is empty.

### 4.5 The required context name is not the workflow name

The workflow is `trusted-writer-set.yml`, but its job is `verify-trusted-writer-set`. GitHub required status checks use the job/check name. Evidence: `docs/evidence/ci_acceptance_state_2026-11-19.md:185`, `:187` explicitly records the name correction. Adding `trusted-writer-set` to the ruleset would require a check that does not exist.

### 4.6 The workflow has a `merge_group` producer

`trusted-writer-set.yml` now triggers on `pull_request`, `push`, and `merge_group` (PR #1073, merge `fa9d3401`; observed merge-group run `47678071339`), so the requirement is satisfied. Before #1073 the trigger was `pull_request` and `push` only. A required check on ruleset `27097366` participates in the merge queue, so the workflow must run on `merge_group` before the ruleset promotion; that producer is now in place. On `merge_group`, the base-delta checkout is intentionally absent; the absolute R3 set check still applies.

### 4.7 Step 6 is an issue update, not a registry update

ADR-0049's historical step 6 names the old DEBT registry file and JSON. Those are not the current debt authority. ADR-0052 makes GitHub Issues the debt SSOT; the file is absent from the current tree. Close/update #385 through the issue, not by editing a retired registry.

## 5. Contract and reason codes

| Observation | Verdict |
|---|---|
| `trustedWriterJobs` absent | R3 dormant; if job-level writes exist, a NOTE; PASS |
| `trustedWriterJobs: []` | Identical to absent; R3 dormant; PASS with NOTE |
| `trustedWriterJobs` non-empty, observed set exactly equal | PASS |
| Declared job has no observed job-level write | FAIL `tws_declared_job_not_observed:<id>` |
| Observed job-level write is not declared | FAIL `tws_job_not_declared:<id>` |
| Job gains write relative to base (`--base`) | FAIL `tws_job_level_write_added:<id>` |
| New workflow with no permissions block | FAIL `tws_unconstrained_workflow:<path>` |
| Admission blob mismatch (`--admission-blob`) | FAIL `tws_admission_sha_mismatch` |

R3 is exact equality, not a subset/superset heuristic. Do not add a “tolerated extra” path.

## 6. Implementation design

### 6.1 `config/trusted_writer_set.json`

R1 (normal lane) adds only:

```json
"trustedWriterJobs": [],
```

Rotation 3 replaces the empty array with the measured sorted set. Do not change `trustedWriterWorkflow`, `trustedAdmissionWorkflowSha`, or `pathSetDigest` in any rotation. The file carries full-line `//` comments; preserve them.

### 6.2 App schema

The out-of-tree App `5795152` now accepts a string array. Observed 2026-12-06 on probe PR #1064: App check run `146068052021` = success with `reasons=none`, and `tws_new_field:trustedWriterJobs` absent. Worker version, revision, rollback id, and the probe record are in `docs/evidence/axiom_admission_verifier_tws_schema_deploy_2026-12-06.md`. Changing an existing `trustedWriterJobs` value still reports `tws_protected_field:trustedWriterJobs`.

### 6.3 ADR-0042 amendment

Append a third fact class row. The existing two-class table is quoted verbatim as the before state; the new row describes `trustedWriterJobs` as neither anchor, `pathSetDigest`, nor value closure. The amendment is append-only; do not rewrite the decision body.

### 6.4 Shell gate

`tools/ci/verify_trusted_writer_set.sh` must:

- Keep the top-level identity check and the admission-blob identity check unchanged.
- Parse explicit job-level `jobs.<id>.permissions` blocks and emit `<workflow-rel>#<job>` for `contents: write`.
- Not count a job that merely inherits the top-level block.
- Print observed job-level grants as a NOTE when `trustedWriterJobs` is absent/empty.
- Enforce exact job closure when `trustedWriterJobs` is non-empty (the live step-4 switch) or when `--require-declared-jobs` is passed (fixtures).
- Reject malformed `trustedWriterJobs` (non-array, non-string, malformed job id) as a configuration error, exit 2.
- Preserve exit codes: 0 PASS, 1 VIOLATION, 2 configuration/environment error.

### 6.5 Nim gate

`tools/ci/trusted_writer_set_gate.nim` remains the authoritative effective-permission analyzer. The loader may be exported for tests; the judgment logic is unchanged. R1/R2/R3/R4/R5 remain the contract.

### 6.6 Tests

The test suite must cover:

- Loader: absent field and `[]` produce identical judgment and notes.
- Loader: declared set is read and sorted.
- R3: the real three-item set passes.
- R3: missing declared job fails with `tws_declared_job_not_observed:<id>`.
- R3: extra observed job fails with `tws_job_not_declared:<id>`.
- R2: a fourth job-level write relative to base fails `tws_job_level_write_added:<id>`.
- Shell fixture: undeclared job-level write FAILs in required mode.
- Shell fixture: corrected enumerated tree PASSes.
- Shell fixture: missing declared job FAILs.
- Shell fixture: extra undeclared job FAILs.
- Live safety: absent/empty field without the flag is a NOTE, not a failure.
- Live switch: non-empty declaration enforces without the flag; exact set PASSes, extra job FAILs.

Tests must use self-contained git fixtures; they must not depend on the host worktree's `.github` files or on `bin/ax`. Use the CI invocation flags when the local bootstrap guard would otherwise require a full build.

### 6.7 Required-check promotion

Before the ruleset PUT:

- The `merge_group` trigger is already present (PR #1073, observed in run `47678071339`) and produced a green `verify-trusted-writer-set` job.
- Keep the workflow `contents: read`; the gate is a pure local judgment with no writes.
- Add only `verify-trusted-writer-set` with integration id `15368` to `27097366`.
- Do not add it to `27525972`.
- Read back seven required contexts (six current + `verify-trusted-writer-set`; distinct from the historical `debt-registry-gate` seven) and `bypass_actors: []`.

## 7. Completion Evidence

Record under `docs/evidence/`:

- App probe PR, App check reason before/after, accepted-schema version/timestamp (recorded: docs/evidence/axiom_admission_verifier_tws_schema_deploy_2026-12-06.md).
- R1 PR/merge commit, required-check results, post-merge `trusted-writer-set` run (no ruleset change).
- The exact field value after R1 (`[]`) and the gate output (PASS with NOTE).
- R3 (audited rotation) pull request and merge commit, ruleset snapshots/restore, the measured `jobWriters` output, the exact declared set, and the R3 PASS output.
- Shell fixture test output and live pre-step-4 NOTE output.
- Normal PRs for ADR-0042, shell/tests, and `merge_group`.
- Ruleset `27097366` readback: seven contexts (six current + `verify-trusted-writer-set`; not the historical `debt-registry-gate` seven), `verify-trusted-writer-set` present, `bypass_actors=[]`.
- A merge-group run with `verify-trusted-writer-set` green.
- Issue #385 closure with the above evidence.

## 8. Stop-gates

Stop if any of the following is true:

- App schema still reports `tws_new_field:trustedWriterJobs`.
- The observed job-writer set differs from the declared set at grant time.
- The shell parser produces a false positive or makes the live tree red before step 4.
- The field is added with a named set in step 1 instead of `[]`.
- Step 1 and step 4 are bundled without an explicit architect waiver.
- The `merge_group` trigger is missing or the required context never appears on a merge-group run.
- The ruleset PUT changes any context other than adding `verify-trusted-writer-set`, or `bypass_actors` is not empty after the window.
- A required check is added under the wrong name (`trusted-writer-set` instead of `verify-trusted-writer-set`).

## 9. Out of scope

- SL-09 promotion / #710 contract changes.
- Adding a new writer workflow or granting a fourth job.
- Changing the App's trust-surface path list or the epoch pin.
- Editing the retired DEBT registry or resurrecting it.
- Making the empty field enforce closure; that would contradict ADR-0049.

## 10. References

- [`docs/adr/0049-trusted-writer-jobs-field-decision.md`](../adr/0049-trusted-writer-jobs-field-decision.md) — Option 2, the seven steps, empty/absent semantics.
- [`docs/adr/0042-trust-epoch-closure-split.md`](../adr/0042-trust-epoch-closure-split.md) — fact-class table and append-only amendment.
- [`docs/adr/0052-github-issues-debt-authority.md`](../adr/0052-github-issues-debt-authority.md) — GitHub Issues debt authority.
- `config/trusted_writer_set.json` — field presence (empty), current anchors, `pathSetDigest`.
- `tools/ci/trusted_writer_set_gate.nim:27-32` — R3 self-declares break-glass; `:336` — `len > 0`; `:337-342` — reason codes; `:372-374` — loader.
- `tools/ci/verify_trusted_writer_set.sh:108-116` (at declared base `79303f0b`) — original top-level-only parser; the repaired scanner is already on main.
- `tests/ci/test_trusted_writer_set_gate.nim` — loader, R3, and shell-fixture coverage.
- `.github/workflows/trusted-writer-set.yml` — workflow name `trusted-writer-set`, job `verify-trusted-writer-set`.
- `docs/evidence/ci_acceptance_state_2026-11-19.md:185`, `:187` — required-check name correction.
- `docs/evidence/breakglass_trust_surface_landing_2026-12-04_1020.md` — audited bypass actor and native merge pattern.
