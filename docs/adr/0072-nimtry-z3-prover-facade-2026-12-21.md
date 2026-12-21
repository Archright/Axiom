# ADR-0072: nimtry Z3 concrete-backend repayment through approved prover facades (2026-12-21)

## Status

Accepted. This record documents a nimtry debt-repayment batch after ADR-0062,
ADR-0064, ADR-0069, and ADR-0070. The batch removes no rule from the registry,
changes no numeric policy threshold, and adds no closure member. It does not
change `forbidden_call_patterns` or any other policy-lock entry. Every direct
`z3ExecPersistent` call outside the policy-approved caller list is removed by
routing through an approved facade or by injecting a prover callback into core
code as required by RL-14.10.

## Basis and approval

On 2026-12-21 the owner reviewed the measured remaining `solid-forbidden-calls`
population and approved full source repayment for the Z3 concrete-backend
calls: non-core callers route through an approved facade, and core modules
receive an injected closure instead of calling the concrete backend directly.
The approval covers only the changes enumerated in this ADR.

## Measured population and changes

The batch was measured on the main tree after the feature-cardinality metadata
change (311 anchors / 303 identities) and resolves all 14
`solid-forbidden-calls` anchors (11 identities) in two independently landable
parts. The anchored ledger drops to 297 anchors / 292 identities; the three
merging clearances are the non-closure core and consumer files.

1. Closure-member repayers (rotation part, 11 anchors resolved, 311 to 300):
   - `src/verification/solver/provers.nim`, already an allowed caller and a
     closure member, adds `z3ExecViaPool`, a full-signature facade over the
     persistent Z3 pool that forwards worker count, proof mode, query type,
     CEGAR iteration count, and both digest output parameters unchanged.
   - The closure-member verification callers switch their imports from
     `verification/solver/z3_pool` to `verification/solver/provers` and call
     `z3ExecViaPool` with identical arguments:
     `src/verification/ax_implication.nim`,
     `src/verification/ax_tautology.nim`,
     `src/verification/batch_uap/ir_pipeline_runner.nim`,
     `src/verification/batch_uap/refactor_executor.nim`,
     `src/verification/cegar_engine.nim`,
     `src/verification/solver/unsat_core_slicer.nim`, and
     `src/verification/spacer_chc_router.nim`.
   - `src/core/proof/proof_vacuity_gate.nim` removes its
     `verification/solver/z3_pool` import and its direct
     `z3ExecPersistent` call. `verifyNonTrivialityWithFallback` now accepts an
     optional `VacuityZ3QueryFn` closure; when no callback is injected it fails
     closed with a non-verified fallback result.
   - `src/personas/judge.nim` imports the approved prover module and builds the
     closure from `z3ExecViaPool` so the production call path still executes
     the persistent pool unchanged.
   - `config/trusted_checker_closure.json` re-anchors only values (mode, type,
     sha) for the modified closure members; closure membership is unchanged.
   - The baseline files and generated type-registry metadata are updated to
     the measured 300-anchor ledger.

2. Non-closure repayers (normal part, 3 anchors resolved, 300 to 297):
   - `src/verification/solver/provider_impl.nim` exports a full-signature
     facade that delegates to the approved `z3ExecViaPool` path.
   - `src/verification/orchestrator/healing_orchestrator.nim` and
     `src/verification/solver/replay_runner.nim` call that facade instead of
     `z3ExecPersistent`.
   - `src/core/gate/gate_to_smt.nim` removes its direct `z3ExecPersistent`
     call and its `verification/solver/z3_pool` import; `runZ3WithQuery` and
     `verifyNonVacuity` now require an injected query closure.
   - `src/cli/shared/nonvacuity_solver.nim` provides the presentation-layer
     adapter from the core closure contract to the approved prover facade, and
     `tools/z3_nonvacuity_checker.nim` passes that closure to
     `verifyNonVacuity`.

Because closure members may not import non-closure modules without a human
closure-membership decision, the rotation part keeps all closure-member edges
inside existing closure members (`provers.nim` is already a closure member and
an allowed caller). The two parts touch disjoint paths so the rotation
allowlist is satisfied by construction.

## Consequences

- No non-approved module calls `z3ExecPersistent` directly.
- `z3ExecViaPool` preserves the exact parameter and digest-output surface of
  the concrete backend; callers keep their timeout, worker, proof, query-type,
  and telemetry semantics.
- Core vacuity checks without an injected closure report a fail-closed
  fallback instead of silently returning an unverified verdict.
- The existing explicit `core_to_verification_pairs` entries for the two core
  files become unused once both parts land; retiring them is follow-up policy
  cleanup that shrinking-only amendment rules permit.

## Verification

Validation commands and results are recorded in the pull request bodies and
must use the actual local and CI outputs for the merged tree:

- `make nimtry-baseline-check` accepts the regenerated baseline.
- `./bin/nimtry src/` passes with the anchored ledger.
- `./bin/nimtry --diff-baseline src/` reports New, Worsened, Improved, and
  Resolved as zero and Stable at the unique identity count.
- `make check-quality-gate`, `make quality-ratchet`, `make sloc-verify`, and
  `make check-push-admissibility-integrity` pass.
- `make check-nim-theater` and `make check-arch` pass.
- `src/generated/type_registry_metadata.json` is regenerated by the pinned
  hermetic build and matches the source.
- The full required CI lane and merge queue must remain green before landing.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- Nim procedural types and closure documentation:
  https://nim-lang.org/docs/manual.html#types-procedural-type
- GitHub required status checks:
  https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches
- GitHub merge queue:
  https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-21. Basis: the owner's review of the measured remaining Z3
concrete-backend findings and selection of the approved-facade route with
RL-14.10 callback injection for core modules. This approval covers only the
changes enumerated in this ADR.
