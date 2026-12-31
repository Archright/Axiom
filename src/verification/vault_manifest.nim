import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [CatchableError].}
## Content-Addressable Proof Vault Manifest
##
## Provides atomic manifest management for proof verification results.
## Key = irHash (SHA-256 of IR serialization + env constraints)
## Value = ManifestEntry with verification status, solver metadata, timestamps.
##
## Embedded in the prove engine teardown pipeline (Phase 13 Wave 2).
## Atomic write pattern: createDir → tmp + writeFile + moveFile.
## Manifest lives alongside certificates in src/verification/certificates/.
## NOTE: atomicWriteManifest writes manifest.json (the promotion index) inside
## the cert dir. This is the canonical manifest that tracks promotion state,
## so it MUST NOT be blocked by the canonical-write guard even when the
## cert dir resolves to the canonical path. The guard in certificate_manager,
## cert_builder, and cert_writer applies to individual certificate files only.

import std/[json, os, options, times]
import core/trusted/stdlib_shield
import core/axiom_pragmas
import infrastructure/logging_facade
import core/trusted/trust_commit
import core/crypto/hash_kernel
import core/trusted/scope_identity
import core/json/json_utils
import verification/certificate_identity

type
  ManifestEntry* = object
    modulePath*: string
    functionName*: string     ## wave-facing identity (the examined symbol)
    carrierName*: Option[string]
      ## Claim/carrier identity when it differs from `functionName` (wave-
      ## facing synthesized carriers); none = the entry rides one identity.
      ## Census-keyed consumers (auditor, wrapper, future gate) resolve the
      ## carrier-to-vault binding in-band instead of via the rename rule.
    status*: string           ## certGreen, certRed, certYellow
    solverMethod*: string     ## smFFI, smCLI, smLean, etc.
    lastVerifiedAt*: string   ## ISO timestamp
    irHash*: string           ## sha-256 of the canonical body (body digest)
    vaultKey*: string         ## certificate vault key (#1731): composite subject key
                              ## H(irHash || modulePath || functionName) when the body
                              ## carries one; "" on legacy rows (row key = irHash)

  VaultManifest* = object
    version*: int             ## = 2
    entries*: seq[ManifestEntry]

func optionalCarrierName(node: JsonNode): Option[string] {.raises: [], axiomDecision.} =
  ## The optional carrier identity of a manifest entry/claim row. Absent or
  ## empty = none (an old manifest, or an entry that rides one identity);
  ## never fabricated.
  let v = node{"carrierName"}
  if v.isNil or v.kind != JString or v.getStr("").len == 0:
    return none(string)
  some(v.getStr(""))

func manifestEntryJson(e: ManifestEntry): JsonNode {.raises: [].} =
  ## One manifest/claim row. `carrierName` is written ONLY when present, so
  ## carrier-less entries keep the exact pre-existing byte shape and old
  ## readers keep ignoring the optional field.
  result = newJObject()
  result["modulePath"] = newJString(e.modulePath)
  result["functionName"] = newJString(e.functionName)
  result["status"] = newJString(e.status)
  result["solverMethod"] = newJString(e.solverMethod)
  result["lastVerifiedAt"] = newJString(e.lastVerifiedAt)
  result["irHash"] = newJString(e.irHash)
  if e.vaultKey.len > 0:
    result["vaultKey"] = newJString(e.vaultKey)
  if e.carrierName.isSome and e.carrierName.get.len > 0:
    result["carrierName"] = newJString(e.carrierName.get)

