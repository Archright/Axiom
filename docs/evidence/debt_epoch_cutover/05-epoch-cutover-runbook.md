# Debt-Registry-Gate Epoch Cutover Runbook

Status: operator runbook for a **break-glass epoch transition**. Review-only
until an authorized operator executes it.

Base revision: `b811e7becdf4e7d887cd77dc3377bda9a52fb2c6`.
Repository: `Archright/Axiom`.
Ruleset: `27097366` (`main`, active, target branch, no bypass actors at the
observed base). Observed required contexts (7):

```text
admission-check
bsec-integrity
debt-registry-gate
generation-acceptance
axiom-operational-slice
publication-integrity
readiness-verdict
```

Producer identity: `admission-check` is App `5795152`
(axiom-admission-verifier); the other six are GitHub Actions App `15368`.

## 0. Preconditions and freeze

Run from a clean checkout at the intended base. Do not start with local
mutation. Record every command result.

```bash
git fetch origin
git rev-parse HEAD
git status --short

# Freeze reference: immutable rollback point, never moved.
git tag ci-epoch-pre-debt-gate-cutover-2026-12-03 <BASE_SHA>
git push origin ci-epoch-pre-debt-gate-cutover-2026-12-03
```

Before any mutation:

1. Confirm `docs/adr/0052-github-issues-debt-authority.md` is the committed
   authority record for this cutover.
2. Confirm the break-glass procedure and the bypass actor/expiry are approved
   by the human architect. This runbook does not grant that authority.
3. Capture the live ruleset JSON and the base policy:

```bash
gh api repos/Archright/Axiom/rulesets/27097366 > live-before.json
jq -r '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[].context] | sort | join("\n")' live-before.json
# Expected: the seven contexts above.

git show HEAD:config/policy/merge_admission.json > policy-before.json
jq '{requiredValidations: (.requiredValidations|length), trustSurface: (.trustSurface|length), version}' policy-before.json
# Expected: requiredValidations=6, trustSurface=38, version="1.26.0"
```

4. Pre-stage both PRs and the desired ruleset payload. The cutover window
   between Phase 1 and Phase 2 must be as short as possible; GPA fails closed
   during that window.

## 1. Phase 1 ??policy base becomes 6 (bypass window opens)

Apply `01-merge-admission-7-to-6.patch`,
`02-trust-surface-remove-debt-gate.patch`, and `07-debt-issue-form.patch` to a
topic branch off the frozen base. This is **PR A**.

The constitutional amendment (`docs/evidence/agents_debt_amendment_proposed.patch`,
targeting `AGENTS.md`) is part of the same epoch and MUST land in PR A under the
break-glass authorization; it is deliberately outside this directory's numbered
patch series.

Expected PR A state:

- `config/policy/merge_admission.json`: `requiredValidations=5`,
  `trustSurface=37`, version `1.27.0`.
- `src/cli/merge_cli.nim`: `RequiredChecks=6`, `RequiredWorkflowIds=5`.
- `config/policy/trust_surface_manifest.json`: `paths=16`.
- `.github/ISSUE_TEMPLATE/debt.yml` exists (new file; `.github/` is FROZEN, so
  this requires the same epoch authorization).
- `tests/cli/test_merge_cli.nim` and
  `tests/unit/test_trust_surface_divergence.nim` updated to the new counts.

Activate the approved break-glass bypass, then land PR A with the native merge
path. Do not use a local merge, force-push, or a non-GitHub landing path.

Why bypass is required: after PR A, GPA L2 reads the **base**
`merge_admission.json` (6 expected) and the live ruleset (7). No exact context
match exists, so GPA reports `REJECTED:RULESET_UNAVAILABLE`. This is the
designed fail-closed state, not a reason to widen the policy or skip checks.

Immediately after PR A lands, verify the base:

```bash
git fetch origin
git show origin/main:config/policy/merge_admission.json > policy-after.json
jq '{requiredValidations: (.requiredValidations|length), trustSurface: (.trustSurface|length), version}' policy-after.json
# Expected: 5, 37, "1.27.0"
```

## 2. Phase 2 ??live ruleset becomes 6

Transform the captured live ruleset by removing only the debt context. Do not
rebuild the ruleset from a guessed payload; preserve every other field.

```bash
jq '(.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks) |= map(select(.context != "debt-registry-gate"))' live-before.json > live-desired.json
```

Validate before the PUT:

```bash
# 1) Exactly six required contexts.
jq '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[]] | length' live-desired.json
# Expected: 6

# 2) The exact context set.
jq -r '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[].context] | sort | join(",")' live-desired.json
# Expected: admission-check,axiom-operational-slice,bsec-integrity,generation-acceptance,publication-integrity,readiness-verdict

# 3) The debt context is gone.
jq -e '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[].context] | index("debt-registry-gate") | not' live-desired.json

# 4) admission-check still belongs to the verifier App.
jq -r '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[] | select(.context=="admission-check") | .integration_id] | @tsv' live-desired.json
# Expected: 5795152
```

Operator PUT (requires repository admin authority; this is not an agent
action):

```bash
gh api --method PUT repos/Archright/Axiom/rulesets/27097366 --input live-desired.json
```

Read back from GitHub, not from the local file:

```bash
gh api repos/Archright/Axiom/rulesets/27097366 > live-after-put.json
jq -r '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[].context] | sort | join(",")' live-after-put.json
# Expected: the six-context set above.

jq -r '.enforcement' live-after-put.json
# Expected: active
```

