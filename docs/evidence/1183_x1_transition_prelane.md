# X1 TWS producer transition pre-lane failure (issue #1183)

Status: intermediate observation. Final acceptance evidence is the separate E PR.

- PR: <https://github.com/Archright/Axiom/pull/1193>
- Head: `7b27eb99fa39d20ccd6072d5580f2be402551ebd`
- Base: `993a3372bfc0213ef9d8e7be30d02592fc2c6e82`
- Producer path: `tools/ci/trusted_writer_set_gate.nim`
- New blob: `937ce1f4103322de7bb45d556bbdbbe081b295bf`
- TWS check: id `149791368532`, success, run `48728365150`.
- Pre-lane App rev: `2026-12-11.1-tws-pin-1185`, version `a7b07915-2648-49d3-8799-dde2c8ac3f77`, current gate pin `b1aafb50a3b9e02725cf61076938b26b6f673f67`.
- Pre-lane `admission-check`: id `149791374889`, failure, run `48728365431`; reason `tws_pin_mismatch:tools/ci/trusted_writer_set_gate.nim`. No auto-admit.
- Lane deployment: version `8f1bccf1-7ad9-4d1c-8f51-b0789ef637f0`, rev `2026-12-11.2-tws-transition-1183`, source SHA-256 `5ebb64943d55861c15122473cb2c9a878c3ce5c2c37a96ccfe213d0537e14923`.
- Window: open `2026-12-11T06:31:56Z`, notAfter `2026-12-12T06:31:56Z` (epoch `1797057116`).
- Lane current pins: workflow `cf66728cf4d9d7f48069695921b58f52d4eeb2db`; action `49bd76e8ba620eaf825fb676b63acb0b01f393d1`; script `7ec8e9daf5eeb2f645cc0ce8c4493b8a7f9ddd48`; gate `937ce1f4103322de7bb45d556bbdbbe081b295bf`.
- Lane previous pins: main at `993a3372bfc0213ef9d8e7be30d02592fc2c6e82`; gate `b1aafb50a3b9e02725cf61076938b26b6f673f67`; other paths equal current.
- This commit is the fresh post-deploy re-evaluation; it does not change any TWS producer blob.
