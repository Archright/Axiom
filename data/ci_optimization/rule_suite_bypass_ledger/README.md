# Ruleset bypass ledger

The permanent record of every GitHub ruleset bypass landing on `refs/heads/main`,
plus the tool that maintains it.

## Why this directory exists

GitHub exposes ruleset bypass landings only through
`GET /repos/{owner}/{repo}/rulesets/rule-suites`, and that endpoint accepts
`time_period` values `hour`, `day`, `week`, and `month`. There is no `all`
option and no pagination back beyond the window. The official docs define the
enum and the shorter durations but do **not** define `month` as exactly 30 days.

That makes the bypass surface a **rolling window of at most `month`**:

- a landing is observable through the API for the platform's `month` window;
- after that the platform discards it;
- nothing in the repository can reconstruct it.

The operational capture limit is **21 days**, not 30: it leaves margin for a
short month and for schedule delay. Official reference:
<https://docs.github.com/en/rest/repos/rule-suites>.

So the API is a *feed*, not a *source of truth*. The ledger is the source of
truth. A bypass landing that is not copied into `ledger.jsonl` while it is still
inside the window is **destroyed** — not archived, not recoverable, gone.

This is the reason the directory is dated evidence *and* a live append target,
rather than a one-off report.

## Files

| Path | Role |
|---|---|
| `ledger.jsonl` | The ledger. One canonical JSON object per line. Append-only in effect: entries are immutable once written. |
| `raw/bypass_refs_heads_main.json` | The API row array the current entries were derived from: the response bytes for a single page, or the ordered union of page arrays when the `month` window exceeds `per_page`. Kept so the ledger can be re-derived and audited without re-querying a window that may have rolled. |
| `capture_manifest.json` | The capture watermark: `captured_at`, feed parameters, raw/ledger SHA-256 and row counts, and the recorded symmetric diff. Consumed by `make check-bypass-ledger`. |
| `tools/ci/rule_suite_bypass_ledger.nim` | Merge (`collect -> ledger`), assert (`ledger -> verdict`), and capture-check (`manifest + raw + ledger -> verdict`) tool. |
| `tests/unit/test_rule_suite_bypass_ledger.nim` | Unit tests over the pure core, including the freshness and capture-manifest boundaries. |

## Canonical record shape

Schema tag: `axiom.rule-suite-bypass-ledger.v1`.

Exactly ten fields, in exactly this order — this order *is* the byte identity of
a line, and therefore the git diff:

```
id, actor_id, actor_name, before_sha, after_sha, ref, repository_id,
repository_name, pushed_at, result
```

`id`, `actor_id`, `repository_id` are integers; the rest are strings.

API fields outside this set (notably `evaluation_result`) are **dropped, not
guessed**. Dropping is what makes a re-fetch of unchanged data a no-op diff; if
extra fields were carried, every upstream API addition would churn the ledger.
The drop rule applies to the API feed at `merge` time. The ledger decoder
(`parseJsonl`) enforces this exact ten-field set: a line missing or mistyping
a field, or carrying an extra field, fails the whole file with exit `2` — a
ledger with one non-canonical line is not "mostly right."

Entries are sorted by `(absolute pushed_at instant, id)`. The instant is parsed
arithmetically from the `±HH:MM` offset rather than through `std/times`, because
`times.parse` is a side effect and would put the timezone database on the
determinism path. `id` breaks ties, so the order is total and re-derivation from
the same inputs always produces the identical byte sequence.

## Merge semantics

`merge` is a set union keyed on the immutable `id`:

- **absent in ledger** → appended.
- **present, identical bytes** → no-op (ordinary re-run; idempotent).
- **present, different bytes** → **exit 2, ledger not written.** A bypass record
  cannot legitimately change after creation, so two bodies for one `id` mean the
  input is corrupt. The tool refuses to pick a winner.
- **empty result** → **exit 2, ledger not written.** An empty ledger is
  indistinguishable from a failed fetch, so writing one would erase the record
  while looking successful.

## Assert semantics

Exit codes: `0` = no finding, `1` = finding, `2` = usage/config/parse error.
A finding is a finding regardless of which check raised it: a direct push, an
elevation-window match, staleness, and a future-dated row all exit `1`.

