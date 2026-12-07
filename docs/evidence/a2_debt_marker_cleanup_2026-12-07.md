# A2 debt-marker cleanup — policy epoch and marker reconciliation (2026-12-07)

Base: `origin/main` `3697287e77757e552a7e5b9527ffaa4b3e9bb876` (A1 merge).
Policy epoch: PR #1082 merged as `cc73f55e1aafc391f33a9396ef994c12c4d31dd4`.

## Scope

A2 closes the reconciler gap measured on `main@3697287e`: 18 `state-mismatch`
findings (markers pointing at closed issues) and 24 `alias-mismatch` findings
(legacy `DEBT#` spellings). Six of the aliases belonged to open issues and were
canonicalized; eighteen stale markers belonged to closed issues and were
removed. Four of the removed markers were double-bound `QUIRK(DEBT#...)` pairs
whose obligation had already been discharged and separately documented, so the
comment and the pragma were removed together.

## Policy epoch (two-stage landing)

`config/repository_surface.json` v114 -> v115 (PR #1082) registers the exact
`debt-marker-cleanup` group and classifies the eight `src/gate/**` paths the
marker removal must touch. The policy PR changed no code. Because
`config/repository_surface.json` is an App trust-surface member, the App
verifier returned `trust_surface=FAIL` at the PR head by design, and the landing
used the audited break-glass lane.

Break-glass observation for PR #1082 (head
`05365e206cfbf82cbf390a5c7de95e673e0a695b`): rulesets `27097366` and `27525972`
were snapshotted with `bypass_actors=[]`, temporarily given the operator bypass
actor `53123826` with `bypass_mode=always`, and merged with the one-shot command
`gh pr merge 1082 --merge --admin --match-head-commit 05365e20`. Both rulesets
were restored from the pre-change bodies in a `finally` block. Post-restore
readback: both `bypass_actors=[]`, both `current_user_can_bypass=never`, and the
full `rules` arrays are identical to the snapshots. Native merge commit
`cc73f55e1aafc391f33a9396ef994c12c4d31dd4` at `2026-12-07T09:18:40Z`. No epoch
rotation was performed or required: the PR changed neither the
`trustedAdmissionWorkflowSha` anchors/membership nor the production execution
pin that ADR-0042 rotation governs.

## Marker reconciliation

Removed stale markers for closed issues: `DEBT#417`, `DEBT#418`, `DEBT#419`,
`DEBT#420`/`DEBT#673`, `DEBT#421`, `DEBT#422`, `DEBT#423`, `DEBT#427`,
`DEBT#429`, `DEBT#430`, `DEBT#433`, `DEBT#434`, `DEBT#447`, `DEBT#451`,
`DEBT#453`, `DEBT#454`, `DEBT#455`, `DEBT#471`, and the second `DEBT#417`
site in `memo.nim`.

Canonicalized open-issue aliases to the `#<issue>` form: `DEBT#416` -> `#672`
(`chc_build_result.nim`), `DEBT#426` -> `#674` (`config_loader.nim`),
`DEBT#428` -> `#675` (`anti_theater_gate.nim`), `DEBT#446` -> `#682`
(`source_fingerprint.nim`), `DEBT#448` -> `#683` (`cert_reconcile.nim`), and
`DEBT#563` -> `#701` (`quality_ratchet_gate.nim`).

The double-bound quirk pairs `DEBT#453`, `DEBT#454`, `DEBT#455`, and `DEBT#471`
were removed with their pragmas because the underlying quirk obligations were
already discharged and recorded in `docs/spec/artifact_determinism.md` and
`docs/spec/nim_const_context_path_type_quirk.md`, with behaviour pinned by
`tests/unit/test_const_context_path_type_quirk.nim`.

## Re-anchors

Removing the `DEBT#454` pragma line from `architecture_invariants.nim` changed
the invariant source, which is the input to two independent anchors. The
canonical acts were used rather than hand edits. `ax invariants sync` rewrote
`data/expected_invariant_hash.txt` to
`4e08b7a60e0547c54f92fa8126366033aee8cd8eac5ce533ce555c720302b651` and
appended the re-anchor event to the local audit log. `bin/merkle_hash` rewrote
`data/expected_merkle_root.txt` to
`1f283b02a15ab3c476384d4cabaa370915f57943f4226216d959b683ed2c2ee5`, and
`bin/hermetic_build` regenerated `data/axiom_manifest.json`.

The pragma line removal also moved the recorded `canonicalLeanKernelCheck`
surface metric from 106 to 105 effective SLOC. The architecture ratchet
(`bin/nimtry`) reported exactly one new fingerprint and one resolved
fingerprint, with 4138 stable: the same file, rule, and function, with an
improved reading. This is the class (iii) stale-anchor case defined by
`docs/evidence/nimtry_drift_23_classification_2026-10-16.md` and handled as in
`docs/evidence/drift_reanchor_2026-10-21.md`; the single baseline entry was
re-anchored in place (id and detail only, two changed lines), and no other
baseline entry moved.

Fourteen of the changed files are members of the trusted checker tree closure,
so their recorded values also required a re-anchor. The closure path set is
unchanged, which means the anchored path-set digest did not move. The derived
closure was produced from the branch head, and the canonical writer updated
only the changed value records in `config/trusted_checker_closure.json`. The
rotation pin preflight then reported that the pin at the branch head anchors
the derived closure.

The CI run also exposed a publication gate false positive: the national
language detector read the two machine-generated hexadecimal anchor files as
non-English prose. The classifier now excludes a whitespace-free hexadecimal
digest from prose units, matching the existing exclusion of pure code lines.
Unit tests pin the boundary: a digest line is skipped, a digest token inside a
sentence keeps the line, and a short hex-like token is not excluded.

## Verification

The debt marker gate scanned all remaining pragmas and reported six markers,
all of them valid, with no violation and no warning.

The issue reconciler was run with the same marker set and the live issue
snapshot. It reports no state mismatch and no alias mismatch after this change.
The unrelated buckets are unchanged: twenty-five open issues have no marker,
twenty-three resolutions are noncanonical, and two hundred thirty-five issues
carry an unknown classification. Those buckets are outside the A2 scope, so the
aggregate result stays not in sync by contract.

The local static gate union passed with twenty-four gates green, including the
marker grammar gate, the architecture ratchet, the import boundary scan, the
layer enforcement gate, and the layer negative fixtures. The release build
reported success for the product binary. The hermetic pre-build checks passed,
covering the invariant hash, the merkle root, the scope lock, the manifest
staleness check, and the type registry validation.

The architecture ratchet now reports no new fingerprint, no resolved
fingerprint, and four thousand one hundred thirty-nine stable fingerprints when
compared with the re-anchored baseline.

## Follow-ups (not in A2)

Residual reconciler buckets (`issueWithoutMarker`, `noncanonicalResolution`,
`unknownClassification`) and the advisory reconciler contract are unchanged.
The orphaned `audit_tooling_contract` retirement decision and the B/C phases
remain separate.