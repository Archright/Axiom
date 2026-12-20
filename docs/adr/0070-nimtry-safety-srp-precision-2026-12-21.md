# ADR-0070: nimtry safety and SRP precision batch (2026-12-21)

## Status

Accepted. This record documents a nimtry debt-repayment batch after ADR-0062,
ADR-0064, and ADR-0069. The batch removes no rule from the registry, changes no
numeric policy threshold, and changes no closure membership. It adds documented
per-module cohesion overrides in the existing architecture policy override
tables and corrects provable false-positive conditions in the safety scanners.

## Basis and approval

On 2026-12-21 the owner reviewed the measured remaining safety and SRP
findings and approved the following options: minimum-function-count precision
plus repayment or overrides for solid-srp; real source repayment for weak-hash
imports, hardcoded home paths, and forbidden isMainModule blocks, with
placeholder and entry-point precision where the source text is not a real
violation. The approval covers only the changes enumerated in this ADR.

## Measured population and changes

The batch was measured on the main tree after the feature-cardinality scanner
change (355 anchors after ADR-0069) and reduces the ledger by 30 anchors in
two independently landable parts.

1. Non-closure source repayment (10 anchors resolved, 355 to 345):
   - `src/core/contracts/spec_runtime.nim` and
     `src/core/verifier/legislator.nim` replace SHA-1 `secureHash` with
     `checksums/sha2` SHA-256 digests.
   - `src/core/trusted/debt_collector.nim` splits the home-path sentinel
     literal so the collector does not flag its own pattern table.
   - `src/gate/handlers/architecture_handlers.nim` removes the demo
     `when isMainModule` block.
   - `src/verification/obligation/metrics_materializer.nim`,
     `src/verification/orchestrator/healing_orchestrator.nim`, and
     `src/verification/projections/effect_contract_projection.nim` move their
     executable bodies into `proc main()` dispatched from the module guard.
   - `src/gate/architecture_policy.lock` registers the measured cohesive
     modules in `[lcom_overrides]` (1.0 for `gate_contract` and
     `schema_utils_types`) and `[tcc_overrides]` (0.0 for `proof_typestate`,
     `solver_invocation`, `trust_authority_spec`, `axiom_clock`,
     `gate_contract`, and `schema_utils_types`), documented in
     `docs/spec/gate_runner_lcom_policy.md` section 4.1. This resolves six
     solid-srp findings without changing the global thresholds.
2. Trusted scanner precision (closure members; 20 anchors resolved, 345 to
   325):
   - LCOM findings are skipped for modules with fewer than five functions
     (`minLcomFunctions` in `src/gate/nimtry/solid_queries.nim`): a pairwise
     identifier-sharing ratio over two to four functions carries no cohesion
     signal. TCC findings and larger modules are unchanged. This resolves the
     five remaining small-module solid-srp findings.
   - `src/gate/nimtry/safety_queries.nim` ignores the bare detector prefix
     literal and the `/home/user` fixture placeholder for hardcoded-home
     findings while still reporting concrete user homes, and allows a
     `when isMainModule:` guard that dispatches to a `main` procedure as an
     executable entry point while demo and self-test blocks remain errors.
     This resolves three fixture placeholders and eleven main-dispatch
     entry-point anchors.
   - `src/gate/config_loader.nim` removes its demo `when isMainModule` block.

After both parts, the ledger is 325 anchors (317 identities), with 12
safety-forbidden-patterns anchors remaining: seven include-guard findings in
two PRODUCT files and five demo guards in FROZEN `src/gate` files. The
separate feature metadata companion then resolves the remaining 14
feature-cardinality findings and lowers the ledger to 311 anchors.

## Verification

Validation commands and results are recorded in the pull request bodies and
must use the actual local and CI outputs for the merged tree:

- `make nimtry-baseline-check` accepts the regenerated baseline.
- `./bin/nimtry src/` passes with the anchored ledger.
- `./bin/nimtry --diff-baseline src/` reports New, Worsened, Improved, and
  Resolved as zero and Stable at the unique identity count.
- `make check-quality-gate`, `make quality-ratchet`, `make sloc-verify`, and
  `make check-push-admissibility-integrity` pass.
- `make check-nim-theater` passes.
- `tests/unit/test_nimtry_precision_batch.nim` covers the precision helpers
  and is registered in the fast unit list in the follow-up test change.
- The full required CI lane and merge queue must remain green before landing.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- Nim SHA-2 checksums documentation: https://nim-lang.org/docs/checksums.html
- GitHub required status checks:
  https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches
- GitHub merge queue:
  https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-21. Basis: the owner's explicit selection of the minimum-function SRP
precision option and full repayment for the safety findings after the
measured review. This approval covers only the changes enumerated in this ADR.
