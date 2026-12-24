# Verify-Contract Coverage Matrix and Dead-Reference Diagnosis

Status: current-state observation at the Stage 2 purge (origin/main afb98349,
2026-12-08), the v118 re-freeze, the 2026-12-14 G2 CI promotion (origin/main
3086c2ea), and the 2026-12-15 aggregate promotion that runs the whole
`make verify-contract` once on the producer.
Revision: the first revision observed origin/main fac14eb1 (2026-12-07), before the
owner-approved dead-gate purge. This revision records the post-purge state, the
2026-12-14 change that moved G2 from local-only to CI-executed, and the
2026-12-15 change that runs `make verify-contract` itself on the producer.
Scope: the Productization Contract Preservation entrypoint `make verify-contract`,
its subtargets G1, G2, G4, G6 and G7, and the CI workflows that do and do not execute
them.

This document records what is executed, where it is executed, who holds authority,
and which gaps remain. It does not claim CI coverage that does not exist. Where a
target is local-only, that fact is stated explicitly and marked as a gap.

## 1. Executive summary

The repository has two distinct verification surfaces that are easy to conflate.

The first surface is the canonical entrypoint `make verify-contract`. It runs the
serial artifact prebuild, fans out to G2, G1, G6/G4 and the G7 producer in
parallel, then runs the G7 consumer. Since 2026-12-15 the
`axiom-operational-slice` producer job runs this target once, so its result now
has merge-admission authority as part of the required check.

The second surface is the CI steps that the `axiom-operational-slice` workflow
actually runs. The `axiom-operational-slice` job runs `make verify-contract`
(G1, G2, G6/G4, G7 as one ordered gate). The
`static-gates` job runs `make local-verify-static-ci`, which expands to the
explicit `GATES_FAST` union `GATES_STATIC` list. These are the only
verify-contract-family commands that are executed by tracked CI.

G1 (`make verify-invariant-mutation`), G6/G4 (`make verify-scenario-oracles`) and
G2 (`make verify-contract-unit`) are executed by the producer job through
`make verify-contract` as of 2026-12-15. G2 was local-only until 2026-12-14, when
it first reached CI; the aggregate now runs all four buckets once.

**Erratum (2026-12-15): G2 moved to the `readiness-tests` job, then back into
the aggregate.** The target was moved to the parallel sibling job
`readiness-tests` (`needs: []`, starts at t=0) so it would not sit on the
producer pole. It was then folded back into the producer's `make verify-contract`
aggregate on the same day: the aggregate runs G1, G2, G6/G4 and G7 as one
fail-closed gate, so G2 runs exactly once per CI run as part of that target
instead of as a separate lane step. Nothing about G2's enforcement weakened: the
required `readiness-verdict` context still observes it by positive equality
through the producer's result, and no path filter was added. The three other
independent checks that moved to `readiness-tests` stay there (VS-0
`tests/ci/test_vs0_admission_aggregate_fail_closed.nim`, the L4
observation-reuse reader `tests/ci/test_landing_observe_acceptance.nim`, and the
VKD recovery unit leg `tests/cli/test_vkd_recover.nim`). Measured on
`merge_group` run 49490294420 those four steps were 5 s + 3 s + 33 s + 31 s =
72 s of producer serial time. The line numbers and the job block in section 3
below are the pre-move snapshot and are intentionally left as recorded.

The local G1 target failed for a specific and diagnosable reason in the first
revision. The `tools/build_all_gates.nim` driver used to consult
`data/debt_registry.json` to skip gate sources that the owner had accepted as
permanently dead. Commit 57ecfa81 purged the debt-registry toolchain, so the skip
list became empty by design. Two previously skipped sources were consequently
compiled and judged: the orphan `unified_gate_runner_procs` module and the dead
`documentation_first_gate_selftest` module. Both failed.

