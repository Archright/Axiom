# Stage 3 Decomposer EXPANSION Contract and Readiness Plan

Status: proposed Stage 3 EXPANSION contract and readiness plan, 2026-12-07.
Base: `origin/main` at commit `50cf85db`.
Classification under `docs/spec/change_governance_contract.md`: EXPANSION
(TCB or product scope enlargement).

This document is planning only. It does not implement a runner, modify `src/`,
change a gate or baseline, or modify `AGENTS.md` or `docs/agents/`.

## 1. Authority and status

Stage 3 is a separate EXPANSION. It is not a Stage 2 continuation and it is not
authorized by the Stage 1 resource-exhaustion policy or by the Stage 2
drop-elision diagnostic. Stage 1 was recorded in PR #1078. Stage 2 was recorded
in PR #1081 and closed the harness-owned drop-elision axis at `INFEASIBLE`; it
did not introduce an automatic decomposer. The resource-exhaustion contract
explicitly excludes a universal automatic decomposer, and ADR-0053 records that
a new automatic loop runner is a new execution boundary and a TCB expansion
deferred to a separate EXPANSION after a manual vertical slice.

This document proposes that separate EXPANSION in documentation only. It does
not change any claim, status, exit code, certificate, gate, or public field. It
does not change the Stage 2 terminal. It does not open Phase F. It does not
claim that a decomposer has been implemented, executed, or proven.

Two prerequisites are hard gates before any implementation:

- a committed product-contract amendment under the PRODUCT_CONTRACT authority
  domain; and
- explicit owner (human architect) approval of the Stage 3 schema, boundary,
  terminal mapping, and evidence plan.

Implementation is explicitly out of scope for this pull request. This document
is not an acceptance claim and is not a readiness GO for Stage 3.

## 2. Current-gap analysis

### 2.1 The proof dependency closure is implemented

`docs/spec/proof_dependency_closure.md` is a normative contract. It defines the
proposition as the independent starting point, the transitive necessary
dependency closure, the deterministic recomputation obligation, the five
classification rules, and the fail-closed rules F1 through F5.

The implementation is `src/core/proof/proof_dependency_closure.nim`, with tests
in `tests/unit/proof_dependency_closure_test.nim`. It computes the closure from a
document-defined proposition and a pinned extraction artifact identity, records
inclusion and exclusion grounds, recomputes from recorded observations, and
fails closed on F1 through F5. Existing symbols named "closure" in the
certificate layer remain a different concept: certificate trust closure verifies
certificate structure, signatures, and bindings; it does not compute the proof
obligation closure defined by the normative contract.

The extractor's capability is not the obligation authority. The contract's
section 7 records the expanded-extraction observation and states that extractor
coverage is input data, not scope authority, and F5 forbids expanding the closure
merely because the extractor can emit more bodies.

The closure layer is prerequisite 1 and is implemented. It is not by itself a
Stage 3 readiness GO; the remaining prerequisites in section 5 still apply.

### 2.2 The claim authority remains single-claim; parent composition is implemented

`src/core/trusted/claim_authority.nim` defines one semantic authority:

```text
EvidenceBundle -> deriveClaim(context, policy) -> VerifiedClaim
```

The function is pure, `{.raises: [].}`, and it never reads a certificate label,
certificate status, or projection. `validateEvidence` is a pure gate before
outcome derivation. The authority derives one claim for one subject. It does not
turn child claims into a parent claim, and a child claim cannot stand in for the
parent.

The Stage 3 parent composition rule is implemented in
`src/core/trusted/parent_claim_composition.nim`, with tests in
`tests/unit/parent_claim_composition_test.nim`. It is prerequisite 2 and it
requires all of the following:

- exact closure coverage: the union of the child closures equals the parent
  closure, with no missing child, no duplicate child, and no unaccounted
  overlap; any shared dependency must be handled by the composition obligation
  rather than by double counting;
- valid child evidence: every child claim is produced by the same claim
  authority from a valid evidence bundle, with matching subject identity,
  specification identity, semantic profile, policy, and dependency snapshot;
  certificate and status are not inputs;
