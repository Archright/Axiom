# serde_json AP enum — external replay claim acceptance (2026-12-06)

**Scope**: verify that the common-envelope external replay claim for
`ParserNumber::visit` under `arbitrary_precision` produces a reproducible
`ax prove` state and that `ax report --upstream --dry-run` consumes it with
zero upstream writes. This is the third target on the external replay lane; it
must not claim `BUG_FOUND`.

**Branch base**: `7fa7bf233373d961599604b483200bd3ecd8fd98` (parent of the
acceptance commit). **PR base at merge**: `45db99941cb99070b104b33e8aa89603657e3a54`
(merge of PR #1065). **Canonical main**: `a12deabf4f3e6e1eeda3ca68df04ef59d56af2aa`
(merge of PR #1065, 2026-12-06T12:52:04Z). The branch acceptance run was on
`feat/serde-ap-enum-external-claim` at `bbd1edb666c1caee7e2f7dc270947847afc54844`;
the canonical-main result below is from the merged tree.

**Subject**: the serde_json crate at version 1.0.154, prepared from the pinned
revision below.

```text
commit f51fa15a7015c7d02817a46d2db44c899a0016e8
tree a428bd2128316e398abdf3eec298a208833adf3c
src/de.rs sha256 cb55666913c47d86130e7bd48a9c35081ea9a4bb0e2c45ab6429912d905629c5
```

The prepared clone `/tmp/serde_determinism_audit/subject` was clean before and
after both runs; its `Cargo.lock` sha256 is
`192c7e551ae720b9aea72611d53f37006b0ff38bc54652dd9af13fc5b6cce5a7`.
A second prepared clone `/tmp/serde_ap_enum_subject2` with the same pins was
used for the pre-merge two-path identity check. The observed subject is the
addressable AP dispatch `serde_json::de::ParserNumber::visit`; the public
consumer path `serde_json::de::Deserializer::deserialize_any` is a trait impl
and is not addressable by the closed LLBC structured-name grammar.

## Environment

- Nim `2.2.10`; Charon `0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)`.
- rustc/cargo `1.100.0-nightly`; `CARGO_NET_OFFLINE=true` for every run.
- Native `gh` (Windows client through a PATH wrapper) for the dry-run
  reporter reads.
- Prepared-host/offline-cache precheck: `cargo fetch --offline --locked` PASS;
  `trybuild 1.0.126`, `toml 1.2.3+spec-1.1.0`, `indexmap 2.14.2`.
- Prepared host binaries, built from canonical main `a12deab`:

  ```text
  nim c -d:release -o:bin/ax src/cli/main.nim
  nim c -d:release --out:bin/serde_ap_enum_replay_claim \
    tools/verification/serde_ap_enum_replay_claim.nim
  nim c -d:release --nimcache:/tmp/nimcache_canonical_preflight \
    --out:bin/serde_isf64_preflight tools/verification/serde_isf64_preflight.nim
  ```

- Read-only preflight: `bin/serde_isf64_preflight`
  (`tools/verification/serde_isf64_preflight.nim` +
  `tools/verification/serde_preflight_cargo.nim`). It verifies the pinned
  subject, `CARGO_NET_OFFLINE=true`, the locked Crates.io cache closure, the
  pinned Charon identity, and the external scope lock; it never invokes cargo
  and never writes.

## Procedure (two cold runs, separate state roots)

```sh
export PATH=/tmp/ghbin:$PATH   # native gh wrapper on this host
bash tools/verification/serde_ap_enum_acceptance.sh \
  --subject /tmp/serde_determinism_audit/subject \
  --work /tmp/serde_ap_enum_canonical
```

The harness is invoked with `bash`; the tracked acceptance file is mode
`100644`, so this is the portable invocation. `--preflight` defaults to
`$REPO_ROOT/bin/serde_isf64_preflight`. The harness invokes it once before
the subject-pin prechecks and once per run state, always with `--subject`,
`--state-root` (containing `data/verification_scope.lock`), `--lock`, `--charon
"$(command -v charon)"`, `--module src/de.rs`,
`--module-sha256 cb55666913c47d86130e7bd48a9c35081ea9a4bb0e2c45ab6429912d905629c5`,
and `--json`. A missing or non-executable binary, a non-zero exit, a
non-`PASS` status, or unparsable JSON is an immediate `FAIL`.

Before the loop the script runs the executable preflight once, then the
subject-pin/cleanliness and prepared-host/offline-cache precheck. For `X` in
`{a, b}` it then performs:

```sh
1. executable preflight (PASS required) for the run state;
2. bin/serde_ap_enum_replay_claim -> state/claims/serde_ap_enum_replay_claim.json;
3. AXIOM_STATE_DIR=... AXIOM_ROOT=... AXIOM_CHARON_BIN=... bin/ax prove \
     --project ... --target serde_json::de::ParserNumber::visit;
4. bin/ax report --upstream --dry-run --json --state-file ...;
5. bin/ax report --canonical-digest --state-file ...;
6. F4 assertions, byte-identical reruns, zero upstream writes, subject clean.
```

The pre-merge branch acceptance was run on `/tmp/serde_determinism_audit/subject`
(work root `/tmp/serde_ap_enum_accept`) and on the second subject path
`/tmp/serde_ap_enum_subject2` (work root `/tmp/serde_ap_enum_accept2`).
Both paths produced byte-identical claim/state/report/canonical artifacts; the
canonical run below reproduced the same bytes on the merged tree.

### Fail-closed preflight controls

The preflight closure check reads the pinned subject's `Cargo.lock` and, for
every package with a `source = "registry+..."` line (46 packages here),
requires either `registry/cache/*/<name>-<version>.crate` or
`registry/src/*/<name>-<version>/` under `--cargo-home`
([Cargo home layout](https://doc.rust-lang.org/cargo/guide/cargo-home.html#directories)).
The canonical AP run's preflight observed `cargo.registry: all 46 locked
crates present under /home/wintr/.cargo/registry`; `charon.identity` and
`state.scopeLock` also passed. Negative controls observed on the prepared host:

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
present). The AP unit carrier test
`tests/unit/test_serde_ap_enum_replay_state.nim` also passes.

## F4 terminal axes (explicit)

| Axis | Observed |
|---|---|
| lane | `charon.ok=true`; target `serde_json::de::ParserNumber::visit` `unknown` with `out-of-subset grammar (fail-closed): ... named lifetime parameter ''de' outside the closed v1 grammar (anonymous regions only)`; coverage `total=2301 addressable=1 unknown=1 error=0`; summary `verified=0 failed=0 unknown=1 error=0`; no timeout/error. |
| `ax prove` exit | `1` — the canonical `runOutcome.verdict=FAIL` projection for the formal-incomplete lane, not completion. |
| `externalClaimAccepted` | `true` — claim/state/report agree; dry-run `READY`. |
| `formalVerificationComplete` | `false` — the pinned AP body contains the named lifetime `'de`, outside the closed v1 grammar. |

A bare exit 0 or the formal-incomplete exit 1 is never treated as completion;
the script asserts the lane/state/report set independently.

## Observations

- Claim: `clDisproved`, `solverEvidence=false`, `replayability=true`,
  `specificationId=5504d425fcb85551c4cdeabe52de4cf5d7c882fb2b094de1b17a02382f2af536`;
  schema `axiom.external-replay-claim.v1`; exact input `E::F(159.1f32)`;
  observation `direct_f32.roundtrip=true`, `untagged.json=159.1`,
  `untagged.roundtrip=false`, tagged control `tagged.roundtrip=false`.
- Claim file: 2295 bytes, sha256
  `6e99f69f3d6072517b9020b2cb0b08af4b8bb528be0b3161b6d45eea7ad20f7f`;
  byte-identical across runs and across the two subject paths.
- State: 9185 bytes, sha256
  `22a0342eb29ffceb5ac442296df3185f2f289b507be3a6b83f4c544ca0d55e00`;
  byte-identical across runs and across the two subject paths.
  `ax report --canonical-digest` =
  `f74f3c101343ab2670b0f393d86ba03f15988f50e8e6a5353a41aeb0cd727823`;
  the state's internal `canonicalRunDigest` =
  `ec35baf89902b610addbb06614c3ebe03bbf828795ab3110a20072482ce0e8b5`.
- State content:
  - `display.schemaVersion = bug-verdict-display-v3`, one unit;
  - target `serde_json::de::ParserNumber::visit`;
  - adopted spec `SPEC-SERDE-AP-ENUM` at
    `config/claims/serde_ap_enum_ap.json`;
  - `propositionVerdict = DISPROVED`, `bugAttribution = BUG_SUSPECTED`,
    `requirementSourceStatus = recordedDisclaiming`, 3 grounds refs;
  - `findingEvidence[target]`: `claimOutcome=clDisproved`,
    `rowStatus=failed`, `machineVerdict=FAIL`, `machineEstablished=true`,
    10 quartet lines, `quartetPayloadDigest=5836cf430586bd3c3bf0548885cad3feb5bb17dca3341734b5ae2dfaca36a544`,
    subject pins and exact input `input.rust_value=E::F(159.1f32)`;
  - `runOutcome`: `verdict=FAIL`, `executionComplete=true`,
    `verificationComplete=false`.
- Report: 471 bytes, sha256
  `73418dd0c57a6acf56b67807de1d37539f0037139d4e10d6ec5d89f5afc879ba`;
  byte-identical across runs; `dryRun=true`, one result, `status=READY`,
  `requestedRepository=resolvedRepository=serde-rs/json`; the report's
  `findingKey` is a synthetic Axiom identifier, not a credential; the report
  sha256 above pins the exact artifact.
- Upstream writes: `data/upstream_reports/` count 2 before and after; zero
  writes. Subject clean after both runs.
- Unit tests on canonical main: `make test-fast-one
  T=tests/unit/test_serde_ap_enum_replay_state.nim` PASS;
  `make test-fast-one
  T=tests/verification/test_serde_preflight_fail_closed.nim` PASS.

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
- The observation is a documented-contract contradiction (`clDisproved`), not
  an unconditional implementation bug: `tests/test.rs:593-601` contains only
  the `E::N(i64)` untagged test, `Cargo.toml:76-82` promises JSON→Number→JSON,
  and `src/de.rs:109-127` deliberately sends `ParserNumber::String` to
  `visit_map`.
- `formalVerificationComplete=false`: the AP body is outside the certified
  v1 grammar; no Z3/Lean formal completion is claimed. The external replay
  observation is the evidence lane.
- F1 path neutrality for this claim is closed by the two-path and
  canonical-main byte-identical results above. Full pinned-lock hermetic
  provisioning (the prepared host's Cargo cache) remains open follow-up #2.
  The AP acceptance script's file mode is `100644`; invoke it with `bash` (as
  shown above) until a mode-only housekeeping change is made.
- The docs-contract divergences remain `BUG_SUSPECTED`; no `BUG_FOUND` is
  claimed, and no next slice is triggered.
