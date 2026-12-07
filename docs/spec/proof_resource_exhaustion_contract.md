# Proof Resource-Exhaustion Escalation Contract

Status: normative contract, adopted 2026-12-07.
Scope: formal-verification obligations executed under a deterministic resource
envelope.
Related SSOT: `proof_dependency_closure.md` (closure and exclusion ground),
`proof_budget_spec.md` (gas versus wall-clock), `workunit_fingerprint_cas_contract.md`
(incremental reuse), `formal_witness_lane_contract.md` (closed lane precedent),
`change_governance_contract.md` (change class and authority).
AGENTS.md references: §0.2 (static-first), §0.5 (documentation-first), §0.9
(anti-theater), §0.12 (product contract), §2.2 (discovery is not authority),
§2.6 (change invariant), §4 (GUARDIAN).

## 1. Purpose

Define what an agent may do when a formal obligation exhausts a deterministic
resource envelope, without converting exhaustion into a verdict. This contract
authorizes a bounded, schema-driven escalation procedure. It does not authorize
a universal automatic decomposer.

## 2. Definitions

- **Deterministic resource exhaustion**: a gas limit (`pbvGasExhausted`) or a
  fixed, recorded resource limit (for example `RLIMIT_AS`) reached before a
  property verdict.
- **Operational exhaustion**: host memory pressure, wall-clock timeout,
  scheduler variance, or OS freeze. This is not a semantic trigger.
- **Split schema**: a finite, preregistered set of rules that maps one
  obligation to zero or more sub-obligations plus a composition/refinement
  obligation.
- **Property-directed reduction**: a transformation that removes or isolates
  program parts outside the cone of influence of the property, with a recorded
  exclusion ground.
- **Atomic**: no split-schema rule applies, or the declared well-founded
  measure is at its minimum. Atomic is relative to the schema, not absolute.
- **Incremental reuse**: reuse of a previously verified result keyed by the
  canonical fingerprint, only after human promotion and
  `soundnessCertified == true`.
- **No-verdict**: `INFEASIBLE` or `UNKNOWN`. Never `PASS`, `FAIL`, or
  "no contradiction".

## 3. Invariants

- **R1 No status conversion.** The original obligation remains `INFEASIBLE`
  until the composed obligation is independently verified. A leaf `PASS` is not
  an original `PASS`.
- **R2 Deterministic trigger only.** Operational exhaustion is not a trigger.
- **R3 Preregistration.** The split schema, well-founded measure, atomic
  predicate, composition rule, bounds, and negative controls are recorded
  before execution.
- **R4 Sound composition.** The composition/refinement obligation must be
  machine-checked, or, for a refutation, a recorded witness-coverage argument.
  Exact closure coverage is required (`proof_dependency_closure.md` §5–6). No
  missing dependency, no unproven lemma, no stub, no source edit, and no
  weakening.
- **R5 Property-directed reduction.** Removal requires an exclusion ground.
  Literal non-reachability is preferred. Semantic non-interference must be
  stated, independently reviewable, and fail closed when uncertain.
- **R6 Sound incremental reuse.** Exact
  `CanonicalExecutionBundleFingerprint` plus `ExecutionContract` match.
  Same-key-different-content is a `CONFLICT`. Human promotion plus
  `soundnessCertified == true` is required. Cache is not evidence.
- **R7 Evidence.** Record the original `INFEASIBLE`, the trigger, the schema,
  the decomposition tree, sub-obligation IDs, the composition check, toolchain
  identities, commands, hashes, negative controls, and replay.
- **R8 Honest labeling.** A decomposed result is a decomposed or modular
  result, never a single end-to-end proof.
- **R9 Fail closed.** Missing composition, uncertain exclusion, stale evidence,
  or identity mismatch produces no verdict.
- **R10 Human authority.** A new split schema, a change to the obligation
  boundary, or a change to the claim requires human architect approval.
  Discovery is not authority.
- **R11 Anti-theater.** Negative controls: a mutation must fail, a same-input
  replay must pass, a no-op split must be rejected, and a status-conversion
  attempt must fail. Any remaining gap is registered, not patched silently.

## 4. Escalation procedure

