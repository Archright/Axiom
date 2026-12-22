import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}

## Side-ref certificate ledger (certification-continuity Phase 4 — §4.3/INV-8).
##
## Append-only ledger on the OUT-OF-TREE side ref `refs/heads/axiom/
## certificates` — never part of the main tree (INV-8). Each append is one
## commit containing `<certId>.json` (the canonical certificate bytes of one
## subject-continuity certificate; certId = subjectId). The ref update is a
## fast-forward CAS: PATCH with force=false against the tip read moments
## earlier. Every attempt — the first one included — checks that the tip it
## will parent on does not already contain the subject. A concurrent move
## makes the PATCH fail (422) and the append RETRIES on conflict (bounded:
## re-read tip → re-check subject uniqueness → rebuild on the moved tip →
## PATCH again, ≤ LedgerAppendMaxAttempts attempts), then FAILS CLOSED on
## exhaustion — no force, no overwrite, no duplicate entry (§8.2 REST
## git/refs).
##
## Object pipeline (Git Data API): blob (certificate bytes) → tree with the
## current tip as base_tree → commit with parent = tip → FF ref update.
## Transport is injectable (fetch/post/patch + tip reader); the live builders
## Live builders: liveFetcher/livePoster (bottom of this file).
## Journaling the `ledger-append` record is the caller's job (CLI boundary).

import std/[algorithm, base64, json, os, osproc, streams, strtabs, strutils, httpclient, times]
import core/axiom_pragmas
import core/results
import verification/canonical_json
from infrastructure/certificate_attestation import verifyCertificateAttestation
import infrastructure/logging_facade

axiomIoBoundary()

type
  JsonFetcher* = proc(url: string): Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception].}
    ## Injectable GET transport. Live implementation converts every failure
    ## into an err Result; unit tests inject fakes that never raise.
  JsonPoster* = proc(url: string; body: string): Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception].}
    ## Injectable POST transport (same convention as JsonFetcher).
  JsonPatcher* = proc(url: string; body: string): Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception].}
    ## Injectable PATCH transport (same convention as JsonFetcher).
  LedgerTipFetcher* = proc(repo: string): Result[string, string] {.raises: [CatchableError, OSError, Exception].}
    ## Read the current ledger tip commit sha for a repo. ok("") = the side
    ## ref does not exist yet (first append must create it). ok(sha) = tip.

  LedgerTransport* = object
    fetch*: JsonFetcher
    post*: JsonPoster
    patch*: JsonPatcher
    tip*: LedgerTipFetcher

const
  LedgerRefName* = "refs/heads/axiom/certificates"
    ## The out-of-tree side ref (INV-8) — main tree never contains the ledger.
  AdmissionsRefName* = "refs/heads/axiom/admissions"
    ## Admission artifacts side ref (ADR-0022) — out of tree like the cert
    ## ledger; each append is one `<runId>-<runAttempt>.json` canonical
    ## admission payload.
    ## (The `refs/heads/axiom/canonical-acceptances` R(H) ledger constant was
    ## RETIRED 2026-10-07 — authority_contract.md §5.4; the ref itself is
    ## preserved, only the writer surface was removed.)
  GitHubApiBase* = "https://api.github.com"
  EmptyTreeSha* = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"
    ## Well-known empty-tree OID — the ledger ROOT commit's tree.
  LedgerCommitMessagePrefix* = "axiom: certificate ledger append "
    ## Commit messages are provenance only — the git objects are the store.
  RefConflictMarker* = "-> 422"
    ## The conflict marker every ref-CAS transport embeds in a non-fast-forward
    ## / raced-ref error. `isRefConflictError` and the offline local git
    ## transport share this ONE spelling so the bounded retry (re-read tip →
    ## rebuild → CAS) triggers identically for live GitHub and local git.

func singleRefApiPath*(refName: string): string {.raises: [].} =
  ## Single-ref GET/PATCH endpoints take the ref WITHOUT the leading
  ## `refs/` prefix (e.g. `heads/axiom/certificates`), while ref-creation
  ## POST bodies keep the full `refs/heads/...` form. GitHub returns
  ## 404/422 for the doubled prefix (observed 2026-09-15:
  ## /git/ref/refs/heads/... -> 404; /git/ref/heads/... -> 200).
  if refName.startsWith("refs/"):
    refName[5 .. ^1]
  else:
    refName

func ledgerCertId*(node: JsonNode): Result[string, string] {.raises: [].} =
  ## certId = subjectId of a subject-continuity certificate (64 hex). Any
  ## other payload is not a ledger-able certificate (fail-closed).
  if node.isNil or node.kind != JObject:
    return err("ledger_side_ref: certificate is not a JSON object")
  if node.getOrDefault("kind").getStr("") != "subject-continuity":
    return err("ledger_side_ref: not a subject-continuity certificate (fail-closed)")
  let id = node.getOrDefault("subjectId").getStr("")
  if id.len != 64:
    return err("ledger_side_ref: subjectId must be 64 hex chars (fail-closed)")
  for c in id:
    if c notin {'0'..'9', 'a'..'f'}:
      return err("ledger_side_ref: subjectId must be 64 lowercase hex chars (fail-closed)")
  ok(id)

# ---------------------------------------------------------------------------
# Pure response decoders (fail-closed on missing fields)
# ---------------------------------------------------------------------------

func shaFromObject*(node: JsonNode): Result[string, string] {.raises: [].} =
  ## `{"object": {"sha": ...}}` (ref read/update responses).
  if node.isNil or node.kind != JObject:
    return err("ledger_side_ref: response is not an object")
  let sha = node{"object"}{"sha"}
  if sha.isNil or sha.kind != JString or sha.getStr().len == 0:
    return err("ledger_side_ref: response missing object.sha")
  ok(sha.getStr())

func shaFromNode*(node: JsonNode): Result[string, string] {.raises: [].} =
  ## `{"sha": ...}` (blob/tree/commit creation responses).
  if node.isNil or node.kind != JObject:
    return err("ledger_side_ref: response is not an object")
  let sha = node{"sha"}
  if sha.isNil or sha.kind != JString or sha.getStr().len == 0:
    return err("ledger_side_ref: response missing sha")
  ok(sha.getStr())

func ledgerScanIndexFromTree*(node: JsonNode): Result[seq[tuple[certId, blobSha: string]], string] {.raises: [].} =
  ## `{"tree": [{path, type, sha}...]}` → (certId, blobSha) pairs for every
  ## blob under the ledger ref, sorted by certId — the ONE listing decoder
  ## every tree consumer flows through (listEntriesFromTree is its id
  ## projection). Any entry that is not a "<64-hex>.json" blob, or a blob
  ## entry without a sha, is a ledger-integrity violation (fail-closed —
  ## garbage and sha-less entries are never silently skipped). The blob sha
  ## is what makes a 3+N scan possible: one recursive tree read pins the
  ## (path, blob sha) map, so each certificate afterwards is a single blob
  ## request (the append-only FF ledger never rewrites a listed entry).
  if node.isNil or node.kind != JObject:
    return err("ledger_side_ref: tree response is not an object")
  let tree = node{"tree"}
  if tree.isNil or tree.kind != JArray:
    return err("ledger_side_ref: tree response missing tree array")
  var entries: seq[tuple[certId, blobSha: string]] = @[]
  for entry in tree.getElems():
    if entry.kind != JObject:
      return err("ledger_side_ref: malformed tree entry (fail-closed)")
    let etype = entry.getOrDefault("type").getStr("")
    if etype != "blob":
      continue
    let path = entry.getOrDefault("path").getStr("")
    if not path.endsWith(".json"):
      return err("ledger_side_ref: non-JSON file in certificate ledger (fail-closed): " & path)
    let id = path[0 ..< path.len - ".json".len]
    if id.len != 64:
      return err("ledger_side_ref: non-canonical file in certificate ledger (fail-closed): " & path)
    for c in id:
      if c notin {'0'..'9', 'a'..'f'}:
        return err("ledger_side_ref: non-hex file in certificate ledger (fail-closed): " & path)
    let sha = entry.getOrDefault("sha")
    if sha.isNil or sha.kind != JString or sha.getStr().len == 0:
      return err("ledger_side_ref: blob entry missing sha for " & path & " (fail-closed)")
    entries.add((certId: id, blobSha: sha.getStr()))
  entries.sort()
  ok(entries)

