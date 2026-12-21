# Observation Envelope and Assessment Boundary Contract (SSOT)

> **Status**: Normative data-model contract (v1, 2026-12-21). Issue #1174 owns this
> document; #1172, #1173, #1175, and #1176 consume it. It defines one
> **producer-side observation envelope** (`axiom.observation.v1`) and one
> **consumer-side assessment record** (`axiom.assessment.v1`), and states how
> both stay separate from claim specification, subject binding, adoption, and
> certificate-capsule identity. It creates no gate, verdict, CLI surface, new
> required check, or authority.
> **Related**: [evidence_capsule_contract.md](./evidence_capsule_contract.md)
> (Sections 2, 4, 6, 8), [subject_binding_contract.md](./subject_binding_contract.md),
> [cert_lifecycle_contracts.md](./cert_lifecycle_contracts.md) (Sections 11, 12),
> [provenance_contract_v3.md](./provenance_contract_v3.md),
> [certification_continuity_contract.md](./certification_continuity_contract.md),
> [counterexample_replay_adapter.md](./counterexample_replay_adapter.md),
> [adopted_model_observation_contract.md](./adopted_model_observation_contract.md),
> [authority_contract.md](./authority_contract.md).

---

## 1. Scope and non-goals

### 1.1 Scope

A verification claim needs evidence from executions: a Lean kernel run, a solver
query run, or a replay run against the original subject. The existing repository
has separate records for those runs (`KernelObservation` in
`src/verification/kernel_reexecution.nim`, capsule axis observations in
`src/verification/cert_export.nim`, and the `PROPOSITION_DISPROVED` witness in
`src/verification/counterexample_replay.nim`). They share fields, but they are
not yet one producer-agnostic observation shape with one assessment boundary.

This document defines:

1. the five concepts that must remain distinct (Section 2);
2. the producer-side observation envelope `axiom.observation.v1` (Section 3);
3. the consumer-side assessment record `axiom.assessment.v1` (Section 5);
4. Lean-specific observation bindings: proposition digest, exact checker input,
   and checker binary digest pin (Section 4);
5. reproducibility and provenance rules that consume observations without
   merging the three axes (Section 6);
6. explicit unavailable and replay-unsupported reason tokens (Section 7);
7. compatibility with the existing certificate and capsule wire (Section 8).

### 1.2 Non-goals

- No new run-level verdict, gate, exit code, authority, or required check.
- No change to `SpecOrigin` / `soExplicit` claim authority, subject adoption
  authority, merge authority, trusted writer set, or closure pins.
- No wire change to existing v3 certificate payloads, `KernelObservation`,
  `observationDigest`, or the `axiom.evidence-capsule.v1` manifest. The
  envelope is opt-in for the generalized claim path and for new producers.
- No digest rotation of existing claim, certificate, capsule, or Rust lane
  identities.
- No second kernel claim. Lean kernel replay through `leanchecker` is a
  process-level fresh replay of the same kernel, not an independent kernel.
- No implementation mandate beyond the types and validators named as follow-up
  slices. The contract is the target shape for those slices.

---

## 2. Five distinct concepts

| Concept | Owner | What it is | What it is not |
|---|---|---|---|
| Claim specification and proposition | #1172 / #1175 | Law digest (`specIdentity`), proposition digest, and claim identity | Not evidence that the claim holds |
| Subject binding and adoption | #1175 | Declared subject bytes, declared extraction inputs, and the separate human adoption record | Not a measurement of the subject, not evidence validity |
| Observation | #1174 (this contract) | One producer execution record: exact inputs, measured toolchain binaries, raw observed output | Not an assessment, not a verdict, not authority |
| Assessment | #1174 (this contract) | Consumer-computed three-axis output over observations and bound artifacts | Not producer-declared, not a new verdict authority |
| Certificate and capsule | #1174 | Hash-bound evidence package joining claim, subject, observations, assessment, and signatures | Not authenticity by itself; a signature is integrity-only |

Rules that follow:

