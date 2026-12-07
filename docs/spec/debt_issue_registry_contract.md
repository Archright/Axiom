# Debt Issue Registry Contract

- **Status**: Active contract (2026-12-03), bound by ADR-0052 and amended by
  ADR-0052 Amendment A1 (2026-12-07).
- **Supersedes**: the in-repo debt registry schema as the debt-intent authority
  (`docs/spec/debt_registry_schema.md`, ADR-0029).
- **Normative companion**: `docs/adr/0052-github-issues-debt-authority.md`.

This document is normative. `MUST`, `MUST NOT`, `SHOULD`, `SHOULD NOT`, and `MAY` have
their RFC 2119 meanings. It defines the GitHub-Issues debt registry; it does not define
the code-state or evidence authorities, which remain Git and the evidence journal.

---

## 1. Authority split

| Fact class | Authority | MUST NOT be duplicated in |
|---|---|---|
| Debt intent / lifecycle | GitHub Issues (this contract) | any JSON registry, projection, or generated constant |
| Code state | Git tree (`{.axiomDebt.}`, `QUIRK(DEBT#...)`) | issue body prose alone |
| Evidence | evidence journal / `docs/evidence/` | issue body as the only record |
| Merge admission | GitHub required checks + queue | issue state, reconciler output |

GitHub Issues is the **single** authority for debt intent. A JSON debt registry is
retired and MUST NOT be read by a required merge check.

## 2. Identity

1. Every debt has exactly one **debt id**: `DEBT#<int>` (for example `DEBT#554`).
   The retired non-numeric namespace `DEBT-CI#<int>` is historical only (three closed
   migration entries: `DEBT-CI#001`-`003`); it is not valid for new debt and is not
   accepted by the marker grammar. See §2.7.
2. The debt id is unique across all issues. Two issues carrying the same debt id are a
   contract violation (see §10).
3. The debt id MUST appear as a **title anchor at the end of the issue title**:
   `"<summary> [DEBT#<int>]"` or `"<summary> (DEBT#<int>)"`.
   The anchor MUST be present verbatim (`DEBT#` with a hash, never `DEBT-`).
4. The **GitHub issue number MAY differ from the debt id.** The title anchor, not the
   issue number, is the identity binding. Example: issue `#384` carries `DEBT#554`.
5. The issue body MUST NOT be the only place the anchor appears; the title anchor is
   what the reconciler and the issue search use.
6. A title MUST be ??256 characters **after** adding the anchor. If the summary would
   push the title over the limit, the summary MUST be truncated (the anchor is
   preserved), and the full untruncated summary MUST remain in the body.
7. **Legacy `DEBT-CI#` namespace (historical).** The frozen migration source contains
   exactly three such ids (`DEBT-CI#001`, `DEBT-CI#002`, `DEBT-CI#003`). They are closed,
   carry a `DEBT-CI#<int>` title anchor, have no `{.axiomDebt.}` marker, and are ignored
   by the reconciler's `DEBT#<int>` anchor matcher. They MUST NOT be reused; new debt
   uses `DEBT#<int>`.

## 3. Required issue-form fields

Every debt issue MUST be created from the debt Issue Form and MUST contain the
following. A missing required field is a reconciler drift finding (§9), not a
merge-blocking failure.

| Field | Required | Content |
|---|---:|---|
| `title` | yes | Summary followed by the `DEBT#<int>` title anchor (§2). |
| `impact` | yes | Human impact statement. Free-form; do not encode meaning only here. Machine severity is the label. |
| `severity` | yes | One of `critical`, `high`, `medium`, `low`. Legacy `low-medium` is normalized to `medium` at migration and the original value is preserved in the body. |
| `category` | yes | Free-form category string preserved verbatim (for example `Theater/Swallowed Failure`). Category is **not** a label. |
| `source` | yes | Free-form source string preserved verbatim. Only `theater_audit` carries a label (§4). |
| `productTruthImpact` | yes | One of `PRODUCT_TRUTH`, `PRODUCT_SUPPORT`, `NON_PRODUCT`, `STALE`, `UNKNOWN`. Missing legacy value maps to `UNKNOWN` only when the source value is absent; it MUST NOT be invented. |
| `binding` | yes | `nim_pragma`, `issue_disposition`, or the legacy alias `registry_disposition`. Absent legacy value is interpreted as `nim_pragma`. |
| `evidence` | yes | The evidence section described in §3.1. |

