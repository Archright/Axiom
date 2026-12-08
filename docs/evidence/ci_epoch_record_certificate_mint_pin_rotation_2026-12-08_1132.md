# CI Epoch Record - certificate-mint callee pin rotation (#1132 activation)

> **Binding**: AGENTS.md §2.5 (CI Epoch Cutover Protocol) and §2.6 (Change
> Invariant Protocol). This record activates the already-merged #1132 callee
> fix; it does not change epoch manifest values, the Trusted Writer Set, or
> the admission-check producer.
> **Author**: agent session, prepared for architect MUST-T2 authorization. The
> Agent does not mutate rulesets or execute the break-glass merge.
> **Date**: 2026-12-08 (UTC).
> **Work branch**: `fix/mint-callee-pin-rotation-2026-12-09`, based on
> `origin/main` `304f67fe6ae5c8f963bdac836100af9d11c2ad82`.
> **Decision binding**: AGENTS.md §2.5, §2.6, §0.12; PR #1132; audited MUST-T2
> trust-surface lane.

## 1. Defect: the pagination fix is merged but not executed

PR #1132 (`fix(ci): paginate every mint artifact lookup`) landed at merge
commit `304f67fe6ae5c8f963bdac836100af9d11c2ad82`. Its
`.github/workflows/certificate-mint.yml` blob is
`0412d5dd3d1d0d3716202ce8e2dd4497268b4ca4`.

The admission caller `.github/workflows/admission-gate-v2.yml` still pins the
older callee commit:

```text
uses: Archright/Axiom/.github/workflows/certificate-mint.yml@e736a55663289129a275af26ba743acda0a39960
```

At `e736a556...` the callee contains only the #1107 P6 fix; every other
run-scoped artifact list is unpaginated and can report the witness absent when
a full merge-group run has more than 30 artifacts.

### Regression evidence

| Run | Head | Artifacts | Failure |
|---|---:|---:|---|
| [48106960152](https://github.com/Archright/Axiom/actions/runs/48106960152) | `6a5bcfa4` | 31 | `mint-publish / publish`: witness was artifact #31, lookup returned 0 |
| [48118952085](https://github.com/Archright/Axiom/actions/runs/48118952085) | `732cda7a` | >30 | `mint-prepare / prepare`: `admission-check-732cda7a...-1` found 0 |

The merged #1132 callee applies an exact `name` filter plus `per_page=100` to
the state-base, prepare/publish `(3)`, P1, P4, and P5 lookups; P6 already used
the #1107 bounded page loop.

See the GitHub REST documentation for listing artifacts for a workflow run at <https://docs.github.com/en/rest/actions/artifacts#list-artifacts-for-a-workflow-run>.

## 2. Change: activate the fixed callee

| File | Change |
|---|---|
| `.github/workflows/admission-gate-v2.yml` | `mint-prepare` and `mint-publish` `uses:` pins: `e736a556...` -> `304f67fe...`; both "Current callee pin" comments updated to name the new pin and the #1132 activation. |
| `docs/evidence/breakglass_trust_surface_landing_2026-12-08_1132.md` | Landing record for #1132. |
| `docs/evidence/ci_epoch_record_certificate_mint_pin_rotation_2026-12-08_1132.md` | This record. |

Scope proof:

```text
git diff e736a55663289129a275af26ba743acda0a39960 304f67fe6ae5c8f963bdac836100af9d11c2ad82 \
  -- .github/workflows/certificate-mint.yml
=> pagination fix only
```

`304f67fe...:.github/workflows/certificate-mint.yml` blob =
`0412d5dd...`.

## 3. Trust anchors untouched

| Element | Expected state |
|---|---|
| `config/policy/epoch_manifest.json` | `ciEpochId=N+21`, `productionExecutionPin=7844139201f847ba8e2a339adbb75024bfef7d63`, `mode=ci-migration` - unchanged |
| `config/trusted_writer_set.json` | `trustedAdmissionWorkflowSha=7844139201f847ba8e2a339adbb75024bfef7d63` - unchanged |
| `.github/workflows/admission-check.yml` blob | `7844139201f847ba8e2a339adbb75024bfef7d63` - unchanged |
| Live ruleset `27097366` | 7 required contexts, `bypass_actors=[]` - unchanged |
| `src/gate/slice_catalog.nim` | unchanged (the caller pin is not an `EngineMappingFiles` member) |
| `src/cli/merge_cli.nim` | unchanged (no required-check set change) |
| `config/policy/trust_surface_manifest.json` | unchanged (path list only) |

No epoch manifest field, TWS value, or admission-check blob is rotated. The
epoch transaction gate is expected to take the "no epoch binding target
changed" path because `admission-gate-v2.yml` is the caller, not one of
`admission-check.yml` / `certificate-mint.yml` / `runner-pool-acceptance.yml`.

## 4. Preconditions already satisfied

- #1132 merged at `304f67fe...`; pre-merge required contexts were green and the
  App `admission-check` was red by design.
- #1108 aligned the policy expected set to the live 7 required contexts.
- #1110 re-froze the purge paths; #1132 is based on that line.

## 5. Expected gate results

| Gate | Expectation |
|---|---|
| `make check-epoch-transaction` | PASS - no epoch binding target changed; static fallback still verifies `productionExecutionPin == TWS == admission-check.yml` blob at HEAD |
| `make local-verify-static-ci` | PASS - declared gates; no gate parses callee pins or the new evidence files |
| `generation-acceptance` L2 | PASS - policy expected set matches live ruleset |
| `generation-acceptance` L3 | PASS - epoch pin == TWS == admission-check blob == `7844139...` |
| `admission-check` | **FAIL by design** - `.github/workflows/admission-gate-v2.yml` is an App trust-surface manifest member; the merge-group G vs base B_mg blob equality denies the verifier. The audited MUST-T2 break-glass lane is the authority. |

The rotation PR's merge-group run uses the new callee pin and is expected to
pass `mint-prepare / prepare` and `mint-publish / publish`; the App
`admission-check` is still expected to fail on the trust-surface diff.

## 6. Rollback basis

- **Primary**: revert the rotation commit; both `uses:` pins return to
  `e736a556...`. This restores the previous (pre-fix) callee behavior; the
  #1132 pagination fix remains merged but inactive again.
- **Ruleset**: no permanent ruleset mutation is part of this change. If the
  audited break-glass cycle is used, restore both ruleset snapshots
  (`27097366`, `27525972`) and read back `bypass_actors` length 0 before
  declaring the landing complete.
- **No schema/data rollback**: no epoch manifest, TWS, SliceCatalog,
  merge_cli, or required-check change is made.

## 7. Audit scope

Record at landing time:

1. PR number, final head SHA, base `main` SHA, and the exact two-line diff.
2. `generation-acceptance` green and the six non-admission required contexts
   green; `admission-check` red with the trust-surface reason.
3. Architect per-PR MUST-T2 approval (message + timestamp) recorded before the
   merge command; executor identity recorded honestly.
4. Ruleset snapshots for `27097366` and `27525972` before the temporary
   bypass; the bypass actor/mode; the merge command; the restore command; and
   the post-restore readback.
5. The rotation merge-group observation: `mint-prepare / prepare` and
   `mint-publish / publish` success on a run with more than 30 artifacts; the
   witness index.
6. Post-merge main pin readback = `304f67fe...` for both wrappers.

## 8. Landing status

**DRAFT / PRE-MERGE.** This record is committed with the rotation PR. No
break-glass command has been executed by the agent. Landing requires the
architect's specific, point-in-time MUST-T2 approval. On landing, append the
merge commit, break-glass audit references, and post-merge observation.