Three checks, and the distinction between *not run* and *clean* is the whole point:

- **Direct-push detection** compares each `after_sha` against a caller-supplied
  first-parent commit set. Without `--first-parent` the check reports `UNKNOWN`
  and never `0 findings`. It is not fetched internally: `tools/ci/git_access_scan.sh`
  clause 1 forbids unbounded history walks under the depth-1 CI path. An empty
  first-parent file is an error, not a pass. The check is a proxy, not proof: an
  `after_sha` that remains on the first-parent chain is in the set and is not
  flagged. A ledger row missing or carrying a non-string `after_sha` is not a
  canonical ledger entry: the ledger parse fails closed (exit `2`) rather than
  skipping the row.
- **Elevation windows** match `pushed_at` against caller-supplied
  `{"windows":[{"label","start","end"}]}`, inclusive at both ends. Without
  `--windows` the check reports `UNKNOWN`. A row **inside** a supplied window
  is a finding (exit `1`); the check is not an allowlist. An empty
  `{"windows":[]}` is an input error (exit `2`), symmetric with an empty
  first-parent set: a supplied document must declare at least one interval.
  Record the window count: a zero-match result over a non-empty set is
  performed, but it is not authorization coverage.
- **Freshness** compares the newest recorded `pushed_at` against a
  caller-supplied age limit (`--max-age-days N`) and clock (`--now`). Without
  `--max-age-days` the check reports `UNKNOWN`, never `FRESH`. `--now` takes
  the ledger's `YYYY-MM-DDTHH:MM:SS±HH:MM` shape; a trailing RFC 3339 `Z`/`z`
  is accepted as `+00:00`.

All `UNKNOWN` lines are printed unconditionally. A check that did not run must
never be readable as a check that passed. Exit `0` means no finding among the
checks that ran; it is not a statement that all three checks were performed.
Read the three statuses, not only the exit code.

`--json` emits the same report as a machine-readable projection of the same
struct, so the text and JSON renderers cannot disagree. `freshness`,
`freshnessCheck`, `freshnessAgeDays`, `freshnessMaxAgeDays`,
`freshnessJudgedAtEpoch` and `finding` sit alongside the two existing checks.

### Freshness verdicts

| Verdict | Condition | Exit |
|---|---|---|
| `UNKNOWN` | no `--max-age-days` supplied, or the ledger has no parsable rows | 0 |
| `FRESH` | `floor((now - newest_pushed_at) / 86400) <= N` | 0 |
| `STALE` | age in whole days `> N` | 1 |
| `FUTURE` | newest `pushed_at` is later than `--now` | 1 |

The limit is **inclusive**: a row exactly `N` days old is `FRESH`. Age is
whole days, so a sub-day overshoot of the `N`-day boundary is still `FRESH` —
the discriminating boundary is `N` inclusive / `N+1` exclusive.

`FUTURE` is its own verdict rather than a negative age. A negative age
trivially satisfies `age <= N`, so folding it into `FRESH` would let a
hand-edited or clock-skewed row attest freshness indefinitely. It is a finding
because neither freshness nor staleness can be attested from a record whose
clock disagrees with ours. Decide it, do not skip it.

An empty ledger is `UNKNOWN`, not `STALE`: there is no age to measure, and
`STALE` would invent a measurement. (`merge` already refuses to write an empty
ledger; this is the read side declining to guess.)

## Collecting the feed

The tool does not call the network. Collect first, then merge:

```bash
gh api --paginate --slurp \
  "repos/Archright/Axiom/rulesets/rule-suites?ref=refs/heads/main&per_page=100&time_period=month&rule_suite_result=bypass" \
  | jq -c 'add' > raw/bypass_refs_heads_main.json.tmp

# Fail closed: merge expects one non-empty array of row objects.
jq -e 'type == "array" and length > 0 and all(.[]; type == "object")' \
  raw/bypass_refs_heads_main.json.tmp > /dev/null || {
  echo "feed shape invalid: expected one non-empty array of row objects" >&2
  exit 1
}

mv raw/bypass_refs_heads_main.json.tmp raw/bypass_refs_heads_main.json

./bin/rule_suite_bypass_ledger merge \
  --raw raw/bypass_refs_heads_main.json \
  --ledger ledger.jsonl
```

