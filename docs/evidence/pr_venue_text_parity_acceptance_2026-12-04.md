# PR-venue text-gate acceptance fixture (2026-12-04)

This file records the end-to-end acceptance for the publication-integrity PR
preflight introduced by PR #995.

## Deliberate failure revision

Head `d19b29220fce21c2d72e6961263d4d600303823c` added one non-ASCII prose
line (Hangul). The required `publication-integrity` check failed in run
`47153366345`: the `script-scan` job `144420618892` failed, the `nlid` job
`144420619163` passed, and the aggregator job `144421189018` failed. No
`merge_group` run was created for the pull request.

## Fix revision

This revision replaces the Hangul line with English text. The required
`publication-integrity` check must pass and the pull request must create
exactly one `merge_group` run. The queue result and the post-merge main run
are recorded in
`docs/evidence/pr_venue_text_parity_landing_2026-12-04.md`.

## Landing repair before the final queue run

The first fix revision (`d53741b71a9cc9d83c9d3812db305a0e25595dfc`) passed
`publication-integrity` and `script-scan` at the PR venue, but
`admission-check` failed because PR #994 left a stale rotation pin and an
unapproved core-purity baseline. The audited repair PR #1000 landed the pin
re-anchor and the baseline approval as
`339c5f45bf43f89cdd34cf351ba6457a147b890c`. This revision adds no fixture
content change; it reruns the acceptance checks against the repaired main so
the merge queue result is measured on a healthy base.
