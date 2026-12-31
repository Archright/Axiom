# Runtime Contract & Preflight (P3, `axiom.runtime-contract.v1`)

Status: implemented (Phase B of the CI contract vertical slice; composes with
`docs/spec/ci_result_contract.md`, Phase A).

Authority: the committed manifest `config/runtime/axiom.runtime-contract.json`
is the single spec-document authority for what a machine must provide to run
the official `ax` binary for a given Axiom Core release. Core owns the manifest
and the preflight evaluation (`ax version --preflight`); the release bundle
tool (`tools/release/bundle_tool.nim`) binds the shipped manifest bytes and
its `axiomVersion` to the release manifest. Neither the GitHub adapter nor a
customer workflow re-implements any of these decisions.

## 1. Scope and non-goals

In scope:

- An official, committed runtime contract manifest (`axiom.runtime-contract.v1`)
  version-bound to the Axiom Core release.
- A Core preflight surface (`ax version --preflight [--json] [--lane <lane>]...`)
  that evaluates the manifest against the current machine and emits a
  machine-readable `axiom.runtime-preflight.v1` document.
- Release-bundle binding (the manifest travels in the bundle at
  `config/runtime/axiom.runtime-contract.json` and is digest-bound in the
  release `manifest.json` as `runtimeContractSha256`).

Out of scope (explicitly not built):

- No installer, package manager, downloader, or bootstrap script. The manifest
  records official provenance and digests; installation remains the
  consumer's responsibility (customers may keep their own provisioning).
- The internal `.github/actions/setup-axiom-toolchain` action is not a public
  interface and is not exposed to customers.
- No new exit-code meaning for `ax prove`/`ax report`; preflight is not a
  verification verdict. `ax version --preflight` exits 0 (READY) or 3
  (INVALID_INPUT-class: NOT_READY or contract/input failure). `ax prove` also
  runs the same preflight evaluation internally for its execution intent and
  fails closed with exit 3 (INVALID_INPUT, `RUNTIME_PREFLIGHT_NOT_READY` or
  `RUNTIME_PREFLIGHT_UNAVAILABLE`) before any verification wave or replay when
  a selected prerequisite is absent; that is an environment/lookup refusal, not
  a verification verdict.

## 2. Contract manifest (`axiom.runtime-contract.v1`)

Location: `config/runtime/axiom.runtime-contract.json` (tracked; ships inside
the release bundle at the same relative path). `config/spec/**` is not used
because the overlay loader reads every file in `config/spec/**` as a spec
document; the runtime contract is not an overlay.

Top-level fields:

| Field | Authority / producer | Required | Meaning |
|---|---|---|---|
| `schemaVersion` | Core (`version_cli.runtimeContractSchemaVersion`) | yes | Exact id `axiom.runtime-contract.v1`. Unknown ids fail closed. |
| `axiomVersion` | Core release (`axiom.nimble` version) | yes | Must equal the running Core build's `axiomVersion`; preflight and bundle assembly/verify fail closed on mismatch. |
| `product` | Core | yes | `axiom`. |
| `supportedPlatforms` | Core | yes | Closed platform ids (`<os>-<arch>`, normalized: `linux-x86_64`, `linux-aarch64`). A host outside the list is `NOT_READY` with a `platform` blocker. |
| `contractDocument` | Core | yes | Pointer to this document. |
| `provenance` | Core | yes | Source repository and the statement that digests pin official upstream asset bytes. |
| `components` | Core | yes | Non-empty array of component records (below). |

Component record fields:

| Field | Required | Meaning |
|---|---|---|
| `name` | yes | Component id (`z3`, `git`, `libpcre3`, `nim`, `lean`, `charon`, `rustup`, `jq`). |
| `requirement` | yes | Closed enum: `REQUIRED`, `CONDITIONAL`, `NOT_REQUIRED`. |
| `requiredFor` | yes | Lanes (scopes) for which the component is required. For `REQUIRED`, implicitly always; for `CONDITIONAL`, the union of lanes selects it; for `NOT_REQUIRED`, empty. |
| `condition` | CONDITIONAL only | Human-readable selection condition matching `requiredFor`. |
| `expectedVersion` | REQUIRED/CONDITIONAL | Exact version/identity string the probe is judged against: for `output-contains` and `rustup-toolchain` the first probe output line must contain it; for `exact-line` the first non-empty probe output line must equal it exactly (empty for presence-only probes). |
| `versionMatch` | yes | Closed enum: `output-contains`, `exact-line`, `rustup-toolchain`, `presence`, `ldconfig-presence`, `not-required`. |
| `probe` | yes | The check method (exact command line). |
| `officialSource` | yes | Official upstream URL or pinned asset URL. |
| `sha256` | yes (may be `[]`) | `{asset, digest}` list of official asset digests where available. |
| `failureReason` | yes | Why the run cannot execute (fail-closed reason) when the component is selected and not satisfied. |

