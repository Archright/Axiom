# Commit-Gate Authority Contract

Status: descriptive contract. Snapshot of `origin/main` = 51b37593 (2026-11-29).
This document records which commit-path gate implementation is authoritative, what
each one actually blocks, and the gaps that remain. It does not change behaviour.

## 1. Scope and the two implementations

Two independent programs can call themselves "the commit gate". Nothing in the
repository previously stated which one owns the authority.

- **(A) `.githooks/pre-commit`** (411 lines). Invoked by a plain `git commit`.
  This is the developer path. It is a hand-written Bash script with six parts,
  each of which can refuse the commit.
- **(B) the orchestrator in `src/gate/gateway.nim`.** Reached via `axiom-gate`.
  This is the sanctioned agent path. It runs its own gate phase
  (`runGateHookWithTimeout`, `src/gate/gateway.nim:283`) which re-executes itself as
  `axiom-gate hook pre-commit`, then performs the commit with `--no-verify`
  (`src/gate/gateway.nim:445`).

(B) passes `--no-verify`, so in the (B) lane (A) never executes. The two
implementations share no code and are not composed; they are alternatives.

## 2. Judgment criterion

A (B)-versus-(A) comparison is decided by **effective failure-coverage domain**:
the set of bad commits each implementation is actually able to block.

It is not decided by:

- check-name count. (B) advertises fewer checks than (A) has parts, and that
  number alone says nothing about what is caught.
- gate-registry membership. A gate present in the registry is not thereby on the
  commit path; `skManual` entries never dispatch from a commit.

Only a state that can reach the repository despite passing the implementation
belongs to its coverage gap.

## 3. Comparison table

Line references are to the snapshot in the header.

| check | (A) .githooks/pre-commit | (B) gateway.nim orchestrator | verdict |
|---|---|---|---|
| Part 0a ancestor `config.nims` | `:15-26` refuses | absent | missing in (B) |
| Part 0b nested worktree topology | `:27-43` refuses | absent | missing in (B) |
| Part 1a `nim_check_gate` freshness | `:231-331` stamp binds `INPUT_IDENTITY` + `BINARY_SHA256` | CAS closure key (`src/core/gate/gate_cas.nim:98`, `:276`; `src/gate/gateway.nim:618`) | different mechanism, narrower identity |
| anti-theater (`anti-theater-gate`) | `:343` (Part 2) | `skPreCommit`, `src/gate/topology_spec.nim:21` | identical |
| layer enforcement (`layer-enforcement-gate`) | `:354` (Part 3) | `skPreCommit`, `src/gate/topology_spec.nim:413` | identical |
| nim check (`nim-check`) | `:329` (Part 1) | `skPreCommit`, `src/gate/topology_spec.nim:482` | identical |
| stale cert (`stale-cert-gate`) | `:367` (Part 4) | `skPreCommit`, `src/gate/topology_spec.nim:633` | identical |
| Part 5 `nim check src/cli/main.nim` | `:373-384` | absent (`cli-build` is `skManual`) | missing in (B) |
| Part 6 `publication_provenance_validator` | `:386-410` | absent as a gate | missing in (B) |

The four `identical` rows are identical in the sense that matters here: (B)
dispatches the same runner binaries (from CAS) against the same staged file list
that (A) passes on the command line.

## 4. Gaps in (B), one per subsection

### 4.1 Part 0a: `config.nims` in a strictly-above ancestor

(A) refuses when any directory strictly above the worktree toplevel contains a
`config.nims` (`.githooks/pre-commit:15-26`). Nim loads an enclosing
`config.nims` for every target beneath it, so such a file silently reconfigures
every build in the family.

Downstream authority: **none**. No gate in `src/gate/runners/`, no tool in
`tools/ci/`, and no admission probe inspects ancestor placement. Searching the
gates and the CI tools for ancestor or placement logic over `config.nims`
returns no match. A commit made through (B) in such a directory proceeds, and
nothing later catches it, because the condition is a property of the checkout
location rather than of the committed content. A remote CI job checks out into a
clean container and cannot observe the local placement at all.

### 4.2 Part 0b: nested worktree topology

(A) refuses when the worktree toplevel sits beneath another root registered in
`git worktree list --porcelain` (`.githooks/pre-commit:27-43`). Nested roots make
path resolution and the double-load described in 4.1 ambiguous.

Downstream authority: **none**. `tools/local_purity_check.nim:296-356` reads
`git worktree list` but only to create and sweep its own verifier-owned detached
worktrees; it asserts no nesting invariant on the committing toplevel. Like 4.1
this is a local checkout property that remote CI cannot see.

