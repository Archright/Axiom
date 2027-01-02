# Evidence Axes Contract (`evidence-axes-v1`)

> **Status**: Normative contract (v1, 2027-01-03). This document is the single
> source of truth for the six-axis evidence projection that the canonical proof
> state carries under the root key `evidenceAxes`. The code binding is
> `projectEvidenceAxes` in `src/verification/accounting/run_accounting.nim`
> (line 1551) and its only writer is `renderPersist` in
> `src/cli/axiom_engine.nim` (line 941).
>
> **Authority**: this projection is evidence visibility, not a verdict. The
> Verdict Authority in
> `src/verification/obligation/verification_decision_authority.nim` remains the
> sole producer of `runOutcome.verdict`, `runOutcome.basis` and
> `runOutcome.evidenceClass`. Nothing in this contract may be read as a
> verdict, a kernel seal, a gate result or an exit code.

## 1. Scope and emission surface

The projection is emitted into the persisted proof state document only. The
following surfaces are normative:

- `renderPersist` (`src/cli/axiom_engine.nim` line 889) builds the state
  document with `renderLegacyReport`, attaches `display`, `findingEvidence`,
  `freshness`, `unitEvidenceRefs`, `runSubject`, `claimOutputs`,
  `subjectBinding` and `proposals`, then sets
  `reportJson["evidenceAxes"] = projectEvidenceAxes(reportJson)` (line 941) and
  writes the file through `persistAxProofState` (line 942). Its call sites are
  the Nim lane post-loop persist (`src/cli/axiom_engine.nim` line 5386), the
  external replay claim ingest (`src/cli/axiom_engine.nim` line 5798) and the
  Rust lane canonical state persist (`src/cli/axiom_engine.nim` line 6125).
- The pre-run skeleton persist (`src/cli/axiom_engine.nim` line 5169) writes
  `prepared.reportJson` directly through `persistAxProofState` and therefore
  does not carry `evidenceAxes`. A state file that was never replaced by a
  post-loop persist has no `evidenceAxes` block.
- The Kani lane persists `renderLegacyReport` output directly through
  `persistAxProofState` (`src/cli/kani_lane_cli.nim` line 745) and does not add
  `evidenceAxes`.
- `ax prove` stdout JSON is serialized from `prepared.reportJson`
  (`src/cli/axiom_engine.nim` line 5371, rebuilt by `renderLegacyReport` at line
  5497) before `renderPersist` runs, so the prove stdout document does not carry
  `evidenceAxes`.
- `ax report --json` reads the persisted state file (`src/cli/report_cli.nim`
  line 499) and serves the `evidenceAxes` block exactly as it was written at
  persist time. The read path re-decides `runOutcome` through
  `loadReportProofState` (`src/verification/report_engine.nim` line 26) but does
  not recompute `evidenceAxes`.
- `ax report --ci-result` (`buildCiResultDocument`,
  `src/verification/report_engine.nim` line 478) projects a fixed field set and
  never copies `evidenceAxes` or `runAccounting` into `axiom.ci-result.v1`; see
  `docs/spec/ci_result_contract.md` section 3.10.

## 2. Document shape

The block is a JSON object with exactly two members:

- `schemaVersion`: the string constant `evidence-axes-v1`
  (`evidenceAxesSchemaVersion`, `src/verification/accounting/run_accounting.nim`
  line 1377).
- `units`: an array of per-unit objects. Each unit object has exactly seven
  members: `unitId`, `execution`, `canonicalization`, `replay`, `proposition`,
  `attribution` and `reporting`.

`units` is sorted ascending by `unitId` (plain lexicographic string order) and
contains at most one entry per `unitId`. A nil or non-object input state
produces `{"schemaVersion": "evidence-axes-v1", "units": []}`. The producer
never invents a unit id that is absent from every input source listed in
section 3.

## 3. Unit universe

The unit universe is the deduplicated union of these four sources, in this
order of collection:

1. `display.units[].targetSymbol` (string members only).
2. The keys of the `findingEvidence` object.
3. The keys of the `unitEvidenceRefs` object.
4. `runAccounting.units[].unitId` (string members only).

Empty ids are skipped, duplicates are removed and the result is sorted
ascending. A unit that appears in only one source still receives a row; every
missing fact reads as that axis bottom value (section 6), so an absent fact is
never promoted into a stronger value.

## 4. Per-unit input rows

For each unit id the projection indexes the following rows once, before the
axis rules run:

- Accounting row: the `runAccounting.units[]` object whose `unitId` equals the
  unit id; the last occurrence wins.
- Node row: the `nodeReports[]` object whose `nodeId` equals the unit id; the
  first occurrence wins. Only when no node row was indexed at all does the
  projection fall back to `executionEvidence.observedRows[]` keyed by `nodeId`
  (first occurrence wins). Persisted `axiom.report.v1` states carry merged
  `nodeReports` and no `executionEvidence` key, so that fallback is reachable
  only for synthetic or legacy documents.
- Display unit: the `display.units[]` object whose `targetSymbol` equals the
  unit id; the last occurrence wins.
- Finding: `findingEvidence[unitId]`.
- Unit evidence: `unitEvidenceRefs[unitId]`.

## 5. Closed vocabularies

Each axis has a closed vocabulary. A value outside the vocabulary is a contract
violation by the producer and must be rejected fail-closed by a consumer.

- `execution`: `not_started`, `running`, `passed`, `failed`, `unavailable`.
- `canonicalization`: `sealed`, `extraction_declined`, `not_applicable`.
- `replay`: `not_run`, `counterexample_confirmed`, `mismatch`, `unavailable`.
- `proposition`: `PROVED`, `DISPROVED`, `UNKNOWN`.
- `attribution`: `grounds_confirmed`, `suspect`, `grounds_absent`.
- `reporting`: `reportable`, `grounds_insufficient`, `target_mismatch`.

The constants live in `src/verification/accounting/run_accounting.nim` lines
1379 to 1405.

## 6. Axis derivation rules (normative, code-exact)

The rules below restate `replayAxisFromCounterexample` (line 1418),
`rowHasSolverUnsat` (line 1441), `executionAxis` (line 1452),
`canonicalizationAxis` (line 1474), `propositionAxis` (line 1497),
`attributionAxis` (line 1519) and `reportingAxis` (line 1528) in
`src/verification/accounting/run_accounting.nim`. Where this document and the
code disagree, the code is the defect and must be fixed or the contract amended;
neither may be silently reinterpreted.

### 6.1 Execution axis

- When a node row object exists, its `status` string decides:
  - `verified`, `inductive_valid` or `vacuous_contradiction` gives `passed`.
  - `failed` or `timeout` gives `failed`.
  - `not_verifiable` gives `passed` when `rowHasSolverUnsat` holds and
    `unavailable` otherwise. `rowHasSolverUnsat` parses the row
    `evidenceLogJson` string as a JSON object and requires
    `solverStatus == "unsat"`; a missing, non-object or unparseable log gives
    false. This axis reads only `solverStatus`; it does not read
    `leanKernelVerified` (the accounting reducer does read that field when it
    classifies `PASSED_UNSEALED`, see
    `docs/spec/execution_accounting_contract.md` section 1).
  - `pre_sieved`, `blocked`, `skipped_by_theory` or `no_obligation` gives
    `not_started`.
  - Any other status, including a missing or non-string status, gives
    `unavailable`.
- When no node row object exists, the accounting row decides:
  - `verificationOutcome == "PASSED_UNSEALED"` gives `passed`.
  - Otherwise `executionEvidence == "ATTEMPTED"` gives `running`.
  - Otherwise, and when no accounting row exists, the value is `not_started`.
- `running` is reachable only through this no-node-row fallback. A node row
  never produces `running`.

### 6.2 Replay axis

The replay axis reads only `findingEvidence[unitId].counterExample`, collecting
its string entries in order:

- A line that starts with `replay.verdict=` marks that a replay verdict was
  recorded; the trimmed remainder is the verdict token.
- The first recognized token decides immediately: `rvAgree` gives
  `counterexample_confirmed`; `rvDisagree` or `rvMismatch` gives `mismatch`;
  `rvUnavailable` gives `unavailable`.
- If a `replay.verdict=` line exists but no recognized token was found, the
  value is `unavailable`.
- If no `replay.verdict=` line exists, the value is `not_run`.

No other state member participates in this axis.

### 6.3 Canonicalization axis

- When `unitEvidenceRefs[unitId]` is an object and carries a non-empty
  `verificationDecision` string or a `canonicalEvidence` member, the value is
  `sealed`.
- Otherwise, when that unit evidence object carries a non-empty `claimOutcome`
  string, the value is `extraction_declined`.
- Otherwise the finding is consulted: a non-empty `claimOutcome` of `clProved`
  gives `extraction_declined`; any other non-empty `claimOutcome` gives
  `not_applicable`.
