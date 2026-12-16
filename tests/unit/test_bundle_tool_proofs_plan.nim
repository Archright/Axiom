## Unit tests for the proofs-payload assembly plan of tools/release/bundle_tool.
##
## Regression for #1293: the v0.7.1 official Linux bundle's proofs/ directory failed
## `lake build` (default target) because the bundle's proofs/lakefile.lean declares
## GateInvariants and Generated as @[default_target] lean_libs, yet collectProofsPlan
## never copied their *.lean sources into the bundle.
##
## Covers:
##   (a) collectProofsPlan carries every proofs/GateInvariants*.lean and
##       proofs/Generated*.lean source (plus IR, unchanged).
##   (b) removing a required source from the repo root makes the plan FAIL CLOSED
##       with a reason naming the missing file.
##   (c) defaultTargetLibRoots parses the lakefile's @[default_target] lean_lib roots,
##       and missingDefaultTargetRoots trips when such a root is not carried — so a
##       newly added default_target lib whose sources are omitted fails assembly
##       instead of producing an unbuildable bundle.
##
## Run: nim c -r --hints:off --path:src --path:<checksums> \
##        --skipParentCfg --skipProjCfg tests/unit/test_bundle_tool_proofs_plan.nim

import std/[unittest, os, osproc, strutils, sequtils, sets, tables]
import ../../tools/release/bundle_tool

const
  # Mirrors tools/release/bundle_tool.nim's non-exported plan constants.
  LibSourceDirs = ["proofs/IR", "proofs/GateInvariants", "proofs/Generated"]
  BuiltDirSuffix = ".lake/build/lib/lean/IR"

proc repoRoot(): string =
  currentSourcePath().parentDir.parentDir.parentDir

proc writeFixture(destRoot: string) =
  ## Mirror the tracked proofs/ source tree into a throwaway repo root sufficient for
  ## collectProofsPlan (all required + per-lib *.lean sources + lakefile + toolchain).
  let srcRoot = repoRoot() / "proofs"
  createDir(destRoot / "proofs")
  for dir in LibSourceDirs:
    let leaf = dir.extractFilename()
    createDir(destRoot / "proofs" / leaf)
    for f in walkFiles(srcRoot / leaf / "*.lean"):
      copyFile(f, destRoot / "proofs" / leaf / f.extractFilename())
  for rel in ProofsRequiredSources:
    let dest = destRoot / rel
    createDir(dest.parentDir())
    copyFile(repoRoot() / rel, dest)

proc builtDirFixture(destRoot: string): string =
  ## Fabricate a --proofs-dir with the mandatory built oolean.
  let built = destRoot / "proofsdir" / BuiltDirSuffix
  createDir(built)
  writeFile(built / "AxiomIRExpr.olean", "fixture")
  destRoot / "proofsdir"

proc selfExe(): string = getAppFilename()

let RepoRoot = repoRoot()
let LakefileText = readFile(RepoRoot / "proofs/lakefile.lean")

suite "bundle_tool proofs plan carries default_target sources (#1293)":

  test "plan includes every GateInvariants/Generated/IR *.lean source":
    let tmp = getTempDir() / ("bundle_proofsplan_" & $getCurrentProcessId())
    removeDir(tmp)
    createDir(tmp)
    defer: removeDir(tmp)
    writeFixture(tmp)
    let proofsDir = builtDirFixture(tmp)
    let plan = collectProofsPlan(tmp, proofsDir)
    let rels = plan.mapIt(it.rel).toHashSet()
    for dir in ["GateInvariants", "Generated", "IR"]:
      for f in walkFiles(RepoRoot / "proofs" / dir / "*.lean"):
        let rel = "proofs/" & dir & "/" & f.extractFilename()
        check rel in rels
    for root in ["proofs/GateInvariants.lean", "proofs/Generated.lean", "proofs/IR.lean",
                 "proofs/lakefile.lean", "proofs/lean-toolchain"]:
      check root in rels

  test "IR handling is unchanged: built oolean path is still carried":
    let tmp = getTempDir() / ("bundle_proofsplan_ir_" & $getCurrentProcessId())
    removeDir(tmp)
    createDir(tmp)
    defer: removeDir(tmp)
    writeFixture(tmp)
    let proofsDir = builtDirFixture(tmp)
    let plan = collectProofsPlan(tmp, proofsDir)
    let rels = plan.mapIt(it.rel).toHashSet()
    check "proofs/" & BuiltDirSuffix & "/AxiomIRExpr.olean" in rels

suite "bundle_tool proofs plan fails closed on a missing source (#1293)":

  test "removing a required GateInvariants source aborts naming the file":
    let tmp = getTempDir() / ("bundle_proofsplan_missing_" & $getCurrentProcessId())
    removeDir(tmp)
    createDir(tmp)
    defer: removeDir(tmp)
    writeFixture(tmp)
    let proofsDir = builtDirFixture(tmp)
    let missing = "proofs/GateInvariants/GateData.lean"
    removeFile(tmp / missing)
    # fail() quits the process; run the plan in a child so the test can assert it.
    let (outp, code) = execCmdEx("\"" & selfExe() & "\" __collect \"" & tmp & "\" \"" &
                                  proofsDir & "\"", options = {poStdErrToStdOut, poUsePath})
    check code != 0
    check outp.contains(missing)
    check outp.contains("required proofs source")

  test "removing proofs/Generated.lean aborts naming the file":
    let tmp = getTempDir() / ("bundle_proofsplan_missing_gen_" & $getCurrentProcessId())
    removeDir(tmp)
    createDir(tmp)
    defer: removeDir(tmp)
    writeFixture(tmp)
    let proofsDir = builtDirFixture(tmp)
    let missing = "proofs/Generated.lean"
    removeFile(tmp / missing)
    let (outp, code) = execCmdEx("\"" & selfExe() & "\" __collect \"" & tmp & "\" \"" &
                                  proofsDir & "\"", options = {poStdErrToStdOut, poUsePath})
    check code != 0
    check outp.contains(missing)
    check outp.contains("required proofs source")

suite "bundle_tool lakefile default_target guard fails closed":

  test "defaultTargetLibRoots parses the three default_target lean_libs":
    check defaultTargetLibRoots(LakefileText) == @["GateInvariants", "Generated", "IR"]

  test "real required set covers every default_target root (guard passes)":
    check missingDefaultTargetRoots(LakefileText, ProofsRequiredSources).len == 0

  test "a default_target root omitted from the carried set trips the guard":
    let carried = ProofsRequiredSources.filterIt(it != "proofs/Generated.lean")
    check missingDefaultTargetRoots(LakefileText, carried) == @["proofs/Generated.lean"]

  test "a newly added default_target lib without its source trips the guard":
    let augmented = LakefileText & "\n@[default_target]\nlean_lib NewProofs where\n  srcDir := \".\"\n"
    check missingDefaultTargetRoots(augmented, ProofsRequiredSources) == @["proofs/NewProofs.lean"]

  test "non-default_target lean_libs are not required":
    let withExe = LakefileText & "\nlean_lib NotDefault where\n  srcDir := \".\"\n"
    check missingDefaultTargetRoots(withExe, ProofsRequiredSources).len == 0

when isMainModule:
  # Child-process branch: exercise collectProofsPlan so fail()'s quit(1) surfaces as a
  # non-zero exit with its diagnostic (used by the fail-closed tests above).
  if paramCount() == 3 and paramStr(1) == "__collect":
    let plan = collectProofsPlan(paramStr(2), paramStr(3))
    echo "collected ", plan.len, " files"
    quit(0)
