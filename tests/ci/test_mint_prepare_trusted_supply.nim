## test_mint_prepare_trusted_supply.nim -- DEBT#556 / #699 contract.
##
## Subject: .github/workflows/certificate-mint.yml.
## prepare no longer consumes the admission lane build-base-artifacts artifact
## (self-attested manifest + artifact-supplied executable bytes). It resolves
## the trusted B supply exactly like publish (P3): B-layer exact-hit +
## --check-provenance, or a B-checkout make -f ci/checker.mk ci-compile-ax build.
##
## The test pins the negative substitution contract (no base-artifact token,
## download, extraction, attestation verification, or install in prepare) and
## executes the production supply run body verbatim against stubs:
##   * cache exact-hit + provenance pass -> cache path, no build;
##   * cache payload failing provenance -> purged, rebuilt from B checkout;
##   * cold build with HEAD != B -> fail-closed before make;
##   * cold build whose binary still fails provenance -> fail-closed.
##
## Linux-only: the production step is bash + coreutils and the workflow
## extraction uses python3 + PyYAML.

import std/[os, osproc, strutils, strtabs, unittest]

const
  MintRel = ".github/workflows/certificate-mint.yml"
  SupplyPrefix = "[mint] Trusted B supply"
  TestB = "0123456789abcdef0123456789abcdef01234567"
  OtherSha = "fedcba9876543210fedcba9876543210fedcba98"

proc repoRoot(): string =
  result = absolutePath(currentSourcePath())
  for _ in 0 ..< 3:
    result = result.parentDir()

proc pyRun(scriptBody: string; args: varargs[string]): tuple[outp: string; code: int] =
  let py = getTempDir() / ("mint_trusted_py_" & $getCurrentProcessId() & ".py")
  writeFile(py, scriptBody)
  var cmd = "python3 " & quoteShell(py)
  for a in args:
    cmd.add(" " & quoteShell(a))
  let (outp, code) = execCmdEx(cmd)
  result.outp = outp
  result.code = code
  removeFile(py)

proc extractSupplyRun(path: string): string =
  const Extract = """
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
steps = d['jobs']['prepare']['steps']
hits = [s for s in steps if (s.get('name', '') or '').startswith(sys.argv[2])]
if len(hits) != 1:
    sys.exit('expected exactly one step, got %d' % len(hits))
sys.stdout.write(hits[0].get('run', '') or '')
"""
  let (outp, code) = pyRun(Extract, path, SupplyPrefix)
  if code != 0:
    raise newException(ValueError, "supply step extraction failed: " & outp)
  result = outp

