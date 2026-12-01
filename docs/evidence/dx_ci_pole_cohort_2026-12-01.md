# DX CI pole cohort - 2026-12-01

Scope: measure the merge-queue critical path for code and gate PRs after the
DX/test-fast work, so the next epoch does not optimize a job that is already
off the serial path.

## Method

Sample: six code or gate PRs that landed through the merge queue on
2026-11-30 and 2026-12-01.

- `#595`, `#596`, `#597`, `#628`, `#632`, `#634`.
- `#630` and `#631` were excluded: no `merge_group` run was found in the
  500-run window, so their queue attempt could not be measured.
- Docs-only PRs were excluded. The six retained PRs changed at least one of
  `src/`, `tools/`, `tests/`, `config/`, `.github/`, `Makefile`, or
  `config.nims`.

For each PR, the measurement selected the terminal `merge_group` attempt and
read the check-runs on its head SHA. The merge group head SHA becomes the merge
commit. It also carries the post-merge push check-runs. A check-run was
therefore accepted only when `completed_at <= mergedAt`; this excludes the
post-merge push re-runs from both the wall and the per-context tail.

Required contexts and App IDs:

| Context | App ID |
|---|---:|
| `bsec-integrity` | 15368 |
| `debt-registry-gate` | 15368 |
| `generation-acceptance` | 15368 |
| `axiom-operational-slice` | 15368 |
| `publication-integrity` | 15368 |
| `readiness-verdict` | 15368 |
| `admission-check` | 5795152 |

Wall is `max(completed_at) - min(started_at)` over those seven check-runs.

## Result

The measured per-PR values are listed below. Each value is in seconds.

For PR 595 the wall was 352 seconds, the producer took 113 seconds, the payload took 185 seconds, the static gate took 129 seconds, the verdict took 7 seconds, the admission app total was 352 seconds, and its tail was 38 seconds.
For PR 596 the wall was 320 seconds, the producer took 126 seconds, the payload took 180 seconds, the static gate took 149 seconds, the verdict took 5 seconds, the admission app total was 308 seconds, and its tail was minus 12 seconds.
For PR 597 the wall was 381 seconds, the producer took 126 seconds, the payload took 168 seconds, the static gate took 136 seconds, the verdict took 11 seconds, the admission app total was 381 seconds, and its tail was 64 seconds.
For PR 628 the wall was 378 seconds, the producer took 132 seconds, the payload took 161 seconds, the static gate took 152 seconds, the verdict took 3 seconds, the admission app total was 378 seconds, and its tail was 74 seconds.
For PR 632 the wall was 394 seconds, the producer took 111 seconds, the payload took 179 seconds, the static gate took 129 seconds, the verdict took 5 seconds, the admission app total was 394 seconds, and its tail was 92 seconds.
For PR 634 the wall was 348 seconds, the producer took 129 seconds, the payload took 186 seconds, the static gate took 135 seconds, the verdict took 7 seconds, the admission app total was 337 seconds, and its tail was minus 11 seconds.

Across the six samples the wall ranged from 320 to 394 seconds with a median of 365 seconds.

The repo-controlled slice span, producer start to verdict end, was 299-326s.
The admission App adds 0-92s of detection/publish latency after the slice.

## Findings

1. `readiness-payload` is the only repo-controlled pole. It is 161-186s and
   starts only after the 111-132s producer finishes. Producer -> payload ->
   verdict is the serial chain; payload is roughly 57 percent of the slice
   span.
2. `static-gates` is 129-152s but is a parallel sibling of the producer. It is
   absorbed by the payload lane in every sample, so shrinking it alone cannot
   move the wall.
3. The readiness verdict step takes 3 to 11 seconds.
   It is a join step and not a compute job, so it is not a useful optimization target.
4. The required `admission-check` context is an App waiter and publisher.
   It is not a five minute compute job.
   Its lifetime starts at queue entry and ends after the required set.
   Its post-verdict tail is 0 to 92 seconds.
   The Actions job named `admission-check` is a different context.
   That job is not the required one.
5. Therefore the last substantive check is `readiness-verdict` in 6/6 samples.
   `admission-check` is the last check-run in 4/6 samples only because of its
   polling/publish tail.

## Measurement correction

A first pass read the same head-SHA check-runs without the
`completed_at <= mergedAt` filter. It picked the post-merge `push` runs and
reported walls of 629-733s with `readiness-verdict` last in 6/6. That result is
rejected. The corrected sample above is the merge-group attempt only. The
difference is about 300s and is exactly the post-merge re-run, not queue time.

## Decision

No workflow change is made by this record. The next epoch candidate is to split
the `readiness-payload` work into parallel cargo and Nim-test lanes, after
measuring the internal split. `axiom-operational-slice.yml` is a frozen
trustSurface; that change needs architect approval and a coherent-generation
cutover. The admission App tail is outside this repository's workflow and would
need its owner to change the polling interval.

## Reproduction

The candidate list and required App IDs came from a local measurement script.
The essential query is the compare and check-runs API on the merge-group head
SHA, with the merge instant as the cutoff. The raw result was retained on the
measurement host.
