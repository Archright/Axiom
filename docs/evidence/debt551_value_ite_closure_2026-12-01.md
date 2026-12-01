# Debt 551 closure record

Date: 2026-12-01.

Status: landed for this slice. The selected option is A.
The owner ruling is the human architect for this slice.

## Change

The unit test file is `tests/unit/test_rust_guard_attempt.nim`.
The `tri` case now asserts the accepted value-ite behavior.
The attempt runs and it derives zero mechanical goals.
The rejection assertion is preserved for a real out-of-grammar
subject: the `pick` case with an integer-pattern switch.

A separate fixture crate records that rejection:
`tests/fixtures/rust/axiom_guard_reject_probe/`.
The source file defines `pick(a, b) = match a { 0 => b, 1 => a, _ => b }`.
The committed LLBC file was generated with the pinned Charon tool.
The Charon version is 0.1.281 and the commit is `798016509139eb51f0d764645f76d068d34ba5f6`.
The source digest is `25f1a2960fb81e61231b4684aa5028b84648ea234acbdf78faac043293e038a9`
and the LLBC digest is `45f1b8ec4e95ed74154e64bd1b8a67679f539d1790f473ebc24b3f31ffda4b80`.
The existing probe README reclassifies `tri` as accepted.
The measured probe tree is unchanged.

The debt was closed with the canonical atomic command.
The command is `bin/debt_engine --close DEBT#551 --resolution ...`.
The command pre-validates, mutates, regenerates P1, syncs P2,
and then post-validates.

The producer `src/verification/llbc_to_canonical.nim` is not
modified. This slice records the v1.3 behavior and points the
rejection test at a shape the closed grammar rejects.

## Baseline re-anchor

The new fixture adds two non-Nim files under the Rust fixtures.
The safety language query reports them as new errors.
They match the existing Rust probe fixture class that is already
anchored in the baseline. No product code violation is added.

The baseline moved from 4,376 to 4,378 and errors moved from
368 to 370. Only the two new fixture files are counted.
The budget record BUDGET#004 was synced to 4,378.
The close command then validated four checks with zero drift.

## Local verification

The focused test ran with zero failures; both `tri` and `pick` passed.
The fast test target passed all 80 cheap deterministic tests.
The debt check passed 1,903 of 1,903 checks with zero drift.
The debt cap check reported 4,378 active violations against a cap of 4,381.

## Non-goals

No grammar change beyond the accepted v1.3 behavior.
No weakening of the rejection assertion. The assertion now
targets a real out-of-grammar subject and not a stale boolean switch.
