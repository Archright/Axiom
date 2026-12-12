# CI Epoch Record - A24 calc timeout kernel-constant rotation (2026-12-12)

> **Nature**: retrospective AGENTS.md section 2.5 CI Epoch Cutover record for the
> workflow and trusted-closure rotation that landed in PR #1225 (ADR-0025
> Amendment A24, issue #696 / DEBT#547). The rotation made
> `calcDynamicTimeoutCore` provable at the IR/SMT boundary. The change was
> landed before this record existed; this record supplies the missing
> freeze/record/acceptance trail. It does not modify the workflow, the trust
> surface, any gate, or any baseline, and it is not a new approval: the A24 ADR
> approval is already in main.
> **Date**: 2026-12-12.
> **Work branch**: `docs/696-a24-epoch-record` (clone-first, AGENTS.md section 2.7),
> based on `origin/main` `e01408dc`.
> **Worktree**: `/home/wintr/Axiom-a24-epoch` (WSL-native; Linux Nim 2.2.10).
> **Decision binding**: AGENTS.md section 2.5, section 2.6;
> `docs/agents/ci_epoch_cutover.md`.

---

## 1. FREEZE (AGENTS.md section 2.5 step 1)

| Item | Value |
|---|---|
| epoch | A24 (ADR-0025 Amendment A24) |
| issue / debt | #696 / DEBT#547 (`calcDynamicTimeoutCore` kernel-constant rotation) |
| approval basis | ADR-0025 Amendment A24, approved 2026-12-12 (already in main; this record adds no approval) |
| preregistration | `docs/evidence/rotation_allowlist_calc_timeout_kernel_const_prereg_2026-12-12.md` |
| pull request | #1225 |
| PR head commit | `9d707ae0d6da73bb54cd3e79295c365b723c7e42` |
| PR API base commit | `d1b70266fbc4dcda0ee31c824dbae54e6949b3f1` (branch point reported by the PR API) |
| merge-group base = merge first parent | `a42754deb26d5f8520f85a2430568f869f910cdf` |
| merge second parent | `9d707ae0d6da73bb54cd3e79295c365b723c7e42` |
| merge commit = post-merge `origin/main` | `e01408dcd915dffdf6a4da9f1fcc34f3f2d6163b` |
| merge time | 2026-12-12T15:38:01Z |
| remote readback | `git ls-remote origin refs/heads/main` returned `e01408dc` |
| freeze tag | none was created for A24; the immutable commits above are the reference (this record creates no tag) |
| `ciEpochId` / `productionExecutionPin` | `N+23` / `5155055e93c2571d361fa8a5c2b3130426bc0e11` - unchanged |
| `axiom-operational-slice.yml` blob before / after | `82d5ff63ddd78e85b2b047be7450697fe3be361c` (base `a42754de`) -> `9ced7b21361a0de5e3b88be3329d7a7accccd4db` (merge `e01408dc`) |
| `admission-check.yml` blob at merge | `5155055e93c2571d361fa8a5c2b3130426bc0e11` (unchanged; equals the production pin) |
| `config/trusted_checker_closure.json` blob at merge | `8ee1e90550e15eca8823b747aef6596b38c7df4d` (value reanchor; membership unchanged) |
| closure path-set digest | `axiom.trusted-checker-closure.path-set.v1:396182421007f430246f485fc081bdc7c39c4e0f21dc046919d1a07a96d27dc7` - unchanged |
| `data/proof_ratchet_baseline.json` blob at merge | `629edf4be444475b0e0875c66d8c7122dd602b69`; inventory digest `fa70ea3ae5f30905d224ad02bd01cb8c982f55493897047aea74c94e55c5a946` |
| `data/nimtry_baseline.json` blob before / after | `eaa4d43c3a33caaf7f5bce8786dbb6fbda80a6be` -> `64693618738ad284ef6743ad1fb6dad79a56cb8e` |
| unchanged trust values at merge | `config/trusted_writer_set.json` `6225df6510d446f8a8e1f5362e618550e933d3a4`; `config/policy/trust_surface_manifest.json` `d3c2882ad310971a5330da6dd8cbddbccff51256`; `config/policy/epoch_manifest.json` `12b555b01197a675e88f980d007fa4882bcc0246` |
| rollback basis | the pre-rotation workflow blob `82d5ff63...` at base `a42754de`; a rollback restores exactly that content |

