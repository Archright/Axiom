# Rotation allowlist preregistration -- Phase 1b reuse hydration (ADR-0025 Amendment A20)

- Author: agent (the landing approval record is in section 6)
- Decision: ADR-0025 Amendment A20 (finite amendment of A2 (i))
- Code: `src/cli/merge_cli.nim` `RotationAllowlistExtra` +7 paths
- Status: preregistration before landing; the merge-group measurement is pending

## 1. Local delta and exact blocked set

PR-B (`workstream/697-phase1b-reuse-hydration-v2`, base
`9d31ea48a399a711fae441f550076278369ce3f4`) changes existing trusted-closure
members, so the candidate is a ROTATION. The locally enumerated delta has 31
paths after this amendment's own files and the closure re-anchor are included.

Already allowed:

- the 15 changed trusted-closure members:
  `src/cli/axiom_engine.nim`, `src/cli/wf_render.nim`,
  `src/core/orchestrator/orchestrator_report_types.nim`,
  `src/core/orchestrator/orchestrator_vault.nim`,
  `src/core/types/function_verification_summary.nim`,
  `src/verification/accounting/execution_context.nim`,
  `src/verification/accounting/run_accounting.nim`,
  `src/verification/batch_uap/certificate_hydration_runner.nim`,
  `src/verification/batch_uap/loop_depth_scheduler.nim`,
  `src/verification/batch_uap/loop_driver.nim`,
  `src/verification/cert_writer.nim`,
  `src/verification/certificate_hydration.nim`,
  `src/verification/certificate_identity.nim`,
  `src/verification/obligation/identity.nim`,
  `src/verification/verified_set_hydration.nim`;
- `config/trusted_checker_closure.json` (rotation pin; the re-anchor also
  refreshes the stale live-main pin entry for `src/cli/kani_lane_cli.nim`,
  which is not part of this PR's delta);
- `src/generated/type_registry_metadata.json` (A6);
- `src/generated/build_metadata.json` (A8);
- `docs/spec/workunit_fingerprint_cas_contract.md` (A19);
- `tests/unit/phase_x10_accounting_test.nim` (A2);
- `tests/unit/work_unit_identity_test.nim` (A19);
- `src/cli/merge_cli.nim` (closure member; this amendment edits it);
- `tests/cli/test_merge_cli.nim` (A2 companion; this amendment edits it);
- `docs/adr/**` (`RotationAdrGlob`; this amendment edits
  `docs/adr/0025-gateway-landing-authority.md`).

The seven paths registered by A20:

| changed path | why it is outside | result |
|---|---|---|
| `docs/evidence/rotation_allowlist_phase1b_prereg_2026-12-11.md` | this amendment's prereg | **OUT** |
| `tests/gateway/authoritative_hydration_integration_test.nim` | A2/B1 contract test | **OUT** |
| `tests/gateway/certificate_hydration_integration_test.nim` | A2/B1 contract test | **OUT** |
| `tests/gateway/certificate_hydration_test.nim` | A2 contract test | **OUT** |
| `tests/gateway/verified_set_hydration_test.nim` | A2 contract test | **OUT** |
| `tests/unit/cert_reconcile_test.nim` | A2 contract test | **OUT** |
| `tests/unit/test_verifier_build_identity.nim` | A2 contract test | **OUT** |

No new module joins the trusted closure. The production `src/` paths in this
delta are already closure members; the allowlist expansion is limited to test
companions and this preregistration.

## 2. What the seven registered paths are

- The four gateway tests are the executable contracts for the full
  work-unit-identity gate, the cold-claims policy, the certificate hydration
  path, and the lazy/topological hydration integration. They assert both the
  positive reuse shape and the fail-closed shapes.
- `tests/unit/cert_reconcile_test.nim` is the reconciliation contract for
  journal/source/certificate binding and the reuse-bound extended identity.
- `tests/unit/test_verifier_build_identity.nim` is the build-identity
  contract, including the v3 reuse-marker extension and round trip.
- This preregistration records the local delta, the scope bound, and the
  approval basis. It is evidence, not production source.

## 3. Amendment path and scope

- A2 (iii): a new companion path is added only by explicit amendment. This
  document and ADR-0025 Amendment A20 are that amendment.
- A4: enumeration only, no globs. There is no prefix expansion of
  `docs/evidence/`, `tests/gateway/`, or `tests/unit/`.
- A2 (ii): the registration is consulted only on the ROTATION path; NORMAL-path
  classification is unchanged.
- A2 (i): non-member production `src/` remains outside the allowlist. A20 adds
  no production `src/` path.

## 4. Negative proof

The A20 suite in `tests/cli/test_merge_cli.nim` proves the bound:

| observation | expected |
|---|---|
| the local PR-B delta (31 paths) | `ROTATION`, `allowlistOk=true`, no reason code |
| the A20 amendment delta (prereg + ADR + `merge_cli.nim` + test companion) | `ROTATION`, `allowlistOk=true` |
| an unregistered sibling under each registered directory | `ROT_ALLOWLIST`, `allowlistOk=false` |
| a NORMAL delta containing a registered test path | `NORMAL`, registration inert |
| the local delta with a stale pin@H | `ROTATION`, `ROT_NEW_PIN` |

The sibling checks include
`docs/evidence/rotation_allowlist_phase1b_other.md`,
`tests/gateway/verified_set_hydration_test_extra.nim`, and
`tests/unit/cert_reconcile_test_extra.nim`. Exact string match, not a prefix,
is the registration rule.

## 5. Residual fact

A20 restores only the landability of PR-B. It does not add PR-C
(`ax report --json` subject binding), PR-D/PR-E, or any VKD claim. The B1
AxiomSpec reuse removal is a code-contract change in existing closure members;
it is not a new trust-surface membership. The merge-group verdict must confirm
exactly the seven companion paths above; an unexpected outside path is a new
measurement, not an implicit approval.

## 6. Landing record (slot)

- PR: to be assigned
- Approver: wintrover; Approval date: 2026-12-11; Basis: the owner's explicit
  point-in-time approval for this PR-B landing in the 2026-12-11 session (no
  blanket or standing approval).
- Expected command: `gh pr merge <PR> --merge` after the new head is green
- Expected path: `TRUST_SURFACE_MODIFIED` -> dry-run exit 0 -> normal queue