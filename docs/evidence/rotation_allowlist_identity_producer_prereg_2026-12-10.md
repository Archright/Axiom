# Rotation allowlist preregistration -- Phase 1a identity producers (ADR-0025 Amendment A19)

- Author: agent (the landing approval record is in section 6)
- Decision: ADR-0025 Amendment A19 (finite amendment of A2 (i))
- Code: `src/cli/merge_cli.nim` `RotationAllowlistExtra` +5 paths
- Status: preregistration before landing; the merge-group measurement below is complete

## 1. Measured block and exact delta

PR #1180 (`workstream/697-phase1a-identity-producers`, head `8e64e277`, base
`524e2c60`) was admitted at the PR venue but its merge-group trial was denied by
`verdict / admission-check`.

- The merge-group workflow run identifier is `48586241470`.
- candidate/merge-group head: `51fb83991a4d80b738e57dd89b9b42111a2e6bf2`
- `reasonCode`: `ROT_ALLOWLIST`
- `qualification`: `NONE`
- `rotationCheck`: `closureChange=true`, `allowlistOk=false`,
  `subjectDeltaZero=false`, `oldAnchorOk=true`, `newAnchorOk=true`,
  `delegatedToPlatform=true`

Measured `rotationCheck.changed` (8 paths):

```json
["config/trusted_checker_closure.json",
 "docs/evidence/697_phase1a_identity_producer_probe_2026-12-10.md",
 "docs/spec/workunit_fingerprint_cas_contract.md",
 "src/generated/type_registry_metadata.json",
 "src/verification/accounting/execution_context.nim",
 "src/verification/canonical_cache.nim",
 "src/verification/obligation/identity.nim",
 "tests/unit/work_unit_identity_test.nim"]
```

| changed path | current basis | result |
|---|---|---|
| `config/trusted_checker_closure.json` | The rotation pin is anchored at key B, so this path is already allowed | IN |
| `docs/evidence/697_phase1a_identity_producer_probe_2026-12-10.md` | none | **OUT** |
| `docs/spec/workunit_fingerprint_cas_contract.md` | none | **OUT** |
| `src/generated/type_registry_metadata.json` | A6 registration | IN |
| `src/verification/accounting/execution_context.nim` | closure member | IN |
| `src/verification/canonical_cache.nim` | none | **OUT** |
| `src/verification/obligation/identity.nim` | closure member | IN |
| `tests/unit/work_unit_identity_test.nim` | none | **OUT** |

The block is exactly the four non-member companions. The two identity modules
are already trusted-closure members, the closure pin is B-anchored, and the
generated type registry is registered by A6.

## 2. What the four blocked paths are

- `docs/spec/workunit_fingerprint_cas_contract.md` is the binding contract
  revision for the producer/consumer split: it records the four CAS inputs,
  the canonical formula, and the distinction between the contract digest and
  the per-work-unit execution-config digest.
- `tests/unit/work_unit_identity_test.nim` is the unit contract for the four
  input sensitivities, canonical-hex rejection, compile-time contract/config
  separation, tree-derived closure sensitivity, unrelated-file non-change, and
  missing-entry failure. It is not production source.
- `docs/evidence/697_phase1a_identity_producer_probe_2026-12-10.md` is the
  probe and fold decision. It measured that folding the producers into the two
  existing closure members avoids a membership rotation; the closure pin
  change is value-only.
- `src/verification/canonical_cache.nim` is a compatibility shim. It re-exports
  `identity.WorkUnitFingerprint` and delegates
  `computeWorkUnitFingerprint` to the canonical formula in
  `execution_context.nim`. It carries no independent formula, is not added to
  `config/trusted_checker_closure.json`, and does not become a new trusted
  surface. The only `src/` expansion is this enumerated shim.

The producer logic is in `src/verification/obligation/identity.nim` and
`src/verification/accounting/execution_context.nim`, both existing closure
members. No new module is added to the trusted closure.

## 3. Amendment path and scope

- A2 (iii): a new companion path is added only by explicit amendment. This
  document and ADR-0025 Amendment A19 are that amendment.
- A4: enumeration only, no globs. There is no prefix expansion of
  `docs/evidence/`, `docs/spec/`, `src/verification/`, or `tests/unit/`.
- A2 (ii): the registration is consulted only on the ROTATION path; NORMAL-path
  classification is unchanged.
- A2 (i): non-member production `src/` outside the enumerated shim remains
  outside the allowlist.

## 4. Negative proof

The A19 suite in `tests/cli/test_merge_cli.nim` proves the bound:

| observation | expected |
|---|---|
| the measured 8-path delta | `ROTATION`, `allowlistOk=true`, no reason code |
| the A19 amendment delta (prereg + ADR + `merge_cli.nim` + test companion) | `ROTATION`, `allowlistOk=true` |
| an unregistered sibling under each registered directory | `ROT_ALLOWLIST`, `allowlistOk=false` |
| a NORMAL delta containing `canonical_cache.nim` | `NORMAL`, registration inert |
| the measured delta with a stale pin@H | `ROTATION`, `ROT_NEW_PIN` |

The sibling checks include `docs/evidence/697_phase1a_other.md`,
`docs/spec/workunit_fingerprint_cas_contract_extra.md`,
`src/verification/canonical_cache_extra.nim`, and
`tests/unit/work_unit_identity_test_extra.nim`. Exact string match, not a
prefix, is the registration rule.

## 5. Residual fact

A19 restores only the landability of #1180. It does not wire reuse paths or
emit `ReuseRecord` (PR-B), does not add `ax report --json` subject binding
(PR-C), and does not change VKD counting or claim a cache hit. The
`canonical_cache.nim` shim remains non-member production code; it is
allowlisted for this rotation only because it delegates to the canonical
formula and carries no independent identity logic.

## 6. Landing record (slot)

- PR: `#1180`
- Approver: wintrover; Approval date: 2026-12-11; Basis: the owner's explicit point-in-time approval for this Slice 0 landing of PR #1180 in the 2026-12-11 session (no blanket or standing approval), plus the measured merge_group verdict (run `48586241470`).
- Expected command: `gh pr merge 1180 --merge` after the new head is green
- Expected path: `TRUST_SURFACE_MODIFIED` -> dry-run exit 0 -> normal queue
