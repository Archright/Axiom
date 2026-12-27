# Slice 7c correction: merge_group failure taxonomy by earliest failing job (2026-12-27)

Nature: evidence correction for slice 7b
(`docs/evidence/ci_leadtime_slice7b_measurement_2026-12-27.md`, landed by
pull request 1660 as `ab88c60f8`). That document classified 68 logged
`merge_group` `admission-gate` failures by the verdict reason code or by a
keyword scan over the whole failing-job log. A second pass over the same 68
job logs showed that the keyword scan matched shell source echoed by the
runner and that the verdict reason code is the outcome of the run, not its
cause. This document re-classifies the same 68 failures by the actual output
of the earliest failing job and its failing step, adds the five
`2026-12-09` failures that the 7b collection left out, and records the
cumulative post-6A merge_group cycle picture. No workflow, judge, threshold,
ruleset, required context, Makefile, action.yml, closure, or cache writer
change is part of this pull request. The 7b document is not rewritten; this
document is its errata and supersedes its sections 2, 5 and 6.

## 1. Method of the second pass

For each failed run the jobs API listed the jobs with a conclusion other
than success or skipped. The job with the earliest `started_at` is the
earliest failing job. Its log was read from the downloaded run log archive,
the step text between the closing `##[endgroup]` of the echoed script and
the `##[error]Process completed` line of the failing step was taken as the
step output, and the cause was assigned from the first concrete error line
or message in that output. The verdict reason code is recorded only as the
aggregate outcome. It is emitted by the verdict job after the failing job
has already failed, and its value (for example `NO_CERT` or `ROT_ALLOWLIST`)
does not name the failing component.

The first pass (7b, v1) matched keywords anywhere in the concatenated job
logs. That scan matched echoed shell source such as the guard message
`choosenim init.sh content changed upstream`, so eight runs were labelled as
a choosenim content change that never happened, and it matched the verdict
job's summary line instead of the earliest failing job. One further pass
over the first failing job's actual output gives the tables in sections 2
and 4.

## 2. Corrected taxonomy of the 68 logged failures (2026-12-09T09:47Z to 2026-12-27T10:25Z)

The columns are the cause, the count, the number of runs that have a later
successful `merge_group` run on the same pull request branch (the next
success), and the median gap from the failed run creation to that next
success. The gap is rework time including human turnaround, as in 7b, not a
CI wall measurement. Causes are grouped into three classes: judge/verdict,
environment/state, and product.

