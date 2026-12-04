# CI Epoch Record - #699 BASEART digest canonicalization (2026-12-04)

- **Issue:** #699 (DEBT#556). Epoch rotation for `.github/workflows/admission-check.yml`.
- **Branch:** `fix/699-baseart-digest-prefix` (base `main` = `a058d617e111c7df7c4f97e4704cb29ea9fd0364`).
- **Trigger:** the first ordinary `merge_group` landing after #1011, run `47270823814`, failed in `mint-prepare / prepare` at `MINT_BASEART: FAIL -- baseArtifactDigest '78f40f...' is not sha256:<64-hex>`. The producer forwarded the bare `actions/upload-artifact` output, while the agent compared it verbatim to the REST artifact object's `sha256:`-prefixed digest.
- **Change class:** producer-output canonicalization only. The BASEART identity binding, exact manifest set, and consumer checks introduced by #1011 are unchanged.

## Files

| File | Change |
|---|---|
| `.github/workflows/admission-check.yml` | `build-base-artifacts` job output `artifact_digest` now prefixes the pinned action's bare SHA-256 with `sha256:` |
| `config/trusted_writer_set.json` | `trustedAdmissionWorkflowSha`: `e1c5d41c48e2693de4bf0322446988b91a75d67b` -> `ba4a4c28dfa99b5d807220d52a91f9777f6de1e1` |
| `config/policy/epoch_manifest.json` | `productionExecutionPin`: same rotation; `ciEpochId`: `N+16` -> `N+17` |
| `.github/workflows/admission-gate-v2.yml` | callee pins rotate to the commit that contains this workflow change |
| `tests/ci/test_admission_check_stages.nim` | pins the canonical `sha256:<64-hex>` producer output expression |
| `docs/spec/github_artifact_attempt_quirks.md` | records the action-output versus REST-object digest format difference (Q4) |

New `admission-check.yml` blob sha: `ba4a4c28dfa99b5d807220d52a91f9777f6de1e1`.

## Verification

- PyYAML `safe_load`: OK for the changed workflows.
- `tools/ci/validate_workflow_shell.sh`: PASS.
- `tests/ci/test_admission_check_stages.nim`: PASS.
- `bin/epoch_transaction_gate --diff a058d617e111c7df7c4f97e4704cb29ea9fd0364 HEAD`: PASS.
- `check-repository-surface`: PASS.
- `git diff --check`: clean.
- Known pre-existing diagnostic drift: `test_admission_venue_split.nim` expects a `(P3) Bin/ax ...` step name that does not match the base workflow step name. The same mismatch is present at base `a058d617e111c7df7c4f97e4704cb29ea9fd0364`; this change does not touch that step name.

## Trust / landing

`admission-check.yml`, `config/trusted_writer_set.json`, and `config/policy/epoch_manifest.json` are App trust-surface members. Landing requires the audited MUST-T2 break-glass lane and queue state restoration to `bypass_actors=[]` after landing. The orchestrator callee pins are advanced in a separate commit to the revision that contains the new producer output.