- An observation carries raw observed facts and digests. It never contains a
  `PASS`, `FAIL`, or `UNKNOWN` assessment field and never contains a claim
  `status`.
- An assessment is computed by the consumer. A producer-supplied status,
  required-axis list, capability string, or severity is a claim to be
  recomputed, never authority.
- Observation and assessment are separate records with separate schema
  versions. A capsule verifier may project an assessment into the capsule
  contract shape (Section 5.4), but the observation record is not altered by the
  projection.
- A declared subject binding is not a measurement. Extraction and replay
  observations record source pins and measured digests against that binding.
- A valid certificate or capsule signature is integrity-only. It never makes
  `provenanceAuthenticity` `PASS`.

---

## 3. Observation envelope `axiom.observation.v1`

An observation envelope is one JSON object with the exact top-level fields
below. Unknown fields are rejected (fail-closed). The envelope is
language-neutral; `kind` selects the closed kind-specific `outcome` shape.

### 3.1 Common fields

```json
{
  "schemaVersion": "axiom.observation.v1",
  "observationDigest": "sha256:...",
  "kind": "lean_kernel",
  "producer": {
    "name": "axiom-kernel-reexecution",
    "capability": "lean-kernel-replay",
    "mode": "fresh-process"
  },
  "claim": {
    "specIdentity": "<claim-law digest>",
    "propositionDigest": "sha256:...",
    "subjectBindingDigest": "sha256:...",
    "claimId": "<optional opaque id>",
    "policyId": "<optional opaque id>"
  },
  "input": {
    "inputKind": "lean_source",
    "checkerInputDigest": "sha256:...",
    "probeInputDigest": "sha256:...",
    "evidenceRef": "lean/Theorem.lean"
  },
  "toolchain": [
    {
      "name": "lean",
      "version": "4.33.0",
      "binarySha256": "sha256:...",
      "publicSource": "https://example.invalid/lean"
    }
  ],
  "checker": {
    "name": "leanchecker",
    "mode": "plain"
  },
  "outcome": {
    "observed": true,
    "kernelAccepted": true,
    "theoremName": "Theorem.t",
    "propositionDigest": "sha256:...",
    "axiomSet": []
  },
  "outputDigest": "sha256:...",
  "skippedChecks": [],
  "unavailableReason": "",
  "nonClaims": ["observation-is-not-assessment"]
}
```

Field rules:

- `schemaVersion` is exactly `"axiom.observation.v1"`.
- `observationDigest` is `"sha256:"` plus the SHA-256 of
  `"axiom.observation.v1\n"` followed by the canonical JSON of the envelope
  without `observationDigest` (keys sorted lexicographically, no insignificant
  whitespace, UTF-8). The implementation reuses the existing canonical JSON
  helper.
- `producer` names the producer tool and capability. Every field is a
  producer claim, not authority. `producer.mode` is a closed token: `fresh-process`,
  `in-process`, or `constructed`. A consumer must reject `in-process` evidence
  where a fresh process is required.
- `claim.specIdentity` is the opaque claim-law digest owned by #1172 and is
  never recomputed from observation fields. `claim.propositionDigest` is
  `"sha256:"` plus the hash of the exact canonical proposition bytes the claim
  asserts. `claim.subjectBindingDigest` is the canonical digest defined by #1175;
  it is a reference, not a copy of the binding. `claimId` and `policyId` are
  optional opaque strings; when present they must equal the referencing
  certificate identity fields.
- `input.inputKind` is a closed token: `lean_source`, `smtlib2_query`, or
  `replay_fixture`. `input.checkerInputDigest` is `"sha256:"` plus the hash of
  the exact bytes the checker or kernel replay consumes. `input.probeInputDigest`
  is the exact bytes consumed by the observation probe when it differs from the
  checker input; when omitted, the probe input equals the checker input.
  `input.evidenceRef` is optional and, when present, is a capsule-relative
  inventory path matching `capsulePathProblem`; physical producer paths are
  forbidden in identity-bearing fields.
