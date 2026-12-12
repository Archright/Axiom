# CI Epoch Record - ckIfStmt tail wire support (2026-12-12)

> **Nature**: retrospective AGENTS.md section 2.5 CI Epoch Cutover record for
> the workflow change that landed in PR #1214 (`ckIfStmt` tail-position wire
> support, ADR-0025 Amendment A23). The change was landed before this record
> existed; this record supplies the missing freeze/record/acceptance trail. It
> does not modify the workflow or any live execution boundary.
> **Date**: 2026-12-12.
> **Work branch**: `workstream/697-pre-e0-a23-record` (clone-first, AGENTS.md section 2.7).
> **Worktree**: `/home/wintr/Axiom-postmerge` (WSL-native; Linux Nim 2.2.10).
> **Decision binding**: AGENTS.md section 2.5, section 2.6;
> `docs/agents/ci_epoch_cutover.md`.

---

## 1. FREEZE (AGENTS.md section 2.5 step 1)

| Item | Value |
|---|---|
| freeze tag | `ci-frozen-2026-12-12-ckifstmt-wire-pre` - pushed to origin |
| tag object | `ca12903445428008670cdcbe34f8aead3d52a5c1` |
| peeled tag target = #1214 base | `b5437739c568afd66dbe6f795f97e41f69d7b9b3` |
| remote readback | tag `ca129034...`; peeled `b5437739...` (`git ls-remote`) |
| frozen `axiom-operational-slice.yml` blob | `a1ca8d60711eca6a018804626fec3d4ced57a11f` |
| frozen `epoch_manifest.json` blob | `12b555b01197a675e88f980d007fa4882bcc0246` |
| frozen `trusted_writer_set.json` blob | `6225df6510d446f8a8e1f5362e618550e933d3a4` |
| frozen `merge_admission.json` blob | `b4183c06f6133e6dbc1433f2976fe4bed02cf003` |
| frozen `admission-check.yml` blob = production pin | `5155055e93c2571d361fa8a5c2b3130426bc0e11` |
| frozen `trust_surface_manifest.json` blob | `d3c2882ad310971a5330da6dd8cbddbccff51256` |
| frozen `publication-integrity.yml` blob | `41b04888c53bc51f405c519eb0ff40dea9d04463` |
| frozen `generation-acceptance.yml` blob | `f407f7245ad4eb3cc95cf42a66473258c2aef2ca` |
| frozen `bsec-integrity.yml` blob | `0d9a598c54b413b83f99d156ac0e9698e571616e` |
| rollback basis | the frozen `axiom-operational-slice.yml` blob above; a rollback restores exactly this content |

The freeze target is the PR #1214 base. The landing merge commit
`60b9e236bcacb670dbe793809e7d2b623fb037dc` has first parent
`b5437739c568afd66dbe6f795f97e41f69d7b9b3` and second parent
`371986db175938aab1e9281a34238cc9df1fc698`.

---

## 2. RECORD (step 2)

### 2.1 Change summary

| Surface | Change |
|---|---|
| `.github/workflows/axiom-operational-slice.yml` | pinned the fresh full-scope prove observation to the measured DEBT#547 four-state outcome and its exact inventory counts after the wire-set extension |
| `src/verification/ast_wire.nim` | accepted the tail-position value form of `ckIfStmt` |
| `proofs/IR/ReferenceExtractor.lean` | independent Lean decoder learned the same rule (INV-4) |
| `data/proof_ratchet_baseline.json` | re-emitted the exact-inventory baseline from the measured state |
| `docs/spec/certification_continuity_contract.md` | Phase 3.75 supported-kind addendum |
| `docs/evidence/rotation_allowlist_ckifstmt_wire_prereg_2026-12-12.md` | A23 preregistration evidence |
| `tests/verification/test_extraction_agreement.nim` | wire/differential contract proof |

PR #1214 merged at `2026-12-11T23:39:34Z` as
`60b9e236bcacb670dbe793809e7d2b623fb037dc`.
The workflow blob changed from `a1ca8d60...` (base) to
`82d5ff63ddd78e85b2b047be7450697fe3be361c` (landed and current `main`).

### 2.2 Authority invariant - what does not change

| Element | State |
|---|---|
| Required context count | 7 - no context added or removed |
| Job id / check-run name | `axiom-operational-slice` - unchanged (no job-level `name:`) |
| Job timeout | unchanged |
| Job DAG edges | unchanged |
| Triggers | unchanged |
| Workflow path / producer | unchanged |
| `ciEpochId` / production pin | `N+23` / `5155055e93c2571d361fa8a5c2b3130426bc0e11` - unchanged |
| Trust-surface manifest | unchanged (the path was already listed; contents changed) |
| Rulesets / App | not modified by #1214 |

### 2.3 Trust-surface lane

`.github/workflows/axiom-operational-slice.yml` is a frozen path in
`config/policy/trust_surface_manifest.json`. The A23 registration in
`src/cli/merge_cli.nim` is the rotation allowlist for the candidate delta; it
does not replace the App admission-check. This record does not claim an App
verdict that was not measured.

---

## 3. LOCAL / TARGETED VERIFICATION (steps 6-7)

Measured on the #1214 candidate and recorded in the PR:

Each of the following checks completed on the #1214 candidate:

- The Lean IR checker build command (`lake build ircheck`) completed with exit code 0.
- The extraction-agreement test executed 41 checks with 0 skipped; the tail value-if result was `eaAgree`, and `ckIfExpr` remains `EA_UNSUPPORTED`.
- The real-source differential for `safeSpeedupRatioCore` returned `eaAgree`, with Nim/Lean digest `7b58b9bcf88de23aa6ed759e3fdad6699323ac3d9d3ac654fca22ec032e11bea`.
- The architecture check reported no violations.
- The type-registry drift test passed.
- The merge CLI test passed.
- The import check and the strict layer-enforcement gate passed.

---

## 4. PRODUCTION ACCEPTANCE (step 9)

Observed on the post-merge `main` push run, not inferred from the PR venue:

| Item | Observation |
|---|---|
| Post-merge `main` push run | `48899684327` - success, head `60b9e236...`, event `push` |
| `axiom-operational-slice` job | `150387211967` - success |
| Other jobs | `kani-c3-refutation`, `static-gates`, `readiness-payload`, `readiness-verdict` - success |
| Provenance | `AXIOM_PROVENANCE: OK` - embedded BuildSourceHash == live src tree (`vs1-tree-hash/1:-5676096562507889712`) |
| G7 | pass |
| R5 negative control | actuated (`verdict=FAIL gate=FAIL proveExit=1 reportExit=1`) |
| Fresh full-scope verdict | `UNKNOWN`, exit 3, neutral; required 4 / proved 3 / unknown 10 / refuted 0; coverage 14/30 |
| Required contexts | 7/7 success on the landing commit |

---

## 5. RESIDUAL FACTS

- This is a retrospective record. It does not assert that #1214 followed the
  freeze-before-landing order at the time; it records the missing freeze,
  decision, and post-merge acceptance trail now.
- A23 does not close #696: the fresh full-scope verdict is still `UNKNOWN`
  (exit 3), and certificate re-prove remains separate evidence work.
- A23 does not close #1208: the stale `safeSpeedupRatioCore` certificate remains
  a separate re-prove/waiver task.
- No baseline movement, VKD claim, or cache-hit claim is made by this record.
