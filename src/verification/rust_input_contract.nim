import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}

## Rust subject INPUT CONTRACT (feat/rust-subject-v1 Phase 1-A) — the
## fail-closed LLBC↔source binding check that runs BEFORE anything consumes
## the LLBC:
##
##   (a) LLBC file-table pre-validation — validateLlbcFileTable
##       (llbc_to_canonical.nim, the 7 reject-not-skip rules);
##   (b) Cargo crate identity — Cargo.lock + Cargo.toml raw sha256 digests
##       (contract §10.2: Cargo.lock is defined identically to nimble.lock —
##       the run_context.nim precedent is mirrored byte-for-byte). An absent
##       Cargo.lock/Cargo.toml FAILS the contract: v1 requires a Cargo crate;
##   (c) binding — two modes:
##       dep-info mode (depInfoPath given, the lane's default): the rustc
##       dep-info file is the authoritative input set. Every LLBC local file
##       must be a dep-info input, hash-match disk, every dep-info subject
##       `.rs` input must exist on disk, and no embedded entry may
##       masquerade as subject source (content hash collision with a subject
##       file). Subject files absent from BOTH the LLBC table and the dep-info
##       set are cfg-excluded and do not fail the contract. The dep-info
##       sha256 is recorded for the identity sidecar.
##       exact mode (no depInfoPath, legacy/tests): the validated LLBC local
##       file table (relPath + sha256(contents)) must equal the subject `.rs`
##       file set exactly. This mode is structurally impossible for real
##       crates whose cfg-excluded files never reach the LLBC (the serde_json
##       "LLBC not current" finding) — the lane always supplies dep-info.
##
## Any violation → not-ok with a reason naming the offending paths / rule —
## never a skip, never a widened pass. A vacuous equality (both sides empty)
## is a documented pass: the Cargo identity in (b) still pins the subject.
##
## STALENESS NAMING (the dvcNotCurrent precedent, certificate_verifier.nim):
## an equivalence mismatch means the LLBC was extracted against a DIFFERENT
## version of the subject source — the artifact is structurally valid, it is
## merely NOT CURRENT product truth. The classification caller maps this to
## eaMismatch (the existing mismatch axis, no new verdict vocabulary) and
## NEVER to eaInternalError; the reason carries the diagnostic.

import std/[json, os, strutils, algorithm, unicode, tables]
import core/axiom_pragmas
import core/crypto/hash_kernel
import core/results
import core/context/run_context
import core/topology/node_filter
import infrastructure/process_utils  # execCmdWithTimeout — bounded cargo metadata probe
import verification/llbc_to_canonical

axiomIoBoundary()

type
  RustSubjectFileDigest* = object
    ## One subject `.rs` file, D1 record material: subject-relative POSIX
    ## path + sha256 hex of the file bytes.
    relPath*: string
    sha256*: string

  RustCargoIdentity* = object
    ## §10.2 run-envelope digests. Definition mirrors the nimble.lock
    ## precedent (run_context.nim): raw sha256 of the file, hex-encoded.
    ## Envelope-level ONLY — these do NOT enter the certificate identity
    ## chain (that binding is a later phase).
    lockfileDigest*: string   ## Cargo.lock
    manifestDigest*: string   ## Cargo.toml

  RustInputContractResult* = object
    ## The single outcome of the input contract for one (LLBC, subjectRoot)
    ## pair. `ok` iff the LLBC local file table is BOUND to the source rustc
    ## actually read. Two binding modes:
    ##   - dep-info mode (depInfoPath given): every LLBC local file is a
    ##     dep-info input, hash-matches disk, every dep-info subject `.rs`
    ##     input exists on disk, and no embedded entry masquerades as a
    ##     subject file. Subject files absent from BOTH the LLBC table and
    ##     the dep-info set are cfg-excluded and do not fail the contract.
    ##   - exact mode (no depInfoPath, legacy): the LLBC local table and the
    ##     subject `.rs` set are exactly equal (path + hash).
    ## `reason` is "" iff ok; it names the violated rule and the offending
    ## paths (deterministic order).
    ok*: bool
    reason*: string
    localFiles*: seq[LlbcFileTableEntry]
      ## validated LLBC local file table (when validation passed)
    embeddedFiles*: seq[LlbcEmbeddedEntry]
      ## the §6d embeddedContentAttested entries, propagated for the identity
      ## sidecar (document order; populated when the file-table validation
      ## passed — a later sub-check's refusal keeps it; no verdict impact)
    subjectFiles*: seq[RustSubjectFileDigest]
      ## subject `.rs` set, byte-lex sorted by relPath (when collected)
    subjectFingerprint*: string
      ## D1 finalized fingerprint over the subject `.rs` set
      ## (encodeFingerprintRecord + finalizeSourceFingerprint)
    cargo*: RustCargoIdentity
      ## valid only when ok
    usedFallback*: bool
      ## the subject walk fell back from git ls-files to walkDirRec
    depInfoDigest*: string
      ## sha256 of the rustc dep-info file bytes (dep-info mode only; "" when
      ## the mode is exact or the file is absent)
    depInfoFiles*: seq[string]
      ## subject-relative `.rs` inputs listed by the dep-info (dep-info mode
      ## only; document order, duplicates removed)
    rejection*: RustFileTableRejection
      ## the file-table half's structured producer facts when (a) failed
      ## (`rule == ""` otherwise) — propagated verbatim for the §6c v2
      ## production-time rejection binding; `ok`/`reason` are unchanged

func rawDigestHex(d: array[32, byte]): string =
  ## 32 raw sha256 bytes → 64-char lowercase hex (the disk-side digest form
  ## comparable with sha256Hex of the LLBC-embedded contents).
  const digits = "0123456789abcdef"
  result = newString(64)
  for i in 0 ..< 32:
    result[i * 2] = digits[int(d[i] shr 4)]
    result[i * 2 + 1] = digits[int(d[i] and 0xF)]

func equivalenceProblems(entries: seq[LlbcFileTableEntry];
    subjectFiles: seq[RustSubjectFileDigest];
    requireExact: bool = true): seq[string] {.raises: [].} =
  ## (c) the PURE half of the file-set equivalence: deterministic linear
  ## scans (subject-scale N); every category is reported, offending paths
  ## byte-lex sorted. Empty result = the sets bind. A vacuous equality (both
  ## sides empty) is a documented pass — the Cargo identity still pins the
  ## subject. `requireExact = false` (dep-info mode) drops the
  ## subject-not-in-LLBC category: a subject file rustc never read (cfg
  ## excluded) is not a binding violation; the dep-info half supplies the
  ## authoritative input set instead.
  var missingInLlbc, missingOnDisk, hashMismatch: seq[string]
  for sf in subjectFiles:
    var found = false
    for e in entries:
      if e.relPath == sf.relPath:
        found = true
        let llbcHash = sha256Hex(e.contents)
        if llbcHash != sf.sha256:
          hashMismatch.add(sf.relPath & " (llbc=" & llbcHash &
            " disk=" & sf.sha256 & ")")
        break
    if not found and requireExact:
      missingInLlbc.add(sf.relPath)
  for e in entries:
    var found = false
    for sf in subjectFiles:
      if sf.relPath == e.relPath:
        found = true
        break
    if not found:
      missingOnDisk.add(e.relPath)
  if missingInLlbc.len > 0:
    result.add("subject file(s) missing from the LLBC local table: [" &
      missingInLlbc.join(", ") & "]")
  if missingOnDisk.len > 0:
    result.add("LLBC local file(s) missing from the subject file set: [" &
      missingOnDisk.join(", ") & "]")
  if hashMismatch.len > 0:
    result.add("content hash mismatch: [" & hashMismatch.join("; ") & "]")