func listEntriesFromTree*(node: JsonNode): Result[seq[string], string] {.raises: [].} =
  ## `{"tree": [{path, type, sha}...]}` → all blob paths under the ledger
  ## ref, as the id projection of ledgerScanIndexFromTree (single validation
  ## SSOT — fail-closed identically).
  let index = ledgerScanIndexFromTree(node)
  if index.isErr:
    return err(index.error)
  var ids: seq[string] = @[]
  for entry in index.get:
    ids.add(entry.certId)
  ok(ids)

func decodeBlobContent*(b64: string): Result[string, string] {.raises: [].} =
  ## Minimal base64 decoder for GitHub blob API content fields (same shape as
  ## cli/merge_cli.decodeBase64 — stdlib-free per house convention). Invalid
  ## length or non-alphabet input → err (fail-closed).
  const tbl = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  func val(c: char): int {.raises: [].} =
    let i = tbl.find(c)
    if i >= 0: i else: -1
  var decoded = ""
  var acc = 0
  var bits = 0
  for c in b64:
    if c == '\n' or c == '\r':
      continue
    if c == '=':
      break
    let v = val(c)
    if v < 0:
      return err("ledger_side_ref: invalid base64 character in blob content (fail-closed)")
    acc = (acc shl 6) or v
    bits += 6
    if bits >= 8:
      bits -= 8
      decoded.add(char((acc shr bits) and 0xFF))
  ok(decoded)

func blobEntrySha*(node: JsonNode; certId: string): Result[string, string] {.raises: [].} =
  ## Locate the `<certId>.json` blob entry in a recursive tree response and
  ## return its sha. Missing entry → err (the ledger never had this cert —
  ## caller decides; a missing sha on a present entry → err, fail-closed).
  if node.isNil or node.kind != JObject:
    return err("ledger_side_ref: tree response is not an object")
  let tree = node{"tree"}
  if tree.isNil or tree.kind != JArray:
    return err("ledger_side_ref: tree response missing tree array")
  let want = certId & ".json"
  for entry in tree.getElems():
    if entry.kind != JObject:
      return err("ledger_side_ref: malformed tree entry (fail-closed)")
    if entry.getOrDefault("type").getStr("") != "blob":
      continue
    if entry.getOrDefault("path").getStr("") != want:
      continue
    let sha = entry{"sha"}
    if sha.isNil or sha.kind != JString or sha.getStr().len == 0:
      return err("ledger_side_ref: blob entry missing sha for " & want & " (fail-closed)")
    return ok(sha.getStr())
  err("ledger_side_ref: certificate " & want & " not in ledger (fail-closed)")

# ---------------------------------------------------------------------------
# Offline local-git transport — pure plumbing decoders (fail-closed)
# ---------------------------------------------------------------------------
#
# `localGitLedgerTransport` speaks the EXACT same URL-dispatch contract as
# `liveLedgerTransport` (same 9 shapes, same JSON responses) but resolves them
# against a dedicated local bare git repo instead of the GitHub REST API. That
# makes the Rust provenance ledger work with no GITHUB_TOKEN and no network
# (root cause of issue #667). The decoders below are pure; the subprocess
# boundary lives outside the pushed `raises: []` scope (mirroring the live
# transport placement at the bottom of this file).

type
  GitRunner* = proc(args: seq[string]; stdin: string; env: seq[(string, string)]): Result[string, string]
    {.raises: [CatchableError, OSError, Exception].}
    ## Injectable git subprocess runner (argv only — never a shell). `args` is
    ## the full git argv WITHOUT the program name; `stdin` is written verbatim
    ## to the child's stdin; `env` entries override the inherited environment.
    ## Default implementation: `defaultGitRunner`. Tests inject a wrapper to
    ## simulate a concurrent ref move between the tip read and the CAS patch.

  GitTreeEntry = object
    ## One `git ls-tree -r -z` record (path + object type + 40-hex oid).
    path: string
    kind: string
    sha: string

func isLocalGitOid(s: string): bool {.raises: [].} =
  ## Lowercase 40-hex sha-1 object name — the only OID form the consumer
  ## accepts (and the one `git init --object-format=sha1` forces).
  if s.len != 40:
    return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f'}:
      return false
  true

func parseGitTreeListing(output: string): Result[seq[GitTreeEntry], string] {.raises: [].} =
  ## Parse the raw `git ls-tree -r --full-tree -z` stream into entries.
  ## Records are NUL-terminated `<mode> SP <type> SP <oid> TAB <path>`. A
  ## malformed record, a non-hex oid, or an empty path is an error — never a
  ## silently skipped entry (an incomplete listing must never look complete).
  var entries: seq[GitTreeEntry] = @[]
  var start = 0
  var i = 0
  while i <= output.len:
    if i == output.len or output[i] == '\0':
      let record = output[start ..< i]
      start = i + 1
      if record.len == 0:
        if i == output.len:
          break
        return err("ledger_side_ref: empty ls-tree record (fail-closed)")
      let tab = record.find('\t')
      if tab < 0:
        return err("ledger_side_ref: ls-tree record missing meta/path tab (fail-closed)")
      let meta = record[0 ..< tab].split(' ')
      if meta.len != 3:
        return err("ledger_side_ref: ls-tree meta is not 3 fields (fail-closed)")
      if not isLocalGitOid(meta[2]):
        return err("ledger_side_ref: ls-tree oid is not 40 lowercase hex (fail-closed)")
      if tab + 1 >= record.len:
        return err("ledger_side_ref: ls-tree record has an empty path (fail-closed)")
      let path = record[tab + 1 .. ^1]
      entries.add(GitTreeEntry(path: path, kind: meta[1], sha: meta[2]))
    inc i
  ok(entries)

func parseGitCommitTreeOid(output: string): Result[string, string] {.raises: [].} =
  ## `git cat-file -p <commit>` → the `tree <oid>` header oid. The first line
  ## IS the tree line for a commit object; anything else is malformed.
  let nl = output.find('\n')
  let firstLine = if nl >= 0: output[0 ..< nl] else: output
  if not firstLine.startsWith("tree ") or firstLine.len <= 5:
    return err("ledger_side_ref: commit object missing tree header (fail-closed)")
  let oid = firstLine[5 .. ^1].strip()
  if not isLocalGitOid(oid):
    return err("ledger_side_ref: commit tree oid is not 40 lowercase hex (fail-closed)")
  ok(oid)

func gitUrlSuffix(url: string): Result[string, string] {.raises: [].} =
  ## The path after `.../git/` in a GitHub Git Data API URL — the dispatch
  ## key shared by every live URL shape (e.g. `commits/<sha>`,
  ## `trees/<sha>?recursive=1`, `blobs`, `refs/heads/axiom/...`).
  const marker = "/git/"
  let idx = url.find(marker)
  if idx < 0 or idx + marker.len >= url.len:
    return err("ledger_side_ref: URL has no /git/ segment (fail-closed)")
  ok(url[idx + marker.len .. ^1])

func fullRefFromApiPath(path: string): string {.raises: [].} =
  ## Inverse of singleRefApiPath: `heads/axiom/x` → `refs/heads/axiom/x`.
  if path.startsWith("refs/"):
    path
  else:
    "refs/" & path

# ---------------------------------------------------------------------------
# Read side — `ax cert ledger-list` basis (Phase 5 continuity consumption)
# ---------------------------------------------------------------------------

