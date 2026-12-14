# Legacy violations expiry record (#1233, 2026-12-15)

Status: evidence only. This record documents the current expiry state of the
`[legacy_violations]` block in `src/gate/architecture_policy.lock`. It changes
no policy, no gate, and no enforcement, and it does not modify the lock file.

- Issue: #1233 (Track legacy_violations expiry separately from RL-14.4 pair review)
- Record date: 2026-12-15 (local KST); measurements captured 2026-12-14T17:07Z UTC
- Base commit: 50f903fb (origin/main at record time)
- Owner: the human architect. This record performs no decision; see section 5.

## 1. Purpose and authority boundary

Issue #1233 asks that the `[legacy_violations]` expiry in
`src/gate/architecture_policy.lock` be tracked separately from the RL-14.4
pair review. The RL-14.4 pair registry in the `[layer_edges]` block was
reviewed through 2027-06-12, while the separate `[legacy_violations]` block
still carries `expires = "2026-12-12"`. The two values must not be silently
conflated or extended together.

Authority boundary: this document is an evidence record. It does not extend,
retire, or reinterpret either expiry; it does not alter the lock file; it does
not change any gate. The expiry decision belongs to the owner (section 5).

## 2. Two independent expiry SSOTs

The lock file carries two independent expiry values with the same semi-annual
review cadence:

| SSOT block | Expiry field | Created | Expires | Review cadence | Enforcement status measured |
|---|---|---|---|---|---|
| [layer_edges] RL-14.4 pair registry (header comment, line 34) | Expires: 2027-06-12 | 2026-06-12 | 2027-06-12 | semi-annual | Enforced: `src/gate/runners/layer_enforcement_gate.nim` parses `core_to_verification_pairs` and drops date-form pairs past expiry (`dateFormExpired`, line 80, applied at line 123) |
| [legacy_violations] (lines 169-180) | expires = "2026-12-12" | 2026-06-12 | 2026-12-12 | semi-annual (`review_policy`) | Informational: no enforcement code path found (see grep evidence below) |

The two blocks are independent. The `[layer_edges]` expiry is the one the
RL-14.4 review synchronized with; the `[legacy_violations]` expiry is a
separate informational value.

Grep evidence (commands executed in the worktree at base commit 50f903fb):

1. `grep -rn "legacy_violations" tools/ src/gate/ --include="*.nim" --include="*.py" --include="*.json"`
   matched only three files, and none of them reads the lock block:
   `tools/ci/ratchet_check.nim` (reads `data/legacy_violations.txt` and the
   ceiling from `data/ratchet_ceiling.json`), `tools/ci/ratchet_shrink.nim`
   (adjusts that ceiling), and `src/gate/nimtry/safety_queries.nim` (loads the
   `data/legacy_violations.txt` path set). No match reads the lock section.
2. `grep -rn "\[legacy_violations\]" .` (outside `.git`) matched only
   `src/gate/architecture_policy.lock:169` itself.
3. `grep -rn "expires" src/core/policy/` matched nothing.
4. `src/core/policy/parsers/parse_informational.nim:14-25` registers
   `legacy_violations` with `parse: nil` and `informational: true`, so the
   section fields are discarded without validation.
5. `grep -rn "dateFormExpired" --include="*.nim" src/ tools/` matched only
   `src/gate/runners/layer_enforcement_gate.nim`, whose consumer key is
   `core_to_verification_pairs` (the `[layer_edges]` registry), not the legacy
   block.

Conclusion: the legacy `expires = "2026-12-12"` value is informational. It is
already in the past at this record date (2026-12-15), and no code path reacts
to it.

## 3. Surface classification of the lock

`src/gate/architecture_policy.lock` is a CONTROLLED-exact path, registered as
a frozen exception for gate infrastructure. It is not FROZEN.

- `config/repository_surface.json` lists the lock as an exact CONTROLLED entry
  (`classes.CONTROLLED`, line 284).
