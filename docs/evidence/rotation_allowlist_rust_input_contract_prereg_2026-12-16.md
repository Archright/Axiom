# Rotation allowlist prereg — rust-subject diagnostics (#1292 / #1294, A27)

This preregistration record is dated 2026-12-16. Its authority is ADR-0025
Amendment A27. It covers the rust-subject diagnostics workstream for pull
request 1298, and its status is pre-registered.

## Rotation subject

PR #1298 edits two trusted-checker-closure members, so the candidate delta is
classified `ROTATION`. The first member, `src/verification/rust_input_contract.nim`,
names the Cargo workspace failure cause in the rust-lane input-contract
diagnostics (#1292): a member directory passed as `--project`, a workspace lock
copied into a member, and a `[workspace]` root passed as `--project` each keep
their fail-closed refusal, but the message now names the workspace cause instead
of a generic refusal, and no acceptance surface is widened. The second member,
`src/core/trusted/axiom_pragmas_procs.nim`, binds `const`/`static` items in the
scope-lock `signatureHash` lookup (`findRustSignatureLine`), so a `rust_targets`
entry naming a constant is no longer reported as an absent function (#1294); the
public symbol set is unchanged (the hermetic type-registry guard).

## Rotation companions

The rotation subject, its generated projections, and the already-registered
companions are admitted:

- `src/verification/rust_input_contract.nim`, `src/core/trusted/axiom_pragmas_procs.nim` — closure members (subject)
- `src/cli/rust_lane_cli.nim` — closure member (`--target` NotFound workspace hint)
- `config/trusted_checker_closure.json` — rotation pin, re-anchored for the changed closure members
- `src/generated/type_registry_metadata.json` — A6 generated registry projection
- `data/nimtry_baseline.json` — already-registered debt baseline (the three SOLID warnings re-fingerprint)
- `docs/spec/rust_certified_subset.md` — already-registered companion; records the v1 workspace limit and the const/static declaration-kind rule
- `tools/release/bundle_tool.nim`, `tests/unit/test_bundle_tool_scope_lock.nim`, `tests/unit/test_scope_lock_signature_binding.nim` — already-registered #1293 companions

The remaining A27 companions are enumerated, not globbed, and the first is the
input contract's regression suite whose five new cases (workspace-member
directory, copied workspace lock, `[workspace]`-root form, non-workspace parent,
ghost path) are the in-tree proof that the new diagnostics fire on the real
shapes and stay silent on non-workspace parents; the second is this
preregistration record itself.

- `tests/unit/test_rust_input_contract.nim`
- `docs/evidence/rotation_allowlist_rust_input_contract_prereg_2026-12-16.md`

No non-member production `src/` path is admitted, and neither the rust-lane
acceptance substrings nor any verdict vocabulary changes.

## Verification obligations

1. `tests/unit/test_rust_input_contract.nim` passes (49/49).
2. `tests/unit/test_scope_lock_signature_binding.nim` passes (33/33) and
   `tests/unit/test_bundle_tool_scope_lock.nim` passes (8/8).
3. `bin/derive_checker_closure --ref HEAD` still lists the closure members, and
   `bin/reanchor_pin --ref HEAD` reports no drift after the re-anchor.
4. `nim check` on `src/cli/rust_lane_cli.nim` exits 0; the type-registry
   regeneration matches the tree.
5. The merge_group `ROT_ALLOWLIST` verdict for PR #1298 confirms exactly the
   one registered companion path; an unexpected outside path is a new
   measurement, not an implicit approval, and requires an explicit correction
   before landing.
