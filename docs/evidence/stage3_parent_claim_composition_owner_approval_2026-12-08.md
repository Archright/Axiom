# Stage 3 Parent-Claim Composition Prerequisite — Owner Approval (2026-12-08)

Status: owner-approval and scope record for readiness prerequisite 2.

The normative plan is defined in `docs/spec/stage3_decomposer_expansion_contract.md` section 2.2.
The contract amendment is in `docs/spec/productization_contract.md` section 1e.
The implementation is `src/core/trusted/parent_claim_composition.nim`, and the tests are in `tests/unit/parent_claim_composition_test.nim`.

## Approval

The owner is the human architect. On 2026-12-08 the owner instructed
"proceed with Stage 3". The owner previously approved the
Stage 3 boundary, the `property-directed-reduction` first schema, the terminal
mapping, and the evidence plan as planning inputs on 2026-12-07.

This instruction is recorded as scoped approval for readiness prerequisite 2
only: the pure parent-claim composition rule and its tests. It is not a Stage 3
readiness GO and does not authorize a runner, an automatic decomposer, CAS
integration, schema-registry execution, terminal conversion, CI wiring, or any
new verdict/status/exit-code/certificate/gate/public field. Readiness
prerequisites 3-8 and the runner remain subject to their own scoped approval.

## Authorized scope

- Consume already-derived child claims and the composition obligation/evidence.
- Enforce exact closure coverage with fail-closed missing, extra, duplicate,
  no-op, and unaccounted-overlap handling; declared shared dependencies are
  handled by the composition obligation without double counting.
- Require each child claim to be exactly recomputable by the existing claim
  authority from the same subject, specification, semantic profile, policy, and
  dependency snapshot as the parent context.
- Propagate UNKNOWN, INFEASIBLE, blocked, unsupported, unresolved composition,
  and invalid evidence without upgrading a child result to a parent PASS/FAIL.
- Produce a modular verified result only with discharged composition and
  refinement evidence; produce modular refuted only with witness coverage.
- Compute the parent evidence identity as a canonical digest over the schema
  identity/digest, property identity, parent closure digest, ordered child claim
  identities, composition obligation/evidence identities, dependency snapshot,
  and policy.
- Test determinism, exact coverage, shared dependencies, duplicate/no-op splits,
  child evidence identity, terminal propagation, refinement/witness
  requirements, and recorded-composition recomputation.

## Not authorized

- No decomposition is executed by this prerequisite.
- The original Stage 2 obligation remains `INFEASIBLE`; a composed result is a
  modular result, never an end-to-end proof.
- No certificate/status input, public surface, CI gate, exit code, or baseline is
  introduced or changed.
- No runner, scheduler, terminal conversion, CAS write, or schema-registry
  execution is implemented.

## Verification

```text
make test-fast-one T=tests/unit/parent_claim_composition_test.nim
```

The unit suite covers the authorized scope above. Repository-surface and static
verification are recorded in the implementation commit and PR.
