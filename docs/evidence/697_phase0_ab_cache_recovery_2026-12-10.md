# #697 Phase 0 — Current-Main A/B Cache-Recovery Observation

- **Status**: evidence record only. This document changes no code, gate, contract, or trust surface.
- **Date**: 2026-12-10
- **Issue**: #697 (`DEBT#548`, `PRODUCT_TRUTH`)
- **Base**: `origin/main = 69807e0150560cea6357b1ef3fca3bed36f2dc38`
- **Worktree**: `/home/wintr/axiom-phase0`, branch `audit/697-phase0-2026-12-10`
- **Environment**: WSL2 Ubuntu, Nim `2.2.10`, Lean `4.33.0`, z3 `4.13.3`, lake/cargo/rustup/charon present.

## 1. Scope

This is the Phase 0 measurement from `docs/spec/697_cache_recovery_design.md` §6. It records the A/B observation on current `main`; it does not implement a recovery path and does not decide D1–D5. The design's `23`-symbol denominator is stale relative to the live scope:

- live `data/verification_scope.lock`: `kernel_total=30`, `vksTotal=18`, `kernel_exempt_symbols=12`;
- live `config/readiness_policy.json`: `vksSize=18`;
- `data/baseline.json` still records `vksTotal=23`.

All VKD values below use the live denominator `18`.

## 2. Prerequisites and e2e

`make -f ci/checker.mk ci-compile -j4` completed and `bin/ax --check-provenance` passed:

```text
AXIOM_PROVENANCE: OK — embedded BuildSourceHash == live src tree (vs1-tree-hash/1:-7987044356156799153)
```

The first `make verify-contract-release-e2e-full` attempt failed before the contract lane because the Lean oleans were absent:

```text
[smoke][FAIL] Lean oleans absent at proofs/.lake/build/lib/lean/IR/AxiomIRExpr.olean — run: (cd proofs && lake build ircheck).
```

After `(cd proofs && lake build ircheck)` succeeded, `make verify-contract-release-e2e-full` passed, including the R5 negative control and the G7 certificate re-execution:

```text
INFO: G7 pass (tier=dual-verified status=verified cert=data/trusted/certificates/e57ee9394d16b8dcb8a859eb205f59a55dc3926227dc2250a21448c8d5ebf200.json)
INFO: R5 negative control actuated (verdict=FAIL gate=FAIL proveExit=1 reportExit=1)
✅ verify-contract-release-e2e-full PASSED
```

The Lean-olean prerequisite is an environment prerequisite, not a product-code change.

## 3. A — committed HEAD_A, positive state

| Field | Value |
|---|---|
| `HEAD_A` | `69807e0150560cea6357b1ef3fca3bed36f2dc38` |
| The measured tree object digest for HEAD_A is | `507380ff22dbb1c3b5d1dcebba2859e965f15140` |
| `bin/ax` SHA-256 | `35352f71405658de4cd640b8c90b44ba4f5991e807dae44701865305fcf30dbf` |
| target module SHA-256 | `ecbc79d32f377be42f5df4699b2df605ae9fa3d3f0b16f73ac5d9b5c1016b696` |
| `logs/ax_proof_state.json` SHA-256 | `a55478817a060d5d8686643a9e217ba65886430e99b52ec1f1bac9d6488bc621` |
| certificate | `data/trusted/certificates/e57ee9394d16b8dcb8a859eb205f59a55dc3926227dc2250a21448c8d5ebf200.json` |
| certificate SHA-256 | `44fd4af3c1f5d8b9fbd1906cc60532cd2efca6f92b9232b24ba5957b835d5642` |

The e2e proved `normalizeMaxWorkers` into the live certificate vault. The resulting report:

```text
metrics.vkd = {"verified":1,"total":18,"ratio":0.05555555555555555}
runOutcome.verdict = "PASS"
runOutcome.gateVerdict = "PASS"
required unit = SATISFIED / FRESH
cert verify --kernel = PASS
```

This is the positive A observation: one target at the live denominator, with a FRESH-satisfied unit and a kernel-reverified certificate.

## 4. B — HEAD_B, same binary execution identity, changed source

A temporary commit changed only one comment byte inside `normalizeMaxWorkers`; it did not change the function's semantics:

```text
HEAD_B = 77c988fd7da18af2445a1a6984ae2ef026e8a709
tree_B = 3a453bb96a1279a46f7113dead6c5ea38e14dae9
module_B = 0cf5a428079caa2e4d7ff35fea04fa897e1cf1385e9155345d5604bbd7f83f0d

@@ -41,6 +41,7 @@ func normalizeMaxWorkers(maxWorkers: int): int {.
   axiomImpl,
   axiom: [post: (result >= 1)]
 .} =
+  # phase0-b measurement touch
   if maxWorkers > 0:
     return maxWorkers
   return 1
```

The binary was rebuilt at `HEAD_B` because `--check-provenance` binds the binary to the live source tree; the resulting binary SHA-256 was `ca830a0125777abc8e6b5b9b72ab0c9660288fb648a4b143aaf89a3406cba8c9`. `executionIdentity` remained byte-identical to A (`verifierBuildId=e6555dc7...`, `executionEpoch=14eef6bd...`); only the source subject changed.

The B measurement used `bin/ax report --json` only. No prove was executed, and the A state root and certificate were left in place:

```text
metrics.vkd = {"verified":0,"total":18,"ratio":0.0}
runOutcome.verdict = "INCONCLUSIVE"
runOutcome.gateVerdict = "FAIL"
report exit = 1
summary.verified = 1        # persisted A state, not a VKD admission
target unit = SATISFIED / FRESH
```

The important observation is the separation: the persisted unit record still says `FRESH` and `summary.verified=1`, while VKD admission falls to `0/18` and the run verdict is `INCONCLUSIVE`/`FAIL`. The cache is therefore retained but not admitted after the source-identity change.

## 5. Result

The A/B reproduces the reported cache-recovery failure qualitatively on current `main`:

```text
A: VKD 1/18, PASS/PASS, FRESH certificate
B: VKD 0/18, INCONCLUSIVE/FAIL after a one-byte source comment change
```

The historical `2/23 → 0/23` values from the 2026-11-13 campaign are not reproduced exactly: the live scope is `18`, and this Phase 0 run proves one target (`normalizeMaxWorkers`). The exact old count must not be reused as the current denominator. The observable failure axis is unchanged: a source/subject identity change invalidates admission while the persisted certificate and state remain present.

This record is not evidence that #697 is fixed, and it does not select a D1–D5 implementation. Any recovery path, cold-state declaration, or cache-key change remains a separate decision and requires its own implementation/e2e evidence.

## 6. Artifact digests

| Artifact | SHA-256 |
|---|---|
| A report artifact digest for A (`report-A2.json`) | `c1a867f8e35827589d609672a6c2532bfb0910a21c0e621bc9c9107864d7c3c8` |
| A e2e log (`e2e-A2.log`) | `81fb9f5b2f58cd839cf188d68bb20dcfe798db3a98d8648a2db4372c72a2b251` |
| A failure observation | `e87c273ed750795fae08afd844b2a62f263b414b438d602f4a3912a32bd508df` |
| B report (`report-B.json`) | `b978cbb2a7e7f02f616e9abc6a0e87d31ef2d17f3e0907a5319121331958637b` |

The temporary B branch was deleted after measurement; `HEAD_B` remains a local commit object and the exact patch is reproduced above. The worktree was returned to `audit/697-phase0-2026-12-10`; `bin/ax --check-provenance` passed again at `HEAD_A`.