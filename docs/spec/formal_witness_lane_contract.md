# Formal-Witness Lane Contract (serde_json arbitrary_precision / untagged enum)

Status: adopted for the Phase A–E slice, 2026-12-07.
Scope: exact-witness formal refutation for `SPEC-SERDE-AP-ENUM`
(`src/de.rs::ParserNumber::visit`, pinned subject `f51fa15a…`).
Related SSOT: `docs/spec/external_replay_claim_contract.md` (replay lane; §8
non-goals), `docs/spec/decision_binding_framework.md`, ADR-0030 (rustc is the
semantic authority), `config/claims/serde_ap_enum_ap.json`.

## 1. Purpose and terminal vocabulary

This lane answers one question: for the exact witness `E::F(159.1f32)`, does the
pinned subject satisfy the universal proposition
`P_ap_enum = (forall x . (= (roundtrip (E::F x)) true))`?

It is a **hybrid**, not an end-to-end formal proof:

- **B1 (formal)**: Kani proves that
  `serde_json::from_str::<E>("159.1")` returns `Err`, on the pinned subject,
  with no source edits and no stubs.
- **B2 (execution)**: the production replay observes
  `serde_json::to_string(&E::F(159.1f32)) == "159.1"` and the direct `f32`
  control succeeds. B2 is execution evidence, not a proof.

Terminal vocabulary and product mapping:

| Lane terminal | Meaning | Mapped state |
|---|---|---|
| `FORMAL_REFUTED` | B1 `SUCCESSFUL` with all unwinding assertions passing, B2 observed, identity/pins valid | `BUG_SUSPECTED` (ceiling; no attribution change) |
| `INCONSISTENT` | B1 `FAILED` on the asserted property, or B1/B2 observations contradict | Escalation only; never "no contradiction" |
| `INFEASIBLE` | Timeout, solver error, unsupported feature, any `UNDETERMINED` check, or identity failure | No verdict; never "no contradiction" |

- "No contradiction" is **not a terminal of this lane**. Reaching it would
  require a positive proof that `from_str` succeeds at the witness (which would
  contradict B2 and force `INCONSISTENT`) or an exhaustive end-to-end proof,
  which is out of scope (§4.2). The replay lane remains the only source of the
  current `BUG_SUSPECTED` state.
- `BUG_FOUND` is unreachable and is not a goal: E1 is absent and the
  requirement record is `recordedDisclaiming`
  (`data/bug_attribution/SPEC-SERDE-AP-ENUM.json:6,39-42`;
  `src/cli/verdict_display.nim:279-285,436-446`).

## 2. Authority and trust boundary

- The subject's semantics are defined by the pinned rustc. Kani/CBMC are
  external instruments, not semantic authorities; this lane produces evidence,
  not a claim, verdict, or report projection.
- No change to `deriveClaim`, the claim authority, the run-verdict authority,
  the display projection, `ax prove`, or any public field/status/exit code.
- `runOutcome.verificationComplete` stays `false`. It is the raw completeness
  projection over units (`src/verification/accounting/run_accounting.nim:464-466`);
  a refuted proposition is an unsatisfied unit. Flipping it to `true` for a
  refutation would corrupt the field's meaning and is forbidden. Phase F
  (operational-state integration) requires a separate product-contract
  amendment; this contract does not authorize it.
- Kani trust assumptions are explicit: bounded unwinding with **all** unwinding
  assertions passing, the exact harness, the exact subject pin, and no
  `--no-unwinding-checks`. Residual instrument unsoundness is not modeled away;
  it is recorded in the evidence.
- The instrument's rustc (`nightly-2026-08-21` for Kani 0.68.0) differs from
  the subject's extraction and execution toolchains. This is recorded as
  instrument identity, not subject authority, and is mitigated by the exact
  witness, the B2 production observation, and the Miri cross-check.

## 3. Tool admission, license, and hermeticity

- Admitted for this lane: Kani `0.68.0` (Apache-2.0 OR MIT), CBMC `6.11.0`
  (BSD-4-Clause), Kissat `4.0.1` (MIT), and Miri shipped with the pinned
  extraction toolchain `nightly-2026-09-17` (`miri 0.1.0 923c95cdf5`).