func depInfoTokens(text: string): seq[string] {.raises: [].} =
  ## rustc dep-info (Make syntax): `<target>: <dep> <dep> ...`, with `\`
  ## line continuations and `\ ` escaped spaces. Returns the dependency
  ## tokens only (the target before the first ':' is dropped). Deterministic
  ## document order; no path normalization here.
  var logical: seq[string] = @[]
  var cur = ""
  for rawLine in text.splitLines():
    if rawLine.len > 0 and rawLine[^1] == '\\':
      cur.add(rawLine[0 ..< rawLine.len - 1])
      cur.add(" ")
    else:
      cur.add(rawLine)
      logical.add(cur)
      cur = ""
  if cur.len > 0:
    logical.add(cur)
  for line in logical:
    let colon = line.find(':')
    if colon < 0:
      continue
    let deps = line[colon + 1 .. ^1]
    var i = 0
    while i < deps.len:
      while i < deps.len and deps[i] in {' ', '\t'}:
        inc i
      if i >= deps.len:
        break
      var tok = ""
      while i < deps.len and deps[i] notin {' ', '\t'}:
        if deps[i] == '\\' and i + 1 < deps.len:
          inc i
          tok.add(deps[i])
        else:
          tok.add(deps[i])
        inc i
      if tok.len > 0:
        result.add(tok)

func declaresWorkspaceTable*(text: string): bool {.raises: [].} =
  ## true when the TOML text declares a `[workspace]` table (a workspace
  ## root manifest, not a member manifest). DIAGNOSTIC ONLY — used to name
  ## the real cause of a fail-closed refusal, never to widen acceptance.
  for line in text.splitLines():
    let t = line.strip()
    if t == "[workspace]" or t.startsWith("[workspace."):
      return true

