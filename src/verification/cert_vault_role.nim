import core/trusted/layer_declaration
axiomLayer "infrastructure"
import std/[algorithm, json, os, sequtils, strutils, tables]
import std/[osproc, streams]
import core/axiom_pragmas
import core/crypto/hash_kernel
import core/results
import core/interfaces/git_operations
import core/trusted/trust_commit
import verification/state_persistence
import verification/obligation/identity
when defined(linux):
  import std/[posix, tempfiles]
  import core/sync/sync_utils_process
  from core/sync/sync_utils_resource import c_flock

proc stateJoin(parts: varargs[string]): string {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## AXIOM_STATE_DIR 설정 시 <state>/<parts...>, 미설정 시 기존 CWD 상대 경로 그대로(zero-diff).
  let base = block:
    let v = getEnv("AXIOM_STATE_DIR")
    if v.len > 0: v else: getCurrentDir()
  result = base
  for p in parts: result = joinPath(result, p)

type CertVaultRole* = enum
  cvCanonicalRead
  cvRuntimeCanonical
  cvTransientWrite

func resolveCertificate*(role: CertVaultRole): string {.axiomDecision(id = "DECISION-0621", reason = "Semantic role-based certificate vault resolution: cvCanonicalRead for reference/engineering readers (src/verification/certificates), cvRuntimeCanonical for current-product-truth runtime store (data/trusted/certificates), cvTransientWrite for build-time staging (build/certificates)", adr = "docs/adr/0001-fail-closed-result-type.md", introduced = "v32"), raises: [].} =
  case role
  of cvCanonicalRead:
    result = "src" / "verification" / "certificates"
  of cvRuntimeCanonical:
    result = "data" / "trusted" / "certificates"
  of cvTransientWrite:
    result = "build" / "certificates"

var promotionActive* {.threadvar.}: bool

const ReferenceManifestName* = "manifest.json"

type
  ReferenceManifestInput* = tuple[path, bytes: string; body: JsonNode; tracked: bool]
  SelectedReferenceProjector* = proc(receipt: AttemptReceipt; referenceBytes, root: string):
    Result[string, string] {.closure, raises: [CatchableError].}

func isReferenceManifestCertStem*(stem: string): bool =
  let base = stem.split('.')[0]
  base.len > 0 and base.allCharsInSet(HexDigits)

func referenceManifestEntry(input: ReferenceManifestInput): JsonNode {.raises: [CatchableError].} =
  let body = input.body
  discard body["status"].getStr()
  %*{"modulePath": body["modulePath"].getStr(),
    "functionName": body["functionName"].getStr(), "irHash": body["irHash"].getStr(),
    "fingerprint": body["fingerprint"].getStr(), "contentHash": "sha256:" & sha256Hex(input.bytes),
    "status": "", "backend": (if body{"verificationTier"}.getStr() == "lean-verified": "lean" else: "smt"),
    "lifecycleStage": (if input.tracked: "canonical" else: "generated")}

func renderReferenceManifest*(inputs: openArray[ReferenceManifestInput]): tuple[bytes, digest: string] {.
    raises: [CatchableError].} =
  var sortedInputs = @inputs
  sortedInputs.sort(proc(a, b: ReferenceManifestInput): int = cmp(a.path, b.path))
  const digestVersion = 1
  var content = "certdigest_v" & $digestVersion & "\n"
  var entries: seq[JsonNode]
  for input in sortedInputs:
    content.add(input.bytes)
    content.add('\n')
    entries.add(referenceManifestEntry(input))
  entries.sort(proc(a, b: JsonNode): int =
    cmp((a{"modulePath"}.getStr(), a{"functionName"}.getStr()),
        (b{"modulePath"}.getStr(), b{"functionName"}.getStr())))
  var fingerprint = ""
  for entry in entries:
    for field in ["modulePath", "functionName", "irHash", "contentHash", "status", "backend"]:
      fingerprint.add(entry{field}.getStr())
      fingerprint.add('|')
    fingerprint.add(entry{"lifecycleStage"}.getStr())
    fingerprint.add(';')
  let digest = "sha256:" & sha256Hex(content)
  let manifest = %*{"version": 2, "fingerprint": sha256Hex(fingerprint),
    "metadata": {"contentHash": digest, "digestContractVersion": digestVersion}, "entries": entries}
  (pretty(manifest) & "\n", digest)

proc reconcileGitBytes(root: string; args: openArray[string]): string {.
    raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let git = startProcess("/bin/sh", workingDir = root, options = {},
    args = @["-c", "exec \"$@\" </dev/null 2>/dev/null", "axiom-reconcile", findRealGit()] & @args)
  defer: git.close()
  result = git.outputStream.readAll()
  if git.waitForExit() != 0:
    raise newException(ValueError, "cannot read Git " & args[0])

proc readReconcileSource*(repoRoot, modulePath: string; staged: bool): string {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if '\0' notin modulePath:
    try:
      if staged:
        result = reconcileGitBytes(repoRoot, ["cat-file", "blob", ":0:" & modulePath])
      else:
        let sourcePath = if modulePath.isAbsolute: modulePath else: repoRoot / modulePath
        result = readFile(sourcePath)
    except CatchableError:
      result = ""

proc agreeingTrackedBytes*(root, rel: string): Result[string, string] {.
    axiomDecision, axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if rel.isAbsolute or rel.contains({'\\', ':', '\0'..'\x1f'}) or rel.normalizedPath != rel or
      rel.startsWith("../") or expandFilename(root / rel) != expandFilename(root) / rel:
    return err("not a repository-relative regular path: " & rel)
  let info = getFileInfo(root / rel, followSymlink = false)
  if info.kind != pcFile or info.isSpecial:
    return err("not a regular tracked file: " & rel)
  let work = readReconcileSource(root, rel, false)
  if work.len == 0 or readReconcileSource(root, rel, true) != work:
    return err("missing or divergent worktree/index bytes: " & rel)
  ok(work)

when defined(linux):
  type
    ReconcileVaultEntry = tuple[kind: PathComponent; permissions: set[FilePermission]; bytes: string]
    ReconcileVaultTree = Table[string, ReconcileVaultEntry]
    SelectedVaultPlan = object
      original, next: ReconcileVaultTree

  func vaultPaths(tree: ReconcileVaultTree): seq[string] =
    result = toSeq(tree.keys)
    result.sort()

  func vaultDigest(tree: ReconcileVaultTree): string =
    var stream = "axiom-reference-vault-tree-v1\0"
    for path in vaultPaths(tree):
      let entry = tree[path]
      stream.add(path & "\0" & $entry.kind & "\0" & $entry.permissions & "\0" & sha256Hex(entry.bytes))
    sha256Hex(stream)

  proc captureVaultEntry(vault, relative: string; tree: var ReconcileVaultTree) {.
      axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
    let path = if relative.len == 0: vault else: vault / relative
    let info = getFileInfo(path, followSymlink = false)
    if info.kind notin {pcFile, pcDir} or info.isSpecial:
      raise newException(ValueError, "non-regular vault entry: " & relative)
    tree[relative] = (info.kind, info.permissions, if info.kind == pcFile: readFile(path) else: "")
    if info.kind == pcDir:
      var children: seq[string]
      for _, name in walkDir(path, relative = true, checkDir = true):
        if name.contains({'\\', ':', '\0'..'\x1f'}):
          raise newException(ValueError, "invalid vault entry name")
        children.add(name)
      children.sort()
      for name in children:
        captureVaultEntry(vault, if relative.len == 0: name else: relative / name, tree)

  proc captureVault(vault: string): ReconcileVaultTree {.
      raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
    if expandFilename(vault) != vault or not dirExists(vault):
      raise newException(ValueError, "missing or redirected reference vault")
    captureVaultEntry(vault, "", result)

  proc validateVaultIndex(root, vaultRel: string; snapshot: ReconcileVaultTree) {.
      raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
    if reconcileGitBytes(root, ["rev-parse", "--show-toplevel"]) != root & "\n":
      raise newException(ValueError, "repository root does not match the Git worktree")
    let prefix = vaultRel & "/"
    let records = reconcileGitBytes(root, ["ls-files", "--stage", "--full-name", "-z", "--", prefix])
    if records.len == 0 or records[^1] != '\0':
      raise newException(ValueError, "no complete stage-0 vault inventory")
    var tracked: Table[string, bool]
    for record in records[0 ..< records.len - 1].split('\0'):
      let tab = record.find('\t')
      if tab < 0 or not record[tab + 1 .. ^1].startsWith(prefix):
        raise newException(ValueError, "invalid Git vault inventory")
      let fields = record[0 ..< tab].split(' ')
      let path = record[tab + 1 + prefix.len .. ^1]
      if fields.len != 3 or fields[0] notin ["100644", "100755"] or fields[2] != "0" or
          tracked.hasKey(path) or not snapshot.hasKey(path):
        raise newException(ValueError, "missing, unmerged or non-regular Git vault entry: " & path)
      let entry = snapshot[path]
      if entry.kind != pcFile or reconcileGitBytes(root, ["cat-file", "blob", fields[1]]) != entry.bytes:
        raise newException(ValueError, "divergent worktree/index vault bytes: " & path)
      tracked[path] = true
    for path in vaultPaths(snapshot):
      if snapshot[path].kind == pcFile and not tracked.hasKey(path):
        raise newException(ValueError, "untracked vault file: " & path)

  proc planAttemptVault(root, vaultRel: string; label: AttemptLabel; seal: string;
      project: SelectedReferenceProjector): SelectedVaultPlan {.
      raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
    let receipt = loadAttempt(activeJournalRoot(root), label, seal)
    if receipt.isErr: raise newException(ValueError, receipt.error)
    result.original = captureVault(root / vaultRel)
    validateVaultIndex(root, vaultRel, result.original)
    result.next = result.original
    var previous, replacement: seq[ReferenceManifestInput]
    var claims, destinations: Table[string, bool]
    for path in vaultPaths(result.original):
      let entry = result.original[path]
      let (_, stem, extension) = splitFile(path)
      if entry.kind != pcFile or not isReferenceManifestCertStem(stem): continue
      let node = parseJson(entry.bytes)
      if path != stem & extension or extension != ".json" or not isCanonicalSha256Hex(stem) or
          node{"irHash"}.getStr != stem:
        raise newException(ValueError, "invalid reference filename or body: " & path)
      let claim = node{"modulePath"}.getStr & "::" & node{"functionName"}.getStr
      if claims.hasKey(claim): raise newException(ValueError, "duplicate reference claim: " & claim)
      claims[claim] = true
      let expected = project(receipt.get, entry.bytes, root)
      if expected.isErr: raise newException(ValueError, path & ": " & expected.error)
      let projected = parseJson(expected.get)
      let hash = projected{"irHash"}.getStr
      if not isCanonicalSha256Hex(hash): raise newException(ValueError, "invalid issued irHash: " & path)
      let target = hash & ".json"
      if destinations.hasKey(target) or (target != path and result.original.hasKey(target)):
        raise newException(ValueError, "reference filename collision: " & target)
      destinations[target] = true
      previous.add((path, entry.bytes, node, true))
      replacement.add((target, expected.get, projected, true))
      result.next.del(path)
      result.next[target] = (pcFile, entry.permissions, expected.get)
    if previous.len == 0 or not result.original.hasKey(ReferenceManifestName) or
        result.original[ReferenceManifestName].kind != pcFile or
        result.original[ReferenceManifestName].bytes != renderReferenceManifest(previous).bytes:
      raise newException(ValueError, "starting vault manifest is incomplete or out of date")
    result.next[ReferenceManifestName].bytes = renderReferenceManifest(replacement).bytes

  proc stageVault(staging: string; tree: ReconcileVaultTree) {.
      axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
    let paths = vaultPaths(tree)
    for path in paths:
      if path.len == 0: continue
      let entry = tree[path]
      if entry.kind == pcDir: createDir(staging / path)
      else: writeFile(staging / path, entry.bytes)
    for i in countdown(paths.high, 0):
      let path = paths[i]
      setFilePermissions(if path.len == 0: staging else: staging / path, tree[path].permissions)

  proc readVaultDigest(vault: string): string {.
      raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
    try: vaultDigest(captureVault(vault))
    except CatchableError: ""

  proc removeStagingVault(staging: string) {.
      axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
    try: removeDir(staging)
    except CatchableError as e: stderr.writeLine("retained vault staging at " & staging & ": " & e.msg)

  proc exchangeVaultPaths(staging, vault: string): Result[void, string] {.
      raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
    if renameat2Exchange(staging.cstring, vault.cstring) != 0:
      return err("renameat2(RENAME_EXCHANGE) failed for " & staging & " <-> " & vault)
    Result[void, string](ok: true)

proc applySelectedVault*(root: string; label: AttemptLabel; seal: string;
    project: SelectedReferenceProjector): Result[string, string] {.
    raises: [CatchableError], axiomDecision, axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  when defined(linux):
    let vaultRel = resolveCertificate(cvCanonicalRead)
    let vault = expandFilename(root) / vaultRel
    let parent = vault.parentDir
    if expandFilename(parent) != parent:
      return err("redirected reference vault parent")
    let fd = posix.open(parent.cstring, O_RDONLY or O_CLOEXEC)
    if fd < 0: return err("cannot open reference vault parent")
    defer: discard posix.close(fd)
    const lockExclusive = cint(2)
    if c_flock(fd, lockExclusive) != 0: return err("cannot lock reference vault parent")
    let locked = getFileInfo(FileHandle(fd))
    let current = getFileInfo(parent, followSymlink = false)
    if current.kind != pcDir or current.id != locked.id:
      return err("reference vault parent changed before lock")
    let plan = planAttemptVault(expandFilename(root), vaultRel, label, seal, project)
    let before = vaultDigest(plan.original)
    let after = vaultDigest(plan.next)
    if before == after: return ok(after)
    let staging = createTempDir(".reconcile-vault-", "", parent)
    var cleanup = true
    defer:
      if cleanup: removeStagingVault(staging)
    stageVault(staging, plan.next)
    let confirmed = planAttemptVault(expandFilename(root), vaultRel, label, seal, project)
    if vaultDigest(confirmed.original) != before or vaultDigest(confirmed.next) != after or
        readVaultDigest(staging) != after or readVaultDigest(vault) != before:
      return err("vault, evidence or staging changed before exchange")
    let exchange = exchangeVaultPaths(staging, vault)
    if exchange.isErr: return err(exchange.error)
    cleanup = false
    let backup = readVaultDigest(staging)
    if backup == before and readVaultDigest(vault) == after:
      cleanup = true
      return ok(after)
    let restored = exchangeVaultPaths(staging, vault)
    if restored.isOk and backup.len > 0 and readVaultDigest(vault) == backup:
      cleanup = readVaultDigest(staging) == after
      if cleanup: return err("vault read-back failed; previous vault restored")
      return err("vault read-back failed; previous vault restored, candidate retained at " & staging)
    err("vault read-back failed; recovery required; exchange partner retained at " & staging)
  else:
    err("whole-vault exchange unsupported on this platform")

proc resolveVaultDirForWrite*(
  taskVaultDir: string;
  env: Table[string, string]
): string {.axiomDecision(id = "DECISION-0622", reason = "Write-side vault resolver with canonical-path write guard; rejects src/verification/certificates unless promotionActive is set", adr = "docs/adr/0001-fail-closed-result-type.md", introduced = "v32"), raises: [CatchableError].} =
  let envVaultDir = env.getOrDefault("AXIOM_PROVE_VAULT_DIR", "")
  if taskVaultDir.len > 0:
    result = taskVaultDir
  elif envVaultDir.len > 0:
    result = envVaultDir
  else:
    result = stateJoin("build", "certificates")
  let canonicalDir = resolveCertificate(cvCanonicalRead)
  if result.startsWith(canonicalDir) and not promotionActive:
    raise newException(CatchableError, "DIRECT CANONICAL WRITE FORBIDDEN — must go through explicit promotion context (set promotionActive=true or use --promote flag)")

proc resolveVaultDir*(
  taskVaultDir: string;
  env: Table[string, string]
): string {.axiomDecision(id = "DECISION-0623", reason = "Backward-compat wrapper for resolveVaultDirForWrite; defaults to write mode (build/certificates)", adr = "docs/adr/0001-fail-closed-result-type.md", introduced = "v32").} =
  result = resolveVaultDirForWrite(taskVaultDir, env)