# Publication-integrity ScanCode supply lock (requirements-scancode.txt)

> **Status**: data artifact + generation record for issue #417. **The lock is NOT yet
> consumed.** The consuming change is `.github/workflows/publication-integrity.yml:216-222`,
> which is a `trustSurface` path (`config/policy/merge_admission.json`), so wiring it in is a
> break-glass / architect-approved step (see "Pending wiring"). This document does **not**
> claim the lock is enforced today; claiming otherwise would be Theater (AGENTS.md §0.9).

## What this is

`tools/ci/requirements-scancode.txt` is a pip **hash-checking-mode** lock for the `license-scan`
dimension's ScanCode toolchain (`scancode-toolkit==32.5.0` + the mandatory companion
`pluggy==1.5.0`). It pins the **full transitive closure** — 80 distributions as resolved on
2026-11-30 — each with a `--hash=sha256:...`. Under `pip install --require-hashes`, a missing
distribution, an unpinned requirement, or a hash mismatch fails closed (a pip feature, not a repo
invention: <https://pip.pypa.io/en/stable/topics/secure-installs/>).

## How it was generated (deterministic)

Target platform = the CI runner: `ubuntu-24.04` native x86_64, default `python3` = CPython 3.12
(`runs-on: [vars.CI_RUNNER_MAP.x64]`, `.github/workflows/publication-integrity.yml:206,211`).

```
pip download --only-binary=:all: \
  --platform manylinux2014_x86_64 --platform manylinux_2_17_x86_64 --platform manylinux_2_28_x86_64 \
  --python-version 3.12 --implementation cp --abi cp312 \
  --dest <dir> 'scancode-toolkit==32.5.0' 'pluggy==1.5.0'
# then: for every wheel, name==version + sha256sum, one pin per distribution
```

Determinism property: the artifact set for a given (index snapshot, platform, python) is fixed;
re-running the same command against the same wheel set yields byte-identical hashes. The
committed lock is the frozen record; it is not regenerated in CI.

## Verification status (honest)

- **Format:** every one of the 80 pins carries exactly one `--hash=sha256:` line; the file parses
  as `--require-hashes` input (`tools/ci/requirements-scancode.txt`).
- **Platform match:** 10 cp312-specific manylinux wheels + 70 pure-python `*-none-any` wheels;
  consistent with `ubuntu-24.04` / CPython 3.12 x86_64.
- **NOT yet run on the actual runner.** Because the workflow does not consume the lock yet, CI
  does not exercise it. The first `merge_group` run **after** the wiring change is the
  authoritative proof (see protocol below). Until that run, treat the lock as "cross-resolved,
  unverified-on-runner".

## Pending wiring (architect-approved trustSurface batch — NOT applied here)

`publication-integrity.yml:216-222` today:

```yaml
      - name: "[tool] scancode-toolkit 32.5.0 + pluggy 1.5.0 (venv, pinned)"
        run: |
          set -euo pipefail
          python3 -m venv "$RUNNER_TEMP/scancode-venv"
          "$RUNNER_TEMP/scancode-venv/bin/pip" install --quiet \
            'scancode-toolkit==32.5.0' 'pluggy==1.5.0'
          "$RUNNER_TEMP/scancode-venv/bin/scancode" --version
```

Target diff (apply inside the approved batch):

```diff
-          "$RUNNER_TEMP/scancode-venv/bin/pip" install --quiet \
-            'scancode-toolkit==32.5.0' 'pluggy==1.5.0'
+          LOCK="$GITHUB_WORKSPACE/tools/ci/requirements-scancode.txt"
+          test -s "$LOCK"
+          "$RUNNER_TEMP/scancode-venv/bin/pip" install --quiet --require-hashes -r "$LOCK"
```

`$GITHUB_WORKSPACE` is the checkout root (checkout at `:213-215`); `test -s` fails closed before
any install if the lock is missing/empty. Shards run only on `merge_group|schedule|workflow_dispatch`
(`:205`), so the install is landing-venue only — it cannot be exercised on `pull_request`.

## Verification protocol (after wiring)

1. Local fail-closed: `python3 -m venv /tmp/v && /tmp/v/bin/pip install --require-hashes -r
   tools/ci/requirements-scancode.txt` succeeds; delete one `--hash` line -> the same command
   fails closed ("Hashes are required ... but they are missing").
2. Positive landing: in the next `merge_group` run, open `license-scan-shards (N)` -> the
   `[tool]` step; record the run id and the `--require-hashes -r ...` log line + `scancode --version`.
3. Negative landing: on a throwaway branch remove one `--hash`, `workflow_dispatch`, observe the
   shard step FAIL -> `license-scan` 5-shard assertion FAIL -> aggregator `publication-integrity`
   FAIL/UNKNOWN (fail-closed via `publication_report.nim` job-result check). Capture the run id; revert.
4. Record lock `sha256` + `grep -c -- '--hash=sha256:'` count (=80) in `docs/evidence/`.

## Scope

- This lock closes **#417 part 2** (hash pinning) mechanically. **#417 part 1** (`script_hash`
  the executed body vs cache-key identity) is a separate `setup-axiom-toolchain/action.yml` change
  and is **not** addressed here.
- Enforcement wiring (making a required check *read and fail on* a supply-chain policy) is a
  separate architect decision — the lock alone is a data artifact, not a policy enforcement.
- `tools/ci/**` and `docs/spec/**` are PRODUCT (not trustSurface, not closure); this addition
  needs no epoch and no break-glass.
