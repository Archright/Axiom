# Tombstone - GitHub evidence-cas runtime generation (2026-12-04)

- **Status**: effective. The N+18 retirement merged as PR #1020; merge OID
  `22ef4da08f04f94696f7c10f5b294f35142c7107`.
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

The remote `refs/heads/axiom/evidence-cas` was deleted after the merge queue
drained. Observed tip at preparation time
`5edcd2351287c80f6293891b0903edd498dd937b` (2,949 commits); observed tip
immediately before deletion
`c054d9ceb808d56c66479e4db0a1aaff5704981b`. Only that ref's target was
removed from ruleset `27466866`; the certificate and attestation targets
remain. Physical object purge is UNKNOWN and is not claimed.