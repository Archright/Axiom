# ADR-0122: Rust extraction carrier adapter (`rust-charon-llbc-v1`)

## Status

**Accepted - 2026-12-24.** Registers the Rust adapter for the shared
`axiom.extraction-carrier.v1` record (#1176). It reuses the existing Rust
verification pipeline as the loss-free attestation and adds no verdict, gate,
or authority.

## Context

ADR-0119 defines the language-neutral extraction carrier record and leaves the
Rust extraction/replay implementation to #1176. The Rust subject pipeline
already owns the certified-subset extraction path: LLBC text is translated to
the shared `RustCanonical` grammar (`llbc_to_canonical`), the canonical is
validated against the closed grammar, and the dual Nim/reference derivation
differential (`rust_extraction_agreement`) yields the `ea*` verdict. What was
missing was the adapter that projects a Rust subject through the shared
extraction carrier interface with the same binding digest, blob-pin check,
completeness digest, source-ir-correspondence seal, and closed unsupported
codes that the Nim adapter uses.

## Decision

1. Register `rust-charon-llbc-v1` as the Rust adapter identity
   (`RustExtractionAdapterId` in `external_ir_materializer.nim`). The shared
   `buildExtractedCarrier` helper assembles an extracted carrier only when an
   adapter has already attested a loss-free translation and complete binding
   universe, reusing the same declared `SubjectBinding` validation, blob-pin
   verification, completeness digest domain
   (`axiom.extraction-completeness.v1`), and refinement seal domain
   (`axiom.extraction-refinement.v1`) as the Nim path. It refuses a non-Rust
   adapter id for `language = rust` and a non-Nim adapter id for
   `language = nim`.
2. Add `extractRustCarrier` to `rust_rust_pipeline.nim`. Inputs: LLBC text,
   module path, symbol name, measured Rust module source bytes, claim spec
   digest (64 lowercase hex), and a declared `axiom.subject-binding.v1`.
   - Validate the declared binding (`language = rust`), require the module and
     symbol entries, and require the binding blob pin to equal the measured
     sha256 of the supplied Rust source bytes.
   - Measure the item span of `fn <symbolName>` directly from the supplied
     source (comment/string aware brace matching; fail-closed on missing,
     ambiguous, bodyless, or unbalanced declarations). Declared source lines
     are carried verbatim from the binding.
   - Run the existing Rust pipeline outcome (producer plus differential, or a
     supplied precomputed outcome for unit tests). Emit `extracted` only when
     the producer succeeded, the agreement verdict is `eaAgree`, the canonical
     function and module paths match the request, and the canonical-to-IR
     binding universes correspond (parameters plus non-return assigned places
     compared with `irBindingNames` of the non-inlined derivation). The record
     `irDigest` is the differential `nimDigest`, so the carrier co-binds with
     the Rust lane certificate `irHash`; completeness counts are the measured
     source/IR binding counts.
   - Every other outcome is `unsupported` with a closed reason code: producer
     grammar rejection -> `unsupported-construct`; producer structural
     failure -> `parse-failure`; wire-set rejection -> `unsupported-construct`;
     derivation mismatch -> `loss-free-contradiction`; input-contract refusal
     (LLBC/source binding) -> `invalid-subject-binding`; reference/internal
     failure -> `binding-universe-incomplete`; pipeline exception and invalid
     IR digest -> `translation-loss`; span measurement failure ->
     `symbol-not-found`, `ambiguous-overload`, or `parse-failure`; binding
     errors -> `invalid-subject-binding`, `blob-pin-mismatch`,
     `invalid-claim-identity`.
3. Add `constructRustCarrier`, a thin wrapper over the shared
   `constructCarrierRecord` with fixed `language = rust` and adapter id
   `rust-charon-llbc-v1`. It requires a Rust binding, a model boundary, at
   least one caveat and non-claim, and a replay contract; it never emits an
   extraction seal or `derivedFromExtraction = true`.
4. The unit contract test (`tests/unit/test_external_subject_registry.nim`)
   exercises the committed Rust probe (`add_u8`), every fail-closed reason,
   the constructed path, and one language-neutral lane definition bound to a
   Nim subject and a Rust subject with only adapter and binding changed; the
   Rust carrier's `subjectBindingDigest` equals the instantiated lane's
   `subjectBindingDigest`.

## Consequences

- Rust subjects project through the same `axiom.extraction-carrier.v1` record
  and source-ir-correspondence seal as Nim subjects; only the adapter id,
  language, and subject binding differ.
- Unsupported Rust constructs fail closed with a specific reason code and are
  never reported as extracted, verified, or proved.
- No new verdict, gate, CLI surface, or authority is introduced.
