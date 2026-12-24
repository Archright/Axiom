# ADR-0121: Lane definition and subject binding separation with explicit re-adoption

## Status

**Accepted - 2026-12-24.** Splits a reusable, language-neutral lane
definition (`axiom.lane-definition.v1`) from the subject-bound record
(`axiom.lane-binding.v1`) and derives a deterministic instance identity
(`axiom.lane-instance.v1`) with explicit re-adoption, composed-lane per-claim
identity, and closed fail-closed reasons (#1175). It adds no verdict, gate,
CLI surface, or authority.

## Context

The external-subject registry is a closed set of subject-pinned spec
documents: each `config/spec/*.json` names a law together with one repository,
commit, module, symbol span, and blob pin. Re-adopting the same law for a
similar subject or another commit therefore duplicated the law and required a
new spec version and adoption record (for example the BytesView v1.1.0
re-adoption). The declared `SubjectBinding` and `AdoptionRecord` contract
(`docs/spec/subject_binding_contract.md`) already defines the hash-bound
records, but no consumer separated the reusable lane definition from the
binding, and no consumer enforced re-adoption as a machine-checked condition.
The capability disclosure (`ax capability`, ADR-0107) already separates lane
family, adapter/equipped status, and subject-bound instances.

## Decision

1. Add a pure module `src/cli/lane_definition.nim` with three record schemas:
   - `axiom.lane-definition.v1`: language-neutral lane definition carrying
     lane identity/family, law inputs (`ruleId`, `ruleVersion`, `specOrigin`,
     `canonicalSpecIR`), shared `targets` and `assumptions`, one or more
     `obligations` (`obligationId`, `kind`, `pre`, `post`), the closed
     `solverStrategy` and `replayContract`, `semanticCaveats`, and `nonClaims`.
     The definition carries no language, adapter, subject, commit, or blob
     field; a definition with two or more obligations is a composed lane.
   - `axiom.lane-binding.v1`: binding record carrying `laneId`,
     `laneDefinitionDigest`, the closed language `adapter` (`nim` ->
     `nim-pnode-canon-v1`; `rust` -> the planned `rust-charon-llbc-v1`
     contract of ADR-0119 section 7), a declared `axiom.subject-binding.v1`,
     and a mandatory explicit `axiom.adoption-record.v1`.
   - `axiom.lane-instance.v1`: deterministic instantiation output with
     `laneDefinitionDigest`, law `specIdentity` (the existing
     `SpecificationArtifact` identity, so the committed ticket-wait lane
     definition yields the same SpecID as the committed subject-pinned spec),
     `subjectBindingDigest` (the existing `declaredSubjectBindingDigest`),
     `adoptionRecordDigest` (contract section 3.2 domain), `instanceDigest`,
     adapter, subject commit and module blob pins, shared targets and
     assumptions, and per-obligation `claims`.
2. Per-claim identity is `claimId = sha256Hex("axiom.lane-claim.v1|" +
   instanceDigest + "|" + obligationId)`, where
   `instanceDigest = sha256Hex("axiom.lane-instance.v1|" +
   laneDefinitionDigest + "|" + specIdentity + "|" + subjectBindingDigest +
   "|" + adoptionRecordDigest)`.
3. Re-adoption is enforced by the binding validator: `adoptedSpecHash` must
   equal the recomputed lane law SpecID and `subjectBindingDigest` must equal
   the recomputed declared binding digest. A changed commit, blob pin, module,
   language, or adapter changes the binding digest, so the previous adoption
   record is rejected (`lane-binding-adoption-subject-mismatch`); there is no
   implicit adoption and no fallback to another subject.
4. Unsupported definitions and bindings fail closed as status `UNSUPPORTED`
   with an empty `claims` array and one closed reason token
   (see `docs/spec/byo_agent_proposition_contract.md` section 15.4).
5. Commit one lane definition (`config/lane/ticket_wait_truncation.lane.json`)
   and two bindings for two commits of the same pinned nim-libp2p module
   (`config/lane/bindings/ticket_wait_583f2c2e.binding.json` and
   `ticket_wait_9c69e6c1.binding.json`), each carrying its own explicit
   adoption record. A unit suite also binds the same definition to a Rust
   fixture binding with only the adapter and binding changed.
6. Existing subject-pinned `config/spec/*.json` documents are untouched and
   remain valid; the committed ticket-wait spec identity is unchanged and is
   equal to the lane law SpecID.

## Consequences

- One lane definition is instantiated on two commits with only the binding
  file changed and an explicit re-adoption record per binding; the bindings
  share the definition digest, law SpecID, targets, assumptions, and
  obligation template while carrying distinct binding-bound instance and
  claim identities.
- A composed lane retains per-claim identity while sharing targets and
  assumptions; the same definition can bind a Nim subject and a Rust subject
  with only the adapter and binding changed (the Rust adapter itself remains
  #1176 work; dispatch equipped truth stays with `ax capability`).
- Unsupported lane/binding combinations fail closed with specific reasons and
  never fall back to another subject or implicit adoption.
- Clean reruns produce identical instance JSON and digest; module blob pins
  and subject commit enter the binding digest, so changing either forces a new
  instance identity and re-adoption.
- Existing registry, TOML, and BytesView paths are unchanged.
