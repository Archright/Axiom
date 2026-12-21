# ADR-0074: nimtry normal OCP dispatch-table repayment (2026-12-21)

## Status

Accepted. This record documents a normal (non-closure) nimtry debt-repayment
batch after ADR-0062, ADR-0064, ADR-0069, ADR-0070, ADR-0072, and ADR-0073.
The batch removes no rule from the registry, changes no numeric policy
threshold, adds no closure member, and does not change any policy-lock entry.
Every finding is resolved by replacing runtime case-chain dispatch with
explicit data tables or handler registries in production source.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to non-closure `solid-ocp` findings whose
files are outside the trusted-checker closure and outside FROZEN paths.

## Measured population and changes

The batch was measured on main after PR #1421 (288 anchors / 283 identities)
and resolves 31 anchors (identities 283 to 252, errors 22 to 22):

1. `solid-ocp` (31 anchors resolved, 167 to 136):

   - `src/core/proof/vk_properties.nim`: the vulnerability-kind template case
     becomes a constant template registry scanned by `vkPropertyTemplate`.
   - `src/core/trusted/provider_interface.nim`: the provider status string case
     becomes a constant status registry consumed by `toSolverStatus`.
   - `src/verification/selection/selection_builders.nim`: the two enum-to-string
     cases become enum-indexed name arrays for `SelectionStatus` and
     `UniverseMode`.
   - `src/core/types/request_result.nim`: the status projection case becomes an
     enum-indexed verdict table and the per-verdict tally becomes an indexed
     counter array.
   - `src/core/fsm/proof_typestate_convert.nim`: the state membership and
     transition cases become canonical state arrays and a transition rule
     registry scanned by `isValidTransition`.
   - `src/core/schema/schema_utils_types.nim`: the two enum-to-string cases
     become enum-indexed name arrays for violation severity and field kind.
   - `src/core/audit/sad_gate.nim`: the audit-result and mode case chain becomes
     an audit-result-indexed handler registry with explicit finding reporters.
   - `src/core/testing/generators.nim`: the guided mutation case becomes a
     handler registry mapping mutation ordinals to mutation procs.
   - `src/core/ir/ir_to_lean.nim`: the expression renderer case becomes an
     expression-kind-indexed renderer registry with one pure func per kind.
   - `src/core/resilience/retry_policy.nim`: the three breaker-state case
     chains become per-state handler registries for check, success, and failure
     transitions.
   - `src/core/trusted/private/cfg_validator.nim`: the successor-count case
     becomes a node-kind-indexed bounds registry checked by a range predicate.
   - `src/core/gate/unified_scanner.nim`: the DFA transition case becomes a
     state-indexed handler registry evaluated at compile time for `DfaMatrix`.
   - `src/core/types/debt_types.nim`: the four debt enum and string mapping
     cases become enum-indexed label arrays and an enum-iteration parser.
   - `src/core/debt/debt_observation.nim`: the canonicalizer, JSON enricher,
     and kind parser cases become kind-indexed registries and a name registry.
   - `src/verification/solver/proof_cache.nim`: the JSON escape case becomes a
     character-keyed escape table consulted by `escapeJson`.
   - `src/core/boundary/axiom_consistency_checker.nim`: the verdict counting
     case and label case become an indexed counter array and label array.
   - `src/verification/evidence_bundle/bundle_paths.nim`: the stat-kind and
     directory-entry cases become handler registries that return refusal text.
   - `src/verification/analyzer/stage_08_reporter.nim`: the certificate status
     case becomes a status-to-bucket registry aggregated through an indexed
     counter array.
   - `src/core/schema/io_schema.nim`: the git command name case becomes an
     enum-indexed command name array.
   - `src/cli/gate_admin_validate.nim`: the effect rule case and derivation
     decision case become handler registries over `OpEffect` and
     `DerivationDecision`.
   - `src/core/schema/schema_utils_runtime.nim`: the field kind case becomes a
     field-kind-indexed validator registry.
   - `src/gate/daemon/gate_daemon_server.nim`: the daemon method case becomes a
     method-name registry of explicit request handler procs.
   - `src/gate/runners/baseline_migration_gate.nim`: the transition-kind case
     becomes an outcome registry carrying the verdict message and exit status.
   - `src/gate/runners/binary_artifact_gate.nim`: the block reason label case
     becomes an enum-indexed label array.
   - `src/gate/runners/asset_hygiene_gate.nim`: the findings key case becomes a
     key registry of findings selector procs.
   - `src/gate/runners/release_version_gate.nim`: the derived outcome case and
     gate argument case become a validator registry and an argument registry.
   - `src/gate/runners/manifest_consistency_gate.nim`: the JSON escape case
     becomes an escape pair table and the stage case becomes a stage registry.
   - `src/gate/runners/layer_enforcement_gate.nim`: the JSON escape, verdict
     name, JSON render, and text render cases become tables and handler
     registries indexed by violation kind and violation verdict.
   - `src/infrastructure/gate_signing/proof_verifier.nim`: the verification
     detail case becomes a detail string table and the rule arity case becomes
     a premise-count bounds registry over proof rule kinds.
   - `src/verification/obligation/proof_state_machine.nim`: the generation
     result, settle verdict, and terminal reason cases become decision,
     verdict, and reason-builder registries.
   - `src/core/trusted/private/semantic_contract.nim`: the transition law case
     becomes a law-indexed predicate registry wrapping the conformance funcs.
   - `src/cli/gate_admin.nim` keeps its single CLI command case and remains an
     anchored finding; changing it introduced a cohesion regression in the
     trial measurement, so the file is left unchanged in this batch.

2. Data and cap:

   - `data/nimtry_baseline.json` and
     `src/generated/type_registry_metadata.json` are regenerated.
   - `data/debt_reduction_baseline.json` lowers the violation cap from 288 to
     257.

## Consequences

- Runtime case chains in the listed non-closure modules are replaced by
  explicit registries, so a new enum member or status name extends a data row
  or handler entry instead of editing a branching chain.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; the changed paths are all ordinary PRODUCT or CONTROLLED paths.
- The cohesion and LCOM metrics remain unchanged because no new standalone
  helper clusters survive in the batch.

## Verification

- `make nimtry-baseline-check` accepts the regenerated baseline.
- `./bin/nimtry src/` passes with the anchored ledger (257 anchors).
- `./bin/nimtry --diff-baseline src/` reports New, Worsened, Improved, and
  Resolved as zero and Stable at the unique identity count.
- `make check-quality-gate`, `make quality-ratchet`, `make sloc-verify`,
  `make doc-path-validator`, and `make check-push-admissibility-integrity` pass.
- `make check-nim-theater` and `make check-arch` pass.
- `./bin/derive_checker_closure --ref HEAD` reports zero membership changes.
- `./bin/reanchor_pin --ref HEAD --repo <worktree>` reports no drift.
- The full required CI lane and merge queue must remain green before landing.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- Nim tables: https://nim-lang.org/docs/tables.html
- GitHub required status checks:
  https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches
- GitHub merge queue:
  https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