- `toolchain` is a non-empty array of measured toolchain records with exact
  fields `{name, version, binarySha256, publicSource}`: the same field semantics
  as the capsule manifest `toolchainIdentity` entries. It contains one entry
  for every binary the observation actually executed, including the
  observation compiler or solver and the replay checker. Duplicate `name`
  entries are rejected; a missing required binary is a missing pin.
- `checker.name` must match exactly one `toolchain` entry. `checker.mode` is a
  closed token: `plain`, `fresh`, or `solver`.
  - For `lean_kernel`, `checker.name` is `leanchecker` and `mode` is `plain`
    (mandatory) or `fresh` (opt-in deep mode).
  - For `solver_query`, `checker.name` is `z3` and `mode` is `solver`.
  - Physical host paths are not identity-bearing fields and never enter the
    envelope. A consumer resolves the named toolchain binary from its pinned
    public source or acquisition policy and verifies its `binarySha256` before
    use; the observation records the measured digest, not a host path.
- `outcome`, `outputDigest`, `skippedChecks`, and `unavailableReason` are
  defined per kind in Section 3.2. `outputDigest` is `"sha256:"` plus the hash
  of the complete raw runner output, or the empty string when no process ran.
- `skippedChecks` entries use the closed namespaces in Section 7. A skipped
  mandatory check is never silent; an unavailable checker is recorded in both
  `skippedChecks` and `unavailableReason` when the run is unavailable.
- `unavailableReason` is `""` when the observation was produced. Otherwise it is
  one of the closed tokens in Section 7 and `outcome.observed` is `false`.
- `nonClaims` is a non-empty string array stating properties this observation
  does not establish (for example `observation-is-not-assessment`,
  `producer-identity-is-not-authority`).

### 3.2 Kind-specific `outcome` shapes

**`lean_kernel`**:

```json
{
  "observed": true,
  "kernelAccepted": true,
  "theoremName": "Theorem.t",
  "propositionDigest": "sha256:...",
  "axiomSet": ["propext", "Quot.sound"],
  "checkerReplay": true
}
```

- `kernelAccepted` is the raw Lean compiler/kernel acceptance of the exact
  checker input, not an allowlist verdict.
- `theoremName` is the resolved declaration observed by `#print axioms`;
  `propositionDigest` is the digest of the exact canonical proposition/type
  text bound to that declaration. When the producer cannot produce a
  kernel-checked proposition/type digest, the observation is not a complete
  proof observation and the consumer cannot use it for `proofValidity = PASS`.
- `axiomSet` is the raw observed axiom names, sorted and deduplicated. Allowlist
  evaluation is assessment, not observation.
- `checkerReplay` is `true` only when the plain or fresh `leanchecker` replay
  executed and exited zero. Its absence, a skipped marker, or a mismatch is
  recorded honestly and never set to `true` by declaration.

**`solver_query`**:

```json
{
  "observed": true,
  "queryForm": "query-error",
  "rawSolverAnswer": "unsat",
  "queryDigest": "sha256:..."
}
```

- `queryForm` is `query-error` or `check-sat`. The two forms have opposite
  `sat` polarity; an assessment must read the answer through the query form and
  never map raw `sat`/`unsat` globally.
- `rawSolverAnswer` is `sat`, `unsat`, `unknown`, or `error`. An `error` answer
  or an invalid script is never `safe`.
- The determinism option digest, seed, rlimit, and timeout are carried in the
  observation input or in an attached replay record; no defaults are implied.

**`replay_witness`**:

```json
{
  "observed": true,
  "replayResult": "agreed",
  "witnessDigest": "sha256:...",
  "replayEnvDigest": "sha256:...",
  "stubStatus": "none",
  "assumptionStatus": "none",
  "unsupportedReason": ""
}
```

- `replayResult` is `agreed`, `disagreed`, or `unavailable`. Only `agreed`
  confirms a counterexample observation; `disagreed` and `unavailable` never
  turn a failed observation into `PROVED` and never confirm `DISPROVED`.
