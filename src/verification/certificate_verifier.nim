import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [CatchableError].}

import std/json
import std/os
import std/osproc
import std/strutils
import std/algorithm
import core/crypto/hash_kernel
import core/results
import core/types/certificate_types
import core/types/verification_tier
import core/trusted/axiom_pragmas
import core/trusted/fingerprint_generator
import core/trusted/trust_commit
import core/proof/source_fingerprint
import core/utils/repo_root
import core/io/file_utils
import core/judge/lean_replay
import verification/canonical_json
import verification/certificate_identity
import verification/counterexample_replay
import verification/symbolic_test_synth
import verification/kernel_reexecution
import infrastructure/certificate_attestation
{.push raises: [].}

## Builtin axiom allowlist for kernel cert deep verification. THE canonical
## definition lives in core/judge/lean_replay.nim (a core-layer module, so the
## verification layer may import it): Lean 4.33.0 exposes three primitive
## axioms, and `funext` is a theorem over `Quot.sound`, not an axiom. Any
## recorded axiom outside this set (notably sorryAx/Lean.sorryAx)
## → fail-closed. docs/spec/lean_sorry_gate.md.
const leanCertBuiltinAxiomAllowlist* = canonicalAxiomAllowlist

proc certSourceHashMatchesSource*(cert: JsonNode; projectRoot: string): bool {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Fail-closed source-staleness check: the cert's `sourceHash` must equal
  ## computeStableSourceFingerprint of the CURRENT module file. Any missing,
  ## unreadable, or mismatched source → false (stale cert, §0.9).
  let certSourceHash = cert.getOrDefault("sourceHash").getStr("")
  if certSourceHash == "":
    return false
  let certModulePath = cert.getOrDefault("modulePath").getStr("")
  if certModulePath.len == 0:
    return false
  let repo = if projectRoot.len > 0: projectRoot else: resolveRepoRoot()
  # Nim's `/` (joinPath) does not discard the head for an absolute tail — it
  # concatenates ("usr/" / "/lib" == "usr/lib"). An absolute cert modulePath
  # already identifies the subject's module bytes and must not be re-rooted.
  let sourcePath =
    if isAbsolute(certModulePath): certModulePath
    else: repo / certModulePath
  let sourceContent = try: readFileSafe(sourcePath) except CatchableError: ""
  if sourceContent.len == 0:
    return false
  computeStableSourceFingerprint(sourceContent) == certSourceHash

# ─── Canonical Genuine Qualification Predicate ────────────────────────────────────

func negativeCertificateProblem*(cert: JsonNode): string {.raises: [], axiomDecision.} =
  ## Fail-closed evidence gate for a certRed negative certificate: the raw
  ## status must be exactly certRed, solverStatus must be sat, and
  ## counterExample must be a non-empty string array that passes the shared
  ## language-neutral witness validator and binds the certificate's own
  ## modulePath::functionName target. "" = valid.
  if cert.isNil or cert.kind != JObject:
    return "certificate is not a JSON object"
  if cert.getOrDefault("status").getStr("") != "certRed":
    return "negative certificate status must be certRed"
  if cert.getOrDefault("solverStatus").getStr("") != "sat":
    return "certRed requires solverStatus=sat"
  let cx = cert.getOrDefault("counterExample")
  if cx.isNil or cx.kind != JArray or cx.len == 0:
    return "certRed requires a non-empty counterExample witness array"
  var lines: seq[string] = @[]
  for item in cx.items:
    if item.kind != JString:
      return "counterExample entries must be strings"
    lines.add item.getStr("")
  let witnessProblem = propositionDisprovedPayloadProblem(lines)
  if witnessProblem.len > 0:
    return "counterExample witness invalid: " & witnessProblem
  let targetLine = "witness.target=" &
    cert.getOrDefault("modulePath").getStr("") & "::" &
    cert.getOrDefault("functionName").getStr("")
  var targetBound = false
  for line in lines:
    if line == targetLine:
      targetBound = true
      break
  if not targetBound:
    return "counterExample witness target does not match certificate modulePath::functionName"
  ""

func leanProvenanceConsistent*(cert: JsonNode): bool {.raises: [], axiomDecision(id = "DECISION-CERT-PROVENANCE-01", reason = "A certLeanVerified claim must name the Lean engine and its Lean toolchain pin, and must not claim a Z3 execution", adr = "docs/spec/provenance_contract_v3.md", introduced = "v34-ws-a").} =
  ## A forged Lean-only certificate must not be accepted as deep truth merely
  ## because its status string says certLeanVerified. Missing legacy provenance
  ## is left to the status/evidence gate; present provenance must be coherent.
  if cert.isNil or cert.kind != JObject:
    return false
  let certStatus = cert.getOrDefault("status").getStr("")
  if certStatus == "certRed":
    return negativeCertificateProblem(cert).len == 0
  if certStatus != "certLeanVerified":
    return true
  let inv = cert.getOrDefault("solverInvocation")
  if not inv.isNil and inv.kind == JObject:
    let engine = inv.getOrDefault("engine").getStr("")
    if engine.len > 0 and engine != "lean":
      return false
    let version = inv.getOrDefault("version").getStr("")
    let identity = cert.getOrDefault("toolchainIdentity")
    let leanPin =
      if not identity.isNil and identity.kind == JObject:
        identity.getOrDefault("lean").getStr("")
      else:
        ""
    if version.len > 0 and leanPin.len > 0 and version != leanPin:
      return false
  let meta = cert.getOrDefault("solverMeta")
  if not meta.isNil and meta.kind == JObject and
      meta.getOrDefault("z3Executed").getBool(false):
    return false
  true

proc isDeepVerified*(cert: JsonNode; certPath: string;
    entry: RuntimeAxiomEntry; projectRoot: string): DeepVerificationCode {.nimcall, raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## # CANONICAL: isDeepVerified is the SINGLE SOURCE OF TRUTH for deep verification.
  ## All VKD numerators MUST route here via proof_integrity.isDeepVerified.
  ## Zero-Trust Deep Verification — kernel/empirical 분기 포함.
  if cert.isNil or cert.kind != JObject:
    return dvcFileNotFound

  let certFingerprint = cert.getOrDefault("fingerprint").getStr("")

  # 1. CAS-based fingerprint verification (Zero-Trust)
  let irHash = cert.getOrDefault("irHash").getStr("")
  if irHash.len == 0:
    return dvcTamperedStatus  # Legacy/corrupted cert
  # leanProposition may be empty for UAP-generated certs — use irHash only
  let leanProp = cert.getOrDefault("leanProposition").getStr("")
  let currentFp = computeVerificationFingerprint(irHash, leanProp)
  if currentFp == "" or currentFp != certFingerprint:
    return dvcFingerprintMismatch

  # 1.b Source-staleness check — compatibility axis, NOT integrity.
  # A mismatched sourceHash means the cert was produced against a
  # different version of the source (stale toolchain / execution contract).
  # The artifact itself is structurally valid; it is merely not current
  # product truth.  dvcNotCurrent distinguishes this from genuine
  # integrity violations (dvcFingerprintMismatch for crypto tampering).
  if not certSourceHashMatchesSource(cert, projectRoot):
    return dvcNotCurrent

  # 2. 커널(Formal) / 일반(Empirical) 분기
  if entry.isKernel:
    # Accept Lean-only verification (certLeanVerified) without requiring smtlib2
    let leanVerified = cert{"solverMeta"}{"leanCompilerVerified"}.getBool(false)
    let smtlib2 = cert.getOrDefault("smtlib2").getStr("")
    let leanSource = cert.getOrDefault("leanSource").getStr("")
    if not leanVerified and smtlib2.len == 0:
      return dvcSmtMissing
    # Fail-closed sorry gate. VS-188 Phase 1: enforce the allowlist whenever a
    # leanSource is bound — previously this gate ran only for pure-Lean certs
    # (smtlib2.len == 0), so subject-continuity certs (leanSource + smtlib2)
    # never reached INV-6. An empty recorded set is legitimate ONLY when the
    # cert carries an observation that proves the kernel observed it (the
    # observation is validated below and in the closure gate); a legacy
    # pure-Lean cert with no recorded set stays dvcNotCurrent.
    if leanSource.len > 0:
      var names: seq[string] = @[]
      let axiomsNode = cert.getOrDefault("axiomsUsed")
      if axiomsNode != nil and axiomsNode.kind == JArray:
        for ax in axiomsNode.items:
          let name = ax.getStr("")
          if name.len > 0 and name notin names:
            names.add(name)
      for ax in names:
        if ax == "sorryAx" or ax == "Lean.sorryAx":
          return dvcLeanNotVerified
        if not isCanonicalAxiom(ax):
          return dvcLeanNotVerified
      if names.len == 0 and cert{"observation"}.isNil and
          leanVerified and smtlib2.len == 0:
        # Legacy pure-Lean artifact: the producing toolchain did not record
        # the observed axiom set. Structurally valid but not current product
        # truth — dvcNotCurrent, never a green claim.
        return dvcNotCurrent
  # NOTE: the `passed` field was a legacy artifact from an earlier writer
  # (writeCertificateFromUapResult) that never emitted it.  The current
  # canonical evidence representation (solverStatus/smtlib2/solverMeta)
  # fully expresses the same meaning via the P0 statusConsistentWithEvidence
  # gate below, so the `passed` gate is pure legacy redundancy.

  # 3. 화이트리스트 상태 검증 (genuine only; NoObligation-derived/csbPseudo are excluded;
  # certDualVerified is mapped to certGreen via tierToStatusString, never standalone)
  let status = cert.getOrDefault("status").getStr("")
  let parsedStatus = parseCertificateStatus(status)
  if parsedStatus notin {certGreen, certZ3Candidate, certLeanVerified, certDualVerified, certVerifiedAxiom, certRed}:
    return dvcTamperedStatus
  # VS-188 Phase 1: a subject-continuity certGreen/dual-verified claim is a
  # claim about a FRESH kernel observation. Without a recorded, self-consistent,
  # dual-passing observation bound to the cert's own leanSource/smtlib2, the
  # status is stronger than its evidence → tampered (existing result value).
  # Scope: the subject-continuity contract only — legacy UAP certs (no `kind`)
  # keep their pre-VS-188 deep-verification semantics, and are never upgraded
  # to a fresh-verification claim (their legacy shape is classified elsewhere).
  if parsedStatus in {certGreen, certDualVerified} and
      cert.getOrDefault("kind").getStr("") == "subject-continuity":
    let observationNode = cert{"observation"}
    if observationNode.isNil or observationNode.kind != JObject:
      return dvcTamperedStatus
    let parsedObservation = parseKernelObservation(observationNode)
    if parsedObservation.isErr:
      return dvcTamperedStatus
    if not isPassingKernelObservation(parsedObservation.get,
        cert.getOrDefault("leanSource").getStr(""),
        cert.getOrDefault("smtlib2").getStr("")):
      return dvcTamperedStatus
  # P0 invariant: status must not be stronger than evidence.
  # certGreen without dual Z3∧Lean evidence → tampered.
  if not statusConsistentWithEvidence(cert):
    return dvcTamperedStatus
  # A Lean-only claim must describe the Lean execution it claims. This rejects
  # the historical shape engine="lean" + version=<Z3 pin> / z3Executed=true.
  if not leanProvenanceConsistent(cert):
    return dvcTamperedStatus

  dvcSuccess

# ─── R4: Certificate trust closure (v1 contract — local replay-bound artifact) ────
#
# Verify(C) = deep 4-stage check + identityDigest recompute + journal binding:
#   1. existing isDeepVerified stages (fingerprint / source staleness / kernel-
#      sorry / status whitelist) — reused unchanged
#   2. identityDigest recompute from the certificate fields (tamper in any field
#      covered by the identity changes the digest → FAIL)
#   3. trustCommitId ↔ journal: the cert must reference an existing, replay-
#      valid TrustCommit journal record (v1 local replay-bound contract); a
#      missing journal or missing binding → JOURNAL_REQUIRED (exit 2)
#   4. ReplayInputs(C) == ReplayInputs(Journal): sourceHash/irHash/solverStatus/
#      policyId extracted from the cert must equal the values stored in the
#      journal claim (blocks cert A + journal B mismatches)
#   5. Replay equality: H(certSemanticProjection) == H(journalClaimSemanticProjection)

type
  CertClosureStatus* = enum
    ccsPass                  ## all trust-closure stages passed
    ccsNotCurrent            ## artifact is valid but not current product truth (toolchain/lineage mismatch)
    ccsMalformed             ## file unreadable / not a JSON object
    ccsNotDeepVerified       ## isDeepVerified stage failed (structural/crypto integrity violation)
    ccsIdentityDigestMismatch## recomputed identityDigest differs from stored
    ccsJournalBindingAbsent  ## cert carries no trustCommitId
    ccsJournalRequired       ## trustCommitId set but journal record missing
    ccsProvenanceUnqualified ## journal record is legacy-unverified (no current provenance qualification)
    ccsReplayInputMismatch   ## cert/journal replay inputs disagree
    ccsReplayMismatch        ## semantic projection hash differs (H(pS) != H(pS'))
    ccsAttestationInvalid    ## attestation block present but fails Ed25519 check

  CertClosureResult* = object
    status*: CertClosureStatus
    detail*: string
    replayMatched*: bool
    semanticHash*: string

func solverMetaProjection(node: JsonNode): string {.raises: [].} =
  ## Deterministic projection of the solverMeta evidence block (vacuity, lean
  ## compiler verification, z3 execution, solver provenance). Sorted keys with
  ## "k=v" pairs — immune to the writer's emission order, yet any evidence
  ## tampering changes the projection. Absent/malformed meta projects to "".
  let meta = node.getOrDefault("solverMeta")
  if meta.isNil or meta.kind != JObject:
    return ""
  var parts: seq[string]
  for k, v in meta.pairs:
    parts.add(k & "=" & $v)
  parts.sort()
  parts.join(";")

func certSemanticProjection(node: JsonNode): string {.raises: [].} =
  ## Canonical semantic projection of a certificate for replay equality.
  ## Field order is fixed; absent fields project as "". trustCommitId is
  ## intentionally excluded — the journal record cannot carry its own id.
  ## solverMeta is projected deterministically so evidence-block tampering
  ## (vacuity / lean-compiler flags) breaks replay equality.
  let fields = [
    node.getOrDefault("status").getStr(""),
    node.getOrDefault("reason").getStr(""),
    node.getOrDefault("verificationTier").getStr(""),
    node.getOrDefault("sourceHash").getStr(""),
    node.getOrDefault("irHash").getStr(""),
    node.getOrDefault("solverStatus").getStr(""),
    node.getOrDefault("policyId").getStr(""),
    node.getOrDefault("modulePath").getStr(""),
    node.getOrDefault("functionName").getStr(""),
    # #246: the replay identity must cover the CLAIMED SEMANTICS, not only the
    # hashes of its inputs. Without these, an attestation-less certificate whose
    # `leanProposition` / `leanSource` was swapped (with sourceHash/irHash
    # recomputed) still projected identically to its journal claim and replayed
    # PASS. theoremName is included for the same reason: the theorem the proof
    # establishes is part of what was certified.
    node.getOrDefault("leanProposition").getStr(""),
    node.getOrDefault("propositionHash").getStr(""),
    node.getOrDefault("leanSource").getStr(""),
    node.getOrDefault("leanSourceHash").getStr(""),
    node.getOrDefault("theoremName").getStr(""),
    solverMetaProjection(node)
  ]
  sha256Hex(fields.join("|"))

func observationProjection(node: JsonNode): string {.raises: [].} =
  ## Canonical projection of the signed observation block: key order cannot
  ## affect the comparison, but any value change does. Absent projects to "".
  let observation = node{"observation"}
  if observation.isNil:
    return ""
  canonical_json.canonicalJsonString(observation)

func sameReplayInputs(certNode, journalClaim: JsonNode): bool {.raises: [].} =
  ## Replay input identity consistency (R4 §4): the inputs used for replay —
  ## sourceHash, irHash, solverStatus, policyId — must be identical between the
  ## certificate and the journal claim it points at. A mismatch means the cert
  ## was re-bound to a foreign journal (cert A + journal B) or the journal was
  ## replayed with different inputs. VS-188 Phase 1: the observation block and
  ## its digest are replay inputs too — a cert whose observation was altered
  ## after minting can never replay against the journaled claim.
  # #246: the proposition/source digests are replay inputs too. A cert whose
  # claimed semantics differ from the journaled claim is a DIFFERENT subject,
  # not a replay of the same one.
  for key in ["sourceHash", "irHash", "solverStatus", "policyId",
              "propositionHash", "leanSourceHash"]:
    if certNode.getOrDefault(key).getStr("") != journalClaim.getOrDefault(key).getStr(""):
      return false
  if observationProjection(certNode) != observationProjection(journalClaim):
    return false
  if certNode.getOrDefault("observationDigest").getStr("") !=
      journalClaim.getOrDefault("observationDigest").getStr(""):
    return false
  true

func subjectObservationProblem(node: JsonNode): string {.raises: [].} =
  ## "" = the subject-continuity observation block is self-consistent AND the
  ## recorded derived facts are exactly what that observation implies. Any
  ## mismatch — absent block, tampered axiom set, digest that does not bind the
  ## block, or a kernel/status claim the observation does not support — is a
  ## fail-closed reason. Non-subject certs return "" (their gates are the
  ## legacy deep-verification stages).
  if node.getOrDefault("kind").getStr("") != "subject-continuity":
    return ""
  let observationNode = node{"observation"}
  if observationNode.isNil or observationNode.kind != JObject:
    return "subject-continuity certificate carries no observation (fail-closed)"
  let parsed = parseKernelObservation(observationNode)
  if parsed.isErr:
    return "observation block: " & parsed.error
  let observation = parsed.get
  let leanSource = node.getOrDefault("leanSource").getStr("")
  let smtlib2 = node.getOrDefault("smtlib2").getStr("")
  if leanSource.len == 0 or smtlib2.len == 0:
    return "subject-continuity certificate lacks leanSource/smtlib2 (fail-closed)"
  let problem = kernelObservationValidationError(observation, leanSource, smtlib2)
  if problem.len > 0:
    return "observation: " & problem
  if not isPassingKernelObservation(observation, leanSource, smtlib2):
    return "observation is not a dual-kernel pass (fail-closed)"
  let storedDigest = node.getOrDefault("observationDigest").getStr("")
  if storedDigest.len == 0 or storedDigest != kernelObservationDigest(observation):
    return "observationDigest does not bind the recorded observation (fail-closed)"
  # Derived facts, all signed: they must be exactly the observation's
  # implications, so a post-mint edit of one without the other is rejected.
  if not node.getOrDefault("trusted").getBool(false):
    return "trusted=false contradicts a provenance-anchored mint (fail-closed)"
  if not node.getOrDefault("verified").getBool(false):
    return "verified=false contradicts a dual-passing observation (fail-closed)"
  if not node.getOrDefault("kernel").getBool(false):
    return "kernel=false contradicts a passing Lean observation (fail-closed)"
  if node.getOrDefault("status").getStr("") != "certGreen":
    return "status is not the observation-derived certGreen (fail-closed)"
  if node.getOrDefault("solverStatus").getStr("") != "unsat":
    return "solverStatus is not the observation-derived unsat (fail-closed)"
  if node.getOrDefault("reason").getStr("") != "dual-verified":
    return "reason is not the observation-derived dual-verified (fail-closed)"
  if node.getOrDefault("verificationTier").getStr("") != "dual-verified":
    return "verificationTier is not the observation-derived dual-verified (fail-closed)"
  if node.getOrDefault("winningStrategy").getStr("") != "lean-replay":
    return "winningStrategy is not the observation-derived lean-replay (fail-closed)"
  if node.getOrDefault("theoremName").getStr("") != observation.lean.theoremName:
    return "theoremName does not match the observation (fail-closed)"
  if node.getOrDefault("leanSourceDigest").getStr("") != observation.lean.leanSourceDigest:
    return "leanSourceDigest does not match the observation (fail-closed)"
  if node.getOrDefault("smtlib2Digest").getStr("") != sha256Hex(smtlib2):
    return "smtlib2Digest does not bind the certificate's smtlib2 (fail-closed)"
  if node.getOrDefault("z3QueryDigest").getStr("") != observation.z3.queryDigest:
    return "z3QueryDigest does not match the observation (fail-closed)"
  if node.getOrDefault("z3OptionsDigest").getStr("") != observation.z3.optionsDigest:
    return "z3OptionsDigest does not match the observation (fail-closed)"
  if node.getOrDefault("z3BinaryDigest").getStr("") != observation.z3.binaryDigest:
    return "z3BinaryDigest does not match the observation (fail-closed)"
  if node.getOrDefault("verificationMode").getStr("") != observation.verificationMode:
    return "verificationMode does not match the observation (fail-closed)"
  var recordedAxioms: seq[string] = @[]
  let axiomsNode = node.getOrDefault("axiomsUsed")
  if axiomsNode.isNil or axiomsNode.kind != JArray:
    return "axiomsUsed missing (fail-closed)"
  for axiom in axiomsNode.items:
    if axiom.kind != JString:
      return "axiomsUsed element is not a string (fail-closed)"
    recordedAxioms.add axiom.getStr()
  if normalizeAxiomSet(recordedAxioms) != normalizeAxiomSet(observation.lean.axiomSet):
    return "axiomsUsed does not match the observed axiom set (fail-closed)"
  if node.getOrDefault("leanProposition").getStr("") != observation.lean.theoremName:
    return "leanProposition does not name the observed theorem (fail-closed)"
  ## Provenance axis: `trusted=true` is an assertion about a run/artifact
  ## anchor. The anchor itself must be recorded. Two shapes exist and both are
  ## validated for what they actually claim:
  ##   * admission anchor — carries GitHub run identity (any of the seven
  ##     fields below). Then ALL seven fields + prNumber must be complete and
  ##     prHeadSha must equal the certified headSha.
  ##   * chain-local anchor — the legacy full-attest CLI surface. It carries
  ##     no run identity, so it cannot support an admission claim; it is
  ##     validated as a presence-only marker (source/scheme). Requiring the
  ##     admission shape here would reject legitimate local mints, and
  ##     accepting the marker as run identity would over-claim — the capsule
  ##     verifier is the authority that requires the full admission anchor.
  let anchor = node{"provenanceAnchor"}
  if anchor.isNil or anchor.kind != JObject or anchor.len == 0:
    return "trusted=true but provenanceAnchor is absent (fail-closed)"
  var admissionFields = 0
  for key in ["mergeSha", "mergeTreeDigest", "toolCommit", "prHeadSha",
              "runId", "runAttempt", "artifact"]:
    let v = anchor.getOrDefault(key)
    if v.isNil:
      continue
    if v.kind != JString or v.getStr("").len == 0:
      return "provenanceAnchor." & key & " present but not a non-empty string (fail-closed)"
    admissionFields.inc
  if admissionFields > 0:
    for key in ["mergeSha", "mergeTreeDigest", "toolCommit", "prHeadSha",
                "runId", "runAttempt", "artifact"]:
      let v = anchor.getOrDefault(key)
      if v.isNil or v.kind != JString or v.getStr("").len == 0:
        return "provenanceAnchor." & key & " missing (fail-closed)"
    if anchor.getOrDefault("prNumber").kind != JInt:
      return "provenanceAnchor.prNumber missing (fail-closed)"
    if anchor.getOrDefault("prHeadSha").getStr("") !=
        node.getOrDefault("headSha").getStr(""):
      return "provenanceAnchor.prHeadSha does not match the certified headSha (fail-closed)"
  else:
    if anchor.getOrDefault("source").getStr("").len == 0 or
        anchor.getOrDefault("scheme").getStr("").len == 0:
      return "chain-local provenanceAnchor lacks source/scheme (fail-closed)"
  ""

proc verifyCertificateClosureNode*(
  certNode: JsonNode; certPath: string; projectRoot: string;
  expectedJournalDigest: string = ""; requireJournal: bool = true
): CertClosureResult {.raises: [CatchableError], axiomEffect: IOEffect, tags: [IOEffect, RootEffect, AxiomIOEffect].} =
  ## v1 certificate trust closure over an in-memory certificate node — the
  ## single shared implementation behind two thin adapters: the file adapter
  ## `verifyCertificateClosure` (`ax cert verify`) and the in-memory
  ## journal-claim adapter (cert_reconcile.verifyJournalClaimClosure).
  ## Fail-closed: any absent/mismatched element fails verification.
  ## `certPath` is the certificate origin identifier (real path from the file
  ## adapter, "journal:<commitId>" from the journal adapter); it is forwarded
  ## to isDeepVerified, whose certPath parameter is never read, so both
  ## adapters see identical closure semantics.
  ## requireJournal = false is the journal-free independent mode: deep
  ## verification, identityDigest recompute, attestation and observation
  ## consistency all still run; only the local journal binding/replay stage
  ## is skipped (provenance authenticity is not established by this mode).
  # Reuse the existing deep-verification predicate (fingerprint / source
  # staleness / kernel-sorry / status whitelist).
  let entry = RuntimeAxiomEntry(
    name: certNode.getOrDefault("functionName").getStr(""),
    sourcePath: certNode.getOrDefault("modulePath").getStr(""),
    isKernel: certNode.getOrDefault("kernel").getBool(false),
    irHash: certNode.getOrDefault("irHash").getStr("")
  )
  let root = if projectRoot.len > 0: projectRoot else: resolveRepoRoot()
  let dv = isDeepVerified(certNode, certPath, entry, root)
  if dv == dvcNotCurrent:
    # Currentness check returned dvcNotCurrent before identity, attestation,
    # journal, and replay checks. This is not a validity or integrity verdict.
    return CertClosureResult(status: ccsNotCurrent,
      detail: "currentness check returned " & $dv &
        " (not current product truth); identity, attestation, journal, and replay checks were not run")
  if dv != dvcSuccess:
    return CertClosureResult(status: ccsNotDeepVerified, detail: "deep verification failed: " & $dv)

  let featureProblem = featureScopeProblem(certNode)
  if featureProblem.len > 0:
    return CertClosureResult(status: ccsIdentityDigestMismatch,
      detail: "feature scope extension invalid (fail-closed): " & featureProblem)

  let claimProblem = claimBindingProblem(certNode)
  if claimProblem.len > 0:
    return CertClosureResult(status: ccsIdentityDigestMismatch,
      detail: "claim binding extension invalid (fail-closed): " & claimProblem)

  let languageProblem = languageIdentityProblem(certNode)
  if languageProblem.len > 0:
    return CertClosureResult(status: ccsIdentityDigestMismatch,
      detail: "language identity extension invalid (fail-closed): " & languageProblem)

  # Recompute identityDigest via the SHARED canonical semantic-state function
  # (START-D). v3IdentityFromJson reads the 12 identity fields from the JSON and
  # projects them through the same compV3Identity/V3IdentityState the writer uses,
  # so the field set/order is a single source of truth and cannot drift. Runs only
  # AFTER isDeepVerified (above) has validated sourceHash/status, so a tampered
  # JSON value cannot be "self-blessed" by hashing the same wrong value on both
  # sides.
  let rebuilt = v3IdentityFromJson(certNode)
  let storedDigest = certNode.getOrDefault("identityDigest").getStr("")
  if storedDigest.len == 0 or rebuilt != storedDigest:
    return CertClosureResult(
      status: ccsIdentityDigestMismatch,
      detail: "identityDigest recompute mismatch (stored: '" & storedDigest & "')")

  # Certificate vault key binding (#1731). The certificate's semantic identity
  # is identityDigest (recomputed above); its ADDRESS identity in a vault is
  # the composite vault key H(irHash || modulePath || functionName). A body
  # produced under the vault-key contract (marker certificateVaultContract ==
  # certvault-v1) must declare exactly that key and must live under
  # `<key>.json` whenever the origin is a vault address (64-hex basename). A
  # pre-#1731 body (no marker) is read in the dual-read window: its legacy
  # `<irHash>.json` name and the composite name are both accepted; any other
  # vault address fails closed. The content itself binds modulePath and
  # functionName either way, so a wrong-target substitution still fails the
  # deep-verify/identity checks above and below.
  let irHashField = certNode.getOrDefault("irHash").getStr("")
  let hasMarker = certificateHasVaultKeyMarker(certNode)
  if irHashField.len > 0 or hasMarker:
    let canonicalVaultKey = certificateVaultKey(certNode)
    if canonicalVaultKey.len == 0:
      return CertClosureResult(status: ccsIdentityDigestMismatch,
        detail: "certificate vault key is unmeasurable (fail-closed)")
    if hasMarker:
      let declaredKey = certNode.getOrDefault("certificateVaultKey").getStr("")
      if declaredKey != canonicalVaultKey:
        return CertClosureResult(status: ccsIdentityDigestMismatch,
          detail: "certificateVaultKey does not match the canonical composite key of this certificate")
    let fileName = extractFilename(certPath)
    if fileName.endsWith(".json"):
      let stem = fileName[0 ..< fileName.len - 5]
      if stem.len == 64 and isCanonicalSha256Hex(stem):
        let addressOk =
          if hasMarker: stem == canonicalVaultKey
          else: stem == irHashField or stem == canonicalVaultKey
        if not addressOk:
          return CertClosureResult(status: ccsIdentityDigestMismatch,
            detail: "certificate vault filename does not match the certificate identity (fail-closed)")

  # Attestation stage: an Ed25519 signature over the deterministic payload
  # (RFC 8785 canonical JSON minus the attestation block) MUST verify when an
  # attestation block is present; absent attestation passes for legacy certs
  # (verifyCertificateAttestation returns ok() for missing blocks). A present
  # but invalid block fails closed — the certificate claims an authority
  # binding it cannot back.
  let attCheck = verifyCertificateAttestation(certNode)
  if not attCheck.ok:
    return CertClosureResult(
      status: ccsAttestationInvalid,
      detail: "attestation verification failed: " & attCheck.err)

  # VS-188 Phase 1: a subject-continuity certificate must carry an observation
  # that is self-consistent, dual-passing, and the exact basis of every
  # recorded kernel/status claim. Missing or altered facts fail closed with
  # the EXISTING result value (no new verdict member).
  let observationProblem = subjectObservationProblem(certNode)
  if observationProblem.len > 0:
    return CertClosureResult(status: ccsNotDeepVerified,
      detail: "observation gate: " & observationProblem)

  if not requireJournal:
    return CertClosureResult(status: ccsPass, replayMatched: false,
      semanticHash: certSemanticProjection(certNode))

  # Journal binding: trustCommitId must exist and resolve to a durable commit.
  # The journal is the AXIOM product's own artifact — it must resolve at the
  # SAME root the writer used (`activeJournalRoot`: AXIOM_STATE_DIR when set,
  # else the repo anchor) even when `projectRoot` names an external subject
  # repo whose module bytes the source-staleness check above reads.
  let tcid = certNode.getOrDefault("trustCommitId").getStr("")
  if tcid.len == 0:
    return CertClosureResult(status: ccsJournalBindingAbsent,
      detail: "no trustCommitId — certificate lacks v1 journal binding")
  let journalRead = readCommit(activeJournalRoot(root), tcid, expectedJournalDigest)
  if not journalRead.ok:
    return CertClosureResult(
      status: ccsJournalRequired,
      detail: "journal commit '" & tcid & "' missing: " & journalRead.err &
              " — journal / replay artifacts required (v1 local replay-bound)")
  let commit = journalRead.value
  if not isProvenanceQualified(commit):
    return CertClosureResult(
      status: ccsProvenanceUnqualified,
      detail: "journal commit '" & tcid & "' is legacy-unverified (provenance-unqualified; revalidation required)")
  var journalClaim: JsonNode
  try:
    journalClaim = parseJson(commit.claim)
  except CatchableError:
    return CertClosureResult(status: ccsMalformed, detail: "journal claim is not valid JSON")

  # Replay input consistency: cert's recorded inputs must match the journal's.
  if expectedJournalDigest.len > 0:
    let issuedClaim = certNode.copy()
    for field in ["trustCommitId", "provenance", "attestation"]:
      issuedClaim.delete(field)
    if commit.kind != tcVerifiedProof or commit.solverInvocation != "batch-uap-loop" or
        commit.claim != commit.projection or issuedClaim != journalClaim:
      return CertClosureResult(status: ccsReplayInputMismatch, detail: "not the selected raw issuance claim")
  if not sameReplayInputs(certNode, journalClaim):
    return CertClosureResult(
      status: ccsReplayInputMismatch,
      detail: "replay inputs (sourceHash/irHash/solverStatus/policyId) differ between cert and journal")

  # Replay equality: H(pS) == H(pS′).
  let certHash = certSemanticProjection(certNode)
  let journalHash = certSemanticProjection(journalClaim)
  if certHash != journalHash:
    return CertClosureResult(
      status: ccsReplayMismatch,
      detail: "semantic projection mismatch: cert='" & certHash & "' journal='" & journalHash & "'")
  CertClosureResult(status: ccsPass, replayMatched: true,
    semanticHash: certHash)

proc verifyCertificateClosure*(
  certPath: string;
  projectRoot: string = "";
  requireJournal: bool = true
): CertClosureResult {.raises: [CatchableError], axiomEffect: IOEffect, tags: [IOEffect, RootEffect, AxiomIOEffect].} =
  ## v1 certificate trust closure — the single entry point for `ax cert verify`.
  ## File adapter: reads and parses the certificate, then delegates to
  ## verifyCertificateClosureNode. requireJournal = false selects the
  ## journal-free independent structural verification mode.
  if not fileExists(certPath):
    return CertClosureResult(status: ccsMalformed, detail: "certificate file not found")
  var certNode: JsonNode
  try:
    certNode = parseJson(readFile(certPath))
  except CatchableError as e:
    return CertClosureResult(status: ccsMalformed, detail: "malformed certificate JSON: " & e.msg)
  if certNode.isNil or certNode.kind != JObject:
    return CertClosureResult(status: ccsMalformed, detail: "certificate is not a JSON object")
  verifyCertificateClosureNode(certNode, certPath, projectRoot,
    requireJournal = requireJournal)

{.pop.}
# ---------------------------------------------------------------------------
# Source-grounded width-law replay (issue #1783)
# ---------------------------------------------------------------------------
# Runs the generated witness harness against the PINNED source module through
# the same source-grounded replay path used by confirmed counterexamples. The
# obligation/witness come from symbolic_test_synth.analyzeSourceWidthLaw (the
# actual source AST), never from a per-defect constructed model.

type
  GroundedWidthReplay* = object
    obligation*: WidthLawObligation
    record*: ReplayRecord
    report*: GroundedVerdictReport
    agreed*: bool
    diagnostics*: string

  GroundedSensitivityReport* = object
    ## Source-sensitivity evidence: the pinned source reproduces the witness
    ## (rvAgree), a fixed source makes the replay disagree (rvDisagree, no
    ## DISPROVED), and an optional mutated source still agrees (rvAgree).
    pinned*: GroundedWidthReplay
    fixed*: GroundedWidthReplay
    mutated*: GroundedWidthReplay
    sensitive*: bool
    completed*: bool    ## the sensitivity run reached its replay stage
    detail*: string

proc runGroundedWidthLawReplay*(subjectRepoRoot, sourcePath: string;
    obligation: WidthLawObligation; grounding: SpecGrounding;
    depSearchPaths: seq[string] = @[]): GroundedWidthReplay {.raises: [],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect,
    TimeEffect].} =
  ## Replays the witness generated from the obligation against the pinned
  ## source. Verdict/evidence semantics stay model-level (proofValidity
  ## UNKNOWN) unless a Lean-kernel proof exists.
  result.obligation = obligation
  let modulePath = ceReplayModulePath(subjectRepoRoot, sourcePath)
  let moduleName = if modulePath.len > 0: splitFile(modulePath).name else: ""
  let harnessRes = renderGroundedReplayHarness(obligation, moduleName)
  if not harnessRes.ok:
    result.record.verdict = rvUnavailable
    result.diagnostics = harnessRes.err
    result.report = decideGroundedVerdict(grounding, false, false, gvUnknown)
    return
  let cfg = ReplayConfig(
    subjectRepoRoot: subjectRepoRoot,
    subjectModulePath: modulePath,
    funcName: obligation.subjectFunction,
    paramNames: @[],
    inputLiterals: @[],
    postconditions: @[groundedWidthPostcondition(obligation)],
    harnessSource: harnessRes.value,
    depSearchPaths: depSearchPaths)
  let replay = runCounterexampleReplay(cfg)
  result.record = replay
  result.agreed = replay.verdict == rvAgree
  let ran = replay.verdict in {rvAgree, rvDisagree}
  result.report = decideGroundedVerdict(grounding, ran, result.agreed,
    gvUnknown)
  if not result.agreed:
    result.diagnostics = replay.diagnostics

proc readGroundedSource(root, sourcePath: string): string {.raises: [],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect,
    TimeEffect].} =
  let modulePath = ceReplayModulePath(root, sourcePath)
  if modulePath.len == 0: return ""
  try:
    readFile(modulePath)
  except CatchableError:
    ""

