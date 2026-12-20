# External Replay Claim Contract (`psReplayCounterexample`)

- **Status**: binding contract for the external replay claim lane (2026-12-05).
- **Authority**: `src/core/trusted/claim_authority.nim` derives the claim outcome.
  A replay execution is an observation source, never a verdict authority. The
  canonical report/verdict/display authorities are unchanged.
- **Claim discipline**: this document narrows what a replay observation may
  refute. It adds no report schema, no status value, no certificate type, no
  gate, and no public claim. The signal is an internal claim-authority input.

## 1. The proposition that a replay may refute

A replay observation is admissible as a counterexample only for a proposition
that has been explicitly adopted in the universal form

```
P  ≡  ∀ x ∈ D . p(x)
```

where:

- `D` is an explicitly declared domain;
- `p` is the exact adopted predicate (not a summary or a test name);
- the observation is at one concrete `x0 ∈ D`.

The observation refutes `P` only at `x0`. It does not establish a global
property of the implementation, does not quantify over all inputs, and does not
decide a different proposition.

## 2. Admission conditions

`ClaimSignal.psReplayCounterexample` is admitted only when ALL of the following
hold. A missed condition is fail-closed — never a weaker counterexample.

| # | Condition |
|---|---|
| (i) | `ReplayEvidence.universalSpec == true` and the adopted specification is the universal form of §1 |
| (ii) | `ReplayEvidence.domainDeclared == true`; `exactInput` is a complete concrete input in `D` (no default-filled or partial fields) |
| (iii) | `ReplayEvidence.featureScope` is the pinned feature/declaration scope (for the serde case: `arbitrary_precision`) |
| (iv) | `ReplayEvidence.declaredPredicate` is the exact `p(x)`; `expectedBool` is `p(x0)` |
| (v) | `ReplayEvidence.observedBool` is the subject's observed result at `x0`, and `observedBool != expectedBool` |
| (vi) | `ReplayEvidence.replayVerdict == "rvAgree"`; `rvDisagree`/`rvUnavailable` is inadmissible |
| (vii) | `checker`, `artifactDigest`, `result == "valid"`, `observedOutput`, `replayCommand`, `toolchain`, `hostPlatform`, `source` are non-empty |
| (viii) | `subjectGitRef` is the exact 40-hex subject commit, `subjectTreeMerkle` the exact 40-hex subject tree, `moduleSha256` the exact 64-hex module digest |

The structural predicate is `replayWitnessValid` in
`src/core/trusted/claim_authority.nim`. Passing it does not prove the predicate;
it proves the observation is complete enough to be judged.

## 3. Mapping to `clDisproved`

Only when §2 passes AND `observedBool != expectedBool`:

```
psReplayCounterexample  ->  clDisproved
  assurance.solverEvidence = false
  assurance.replayability   = true
```

If the observation agrees with the declared predicate
(`observedBool == expectedBool`), the outcome is `clUnknown`, not a
counterexample. If §2 fails, the outcome is `clInvalidEvidence` (or `clUnknown`
when the evidence is missing rather than malformed). The existing solver paths
(`psUnsat`, `psCounterexample`) are unchanged.

`clDisproved` is necessary but not sufficient for a reportable label:

- a display `DISPROVED` still requires the existing machine-`FAIL` row, the
  canonical claim outcome, and a complete observation quartet;
- `BUG_SUSPECTED` still requires the grounds/authority rules;
- `BUG_FOUND` still requires `recordedBinding` and an effective E1. A replay
  observation cannot create binding or E1, and this contract creates neither.

## 4. Forbidden uses

A replay observation is NOT admissible as:

- an existential or unquantified “some input fails” claim;
- a docs-only claim without an explicitly adopted universal `P_docs`;
- an out-of-domain or partial-input observation;
- a cross-feature observation without an inter-declaration specification;
- a campaign-authored verdict, a raw Boolean passed directly to a display, or a
  replacement for `deriveClaim`;
- a proof of whole-module correctness, a solver proof, or a `BUG_FOUND`;
- a self-witness probe that observes some other binary rather than the subject.

## 5. Serde `is_f64` under `arbitrary_precision`

The pinned subject is serde_json v1.0.154 at commit
`f51fa15a7015c7d02817a46d2db44c899a0016e8`, tree
`a428bd2128316e398abdf3eec298a208833adf3c`, `src/number.rs` sha256
`5cf1e7e46001fd46860c906d9c353d950632af742cbb7c154049ca22d3925073`.