- no PASS or FAIL upgrade: a child `PASS` is not a parent `PASS`, and a child
  `FAIL` is not a parent `FAIL`; the parent outcome is derived only through the
  composition rule, and a composed result is a modular result, never a single
  end-to-end proof;
- conflict, `UNKNOWN`, and `INFEASIBLE` propagation: a same-key-different-content
  conflict discards the entry and forces re-execution; an `UNKNOWN` child makes
  the parent no-verdict; an `INFEASIBLE` child makes the parent no-verdict;
  invalid child evidence makes the parent invalid; a blocked or unsupported
  child makes the parent no-verdict; an unresolved composition makes the parent
  no-verdict;
- parent evidence identity: the parent evidence identity is a canonical digest
  over the schema identity, schema record digest, property identity, closure
  manifest digest, ordered child claim identities, composition obligation
  identity, composition evidence identity, dependency snapshot, and policy; no
  single child evidence identity and no certificate identity may be used as the
  parent identity; and
- no certificate or status input: the composition rule must not read a
  certificate, certificate label, gate status, or readiness annotation.

The composition rule must be a single pure function that consumes child claims
and composition evidence. It must not create a second semantic authority; leaf
claims remain derivations of the existing authority, and the parent claim is a
pure composition over them.

### 2.3 The fingerprint and CAS are implemented but not integrated with decomposition or reuse

`src/verification/canonical_cache.nim` implements the `WorkUnitFingerprint` and
CAS contract. Line 96 defines `computeWorkUnitFingerprint`, and the module
implements content-digest verification, authoritative promotion gated by
`soundnessCertified`, and same-key-different-content conflict handling. The unit
test `tests/unit/canonical_cache_test.nim` exercises the store.

The implementation is not integrated with reuse. There is no caller that keys a
Stage 3 sub-obligation result by the fingerprint and no CAS read, write, reuse,
or promotion for a Stage 3 result. The current fingerprint fields are the source
closure digest, toolchain digest, contract digest, and execution configuration
digest. The Stage 3 identity/evidence alignment slice implements only 3a: a
checked binding of the schema identity, schema record digest, property identity,
sub-obligation identity, and composition role into `executionConfigDigest`,
before calling the existing fingerprint function. A schema or property identity
that is not represented in the contract or execution configuration remains
invisible to the key; 3a prevents that omission for the Stage 3 entrypoint rather
than changing the four-field fingerprint shape.

Stage 3 reuse eligibility must require all of the following:

- exact `WorkUnitFingerprint` match, including the source closure, toolchain,
  execution contract, and execution configuration;
- the schema identity, property identity, sub-obligation identity, and
  composition role are bound into the fingerprint through the execution
  contract or execution configuration;
- the entry is `authoritative` and `soundnessCertified == true`, never pending
  or superseded;
- the stored content digest matches the canonical result, and the content digest
  matches SHA-256 of the result on every read;
- the cached result is re-bound to the current evidence identity and is not
  treated as evidence;
- no cross-schema, cross-property, or cross-sub-obligation reuse; and
- same-key-different-content is a `CONFLICT`: discard the existing entry and
  re-execute, never overwrite silently and never reuse a stale entry.

`sourceClosureDigest` is implemented and stable. CAS integration is not: 3a
binds the execution configuration, but 3b must still integrate CAS reuse,
conflict handling, and cross-schema exclusion.

### 2.4 Schema registry/preregistration is split; terminal mapping exists

The terminal mapping is implemented in `src/core/trusted/stage3_terminal_mapping.nim`
with tests in `tests/unit/stage3_terminal_mapping_test.nim`; it is prerequisite
5.

There is no per-experiment preregistration record and no external schema
registry. This document separates prerequisite 4 into 4a and 4b:

- **4a family schema identity.** A stable schema ID, canonical family schema
  record, SHA-256 record digest, and one-entry lookup interface. This slice
  implements 4a. `lookupStage3SchemaRecord` is the stable seam: a later 4b
  implementation may load an external registry without changing 3a callers.
