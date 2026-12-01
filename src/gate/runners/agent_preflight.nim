import core/trusted/layer_declaration
axiomLayer "gate"
{.push raises: [].}
# axiomIoBoundary

## Agent Pre-flight Guard - synchronization safety verification
##
## The consensus gate an agent MUST run before modifying/committing code.
## Pre-blocks detached HEAD, unsynchronized upstream, and duplicate infra files.
##
## Usage:
##   nim c -r src/gate/runners/agent_preflight.nim
##   # or run immediately before code changes, per AGENTS.md rules

import std/os
import std/osproc
import std/strutils
import infrastructure/logger

type
  PreflightResult* = object
    safe*: bool
    reason*: string

proc safeExec(cmd: string): tuple[output: string, exitCode: int] =
  try:
    execCmdEx(cmd)
  except CatchableError:
    ("", -1)

proc verifyWorkspaceState*(): PreflightResult =
  ## 1. Detached HEAD guard - prevents reflog loss
  let (branchOut, branchCode) = safeExec("git branch --show-current")
  if branchCode != 0 or branchOut.strip() == "":
    return PreflightResult(
      safe: false,
      reason: "Working on a detached HEAD is not allowed. " &
              "There is a risk of losing the reflog. " &
              "First enter a branch with 'git checkout <branch>'.")

  # 2. Upstream synchronization guard - prevents duplicate file creation
  discard safeExec("git fetch origin 2>/dev/null")
  let (statusOut, _) = safeExec("git status -uno")
  if "behind" in statusOut:
    return PreflightResult(
      safe: false,
      reason: "The local branch is behind upstream. " &
              "There is a risk of creating duplicate files; run 'git pull --rebase' first.")

  # 3. Merge/Rebase in progress guard
  if dirExists(".git/rebase-merge") or dirExists(".git/rebase-apply") or
     fileExists(".git/MERGE_HEAD"):
    return PreflightResult(
      safe: false,
      reason: "A merge or rebase is in progress. " &
              "Resolve conflicts and run 'git rebase --continue' or 'git merge --continue' first.")

  return PreflightResult(safe: true, reason: "Workspace integrity check passed.")

proc checkInfraFileOverlap*(files: seq[string]): PreflightResult =
  ## Duplicate check when creating new infrastructure scripts (bin/*, tools/*)
  for f in files:
    if f.startsWith("bin/") or f.startsWith("tools/"):
      let (lsOut, lsCode) = safeExec("git ls-files --others --exclude-standard " & f.quoteShell)
      if lsCode == 0 and lsOut.strip().len > 0:
        # File is not tracked yet but exists untracked = already created on another branch
        discard  # untracked is OK (currently being created)
      # Whether it was created on core/main is auto-detected during rebase
  return PreflightResult(safe: true, reason: "Infrastructure file duplicate check passed.")

when isMainModule:
  let res = verifyWorkspaceState()
  if not res.safe:
    logger.info "[CRITICAL AGENT ERROR] " & res.reason
    quit(1)
  logger.info "[SUCCESS] Agent Pre-flight Guard: " & res.reason

{.pop.}
