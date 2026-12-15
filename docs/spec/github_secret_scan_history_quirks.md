# GitHub publication secret-scan -- history-dimension ejection quirks

> Quirk Mandate record (AGENTS.md §0.5). Platform and pipeline behavior observed
> live on 2026-11-29. Consumers must not depend on the undocumented half of it.
> Sibling: `docs/spec/github_artifact_attempt_quirks.md` -- same workflow family,
> adjacent run-identity hazards (that document covers artifact naming across run
> attempts; this one covers what the scan reads and how a finding is attributed).

## Q1. Symptom: a green PR is ejected and the finding names another branch

A pull request reaches `CLEAN`: all 7 required contexts SUCCESS
(`admission-check`, `axiom-operational-slice`, `bsec-integrity`,
`generation-acceptance`, `publication-integrity`, `readiness-verdict`,
`verify-trusted-writer-set`, per the `main` ruleset). It is enqueued. The queue's batch
run fails job `secret-scan`, the aggregating `publication-integrity` job fails
with it, and the PR is removed from the queue -- it comes back as not-queued and
must be enqueued again from scratch.

The failing line names a commit SHA and a path that belong to a *different*
branch. Live case (merge group for PR #578, batch base `07948e9e`, run
`46241525397`):

| fact | observed |
|---|---|
| failing jobs | `secret-scan`, `publication-integrity` |
| evaluator summary | `publication_secret_eval: FAIL (history=394 tree=393 baseline=794 new=1)` |
| whose path that is | PR #580's branch (the file does not exist on #578's branch) |
| whose commit that is | #580's head at 08:08:01Z; not an ancestor of #578's head `79e13c75` (compare status `diverged`) |
| victim's own checks on `79e13c75` | `secret-scan` SUCCESS 08:03:58Z, `publication-integrity` SUCCESS 08:04:39Z |
| first failing landing run | 08:12:50Z |
| queue view of #578 | added 08:12:32Z, removed 08:17:17Z |

The finding line, verbatim except for the elided commit (see Q5 for why it is
elided):

```
NEW FINDING: history 021bf6b4...:docs/evidence/readiness_payload_critical_path_2026-11-29.md:generic-api-key:100
```

The author of the ejected PR cannot fix it in their own PR. Nothing in the
victim's diff is implicated: the finding's SHA, path, and rule do not belong to
the victim's branch, and no edit the victim makes changes what the scan reads
from the polluting ref. Re-pushing the victim re-runs the same repository-wide
history scope with the polluting ref still present, so it fails again for the
same reason; there is no victim-side action that clears it. Only the polluting
branch can be repaired (Q4).

## Q2. Why the victim's PR checks do not catch it

The workflow is venue-split (ADR-0043, amended 2026-12-04). Landing venues --
`merge_group`, `schedule`, `workflow_dispatch` -- require all seven dimensions.
The `pull_request` venue is `preflight` and requires three dimensions:
`secret-scan`, `nlid`, and `script-scan`.

The secret dimension is therefore **not** landing-only: the `secret-scan` job
carries no job-level `if:`, so it runs at both venues and the preflight lane
evaluates exactly the same repository-wide history scope that later fails the
batch. The remaining landing-only jobs (`license-scan-shards`, `license-scan`,
`dependency-scan`, `provenance`, `sbom`) are gated to
`github.event_name == 'merge_group' || 'schedule' || 'workflow_dispatch'` and
never run on `pull_request`; `nlid` and `script-scan` now run at both venues.
What is landing-only is the four-dimension sweep (license, dependency, origin,
SBOM) and the canonical seven-dimension verdict, not the secret check.

What the preflight lane cannot do is re-evaluate on somebody else's push. It is
a point-in-time evaluation of the victim's own ref event. In the observed case
the ordering makes this explicit:

- 08:03:58Z / 08:04:39Z -- the victim's `secret-scan` and
  `publication-integrity` checks pass on `79e13c75`.
- 08:08:01Z -- the polluting commit is created on #580's branch.
- 08:12:50Z -- the victim's batch run starts and fails.
- No run of the victim's branch exists between 08:04 and 08:12.

