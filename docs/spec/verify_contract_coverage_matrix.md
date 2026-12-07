# Verify-Contract Coverage Matrix and Dead-Reference Diagnosis

Status: current-state observation at origin/main commit fac14eb1 (2026-12-07).
Scope: the local Productization Contract Preservation entrypoint `make verify-contract`,
its subtargets G1, G2, G4, G6 and G7, the CI workflows that do and do not execute
them, and the `unified_gate_runner_procs` source that the local G1 build judges.

This document records what is executed, where it is executed, who holds authority,
and which gaps remain. It does not claim CI coverage that does not exist. Where a
target is local-only, that fact is stated explicitly and marked as a gap.

## 1. Executive summary

The repository has two distinct verification surfaces that are easy to conflate.

The first surface is the canonical local entrypoint `make verify-contract`. It fans
out to G2, G1, G6/G4 and the G7 consumer in parallel. No tracked GitHub Actions
workflow invokes this target. Its results therefore have developer-local authority
only, and a local red result is not a merge-admission signal.

The second surface is the pair of CI steps that the `axiom-operational-slice`
workflow actually runs. The `axiom-operational-slice` job runs
`make verify-contract-release-e2e-full` (G7-full, the producer). The `static-gates`
job runs `make local-verify-static-ci`, which expands to the explicit
`GATES_FAST` union `GATES_STATIC` list. These are the only two verify-contract-family
commands that are executed by tracked CI.

G2 (`make verify-contract-unit`), G1 (`make verify-invariant-mutation`) and
G6/G4 (`make verify-scenario-oracles`) are local-only. One G2 member test is run
individually by a CI step, but the G2 target itself is not run by any CI job.

The local G1 target currently fails for a specific and diagnosable reason. The
`tools/build_all_gates.nim` driver used to consult `data/debt_registry.json` to skip
gate sources that the owner had accepted as permanently dead. Commit 57ecfa81
purged the debt-registry toolchain, so the skip list is now empty by design. Two
previously skipped sources are consequently compiled and judged: the orphan
`unified_gate_runner_procs` module and the dead `documentation_first_gate_selftest`
module. Both fail.

The orphan module is permanently uncompilable. It contains two textual `include`
statements whose targets have never existed in any tracked commit. The current
failure is reproduced exactly in section 7.

## 2. Authority model

GitHub is the merge-admission authority. A green local run of any target in this
document does not substitute for a required check, and a red local run of a
local-only target does not block a merge by itself.

The per-surface authority is therefore:

- For CI-executed steps, the authority is the GitHub ruleset and merge queue that
  observe the workflow result for the `pull_request`, `merge_group` and `push`
  events.
- For `make verify-contract` and its local-only subtargets, the authority is the
  developer invoking the command. The result is evidence for the developer, not a
  merge-admission verdict.
- For gate sources discovered by `tools/build_all_gates.nim`, the authority is the
  local G1 build only. No CI step builds the full `build_all_gates` universe.

The workflow header states the intended split. The G7-full step is the certificate
producer. The static-gate step enforces the declared static set at merge admission.
Neither step is a substitute for the other.

## 3. CI entrypoints that actually exist

The tracked workflow is `.github/workflows/axiom-operational-slice.yml`. It runs on
`pull_request`, `merge_group`, `push` and `workflow_dispatch`. The relevant jobs and
steps are:

```text
job axiom-operational-slice
  step "Prove, replay the same certificate through the kernel, assert the verdict"
    run: make verify-contract-release-e2e-full

job static-gates
  step "Enforce the declared static gate set (GATES_FAST + GATES_STATIC)"
    run: make local-verify-static-ci
```

The following grep over every tracked workflow shows that no other verify-contract
family command is invoked. Comment lines are included in the result because they
document the same split.

```text
$ grep -rn "verify-contract" .github/workflows/
.github/workflows/axiom-operational-slice.yml:4:  Lean kernel via `make verify-contract-release-e2e-full` ...
.github/workflows/axiom-operational-slice.yml:10: Producers: `tools/ci/run_manifest.jq` + Makefile ...
.github/workflows/axiom-operational-slice.yml:174:        run: make verify-contract-release-e2e-full
.github/workflows/axiom-operational-slice.yml:256:        # `make verify-contract` is the documented canonical local enforcement
.github/workflows/axiom-operational-slice.yml:258:        # G2 (`verify-contract-unit`, Makefile:1037) includes this file, but no
```

The workflow comment at lines 256 to 258 is itself an admission that no CI target
runs G2. This document preserves that admission rather than converting it into an
implied guarantee.

## 4. Reference chain

### 4.1 The `make verify-contract` fan-out