### 2.1 Requirement classification (v1, platform `linux-x86_64`)

| Component | Requirement | Lanes | Version pin | Probe | Official source | SHA-256 (official asset) |
|---|---|---|---|---|---|---|
| `z3` | REQUIRED | all | `4.13.3` (`output-contains`) | `z3 --version` (resolved `AXIOM_Z3_PATH`, `$HOME/.local/bin/z3`, then PATH) | Z3Prover/z3 `z3-4.13.3` | `z3-4.13.3-x64-glibc-2.35.zip` `32c7377026733c9d7b33c21cd77a68f50ba682367207b031a6bfd80140a8722f` |
| `git` | REQUIRED | all | presence | `git --version` | git-scm.com | — |
| `libpcre3` | REQUIRED | all | `2:8.39-15build1` (`ldconfig-presence`) | `ldconfig -p` contains `libpcre.so.3` (fallback canonical library paths) | Axiom supply-pin `.deb` | `libpcre3_8.39-15build1_amd64.deb` `62b2ea8d178a59495df00b777660377e0fb8d716be3fc552439796f77f515d43` |
| `nim` | CONDITIONAL | `counterexample-replay`, `claim-v2-replay` | `2.2.10` (`output-contains`) | `nim --version` | nim-lang/nightlies `2026-04-24-version-2-2-bfeb3146` | `nim-2.2.10-linux_x64.tar.xz` `0a3a38752e97e9d44aa479b3a7b37336dfe0176daf22ee5b5218ad0991ecd211` |
| `lean` | CONDITIONAL | `lean-kernel-verify`, `claim-v2-replay`, `rust-lane` | `4.33.0` (`output-contains`) | `lake --version` or `lean --version` | leanprover/lean4 `v4.33.0` | elan installer `elan-x86_64-unknown-linux-gnu.tar.gz` `797beeb1244d07a6887942f85b32b5c03339c5a69adbb24ffa6ca747eb6bd5e4` |
| `charon` | CONDITIONAL | `rust-lane` | `0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)` (`exact-line`) | `charon version` resolved from `AXIOM_CHARON_BIN`, `$HOME/.local/bin/charon`, then PATH; executable sibling `charon-driver` required in the same directory | Axiom supply-pin `supply-pins-charon-0.1.281-79801650` | `charon-0.1.281-79801650-linux-x86_64.tar.gz` `ff5054ce03d8ad8a93f05ca2ca8971ed8968b3ce3e6d3ec4b3bdf21013d7176c` |
| `rustup` | CONDITIONAL | `rust-lane` | `nightly-2026-09-17` (`rustup-toolchain`) | `rustup toolchain list` contains `nightly-2026-09-17`; `rustup component list --installed --toolchain nightly-2026-09-17` contains `rustc-dev`, `llvm-tools`, `rust-src`; `rustup run nightly-2026-09-17 rustc --version` exits 0 (rustup resolved from PATH) | static.rust-lang.org rustup 1.29.4 archive | `rustup-init` (rustup 1.29.4 archive, x86_64-unknown-linux-gnu) `dd881cd289f588cae10e098b675fe77e2dc66cba7246a2ef2381f33a0f363c13` |
| `jq` | NOT_REQUIRED | — | — | not probed | jqlang/jq `jq-1.7.1` | — |

The `nim` entry pins the exact official 2.2.10 release archive from the
`nim-lang/nightlies` GitHub release tag
`2026-04-24-version-2-2-bfeb3146d1638b39f69007a4ae5a23e23ae4e5ef`
(`nim-2.2.10-linux_x64.tar.xz`), the same archive the internal CI setup
action and `select` job consume. GitHub release assets are mutable, so the
SHA-256 is the trust anchor: a digest mismatch fails closed. The `nim-lang.org`
host is not a source dependency of this contract (it was unreachable during the
2026-12-25 HTTP 522 outage).