The human architect approved a governed purge of the two sources. Policy v116
registered both paths as temporary CONTROLLED exceptions; policy v117 added the
`src/gate/helper_spec.nim` entry removal as a separate prerequisite; Stage 2 then
deleted both modules, removed their `helper_spec` entries, and updated the tracked
projections. G1 now builds and passes the full universe: 81 total, 81 passed,
0 failed. Section 7.4 records both the historical failure and the post-purge run.

## 2. Authority model

GitHub is the merge-admission authority. A green local run of any target in this
document does not substitute for a required check, and a red local run of a
local-only target does not block a merge by itself.

The per-surface authority is therefore:

- For CI-executed steps, the authority is the GitHub ruleset and merge queue that
  observe the workflow result for the `pull_request`, `merge_group` and `push`
  events. Since 2026-12-15 this includes `make verify-contract` (G1, G2, G6/G4,
  G7), which the producer job runs once.
- For a direct local invocation of `make verify-contract` or any of its
  subtargets outside CI, the authority is the developer running the command. The
  result is local evidence, not a merge-admission verdict.
- For gate sources discovered by `tools/build_all_gates.nim`, the authority is the
  G1 build. The producer job runs the G1 bucket inside its own aggregate. A local
  invocation runs that same build for developer evidence.

The workflow header states the intended split. Inside `make verify-contract` the
G7-full stage is the certificate producer and the G7-consume stage byte-compares
the sealed evidence. The static-gate step enforces the declared static set at
merge admission. Neither step is a substitute for the other.

## 3. CI entrypoints that actually exist

The tracked workflow is `.github/workflows/axiom-operational-slice.yml`. It runs on
`pull_request`, `merge_group`, `push` and `workflow_dispatch`. The relevant jobs and
steps are:

```text
job axiom-operational-slice
  step "Contract Preservation — make verify-contract (G1·G2·G6G4·G7 as one gate)"
    run: make verify-contract
  step "Emit the run manifest and assert provenance"
    certifies the sealed manifest is byte-identical (cmp) instead of rewriting it

job static-gates
  step "Enforce the declared static gate set (GATES_FAST + GATES_STATIC)"
    run: make local-verify-static-ci
```

The following grep over every tracked workflow shows which verify-contract family
commands are invoked. Comment lines are included in the result because they
document the same split.

```text
$ grep -rn "verify-contract" .github/workflows/
.github/workflows/axiom-operational-slice.yml:4:# Lean kernel inside `make verify-contract` — the certificate the
.github/workflows/axiom-operational-slice.yml:10:# Producers: `tools/ci/run_manifest.jq` + Makefile `verify-contract`.
.github/workflows/axiom-operational-slice.yml:161:      - name: Contract Preservation — make verify-contract (G1·G2·G6G4·G7 as one gate)
.github/workflows/axiom-operational-slice.yml:175:        run: make verify-contract
.github/workflows/axiom-operational-slice.yml:279:          jq -e '.schemaVersion == "axiom.verify-contract-failure-observation.v1" and
```

The `axiom-operational-slice` job replaced the two separate steps (G2 on the
`readiness-tests` lane, G7-full on the producer) with one `make verify-contract`
execution on the producer as of 2026-12-15. The aggregate's G7-full stage remains
the single canonical prove, so the prove still runs exactly once per CI run. The
producer's manifest step certifies the sealed `logs/run-manifest.json` byte-for-byte
rather than rewriting it; rewriting would break the G7 completion receipt.

## 4. Reference chain

### 4.1 The `make verify-contract` fan-out

`make verify-contract` first runs the serial artifact prebuild, then launches
four sub-makes in the background (G1, G2, G6/G4 and the G7 producer) and collects
their status files, then runs the G7 consumer serially. The fan-out membership is
defined once in `CONTRACT_FANOUT_TARGETS` in the Makefile.

```text
make verify-contract
  -> verify-contract-artifacts
       serial prebuild of bin/feature_manifest_generator and bin/sync_certs
       serial seed of bin/ax unless bin/ax is the CAS stable-entry symlink
       or an existing bin/ax passes --check-provenance
  -> g2   -> make verify-contract-unit
  -> g1   -> make verify-invariant-mutation
  -> g6g4 -> make verify-scenario-oracles
  -> g7   -> make verify-contract-release-e2e-full  (G7 producer: the single prove)
  -> make verify-contract-release-e2e-consume       (G7 consumer: byte-compare only)
```

