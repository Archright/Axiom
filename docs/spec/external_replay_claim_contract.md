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

## 6. Preflight (fail-closed)

Before this lane may run, the executable preflight MUST verify all of:

1. the subject directory is clean and read-only for the run;
2. subject commit, tree, and `src/number.rs` sha256 equal the pinned values;
3. `CARGO_NET_OFFLINE=true` and the required crates are present in the local
   Cargo cache;
4. `AXIOM_CHARON_BIN` resolves and reports the pinned Charon identity
   (`0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)`);
5. the external verification-scope lock is a valid JSON array and no lock or
   state write occurs inside the subject tree.

The executable is `tools/verification/serde_isf64_preflight.nim`. It is
read-only and emits a canonical JSON report. A missing or mismatched check is a
`FAIL`; an unreadable or absent tool is `UNKNOWN`. Neither is `PASS`.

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
(`recordedDisclaiming`, E1 absent), so it remains `BUG_SUSPECTED` and opens no
next slice.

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

## 10. x prove display/state wiring (2026-12-05)

The claim projection of §4 is canonical and engine-derived. This section
defines the ONE consumer path that projects it into the existing x prove
display/state carrier; it does not create a new outcome authority.

**Input.** <AXIOM_STATE_DIR>/claims/*.json. Only documents whose schema is
exactly xiom.serde-isf64-replay-claim.v1 are considered. A projection is
applicable only when all of the following hold:

1. claim.outcome and projection.outcome are clDisproved;
2. claim.solverEvidence is alse and claim.replayability is 	rue;
3. observation.expected and observation.observed are booleans and differ;
4. projection.specificationId equals the specIdentity of an overlay under
   config/claims/*.json that explicitSpecFromOverlay accepts;
5. the overlay's pinned subject is verified against the actual subject
   (probeSubjectIdentity/classifySubjectScope), and the projection's
   subject.commit/subject.moduleSha256 agree with that pin;
6. data/bug_attribution/<specId>.json passes ssessGrounds.

**Output.** The existing display v3 + findingEvidence carrier, persisted by
enderPersist to <AXIOM_STATE_DIR>/logs/ax_proof_state.json. The carrier
contains one machine-FAIL row for the replay observation, the adopted overlay
reference (config/claims/<overlay>), the grounds assessment, and the §2.2
quartet line carrier (eplay.subjectGitRef, eplay.treeMerkle,
eplay.moduleSha256, input.<key>=<value>, propertyViolated,
eplay.verdict, and the reproduction fields). The claim outcome is never
re-derived on this path: claim_authority/evidence_calculus remain its
authority, and uildBugVerdictDisplayJson/ssessGrounds remain the ONE
attribution authority.

**Boundary.** x prove stays local/offline: no gh, no upstream write, and
no new public report field, status, gate, or exit code. A projection that
matches this subject but violates the interface fails closed (internal error);
a projection for another subject or an unadopted specification is not
applicable and leaves behavior unchanged. If several projections match, the
run fails closed. x report --upstream resolves the doptedSpecRef
config/claims/... path repo-relatively (the registry basename form under
config/spec/ is unchanged).

**Residual.** Canonical-main reproducibility evidence for this path is a
separate follow-up. The docs-contract divergence remains BUG_SUSPECTED; no
BUG_FOUND is claimed.
