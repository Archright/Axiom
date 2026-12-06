# Rule-suite bypass ledger: assert contract closure (2026-12-06)

Status: execution evidence for a follow-up code change. Base `07e2bf79`;
branch `fix/ledger-assert-schema`. This record closes the remaining no-plan
assert items from the epoch record §4.4: the canonical ledger schema, the
elevation-window finding polarity/text, and empty windows as an input error.
The epoch record remains the historical point-in-time record.

## Scope

- `tools/ci/rule_suite_bypass_ledger.nim`: `parseJsonl` enforces the ten
  `LedgerFieldOrder` fields with `canonicalEntry` + `toEntry`, rejects extra
  fields, and fails the whole file on one non-canonical line.
- Tool header judgment #3: a landing inside a caller-supplied window is a
  FINDING; the windows are an input, not an allowlist; no windows document
  means UNKNOWN, never "unexplained".
- `renderReport`: a window match is labeled `FINDING` in the text, matching
  the exit code and the JSON `finding` field.
- `parseWindows`: an empty `{"windows":[]}` array is an input error, not a
  zero-match PASS. `runAssert` reports "empty or malformed windows document"
  and exits `2`, symmetric with the empty first-parent set.
- `tests/unit/test_rule_suite_bypass_ledger.nim`: eleven new cases (nine
  schema-boundary; one empty-window parser; one window-match finding).
  Total: 58 passed, 0 failed.
- Not changed: direct-push proxy semantics, the 74-row ledger, exit codes,
  and the absence of a CI/Makefile/scheduler consumer.

## Behavior

- Valid ledger unchanged: 74 rows accepted, `finding=false`, exit `0`.
- Missing/non-string `after_sha` or an extra ledger field: exit `2` at the
  ledger boundary. The `findDirectPushes` skip remains as defense-in-depth
  for direct callers of the pure function, but it is unreachable for a
  canonical ledger.
- Raw API feed extra fields are still dropped at `merge` time; merging one
  row carrying `evaluation_result` writes no change (`existing=74 incoming=1
  wrote=74`; byte-identical to the tracked ledger).
- A window match prints `elevation-window check: FINDING — ...`, emits
  `"finding":true` in `--json`, and exits `1`.
- Empty `{"windows":[]}` exits `2`; no `--windows` document still reports
  `UNKNOWN` and exits `0`.

## Verification

- `make test-fast-one T=tests/unit/test_rule_suite_bypass_ledger.nim` →
  `58 passed, 0 failed`. The target requires `bin/ax`; the prerequisite
  binary was copied from `/home/wintr/axiom-ops-closure/bin/ax` for the run
  and is not part of the change.
- Direct compilation of the same test reported 58 passed and 0 failed.
- The CLI build with the pinned Nim 2.2.10 compiler succeeded with exit status 0.
- `assert --ledger <tracked ledger> --json` → `totalBypassLandings=74`,
  `finding=false`, exit `0`.
- A one-row ledger with a window covering its `pushed_at` → text `FINDING`,
  JSON `elevationWindowMatches=1`, `finding=true`, exit `1`.
- `{"windows":[]}` → `empty or malformed windows document`, exit `2`.
- A malformed windows document was rejected with exit status 2.
- An empty first-parent file was rejected with exit status 2, confirming the
  symmetry with the empty windows document.
- Removing the `after_sha` field from a ledger line made the ledger
  unparsable, with exit status 2.
- Adding an `evaluation_result` field to a ledger line made the ledger
  unparsable, with exit status 2.
- `merge` of a feed row carrying `evaluation_result` → no-op, byte-identical
  output, exit `0`.
- Running the tool without arguments printed usage and exited with status 2.
- Both the diff whitespace check and the docs-text preflight completed
  successfully.

## Residuals

- Direct-push detection remains a proxy, not proof.
- `assert` still has no CI/Makefile/scheduler consumer; it is operator-run.
  This remains the latent risk if a future gate checks only exit `0`.
- The 30-day capture, the n≥20 SLO, and the absence of a scheduled collector
  remain as recorded in the epoch record; this change does not alter them.
- No plan-needed item remains from this scope. The epoch record stays as the
  historical description of the prior behavior.

## Documentation consulted

The official documentation for the Nim JSON library and the GitHub REST
rule-suite API was consulted through the Context7 sources `nim-lang/nim` and
`websites/github_en_rest`. The direct links are recorded in the pull request
body and the commit message.

## Authority

This change uses the already-declared canonical ledger shape, the README
assert semantics, and the existing three-code exit contract. It introduces no
new schema, no new exit code, and no new consumer. The architect selected
P1 option A (keep inside = FINDING; correct the header; add the test) and P2
exit `2` for empty windows on 2026-12-06.

