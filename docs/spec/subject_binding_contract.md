# Subject Binding and Adoption Record - shared data-model contract (SSOT)

> **Status**: Normative data-model contract (v1, 2026-12-21). Issue #1175 owns this
> document; #1172, #1173, and #1176 consume it. It defines one **declared**
> subject-binding record and one **adoption** record, their canonical digest
> domains, and the reuse rule that ties a binding change to fresh extraction. It
> creates no gate, no verdict, no producer, and no new required check.
> **Related**: [obligation_semantics.md](./obligation_semantics.md) (measured
> binding, Sec. 2.1a and Sec. 2.1a-4), [adopted_model_observation_contract.md](./adopted_model_observation_contract.md)
> (adoption is a human act, Sec. 2 criterion 3), [evidence_capsule_contract.md](./evidence_capsule_contract.md)
> (Sec. 3.2 manifest subject, Sec. 8 digest wire), [productization_contract.md](./productization_contract.md)
> (Sec. 6c Rust lane identity), [cert_lifecycle_contracts.md](./cert_lifecycle_contracts.md)
> (Sec. 11 `claim-v1`), [authority_contract.md](./authority_contract.md),
> [verifier_build_identity.md](./verifier_build_identity.md),
> [strict_completeness_binding.md](./strict_completeness_binding.md),
> [nim_stew_base36_sidecar_contract.md](./nim_stew_base36_sidecar_contract.md) (Sec. 2
> hash-bound adoption), [jrpc_errcode_class_binding_contract.md](./jrpc_errcode_class_binding_contract.md)
> (Sec. 2, Sec. 2.1).

---

## 1. Scope, non-goals, authority

### 1.1 Scope

Subject identity in this repository currently has several shapes that agree on
some fields and disagree on others: a registry spec pin in `config/spec/*.json`,
an `adoption.subject` pin in some sidecar documents, a measured
`ObligationSubjectBinding`, a replay-evidence subject triple, a capsule manifest
subject, a Rust lane identity sidecar, and the merge-admission
`VerificationSubject`. Each shape exists for a reason, and none of them is wrong.
What is missing is one statement of which fields name **the subject bytes** and
which fields name **the claim**, so that later work composes the shapes instead
of inventing an eighth one.

This document supplies that statement. It defines:

1. one **declared** `SubjectBinding` record (Sec. 2) that names the subject bytes
   and the declared extraction inputs, with a canonical digest;
2. one **adoption** `AdoptionRecord` (Sec. 3) that names what was adopted, on
   which binding, by whom, under which grammar;
3. the **re-extraction rule** (Sec. 4) that makes a binding change invalidate
   previous extraction, observation, and adoption products;
4. the **mapping** from every existing shape onto this vocabulary (Sec. 5), with
   no parallel identity;
5. the fields that must **not** move into a subject binding (Sec. 6), because
   they are hashed into the claim identity.

### 1.2 Non-goals

- No new gate, verdict producer, exit code, enum, certificate kind, or required
  check. This document changes no verdict path.
- No digest rotation. `specIdentity` (SpecID), the bound obligation id, the
  capsule digest wire, the Rust comparison record identity, and the
  `VerificationSubject` id keep their current composition. Every value already
  pinned in `config/spec/*.json` stays byte-identical after this document lands.
- No schema migration of the eight `config/spec/*.json` documents, and no change
  to `docs/spec/evidence_capsule_contract.md` Sec. 3.2 or Sec. 8. This document
  also touches no compile-cache input: the B-layer key closure digests
  `docs/spec/spec_registry.json` and three `| SPEC-ID |` cells of
  `docs/spec/three_tier_contract_architecture.md`, and this document adds
  neither (`.github/actions/setup-axiom-toolchain/action.yml`, keygen step).
- No implementation is required by this document. The declared record is a
  contract target for #1172, #1173, and #1176; a consumer opts in explicitly
  (Sec. 7). Until a consumer opts in, no lane reads anything defined here.
- No claim that a declared binding is a measurement. Declaration and measurement
  are separated in Sec. 2.4, and Sec. 5 forbids substituting one for the other.

### 1.3 Authority

- **Claim authority is unchanged.** The only verification-authorizing origin
  remains `soExplicit` (and its canonical derivation); `soMined` is not
  authorized for verification input (`src/core/trusted/specification_artifact.nim`,
  `SpecOrigin`, `isAuthorizedForVerification`).
