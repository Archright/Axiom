# ADR-0105: nimtry rotation surface batch20 repayment (2026-12-23)

## Status

Accepted. This record documents a rotation-classified nimtry debt-repayment batch
after ADR-0104. The batch removes no rule from the registry, changes no numeric
policy threshold, adds no closure member, and does not change any policy-lock
entry. All edited source files are existing trusted-checker closure members, and
the closure membership set is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining nimtry
findings without weakening thresholds, rules, gates, or baselines. This batch
applies that approval to the closure-member soc-surface-area exported-function
finding for src/verification/judgment_cas.nim that remained after ADR-0104.
Because the changed paths are closure members, the batch re-anchors the closure
value records in config/trusted_checker_closure.json (the same member set,
with only the blob values updated).

## Measured population and changes

The batch starts from the batch19 baseline of 59 anchors and 55 identities
(with 44 warnings and 15 errors) and reduces the baseline to 58 anchors and 54
identities (with 43 warnings and 15 errors). One identity is resolved, and no
new or worsened finding is introduced:

1. The judgment subjects block (canonical contract constants, the
   JudgmentSubject enum, and the nine subject accessors and parsers) moves
   from src/verification/judgment_cas.nim to the existing closure-member
   module src/verification/semantic_set_derivation.nim. The closure pure
   block (the JudgmentClosure, JudgmentClosureDiagnostics, and
   JudgmentClosureComponent types, the component constants, and the pure
   closure wire, key, validation, and env-snapshot functions) and the evidence
   types and validators block (the measured-evidence types, the accept-fact
   aggregation, the evidence wire, the exact-field-set helper, and the five
   payload validators) move to the same module. Function bodies, constants,
   and strings are unchanged.
2. The closure I/O block (the file digest helpers, the subject fixture paths,
   the tested-tree closure derivation, the test-source and fixture collectors,
   the subject completeness keys, the recipe and compiler pin digests, the
   toolchain bundle digest, the judgment witness paths, the closure bundle,
   and the three closure collection entry points) moves to the existing
   closure-member module src/verification/accounting/execution_context.nim.
   The three compiler-certified pure procs from the moved block are declared as
   funcs so the compiler authority records no new pure-proc fingerprint.
3. judgment_cas.nim imports the two receiver modules and explicitly
   re-exports every moved symbol, and it keeps the test-boundary flush, the
   extension evidence surface, the plan stage, the record build and reuse
   verification, the witness binding, the attest branch, and the execution
   records. Existing importers therefore observe the same public API. The
   facade now exports 37 functions, semantic_set_derivation.nim exports 39
   functions, and execution_context.nim exports 32 functions. All three are
   under the verification layer ceiling of 40 exported functions.
4. Moved comment text was normalized to ASCII English, and moved string
   literals that carried non-ASCII code points use Nim unicode escapes with the
   same runtime bytes. The moved result-returning exported functions carry the
   xiomDecision pragma so the decision-binding file count does not grow.
5. data/nimtry_baseline.json and data/debt_reduction_baseline.json are
   lowered from 59 to 58.

## Consequences

- One closure soc-surface-area exported-function finding is resolved without
  changing any public symbol or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; all changed source paths are existing closure members.
- The tracked generated projection src/generated/type_registry_metadata.json
  is regenerated for the moved declarations. Untracked build artifacts are not
  part of the change.

## Verification

- ./bin/nimtry --diff-baseline src/: before the baseline update the report was
  New 0, Worsened 0, Resolved 1, Improved 0, Stable 54; after the baseline
  update the report is New 0, Worsened 0, Improved 0, Resolved 0, Stable 54.
- ./bin/nimtry src/ reports 58 violations with 54 identities, 15 errors, and
  43 warnings.
- Probe compile covering the judgment_cas re-exports, the moved types and
  functions, and the execution_context closure collectors: PASS.
- make nimtry-baseline-check: OK (58 violations, 54 identities, version 3).
- ./bin/quality_gate_runner --full-tree: PASS (552 violations, all at or
  below the frozen baseline).
- ./bin/decision_binding_checker: PASS (measured 252 files and 630 reasons,
  below the permitted limit of 252 files and 673 reasons).
- ./bin/hermetic_build: PASS (all hermetic pre-build checks passed, and the
  type registry metadata stayed unchanged on the idempotent rerun).
- ./bin/core_purity_gate --check: PASS (no new core purity violations).
- make check-arch: PASS (no architecture violations).
- make quality-ratchet: PASS (active violations 58, cap 58).
- make sloc-verify: PASS (all SLOC verification checks passed).
- make check-push-admissibility-integrity: PASS (declared == executed: 9 = 9;
  universe membership OK).
- 	ests/unit/test_judgment_set_derivation.nim, 	ests/unit/test_judgment_execution_records.nim,
  and 	ests/unit/test_d2_persist.nim: PASS.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub merge queue: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole @Archright/architect). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