proc runGroundedWidthLawSensitivity*(pinnedRoot, pinnedSourcePath: string;
    fixedRoot, fixedSourcePath: string; funcName, fieldName: string;
    pinnedGrounding, fixedGrounding: SpecGrounding;
    depSearchPaths: seq[string] = @[]; mutatedRoot = "";
    mutatedSourcePath = ""): GroundedSensitivityReport {.raises: [],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect,
    TimeEffect].} =
  ## Source-grounded sensitivity check as part of the run: the pinned source
  ## must reproduce the witness, the fixed source must make replay disagree
  ## (no DISPROVED), and a mutated source (when supplied) must still agree.
  result.detail = "ok"
  let pinnedSrc = readGroundedSource(pinnedRoot, pinnedSourcePath)
  let pinnedOb = analyzeSourceWidthLaw(pinnedSrc, funcName, fieldName)
  if not pinnedOb.ok:
    result.detail = "pinned analysis failed: " & pinnedOb.err
    return
  # The agreement postcondition must be the concrete law on the observed value:
  # a collision echoes the residue witness (0) and violates the law
  # `observed == witnessHigh`; a fixed encoding echoes the boundary witness and
  # satisfies it. A boolean echo has no bv64 denotation and fails closed.
  result.completed = true
  # Nim resolves the LAST matching --path root, so each replay carries its own
  # subject root last (the caller's depSearchPaths never carry sibling roots).
  result.pinned = runGroundedWidthLawReplay(pinnedRoot, pinnedSourcePath,
    pinnedOb.value, pinnedGrounding, depSearchPaths & @[pinnedRoot])
  # Replay the pinned witness against the fixed source even when the fixed
  # source no longer narrows (NO_OBLIGATION): the observation itself decides.
  let fixedSrc = readGroundedSource(fixedRoot, fixedSourcePath)
  let fixedOb = analyzeSourceWidthLaw(fixedSrc, funcName, fieldName)
  result.fixed = runGroundedWidthLawReplay(fixedRoot, fixedSourcePath,
    pinnedOb.value, fixedGrounding, depSearchPaths & @[fixedRoot])
  var fixedNoDisproof = result.fixed.record.verdict == rvDisagree and
    result.fixed.report.verdict != gvDisproved
  if not fixedOb.ok and not fixedOb.err.startsWith("NO_OBLIGATION:"):
    # Fail-closed: a fixed source outside the recognised surface is not
    # admissible as fix-sensitivity evidence.
    fixedNoDisproof = false
    result.fixed.diagnostics = fixedOb.err
    result.detail = "fixed analysis failed: " & fixedOb.err
  elif not fixedOb.ok:
    result.fixed.diagnostics = fixedOb.err
  var mutatedOk = true
  if mutatedSourcePath.len > 0:
    # The mutated source must reproduce the SAME pinned witness.
    result.mutated = runGroundedWidthLawReplay(mutatedRoot,
      mutatedSourcePath, pinnedOb.value, pinnedGrounding,
      depSearchPaths & @[mutatedRoot])
    mutatedOk = result.mutated.record.verdict == rvAgree
    if not mutatedOk:
      result.detail = "mutated source did not reproduce the witness"
  result.sensitive = result.pinned.record.verdict == rvAgree and
    fixedNoDisproof and mutatedOk
  if not result.sensitive and result.detail == "ok":
    result.detail = "pinned=" & $result.pinned.record.verdict &
      " fixed=" & $result.fixed.record.verdict

