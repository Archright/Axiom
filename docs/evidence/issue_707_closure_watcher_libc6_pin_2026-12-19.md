# Issue #707 / DEBT#570 remediation: closure-watcher libc6 reinstall installed-version pin (2026-12-19)

Status: evidence record for the #707 remediation PR.

- Issue: #707, also tracked as DEBT#570, at https://github.com/Archright/Axiom/issues/707
- Subject: `.github/workflows/closure-watcher.yml`, `Layer 3: destructive trigger (reinstall libc6)`
- Prior disposition: accepted / WONT_FIX ("pinning it would void the measurement")
- Related contract: ADR-0052 Amendment A1 Correction 2 (accepted-open WONT_FIX is canonical until fixed)

## 1. Defect and remediation

The runner-liveness probe reinstalled `libc6` with an unpinned package name:

`$SUDO apt-get install --reinstall -y libc6`

The accepted-exception rationale was that the call is a deliberate trigger for
needrestart's APT hook, not a supply installation, and that pinning would void the
measurement. The package name was still resolvable to whatever candidate the
archive offered at run time.

This change pins the reinstall to the exact installed `libc6` version measured from
the live dpkg database immediately before the transaction.

The workflow input description in `.github/workflows/closure-watcher.yml` now
documents the pinned install command form. The Layer 3 step reads the installed
package version from the dpkg database with `dpkg-query`, validates the version
string against a strict character allowlist, and then runs the package reinstall
command with the exact version suffix. When the installed version is empty or
malformed, the step fails closed before invoking the package manager and reports
the captured output as missing instead of silently ignoring it. The same-version
reinstall still triggers the needrestart package manager hook, and the existing
line capture is unchanged, preserving the measurement while removing the unpinned
supply resolution.

## 2. Verification contract

`tests/ci/test_closure_watcher_libc6_pin.nim` (registered in the Makefile
`test-unit` list) extracts the production step run body verbatim with PyYAML and
executes it against stubs for `dpkg-query`, `apt-get`, `pgrep`, `systemctl`,
`needrestart`, `sleep`, and `id`:

- `2.39-0ubuntu8.12` is passed verbatim as `install --reinstall -y
  libc6=2.39-0ubuntu8.12` and the NEEDRESTART capture output is still printed;
- `2.39-0ubuntu8.12+security1` stays pinned;
- an empty installed version exits non-zero before `apt-get` is called;
- an unsafe version (`2.39;rm -rf /`) exits non-zero before `apt-get` is called;
- the step body contains no unpinned `apt-get install --reinstall -y libc6 >` call.

## 3. Official references

- Debian `dpkg-query(1)` manual:
  https://manpages.debian.org/bookworm/dpkg/dpkg-query.1.en.html
- Debian `apt-get(8)` manual (package version selection and `--reinstall`):
  https://manpages.debian.org/bookworm/apt/apt-get.8.en.html
- Needrestart APT hook documentation (installed package hook invocation):
  https://github.com/liske/needrestart

## 4. Verification recorded on this branch

- The new test `tests/ci/test_closure_watcher_libc6_pin.nim` completed with 5 of 5 assertions passing.
- The workflow shell validator completed with no failures.
- The git access scanner completed with no findings.
- The trusted writer set verification completed with no findings.
- The architecture check completed with no violations.
- The quality gate check completed with no violations.
- The local static CI verification completed with all 28 declared static gates green.
- The reanchor pin check completed with no closure drift.

This record does not claim live runner execution of the reinstall step; the probe
remains workflow_dispatch-only and destructive on ephemeral runners by design.
