# ADR-0125: Evidence capsule export as a separate command and A1 closure (D1–D9)

## Status

**Accepted - 2026-12-28.** Part of the P4 Capsule -> Bundle sequence (A1 Core
closure, v0.8.0). It changes the public CLI surface (`ax prove --capsule-out`
removed, `ax cert capsule-export` added), the public `capsule-verify --json`
surface (D7 schema), the capsule evaluation semantics (D3/D4/D5), and the
normative contracts (`evidence_capsule_contract.md` §3.4/§4.4,
`productization_contract.md` §1c, `cert_lifecycle_contracts.md` §12.22/§12.30/
§12.31). It adds no new machine verdict, gate, or proof authority: the capsule
verifier output is a consumer-side verification of the capsule directory and
its evidence recomputation, never a subject verdict.

## Context

The v0.7.x `ax prove --proposals --capsule-out <dir>` path emitted one portable
evidence capsule from the prove process itself on the replay-agreed disproof
path. The A0 audit (pinned SHA `ad9b94127a1dd5f45574e582435307d9ee6c21cd`) and
the A0.5 decision set identified contract gaps against
`evidence_capsule_contract.md` / `productization_contract.md` §1c:

- emission was coupled to the prove process and exit;
- v1 supported only `replay_observation`, but unsupported claim kinds and
  multi-claim capsules were not refused explicitly;
- DC5 listed a Lean-centric toolchain floor even for replay observations that
  make no theorem claim;
- DC6 (reconstructible replay inputs) was satisfied only by digests, with no
  harness source, command, or dependency pins in the capsule;
- DC4 (`policyScope`) bound the proposal and spec digests instead of the actual
  policy and scope file bytes;
- the admission certificate-set producer (`ax cert export`) and capsule
  certificate selection had no recorded relationship;
- `capsule-verify --json` did not expose capsule integrity, claim assessments,
  status, assessment completeness, or the provenance anchor state explicitly.

## Decision

Implement A1 closure as one Core change with the following decisions:

- **D1 — separate command.** `ax prove` no longer accepts `--capsule-out`. On a
  replay-agreed disproof the prove run persists the replay material under the
  state root (`<state>/capsule-replay/<unitKeySha256>.json` plus
  `subject-fingerprint`) as a best-effort sidecar that never enters the report
  schema, never changes the prove exit, and never changes `runOutcome`.
  `ax cert capsule-export --state-file <state> --out <dir> [--proposals <path>]
  [--json]` is the separate follow-up command that consumes the persisted state
  and emits the capsule. Its exit (0/1/2) never touches the prove run.
- **D2 — claim kind scope.** v1 supports exactly one `replay_observation` claim
  on the replay-confirmed disproof path. `direct_proof`, `adopted_model`, and
  multi-claim capsules are refused explicitly by both export and verification.
- **D3 — claim-kind toolchain requirement.** The `replay_observation`
  toolchain requirement is the actual Nim/replay environment that executed the
  observation (`nim` binary sha256 + version, `nimVersion`, `nimHash`,
  `stdlibHash`, `hostPlatform`). Lean / lake / leanchecker (and Z3) are required
  only when a claim makes a Lean theorem assertion.
- **D4 — capsule-relative reconstructible replay inputs.** The capsule carries
  the harness source (`inputs/replay_harness.nim`, role `replay-harness`), the
  effective dependency pins (`inputs/replay-dependencies.json`, role
  `replay-dependencies`), and a capsule-relative replay command template in
  `replayInputs.commands` that references `<capsule-root>/inputs/replay_harness.nim`,
  compiles scratch output under `<capsule-root>/replay`, and is invoked through
  `<nim>`. Producer-local absolute paths and backslashes are refused. Digest-only
  replay inputs are not accepted as sufficient.
- **D5 — `policyScope` actual bytes.** `policyScope.policySha256` and
  `policyScope.scopeSha256` bind the capsule policy (`inputs/policy.json`,
  `config/policy/merge_admission.json` bytes) and effective scope lock
  (`inputs/verification_scope.lock`) file bytes. Proposal/spec digest reuse is
  removed.
- **D6 — single producer and transitional exception.** `ax cert export` remains
  the canonical admission certificate-set producer. v1 `capsule-export` selects
  its single claim-v1 disproof certificate by `(claimId, specificationId)`
  because the constructed carrier symbol differs from the governed proposal
  target symbol; this is an explicit transitional exception with a removal
  trigger (when `ax cert export` supports the claim-v1 disproof row and the
  capsule consumes that exported vault member). No permanent dual producer.
- **D7 — explicit verify JSON.** `capsule-verify --json` emits the closed schema
  `axiom.cert-capsule-verify.v1`
  (`docs/spec/schemas/axiom.cert-capsule-verify.v1.schema.json`, fixtures
  `tests/specs/cert_capsule_verify_{pass,fail}.json`, contract test
  `tests/cli/test_cert_capsule_verify_contract.nim`) with `capsuleIntegrity`,
  `claimAssessments`, `claimStatus`, `assessmentCompleteness`, and
  `provenanceAnchorStatus`, plus the existing `assessments`/`claims` arrays.
- **D8 — provenance stays UNKNOWN.** On the offline path
  `provenanceAuthenticity=UNKNOWN(anchor-missing)` is recorded honestly; the
  verifier never promotes a claim to `PASS` without an external anchor, and
  `claimStatus` remains `UNKNOWN` while provenance is `UNKNOWN`.
- **D9 — version 0.8.0.** Because the change alters public CLI/JSON surfaces,
  evaluation semantics, and normative contracts, the product version is bumped
  to `0.8.0` in `axiom.nimble`, `lakefile.toml`, and
  `config/runtime/axiom.runtime-contract.json`; the generated type registry
  metadata and `config/trusted_checker_closure.json` are regenerated/re-anchored
  in the same change.

## Consequences

- `ax prove --capsule-out` is removed (usage, help, parser surface, and the
  `witnessRequirementProblem` lane-form capsule flag requirement). Operators
  emit capsules with `ax cert capsule-export` after the prove run.
- `ReplayRecord` gains additive `commandTemplate`, `harnessSource`, and
  `depSearchPaths` fields; `replayConfirmedDisproof` returns the record in an
  additive named tuple field.
- Existing capsule fixtures/tests are updated; the v1 capsule gains five
  inventory files (policy, replay dependencies, replay harness, verification
  scope lock; proposal existed) and `policyScope` now binds real policy/scope
  bytes.
- No verdict, gate, proof authority, certificate shape, or journal binding
  changes. Adapter consumption of the capsule is a follow-up (A2) after this
  Core release is published as an immutable v0.8.0 release.
