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

The Nim standard library JSON documentation was consulted at https://nim-lang.github.io/Nim/json.html through the Context7 `/nim-lang/nim` source.
The GitHub REST rule-suite documentation was consulted at https://docs.github.com/en/rest/repos/rule-suites through the Context7 `/websites/github_en_rest` source.

## Authority

This change uses the already-declared canonical ledger shape, the README
assert semantics, and the existing three-code exit contract. It introduces no
new schema, no new exit code, and no new consumer. The architect selected
P1 option A (keep inside = FINDING; correct the header; add the test) and P2
exit `2` for empty windows on 2026-12-06.