- **Adoption authority is a human act.** A hash match, a PR head, or an agent is
  not adoption authority; the authority is the committed, hash-bound adoption
  record (`docs/spec/adopted_model_observation_contract.md` Sec. 2 criterion 3;
  `docs/spec/jrpc_errcode_class_binding_contract.md` Sec. 2.1).
- **Measured-binding authority stays where it is.** `computeBoundObligationId`
  remains the single evidence-facing obligation identity
  (`docs/spec/obligation_semantics.md` Sec. 2.1a). This document adds a declared
  coordinate; it does not become a second identity authority.

---

## 2. The declared `SubjectBinding`

### 2.1 Schema

`schemaVersion` is pinned to `axiom.subject-binding.v1`. The record is:

| Field | Type | Required | Meaning |
|---|---|---|---|
| `schemaVersion` | string | yes | Exactly `axiom.subject-binding.v1`. |
| `repository` | string | yes | Subject repository identity, **verbatim as declared** by the pin that produced the record. Non-empty. |
| `commit` | string | yes | Subject commit object id: 40 lowercase hex for sha1 repositories, 64 lowercase hex for sha256 repositories (the same form `isGitRef` accepts in the measured binding). |
| `tree` | string | no | Subject tree object id when the pin declares one. Absent (not empty) when undeclared. |
| `language` | string | yes | Subject source language: `nim` or `rust` today. A new language is a contract amendment. |
| `version` | string | yes | The **declared** subject toolchain version label the extraction is expected to run under. Declared only; the measured counterpart is `toolchainFingerprint` (Sec. 2.4). |
| `target` | string | yes | The lane's declared extraction target: the single `--target` name for the Rust lane, the declared target triple when a lane has one, otherwise the empty string. Empty is a **legal declared value**. |
| `features` | array of string | yes | Declared extraction feature tokens, sorted ascending, duplicate-free, each non-empty (the ordering and duplicate rules the Rust lane already enforces for `claim.cargoFeatures`). Empty array = default invocation. |
| `modules` | array of object | yes | At least one entry, sorted ascending by `module`. |

A `modules[]` entry is `{module, symbols, blobSha256}`, and each `symbols[]`
entry is `{name, sourceLines}`:

| Field | Type | Required | Meaning |
|---|---|---|---|
| `module` | string | yes | Subject-root-relative POSIX path. An absolute path or a `..` form is a malformed record (the Rust lane already treats both as a measurement gap). |
| `symbols` | array of object | yes | At least one entry, sorted ascending by `name`. |
| `blobSha256` | string | yes | 64 lowercase hex sha256 of the subject module bytes at `module` under `commit`. |
| `symbols[].name` | string | yes | Declared symbol name, non-empty. |
| `symbols[].sourceLines` | string | yes | Declared source-line span exactly as the pin states it (for example `101-181`), or the empty string when the pin declares none. It is never parsed, re-derived, or repaired here. |

Example shape (key order carries no meaning; Sec. 2.3 sorts keys):

```json
{
  "schemaVersion": "axiom.subject-binding.v1",
  "repository": "status-im/nim-libp2p",
  "commit": "<40-hex commit>",
  "tree": "<40-hex tree oid>",
  "language": "nim",
  "version": "<declared toolchain label>",
  "target": "",
  "features": [],
  "modules": [
    {
      "module": "libp2p/varint.nim",
      "symbols": [
        {"name": "getUVarint", "sourceLines": "101-181"},
        {"name": "putUVarint", "sourceLines": "101-181"}
      ],
      "blobSha256": "<64-hex digest>"
    }
  ]
}
```

### 2.2 Declared identity is not normalized

`repository` is bound as declared. Existing pins carry provenance text inside the
repository string (the varint overlay declares
`status-im/nim-libp2p (local READ-ONLY clone <workspace>/nim-libp2p; origin ...)`),
and sidecar adoption pins carry a separate `source` string with its own
parenthetical. Normalizing either into a slug would change bytes and therefore
change digests, so this contract forbids normalization.

The consequence is accepted and explicit: **two declarations of the same
repository with different text are two different bindings**. Consumers compare
`subjectBindingDigest` values (Sec. 2.3); they must not compare `repository`
strings across lanes to decide identity.

