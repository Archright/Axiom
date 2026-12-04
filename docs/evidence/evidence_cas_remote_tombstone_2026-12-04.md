# Tombstone - GitHub evidence-cas runtime generation (2026-12-04)

- **Status**: prepared. Effective at the merge of the N+18 retirement PR; the
  merge OID is not yet assigned.
- **Retired generation**: the GitHub-backed Evidence CAS runtime used by
  `admission-check` (evidence HIT/MISS planning and record emission) and
  `certificate-mint` (P7b evidence append, P7c/P7c-x judgment append).
- **Successor**: process-local evidence ledger only
  (`AXIOM_LEDGER_LOCAL_GIT_DIR`, else
  `$AXIOM_STATE_DIR/.axiom/ledger/evidence-cas.git`). The local ledger is not a
  CI artifact, certificate authority, or acceptance authority.

## Authority

This tombstone records termination. It grants no required-check exemption, no
trust-gate bypass, and no verification exemption. Required contexts, App
identity, and GitHub merge authority are unchanged.

## Terminated surfaces

- `.github/workflows/admission-check.yml`: lane judgment/evidence artifact
  downloads, B/M execution accounting, attest CAS arming, `SCOPE_SL15` and
  attest `GITHUB_TOKEN`, attest evidence/judgment record loop, and
  evidence/judgment uploads.
- `.github/workflows/certificate-mint.yml`: P7b, P7c, P7c-x, and their append
  tokens.
- `admission-verdict-*`, `admission-check-*`, and `subject-certificate-*`
  remain the only accepted CI artifact prefixes.
- SL-15 and SL-18 are retired catalog slices; no admission or certificate-mint
  step may consume them again without a new epoch promotion.

## Surviving authorities

- Certificate publication: `certificate-mint` and
  `refs/heads/axiom/certificates`.
- Attestation publication: `refs/heads/axiom/attestations`.
- Judgment identity/validator library: `src/verification/judgment_cas.nim`,
  retained for M-tree identity and execution-record tests only.
- Local evidence ledger: process-local, no network, no fallback to the retired
  GitHub path.

## Remote state

The remote `refs/heads/axiom/evidence-cas` (observed tip at preparation time
`5edcd2351287c80f6293891b0903edd498dd937b`, 2,949 commits) is NOT deleted by
this tombstone. Post-merge operation: delete that ref and remove only its
target from ruleset `27466866`; keep the certificate and attestation targets.
Physical object purge is UNKNOWN and is not claimed.