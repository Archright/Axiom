# ADR-0126: Capability disclosure separates adapter status from subject reachability

## Status

**Accepted - 2027-01-01.** Amends ADR-0107 additively. Implements the
capability-disclosure part of issue #1745: `ax capability --json` must not let
an equipped adapter imply that the declared subject symbol is reachable by the
verification frontier. It adds no subject, no `AXIOM_STATE_DIR`, no authority,
and no capability decision, and it changes no existing `status`, `laneClass`,
`adapterEquipped`, or `specRelPath` field meaning.

## Context

`ax capability --json` reported `SPEC-LIBP2P-BV-SLICE` as `EQUIPPED` with
`adapterEquipped: true`. That statement is true about the adapter/dispatch
path, but the declared subject symbol `toOpenArray` is a Nim `template`. The
pre-sieve symbol-validity rule (`src/sieve/sieve_rules.nim`
`evaluateSymbolValidity`) classifies a template as a non-routine declaration
and blocks it with `blocked_non_routine`, which is a fatal pre-sieve terminal
(`src/verification/batch_uap/stages.nim` `isPreSieveTerminalBlock`). A target
that names `toOpenArray` therefore ends `pre-sieved` and never reaches the
obligation pipeline. The disclosure said "equipped" without saying "the
declared subject symbol cannot be reached", so a consumer reading the output
would expect a run on the target to be attempted.

The kind is a property of the subject the spec document names; the catalog
document is the single spec-document authority and already declares the
subject block (`module`, `symbols`, `sourceLines`, `blobSha256`). The
disclosure must project that declaration, not guess from the symbol name.

## Decision

1. Add an optional `subject.symbolKinds` object to a spec document: it maps
   every declared `subject.symbols` entry one-to-one to a Nim declaration
   keyword from the closed pre-sieve vocabulary. The loader
   (`src/cli/external_subject_registry.nim` `validateSubjectSymbolKinds`)
   fails closed when the map is present but is not an object, does not cover
   exactly the declared symbols, has a non-string value, or names a keyword
   outside the vocabulary. An absent map is valid and means undeclared.
2. One keyword vocabulary: `symbolRoutineKeywords` and
   `symbolNonRoutineKeywords` (plus `classifySymbolKeyword`) move to
   `src/core/parser_utils.nim`. `src/sieve/sieve_rules.nim`
   `evaluateSymbolValidity` consumes them, and `src/cli/capability_cli.nim`
   consumes `classifySymbolKeyword`. The disclosure never re-codes the rule.
3. Add two additive per-entry fields to `ax capability --json`:
   - `subjectReachable`: `true` when every declared symbol kind is an
     executable routine keyword; `false` when any declared kind is a
     non-routine keyword; JSON null when the document declares no kind map or
     a shape does not classify (never invented).
   - `subjectReachableReason`: JSON null when `subjectReachable` is not
     `false`; the closed code `subject-symbol-kind-unsupported` when
     `subjectReachable` is `false`.
4. Keep `status`, `laneClass`, `adapterEquipped`, and `specRelPath`
   unchanged. An equipped adapter does not imply a reachable subject symbol:
   `SPEC-LIBP2P-BV-SLICE` stays `EQUIPPED` / `adapterEquipped: true` with
   `subjectReachable: false` and
   `subjectReachableReason: "subject-symbol-kind-unsupported"`.
5. Declare `subject.symbolKinds` in `config/spec/nim_libp2p_bytesview_slice.json`
   (`{"toOpenArray": "template"}`), the only committed document whose declared
   subject symbol is non-routine. Other documents stay undeclared and project
   null.
6. Document the semantics in the capability contract
   (`docs/spec/byo_agent_proposition_contract.md` A13 and the A13 note) and
   extend `tests/unit/test_lane_dispatch_equipped.nim` and
   `tests/unit/test_external_subject_registry.nim`.

## Consequences

- A consumer can tell "the lane is equipped" apart from "the declared subject
  symbol can be reached", without breaking existing readers of `status`.
- The disclosure stays a pure projection of the committed catalog plus the
  engine dispatch truth; no run is executed and no subject is required.
- `subjectReachable` is only as honest as the declaration: an undeclared
  document projects null, and a wrong declaration would project the declared
  value. The declaration is pinned by the catalog tests.
- Changing the shared keyword vocabulary changes both the pre-sieve rule and
  the disclosure together, because they read one SSOT.
