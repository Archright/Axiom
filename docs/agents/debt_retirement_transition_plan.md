# Debt Retirement Transition Plan

- **Status**: Active transition plan. This is procedure and acceptance criteria, not a
  product contract and not an amendment to `AGENTS.md`.
- **Authority**: `AGENTS.md`, `docs/spec/debt_issue_registry_contract.md`, ADR-0052,
  `docs/spec/repository_surface_contract.md`.
- **Scope**: post-N+15 debt-system retirement. Historical records remain historical;
  only live execution, live configuration, and active tests are cleanup targets.

This plan separates the already-prepared closeout landing from the later workstreams,
fixes a single target state before any cleanup PR, and gives every PR an entry gate and
an exit gate.

## 1. Pre-flight (P0) — separate from every phase

**Entry**

- The approved N+15 closeout PR is open, mergeable, and its required contexts pass.
- A snapshot records the main SHA, PR head SHA, ruleset, required contexts, and UTC
  capture time.

**Action**

- Enqueue through the merge queue. Do not use `--admin`; the queue is the authority.
- After the merge commit exists, dispatch `admission-ssot-drift` explicitly with the
  merged `observe_sha` after the documented settle period, then observe the resulting
  `workflow_run` chain (`drift-signal`, then `debt-issue-reconciler`).

**Exit**

- Merge commit is on `main`.
- The explicit upstream dispatch completed and the downstream runs are observed.
- Pre-flight evidence is recorded.
- No Phase 1–4 change starts before this exit.

The scheduled `37 4 * * *` run is final acceptance only. GitHub documents that scheduled
workflows may be delayed or dropped under load; `workflow_dispatch` and `workflow_run`
only trigger from the default branch. The explicit dispatch is therefore the
deterministic immediate trigger.

## 2. Target State

The target state is fixed here. A later PR does not get to redefine it silently.

| Class | Items | Rule |
|---|---|---|
| **KEEP-LIVE** | `src/gate/runners/debt_marker_gate.nim`, `src/gate/lib/debt_scanner.nim`, `src/core/utils/debt_params.nim`, `tools/debt_issue_reconciler.nim`, `src/gate/runners/quality_ratchet_gate.nim`, `data/architecture_debt.json`, `data/debt_reduction_baseline.json`, and the `debt_collector` feature test | Preserve. These are the surviving debt controls, not retired registry code. |
| **KEEP-HISTORICAL** | ADR-0052, retired `docs/spec/debt_*` design records, `docs/DEBT_REGISTRY.md`, `docs/evidence/**`, `docs/history/**`, `docs/audit/**`, legacy `DEBT#<int>` markers and `QUIRK(DEBT#...)` bindings | Preserve as history. Do not rewrite evidence. `#<int>` is canonical; `DEBT#<int>` remains valid; a rewrite must map debt-id to issue-number and must not touch the `QUIRK` double binding. |
| **DELETE** | `data/debt_ledger.json` in `src/cli/merge_cli.nim` `RotationAllowlistExtra` and in `tests/cli/test_merge_cli.nim`; the stale `debt-integrity-gate` entry in `tools/config/gate_sla.json`; the dead debt-workflow exclude in `.github/dependabot.yml`; the ghost `debt_blocker_gate` feature, DIP exception, and references; stale generated fixtures via their canonical generator | Remove only in a scoped cleanup PR. Remove both sides of an allowlist entry in the same change. Regenerate generated artifacts; do not hand-edit them. |
| **UNKNOWN** | `src/core/debt/debt_observation.nim`, `src/core/types/debt_types.nim`, and their promotion imports; the closed issues whose source value is absent (see pre-flight evidence); the kind-only/source-only theater cases; `#707` accepted/`WONT_FIX`; non-canonical resolution values | Classify or preserve. Do not invent a label, delete a possibly-live stack, or auto-close/reopen from a reconciler. |
| **DEFER-FROZEN** | `src/gate/policy_schema.json`, `src/gate/policy_loader.nim`, the policy portion of `src/cli/gate_admin.nim`, the `debt-integrity-gate` default in `src/gate/config_loader.nim`, debt metrics in `config/policy/**`, the stale `config/repository_surface.json` known-blind-spot text, and `AGENTS.md` §0.5c | Do not include in normal cleanup. These need a later policy/epoch transition or are unnecessary. `AGENTS.md` §0.5c does not need amendment for alias cleanup. |

### 2.1 Issue target state

- Missing source value is not a new classification. For the closed legacy issues whose
  source value is absent in the frozen migration source and in the embedded verbatim
  JSON, the issues are materialized as `product-truth:unknown` and body
  `productTruthImpact = UNKNOWN`, with a provenance note. This is a one-time
  materialization, never a read-time coercion of `_none_`.
- `UNKNOWN` is a valid classification but is not counted as classified product truth. It
  is emitted in a separate unknown-classification queue.
- Label names are compared case-insensitively. The repository's actual labels are
  lowercase; the contract's uppercase spelling must be clarified rather than used to
  declare the issue set non-compliant.
