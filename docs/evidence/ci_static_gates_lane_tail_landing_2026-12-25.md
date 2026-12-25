# Static-gates lane tail landing and observation (2026-12-25)

Nature: landing record and first observation for pull request 1586. It moves
the DEBT#508 determinism ratchet and the #697 PR-E2 recovery step from the
producer job's serial tail to the `static-gates` sibling lane of
`.github/workflows/axiom-operational-slice.yml`, so the
producer -> readiness-payload -> readiness-verdict chain that was the
pull_request-venue pole loses that serial tail.

All run ids, job ids, step timestamps, durations and artifact sizes below are
read from the GitHub Actions runs, jobs and artifacts API of this repository;
none are estimated.

## 1. What landed

Pull request 1586 merged at 2026-12-25T09:57:40Z as merge commit
`5d657990b57dd0152efe26565af545f6e54c5a9b`. Its change commit is
`ddaab9306a731a9a0e94e86a4842f41f9abb4621` and it edits three files:
`.github/workflows/axiom-operational-slice.yml` (the move and its comment
updates), `docs/spec/ci_admission_budget_contract.md` (section 9 erratum) and
`docs/spec/697_cache_recovery_design.md` (placement note).

The workflow change:

- the producer job no longer runs the `Determinism ratchet` step or the
  `PR-E2 stale -> recovered` step, and its `axiom-operational-slice-evidence`
  upload no longer lists the PR-E2 paths (no consumer ever required them);
- `static-gates` runs `lake build ircheck` (`working-directory: proofs`) after
  its declared static gate set, then the two moved steps with unchanged run
  bodies, then uploads the PR-E2 records under
  `if: always()` as the new `axiom-operational-slice-pr-e2-evidence` artifact
  with `overwrite: true`;
- the required-context set (six), workflow triggers, job graph, slot budget,
  cache keys and the `readiness-verdict` positive-equality assertion on
  `static-gates.result` are unchanged.

`axiom-operational-slice.yml` is a plain trust-surface manifest path with
`mismatch:`-only reporting (ADR-0054 section 4); no action body, pin, policy,
closure membership or required context changed. The pull_request
`admission-check` completed success and the pull request landed through the
native merge queue. The first queue entry (merge group run 51763844694)
failed `publication-integrity` because the `dependency-scan` job's
osv-scanner download returned HTTP 403 before any scan ran; a fresh entry
(merge group run 51765308055) passed every required check and landed.

## 2. Pull request venue on the change itself (run 51761229445)

The change's own pull request run is head `ddaab9306a` and ran from
09:14:21Z to 09:31:30Z (1029 s, success). Because the change edits the
workflow, `func-first-oracle` took the full-tree fallback
(`global-config-or-gate-change`) and ran 1019 s; that is the expected
self-validation behavior, not a measurement of the gain.

The producer chain after the move. The `axiom-operational-slice` job ran 232 s
(09:14:24Z to 09:18:16Z), with `make verify-contract` taking 160 s; its tail
now ends at the fresh-prove step and the uploads. Then `readiness-payload`
ran 96 s (09:18:18Z to 09:19:54Z), and `readiness-verdict` waited for the
full-fallback oracle before running 6 s (09:31:24Z to 09:31:30Z).

The `static-gates` lane ran 253 s (09:14:23Z to 09:18:36Z): the declared static
gate set took 128 s, `lake build ircheck` took 1 s, the determinism ratchet
took 46 s (serial leg started 09:17:18Z, parallel leg 09:17:40Z, PASS at
09:18:01Z with digest `be6178bf89e0eed670c508c99591e8a598446db30b570a2fcf797a091acc656a`
and vault digest
`7ae9fbaaa147d19a7c55a2ac81d15f9fab5770acab9ab49104c084d734afb6a3`,
exit serial=1 parallel=1), PR-E2 took 33 s (09:18:01Z to 09:18:34Z, assertion
OK, identityDigest
`e226f6499b0a696299df9dc86cdb5acd97a9bf4d4966ebb4da97fdec1218e021`, kernel
replay PASS), and the artifact upload took 1 s. The run's artifacts include
`axiom-operational-slice-pr-e2-evidence` at 9279 bytes and the producer
artifact at 5376771 bytes without the PR-E2 paths.

Other lanes on this run: `readiness-tests` 359 s, `kani-c3-refutation` 125 s.

## 3. Merge-group venue (run 51765308055)

