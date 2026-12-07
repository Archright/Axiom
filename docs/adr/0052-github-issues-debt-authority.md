# ADR-0052: GitHub Issues as the Debt Intent/Lifecycle SSOT

- **Status**: Accepted (2026-12-03) — architect-approved; landed (epoch N+14).
- **Decision owner**: human architect.
- **Supersedes**: ADR-0029 (`docs/adr/0029-debt-projection-writer-authority.md`).
- **Related contract**: `docs/spec/debt_issue_registry_contract.md`
- **Migration runbook**: `docs/evidence/debt_issue_migration_runbook_2026-12-03.md`
- **Constitutional amendment**: applied to AGENTS.md §0.5c/§0.9/§0.9a/§5 (patch preserved at `docs/evidence/agents_debt_amendment_proposed.patch`).

> **Numbering note**: this ADR is `0052` because `0051` is already occupied by
> `docs/adr/0051-rust-lane-scope-out-disposition.md`. ADR numbers are unique;
> the earlier duplicate-number draft was renumbered before landing.

---

## 1. Context

### 1.1 The contradiction this ADR resolves

Two accepted sources disagree about what owns debt intent:

- ADR-0029 §Decision declares the in-repo JSON registry to be the single authority:
  `| **(a) authority — SSOT** | data/debt_registry.json |` and
  `| **(d) canonical semantic input** | data/debt_registry.json 단독 |`
  (`docs/adr/0029-debt-projection-writer-authority.md:62-65`).
- The debt-universe audit declares the opposite direction: the registry is only an
  index/view and the evidence graph is the SSOT
  (`docs/spec/debt_universe_audit.md:23`:
  `**registry는 index/view일 뿐, evidence graph가 SSOT**`; `:49`:
  `Registry-first를 폐기하고 evidence graph를 SSOT로 두는 ...`).

Both truths can only coexist if the word "authority" is split by fact class. ADR-0029
was correct that **debt intent** (is this a real debt? what severity? is it open?) is
human-authored prose that cannot be derived. The debt-universe audit was correct that
**code state and evidence** (does the marker exist? what does the source say? what was
observed?) are not owned by a JSON view. This ADR assigns each fact class exactly one
authority and retires the registry artifact that conflated them.

### 1.2 Constitutional constraints that forced an ADR + break-glass epoch

- `AGENTS.md:76` requires a discovered theater to be **registered**, not silently
  patched, and names the registration medium.
- `AGENTS.md:139-141` requires exactly one declared authority per controlled
  state/artifact (`Authority ≠ Adapter`) and makes GitHub the merge-admission
  authority; 0 required checks would be `UNKNOWN / NOT READY`.
- `AGENTS.md:162` requires one producing authority per artifact: consume an existing
  authority instead of adding a second one.
- `AGENTS.md` is `FROZEN[0]` in `config/repository_surface.json`, and its
  `selfAmendment.allowedPaths` contains only
  `config/repository_surface.json`, `tools/surface_guard.nim`,
  `tests/unit/test_surface_guard.nim`, `docs/spec/repository_surface_contract.md`.
  AGENTS.md cannot self-amend. The amendment in
  `docs/evidence/agents_debt_amendment_proposed.patch` was applied through the
  architect-authorized epoch transition (N+14 break-glass); the patch remains as the
  historical proposal record.
- `docs/agents/constitution_details.md:178` stated the pre-ADR runtime rule
  (at proposal time): `DEBT#xxx must exist` in `data/debt_registry.json`,
  validated by `debt_integrity_gate.nim`. That rule is part of what this ADR
  replaced.
- `docs/spec/debt_projection_contract.md:181` fixes the offline invariant:
  `No side effects (no network calls, no random number generation, no clock reads)
  are permitted in the projection computation.`
- `config/policy/merge_admission.json:15-23` registers `debt-registry-gate` as a
  required context. Removing it is a merge-admission boundary change and therefore
  also needs a coherent generation transition, not an in-place partial edit
  (`AGENTS.md` §2.5).

### 1.3 Measured current state (this worktree, 2026-12-03)

Source: `data/debt_registry.json` (`version: 3`, 305 entries).

