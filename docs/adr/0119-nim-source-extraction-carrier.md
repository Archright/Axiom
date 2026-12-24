# ADR-0119: Nim source-to-IR extraction and carrier synthesis

## Status

**Accepted - 2026-12-24.** Defines the reusable extraction and carrier layer
for external subjects (#1173, parent #1171): a language-neutral carrier record
schema, the Nim source adapter, the declared `SubjectBinding` consumer
choice, the constructed-model caveat and replay contract, the fail-closed
unsupported reason taxonomy, and the documented Rust adapter contract owned
by #1176. It adds no new gate, required check, verdict value, or authority.

## Context

External-subject carriers were constructed per overlay or lane. The TOML
precedent used constructed IR for stream-coupled gates, and the BytesView
template was modeled as constructed arithmetic IR rather than an extracted
template body. A new repository or function shape therefore required a new
hand-built carrier, and the engine had no reusable source-to-IR layer that
could emit a carrier, its source map, and an explicit extracted-versus-
constructed status. The declared subject binding contract
(`docs/spec/subject_binding_contract.md`) requires each consumer (#1172,
#1173, #1176) to record which digest domain it reads and which fields it
requires.

## Decision

### 1. Language-neutral carrier record

`src/infrastructure/external_ir_materializer.nim` defines the shared record
schema `axiom.extraction-carrier.v1` with fields:

- `schemaVersion`, `status` (`extracted`, `constructed`, `refined`,
  `unsupported`), `unsupportedCode`, `unsupportedDetail`, `carrierName`;
- `sourceMap`: `language` (`nim` or `rust`), `adapterId`, `module`, `symbol`,
  `declaredSourceLines` (carried verbatim from the pin and never parsed,
  re-derived, or repaired), `measuredStartLine`, `measuredEndLine`, and
  `blobSha256`;
- `subjectBindingDigest`, `irDigest`, `modelBoundary`;
- `completeness`: `translationLossFree`, `bindingUniverseComplete`,
  `opaqueExpansionStatus`, `sourceBindingCount`, `irBindingCount`, and
  `completenessDigest`;
- `refinement`: the canonical source-to-IR correspondence obligation
  (`schemaVersion`, `kind = source-ir-correspondence`, `claimSpecDigest`,
  `subjectBindingDigest`, source-map fields, `irDigest`,
  `completenessDigest`, and `sealDigest`);
- `modelCaveats`, `nonClaims`, `replay` (`templateId`, `importModule`,
  `observationKind`, `slots`), `derivedFromExtraction`, and
  `derivationDigest`.

`extractionCarrierToJson` emits the record as JSON, and
`extractionCarrierRecordProblem` validates a record fail-closed. The JSON
form is the cross-language boundary: the core field meanings, validation
rules, digest domains, and seal construction are independent of the language
adapter.

### 2. Declared SubjectBinding consumer choice (contract Sec. 7)

This consumer reads the `axiom.subject-binding.v1` digest domain and
recomputes:

```
subjectBindingDigest = lowercaseHex(SHA-256(UTF8("axiom.subject-binding.v1") || "|"
                       || UTF8(sortedCanonicalJson(binding))))
```

The extraction record stores that lowercase-hex value (no prefix). The
consumer requires every non-optional field of
`docs/spec/subject_binding_contract.md` section 2.1: exact `schemaVersion`;
non-empty `repository`; 40- or 64-character lowercase-hex `commit`; optional
`tree` (absent or a valid 40/64 lowercase-hex object id); `language` in
`nim` or `rust`; non-empty `version`; `target` present as a string (empty is
legal); sorted, duplicate-free, non-empty `features` strings; and at least
one `modules` entry sorted by `module`, each with a relative POSIX `module`
path, a 64-character lowercase-hex `blobSha256`, and at least one `symbols`
entry sorted by `name` with a non-empty `name` and a `sourceLines` string
(empty is legal). The Nim adapter additionally requires the declared
`language` to be `nim`, a matching module and symbol entry for an extracted
carrier, and a declared `blobSha256` equal to the measured sha256 of the
supplied module bytes. A mismatch is refused, never repaired. The declared
`sourceLines` value is carried verbatim into the source map.

### 3. Extraction status and canonical seal

An `extracted` record is produced only when all of the following hold:

- declared binding validation and blob-pin verification succeed;
- the module parses and contains exactly one translatable `func`/`proc`;
- no construct outside the Nim extraction subset is present;
- the Canon translator is loss-free (`translationLossFree = true`), the
  independent binding inventory correspondence holds, and no opaque boundary
  is present (`opaqueExpansionStatus = none`);
- the canonical IR digest is `computeIrDigest(funcDef)`;
- the completeness digest is the sha256 over the canonical JSON of the five
  completeness fields under domain `axiom.extraction-completeness.v1`;
- a refinement obligation of kind `source-ir-correspondence` is present and
  its `sealDigest` is recomputed as the sha256 over the canonical JSON of the
  refinement fields excluding `sealDigest`, under domain
  `axiom.extraction-refinement.v1`.

The obligation binds the claim specification digest (the existing
`specIdentity` value), the declared subject binding digest, the measured
source map, the canonical IR digest, and the completeness digest. Reuse of
the same claim on a second subject requires only a changed declared binding
and subject pin; the same extraction call produces a distinct seal bound to
the second subject's bytes. Validation rejects any extracted record whose
seal, completeness digest, or refinement fields do not recompute.

`refined` is reserved for a source-derived carrier that records an explicit
derivation digest (`derivedFromExtraction = true` and a 64-hex
`derivationDigest`); it keeps the extraction seal and completeness rules.

### 4. Constructed carriers are never mistaken for extraction

A `constructed` record requires a non-empty `modelBoundary` describing the
model-to-source boundary, at least one non-empty `modelCaveats` entry, at
least one non-empty `nonClaims` entry, and a complete replay contract
(`templateId`, `importModule`, `observationKind`, and at least one non-empty
slot). It records `translationLossFree = false`,
`bindingUniverseComplete = false`, `opaqueExpansionStatus = constructed-model`,
zero binding counts, an empty completeness digest, and an EMPTY refinement
and seal. Validation rejects any constructed record that carries a seal or
extraction refinement, any non-constructed record that carries a replay
contract or model caveats, and any status whose fields disagree with its
declared state.

For explicit v2 overlay envelopes, `src/cli/external_subject_registry.nim`
also rejects constructed-carrier capabilities (`constructed-gate`,
`arithmetic-law`, `jrpc-errclass`, `ticket-wait`) that omit non-empty
`semanticCaveats`, non-empty `nonClaims`, or a `replay` object. Legacy
compatibility projection documents remain readable while the lane flip is
in progress. The committed TOML (`constructed-gate`) and BytesView
(`arithmetic-law`) overlays remain constructed carriers with their existing
caveats, replay templates, and verdicts.

### 5. Fail-closed unsupported reason taxonomy

The closed `ExtractionUnsupportedCode` vocabulary is: `parse-failure`,
`symbol-not-found`, `ambiguous-overload`, `unsupported-decl-kind`,
`unsupported-for-loop`, `unsupported-while-loop`,
`unsupported-object-constructor`, `unsupported-cast`,
`unsupported-operator`, `unsupported-prefix-operator`,
`unsupported-case-pattern`, `unsupported-layout-intrinsic`,
`unsupported-construct`, `unsupported-recursion`,
`unsupported-spec-expression`, `translation-loss`,
`loss-free-contradiction`, `binding-universe-incomplete`,
`blob-pin-mismatch`, `invalid-subject-binding`,
`invalid-claim-identity`, `constructed-boundary-missing`,
`constructed-caveat-missing`, and `constructed-replay-missing`.

The Nim adapter pre-scans the function body before translation so loops,
object constructors, casts/conversions outside the untyped call form,
unsupported infix or prefix operators (including `shl`, `shr`, `..`, `in`,
`of`, and `!=`), non-integer case patterns, layout intrinsics
(`sizeof`, `alignof`, `offsetOf`, `offsetOfDotExpr`), recursion, and unknown
node kinds receive their specific reason code instead of a placeholder.
Unsupported records carry no measured span, no IR digest, no boundary, and
no seal. Bounded local loops are recognized explicitly but fail closed with
`unsupported-for-loop` because the Canon extraction path has no loop arm
(`docs/spec/direct_proof_boundary.md` section 3.6); no loop model is
fabricated.

### 6. Nim adapter support boundary

The Nim adapter id is `nim-pnode-canon-v1`. It uses `parseStringAST`,
`findAllFuncDefsP`, `pnodeToCanon`, `axiomBodyCanon`, the independent
binding inventory, and `correspondenceHolds`. Supported loss-free constructs
in the extraction subset are integer arithmetic (`+`, `-`, `*`, `/`, `div`,
`mod`, `%%`), comparisons and boolean operators, untyped call-form integer
conversions (for example `int(x)` and `uint32(x)`), `let`/`var`/`const`
bindings, assignments, `return`/`discard`, `if`/`elif`/`else` and integer
literal `case` expressions, field access, bracket index access, and calls
including `Option`/`Result` methods and sequence/byte access. These forms
survive as IR nodes (`irBinOp`, `irIf`, `irCall`, `irLet`, and so on) and
are recorded as extracted only when the completeness and correspondence
checks pass. Templates, macros, iterators, converters, and methods remain
`unsupported-decl-kind`; they require a constructed carrier through the
separate constructed-carrier path.

### 7. Rust adapter contract (#1176)

Only the adapter and subject binding differ. A Rust adapter emits the same
`axiom.extraction-carrier.v1` JSON record with `sourceMap.language = rust`
and an adapter id of its own (the planned identity is
`rust-charon-llbc-v1`; #1176 registers it). It must:

1. validate the same declared `SubjectBinding` fields and digest domain,
   requiring `language = rust`, the subject module entry, and a blob pin over
   the Rust module bytes;
2. populate the source map with the Rust module path, item symbol, declared
   source lines carried verbatim, measured item span (or zero only for a
   constructed carrier), and measured module sha256;
3. use `extracted` only when the adapter can attest a loss-free translation
   and complete binding universe, with a recomputed completeness digest and
   the same source-ir-correspondence seal domain; otherwise emit a specific
   closed unsupported code or a `constructed` record with explicit model
   caveat, nonClaims, model boundary, and replay contract;
4. never emit an extraction seal on a constructed record, and never present
   a constructed model as extracted;
5. leave Rust extraction and replay implementation to #1176; this ADR and
   the JSON validator are the shared interface exercised by the Nim adapter
   and by a Rust-shaped constructed record in the unit tests.

### 8. Zero-Footprint

Extraction and constructed-record synthesis operate on supplied source bytes
and perform no subject-tree writes. The Nim adapter receives source content
as a string; the legacy resolver materializer keeps resolver-owned read-only
source acquisition with no CWD fallback. Blob-pin verification hashes the
supplied bytes. Tests compute a tree digest before and after extraction and
constructed synthesis and assert the subject tree is unchanged.

## Consequences

- Descriptor-driven extraction is reusable across similar modules and
  subjects: the same claim identity can be instantiated on two subjects by
  changing only the declared subject binding and pin, producing distinct
  binding and seal digests with no engine code change.
- Extracted carriers retain measured source provenance, blob-pin
  verification, completeness evidence, and a canonical correspondence seal;
  constructed carriers remain explicitly caveated and replay-bound and
  cannot carry an extraction seal.
- Unsupported constructs fail closed with a specific reason code rather than
  a fabricated model.
- TOML and BytesView remain constructed carriers with their existing
  caveats, replay contracts, and verdicts; `docs/spec/direct_proof_boundary.md`
  still records the `EA_UNSUPPORTED: ckVarTy` extraction differential for
  their governed generic procs.
- Non-goals remain full Nim semantics, arbitrary macros, FFI, concurrency,
  unbounded loops, replacing the replay harness, and automatic discovery of
  which function or property to verify.
