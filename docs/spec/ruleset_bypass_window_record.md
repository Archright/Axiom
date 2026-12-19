# Ruleset Bypass Window Record Protocol (Issue #700)

## Purpose

The historical audit of repository ruleset bypass windows found that five of thirteen windows could not be reconstructed from repository-side execution records, and that a bypass window had no committed record of its authorization, pre-change snapshot, queue occupancy check, expected landing commit, or post-restore readback. This protocol closes that gap for every future rotation.

Every future bypass rotation must write one canonical per-window record before the activation request is sent to GitHub, and must complete that same record after the restore readback shows `bypass_actors: []`. The protocol is deterministic and offline: the tool validates and renders captured GitHub API responses and fails closed on any missing, inconsistent, or truncated evidence.

## Canonical authority and location

The platform authority for the bypass state of a ruleset is the GitHub ruleset version history exposed by the repository rules API documented at <https://docs.github.com/en/rest/repos/rules?apiVersion=2022-11-28>. A repository ruleset GET response is the snapshot authority for the current state, and the ruleset history list and version detail endpoints are the authority for the open and close version identifiers.

The repository authority for each future window is one JSON file in the canonical directory `docs/evidence/ruleset_bypass_windows/`, named `<rulesetId>-<expectedMergeSha>.json`. The directory README is `docs/evidence/ruleset_bypass_windows/README.md`. Historical windows are not backfilled into this directory: the accepted-gap record `docs/evidence/accepted_gap_700_ruleset_bypass_window_record_2026-12-04.md` remains the historical record, and this protocol applies to rotations that start after it was installed.

## Record schema

The schema identifier is `axiom.ruleset-bypass-window-record.v1`. A record file is a single JSON object with the following fields.

| Field | Type | Meaning |
|---|---|---|
| `schema` | string | Must be `axiom.ruleset-bypass-window-record.v1`. |
| `phase` | string | `pre_activation` before activation, `restored` after the restore readback and completion. |
| `windowId` | string | Must equal `<rulesetId>-<expectedMergeSha>`, matching the file name stem. |
| `rulesetId` | integer | Repository ruleset identifier from the pre-activation snapshot. |
| `rulesetName` | string | Ruleset name from the pre-activation snapshot. |
| `actor` | object | The bypass actor tuple: `actor_type`, `actor_id` (integer or null), and `bypass_mode`. |
| `expectedMergeSha` | string | Lowercase 40-hex commit SHA that the window is authorized to land, recorded before activation. |
| `queueOccupancyCheck` | object | Pre-activation merge queue occupancy observation: `schema`, `observedAt`, `occupied`, and `queueEntryCount`. |
| `preActivation` | object | `recordedAt`, the pre-activation ruleset GET `snapshot`, and the digests `snapshotSha256` and `policySha256`. |
| `restoration` | object | Present only in the restored phase: `restoredAt`, `openVersionId`, `closeVersionId`, `activationReadback`, and `postRestoreReadback`. |

Each of the three readback blocks (`preActivation`, `restoration.activationReadback`, and `restoration.postRestoreReadback`) stores the embedded ruleset GET response under `snapshot` together with two digests. `snapshotSha256` is the SHA-256 of the compact JSON serialization of the embedded snapshot. `policySha256` is the SHA-256 of the policy projection `{name, target, enforcement, conditions, rules}`, which excludes volatile metadata and bypass state. All three policy digests must be equal, so the only ruleset state that changes inside the window is the bypass actor list.

`queueOccupancyCheck.schema` must be `axiom.ruleset-bypass-window-queue-check.v1`. The check must report `occupied: false` and `queueEntryCount: 0`, because a ruleset mutation while merge queue entries exist is forbidden by the merge authority integrity rules. The observation timestamp must not be later than `preActivation.recordedAt`.

## Fail-closed judgments

