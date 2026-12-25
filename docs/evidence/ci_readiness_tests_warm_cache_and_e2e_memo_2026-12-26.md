# Warm test-profile nimcache for the VKD leg and E2E memo reuse in the collector test (2026-12-26)

Nature: landing record for pull request 1596 (merged commit
`692c73aea195145f6d5a92b56d94ac94184eb0e1`, change commit `c638ada015`). It
records the two measured costs that this pull request removed from the
`readiness-tests` job, the first runs after landing, and the cache entry that
the main push seeded. Every duration and run id below is read from the GitHub
Actions runs and jobs API of this repository; nothing is estimated.

## 1. Why readiness-tests became the shared pole

After the pinned-Nim pin rotations (pull requests 1592 and 1594), the
`admission-gate` merge-group wall dropped to between 318 and 331 s, and the
shared pole of the required checks moved to the `readiness-tests` job of
`axiom-operational-slice.yml`. That job measured 343 s on merge-group run
51820165920, 380 s on pull request run 51828112645, 366 s on pull request run
51827890315, and 309 s on main push run 51834164577. The other lanes on those
runs were shorter: the producer chain of `axiom-operational-slice` plus
`readiness-payload` plus `readiness-verdict` measured 246 + 110 + 7 s on run
51828112645 and 186 + 101 + 6 s on run 51834164577, while `static-gates`
measured 184 to 290 s.

Inside `readiness-tests` the suite step was the largest block (158 to 212 s),
and two costs inside it were measured from the job logs. The first was the
VKD recovery unit leg, whose `make test-fast-one` compile of
`tests/cli/test_vkd_recover.nim` ran cold in each job: 49 s on runs
51828112645, 51827890315 and 51834164577, and 34 s on run 51820943857. Locally
the same compile took 44.7 s cold and 1.2 s on an immediate second run with
the same `build/nimcache/test` tree, so the cost is the cold test-profile
cache rather than the test itself. The second was case 2 of the collector
independence test: it invokes the real gate to prove that a foreign evidence
bundle is refused, and the gate always compiles and runs the productization
end-to-end test before it reads the identity, so the case compiled and ran
that same test a second time inside the same job even though the verdict
mapping suite had just run it against identical inputs. Case 2 measured 62.0 s
on run 51828112645, 68.3 s on run 51820165920 and 61.2 s on run 51834164577;
case 2 on the edited test measures 22.5 s in section 3.

## 2. What the change does

The change edits `.github/workflows/axiom-operational-slice.yml` and
`tests/ci/test_readiness_collect_independence.nim`.

