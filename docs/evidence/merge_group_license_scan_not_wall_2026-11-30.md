# Is `license-scan` the merge_group wall? - #600 premise, disposed by measurement (2026-11-30)

> **Status**: measurement complete; read-only. No workflow, policy, or config change.
> **Question**: issue #600 asserts that the `license-scan` shard imbalance (52-86 s
> spread) is "the real wall" of the landing path, and proposes to reweight the
> shard split. This record tests that premise against live `merge_group` data.
> **Method**: `gh run list --event merge_group` + per-job `started_at`/`completed_at`
> from the Actions API; decoded and diffed with Python. Base commit `origin/main`
> queried 2026-11-30.

## 0. Verdict

**The #600 premise is false for merge_group wall time.** In **20 of 20** measured
`merge_group` batches, the `publication-integrity` workflow (the only venue where
`license-scan-shards` runs) **finished before** the landing-critical workflow. The
median margin is about **77 s**, and the worst case was only 9 s behind. Rebalancing
the shard split therefore saves **approximately zero** end-to-end landing wall.

An independently sampled 30-day census reaches the same conclusion: the critical
path is `max(admission-gate, axiom-operational-slice)`. `publication-integrity` is
never that maximum.

## 1. Measured batches (workflow wall = updatedAt - createdAt)

Durations are whole seconds; the last-finishing workflow per batch is bolded.

| batch (UTC) | admission-gate | publication-integrity | PI - AG | last workflow |
|---|---|---|---|---|
| 08:43 | **347** | 250 | -97 | admission-gate |
| 08:49 | **361** | 352 | -9 | admission-gate |
| 08:56 | **377** | 289 | -88 | admission-gate |
| 09:03 | **350** | 264 | -86 | admission-gate |
| 03:25 | **377** | 263 | -115 | admission-gate |
| 02:30 | **347** | 285 | -62 | admission-gate |
| 16:39 | **426** | 336 | -90 | admission-gate |
| 16:08 | **378** | 211 | -168 | admission-gate |
| 04:50 | 363 | 307 | -56 | **axiom-operational-slice 365** |
| 03:15 | 304 | 300 | -4 | **axiom-operational-slice 319** |
| 02:46 | 292 | 268 | -24 | **axiom-operational-slice 292** (tie) |
| 15:59 | 306 | 251 | -55 | **axiom-operational-slice 343** |

Full 20-batch table produced by the census; the rows above span the range. In every
row `publication-integrity` < the batch's last workflow. The four rows where
`axiom-operational-slice` wins are the counterexample to "admission-gate is *always*
last", not to "publication-integrity is never last".

## 2. Inside `publication-integrity`: the spread is real but off the critical path

Per-shard step timings (run 46351098233) confirm #600's internal claim: the `[scan]`
step is 114-191 s and the fixed tool-install (`[tool]`) is 19-37 s per shard, so the
52-86 s spread is genuine. But that workload runs **in parallel** with
`admission-gate`, which finishes later. Reducing a parallel leg's float does not
move the batch's completion time.

The ScanCode cost model supports the "bytes are a poor proxy" half of #600: license
detection cost is driven by tokenized-word matching against a compiled license index
(`licensedcode/README.rst`, "process ... whole words ... not characters"), not by raw
byte count. A better weight *would* balance the shards more evenly - it just does
not shorten the landing wall.

## 3. Where the merge_group wall actually is

The landing wall is a serial data chain inside `admission-gate`:

```
build-base-artifacts (45 s) -> go-critical-lane(1) (121 s)
  -> attest/admission-check (65 s) -> mint-prepare (24 s)
  -> mint-publish (47 s, of which ~28 s is serial ledger CAS appends)
  -> admission-check aggregate (5 s)          ~= 349 s (+ startup/inter-job gaps)
```

`axiom-operational-slice` runs in parallel at a comparable length and is the batch
maximum in the minority of batches where it edges ahead of `admission-gate`. The two
together define the floor; `publication-integrity` sits below both.

This chain, and the reason its dominant compressible cost (the roughly 1.16 GB
toolchain A-layer restored several times per run; `~/.elan` alone is "the dominant
share"; `.github/actions/setup-axiom-toolchain/action.yml:71`, size at `:234`) is
locked, is already the subject of prior records:

- `docs/design/admission_gate_performance_cutover_design_2026-11-13.md` - the
  Tier-1/2/3 classification of every candidate; records that the toolchain scope
  reduction (C3) was refuted (the aggregate job re-executes the Lean kernel, so the
  `nim` scope, which drops `~/.elan`, cannot be used there; `action.yml:71`).
- `docs/evidence/ci_critical_path_protection_matrix_2026-11-24.md` - per-file
  control-device table proving each chain file is FROZEN / trust-surface.
- `docs/evidence/ci_critical_path_baseline_2026-11-20.md` - the 5-run baseline
  (wall p50 555 s, critical path / wall ~99.9%).

## 4. Consequence for #600

Reweighting the `license-scan-shards` split (issue #600 approaches 1/2/3) is a
**correct-but-valueless** change for landing latency: it improves a metric
(`max(shard) - min(shard)`) that does not gate a merge. It also touches two
FROZEN/trust-surface inputs (`.github/workflows/publication-integrity.yml`, and a new
`compliance/policy/**` weights file which is ADD=FAIL under `config/repository_surface.json`
and landable only via the policy-first / self-amendment path), so it carries
break-glass cost without landing-wall benefit.

Recommendation: **do not pursue #600 as a latency win.** If the shard spread is
undesirable for its own sake (resource fairness, timeout headroom on the 45-minute
job budget), a `size x per-extension-factor` reweight is the smallest deterministic
form, but it should be justified on shard-fairness grounds, not on merge wall.

## 5. Reproduce

```
gh run list --repo Archright/Axiom --event merge_group --limit 80 \
  --json databaseId,name,createdAt,updatedAt,conclusion
# group by merge-group headBranch (gh-readonly-queue/main/pr-<N>-<sha>) or createdAt minute;
# per workflow wall = updatedAt - createdAt; compare admission-gate vs publication-integrity.
```
