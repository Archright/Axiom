# Local Toolchain & Environment Prerequisites (Quirks)

> **AGENTS.md §0.5 (Quirk Mandate).** Discovered toolchain/environment
> prerequisites and invocation-scope behaviors must be persisted as a
> quirk/prerequisite record so stateless agent sessions do not re-discover them.
> This file is that record for the LOCAL developer lane described below.
>
> **Observed**: 2026-11-30 host session - WSL Ubuntu-24.04; Nim 2.2.10; Lean
> 4.33.0 via elan (`lake` 5.0.0-src); `rustc` 1.75.0 present with **no**
> `rustup`. Tagging: **[measured]** = re-observed on the cited host command in
> this session; **[established]** = prior-session machine-verified observation,
> recorded here but not re-run in this document.

## Purpose

This document records the local machine prerequisites, and one invocation-scope
behavior, that are required to run - locally - the two unit tests named here and
the nimtry gate at whole-tree scope, none of which is exercised by the required
CI lanes. It exists under the AGENTS.md §0.5 Quirk Mandate so that a fresh
checkout plus a fresh agent do not misattribute an environment gap (missing Lean
or Rust build products, or a single-file nimtry invocation) to a code defect. It
is descriptive and diagnostic only: it enforces nothing, registers no debt
entry, and changes no code, gate, `config/`, `.gitignore`, or CI.

## Prerequisite matrix

| Symptom (local) | Root cause | Official remedy command | Verification |
|---|---|---|---|
| `printf '{"files":["src/cli/main.nim"]}' \| bin/run_gate` exits 1 with `SAFETY-proc-purity: computeSourceTreeHash (src/cli/main.nim:53) is proc but has no transitive I/O calls` - a **false positive** [established] | Single-file invocation scope: the purity reverse-BFS in `src/gate/nimtry/purity_queries.nim` resolves I/O reachability over a **whole-tree** call graph; a one-file payload cannot resolve the cross-file I/O callee, so an impure `proc` is misclassified as non-I/O. | Run at whole-tree scope: `bin/nimtry src` (`nimtry` also accepts `--full-tree`; `docs/spec/nimtry_policy.md`). | `bin/nimtry src` exits 0 (PASS) against the anchored violation baseline (4376) - i.e. no *new* violations; the single-file exit-1 reproduces the scope artifact. [established] |
| `tests/unit/test_bug_verdict_projection.nim` fails its golden leg when `proofs/.lake/build/bin/ircheck` is absent [established] | `ircheck` is the Lean reference-extractor `lean_exe` target (`proofs/lakefile.lean:35`); it is a gitignored ~119 MB build product (`.gitignore:108` `proofs/.lake/`) and therefore absent in a fresh checkout. | `cd proofs && lake build ircheck` (Lean 4 / Lake; toolchain pin `leanprover/lean4:v4.33.0` in `proofs/lean-toolchain`). | `test -x proofs/.lake/build/bin/ircheck`; then `nim c -r tests/unit/test_bug_verdict_projection.nim`. |
| `tests/unit/test_rust_replay_adapter.nim` toolchain-identity assertions fail (`record.rustComponents.len == 0`, `unpinned.rustChannel.len == 0`) [established] | Host has `rustc` but **no** `rustup`, so `<sysroot>/lib/rustlib/components` is absent (`sysroot=/usr`; no `lib/rustlib/components`) and `rustup show active-toolchain` is unavailable. The test skips only when `rustc` itself is absent (its own policy), so a rustc-without-rustup host reaches the identity assertions. | Install rustup: `curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \| sh`; then `. "$HOME/.cargo/env"`; verify `rustup show active-toolchain`; add a component with `rustup component add rust-src` (any component materializes the components file). | `command -v rustup`; `test -r "$(rustc --print sysroot)/lib/rustlib/components"`; `rustup show active-toolchain`. |
| CI is green while the above prerequisites are unmet locally [established] | The two named unit tests are members of `Makefile` `TESTS_FAST_UNIT` (the local `make test-fast` lane), not a required CI lane; separately the gateway test suite is dormant under the unpromoted SL-09 slice (`config/policy/epoch_manifest.json` lists `SL-09` in `notYetImplementedSlices`). Green CI therefore does not demonstrate these prerequisites are satisfiable in CI. | Run locally: `make test-fast`, or a single target with `make test-fast-one T=tests/unit/<file>.nim`. | Observe `make test-fast` enumerates both files; their absence from CI logs is expected, not a pass. |

## The nimtry single-file false positive is NOT a code fix

The `SAFETY-proc-purity` flag on `computeSourceTreeHash` under a one-file payload
is a **context-of-invocation** limitation, not a defect in `src/cli/main.nim` or
in the purity analysis. `src/gate/nimtry/purity_queries.nim` computes I/O
reachability by a reverse BFS seeded from I/O modules over a call graph that must
contain the whole source tree; a single-file payload omits the callee that
transitively reaches I/O, so an impure `proc` is misclassified as non-I/O. The
same code passes at whole-tree scope (`bin/nimtry src` -> exit 0).

