# Kani 0.68.0 Lane Quirks (C3 Refutation)

> AGENTS.md §0.5 Quirk Mandate record for the pinned Kani `0.68.0` lane.
> Companion to `docs/spec/kani_c3_refutation_contract.md` (ADR-0056). Observed
> 2026-12-10/11 against `kani-0.68.0-x86_64-unknown-linux-gnu.tar.gz`. The
> contract remains authoritative; this file records only observed toolchain
> behavior and the lane's required handling.

## Quirks

| # | Quirk | Observed behavior | Required lane handling | Evidence / source |
|---|---|---|---|---|
| 1 | `--export-json` gate | In `0.68.0`, `--export-json` requires `-Z unstable-options`. The value `-Z export-json` is rejected as an invalid `--unstable` feature. | Pass `-Z unstable-options --export-json <path>`. Do not port the newer `-Z export-json` syntax from upstream main into the `0.68.0` lane without revalidating it against the pinned bundle. | Probe below; `cargo kani --help`; upstream main docs now describe the post-`0.68` gate. |
| 2 | `--quiet` masks failure | `cargo kani ... --quiet` on `harnesses::c3_documented_iff` exits `0` and prints no verdict. The same harness without `--quiet` exits `1` and reports `VERIFICATION:- FAILED`. | Never use `--quiet` for a verdict. Decide from the JSON status contract (`verification_results.summary` and `results[].status`); treat exit codes as diagnostic only. | Probe below; `<state>/logs/kani-c3/kani-output.log`; `c3-schema.json`. |
| 3 | Stale JSON after a kill | A killed or failed run can leave an earlier or incomplete JSON file. Upstream main docs say a failure before the marker is written leaves the earlier file in place and advise comparing `started_at` with the run time. The shipped `0.68.0` export records `metadata.timestamp` instead, so freshness cannot be inferred from file presence. | Delete `c3-schema.json` before execution; after the run, fail closed on missing or malformed JSON. Never accept a file that this run did not produce. | Upstream main docs; `runKaniLaneCli` (delete before execution; missing export is fail-closed). |
| 4 | Success may carry `error_details` | A successful witness export (`harnesses::c3_witness_2p64`) contained `error_details: [{"harness_id": "harnesses::c3_witness_2p64", "has_errors": false}]`. | Do not reject a success merely because `error_details` is non-empty. Reject only an entry with `has_errors == true` or a non-empty `error_type`; `validateSuccess` already applies this rule. | Observed witness export (`metadata.timestamp` `2026-12-10T16:23:03Z`); `validateSuccess`. |
| 5 | Release digest is not checked upstream | Release `kani-0.68.0` publishes four tarball assets and no separate checksum asset. The Kani GitHub Action installs with `cargo install kani-verifier` and `cargo-kani setup`; it does not verify a release-tarball digest. | Axiom downloads the pinned asset, compares its SHA-256 with the pinned digest from contract §3 before extraction, and fails closed on mismatch. | GitHub release API; upstream action definition; `ensureKaniBundle`. |
| 6 | Bundle lacks `cargo-kani` and the toolchain link | The release tarball contains `bin/kani-driver` but no `bin/cargo-kani` and no `toolchain` symlink. Host `cargo kani` dispatches through the host `cargo-kani` proxy, which uses `~/.kani/kani-0.68.0` by default; that can execute a different installation than the verified extraction. | After extraction, create `bin/kani` and `bin/cargo-kani` as links to the bundle's `kani-driver`, create `toolchain` as a link to the rustup sysroot named by `rust-toolchain-version`, and execute the bundle's `cargo-kani` directly. Never rely on host `cargo-kani` or an unverified `~/.kani` installation. | Bundle layout; `kani-verifier-0.68.0/src/setup.rs` and `lib.rs`; `src/cli/kani_lane_cli.nim` `ensureKaniBundle`/`runKaniProcess`. |

| 7 | Transport retries and time bounds | `curl --retry` alone does not retry TLS/HTTP transport errors, and the download has no connect/max time. | Use `curl -sSfL --retry 4 --retry-all-errors --retry-delay 2 --retry-max-time 600 --connect-timeout 20 --max-time 300` under a 900-second hard cap; verify the pinned SHA-256 after every download and fail closed. The CI lane also carries an explicit job/step timeout and uploads only evidence/log text, never the bundle or target directory. | `src/cli/kani_lane_cli.nim` `ensureKaniBundle`; `.github/workflows/axiom-operational-slice.yml` `kani-c3-refutation`. |

## Observed probes (2026-12-11)

Bundle binaries came from
`/home/wintr/axiom-state-c3/kani-cache/extract/kani-0.68.0/bin` and the
project was the `serde-json-verification` harness checkout.

