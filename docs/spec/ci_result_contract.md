# Canonical CI Result Contract — external-subject CI contract (P1/P2/P5)

> **Status**: Normative contract (v1, 2026-12-25). Defines the minimal,
> machine-readable CI contract by which an external customer repository's CI
> (for example GitHub Actions) can execute Axiom against a checkout and consume
> one official result document.
>
> **Authority**: Axiom Core is the sole authority for Subject → Verification →
> Verdict → Result. The CI adapter (workflow, action, reporter) only consumes
> the completed contract below; it never re-derives a verdict, never treats
> telemetry as a verdict, and never lends the Axiom repository's own trust
> state to the customer checkout.
>
> **Related**: [productization_contract.md](./productization_contract.md)
> (§7/§10), [byo_agent_proposition_contract.md](./byo_agent_proposition_contract.md)
> (proposals schema v2), [execution_accounting_contract.md](./execution_accounting_contract.md)
> (§15.3/§17), [subject_binding_contract.md](./subject_binding_contract.md)
> (declared `axiom.subject-binding.v1` — a different, declared-only record),
> [evidence_axes_contract.md](./evidence_axes_contract.md) (state-only
> `evidence-axes-v1` projection), [canonical_run_binding_contract.md](./canonical_run_binding_contract.md)
> (run-level frozen binding chain, contract-only),
> [r7_cli_outcome_contract.md](../design/r7_cli_outcome_contract.md).

---

## 1. Scope and non-goals

### 1.1 What this contract adds

1. **P1 — Execution-time subject binding** (`ax prove --proposals ... --project
   ... --subject-binding execution-bound`, explicit opt-in): Core directly
   measures the checkout's Git identity (repository, commit, tree) and binds the
   run to the measured identity, instead of trusting the propositions document's
   declared `subject.repository` / `subject.commit` claims.
2. **P2 — Canonical CI result** (`ax report --ci-result`, schema
   `axiom.ci-result.v1`): one machine-readable projection of the persisted
   canonical proof state, consumable without an Axiom repository root, without
   `.axiom_root`, without the TrustCommit journal and without VKD metrics.
3. **P5 — Public JSON Schema + this contract**: versioning rules, required and
   optional fields with producer/authority, backward-compatibility rules,
   unknown-schema-version fail-closed, and fixture-driven contract tests
   (`docs/spec/schemas/axiom.ci-result.v1.schema.json`, `tests/cli/test_ci_result_contract.nim`).
4. **P6 — Optional Core-resolved diagnostics** (`diagnostics`, schema id
   `axiom.ci-diagnostics.v1`, §3.8): a non-authority, optional additive field of
   `axiom.ci-result.v1` carrying per-unit diagnostic semantics and source
   locations resolved by Core from the measured subject checkout bytes. It never
   changes `runOutcome`, `exit` or `subjectStatus`; rendering workflow
   annotations remains an adapter concern.

### 1.2 Explicit non-goals

- No new Verdict vocabulary, Assurance Grade, gate, exit-code meaning, evidence
  bundle format/replay distribution, GitHub App, Checks API publisher or
  dashboard. Optional Core-resolved diagnostics (§3.8) are data only: they add
  no verdict, gate or exit-code meaning and never modify `runOutcome`. Source
  annotation rendering (for example GitHub workflow commands) is an adapter
  concern, not a Core surface. `BUG_FOUND` / `BUG_SUSPECTED` / `UNKNOWN` display
  labels and `INCAPABLE` capability rollups are NOT machine verdicts and are
  never reinterpreted here.
- No change to existing `ax prove` / `ax report` behavior, exit codes or the
  static schema v2 declared-pin contract. Without the explicit opt-in, a
  propositions run is byte-for-byte the existing contract.
- No new `Setup Axiom toolchain` exposure: the internal
  `.github/actions/setup-axiom-toolchain` action is Axiom-internal and is not a
  customer surface.

### 1.3 Pre-existing contracts and recorded discrepancies

This contract is additive. Where the pre-existing documents disagree with each
other or with the implementation, the discrepancy is recorded here and the
existing behavior is preserved unless this contract explicitly opts in:

| # | Discrepancy (observed 2026-12-25) | Resolution here |
|---|---|---|
| D1 | `byo_agent_proposition_contract.md` §10 lists "Lean 4.29+" while `lean-toolchain` / the internal toolchain pins Lean `v4.33.0`. | The runtime contract (Phase B) is the normative record of exact versions; §10 prose is legacy. |
| D2 | `byo_agent_proposition_contract.md` §2 describes claim-form v1 as `INCAPABLE` only, while §14 defines the claim IR v2 evaluation path. | Unchanged; P2 projects `claimOutputs` verbatim from the state document. |
| D3 | `productization_contract.md` §7 lists report flags as `--json`, `--state-file`, `--canonical-digest`, `resilience` and records unknown report options as silently ignored. | `--ci-result` is a new, closed-vocabulary report mode (unknown options under `--ci-result` fail closed as INVALID_INPUT). Other report modes keep their existing behavior. |
| D4 | `byo_agent_proposition_contract.md` §15 already defines a **declared** `axiom.subject-binding.v1` record. | P1's measured binding uses a distinct schema id `axiom.ci-subject-binding.v1`; no collision, and the declared §15 record is untouched. |
| D5 | The canonical proof-state `runSubject` (`axiom.run-subject.v1`) carries commit/tree only, no repository. | P1's `subjectBinding.measured` adds the measured repository identity beside commit/tree; `runSubject` stays unchanged. |
| D6 | `byo_agent_proposition_contract.md` accepts a declared `propositions[].source_location` ({file,line}); intake (`proposition_intake.nim`) validates shape only and never resolves it. | Declared `source_location` stays intake metadata and is never promoted to a resolved location. P6 Core-resolved locations (§3.8) come exclusively from the measured subject checkout bytes, bound to the recorded module digest. |

