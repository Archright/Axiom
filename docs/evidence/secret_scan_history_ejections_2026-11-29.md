# Secret-scan history ejections -- merge-queue census, 2026-11-29

Measurement companion to `docs/spec/github_secret_scan_history_quirks.md`. The
quirk record establishes the mechanism from one incident; this document measures
how often the incident class actually occurs, so the size of the problem is on
record instead of inferred from a single case.

## Method, as executed

Window: the 1000 most recent `merge_group` runs, enumerated with

```
gh api "repos/Archright/Axiom/actions/runs?event=merge_group&per_page=100&page=N"   # N = 1..10
```

Each batch contributes one run per workflow, and 8 workflows appear in the
window (125 runs each), so 1000 runs is 125 batches. The API reports
`total_count` 2500 `merge_group` runs overall; the window is the most recent 1000
of them, not the whole history, and it covers 4 days 18h 59m
(2026-11-24T13:43:30Z through 2026-11-29T08:43:17Z, 4.79 days).

Steps:

1. Count runs and failures from the run objects (`conclusion == "failure"`).
2. Restrict to failures of workflow `publication-integrity` -- the only workflow
   that contains a `secret-scan` or `publication-integrity` job. `admission-gate`
   also fails in the window (16 runs) but cannot carry either job name.
3. For every such failure, `gh run view <id> --log-failed` and grep for
   `NEW FINDING: history`. The failed-step log prefix also yields the failing job
   names. Two notes on the stated filter: the aggregating `publication-integrity`
   job fails whenever any dimension fails, so "failing jobs include
   `publication-integrity`" is true for all 27 and selects nothing; the
   discriminating condition is `secret-scan` among the failing jobs, which is how
   the 26 `script-scan` failures were separated from the secret dimension.
4. For each `NEW FINDING: history` line, resolve whether the cited SHA is an
   ancestor of that PR's own head. The merge-group head branch encodes the PR
   number (`gh-readonly-queue/main/pr-<n>-<base>`), so the head is
   `GET /pulls/<n>` and the ancestry test is
   `gh api repos/Archright/Axiom/compare/<cited-sha>...<pr-head>`; status `ahead`
   or `identical` means the SHA is in the PR's own commits, `diverged` or
   `behind` means it is not. A finding whose SHA is not in the PR's own commits
   is a cross-PR ejection.

Method caveat: `GET /commits/<sha>/pulls` is not usable here. Once the polluting
branch is rewritten, the commit is no longer referenced by any branch, and the
association endpoint returns an empty array -- so "no PR contains this commit"
and "this commit stopped being a PR head" are the same answer. The compare
endpoint answers the question that matters (is it in *this* PR's history) and
keeps answering it after the rewrite.

## Result

| measure | value |
|---|---|
| window | 2026-11-24T13:43:30Z .. 2026-11-29T08:43:17Z (4.79 days) |
| merge_group runs in window | 1000 (125 batches x 8 workflows) |
| failures, all workflows | 43 |
| failures, `publication-integrity` | 27 |
| -- failed in `script-scan` | 26 |
| -- failed in `secret-scan` | 1 |
| `NEW FINDING: history` lines | 1 |
| cross-PR ejections (cited SHA not in the PR's own commits) | 1 |
| log fetches consumed | 27 of 30 |

The single secret-dimension failure is run `46241525397`, the merge group for PR
#578 at batch base `07948e9e`, at 08:12:50Z:

```
NEW FINDING: history 021bf6b4...:docs/evidence/readiness_payload_critical_path_2026-11-29.md:generic-api-key:100
```

Cross-PR attribution for that line:

- PR #578's head is `79e13c75`; the cited SHA is not an ancestor of it.
- `compare/021bf6b4...79e13c75` reports `diverged` with one commit on each side
  -- a common base and no shared lineage beyond it.
- The cited path is the file added by PR #580, and the cited SHA was #580's head
  at 08:08:01Z, four minutes before the batch was created.

So the one secret-dimension failure in the window was caused by another branch,
and the PR that paid for it had no defect of its own.

No percentage is reported. The numerator is 1 and the denominator covers 125
batches, but a single event does not support a rate: the quirk is a function of
concurrent PR branches carrying high-entropy text, not of batch volume, and one
window of 4.79 days cannot distinguish "rare" from "happened once so far". The
count is what the record supports.

## Cost bound

Log fetches were capped at 30 runs. The census needed 27 -- every
`publication-integrity` failure in the window -- so the cap was not hit and no
failure was skipped. Runs were not fetched more than once; the ancestry calls are
metadata only.

## Not claimed

- That cross-PR leakage *caused* every historical ejection of this kind. It is
  asserted only where a log line proves it, which here is one case. The other 26
  `publication-integrity` failures in the window were `script-scan` failures and
  are outside this measurement.
- That the count is exact as a total. A re-enqueue after a fix is
  indistinguishable from a fresh enqueue in the API; a re-run reuses the run id,
  so only the latest attempt's conclusion is counted (all 27 failing runs in the
  window were attempt 1, so nothing was hidden that way here, but the window can
  change). The number is a lower bound on ejections of this class, not a census
  of them.
- That the window is representative. It is the most recent 1000 `merge_group`
  runs at the time of measurement (2026-11-29), not a sampled period, and the
  repo's merge-queue volume is not assumed constant.
- Anything about `schedule` or `workflow_dispatch` venue runs. They run the same
  six-dimension sweep, but they cannot eject a PR, so they are outside this
  measurement even though a failure there would name the same kind of finding.