`make verify-contract` first runs the serial artifact prebuild, then launches four
sub-makes in the background and collects their status files. The fan-out membership
is defined once in `CONTRACT_FANOUT_TARGETS` in the Makefile.

```text
make verify-contract
  -> verify-contract-artifacts
       serial prebuild of bin/feature_manifest_generator and bin/sync_certs
       serial seed of bin/ax unless bin/ax is the CAS stable-entry symlink
  -> g2   -> make verify-contract-unit
  -> g1   -> make verify-invariant-mutation
  -> g6g4 -> make verify-scenario-oracles
  -> g7   -> make verify-contract-release-e2e-consume
             (omitted only when CONTRACT_SKIP_G7=1)
```

The serial baseline target `verify-contract-serial` runs the same members
sequentially. The G7 consumer prefers the canonical producer artifacts
`logs/verify_contract_e2e_report.json` and `logs/ax_proof_state.json` when both
exist, and falls back to a full prove when either is missing. The producer is
`verify-contract-release-e2e-full`, which CI runs.

### 4.2 G1 and the auto-discovered gate universe

G1 is not a small hand-written test list. It is invoked through the purity-check
wrapper, which runs the build-all-gates driver inside an isolated worktree.

```text
make verify-invariant-mutation
  -> bin/purity_check --warm-nimcache --exec-cmd 'bash tools/invariant_mutation_harness.sh'
  -> isolated worktree
  -> bin/build_all_gates --release
  -> discoverGates() scans every .nim file directly under src/gate/runners
  -> the gate named unified_gate_runner_procs is compiled from
     src/gate/runners/unified_gate_runner_procs.nim
  -> include unified_gate_runner_procs_helpers
  -> include unified_gate_runner_procs_scanners
```

`tools/build_all_gates.nim` has a function named `registryBoundDeadSkips`. Before
the purge, it read `data/debt_registry.json` and returned a skip record for each
gate source whose bytes matched a closed `WONT_FIX` entry in the
`Theater/Dead Gate` category. The function is fail-closed. If the registry file is
missing, it returns no skips, so every discovered gate is compiled and judged.

Commit 57ecfa81, titled "refactor(debt): purge debt registry toolchain", removed
`data/debt_registry.json`. The G1 universe therefore no longer receives the
accepted-dead skips that the owner had recorded. This is the precise mechanism by
which G1 depends on the removed debt registry.

### 4.3 The dead `unified_gate_runner_procs` reference

The module `src/gate/runners/unified_gate_runner_procs.nim` describes itself as a
composition root. Its first twenty-one lines are imports and two textual includes.
The include targets do not exist.

`git log --all` over the two include target names returns nothing. The name-only
form over all history also returns nothing. The only commit that has ever touched
the composition root is the initial public baseline c021c338. No explicit import of
`unified_gate_runner_procs` exists anywhere in tracked `src`, `tests`, `tools`,
`ci`, `.github` or the Makefile. The only name references are string-SSOT list
items in `src/gate/helper_spec.nim` and its generated projections
`src/generated/helper_registry.nim`, `src/generated/build_metadata.json` and
`src/generated/type_registry_metadata.json`. Those are registry strings, not Nim
imports. The module is nevertheless discovered as a gate by the directory scan in
`tools/build_all_gates.nim`, which is why the local G1 build attempts to compile
it.

The pre-purge registry contained a closed entry for this source, DEBT#491, in the
`Theater/Dead Gate` category with a `WONT_FIX` resolution. Its title called the
module a "permanently uncompilable dead gate remnant" and its description recorded
that neither include target exists in any commit. The entry also recorded an owner
decision dated 2026-10-07: the remnant purge was deliberately not landed and the
file was accepted as permanent debt. That recorded decision is the primary reason
this change does not purge the file.

The second currently failing gate, `documentation_first_gate_selftest`, also had a
closed accepted-dead entry before the purge: DEBT#492, same category and same
owner decision. Its current compile error is an undefined identifier named
`stderrOut`. It is an independent pre-existing defect, not a consequence of the
dead include.

## 5. Coverage matrix

The matrix is the primary deliverable of this document. Each row records the local
entrypoint, the CI workflow or job when one exists, the authority, the current
coverage, the known local-only gap, and the required follow-up.