### 4.3 Part 1a: `nim_check_gate` freshness

This is the row where the mechanism differs most, and the difference is narrower
than the table's spacing suggests.

(A) computes `INPUT_IDENTITY` from content only: the nim genDepend transitive
closure of `src/gate/runners/nim_check_gate.nim`, the union of every
`src/gate/runners/*.nim`, and `tools/build_all_gates.nim` including its
`-d:release` flag string. A `vs1-gate-stamp/1` stamp in `.cache/` binds that
identity and `BINARY_SHA256` to `bin/nim_check_gate`; a sha mismatch with
unchanged inputs is treated as tampering and fails with no re-stamp path
(`.githooks/pre-commit:231-331`).

(B) does not use a stamp. Before running the gate phase it calls
`countMissingCasBinaries(repoRoot, gsPreCommit)` (`src/gate/gateway.nim:618`) and
fails closed if any pre-commit AOT gate lacks a CAS binary. The CAS path is not
an arbitrary location: `resolveCasBinaryPath` keys it on
`gateClosureSourceHash`, the transitive import-closure Merkle root of the gate
source over `src/`, combined with a build-environment hash
(`src/core/gate/gate_cas.nim:98`, `:113`, `:276`). Editing any file in the gate's
closure moves the key, so the expected binary is absent and the commit is
blocked.

Consequence: **the "a stale CAS binary passes (B)" formulation does not
reproduce.** A source edit that invalidates the closure produces a key miss, and
a miss is fail-closed. What remains genuinely narrower in (B):

- The builder identity is not bound. `tools/build_all_gates.nim` is outside the
  CAS key, so a change to the builder alone does not invalidate a cached binary,
  whereas (A) binds the builder sha and flag string into `INPUT_IDENTITY`.
- (A)'s input set is the conservative superset "every runner", so any runner
  change invalidates; (B) invalidates only on closure members. This makes (A)
  stricter, not more correct.
- The two lanes execute different binaries: (A) runs `bin/nim_check_gate`, (B)
  runs the CAS entry. A freshness proof for one says nothing about the other.

### 4.4 Part 5: `nim check src/cli/main.nim`

(A) runs `nim check --hints:off --warnings:off src/cli/main.nim` whenever the
staged change touches `src/` or `config/` (`.githooks/pre-commit:373-384`). The
hook's comment labels this `canonical_build_gate`, but no gate with that id,
entry, or manifest exists anywhere in the tree; Part 5 is a bare compiler
invocation with no gate identity. What it enforces is the compile-time
architecture invariants in the canonical CLI entry point, for example the
`procCount` ceiling.

(B) runs nothing equivalent in the pre-commit lane. The nearest registered gate
is `cli-build`, declared `stages = @[skManual]`
(`src/gate/manifest.d/cli-build.json`, `src/gate/topology_spec.nim`), and it is
invoked by no workflow at all.

Downstream authority: **partial, and incidental.** `admission-check` runs
`nim check --hints:off --nimcache:build/nimcache src/cli/main.nim`
(`.github/workflows/admission-check.yml:445`) as its nimcache soundness probe.
Its stated purpose is to prove a restored cache is consumable, but mechanically
it compiles the same entry point with the same compiler, so a broken invariant
fails it. `admission-check` is one of the seven required checks, so the failure
is caught before merge. The coverage is real but load-bearing only by
coincidence: the probe would be removed without anyone noticing the compile check
disappeared with it.

### 4.5 Part 6: `publication_provenance_validator`

(A) builds and runs `tools/ci/publication_provenance_validator.nim` on every
commit (`.githooks/pre-commit:386-410`). It covers publication provenance, PII
hygiene, forbidden `.log` and archive artifacts, and `THIRD-PARTY-NOTICES`
consistency.

The validator is registered in no gate. Its single non-hook reference is
`config/policy/merge_admission.json:109`, where it appears in `trustSurface`,
which only means a pull request editing that file is denied auto-merge. No stage
declaration anywhere names it, so (B) cannot dispatch it.

Downstream authority: **yes, on CI.** `.github/workflows/publication-integrity.yml:560-573`
runs it as the `[adjudicate] publication_provenance_validator` step, and
`publication-integrity` is one of the seven required checks. A commit that
violates provenance therefore still merges-blocked, though late: the failure
surfaces as a red check rather than at the commit boundary.

## 5. Mechanism statement

`--no-verify` is not a deduplication or a performance optimisation. It is the
mechanism that creates every gap above: it removes (A) from the (B) lane in its
entirety, so anything only (A) implements is absent rather than duplicated.

