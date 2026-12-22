import core/trusted/layer_declaration
axiomLayer "domain"
import core/interfaces/io_executor
import core/types/results
import std/strutils
import std/os
import std/osproc

{.push raises: [].}

## Git Operations IoC Hub
## Core modules import THIS instead of gate/utils/real_git directly.
## Composition Root (pipeline_dispatch.nim) injects the real implementation.
##
## findRealGit is the canonical SSOT implementation shared with
## git_operations.nim. Contract types live here so the implementation modules
## can share them without importing the facade.

type
  GitHashProc* = proc(): string {.nimcall, gcsafe, raises: [CatchableError].}

  MergeStrategy* = enum
    ## How to integrate a branch.
    msFastForward     ## --ff-only: fast-forward if possible, fail otherwise
    msMergeCommit     ## --no-ff: always create a merge commit
    msRebase          ## rebase onto target branch
    msSquash          ## --squash: stage changes without committing

  MergeResult* = object
    ## Outcome of a merge/rebase operation.
    stdout*: string
    stderr*: string
    exitCode*: int

  GitExitCode* = distinct int
    ## Distinct int for git exit codes - prevents accidental comparison
    ## with generic integers.

  GitError* = object
    ## Typed git failure. Every field is populated when possible.
    exitCode*: GitExitCode
    stderr*: string
    command*: string       ## The git command that failed
    context*: string       ## Human-readable context (e.g. "merge", "rebase")

  GitOperations* = concept g
    ## Compile-time interface for git operations.
    ## Every method returns Result - no exceptions, no implicit failures.
    g.merge(MergeStrategy, string) is Result[MergeResult, GitError]
    g.rebaseOnto(string, string) is Result[MergeResult, GitError]
    g.updateRef(string, string) is Result[void, GitError]
    g.worktreeAdd(string, string) is Result[void, GitError]
    g.worktreeRemove(string) is Result[void, GitError]
    g.isDirty() is Result[bool, GitError]
    g.currentBranch() is Result[string, GitError]
    g.revParse(string) is Result[string, GitError]
    g.status() is Result[string, GitError]
    g.listFiles() is Result[seq[string], GitError]

  LiveGitOps*[E: IoExecutor] = object
    ## Concrete git operations that delegate I/O to an injected executor.
    ## Generic over E: any type satisfying the IoExecutor concept.
    executor*: E
    workDir*: string

  DryRunGitOps* = object
    ## Preview-mode git operations. Records what would be executed.
    ## Every operation returns a sensible success default.
    log*: seq[ProcessCommand]
    workDir*: string

  MockGitOps* = object
    ## Test double for git operations. Returns pre-configured results
    ## and records all commands for assertion.
    commands*: seq[ProcessCommand]
    mergeResult*: Result[MergeResult, GitError]
    rebaseResult*: Result[MergeResult, GitError]
    updateRefResult*: Result[void, GitError]
    worktreeAddResult*: Result[void, GitError]
    worktreeRemoveResult*: Result[void, GitError]
    isDirtyResult*: Result[bool, GitError]
    currentBranchResult*: Result[string, GitError]
    revParseResult*: Result[string, GitError]
    statusResult*: Result[string, GitError]
    listFilesResult*: Result[seq[string], GitError]

proc defaultGitHash(): string {.nimcall, gcsafe, raises: [CatchableError].} =
  try:
    let output = execProcess("git rev-parse --short HEAD", options={poEvalCommand})
    result = output.strip()
    if result.len == 0:
      raise newException(CatchableError, "git rev-parse returned empty")
  except CatchableError:
    raise newException(CatchableError, "Failed to resolve git commit hash")

var getCommitHash* {.global.}: GitHashProc = defaultGitHash

var isGitInjected {.global.}: bool = false
var isIoCLocked {.global.}: bool = false

proc lockIoCRegistry*() =
  isIoCLocked = true

proc injectGitOps*(hashProc: GitHashProc) =
  if isIoCLocked:
    raise newException(Defect, "[Axiom IoC-FATAL] Registry locked. Re-injection forbidden.")
  if isGitInjected:
    raise newException(Defect, "Axiom IoC Violation: GitOps already injected, re-binding forbidden.")
  getCommitHash = hashProc
  isGitInjected = true

proc findRealGit*(): string {.raises: [CatchableError].} =
  ## Locates the real git binary, avoiding the git_wrapper symlink.
  ## Priority:
  ##   1. /usr/bin/git.real - container bind-mount convention
  ##   2. /usr/bin/git      - standard location (verified not-self)
  ##   3. PATH lookup        - fallback via findExe, excluding self
  let selfPath = getAppFilename()
  if fileExists("/usr/bin/git.real"):
    return "/usr/bin/git.real"
  if fileExists("/usr/bin/git"):
    try:
      let resolvedSelf = expandFilename(selfPath)
      let resolvedGit = expandFilename("/usr/bin/git")
      if resolvedSelf != resolvedGit:
        return "/usr/bin/git"
    except CatchableError:
      return "/usr/bin/git"
  let pathResult = findExe("git")
  if pathResult.len > 0:
    try:
      let resolvedSelf = expandFilename(selfPath)
      let resolvedFound = expandFilename(pathResult)
      if resolvedSelf != resolvedFound:
        return pathResult
    except CatchableError:
      if pathResult != selfPath:
        return pathResult
  return "git"

{.pop.}