The merge commit `e01408dc` has first parent `a42754de` and second parent
`9d707ae0`. The merge tree also carries the queue base's already-landed changes,
so its closure blob (`8ee1e905`) is not identical to the PR-head closure blob
(`b0631e1a`); the closure value reflects the merged tree, and
`bin/reanchor_pin --ref HEAD` at `e01408dc` reports no drift.

---

## 2. RECORD (step 2)

### 2.1 Rotation subject

`calcDynamicTimeoutCore` overflow goals referenced the cap let-bindings
(`depthCap`, `impactedCap`, `complexityCap`) that the IR lowering could not
resolve, so the Z3 query carried an unbound constant (`unknown constant
depthCap`) and the unit stayed UNSATISFIED. The rotation makes the function
provable at the IR/SMT proof boundary through three coordinated changes inside
existing trusted-closure members.

First, the trusted AST-to-IR lowering folds non-param/non-local kernel
constants to literals (`IrContext.kernelConsts`, `convertIdent`, `convertFuncDef`),
and `axiom_pragmas_macros.nim` passes the kernel-constant environment for
`axiomImpl` and `axiomTryImpl`; the CanonNode path deliberately supplies no
table because an external subject may shadow those names. Second, the trusted
IR-to-SMT lowering emits path-guarded overflow goals, conjoining each overflow
goal with its reaching path as `(=> path goal)`, so one branch's goal is not
asserted on the other branch. Third, `calcDynamicTimeoutCore` inlines the cap
expressions so no emitted goal references an unbound let-binding; the caps
themselves are unchanged (`maxTimeoutDepthSteps = 12`,
`maxTimeoutComplexityUnits = 114`, impacted cap 6) and the maximum raw sum
(218000) fits `u64`.

The target proof yields IR pipeline `Pass: 1`, Z3 `unsat`, certificate
`certZ3Candidate`, and node `orchestrationNotVerifiable`; the `unknown constant
depthCap` diagnostic is gone. Z3-only is never a promotion-eligible status, so
the honest terminal class remains `NOT_VERIFIABLE`. The rotation adds no
PASS-exit 0, VKD, cache-hit, or PR-E claim. The full-scope raw outcome remains
the documented fail-closed one: prove and report exit 1, projector `UNKNOWN`
exit 3 neutral.

### 2.2 Landed delta (a42754de..e01408dc, 19 paths)

| Surface | Change |
|---|---|
| `.github/workflows/axiom-operational-slice.yml` | pinned the fresh full-scope observation to the measured DEBT#547 four-state outcome and its exact inventory counts after kernel-constant folding (UPDATE-CONDITION #696 / DEBT#547) |
| `src/core/trusted/ast_to_ir.nim` | kernel-constant folding in the trusted AST-to-IR lowering (CanonNode path stays name-opaque) |
| `src/core/trusted/axiom_pragmas_macros.nim` | passes the kernel-constant environment for `axiomImpl` / `axiomTryImpl` |
| `src/core/trusted/private/ir_to_smt_chunk3.nim` | path-guarded overflow goals (`(=> path goal)`) |
| `src/core/utils/constants.nim` | kernel-constant table and the unchanged timeout caps |
| `src/core/orchestrator/orchestrator_topology_worker.nim` | inlined cap expressions in `calcDynamicTimeoutCore` |
| `src/verification/batch_uap/loop_driver.nim` | deterministic sequential depth ordering to match the parallel scheduler |
| `src/cli/merge_cli.nim` | Amendment A24 `RotationAllowlistExtra` registration |
| `config/trusted_checker_closure.json` | value reanchor after A24 and after the deterministic depth order |
| `data/proof_ratchet_baseline.json` | re-emitted exact-inventory baseline from the measured state |
| `data/nimtry_baseline.json` | re-emitted deterministic-order baseline (mandatory-companion allowlist) |
| `src/generated/type_registry_metadata.json` | A6 regeneration |
| `docs/adr/0025-gateway-landing-authority.md` | Amendment A24 |
| `docs/evidence/rotation_allowlist_calc_timeout_kernel_const_prereg_2026-12-12.md` | A24 preregistration evidence |
| `docs/spec/obligation_semantics.md` | path-guarded overflow emission addendum |
| `tests/cli/test_merge_cli.nim` | A24 rotation-companion suite |
| `tests/trusted/test_ir_to_smt.nim` | path-guard `if`/`case` differential vectors |
| `tests/unit/kernel_const_resolution_test.nim` | kernel-constant resolution contract |
| `tests/unit/orchestrator_timeout_overflow_test.nim` | timeout overflow-cap contract |

