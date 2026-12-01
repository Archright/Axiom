# readiness-payload cold-event frequency -- 2026-12-01

> **Scope**: measures how often the `readiness-payload` job pays the cold-lane
> `make ci-compile` that [readiness_payload_critical_path_2026-11-29.md](readiness_payload_critical_path_2026-11-29.md)
> prices, against the break-even in
> [trust_surface_rotation_package_2026-11-29.md](trust_surface_rotation_package_2026-11-29.md) Section 4.
> **Verdict**: the threshold (>6 cold events/year) is exceeded; the 2026-11-29
> "threshold is not met today" is superseded by measured frequency, so Idea 1 is
> re-opened as evidence-justified.

## Section 1. Method

- Source: GitHub Actions API, workflow `axiom-operational-slice.yml` (id 415675102), `event=merge_group`, `created 2025-12-01..2026-12-01`.
- Runs in window: 724; all fall in 2026-11-13T01:19Z .. 2026-12-01T00:18Z (the available merge_group history is about 2.5 weeks, not a year).
- The `readiness-payload` job exists only from 2026-11-28T14:36Z onward: 656 earlier runs carry producer/static-gates/readiness-verdict but no readiness-payload job. 68 runs executed it.
- Cold classification: duration of the step `Supply verification: bin/ax provenance + run-manifest binary binding`. Restored lane = 0-2 s; cold lane = 95-114 s (it contains `make ci-compile`). A 30 s threshold separates them; the two reference jobs classify correctly (cold 114 s, warm 0 s).
- Runs that never reached the job are excluded; they are not cold events.

## Section 2. Result

68 job-present runs, 2026-11-28T14:36Z .. 2026-12-01T00:18Z (~2.4 days): **5 cold**, 63 warm.

| UTC date | cold | warm |
|---|---|---|
| 2026-11-28 | 0 | 2 |
| 2026-11-29 | 1 | 26 |
| 2026-11-30 | 4 | 34 |
| 2026-12-01 (to 00:18Z) | 0 | 1 |

Cold events (run id, UTC start, supply-step seconds):
- 46235824207 - 2026-11-29T06:58:02Z - 114
- 46529128744 - 2026-11-30T22:38:43Z - 95
- 46531137397 - 2026-11-30T22:51:13Z - 95
- 46532437244 - 2026-11-30T22:59:40Z - 95
- 46533434039 - 2026-11-30T23:05:54Z - 95

## Section 3. Break-even application

The 2026-11-29 package Section 4 fixes the rule: a rotation is justified only if it saves >600 s or removes a >600 s failure mode; for Idea 1 (~95 s on cold, ~0 warm) that means **more than 6 cold events per year** (a sustained rate above ~0.5/month).

Measured: 5 cold events in ~2.4 days, including 4 within one 27-minute src-merge burst (22:38-23:05Z on 11-30). Even if the burst is counted as one clustered episode, 2 episodes in 2.4 days is ~0.83/month, about 10/year, above the threshold; counting each run as an event is far higher. The threshold is met under both readings.

## Section 4. Consequence

Idea 1 (producer uploads `bin/ax`; `readiness-payload` restores it instead of cold-compiling, with the unchanged byte binding to `manifest.binary.sha256` plus `--check-provenance`) is evidence-justified and is implemented in the accompanying `.github/workflows/axiom-operational-slice.yml` change. The cold-lane compile is kept as a fail-closed fallback.

## Not claimed

- The 68-run window is the job's entire lifetime (~2.4 days); the per-year figure is a rate extrapolation, not a 12-month count. The claim is only that the observed rate exceeds the threshold, not a precise annual count.
- The four 11-30 22:38-23:05Z runs are consecutive speculative merge_group runs of one src change; whether each is a distinct wall-clock cost or one clustered episode is not adjudicated. The conclusion holds under both readings.
- No pre-2026-11-28 cold-event frequency is measurable: the job did not exist then.
- The modified workflow was not executed; 95-114 s is the measured supply-step duration of the existing cold lane, not a measurement of the restored artifact lane.