So the first evaluation after the pollution is the landing run, and a full queue
slot is spent before the failure is knowable. For the four landing-only
dimensions the same statement holds a fortiori: their first evaluation *is* the
batch.

## Q3. Mechanism: history is repository-wide, tree is the checkout

> **Resolution (issue #582, 2026-11-30):** the history leg is now VENUE-SCOPED.
> The `pull_request` and `merge_group` venues scan only `origin/main..HEAD` (the
> commits this landing introduces) via
> `security-policy.yml secretScan.landingHistoryScopeLogOpts`; only the
> `schedule` / `workflow_dispatch` audit keeps the full publication-surface
> sweep (`scheduleHistoryScopeLogOpts`). This removes the cross-PR ejection: a
> secret on an unrelated branch no longer appears in a victim's batch run,
> because unrelated `refs/remotes/pr/*` heads are not in `origin/main..HEAD`.
> Detections are preserved — every commit that is *being landed* is still
> scanned, and the nightly sweep still covers everything reachable. The QA
> below records the pre-fix mechanism for history.

The dimension runs two `gitleaks` (8.30.1, release tarball, built-in default
ruleset) legs over one checkout:

- history leg -- `gitleaks git --log-opts "<scope>"` after an explicit refspec
  fetch of `refs/heads/*` and `refs/pull/*/head`. Pre-fix the scope was
  `origin/main HEAD --glob=refs/remotes/pr/*`: every commit reachable from
  `origin/main`, from `HEAD` (the PR merge commit, the merge-group commit, or
  `main`), and from every fetched PR head ref. Post-fix the landing venues scan
  `origin/main..HEAD`; only `schedule`/`workflow_dispatch` keep the full sweep.
- tree leg -- `gitleaks dir` over the checkout root: the working tree of this
  run, and nothing else.

Pre-fix the history dimension was therefore repository-wide over reachable refs,
*not* scoped to the PR's own commits. In the observed batch the tree leg was
clean -- the batch tree did not contain #580's file at all, which is why the
same structural line reads `history=394 tree=393` and `new=1`.

Both legs can report the same physical line. #580's own `pull_request` run
(`46241294254`) did exactly that, with `new=2`:

```
NEW FINDING: history 021bf6b4...:docs/evidence/readiness_payload_critical_path_2026-11-29.md:generic-api-key:100
NEW FINDING: tree docs/evidence/readiness_payload_critical_path_2026-11-29.md:generic-api-key:100
```

One line of text, two dimensions, two findings. That is the whole explanation for
`new=2`; it is not two secrets.

Fingerprint shapes, as printed by the evaluator:

- history -- `<40-hex commit>:<path>:<rule>:<line>`
- tree -- `<path>:<rule>:<line>`

The printed fingerprint is the raw tool fingerprint. It is *not* what the
baseline matches on: matching uses a six-field span
`<path>:<rule>:<startLine>:<endLine>:<startCol>:<endCol>`, which carries no
commit, with a fallback to the printed fingerprint only when the measured
finding has no column span. The commit in a history line is informational.

Evaluator and inputs: `tools/ci/publication_secret_eval.nim`; baseline
`compliance/policy/secret-scan-baseline.json`. Verdict line format is
`publication_secret_eval: <PASS|FAIL> (history=<n> tree=<n> baseline=<n> new=<n>)`,
followed by one `NEW FINDING: <source> <fingerprint>` line per un-baselined
finding.

## Q4. Remedy, deterministic

The repair belongs to the author of the polluting branch, not to the victim.
Rewrite that branch so the offending commit is unreachable:

```
git switch <polluting-branch>
git reset --soft <base>
# re-stage the corrected content, then make exactly one commit
git commit -m "<same intent>"
git push --force-with-lease origin <polluting-branch>
```

Then re-enqueue the victim PR. The victim's branch needs no change.

Why the commit must be unreferenced and not merely fixed. The history leg
enumerates reachable commits, so a *later* commit that removes the offending
text leaves the earlier commit in the branch's history and therefore still
reachable; the finding keeps being reported against the old SHA. This was
measured, not inferred -- four runs of #580's own branch as the content and the
topology changed:

| head | run | `secret-scan` |
|---|---|---|
| `021bf6b4...` (offending line present) | `46241294254` | FAIL `new=2` (history + tree) |
| `b10d70c3...` (later commit, line still present) | `46241829779` | FAIL `new=2` (history + tree) |
| `c12c1ab0...` (later commit that fixes the line) | `46241987439` | FAIL `new=1` (history only; tree moved 394 -> 393) |
| `d933b308...` (branch rewritten onto its base) | `46242062119` | PASS |

The `c12c1ab0` row is the quirk in one line: the working tree no longer matched
-- the tree leg dropped its finding -- and the run still failed on the history
fingerprint of the pre-fix commit. A content fix in a later commit does not
clear the finding; only removing the commit from the reachable set does.

The rewrite that worked (`d933b308`, 08:19:09Z) has the `reset --soft` + single
recommit shape: same parent as the commit it replaced (`51b3759`), same subject
line, new SHA, corrected content. After it:

- 08:23:25Z -- #578 added to the merge queue again.
- 08:23:43Z -- batch run `46242391762` starts; `publication-integrity`
  SUCCESS on merge commit `1386de58`.
- 08:30:33Z -- #578 removed from the queue by the merge; #578 merged.
- 08:36:11Z -- #580 merged as `0c838afc`.

Do not baseline the finding to unblock. The baseline is an audited fingerprint
set, and its entries are commit-independent, so an entry added for this shape
suppresses the finding for every commit, including the pre-fix one, silently
and permanently.

`--force-with-lease` rather than `--force`: it fails closed if the branch tip
moved since your last fetch, which is the property you want when rewriting a
branch that other refs may already point at.

## Q5. Avoidance for evidence docs

Evidence documents legitimately quote cache keys, content addresses, and commit
IDs. Keep them out of the scanner's trigger shape:

- Elide every digest. Eight characters plus a literal three-dot suffix
  (`0238ec90...`) is enough to identify a key and is not a high-entropy token.
  Never paste a full 40-hex or 64-hex value into prose or a table.
- The observed match was a keyword (`keys`) immediately followed by a colon and
  then a backticked high-entropy cache key, inside a verbatim cache-miss log
  message quoted in a table row. The other rows of the same table also named
  cache keys, but their labels ended at a table-cell separator rather than at a
  colon, and they were not matched; whether that separator is why is not
  established here. Treat it as luck, not as a rule: reword so that no keyword
  is glued to a delimiter and then to a high-entropy value, and do not put a
  high-entropy value in a table's value column when the row label already names
  a key. Describe the observation instead of pasting the value.
- Run both self-checks before committing; each must print nothing:

```
git diff --cached -U0 | grep -nP "[0-9a-f]{20,}"
git diff --cached -U0 | grep -nPi "\b(keys?|token|secret|password)\b[^a-z]{0,6}[\`\"']" | grep -iP "[0-9a-f]{8,}"
```

The first catches a full digest anywhere in the added lines. The second catches
the observed shape: a keyword, at most a few non-letters, a quoting character,
and hex on the same line.

If a finding does land despite this, the remedy is Q4. It is not a baseline
entry.

## Not claimed

- The exact `generic-api-key` regular expression is not restated here as
  authority, because it is not in this repository. The workflow downloads
  gitleaks 8.30.1 from a pinned release tarball and ships no `.gitleaks.toml`
  and no vendored ruleset under `compliance/`; the ruleset is the tool's
  built-in default and moves with the pin. Only the matched line is recorded,
  in Q5.
- The ref-reachability conclusion is inferred from the observed fact that
  unreferencing the commit cleared the finding (Q4). The same text in a
  reachable commit is still reported, which is what the `c12c1ab0` row shows.
- No claim about tags, releases, or ref namespaces outside the declared scan
  scope. The history refspec covers `origin/main`, `HEAD`, `refs/heads/*`, and
  `refs/pull/*/head`, as declared in
  `.github/workflows/publication-integrity.yml`; the superseded out-of-tree
  evidence ledgers are explicitly not publication surface.
- No claim that every merge-queue ejection of this kind is caused by cross-PR
  leakage. The companion measurement
  `docs/evidence/secret_scan_history_ejections_2026-11-29.md` counts only cases
  a log line proves.