Platforms: `linux-x86_64` is listed in `supportedPlatforms`. `linux-aarch64`,
`macos-*`, and `windows-*` are not listed in v1; preflight reports
`NOT_READY` with a `platform` blocker (fail-closed) until a contract revision
adds a verified platform entry (new schema version when the shape changes;
same `v1` id with a new `axiomVersion` when only the release binding changes).

### 2.1.1 Rust lane (`--lane rust-lane`)

The `rust-lane` scope selects `charon`, `rustup`, and `lean` in addition to
every `REQUIRED` component. It is the preflight contract for
`ax prove --project <cargo crate>` (Rust certified-subset lane), which runs
`charon cargo` (requiring the pinned `charon` plus its sibling `charon-driver`
and the pinned `nightly-2026-09-17` rustup toolchain with `rustc-dev`,
`llvm-tools`, `rust-src`) and then `lake env lean --run
IR/RustReferenceExtractor.lean` (Lean 4.33.0, proofs/ oleans shipped in the
release bundle).

- `charon` uses `versionMatch: "exact-line"`: the probe runs `charon version`
  (upstream charon rejects `--version` with exit 2) on the first candidate that
  resolves (`AXIOM_CHARON_BIN` > `$HOME/.local/bin/charon` > PATH), requires an
  executable `charon-driver` next to it (or next to the symlink-resolved real
  binary), and compares the first non-empty output line **exactly** to
  `expectedVersion`. A same-version/different-commit identity such as
  `0.1.281 (cde1085a...)` is BLOCKED; the pinned binary is Axiom's supply-pin
  asset, not an upstream nightly tarball.
- `rustup` uses `versionMatch: "rustup-toolchain"`: rustup must exist, list the
  pinned toolchain, have `rustc-dev`, `llvm-tools`, and `rust-src` installed
  for it, and `rustup run nightly-2026-09-17 rustc --version` must exit 0. The
  probe output first line carries the pin so the `expectedVersion` check is not
  vacuous.
- `lean` remains `output-contains` `4.33.0` (lake first, then lean).
- With no `--lane`, all three remain `NOT_APPLICABLE` (not needed on that
  execution path, ok=true) and never block non-Rust runs. `NOT_SELECTED` is
  reserved for a CONDITIONAL component that IS required by the run's
  execution-intent lanes but was not selected into the execution plan; that
  status fails closed (ok=false, NOT_READY) and never reads as a pass.
  A Rust-lane adapter calls `ax version --preflight --json --lane
  rust-lane` and requires `lanes == ["rust-lane"]` and exit 0 before `ax
  prove`; any unsatisfied component yields `NOT_READY` (exit 3) with a named
  blocker carrying the manifest `failureReason`.

### 2.2 Release binding

The manifest's `axiomVersion` is bound two ways:

1. At runtime: `ax version --preflight` loads the contract from the Axiom
   root (`AXIOM_ROOT` or derived root) and fails closed with
   `RUNTIME_CONTRACT_VERSION_MISMATCH` when `axiomVersion != axiomVersion`
   of the running Core build. A missing/malformed manifest or an unknown
   `schemaVersion` also fails closed (`RUNTIME_CONTRACT_MISSING`,
   `RUNTIME_CONTRACT_MALFORMED`, `RUNTIME_CONTRACT_UNKNOWN_SCHEMA`).
2. At release time: `bundle_tool assemble` requires
   `config/runtime/axiom.runtime-contract.json` to be tracked, valid v1, and
   version-equal to the release version; it records its 64-hex SHA-256 in the
   release `manifest.json` as `runtimeContractSha256`.
   `bundle_tool verify` requires `runtimeContractSha256` in the manifest,
   requires the file in the tar, recomputes its SHA-256 from the extracted
   tree, re-validates schema/version binding, and includes it in the
   `--repo-root` byte-exact tree equality.

Every release must update `axiomVersion` (and any version pins) in the same
commit as the version bump; a stale contract fails assembly, verification, and
preflight.

## 3. Preflight interface

### 3.1 Invocation

```
ax version --preflight [--json] [--lane <lane>]...
```

- `--lane <lane>` may be repeated. Lane vocabulary is closed: it is the union
  of `requiredFor` values declared by the contract (`counterexample-replay`,
  `claim-v2-replay`, `lean-kernel-verify`, `rust-lane`). An unknown lane
  is `exit 3` (`RUNTIME_PREFLIGHT_UNKNOWN_LANE`).