The adopted documentation-contract proposition is:

```
P_docs  ≡  ∀ n ∈ Number_AP .
            is_f64(n)  ↔  (not is_i64(n) and not is_u64(n))
```

`D = Number_AP` is the set of `Number` values produced from JSON numeric
literals under the `arbitrary_precision` feature. The exact input is
`x0 = 18446744073709551616` (2^64). At the pinned subject:

```
is_i64(x0) = false
is_u64(x0) = false
expected P_docs(x0) = true
observed is_f64(x0) = false
```

`observedBool != expectedBool`, so `P_docs` is `DISPROVED` at `x0`. The
classification is documentation-contract `BUG_SUSPECTED` (the pinned docs at
`src/number.rs:106-113` carry a disclaimer; the requirement source is
`recordedDisclaiming`). It is not a `BUG_FOUND` and not a claim that
`Number::is_f64` is globally incorrect. The implementation-shape proposition
`P_impl` remains `UNKNOWN`.

## 5b. Serde `as_str` under `arbitrary_precision` (2026-12-06)

The same pinned subject and module as §5. The adopted documentation-contract
proposition is:

```
P_as_str  ≡  ∀ s ∈ JSON_number_text_AP .
             as_str(parse(s))  =  plus_preserving_case(s)
```

where `plus_preserving_case(s)` is the input text with only the documented
positive-exponent `+` insertion (the uppercase `E` is preserved). The exact
input is `x0 = "1E5"`. At the pinned subject:

```
as_str(parse("1E5"))       = "1e+5"
expected P_as_str("1E5")   = "1E+5"
```

The uppercase `E` is silently lowercased. `Cargo.toml:80-81` additionally
states JSON -> Number -> JSON is identical to the input, which `"1e+5"` does
not satisfy. `observedBool != expectedBool`, so `P_as_str` is `DISPROVED` at
`x0`. The classification is documentation-contract `BUG_SUSPECTED`; the
requirement source is `recordedDisclaiming`.

Honesty constraint: upstream `tests/test.rs:1072-1079` intentionally expects
`1E999 -> 1e+999`, so this is recorded as a documented-contract contradiction,
not an unconditional implementation bug. The result is not `BUG_FOUND` and not
a global claim about `Number::as_str`. The implementation-shape proposition
remains `UNKNOWN`. The executable acceptance is
`tools/verification/serde_as_str_acceptance.sh`.

## 5c. Serde AP untagged enum under `arbitrary_precision` (2026-12-06)

The same pinned subject as §5. The adopted proposition is:

```
P_ap_enum  ≡  ∀ x ∈ AP_f32 . roundtrip(E::F(x)) = true
```

The exact input is `x0 = E::F(159.1f32)`. At the pinned subject with
`arbitrary_precision`:

```
serde_json::to_string(&E::F(159.1f32)) = "159.1"
serde_json::from_str::<E>("159.1")    = Err("data did not match any variant of untagged enum E")
serde_json::from_str::<f32>("159.1")  = Ok(159.1)
serde_json::from_str::<T>(tagged)     = Err("invalid type: map, expected f32")
```

The AP branch `src/de.rs:109-127` sends `ParserNumber::String` to
`visitor.visit_map(NumberDeserializer)`, so a buffering consumer (untagged or
tagged enum) sees a map instead of a number. The direct `f32` control succeeds;
the tagged control fails, so this is not a generic f32 parse bug. The pinned
subject's only untagged-enum test (`tests/test.rs:593-601`) covers `E::N(i64)`;
it records no f32/AP-number untagged roundtrip promise. `Cargo.toml:76-82`
promises JSON -> `serde_json::Number` -> JSON text identity, not untagged enum
deserialization. The requirement source is `recordedDisclaiming`; the
classification is `BUG_SUSPECTED`, not `BUG_FOUND`.

Target identity: the public consumer path
`serde_json::de::Deserializer::deserialize_any` is a trait-impl method and is
not addressable by the closed LLBC structured-name grammar. The target and
display unit is the addressable AP dispatch
`serde_json::de::ParserNumber::visit`; the exact input and the observation
remain `E::F(159.1f32)`. The external replay acceptance is
`tools/verification/serde_ap_enum_acceptance.sh`; the lane is out-of-subset
`unknown` (named lifetime outside the closed v1 grammar), so
`formalVerificationComplete=false`.

