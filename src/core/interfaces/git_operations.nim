## Module: src/core/interfaces/git_operations.nim
## SSOT for git operations in Axiom.
##
## Two APIs:
##   1. `runGit` / `runGitEx` — thin wrappers over execCmdEx that PRESERVE
##      exact execCmdEx semantics (trailing newline, poStdErrToStdOut default).
##      These are the LEGACY-COMPATIBLE entry point for all git subprocess calls.
##   2. `LiveGitOps`, `DryRunGitOps`, `MockGitOps` — Result-based, IoC-driven
##      git operations for the composition root.
##
## Three implementations:
##   - LiveGitOps[E: IoExecutor] — delegates to an IoExecutor (injected)
##   - DryRunGitOps — logs commands without executing, always returns success
##   - MockGitOps — returns pre-configured results for testing

import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}
# axiomIoBoundary

import std/osproc
import std/strutils
import std/strtabs
import core/types/results
import core/interfaces/git_ops_hub
import core/interfaces/io_executor
import core/gate/git_snapshot
import core/gate/git_index_mtime_cache

export git_ops_hub.MergeStrategy, git_ops_hub.MergeResult, git_ops_hub.GitExitCode, git_ops_hub.GitError
export git_ops_hub.GitOperations, git_ops_hub.LiveGitOps, git_ops_hub.DryRunGitOps, git_ops_hub.MockGitOps
export git_ops_hub.findRealGit
export git_snapshot.newDryRunGitOps
export git_snapshot.merge, git_snapshot.rebaseOnto, git_snapshot.updateRef
export git_snapshot.worktreeAdd, git_snapshot.worktreeRemove, git_snapshot.isDirty
export git_snapshot.currentBranch, git_snapshot.revParse, git_snapshot.status, git_snapshot.listFiles
export git_index_mtime_cache.newMockGitOps
export git_index_mtime_cache.merge, git_index_mtime_cache.rebaseOnto, git_index_mtime_cache.updateRef
export git_index_mtime_cache.worktreeAdd, git_index_mtime_cache.worktreeRemove, git_index_mtime_cache.isDirty
export git_index_mtime_cache.currentBranch, git_index_mtime_cache.revParse, git_index_mtime_cache.status, git_index_mtime_cache.listFiles

# ---------------------------------------------------------------------------
# SSOT: runGit / runGitEx — canonical git subprocess invocation
# ---------------------------------------------------------------------------
# These are the ONE source of truth for shelling out to git.
# They preserve execCmdEx semantics exactly:
#   - trailing newline in output (do NOT strip)
#   - stderr merged into stdout by default (poStdErrToStdOut)
#   - exitCode returned, not raised

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc runGitEx*(gitExe: string; cmd: string; workingDir: string = "";
               env: StringTableRef = nil;
               options: set[ProcessOption] = {poStdErrToStdOut, poUsePath}): tuple[output: string, exitCode: int]
    {.raises: [CatchableError].} =
  ## Execute a git command preserving execCmdEx semantics.
  ## `gitExe` is the git binary path (use findRealGit() or "git").
  ## `cmd` is the full command string, e.g. "rev-parse --short HEAD".
  ## Returns `(output, exitCode)` exactly like execCmdEx.
  execCmdEx(gitExe & " " & cmd, workingDir = workingDir, env = env, options = options)

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc runGit*(cmd: string; workingDir: string = "";
             env: StringTableRef = nil;
             options: set[ProcessOption] = {poStdErrToStdOut, poUsePath}): tuple[output: string, exitCode: int]
    {.raises: [CatchableError].} =
  ## Execute a git command via the default `"git"` binary.
  ## Preserves execCmdEx semantics exactly.
  execCmdEx("git " & cmd, workingDir = workingDir, env = env, options = options)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func `==`*(a, b: GitExitCode): bool {.inline, raises: [].} =
  int(a) == int(b)

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func `$`*(code: GitExitCode): string {.inline, raises: [].} =
  $(int(code))

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func gitError*(exitCode: int; stderr, command, context: string):
    GitError {.inline, raises: [].} =
  GitError(
    exitCode: GitExitCode(exitCode),
    stderr: stderr,
    command: command,
    context: context
  )

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func gitProcessCmd(args: seq[string], workDir: string = ""): ProcessCommand
    {.inline, raises: [].} =
  ProcessCommand(program: "git", args: args, workingDir: workDir)

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func okMerge(pr: ProcessResult): Result[MergeResult, GitError]
    {.inline, raises: [].} =
  ok(MergeResult(stdout: pr.stdout, stderr: pr.stderr, exitCode: pr.exitCode))

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func toGitError(pr: ProcessResult, cmdStr: string, context: string):
    GitError {.inline, raises: [].} =
  GitError(exitCode: GitExitCode(pr.exitCode), stderr: pr.stdout,
           command: cmdStr, context: context)

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func toGitError(execErr: string, cmdStr: string, context: string):
    GitError {.inline, raises: [].} =
  GitError(exitCode: GitExitCode(-1), stderr: execErr,
           command: cmdStr, context: context)

