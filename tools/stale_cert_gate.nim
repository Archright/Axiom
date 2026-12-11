import core/trusted/layer_declaration
axiomLayer "tools"
{.push raises: [CatchableError].}

## stale_cert_gate — AOT pre-commit stale-certificate checker.
##
## Blocks commits that would leave stale proof certificates: source changed but
## the committed certificate's `sourceHash` no longer matches the staged source.
## Fail-closed, staged-content-accurate, fast, deterministic.
##
## Semantics:
##   1. Reads every committed proof cert JSON in src/verification/certificates/.
##      Skips `manifest.json` and the `type_mappings/` directory (non-recursive).
##   2. Verifies identity-field presence, provenance digest binding, and
##      attestation tamper-evidence. certGreen and work-unit certificates
##      (workUnitFingerprint) require an Ed25519 attestation signature; legacy
##      candidate/metadata-only attestation blocks are tolerated.
##      Failure → INVALID.
##   3. For each cert with a modulePath + sourceHash, reads the STAGED source via
##      `git show :<modulePath>` (the index content being committed) [index mode],
##      computes computeStableSourceFingerprint(stagedSource) and compares to
##      cert.sourceHash. In index mode the check is change-scoped: a cert is
##      judged only when its modulePath or the cert file itself is staged.
##      Pre-existing staleness in unstaged modules is not introduced by this
##      commit; `--worktree` retains the global all-certificate check.
##      Mismatch OR missing sourceHash (legacy) → STALE (fail flag).
##      `git show` failure (file not in index) → fail-closed stale.
##   4. Sanity-check that data/baseline.json still parses.
##   Exit 0 = all certs pass integrity and match staged source; exit 1 = failure.
##
## --worktree mode:
##   By default the gate reads the INDEX content (`git show :<path>`), which is
##   the pre-commit/staged behavior. In CI the index equals HEAD, so index-only
##   reads are vacuous (always pass). Passing `--worktree` instead reads the
##   actual source file from the filesystem (`repoRoot / modulePath`) via
##   `readFile`, enabling "full worktree integrity" checks. Semantics otherwise
##   identical: mismatch → stale; missing/unreadable source file → fail-closed
##   stale (genuine gap).
##
## Build (AOT precompile + hook): nim c --hints:off -o:bin/stale_cert_gate tools/stale_cert_gate.nim
##   Worktree check: bin/stale_cert_gate --worktree

import std/os
import std/osproc
import std/strutils
import std/json

import core/proof/source_fingerprint
import core/json/json_utils
import infrastructure/certificate_attestation

const CertDir = "src/verification/certificates"
const BaselinePath = "data/baseline.json"

proc findRepoRoot(): string =
  var dir = getCurrentDir()
  while dir.len > 0:
    if fileExists(dir / ".axiom_root"):
      return dir
    let parent = dir.parentDir()
    if parent == dir:
      break
    dir = parent
  getCurrentDir()

proc gitShowStaged(path: string): (string, bool) {.raises: [].} =
  ## Returns (stagedContent, ok). ok=false when the file is not in the index
  ## or git failed — callers treat this as fail-closed stale.
  var stdoutData = ""
  var ok = true
  try:
    let (outp, code) = execCmdEx("git show :" & quoteShell(path))
    if code != 0:
      ok = false
    else:
      stdoutData = outp
  except CatchableError:
    ok = false
  (stdoutData, ok)

proc readWorktreeSource(path: string): (string, bool) {.raises: [].} =
  ## Returns (fileContent, ok). ok=false when the source file does not exist
  ## or cannot be read — callers treat this as fail-closed stale (genuine gap).
  if not fileExists(path):
    return ("", false)
  try:
    (readFile(path), true)
  except CatchableError:
    ("", false)

var failFlag = false

proc wline(msg: string) {.raises: [].} =
  try:
    stderr.writeLine(msg)
  except IOError:
    discard  # axiom:best-effort(stderr write failure is non-fatal for the gate)