Do not proceed if the readback has 0 required contexts, lacks
`admission-check`, or changes its App id. 0 required checks is UNKNOWN / NOT
READY, never SUCCESS.

After the PUT, let `generation-acceptance` re-evaluate. Expected: GPA L2 base 6
== live 6, drift green. Keep the bypass active until Phase 4 completes.

## 3. Phase 3 ??purge the workflow and toolchain

Apply `03-remove-debt-workflow.patch` and `04-purge-debt-toolchain.patch` to a
topic branch off the post-PR-A main. This is **PR B**.

PR B is still a break-glass/epoch change. It must include the complete coherent
set, not just the two patch files:

1. Patch 03: delete `.github/workflows/debt-registry-gate.yml`.
2. Patch 04: delete the 15 registry-gate/toolchain files and remove the
   `debt_sync_guard` include plus the closure seed.
3. Regenerate `config/trusted_checker_closure.json` with
   `tools/ci/derive_checker_closure.nim` over the new seed set. Do not hand-edit
   the closure JSON. Expected derived path count: 892 -> 891.
4. Update `config/trusted_writer_set.json` `pathSetDigest` to the regenerated
   path set. Do not hand-compute; use the derivation authority.
5. Complete the epoch pin rotation in the same coherent commit:
   `admission-check.yml` blob, `trustedAdmissionWorkflowSha`,
   `config/policy/epoch_manifest.json` `productionExecutionPin`, and
   `ciEpochId` must move together with the path-set change.
6. Update `config/repository_surface.json` through the architect/break-glass
   lane, because it still lists the deleted workflow at lines 311 and 531.
7. Apply the required companion edits from `README.md` §8 ??at minimum
   `Makefile`, `ci/checker.mk`, `tools/hermetic_build.nim`,
   `tools/ci/proof_unit_consistency_gate.nim`,
   `tools/hotspot_ranker.nim`, the generated gate registries, and the
   required-context mirrors.

Why the pin rotation is mandatory: removing the closure seed changes the
derived closure path set, which changes `pathSetDigest`. The epoch transaction
gate treats that as a pin-value move and requires the pinned engine rotation. A
path-set/digest-only commit is `EPOCH_TRANSACTION_INCOMPLETE`.

Verification before requesting merge:

```bash
# Regression-pin check; expected "OK no-drift" / exit 0.
bin/reanchor_pin --ref HEAD
```

Also run the project?�s mandatory local gates for the changed scope, including
the epoch transaction and proof-unit/writer-set checks. Do not merge PR B while
the build or those gates are known-red; a bypass is not a substitute for
coherence.

Land PR B through the normal merge path while the bypass is still active. If
the merge queue requires the six contexts, they are now the live set; the
deleted debt workflow is no longer expected.

## 4. Phase 4 ??verify and restore

Post-merge verification:

```bash
gh api repos/Archright/Axiom/rulesets/27097366 > live-final.json
jq -r '[.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[].context] | sort | join(",")' live-final.json
# Expected: six contexts.

jq -r '.rules[] | select(.type=="merge_queue") | .parameters.grouping_strategy' live-final.json
# Expected: ALLGREEN

jq -r '.bypass_actors | length' live-final.json
# Expected after restore: 0
```

Checklist:

- [ ] Exactly six required contexts; no debt context.
- [ ] `admission-check` still App `5795152`.
- [ ] Merge queue present and `ALLGREEN`.
- [ ] A canary PR / merge_group run reports all six required checks green.
- [ ] `generation-acceptance` GPA green against base and live.
- [ ] Closure path count 891; `pathSetDigest` matches the regenerated closure.
- [ ] Epoch transaction gate green; pin triple and `ciEpochId` coherent.
- [ ] `reanchor_pin --ref HEAD` reports no drift.
- [ ] `config/repository_surface.json` no longer names the deleted workflow.
- [ ] Ratchet successor is wired and fail-closed (see
  `06-ratchet-split-notes.md`).

Then deactivate the break-glass bypass and confirm `bypass_actors` is empty.

## 5. Rollback

### 5.1 Before the ruleset PUT

If PR A is merged but the PUT is not done, the state is base 6 / live 7 and GPA
is red. Preferred action: complete the PUT immediately. If the cutover must be
aborted, restore the original live ruleset from `live-before.json` and revert
PR A through GitHub; do not leave the bypass active indefinitely.

### 5.2 After the ruleset PUT, before PR B

Live is 6 and the base is 6; GPA should be green even though the workflow still
exists. If the purge cannot proceed, keep the six-context ruleset and leave the
workflow in place temporarily. Do not re-add the debt context unless PR A is
also reverted.

### 5.3 After PR B

Revert PR B as one coherent epoch unit. Do not partially revert the closure,
`pathSetDigest`, pins, or `ciEpochId`; a partial revert trips
`EPOCH_TRANSACTION_INCOMPLETE`. If the policy cutover is also being reverted,
PUT `live-before.json` back to restore the seven-context ruleset, then revert
PR A through GitHub.

The freeze tag is the reference point for the pre-cutover state.

## 6. Stop conditions

Stop and escalate if any of the following occurs:

- the ruleset readback has 0 required checks, or `admission-check` is missing or
  moved off App `5795152`;
- the PUT payload differs from the live ruleset outside the debt context;
- `generation-acceptance` does not return green after the PUT;
- closure regeneration does not produce 891 paths or `pathSetDigest` does not
  match;
- `reanchor_pin --ref HEAD` reports drift;
- the purge PR requires a false pass, a swallowed failure, or a stub to go
  green (AGENTS.md §0.8/§0.9 ??theater is a task failure).
