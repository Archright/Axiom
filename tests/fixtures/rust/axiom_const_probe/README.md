# axiom_const_probe - in-repo Rust subject fixture (issue #1736, v2.18)

The Rust subject fixture for the user/associated scalar const operand row
(issue #1736). This tree is a MEASURED Charon 0.1.281 extraction of the crate
source committed here; nothing is invented.

## Contents

| file | role |
|---|---|
| `src/lib.rs` | the subject source (module literal consts, associated consts, alias/widening-cast const chain, positive and negative functions) |
| `Cargo.toml` / `Cargo.lock` | the crate identity (name `axiom_const_probe`, edition 2021, no dependencies) |
| `axiom_const_probe.llbc` | the committed Charon extraction (JSON) |

## Subjects

- Module literal consts: `SCALE_SHIFT: u32 = 16`, `SIGN_SHIFT: u32 = 31`,
  `BOOL_TRUE: bool = true`, `U8_K: u8 = 7`, `U64_K: u64 = 5`,
  `USIZE_K: usize = 4`, `MAX_SCALE: u8 = 28`.
- Inherent-associated const `S::MAX_SCALE: u32 = 28`; alias
  `ALIAS_U32: u32 = SCALE_SHIFT`; widening-cast chain
  `MAX_SCALE_U32: u32 = MAX_SCALE as _` and `D::MAX_SCALE: u32 = MAX_SCALE_U32`.
- Positive functions: `use_const`, `use_const_add`, `use_const_ge`,
  `use_bool`, `use_u8`, `use_u64`, `use_usize`, `use_assoc`, `use_assoc_ge`,
  `use_assoc_path`, `use_alias`, `use_chain`, `use_direct_max`,
  `use_direct_max_u32`.
- Negative-control subjects: `COMPUTED: u32 = 1 + 2` (computed initializer
  outside the closed grammar), `STATIC_K: static u32 = 9` (static, not const),
  `flags` (unadmitted body forms after const operands).

## Provenance

- **Measured**: 2026-12-31 on the pinned charon (`0.1.281`, commit
  `798016509139eb51f0d764645f76d068d34ba5f6`).
- Regenerate from a scratch copy of `Cargo.toml` and `src/`:
  `charon cargo` (writes `./axiom_const_probe.llbc`).

## Fingerprints

- `src/lib.rs` sha256:
  7a7e7926585c0be6dae5404faa8fb52e56e55c80af6eddb28517231303f651be
- `axiom_const_probe.llbc` sha256:
  616dfa7fc79a5fe0cdb91e1f3bb96fa31170d3376e17a02eec2142e6ccd0e829
