# Verified-count projection (contract G2)

Status: normative contract. The enforcement owner is `src/verification/state_manager.nim`, and this document defines the rule that code must follow.
Debt: `DEBT#429` is the contract-preservation audit recorded on 2026-08-23.

## One-line invariant

A verified count is a projection of node outcomes, not of evidence rows.

## Authority table

| Projection of the value | Source of truth | Deduplication key | Consumers of the value |
|---|---|---|---|
| `summary.verified` | the canonical count computed by `canonicalVerifiedNodeCount` over proof-state node outcomes | deduplicated by `nodeId`, or by `modulePath::functionName` when the node id is absent | the report, the status output, and the `wf_state` projection |
| `summary.netVerifiedFunctions` | orchestration kernel-scope cumulative count | kernel node | `axiom_engine` |
| `metrics.vkd.verified` | `proof_integrity.isVkdAdmissible` | `modulePath::functionName` plus `identityDigest` | baseline snapshot, VKD |

`summary.verified` and `metrics.vkd.verified` are **not interchangeable**: the
former is a per-node-outcome projection, the latter is a kernel-symbol
admission projection with its own dedupe unit.

## Rules

1. Vacuous and tautology outcomes are demoted NET by `computeVerified` before
   they reach `summary.verified`; they are never subtracted twice.
2. Duplicate rows for one identity count once. An entry without a node or
   symbol identity is not counted (fail-closed: it cannot participate in the
   dedupe invariant).
3. Evidence-only reconstruction (certificates without node outcomes) is
   degraded. It sets `reconstructedFromCertificates=true`,
   `verifiedProjection=evidence-only-degraded`, and `vkdEligible=false`, and it
   must never feed `metrics.vkd`.
4. Verified status classes are the normalized `verified` status plus the legacy
   certificate projection statuses `certVerifiedAxiom`, `certIntrinsic`,
   `certLeanVerified`, and `certDualVerified`.

## Enforcement points

- `src/verification/state_manager.nim` -- the single canonical helper and status set,
  including `recomputeProofStateSummary`.
- `src/cli/wf_state_vacuity.nim` (`recomputeAxProofStateSummary`).
- `src/verification/state_persistence.nim`
  (`reconstructProofStateFromCertificates`).
- `tests/verification/test_verified_count_canonical.nim` -- convergence,
  dedupe, fail-closed identity, and VKD-withholding tests.