The correct response is to change the **invocation scope**, not to edit source,
add a whitelist entry, or weaken the rule. This document does not assert that any
code or gate change is warranted, and none is made here. It is not a code fix.

## Lean golden leg needs `lake`/`lean` on PATH (determined cause)

The golden-leg `lean_kernel_rejected` -> `vdCandidate` / `vsInconclusive` signal
is an **environment (PATH) cause, not a proof regression** [measured 2026-11-30].

The kernel lane executes the rendered artifact via `lake env lean --threads=1
<artifact>.lean` (`src/verification/obligation/canonical_verification.nim:789`).
When `lake`/`lean` are not resolvable on PATH, the kernel check cannot produce an
acceptance and the result folds to `lean_kernel_rejected`. On the reference host
`lake` lives only in `~/.elan/bin` (elan's install dir), which a non-login shell
often omits from PATH.

Measured on a clean `origin/main` worktree with `ircheck` present:

| PATH includes `~/.elan/bin`? | `test_bug_verdict_projection` |
|---|---|
| no  | golden leg -> `lean_kernel_rejected` -> `vdCandidate` (16 OK, 3 FAILED) |
| **yes** | all legs pass (**18 OK, 0 FAILED**), "the real Lean kernel verifies the golden composite (vdVerified, sealed)" |

Remedy: put the Lean toolchain on PATH before running the suite, e.g.

```sh
export PATH="$HOME/.elan/bin:$PATH"   # elan installs lake/lean here
cd proofs && lake build ircheck       # if not already built
```

`ircheck` presence alone is necessary but not sufficient; the kernel call also
needs `lake`/`lean` on PATH. This is the same class of environment prerequisite,
not a defect in the proof or the projection logic.

## Manual diagnostic - `tools/ci/local_toolchain_preflight.nim`

`tools/ci/local_toolchain_preflight.nim` is a read-only, deterministic preflight
for the prerequisites above. It performs no writes and installs nothing: it only
inspects PATH (plus the well-known `~/.elan/bin` and `~/.cargo/bin` install dirs),
the `proofs/` build output, and the Rust sysroot. It exits `0` only when every
required local prerequisite is present, and `1` otherwise. Build and run it with
the project's own toolchain:

```sh
nim c -r tools/ci/local_toolchain_preflight.nim
```

It also prints an informational note that single-file nimtry is scope-limited and
should be run at whole-tree scope (does not affect the exit code).

**Why Nim, not shell (Language Ban).** The enabled `language_ban_gate`
(`src/gate/runners/language_ban_gate.nim`) bans new `*.sh`/`*.py` project source
and does not allowlist `tools/`; only an architect-approved exemption in
`src/policy/python_shell_exemptions.nim` would admit a shell script. Rather than
seek that exemption, this diagnostic is delivered in **Nim**, which is allowlisted
project-wide. It is a read-only manual diagnostic (not wired into a required CI
lane) and enforces nothing.

## Official documentation basis

- **Lean 4 / Lake** - https://lean-lang.org/doc/reference/latest/ : `lean_exe`
  executable targets and `lake build <target>`; `elan` supplies the pinned
  toolchain (pin `leanprover/lean4:v4.33.0` in `proofs/lean-toolchain`). Verbatim
  remedy: `cd proofs && lake build ircheck`.
- **Rust / rustup** - https://rustup.rs/ : official installer line
  `curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh`. The component
  model - the `<sysroot>/lib/rustlib/components` file and `rustup component add`
  - is documented in the rustup user guide, https://doc.rust-lang.org/rustup/
  (concepts/components). Verbatim remedy: the installer above, then
  `rustup show active-toolchain` and `rustup component add rust-src`.

## Related SSOT (avoid duplication)

- `docs/agents/operations.md` Trap 4 - the authoritative
  `(cd proofs && lake build ircheck)` remedy and the `AXIOM_IRCHECK_CMD` override.
- `docs/spec/rust_toolchain_quirks.md` - Rust pin-vs-components behavior.
- `docs/spec/nimtry_policy.md` and `docs/spec/nimtry_transitive_proc_purity.md` -
  nimtry rule set and the transitive-BFS purity mechanism.
- `config/policy/epoch_manifest.json` - SL-09 dormancy (`notYetImplementedSlices`).

## Non-claims

- Descriptive and diagnostic only; it enforces nothing.
- Registers no debt entry and does not modify `AGENTS.md`.
- Makes no code, gate, `.gitignore`, `config/`, or CI change.
- Records the Lean golden-leg `lean_kernel_rejected` signal as an environment
  (PATH) cause -- `lake`/`lean` must be on PATH for the kernel lane -- resolved
  by putting `~/.elan/bin` on PATH; it is not a proof or projection defect.
- Does not claim the Rust identity sub-case is fixed (a sibling change addresses
  it).