## Capture-freshness slice (2026-12-06)

The architect approved Option 1/A-minimal for the `capture-staleness` risk:
enforce a 21-day capture watermark on the existing daily lane, without a new
writer, scheduler, workflow, PAT, or `drift-signal` change.

Implemented:

- `tools/ci/rule_suite_bypass_ledger.nim` now has a `check` subcommand and a
  manifest schema (`axiom.rule-suite-bypass-ledger.capture-manifest.v1`).
  It verifies manifest schema, raw/ledger SHA-256, row counts, the recorded
  symmetric diff, `captured_at >= newest row`, and `captured_at` age <= 21
  days. Exit `1` means stale/future capture; exit `2` means the judgment could
  not be performed.
- `data/ci_optimization/rule_suite_bypass_ledger/capture_manifest.json`
  records the 74-row/74-row feed: raw `6db318ce...` 22,867 B, ledger
  `66859195...` 22,866 B, symmetric diff `0/0`, `captured_at
  2026-12-05T20:16:45+09:00` from the landing commit `270462b2`.
- `make check-bypass-ledger` builds and runs the check.
- `.github/workflows/admission-ssot-drift.yml` now exposes a
  `ledger_now` dispatch input and an `if: always()` step
  `[observe] Bypass ledger capture freshness (manifest attestation)`.
  Cron (`37 4 * * *`) and workflow name are unchanged; no collector was added.
- `README.md` now states the `month`-window/21-day distinction, the manifest and
  check, the current 74-row identity, and the one-line limitation that the
  existing `drift-signal` headline says “drift detected” for any failure.

Local verification (WSL Nim 2.2.10, worktree from `origin/main=79303f0b`):

- `make check-bypass-ledger NOW=2026-12-13T00:00:00+00:00`:
  `FRESH (age=7d, limit=21d)`, raw/ledger 74/74, symmetric diff `0/0`, exit 0.
- Pinned boundaries: exactly 21 days `FRESH` exit 0; 22 days `STALE` exit 1;
  clock before `captured_at` `FUTURE` exit 1.
- Negative manifest cases: missing, malformed, raw-SHA mismatch, raw-row
  mismatch, ledger-row mismatch, and recorded-diff mismatch each exit `2`.
- `tests/unit/test_rule_suite_bypass_ledger.nim`: 70 passed.
- `make` initially exposed that `NIM_TOOL_FLAGS` (`--skipProjCfg`) cannot
  resolve the `malebolgia` path used by `api/tools_facade`; the target now
  builds with config.nims like the existing tool build (`AXIOM_HERMETIC_BUILDING=1
  nim c`), and the build reports the integrity merkle root.

Not claimed:

- The check does not call rule-suites and does not re-diff the remote feed; it
  is a manifest attestation.
- No actual new bypass event was produced. The post-merge dispatches below
  prove the workflow failure path and `drift-signal` visibility, not a live
  feed drift.
- Team visibility via `drift-signal` remains unproven without an
  assignee/@mention; only the cron owner is likely notified by the native
  scheduled-workflow failure notice.

The following post-merge acceptance results were recorded on 2026-12-06 for target commit `a27f59f0`:

- PR #1056 landed through the GitHub merge queue as merge commit `a27f59f0`;
  the PR head `dd896a8f` is its second parent.
- Failure path: `admission-ssot-drift` dispatch with
  `ledger_now=2027-01-10T00:00:00+00:00` (run `47629434617`) reached
  `[observe] Bypass ledger capture freshness` and reported
  `capture freshness: STALE (age=35d, limit=21d)`. The tool exited 1 (`make`
  reported `Error 1`; the step process exited 2), and the step failed.
  `drift-signal` upserted the observation onto issue #1057.
- Invalid-input observation: an earlier dispatch with
  `ledger_now=2027-01-10T00:00:00Z` (run `47629225644`) was rejected by the
  pre-existing `--now` parser with `--now is not YYYY-MM-DDTHH:MM:SS±HH:MM`
  (exit 2). `Z` is not accepted; pass an explicit `±HH:MM` offset. This is a
  format/documentation follow-up, not a code change in this slice.
- Normal path: `admission-ssot-drift` dispatch with empty `ledger_now`
  (run `47630180925`) passed and reported `FRESH (age=0d, limit=21d)`,
  raw/ledger 74/74, symmetric diff `0/0`, exit 0.
- Issue #1057 was closed after the controlled acceptance. The next scheduled
  run (`37 4 * * *`) remains the standing observation; it was not awaited here.
