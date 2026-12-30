# ACCEPTANCE - serde_json acceptance matrix and feature-scoped certification (2026-12-30, issue #980)

- **Status**: acceptance evidence record. No new grammar, capability or serde_json verdict is claimed beyond the recorded per-target outcomes and the documented C1-C8 dispositions.
- **Issue**: #980 (acceptance harness over the declared serde_json target set x supported feature matrix, per-target certificates and coverage report, v2.11 certified-subset documentation, C1-C8 dispositions).
- **Subject**: serde_json v1.0.154 at commit `f51fa15a7015c7d02817a46d2db44c899a0016e8`, tree `a428bd2128316e398abdf3eec298a208833adf3c`, `Cargo.lock` sha256 `719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3`.
- **Worktree base**: `origin/main` `b7e4aa3b34b37770fa2c43084d62371a61336f13` (fix PR #1719 merge; v0.10.0 version bump already on main via PR #1717).
- **Official release bundle**: `v0.10.0` (published 2026-12-30T08:28:29Z, https://github.com/Archright/Axiom/releases/tag/v0.10.0), release-ship workflow run 52710246073 (https://github.com/Archright/Axiom/actions/runs/52710246073).
  - manifest.json: sourceCommit `b7e4aa3b34b37770fa2c43084d62371a61336f13`, buildSha `b7e4aa3b34b37770fa2c43084d62371a61336f13`, binarySha256 `1a0871ca398262abe357dd9e82c7f6627577b8bf99787f60fdee82efd4823da9`, bundleSha256 `608817d9307299a8e52bb32d97898437836db20de3f106074bd0ea9013ef4ac8`, evidenceVerifierSha256 `991ad8fff90d0ce7dac581a32becd0704e8f632b7668c197e3e88020a6d4a262`.
  - binary in bundle: `ax`, sha256 `1a0871ca398262abe357dd9e82c7f6627577b8bf99787f60fdee82efd4823da9`, manifest match `True`; `ax --version` = `v0.10.0`; `--check-provenance` exit 0 (`AXIOM_PROVENANCE: OK - embedded BuildSourceHash == live src tree (vs1-tree-hash/1:5703210930502015223)`).
  - `sha256sum -c SHA256SUMS` exit 0.
- **Harness**: `experiments/serde-json-acceptance-2026-12-30/harness.sh` with `matrix.json`, `axiom.specs.json`, `fixture_specs/axiom_f64_probe.specs.json`; recorded runs in `experiments/serde-json-acceptance-2026-12-30/runs/` with the aggregate `runs/coverage_report.json`.
- **Toolchain**: Nim 2.2.10; Lean 4.33.0; Z3 4.13.3; charon `0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)`.

## Issue #980 Definition of Done

1. Child ACs pass with the official release bundle (no source build, no local binary): the four child-issue fixture sets are run through `ax prove --project <fixture>` with the bundle binary:
   - #983 `generic_probe`: exit 0, 3/3 verified, 0 unknown, 0 failed, 0 error, 3 certificates.
   - #984 `f64_probe`: exit 0, 6/6 verified, 0 unknown, 0 failed, 0 error, 6 certificates.
   - #985 `loop_probe`: exit 0, 5/5 verified, 0 unknown, 0 failed, 0 error, 5 certificates.
   - #986 `heap_probe`: exit 0, 12/12 verified, 0 unknown, 0 failed, 0 error, 12 certificates.
2. Repeatable harness for the declared target set x supported feature matrix emitting per-target certificates and a coverage report: 11 runs, 103 target executions, 45 verified, 58 unknown, 0 failed, 0 error, 45 certificates (`runs/coverage_report.json`).
3. `docs/spec/rust_certified_subset.md` v2.11 records the admitted and declined classes with the exact machine reasons (row in the section 1 table plus detail paragraph).
4. C1-C8 evidence-backed dispositions (certified/refuted/out-of-scope with exact rejection reasons) in `experiments/serde-json-acceptance-2026-12-30/c1_c8_dispositions.json`.

## Harness and reproduction

```text
cd <axiom repo worktree at b7e4aa3b34b37770fa2c43084d62371a61336f13>
bash experiments/serde-json-acceptance-2026-12-30/harness.sh \
  --ax <path to ax extracted from the v0.10.0 release bundle> \
  --out experiments/serde-json-acceptance-2026-12-30/runs --only all
```

The harness writes one `verification_scope.lock` batch manifest per run from `matrix.json` and invokes `ax prove --project <subject>` once per run (no `--target`), with a fresh `AXIOM_STATE_DIR` and `AXIOM_PROVE_VAULT_DIR`, `AXIOM_ROOT` set to the repo root, `AXIOM_CHARON_BIN=/home/wintr/.local/bin/charon` and `CARGO_NET_OFFLINE=true`. Each run directory holds `verification_scope.lock`, `exit_code.txt`, `stdout.txt`, `stderr.txt`, `ax_prove_trajectory.jsonl`, `targets.json`, `certificates/<irHash>.json` and `vault_files.json`.

## Matrix results

The declared target outcomes across the seven feature configurations are recorded in the table below (each row is one target, each column is one feature configuration).

```text
target                                         default  alloc    preserve_order float_roundtrip arbitrary_precision raw_value unbounded_depth
serde_json::read::is_escape                    verified verified verified       verified        verified            verified  verified
serde_json::number::Number::is_f64             verified verified verified       verified        unknown             verified  verified
serde_json::number::Number::is_u64             verified verified verified       verified        unknown             verified  verified
serde_json::number::Number::from_f64           unknown  unknown  unknown        unknown         unknown             unknown   unknown
serde_json::number::Number::as_f64             unknown  unknown  unknown        unknown         unknown             unknown   unknown
serde_json::de::Deserializer::end              unknown  unknown  unknown        unknown         unknown             unknown   unknown
serde_json::de::Deserializer::new              unknown  unknown  unknown        unknown         unknown             unknown   unknown
serde_json::de::Deserializer::f64_from_parts   unknown  unknown  unknown        unknown         unknown             unknown   unknown
serde_json::de::Deserializer::parse_any_number unknown  unknown  unknown        unknown         unknown             unknown   unknown
serde_json::error::parse_line_col              unknown  unknown  unknown        unknown         unknown             unknown   unknown
serde_json::ser::Serializer::serialize_f64     unknown  unknown  unknown        unknown         unknown             unknown   unknown
```

The per-run exit codes and coverage summaries recorded by the harness are listed in the block below (the two fixture sets with an all-verified matrix close with exit zero, while matrix runs that contain fail-closed unknown targets exit one).

```text
default (features []): exit 1, summary {"failedCount": 0, "statusCounts": {"error": 0, "failed": 0, "unknown": 8, "verified": 3}, "timeoutCount": 0, "verified": 3, "verifiedRatio": 0.2727272727272727}
alloc (features ["alloc"]): exit 1, summary {"failedCount": 0, "statusCounts": {"error": 0, "failed": 0, "unknown": 8, "verified": 3}, "timeoutCount": 0, "verified": 3, "verifiedRatio": 0.2727272727272727}
preserve_order (features ["preserve_order"]): exit 1, summary {"failedCount": 0, "statusCounts": {"error": 0, "failed": 0, "unknown": 8, "verified": 3}, "timeoutCount": 0, "verified": 3, "verifiedRatio": 0.2727272727272727}
float_roundtrip (features ["float_roundtrip"]): exit 1, summary {"failedCount": 0, "statusCounts": {"error": 0, "failed": 0, "unknown": 8, "verified": 3}, "timeoutCount": 0, "verified": 3, "verifiedRatio": 0.2727272727272727}
arbitrary_precision (features ["arbitrary_precision"]): exit 1, summary {"failedCount": 0, "statusCounts": {"error": 0, "failed": 0, "unknown": 10, "verified": 1}, "timeoutCount": 0, "verified": 1, "verifiedRatio": 0.09090909090909091}
raw_value (features ["raw_value"]): exit 1, summary {"failedCount": 0, "statusCounts": {"error": 0, "failed": 0, "unknown": 8, "verified": 3}, "timeoutCount": 0, "verified": 3, "verifiedRatio": 0.2727272727272727}
unbounded_depth (features ["unbounded_depth"]): exit 1, summary {"failedCount": 0, "statusCounts": {"error": 0, "failed": 0, "unknown": 8, "verified": 3}, "timeoutCount": 0, "verified": 3, "verifiedRatio": 0.2727272727272727}
```

Feature-scoped certificate binding: every verified target certificate records `cargoFeatures` and `featureScopeContract = cargofeatures-v1`; the certificate file name is `<irHash>.json` and the certificate bytes (signature) differ per feature configuration. Example: `serde_json::number::Number::is_f64` verifies in default (`cargoFeatures []`), alloc, preserve_order, float_roundtrip, raw_value, unbounded_depth and is unknown under arbitrary_precision.

## Fixture results

The four child-issue fixture batches were executed through the official bundle binary and every target in every set verified (the table records the per-set totals).

```text
fixture set     issue  targets  verified  exit  certificates
f64_probe       #984   6        6         0     6
heap_probe      #986   12       12        0     12
loop_probe      #985   5        5         0     5
generic_probe   #983   3        3         0     3
```

The verified target names for each fixture set are listed in the block below.

```text
f64_probe: f64_probe::is_finite_f verified, f64_probe::id_f verified, f64_probe::abs_f verified, f64_probe::number_from_f64_is_some_f verified, f64_probe::number_as_f64_float_f verified, f64_probe::number_from_f64_then_as_f64_f verified
heap_probe: axiom_heap_probe::str_len verified, axiom_heap_probe::str_is_empty verified, axiom_heap_probe::str_len_eq verified, axiom_heap_probe::string_len verified, axiom_heap_probe::string_is_empty verified, axiom_heap_probe::vec_len verified, axiom_heap_probe::vec_is_empty verified, axiom_heap_probe::map_len verified, axiom_heap_probe::map_is_empty verified, axiom_heap_probe::idx_len verified, axiom_heap_probe::idx_is_empty verified, axiom_heap_probe::btree_len verified
loop_probe: axiom_loop_probe::scan_byte verified, axiom_loop_probe::count_zeros verified, axiom_loop_probe::remaining_depth verified, axiom_loop_probe::count_down verified, axiom_loop_probe::error_at_zero verified
generic_probe: axiom_generic_probe::add_one verified, axiom_generic_probe::wrap_add_one verified, axiom_generic_probe::Dog::axiom_generic_probe::Marker::tag verified
```

Fixture notes: `tests/fixtures/rust/axiom_f64_probe` is extracted by fresh charon under crate name `f64_probe`, so the experiment sidecar `fixture_specs/axiom_f64_probe.specs.json` keys its six specs as `f64_probe::*`; the committed LLBC fixture name is `axiom_f64_probe`. The generic fixture CLI batch carries the three default-extraction targets (`add_one`, `wrap_add_one`, `Dog::axiom_generic_probe::Marker::tag`); the monomorphized `id::<u8>` and `use_id` shapes are covered by the release unit tests and are not part of the CLI batch.

## C1-C8 dispositions

The candidate dispositions and their recorded per-configuration outcomes are summarized in the block below, followed by the detailed per-candidate record with the exact machine reasons and evidence paths.

```text
id  disposition                                              default  per-config statuses
C1  out-of-scope                                             unknown  default=unknown, alloc=unknown, preserve_order=unknown, float_roundtrip=unknown, arbitrary_precision=unknown, raw_value=unknown, unbounded_depth=unknown
C2  out-of-scope                                             unknown  default=unknown, alloc=unknown, preserve_order=unknown, float_roundtrip=unknown, arbitrary_precision=unknown, raw_value=unknown, unbounded_depth=unknown
C3  certified (default side); out-of-scope (arbitrary_precision side) verified default=verified, alloc=verified, preserve_order=verified, float_roundtrip=verified, arbitrary_precision=unknown, raw_value=verified, unbounded_depth=verified
C4  out-of-scope                                             unknown  default=unknown, alloc=unknown, preserve_order=unknown, float_roundtrip=unknown, arbitrary_precision=unknown, raw_value=unknown, unbounded_depth=unknown
C5  out-of-scope                                             unknown  default=unknown, alloc=unknown, preserve_order=unknown, float_roundtrip=unknown, arbitrary_precision=unknown, raw_value=unknown, unbounded_depth=unknown
C6  out-of-scope                                             n/a      n/a
C7  out-of-scope                                             unknown  default=unknown, alloc=unknown, preserve_order=unknown, float_roundtrip=unknown, arbitrary_precision=unknown, raw_value=unknown, unbounded_depth=unknown
C8  out-of-scope                                             unknown  default=unknown, alloc=unknown, preserve_order=unknown, float_roundtrip=unknown, arbitrary_precision=unknown, raw_value=unknown, unbounded_depth=unknown
```

### C1 - trailing-input completeness

- disposition: out-of-scope
- detail: declined: the target fails closed at the named lifetime parameter ''de' outside the closed v1 grammar (anonymous regions only); the closed v1 grammar has no Result<()> sort and the body reads the reader
- default machine outcome: status `unknown`, certificate `None`
- default machine reason (verbatim, producer em dash recorded as ASCII hyphen): `out-of-subset grammar (fail-closed): out-of-scope subject grammar - fail-closed UNKNOWN (not verified, not an internal error): named lifetime parameter ''de' outside the closed v1 grammar (anonymous regions only)`
- notes: C1 stays fail-closed: no certificate is minted and no claim is made about trailing input. The outcome is a grammar-scope refusal, not a serde_json defect.
- evidence: `experiments/serde-json-acceptance-2026-12-30/runs/default/targets.json`, `experiments/serde-json-acceptance-2026-12-30/runs/coverage_report.json`

### C2 - recursion limit exactly 128

- disposition: out-of-scope
- detail: declined: the target fails closed at the named lifetime parameter ''de' outside the closed v1 grammar (anonymous regions only)
- default machine outcome: status `unknown`, certificate `None`
- default machine reason (verbatim, producer em dash recorded as ASCII hyphen): `out-of-subset grammar (fail-closed): out-of-scope subject grammar - fail-closed UNKNOWN (not verified, not an internal error): named lifetime parameter ''de' outside the closed v1 grammar (anonymous regions only)`
- notes: The closed-grammar mirror remaining_depth is verified in the v1.91 fixture (tests/fixtures/rust/axiom_loop_probe, matrix fixture set loop_probe). The serde_json C2 target stays fail-closed (experiments/serde-json-c2-recursion-limit-2026-12-28/ACCEPTANCE.md).
- evidence: `experiments/serde-json-acceptance-2026-12-30/runs/default/targets.json`, `experiments/serde-json-acceptance-2026-12-30/runs/loop_probe/targets.json`, `experiments/serde-json-acceptance-2026-12-30/runs/coverage_report.json`, `experiments/serde-json-c2-recursion-limit-2026-12-28/ACCEPTANCE.md`

### C3 - is_f64 iff-claim vs arbitrary_precision divergence (witness 18446744073709551616)

- disposition: certified (default side); out-of-scope (arbitrary_precision side)
- detail: default side: the declared tag predicate result == (self == 2) is verified (Lean-verified feature-scoped certificate, cargoFeatures []); arbitrary_precision side: signature-stage spec-decode attempt admits the signature (1 param[s], return bool) and decodes the post (sort bool, prop), then the body fails closed at rvalue kind 'Ref' outside the boolean Switch collapse (no certificate)
- default machine outcome: status `verified`, certificate `certificates/10de965fc10678a31e22b765dc27739f50f4b88acf7de649ae512ba531428039.json`
- default machine reason (verbatim, producer em dash recorded as ASCII hyphen): ``
- notes: Runtime witness recorded in experiments/serde-json-feature-pair-2026-12-28 (is_f64 true under default and float_roundtrip, false under arbitrary_precision). The feature-relative divergence is documented serde_json feature behavior, not a defect claim.
- evidence: `experiments/serde-json-acceptance-2026-12-30/runs/default/targets.json`, `experiments/serde-json-acceptance-2026-12-30/runs/arbitrary_precision/targets.json`, `experiments/serde-json-acceptance-2026-12-30/runs/coverage_report.json`, `experiments/serde-json-feature-pair-2026-12-28/feature-pairs.json`

### C4 - default-features f64 roundtrip failure (witness 51.248178375505404) vs float_roundtrip

- disposition: out-of-scope
- detail: declined: both default and float_roundtrip sides fail closed at the named lifetime parameter ''de' outside the closed v1 grammar (anonymous regions only)
- default machine outcome: status `unknown`, certificate `None`
- default machine reason (verbatim, producer em dash recorded as ASCII hyphen): `out-of-subset grammar (fail-closed): out-of-scope subject grammar - fail-closed UNKNOWN (not verified, not an internal error): named lifetime parameter ''de' outside the closed v1 grammar (anonymous regions only)`
- notes: Runtime witness recorded in experiments/serde-json-feature-pair-2026-12-28: input bits 40499fc44f1b2f60, default parse bits 40499fc44f1b2f61, float_roundtrip parse bits 40499fc44f1b2f60; documented feature behavior (float_roundtrip opt-in). Formal floating-point semantics of C4 remain tracked by the closed subset honest limits.
- evidence: `experiments/serde-json-acceptance-2026-12-30/runs/default/targets.json`, `experiments/serde-json-acceptance-2026-12-30/runs/float_roundtrip/targets.json`, `experiments/serde-json-acceptance-2026-12-30/runs/coverage_report.json`, `experiments/serde-json-feature-pair-2026-12-28/feature-pairs.json`

### C5 - NaN/Inf serialization success (non-finite floats serialize as null)

- disposition: out-of-scope
- detail: declined: the trait impl method target is unaddressable by the closed structured-name slice (the Serializer trait impl block is generic over W/F with a named lifetime and reference Self); the canonical producer reports function 'serde_json::ser::Serializer::serialize_f64' not found in fun_decls
- default machine outcome: status `unknown`, certificate `None`
- default machine reason (verbatim, producer em dash recorded as ASCII hyphen): `producer: subject canonical producer failed: function 'serde_json::ser::Serializer::serialize_f64' not found in fun_decls`
- notes: The closed v1 grammar has no Writer/Formatter/Result sort; no certificate is minted.
- evidence: `experiments/serde-json-acceptance-2026-12-30/runs/default/targets.json`, `experiments/serde-json-acceptance-2026-12-30/runs/coverage_report.json`

### C6 - Map order duality (preservation vs loss)

- disposition: out-of-scope
- detail: declared out-of-scope by the v1.83 heap-handle contract: the Map order duality is documented by distinct type identity (BTreeMap sorted key order vs IndexMap insertion order); the opaque heap handles model len/is_empty only and content projections, iteration, ordering and every other method stay fail closed
- machine outcome: n/a (declared scope-out)
- notes: The preserve_order feature configuration is exercised across the whole matrix (feature-scoped identity); the heap fixture batch verifies the Map/IndexMap len and is_empty handle contracts (matrix fixture set heap_probe). No iteration/content/order model exists in the closed subset; C6 is a declared scope-out, not a defect claim.
- evidence: `docs/spec/rust_certified_subset.md (v1.83 Map order contract, section 1 detail)`, `experiments/serde-json-acceptance-2026-12-30/runs/preserve_order/targets.json`, `experiments/serde-json-acceptance-2026-12-30/runs/heap_probe/targets.json`, `experiments/serde-json-acceptance-2026-12-30/runs/coverage_report.json`

### C7 - error column lower-bound pair

- disposition: out-of-scope
- detail: declined: the signature is admitted (1 param[s], return adt core::option::Option<(usize, usize)>); the prose post is not expressible in the closed grammar (spec 'post' references unknown identifier 'parse_line_col') and the body fails closed at rvalue kind 'Ref' outside the boolean Switch collapse
- default machine outcome: status `unknown`, certificate `None`
- default machine reason (verbatim, producer em dash recorded as ASCII hyphen): `out-of-subset grammar (fail-closed): signature-stage spec-decode attempt: signature admitted (1 param[s], return adt core::option::Option<(usize, usize)>); spec 'post' NOT expressible in the closed grammar: spec 'post' references unknown identifier 'parse_line_col' (neither 'result' nor a declared subject parameter) - fail-closed; body: out-of-scope subject grammar - fail-closed UNKNOWN (not verified, not an internal error): rvalue kind 'Ref' outside the boolean Switch collapse (Use/BinaryOp/Discriminant/UnaryOp)`
- notes: Terminal Outcome SCOPE_LIMIT_CONFIRMED: experiments/serde-json-claim-2026-10-31/ACCEPTANCE.md and docs/evidence/serde_json_c7_adjudication_closure_2026-11-03.md (d4 canonical reproduction plus N1/N2/N3 negative controls). No serde_json defect is claimed.
- evidence: `experiments/serde-json-acceptance-2026-12-30/runs/default/targets.json`, `experiments/serde-json-acceptance-2026-12-30/runs/coverage_report.json`, `docs/evidence/serde_json_c7_adjudication_closure_2026-11-03.md`, `experiments/serde-json-claim-2026-10-31/ACCEPTANCE.md`

### C8 - overflow handling feature-monotone pair (witness 1e1000)

- disposition: out-of-scope
- detail: declined: both default and arbitrary_precision sides fail closed at the named lifetime parameter ''de' outside the closed v1 grammar (anonymous regions only)
- default machine outcome: status `unknown`, certificate `None`
- default machine reason (verbatim, producer em dash recorded as ASCII hyphen): `out-of-subset grammar (fail-closed): out-of-scope subject grammar - fail-closed UNKNOWN (not verified, not an internal error): named lifetime parameter ''de' outside the closed v1 grammar (anonymous regions only)`
- notes: Runtime witness recorded in experiments/serde-json-feature-pair-2026-12-28: 1e1000 errors under default and float_roundtrip and returns an arbitrary-precision Number with as_f64() == None under arbitrary_precision; the predicate stays stated in prose.
- evidence: `experiments/serde-json-acceptance-2026-12-30/runs/default/targets.json`, `experiments/serde-json-acceptance-2026-12-30/runs/arbitrary_precision/targets.json`, `experiments/serde-json-acceptance-2026-12-30/runs/coverage_report.json`, `experiments/serde-json-feature-pair-2026-12-28/feature-pairs.json`

## Subject integrity

- subject HEAD `f51fa15a7015c7d02817a46d2db44c899a0016e8`, tree `a428bd2128316e398abdf3eec298a208833adf3c` (expected commit `f51fa15a7015c7d02817a46d2db44c899a0016e8`, tree `a428bd2128316e398abdf3eec298a208833adf3c`); `git status --porcelain` empty: `True`.
- `Cargo.lock` sha256 after the runs: `719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3` (expected `719920f508de4069881e9d4aa6015bfdd603ebe68a4ebd9124e70c08d13ef3e3`): `True`.

## Honest limits

- No grammar or capability expansion: the v2.11 entry is an acceptance record over already-admitted shapes; the 58 unknown matrix outcomes stay fail-closed UNKNOWN and mint no certificate.
- The feature-scoped certificates bind `cargoFeatures` and `featureScopeContract = cargofeatures-v1`; `arbitrary_precision` is recorded as a distinct feature configuration with its own outcomes (`is_escape` verified; `is_f64` and `is_u64` fail closed).
- The f64-probe fixture sidecar keys its six specs under `f64_probe::*` because fresh charon extraction names the crate `f64_probe`; the committed LLBC fixture is named `axiom_f64_probe`.
- The generic-probe CLI batch covers the three default-extraction targets; monomorphized generic targets are covered by release unit tests, not by the CLI batch.
- C1-C8 dispositions are evidence-backed scope statements, not serde_json verdicts; C3 is certified only on the default side and the arbitrary_precision side stays fail-closed.
