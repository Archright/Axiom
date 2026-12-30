# ADR-0056: Explicit Kani/CBMC C3 refutation backend with canonical FAIL

## Status

**Accepted — 2026-12-10.** The human Architect (repository owner) explicitly
approved this expansion in-session and granted blanket approval for the
permission-gated implementation. This record does not claim a second reviewer,
a committee, or a signature; it records the Architect's decision under the
honest-executor precedent (`docs/evidence/breakglass_trust_surface_landing_2026-11-19.md:21`).

- **Authority**: the repository's sole Architect (`wintrover`, sole member of
  `@Archright/architect`).
- **Scope**: the explicit `ax prove --backend kani` C3 refutation path for the
  pinned serde_json `1.0.154` documentation claim `SPEC-SERDE-ISF64-AP`.
- **Normative companion**: `docs/spec/kani_c3_refutation_contract.md`.

## 1. Query

The adopted formal-witness contract forbids Kani/CBMC in runtime or CI
(`docs/spec/formal_witness_lane_contract.md` §6), and the Rust subject lane is
bound to `DECISION-0830` with no canonical `runOutcome`
(`src/cli/rust_lane_cli.nim:785-856`). The Architect requires a bounded C3
refutation backend that can be validated locally with `ax prove` and read back
with `ax report --json`. Can that backend exist without creating a second
verdict authority or silently widening the general Rust lane?

## 2. Facts

- The pinned C3 proposition is already adopted: `config/claims/serde_isf64_ap.json`
  (`SPEC-SERDE-ISF64-AP`, `recordedDisclaiming`, `BUG_SUSPECTED`).
- The external Kani evidence is reproducible: `harnesses::c3_documented_iff`
  fails with the exact assertion at `src/lib.rs:41`; `c3_witness_2p64`
  succeeds. The actual Kani `0.68.0` JSON records `cadical` as the solver and
  `rustc 1.100.0-nightly (8925ea358 2026-08-20)`.
- The Kani `0.68.0` default exit code on a verification failure is `1`, but
  `--quiet` returns `0` on the same failure. Exit status alone is not a
  verdict.
- Kani's own installer does not verify the release asset SHA-256; GitHub
  publishes the asset digest. A caller that wants fail-closed acquisition must
  verify the digest before extraction, not after.
- The existing canonical authority is VDA
  (`verification_decision_authority.evaluateRunOutcome`); the run-exit rule is
  `projectRunOutcome`. No second authority is needed or permitted.
- `config/repository_surface.json` registers
  `.github/workflows/axiom-operational-slice.yml` as CONTROLLED (not FROZEN),
  and it is an App trust-surface path. ADR-0054 auto-admits mismatch-only
  changes, but the Architect requires the stricter manual merge lane/owner
  approval for this CI change.

## 3. Decision

1. **Explicit backend only.** Add `--backend kani` as an explicit selection for
   `ax prove --project <cargo-harness>`. The default remains the Charon Rust
   lane. There is no implicit fallback and no auto-detection.
2. **Canonical but bounded.** Only the explicit Kani path emits canonical
   `runOutcome`. It may produce `FAIL` for the exact expected assertion
   counterexample, or `INCONCLUSIVE` for every non-refutation outcome. It may
   never produce `PASS` or a positive certificate.
3. **VDA remains the sole verdict authority.** The Kani lane constructs raw
   canonical accounting (one REQUIRED unit, `failed` row, fresh attempt); VDA
   decides `FAIL`. The lane must not write `runOutcome.verdict` itself.
4. **Charon is untouched.** `DECISION-0830` remains in force for the default
   Rust subject lane. This ADR carves out only the explicit Kani backend; it
   does not amend the default lane's exit contract or its no-`runOutcome`
   posture.
5. **Formal-witness contract boundary.** The no-Kani-in-CI non-goal of
   `docs/spec/formal_witness_lane_contract.md` continues to govern that lane and
   every other lane. This bounded C3 backend is governed by its own contract,
   not by that lane. No Phase E artifact is retroactively promoted.
6. **Local-first and manual CI.** Local WSL2 `ax prove` + `ax report --json` is
   the first acceptance gate. CI placement is a separate follow-up: it must be
   a lane joined by `readiness-verdict`, not a new job inside
   `admission-check` (the VS-0 job universe is pinned), and it must use the
   manual merge lane/owner approval required by the Architect.
7. **Attribution unchanged.** The terminal is the existing
   `BUG_SUSPECTED`/`recordedDisclaiming` claim. This ADR does not create
   `BUG_FOUND`, a universal correctness claim, or an upstream write.

## 4. Consequences

- The product contract gets one explicit Kani exception to the default Rust
  lane's exit contract.
- A new spec, CLI surface, lane module, fixture, and tests are required.
- A Kani run can fail with exit `1`; the parser must still read the JSON/log and
  must not infer failure from exit alone.
- `ax report --json` must read the same persisted canonical state and exit `1`
  for the FAIL outcome.
- Readiness does not flip: Rust trust-boundary rows remain `exists:false`;
  adding a Kani row is a separate human-approved registry change.
- CI changes are not part of the local acceptance and must not be mixed into it.

## 5. Non-goals

- No general Rust support, no positive Kani proof, no Kani in the default
  Charon lane, no Kani in the existing formal-witness lane.
- No change to `AGENTS.md`, `src/gate/runners/import_encapsulation_gate.nim`, or
  the `config.nims` importEncapsulation block.
- No new required check count, no admission-check job-universe change, no CI
  epoch bypass.
- No certificate minting, no `BUG_FOUND`, no upstream write.

## 6. Implementation note (2026-12-11)

The Architect approved the CI follow-up and the trusted-checker closure update
in `docs/evidence/kani_c3_authority_approval_2026-12-11.md`. Local acceptance
and CI evidence remain separate; the bounded C3 lane, its terminal, and the
readiness non-flip are unchanged.

## 7. Amendment note (2026-12-31)

Decision 4's "no-`runOutcome` posture" of the default Charon lane is superseded
in one respect: the engine (`persistRustLaneCanonicalState`,
`src/cli/axiom_engine.nim`) now persists canonical proof state for in-contract
default-lane runs (`$AXIOM_STATE_DIR/logs/ax_proof_state.json`), projecting the
lane report's `targets[]` rows into canonical run accounting and letting VDA
decide `runOutcome` (`evaluateRunOutcome`; verified-only → `PASS`, `failed` →
`FAIL`, `unknown`/`error` → `INCONCLUSIVE`), as specified in
`docs/spec/ci_result_contract.md` §3.9. The lane module itself still does not
write `runOutcome.verdict`, and `DECISION-0830` (`axiom.rust-lane.exit.v1`)
remains the prove exit contract; the persisted `runOutcome` agrees with it.
This ADR's Kani decision (explicit `--backend kani` only, `FAIL`/`INCONCLUSIVE`
only, never `PASS`, VDA as sole authority) is unchanged.