## 6. Preflight (fail-closed)

Before this lane may run, the executable preflight MUST verify all of:

1. the subject directory is clean and read-only for the run;
2. subject commit, tree, and the configured module sha256 equal the pinned
   values (`src/number.rs` by default; `src/de.rs` for the AP enum target);
3. `CARGO_NET_OFFLINE=true` and the required crates are present in the local
   Cargo cache;
4. `AXIOM_CHARON_BIN` resolves and reports the pinned Charon identity
   (`0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)`);
5. the external verification-scope lock is a valid JSON array/object and no
   lock or state write occurs inside the subject tree.

The executable is `tools/verification/serde_isf64_preflight.nim`. It is
read-only and emits a canonical JSON report. A missing or mismatched check is a
`FAIL`; an unreadable or absent tool is `UNKNOWN`. Neither is `PASS`.

For `as_str`, the acceptance harness
`tools/verification/serde_as_str_acceptance.sh` performs the subject-pin and
prepared-host/offline-cache checks (§6.1) before its two cold runs; the lane
reports the Charon identity in its completion record.

## 6.1 Acceptance terminal axes (F4, 2026-12-06)

A prove run has two independent terminal axes. A lane `unknown` or `error` is
never completion; a bare `ax prove` exit status is never sufficient.

| Axis | Required evidence |
|---|---|
| `externalClaimAccepted` | The persisted carrier contains the expected claim/state/report set: claim `clDisproved`, state `display.units[0]` with the adopted overlay, `propositionVerdict=DISPROVED`, `bugAttribution=BUG_SUSPECTED`, `requirementSourceStatus=recordedDisclaiming`, `findingEvidence` with a complete quartet and `machineEstablished=true`, and `ax report --upstream --dry-run` returns `READY`. |
| `formalVerificationComplete` | `state.runOutcome.verificationComplete == true` (and `executionComplete == true`) with `verified`/`error`/`unknown` consistent with the plan. For the pinned AP body this is `false`; the body is outside the closed v1 grammar. |

Acceptance rules:

1. The lane report must be the expected typed result: `charon.ok=true`,
   enumerated coverage, `failedCount=0`, `timeoutCount=0`, `error=0`, and the
   expected `unknown` count (exactly 1 for this target). A lane `error`, a
   non-enumerated coverage, or an unexpected `unknown` is a hard failure.
2. The expected out-of-grammar `unknown` reason must carry the
   `out-of-subset grammar (fail-closed): ` prefix and the
   `outside the closed v1 grammar` marker. It is not an extraction/IO error.
3. `ax prove` exit 1 is the canonical `runOutcome.verdict=FAIL` projection for
   this formal-incomplete lane; it is not completion. Exit 2 (persist/I/O) and
   exit 3 (target resolution) are hard failures.
4. `externalClaimAccepted` and `formalVerificationComplete` are asserted
   separately. A run may be `externalClaimAccepted=true` and
   `formalVerificationComplete=false`; that is the honest `as_str` result.
5. Two cold runs must produce byte-identical claim, state, and report, and an
   equal canonical digest. A dry-run must not change `data/upstream_reports/`.

## 7. Next-slice trigger

The next target is selected only by this frozen rubric; all four checks must
hold:

| # | Check | Authority |
|---|---|---|
| R1 | The mismatch reproduces on the pinned subject (commit + module sha256) and survives the recorded documentation clarification. | probe identity + grounds `anomaly.observationQuartet` |
| R2 | `requirementSourceStatus == "recordedBinding"`. | grounds |
| R3 | `confirmation.grounds.E1` is present and not voided (effective), and the C-quartet is complete. | `assessGrounds` |
| R4 | The claim authority returns `clDisproved` with `solverEvidence=false` and `replayability=true`, in the declared domain, with a minimal code-change hypothesis that does not expand the product contract. | claim projection + review |

Failing any check is a research observation, not a next slice. Severity,
CVE/popularity, "looks wrong", a single failing test, recency, or an open
upstream issue are **not** criteria. A docs-contract mismatch with a recorded
disclaimer stays `BUG_SUSPECTED` and opens no next slice.

Current result: `SPEC-SERDE-ISF64-AP` satisfies R1 but fails R2 and R3
(`recordedDisclaiming`, E1 absent); `SPEC-SERDE-AS-STR-AP` satisfies R1 but
fails R2 and R3 (`recordedDisclaiming`, E1 absent); `SPEC-SERDE-AP-ENUM`
satisfies R1 but fails R2 and R3 (`recordedDisclaiming`, E1 absent). All three
remain `BUG_SUSPECTED` and open no next slice.

