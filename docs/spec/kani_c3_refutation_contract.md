# Kani C3 Refutation Backend Contract (`SPEC-SERDE-ISF64-AP`)

- **Status**: adopted 2026-12-10 (ADR-0056), Phase F exception for one bounded
  backend only.
- **Authority**: human Architect, in-session approval; no second reviewer is
  claimed.
- **Claim**: `config/claims/serde_isf64_ap.json` (`SPEC-SERDE-ISF64-AP`).
- **Attribution ceiling**: `BUG_SUSPECTED` / `recordedDisclaiming`. `BUG_FOUND`
  is not reachable from this contract.
- **Related**: ADR-0056, `docs/spec/external_replay_claim_contract.md` §5,
  `docs/spec/formal_witness_lane_contract.md`,
  `docs/adr/0047-cert218-reading-decision.md` (`DECISION-0830`).

## 1. Proposition and exact input

The adopted documentation proposition is:

```
P_docs  ≡  ∀ n ∈ Number_AP .
            is_f64(n)  ↔  (not is_i64(n) and not is_u64(n))
```

`Number_AP` is the set of `Number` values produced from JSON numeric literals
under `serde_json/arbitrary_precision`. The exact witness is
`json_number_literal = "18446744073709551616"` (2^64):

```
is_i64(x0) = false
is_u64(x0) = false
expected P_docs(x0) = true
observed is_f64(x0) = false
```

The claim is a documentation-contract contradiction, not a memory-safety defect
and not a claim that `as_f64` is broken. The pinned subject is
`serde_json 1.0.154`; the claim overlay pins the source commit and module
digest. The prior art is upstream issue `#1374` / PR `#1377`; this contract adds
no novelty claim.

## 2. Harness and instrument identity

For the `c3` profile, the only admitted harness is:

```
harnesses::c3_documented_iff
```

with cargo feature `arbitrary_precision`. The exact assertion is:

```
assertion failed: n.is_f64() == !n.is_i64() && !n.is_u64()
```

The harness file is `src/lib.rs`, line 41. A second harness,
`harnesses::c3_witness_2p64`, is a control; it must succeed.

Admitted identities, read from the actual Kani `0.68.0` JSON export:

| Instrument | Meaning | Required identity |
|---|---|---|
| Kani | model checker | `0.68.0` |
| CBMC | bounded model checker backend | `6.11.0 (cbmc-6.11.0)` |
| rustc (instrument) | Rust compiler used by Kani | `rustc 1.100.0-nightly (8925ea358 2026-08-20)` |
| solver | SAT solver backend | `cadical` |
| target | compilation target triple | `x86_64-unknown-linux-gnu` |
| JSON schema | exported metadata schema | `metadata.version == "1.0"` |

The instrument rustc is not the repository's host rustc. The identity recorded
in the JSON `tools` block is authoritative for the instrument; a host
`rustc -V` value must not be substituted for it.

## 3. Acquisition and fail-closed bundle verification

Source: GitHub release `kani-0.68.0`, the
`x86_64-unknown-linux-gnu` asset. Expected SHA-256:

```
32e2b484d73ede0bbf64a2cf0879c4259422497d8aec4ee67d448de9ae7843d3
```

Kani `0.68.0`'s installer does not verify this digest (GitHub publishes it as
release-asset metadata). Therefore the Axiom execution boundary must implement
the verification itself.

**One-line rule:** pin the expected digest from trusted release metadata →
download to the tool cache → compute SHA-256 → compare the full digest → only
on an exact match extract/install/execute; any download, hash, or comparison
failure aborts before Kani invocation, state write, report, or certificate.

The expected digest must not be replaced by a runtime-discovered digest. A
cached bundle is usable only when it re-verifies against the pinned digest; a
mismatch is fail-closed, not a cache miss that silently re-downloads and
continues.

