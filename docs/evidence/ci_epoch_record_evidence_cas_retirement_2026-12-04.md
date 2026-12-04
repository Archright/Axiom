# CI Epoch Record - Evidence CAS runtime retirement (N+18, 2026-12-04)

- **Status**: landed as PR #1020. Landing commit A is
  `d1f1d76e0816804f786eed62ca71af137bed33ac`; orchestrator pin rotation is
  commit B; merge OID is `22ef4da08f04f94696f7c10f5b294f35142c7107`
  (merged `2026-12-04T09:23:18Z`).
- **Branch**: `workstream/evidence-cas-local-only-purge-v2`
- **Previous frozen epoch**: `d010e1d8b493de0b9be2d9301a18a8ac37483df7`
  (merge of PR #1013; immutable commit object, not a moving tag).
- **Preparation base tip**: `d0f3f6cb29a6681caa99d18e46a2be5ef933b284`
  (merge of docs-only PR #1012; no trust-surface content change).
- **New epoch**: `N+18`, `ci-migration`.
- **Change class**: execution-boundary retirement (Evidence CAS + judgment-plan
  CI paths). Not a prose-only change.

## §1. Boundary changes

| Surface | Change |
|---|---|
| `.github/workflows/admission-check.yml` | Removed lane judgment/evidence artifact downloads, B/M execution accounting, attest CAS arming, `SCOPE_SL15` plus attest `GITHUB_TOKEN`, attest record loop, evidence/judgment uploads, and every `sl15=SL-15` slice-engine spec. The witness chain executes fresh; no evidence record is emitted. |
| `.github/workflows/certificate-mint.yml` | Removed P7b, P7c, P7c-x and `MINT_EVAPPEND`/`MINT_JUDGAPPEND`/`MINT_JUDGAPPENDX`; no evidence-cas read or append remains. |
| `tools/ci/ci_acceptance_collect.nim` | Artifact allowlist reduced to `admission-verdict-`, `admission-check-`, `subject-certificate-`. |
| `config/policy/epoch_manifest.json` | N+18; SL-15/SL-18 moved from implemented to `retiredSlices`; pin moved to `b3a0f0f573a074503b93013ab9f4f5b52616c71a`. |
| `config/trusted_writer_set.json` | `trustedAdmissionWorkflowSha` moved to `b3a0f0f573a074503b93013ab9f4f5b52616c71a`. |
| `config/trusted_checker_closure.json` | Values-only refresh for the changed checker-closure members; membership unchanged. |
| `.github/workflows/admission-gate-v2.yml` | Callee pins (attest, verdict, mint-prepare, mint-publish) rotated to landing commit `d1f1d76e0816804f786eed62ca71af137bed33ac`. |
| `src/gate/slice_catalog.nim` | Added `retired`/`retiredScopeKeys`; SL-15/SL-18 retired, both authorizing only `sl15`. |
| `tools/ci/epoch_transaction_gate.nim` | Six-field manifest schema, retired partition, retired scope-key attribution, and pinned/non-pinned engine retirement checks. |
| `src/verification/attestation_orchestrator.nim` | CAS-only types/functions removed; witness-only path re-executes fresh. |
| `src/verification/judgment_cas.nim` | Live plan/attest reuse wrappers use the local ledger; the module remains for M-tree identity and validator tests. |
| `src/cli/evidence_cli.nim` | Local-only append/lookup; absent local root fails closed. |
| `src/cli/rust_lane_cli.nim` | Local-only extraction provenance; no token fallback. |
| `src/cli/cert_cli.nim` | `judgment-plan` removed; `judgment-subjects` remains. |

## §2. Binding record

- `admission-check.yml` blob at the prepared head:
  `b3a0f0f573a074503b93013ab9f4f5b52616c71a`
- `certificate-mint.yml` blob at the prepared head:
  `1cfaf11f423f51a61b7be77a4a80dd473e207b2b`
- Orchestrator callee pin at commit B:
  `admission-gate-v2.yml` calls both callees at landing commit
  `d1f1d76e0816804f786eed62ca71af137bed33ac`.
- TWS pin, manifest pin and the admission blob are equal at the prepared head.
- The TWS/closure re-anchor is values-only; no closure member was added or
  removed. Dry-run at the prepared head: `OK no-drift`.
- Retired slices: `SL-15`, `SL-18`. Both authorize only scope key `sl15`; the
  admission engine loses 5 step-level scope conditions and certificate-mint
  loses 3, with `[slice-engine]` step counts unchanged (4 and 2).

## §3. Observed verification

| Command | Observation |
|---|---|
| `test_epoch_transaction_gate_retirement.nim` | 5/5 OK (catalog retirement, manifest mismatch, active-key removal, named-key authorization, wrong-key rejection). |
| `epoch_transaction_gate --diff d0f3f6cb d1f1d76e` | Exit 0; catalog/manifest/engine equality PASS, base and head pin legs PASS; certificate-mint scope conditions 14 -> 11. |
| `reanchor_pin --ref d1f1d76e` | Exit 0; `OK no-drift`. |
| `axiom-gate commit` (landing commit A) | Phase 2c `make test` PASS (native WSL worktree); Phase 2d spec drift PASS; commit created. |
| `test_ci_acceptance_collect.nim` | Exit 0 (three-prefix surface). |
| `test_local_git_ledger_transport.nim` | Exit 0 (includes nested default-path creation). |
| `test_evidence_ledger.nim` | Exit 0 (E1-E12; CAS conflict/tamper cases fail closed). |
| `test_judgment_execution_records.nim` | Exit 0 (all groups green). |
| `test_judgment_cas.nim` | Exit 0; all judgment CAS tests PASSED. The changed-tree drill skips because the pinned probe commits are absent from this clone. |
| `test_judgment_set_derivation.nim` | Exit 0; 2,583 `.nim` files censused. |
| `test_admission_venue_split.nim` | Exit 0: 24 OK, 0 FAILED, 1 freeze-tag skip. |
| `test_admission_check_stages.nim` | Exit 0: 11 OK, 0 FAILED (includes the N+17 `sha256:<64-hex>` base-artifact digest assertion). |
| `rust_lane_cli_acceptance_test.nim` | Exit 0; charon-dependent extraction suites skipped because charon is absent; the charon-absent fail-closed suite passes. |
| `bin/ax` build (WSL Nim 2.2.10) | Compiles (`v0.6.8`). |
| `AXIOM_ALLOW_TYPE_REGISTRY_WRITE=1 bin/hermetic_build` | Exit 0; all hermetic checks pass; type registry idempotent. |
| PyYAML parse on both changed workflows | OK. |
| Final `grep` for `sl15|SL-15|EVIDENCE_CAS|JUDGMENT_CAS|evidence-record|judgment-record|judgment-decision|judgment-evidence|go-judgment|go-exec-records|AXIOM_JUDGMENT` on the two changed workflows | No matches. Repo-wide residual occurrences are retired constants, negative-control fixtures, and historical documentation, not live workflow wiring. |

## §4. Not observed / UNKNOWN

- Landing commit A is `d1f1d76e0816804f786eed62ca71af137bed33ac`; the
  predecessor reconstruction used `bc3356af944484cf0f98af67020f1fcc7cde0e47`
  for the pre-record closure check. Commit A is the commit bound by the
  orchestrator pin in commit B. Landed as PR #1020 at head
  `19a2dbdf3713c54eb0060cb7afa04433010b3bc1`; merge commit
  `22ef4da08f04f94696f7c10f5b294f35142c7107`.
- Remote `refs/heads/axiom/evidence-cas` was deleted after the merge queue
  drained (observed tip before deletion
  `c054d9ceb808d56c66479e4db0a1aaff5704981b`); only its target was removed
  from ruleset `27466866`, then the ruleset was restored.
- No claim is made about GitHub physical object purge (GC/forks/PR refs).
- The local `proofs/.lake/build/bin/ircheck` and `IR/AxiomIRExpr.olean` built in
  the preserved worktree were reused via a temporary symlink for this
  verification. The full CI matrix remains the merge-admission authority; local
  targeted tests are supporting evidence only.
- The break-glass landing record is
  `docs/evidence/breakglass_trust_surface_landing_2026-12-04_1020.md`.