The same rule applies to digest casing. The registry validator accepts
upper- or lowercase hex for `blobSha256` (`validateSubjectPinObject`), while the
measured binding requires lowercase (`isSha256Hex`). The declared record requires
lowercase, so an uppercase pin is a **mapping failure to report**, not a value to
repair in place. Every pin currently committed is lowercase.

Symmetrically, the record carries no wall clock, no run id, and no absolute path,
so recomputation over the same declaration is stable. This mirrors the
determinism clause of `docs/spec/obligation_semantics.md` Sec. 2.1a.

### 2.3 Canonical digest domain

```
DOMAIN_BINDING = "axiom.subject-binding.v1"
subjectBindingDigest = lowercaseHex(SHA-256(UTF8(DOMAIN_BINDING) || "|"
                        || UTF8(canonicalJson(binding))))
```

- `canonicalJson` is the repository's single canonicalization implementation,
  `sortedCanonicalJson` (`src/core/utils/canonical_projection.nim`): object
  members in sorted key order, arrays in document order, strings escaped by the
  standard JSON writer. Because Sec. 2.1 already requires every array to be
  sorted, document order is a function of the values.
- This is **not** the capsule digest wire. `docs/spec/evidence_capsule_contract.md`
  Sec. 8.1 defines a length-framed `enc` encoding under the domain
  `axiom.evidence-capsule.v1`, and its tags are not reused across contracts. The
  binding digest is also not RFC 8785 JCS. It is a separate domain, so no
  existing digest can collide with it.
- A consumer recomputes the digest from the declared bytes. A digest it did not
  recompute is not a binding digest; a mismatch is a refusal, never a repair.

### 2.4 The measured counterpart, and what this record may not carry

`ObligationSubjectBinding` (`src/verification/obligation/obligation_types.nim`)
remains the **measured** binding: its components are measured from the tree, the
module bytes, the lowered IR, the extraction agreement, the completeness record,
the rendered Lean source, and the measured toolchain fingerprint. It answers
"which lowered subject semantics is this claim about", and it is the only input
to the evidence-facing obligation id (`computeBoundObligationId`;
`docs/spec/obligation_semantics.md` Sec. 2.1a).

The declared `SubjectBinding` answers a different and earlier question: **which
subject bytes and extraction inputs were declared**. The two records are related
but not interchangeable:

| Question | Declared `SubjectBinding` | Measured `ObligationSubjectBinding` |
|---|---|---|
| Who states the subject? | A committed artifact (pin, overlay, sidecar) | The pipeline, by measuring |
| What is the digest? | `subjectBindingDigest` (Sec. 2.3) | `computeBoundObligationId` |
| Toolchain | Declared `version` label | `toolchainFingerprint` (measured bundle) |
| Failure mode | Mismatch with the declaration | Any unmeasured component yields `""` |

A disagreement between the declared `version` and the measured
`toolchainFingerprint` is a **measurement gap**, reported by the consumer through
its existing channel. It is not a new verdict, and this document defines no
status for it.

The declared record carries **no claim-law fields**: no assumptions, no
predicate, no derivation rule, no domain bound, no fixture literal, no
`obligationTupleId`, and no `irDigest`. Those live in the specification artifact
(Sec. 6).

---

## 3. The `AdoptionRecord`

### 3.1 Schema

Adoption is its own record, not a section of the subject binding. `schemaVersion`
is pinned to `axiom.adoption-record.v1`.

| Field | Type | Required | Meaning |
|---|---|---|---|
| `schemaVersion` | string | yes | Exactly `axiom.adoption-record.v1`. |
| `adoptedSpecHash` | string | yes | The existing SpecID (`specIdentity`) of the adopted proposition content. Composition unchanged. |
| `subjectBindingDigest` | string | yes | The Sec. 2.3 digest of the declared binding the adoption was made against. |
| `adopter` | string | yes | The human adopter identity recorded by the adoption act. |
| `adoptedAt` | string | yes | Adoption date as recorded by the act. |
| `basis` | string | yes | The basis of the adoption, as recorded. |
| `grammarVersion` | string | yes | The grammar the adopted content is expressed in; per lane, the loader already pins a closed value (for example the sidecar grammar). |
| `provenance` | string | yes | The content authorship chain. Authorship confers no authority. |