- **4b per-experiment preregistration.** The owner-fixed envelope, bounds,
  atomic predicate, sub-obligation records, negative-control execution, and
  owner approval record. 4b remains owner-gated and is not implemented here.

A schema cannot be executed reproducibly until 4b is satisfied. 4a makes the
family identity machine-checkable, but it is not a readiness GO.

## 3. Selected first schema: property-directed reduction

The Stage 2 drop-elision diagnostic is excluded as the first schema because that
axis is exhausted. The diagnostic tested harness-owned drop elision of the
returned `Result` at the same bound and still ended at `INFEASIBLE` through
`out_of_memory`, with an empty `checks` array and no property verdict. The
internal `Content` drop glue remained. Re-running the same axis would violate
the closed terminal and would be theater.

Exactly one first schema is selected: **property-directed reduction**. This is a
split schema under `docs/spec/proof_resource_exhaustion_contract.md` section 2.
It reduces the property and its closure rather than the harness-owned drop. It
removes or isolates program parts outside the cone of influence of the property,
with a recorded exclusion ground for each removed part. It does not modify the
subject, does not stub a dependency, and does not elide a drop.

The schema is non-exhausted because Stage 2 did not preregister or execute a
property-directed reduction of the obligation's cone of influence. Stage 2
tested only the harness-owned `Result` drop. The property-directed axis is
different: it asks whether the obligation can be stated over a smaller, exactly
justified closure while preserving the property. No Stage 3 experiment has been
executed, and this document does not claim one has.

The schema has a productive terminal. A well-formed reduction produces a reduced
obligation, a recorded exclusion ground for every removed part, and a
composition or refinement obligation with exact coverage. The experiment can
terminate in one of three recorded states: a composed verified result with an
exact composition check, a composed refuted result with witness coverage, or an
atomic `INFEASIBLE` leaf. The first two are modular results, not end-to-end
proofs. The third is still productive because it leaves a reviewable closure,
exclusion, and composition record; it does not claim a verdict.

### 3.1 Preregistration

The family schema record is committed in
`src/core/trusted/stage3_schema_identity.nim`; the per-experiment
preregistration record is 4b and remains owner-gated. A preregistration record
must be committed before execution and must contain the following fields:

- schema identity: the stable identifier
  `stage3.property-directed-reduction.v1` and the SHA-256 of the canonical
  schema record; any semantic change increments the version and requires new
  owner approval;
- property identity: the document-contract-defined proposition, the
  specification artifact identity, the semantic profile, the subject pin, and
  the exact property predicate; the property is not reverse-engineered from the
  implementation and no certificate or status is an input;
- closure: the full parent closure from the normative closure contract,
  including inclusion and exclusion grounds, the cone of influence of the
  property, and the deterministic recomputation procedure;
- sub-obligations: zero or more sub-obligations, each with an identity, reduced
  property, reduced closure, exclusion grounds, preconditions, expected
  terminal, and composition role; a no-op split is rejected;
- composition obligation: the exact coverage relation, the machine-checked
  refinement obligation or the witness-coverage argument for a refutation, and
  every cross-sub-obligation dependency;
- fixed resource envelope: the exact gas limit or fixed recorded resource
  limit, the exact toolchain identities, and the exact commands; the envelope is
  fixed before execution and is not adapted after a result;
- well-founded measure and bounds: the measure that must strictly decrease, the
  atomic predicate, and the maximum depth, node count, and gas; a bound hit is
  `INFEASIBLE`; and
- negative controls: a mutation must fail, a same-input replay must pass, a
  no-op split must be rejected, a status-conversion attempt must fail, and a
  missing exclusion ground must fail closed.

### 3.2 Fixed resource envelope

The envelope is a deterministic gas limit or a fixed recorded resource limit,
with the exact value recorded in the preregistration. The document does not
choose or invent a numeric value; the value is an experiment input that must be
fixed and approved before the run. Host memory, wall-clock time, scheduler
variance, and OS freeze are operational observations, not triggers, and they
cannot enlarge the envelope or start a retry.

