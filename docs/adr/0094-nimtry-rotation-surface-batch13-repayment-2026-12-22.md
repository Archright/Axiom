# ADR-0094: nimtry rotation surface batch13 repayment (2026-12-22)

## Status

Accepted. This record documents a rotation-classified nimtry
debt-repayment batch after ADR-0093. The batch removes no rule from the
registry, changes no numeric policy threshold, adds no closure member, and
does not change any policy-lock entry. All edited source files are existing
trusted-checker closure members; closure membership is unchanged.

## Basis and approval

On 2026-12-21 the owner approved full source refactoring of the remaining
nimtry findings without weakening thresholds, rules, gates, or baselines.
This batch applies that approval to the closure-member `soc-surface-area`
exported-function finding for `src/core/trusted/trust_commit.nim` that
remained after ADR-0093. Because the changed paths are closure members, the
batch re-anchors the closure value records in
`config/trusted_checker_closure.json` (same member set, blob values only).

## Measured population and changes

The batch starts from the ADR-0093 baseline of 66 anchors and 62 identities
(with 51 warnings and 15 errors) and reduces the baseline to 65 anchors and
61 identities (with 50 warnings and 15 errors). One identity is resolved
and no new or worsened finding is introduced:

1. The journal layout helpers `journalDir` and `commitPath` move from
   `src/core/trusted/trust_commit.nim` to its existing dependency
   `src/core/trusted/append_store.nim`, the module that already owns the
   durable append primitive and the filesystem path layout. Both helpers are
   declared `func` with empty raises lists, and their bodies are unchanged.
   `trust_commit.nim` re-exports the two symbols with `export journalDir,
   commitPath`, so every existing importer of `trust_commit` keeps the same
   symbol, signature, and path value. The trust commit module now exports 20
   functions instead of 22, which is at the core layer ceiling of 20.
2. `data/nimtry_baseline.json` and `data/debt_reduction_baseline.json` are
   lowered from 66 to 65.

## Consequences

- One closure `soc-surface-area` exported-function finding is resolved
  without changing any public signature or behavior.
- No closure member, FROZEN path, policy-lock entry, or gate threshold is
  modified; both changed source paths are existing closure members.
- The tracked generated projection `src/generated/type_registry_metadata.json`
  is regenerated for the two moved helpers. No new comments or prose are
  added, and the existing source comments are unchanged. Untracked build
  artifacts are not part of the change.

## Verification

- `./bin/nimtry --diff-baseline src/`: before the baseline update the report
  was New 0, Worsened 0, Resolved 1, Improved 0, Stable 61; after the baseline
  update the report was New 0, Worsened 0, Improved 0, Resolved 0, Stable 61.
- `./bin/nimtry --update-baseline src/` reports 65 violations with 61
  identities, 15 errors, and 50 warnings.
- Probe compile covering `trust_commit`, `append_store`, `smt_sort`, and
  `ir_elaborate_sorts`: PASS.
- Tests PASS: `tests/verification/test_trust_commit.nim` and
  `tests/verification/test_wave5a_promotion_commit.nim`.
- `make nimtry-baseline-check`: OK (65 violations, 61 identities, version 3).
- `./bin/nimtry src/`: passed with 65 anchored violations, 61 identities,
  15 errors, and 50 warnings.
- `./bin/quality_gate_runner --full-tree`: PASS (561 violations, all at or
  below frozen baseline).
- `./bin/decision_binding_checker`: PASS (the ratchet measured 250 files and
  645 reasons, which is below the permitted limit of 252 files and 673 reasons).
- `./bin/hermetic_build`: PASS (all hermetic pre-build checks passed; the
  type registry metadata was regenerated and then remained unchanged on the
  idempotent rerun).
- `make check-arch`: PASS (no architecture violations).
- `make quality-ratchet`: PASS (the active violation count is 65 and the cap is 65).
- `make sloc-verify`: PASS (all SLOC verification checks passed).
- `make check-push-admissibility-integrity`: PASS (the declared gate set equals
  the executed gate set at 9 of 9, and universe membership is OK).

## References

- Nim language manual: https://nim-lang.org/docs/manual.html
- GitHub merge queue: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue

## Approval record

Approver: wintrover (owner, sole `@Archright/architect`). Approval date:
2026-12-21. Basis: the owner's instruction to repay nimtry findings by real
source refactoring while keeping thresholds, rules, gates, and baselines
unchanged. This approval covers only the changes enumerated in this ADR.
