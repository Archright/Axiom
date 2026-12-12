# ADR-0058: Cache invalidation recovery and reuse identity (D1–D5)

## Status

**Accepted — 2026-12-12 (scope-limited).** This record fixes the decision shape
and the ADR number for #697. It does not execute the recovery path or change a
gate; landing the implementation still follows the normal PR, required checks,
and merge-queue acceptance.

**Authority.** The binding design source is
`docs/spec/697_cache_recovery_design.md` (ACCEPTED, scope-limited), issue #697
(`DEBT#548`), and issue #672. ADR-0053 is already allocated to
resource-exhaustion escalation and ADR-0057 to N+23 Phase B caller-pin
activation; neither is this decision. This record is the next free number,
**0058**.

**Ratification.** Accepted by wintrover (owner, sole `@Archright/architect`) on
2026-12-12, scope-limited to PR-E1 (`normalizeMaxWorkers` only, with
`proximityScore` classified `UNREACHABLE`/out-of-scope) and a separate PR-E2 CI
epoch cutover. The owner directed PR-E0 (A23 ADR/test/epoch record) to land
first and #1208 to remain a separate post-PR-E task.

## Context

#697 measured a warm-cache/recovery gap: a fresh tree can report VKD `0/18`
while the scoped `axiom-operational-slice` target remains the acceptance
surface. The strict `sourceIdentity` is commit-bound (`docs/spec/strict_completeness_binding.md`
§5.2a), so a new commit invalidates runtime bindings; VKD is not carried by git.
The previous manual recovery was a full campaign.

The design identifies five open decisions:

- **D1** identity scope: keep commit-bound `sourceIdentity` v1 or move to a
  content-scoped v2;
- **D2** recovery surface: extend `ax vkd` with `recover`, or add another
  command;
- **D3** cold-start semantics for VKD;
- **D4** canonical producers for the four CAS inputs;
- **D5** schema version.

## Decision

1. **D1 — keep the commit-bound identity.** Do not weaken the strict binding in
   this slice. Recovery is by re-measurement/re-prove/re-admission, not by
   dropping a component.
2. **D2 — add `ax vkd recover`.** It reuses the `ax vkd sync` prove step, adds
   deterministic `ADMITTED/STALE/MISSING/UNREACHABLE` classification and a
   ledger, and does **not** move the baseline by default. `ax evidence` remains
   the evidence-CAS ledger; `ax prove` keeps its 5-state exit contract.
3. **D3 — cold VKD is `UNMEASURED`, not red.** VKD is target-only
   (`r7.vkdContract.valueIsTargetOnly=true`); the scoped FRESH/exit-0
   `axiom-operational-slice` target is acceptance.
4. **D4 — canonical producers before any reuse wiring.** The three missing CAS
   inputs (`sourceClosureDigest`, `toolchainDigest`, `executionConfigDigest`)
   must have canonical producers. Never substitute `nodeTf`, the measured Lean
   bundle, or the execution-contract digest for them; fail closed while absent.
5. **D5 — keep `completeness-binding-v1` under D1.** A content-scoped v2 is a
   separate, explicitly ratified cutover; never change v1 silently.

The `18~25/40` figure in the historical #672 snapshot is a **raw-kernel
coverage projection**, not VKD. Current live denominators are VKD `18`, raw
kernel `30`, exempt `12`; historical `23/40/17` must not be arithmetic-rewritten.
No baseline movement is authorized by this record.

## Consequences

- PR-E may implement only `ax vkd recover` plus the cold-state declaration and
  must preserve commit-bound identity and the 5-state exit contract.
- The recovery path is bounded by the live VKS; unreachable symbols are
  classified with reasons, not retried indefinitely.
- Reopen D1 only if the architect explicitly decides that docs-only commits must
  not invalidate; that requires v2 and an epoch cutover.
- D4 remains a prerequisite: absent producers fail closed and must not be
  replaced by a lookalike digest.
- This ADR allocates no implementation authority. Landing the code still
  requires the normal PR, required checks, and merge-queue acceptance.

## References

- `docs/spec/697_cache_recovery_design.md`
- `docs/spec/workunit_fingerprint_cas_contract.md`
- `docs/spec/strict_completeness_binding.md` §5.2a
- `docs/spec/verification_density.md`
- Tracking: #697 and #672.
- ADR-0025 (rotation/closure), ADR-0053 (resource exhaustion), ADR-0057 (N+23)
