# Explicit Source-Witness Negative Lane Contract

- **Status**: proposed with ADR-0127 for #1784; negative-only, no positive Rust
  certification claim.
- **Authority**: rustc/Cargo for execution, Kani/CBMC only for candidate
  generation, existing claim authority and VDA for claim/run verdicts.
- **Scope**: one explicitly admitted profile per invocation. The default
  Charon/rust certified lane is unchanged. Aeneas is out of scope.

## 1. CLI and runtime interface

```
ax prove --project <subject-root> --backend kani \
  --source-witness <profile.json>
```

`AXIOM_STATE_DIR` is required. `--source-witness` cannot be combined with
`--target` or `--features`; those values belong to the profile. The legacy C3
and enum-line-1375 `--backend kani --target ... --features ...` forms are
unchanged. There is no implicit fallback to Charon and no arbitrary harness
admission.

The runtime lane value is `source-witness`. Core owns the verified Kani 0.68.0
bundle and `$AXIOM_STATE_DIR/kani-cache`; an Actions adapter must consume that
Core-owned bundle rather than provisioning another Kani binary. Independent
Cargo replay uses the profile's pinned rustup toolchain, `--offline --locked`,
and a scratch target directory outside the subject. The runtime contract must
select `source-witness` without selecting Charon/Lean extraction prerequisites.

## 2. Profile envelope

The profile is JSON with schema id `axiom.source-witness-profile.v1`. Unknown
schema ids, duplicate keys, missing required fields, and unexpected fields in
closed objects are refused. All hashes are lowercase SHA-256 hex. The profile
raw bytes and every referenced file are hashed before execution and again
after execution.

```json
{
  "schema": "axiom.source-witness-profile.v1",
  "profileId": "fixture-name",
  "subject": {
    "repository": "owner/repository",
    "commit": "40-hex",
    "tree": "40-hex",
    "module": "src/module.rs",
    "moduleSha256": "64-hex",
    "lockSha256": "64-hex",
    "clean": true,
    "symbol": "owner::Type::method"
  },
  "specification": {
    "overlay": { "...": "adopted claim overlay object" },
    "grounds": { "...": "adopted grounds object" },
    "inputArity": { "bytes": 16 },
    "exactInput": { "...": "JSON template with {\"input\":\"name\"} leaves" },
    "expectedOutput": { "scale": 28 },
    "domain": [
      { "op": "ge", "left": { "input": "bytes[2]" }, "right": { "literal": 32 } }
    ],
    "predicate": {
      "op": "eq",
      "left": { "output": "scale" },
      "right": { "literal": 28 }
    },
    "predicateText": "canonical JSON serialization of predicate"
  },
  "harness": {
    "target": "harnesses::name",
    "features": [],
    "files": [
      { "path": "Cargo.toml", "sha256": "64-hex", "content": "..." },
      { "path": "Cargo.lock", "sha256": "64-hex", "content": "..." },
      { "path": "src/lib.rs", "sha256": "64-hex", "content": "..." }
    ]
  },
  "inputs": [
    {
      "name": "scale",
      "rustType": "u8",
      "playbackIndex": 0,
      "leafOffset": 0,
      "width": 1,
      "byteOrder": "little",
      "target": "bytes[2]",
      "harnessBinding": "bytes[2] = scale;",
      "replayBinding": "bytes[2] = {{scale}};"
    }
  ],
  "replay": {
    "toolchain": "nightly-2026-09-17-x86_64-unknown-linux-gnu",
    "rustc": "measured rustc identity",
    "cargo": "measured cargo identity",
    "files": [
      { "path": "Cargo.toml", "sha256": "64-hex template hash", "contentTemplate": "...{{subject}}..." },
      { "path": "Cargo.lock", "sha256": "64-hex", "content": "..." },
      { "path": "src/main.rs", "sha256": "64-hex template hash", "contentTemplate": "...{{scale}}..." }
    ],
    "beginMarker": "AXIOM_SOURCE_WITNESS_BEGIN",
    "endMarker": "AXIOM_SOURCE_WITNESS_END",
    "outputFields": [
      { "name": "scale", "key": "observed_scale", "type": "u8" }
    ]
  },
  "kani": {
    "expectedAssertion": "assertion failed: value.scale() == 28",
    "assertionFile": "src/lib.rs",
    "assertionLine": 14,
    "playbackFunction": "deserialize_scale_contract",
    "unwind": 256,
    "allowUnsupportedSuccess": true
  }
}
```

`content` is exact file text. `contentTemplate` is hashed as authored and may
contain `{{subject}}` and the declared input names; substitution is performed
only in the scratch copy. `{{subject}}` is replaced by an escaped absolute
subject path. Every input placeholder must be declared exactly once in the
mapping and every placeholder in a template must resolve; unresolved or
unknown placeholders are refused.