Execution is bound to the verified extraction: the lane invokes the extracted
`cargo-kani` (a link to the extracted `kani-driver`) and creates the
`toolchain` link named by `rust-toolchain-version`. The host `cargo-kani`
proxy, an unverified `~/.kani` installation, and a stale extracted tree must
never be the executed installation.

## 4. JSON schema and exit semantics

The Kani `0.68.0` export uses these top-level keys:

```
metadata, project, tools, harness_metadata, error_details,
property_details, cbmc, verification_results, coverage
```

Required parse points:

- `verification_results.summary.failed == 1`
- `verification_results.summary.successful == 0`
- `verification_results.results[]` has exactly one result with
  `status == "Failure"`
- `error_details[]` has `error_type == "assertion_failure"` and
  `failed_properties_type == "PanicsOnly"`
- one failing check has `description` equal to the exact assertion above,
  `category == "assertion"`, `location.file == "src/lib.rs"`, and
  `location.line == "41"`
- `cbmc[].configuration.solver == "cadical"`
- `tools.kani`, `tools.cbmc`, `tools.rustc`, and
  `metadata.target` match §2

Exit codes are diagnostic only. In Kani `0.68.0`, a default run returns `1` on
this verification failure, but `--quiet` returns `0` on the same failure. The
lane must never use `--quiet`, and the parser must not treat exit `0` as
success or exit `1` as proof of the expected failure. Missing, stale, or
malformed JSON is fail-closed. The JSON export is unstable across Kani
releases; the parser is pinned to `0.68.0` and must reject a different
`metadata.kani_version`.

## 5. Backend selection and CLI contract

`ax prove` selects the backend explicitly:

```
ax prove --project <cargo-harness-project> \
         --target harnesses::c3_documented_iff \
         --backend kani \
         --features arbitrary_precision
```

- `--backend` defaults to the existing Charon lane; accepted values are the
  closed set `charon|kani`.
- `--features` is a comma-separated cargo feature set. It is only meaningful
  for the Kani backend and is passed to Kani as `--features`. Feature-gated
  harnesses that are not enabled are not a Kani failure; they are an invalid
  invocation.
- `--target` is one exact fully-qualified harness name. Multiple targets are
  out of scope for this contract.
- A missing `Cargo.toml`, missing `Cargo.lock`, unresolvable target, missing
  `AXIOM_STATE_DIR`, or explicit `--backend kani` without Kani is
  `INVALID_INPUT`; there is no fallback to Charon.
- The existing `ax prove` surface remains JSON-less. JSON is read through
  `ax report --json`.

## 6. Canonical mapping

The lane builds raw canonical accounting and submits it to VDA. The lane must
not assign `runOutcome.verdict`.

| Observation description from the tool output | Canonical accounting unit submitted to VDA | Run outcome recorded by the report |
|---|---|---|
| Exact expected assertion failure | REQUIRED / UNSATISFIED / ATTEMPTED / fresh; `proofFailedCount=1` | `verdict=FAIL`, `basis=DISPROVED`, `gateVerdict=FAIL`, `verificationComplete=false` |
| Kani `Success` on the docs assertion | REQUIRED / PENDING / ATTEMPTED | `INCONCLUSIVE`; no positive claim, no PASS |
| Any other failure, timeout, unsupported, solver error | REQUIRED / PENDING / ATTEMPTED or an input error | `INCONCLUSIVE`; never `FAIL` from an unclassified instrument failure |
| Tool/identity/schema mismatch | no canonical unit | `INVALID_INPUT` / operational failure; no report claiming a verdict |
| `--quiet` or exit-only evidence | no canonical unit | rejected; exit status is not evidence |

`verificationComplete` stays `false` for the refutation. A refuted proposition is
an unsatisfied unit; flipping it to `true` would corrupt the field.

The one unit id is the claim id `SPEC-SERDE-ISF64-AP`. The node report carries
`status="failed"`, `cacheHit=false`, and the observed assertion metadata. The
canonical audit must show `requiredCount=1`, `unsatisfiedCount=1`,
`attemptedCount=1`, `proofFailedCount=1`, and `satisfiedByFresh=0`.