proc fetchTipTree*(transport: LedgerTransport; repo, tip, context: string): Result[JsonNode, string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Shared tip-tree reader for every side-ref read: resolves the tip COMMIT
  ## sha to its tree (GET /git/commits/<tip> → .tree.sha) and then reads that
  ## tree recursively (GET /git/trees/<treeSha>?recursive=1). GitHub's Git
  ## Data API does not serve a commit sha as a tree object, and the
  ## well-known empty tree (EmptyTreeSha — every ledger ROOT commit's tree)
  ## is not a materialized fetchable object at all (observed 2026-10-06:
  ## /git/trees/<root-commit-sha> and /git/trees/<EmptyTreeSha> both → 404,
  ## which fail-closed every FIRST append and every consult on a root-only
  ## ledger). A tip resolving to EmptyTreeSha is therefore normalized to a
  ## synthetic EMPTY listing ({"tree": []} — there are no entries by
  ## definition); a 404 on any other tree still fails closed. `context`
  ## prefixes every error so each caller keeps its own message identity.
  if repo.len == 0:
    return err(context & ": empty repo")
  if tip.len == 0:
    return err(context & ": empty tip (fail-closed)")
  let commitUrl = GitHubApiBase & "/repos/" & repo & "/git/commits/" & tip
  let commitResponse = transport.fetch(commitUrl)
  if commitResponse.isErr:
    return err(context & ": ledger commit read for tip " & tip & ": " & commitResponse.error)
  let treeSha = commitResponse.get{"tree"}{"sha"}
  if treeSha.isNil or treeSha.kind != JString or treeSha.getStr().len == 0:
    return err(context & ": commit response missing tree.sha for tip " & tip & " (fail-closed)")
  if treeSha.getStr() == EmptyTreeSha:
    return ok(%*{"tree": []})
  let treeUrl = GitHubApiBase & "/repos/" & repo & "/git/trees/" & treeSha.getStr() & "?recursive=1"
  let treeResponse = transport.fetch(treeUrl)
  if treeResponse.isErr:
    return err(context & ": ledger tree read for tip " & tip & ": " & treeResponse.error)
  # Truncated listings are never consumed: GitHub marks oversized tree
  # responses with truncated=true and silently omits entries — a side-ref
  # read built on it would be an INCOMPLETE fact (a scan could miss certs →
  # a false NO_CERT; a duplicate re-check could miss a subject → duplicate
  # append). Every side-ref read flows through this one boundary, so the
  # fail-closed lives here: the caller gets an error, never a partial
  # listing that looks complete.
  let truncated = treeResponse.get{"truncated"}
  if not truncated.isNil and truncated.kind == JBool and truncated.getBool():
    return err(context & ": tree listing truncated (fail-closed — an incomplete listing is never consumed as a complete fact)")
  ok(treeResponse.get)

proc listLedgerCertIds*(transport: LedgerTransport; repo: string): Result[seq[string], string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## All certificate ids on the side ref, sorted. Absent ledger ref = empty
  ## ledger (ok(@[])) — there is nothing to list yet.
  ## NOTE: certificate entries are strict "<64-hex>.json"; the general
  ## listRefEntryNames reuses the same tip-tree read without that restriction
  ## (admission entries are "<runId>-<runAttempt>.json" / "<H>.json").
  if repo.len == 0:
    return err("ledger_side_ref.listLedgerCertIds: empty repo")
  let tip = transport.tip(repo)
  if tip.isErr:
    return err("ledger_side_ref.listLedgerCertIds: " & tip.error)
  if tip.get.len == 0:
    return ok(newSeq[string]())
  let tree = fetchTipTree(transport, repo, tip.get, "ledger_side_ref.listLedgerCertIds")
  if tree.isErr:
    return err(tree.error)
  listEntriesFromTree(tree.get)

proc listRefEntryNames*(transport: LedgerTransport; repo, refName: string): Result[seq[string], string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## All blob entry paths under the given side ref, sorted. Absent ref =
  ## empty (ok(@[])). General admission reading surface (admissions ref);
  ## non-JSON entries fail closed.
  if repo.len == 0:
    return err("ledger_side_ref.listRefEntryNames: empty repo")
  let tip = transport.tip(repo)
  if tip.isErr:
    return err("ledger_side_ref.listRefEntryNames: " & tip.error)
  if tip.get.len == 0:
    return ok(newSeq[string]())
  let tree = fetchTipTree(transport, repo, tip.get, "ledger_side_ref.listRefEntryNames")
  if tree.isErr:
    return err(tree.error)
  var names: seq[string] = @[]
  for entry in tree.get{"tree"}.getElems():
    if entry.kind != JObject:
      return err("ledger_side_ref.listRefEntryNames: malformed tree entry (fail-closed)")
    if entry.getOrDefault("type").getStr("") != "blob":
      continue
    let path = entry.getOrDefault("path").getStr("")
    if not path.endsWith(".json"):
      return err("ledger_side_ref.listRefEntryNames: non-JSON entry in side ref (fail-closed): " & path)
    names.add(path)
  names.sort()
  ok(names)

type LedgerScanIndex* = object
  ## One opened scan over the certificate side ref: the tip it pinned plus
  ## the (certId → blobSha) map from the tip's recursive tree. The
  ## append-only FF ledger never rewrites a listed entry (same bytes ⇒ same
  ## blob sha), so the pinned map stays exact for every certId it lists even
  ## if the tip moves afterwards — new appends only ever ADD entries.
  tip*: string
  entries*: seq[tuple[certId, blobSha: string]]

proc openLedgerScanIndex*(transport: LedgerTransport; repo: string): Result[LedgerScanIndex, string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Open ONE scan over the certificate side ref: tip read + tip commit +
  ## recursive tree = 3 requests yield the full (certId → blobSha) map, so a
  ## scan of N certificates afterwards costs N single-blob requests (3+N
  ## total instead of 3+4N — the per-cert tip/commit/tree re-read that
  ## downloadLedgerCertificate performs is exactly the 3N waste). Absent ref
  ## = empty index (ok) — there is nothing to scan yet.
  if repo.len == 0:
    return err("ledger_side_ref.openLedgerScanIndex: empty repo")
  let tip = transport.tip(repo)
  if tip.isErr:
    return err("ledger_side_ref.openLedgerScanIndex: " & tip.error)
  if tip.get.len == 0:
    return ok(LedgerScanIndex(tip: "", entries: @[]))
  let tree = fetchTipTree(transport, repo, tip.get, "ledger_side_ref.openLedgerScanIndex")
  if tree.isErr:
    return err(tree.error)
  let index = ledgerScanIndexFromTree(tree.get)
  if index.isErr:
    return err("ledger_side_ref.openLedgerScanIndex: " & index.error)
  ok(LedgerScanIndex(tip: tip.get, entries: index.get))

proc fetchLedgerCertBlob(transport: LedgerTransport; repo, certId, blobSha, context: string): Result[JsonNode, string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## ONE blob request: blob sha → base64 content → decoded canonical JSON,
  ## with the ledgerCertId equality check (the stored object must BE the
  ## requested certificate). Fail-closed on unreadable blob, malformed
  ## base64/JSON, or an id mismatch — a read either yields the exact object
  ## or an error, never a partial/guessed certificate.
  let blobUrl = GitHubApiBase & "/repos/" & repo & "/git/blobs/" & blobSha
  let blobResponse = transport.fetch(blobUrl)
  if blobResponse.isErr:
    return err(context & ": " & blobResponse.error)
  let blob = blobResponse.get
  let content = blob{"content"}
  if content.isNil or content.kind != JString or content.getStr().len == 0:
    return err(context & ": blob response missing content (fail-closed)")
  let decoded = decodeBlobContent(content.getStr())
  if decoded.isErr:
    return err(context & ": " & decoded.error)
  var node: JsonNode
  try:
    node = parseJson(decoded.get)
  except CatchableError as e:
    return err(context & ": malformed certificate JSON: " & e.msg)
  let id = ledgerCertId(node)
  if id.isErr:
    return err(context & ": " & id.error)
  if id.get != certId:
    return err(context & ": ledger object id " & id.get &
      " != requested " & certId & " (fail-closed)")
  ok(node)

proc downloadLedgerCertificateAtBlob*(transport: LedgerTransport; repo, certId, blobSha: string): Result[JsonNode, string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Read ONE certificate by the blob sha pinned in a LedgerScanIndex (from
  ## openLedgerScanIndex): a SINGLE blob request — no tip/commit/tree
  ## re-read. Same fail-closed decode + validation as
  ## downloadLedgerCertificate (shared fetchLedgerCertBlob tail).
  if repo.len == 0 or certId.len == 0 or blobSha.len == 0:
    return err("ledger_side_ref.downloadLedgerCertificateAtBlob: empty repo, certId or blobSha")
  fetchLedgerCertBlob(transport, repo, certId, blobSha,
    "ledger_side_ref.downloadLedgerCertificateAtBlob")

proc downloadLedgerCertificate*(transport: LedgerTransport; repo, certId: string): Result[JsonNode, string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Read ONE certificate out of the side-ref ledger: tip → recursive tree →
  ## blob sha of <certId>.json → blob content (base64) → decoded canonical
  ## JSON. Fail-closed on absent ref, missing entry, unreadable blob,
  ## malformed base64/JSON — a ledger read either yields the exact object or
  ## an error, never a partial/guessed certificate.
  if repo.len == 0 or certId.len == 0:
    return err("ledger_side_ref.downloadLedgerCertificate: empty repo or certId")
  let tip = transport.tip(repo)
  if tip.isErr:
    return err("ledger_side_ref.downloadLedgerCertificate: " & tip.error)
  if tip.get.len == 0:
    return err("ledger_side_ref.downloadLedgerCertificate: ledger ref absent — no certificates (fail-closed)")
  let tree = fetchTipTree(transport, repo, tip.get, "ledger_side_ref.downloadLedgerCertificate")
  if tree.isErr:
    return err(tree.error)
  let blobSha = blobEntrySha(tree.get, certId)
  if blobSha.isErr:
    return err("ledger_side_ref.downloadLedgerCertificate: " & blobSha.error)
  fetchLedgerCertBlob(transport, repo, certId, blobSha.get,
    "ledger_side_ref.downloadLedgerCertificate")

# ---------------------------------------------------------------------------
# Write side — the ONLY mutation: FF-only append
# ---------------------------------------------------------------------------

proc createLedgerRoot*(transport: LedgerTransport; repo: string;
    refName: string = LedgerRefName): Result[string, string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Root the side ref on an empty-tree commit (called only when the tip read
  ## reported the ref absent). Ref-creation failure (422 = raced) fails closed.
  if repo.len == 0:
    return err("ledger_side_ref.createLedgerRoot: empty repo")
  let commitUrl = GitHubApiBase & "/repos/" & repo & "/git/commits"
  let commitResp = transport.post(commitUrl, $(%*{
    "message": "axiom: certificate ledger root",
    "tree": EmptyTreeSha,
    "parents": []}))
  if commitResp.isErr:
    return err("ledger_side_ref.createLedgerRoot: root commit create failed: " & commitResp.error)
  let rootSha = shaFromNode(commitResp.get)
  if rootSha.isErr:
    return err("ledger_side_ref.createLedgerRoot: " & rootSha.error)
  let refUrl = GitHubApiBase & "/repos/" & repo & "/git/refs"
  let refResp = transport.post(refUrl, $(%*{
    "ref": refName,
    "sha": rootSha.get}))
  if refResp.isErr:
    return err("ledger_side_ref.createLedgerRoot: ref create failed: " & refResp.error)
  ok(rootSha.get)

proc createLedgerObjects*(transport: LedgerTransport; repo, blobContent, baseTip, certId: string;
                          commitProvenance: string = ""): Result[string, string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Git Data API object pipeline for ONE append: blob → tree with
  ## base_tree = current tip → commit with parent = tip. Returns the commit
  ## sha. Fail-closed on every transport/response failure (a missing sha in
  ## any response is a malformed-response error, never a retry).
  ## commitProvenance (DEBT#464 S4) — optional provenance appended to the
  ## commit message (certificate-side provenance only; the git objects remain
  ## the store). Empty = legacy behaviour.
  let blobUrl = GitHubApiBase & "/repos/" & repo & "/git/blobs"
  let blobResponse = transport.post(blobUrl, $(%*{"content": blobContent}))
  if blobResponse.isErr:
    return err("blob create failed: " & blobResponse.error)
  let blobSha = shaFromNode(blobResponse.get)
  if blobSha.isErr:
    return err("blob response malformed: " & blobSha.error)
  let treeUrl = GitHubApiBase & "/repos/" & repo & "/git/trees"
  let treeResponse = transport.post(treeUrl, $(%*{
    "base_tree": baseTip,
    "tree": [{"path": certId & ".json", "mode": "100644", "type": "blob", "sha": blobSha.get}]}))
  if treeResponse.isErr:
    return err("tree create failed: " & treeResponse.error)
  let treeSha = shaFromNode(treeResponse.get)
  if treeSha.isErr:
    return err("tree response malformed: " & treeSha.error)
  let commitMessage = if commitProvenance.len > 0:
      LedgerCommitMessagePrefix & certId & " (" & commitProvenance & ")"
    else:
      LedgerCommitMessagePrefix & certId
  let commitUrl = GitHubApiBase & "/repos/" & repo & "/git/commits"
  let commitResponse = transport.post(commitUrl, $(%*{
    "message": commitMessage,
    "tree": treeSha.get,
    "parents": [baseTip]}))
  if commitResponse.isErr:
    return err("commit create failed: " & commitResponse.error)
  let commitSha = shaFromNode(commitResponse.get)
  if commitSha.isErr:
    return err("commit response malformed: " & commitSha.error)
  ok(commitSha.get)

const
  LedgerAppendMaxAttempts = 4
    ## Bounded retry-on-conflict budget for ONE appendCertificate call
    ## (PR-concurrent certificate minting): at most this many
    ## tip-read → uniqueness-check → object-build → FF-PATCH attempts.
    ## ONLY concurrent-move conditions are retried (HTTP 422 from the ref
    ## PATCH, or a raced root-ref create); every other failure fails closed
    ## immediately; exhaustion returns the last conflict error.

proc isRefConflictError(err: string): bool {.raises: [].} =
  ## Conflict predicate for the retry loop: HTTP 422 from a REST git ref
  ## transport = the ref moved concurrently (non-fast-forward PATCH rejected
  ## / ref-creation raced). The live transports render non-2xx as
  ## "GitHub API PATCH <url> -> 422: ..." — the "-> 422" marker is the
  ## contract. Every other failure (validation, auth, 5xx, malformed
  ## response, missing sha) is NOT a conflict and fails closed at once.
  RefConflictMarker in err

proc ledgerHasCertAtTip(transport: LedgerTransport; repo, tip, certId: string): Result[bool, string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Duplicate-subject check for an append attempt: does the ledger tip we are
  ## about to parent on already contain `<certId>.json`? Consumes the same data
  ## the workflow D6 predicate (ledgerHasSubjectCert → listLedgerCertIds) reads —
  ## the recursive tree of the tip. Any read failure fails closed: an
  ## unverifiable ledger is never appended to.
  let tree = fetchTipTree(transport, repo, tip, "duplicate re-check failed")
  if tree.isErr:
    return err(tree.error)
  let ids = listEntriesFromTree(tree.get)
  if ids.isErr:
    return err("duplicate re-check failed: " & ids.error)
  ok(ids.get.contains(certId))

proc appendCertificate*(transport: LedgerTransport; repo, certPath: string;
    refName: string = LedgerRefName; commitProvenance: string = ""): Result[string, string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Append ONE subject certificate to the side-ref ledger and return the NEW
  ## tip sha. Fail-closed at every step: unreadable/malformed/foreign cert,
  ## blob create failure, tree/commit failure, or a non-FF ref update — the
  ## caller journals the outcome; no partial ledger state is ever "ok".
  ##
  ## Subject uniqueness is enforced by the writer on EVERY attempt: after the
  ## tip read (and root creation when the ref is absent), the tip tree must
  ## not already contain `<certId>.json`; a duplicate is refused before any
  ## object is built, so a second ledger entry for an existing subject is
  ## impossible even when the caller-side pre-check raced or is absent. An
  ## unreadable tip tree fails closed.
  ##
  ## Bounded retry-on-conflict (PR-concurrent minting): the FF CAS PATCH can
  ## be rejected (HTTP 422) because a CONCURRENT mint moved the tip between
  ## our read and our update. The append then retries, up to
  ## LedgerAppendMaxAttempts attempts total: re-read the tip → re-check
  ## subject uniqueness against the NEW tip (a same-subject entry that landed
  ## with the moved tip is a duplicate — fail-closed, never re-appended) →
  ## rebuild the objects on the moved tip (the blob bytes are deterministic
  ## RFC-8785 canonical, so regeneration is idempotent) → PATCH with
  ## force=false again. Exhaustion returns the last conflict error. ONLY
  ## concurrent-move conditions retry — malformed cert, validation, auth and
  ## non-conflict transport errors fail immediately. The force=false
  ## fast-forward invariant is unchanged on every attempt: no lost update, no
  ## overwrite, no duplicate entry.
  ## commitProvenance (DEBT#464 S4) — optional provenance text (e.g.
  ## "M=<sha> run_id=<n> run_attempt=<n> artifact=<name> witness_sha256=<d>")
  ## appended to the commit message; the default (empty) preserves legacy
  ## behaviour exactly.
  if repo.len == 0 or certPath.len == 0:
    return err("ledger_side_ref.appendCertificate: empty repo or certPath")
  let text =
    try: readFile(certPath)
    except CatchableError as e:
      return err("ledger_side_ref.appendCertificate: certificate unreadable: " & e.msg)
  if text.len == 0:
    return err("ledger_side_ref.appendCertificate: certificate file is empty (fail-closed)")
  var node: JsonNode
  try:
    node = parseJson(text)
  except CatchableError as e:
    return err("ledger_side_ref.appendCertificate: malformed certificate JSON: " & e.msg)
  let attestation = verifyCertificateAttestation(node)
  if attestation.isErr:
    return err("ledger_side_ref.appendCertificate: attestation verification failed (fail-closed): " &
      attestation.error)
  let certId = ledgerCertId(node)
  if certId.isErr:
    return err("ledger_side_ref.appendCertificate: " & certId.error)
  # Deterministic blob payload: RFC 8785 canonical certificate bytes.
  let blobContent = canonicalJsonString(node)
  var lastConflict = ""
  for attempt in 1 .. LedgerAppendMaxAttempts:
    # 1. current tip (or root the ref when it does not exist yet) — re-read
    #    on EVERY attempt so a retry parents on the moved tip.
    let tipRes = transport.tip(repo)
    if tipRes.isErr:
      return err("ledger_side_ref.appendCertificate: tip read failed: " & tipRes.error)
    var tip = tipRes.get
    if tip.len == 0:
      let rootRes = createLedgerRoot(transport, repo, refName)
      if rootRes.isErr:
        # raced root creation (two mints rooted simultaneously → the loser's
        # ref-create is rejected 422) = a conflict: next attempt re-reads the
        # tip, which now exists, and proceeds with a normal append.
        if "ref create failed" in rootRes.error and isRefConflictError(rootRes.error):
          lastConflict = rootRes.error
          continue
        return err("ledger_side_ref.appendCertificate: ledger root creation failed: " & rootRes.error)
      tip = rootRes.get
    # uniqueness is enforced on EVERY attempt, including the first: the tip we
    # are about to parent on must not already hold this subject. A first
    # append carrying a subject that is already at the ledger tip is never
    # legitimate — the caller-side workflow D6 predicate runs in another
    # process and cannot close the window — and the append-only ledger cannot
    # remove a duplicate afterwards, so it is REFUSED before any object is
    # built. On a retry the same check covers the moved tip (a same-subject
    # entry that arrived with the concurrent move). A read failure fails
    # closed — an unverifiable ledger is never appended to.
    let dupRes = ledgerHasCertAtTip(transport, repo, tip, certId.get)
    if dupRes.isErr:
      return err("ledger_side_ref.appendCertificate: " & dupRes.error)
    if dupRes.get:
      return err("ledger_side_ref.appendCertificate: duplicate subject " & certId.get &
        " already present at ledger tip " & tip & " (fail-closed — not re-appended)")
    # 2-4. object pipeline: blob → tree(base=tip) → commit(parent=tip)
    let objects = createLedgerObjects(transport, repo, blobContent, tip, certId.get, commitProvenance)
    if objects.isErr:
      return err("ledger_side_ref.appendCertificate: " & objects.error)
    # 5. FF CAS ref update (force=false → concurrent move = rejected 422)
    let refUrl = GitHubApiBase & "/repos/" & repo & "/git/refs/" & singleRefApiPath(refName)
    let refResp = transport.patch(refUrl, $(%*{"sha": objects.get, "force": false}))
    if refResp.isErr:
      if isRefConflictError(refResp.error):
        lastConflict = refResp.error
        continue
      return err("ledger_side_ref.appendCertificate: ref update failed (non-FF / ref moved?): " &
        refResp.error)
    let updated = shaFromObject(refResp.get)
    if updated.isErr:
      return err("ledger_side_ref.appendCertificate: " & updated.error)
    return ok(updated.get)
  err("ledger_side_ref.appendCertificate: concurrent ledger append conflict after " &
    $LedgerAppendMaxAttempts & " attempts (last conflict error: " & lastConflict & ")")

{.pop.}

# ---------------------------------------------------------------------------
# Live transport builder (outside the pushed raises:[] scope — the closures
# perform real transport and declare the house exception set).
# ---------------------------------------------------------------------------
#
# Connection reuse: the closures of ONE liveLedgerTransport instance share a
# single HttpClient (SharedHttpClient). httpclient.request keeps the
# connection alive, so consecutive requests to the same host reuse the
# TCP+TLS connection instead of re-establishing it per request. The REQUEST
# STREAM is unchanged: same URLs, same headers (re-set per request), same
# serial order, same count. After any transport failure the pooled socket is
# dropped (dropConnection) so the next request re-dials from a clean state —
# the failure semantics of the old per-request-new-client transport.
# HttpClient is NOT thread-safe: closures are consumed serially (one scan
# pass = one connection; no concurrency is introduced).

type
  SharedHttpClient* = ref object
    ## One lazily-created HttpClient shared by every closure of a single
    ## live transport instance. `client` is nil until the first request so
    ## builder construction stays I/O-free (the documented liveXxx
    ## convention). Not thread-safe — serial consumption only.
    client: HttpClient

proc acquireClient(shared: SharedHttpClient): HttpClient
    {.raises: [CatchableError, OSError, Exception].} =
  ## First request creates the underlying client; every later call returns
  ## the same instance so requests reuse the keep-alive connection.
  if shared.client.isNil:
    shared.client = newHttpClient()
  shared.client

proc dropConnection(shared: SharedHttpClient)
    {.raises: [CatchableError, OSError, Exception].} =
  ## Close the pooled connection after a transport failure — the socket may
  ## hold a partially-read response, so the next request must re-dial from a
  ## clean state (no-op when the client was never created).
  if not shared.client.isNil:
    shared.client.close()

proc liveLedgerPatcher*(token: string; pooled: SharedHttpClient = nil): JsonPatcher =
  ## PATCH transport for the ref-update CAS (force=false), mirroring
  ## livePoster conventions: non-2xx → err with endpoint; an empty success
  ## body is malformed for a ref PATCH (fail-closed).
  let shared = if pooled.isNil: SharedHttpClient() else: pooled
  return proc(url: string; body: string): Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception].} =
    let client = acquireClient(shared)
    client.headers = newHttpHeaders([
      ("Authorization", "Bearer " & token),
      ("Accept", "application/vnd.github.v3+json"),
      ("Content-Type", "application/json")])
    try:
      let resp = client.request(url, httpMethod = HttpPatch, body = body)
      if resp.code.int div 100 != 2:
        return err("GitHub API PATCH " & url & " -> " & $resp.code & ": " &
                   resp.body[0 .. min(199, resp.body.len - 1)])
      if resp.body.len == 0:
        return err("GitHub API PATCH " & url & " -> empty body (fail-closed)")
      try:
        ok(parseJson(resp.body))
      except CatchableError as e:
        return err("GitHub API response parse error for " & url & ": " & e.msg)
    except CatchableError as e:
      dropConnection(shared)
      return err("GitHub API PATCH error for " & url & ": " & e.msg)

proc liveLedgerTipReader*(token: string; refName: string = LedgerRefName;
    pooled: SharedHttpClient = nil): LedgerTipFetcher =
  ## Tip reader for the side ref: 404 = ref absent (first append must root
  ## it, ok("")); any other non-2xx or malformed response → err (fail-closed).
  let shared = if pooled.isNil: SharedHttpClient() else: pooled
  return proc(repo: string): Result[string, string] {.raises: [CatchableError, OSError, Exception].} =
    if repo.len == 0:
      return err("empty repo")
    let client = acquireClient(shared)
    client.headers = newHttpHeaders([
      ("Authorization", "Bearer " & token),
      ("Accept", "application/vnd.github.v3+json")])
    let url = GitHubApiBase & "/repos/" & repo & "/git/ref/" & singleRefApiPath(refName)
    let requestT0 = epochTime()
    try:
      let resp = client.request(url, httpMethod = HttpGet)
      logInfo("ledger_side_ref", "phase=ledger-request url=" & url &
        " elapsed_ms=" & $int((epochTime() - requestT0) * 1000.0) & " status=" & $resp.code)
      if resp.code == Http404:
        return ok("")
      if resp.code.int div 100 != 2:
        return err("GitHub API GET " & url & " -> " & $resp.code & ": " &
                   resp.body[0 .. min(199, resp.body.len - 1)])
      var node: JsonNode
      try:
        node = parseJson(resp.body)
      except CatchableError as e:
        return err("GitHub API response parse error for " & url & ": " & e.msg)
      let sha = shaFromObject(node)
      if sha.isErr:
        return err(sha.error)
      ok(sha.get)
    except CatchableError as e:
      dropConnection(shared)
      return err("GitHub API GET error for " & url & ": " & e.msg)

# ---------------------------------------------------------------------------
# Live GET/POST transport builders (outside the pushed raises:[] scope — the
# returned closures perform real transport and declare the house exception
# set). Previously lived in candidate_materializer/candidate_adapter (the
# removed speculative-queue provider layer); the ledger is their only
# remaining consumer.
# ---------------------------------------------------------------------------

proc liveFetcher*(token: string; pooled: SharedHttpClient = nil): JsonFetcher =
  ## Build a GET closure backed by the GitHub REST API (URL included in
  ## errors). Construction is I/O-free; all transport happens in the closure.
  ## Per-request wall-clock attribution goes to stderr logs ONLY (logging
  ## facade SSOT) — never into any attested artifact or wire payload.
  let shared = if pooled.isNil: SharedHttpClient() else: pooled
  return proc(url: string): Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception].} =
    let client = acquireClient(shared)
    client.headers = newHttpHeaders([
      ("Authorization", "Bearer " & token),
      ("Accept", "application/vnd.github.v3+json")])
    var body = ""
    let requestT0 = epochTime()
    try:
      # request() reads the response body to completion in every outcome
      # (2xx and non-2xx alike), leaving the pooled connection usable;
      # getContent would raise on non-2xx BEFORE draining the body and
      # corrupt the next keep-alive request. Error text is unchanged from
      # the old getContent path (HttpRequestError carried resp.status).
      let resp = client.request(url, HttpGet)
      if resp.code.int div 100 != 2:
        logInfo("ledger_side_ref", "phase=ledger-request url=" & url &
          " elapsed_ms=" & $int((epochTime() - requestT0) * 1000.0) & " outcome=err")
        return err("GitHub API error for " & url & ": " & $resp.status)
      body = resp.body
    except CatchableError as e:
      dropConnection(shared)
      logInfo("ledger_side_ref", "phase=ledger-request url=" & url &
        " elapsed_ms=" & $int((epochTime() - requestT0) * 1000.0) & " outcome=err")
      return err("GitHub API error for " & url & ": " & e.msg)
    logInfo("ledger_side_ref", "phase=ledger-request url=" & url &
      " elapsed_ms=" & $int((epochTime() - requestT0) * 1000.0) & " outcome=ok")
    try:
      ok(parseJson(body))
    except CatchableError as e:
      return err("GitHub API response parse error for " & url & ": " & e.msg)

proc livePoster*(token: string; pooled: SharedHttpClient = nil): JsonPoster =
  ## Build a POST closure backed by the GitHub REST API. Non-2xx → err with
  ## the endpoint; an empty success body (204) becomes ok(JNull).
  ## Construction is I/O-free; all transport happens in the closure.
  let shared = if pooled.isNil: SharedHttpClient() else: pooled
  return proc(url: string; body: string): Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception].} =
    let client = acquireClient(shared)
    client.headers = newHttpHeaders([
      ("Authorization", "Bearer " & token),
      ("Accept", "application/vnd.github.v3+json"),
      ("Content-Type", "application/json")])
    try:
      let resp = client.request(url, httpMethod = HttpPost, body = body)
      if resp.code.int div 100 != 2:
        return err("GitHub API POST " & url & " -> " & $resp.code & ": " &
                   resp.body[0 .. min(199, resp.body.len - 1)])
      if resp.body.len == 0:
        return ok(newJNull())
      try:
        ok(parseJson(resp.body))
      except CatchableError as e:
        return err("GitHub API response parse error for " & url & ": " & e.msg)
    except CatchableError as e:
      dropConnection(shared)
      return err("GitHub API POST error for " & url & ": " & e.msg)

proc liveLedgerTransport*(token: string; refName: string = LedgerRefName): LedgerTransport =
  ## Live GitHub REST transport for the side-ref ledger, mirroring
  ## livePoster/liveFetcher conventions. Construction is I/O-free.
  ## `refName` selects the side ref the tip reader resolves (certificate
  ## ledger by default; admission CLIs pass their own ref name —
  ## a single live transport must never read the wrong ref's tip).
  ## All four closures share ONE HttpClient (SharedHttpClient): every request
  ## of a scan/append pass reuses the keep-alive connection instead of
  ## re-establishing TLS per request. URLs, headers, serial order and the
  ## request count are unchanged; after a transport failure the pooled
  ## connection is dropped so the next request re-dials clean (old
  ## per-request-new-client failure semantics preserved).
  let shared = SharedHttpClient()
  LedgerTransport(fetch: liveFetcher(token, shared), post: livePoster(token, shared),
    patch: liveLedgerPatcher(token, shared), tip: liveLedgerTipReader(token, refName, shared))

# ---------------------------------------------------------------------------
# Offline local-git transport builder (outside the pushed raises:[] scope —
# the closures spawn real git subprocesses and declare the house exception
# set). Same 9 URL shapes + JSON responses as liveLedgerTransport, resolved
# against a dedicated local bare git repo instead of api.github.com. This is
# the offline/durable path for the Rust provenance ledger (issue #667: no
# GITHUB_TOKEN / no network required).
# ---------------------------------------------------------------------------

const
  LocalGitAuthorName = "axiom-ledger"
  LocalGitAuthorEmail = "ledger@axiom.local"
  LocalGitAuthorDate = "@0 +0000"
    ## Pinned identity/epoch ⇒ deterministic commit OIDs (same objects ⇒ same
    ## sha every run). Mirrored onto both author and committer.
  LocalGitZeroOid = "0000000000000000000000000000000000000000"
    ## The all-zero old-oid — `git update-ref <ref> <new> <zero>` is the
    ## create-only CAS (fails when the ref already exists).

proc defaultGitRunner*(root: string): GitRunner =
  ## Default GitRunner: one argv-spawned `git` subprocess in `root` (never a
  ## shell), stdin written verbatim, stdout+stderr captured together, exit
  ## code fail-closed. The inherited environment is preserved and `env`
  ## overrides are layered on top (pinned author/committer, GIT_INDEX_FILE).
  ## Construction is I/O-free; all transport happens in the returned closure.
  return proc(args: seq[string]; stdin: string; env: seq[(string, string)]): Result[string, string]
      {.raises: [CatchableError, OSError, Exception].} =
    var table = newStringTable(modeCaseSensitive)
    for key, val in envPairs():
      table[key] = val
    for (key, val) in env:
      table[key] = val
    var p: Process
    try:
      p = startProcess("git", workingDir = root, args = args, env = table,
        options = {poUsePath, poStdErrToStdOut})
    except CatchableError as e:
      return err("local-git ledger: spawn failed for 'git " & args.join(" ") &
        "' (fail-closed): " & e.msg)
    try:
      p.inputStream.write(stdin)
      p.inputStream.flush()
      p.inputStream.close()
      let outp = p.outputStream.readAll()
      let code = p.waitForExit()
      p.close()
      if code != 0:
        return err("local-git ledger: git " & args.join(" ") &
          " failed (fail-closed, exit " & $code & "): " & outp)
      ok(outp)
    except CatchableError as e:
      try: p.close()
      except CatchableError: discard # axiom:best-effort(resource hygiene only; the runner already errs)
      return err("local-git ledger: capture failed for 'git " & args.join(" ") &
        "' (fail-closed): " & e.msg)

proc readLocalGitRef(run: GitRunner; refName: string): Result[string, string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Tip of `refName`, or ok("") when the ref does not exist. `for-each-ref`
  ## exits 0 with empty output for an absent ref (unlike `rev-parse --verify`,
  ## whose non-zero exit must not be conflated with a real git failure), so
  ## absence stays a first-class result and every other failure fails closed.
  let r = run(@["for-each-ref", "--format=%(objectname)", refName], "", @[])
  if r.isErr:
    return err("local-git ledger: ref read for " & refName & " failed: " & r.error)
  let tip = r.get.strip()
  if tip.len == 0:
    return ok("")
  if not isLocalGitOid(tip):
    return err("local-git ledger: ref " & refName &
      " resolved to a non-40-hex oid (fail-closed)")
  ok(tip)

proc localGitEnsureRepo(root: string; run: GitRunner):
    tuple[ok: bool; error: string] {.raises: [CatchableError, OSError, Exception].} =
  if dirExists(root / "objects") and fileExists(root / "HEAD"):
    return (true, "")
  if not dirExists(root):
    try:
      createDir(root)
    except OSError as e:
      return (false, "local-git ledger: cannot create root " & root & ": " & e.msg)
  let r = run(@["init", "--bare", "--object-format=sha1"], "", @[])
  if r.isErr:
    return (false, "local-git ledger: git init failed for " & root & ": " & r.error)
  (true, "")

proc localGitLedgerFetch(run: GitRunner; baseEnv: seq[(string, string)];
    root: string; url: string):
    tuple[ok: bool; error: string; value: JsonNode] {.raises: [CatchableError, OSError, Exception].} =
  let ensured = localGitEnsureRepo(root, run)
  if not ensured.ok:
    return (false, ensured.error, nil)
  let suffixRes = gitUrlSuffix(url)
  if suffixRes.isErr:
    return (false, "local-git ledger fetch: " & suffixRes.error, nil)
  let rest = suffixRes.get
  if rest.startsWith("commits/"):
    let sha = rest["commits/".len .. ^1]
    if not isLocalGitOid(sha):
      return (false, "local-git ledger fetch: malformed commit sha in " & url & " (fail-closed)", nil)
    let r = run(@["cat-file", "-p", sha], "", baseEnv)
    if r.isErr:
      return (false, "local-git ledger fetch: commit read failed: " & r.error, nil)
    let treeOid = parseGitCommitTreeOid(r.get)
    if treeOid.isErr:
      return (false, "local-git ledger fetch: " & treeOid.error, nil)
    return (true, "", %*{"sha": sha, "tree": {"sha": treeOid.get}})
  if rest.startsWith("trees/"):
    var sha = rest["trees/".len .. ^1]
    let q = sha.find('?')
    if q >= 0:
      sha = sha[0 ..< q]
    if not isLocalGitOid(sha):
      return (false, "local-git ledger fetch: malformed tree sha in " & url & " (fail-closed)", nil)
    if sha == EmptyTreeSha:
      return (true, "", %*{"tree": newJArray(), "truncated": false})
    let r = run(@["ls-tree", "-r", "--full-tree", "-z", sha], "", baseEnv)
    if r.isErr:
      return (false, "local-git ledger fetch: tree read failed: " & r.error, nil)
    let entries = parseGitTreeListing(r.get)
    if entries.isErr:
      return (false, "local-git ledger fetch: " & entries.error, nil)
    var arr = newJArray()
    for e in entries.get:
      arr.add(%*{"path": e.path, "type": e.kind, "sha": e.sha})
    return (true, "", %*{"tree": arr, "truncated": false})
  if rest.startsWith("blobs/"):
    let sha = rest["blobs/".len .. ^1]
    if not isLocalGitOid(sha):
      return (false, "local-git ledger fetch: malformed blob sha in " & url & " (fail-closed)", nil)
    let r = run(@["cat-file", "blob", sha], "", baseEnv)
    if r.isErr:
      return (false, "local-git ledger fetch: blob read failed: " & r.error, nil)
    return (true, "", %*{"content": base64.encode(r.get), "encoding": "base64"})
  return (false, "local-git ledger fetch: unrecognized URL shape " & url & " (fail-closed)", nil)

proc localGitLedgerPost(run: GitRunner; baseEnv: seq[(string, string)];
    root: string; url: string; body: string; indexSeq: var int):
    tuple[ok: bool; error: string; value: JsonNode] {.raises: [CatchableError, OSError, Exception].} =
  let ensured = localGitEnsureRepo(root, run)
  if not ensured.ok:
    return (false, ensured.error, nil)
  let suffixRes = gitUrlSuffix(url)
  if suffixRes.isErr:
    return (false, "local-git ledger post: " & suffixRes.error, nil)
  let rest = suffixRes.get
  var node: JsonNode
  try:
    node = parseJson(body)
  except CatchableError as e:
    return (false, "local-git ledger post: malformed request body: " & e.msg, nil)
  if rest == "blobs":
    let contentNode = node{"content"}
    if contentNode.isNil or contentNode.kind != JString:
      return (false, "local-git ledger post: blob body missing string content (fail-closed)", nil)
    let r = run(@["hash-object", "-w", "--stdin"], contentNode.getStr(), baseEnv)
    if r.isErr:
      return (false, "local-git ledger post: blob create failed: " & r.error, nil)
    let oid = r.get.strip()
    if not isLocalGitOid(oid):
      return (false, "local-git ledger post: blob oid is not 40 lowercase hex (fail-closed)", nil)
    return (true, "", %*{"sha": oid})
  if rest == "trees":
    let baseNode = node{"base_tree"}
    let baseTree = if baseNode.isNil or baseNode.kind != JString: "" else: baseNode.getStr()
    let treeNode = node{"tree"}
    if treeNode.isNil or treeNode.kind != JArray:
      return (false, "local-git ledger post: tree body missing tree array (fail-closed)", nil)
    inc indexSeq
    let idxPath = getTempDir() / ("axiom-ledger-index-" & $getCurrentProcessId() & "-" & $indexSeq)
    let idxEnv = baseEnv & @[("GIT_INDEX_FILE", idxPath)]
    let base = if baseTree.len == 0: EmptyTreeSha else: baseTree
    let rt = run(@["read-tree", base], "", idxEnv)
    if rt.isErr:
      try: removeFile(idxPath)
      except CatchableError: discard # axiom:best-effort(temp index cleanup only)
      return (false, "local-git ledger post: read-tree " & base & " failed: " & rt.error, nil)
    for entry in treeNode.getElems():
      if entry.kind != JObject:
        try: removeFile(idxPath)
        except CatchableError: discard # axiom:best-effort(temp index cleanup only)
        return (false, "local-git ledger post: malformed tree entry (fail-closed)", nil)
      let mode = entry.getOrDefault("mode").getStr("")
      let path = entry.getOrDefault("path").getStr("")
      let sha = entry.getOrDefault("sha").getStr("")
      if mode notin ["100644", "100755", "120000", "160000"]:
        try: removeFile(idxPath)
        except CatchableError: discard # axiom:best-effort(temp index cleanup only)
        return (false, "local-git ledger post: unsupported tree entry mode '" & mode & "' (fail-closed)", nil)
      if path.len == 0 or path.startsWith('/') or path.contains('\0'):
        try: removeFile(idxPath)
        except CatchableError: discard # axiom:best-effort(temp index cleanup only)
        return (false, "local-git ledger post: malformed tree entry path (fail-closed)", nil)
      if not isLocalGitOid(sha):
        try: removeFile(idxPath)
        except CatchableError: discard # axiom:best-effort(temp index cleanup only)
        return (false, "local-git ledger post: tree entry sha is not 40 lowercase hex (fail-closed)", nil)
      let ui = run(@["update-index", "--add", "--cacheinfo", mode, sha, path], "", idxEnv)
      if ui.isErr:
        try: removeFile(idxPath)
        except CatchableError: discard # axiom:best-effort(temp index cleanup only)
        return (false, "local-git ledger post: index update failed: " & ui.error, nil)
    let wt = run(@["write-tree"], "", idxEnv)
    try: removeFile(idxPath)
    except CatchableError: discard # axiom:best-effort(temp index cleanup only)
    if wt.isErr:
      return (false, "local-git ledger post: write-tree failed: " & wt.error, nil)
    let treeOid = wt.get.strip()
    if not isLocalGitOid(treeOid):
      return (false, "local-git ledger post: written tree oid is not 40 lowercase hex (fail-closed)", nil)
    return (true, "", %*{"sha": treeOid})
  if rest == "commits":
    let treeNode = node{"tree"}
    let msgNode = node{"message"}
    if treeNode.isNil or treeNode.kind != JString:
      return (false, "local-git ledger post: commit body missing string tree (fail-closed)", nil)
    if msgNode.isNil or msgNode.kind != JString:
      return (false, "local-git ledger post: commit body missing string message (fail-closed)", nil)
    let tree = treeNode.getStr()
    if not isLocalGitOid(tree):
      return (false, "local-git ledger post: commit tree is not 40 lowercase hex (fail-closed)", nil)
    if tree == EmptyTreeSha:
      let et = run(@["hash-object", "-t", "tree", "-w", "--stdin"], "", baseEnv)
      if et.isErr:
        return (false, "local-git ledger post: empty tree materialization failed: " & et.error, nil)
    var args = @["-c", "commit.gpgsign=false", "commit-tree", tree]
    let parentsNode = node{"parents"}
    if not parentsNode.isNil:
      if parentsNode.kind != JArray:
        return (false, "local-git ledger post: commit parents is not an array (fail-closed)", nil)
      for p in parentsNode.getElems():
        if p.kind != JString or not isLocalGitOid(p.getStr()):
          return (false, "local-git ledger post: commit parent is not 40 lowercase hex (fail-closed)", nil)
        args.add("-p")
        args.add(p.getStr())
    args.add("-F")
    args.add("-")
    let r = run(args, msgNode.getStr(), baseEnv)
    if r.isErr:
      return (false, "local-git ledger post: commit create failed: " & r.error, nil)
    let oid = r.get.strip()
    if not isLocalGitOid(oid):
      return (false, "local-git ledger post: commit oid is not 40 lowercase hex (fail-closed)", nil)
    return (true, "", %*{"sha": oid})
  if rest == "refs":
    let refNode = node{"ref"}
    let shaNode = node{"sha"}
    if refNode.isNil or refNode.kind != JString or refNode.getStr().len == 0:
      return (false, "local-git ledger post: ref body missing ref (fail-closed)", nil)
    if shaNode.isNil or shaNode.kind != JString or not isLocalGitOid(shaNode.getStr()):
      return (false, "local-git ledger post: ref body missing 40-hex sha (fail-closed)", nil)
    let fullRef = refNode.getStr()
    let r = run(@["update-ref", fullRef, shaNode.getStr(), LocalGitZeroOid], "", baseEnv)
    if r.isErr:
      return (false, "local-git ledger POST " & url & " " & RefConflictMarker &
        ": ref create rejected (already exists / raced): " & r.error, nil)
    return (true, "", %*{"ref": fullRef, "object": {"sha": shaNode.getStr()}})
  return (false, "local-git ledger post: unrecognized URL shape " & url & " (fail-closed)", nil)

proc localGitLedgerPatch(run: GitRunner; baseEnv: seq[(string, string)];
    root: string; url: string; body: string):
    tuple[ok: bool; error: string; value: JsonNode] {.raises: [CatchableError, OSError, Exception].} =
  let ensured = localGitEnsureRepo(root, run)
  if not ensured.ok:
    return (false, ensured.error, nil)
  let suffixRes = gitUrlSuffix(url)
  if suffixRes.isErr:
    return (false, "local-git ledger patch: " & suffixRes.error, nil)
  let rest = suffixRes.get
  if not rest.startsWith("refs/"):
    return (false, "local-git ledger patch: unrecognized URL shape " & url & " (fail-closed)", nil)
  let fullRef = fullRefFromApiPath(rest["refs/".len .. ^1])
  var node: JsonNode
  try:
    node = parseJson(body)
  except CatchableError as e:
    return (false, "local-git ledger patch: malformed request body: " & e.msg, nil)
  let shaNode = node{"sha"}
  if shaNode.isNil or shaNode.kind != JString or not isLocalGitOid(shaNode.getStr()):
    return (false, "local-git ledger patch: body missing 40-hex sha (fail-closed)", nil)
  let newSha = shaNode.getStr()
  let forceNode = node{"force"}
  if not forceNode.isNil and forceNode.kind == JBool and forceNode.getBool():
    return (false, "local-git ledger patch: force=true is forbidden (fail-closed)", nil)
  let cur = readLocalGitRef(run, fullRef)
  if cur.isErr:
    return (false, "local-git ledger patch: " & cur.error, nil)
  if cur.get.len == 0:
    return (false, "local-git ledger PATCH " & url & " " & RefConflictMarker &
      ": ref " & fullRef & " does not exist (fail-closed)", nil)
  let anc = run(@["merge-base", "--is-ancestor", cur.get, newSha], "", baseEnv)
  if anc.isErr:
    return (false, "local-git ledger PATCH " & url & " " & RefConflictMarker &
      ": non-fast-forward update rejected: " & anc.error, nil)
  let upd = run(@["update-ref", fullRef, newSha, cur.get], "", baseEnv)
  if upd.isErr:
    return (false, "local-git ledger PATCH " & url & " " & RefConflictMarker &
      ": ref moved concurrently (CAS failed): " & upd.error, nil)
  return (true, "", %*{"object": {"sha": newSha}})

proc localGitLedgerTip(run: GitRunner; root: string; refName: string; repo: string):
    tuple[ok: bool; error: string; value: string] {.raises: [CatchableError, OSError, Exception].} =
  if repo.len == 0:
    return (false, "local-git ledger: empty repo", "")
  let ensured = localGitEnsureRepo(root, run)
  if not ensured.ok:
    return (false, ensured.error, "")
  let tipRes = readLocalGitRef(run, refName)
  if tipRes.isErr:
    return (false, tipRes.error, "")
  (true, "", tipRes.get)

proc localGitLedgerTransport*(root: string; refName: string = LedgerRefName;
    runner: GitRunner = nil): LedgerTransport =
  ## Offline LedgerTransport backed by the dedicated bare git repo at `root`.
  ## `root` is initialized (`git init --bare --object-format=sha1`) if it is
  ## not already a git dir, lazily on first use. `refName` selects the side
  ## ref the tip closure resolves; PATCH/POST operate on the ref encoded in
  ## their URL/body (so one transport can drive several side refs, exactly as
  ## the live transport does). `runner` is injectable for tests (concurrent
  ## move simulation); nil ⇒ real `git` subprocesses.
  let run = if runner.isNil: defaultGitRunner(root) else: runner
  let baseEnv: seq[(string, string)] = @[
    ("GIT_AUTHOR_NAME", LocalGitAuthorName),
    ("GIT_AUTHOR_EMAIL", LocalGitAuthorEmail),
    ("GIT_AUTHOR_DATE", LocalGitAuthorDate),
    ("GIT_COMMITTER_NAME", LocalGitAuthorName),
    ("GIT_COMMITTER_EMAIL", LocalGitAuthorEmail),
    ("GIT_COMMITTER_DATE", LocalGitAuthorDate)]
  var indexSeq = 0

  let fetch: JsonFetcher = proc(url: string): Result[JsonNode, string]
      {.raises: [CatchableError, OSError, Exception].} =
    let r = localGitLedgerFetch(run, baseEnv, root, url)
    if r.ok:
      return ok(r.value)
    err(r.error)

  let post: JsonPoster = proc(url: string; body: string): Result[JsonNode, string]
      {.raises: [CatchableError, OSError, Exception].} =
    let r = localGitLedgerPost(run, baseEnv, root, url, body, indexSeq)
    if r.ok:
      return ok(r.value)
    err(r.error)

  let patch: JsonPatcher = proc(url: string; body: string): Result[JsonNode, string]
      {.raises: [CatchableError, OSError, Exception].} =
    let r = localGitLedgerPatch(run, baseEnv, root, url, body)
    if r.ok:
      return ok(r.value)
    err(r.error)

  let tip: LedgerTipFetcher = proc(repo: string): Result[string, string]
      {.raises: [CatchableError, OSError, Exception].} =
    let r = localGitLedgerTip(run, root, refName, repo)
    if r.ok:
      return ok(r.value)
    err(r.error)

  LedgerTransport(fetch: fetch, post: post, patch: patch, tip: tip)
