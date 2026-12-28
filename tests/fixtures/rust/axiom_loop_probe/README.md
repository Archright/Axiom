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

- `scan_byte(limit: u8, needle: u8) -> u8` is a bounded while loop whose body
  increments the counter `i`; it returns the first `i` that equals `limit` or
  `needle`. The canonical root is `rexLoop` with guard
  `i < limit && !(i == needle)`, state `[i]`, init `[0]`, next `[i + 1]`, and
  result `i`. The sidecar loop contract declares invariant
  `0 <= i && i <= limit` and fuel `limit - i`.
- `count_zeros(limit: u8, byte: u8) -> u8` is a two-state loop over `i` and
  `acc` with a nested conditional state update. The canonical root is
  `rexLoop` with state `[i, acc]`, inits `[0, 0]`, nexts
  `[i + 1, if byte == 0 then acc + 1 else acc]`, and result `acc`. The sidecar
  loop contract declares invariant
  `(byte == 0 && acc == i) || (byte != 0 && acc == 0)` and fuel `limit - i`.
- `remaining_depth(n: u32) -> u32` is the serde_json C2 recursion-limit shape:
  it returns 128 at zero and otherwise recurses on `n - 1`, then returns the
  recursive result minus one when that result is not zero. The canonical root
  is `rexRecCall` with one argument `n - 1` and measure parameter 0.
- `count_down(n: u32) -> u32` returns zero at zero and otherwise returns one
  plus the recursive call on `n - 1`. The canonical root is `rexRecCall` with
  one argument `n - 1` and measure parameter 0.
- `error_at_zero(n: u32) -> u32` returns one at zero and otherwise returns the
  recursive call on `n - 1`. The canonical root is the collapsed `ite` tree
  that carries `rexRecCall` with argument `n - 1` and measure parameter 0.

## Negative-control subjects (3, fail closed with named reasons)

- `unbounded_loop(x: u8) -> u8` contains a Loop with no boolean guard Switch.
  The producer rejects it with
  `Loop without a boolean guard Switch (unbounded loop) outside the admitted bounded while shape`.
- `loop_forever(mut x: u8) -> u8` contains a Loop that re-assigns its own
  declaration parameter inside the body. The producer rejects this shape with
  `re-assignment of parameter 'x' inside a Loop outside the admitted loop-carried local shape`.
- `always_recurses(n: u32) -> u32` is a self-recursive call whose argument is
  not structurally decreasing. The producer rejects it with
  `self-recursive Call outside the closed structural-recursion shape (expected exactly one parameter decremented by a constant: p - k)`.

## Provenance

- **Measured**: 2026-12-28 on the pinned charon (`0.1.281`, commit
  `798016509139eb51f0d764645f76d068d34ba5f6`).
- **Fingerprints** (the recorded SHA-256 digests of the committed files are listed below):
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
