# Issue #700 / DEBT#560 bypass window record protocol (2026-12-19)

This record documents the implementation of acceptance item (1) of issue #700 (DEBT#560): a per-window record protocol for future ruleset bypass rotations, with pre-activation and post-restore enforcement, a canonical record schema and location, and a repository verification gate.

The tracking issue is <https://github.com/Archright/Axiom/issues/700>. The subject is the per-window auditability of future bypass rotations on repository rulesets. Historical reconstruction and accepted residuals remain recorded in `docs/evidence/accepted_gap_700_ruleset_bypass_window_record_2026-12-04.md` and `docs/evidence/ruleset_27097366_bypass_window_reconstruction_2026-12-04/README.md`.

## What landed

- Protocol specification: `docs/spec/ruleset_bypass_window_record.md` defines the schema `axiom.ruleset-bypass-window-record.v1`, the canonical directory `docs/evidence/ruleset_bypass_windows/`, the required fields, the fail-closed judgments, and the operator lifecycle.
- Canonical record directory: `docs/evidence/ruleset_bypass_windows/README.md` declares the canonical location and naming convention `<rulesetId>-<expectedMergeSha>.json`. No historical record is backfilled.
- Deterministic tool: `tools/ci/ruleset_bypass_window_record.nim` has a pure validation core and three commands. The `pre` command writes the pre-activation record only when the pre snapshot has `bypass_actors: []`, `current_user_can_bypass: never`, and `enforcement: active`, the actor tuple is legal, the expected merge SHA is a lowercase 40-hex commit SHA, and the queue occupancy check reports an empty queue. The `complete` command writes the restored record only when the activation readback contains exactly the declared bypass actor, the post-restore readback contains `bypass_actors: []` and `current_user_can_bypass: never`, the policy projection digest is unchanged across both readbacks, the close version identifier is greater than the open version identifier, and the timestamps are ordered. The `verify` command is read-only and fails closed on any incomplete or inconsistent record.
- Verification gate: the Makefile target `check-bypass-window-records` compiles the tool and runs `verify --records docs/evidence/ruleset_bypass_windows`. It is a member of `GATES_STATIC`, so the required `local-verify-static-ci` step in the merge-admission lane executes it.
- Unit tests: `tests/unit/test_ruleset_bypass_window_record.nim` covers the RFC 3339 parser, valid pre and restored records, determinism of the rendered bytes, every refused actor tuple, occupied or non-empty queue checks, malformed expected merge SHAs, activation readback actor mismatch, non-empty post-restore bypass state, policy drift, version and timestamp ordering, tamper detection, and incomplete record rejection. The test is registered in the Makefile `test-unit` list and the `TESTS_FAST_UNIT` list.

The record contains the acceptance-required data: open and close version identifiers, `actor_type` plus `actor_id` plus `bypass_mode`, pre-activation and post-restore ruleset snapshots, the expected merge SHA, the queue occupancy check, and the post-restore readback with `bypass_actors: []`.

## Acceptance mapping for issue #700

- Item (1), future per-window record protocol with schema, canonical authority and location, and pre-activation and post-restore enforcement: implemented by this change as listed above.
- Item (2), reconstruction of the five historical windows from a platform authority other than repository memory: satisfied by the platform ruleset history and rule-suite reconstruction recorded in `docs/evidence/ruleset_27097366_bypass_window_reconstruction_2026-12-04/README.md` (PR #1015 and PR #1030).
- Item (3), queue-venue bypass semantics measured by the T2 probe matrix and recorded as fact: recorded in `docs/evidence/ruleset_bypass_scope_probe_2026-11-18/README.md`. With `User` actor `53123826` and bypass modes `pull_request` and `always`, the merge-queue venue did not apply the bypass to a failing required merge-group check; the queued pull requests were removed from the queue (T2-3a and T2-4), while the native-venue pull-request bypass landed (T2-2). The recorded fact is that bypass actors do not satisfy required checks in the merge-queue venue and the native and queue venues are distinct. The accepted-gap record notes that a separate live production ruleset probe was not performed; this change performs no live ruleset mutation.
- Item (4), window `58200591` for pull request #130 reconstructed or explicitly accepted: reconstructed from rule suite `5179464368` in the reconstruction README, as stated in the accepted-gap record.
- Item (5), evidence README raw digest refresh when raw snapshots change: satisfied for the reconstruction raw snapshots in the audit README section 7 and the capture manifest, and this change adds no raw snapshot mutation.

## Official documentation consulted

- GitHub REST API endpoints for rules, repository rulesets, ruleset update, ruleset history, ruleset version detail, and bypass actor fields: <https://docs.github.com/en/rest/repos/rules?apiVersion=2022-11-28>
- GitHub ruleset required status check timeout behavior: <https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets>
- Existing repository quirks and constraints for ruleset mutations: `docs/spec/github_ruleset_api_quirks.md` and `docs/agents/rules_workflow.md`

## Local verification

- `nim c -r tests/unit/test_ruleset_bypass_window_record.nim` - PASS (29/29)
- `make check-bypass-window-records` - PASS (tool compiles and verifies the canonical directory)
- `make local-verify-static-ci` - PASS (includes the new static gate)
- `make check-arch`, `make check-quality-gate`, `bash tools/ci/validate_workflow_shell.sh`, `bash tools/ci/git_access_scan.sh`, `bash tools/ci/verify_trusted_writer_set.sh` - PASS