### 3.1 Evidence section

The issue body MUST contain an evidence section with the following keys when the
source value exists. `contentHash` and `lineRange` are best-effort (§11).

| Key | Required | Content |
|---|---:|---|
| `symbol` | SHOULD | Exact procedure/function/macro signature or artifact symbol. |
| `files` | SHOULD | Affected repository paths. |
| `contentHash` | MAY | `sha256:<64 hex>`. Copy verbatim when present; do not reconstruct. |
| `lineRange` | MAY | Human-readable `path:start-end` hint. Copy verbatim when present; do not reconstruct. |
| `resolution` | yes (non-closed) | `FIXED`, `FALSE_POSITIVE`, `WONT_FIX`, `ORPHANED`, or `UNRESOLVED`. Closed issues MUST NOT carry `UNRESOLVED`. |
| `lastVerifiedAt` | SHOULD | UTC ISO 8601 timestamp. |
| `bindingRationale` | conditional | Required iff the binding is `issue_disposition`/legacy `registry_disposition`. One-line reason plus trace pointers. |

## 4. Label taxonomy (closed set)

The label vocabulary is intentionally small. Category is a body field, **not** a label;
the repository has 93 categories and MUST NOT create one label per category.

| Label | Cardinality | Meaning |
|---|---|---|
| `debt` | exactly 1 | This issue is a debt record. |
| `severity:critical` / `severity:high` / `severity:medium` / `severity:low` | exactly 1 | Machine severity. |
| `source:theater_audit` | 0 or 1 | Present iff the body `source` field is `theater_audit`. Other sources live in the Source field only. |
| `kind:theater` | 0 or 1 | The debt is a theater finding. |
| `status:deferred` | 0 or 1 | Lifecycle is deferred. |
| `status:accepted` | 0 or 1 | Lifecycle is accepted/known-not-fixed. |
| `product-truth:PRODUCT_TRUTH` etc. | exactly 1 | One of `product-truth:PRODUCT_TRUTH`, `product-truth:PRODUCT_SUPPORT`, `product-truth:NON_PRODUCT`, `product-truth:STALE`, `product-truth:UNKNOWN`. |

Label names in this table are written in uppercase for readability. GitHub label
matching is case-insensitive; the repository's actual labels are lowercase
(`product-truth:product-truth`, `severity:high`, and so on). The reconciler MUST
compare labels case-insensitively and MUST NOT treat label-name case as
non-compliance.

Rules:

1. A theater entry MUST carry `debt`, `kind:theater`, exactly one `severity:*`, and
   exactly one `product-truth:*`. `source:theater_audit` is required iff the body
   `source` field is `theater_audit`; a theater finding whose body `source` names
   another audit carries `kind:theater` without that label (architect decision
   2026-12-07, GOVERNANCE authority; ADR-0052 Amendment A1; example #902 /
   `DEBT#477`, source `authority_identity_binding_audit_2026-10-03`).
2. `status:deferred` and `status:accepted` are lifecycle labels, not `kind` labels. An
   issue MUST NOT carry both.
3. Quirk kind is expressed by the code double binding
   `QUIRK(DEBT#xxx)` + `{.axiomDebt: "DEBT#xxx", kind: "quirk".}` and by the Category
   field. There is no `kind:quirk` label in v1.
4. No `category:*`, `source:*` (other than `theater_audit`), or free-form tags are
   permitted in v1; adding a label is a contract amendment.

## 5. State semantics

### 5.1 Open / closed

