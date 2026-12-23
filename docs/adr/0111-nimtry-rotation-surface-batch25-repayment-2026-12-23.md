# ADR-0111: nimtry rotation surface batch25 repayment (2026-12-23)

## Status

Accepted. This record documents a rotation-classified nimtry debt-repayment
batch after ADR-0110. The batch removes no rule from the registry, changes no
numeric policy threshold, adds no closure member, and does not change any
policy-lock entry. The three edited source files are existing trusted-checker
closure members, and the closure membership set is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines. This
batch applies that approval to the closure-member `SAFETY-include-guard` error
for `src/core/trusted/ir_to_smt.nim` (`anchor_count` 2), which included the two
existing closure-member fragments
`src/core/trusted/private/ir_to_smt_chunk2.nim` and
`src/core/trusted/private/ir_to_smt_chunk3.nim` outside a `_parts/` directory.
The replacement uses module boundaries with explicit imports and re-exports, so
no new source file is added. Because the changed paths are closure members, the
batch re-anchors the closure value records in
`config/trusted_checker_closure.json` (the same member set, with only the blob
values updated).

## Measured population and changes

The batch starts from the batch24 baseline of 50 anchors and 46 identities
(with 35 warnings and 15 errors) and reduces the baseline to 48 anchors and 45
identities (with 35 warnings and 13 errors). One identity is resolved, and no
new or worsened finding is introduced:

1. `src/core/trusted/ir_to_smt.nim` replaces the two `include` directives for
   `core/trusted/private/ir_to_smt_chunk2` and
   `core/trusted/private/ir_to_smt_chunk3` with `import` plus `export`
   statements. The module re-exports both chunks, so every symbol formerly
   visible through `core/trusted/ir_to_smt` remains part of its public surface.
2. `src/core/trusted/private/ir_to_smt_chunk2.nim` and
   `src/core/trusted/private/ir_to_smt_chunk3.nim` become standalone domain
   modules. Each declares `axiomLayer "domain"`, wraps its body in
   `{.push raises: [].}` / `{.pop.}`, imports only the modules it uses, and
   removes the `# nim-check: skip` fragment marker. `irLoopBmcBound*` and the
   mutual recursion forward declarations move to chunk2, the only module that
   needs them; chunk2's exported constant is re-exported by the parent.
3. `irToSmtWithObligations*` moves from chunk3 to
   `src/core/trusted/ir_to_smt.nim`. Chunk3 must not import
   `verification/obligation/obligation_ir` because the domain layer forbids that
   layer edge; the parent already carries the obligation dependency and keeps
   the function's signature and body unchanged.
4. Changed comment text is ASCII English. Existing behavior strings and
   non-ASCII comment content outside edited lines are preserved.
5. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 50 to 48.

## Consequences

- The closure `SAFETY-include-guard` finding is resolved without changing any
  public symbol or runtime behavior.
- No closure member set, FROZEN path, policy-lock entry, or gate threshold is
  modified; all three changed source paths are existing closure members.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the module ownership updates. Untracked build artifacts
  are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before the baseline update the report was
  New 0, Worsened 0, Improved 0, Resolved 1, Stable 45; after the baseline
  update the report is New 0, Worsened 0, Improved 0, Resolved 0, Stable 45.
- `./bin/nimtry src/` reports 48 violations with 45 identities, 13 errors, and
  35 warnings.
- `nim check` on `src/core/trusted/ir_to_smt.nim`,
  `src/core/trusted/private/ir_to_smt_chunk2.nim`, and
  `src/core/trusted/private/ir_to_smt_chunk3.nim`: PASS with only pre-existing
  unused import warnings.
- `make nimtry-baseline-check`: OK (48 violations, 45 identities, version 3).
- `./bin/quality_gate_runner --full-tree`: PASS (551 violations, all at or
  below the frozen baseline).
- `./bin/decision_binding_checker`: PASS (measured 252 files / 629 reasons).
- `./bin/func_first_gate --check`: PASS.
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed).
- `./bin/core_purity_gate --check`: PASS (no new core purity violations).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (active violations 48, cap 48).
- `make sloc-verify`: PASS (all SLOC verification checks passed).
- `make check-push-admissibility-integrity`: PASS.
- `./bin/reanchor_pin --ref HEAD`: OK no-drift.
- `./bin/derive_checker_closure --ref HEAD` matches the 878-member closure
  path set exactly.
- Focused tests PASS: `tests/trusted/test_ir_to_smt.nim`,
  `tests/gateway/ir_to_smt_feature_test.nim`,
  `tests/unit/axiom_ir_roundtrip_escaping_test.nim`,
  `tests/unit/test_obligation_adapters.nim`,
  `tests/verification/test_base36_sizing_binding.nim`,
  `tests/verification/test_overflow_conformance.nim`, and
  `tests/verification/test_regeneration_conformance.nim`.

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub merge queue: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole @Archright/architect). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
