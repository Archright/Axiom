# axiom_heap_probe - in-repo Rust heap-handle fixture (issue #986, v1.81)

The Rust subject fixture for the v1.81 certified-subset heap-handle slice
(issue #986): shared-reference handles `&str`, `&String`, `&Vec<u8>`,
`&BTreeMap<u8, u8>` and `&IndexMap<u8, u8>` with the inherent `len(&self)`
and `is_empty(&self)` methods, plus out-of-domain aliasing / mutation
negative controls. This tree is a byte-identical copy of the measured probe
crate plus its committed Charon extraction - nothing here is invented;
`src/lib.rs` carries the measured source exactly as extracted.

## Contents

| file | role |
|---|---|
| `src/lib.rs` | the subject source (16 fns: admitted `str_len`, `str_is_empty`, `str_len_eq`, `string_len`, `string_is_empty`, `vec_len`, `vec_is_empty`, `map_len`, `map_is_empty`, `idx_len`, `idx_is_empty`, `btree_len`; rejected negative controls `mut_vec_len`, `mut_string_push`, `mut_vec_push`, `str_tail`) |
| `Cargo.toml` / `Cargo.lock` | the crate identity (name `axiom_heap_probe`, edition 2021, dependency `indexmap = "2.14.2"` with its lockfile pins `equivalent` 1.0.3 and `hashbrown` 0.17.2) |
| `axiom_heap_probe.llbc` | the committed Charon extraction (JSON, 287204 B) |
| `axiom.specs.json` | the subject-owned spec declaration for the twelve admitted subjects |

## Provenance

- **Measured**: 2026-12-28 on the pinned charon `0.1.281` (commit
  `798016509139eb51f0d764645f76d068d34ba5f6`, the same pin as
  `PinnedCharonVersion` / `PinnedCharonPinCommit` in
  `src/verification/extraction_provenance.nim`). The probe crate was built
  offline (`cargo generate-lockfile --offline` then `charon cargo`) from the
  cached crates.io registry contents for `indexmap 2.14.2`, `equivalent
  1.0.3` and `hashbrown 0.17.2`.
- **No rename**: the measured crate is named `axiom_heap_probe` in both the
  Cargo package and the LLBC `translated.crate_name`, so the committed
  copy is byte-identical to the measured output (no crate-identity rename
  step applies).

## Fingerprints

- `src/lib.rs` sha256:
  a22272ef32a9e40a12c1409c8f60c2812e6bb91d1456cff0dce01a0c9321722f
- `axiom_heap_probe.llbc` sha256:
  1cbd64e1be497c7a1c0291f60041bde20b2e23a181016bdc9f43213f32e43ac0

## Exact regeneration command

From a TEMP COPY of this crate directory (never run charon inside
`tests/fixtures/` - the run creates `target/` and would dirty the fixture
tree):

```sh
cp -r tests/fixtures/rust/axiom_heap_probe /tmp/fixture-regen-heap && cd /tmp/fixture-regen-heap
cargo generate-lockfile --offline   # resolves indexmap 2.14.2 from the local registry cache
charon cargo        # pinned charon 0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)
```

That writes `./axiom_heap_probe.llbc` (the crate package name). The committed
copy is that file byte-for-byte; any divergence means the pin drifted and the
committed LLBC must be re-measured, not overwritten silently.

## Measured shapes

- The shared reference parameters measure as `rtyRef` tags `&str`,
  `&alloc::string::String`, `&alloc::vec::Vec<u8, alloc::alloc::Global>`,
  `&alloc::collections::btree::map::BTreeMap<u8, u8, alloc::alloc::Global>`
  and `&indexmap::map::IndexMap<u8, u8, std::hash::random::RandomState>`.
- `usize` return values measure as a layout-only intern (no type-space
  definition), resolved through the producer's layout-scalar fallback hint
  to the u64 scalar.
- Each admitted body measures as the compiler-inserted shared receiver
  reborrow assign (`Ref` of the `Deref` projection of the parent handle
  parameter) followed by the inherent `len` / `is_empty` `Call` that moves
  that temp.
- The four negative controls measure as `&mut` reference kinds (`TwoPhaseMut`
  / `Mut`), a `Ref` of a `&mut` handle type, or a slice `Aggregate` rvalue;
  all fail closed in the producer.

## `axiom.specs.json` - subject-owned spec declaration

`axiom.specs.json` carries the twelve admitted subjects: the `len` subjects
declare `result == len(<handle>)` and the `is_empty` subjects declare
`result == is_empty(<handle>)`, where `len(...)` (sort u64) and
`is_empty(...)` (bool Prop) are the v1.81 closed spec term calls over the
shared heap handle. `str_len_eq` declares `result == (len(s) == len(t))`.
The spec terms lower to the same uninterpreted heap symbols (`heapLen` /
`heapIsEmpty`) the body derivation uses.
