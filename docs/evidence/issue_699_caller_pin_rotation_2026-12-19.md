# Issue #699 / DEBT#556 remediation PR B: caller pin rotation (2026-12-19)

Status: evidence record for the #699 caller pin rotation PR.

- Issue: #699, also tracked as DEBT#556, at https://github.com/Archright/Axiom/issues/699
- PR A: #1360, merged at `dfa44ff9edfd11143f13b04b4f80e031243924ca`
- Subject: `.github/workflows/admission-gate-v2.yml` mint caller wrappers

## 1. Change

PR A landed the certificate-mint prepare trusted B supply fix and removed four
`workflow_call` inputs and the prepare job `attestations: read` permission from
`.github/workflows/certificate-mint.yml`. This PR rotates the caller to that
merge commit:

- both `mint-prepare` and `mint-publish` `uses:` pins rotate from
  `304f67fe6ae5c8f963bdac836100af9d11c2ad82` to
  `dfa44ff9edfd11143f13b04b4f80e031243924ca`;
- the four retired `with:` inputs `baseArtifactId`, `baseArtifactDigest`,
  `baseManifestSha256`, and `expectedSignerDigest` are removed from the
  `mint-prepare` call;
- the job-level `attestations: read` grant is removed from both `mint-prepare`
  and `mint-publish`;
- the callee pin history and permission comments are updated to name the N+25
  rotation.

No epoch manifest value, Trusted Writer Set value, admission-check blob,
SliceCatalog entry, trust surface manifest path, or required-check set changes.
The caller `admission-gate-v2.yml` is a plain trust-surface manifest member, so
a mismatch-only diff auto-admits at the merge group venue (ADR-0054 section 4).

## 2. Live proof

The rotation PR runs `mint-prepare` and `mint-publish` against the new callee
commit with the caller-side cleanup in place, because `workflow_call` resolves
the pinned SHA directly. Success of `mint-prepare / prepare` and
`mint-publish / publish` on the PR and merge-group requests is the live proof
that the retired inputs and permission are no longer required and that prepare
resolves `bin/ax` from the trusted B supply.

## 3. Official references

- GitHub Actions reusable workflow inputs and caller validation:
  https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#onworkflow_callinputs
- GitHub Actions `workflow_call` permission model:
  https://docs.github.com/en/actions/reference/workflows-and-actions/reusable-workflows
- GitHub Actions workflow permissions:
  https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#permissions

## 4. Local verification

- YAML parse of `.github/workflows/admission-gate-v2.yml` passes.
- `make local-verify-static-ci` passes all declared static gates.
- `bash tools/ci/validate_workflow_shell.sh` passes with zero failures.
- `bash tools/ci/verify_trusted_writer_set.sh` passes.
- `bash tools/ci/git_access_scan.sh` passes.
- `make check-arch` and `make check-quality-gate` pass.
- `bin/reanchor_pin --ref HEAD --repo .` reports no closure drift.