### 2.3 A24 five companions (the only outside paths)

ADR-0025 Amendment A24 registers exactly these five paths in
`RotationAllowlistExtra`; the registration is an authorization expansion of
exactly five paths, evaluated only on the ROTATION path:

- `docs/evidence/rotation_allowlist_calc_timeout_kernel_const_prereg_2026-12-12.md`
- `docs/spec/obligation_semantics.md`
- `tests/trusted/test_ir_to_smt.nim`
- `tests/unit/kernel_const_resolution_test.nim`
- `tests/unit/orchestrator_timeout_overflow_test.nim`

### 2.4 Allowed-path classification

The 19-path landing delta decomposes into closure membership, already-allowed
companions, and the five A24 companions above. The seven changed closure
members are `src/cli/merge_cli.nim`,
`src/core/orchestrator/orchestrator_topology_worker.nim`,
`src/core/trusted/ast_to_ir.nim`, `src/core/trusted/axiom_pragmas_macros.nim`,
`src/core/trusted/private/ir_to_smt_chunk3.nim`,
`src/core/utils/constants.nim`, and
`src/verification/batch_uap/loop_driver.nim`. The already-allowed companion
paths are `config/trusted_checker_closure.json` (rotation pin),
`data/proof_ratchet_baseline.json` and `.github/workflows/axiom-operational-slice.yml`
(A23), `data/nimtry_baseline.json` (mandatory-companion allowlist),
`src/generated/type_registry_metadata.json` (A6),
`tests/cli/test_merge_cli.nim` (A2 companion), and
`docs/adr/0025-gateway-landing-authority.md` (`RotationAdrGlob`). The merge-group
`ROT_ALLOWLIST` measurement is authoritative only for the paths it observed; an
unregistered outside path would have been a new measurement, not an implicit
approval. This record does not re-run or widen that allowlist.

### 2.5 Authority invariant - what does not change

| Element | State |
|---|---|
| Required context count | 7 (six workflow jobs plus the App `admission-check`) - no context added or removed |
| Job id / check-run name | `axiom-operational-slice` - unchanged (no job-level `name:`) |
| Job timeout | unchanged |
| Job DAG edges | unchanged |
| Triggers | unchanged |
| Workflow path / producer | unchanged |
| `ciEpochId` / production pin | `N+23` / `5155055e93c2571d361fa8a5c2b3130426bc0e11` - unchanged |
| Trust-surface manifest | path already listed; contents changed (value rotation) |
| Closure membership / path set | unchanged; `pathSetDigest` unchanged; only member values were re-anchored |
| Rulesets / App configuration | not modified by #1225 |

### 2.6 Trust-surface lane

`.github/workflows/axiom-operational-slice.yml` is a frozen path in
`config/policy/trust_surface_manifest.json`. The observed App check-run
`150686862399` on the merge commit reported a trust-surface pass at the
merge_group venue with one workflow-path mismatch, a ledger pass for one entry
bound to the queue base and PR head, and `auto_admitted=true` with
`reasons=none`. The App and the ruleset remain the admission authority; this
record restates only the measured summary and claims no App verdict beyond it.