All of the following judgments are enforced by the pure core of `tools/ci/ruleset_bypass_window_record.nim` and are covered by `tests/unit/test_ruleset_bypass_window_record.nim`.

- The pre-activation snapshot must have `enforcement: active`, `target: branch`, `bypass_actors: []`, and `current_user_can_bypass: never`. A window cannot open over an already active bypass.
- The actor tuple must follow the GitHub bypass actor contract. `actor_type` is one of `Integration`, `OrganizationAdmin`, `RepositoryRole`, `Team`, `DeployKey`, or `User`. `actor_id` is a positive integer for `Integration`, `RepositoryRole`, `Team`, and `User`, and is null for `OrganizationAdmin` and `DeployKey`. `bypass_mode` is `always` or `pull_request`; `exempt` is rejected because it skips rule evaluation and creates no bypass audit entry, and `pull_request` is rejected for `DeployKey`.
- The expected merge SHA must be a lowercase 40-hex commit SHA, and the queue occupancy check must be present and clean.
- The activation readback must show exactly one bypass actor entry that matches the declared actor tuple, and its policy digest must equal the pre-activation policy digest.
- The post-restore readback must show `bypass_actors: []` and `current_user_can_bypass: never`, and its policy digest must equal the pre-activation policy digest.
- The close version identifier must be greater than the open version identifier, `restoredAt` must not be earlier than `preActivation.recordedAt`, and a restored record must contain the complete `restoration` block.
- The `verify` command rejects any record whose phase is `pre_activation` when restored records are required, so an open window cannot silently pass the repository gate.

## Lifecycle

1. Drain the merge queue and capture a queue occupancy check documenting `occupied: false` and `queueEntryCount: 0` with an RFC 3339 observation timestamp.
2. Capture the pre-activation ruleset GET response from `GET /repos/{owner}/{repo}/rulesets/{ruleset_id}` and run `ruleset_bypass_window_record pre` to write the `pre_activation` record before sending the activation request.
3. Activate the bypass actor on the ruleset, capture the activation readback GET response, and record the open version identifier from the ruleset history list.
4. Perform the authorized landing.
5. Restore the ruleset so `bypass_actors` is empty, capture the post-restore readback GET response, and record the close version identifier from the ruleset history list.
6. Run `ruleset_bypass_window_record complete` to write the `restored` record. The command refuses to write the record unless the activation and restore readbacks satisfy every judgment above.
7. Run `ruleset_bypass_window_record verify --records docs/evidence/ruleset_bypass_windows` and commit the completed record. The Makefile gate `check-bypass-window-records` runs the same verification over the canonical directory.

## Command reference

`ruleset_bypass_window_record pre` takes `--ruleset`, `--actor-type`, optional `--actor-id` (an integer or the literal `null`), `--bypass-mode`, `--expected-merge-sha`, `--queue-check`, `--recorded-at`, and `--out`. It refuses to overwrite an existing record.

`ruleset_bypass_window_record complete` takes `--record`, `--open-version-id`, `--close-version-id`, `--activation-readback`, `--post-restore-readback`, `--restored-at`, and optional `--out` (defaulting to the input record path). It leaves the input record unchanged when any judgment fails.

`ruleset_bypass_window_record verify` takes either `--records <dir>` or `--record <file>` and optional `--json`. Exit code 0 means every record is complete and valid, exit code 1 means a finding (an invalid or incomplete record), and exit code 2 means a usage, I/O, or JSON parse error.

## Official references

- GitHub REST API for repository rules, including ruleset GET, ruleset update, ruleset history, ruleset version detail, and the bypass actor fields: <https://docs.github.com/en/rest/repos/rules?apiVersion=2022-11-28>
- GitHub ruleset required status check timeout semantics: <https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets>
- Repository ruleset and merge authority constraints in this repository: `docs/spec/github_ruleset_api_quirks.md`, `docs/agents/rules_workflow.md`, and `docs/spec/merge_authority_integrity.md`.
