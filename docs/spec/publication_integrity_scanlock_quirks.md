# Publication-integrity ScanCode supply lock (requirements-scancode.txt)

> **Status**: data artifact + generation record for issue #417. The lock **IS consumed**:
> `.github/workflows/publication-integrity.yml:250` (step) runs
> `pip install --quiet --require-hashes -r tools/ci/requirements-scancode.txt` (`:254-255`),
> landed by PR #608 (commit `e6c7304b`). The lock is additionally validated fail-closed by
> `publication_dependency_eval.nim` under `security-policy.yml:119-120` `supplyChainPins`
> (PR #606). Both the install and the validation are landed facts on `main`.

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
- **Consumed in CI** (`publication-integrity.yml:254-255`, landing venues only). The lock is
  now exercised on every `merge_group|schedule|workflow_dispatch` run; the remaining evidence
  step is to record the first post-#608 `merge_group` run id per the protocol below.

## Applied wiring (PR #608, commit `e6c7304b` — landed on `main`)

Before (pre-#608) the `[tool]` step installed unpinned:

```yaml
      - name: "[tool] scancode-toolkit 32.5.0 + pluggy 1.5.0 (venv, pinned)"
        run: |
          set -euo pipefail
          python3 -m venv "$RUNNER_TEMP/scancode-venv"
          "$RUNNER_TEMP/scancode-venv/bin/pip" install --quiet \
            'scancode-toolkit==32.5.0' 'pluggy==1.5.0'
          "$RUNNER_TEMP/scancode-venv/bin/scancode" --version
```

As landed (`publication-integrity.yml:250-255`), the step installs from the hash lock:

```yaml
      - name: "[tool] scancode-toolkit 32.5.0 + pluggy 1.5.0 (venv, hash-pinned)"
        run: |
          ...
          "$RUNNER_TEMP/scancode-venv/bin/pip" install --quiet --require-hashes \
            -r tools/ci/requirements-scancode.txt
```

The install is landing-venue only (shards run on `merge_group|schedule|workflow_dispatch`), so it
cannot be exercised on `pull_request`; the `requirements-scancode.txt` path is resolved from the
checkout root, and `--require-hashes` fails closed on any missing/mismatched artifact.

## Verification protocol (post-wiring)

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

- This lock closes **#417 part 2** (hash pinning) mechanically; the consuming install landed in
  PR #608 (`publication-integrity.yml:254-255`). **#417 part 1** (`script_hash` the executed body
  vs cache-key identity) is a separate `setup-axiom-toolchain/action.yml` change and is **not**
  addressed here.
- Enforcement is now present: `publication_dependency_eval.nim` validates the lock fail-closed
  under `security-policy.yml:119-120` `supplyChainPins` (PR #606), so a lock violation fails a
  required check rather than remaining a passive data artifact.
- `tools/ci/**` and `docs/spec/**` are PRODUCT (not trustSurface, not closure); the original lock
  addition needed no epoch and no break-glass. The consuming workflow wiring (`.github/`) was a
  trustSurface change and landed through the audited lane (PR #608).
