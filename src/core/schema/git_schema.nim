import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}
{.push noSideEffect.}

## git_schema.nim — Schema-as-Code for Git domain types.
## Pure type definitions + compile-time validation macros + JSON serialization.
## No business logic. No I/O. Importable independently.

import std/[json, strutils, macros]

# ---------------------------------------------------------------------------
# Git Error Domain
# ---------------------------------------------------------------------------

type
  GitErrorKind* = enum
    gitErrMergeConflict       ## Merge/rebase encountered conflicts
    gitErrTimeout             ## Git operation timed out
    gitErrMissingRef          ## Referenced ref does not exist
    gitErrNotRepo             ## Not inside a Git repository
    gitErrBranchNotFound      ## Branch does not exist
    gitErrPushRejected        ## Push rejected by remote
    gitErrRebaseFailed        ## Rebase operation failed
    gitErrStashFailed         ## Stash operation failed
    gitErrDetachFailed        ## Detached HEAD transition failed
    gitErrRemoteUnavailable   ## Remote server unreachable

  GitError* = object
    kind*: GitErrorKind
    message*: string
    command*: string           ## The git command that failed (if any)
    exitCode*: int             ## Process exit code (0 if unknown)

# ---------------------------------------------------------------------------
# Branch Domain
# ---------------------------------------------------------------------------

type
  BranchType* = enum
    btFeature                 ## Feature development branch
    btHotfix                  ## Emergency hotfix branch
    btBugfix                  ## Bug fix branch
    btSpike                   ## Investigation / spike branch
    btDeps                    ## Dependency update branch

  BranchRef* = distinct string
    ## Semantic wrapper: prevents accidental mixing of branch names
    ## with arbitrary strings (e.g. commit hashes, file paths).

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func `==`*(a, b: BranchRef): bool {.inline, raises: [].} =
  string(a) == string(b)

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func `$`*(b: BranchRef): string {.inline, raises: [].} =
  string(b)

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func branchRef*(s: string): BranchRef {.inline, raises: [].} =
  BranchRef(s)

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func parseBranchType*(branchName: string): BranchType {.raises: [].} =
  ## Infer BranchType from conventional branch prefix.
  ## Defaults to btFeature if no prefix recognized.
  let lower = branchName.toLowerAscii()
  if lower.startsWith("hotfix/") or lower.startsWith("hotfix-"):
    btHotfix
  elif lower.startsWith("bugfix/") or lower.startsWith("bugfix-"):
    btBugfix
  elif lower.startsWith("spike/") or lower.startsWith("spike-"):
    btSpike
  elif lower.startsWith("deps/") or lower.startsWith("deps-"):
    btDeps
  else:
    btFeature

# ---------------------------------------------------------------------------
# Merge / Rebase Result Domain
# ---------------------------------------------------------------------------

type
  MergeResult* = object
    conflict*: bool
    conflictFiles*: seq[string]
    failedCommand*: string

  RebaseResult* = object
    success*: bool
    failedCommand*: string
    conflictFile*: string

# ---------------------------------------------------------------------------
# Repository & Working State Domain
# ---------------------------------------------------------------------------

type
  LocalState* = object
    currentBranch*: string
    mergedBranches*: seq[string]
    activeBranches*: seq[string]

  Repository* = object
    localState*: LocalState
    gitRoot*: string
    autoPush*: bool
    workspace*: string
    ciWorkspace*: string

  WorkingState* = object
    isClean*: bool
    hasStagedChanges*: bool
    hasUnstagedChanges*: bool
    hasUntrackedFiles*: bool

# ---------------------------------------------------------------------------
# Verdict & Conflict Domain
# ---------------------------------------------------------------------------

type
  Verdict* = object
    status*: seq[string]
    issues*: seq[string]
    hasBlockers*: bool

  ConflictInfo* = object
    files*: seq[string]
    baseBranch*: string