`merge` writes in place by default (`--ledger`); `--out` writes elsewhere.
`per_page` is capped at 100 and a `month` window can exceed 100 rows, so the
collector must paginate: `--slurp` wraps the page arrays and `jq -c 'add'`
flattens them into the single compact row array the tool reads. With one page
the result is the response bytes (verified: 74 rows, 22,867 bytes, SHA-256
`6db318ce...`); with several pages it is the ordered union of the page rows.
The shape gate is not optional: `merge` refuses empty input, and `--slurp`
without `add` would hand it an array of page arrays.

### When to collect (event-bound; collection remains operator-run)

A bypass landing can only be captured while it is inside the platform's
`month` window. The event that creates the row is the landing itself, so
capture is bound to that event: immediately after a break-glass landing,
before the landing is considered complete, collect and merge (commands above),
verify the landing is present, then run `assert` for direct-push/window
judgments and `make check-bypass-ledger` for capture freshness:

```bash
jq -e --arg sha "<merge-after-sha>" 'any(.[]; .after_sha == $sha)' \
  raw/bypass_refs_heads_main.json > /dev/null || {
  echo "feed has not caught up with the landing; retry before the month window rolls" >&2
  exit 1
}

./bin/rule_suite_bypass_ledger assert \
  --ledger ledger.jsonl \
  --first-parent <first-parent.txt> \
  --now <YYYY-MM-DDTHH:MM:SS±HH:MM>   # trailing Z/z accepted as +00:00

make check-bypass-ledger NOW=<YYYY-MM-DDTHH:MM:SS±HH:MM>   # trailing Z/z accepted as +00:00
```

A missing `after_sha` in the raw feed is feed lag, not a clean result: `merge`
refuses a non-canonical row (exit `2`), so retry before the window rolls.
`--json` is optional and emits the same report as a machine-readable
projection. Record the input identities with the statuses: the ledger
SHA-256, the first-parent SHA-256 and commit count, the window count, and
`--now` when pinned. `assert` freshness is **event-time** freshness; do not
use `--max-age-days` as a capture-freshness proof. The capture check uses the
manifest's `captured_at`. Recording all statuses is mandatory: `direct-push`
is a proxy, `elevation-window` stays `UNKNOWN` unless an authoritative window
document is supplied, and capture freshness is performed by `check`. Exit `0`
alone is not an all-clean result (see "Assert semantics"). This procedure is
the collector's trigger; no scheduled collector, PAT, or second writer is
added.

The platform does not offer a no-cost API-owned bypass ledger: the
rule-suites endpoint is the only event-time API, the org audit-log API is
Enterprise-only, and a scheduled Actions collector with `GITHUB_TOKEN` cannot
read rule suites (missing Administration permission). The JSONL ledger
therefore remains the durable owner; an owner-only audit-log UI reconciliation
(180-day retention) is a manual fallback when a landing may have been missed.

## Capture freshness is enforced; collection still is not automatic

`make check-bypass-ledger` reads `capture_manifest.json` and verifies the
manifest schema, `captured_at` age (21-day limit), raw and ledger SHA-256,
row counts, and the recorded symmetric diff. The existing
`admission-ssot-drift` daily lane runs this check. The check measures **capture
time**, not ledger `pushed_at`: a quiet feed can have an old newest row while
the capture is fresh. `assert --max-age-days` remains an event-time judgment
and must not be used as capture-freshness proof.

**What is still not automatic, stated plainly.**

1. **The collector does not run itself.** Collection remains **operator-run**:
   somebody must run the feed command and `merge`, then update the manifest.
2. **The check cannot re-diff the remote feed.** It verifies the manifest's
   recorded raw/ledger identity and capture age; it does not call rule-suites.
   That indirectness is deliberate and is not an Option C remote reconciliation.
