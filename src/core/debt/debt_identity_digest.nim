import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}

## Debt identity digest constructors.
##
## Content-addressed identity helpers split out of the leaf type contract
## (src/core/types/debt_types.nim) so the type module carries no hash
## dependency (soc-leaf-module-imports).

import std/[options, strutils]
import core/crypto/hash_kernel
import core/types/debt_types

func sha256Ref*(prefix, payload: string): string {.raises: [].} =
  ## ``"sha256:" & hex(sha256(prefix & payload))`` — canonical content digest.
  "sha256:" & sha256Hex(prefix & payload)

func isValidSha256Ref*(s: string): bool {.raises: [].} =
  ## True iff ``s`` is exactly ``sha256:`` followed by 64 lowercase hex chars.
  ## This is the canonical form for all content-addressed identities.
  if s.len != 71 or not s.startsWith("sha256:"):
    return false
  for c in s[7 .. ^1]:
    if c notin {'0'..'9', 'a'..'f'}:
      return false
  true


func parseContentDigest*(s: string): Option[ContentDigest] {.raises: [].} =
  if isValidSha256Ref(s): some(ContentDigest(s)) else: none(ContentDigest)


func parseEventId*(s: string): Option[EventId] {.raises: [].} =
  if isValidSha256Ref(s): some(EventId(s)) else: none(EventId)


func parseCandidateId*(s: string): Option[CandidateId] {.raises: [].} =
  if isValidSha256Ref(s): some(CandidateId(s)) else: none(CandidateId)


func parseAuditInputId*(s: string): Option[AuditInputId] {.raises: [].} =
  if isValidSha256Ref(s): some(AuditInputId(s)) else: none(AuditInputId)


func canonicalizeManifest*(m: AuditInputManifest): string {.raises: [].} =
  m.repositorySnapshot & "\x1e" &
    raw(m.evidenceRoot) & "\x1e" &
    raw(m.provenanceRoot) & "\x1e" &
    raw(m.artifactRoot) & "\x1e" &
    raw(m.executionRoot) & "\x1e" &
    m.ruleSetHash & "\x1e" &
    raw(m.policyDigest) & "\x1e" &
    m.toolchainContext


const IntegrityPolicyLabels: array[IntegrityPolicyVerdict, string] = [
  "ACCEPT", "WARN", "VIOLATION", "UNVERIFIED"]

func integrityPolicyVerdictToStr*(v: IntegrityPolicyVerdict): string {.raises: [].} =
  IntegrityPolicyLabels[v]

func newExecutionId*(parentExecution, toolchain, config, inputArtifacts, params: string): ExecutionId {.raises: [].} =
  ## Content-addressed execution identity: changing any execution parameter
  ## (e.g. Z3 timeout 5s vs 30s) yields a different ExecutionId, while the same
  ## logical verification lineage may still share a LineageId (replayability).
  ExecutionId(sha256Ref("exec:",
    parentExecution & "\x1e" & toolchain & "\x1e" & config & "\x1e" &
      inputArtifacts & "\x1e" & params))

func newLineageId*(logicalSubject: string): LineageId {.raises: [].} =
  LineageId(sha256Ref("lineage:", logicalSubject))

func newAuditRunId*(inputId: AuditInputId; executionAttemptOrdinal: int; nonce: string): AuditRunId {.raises: [].} =
  ## AuditRunId identifies the *execution*, not the outcome: it is derived from
  ## the content-addressed input + a deterministic attempt ordinal + nonce.
  ## startedAt / wall-clock metadata are excluded so the same input yields an
  ## auditable, replayable run identity (I10).
  AuditRunId(sha256Ref("run:", raw(inputId) & "\x1e" & $executionAttemptOrdinal & "\x1e" & nonce))

func manifestInputId*(m: AuditInputManifest): AuditInputId {.raises: [].} =
  AuditInputId(sha256Ref("AuditInput:", canonicalizeManifest(m)))

func policyArtifactDigest*(body, classifierVersion, taxonomyVersion, normalizationVersion: string): ContentDigest {.raises: [].} =
  ## policyDigest = H(canonical(PolicyArtifact)) — seals the body together
  ## with all semantic metadata, so a classifierVersion change also changes
  ## the digest. (v3#5)
  ContentDigest(sha256Ref("PolicyArtifact:",
    body & "\x1e" & classifierVersion & "\x1e" &
      taxonomyVersion & "\x1e" & normalizationVersion))

func policyDecisionDigest*(candidateId, evidenceRoot, policyDigest: string;
                           verdict: IntegrityPolicyVerdict; rationale: string): ContentDigest {.raises: [].} =
  ## decisionId = H(canonical(PolicyDecision-relevant-fields)). Execution and
  ## runtime metadata (decisionId/recordedAt/auditRunId/auditSequence) are
  ## excluded, so identical evidence plus policy yields a reusable artifact.
  ## (v4-10)
  ContentDigest(sha256Ref("PolicyDecision:",
    candidateId & "\x1e" & evidenceRoot & "\x1e" & policyDigest & "\x1e" &
      integrityPolicyVerdictToStr(verdict) & "\x1e" & rationale))

{.pop.}
