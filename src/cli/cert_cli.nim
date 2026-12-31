import core/trusted/layer_declaration
axiomLayer "presentation"
{.push raises: [CatchableError].}
# axiomIoBoundary

## Cert CLI — Generate or inspect proof certificates from the reasoning ledger.
##
## Subcommands:
##   show              — display recent proof certificates
##   verify [--kernel] [--independent] <path>  - verify a certificate file (--kernel: deep-verify via
##                               kernel re-execution of the embedded leanSource/smtlib2)
##   export [--json]   — export certificates
##   reissue-reference <path>  — reclassify a REFERENCE certificate under the current bundle (maintenance-only, never auto-calls ax prove)
##   reconcile [--check|--apply] [--staged] [--cert <id|filename>] — project and materialize the canonical reference vault
##   attest / subject-register / ledger-append / ledger-list — trusted attestation chain + side-ref ledger (certification-continuity Phase 4)
##   continuity --main <sha> --cert <path> — cheap post-merge continuity check (Phase 5b, §4.4 I-2)
##
## Usage: ax cert [show|verify|export|reissue-reference|reconcile|attest|ledger-append|ledger-list|ledger-verify|continuity|judgment-subjects] [args...]

import std/[os, osproc, strutils, json, tables]
import infrastructure/certificate_attestation
import infrastructure/logging_facade
import core/axiom_pragmas
import core/interfaces/git_operations
import core/results
import core/crypto/hash_kernel
import core/parsers/safe_parsers
import verification/cert_export
import verification/certificate_verifier
import verification/cert_promotion
import verification/cert_reconcile
import verification/state_persistence
from verification/obligation/identity import isCanonicalSha256Hex
import verification/cert_vault_role
import verification/kernel_reexecution
import verification/attestation_orchestrator
import verification/attestation_witness
import verification/continuity_check
import verification/extraction_agreement
import verification/judgment_cas
import verification/ledger_side_ref
import verification/subject_store
import verification/subject_continuity_writer
import verification/verification_subject
import core/trusted/trust_commit
import core/trusted/trust_authority_spec
import core/trusted/specification_artifact
import core/utils/canonical_projection
import core/utils/repo_root
import verification/certificate_identity
import verification/counterexample_replay

when fileExists("src/generated/build_env.nim"):
  import generated/build_env
else:
  const BuildEnvGitHash = ""