## 8. Non-goals

- no new public report field, status value, exit code, certificate, or gate;
- no replacement of `deriveClaim`, the run-verdict authority, or the display
  projection;
- no upstream write and no claim that the upstream project has accepted E1;
- no expansion into Kani/CBMC/Miri/Prusti/Creusot without a separate
  license/hermeticity contract.

## 9. Adoption record (2026-12-05)

- **Adopting authority**: human architect (owner), explicit in-session
  adoption of `P_docs` (2026-12-05).
- **Adopted proposition**: `P_docs` of §5, universal over `Number_AP`.
- **Overlay**: `config/claims/serde_isf64_ap.json`
  (`SPEC-SERDE-ISF64-AP`, `specOrigin: soExplicit`, `canonicalSpecIR` = the
  declared predicate). The overlay is stored under `config/claims/`, not
  `config/spec/`: the VS-2 external-subject registry enumerates
  `config/spec/*.json` and fail-closes on documents that do not name a
  registered capability. The claim overlay is not a lane dispatch document.
- **Requirement source**: `recordedDisclaiming` (the pinned docs disclaimer).
- **Attribution ceiling**: `BUG_SUSPECTED`; `BUG_FOUND` is not claimed.
- **Grounds record**: `data/bug_attribution/SPEC-SERDE-ISF64-AP.json`.
- **Report terminal**: `ax report --upstream --dry-run` only; zero upstream
  writes. `ax prove` remains local/offline.

### 9.1 `as_str` adoption (2026-12-06)

- **Adopting authority**: human architect (owner), explicit in-session
  adoption of `P_as_str` (2026-12-06).
- **Adopted proposition**: `P_as_str` of §5b, universal over
  `JSON_number_text_AP`.
- **Overlay**: `config/claims/serde_as_str_ap.json`
  (`SPEC-SERDE-AS-STR-AP`, `specOrigin: soExplicit`, `canonicalSpecIR` = the
  declared predicate).
- **Requirement source**: `recordedDisclaiming` (`Cargo.toml:80-81` and the
  intentional upstream test expectation at `tests/test.rs:1072-1079`).
- **Attribution ceiling**: `BUG_SUSPECTED`; `BUG_FOUND` is not claimed.
- **Grounds record**: `data/bug_attribution/SPEC-SERDE-AS-STR-AP.json`.
- **Acceptance**: `tools/verification/serde_as_str_acceptance.sh`;
  `externalClaimAccepted=true`, `formalVerificationComplete=false`.
- **Report terminal**: `ax report --upstream --dry-run` only; zero upstream
  writes. `ax prove` remains local/offline.

### 9.2 AP enum adoption (2026-12-06)

- **Adopting authority**: human architect (owner), explicit in-session
  adoption of `P_ap_enum` and the third-target scope (2026-12-06).
- **Adopted proposition**: `P_ap_enum` of §5c, universal over the declared
  `arbitrary_precision` f32 domain; exact input `E::F(159.1f32)`.
- **Target**: `serde_json::de::ParserNumber::visit`, the addressable AP
  dispatch. The public consumer path
  `serde_json::de::Deserializer::deserialize_any` is a trait-impl method and
  is not addressable by the closed LLBC structured-name grammar; it is
  documented as the routing path, not the claim target.
- **Overlay**: `config/claims/serde_ap_enum_ap.json`
  (`SPEC-SERDE-AP-ENUM`, `specOrigin: soExplicit`, `canonicalSpecIR` = the
  declared predicate).
- **Requirement source**: `recordedDisclaiming`
  (`tests/test.rs:593-601`, `Cargo.toml:76-82`, `src/de.rs:109-127`).
- **Attribution ceiling**: `BUG_SUSPECTED`; `BUG_FOUND` is not claimed.
- **Grounds record**: `data/bug_attribution/SPEC-SERDE-AP-ENUM.json`.
- **Producer**: `tools/verification/serde_ap_enum_replay_claim.nim`. The
  artifact digest is path-neutral (`axiom.external-replay-artifact.v1`):
  pinned lock bytes, normalized manifest text, and stdout-only marker body;
  no subject/scratch/state/out absolute path and no generated-lock bytes.
