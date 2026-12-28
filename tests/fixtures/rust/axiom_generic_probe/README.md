# axiom_generic_probe - in-repo Rust subject fixture (issue #983, v1.95)

The Rust subject fixture for the trait-impl, generic-monomorphization and
interprocedural-call rows of the certified subset (issue #983). This tree is a
MEASURED Charon 0.1.281 extraction of a six-function probe crate - nothing here
is invented; `src/lib.rs` carries the measured source exactly as extracted.

## Contents

| file | role |
|---|---|
| `src/lib.rs` | the subject source (trait `Marker` with `Dog::tag`, `add_one`, `wrap_add_one`, generic `id<T>`, `use_id`) |
| `Cargo.toml` / `Cargo.lock` | the crate identity (name `axiom_generic_probe`, edition 2021, no dependencies) |
| `axiom_generic_probe.llbc` | the committed default Charon extraction (JSON) |
| `axiom_generic_probe_mono.llbc` | the committed Charon `--monomorphize` extraction (JSON) |
| `axiom.specs.json` | the subject-owned spec declaration (see below) |

## Admitted subjects

- Trait impl method `Dog::Marker::tag(&self) -> u8` (monomorphic Self-only
  trait impl, structured name
  `axiom_generic_probe::Dog::axiom_generic_probe::Marker::tag`) returns the
  constant 7. It is present only in the default extraction: `--monomorphize`
  drops the unused trait method.
- `add_one(x: u8) -> u8` returns `x + 1`.
- `wrap_add_one(x: u8) -> u8` calls `add_one(x)`: the measured straight-line
  interprocedural `Call` (callee `Regular{kind: Fun 0}`, all-empty call
  generics, one operand, `safety: Inherit`, `on_unwind: UnwindResume`). Its
  canonical body carries the `rrvCall` rvalue with callee key
  `axiom_generic_probe::add_one`, and the compositional template renders the
  callee contract theorem + the wrapper theorem discharged by it.
- Generic `id<T>(x: T) -> T`: the default extraction keeps it generic
  (rejected: generic parameter 'types' outside the closed v1 grammar); the
  `--monomorphize` extraction carries the instantiated decl with the name-path
  element `Instantiated` (structured name `axiom_generic_probe::id::<u8>`),
  whose canonical is extracted with an empty generics table.
- `use_id(x: u8) -> u8` calls the monomorphized `id` (callee `Fun 3` in the
  monomorphized extraction), admitted as `rrvCall` with callee key
  `axiom_generic_probe::id::<u8>`.

## Negative-control subjects

- The default extraction's generic `id<T>` fails closed with
  `generic parameter 'types' outside the closed v1 grammar (monomorphic only)`.
- The default extraction's `use_id` fails closed on the `Call` with a non-empty
  instantiation generic and the non-monomorphized callee.

## Provenance

- **Measured**: 2026-12-29 on the pinned charon (`0.1.281`, commit
  `798016509139eb51f0d764645f76d068d34ba5f6`).
- Regenerate from a scratch copy of `Cargo.toml`, `Cargo.lock` and `src/`:
  - `charon cargo --dest-file nonmono.llbc -- --target-dir target`
  - `charon cargo --monomorphize --dest-file mono.llbc -- --target-dir target_mono`
