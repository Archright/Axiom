# Rotation allowlist preregistration for Amendment A24 (#696 calc timeout kernel constants)

- Date: 2026-12-12
- Base: `cfa231d0fca47619de6f4e51a6b1bf1488441494`
- Workstream: `workstream/696-calc-const-resolution`
- Decision: ADR-0025 Amendment A24
- Authority: approved workstream sequence (#1209 → #682 → #696 → #697) in the 2026-12-12 session, with the owner's explicit point-in-time approval of this A24 rotation.

## Rotation subject

`calcDynamicTimeoutCore` overflow goals referenced the cap let-bindings
(`depthCap`, `impactedCap`, `complexityCap`) that the IR lowering could not
resolve, so the Z3 query carried an unbound constant (`unknown constant
depthCap`) and the unit stayed UNSATISFIED. This rotation makes the function
provable at the IR/SMT boundary by three coordinated changes, each in an
existing trusted-closure member:

1. The trusted AST→IR lowering folds non-param/non-local kernel constants to
   literals (`IrContext.kernelConsts`, `convertIdent`, `convertFuncDef`), and
   `axiom_pragmas_macros.nim` passes the kernel-constant environment for
   `axiomImpl`/`axiomTryImpl`. The CanonNode path deliberately supplies no
   table, because an external subject may shadow those names.
2. The trusted IR→SMT lowering emits path-guarded overflow goals: every
   overflow goal is conjoined with the reaching path (`(=> path goal)`), so an
   `if` branch's goal is not asserted on the other branch.
3. `calcDynamicTimeoutCore` inlines the cap expressions so the emitted goals
   reference no unbound let-binding. The caps themselves are unchanged
   (`maxTimeoutDepthSteps = 12`, `maxTimeoutComplexityUnits = 114`, impacted
   cap 6), and the maximum raw sum (218000) fits `u64`.

The full-scope raw outcome remains the documented fail-closed one: prove and
report exit 1, projector `UNKNOWN` exit 3 neutral. `calcDynamicTimeoutCore`
keeps the honest terminal class `NOT_VERIFIABLE` (Z3 candidate only — never
promoted). This rotation adds no PASS-exit 0, VKD, cache-hit, or PR-E claim.

## Candidate delta (enumerated)

Closure members (changed; already allowed by membership):

- `src/core/orchestrator/orchestrator_topology_worker.nim` — inlined cap expressions.
- `src/core/trusted/ast_to_ir.nim` — kernel-constant folding.
- `src/core/trusted/axiom_pragmas_macros.nim` — passes the kernel-constant environment.
- `src/core/trusted/private/ir_to_smt_chunk3.nim` — path-guarded overflow goals.
- `src/core/utils/constants.nim` — kernel-constant table and timeout caps.
- `src/cli/merge_cli.nim` — this A24 allowlist amendment.

Already-allowed companions:

- `config/trusted_checker_closure.json` (rotation pin)
- `src/generated/type_registry_metadata.json` (A6)
- `.github/workflows/axiom-operational-slice.yml` (A23)
- `data/proof_ratchet_baseline.json` (A23)

A24 companions (the only outside paths):

- `docs/spec/obligation_semantics.md`
- `tests/trusted/test_ir_to_smt.nim`
- `tests/unit/kernel_const_resolution_test.nim`
- `tests/unit/orchestrator_timeout_overflow_test.nim`
- `docs/evidence/rotation_allowlist_calc_timeout_kernel_const_prereg_2026-12-12.md`

## Expected admission measurement

The merge-group `ROT_ALLOWLIST` verdict must report exactly these five outside
paths and `allowlistOk=true`. An unexpected outside path is a new measurement
requiring explicit correction before landing.

## Verification evidence

- Target proof: `bin/ax prove --target
  src/core/orchestrator/orchestrator_topology_worker.nim::calcDynamicTimeoutCore`
  → IR pipeline `Pass: 1`, Z3 `unsat`, certificate `certZ3Candidate`, node
  `orchestrationNotVerifiable`; the `unknown constant depthCap` diagnostic is
  gone. The certificate is retained but not promoted (Z3-only is never a
  promotion-eligible status).
- Unit/differential:
  - `tests/trusted/test_ir_to_smt.nim` — 12 checks passing (including the
    path-guard `if` and `case` vectors);
  - `tests/unit/kernel_const_resolution_test.nim` — `PASS: kernel constant resolution`;
  - `tests/unit/orchestrator_timeout_overflow_test.nim` — `PASS: timeout overflow caps`.
- Full-scope fresh prove (with `lake build ircheck`):
  - IR pipeline `Total: 5, Pass: 5, Fail: 0`; `verified=4/30`;
  - `normalizeMaxWorkers`, `safeSpeedupRatioCore`, `proximityScore`, and
    `clampTimeoutMs` are `VERIFIED`; `calcDynamicTimeoutCore` is
    `NOT_VERIFIABLE` (pending);
  - raw `proveExit=1`, `reportExit=1`; projector `UNKNOWN`, exit 3, neutral;
  - pinned fields: units 13, required 5, proved 4, refuted 0, unknown 9;
    coverage 30/14/16; closure 18 required / 4 completed; reasons
    `["closure-incomplete","not-required-without-scope-contract","pending","scope-coverage-incomplete","vda-not-pass"]`.
  - Without `ircheck`, `safeSpeedupRatioCore`/`proximityScore` fail
    `EA_REFERENCE_ERROR: reference extractor binary unavailable`; CI builds it.
- `bin/proof_ratchet --emit-baseline` re-emitted
  `data/proof_ratchet_baseline.json` (inventory digest
  `fa70ea3ae5f30905d224ad02bd01cb8c982f55493897047aea74c94e55c5a946`), and
  `bin/proof_ratchet --compare` reports MATCH (exit 0). The pinned fields in
  `.github/workflows/axiom-operational-slice.yml` are updated in the same
  generation (UPDATE-CONDITION #696 / DEBT#547).
- The closure pin is re-anchored from the same generation with
  `bin/reanchor_pin --ref HEAD --write`; `bin/reanchor_pin --ref HEAD`
  afterwards must report `OK no-drift`.