In the workflow, the `readiness-tests` job now restores `build/nimcache/test`
from an exact toolchain-keyed entry (`axiom-test-nimcache-v1-` followed by the
setup action's `a-key`, with no restore keys), after the supply step and
before the VKD leg, touches the restored object files so reuse does not depend
on transported mtimes, and saves the entry only on a main push whose restore
was an exact miss. The key and the write authority mirror the existing
`ci-compile` warm cache: one entry per toolchain generation, saved by main
pushes only, read by every later pull request and merge-group run. A stale
entry is safe because Nim regenerates each module's C source and compares it
with the cached copy before the object mtime decides reuse, so a changed
module recompiles while unchanged modules are reused.

In the collector independence test, the test now passes
`AXIOM_READINESS_E2E_MEMO=1` to the gate invocation of case 2 only. The gate
uses the memo only when a recorded PASS exists for the exact identity (end-to-
end test source digest, `ax` binary digest, compile profile and Nim version);
the identity chain that case 2 asserts (the gate compares the bundle identity
with `AXIOM_CI_REPO_HEAD` and `AXIOM_CI_TREE_DIGEST` and must reject the
foreign bundle) is unchanged and still runs. A cold standalone invocation has
no memo and still compiles and runs the end-to-end test for real, and the
workflow's own gate judgment in `readiness-payload` never sets the switch.

## 3. First observations after landing

Pull request run 51839137427 ran from 19:50:43Z to 20:01:05Z at head
`c638ada015`. The change edits the workflow, so the pull request's own
`func-first-oracle` ran the full fallback at 610 s and set that wall; the
`readiness-tests` job measured 274 s, down from 309 to 380 s on the runs
above. The restore step found no entry yet (the key is new), so the VKD leg
still took 48 s, while the collector independence case 2 fell to 22.5 s and
the readiness decision suite step fell from 199 to 162 s. The collector case
2 confirms the memo path: the gate reused the PASS record that the verdict
mapping suite had written and then reported the identity mismatch and exit 1
that the case asserts.

Merge-group run 51840825713 ran from 20:05:11Z to 20:14:41Z, 570 s, success;
the workflow-edit full fallback of `func-first-oracle` again set the wall at
about 561 s. The `readiness-tests` job measured 192 s: VKD leg 31 s,
readiness decision suite 104 s with collector independence case 2 at 14.4 s.
The companion `admission-gate` run 51840826219 completed success in 327 s.
The pull request then merged natively at 20:15:06Z.

Main push run 51842021472 ran from 20:15:08Z to 20:27:35Z, 738 s, success;
`func-first-oracle` at 736 s set the wall, as it does for every main push
whose tree changed recently. In the `readiness-tests` job of that push the
suite step took 163 s and the new save step completed in 2 s. The caches API
after the push lists the seeded entry `axiom-test-nimcache-v1-axiom-a-Linux-
X64-8497f84b2b8334c4-f3590395c77ccf34-31325e4fe021a1d72fcda780d0785b16039afbcd`
at 13.2 MB on `refs/heads/main`, created at 20:19:55Z. The repository cache
total after seeding was 65 entries and 9.078 GiB of the 10 GiB limit.

`landing_observe.sh --main 692c73aea195145f6d5a92b56d94ac94184eb0e1` returned
`VERDICT: OBSERVED_SUCCESS` bound to push run 51842021472 (attempt 1), with
manifest verdict PASS and tier dual-verified.

## 4. What the change did not affect and what remains

Verification semantics are unchanged: the VKD recovery unit leg still runs
the same test at the same command, the collector independence case 2 still
invokes the real gate and asserts the same refusal lines, the verdict mapping
suite still runs the end-to-end test once for real, and `readiness-payload`
still runs its own gate judgment without the memo switch. No required
context, ruleset entry, trust-surface path list or action file changed.

The warm cache benefit for the VKD leg is not visible on the change's own
pull request run because the entry is created by the main push and the key is
new. It applies to the next pull request or merge-group run whose toolchain
generation matches the seeded entry.

Remaining measured costs in this workflow are the full-tree
`func-first-oracle` on main pushes and on workflow-editing pull requests
(610 to 736 s on the runs recorded here), the `make verify-contract` fan-out
inside the producer chain, the collector independence cases 1 and 1b (about
25 s and 22 s), the collector case 2 gate invocation (about 22 s after the
memo reuse), and the cold build of the productization end-to-end test that
the verdict mapping suite performs once per `readiness-tests` job.

## 5. Follow-up observation: the seeded entry on the next pull request, queue and push runs

The evidence pull request 1597 (head `b185e185b6`, docs only) ran as pull
request run 51843826218 from 20:30:32Z to 20:35:15Z, 283 s, success. Its
`readiness-tests` job measured 203 s: the restore step reported a hit on the
seeded key (decoded entry name `axiom-test-nimcache-v1-` plus the same
`a-key`), the VKD recovery unit leg took 17 s against 48 s on the previous
run, and the readiness decision suite step took 126 s. The job also shows
the mark step that touches the restored objects completing in under a second.
The pull request wall was set by the producer chain at 184 + 87 + 6 = 277 s
(`axiom-operational-slice`, `readiness-payload`, `readiness-verdict`), with
`func-first-oracle` scoped at 69 s and `admission-check` at 251 s.

The same pull request's merge-group run 51845294088 ran from 20:42:58Z to
20:47:21Z, 263 s, success. `readiness-tests` measured 214 s (20:43:03Z to
20:46:37Z), the restore step again reported the seeded key as a hit, and the
readiness decision suite showed collector independence case 2 at 18.2 s. On
that run the pole was the companion `admission-gate` run 51845294261, which
completed success in 366 s (20:42:58Z to 20:49:04Z), so the merge-group wall
is set by admission-gate and not by this job.

The pull request merged natively at 20:49:26Z as merge commit
`1f590e3af998343121594419b118eff7b0366669`. Its main push run 51846049892 ran
from 20:49:28Z to 21:04:04Z, 876 s, success: `func-first-oracle` at 868 s set
the wall, `readiness-tests` measured 236 s (20:49:30Z to 20:53:26Z) with the
seeded key restored as a hit, the VKD leg at 24 s and the suite step at
147 s, `axiom-operational-slice` 152 s, `readiness-payload` 101 s, and
`readiness-verdict` 3 s.

`landing_observe.sh --main 1f590e3af998343121594419b118eff7b0366669` returned
`VERDICT: OBSERVED_SUCCESS` bound to push run 51846049892 (attempt 1), with
manifest verdict PASS and tier dual-verified.

Across the three venues after the seed, the `readiness-tests` job is no
longer the pole on a scoped pull request (the producer chain at 277 s was
longer than 203 s) or on the merge-group run (admission-gate at 366 s was
longer than 214 s). On the main push the full-tree `func-first-oracle` at
868 s remains the pole by a wide margin. The next measured costs in this
workflow therefore sit in the producer chain, the admission-gate merge-group
path, and the full-tree oracle, not in `readiness-tests`.
