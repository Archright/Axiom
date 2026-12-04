# CI Epoch Record - #699 artifact producer identity binding (2026-12-04)

- **Issue:** #699 (DEBT#556). Epoch rotation for `.github/workflows/admission-check.yml` plus the certificate-mint BASEART consumer.
- **Branch:** `fix/699-artifact-provenance` (base `main` = `b57d164df09832eb9a838e7510b7bd5c3ddf53e8`).
- **Change class:** admission artifact producer identity binding + exact-set manifest verification. The producer already exposes `artifact-id`/`artifact-digest`; this change exposes them through workflow-call outputs and consumes the producer values in `certificate-mint.yml`.

## Files

| File | Change |
|---|---|
| `.github/workflows/admission-check.yml` | add `workflow_call` outputs + job outputs for artifact id, artifact digest, and manifest sha256; emit the manifest sha256 from the same step |
| `.github/workflows/certificate-mint.yml` | require `baseArtifactId`/`baseArtifactDigest`/`baseManifestSha256` on the landing consume path; verify artifact object identity (id/name/run/head/digest), manifest identity, exact seven-file manifest set, exact eight-file extracted set, and no symlink/path-traversal members |
| `.github/workflows/admission-gate-v2.yml` | forward `needs.attest.outputs.baseArtifact*` to the mint prepare call; pin both callees to `3bfb0c3bda49598347ddf023284699cc3ebaf85a` |
| `config/trusted_writer_set.json` | `trustedAdmissionWorkflowSha`: `b8bace9e06c56cd8b36394a926085387586843a5` -> `e1c5d41c48e2693de4bf0322446988b91a75d67b` |
| `config/policy/epoch_manifest.json` | `productionExecutionPin`: same rotation; `ciEpochId`: `N+15` -> `N+16` |

New `admission-check.yml` blob sha: `e1c5d41c48e2693de4bf0322446988b91a75d67b`.

The whole-artifact digest remains a transport/object identity, not the content authority: the content authority is the exact per-file manifest set plus the producer-observed manifest digest and artifact object binding.

## Verification

- PyYAML `safe_load`: OK for all three workflows.
- `tools/ci/validate_workflow_shell.sh`: PASS (283 run blocks, 0 failures).
- `tests/ci/test_admission_check_stages.nim`: PASS.
- `bin/epoch_transaction_gate --diff b57d164df HEAD`: PASS. Gate note: `certificate-mint.yml` scope-gate surface is non-decreasing (14 -> 14 scope conditions, 2 -> 2 slice-engine steps); PR body must declare implemented-scope repair check (c).
- `check-repository-surface`: PASS (base policy v113; 5 modified paths, no additions/deletions).
- `git diff --check`: clean.
- Known pre-existing diagnostic drift: `test_admission_venue_split.nim` expects a `(P3) Bin/ax ...` step name that does not match the base workflow step name. The same mismatch is present at base `b57d164df`; this change does not touch that step name.

## Trust / landing

`admission-check.yml`, `config/trusted_writer_set.json`, and `config/policy/epoch_manifest.json` are App trust-surface members. Landing requires the audited MUST-T2 break-glass lane and queue state restoration to `bypass_actors=[]` after landing. The wrapper callee pins are advanced in a separate commit to the revision that contains the new callee definition.