### 3.2 Digest domain

```
DOMAIN_ADOPTION = "axiom.adoption-record.v1"
adoptionRecordDigest = lowercaseHex(SHA-256(UTF8(DOMAIN_ADOPTION) || "|"
                       || UTF8(canonicalJson(adoption-record))))
```

`jrpcErrclassAdoptionDigest` (`src/cli/axiom_engine.nim`) is the only adoption
digest implemented today. It computes
`jrpc-errclass-adoption-v1|spec=...|adopter=...|adoptedAt=...|basis=...|grammar=...|source=...|module=...|symbol=...|commit=...|blob=...|provenance=...`
and is the value carried into `constructedModelAdoptionDigest`
(`docs/spec/obligation_semantics.md` Sec. 2.1a-4). The record field set above is
the same adopted-content set: the seven fields it lists, with the subject
contribution folded into `subjectBindingDigest` instead of being re-inlined as
`source`, `module`, `symbol`, `commit`, and `blob`.

That per-lane digest **remains** the value of `constructedModelAdoptionDigest` in
existing artifacts. The Sec. 3.2 domain is additive: it replaces nothing and no
sealed identity changes. Three differences are deliberate and must be read as
differences, not corrections:

1. the subject contribution is a digest, not five inlined strings;
2. the domain string is record-wide, not lane-wide;
3. the field order is canonical-JSON key order, not a hand-written label order.

Because of (1), `adoptionRecordDigest` and any per-lane adoption digest of the
same act are different values. Nothing may compare them for equality.

### 3.3 `claimOwnership` is a projection of this record

Older overlays carry `claimOwnership`. Its committed shapes vary: the d2 and
bytesview overlays carry `{owner, contract, adoptionRef, provenance}`, while the
base36 relational and base32 rem overlays carry only
`{owner, contract, adoptionRef}`. `validateOwnershipObject`
(`src/cli/external_subject_registry.nim`) requires the four-key form where it is
invoked, so the three-key form is valid only on its own loader path. This
contract does not change either validator.

Under this contract, `claimOwnership` is a **lossy projection** of
`AdoptionRecord`:

| `AdoptionRecord` | `claimOwnership` projection |
|---|---|
| `adopter` | none. `owner` is a closed ownership **class** (`axiom-defined-rule` or `software-requirement`), not a person. |
| `basis` | `contract` plus `adoptionRef`, joined |
| `provenance` | `provenance` (absent in the three-key form) |
| `adoptedSpecHash`, `subjectBindingDigest`, `adoptedAt`, `grammarVersion` | none |

The projection is not invertible, and that is the point. `claimOwnership` records
who owns the claim in a class sense, not who adopted a proposition against which
bytes, and `adoptionRef` names a document; it carries no digest. Therefore **no
`subjectBindingDigest` and no `adoptedSpecHash` can be derived from a
`claimOwnership`-only overlay**, and no `claimOwnership.owner` value may be read
as an adopter. Those overlays stay valid exactly as they are; they are simply not
`AdoptionRecord`s, and a consumer that requires an `AdoptionRecord` must treat
the absence as absence, not as a satisfied adoption.

### 3.4 Adoption is a human `soExplicit` act

The adoption act is authorized by a human architect and recorded in the committed
artifact. It is not authorized by a hash match, a PR head, an agent, or a CI run
(`docs/spec/jrpc_errcode_class_binding_contract.md` Sec. 2.1;
`docs/spec/adopted_model_observation_contract.md` Sec. 2 criterion 3). The overlay
loader still pins `soExplicit` and refuses any other origin
(`src/core/trusted/specification_artifact.nim`, `explicitSpecFromOverlay`), and
this contract does not widen that gate.

Because adoption binds a **subject binding digest**, re-adoption is required
whenever the binding changes, even if the proposition text is untouched: the
record names the bytes the proposition was adopted *for*.

---

## 4. Re-extraction rule

### 4.1 The reuse key

Any reuse of extraction, observation, completeness, rendered-source, or adoption
products across runs is keyed by the triple:

```
(specIdentity, subjectBindingDigest, engineIdentity)
```