## 7. State and report

The lane persists the canonical state at:

```
$AXIOM_STATE_DIR/logs/ax_proof_state.json
```

using the same canonical state projection as `renderPersist`:
`renderLegacyReport(runResult, preRun, projections)` followed by
`persistAxProofState(statePath, reportJson)` with no optional display/evidence
blocks. `ax report --json --state-file <path>` must read that state and:

- exit `1`;
- report `runOutcome.verdict == "FAIL"`;
- report `runOutcome.gateVerdict == "FAIL"`;
- report `runOutcome.verificationComplete == false`;
- retain the canonical unit row and the raw instrument evidence reference.

A state produced by a different instrument identity, a missing JSON export, or
an unparseable export is fail-closed. The read path may re-decide through the
existing VDA read-path; it must not accept a summary-only document as success.

## 8. Zero-footprint and evidence

The harness project is not modified. The lane runs against a copy or with
`CARGO_TARGET_DIR` under the Axiom state root; the copy excludes `.git` and
target outputs. The original harness source, `Cargo.toml`, and `Cargo.lock`
before/after hashes must be identical.

The persisted evidence records:

- the claim id and overlay path;
- subject `serde_json 1.0.154`; `Cargo.lock` package version and checksum;
- harness source SHA-256 and the exact target/features; harness and Cargo file
  hashes are computed over LF-canonical text, so a CRLF checkout yields the
  same evidence;
- Kani, CBMC, rustc, solver, and JSON schema identities from the JSON;
- the raw JSON and log SHA-256, plus the expected assertion and location;
- the bundle SHA-256 and the verification decision;
- `formalVerificationComplete=false`, `attributionCeiling=BUG_SUSPECTED`.

No binary, bundle, cache, or subject copy is committed.

## 9. CI

Local WSL2 `ax prove --backend kani` + `ax report --json` is the first
acceptance gate. CI is a separate follow-up, not part of the local acceptance.
The 2026-12-11 landing adds the CI lane against the checked-in fixture; the
local acceptance authority is unchanged.

If CI is added later, the Kani check must be a lane job joined by the existing
`readiness-verdict` requirement, never a job inside the `admission-check`
aggregate (its VS-0 job universe is pinned). The required-context count remains
seven. The change must use the manual merge lane/owner approval required by the
Architect; the workflow's CONTROLLED/App-trust-surface classification is not
permission to bypass that requirement. An `INFEASIBLE` Kani run must be mapped
explicitly (not silently skipped), and an unasserted job is a dead gate.

## 10. Non-goals

No general Rust support; no positive Kani proof; no Kani in the Charon lane;
no Kani in the formal-witness lane or any other lane; no new required check;
no certificate minting; no `BUG_FOUND`; no upstream write; no change to the
claim attribution or the replay lane's terminal.

## 11. Documentation

