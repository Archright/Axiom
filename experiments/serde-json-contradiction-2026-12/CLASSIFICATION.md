# C3 classification — serde_json `is_f64` feature-scope divergence

This campaign is `serde-json-contradiction-2026-12`, and the classification date is 2026-12-05. The frozen pre-registration is `experiments/serde-json-contradiction-2026-12/PREREGISTRATION.md` with sha256 `8c59c472a3943ff1cadbc8115b84f3298bf8cc837c08bc4f7fb7ed276efb1802`. The subject is serde_json 1.0.154 at commit `f51fa15a7015c7d02817a46d2db44c899a0016e8` and tree `a428bd2128316e398abdf3eec298a208833adf3c`; its `Cargo.lock` file has sha256 `719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3`. The target is `serde_json::number::Number::is_f64` in `src/number.rs`.

## Decision

**`UNSUPPORTED`** under rule 3 of the frozen decision rule. This is a grammar-scope outcome, not a serde_json bug and not a contradiction.

The reason is that the `arbitrary_precision` feature changes `is_f64` to a body that reads `self.n` as a `String`, iterates `chars`, and calls `parse::<f64>()`. The closed Stage 2B grammar admits only the anonymous shared tag projection and integer discriminant `Switch`; it does not represent that body. Rule 3 therefore applies before the divergence-without-postcondition rule 5.

## Evidence

### Witness run

The frozen witness was reproduced N=3 with byte-identical output per feature set:

- default: `{"feature":"default","is_f64":true,"is_i64":false,"is_u64":false}`
- `arbitrary_precision`: `{"feature":"arbitrary_precision","is_f64":false,"is_i64":false,"is_u64":false}`

The witness record is `experiments/serde-json-contradiction-2026-12/runs/witness-2026-12-04.txt`. The subject pin, toolchain, and harness digests match the pre-registration. Rule 1 is therefore not triggered.

### Default feature proof

The default-feature target was extracted and verified. The certificate is `experiments/serde-json-stage2b-2026-12/runs/default/cert_is_f64.json`. Its `irHash` is `10de965fc10678a31e22b765dc27739f50f4b88acf7de649ae512ba531428039` and its `propositionHash` is `3e732ab7aea46a54a520e68d5daa3684936c0379ed885bc64df9f4adcc959a5f`. The `leanProposition` is `forall (self : Int), ((0 <= self) and (self <= 18446744073709551615)) -> ((is_f64 self) = (if (self = 2) then 1 else 0))`.

This certificate proves the Stage 2B mapped tag predicate for the default enum. It is not a C3 product certificate and it does not claim feature independence.

### arbitrary_precision feature run

The feature run used `experiments/serde-json-contradiction-2026-12/locks/verification_scope.is_f64.arbitrary_precision.lock`, which declares `features: ["arbitrary_precision"]` on the target. The report status was `unknown`, the certificate vault was empty, and the fail-closed reason was:

`out-of-subset grammar (fail-closed): out-of-scope subject grammar — fail-closed UNKNOWN (not verified, not an internal error): rvalue kind 'Ref' outside the closed v1 grammar (Use/BinaryOp/Discriminant only)`

The full command, stderr, and report entry are recorded in `experiments/serde-json-contradiction-2026-12/runs/arbitrary-precision-2026-12-05.txt`.

## Decision-rule application

- Rule 1, harness falsified: not triggered. The witness and identity match the pinned values.
- Rule 2, both proofs certified: not satisfied. The default run produced a Stage 2B tag certificate; the `arbitrary_precision` run produced no certificate and was refused by the closed grammar.
- Rule 3, grammar refusal: satisfied. The closed grammar cannot represent the `arbitrary_precision` body in this feature run, so the campaign classifies as `UNSUPPORTED`.
- Rule 4, authoritative feature-independent postcondition violated: not reached.
- Rule 5, divergence without such a postcondition: not reached because rule 3 applies first.

The pre-registered prediction was `AMBIGUOUS_SPEC`, conditioned on the witness reproducing and no authoritative feature-independent postcondition. The deterministic rule is applied in order, and rule 3 preempts rule 5 because the `arbitrary_precision` run is not representable. The pre-registration is not edited after the fact.

## Scope statement

No C3 product certificate is produced. No serde_json bug is claimed. `REFUTED` remains prohibited because the campaign has neither E3 (String/f64/loop/parse) nor a declared inter-declaration specification. The default-feature Stage 2B certificate remains a tag-projection claim only.