# ---------------------------------------------------------------------------
# LiveGitOps — Real git operations via injected IoExecutor
# ---------------------------------------------------------------------------

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func newLiveGitOps*[E: IoExecutor](executor: E,
                                    workDir: string = ""): LiveGitOps[E]
    {.raises: [].} =
  LiveGitOps[E](executor: executor, workDir: workDir)

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func execGit[E: IoExecutor](g: LiveGitOps[E], args: seq[string],
                             context: string): Result[ProcessResult, GitError] =
  let cmd = gitProcessCmd(args, g.workDir)
  let cmdStr = "git " & args.join(" ")
  let r =
    try:
      g.executor.execute(cmd)
    except CatchableError as exc:
      return err(toGitError(exc.msg, cmdStr, context))
  if r.isErr:
    return err(toGitError(r.error, cmdStr, context))
  let pr = r.get()
  if pr.exitCode != 0:
    return err(toGitError(pr, cmdStr, context))
  ok(pr)

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func execGitVoid[E: IoExecutor](g: LiveGitOps[E], args: seq[string],
                                 context: string): Result[void, GitError] =
  let r = g.execGit(args, context)
  if r.isErr:
    return err(r.error)
  Result[void, GitError](ok: true)

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func execGitString[E: IoExecutor](g: LiveGitOps[E], args: seq[string],
                                   context: string): Result[string, GitError] =
  let r = g.execGit(args, context)
  if r.isErr:
    return err(r.error)
  ok(r.get().stdout.strip())

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func execGitBool[E: IoExecutor](g: LiveGitOps[E], args: seq[string],
                                 context: string): Result[bool, GitError] =
  let r = g.execGit(args, context)
  if r.isErr:
    if r.error.exitCode == GitExitCode(1):
      return ok(false)
    return err(r.error)
  ok(true)

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func execGitFiles[E: IoExecutor](g: LiveGitOps[E], args: seq[string],
                                  context: string): Result[seq[string], GitError] =
  let r = g.execGit(args, context)
  if r.isErr:
    return err(r.error)
  var files: seq[string] = @[]
  for line in r.get().stdout.splitLines():
    let s = line.strip()
    if s.len > 0:
      files.add(s)
  ok(files)

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func merge*[E: IoExecutor](g: LiveGitOps[E], strategy: MergeStrategy,
                            branch: string): Result[MergeResult, GitError] =
  var args: seq[string]
  # case-converted: strategy
  if strategy == msFastForward: args = @["merge", "--ff-only", branch]
  elif strategy == msMergeCommit: args = @["merge", "--no-ff", branch]
  elif strategy == msRebase: args = @["rebase", branch]
  elif strategy == msSquash: args = @["merge", "--squash", branch]
  let r = g.execGit(args, "merge")
  if r.isErr:
    return err(r.error)
  r.get().okMerge()

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func rebaseOnto*[E: IoExecutor](g: LiveGitOps[E], upstream: string,
                                 branch: string): Result[MergeResult, GitError] =
  let r = g.execGit(@["rebase", "--onto", upstream, branch], "rebase-onto")
  if r.isErr:
    return err(r.error)
  r.get().okMerge()

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func updateRef*[E: IoExecutor](g: LiveGitOps[E], refname: string,
                                newTarget: string): Result[void, GitError] =
  g.execGitVoid(@["update-ref", refname, newTarget], "update-ref")

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func worktreeAdd*[E: IoExecutor](g: LiveGitOps[E], path: string,
                                  branch: string): Result[void, GitError] =
  g.execGitVoid(@["worktree", "add", path, branch], "worktree-add")

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func worktreeRemove*[E: IoExecutor](g: LiveGitOps[E],
                                     path: string): Result[void, GitError] =
  g.execGitVoid(@["worktree", "remove", path, "--force"], "worktree-remove")

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func isDirty*[E: IoExecutor](g: LiveGitOps[E]): Result[bool, GitError] =
  g.execGitBool(@["diff", "--quiet"], "is-dirty")

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func currentBranch*[E: IoExecutor](g: LiveGitOps[E]):
    Result[string, GitError] =
  g.execGitString(@["branch", "--show-current"], "current-branch")

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func revParse*[E: IoExecutor](g: LiveGitOps[E],
                               refname: string): Result[string, GitError] =
  g.execGitString(@["rev-parse", refname], "rev-parse")

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func status*[E: IoExecutor](g: LiveGitOps[E]): Result[string, GitError] =
  g.execGitString(@["status", "--porcelain"], "status")

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func listFiles*[E: IoExecutor](g: LiveGitOps[E]):
    Result[seq[string], GitError] =
  g.execGitFiles(@["ls-files"], "list-files")

{.pop.}
