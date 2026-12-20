# Lean Sorry Gate — Fail-Closed Verification

> Status: Implemented (P3a)
> Applies to: `src/core/judge/lean_replay.nim`, `src/verification/lean_lsp_compiler.nim`,
> `src/personas/judge.nim`, `src/verification/certificate_verifier.nim`
> Precedent: [DEBT#296](../DEBT_REGISTRY.md) — `vacuityProven from substring match` was theater;
> this gate closes the remaining gap by making **proof-dependency honesty** a hard gate.

## 1. Problem

Lean 4's kernel accepts a proof that compiles, but a proof may still be **vacuous or
fake** when it silently depends on `sorryAx` (the axiom emitted by the `sorry` placeholder)
or on arbitrary user-defined axioms. Compilation success (`exitCode == 0`) does **not**
guarantee that the proof term is honest.

Previously:

- `runLeanReplay` returned `isValid = true` on any successful compile, ignoring the
  `#print axioms` output it was already collecting.
- `runLeanCompiler` treated `verified = (exitCode == 0)` — a `sorry`-filled proof passed.
- The Judge's Leanstral shortcut hardcoded `leanKernelVerified: true`.
- Pure-Lean kernel certs were deep-verified without recording or checking their axiom
  dependencies.

All four were theater signatures (§0.9): the appearance of verification without its
substance. This gate makes them fail-closed.

## 2. Fail-Closed Sorry Gate

The gate is **fail-closed**: absence of proof (missing/malformed `#print axioms` section,
missing/empty `axiomsUsed`, rejected axiom) yields `isValid = false` / `verified = false` /
`dvcLeanNotVerified`, never an implicit success. A legitimate proof must *prove* its
honesty by presenting a well-formed dependency observation with no banned axiom (section
3.1). Capsule flows additionally bind that observation to the explicitly requested
declaration and a kernel replay (section 3.2).

## 3. `#print axioms` Mechanism

`runLeanReplay` already appends a `#print axioms <theoremName>` command to the temporary
Lean source (DEBT#002, "Force `#print axioms` to expose proof dependencies"). On a clean
compile the command emits, on stdout:

```
'my_clean_proof' does not depend on any axioms
```

or, when the proof depends on axioms:

```
'my_sorry_proof' depends on axioms: [sorryAx]
'my_classical_proof' depends on axioms: [propext, Classical.choice, Quot.sound]
```

`parsePrintedAxioms` (in `lean_replay.nim`) parses the bracketed, comma-separated name
list. The section is considered **present** only when a `depends on axioms` line is found.

### 3.1 Absent or malformed section rejects (fail-closed)

If the compiler output contains no well-formed `#print axioms` dependency line,
`parsePrintedAxioms` reports the section as absent and `sorryGateValid` returns `false`.
A malformed dependency line (for example an unclosed bracketed list) is also reported as
absent, never as an empty dependency set. A missing observation is itself a red flag (see
section 6) and never an implicit success.

**Capsule flows are equally fail-closed here.** In the evidence capsule contract
([evidence_capsule_contract.md](evidence_capsule_contract.md) §2.1), an absent
`#print axioms` observation is missing evidence: the claim is `UNKNOWN`/`FAIL`, never
`PASS`.

### 3.2 `#print axioms` is an observation; `leanchecker` is the replay step

`#print axioms` is an **observation** of the compiled theorem's dependency list: it is not
itself a proof, and a matching list is not a second kernel check. The capsule
`proofValidity` axis therefore requires both:

1. the `#print axioms` observation matches the canonical primitive allowlist (§4); and
2. `leanchecker <Module>` replays the produced `.olean` through the same Lean kernel in a
   fresh process and accepts the theorem.

Plain `leanchecker` is the **mandatory** gate. `--fresh` (full import-closure replay) is an
**opt-in deep mode**, not a default: on Lean 4.33.0 an `Init`-importing artifact costs
69–98 s and a `Std` artifact ~130 s, exceeding the 120 s re-execution budget and turning
valid artifacts into fail-closed rejections. When the toolchain is digest-pinned, `--fresh`
adds no second trust root; it only re-validates imported oleans that the pin already assumes.

The checker binary must be pinned by path **and** SHA-256. A checker resolved from `PATH` or
an environment override (`AXIOM_LEANCHECKER_CMD`) is not a gate: `/bin/true` satisfies it.

`leanchecker` is not a second, independent kernel. It replays the `.olean` declarations
through the pinned Lean kernel; it is an independent *process* replay, not an independent
*checker implementation*. A checker pass establishes no more than kernel acceptance of the
replayed artifact. Both steps are required by
[evidence_capsule_contract.md](evidence_capsule_contract.md) §2.1; neither replaces the other.

**`#print axioms` is forgeable producer output.** A source comment containing `#print axioms`
suppresses the appender, and `run_cmd` / `#eval` runs at compile time and can print a fake
`does not depend on any axioms` line for a `sorry` proof; a decoy theorem earlier in the file
can absorb the observation. The observation is therefore bound to the explicitly requested
declaration (never “the first theorem/def”), the `.olean` must replay through the kernel, and
`run_cmd` / `#eval` / `debug.skipKernelTC` are rejected in capsule flows. `#print axioms` is
blind to `debug.skipKernelTC`; `leanchecker` is the step that catches it.

## 4. Primitive axiom allowlist

The canonical **primitive** allowlist is exactly three Lean primitives:

| Primitive axiom | Purpose |
|-------|---------|
| `Classical.choice` | Choice / excluded-middle taste |
| `Quot.sound` | Quotient soundness |
| `propext` | Propositional extensionality |

These are the only primitive axioms a legitimate applicable proof (`decide`, `omega`,
recursion via theorems) may depend on. Verified on Lean 4.33.0: the kernel's primitive
axioms are `propext`, `Classical.choice`, `Quot.sound`; any **other** named *axiom* in the
printed list is rejected.

**`funext` is a theorem alias, not a primitive axiom.** On Lean 4.33.0,
`#print axioms funext` prints `[Quot.sound]` — `funext` is a theorem whose dependency is
`Quot.sound`. It is not an allowlist member and must not be accepted by a primitive-axiom
check. If a producer-side list still carries `funext`, label it **"theorem alias, not a
primitive axiom"** and remove it from the primitive-axiom set; accepting it as an axiom is a
classification error. A theorem that uses functional extensionality is admissible through its
actual printed dependency (`Quot.sound`), not through a `funext` spelling.

`sorryAx` / `Lean.sorryAx` are always rejected by exact-name match.

The primitive allowlist is intended to be mirrored in:

- `lean_replay.nim` → `leanBuiltinAxiomAllowlist`
- `certificate_verifier.nim` → `leanCertBuiltinAxiomAllowlist`
- `ax_vacuity_check.lean` → `builtinAxiomAllowlist` (the Lean-side linter)

**Implementation status (code aligned, 2026-11-20)**: the code mirrors now carry the
three-element primitive set above (`lean_replay.nim`, `certificate_verifier.nim`,
`ax_vacuity_check.lean`; `funext` entries removed). Before this alignment the mirrors
carried a four-element array whose fourth entry was `funext` — a legacy classification:
under this contract `funext` is a theorem alias, not a primitive axiom, and the
primitive-axiom check is the three-element set above. The presence of `funext` in a
producer-side allowlist remains redundant at best (a theorem's printed dependency is
`Quot.sound`) and must never be cited as evidence for accepting `funext` as a primitive
axiom.

## 5. Enforcement Points

### 5.1 `runLeanReplay` (src/core/judge/lean_replay.nim)

In the `exitCode == 0` success branch, before returning `ok(...)`:

```nim
let (axiomSectionPresent, printedAxioms) = parsePrintedAxioms(output)
let replayIsValid = sorryGateValid(axiomSectionPresent, printedAxioms)
ok(LeanReplayResult(isValid: replayIsValid, ...))
```

The replay still returns `ok(...)` but with `isValid = false` when the sorry gate rejects,
including an absent or malformed `#print axioms` section, so callers that consume
`isValid` (notably the Judge) inherit the fail-closed verdict.

### 5.2 `runLeanCompiler` (src/verification/lean_lsp_compiler.nim)

`compileLeanSource` appends one `#print axioms <declaration>` probe per declared
theorem/lemma/def. `verified` requires `exitCode == 0`, the combined output to
contain none of `declaration uses 'sorry'`, `sorryAx`, `Lean.sorryAx`
(case-insensitive), and a well-formed `#print axioms` report whose names are all
on the primitive allowlist. An absent/malformed report or any non-allowlisted
name fails closed (`verified = false`). The LSP diagnostic drain uses the same
strict report-line check (`axiomReportMessageValid`).

### 5.3 Judge Leanstral shortcut (src/personas/judge.nim)

`leanKernelVerified` is **derived** from `runLeanReplay`'s verdict instead of being
hardcoded:

```nim
let leanKernelVerified = leanReplayResult.get().isValid
```

### 5.4 Pure-Lean kernel cert deep-verification (src/verification/certificate_verifier.nim)

When a kernel cert is verified purely by Lean (`solverMeta.leanCompilerVerified == true`
**and** `smtlib2` empty), `isDeepVerified` now requires:

1. a **recorded, non-empty** `axiomsUsed` array field; and
2. that array contains **no** `sorryAx` / `Lean.sorryAx`; and
3. that every printed name is on the **primitive** allowlist (§4); `funext` is not a
   primitive spelling and is not accepted by this check.

Otherwise it returns `dvcLeanNotVerified`.

Z3-based kernel certs (`leanCompilerVerified == false`, non-empty `smtlib2`, e.g.
`clampTimeoutMs`, `proximityScore`) are **untouched** and remain `dvcSuccess` — the branch
is gated on `leanVerified && smtlib2.len == 0`, so they never enter it.

## 6. Registry / Audit Honesty

A consequence of the fail-closed design: an existing pure-Lean kernel cert **without** a
recorded `axiomsUsed` field now fails deep verification. This is intentional — such certs
have no auditable proof-dependency trail and must be re-issued with the field. Regress
only by adding a genuine `axiomsUsed` list, never by weakening the gate.

The same fail-closed principle governs capsule flows: an absent `#print axioms`
observation is missing evidence, so `proofValidity` is `UNKNOWN`/`FAIL`
([evidence_capsule_contract.md](evidence_capsule_contract.md) section 2.1). There is no
section-absent pass in either replay or capsule verification.

## 7. Relation to DEBT#296

DEBT#296 documented `vacuityProven = verified AND source contains "ax_vacuity_check"` —
a substring check that granted vacuity-proof simply by mentioning the linter. Its
remediation shipped the Lean-side `ax_vacuity_check` tactic and fail-closed phases. This
gate extends the same principle to the **replay / compiler / cert** layers: proof
dependencies must be inspected from the compiler's own `#print axioms` output, not inferred
from substring heuristics, and any `sorry` dependency is rejected fail-closed.