- `witnessDigest` is the SHA-256 of the canonical witness payload defined by the
  existing `axiom.proposition-disproved.v1` contract; the replay record binds
  subject pin, call sequence, fixture, environment, output, and stub status.
- `stubStatus` is `none` unless stubs or mocks were injected; `assumptionStatus`
  is `none` unless the adapter added assumptions. Both are explicit strings.
- When replay is unavailable or unsupported, `observed` is `false`,
  `unsupportedReason` is one of the closed replay tokens in Section 7, and the
  record still binds `claim` and `input` so the reason is attributable.

### 3.3 No assessment fields

An envelope with a `status`, `verdict`, `axes`, `proofValidity`,
`reproducibility`, `provenanceAuthenticity`, `trusted`, or `requiredAxes` field
is malformed and rejected. The legacy Lean/Z3 `verdict` tokens remain inside
existing `KernelObservation` certificate payloads; new envelope producers emit
raw `outcome` fields, and the consumer maps them to assessment axes.

---

## 4. Lean observation bindings

A `lean_kernel` observation is usable for `proofValidity` only when all of the
following bind exactly:

1. **Exact checker input.** `input.checkerInputDigest` is the SHA-256 of the
   exact Lean source compiled fresh to an `.olean` and replayed by the checker.
   A producer that appends `#print axioms <theoremName>` for the probe records
   that separate byte string in `input.probeInputDigest`; the appended probe
   line must never be silently mixed into the checker input digest.
2. **Resolved theorem target.** `outcome.theoremName` equals the declaration
   selected by the fail-closed target rule: an explicit `#print axioms <name>`
   wins; otherwise exactly one `theorem`/`lemma` declaration is allowed. `def`
   is never an observation target, and an ambiguous source produces no target.
3. **Proposition/type digest.** `outcome.propositionDigest` equals
   `claim.propositionDigest`, equals the recomputed digest of the exact
   proposition bytes carried in the certificate/capsule evidence, and equals
   the digest bound by the certificate `propositionHash` when present. Hash
   equality alone is necessary, not sufficient; the consumer must confirm the
   declaration type or proposition text is the one the checker accepted.
4. **Checker binary pin.** The `leanchecker` toolchain entry carries the
   measured `binarySha256`; the consumer resolves the checker from its pinned
   public source/acquisition policy and rejects a mismatch as `FAIL`. The
   mandatory mode is `plain`; `fresh` is an additional opt-in replay of the
   import closure, not a replacement for plain mode. An absent checker, an
   unresolvable toolchain input, or a skipped check is `UNKNOWN`, never `PASS`.
5. **Kernel acceptance and axiom observation.** `kernelAccepted` is true,
   `checkerReplay` is true, and the sorted `axiomSet` is recomputed against the
   canonical primitive allowlist `{propext, Classical.choice, Quot.sound}`.
   `sorryAx`, `Lean.sorryAx`, `trustCompiler`, `native_decide`, or any
   non-allowlisted name is a kernel soundness rejection (`FAIL`).
6. **Hazard and target rejection.** Hazard markers for `debug.skipKernelTC`,
   `run_cmd`, `#eval`, and kernel-disabling options, and target-rejection
   markers from the fail-closed target resolver, make the observation
   inadmissible; they are never converted to an observed theorem.

Existing `KernelObservation` fields map to envelope fields without a wire
change. The mapping is listed in the following bullets:

- `lean.leanSourceDigest` maps to `input.checkerInputDigest`.
- `lean.theoremName` maps to `outcome.theoremName`.
- `lean.axiomSet` maps to `outcome.axiomSet`.
- `lean.observed` maps to `outcome.observed`.
- `lean.outputDigest` maps to `outputDigest`.
- `lean.skippedChecks` maps to `skippedChecks`.
- `lean.toolchainIdentity` maps to the `toolchain` entries for `lean` and
  `leanchecker`.

The legacy `verdict` is evaluated by the consumer into the assessment axes; the
legacy JSON field stays in existing certificates and is not rewritten by this
contract.

---

## 5. Assessment record `axiom.assessment.v1`

### 5.1 Shape

An assessment is a consumer-computed record:

```json
{
  "schemaVersion": "axiom.assessment.v1",
  "claim": {
    "specIdentity": "<claim-law digest>",
    "propositionDigest": "sha256:...",
    "subjectBindingDigest": "sha256:..."
  },
  "supportingObservations": {
    "proofValidity": ["sha256:..."],
    "reproducibility": ["sha256:...", "sha256:..."],
    "provenanceAuthenticity": []
  },
  "axes": {
    "proofValidity": {"status": "PASS", "evidence": ["kernel-accept", "leanchecker-plain", "axioms-observation"]},
    "reproducibility": {"status": "UNKNOWN", "evidence": ["fresh-run-missing"]},
    "provenanceAuthenticity": {"status": "UNKNOWN", "evidence": ["anchor-missing"]}
  },
  "status": "UNKNOWN"
}
```

- Each axis object has exactly `{status, evidence}` using the existing capsule
  contract vocabulary (`PASS`, `FAIL`, `UNKNOWN`). The projected claim `status`
  follows the capsule contract Section 4.3: `PASS` only when every required
  axis is `PASS` and the kind-specific binding is complete; `FAIL` when any
  required axis is `FAIL` or the claim evidence contradicts the kind; `UNKNOWN`
  otherwise.
- `supportingObservations` lists the observation digests whose envelopes were
  actually read and checked for each axis. Every digest must resolve to an
  envelope whose `claim` binds the same `specIdentity`,
  `propositionDigest`, and `subjectBindingDigest`. A listed digest that does not
  resolve or does not bind the claim makes the axis `UNKNOWN` (fail-closed).
- Evidence tokens are deterministic reason/evidence tags, not free-form
  producer strings. Producer-supplied kind, required-axis lists, capability
  strings, and checker pins are claims; the consumer recomputes the required
  axis floor from the claim kind and checks every pin.

### 5.2 Axis rules

- **proofValidity**: applies only to theorem-bearing claims. It is `PASS` only
  with a complete `lean_kernel` observation per Section 4 (kernel acceptance,
  plain checker replay, allowlisted axioms, theorem target, proposition digest,
  checker pin) and a matching certificate proposition binding. A `replay_observation`
  or solver-only `adopted_model` claim does not receive `proofValidity = PASS`;
  its evidence stays under its own axis/evidence refs.
- **reproducibility**: `PASS` requires at least two distinct fresh-process
  observations of the same claim and input whose identity-bearing projection is
  equal (Section 6). A deterministic divergence is `FAIL`. One observation, an
  unobserved run, an unavailable toolchain input, or a skipped mandatory check
  is `UNKNOWN`. `reproducibility` never implies `proofValidity`.
- **provenanceAuthenticity**: `PASS` requires an external anchor resolved by the
  consumer (repository numeric id, run id/attempt, workflow path, head sha,
  artifact id/digest, referenced workflows, mint job conclusions) and the merge
  identity relation in the capsule contract Section 5.2. The observation
  envelope cannot self-anchor. Offline or unavailable anchor is `UNKNOWN`;
  missing, expired, ambiguous, or mismatched anchor evidence is `UNKNOWN` or
  `FAIL` as the capsule contract Section 6 rows 14 and 15 require. A valid
  signature or manifest signature never yields `PASS`.

### 5.3 Status projection and consumer authority

- `axes` is the authoritative output; the projected `status` is a convenience
  view and never erases the axis distinction.
- The assessment record adds no verdict, gate, or execution authority. Existing
  verdict producers consume it only through their existing contracts.
- A claim kind not in the closed set of three (`direct_proof`,
  `adopted_model`, `replay_observation`) is `UNKNOWN` with no axes.

### 5.4 Capsule projection

When a capsule verifier projects an assessment into the capsule claim output,
the existing `capsuleClaimAssessment` shape (`kind`, `proposition`,
`modelBinding`, `axes`, `status`) remains the wire format; the observation
envelope digests stay inside the capsule evidence inventory and are referenced
by deterministic evidence tokens or verifier-side bookkeeping. No field is
added to `manifest.json` by this contract.