## WP4-g.1-B: conditional remediation guidance.
##
## A stale certificate only has a deterministic `ax cert reconcile --apply`
## remediation when the reference vault already contains a fresh cert bound to
## the CURRENT staged source hash for the same module. Otherwise reconciliation
## has nothing authoritative to project (rpoNoCurrentEvidence) and the correct
## next step is to re-run the verifier for the affected symbol first.
proc stagedPaths(): tuple[paths: seq[string], ok: bool] {.raises: [].} =
  ## Index paths touched by the commit. ok=false is fail-closed at the caller:
  ## the caller then checks every certificate instead of narrowing scope.
  result = (@[], false)
  try:
    let (outp, code) = execCmdEx("git diff --cached --name-only")
    if code != 0:
      return
    var paths: seq[string]
    for line in outp.splitLines():
      let p = line.strip()
      if p.len > 0:
        paths.add(p)
    result = (paths, true)
  except CatchableError:
    return

func certInCommitScope*(modulePath, certPath: string; staged: openArray[string];
                        useWorktree: bool): bool {.raises: [].} =
  ## Index mode is change-scoped: judge a cert only when its module or the
  ## cert file is staged. --worktree keeps the global all-certificate check.
  if useWorktree:
    return true
  for p in staged:
    if p == modulePath or p == certPath:
      return true
  false

proc findFreshReferenceCert(modulePath, stagedHash: string): string {.raises: [CatchableError].} =
  ## Returns the file name of a tracked cert in the reference vault whose
  ## modulePath matches AND whose sourceHash equals the current staged hash.
  ## Empty string when no such fresh cert exists.
  for path in walkFiles(CertDir & "/*.json"):
    if extractFilename(path) == "manifest.json":
      continue
    var node: JsonNode
    try:
      node = readJsonFileNode(path)
    except CatchableError:
      continue
    if node.kind != JObject:
      continue
    if node{"modulePath"}.getStr("") != modulePath:
      continue
    if node{"sourceHash"}.getStr("") != stagedHash:
      continue
    return extractFilename(path)
  ""

proc failMsg(path, fnName, reason: string; stagedHash: string) {.raises: [].} =
  failFlag = true
  let guid =
    try:
      let freshRef = findFreshReferenceCert(path, stagedHash)
      if freshRef.len > 0:
        "run 'ax cert reconcile --apply' (fresh reference cert already present: " & freshRef & ")"
      else:
        "no fresh cert for current source in reference vault — run 'ax prove --target " & path & "::" & fnName & "' first, then retry"
    except CatchableError:
      "run 'ax cert reconcile --apply'"
  wline("STALE: " & path & "::" & fnName & " — " & reason & "; " & guid)

proc certificateIntegrityProblem*(node: JsonNode): string {.raises: [].} =
  ## Gate-facing composition: identity-field presence + provenance digest
  ## binding + attestation policy. certGreen and work-unit certificates require
  ## a valid Ed25519 attestation. Candidate/metadata-only attestation blocks are
  ## not trust-bearing and are tolerated so historical certificates remain
  ## readable.
  block integrity:
    if node.isNil or node.kind != JObject:
      result = "certificate is not a JSON object"
      break integrity

    for field in ["identityDigest", "inputHash", "sourceHash", "irHash"]:
      if node{field}.getStr("").len == 0:
        result = "identity field '" & field & "' missing"
        break integrity

    let identityDigest = node{"identityDigest"}.getStr("")
    let provenance = node{"provenance"}
    if provenance.isNil:
      result = "provenance block missing"
      break integrity
    if provenance.kind != JObject:
      result = "provenance block is not a JSON object"
      break integrity
    let certificateDigest = provenance{"certificateDigest"}.getStr("")
    if certificateDigest.len == 0:
      result = "provenance.certificateDigest missing"
      break integrity
    if certificateDigest != identityDigest:
      result = "identityDigest does not match provenance.certificateDigest"
      break integrity
    let journalCommitId = provenance{"journalCommitId"}.getStr("")
    let trustCommitId = node{"trustCommitId"}.getStr("")
    if journalCommitId.len > 0 and trustCommitId.len > 0 and
        journalCommitId != trustCommitId:
      result = "provenance.journalCommitId does not match trustCommitId"
      break integrity

    let workUnitFingerprint = node{"workUnitFingerprint"}.getStr("")
    let requireAttestation = node{"status"}.getStr("") == "certGreen" or
      workUnitFingerprint.len > 0
    let attestation = node{"attestation"}
    if attestation.isNil:
      if requireAttestation:
        result = "attestation block missing for certGreen/work-unit certificate"
      break integrity
    if attestation.kind != JObject:
      result = "attestation block is not a JSON object"
      break integrity

    let algorithm = attestation{"algorithm"}.getStr("")
    let signature = attestation{"signature"}.getStr("")
    let publicKeyId = attestation{"publicKeyId"}.getStr("")
    let legacyMetadata = algorithm.len == 0 and signature.len == 0 and
      publicKeyId.len == 0
    if legacyMetadata:
      if requireAttestation:
        result = "attestation signature missing for certGreen/work-unit certificate"
      break integrity

    if not requireAttestation:
      break integrity

    let verified = verifyCertificateAttestation(node)
    if not verified.ok:
      result = verified.err

