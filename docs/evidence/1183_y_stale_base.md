# Y stale-base observation (issue #1183)

Status: intermediate observation. Final acceptance evidence is the separate E PR.

- Branch base: `04096492fa3a5db17706657dcf4ad71cf80949b8` (pre-lane main).
- Purpose: docs-only stale PR; no TWS producer path is modified.
- Subject TWS pins: workflow `e5099f829b6bff7a7a2c4b83aad5c4589c077c15`; action `49bd76e8ba620eaf825fb676b63acb0b01f393d1`; script `dbe92fa27c9757ee4c83c915cae31717d046735e`; gate `b1aafb50a3b9e02725cf61076938b26b6f673f67`.
- Lane current pins: workflow `cf66728cf4d9d7f48069695921b58f52d4eeb2db`; action `49bd76e8ba620eaf825fb676b63acb0b01f393d1`; script `7ec8e9daf5eeb2f645cc0ce8c4493b8a7f9ddd48`; gate `937ce1f4103322de7bb45d556bbdbbe081b295bf`.
- Expected PR-head behavior: because the subject producer blobs are unchanged relative to the compare merge base, the lane accepts them as `unchanged_base` while main remains current. This is not a changed-producer admission.
- Expected merge-group behavior: the queue rebuilds on current main, so G carries the lane-current producer.
- This file is the stale PR's only content. It is not final acceptance evidence.