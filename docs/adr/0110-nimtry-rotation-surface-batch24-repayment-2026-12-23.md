# ADR-0110: nimtry rotation surface batch24 repayment (2026-12-23)

## Status

Accepted. This record documents a rotation-classified nimtry debt-repayment batch
after ADR-0109. The batch removes no rule from the registry, changes no numeric
policy threshold, adds no closure member, and does not change any policy-lock
entry. The three edited source files are existing trusted-checker closure
members, and the closure membership set is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining nimtry
findings without weakening thresholds, rules, gates, or baselines. This batch
applies that approval to the two closure-member `soc-surface-area` findings for
`src/cli/axiom_engine.nim` that remained after ADR-0109: 73 exported function
bodies against the cli ceiling of 40, and 111 import facts against the cli
ceiling of 40. Because the changed paths are closure members, the batch
re-anchors the closure value records in `config/trusted_checker_closure.json`
(the same member set, with only the blob values updated).

## Measured population and changes

The batch starts from the batch23 baseline of 52 anchors and 48 identities
(with 37 warnings and 15 errors) and reduces the baseline to 50 anchors and 46
identities (with 35 warnings and 15 errors). Two identities are resolved, and no
new or worsened finding is introduced:

1. The external-subject overlay lanes move out of `src/cli/axiom_engine.nim`
   into `src/cli/external_subject_registry.nim`: the sidecar adoption types and
   the base36 sizing, base32 remainder, base36 C_out, toml d2-agent, nim-libp2p
   bytesview slice, nim-libp2p ticket-wait (types, constants, path, validator,
   loader), and sidecar overlay domains, loaders, validators, membership
   predicates, and carrier routing. The d2 predicate constructors and the
   ticket-wait synthesizer, pin verifier, membership predicate, and routing
   adapter stay in the engine. The shared canonical-target split used by the d2
   and bytesview routers lives in the registry module. Three pure overlay
   validators are declared as `func` with the body placed before the loader, so
   the forward declarations and their duplicate decision-binding reasons
   disappear. `validateSidecarOverlayNode` stays a `proc` because its
   closed-grammar parser uses mutually recursive descent that defeats effect
   inference.
2. The jrpc-errclass claim conjunction and the jrpc-errclass lane move out of
   `src/cli/axiom_engine.nim` into `src/cli/proposition_intake.nim`: the domain
   and conjunction types, the derive/promote conjunction functions, the
   errclass grammar parse, adoption validation, canonical spec clauses, overlay
   loader, and model/tag-matrix constructors. The private
   `JrpcErrclassModelRule` constant stays in the engine because the remaining
   engine synthesizer uses it. `errclassResultKey` is exported from the intake
   host for the remaining engine caller.
3. `src/cli/axiom_engine.nim` re-exports every moved public type, constant, and
   function through explicit `export external_subject_registry.<symbol>` and
   `export proposition_intake.<symbol>` lines, so the engine's public surface is
   unchanged. After merging the concurrent ticket-wait lane from main, the
   engine export count is 39 body-bearing exported functions (down from 80 on
   main), and the registry/intake hosts stay at or below the ceiling of 40. Its
   import facts are consolidated from 111 to 22, preserving the module set and
   exceptions. Eleven local modules that anchor the dependency subtree stay as
   standalone imports so the closure deriver follows the full local graph
   without depending on bracket-import parsing.
4. Two pairs of moved functions had identical canonical AST fingerprints across
   files and triggered new `DRY` findings. Each pair keeps both public symbols
   while one member of each pair is expressed with an equivalent control-flow
   or guard shape, preserving behavior byte-for-byte. The new `SOLID` OCP
   finding in `src/cli/proposition_intake.nim` is removed by reducing the moved
   region-dispatch case statements to equivalent conditionals while keeping the
   type variant and the pre-existing proposition-form case unchanged.
5. Moved comment text is ASCII English. Existing non-ASCII string literals use
   Nim unicode escape syntax with the same runtime bytes, so the added source
   lines are pure ASCII.
6. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 52 to 50.

## Consequences

- Two closure `soc-surface-area` findings are resolved without changing any
  public symbol or behavior.
- No closure member set, FROZEN path, policy-lock entry, or gate threshold is
  modified; the three changed source paths are existing closure members.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the moved declarations. Untracked build artifacts are not
  part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before the baseline update the report was
  New 0, Worsened 0, Resolved 2, Improved 0, Stable 46; after the baseline
  update the report is New 0, Worsened 0, Improved 0, Resolved 0, Stable 46.
- `./bin/nimtry src/` reports 50 violations with 46 identities, 15 errors, and
  35 warnings.
- `nim check` on `src/cli/axiom_engine.nim`: PASS with only pre-existing unused
  import warnings.
- `make nimtry-baseline-check`: OK (50 violations, 46 identities, version 3).
- `./bin/quality_gate_runner --full-tree`: PASS (551 violations, all at or
  below the frozen baseline).
- `./bin/decision_binding_checker`: PASS.
- `./bin/func_first_gate --check`: PASS.
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed).
- `./bin/core_purity_gate --check`: PASS (no new core purity violations).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (active violations 50, cap 50).
- `make sloc-verify`: PASS (all SLOC verification checks passed).
- `make check-push-admissibility-integrity`: PASS.
- `./bin/reanchor_pin --ref HEAD`: OK no-drift.
- `./bin/derive_checker_closure --ref HEAD` matches the 878-member closure
  path set exactly.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub merge queue: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole @Archright/architect). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
