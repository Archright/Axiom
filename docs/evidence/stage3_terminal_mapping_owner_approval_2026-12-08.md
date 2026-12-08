# Stage 3 Terminal Mapping Prerequisite - Owner Approval (2026-12-08)

Status: owner-approval and scope record for readiness prerequisite 5.

The normative plan is `docs/spec/stage3_decomposer_expansion_contract.md` section 4 and section 5 item 5.
The contract amendment is `docs/spec/productization_contract.md` section §1f.
The implementation is `src/core/trusted/stage3_terminal_mapping.nim`, and the tests are in `tests/unit/stage3_terminal_mapping_test.nim`.

## Approval

The owner is the human architect. On 2026-12-08 the owner instructed
"implement all remaining Stage 3 issues that do not require planning, and report the ones that do."
This instruction is recorded as scoped approval for readiness prerequisite 5 only: the fixed
section 4 terminal mapping and its tests. The owner previously approved the Stage 3 boundary,
the `property-directed-reduction` first schema, the terminal mapping, and the evidence plan as
planning inputs on 2026-12-07.

This instruction is not a Stage 3 readiness GO and does not authorize a runner, an automatic
decomposer, CAS integration, schema-registry execution, evidence-procedure execution, CI
wiring, terminal conversion, or any new verdict, status, exit code, certificate, gate, or
public field. Readiness prerequisites 3, 4, 6, 7, and 8 and the runner remain subject to
their own scoped approval.

## Authorized scope

- Encode every row of section 4 as a pure and deterministic terminal mapping.
- Keep original deterministic exhaustion at `INFEASIBLE` with no verdict.
- Keep out-of-memory, timeout, and solver failure at no verdict, never `PASS` or `FAIL`.
- Keep host memory, wall-clock, scheduler, and OS-freeze observations as operational failure,
  not semantic triggers, with no retry, envelope growth, or decomposition.
- Keep child `PASS` and child `FAIL` child-only, with no parent upgrade.
- Map child `UNKNOWN`, `INFEASIBLE`, invalid, blocked, or unsupported to parent no-verdict.
- Map a same-key-different-content CAS conflict to discard-and-re-execute with no claim.
- Map unresolved composition to parent no-verdict.
- Map composed verified to a modular verified result and composed refuted to a modular refuted
  result only with witness coverage; neither is an end-to-end proof.
- Test every mapping row, exhaustive event coverage, determinism, operational-versus-semantic
  separation, CAS re-execution behavior, child-only outcomes, modular-only outcomes, the
  witness requirement, no automatic retry, no host-triggered retry, no parent upgrade, no
  status conversion, and Phase F closure.

## Not authorized

- No decomposition is executed by this prerequisite.
- The original Stage 2 obligation remains `INFEASIBLE`; a modular result is never an
  end-to-end proof.
- No certificate/status input, public surface, CI gate, exit code, or baseline is introduced
  or changed.
- No runner, scheduler, CAS write, schema-registry execution, or evidence-procedure execution
  is implemented.

## Verification

```text
make test-fast-one T=tests/unit/stage3_terminal_mapping_test.nim
```

The unit suite covers the authorized scope above. Repository-surface and static verification
are recorded in the implementation commit.