| Fact | Measured value |
|---|---|
| Total entries | 305 |
| Closed | 264 |
| Non-closed (open/deferred/accepted) | 41 (29 open + 11 deferred + 1 accepted) |
| Entries with `contentHash` | 170 / 305 |
| Entries with `lineRange` | 168 / 305 |
| Distinct `category` strings | 93 |
| Distinct `source` strings | 68 |
| Pre-existing anchored issues | #384/`DEBT#554`, #385/`DEBT#557`, #347/`DEBT#564` |

The three pre-existing issues are the collision set. `DEBT#557` and `DEBT#564` are
**open in the registry but closed as issues**, so migration must reopen and update
them, not create replacements.

---

## 2. Decision

### 2.1 Two authorities, one per fact class

| Fact class | Single authority | What it decides |
|---|---|---|
| Debt intent / lifecycle | **GitHub Issues** | identity (`DEBT#NNN` title anchor), open/closed, severity, source, kind, product-truth impact, binding, resolution, evidence references |
| Code state | **Git tree** | what the source actually contains, including `{.axiomDebt.}` markers and `QUIRK(DEBT#...)` double bindings |
| Evidence / observation history | **Evidence journal** (`docs/evidence/`, append-only records) | what was observed, verified, and when |

`data/debt_registry.json` is **retired** and carries no authority. Closed debts remain
as **closed GitHub issues** (the 264 historical entries are not deleted). The issue
number MAY differ from the debt number; the title anchor is the identity binding.

GitHub Issues is not an "adapter": it is the authority for intent, and this ADR is the
declaration required by `AGENTS.md:139` and `:162`.

### 2.2 The required merge gate stops reading a JSON registry and makes no network calls

The required `debt-registry-gate` check is removed. Required contexts go from **7 to 6**
(`config/policy/merge_admission.json:15-23` is the removed entry; the remaining six
include `admission-check`). The replacement required surface is:

- **offline `debt_marker_gate.nim`** — deterministic, no network, no clock, no random;
- existing compile-time euphemism scan (`architecture_invariants.nim`);
- the existing decision-binding and nimtry quality ratchets (preserved, split out).

No required check may call the GitHub API or read a JSON debt registry. This preserves
`docs/spec/debt_projection_contract.md:181` and keeps merge admission reproducible
offline.

### 2.3 Issue↔marker drift is observed by a non-required reconciler

A **scheduled reconciler** compares GitHub Issues against Git-tree markers and writes a
logged drift report. It is:

- **not required** for merge admission;
- **fail-open** (an API failure, rate limit, or search lag never blocks a merge);
- **logged** at runtime, as required for a documented fail-open path by `AGENTS.md:76`;
- **advisory only** — it observes drift; it does not become a second authority.

### 2.4 The in-repo registry toolchain is purged

The following are retired: `data/debt_registry.json`, the debt engine,
projections, GC, budget, ledger, schema, generated constants, debt CLI, debt workflow,
and registry-specific tests. The nimtry and decision-binding quality ratchets are
**split out and preserved**.

The purge is a separate, coherent change from this ADR; until it lands, ADR-0029's
mechanics still describe the tree. This ADR binds the target state, not a partially
mixed tree (`AGENTS.md` §2.5, §2.6).

### 2.5 Migration fidelity is best-effort and explicitly narrowed

`contentHash` and `lineRange` are present in only **170/305** and **168/305** entries.
Migration copies them when present and records their absence otherwise. This is a
**documented non-claim**, not a guarantee. No hash or line range is reconstructed,
inferred, or fabricated.

### 2.6 ADR-0029 is superseded

Upon merge, this ADR **SUPERSEDES ADR-0029 in full**. The per-artifact writer/sink
reasoning in ADR-0029 is retired together with the artifacts it governed. The
evidence-graph direction already asserted by `docs/spec/debt_universe_audit.md:23,49`
becomes operative, with debt intent moved to GitHub Issues.

---

## 3. Consequences

### 3.1 What is guaranteed

1. **Single authority per fact class.** Debt intent/lifecycle has exactly one authority
   (GitHub Issues); code state has exactly one authority (Git tree); evidence has one
   authority (evidence journal). No duplicated semantic state remains in a JSON
   registry.
