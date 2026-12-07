# serde_json `Number::as_str` — external replay claim acceptance (2026-12-06)

**Scope**: verify that the common-envelope external replay claim for
`Number::as_str` under `arbitrary_precision` produces a reproducible
`ax prove` state and that `ax report --upstream --dry-run` consumes it with
zero upstream writes. This is the second target on the external replay lane;
it must not claim `BUG_FOUND`.

**Branch base**: `48dadf312c81977b64d81c64361a52ac6c0cadb9` (merge of PR
#1048, PR-C). **PR base at merge**: `1771b3c167fe9c3762680e1ee1d20fcb7aa62419`
(merge of PR #1051). **Canonical main**: `be21ba5a748d8e3b5fc532e6e3c5ccba3d922ebd`
(merge of PR #1053). The branch acceptance run was on
`feat/serde-as-str-external-claim`; the lane-path source change is the closed
envelope set in `src/cli/axiom_engine.nim` plus the `as_str`
overlay/grounds/probe. The acceptance script is the post-merge gate; its
canonical-main result is recorded below.

**Subject**: the serde_json crate at version 1.0.154, prepared from the pinned
revision below.

```text
commit f51fa15a7015c7d02817a46d2db44c899a0016e8
tree a428bd2128316e398abdf3eec298a208833adf3c
src/number.rs sha256 5cf1e7e46001fd46860c906d9c353d950632af742cbb7c154049ca22d3925073
```

The prepared clone `/tmp/serde_determinism_audit/subject` was clean before and
after both runs; its `Cargo.lock` sha256 is
`192c7e551ae720b9aea72611d53f37006b0ff38bc54652dd9af13fc5b6cce5a7`.

## Environment

- Nim `2.2.10`; Charon `0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)`.
- rustc/cargo `1.100.0-nightly`; `CARGO_NET_OFFLINE=true` for every run.
- Native `gh` (Windows client through a PATH wrapper) for the dry-run
  reporter reads.
- Prepared-host/offline-cache precheck: `cargo fetch --offline --locked` PASS;
  `trybuild 1.0.126`, `toml 1.2.3+spec-1.1.0`, `indexmap 2.14.2`.
- Prepared host binaries: `bin/ax` from `make build`; the claim producer was
  built with:

  ```text
  nim c -d:release --out:bin/serde_as_str_replay_claim \
    tools/verification/serde_as_str_replay_claim.nim
  ```

- Read-only preflight: `bin/serde_isf64_preflight` from
  `make bin/serde_isf64_preflight`
  (`tools/verification/serde_isf64_preflight.nim` +
  `tools/verification/serde_preflight_cargo.nim`). It verifies the pinned
  subject, `CARGO_NET_OFFLINE=true`, the locked Crates.io cache closure, the
  pinned Charon identity, and the external scope lock; it never invokes cargo
  and never writes.

## Procedure (two cold runs, separate state roots)

```sh
export PATH=/tmp/ghbin:$PATH   # native gh wrapper on this host
tools/verification/serde_as_str_acceptance.sh \
  --subject /tmp/serde_determinism_audit/subject \
  --work /tmp/serde_as_str_accept
```

`--preflight` defaults to `$REPO_ROOT/bin/serde_isf64_preflight`. The harness
invokes it once before the subject-pin prechecks and once per run state, always
with `--subject`, `--state-root` (containing
`data/verification_scope.lock`), `--lock`, `--charon "$(command -v charon)"`,
`--cargo-home "${CARGO_HOME:-$HOME/.cargo}"`, and `--json`. A missing or
non-executable binary, a non-zero exit, a non-`PASS` status, or unparsable JSON
is an immediate `FAIL`.

Before the loop the script runs the executable preflight once, then the
subject-pin/cleanliness and prepared-host/offline-cache precheck. For `X` in
`{a, b}` it then performs:

```sh
1. executable preflight (PASS required) for the run state;
2. bin/serde_as_str_replay_claim -> state/claims/serde_as_str_replay_claim.json;
3. AXIOM_STATE_DIR=... AXIOM_ROOT=... AXIOM_CHARON_BIN=... bin/ax prove \
     --project ... --target serde_json::number::Number::as_str;
4. bin/ax report --upstream --dry-run --json --state-file ...;
5. bin/ax report --canonical-digest --state-file ...;
6. F4 assertions, byte-identical reruns, zero upstream writes, subject clean.
```

### Fail-closed preflight controls

The preflight closure check reads the pinned subject's `Cargo.lock` and, for
every package with a `source = "registry+..."` line (46 packages here), requires
either `registry/cache/*/<name>-<version>.crate` or
`registry/src/*/<name>-<version>/` under `--cargo-home`
([Cargo home layout](https://doc.rust-lang.org/cargo/guide/cargo-home.html#directories)).
Negative controls observed on the prepared host:

```text
# prepared host: all 46 locked crates present
bin/serde_isf64_preflight --subject ... --charon "$(command -v charon)" \
  --cargo-home "$HOME/.cargo" --json
=> status=PASS, exit=0, "cargo.registry: all 46 locked crates present"

# empty temporary CARGO_HOME (registry/cache + registry/src dirs only)
bin/serde_isf64_preflight ... --cargo-home "$TMP/empty_cargo" --json
=> status=FAIL, exit=1, "46 of 46 locked crates missing: <name>-<version>, ..."

# wrong charon binary
bin/serde_isf64_preflight ... --charon /bin/false --json
=> status=UNKNOWN, exit=2, "charon.identity: charon version failed"

# acceptance harness with a preflight that exits 1 / prints status FAIL /
# prints non-JSON (all exit 0 for the latter two): rejected before any
# claim-producer or ax prove invocation.
```

Deterministic coverage: `tests/verification/test_serde_preflight_fail_closed.nim`
(pure lock/cache closure fixtures, the four harness rejection paths, and the
prepared-host PASS/empty-cache/wrong-charon controls when the prepared host is
present).

## F4 terminal axes (explicit)

| Axis | Observed |
|---|---|
| lane | `charon.ok=true`; target `unknown` with `out-of-subset grammar (fail-closed): ... outside the closed v1 grammar`; coverage `total=2301 addressable=1 unknown=1 error=0`; summary `verified=0 failed=0 unknown=1 error=0`; no timeout/error. |
| `ax prove` exit | `1` — the canonical `runOutcome.verdict=FAIL` projection for the formal-incomplete lane, not completion. |
| `externalClaimAccepted` | `true` — claim/state/report agree; dry-run `READY`. |
| `formalVerificationComplete` | `false` — the pinned AP body is outside the closed v1 grammar. |

A bare exit 0 or the formal-incomplete exit 1 is never treated as completion;
the script asserts the lane/state/report set independently.

## Observations

- Claim: `clDisproved`, `solverEvidence=false`, `replayability=true`,
  `specificationId=fae4894940b8b1f5261ccf6cfef8256a14e15aa590f78e4c623ced35c67c1e77`;
  schema `axiom.external-replay-claim.v1`; observation `"1E5" -> "1e+5"`,
  expected `true`, observed `false`; the observation carries the honest
  `character` and `upstreamTestExpectation`.
- Claim file: 1607 bytes, sha256
  `187b3b881237e35683269c86be18509587a16fd54890be3c6e3f3a17e586a98f`;
  byte-identical across runs.
- State: 9387 bytes, sha256
  `5b3a068ca0d2a7d0fec51f200e0b4f9c3d02385341340cc88655dd7a92b793be`;
  byte-identical across runs. `ax report --canonical-digest` =
  `9b61ae5e5b3c71aa508ab20564f6f660d1b6dd171d34dffe104d53f0fe62bff5`;
  the state's internal `canonicalRunDigest` =
  `4aca137441695b3a0b5f92aaed4b4787e64234cf4b412932fe3e76458ffde4db`.
- State content:
  - `display.schemaVersion = bug-verdict-display-v3`, one unit;
  - target `serde_json::number::Number::as_str`;
  - adopted spec `SPEC-SERDE-AS-STR-AP` at
    `config/claims/serde_as_str_ap.json`;
  - `propositionVerdict = DISPROVED`, `bugAttribution = BUG_SUSPECTED`,
    `requirementSourceStatus = recordedDisclaiming`, 3 grounds refs;
  - `findingEvidence[target]`: `claimOutcome=clDisproved`,
    `rowStatus=failed`, `machineVerdict=FAIL`, `machineEstablished=true`,
    10 quartet lines, `quartetPayloadDigest=86b9b08578d7c4848d6c92b59215b1f0beb37c922315235344fc309006498486`,
    subject pins;
  - `runOutcome`: `verdict=FAIL`, `executionComplete=true`,
    `verificationComplete=false`.
- Report: 473 bytes, sha256
  `fecadaf9294ed2f19cf88d859ba3ca5b58e2ccd377506a6c16cf436dce04b565`;
  byte-identical across runs; `dryRun=true`, one result, `status=READY`,
  `requestedRepository=resolvedRepository=serde-rs/json`. The report's
  `findingKey` is a synthetic Axiom identifier, not a credential; the report
  sha256 above pins the exact artifact.
- Upstream writes: `data/upstream_reports/` count 2 before and after; zero
  writes. Subject clean after both runs.
- Unit tests: `make test-fast-one
  T=tests/unit/test_serde_as_str_replay_state.nim` PASS; `make test-fast-one
  T=tests/unit/test_serde_isf64_replay_state.nim` PASS (legacy schema
  regression); `tests/unit/test_bug_attribution_display.nim` PASS with
  `AXIOM_ROOT` set (0 FAILED).

## Trust boundary

- The engine consumes `state/claims/*.json`; it never re-derives `clDisproved`.
- The adopted overlay is selected by `projection.specificationId`; the schema
  is the common envelope, not the target.
- The subject pin (commit/module sha256) is re-probed; grounds pass
  `assessGrounds`; the display says `BUG_SUSPECTED` only.
- The Rust lane reports the AP body as out-of-grammar `unknown`; the external
  replay lane is the declared local exception (`solverEvidence=false`,
  `replayability=true`).
- The run made no upstream write and no subject write, and it introduced no
  new public report field, status, exit code, or gate.

## Honesty / residual

- `BUG_FOUND` is not claimed: `recordedDisclaiming` and no effective E1.
- Upstream `tests/test.rs:1072-1079` intentionally expects `1E999 -> 1e+999`;
  the finding is a documented-contract contradiction (`clDisproved`), not an
  unconditional implementation bug.
- `formalVerificationComplete=false`: the AP body is outside the certified
  v1.5 grammar; no Z3/Lean formal completion is claimed. The external replay
  observation is the evidence lane.
- F1 (claim identity path dependence) and full pinned-lock hermetic
  provisioning remain open follow-ups. F3 (preflight fail-open) is closed by
  the executable preflight invocation in the acceptance harness and the
  read-only Cargo cache closure check; the recorded claim/state/report hashes
  and terminal axes above are unchanged.

## Acceptance output

```text
PASS: serde_json as_str external replay claim acceptance
  subject=/tmp/serde_determinism_audit/subject
  target=serde_json::number::Number::as_str
  claim_outcome=clDisproved
  requirement_source_status=recordedDisclaiming
  bug_attribution=BUG_SUSPECTED
  proposition_verdict=DISPROVED
  lane_exit=1
  lane_charon_ok=true
  lane_unknown=1
  lane_error=0
  formal_verification_complete=false
  external_claim_accepted=true
  report_status=READY
  claim_sha256=187b3b881237e35683269c86be18509587a16fd54890be3c6e3f3a17e586a98f
  state_sha256=5b3a068ca0d2a7d0fec51f200e0b4f9c3d02385341340cc88655dd7a92b793be
  report_sha256=fecadaf9294ed2f19cf88d859ba3ca5b58e2ccd377506a6c16cf436dce04b565
  canonical_digest=9b61ae5e5b3c71aa508ab20564f6f660d1b6dd171d34dffe104d53f0fe62bff5
  subject_clean=true
  upstream_writes=0
```

## Post-merge canonical-main acceptance

After PR #1053 merged at `be21ba5a`, the acceptance script was run from a
detached worktree at that merge commit with a fresh work directory. It
exited `0`, printed `PASS`, and reproduced the claim, state, report, and
canonical-digest hashes above byte for byte; `subject_clean=true` and
`upstream_writes=0`. The two terminal axes are unchanged:
`external_claim_accepted=true`, `formal_verification_complete=false`.

After PR #1055 (F3 preflight fail-closed) merged at `29259b3d`, the
acceptance script was run from a detached worktree at that merge commit with a
fresh work directory (`/tmp/serde_as_str_accept_main`). The preflight was
invoked by the harness and printed `PASS`; the run exited `0`, printed `PASS`,
and again reproduced the claim, state, report, and canonical-digest hashes
above byte for byte; `subject_clean=true` and `upstream_writes=0`. The two
terminal axes and the producer/claim identity are unchanged:
`external_claim_accepted=true`, `formal_verification_complete=false`.
