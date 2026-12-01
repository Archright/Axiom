# readiness-dedupe: bin/ax producer-to-consumer restore - operational landing (2026-12-01)

Status: LANDED and OBSERVED on canonical main.

## Subject
- PR #631 (`feat/readiness-dedupe-binax-artifact`) -> `main`
- Head / candidate: `5334785c0fa1bc339030b334e00b79c1931e5d38` (merge-base `c717855b`)
- Merge commit on main: `38445028ee5d60583d52365c598bedae3303866d`
- Previous main (`B`): `458b4c00e805b536656b83f3b07da70258389dc0`
- Landing venue: audited break-glass lane (native REST merge with a temporary ruleset bypass), NOT the merge queue.

## Change (what landed)
`.github/workflows/axiom-operational-slice.yml`:
1. producer evidence upload now includes `bin/ax` (the artifact's least common ancestor moves to the repo root).
2. `readiness-payload` restores the same-run evidence artifact to `path: .` (was `logs`), so `bin/ax` is present at the repo root.
3. `chmod +x bin/ax` before the `[ -x bin/ax ]` restored-lane check (upload-artifact does not preserve the executable bit).

`readiness-payload` then takes the restored lane instead of cold-compiling the supply.

Supporting:
- `docs/evidence/readiness_payload_cold_event_frequency_2026-12-01.md` (cold-event measurement: 5 cold / 68 readiness-payload runs over 2.4 days; 95-114 s per cold compile).
- DEBT#575 whole-file contentHash rebind (the intended ratchet): `sha256:fddcf4...` -> `sha256:c33e86961361d96f8d73fdcb4bdabcfc6c680b8f1afc63b557279ddf8cc2599d`.

## Authority and rotation (MUST-T2a)
- Per-PR delegation recorded BEFORE the merge: https://github.com/Archright/Axiom/pull/631#issuecomment-7304689262
  (operator `wintrover`; executor agent under explicit per-PR delegation; point-in-time, not blanket).
- Merge queue empty before ruleset mutation: `mergeQueue.entries.totalCount = 0`.
- Rulesets `27097366` (`main`) and `27525972` (`main-admission`):
  `bypass_actors=[{actor_type:"OrganizationAdmin", bypass_mode:"pull_request"}]`; readback
  `current_user_can_bypass = pull_requests_only` on both.
- Actuator: `PUT /repos/Archright/Axiom/pulls/631/merge` `{merge_method:"merge", sha:"5334785c..."}`
  -> `{"merged":true,"sha":"38445028ee5d..."}`.
- Restore (immediately after merge): both rulesets `bypass_actors=[]`; projection
  `{name,target,enforcement,conditions,rules,bypass_actors}` byte-identical to the pre-state
  (`27097366 = 542936fd7a0b9cc435ef4cdd337378b2950d3a7a7c972dfeb53d1cb63af3d57e`,
  `27525972 = a620c70118242b6b28c0d1b60c69650c8223e68cc09430e07a7752ea72766fbe`);
  `current_user_can_bypass = never`; required contexts unchanged (7 / 1).
- No epoch/pin/TWS value advanced: `.github/workflows/axiom-operational-slice.yml` is a non-pinned top-level
  workflow (`trust_surface_rotation_package_2026-11-29.md` section 97-105); `ciEpochId`,
  `productionExecutionPin`, and `trustedAdmissionWorkflowSha` are unchanged.
- Bypass captured in the permanent ledger: `data/ci_optimization/rule_suite_bypass_ledger/ledger.jsonl`
  row `id=5477864254` (`before_sha=458b4c00...`, `after_sha=38445028...`,
  `pushed_at=2026-12-01T16:57:51+09:00`, `result=bypass`), derived from the `GET /rulesets/rule-suites`
  feed and appended with `tools/ci/rule_suite_bypass_ledger merge`.

## Canonical main execution (acceptance)
- Push run: https://github.com/Archright/Axiom/actions/runs/46602738409
  (`event=push`, `head_sha=38445028ee5d...`, `conclusion=success`).
- Jobs: `static-gates` success (106 s), `axiom-operational-slice` success (138 s),
  `readiness-payload` success (175 s), `readiness-verdict` success (11 s).
- `readiness-payload` job `142488884753`:
  - "Restore the operational-slice evidence artifacts": `path: .`, artifact `15464692355`
    (4,802,514 bytes, `sha256:f0ee6785...`), 1 s.
  - "Supply verification": 0 s; log line
    `SUPPLY VERIFY: OK (restored lane) - provenance + byte binding to the evidence run's verifier binary`.
  - The cold branch (`make ci-compile -j4` at readiness-payload) did NOT execute.
- Contrast: the cold supply compile measured 95-114 s per cold event
  (`docs/evidence/readiness_payload_cold_event_frequency_2026-12-01.md`). The restored lane removes that
  compile from the readiness-payload critical path.

## Reproduction
```
gh run view 46602738409 --repo Archright/Axiom --log --job 142488884753 | grep 'SUPPLY VERIFY'
gh api repos/Archright/Axiom/rulesets/27097366 | jq '{bypass_actors,current_user_can_bypass}'
gh api "repos/Archright/Axiom/rulesets/rule-suites?ref=refs/heads/main&per_page=100&time_period=month&rule_suite_result=bypass" \
  | jq '.[] | select(.after_sha=="38445028ee5d60583d52365c598bedae3303866d")'
```

## Notes
- The merge-group venue is the same execution surface, but a trust-surface PR cannot enter the queue
  (the bypass does not apply to merge-queue-created merge groups). The next ordinary queue landing exercises
  the new workflow on `merge_group`; the main push run above is the canonical production execution.
- No App verdict was reclassified: the `admission-check` failure on PR #631 stands as the recorded reason the
  audited bypass lane was used.