### 3.3 Acceptance evidence

The conformance package schema is implemented in
`src/core/trusted/stage3_evidence.nim`, with tests in
`tests/unit/stage3_evidence_test.nim`. It contains the preregistration commit,
schema ID and schema record digest, property identity, closure manifest digest,
sub-obligation IDs, composition obligation and evidence identities, toolchain
identities, exact commands, output digests, negative-control results, replay
record ID, owner approval reference, and the outcome boundary fields. The
validator requires the package to be synthetic: `stage3Executed=false`,
`originalObligation=INFEASIBLE`, `ciCoverage=none`, `casWrite=false`, and
`runner=false`. It rejects a missing field, malformed digest, unknown schema,
schema-record mismatch, owner-approval mismatch, duplicate sub-obligation,
missing or failed negative control, and any forbidden outcome claim.

The conformance form proves package shape, binding, rejection behavior, and
digest determinism with synthetic fixtures only. It is not a Stage 3 execution
and not a real evidence package. A real package is deferred until 3b and 4b
exist, and it must be stored under `docs/evidence/` only after the conformance
form is satisfied. The original obligation remains `INFEASIBLE` until the
composed obligation is independently verified. The evidence package is not a
product claim, and a composed result is never described as a single end-to-end
proof.

No measurements from a Stage 3 run are claimed in this document. The only Stage
2 observation cited is the recorded terminal from
`docs/evidence/serde_ap_enum_drop_elision_diagnostic_2026-12-07.md`.

## 4. Terminal mapping

The terminal mapping is fixed before implementation and does not change any
existing status, exit code, certificate, gate, or public field.

```text
original obligation deterministic exhaustion       -> INFEASIBLE, no verdict
out-of-memory, timeout, or solver failure          -> no verdict, never PASS or FAIL
host memory, wall-clock, scheduler, or OS freeze   -> operational failure, not a semantic trigger
child claim PASS                                   -> child PASS only; parent is not PASS
child claim FAIL                                   -> child FAIL only; parent is not FAIL without composition
child claim UNKNOWN                                -> parent no-verdict
child claim INFEASIBLE                             -> parent no-verdict
child claim invalid, blocked, or unsupported       -> parent no-verdict
same-key-different-content CAS conflict            -> discard and re-execute; no claim
composition unresolved                             -> parent no-verdict
composed verified result                           -> modular verified result, never end-to-end proof
composed refuted result                            -> modular refuted result only with witness coverage
```

The original obligation remains `INFEASIBLE` until the composed obligation is
independently verified. A child claim is never upgraded to a parent `PASS` or
`FAIL`. Phase F is not opened. No automatic retry is authorized, and no
host-memory or wall-clock event may trigger a retry, a larger envelope, or a
decomposition.

## 5. Readiness plan

The prerequisites are ordered. No runner code may be written before all of them
are satisfied and approved.

Current status: prerequisites 1, 2, and 5 are implemented. The Stage 3
identity/evidence alignment slice implements 4a and 3a and a conformance form of
prerequisite 6. The per-experiment 4b, CAS reuse 3b, a real prerequisite 6
evidence package, approval for those later items, and prerequisite 8 remain
deferred.

1. **Closure calculator and verifier.** Implemented in
   `src/core/proof/proof_dependency_closure.nim` with tests in
   `tests/unit/proof_dependency_closure_test.nim`. It computes and verifies the
   closure, inclusion and exclusion grounds, and F1 through F5 fail-closed
   behavior. This is the first prerequisite because every later stage depends on
   exact closure coverage.
2. **Parent-claim composition rule.** Implemented in
   `src/core/trusted/parent_claim_composition.nim` with tests in
   `tests/unit/parent_claim_composition_test.nim`. It enforces exact coverage,
   no missing or overlapping child, valid child evidence, no certificate or
   status input, no `PASS` or `FAIL` upgrade, conflict and no-verdict
   propagation, and a canonical parent evidence identity.
