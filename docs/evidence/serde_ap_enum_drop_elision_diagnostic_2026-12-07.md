# Drop-Elision Diagnostic for the serde_json AP Enum Formal-Witness Lane

Status: executed diagnostic, 2026-12-07. Terminal: `INFEASIBLE`.
The preregistration document is `docs/spec/serde_ap_enum_drop_elision_diagnostic.md` at commit `107fa704fb96dea0df0dab2e23b9f8c8d5f47887`.
This diagnostic follows the resource-exhaustion contract at `docs/spec/proof_resource_exhaustion_contract.md`.
It also follows the formal-witness evidence at `docs/evidence/serde_json_ap_enum_formal_witness_2026-12-07.md`.

## 1. Question and preregistered expectation

The diagnostic asked whether eliding only the harness-owned drop of the
returned `Result` removes the resource exhaustion observed in B1 at bound `8`.
The preregistered expectation was `INFEASIBLE`, because the exhaustion occurs
inside the subject's internal `Content` drop glue, which the harness cannot
elide without changing the subject. The property-insensitivity lemma and its
boundary are stated in the preregistration and are not repeated here.

## 2. Environment and identity

The diagnostic used the same pinned subject and toolchain as the parent lane.
The subject is `/tmp/serde_determinism_audit/subject` at commit
`f51fa15a7015c7d02817a46d2db44c899a0016e8`, and it was clean before the run.
The Kani package pinned `serde_json` 1.0.154 and `serde` 1.0.229 through the
parent lock, whose SHA-256 is
`c4dc682cd3bdb3dd0112ab5e970cfb74a0c5ac22022b4e6465eef988bf2e74a4`. The
harness source SHA-256 is
`0b266a7ebaca9e1e51becc199358d3c1aa6a015387245e78fbe3827e042651a4`, and the
package manifest SHA-256 is
`9dc9e606a47dc530aa4baffba4538e710f368fb683d5bdeb147f51a0280500ba`. Kani was
0.68.0 with CBMC 6.11.0 and the pinned rustc nightly-2026-08-21. The run used
`ulimit -v 23000000` and an external timeout of 3,900 seconds.

## 3. Harness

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

The harness is exactly the preregistered harness. It differs from the B1
harness only in the `ManuallyDrop::new(back)` binding and the harness name. It
does not use `kani::any()`, loops, private APIs, source edits, or stubs.

## 4. Command

```sh
ulimit -v 23000000
KANI_HOME=/tmp/kani_home PATH=/tmp/kani_install/bin:$PATH \
cargo kani --manifest-path /tmp/serde_ap_enum_drop_elision/pkg/Cargo.toml \
  --harness ap_enum_deserialization_fails_drop_elided --exact \
  --default-unwind 8 -Z unstable-options \
  --export-json /tmp/serde_ap_enum_drop_elision/drop_elision_8.json \
  --harness-timeout 60m
```

The command keeps Kani's default memory-safety checks. It does not disable
any check: there is no `--no-memory-safety-checks`, no
`--no-unwinding-checks`, and no `--no-default-checks`.
The run started at `2026-12-07T07:11:46Z` and ended at `2026-12-07T07:49:45Z`.

## 5. Observation

The run ended with `exit_status: out_of_memory` in the Kani JSON. The JSON
records `failed_properties_type: Other` and an empty `checks` array, so the run
did not report the asserted property and did not produce a property verdict.
The summary reports one executed harness, zero successful harnesses, one
failure, and a duration of 2,257,322 ms. The wall-clock time was 37:58.51, and
the maximum resident set size was 15,533,656 KiB against the 23 GB
virtual-memory cap. The cap is on virtual memory, so the resident set size is
not the limiting metric.

The log ends with `CBMC failed` and `VERIFICATION:- FAILED`, followed by the
message that CBMC appears to have run out of memory. The log contains the
subject's internal `ContentVisitor::visit_map` at
`serde-1.0.229/src/private/de.rs:496-497` and the `Content` drop-glue recursion
at iterations 8 and 9. The log contains 2,808 `Not unwinding recursion` lines.
The harness-owned `Result` drop is elided, yet the same internal recursion and
the same resource exhaustion remain.

The log SHA-256 is
`a492626c088f77396fba900d804dfa0647c59c7a169eb207db0e2d37f09976e5`, and the
JSON SHA-256 is
`28cc4c3bc1b8521df1979e68b42128b9b1960053bf235ef3db3f88350c9660ec`.

## 6. Leak-check disclosure

The harness intentionally leaks the harness-owned `Result` through
`ManuallyDrop`. The run kept Kani's default memory-safety checks and did not
pass `--no-memory-safety-checks`. The terminal is resource exhaustion, and the
JSON contains no check result, so the run produced no memory-leak verdict.
This diagnostic makes no memory-safety or leak claim. The intentional leak is a
disclosed harness artifact, and the property-insensitivity lemma applies only
to the return-value assertion.

## 7. Terminal and decision

The terminal is `INFEASIBLE` through resource exhaustion, consistent with the
preregistered expectation. The decision rule is applied as follows. The
harness-reduction axis is exhausted. The serde_json AP enum Kani experiment is
closed at `INFEASIBLE`. No further harness-level drop elision is attempted.
The B1 terminal remains `INFEASIBLE`. A larger resource envelope is a separate
preregistered experiment with a fixed envelope and a host that meets it; there
is no host-memory-triggered retry. The internal `Content` drop is not elided,
because that would require modifying the pinned subject or its dependency,
which the boundary forbids. No automatic decomposer is introduced, and Phase F
is not opened.

## 8. Reproduction

The package manifest and the pinned lock are the parent package manifest and
lock. The only changed file is `src/lib.rs`, whose content is the harness in
Section 3. A reproduction copies the parent package, replaces `src/lib.rs`, and
runs the command in Section 4 under the same 23 GB virtual-memory cap and the
same pinned toolchain.

## 9. Artifacts

```text
subject commit        f51fa15a7015c7d02817a46d2db44c899a0016e8
harness SHA-256       0b266a7ebaca9e1e51becc199358d3c1aa6a015387245e78fbe3827e042651a4
lock SHA-256          c4dc682cd3bdb3dd0112ab5e970cfb74a0c5ac22022b4e6465eef988bf2e74a4
manifest SHA-256      9dc9e606a47dc530aa4baffba4538e710f368fb683d5bdeb147f51a0280500ba
Kani JSON SHA-256     28cc4c3bc1b8521df1979e68b42128b9b1960053bf235ef3db3f88350c9660ec
Kani log SHA-256      a492626c088f77396fba900d804dfa0647c59c7a169eb207db0e2d37f09976e5
Kani exit status      out_of_memory
failed property type  Other
checks                []
duration              2257322 ms
peak RSS              15533656 KiB
```