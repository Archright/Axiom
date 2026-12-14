# CI Native Evidence Procedure - merge_group landings (2026-12-15)

> **Nature**: Evidence procedure record for issue #1250 step 3. It records how
> the four ADR-0027 Phase 0 landing queries are answered from GitHub-native
> evidence (`git` on `main` plus the Actions API) instead of the
> `merge-group-payload-*` artifacts.
> **Date**: 2026-12-15.
> **Issue**: Archright/Axiom #1250, step 3. Baseline measured read-only at
> `origin/main` = `50f903fbe4feda70b9c2a6167a49d8dd38df3d8e`.
> **Work branch**: `docs/1250-native-evidence-procedure` (clone-first,
> AGENTS.md section 2.7).
> **Worktree**: `/home/wintr/axiom-g2-1250` (WSL-native).
> **Procedure only, no cut**: no workflow, gate, ruleset, or configuration
> file is changed by this record.

---

## 1. Scope and authority boundary

This document defines and demonstrates a repeatable, read-only procedure. It
states which native GitHub facts answer the four ADR-0027 Phase 0 queries about
a merge-queue landing, with the exact commands and measured results for three
real landings (PR #1257, PR #1261, PR #1263).

What this record does not do:

| Boundary | State |
|---|---|
| `.github/workflows/probe-merge-queue.yml` | unchanged; `probe-capture` and `probe-judge` and their steps were not removed or edited |
| `merge_group` payload capture and artifact upload | retained; no automation changed by this PR |
| ADR-0027 Phase 0 | remains PROPOSED; any status change or cut is architect-only |
| Issue #1250 acceptance criterion 5 | unchanged: the `merge_group` payload capture must not be removed while any open ADR-0027 Phase 0 question still depends on it |
| Other surfaces | no change to `src/gate/**`, `Makefile`, `.github/**`, `AGENTS.md`, or `config/**` |

---

## 2. Definitions

| Symbol | Meaning | Native source |
|---|---|---|
| B | PR base SHA at admission: the base the queue group was built on; first parent of L | `git log --format="%H %P" -1 <L>` (first parent) |
| H | PR head SHA: final head commit of the merged PR; second parent of L | `git log --format="%H %P" -1 <L>` (second parent); `gh pr view <N> --json headRefOid` |
| G | merge-group SHA: `head_sha` of the `merge_group` Actions runs (`GITHUB_SHA` on the `merge_group` event) | Actions API `GET /repos/{owner}/{repo}/actions/runs?event=merge_group`; run `head_sha` |
| L | landing commit that actually entered `main` (the PR merge commit) | `git rev-parse origin/main`; `git log --format="%H %P" -1 <L>` |

Note on B: the pull-request API field `baseRefOid` records the branch-point
base of the PR, which can be older than the admission base. For PR #1261
`gh pr view 1261 --json baseRefOid` returned
`3086c2ea260593a994c1bedb37de9fba20e16464`, while the first parent of L (the
live `main` tip at queue admission) is
`df0507d5eb0146bec6dd54428bb507dc256c803a`. This procedure therefore takes B
from parent 1 of L, not from `baseRefOid`.

---

## 3. The four queries

All four queries are answerable from the landing commit L on `main` and the
`merge_group` run identity recorded by the Actions API.

### Q1: G equals L (the tested candidate is the landed commit)

```sh
git rev-parse <L>
gh api "repos/Archright/Axiom/actions/runs?event=merge_group&head_sha=<L>&per_page=100" \
  --jq '.workflow_runs[] | [.id,.head_sha,.conclusion,.name] | @tsv'
```

Proves: the `merge_group` run `head_sha` (G) is identical to the commit on
`main` (L). The filtered run list is non-empty and every row carries
`head_sha == L`.

### Q2: parent 1 of L equals B

```sh
git log --format="%H %P" -1 <L>
```

Proves: the first parent of the landed merge commit is the `main` tip the
queue group was built on (the admission base B).

### Q3: parent 2 of L equals H

```sh
git log --format="%H %P" -1 <L>
gh pr view <N> --repo Archright/Axiom --json headRefOid
gh api repos/Archright/Axiom/actions/runs/<run_id> --jq '.pull_requests'
```

Proves: the second parent of L is the final PR head commit. Measured on the
merge_group runs in section 4, the run `pull_requests` field returns `[]`, so
the native PR binding for H is git parent 2 cross-checked against `gh pr view`
`headRefOid`; the run payload itself does not carry it.

### Q4: tree of L equals tree of G

```sh
git rev-parse <L>^{tree}
git rev-parse <G>^{tree}
```

Proves: the tested candidate and the landed commit have the same content tree.
When Q1 holds (G equals L) the comparison is trivially true; it is meaningful
when G and L differ, for example when reading an unreachable group G through
the REST fallback in section 5.

---

## 4. Measured results

Measured on 2026-12-15 in `/home/wintr/axiom-g2-1250` with `origin/main` =
`50f903fbe4feda70b9c2a6167a49d8dd38df3d8e`. All SHAs are full 40-hex.

### 4.1 Landing identity

| PR | L (landing commit) | B = parent 1 of L | H = parent 2 of L | G = merge_group run head_sha |
|---|---|---|---|---|
| #1257 | `02b2d9b571fa0f38b5e7cade30a37837144b3227` | `d37aa55cd939fe04d4539638612a1a4a9d63af9b` | `2a1d650680b2265da222f1abacfac3f9f35ceca6` | `02b2d9b571fa0f38b5e7cade30a37837144b3227` |
| #1261 | `2c6350d4c7790685b3b83646cc955b9206f94f5d` | `df0507d5eb0146bec6dd54428bb507dc256c803a` | `e664d0862a1ef56cd43786b1f8ef6a6e8824620a` | `2c6350d4c7790685b3b83646cc955b9206f94f5d` |
| #1263 | `50f903fbe4feda70b9c2a6167a49d8dd38df3d8e` | `2c6350d4c7790685b3b83646cc955b9206f94f5d` | `082c5967977a651265c614dbc80bbd069afbf74d` | `50f903fbe4feda70b9c2a6167a49d8dd38df3d8e` |

Cross-checks:

- `gh pr view` `headRefOid` equals H for all three: #1257
  `2a1d650680b2265da222f1abacfac3f9f35ceca6`, #1261
  `e664d0862a1ef56cd43786b1f8ef6a6e8824620a`, #1263
  `082c5967977a651265c614dbc80bbd069afbf74d`.
- `gh api repos/Archright/Axiom/actions/runs/49312682781 --jq .head_sha`
  returned `2c6350d4c7790685b3b83646cc955b9206f94f5d` (PR #1261).
- The run list query for `head_sha=50f903fb...` returned 8 `merge_group` runs
  (all success): `49322172420` generation-acceptance, `49322172552`
  bsec-integrity, `49322172665` publication-integrity, `49322172753`
  axiom-operational-slice, `49322172666` probe-merge-queue, `49322172831`
  observer-manifest-consistency, `49322173197` admission-gate, `49322173603`
  trusted-writer-set.
- The run list query for `head_sha=2c6350d4...` returned 8 `merge_group` runs
  (all success): `49312682368` publication-integrity, `49312682600`
  probe-merge-queue, `49312682781` axiom-operational-slice, `49312682793`
  observer-manifest-consistency, `49312682850` admission-gate, `49312682864`
  bsec-integrity, `49312682925` generation-acceptance, `49312683003`
  trusted-writer-set.
- The run list query for `head_sha=02b2d9b5...` returned 8 `merge_group` runs
  (all success): `49268665343` publication-integrity, `49268665359`
  generation-acceptance, `49268665361` probe-merge-queue, `49268665371`
  axiom-operational-slice, `49268665401` observer-manifest-consistency,
  `49268665415` bsec-integrity, `49268665445` trusted-writer-set, `49268665652`
  admission-gate.
- Run `49268665371` had `event=merge_group`, `head_sha` =
  `02b2d9b571fa0f38b5e7cade30a37837144b3227`, `conclusion=success`,
  `pull_requests=[]`.
- `git cat-file -e` on the two unreachable group commits in section 5 fails
  locally; their objects are absent from the clone.

### 4.2 Trees and query results

For PR #1257, tree of L is `eecba8c78b860d8c027b601b843ed7f1463744a6` and tree of H is `eecba8c78b860d8c027b601b843ed7f1463744a6`. All four queries hold: G equals L, the first parent of L equals B, the second parent of L equals H, and tree of L equals tree of G.

For PR #1261, tree of L is `63c4baefdbdeef04da7c183fa45042e956471824` and tree of H is `89e8a707e059d5d6b34ab07022e2439261cf9779`. All four queries hold: G equals L, the first parent of L equals B, the second parent of L equals H, and tree of L equals tree of G.

For PR #1263, tree of L is `586fa44d0dc3db5e3bb3d94f088e5d838c96054d` and tree of H is `586fa44d0dc3db5e3bb3d94f088e5d838c96054d`. All four queries hold: G equals L, the first parent of L equals B, the second parent of L equals H, and tree of L equals tree of G.

For PR #1261, `tree(L)` differs from `tree(H)` because L is the merge result
computed on the newer base `df0507d5...` while H was authored on the older
branch-point base `3086c2ea...`. Q4 compares L to G (both
`63c4baefdbdeef04da7c183fa45042e956471824`), not to H, so it holds.

---

## 5. REST fallback when G never reached main

When a group is tested and then rejected by the queue, its group commit G is
never reachable from `main` and is absent from a normal clone. The native read
is still available over REST:

```sh
gh api repos/Archright/Axiom/git/commits/<G> \
  --jq '[.sha, (.parents|map(.sha)), .tree.sha]'
```

Two measured unreachable group commits:

The first group commit, `72f143e1477020e3da8f8f31f289bfc840c265b5`, has parents `df0507d5eb0146bec6dd54428bb507dc256c803a` and `e664d0862a1ef56cd43786b1f8ef6a6e8824620a` and tree `63c4baefdbdeef04da7c183fa45042e956471824`. It was tested by 8 merge_group runs at 2026-12-14T14:29:38Z; the publication-integrity job failed in run `49309500914` and the other seven jobs succeeded.

The second group commit, `c07e1025e32b28c370735ac948846827af66552f`, has parents `2c6350d4c7790685b3b83646cc955b9206f94f5d` and `082c5967977a651265c614dbc80bbd069afbf74d` and tree `586fa44d0dc3db5e3bb3d94f088e5d838c96054d`. It was tested by 8 merge_group runs at 2026-12-14T15:21:19Z; the admission-gate job failed in run `49320531828` and the other seven jobs succeeded.

Neither SHA is an ancestor of `origin/main` (`git merge-base --is-ancestor`
returns non-zero), and both are absent from local git (`git cat-file -e`
fails). The REST response still returns the full parent list and tree. The
parents and tree of `72f143e1...` match B, H, and tree(L) of PR #1261; the
parents and tree of `c07e1025...` match B, H, and tree(L) of PR #1263. This
demonstrates that `GET /repos/{owner}/{repo}/git/commits/{sha}` is the native
alternative for a G that never reached `main`, and that Q2, Q3, and Q4 can be
evaluated for an unlanded group without the payload artifact.

---

## 6. Correction note - PR #1257 G definition

An earlier audit comment on #1250 (2026-12-14, comment `7696505953`) recorded
this row for PR #1257:

- Earlier audit row: L is `02b2d9b571fa0f38b5e7cade30a37837144b3227`, G is `2a1d650680b2265da222f1abacfac3f9f35ceca6`, L equals G is false, the second parent of L equals G is true, and tree of L equals tree of G is true with tree `eecba8c78b860d8c027b601b843ed7f1463744a6`.
- Native-definition row: L is `02b2d9b571fa0f38b5e7cade30a37837144b3227`, G is `02b2d9b571fa0f38b5e7cade30a37837144b3227`, L equals G is true, the second parent of L equals H is true with H `2a1d650680b2265da222f1abacfac3f9f35ceca6`, and tree of L equals tree of G is true because G equals L.

This is a definition correction, stated factually:

- Under the native definition, G is the `merge_group` run `head_sha`. For PR
  #1257 all 8 `merge_group` runs, including `49268665371`, have `head_sha`
  `02b2d9b571fa0f38b5e7cade30a37837144b3227`, which equals L. So G equals L
  and Q1 is true.
- `2a1d650680b2265da222f1abacfac3f9f35ceca6` is H: it is the single-parent PR
  head commit (`git log --format="%H %P" -1 2a1d6506...` shows one parent,
  `2ebc61268217757df01b050280bfae6f13cbfbe8`), it equals PR #1257
  `headRefOid`, and it is parent 2 of L. It is not the group SHA.
- Because G equals L, the ADR-0027 query written as `parent2(L) == G` cannot
  hold (a commit is not its own parent). The testable native form is
  `parent2(L) == H`, which is true (`2a1d6506...`).

---

## 7. Reproduce commands used for this record

```sh
git log --format="%H %P" -1 2c6350d4c7790685b3b83646cc955b9206f94f5d
git rev-parse 2c6350d4c7790685b3b83646cc955b9206f94f5d^{tree}
git rev-parse e664d0862a1ef56cd43786b1f8ef6a6e8824620a^{tree}
gh api repos/Archright/Axiom/actions/runs/49312682781 --jq .head_sha
git log --format="%H %P" -1 50f903fbe4feda70b9c2a6167a49d8dd38df3d8e
git rev-parse 50f903fbe4feda70b9c2a6167a49d8dd38df3d8e^{tree}
git rev-parse 082c5967977a651265c614dbc80bbd069afbf74d^{tree}
gh api "repos/Archright/Axiom/actions/runs?event=merge_group&per_page=100" \
  --jq '.workflow_runs[] | select(.head_sha=="50f903fbe4feda70b9c2a6167a49d8dd38df3d8e") | [.id,.head_sha,.conclusion] | @tsv'
git log --format="%H %P" -1 02b2d9b571fa0f38b5e7cade30a37837144b3227
gh api repos/Archright/Axiom/actions/runs/49268665371 --jq '.pull_requests'
gh api repos/Archright/Axiom/git/commits/72f143e1477020e3da8f8f31f289bfc840c265b5 \
  --jq '[.sha, (.parents|map(.sha)), .tree.sha]'
gh api repos/Archright/Axiom/git/commits/c07e1025e32b28c370735ac948846827af66552f \
  --jq '[.sha, (.parents|map(.sha)), .tree.sha]'
```

---

## 8. Boundary statement

- No workflow or automation file is modified by this PR; this file is the only
  addition.
- The `merge_group` payload capture steps in
  `.github/workflows/probe-merge-queue.yml` were not removed, and the workflow
  is unchanged.
- ADR-0027 Phase 0 (`docs/adr/0027-queue-delegation.md`) remains PROPOSED and
  architect-only; this record is procedure evidence, not an ADR decision.
- Issue #1250 acceptance criterion 5 is unchanged: the `merge_group` payload
  capture remains in place while any open ADR-0027 Phase 0 question depends on
  it.
