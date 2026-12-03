## Canonical verification_scope.lock resolution (productization contract §1b).
##
## The defect this closes: the engine, report, baseline and scope check each
## resolved the scope lock differently ("dual lock" cognitive load). The single
## rule is: seeded `$AXIOM_STATE_DIR/data` first, then the resolved repo/bundle
## root, then the legacy process CWD. This test pins the candidate order and
## the first-existing pick, including the fail-closed first-candidate return.

import std/[os, unittest]
import core/utils/repo_root

proc freshTree(tag: string): string =
  result = getTempDir() / ("axiom_scope_lock_" & tag & "_" & $getCurrentProcessId())
  if dirExists(result):
    removeDir(result)
  createDir(result)

proc writeLock(base, name: string): string =
  let dataDir = base / "data"
  createDir(dataDir)
  result = dataDir / "verification_scope.lock"
  writeFile(result, name)

suite "canonical scope lock resolution (§1b)":

  test "scopeLockCandidates order; empty stateDir is omitted":
    let base = freshTree("order")
    defer: removeDir(base)
    let state = base / "state"
    let root = base / "root"
    let cwd = base / "cwd"
    let stateLock = writeLock(state, "")
    let rootLock = writeLock(root, "")
    let cwdLock = writeLock(cwd, "")

    check scopeLockCandidates(state, root, cwd) == @[stateLock, rootLock, cwdLock]
    check scopeLockCandidates("", root, cwd) == @[rootLock, cwdLock]

  test "resolve prefers state, then root, then cwd, then first candidate":
    let base = freshTree("precedence")
    defer: removeDir(base)
    let state = base / "state"
    let root = base / "root"
    let cwd = base / "cwd"
    let stateLock = writeLock(state, "state")
    let rootLock = writeLock(root, "root")
    let cwdLock = writeLock(cwd, "cwd")

    check resolveEffectiveScopeLockPath(state, root, cwd) == stateLock
    removeFile(stateLock)
    check resolveEffectiveScopeLockPath(state, root, cwd) == rootLock
    removeFile(rootLock)
    check resolveEffectiveScopeLockPath(state, root, cwd) == cwdLock
    removeFile(cwdLock)
    # Fail-closed: no candidate exists -> the first candidate path.
    check resolveEffectiveScopeLockPath(state, root, cwd) == stateLock

  test "empty stateDir resolves an existing root lock":
    let base = freshTree("rootfallback")
    defer: removeDir(base)
    let root = base / "root"
    let cwd = base / "cwd"
    let rootLock = writeLock(root, "root")
    discard writeLock(cwd, "cwd")

    check resolveEffectiveScopeLockPath("", root, cwd) == rootLock

  test "empty stateDir with no locks fails closed on the root candidate":
    let base = freshTree("empty")
    defer: removeDir(base)
    let root = base / "root"
    let cwd = base / "cwd"
    createDir(root / "data")
    createDir(cwd / "data")

    check resolveEffectiveScopeLockPath("", root, cwd) ==
      root / "data" / "verification_scope.lock"