- **Acceptance**: `tools/verification/serde_ap_enum_acceptance.sh` and
  `tests/unit/test_serde_ap_enum_replay_state.nim`;
  `externalClaimAccepted=true`, `formalVerificationComplete=false`.
- **Report terminal**: `ax report --upstream --dry-run` only; zero upstream
  writes. `ax prove` remains local/offline. §7 R2/R3 are not satisfied, so no
  next slice is triggered.

## 10. ax prove display/state wiring (2026-12-05)

The claim projection of §4 is canonical and engine-derived. This section
defines the ONE consumer path that projects it into the existing ax prove
display/state carrier; it does not create a new outcome authority.

**Input.** <AXIOM_STATE_DIR>/claims/*.json. Only documents whose schema is in
the closed envelope set are considered: the legacy
`axiom.serde-isf64-replay-claim.v1` and the common
`axiom.external-replay-claim.v1`. The schema names the envelope, never the
target. The target is selected by `projection.specificationId`; the display
unit is `projection.subjectId`. A new target adds an overlay, a grounds record,
and a probe; it does not add a schema. A new schema is justified only when the
envelope shape/semantics change. A projection is applicable only when all of
the following hold:

1. claim.outcome and projection.outcome are clDisproved;
2. claim.solverEvidence is false and claim.replayability is true;
3. observation.expected and observation.observed are booleans and differ;
4. projection.specificationId equals the specIdentity of an overlay under
   config/claims/*.json that explicitSpecFromOverlay accepts;
5. the overlay's pinned subject is verified against the actual subject
   (probeSubjectIdentity/classifySubjectScope), and the projection's
   subject.commit/subject.moduleSha256 agree with that pin;
6. the grounds document (`data/bug_attribution/<specId>.json`) passes the
   grounds assessment.

**Output.** The existing display v3 + findingEvidence carrier, persisted by
renderPersist to <AXIOM_STATE_DIR>/logs/ax_proof_state.json. The carrier
contains one machine-FAIL row for the replay observation, the adopted overlay
reference (config/claims/<overlay>), the grounds assessment, and the §2.2
quartet line carrier (
replay.subjectGitRef,
replay.treeMerkle,
replay.moduleSha256, input.<key>=<value>, propertyViolated,
replay.verdict, and the reproduction fields). The claim outcome is never
re-derived on this path: claim_authority/evidence_calculus remain its
authority, and buildBugVerdictDisplayJson/assessGrounds remain the ONE
attribution authority.

**Boundary.** ax prove stays local/offline: no gh, no upstream write, and
no new public report field, status, gate, or exit code. A projection that
matches this subject but violates the interface fails closed (internal error);
a projection for another subject or an unadopted specification is not
applicable and leaves behavior unchanged. If several projections match, the
run fails closed. ax report --upstream resolves the adoptedSpecRef
config/claims/... path repo-relatively (the registry basename form under
config/spec/ is unchanged). The accepted envelope set is
`externalReplayClaimSchemas` in `src/cli/axiom_engine.nim`; the legacy is_f64
schema remains accepted for existing artifacts.

**Residual.** Canonical-main reproducibility evidence for the is_f64 path is
`docs/evidence/serde_json_isf64_canonical_prove_2026-12-05.md`; the as_str
pre-merge branch acceptance is
`docs/evidence/serde_json_as_str_canonical_prove_2026-12-06.md`. The AP enum
pre-merge acceptance is `tools/verification/serde_ap_enum_acceptance.sh`; its
canonical-main evidence is
`docs/evidence/serde_json_ap_enum_canonical_prove_2026-12-06.md`. The
docs-contract divergences remain BUG_SUSPECTED; no BUG_FOUND is claimed.


**Typed claim overlay (2026-12-19)**: an explicit overlay may declare
`typedClaims` as an array of `{role: "pre"|"post", ir: "<serializeIRExpr>"}`
entries. `explicitSpecFromOverlay` parses each `ir` with `parseIRExpr` under
complete-consumption validation, recomputes types, requires a Bool-typed
canonical serialization, and rejects quantifier syntax, non-canonical text, and
`boUnsupported`. Typed entries populate `rawPreConditions`/`rawPostConditions`;
their role-tagged digest enters `specIdentity` so pre/post swaps have distinct
identities. When both `typedClaims` and `canonicalSpecIR` are present they must
match exactly. Legacy untyped `canonicalSpecIR` overlays remain accepted with an
empty typed digest (zero identity drift).
