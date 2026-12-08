# Stage 3 Identity and Evidence Alignment - Owner Approval (2026-12-08)

Status: owner-approval and scope record for readiness prerequisites 4a and 3a and
the conformance form of prerequisite 6.

The normative plan is `docs/spec/stage3_decomposer_expansion_contract.md`
sections 2.3, 2.4, 3.1, 3.3, and 5.
The contract amendment is `docs/spec/productization_contract.md` §1g.
The schema identity implementation is `src/core/trusted/stage3_schema_identity.nim`.
The execution-configuration binding is `src/verification/stage3_workunit_binding.nim`.
The conformance package is `src/core/trusted/stage3_evidence.nim`.

## Approval

The owner is the human architect. On 2026-12-08 the owner approved the corrected
Stage 3 scope: 4a schema identity, 3a execution-configuration binding,
prerequisite 6 conformance, and the prerequisite 7 truth update, in one pull
request with three commits. The owner also stated that all required authority is
granted in full and approved the §1g terminal-outcome and evidence-record
wording.

The owner previously approved the Stage 3 boundary, the
`property-directed-reduction` first schema, the terminal mapping, and the
evidence plan as planning inputs on 2026-12-07.

This approval is not a Stage 3 readiness GO and does not authorize 4b
per-experiment preregistration, 3b CAS reuse integration, a real Stage 3
evidence package, a runner, an automatic decomposer, CI wiring, terminal
conversion, or any new verdict, status, exit code, certificate, gate, or public
field. Readiness prerequisites 4b, 3b, real 6 evidence, and 8 remain subject to
their own scoped approval.

## Authorized scope

- Encode the `stage3.property-directed-reduction.v1` family record as one
  canonical schema record with a stable ID, SHA-256 record digest, and
  `lookupStage3SchemaRecord` lookup interface.
- Keep the lookup interface stable so a later 4b external registry may replace
  its implementation without changing 3a callers.
- Bind the schema ID, schema record digest, property identity, sub-obligation
  identity, and composition role into the existing `executionConfigDigest` slot
  before calling the existing four-field fingerprint function.
- Validate every digest input as lowercase hexadecimal before hashing.
- Keep 3a free of CAS reads, writes, reuse, and promotion.
- Define and test the synthetic evidence conformance package, including
  deterministic package digest, required fields, schema and owner-approval
  binding, duplicate sub-obligation rejection, negative-control coverage, and
  forbidden-claim rejection.
- Record the conformance boundary as `stage3Executed=false`,
  `originalObligation=INFEASIBLE`, `ciCoverage=none`, `casWrite=false`, and
  `runner=false`.
- Update the Stage 3 contract to record prerequisites 1, 2, and 5 as
  implemented; split 3 into 3a/3b and 4 into 4a/4b; and keep 4b, 3b, real 6
  evidence, and 8 deferred.

## Not authorized

- No decomposition is executed and no Stage 3 evidence package is produced.
- The original Stage 2 obligation remains `INFEASIBLE`; the conformance form is
  not a Stage 3 acceptance and not an end-to-end proof.
- No CAS read, write, reuse, or promotion is implemented.
- No per-experiment envelope, bounds, atomic predicate, or owner approval record
  for 4b is created.
- No certificate/status input, public surface, CI gate, exit code, or baseline is
  introduced or changed.
- No runner, scheduler, automatic decomposer, or CI wiring is implemented.

## Evidence-record boundary

A real Stage 3 evidence package is deferred. When produced after 3b and 4b, it
must be stored under `docs/evidence/` and must satisfy
`validateStage3ConformancePackage`. This approval record is not a Stage 3
evidence package and contains no measurement.

## Verification

```text
make test-fast-one T=tests/unit/stage3_schema_identity_test.nim
make test-fast-one T=tests/unit/stage3_workunit_binding_test.nim
make test-fast-one T=tests/unit/stage3_evidence_test.nim
make test-fast-one T=tests/unit/parent_claim_composition_test.nim
make check-docs-text
```

The unit suites cover the authorized scope above. Repository-surface and static
verification are recorded in the implementation commit.