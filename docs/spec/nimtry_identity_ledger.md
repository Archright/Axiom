# Nimtry Identity Ledger and Measurement Ledger Protocol (v3)

This document defines the debt ledger protocol that `bin/nimtry` reads from
`data/nimtry_baseline.json`. The protocol separates two facts that the retired
v2 fingerprint format mixed into one string:

- **Identity Ledger**: which violations exist, identified independently of any
  measured value, source line number, or timestamp.
- **Measurement Ledger**: how large each identified violation is, expressed as a
  metric, an observed value, a threshold when one exists, a direction, and an
  occurrence count.

The producer is `src/gate/nimtry/nimtry_cli.nim`. The schema predicate in
`Makefile` (`nimtry-baseline-check`) mirrors the loader and rejects malformed or
legacy documents before the gate runs.

## 1. Identity Definition

The identity of a violation is:

```
id = sha256("nimtry-identity-v3::" & family & "::" & rule & "::" & canonical_file & "::" & subject)
```

- `family` is the query name carried in the bracket prefix of the detail text.
- `rule` is the rule field emitted by the query registry.
- `canonical_file` is the repository-relative path with forward slashes. For
  feature-cardinality rows the first token of the detail text is used because
  those findings have no `files` entry.
- `subject` is a stable semantic label derived per family. It contains no
  measured value and no line number.

The following table lists the subject rule for every active family.

| Family | Subject |
| --- | --- |
| soc-surface-area (function SLOC) | `function:<name>@<ordinal>` where ordinal orders same-name functions in the same file by source line |
| soc-surface-area (imports) | `module:imports` |
| soc-surface-area (exported functions) | `module:exported_functions` |
| solid-ocp | `module:ocp` |
| solid-srp | `metric:lcom` or `metric:tcc` |
| feature-cardinality | `missing-runner` or `zombie-runner` (file is the feature or runner path) |
| ssot-type-duplication | `type:<TypeName>` |
| safety-forbidden-patterns | `pattern:<rule>` |
| hygiene-when-isMainModule-in-test | `when-isMainModule` |
| safety-language-ban | `extension:<extension>` |
| safety-duplicate-import | `duplicate-import:<module>` |
| solid-forbidden-pragmas | `pragma:<pragma>@<target>` |
| solid-forbidden-calls | `call:<backend>` |
| dry-duplicates | `duplicate:<canonical duplicate descriptor>` |
| soc-leaf-module-imports | `leaf-imports` |
| ssot-ratio-owner | `ratio-division` |
| soc-layer-imports | `layer-import:<layer>: <target>` |
| soc-domain-placement | `domain-placement` |

An unrecognized family falls back to `legacy:<line-normalized detail>` so the
gate fails closed instead of merging unknown findings silently. New families
must add an explicit subject rule to the table above and to the extractor.

## 2. Measurement Definition

Each identity owns one measurement record:

```
measurement = { metric, observed, threshold?, direction, unit, occurrences }
```

`observed` is the metric value for the identity. For value metrics it is the
worst observed value inside one identity. For occurrence metrics
(`metric == "occurrences"`) it equals the number of raw findings and also equals
`anchor_count`. `threshold` is present when the producer detail carries one,
such as the 50 SLOC limit, the layer import limit, or the LCOM/TCC limit.
`direction` is `higher_is_worse` or `lower_is_worse`. `occurrences` is the number
of raw findings aggregated into this identity.

The baseline document records a ledger-level `created` timestamp and the
measurement comparison ignores timestamps. The `measurement` records in the
baseline are the current measurements at re-anchor time and carry the same
`measured_at` value in the ledger-level measurement block semantics.

## 3. Invariants

1. Measurement-only changes never change an identity id. Moving code, editing a
   line number, reducing SLOC from 80 to 79, or changing an occurrence count
   updates only the measurement ledger.
2. A worsened measurement is a ratchet regression. For `higher_is_worse`,
   `observed` above the anchored value fails. For `lower_is_worse`, `observed`
   below the anchored value fails. An increase in `anchor_count` or
   `occurrences` also fails.
3. An improved measurement is accepted. The gate reports the number of improved
   identities and permits repayment without a baseline rewrite; re-anchoring is
   an explicit operator action.
