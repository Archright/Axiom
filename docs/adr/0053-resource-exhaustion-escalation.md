# ADR-0053: Resource-Exhaustion Escalation for Formal Verification

- **Status**: Accepted (2026-12-07) — architect-approved; normal lane.
- **Decision owner**: human architect.
- **Related contract**: `docs/spec/proof_resource_exhaustion_contract.md`
- **Procedure**: `docs/agents/architecture.md` §1.1 (Verification Workflow)
- **Supersedes**: none.
- **Constitutional amendment**: none. `AGENTS.md` is not modified.

---

## 1. Context

The serde_json `arbitrary_precision` untagged-enum formal-witness lane
(`docs/spec/formal_witness_lane_contract.md`) reached `INFEASIBLE` at the first
Kani bound when CBMC exhausted a 23 GB virtual-memory cap inside the internal
`Content` drop glue of `serde_json::from_str` (`docs/evidence/
serde_json_ap_enum_formal_witness_2026-12-07.md` §6).

A follow-up proposal asked for a closed loop that automatically decomposes an
obligation on OOM, reuses incremental results, recurses until an atomic unit,
and then stops as `INFEASIBLE`.

The review found:

- The executed B1 harness is already deserialization-only. The OOM is internal
  to `from_str`; it is not the harness-owned `Result` drop. Harness-level
  `mem::forget`/`ManuallyDrop` is property-preserving for `back.is_err()` but
  does not remove the OOM.
- Kani function contracts are experimental and require source annotations.
  External-crate contracts are not checked by default. The pinned subject
  cannot be annotated.
- CBMC contract replacement is C-level and assumes the contract is a sound
  abstraction.
- Incremental reuse reduces repeated work, not the peak memory of a single
  query. Kani 0.68.0 has no cross-session proof cache. The repository CAS is
  human-promotion-gated and is not evidence.
- A generic automatic decomposer has no well-founded measure, no finite split
  schema, and no machine-checked composition. It can silently drop the original
  property, which is the theater trap.
- A new loop runner is a new execution boundary and, if integrated, a TCB
  expansion (`docs/spec/change_governance_contract.md:67`;
  `docs/agents/authority_invariant_protocol.md:11,64,109`).

## 2. Decision

This ADR adopts a conditional, schema-driven escalation policy for proof resource exhaustion:

- deterministic trigger only (gas or fixed recorded rlimit);
- the original obligation remains `INFEASIBLE`;
- a finite, preregistered split schema per obligation family;
- a well-founded measure and bounded depth, nodes, and gas;
- machine-checked composition/refinement with exact closure coverage;
- sound incremental reuse via the existing fingerprint/CAS contract, with human
  promotion and `soundnessCertified`;
- anti-theater negative controls;
- human authority for new schemas and claim boundaries.

The normative rules are in `docs/spec/proof_resource_exhaustion_contract.md`.
The procedure is in `docs/agents/architecture.md` §1.1. No universal automatic
decomposer is adopted.

## 3. Alternatives Considered

- **Blanket "always decompose on OOM"**: rejected. OOM is no verdict, host
  memory and wall-clock are nondeterministic, and decomposition is not
  universally sound.
- **Incremental proof cache as the OOM solution**: rejected. Reuse does not
  reduce single-query peak memory; Kani has no cross-session proof cache; the
  repository CAS is human-gated and is not evidence.
- **New automatic loop runner now**: rejected for this workstream. It is a new
  execution boundary and a TCB expansion. It requires a separate schema and
  contract, and it is deferred to a separate EXPANSION after a manual vertical
  slice.
- **No policy**: rejected. It leaves OOM handling ad hoc and invites status
  conversion.

## 4. Consequences

- OOM handling is deterministic and auditable.
- A decomposed result is never described as a single end-to-end proof.
- The serde_json AP enum lane remains `INFEASIBLE`; a future attempt is a new
  preregistered experiment.
- No public surface, claim, verdict, or report projection changes.
- The manual drop-elision experiment is a diagnostic, not an OOM breakthrough.
  If it still exhausts, the harness-reduction axis is exhausted and the lane is
  closed at `INFEASIBLE`.
- A larger envelope is a separate preregistered experiment with a fixed
  envelope and a host that meets it. There is no host-memory-triggered retry.

## 5. Verification

- `make local-verify-static`
- `make verify-contract`
- `make check-docs-text`
- `make doc-path-validator`
- `bin/axiom-gate commit`

This decision does not introduce any new gate, status, exit code, certificate, or public field.