| Target or gate | Local entrypoint | CI workflow and job | Authority | Current coverage | Known local-only gap | Required follow-up |
|---|---|---|---|---|---|---|
| `make verify-contract` | `make verify-contract` | None | Local developer only | Orchestrates G2, G1, G6/G4 and the G7 consumer locally | Not invoked by any tracked workflow; fails locally at G1 and at the G7 consumer without proof artifacts and gate history | Decide whether any part should be promoted to CI, and resolve the G1 accepted-dead gap |
| G2 `make verify-contract-unit` | `make verify-contract-unit` | None as a target; one member test is run by a step in the `axiom-operational-slice` job | Local developer only | Runs the ten tests in `CONTRACT_UNIT_TESTS` | No CI target runs the full G2 set; the workflow comment at lines 256 to 258 acknowledges this | Promote full G2 to a CI step or record the local-only status in the product contract |
| G1 `make verify-invariant-mutation` | `make verify-invariant-mutation` | None | Local developer only | Runs the mutation harness and the isolated `build_all_gates` universe | Fails because the purged debt registry no longer supplies accepted-dead skips; two dead gates are judged | Owner decision on the two dead gate sources or on a replacement accepted-dead authority |
| G6/G4 `make verify-scenario-oracles` | `make verify-scenario-oracles` | None | Local developer only | Runs the scenario oracles and the negative compile-reject oracle | Not invoked by any tracked workflow | Promote to CI or record local-only status |
| G7-full `make verify-contract-release-e2e-full` | `make verify-contract-release-e2e-full` | `.github/workflows/axiom-operational-slice.yml`, job `axiom-operational-slice` | GitHub ruleset and merge queue | CI-covered on pull request, merge group and push | None for the producer itself | None |
| G7 local `make verify-contract-release-e2e` | `make verify-contract-release-e2e` | None | Local developer only | Local same-executable prove, report and status | Calls `bin/ax status --json`, which exits 1 without gate history | Decide whether to generate history or decouple status from the local path |
| G7 consumer `make verify-contract-release-e2e-consume` | `make verify-contract-release-e2e-consume` | None | Local developer only | Consumes the producer artifacts when present, otherwise falls back to a full prove | Same `ax status` history requirement; CI does not run this target | Same as the G7 local row |
| `make local-verify-static-ci` | `make local-verify-static-ci` | `.github/workflows/axiom-operational-slice.yml`, job `static-gates` | GitHub ruleset and merge queue | CI-covered over `GATES_FAST` union `GATES_STATIC` | Does not include G1, G2 or G6/G4 by design | None for its declared scope |
| `unified_gate_runner_procs` gate | `bin/build_all_gates --release` through G1 | None | Local G1 build only | None; the source cannot compile | Textual includes target files that never existed in tracked history | Owner decision to purge the orphan or restore an accepted-dead authority |

Two clarifications are material and are stated here to prevent overclaiming.

First, the CI step in the `axiom-operational-slice` job that executes
`tests/unit/test_make_probe_integration.nim` is a subset check. That file is a
member of `CONTRACT_UNIT_TESTS`, but the step runs only that file. It does not make
G2 a CI-covered target.

Second, `local-verify-static-ci` is a static-gate enforcer. Its gate list is the
Makefile definition of `GATES_FAST` and `GATES_STATIC`. It is not the
`build_all_gates` universe, and it therefore does not exercise the orphan source.

## 6. Nim `include` semantics

The observed failure is a compile-time resolution failure, not a runtime
degradation. The official Nim manual, section "Include statement", states:

> The include statement does something fundamentally different than importing a
> module: it merely includes the contents of a file. The include statement is
> useful to split up a large module into several files.

The manual is available at
https://github.com/nim-lang/nim/blob/devel/doc/manual.md. The pinned local
toolchain carries the same text in its own manual at
`/opt/nim-2.2.10/doc/manual.md` section "Include statement" (lines 7027 to 7032).
Textual inclusion means the compiler opens the named file at compile time. A
missing include target is a hard compile error and cannot be skipped, defaulted or
resolved at runtime.

The exact observed error is recorded in section 7.5.

## 7. Known local-only failure modes with evidence

The commands in this section were run in the W2 worktree at fac14eb1. No attempt
was made to force a green local `make verify-contract`.

### 7.1 `make verify-contract` is not a CI entrypoint

The grep in section 3 shows only `make verify-contract-release-e2e-full` and
`make local-verify-static-ci` as executable `run:` lines. There is no
`run: make verify-contract` anywhere. The canonical local wrapper is local-only.

### 7.2 G2 is local-only

No tracked workflow invokes `make verify-contract-unit`,
`make verify-invariant-mutation` or `make verify-scenario-oracles`. The workflow
comment at lines 256 to 258 explicitly says that no CI target runs G2. The only
G2-member execution in CI is the single-file make-probe step.

### 7.3 The G7 local status and history gap

The non-full G7 targets call `bin/ax status --json`. That command reads the
repository-local gate history file. When the file is absent, it emits a parseable
absence document and exits non-zero. The exact observed result in a fresh worktree
is:

```text
$ bin/ax status --json
{"status":"no-history","run":null}
$ echo $?
1

stderr:
No gate history found. Run a pipeline first.
  (Expected file: .axiom/gate_history.jsonl)
```

The G7-full recipe does not invoke `ax status`, and no step in that recipe appends
to the gate history. The CI producer therefore does not depend on history. The
local consumer path does, and `make verify-contract` inherits that dependency. That
is the G7 local-only gap recorded in the matrix.

### 7.4 G1 fails on the accepted-dead gates

The exact command and the tail of the observed output are:

```text
$ make verify-invariant-mutation
...
Total:   83
Passed:  81
Skipped: 0  (accepted dead; not judged)
Failed:  2

Failed gates:
  - documentation_first_gate_selftest
  - unified_gate_runner_procs

make: *** [Makefile:1052: verify-invariant-mutation] Error 4
# make exit status: 2
```

The two failures have different immediate causes but share the same root cause. The
root cause is that `registryBoundDeadSkips` returns an empty table because
`data/debt_registry.json` no longer exists. Before the purge, both sources carried
closed `WONT_FIX` accepted-dead entries (DEBT#491 and DEBT#492) whose content
hashes matched the files.

### 7.5 The dead include compile error

The include failure can be reproduced directly without the gate driver:

```text
$ nim c --hints:off --compileOnly src/gate/runners/unified_gate_runner_procs.nim
...
src/gate/runners/unified_gate_runner_procs.nim(20, 9) Error: cannot open file: unified_gate_runner_procs_helpers
# compiler exit status: 1
```

The include target `unified_gate_runner_procs_helpers` and the sibling target
`unified_gate_runner_procs_scanners` have never existed in tracked history. The
compiler stops at the first missing target, so the second failure is not reached.

## 8. Code-cleanup decision

No code cleanup is included in this change. The pull request is documentation-only.
The decision is deliberate and is supported by four observations.

First, the pre-purge registry records an explicit owner decision dated 2026-10-07
that the `unified_gate_runner_procs` remnant purge was not to be landed and that
the file was accepted as permanent debt. An agent has no authority to reverse that
decision inside a documentation workstream.

Second, deleting the orphan would change the auto-discovered gate universe from
seventy-five gate runners to seventy-four. It would also make the tracked
string-SSOT projections in `src/gate/helper_spec.nim`,
`src/generated/helper_registry.nim`, `src/generated/build_metadata.json` and
`src/generated/type_registry_metadata.json` stale. Regenerating those surfaces and
re-baselining the gate count is outside a documentation change and risks introducing
a new failing required check.

Third, re-adding `data/debt_registry.json` would reintroduce a toolchain that was
deliberately purged under ADR-0052. That would contradict the committed decision and
the purge commit.

Fourth, deleting the two `include` lines would not make the module compile. The
entry procedure in the same file calls helpers that the missing include targets were
expected to provide, so the module would then fail with undefined identifiers. The
change would replace one compile failure with another while pretending to fix the
source.

For these reasons there is no clearly safe, deterministic and testable code change
that preserves gate semantics. The correct minimal action is to record the state,
name the gaps, and defer the decisions to their owners.

## 9. Required follow-ups

Each item below is outside the scope of this documentation change and is recorded
so that the gap is not silently lost.

1. Decide the fate of the two accepted-dead gate sources. The options are an owner
   approved purge, a replacement accepted-dead authority that does not reintroduce
   the purged registry, or an explicit disposition that keeps the known failures.
   This is the blocking item for a green local G1.
2. Decide whether full G2 should be promoted to CI, or whether the product contract
   should record G2 as a local-only developer check. Promotion must not add a
   failing required check without first making the target deterministic in CI.
3. Decide how the local G7 consumer obtains the gate history required by
   `ax status --json`. The producer already avoids the dependency, so the options
   are to generate history in the local path or to decouple status from the
   consumer.
4. Decide whether G6/G4 should remain local-only. The current state is explicitly
   documented but not enforced by CI.

## 10. Verification performed for this document

The documentation gates were run from the W2 worktree after staging the new file.
The results are recorded here so that the claim is auditable.

```text
$ make check-docs-text
docs-text-preflight: OK (0 warning(s))

$ make doc-path-validator
[DOC-PATH-VALIDATOR] all documentation paths are valid (exit 0)

$ git diff --check
# no output, exit 0
```

The evidence commands in section 7 were also run in the same worktree. The G1
target was observed to fail as recorded; it was not modified and was not forced to
pass. The dead include compile was observed to fail as recorded.