1. Run the original obligation under the preregistered envelope.
2. If a verdict is produced, record it; do not escalate.
3. If deterministic exhaustion occurs, record it as `INFEASIBLE` and apply the
   preregistered split schema.
4. For each sub-obligation, check the cache. Reuse only an authoritative,
   `soundnessCertified` entry with an exact fingerprint match. Otherwise run
   the sub-obligation.
5. Recurse only if the declared measure strictly decreases. If no rule applies
   or the measure is at its minimum, the leaf is atomic. An atomic leaf that
   exhausts is `INFEASIBLE`.
6. Check composition/refinement. If it passes and all required leaves pass, the
   composed result may be recorded as `VERIFIED`. For a refutation, a covered
   refuted leaf may be recorded as `REFUTED`.
7. If composition is unresolved, or any required leaf is `INFEASIBLE`, the
   original remains `INFEASIBLE`.
8. Stop at the preregistered maximum depth, node count, or gas. A bound hit is
   `INFEASIBLE`.

## 5. Property insensitivity and its boundary

A harness-level reduction may replace the implicit drop of a local binding
with `core::mem::forget` or `ManuallyDrop` only when all of the following hold:

- the property is a pure predicate of the binding's immediate value (for a
  `Result`, its discriminant);
- the predicate is evaluated before the drop point;
- the binding is not used after the predicate and no reference to it escapes;
- the dropped value is not observable by the property or by later code.

Under these conditions the reduction is property-preserving for that predicate:
the assertion sees the same value before the drop, and the skipped drop cannot
retroactively change it. The reduction leaks the binding's owned resources and
removes its drop glue from the checked surface. It is therefore valid only for
a return-value/refutation property.

It is **not** valid for memory safety, use-after-free, leak, liveness, or any
property that observes the drop or the resource lifecycle. It is **not** valid
for an internal drop owned by the subject or a dependency. Those require a
model contract that explicitly downgrades the claim; they are not evidence
about the pinned subject.

## 6. Relationship to the serde_json AP enum lane

The executed B1 harness is deserialization-only with a concrete input:

```rust
let back: Result<E, _> = serde_json::from_str("159.1");
assert!(back.is_err(), "...");
```

The bound-8 OOM is in the internal `Content` drop glue inside `from_str`, before
`back` is bound, not in the harness-owned `Result` drop. Consequently:

- Harness-level drop elision is property-preserving for `back.is_err()` but
  does not remove the OOM. It is a new preregistered diagnostic experiment, not
  an amendment to B1.
- Internal `Content` drop elision requires a dependency patch or stub. It is
  not evidence about the pinned subject and requires a separate model contract.
- If the harness-level diagnostic still exhausts, the harness-reduction axis is
  exhausted and the lane terminal is `INFEASIBLE`. The serde_json Kani
  experiment is then closed at `INFEASIBLE`.
- A larger envelope is a separate preregistered experiment, allowed only with a
  fixed preregistered envelope and a host that meets it. There is no
  host-memory-triggered retry.

## 7. Non-goals

No universal automatic decomposer; no new public report field, status value,
exit code, certificate, gate, or state field; no CI or runtime integration; no
subject modification or stubbing; no host-memory or wall-clock trigger; no
conversion of `INFEASIBLE` to `PASS` or `FAIL`; no re-description of a hybrid as
a single end-to-end proof.

## 8. Documentation

- Kani soundness and unwinding:
  https://model-checking.github.io/kani/
- Kani function contracts (experimental):
  https://model-checking.github.io/kani/reference/experimental/contracts.html
- CBMC contracts and replacement:
  https://diffblue.github.io/cbmc/contracts-requires-ensures.html
- `core::mem::forget` and `ManuallyDrop`:
  https://doc.rust-lang.org/core/mem/fn.forget.html
  https://doc.rust-lang.org/core/mem/struct.ManuallyDrop.html

## 9. Adoption

Adopted in-session by the human architect on 2026-12-07. The policy is an
`ARCHITECTURE`/`GOVERNANCE` change under
`docs/spec/change_governance_contract.md`. It does not modify `AGENTS.md`, any
FROZEN path, or the product contract.