# serde_json `is_f64` — canonical-`main` prove-state acceptance (2026-12-05)

**Scope**: verify that PR #1045's external-replay-claim wiring produces a
reproducible `ax prove` state on canonical `main`, and that
`ax report --upstream --dry-run` consumes it with zero upstream writes.

**Canonical main**: `fee4330d8c57b63a220cee957d5bc5bd529959dd` (merge of PR
#1045). **Subject**: serde_json v1.0.154, commit
`f51fa15a7015c7d02817a46d2db44c899a0016e8`, tree
`a428bd2128316e398abdf3eec298a208833adf3c`, `src/number.rs` sha256
`5cf1e7e46001fd46860c906d9c353d950632af742cbb7c154049ca22d3925073`.
The subject checkout (`/tmp/axiom-serde-json-clean`) was clean before and
after both runs.

## Environment

- Nim `2.2.10`; Charon `0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)`.
- rustc/cargo `1.100.0-nightly`; `CARGO_NET_OFFLINE=true` for every run.
- The offline cargo cache was primed once, before the evidence runs, by a
  throwaway copy (`cargo fetch` in `/tmp/serde_fetch`); the pinned subject was
  not modified and the evidence runs themselves used the offline cache. The
  first attempt, on the cache before priming, failed in Charon's cargo metadata
  resolution (`indexmap` for `trybuild`), not in the claim boundary; that
  attempt is not used as evidence.

## Procedure (run twice, separate state roots)

For `X` in `{a, b}`:

1. Create the state root and copy the external scope lock:

   ```sh
   mkdir -p /tmp/serde_isf64_prc/run_X/state/data
   cp experiments/serde-json-contradiction-2026-12/locks/verification_scope.is_f64.arbitrary_precision.lock \
     /tmp/serde_isf64_prc/run_X/state/data/verification_scope.lock
   ```

2. Run the read-only preflight:

   ```sh
   bin/serde_isf64_preflight --subject /tmp/axiom-serde-json-clean \
     --state-root /tmp/serde_isf64_prc/run_X/state --json
   ```

   Result `status: PASS` for commit, tree, module sha256, clean tree, offline
   env, Charon identity, and external scope lock.

3. Produce the external replay claim:

   ```sh
   bin/serde_isf64_replay_claim --subject /tmp/axiom-serde-json-clean \
     --state-root /tmp/serde_isf64_prc/run_X/state \
     --scratch /tmp/serde_isf64_prc/run_X/scratch
   ```

   This writes `state/claims/serde_isf64_replay_claim.json`. Run A also wrote
   `claim.json` via `--out`.

4. Run the prove path:

   ```sh
   AXIOM_STATE_DIR=/tmp/serde_isf64_prc/run_X/state \
   AXIOM_ROOT=/home/wintr/Axiom-native \
   AXIOM_CHARON_BIN=/home/wintr/.local/bin/charon \
   CARGO_NET_OFFLINE=true \
     bin/ax prove --project /tmp/axiom-serde-json-clean \
       --target serde_json::number::Number::is_f64
   ```

   ```text
   ok=true
   done: verified=0/1 failed=0 unknown=1 error=0
   external replay claim state persisted
   ```

   The pinned arbitrary-precision body remains outside the closed v1.5 grammar,
   and the state was then written to the proof state file.

5. Read the canonical digest:

   ```sh
   bin/ax report --canonical-digest \
     --state-file /tmp/serde_isf64_prc/run_X/state/logs/ax_proof_state.json
   ```

## Observations

Both runs passed preflight (12 checks) and produced the same claim outcome,
`clDisproved`, with `claim.solverEvidence=false` and
`claim.replayability=true`. The raw claim files differ only in the
scratch-path-bearing field (`replayCommand`): run A wrote `claim.json` via
`--out` (sha256 `31e07fcf…`), while run B used the default path (sha256
`3bcc6810…`). Neither field participates in the claim identity or the state
projection.

The two `ax_proof_state.json` files are **byte-identical**
(8584 bytes, sha256
`753e61beded90c46f5ed33ad0ed78a52f4481d425ee9c639c9c8c88c806d0ab6`);
the official identity equality is the canonical projection digest, equal at
`93e4b81440a404ff7bbca597170fa69bc9431b85689117245d2358cd6cca9fbd`.

State content:

- `display.schemaVersion = bug-verdict-display-v3`
- adopted spec `SPEC-SERDE-ISF64-AP` at `config/claims/serde_isf64_ap.json`
- `propositionVerdict = DISPROVED`, `bugAttribution = BUG_SUSPECTED`,
  `requirementSourceStatus = recordedDisclaiming`, two grounds refs
- `findingEvidence["serde_json::number::Number::is_f64"]`:
  `claimOutcome=clDisproved`, `rowStatus=failed`, `machineVerdict=FAIL`,
  `machineEstablished=true`, quartet digest `7850ffdd…`, 10 quartet lines
- `runOutcome`: `verdict=FAIL`, `verificationComplete=false` (the synthetic
  machine row is the replay observation only; no product verdict is claimed).

## Report observation

```
$ ax report --upstream --dry-run --state-file .../run_b/state/logs/ax_proof_state.json
upstream report: 1 reportable finding(s) (dry-run — no external write)
  serde_json::number::Number::is_f64 -> READY
```

`gh` was the native Windows client via a PATH wrapper; the reporter performed
its contract-required auth/repo reads only. Zero issue create/update calls
occurred (`data/upstream_reports/` unchanged; no new receipt).

## Coverage of the A16/A17 trust boundary

- The claim projection is consumed from `state/claims`; the engine never
  re-derives `clDisproved`.
- The adopted overlay identity is matched by `explicitSpecFromOverlay`; the
  subject pin is re-probed (`commit`, `moduleSha256`); grounds are validated by
  `assessGrounds` (the A16 boundary).
- The Rust lane itself reports `unknown` for the pinned AP body; the external
  replay lane is the declared local exception (solverEvidence=false,
  replayability=true), and the display says `BUG_SUSPECTED` only.
- `ax prove` wrote nothing inside the subject and no upstream surface.

## Residual

`BUG_FOUND` is not claimed: the docs disclaimer keeps
`requirementSourceStatus=recordedDisclaiming`, so there is no
`recordedBinding`/`E1`. The next target is selected only by the frozen rubric
in `docs/spec/next_target_rubric.md`.