---

## 3. CLOSURE REANCHOR AND BASELINE PINS

`bin/reanchor_pin --ref HEAD` was re-run for this record at `HEAD = e01408dc`
and printed `OK no-drift`, exit 0. The reanchor is a value update only: the
closure membership and `pathSetDigest` are unchanged, so no membership decision
is implied. The A24 preregistration records the same result for the candidate
generation.

`data/proof_ratchet_baseline.json` carries inventory digest
`fa70ea3ae5f30905d224ad02bd01cb8c982f55493897047aea74c94e55c5a946`. The
pinned fresh-prove fields in `.github/workflows/axiom-operational-slice.yml`
are units 13, required 5, proved 4, refuted 0, unknown 9; coverage
scope/accounted/missing 30/14/16; closure required/completed 18/4; and reasons
`closure-incomplete`, `not-required-without-scope-contract`, `pending`,
`scope-coverage-incomplete`, `vda-not-pass`. The merge-group run log for
run `48991495492` records the exact-inventory match and the pinned projector
`UNKNOWN` exit 3 neutral, with prove/report exit 1 and coverage 14/30.

---

## 4. LOCAL / TARGETED VERIFICATION OF THE #696 CANDIDATE (historical)

The #696 candidate was verified before landing; these observations are carried
from the PR body and the merge-group logs, not re-executed by this docs PR.

The target proof `bin/ax prove --target
src/core/orchestrator/orchestrator_topology_worker.nim::calcDynamicTimeoutCore`
reported an IR pipeline pass, Z3 `unsat`, certificate `certZ3Candidate`, and
node `orchestrationNotVerifiable`, with the unbound-constant diagnostic gone.
The trusted IR-to-SMT differential executed 12 checks including the path-guard
`if` and `case` vectors. The kernel-constant resolution test printed
`PASS: kernel constant resolution`, and the timeout overflow test printed
`PASS: timeout overflow caps`. The A24 merge-CLI suite passed in
`tests/cli/test_merge_cli.nim`.

The full-scope fresh prove with `lake build ircheck` reported IR pipeline
5/5, `verified=4/30`, raw prove/report exit 1, projector `UNKNOWN` exit 3
neutral, and the pinned counts recorded in section 3; `normalizeMaxWorkers`,
`safeSpeedupRatioCore`, `proximityScore`, and `clampTimeoutMs` were verified,
while `calcDynamicTimeoutCore` stayed `NOT_VERIFIABLE` pending. The PR body
also states that `make local-verify-static` passed 26 gates,
`make check-arch` and `make check-type-registry-drift` were green, and
`bin/proof_ratchet --compare` returned MATCH with exit 0.

---

## 5. MERGE-QUEUE ADMISSION AND PRODUCTION ACCEPTANCE (step 9)

### 5.1 Merge-group runs observed on the landing commit

All of the following runs were observed on `e01408dc` with event
`merge_group`, attempt 1, and conclusion success; they were created at
2026-12-12T15:27:16Z.

The following merge-group workflow runs were observed on the landing commit:

- The `admission-gate` workflow finished successfully with run ID 48991495677.
- The `axiom-operational-slice` workflow finished successfully with run ID 48991495492.
- The `bsec-integrity` workflow finished successfully with run ID 48991495533.
- The `generation-acceptance` workflow finished successfully with run ID 48991495571.
- The `observer-manifest-consistency` workflow finished successfully with run ID 48991495576.
- The `probe-merge-queue` workflow finished successfully with run ID 48991495570.
- The `publication-integrity` workflow finished successfully with run ID 48991495507.
- The `trusted-writer-set` workflow finished successfully with run ID 48991495513.

### 5.2 Required contexts and App admission