---

## 2. P1 — Execution-time Subject Binding

### 2.1 Opt-in mode

- Selector: `--subject-binding execution-bound` on `ax prove` (or
  `AXIOM_SUBJECT_BINDING=execution-bound` when the flag is absent). If both are
  set and differ → `SUBJECT_BINDING_CONFLICT` (INVALID_INPUT, exit 3).
- Default (absent) is `static`: the existing schema v2 contract — the document's
  `subject.repository` / `subject.commit` claims are accepted as recorded
  (`AXIOM_SUBJECT_REPOSITORY` / `AXIOM_SUBJECT_COMMIT` cross-check unchanged).
  The static contract is **not weakened**.
- `execution-bound` requires `--proposals` (or `--spec`) and `--project <dir>`
  (fail-closed `SUBJECT_BINDING_UNAVAILABLE` otherwise).

### 2.2 Measurement (Core-owned, fail-closed)

Core measures the `--project` checkout itself before any overlay is installed
or any claim is evaluated (`captureExecutionBoundSubjectIdentity`):

| Component | Measurement | Failure (all exit 3, fail-closed) |
|---|---|---|
| worktree top level | `git rev-parse --show-toplevel` equals the `--project` root | `SUBJECT_BINDING_UNMEASURABLE` |
| cleanliness | `git status --porcelain --untracked-files=no` is empty | `SUBJECT_BINDING_UNMEASURABLE` (`captureRunSubject` dirty tracked worktree) |
| commit | `git rev-parse HEAD` (40-hex) | `SUBJECT_BINDING_UNMEASURABLE` |
| tree | `git rev-parse HEAD^{tree}` (40-hex) | `SUBJECT_BINDING_UNMEASURABLE` |
| repository | `git remote get-url origin` normalized to `<owner>/<repo>` | `SUBJECT_BINDING_UNMEASURABLE` |
| repository agreement | measured slug equals the declared `subject.repository` (case-insensitive) | `SUBJECT_MISMATCH` |
| commit agreement | declared `subject.commit` equals the measured commit, or is an ancestor of it (`git merge-base --is-ancestor`) | `SUBJECT_MISMATCH` |

- **Declared claim is never overwritten.** The propositions document's
  `subject.repository` / `subject.commit` are preserved verbatim in
  `subjectBinding.declared`; the measured identity is recorded separately in
  `subjectBinding.measured`. Intake still cross-checks env claims against the
  document first (`SUBJECT_MISMATCH` on disagreement).
