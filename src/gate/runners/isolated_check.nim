import core/trusted/layer_declaration
axiomLayer "gate"
{.push raises: [].}
# axiomIoBoundary

## Ephemeral Worktree Guard - invariant isolated verification
##
## In an isolated git worktree, without changing the main Working Tree by even
## one bit, a quality-gate pattern that runs nim check.
##
## Core mechanism:
##   1. `git stash create` - capture uncommitted changes as a dangling commit (preserves WT)
##   2. `git worktree add --detach` - check out the captured commit into a temp directory
##   3. `nim check` - verify in the isolated environment
##   4. `defer` - deterministic cleanup regardless of exceptions
##
## Prior work: tools/debug/gate_replay.nim (per-commit worktree pattern)
## This implementation: stash-based snapshot (includes current changes)

import std/os
import std/osproc
import std/sequtils
import std/strutils
import std/times
import std/monotimes
import std/posix # for sleep()

type
  IsolatedCheckResult* = object
    ok*: bool
    output*: string
    elapsedMs*: int

proc safeExecCmd(cmd: string): tuple[output: string, exitCode: int] =
  ## execCmdEx wrapper that never raises — returns (-1) on OS/IO error.
  try:
    execCmdEx(cmd)
  except CatchableError:
    ("", -1)

proc runIsolatedNimCheck*(
  files: seq[string];
 targetCommit: string = "HEAD"
): IsolatedCheckResult =
  ## Perform isolated verification without changing the main Working Tree by even one bit.
  ## Capture even uncommitted changes (Staged + Unstaged) with git stash create
  ## and inject them into the worktree. Use cd + relative paths so nim.cfg/config.nims are recognized.
  let start = getMonoTime()
  let pid = getCurrentProcessId()
  let tmpWorktree = getTempDir() / "axiom-isolated-gate-" & $pid & "-" & $getMonoTime().ticks

  # 1. Capture uncommitted changes (preserves working tree)
  #    git stash create = creates a dangling commit, no WT rollback
  var commitToVerify = targetCommit
  if targetCommit == "HEAD":
    let (stashOut, stashCode) = safeExecCmd("git stash create")
    let cleanSha = stashOut.strip()
    if stashCode == 0 and cleanSha.len > 0:
      commitToVerify = cleanSha

  # 2. Clean up any leftover worktrees
  if dirExists(tmpWorktree):
    discard safeExecCmd("git worktree remove --force " & tmpWorktree.quoteShell & " 2>/dev/null")
    discard safeExecCmd("git worktree prune 2>/dev/null")

  # 3. Create the isolated worktree (detach = no branch reference, dangling commit usable)
  let (_, addCode) = safeExecCmd(
    "git worktree add --force --detach " & tmpWorktree.quoteShell & " " & commitToVerify & " 2>&1")
  if addCode != 0:
    return IsolatedCheckResult(ok: false, output: "worktree creation failed", elapsedMs: 0)

  defer:
    # Deterministic cleanup - always runs regardless of exceptions (Nim defer = finally)
    # Retry to handle transient deletion failures from file-system locks/process usage
    for attempt in 1 .. 3:
      discard safeExecCmd("git worktree remove --force " & tmpWorktree.quoteShell & " 2>/dev/null")
      discard safeExecCmd("git worktree prune 2>/dev/null")
      if not dirExists(tmpWorktree):
        break
      if attempt < 3:
        sleep(100 * attempt)  # exponential backoff: 100ms, 200ms

  # 4. nim check in the isolated environment
  #    Enter via cd -> ensure nim.cfg/config.nims project context is recognized
  #    Use relative paths -> avoid cache/config confusion from absolute paths
  let filesQuoted = files.mapIt(it.quoteShell).join(" ")
  let (output, exitCode) = safeExecCmd(
    "cd " & tmpWorktree.quoteShell & " && nim check " & filesQuoted & " 2>&1")

  let elapsed = int((getMonoTime() - start).inMilliseconds)
  IsolatedCheckResult(ok: exitCode == 0, output: output, elapsedMs: elapsed)

{.pop.}