The initial scalar input types are `u8`, `u16`, and `u32`. `width` is the exact
number of bytes in the flattened playback leaf, `byteOrder` is `little` or
`big`, and `playbackIndex`/`leafOffset` explicitly describe the flattened
`Vec<Vec<u8>>` representation. No arbitrary array grouping is inferred. The
mappings must cover every flattened byte exactly once, have contiguous unique
playback indices, and reconstruct the declared target value. `inputArity`
requires every declared subject input array to be present with exactly that
length in the resolved exact input. Each `target` must resolve to the candidate
value in that exact input. Domain constraints are evaluated over the complete
resolved input; `expectedOutput` and Cargo-observed output must contain exactly
the declared output fields.

The predicate language is a closed JSON AST with `literal`, `input`, and
`output` leaves and `eq`, `ne`, `lt`, `le`, `gt`, `ge`, `and`, `or`, and `not`
operators. `predicateText` is the canonical, key-sorted, whitespace-free JSON
serialization and must occur in the adopted overlay's `canonicalSpecIR`.
Expected and observed values are evaluated by the same pure predicate evaluator;
Axiom does not evaluate Rust source or reimplement Rust semantics.

## 3. Execution and admission

Before execution Core measures and pins the subject commit, tree, clean tracked
state, module bytes, and Cargo.lock bytes. Scratch Kani and Cargo directories
are created only below `$AXIOM_STATE_DIR`; the subject is never edited. Kani
uses JSON export and `-Z concrete-playback --concrete-playback=print`; `inplace`
is forbidden. Cargo replay uses the exact reconstructed input and captures
stdout and stderr separately.

A candidate is admissible only when all of the following hold:

1. The Kani envelope and tool identities are the pinned 0.68.0/CBMC/rustc/
   solver/target identities, the run completed exactly one selected harness,
   and property totals agree with the per-check partition.
2. There is exactly one failing check: the profile's expected assertion at the
   profile's exact function/file/line/category. Multiple failures, a different
   failure, any `Undetermined`, unwind failure, solver error, timeout, or
   reachable unsupported construct fail closed. `Success`/`Unreachable`
   unsupported checks are admitted only when `allowUnsupportedSuccess=true`
   and are recorded explicitly; a reachable unsupported failure is never
   admitted. A successful harness is only a bounded no-counterexample
   observation and is never promoted to PASS.
3. The versioned playback parser accepts exactly one printed playback test for
   the declared function, exact arity/width/order/coverage, and reconstructs a
   complete exact input in the declared domain. Playback alone never promotes
   a claim.
4. Independent Cargo replay succeeds with the pinned toolchain and locked
   offline inputs. Its observed output is complete and the same predicate
   evaluator gives `expectedBool != observedBool`. The Cargo observed value
   must equal the Kani candidate's declared observed predicate value
   (`replayVerdict=rvAgree`); disagreement is `INCONCLUSIVE`, never DISPROVED.
5. Subject commit/tree/module/lock and all profile/harness/replay hashes are
   unchanged before and after both legs. Raw JSON, log, playback, and replay
   artifacts are hash-bound into the evidence contract.

Only then does the existing claim authority derive `clDisproved` with
`solverEvidence=false` and `replayability=true`, and VDA derive canonical
`FAIL/DISPROVED` with `verificationComplete=false`. No positive certificate or
universal proof is emitted. Any missing, stale, malformed, or disagreeing leg
leaves the run `INCONCLUSIVE`/`UNKNOWN` or refuses it as invalid input.

## 4. Evidence and read-back

The common external-replay claim envelope is retained. The governed
`findingEvidence[<unit>]` entry additionally carries:

```
{
  "evidenceContract": "axiom.source-witness-evidence.v1",
  "sourceWitness": {
    "schema": "axiom.source-witness-evidence.v1",
    "profileSha256": "...",
    "harnessSha256": "...",
    "kaniJsonSha256": "...",
    "kaniLogSha256": "...",
    "replayStdoutSha256": "...",
    "replayStderrSha256": "...",
    "exactInputDigest": "...",
    "expectedBool": true,
    "observedBool": false,
    "replayVerdict": "rvAgree",
    "verificationComplete": false,
    "subjectCommit": "40-hex",
    "subjectTree": "40-hex",
    "moduleSha256": "64-hex"
  }
}
```

The entry retains the existing `rowStatus=failed`, `claimOutcome=clDisproved`,
`machineEstablished=true`, counterexample quartet, and subject blob fields.
VDA requires this explicit contract for source-witness DISPROVED; legacy
entries retain their existing rules. `ax report --json` and
`ax report --ci-result` revalidate the referenced raw artifacts and subject
identity before restoring the basis. CI consumers read `runOutcome`,
`verificationComplete`, `display`, and `findingEvidence[*].sourceWitness`; they
do not infer a verdict from Kani or Cargo exit codes.

## 5. Assurance boundary and non-goals

This lane is a bounded counterexample to an adopted specification at one exact
input. It does not prove rustc→LLBC preservation, close ADR-0030 U1–U4, certify
the whole Rust subject, establish whole-module correctness, or produce
`BUG_FOUND`. U1/U4 remain blockers for positive Rust certification/readiness
GO; U2 is not fully landing-gate enforced; U3 has no rust-decimal declaration.
Fixed-subject Kani `SUCCESSFUL` remains `INCONCLUSIVE`/`UNKNOWN`, never PASS.
No Aeneas claim, Charon lane change, upstream write, or release claim is made
by this contract.