| cause | runs | next success | gap p50 s |
|---|---:|---:|---:|
| `verdict ROT_ALLOWLIST` | 27 | 23 | 7124 |
| judge core-purity judge build from B failed | 10 | 5 | 4665 |
| judge core-purity candidate tree new unapproved core side effect | 4 | 4 | 5906 |
| judge oracle-evidence reconciliation mismatch (proof-reconcile) | 3 | 3 | 2758 |
| judge evidenceId contract self-check battery failed | 1 | 1 | 4176 |
| env sigstore tlog 500 InternalError | 4 | 0 | n/a |
| env nimble checksums package missing (DEBT#509 family) | 4 | 4 | 4064 |
| env nim-lang.org HTTP 522 | 2 | 2 | 23007 |
| env nim-lang.org archive download timeout (curl 28) | 2 | 2 | 23925 |
| env Lean elan reinstall, Lake module unusable | 2 | 2 | 2220 |
| env HTTP 403 release asset fetch | 2 | 2 | 3366 |
| env GitHub connect timeout | 1 | 1 | 1870 |
| env platform artifact download ECONNRESET | 1 | 1 | 944 |
| env/state E_BASE_UNRESOLVED shrink history cap | 2 | 2 | 1356 |
| env/state admission evaluation failed without verdict JSON | 1 | 1 | 793 |
| product gateway test failure (irTypeToSmt) | 1 | 0 | n/a |
| product FF-CAS duplicate subject | 1 | 1 | 3300 |

The 68-row `env HTTP 403 release asset fetch` median is the median of two
gaps (1902 s for the libpcre package fetch and 4829 s for the pinned
release archive fetch); it is not a tail claim.

Class totals for the 68 logged rows: judge/verdict 46 of 68 (67.6 percent),
environment/state 20 of 68 (29.4 percent), product 2 of 68 (2.9 percent).
Environment/state breaks down into 12 third-party upstream or external
service failures (sigstore transparency log 4, `nim-lang.org` HTTP 522 2,
`nim-lang.org` archive download timeout 2, Lean toolchain install 2,
GitHub release asset HTTP 403 2), 4 toolchain cache state failures with the
missing `checksums` package, 3 local run state failures (two shallow-history
cap and one admission evaluation that hit a GitHub API HTTP 503 and ended
without a verdict JSON), and 2 GitHub platform network failures (a
`github.com` connect timeout of about 133 s on three git attempts and an
artifact download connection reset). Of the 68 rows, 54 have a later
success on the same pull request branch: gap p50 4500 s, p95 29979 s, total
8090 minutes, minimum 793 s, maximum 46705 s. The 14 rows without a later
success are 4 `ROT_ALLOWLIST`, 5 judge build from B, 4 sigstore tlog 500,
and 1 product gateway test; those pull requests were closed, replaced, or
landed through another path and the rework cost is not observable in this
series.

## 3. What the first pass got wrong

### 3.1 The eight choosenim labels

The v1 label `env: choosenim upstream init.sh content change` came from a
log line that is the echoed source of the fail-closed guard, not its
trigger. The earliest failing job of those eight runs failed for these
causes instead:

| run | created (UTC) | earliest failing job | failing step and observed output | corrected cause |
|---|---|---|---|---|
| `48274448664` | 2026-12-09T09:47 | `gateway / select` | step `Install Nim 2.2.10 (choosenim, pinned)`: `choosenim-init: Downloading choosenim-0.8.16_linux_amd64` then `curl: (22) The requested URL returned error: 403` | env HTTP 403 on the installer bootstrap download |
| `49229336321` | 2026-12-14T06:43 | `gateway / gateway-shard (2)` | `irTypeToSmt` test expected `bool -> Bool` | product gateway test failure |
| `50085089855` | 2026-12-17T15:11 | `gateway / gateway-shard (0)` | `curl: (28) Operation timed out after 120010 milliseconds with 7607362 out of 16185508 bytes received` | env nim-lang.org archive download timeout |
| `50958722661` | 2026-12-22T02:57 | `gateway / gateway-shard (1)` | `curl: (28) Operation timed out after 120000 milliseconds with 10204690 out of 16185508 bytes received` | env nim-lang.org archive download timeout |
| `51216871178` | 2026-12-23T01:17 | `gateway / gateway-shard (5)` | `elan.tar.gz: OK`, default toolchain set, then `ERROR: Lake module unusable after reinstall` | env Lean elan reinstall |
| `51388909539` | 2026-12-23T17:01 | `gateway / candidate-build-arm` | `elan.tar.gz: OK`, default toolchain set, then `ERROR: Lake module unusable after reinstall` | env Lean elan reinstall |
| `51493944657` | 2026-12-24T02:43 | `gateway / candidate-build-arm` | `setup-axiom-toolchain` step failed; the failing step output is empty in the archive and the job is the ARM compiled lane; the same 2026-12-24/25 window shows missing `checksums` package failures | env toolchain install, DEBT#509 family |
| `51813839338` | 2026-12-25T16:22 | `gateway / gateway-shard (3)` | `curl: (22) The requested URL returned error: 522` in the setup-axiom-toolchain install step | env nim-lang.org HTTP 522 |

Six of the eight are external download or toolchain-install failures, one is
a product test failure, and one is a Lean toolchain state failure. None is
a content change of a downloaded installer script.

### 3.2 The 21 NO_CERT rows

`NO_CERT` is the verdict reason code when the certificate was not minted.
The earliest failing job shows six distinct causes:

| earliest failing job | runs | corrected cause |
|---|---:|---|
| attest / admission-independents | 10 | judge build from the base tree failed: `cannot open file: generated/build_env` at `bin/core_purity_gate` |
| attest / admission-independents | 4 | candidate tree carries a new unapproved core side effect (unapproved `readFile` and `execProcess` primitives in `gate/file_hash_cache.nim`) |
| attest / build-base-artifacts | 4 | sigstore transparency log returned HTTP 500 InternalError from the attest step (2026-12-11) |
| attest / go-critical-lane (0) | 1 | evidenceId contract self-check battery failed (`GO_TEST_HASH_UNAPPROVED(tests/unit/test_d2_persist.nim)` and the contract-check FAIL line, fail-closed) |
| mint-prepare / prepare | 1 | `setup-axiom-toolchain` on 2026-12-25T18:46 left a toolchain without the `checksums` package (`DEBT#509 Nimble package 'checksums' is missing`) |
| mint-prepare / prepare | 1 | pinned libpcre3 release asset fetch returned HTTP 403 (2026-12-20) |

So 15 of the 21 `NO_CERT` rows are judge-side (judge build, core purity side
effect, evidenceId contract), and 6 are environment or toolchain state.

### 3.3 Other rows corrected or refined

- `51821989039` was labelled `verdict ROT_ALLOWLIST` in v1. Its earliest
  failing job is `gateway / gateway-shard (3)`, which failed on nim-lang.org
  HTTP 522 before the verdict job ran; the verdict job then reported
  `ROT_ALLOWLIST` because the gateway lane had failed. It is counted as
  environment (HTTP 522), leaving 27 verified `ROT_ALLOWLIST` rows.
- `51818859899`, labelled `env: artifact download ECONNRESET` in v1, is an
  artifact download failure (the platform reset the connection while
  listing artifacts for the derived closure). The proof-reconcile step saw
  an unreadable derived-H file and failed closed. It is kept as platform
  network, one run.
- `49320531828`, labelled `E_BASE_UNRESOLVED` in v1, is an admission
  evaluation failure at the verdict job: the log shows `GitHub API HTTP 503`
  for the pull request request and `admission evaluation failed without a
  verdict JSON (run-level err)`. It is counted as local run state, one run.
  `E_BASE_UNRESOLVED` remains two runs.
- `51829996040` is a `ROT_ALLOWLIST` verdict failure at `verdict /
  admission-check`, one of the 27 verified rows and one of the five failures
  after pull request 1594.
- `49021917831`, labelled `FF-CAS ledger duplicate subject (mint-publish)`
  in v1 and `gateway shard test failure` in the 7b prose, is an FF-CAS
  ledger duplicate-subject failure in `mint-publish / publish`. The two
  `gateway shard test failure` rows in v1 were actually one product test
  failure and one FF-CAS duplicate-subject failure.
- The three proof-reconcile rows (`48278614074`, `48280498909`,
  `48321213549`) carry the reconciliation digest mismatch (`claimed !=
  recomputed`), matching the three v1 rows labelled `oracle-evidence
  reconciliation mismatch`.

## 4. The five early 2026-12-09 failures

Five failures that sit just before the logged window (`2026-12-09T05:25:58Z`
to `2026-12-09T09:08:38Z`) were classified the same way from their earliest
failing job:

| admission-gate run | created time in UTC | earliest failing job | observed failing output | corrected cause |
|---|---|---|---|---|
| `48235962183` | 2026-12-09T05:25 | `gateway / proof-reconcile` | oracle-evidence re-verification FAIL: claimed `8a830319...` != recomputed `21fb39fe...` (sha256 of byte-sorted derived-H lines), exit 1 | judge oracle-evidence digest mismatch |
| `48237790383` | 2026-12-09T05:45 | `gateway / proof-reconcile` | same claimed `8a830319...` != recomputed `21fb39fe...` mismatch, exit 1 | judge oracle-evidence digest mismatch |
| `48254562441` | 2026-12-09T07:50 | `verdict / admission-check` | `admission verdict NOT-ADMIT (reasonCode=ROT_ALLOWLIST)` | verdict ROT_ALLOWLIST |
| `48265269318` | 2026-12-09T08:58 | `gateway / proof-reconcile` | oracle-evidence re-verification FAIL: claimed `f8b2b844...` != recomputed `8a830319...`, exit 1 | judge oracle-evidence digest mismatch |
| `48267698660` | 2026-12-09T09:14 | `gateway / proof-reconcile` | same claimed `f8b2b844...` != recomputed `8a830319...` mismatch, exit 1 | judge oracle-evidence digest mismatch |

With these five the classification window covers 73 failures: every
`merge_group` `admission-gate` failure from `2026-12-09T05:25:58Z` onward
in the 998-run frame. The 82 earlier failures (2026-11-22 to 2026-12-08)
were not part of this pass. Combined taxonomy of the 73 rows:

| cause | runs | next success | gap p50 s |
|---|---:|---:|---:|
| `verdict ROT_ALLOWLIST` | 28 | 24 | 7094 |
| judge core-purity judge build from B failed | 10 | 5 | 4665 |
| judge oracle-evidence digest mismatch (proof-reconcile) | 7 | 5 | 7935 |
| judge core-purity candidate tree new unapproved core side effect | 4 | 4 | 5906 |
| judge evidenceId contract self-check failed | 1 | 1 | 4176 |
| judge/verdict subtotal | 50 | 39 | 6366 |
| env sigstore tlog 500 InternalError | 4 | 0 | n/a |
| env nimble checksums package missing (DEBT#509 family) | 4 | 4 | 4064 |
| env nim-lang.org HTTP 522 | 2 | 2 | 23007 |
| env nim-lang.org archive download timeout (curl 28) | 2 | 2 | 23925 |
| env Lean elan reinstall, Lake module unusable | 2 | 2 | 2220 |
| env HTTP 403 release asset fetch | 2 | 2 | 3366 |
| env GitHub connect timeout | 1 | 1 | 1870 |
| env platform artifact download ECONNRESET | 1 | 1 | 944 |
| env/state E_BASE_UNRESOLVED shrink history cap | 2 | 2 | 1356 |
| env/state admission evaluation failed without verdict JSON | 1 | 1 | 793 |
| environment/state subtotal | 21 | 18 | 4106 |
| product gateway test failure (irTypeToSmt) | 1 | 0 | n/a |
| product FF-CAS duplicate subject | 1 | 1 | 3300 |
| product subtotal | 2 | 1 | n/a |

The subtotal rows are class totals. The 57 runs with a later success have a
gap p50 of 4665 s, p95 29881 s, total 8613 minutes, minimum 793 s, maximum
46705 s. The 16 runs without a later success are 4 `ROT_ALLOWLIST`, 5 judge
build from B, 4 sigstore tlog 500, 2 oracle-evidence digest mismatch, and 1
product gateway test (the per-cause table closes the count: 28 minus 24, 10
minus 5, 7 minus 5, 4 minus 0, and 1 minus 0). Those pull requests were
closed, replaced, or landed through another path and the rework cost is not
observable in this series.

## 5. Rate by window, with the later fixes visible

The frame is unchanged from 7b: 998 attempt-1 completed `merge_group`
`admission-gate` runs from 2026-11-22T07:07:39Z to 2026-12-27T14:42:20Z,
155 failures. The window rates after the landing fixes are:

- from 2026-12-09T05:25:58Z: 512 runs, 73 failures (14.3 percent).
- after pull request 1592 merged `01337b984` (2026-12-25T16:14:32Z, pinned
  Nim release archive in the runner-pool select job and the admission-gate
  pin): 80 runs, 9 failures (11.2 percent).
- after pull request 1594 merged `cd46ae1ed` (2026-12-25T18:15:37Z, pinned
  Nim release archive in the setup action for both architectures and
  rotation pin): 73 runs, 5 failures (6.8 percent). All five are on
  2026-12-25 between 18:34Z and 21:18Z: one `ROT_ALLOWLIST`
  (`51829996040`) and four missing-checksums failures (`51831503097`,
  `51837670938`, `51849495559` plus the `ROT_ALLOWLIST`).
- after pull request 1600 merged `9f839e8ef` (2026-12-25T22:12:50Z,
  pre-seed of the nimble official package list on the full-scope gateway
  shard): 62 runs, 1 failure (1.6 percent), `52094637693`
  (2026-12-27T10:25:26Z) where `gateway / select` could not connect to
  github.com port 443 after about 133 s on three git attempts.
- from 2026-12-26T00:00:00Z: 59 runs, 1 failure (1.7 percent), the same
  run.

The four checksums failures on 2026-12-25 evening are the same class: the
full-scope ARM64 gateway shard had no default-branch toolchain cache entry
and the nimble package-list hosts were unreachable, so `nimble install`
failed, `checksums` was absent, and `ci/checker.mk` stopped at DEBT#509.
Pull request 1600 pre-seeds the package list to avoid the fetch; the
failure is local toolchain state caused by an upstream fetch, not a
choosenim script change.

Four further `merge_group` `admission-gate` runs completed after the
998-run frame (2026-12-27T16:06Z to 17:03Z): `52135013343` failed on
`verdict ROT_ALLOWLIST` and `52135974706`, `52136934125`, and
`52141183512` succeeded. Cumulative after the 2026-12-26 fix window with
these included: 63 runs, 2 failures (3.2 percent, `52094637693` and
`52135013343`); cumulative after pull request 1594 with these included: 77
runs, 6 failures (7.8 percent). The 998-run frame itself is not rewritten
by this correction.

## 6. Pull_request venue re-classification

The pull_request frames in 7b are unchanged (391 admission-gate runs and
398 operational-slice runs, 2026-12-19T15:26Z to 2026-12-27T15:23Z). The
second pass classified every non-success run from its earliest failing job:

- admission-gate, 57 non-success (54 failure, 3 cancelled): 52 stale-event
  races (26 synthetic merge-commit parents do not match the PR event, 14 PR
  head SHA does not equal the tested head from the SL-20 or mint identity
  check, 7 PR head SHA does not equal the tested head from `ADM_IDENTITY`,
  4 PR base ref is no longer main from `ADM_IDENTITY`, 1 tested candidate
  tree differs from the landing candidate tree), 4 upstream toolchain fetch
  failures (nim-lang.org HTTP 522 at `gateway / select`, 2026-12-25
  morning), and 1 rotation-pin H2 contrast fail (`51193362703`). The 52
  stale rows are fail-closed guards that the next PR event re-triggers; the
  three cancelled runs are stale head-SHA rows (two SL-20 or mint identity,
  one `ADM_IDENTITY`).
- operational-slice, 47 non-success (35 failure, 12 cancelled): 23
  func-first-oracle failures (19 `pure_proc_must_be_func` or coverage
  regression verdicts, 4 where a candidate compile error made the probe
  `oracle_unjudgeable`), 5 check-nim-theater, 4 quality-ratchet-gate
  `nimtry_active_violations` increases, 2 hermetic pre-build failures (stale
  `type_registry_metadata` with debt markers), 1 decision-binding ratchet
  fail, and 12 cancelled runs (11 with zero jobs started and 1 cancelled in
  flight).

The 7b statement that the four PR admission-gate environment failures were
`choosenim init.sh content change` is corrected: they were nim-lang.org
HTTP 522 at `gateway / select` (runs `51768683582`, `51780778618`,
`51781891170`, `51783286485`).

## 7. Post-6A merge_group cycles, cumulative to 2026-12-27T17:03:51Z

A tree is post-6A when its merge commit is one of the trees from
`da3587c6f` (pull request 1651, 6A landed) onward. Eleven `merge_group`
cycles exist. Eight executed the ARM gateway candidate build and three
skipped it. For each cycle the table gives the admission-gate run, the
queue tree, the pull request whose merge produced it, the cycle wall from
the earliest `merge_group` workflow start to the last workflow end across
the six `merge_group` workflows on that tree, the workflow that ends last
(the cycle pole), and the walls of `admission-gate`, `publication-integrity`,
and `axiom-operational-slice`.

| admission-gate run | queue tree | cycle start in UTC hour | pull request | ARM candidate build | cycle wall in seconds | cycle pole workflow | admission-gate wall in seconds | publication-integrity wall in seconds | operational-slice wall in seconds |
|---|---|---:|---|---|---:|---|---:|---:|---:|
| `52097217479` | `da3587c6f` | 10:48 | 1651 | executed | 656 | `axiom-operational-slice` | 485 | 299 | 656 |
| `52101395439` | `12458caf2` | 11:25 | 1653 | skipped | 344 | `axiom-operational-slice` | 307 | 312 | 344 |
| `52104362543` | `ad9b94127` | 11:52 | 1654 | executed | 435 | `admission-gate` | 434 | 258 | 325 |
| `52111643329` | `152a7a9a8` | 12:55 | 1655 | executed | 404 | `admission-gate` | 404 | 295 | 273 |
| `52113242031` | `208674ee0` | 13:08 | 1656 | executed | 429 | `admission-gate` | 429 | 283 | 307 |
| `52117393199` | `097da6533` | 13:43 | 1657 | skipped | 328 | `axiom-operational-slice` | 271 | 293 | 328 |
| `52124538815` | `6aed4688d` | 14:42 | 1658 | executed | 363 | `admission-gate` | 363 | 268 | 287 |
| `52135013343` | `e26e6bc2c` | 16:06 | 1659 | executed | 1006 | `axiom-operational-slice` | 433 | 317 | 1006 |
| `52135974706` | `a580c2530` | 16:14 | 1661 | executed | 427 | `admission-gate` | 427 | 288 | 272 |
| `52136934125` | `ab88c60f8` | 16:22 | 1660 | skipped | 308 | `admission-gate` | 307 | 297 | 272 |
| `52141183512` | `9136ce4c9` | 16:56 | 1659 | executed | 515 | `axiom-operational-slice` | 426 | 316 | 515 |

The row for run `52135013343` is the failed first queue attempt of pull
request 1659 (`ROT_ALLOWLIST`); its slice run took 1006 s because the
gateway scope was FULL and `func-first-oracle` ran 950 s. The same pull
request's later queue cycle `52141183512` succeeded with slice at 515 s
(`func-first-oracle` 505 s, scoped). Cycle poles over the eleven rows:
`admission-gate` 6, `axiom-operational-slice` 5.

Admission-gate walls of the eight executed cycles are 485, 434, 404, 429,
363, 433, 427, and 426 s (p50 427 s, min 363 s, max 485 s); the three
skipped cycles are 307, 271, and 307 s. Ten of eleven cycles ended in
success. The executed sample is still below 20 for a tail claim; no
post-6A p50 or p95 is claimed for the admission gate and the rule that no
optimization pull request opens before a stable post-6A distribution stays
unchanged. The cycle-level numbers also show that `axiom-operational-slice`
is the cycle pole in 5 of 11 cycles, including the two slowest cycles (656 s
and 1006 s), where `func-first-oracle` ran in scoped mode for 505 s on the
515 s cycle and for 950 s on the failed-attempt tree while `admission-gate`
finished at 485 s and 426 s.

### 7.1 Lane timing inside the admission-gate cycles

In the eight executed cycles the candidate job ended between 202 s and 324 s
after the run start, the last gateway shard between 299 s and 419 s, and
the last gateway job (`gateway / executed-jobs`) between 323 s and 444 s.
The attest lane's `admission-check` job ended between 220 s and 265 s, the
verdict lane between 268 s and 334 s (the 334 s value is the run
`52135974706` cycle where the verdict job started after the go-critical
lanes finished). `mint-publish / publish` then started after the gateway
lane ended and ran for 21 to 35 s, and the aggregate `admission-check` job
ran 3 to 4 s after that. In every executed cycle the aggregate
`admission-check` job is the last job of the run, and the gateway lane's
tail (`gateway / executed-jobs` end to run end) is 23 to 66 s. In the three
skipped cycles the gateway lane ended at 83 s, 92 s, and 142 s, and the run
ended after the attest and verdict lanes at 271 to 307 s.

### 7.2 Candidate-build-arm B-cache state in the executed cycles

The candidate ARM64 job derives an exact B key with the runner
architecture bound in the key (the A-key includes the runner architecture,
and the B key appends the A-key fingerprint). In all eight executed cycles
the job's B restore was a miss (the log line `Cache not found for input
keys`) and the job compiled the candidate from scratch, while the A-layer
nim-scope restore was a hit. The B key at the ARM job end carries the ARM
A-key fingerprint, so an x64 publisher invocation with only `RUNNER_ARCH`
changed cannot reproduce it and the x64 publisher never seeds the ARM key.
This is the measured state behind the ARM64 B-layer seed preflight in
`docs/evidence/ci_leadtime_next_levers_authority_preflight_2026-12-27.md`.

## 8. Errata for the slice 7b and slice 7 rows

- The 7b section 2 table gives run `52097217479` an admission-gate wall of
  477 s. That value comes from the profiler v2 report, where the workflow
  wall is 477 s because the report's `anchor-resolve` node has a negative
  span (`completed_at` before `started_at`, an anomaly printed in the
  report) and the profiler's wall is shorter than the run object interval.
  The run object gives `created_at` 10:48:31Z and `updated_at` 10:56:36Z,
  a wall of 485 s, which is the value used in section 7 and in the slice 7
  profiler run that recorded 477 s as the workflow wall with the negative
  `anchor-resolve` span. The remaining six 7b rows (271, 307, 363, 404, 429, 434) match
  the run object. The same 1 to 2 s profiler offset appears on other
  profiled cycles (`52101395439` 306 s against 307 s, `52117393199` 269 s
  against 271 s, `52124538815` 362 s against 363 s) and does not change any
  conclusion.
- The 7b section 2 statement that seven cycles exist is superseded by the
  eleven rows in section 7.
- The 7b section 5 taxonomy table and its five-row note are superseded by
  sections 2, 3, and 4. The 7b sentence that 68 logged rows give 54 pairs
  with gap p50 4500 s and p95 29979 s remains correct for the 68-row window;
  the 73-row window in section 4 gives 57 pairs with p50 4665 s and p95
  29881 s.
- The 7b section 5 window rates from 2026-12-09Z (73 of 514) differ from
  section 5 here (73 of 512) because 7b took the frame slice `created_at >=
  2026-12-09T00:00:00Z`, which includes two successes from 2026-12-09 before
  the first classified failure at 05:25:58Z. The 73-row window starts at that
  first classified failure and holds 512 runs. The 68-row logged window is
  501 runs with 68 failures (13.6 percent).
- The 7b section 6 PR admission-gate prose gives 40 classified rows (21
  stale parents, 10 head-SHA, 4 base-ref, 4 choosenim, 1 rotation-pin);
  section 6 here gives the full 57-row frame (26 stale parents, 21 head-SHA,
  4 base-ref, 1 candidate-tree, 4 HTTP 522, 1 rotation-pin) and corrects the
  choosenim label to nim-lang.org HTTP 522. The 7b slice prose gives 15
  func-first-oracle rows against 23 in the full frame; the 12 cancelled runs
  are 11 zero-job and 1 in-flight rather than 6 zero-job.

## 9. What is not changed and what this correction does not claim

- No workflow, judge, threshold, ruleset, required context, Makefile,
  action.yml, closure, or cache writer change. This pull request adds this
  document and one Authority Preflight note.
- The 7b profiler numbers, cohort numbers, and run frames are unchanged and
  remain valid; only its failure taxonomy, its cycle count, its window
  slice, and its PR venue rows are superseded here.
- The v1 categories `choosenim upstream init.sh content change`,
  `gateway shard test failure`, `verdict NO_CERT` as a cause, and the
  single-run `ROT_ALLOWLIST` for `51821989039` must not be quoted as causes.
  Use the section 2 and section 4 tables.
- The external-wait class (candidate D in the slice 7 design notes) is
  re-counted from the earliest failing job: in the 68 logged rows there are
  2 GitHub platform network failures, 12 third-party upstream or external
  service failures, 4 toolchain cache state failures, and 3 local run state
  failures (21 of 68, 30.9 percent); judge/verdict is 46 of 68 and product
  is 2 of 68. In the 73-row window the class is 2, 12, 4, and 3 of 73 (21 of
  73, 28.8 percent) against judge/verdict 50 and product 2. The retry or
  timeout candidate is therefore mostly about third-party hosts (sigstore,
  nim-lang.org, GitHub release assets), not the GitHub API, as recorded in
  the accompanying Authority Preflight note.
