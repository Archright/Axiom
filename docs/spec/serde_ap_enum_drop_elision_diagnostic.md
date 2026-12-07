# Drop-Elision Diagnostic for the serde_json AP Enum Formal-Witness Lane

Status: preregistered for the Stage 2 diagnostic, 2026-12-07.
This diagnostic follows the resource-exhaustion contract at `docs/spec/proof_resource_exhaustion_contract.md`.
It also follows the formal-witness lane contract at `docs/spec/formal_witness_lane_contract.md`.
The predecessor evidence is the formal-witness record at `docs/evidence/serde_json_ap_enum_formal_witness_2026-12-07.md`.

## 1. Purpose

The B1 formal-witness run at bound 8 exhausted the 23 GB virtual-memory
envelope inside the internal `Content` drop glue of `serde_json::from_str`.
This diagnostic asks one question: does eliding the harness-owned drop of the
returned `Result` remove the resource exhaustion at the same bound? The
diagnostic is not a new formal obligation, does not replace B1, and does not
change the parent lane terminal.

## 2. Property insensitivity lemma

The B1 assertion is `back.is_err()`. The assertion is evaluated before the
scope-end drop of `back`, and `Result::is_err` takes `&self`. Replacing the
binding with `std::mem::ManuallyDrop::new(back)` changes only whether the
harness-owned `Result` destructor runs at scope end. It does not change the
value read by the assertion. Therefore the truth of the assertion is invariant
under harness-owned drop elision.

This lemma is valid only for return-value properties that are evaluated before
the drop. It is not valid for memory safety, undefined behavior, memory leaks,
liveness, or any property that observes the drop or the allocation lifetime.
This diagnostic makes no such claim. The harness intentionally leaks the
harness-owned `Result`; if Kani's default memory-safety checks report that leak,
it is a disclosed harness artifact and not a property verdict.

## 3. Boundary

The diagnostic elides only the harness-owned `Result` drop through
`std::mem::ManuallyDrop`. It does not patch, stub, or otherwise modify the
subject or its dependencies. It does not elide the internal `Content` drop
inside `from_str`, because that drop is part of the pinned subject and removing
it would change the subject. The diagnostic does not claim that a leaked
harness `Result` is memory-safe, and it does not claim that the subject is
memory-safe.

## 4. Preregistered harness

```rust
use serde::Deserialize;
use std::mem::ManuallyDrop;

#[derive(Deserialize, Debug)]
#[serde(untagged)]
enum E {
    F(f32),
}

#[kani::proof]
fn ap_enum_deserialization_fails_drop_elided() {
    let back: Result<E, _> = serde_json::from_str("159.1");
    let back = ManuallyDrop::new(back);
    assert!(
        back.is_err(),
        "untagged AP enum deserialization unexpectedly succeeded"
    );
}
```

The harness uses the same witness, features, subject pin, and probe lock as the
parent contract. It does not use `kani::any()`, loops, private APIs, source
edits, or stubs.

## 5. Preregistered run

The diagnostic runs a single Kani bound, `8`, with the same flags as the B1
bound-8 run:

```sh
ulimit -v 23000000
cargo kani --manifest-path "$KANI_PKG/Cargo.toml" \
  --harness ap_enum_deserialization_fails_drop_elided --exact \
  --default-unwind 8 -Z unstable-options \
  --export-json drop_elision_8.json --harness-timeout 60m
```

The external timeout is 60 minutes. The run keeps the default Kani memory
safety checks. It does not disable any check: there is no
`--no-memory-safety-checks`, no `--no-unwinding-checks`, and no
`--no-default-checks`. There is no ladder, no confirmation run, and no
post-hoc bound. The tool identities, subject digests,
and lock digests are the same as the parent contract.

## 6. Expected outcome and decision rule

The expected observation is `INFEASIBLE` through out-of-memory or CBMC status
`6` at bound `8`. The expected cause is the internal `Content` drop glue, which
is not harness-owned and is not affected by the drop elision.

The decision rule is fixed before the run:

- If the run is `INFEASIBLE` through out-of-memory, timeout, or a solver
  failure, the harness-reduction axis is exhausted. The serde_json AP enum
  Kani experiment is closed at `INFEASIBLE`. No further harness-level drop
  elision is attempted.
- If the run is `SUCCESSFUL` with all unwinding assertions passing, the result
  is not reported as `FORMAL_REFUTED` and the B1 terminal remains
  `INFEASIBLE`. A success would require a separate preregistered confirmation
  and a contract amendment before any interpretation. It is not extended in
  this diagnostic.
- If the run is `FAILED` on a memory-leak or memory-safety check, the
  diagnostic is `INFEASIBLE` for the out-of-memory question. The leak is
  recorded as a harness artifact, and no property verdict is claimed.
- If the run is `FAILED` on the asserted property, the result is
  `INCONSISTENT` only if a separate confirmation reproduces it; otherwise it
  is `INFEASIBLE`.
- A larger resource envelope is a separate preregistered experiment with a
  fixed envelope and a host that meets it. There is no host-memory-triggered
  retry. No automatic decomposer is introduced.

## 7. Non-goals

This diagnostic does not create a new B1 obligation, does not open Phase F,
and does not change any claim, verdict, report projection, status, exit code,
gate, certificate, or public field. It does not modify the subject, does not
elide the internal `Content` drop, and does not make a memory-safety or leak
claim.

## 8. Documentation

- Kani soundness and default checks:
  https://model-checking.github.io/kani/kani-book/soundness.html
- Rust `ManuallyDrop`: https://doc.rust-lang.org/std/mem/struct.ManuallyDrop.html
- Rust `mem::forget`: https://doc.rust-lang.org/std/mem/fn.forget.html
- Parent resource-exhaustion contract:
  `docs/spec/proof_resource_exhaustion_contract.md`

The property-insensitivity argument is a logical argument about the harness,
not a Rust guarantee and not a formal proof of the subject.

## 9. Adoption

Preregistered in-session by the human architect on 2026-12-07 as Stage 2 of the
approved plan. The evidence is delivered in the same PR after the
preregistration commit.