The fan-out has no skip switch: a run that omits a bucket is not a
`make verify-contract` run. The serial baseline target
`verify-contract-serial` invokes the standalone G7 target, which builds the
release binary and Lean extractor, runs G7-full once, then consumes the result.
G7-full starts after the last `bin/ax` writer (the serial artifact prebuild) and
runs concurrently with the other lanes under the same frozen-helper environment;
its evidence writes are confined to `logs/`, its own nimcaches and
`build/tmp/r5_failure`. G7-consume runs only after G7-full succeeds, in the same
checkout. Missing evidence is an error; consume never rebuilds or falls back to
another prove.

### 4.2 G1 and the auto-discovered gate universe

G1 is not a small hand-written test list. It is invoked through the purity-check
wrapper, which runs the build-all-gates driver inside an isolated worktree.

```text
make verify-invariant-mutation
  -> bin/purity_check --warm-nimcache --exec-cmd 'bash tools/invariant_mutation_harness.sh'
  -> isolated worktree
  -> bin/build_all_gates --release
  -> discoverGates() scans every .nim file directly under src/gate/runners
  -> 73 discovered runners + 8 Makefile-declared tools/ci gates = 81 gates
```

`tools/build_all_gates.nim` has a function named `registryBoundDeadSkips`. Before
the purge, it read `data/debt_registry.json` and returned a skip record for each
gate source whose bytes matched a closed `WONT_FIX` entry in the
`Theater/Dead Gate` category. The function is fail-closed. If the registry file is
missing, it returns no skips, so every discovered gate is compiled and judged.

Commit 57ecfa81, titled "refactor(debt): purge debt registry toolchain", removed
`data/debt_registry.json`. The G1 universe therefore no longer receives the
accepted-dead skips that the owner had recorded. This is the precise mechanism by
which G1 depended on the removed debt registry. After the Stage 2 purge no
discovered source needs an accepted-dead skip, so the empty table is inert and G1
passes.

### 4.3 The two purged dead gate sources (historical)

The first revision recorded two gate sources that failed the G1 build. Both were
deleted by the owner-approved Stage 2 purge, and this subsection keeps the record of
why they existed and how the purge was authorized.

The orphan `src/gate/runners/unified_gate_runner_procs.nim` described itself as a
composition root. Its first twenty-one lines were imports and two textual includes,
and neither include target ever existed in tracked history. `git log --all` over
the two include target names returned nothing, and no explicit import of the module
existed anywhere in tracked `src`, `tests`, `tools`, `ci`, `.github` or the
Makefile. The only name references were string-SSOT list items in
`src/gate/helper_spec.nim` and its generated projections. The module was
nevertheless discovered as a gate by the directory scan in
`tools/build_all_gates.nim`, which is why the G1 build attempted to compile it.

