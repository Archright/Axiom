# #600 — `license-scan` shard rebalance: fixed-cost (`size + C`) LPT weight

> **Status**: Design record (research/design only). Adopts no execution-boundary change, edits no
> workflow, policy, or evaluator. It proposes one weighting and the exact minimal diff for a future
> change that must land through the break-glass lane.
>
> **Lane note (2026-12-10, #1184)**: this record predates ADR-0054.
> `.github/workflows/publication-integrity.yml` is a plain App-manifest path,
> so a future change confined to it now produces only `mismatch:<path>` and
> lands through the normal merge queue, not the break-glass lane. A change that
> also touches `config/trusted_writer_set.json` protected fields or the TWS
> producer pins would still hard-fail and use the human-root lane.
> **Date**: 2026-11-30. **Issue**: #600 (`perf(publication-integrity): license-scan shard imbalance`).
> **Complements**: #421 (`docs/spec/publication_integrity_env_tail_measurement_2026-11-30.md`).
> **Measurement inputs**: the issue's n=3 run table, plus the per-shard `shard_files.txt` /
> `scancode_shard.json` artifacts of run `46355785490` (tree `e80f2094`) and the job timings of
> `46355785490` / `46355008916` / `46351098233`, read READ-ONLY via `gh`.

---

## 0. Bottom line

The **only verified deterministic defect** in the partition is a **file-count surplus on one shard**
(byte-LPT leaves 75 extra files on a single leg). Every per-shard byte total is balanced to within a
few bytes. The wall-clock spread (52–86 s) is dominated by **run-to-run infrastructure variance** that a
partition weight cannot touch; the deterministic component a weight *can* fix is small.

**Recommended weighting: `weight = byte_size + C` with `C = 16384` (16 KiB).** It is a one-line change
to the single LPT `awk` (workflow line 273), keeps the input sort and the printed path unchanged, stays
deterministic, and leaves the scanned file set a bijection of the current set (completeness unaffected).
It is the smallest change that removes the file-count surplus without discarding byte size (which
`sqrt`/`cap` do not fix, and `log` over-flattens). Expected gain: **~0–30 s on the tail, not the full
52–86 s**, because host noise remains. See §3 for the honest bound and §6 for the gating open question.

---

## 1. Verified facts

### 1.1 The single LPT site and the (set-only) merge site

The 5-way partition runs at **exactly one place**, `.github/workflows/publication-integrity.yml`
`license-scan-shards` → `[scan]` step:

- `:269` `git ls-tree -r -l HEAD`
- `:270-271` fail-closed 5-field/unquoted guard + ScanCode `ignores_VCS` basename filter, printing
  `$4 $5` (size, path)
- `:272` `LC_ALL=C sort -k1,1rn -k2,2` (size desc, path asc)
- `:273` **the LPT weight** — the only line that contains the partition:
  ```awk
  awk -v s="$SHARD" -v n=5 'BEGIN{for(i=0;i<n;i++)w[i]=0} {m=0;for(i=1;i<n;i++)if(w[i]<w[m])m=i;w[m]+=$1;if(m==s)print $2}'
  ```
  `$1` = `ls-tree -l` byte size. `w[m] += $1` is the "weight is bytes only" defect.
- `:274` sort of the per-shard file list.

The merge job `license-scan` re-derives the **expected scannable set** — *not* a partition — at
`:415-418`:

```awk
git ls-tree -r -l HEAD \
  | awk 'NF != 5 || $5 ~ /"/ {...exit 1}
         tolower($5) !~ /(...)/ {print $5}' \
  | LC_ALL=C sort > "$RUNNER_TEMP/expected_set.txt"
```

**Correction to the issue framing.** The merge site shares only the *filter* (fatal guard + VCS
regex) with the shard site — it prints `$5` (all scannable paths) and performs **no LPT and no
per-shard assignment**. It is therefore **weight-invariant**: it does not matter how the set is
partitioned, only that the union of the shard reports equals the full expected set. The `w[m]+=$1`
partition appears exactly once (`:273`). The operational constraint is:

> The **filter** at `:270-271` and `:416-417` must stay byte-identical (both print the same scannable
> set). The **weight** at `:273` is a single-site edit and cannot break completeness, because the
> partition is a bijection over the same set.

### 1.2 The measured imbalance (issue n=3, `merge_group`, 2026-11-30)

| run | shard0 | shard1 | shard2 | shard3 | shard4 | imbalance (max−min) |
|---|---|---|---|---|---|---|
| 46355785490 | **230** | **237** | 170 | 151 | 208 | **86 s** |
| 46355008916 | **222** | 153 | 174 | 152 | 150 | **72 s** |
| 46351098233 | 157 | 160 | 172 | 154 | **206** | **52 s** |

Floor ≈ 150 s; spread is stable but the *identity* of the slowest shard moves between runs.

### 1.3 The partition is byte-perfect — and the content is nearly identical per shard index

From the artifacts of `46355785490` (tree `e80f2094`), replicating the exact `sort -k1,1rn -k2,2`
byte-LPT over the real `shard_files.txt` sets:

| shard | files | bytes (MiB) | `nim` MiB | `json` MiB | `md` MiB | wall (s) |
|---|---|---|---|---|---|---|
| 0 | 1368 | 17.95 | 4.30 | 8.65 | 3.35 | 230 |
| 1 | 1368 | 17.95 | 4.40 | 7.10 | 2.62 | 237 |
| 2 | 1369 | 17.95 | 4.81 | 8.18 | 2.76 | 170 |
| 3 | 1369 | 17.95 | 4.10 | 9.38 | 3.09 | 151 |
| 4 | **1443** | 17.95 | 4.61 | 8.99 | 3.27 | 208 |

Byte imbalance **≈ 0 MiB**. The one structural asymmetry is **file count**: shard 4 carries **+75
files** (`1443` vs ~`1368`) while carrying the *same* bytes.

Crucially, the *composition* (MiB by extension, and source-file count) is near-identical **for the
same shard index across the three runs**, yet wall swings up to 84 s:

| shard index | run A wall | run B wall | run C wall | composition (src/json/doc MiB) across A/B/C |
|---|---|---|---|---|
| 4 | 208 | 150 | 206 | `(5.03/9.29/3.55) ≈ (4.99/9.25/3.62) ≈ (5.00/9.26/3.62)` |
| 1 | 237 | 153 | 160 | `(4.66/7.81/4.64) ≈ (4.72/7.78/4.60) ≈ (4.67/7.79/4.63)` |

Because the shard still holds essentially the same tree slice on each run but finishes 50–84 s apart,
the variance is **not attributable to the partition**; it is host/co-tenant infrastructure. (This
settles the confound raised in the issue's own comments: the three runs are different trees, but at a
fixed shard index they assign near-identical content, so the swing is genuinely infra, not content.)

**Consequence for weighting.** A reweight can fix the deterministic term (the +75 file surplus) and
nothing else. It cannot remove host noise.

---

## 2. Recommended weighting: `weight = size + C`, `C = 16384`

### 2.1 Rationale

ScanCode cost per file is approximately `a + b·bytes` (a fixed per-file open/read/tokenize/emit cost
`a`, plus a per-byte tokenization `b`). Dividing by `b` gives an equivalent byte weight
`size + a/b = size + C`. The current weight is `size` (i.e. `C = 0`), ignoring `a`.

Because total bytes are already balanced, `C`'s role is to price the *per-file fixed cost* that byte-LPT
ignores. `C ≈ mean file size` (mean = 94,113,243 B / 6,917 ≈ **13.6 KiB**) makes the LPT treat one
"average file" as the balancing unit, collapsing the file-count spread while leaving large blobs
(4.8 MiB max) still dominated by their byte term. `C` must stay **≪ the largest blob** (16 KiB is
0.3 % of 4.8 MiB) so big sources still spread by size.

Tested alternatives (same tree `e80f2094`, same sort/filter), file-count spread:

| weight | file-count spread | byte spread | verdict |
|---|---|---|---|
| `size` (current) | **75** | 2 B | the defect |
| `sqrt(size)` | 75 | — | **no effect** (monotonic, same count skew) |
| `min(size, 64 KiB)` / `min(size,16 KiB)` | 75 | 4.2 MiB | **no effect** on count; discards large-file signal |
| `log2(size)` / `log10(size)` | 1 | — | flattens count but discards size entirely → risks piling large files on one shard |
| `size + 2 KiB` … `size + 32 KiB` | **1–2** | 2–32 KiB | removes count skew, preserves byte ordering |
| **`size + 16 KiB` (recommended)** | **2** | 16,385 B (0.09 %) | count skew gone, byte balance intact |

Only the **fixed-cost** family removes the count surplus; `sqrt`/`cap` are strictly worse than the
status quo (they keep the skew), and `log` over-flattens (a 4.8 MiB generated JSON would weigh the
same as a 100-byte file). `size + C` is the only option that is both effective and safe.

### 2.2 Exact change (one site, one line)

**Shard site `:273`** — add `-v C=16384` and `+C`:

```awk
awk -v s="$SHARD" -v n=5 -v C=16384 'BEGIN{for(i=0;i<n;i++)w[i]=0} {m=0;for(i=1;i<n;i++)if(w[i]<w[m])m=i;w[m]+=$1+C;if(m==s)print $2}'
```

Nothing else changes: the `:272` sort key, the `:270-271` filter, and the printed `$2` are untouched.
`C` is an integer constant, so all arithmetic stays exact-integer (sums ≤ ~1.1e8 ≪ 2^53, identical in
mawk/gawk on `ubuntu-24.04`).

**Merge site `:415-418`** — **unchanged.** It prints `$5` (the set) and does no LPT; its filter stays
identical to `:270-271`. Because the partition is a bijection, `union(shard_files) == expected_set`
holds for any `C`.

### 2.3 Determinism

- Input order is fixed by `:272` (`sort -k1,1rn -k2,2` = size desc, path asc) and is **unchanged**.
- LPT tie-break is unchanged: `if(w[i]<w[m])m=i` picks the lowest-index shard on ties.
- Adding a constant `C` shifts every accumulator equally; it does not change the deterministic choice
  for a given tree. Same tree + same `C` ⇒ identical `shard_files.txt` per shard, run to run.
- Per-shard self-check `:305` (`comm shard_files.txt report_paths.txt`) and the merge completeness
  check `:419` remain valid: they test membership, not weight.

### 2.4 Same file set — worked before/after (tree `e80f2094`, 6,917 scannable files, 89.75 MiB)

| shard | files BEFORE (`C=0`) | files AFTER (`C=16384`) | bytes BEFORE | bytes AFTER |
|---|---|---|---|---|
| 0 | 1368 | 1382 | 18,822,649 | 18,832,480 |
| 1 | 1368 | 1383 | 18,822,649 | 18,832,478 |
| 2 | 1369 | 1384 | 18,822,649 | 18,816,095 |
| 3 | 1369 | 1384 | 18,822,649 | 18,816,095 |
| 4 | **1443** | 1384 | 18,822,647 | 18,816,095 |
| **count spread** | **75** | **2** | | |
| **byte spread** | 2 B | 16,385 B | | |

- Union before == union after == the full 6,917-file set (bijection; **zero files gained or lost**).
- 6,764 files change shard; net file-count delta per shard = `{0:+14, 1:+15, 2:+15, 3:+15, 4:−59}` — the
  +75 surplus on shard 4 is redistributed.
- The 5 largest blobs (`type_registry_metadata.json` 4.88 MiB, `seed_symbol_graph.json` 3.90 MiB, …)
  **stay on their current shards**, so large-file load is not concentrated.

---

## 3. Expected wall-time reduction (honest bound)

The measured spread decomposes into a deterministic term and an infra term.

- **Deterministic term that this change removes:** the +75 file surplus. If ScanCode's per-file fixed
  cost is ~0.2–0.4 s, that surplus is worth ~15–30 s **on whichever shard carries it**. Because the
  surplus moves every run and the slowest shard is set by host noise, the realized saving appears only
  in runs where the surplus shard is also the tail — roughly one run in five.
- **Infra term that this change cannot touch:** the same shard index finishing 50–84 s apart on
  near-identical content (§1.3). This is the dominant term.

**Therefore: expected tail improvement ≈ 10–30 s on affected runs; expected *median* imbalance
reduction ≈ 0 (inside the noise band). The issue's "< 30 s median imbalance" acceptance is NOT
reachable by partition math alone** while an 84 s infra swing exists. A reweight is worth doing as a
*correctness* fix to the partition (it removes a real, explainable skew), not as a wall-clock win.

### How to measure post-land (Class B: speed)

1. **Same-tree A/B first (the gating experiment).** Two `workflow_dispatch` runs of
   `publication-integrity` on the same SHA (§6 Q1). It has never been done; it separates infra noise
   from content cost before any credit is claimed.
2. **Metric.** Per shard, `[scan]` step duration (`started_at`/`completed_at` of the `[scan]` step, not
   whole-job). Derive `max−min` per run. Compare the **distribution** of the 5 shards' file counts (new
   spread ≤ 2) and the `[scan]` spread, before vs after, over n≥3 `merge_group` runs.
