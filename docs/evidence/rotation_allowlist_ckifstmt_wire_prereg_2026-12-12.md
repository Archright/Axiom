# Rotation allowlist preregistration for Amendment A23 (#696 ckIfStmt wire support)

- Date: 2026-12-12
- Base: `b5437739c568afd66dbe6f795f97e41f69d7b9b3`
- Workstream: `workstream/696-ckifstmt-wire`
- Decision: ADR-0025 Amendment A23
- Authority: approved workstream sequence (#1209 → #682 → #696 → #697) in the 2026-12-12 session.

## Rotation subject

The certified-subset AST wire codec already supported only the early-return form of
`ckIfStmt`. Extend it to the tail-position value form — the function body's last
statement, a required `ckElse`, and one expression per branch — which
`convertBodyFromCanon` already hands to `convertIfExprCanon` loss-free. The wire
encoding is nested `awIfStmt(cond, then, next/else)`, mirroring
`convertIfExprCanon`'s right-associative build.

The independent Lean reference extractor (`proofs/IR/ReferenceExtractor.lean`)
must be updated in the same generation (INV-4), and the real differential must
prove byte-equal IR on the `safeSpeedupRatioCore` shape.

## Candidate delta (enumerated)

Closure members (changed; already allowed by membership):

- `src/verification/ast_wire.nim` — shape validation + nested `awIfStmt` encoding.
- `src/cli/merge_cli.nim` — this A23 allowlist amendment.

Already-allowed companions:

- `config/trusted_checker_closure.json` (rotation pin)
- `src/generated/type_registry_metadata.json` (A6)

A23 companions (the only outside paths):

- `.github/workflows/axiom-operational-slice.yml`
- `data/proof_ratchet_baseline.json`
- `proofs/IR/ReferenceExtractor.lean`
- `tests/verification/test_extraction_agreement.nim`
- `docs/spec/certification_continuity_contract.md`
- `docs/evidence/rotation_allowlist_ckifstmt_wire_prereg_2026-12-12.md`

## Expected admission measurement

The merge-group `ROT_ALLOWLIST` verdict must report exactly these six outside
paths and `allowlistOk=true`. An unexpected outside path is a new measurement
requiring explicit correction before landing.

## Verification evidence

- `lake build ircheck` succeeds after the reference-extractor change.
- `tests/verification/test_extraction_agreement.nim` runs 41 checks / 0 skipped:
  - the tail-position value-form fixture serializes (`ckIfStmt` → nested
    `awIfStmt`), while the existing expression-form (`ckIfExpr`) fixture stays
    `EA_UNSUPPORTED`;
  - the real Lean differential agrees byte-for-byte on the tail value if;
  - all prior supported/unsupported/mutation/truncation/tamper vectors remain
    green.
- The real source module was also driven through `runExtractionAgreement`:
  `src/core/orchestrator/orchestrator_vault.nim::safeSpeedupRatioCore`
  → `eaAgree` with Nim/Lean digest
  `7b58b9bcf88de23aa6ed759e3fdad6699323ac3d9d3ac654fca22ec032e11bea`.
- `AXIOM_ALLOW_TYPE_REGISTRY_WRITE=1 bin/hermetic_build` regenerates the A6
  registry for the new helper symbols; the checked-in registry is committed.
- The fresh full-scope negative-control state measured after the change:
  `proveExit=1`, `reportExit=1`, `verdict=FAIL`, `gateVerdict=FAIL`,
  `verified=3`, `failed=1`; `fresh_prove_verdict` stays `UNKNOWN` (exit 3,
  neutral) with counts `required=4`, `proved=3`, `unknown=10` and closure
  `completedCount=3` / 18. `proof_ratchet --emit-baseline` re-emitted
  `data/proof_ratchet_baseline.json`; the pinned fields in
  `.github/workflows/axiom-operational-slice.yml` are updated in the same
  generation (UPDATE-CONDITION #696 / DEBT#547).
- The closure pin is re-anchored from the same generation with
  `bin/reanchor_pin --ref HEAD --write`, and `bin/reanchor_pin --ref HEAD`
  afterwards must report `OK no-drift`.