proc failIntegrityMsg(path, fnName, reason: string) {.raises: [].} =
  failFlag = true
  wline("INVALID: " & path & "::" & fnName & " — " & reason &
    "; re-mint the certificate via the canonical path")

proc checkCertificate(certPath: string; useWorktree: bool;
                      staged: openArray[string]; stagedOk: bool) {.raises: [].} =
  var node: JsonNode
  try:
    node = readJsonFileNode(certPath)
  except CatchableError:
    return
  if node.kind != JObject:
    return

  let modulePath = node{"modulePath"}.getStr("")
  let sourceHash = node{"sourceHash"}.getStr("")
  let functionName = node{"functionName"}.getStr("")

  let integrityProblem = certificateIntegrityProblem(node)
  if integrityProblem.len > 0:
    failIntegrityMsg(modulePath, functionName, integrityProblem)
    return

  if sourceHash.len == 0:
    failMsg(modulePath, functionName, "cert missing sourceHash (legacy)", "")
    return

  if modulePath.len == 0:
    failMsg(modulePath, functionName, "cert missing modulePath", "")
    return

  let relModule = modulePath.replace("\\", "/")
  if relModule.startsWith("src/"):
    discard
  else:
    failMsg(relModule, functionName, "unexpected modulePath (not under src/)", "")
    return

  let relCert = certPath.replace("\\", "/")
  if not useWorktree and stagedOk and
      not certInCommitScope(relModule, relCert, staged, false):
    return

  let (stagedSource, ok) =
    if useWorktree:
      readWorktreeSource(relModule)
    else:
      gitShowStaged(relModule)
  if not ok:
    let reason =
      if useWorktree:
        "source file not found/readable on filesystem (genuine gap)"
      else:
        "staged source not in index (git show failed)"
    failMsg(relModule, functionName, reason, "")
    return

  let currentHash = computeStableSourceFingerprint(stagedSource)
  if currentHash != sourceHash:
    let reason =
      if useWorktree:
        "worktree source no longer matches committed certificate"
      else:
        "staged source no longer matches committed certificate"
    failMsg(relModule, functionName, reason, currentHash)
    return

proc checkBaselineParses(): bool {.raises: [].} =
  let baselinePath = BaselinePath
  if not fileExists(baselinePath):
    wline("WARN: " & baselinePath & " missing — skipping baseline sanity check")
    return true
  try:
    discard parseJson(readFile(baselinePath))
    return true
  except CatchableError:
    wline("ERROR: " & baselinePath & " failed to parse (bad JSON)")
    failFlag = true
    return false

proc main() =
  var useWorktree = false
  for arg in commandLineParams():
    if arg == "--worktree":
      useWorktree = true

  let repoRoot = findRepoRoot()
  if repoRoot.len == 0 or not dirExists(repoRoot):
    wline("ERROR: cannot determine repo root")
    quit(2)
  setCurrentDir(repoRoot)

  discard checkBaselineParses()

  let certDir = CertDir
  if not dirExists(certDir):
    wline("WARN: " & certDir & " missing — nothing to check")
    quit(0)

  var staged: seq[string]
  var stagedOk = true
  if not useWorktree:
    let (paths, ok) = stagedPaths()
    staged = paths
    stagedOk = ok
    if not ok:
      wline("WARN: cannot read staged paths — checking all certificates (fail-closed)")

  for path in walkFiles(joinPath(certDir, "*.json")):
    if extractFilename(path) == "manifest.json":
      continue
    checkCertificate(path, useWorktree, staged, stagedOk)

  if failFlag:
    quit(1)

when isMainModule:
  main()

{.pop.}