proc checkStructure(path: string): tuple[outp: string, code: int] =
  const Inspect = """
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
on = d.get(True)
if on is None:
    on = d.get('on')
wf = (on or {}).get('workflow_call') or {}
inputs = set((wf.get('inputs') or {}).keys())
for forbidden in ('baseArtifactId', 'baseArtifactDigest', 'baseManifestSha256',
                  'expectedSignerDigest'):
    assert forbidden not in inputs, 'forbidden input still declared: ' + forbidden
prep = d['jobs']['prepare']
perms = prep.get('permissions') or {}
assert 'attestations' not in perms, 'attestations permission still declared'
steps = prep.get('steps') or []
names = [str(s.get('name', '') or '') for s in steps]
assert not any('Consume admission' in n for n in names), 'retired consume step still present'
bodies = '\n'.join(str(s.get('run', '') or '') for s in steps)
for tok in ('admission-check-base-artifacts', 'base-artifacts', 'BASE_ARTIFACT',
            'MINT_BASEART', 'gh attestation verify'):
    assert tok not in bodies, 'prepare run body still references: ' + tok
hits = [s for s in steps if str(s.get('name', '') or '').startswith(sys.argv[2])]
assert len(hits) == 1, 'trusted B supply step count != 1'
supply = hits[0]
guard = str(supply.get('if', '') or '')
assert "steps.venue.outputs.venue == 'landing'" in guard, guard
assert "steps.slice-engine.outputs.scope_sl12 == 'true'" in guard, guard
body = str(supply.get('run', '') or '')
for tok in ('--check-provenance', 'ci-compile-ax', 'rev-parse HEAD',
            'steps.toolchain.outputs.b-cache-hit'):
    assert tok in body, 'supply body missing: ' + tok
for tok in ('unzip', 'ircheck', 'base-artifact', 'gh attestation'):
    assert tok not in body, 'supply body must not consume artifact bytes: ' + tok
assert 'rm -f' in body and 'bin/ax' in body, 'supply body does not purge residual bin/ax'
wt = [s for s in steps if str(s.get('uses', '') or '').endswith('setup-axiom-toolchain')]
assert len(wt) == 1, 'prepare toolchain call site count != 1'
w = wt[0]
assert (w.get('id') or '') == 'toolchain', 'toolchain step id != toolchain'
with_ = w.get('with') or {}
assert with_.get('provision-scope') == 'full', with_.get('provision-scope')
assert with_.get('skip-a-restore') == 'true', with_.get('skip-a-restore')
assert with_.get('cache-save-enabled') == 'false', with_.get('cache-save-enabled')
assert 'mbh_B' in str(with_.get('cache-build-source', '') or ''), 'cache-build-source'
idx_supply = steps.index(supply)
idx4 = [i for i, s in enumerate(steps)
        if str(s.get('name', '') or '').startswith('(4) Verify + normalize witness')]
assert len(idx4) == 1 and idx_supply < idx4[0], 'supply step must precede (4)'
print('OK')
"""
  result = pyRun(Inspect, path, SupplyPrefix)

proc writeExecutable(path, content: string) =
  writeFile(path, content)
  setFilePermissions(path, {fpUserRead, fpUserWrite, fpUserExec,
                            fpGroupRead, fpGroupExec,
                            fpOthersRead, fpOthersExec})

proc axStub(kind: string): string =
  let provExit = if kind == "good": 0 else: 1
  result = """#!/usr/bin/env bash
set -euo pipefail
printf '%s %s\n' "KIND" "$*" >> "$AX_STUB_LOG"
case "${1:-}" in
  --check-provenance) exit PROV_EXIT ;;
  --version) exit 0 ;;
  *) exit 0 ;;
esac
""".replace("KIND", kind).replace("PROV_EXIT", $provExit)

type
  SupplyResult = tuple[code: int, outp: string, axLog, makeLog, gitLog: string]

proc readOpt(path: string): string =
  if fileExists(path): readFile(path) else: ""

var caseCounter = 0

