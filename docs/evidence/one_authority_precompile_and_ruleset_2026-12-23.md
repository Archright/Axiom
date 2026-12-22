# One Merge Authority slice — precompile AOT filtering + redundant ruleset removal (2026-12-23)

## Scope

Two production-effect changes delivered through the normal merge queue (no bypass):

1. **PR #1480** — `src/cli/precompile_gates.nim` now excludes manifest
   `execution_mode: "interpreted"` gates (18) and `GateEnablement`-disabled
   gates (3: `golden-master-gate`, `static-analyzer`, `unstaged-guard`) from
   AOT precompilation. Manifest entries loaded: 55 -> 34 AOT-enabled targets,
   21 skipped. The pure predicate `isAotPrecompileTarget(executionMode, enabled)`
   is pinned by `tests/gateway/precompile_gates_feature_test.nim` and the change
   was registered as rotation companion via ADR-0025 Amendment A35 with the
   canonical closure re-anchor (`tools/ci/reanchor_pin.nim --ref HEAD --write`).
   Merge commit: `313def6f150dcc7cc8f72c4ad63de1facc738c8e` (native MERGE,
   `merged_by: wintrover`, merged at 2026-12-22T20:05:28Z).
2. **Ruleset cleanup** — removed repository ruleset `27525972`
   (`main-admission`), which was strictly redundant: it required only
   `admission-check` from App `5795152`, which ruleset `27097366` already
   requires with the same `integration_id`.

No required check, producer binding, queue parameter, or bypass was changed.

## Pre-change ruleset snapshot

Backups were taken before deletion with `gh api repos/Archright/Axiom/rulesets/<id>`:

- `27097366` (`main`, active, `bypass_actors: []`) sha256
  `75B4066F97D8CC21D8F0027B66245ED3A57737916CA87A4C55C20D42AB3DA822`
- `27525972` (`main-admission`, active, `bypass_actors: []`, required
  `admission-check` @ `5795152`) sha256
  `2979CCBD22103A571690FC623829D404767C8A25D83EBDAE82043FB11817B6AF`

`27525972` had no automated references (`.github`, `config`, `src`, `tools`,
`tests`, `Makefile`, `ci`) and the merge queue was empty at deletion time
(2026-12-23).

## Post-change readback

- `GET repos/Archright/Axiom/rules/branches/main` effective ruleset ids:
  `[27097366]` only (types: deletion, non_fast_forward, pull_request,
  required_status_checks, merge_queue).
- `GET repos/Archright/Axiom/rulesets/27525972` returns HTTP 404.
- `27097366`: active, `bypass_actors: []`; required contexts
  `admission-check`@5795152, `bsec-integrity`@15368,
  `generation-acceptance`@15368, `axiom-operational-slice`@15368,
  `publication-integrity`@15368, `readiness-verdict`@15368,
  `verify-trusted-writer-set`@15368; merge queue `ALLGREEN`,
  `max_entries_to_build: 1`, `max_entries_to_merge: 1`,
  `min_entries_to_merge: 1`, `MERGE`, timeout 120; pull_request
  `required_approving_review_count: 0`, `require_code_owner_review: false`,
  `allowed_merge_methods: ["merge"]`.

## Verification evidence

- PR #1480 merge-group run `51154854748` (`admission-gate`) success; all seven
  required contexts success on merge group `313def6f15`.
- App `admission-check` (App `5795152`) success on the merge group and on the
  pushed main commit; `verify-trusted-writer-set` success at 15368.
- Push runs on `313def6f15`: `axiom-operational-slice` `51157062315` success,
  `trusted-writer-set` `51157062152` success, `fresh-prove-observation`
  `51157062255` success.
- Post-removal queue behavior continues to be exercised by every subsequent
  PR through ruleset `27097366` (native MERGE).

## Explicitly out of scope

- 7 -> 1 required-check consolidation (requires out-of-tree App `5795152`
  aggregate change plus coordinated policy/GPA/SL-21/mirror transition).
- `max_entries_to_build` 1 -> 2 or TWS/epoch/FROZEN reduction.
- App deployment/pin rotation (human-root, no repository-side deployment
  authority).
