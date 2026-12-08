# TrustedWriterJobs R3 (audited rotation 2) - evidence record

> Status: complete. This evidence record is final, and the merge-group observation is appended in the issue closure comment.
> Date: 2026-12-08 (UTC transaction time 2026-12-08T03:32Z)
> Issue: #385 / DEBT#557
> Design contract: `docs/spec/385_trusted_writer_jobs_design.md` (R3 is section 0.5, section 3 step 4, and section 6.1)

## Preconditions (verified on `main @ 6ad63ebe`, re-verified after merging `6b8cecc8`)

- `config/trusted_writer_set.json` carried `trustedWriterJobs: []` (R1 merge `5baaa292c45dd398407fe0c79308e2a936dbdb00`; evidence `docs/evidence/axiom_trusted_writer_jobs_r1_2026-12-06.md`).
- App `5795152` accepted-schema extension observed (probe PR #1064, App check run `146068052021`; evidence `docs/evidence/axiom_admission_verifier_tws_schema_deploy_2026-12-06.md`).
- `merge_group` producer landed (PR #1073, merge `fa9d3401`; observed run `47678071339`); job name `verify-trusted-writer-set`.
- Rulesets before: `27097366` had 6 required contexts, `27525972` had 1 (`admission-check`); both had `bypass_actors=[]` and `enforcement=active`.

## Re-measurement immediately before grant (Nim gate, `--root . --json`)

`ok=true`, `reasons=[]`, `notes=[]` after declaration; the observed set was exactly:

```
.github/workflows/admission-gate-v2.yml#mint-prepare
.github/workflows/admission-gate-v2.yml#mint-publish
.github/workflows/certificate-mint.yml#publish
```

Pre-grant live observation (empty declaration): the shell gate passed with a note -
`job-level contents:write holders observed without a declared trustedWriterJobs set (3)`.
No fourth writer was introduced by #710 or #1097 (the admission-check jobs hold `contents: read`).

## Grant (R3)

- Declared value (`config/trusted_writer_set.json`): the exact three identities above, sorted.
- PR #1100 `config(385): grant the measured trustedWriterJobs set (R3)`, head `704fd28e48b8c30b84904bbb3b90270fe41aabf0`, base `6b8cecc8af3a87446e256842b42317ce3452bca7`.
- App preflight observation at head: `trust_surface=FAIL ... reasons=tws_protected_field:trustedWriterJobs` (the designed rotation-2 trigger; the App schema admits the field but protects value changes).
- Audited break-glass window: rulesets snapshotted (`27097366` sha256 `d924a41030705567a6c1bf62f3da4fab82f1fa467fbde3f98c563528783345f9`; `27525972` sha256 `c53268d629fba58d7c793fb1f6024a5c3b4d224325d9be84d61a534592389622`), bypass actor `53123826` set, `gh pr merge 1100 --merge --admin --match-head-commit 704fd28e...`, restore.
- Merge commit `2970c39440e2db2606e4a6dc39b0863f313ac06c` at `2026-12-08T03:32:09Z`; readback `bypass_actors=0`, `current_user_can_bypass=never`, `rules_identical=true` on both rulesets.
- Landed tree equality: `2970c394^{tree} == 704fd28e^{tree} == bf682305bbb370b894191fc6dcb9f09535f4c805`.

## Verification on the landed tree

- `./build/trusted_writer_set_gate --root . --json`: `ok=true`, `reasons=[]`, `notes=[]`, `jobWriters == declaredWriterJobs` (3).
- `bash tools/ci/verify_trusted_writer_set.sh`: PASS - `3 observed, 3 declared` (no note; the R3 live switch is active).
- `make check-epoch-transaction`: PASS - 4-way aligned, epoch `N+21` (the TWS value grant is not a pin-bound field; no epoch rotation).
- `bin/reanchor_pin --ref HEAD`: no-drift.
- `tests/ci/test_trusted_writer_set_gate.nim`: 28/28 OK, 0 failed.

## Required-context promotion (7th context)

- Ruleset `27097366` updated by PUT: added `verify-trusted-writer-set` with `integration_id=15368`, preserving every other field (`rules_equal_except_new_context=true`).
- Readback: 7 contexts -
  `admission-check, axiom-operational-slice, bsec-integrity, generation-acceptance, publication-integrity, readiness-verdict, verify-trusted-writer-set`;
  `bypass_actors=0`, `enforcement=active`.
- `27525972` unchanged (single context `admission-check`).
- The merge-group producer is exercised by this evidence PR's queue admission; the run id and
  the green `verify-trusted-writer-set` check are recorded in the issue #385 closure comment.

## References

- `docs/spec/385_trusted_writer_jobs_design.md` (sections 0.5, 3 step 4, 6.1, 7)
- ADR-0049 (Option 2, step 4), ADR-0042 Amendment A1, ADR-0052 (issue-based debt authority)
- The relevant contract files are the trusted writer set configuration file, the Nim gate source file, the shell gate script, and the trusted writer set workflow definition.