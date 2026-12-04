# Issue #699 / DEBT#556 implemented-versus-residual boundary (2026-12-04)

Status: evidence only. This record states which part of issue #699 is implemented
at the record base and which part remains. It does not close, reopen, or relabel
issue #699, and it changes no workflow, test, or policy file.

- Issue: #699, also tracked as DEBT#556, at https://github.com/Archright/Axiom/issues/699
- Subject: the `mint-prepare` consume path in `.github/workflows/certificate-mint.yml`
- Record base commit: `f2d71e22fd28284bcbccce19881766789f5b0870`
- Decision owner: the human architect, who selected deferral of the artifact
  execution removal. The decision is recorded on issue #699.

## 1. Implemented at the record base

All checks in this section are fail-closed. The step runs with `set -euo pipefail`
and a fail function, and it is limited to the landing venue.

- Required inputs `baseArtifactId`, `baseArtifactDigest`, `baseManifestSha256`, and
  `expectedSignerDigest` are present and format validated at
  `.github/workflows/certificate-mint.yml:711-727`.
- Exactly one non-expired artifact named `admission-check-base-artifacts` is
  required, and the run artifact id must equal the producer output at `:772-777`.
- The artifact REST object is bound by id, name, expiry, digest, workflow run id,
  and head SHA at `:783-787`.
- The downloaded zip digest must equal the producer artifact digest at `:799-801`.
- The downloaded zip is verified with `gh attestation verify` against the signer
  workflow, signer digest, and source digest at `:803-811`.
- All of those checks precede the unzip at `:813`.
- Manifest identity, the exact seven-file manifest set, the exact eight-file
  extracted set, the absence of symlinks and unsafe paths, per-file digests, and
  the build SHA binding are checked at `:815-852`.

The producer side is the `Attest base-built artifact` step in
`.github/workflows/admission-check.yml`. The job grants `id-token: write` and
`attestations: write` at `admission-check.yml:269-270`, and the attestation step is
at `:669-681`.

## 2. What the implemented checks establish

The zip consumed by `mint-prepare` is the exact byte sequence uploaded by the
`build-base-artifacts` job of the same run. It carries a build-provenance
attestation whose signer is the reusable workflow at the caller-pinned commit over
the run source digest. The artifact is no longer consumed on run id, name, or
digest equality alone.

## 3. Residual

Artifact bytes are still installed and executed on this path.

- Artifact `bin/ax` is installed into `$GITHUB_WORKSPACE/bin/ax` at
  `certificate-mint.yml:857`.
- Artifact `proofs/.lake/build/bin/ircheck` is installed at `:862`.
- The installed `bin/ax` is executed as `bin/ax cert attest --sign` at `:1253`.

The issue acceptance criterion that no artifact-supplied bytes execute in a job
whose output feeds the ledger writer remains unsatisfied.

The attestation is still produced in the same run. What changed is that the
consumer now verifies it against a pinned signer identity before extraction. The
artifact is same-run and attestation-verified, not independently built. The
defect is narrowed from an artifact of unverified provenance being executed to an
artifact of verified same-run provenance being executed.

The publish stage already resolves `bin/ax` without executing artifact bytes at
`:1839` and later. The residual is scoped to the `mint-prepare` consume path. This
record makes no claim that the publish approach is sufficient for prepare.

## 4. Evidence

- Positive run `47325157191` was created at `2026-12-04T11:25:51Z` on merge-group
  commit `5051177e9014535f6e29a148d53e63796a21bc12`. It completed successfully at
  `2026-12-04T11:31:38Z`. The jobs `attest / build-base-artifacts`,
  `mint-prepare / prepare`, and `mint-publish / publish` all succeeded.
- The negative-artifact proof is recorded in issue comment
  https://github.com/Archright/Axiom/issues/699#issuecomment-7412518142. It used a
  one-byte mutation, observed the digest failure before unzip, install, or
  execution, and separately confirmed that a wrong signer digest is rejected. This
  is a local harness result, not a committed test.
- At the record base, no test under `tests/ci` and no tool under `tools/ci`
  references `MINT_BASEART` or the mint attestation command. The consumer checks in
  section 1 therefore have no committed test.

## 5. Scope integrity

- No workflow, test, or policy file was changed by this record.
- Issue #699 was not modified by this file. The deferral is recorded in the issue
  comment and read back separately.
- This record does not claim that issue #699 is fixed, and it does not claim a
  remediation for the residual.
- No live production T2 probe or ruleset mutation was performed for this record.