- `specIdentity` is the existing SpecID (`src/core/trusted/specification_artifact.nim`).
- `subjectBindingDigest` is the Sec. 2.3 digest.
- `engineIdentity` is the identity the consuming lane already has: the verifier
  build identity (`docs/spec/verifier_build_identity.md` Sec. 1 to Sec. 3) or the
  measured toolchain fingerprint used as `toolchain=` in
  `docs/spec/obligation_semantics.md` Sec. 2.1a. This document mints no engine
  identity; it only requires that the key include the lane's existing one.

All three components are mandatory. A missing component means no reuse: the
discipline that the empty string is not an identity
(`computeBoundObligationId` returns `""` and callers must refuse to seal under
it) applies unchanged.

### 4.2 Rules

1. **A changed binding mints a new bound obligation id.** The measured binding
   folds the subject tree, the module bytes, the IR, the extraction agreement,
   the completeness record, the rendered source, and the measured toolchain, so a
   changed subject produces a different `computeBoundObligationId`. The declared
   digest is the coordinate that makes this visible before sealing.
2. **A changed binding forces fresh extraction, observation, and adoption.** New
   subject bytes mean the extracted IR, the extraction-agreement legs, the
   completeness record, the rendered Lean source, any replay observation, and the
   adoption record are all stale for the new bytes.
3. **A binding change alone never reuses old extraction.** This holds even when
   the proposition text is byte-identical, and even when `specIdentity` is
   byte-identical. The subject moved; the products belong to the old bytes.
4. **An unchanged key permits reuse only after recomputation.** A reused product
   must still pass the digest recomputations its own contract already requires
   (for example the completeness record keyed by `irDigest`
   (`docs/spec/strict_completeness_binding.md`), the rendered-source hash, and the
   toolchain fingerprint). Reuse is permission to skip work, never permission to
   skip a check.
5. **Within-run memoization is not evidence reuse.** The IR pipeline's
   process-lifetime memo table is keyed on the serialized IR
   (`src/verification/batch_uap/ir_pipeline_runner.nim`,
   `runIrPipelineWithCas`). It is not a cross-run evidence key and conflicts with
   nothing here. No consumer may present a memo hit as evidence for a new
   binding.

### 4.3 What this rule does not do

It changes no cache that exists today and adds no cache. It states the minimum
key content for any reuse of subject-derived products, so that #1172, #1173, and
#1176 cannot each invent a different key.

---

## 5. Mapping the existing shapes (no parallel identity)

### 5.1 Mapping table

Each row is an existing shape, the role it keeps, and how it relates to Sec. 2 and
Sec. 3. "No parallel identity" means: no row gains a second id, and the declared
binding never replaces a row's own identity.

