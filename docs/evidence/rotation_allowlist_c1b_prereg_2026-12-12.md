# Rotation allowlist preregistration for Amendment A22 (C1b subject admission)

- Date: 2026-12-12
- Base: `5088a160773e287bb2200b54ad69a7761c995ee5`
- Workstream: `workstream/697-c1b-subject-admission`
- Decision: ADR-0025 Amendment A22
- Approval: wintrover (owner, sole `@Archright/architect`), explicit point-in-time approval of the C1b plan in the 2026-12-12 session.

## Rotation subject

Every run-level PASS requires both of the following preconditions to hold:

1. execution-identity binding (existing §17.1), and
2. run-subject binding (new §17.2): a measurable commit/tree was recorded by the run and, on the read path, still matches the current commit/tree.

An unbound PASS is demoted to `INCONCLUSIVE`, `gateVerdict=FAIL`, exit 1. Non-PASS rules are unchanged; subject binding can never promote a non-PASS fact.

## Candidate delta (enumerated)

Closure members (changed; already allowed by membership):

- The prove path sets the `subjectBound` argument in `src/cli/axiom_engine.nim`.
- The report read path re-decides the subject in `src/cli/report_cli.nim`.
- The PASS precondition is enforced in `src/verification/obligation/verification_decision_authority.nim`.
- The A22 allowlist amendment is in `src/cli/merge_cli.nim`.

`src/verification/report_engine.nim` already supplies the C1a subject observation and is unchanged.

Already-allowed companions:

- `config/trusted_checker_closure.json` (rotation pin)
- `src/generated/type_registry_metadata.json` (A6)
- `tests/unit/report_engine_test.nim` (A7)
- `tests/cli/test_merge_cli.nim` (A2)
- `docs/adr/**` (`RotationAdrGlob`)

A22 companions (the only outside paths):

- `docs/spec/execution_accounting_contract.md`
- `docs/evidence/rotation_allowlist_c1b_prereg_2026-12-12.md`

## Expected admission measurement

The merge-group `ROT_ALLOWLIST` verdict must report exactly these two outside paths and `allowlistOk=true`. An unexpected outside path is a new measurement requiring explicit correction before landing.

## Verification evidence

- `tests/unit/report_engine_test.nim` suite `run-subject admission (VDA, §17.2 subject binding)` covers:
  - execution-path fresh PASS demoted when `subjectBound=false`;
  - restored-path fresh PASS demoted when `subjectBound=false`;
  - re-binding demotes a recorded PASS and preserves a matching PASS;
  - a non-PASS fact (FAIL) is never promoted.
- The existing §17.1 identity tests remain unchanged.
- `make check-arch`, `make check-type-registry-drift`, `make quality-ratchet`, and `bin/axiom-gate commit` are run before landing.