Receipt and CAS short-circuit machinery does exist on the (B) side, and it is
sound as far as it goes. But a receipt only proves that a gate ran. It says
nothing about a gate that was never wired into the orchestrator. Every gap in
section 4 is of the second kind, and no amount of receipt verification can
address it.

## 6. Dead short-circuit in the `axiom-gate hook` lane

`src/gate/gateway.nim:389` sets the context token to the bare output of
`git write-tree`:

```
contextToken = treeHash
```

A tree hash is 40 hexadecimal characters with no separator. The consumer at
`src/gate/gateway.nim:563` parses it as a two-field composite:

```
let parts = ctxId.split("_", maxSplit = 1)
```

`split` on `_` over a string that contains no `_` yields one part, so
`if parts.len == 2` is never true. The short-circuit at `:563` is dead code on
the `axiom-gate hook` lane.

Consequence: (B) is slower than intended. It does not make (B) less safe. The
gate phase runs in full every time instead of being skipped on a verified token,
which is the conservative direction. This is recorded because a dead
short-circuit is easy to mistake for a live safeguard when reading the file.

## 7. Structural binding

`skPreCommit` in `src/gate/topology_spec.nim` has exactly four entries: `:21`
anti-theater, `:413` layer-enforcement, `:482` nim-check, `:633` stale-cert. (The
`:413` entry declares `@[skPreCommit, skPrePush]`.)

Check 10 (`checkStageConsistency`, `src/gate/runners/manifest_consistency_gate.nim:400-433`,
invoked at `:647`) enforces a bijection in both directions: a gate declaring
`pre-commit` must have an invocation line in `.githooks/pre-commit`, and any
invocation line must belong to a gate declaring `pre-commit`. That is why the
four shared gates are formally bound and cannot silently drift in either
direction.

Part 0a, Part 0b, Part 5 and Part 6 have no `skPreCommit` declaration, so the
bijection does not constrain them and the orchestrator structurally cannot run
them. The (B) lane iterates stage membership (`runAllGatesParallel(gsPreCommit, ...)`,
`src/gate/orchestrator/hook/executor.nim:1431-1436`), so a gate that is not
declared is not merely skipped by accident: it is unreachable.

This is a declaration gap, not an implementation oversight. The orchestrator is
behaving exactly as specified. The fix is therefore a policy and registry change
(add declarations, register the runners, rotate the binaries), not a patch to
either implementation.

Part 5 is a special case: it has no gate identity at all, so closing its gap
requires creating a runner before it can be declared.

## 8. Risk acceptance

This contract documents a gap it does not fix. That is a deliberate accepted
risk, stated here so it is not mistaken for an oversight.

**(i) Why it is not fixed in this pull request.** Both implementations live in
surfaces that AGENTS.md §-1 declares FROZEN without explicit human-architect
approval: `src/gate/**` (the orchestrator, the topology spec, Check 10) and
`.githooks/**` (Part 0 through Part 6). The contract cannot be closed by an agent
acting unilaterally on either side. This document is the documentation of those
surfaces, never an edit to them.

**(ii) Compensating coverage, per gap.**

| gap | compensating control | strength |
|---|---|---|
| 4.1 ancestor `config.nims` | none | no control anywhere; local-only condition |
| 4.2 nested worktree | none | no control anywhere; local-only condition |
| 4.3 builder binding | none | CAS key omits the builder; a builder-only change reuses a cached binary |
| 4.4 Part 5 `nim check` | `admission-check` nimcache probe, `.github/workflows/admission-check.yml:445` | incidental, not intent-loaded |
| 4.5 Part 6 provenance | `publication-integrity` required check, `.github/workflows/publication-integrity.yml:560-573` | solid, but late (merge-blocking, not commit-blocking) |

For 4.1, 4.2 and 4.3 there is **no** compensating control. Those three are
carried without mitigation, and the honest statement is that a commit made
through the sanctioned (B) path in a badly placed worktree, or after a
builder-only change, is not caught by anything in this repository.

**(iii) Follow-up conditions.** The gap closes when all of the following hold:
the gate is declared in `skPreCommit` (or, for Part 5, a runner is created and
then declared), the gate is registered for `skPreCommit` so that a CAS binary is
produced and `countMissingCasBinaries` fails closed on it, and a rotation lands
so the new declaration and the binaries agree. The alternative single-step fix
is for the orchestrator to stop passing `--no-verify` at
`src/gate/gateway.nim:445`, which would make (A) authoritative for both lanes and
delete the class of gap rather than the instances.

This is tracked as a follow-up issue. It is not silently carried.

