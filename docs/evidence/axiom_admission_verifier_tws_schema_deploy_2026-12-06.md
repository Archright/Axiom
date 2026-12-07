# Axiom admission verifier — trustedWriterJobs schema deployment record (2026-12-06)

## Status

- Deployed and verified. This is the `docs/evidence/` record required by
  `docs/spec/385_trusted_writer_jobs_design.md` §7 (Completion Evidence) for the
  App accepted-schema extension step in §0.2.
- Rotation 1 (`trustedWriterJobs: []` landing, spec §0.3) remains **UNEXECUTED**.
- Rotation 3 (granting the measured three job writers, spec §0.5) remains
  **UNEXECUTED**.
- This record changes no code, workflow, config, App, ruleset, or runtime path.

## Supersession (2026-12-07)

- Rotation 1 has landed via PR #1069, merge `5baaa292`; `config/trusted_writer_set.json` on `main` contains `trustedWriterJobs: []`.
- The statements at `:8` ("Rotation 1 ... UNEXECUTED") and at `:119` and `:123-125` are superseded by that landing. Rotation 3 remains unexecuted.
- The live runbook is `docs/spec/385_trusted_writer_jobs_design.md` §0.3/§0.5.

## Authority

- App owner: GitHub user `wintrover` (owner of App `5795152`,
  `axiom-admission-verifier`).
- The deployment was performed on 2026-12-06 under explicit user/App-owner
  authority.
- The App accepted-schema extension is an out-of-tree action (spec §0.2); this
  repository cannot execute it.

## Deployed artifact

| Field | Value |
|---|---|
| App | `5795152` (`axiom-admission-verifier`) |
| Platform | Cloudflare Worker |
| Deployed version | `49f54bc4-092f-4661-9b5e-43129ad939ee` |
| Revision | `2026-12-06.1-tws-schema` |
| Rollback version | `dc3e280c-e997-4394-a720-86a0dcceb342` |
| Health endpoint | `https://axiom-admission-verifier.wintrover.workers.dev/health` |

The version IDs are the App-owner deployment identifiers. The health endpoint
does not expose the version UUID; it exposes the revision string and app id
(observed below).

## Verification

Health check observed on 2026-12-06 (`Date: Sun, 06 Dec 2026 14:35:27 GMT`):

```text
HTTP 200
{
 "ok": true,
 "check": "admission-check",
 "workflow": ".github/workflows/admission-gate-v2.yml",
 "mode": "base-anchored",
 "rev": "2026-12-06.1-tws-schema",
 "app_id": "5795152"
}
```

Command:

```powershell
Invoke-WebRequest -Uri "https://axiom-admission-verifier.wintrover.workers.dev/health" -UseBasicParsing
```

The response reported HTTP 200, `app_id=5795152`, and
`rev=2026-12-06.1-tws-schema`.

## Probe evidence

Probe PR: [#1064](https://github.com/Archright/Axiom/pull/1064)
(`probe: App accepted schema for trustedWriterJobs`). State `CLOSED`, not
merged; the head branch `probe/app-schema-tws-2026-12-06` is deleted (GitHub
branches API returns HTTP 404).

| Field | Value |
|---|---|
| Head | `5d3f1e03b2dd0733de35c8cd125155cf68a0c75a` |
| Base | `45db99941cb99070b104b33e8aa89603657e3a54` |
| Change | add `"trustedWriterJobs": []` to `config/trusted_writer_set.json` (only file touched) |

App check run:

| Field | Value |
|---|---|
| Check run id | `146068052021` |
| Check name | `admission-check` |
| App | `5795152` (`axiom-admission-verifier`) |
| Conclusion | `success` |
| Started / completed (GitHub API) | `2026-12-06T11:40:43Z` / `2026-12-06T11:44:34Z` |
| Workflow run | `47645079950` (`.github/workflows/admission-gate-v2.yml`, event `pull_request`, conclusion `success`, created `2026-12-06T11:40:39Z`) |

Check output, verbatim:

```text
venue=pull_request
head=5d3f1e03b2dd0733de35c8cd125155cf68a0c75a
base=45db99941cb99070b104b33e8aa89603657e3a54
run=47645079950 attempt=1 conclusion=success
evaluated_commit=5d3f1e03b2dd0733de35c8cd125155cf68a0c75a
trust_surface=PASS — venue=pull_request manifest_ref=45db999 touched=1 manifest_touched=1 diff_base=45db999 reasons=none
reasons=none
ledger=not-required(preflight venue)
delivery=656d31fc-f16a-11f1-9851-4c305098169b
```

`reasons=none`. The `tws_new_field:trustedWriterJobs` reason that spec §0.2
required to disappear is absent from this output. The observed trust-surface
split (`touched=1 manifest_touched=1`) is the `config/trusted_writer_set.json`
change itself. The probe returned `PASS` with `reasons=none`, so the field was accepted; that is not a merge authorization, and the probe was closed unmerged.

## Scope / no-effect

- This PR is docs-only: it adds exactly one file,
  `docs/evidence/axiom_admission_verifier_tws_schema_deploy_2026-12-06.md`.
- `docs/evidence/` is not among the paths listed in
  `config/policy/trust_surface_manifest.json`; this file alters no trust-surface
  path.
- `.md` is a certified no-effect extension in
  `src/gate/proof_unit_catalog.nim` (`CertifiedNoEffectExtensions`), applied by
  `tools/ci/impact_closure_selector.nim` (`isCertifiedNoEffect`).
  `docs/evidence/` is not a carve-out there; the only docs carve-out is
  `docs/agents/`.
- No ruleset bypass was used for this evidence PR. No ruleset, App, workflow,
  config, or runtime path is modified.
- R1/R3 remain unexecuted; see Status.

## Residual risks

- R1 (empty expression slot) and R3 (three measured job grants) are not
  executed by this record; the in-tree trust-surface gate remains dormant on
  `trustedWriterJobs`.
- The probe demonstrates schema acceptance only; it grants no writer authority
  and could not merge (the trust surface was intentionally touched).
- Rollback availability is limited to the recorded worker version
  `dc3e280c-e997-4394-a720-86a0dcceb342`; rollback was not exercised here.
- The exact time-of-day of the Cloudflare deployment is **UNKNOWN** in this
  record; only the date (2026-12-06) and the version identifiers are recorded.
- Whether the App accepted schema is limited to `trustedWriterJobs` versus other
  latent fields is **UNKNOWN**; only the probe field is evidenced.

## References

- `docs/spec/385_trusted_writer_jobs_design.md` §0.2 (App accepted-schema
  probe), §0.3 (rotation 1), §0.5 (rotation 3), §7 (completion evidence)
- `docs/adr/0049-trusted-writer-jobs-field-decision.md`
- Probe PR: https://github.com/Archright/Axiom/pull/1064
- App check run: https://github.com/Archright/Axiom/runs/146068052021
- Workflow run: https://github.com/Archright/Axiom/actions/runs/47645079950
- Health endpoint: https://axiom-admission-verifier.wintrover.workers.dev/health
- `config/policy/trust_surface_manifest.json`
- `src/gate/proof_unit_catalog.nim` (`CertifiedNoEffectExtensions`)
- `tools/ci/impact_closure_selector.nim` (`isCertifiedNoEffect`)