2. **Offline, deterministic merge admission.** Required checks read only the Git tree;
   they make no network calls, no clock reads, and no random choices.
3. **Required check count is 6.** `debt-registry-gate` is no longer a required context.
4. **Theater registration is machine-shaped.** A theater finding is an issue with a
   `DEBT#` title anchor and the labels `debt`, `source:theater_audit`,
   `kind:theater`, and one `product-truth:*` label.
5. **Historical closure is preserved.** All 264 closed debts remain as closed issues.
6. **Drift is visible, not silent.** The reconciler reports missing issues and missing
   markers in a logged, non-required report.

### 3.2 What is NOT guaranteed (explicit non-claims)

1. **No merge-blocking on issue↔marker drift.** A missing issue or missing marker does
   not fail merge admission. This is deliberate, not an oversight.
2. **No network in required checks.** The reconciler is the only network consumer and
   is non-required.
3. **No full `contentHash`/`lineRange` fidelity.** 135 entries lack `contentHash` and
   137 lack `lineRange`; migration does not invent them.
4. **No proof that a human resolution is correct.** The issue records the decision; it
   does not prove the underlying fix.
5. **No guarantee of reconciler availability or freshness.** API rate limits, search
   lag, and scheduler outages can delay drift observation.
6. **No silent theater registration.** A theater entry without the required issue form
   and labels is a contract violation, not a valid registration.
7. **No guarantee that closed state equals resolved truth by itself.** The body
   `Resolution` field (`FIXED`, `FALSE_POSITIVE`, `WONT_FIX`, `ORPHANED`,
   `UNRESOLVED`) is the semantic record; `UNRESOLVED` may not be a closed issue.
8. **No guarantee of issue-number stability or anchor uniqueness beyond migration
   verification.** The migration verifies uniqueness; GitHub does not enforce it.

### 3.3 Positive consequences

- Removes a JSON registry that duplicated identity, lifecycle, and evidence state.
- Removes a required check that made merge admission depend on a mutable projection
  toolchain.
- Makes debt intent reviewable through GitHub's native collaboration surface.
- Keeps merge admission deterministic and offline.

### 3.4 Negative consequences / costs

- Debt intent is no longer greppable from a single repository file; queries need the
  GitHub API or a local cache.
- Drift is only observed, so a careless agent can land code that references a
  non-existent `DEBT#NNN` without a merge failure.
- The migration has a large one-time cost (305 entries; the operation budget is 557
  content operations; see the runbook).
- Best-effort `contentHash`/`lineRange` parity means historical entries are not
  uniformly machine-anchored.

---

## 4. Migration

The procedure is `docs/evidence/debt_issue_migration_runbook_2026-12-03.md`. The
migration agent uses exactly these artifacts:

- `docs/evidence/debt_issue_migration_state.json` — checkpoint/resume state;
- `docs/evidence/debt_issue_migration_manifest_2026-12-03.json` — the frozen plan and
  source→issue mapping.

