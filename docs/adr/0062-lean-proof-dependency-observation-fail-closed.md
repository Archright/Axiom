# ADR-0062: Fail-closed Lean proof-dependency observations

## Status

**Accepted - 2026-12-20.** Closes the remaining Lean sorry/allowlist observation gaps.

## Context

Three legacy paths could accept a Lean proof without a well-formed dependency
observation or against a looser allowlist:

- `sorryGateValid` treated an absent `#print axioms` section as valid, and the
  parser accepted malformed dependency lines as an empty axiom set.
- `lean_lsp_compiler.compileLeanSource` compiled without appending a
  `#print axioms` probe; `runLeanCompiler` rejected only literal sorry strings,
  not arbitrary user-declared axioms.
- `lean_lsp_protocol.getAccumulatedAxiomDiagnosticsFor` accepted any diagnostic
  mentioning "axioms", so a non-report message could pass the LSP gate.
- `axiom_set_verifier` carried a different approval list and heuristic fallback.

## Decision

1. `lean_replay` requires a well-formed dependency observation; absent or
   malformed sections reject. `funext` and any non-primitive name stay rejected.
2. `compileLeanSource` appends `#print axioms <declaration>` probes for every
   declared theorem/lemma/def; `verifyGeneratedLeanSourceWithCompiler` requires
   an allowlisted, well-formed observation. Negative-mutation compile behavior
   is unchanged.
3. `axiomReportMessageValid` admits only the clean form or a balanced bracketed
   dependency line; the LSP router uses it before trusting diagnostics.
4. `axiom_set_verifier` mirrors the canonical INV-6 set
   {propext, Classical.choice, Quot.sound} and rejects every unregistered or
   heuristically categorized name.

## Consequences

- A proof whose observation is missing, malformed, or names a custom axiom is
  not reported as verified on compiler/LSP/replay paths.
- Legitimate clean proofs and allowlisted-axiom proofs keep their verdicts.
- Capsule verification adds theorem/kernel replay on top of the same
  fail-closed observation rule.