### Quirk 1: wrong export gate is rejected

```bash
cargo kani --features arbitrary_precision --lib \
  --harness harnesses::c3_documented_iff --exact \
  --output-format terse --export-json /tmp/probe.json -Z export-json
```

Observed output:

```
error: invalid value 'export-json' for '--unstable <UNSTABLE_FEATURE>'
  [possible values: async-lib, autoharness, concrete-playback, c-ffi,
   float-lib, function-contracts, gen-c, ghost-state, lean, loop-contracts,
   mem-predicates, restrict-vtable, source-coverage, stubbing, quantifiers,
   uninit-checks, unstable-options, valid-value-checks]
EXIT=2
```

The `0.68.0` help text states that `--export-json <EXPORT_JSON>` "is unstable
and it requires `-Z unstable-options` to be used". The current upstream main
documentation now shows `-Z export-json`; that documents a later gate and must
not be applied to `0.68.0` without revalidation.

Source: https://model-checking.github.io/kani/verification-results.html

### Quirk 2: `--quiet` returns zero on the known failure

```bash
cargo kani --features arbitrary_precision --lib \
  --harness harnesses::c3_documented_iff --exact --quiet
```

Observed output (build line only) and exit code:

```
    Finished `dev` profile [unoptimized + debuginfo] target(s) in 1.45s
EXIT=0
```

The non-quiet run of the same harness is the recorded lane run:
`VERIFICATION:- FAILED`, `0 successfully verified harnesses, 1 failures,
1 total`, with `processExitCode: 1` in the evidence record. The lane therefore
reads the JSON rather than trusting `--quiet` or the process exit code.

### Quirk 3: stale files are possible

Upstream main documentation for the JSON export warns that a killed or failed
run may leave an earlier file, and says to compare `started_at` with the run
time. The lane removes the target file before invoking Kani and treats a
missing export after the run as a failure, so a stale file cannot be silently
consumed.

Source: https://model-checking.github.io/kani/verification-results.html

### Quirk 4: successful witness evidence

The successful witness control produced this `error_details` array in its JSON
export:

```json
"error_details": [
  {
    "harness_id": "harnesses::c3_witness_2p64",
    "has_errors": false
  }
]
```

`verification_results` reported `status: "Success"` with `successful: 1` and
`failed: 0`. Validation accepts this shape and rejects only entries whose
`has_errors` is true or whose `error_type` is non-empty.

Source: https://model-checking.github.io/kani/verification-results.html

### Quirk 5: acquisition verifies what the installer does not

The `kani-0.68.0` release lists only the four platform tarballs; there is no
checksum asset. The upstream GitHub Action uses `cargo install` and
`cargo-kani setup`, so it does not check a release-tarball digest. Axiom's
acquisition computes the SHA-256 of the pinned asset and compares it with the
contract digest before extraction; the corrupted-bundle control exits `2`
without running Kani or writing state.

Sources:
- https://api.github.com/repos/model-checking/kani/releases/tags/kani-0.68.0
- https://github.com/model-checking/kani-github-action/blob/main/action.yml
- `docs/evidence/kani_c3_local_acceptance_2026-12-11.md`

### Quirk 6: the verified extraction must be the executed installation

The release bundle has no `bin/cargo-kani` and no `toolchain` entry. The
`kani-verifier` proxy resolves `KANI_HOME` (default `~/.kani`) and executes
`<kani-home>/kani-<version>/bin/kani-driver`; on the local host that path was a
separate installation. Prepending the bundle `bin` to `PATH` did not bind the
proxy to the verified extraction.

The lane now creates `bin/cargo-kani` and `bin/kani` links to the extracted
`kani-driver`, creates `toolchain` as a link to
`rustup run nightly-2026-08-21-x86_64-unknown-linux-gnu rustc --print sysroot`,
and invokes the bundle's `cargo-kani` directly. The recorded command path and
`bundle.driverSha256` therefore identify the executed driver; the evidence also
records the toolchain version and sysroot.

Observed run:

```
command: <state>/kani-cache/extract/kani-0.68.0/bin/cargo-kani kani ...
bundle-driver-sha256=a0f84272664e45a6b9f1ad7671c2e20aa4523676fb57f5310c18b0a359278a6d
bundle-toolchain=nightly-2026-08-21-x86_64-unknown-linux-gnu
```

`cargo-kani` itself is a symlink to the bundle's `kani-driver`; the host
`cargo-kani` proxy is not executed. The host rustup toolchain is a separate
supply-chain input and remains limited to the recorded `tcRecorded` posture
until a readiness/trust-boundary decision is approved.