Order of operations: **dry-run → open-first (41 non-closed) → closed in batches → verify
→ reconcile the three collisions (#384/`DEBT#554`, #385/`DEBT#557`,
#347/`DEBT#564`)**. Collisions are reused, never duplicated. `DEBT#557` and
`DEBT#564` are reopened because their issues are closed while the registry says open.

## 5. Rollback

The change is designed to be reversible without losing history:

1. **Issue migration is additive.** Issues are never deleted. If the plan is wrong,
   fix labels/state and resume from the checkpoint; the anchor match prevents
   duplicates.
2. **Registry removal is a git revert.** `data/debt_registry.json` and the toolchain
   remain in Git history; reverting the purge commit restores them as a coherent
   generation.
3. **Required-check removal is a CI epoch transition.** Re-adding
   `debt-registry-gate` must be a single coherent policy/workflow generation change
   under `AGENTS.md` §2.5, not an in-place partial edit.
4. **AGENTS.md amendment is not rolled back by this ADR.** The proposed patch is
   applied only through the architect's break-glass epoch; if that epoch is not
   granted, the repository remains under the current AGENTS.md text.

## 6. Compliance map

| Requirement | Evidence |
|---|---|
| One authority per artifact | `AGENTS.md:139`, `AGENTS.md:162` |
| Merge admission is GitHub's | `AGENTS.md:140-141` |
| Theater must be registered | `AGENTS.md:76` |
| No network in projection computation | `docs/spec/debt_projection_contract.md:181` |
| `debt-registry-gate` is currently required | `config/policy/merge_admission.json:15-23` |
| Current runtime DEBT existence rule | `docs/agents/constitution_details.md:178` |
| Current registry-as-SSOT declaration | `docs/adr/0029-debt-projection-writer-authority.md:62-65` |
| Evidence-graph direction | `docs/spec/debt_universe_audit.md:23,49` |

## 7. References

- `AGENTS.md` §0.5c, §0.9, §0.9a, §2.3, §2.5, §2.6, §5
- `docs/agents/constitution_details.md:178`
- `docs/spec/debt_issue_registry_contract.md` (normative contract)
- `docs/spec/debt_projection_contract.md:181`
- `docs/spec/debt_universe_audit.md:23,49`
- `docs/adr/0029-debt-projection-writer-authority.md:62-65`
- `config/policy/merge_admission.json:15-23`
- `config/repository_surface.json` (`FROZEN[0]`; `selfAmendment.allowedPaths`)
- `docs/evidence/debt_issue_migration_runbook_2026-12-03.md`
- `docs/evidence/agents_debt_amendment_proposed.patch`

---

*Written 2026-12-03. Accepted by the human architect; this file records the audit trail.
The constitutional amendment remains unapplied until the break-glass epoch lands.*

---

## Amendment A1 (2026-12-07) -- theater provenance and accepted-open WONT_FIX

**Status**: Appended; the body above is not rewritten (ADR-0049 Amendment A1 /
ADR-0025 Amendment A2/E precedent: quote before/after, do not rewrite existing body).

**Authority**: Architect approval 2026-12-07; ChangeClass DECISION; AuthorityDomain
GOVERNANCE + DATA_MODEL. This amendment changes no code, gate, workflow, ruleset, or
trust surface.

### Correction 1 (theater provenance)

Before (§3.1 item 4):

```text
4. **Theater registration is machine-shaped.** A theater finding is an issue with a
   `DEBT#` title anchor and the labels `debt`, `source:theater_audit`,
   `kind:theater`, and one `product-truth:*` label.
```

After (narrowed reading):

```text
4. **Theater registration is machine-shaped.** A theater finding is an issue with a
   `DEBT#` title anchor and the labels `debt`, `kind:theater`, exactly one
   `severity:*`, and one `product-truth:*` label. `source:theater_audit` is required
   iff the issue body `source` field is `theater_audit`; a theater finding from
   another audit (e.g. #902/DEBT#477, source
   `authority_identity_binding_audit_2026-10-03`) carries `kind:theater` without
   `source:theater_audit`, because adding the label would assert false provenance.
```

The `kind:theater` + category rule is unchanged.

### Correction 2 (accepted-open WONT_FIX)

Before (§3.2 item 7):

```text
7. **No guarantee that closed state equals resolved truth by itself.** The body
   `Resolution` field (`FIXED`, `FALSE_POSITIVE`, `WONT_FIX`, `ORPHANED`,
   `UNRESOLVED`) is the semantic record; `UNRESOLVED` may not be a closed issue.
```

After (clarified reading):

```text
7. **No guarantee that closed state equals resolved truth by itself.** The body
   `Resolution` field (`FIXED`, `FALSE_POSITIVE`, `WONT_FIX`, `ORPHANED`,
   `UNRESOLVED`) is the semantic record; `UNRESOLVED` may not be a closed issue.
   A `WONT_FIX` issue carrying `status:accepted` is a live accepted exception and
   MUST remain open; it is canonical, not a state/resolution conflict
   (e.g. #707/DEBT#570). Closed `WONT_FIX` remains `not_planned`.
```

**Boundary**: No new labels; the closed taxonomy is unchanged; the `theater_audit`
source requirement itself is unchanged. This amendment only narrows the mandatory
`source:theater_audit` pairing and records the canonical accepted-open `WONT_FIX`
shape. The normative contract update is `docs/spec/debt_issue_registry_contract.md`
§4 rule 1, §4 label table, and §5.2.
