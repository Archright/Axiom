# Dependabot armer credential state and provisioning runbook (2026-12-01)

- **Nature**: observation record plus an operator runbook. No policy, workflow, or secret is modified by this document.
- **Observation time**: `2026-12-01` (UTC), live `Archright/Axiom`.
- **Observed `main`**: `05b8aa6e884a8211b641a7fb35f9793706767081`.
- **Recorder is not approver**: this record does not grant authority. Creating the GitHub App and depositing its private key remain human architect actions.

## 0. Conclusion

The Dependabot auto-merge armer is present and correct in code, but it cannot operate because its two Dependabot secrets are absent.

- `.github/workflows/dependabot-auto-merge.yml` reads `secrets.DEPENDABOT_APP_ID` and `secrets.DEPENDABOT_APP_PRIVATE_KEY` at lines 58-59 and 130-131.
- The guard at line 62 fails visibly with `exit 1` when either secret is empty. It does not arm silently.
- Live `GET /repos/Archright/Axiom/dependabot/secrets` returned `total_count: 0`.
- The repository Actions secret inventory contains `REARM_APP_PRIVATE_KEY` but no `DEPENDABOT_*` entry. A `pull_request` run authored by `dependabot[bot]` can read Dependabot secrets, not Actions secrets, so the existing Actions secret is not a substitute.
- `allow_auto_merge` is `true`. The merge-queue and ruleset path is unchanged.
- No Dependabot pull request was open at observation time, so the armer has had no end-to-end trigger to demonstrate.

No code change can close this gap. The missing input is a credential value that only the repository owner can create and deposit.

## 1. Why an App token is required

The armer enables auto-merge with:

```text
gh pr merge "$PR_URL" --auto --merge --match-head-commit "$HEAD_SHA"
```

The built-in `GITHUB_TOKEN` cannot enable auto-merge for a merge-queue branch. This repository measured the failure as `merge-queue-rearm` Q14 (arm success `0/16`), and the official behavior is the same. The workflow therefore mints a short-lived GitHub App installation token in the job with `actions/create-github-app-token`, pinned to the same commit as the other App-token consumers, and scopes the issuance to `pull-requests: write`.

The token is minted and consumed in the same job. The action's post step revokes it at job end.

## 2. Current credential inventory

| Item | Observed value | Meaning |
|---|---|---|
| `DEPENDABOT_APP_ID` (Dependabot secret) | absent | guard fails |
| `DEPENDABOT_APP_PRIVATE_KEY` (Dependabot secret) | absent | guard fails |
| `REARM_APP_ID` (Actions variable) | `5550340` | App `axiom-rearm` |
| `REARM_APP_PRIVATE_KEY` (Actions secret) | present, value not read | not readable by Dependabot runs |
| `allow_auto_merge` | `true` | auto-merge is enabled at repository level |
| Open Dependabot PRs | `0` | no current trigger |

`axiom-rearm` metadata (`GET /apps/axiom-rearm`): `contents: write`, `issues: write`, `metadata: read`, `pull_requests: write`; installation `repository_selection: all`.

## 3. Provisioning path A (recommended): dedicated App

Create a dedicated App so the credential at rest has only the permission the armer needs.

1. Create a GitHub App under `Archright`:
   - Name: `axiom-dependabot-armer` (or another unique name).
   - Homepage URL: any repository URL.
   - Webhook: inactive.
   - Repository permissions: `Pull requests: Read and write`; `Metadata: Read-only` (mandatory implicit permission).
   - No organization permissions and no account permissions.
2. Install the App on `Archright/Axiom` only.
3. Generate a private key. Keep the downloaded `.pem` outside the repository.
4. Deposit both values as Dependabot secrets:

```bash
gh secret set DEPENDABOT_APP_ID \
  --app dependabot \
  --repo Archright/Axiom \
  --body "<APP_ID>"

gh secret set DEPENDABOT_APP_PRIVATE_KEY \
  --app dependabot \
  --repo Archright/Axiom \
  < /path/to/axiom-dependabot-armer.private-key.pem
```

`--app dependabot` is required. A repository Actions secret with the same name is not visible to a `dependabot[bot]` run.

## 4. Provisioning path B (fallback): reuse `axiom-rearm`

This path removes the need to create a new App, but the App at rest is broader than the armer needs: it also holds `contents: write` and `issues: write`. The per-issuance token is narrowed to `pull-requests: write`, but the App's standing authority is unchanged.

Use this path only if the architect accepts that residual authority.

1. Obtain the private key for App `5550340` (`axiom-rearm`). If the original key is unavailable, generate a new key in the App settings; generating a key does not revoke the existing key.
2. Deposit the same two Dependabot secrets:

```bash
gh secret set DEPENDABOT_APP_ID \
  --app dependabot \
  --repo Archright/Axiom \
  --body "5550340"

gh secret set DEPENDABOT_APP_PRIVATE_KEY \
  --app dependabot \
  --repo Archright/Axiom \
  < /path/to/axiom-rearm.private-key.pem
```

## 5. Verification

1. Confirm the secret names:

```bash
gh api repos/Archright/Axiom/dependabot/secrets \
  --jq '.total_count, .secrets[].name'
```

Expected: `2`, then `DEPENDABOT_APP_ID` and `DEPENDABOT_APP_PRIVATE_KEY`.

2. Produce a Dependabot pull request. The documented manual trigger is the repository Dependabot UI (`Insights` -> `Dependency graph` -> `Dependabot` -> `Check for updates`). The weekly schedule also fires without a manual action.

3. Confirm the armer ran and armed:

```bash
gh run list --repo Archright/Axiom \
  --workflow=dependabot-auto-merge.yml --limit 5

gh pr view <PR_NUMBER> --repo Archright/Axiom \
  --json autoMergeRequest,mergeStateStatus,state
```

Expected: the `dependabot-arm` job succeeds; `autoMergeRequest.enabledBy` is the App identity, not a human; the PR enters the merge queue and lands as a native MERGE commit.

4. Acceptance criteria remain those of `docs/evidence/ci_epoch_record_2026-10-22-dependabot-automerge.md` step 9: App-enabled arm, zero human actor actions, native MERGE, no masking.

## 6. Boundaries

- Trust-surface files in a Dependabot diff are never armed. The job reads `config/policy/merge_admission.json` `.trustSurface[]` from `main` and fails closed if the policy cannot be read or parsed (`dependabot-auto-merge.yml:72-120`).
- Major updates remain manual; the arm step is limited to `semver-patch` and `semver-minor`.
- The job is not a required check and does not decide admission. GitHub rulesets, required checks, the merge queue, and the native MERGE commit remain the authority.

## 7. Rollback

Delete the two Dependabot secrets:

```bash
gh secret delete DEPENDABOT_APP_ID --app dependabot --repo Archright/Axiom
gh secret delete DEPENDABOT_APP_PRIVATE_KEY --app dependabot --repo Archright/Axiom
```

The guard then fails visibly on the next Dependabot pull request. If path A was used, also uninstall and delete the dedicated App. No workflow or policy rollback is required.
