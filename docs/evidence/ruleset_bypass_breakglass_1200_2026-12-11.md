# Ruleset break-glass record - PR #1200 (2026-12-11)

## Scope

PR #1200 records the PR #1191 break-glass and carries the value-only
trusted-checker closure re-anchor for `src/cli/kani_lane_cli.nim`. The record
and the re-anchor were green on every PR check. The normal merge queue was
removed twice because `attest / build-base-artifacts` could not create a
Sigstore transparency-log entry (HTTP 500); the downstream attestation and
mint jobs then failed closed. The operator authorized the audited MUST-T2
break-glass lane for this PR.

This is the second break-glass record for 2026-12-11. The first record is
`docs/evidence/ruleset_bypass_breakglass_2026-12-11.md` (PR #1191).

## Approval

| Field | Value |
|---|---|
| Operator | `wintrover` (sole `@Archright/architect` member) |
| Approval | affirmative point-in-time approval in the operator session |
| Approval text | "Authorize break-glass for #1200" (in-session question response) |
| Approval scope | per-PR delegation for #1200 plus break-glass ruleset window |
| Approval record | in-session response; this evidence file is the written record |
| Recorded before merge | yes, at window open `2026-12-11T12:04:05.5315913Z` |
| Executor | agent under explicit per-PR delegation from `wintrover` |

## Landing

| Field | Value |
|---|---|
| Main commit before landing | `9d31ea48a399a711fae441f550076278369ce3f4` |
| PR head | `d4cb99031e96f073ab2ce160a6a85486f3dad84f` |
| Merge commit | `896fb622f08fdf1721a6018d8dc5e8a8a78ab3fe` |
| Merged at | `2026-12-11T12:04:10Z` |
| Merge lane | `gh pr merge 1200 --merge --admin --match-head-commit d4cb9903...` after temporary ruleset bypass |

The merge commit's first parent is `9d31ea48...`; the second parent is
`d4cb9903...`. No queue entry was present when the admin lane ran.

## Pre-merge observation

On the pull-request head, every observed check completed successfully before the break-glass window:

- `admission-check` (App)
- `verdict / admission-check`
- `axiom-operational-slice` (including `kani-c3-refutation` and `static-gates`)
- `bsec-integrity`
- `generation-acceptance`
- `publication-integrity`
- `verify-trusted-writer-set`
- `tests-ci-unit-diagnostic`
- `nlid`

The PR is not a trust-surface change: the diff is the audit record plus one
value in `config/trusted_checker_closure.json`. The anchored path set and
`pathSetDigest` in `config/trusted_writer_set.json` are unchanged.

## Normal queue attempts

### Attempt 1

```text
added_to_merge_queue    2026-12-11T10:45:25Z
merge_group run         48766727309 admission-gate failure
removed_from_merge_queue 2026-12-11T10:54:47Z
```

Root failure in `attest / build-base-artifacts`:

```text
InternalError: error creating tlog entry - (500) unexpected result from transparency log
Error: (500) unexpected result from transparency log
```

Downstream results were fail-closed consequences of that producer failure:
`attest / admission-check` failed the
`needs.build-base-artifacts.result='failure'` guard, and
`mint-prepare / prepare` failed `gh attestation verify` with HTTP 404 because
the base artifact was never attested.

### Attempt 2

```text
added_to_merge_queue    2026-12-11T11:15:43Z
merge_group run         48771461639 admission-gate failure
removed_from_merge_queue 2026-12-11T11:24:59Z
```

The same Sigstore transparency-log HTTP 500 occurred in
`attest / build-base-artifacts`.

All other merge-group workflows succeeded on both attempts:

```text
axiom-operational-slice
bsec-integrity
generation-acceptance
observer-manifest-consistency
probe-merge-queue
publication-integrity
trusted-writer-set
```

The `merge-queue-rearm` workflow did not automatically re-arm the PR. Its
dequeue notification branch read the REST state as `open` and compared it to
`OPEN`, then exited with `[notify] PR state is 'open' (not OPEN) - no removal
signal`; no re-arm was attempted. The second queue entry was created by an
explicit `gh pr merge --auto` re-arm.

## Ruleset window

Both landing rulesets were snapshotted before mutation and restored
immediately after the merge. The raw snapshot SHA-256 is over the UTF-8 `GET`
body at snapshot time; the normalized projection is
`{name,target,enforcement,conditions,rules,bypass_actors}` serialized as
compact UTF-8 JSON and hashed with SHA-256.

| Ruleset | Pre-change raw snapshot sha256 | Pre-change normalized projection sha256 | Restore `updated_at` | Final bypass |
|---|---|---|---|---|
| `27097366` (`main`) | `79918ced4db82d2fccb6ec61f43b6b4c2e88f31ae9685d971b81dd07253d5167` | `8b43c508a1042ed9c72f11e2a9fdeabf2c2bd65fe3e3b92219426d20dd3da979` | `2026-12-11T21:04:12.240+09:00` | `[]` |
| `27525972` (`main-admission`) | `9e83cf3bfb76ac22c7903afd263b346fc245a69ce4299b3d28e578a49d0d9541` | `a620c70118242b6b28c0d1b60c69650c8223e68cc09430e07a7752ea72766fbe` | `2026-12-11T21:04:12.936+09:00` | `[]` |

Temporary bypass:
`{actor_id: null, actor_type: "OrganizationAdmin", bypass_mode: "pull_request"}`
on both rulesets. Apply readback: `bypass_actors` length `1` on both.
Final readback: both `enforcement=active`, `bypass_actors=[]`, and the
normalized projections match the pre-change snapshots exactly (`True` for
both). The normalized projection hashes are the same as the PR #1191 window,
which confirms the rulesets returned to the same policy state.

Window: open `2026-12-11T12:04:05.5315913Z`, close
`2026-12-11T12:04:14.2555360Z`; elapsed `8.724s`.

## Closure re-anchor

The final PR #1191 commits `884604ae` and `62289317` changed
`src/cli/kani_lane_cli.nim` after the earlier closure rotation. The PR #1191
merge therefore left the closure value at the pre-final blob while the tree
carried the final blob. PR #1200's H2 preflight exposed the drift:

```text
H2 FAIL code=ROT_NEW_PIN
reason=pin anchor invalid: line-set(pin@H) != set(derived H)
missing-from-pin=src/cli/kani_lane_cli.nim
pin-only=src/cli/kani_lane_cli.nim
```

`bin/reanchor_pin --ref HEAD --write` changed exactly one value:

```text
src/cli/kani_lane_cli.nim
5ab290f1d921e6b7dbf7598bc606bdbdeb79364d
->
d4d2dda50b5765185e4cd6c3b2f4ca5e77c244d2
```

`bin/reanchor_pin --ref HEAD` then reported
`OK no-drift - pin@HEAD anchors derived(HEAD)`, and the H2 check passed. The
change is a value re-anchor inside the already-anchored path set, not a
trust-surface or epoch change (DEBT#558 / ADR-0042).

## Post-merge canonical evidence

Canonical main runs on merge commit `896fb622...`:

```text
48778899791  axiom-operational-slice  success: kani-c3-refutation, static-gates, axiom-operational-slice, readiness-payload, readiness-verdict
48778899818  fresh-prove-observation  success
48778899871  trusted-writer-set        success
48778898276  CodeQL (Push on main)     success
```

The closure entry at main is `d4d2dda5...`, exactly the
`src/cli/kani_lane_cli.nim` blob at `896fb622...`.

## Trust anchors and residuals

This break-glass edited no policy, workflow, closure path set, epoch, or
ruleset field beyond the temporary `bypass_actors` entry. The PR #1200 diff
contains the #1191 audit record and the value-only closure re-anchor.

Residuals:

- The Sigstore transparency-log HTTP 500 is external infrastructure. The
  merge queue's `attest / build-base-artifacts` job will remain blocked until
  the service recovers; this record does not claim the queue is healthy.
- `merge-queue-rearm` did not re-arm because of the REST state case comparison
  (`open` vs `OPEN`); automatic retry after a transient queue failure should
  be treated as unverified until that path is repaired.
- The agent credential still has ruleset `PUT` capability (issue #360).
- No readiness GO, `R1.json`, or trust-boundary row is claimed.
- No general Rust readiness claim; the host toolchain remains `tcRecorded`,
  not `tcVerified`.