- **Local execution only.** No vendoring, no redistribution, no commit of tool
  binaries, setup bundles, caches, or license bundles into the repository. The
  tool store lives outside the repository. The BSD-4 advertising clause is not
  triggered because redistribution is prohibited; this local-use posture is
  the license basis. `docs/spec/external_replay_claim_contract.md` §8 requires
  this separate license/hermeticity contract; this document is that contract
  for the formal-witness lane only.
- Acquisition is one-time and recorded by release URL and SHA-256 of the
  downloaded asset. Verification runs offline (`CARGO_NET_OFFLINE=true`; no
  rustup/cargo network); missing tool or digest mismatch is fail-closed.
- No other formal tool is admitted by this contract. Any other tool requires
  its own admission record.

## 4. Preregistered experiment

### 4.1 Subject and witness

Pinned subject: commit `f51fa15a7015c7d02817a46d2db44c899a0016e8`, tree
`a428bd2128316e398abdf3eec298a208833adf3c`, `src/de.rs` SHA-256
`cb55666913c47d86130e7bd48a9c35081ea9a4bb0e2c45ab6429912d905629c5`,
subject `Cargo.lock` SHA-256
`192c7e551ae720b9aea72611d53f37006b0ff38bc54652dd9af13fc5b6cce5a7`.
Probe lock: `experiments/serde-json-contradiction-2026-12/inputs/ap_enum.Cargo.lock`
SHA-256 `c4dc682cd3bdb3dd0112ab5e970cfb74a0c5ac22022b4e6465eef988bf2e74a4`.
Features: `serde/derive` + `serde_json/arbitrary_precision`; no
`float_roundtrip`. Witness: `#[serde(untagged)] enum E { F(f32) }`, input
`"159.1"`.

### 4.2 B1 harness (the only formal obligation)

- A separate Kani-only package depends on the subject by path and reuses the
  pinned probe lock; the subject is never modified.
- One `#[kani::proof]` calls `serde_json::from_str::<E>("159.1")` and asserts
  `is_err()`. No `kani::any()`, no loops in the harness, no private-API access,
  no assumptions that hide the parse path.
- **Harness A (full roundtrip through `to_string` + `from_str`) is not
  attempted.** Serialization enters `zmij`, which contains inline `asm!`,
  SSE2/SSE4.1 intrinsics, raw uninitialized-memory code, and
  `from_utf8_unchecked`; Kani 0.68.0 cannot compile/model those faithfully, and
  `cfg(miri)` or a stub would change the subject. This is an a-priori
  infeasibility recorded in the evidence, not an `INFEASIBLE` measurement of A.
- Consequence: the argument is a pre-registered hybrid. B1 proves the
  deserialization half only; B2 supplies the observed serialization half. No
  artifact of this lane may describe the result as a single end-to-end proof.

### 4.3 B2 observation and Miri cross-check

- B2 is the production replay probe from
  `tools/verification/serde_ap_enum_replay_claim.nim` (embedded probe source
  SHA-256 `9f84e0e707b42f1bc44e7466b07c4f9a23cbdcd2f8685b0f421a8e5facf3a6ef`),
  run against the pinned subject and lock. It observes the serialized `159.1`,
  the failing untagged roundtrip, the failing tagged control, and the
  succeeding direct `f32` control.
- Miri runs the same probe source with the pinned extraction toolchain,
  `MIRIFLAGS=-Zmiri-deterministic-floats`, isolation on, offline. Miri checks
  UB-freedom and execution behavior only; it is not a functional-correctness
  proof. Its serialization path may use the `cfg(miri)` branch, so it does not
  replace the production B2 observation. Two cold runs must be byte-identical;
  an unsupported operation or non-identical rerun makes the Miri axis
  `INFEASIBLE` (it does not invalidate B1).

### 4.4 Unwinding preregistration

