# ADR-0107: Capability disclosure separates lane family, adapter status, and subject instance

## Status

**Accepted - 2026-12-23.** Implements acceptance criterion 2 of issue #1175
(additive fields on `ax capability --json`). It adds no subject, no
`AXIOM_STATE_DIR`, no authority, and no capability decision, and it changes no
existing `status`, `laneClass`, or `specRelPath` field meaning.

## Context

`ax capability` (byo_agent_proposition_contract.md section 11, A13) projected
each committed `config/spec` registry entry as
`{"specId", "status", "laneClass", "specRelPath"}`. That output mixed three
different concepts: the reusable lane family (`capability`), the
adapter/equipped dispatch truth (`laneDispatchEquipped`), and the
subject-bound binding identity (the document's declared `subject` block).
Consumers had to infer the separation from `status` and `laneClass` aliases
and could not read the declared subject binding at all.

## Decision

1. Keep `status`, `laneClass`, `specId`, and `specRelPath` with their existing
   meaning. Add per-entry fields:
   - `laneFamily`: the reusable lane family discriminator derived from
     `entry.capability` (same closed spelling as `laneClass`).
   - `adapterEquipped`: boolean dispatch truth from
     `laneDispatchEquipped(entry)`; legacy `status` mirrors it.
   - `subjectInstance`: an object with the registry identity keys
     `specRelPath`, `specId`, `ruleId`, `precedence`, and `presence`, plus the
     declared `subject` fields already present in `entry.raw`:
     `repository`, `commit`, `module`, `symbols`, `sourceLines`, and
     `blobSha256`.
2. Project `subjectInstance` read-only from the registry entry. An absent
   `subject` block or a wrongly typed declared field projects as JSON null.
   No value is invented or coerced.
3. Add a top-level `laneFamilies` object grouping `specRelPath` values by
   `laneFamily`. It is derived from the entries; per-entry fields and registry
   order remain authoritative.
4. Add the pure projection entry point `capabilityDisclosureJson` in
   `src/cli/capability_cli.nim`; `runCapabilityCli` keeps its argument check
   (`INVALID_INPUT`) and catalog failure handling (`INTERNAL_ERROR`) unchanged.
5. Extend `tests/unit/test_lane_dispatch_equipped.nim` to assert the three
   separated keys, agreement between `adapterEquipped`, `laneDispatchEquipped`,
   and legacy `status`, agreement between `laneFamily`, `capability`, and
   `laneClass`, read-only projection of declared subject fields (including
   null handling for absent subjects), and deterministic ordering across calls.

## Consequences

- Machine consumers can distinguish the reusable lane family from the
  adapter/equipped status and from the subject-bound instance identity without
  conflating them.
- Existing consumers reading `status`, `laneClass`, or `specRelPath` see no
  change; the output remains a deterministic pure projection in registry order.
- No subject is required, no state directory is read, and no capability is
  decided.

## Amendment (2027-01-01, #1745)

ADR-0126 adds the additive per-entry fields `subjectReachable` and
`subjectReachableReason`. They separate the adapter/equipped truth from
whether the declared subject symbols are reachable by the verification
frontier (derived from the document's optional `subject.symbolKinds` map
through the closed pre-sieve vocabulary). The `status`, `laneClass`,
`adapterEquipped`, and `specRelPath` meanings above are unchanged.