- The legacy `DEBT-CI#` entries are historical. The reconciler's `DEBT#<int>`
  matcher ignores them; any backfill plan must explicitly include or exempt them.
- `#828` (`severity:low-medium`) is normalized to `medium`; the original value stays in
  the body.
- State/body contradictions are adjudicated as state transitions, not label edits:
  `#683`, `#704`, `#709`, `#710`. `#707` is a contract contradiction, not an automatic
  close.

## 3. Workstreams and PR boundaries

P0 is not a PR. The remaining work is at most six PRs, one mergeable boundary each.

- **P1 — Plan and authority correction.** Scope: this plan, the pre-flight evidence,
  and stale debt-authority statements in `docs/spec/change_governance_contract.md` and
  `docs/spec/trust_revalidation_protocol.md`. Must not include: `AGENTS.md`,
  `config/repository_surface.json`, policy data, or code.
- **P2a — Debt-only baseline cleanup.** Scope: remove the debt-attributable old keys
  from `data/quality_gate_baseline.json` and the one stale deleted-test entry from
  `data/nimtry_baseline.json`. Must not include: any baseline addition or any source
  change.
- **P2b — Global quality-baseline re-anchor.** Scope: `data/quality_gate_baseline.json`
  only, via the canonical writer from the repository root. Must not include: source,
  nimtry, generated fixtures, or debt cleanup.
- **P2c — Generated-fixture cleanup.** Scope: regenerate
  `tests/specs/algebraic_registry.json` and `tests/auto_generated/batch_manifest.json`
  with `tools/discover_test_debt.nim`. Must not include: baseline files or live code.
- **P3 — Live-surface cleanup.** Scope: the rotation allowlist and its test fixture,
  `gate_sla`, dependabot, the ghost feature/DIP exception, and active comments/docs that
  still assert retired authority. Must not include: FROZEN `src/gate/**`,
  `config/policy/**`, `AGENTS.md`, policy schema, or historical evidence.
- **P4 — Issue backfill and reconciler hardening.** Scope: external issue metadata
  backfill, then workflow/JSON fields and Nim parser/model support for labels, body, and
  stateReason, followed by the CI epoch cutover. Must not include: merge authority or a
  required check, and the reconciler must not mutate issues.

P3's deferred items are deliberate. Removing `policy_schema`, `config_loader`'s retired
default, `config/policy` debt metrics, or the `repository_surface` comment requires a
policy/epoch path; those are not "small cleanup" PRs.

## 4. Entry and exit gates

| ID | Entry gate | Exit gate |
|---|---|---|
| **P0** | Closeout PR green, mergeable, snapshot captured | Merge commit on `main`; explicit `observe_sha` dispatch; downstream run observed; evidence recorded |
| **P1** | P0 exit; docs-only; architect approval where the governance contract requires it | Required contexts pass; surface PASS; no AGENTS/config/code change; plan and evidence committed |
| **P2a** | P1 exit; committed baseline key counts recorded | Only the pre-flight debt-attributable keys removed; zero additions; nimtry stale entry gone; full-tree quality still fails with the pre-flight unanchored set; explicit evidence in the PR body |
| **P2b** | P2a exit; full-tree still has the pre-flight unanchored set | Only `data/quality_gate_baseline.json` changed; canonical writer run from repo root; full-tree exits 0 at the new canonical baseline; no source file changed |
| **P2c** | P2b exit; generated-artifact freshness inputs recorded | Both JSON files parse; second generation run is byte-identical; no `debt_budget` stale entry; no non-generated file changed |
| **P3** | P2c exit; target state unchanged | Only live-surface residue removed; rotation test, surface guard, and applicable unit/gate checks pass; no FROZEN file changed |
| **P4** | P3 exit; issue snapshot pinned by hash | Backfill counts meet the contract; `UNKNOWN` is in its own queue; reconciler fetches labels/body/stateReason; explicit dispatch shows zero unclassified drift; API failure is unobservable, never success or merge failure |

For data-only baseline PRs, do not use `make check-quality-gate` or `make audit` as
evidence: both skip a data-only diff. Run the canonical full-tree command from the repo
root and record its output.

## 5. Determinism and external state

- Pin every issue snapshot with query time, total/debt counts, raw JSON SHA-256, and a
  canonical debt-only SHA-256. Same snapshot plus same rules must produce the same
  report.
- A GitHub API error, rate limit, or index lag is **unobservable**, never success and
  never a merge failure.
- Materialize issue changes label-first, body-second, state/stateReason last. Never
  infer a substantive product-truth class from a legacy sentinel.
- The merge queue, not `--admin`, is the landing authority. A merge-queue result is
  asynchronous; a green PR check is not a merge until the queue says so.
- Scheduled workflows are not the immediate evidence path. Use the explicit dispatch,
  then treat the scheduled run as final acceptance.

## 6. Non-claims

- This plan does not amend `AGENTS.md`.
- It does not create a FROZEN exception, a policy exception, or a CI epoch.
- It does not delete historical evidence or rewrite migration history.
- It does not make the reconciler merge-blocking.
- It does not claim that `UNKNOWN` is a classified product-truth category.
