# ScanCode supply lock - on-runner consumption evidence (#417)

> **Purpose**: record the observed, on-runner proof that the ScanCode hash lock
> (`tools/ci/requirements-scancode.txt`) is actually consumed under
> `pip install --require-hashes` at a landing venue. This is the #417 "positive
> landing" evidence step; the consuming wiring itself landed in PR #608
> (`e6c7304b`) and the fail-closed validation in PR #606 (`940ddf0e`).

## Observation

- Workflow: `publication-integrity`
- Run id: **46454950440** (event = `merge_group`, conclusion = `success`)
- Observed SHA: `9b3b9d52` (current `main`)
- Date: 2026-11-30T15:50:32Z
- Jobs: `license-scan-shards (0..4)` all `success`; `license-scan` `success`.

### Log lines (license-scan-shards (2), `[tool]` step)

```
"$RUNNER_TEMP/scancode-venv/bin/pip" install --quiet --require-hashes \
  -r tools/ci/requirements-scancode.txt
"$RUNNER_TEMP/scancode-venv/bin/scancode" --version
ScanCode version: 32.5.0
ScanCode Output Format version: 4.1.0
SPDX License list version: 3.27
```

The `[tool]` step name at this run is `scancode-toolkit 32.5.0 + pluggy 1.5.0
(venv, hash-pinned)` (pre-#608 it was `... (venv, pinned)` and installed
unpinned). Resolution to `32.5.0` under `--require-hashes` proves the lock's
`--hash=sha256:` entries matched the downloaded artifacts.

## Lock facts (frozen record)

- `sha256(tools/ci/requirements-scancode.txt)` = `dc1312ae879ecca88b17b897041e06bf4192a0f08657a21901a6956dace7c712`
- `grep -c -- '--hash=sha256:'` = **80** (full transitive closure of
  `scancode-toolkit==32.5.0` + `pluggy==1.5.0` for CPython 3.12 / manylinux x86_64).

## What this closes and what remains

- Closes the #417 "positive landing" observation: the lock is exercised on
  `merge_group` and a hash mismatch would fail closed (pip `--require-hashes`).
- Negative-landing demonstration (remove one `--hash`, observe FAIL) is the
  second half of the verification protocol and is **not** performed here (it
  would require a throwaway branch push of an intentionally broken lock); it is
  recorded as a follow-up, not a gap in the positive proof above.
- Independent fail-closed validation of the lock content is enforced by
  `publication_dependency_eval.nim` under `compliance/policy/security-policy.yml`
  `supplyChainPins` (PR #606).

## Classification

`docs/evidence/**` is PRODUCT (not trustSurface/App-17, not closure): this
record needs no epoch and no break-glass. It documents an already-landed fact.
