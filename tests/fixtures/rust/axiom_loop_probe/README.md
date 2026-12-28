# axiom_loop_probe - in-repo Rust subject fixture (issue #985, v1.91)

The Rust subject fixture for the bounded loop and structural recursion control
flow rows of the certified subset (issue #985). This tree is a MEASURED Charon
0.1.281 extraction of an eight-function probe crate - nothing here is invented;
`src/lib.rs` carries the measured source exactly as extracted.

## Contents

| file | role |
|---|---|
| `src/lib.rs` | the subject source (8 fns: `scan_byte`, `count_zeros`, `remaining_depth`, `count_down`, `error_at_zero`, `unbounded_loop`, `loop_forever`, `always_recurses`) |
| `Cargo.toml` / `Cargo.lock` | the crate identity (name `axiom_loop_probe`, edition 2021, no dependencies) |
| `axiom_loop_probe.llbc` | the committed Charon extraction (JSON) |
| `axiom.specs.json` | the subject-owned spec declaration (see below) |

## Admitted subjects (5)

- `scan_byte(limit: u8, needle: u8) -> u8`: `while i < limit && i != needle { i = i + 1 }`
  returns the first `i` that equals `limit` or `needle`. Canonical root
  `rexLoop` (guard `i < limit && !(i == needle)`, state `[i]`, init `[0]`,
  next `[i + 1]`, result `i`). Sidecar loop contract:
  invariant `0 <= i && i <= limit`, fuel `limit - i`.
- `count_zeros(limit: u8, byte: u8) -> u8`: two-state loop (`i`, `acc`) with a
  nested conditional state update `if byte == 0 { acc = acc + 1 }`. Canonical
  root `rexLoop` (state `[i, acc]`, inits `[0, 0]`, nexts `[i + 1, if byte == 0
  then acc + 1 else acc]`, result `acc`). Sidecar loop contract: invariant
  `(byte == 0 && acc == i) || (byte != 0 && acc == 0)`, fuel `limit - i`.
- `remaining_depth(n: u32) -> u32`: the serde_json C2 recursion-limit shape
  (`if n == 0 { 128 } else { let r = remaining_depth(n - 1); if r == 0 { 0 }
  else { r - 1 } }`). Canonical root `rexRecCall` (one arg `n - 1`, measure
  parameter 0).
- `count_down(n: u32) -> u32`: `if n == 0 { 0 } else { count_down(n - 1) + 1 }`.
  Canonical root `rexRecCall` (arg `n - 1`, measure parameter 0).
- `error_at_zero(n: u32) -> u32`: `if n == 0 { 1 } else { error_at_zero(n - 1) }`.
  Canonical root is the collapsed `ite` tree carrying `rexRecCall` (arg `n - 1`,
  measure parameter 0).

## Negative-control subjects (3, fail closed with named reasons)

- `unbounded_loop(x: u8) -> u8`: `loop { i = i + 1 }` - a Loop with no boolean
  guard Switch. Producer rejects with
  `Loop without a boolean guard Switch (unbounded loop) outside the admitted bounded while shape`.
- `loop_forever(mut x: u8) -> u8`: a Loop that re-assigns its own parameter.
  Producer rejects with
  `re-assignment of parameter 'x' inside a Loop outside the admitted loop-carried local shape`.
- `always_recurses(n: u32) -> u32`: `always_recurses(n)` - a self-recursive
  call whose argument is not structurally decreasing. Producer rejects with
  `self-recursive Call outside the closed structural-recursion shape (expected exactly one parameter decremented by a constant: p - k)`.

## Provenance

- **Measured**: 2026-12-28 on the pinned charon (`0.1.281`, commit
  `798016509139eb51f0d764645f76d068d34ba5f6`).
- **Fingerprints**:
  - `src/lib.rs` sha256:
    0a2463b7e67d197f82bbff99ed6bb5d96061f695f4de3b1517ab279e71a77719
  - `axiom_loop_probe.llbc` sha256:
    189159aa4aa335c17ce831fd9f203bbb37561f7d9e3584886ecb9a11030576fd
  - `Cargo.lock` sha256:
    e0e32b5e7c2d48550588691fab4fe6248d5fa0b4c90f0ac4d650acca780692d4

## Exact regeneration command

From a TEMP COPY of this crate directory (never run charon inside
`tests/fixtures/` - the run creates `target/` and would dirty the fixture
tree):

```sh
cp -r tests/fixtures/rust/axiom_loop_probe /tmp/fixture-regen-loop && cd /tmp/fixture-regen-loop
cargo generate-lockfile --offline
charon cargo --dest-file axiom_loop_probe.llbc -- --target-dir /tmp/fixture-regen-loop/target
```

The committed copy is byte-identical to that output.