- The FROZEN class carries the `src/gate/**` glob (line 331), and the lock is
  registered in `frozenExceptions.paths` under the `gate-infra` group
  (line 441).
- Resolution order is PRODUCT, then CONTROLLED, then FROZEN
  (`tools/surface_guard.nim`), so the exact CONTROLLED registration wins over
  the FROZEN glob.

Consequence: the expiry value can only change through an owner-approved edit
of a CONTROLLED-exact policy surface. This record does not touch the lock.

## 4. Drift: recorded file_count vs measured entries

| Field | Recorded in the lock | Measured 2026-12-15 | Delta |
|---|---|---|---|
| file_count | 504 | 502 | 2 |
| violation_count | 1232 | not measured (violation units) | n/a |

- Measurement: `wc -l data/legacy_violations.txt` returned 502;
  `grep -c -v -E '^\s*(#|$)' data/legacy_violations.txt` returned 502. The list
  has no comment lines and no duplicate entries; all 502 entries are distinct
  `.nim` paths.
- No consumer of `file_count` was found:
  `grep -rn "file_count" tools/ src/ scripts/ .github/` matched only the lock
  line itself and unrelated `source_file_count` counters
  (`src/gate/runners/quality_ratchet_gate.nim:148-151`,
  `src/gate/nimtry/nimtry_cli.nim:459-472`).
- The ratchet gate consumes a different counter:
  `tools/ci/ratchet_check.nim:103-114` reads `legacy_violations_ceiling` from
  `data/ratchet_ceiling.json` (value 1232) and compares it with the line count
  of `data/legacy_violations.txt` (502), not with the lock's `file_count`.

The drift is recorded here and is not corrected by this change. Correcting
the recorded `file_count` would be an owner-approved edit of the lock.

## 5. Owner decision matrix

| Option | What it changes | What it needs | Measured effect on enforcement |
|---|---|---|---|
| (a) Extend the legacy expiry to align with the semi-annual review (for example 2027-06-12) | the `expires` field of [legacy_violations] | an owner-approved edit of the CONTROLLED-exact lock | none; no code reads this field |
| (b) Retire the [legacy_violations] block after `data/legacy_violations.txt` is ratcheted to zero entries | removes the block and eventually the list | owner approval; the list must reach zero first | the runtime exemption set in `src/gate/nimtry/safety_queries.nim` consumes the txt list; the lock block itself has no reader |
| (c) Leave as is and rely on this record | nothing | none | unchanged |

The choice belongs to the owner (human architect). No option was executed by
this change. The lock was not modified, and issue #1233 remains open for the
owner decision.

## 6. Cross-references

- `docs/agents/core_rules.md` (RL-14.4 grandfathered exceptions): the note
  under the 23-pair table now states that the `[layer_edges]` expiry
  (2027-06-12) is the synchronized one, and points here for the separate
  legacy value.
- `docs/spec/ratchet_effect_policy.md` (Mechanisms, section 1): the stale
  "504 files" claim is replaced with the dated measurement (the lock records
  504, the list contained 502 entries on 2026-12-15, drift tracked here).
- `src/gate/architecture_policy.lock` (not modified): [legacy_violations] at
  lines 169-180; [layer_edges] header comment at line 34.
- Related context: `docs/history/debt/rl14-4-crossing-decision-2026-10-11.md`.

## 7. Reproduction commands

Run from the repository root at base commit 50f903fb:

```
wc -l data/legacy_violations.txt
grep -c -v -E '^\s*(#|$)' data/legacy_violations.txt
grep -rn "legacy_violations" tools/ src/gate/ --include="*.nim" --include="*.py" --include="*.json"
grep -rn "\[legacy_violations\]" . --exclude-dir=.git
grep -rn "expires" src/core/policy/
grep -rn "file_count" tools/ src/ scripts/ .github/
git rev-parse origin/main
```

The outputs are quoted in sections 2 and 4. The base commit at measurement
time was 50f903fbe4feda70b9c2a6167a49d8dd38df3d8e.