| State | Meaning | Allowed `state_reason` |
|---|---|---|
| `open` | Debt intent is live: open, deferred, or accepted. | ??|
| `closed` | Debt intent is settled or consciously abandoned. | `completed` or `not_planned` |

`status:deferred` and `status:accepted` are **open** issues with a lifecycle label.
Closing an issue is a state transition, not a label change.

### 5.2 Closed reason

| Body `resolution` | Required `state_reason` |
|---|---|
| `FIXED` | `completed` |
| `FALSE_POSITIVE` | `not_planned` |
| `WONT_FIX` | `not_planned` |
| `ORPHANED` | `not_planned` |
| `UNRESOLVED` | MUST stay open |

`WONT_FIX` -> `not_planned` applies to a settled or abandoned issue. Canonical
exception (architect decision 2026-12-07, GOVERNANCE authority; ADR-0052
Amendment A1): a `WONT_FIX` issue carrying `status:accepted` is a live accepted
exception and MUST remain open; the reconciler treats `open` + `status:accepted`
+ `resolution: WONT_FIX` as canonical, not as a state/resolution conflict
(example #707 / `DEBT#570`).

A closed issue whose body says `UNRESOLVED`, an open issue whose body says `FIXED`, or
an open issue whose body says `WONT_FIX` without `status:accepted`, is a reconciler
drift finding. Only the issue state is authoritative; a label MUST NOT be used to
override state.

## 6. Marker grammar

Code and evidence MAY reference a debt. The accepted marker forms are:

| Form | Canonical? | Resolution |
|---|---:|---|
| `#<int>` | yes | GitHub issue number. `<int>` is the issue number, not the debt id. |
| `DEBT#<int>` | legacy | Debt id; resolve through the issue title anchor. The issue number may differ. |
| `https://github.com/Archright/Axiom/issues/<int>` | yes | Explicit issue URL; `<int>` is the issue number. |

Rules:

1. New markers SHOULD use `#<int>`.
2. Legacy `DEBT#<int>` markers MUST remain valid; the reconciler resolves them via the
   title anchor.
3. The Nim pragma form remains `{.axiomDebt: "#<int>"}` or
   `{.axiomDebt: "DEBT#<int>"}`. The `QUIRK(DEBT#xxx)` comment double binding remains
   mandatory wherever a quirk euphemism would otherwise be blocked.
4. A marker MUST resolve to an existing issue. An unresolvable marker is drift (§9).
5. A bare integer without `#`, or `DEBT-<int>` with a dash, is not a valid marker.

## 7. Determinism and offline rule

1. Required merge admission MUST be a pure function of the Git tree. It MUST NOT make
   network calls, read a JSON debt registry, read the clock, or use randomness.
2. Same tree + same marker set ??same required-check verdict.
3. Only the non-required reconciler MAY use the network. Its output is advisory and
   MUST NOT be consumed by a required check.
4. The reconciler MUST be deterministic for a fixed API snapshot: same snapshot +
   same rules ??same drift report.

## 8. Reconciler (non-required)

The reconciler is scheduled, non-required, fail-open, and logged.

1. It compares the issue set (open and closed) against Git-tree markers and against the
   required issue-form fields/labels.
2. It MUST log every drift finding with the debt id, the marker location (if any), and
   the observed issue number/state.
3. It MUST NOT close, reopen, create, or relabel issues by itself; mutations are a
   human/agent follow-up.
4. It MUST NOT block any merge.
5. The scheduled job is `debt-issue-reconciler` in
   `.github/workflows/drift-signal.yml` (daily cadence inherited from the
   `admission-ssot-drift` workflow_run plus manual dispatch). Its red state is
   drift signal, never merge authority.
5. An API error, rate limit, or search-index lag is logged and treated as
   **unobservable**, never as success and never as failure of merge.

## 9. Failure semantics

| Observation | Classification | Merge impact |
|---|---|---|
| Marker exists, issue missing | reconciler drift | **none** |
| Open issue exists, marker missing | reconciler drift | **none** |
| Issue missing a required label/field | reconciler drift | **none** |
| Closed issue says `UNRESOLVED` | reconciler drift | **none** |
| Duplicate `DEBT#` title anchors | reconciler drift; migration FAIL if found during migration | **none** |
| Reconciler API failure / rate limit / lag | logged unobservable | **none** |
| Required offline marker syntax failure | offline gate failure | merge blocked by that gate |
| Required `{.axiomDebt.}`/QUIRK double-binding violation | compile/gate failure | merge blocked |

The only merge-blocking debt checks are offline and syntax/structure based. Issue?�marker
semantic drift is never merge-blocking by design.

## 10. Migration parity and collision handling

1. The migration source is the frozen `data/debt_registry.json` snapshot (305 entries:
   302 numeric `DEBT#` + 3 legacy `DEBT-CI#`; 264 closed, 41 non-closed).
2. **Matching key is the `DEBT#<int>` title anchor.** A pre-existing issue with the
   same anchor MUST be updated/reused, never duplicated.
3. **Collision set**: `#384`/`DEBT#554`, `#385`/`DEBT#557`, `#347`/`DEBT#564`.
   - `#384`/`DEBT#554` is open and reused.
   - `#385`/`DEBT#557` is open in the registry but closed as an issue ??reopen.
   - `#347`/`DEBT#564` is open in the registry but closed as an issue ??reopen.
4. If two existing issues share an anchor, migration MUST stop for manual
   adjudication; it MUST NOT silently pick one.
5. Parity acceptance:
   - 305 entries represented exactly once (302 numeric `DEBT#` + 3 legacy `DEBT-CI#`;
     264 closed + 41 non-closed);
   - every non-legacy title has exactly one `DEBT#<int>` anchor; the 3 legacy
     `DEBT-CI#` titles keep their historical namespace and are closed and marker-free;
   - `contentHash`/`lineRange` copied where present (170/168), absent where absent
     (135/137), with no fabrication;
   - severity `low-medium` normalized to `medium` (1 entry) with the original preserved
     in the body;
   - the three collision issues are verified unique and in the required state.
6. The mapping table is `docs/evidence/debt_issue_migration_manifest_2026-12-03.json`;
   the checkpoint is `docs/evidence/debt_issue_migration_state.json`.

## 11. Explicit non-claims

This contract does **not** guarantee:

1. **Merge blocking.** Issue?�marker drift never blocks a merge.
2. **Network access in required checks.** Required checks are offline; the reconciler
   is the only network consumer.
3. **`contentHash`/`lineRange` fidelity.** Present in 170/168 of 305; absent values are
   not reconstructed.
4. **Silent theater registration.** A theater finding without the issue form and
   labels is invalid; it MUST NOT be treated as registered.
5. **Correct human resolution.** The issue records intent; it does not prove the fix.
6. **Reconciler freshness or completeness.** Rate limits and search lag can delay
   observation.
7. **Issue-number stability.** The issue number may differ from the debt id and may be
   referenced by URL or `#<int>`.
8. **That a closed issue means the underlying defect is fixed.** Read the body
   `resolution`; `FALSE_POSITIVE`, `WONT_FIX`, and `ORPHANED` are valid closed reasons.
9. **Enforcement of the legacy `DEBT-CI#` namespace.** The three historical entries are
   closed, marker-free, and outside the marker grammar; they are not a precedent for new
   debt ids.

## 12. References

- `docs/adr/0052-github-issues-debt-authority.md`
- `docs/adr/0029-debt-projection-writer-authority.md:62-65` (superseded)
- `docs/spec/debt_universe_audit.md:23,49`
- `docs/spec/debt_registry_schema.md` (historical schema; retired as authority)
- `docs/spec/debt_projection_contract.md:181` (offline invariant)
- `docs/agents/constitution_details.md:178` (current runtime rule; replaced)
- `AGENTS.md:76`, `:139-141`, `:162`