3. **CAS integration.** This prerequisite is split:
   - **3a execution-configuration binding.** Bind the schema identity, schema
     record digest, property identity, sub-obligation identity, and composition
     role into the existing `executionConfigDigest` slot, with validated
     lowercase hex inputs and sensitivity tests. 3a does not read or write CAS.
   - **3b CAS reuse integration.** Integrate the fingerprint and CAS with the
     closure and schema identities, define reuse eligibility and conflict
     handling, and prove that no stale or cross-schema reuse is possible, with
     tests. 3b is deferred until 4b is approved.
4. **Schema registry and preregistration.** This prerequisite is split:
   - **4a family schema identity.** Add a stable schema ID, canonical family
     schema record, SHA-256 record digest, and a one-entry lookup interface.
     `lookupStage3SchemaRecord` is the stable seam; a later 4b external registry
     may replace its implementation without changing 3a callers.
   - **4b per-experiment preregistration.** Add the registry/preregistration
     record, owner-fixed envelope and bounds, atomic predicate, composition
     obligation, negative-control execution, and owner review. 4b is deferred
     and remains owner-gated.
5. **Terminal mapping.** Implemented in
   `src/core/trusted/stage3_terminal_mapping.nim` with tests in
   `tests/unit/stage3_terminal_mapping_test.nim`. It fixes the mapping in section
   4 as a normative input to the runner, with tests that no status conversion
   and no host-triggered retry is possible.
6. **Acceptance and evidence procedure.** This prerequisite is split:
   - **6 conformance.** Define and test the evidence package schema, replay and
     negative-control conformance, artifact identity separation, and review
     procedure using synthetic fixtures. The conformance result records
     `stage3Executed=false`, `originalObligation=INFEASIBLE`,
     `ciCoverage=none`, `casWrite=false`, and `runner=false`.
   - **6 real evidence.** Produce an actual Stage 3 evidence package only after
     3b and 4b exist.
7. **Owner approval and product-contract amendment.** The human architect must
   approve the Stage 3 boundary, modular-result vocabulary, and non-goals, and
   commit the PRODUCT_CONTRACT amendment before implementation. The §1f
   amendment authorizes prerequisite 5. The §1g amendment authorizes 4a, 3a,
   and 6 conformance only. Later 4b, 3b, real 6, and 8 require separate scoped
   approval.
8. **Runner implementation.** Deferred. Only after all preceding gates are
   satisfied, implement the runner as a new execution boundary and TCB expansion
   under the change invariant protocol, with no gate bypass and with landing
   through the GitHub merge queue.

The current coverage matrix matters for this plan. The G2 unit target and the G1
invariant-mutation target are local-only, the G7-full producer is CI-covered,
and the canonical local `make verify-contract` entrypoint is not executed by any
tracked CI workflow. A green local run of a local-only target is developer
evidence, not a merge-admission signal. Stage 3 must therefore record its
verification authority explicitly: no Stage 3 test may claim CI coverage that
the workflow does not execute, and any new CI wiring is a separate,
owner-approved change that is outside this document.

Required tests and invariants:

- closure: exact membership, deterministic replay, inclusion and exclusion
  grounds, and F1 through F5;
- claim composition: exact coverage, no missing or overlapping child, no
  certificate or status input, no `PASS` or `FAIL` upgrade, conflict and
  no-verdict propagation, and parent evidence identity;
- CAS: exact hit, pending and superseded miss, authoritative and
  soundness-certified hit, same-key-different-content conflict, corrupted content
  miss, stale toolchain miss, cross-schema rejection, and no timestamp in the
  key;
- schema: registry identity and digest, preregistration order, fixed envelope,
  no semantic drift, and no-op split rejection;
- terminal: no status conversion, separation of operational failure from
  semantic trigger, no automatic retry, and Phase F closed; and
- negative controls: mutation failure, same-input replay pass, no-op split
  rejection, and status-conversion attempt failure.

Explicit non-goals:

- no universal automatic decomposer;
- no runner implementation in this pull request;
- no change to `claim` authority semantics, status, exit code, certificate,
  gate, or public field;