- Every remaining case gives `not_applicable`. The display
  `propositionVerdict` check in the code also yields `not_applicable`, so it
  never changes the result.

### 6.4 Proposition axis

- `replay == "counterexample_confirmed"` gives `DISPROVED`, regardless of every
  other input.
- Otherwise the claim outcome is read from the unit evidence first and from the
  finding only when the unit evidence has no non-empty `claimOutcome`:
  `claimOutcome == "clProved"` together with `execution == "passed"` gives
  `PROVED`.
- Otherwise the display unit is consulted: `propositionVerdict == "DISPROVED"`
  gives `DISPROVED`; `propositionVerdict == "NOT_DISPROVED"` together with
  `execution == "passed"` gives `PROVED`.
- Every remaining case gives `UNKNOWN`.
- A `clDisproved` claim outcome alone never produces `DISPROVED`; only a
  replay-confirmed counterexample or the display `DISPROVED` projection does.
- The canonicalization value is passed to this rule by the code but does not
  affect the result; canonicalization is reported on its own axis.

### 6.5 Attribution axis

Only the display unit participates. `bugAttribution == "BUG_FOUND"` gives
`grounds_confirmed`; `bugAttribution == "BUG_SUSPECTED"` gives `suspect`; every
other value, a missing display unit or a non-string label gives
`grounds_absent`.

### 6.6 Reporting axis

- `proposition != "DISPROVED"` gives `target_mismatch`.
- Otherwise `attribution` of `grounds_confirmed` or `suspect` gives
  `reportable`.
- Otherwise the value is `grounds_insufficient`.

## 7. Determinism and fail-closed reading

- The projection is a pure function of the persisted state facts. It reads no
  clock, no environment, no absolute path and no random source, so the same
  state document produces a byte-identical `evidenceAxes` block.
- A missing or malformed fact reads as the bottom value of its axis. The
  projection never fabricates a verdict, a seal, a replay observation or an
  attribution ground.
- The projection is not consulted by the Verdict Authority, by the run exit
  rule, by any gate or by `axiom.ci-result.v1`. It cannot promote a unit or a
  run to a stronger outcome.
- Because the block is written at persist time, a later read-path demotion of
  `runOutcome` does not rewrite it. Consumers that need the current verdict must
  read `runOutcome`, not `evidenceAxes`.

## 8. Relationship to other contracts

- `docs/spec/execution_accounting_contract.md` defines the canonical result
  axis, including `PASSED_UNSEALED`. The execution axis fallback maps an
  accounting row whose `verificationOutcome` is `PASSED_UNSEALED` to `passed`,
  which is an evidence-visibility statement and not a satisfaction.
- `docs/spec/ci_result_contract.md` section 3.10 defines how `PASSED_UNSEALED`
  appears in `axiom.ci-result.v1`. The `evidenceAxes` block itself is not part
  of that document.
- `docs/spec/fresh_prove_contract.md` section 5 and
  `tools/ci/fresh_prove_verdict.nim` line 190 map a `PASSED_UNSEALED` unit to
  `UNKNOWN` with reason `passed-unsealed`; the fresh-prove verdict never reads
  `evidenceAxes` as a proof.
- `docs/spec/canonical_run_binding_contract.md` treats `evidenceAxes` as a
  state projection outside `canonicalRunDigest`; it is not a run binding
  record.

## 9. Versioning

The vocabulary and the derivation rules are closed under `evidence-axes-v1`. A
new axis value, a new axis or a changed derivation requires a new schema id
(such as `evidence-axes-v2`) and an amendment of this contract. Additive
optional members inside `v1` are permitted only when they do not change any
existing derivation, and consumers must ignore unknown optional members.

## 10. Code and test bindings

- Schema constant and vocabularies:
  `src/verification/accounting/run_accounting.nim` lines 1377 to 1405.
- Axis helpers and the projection:
  `src/verification/accounting/run_accounting.nim` lines 1407 to 1637.
- Writer: `renderPersist`, `src/cli/axiom_engine.nim` lines 889 to 942.
- Projection tests: the evidenceAxes suite in
  `tests/unit/test_external_subject_registry.nim` line 2143, and the projection
  assertion in `tests/unit/test_bug_attribution_grounds.nim` line 346.
- Observed output sample:
  `docs/evidence/bytesview_current_release_reproduction_2027-01-01.md`.
