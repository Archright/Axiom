# Static-gates lane move: first scoped pull-request observations and the 2026-12-25 nim-lang.org outage (2026-12-25)

Nature: follow-up observation record for pull request 1586 (merged as
`5d657990b57dd0152efe26565af545f6e54c5a9b`) and the landing of its evidence
document and the admission-gate Nim pin at the end of the same day. It records
the first scoped pull_request and merge_group runs after the move, and the
upstream outage that held the evidence document for about six hours.

All run ids, timestamps, durations and results below are read from the GitHub
Actions runs and jobs API of this repository or from direct HTTPS probes of the
upstream host; none are estimated.

## 1. First scoped pull_request after the move (run 51813461518)

The evidence pull request 1587 first ran at head `0f090daa47` (run
51768682823) and then at reflowed head `1c7cc8ba16` (run 51769826975). Both
were held by the admission-gate failures described in section 3. After the
pinned-Nim fix landed on main, the branch merged main (head `6e057093f5`) and
the workflow ran as run 51813461518, from 16:19:19Z to 16:25:06Z, 347 s,
success. This head changes only a docs file and the merged main commits, so
`func-first-oracle` ran scoped: 78 s.

Job walls on that run: `axiom-operational-slice` 181 s (16:19:24Z to
16:22:25Z), `readiness-payload` 109 s (16:23:08Z to 16:24:57Z),
`readiness-verdict` 7 s (16:24:59Z to 16:25:06Z), `readiness-tests` 255 s,
`static-gates` 242 s, `kani-c3-refutation` 133 s, scoped `func-first-oracle`
78 s.

The producer chain was the pole at 181 + 109 + 7 = 297 s against the
runner-up `readiness-tests` at 255 s, so the pull_request wall was set by the
producer chain. Compared with the two pre-change pull_request runs used for
the plan (run 51735155540 at 473 s with producer 356 s + payload 106 s +
verdict 3 s; run 51748756564 at 399 s with producer 289 s + payload 100 s +
verdict 4 s), the producer job fell to 181 s with `make verify-contract` at
118 s and the chain to 297 s.

Inside `static-gates` on this run, the declared static gate set took 113 s, the
`lake build ircheck` step 1 s, the determinism ratchet 43 s, PR-E2 28 s, and
the PR-E2 artifact upload 1 s; the run carried both
`axiom-operational-slice-pr-e2-evidence` (9282 bytes) and
`axiom-operational-slice-evidence`. On the same run's `static-gates` log the
ratchet printed PASS with the same digest
`be6178bf89e0eed670c508c99591e8a598446db30b570a2fcf797a091acc656a` as on run
51761229445, and PR-E2 printed ASSERTION OK.

Two other scoped pull_request runs in the same evening bracket this one: PR
1588 at head `8c3efe4788` (run 51769644911, 375 s; chain 246 + 112 + 9 = 367 s
against readiness-tests 329 s) and at head `21dcde67de` (run 51813052721,
359 s; chain 246 + 100 + 6 = 352 s against readiness-tests 268 s). On both the
producer chain was again the pole. PR 1588 is a code pull request, not a docs
change, so the shorter producer tail is not specific to docs-only changes.

## 2. Merge-group and push runs of the evidence landing

The evidence pull request merged at 2026-12-25T16:36:13Z as merge commit
`b6413838a8e8f0afe7db4469502f46e0be8a58f6` after its queue entry's merge group
run 51814828053 completed success (16:30:22Z to 16:35:19Z, 297 s). Job walls:
`axiom-operational-slice` 177 s, `readiness-payload` 108 s,
`readiness-verdict` 5 s, `readiness-tests` 279 s, `static-gates` 256 s,
scoped `func-first-oracle` 81 s, `kani-c3-refutation` 151 s. The companion
`admission-gate` run 51814828339 completed success in 331 s and its
`gateway / select` installed Nim 2.2.10 through the pinned GitHub release
archive step in 25 s, which is the fix that unblocked this landing.