The queue candidate `5d657990b5` produced merge group run 51765308055 from
09:46:16Z to 09:57:18Z (662 s, success). Because the candidate diff includes
the workflow edit, `func-first-oracle` again ran the full-tree fallback at
650 s, the pole of this run. The producer job `axiom-operational-slice` ran
233 s, `readiness-payload` ran 109 s, and `readiness-verdict` ran 6 s. The
`static-gates` lane ran 252 s: its declared static gate set took 129 s, the
`lake build ircheck` step took 0 s, the determinism ratchet took 46 s, PR-E2
took 32 s, and the artifact upload took 1 s. The `readiness-tests` lane ran
346 s and `kani-c3-refutation` ran 148 s. These sibling lanes were not the
pole; the full-tree oracle was.

The companion `admission-gate` run 51765308389 completed success. Before the
change, the merge-group runs sampled for the plan were policed by
`admission-gate` at 445 to 461 s with the producer at 258 s; in this run the
workflow-edit full fallback of the oracle is the pole, so this venue shows no
gain and is not claimed as one.

## 4. Main push venue (run 51766693486)

The push run for `5d657990b5` ran from 09:57:42Z to 10:08:31Z (649 s,
success): `func-first-oracle` 635 s, `readiness-tests` 247 s,
`axiom-operational-slice` 228 s, `static-gates` 189 s (gate set 83 s,
`lake build ircheck` 0 s, determinism ratchet 34 s, PR-E2 22 s, upload 2 s),
`kani-c3-refutation` 134 s, `readiness-payload` 101 s, `readiness-verdict`
8 s. The previous main push run 51750734478 measured 614 s with
`func-first-oracle` at 602 s and `static-gates` at 120 s. The push-venue pole
is the full-tree oracle before and after, so the move adds no push-venue gain;
the lane grew by about 69 s and stays well under 635 s.

`landing_observe.sh --main 5d657990b57dd0152efe26565af545f6e54c5a9b` returned
`VERDICT: OBSERVED_SUCCESS` bound to push run 51766693486 (attempt 1), with
manifest verdict PASS, tier dual-verified, binary digest
`e04830133224b42488606ebc49058a897eb6381fc8ddafa06b60a17902b8120a` and
engine build
`4e858f4ab0e3eacd6d641b2ead5cb0c89f9c9748185a368bc358d08b5027232f`.

## 5. Measured effect and its bounds

The moved steps are no longer on the producer chain. Measured on the
pull_request venue before the change (PR 1585, run 51748756564): producer
289 s, `readiness-payload` 100 s, `readiness-verdict` 4 s, with the
determinism ratchet at 31 s and PR-E2 at 24 s inside the producer tail. After
the change the producer chain measured 232 s + 96 s + 6 s = 334 s on the
change's own run, so the chain lost about 59 s of serial tail.

Two bounds govern the real wall gain:

1. **Runner-up lane.** On a scoped pull_request (one that does not edit the
   workflow) the shortened producer chain is about 334 s on this sample, while
   the sibling lanes measured `readiness-tests` at 281 to 359 s,
   `static-gates` at about 253 s after the move (185 to 192 s before),
   scoped `func-first-oracle` at 222 to 295 s, and `kani-c3-refutation` at
   about 125 s. The wall gain is therefore bounded by `readiness-tests`: when
   it runs at 346 to 359 s, as on the two later runs measured here, the wall
   gain is zero; when it runs at its earlier 281 to 302 s, the producer chain
   becomes the pole and the pull_request wall drops from about 393 s to about
   334 s, a gain up to about 59 s.
2. **Venue.** Merge-group runs remain policed by `admission-gate` at 445 to
   461 s on the pre-change samples (the workflow-edit candidate here was
   policed by the full-fallback oracle at 650 s), and push(main) runs remain
   policed by the full-tree oracle at about 600 to 635 s. The gain exists only
   on scoped pull requests whose pole is the producer chain, and this change's
   own pull request is not such a run because it edits the workflow.

A residue worth recording: the determinism ratchet cost more on the lane than
it did on the producer (46 s on run 51761229445 versus 31 s on run
51748756564; 34 s on the push run). The per-leg timestamps on the lane run
were 22 s and 21 s against 14 s and 14 s on the producer run. The step still
fits under the producer chain on all three venues measured here; the cause of
the difference is not isolated in this record and no claim about it is made.

## 6. Trust surface and residuals

No file under `.github/actions/setup-axiom-toolchain` changed, so no TWS
producer pin rotation or Worker deployment was needed. The only trust-surface
path touched is the plain workflow path with `mismatch:`-only reporting.

Residual items that remain open and are not claimed as done here:

1. The next workflow-unchanged code pull request has to confirm the reduced
   producer chain and record which lane is the pull_request pole.
2. `readiness-tests` (247 to 359 s across the three runs measured here) and
   its inner readiness decision suite are the remaining pull_request pole
   candidate.
3. The arm64 `candidate-build-arm` leg and the G1 warm nimcache regression
   from the previous slice remain open as recorded in
   `docs/evidence/ci_nimcache_warm_landing_2026-12-25.md`.
