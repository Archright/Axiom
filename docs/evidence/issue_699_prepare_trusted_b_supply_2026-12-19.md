# Issue #699 / DEBT#556 remediation: mint prepare trusted B supply (2026-12-19)

Status: evidence record for the #699 remediation PRs.

- Issue: #699, also tracked as DEBT#556, at https://github.com/Archright/Axiom/issues/699
- Subject: `.github/workflows/certificate-mint.yml` prepare job trusted supply
- Prior record: `docs/evidence/issue_699_implemented_vs_residual_boundary_2026-12-04.md`
  (documents the residual: artifact `bin/ax` and `ircheck` installed and executed
  in `mint-prepare`).

## 1. Residual closed by this change

The prepare job no longer consumes the admission lane `build-base-artifacts`
artifact (`admission-check-base-artifacts`). The consumed manifest was a member
of the artifact it authenticated, so the binding was self-referential and a
same-run artifact-name race could substitute executable bytes feeding the ledger
writer (the exact residual recorded in the 2026-12-04 boundary record).

Removed from `.github/workflows/certificate-mint.yml`:

- `workflow_call` inputs `baseArtifactId`, `baseArtifactDigest`,
  `baseManifestSha256`, and `expectedSignerDigest`;
- prepare job-level `attestations: read` permission (no attestation lookup any
  more);
- the landing-gated step `[mint] Consume admission B-built bin/ax` (run-scoped
  artifacts API list/object, artifact zip download, `gh attestation verify`,
  unzip, manifest check, `bin/ax` and `ircheck` install).

Added in prepare:

- toolchain restore step `Restore trusted B supply (setup-axiom-toolchain --
  exact-key B layer)` with `id: toolchain`, `provision-scope: 'full'`, and
  `skip-a-restore: 'true'` (the same restore contract as publish `(P3)`, so the
  B-layer key namespace stays byte-identical to the cache writers);
- landing- and `scope_sl12`-gated step `[mint] Trusted B supply (bin/ax: cache
  exact-hit + provenance | B-checkout build)` that resolves `bin/ax` from the
  trusted B supply only:
  1. B-layer exact hit (`steps.toolchain.outputs.b-cache-hit == true`) and the
     restored `bin/ax` passes `--check-provenance` against the B checkout; or
  2. purge residual payloads, assert `git rev-parse HEAD == B`, build with
     `make -f ci/checker.mk ci-compile-ax`, and re-assert `--check-provenance`,
     then probe `--version`.

`cert attest --sign` runs no kernel or ircheck worker (see
`src/verification/attestation_witness.nim` `witnessObservation` and
`src/cli/cert_cli.nim` `runSignWitnessCli`), so prepare no longer installs
`proofs/.lake/build/bin/ircheck`.

## 2. Negative and positive contract

The committed test `tests/ci/test_mint_prepare_trusted_supply.nim` (registered in
the Makefile `test-unit` list) pins:

- prepare declares none of the four retired inputs and no `attestations`
  permission;
- no prepare run body references the base artifact, `MINT_BASEART`,
  `gh attestation verify`, or the retired consume step;
- the trusted supply step is landing- and `scope_sl12`-gated and precedes `(4)`;
- executed verbatim with stubs: cache exact-hit plus provenance uses the cache
  path with no build; a cache payload that fails provenance is rejected, purged,
  and rebuilt from B; a cold build with `HEAD != B` fails closed before `make`;
  a cold build whose output fails provenance fails closed; the normal B-built
  path succeeds.

## 3. Caller rotation (PR B)

The caller `.github/workflows/admission-gate-v2.yml` still pins the previous
callee commit and passes the four retired `with:` inputs plus `attestations:
read`. Because the pinned callee commit still declares them, this PR (PR A) lands
first without touching the caller. PR B rotates the `mint-prepare` and
`mint-publish` caller pins to the PR A merge commit and removes the four `with:`
inputs and the caller `attestations: read` grant. The live `merge_group` proof is
the PR B merge queue run, which executes the new callee without artifact
consumption.

## 4. Official references

- GitHub Actions reusable workflow inputs and caller validation:
  https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#onworkflow_callinputs
- GitHub Actions `workflow_call` permission model:
  https://docs.github.com/en/actions/reference/workflows-and-actions/reusable-workflows
- GitHub artifact attestations verification:
  https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/use-artifact-attestations

## 5. Verification recorded on this branch

- `nim c -r tests/ci/test_mint_prepare_trusted_supply.nim` - PASS (6/6)
- `nim c -r tests/ci/test_setup_toolchain_skip_a_restore.nim` - PASS
- `nim c -r tests/ci/test_admission_venue_split.nim` - PASS (freeze-tag artifact
  surface test skipped locally, unchanged from before)
- `nim c -r tests/ci/test_setup_toolchain_a_nimble_closure.nim` - PASS
- `nim c -r tests/ci/test_certificate_mint_d6_predicate.nim` - PASS
- `bash tools/ci/validate_workflow_shell.sh` - PASS (308 run blocks, 0 failures)
- `bash tools/ci/git_access_scan.sh` - PASS (0 history/parent access)
- `bash tools/ci/verify_trusted_writer_set.sh` - PASS

This record makes no claim about the pending caller pin rotation (PR B) or a
live merge queue run before that PR lands.
