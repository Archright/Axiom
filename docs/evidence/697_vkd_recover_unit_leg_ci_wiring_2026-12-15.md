# #697 / DEBT#548 - VKD recover unit leg CI wiring evidence (2026-12-15)

> **Nature**: Evidence record for the CI wiring of the VKD recovery unit
> contract (`tests/cli/test_vkd_recover.nim`) into the required
> `axiom-operational-slice` job, and for the negative control that proved a
> runtime assertion failure in that leg blocks the required context and the
> merge queue.
> **Date**: 2026-12-15.
> **Issue**: #697 (DEBT#548, closed 2026-12-14); closes the AC6 unit-test
> leg recorded as outstanding in the closure comment.
> **Work PR**: #1271 (head `34700cae346147bb0b899eb5fb4c6dbf9470db14`).
> **Landed commit**: `58a25465066920f7650e9d3f611629b19a7538a8` (merge
> commit of PR #1271); tree
> `a1eb3d546048fbf04fde1ce73645fd2eb4430448`; parents
> `580191e3e0e965b91eb2d73d03228ba78f584470` (base `main`) and
> `34700cae346147bb0b899eb5fb4c6dbf9470db14` (PR head).
> **Observed `origin/main` after landing**:
> `58a25465066920f7650e9d3f611629b19a7538a8`.
> **Change size**: one file, 30 inserted lines (no deletions).

---

## 1. Problem

`tests/cli/test_vkd_recover.nim` is listed in `make test-unit`, and no CI
target runs that target. The PR-E2 step in `axiom-operational-slice` drives
the live `ax vkd recover` CLI route, but the in-process unit contract
(classification reasons, exit codes, ledger schema, identity-digest
stability) executed in no CI target. Per AGENTS.md 0.9, a check no CI target
executes is a declaration, not a check: a regression in that contract could
land without failing any required context.

## 2. Change

One step was added to the existing required `axiom-operational-slice` job in
`.github/workflows/axiom-operational-slice.yml`, after the Contract G2
contract-unit step and before the fresh full-scope prove step. The step name
is `VKD recovery unit leg: wire tests/cli/test_vkd_recover.nim into a CI
target (#697 / DEBT#548)` and its command is:

```sh
AXIOM_HERMETIC_BUILDING=1 \
  TEST_FAST_ONE_OUT="build/test-fast-one/vkd-recover" \
  make test-fast-one T=tests/cli/test_vkd_recover.nim
```

The test is in-process only. Every assertion calls `cmdVkdRecover` with
`--max-targets 0`, so the prove loop breaks before any proof run and it never
spawns `ax prove`, never needs leanchecker, lake build, a pre-seeded state
root, or network. Each case seeds its own temp `AXIOM_STATE_DIR` and removes
it. `bin/ax` is already produced earlier in the job by `ci-compile` and only
satisfies the `tests/config.nims` compile guard. `TEST_FAST_ONE_OUT` keeps
the produced binary inside the gitignored `build/` tree and away from the
frozen admission callee slot, so the later clean-tree assertions
(`workingTreeClean`, `captureRunSubject`) stay satisfied.

Unchanged: the check-run identity `axiom-operational-slice`, the seven
required contexts, every file under `config/`, the epoch manifest, and
`admission-check.yml`.

## 3. Queue landing and the three venues

Local run with the exact CI shape exited 0 and reported nine `[OK]` lines.
`bash tools/ci/validate_workflow_shell.sh` checked 297 run blocks with zero
failures.

PR #1271 entered the queue at position 1 and merged at
2026-12-14T19:35:36Z. No direct merge or ruleset bypass was used.

The new step executed and concluded `success` in all three venues of the same
test contract:

- PR venue: [run 49371053430](https://github.com/Archright/Axiom/actions/runs/49371053430)
  on head `34700cae346147bb0b899eb5fb4c6dbf9470db14`; job
  `axiom-operational-slice` concluded `success`.
- merge_group venue: [run 49372876509](https://github.com/Archright/Axiom/actions/runs/49372876509)
  on head `58a25465066920f7650e9d3f611629b19a7538a8`; job
  `axiom-operational-slice` concluded `success`.
- push(main) venue: [run 49374435622](https://github.com/Archright/Axiom/actions/runs/49374435622)
  on head `58a25465066920f7650e9d3f611629b19a7538a8`; job
  `axiom-operational-slice` concluded `success`.

In each of the three runs the Contract G2 step before the new step and the
fresh full-scope prove step after it also succeeded, so the new leg sits
inside the same required job without displacing its neighbours.

Topology of this landing: the merge_group run head equals the landed commit
(G == L), and the parents of the landed commit are the live base plus the PR
head, so the ADR-0027 alpha shape held for this landing as well.

## 4. Negative control: runtime assertion failure blocks the required context

A throwaway branch (`tmp/1271-negative-control-s2`, PR #1272, head
`21bcf12800bea3aa423e1205f88907bd75f069d8`) changed one expectation in the
first test of `tests/cli/test_vkd_recover.nim` by one unit:

```nim
check ledger["summary"]["unreachable"].getInt(0) == UnreachableSymbols.len + 1
```

This is a runtime assertion failure, not a compile error. Locally the test
binary compiled (21504552 bytes), then the assertion failed at line 77 with
`ledger["summary"]["unreachable"].getInt(0) was 16`, and the test process
exited 2.

On the PR venue ([run 49376497749](https://github.com/Archright/Axiom/actions/runs/49376497749)):

- the new step `VKD recovery unit leg ...` concluded `failure`;
- the job `axiom-operational-slice` concluded `failure`;
- the following step `Fresh full-scope prove ...` was skipped (fail-closed);
- the required context `axiom-operational-slice` reported `FAILURE`;
- `mergeStateStatus` was `BLOCKED`;
- `enqueuePullRequest` returned `UNPROCESSABLE` with the message "Pull
  request has failing required statuses and Pull request Required status
  check \"axiom-operational-slice\" is failing."

Cleanup was verified: PR #1272 was closed at 2026-12-14T19:53:38Z, the
remote branch was deleted (ref lookup returns 404), the local branch and
worktree were removed, no branch under `heads/tmp` remains, and `origin/main`
stayed at `58a25465`.

## 5. Surface and rotation

`.github/workflows/axiom-operational-slice.yml` is CONTROLLED (exact entry)
and is an App trust-surface path; the merge_group venue reported a
mismatch-only reason and auto-admitted per ADR-0054 section 4, as observed by
the success of run 49372876509. The workflow path, the test path, the
Makefile, and `ci/test_fast_one_slot.mk` are not trusted-checker-closure
members, so no rotation pin re-anchor was required. No file under `config/`,
no `src/gate/architecture_policy.lock`, and no `admission-check.yml` pin was
touched.

## 6. Residual limits

This record closes the AC6 unit-test leg only. It does not change solver
capability, the #672 numerator, the pending #1254 owner decision, or the #697
AC7 leanchecker residual. The observed runs are single-shot observations of
this landing and do not claim behavior across other pull requests.