- **PR head / merge_group.** A declared commit may be the PR head commit while
  the checkout is the merge commit (or a `merge_group` commit): the ancestor
  check produces `claimRelation: "ancestor"` and the run binds to the measured
  commit. A declared commit that is neither equal nor an ancestor (absent from
  the checkout's history, or unrelated) fails closed. If the checkout changes
  between intake and the proof pipeline (measured `runSubject` commit/tree no
  longer equals the bound identity) the run fails closed before prepare.
- **Repository identity normalization.** Accepted remote forms:
  `https://host/owner/repo(.git)`, `http(s)`, `ssh://git@host/owner/repo(.git)`,
  `git://host/owner/repo(.git)`, scp-like `git@host:owner/repo(.git)`.
  Local paths and `file://` URLs are rejected (not a repository identity).
- **Emitted state provenance** (`subjectBinding`, schema
  `axiom.ci-subject-binding.v1`, persisted at the proof-state document root):
  `mode` (`static|execution-bound`), `enforcement`
  (`execution-bound|declared-claim`), `claimsBoundToMeasurement`,
  `claimRelation` (`exact|ancestor`; static: `exact|different|unmeasured`),
  `declared.{repository,commit}`, `measured.{repository,commit,tree}` (null
  when unmeasured).
- **Overlay / pin rebinding (execution-bound only).** Runtime overlays installed
  under `$AXIOM_STATE_DIR/specs/` re-bind `subject.repository` to the measured
  repository and re-bind an **existing** `subject.commit` / `adoption.subject.commit`
  pin to the measured commit (so the existing display scope classification
  `classifySubjectScope` and `probeSubjectIdentity` bind to the measured
  checkout). `blobSha256` pins are never rewritten: the existing engine pin
  verification compares them against the measured worktree module bytes and
  fails closed on mismatch. Overlays without a commit pin are unchanged.
- **Claim outputs** (claim IR v2) carry the effective measured
  `subjectRepository` / `subjectCommit` in execution-bound mode; static mode
  keeps the declared claim.
- **Zero-footprint.** All writes stay under `AXIOM_STATE_DIR`; the subject
  tree is never modified. `--project` requires `AXIOM_STATE_DIR`.
- **Determinism.** The binding record contains no timestamps or absolute paths.

### 2.3 Public interface for the adapter

```
ax prove --proposals <file> --project <checkout> --subject-binding execution-bound \
  [--subject <owner/repo>@<commit>] [--witness] --fresh
```

Environment: `AXIOM_STATE_DIR` (required), `AXIOM_ROOT` (Axiom installation
root, resolved from the binary anchor when unset), optional
`AXIOM_SUBJECT_BINDING`. Exit codes are unchanged (`0` PASS, `1` non-PASS,
`2` internal/persist error, `3` invalid input / binding refusal).

---

## 3. P2 — Canonical CI Result (`axiom.ci-result.v1`)

### 3.1 Surface

```
ax report --ci-result [--state-file <path>] [--subject-root <dir>]
```

- Dispatched before the VKD/TrustCommit path: it does **not** read
  `.axiom_root`, the TrustCommit journal or `getCanonicalVkdMetrics`, and it
  never treats the customer checkout as an Axiom repository root.
- `--state-file` overrides the default state path (otherwise resolved by
  `resolveAxStatePath`: `AXIOM_STATE_DIR/logs/ax_proof_state.json` etc.).
- `--subject-root <dir>` is the checkout root whose CURRENT identity is
  re-measured for the read-path comparison (the CI checkout of the job that
  reads the result). Without it, no current identity can be measured and a
  recorded PASS is demoted to INCONCLUSIVE by the Verdict Authority (see §3.4).
- Options under `--ci-result` are closed: any unknown option, a missing value
  or a duplicate option is `INVALID_INPUT` (exit 3). `--json` is accepted and
  inert (the output is always JSON).
- Output: one pretty-printed JSON document on stdout. No other stdout lines.
  The document is emitted on exit 0 and exit 1; on exit 3 the CLI reports the
  error on stderr and emits no result document.

### 3.2 Exit semantics (unchanged core rules)

| Exit | Meaning | Source |
|---|---|---|
| `0` | Canonical `runOutcome.verdict == PASS` and `gateVerdict == PASS` (after read-path identity re-validation and subject re-binding) | `projectRunOutcome` → `OutcomeContinue` |
| `1` | Verification claim not established: `FAIL` / `BLOCKED` / `INCONCLUSIVE`, or a missing/malformed/contradicting verdict block | `projectRunOutcome` → `OutcomeBlock` / `OutcomeUnresolved` |
| `3` | Result lookup / contract failure: state file missing or unparseable, `schemaVersion != axiom.report.v1`, missing `runOutcome`/`executionIdentity`/`canonicalRunDigest`, unmeasurable Axiom binary identity, unknown `--ci-result` option, non-existent `--subject-root` | CLI boundary (`INVALID_INPUT`) |

Exit 1 (verification result) and exit 3 (result lookup failure) are distinct:
a consumer must never treat exit 3 as a verification verdict. `summary` counts
are never read for the exit or the verdict.

### 3.3 Consumed canonical state (authority chain)

`buildCiResultDocument` (`src/verification/report_engine.nim`) is a pure
projection of the persisted proof state after:

1. `loadReportProofState(stateFilePath, subjectRoot)` — read-time execution
   identity re-validation (§15.3) and restored-state verdict re-decision
   (`evaluateRestoredStateRunOutcome`, VDA §17.1). A stale/foreign identity
   demotes REUSED/candidate units and the PASS branch (never FAIL).
2. `attachRunSubjectStatus(stateJson, subjectRoot)` — current checkout
   commit/tree vs the recorded `runSubject`.
3. `applyRestoredStateSubjectBinding(stateJson, subjectBound)` — VDA §17.2: a
   subject-unbound state's PASS is demoted to INCONCLUSIVE.

The `runOutcome` block (`verdict`, `basis`, `evidenceClass`, `gateVerdict`,
completeness booleans, `reuseConditions`, optional `readTimeRevalidation`) is
copied verbatim from the VDA-decided state block. No field is recomputed. The
`exit` block is the single `projectRunOutcome` adapter. Claim-form
`claimOutputs` ride the state/CI document beside `display`; their accounting
units (`claim:<propositionId>`) and the claim-path evidence predicates
(`docs/spec/execution_accounting_contract.md` §15.2/§17.3) decide the claim
run's verdict/evidenceClass.

### 3.4 Document layout (normative; JSON Schema in `docs/spec/schemas/axiom.ci-result.v1.schema.json`)

Top-level keys (all required unless marked optional):

| Field | Type | Producer | Authority | Notes |
|---|---|---|---|---|
| `schemaVersion` | string const `axiom.ci-result.v1` | `src/core/utils/constants.nim` (`ciResultSchemaVersion`) | contract | Consumers MUST reject any other value (fail-closed). |
| `producer.name` | string const `ax` | CLI | contract | producer identity |
| `producer.axiomVersion` | string `X.Y.Z` | `core/release/version_derive` (`axiom.nimble` static read) | Axiom version SSOT | |
| `producer.binarySha256` | 64-hex | `measuredBinaryDigest(getAppFilename())` | measured binary content | lookup fails closed (exit 3) if unmeasurable |
| `state.schemaVersion` | string const `axiom.report.v1` | canonical proof state | report contract | |
| `state.canonicalRunDigest` | 64-hex | `canonicalRunDigest(runResult)` | CanonicalRunResult | excludes subject/proposals/identity by construction |
| `subject.repository` | string \| null | measured checkout repository (`subjectBinding.measured.repository`); null when unmeasured | Core measurement | |
| `subject.commit` | string 40-hex \| null | measured commit (`subjectBinding.measured.commit` or `runSubject.commit`) | Core measurement | |
| `subject.tree` | string 40-hex \| null | measured tree | Core measurement | |
| `subject.declared.repository` | string \| null | propositions document claim (verbatim, never overwritten) | propositions document | |
| `subject.declared.commit` | string \| null | propositions document claim | propositions document | |
| `subject.bindingMode` | `"static"` \| `"execution-bound"` \| null | `subjectBinding.mode` | P1 record | null for non-propositions runs |
| `subject.subjectBinding` | object \| null | proof-state `subjectBinding` record (`axiom.ci-subject-binding.v1`) | P1 record | |
| `subject.proposals` | object \| null | proof-state `proposals` metadata (`axiom.proposals-meta.v1`) | propositions intake | see §3.5 |
| `proposals` | object (optional) | same `axiom.proposals-meta.v1` record | propositions intake | present when the state came from `--proposals`/`--spec` |
| `runOutcome.verdict` | enum `PASS\|FAIL\|BLOCKED\|INCONCLUSIVE` | VDA (`verification_decision_authority`) | **sole verdict authority** | copied verbatim |
| `runOutcome.basis` | enum `PROVEN\|REUSED\|NO_OBLIGATION\|DISPROVED\|SPEC_INJECTION\|NONE` | VDA | sole verdict authority | PASS → `PROVEN`/`REUSED`/`NO_OBLIGATION`; FAIL → `DISPROVED` only when every failing unit's evidence is established under its evidence class (lane: replay-confirmed `machineEstablished=true`, rowStatus `failed`, claimOutcome `clDisproved`, complete quartet; claim: complete solver model + `solverStatus=sat` + solver-only replayWitness), `SPEC_INJECTION` when a differential control carrier was SAT (the indictment is the spec injection, not the subject — `adopted_model_observation_contract` §2.6 criterion 6, §4 row 3), else `NONE` (e.g. `cvUnresolved`/unreplayable/incomplete claim model); BLOCKED/INCONCLUSIVE → `NONE` |
| `runOutcome.evidenceClass` | enum `none\|fresh-verification\|replay-confirmed\|solver-model\|solver-proof\|mixed` | VDA | sole verdict authority | evidence class establishing the basis: `none` for FAIL-NONE/SPEC_INJECTION/REUSED/NO_OBLIGATION/BLOCKED/INCONCLUSIVE; `fresh-verification` lane PASS PROVEN; `replay-confirmed` lane FAIL DISPROVED; `solver-model` claim PATH FAIL DISPROVED (solver-only, no replay pretense); `solver-proof` claim PASS PROVEN; `mixed` only when every contributing unit is established across classes |
| `runOutcome.differential` | optional enum `control-unsat\|control-sat\|defect-sat/control-unsat\|defect-sat/control-unobserved` | VDA (recorded by the engine) | absent when no differential lane ran; `control-sat` pairs with verdict `FAIL` and basis `SPEC_INJECTION`; `defect-sat/control-unsat` vs `defect-sat/control-unobserved` distinguishes a replay-confirmed disproof with the control observed UNSAT from one where the control was not observed |
| `runOutcome.gateVerdict` | enum `PASS\|FAIL` | `gateVerdictProjection` | VDA projection | PASS iff verdict PASS |
| `runOutcome.planComplete` / `executionComplete` / `verificationComplete` | boolean | `runAccounting` raw completeness | accounting projection | raw completeness projections re-derived from the persisted unit rows; `verificationComplete` is `false` whenever `pendingCount > 0`, `passedUnsealedCount > 0`, `contestedCount > 0`, `unsatisfiedCount > 0` or `unresolvedDecisionCount > 0` (`execution_accounting_contract.md` section 4; `PASSED_UNSEALED` rules in section 3.10) |
| `runOutcome.reuseConditions` | array<string> | VDA | verdict authority | |
| `runOutcome.readTimeRevalidation` | object (optional) | VDA read path | verdict authority | present when the read path demoted/re-decided; `{established, demotedReusedUnits, demotedCandidateUnits, demotedClaimUnits?, reasons}` |
| `executionIdentity` | object | `executionIdentityToJson(reuseContext)` | execution context measurement | `{executionBundleFingerprint, executionConfigDigest, toolchainIdentity, executionEpoch, verifierBuildId, platform}`; persisted record, read-time comparison appears in `runOutcome.readTimeRevalidation` |
| `subjectStatus` | object | `attachRunSubjectStatus` | read-path measurement | `{matchesCurrent, reasons[], current}`; `matchesCurrent=false` on mismatch/unmeasurable/missing subject root |
| `exit.axis` | enum `CONTINUE\|BLOCK\|UNRESOLVED` | `projectRunOutcome` | run-exit rule | the single run-exit rule output |
| `exit.exitCode` | integer `0\|1` | adapter over `exit.axis` | run-exit rule | exit 3 is never represented in the document |
| `display` | object (optional) | proof-state `display` block | display projection | `bug-verdict-display-v3` + proposition rollup display strings; NOT machine verdicts |
| `claimOutputs` | array (optional) | proof-state `claimOutputs` | claim authority | claim IR v2 outputs verbatim |
| `diagnostics` | object (optional) | `buildCiDiagnostics` (`src/verification/report_engine.nim`) | Core measurement + decided state | `axiom.ci-diagnostics.v1` optional per-unit diagnostics with Core-resolved locations; never a verdict/exit input; see §3.8 |

### 3.5 Proposals metadata (`axiom.proposals-meta.v1`)

Persisted at the proof-state root as `proposals` for every accepted
`--proposals`/`--spec` run (both modes, Nim lane and Rust subject lane):

- `schemaVersion`: `axiom.proposals-meta.v1`
- `documentSha256`: SHA-256 of the exact propositions document bytes (the
  proposals digest)
- `agent.{id,version}`, `target`, `propositionCount`
- `propositions[]`: `{id, form: "lane"|"claim", target, specId?|logic?}` (no
  absolute paths, no timestamps)
- `declaredSubject.{repository,commit}`: the document's declared claim verbatim
- `overlaySpecRelPaths`: installed runtime overlay relPaths
- `overlaySpecSelections` (optional, additive): one `{specRelPath, specId,
  specDigest}` record per installed runtime overlay; `specDigest` is the
  canonical `specIdentity` recomputed from the installed overlay bytes
- `specSelections` (optional, additive): one frozen selection record per
  dispatch-adopted overlay `{unitKey, submittedSpecId, submittedSpecDigest,
  adoptedSpecRef{specId, specRelPath, specDigest}}`; the display rollup
  consumes this record (section 18 of byo_agent_proposition_contract.md)

### 3.6 Backward compatibility rules

1. **Schema versioning.** `axiom.ci-result.v1` is the only accepted
   `schemaVersion`. Any unknown/other value is rejected fail-closed by
   consumers and by the Contract test validator. A future shape change requires
   a new schema id (`axiom.ci-result.v2`) and a new schema file; v1 documents
   remain valid under their own contract.
2. **Additive changes only within v1.** New OPTIONAL fields may be added to v1
   (never remove/rename/retype required fields, never change verdict
   vocabulary or exit semantics). Consumers MUST ignore unknown optional
   fields and MUST NOT infer verdicts from absent optional fields.
3. **`runOutcome` vocabulary** is closed: `PASS|FAIL|BLOCKED|INCONCLUSIVE`.
   `BLOCKED` and `INCONCLUSIVE` stay distinct in the document even though both
   project to exit 1.
4. **Display / capability labels are not verdicts.** `BUG_FOUND`,
   `BUG_SUSPECTED`, `UNKNOWN`, `CAPABLE`/`INCAPABLE`, `DISPROVED` are display
   strings; consumers must not map them onto `runOutcome.verdict`.
5. **Telemetry is not authority.** `summary`, `executionStats`, timings and
   `display` are excluded from exit/verdict decisions.
6. **State schema coupling.** The proof state must be `axiom.report.v1`; any
   other state `schemaVersion` is a lookup failure (exit 3), not a verdict.
7. **Existing surfaces unchanged.** `ax prove` exit codes, `ax report`
   default/`--json`/`--canonical-digest`/`--upstream`/`resilience` behavior and
   the static schema v2 propositions contract are unchanged.
8. **Diagnostics are non-authority.** `diagnostics` never changes `runOutcome`,
   `exit` or `subjectStatus`; consumers MUST ignore an absent `diagnostics`
   field, MUST NOT infer any verdict from it, and MUST NOT treat a location as
   resolved unless §3.8 produced it. A consumer that renders annotations must
   keep Core's `severity` mapping 1:1 and must omit (never guess) an item whose
   `location` is `null`.

### 3.7 Fixture contract tests

- `tests/cli/test_ci_result_contract.nim` validates the public fixture set
  (`tests/specs/ci_result_pass.json`, `ci_result_fail.json`,
  `ci_result_blocked.json`, `ci_result_inconclusive.json`,
  `ci_result_passed_unsealed.json`) against the
  published schema constraints (required keys, schema id constants, verdict
  vocabulary, verdict/gateVerdict/exit consistency, 64-hex digests) and pins:
  - valid documents per verdict (`PASS`, `FAIL`, `BLOCKED`, `INCONCLUSIVE`)
    and per binding mode (`execution-bound`, `static`),
  - unknown `schemaVersion` rejected fail-closed,
  - missing required fields rejected,
  - verdict/gateVerdict contradiction rejected by the consumer-side validator
    (mirroring `projectRunOutcome`),
  - `summary`-only / telemetry-only documents never validate as PASS,
  - `display` labels (`BUG_FOUND`, `BUG_SUSPECTED`, `INCAPABLE`) never replace
    `runOutcome.verdict`,
  - `diagnostics` (when present) satisfies `axiom.ci-diagnostics.v1`: closed
    code/severity vocabularies with their fixed pairing, deterministic sorted
    unique items, the item cap, safe relative location paths and line ranges,
    and never alters the verdict/exit checks,
  - exit 3 (lookup failure) is never representable in a document,
  - `PASSED_UNSEALED` fail-closed rules (section 3.10): the schema descriptions name
    `passedUnsealedCount` and the `PASSED_UNSEALED` value, the public
    `ci_result_passed_unsealed.json` fixture validates the projection shape,
    and the synthetic PASSED_UNSEALED state test in
    `tests/cli/test_ci_contract.nim` pins verdict INCONCLUSIVE, basis NONE,
    verificationComplete false and exit UNRESOLVED/1 through the real
    projection.
- The schema file itself is additionally checked with a draft 2020-12 JSON
  Schema validator (`Draft202012Validator.check_schema` + `iter_errors` over
  every fixture and over a document emitted by the real binary).
- `tests/cli/test_ci_contract.nim` exercises P1 measurement against real
  temporary Git checkouts (exact / ancestor / repository mismatch / missing
  commit / dirty worktree / local-path origin / no `--project` / env
  cross-check / deterministic record / zero-footprint) and the P2 projection
  (PASS, FAIL, BLOCKED, INCONCLUSIVE, identity mismatch demotion, subject
  mismatch demotion, unknown state schema, missing/malformed state, closed
  `--ci-result` flag vocabulary, no `.axiom_root` requirement), plus P6
  diagnostics resolution (resolved location, severity/code mapping, blob
  mismatch, unsafe paths, ambiguous symbols, moved checkout/no subject root,
  cap/truncation and verdict invariance).

### 3.8 P6 — Optional resolved diagnostics (`axiom.ci-diagnostics.v1`)

`diagnostics` is an OPTIONAL additive top-level field of `axiom.ci-result.v1`
(§3.6(2)). It is emitted only when the canonical proof state carries at least
one governed unit (a key of `findingEvidence` or a non-empty
`display.units[].targetSymbol`); a state with no governed unit omits the field
and yields the unchanged v0.7.2 document shape.

```json
"diagnostics": {
  "schemaVersion": "axiom.ci-diagnostics.v1",
  "totalCount": 1,
  "truncated": false,
  "items": [
    {
      "unit": "libp2p/protocols/kademlia/protobuf.nim::toBytes",
      "code": "unit.unresolved",
      "severity": "warning",
      "message": "Axiom unit ...: verification unresolved (run verdict FAIL; ...)",
      "location": {
        "file": "libp2p/protocols/kademlia/protobuf.nim",
        "line": 177,
        "endLine": 188,
        "symbol": "toBytes",
        "blobSha256": "<64-hex measured module digest>"
      }
    }
  ]
}
```

**Item semantics** (pure projection of the VDA-decided state; no verdict is
re-derived):

| Condition (first match wins) | `code` | `severity` |
|---|---|---|
| `findingEvidence[unit].machineEstablished == true` (Core §2.4d unit conjunction: failed row ∧ `clDisproved` ∧ complete quartet) | `unit.disproved` | `error` |
| otherwise canonical `runOutcome.verdict == "PASS"` | `unit.verified` | `info` |
| otherwise (non-PASS run; includes a disproof whose replay/quartet is unconfirmed, and unknown/blocked states) | `unit.unresolved` | `warning` |

The pairing `runOutcome.basis == "DISPROVED"` with any `unit.unresolved`
diagnostic is impossible by construction: VDA emits `DISPROVED` only when the
evidence carrier is wholly established (every `findingEvidence` entry has
`machineEstablished=true`, `rowStatus=failed`, `claimOutcome=clDisproved`), so
every governed unit then classifies as `unit.disproved`.

- `unit` is the governed unit key (`modulePath::symbol`).
- `message` is a deterministic single-line Core-generated description:
  `Axiom unit <unit>: disproof established (...)` / `...: verified under
  canonical PASS (...)` / `...: verification unresolved (run verdict <V>;
  claimOutcome=<C>, rowStatus=<R>, machineEstablished=<bool>)`. Control
  characters (CR/LF/TAB) are replaced with a space and fields are capped at 400
  characters. No timestamps or absolute paths appear.
- `location` is `null` unless every resolution precondition below holds; a
  resolved location never comes from the declared `propositions[].source_location`
  or a spec's declared `sourceLines`.

**Location resolution (Core-owned, fail-closed, from measured checkout bytes):**

1. Only when `subjectStatus.matchesCurrent == true` (the current checkout
   identity equals the recorded run subject) and `ax report --ci-result` was
   given `--subject-root <dir>`. Without a matching measured checkout the item
   is still emitted, with `location: null`.
2. The unit key splits at `::` into `modulePath` and `symbol`. `modulePath` must
   be a safe workspace-relative path (non-empty, no leading `/`, no `\`, no
   empty/`.`/`..` segment), end in `.nim` (v1 resolves Nim modules through the
   Core topology symbol scanner; other languages fail closed to `null`), and
   resolve inside the subject root after symlink expansion.
3. The file must be a readable regular file whose SHA-256 equals
   `findingEvidence[unit].subjectBlob` (the module digest measured at
   verification time). Missing or mismatched digest → `location: null`.
4. `scanTopologySource` (`src/core/topology/topology_symbol_scanner.nim`) must
   find **exactly one** symbol whose `functionName` equals `symbol`; `line` is
   its 1-based declaration line and `endLine` its 1-based inclusive body end
   line (`endLine >= line`). Zero or multiple matches → `location: null`.

**Determinism and limits.** Items are sorted by `unit` ascending and unique per
unit. `totalCount` is the number of unit diagnostics; `items` carries at most
100 items; `truncated` is `true` iff `totalCount > 100`. The same state and
checkout bytes produce byte-identical `diagnostics` (no timestamps, run IDs or
absolute paths). The schema is
`docs/spec/schemas/axiom.ci-result.v1.schema.json` (`$defs.ciDiagnostics`).

**Non-authority.** `diagnostics` is excluded from `runOutcome`, `exit`,
`subjectStatus`, gates and every verdict decision. Consumers render `severity`
1:1 (adapters may map `error`/`warning`/`info` onto their platform's annotation
levels) and must not convert `code`/`severity` into a verdict or exit code. The
adapter's escaping, deduplication and per-platform annotation cap are consumer
concerns, not Core semantics.

---

### 3.9 Rust subject-lane mapping (default Charon Rust lane)

`ax prove --project <cargo crate>` (single-target `--target`, a
propositions-projected target, or batch mode without `--target`; including
`--proposals ... --subject-binding execution-bound --fresh` external-subject
runs) persists the same canonical proof state at
`$AXIOM_STATE_DIR/logs/ax_proof_state.json` for every in-contract completion
(prove exit `0` or `1`). The prove exit stays the lane's own declared contract
`axiom.rust-lane.exit.v1` (`rustLaneExitCode`, `DECISION-0830`); the engine
(`persistRustLaneCanonicalState` in `src/cli/axiom_engine.nim`) projects the
lane report into canonical run accounting and lets VDA decide `runOutcome`
(`evaluateRunOutcome`; never written by the lane module). The two agree:
verified-only → `PASS`/exit `0`, any non-PASS → exit `1`.

**State persistence boundary.**

- Exit `0`/`1` (verified-only, failed, unknown, error, extraction failure with
  declared targets) → state persisted. A persist failure is `INTERNAL_ERROR`
  (exit `2`), never a silent success.
- Exit `3` (`INVALID_INPUT`: missing/invalid scope lock, external-subject lock
  commit-binding refusal, target-resolution refusal, empty declared manifest in
  batch mode) → no state (not a verification result).
- `--fresh` does not skip the state persist.

**Unit and row mapping.** Every row of the lane report `targets[]` becomes one
REQUIRED canonical unit (`ogrGenerated` eligibility):

- `nodeId` / unit id = the row's `name` (the owner-qualified Rust symbol, e.g.
  `subset_crate::checked_add_u8`); single-target and batch runs of the same
  symbol map to the same unit key.
- nodeReport row = `{nodeId, status: <lane row status>, cacheHit: false}`;
  `dispatchedPerWave = [unit ids]`; `preRun.eligibility` maps every unit id to
  `ogrGenerated`; `preRun.declaredRequired` lists the same ids.
- The lane report's own fields (`reason`, `certPath`, `irHash`, `module`,
  `disproofCertPath`, `blockStage`, `reused`) ride `display.units[]`, never the
  canonical accounting.

**Status → verdict mapping (VDA-decided; multi-target aggregation is the VDA
precedence order).**

| Lane status for REQUIRED units | Canonical outcome | Run outcome fields | Exit fields |
|---|---|---|---|
| all `verified` (no `failed`/`unknown`/`error`) | SATISFIED, FRESH (invocation witness) | `verdict=PASS`, `basis=PROVEN`, `evidenceClass=fresh-verification` (lane fresh; `mixed` when claim proof units also contribute), `gateVerdict=PASS`, completeness all `true` | `CONTINUE`, `exitCode=0` |
| any `failed` (replay-confirmed disproof) | UNSATISFIED (`proofFailedCount`) | `verdict=FAIL`; `basis=DISPROVED` with `evidenceClass=replay-confirmed` when every target row is a confirmed disproof (persisted `findingEvidence` `machineEstablished=true`), else `basis=NONE` (`evidenceClass=none`; mixed/unestablished carrier), `gateVerdict=FAIL` | `BLOCK`, `exitCode=1` |
| only `unknown`, or `verified` plus `unknown` and no `failed` | PENDING (attempted) | `verdict=INCONCLUSIVE`, `basis=NONE`, `gateVerdict=FAIL` | `UNRESOLVED`, `exitCode=1` |
| any `error` (including `blockingFailure`) | PENDING (attempted) | `verdict=INCONCLUSIVE`, `basis=NONE`, `gateVerdict=FAIL` | `UNRESOLVED`, `exitCode=1` |
| no `targets[]` rows (empty universe) | zero REQUIRED units | `verdict=INCONCLUSIVE`, `basis=NONE`, `gateVerdict=FAIL` | `UNRESOLVED`, `exitCode=1` |

`failed` outranks `unknown`/`error` (VDA rule 1) so a mixed batch containing a
disproved target is `FAIL`. The lane's per-target status vocabulary is closed:
`verified | failed | unknown | error`; any other string maps to PENDING
(fail-closed, never PASS). Batch mode (no `--target`) aggregates every declared
`rust_targets` entry the same way; an empty declared manifest is still refused
before extraction with `INVALID_INPUT` (exit `3`) and writes no state.

**Subject and execution identity.** `runSubject` is the measured checkout
`{schemaVersion: "axiom.run-subject.v1", commit, tree}` (`captureRunSubject`);
`executionIdentity` is `captureReuseVerificationContext(projectAbs)` measured
against the subject root, so `ax report --ci-result --subject-root <checkout>`
re-measures the same identity (`executionConfigDigest` includes the subject
root). A checkout that moved after the run makes
`subjectStatus.matchesCurrent=false` and the authority demotes a recorded PASS
to `INCONCLUSIVE` (§3.3). For `--proposals` runs the state carries
`subjectBinding` (`axiom.ci-subject-binding.v1`) and `proposals`
(`axiom.proposals-meta.v1`, §3.5) from the intake record; execution-bound
re-checks the measured run subject against `subjectBinding.measured` at persist
time and fails closed (`SUBJECT_MISMATCH`) on drift. On the execution-bound
external-subject path the scope-lock commit binding
(`docs/spec/rust_certified_subset.md` §2) runs before extraction: a lock whose
`rust_targets[].commit` is neither the measured HEAD nor an ancestor of it is
`INVALID_INPUT` (exit `3`) and writes no state.

**Display (`rust-lane-display-v1`).** The state `display` block (copied
verbatim into the CI result) is `{schemaVersion: "rust-lane-display-v1",
subjectLane: "rust", units: [...]}`: one unit per lane row keyed by
`targetSymbol` (= the canonical unit id) with `status`, `reason`, and the lane
row's `module`/`irHash`/`certPath`/`disproofCertPath`/`blockStage`/`reused`
when present. When the run consumed a propositions document the container also
carries `propositionRollupSchemaVersion: "proposition-rollup-v1"` and
`propositions[]` in the Nim display rollup shape (§3.4), projected
conservatively: intake-incapable seeds stay `INCAPABLE`/not attempted; a
proposition whose target row is `verified` under `runOutcome.verdict=PASS` is
`NOT_DISPROVED`; a `failed` row is `DISPROVED`; every other state is `UNKNOWN`.
Display labels are never verdicts (§3.6(4)).

**Diagnostics.** When `display.units[]` is non-empty, §3.8 emits one diagnostic
item per Rust unit (`unit` = the Rust symbol, `code` from the run verdict,
`location: null` — v1 resolves Nim `.nim` modules only). Diagnostics remain
non-authority.

**Log surface unchanged.** `[AXIOM][rust-lane] verified: <symbol> → <certPath>`
and `[AXIOM][rust-lane] done: verified=N/M failed=... unknown=... error=...`
keep their existing format; the state persist adds one
`[AXIOM][rust-lane] canonical proof state persisted: <path>` line.

---

### 3.10 `PASSED_UNSEALED` in the canonical CI result

`PASSED_UNSEALED` is a canonical `VerificationOutcome` value of the persisted
proof state, defined in `docs/spec/execution_accounting_contract.md` sections
1, 3, 4 and 5 and section 17 rule 2b. A REQUIRED unit is `PASSED_UNSEALED` when
its carrier obligations ran and the solver reported `unsat` while the canonical
kernel seal is absent (`rowObligationsPassedUnsealed` in
`src/verification/accounting/run_accounting.nim` line 317; the reducer
classifies a fresh row whose base outcome is PENDING and whose
`evidenceLogJson` parses to an object with `solverStatus == "unsat"` and
`leanKernelVerified != true` into `voPassedUnsealed`). It is neither `PENDING`
nor `SATISFIED`, and no seal is fabricated.

**Accounting fields (persisted state).** The state `runAccounting` block
carries `passedUnsealedCount` and the compatibility alias
`obligationsPassedUnsealedCount` (same value, `toJson` lines 1666 and 1676 in
`src/verification/accounting/run_accounting.nim`). Each unit row carries
`verificationOutcome = "PASSED_UNSEALED"` and the derived boolean
`obligationsPassedUnsealed` (`obligationsPassedUnsealed(u)` is true iff the
unit's result axis is `PASSED_UNSEALED`; line 1655). The read path re-derives
the count from the unit rows (`runAccountingFromJson` ->
`rederiveUnitDerivedCounts`) and never trusts the stored scalar. The
result-axis join order is `PENDING < PASSED_UNSEALED < SATISFIED <
UNSATISFIED`, and the invariant `requiredCount == satisfiedCount +
passedUnsealedCount + unsatisfiedCount + pendingCount` holds.

**Projection into `axiom.ci-result.v1`.** `buildCiResultDocument` copies the
VDA-decided `runOutcome` block verbatim and does not copy `runAccounting` into
the CI result, so the scalar `passedUnsealedCount` is not a field of the v1
document. A state with `passedUnsealedCount >= 1` projects to:
`runOutcome.verdict = "INCONCLUSIVE"`, `runOutcome.basis = "NONE"`,
`runOutcome.evidenceClass = "none"`, `runOutcome.gateVerdict = "FAIL"`,
`runOutcome.verificationComplete = false`, `exit.axis = "UNRESOLVED"` and
`exit.exitCode = 1`.

**Precedence.** VDA rule 2b (`verification_decision_authority.nim` line 421)
runs after rule 1 (`proofFailedCount >= 1` yields FAIL) and rule 2
(`timeoutUnsatCount >= 1` yields INCONCLUSIVE), and before the pending,
contested and unresolved rules and every PASS rule. A proof-level failure
therefore still decides FAIL when a PASSED_UNSEALED unit is also present, and
a timeout still decides INCONCLUSIVE ahead of rule 2b. The PASS branch also
carries a defensive guard (`decideSatisfiedPass`, line 236) that refuses PASS
while `passedUnsealedCount >= 1`, so a PASSED_UNSEALED unit can never yield a
PASS verdict.

**Related projections.** The fresh-prove verdict projects a PASSED_UNSEALED
unit as `UNKNOWN` with reason `passed-unsealed`
(`docs/spec/fresh_prove_contract.md` section 5; `tools/ci/fresh_prove_verdict.nim`
line 190). The state-only `evidenceAxes` projection
(`docs/spec/evidence_axes_contract.md`) reports `execution = "passed"` for
such a unit through the no-node-row accounting fallback, or through a node row
with `status = "not_verifiable"` and a JSON `evidenceLogJson` carrying
`solverStatus = "unsat"`.

**Version discipline.** This section changes no `schemaVersion` constant, no
required field, no field type, no verdict/basis/evidenceClass vocabulary and
no exit-code meaning of `axiom.ci-result.v1`. `PASSED_UNSEALED` is already a
closed-vocabulary value of the persisted state (`axiom.report.v1`), and the v1
CI result expresses it through existing fields (`verdict`, `basis`,
`evidenceClass`, `verificationComplete`, `gateVerdict`, `exit`). The schema
descriptions for `runOutcome.verdict` and `runOutcome.verificationComplete`
pin the rule. If a future producer exposes the raw scalar in the CI result, it
must be an optional additive field under section 3.6 rule 2 (producer, contract text,
fixture coverage); a required field or a shape change requires a new schema id
(`axiom.ci-result.v2`).

---

## 4. Adapter consumption recipe (exact official interface)

1. Install/run `ax` from the official Axiom release bundle; resolve the Axiom
   installation root (`AXIOM_ROOT` or the bundle anchor). The customer
   repository is the `--project`/`--subject-root`, never an Axiom repository.
2. Write the propositions document (schema v2) with the declared
   `subject.repository` / `subject.commit` claims.
3. Run:
   `AXIOM_STATE_DIR=<state> ax prove --proposals <file> --project "$CHECKOUT"
   --subject-binding execution-bound --fresh`
   - exit `3` → binding/input refusal (fix input; not a verdict),
   - exit `2` → internal/persist error,
   - exit `0`/`1` → a canonical proof state exists at
     `$AXIOM_STATE_DIR/logs/ax_proof_state.json`.
4. Read the result:
   `ax report --ci-result --state-file <state> --subject-root "$CHECKOUT"`
   - exit `3` → lookup/contract failure (not a verdict),
   - exit `0`/`1` → parse stdout as `axiom.ci-result.v1`; verify
     `schemaVersion == "axiom.ci-result.v1"` and `state.schemaVersion ==
     "axiom.report.v1"`;
   - use `runOutcome.verdict` / `runOutcome.gateVerdict` as the only machine
     verdict; `runOutcome.basis` and the completeness booleans are the
     explanation; `subjectStatus.matchesCurrent == false` means the current
     checkout no longer matches the verified subject (the authority has already
     demoted a PASS to INCONCLUSIVE).
5. Optional diagnostics: when `diagnostics` is present, validate
   `schemaVersion == "axiom.ci-diagnostics.v1"` and consume `items[]` only as
   non-authority annotations (Core `severity` mapped 1:1, `location: null`
   omitted, `file`/`line`/`endLine` used verbatim after consumer-side escaping
   and path checks). Ignore unknown optional fields; never derive a verdict or
   exit code from diagnostics.