The pre-purge registry contained closed `Theater/Dead Gate` entries for this source
(DEBT#491) and for `documentation_first_gate_selftest` (DEBT#492), both with a
`WONT_FIX` resolution and an owner decision dated 2026-10-07 that the remnant purge
was not to be landed. The human architect reversed that disposition on 2026-12-08
and approved the governed purge. Policy v116 registered the two paths as temporary
exact CONTROLLED exceptions, policy v117 added the `helper_spec` entry removal
prerequisite, and Stage 2 removed the sources and their registrations. The
v118 amendment then removed the temporary registrations so the absent paths are
FROZEN again.

## 5. Coverage matrix

The matrix is the primary deliverable of this document. Each row records the local
entrypoint, the CI workflow or job when one exists, the authority, the current
coverage, the known local-only gap, and the required follow-up.

| Target or gate | Local entrypoint | CI workflow and job | Authority | Current coverage | Known local-only gap | Required follow-up |
|---|---|---|---|---|---|---|
| `make verify-contract` | `make verify-contract` | `.github/workflows/axiom-operational-slice.yml`, job `axiom-operational-slice` (executed since 2026-12-15) | GitHub ruleset and merge queue | Runs the serial prebuild, the parallel G1/G2/G6G4/G7-full fan-out, then G7-consume, as one fail-closed gate | None for the aggregate itself | None; the aggregate is now the CI contract surface |
| G2 `make verify-contract-unit` | `make verify-contract-unit` | Producer `axiom-operational-slice` through `make verify-contract` (since 2026-12-15; standalone-visible since 2026-12-14) | GitHub ruleset and merge queue | Runs the ten tests in `CONTRACT_UNIT_TESTS` | None | None |
| G1 `make verify-invariant-mutation` | `make verify-invariant-mutation` | Producer `axiom-operational-slice` through `make verify-contract` (since 2026-12-15) | GitHub ruleset and merge queue | Runs the mutation harness and the isolated `build_all_gates` universe; the post-purge run reports 81/0 | None | Keep the universe green |
| G6/G4 `make verify-scenario-oracles` | `make verify-scenario-oracles` | Producer `axiom-operational-slice` through `make verify-contract` (since 2026-12-15) | GitHub ruleset and merge queue | Runs the scenario oracles and the exact-diagnostic negative compile-reject checker | None | None |
| G7-full `make verify-contract-release-e2e-full` | `make verify-contract-release-e2e-full` | `.github/workflows/axiom-operational-slice.yml`, job `axiom-operational-slice` (via `make verify-contract`) | GitHub ruleset and merge queue | CI-covered on pull request, merge group and push; seals the run evidence | None for the producer itself | None |
| G7 local `make verify-contract-release-e2e` | `make verify-contract-release-e2e` | None | Local developer only | Release build, G7-full, then same-executable consume | Requires the pinned tools and clean tracked checkout | Preserve the same sequence in the aggregate |
| G7 consumer `make verify-contract-release-e2e-consume` | `make verify-contract-release-e2e-consume` | Producer `axiom-operational-slice` through `make verify-contract` (since 2026-12-15) | GitHub ruleset and merge queue | Byte-compares the sealed manifest against a re-derived projection; never re-proves | None | None |
| `make local-verify-static-ci` | `make local-verify-static-ci` | `.github/workflows/axiom-operational-slice.yml`, job `static-gates` | GitHub ruleset and merge queue | CI-covered over `GATES_FAST` union `GATES_STATIC` | Does not include G1, G6/G4 by design; G2 is covered by the producer aggregate | None for its declared scope |
| `unified_gate_runner_procs` gate | `bin/build_all_gates --release` through G1 | None | G1 build (CI through the aggregate; local otherwise) | Removed by the Stage 2 purge; the gate no longer exists | None | None; v118 re-froze the absent paths |

Two clarifications are material and are stated here to prevent overclaiming.

First, before 2026-12-14 the CI step in the `axiom-operational-slice` job that
executed `tests/unit/test_make_probe_integration.nim` was a subset check. That
file is a member of `CONTRACT_UNIT_TESTS`, and the step ran only that file. Since
2026-12-14 the step runs `make verify-contract-unit`, which executes every member.

Second, `local-verify-static-ci` is a static-gate enforcer. Its gate list is the
Makefile definition of `GATES_FAST` and `GATES_STATIC`. It is not the
`build_all_gates` universe, and it therefore does not exercise that full universe.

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

The exact pre-purge error is recorded in section 7.5.

## 7. Known local-only failure modes with evidence

The commands in this section were run in the W2 worktree at fac14eb1. No attempt
was made to force a green local `make verify-contract`.

### 7.1 `make verify-contract` is a CI entrypoint as of 2026-12-15

The grep in section 3 shows `run: make verify-contract` on the producer job as of
2026-12-15 (it replaced the separate G2 lane step and the standalone G7-full
step). The aggregate runs G1, G2, G6/G4, G7-full and G7-consume as one ordered,
fail-closed gate, so the canonical wrapper now has merge-admission authority.

### 7.2 G1, G2 and G6/G4 run inside the producer aggregate

Before 2026-12-15 no tracked workflow invoked `make verify-invariant-mutation` or
`make verify-scenario-oracles`, and G2 ran as a standalone lane step. Since
2026-12-15 the producer runs `make verify-contract`, which executes all four
buckets once. A direct local invocation remains developer evidence, not a
merge-admission verdict.

### 7.3 Historical G7 status dependency and the producer handoff

Before the G7 handoff repair, the consumer called `bin/ax status --json`. That
command reads the repository-local gate history file. When the file is absent,
it emits a parseable absence document and exits nonzero. The observed result in
a fresh worktree was:

```text
$ bin/ax status --json
{"status":"no-history","run":null}
$ echo $?
1

stderr:
No gate history found. Run a pipeline first.
  (Expected file: .axiom/gate_history.jsonl)
```

The G7 producer and consumer now rely on proof evidence. Status remains an
observability command with its own coverage in `tests/cli/test_axiom_status.nim`.
A gate journal can contain a failed run and still render successfully, so its
existence is not evidence that the release proof passed.

G7-full runs a fresh scoped proof and replays its certificate. It retains the
proof-boundary and Rust prerequisites, the full-scope R5 failure observation,
and the panic exit probe. It writes the existing report, state, certificate
path, kernel output and R5 observation. After all checks it writes the existing
`logs/run-manifest.json` and `logs/run-manifest.sha256` through the canonical
projection, then publishes `logs/verify_contract_e2e_complete.sha256` last.
The completion receipt binds the raw artifact bytes, binary and certificate
digests captured at execution, and scope lock. Consume checks the receipt and
compares the reported subject to the current Git commit and tree. It neither
rebuilds the binary nor mutates the producer's evidence. Regenerating a binary
from the same sources does not establish that it has the same bytes.

In a clean, provisioned checkout with no gate journal, run the standalone
release E2E, then the handoff fixture over its real evidence. The fixture
restores each mutated artifact and reruns the positive control at the end.

```bash
make verify-contract-release-e2e
make test-g7-evidence
```

The commands are ordered according to the GNU Make manual on
[prerequisites](https://www.gnu.org/software/make/manual/html_node/Prerequisite-Types.html).
Independent prerequisites may run in parallel; the producer and consumer
must not be unordered sibling prerequisites.

### 7.4 G1 on the accepted-dead gates, before and after the purge

Before the purge, the exact command and the tail of the observed output were:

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

After the Stage 2 purge the same driver reports:

```text
$ bin/build_all_gates --release
  Discovered: 73 gate(s) in src/gate/runners + 8 Makefile-declared tools/ci gate(s)
  Mode:       release
  Skips:      0 accepted-dead (registry-bound)

Total:   81
Passed:  81
Skipped: 0  (accepted dead - see [SKIPPED] above; not judged)
Failed:  0
```

### 7.5 The dead include compile error (historical)

Before the purge the include failure could be reproduced directly without the gate
driver:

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

The first revision deferred code cleanup and named four reasons. The human
architect reviewed those reasons and approved the governed purge on 2026-12-08.
The purge is landed in its own workstream, not in the documentation change.

First, the 2026-10-07 decision was an owner disposition, and only the owner could
reverse it. The approval is recorded in the v116/v117 policy registrations and in
the Stage 2 pull request body.

Second, deleting the sources changes the judged gate universe from 83 to 81. The
tracked projections were updated in the same change: `src/gate/helper_spec.nim`,
`src/generated/helper_registry.nim`, `src/generated/build_metadata.json`,
`src/generated/type_registry_metadata.json`, `data/nimtry_baseline.json`,
`data/quality_gate_baseline.json`, `data/code_health_baseline.json` and
`data/spec_presence_baseline.json`.

Third, the purged `data/debt_registry.json` was not reintroduced. The purge removes
the need for any accepted-dead skip instead of restoring a second disposition
authority.

Fourth, the orphan module could not be repaired by deleting the two `include` lines
alone because its entry procedure called helpers that the missing include targets
were expected to provide. Deletion of the whole source is the atomic change; the
`documentation_first_gate_selftest` source was independently uncompilable and is
deleted with it.

Policy lifecycle: v116 registered the two paths as temporary CONTROLLED exact
exceptions. v117 added `src/gate/helper_spec.nim` to the same registration so the
entry removal was MODIFY-legal. Stage 2 performed the deletion and projection
updates under v117. The v118 amendment then removed the three registrations and
the `dead-gate-remnant-purge` group, restoring FROZEN protection for the absent
paths (MODIFY/DELETE and future ADD are `SURFACE_FORBIDDEN`).

## 9. Required follow-ups

Each item below is outside the scope of this change and is recorded so that the gap
is not silently lost.

1. The producer runs `make verify-contract` once (G1, G2, G6/G4, G7) as of
   2026-12-15, so no new required check was added and the wrapper is no longer
   local-only. The remaining split to decide is whether G7-consume should also
   run on a lane after upload, or stay only on the producer where the sealed
   evidence is produced.
2. The G7 producer and consumer are now ordered inside the aggregate: G7-full
   runs as a fan-out lane, seals the evidence, then G7-consume re-derives and
   byte-compares with the executable frozen between them. The proof still runs
   exactly once per CI run (PRUNE #1).
3. G6/G4 are no longer local-only: the aggregate runs them on the producer.
4. The frozen P1-P6 launch verdict (`docs/spec/productization_contract_freeze_v1.md`
   section 2.1) is measured, but not enforced, by code. The
   `make verify-contract` aggregate carries no P1-P6 predicate: those predicates
   are a pre-release verdict, not a per-PR gate. `tools/ci/evidence_manifest.nim`
   projects a manifest over one completed G7-full run and reports each predicate
   as PASS, FAIL, or UNMEASURED with a basis. The launch verdict is GO only when
   all six are PASS. `P4` (ReproductionPass) needs a second canonical execution
   and PRUNE #1 (section 16 of `execution_accounting_contract.md`) forbids a
   second prove inside a CI run, so P4 is produced by a separate release-path
   step (`make evidence-reproduction`) and is UNMEASURED in any run that did not
   take that step. No tracked workflow invokes the manifest yet; a release
   consumer that consumes it fail-closed is the remaining step. This document
   records the measured enforcement state, not an intended one.

## 10. Verification performed for this document

The Stage 2 purge was verified in the `policy/dead-gate-purge-stage2-2026-12-08`
worktree on top of origin/main 0a67bdb5. The results are recorded here so that the
claim is auditable.

```text
$ make build
...
Build successful

$ bin/build_all_gates --release
  Discovered: 73 gate(s) in src/gate/runners + 8 Makefile-declared tools/ci gate(s)
  Mode:       release
  Skips:      0 accepted-dead (registry-bound)

Total:   81
Passed:  81
Skipped: 0  (accepted dead - see [SKIPPED] above; not judged)
Failed:  0

$ ./bin/nimtry src/
$ ./bin/quality_gate_runner --full-tree
```

The nimtry scan anchored 4133 violations with no new violations, and the full-tree
quality gate reported 638 violations at or below the frozen baseline.

The v118 re-freeze (`policyVersion` 117 -> 118) removed the three temporary
registrations and the `dead-gate-remnant-purge` group. Its self-amendment observation
and approval are recorded in the PR that carries this revision; the three paths now
resolve under the FROZEN `src/gate/**` glob.

The documentation gates are run after staging the file:

```text
$ make check-docs-text
docs-text-preflight: OK (0 warning(s))

$ make doc-path-validator
[DOC-PATH-VALIDATOR] all documentation paths are valid (exit 0)

$ git diff --check
# no output, exit 0
```

The pre-purge G1 and compiler failures in section 7 are retained as the historical
observation at fac14eb1; they are no longer reproducible from this tree because the
two sources are deleted.