The required set in `config/policy/merge_admission.json` is seven contexts: six
workflow jobs plus the App `admission-check`. On the landing commit the six
workflow-context check-runs were success: `bsec-integrity` (`150686867707`),
`generation-acceptance` (`150686868173`), `axiom-operational-slice`
(`150686867834`), `publication-integrity` (`150688154951`), `readiness-verdict`
(`150688393232`), and `verify-trusted-writer-set` (`150686867911`). The App
`admission-check` check-run `150686862399` was success with
`auto_admitted=true`. This yields seven of seven required contexts success on
the landing commit. These are observed check-run identifiers, not fabricated
run identifiers.

### 5.3 Post-merge acceptance on `origin/main`

The post-merge `main` push at `e01408dc` (2026-12-12T15:38:03Z) ran
`axiom-operational-slice` (run `48992591856`, success; job `150690334924`),
`fresh-prove-observation` (run `48992591868`, success), and
`trusted-writer-set` (run `48992591809`, success). The post-merge
`axiom-operational-slice` log records the same pinned assertion:
`FRESH PROVE ASSERTION: OK - proof_ratchet MATCH; projector UNKNOWN (exit 3,
neutral); prove/report exit 1; coverage 14/30; closure 4/18`. The remote
`origin/main` readback is `e01408dc`, so the record binds the landed generation
to the queue base, the PR head, and the merge commit.

---

## 6. DOCUMENTATION CHECKS FOR THIS RECORD

This record is docs-only; the change carries no code, workflow, contract, or
baseline delta. The documentation checks were run on this branch and exited 0:
`make check-docs-text` printed `docs-text-preflight: OK (0 warning(s))`,
`python3 tools/ci/docs_text_preflight.py --base origin/main --strict` exited 0,
and `make doc-path-validator` exited 0. `TZ=UTC make local-verify-static` also
exited 0 with 26 gates green. A fresh worktree has no untracked `bin/ax`, so the
documented bootstrap `make build && make gate-binaries`
(`docs/spec/prepush_hook_quirks.md` Q4) was run before the static suite; the
tracked build stamp `src/generated/build_metadata.json` was reverted and is not
part of this change. These observed outcomes are repeated in the pull request
body. The A23 precedent
(`docs/evidence/ci_epoch_record_ckifstmt_wire_2026-12-12.md`) established the
English-prose form that the NLID dimension accepts, so the verification
observations above are written as prose sentences rather than status tables.

---

## 7. RESIDUAL FACTS

- This is a retrospective record. It does not assert that PR #1225 followed the
  freeze-before-landing order at the time; it records the missing freeze,
  decision, and post-merge acceptance trail now.
- A24 does not close #696: the fresh full-scope verdict is still `UNKNOWN`
  (exit 3), and certificate re-prove remains separate evidence work.
- A24 does not close #1208: the stale `safeSpeedupRatioCore` certificate remains
  a separate re-prove or waiver task.
- This rotation makes no baseline movement, VKD claim, PASS-exit 0 claim, PR-E
  claim, or cache-hit claim.
- This record does not change ADR-0025, its A24 approval, any gate, any
  contract, the trust surface, or any data baseline.

---

## 8. SOURCES AND LINKS

- PR #1225: https://github.com/Archright/Axiom/pull/1225
- Merge commit: `e01408dcd915dffdf6a4da9f1fcc34f3f2d6163b`
- ADR-0025 Amendment A24: `docs/adr/0025-gateway-landing-authority.md`
- A24 preregistration: `docs/evidence/rotation_allowlist_calc_timeout_kernel_const_prereg_2026-12-12.md`
- A23 precedent: `docs/evidence/ci_epoch_record_ckifstmt_wire_2026-12-12.md`
- Merge-admission policy: `config/policy/merge_admission.json`
- Workflow: `.github/workflows/axiom-operational-slice.yml`
- Proof baseline: `data/proof_ratchet_baseline.json`
- Trusted checker closure: `config/trusted_checker_closure.json`
- App check-run: https://github.com/Archright/Axiom/runs/150686862399
