# Publication-integrity critical path: env-tail extraction is not warranted (#421)

> **Status**: Decision record (NOT an ADR — no execution-boundary change is adopted).
> **Date**: 2026-11-30. **Authority**: measured on live `merge_group` runs, read-only via `gh`.
> **Class**: PRODUCT documentation (`docs/spec/**`). Records a measurement conclusion; it
> changes no workflow, evaluator, or trust surface.
> **Supersedes**: the "~83 s environment construction in the serial tail" premise in issue
> #421 and ADR-0052 draft. The premise was measured on a **pre-`85550955` 3-shard generation**
> and is **refuted on current main**.

## Decision

**Do not implement the #421 env-tail extraction (ADR-0052) on current main.** The serial tail
it targets is now **~44–57 s total** (median 51.6 s), of which environment construction is only
**~27 s**; the workflow wall (**266–332 s**) is dominated by the **worst `license-scan-shard`**
(**202–249 s**). Extracting the tail's env cost can recover at most ~27 s — not the "≥60 s"
the decision needs — and would not move the wall meaningfully.

The measured bottleneck is **shard-partition imbalance** (worst−best ≈ **50–105 s**, avg
78.2 s), which #421 explicitly declared **UNKNOWN / out of scope** pending a per-shard
measurement. That remains the only worthwhile optimization axis, and it needs its own
measurement, not this slice.

## Measurement (n = 5 successful `merge_group` runs on current main, 2026-11-29..30)

Runs: `46345948938`, `46342968214`, `46341290927`, `46292393092`, `46287428491`
(all `conclusion: success`; terminal attempt only; canonical wall = `max(completed_at) −
min(started_at)` per `docs/spec/ci_critical_path_metric.md` §2.1).

| run | worst shard | best shard | imbalance | `license-scan` | `publication-integrity` | serial tail |
|---|---|---|---|---|---|---|
| 46345948938 | 249 s | 144 s | 105 s | 17 s | 27 s | **44 s** |
| 46342968214 | 202 s | 152 s | 50 s | 25 s | 32 s | **57 s** |
| 46341290927 | 225 s | 146 s | 79 s | 16 s | 36 s | **52 s** |
| 46292393092 | 214 s | 151 s | 63 s | 19 s | 35 s | **54 s** |
| 46287428491 | 242 s | 148 s | 94 s | 17 s | 34 s | **51 s** |
| **median** | **226 s** | ~148 s | **78 s** | ~17 s | ~34 s | **~52 s** |

Workflow wall for these runs: **297 / 266 / 282 / 273 / 332 s** — i.e. the wall tracks the worst
shard (+ ~1 serial tail), not the tail.

### Step-level decomposition (run `46345948938`, finished `publication-integrity`)

`license-scan` (17 s): Set up 1 · checkout 3 · download shard scans 1 · merge 0 ·
**setup-axiom-toolchain 6** · adjudicate 2 · upload 2 · post 0.

`publication-integrity` (27 s): Set up 2 · checkout 6 · download reports 1 · download SBOM 1 ·
**setup-axiom-toolchain 12** · verdict 3 · summary 0 · upload 1 · post 0.

Environment construction in the tail = **6 + 12 = 18 s** (toolchain; the libpcre3 payload is
already the fast tier-1 extraction path, commit `85550955`, `.github/actions/setup-axiom-toolchain/action.yml:868-893`)
plus ~9 s of tail checkouts. `actions/checkout` in a warm job is 3–6 s. The A-layer toolchain
restore is the ~6–12 s composite cost. There is no 83 s to reclaim.

## Why the issue figure (83 s) was real but is now void

Issue #421 measured, 2026-11-23 on merge-group `40c282ea` / 3 shards, an apt-based `libpcre3`
install at 23.7 s + 30.1 s across the two tail jobs, contributing to ~83 s of env construction.
Since then:
- `85550955` (2026-11-24) makes the **pinned-asset extraction the first path** (~0.2 s), apt only
  a fallback (`action.yml:868-893`) — the two 23–30 s apt installs are gone.
- shard widening to 5 (`d1c29209`) rebalanced the shard work.
So the historical 83 s is neither present nor reachable on current main (tail env now ~18–27 s).

## What IS the bottleneck (recommendation for a future issue)

Shard imbalance: the greedy-by-bytes partition produces a worst shard 50–105 s above the
fastest (avg 78 s), and that worst shard **is** the wall. A per-shard scan-cost measurement
(not byte size) is the prerequisite for any rebalance, and it is the only axis with headroom
larger than the tail. This record does **not** adopt that work; it records that it is the real
target and that the tail slice is not worth an epoch/break-glass crossing.

## Constraints honored

- No workflow, evaluator, policy, or trust-surface change: this is a `docs/spec` decision record.
- `publication-integrity.yml` / `setup-axiom-toolchain/action.yml` (trustSurface) are untouched;
  no `TRUST_SURFACE_MODIFIED`, no break-glass consumed, no epoch.
- The #417 ScanCode hash-pinning defect is separate and independent of this conclusion.

## Re-open condition

Revisit the tail only if a future measurement shows the **serial tail env construction rising
above ~60 s again** (e.g. a regression re-introducing a slow apt path, or a job-graph change
that re-serializes env builds), or if the worst-shard/best-shard imbalance is fixed and the tail
becomes the new critical path. Until then: not warranted.