proc loadManifest*(path: string): VaultManifest {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Load existing manifest from disk, or return empty if not found.
  result = VaultManifest(version: 2, entries: @[])
  if not fileExists(path): return
  try:
    let j = parseFile(path)
    result.version = j["version"].getInt(2)
    for e in j["entries"]:
      result.entries.add ManifestEntry(
        modulePath: e["modulePath"].getStr(""),
        functionName: e["functionName"].getStr(""),
        carrierName: optionalCarrierName(e),
        status: e["status"].getStr("certRed"),
        solverMethod: e["solverMethod"].getStr("smNone"),
        lastVerifiedAt: e["lastVerifiedAt"].getStr(""),
        irHash: e["irHash"].getStr(""),
        vaultKey: (if e.hasKey("vaultKey"): e["vaultKey"].getStr("") else: ""))
  except CatchableError as e:
    logError("vault_manifest", "loadManifest failed for " & path & ": " & e.msg)

proc mergeResult*(m: var VaultManifest, functionName: string,
                  modulePath: string, irHash: string,
                  status: string, solverMethod: string,
                  carrierName: Option[string] = none(string),
                  vaultKey: string = "") {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Merge a verification result into the manifest.
  ## Row key (#1731): the certificate vault key - the composite subject key
  ## H(irHash || modulePath || functionName) supplied by the caller (or derived
  ## from modulePath/functionName when omitted), falling back to irHash only
  ## for a legacy-key generation where the composite equals irHash. Two targets
  ## whose canonical body hash collides (same `irHash`, different
  ## modulePath/functionName) therefore keep two distinct rows instead of one
  ## overwriting the other. `carrierName` is the claim/carrier identity when it
  ## differs from the wave-facing `functionName`; none preserves an
  ## already-recorded binding (a later consumer that cannot observe it never
  ## erases measured evidence).
  let derivedKey = if vaultKey.len > 0: vaultKey
                   else: certificateVaultKeyForTarget(irHash, modulePath, functionName)
  let ts = now().utc.format("yyyy-MM-dd'T'HH:mm:ss'Z'")
  var found = false
  for i in 0 ..< m.entries.len:
    let rowKey =
      if m.entries[i].vaultKey.len > 0: m.entries[i].vaultKey
      elif m.entries[i].irHash.len > 0:
        certificateVaultKeyForTarget(m.entries[i].irHash,
          m.entries[i].modulePath, m.entries[i].functionName)
      else: ""
    if rowKey == derivedKey:
      m.entries[i].status = status
      m.entries[i].solverMethod = solverMethod
      m.entries[i].lastVerifiedAt = ts
      m.entries[i].irHash = irHash
      m.entries[i].modulePath = modulePath
      m.entries[i].functionName = functionName
      if derivedKey != irHash:
        m.entries[i].vaultKey = derivedKey
      if carrierName.isSome:
        m.entries[i].carrierName = carrierName
      found = true
      break
  if not found:
    m.entries.add ManifestEntry(
      modulePath: modulePath, functionName: functionName,
      carrierName: carrierName,
      status: status, solverMethod: solverMethod,
      lastVerifiedAt: ts, irHash: irHash,
      vaultKey: derivedKey)

proc atomicWriteManifest*(m: VaultManifest, path: string) {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Atomic write: createDir → writeFile(tmp) → safeMoveFile(rename), same
  ## directory/filesystem. This is rename-atomic, NOT fsync-durable: unlike the
  ## state_ledger.nim tmp+fsync+rename precedent, no fsync is issued before the
  ## rename. That is acceptable here because the raw manifest file is a derived
  ## cache (see the "Non-authoritative cache" note below); the authoritative
  ## record is the TrustCommit journal entry committed after this write.
  let tmpPath = path & ".tmp"
  try:
    createDir(path.parentDir)
    var j = newJObject()
    j["version"] = newJInt(m.version)
    j["entries"] = newJArray()
    for e in m.entries:
      j["entries"].add(manifestEntryJson(e))
    writeFile(tmpPath, pretty(j) & "\n")
    safeMoveFile(tmpPath, path)
  except CatchableError, FileMoveError:
    try: removeFile(tmpPath)
    except CatchableError as e:
      logError("vault_manifest", "cleanup tmp after atomicWriteManifest failure: " & e.msg)
  # Non-authoritative cache: the raw manifest file is a derived cache artifact.
  # The authoritative state is the TrustCommit journal record written below.
  try:
    var claimNode = %*{"version": m.version}
    claimNode["entries"] = newJArray()
    for e in m.entries:
      claimNode["entries"].add(manifestEntryJson(e))
    let claim = renderJsonMultiline(claimNode)
    let certificateDigest = sha256Hex(claim)
    let solverInvocation = "vault-manifest"
    let evidenceId = computeEvidenceId(claim, solverInvocation, certificateDigest)
    let scopeDigest = certificateScopeDigestForPair("src/verification/vault_manifest.nim", "atomicWriteManifest")
    let configDigest = certificateConfigDigestForPair("src/verification/vault_manifest.nim", "atomicWriteManifest", "manifest-write", "", "", "SPV1")
    let c = TrustCommit(
      kind: tcVerifiedProof,
      evidenceId: evidenceId,
      claim: claim,
      solverInvocation: solverInvocation,
      attestation: "Vault manifest state captured in TrustCommit journal",
      certificateDigest: certificateDigest,
      scopeDigest: scopeDigest,
      configDigest: configDigest,
      parentCommit: none(string)
    )
    let journalBase = repoRootForPath(path)
    let baseDir = if journalBase.len > 0: journalBase else: path.parentDir()
    discard commitVerification(baseDir, c)  # axiom:best-effort(TrustCommit journal is advisory; failures re-checked by reconcilePass)
  except CatchableError:
    discard  # axiom:best-effort(ioboundary catch) — TrustCommit failure must not block manifest write

{.pop.}