| Existing shape | Where it lives | Role after this contract | Mapping |
|---|---|---|---|
| Registry spec pin `subject{repository, commit, module, symbols, sourceLines, blobSha256}` | `config/spec/*.json`; read by `extractGoverned` on the loader path and by `validateSubjectPinObject` in the d2 validator kit (`src/cli/external_subject_registry.nim`) | Declared subject pin; stays the loader's input | One `modules[]` entry: `module` from `subject.module`, one `symbols[]` entry per declared name with the pin's `sourceLines`, `blobSha256` from the pin. `tree` absent unless declared. |
| Sidecar pin `adoption.subject{source, module, symbol, commit, blobSha256}` | sidecar documents (`config/spec/nim_stew_base36_sidecar.json`, `config/spec/json_rpc_errcode_class.json`); read by `extractGoverned` | Declared subject pin with one symbol | One `modules[]` entry with one `symbols[]` entry; `sourceLines` undeclared (empty). The pin's `source` text is provenance and stays in the document, not in the binding. |
| Top-level `subject` alongside an `adoption` block without `adoption.subject` | `config/spec/nim_libp2p_varint_roundtrip.json` | The pin and the content adoption are separate declarations in one document | The binding comes from the top-level `subject`; the `adoption` block supplies `adoptedSpecHash` only. `extractGoverned` already implements this precedence (adoption.subject wins when present). |
| `ObligationSubjectBinding` | `src/verification/obligation/obligation_types.nim` | **Measured** binding; sole input to the evidence-facing obligation id | Stays as is. Its `subjectGitRef` and `subjectModuleSha256` are the measured counterparts of `commit` and `modules[].blobSha256`. Its `subjectTreeMerkleRoot` is a **Merkle root over the source files**, not a git tree oid (Sec. 5.4). |
| `ReplayEvidence` subject triple `subjectGitRef`, `subjectTreeMerkle`, `moduleSha256` | `src/core/trusted/evidence_calculus.nim`; produced by `src/verification/counterexample_replay.nim` | Replay-time subject pin for a single observation | `subjectGitRef` maps to `commit`, `subjectTreeMerkle` maps to `tree`, `moduleSha256` maps to `modules[].blobSha256`. Naming caveat in Sec. 5.4. |
| Capsule manifest `subject{repository, commit, tree, sourceSetDigest}` | `docs/spec/evidence_capsule_contract.md` Sec. 3.2 | Capsule inventory subject; keeps its own digest wire | `repository`, `commit`, and `tree` share names and meaning. `sourceSetDigest` is a capsule-level source-set digest over the capsule inventory and has **no** declared-binding counterpart; a capsule is not rewritten to add one. |
| Rust lane identity `identity.subject{commit, modulePath, moduleSha256, sourceFingerprint}` plus `claim.cargoFeatures` | `docs/spec/productization_contract.md` Sec. 6c | Lane comparison identity; keeps `axiom.skreport-identity.v3` | `commit`, `modulePath` (as `modules[].module`), and `moduleSha256` (as `blobSha256`) map; `claim.cargoFeatures` maps to `features`. `sourceFingerprint` has no declared counterpart (Sec. 5.3). |
| `VerificationSubject` (`axiom.subject.v2`) | `src/verification/verification_subject.nim` | **Admission** subject: base, head, head tree, policy, scope, evidence | Not a code subject. It is a different axis, out of scope here, and keeps its own wire (`axiom.subject.v2` plus unit-separator framing). |
| `claimOwnership` | `config/spec/*.json`; `validateOwnershipObject`, `validateClaimOwnership` | Ownership **class** metadata (not an adopter identity) | Lossy projection of `AdoptionRecord` (Sec. 3.3). Not invertible; carries no digest. |

### 5.2 What existing pins do not supply

Mapping is not total today, and pretending otherwise would be the overclaim this
document exists to prevent. Two gaps are exact:

1. **`language`, `version`, and `target` are new declarations.** No committed
   `config/spec/*.json` document declares any of them. `features` has an existing
   source only on the Rust lane (`verification_scope.lock` `rust_targets[]`, the
   same sorted set the lane records as `claim.cargoFeatures`). A consumer that
   needs these fields must declare them; it must not infer `version` from a
   measured toolchain or `language` from a file extension and call the result a
   declaration.
2. **Two pins cannot form a `SubjectBinding` at all.**
   `config/spec/base36_sizing_relational_spec.json` and
   `config/spec/nim_stew_base32_rem_spec.json` declare
   `subject{repository, module, symbols, sourceLines}` with **no `commit` and no
   `blobSha256`**. Since both fields are required (Sec. 2.1), those pins have no
   `subjectBindingDigest`. They remain fully valid on their own loader path; they
   are simply outside this record's domain until they declare the missing fields,
   which is an amendment decision, not a normalization.

### 5.3 Declared-scope limits that are accepted, not repaired

- The Rust lane's `subject.sourceFingerprint` binds uncommitted non-module source
  changes through a D1 file-set fingerprint. A commit plus per-module blob pin
  cannot express that, so the declared binding does not supersede it and the Rust
  lane keeps it. Adding a declared field for it is a future amendment, not a
  silent widening.
- The sidecar pin carries no `sourceLines`, and **no committed registry pin
  declares `tree`** (all six `subject` blocks under `config/spec/` omit it).
  Those absences are recorded as absences (Sec. 2.1) and enter the digest
  preimage as empty values or absent keys. A consumer must not fill them in to
  make two bindings comparable.

### 5.4 A naming hazard worth recording

`ObligationSubjectBinding.subjectTreeMerkleRoot` is
`computeSourceMerkleRoot(subject tree)` - a Merkle root over the source files
(`src/core/symbol_graph/global_symbol_graph_builder_part2.nim`).
`ReplayEvidence.subjectTreeMerkle` is produced by
`git rev-parse HEAD^{tree}` (`src/verification/counterexample_replay.nim`) - a
**git tree object id**. The two fields share a name and hold different values.
This document does not rename either (a rename would rotate identities), so
consumers must map by position in the table of Sec. 5.1, never by field-name
similarity.