- With no `--lane`, only `REQUIRED` components are checked; every
  `CONDITIONAL` component is reported `NOT_APPLICABLE` (checked=false,
  ok=true): its condition is not triggered on this execution path.
- `NOT_SELECTED` (checked=false, ok=false) is the fail-closed status of a
  `CONDITIONAL` component whose `requiredFor` intersects the run's
  execution-intent lanes (`intentLanes`) but which is not selected into the
  execution plan (`lanes`). `ax version --preflight` has no run intent and
  passes no intent lanes, so it never emits `NOT_SELECTED`; `ax prove` derives
  the intent lanes for its frozen selection (section 3.4).
- Closed option set: any other argument is `exit 3` (usage error).
- Without `--preflight`, `ax version` output is unchanged (first line is
  `ax v<version>` — the release bundle runtime check depends on it).

### 3.2 Output document (`axiom.runtime-preflight.v1`)

| Field | Meaning |
|---|---|
| `schemaVersion` | `axiom.runtime-preflight.v1`. |
| `producer` | `{name: "ax", axiomVersion}`. |
| `platform` | `{os, arch, id}` — `id` is the normalized `<os>-<arch>` tag. |
| `contract` | `{schemaVersion, axiomVersion, path}` of the loaded contract. |
| `supportedPlatform` | boolean: `platform.id` is in `supportedPlatforms`. |
| `lanes` | Echo of requested lanes in request order for `ax version --preflight`; for `ax prove` intent evaluation, the sorted, deduplicated union of explicit and intent lanes (may be empty). |
| `intentLanes` | Execution-intent lanes derived for the run (sorted; empty for `ax version --preflight` and for non-replay runs). |
| `status` | `READY` or `NOT_READY`. |
| `ok` | `status == "READY"`. |
| `components` | One record per manifest component: `name`, `requirement`, `requiredFor`, `condition`, `expectedVersion`, `versionMatch`, `probe`, `officialSource`, `sourceAssetSha256`, `failureReason`, `checked`, `present`, `observed`, `ok`, `status` (`OK`, `NOT_SELECTED`, `NOT_APPLICABLE`, `NOT_REQUIRED`, `BLOCKED`). `NOT_APPLICABLE` = condition not triggered on this path (ok=true, honest skip). `NOT_SELECTED` = applicable to the execution intent but not selected into the plan (ok=false, fail-closed). |
| `blockers` | Array of blocker objects: one `{component: "platform", reason}` when the platform is unsupported; one `{component, status, expectedVersion, reason}` per component that is not `ok` (checked and unsatisfied, or `NOT_SELECTED` intent component). `reason` is the manifest `failureReason` for checked components and the intent-not-selected explanation for `NOT_SELECTED`. |

### 3.3 Exit codes and fail-closed behavior

| Condition | Exit |
|---|---|
| All checked components satisfied and platform supported | 0 (`READY`) |
| Any checked component unsatisfied (missing, wrong version, probe failure) | 3 (`NOT_READY`) with blocker |
| Unsupported platform | 3 (`NOT_READY`) with `platform` blocker |
| Contract missing / malformed / unknown schema / version mismatch | 3 with diagnostic on stderr |
| Unknown lane or unknown/missing option argument | 3 with diagnostic on stderr |

Preflight never returns a verification verdict and never writes to the subject
tree. A spawn failure of a probe binary is a non-running (absent) probe, never
an exception escaping the CLI.

### 3.4 Execution-authority preflight in `ax prove`

The runtime prerequisite for a replay is chosen from the run's frozen execution
intent, not from an adapter or a hardcoded lane/spec id:

- Intent authority: a selected/eligible carrier whose frozen
  `SubjectParseBoundComponents.replayHarnessTemplate` is non-empty (a replay
  harness template stamped by the registry-driven synthesis sites). The
  registry entry's `replay` declaration is the only source; no spec id or lane
  id is special-cased in Core.
- Intent lane derivation: the manifest component that carries the replay
  harness requirement (`nim`) contributes the lane from its own `requiredFor`
  graph with the fewest additional CONDITIONAL components
  (`laneForComponent` -> `counterexample-replay`). `replayIntentLanes(contract,
  hasStampedReplay)` yields that lane only when a stamped replay carrier is
  selected; `runPreflightLanes` unions it with any explicit lanes, sorted and
  deduplicated.