- The official Kani release notes for version 0.68.0 are available at the [Kani releases page](https://github.com/model-checking/kani/releases/tag/kani-0.68.0).
- The Kani JSON export format is documented in the [Kani RFC directory](https://github.com/model-checking/kani/tree/main/rfc).
- The Kani 0.68.0 exit-code behavior is implemented in the [Kani harness runner](https://github.com/model-checking/kani/blob/kani-0.68.0/kani-driver/src/harness_runner.rs).
- The GitHub release-asset digest API is documented in the [GitHub REST API reference](https://docs.github.com/en/rest/releases/assets?apiVersion=2022-11-28).
- The CBMC license is available in the [CBMC repository](https://github.com/diffblue/cbmc/blob/develop/LICENSE).
- The pinned 0.68.0 lane quirks are recorded in [docs/spec/kani_c3_refutation_quirks.md](docs/spec/kani_c3_refutation_quirks.md).
- Claim overlay: `config/claims/serde_isf64_ap.json`
- ADR: `docs/adr/0056-kani-c3-refutation-backend.md`

## 12. Adoption

Adopted in-session by the human Architect on 2026-12-10 with blanket approval
for the permission-gated implementation. Implementation branch:
`workstream/kani-c3-refutation`. The contract is closed except for amendments
approved by the Architect; the default Charon lane and every other lane remain
outside it.

2026-12-11 amendment: §7 names the actual canonical projection and §9 records
the CI lane follow-up, both under the Architect approval in
`docs/evidence/kani_c3_authority_approval_2026-12-11.md`.

## 13. Second admitted profile: `SPEC-SERDE-ENUM-LINE-1375` (2026-12-14)

Adopted in-session by the human Architect on 2026-12-14, together with the
blanket approval for the permission-gated implementation. This section is an
amendment to the closed contract and is the only added profile; the C3 profile
in §1-§12 is unchanged.

### 13.1 Profile identity

| Field | Value |
|---|---|
| Claim id | `SPEC-SERDE-ENUM-LINE-1375` |
| Overlay | `config/claims/serde_enum_line_1375.json` |
| Harness | `harnesses::issue_1375_enum_string_drops_position` |
| Control harness | `harnesses::control_enum_string_yields_zero_position` |
| Cargo feature | none (`--features` is omitted) |
| Expected assertion | `assertion failed: err.line() == 1` |
| Assertion location | `src/lib.rs:85` |
| Evidence schema | `axiom.kani-enum-line-1375-evidence.v1` |
| Fixture project | `tests/fixtures/rust/kani/serde_json_1375` |
| State paths | refutation: `<state>/logs/ax_proof_state.json`; control: `<state>/logs/kani-1375-control/ax_proof_state.json` |

### 13.2 Proposition and observation

The adopted proposition is the pinned documentation contract for
`Error::line()`/`Error::column()` on the enum unit-variant rejection path:

```
P_line  ≡  line(parse_error(deserialize_enum("Frog", Animal)))
             = 1
```

where the input text is exactly `"Frog"` (one line) and `Animal` is a
two-variant enum whose `Frog` variant is a tuple variant
(`Frog(String, Vec<isize>)`). The pinned docs state that
`Error::line()` is the one-based line at which the error was detected and that
characters in the first line are in line 1.

Observed at the pinned subject: the error is
`invalid type: unit variant, expected tuple variant`, classified `Data`, with
`(line, column) = (0, 0)`. The control harness asserts the documented
`(0, 0)` observation and must succeed.

The root cause is a missing `fix_position` call in the enum branch of
`src/de.rs`: the `Some(b'"') => visitor.visit_enum(UnitVariantAccess::new(self))`
branch does not wrap visitor errors with `fix_position`, while every sibling
`deserialize_*` branch does. The visitor error therefore reaches `make_error`
without an ` at line N column M` suffix, and `parse_line_col` finds no position
and records `(0, 0)`.

### 13.3 Harness abstraction and observation equivalence (caveat)

The admitted harness does not call `serde_json::from_str::<Animal>` and does
not call `de::Error::invalid_type` directly:

- It calls `Deserializer::deserialize_enum("Animal", &["Dog", "Frog"], visitor)`
  on a `Deserializer::from_str("\"Frog\"")`.
- Its visitor consumes the variant seed and returns
  `de::Error::custom("invalid type: unit variant, expected tuple variant")`,
  the exact final message that `invalid_type(Unexpected::UnitVariant,
  &"tuple variant")` produces.

The observation equivalence at the `Error` boundary is argued from the pinned
source: `invalid_type` builds `format_args!("invalid type: {}, expected {}",
JsonUnexpected(unexp), exp)`; with `Unexpected::UnitVariant` (`"unit variant"`)
and `&"tuple variant"` this is exactly the harness message; both the builder
and `custom` funnel into `Error::custom`, which calls `make_error(msg)`, whose
`parse_line_col` (looking for the literal `" at line "`) finds no position on
the enum branch and returns `(0, 0)`. So the final `Error` value, the
`Category`, and `(line, column)` are the same as the `from_str` path.

The full `from_str::<Animal>` path and the `invalid_type` builder do not
complete under Kani `0.68.0` within the measured budget: the run was stopped at
`600 s` with no `--export-json` produced, which is recorded as
`INFEASIBLE_WITHIN_600S` for this exact instrument, subject, harness, and
budget, not as a general tool limit. The measured cost driver is the `serde_json` error-construction path, not
parsing and not float formatting. Each variant below is a separate Cargo
project sharing the same lockfile, default unwind 64 unless noted. The
canonical harness that calls `deserialize_enum` then `Error::custom` with a
fixed message completes in about sixteen seconds and reports one failing
check. The full `serde_json::from_str::<Animal>` path does not complete in
three hundred seconds. A harness that calls only
`Error::invalid_type(Unexpected::UnitVariant, _)` with no parser at all also
does not complete in three hundred seconds. A harness that builds a
`format_args!` value and scans it with `rfind(" at line ")` does not complete
in two hundred forty seconds. By contrast, `Error::custom` with a static
string completes in about fifteen seconds, and a static `String` scanned by the
same `rfind` completes in about thirteen seconds.

The variants that contain no float formatting at all still fail to complete,
while the static-string variants complete in seconds. The earlier attribution
to the grisu `format_shortest_opt` float-to-decimal path is therefore not
supported. The admitted harness remains on the `deserialize_enum` path because
`Error::custom` with a static message is the cheap observation that reaches
the same `make_error`/`parse_line_col` result. This is a tool-behaviour
caveat, not a soundness claim about the subject. The abstraction is recorded
in the claim overlay's `semanticCaveats`.

### 13.4 Admissibility rules

- Only the two harnesses in §13.1 are admitted. A control harness can never be
  admitted as a refutation (`validateFailureFor` rejects it explicitly).
- A refutation must carry exactly one failing check; any `Undetermined` check
  or any `unwind`-category failure is rejected (`INCONCLUSIVE`, not `FAIL`).
  This is stricter than §4 and is applied to both profiles.
- The control harness result must be a `Success` envelope; otherwise the control
  is `INCONCLUSIVE`.
- Feature discipline: the profile's cargo feature is fixed. A profile with no
  feature rejects a non-empty `--features`; the C3 profile still requires
  exactly `arbitrary_precision`.
- Attribution ceiling stays `BUG_SUSPECTED` with
  `requirementSourceStatus = recordedDisclaiming`; `BUG_FOUND` is not reachable
  from this profile.

### 13.5 Evidence gate

`tools/ci/kani_c3_evidence_gate.nim` accepts `--profile c3|enum-line-1375`
(default `c3`). For `enum-line-1375` the asserted identity, schema, and
overlay are the §13.1 values; the C3-specific harness source hashes are not
required because the #1375 fixture is a separate checked-in project. Everything
else (instrument identity, bundle SHA-256, subject `serde_json 1.0.154`, solver,
zero-footprint, raw/log SHA-256 binding, state/report digest equality) is
enforced unchanged.

### 13.6 Acceptance

Local WSL2 is the first acceptance gate, as in §9. Acceptance is:
`ax prove --backend kani --project tests/fixtures/rust/kani/serde_json_1375
--target harnesses::issue_1375_enum_string_drops_position` exits `1` with
`KANI_C3=FAIL`; the control harness exits `0` with `KANI_CONTROL=SUCCESS`;
`ax report --json` reports `runOutcome.verdict == "FAIL"`,
`runOutcome.verificationComplete == false`, and
`runAccounting.proofFailedCount == 1`; the evidence gate passes for
`--profile enum-line-1375`. No new required CI context is created by this
profile; a CI lane for it, if added later, follows the §9 rules.

