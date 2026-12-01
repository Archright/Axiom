# DEBT#551 closure — value-ite reality + a separate rejection fixture (2026-12-01)

**Status**: landed · **Decision**: (a) from the registered options · **Owner ruling**: human architect (this slice).

## Change

- `tests/unit/test_rust_guard_attempt.nim`
  - `tri` now asserts the v1.3 reality: the boolean `Switch` is accepted as a
    value-ite, the attempt runs, and zero mechanical goals are derived.
  - The closed-grammar **rejection** assertion is preserved, but against a
    genuinely out-of-grammar subject: `pick` (integer-pattern `Switch`).
- `tests/fixtures/rust/axiom_guard_reject_probe/` (new, separate crate)
  - `src/lib.rs`: `pick(a, b) = match a { 0 => b, 1 => a, _ => b }`
  - LLBC generated with the pinned charon `0.1.281`
    (`798016509139eb51f0d764645f76d068d34ba5f6`), measured 2026-12-01.
  - `src/lib.rs` sha256 `25f1a2960fb81e61231b4684aa5028b84648ea234acbdf78faac043293e038a9`
  - LLBC sha256 `45f1b8ec4e95ed74154e64bd1b8a67679f539d1790f473ebc24b3f31ffda4b80`
- `tests/fixtures/rust/axiom_guard_probe/README.md`: `tri` reclassified as an
  accepted value-ite; the measured tree itself is unchanged
  (`src/lib.rs` sha256 `2e83d7d47d27c6119d732ee098d289d901d2b1b2373e1123823f4780143cd445`).
- `DEBT#551` closed through the canonical atomic mutation device:
  `bin/debt_engine --close DEBT#551 --resolution ...` (pre-validate → mutate →
  P1 regen → P2 ledger sync → post-validate).

The producer (`src/verification/llbc_to_canonical.nim`) is not modified: this
slice records the already-landed v1.3 behavior and re-points the rejection test
at a shape the closed grammar actually rejects.

## Baseline re-anchor (why it is not masking)

The new fixture adds two intentional non-Nim files under `tests/fixtures/rust/`.
The `SAFETY-language-ban` query reports them as new ERROR violations. They are
the same fixture class as the six existing Rust probe fixtures already anchored
in `data/nimtry_baseline.json`; no product-code violation is added.

- `./bin/nimtry src/ --update-baseline`: total 4,376 → 4,378,
  errors 368 → 370 (the two new fixture files only)
- `./bin/debt_engine --sync-budget`: BUDGET#004 `nimtry_violations`
  4,376 → 4,378
- Then `bin/debt_engine --close DEBT#551` re-validated 4 PASS / 0 DRIFT.

## Local verification (WSL Ubuntu-24.04, pinned Nim 2.2.10)

| command | observed |
|---|---|
| `make test-fast-one T=tests/unit/test_rust_guard_attempt.nim` | 0 `[FAILED]`; `tri` and `pick` OK |
| `make test-fast` | `test-fast PASSED — 80 cheap deterministic unit tests green` |
| `make check-debt` | 1,903/1,903 checks, 6 PASS / 0 DRIFT |
| `make debt-check` | Active violations 4,378 / Cap 4,381; all open debts marker-bound; PASS |

## Non-goals

- No grammar widening or restriction beyond the already-landed v1.3 behavior.
- No weakening of the rejection assertion; it now has a real out-of-grammar
  subject instead of a stale boolean-`Switch` expectation.