The main push run 51815578934 ran from 16:36:15Z to 16:48:44Z, 749 s,
success: `func-first-oracle` at 741 s was the pole, `axiom-operational-slice`
218 s, `readiness-payload` 110 s, `readiness-verdict` 3 s, `readiness-tests`
254 s, `static-gates` 220 s, `kani-c3-refutation` 156 s.
`landing_observe.sh --main b6413838a8e8f0afe7db4469502f46e0be8a58f6` returned
`VERDICT: OBSERVED_SUCCESS` bound to push run 51815578934 (attempt 1), with
manifest verdict PASS and tier dual-verified.

`landing_observe.sh --main 5d657990b57dd0152efe26565af545f6e54c5a9b` had
already returned `VERDICT: OBSERVED_SUCCESS` bound to push run 51766693486.

## 3. Upstream outage: nim-lang.org unreachable for about six hours

The host `nim-lang.org` returned HTTP 522 (Cloudflare could not reach the
origin) or timed out on every probe from this workstation between the last
successful choosenim download in this repository (09:15:30Z, run
51761229663) and at least 16:15Z, while `https://github.com/` returned 200
throughout. The admission-gate workflow `gateway / select` job installed Nim
2.2.10 by downloading `https://nim-lang.org/choosenim/init.sh`; the curl call
in that step has `--retry 4 --retry-all-errors --retry-delay 2
--retry-max-time 5 --connect-timeout 3 --max-time 20`, so the job failed
within about 20 s of entering the step with `curl: (22) The requested URL
returned error: 522`.

On the evidence pull request 1587 the `admission-gate` run 51769827023 failed
at that step on its first attempt (10:24:00Z), again when rerun as attempt 2
(11:24:39Z), and again when rerun as attempt 3 after the fix had landed (a
rerun re-executed the workflow definition fixed at the run's creation). Other
pull requests failed at the same step in the same window
(`work/ci-contract-2026-12-25` runs 51780778618, 51781891170, 51783286485,
51793832381; `feat/rust-f64-not` run 51769645309), so the failure was
upstream and not specific to this branch.

Pull request 1592 (`fix/ci-pinned-nim`, merged commit `01337b984e` at
2026-12-25T16:14:32Z) replaced the choosenim download in the admission-gate
select job with the official Nim 2.2.10 release archive from
`github.com/nim-lang/nightlies` verified by SHA-256, and rotated the callee
pin (`admission-gate-v2.yml`, `runner-pool-acceptance.yml`). Its own
admission-gate run 51811368359 completed success with the new step
`Install Nim 2.2.10 (pinned release archive)`. After merging main into the
evidence branch, the new pull_request run 51813461669 of the admission-gate
completed success and the evidence pull request landed.

The cost of the outage to a landing pull request was the wait from the first
failure at 10:14Z to the fix at 16:14Z; it is recorded here as an upstream
availability fact, not as a property of this workflow. The only mitigation
that lies in this repository is the one pull request 1592 landed: the gate's
toolchain fetch no longer depends on that host.

## 4. Residuals after these observations

1. The pull_request pole is now the producer chain (about 297 to 367 s on
   the three scoped runs above) or `readiness-tests` (255 to 329 s),
   whichever is longer; both are candidates for the next slice.
2. Inside the chain the largest single step is `make verify-contract`
   (118 to 172 s), which includes the G1 lane's cold oracle compile because
   of the G1 warm nimcache regression recorded in
   `docs/evidence/ci_nimcache_warm_landing_2026-12-25.md`.
3. The determinism ratchet on the lane measured 43 s on run 51813461518
   against 31 s on the producer before the move; its cost still fits under
   the producer chain and the cause is not isolated.
4. The merge-group and push poles are unchanged as recorded in
   `docs/evidence/ci_static_gates_lane_tail_landing_2026-12-25.md`.
