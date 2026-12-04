# Debt Retirement Pre-flight Snapshot — 2026-12-04

- **Purpose**: read-only snapshot used by `docs/agents/debt_retirement_transition_plan.md`.
  This is planning evidence, not an authority for debt state and not a mutation record.
- **Repository**: `Archright/Axiom`
- **Snapshot window**: 2026-12-04T05:49:49Z–05:49:54Z
- **Main observed**: `d0f3f6cb29a6681caa99d18e46a2be5ef933b284`
- **Query**: `gh issue list --state all --limit 5000 --json number,title,state,stateReason,labels,body,createdAt,updatedAt,url`
- **Raw JSON SHA-256**: `02a7a141dfbcc6814340228af27add06c35e2420dd10af27f2a103b7a62e3f39`
- **Canonical all-issues SHA-256**: `08a7eff6415aeb35e0ee99d57e44763fbd4959ff2b1c9581099278ea88d298e5`
- **Canonical debt-only SHA-256**: `91bd17b6bd0878265f442795ac59e4b5e8d213fa0c59d290bd02036f7316fc4d`
- **Frozen migration source**: `docs/evidence/debt_registry_snapshot_2026-12-03.json`
  (`sha256:9552a9432d2c5763cf590e3acadf959a202a59af1d19c40dc932697dc5f8d157`)

## Debt set

- 305 issues carry the `debt` label.
- 305 issues carry a `DEBT#<int>` or legacy `DEBT-CI#<int>` title anchor; no orphan or
  duplicate anchors were found.
- 302 use the numeric namespace; 3 use the historical `DEBT-CI#` namespace.
- State: 36 open, 269 closed.
- `stateReason`: 251 `COMPLETED`, 18 `NOT_PLANNED`, 33 empty, 3 `REOPENED`.

## Product-truth classification

- Missing `product-truth:*`: 233 (all closed: 230 numeric + 3 legacy).
- Present: 72; all match the body field and frozen source after case/hyphen
  normalization.
- Actual repository labels are lowercase. The contract text uses uppercase; GitHub
  label matching is case-insensitive, so the 233/72 split is the useful count and the
  contract wording needs clarification.
- All 233 missing cases have `productTruthImpact = _none_` in the body, the field is
  absent in the embedded verbatim JSON, and the field is absent in the frozen source.
  `UNKNOWN` is therefore a materialization of absent source, not an invented value.

## Known drift cases

- `#828`: `severity:low-medium` label and body severity.
- `#902`, `#904`, `#930`, `#938`, `#939`, `#948`: `kind:theater` without
  `source:theater_audit`; their source is another audit, so adding the label would be
  false.
- `#689`, `#694`, `#695`, `#805`, `#806`, `#876`, `#893`, `#920`, `#929`, `#955`,
  `#956`, `#957`: `source:theater_audit` without `kind:theater`; these are non-`Theater/*`
  categories and are valid under the current conditional rule.
- `#709`: closed with body `UNRESOLVED`.
- `#683`, `#710`: closed with body resolution `OPEN`.
- `#704`: closed with no resolution.
- `#702`, `#705`, `#706`, `#708`: open with no resolution.
- `#707`: open `status:accepted` with body `WONT_FIX` (contract tension).
- 24 closed and 17 open issues carry a resolution outside the five-value vocabulary.

## Reconciler observation

The current `debt-issue-reconciler` fetches only `number,title,state` and parses only
those fields. It does not observe labels, body, or `stateReason`, so it cannot enforce
the issue-form contract yet. The job remains non-required and advisory.

## Determinism note

Any later backfill must be revalidated against a pinned snapshot. API errors, rate
limits, and index lag are unobservable and must not be reported as success or as a
merge failure.