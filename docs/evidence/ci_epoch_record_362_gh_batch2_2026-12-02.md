# CI Epoch Record — #362 `.github` batch 2 (2026-12-02)

- **Issue:** #362 (`[english-only]` FROZEN surface prose)
- **Branch:** `wip/362-gh-batch2` (base `main` = `10ca197d81a7eaee106c37c40283e6fd67f75fe4`, merge of #650)
- **Change class:** prose/comment/echo translation only; no behavior change.

## Files

| File | Hangul lines translated |
|---|---|
| `.github/workflows/generation-acceptance.yml` | 202 |
| `.github/workflows/certificate-mint.yml` | 282 |
| `src/gate/slice_catalog.nim` | 2 (`stepNamePattern` P3/P7) |
| **Total** | **486 lines** |

## Co-change requirement (stepNamePattern coupling)

`verificationSteps[].stepNamePattern` is substring-matched against the engine `- name:` lines.
Two patterns embedded Hangul and were translated **together with their engine step names**:

- `slice_catalog.nim:164` `(P7) D6 + FF-CAS 3분기 reconciliation` → `(P7) D6 + FF-CAS quarterly reconciliation`
  paired with `certificate-mint.yml:2262` step name.
- `slice_catalog.nim:352` `(P3) Bin/ax 준비` → `(P3) Bin/ax supply`
  paired with `certificate-mint.yml:1763` step name.

All other Korean engine step names keep the ASCII prefix the catalog already matches
(`(P2)`, `(P4)`, `(P6)`), so no additional pattern change is required.

## Debt-pin safety

`certificate-mint.yml` carries plain-lineRange contentHash pins:
DEBT#556 `739-762` and DEBT#554 `2263-2274`. Those ranges contain **no Hangul** and were
left **byte-identical** to base (verified: `pinnedMismatch=[]`, line count `2790 == 2790`).
`generation-acceptance.yml` DEBT#516 range is non-plain (skipped by the gate).

## Verification

- `rg -nP '[^\x00-\x7F\p{Latin}\p{Greek}\p{Common}\p{Inherited}]'` on the three files → **empty**.
- `src/gate` → 0 matches; `.github` still has the 441 debt-pinned lines only
  (`DEBT#575` `axiom-operational-slice.yml` 7, `DEBT#576` `runner-pool-acceptance.yml` 434).
- `make check-epoch-transaction` (base `10ca197d`, HEAD = batch-2 commit):
  `PASS catalog↔manifest↔engine 3-way equality`, `PASS pin consistency`, `EXIT 0`.
  G1 is semantically unchanged (no `implemented` flag change); G2b counts unchanged.

## Trust surface

`generation-acceptance.yml`, `certificate-mint.yml` are trust-surface paths →
merge-group blob comparison denies `admission-check`; land via the audited
MUST-T2 break-glass lane (architect pre-approved). `repository_surface` (FROZEN,
advisory) FAIL is expected. Required contexts remain 7/1.