---

## 6. Reproducibility comparison rules

The reproducibility comparison projection includes, for each observation:
`schemaVersion`, `kind`, `claim` (all identity fields), `input`, `toolchain`,
`checker`, the raw kind-specific `outcome` fields, and `skippedChecks`.

The projection excludes: wall-clock timestamps, durations, run IDs, hostnames,
producer-local absolute paths, temp directory names, log line ordering outside
the recorded digest inputs, and `observationDigest` itself.

Additional rules:

1. Two observations come from two distinct fresh executions. A single
   observation record copied twice, or re-serialized with a different
   `observationDigest`, does not establish reproducibility.
2. A deterministic divergence in the projection is `FAIL`.
3. An unobserved, timed-out, unavailable-checker, or unsupported run is
   `UNKNOWN`; it cannot satisfy `reproducibility` even if two unavailable runs
   are identical.
4. A reproducer can be the consumer's own fresh-process rerun or the producer's
   two inventory-listed observation records; the consumer verifies distinctness
   from distinct evidence references when relying on producer records.

---

## 7. Closed reason and skipped-check tokens

### 7.1 Unavailable reasons (`unavailableReason`)

- `checker-unavailable`
- `toolchain-unavailable`
- `input-missing`
- `timeout`
- `internal-error`
- `unsupported-kind`

A non-empty `unavailableReason` requires `outcome.observed == false`. Any other
token is malformed and fails closed.

### 7.2 Skipped-check namespaces (`skippedChecks`)

- `leanchecker:unavailable`
- `lean-hazard:<name>` (source uses a kernel-disabling or compile-time hazard)
- `lean-target:<reason>` (no unique theorem/lemma target)
- `replay:<reason>` (replay skipped; the matching replay token is in
  `unsupportedReason`)

Every entry must be a non-empty string in one of these namespaces. An unknown
skip namespace is malformed.

### 7.3 Replay-unsupported reasons (`unsupportedReason`)

These tokens are the explicit language-neutral taxonomy for a `DISPROVED`
result that has no replayable observed witness:

- `no-adapter`
- `unsupported-call-shape`
- `unsupported-type`
- `unsupported-toolchain`
- `fixture-missing`
- `subject-unavailable`
- `model-incomplete`

A `DISPROVED`/`clDisproved` result without a replay-agreed observed witness
must carry one of these reasons in its observation record (and in the new claim
path's witness record). Missing reason, an unknown token, or a replay record
whose status is silent is a structural failure, never confirmation. A
`replay-unsupported` reason does not satisfy an AC that requires a replayed
witness; it only records that replay was not available. A replay cannot turn a
failed observation into `PROVED`.

---

## 8. Compatibility and adoption

- Existing v3 certificate payloads (`observation`, `observationDigest`,
  `counterExample`, `claimBindingContract`) and the capsule manifest wire keep
  their current bytes and digests. This contract adds no field to them.
- Existing `KernelObservation` and capsule axis helpers remain the compiled
  implementation baseline; new producers emit `axiom.observation.v1` records
  that map onto those helpers as in Section 4, and consumers recompute the
  assessment from raw facts.
- The `axiom.proposition-disproved.v1` witness remains the replay payload;
  `axiom.observation.v1` kind `replay_witness` references it by digest and
  records replay status and reason.
- A consumer opts in explicitly. Until a consumer opts in, no lane reads or
  writes envelope records.
- Follow-up slices are: envelope type/canonical digest/validator, Lean and
  solver producer adapters, consumer projection into assessment plus capsule
  assessment, external anchor resolver, and replay-unsupported plumbing. Each
  slice adds tests and preserves existing wire identity.

---

## 9. Authority statement

This document defines data-model boundaries only. It changes no gate, merge
queue, ruleset, trusted writer set, closure pin, or verification strength, and
it creates no new verdict. The only verification-authorizing claim origin
remains `soExplicit` and its canonical derivation; adoption remains a human act;
the merge authority remains the GitHub ruleset and required checks.