## 9. Stale documentation cross-reference

Two existing documents describe a pre-migration architecture. Neither is
authoritative and neither is corrected here; correcting them is a separate
decision with its own review.

- `docs/spec/hooks_architecture.md:19-31` describes the hook as a "pure
  dispatcher" that must not contain "gate invocations, or business rules".
  `:72-73` presents `gate_list.nim` as the gate SSOT and `:212-216` calls
  `.githooks/pre-commit` a "Bash dispatcher" with "No" validation logic. The
  present hook contains six parts of validation and dispatch, and `gate_list.nim`
  does not exist anywhere in the tree. The current registry is
  `src/gate/topology_spec.nim` plus `src/gate/manifest.d/`.
- `docs/agents/quality-gates.md:5-11` lists a pre-commit pipeline of five
  engines that the current hook does not run. Note the precise inaccuracy: of
  the names listed, `intent_gate`, `spec_presence_gate`, `test_coverage_gate`
  and `procedure_gate` still exist as runners but are all declared `skManual`,
  and `memory_policy_gate` has no runner, no manifest entry and no registry id at
  all. `nimtry` exists as a tool. So the list is stale as a description of the
  commit path rather than as a list of nonexistent gates.

A reader must not take either document as describing the current behaviour. This
contract supersedes both for the commit path.

## 10. Not claimed

- This comparison covers the pre-commit path only. Pre-push and every CI-side
  gate are out of scope, and nothing here should be read as a statement about
  them.
- This is a snapshot at the `origin/main` recorded in the header. Line numbers
  drift; the claims are about that revision.
- This does not assert that (A) is complete with respect to CI. It asserts only
  what (A) covers relative to (B), and the reverse. (A) may itself be missing
  checks that CI performs; that question is not examined here.
- Section 4.3 explicitly declines the stronger claim that a stale binary passes
  (B). The evidence in `src/core/gate/gate_cas.nim` contradicts that formulation,
  and the narrower builder-binding gap is what remains.

## 11. Owner decision (ratified 2026-12-01, issue #579)

The sanctioned commit-path owner is **(B), the orchestrator in
`src/gate/gateway.nim`**. The two lanes remain alternatives and are never
composed.

### 11.1 Why (B), not (A)

The decision must satisfy two criteria at once: local commit speed (warm target
< 10s, `docs/spec/anti_theater_gate.md:96`) and the impossibility of bypassing
the gate (fail-closed).

- (A) cannot be fail-closed. `git commit --no-verify` suppresses `pre-commit`
  (git-commit(1), githooks(5)), and `.githooks/` carries no compensating
  `prepare-commit-msg` or `commit-msg` hook that could re-run the checks. (A) is
  also undiscovered while `core.hooksPath` is unset. A bypass-impossible
  boundary therefore cannot be built on (A).
- (B) runs its gate phase before the inner commit, so it is the only lane where
  the sanctioned path always gates (`src/gate/gateway.nim:391` gates, `:445`
  commits). The bypass that remains — a raw `git commit` — skips either lane; it
  is the documented audited emergency path (`docs/agents/operations.md:142,159`;
  `.axiom/bypass_audit.jsonl`), with merge admission as the backstop.

### 11.2 `--no-verify` is retained (dedup, not bypass)

`src/gate/gateway.nim:445` keeps `--no-verify`. Removing it does not make (A)
authoritative (11.1) and, were `core.hooksPath` ever set, would execute the four
shared gates a second time within one commit — double adjudication against §2.6
single authority. Retaining it is the mechanism this contract already describes
(§5): it removes (A) from the (B) lane so the shared gates run exactly once.

### 11.3 `core.hooksPath` stays unset in the (B) lane

A guard that fails the commit when `core.hooksPath` is unset is rejected. The
sanctioned (B) lane is defined by running its own gates and passing
`--no-verify`, so "unset" is its expected state; failing on it would break every
sanctioned commit while adding no safety. Fail-closed on (B) comes from the
gate-binary presence check (DEBT#286, `src/gate/gateway.nim:410-428`) and the
AOT CAS `countMissingCasBinaries` (`src/gate/gateway.nim:618`), not from hook
discovery.

### 11.4 Warm budget (honest state)

This section creates no new measurement. The documented budgets are warm < 10s
(`docs/spec/anti_theater_gate.md:96`, `docs/spec/gate_registry.md:161`) and AOT
hit < 5s (`docs/spec/aot_pipeline.md:51,96`). No end-to-end measured warm
commit-gate total exists under `docs/evidence/`; recording one is a follow-up,
not a claim of this section.