3. **Capture outside the window is not recoverable.** If the capture is older
   than the platform window, the missed landings are already destroyed. The
   owner-only audit-log UI (180-day retention) remains the manual fallback.
4. **No commit-back path exists.** `grep -rn "git push\|git commit"
   .github/workflows/` returns **zero** hits, and exactly **one** workflow holds
   `contents: write` (`certificate-mint.yml`), passing the `TrustedWriterSet`
   gate. Adding a second writer is not part of this change.

Failure visibility: the existing `drift-signal` issue title/body says
“drift detected” for any non-zero `admission-ssot-drift` run; for a
bypass-ledger failure, identify the actual cause from the failed job/step list
(`bypass-ledger-capture-freshness`), not from the headline.

## Evidence of the underlying behaviour

The bypass surface is not hypothetical. `docs/evidence/ruleset_bypass_scope_probe_2026-11-18/`
records a controlled probe establishing that:

- `bypass_actors` **does** apply to the native REST-merge venue (T2-2: PR #169
  merged as `3f870f61` with a failing required check);
- it **does not** apply to merge-queue-created merge groups (T2-3a PR #173 and
  T2-4 PR #174 removed by `github-merge-queue[bot]`; T2-3b PR #173 → `3f0e0d21`
  was the green control);
- probe rulesets `27523561` / `27523562` were deleted after the run.

## Verification performed

- **Idempotence on real data.** Two consecutive merges of the current 74-entry
  feed produce byte-identical output (`diff` clean). This is the tool's core promise.
- **Record completeness.** All 74 real entries carry all ten fields, correctly
  typed, no extras, `pushed_at` uniformly 25 chars, ids unique.
- **Ledger schema boundary.** `parseJsonl` rejects the whole file on a missing,
  mistyped, or extra field, and on an unparsable `pushed_at`; the tracked
  74-row ledger is accepted unchanged (exit 0). A missing/non-string
  `after_sha` can no longer be silently skipped into a `PASS`.
- **`assert` both ways.** With a real first-parent set: `PASS`, exit 0. Without:
  `UNKNOWN` for the unsupplied checks, exit 0. With a deliberately starved first-parent
  set: `FINDING`, exit 1 — proving the check discriminates rather than always
  passing.
- **Elevation windows** match exactly the three 2026-11-21 landings inside the
  declared interval, and exit 1. An empty `{"windows":[]}` document exits 2,
  symmetric with an empty first-parent file.
- **Freshness discriminates.** Against the tracked ledger (newest row
  `2026-12-05T19:31:15+09:00`) with `--max-age-days 2` and the real clock:
  `FRESH`, exit 0. With the newest row mutated backwards in a scratch copy:
  `STALE`, exit **1**. Restoring the row restores `FRESH` — the verdict tracks
  the data, not a constant.
- **Freshness boundaries are exact.** With `--now` pinned: exactly `N` days
  after the newest row → `FRESH (age=2d, limit=2d)`, exit 0; exactly `N+1` days
  → `STALE (age=3d, limit=2d)`, exit 1; `--now` one hour *before* the newest row
  → `FUTURE`, exit 1.
- **Capture check boundaries are exact.** `make check-bypass-ledger` with the
  tracked manifest is `FRESH` with 74/74 rows and `raw_only=0 ledger_only=0`;
  with `--now` pinned 21 days after `captured_at` it remains `FRESH`, 22 days
  is `STALE`, and a pre-`captured_at` clock is `FUTURE`; malformed manifest,
  hash mismatch, row-count mismatch, or recorded-diff mismatch exits `2`.
- **Ten negative cases** each exit 2: conflicting bytes for one id, empty merge,
  empty windows document, malformed windows document, empty first-parent file,
  malformed ledger line, missing argument, no subcommand, non-array raw input.
  The two fail-closed cases were also checked to write no output file.
  `--max-age-days 0`, `-1`, `abc`, a bare `--max-age-days`, and a malformed
  `--now` each exit 2 as well.
- **Non-vacuity of the tests.** Two mutations of the tool (disabling conflict
  detection; removing the sort) each make the suite fail. The suite is not
  merely green.
- `check_nim_theater` and `core_purity_gate` both pass on the new files.