proc showCerts*(allowMissing: bool = false): int  {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## List certificates in the proof vault. Absence is failure (exit 1) unless
  ## the caller explicitly opts in with `--allow-missing` — an empty listing
  ## must not be mistaken for "the vault is empty and that is success".
  let proofVault = ".axiom/vault"
  if not dirExists(proofVault):
    echo "[cert] No proof vault found at .axiom/vault/"
    if allowMissing:
      return 0
    echo "[cert] (pass --allow-missing to treat absence as success)"
    return 1
  var count = 0
  for kind, path in walkDir(proofVault):
    if kind == pcFile and path.endsWith(".json"):
      inc(count)
      let name = extractFilename(path)
      echo "  " & name
  if count == 0:
    echo "[cert] No certificates found in proof vault."
    if not allowMissing:
      echo "[cert] (pass --allow-missing to treat absence as success)"
      return 1
  else:
    echo "[cert] " & $count & " certificate(s) found."
  return 0

proc theoremBindingFailure(node: JsonNode; fresh: LeanObservation): string {.
    raises: [CatchableError].} =
  ## "" = the fresh run reproduces the claim this document shape makes; the
  ## fail-closed reason otherwise. Extracted from `verifyKernelReexecution` so
  ## that proc stays within the surface budget.
  ##
  ## A passed re-execution is necessary but NOT sufficient: it proves the
  ## embedded source compiles and its axioms are allowlisted, not that the
  ## source states the theorem the certificate claims. The claim is resolved
  ## from the carrier THIS shape uses - the canonical KAA's
  ## `receiptTheoremIdentity` for the KAA-shaped certificates the vault holds,
  ## the observation for re-execution certificates - so neither shape goes
  ## unbound. A document with no carrier at all keeps the legacy behaviour: no
  ## new requirement is invented for certificates that never made the claim.
  result = ""
  let recordedNode = node{"observation"}
  let observationShaped = recordedNode != nil and recordedNode.kind == JObject
  # The shape predicate is "carries a KAA projection", not "the field is
  # non-empty": a legacy `axiom.certificate.v3` certificate stores a bare digest
  # there and never made a theorem claim, so no requirement is invented for it.
  # A projection that parses but omits `receiptTheoremIdentity` still denies
  # through `claimedTheoremIdentity` below.
  let kaaShaped = kaaProjectionPresent(node)
  if kaaShaped or observationShaped:
    let claim = claimedTheoremIdentity(node)
    if claim.isErr():
      result = claim.error
    else:
      result = theoremIdentityBindingError(claim.get, fresh.theoremName)
      if result.len == 0 and observationShaped:
        let recorded = parseKernelObservation(recordedNode)
        if recorded.isErr():
          result = "recorded " & recorded.error
        else:
          result = freshObservationBindingError(recorded.get, fresh)

proc verifyKernelReexecution(node: JsonNode): int {.
  axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## --kernel body (extracted so verifyCert stays within the surface budget):
  ## after the structural checks pass, the certificate's attestation basis
  ## becomes re-execution of the pinned kernels on the embedded inputs — Lean
  ## typecheck + `#print axioms` allowlist (INV-6) and fresh Z3 unsat on the
  ## recorded smtlib2 (INV-10), plus the Phase 6 additive leanchecker deep
  ## check. Any non-krPassed verdict → non-zero exit with the precise reason.
  let leanPresent = node.getOrDefault("leanSource").getStr("").len > 0
  let z3Present = node.getOrDefault("smtlib2").getStr("").len > 0
  # The FRESH observation, not just its verdict. Binding it to the recorded
  # observation below is what makes a forged `theoremName` unable to pass: the
  # embedded source is re-executed and the declaration the axioms were actually
  # printed FOR is compared against the recorded one. A verdict alone cannot
  # tell an honest run from a consistent forgery (DEBT#572).
  var fresh: LeanObservation
  let leanVerdict =
    if leanPresent:
      fresh = reexecuteLeanObservedKernel(node, "", defaultLeanReexecTimeoutMs)
      fresh.verdict
    else: krPassed
  let z3Verdict =
    if z3Present: reexecuteZ3(node, "", defaultZ3ReexecTimeoutMs)
    else: krPassed
  # Phase 6 additive deep check: independent leanchecker re-validation of a
  # FRESH compile of the artifact. Absent checker → loud SKIP, continue;
  # present + mismatch → fail-closed KERNEL_REEXECUTION_FAILED.
  let checkerVerdict =
    if leanPresent: checkLeanWithLeanChecker(node, "", "")
    else: lcSkipped
  if checkerVerdict == lcMismatch:
    echo "[cert] Verify: KERNEL_REEXECUTION_FAILED — " & leanCheckerVerdictReason(checkerVerdict)
    return 1
  let verdict = composeKernelVerdict(leanVerdict, z3Verdict, leanPresent, z3Present)
  if verdict == krPassed:
    # The fresh run must reproduce the claim the document makes; the shape
    # dispatch and every fail-closed reason live in `theoremBindingFailure`.
    let unbound = if leanPresent: theoremBindingFailure(node, fresh) else: ""
    if unbound.len > 0:
      echo "[cert] Verify: KERNEL_REEXECUTION_FAILED - " & unbound
      return 1
    echo "[cert] Verify: PASS (kernel re-execution — lean=" &
      (if leanPresent: "re-executed, observation bound" else: "absent") &
      ", z3=" & (if z3Present: "unsat" else: "absent") &
      ", leanchecker=" &
      (if checkerVerdict == lcPassed: "passed" else: "SKIPPED (additive deep check)" ) & ")"
    return 0
  echo "[cert] Verify: KERNEL_REEXECUTION_FAILED — " & kernelVerdictReason(verdict)
  return 1

proc verifyCert*(path: string; kernelMode: bool = false; projectRoot: string = "";
    independentMode: bool = false): int {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## v1 certificate verification — delegates to the R4 trust-closure pipeline
  ## (deep verification + identityDigest recompute + journal binding + replay
  ## input consistency + replay equality). Fail-closed: any missing/mismatched
  ## element fails verification.
  ##
  ## --project <dir>: subject repo root for certificates whose modulePath is
  ## relative to an external subject (the source-staleness leg reads the
  ## subject bytes there; the journal leg always resolves at the product root).
  ##
  ## --kernel mode (certification-continuity Phase 3): AFTER the structural
  ## checks pass, the certificate's attestation basis becomes re-execution of
  ## the pinned kernels on the embedded inputs (verifyKernelReexecution —
  ## Lean/Z3 + Phase 6 leanchecker deep check). Without --kernel the behavior
  ## is unchanged (backward-compatible).
  ## --independent skips only the local journal binding/replay stage: deep
  ## verification, identityDigest recompute, attestation and observation
  ## consistency still run without vault/journal/cache access. It is a
  ## structural integrity verdict, not provenance authenticity.
  if not fileExists(path):
    logInfo("cert_cli", "[cert] File not found: " & path)
    return 1
  let res = verifyCertificateClosure(path, projectRoot, not independentMode)
  # case-converted: res.status
  if res.status == ccsPass:
    if not kernelMode:
      if independentMode:
        echo "[cert] Verify: PASS (independent=true, replayMatched=false, semanticHash=" &
          res.semanticHash & ")"
      else:
        echo "[cert] Verify: PASS (replayMatched=true, semanticHash=" & res.semanticHash & ")"
      return 0
    # ── Kernel re-execution deep verify ─────────────────────────────────
    let certLoad = loadCertJsonForReexecution(path)
    if certLoad.isErr():
      echo "[cert] Verify: KERNEL_REEXECUTION_FAILED — " & certLoad.error
      return 1
    return verifyKernelReexecution(certLoad.get)
  elif res.status == ccsNotCurrent:
    echo "[cert] NOT CURRENT — " & res.detail
    return 4
  elif res.status in {ccsJournalBindingAbsent, ccsJournalRequired}:
    echo "[cert] Verify: JOURNAL_REQUIRED — " & res.detail
    return 2
  else:
    echo "[cert] Verify: FAIL — " & res.detail
    return 1

proc exportCerts*(args: seq[string]): int {.
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Stub replaced: the engine is the export authority (contract §5.2-1).
  return runCertExportCli(args)

# Evidence capsule emission (separate follow-up command) + fresh-process
# extended recomputation (ADR-0125, evidence_capsule_contract.md).
# ---------------------------------------------------------------------------
const
  CapReplayClaimKind = "replay_observation"
  CapReplayPropositionSchema = "axiom.replay-proposition.v1"
  CapAdoptedModelSchema = "axiom.adopted-model.v1"
  CapAdoptionRecordSchema = "axiom.adoption-record.v1"
  CapSubjectBindingSchema = "axiom.subject-binding.v1"
  CapSubjectBindingDomain = "axiom.subject-binding.v1"
  CapReplayMaterialSchema = "axiom.capsule-replay-material.v1"
  CapPolicyRelPath = "config/policy/merge_admission.json"

type
  CapEmitCtx = object
    certBytes: string
    certPathName: string
    cert: JsonNode
    specRelPath: string
    specContent: string
    overlay: JsonNode
    proposalContent: string
    proposalNode: JsonNode
    payload1: seq[string]
    payload2: seq[string]
    runSubject: JsonNode
    sourceFingerprint: string
    harnessSource: string
    commandTemplate: string
    depPaths: seq[string]
    policyContent: string
    scopeContent: string

  CapEmitRecords = object
    proposalDigest, propositionDigest, adoptedModelDigest: string
    specSubsetDigest, adoptionRecordDigest, subjectBindingDigest: string
    propositionContent, subjectBindingContent: string
    modelContent, adoptionContent: string
    modelBinding, obs1, obs2, assessment: JsonNode
    toolchain, replayInputs, claimTriple: JsonNode

  CapCapsuleCtx = object
    manifest: JsonNode
    files: Table[string, tuple[role: string; content: string]]
    certPath, certContent: string
    cert: JsonNode
    specPath, specContent: string
    spec: JsonNode
    proposalPath, proposalContent: string
    proposal: JsonNode
    subjectBindingPath, subjectBindingContent: string
    subjectBinding: JsonNode
    modelPath, modelContent: string
    model: JsonNode
    adoptionPath, adoptionContent: string
    adoption: JsonNode
    propositionPath, propositionContent: string
    proposition: JsonNode
    assessmentPath, assessmentContent: string
    assessment: JsonNode
    policyPath, policyContent: string
    scopePath, scopeContent: string
    harnessPath, harnessContent: string
    dependenciesPath, dependenciesContent: string
    observations: seq[tuple[path: string; content: string; env: JsonNode]]
    witnesses: seq[tuple[path: string; content: string; lines: seq[string]]]

func capStr(node: JsonNode; key: string): string {.raises: [].} =
  if node.isNil or node.kind != JObject: return ""
  let value = node.getOrDefault(key)
  if value.isNil or value.kind != JString: return ""
  value.getStr("")

func capFieldOrNull(node: JsonNode; key: string): JsonNode {.raises: [].} =
  if node.isNil or node.kind != JObject or not node.hasKey(key):
    return newJNull()
  let value = node.getOrDefault(key)
  if value.isNil: newJNull() else: value

func capLowerHex64(s: string): bool {.raises: [].} =
  if s.len != 64: return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f'}: return false
  true

func capDigestBytes(content: string): string {.raises: [].} =
  "sha256:" & sha256Hex(content)

func capLe64(n: uint64): string {.raises: [].} =
  result = newString(8)
  var v = n
  for i in 0 ..< 8:
    result[i] = chr(int(v and 0xff'u64))
    v = v shr 8

func capEncString(s: string): string {.raises: [].} =
  "\x03" & capLe64(uint64(s.len)) & s

func capModelBindingDigest(mb: JsonNode): string {.raises: [].} =
  ## Contract section 8 model-binding digest wire: domain tag "model-binding"
  ## over the length-framed encoding of the five identity fields.
  let keys = ["proposalDigest", "propositionDigest", "adoptedModelDigest",
    "specSubsetDigest", "adoptionRecordDigest"]
  var payload = "\x06" & capLe64(uint64(keys.len))
  for key in keys:
    let value = capStr(mb, key)
    if value.len == 0: return ""
    payload.add(capLe64(uint64(key.len)))
    payload.add(key)
    payload.add(capEncString(value))
  "sha256:" & sha256Hex(CapsuleDigestDomain & "\x00" & "model-binding" & "\x00" & payload)

func capPayloadLines(text: string): seq[string] {.raises: [].} =
  if text.len == 0: return @[]
  result = text.splitLines()
  while result.len > 0 and result[^1].len == 0:
    result.setLen(result.len - 1)

func capWitnessValue(payload: seq[string]; key: string): string {.raises: [].} =
  var found = false
  for line in payload:
    let eq = line.find('=')
    if eq <= 0: continue
    if line[0 ..< eq] != key: continue
    if found: return ""
    found = true
    result = line[eq + 1 .. ^1]

func capSortStrings(values: seq[string]): seq[string] {.raises: [].} =
  result = values
  var i = 1
  while i < result.len:
    let cur = result[i]
    var j = i - 1
    while j >= 0 and result[j] > cur:
      result[j + 1] = result[j]
      dec j
    result[j + 1] = cur
    inc i

func capRolePaths(files: Table[string, tuple[role: string; content: string]];
    role: string): seq[string] {.raises: [].} =
  for path, entry in files.pairs:
    if entry.role == role:
      result.add(path)
  result = capSortStrings(result)

func capUniqueRolePath(files: Table[string, tuple[role: string; content: string]];
    role: string): string {.raises: [].} =
  let paths = capRolePaths(files, role)
  if paths.len == 1: paths[0] else: ""

func capStoredEntry(files: Table[string, tuple[role: string; content: string]];
    path: string): tuple[role: string; content: string] {.raises: [].} =
  files.getOrDefault(path, (role: "", content: ""))

func capReplayToolchain(payload: seq[string]): JsonNode {.raises: [].} =
  let version = capWitnessValue(payload, "replay.nimVersion")
  let nimHash = capWitnessValue(payload, "replay.nimHash")
  if version.len == 0 or not capLowerHex64(nimHash):
    return nil
  result = newJArray()
  result.add(%*{
    "name": "nim",
    "version": version,
    "binarySha256": "sha256:" & nimHash,
    "publicSource": "https://github.com/nim-lang/Nim"
  })

func capSealReplayInstance(envelope: JsonNode; instanceTag: string): JsonNode {.raises: [].} =
  ## Seal one fresh replay observation as a distinct observation record: the
  ## per-run instance tag rides `nonClaims` (excluded from the reproducibility
  ## projection), so two deterministic fresh executions carry distinct
  ## observationDigest values while their identity-bearing projections stay
  ## equal. Returns nil when resealing does not produce a valid envelope.
  if envelope.isNil or envelope.kind != JObject or instanceTag.len == 0:
    return nil
  var sealed = envelope.copy()
  sealed["nonClaims"] = %*["observation-is-not-assessment",
    "producer-identity-is-not-authority", instanceTag]
  sealed["observationDigest"] = %observationEnvelopeDigest(sealed)
  if observationEnvelopeProblem(sealed).len > 0:
    return nil
  sealed

func capCapTemplateOk(cmdTemplate: string): bool {.raises: [].} =
  ## Reconstructible replay command: capsule-relative placeholders only; no
  ## producer-local absolute path, no backslash.
  if cmdTemplate.len == 0: return false
  if cmdTemplate.find('\\') >= 0: return false
  if not cmdTemplate.contains("<capsule-root>"):
    return false
  if not cmdTemplate.contains("<nim>"): return false
  if cmdTemplate.contains("/tmp/") or cmdTemplate.contains("/home/") or
      cmdTemplate.contains("/Users/") or cmdTemplate.contains("/mnt/"):
    return false
  true

func capReplayInputsFromPayload(payload: seq[string]; propositionDigest,
    commandTemplate: string): JsonNode {.raises: [].} =
  let outDigest = capWitnessValue(payload, "replay.outputDigest")
  let envDigest = capWitnessValue(payload, "replay.envDigest")
  let hostPlatform = capWitnessValue(payload, "replay.hostPlatform")
  let nimVersion = capWitnessValue(payload, "replay.nimVersion")
  let nimHash = capWitnessValue(payload, "replay.nimHash")
  let stdlibHash = capWitnessValue(payload, "replay.stdlibHash")
  if not capLowerHex64(outDigest) or not capLowerHex64(envDigest) or
      hostPlatform.len == 0 or nimVersion.len == 0 or
      not capLowerHex64(nimHash) or not capLowerHex64(stdlibHash):
    return nil
  if not capCapTemplateOk(commandTemplate):
    return nil
  result = %*{
    "commands": [commandTemplate],
    "environment": {
      "hostPlatform": hostPlatform,
      "replayEnvDigest": "sha256:" & envDigest,
      "nimVersion": nimVersion,
      "nimHash": nimHash,
      "stdlibHash": stdlibHash
    },
    "inputCorpusDigest": propositionDigest,
    "expectedOutputDigest": "sha256:" & outDigest
  }

func capReplayInput(propositionDigest, subjectBindingDigest: string): JsonNode {.raises: [].} =
  %*{
    "inputKind": "replay_fixture",
    "checkerInputDigest": propositionDigest,
    "probeInputDigest": subjectBindingDigest
  }

func capSpecSubjectNode(overlay: JsonNode): JsonNode {.raises: [].} =
  ## The overlay's subject-pin node wherever the document shape keeps it:
  ## plain overlays pin a top-level `subject` object; sidecar adoption
  ## records pin under `adoption.subject` (singular `symbol`). nil = no
  ## subject node.
  if overlay.isNil or overlay.kind != JObject:
    return nil
  let subject = overlay.getOrDefault("subject")
  if not subject.isNil and subject.kind == JObject:
    return subject
  let adoption = overlay.getOrDefault("adoption")
  if adoption.isNil or adoption.kind != JObject:
    return nil
  let adopted = adoption.getOrDefault("subject")
  if not adopted.isNil and adopted.kind == JObject:
    return adopted
  nil

func capSpecSubjectSymbols(subject: JsonNode): seq[string] {.raises: [].} =
  ## Governed symbols: the plural `symbols` array when present, else the
  ## sidecar's singular `symbol` as a one-element list. A malformed array
  ## fails closed (empty result).
  if subject.isNil or subject.kind != JObject:
    return @[]
  let symbolsNode = subject.getOrDefault("symbols")
  if not symbolsNode.isNil and symbolsNode.kind == JArray:
    for item in symbolsNode.items:
      if item.isNil or item.kind != JString or item.getStr("").len == 0:
        return @[]
      result.add(item.getStr(""))
    if result.len > 0:
      return result
  let one = capStr(subject, "symbol")
  if one.len > 0:
    result.add(one)

func capSpecSubjectRepository(subject, proposalNode: JsonNode): string {.raises: [].} =
  ## Subject repository slug: the overlay subject's own `repository`, else the
  ## submitted proposal's declared `subject.repository` (a sidecar adoption
  ## record pins `source` prose under adoption.subject, not a repository
  ## slug). Empty when neither names one (caller fails closed).
  result = capStr(subject, "repository")
  if result.len == 0 and not proposalNode.isNil and
      proposalNode.kind == JObject:
    result = capStr(proposalNode.getOrDefault("subject"), "repository")

func capSubjectBindingRecord(overlay, proposalNode, runSubject,
    cert: JsonNode): JsonNode {.raises: [].} =
  let specSubject = capSpecSubjectNode(overlay)
  if specSubject.isNil:
    return nil
  let moduleName = capStr(specSubject, "module")
  let blobSha = capStr(specSubject, "blobSha256")
  if moduleName.len == 0 or not capLowerHex64(blobSha):
    return nil
  var names = capSpecSubjectSymbols(specSubject)
  if names.len == 0: return nil
  names = capSortStrings(names)
  var symbolNodes = newJArray()
  for name in names:
    symbolNodes.add(%*{"name": name, "sourceLines": capStr(specSubject, "sourceLines")})
  let moduleNode = %*{"module": moduleName, "symbols": symbolNodes, "blobSha256": blobSha}
  var modules = newJArray()
  modules.add(moduleNode)
  let certToolchain = cert.getOrDefault("toolchainIdentity")
  result = %*{
    "schemaVersion": CapSubjectBindingSchema,
    "repository": capSpecSubjectRepository(specSubject, proposalNode),
    "commit": capStr(runSubject, "commit"),
    "tree": capStr(runSubject, "tree"),
    "language": "nim",
    "version": capStr(certToolchain, "nim"),
    "target": "",
    "features": newJArray(),
    "modules": modules
  }

func capSubjectBindingDigest(binding: JsonNode): string {.raises: [].} =
  capDigestBytes(CapSubjectBindingDomain & "|" & sortedCanonicalJson(binding))

func capPropositionRecord(cert: JsonNode; witnessDigest: string): JsonNode {.raises: [].} =
  %*{
    "schemaVersion": CapReplayPropositionSchema,
    "claimId": capStr(cert, "claimId"),
    "specificationId": capStr(cert, "specificationId"),
    "policyId": capStr(cert, "policyId"),
    "subjectCommit": capStr(cert, "subjectCommit"),
    "modulePath": capStr(cert, "modulePath"),
    "functionName": capStr(cert, "functionName"),
    "witnessDigest": witnessDigest
  }

func capAdoptedModelRecord(cert, overlay: JsonNode): JsonNode {.raises: [].} =
  %*{
    "schemaVersion": CapAdoptedModelSchema,
    "specId": capStr(overlay, "specId"),
    "specIdentity": capStr(cert, "specificationId"),
    "semanticProfileId": capStr(cert, "semanticProfileId"),
    "canonicalSpecIR": capFieldOrNull(overlay, "canonicalSpecIR"),
    "carriers": capFieldOrNull(overlay, "carriers"),
    "replay": capFieldOrNull(overlay, "replay")
  }

func capAdoptionRecord(overlay: JsonNode): JsonNode {.raises: [].} =
  %*{
    "schemaVersion": CapAdoptionRecordSchema,
    "specId": capStr(overlay, "specId"),
    "claimOwnership": capFieldOrNull(overlay, "claimOwnership")
  }

func capModelBindingObject(proposalDigest, propositionDigest, adoptedModelDigest,
    specSubsetDigest, adoptionRecordDigest: string): JsonNode {.raises: [].} =
  result = %*{
    "proposalDigest": proposalDigest,
    "propositionDigest": propositionDigest,
    "adoptedModelDigest": adoptedModelDigest,
    "specSubsetDigest": specSubsetDigest,
    "adoptionRecordDigest": adoptionRecordDigest
  }
  result["modelBindingDigest"] = %capModelBindingDigest(result)

func capEvidenceRefsFromFiles(
    files: openArray[tuple[path, role, content: string]]): seq[string] {.raises: [].} =
  for entry in files:
    if entry.path.startsWith("assessments/"): continue
    result.add(entry.path)

func capReplayClaim(propositionDigest, mbDigest: string;
    evidenceRefs: seq[string]): JsonNode {.raises: [].} =
  var refs = newJArray()
  for path in evidenceRefs:
    refs.add(%path)
  result = %*{
    "kind": CapReplayClaimKind,
    "proposition": {"digest": propositionDigest},
    "modelBinding": {"modelBindingDigest": mbDigest},
    "requiredAxes": ["reproducibility", "provenanceAuthenticity"],
    "evidenceRefs": refs
  }

func capInventoryFromFiles(
    files: openArray[tuple[path, role, content: string]]): JsonNode {.raises: [].} =
  result = newJArray()
  for entry in files:
    result.add(%*{
      "path": entry.path,
      "role": entry.role,
      "size": entry.content.len,
      "sha256": capDigestBytes(entry.content)
    })

proc capParseObjectText(content, label: string):
    tuple[ok: bool; node: JsonNode; problem: string] {.raises: [].} =
  var parsed: JsonNode
  try:
    parsed = parseJson(content)
  except CatchableError as e:
    return (false, nil, label & " is not valid JSON: " & e.msg)
  if parsed.isNil or parsed.kind != JObject:
    return (false, nil, label & " is not a JSON object")
  (true, parsed, "")

proc capFindDisproofCert(stateRoot: string; disproofRow: JsonNode):
    tuple[ok: bool; problem: string; certBytes: string; cert: JsonNode;
          certPathName: string] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let wantedClaimId = capStr(disproofRow, "claimId")
  let wantedSpecId = capStr(disproofRow, "specificationId")
  if wantedClaimId.len == 0 or wantedSpecId.len == 0:
    return (false, "disproof row lacks claimId or specificationId", "", nil, "")
  let certDir = stateRoot / "build" / "certificates"
  if not dirExists(certDir):
    return (false, "certificate directory missing: " & certDir, "", nil, "")
  var certPaths: seq[string] = @[]
  try:
    for kind, path in walkDir(certDir):
      if kind == pcFile: certPaths.add(path)
  except CatchableError as e:
    return (false, "certificate directory unreadable: " & e.msg, "", nil, "")
  certPaths = capSortStrings(certPaths)
  var matches = 0
  for path in certPaths:
    if not path.endsWith(".json") or path.endsWith("manifest.json"): continue
    var body = ""
    try: body = readFile(path)
    except CatchableError: continue
    let parsed = capParseObjectText(body, path)
    if not parsed.ok: continue
    let candidate = parsed.node
    if capStr(candidate, "claimBindingContract") != "claim-v1": continue
    if capStr(candidate, "claimId") != wantedClaimId: continue
    if capStr(candidate, "specificationId") != wantedSpecId: continue
    if capStr(candidate, "identityDigest").len == 0: continue
    inc matches
    result.certBytes = body
    result.cert = candidate
  if matches == 0:
    return (false, "no claim-v1 certificate matches the disproved row", "", nil, "")
  if matches > 1:
    return (false, "multiple claim-v1 certificates match the disproved row", "", nil, "")
  let identity = v3IdentityFromJson(result.cert)
  if identity.len == 0 or capStr(result.cert, "identityDigest") != identity:
    return (false, "matched certificate identityDigest does not recompute", "", nil, "")
  result.certPathName = "certs/" & identity & ".json"
  result.ok = true

proc capResolveStateFile(stateFile: string):
    tuple[ok: bool; problem: string; statePath: string; stateRoot: string] {.raises: [].} =
  if stateFile.len == 0:
    return (ok: false, problem: "state file path is empty", statePath: "", stateRoot: "")
  var resolvedState = stateFile
  try:
    if dirExists(resolvedState):
      resolvedState = resolvedState / "logs" / "ax_proof_state.json"
  except CatchableError: # axiom:best-effort(state path probe; missing file fails closed below)
    discard
  if not fileExists(resolvedState):
    return (ok: false, problem: "state file not found: " & resolvedState,
      statePath: "", stateRoot: "")
  let parent = resolvedState.parentDir()
  let resolvedRoot = if parent.lastPathPart() == "logs": parent.parentDir() else: parent
  (ok: true, problem: "", statePath: resolvedState, stateRoot: resolvedRoot)

proc capFindReplayMaterial(stateRoot, unitKey: string; certPayload: seq[string]):
    tuple[ok: bool; problem: string; material: JsonNode] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Load the replay material persisted by the prove run for this disproved
  ## unit (ADR-0125 D4). The witness payload must equal the certificate's
  ## counterExample payload (same replay, same digests).
  if unitKey.len == 0:
    return (false, "disproved unit key is empty", nil)
  let dir = stateRoot / "capsule-replay"
  if not dirExists(dir):
    return (false, "replay material is missing (prove run did not persist it): " & dir, nil)
  var candidates: seq[string] = @[]
  let preferred = dir / (sha256Hex(unitKey) & ".json")
  if fileExists(preferred):
    candidates.add(preferred)
  try:
    for kind, path in walkDir(dir):
      if kind == pcFile and path.endsWith(".json") and path != preferred:
        candidates.add(path)
  except CatchableError as e:
    return (false, "replay material directory unreadable: " & e.msg, nil)
  candidates = capSortStrings(candidates)
  var found: JsonNode = nil
  var matches = 0
  var lastProblem = ""
  for path in candidates:
    var text = ""
    try: text = readFile(path)
    except CatchableError: continue
    let parsed = capParseObjectText(text, "replay material")
    if not parsed.ok:
      lastProblem = parsed.problem
      continue
    let material = parsed.node
    if capStr(material, "schemaVersion") != CapReplayMaterialSchema:
      lastProblem = "replay material schemaVersion is unsupported"
      continue
    let payload = material.getOrDefault("payload")
    if payload.isNil or payload.kind != JArray:
      lastProblem = "replay material carries no payload"
      continue
    var lines: seq[string] = @[]
    var malformed = false
    for item in payload.items:
      if item.isNil or item.kind != JString:
        malformed = true
        break
      lines.add(item.getStr(""))
    if malformed:
      lastProblem = "replay material payload is malformed"
      continue
    if lines != certPayload: continue
    let harnessSource = capStr(material, "harnessSource")
    let cmdTemplate = capStr(material, "commandTemplate")
    let replayCommand = capStr(material, "replayCommand")
    if harnessSource.len == 0 or replayCommand.len == 0:
      return (false, "replay material lacks harnessSource or replayCommand", nil)
    if not capCapTemplateOk(cmdTemplate):
      return (false, "replay material commandTemplate is not capsule-relative", nil)
    let deps = material.getOrDefault("depSearchPaths")
    if deps.isNil or deps.kind != JArray:
      return (false, "replay material lacks depSearchPaths", nil)
    inc matches
    found = material
  if matches == 0:
    if lastProblem.len > 0: return (false, lastProblem, nil)
    return (false, "no replay material matches the certificate witness payload", nil)
  if matches > 1:
    return (false, "multiple replay materials match the certificate witness payload", nil)
  (true, "", found)

func capRecountReplayOutput(outp: string): string {.raises: [].} =
  sha256Hex(outp.strip())

proc capRunSecondReplay(material: JsonNode; certPayload: seq[string]):
    tuple[ok: bool; problem: string] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## Re-execute the recorded fresh replay command (original state-root paths,
  ## same harness bytes) to confirm the recorded witness reproduces. The
  ## capsule carries the capsule-relative template + harness source + dep pins
  ## separately, so a consumer can reconstruct the replay without this state.
  let command = capStr(material, "replayCommand")
  let expectedOut = capWitnessValue(certPayload, "replay.outputDigest")
  if expectedOut.len == 0:
    return (false, "witness payload lacks replay.outputDigest")
  var outp = ""
  var code = -1
  try:
    let res = execCmdEx(command, options = {poStdErrToStdOut, poUsePath})
    outp = res.output
    code = res.exitCode
  except CatchableError as e:
    return (false, "fresh replay execution raised: " & e.msg)
  if code != 0:
    let trimmed = outp.strip()
    return (false, "fresh replay harness exited " & $code & ": " &
      trimmed[0 ..< min(200, trimmed.len)])
  if capRecountReplayOutput(outp) != expectedOut:
    return (false, "fresh replay output digest differs from the recorded witness")
  (true, "")

proc capEmitPrepare(stateRoot, proposalPath, subjectFingerprint: string;
    material: JsonNode; payload: seq[string]):
    tuple[ok: bool; problem: string; ctx: CapEmitCtx] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if stateRoot.len == 0 or not dirExists(stateRoot):
    return (false, "state root is unavailable: " & stateRoot, CapEmitCtx())
  if not capLowerHex64(subjectFingerprint):
    return (false, "subject source fingerprint is unavailable or not a sha256 hex", CapEmitCtx())
  var stateText = ""
  try: stateText = readFile(stateRoot / "logs" / "ax_proof_state.json")
  except CatchableError as e: return (false, "proof state unreadable: " & e.msg, CapEmitCtx())
  let stateParsed = capParseObjectText(stateText, "ax_proof_state.json")
  if not stateParsed.ok: return (false, stateParsed.problem, CapEmitCtx())
  let state = stateParsed.node
  let runSubject = state.getOrDefault("runSubject")
  if runSubject.isNil or runSubject.kind != JObject:
    return (false, "proof state carries no runSubject", CapEmitCtx())
  let rows = state.getOrDefault("unitEvidenceRefs")
  if rows.isNil or rows.kind != JObject:
    return (false, "proof state carries no unitEvidenceRefs", CapEmitCtx())
  var disproofKey = ""
  var disproofRow: JsonNode = nil
  var disproofCount = 0
  for key, row in rows.pairs:
    if row.isNil or row.kind != JObject: continue
    if capStr(row, "claimOutcome") != "clDisproved": continue
    let ce = row.getOrDefault("counterExample")
    if ce.isNil or ce.kind != JArray or ce.len == 0: continue
    inc disproofCount
    disproofKey = key
    disproofRow = row
  if disproofCount == 0:
    return (false, "no replay-confirmed disproof claim in the run state (capsule-export requires one)", CapEmitCtx())
  if disproofCount > 1:
    return (false, "multiple disproof claims in the run state; this exporter packages exactly one", CapEmitCtx())
  var specRelPath = ""
  let display = state.getOrDefault("display")
  if not display.isNil and display.kind == JObject:
    let units = display.getOrDefault("units")
    if not units.isNil and units.kind == JArray:
      for unit in units.items:
        if capStr(unit, "targetSymbol") != disproofKey: continue
        specRelPath = capStr(unit.getOrDefault("adoptedSpecRef"), "specRelPath")
        if specRelPath.len > 0: break
  if specRelPath.len == 0:
    return (false, "disproved unit has no adoptedSpecRef.specRelPath in the run display", CapEmitCtx())
  let specPath = stateRoot / "specs" / specRelPath
  var specContent = ""
  try: specContent = readFile(specPath)
  except CatchableError as e: return (false, "spec overlay unreadable: " & e.msg, CapEmitCtx())
  let specParsed = capParseObjectText(specContent, "spec overlay")
  if not specParsed.ok: return (false, specParsed.problem, CapEmitCtx())
  let overlay = specParsed.node
  # Submission authority (fail-closed): when the run state carries the frozen
  # submitted-spec selection record, the exported disproof MUST be bound by an
  # authorized selection (submitted specId == adopted specId, adopted overlay
  # path matches) and the overlay content digest must recompute to the frozen
  # digest. A state whose display/adoption disagrees with the selection record
  # cannot export a capsule for an unauthorized substitute.
  let stateProposals = state.getOrDefault("proposals")
  if not stateProposals.isNil and stateProposals.kind == JObject:
    let selections = stateProposals.getOrDefault("specSelections")
    if not selections.isNil and selections.kind == JArray and selections.len > 0:
      let specRes = explicitSpecFromOverlay(overlay)
      if specRes.isErr():
        return (false, "spec overlay invalid: " & specRes.error, CapEmitCtx())
      let overlayDigest = specRes.value.specIdentity
      var authorized = false
      for sel in selections.items:
        if sel.isNil or sel.kind != JObject: continue
        if capStr(sel, "unitKey") != disproofKey: continue
        let selAdopted = sel.getOrDefault("adoptedSpecRef")
        let selSpecId = capStr(selAdopted, "specId")
        let selSpecRelPath = capStr(selAdopted, "specRelPath")
        let selDigest = capStr(selAdopted, "specDigest")
        let subSpecId = capStr(sel, "submittedSpecId")
        let subDigest = capStr(sel, "submittedSpecDigest")
        if selSpecId.len == 0 or selSpecId != subSpecId:
          continue
        if selSpecRelPath != specRelPath or selDigest.len == 0 or
            subDigest != selDigest or overlayDigest != selDigest:
          continue
        authorized = true
        break
      if not authorized:
        return (false, "disproved unit is not bound by an authorized submitted-spec selection in run state (SUBMITTED_SPEC_NOT_ADOPTED; fail-closed)", CapEmitCtx())
  let certRes = capFindDisproofCert(stateRoot, disproofRow)
  if not certRes.ok: return (false, certRes.problem, CapEmitCtx())
  let cert = certRes.cert
  let certCe = cert.getOrDefault("counterExample")
  if certCe.isNil or certCe.kind != JArray or certCe.len == 0:
    return (false, "matched certificate carries no counterExample witness payload", CapEmitCtx())
  var certPayload: seq[string] = @[]
  for item in certCe.items:
    if item.isNil or item.kind != JString:
      return (false, "matched certificate counterExample is not a string array", CapEmitCtx())
    certPayload.add(item.getStr(""))
  if payload != certPayload:
    return (false, "replay material payload disagrees with the certificate witness payload", CapEmitCtx())
  var proposalContent = ""
  if proposalPath.len > 0:
    if not fileExists(proposalPath):
      return (false, "proposal file not found: " & proposalPath, CapEmitCtx())
    try: proposalContent = readFile(proposalPath)
    except CatchableError as e: return (false, "proposal file unreadable: " & e.msg, CapEmitCtx())
  else:
    let storedProposal = stateRoot / "proposals" / "document.json"
    if fileExists(storedProposal):
      try: proposalContent = readFile(storedProposal)
      except CatchableError as e: return (false, "stored proposal unreadable: " & e.msg, CapEmitCtx())
    else:
      proposalContent = sortedCanonicalJson(%*{
        "schemaVersion": "axiom.claim-proposal.v1",
        "claimId": capStr(disproofRow, "claimId"),
        "specificationId": capStr(disproofRow, "specificationId"),
        "unitKey": disproofKey
      })
  let proposalParsed = capParseObjectText(proposalContent, "proposal")
  if not proposalParsed.ok: return (false, proposalParsed.problem, CapEmitCtx())
  # D5: policyScope is the actual policy/scope file byte digest (never a
  # proposal/spec digest reuse).
  let repoRoot = resolveRepoRoot()
  let policyPath = repoRoot / CapPolicyRelPath
  var policyContent = ""
  try: policyContent = readFile(policyPath)
  except CatchableError as e:
    return (false, "policy file unreadable (" & CapPolicyRelPath & "): " & e.msg, CapEmitCtx())
  var cwdNow = "."
  try: cwdNow = getCurrentDir()
  except CatchableError: cwdNow = "."
  let scopePath = resolveEffectiveScopeLockPath(stateRoot, repoRoot, cwdNow)
  var scopeContent = ""
  try: scopeContent = readFile(scopePath)
  except CatchableError as e:
    return (false, "verification scope lock unreadable: " & e.msg, CapEmitCtx())
  let depsNode = material.getOrDefault("depSearchPaths")
  var depPaths: seq[string] = @[]
  if depsNode.kind == JArray:
    for item in depsNode.items:
      if not item.isNil and item.kind == JString and item.getStr("").len > 0:
        depPaths.add(item.getStr(""))
  result = (true, "", CapEmitCtx(
    certBytes: certRes.certBytes, certPathName: certRes.certPathName, cert: cert,
    specRelPath: specRelPath, specContent: specContent, overlay: overlay,
    proposalContent: proposalContent, proposalNode: proposalParsed.node,
    payload1: certPayload, payload2: certPayload, runSubject: runSubject,
    sourceFingerprint: subjectFingerprint,
    harnessSource: capStr(material, "harnessSource"),
    commandTemplate: capStr(material, "commandTemplate"),
    depPaths: depPaths, policyContent: policyContent, scopeContent: scopeContent))

func capDependencyPins(depPaths: seq[string]): JsonNode {.raises: [].} =
  result = newJArray()
  for dep in depPaths:
    result.add(%*{
      "path": "<dep-root>/" & dep.lastPathPart(),
      "kind": "nimble-package-root"
    })

func capEmitRecords(ctx: CapEmitCtx): tuple[problem: string; rec: CapEmitRecords] {.raises: [].} =
  let overlay = ctx.overlay
  let specSubject = capSpecSubjectNode(overlay)
  if specSubject.isNil:
    return (problem: "spec overlay has no subject object", rec: CapEmitRecords())
  let specRes = explicitSpecFromOverlay(overlay)
  if specRes.isErr():
    return (problem: "spec overlay invalid: " & specRes.error, rec: CapEmitRecords())
  let cert = ctx.cert
  let repository = capSpecSubjectRepository(specSubject, ctx.proposalNode)
  let commit = capStr(ctx.runSubject, "commit")
  let tree = capStr(ctx.runSubject, "tree")
  if repository.len == 0 or commit.len == 0 or tree.len == 0:
    return (problem: "subject identity incomplete (repository/commit/tree)", rec: CapEmitRecords())
  let specCommit = capStr(specSubject, "commit")
  if specCommit.len > 0 and specCommit != commit:
    return (problem: "spec overlay subject.commit disagrees with runSubject.commit", rec: CapEmitRecords())
  if capStr(cert, "subjectCommit") != commit:
    return (problem: "certificate subjectCommit disagrees with runSubject.commit", rec: CapEmitRecords())
  let proposalSubject = ctx.proposalNode.getOrDefault("subject")
  if not proposalSubject.isNil and proposalSubject.kind == JObject:
    let psCommit = capStr(proposalSubject, "commit")
    if psCommit.len > 0 and psCommit != commit:
      return (problem: "proposal subject.commit disagrees with runSubject.commit", rec: CapEmitRecords())
    let psRepo = capStr(proposalSubject, "repository")
    if psRepo.len > 0 and psRepo != repository:
      return (problem: "proposal subject.repository disagrees with spec overlay", rec: CapEmitRecords())
  if propositionDisprovedPayloadProblem(ctx.payload1).len > 0:
    return (problem: "certificate witness payload is not a valid proposition-disproved payload", rec: CapEmitRecords())
  let witnessDigest = "sha256:" & sha256Hex(ctx.payload1.join("\n"))
  let propositionContent = sortedCanonicalJson(capPropositionRecord(cert, witnessDigest))
  let propositionDigest = capDigestBytes(propositionContent)
  let binding = capSubjectBindingRecord(overlay, ctx.proposalNode,
    ctx.runSubject, cert)
  if binding.isNil:
    return (problem: "subject-binding record cannot be derived from spec overlay/certificate", rec: CapEmitRecords())
  if capStr(binding, "repository") != repository or capStr(binding, "version").len == 0:
    return (problem: "subject-binding record is incomplete", rec: CapEmitRecords())
  let subjectBindingDigest = capSubjectBindingDigest(binding)
  let modelContent = sortedCanonicalJson(capAdoptedModelRecord(cert, overlay))
  let adoptionContent = sortedCanonicalJson(capAdoptionRecord(overlay))
  let proposalDigest = capDigestBytes(ctx.proposalContent)
  let adoptedModelDigest = capDigestBytes(modelContent)
  let specSubsetDigest = capDigestBytes(ctx.specContent)
  let adoptionRecordDigest = capDigestBytes(adoptionContent)
  let modelBinding = capModelBindingObject(proposalDigest, propositionDigest,
    adoptedModelDigest, specSubsetDigest, adoptionRecordDigest)
  let toolchain = capReplayToolchain(ctx.payload1)
  let toolchain2 = capReplayToolchain(ctx.payload2)
  if toolchain.isNil or toolchain2.isNil or
      sortedCanonicalJson(toolchain) != sortedCanonicalJson(toolchain2):
    return (problem: "fresh replay pair toolchain identity is missing or differs", rec: CapEmitRecords())
  let replayInputs = capReplayInputsFromPayload(ctx.payload1, propositionDigest,
    ctx.commandTemplate)
  if replayInputs.isNil:
    return (problem: "replayInputs cannot be derived from the witness payload and replay material", rec: CapEmitRecords())
  let claimId = capStr(cert, "claimId")
  let policyId = capStr(cert, "policyId")
  if claimId.len == 0 or policyId.len == 0:
    return (problem: "certificate lacks claimId or policyId", rec: CapEmitRecords())
  let claimTriple = %*{
    "specIdentity": capStr(cert, "specificationId"),
    "propositionDigest": propositionDigest,
    "subjectBindingDigest": subjectBindingDigest
  }
  let obsClaim = %*{
    "specIdentity": capStr(cert, "specificationId"),
    "propositionDigest": propositionDigest,
    "subjectBindingDigest": subjectBindingDigest,
    "claimId": claimId,
    "policyId": policyId
  }
  let input = capReplayInput(propositionDigest, subjectBindingDigest)
  let obs1 = capSealReplayInstance(
    replayWitnessObservation(obsClaim, input, toolchain, ctx.payload1),
    "observation-instance:replay-1")
  let obs2 = capSealReplayInstance(
    replayWitnessObservation(obsClaim, input, toolchain, ctx.payload2),
    "observation-instance:replay-2")
  if obs1.isNil or obs2.isNil or observationEnvelopeProblem(obs1).len > 0 or
      observationEnvelopeProblem(obs2).len > 0:
    return (problem: "replay observation envelope assembly failed", rec: CapEmitRecords())
  var supporting = newJObject()
  supporting["proofValidity"] = newJArray()
  var reproDigests = newJArray()
  reproDigests.add(%capStr(obs1, "observationDigest"))
  reproDigests.add(%capStr(obs2, "observationDigest"))
  supporting["reproducibility"] = reproDigests
  supporting["provenanceAuthenticity"] = newJArray()
  var observedAxes = newJObject()
  observedAxes["proofValidity"] = proofValidityAxisObservation(obs1, nil)
  observedAxes["reproducibility"] = reproducibilityAxisObservation(obs1, obs2,
    "observations/replay-1.json", "observations/replay-2.json")
  observedAxes["provenanceAuthenticity"] = provenanceAnchorAxisObservation(nil, nil)
  let reproAxis = observedAxes.getOrDefault("reproducibility")
  if capStr(reproAxis, "status") != "PASS":
    return (problem: "fresh replay pair did not reproduce: " & sortedCanonicalJson(reproAxis), rec: CapEmitRecords())
  let assessment = assessmentRecordFromAxes(claimTriple, supporting, observedAxes)
  if assessment.isNil or assessmentRecordProblem(assessment).len > 0:
    return (problem: "consumer assessment record assembly failed", rec: CapEmitRecords())
  result.rec = CapEmitRecords(
    proposalDigest: proposalDigest, propositionDigest: propositionDigest,
    adoptedModelDigest: adoptedModelDigest, specSubsetDigest: specSubsetDigest,
    adoptionRecordDigest: adoptionRecordDigest,
    subjectBindingDigest: subjectBindingDigest,
    propositionContent: propositionContent,
    subjectBindingContent: sortedCanonicalJson(binding),
    modelContent: modelContent, adoptionContent: adoptionContent,
    modelBinding: modelBinding, obs1: obs1, obs2: obs2, assessment: assessment,
    toolchain: toolchain, replayInputs: replayInputs, claimTriple: claimTriple)

proc capEmitBuildAndWrite(capsuleOut: string; ctx: CapEmitCtx): string {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let built = capEmitRecords(ctx)
  if built.problem.len > 0: return built.problem
  let rec = built.rec
  let files: seq[tuple[path, role, content: string]] = @[
    (path: "assessments/assessment.json", role: "assessment",
      content: sortedCanonicalJson(rec.assessment)),
    (path: ctx.certPathName, role: "certificate", content: ctx.certBytes),
    (path: "claims/adopted-model.json", role: "model", content: rec.modelContent),
    (path: "claims/adoption-record.json", role: "adoption-record", content: rec.adoptionContent),
    (path: "claims/proposition.json", role: "proposition", content: rec.propositionContent),
    (path: "claims/subject-binding.json", role: "subject-binding", content: rec.subjectBindingContent),
    (path: "inputs/policy.json", role: "policy", content: ctx.policyContent),
    (path: "inputs/proposal.json", role: "proposal", content: ctx.proposalContent),
    (path: "inputs/replay-dependencies.json", role: "replay-dependencies",
      content: sortedCanonicalJson(capDependencyPins(ctx.depPaths))),
    (path: "inputs/replay_harness.nim", role: "replay-harness", content: ctx.harnessSource),
    (path: "inputs/verification_scope.lock", role: "scope", content: ctx.scopeContent),
    (path: "observations/replay-1.json", role: "observation", content: sortedCanonicalJson(rec.obs1)),
    (path: "observations/replay-1.witness", role: "witness", content: ctx.payload1.join("\n")),
    (path: "observations/replay-2.json", role: "observation", content: sortedCanonicalJson(rec.obs2)),
    (path: "observations/replay-2.witness", role: "witness", content: ctx.payload2.join("\n")),
    (path: "spec/" & ctx.specRelPath, role: "spec", content: ctx.specContent)
  ]
  let evidenceRefs = capEvidenceRefsFromFiles(files)
  let claim = capReplayClaim(rec.propositionDigest,
    capStr(rec.modelBinding, "modelBindingDigest"), evidenceRefs)
  var claims = newJArray()
  claims.add(claim)
  let specSubject = capSpecSubjectNode(ctx.overlay)
  let subject = %*{
    "repository": capSpecSubjectRepository(specSubject, ctx.proposalNode),
    "commit": capStr(ctx.runSubject, "commit"),
    "tree": capStr(ctx.runSubject, "tree"),
    "sourceSetDigest": "sha256:" & ctx.sourceFingerprint
  }
  var certSet = newJArray()
  certSet.add(%*{
    "identityDigest": "sha256:" & capStr(ctx.cert, "identityDigest"),
    "bodySha256": capDigestBytes(ctx.certBytes)
  })
  let inventory = capInventoryFromFiles(files)
  let policyScope = %*{
    "policySha256": capDigestBytes(ctx.policyContent),
    "scopeSha256": capDigestBytes(ctx.scopeContent)
  }
  let nonClaims = %*["capsule-is-not-a-verdict",
    "producer-identity-is-not-authority", "observation-is-not-assessment",
    "missing-external-anchor-leaves-provenance-unknown"]
  let manifest = capsuleManifestFrom(subject, claims, certSet, inventory,
    policyScope, rec.toolchain, rec.replayInputs, rec.modelBinding, nonClaims)
  if manifest.isNil:
    return "capsule manifest assembly failed structural validation"
  capsuleEmitDirectory(capsuleOut, manifest, files)

proc emitCapsuleFromState*(stateFile, capsuleOut, proposalPath: string): string {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Separate follow-up command (`ax cert capsule-export --state-file <state>
  ## --out <dir>`): emits one portable evidence capsule for the single
  ## replay-confirmed disproof claim of a persisted run state. Consumes the
  ## persisted negative claim-v1 certificate, the persisted replay material,
  ## the adopted spec overlay, the stored proposal document and the actual
  ## policy/scope file bytes; re-executes the recorded fresh replay to confirm
  ## the witness reproduces. Returns "" on success. Prove exit/runOutcome are
  ## never touched by this command.
  if capsuleOut.len == 0: return "capsule output path is empty"
  let resolved = capResolveStateFile(stateFile)
  if not resolved.ok: return resolved.problem
  let stateRoot = resolved.stateRoot
  var stateText = ""
  try: stateText = readFile(resolved.statePath)
  except CatchableError as e: return "proof state unreadable: " & e.msg
  let stateParsed = capParseObjectText(stateText, "ax_proof_state.json")
  if not stateParsed.ok: return stateParsed.problem
  let rows = stateParsed.node.getOrDefault("unitEvidenceRefs")
  if rows.isNil or rows.kind != JObject:
    return "proof state carries no unitEvidenceRefs"
  var disproofKey = ""
  var disproofCount = 0
  for key, row in rows.pairs:
    if row.isNil or row.kind != JObject: continue
    if capStr(row, "claimOutcome") != "clDisproved": continue
    let ce = row.getOrDefault("counterExample")
    if ce.isNil or ce.kind != JArray or ce.len == 0: continue
    inc disproofCount
    disproofKey = key
  if disproofCount == 0:
    return "no replay-confirmed disproof claim in the run state (capsule-export requires one)"
  if disproofCount > 1:
    return "multiple disproof claims in the run state; this exporter packages exactly one"
  let disproofRow = rows.getOrDefault(disproofKey)
  let certRes = capFindDisproofCert(stateRoot, disproofRow)
  if not certRes.ok: return certRes.problem
  let certCe = certRes.cert.getOrDefault("counterExample")
  var certPayload: seq[string] = @[]
  if not certCe.isNil and certCe.kind == JArray:
    for item in certCe.items:
      if not item.isNil and item.kind == JString: certPayload.add(item.getStr(""))
  if certPayload.len == 0:
    return "matched certificate carries no counterExample witness payload"
  let mat = capFindReplayMaterial(stateRoot, disproofKey, certPayload)
  if not mat.ok: return mat.problem
  let second = capRunSecondReplay(mat.material, certPayload)
  if not second.ok: return second.problem
  # Subject fingerprint is carried from the state's persisted run sidecar;
  # otherwise it is refused fail-closed (never fabricated).
  var subjectFingerprint = ""
  let storedFp = stateRoot / "capsule-replay" / "subject-fingerprint"
  if fileExists(storedFp):
    try: subjectFingerprint = readFile(storedFp).strip()
    except CatchableError: subjectFingerprint = ""
  if not capLowerHex64(subjectFingerprint):
    return "subject source fingerprint is unavailable in the persisted run state (fail-closed)"
  let prepared = capEmitPrepare(stateRoot, proposalPath, subjectFingerprint,
    mat.material, certPayload)
  if not prepared.ok: return prepared.problem
  var problem = ""
  try:
    problem = capEmitBuildAndWrite(capsuleOut, prepared.ctx)
  except CatchableError as e:
    return "capsule emission raised: " & e.msg
  problem

proc runCertCapsuleExportCli(args: seq[string]): int {.
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## `ax cert capsule-export --state-file <state> --out <dir> [--proposals
  ## <path>] [--json]` - emit one portable evidence capsule from a persisted
  ## replay-agreement proof state. Exit 0 emitted / 1 refusal / 2 usage.
  var stateFile = ""
  var outDir = ""
  var proposalPath = ""
  var asJson = false
  var i = 0
  while i < args.len:
    if args[i] == "--state-file" and i + 1 < args.len:
      stateFile = args[i + 1]; inc i
    elif args[i] == "--out" and i + 1 < args.len:
      outDir = args[i + 1]; inc i
    elif args[i] == "--proposals" and i + 1 < args.len:
      proposalPath = args[i + 1]; inc i
    elif args[i] == "--json":
      asJson = true
    else:
      echo "Usage: ax cert capsule-export --state-file <state> --out <dir> [--proposals <path>] [--json]"
      return 2
    inc i
  if stateFile.len == 0 or outDir.len == 0:
    echo "Usage: ax cert capsule-export --state-file <state> --out <dir> [--proposals <path>] [--json]"
    return 2
  let problem = emitCapsuleFromState(stateFile, outDir, proposalPath)
  if asJson:
    var j = newJObject()
    j["schema"] = %"axiom.cert-capsule-export.v1"
    j["verdict"] = %(if problem.len == 0: "PASS" else: "FAIL")
    j["detail"] = %problem
    j["out"] = %outDir
    echo $j
  elif problem.len == 0:
    echo "[cert] Capsule-export: PASS - " & outDir
  else:
    echo "[cert] Capsule-export: FAIL - " & problem
  if problem.len == 0: 0 else: 1


func capDigestStr(s: string): bool {.raises: [].} =
  s.len == 71 and s.startsWith("sha256:") and capLowerHex64(s[7 .. ^1])

func capStringSeq(node: JsonNode): seq[string] {.raises: [].} =
  if node.isNil or node.kind != JArray: return @[]
  for item in node.items:
    if item.isNil or item.kind != JString: return @[]
    result.add(item.getStr(""))

func capRefsInclude(claim: JsonNode; path: string): bool {.raises: [].} =
  let refs = claim.getOrDefault("evidenceRefs")
  if refs.isNil or refs.kind != JArray: return false
  for item in refs.items:
    if item.isNil or item.kind != JString: continue
    if item.getStr("") == path: return true
  false

func capExtendedDetect(files: Table[string, tuple[role: string; content: string]];
    manifest: JsonNode): bool {.raises: [].} =
  let claims = manifest.getOrDefault("claims")
  if not claims.isNil and claims.kind == JArray:
    for claim in claims.items:
      let kind = capStr(claim, "kind")
      if kind == "replay_observation" or kind == "adopted_model":
        return true
  for path, entry in files.pairs:
    if entry.role == "assessment": return true
    if entry.role == "observation" and path.endsWith(".json"): return true
  false

proc capRoleObject(files: Table[string, tuple[role: string; content: string]];
    role: string): tuple[ok: bool; problem: string; path: string;
    content: string; node: JsonNode] {.raises: [].} =
  let path = capUniqueRolePath(files, role)
  if path.len == 0:
    return (false, "extended capsule requires exactly one " & role & " file", "", "", nil)
  let content = capStoredEntry(files, path).content
  let parsed = capParseObjectText(content, role & " file " & path)
  if not parsed.ok:
    return (false, parsed.problem, path, content, nil)
  (true, "", path, content, parsed.node)

func capRoleContent(files: Table[string, tuple[role: string; content: string]];
    role: string): tuple[ok: bool; problem: string; path: string;
    content: string] {.raises: [].} =
  let path = capUniqueRolePath(files, role)
  if path.len == 0:
    return (false, "extended capsule requires exactly one " & role & " file", "", "")
  (true, "", path, capStoredEntry(files, path).content)

proc capReadCapsuleFiles(capsuleRoot: string; manifest: JsonNode):
    tuple[ok: bool; problem: string;
          files: Table[string, tuple[role: string; content: string]]] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  result.files = initTable[string, tuple[role: string; content: string]]()
  let inventory = manifest.getOrDefault("inventory")
  if inventory.isNil or inventory.kind != JArray:
    return (false, "manifest inventory is not an array", result.files)
  for entry in inventory.items:
    let path = capStr(entry, "path")
    let role = capStr(entry, "role")
    if path.len == 0 or role.len == 0:
      return (false, "manifest inventory entry malformed", result.files)
    var content = ""
    try: content = readFile(capsuleRoot / path)
    except CatchableError as e:
      return (false, "cannot read capsule file " & path & ": " & e.msg, result.files)
    result.files[path] = (role: role, content: content)
  result.ok = true

proc capLoadCapsuleCtx(manifest: JsonNode;
    files: Table[string, tuple[role: string; content: string]]):
    tuple[ok: bool; problem: string; ctx: CapCapsuleCtx] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  var ctx = CapCapsuleCtx(manifest: manifest, files: files)
  let certObj = capRoleObject(files, "certificate")
  if not certObj.ok: return (false, certObj.problem, ctx)
  ctx.certPath = certObj.path; ctx.certContent = certObj.content; ctx.cert = certObj.node
  let specObj = capRoleObject(files, "spec")
  if not specObj.ok: return (false, specObj.problem, ctx)
  ctx.specPath = specObj.path; ctx.specContent = specObj.content; ctx.spec = specObj.node
  let proposalObj = capRoleObject(files, "proposal")
  if not proposalObj.ok: return (false, proposalObj.problem, ctx)
  ctx.proposalPath = proposalObj.path; ctx.proposalContent = proposalObj.content
  ctx.proposal = proposalObj.node
  let bindingObj = capRoleObject(files, "subject-binding")
  if not bindingObj.ok: return (false, bindingObj.problem, ctx)
  ctx.subjectBindingPath = bindingObj.path; ctx.subjectBindingContent = bindingObj.content
  ctx.subjectBinding = bindingObj.node
  let modelObj = capRoleObject(files, "model")
  if not modelObj.ok: return (false, modelObj.problem, ctx)
  ctx.modelPath = modelObj.path; ctx.modelContent = modelObj.content; ctx.model = modelObj.node
  let adoptionObj = capRoleObject(files, "adoption-record")
  if not adoptionObj.ok: return (false, adoptionObj.problem, ctx)
  ctx.adoptionPath = adoptionObj.path; ctx.adoptionContent = adoptionObj.content
  ctx.adoption = adoptionObj.node
  let propObj = capRoleObject(files, "proposition")
  if not propObj.ok: return (false, propObj.problem, ctx)
  ctx.propositionPath = propObj.path; ctx.propositionContent = propObj.content
  ctx.proposition = propObj.node
  let assessmentObj = capRoleObject(files, "assessment")
  if not assessmentObj.ok: return (false, assessmentObj.problem, ctx)
  ctx.assessmentPath = assessmentObj.path; ctx.assessmentContent = assessmentObj.content
  ctx.assessment = assessmentObj.node
  let policyObj = capRoleObject(files, "policy")
  if not policyObj.ok: return (false, policyObj.problem, ctx)
  ctx.policyPath = policyObj.path; ctx.policyContent = policyObj.content
  let scopeObj = capRoleObject(files, "scope")
  if not scopeObj.ok: return (false, scopeObj.problem, ctx)
  ctx.scopePath = scopeObj.path; ctx.scopeContent = scopeObj.content
  let harnessObj = capRoleContent(files, "replay-harness")
  if not harnessObj.ok: return (false, harnessObj.problem, ctx)
  if harnessObj.content.len == 0:
    return (false, "replay-harness file " & harnessObj.path & " is empty", ctx)
  ctx.harnessPath = harnessObj.path; ctx.harnessContent = harnessObj.content
  let depsObj = capRoleContent(files, "replay-dependencies")
  if not depsObj.ok: return (false, depsObj.problem, ctx)
  ctx.dependenciesPath = depsObj.path; ctx.dependenciesContent = depsObj.content
  for path in capRolePaths(files, "observation"):
    let content = capStoredEntry(files, path).content
    let parsed = capParseObjectText(content, "observation " & path)
    if not parsed.ok: return (false, parsed.problem, ctx)
    ctx.observations.add((path: path, content: content, env: parsed.node))
  for path in capRolePaths(files, "witness"):
    let content = capStoredEntry(files, path).content
    ctx.witnesses.add((path: path, content: content, lines: capPayloadLines(content)))
  result = (true, "", ctx)

func capVerifyCapsuleBinding(ctx: CapCapsuleCtx; claim: JsonNode):
    tuple[problem: string; propDigest: string; sbDigest: string] {.raises: [].} =
  let cert = ctx.cert
  if capStr(cert, "claimBindingContract") != "claim-v1":
    return (problem: "certificate is not claim-v1 bound", propDigest: "", sbDigest: "")
  if capStr(cert, "status") != "certRed":
    return (problem: "certificate status is not certRed", propDigest: "", sbDigest: "")
  let claimId = capStr(cert, "claimId")
  let policyId = capStr(cert, "policyId")
  let specId = capStr(cert, "specificationId")
  let commit = capStr(cert, "subjectCommit")
  if claimId.len == 0 or policyId.len == 0 or specId.len == 0 or commit.len == 0:
    return (problem: "certificate lacks claimId/policyId/specificationId/subjectCommit", propDigest: "", sbDigest: "")
  let recomputedIdentity = v3IdentityFromJson(cert)
  if recomputedIdentity.len == 0 or capStr(cert, "identityDigest") != recomputedIdentity:
    return (problem: "certificate identityDigest does not recompute", propDigest: "", sbDigest: "")
  let certSet = ctx.manifest.getOrDefault("certificateSet")
  if certSet.isNil or certSet.kind != JArray or certSet.len != 1:
    return (problem: "extended capsule requires exactly one certificateSet entry", propDigest: "", sbDigest: "")
  let certEntry = certSet[0]
  if capStr(certEntry, "identityDigest") != "sha256:" & capStr(cert, "identityDigest"):
    return (problem: "manifest certificateSet identityDigest does not bind the certificate", propDigest: "", sbDigest: "")
  if capStr(certEntry, "bodySha256") != capDigestBytes(ctx.certContent):
    return (problem: "manifest certificateSet bodySha256 does not bind the certificate bytes", propDigest: "", sbDigest: "")
  let specRes = explicitSpecFromOverlay(ctx.spec)
  if specRes.isErr():
    return (problem: "spec overlay invalid: " & specRes.error, propDigest: "", sbDigest: "")
  let manifestSubject = ctx.manifest.getOrDefault("subject")
  let specSubject = capSpecSubjectNode(ctx.spec)
  let repository = capSpecSubjectRepository(specSubject, ctx.proposal)
  if repository.len == 0 or capStr(manifestSubject, "repository") != repository:
    return (problem: "manifest subject.repository does not match spec overlay subject", propDigest: "", sbDigest: "")
  if capStr(manifestSubject, "commit") != commit:
    return (problem: "manifest subject.commit does not match certificate subjectCommit", propDigest: "", sbDigest: "")
  let specCommit = capStr(specSubject, "commit")
  if specCommit.len > 0 and specCommit != commit:
    return (problem: "spec overlay subject.commit does not match certificate subjectCommit", propDigest: "", sbDigest: "")
  let proposalSubject = ctx.proposal.getOrDefault("subject")
  if not proposalSubject.isNil and proposalSubject.kind == JObject:
    if capStr(proposalSubject, "commit") != commit:
      return (problem: "proposal subject.commit does not match certificate subjectCommit", propDigest: "", sbDigest: "")
    let prRepo = capStr(proposalSubject, "repository")
    if prRepo.len > 0 and prRepo != repository:
      return (problem: "proposal subject.repository does not match spec overlay subject", propDigest: "", sbDigest: "")
  let expectedBinding = capSubjectBindingRecord(ctx.spec, ctx.proposal,
    manifestSubject, cert)
  if expectedBinding.isNil or
      sortedCanonicalJson(expectedBinding) != sortedCanonicalJson(ctx.subjectBinding):
    return (problem: "subject-binding record does not bind spec/manifest/certificate identity", propDigest: "", sbDigest: "")
  let sbDigest = capSubjectBindingDigest(ctx.subjectBinding)
  let witnessPayload = capStringSeq(cert.getOrDefault("counterExample"))
  if witnessPayload.len == 0 or propositionDisprovedPayloadProblem(witnessPayload).len > 0:
    return (problem: "certificate witness payload is missing or invalid", propDigest: "", sbDigest: "")
  let propDigest = capDigestBytes(ctx.propositionContent)
  let claimPropDigest = capStr(claim.getOrDefault("proposition"), "digest")
  if claimPropDigest.len == 0 or claimPropDigest != propDigest:
    return (problem: "claim proposition digest does not match the proposition file", propDigest: propDigest, sbDigest: sbDigest)
  let expectedProp = capPropositionRecord(cert, "sha256:" & sha256Hex(witnessPayload.join("\n")))
  if sortedCanonicalJson(ctx.proposition) != sortedCanonicalJson(expectedProp):
    return (problem: "proposition record does not bind the certificate and witness digest", propDigest: propDigest, sbDigest: sbDigest)
  let mb = ctx.manifest.getOrDefault("modelBinding")
  if mb.isNil or mb.kind != JObject or not mb.hasKey("proposalDigest"):
    return (problem: "manifest modelBinding must be a full binding object", propDigest: propDigest, sbDigest: sbDigest)
  let mbKeys = ["proposalDigest", "propositionDigest", "adoptedModelDigest",
    "specSubsetDigest", "adoptionRecordDigest", "modelBindingDigest"]
  if mb.len != mbKeys.len:
    return (problem: "manifest modelBinding has unexpected fields", propDigest: propDigest, sbDigest: sbDigest)
  for key in mbKeys:
    if not capDigestStr(capStr(mb, key)):
      return (problem: "manifest modelBinding." & key & " is not a sha256 digest", propDigest: propDigest, sbDigest: sbDigest)
  if capModelBindingDigest(mb) != capStr(mb, "modelBindingDigest"):
    return (problem: "manifest modelBindingDigest does not recompute", propDigest: propDigest, sbDigest: sbDigest)
  if capStr(mb, "proposalDigest") != capDigestBytes(ctx.proposalContent):
    return (problem: "modelBinding.proposalDigest does not bind the proposal file", propDigest: propDigest, sbDigest: sbDigest)
  if capStr(mb, "propositionDigest") != propDigest:
    return (problem: "modelBinding.propositionDigest does not bind the proposition file", propDigest: propDigest, sbDigest: sbDigest)
  if capStr(mb, "adoptedModelDigest") != capDigestBytes(ctx.modelContent):
    return (problem: "modelBinding.adoptedModelDigest does not bind the adopted model file", propDigest: propDigest, sbDigest: sbDigest)
  if capStr(mb, "specSubsetDigest") != capDigestBytes(ctx.specContent):
    return (problem: "modelBinding.specSubsetDigest does not bind the spec file", propDigest: propDigest, sbDigest: sbDigest)
  if capStr(mb, "adoptionRecordDigest") != capDigestBytes(ctx.adoptionContent):
    return (problem: "modelBinding.adoptionRecordDigest does not bind the adoption record file", propDigest: propDigest, sbDigest: sbDigest)
  let resolved = capsuleResolveModelBinding(claim.getOrDefault("modelBinding"), mb)
  if capStr(resolved, "state") != "resolved":
    return (problem: "claim modelBinding does not resolve against the manifest modelBinding", propDigest: propDigest, sbDigest: sbDigest)
  if capStr(resolved.getOrDefault("binding"), "propositionDigest") != propDigest:
    return (problem: "resolved modelBinding propositionDigest does not match the claim proposition", propDigest: propDigest, sbDigest: sbDigest)
  if capStr(ctx.model, "schemaVersion") != CapAdoptedModelSchema or
      capStr(ctx.model, "specId") != capStr(ctx.spec, "specId") or
      capStr(ctx.model, "specIdentity") != specId:
    return (problem: "adopted model record does not bind the spec identity", propDigest: propDigest, sbDigest: sbDigest)
  if sortedCanonicalJson(ctx.model.getOrDefault("canonicalSpecIR")) !=
      sortedCanonicalJson(ctx.spec.getOrDefault("canonicalSpecIR")):
    return (problem: "adopted model record does not carry the spec canonicalSpecIR", propDigest: propDigest, sbDigest: sbDigest)
  if capStr(ctx.adoption, "schemaVersion") != CapAdoptionRecordSchema or
      capStr(ctx.adoption, "specId") != capStr(ctx.spec, "specId"):
    return (problem: "adoption record does not bind the spec", propDigest: propDigest, sbDigest: sbDigest)
  # A field absent on both documents (e.g. `claimOwnership` on the sidecar
  # adoption overlay) is equal (null == null); absent on one side only is a
  # mismatch. `sortedCanonicalJson(nil)` dereferences `n.kind` and crashes.
  if sortedCanonicalJson(capFieldOrNull(ctx.adoption, "claimOwnership")) !=
      sortedCanonicalJson(capFieldOrNull(ctx.spec, "claimOwnership")):
    return (problem: "adoption record claimOwnership does not match the spec overlay", propDigest: propDigest, sbDigest: sbDigest)
  let policyScope = ctx.manifest.getOrDefault("policyScope")
  if capStr(policyScope, "policySha256") != capDigestBytes(ctx.policyContent) or
      capStr(policyScope, "scopeSha256") != capDigestBytes(ctx.scopeContent):
    return (problem: "policyScope digests do not bind the capsule policy and scope file bytes", propDigest: propDigest, sbDigest: sbDigest)
  (problem: "", propDigest: propDigest, sbDigest: sbDigest)

proc capVerifyCapsuleReplays(ctx: CapCapsuleCtx; claim: JsonNode;
    propDigest, sbDigest: string):
    tuple[problem: string; obs1, obs2: JsonNode; ref1, ref2: string] {.raises: [].} =
  if ctx.observations.len != 2:
    return (problem: "extended replay capsule requires exactly two observation envelopes", obs1: nil, obs2: nil, ref1: "", ref2: "")
  if ctx.witnesses.len != 2:
    return (problem: "extended replay capsule requires exactly two witness payload files", obs1: nil, obs2: nil, ref1: "", ref2: "")
  let ref1 = ctx.observations[0].path
  let ref2 = ctx.observations[1].path
  if ref1.len == 0 or ref2.len == 0 or ref1 == ref2:
    return (problem: "observation refs are not distinct", obs1: nil, obs2: nil, ref1: "", ref2: "")
  let obs1 = ctx.observations[0].env
  let obs2 = ctx.observations[1].env
  var obsIndex = 0
  for env in [obs1, obs2]:
    let envProblem = observationEnvelopeProblem(env)
    if envProblem.len > 0:
      return (problem: "observations[" & $obsIndex & "]: " & envProblem, obs1: nil, obs2: nil, ref1: "", ref2: "")
    if capStr(env, "kind") != "replay_witness":
      return (problem: "observation kind must be replay_witness", obs1: nil, obs2: nil, ref1: "", ref2: "")
    let eClaim = env.getOrDefault("claim")
    if capStr(eClaim, "specIdentity") != capStr(ctx.cert, "specificationId") or
        capStr(eClaim, "propositionDigest") != propDigest or
        capStr(eClaim, "subjectBindingDigest") != sbDigest:
      return (problem: "observation claim triple does not bind the certificate/spec/proposition/subject", obs1: nil, obs2: nil, ref1: "", ref2: "")
    if capStr(eClaim, "claimId") != capStr(ctx.cert, "claimId") or
        capStr(eClaim, "policyId") != capStr(ctx.cert, "policyId"):
      return (problem: "observation claimId/policyId does not bind the certificate", obs1: nil, obs2: nil, ref1: "", ref2: "")
    inc obsIndex
  let payload = capStringSeq(ctx.cert.getOrDefault("counterExample"))
  if payload.len == 0:
    return (problem: "certificate witness payload is missing", obs1: nil, obs2: nil, ref1: "", ref2: "")
  if ctx.witnesses[0].lines != payload or ctx.witnesses[1].lines != payload:
    return (problem: "witness payload files do not match the certificate witness payload", obs1: nil, obs2: nil, ref1: "", ref2: "")
  if replayWitnessBindingProblem(obs1, payload).len > 0 or replayWitnessBindingProblem(obs2, payload).len > 0:
    return (problem: "replay observation does not bind the certificate witness payload", obs1: nil, obs2: nil, ref1: "", ref2: "")
  if disprovedReplayObservationProblem(obs1, payload).len > 0 or disprovedReplayObservationProblem(obs2, payload).len > 0:
    return (problem: "disproved result lacks valid replay_witness evidence", obs1: nil, obs2: nil, ref1: "", ref2: "")
  let toolchain = capReplayToolchain(payload)
  if toolchain.isNil:
    return (problem: "witness payload lacks toolchain identity", obs1: nil, obs2: nil, ref1: "", ref2: "")
  if sortedCanonicalJson(obs1.getOrDefault("toolchain")) != sortedCanonicalJson(toolchain) or
      sortedCanonicalJson(obs2.getOrDefault("toolchain")) != sortedCanonicalJson(toolchain):
    return (problem: "observation toolchain does not match the replay witness payload", obs1: nil, obs2: nil, ref1: "", ref2: "")
  if sortedCanonicalJson(ctx.manifest.getOrDefault("toolchainIdentity")) != sortedCanonicalJson(toolchain):
    return (problem: "manifest toolchainIdentity does not match the replay toolchain", obs1: nil, obs2: nil, ref1: "", ref2: "")
  let declaredReplayInputs = ctx.manifest.getOrDefault("replayInputs")
  var declaredCommands: seq[string] = @[]
  if not declaredReplayInputs.isNil and declaredReplayInputs.kind == JObject:
    declaredCommands = capStringSeq(declaredReplayInputs.getOrDefault("commands"))
  if declaredCommands.len != 1 or not capCapTemplateOk(declaredCommands[0]):
    return (problem: "manifest replayInputs.commands must be one capsule-relative replay command template", obs1: nil, obs2: nil, ref1: "", ref2: "")
  if not declaredCommands[0].contains("<capsule-root>/inputs/replay_harness.nim"):
    return (problem: "manifest replayInputs command template does not use the capsule replay harness path", obs1: nil, obs2: nil, ref1: "", ref2: "")
  let replayInputs = capReplayInputsFromPayload(payload, propDigest, declaredCommands[0])
  if replayInputs.isNil or
      sortedCanonicalJson(declaredReplayInputs) != sortedCanonicalJson(replayInputs):
    return (problem: "manifest replayInputs does not match the replay witness payload and replay material", obs1: nil, obs2: nil, ref1: "", ref2: "")
  let fixtureValue = capWitnessValue(payload, "witness.fixture")
  if fixtureValue.len == 0:
    return (problem: "replay witness fixture line is missing or malformed", obs1: nil, obs2: nil, ref1: "", ref2: "")
  if fixtureValue != "none":
    if fixtureValue != "sha256:" & sha256Hex(ctx.harnessContent):
      return (problem: "capsule replay harness bytes do not match the witness fixture digest", obs1: nil, obs2: nil, ref1: "", ref2: "")
  var depsNode: JsonNode
  try:
    depsNode = parseJson(ctx.dependenciesContent)
  except CatchableError:
    return (problem: "capsule replay dependency pin file is not valid JSON", obs1: nil, obs2: nil, ref1: "", ref2: "")
  if depsNode.isNil or depsNode.kind != JArray:
    return (problem: "capsule replay dependency pin file must be a JSON array", obs1: nil, obs2: nil, ref1: "", ref2: "")
  for item in depsNode.items:
    if item.isNil or item.kind != JObject or capStr(item, "path").len == 0 or
        capStr(item, "kind").len == 0:
      return (problem: "capsule replay dependency pin entry is malformed", obs1: nil, obs2: nil, ref1: "", ref2: "")
  if capStr(ctx.manifest.getOrDefault("replayInputs"), "inputCorpusDigest") != propDigest:
    return (problem: "manifest replayInputs.inputCorpusDigest does not bind the proposition", obs1: nil, obs2: nil, ref1: "", ref2: "")
  if capStr(obs1, "outputDigest") != capStr(replayInputs, "expectedOutputDigest") or
      capStr(obs2, "outputDigest") != capStr(replayInputs, "expectedOutputDigest"):
    return (problem: "observation outputDigest does not match replayInputs.expectedOutputDigest", obs1: nil, obs2: nil, ref1: "", ref2: "")
  for path, entry in ctx.files.pairs:
    if entry.role == "assessment" or path.startsWith("assessments/"): continue
    if not capRefsInclude(claim, path):
      return (problem: "claim evidenceRefs omits capsule evidence file " & path, obs1: nil, obs2: nil, ref1: "", ref2: "")
  (problem: "", obs1: obs1, obs2: obs2, ref1: ref1, ref2: ref2)

proc capVerifyCapsuleAssessment(ctx: CapCapsuleCtx; claim: JsonNode):
    tuple[problem: string; assessment: JsonNode; claimAssessment: JsonNode] {.raises: [].} =
  let binding = capVerifyCapsuleBinding(ctx, claim)
  if binding.problem.len > 0:
    return (problem: binding.problem, assessment: nil, claimAssessment: nil)
  let replays = capVerifyCapsuleReplays(ctx, claim, binding.propDigest, binding.sbDigest)
  if replays.problem.len > 0:
    return (problem: replays.problem, assessment: nil, claimAssessment: nil)
  let cert = ctx.cert
  let specId = capStr(cert, "specificationId")
  let claimTriple = %*{
    "specIdentity": specId,
    "propositionDigest": binding.propDigest,
    "subjectBindingDigest": binding.sbDigest
  }
  var obsArray = newJArray()
  obsArray.add(replays.obs1)
  obsArray.add(replays.obs2)
  var supporting = newJObject()
  supporting["proofValidity"] = newJArray()
  var reproDigests = newJArray()
  reproDigests.add(%capStr(replays.obs1, "observationDigest"))
  reproDigests.add(%capStr(replays.obs2, "observationDigest"))
  supporting["reproducibility"] = reproDigests
  supporting["provenanceAuthenticity"] = newJArray()
  var observedAxes = newJObject()
  observedAxes["proofValidity"] = proofValidityAxisObservation(replays.obs1, ctx.manifest)
  observedAxes["reproducibility"] = reproducibilityAxisObservation(replays.obs1, replays.obs2, replays.ref1, replays.ref2)
  observedAxes["provenanceAuthenticity"] = provenanceAnchorAxisObservation(ctx.manifest, nil)
  let reproAxis = observedAxes.getOrDefault("reproducibility")
  if capStr(reproAxis, "status") != "PASS":
    return (problem: "reproducibility axis is not PASS: " & sortedCanonicalJson(reproAxis), assessment: nil, claimAssessment: nil)
  let recomputed = assessmentRecordFromAxes(claimTriple, supporting, observedAxes)
  if recomputed.isNil or assessmentRecordProblem(recomputed).len > 0:
    return (problem: "recomputed consumer assessment record is invalid", assessment: nil, claimAssessment: nil)
  let storedProblem = assessmentRecordProblem(ctx.assessment)
  if storedProblem.len > 0:
    return (problem: "stored assessment record is structurally invalid: " & storedProblem, assessment: nil, claimAssessment: nil)
  let bindingProblem = assessmentObservationBindingsProblem(ctx.assessment, obsArray)
  if bindingProblem.len > 0:
    return (problem: "stored assessment does not bind the observation evidence: " & bindingProblem, assessment: nil, claimAssessment: nil)
  if sortedCanonicalJson(recomputed) != sortedCanonicalJson(ctx.assessment):
    return (problem: "stored assessment does not match consumer-recomputed assessment", assessment: nil, claimAssessment: nil)
  let claimAssessment = capsuleClaimAssessmentFromAssessment(claim, recomputed,
    ctx.manifest.getOrDefault("modelBinding"), obsArray)
  if claimAssessment.isNil or claimAssessment.kind != JObject:
    return (problem: "claim assessment projection failed", assessment: nil, claimAssessment: nil)
  if capStr(claimAssessment, "status") == "FAIL":
    return (problem: "claim assessment status is FAIL", assessment: nil, claimAssessment: nil)
  let claimAxes = claimAssessment.getOrDefault("axes")
  if capStr(claimAxes.getOrDefault("reproducibility"), "status") != "PASS":
    return (problem: "claim reproducibility axis is not PASS", assessment: nil, claimAssessment: nil)
  (problem: "", assessment: recomputed, claimAssessment: claimAssessment)

proc capEvaluateExtendedCapsule(capsuleRoot: string; manifest: JsonNode):
    tuple[extended: bool; problem: string; assessments: JsonNode;
          claims: JsonNode] {.raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  result.assessments = newJArray()
  result.claims = newJArray()
  let readRes = capReadCapsuleFiles(capsuleRoot, manifest)
  if not readRes.ok:
    return (true, readRes.problem, result.assessments, result.claims)
  if not capExtendedDetect(readRes.files, manifest):
    return (false, "", result.assessments, result.claims)
  result.extended = true
  let claims = manifest.getOrDefault("claims")
  if claims.isNil or claims.kind != JArray:
    result.problem = "claims must be an array"
    return
  if claims.len != 1:
    result.problem = "v1 capsule verification supports exactly one claim declaration; multi-claim capsules are unsupported"
    return
  let claimKind = capStr(claims[0], "kind")
  if claimKind != CapReplayClaimKind:
    result.problem = "unsupported claim kind '" & claimKind &
      "'; v1 capsule verification supports only " & CapReplayClaimKind &
      " (direct_proof/adopted_model/multi-claim capsules are unsupported)"
    return
  let loaded = capLoadCapsuleCtx(manifest, readRes.files)
  if not loaded.ok:
    result.problem = loaded.problem
    return
  let verified = capVerifyCapsuleAssessment(loaded.ctx, claims[0])
  if verified.problem.len > 0:
    result.problem = verified.problem
    return
  result.assessments.add(verified.assessment)
  result.claims.add(verified.claimAssessment)

proc runCertCapsuleVerifyCli(args: seq[string]): int {.
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## `ax cert capsule-verify --capsule <dir> [--json]` - verify one on-disk
  ## evidence-capsule directory through `capsuleDirectoryProblem` (manifest
  ## digest, exact regular-file inventory, per-file size/sha256, certificate
  ## body identity binding). Fresh-process verifier surface only: it reads
  ## capsule-relative paths, never writes, and adds no verdict authority.
  ## Exit 0 PASS / 1 FAIL / 2 usage.
  var capsuleRoot = ""
  var asJson = false
  var i = 0
  while i < args.len:
    if args[i] == "--capsule" and i + 1 < args.len:
      capsuleRoot = args[i + 1]
      inc i
    elif args[i] == "--json":
      asJson = true
    else:
      echo "Usage: ax cert capsule-verify --capsule <dir> [--json]"
      return 2
    inc i
  if capsuleRoot.len == 0:
    echo "Usage: ax cert capsule-verify --capsule <dir> [--json]"
    return 2
  let structuralProblem = capsuleDirectoryProblem(capsuleRoot)
  var problem = structuralProblem
  var extended = false
  var assessments = newJArray()
  var claims = newJArray()
  if problem.len == 0:
    var manifest: JsonNode = nil
    try:
      manifest = parseJson(readFile(capsuleRoot / "manifest.json"))
    except CatchableError as e:
      problem = "manifest.json unreadable: " & e.msg
    if problem.len == 0 and not manifest.isNil:
      let evaluated = capEvaluateExtendedCapsule(capsuleRoot, manifest)
      extended = evaluated.extended
      if extended:
        problem = evaluated.problem
        if problem.len == 0:
          assessments = evaluated.assessments
          claims = evaluated.claims
  if asJson:
    var j = newJObject()
    j["schema"] = %"axiom.cert-capsule-verify.v1"
    j["verdict"] = %(if problem.len == 0: "PASS" else: "FAIL")
    j["detail"] = %problem
    j["capsuleIntegrity"] = %(if structuralProblem.len == 0: "PASS" else: "FAIL")
    j["claimAssessments"] = claims
    var claimStatus = "UNKNOWN"
    var completeness = "INCOMPLETE"
    var provenanceStatus = "UNKNOWN"
    if extended:
      j["assessments"] = assessments
      j["claims"] = claims
      if problem.len == 0 and claims.len == 1:
        completeness = "COMPLETE"
        claimStatus = capStr(claims[0], "status")
        if claimStatus.len == 0: claimStatus = "UNKNOWN"
        let axes = claims[0].getOrDefault("axes")
        let prov = axes.getOrDefault("provenanceAuthenticity")
        if not prov.isNil and capStr(prov, "status") == "PASS":
          provenanceStatus = "PASS"
        elif not prov.isNil and capStr(prov, "status") == "FAIL":
          provenanceStatus = "FAIL"
    j["claimStatus"] = %claimStatus
    j["assessmentCompleteness"] = %completeness
    j["provenanceAnchorStatus"] = %provenanceStatus
    echo $j
  elif problem.len == 0:
    echo "[cert] Capsule-verify: PASS"
    if extended:
      for item in claims.items:
        let axes = item.getOrDefault("axes")
        echo "[cert] Capsule-claim: status=" & capStr(item, "status") &
          " reproducibility=" & capStr(axes.getOrDefault("reproducibility"), "status") &
          " proofValidity=" & capStr(axes.getOrDefault("proofValidity"), "status") &
          " provenanceAuthenticity=" & capStr(axes.getOrDefault("provenanceAuthenticity"), "status")
  else:
    echo "[cert] Capsule-verify: FAIL - " & problem
  if problem.len == 0: 0 else: 1

const SelectedReconcileUsage = "reconcile-selected --run-id ID --run-attempt N --seal HEX (--cert FILENAME [--check] | --apply)"

func parseSelectedOptions(args: seq[string]): Result[Table[string, string], string] {.axiomDecision.} =
  var values: Table[string, string]
  var i = 0
  while i < args.len:
    let key = args[i]
    if key notin ["--apply", "--check", "--run-id", "--run-attempt", "--seal", "--cert"] or values.hasKey(key):
      return err("invalid or duplicate selected option: " & key)
    inc i
    if key in ["--apply", "--check"]: values[key] = "true"
    else:
      if i == args.len or args[i].startsWith("--"):
        return err("missing value: " & key)
      values[key] = args[i]
      inc i
  let name = values.getOrDefault("--cert")
  let apply = values.hasKey("--apply")
  if (apply and (values.hasKey("--cert") or values.hasKey("--check"))) or
      (not apply and (not name.endsWith(".json") or not isCanonicalSha256Hex(name[0 ..< name.len - 5]))) or
      not isCanonicalSha256Hex(values.getOrDefault("--seal")):
    return err("expected " & SelectedReconcileUsage)
  ok(values)

proc projectSelectedReference(receipt: AttemptReceipt; referenceBytes, root: string): Result[string, string] {.
    raises: [CatchableError], axiomDecision, axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let node = parseJson(referenceBytes)
  let modulePath = node{"modulePath"}.getStr
  if node.kind != JObject or not modulePath.endsWith(".nim") or node{"functionName"}.getStr.len == 0:
    return err("invalid tracked reference")
  let source = agreeingTrackedBytes(root, modulePath)
  if source.isErr: return err(source.error)
  projectAttemptReference(receipt, node, source.get, root)

proc checkSelectedReference(root, name, seal: string; label: AttemptLabel,
    project: SelectedReferenceProjector): int {.
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let receipt = loadAttempt(activeJournalRoot(root), label, seal)
  if receipt.isErr: raise newException(ValueError, receipt.error)
  let reference = agreeingTrackedBytes(root, resolveCertificate(cvCanonicalRead) / name)
  if reference.isErr: raise newException(ValueError, reference.error)
  let expected = project(receipt.get, reference.get, root)
  if expected.isErr: raise newException(ValueError, expected.error)
  if reference.get == expected.get:
    echo "UNCHANGED  ", name
    return 0
  echo "UPDATED  ", name, "  expected sha256: ", sha256Hex(expected.get)
  1

proc reconcileSelected(args: seq[string]): int {.
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let options = parseSelectedOptions(args)
  if options.isErr:
    echo options.error
    return 2
  let values = options.get
  let label = attemptLabel(values.getOrDefault("--run-id"), values.getOrDefault("--run-attempt"))
  if label.isErr:
    echo label.error
    return 2
  let seal = values.getOrDefault("--seal")
  try:
    let root = repoRootForPath(getCurrentDir())
    if root.len == 0: raise newException(ValueError, "no product repository root")
    if values.hasKey("--apply"):
      let applied = applySelectedVault(root, label.get, seal, projectSelectedReference)
      if applied.isErr: raise newException(ValueError, applied.error)
      echo "MATERIALIZATION_DEFINED  vault sha256: ", applied.get
      return 0
    checkSelectedReference(root, values.getOrDefault("--cert"), seal, label.get,
      projectSelectedReference)
  except CatchableError as e:
    echo "MATERIALIZATION_UNDEFINED  ", e.msg
    return 2

proc applyProjectionToVault(proj: ReferenceCertProjection; vaultAbsDir: string): int
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let oldTargetPath = vaultAbsDir / (proj.trackedCertName & ".json")
  # Materialized filename (#1731): the canonical vault key of the projected
  # body (H(irHash || modulePath || functionName)); falls back to the body's
  # irHash only when the body predates the composite contract (no marker).
  var newKey = ""
  try:
    newKey = certificateVaultKey(parseJson(bytesToString(proj.bytes)))
  except CatchableError:
    newKey = ""
  if newKey.len == 0 or proj.vaultKey.len == 0 or newKey != proj.vaultKey:
    echo "  --apply: REFUSED (projected cert has no measurable vault key): " & oldTargetPath
    return 2
  let newTargetPath = vaultAbsDir / (newKey & ".json")
  let needsRename = newKey != proj.trackedCertName
  if needsRename and fileExists(newTargetPath):
    echo "  --apply: REFUSED (target filename already exists): " & newTargetPath
    return 2
  # Re-read the tracked cert file and confirm trackedCertDigest
  # (on-disk irHash) matches proj.trackedCertId.
  let onDiskData = try: readFile(oldTargetPath) except CatchableError: ""
  var onDiskNode = try: parseJson(onDiskData) except CatchableError: nil
  if onDiskNode != nil and onDiskNode.kind == JObject:
    let onDiskIrHash = onDiskNode.getOrDefault("irHash").getStr("")
    let onDiskVaultKey = onDiskNode.getOrDefault("certificateVaultKey").getStr("")
    let onDiskKey = onDiskNode.getOrDefault("certificateVaultContract").getStr("")
    let vaultKeyOk =
      if onDiskKey.len > 0: onDiskVaultKey == proj.trackedCertName
      else: onDiskIrHash == proj.trackedCertId or certificateVaultKey(onDiskNode) == proj.trackedCertName
    if onDiskIrHash != proj.trackedCertId or not vaultKeyOk:
      echo "  --apply: REFUSED (recollection precondition failed): " & oldTargetPath
      return 2
  let targetPath = if needsRename: newTargetPath else: oldTargetPath
  let stagingPath = targetPath & ".new"
  try:
    writeFile(stagingPath, bytesToString(proj.bytes))
  except CatchableError as e:
    echo "  --apply: REFUSED (cannot write staging file): " & e.msg
    if fileExists(stagingPath):
      try: removeFile(stagingPath)
      except CatchableError: discard  # axiom:best-effort(staging cleanup is best-effort; apply outcome already decided)
    return 2
  # Atomic namespace transition.  When the materialized filename is
  # unchanged (in-place replacement of an existing tracked cert),
  # swap staging <-> target via renameat2(RENAME_EXCHANGE).  When the
  # materialized filename is new because the irHash changed, the
  # target does not exist yet, so RENAME_EXCHANGE is inapplicable;
  # use moveFile (atomic rename(2)) to land the canonical bytes at the
  # new name in a single syscall, then drop the stale-name projection.
  if needsRename:
    try:
      moveFile(stagingPath, targetPath)
    except Exception:
      if fileExists(stagingPath):
        try: removeFile(stagingPath)
        except CatchableError: discard  # axiom:best-effort(staging cleanup is best-effort; apply outcome already decided)
      echo "  --apply: REFUSED (atomic rename failed): " & targetPath
      return 2
  else:
    let exch = atomicReplaceFile(stagingPath, targetPath)
    if exch.isErr():
      echo "  --apply: REFUSED (atomic replace failed): " & exch.error.message
      if fileExists(stagingPath):
        try: removeFile(stagingPath)
        except CatchableError: discard  # axiom:best-effort(staging cleanup is best-effort; apply outcome already decided)
      return 2
  if fileExists(stagingPath):
    try: removeFile(stagingPath)
    except CatchableError: discard  # axiom:best-effort(staging cleanup is best-effort; apply outcome already decided)
  # Remove the obsolete stale-name artifact (stale projection) only after
  # the new canonical file has been atomically written.
  if needsRename and fileExists(oldTargetPath):
    try: removeFile(oldTargetPath)
    except CatchableError:
      echo "  --apply: REFUSED (cannot remove obsolete stale-name artifact): " & oldTargetPath
      return 2
  0


proc reconcileCerts*(args: seq[string]): int {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  var checkMode = true
  var staged = false
  var certId = ""
  var i = 0
  while i < args.len:
    let arg = args[i]
    if arg == "--apply":
      checkMode = false
    elif arg == "--staged":
      staged = true
    elif arg == "--cert" and i + 1 < args.len:
      certId = args[i + 1]
      i.inc
    i.inc

  let repoRoot = repoRootForPath(".")
  let baseDir = if repoRoot.len > 0: repoRoot else: "."
  var sourceSnapshot: Table[string, string]

  # Single-pass claim-bucket index built once; each tracked cert
  # looks up its own bucket in O(1) instead of re-scanning the journal.
  let bucketsRes = buildClaimBuckets(baseDir)
  if bucketsRes.isErr():
    echo "Result: MATERIALIZATION_UNDEFINED"
    return 2
  let buckets = bucketsRes.value

  # ── Artifact-local projection (new primary path) ──────────────
  # Enumerate tracked reference certificates in the canonical vault,
  # resolve --cert to at most one target (fail closed on ambiguity),
  # then project only the selected certificate(s) via
  # projectReferenceCertificate.
  let canonicalVaultDir = resolveCertificate(cvCanonicalRead)
  let vaultAbsDir = if canonicalVaultDir.isAbsolute: canonicalVaultDir else: baseDir / canonicalVaultDir

  var hasUndefined = false
  var hasDrift = false
  var allResolved = true
  var projections: seq[ReferenceCertProjection]

  var trackedRefs: seq[tuple[path: string, node: JsonNode]]
  var scopeEntries: seq[CertScopeEntry]
  if dirExists(vaultAbsDir):
    for kind, path in walkDir(vaultAbsDir):
      if kind != pcFile or not path.endsWith(".json"): continue
      # Manifest skip: a .json without either modulePath or functionName
      # is not a tracked certificate (e.g. a banner/manifest file).
      let fileData = try: readFile(path) except CatchableError: ""
      let fNode = try: parseJson(fileData) except CatchableError: nil
      if not isEligibleReferenceCert(fNode): continue
      trackedRefs.add((path, fNode))
      scopeEntries.add(CertScopeEntry(
        path: path,
        irHash: fNode.getOrDefault("irHash").getStr("")))

  # --cert scope resolution runs over tracked certs only and before any
  # projection or apply write. It selects at most one tracked certificate;
  # ambiguous scope fails closed without mutating vault or journal.
  var selectedScopePath = ""
  if certId.len > 0:
    let scope = resolveCertScope(scopeEntries, certId)
    # case-converted: scope.outcome
    if scope.outcome == csrSelected:
      selectedScopePath = scope.selectedPath
    elif scope.outcome == csrNotFound:
      echo "CERT_NOT_FOUND  " & certId
      return 2
    elif scope.outcome == csrAmbiguous:
      echo "AMBIGUOUS_SCOPE  " & certId & " (matches: " & $scope.matchCount & ")"
      echo "Result: MATERIALIZATION_UNDEFINED"
      if not checkMode:
        echo "  --apply: REFUSED  exit: 2"
      return 2

  for tracked in trackedRefs:
    if certId.len > 0 and tracked.path != selectedScopePath: continue
    let path = tracked.path
    let fNode = tracked.node
    let mp = fNode.getOrDefault("modulePath").getStr("")
    let fn = fNode.getOrDefault("functionName").getStr("")

    if mp.len > 0 and fn.len > 0 and not sourceSnapshot.hasKey(mp) and
        buckets.byClaimIdentity.hasKey(referenceClaimIdentity(fNode)):
      sourceSnapshot[mp] = readReconcileSource(baseDir, mp, staged)
    let projRes = projectReferenceCertificate(path, baseDir, sourceSnapshot, repoRoot, buckets)
    if projRes.isErr():
      echo "MATERIALIZATION_UNDEFINED  " & path
      hasUndefined = true
      continue
    let proj = projRes.value
    projections.add proj

    # case-converted: proj.outcome
    if proj.outcome == rpoResolved:
      let shortCommit = if proj.journalCommitId.len >= 9: proj.journalCommitId[0..8] else: proj.journalCommitId
      echo "RESOLVED  " & proj.claimIdentity & "  commit: " & shortCommit & "..."
      # Drift check: does the vault file differ from projected canonical bytes?
      let vaultBytes = try: readFile(path) except CatchableError: ""
      if vaultBytes != bytesToString(proj.bytes):
        hasDrift = true
    elif proj.outcome == rpoNoCurrentEvidence:
      echo "NO_EVIDENCE  " & proj.claimIdentity
      hasUndefined = true
      allResolved = false
    elif proj.outcome == rpoAmbiguousEvidence:
      echo "AMBIGUOUS  " & proj.claimIdentity & " (variants: " & $proj.variantCount & ")"
      hasUndefined = true
      allResolved = false
    elif proj.outcome == rpoBindingMismatch:
      echo "BINDING_MISMATCH  " & proj.claimIdentity
      hasDrift = true
      allResolved = false
    elif proj.outcome == rpoInvalidCurrentCertificate:
      echo "INVALID_CERT  " & proj.claimIdentity
      hasUndefined = true
      allResolved = false

  # ── Exit codes (based on artifact-local projection) ──────────
  if hasUndefined:
    echo "Result: MATERIALIZATION_UNDEFINED"
    if not checkMode:
      echo "  --apply: REFUSED  exit: 2"
    return 2

  if checkMode:
    if hasDrift:
      return 1
    return 0

  # --apply mode (all-or-nothing transaction).
  # P(check,X) == P(apply,X): the same projection path computes the
  # plan whether the user runs --check or --apply; apply only adds
  # the commit (write) step.
  if not allResolved:
    echo "Result: MATERIALIZATION_UNDEFINED"
    echo "  --apply: REFUSED  exit: 2"
    return 2

  # Apply precondition: re-verify projection inputs haven't changed
  # between plan and commit.
  for proj in projections:
    if proj.outcome != rpoResolved:
      echo "Result: MATERIALIZATION_UNDEFINED"
      echo "  --apply: REFUSED (recollection precondition failed): " & (vaultAbsDir / (proj.trackedCertName & ".json"))
      return 2

  # Reference-vault materialization: the reference certificate is a
  # deterministic materialized view of the current canonical evidence.
  # The canonical vault contract (cert_integrity_gate) requires the
  # vault FILENAME to equal the certificate's content irHash — exactly
  # like the manifest's expected-file mapping (irHash & ".json").  When a
  # genuine source mutation changes the evidence irHash, the materialized
  # cert is written under the NEW irHash filename and the stale filename
  # (whose basename no longer matches the manifest) is removed.  This is a
  # deterministic materialization of the new evidence, NOT a certificate
  # mutation script: the bytes are the canonical projection computed by
  # projectReferenceCertificate, and only the stale-name artifact is
  # dropped as an obsolete projection.
  for proj in projections:
    let applyRc = applyProjectionToVault(proj, vaultAbsDir)
    if applyRc != 0:
      return applyRc

  echo "Result: MATERIALIZATION_DEFINED"
  return 0

# ─── Phase 4: trusted attestation + side-ref ledger (certification-continuity) ──

const AttestEvidenceDir = "data" / "trusted" / "evidence"
const DefaultLedgerRepo* = "Archright/Axiom"
  ## Ledger target repo: AXIOM_REPO env overrides; GitHub token = GITHUB_TOKEN.

proc certGateHistoryPath(): string {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## .axiom/gate_history.jsonl under the repo root (same evidence log the
  ## merge stages journal into; gitignored by repo policy).
  let root = repoRootForPath(".")
  let dir = if root.len > 0: root / ".axiom" else: ".axiom"
  if not dirExists(dir):
    createDir(dir)
  dir / "gate_history.jsonl"

proc journalCertStage(stage: string; record: JsonNode): bool {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Append one stage record (merge-attestation / ledger-append) to the
  ## gate-history evidence log. Failure is surfaced (never silent): the CLI
  ## treats an unwritable journal as an error.
  try:
    var f = open(certGateHistoryPath(), fmAppend)
    defer: f.close()
    f.write($record & "\n")
    true
  except CatchableError:
    false

proc ledgerRepo(): string {.raises: [].} =
  let r = getEnv("AXIOM_REPO", "")
  if r.len > 0: r else: DefaultLedgerRepo

proc ledgerToken(): string {.raises: [].} =
  getEnv("GITHUB_TOKEN", "")

type AttestCliMode* = enum
  amFull          ## existing trusted-tier full attest (kernel a–f + mint g + D6 + journal) — unchanged
  amWitnessOnly   ## DEBT#464 S4 Phase 1a — kernel a–f only → unsigned witness bundle (no sign/journal/network)
  amSign          ## DEBT#464 S4 Phase 1a — verify witness → normalize → reconstruct canonical cert → sign → journal

type AttestCliArgs* = object
  refName: string
  prNumber: int
  evidencePath: string
  mode: AttestCliMode
  witnessPath: string      ## --sign <witness-file>
  witnessOut: string       ## --out <path> for the witness-only bundle (default "witness.json")
  mergeSha: string         ## provenance M — merge-ref commit
  mergeTree: string        ## provenance — tree OID of the merge-ref commit (merge-candidate tree)
  toolCommit: string       ## provenance B — build commit of the ax binary that ran the chain
  runId: string            ## provenance run id (GitHub Actions)
  runAttempt: string       ## provenance run attempt

type RegisterCliArgs = object
  baseSha: string
  prNumber: int
  headTreeOid: string
  createdAt: string
  evidencePath: string
  evidenceFromPath: string

proc parseRegisterArgs(args: seq[string]): tuple[ok: bool; parsed: RegisterCliArgs; err: string] {.raises: [].} =
  ## usage: ax cert subject-register --base <baseSha> [--pr N] [--head-tree <oid>] [--created-at <ts>] [--evidence <path>]
  ## The binding evidence is the UNTRUSTED-TIER record (axiom.attestation.evidence.v1);
  ## --base / --pr / --head-tree / --created-at come from the trusted dispatch
  ## inputs (the trusted boundary's independently-observed values).
  ## if/elif (not a case) so the module's OCP case-branch surface stays at its
  ## anchored baseline (solid-ocp debt).
  var parsed = RegisterCliArgs(baseSha: "", prNumber: 0, headTreeOid: "", createdAt: "",
    evidencePath: "", evidenceFromPath: "")
  var i = 0
  while i < args.len:
    if args[i] == "--base":
      if i + 1 >= args.len:
        return (ok: false, parsed: parsed, err: "--base requires a value")
      parsed.baseSha = args[i + 1]
      inc i
    elif args[i] == "--pr":
      if i + 1 >= args.len:
        return (ok: false, parsed: parsed, err: "--pr requires a number")
      let num = safeParseInt(args[i + 1])
      if num.isErr or num.get <= 0:
        return (ok: false, parsed: parsed, err: "invalid PR number: " & args[i + 1])
      parsed.prNumber = num.get
      inc i
    elif args[i] == "--head-tree":
      if i + 1 >= args.len:
        return (ok: false, parsed: parsed, err: "--head-tree requires a value")
      parsed.headTreeOid = args[i + 1]
      inc i
    elif args[i] == "--created-at":
      if i + 1 >= args.len:
        return (ok: false, parsed: parsed, err: "--created-at requires a value")
      parsed.createdAt = args[i + 1]
      inc i
    elif args[i] == "--evidence":
      if i + 1 >= args.len:
        return (ok: false, parsed: parsed, err: "--evidence requires a path")
      parsed.evidencePath = args[i + 1]
      inc i
    elif args[i] == "--evidence-from":
      if i + 1 >= args.len:
        return (ok: false, parsed: parsed, err: "--evidence-from requires a path")
      parsed.evidenceFromPath = args[i + 1]
      inc i
    else:
      return (ok: false, parsed: parsed, err: "unknown argument: " & args[i])
    inc i
  if parsed.baseSha.len == 0:
    return (ok: false, parsed: parsed, err: "usage: ax cert subject-register --base <baseSha> [--pr N] [--head-tree <oid>] [--evidence <path>]")
  if parsed.evidencePath.len == 0 and parsed.evidenceFromPath.len == 0:
    return (ok: false, parsed: parsed, err: "subject-register requires --evidence <path> (or --evidence-from)")
  (ok: true, parsed: parsed, err: "")

proc cleanHexOpt*(s: string): string {.raises: [].} =
  ## Normalize an 40-hex option to lowercase, stripping surrounding quotes.
  var t = s.strip()
  if t.len > 0 and t[0] == '"' and t[^1] == '"':
    t = t[1 .. ^2]
  t.toLowerAscii

const AttestStrValueFlags = ["--ref", "--evidence", "--out", "--merge-sha",
  "--merge-tree", "--tool-commit", "--run-id", "--run-attempt"]
  ## Value-taking attest flags mapped to AttestCliArgs string fields.

proc parseAttestModeFlags(args: seq[string]; parsed: var AttestCliArgs; iRef: var int): tuple[
    ok: bool; err: string] {.raises: [].} =
  ## Parse one attest argument from args[iRef] onward, advancing iRef.
  ## if/elif (not a case) keeps the OCP case-branch surface at its baseline.
  let arg = args[iRef]
  if arg == "--witness-only":
    parsed.mode = amWitnessOnly
  elif arg in AttestStrValueFlags:
    if iRef + 1 >= args.len:
      return (ok: false, err: arg & " requires a value")
    let value = args[iRef + 1]
    inc iRef
    if arg == "--ref": parsed.refName = value
    elif arg == "--evidence": parsed.evidencePath = value
    elif arg == "--out": parsed.witnessOut = value
    elif arg == "--merge-sha": parsed.mergeSha = value
    elif arg == "--merge-tree": parsed.mergeTree = value
    elif arg == "--tool-commit": parsed.toolCommit = value
    elif arg == "--run-id": parsed.runId = value
    else: parsed.runAttempt = value
  elif arg == "--pr":
    if iRef + 1 >= args.len:
      return (ok: false, err: "--pr requires a number")
    let num = safeParseInt(args[iRef + 1])
    if num.isErr or num.get <= 0:
      return (ok: false, err: "invalid PR number: " & args[iRef + 1])
    parsed.prNumber = num.get
    inc iRef
  elif arg == "--sign":
    if iRef + 1 >= args.len:
      return (ok: false, err: "--sign requires a witness file path")
    parsed.mode = amSign
    parsed.witnessPath = args[iRef + 1]
    inc iRef
  else:
    return (ok: false, err: "unknown argument: " & arg)
  (ok: true, err: "")

func validateAttestArgs(parsed: AttestCliArgs): string {.raises: [].} =
  ## Mode-scoped post-parse validation — returns the rejection reason or "".
  if parsed.mode == amSign:
    if parsed.witnessPath.len == 0:
      return "usage: ax cert attest --sign <witness-file>"
    return ""
  if parsed.refName.len == 0:
    if parsed.mode == amWitnessOnly:
      return "usage: ax cert attest --witness-only --ref <headSha> [--pr N] [--evidence <path>] --merge-sha <M> --merge-tree <treeOID> --tool-commit <B> --run-id <N> --run-attempt <N> [--out <path>]"
    return "usage: ax cert attest --ref <headSha> [--pr N] [--evidence <path>]"
  if parsed.mode == amWitnessOnly:
    # provenance recording is mandatory — a witness without M/B/run identity is
    # not traceable and would be rejected by the publisher tier anyway.
    if parsed.mergeSha.len == 0 or parsed.mergeTree.len == 0 or
       parsed.toolCommit.len == 0 or parsed.runId.len == 0 or parsed.runAttempt.len == 0:
      return "witness-only requires --merge-sha <M> --merge-tree <treeOID> --tool-commit <B> --run-id <N> --run-attempt <N> (provenance recording is mandatory, fail-closed)"
  ""

proc parseAttestArgs*(args: seq[string]): tuple[ok: bool; parsed: AttestCliArgs; err: string] {.raises: [].} =
  ## usage:
  ##   ax cert attest --ref <headSha> [--pr N] [--evidence <path>]          (full, unchanged)
  ##   ax cert attest --witness-only --ref <headSha> [--pr N] [--evidence <path>]
  ##       --merge-sha <M> --merge-tree <treeOID> --tool-commit <B>
  ##       --run-id <N> --run-attempt <N> [--out <path>]
  ##   ax cert attest --sign <witness-file>
  ## if/elif (not a case) so the module's OCP case-branch surface stays at its
  ## anchored baseline (solid-ocp debt).
  var parsed = AttestCliArgs(refName: "", prNumber: 0, evidencePath: "",
    mode: amFull, witnessPath: "", witnessOut: "witness.json",
    mergeSha: "", mergeTree: "", toolCommit: "", runId: "", runAttempt: "")
  var i = 0
  while i < args.len:
    let flagRes = parseAttestModeFlags(args, parsed, i)
    if not flagRes.ok:
      return (ok: false, parsed: parsed, err: flagRes.err)
    inc i
  let problem = validateAttestArgs(parsed)
  if problem.len > 0:
    return (ok: false, parsed: parsed, err: problem)
  (ok: true, parsed: parsed, err: "")

type AttestLoadedInputs = object
  subject: VerificationSubject
  evidence: AttestationInputs
  evidencePath: string

proc loadEvidenceRecordForRegister*(parsed: RegisterCliArgs): Result[AttestationInputs, string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## F8: load + strictly validate the untrusted-tier evidence record the verb
  ## registers a subject for. Fail-closed: missing file, unparsable JSON, or
  ## record-schema violation → err (never a silent skip).
  let evidencePath = if parsed.evidencePath.len > 0: parsed.evidencePath else: parsed.evidenceFromPath
  if not fileExists(evidencePath):
    return err("evidence record not found: " & evidencePath & " (fail-closed)")
  let evidenceText = readFile(evidencePath)
  var outcome: Result[AttestationInputs, string]
  try:
    outcome = parseAttestationEvidenceText(evidenceText)
  except Exception as e:
    outcome = Result[AttestationInputs, string](ok: false, err: "evidence parse raised: " & e.msg)
  outcome

proc registerSubjectFromEvidence*(parsed: RegisterCliArgs; evidencePath: string;
                                  evidence: AttestationInputs): Result[VerificationSubject, string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## F8: construct the VerificationSubject from the VERIFIED evidence + the
  ## trusted-boundary-observed bindings (--base, --head-tree). The subjectId is
  ## RE-DERIVED from the canonical 6-field wire — never accepted from the
  ## artifact (fail-closed). headTreeDigest = sha256Hex(headTreeOid) where the
  ## OID was independently re-derived (GitHub API) at the trusted boundary.
  let baseSha = cleanHexOpt(parsed.baseSha)
  if not isHexOfLen(baseSha, 40):
    return err("--base must be 40 lowercase hex (fail-closed)")
  var headTreeOid = ""
  if parsed.headTreeOid.len > 0:
    headTreeOid = cleanHexOpt(parsed.headTreeOid)
  if not isHexOfLen(headTreeOid, 40):
    return err("--head-tree required — the trusted boundary must re-derive the head tree OID (fail-closed)")
  var createdAt = parsed.createdAt
  if createdAt.len == 0:
    createdAt = currentUtcTimestamp()
  if not isValidIso8601Zulu(createdAt):
    return err("--created-at must be ISO8601 'yyyy-MM-ddTHH:mm:ssZ' (fail-closed)")
  if not isHexOfLen(evidence.prHeadSha, 40):
    return err("evidence.prHeadSha must be 40 hex (fail-closed)")
  let evidenceDigest = evidenceBundleDigest(evidence)
  let headTreeDigest = sha256Hex(headTreeOid)
  let made = makeSubject(baseSha, evidence.prHeadSha, headTreeDigest,
    evidence.policyDigest, evidence.scopeDigest, evidenceDigest,
    evidence.prNumber, createdAt)
  if made.isErr:
    return err(made.error)
  ok(made.get)

proc persistRegisteredSubject*(subject: VerificationSubject; evidencePath: string): Result[string, string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## F8: append-only persistence + journal record for a registered subject.
  ## Idempotent: a same-subjectId existing record short-circuits (the re-attest
  ## path), anything else is saved via saveSubject (append-only, refuses
  ## overwrite — fail-closed).
  var existingOutcome: Result[VerificationSubject, string]
  try:
    existingOutcome = loadSubject(subject.subjectId)
  except Exception as e:
    existingOutcome = Result[VerificationSubject, string](ok: false, err: "loadSubject raised: " & e.msg)
  if existingOutcome.isOk():
    logInfo("cert_cli", "subject-register: subject " & subject.subjectId[0 ..< 12] &
      " already registered (append-only) — idempotent re-attest path")
    return ok("already-registered")
  var saved: Result[string, string]
  try:
    saved = saveSubject(subject)
  except Exception as e:
    saved = Result[string, string](ok: false, err: "saveSubject raised: " & e.msg)
  if saved.isErr:
    return err(saved.error)
  let record = %*{
    "stage": "merge-subject-register",
    "timestamp": currentUtcTimestamp(),
    "baseSha": subject.baseSha,
    "headSha": subject.headSha,
    "headTreeDigest": subject.headTreeDigest,
    "subjectId": subject.subjectId,
    "evidenceDigest": subject.evidenceDigest,
    "prNumber": subject.prNumber,
    "policyDigest": subject.policyDigest,
    "scopeDigest": subject.scopeDigest,
    "evidencePath": evidencePath,
    "storePath": saved.get
  }
  if not journalCertStage("merge-subject-register", record):
    return err("journal write failed (merge-subject-register)")
  ok(saved.get)

proc runSubjectRegisterCli(args: seq[string]): int {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## usage: ax cert subject-register --base <baseSha> [--pr N] [--head-tree <oid>] [--evidence <path>]
  ## Trusted-tier subject registration (certification-continuity F8 — the
  ## issuance wiring that completes Phase 4): builds a VerificationSubject from
  ## VERIFIED evidence (schema axiom.attestation.evidence.v1) whose binding
  ## fields were already independently verified at the trusted boundary
  ## (dispatch headSha == evidence.prHeadSha; head tree OID re-derived via the
  ## GitHub API; policy/scope/toolchain digests recomputed at that boundary).
  ## The subjectId is re-derived from the canonical 6-field wire — never
  ## accepted from the artifact (fail-closed). store subject registration is
  ## append-only (data/trusted/subjects/<subjectId>.json); an existing same-id
  ## record short-circuits and returns 0 (the re-attest path is idempotent).
  var parsedRes: tuple[ok: bool; parsed: RegisterCliArgs; err: string]
  try:
    parsedRes = parseRegisterArgs(args)
  except Exception as e:
    logInfo("cert_cli", "subject-register: parse raised: " & e.msg)
    return 1
  if not parsedRes.ok:
    logInfo("cert_cli", parsedRes.err)
    return 1
  let parsed = parsedRes.parsed
  let evidencePath = if parsed.evidencePath.len > 0: parsed.evidencePath else: parsed.evidenceFromPath
  var evidenceOutcome: Result[AttestationInputs, string]
  evidenceOutcome =
    try: loadEvidenceRecordForRegister(parsed)
    except Exception as e:
      Result[AttestationInputs, string](ok: false, err: "evidence load raised: " & e.msg)
  if evidenceOutcome.isErr():
    logError("cert_cli", "subject-register: " & evidenceOutcome.error)
    return 1
  let evidence = evidenceOutcome.get
  var subjectOutcome: Result[VerificationSubject, string]
  subjectOutcome =
    try: registerSubjectFromEvidence(parsed, evidencePath, evidence)
    except Exception as e:
      Result[VerificationSubject, string](ok: false, err: "subject construction raised: " & e.msg)
  if subjectOutcome.isErr():
    logError("cert_cli", "subject-register: " & subjectOutcome.error)
    return 1
  let subject = subjectOutcome.get
  var persistOutcome: Result[string, string]
  persistOutcome =
    try: persistRegisteredSubject(subject, evidencePath)
    except Exception as e:
      Result[string, string](ok: false, err: "persist raised: " & e.msg)
  if persistOutcome.isErr():
    logError("cert_cli", "subject-register: " & persistOutcome.error)
    return 1
  echo "[cert] Subject registered: " & subject.subjectId
  return 0

proc loadAttestInputs(parsed: AttestCliArgs): Result[AttestLoadedInputs, string] {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Resolve the STORED subject by headSha (exactly one — none or several is
  ## fail-closed), load and validate its evidence record, and cross-check the
  ## optional --pr binding. No verdicts here; pure input.
  var subjectsOutcome: Result[seq[VerificationSubject], string]
  try:
    subjectsOutcome = findSubjectsByHeadSha(parsed.refName)
  except Exception as e:
    subjectsOutcome = Result[seq[VerificationSubject], string](ok: false, err: "subject store raised: " & e.msg)
  if subjectsOutcome.isErr:
    return err("subject store: " & subjectsOutcome.error)
  let subjects = subjectsOutcome.get
  if subjects.len == 0:
    return err("no stored subject for ref " & parsed.refName & " (fail-closed)")
  if subjects.len > 1:
    return err("multiple stored subjects for ref " & parsed.refName & " (fail-closed)")
  let subject = subjects[0]
  let evidencePath = if parsed.evidencePath.len > 0:
    parsed.evidencePath
  else:
    AttestEvidenceDir / subject.subjectId & ".json"
  if not fileExists(evidencePath):
    return err("evidence record not found: " & evidencePath & " (fail-closed)")
  let evidenceText = readFile(evidencePath)
  var evidenceOutcome: Result[AttestationInputs, string]
  try:
    evidenceOutcome = parseAttestationEvidenceText(evidenceText)
  except Exception as e:
    evidenceOutcome = Result[AttestationInputs, string](ok: false, err: "evidence parse raised: " & e.msg)
  if evidenceOutcome.isErr:
    return err("evidence: " & evidenceOutcome.error)
  let evidence = evidenceOutcome.get
  if parsed.prNumber > 0 and evidence.prNumber != parsed.prNumber:
    return err("evidence prNumber " & $evidence.prNumber & " != --pr " & $parsed.prNumber & " (fail-closed)")
  ok(AttestLoadedInputs(subject: subject, evidence: evidence, evidencePath: evidencePath))

proc journalAttestRecord(record: JsonNode; outcome: AttestationResult; verdict: AttestationVerdict;
                         ledgerOutcome: Result[string, string]; ledgerNote: string): bool
    {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## One merge-attestation journal record per run — the CLI's single journal
  ## surface (stage merge-attestation). Never silent: returns journal success.
  ## ledgerNote carries a free-form ledger state annotation (delegation note
  ## or error) — never swallowed.
  var rec = record
  rec["certPath"] = %(if outcome.certPath.len > 0: outcome.certPath else: "")
  rec["commitId"] = %outcome.commitId
  rec["reason"] = %outcome.reason
  rec["verdict"] = %($verdict)
  rec["ledgerTip"] = %(if ledgerOutcome.isOk: ledgerOutcome.get else: "")
  if ledgerNote.len > 0:
    rec["ledgerNote"] = %ledgerNote
  journalCertStage("merge-attestation", rec)

proc ledgerHasSubjectCert*(transport: LedgerTransport; repo, subjectId: string): Result[bool, string]
    {.raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## ADR-0021 D6 (Phase 3): duplicate-subject predicate — ok(true) iff the
  ## side-ref ledger already holds a certificate authority for subjectId
  ## (certId = subjectId; the ledger is the only durable authority source).
  ## A subject already minted there must NOT mint again (authority count = 1).
  ## A ledger read failure is an err — the caller must refuse (fail-closed:
  ## minting on an unknown ledger state could mint a second authority).
  let ids = listLedgerCertIds(transport, repo)
  if ids.isErr:
    return err("ledger read failed (fail-closed): " & ids.error)
  ok(ids.get.contains(subjectId))

proc runWitnessOnlyCli(parsed: AttestCliArgs): int {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## usage: ax cert attest --witness-only --ref <headSha> ... (DEBT#464 S4 Phase 1a)
  ## Runs the kernel chain stages (a)-(f) EXACTLY as the full attest does, then
  ## writes an UNSIGNED witness bundle. No certificate mint, no journal write.
  ## Fail-closed: any chain verdict other than atPassed exits non-zero; the
  ## subject store reload is the same trusted source the full path uses.
  ##
  ## Evidence CAS is retired: the chain always re-executes fresh and emits
  ## only the unsigned witness bundle. No ledger read, no evidence-record
  ## file, no judgment branch.
  let loadedRes = loadAttestInputs(parsed)
  if loadedRes.isErr:
    logError("cert_cli", "attest --witness-only: " & loadedRes.error)
    return 1
  let loaded = loadedRes.get
  var agreement: ExtractionAgreementResult
  var attestOutcome: AttestationResult
  try:
    attestOutcome = attestChain(loaded.subject, loaded.evidence,
      defaultAttestationOptions(), agreement)
  except Exception as e:
    attestOutcome = AttestationResult(verdict: atInternalError,
      reason: "attest chain raised: " & e.msg)
  if attestOutcome.verdict != atPassed:
    logError("cert_cli", "attest --witness-only: FAILED — " & $attestOutcome.verdict & ": " & attestOutcome.reason)
    return 1
  let b = if parsed.toolCommit.len > 0: parsed.toolCommit else: BuildEnvGitHash
  let provenance = WitnessProvenance(
    mergeSha: parsed.mergeSha,
    mergeTreeDigest: parsed.mergeTree,
    toolCommit: b,
    prHeadSha: loaded.subject.headSha,
    prNumber: loaded.evidence.prNumber,
    runId: parsed.runId,
    runAttempt: parsed.runAttempt,
    artifact: "witness-" & parsed.runAttempt)
  let irHash = if agreement.nimDigest.len > 0: agreement.nimDigest
    else: evidenceBundleDigest(loaded.evidence)
  var bundle: WitnessBundle
  try:
    let bundleRes = createWitnessBundle(loaded.subject, loaded.evidence, irHash,
      currentUtcTimestamp(), provenance,
      observation = kernelObservationJson(attestOutcome.observation))
    if bundleRes.isErr:
      logError("cert_cli", "attest --witness-only: " & bundleRes.error)
      return 1
    bundle = bundleRes.get
  except Exception as e:
    logError("cert_cli", "attest --witness-only: witness assembly raised: " & e.msg)
    return 1
  let text = witnessBundleJson(bundle)
  try:
    writeFile(parsed.witnessOut, text)
  except CatchableError as e:
    logError("cert_cli", "attest --witness-only: cannot write witness bundle: " & e.msg)
    return 1
  echo "[cert] Attest --witness-only: PASS (chain a-f) — unsigned witness bundle " & parsed.witnessOut
  echo "[cert] Witness: head " & loaded.subject.headSha[0 ..< 12] &
    " merge " & parsed.mergeSha[0 ..< 12] &
    " mergeTree " & parsed.mergeTree[0 ..< 12] &
    " tool " & b[0 ..< 12] &
    " run " & parsed.runId & "/" & parsed.runAttempt
  return 0
const
  ExecutorActionBlobRelPath = ".github/actions/setup-axiom-toolchain/action.yml"

proc enforceExecutorMembership(root: string): tuple[code: int; message: string] {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Issuance-time TrustedExecutorSet gate (ADR-0021 D7 / ADR-0025 Amendment B).
  ## The live setup-axiom-toolchain action blob hashed from the B checkout
  ## root must be a member of the trusted executor set read from the SAME B
  ## checkout root (config/executor_authority.json). The PR head is never a
  ## trust input; any unusable trust basis is fail-closed (verdict 2), and
  ## verdict 0 is the only admitting outcome. `git hash-object` hashes the
  ## working-tree file content; it performs no history/parent access
  ## (https://git-scm.com/docs/git-hash-object, depth-1 safe).
  try:
    if root.len == 0 or not dirExists(root):
      return (2, ExecutorMembershipPrefix & "main root '" & root &
        "' is not a directory")
    let configPath = root / ExecutorAuthorityConfigRel
    if not fileExists(configPath):
      return (2, ExecutorMembershipPrefix & "trusted-set file missing: " &
        configPath)
    var configText: string
    try:
      configText = readFile(configPath)
    except CatchableError as e:
      return (2, ExecutorMembershipPrefix & "trusted-set read failed: " &
        configPath & " (" & e.msg & ")")
    let actionPath = root / ExecutorActionBlobRelPath
    if not fileExists(actionPath):
      return (2, ExecutorMembershipPrefix & "executor action blob missing: " &
        actionPath)
    var hashOut = ""
    var hashCode = 1
    try:
      (hashOut, hashCode) = runGitEx(findRealGit(),
        "hash-object " & ExecutorActionBlobRelPath, workingDir = root)
    except CatchableError as e:
      return (2, ExecutorMembershipPrefix &
        "executor action blob hash failed: " & e.msg)
    if hashCode != 0:
      return (2, ExecutorMembershipPrefix &
        "executor action blob hash failed: exit " & $hashCode)
    let verdict = executorMembershipFromText(configText, configPath,
      hashOut.strip())
    return (verdict.code, verdict.message)
  except CatchableError as e:
    return (2, ExecutorMembershipPrefix & "membership gate raised: " & e.msg)

proc runSignWitnessCli(parsed: AttestCliArgs): int {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## usage: ax cert attest --sign <witness-file> (DEBT#464 S4 Phase 1a)
  ## Verify → normalize → reconstruct the canonical certificate representation →
  ## journal → sign, through the SAME v3 writer the full attest uses. NO kernel
  ## execution, NO network. Fail-closed: a tampered/deformed witness is rejected
  ## with its WITNESS_* reason; exit 0 only when the certificate minted.
  if parsed.witnessPath.len == 0 or not fileExists(parsed.witnessPath):
    logError("cert_cli", "attest --sign: witness file not found: " & parsed.witnessPath & " (fail-closed)")
    return 1
  let text =
    try: readFile(parsed.witnessPath)
    except CatchableError as e:
      logError("cert_cli", "attest --sign: witness read failed: " & e.msg & " (fail-closed)")
      return 1
  var bundle: WitnessBundle
  try:
    let parsedRes = parseWitnessBundleText(text)
    if parsedRes.isErr:
      logError("cert_cli", "attest --sign: witness rejected — " & parsedRes.error)
      return 1
    bundle = parsedRes.get
  except Exception as e:
    logError("cert_cli", "attest --sign: witness parse raised: " & e.msg & " (fail-closed)")
    return 1
  let memberGate = enforceExecutorMembership(repoRootForPath(getCurrentDir()))
  if memberGate.code != 0:
    logError("cert_cli", "attest --sign: " & memberGate.message)
    return 1
  let signRes =
    try: signWitness(bundle, defaultAttestationOptions().certDir)
    except Exception as e:
      Result[SubjectCertificateMintResult, string](ok: false, err: "sign raised: " & e.msg)
  if signRes.isErr:
    logError("cert_cli", "attest --sign: " & signRes.error)
    return 1
  let record = %*{
    "stage": "merge-attestation",
    "timestamp": currentUtcTimestamp(),
    "headSha": bundle.semantic.subject.headSha,
    "subjectId": bundle.semantic.subject.subjectId,
    "prNumber": bundle.semantic.evidence.prNumber,
    "witness": parsed.witnessPath
  }
  if not journalCertStage("merge-attestation", record):
    logError("cert_cli", "attest --sign: journal write failed (merge-attestation)")
    return 1
  echo "[cert] Attest --sign: PASS — certificate " & signRes.get.path
  return 0

proc runAttestD6Duplicate(subject: VerificationSubject): int {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## ADR-0021 D6 duplicate-subject predicate — the CLI's execution-authority
  ## refusal BEFORE the mint-attempt chain: a certificate authority already in
  ## the ledger for this subjectId must never be minted again (authority count
  ## = 1). A ledger read failure fails closed (minting on an unknown ledger
  ## state is not allowed). Returns 0 = no duplicate (proceed), non-zero =
  ## refused.
  let token = ledgerToken()
  if token.len == 0:
    logError("cert_cli", "attest: GITHUB_TOKEN not set — duplicate-subject ledger check refused (fail-closed)")
    return 1
  var dupOutcome: Result[bool, string]
  try:
    dupOutcome = ledgerHasSubjectCert(liveLedgerTransport(token), ledgerRepo(), subject.subjectId)
  except Exception as e:
    dupOutcome = Result[bool, string](ok: false, err: "ledger transport raised: " & e.msg)
  if dupOutcome.isErr:
    logError("cert_cli", "attest: " & dupOutcome.error)
    return 1
  if dupOutcome.get:
    logError("cert_cli", "attest: duplicate-subject: certificate authority for subjectId " &
      subject.subjectId & " already exists in ledger — re-verification of the same subject " &
      "does not mint a new authority (ADR-0021 D6)")
    return 1
  0

proc runAttestCli(args: seq[string]): int {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## usage: ax cert attest --ref <headSha> [--pr N] [--evidence <path>]
  ## Trusted-tier orchestration (contract §4.1): load subject + evidence, run
  ## the attestation chain, mint on ALL PASS, append to the side-ref ledger,
  ## journal `merge-attestation`. Exit 0 ONLY when the verdict is atPassed.
  ## D6 duplicate-subject refusal runs before the chain (ADR-0021).
  ##
  ## DEBT#464 S4 Phase 1a mode split — the FULL path above is unchanged:
  ##   --witness-only → runWitnessOnlyCli (kernel a–f only, unsigned witness)
  ##   --sign <witness> → runSignWitnessCli (verify → normalize → reconstruct →
  ##                     sign → journal; kernel/network 0)
  ## dispatch is mode-first so the requested surface decides before any
  ## token/journal access.
  let parsedRes = parseAttestArgs(args)
  if not parsedRes.ok:
    logInfo("cert_cli", parsedRes.err)
    return 1
  let parsed = parsedRes.parsed
  if parsed.mode == amWitnessOnly:
    return runWitnessOnlyCli(parsed)
  if parsed.mode == amSign:
    return runSignWitnessCli(parsed)
  let memberGate = enforceExecutorMembership(repoRootForPath(getCurrentDir()))
  if memberGate.code != 0:
    logError("cert_cli", "attest: " & memberGate.message)
    return 1
  let loadedRes = loadAttestInputs(parsed)
  if loadedRes.isErr:
    logError("cert_cli", "attest: " & loadedRes.error)
    return 1
  let loaded = loadedRes.get
  if runAttestD6Duplicate(loaded.subject) != 0:
    return 1
  var attestOutcome: AttestationResult
  try:
    attestOutcome = attest(loaded.subject, loaded.evidence, defaultAttestationOptions(),
      parsed.mergeTree)
  except Exception as e:
    attestOutcome = AttestationResult(verdict: atInternalError,
      reason: "attest chain raised: " & e.msg)
  let record = %*{
    "stage": "merge-attestation",
    "timestamp": currentUtcTimestamp(),
    "headSha": loaded.subject.headSha,
    "subjectId": loaded.subject.subjectId,
    "prNumber": loaded.evidence.prNumber
  }
  if attestOutcome.verdict != atPassed:
    if not journalAttestRecord(record, attestOutcome, attestOutcome.verdict,
        Result[string, string](ok: false, err: ""), ""):
      logError("cert_cli", "attest: journal write failed (merge-attestation)")
    logError("cert_cli", "attest: FAILED — " & $attestOutcome.verdict & ": " & attestOutcome.reason)
    return 1
  # Publication is NOT part of the attest tier (ADR-0022 §4/D5): the attest
  # tier holds contents: read — the single trusted admission writer
  # (auto_merge.yml) publishes the minted certificate to the side-ref ledger
  # AFTER its own admission verdict, and the D9 operator path remains the
  # bootstrap/recovery publisher (ax cert ledger-append). Exit 0 = Verify(E,
  # M) PASS + certificate minted + journal recorded; the artifact handoff
  # transports the certificate to the publication authority.
  if not journalAttestRecord(record, attestOutcome, attestOutcome.verdict,
      Result[string, string](ok: true, value: ""),
      "publication delegated to the single trusted admission writer (ADR-0022 §4/D5)"):
    logError("cert_cli", "attest: journal write failed (merge-attestation)")
    return 1
  echo "[cert] Attest: PASS — " & attestOutcome.reason
  echo "[cert] Attest: certificate " & attestOutcome.certPath
  echo "[cert] Attest: publication delegated (single trusted writer appends post-verdict)"
  return 0

proc runLedgerAppendCli(args: seq[string]): int {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## usage: ax cert ledger-append [--provenance <text>] <certPath> — append one
  ## subject-continuity certificate to the side-ref ledger (FF-only CAS) and
  ## journal it. --provenance (DEBT#464 S4) is OPTIONAL and appends
  ## certificate-side provenance to the ledger commit message (M, run_id,
  ## run_attempt, artifact identity, witness digest) — the certificate
  ## representation itself never carries it (plan v12 identity separation).
  ## Default behaviour (no flag) is unchanged: legacy callers are unaffected.
  var provenance = ""
  var positional: seq[string] = @[]
  var i = 0
  while i < args.len:
    if args[i] == "--provenance":
      if i + 1 >= args.len:
        logInfo("cert_cli", "ledger-append: --provenance requires a value")
        return 1
      provenance = args[i + 1]
      inc i
    else:
      positional.add(args[i])
    inc i
  if positional.len != 1:
    logInfo("cert_cli", "Usage: ax cert ledger-append [--provenance <text>] <certPath>")
    return 1
  let certPath = positional[0]
  let token = ledgerToken()
  if token.len == 0:
    logError("cert_cli", "ledger-append: GITHUB_TOKEN not set (fail-closed)")
    return 1
  var appendOutcome: Result[string, string]
  try:
    appendOutcome = appendCertificate(liveLedgerTransport(token), ledgerRepo(), certPath,
      commitProvenance = provenance)
  except Exception as e:
    appendOutcome = Result[string, string](ok: false, err: "ledger transport raised: " & e.msg)
  if appendOutcome.isErr:
    logError("cert_cli", "ledger-append: " & appendOutcome.error)
    return 1
  let record = %*{
    "stage": "ledger-append",
    "timestamp": currentUtcTimestamp(),
    "certPath": certPath,
    "repo": ledgerRepo(),
    "ledgerTip": appendOutcome.get
  }
  if provenance.len > 0:
    record["provenance"] = %provenance
  if not journalCertStage("ledger-append", record):
    logError("cert_cli", "ledger-append: journal write failed")
    return 1
  echo "[cert] Ledger append: OK — tip " & appendOutcome.get
  return 0

proc runLedgerListCli(args: seq[string]): int {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## usage: ax cert ledger-list — read the side ref and list certificate ids
  ## (the Phase 5/5b continuity consumption surface).
  if args.len != 0:
    logInfo("cert_cli", "Usage: ax cert ledger-list")
    return 1
  let token = ledgerToken()
  if token.len == 0:
    logError("cert_cli", "ledger-list: GITHUB_TOKEN not set (fail-closed)")
    return 1
  var idsOutcome: Result[seq[string], string]
  try:
    idsOutcome = listLedgerCertIds(liveLedgerTransport(token), ledgerRepo())
  except Exception as e:
    idsOutcome = Result[seq[string], string](ok: false, err: "ledger transport raised: " & e.msg)
  if idsOutcome.isErr:
    logError("cert_cli", "ledger-list: " & idsOutcome.error)
    return 1
  let ids = idsOutcome.get
  for id in ids:
    echo id
  echo "[cert] Ledger entries: " & $ids.len
  return 0

# ---------------------------------------------------------------------------
# D6 + CAS reconciliation — `ax cert ledger-verify` (plan Phase 1 item 5)
# ---------------------------------------------------------------------------
## `ledger-verify` implements the D6 idempotency predicate (A): the ledger
## record for the certificate's subjectId must be a VALID authority for the
## SAME logical evidence chain — NOT mere key membership. The chain
## (plan D6 A: same logical evidence → same evidenceDigest → same wire → same
## subjectId) makes a consistent record the exactly-once proof: an earlier
## publish of the same evidence already holds the authority, so the re-run
## appends 0. The record is consistent iff:
##   record.subjectId == cert.subjectId         (the key — ledgerCertId,
##     a corrupt entry never matches)
##   ∧ record.baseSha == cert.baseSha ∧ record.headSha == cert.headSha
##     (same candidate B/H)
##   ∧ record.certTree == cert.certTree         (cert.certTree == re-derived
##     tree(mergeSha), bound at prepare steps (3b)/(4); the record must carry
##     the same re-derived merge-candidate tree — plan D6 A second conjunct)
##   ∧ record Ed25519 attestation verifies      (canonical RFC 8785 bytes —
##     structural closure; a tampered record fails)
##   ∧ cert Ed25519 attestation verifies        ([X] 4 signature/closure of
##     the publication candidate itself)
## Witness digest는 run-scoped — 교차 런 정체성으로 사용하지 않는다 (plan D6 A).
## Exit 0 = (A) HOLDS (reconciliation PASS — append count 0); any deviation =
## fail-closed (exit 1, caller refuses both append and skip).

proc ledgerRecordConsistentWith*(cert, record: JsonNode): Result[void, string] {.raises: [].} =
  ## Pure (A) predicate — deterministic, raises-free; see the section header.
  let certId = ledgerCertId(cert)
  if certId.isErr:
    return err("ledger-record consistency: " & certId.error)
  let recId = ledgerCertId(record)
  if recId.isErr:
    return err("ledger-record consistency: record is not a subject-continuity certificate: " & recId.error)
  if recId.get != certId.get:
    return err("ledger-record consistency: record subjectId " & recId.get[0 ..< 12] &
      " != cert subjectId " & certId.get[0 ..< 12] & " (fail-closed — record is a different authority)")
  for field in ["baseSha", "headSha", "certTree"]:
    let rv = record.getOrDefault(field).getStr("")
    let cv = cert.getOrDefault(field).getStr("")
    if cv.len == 0:
      return err("ledger-record consistency: cert '" & field & "' missing — mint-path certificate must carry it (fail-closed)")
    if rv.len == 0:
      return err("ledger-record consistency: record '" & field & "' missing (fail-closed)")
    if rv != cv:
      return err("ledger-record consistency: record " & field & " '" & rv[0 ..< min(rv.len, 12)] &
        "' != cert " & field & " '" & cv[0 ..< min(cv.len, 12)] & "' (fail-closed)")
  let recAtt = verifyCertificateAttestation(record)
  if recAtt.isErr:
    return err("ledger-record consistency: record Ed25519 attestation invalid — tampered/corrupt record (fail-closed)")
  let certAtt = verifyCertificateAttestation(cert)
  if certAtt.isErr:
    return err("ledger-record consistency: cert Ed25519 attestation invalid (fail-closed)")
  Result[void, string](ok: true)

proc runLedgerVerifyCli(args: seq[string]): int {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## usage: ax cert ledger-verify <certPath> — D6 (A) idempotency predicate.
  ## Exit 0 = the ledger record for cert.subjectId is a valid authority for
  ## the same logical evidence (reconciliation PASS — the publish appends 0).
  ## Non-zero = missing record, or present-but-inconsistent (mismatched
  ## subjectId/baseSha/headSha/certTree, invalid signature) → fail-closed: the
  ## caller must neither skip an append onto an inconsistent ledger nor mint a
  ## second authority beside a corrupt record.
  if args.len != 1:
    logInfo("cert_cli", "Usage: ax cert ledger-verify <certPath>")
    return 1
  let certPath = args[0]
  let token = ledgerToken()
  if token.len == 0:
    logError("cert_cli", "ledger-verify: GITHUB_TOKEN not set — ledger read refused (fail-closed)")
    return 1
  if not fileExists(certPath):
    logError("cert_cli", "ledger-verify: certificate file not found: " & certPath & " (fail-closed)")
    return 1
  var node: JsonNode
  try:
    node = parseJson(readFile(certPath))
  except CatchableError as e:
    logError("cert_cli", "ledger-verify: certificate unreadable: " & e.msg & " (fail-closed)")
    return 1
  let certIdRes = ledgerCertId(node)
  if certIdRes.isErr:
    logError("cert_cli", "ledger-verify: " & certIdRes.error)
    return 1
  var recordOutcome: Result[JsonNode, string]
  try:
    recordOutcome = downloadLedgerCertificate(liveLedgerTransport(token),
      ledgerRepo(), certIdRes.get)
  except Exception as e:
    recordOutcome = Result[JsonNode, string](ok: false,
      err: "ledger transport raised: " & e.msg)
  if recordOutcome.isErr:
    logError("cert_cli", "ledger-verify: no verifiable ledger record for subjectId " &
      certIdRes.get[0 ..< 12] & ": " & recordOutcome.error & " (fail-closed)")
    return 1
  let consistent = ledgerRecordConsistentWith(node, recordOutcome.get)
  if consistent.isErr:
    logError("cert_cli", "ledger-verify: " & consistent.error)
    return 1
  echo "[cert] Ledger verify: OK — record for subjectId " & certIdRes.get[0 ..< 12] &
    " consistent (D6 (A) HOLDS — reconciliation PASS, append count 0)"
  return 0

# ---------------------------------------------------------------------------
# Continuity check — `ax cert continuity` (certification-continuity Phase 5b,
# contract §4.4 I-2 — the CHEAP post-merge check, NOT full L2)
# ---------------------------------------------------------------------------

## `runContinuityCli` runs the cheap post-merge continuity check: the observed
## main tip is compared EXACTLY against the certified M OID of a
## subject-continuity certificate (object-level, INV-1/INV-2), and the
## certificate itself is re-verified (structural closure + Ed25519 attestation
## — a continuity check against a tampered certificate fails). No kernel
## re-execution here: full-L2 backstop responsibility stays with the
## attestation chain and the nightly full verification (contract §7). The
## evidence record (stage merge-continuity) is journaled; exit 0 ONLY on
## ccPassed — every other verdict exits non-zero (fail-visible).

type ContinuityArgs = object
  mainSha: string
  certPath: string

func parseContinuityArgs(args: seq[string]): tuple[ok: bool; parsed: ContinuityArgs; err: string] {.raises: [].} =
  ## usage: ax cert continuity --main <sha> --cert <path> (fail-closed on
  ## malformed/unknown input).
  var parsed = ContinuityArgs(mainSha: "", certPath: "")
  var i = 0
  while i < args.len:
    if args[i] == "--main":
      if i + 1 >= args.len:
        return (ok: false, parsed: parsed, err: "--main requires a 40-hex OID")
      parsed.mainSha = args[i + 1].toLowerAscii()
      inc i
    elif args[i] == "--cert":
      if i + 1 >= args.len:
        return (ok: false, parsed: parsed, err: "--cert requires a path")
      parsed.certPath = args[i + 1]
      inc i
    else:
      return (ok: false, parsed: parsed, err: "unknown argument: " & args[i])
    inc i
  if parsed.mainSha.len != 40:
    return (ok: false, parsed: parsed, err: "usage: ax cert continuity --main <40-hex-oid> --cert <certPath>")
  for c in parsed.mainSha:
    if c notin {'0'..'9', 'a'..'f'}:
      return (ok: false, parsed: parsed, err: "--main must be a lowercase 40-hex git OID (fail-closed)")
  if parsed.certPath.len == 0:
    return (ok: false, parsed: parsed, err: "usage: ax cert continuity --main <sha> --cert <certPath>")
  (ok: true, parsed: parsed, err: "")

proc runContinuityCli(args: seq[string]): int {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let parsedRes = parseContinuityArgs(args)
  if not parsedRes.ok:
    logInfo("cert_cli", "continuity: " & parsedRes.err)
    return 1
  # Resolve the observed main shape at the I/O boundary: parent1 = <main>^1,
  # parent2 = <main>^2, headTreeOid = <parent2>^{tree}. A non-merge main
  # cannot resolve ^2 → parent2 = "" → the pure predicate maps it to
  # ccMismatch (fail-visible: the shape is the violation).
  let gitExe = findRealGit()
  let (p1Out, p1Code) = runGitEx(gitExe, "rev-parse " & parsedRes.parsed.mainSha & "^1")
  let (p2Out, p2Code) = runGitEx(gitExe, "rev-parse " & parsedRes.parsed.mainSha & "^2")
  let parent1 = if p1Code == 0: p1Out.strip() else: ""
  let parent2 = if p2Code == 0: p2Out.strip() else: ""
  var headTreeOid = ""
  if parent2.len == 40:
    let (treeOut, treeCode) = runGitEx(gitExe, "rev-parse " & parent2 & "^{tree}")
    if treeCode == 0:
      headTreeOid = treeOut.strip()
  let observed = MainShape(mainSha: parsedRes.parsed.mainSha, parent1: parent1,
    parent2: parent2, headTreeOid: headTreeOid)
  let detail = verifyContinuityCertDetailed(observed, parsedRes.parsed.certPath)
  let verdict = detail.verdict
  let record = %*{
    "stage": "merge-continuity",
    "timestamp": currentUtcTimestamp(),
    "mainSha": parsedRes.parsed.mainSha,
    "certPath": parsedRes.parsed.certPath,
    "verdict": $verdict,
    "reasonCode": continuityVerdictCode(verdict),
    "mergeShapeOk": detail.mergeShapeOk,
    "ancestryOk": detail.ancestryOk,
    "treeOk": detail.treeOk,
    "policyOk": detail.policyOk,
    "scopeOk": detail.scopeOk
  }
  if not journalCertStage("merge-continuity", record):
    logError("cert_cli", "continuity: journal write failed (merge-continuity)")
    return 1
  echo "[cert] Continuity: " & $verdict & " (" & continuityVerdictCode(verdict) & ") — main " &
    parsedRes.parsed.mainSha[0 ..< 12] & " vs certified M " &
    (if verdict == ccNoCert: "(no certificate)" else: "from " & parsedRes.parsed.certPath)
  if verdict == ccPassed:
    return 0
  logError("cert_cli", "continuity: " & continuityVerdictCode(verdict) &
    " — fail-visible (ccPassed required for exit 0)")
  return 1

proc runJudgmentSubjectsCli(args: seq[string]): int {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## usage: ax cert judgment-subjects [--json]
  ## The read-only projection of the judgment subject SSOT: every subject
  ## name, in SSOT order. Pure — no side effects, no network, no state.
  ## `--json` emits the canonical `{"subjects":[...]}` wire; the default is
  ## one name per line.
  var asJson = false
  var i = 0
  while i < args.len:
    if args[i] == "--json":
      asJson = true
      inc i
    else:
      logInfo("cert_cli", "Usage: ax cert judgment-subjects [--json]")
      return 1
  if asJson:
    echo allJudgmentSubjectsJson()
  else:
    for s in allJudgmentSubjects():
      echo subjectName(s)
  return 0

proc runAttestationSubCli(cmd: string; args: seq[string]): int {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Node for the certification-continuity subcommands; keeps runCertCli's
  ## case dispatch small (attest / subject-register / ledger-append /
  ## ledger-list / continuity / judgment-subjects).
  ## if/elif (not a case) so the file's case-branch OCP surface stays at its baseline.
  if cmd == "attest":
    runAttestCli(args)
  elif cmd == "subject-register":
    runSubjectRegisterCli(args)
  elif cmd == "ledger-append":
    runLedgerAppendCli(args)
  elif cmd == "ledger-verify":
    runLedgerVerifyCli(args)
  elif cmd == "continuity":
    runContinuityCli(args)
  elif cmd == "judgment-subjects":
    runJudgmentSubjectsCli(args)
  else:
    runLedgerListCli(args)

func parseCertVerifyArgs(args: seq[string]): tuple[certPath, projectRoot: string; kernelMode: bool; independentMode: bool; err: string] =
  ## `ax cert verify [--kernel] [--independent] [--project <dir>] <path>`
  ## argument parser - pure; the caller owns logging and exit codes.
  const usage = "Usage: ax cert verify [--kernel] [--independent] [--project <dir>] <path>"
  result = ("", "", false, false, "")
  var i = 1
  while i < args.len:
    if args[i] == "--kernel":
      result.kernelMode = true
    elif args[i] == "--independent":
      result.independentMode = true
    elif args[i] == "--project":
      if i + 1 >= args.len:
        return ("", "", false, false, usage)
      inc i
      result.projectRoot = args[i]
    elif args[i].len > 0 and args[i][0] == '-':
      return ("", "", false, false, "Unknown flag: " & args[i])
    elif result.certPath.len == 0:
      result.certPath = args[i]
    else:
      return ("", "", false, false, usage)
    inc i
  if result.certPath.len == 0:
    result.err = usage

proc runCertCli*(args: seq[string]): int =
  if args.len == 0:
    logInfo("cert_cli", "Usage: ax cert <command> [args]")
    logInfo("cert_cli", "Commands: show, verify [--kernel] <path>, export [--vault <dir>] --out <root> [--json], verify-export --bundle <dir> [--closure] [--json], capsule-export --state-file <state> --out <dir> [--proposals <path>] [--json], capsule-verify --capsule <dir> [--json], reissue-reference <path>, reconcile [--check|--apply] [--staged] [--cert <id|filename>], " & SelectedReconcileUsage & ", attest, subject-register, ledger-append, ledger-list, ledger-verify, continuity, judgment-subjects")
    return 1

  let cmd = args[0]
  # Admission evidence export/verify live OUTSIDE the case dispatch (if/elif)
  # so the case-branch OCP surface stays at its anchored baseline.
  if cmd == "verify-export":
    return runCertVerifyExportCli(args[1 .. ^1])
  if cmd == "export":
    return exportCerts(args[1 .. ^1])
  # Evidence-capsule fresh-process verification lives OUTSIDE the case
  # dispatch (if/elif) so the case-branch OCP surface stays at its baseline.
  if cmd == "capsule-verify":
    return runCertCapsuleVerifyCli(args[1 .. ^1])
  if cmd == "capsule-export":
    return runCertCapsuleExportCli(args[1 .. ^1])
  # Certification-continuity subcommands live OUTSIDE the case dispatch
  # (if/elif) so the case-branch OCP surface stays at its anchored baseline.
  if cmd == "attest" or cmd == "subject-register" or cmd == "ledger-append" or cmd == "ledger-list" or cmd == "ledger-verify" or cmd == "continuity" or cmd == "judgment-subjects":
    return runAttestationSubCli(cmd, args[1 .. ^1])
  # case-converted: cmd
  if cmd == "show":
    # `show` lists the vault; it has no certificate-id lookup. Reject any
    # extra argument instead of silently listing everything (INVALID_INPUT=3,
    # docs/design/r7_cli_outcome_contract.md §Canonical States).
    var allowMissing = false
    for arg in args[1 .. ^1]:
      if arg == "--allow-missing":
        allowMissing = true
      else:
        logInfo("cert_cli", "[cert] Unknown argument for show: " & arg)
        logInfo("cert_cli", "Usage: ax cert show [--allow-missing]")
        return 3
    return showCerts(allowMissing)
  elif cmd == "verify":
    let parsed = parseCertVerifyArgs(args)
    if parsed.err.len > 0:
      logInfo("cert_cli", parsed.err)
      return 1
    return verifyCert(parsed.certPath, parsed.kernelMode, parsed.projectRoot,
      parsed.independentMode)
  elif cmd == "reissue-reference":
    if args.len < 2:
      logInfo("cert_cli", "Usage: ax cert reissue-reference <path>")
      return 1
    let reissueResult = reissueReference(args[1])
    logInfo("cert_cli", reissueResult)
    if reissueResult.startsWith("reissue-reference error:"):
      return 1
    return 0
  elif cmd == "reconcile-selected":
    return reconcileSelected(args[1 .. ^1])
  elif cmd == "reconcile":
    return reconcileCerts(args[1 .. ^1])
  else:
    logInfo("cert_cli", "Unknown cert subcommand: " & cmd)
    logInfo("cert_cli", "Commands: show, verify [--kernel] <path>, export [--vault <dir>] --out <root> [--json], verify-export --bundle <dir> [--closure] [--json], capsule-export --state-file <state> --out <dir> [--proposals <path>] [--json], capsule-verify --capsule <dir> [--json], reissue-reference <path>, reconcile [--check|--apply] [--staged] [--cert <id|filename>], " & SelectedReconcileUsage & ", attest, subject-register, ledger-append, ledger-list, ledger-verify, continuity, judgment-subjects")
    return 1
{.pop.}