3. **Hard correctness gate (unchanged from #600).** The merged `scancode.json` must be **byte-identical**
   for the same tree before/after (the split is a scheduling detail). Record the before/after report
   hashes and run ids in `docs/evidence/`.
4. **Determinism gate.** Two dispatches on the same SHA produce identical per-shard `shard_files.txt`.

Do not claim a win from green checks alone; claim it only from the observed `[scan]` spread (AGENTS.md
§2.2 / `merge_group_critical_path_2026-11-27.md` §0, Class B).

---

## 4. Landing class

`.github/workflows/publication-integrity.yml` is **App-17 + surface-38** (verified):

- `config/policy/trust_surface_manifest.json` (`paths`, **17** entries) → `.github/workflows/publication-integrity.yml` present.
- `config/policy/merge_admission.json` (`trustSurface`, **38** entries) → `.github/workflows/publication-integrity.yml` present.
- `config/repository_surface.json`: first-match resolves the path to **CONTROLLED** (exact-path carve-out
  v95/v108), not FROZEN — but the App trust-surface deny + MUST-T2 still bind.

**Landing lane: break-glass / MUST-T2 architect merge** (`docs/agents/rules_workflow.md` MUST‑T1/T2,
`docs/spec/repository_surface_contract.md`). The agent must not self-bypass. Because the LPT weight
lives **only** in the workflow, the wiring is unavoidably a break-glass edit.

### Can a surface-38 helper carry part of it on the queue lane?

- A **data-only** cost file under `compliance/policy/` (e.g. `compliance/policy/license-scan-weights.yml`)
  is **PRODUCT / default** under `config/repository_surface.json` (it is **not** `config/policy/**`, so it
  is neither FROZEN nor a surface-38 path unless separately added). On its own it can land on the queue
  lane — **but it is inert** until the workflow reads it, which is the break-glass edit.
- A `tools/ci/**` helper (e.g. a Nim splitter with offline golden tests) is likewise PRODUCT and
  unit-testable on the queue lane, but the workflow must still call it → break-glass.

**Net:** the *first* change is break-glass regardless. The value of a committed `C` file is **future
tuning**: if the first break-glass wires `-v C="$(cat compliance/policy/license-scan-weights.yml …)"`,
then later `C` adjustments are **data-only edits on the queue lane** with no workflow change. If the
architect prefers the absolute smallest surface, keep `C` inline in the workflow (one break-glass, no
new file). Recommend the **inline constant now**, externalize to a policy file only if `C` needs
re-tuning after the same-tree A/B.

---

## 5. Risks and mitigations

| Risk | Likelihood | Mitigation |
|---|---|---|
| A run over-loads one shard (weight bug / bad `C`) | Low | `C=16 KiB ≪ 4.8 MiB` largest blob, so size still dominates; byte spread stays 0.09 %. Guard: after change, assert per-shard byte spread < 1 % and count spread ≤ 2 in a dispatch before landing. |
| A tree change invalidates the tuned `C` | Low | `C` is a structural constant (≈ mean file size), not fit to a specific tree; it degrades gracefully (any `C` in 2–32 KiB gives count spread 1–2). If externalized, a drift check compares `C` to `mean(size)` and warns. |
| Determinism regression (locale/float) | Very low | `C` is an integer added to integer byte sizes; input sort and tie-break untouched. Verify via two same-SHA dispatches. |
| Completeness "breaks" because the merge site differs | None | Merge site `:415-418` is set-only and weight-invariant; keep its filter identical to `:270-271`. |
| Over-claiming a wall-clock win | Medium | §3: report the `[scan]` spread and same-tree A/B, never "green checks". |
| awk portability (mawk double precision) | Negligible | Accumulators ≤ ~1.1e8 ≪ 2^53; note in a `*_quirks.md` if touched (AGENTS.md §0.5). |

---

## 6. Open questions for the architect

1. **Same-tree A/B (blocking the *credit*, not the change).** No same-SHA repeated publication run
   exists. Run two `workflow_dispatch` runs on one SHA to measure infra noise directly. If the same-tree
   per-shard swing is already ≥ ~50 s, the `<30 s median imbalance` target is unreachable by partition
   math and the reweight is a correctness fix only — is that still desired on the break-glass lane?
2. **Batch the break-glass window.** #417 (ScanCode lock), #421 (deferred env tail), and #600 all touch
   this workflow; landing them in one architect-approved window avoids three crossings.
3. **`C` placement.** Inline constant (smallest surface) vs `compliance/policy/license-scan-weights.yml`
   (future queue-lane tuning, at the cost of one new path and a `C`/mean-size drift guard). Recommendation:
   inline now, externalize only if the A/B shows `C` needs retuning.
4. **Does the architect want the file-count balance at all**, given the measured infra ceiling? If the
   honest answer is "the tail is infra, not partition," the correct disposition may be to defer #600
   (as the issue's own latest comment tentatively did) and pursue runner isolation instead — this design
   does not decide that; it only gives the minimal correct partition fix if the partition is to be fixed.