### 5.5 Claim identity may later reference the binding, under a marker

`docs/spec/cert_lifecycle_contracts.md` Sec. 11 defines the `claim-v1` marker,
under which `claimId`, `specificationId`, `policyId`, `subjectCommit`, and
`witnessDigest` extend the certificate `identityDigest`. Legacy certificates keep
their identity, and a marker field without the marker is rejected
(`src/verification/certificate_identity.nim`).

A future opt-in amendment may allow claim-bound certificates to reference
`subjectBindingDigest`:

1. the reference appears only under an explicit opt-in marker, following the
   `claimBindingContract` precedent;
2. legacy certificates without the marker keep their existing `identityDigest`
   and stay readable;
3. no existing `claimId`, `specificationId`, or `policyId` is recomputed;
4. `subjectCommit` from the witness replay line keeps its current meaning, and
   `subjectBindingDigest` is additional, not a replacement.

This is a **future marker specification**, not an implemented field. Nothing
reads it today, and the amendment that lands it must raise the marker (a
successor to `claim-v1`) rather than extend `claim-v1` in place, so that
already-minted certificates cannot be reinterpreted.

---

## 6. Fields that must not move into subject binding

The following are hashed into `specIdentity` and therefore cannot become subject
binding fields without rotating every pinned `adoptedSpecHash` in the repository:

- **Canonical clause text.** `specIdentity` is
  `sha256(sorted(canonicalSpecIR) joined by "|" | origin ordinal | ruleVersion)`,
  with `typedRole=` appended only when `typedClaimRoleDigest` is non-empty
  (`src/core/trusted/specification_artifact.nim`). This preimage is subject-free:
  it names the proposition, not the bytes.
- **Domain bounds and law clauses.** A domain bound is a clause of the adopted
  proposition. Moving it into the binding would put law text in a record whose
  purpose is to name bytes, and would rotate SpecIDs.
- **Fixture literals and instance tables.** Instance pins are proposition content
  (the error-class lane pins thirteen instance obligations this way). They stay
  in the specification document.
- **The value parameter.** The sidecar lanes declare `valueParam` at document
  level and enforce it against the subject signature at synthesis. It is
  specification content, not binding content.
- **Lane templates.** A document names a `templateId`; the template body never
  travels in JSON and never reaches harness source
  (`src/cli/external_subject_registry.nim`, registry header). A template id is
  therefore neither a binding field nor a clause: it is lane-owned extraction
  machinery, and the lane template / claim specification ownership boundary is
  exactly here.
- **`ruleId`, `ruleVersion`, `specOrigin`.** These three, plus `canonicalSpecIR`,
  are the whole SpecID preimage. None of them becomes a binding field.

Ownership split, stated once: the **claim specification** owns proposition
content, domain bounds, fixtures, and the value parameter. The **subject
binding** owns repository, commit, optional tree, language, declared version,
target, features, modules, symbols, spans, and module digests. A field belongs to
exactly one side; a field that appears to belong to both is clause text wearing a
subject's name.

---

## 7. Changing this contract, and how a consumer opts in

1. **Additive only.** A new optional field may be added without a new domain only
   when its absence is exactly the current digest preimage (absent key). Anything
   that changes a present value, changes array ordering, or adds a required field
   is a new domain string (`axiom.subject-binding.v2`), never an in-place edit.
2. **A new domain must be opt-in.** A consumer switches by naming the new domain;
   declarations produced under the previous domain stay valid and are read by the
   previous reader. This is the same coexistence discipline the registry envelope
   used when it migrated documents additively.
3. **Consumers state their choice.** #1172, #1173, and #1176 each record, in their
   own contract section, which digest domain they read and which fields they
   require. A consumer that requires a field this document marks optional is
   stricter, not more correct, and says so.
4. **No amendment may reach into pinned values.** If an amendment would change
   any `adoptedSpecHash`, any bound obligation id, any capsule digest, or any
   Rust comparison identity already committed, the amendment is out of scope for
   this document and needs its own generation cutover decision.

---

## 8. Verified sources

Each claim above was checked against the file and location listed here, at base
commit `7679fb3e0`.