- no CI or runtime integration;
- no subject modification, dependency patch, stub, or source weakening;
- no host-memory or wall-clock trigger, and no host-triggered retry;
- no conversion of `INFEASIBLE` to `PASS` or `FAIL`;
- no description of a hybrid or decomposed result as a single end-to-end proof;
- no Phase F; and
- no change to the Stage 2 terminal or the existing evidence records.

Any readiness annotation currently on `main`, if present, is a projection of
the productization readiness policy. It is not a Stage 3 acceptance claim, and
it does not authorize Stage 3 implementation. Stage 3 acceptance requires its
own preregistration, evidence, owner approval, and product-contract amendment.

## 6. Citations and documentation basis

The Kani, CBMC, and Nim documentation was retrieved through the Context7 MCP
service and checked against the official pages. The facts used here are:

- Kani loop unwinding (Context7 library `/model-checking/kani`, "Loops,
  unwinding, and bounds"; rendered official page at
  https://model-checking.github.io/kani/tutorial-loop-unwinding.html): Kani
  cannot handle unbounded loops, and an absent bound produces non-termination
  and no result. An explicit unwind bound is required. A bound that is too low
  produces an unwinding-assertion failure and leaves other properties
  undetermined. A bounded proof is not a general proof of unbounded behavior.
- CBMC unwinding (Context7 library `/diffblue/cbmc`; official page at
  https://github.com/diffblue/cbmc/blob/develop/doc/cprover-manual/cbmc-unwinding.md):
  the `--unwind` option limits loop unwinding, `--depth` limits executed
  instructions, and `--unwinding-assertions` checks that the bound covers all
  paths. Without unwinding assertions, or when using `--depth`, CBMC does not
  prove the program correct. A too-small bound can miss bugs. An exhausted
  resource or solver failure produces no property status and is not a property
  violation.
- Nim include (Context7 library `/nim-lang/nim`, "Include statement"; official
  page at https://github.com/nim-lang/nim/blob/devel/doc/manual.md): `include`
  is textual inclusion of a file, not module import. The compiler opens the
  named file at compile time, so a missing include target is a compile-time
  failure.

Repository sources used in this document:

- `docs/spec/proof_dependency_closure.md` for the closure rules and F1 through
  F5;
- `docs/spec/proof_resource_exhaustion_contract.md` for the escalation
  procedure, split schema, property-directed reduction, reuse, and non-goals;
- `docs/spec/workunit_fingerprint_cas_contract.md` and
  `src/verification/canonical_cache.nim` for the fingerprint and CAS contract;
- `src/core/trusted/claim_authority.nim` for the single-claim authority;
- `docs/agents/architecture.md` section 1.1 for the EXPANSION boundary;
- `docs/spec/verify_contract_coverage_matrix.md` for the current CI and local
  coverage;
- `docs/spec/formal_witness_lane_contract.md` and
  `docs/spec/serde_ap_enum_drop_elision_diagnostic.md` for the Stage 2 lane and
  preregistration; and
- `docs/evidence/proof_resource_exhaustion_acceptance_2026-12-07.md`,
  `docs/evidence/serde_json_ap_enum_formal_witness_2026-12-07.md`,
  `docs/evidence/serde_ap_enum_drop_elision_diagnostic_2026-12-07.md`, and
  `docs/evidence/serde_ap_enum_drop_elision_canonical_acceptance_2026-12-07.md`
  for the Stage 1 and Stage 2 acceptance records.

## 7. Change log

- 2026-12-08: Recorded prerequisites 1, 2, and 5 as implemented; split
  prerequisite 3 into 3a/3b and prerequisite 4 into 4a/4b; implemented 4a, 3a,
  and the conformance form of 6; kept 4b, 3b, real 6 evidence, and 8 deferred.
  No Stage 3 run, no Stage 3 acceptance, and no end-to-end proof claim.
- 2026-12-07: Initial proposed Stage 3 EXPANSION contract and readiness plan.
  Documentation only; no implementation, no proof, no acceptance claim.