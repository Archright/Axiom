import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}

## Debt identity digest constructors.
##
## Content-addressed identity helpers split out of the leaf type contract
## (src/core/types/debt_types.nim) so the type module carries no hash
## dependency (soc-leaf-module-imports).

import core/crypto/hash_kernel
import core/types/debt_types

func sha256Ref*(prefix, payload: string): string {.raises: [].} =
  ## ``"sha256:" & hex(sha256(prefix & payload))`` — canonical content digest.
  "sha256:" & sha256Hex(prefix & payload)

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