| Claim | Source |
|---|---|
| SpecID preimage is subject-free (`sorted canonicalSpecIR`, origin ordinal, `ruleVersion`, optional typed role digest) | `src/core/trusted/specification_artifact.nim`, `specIdentity`, `SpecificationArtifact` |
| `soExplicit` pin and `soMined` refusal | `src/core/trusted/specification_artifact.nim`, `SpecOrigin`, `isAuthorizedForVerification`, `explicitSpecFromOverlay` |
| Registry pin fields and fail-closed validation (uppercase hex accepted) | `src/cli/external_subject_registry.nim`, `validateSubjectPinObject` |
| `claimOwnership` fields and validation | `src/cli/external_subject_registry.nim`, `validateOwnershipObject`; `src/core/trusted/bug_attribution_grounds.nim`, `validateClaimOwnership`, `claimOwnershipOwners` |
| Sidecar pin shape and `adoption.subject` precedence | `src/cli/external_subject_registry.nim`, `extractGoverned` |
| Adoption record fields (`adoptedSpecHash`, `adopter`, `adoptedAt`, `basis`, `grammarVersion`, `subject`, `provenance`) | `src/cli/axiom_engine.nim`, `SidecarAdoptionRecord`, `SidecarSubjectPin` |
| Per-lane adoption digest domain | `src/cli/axiom_engine.nim`, `jrpcErrclassAdoptionDigest` |
| Measured binding type, components, and git-ref form | `src/verification/obligation/obligation_types.nim`, `ObligationSubjectBinding`, `isGitRef`, `isSha256Hex` |
| Bound obligation id preimage and empty-string refusal | `src/verification/obligation/obligation_types.nim`, `computeBoundObligationId` |
| Binding modes (single symbol, composite, single-origin carrier, constructed model) | `docs/spec/obligation_semantics.md` Sec. 2.1a and Sec. 2.1a-4 |
| Replay evidence subject triple | `src/core/trusted/evidence_calculus.nim`, `ReplayEvidence` |
| Replay triple measurement (`rev-parse HEAD`, `rev-parse HEAD^{tree}`) | `src/verification/counterexample_replay.nim`, record capture |
| Source Merkle root definition | `src/core/symbol_graph/global_symbol_graph_builder_part2.nim`, `computeSourceMerkleRoot` |
| Capsule manifest subject and separate digest wire | `docs/spec/evidence_capsule_contract.md` Sec. 3.2, Sec. 8.1, Sec. 8.2 |
| Rust lane identity, required paths, feature ordering and path-form rules | `docs/spec/productization_contract.md` Sec. 6c |
| Admission subject scheme and wire | `src/verification/verification_subject.nim`, `SubjectScheme`, `computeSubjectId` |
| `claim-v1` marker and marker-less rejection | `docs/spec/cert_lifecycle_contracts.md` Sec. 11, `src/verification/certificate_identity.nim` |
| Adoption is a human act; hash and agent are not authority | `docs/spec/adopted_model_observation_contract.md` Sec. 2 criterion 3; `docs/spec/jrpc_errcode_class_binding_contract.md` Sec. 2.1 |
| Hash-bound adoption check and retained superseded hash | `docs/spec/nim_stew_base36_sidecar_contract.md` Sec. 2, Sec. 8; `config/spec/nim_stew_base36_sidecar.json` |
| Existing pinned values that must not rotate | `config/spec/nim_libp2p_varint_roundtrip.json` (`subject`), `config/spec/nim_stew_base36_sidecar.json` and `config/spec/json_rpc_errcode_class.json` (`adoption`) |
| Pins lacking `commit` and `blobSha256` | `config/spec/base36_sizing_relational_spec.json`, `config/spec/nim_stew_base32_rem_spec.json` (`subject`) |
| Within-run IR memo key | `src/verification/batch_uap/ir_pipeline_runner.nim`, `runIrPipelineWithCas` |
| Single canonicalizer used for digest preimages | `src/core/utils/canonical_projection.nim`, `sortedCanonicalJson` |
| Verifier build identity as the engine component | `docs/spec/verifier_build_identity.md` Sec. 1 to Sec. 3 |
| Completeness record digests keyed by `irDigest` | `docs/spec/strict_completeness_binding.md` |
| Compile-cache key closure excludes ordinary docs | `.github/actions/setup-axiom-toolchain/action.yml`, keygen closure list |