proc runSupply(body, hit, initialAx, makeAx, headSha: string): SupplyResult =
  inc caseCounter
  let td = getTempDir() / ("mint_supply_" & $getCurrentProcessId() & "_" & $caseCounter)
  let ws = td / "ws"
  let stubDir = td / "stub"
  createDir(ws / "bin")
  createDir(stubDir)

  let axLog = td / "ax.log"
  let makeLog = td / "make.log"
  let gitLog = td / "git.log"

  writeFile(td / "good_ax", axStub("good"))
  writeFile(td / "poison_ax", axStub("poison"))
  setFilePermissions(td / "good_ax", {fpUserRead, fpUserWrite, fpUserExec,
                                      fpGroupRead, fpGroupExec,
                                      fpOthersRead, fpOthersExec})
  setFilePermissions(td / "poison_ax", {fpUserRead, fpUserWrite, fpUserExec,
                                        fpGroupRead, fpGroupExec,
                                        fpOthersRead, fpOthersExec})

  if initialAx == "good":
    writeExecutable(ws / "bin" / "ax", axStub("good"))
  elif initialAx == "poison":
    writeExecutable(ws / "bin" / "ax", axStub("poison"))

  writeExecutable(stubDir / "git", """#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$GIT_STUB_LOG"
printf '%s\n' "$STUB_HEAD"
""")
  writeExecutable(stubDir / "make", """#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$MAKE_STUB_LOG"
case "$STUB_MAKE_MODE" in
  good) cp "$STUB_GOOD_AX" "$GITHUB_WORKSPACE/bin/ax" ;;
  poison) cp "$STUB_POISON_AX" "$GITHUB_WORKSPACE/bin/ax" ;;
  none) exit 0 ;;
  *) exit 99 ;;
esac
chmod +x "$GITHUB_WORKSPACE/bin/ax"
""")

  let patched = body.replace("${{ steps.toolchain.outputs.b-cache-hit }}",
                             "${TEST_B_CACHE_HIT}")
  let script = td / "supply.sh"
  writeFile(script, "#!/usr/bin/env bash\ncd \"$GITHUB_WORKSPACE\"\n" & patched)

  var env = newStringTable(modeCaseSensitive)
  for k, v in envPairs():
    env[k] = v
  env["PATH"] = stubDir & ":" & getEnv("PATH")
  env["GITHUB_WORKSPACE"] = ws
  env["B"] = TestB
  env["TEST_B_CACHE_HIT"] = hit
  env["STUB_HEAD"] = headSha
  env["STUB_MAKE_MODE"] = makeAx
  env["STUB_GOOD_AX"] = td / "good_ax"
  env["STUB_POISON_AX"] = td / "poison_ax"
  env["AX_STUB_LOG"] = axLog
  env["MAKE_STUB_LOG"] = makeLog
  env["GIT_STUB_LOG"] = gitLog

  let (outp, code) = execCmdEx("bash " & quoteShell(script), env = env)
  result.code = code
  result.outp = outp
  result.axLog = readOpt(axLog)
  result.makeLog = readOpt(makeLog)
  result.gitLog = readOpt(gitLog)
  removeDir(td)

when not defined(windows):
  suite "mint prepare trusted B supply (DEBT#556 / #699)":
    setup:
      let workflowPath = repoRoot() / MintRel
      let body = extractSupplyRun(workflowPath)

    test "prepare declares no base-artifact input, permission, or execution path":
      let r = checkStructure(workflowPath)
      if r.code != 0:
        checkpoint(r.outp)
      check r.code == 0

    test "cache exact-hit + provenance passes -> cache path, no build":
      let r = runSupply(body, "true", "good", "good", TestB)
      check r.code == 0
      check "cache-exact-hit(provenance-verified)" in r.outp
      check "B-checkout-build" notin r.outp
      check r.makeLog.len == 0
      check "good --check-provenance" in r.axLog
      check "good --version" in r.axLog

    test "cache payload failing provenance is rejected and rebuilt from B":
      let r = runSupply(body, "true", "poison", "good", TestB)
      check r.code == 0
      check "B-checkout-build(ci-compile-ax)" in r.outp
      check "ci-compile-ax" in r.makeLog
      check "rev-parse HEAD" in r.gitLog
      check "poison --version" notin r.axLog
      check "good --version" in r.axLog

    test "cold build refuses workspace HEAD != B before make":
      let r = runSupply(body, "false", "", "good", OtherSha)
      check r.code != 0
      check "workspace HEAD != B" in r.outp
      check r.makeLog.len == 0

    test "cache miss builds from B checkout and succeeds after provenance":
      let r = runSupply(body, "false", "", "good", TestB)
      check r.code == 0
      check "B-checkout-build(ci-compile-ax)" in r.outp
      check "ci-compile-ax" in r.makeLog
      check "good --version" in r.axLog

    test "cold build output failing provenance fails closed":
      let r = runSupply(body, "false", "", "poison", TestB)
      check r.code != 0
      check "failed --check-provenance against B" in r.outp
      check "ci-compile-ax" in r.makeLog
else:
  echo "test_mint_prepare_trusted_supply: SKIP (requires bash/python3; Linux CI lane)"
