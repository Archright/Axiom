# Ruleset Bypass Window Records

This directory is the canonical repository location for per-window records created under the ruleset bypass window record protocol defined in `docs/spec/ruleset_bypass_window_record.md` (issue #700 / DEBT#560).

Each completed bypass rotation is stored as one JSON file named `<rulesetId>-<expectedMergeSha>.json` in this directory. The record is written in phase `pre_activation` before the ruleset activation request is sent, and is completed in phase `restored` after the restore readback shows `bypass_actors: []`.

No historical window record is backfilled into this directory. The historical windows are documented in `docs/evidence/accepted_gap_700_ruleset_bypass_window_record_2026-12-04.md` and `docs/evidence/ruleset_27097366_bypass_window_reconstruction_2026-12-04/README.md`. At protocol installation on 2026-12-19 this directory contains zero JSON records because no bypass rotation has started after the protocol was introduced.

Use `ruleset_bypass_window_record pre` before activation, `ruleset_bypass_window_record complete` after restore, and `ruleset_bypass_window_record verify --records docs/evidence/ruleset_bypass_windows` before committing a completed record. The Makefile gate `check-bypass-window-records` runs the same verification over every JSON file in this directory and fails closed on any incomplete or inconsistent record.