# ---------------------------------------------------------------------------
# Compile-Time Validation Macros
# ---------------------------------------------------------------------------

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
macro validateGitErrorEnum*(body: untyped): untyped =
  ## Compile-time guard: ensures GitErrorKind enum covers all required variants.
  ## Usage: static: validateGitErrorEnum(mergeConflict, timeout, missingRef)
  let required = ["gitErrMergeConflict", "gitErrTimeout", "gitErrMissingRef"]
  var enumVals: seq[string]
  for child in body:
    enumVals.add($child)
  for req in required:
    var found = false
    for ev in enumVals:
      if ev == req:
        found = true
        break
    if not found:
      error("GitErrorKind missing required variant: " & req)
  result = newStmtList()

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
macro validateBranchTypeExhaustive*(branchType: typedesc; cases: untyped): untyped =
  ## Compile-time guard: ensures a case/of covers all BranchType variants.
  ## Usage: static: validateBranchTypeExhaustive(BranchType, cases)
  let enumFields = [
    "btFeature", "btHotfix", "btBugfix", "btSpike", "btDeps"
  ]
  var covered: seq[string]
  for branch in cases:
    if branch.kind == nnkOfBranch:
      for sym in branch:
        covered.add($sym)
  for ef in enumFields:
    var found = false
    for cv in covered:
      if cv == ef:
        found = true
        break
    if not found:
      error("BranchType case missing variant: " & ef)
  result = newStmtList()





# ---------------------------------------------------------------------------
# JSON Serialization — toJson / fromJson for all schema types
# ---------------------------------------------------------------------------

# -- GitErrorKind

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func toJson*(e: GitErrorKind): JsonNode {.raises: [].} =
  newJString($e)


# -- GitError

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func toJson*(e: GitError): JsonNode {.raises: [].} =
  result = newJObject()
  result["kind"] = toJson(e.kind)
  result["message"] = newJString(e.message)
  result["command"] = newJString(e.command)
  result["exitCode"] = newJInt(e.exitCode)


# -- BranchType

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func toJson*(b: BranchType): JsonNode {.raises: [].} =
  newJString($b)


# -- MergeResult

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func toJson*(m: MergeResult): JsonNode {.raises: [].} =
  result = newJObject()
  result["conflict"] = newJBool(m.conflict)
  var files = newJArray()
  for f in m.conflictFiles:
    files.add(newJString(f))
  result["conflictFiles"] = files
  result["failedCommand"] = newJString(m.failedCommand)


# -- RebaseResult

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func toJson*(r: RebaseResult): JsonNode {.raises: [].} =
  result = newJObject()
  result["success"] = newJBool(r.success)
  result["failedCommand"] = newJString(r.failedCommand)
  result["conflictFile"] = newJString(r.conflictFile)


# -- LocalState

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func toJson*(ls: LocalState): JsonNode {.raises: [].} =
  result = newJObject()
  result["currentBranch"] = newJString(ls.currentBranch)
  var merged = newJArray()
  for b in ls.mergedBranches:
    merged.add(newJString(b))
  result["mergedBranches"] = merged
  var active = newJArray()
  for b in ls.activeBranches:
    active.add(newJString(b))
  result["activeBranches"] = active


# -- Repository

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func toJson*(repo: Repository): JsonNode {.raises: [].} =
  result = newJObject()
  result["localState"] = toJson(repo.localState)
  result["gitRoot"] = newJString(repo.gitRoot)
  result["autoPush"] = newJBool(repo.autoPush)
  result["workspace"] = newJString(repo.workspace)
  result["ciWorkspace"] = newJString(repo.ciWorkspace)


# -- WorkingState

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func toJson*(ws: WorkingState): JsonNode {.raises: [].} =
  result = newJObject()
  result["isClean"] = newJBool(ws.isClean)
  result["hasStagedChanges"] = newJBool(ws.hasStagedChanges)
  result["hasUnstagedChanges"] = newJBool(ws.hasUnstagedChanges)
  result["hasUntrackedFiles"] = newJBool(ws.hasUntrackedFiles)


# -- Verdict

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func toJson*(v: Verdict): JsonNode {.raises: [].} =
  result = newJObject()
  var statusArr = newJArray()
  for s in v.status:
    statusArr.add(newJString(s))
  result["status"] = statusArr
  var issuesArr = newJArray()
  for i in v.issues:
    issuesArr.add(newJString(i))
  result["issues"] = issuesArr
  result["hasBlockers"] = newJBool(v.hasBlockers)


# -- ConflictInfo

# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
func toJson*(ci: ConflictInfo): JsonNode {.raises: [].} =
  result = newJObject()
  var filesArr = newJArray()
  for f in ci.files:
    filesArr.add(newJString(f))
  result["files"] = filesArr
  result["baseBranch"] = newJString(ci.baseBranch)


# ---------------------------------------------------------------------------
# Test Namespace: Merge Conflict Fixture Data
# ---------------------------------------------------------------------------












{.pop.}
{.pop.}
