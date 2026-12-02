{.push raises: [].}
import core/trusted/layer_declaration
axiomLayer "domain"
import core/trusted/env_access
import std/[os, staticos]
import core/trusted/axiom_pragmas_lite
const axiomRoot* = ".axiom_root"  ## Primary project root anchor (declarative).
func repoRootConst*(): string {.compileTime.} =
  ## Compile-time project root resolution.
  ## Walks up from currentSourcePath() until .axiom_root is found.
  ## Guard: parent == current detects filesystem root to prevent infinite loop.
  var current = currentSourcePath().parentDir()
  while current.len > 0:
    if staticFileExists(current / axiomRoot):
      return current
    let parent = current.parentDir()
    if parent == current:  # Root directory detection
      doAssert false, "Axiom root anchor (.axiom_root) not found from: " &
                      currentSourcePath()
    current = parent
  doAssert false, "Axiom root anchor not found from: " & currentSourcePath()
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc findRepoRoot*(startDir: string = getAppDir()): string {.raises: [], axiomEffect: IOEffect.} =
  ## Check AXIOM_ROOT env var first for deterministic root injection.
  ## Falls back to walking up from `startDir` to find `.axiom_root` anchor.
  ## Deterministic: returns the unique ancestor directory with the anchor.
  ## Fallback: one level up from startDir (legacy compat).
  ## Fail-closed exhaustion (DEBT#550, Q-013): `parentDir("/")` is `""` and
  ## `"" / anchor` probes the CWD, so the walk stops at the filesystem root
  ## without ever probing an empty path. On exhaustion a CWD carrying the
  ## anchor IS that root (a tree-external binary run from inside the repo
  ## resolves the repo), else the legacy fallback — "" is returned only when
  ## even the fallback is empty, never as a CWD-relative "root".
  let envRoot = getAxiomEnv(evRoot)
  if envRoot.len > 0:
    # Normalize: strip trailing separators
    result = envRoot
    while result.len > 1 and result[^1] == '/':
      result = result[0 .. ^2]
    return result
  var current = startDir
  for _ in 0..10:
    if current.len == 0:
      break  # Q-013: an empty current would probe the CWD relatively
    try:
      if fileExists(current / axiomRoot):
        return current
    except CatchableError:
      discard  # axiom:best-effort(ioboundary catch)
    let parent = parentDir(current)
    if parent.len == 0 or parent == current:
      break
    current = parent
  # Walk exhausted (DEBT#550): resolve the root explicitly — CWD anchor
  # first, then the documented one-level-up fallback for bin/ layout.
  try:
    let cwd = getCurrentDir()
    if cwd.len > 0 and fileExists(cwd / axiomRoot):
      return cwd
  except CatchableError:
    discard  # axiom:best-effort(ioboundary catch)
  result = parentDir(startDir)
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc axiomConfigPath*(startDir: string = ""): string {.raises: [], axiomEffect: IOEffect.} =
  ## Canonical axiom config file for the project containing `startDir`.
  ## `config/axiom.toml` is the Axiom-owned layout; a root `axiom.toml` is the
  ## subject-project contract written by `ax scope init` and stays supported.
  ## Returns "" when neither exists — callers keep optional-empty semantics.
  var start = startDir
  if start.len == 0:
    try:
      start = getCurrentDir()
    except CatchableError:
      start = getAppDir()
  let root = findRepoRoot(start)
  try:
    if fileExists(root / "config" / "axiom.toml"):
      return root / "config" / "axiom.toml"
    if fileExists(root / "axiom.toml"):
      return root / "axiom.toml"
  except CatchableError:
    discard  # axiom:best-effort(ioboundary catch)
  ""
# @axiom-hint: smt="vacuous_primitive"  # axiom:certified-exempt(import-heuristic; annotate-then-purge DEBT#303)
proc resolveRepoRoot*(): string {.axiomEffect: IOEffect.} =
  ## Runtime project root resolution wrapper.
  ## Calls findRepoRoot at runtime — allows exported proc address checks.
  findRepoRoot()

proc scopeLockCandidates*(stateDir, rootDir, cwd: string): seq[string] {.raises: [].} =
  ## Canonical verification_scope.lock search order (contract §1b): the seeded
  ## state copy wins, then the resolved repo/bundle root, then the process CWD.
  ## The state candidate is omitted when AXIOM_STATE_DIR is unset/empty.
  result = @[]
  if stateDir.len > 0:
    result.add(stateDir / "data" / "verification_scope.lock")
  result.add(rootDir / "data" / "verification_scope.lock")
  result.add(cwd / "data" / "verification_scope.lock")

proc resolveEffectiveScopeLockPath*(stateDir, rootDir, cwd: string): string {.raises: [].} =
  ## First existing scope lock in the §1b order. When none exists, returns the
  ## first candidate so callers fail closed on the same path they would read.
  let candidates = scopeLockCandidates(stateDir, rootDir, cwd)
  for candidate in candidates:
    if fileExists(candidate):
      return candidate
  candidates[0]