- `buildPreflightDocumentForRun(root, hasStampedReplay, explicitLanes)` builds
  the preflight document with those lanes and the derived `intentLanes`, and
  names its intent blockers through `intentPreflightBlockedReason(doc)`
  (component, expectedVersion, status, reason).
- Gate placement: `prepareProofRun` evaluates it after the frozen selection
  basis is fixed and BEFORE selection state is persisted or any verification
  wave/replay starts. A non-empty intent blocker fails closed with
  `RUNTIME_PREFLIGHT_NOT_READY: ...` naming the component and expected version
  (for example `nim (expected 2.2.10) [BLOCKED]`); an unresolved root or
  contract/probe lookup failure fails closed with
  `RUNTIME_PREFLIGHT_UNAVAILABLE: ...`. Both are exit 3 (`INVALID_INPUT`), no
  state is written, and the subject tree is untouched.
- Non-replay runs derive no intent lane (`intentLanes == []`) and keep the
  previous behavior; replay-only components report `NOT_APPLICABLE`.

## 4. Adapter consumption recipe

A GitHub Actions adapter that ships the official `ax` binary may call, before
`ax prove`:

1. `ax version --preflight --json --lane <lanes used by the run>` and require
   exit 0 before invoking `ax prove` (or pass the document through as a
   precondition diagnostic; an exit 3 is an environment/lookup failure, not a
   verification verdict and must not be reported as one). Core enforces the
   same prerequisite from the run's frozen execution intent inside `ax prove`
   (section 3.4), so a replay-stamping run whose Nim prerequisite is absent
   fails closed naming `nim` instead of surfacing a later `rvUnavailable`. An
   adapter must still pass its declared lanes; a lane-less preflight document
   reports replay-only components `NOT_APPLICABLE`, and extra fields such as
   `intentLanes` are additive.
2. Read `components[].requiredFor` / `requirement` to know which toolchains
   the selected lanes need; the adapter must not duplicate the version table.
3. A Rust-lane adapter (`ax prove --project <cargo crate>`) calls
   `ax version --preflight --json --lane rust-lane`, expects exit 0 and
   `.lanes == ["rust-lane"]`, and provisions `charon` + sibling
   `charon-driver` from the supply-pin asset, `rustup` with the pinned
   `nightly-2026-09-17` toolchain/components, and Lean 4.33.0 using the
   contract digests. Non-Rust runs call preflight without a lane.

## 5. Tests

- `tests/cli/test_runtime_contract.nim` — schema/id/version binding, platform
  normalization, closed lane vocabulary, pure evaluate/validate helpers,
  contract-file structural invariants (every component has the required
  fields; pins match `tools/fetch_z3.nim` / `proofs/lean-toolchain` /
  `src/core/config/toolchain_config.nim`; `axiomVersion` equals
  `axiom.nimble`; `rust-lane` pins: supply-pin charon asset + rustup archive +
  lean lane membership), and CLI behavior through the compiled binary
  (`ax version` unchanged first line; `--preflight` text and `--json`
  shapes; unknown lane/option; missing contract dir; version mismatch;
  `--lane rust-lane` fake-PATH probes: exact-line wrong-commit refusal,
  missing `charon-driver`, missing `rustc-dev`, and no-lane
  `NOT_APPLICABLE`; replay execution intent derivation selects the manifest
  `nim` lane with no hardcoded lane id; execution-intent `NOT_SELECTED`
  blocker shape; fixture where the replay lane is selected but Nim is absent
  -> `NOT_READY` naming `nim` with expected `2.2.10`; `--preflight` with a
  fake PATH reaching READY only when Nim `2.2.10` is present).
- `tests/integration/test_ci_contract_e2e.nim` -- `ax prove` replay execution
  intent E2E: a proposal selecting the committed replay-stamping toml d2-agent
  spec (through a state runtime overlay re-pinned to a synthetic subject
  module) fails closed at preflight naming `nim` and `2.2.10` when Nim is
  absent from PATH or is the wrong version, writes no proof state, and leaves
  the subject checkout untouched.
- `tests/unit/test_bundle_tool_scope_lock.nim` — `validateRuntimeContractRaw`
  pure binding (valid v1, wrong schema, malformed, version mismatch, empty
  components).
- `data/hermetic_test_baseline.json`: unchanged; the new test is registered
  in `Makefile` `test-unit`.
