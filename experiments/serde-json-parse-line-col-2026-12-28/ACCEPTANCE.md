# ACCEPTANCE - serde_json parse_line_col signature-stage spec-decode attempt (2026-12-28, issue #977 v1.93)

- **Status**: outcome record only. No product certificate, no proof, no claim beyond the recorded machine outcome.
- **Issue**: #977 acceptance criterion 2 (`serde_json::error::parse_line_col` gets past signature admission and produces a spec-decode or proof attempt, not the generic-region rejection).
- **Subject**: serde_json v1.0.154 at commit `f51fa15a7015c7d02817a46d2db44c899a0016e8`, tree `a428bd2128316e398abdf3eec298a208833adf3c`, default features, `Cargo.lock` sha256 `719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3`.
- **Branch**: `feat/rust-977-parse-line-col` (base `origin/main` `35c1e5ace8c108ec1bd3a616b46d3ef20bab8e26`).
- **Toolchain**: Nim 2.2.10; Lean 4.33.0; Z3 4.13.3; charon `0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)`.

## Declared target

The declared target is `serde_json::error::parse_line_col` (`src/error.rs:494`,
`fn parse_line_col(msg: &mut String) -> Option<(usize, usize)>`), declared in the scope
lock `inputs/verification_scope.plc.lock` with `vksRust = 1`, module `src/error.rs`,
`signatureHash` `48c4dc5b55757f7c444e8a6d0bf5fdaadd10f48791a6dea9df39484db7367851`
(recomputed by the lane's signature binding from the subject source), and the
existing sidecar spec entry
`experiments/serde-json-claim-2026-10-31/axiom.specs.json#serde_json::error::parse_line_col`.
That spec `post` is prose (the claim's formalization intent); the closed spec grammar
cannot express it over an `Option<(usize, usize)>` return and a `&mut String`
parameter. The lock is the Stage 2B lock
`experiments/serde-json-stage2b-2026-12/inputs/verification_scope.isf64.lock` with
`rust_targets` replaced by the one #977 target above and `vksRust = 1`.

## What changed (v1.93)

- `src/verification/llbc_to_canonical.nim`: `LlbcToCanonicalResult` gains
  `sigAdmitted`, `sigParams`, `sigRetType`. `extractFunDecl` sets them only after
  `decodeDeclPreamble` succeeds (signature shape, monomorphic generics, `Structured`
  body, locals, signature types); identity, signature-shape, generics, body-form,
  locals, and signature-type refusals keep `sigAdmitted = false`.
- `src/cli/rust_lane_cli.nim`: when `outcomeOutOfScopeUnknown` holds for a declared
  target with `sigAdmitted`, the lane loads the declared `specRef` entry and runs
  `signatureStageDecode` (`parseClosedSpecPost` over the admitted parameter types and
  the return type). `signatureStageReason` composes the target reason: the signature
  summary, the exact decode outcome (decoded bool proposition, or the decoder's own
  refusal), and the unchanged body rejection. The status stays `unknown`, no
  certificate is minted, and no Lean obligation is rendered. A target whose
  signature failed admission keeps the historical reason unchanged.

## Machine outcome (verbatim)

Run command (`experiments/serde-json-parse-line-col-2026-12-28/run.sh`):

```text
AXIOM_STATE_DIR=experiments/serde-json-parse-line-col-2026-12-28/state_plc \
AXIOM_PROVE_VAULT_DIR=experiments/serde-json-parse-line-col-2026-12-28/vault_plc \
AXIOM_CHARON_BIN=/home/wintr/.local/bin/charon CARGO_NET_OFFLINE=true \
  ax prove --project /tmp/axiom-serde-json \
  --target serde_json::error::parse_line_col
```

Recorded outputs in `runs/parse_line_col/`:

- `exit_code.txt`: `1`
- `stderr.txt` (tail): coverage `total=2134 addressable=1 guardAttempted=0 verified=0
  unknown=1 error=0`; `done: verified=0/1 failed=0 unknown=1 error=0`
- `ax_prove_trajectory.jsonl` (`rust subject lane completed` report entry): target
  status `unknown`, reason verbatim (the em dash in the producer text is recorded
  as the ASCII hyphen here):

```text
out-of-subset grammar (fail-closed): signature-stage spec-decode attempt: signature admitted (1 param[s], return adt core::option::Option<(usize, usize)>); spec 'post' NOT expressible in the closed grammar: spec 'post' references unknown identifier 'parse_line_col' (neither 'result' nor a declared subject parameter) - fail-closed; body: out-of-scope subject grammar - fail-closed UNKNOWN (not verified, not an internal error): rvalue kind 'Ref' outside the boolean Switch collapse (Use/BinaryOp/Discriminant/UnaryOp)
```

- `vault_files.txt`: empty (no certificate)

## Judgment

The declared target `serde_json::error::parse_line_col` passes signature admission
(the `&mut String` parameter and the `Option<(usize, usize)>` return are the admitted
opaque `rtyRef` / `rtyAdt` handles) and now produces a spec-decode attempt: the
closed spec-post decoder runs over the admitted signature environment and records its
exact named refusal of the prose sidecar post. The body still fails closed at its
`Ref` rvalue with the named reason above. This is a grammar-scope outcome record,
not a verdict, not a proof, and not a serde_json bug classification.

Honest limits: the closed spec grammar still cannot express the prose relational
post; body admission of `Ref` rvalues, calls, loops, and String operations stays
tracked by #983/#985/#986; the cross-function C3 claim and the ADT payload C7 claim
remain future work. The target status is `unknown`, `verified = 0`, `failed = 0`,
`error = 0`; no certificate is produced.

Subject integrity: the subject `Cargo.lock` sha256 is unchanged before and after the
run (`719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3`).