Fixed ascending ladder: `8, 16, 32, 64, 128, 256`. Each Kani run forces the
bound explicitly (Kani 0.68.0's default is automatic unwinding). Soundness
requires **all** unwinding assertions to pass. `--no-unwinding-checks` is
forbidden. The first bound with `SUCCESSFUL` and all unwinding assertions
passing is the confirmed bound; no post-hoc bounds are added. If none pass:
`INFEASIBLE`. Expected stable bound: 64 (analytical, from the 49-byte error
suffix scan; not evidence).

### 4.5 Timebox and reruns

60 minutes per Kani run and per Miri run. At most the six ladder runs plus at
most two confirmation runs. The first `SUCCESSFUL` ladder run at bound `B` is
run A; one additional cold run at `B` is run B. A and B must be byte-identical
on the canonical projection. No retries beyond this. A timeout, a differing
projection, or an identity failure is `INFEASIBLE`. Miri: at most two cold
runs; 60 minutes each.

### 4.6 Status classification

Kani 0.68.0 has only `VERIFICATION:- SUCCESSFUL|FAILED` as terminal verdicts;
timeout is reported as `FAILED`, and `UNDETERMINED` is per-check. Therefore
classification uses the log **and** the JSON (when available), never the verdict
alone:

- `SUCCESSFUL`: log `VERIFICATION:- SUCCESSFUL`, JSON status `Success`, no
  `Failed Checks: unwinding assertion`, no `CBMC failed`, no `timed out`, no
  solver/error text.
- `FAILED` on the asserted property (`is_err`) → `INCONSISTENT`.
- `FAILED` only on unwinding assertions → next ladder bound.
- `FAILED` with `CBMC failed`, `timed out`, or a solver error → `INFEASIBLE`.
- `FAILED` on any other check or panic → `INFEASIBLE`.
- Any `UNDETERMINED` check → `INFEASIBLE`.
- Unparsable JSON, tool/identity mismatch, dirty subject, or offline violation
  → fail closed (`INFEASIBLE`/operational failure).

### 4.7 Canonical projection

The compared **semantic projection** contains: subject commit/tree/module/lock
digests; Kani/CBMC/Kissat/rustc identities and binary SHA-256; confirmed bound;
terminal verdict; check names/statuses; harness source SHA-256; and the command
form. Timestamps and absolute paths are normalized out. Raw JSON/log SHA-256
values are recorded for each run but are not part of the compared projection,
because raw logs contain timing lines. Two cold runs must produce identical
semantic-projection bytes.

## 5. Phase boundary (A–E vs F)

- Phase A: this contract (docs only).
- Phase B: acquire and pin the tools outside the repository.
- Phase C: the witness harness and runner.
- Phase D: preregistered runs (B1 ladder + confirmations, B2, Miri).
- Phase E: evidence doc + PR; the lane terminal. Phase E must state
  `formalVerificationComplete=false` and that the replay state is unchanged.
- Phase F is a separate follow-up: operational-state integration requires a
  product-contract amendment and a decision among (1) evidence-only metadata,
  (2) a new bounded-refutation signal, or (3) no change. This contract does not
  authorize Phase F, and no Phase E artifact may claim it.

## 6. Non-goals

No universal claim; no end-to-end formal proof; no new public report field,
status value, exit code, certificate, gate, or state field; no change to the
claim/run-verdict/display authorities; no upstream write; no source
modification or stubbing; no Kani/CBMC/Miri in runtime or CI; no removal or
weakening of the replay lane's terminal.

This non-goal governs this lane and every other lane except the separate,
explicitly selected C3 refutation backend in
`docs/spec/kani_c3_refutation_contract.md` (ADR-0056). That backend is not part
of this lane, is never selected implicitly, and does not promote any Phase E
artifact.

## 7. Documentation (Documentation-First)

- Kani book (soundness, unwinding, status, unstable options):
  https://model-checking.github.io/kani/
- Kani 0.68.0 release and recorded toolchain:
  https://github.com/model-checking/kani/releases/tag/kani-0.68.0
- Miri (UB detection, deterministic floats):
  https://github.com/rust-lang/miri
- CBMC license (BSD-4-Clause, local-use posture):
  https://github.com/diffblue/cbmc/blob/develop/LICENSE
- Replay lane and §8 non-goals:
  `docs/spec/external_replay_claim_contract.md`

Exact CLI flags are recorded from the installed tools' `--help` output in the
Phase E evidence.

## 8. Adoption

Adopted in-session by the human architect on 2026-12-07 (full approval of the
Phase A–E slice). Implementation branch:
`work/serde-ap-enum-formal-witness-2026-12-07`. Any Phase F work requires a
separate amendment; this contract is otherwise closed at Phase E.