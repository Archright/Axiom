## Epoch N+18 retirement contract (Evidence CAS / judgment-plan cutover).
##
## The retirement is legal only when the manifest names the retired slices and
## the engine removes exactly the scope keys those slices authorize. These are
## the negative controls the old non-decreasing ratchet lacked:
##   * a retiredSlices/catalog mismatch is FAIL;
##   * removing an active scope key without retirement attribution is FAIL;
##   * removing a retired key with the wrong retiredScopeKeys is FAIL.
##
## Retired slices do not participate in the engine firing set: a retired
## slice's historical step may be shared with a live slice (SL-15 reuses
## SL-03's witness-only step), so firing is not a retirement signal.

import std/[json, os, osproc, sequtils, sets, strutils, unittest]

import gate/slice_catalog
import ../../tools/ci/epoch_transaction_gate

proc repoRoot(): string =
  result = absolutePath(currentSourcePath())
  for _ in 0 ..< 3:
    result = result.parentDir()

proc runGit(dir, args: string): string =
  let (outp, code) = execCmdEx("git -C " & quoteShell(dir) & " " & args)
  doAssert code == 0, "git " & args & " failed: " & outp
  result = outp.strip()

proc freshDir(tag: string): string =
  result = getTempDir() / ("epoch_retire_" & tag & "_" & $getCurrentProcessId())
  if dirExists(result):
    removeDir(result)
  createDir(result)

proc copyEngineFixture(dst: string) =
  let src = repoRoot() / ".github" / "workflows"
  let dstWf = dst / ".github" / "workflows"
  createDir(dstWf)
  for name in ["admission-check.yml", "certificate-mint.yml",
               "runner-pool-acceptance.yml"]:
    copyFile(src / name, dstWf / name)

proc copyManifest(dst: string) =
  let dir = dst / "config" / "policy"
  createDir(dir)
  copyFile(repoRoot() / "config" / "policy" / "epoch_manifest.json",
           dir / "epoch_manifest.json")

proc initGit(dir: string) =
  discard runGit(dir, "init -q")
  discard runGit(dir, "config user.email epoch-retire@example.invalid")
  discard runGit(dir, "config user.name epoch-retire")
  discard runGit(dir, "config commit.gpgsign false")

proc commitAll(dir, msg: string): string =
  discard runGit(dir, "add -A")
  discard runGit(dir, "commit -q -m " & quoteShell(msg))
  result = runGit(dir, "rev-parse HEAD")

suite "epoch transaction gate retirement":
  test "catalog retires SL-15 and SL-18 only":
    var sl15, sl18, sl08: EpochSlice
    for s in SliceCatalog:
      case s.id
      of "SL-15": sl15 = s
      of "SL-18": sl18 = s
      of "SL-08": sl08 = s
      else: discard
    check sl15.retired
    check sl18.retired
    check not sl15.implemented
    check not sl18.implemented
    check sl15.retiredScopeKeys == @["sl15"]
    check sl18.retiredScopeKeys == @["sl15"]
    check not sl08.retired
    check sl08.implemented

  test "retiredSlices/catalog mismatch fails closed":
    let tmp = freshDir("manifest")
    defer: removeDir(tmp)
    copyEngineFixture(tmp)
    copyManifest(tmp)
    check manifestFailures(tmp).len == 0

    let p = tmp / "config" / "policy" / "epoch_manifest.json"
    var j = parseFile(p)
    j["retiredSlices"] = %*[]
    writeFile(p, $j)
    let fails = manifestFailures(tmp)
    check fails.anyIt(it.contains("retired") or it.contains("coverage gap"))

  test "removing an active scope key without retirement is rejected":
    let tmp = freshDir("active_scope")
    defer: removeDir(tmp)
    initGit(tmp)
    let rel = ".github/workflows/retirement_fixture.yml"
    createDir(tmp / ".github" / "workflows")
    writeFile(tmp / rel, """
steps:
  - name: [slice-engine] load
    if: steps.slice-engine.outputs.scope_sl08 == 'true'
jobs:
  x:
    if: needs.y.outputs.scope_sl08 == 'true'
""")
    let base = commitAll(tmp, "base")
    writeFile(tmp / rel, """
steps:
  - name: [slice-engine] load
jobs:
  x:
    if: always()
""")
    discard commitAll(tmp, "head")  # axiom:best-effort(fixture commit: the test owns its temp repo and asserts the gate result, not the commit result)
    let old = getCurrentDir()
    defer: setCurrentDir(old)
    setCurrentDir(tmp)
    let (ok, detail) = engineRepairScopeCounts("retirement_fixture.yml", base, "HEAD")
    check not ok
    check detail.contains("scope_sl08")

  test "retirement authorizes only its named scope key":
    let tmp = freshDir("retired_scope")
    defer: removeDir(tmp)
    initGit(tmp)
    let rel = ".github/workflows/retirement_fixture.yml"
    createDir(tmp / ".github" / "workflows")
    writeFile(tmp / rel, """
steps:
  - name: [slice-engine] load
    if: steps.slice-engine.outputs.scope_sl15 == 'true'
jobs:
  x:
    if: needs.y.outputs.scope_sl15 == 'true'
""")
    let base = commitAll(tmp, "base")
    writeFile(tmp / rel, """
steps:
  - name: [slice-engine] load
jobs:
  x:
    if: always()
""")
    discard commitAll(tmp, "head")  # axiom:best-effort(fixture commit: the test owns its temp repo and asserts the gate result, not the commit result)
    let old = getCurrentDir()
    defer: setCurrentDir(old)
    setCurrentDir(tmp)
    var allowed = initHashSet[string]()
    allowed.incl("sl15")
    let (ok, detail) =
      engineRepairScopeCounts("retirement_fixture.yml", base, "HEAD", allowed)
    check ok
    check detail.contains("retired keys 1")

  test "wrong retired key does not authorize another key's removal":
    let tmp = freshDir("wrong_key")
    defer: removeDir(tmp)
    initGit(tmp)
    let rel = ".github/workflows/retirement_fixture.yml"
    createDir(tmp / ".github" / "workflows")
    writeFile(tmp / rel, """
steps:
  - name: [slice-engine] load
    if: steps.slice-engine.outputs.scope_sl08 == 'true'
jobs:
  x:
    if: needs.y.outputs.scope_sl08 == 'true'
""")
    let base = commitAll(tmp, "base")
    writeFile(tmp / rel, """
steps:
  - name: [slice-engine] load
jobs:
  x:
    if: always()
""")
    discard commitAll(tmp, "head")  # axiom:best-effort(fixture commit: the test owns its temp repo and asserts the gate result, not the commit result)
    let old = getCurrentDir()
    defer: setCurrentDir(old)
    setCurrentDir(tmp)
    var allowed = initHashSet[string]()
    allowed.incl("sl15")
    let (ok, detail) =
      engineRepairScopeCounts("retirement_fixture.yml", base, "HEAD", allowed)
    check not ok
    check detail.contains("scope_sl08")