# ---------------------------------------------------------------------------
# Automatic sensitivity controls (issue #1783)
# ---------------------------------------------------------------------------
# The claim-v2 replay adapter derives the fixed and mutated sensitivity
# controls from the pinned source itself (see
# symbolic_test_synth.deriveWidthLawControlSources). Each control is materialized
# as a temporary git-backed mirror of the subject tree: every entry is a
# symlink except the path components leading to the replayed module and the
# module file itself, which carries the control source. The pinned subject
# tree is never written and `.git` / dot entries are never mirrored. The
# controls are removed after the sensitivity run.

proc removeMirrorTree(dir: string) {.raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Removes a temporary mirror tree WITHOUT following directory symlinks:
  ## symlinked children are unlinked, real directories are recursed. The
  ## pinned subject tree is therefore never deleted through a mirror link.
  try:
    if symlinkExists(dir):
      removeFile(dir)
      return
    if not dirExists(dir): return
    for kind, path in walkDir(dir):
      if kind == pcDir:
        removeMirrorTree(path)
      else:
        removeFile(path)
    removeDir(dir)
  except CatchableError:
    discard  # axiom:best-effort(mirror cleanup; a leftover temp mirror is inert)

func validMirrorRelPath(rel: string): bool {.raises: [].} =
  ## Closed repo-relative path check for the mirrored module path: no empty,
  ## "." or ".." segments (the claim-v2 binding validator already rejects
  ## absolute paths, drive prefixes and ".."; this is the mirror's own guard).
  if rel.len == 0: return false
  for seg in rel.replace('\\', '/').split('/'):
    if seg.len == 0 or seg == "." or seg == "..": return false
  true

proc mirrorSubjectRoot(srcRoot, relPath, content, dstRoot: string): bool {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Materializes a symlink mirror of the subject tree with ONE replaced module
  ## file. Every sibling entry at every path component is a symlink; dot entries
  ## (including `.git`) are skipped; the path components leading to the module
  ## and the module file itself are real. The mirror is git-initialized by the
  ## caller so the replay adapter's subject-integrity binding can measure it.
  if not validMirrorRelPath(relPath): return false
  let parts = relPath.replace('\\', '/').split('/')
  removeMirrorTree(dstRoot)
  try:
    createDir(dstRoot)
  except CatchableError:
    return false
  var src = srcRoot
  var dst = dstRoot
  for i in 0 ..< parts.len:
    let name = parts[i]
    let leaf = i == parts.len - 1
    try:
      for kind, path in walkDir(src):
        let entryName = extractFilename(path)
        if entryName == name or entryName.startsWith("."):
          continue
        let target = dst / entryName
        if symlinkExists(target) or fileExists(target) or dirExists(target):
          continue
        createSymlink(path, target)
    except CatchableError:
      return false
    if leaf:
      try:
        writeFile(dst / name, content)
      except CatchableError:
        return false
    else:
      let nextSrc = src / name
      let nextDst = dst / name
      if not dirExists(nextSrc): return false
      try:
        createDir(nextDst)
      except CatchableError:
        return false
      src = nextSrc
      dst = nextDst
  true

proc initMirrorGit(root: string): bool {.raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Initializes the temporary mirror as a git repository so the replay
  ## adapter can bind subject git identity and worktree stability. Only the
  ## generated mirror path is passed to the shell (quoteShell); the pinned
  ## subject is read-only.
  let commands = [
    "git -C " & quoteShell(root) & " init -q",
    "git -C " & quoteShell(root) & " add -A",
    "git -C " & quoteShell(root) &
      " -c user.name=ax -c user.email=ax@test commit -q -m init"]
  for cmd in commands:
    try:
      let (outp, code) = execCmdEx(cmd,
        options = {poStdErrToStdOut, poUsePath})
      if code != 0: return false
    except CatchableError:
      return false
  true

proc runGroundedWidthLawAutoSensitivity*(subjectRoot, sourcePath, source: string;
    obligation: WidthLawObligation; grounding: SpecGrounding;
    depSearchPaths: seq[string] = @[]): GroundedSensitivityReport {.raises: [],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect,
    TimeEffect].} =
  ## Runs the source-grounded sensitivity check with controls derived from the
  ## pinned source itself: a width-preserving fixed control and a semantically
  ## neutral mutated control. Used by the claim-v2 replay adapter so every
  ## replay-bound DISPROVED is sensitivity-checked inside the real `ax prove`
  ## run. Any control derivation or mirror failure is fail-closed (the report
  ## is not sensitive and carries the diagnostic).
  result.detail = "ok"
  let controls = deriveWidthLawControlSources(source, obligation)
  if controls.isErr:
    result.detail = "control derivation failed: " & controls.error
    return
  if not validMirrorRelPath(sourcePath):
    result.detail = "control mirror path is not a safe repo-relative path"
    return
  let nimExe = try: findExe("nim") except CatchableError: ""
  if nimExe.len == 0:
    result.detail = "nim not found on PATH (sensitivity controls require the replay toolchain)"
    return
  let id = sha256Hex(subjectRoot & "|" & sourcePath & "|" &
    obligation.subjectFunction & "|" & obligation.fieldName & "|" &
    $obligation.narrowingWidthBits)[0 ..< 16]
  let base = getTempDir() / "axiom-grounded-sensitivity" / id
  let fixedRoot = base / "fixed"
  let mutatedRoot = base / "mutated"
  removeMirrorTree(base)
  if not mirrorSubjectRoot(subjectRoot, sourcePath, controls.value.fixed,
      fixedRoot) or not initMirrorGit(fixedRoot):
    result.detail = "fixed control mirror could not be created"
    removeMirrorTree(base)
    return
  if not mirrorSubjectRoot(subjectRoot, sourcePath, controls.value.mutated,
      mutatedRoot) or not initMirrorGit(mutatedRoot):
    result.detail = "mutated control mirror could not be created"
    removeMirrorTree(base)
    return
  let deps = if depSearchPaths.len > 0: depSearchPaths
             else: subjectRepoDepSearchPaths(subjectRoot, nimExe)
  result = runGroundedWidthLawSensitivity(subjectRoot, sourcePath, fixedRoot,
    sourcePath, obligation.subjectFunction, obligation.fieldName, grounding,
    grounding, deps, mutatedRoot, sourcePath)
  removeMirrorTree(base)

{.pop.}