proc enclosingWorkspaceRoot(subjectRoot: string): string {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Diagnostic-only upward probe (issue #1292): the nearest ancestor whose
  ## Cargo.toml declares a `[workspace]` table AND that carries the
  ## workspace `Cargo.lock`; "" when none. The subject itself is not
  ## re-checked (the caller already knows its lock is absent). Reads only
  ## manifests/locks — never subject source — and NEVER widens the contract:
  ## v1 stays single-crate; this only lets the failure name the real cause.
  var dir = subjectRoot
  while dir.len > 1:
    let parent = parentDir(dir)
    if parent.len == 0 or parent == dir:
      break
    dir = parent
    let man = dir / "Cargo.toml"
    if fileExists(man) and fileExists(dir / "Cargo.lock"):
      var text = ""
      try:
        text = readFile(man)
      except CatchableError:
        text = ""
      if declaresWorkspaceTable(text):
        return dir
  ""

func firstPathSegment(r: string): string {.raises: [].} =
  ## The leading POSIX segment of a subject-relative path ("" when none).
  let i = r.find('/')
  if i > 0:
    r[0 ..< i]
  else:
    ""

proc workspacePrefixMismatch(entries: seq[LlbcFileTableEntry];
    subjectRoot: string): string {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Diagnostic-only shape detector (issue #1292, failure mode 2): the LLBC
  ## local paths exist only under a single common leading segment whose
  ## removal yields files that DO exist under `subjectRoot` — i.e. the
  ## extraction ran at a workspace root (`<member>/src/...`) while the
  ## subject is the member directory (dep-info is member-relative, so no
  ## key binds). Returns the offending prefix; "" for every other shape
  ## (normal single-crate subjects exit after the first existing path).
  if entries.len == 0:
    return ""
  for e in entries:
    if fileExists(subjectRoot / e.relPath):
      return ""  # the normal single-crate shape — nothing to explain
  var segs: seq[string] = @[]
  for e in entries:
    let seg = firstPathSegment(e.relPath)
    if seg.len == 0:
      return ""
    if seg notin segs:
      segs.add(seg)
  if segs.len != 1:
    return ""
  let seg = segs[0]
  for e in entries:
    if e.relPath.len <= seg.len + 1:
      return ""
    if not fileExists(subjectRoot / e.relPath[seg.len + 1 .. ^1]):
      return ""
  seg

func subjectRelativePath(p, subjectRoot: string): string {.raises: [].} =
  ## Absolute path under `subjectRoot` → subject-relative POSIX path; "" for
  ## a path outside the subject tree (generated OUT_DIR files, toolchain
  ## paths). The comparison is byte-prefix on the normalized root — no
  ## symlink resolution, no case folding (D3: a physical path never reaches
  ## a hash).
  var root = subjectRoot
  while root.len > 1 and root[^1] == '/':
    root.setLen(root.len - 1)
  if p.len > root.len + 1 and p[0 ..< root.len] == root and
      p[root.len] == '/':
    return p[root.len + 1 .. ^1]
  ""

# ---------------------------------------------------------------------------
# Workspace-aware subject root / member resolution (issue #1731)
# ---------------------------------------------------------------------------
#
# Zero-footprint workspace subjects: a clean workspace checkout (root
# `Cargo.toml` with a `[workspace]` table and the only `Cargo.lock`) or one of
# its member directories can be verified without editing the subject. The
# resolution is measured from `cargo metadata --no-deps` (the cargo authority
# on workspace membership, member directories and lib targets) and the lane
# selects ONE workspace package for the extraction run (`charon cargo -p
# <package> --lib` at the workspace root). The effective subject root is the
# workspace root: LLBC local paths (`<member>/src/...`) and rustc dep-info
# paths (absolute under the workspace root) both normalize against it, the
# workspace `Cargo.lock` / `Cargo.toml` are the Cargo identity, and the
# workspace `.rs` set is the D1 fingerprint scope. A non-workspace subject
# keeps the legacy single-crate path byte-identically (isWorkspace = false,
# no cargo metadata probe, no package flag).

type
  RustWorkspaceMember* = object
    ## One cargo workspace member measured from `cargo metadata --no-deps`.
    name*: string
    packageDir*: string   ## absolute member directory (normalized, POSIX)
    memberRel*: string    ## member dir relative to workspace root ("" = root)
    hasLib*: bool         ## the package declares a library target

  RustWorkspaceInfo* = object
    ## `discoverRustWorkspace` outcome. ok=false = fail-closed resolution
    ## failure (cargo metadata unreadable/unparseable); a subject with no
    ## workspace ancestor is ok=true with isWorkspace=false.
    ok*: bool
    reason*: string
    isWorkspace*: bool
    workspaceRoot*: string
    members*: seq[RustWorkspaceMember]
    defaultMembers*: seq[string]
      ## `workspace_default_members` (cargo package ids) measured from the
      ## authoritative metadata and decoded to member package NAMES (no
      ## physical path; issue #1737 hardening). Validated as a duplicate-free
      ## subset of `workspace_members`; recorded for diagnostics only —
      ## package selection stays driven by the declared rust_targets, so a
      ## default-members list can never widen acceptance.

  RustCargoMetadataCheck* = object
    ## Pure validation result of one `cargo metadata --no-deps` document.
    ok*: bool
    reason*: string
    workspaceRoot*: string
    members*: seq[RustWorkspaceMember]
    defaultMembers*: seq[string]

  RustWorkspaceSelection* = object
    ## `selectRustWorkspacePackage` outcome: the effective subject root and
    ## the ONE package the extraction is pinned to ("" / workspaceRoot for a
    ## legacy single-crate subject).
    ok*: bool
    reason*: string
    isWorkspace*: bool
    workspaceRoot*: string
    packageName*: string
    packageDir*: string
    memberRel*: string

func normalizedWorkspacePath(p: string): string {.raises: [].} =
  ## POSIX-normalized directory spelling used for path identity comparisons:
  ## backslashes folded, trailing separators stripped (root kept).
  result = p.replace('\\', '/')
  while result.len > 1 and result[^1] == '/':
    result.setLen(result.len - 1)

func isRustCargoPackageToken*(name: string): bool {.raises: [].} =
  ## Closed cargo package-name token grammar (ASCII alphanumeric, `_`, `-`,
  ## `.`; first character alphanumeric or `_`; bounded length). The token is
  ## interpolated into the pinned charon command line, so quotes, whitespace
  ## and leading dashes fail closed.
  result = name.len > 0 and name.len <= 128 and
    name[0] in {'A'..'Z', 'a'..'z', '0'..'9', '_'}
  if result:
    for c in name:
      if c notin {'A'..'Z', 'a'..'z', '0'..'9', '_', '-', '.'}:
        result = false
        break

func normalizeWorkspaceLlbcPath*(relPath, memberRel: string): string {.raises: [].} =
  ## LLBC local-path normalization for a workspace member: a member-relative
  ## local path (`src/...`) is prefixed with the member directory
  ## (`<member>/src/...`) so it binds against the workspace-root subject file
  ## set. A path that already carries the member prefix (the measured
  ## workspace-root extraction shape), an absolute/embedded path, or any
  ## legacy single-crate path (memberRel = "") is returned unchanged.
  if memberRel.len == 0 or relPath.len == 0:
    result = relPath
  else:
    let norm = normalizedWorkspacePath(relPath)
    if norm.len == 0 or norm[0] == '/' or norm.startsWith(memberRel & "/"):
      result = relPath
    else:
      result = memberRel & "/" & norm

proc parseRustCargoMetadataJson*(output: string):
    tuple[ok: bool, reason: string, meta: JsonNode] {.raises: [].} =
  ## Extract the `cargo metadata --format-version 1` JSON object from the
  ## captured command output. The capture merges stderr into stdout (bounded
  ## temp-file capture), and cargo may print warnings before the single-line
  ## JSON document; the JSON authority is the LAST line that parses as a JSON
  ## object. A multi-line object fallback is kept only when the whole trimmed
  ## capture starts with `{` and ends with `}`. Pure; never accepts a
  ## non-object and never slices an inner object out of an array/scalar.
  result.ok = false
  result.meta = nil
  if output.strip().len == 0:
    result.reason = "cargo metadata produced no output"
    return
  var lastErr = ""
  let lines = output.splitLines()
  var idx = lines.high
  while idx >= 0:
    let t = lines[idx].strip()
    if t.len > 0 and t[0] == '{':
      try:
        let node = parseJson(t)
        if node.kind == JObject:
          result.ok = true
          result.meta = node
          return
      except CatchableError as e:
        lastErr = e.msg
    dec idx
  # Multi-line object fallback ONLY when the whole trimmed capture is the
  # object itself (no leading warning text): a top-level array or scalar can
  # never be laundered into an object by slicing an inner `{...}` span.
  let whole = output.strip()
  if whole.len > 0 and whole[0] == '{' and whole[^1] == '}':
    try:
      let node = parseJson(whole)
      if node.kind == JObject:
        result.ok = true
        result.meta = node
        return
      lastErr = "top-level JSON is not an object"
    except CatchableError as e:
      lastErr = e.msg
  result.reason = "cargo metadata produced no JSON object" &
    (if lastErr.len > 0: ": " & lastErr else: "")


proc validateRustCargoPackage(pkg: JsonNode; memberIds: seq[string];
    wsRoot: string; seenPkgIds, seenPkgNames, seenPkgManifests: var seq[string]):
    tuple[ok: bool, reason: string, member: RustWorkspaceMember] {.raises: [].} =
  ## Validate one `packages[]` entry of a `cargo metadata --no-deps` document
  ## against the declared workspace members. PURE (no IO, no identity fields).
  result.ok = false
  result.member = RustWorkspaceMember()
  if pkg.kind != JObject:
    result.reason = "cargo metadata packages carries a non-object entry " &
      "(fail-closed)"
    return
  let pkgId = pkg{"id"}.getStr("")
  if pkgId.len == 0 or pkgId notin memberIds:
    result.reason = "cargo metadata --no-deps reports a package that is " &
      "not a workspace member (fail-closed)"
    return
  if pkgId in seenPkgIds:
    result.reason = "cargo metadata packages carries a duplicate package " &
      "id (fail-closed)"
    return
  let name = pkg{"name"}.getStr("")
  let manifestPath = pkg{"manifest_path"}.getStr("")
  if name.len == 0 or manifestPath.len == 0:
    result.reason = "cargo metadata package '" & name &
      "' carries no name/manifest_path"
    return
  if name in seenPkgNames:
    result.reason = "cargo metadata packages carries a duplicate package " &
      "name '" & name & "' (fail-closed)"
    return
  if manifestPath in seenPkgManifests:
    result.reason = "cargo metadata packages carries a duplicate " &
      "manifest_path (fail-closed)"
    return
  let pkgDir = normalizedWorkspacePath(parentDir(manifestPath))
  var memberRel = ""
  if pkgDir != wsRoot:
    try:
      memberRel = normalizedWorkspacePath(relativePath(pkgDir, wsRoot))
    except CatchableError:
      memberRel = ""
    if memberRel.len == 0 or memberRel == "." or memberRel == ".." or
        memberRel.startsWith("../") or memberRel[0] == '/':
      result.reason = "cargo metadata member '" & name &
        "' has no workspace-relative directory (manifest '" & manifestPath & "')"
      return
  var hasLib = false
  let targets = pkg{"targets"}
  if targets.isNil or targets.kind != JArray:
    result.reason = "cargo metadata package '" & name &
      "' carries no targets array (fail-closed)"
    return
  for t in targets.elems:
    if t.kind != JObject:
      result.reason = "cargo metadata package '" & name &
        "' carries a non-object target (fail-closed)"
      return
    let kinds = t{"kind"}
    if kinds.isNil or kinds.kind != JArray:
      result.reason = "cargo metadata package '" & name &
        "' carries a target without a kind array (fail-closed)"
      return
    for k in kinds.elems:
      if k.kind != JString or k.getStr().len == 0:
        result.reason = "cargo metadata package '" & name &
          "' carries a non-string or empty target kind (fail-closed)"
        return
      let kindName = k.getStr()
      if kindName == "lib" or kindName == "rlib":
        hasLib = true
  seenPkgIds.add(pkgId)
  seenPkgNames.add(name)
  seenPkgManifests.add(manifestPath)
  result.ok = true
  result.member = RustWorkspaceMember(name: name, packageDir: pkgDir,
    memberRel: memberRel, hasLib: hasLib)

proc validateRustCargoMetadata*(meta: JsonNode; expectedRoot: string):
    RustCargoMetadataCheck {.raises: [].} =
  ## PURE authoritative validation of one `cargo metadata --no-deps
  ## --format-version 1 --locked --offline` document (issue #1737 hardening;
  ## cargo docs: with `--no-deps` the `resolve` key is present and null,
  ## `packages` lists the workspace members only, and
  ## `workspace_default_members` (Cargo >= 1.71) is a subset of
  ## `workspace_members`). Every deviation fails closed with a NAMED reason;
  ## no partial membership is ever accepted. Physical paths (`workspace_root`,
  ## `manifest_path`, `target_directory`) are runtime-only coordinates — this
  ## validator never hashes them and callers must never place them in an
  ## identity projection (D3).
  result.ok = false
  if meta.isNil or meta.kind != JObject:
    result.reason = "cargo metadata document is not a JSON object"
    return
  if not meta.hasKey("resolve"):
    result.reason = "cargo metadata carries no resolve key (--no-deps must " &
      "report \"resolve\": null; fail-closed)"
    return
  let resolveNode = meta{"resolve"}
  if resolveNode.isNil or resolveNode.kind != JNull:
    result.reason = "cargo metadata resolve is not null with --no-deps " &
      "(got " & (if resolveNode.isNil: "absent" else: $resolveNode.kind) &
      "; fail-closed)"
    return
  let wsRootNode = meta{"workspace_root"}
  if wsRootNode.isNil or wsRootNode.kind != JString or
      wsRootNode.getStr().len == 0:
    result.reason = "cargo metadata carries no workspace_root"
    return
  let wsRoot = normalizedWorkspacePath(wsRootNode.getStr())
  let expectedNorm = normalizedWorkspacePath(expectedRoot)
  if expectedNorm.len > 0 and wsRoot != expectedNorm:
    result.reason = "cargo metadata workspace_root != discovered workspace " &
      "root '" & expectedNorm & "' (fail-closed)"
    return
  let memberIdsNode = meta{"workspace_members"}
  if memberIdsNode.isNil or memberIdsNode.kind != JArray:
    result.reason = "cargo metadata carries no workspace_members array"
    return
  var memberIds: seq[string] = @[]
  for m in memberIdsNode.elems:
    if m.kind != JString or m.getStr().len == 0:
      result.reason = "cargo metadata workspace_members carries a non-string " &
        "or empty member id (fail-closed)"
      return
    let id = m.getStr()
    if id in memberIds:
      result.reason = "cargo metadata workspace_members carries a duplicate " &
        "member id (fail-closed)"
      return
    memberIds.add(id)
  if memberIds.len == 0:
    result.reason = "cargo metadata reported no workspace members"
    return
  let defaultNode = meta{"workspace_default_members"}
  if defaultNode.isNil or defaultNode.kind != JArray:
    result.reason = "cargo metadata carries no workspace_default_members " &
      "array (Cargo >= 1.71 is required; fail-closed)"
    return
  var defaultMemberIds: seq[string] = @[]
  for m in defaultNode.elems:
    if m.kind != JString or m.getStr().len == 0:
      result.reason = "cargo metadata workspace_default_members carries a " &
        "non-string or empty member id (fail-closed)"
      return
    let id = m.getStr()
    if id notin memberIds:
      result.reason = "cargo metadata workspace_default_members names a " &
        "member absent from workspace_members (fail-closed)"
      return
    if id in defaultMemberIds:
      result.reason = "cargo metadata workspace_default_members carries a " &
        "duplicate member id (fail-closed)"
      return
    defaultMemberIds.add(id)
  let packages = meta{"packages"}
  if packages.isNil or packages.kind != JArray:
    result.reason = "cargo metadata carries no packages array"
    return
  if packages.len == 0:
    result.reason = "cargo metadata reported no packages for the workspace"
    return
  var seenPkgIds, seenPkgNames, seenPkgManifests: seq[string] = @[]
  var memberNames = initTable[string, string]()
  var members: seq[RustWorkspaceMember] = @[]
  for pkg in packages.elems:
    let pv = validateRustCargoPackage(pkg, memberIds, wsRoot, seenPkgIds,
      seenPkgNames, seenPkgManifests)
    if not pv.ok:
      result.reason = pv.reason
      return
    memberNames[pkg{"id"}.getStr("")] = pv.member.name
    members.add(pv.member)
  for id in memberIds:
    if id notin seenPkgIds:
      result.reason = "cargo metadata workspace_members names a member with " &
        "no package entry (fail-closed)"
      return
  if members.len != memberIds.len:
    result.reason = "cargo metadata package/member count mismatch (fail-closed)"
    return
  var defaultMemberNames: seq[string] = @[]
  for id in defaultMemberIds:
    let nm = memberNames.getOrDefault(id, "")
    if nm.len == 0:
      result.reason = "cargo metadata default member has no package name " &
        "(fail-closed)"
      return
    defaultMemberNames.add(nm)
  members.sort(proc(a, b: RustWorkspaceMember): int = cmp(a.packageDir, b.packageDir))
  result.ok = true
  result.workspaceRoot = wsRoot
  result.members = members
  result.defaultMembers = defaultMemberNames

type
  RustSubjectFootprint* = object
    ## Before/after subject-tree footprint (issue #1737 zero-footprint guard).
    ## `cargoLockDigest`/`cargoManifestDigest` are raw file content sha256 (hex)
    ## with explicit presence flags; `treeStatusDigest` is the full tree status
    ## digest: for a git worktree `git status --porcelain --untracked-files=all
    ## --ignored -- .` PLUS `git diff HEAD --no-color --no-renames
    ## --no-ext-diff -- .` (the status fold alone cannot see further edits to an
    ## already-dirty tracked file), or a deterministic content walk over every
    ## file under the subject root (excluding `.git`/`target`/`.axiom`) for a
    ## non-git subject. Never enters an identity sidecar — this is a relative
    ## pre/post guard.
    ok*: bool
    reason*: string
    cargoLockPresent*: bool
    cargoLockDigest*: string
    cargoManifestDigest*: string
    treeStatusMode*: string   ## "git" | "walk"
    treeStatusDigest*: string

func rustFootprintDriftReason*(pre, post: RustSubjectFootprint): string {.raises: [].} =
  ## PURE before/after comparison: "" iff the footprint is unchanged. A named
  ## fail-closed reason otherwise (never includes physical paths).
  if not pre.ok:
    result = "subject footprint unmeasurable before the run (fail-closed): " &
      pre.reason
  elif not post.ok:
    result = "subject footprint unmeasurable after the run (fail-closed): " &
      post.reason
  else:
    var parts: seq[string] = @[]
    if pre.cargoLockPresent != post.cargoLockPresent:
      parts.add("Cargo.lock " &
        (if post.cargoLockPresent: "created" else: "removed"))
    elif pre.cargoLockDigest != post.cargoLockDigest:
      parts.add("Cargo.lock content changed")
    if pre.cargoManifestDigest != post.cargoManifestDigest:
      parts.add("Cargo.toml content changed")
    if pre.treeStatusMode != post.treeStatusMode or
        pre.treeStatusDigest != post.treeStatusDigest:
      parts.add("subject tree status changed")
    if parts.len == 0:
      result = ""
    else:
      result = "subject tree changed during verification (zero-footprint " &
        "violation, fail-closed): " & parts.join("; ")

proc captureRustSubjectFootprint*(subjectRoot: string): RustSubjectFootprint {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## Capture the subject footprint (Cargo.lock/Cargo.toml content digests +
  ## full tree status). Fail-closed capture result (`ok=false` + reason) when
  ## any required file/dir cannot be read; callers refuse the run.
  result.ok = false
  result.treeStatusMode = ""
  if subjectRoot.len == 0 or not dirExists(subjectRoot):
    result.reason = "subject root is not a directory"
    return
  let lockPath = subjectRoot / "Cargo.lock"
  if fileExists(lockPath):
    try:
      result.cargoLockPresent = true
      result.cargoLockDigest = sha256Hex(readFile(lockPath))
    except CatchableError:
      result.reason = "cannot read Cargo.lock"
      return
  let manPath = subjectRoot / "Cargo.toml"
  if fileExists(manPath):
    try:
      result.cargoManifestDigest = sha256Hex(readFile(manPath))
    except CatchableError:
      result.reason = "cannot read Cargo.toml"
      return
  let (gitOut, gitCode) = execCmdWithTimeout(
    "git rev-parse --show-toplevel", workingDir = subjectRoot, timeoutMs = 15_000)
  if gitCode == 0 and gitOut.strip().len > 0 and dirExists(gitOut.strip()):
    let (statusOut, statusCode) = execCmdWithTimeout(
      "git status --porcelain --untracked-files=all --ignored -- .",
      workingDir = subjectRoot, timeoutMs = 30_000)
    if statusCode != 0:
      result.reason = "git status failed (exit " & $statusCode & ")"
      return
    let (diffOut, diffCode) = execCmdWithTimeout(
      "git diff HEAD --no-color --no-renames --no-ext-diff -- .",
      workingDir = subjectRoot, timeoutMs = 30_000)
    if diffCode != 0:
      result.reason = "git diff failed (exit " & $diffCode & ")"
      return
    result.treeStatusMode = "git"
    result.treeStatusDigest = sha256Hex("git\0status\0" & statusOut &
      "\0diff\0" & diffOut)
    result.ok = true
    return
  var entries: seq[string] = @[]
  var walkError = ""
  try:
    for rel in walkDirRec(subjectRoot, relative = true):
      let norm = rel.replace('\\', '/')
      let first = if '/' in norm: norm[0 ..< norm.find('/')] else: norm
      if first == ".git" or first == "target" or first == ".axiom":
        continue
      let abs = subjectRoot / rel
      if not fileExists(abs):
        continue
      var content = ""
      try:
        content = readFile(abs)
      except CatchableError:
        walkError = "cannot read subject file '" & norm & "'"
        break
      entries.add(norm & "\0" & $content.len & "\0" & sha256Hex(content))
  except CatchableError as e:
    walkError = "cannot walk subject tree: " & e.msg
  if walkError.len > 0:
    result.reason = walkError
    return
  entries.sort()
  result.treeStatusMode = "walk"
  result.treeStatusDigest = sha256Hex("walk\0" & entries.join("\n"))
  result.ok = true

func rustCargoMetadataCommand*(manifestPath: string): string {.raises: [].} =
  ## THE single authoritative `cargo metadata` query (issue #1737 hardening).
  ## `--no-deps` keeps the probe output-neutral (cargo docs: the `resolve` key
  ## is still present and null; dependency resolution/ordering is never
  ## performed and Cargo.lock is never created or rewritten — measured on
  ## cargo 1.75 / nightly: a lock-less, stale-lock or corrupt-lock manifest
  ## still exits 0 with `"resolve": null` and no lock file appears);
  ## `--locked --offline` forbid lock writes and network access. Physical
  ## paths never enter an identity projection; the command is runtime-only.
  "cargo metadata --no-deps --format-version 1 --locked --offline " &
    "--manifest-path " & quoteShell(manifestPath)

func rustCargoLockProbeCommand*(manifestPath: string): string {.raises: [].} =
  ## THE zero-footprint Cargo.lock consistency query (issue #1737 hardening):
  ## `cargo update --workspace --locked --offline` validates the lock against
  ## the manifests using only the local registry cache. Exit 0 means the lock
  ## is consistent. A stale/missing lock exits 101 with the lock bytes
  ## untouched (no lock file is created under --locked). It never downloads
  ## crates (offline) and never writes the lock (--locked). Honest limits:
  ## an external dependency whose index/crate is absent from the local cargo
  ## cache fails offline with a named unverifiable refusal (never a silent
  ## pass), and a lock file newer than the cargo in use fails the same way.
  "cargo update --workspace --locked --offline --manifest-path " &
    quoteShell(manifestPath)

func rustCargoProbeExcerpt(output: string; limit: int = 200): string {.raises: [].} =
  var excerpt = output.strip().replace('\r', ' ').replace('\n', ' ')
  while "  " in excerpt:
    excerpt = excerpt.replace("  ", " ")
  if excerpt.len > limit:
    excerpt = excerpt[0 ..< limit] & "..."
  excerpt

func classifyRustCargoLockProbe*(code: int; output: string):
    tuple[ok: bool, reason: string] {.raises: [].} =
  ## PURE failure classifier for `rustCargoLockProbeCommand` (cargo update
  ## --workspace --locked --offline). Exit 0 -> consistent. The lock-write
  ## refusal markers are the stable cargo diagnostics across toolchains:
  ##   - "cannot update the lock file <p> because --locked was passed ..."
  ##   - "the lock file <p> needs to be updated but --locked was passed ..."
  ##   - "cannot create the lock file <p> because --locked was passed ..."
  ## Every other nonzero exit (offline registry/index unavailable, lock format
  ## newer than the cargo in use, timeout) is a NAMED fail-closed
  ## "unverifiable" refusal, never a silent pass: an unverifiable lock is not
  ## a verified lock.
  if code == 0:
    return (true, "")
  let excerpt = rustCargoProbeExcerpt(output)
  let lockRefusal = output.contains("needs to be updated but --locked was passed") or
    output.contains("cannot update the lock file") or
    output.contains("cannot create the lock file") or
    (output.contains("--locked was passed to prevent this") and
      output.contains("lock file"))
  if lockRefusal:
    return (false, "Cargo.lock is stale or out of sync with Cargo.toml — " &
      "cargo --locked refused to update/create it (fail-closed): " & excerpt)
  if code == -1:
    return (false, "Cargo.lock consistency probe timed out or cargo is " &
      "unspawnable (fail-closed)" &
      (if excerpt.len > 0: ": " & excerpt else: ""))
  if output.contains("-Znext-lockfile-bump") or
      (output.contains("lock file version") and output.contains("requires")):
    return (false, "Cargo.lock format requires a newer cargo than the one " &
      "in use — consistency could not be verified offline (fail-closed): " &
      excerpt)
  if output.contains("failed to parse manifest") or
      output.contains("failed to load manifest") or
      output.contains("failed to parse Cargo.toml") or
      output.contains("could not find Cargo.toml"):
    return (false, "Cargo.toml could not be parsed/loaded by cargo — " &
      "consistency could not be verified offline (fail-closed): " & excerpt)
  if output.contains("failed to parse lock file") or
      output.contains("could not parse lock file") or
      output.contains("failed to load lock file"):
    return (false, "Cargo.lock is malformed or unreadable — consistency " &
      "could not be verified offline (fail-closed): " & excerpt)
  if output.contains("no matching package named") or
      output.contains("registry index was not found") or
      output.contains("attempting to make an HTTP request") or
      output.contains("failed to download") or
      output.contains("offline"):
    return (false, "Cargo.lock consistency could not be verified offline " &
      "(local cargo registry cache unavailable; fail-closed): " & excerpt)
  (false, "Cargo.lock consistency could not be verified offline " &
    "(cargo update --workspace --locked --offline exit " & $code &
    "; fail-closed): " & excerpt)

proc verifyRustCargoLockConsistent*(subjectRoot: string):
    tuple[ok: bool, reason: string] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## Authoritative zero-footprint Cargo.lock consistency check at the
  ## effective subject root (issue #1737 hardening). Delegates to cargo
  ## (`rustCargoLockProbeCommand`) instead of hand-parsing Cargo.lock or
  ## Cargo.toml: a stale lock, a missing lock or an offline-unverifiable lock
  ## is a NAMED fail-closed refusal. The lock file bytes are never rewritten
  ## and a missing lock is never created (--locked, verified by probe).
  if subjectRoot.len == 0 or not dirExists(subjectRoot):
    return (false, "subject root is not a directory (fail-closed)")
  var root = subjectRoot
  try:
    root = absolutePath(subjectRoot)
  except CatchableError:
    return (false, "cannot resolve subject root for the lock consistency " &
      "probe (fail-closed)")
  let manifest = root / "Cargo.toml"
  let lockPath = root / "Cargo.lock"
  if not fileExists(lockPath):
    return (false, "Cargo.lock absent — v1 requires a Cargo crate (fail-closed)")
  if not fileExists(manifest):
    return (false, "Cargo.toml absent — v1 requires a Cargo crate (fail-closed)")
  var lockBefore, manBefore = ""
  try:
    lockBefore = sha256Hex(readFile(lockPath))
    manBefore = sha256Hex(readFile(manifest))
  except CatchableError:
    return (false, "cannot read Cargo.lock/Cargo.toml for the lock consistency " &
      "probe (fail-closed)")
  let cmd = rustCargoLockProbeCommand(manifest)
  let (output, code) = execCmdWithTimeout(cmd, workingDir = root,
                                          timeoutMs = 60_000)
  let classified = classifyRustCargoLockProbe(code, output)
  # Zero-footprint self-check: --locked/--offline must leave the lock and
  # manifest byte-identical (and must not create/remove either file). A tool
  # that mutates the subject while "checking" it fails closed regardless of
  # its exit code.
  if not fileExists(lockPath):
    return (false, "Cargo.lock removed during the lock consistency probe " &
      "(zero-footprint violation, fail-closed)")
  if not fileExists(manifest):
    return (false, "Cargo.toml removed during the lock consistency probe " &
      "(zero-footprint violation, fail-closed)")
  try:
    if sha256Hex(readFile(lockPath)) != lockBefore:
      return (false, "Cargo.lock changed during the lock consistency probe " &
        "(zero-footprint violation, fail-closed)")
    if sha256Hex(readFile(manifest)) != manBefore:
      return (false, "Cargo.toml changed during the lock consistency probe " &
        "(zero-footprint violation, fail-closed)")
  except CatchableError:
    return (false, "cannot re-read Cargo.lock/Cargo.toml after the lock " &
      "consistency probe (fail-closed)")
  classified

proc discoverRustWorkspace*(projectAbs: string): RustWorkspaceInfo {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## Measure the cargo workspace enclosing `projectAbs` (the subject root
  ## itself or its nearest ancestor whose `Cargo.toml` declares a
  ## `[workspace]` table). That upward scan is a MINIMAL candidate pre-step
  ## only (it locates which manifest to hand to cargo); the cargo metadata
  ## probe below is the sole membership/root/target authority. A subject with
  ## no workspace ancestor (or no readable Cargo.toml) is the legacy
  ## single-crate path: ok=true, isWorkspace=false, workspaceRoot=projectAbs —
  ## no cargo probe is run. A workspace ancestor runs the authoritative
  ## `cargo metadata --no-deps --format-version 1 --locked --offline` probe
  ## (output-neutral: --no-deps never resolves dependencies or rewrites
  ## Cargo.lock, --locked/--offline forbid lock writes and network access);
  ## an unavailable/unparseable probe, an explicit non-null/missing `resolve`
  ## key, a missing/inconsistent `workspace_default_members`, or any
  ## member/package inconsistency fails closed (ok=false) because the
  ## extraction cannot select a package without the authority.
  result.ok = false
  result.isWorkspace = false
  if projectAbs.len == 0:
    result.reason = "subject root is empty"
    return
  var absProject = projectAbs
  try:
    absProject = normalizedWorkspacePath(absolutePath(projectAbs))
  except CatchableError:
    result.reason = "subject root path is unresolvable: '" & projectAbs & "'"
    return
  if not fileExists(absProject / "Cargo.toml"):
    result.ok = true
    result.workspaceRoot = absProject
    return
  var wsCandidate = ""
  var dir = absProject
  while dir.len > 0:
    let man = dir / "Cargo.toml"
    if fileExists(man):
      var text = ""
      try:
        text = readFile(man)
      except CatchableError:
        text = ""
      if declaresWorkspaceTable(text):
        wsCandidate = dir
        break
    let parent = parentDir(dir)
    if parent.len == 0 or parent == dir:
      break
    dir = parent
  if wsCandidate.len == 0:
    result.ok = true
    result.workspaceRoot = absProject
    return
  let manifest = wsCandidate / "Cargo.toml"
  let cmd = rustCargoMetadataCommand(manifest)
  let (output, code) = execCmdWithTimeout(cmd, workingDir = wsCandidate,
                                          timeoutMs = 60_000)
  if code != 0:
    var excerpt = output.strip().replace('\r', ' ').replace('\n', ' ')
    if excerpt.len > 160:
      excerpt = excerpt[0 ..< 160] & "..."
    result.reason = "cargo metadata failed for workspace root '" & wsCandidate &
      "' (exit " & $code & "; -1 = timed out or unspawnable)" &
      (if excerpt.len > 0: ": " & excerpt else: "")
    return
  let parsed = parseRustCargoMetadataJson(output)
  if not parsed.ok:
    result.reason = parsed.reason & " for workspace root '" & wsCandidate & "'"
    return
  let check = validateRustCargoMetadata(parsed.meta, wsCandidate)
  if not check.ok:
    result.reason = check.reason
    return
  result.ok = true
  result.isWorkspace = true
  result.workspaceRoot = check.workspaceRoot
  result.members = check.members
  result.defaultMembers = check.defaultMembers

func workspaceMemberForModule(members: seq[RustWorkspaceMember];
                              modulePath: string): int {.raises: [].} =
  ## The workspace member owning a declared module path: longest non-empty
  ## memberRel prefix match (`rustls/src/conn/mod.rs` -> member `rustls`).
  ## "" / unmatched module paths return -1.
  var best = -1
  var bestLen = -1
  let norm = normalizedWorkspacePath(modulePath)
  for i, m in members:
    if m.memberRel.len == 0:
      continue
    if norm == m.memberRel or norm.startsWith(m.memberRel & "/"):
      if m.memberRel.len > bestLen:
        bestLen = m.memberRel.len
        best = i
  best

func workspaceMemberForCratePrefix(members: seq[RustWorkspaceMember];
                                   symbol: string): int {.raises: [].} =
  ## The workspace member whose package name matches the target symbol's
  ## crate prefix (`rustls::conn::IoState::...` -> package `rustls`; cargo
  ## package names fold `-` to `_` in crate names). -1 when no member or
  ## more than one matches (ambiguous).
  let sep = symbol.find("::")
  let prefix = if sep > 0: symbol[0 ..< sep] else: symbol
  if prefix.len == 0:
    return -1
  var hit = -1
  for i, m in members:
    if m.name == prefix or m.name.replace("-", "_") == prefix:
      if hit >= 0 and hit != i:
        return -1
      hit = i
  hit

func selectRustWorkspacePackage*(info: RustWorkspaceInfo; projectAbs: string;
    declaredModules: openArray[string]; declaredSymbols: openArray[string];
    requestedTarget: string = ""): RustWorkspaceSelection {.raises: [].} =
  ## PURE package selection over a measured workspace: decides the effective
  ## subject root and the ONE package the extraction is pinned to.
  ##   - legacy (not a workspace): the subject root itself, no package flag;
  ##   - member directory subject: that member's package;
  ##   - workspace root subject: the package owning the declared targets
  ##     (module-path prefix first, then the symbol crate prefix); a single
  ##     `--target` may disambiguate a multi-package lock; a multi-package
  ##     batch with no disambiguation fails closed (one extraction run
  ##     carries ONE package). A single-member workspace or a single-lib
  ##     workspace is the last fallback. A selected package without a library
  ##     target fails closed (the extraction pins `--lib`).
  if not info.ok:
    return RustWorkspaceSelection(ok: false, reason: info.reason)
  if not info.isWorkspace:
    return RustWorkspaceSelection(ok: true, isWorkspace: false,
      workspaceRoot: info.workspaceRoot, packageName: "",
      packageDir: info.workspaceRoot, memberRel: "")
  let absProject = normalizedWorkspacePath(projectAbs)
  var chosen = -1
  if absProject != info.workspaceRoot:
    for i, m in info.members:
      if m.packageDir == absProject:
        chosen = i
        break
    if chosen < 0:
      var names: seq[string] = @[]
      for m in info.members:
        names.add(m.name & " (" & (if m.memberRel.len > 0: m.memberRel else: ".") & ")")
      return RustWorkspaceSelection(ok: false,
        reason: "subject root '" & absProject & "' is not a member of the cargo " &
          "workspace '" & info.workspaceRoot & "' (members: " & names.join(", ") & ")")
  else:
    var mapped: seq[int] = @[]
    let n = min(declaredModules.len, declaredSymbols.len)
    for i in 0 ..< n:
      var idx = workspaceMemberForModule(info.members, declaredModules[i])
      if idx < 0:
        idx = workspaceMemberForCratePrefix(info.members, declaredSymbols[i])
      if idx >= 0 and idx notin mapped:
        mapped.add(idx)
    if mapped.len == 1:
      chosen = mapped[0]
    elif mapped.len > 1:
      if requestedTarget.len > 0:
        var idx = workspaceMemberForCratePrefix(info.members, requestedTarget)
        if idx < 0:
          for i in 0 ..< n:
            if declaredSymbols[i] == requestedTarget:
              idx = workspaceMemberForModule(info.members, declaredModules[i])
              if idx < 0:
                idx = workspaceMemberForCratePrefix(info.members, declaredSymbols[i])
              break
        if idx >= 0 and idx in mapped:
          chosen = idx
      if chosen < 0:
        var names: seq[string] = @[]
        for idx in mapped:
          names.add(info.members[idx].name)
        return RustWorkspaceSelection(ok: false,
          reason: "declared rust_targets span multiple cargo workspace packages (" &
            names.join(", ") & "); one extraction run carries ONE package — " &
            "split the lock per package or pass --target (fail-closed)")
    else:
      if requestedTarget.len > 0:
        let idx = workspaceMemberForCratePrefix(info.members, requestedTarget)
        if idx >= 0:
          chosen = idx
      if chosen < 0:
        var libMembers: seq[int] = @[]
        for i, m in info.members:
          if m.hasLib:
            libMembers.add(i)
        if libMembers.len == 1:
          chosen = libMembers[0]
        else:
          var names: seq[string] = @[]
          for m in info.members:
            names.add(m.name & " (" & (if m.memberRel.len > 0: m.memberRel else: ".") & ")")
          return RustWorkspaceSelection(ok: false,
            reason: "cannot select a cargo workspace package for the declared " &
              "rust_targets (members: " & names.join(", ") & ") — name a module " &
              "under the member directory or pass --target (fail-closed)")
  let m = info.members[chosen]
  if not m.hasLib:
    return RustWorkspaceSelection(ok: false,
      reason: "workspace package '" & m.name & "' has no library target " &
        "(--lib extraction requires a lib target, fail-closed)")
  RustWorkspaceSelection(ok: true, isWorkspace: true,
    workspaceRoot: info.workspaceRoot, packageName: m.name,
    packageDir: m.packageDir, memberRel: m.memberRel)

proc rustSubjectCargoPreflight*(subjectRoot: string):
    tuple[ok: bool, reason: string, cargo: RustCargoIdentity] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## (b) Cargo crate identity, also the pre-extraction subject input contract
  ## preflight (issue #1732): the Rust lane calls this BEFORE `charon cargo`
  ## so a lock-less subject is refused (exit 3) before extraction can create
  ## Cargo.lock in the subject checkout. Cargo.lock digest mirrors run_context.nim's
  ## nimble.lock construction byte-for-byte (sha256FileT → raw bytes →
  ## sha256Hex); Cargo.toml digest is the same definition. Absent or
  ## unreadable → fail-closed with the offending file named.
  let lockPath = subjectRoot / "Cargo.lock"
  if not fileExists(lockPath):
    let wsRoot = enclosingWorkspaceRoot(subjectRoot)
    var reason =
      "Cargo.lock absent — v1 requires a Cargo crate (fail-closed)"
    if wsRoot.len > 0:
      reason.add("; the subject is a workspace member: the only Cargo.lock " &
        "is the workspace lock at '" & wsRoot & "/Cargo.lock'. v1 supports " &
        "single-crate subjects only — a workspace member is not a " &
        "supported subject root (issue #1292)")
    return (false, reason, RustCargoIdentity())
  let lockRaw = sha256FileT(lockPath)
  if lockRaw.isErr():
    return (false, "cannot read Cargo.lock: " & lockRaw.error,
            RustCargoIdentity())
  var lockStr = newString(32)
  for i in 0 .. 31:
    lockStr[i] = char(lockRaw.value[i])
  let manPath = subjectRoot / "Cargo.toml"
  if not fileExists(manPath):
    return (false,
      "Cargo.toml absent — v1 requires a Cargo crate (fail-closed)",
      RustCargoIdentity())
  let manRaw = sha256FileT(manPath)
  if manRaw.isErr():
    return (false, "cannot read Cargo.toml: " & manRaw.error,
            RustCargoIdentity())
  var manStr = newString(32)
  for i in 0 .. 31:
    manStr[i] = char(manRaw.value[i])
  # (b2) Cargo.lock consistency (issue #1737 hardening). cargo is the
  # authority on whether the lock is in sync with the manifests: a stale or
  # missing lock is a NAMED fail-closed refusal before extraction, and the
  # zero-footprint probe (`cargo update --workspace --locked --offline`)
  # never rewrites or creates the lock. Runs only after the raw digests are
  # measured so the existing golden digests and lock-absent / manifest-absent
  # reasons are unchanged. Environment-provided cargo absence stays ADVISORY
  # (productization_contract.md Rust lane preflight): when no cargo executable
  # is available the consistency probe is skipped and the lane's own
  # extraction gate owns the fail-closed unknown-only exit 1 (no certificate
  # can be issued without cargo).
  var cargoAvailable = false
  try:
    cargoAvailable = findExe("cargo").len > 0
  except CatchableError:
    cargoAvailable = false
  if cargoAvailable:
    let lockConsistent = verifyRustCargoLockConsistent(subjectRoot)
    if not lockConsistent.ok:
      return (false, lockConsistent.reason, RustCargoIdentity())
  (true, "", RustCargoIdentity(
    lockfileDigest: sha256Hex(lockStr),
    manifestDigest: sha256Hex(manStr)))

proc rustSubjectInputContract*(root: JsonNode; subjectRoot: string;
    depInfoPath: string = ""): RustInputContractResult {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## THE input contract: (a) file-table pre-validation → (b) Cargo identity
  ## → (c) binding. With `depInfoPath` the binding is the rustc dep-info
  ## contract (the authoritative input set); without it the legacy exact
  ## set equality applies. First failure wins; the reason names the rule and
  ## the offending paths.
  result.ok = false

  # (a) LLBC file-table pre-validation — before anything consumes the LLBC.
  let ft = validateLlbcFileTable(root)
  if not ft.ok:
    result.reason = "LLBC files table pre-validation failed: " & ft.reason
    result.rejection = ft.rejection
    return
  result.localFiles = ft.entries
  result.embeddedFiles = ft.embedded

  # (b) Cargo crate identity — v1 requires a Cargo crate.
  let cargoStep = rustSubjectCargoPreflight(subjectRoot)
  if not cargoStep.ok:
    result.reason = cargoStep.reason
    return
  result.cargo = cargoStep.cargo

  # (c1) the subject `.rs` file set (rustSourcePolicy → same D1 collector).
  let collected = collectSubjectFileSet(subjectRoot, rustSourcePolicy)
  result.usedFallback = collected.usedFallback
  var records: seq[seq[byte]]
  for relEntry in collected.paths:
    if unicode.validateUtf8(relEntry) >= 0:
      result.reason = "invalid UTF-8 subject filename '" & relEntry & "'"
      return
    let digestInfo = sha256FileT(subjectRoot / relEntry)
    if digestInfo.isErr():
      result.reason = "cannot read subject file '" & relEntry & "': " &
        digestInfo.error
      return
    let hex = rawDigestHex(digestInfo.value)
    records.add(encodeFingerprintRecord(relEntry, digestInfo.value))
    result.subjectFiles.add(RustSubjectFileDigest(
      relPath: relEntry, sha256: hex))
  result.subjectFiles.sort(proc(a, b: RustSubjectFileDigest): int =
    cmp(a.relPath, b.relPath))
  result.subjectFingerprint = finalizeSourceFingerprint(records)

  # (c2) binding — dep-info mode when the lane supplies the rustc dep-info,
  # legacy exact mode otherwise.
  if depInfoPath.len > 0:
    if not fileExists(depInfoPath):
      result.reason = "rust subject input contract FAILED (dep-info absent — " &
        "the authoritative rustc input set is unavailable, fail-closed): " &
        depInfoPath
      return
    var depText = ""
    try:
      depText = readFile(depInfoPath)
    except CatchableError as e:
      result.reason = "rust subject input contract FAILED (dep-info " &
        "unreadable — fail-closed): " & depInfoPath & ": " & e.msg
      return
    result.depInfoDigest = sha256Hex(depText)
    var depRel: seq[string] = @[]
    for tok in depInfoTokens(depText):
      let rel = subjectRelativePath(tok, subjectRoot)
      if rel.len > 0 and rel notin depRel:
        depRel.add(rel)
    result.depInfoFiles = depRel
    # (c2-i) every LLBC local file is a dep-info input.
    var missingInDep: seq[string] = @[]
    for e in ft.entries:
      if e.relPath notin depRel:
        missingInDep.add(e.relPath)
    # (c2-ii) every dep-info subject input exists on disk.
    var depMissingOnDisk: seq[string] = @[]
    for rel in depRel:
      if not fileExists(subjectRoot / rel):
        depMissingOnDisk.add(rel)
    # (c2-iii) no embedded entry masquerades as a subject file: an embedded
    # content hash equal to a subject `.rs` hash means the LLBC carries the
    # subject source under a non-subject path (the file-table validator
    # classified it as generated) — fail closed.
    var masquerade: seq[string] = @[]
    for emb in ft.embedded:
      for sf in result.subjectFiles:
        if emb.contentSha256 == sf.sha256:
          masquerade.add(emb.rawPath & " ≡ " & sf.relPath)
    # (c2-iv) the LLBC local files hash-match disk (the existing pure half,
    # exact-set category disabled: cfg-excluded subject files are allowed).
    let problems = equivalenceProblems(ft.entries, result.subjectFiles,
                                       requireExact = false)
    var allProblems: seq[string] = @[]
    if missingInDep.len > 0:
      allProblems.add("LLBC local file(s) missing from the rustc dep-info " &
        "input set: [" & missingInDep.join(", ") & "]")
      let wsPrefix = workspacePrefixMismatch(ft.entries, subjectRoot)
      if wsPrefix.len > 0:
        allProblems.add("workspace-relative LLBC paths: every local file " &
          "is prefixed '" & wsPrefix & "/' and exists under the subject " &
          "root only after stripping that segment — the extraction ran at " &
          "a workspace root while the subject is the member directory. v1 " &
          "does not normalize workspace-relative LLBC paths (single-crate " &
          "subjects only — issue #1292)")
    if depMissingOnDisk.len > 0:
      allProblems.add("dep-info input(s) missing on disk: [" &
        depMissingOnDisk.join(", ") & "]")
    if masquerade.len > 0:
      allProblems.add("embedded content masquerades as subject source: [" &
        masquerade.join("; ") & "]")
    for p in problems:
      allProblems.add(p)
    if allProblems.len > 0:
      result.reason = "rust subject input contract FAILED (LLBC not current " &
        "with the subject source — fail-closed): " & allProblems.join("; ")
      return
    result.ok = true
    return

  # (c2-legacy) exact equivalence — path sets EXACTLY equal, per-path hashes
  # equal; the comparison itself is the pure equivalenceProblems func above.
  let problems = equivalenceProblems(ft.entries, result.subjectFiles)
  if problems.len > 0:
    result.reason = "rust subject input contract FAILED (LLBC not current " &
      "with the subject source — fail-closed): " & problems.join("; ")
    return
  result.ok = true

# ---------------------------------------------------------------------------
# signatureHash binding I/O boundary (issue #223)
# ---------------------------------------------------------------------------

func rootListText(roots: openArray[string]): string {.raises: [].} =
  var parts: seq[string] = @[]
  for r in roots:
    parts.add("'" & r & "'")
  parts.join(", ")

proc rustTargetModuleSource(roots: openArray[string]; moduleRel: string;
                            idx: int): tuple[source, path, reason: string] {.raises: [],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if moduleRel.len == 0:
    return ("", "", "rust_targets[" & $idx & "].module empty: the signature cannot be bound (fail-closed)")
  var source = ""
  var path = ""
  for root in roots:
    if root.len == 0:
      continue
    let candidate = root / moduleRel
    var text = ""
    try:
      if not fileExists(candidate):
        continue
      text = readFile(candidate)
    except CatchableError:
      return ("", "", "rust_targets[" & $idx & "].module unreadable: '" & candidate &
              "' (fail-closed)")
    if path.len == 0:
      source = text
      path = candidate
    elif text != source:
      return ("", "", "rust_targets[" & $idx & "].module ambiguous: '" & moduleRel &
              "' names distinct files under " & rootListText(roots) &
              " ('" & path & "' vs '" & candidate & "') — no binding is chosen (fail-closed)")
  if path.len == 0:
    return ("", "", "rust_targets[" & $idx & "].module unresolvable: '" & moduleRel &
            "' is not a file under " & rootListText(roots) & " (fail-closed)")
  (source, path, "")

proc loadRustTargetModuleSources*(roots: openArray[string];
    lockData: JsonNode): tuple[ok: bool, sources, paths: Table[string, string], reason: string] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Load module texts at the Infrastructure I/O boundary for all `rust_targets`
  ## entries so `src/core/trusted/axiom_pragmas_procs` stays pure.
  result.sources = initTable[string, string]()
  result.paths = initTable[string, string]()
  result.ok = true
  if lockData.isNil:
    return
  let targetsNode = lockData.getOrDefault("rust_targets")
  if targetsNode.isNil or targetsNode.kind != JArray:
    return
  for i in 0 ..< targetsNode.len:
    let entry = targetsNode[i]
    if entry.kind != JObject:
      continue
    let declaredNode = entry.getOrDefault("signatureHash")
    if declaredNode.isNil or declaredNode.kind != JString:
      continue
    let declared = declaredNode.getStr()
    if declared.len != 64:
      continue
    var hexOk = true
    for ch in declared:
      if ch notin {'0'..'9', 'a'..'f'}:
        hexOk = false
        break
    if not hexOk:
      continue
    let moduleRel = entry.getOrDefault("module").getStr()
    if moduleRel.len > 0 and result.sources.hasKey(moduleRel):
      continue
    let modRes = rustTargetModuleSource(roots, moduleRel, i)
    if modRes.reason.len > 0:
      result.ok = false
      result.reason = modRes.reason
      return
    result.sources[moduleRel] = modRes.source
    result.paths[moduleRel] = modRes.path

proc verifyRustSignatureBinding*(roots: openArray[string];
    lockData: JsonNode): RustSignatureBinding {.raises: [],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let targetsNode = lockData.getOrDefault("rust_targets")
  if targetsNode.isNil:
    return RustSignatureBinding(checked: false, ok: true)
  if targetsNode.kind != JArray:
    return RustSignatureBinding(checked: true, ok: false,
      reason: "rust_targets must be an array")
  let loaded = loadRustTargetModuleSources(roots, lockData)
  if not loaded.ok:
    # Check missing/malformed signatureHash on earlier entries before reporting
    # module resolution errors on later entries, preserving failure precedence.
    let pre = verifyRustSignatureBindingFromSources(loaded.sources, lockData, loaded.paths)
    if not pre.ok and ("signatureHash missing" in pre.reason or
                       "signatureHash malformed" in pre.reason or
                       "not an object" in pre.reason):
      return pre
    return RustSignatureBinding(checked: true, ok: false, reason: loaded.reason)
  verifyRustSignatureBindingFromSources(loaded.sources, lockData, loaded.paths)

{.pop.}