4. A disappeared identity is resolved. Closing an identity never fails.
5. Multiple findings with the same family, rule, file, and subject are one
   aggregated identity whose count is tracked in the measurement ledger. A new
   occurrence of the same defect raises the count and is therefore a regression.
   Same-name functions receive a deterministic ordinal suffix so overloaded or
   nested functions remain distinct without embedding line numbers.

## 4. Baseline Document Schema

The only accepted schema is `nimtry.baseline.v3` with version `3`:

```json
{
  "version": 3,
  "schema": "nimtry.baseline.v3",
  "fingerprint_policy": "nimtry-identity-v1",
  "state": "active",
  "created": "2026-12-20T00:00:00+09:00",
  "total_violations": 1233,
  "unique_identities": 1209,
  "by_severity": {"warning": 1051, "error": 182},
  "violations": [
    {
      "id": "sha256 identity",
      "rule": "SOLID",
      "family": "soc-surface-area",
      "file": "src/core/utils/repo_root.nim",
      "subject": "function:example@1",
      "severity": "warning",
      "anchor_count": 1,
      "measurement": {
        "metric": "effective_sloc",
        "observed": 80.0,
        "threshold": 50.0,
        "direction": "higher_is_worse",
        "unit": "SLOC",
        "occurrences": 1
      },
      "detail": "human-readable producer text"
    }
  ]
}
```

`total_violations` is the sum of `anchor_count` and keeps the row-count meaning
consumed by `quality_ratchet_gate`. `unique_identities` equals the length of
`violations`. `by_severity` equals the severity-weighted anchor sums. Every
stored `id` must equal the hash recomputed from its identity fields. Any
mismatch rejects the whole baseline as UNMEASURED.

Legacy v2 baselines are rejected because their measurement values were embedded
in the fingerprint string. Migration is atomic with the producer change.

## 5. Zero State

An empty active list is always invalid. A true zero baseline is expressed with
an explicit state:

```json
{
  "version": 3,
  "schema": "nimtry.baseline.v3",
  "fingerprint_policy": "nimtry-identity-v1",
  "state": "zero",
  "total_violations": 0,
  "unique_identities": 0,
  "violations": [],
  "zero_proof": {
    "source_file_count": 1321,
    "compiler_version": "2.2.10",
    "measured_at": "2026-12-20T00:00:00+09:00",
    "measured_head_sha": "0123456789abcdef0123456789abcdef01234567"
  }
}
```

The parser and the Makefile predicate accept zero state only when the proof
carries a positive `source_file_count`, non-empty compiler and time fields, and
a 40-character lowercase hexadecimal commit id. The producer itself keeps the
zero-yield guard, so a scan that read no modules cannot prove zero. When a zero
baseline is active, any observed violation is a new identity and fails; an
empty scan passes only through the normal zero-yield-safe path.

## 6. Rename and Move Policy

Identity is anchored to the canonical file path and the stable subject. A file
rename, module move, or function rename therefore closes the old identity and
opens a new identity. The gate deliberately fails closed on the new identity.
The migration path is an explicit baseline re-anchor in the same change, with a
recorded explanation and no increase in total occurrences. Git rename detection
is similarity based and heuristic, so the gate does not infer identity from it;
see the official Git diff options documentation for `--find-renames` and its
default 50 percent similarity index. A future alias table would require a
protocol version increase and is not part of v3.

## 7. Operator Commands

- `bin/nimtry --update-baseline src/` writes a deterministic v3 ledger sorted by
  identity fields. It never merges or preserves stale entries.
- `bin/nimtry --diff-baseline src/` prints new, worsened, improved, resolved,
  and stable identity counts without gating.
- `bin/nimtry src/` fails on any new identity or worsened measurement and logs
  the improved and resolved counts on success.
- `make nimtry-baseline-check` validates schema, identity hashes, anchor sums,
  severity totals, and the zero-state proof before the gate runs.

## 8. References

- For Nim language rules on functions, effects, and side effects, consult the official Nim manual at https://nim-lang.org/docs/manual.html.
- For JSON parsing and serialization behavior, consult the official Nim JSON module documentation at https://nim-lang.org/docs/json.html.
- Git diff options (rename detection): https://git-scm.com/docs/diff-options
- Local contract: `docs/spec/nimtry_policy.md`
- Producer and loader: `src/gate/nimtry/nimtry_cli.nim`
- Baseline: `data/nimtry_baseline.json`
