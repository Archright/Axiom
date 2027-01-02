import core/trusted/layer_declaration
axiomLayer "presentation"
{.push raises: [].}

## BYO-Agent propositions intake — `ax prove --proposals <path>` (Phase 5.1).
##
## Contract: docs/spec/byo_agent_proposition_contract.md (schema v2). The
## propositions document is an external agent's declaration: which catalog
## specIds it adopts or which claim it states (logic + expression), over
## which claimed subject, with which target symbols to verify.
##
## Intake is a fail-closed pre-processing gate, not an engine lane:
## 1. load + JSON-parse the file (document byte bound),
## 2. validate the closed schema (schema_version == 2; per-proposition id
##    required and unique; lane-form {specId} or claim-form {logic,
##    expression} — exactly one),
## 3. cross-check the subject claims against AXIOM_SUBJECT_REPOSITORY /
##    AXIOM_SUBJECT_COMMIT when those env are set (unset env — local mode —
##    accepts the recorded claims without cross-validation),
## 4. resolve every lane-form specId against the committed catalog via the
##    registry loader (the single authority for spec documents). An
##    unresolvable specId is NOT a document rejection — it seeds that
##    proposition's INCAPABLE{UNKNOWN_SPEC} capability fact (decided here,
##    while the catalog is in hand) and installs no overlay for it; the
##    other propositions' overlays install as before,
## 5. install the runtime registry overlay under $AXIOM_STATE_DIR/specs/:
##    the resolved catalog document with subject.repository re-bound to the
##    authoritative slug; subject.commit / governedBlobSha256 pins stay
##    byte-identical (the engine's existing pin verification owns the
##    actual-checkout comparison),
## 6. project the propositions' single target onto the existing --target
##    filter (the engine consumes one target per run; propositions naming
##    multiple distinct targets are rejected — one prove run per target).
##
## Document-level rejections carry a machine-greppable reason code and
## surface as CliOutcome.INVALID_INPUT (exit 3) at the CLI boundary:
##   BAD_SCHEMA / NO_PROPOSALS / SUBJECT_MISMATCH / MULTIPLE_TARGETS.
## Per-proposition capability facts are NOT rejections: they ride the
## intake result as INCAPABLE seeds {id → reason} and surface in the
## report's display.propositions[] rollup (runs with INCAPABLE propositions
## complete in-contract, exit 0/1).

import std/[algorithm, json, options, os, strutils, tables]
import cli/external_subject_registry
import cli/verdict_display
import core/axiom_pragmas
import core/results
import core/crypto/hash_kernel
import core/json/json_utils
import core/utils/constants
import verification/accounting/execution_context
import core/trusted/axiom_ir_helpers
import core/trusted/assurance_profile
import core/trusted/claim_authority
import core/trusted/specification_artifact
import core/trusted/verification_result_types as vrt
import verification/batch_uap/ir_pipeline_runner
import verification/obligation/kernel_acceptance_authority
import verification/solver_adapter
import verification/certificate_verifier
import verification/counterexample_replay
import verification/symbolic_test_synth
import verification/extraction_agreement
import infrastructure/external_ir_materializer
import core/logic/smt_logic
import core/proof/proof_budget
import core/trusted/axiom_ir
import core/trusted/claim_projection
import core/trusted/dependency_snapshot
import core/trusted/evidence_calculus
import core/trusted/ir_to_smt
import core/types/obligation_evidence

const supportedPropositionsSchemaVersion* = 2
  ## The only propositions schema_version this engine version validates.

const maxPropositionsDocumentBytes* = 262144
  ## The propositions document's byte bound (BAD_SCHEMA on violation).

const maxPropositionsPerDocument* = 32
  ## The propositions array's count bound (BAD_SCHEMA on violation).

const maxPropositionIdLength* = 128
  ## proposition.id's character bound (BAD_SCHEMA on violation).

const maxPropositionLogicLength* = 128
  ## claim-form proposition.logic's character bound (BAD_SCHEMA on violation).

const maxPropositionExpressionLength* = 4096
  ## claim-form proposition.expression's character bound (BAD_SCHEMA).

const subjectRepositoryEnv* = "AXIOM_SUBJECT_REPOSITORY"
  ## When set, must equal the propositions document's subject.repository
  ## (SUBJECT_MISMATCH otherwise) and supplies the authoritative overlay slug.

const subjectCommitEnv* = "AXIOM_SUBJECT_COMMIT"
  ## When set, must equal the propositions document's subject.commit
  ## (SUBJECT_MISMATCH otherwise).

type
  SubjectBindingMode* = enum
    sbmStatic = "static"
    sbmExecutionBound = "execution-bound"

  PropositionForm* = enum
    pfLane      ## lane-form: catalog specId + target (overlay-parameterized)
    pfClaim     ## claim-form: logic + expression + target (capability-only)

  PropositionCapabilityReason* = enum
    ## The closed per-proposition INCAPABLE reason taxonomy (contract §3).
    ## The producer (intake/dispatch) decides; the display layer projects
    ## the spelling via `$` — never a re-derivation.
    pcrUnknownSpec = "UNKNOWN_SPEC"
    pcrLaneNotEquipped = "LANE_NOT_EQUIPPED"
    pcrUnsupportedLogic = "UNSUPPORTED_LOGIC"
    pcrMalformedClaimIr = "MALFORMED_CLAIM_IR"
    pcrUnsupportedQuantifier = "UNSUPPORTED_QUANTIFIER"
    pcrUnsupportedClaimOperator = "UNSUPPORTED_CLAIM_OPERATOR"
    pcrClaimNotBoolean = "CLAIM_NOT_BOOLEAN"
    pcrNoncanonicalClaimIr = "NONCANONICAL_CLAIM_IR"
    pcrClaimLaneNotEquipped = "CLAIM_LANE_NOT_EQUIPPED"
    pcrUnsupportedClaimVersion = "UNSUPPORTED_CLAIM_VERSION"
    pcrUnsupportedMultiTarget = "UNSUPPORTED_MULTI_TARGET"
    pcrUnsupportedTargetMismatch = "UNSUPPORTED_TARGET_MISMATCH"
    pcrUnsupportedClaimSort = "UNSUPPORTED_CLAIM_SORT"
    pcrUnsupportedClaimFunction = "UNSUPPORTED_CLAIM_FUNCTION"
    pcrClaimTypeMismatch = "CLAIM_TYPE_MISMATCH"

  OverlaySpecSelection* = object
    ## One installed runtime overlay's submission-authority identity.
    specRelPath*: string
    specId*: string
    specDigest*: string

  AdoptedSpecChoice* = object
    ## One dispatch-adoption decision (the dispatch winner's registry identity
    ## plus its canonical spec digest), consumed by the authorization check.
    unitKey*: string
    specRelPath*: string
    specId*: string
    specDigest*: string

  SelectedSpec* = object
    ## The single frozen selection record consumed by dispatch verification,
    ## the display proposition rollup, and state/capsule consumers. It binds
    ## the SUBMITTED spec identity (specId + canonical content digest) to the
    ## ADOPTED overlay identity (specId + specRelPath + digest). For an
    ## authorized run the submitted and adopted ids are identical.
    unitKey*: string
    submittedSpecId*: string
    submittedSpecDigest*: string
    adoptedSpecId*: string
    adoptedSpecRelPath*: string
    adoptedSpecDigest*: string

  PropositionInput* = object
    id*: string
    target*: string
    form*: PropositionForm
    specId*: string      ## lane-form payload ("" on claim-form)
    logic*: string       ## claim-form payload ("" on lane-form)
    expression*: string  ## claim-form payload ("" on lane-form)
    sourceFile*: string
    sourceLine*: int
    explanation*: string

  PropositionsDocument* = object
    subjectRepository*: string
    subjectCommit*: string
    agentId*: string
    agentVersion*: string
    propositions*: seq[PropositionInput]

  PropositionIntake* = object
    subjectRepository*: string
    subjectCommit*: string
    agentId*: string
    agentVersion*: string
    target*: string                       ## the propositions' single run target
    overlaySpecRelPaths*: seq[string]     ## installed under $AXIOM_STATE_DIR/specs/
    overlaySpecSelections*: seq[OverlaySpecSelection]
      ## Frozen submission-authority identity of every installed runtime
      ## overlay: the submitted specId plus its canonical content digest
      ## (`specIdentity` of the overlay document). The engine compares this
      ## record against the loaded registry entry that dispatch adopts; any
      ## mismatch fails closed (SUBMITTED_SPEC_NOT_ADOPTED /
      ## SUBMITTED_SPEC_DIGEST_MISMATCH).
    propositions*: seq[PropositionInput]  ## the retained parsed propositions
    incapableSeeds*: seq[tuple[id: string; reason: PropositionCapabilityReason]]
      ## Per-proposition capability facts decided at intake (UNKNOWN_SPEC for
      ## an unresolvable specId; claim-form uses a specific syntax/theory or
      ## dispatch reason). LANE_NOT_EQUIPPED is decided at display-build time
      ## (dispatch-winner absence) and never appears here.
    incapableDetails*: seq[tuple[id: string; detail: string]]
      ## Actionable diagnostics for intake-incapable propositions that carry
      ## more than the closed reason token (currently MALFORMED_CLAIM_IR):
      ## stable code, grammar pointer, expected canonical shape, offending
      ## token. Deterministic and ordered like incapableSeeds.
    claimOutputs*: seq[JsonNode]
      ## Structured claim IR v2 outputs (docs/spec/byo_agent_proposition_contract.md
      ## section 14.2), one deterministic JSON record per admitted claim-form
      ## proposition evaluated at intake. Empty when no v2 claim was submitted.
    documentSha256*: string
      ## SHA-256 of the exact propositions document bytes (P2 proposals digest).
    subjectBindingMode*: SubjectBindingMode
      ## static = existing v2 declared-claim behavior (unchanged default);
      ## execution-bound = explicit opt-in measured checkout binding.
    effectiveSubjectRepository*: string
    effectiveSubjectCommit*: string
      ## Identity used to rebind runtime overlays and claim evaluation:
      ## static = the declared claim (existing behavior); execution-bound = the
      ## Core-measured checkout repository/commit.
    subjectBinding*: JsonNode
      ## Execution-bound binding provenance record (nil in static mode; the
      ## engine builds the static record at persist time from runSubject).

func isClaimOnlyIntake*(intake: PropositionIntake): bool {.
    raises: [], axiomDecision.} =
  ## True iff the propositions document declares at least one proposition and
  ## EVERY proposition is claim-form (lane-form absent). Claim-only runs are
  ## evaluated purely through the claim path: the engine suppresses lane
  ## registry payload preparation, dispatch/carrier synthesis/target routing
  ## and pre-frontier reuse hydration, so a claim target that happens to match
  ## a governed lane symbol can never silently adopt that lane. Malformed/v1
  ## claim-only documents are still claim-only (zero accounting units →
  ## INCONCLUSIVE/NONE, never lane units).
  if intake.propositions.len == 0:
    return false
  for p in intake.propositions:
    if p.form != pfClaim:
      return false
  true

func isFortyHexClaim(s: string): bool {.raises: [].} =
  s.len == 40 and s.allCharsInSet({'0'..'9', 'a'..'f', 'A'..'F'})

proc parseOptionalProvenance(p: JsonNode):
    Result[tuple[sourceFile: string, sourceLine: int, explanation: string], string] {.
    raises: [].} =
  ## Optional source_location {file, line} + explanation — shape discipline
  ## only; absent fields parse to the empty/0 defaults.
  let loc = p{"source_location"}
  var sourceFile = ""
  var sourceLine = 0
  if not loc.isNil:
    if loc.kind != JObject:
      return err("BAD_SCHEMA: proposition.source_location must be an object")
    let file = loc{"file"}
    if file.isNil or file.kind != JString or file.getStr("").len == 0:
      return err("BAD_SCHEMA: proposition.source_location.file must be a non-empty string")
    let line = loc{"line"}
    if line.isNil or line.kind != JInt or line.getInt() < 0:
      return err("BAD_SCHEMA: proposition.source_location.line must be a non-negative integer")
    sourceFile = file.getStr("")
    sourceLine = line.getInt()
  let explanation = p{"explanation"}
  var explanationValue = ""
  if not explanation.isNil:
    if explanation.kind != JString:
      return err("BAD_SCHEMA: proposition.explanation must be a string")
    explanationValue = explanation.getStr("")
  ok((sourceFile: sourceFile, sourceLine: sourceLine, explanation: explanationValue))

proc parsePropositionPayload(id: JsonNode; specId, logic, expression: JsonNode):
    Result[tuple[form: PropositionForm, specId, logic, expression: string], string] {.
    raises: [].} =
  ## lane/claim form discipline (contract §2): exactly one form — both or
  ## neither is BAD_SCHEMA; the claim payload bounds apply.
  let hasSpecId = not specId.isNil
  let hasClaimForm = not logic.isNil or not expression.isNil
  if hasSpecId and hasClaimForm:
    return err("BAD_SCHEMA: proposition \"" & id.getStr("") &
      "\" must be lane-form (specId) or claim-form (logic + expression), not both")
  var form = pfLane
  var specIdValue = ""
  var logicValue = ""
  var expressionValue = ""
  if hasSpecId:
    if specId.kind != JString or specId.getStr("").len == 0:
      return err("BAD_SCHEMA: proposition.specId must be a non-empty string")
    specIdValue = specId.getStr("")
  elif hasClaimForm:
    if logic.isNil or logic.kind != JString or logic.getStr("").len == 0:
      return err("BAD_SCHEMA: claim-form proposition.logic must be a non-empty string")
    if logic.getStr("").len > maxPropositionLogicLength:
      return err("BAD_SCHEMA: proposition.logic exceeds " &
        $maxPropositionLogicLength & " characters")
    if expression.isNil or expression.kind != JString or expression.getStr("").len == 0:
      return err("BAD_SCHEMA: claim-form proposition.expression must be a non-empty string")
    if expression.getStr("").len > maxPropositionExpressionLength:
      return err("BAD_SCHEMA: proposition.expression exceeds " &
        $maxPropositionExpressionLength & " characters")
    form = pfClaim
    logicValue = logic.getStr("")
    expressionValue = expression.getStr("")
  else:
    return err("BAD_SCHEMA: proposition \"" & id.getStr("") &
      "\" must declare lane-form specId or claim-form logic + expression")
  ok((form: form, specId: specIdValue, logic: logicValue, expression: expressionValue))

proc parsePropositionEntry(p: JsonNode; seenIds: var seq[string]):
    Result[PropositionInput, string] {.raises: [].} =
  ## Closed-shape validation of ONE proposition entry — id uniqueness rides
  ## the caller's seenIds; lane/claim form discipline per contract §2.
  if p.kind != JObject:
    return err("BAD_SCHEMA: each proposition must be an object")
  let id = p{"id"}
  if id.isNil or id.kind != JString or id.getStr("").len == 0:
    return err("BAD_SCHEMA: proposition.id must be a non-empty string")
  if id.getStr("").len > maxPropositionIdLength:
    return err("BAD_SCHEMA: proposition.id exceeds " & $maxPropositionIdLength & " characters")
  if id.getStr("") in seenIds:
    return err("BAD_SCHEMA: duplicate proposition.id \"" & id.getStr("") &
      "\" — proposition ids must be unique within the document")
  seenIds.add(id.getStr(""))
  let target = p{"target"}
  if target.isNil or target.kind != JString or target.getStr("").len == 0:
    return err("BAD_SCHEMA: proposition.target must be a non-empty string (--target syntax)")
  let payloadRes = parsePropositionPayload(id, p{"specId"}, p{"logic"}, p{"expression"})
  if payloadRes.isErr():
    return err(payloadRes.error)
  let payload = payloadRes.get
  let provenanceRes = parseOptionalProvenance(p)
  if provenanceRes.isErr():
    return err(provenanceRes.error)
  let provenance = provenanceRes.get
  ok(PropositionInput(
    id: id.getStr(""), target: target.getStr(""), form: payload.form,
    specId: payload.specId, logic: payload.logic, expression: payload.expression,
    sourceFile: provenance.sourceFile, sourceLine: provenance.sourceLine,
    explanation: provenance.explanation))

proc parseDocumentEnvelope(raw: JsonNode):
    Result[tuple[subjectRepository, subjectCommit, agentId, agentVersion: string], string] {.
    raises: [].} =
  ## schema_version + subject + agent envelope checks — shape and type
  ## discipline only (contract §2).
  if raw.isNil or raw.kind != JObject:
    return err("BAD_SCHEMA: top-level propositions document must be a JSON object")
  let schemaVersion = raw{"schema_version"}
  if schemaVersion.isNil or schemaVersion.kind != JInt:
    return err("BAD_SCHEMA: schema_version must be a JSON integer")
  if schemaVersion.getInt() != supportedPropositionsSchemaVersion:
    return err("BAD_SCHEMA: schema_version must be " &
      $supportedPropositionsSchemaVersion & ", got " & $schemaVersion.getInt())
  let subject = raw{"subject"}
  if subject.isNil or subject.kind != JObject:
    return err("BAD_SCHEMA: subject object is required")
  let repository = subject{"repository"}
  if repository.isNil or repository.kind != JString or repository.getStr("").len == 0:
    return err("BAD_SCHEMA: subject.repository must be a non-empty string")
  let commit = subject{"commit"}
  if commit.isNil or commit.kind != JString or not isFortyHexClaim(commit.getStr("")):
    return err("BAD_SCHEMA: subject.commit must be a 40-hex commit claim")
  let agent = raw{"agent"}
  if agent.isNil or agent.kind != JObject:
    return err("BAD_SCHEMA: agent object is required")
  let agentId = agent{"id"}
  if agentId.isNil or agentId.kind != JString or agentId.getStr("").len == 0:
    return err("BAD_SCHEMA: agent.id must be a non-empty string")
  let agentVersion = agent{"version"}
  if agentVersion.isNil or agentVersion.kind != JString or agentVersion.getStr("").len == 0:
    return err("BAD_SCHEMA: agent.version must be a non-empty string")
  ok((subjectRepository: repository.getStr(""), subjectCommit: commit.getStr(""),
      agentId: agentId.getStr(""), agentVersion: agentVersion.getStr("")))

func parsePropositionsSchema*(raw: JsonNode): Result[PropositionsDocument, string] {.
    raises: [].} =
  ## Closed-shape validation of one propositions intake document. Pure —
  ## shape and type discipline only; claim cross-check and catalog resolution
  ## stay in the I/O intake proc.
  let envelopeRes = parseDocumentEnvelope(raw)
  if envelopeRes.isErr():
    return err(envelopeRes.error)
  let propsNode = raw{"propositions"}
  if propsNode.isNil or propsNode.kind != JArray:
    return err("BAD_SCHEMA: propositions must be an array")
  var props: seq[PropositionInput] = @[]
  var seenIds: seq[string] = @[]
  for p in propsNode:
    let entryRes = parsePropositionEntry(p, seenIds)
    if entryRes.isErr():
      return err(entryRes.error)
    props.add(entryRes.get)
  if props.len == 0:
    return err("NO_PROPOSALS: propositions array is empty — at least one proposition is required")
  if props.len > maxPropositionsPerDocument:
    return err("BAD_SCHEMA: propositions array exceeds " &
      $maxPropositionsPerDocument & " entries, got " & $props.len)
  let env = envelopeRes.get
  ok(PropositionsDocument(
    subjectRepository: env.subjectRepository, subjectCommit: env.subjectCommit,
    agentId: env.agentId, agentVersion: env.agentVersion,
    propositions: props))

func subjectPinProblem*(subject: string): string {.raises: [].} =
  ## Validate a `--subject <owner/repo>@<40-hex commit>` pin. Returns "" on
  ## success or a fail-closed message naming the expected shape.
  let text = subject.strip()
  let at = text.rfind('@')
  var problem = ""
  if text.len == 0:
    problem = "--subject is empty: expected <owner/repo>@<40-hex commit>"
  elif at <= 0 or at + 1 >= text.len:
    problem = "--subject \"" & text & "\": expected <owner/repo>@<40-hex commit>"
  else:
    let repo = text[0 ..< at]
    let commit = text[at + 1 .. ^1]
    let slash = repo.find('/')
    if slash <= 0 or slash == repo.len - 1 or repo.find('/', slash + 1) >= 0:
      problem = "--subject \"" & text & "\": repository must be <owner>/<repo>"
    elif commit.len != 40 or not commit.allCharsInSet({'0'..'9', 'a'..'f', 'A'..'F'}):
      problem = "--subject \"" & text & "\": commit must be 40 hex characters"
  result = problem

func subjectPinRepository*(subject: string): string {.raises: [].} =
  ## Repository part of a validated `--subject` pin ("" when absent).
  let text = subject.strip()
  let at = text.rfind('@')
  result = if at > 0: text[0 ..< at] else: ""

func subjectPinCommit*(subject: string): string {.raises: [].} =
  ## Lowercase commit part of a validated `--subject` pin ("" when absent).
  let text = subject.strip()
  let at = text.rfind('@')
  result = if at > 0 and at + 1 < text.len: text[at + 1 .. ^1].toLowerAscii() else: ""

func witnessRequirementProblem*(witness: bool;
    claimOutputs: seq[JsonNode]; overlayCount: int): string {.raises: [].} =
  ## Fail-closed `--witness` requirement: every disproved v2 claim carries a
  ## complete replayWitness record. Lane-form propositions record their replay
  ## witness material during the run and export it separately with
  ## `ax cert capsule-export`; `--capsule-out` is no longer a prove surface.
  var problem = ""
  if witness:
    for co in claimOutputs:
      if co{"claimOutcome"}.getStr("") == "clDisproved":
        let rw = co{"replayWitness"}
        let claimId = co{"claimId"}.getStr("")
        var rwOk = not rw.isNil and rw.kind == JObject
        if rwOk:
          rwOk = rw{"claimId"}.getStr("") == claimId and
            rw{"modelComplete"}.getBool(false) and
            rw{"modelDigest"}.getStr("").len > 0
        if not rwOk and problem.len == 0:
          problem = "--witness: claim " & co{"id"}.getStr("") &
            " is clDisproved without a complete replayWitness record (fail-closed)"
  discard overlayCount
  result = problem

proc axiomStateDir*(): string {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The §10.3 state root, stripped; empty when unset. Same fail-closed
  ## pairing discipline as the --project handler in axiom_engine.
  let v = getEnv("AXIOM_STATE_DIR", "")
  if v.len > 0: v.strip() else: ""

proc runtimeOverlaySpecDir*(): string {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The runtime proposition-overlay spec directory: $AXIOM_STATE_DIR/specs
  ## when it exists, else "" (nothing to merge). Read-only probe — directory
  ## creation is ingestPropositionsFile's job, so a bare state root never
  ## fabricates an overlay source.
  let stateRoot = axiomStateDir()
  if stateRoot.len == 0: return ""
  let d = stateRoot / "specs"
  if dirExists(d): d else: ""

proc crossCheckSubjectClaims(doc: PropositionsDocument): Result[string, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Subject claim cross-check: env is authoritative when set; unset env
  ## (local mode) accepts the recorded claims per the contract. Returns the
  ## authoritative slug for the overlay re-binding.
  let envRepo = getEnv(subjectRepositoryEnv, "").strip()
  let envCommit = getEnv(subjectCommitEnv, "").strip()
  if envRepo.len > 0 and envRepo != doc.subjectRepository:
    return err("SUBJECT_MISMATCH: " & subjectRepositoryEnv & "=\"" & envRepo &
      "\" != propositions subject.repository=\"" & doc.subjectRepository & "\"")
  if envCommit.len > 0 and envCommit != doc.subjectCommit:
    return err("SUBJECT_MISMATCH: " & subjectCommitEnv & "=\"" & envCommit &
      "\" != propositions subject.commit=\"" & doc.subjectCommit & "\"")
  ok(if envRepo.len > 0: envRepo else: doc.subjectRepository)

const
  typedClaimLogic* = "axiom-ir-v1"
  structuredClaimLogic* = "axiom-claim-ir-v1"
  ## Claim-form logic names for canonical serialized IRExpr terms. Both are
  ## syntax-checked at intake but have no claim-form verification lane yet.

func classifyTypedIrExpr(text: string): PropositionCapabilityReason {.raises: [].} =
  ## Shared exact classifier for canonical Bool IRExpr clauses. Returns
  ## CLAIM_LANE_NOT_EQUIPPED when the expression is syntactically valid (the
  ## lane itself is still unequipped), else the specific unsupported reason.
  if "forall" in text or "exists" in text:
    return pcrUnsupportedQuantifier
  if "boUnsupported" in text:
    return pcrUnsupportedClaimOperator
  var pos = 0
  let expr = parseIRExpr(text, pos)
  if expr.isNil or pos != text.len:
    return pcrMalformedClaimIr
  recomputeTyp(expr)
  if expr.typ.isNil or expr.typ.kind != irtBool:
    return pcrClaimNotBoolean
  if serializeIRExpr(expr) != text:
    return pcrNoncanonicalClaimIr
  pcrClaimLaneNotEquipped

proc structuredClaimIrReason(p: PropositionInput): PropositionCapabilityReason {.raises: [].} =
  ## Validates the closed JSON claim-IR schema for axiom-claim-ir-v1. A valid
  ## claim remains capability-only (no lowering lane); version, target
  ## cardinality/mismatch, and typed clause failures each get a specific code.
  var raw: JsonNode
  try:
    raw = parseJson(p.expression)
  except CatchableError:
    return pcrMalformedClaimIr
  if raw.isNil or raw.kind != JObject:
    return pcrMalformedClaimIr
  for key, _ in raw.pairs:
    if key notin ["version", "targets", "pre", "post"]:
      return pcrMalformedClaimIr
  let version = raw{"version"}
  if version.isNil or version.kind != JInt:
    return pcrMalformedClaimIr
  if version.getInt() != 1:
    return pcrUnsupportedClaimVersion
  let targets = raw{"targets"}
  if targets.isNil or targets.kind != JArray or targets.len == 0:
    return pcrMalformedClaimIr
  var targetNames: seq[string] = @[]
  for t in targets.items:
    if t.kind != JString or t.getStr("").len == 0:
      return pcrMalformedClaimIr
    if t.getStr("") in targetNames:
      return pcrMalformedClaimIr
    targetNames.add(t.getStr(""))
  if targetNames.len > 1:
    return pcrUnsupportedMultiTarget
  if targetNames[0] != p.target:
    return pcrUnsupportedTargetMismatch
  var clauseCount = 0
  for field in ["pre", "post"]:
    if not raw.hasKey(field):
      continue
    let clauses = raw.getOrDefault(field)
    if clauses.isNil or clauses.kind != JArray:
      return pcrMalformedClaimIr
    for c in clauses.items:
      if c.kind != JString or c.getStr("").len == 0:
        return pcrMalformedClaimIr
      let reason = classifyTypedIrExpr(c.getStr(""))
      if reason != pcrClaimLaneNotEquipped:
        return reason
      inc clauseCount
  if clauseCount == 0:
    return pcrMalformedClaimIr
  pcrClaimLaneNotEquipped

# ---------------------------------------------------------------------------
# Structured claim IR v2 (`axiom-claim-ir-v2`) - relational / cross-function
# claims (#1172). Contract: docs/spec/byo_agent_proposition_contract.md section 14.2;
# design: docs/adr/0118-claim-ir-v2-relational-lowering.md.
#
# Closed expression schema: {version: 2, targets, functions?, pre?, post,
# fixture?}. Free variables are universally quantified at the claim level;
# pre clauses restrict the domain (assumptions); post clauses state the
# guarantee. A claim is DISPROVED iff the solver finds a model of
# (pre /\ fixture /\ not post). Non-recursive functions lower to SMT-LIB2
# define-fun macros; every other IR construct maps to the existing ir_to_smt
# emitter (no second truth source). Unsupported constructs fail closed with a
# specific reason code; a solver failure/timeout is UNKNOWN, never a pass.
# ---------------------------------------------------------------------------

const
  structuredClaimLogicV2* = "axiom-claim-ir-v2"
    ## Claim-form logic name for the structured relational claim IR v2.
  claimOutputSchemaVersion* = "claim-output-v1"
  claimV2RuleId = "axiom-claim-ir-v2"
  claimV2RuleVersion = "v2"
  claimV2SemanticProfileId = "claim-ir-v2-qfbv-z3"
  claimV2PolicyId = "apV1"

const
  claimIrGrammarPointer* = "docs/spec/byo_agent_proposition_contract.md#14"
  claimIrStructuredV1GrammarPointer* =
    "docs/spec/byo_agent_proposition_contract.md#14.1"
  claimIrStructuredV2GrammarPointer* =
    "docs/spec/byo_agent_proposition_contract.md#14.2"
  claimIrCanonicalExample* = "BIN(boEq,V(n:BV64),L(5))"
  claimIrCanonicalTrueExample* = "BIN(boEq,L(0),L(0))"

func irTokenAt(text: string; pos: int): string {.raises: [].} =
  ## Deterministic short offending-token projection for diagnostics: skip
  ## whitespace, stop at structural delimiters, cap at 32 characters.
  var i = pos
  if i < 0 or i >= text.len:
    i = 0
  while i < text.len and text[i] in {' ', '\t', '\n', '\r'}:
    inc i
  if i >= text.len:
    return "<empty>"
  var j = i
  while j < text.len and j - i < 32 and
      text[j] notin {' ', '\t', '\n', '\r', ',', '(', ')', '[', ']'}:
    inc j
  if j == i:
    inc j
  text[i ..< j]

func irMalformedTokenAndOffset(text: string):
    tuple[token: string; offset: int] {.raises: [].} =
  var pos = 0
  let expr = parseIRExpr(text, pos)
  if expr.isNil:
    if pos > 0 and pos < text.len:
      return (irTokenAt(text, pos), pos)
    return (irTokenAt(text, 0), 0)
  if pos != text.len:
    let off = if pos >= 0 and pos < text.len: pos else: 0
    return (irTokenAt(text, off), off)
  (irTokenAt(text, 0), 0)

func typedIrMalformedDiagnostic(text: string): string {.raises: [].} =
  ## Stable one-line MALFORMED_CLAIM_IR diagnostic for axiom-ir-v1: closed
  ## grammar pointer, expected canonical Bool IRExpr shape, offending token.
  let t = irMalformedTokenAndOffset(text)
  "MALFORMED_CLAIM_IR: grammar=" & claimIrGrammarPointer &
    " expected=canonical Bool IRExpr (e.g. " & claimIrCanonicalExample &
    "; Bool terms are comparisons/boolean ops such as " &
    claimIrCanonicalTrueExample &
    "; L(n) is a BV64 integer literal; bare true/false is not in the grammar)" &
    " got=\"" & t.token & "\" at offset " & $t.offset

func jsonScalarToken(node: JsonNode): string {.raises: [].} =
  ## Deterministic short token for a JSON value in diagnostics.
  if node.isNil:
    return "<missing>"
  case node.kind
  of JString:
    "\"" & node.getStr("").replace("\"", "'") & "\""
  of JInt, JBool, JFloat:
    $node
  of JNull:
    "null"
  of JObject:
    "{...}"
  of JArray:
    "[...]"

proc structuredMalformedDiagnostic(p: PropositionInput): string {.raises: [].} =
  ## Stable one-line MALFORMED_CLAIM_IR diagnostic for the closed structured
  ## claim schemas: grammar pointer, expected shape, first offending token/key.
  let isV2 = p.logic == structuredClaimLogicV2
  let grammar = if isV2: claimIrStructuredV2GrammarPointer
                else: claimIrStructuredV1GrammarPointer
  let expected = if isV2:
      "closed JSON object {version:2,targets,functions?,pre?,post,fixture?,replay?} " &
        "with canonical Bool IRExpr clauses (e.g. " &
        claimIrCanonicalExample & ")"
    else:
      "closed JSON object {version:1,targets,pre?,post?} with canonical " &
        "Bool IRExpr clauses (e.g. " & claimIrCanonicalExample & ")"
  let text = p.expression
  var got = "\"" & irTokenAt(text, 0).replace("\"", "'") & "\""
  var note = ""
  if text.strip().len == 0:
    got = "\"<empty>\""
  else:
    var raw: JsonNode = nil
    var parsed = true
    try:
      raw = parseJson(text)
    except CatchableError:
      parsed = false
    if not parsed:
      note = " (invalid JSON)"
    elif raw.isNil or raw.kind != JObject:
      note = " (expected JSON object)"
    else:
      let allowed = if isV2:
          @["version", "targets", "functions", "pre", "post", "fixture",
            "replay"]
        else:
          @["version", "targets", "pre", "post"]
      var unknownKey = ""
      for key, _ in raw.pairs:
        if key notin allowed:
          unknownKey = key
          break
      if unknownKey.len > 0:
        got = "key \"" & unknownKey & "\""
      else:
        let version = raw.getOrDefault("version")
        if version.isNil or version.kind != JInt:
          got = "version=" & jsonScalarToken(version)
        else:
          let targets = raw.getOrDefault("targets")
          if targets.isNil or targets.kind != JArray or targets.len == 0:
            got = "targets=" & jsonScalarToken(targets)
          else:
            var targetToken = ""
            for t in targets.items:
              if t.kind != JString or t.getStr("").len == 0:
                targetToken = jsonScalarToken(t)
                break
            if targetToken.len > 0:
              got = "targets entry " & targetToken
            else:
              var clauseDetail = ""
              for field in ["pre", "post"]:
                let clauses = raw.getOrDefault(field)
                if clauses.isNil:
                  continue
                if clauses.kind != JArray:
                  clauseDetail = field & "=" & jsonScalarToken(clauses)
                  break
                for i in 0 ..< clauses.len:
                  let c = clauses[i]
                  if c.kind != JString or c.getStr("").len == 0:
                    clauseDetail = field & "[" & $i & "]=" & jsonScalarToken(c)
                    break
                  if classifyTypedIrExpr(c.getStr("")) == pcrMalformedClaimIr:
                    let t = irMalformedTokenAndOffset(c.getStr(""))
                    clauseDetail = "\"" & t.token & "\" at offset " &
                      $t.offset & " in " & field & "[" & $i & "]"
                    break
                if clauseDetail.len > 0:
                  break
              if clauseDetail.len > 0:
                got = clauseDetail
              elif not isV2:
                var clauseCount = 0
                for field in ["pre", "post"]:
                  let clauses = raw.getOrDefault(field)
                  if clauses != nil and clauses.kind == JArray:
                    clauseCount += clauses.len
                if clauseCount == 0:
                  got = "clauses (missing pre/post)"
              else:
                let functions = raw.getOrDefault("functions")
                if not functions.isNil and functions.kind != JArray:
                  got = "functions=" & jsonScalarToken(functions)
                else:
                  let post = raw.getOrDefault("post")
                  if post.isNil or post.kind != JArray or post.len == 0:
                    got = "post=" & jsonScalarToken(post)
                  else:
                    let fixture = raw.getOrDefault("fixture")
                    if not fixture.isNil and fixture.kind != JObject:
                      got = "fixture=" & jsonScalarToken(fixture)
  "MALFORMED_CLAIM_IR: grammar=" & grammar & " expected=" & expected &
    " got=" & got & note

proc malformedClaimIrDiagnostic(p: PropositionInput): string {.raises: [].} =
  ## Stable one-line diagnostic for an intake MALFORMED_CLAIM_IR seed.
  if p.logic == typedClaimLogic:
    return typedIrMalformedDiagnostic(p.expression)
  if p.logic == structuredClaimLogic or p.logic == structuredClaimLogicV2:
    return structuredMalformedDiagnostic(p)
  ""

func incapableDetail*(intake: PropositionIntake; id: string): string {.raises: [].} =
  ## Actionable diagnostic for an intake-incapable proposition ("" when the
  ## seed carries only the closed reason token).
  for d in intake.incapableDetails:
    if d.id == id:
      return d.detail
  ""

type
  ClaimV2Sort = enum
    csBitVec64
    csBool

  ClaimV2Param = object
    name: string
    sort: ClaimV2Sort

  ClaimV2Function = object
    name: string
    params: seq[ClaimV2Param]
    retSort: ClaimV2Sort
    bodyText: string
    body: IRExpr
    deps: seq[string]

  ClaimV2Var = tuple[name: string, sort: ClaimV2Sort]

  ClaimV2Fixture = tuple[name: string, smtLiteral: string]

  ClaimV2ReplayGrounding = object
    ## Provenance inputs for the source-grounded replay grounding
    ## classification (SpecGroundingInput declared in symbolic_test_synth;
    ## mirrored as plain data so claim classification stays pure).
    normativeClause: bool
    normativeRequiresPreservation: bool
    normativeWireWidthBits: int
    normativeProvenance: string
    adoptedOverlayPresent: bool
    adoptedOverlayProvenance: string

  ClaimV2ReplayStep = object
    ## One source call in a closed relational replay plan. `target` is an
    ## opaque claim target (<module>::<symbol>); arguments are literals,
    ## earlier result variables, or exact solver-model free variables.
    target: string
    resultVar: string
    paramNames: seq[string]
    argValues: seq[string]

  ClaimV2ReplayFunctionBinding = object
    ## Bind one claim function either to an observed source step or to an
    ## explicitly declared formal law that is inlined for concrete evaluation.
    functionName: string
    stepResult: string
    law: bool

  ClaimV2ReplayBinding = object
    ## Optional `replay` claim-v2 key: binds a source-grounded replay adapter
    ## to the claim (issue #1783). The empty kind is the legacy width-law
    ## variant; `relational` selects the closed multi-step replay variant.
    kind: string
    file: string
    functionName: string
    field: string
    grounding: ClaimV2ReplayGrounding
    steps: seq[ClaimV2ReplayStep]
    functionBindings: seq[ClaimV2ReplayFunctionBinding]

  ClaimV2Draft = object
    targets: seq[string]
    functions: seq[ClaimV2Function]
    preTexts: seq[string]
    postTexts: seq[string]
    pre: seq[IRExpr]
    post: seq[IRExpr]
    freeVars: seq[ClaimV2Var]
    fixture: seq[ClaimV2Fixture]
    replay: Option[ClaimV2ReplayBinding]
    script: string

func claimV2IsIdentStart(c: char): bool =
  result = c in {'a'..'z', 'A'..'Z'}

func claimV2IsIdentChar(c: char): bool =
  result = c in {'a'..'z', 'A'..'Z', '0'..'9', '_'}

func claimV2IsIdentifier(s: string): bool =
  result = false
  if s.len == 0 or not claimV2IsIdentStart(s[0]):
    return
  var ok = true
  for i in 1 ..< s.len:
    if not claimV2IsIdentChar(s[i]):
      ok = false
      break
  result = ok

func claimV2IsReservedName(s: string): bool =
  result = isIrBuiltin(s) or s in [
    "true", "false", "let", "and", "or", "not", "ite", "assert",
    "check-sat", "define-fun", "declare-fun", "set-logic", "set-option"]

func claimV2SortFromName(name: string): Option[ClaimV2Sort] =
  if name == "BV64":
    result = some(csBitVec64)
  elif name == "BOOL":
    result = some(csBool)
  else:
    result = none(ClaimV2Sort)

func claimV2SortFromIrType(t: IRType): Option[ClaimV2Sort] =
  if t != nil and t.kind == irtBitVec64:
    result = some(csBitVec64)
  elif t != nil and t.kind == irtBool:
    result = some(csBool)
  else:
    result = none(ClaimV2Sort)

func claimV2SortName(s: ClaimV2Sort): string =
  result = if s == csBool: "BOOL" else: "BV64"

func claimV2SortIrType(s: ClaimV2Sort): IRType =
  result = if s == csBool: irTypeBool() else: irTypeBitVec64()

func claimV2RecordVar(vars: var seq[ClaimV2Var]; name: string;
    sort: ClaimV2Sort): Option[PropositionCapabilityReason] =
  for v in vars:
    if v.name == name:
      if v.sort != sort:
        return some(pcrClaimTypeMismatch)
      return none(PropositionCapabilityReason)
  vars.add((name: name, sort: sort))
  none(PropositionCapabilityReason)

func claimV2FindFunction(funcs: seq[ClaimV2Function]; name: string): int =
  result = -1
  for i in 0 ..< funcs.len:
    if funcs[i].name == name:
      return i

func claimV2BinOpSort(op: BinOpKind; lhs, rhs: ClaimV2Sort):
    Result[ClaimV2Sort, PropositionCapabilityReason] =
  if op in {boUnsupported, boShl, boShr}:
    return err(pcrUnsupportedClaimOperator)
  if op in {boAdd, boSub, boMul, boDiv, boRem, boRemU}:
    if lhs != csBitVec64 or rhs != csBitVec64:
      return err(pcrClaimTypeMismatch)
    return ok(csBitVec64)
  if op in {boLt, boLe, boGt, boGe, boLtU}:
    if lhs != csBitVec64 or rhs != csBitVec64:
      return err(pcrClaimTypeMismatch)
    return ok(csBool)
  if op == boEq:
    if lhs != rhs:
      return err(pcrClaimTypeMismatch)
    return ok(csBool)
  if op in {boAnd, boOr}:
    if lhs != rhs:
      return err(pcrClaimTypeMismatch)
    return ok(lhs)
  err(pcrUnsupportedClaimOperator)

func claimV2UnaryOpSort(op: UnaryOpKind; arg: ClaimV2Sort):
    Result[ClaimV2Sort, PropositionCapabilityReason] =
  if op == uoNot:
    if arg != csBool:
      return err(pcrClaimTypeMismatch)
    return ok(csBool)
  if op in {uoBvNot, uoBvNeg}:
    if arg != csBitVec64:
      return err(pcrClaimTypeMismatch)
    return ok(csBitVec64)
  err(pcrUnsupportedClaimOperator)

func claimV2CallSort(e: IRExpr; funcs: seq[ClaimV2Function];
    argSorts: seq[ClaimV2Sort]; calls: var seq[string]):
    Result[ClaimV2Sort, PropositionCapabilityReason] =
  let name = e.callName
  if name == "opCastToBool":
    if argSorts.len != 1 or argSorts[0] != csBitVec64:
      return err(pcrClaimTypeMismatch)
    return ok(csBool)
  if name == "opCastToBv64":
    if argSorts.len != 1 or argSorts[0] != csBool:
      return err(pcrClaimTypeMismatch)
    return ok(csBitVec64)
  if name in ["min", "max"]:
    if argSorts.len != 2 or argSorts[0] != csBitVec64 or
        argSorts[1] != csBitVec64:
      return err(pcrClaimTypeMismatch)
    return ok(csBitVec64)
  if name in ["and", "or"]:
    if argSorts.len != 2 or argSorts[0] != argSorts[1]:
      return err(pcrClaimTypeMismatch)
    return ok(argSorts[0])
  let idx = claimV2FindFunction(funcs, name)
  if idx < 0:
    return err(pcrUnsupportedClaimFunction)
  let fn = funcs[idx]
  if argSorts.len != fn.params.len:
    return err(pcrClaimTypeMismatch)
  for i in 0 ..< argSorts.len:
    if argSorts[i] != fn.params[i].sort:
      return err(pcrClaimTypeMismatch)
  calls.add(fn.name)
  ok(fn.retSort)

func validateClaimV2Expr(e: IRExpr; funcs: seq[ClaimV2Function];
    locals: seq[ClaimV2Var]; isFunctionBody: bool;
    vars: var seq[ClaimV2Var]; calls: var seq[string]):
    Result[ClaimV2Sort, PropositionCapabilityReason] =
  if e == nil:
    return err(pcrMalformedClaimIr)
  if e.kind == irLit:
    e.typ = irTypeBitVec64()
    return ok(csBitVec64)
  if e.kind == irVar:
    if e.varName.len == 0 or not claimV2IsIdentifier(e.varName):
      return err(pcrMalformedClaimIr)
    let sortOpt = claimV2SortFromIrType(e.varType)
    if sortOpt.isNone:
      return err(pcrUnsupportedClaimSort)
    let sort = sortOpt.get()
    e.typ = claimV2SortIrType(sort)
    var localSort = none(ClaimV2Sort)
    for l in locals:
      if l.name == e.varName:
        localSort = some(l.sort)
        break
    if localSort.isSome:
      if localSort.get() != sort:
        return err(pcrClaimTypeMismatch)
      return ok(sort)
    if isFunctionBody:
      return err(pcrMalformedClaimIr)
    if claimV2FindFunction(funcs, e.varName) >= 0 or
        claimV2IsReservedName(e.varName):
      return err(pcrMalformedClaimIr)
    let conflict = claimV2RecordVar(vars, e.varName, sort)
    if conflict.isSome:
      return err(conflict.get())
    return ok(sort)
  if e.kind == irBinOp:
    let lhs = validateClaimV2Expr(e.binLhs, funcs, locals, isFunctionBody,
      vars, calls)
    if lhs.isErr():
      return err(lhs.error)
    let rhs = validateClaimV2Expr(e.binRhs, funcs, locals, isFunctionBody,
      vars, calls)
    if rhs.isErr():
      return err(rhs.error)
    let res = claimV2BinOpSort(e.binOp, lhs.get(), rhs.get())
    if res.isErr():
      return err(res.error)
    e.typ = claimV2SortIrType(res.get())
    return ok(res.get())
  if e.kind == irUnaryOp:
    let arg = validateClaimV2Expr(e.unaryArg, funcs, locals, isFunctionBody,
      vars, calls)
    if arg.isErr():
      return err(arg.error)
    let res = claimV2UnaryOpSort(e.unaryOp, arg.get())
    if res.isErr():
      return err(res.error)
    e.typ = claimV2SortIrType(res.get())
    return ok(res.get())
  if e.kind == irCall:
    var argSorts: seq[ClaimV2Sort] = @[]
    for a in e.callArgs:
      let aRes = validateClaimV2Expr(a, funcs, locals, isFunctionBody, vars,
        calls)
      if aRes.isErr():
        return err(aRes.error)
      argSorts.add(aRes.get())
    let res = claimV2CallSort(e, funcs, argSorts, calls)
    if res.isErr():
      return err(res.error)
    e.typ = claimV2SortIrType(res.get())
    return ok(res.get())
  if e.kind == irIf:
    let cond = validateClaimV2Expr(e.ifCond, funcs, locals, isFunctionBody,
      vars, calls)
    if cond.isErr():
      return err(cond.error)
    if cond.get() != csBool:
      return err(pcrClaimTypeMismatch)
    let thenRes = validateClaimV2Expr(e.ifThen, funcs, locals, isFunctionBody,
      vars, calls)
    if thenRes.isErr():
      return err(thenRes.error)
    let elseRes = validateClaimV2Expr(e.ifElse, funcs, locals, isFunctionBody,
      vars, calls)
    if elseRes.isErr():
      return err(elseRes.error)
    if thenRes.get() != elseRes.get():
      return err(pcrClaimTypeMismatch)
    e.typ = claimV2SortIrType(thenRes.get())
    return ok(thenRes.get())
  if e.kind == irCast:
    let inner = validateClaimV2Expr(e.castExpr, funcs, locals, isFunctionBody,
      vars, calls)
    if inner.isErr():
      return err(inner.error)
    let fromSort = claimV2SortFromIrType(e.castFrom)
    if fromSort.isNone:
      return err(pcrUnsupportedClaimSort)
    let toSort = claimV2SortFromIrType(e.castTo)
    if toSort.isNone:
      return err(pcrUnsupportedClaimSort)
    if inner.get() != fromSort.get():
      return err(pcrClaimTypeMismatch)
    if fromSort.get() == toSort.get():
      return err(pcrUnsupportedClaimOperator)
    e.typ = claimV2SortIrType(toSort.get())
    return ok(toSort.get())
  if e.kind in {irLet, irCase, irLoop, irRecCall}:
    return err(pcrUnsupportedClaimOperator)
  if e.kind in {irFloatLit, irStringLit}:
    return err(pcrUnsupportedClaimSort)
  err(pcrUnsupportedClaimOperator)

func parseClaimV2ExprText(text: string; funcs: seq[ClaimV2Function];
    locals: seq[ClaimV2Var]; isFunctionBody: bool;
    vars: var seq[ClaimV2Var]; calls: var seq[string]):
    Result[tuple[expr: IRExpr; sort: ClaimV2Sort],
           PropositionCapabilityReason] =
  if text.len == 0:
    return err(pcrMalformedClaimIr)
  if "forall" in text or "exists" in text:
    return err(pcrUnsupportedQuantifier)
  if "boUnsupported" in text or "boShl" in text or "boShr" in text:
    return err(pcrUnsupportedClaimOperator)
  var pos = 0
  let expr = parseIRExpr(text, pos)
  if expr.isNil or pos != text.len:
    return err(pcrMalformedClaimIr)
  if serializeIRExpr(expr) != text:
    return err(pcrNoncanonicalClaimIr)
  let typed = validateClaimV2Expr(expr, funcs, locals, isFunctionBody, vars,
    calls)
  if typed.isErr():
    return err(typed.error)
  ok((expr: expr, sort: typed.get()))

func claimV2FunctionShapeOk(node: JsonNode): bool =
  result = not node.isNil and node.kind == JObject and node.len == 4 and
    node.hasKey("name") and node.hasKey("params") and
    node.hasKey("returns") and node.hasKey("body")

func claimV2ParseFunctionJSON(node: JsonNode):
    Result[ClaimV2Function, PropositionCapabilityReason] =
  if not claimV2FunctionShapeOk(node):
    return err(pcrMalformedClaimIr)
  let nameNode = node.getOrDefault("name")
  if nameNode.kind != JString:
    return err(pcrMalformedClaimIr)
  let name = nameNode.getStr("")
  if not claimV2IsIdentifier(name) or claimV2IsReservedName(name):
    return err(pcrMalformedClaimIr)
  let retNode = node.getOrDefault("returns")
  if retNode.kind != JString:
    return err(pcrMalformedClaimIr)
  let retSort = claimV2SortFromName(retNode.getStr(""))
  if retSort.isNone:
    return err(pcrUnsupportedClaimSort)
  let paramsNode = node.getOrDefault("params")
  if paramsNode.isNil or paramsNode.kind != JArray:
    return err(pcrMalformedClaimIr)
  var params: seq[ClaimV2Param] = @[]
  var seen: seq[string] = @[]
  for pn in paramsNode.items:
    if pn.kind != JObject or pn.len != 2 or not pn.hasKey("name") or
        not pn.hasKey("type"):
      return err(pcrMalformedClaimIr)
    let pNameNode = pn.getOrDefault("name")
    if pNameNode.kind != JString:
      return err(pcrMalformedClaimIr)
    let pName = pNameNode.getStr("")
    if not claimV2IsIdentifier(pName) or pName in seen:
      return err(pcrMalformedClaimIr)
    let pTypeNode = pn.getOrDefault("type")
    if pTypeNode.kind != JString:
      return err(pcrMalformedClaimIr)
    let pSort = claimV2SortFromName(pTypeNode.getStr(""))
    if pSort.isNone:
      return err(pcrUnsupportedClaimSort)
    seen.add(pName)
    params.add(ClaimV2Param(name: pName, sort: pSort.get()))
  let bodyNode = node.getOrDefault("body")
  if bodyNode.kind != JString:
    return err(pcrMalformedClaimIr)
  let bodyText = bodyNode.getStr("")
  if bodyText.len == 0:
    return err(pcrMalformedClaimIr)
  ok(ClaimV2Function(name: name, params: params, retSort: retSort.get(),
    bodyText: bodyText, body: nil, deps: @[]))

func claimV2Visit(idx: int; funcs: seq[ClaimV2Function]; state: var seq[int];
    order: var seq[int]): bool =
  if state[idx] == 1:
    return false
  if state[idx] == 2:
    return true
  state[idx] = 1
  for dep in funcs[idx].deps:
    let j = claimV2FindFunction(funcs, dep)
    if j < 0:
      return false
    if not claimV2Visit(j, funcs, state, order):
      return false
  state[idx] = 2
  order.add(idx)
  true

func claimV2ResolveFunctions(rawFuncs: seq[ClaimV2Function]):
    Result[seq[ClaimV2Function], PropositionCapabilityReason] =
  var funcs = rawFuncs
  for i in 0 ..< funcs.len:
    let fn = funcs[i]
    var locals: seq[ClaimV2Var] = @[]
    for p in fn.params:
      locals.add((name: p.name, sort: p.sort))
    var throwaway: seq[ClaimV2Var] = @[]
    var calls: seq[string] = @[]
    let parsed = parseClaimV2ExprText(fn.bodyText, funcs, locals, true,
      throwaway, calls)
    if parsed.isErr():
      return err(parsed.error)
    if parsed.get().sort != fn.retSort:
      return err(pcrClaimTypeMismatch)
    funcs[i].body = parsed.get().expr
    funcs[i].deps = calls
  var state = newSeq[int](funcs.len)
  var order: seq[int] = @[]
  for i in 0 ..< funcs.len:
    if state[i] == 0:
      if not claimV2Visit(i, funcs, state, order):
        return err(pcrUnsupportedClaimFunction)
  var ordered: seq[ClaimV2Function] = @[]
  for idx in order:
    ordered.add(funcs[idx])
  ok(ordered)

func claimV2FunctionCanonical(fn: ClaimV2Function): string =
  var paramText = ""
  for i, p in fn.params:
    if i > 0:
      paramText.add(",")
    paramText.add(p.name & ":" & claimV2SortName(p.sort))
  result = "DEF(" & fn.name & "([" & paramText & "]):" &
    claimV2SortName(fn.retSort) & "=" & fn.bodyText & ")"

func buildClaimV2SmtScript(draft: ClaimV2Draft): string =
  var lines: seq[string] = @[]
  lines.add("(set-logic " & smtLogicName(slQfBv) & ")")
  lines.add("(set-option :rlimit " & $z3DeterministicBudget & ")")
  for v in draft.freeVars:
    lines.add("(declare-fun " & v.name & " () " &
      irTypeToSmt(claimV2SortIrType(v.sort)) & ")")
  for fn in draft.functions:
    var header = "(define-fun " & fn.name & " ("
    for i, p in fn.params:
      if i > 0:
        header.add(" ")
      header.add("(" & p.name & " " &
        irTypeToSmt(claimV2SortIrType(p.sort)) & ")")
    header.add(") " & irTypeToSmt(claimV2SortIrType(fn.retSort)) & " ")
    lines.add(header & irExprToSmt(fn.body) & ")")
  for pre in draft.pre:
    lines.add("(assert " & irExprToSmt(pre) & ")")
  for fx in draft.fixture:
    lines.add("(assert (= " & fx.name & " " & fx.smtLiteral & "))")
  if draft.post.len == 1:
    lines.add("(assert (not " & irExprToSmt(draft.post[0]) & "))")
  else:
    var conj = "(and"
    for post in draft.post:
      conj.add(" " & irExprToSmt(post))
    conj.add(")")
    lines.add("(assert (not " & conj & "))")
  lines.add("(check-sat)")
  lines.join("\n")

func claimV2Specification(draft: ClaimV2Draft): SpecificationArtifact =
  var ir: seq[string] = @[]
  var roleLines: seq[string] = @[]
  for t in draft.preTexts:
    ir.add(t)
    roleLines.add("pre:" & t)
  for t in draft.postTexts:
    ir.add(t)
    roleLines.add("post:" & t)
  for fn in draft.functions:
    let defLine = claimV2FunctionCanonical(fn)
    ir.add(defLine)
    roleLines.add("fn:" & defLine)
  for fx in draft.fixture:
    let fxLine = "FIXTURE(" & fx.name & "=" & fx.smtLiteral & ")"
    ir.add(fxLine)
    roleLines.add("fixture:" & fxLine)
  roleLines.sort()
  SpecificationArtifact(
    canonicalSpecIR: ir,
    rawPreConditions: draft.pre,
    rawPostConditions: draft.post,
    typedClaimRoleDigest: sha256Hex(roleLines.join("|")),
    origin: soCanonicalDerived,
    ruleId: claimV2RuleId,
    ruleVersion: claimV2RuleVersion)

func claimV2ReplayTargetParts(target: string; modulePath, symbol: var string): bool {.
    raises: [].} =
  modulePath = ""
  symbol = ""
  let sep = target.find("::")
  if sep <= 0 or sep + 2 >= target.len:
    return false
  let modPart = target[0 ..< sep]
  let symPart = target[sep + 2 .. ^1]
  if modPart.len == 0 or modPart.startsWith("/") or
      modPart.startsWith("\\") or modPart.find(':') >= 0 or
      modPart.find('\\') >= 0 or modPart.find(',') >= 0 or
      not isWitnessIdentifier(symPart):
    return false
  for c in modPart:
    if c in {' ', '\t', '\n', '\r'}:
      return false
  for seg in modPart.replace('\\', '/').split('/'):
    if seg.len == 0 or seg == "." or seg == "..":
      return false
  modulePath = modPart
  symbol = symPart
  true

func claimV2ReplayArgOk(value: string): bool {.raises: [].} =
  value.len > 0 and (isWitnessLiteral(value) or isWitnessIdentifier(value))

func claimV2ParseReplayStep(node: JsonNode):
    Result[ClaimV2ReplayStep, PropositionCapabilityReason] {.raises: [].} =
  if node.isNil or node.kind != JObject or node.len != 4 or
      not node.hasKey("target") or not node.hasKey("result") or
      not node.hasKey("params") or not node.hasKey("args"):
    return err(pcrMalformedClaimIr)
  let targetNode = node.getOrDefault("target")
  let resultNode = node.getOrDefault("result")
  let paramsNode = node.getOrDefault("params")
  let argsNode = node.getOrDefault("args")
  if targetNode.kind != JString or resultNode.kind != JString or
      paramsNode.kind != JArray or argsNode.kind != JArray:
    return err(pcrMalformedClaimIr)
  var modulePath, symbol: string
  if not claimV2ReplayTargetParts(targetNode.getStr(""), modulePath, symbol):
    return err(pcrMalformedClaimIr)
  let resultVar = resultNode.getStr("")
  if not isWitnessIdentifier(resultVar) or paramsNode.len != argsNode.len:
    return err(pcrMalformedClaimIr)
  var step = ClaimV2ReplayStep(target: targetNode.getStr(""),
    resultVar: resultVar)
  var seenParams: seq[string] = @[]
  for paramNode in paramsNode.items:
    if paramNode.kind != JString or
        not isWitnessIdentifier(paramNode.getStr("")) or
        paramNode.getStr("") in seenParams:
      return err(pcrMalformedClaimIr)
    seenParams.add(paramNode.getStr(""))
    step.paramNames.add(paramNode.getStr(""))
  for argNode in argsNode.items:
    if argNode.kind != JString or not claimV2ReplayArgOk(argNode.getStr("")):
      return err(pcrMalformedClaimIr)
    step.argValues.add(argNode.getStr(""))
  ok(step)

func claimV2ParseReplayFunctionBinding(node: JsonNode):
    Result[ClaimV2ReplayFunctionBinding, PropositionCapabilityReason] {.
    raises: [].} =
  if node.isNil or node.kind != JObject or
      not node.hasKey("function"):
    return err(pcrMalformedClaimIr)
  for key, _ in node.pairs:
    if key notin ["function", "step", "law"]:
      return err(pcrMalformedClaimIr)
  let functionNode = node.getOrDefault("function")
  if functionNode.kind != JString or
      not isWitnessIdentifier(functionNode.getStr("")):
    return err(pcrMalformedClaimIr)
  let stepNode = node.getOrDefault("step")
  let lawNode = node.getOrDefault("law")
  if (stepNode.isNil) == (lawNode.isNil):
    return err(pcrMalformedClaimIr)
  var binding = ClaimV2ReplayFunctionBinding(
    functionName: functionNode.getStr(""))
  if not stepNode.isNil:
    if stepNode.kind != JString or
        not isWitnessIdentifier(stepNode.getStr("")):
      return err(pcrMalformedClaimIr)
    binding.stepResult = stepNode.getStr("")
  else:
    if lawNode.kind != JBool or not lawNode.getBool():
      return err(pcrMalformedClaimIr)
    binding.law = true
  ok(binding)

func claimV2ParseRelationalReplayBinding(node: JsonNode):
    Result[Option[ClaimV2ReplayBinding], PropositionCapabilityReason] {.
    raises: [].} =
  for key, _ in node.pairs:
    if key notin ["kind", "steps", "bindings"]:
      return err(pcrMalformedClaimIr)
  let kindNode = node.getOrDefault("kind")
  let stepsNode = node.getOrDefault("steps")
  let bindingsNode = node.getOrDefault("bindings")
  if kindNode.kind != JString or kindNode.getStr("") != "relational" or
      stepsNode.isNil or stepsNode.kind != JArray or stepsNode.len == 0 or
      bindingsNode.isNil or bindingsNode.kind != JArray or
      bindingsNode.len == 0:
    return err(pcrMalformedClaimIr)
  var binding = ClaimV2ReplayBinding(kind: "relational")
  var resultVars: seq[string] = @[]
  for stepNode in stepsNode.items:
    let parsed = claimV2ParseReplayStep(stepNode)
    if parsed.isErr():
      return err(parsed.error)
    let step = parsed.get()
    if step.resultVar in resultVars:
      return err(pcrMalformedClaimIr)
    resultVars.add(step.resultVar)
    binding.steps.add(step)
  var functionNames: seq[string] = @[]
  var boundSteps: seq[string] = @[]
  for bindingNode in bindingsNode.items:
    let parsed = claimV2ParseReplayFunctionBinding(bindingNode)
    if parsed.isErr():
      return err(parsed.error)
    let functionBinding = parsed.get()
    if functionBinding.functionName in functionNames:
      return err(pcrMalformedClaimIr)
    functionNames.add(functionBinding.functionName)
    if functionBinding.law:
      binding.functionBindings.add(functionBinding)
      continue
    if functionBinding.stepResult notin resultVars or
        functionBinding.stepResult in boundSteps:
      return err(pcrMalformedClaimIr)
    boundSteps.add(functionBinding.stepResult)
    binding.functionBindings.add(functionBinding)
  if boundSteps.len != binding.steps.len:
    return err(pcrMalformedClaimIr)
  ok(some(binding))

func claimV2ParseReplayBinding(node: JsonNode):
    Result[Option[ClaimV2ReplayBinding], PropositionCapabilityReason] {.
    raises: [].} =
  ## Parse the optional closed claim-v2 `replay` binding. Missing node ->
  ## none; any malformed shape fails closed with MALFORMED_CLAIM_IR.
  if node.isNil:
    return ok(none(ClaimV2ReplayBinding))
  if node.kind != JObject:
    return err(pcrMalformedClaimIr)
  let kindNode = node.getOrDefault("kind")
  if not kindNode.isNil:
    return claimV2ParseRelationalReplayBinding(node)
  for key, _ in node.pairs:
    if key notin ["file", "func", "field", "grounding"]:
      return err(pcrMalformedClaimIr)
  let fileNode = node.getOrDefault("file")
  let funcNode = node.getOrDefault("func")
  let fieldNode = node.getOrDefault("field")
  if fileNode.isNil or fileNode.kind != JString or
      funcNode.isNil or funcNode.kind != JString or
      fieldNode.isNil or fieldNode.kind != JString:
    return err(pcrMalformedClaimIr)
  let relFile = fileNode.getStr("")
  let funcName = funcNode.getStr("")
  let fieldName = fieldNode.getStr("")
  if relFile.len == 0 or funcName.len == 0 or fieldName.len == 0:
    return err(pcrMalformedClaimIr)
  # Fail-closed path discipline: a repo-relative source path with no drive
  # or root prefix and no `..` traversal segment.
  if relFile.startsWith("/") or relFile.startsWith("\\") or
      relFile.find(':') >= 0:
    return err(pcrMalformedClaimIr)
  for seg in relFile.replace('\\', '/').split('/'):
    if seg == "..":
      return err(pcrMalformedClaimIr)
  var binding = ClaimV2ReplayBinding(file: relFile, functionName: funcName,
    field: fieldName)
  let groundingNode = node.getOrDefault("grounding")
  if not groundingNode.isNil:
    if groundingNode.kind != JObject:
      return err(pcrMalformedClaimIr)
    for key, _ in groundingNode.pairs:
      if key notin ["normativeClause", "normativeRequiresPreservation",
          "normativeWireWidthBits", "normativeProvenance",
          "adoptedOverlayPresent", "adoptedOverlayProvenance"]:
        return err(pcrMalformedClaimIr)
    let clauseNode = groundingNode.getOrDefault("normativeClause")
    if not clauseNode.isNil:
      if clauseNode.kind != JBool:
        return err(pcrMalformedClaimIr)
      binding.grounding.normativeClause = clauseNode.getBool()
    let preserveNode =
      groundingNode.getOrDefault("normativeRequiresPreservation")
    if not preserveNode.isNil:
      if preserveNode.kind != JBool:
        return err(pcrMalformedClaimIr)
      binding.grounding.normativeRequiresPreservation = preserveNode.getBool()
    let overlayNode = groundingNode.getOrDefault("adoptedOverlayPresent")
    if not overlayNode.isNil:
      if overlayNode.kind != JBool:
        return err(pcrMalformedClaimIr)
      binding.grounding.adoptedOverlayPresent = overlayNode.getBool()
    let provenanceNode = groundingNode.getOrDefault("normativeProvenance")
    if not provenanceNode.isNil:
      if provenanceNode.kind != JString:
        return err(pcrMalformedClaimIr)
      binding.grounding.normativeProvenance = provenanceNode.getStr("")
    let overlayProvNode =
      groundingNode.getOrDefault("adoptedOverlayProvenance")
    if not overlayProvNode.isNil:
      if overlayProvNode.kind != JString:
        return err(pcrMalformedClaimIr)
      binding.grounding.adoptedOverlayProvenance = overlayProvNode.getStr("")
    let widthNode = groundingNode.getOrDefault("normativeWireWidthBits")
    if not widthNode.isNil:
      if widthNode.kind != JInt:
        return err(pcrMalformedClaimIr)
      let width = widthNode.getInt()
      if width < 0 or width > 1024:
        return err(pcrMalformedClaimIr)
      binding.grounding.normativeWireWidthBits = int(width)
  ok(some(binding))

proc classifyStructuredClaimV2(p: PropositionInput):
    Result[ClaimV2Draft, PropositionCapabilityReason] {.raises: [].} =
  var raw: JsonNode
  try:
    raw = parseJson(p.expression)
  except CatchableError:
    return err(pcrMalformedClaimIr)
  if raw.isNil or raw.kind != JObject:
    return err(pcrMalformedClaimIr)
  for key, _ in raw.pairs:
    if key notin ["version", "targets", "functions", "pre", "post", "fixture",
        "replay"]:
      return err(pcrMalformedClaimIr)
  let version = raw.getOrDefault("version")
  if version.isNil or version.kind != JInt:
    return err(pcrMalformedClaimIr)
  if version.getInt() != 2:
    return err(pcrUnsupportedClaimVersion)
  let targetsNode = raw.getOrDefault("targets")
  if targetsNode.isNil or targetsNode.kind != JArray or targetsNode.len == 0:
    return err(pcrMalformedClaimIr)
  var targets: seq[string] = @[]
  for t in targetsNode.items:
    if t.kind != JString or t.getStr("").len == 0:
      return err(pcrMalformedClaimIr)
    if t.getStr("") in targets:
      return err(pcrMalformedClaimIr)
    targets.add(t.getStr(""))
  if p.target notin targets:
    return err(pcrUnsupportedTargetMismatch)
  var rawFuncs: seq[ClaimV2Function] = @[]
  let functionsNode = raw.getOrDefault("functions")
  if not functionsNode.isNil:
    if functionsNode.kind != JArray:
      return err(pcrMalformedClaimIr)
    var seenNames: seq[string] = @[]
    for fnNode in functionsNode.items:
      let fnRes = claimV2ParseFunctionJSON(fnNode)
      if fnRes.isErr():
        return err(fnRes.error)
      let fnObj = fnRes.get()
      if fnObj.name in seenNames:
        return err(pcrMalformedClaimIr)
      seenNames.add(fnObj.name)
      rawFuncs.add(fnObj)
  let funcsRes = claimV2ResolveFunctions(rawFuncs)
  if funcsRes.isErr():
    return err(funcsRes.error)
  let funcs = funcsRes.get()
  var vars: seq[ClaimV2Var] = @[]
  var preTexts: seq[string] = @[]
  var postTexts: seq[string] = @[]
  var preExprs: seq[IRExpr] = @[]
  var postExprs: seq[IRExpr] = @[]
  let preNode = raw.getOrDefault("pre")
  if not preNode.isNil:
    if preNode.kind != JArray:
      return err(pcrMalformedClaimIr)
    for c in preNode.items:
      if c.kind != JString or c.getStr("").len == 0:
        return err(pcrMalformedClaimIr)
      let text = c.getStr("")
      var calls: seq[string] = @[]
      let parsed = parseClaimV2ExprText(text, funcs, @[], false, vars, calls)
      if parsed.isErr():
        return err(parsed.error)
      if parsed.get().sort != csBool:
        return err(pcrClaimNotBoolean)
      preTexts.add(text)
      preExprs.add(parsed.get().expr)
  let postNode = raw.getOrDefault("post")
  if postNode.isNil or postNode.kind != JArray or postNode.len == 0:
    return err(pcrMalformedClaimIr)
  for c in postNode.items:
    if c.kind != JString or c.getStr("").len == 0:
      return err(pcrMalformedClaimIr)
    let text = c.getStr("")
    var calls: seq[string] = @[]
    let parsed = parseClaimV2ExprText(text, funcs, @[], false, vars, calls)
    if parsed.isErr():
      return err(parsed.error)
    if parsed.get().sort != csBool:
      return err(pcrClaimNotBoolean)
    postTexts.add(text)
    postExprs.add(parsed.get().expr)
  vars.sort(proc (a, b: ClaimV2Var): int = cmp(a.name, b.name))
  var fixture: seq[ClaimV2Fixture] = @[]
  let fixtureNode = raw.getOrDefault("fixture")
  if not fixtureNode.isNil:
    if fixtureNode.kind != JObject:
      return err(pcrMalformedClaimIr)
    for key, val in fixtureNode.pairs:
      var found = none(ClaimV2Var)
      for v in vars:
        if v.name == key:
          found = some(v)
          break
      if found.isNone:
        return err(pcrMalformedClaimIr)
      if found.get().sort == csBitVec64:
        if val.kind != JInt:
          return err(pcrClaimTypeMismatch)
        fixture.add((name: key, smtLiteral: bvLiteral(int64(val.getInt()))))
      else:
        if val.kind != JBool:
          return err(pcrClaimTypeMismatch)
        fixture.add((name: key,
          smtLiteral: (if val.getBool(): "true" else: "false")))
    fixture.sort(proc (a, b: ClaimV2Fixture): int = cmp(a.name, b.name))
  let replayRes = claimV2ParseReplayBinding(raw.getOrDefault("replay"))
  if replayRes.isErr():
    return err(replayRes.error)
  let replayBinding = replayRes.get()
  var draft = ClaimV2Draft(targets: targets, functions: funcs,
    preTexts: preTexts, postTexts: postTexts, pre: preExprs, post: postExprs,
    freeVars: vars, fixture: fixture, replay: replayBinding)
  draft.script = buildClaimV2SmtScript(draft)
  ok(draft)

func claimV2EvidenceBundle(spec: SpecificationArtifact; draft: ClaimV2Draft;
    status: SolverStatus): EvidenceBundle =
  var bundle = EvidenceBundle()
  bundle.specificationArtifact = spec
  bundle.facts.specOrigin = $soCanonicalDerived
  bundle.dependencySnapshot = captureDependencySnapshot(draft.targets, claimV2RuleId)
  bundle.facts.solver.smtHash = sha256Hex(draft.script)
  if status != sosProcessError:
    bundle.facts.solver.solverIdentity = "z3"
  bundle

func claimV2Signal(status: SolverStatus): ClaimSignal =
  result = psUnknown
  if status == sosSat:
    result = psCounterexample
  elif status == sosUnsat:
    result = psUnsat

func claimV2SolverStatusName(status: SolverStatus): string =
  result = "unknown"
  if status == sosSat:
    result = "sat"
  elif status == sosUnsat:
    result = "unsat"
  elif status == sosTimeout:
    result = "timeout"
  elif status == sosResourceLimit:
    result = "resourceLimit"
  elif status == sosProcessError:
    result = "processError"
  elif status == sosParseError:
    result = "parseError"

func claimV2UnknownReason(status: SolverStatus): string =
  result = ""
  if status == sosSat or status == sosUnsat:
    return
  if status == sosTimeout:
    result = "CLAIM_SOLVER_TIMEOUT"
  elif status == sosResourceLimit:
    result = "CLAIM_SOLVER_RESOURCE_LIMIT"
  elif status == sosProcessError:
    result = "CLAIM_SOLVER_UNAVAILABLE"
  elif status == sosParseError:
    result = "CLAIM_SOLVER_PARSE_ERROR"
  else:
    result = "CLAIM_SOLVER_UNKNOWN"

func claimV2ModelBindings(draft: ClaimV2Draft;
    rawBindings: seq[ModelBinding]): seq[ModelBinding] =
  var picked: seq[ModelBinding] = @[]
  for b in rawBindings:
    for v in draft.freeVars:
      if v.name == b.name:
        picked.add(b)
        break
  picked.sort(proc (a, b: ModelBinding): int =
    result = cmp(a.name, b.name)
    if result == 0:
      result = cmp(a.sort, b.sort)
    if result == 0:
      result = cmp(a.value, b.value))
  picked

func claimV2ModelComplete(draft: ClaimV2Draft;
    rawBindings: seq[ModelBinding]; status: SolverStatus): bool =
  if status != sosSat:
    return false
  for v in draft.freeVars:
    var found = false
    let wantedSort = irTypeToSmt(claimV2SortIrType(v.sort))
    for b in rawBindings:
      if b.name == v.name and b.sort == wantedSort:
        found = true
        break
    if not found:
      return false
  true

func claimV2ModelJson(bindings: seq[ModelBinding]): JsonNode =
  result = newJArray()
  for b in bindings:
    result.add(%*{"name": b.name, "sort": b.sort, "value": b.value})

func claimV2FreeVarsJson(draft: ClaimV2Draft): JsonNode =
  result = newJArray()
  for v in draft.freeVars:
    result.add(%*{"name": v.name, "sort": claimV2SortName(v.sort)})

func claimV2ModelDigest(model: JsonNode): string {.raises: [].} =
  "sha256:" & sha256Hex($model)

func claimV2ModelBinding(bindings: seq[ModelBinding]; name: string):
    Option[ModelBinding] {.raises: [].} =
  for binding in bindings:
    if binding.name == name:
      return some(binding)
  none(ModelBinding)

func claimV2IntLiteral(value: int64): IRExpr {.raises: [].} =
  IRExpr(kind: irLit, litVal: value, litU64: 0'u64,
    typ: irTypeBitVec64())

func claimV2BvLiteral(text: string): Option[IRExpr] {.raises: [].} =
  ## Preserve the exact BV64 bit pattern without introducing a new u64-domain
  ## marker. A model variable has no literal signedness of its own; adding
  ## `litU64` here would incorrectly change signed comparisons to unsigned.
  var value: int64
  if text.len == 18 and text.startsWith("#x"):
    for c in text[2 .. ^1]:
      if c notin {'0'..'9', 'a'..'f', 'A'..'F'}:
        return none(IRExpr)
    value = z3BvHexToI64(text)
  else:
    let concrete = parseConcreteLiteral(text)
    if concrete.isNone or concrete.get().kind != ckInt:
      return none(IRExpr)
    value = concrete.get().i
  some(IRExpr(kind: irLit, litVal: value, litU64: 0'u64,
    typ: irTypeBitVec64()))

func claimV2BoolLiteral(value: bool): IRExpr {.raises: [].} =
  irEq(claimV2IntLiteral(1), claimV2IntLiteral(if value: 1 else: 0))

func claimV2ModelExpr(binding: ModelBinding; sort: ClaimV2Sort):
    Option[IRExpr] {.raises: [].} =
  if sort == csBool:
    if binding.value == "true" or binding.value == "1":
      return some(claimV2BoolLiteral(true))
    if binding.value == "false" or binding.value == "0":
      return some(claimV2BoolLiteral(false))
    return none(IRExpr)
  claimV2BvLiteral(binding.value)

func claimV2BindingNimLiteral(binding: ModelBinding; sort: ClaimV2Sort): string {.
    raises: [].} =
  ## Render an exact solver value as a valid Nim scalar literal. Invalid or
  ## unsupported values return an empty string; no default value is guessed.
  if sort == csBool:
    if binding.value == "true" or binding.value == "1":
      return "true"
    if binding.value == "false" or binding.value == "0":
      return "false"
    return ""
  let literal = claimV2BvLiteral(binding.value)
  if literal.isNone:
    return ""
  $literal.get().litVal

func claimV2FixtureExpr(text: string; sort: ClaimV2Sort):
    Option[IRExpr] {.raises: [].} =
  if sort == csBool:
    if text == "true": return some(claimV2BoolLiteral(true))
    if text == "false": return some(claimV2BoolLiteral(false))
    return none(IRExpr)
  claimV2BvLiteral(text)

func claimV2ReplayFunctionBinding(replay: ClaimV2ReplayBinding;
    name: string): Option[ClaimV2ReplayFunctionBinding] {.raises: [].} =
  for binding in replay.functionBindings:
    if binding.functionName == name:
      return some(binding)
  none(ClaimV2ReplayFunctionBinding)

func claimV2ReplayStep(replay: ClaimV2ReplayBinding; resultVar: string):
    Option[ClaimV2ReplayStep] {.raises: [].} =
  for step in replay.steps:
    if step.resultVar == resultVar:
      return some(step)
  none(ClaimV2ReplayStep)

func claimV2ConcreteEqual(lhs, rhs: ConcreteValue): bool {.raises: [].} =
  if lhs.kind != rhs.kind:
    return false
  if lhs.kind == ckInt:
    lhs.i == rhs.i
  else:
    lhs.b == rhs.b

func claimV2ReplayLiteralValue(e: IRExpr; draft: ClaimV2Draft;
    model: seq[ModelBinding];
    localArgs: seq[tuple[name: string; value: IRExpr]]):
    Option[ConcreteValue] {.raises: [].} =
  ## Evaluate only the closed argument forms that can be compared without an
  ## observation: an IR literal or a free/local variable instantiated from the
  ## exact solver model. Calls and step variables deliberately do not match.
  var actual = e
  if actual.kind == irVar:
    for local in localArgs:
      if local.name == actual.varName:
        actual = local.value
        break
  if actual.kind == irLit:
    return evalConcreteIr(actual, initTable[string, ConcreteValue]())
  if actual.kind == irVar:
    for variable in draft.freeVars:
      if variable.name == actual.varName:
        let modelBinding = claimV2ModelBinding(model, variable.name)
        if modelBinding.isNone:
          return none(ConcreteValue)
        let modelExpr = claimV2ModelExpr(modelBinding.get(), variable.sort)
        if modelExpr.isNone:
          return none(ConcreteValue)
        return evalConcreteIr(modelExpr.get(),
          initTable[string, ConcreteValue]())
  none(ConcreteValue)

func claimV2ReplayArgMatches(e: IRExpr; expected: string; draft: ClaimV2Draft;
    model: seq[ModelBinding]; replay: ClaimV2ReplayBinding;
    localArgs: seq[tuple[name: string; value: IRExpr]]): bool {.raises: [].} =
  ## Check that a claim call argument denotes the same closed value as the
  ## corresponding source-step argument. A prior result must be the result of
  ## the bound call, not merely a value that might coincide after execution.
  var actual = e
  if actual.kind == irVar:
    for local in localArgs:
      if local.name == actual.varName:
        actual = local.value
        break
  for step in replay.steps:
    if step.resultVar == expected:
      if actual.kind == irCall:
        let functionBinding = claimV2ReplayFunctionBinding(replay, actual.callName)
        return functionBinding.isSome and
          functionBinding.get().stepResult == expected
      return actual.kind == irVar and actual.varName == expected
  var expectedVariable = none(ClaimV2Var)
  for variable in draft.freeVars:
    if variable.name == expected:
      expectedVariable = some(variable)
      break
  if expectedVariable.isSome:
    if actual.kind == irVar and actual.varName == expected:
      return true
    let modelBinding = claimV2ModelBinding(model, expected)
    if modelBinding.isNone:
      return false
    let modelExpr = claimV2ModelExpr(modelBinding.get(),
      expectedVariable.get().sort)
    if modelExpr.isNone:
      return false
    let expectedValue = evalConcreteIr(modelExpr.get(),
      initTable[string, ConcreteValue]())
    let actualValue = claimV2ReplayLiteralValue(actual, draft, model, localArgs)
    return expectedValue.isSome and actualValue.isSome and
      claimV2ConcreteEqual(expectedValue.get(), actualValue.get())
  let expectedValue = parseConcreteLiteral(expected)
  if expectedValue.isNone:
    return false
  let actualValue = claimV2ReplayLiteralValue(actual, draft, model, localArgs)
  actualValue.isSome and
    claimV2ConcreteEqual(expectedValue.get(), actualValue.get())

func claimV2TransformReplayExpr(e: IRExpr; draft: ClaimV2Draft;
    model: seq[ModelBinding]; replay: ClaimV2ReplayBinding;
    localArgs: seq[tuple[name: string; value: IRExpr]] = @[]):
    Option[IRExpr] {.raises: [].} =
  ## Instantiate a claim expression over exact model inputs and observed step
  ## results. Formal laws are inlined only when explicitly bound; every other
  ## user call must name an observed source step. Unsupported shapes fail closed.
  if e == nil:
    return none(IRExpr)
  case e.kind
  of irLit:
    some(e)
  of irVar:
    for local in localArgs:
      if local.name == e.varName:
        return some(local.value)
    for variable in draft.freeVars:
      if variable.name == e.varName:
        let binding = claimV2ModelBinding(model, variable.name)
        if binding.isNone:
          return none(IRExpr)
        return claimV2ModelExpr(binding.get(), variable.sort)
    none(IRExpr)
  of irBinOp:
    let lhs = claimV2TransformReplayExpr(e.binLhs, draft, model, replay,
      localArgs)
    let rhs = claimV2TransformReplayExpr(e.binRhs, draft, model, replay,
      localArgs)
    if lhs.isNone or rhs.isNone:
      return none(IRExpr)
    some(IRExpr(kind: irBinOp, binOp: e.binOp, binLhs: lhs.get(),
      binRhs: rhs.get(), typ: e.typ))
  of irUnaryOp:
    let arg = claimV2TransformReplayExpr(e.unaryArg, draft, model, replay,
      localArgs)
    if arg.isNone:
      return none(IRExpr)
    some(IRExpr(kind: irUnaryOp, unaryOp: e.unaryOp, unaryArg: arg.get(),
      typ: e.typ))
  of irIf:
    let cond = claimV2TransformReplayExpr(e.ifCond, draft, model, replay,
      localArgs)
    let thenExpr = claimV2TransformReplayExpr(e.ifThen, draft, model, replay,
      localArgs)
    let elseExpr = claimV2TransformReplayExpr(e.ifElse, draft, model, replay,
      localArgs)
    if cond.isNone or thenExpr.isNone or elseExpr.isNone:
      return none(IRExpr)
    some(IRExpr(kind: irIf, ifCond: cond.get(), ifThen: thenExpr.get(),
      ifElse: elseExpr.get(), typ: e.typ))
  of irCall:
    if e.callName in ["and", "or"]:
      if e.callArgs.len != 2:
        return none(IRExpr)
      let lhs = claimV2TransformReplayExpr(e.callArgs[0], draft, model,
        replay, localArgs)
      let rhs = claimV2TransformReplayExpr(e.callArgs[1], draft, model,
        replay, localArgs)
      if lhs.isNone or rhs.isNone:
        return none(IRExpr)
      let op = if e.callName == "and": boAnd else: boOr
      return some(IRExpr(kind: irBinOp, binOp: op, binLhs: lhs.get(),
        binRhs: rhs.get(), typ: e.typ))
    # Casts and min/max are deliberately outside this first concrete replay
    # subset. They remain explicit UNKNOWN rather than being guessed.
    if e.callName in ["opCastToBool", "opCastToBv64", "min", "max"]:
      return none(IRExpr)
    let functionIndex = claimV2FindFunction(draft.functions, e.callName)
    if functionIndex < 0:
      return none(IRExpr)
    let function = draft.functions[functionIndex]
    var argExprs: seq[IRExpr] = @[]
    for arg in e.callArgs:
      let transformed = claimV2TransformReplayExpr(arg, draft, model, replay,
        localArgs)
      if transformed.isNone:
        return none(IRExpr)
      argExprs.add(transformed.get())
    let functionBinding = claimV2ReplayFunctionBinding(replay, e.callName)
    if functionBinding.isNone:
      return none(IRExpr)
    let binding = functionBinding.get()
    if binding.stepResult.len > 0:
      let step = claimV2ReplayStep(replay, binding.stepResult)
      if step.isNone or step.get().paramNames.len != e.callArgs.len or
          function.params.len != e.callArgs.len:
        return none(IRExpr)
      for j in 0 ..< e.callArgs.len:
        if not claimV2ReplayArgMatches(e.callArgs[j], step.get().argValues[j],
            draft, model, replay, localArgs):
          return none(IRExpr)
      return some(IRExpr(kind: irVar, varName: binding.stepResult,
        varType: claimV2SortIrType(function.retSort),
        typ: claimV2SortIrType(function.retSort)))
    if not binding.law or function.params.len != argExprs.len:
      return none(IRExpr)
    var nestedArgs: seq[tuple[name: string; value: IRExpr]] = @[]
    for i, param in function.params:
      nestedArgs.add((name: param.name, value: argExprs[i]))
    claimV2TransformReplayExpr(function.body, draft, model, replay, nestedArgs)
  of irCast, irLet, irCase, irLoop, irRecCall, irFloatLit, irStringLit:
    none(IRExpr)

func claimV2Conjunction(exprs: seq[IRExpr]): Option[IRExpr] {.raises: [].} =
  var combined = claimV2BoolLiteral(true)
  for expr in exprs:
    if expr == nil:
      return none(IRExpr)
    combined = irAnd(combined, expr)
  some(combined)

func claimV2RelationalRelation(draft: ClaimV2Draft; model: seq[ModelBinding];
    replay: ClaimV2ReplayBinding):
    Option[tuple[replayPost: IRExpr; property: IRExpr]] {.raises: [].} =
  ## Build the exact replay relation. Agreement means the observed values
  ## satisfy pre/fixture and falsify post, matching the SAT counterexample.
  var assumptions: seq[IRExpr] = @[]
  for expr in draft.pre:
    let transformed = claimV2TransformReplayExpr(expr, draft, model, replay)
    if transformed.isNone:
      return none(tuple[replayPost: IRExpr; property: IRExpr])
    assumptions.add(transformed.get())
  for fixture in draft.fixture:
    var variable = none(ClaimV2Var)
    for candidate in draft.freeVars:
      if candidate.name == fixture.name:
        variable = some(candidate)
        break
    if variable.isNone:
      return none(tuple[replayPost: IRExpr; property: IRExpr])
    let modelBinding = claimV2ModelBinding(model, variable.get().name)
    if modelBinding.isNone:
      return none(tuple[replayPost: IRExpr; property: IRExpr])
    let modelExpr = claimV2ModelExpr(modelBinding.get(), variable.get().sort)
    let fixtureExpr = claimV2FixtureExpr(fixture.smtLiteral,
      variable.get().sort)
    if modelExpr.isNone or fixtureExpr.isNone:
      return none(tuple[replayPost: IRExpr; property: IRExpr])
    assumptions.add(irEq(modelExpr.get(), fixtureExpr.get()))
  let assumption = claimV2Conjunction(assumptions)
  if assumption.isNone:
    return none(tuple[replayPost: IRExpr; property: IRExpr])
  var posts: seq[IRExpr] = @[]
  for expr in draft.post:
    let transformed = claimV2TransformReplayExpr(expr, draft, model, replay)
    if transformed.isNone:
      return none(tuple[replayPost: IRExpr; property: IRExpr])
    posts.add(transformed.get())
  let property = claimV2Conjunction(posts)
  if property.isNone:
    return none(tuple[replayPost: IRExpr; property: IRExpr])
  let violation = irAnd(assumption.get(), irNot(property.get()))
  some((replayPost: irNot(violation), property: property.get()))

type ClaimV2ReplayAttempt = object
  ## Outcome of the optional source-grounded replay binding for one
  ## clDisproved claim. `agreed` is true only when the pinned source replay
  ## ran, agreed with the obligation, and the grounding classification
  ## derived gvDisproved; every other outcome carries a closed
  ## replay-unsupported token and never fabricates an observation. The
  ## sensitivity fields record the automatic in-run source-sensitivity check
  ## (pinned agrees, fixed disagrees, mutated agrees) deterministically.
  agreed: bool
  unsupportedReason: string
  witnessDigest: string
  witnessPayload: seq[string]
  sensitivityChecked: bool
  sensitivitySensitive: bool
  sensitivityPinned: string
  sensitivityFixed: string
  sensitivityMutated: string

func claimV2ReplayRefusal(reason, diagnostics: string;
    attempt = ClaimV2ReplayAttempt()):
    tuple[attempt: ClaimV2ReplayAttempt; diagnostics: string] {.raises: [].} =
  var a = attempt
  a.agreed = false
  a.unsupportedReason = reason
  a.witnessDigest = ""
  a.witnessPayload = @[]
  (a, diagnostics)

func claimV2AnalysisUnsupportedToken(analysisErr: string): string {.raises: [].} =
  ## Deterministic closed token for a source-grounded obligation analysis
  ## failure: subject/signature/field shape is an unsupported call shape;
  ## AST or no-narrowing-obligation outcomes are unsupported property types.
  if analysisErr.startsWith("UNSUPPORTED_SUBJECT:"):
    "unsupported-call-shape"
  else:
    "unsupported-type"

func payloadLineValue(s: string): string {.raises: [].} =
  ## Witness payload lines are newline-joined and digest-bound, so a measured
  ## value must never carry a line break.
  s.replace('\n', ' ').replace('\r', ' ')

proc claimV2ExtractionEvidence(moduleRelPath, symbol, source,
    subjectRepository, subjectCommit, claimSpecDigest: string;
    sourceBound: var bool; carrierOut: var ExtractionCarrierOutcome;
    prefix: string = "extraction"; differentialBlocked: ptr bool = nil): seq[string] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Extracted-IR evidence for a replay-bound claim-v2 witness (issue #1783
  ## criterion 2): extract the replay-bound function's body from the PINNED
  ## subject source through the external IR materializer (declared subject
  ## binding over the claim's repository/commit, loss-free translation,
  ## binding-universe correspondence) and run the Nim/Lean reference-extractor
  ## differential, then render both as deterministic witness payload lines.
  ## `sourceBound` is true only for a loss-free, binding-complete extraction;
  ## the differential is always recorded, including named unavailability. The
  ## optional `differentialBlocked` output is set for outcomes that block
  ## relational replay; grounded width-law callers leave it nil.
  result = @[]
  sourceBound = false
  if differentialBlocked != nil: differentialBlocked[] = false
  let blob = sha256Hex(source)
  var binding = newJObject()
  binding["schemaVersion"] = %"axiom.subject-binding.v1"
  binding["repository"] = %subjectRepository
  binding["commit"] = %subjectCommit
  binding["language"] = %"nim"
  binding["version"] = %"ax-claim-v2-replay-v1"
  binding["target"] = %""
  binding["features"] = newJArray()
  var sym = newJObject()
  sym["name"] = %symbol
  sym["sourceLines"] = %""
  var syms = newJArray()
  syms.add(sym)
  var modNode = newJObject()
  modNode["module"] = %moduleRelPath
  modNode["symbols"] = syms
  modNode["blobSha256"] = %blob
  var mods = newJArray()
  mods.add(modNode)
  binding["modules"] = mods
  result.add(prefix & ".module=" & moduleRelPath)
  result.add(prefix & ".symbol=" & symbol)
  result.add(prefix & ".blobSha256=" & blob)
  let carrier = extractNimCarrier(moduleRelPath, symbol, source,
    claimSpecDigest, binding)
  carrierOut = carrier
  if carrier.record.status == xsExtracted:
    result.add(prefix & ".status=extracted")
    result.add(prefix & ".irDigest=" & carrier.record.irDigest)
    result.add(prefix & ".completenessDigest=" &
      carrier.record.completeness.completenessDigest)
    result.add(prefix & ".translationLossFree=" &
      $carrier.record.completeness.translationLossFree)
    result.add(prefix & ".bindingUniverseComplete=" &
      $carrier.record.completeness.bindingUniverseComplete)
    result.add(prefix & ".sourceBindingCount=" &
      $carrier.record.completeness.sourceBindingCount)
    result.add(prefix & ".irBindingCount=" &
      $carrier.record.completeness.irBindingCount)
    result.add(prefix & ".modelBoundary=" &
      payloadLineValue(carrier.record.modelBoundary))
    sourceBound = carrier.record.completeness.translationLossFree and
      carrier.record.completeness.bindingUniverseComplete
  else:
    result.add(prefix & ".status=unsupported")
    result.add(prefix & ".unsupportedCode=" & $carrier.record.unsupportedCode)
    result.add(prefix & ".reason=" &
      payloadLineValue(carrier.record.unsupportedDetail))
  try:
    let agree = runExtractionAgreement(source, symbol)
    if differentialBlocked != nil:
      # Only a missing worker binary is clean named unavailability. Worker IO
      # failures, missing output, and every other non-agreement verdict block.
      differentialBlocked[] = agree.verdict != eaAgree and
        not (agree.verdict == eaReferenceError and
          agree.reason.startsWith("reference extractor binary unavailable:"))
    result.add(prefix & ".differential=" & $agree.verdict)
    if agree.verdict == eaAgree:
      result.add(prefix & ".nimDigest=" & agree.nimDigest)
      result.add(prefix & ".leanDigest=" & agree.leanDigest)
    else:
      result.add(prefix & ".differentialReason=" &
        payloadLineValue(agree.reason))
  except CatchableError:
    if differentialBlocked != nil: differentialBlocked[] = true
    result.add(prefix & ".differential=eaInternalError")
    result.add(prefix & ".differentialReason=" &
      "reference extractor invocation failed")

proc claimV2ProjectCommitProblem(projectRoot, subjectCommit: string;
    binding: ClaimV2ReplayBinding): string {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Replay admission requires the measured checkout HEAD to equal the claim's
  ## subject commit and every explicit replay module to equal its HEAD blob.
  ## The declared value is never used as a substitute for either measurement.
  if projectRoot.strip().len == 0:
    return "fixture-missing"
  try:
    let subjectMeasurement = captureRunSubject(projectRoot)
    if subjectMeasurement.isErr:
      return "subject-unavailable"
    let actual = subjectMeasurement.get{"commit"}.getStr("")
    if actual.len != 40 or
        actual.toLowerAscii() != subjectCommit.toLowerAscii():
      return "subject-unavailable"
    var modulePaths: seq[string] = @[]
    if binding.kind == "relational":
      for step in binding.steps:
        var modulePath, symbol: string
        if claimV2ReplayTargetParts(step.target, modulePath, symbol) and
            modulePath notin modulePaths:
          modulePaths.add(modulePath)
    else:
      modulePaths.add(binding.file)
    if modulePaths.len > 0:
      let cfg = ReplayConfig(subjectRepoRoot: projectRoot,
        subjectModulePath: modulePaths[0], subjectModulePaths: modulePaths)
      let moduleMeasurement = measureRelationalModuleDigest(cfg, projectRoot)
      if moduleMeasurement.error.len > 0:
        return "subject-unavailable"
  except Exception:
    return "subject-unavailable"
  ""

func claimV2CallCount(e: IRExpr; name: string): int {.raises: [].} =
  if e == nil:
    return 0
  case e.kind
  of irCall:
    result = if e.callName == name: 1 else: 0
    for arg in e.callArgs:
      result += claimV2CallCount(arg, name)
  of irBinOp:
    result = claimV2CallCount(e.binLhs, name) +
      claimV2CallCount(e.binRhs, name)
  of irUnaryOp:
    result = claimV2CallCount(e.unaryArg, name)
  of irIf:
    result = claimV2CallCount(e.ifCond, name) +
      claimV2CallCount(e.ifThen, name) + claimV2CallCount(e.ifElse, name)
  of irCast:
    result = claimV2CallCount(e.castExpr, name)
  else:
    discard

type ClaimV2RelationalStepsResult = object
  steps: seq[CallSequenceStep]
  sorts: seq[ClaimV2Sort]
  paramSorts: seq[seq[ClaimV2Sort]]
  extractionLines: seq[string]
  refusal: Option[ClaimV2ReplayAttempt]
  diagnostics: string

func claimV2RelationalStepsFailure(reason, diagnostics: string):
    ClaimV2RelationalStepsResult {.raises: [].} =
  let refusal = claimV2ReplayRefusal(reason, diagnostics)
  result.refusal = some(refusal.attempt)
  result.diagnostics = refusal.diagnostics

proc claimV2RelationalSourceSteps(root: string;
    binding: ClaimV2ReplayBinding; draft: ClaimV2Draft;
    model: seq[ModelBinding]; subjectRepository, subjectCommit,
    claimSpecDigest: string): ClaimV2RelationalStepsResult {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## Extract and type-check the closed source steps separately from claim
  ## relation construction, keeping each verification stage reviewable.
  result = ClaimV2RelationalStepsResult(
    refusal: none(ClaimV2ReplayAttempt))
  for i, step in binding.steps:
    var modulePath, symbol: string
    if not claimV2ReplayTargetParts(step.target, modulePath, symbol) or
        step.target notin draft.targets:
      return claimV2RelationalStepsFailure("unsupported-call-shape",
        "relational step target is not a declared claim target")
    for variable in draft.freeVars:
      if variable.name == step.resultVar:
        return claimV2RelationalStepsFailure("unsupported-call-shape",
          "step result collides with a claim variable")
    # Relational targets are resolved only below the declared subject root;
    # never fall back to an Axiom/CWD module with the same relative name.
    let moduleAbs = joinPath(root, modulePath)
    if moduleAbs.len == 0 or not fileExists(moduleAbs):
      return claimV2RelationalStepsFailure("subject-unavailable",
        "relational module not found: " & modulePath)
    var source = ""
    try:
      source = readFile(moduleAbs)
    except CatchableError:
      return claimV2RelationalStepsFailure("subject-unavailable",
        "relational module unreadable: " & modulePath)
    var sourceBound = false
    var differentialBlocked = false
    var carrier = ExtractionCarrierOutcome()
    let prefix = "replay.extraction." & $i
    let lines = claimV2ExtractionEvidence(modulePath, symbol, source,
      subjectRepository, subjectCommit, claimSpecDigest, sourceBound, carrier,
      prefix, addr(differentialBlocked))
    result.extractionLines.add(lines)
    if differentialBlocked or not sourceBound or not carrier.hasFuncDef:
      return claimV2RelationalStepsFailure("unsupported-type",
        "relational source extraction is not replayable: " & step.target &
        " (evidence: " & lines.join("; ") & ")")
    let function = carrier.funcDef
    if not function.translationLossFree or function.name != symbol or
        function.params.len != step.paramNames.len:
      return claimV2RelationalStepsFailure("unsupported-call-shape",
        "relational source signature does not match the replay plan: " &
        step.target)
    let returnSort = claimV2SortFromIrType(function.retType)
    if returnSort.isNone:
      return claimV2RelationalStepsFailure("unsupported-type",
        "relational source return type is outside BV64/BOOL: " & step.target &
        " (actual=" & serializeIRType(function.retType) & ")")
    var argValues: seq[string] = @[]
    var sourceParamSorts: seq[ClaimV2Sort] = @[]
    for j, arg in step.argValues:
      var argSort = none(ClaimV2Sort)
      if isWitnessLiteral(arg):
        let concrete = parseConcreteLiteral(arg)
        if concrete.isNone:
          return claimV2RelationalStepsFailure("unsupported-type",
            "relational argument literal is not scalar: " & arg)
        argSort = some(if concrete.get().kind == ckBool: csBool
                       else: csBitVec64)
        if concrete.get().kind == ckBool:
          argValues.add(arg)
        else:
          # Use the exact int64 bit pattern in the generated Nim harness;
          # positive uint64 spellings above int64.high are not Nim literals.
          argValues.add($concrete.get().i)
      else:
        var prior = false
        for k in 0 ..< i:
          if binding.steps[k].resultVar == arg:
            argSort = some(result.sorts[k])
            argValues.add(arg)
            prior = true
            break
        if not prior:
          var variable = none(ClaimV2Var)
          for candidate in draft.freeVars:
            if candidate.name == arg:
              variable = some(candidate)
              break
          if variable.isNone:
            return claimV2RelationalStepsFailure("unsupported-call-shape",
              "relational argument is not a literal, prior result, or model variable: " &
              arg)
          let modelBinding = claimV2ModelBinding(model, arg)
          if modelBinding.isNone:
            return claimV2RelationalStepsFailure("unsupported-call-shape",
              "solver model does not bind relational argument: " & arg)
          argSort = some(variable.get().sort)
          let literal = claimV2BindingNimLiteral(modelBinding.get(),
            variable.get().sort)
          if literal.len == 0:
            return claimV2RelationalStepsFailure("unsupported-type",
              "relational argument cannot be rendered as a scalar literal")
          argValues.add(literal)
      let parameterSort = claimV2SortFromIrType(function.params[j].ty)
      if parameterSort.isNone or argSort.isNone or
          parameterSort.get() != argSort.get():
        return claimV2RelationalStepsFailure("unsupported-type",
          "relational argument type does not match source parameter: " &
          step.target)
      if function.params[j].name != step.paramNames[j]:
        return claimV2RelationalStepsFailure("unsupported-call-shape",
          "relational parameter order does not match source signature: " &
          step.target)
      sourceParamSorts.add(parameterSort.get())
    result.steps.add(CallSequenceStep(resultVar: step.resultVar,
      symbol: symbol, paramNames: step.paramNames, argValues: argValues,
      modulePath: modulePath))
    result.sorts.add(returnSort.get())
    result.paramSorts.add(sourceParamSorts)
  return result

proc claimV2RelationalReplay(projectRoot: string;
    binding: ClaimV2ReplayBinding; draft: ClaimV2Draft;
    model: seq[ModelBinding]; subjectRepository, subjectCommit,
    claimSpecDigest: string): tuple[attempt: ClaimV2ReplayAttempt;
    diagnostics: string] {.raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## General closed relational replay plan. Every source step is extracted and
  ## type-checked, every claim call is bound to an observed step or an explicit
  ## formal law, and the exact solver model instantiates all free variables.
  if binding.kind != "relational":
    return claimV2ReplayRefusal("unsupported-call-shape",
      "relational replay kind is missing")
  if projectRoot.strip().len == 0:
    return claimV2ReplayRefusal("fixture-missing",
      "subject project root not supplied (--project absent)")
  let root = projectRoot.strip()
  for step in binding.steps:
    var modulePath, symbol: string
    if not claimV2ReplayTargetParts(step.target, modulePath, symbol) or
        step.target notin draft.targets:
      return claimV2ReplayRefusal("unsupported-call-shape",
        "relational step target is not a declared claim target")
  let commitProblem = claimV2ProjectCommitProblem(root, subjectCommit, binding)
  if commitProblem.len > 0:
    return claimV2ReplayRefusal(commitProblem,
      "checkout HEAD does not equal claim subjectCommit")
  let sourceSteps = claimV2RelationalSourceSteps(root, binding, draft, model,
    subjectRepository, subjectCommit, claimSpecDigest)
  if sourceSteps.refusal.isSome:
    return (sourceSteps.refusal.get, sourceSteps.diagnostics)
  let replaySteps = sourceSteps.steps
  let stepSorts = sourceSteps.sorts
  let stepParamSorts = sourceSteps.paramSorts
  let extractionLines = sourceSteps.extractionLines
  for functionBinding in binding.functionBindings:
    let functionIndex = claimV2FindFunction(draft.functions,
      functionBinding.functionName)
    if functionIndex < 0:
      return claimV2ReplayRefusal("unsupported-call-shape",
        "replay binding names an unknown claim function")
    let function = draft.functions[functionIndex]
    var count = 0
    for expr in draft.pre:
      count += claimV2CallCount(expr, functionBinding.functionName)
    for expr in draft.post:
      count += claimV2CallCount(expr, functionBinding.functionName)
    for candidate in draft.functions:
      count += claimV2CallCount(candidate.body, functionBinding.functionName)
    if count != 1:
      return claimV2ReplayRefusal("unsupported-call-shape",
        "each bound claim function must have exactly one replay call site")
    if functionBinding.stepResult.len > 0:
      var found = false
      for i, step in binding.steps:
        if step.resultVar == functionBinding.stepResult:
          found = true
          if stepSorts[i] != function.retSort:
            return claimV2ReplayRefusal("unsupported-type",
              "source step return type does not match claim function")
          if function.params.len != step.paramNames.len or
              function.params.len != stepParamSorts[i].len:
            return claimV2ReplayRefusal("unsupported-call-shape",
              "source step arity does not match claim function")
          for j in 0 ..< function.params.len:
            if function.params[j].sort != stepParamSorts[i][j]:
              return claimV2ReplayRefusal("unsupported-type",
                "source step parameter type does not match claim function")
      if not found:
        return claimV2ReplayRefusal("unsupported-call-shape",
          "source binding does not name a replay step")
  let relation = claimV2RelationalRelation(draft, model, binding)
  if relation.isNone:
    return claimV2ReplayRefusal("unsupported-type",
      "relational claim is outside the concrete replay subset")
  let relationValue = relation.get()
  let propertySmt = irExprToSmt(relationValue.property)
  let replay = replayConfirmedRelationalCallSequence(root, replaySteps,
    @[relationValue.replayPost], propertySmt)
  if not replay.agreed:
    return claimV2ReplayRefusal("subject-unavailable", replay.diagnostics)
  var bindingLines: seq[string] = @[
    "replay.relationalKind=call-sequence",
    # The evaluated replayPost is the negation of the exact SAT violation.
    # Record that violation separately so pre/fixture/post are all digest-bound
    # even though propertyViolated retains the postcondition vocabulary.
    "replay.relationViolation=" & irExprToSmt(irNot(relationValue.replayPost))
  ]
  for i, functionBinding in binding.functionBindings:
    if functionBinding.law:
      bindingLines.add("replay.lawFunction." & $i & "=" &
        functionBinding.functionName)
    else:
      var target = ""
      for step in binding.steps:
        if step.resultVar == functionBinding.stepResult:
          target = step.target
          break
      bindingLines.add("replay.sourceBinding." & $i & "=" &
        functionBinding.functionName & "@" & target)
  var attempt = ClaimV2ReplayAttempt()
  attempt.agreed = true
  attempt.witnessPayload = replay.payload & extractionLines & bindingLines
  let payloadProblem = propositionDisprovedPayloadProblem(attempt.witnessPayload)
  if payloadProblem.len > 0:
    return claimV2ReplayRefusal("unsupported-call-shape",
      "relational witness payload invalid: " & payloadProblem, attempt)
  attempt.unsupportedReason = ""
  attempt.witnessDigest = "sha256:" & sha256Hex(attempt.witnessPayload.join("\n"))
  (attempt, "")

proc claimV2GroundedReplay(projectRoot: string;
    binding: ClaimV2ReplayBinding; subjectRepository, subjectCommit,
    claimSpecDigest: string): tuple[attempt: ClaimV2ReplayAttempt;
    diagnostics: string] {.raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## Source-grounded general replay adapter for a claim-v2 `replay` binding
  ## (issue #1783): derive the width-law obligation from the pinned subject
  ## source AST, classify the grounding provenance, replay the generated
  ## witness against that source, and bind the shared
  ## axiom.proposition-disproved.v1 payload only when the replay agreed and
  ## the grounding derived gvDisproved. The payload also carries the
  ## extracted-IR evidence of the replay-bound function's body (criterion 2):
  ## the materializer extraction record and the Nim/Lean reference-extractor
  ## differential, each recorded as measured payload lines. Every other path is
  ## fail-closed with a closed replay-unsupported token (no per-defect lane, no
  ## constructed model, no fabricated observation).
  if projectRoot.strip().len == 0:
    return claimV2ReplayRefusal("fixture-missing",
      "subject project root not supplied (--project absent)")
  let root = projectRoot.strip()
  let commitProblem = claimV2ProjectCommitProblem(root, subjectCommit, binding)
  if commitProblem.len > 0:
    return claimV2ReplayRefusal(commitProblem,
      "checkout HEAD does not equal claim subjectCommit")
  let modulePath = ceReplayModulePath(root, binding.file)
  if modulePath.len == 0 or not fileExists(modulePath):
    return claimV2ReplayRefusal("subject-unavailable",
      "subject module not found: " & binding.file)
  var source = ""
  try:
    source = readFile(modulePath)
  except CatchableError:
    return claimV2ReplayRefusal("subject-unavailable",
      "subject module unreadable: " & binding.file)
  let analysis = analyzeSourceWidthLaw(source, binding.functionName,
    binding.field)
  if not analysis.ok:
    return claimV2ReplayRefusal(claimV2AnalysisUnsupportedToken(analysis.err),
      analysis.err)
  let groundingRes = classifySpecGrounding(SpecGroundingInput(
    normativeClause: binding.grounding.normativeClause,
    normativeRequiresPreservation: binding.grounding.normativeRequiresPreservation,
    normativeWireWidthBits: binding.grounding.normativeWireWidthBits,
    normativeProvenance: binding.grounding.normativeProvenance,
    adoptedOverlayPresent: binding.grounding.adoptedOverlayPresent,
    adoptedOverlayProvenance: binding.grounding.adoptedOverlayProvenance))
  if not groundingRes.ok:
    return claimV2ReplayRefusal("unsupported-type", groundingRes.err)
  let sensitivity = runGroundedWidthLawAutoSensitivity(root, binding.file,
    source, analysis.value, groundingRes.value)
  var attempt = ClaimV2ReplayAttempt(
    sensitivityChecked: true,
    sensitivitySensitive: sensitivity.sensitive,
    sensitivityPinned: $sensitivity.pinned.record.verdict,
    sensitivityFixed: $sensitivity.fixed.record.verdict,
    sensitivityMutated: $sensitivity.mutated.record.verdict)
  if not sensitivity.completed:
    return claimV2ReplayRefusal("unsupported-type",
      "sensitivity controls unavailable: " & sensitivity.detail, attempt)
  if not sensitivity.sensitive:
    if sensitivity.pinned.record.verdict != rvAgree:
      return claimV2ReplayRefusal("subject-unavailable",
        "pinned sensitivity replay did not agree: " & sensitivity.detail,
        attempt)
    if sensitivity.fixed.record.verdict != rvDisagree or
        sensitivity.fixed.report.verdict == gvDisproved:
      return claimV2ReplayRefusal("unsupported-type",
        "fixed control still agrees: witness is not source-sensitive", attempt)
    if sensitivity.mutated.record.verdict != rvAgree:
      return claimV2ReplayRefusal("subject-unavailable",
        "mutated control replay did not agree: " & sensitivity.detail, attempt)
    return claimV2ReplayRefusal("unsupported-type",
      "sensitivity check failed: " & sensitivity.detail, attempt)
  if sensitivity.pinned.record.verdict != rvAgree or
      sensitivity.pinned.report.verdict != gvDisproved:
    return claimV2ReplayRefusal("unsupported-type",
      "grounding did not assert the law", attempt)
  let replay = sensitivity.pinned
  let harnessFixture = if replay.record.harnessSource.len > 0:
      "sha256:" & sha256Hex(replay.record.harnessSource) else: "none"
  var extractionBound = false
  var extractionCarrier = ExtractionCarrierOutcome()
  let extractionLines = claimV2ExtractionEvidence(binding.file,
    binding.functionName, source, subjectRepository, subjectCommit,
    claimSpecDigest, extractionBound, extractionCarrier)
  let payload = witnessEnvelopePayload(WitnessAdapterNim, root, binding.file,
    analysis.value.subjectFunction, @[], @[], harnessFixture) &
    @["propertyViolated=" & irExprToSmt(groundedWidthPostcondition(analysis.value))] &
    replayRecordPayload(replay.record) & extractionLines
  let payloadProblem = propositionDisprovedPayloadProblem(payload)
  if payloadProblem.len > 0:
    return claimV2ReplayRefusal("unsupported-call-shape",
      "replay witness payload invalid: " & payloadProblem, attempt)
  attempt.agreed = true
  attempt.unsupportedReason = ""
  attempt.witnessDigest = "sha256:" & sha256Hex(payload.join("\n"))
  attempt.witnessPayload = payload
  (attempt, "")

func claimV2ReplayWitness(claim: VerifiedClaim;
    spec: SpecificationArtifact; doc: PropositionsDocument;
    model: JsonNode; modelComplete: bool; solverStatus: string;
    replayBound: bool; attempt: ClaimV2ReplayAttempt): JsonNode {.
    raises: [].} =
  ## Explicit claim-path witness record bound to the claim identity
  ## (observation envelope contract section 7.3). A replay-bound clDisproved
  ## claim whose source-grounded replay agreed records observed=true,
  ## replayResult="agreed", the shared axiom.proposition-disproved.v1 payload
  ## and witnessDigest = "sha256:" + sha256Hex(payload.join("\n")). A
  ## replay-bound claim whose replay disagreed, was unavailable, or whose
  ## obligation analysis failed stays replay-unsupported with the closed
  ## reason (never the solver-only `no-adapter` token, so the disproof
  ## predicate fails closed). A claim with no replay binding records the
  ## solver-only replay-unsupported shape: `model-incomplete` when the
  ## model is incomplete, otherwise `no-adapter`. No adapter observation is
  ## fabricated and no missing replay is silent. Deterministic: no timing or
  ## path fields.
  var observed = false
  var replayResult = "unavailable"
  var unsupportedReason = ""
  var witnessDigest = ""
  var payloadJson = newJArray()
  if replayBound and modelComplete and attempt.agreed:
    observed = true
    replayResult = "agreed"
    unsupportedReason = ""
    witnessDigest = attempt.witnessDigest
    for line in attempt.witnessPayload:
      payloadJson.add(%line)
  elif replayBound and modelComplete:
    unsupportedReason = if attempt.unsupportedReason.len > 0:
        attempt.unsupportedReason else: "unsupported-call-shape"
  else:
    unsupportedReason = if modelComplete: "no-adapter"
      else: "model-incomplete"
  result = %*{
    "schemaVersion": "axiom.claim-replay-witness.v1",
    "claimId": claim.claimId,
    "specDigest": spec.specIdentity,
    "subjectRepository": doc.subjectRepository,
    "subjectCommit": doc.subjectCommit,
    "claimOutcome": $claim.outcome,
    "solverStatus": solverStatus,
    "modelComplete": modelComplete,
    "modelDigest": claimV2ModelDigest(model),
    "observed": observed,
    "replayResult": replayResult,
    "unsupportedReason": unsupportedReason,
    "witnessDigest": witnessDigest,
    "witnessPayload": payloadJson
  }
  if attempt.sensitivityChecked:
    result["sensitivity"] = %*{
      "checked": true,
      "sensitive": attempt.sensitivitySensitive,
      "pinned": attempt.sensitivityPinned,
      "fixed": attempt.sensitivityFixed,
      "mutated": attempt.sensitivityMutated
    }

proc evaluateClaimV2(p: PropositionInput; draft: ClaimV2Draft;
    doc: PropositionsDocument; projectRoot: string): JsonNode {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## Evaluate one admitted claim v2 through the single solver adapter and the
  ## single claim authority. SAT (a model of pre /\ not post) derives the
  ## clDisproved claim; UNSAT derives the solver-proved claim (the preconditions
  ## rule the violation out); every other solver state derives clUnknown and
  ## carries a specific machine-readable reason. When the claim carries an
  ## optional `replay` binding and derives clDisproved with a complete model,
  ## the source-grounded replay adapter runs against the --project checkout
  ## and binds an observed replay-agreed witness on agreement. The claim
  ## output is deterministic (no timings, no paths) and retains claim id, spec
  ## digest, subject commit and explicit adoption provenance.
  let spec = claimV2Specification(draft)
  let adapter = newSolverAdapter()
  let outcome = adapter.solve(draft.script)
  let status = outcome.status
  let bundle = claimV2EvidenceBundle(spec, draft, status)
  let ctx = ClaimContext(
    subjectId: doc.subjectRepository & "@" & doc.subjectCommit & "#" & p.id,
    sourceIdentity: "",
    specification: spec,
    semanticProfileId: claimV2SemanticProfileId,
    obligationGenerated: true,
    supported: true,
    dependenciesSatisfied: true,
    proofSignal: claimV2Signal(status),
    evidenceBundle: bundle,
    policyId: claimV2PolicyId)
  let claim = deriveClaim(ctx, apV1)
  let bindings = claimV2ModelBindings(draft, outcome.modelBindings)
  let modelComplete = claimV2ModelComplete(draft, outcome.modelBindings, status)
  let modelNode = claimV2ModelJson(bindings)
  let solverStatusName = claimV2SolverStatusName(status)
  var certNode = v2Projection(claim, claimV2SemanticProfileId)
  certNode["claimId"] = %claim.claimId
  certNode["legacyStatus"] = legacyProjection(claim).getOrDefault("status")
  result = %*{
    "schemaVersion": claimOutputSchemaVersion,
    "id": p.id,
    "logic": p.logic,
    "targets": draft.targets,
    "freeVariables": claimV2FreeVarsJson(draft),
    "claimId": claim.claimId,
    "specDigest": spec.specIdentity,
    "specificationId": claim.specificationId,
    "semanticProfileId": claimV2SemanticProfileId,
    "policyId": claim.policyId,
    "obligationId": claim.obligationId,
    "evidenceId": claim.evidenceId,
    "dependencySnapshotId": claim.dependencySnapshotId,
    "subjectRepository": doc.subjectRepository,
    "subjectCommit": doc.subjectCommit,
    "adoptionProvenance": {
      "kind": "claim-form-agent-proposition",
      "adopted": false,
      "agentId": doc.agentId,
      "agentVersion": doc.agentVersion,
      "propositionId": p.id,
      "sourceFile": p.sourceFile,
      "sourceLine": p.sourceLine},
    "claimOutcome": $claim.outcome,
    "solverStatus": solverStatusName,
    "claimReason": claimV2UnknownReason(status),
    "modelComplete": modelComplete,
    "model": modelNode,
    "smtScript": draft.script,
    "smtScriptDigest": sha256Hex(draft.script),
    "claimCertificate": certNode}
  if claim.outcome == clDisproved:
    var attempt = ClaimV2ReplayAttempt()
    let replayBound = draft.replay.isSome
    if replayBound and modelComplete:
      let replayBinding = draft.replay.get
      if replayBinding.kind == "relational":
        attempt = claimV2RelationalReplay(projectRoot, replayBinding, draft,
          bindings, doc.subjectRepository, doc.subjectCommit,
          spec.specIdentity).attempt
      else:
        attempt = claimV2GroundedReplay(projectRoot, replayBinding,
          doc.subjectRepository, doc.subjectCommit, spec.specIdentity).attempt
    result["replayWitness"] = claimV2ReplayWitness(claim, spec, doc,
      modelNode, modelComplete, solverStatusName, replayBound, attempt)

func claimRollupVerdictOf*(co: JsonNode): string {.raises: [].} =
  ## Claim-form rollup verdict spelling for one persisted claim output: the
  ## claim-lane display projection fails closed UNKNOWN when a replay-bound
  ## clDisproved claim's witness record is not an observed replay-agreed
  ## record (replay disagreed / unavailable / analysis failed -> the record
  ## carries a closed non-`no-adapter` replay-unsupported token). A solver-only
  ## record (no replay binding: unsupportedReason `no-adapter`) keeps the
  ## existing claim-lane spelling.
  let outcome = co.getOrDefault("claimOutcome").getStr("")
  let modelComplete = co.getOrDefault("modelComplete").getBool(false)
  if outcome == "clDisproved" and modelComplete:
    let rw = co{"replayWitness"}
    var replayOk = false
    if not rw.isNil and rw.kind == JObject:
      if rw{"observed"}.getBool(false):
        replayOk = rw{"replayResult"}.getStr("") == "agreed"
      else:
        replayOk = rw{"unsupportedReason"}.getStr("") == "no-adapter"
    if not replayOk:
      return propositionUnknownSpelling
  claimPropositionVerdictOf(outcome, modelComplete)

proc claimFormCapabilityReason(p: PropositionInput): PropositionCapabilityReason {.raises: [].} =
  ## Claim-form intake remains INCAPABLE (never an adopted specification).
  ## Recognized logic names classify the exact unsupported boundary instead of
  ## returning the generic UNSUPPORTED_LOGIC.
  if p.logic == typedClaimLogic:
    return classifyTypedIrExpr(p.expression)
  if p.logic == structuredClaimLogic:
    return structuredClaimIrReason(p)
  if p.logic == structuredClaimLogicV2:
    let draftRes = classifyStructuredClaimV2(p)
    if draftRes.isErr():
      return draftRes.error
    return pcrClaimLaneNotEquipped
  pcrUnsupportedLogic

func subjectBindingJson*(mode: SubjectBindingMode; declaredRepository,
    declaredCommit: string; measuredRepository, measuredCommit,
    measuredTree: string; claimRelation: string;
    enforcement: bool): JsonNode {.raises: [].} =
  ## Deterministic state-root provenance record for the subject binding
  ## (docs/spec/ci_result_contract.md section 2). The declared claim is
  ## preserved verbatim beside the measured identity; an unmeasured component
  ## is JSON null (absence, never fabricated).
  proc nullable(value: string): JsonNode {.raises: [].} =
    if value.len > 0: %value else: newJNull()
  %*{
    "schemaVersion": ciSubjectBindingSchemaVersion,
    "mode": $mode,
    "enforcement": (if enforcement: "execution-bound" else: "declared-claim"),
    "claimsBoundToMeasurement": enforcement,
    "claimRelation": claimRelation,
    "declared": {
      "repository": declaredRepository,
      "commit": declaredCommit
    },
    "measured": {
      "repository": nullable(measuredRepository),
      "commit": nullable(measuredCommit),
      "tree": nullable(measuredTree)
    }
  }

func proposalsMetaJson*(documentSha256, agentId, agentVersion,
    subjectRepository, subjectCommit, target: string;
    propositions: seq[PropositionInput]; overlaySpecRelPaths: seq[string];
    overlaySpecSelections: seq[OverlaySpecSelection] = @[];
    specSelections: seq[SelectedSpec] = @[]): JsonNode {.raises: [].} =
  ## Deterministic state-root metadata for the accepted propositions document
  ## (CI result proposals digest + declared claim). No paths or timestamps.
  var propsJson = newJArray()
  for p in propositions:
    var entry = %*{
      "id": p.id,
      "form": (if p.form == pfClaim: "claim" else: "lane"),
      "target": p.target
    }
    if p.form == pfClaim:
      entry["logic"] = %p.logic
    else:
      entry["specId"] = %p.specId
    propsJson.add(entry)
  var overlaysJson = newJArray()
  for o in overlaySpecSelections:
    overlaysJson.add(%*{
      "specRelPath": o.specRelPath,
      "specId": o.specId,
      "specDigest": o.specDigest})
  var selectionsJson = newJArray()
  for s in specSelections:
    selectionsJson.add(%*{
      "unitKey": s.unitKey,
      "submittedSpecId": s.submittedSpecId,
      "submittedSpecDigest": s.submittedSpecDigest,
      "adoptedSpecRef": {
        "specId": s.adoptedSpecId,
        "specRelPath": s.adoptedSpecRelPath,
        "specDigest": s.adoptedSpecDigest}})
  %*{
    "schemaVersion": ciProposalsMetaSchemaVersion,
    "documentSha256": documentSha256,
    "agent": {"id": agentId, "version": agentVersion},
    "declaredSubject": {
      "repository": subjectRepository,
      "commit": subjectCommit
    },
    "target": target,
    "propositionCount": propositions.len,
    "propositions": propsJson,
    "overlaySpecRelPaths": overlaySpecRelPaths,
    "overlaySpecSelections": overlaysJson,
    "specSelections": selectionsJson
  }

proc resolvePropositionOverlays(doc: PropositionsDocument;
    catalog: ExternalSubjectRegistry; authoritativeSlug: string;
    rebindCommit: string = ""):
    tuple[overlays: seq[tuple[specRelPath: string, specId: string,
                              specDigest: string, doc: JsonNode]],
          incapableSeeds: seq[tuple[id: string; reason: PropositionCapabilityReason]],
          claimDrafts: seq[tuple[id: string; draft: ClaimV2Draft]]] {.
    raises: [].} =
  ## Per-proposition resolution against the committed catalog: claim-form
  ## seeds a specific incapable reason (no claim-form verification lane), an
  ## unresolvable specId seeds UNKNOWN_SPEC (no overlay install), resolvable
  ## lane specs install the
  ## catalog document as a runtime overlay with subject.repository re-bound
  ## to the authoritative slug (subject.commit / blobSha256 pins copied
  ## byte-identical — the engine's pin verification owns the actual-checkout
  ## comparison; intake never rewrites a pin). Execution-bound opt-in
  ## (`rebindCommit` non-empty) additionally re-binds an EXISTING commit pin
  ## (`subject.commit` / `adoption.subject.commit`) to the measured checkout
  ## commit the caller already proved related to the declared claim; blob pins
  ## stay byte-identical and are verified against the measured worktree.
  var overlays: seq[tuple[specRelPath: string, specId: string,
                          specDigest: string, doc: JsonNode]] = @[]
  var incapableSeeds: seq[tuple[id: string; reason: PropositionCapabilityReason]] = @[]
  var claimDrafts: seq[tuple[id: string, draft: ClaimV2Draft]] = @[]
  var seenRelPaths: seq[string] = @[]
  for p in doc.propositions:
    case p.form
    of pfClaim:
      # Claim-form is never a document rejection or an implicit soExplicit
      # adoption. v1 logics stay intake-decided INCAPABLE facts; a schema-valid
      # v2 claim is a capable claim-lane draft evaluated by the I/O intake.
      if p.logic == structuredClaimLogicV2:
        let draftRes = classifyStructuredClaimV2(p)
        if draftRes.isErr():
          incapableSeeds.add((p.id, draftRes.error))
        else:
          claimDrafts.add((p.id, draftRes.get()))
      else:
        incapableSeeds.add((p.id, claimFormCapabilityReason(p)))
    of pfLane:
      var entryOpt = none(RegistryEntry)
      for entry in catalog.entries:
        if entry.specId == p.specId:
          entryOpt = some(entry)
          break
      if entryOpt.isNone:
        # Unresolvable specIds are decided HERE, while the catalog is in
        # hand — an INCAPABLE{UNKNOWN_SPEC} seed for this proposition only;
        # no overlay install, the other propositions proceed unchanged.
        incapableSeeds.add((p.id, pcrUnknownSpec))
        continue
      let entry = entryOpt.get
      if entry.specRelPath in seenRelPaths:
        continue
      seenRelPaths.add(entry.specRelPath)
      var overlayDoc = entry.raw.copy()
      let subjectNode = overlayDoc{"subject"}
      if not subjectNode.isNil and subjectNode.kind == JObject:
        subjectNode["repository"] = %authoritativeSlug
      if rebindCommit.len > 0:
        # Execution-bound opt-in: pin re-binding for the measured commit.
        # Blob pins stay byte-identical; the engine verifies module bytes.
        let rebindNode = displaySubjectNode(overlayDoc)
        if not rebindNode.isNil:
          let commitNode = rebindNode{"commit"}
          if not commitNode.isNil and commitNode.kind == JString and
              commitNode.getStr("").len > 0:
            rebindNode["commit"] = %rebindCommit
      overlays.add((entry.specRelPath, entry.specId, entry.specDigest, overlayDoc))
  (overlays: overlays, incapableSeeds: incapableSeeds,
    claimDrafts: claimDrafts)

proc installRuntimeOverlays(
    overlays: seq[tuple[specRelPath: string, specId: string,
                        specDigest: string, doc: JsonNode]];
    stateRoot: string): Result[seq[tuple[specRelPath: string, specId: string,
                                         specDigest: string]], string] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Writes the runtime overlay documents under <stateRoot>/specs/ (fail-closed
  ## on any write failure); returns the installed selection identities in
  ## input order.
  var installed: seq[tuple[specRelPath: string, specId: string,
                           specDigest: string]] = @[]
  for (relPath, specId, specDigest, overlayDoc) in overlays:
    let outPath = stateRoot / "specs" / relPath
    try:
      createDir(outPath.parentDir)
      writeFile(outPath, pretty(overlayDoc) & "\n")
    except CatchableError as e:
      return err("cannot write runtime overlay spec (fail-closed): " & outPath &
        ": " & e.msg)
    # Submission-authority digest: recompute the canonical spec identity from
    # the overlay bytes actually installed under the state root (never trust
    # the pre-install projection blindly). Fail closed if the installed
    # document does not yield a specification artifact.
    var installedDigest = ""
    try:
      let installedNode = parseJson(readFile(outPath))
      let specRes = explicitSpecFromOverlay(installedNode)
      if specRes.isErr():
        return err("installed runtime overlay spec is invalid (fail-closed): " &
          outPath & ": " & specRes.error)
      installedDigest = specRes.value.specIdentity
    except CatchableError as e:
      return err("installed runtime overlay spec unreadable (fail-closed): " &
        outPath & ": " & e.msg)
    if installedDigest.len == 0 or installedDigest != specDigest:
      return err("installed runtime overlay digest mismatch (fail-closed): " &
        outPath & " catalog=" & specDigest & " installed=" & installedDigest)
    installed.add((relPath, specId, installedDigest))
  ok(installed)

func submittedLaneSpecIds*(intake: PropositionIntake): seq[string] {.raises: [].} =
  ## The submitted lane-form catalog specIds that are eligible for adoption
  ## (every lane-form proposition whose specId resolved to a catalog entry;
  ## UNKNOWN_SPEC seeds are excluded, duplicate ids collapse). Deterministic
  ## input order. This is the submission authority set: when a propositions
  ## document is present, every dispatch adoption must have a specId member
  ## here and a content digest bound to the intake-frozen overlay record.
  result = @[]
  for p in intake.propositions:
    if p.form != pfLane or p.specId.len == 0:
      continue
    var seeded = false
    for seed in intake.incapableSeeds:
      if seed.id == p.id:
        seeded = true
        break
    if seeded:
      continue
    if p.specId notin result:
      result.add(p.specId)

func submissionSelectionProblem*(intake: PropositionIntake;
    adopted: seq[AdoptedSpecChoice];
    entries: seq[RegistryEntry]): string {.raises: [].} =
  ## The submission-authority check (fail-closed). Returns "" when every
  ## dispatch-adopted overlay is the submitted spec (specId exact match AND
  ## canonical content digest bound); otherwise returns the named reason:
  ##   SUBMITTED_SPEC_NOT_ADOPTED   ??an adopted winner's specId is not among
  ##                                   the submitted lane-form specIds, or the
  ##                                   loaded entry digest differs from the
  ##                                   digest frozen at intake
  ##                                   (SUBMITTED_SPEC_DIGEST_MISMATCH detail).
  ## A non-proposals run has no submission authority to check ("").
  if intake.propositions.len == 0:
    return ""
  let allowed = submittedLaneSpecIds(intake)
  var frozen: seq[tuple[specRelPath, specId, specDigest: string]] = @[]
  for o in intake.overlaySpecSelections:
    frozen.add((o.specRelPath, o.specId, o.specDigest))
  for a in adopted:
    if a.specId.len == 0 or a.specId notin allowed:
      return "SUBMITTED_SPEC_NOT_ADOPTED: dispatch adopted specId \"" & a.specId &
        "\" (" & a.specRelPath & ") which the submitter did not name " &
        "(submitted lane specIds: [" & allowed.join(", ") &
        "]); refusing silent substitution (fail-closed)"
    # Bind the adopted entry's canonical content digest to the frozen intake
    # digest of that overlay path (and the submitted specId of the overlay).
    var entryDigest = a.specDigest
    var entrySpecId = a.specId
    for e in entries:
      if e.specRelPath == a.specRelPath:
        entryDigest = e.specDigest
        entrySpecId = e.specId
        break
    var frozenDigest = ""
    var frozenSpecId = ""
    for f in frozen:
      if f.specRelPath == a.specRelPath:
        frozenDigest = f.specDigest
        frozenSpecId = f.specId
        break
    if frozenDigest.len == 0:
      return "SUBMITTED_SPEC_NOT_ADOPTED: adopted overlay \"" & a.specRelPath &
        "\" (" & a.specId & ") was not installed by propositions intake; " &
        "refusing an overlay the submitter did not supply (fail-closed)"
    if entrySpecId != frozenSpecId:
      return "SUBMITTED_SPEC_NOT_ADOPTED: adopted overlay \"" & a.specRelPath &
        "\" specId \"" & entrySpecId & "\" != submitted overlay specId \"" &
        frozenSpecId & "\" (fail-closed)"
    if entryDigest.len == 0 or entryDigest != frozenDigest or
        a.specDigest != frozenDigest:
      return "SUBMITTED_SPEC_NOT_ADOPTED: SUBMITTED_SPEC_DIGEST_MISMATCH: " &
        "adopted overlay \"" & a.specRelPath & "\" content digest " &
        entryDigest & " != submitted digest " & frozenDigest &
        " (spec content is not bound; fail-closed)"
  ""

func frozenSpecSelections*(intake: PropositionIntake;
    adopted: seq[AdoptedSpecChoice]): seq[SelectedSpec] {.raises: [].} =
  ## The single frozen selection record: one entry per adopted overlay,
  ## binding submittedSpecId/submittedSpecDigest to adoptedSpecId/
  ## adoptedSpecRelPath/adoptedSpecDigest. Only authorized adoptions reach
  ## this point (submissionSelectionProblem must have returned ""), so the
  ## submitted and adopted specIds agree; the lookup is by overlay path.
  result = @[]
  for a in adopted:
    var submittedId = a.specId
    var submittedDigest = a.specDigest
    for o in intake.overlaySpecSelections:
      if o.specRelPath == a.specRelPath:
        submittedId = o.specId
        submittedDigest = o.specDigest
        break
    result.add(SelectedSpec(
      unitKey: a.unitKey,
      submittedSpecId: submittedId,
      submittedSpecDigest: submittedDigest,
      adoptedSpecId: a.specId,
      adoptedSpecRelPath: a.specRelPath,
      adoptedSpecDigest: a.specDigest))

func selectionForSubmittedSpec*(selections: seq[SelectedSpec];
    submittedSpecId: string): Option[SelectedSpec] {.raises: [].} =
  ## The proposition-rollup lookup: the frozen selection record whose
  ## submittedSpecId equals the proposition's declared specId. none = no
  ## dispatch adoption from a submitted spec (the caller reports
  ## INCAPABLE{LANE_NOT_EQUIPPED}).
  for s in selections:
    if s.submittedSpecId == submittedSpecId and s.adoptedSpecId == submittedSpecId:
      return some(s)
  none(SelectedSpec)

func distinctPropositionTargets(doc: PropositionsDocument): seq[string] {.
    raises: [].} =
  ## One target per run: the engine's --target filter is scalar, and the
  ## dispatch lanes route a single target. Multiple distinct proposition
  ## targets are the caller's separate prove runs, not a silent partial run.
  var distinctTargets: seq[string] = @[]
  for p in doc.propositions:
    if p.target notin distinctTargets:
      distinctTargets.add(p.target)
  distinctTargets

func multipleTargetsError(targets: seq[string]): string {.raises: [].} =
  "MULTIPLE_TARGETS: propositions name " & $targets.len &
    " distinct targets (\"" & targets.join("\", \"") &
    "\") — ax prove consumes one --target per run; run one " &
    "ax prove --proposals invocation per target"

func parseSubjectBindingMode*(value: string): Result[SubjectBindingMode, string] {.
    raises: [], axiomDecision.} =
  ## Closed selector vocabulary for --subject-binding / AXIOM_SUBJECT_BINDING.
  ## Empty is invalid here (callers treat absent as static).
  let v = value.strip()
  if v == "static":
    return ok(sbmStatic)
  if v == "execution-bound":
    return ok(sbmExecutionBound)
  err("--subject-binding must be one of: static, execution-bound (got \"" & value & "\")")

func resolveSubjectBindingMode*(flagValue: string): Result[SubjectBindingMode, string] {.
    raises: [], axiomDecision.} =
  ## Explicit opt-in selector: --subject-binding flag, or AXIOM_SUBJECT_BINDING
  ## when the flag is absent. Both set and unequal fails closed. Absent both
  ## keeps the existing static v2 declared-claim contract unchanged.
  ## Declared `func`: the compiler proves the selector has no side effects.
  let flagRaw = flagValue.strip()
  let envRaw = getEnv(executionBoundSubjectEnv, "").strip()
  if flagRaw.len > 0 and envRaw.len > 0 and flagRaw != envRaw:
    return err("SUBJECT_BINDING_CONFLICT: --subject-binding \"" & flagRaw &
      "\" != " & executionBoundSubjectEnv & "=\"" & envRaw & "\" (fail-closed)")
  let effective = if flagRaw.len > 0: flagRaw else: envRaw
  if effective.len == 0:
    return ok(sbmStatic)
  parseSubjectBindingMode(effective)

proc resolveExecutionBoundSubject(doc: PropositionsDocument; projectRoot: string):
    tuple[ok: bool, err: string, binding: JsonNode,
          effectiveRepository, effectiveCommit, claimRelation: string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## P1 fail-closed core measurement for the explicit execution-bound opt-in:
  ## Core measures the --project checkout (clean tracked worktree at the
  ## worktree top level, HEAD commit/tree, origin repository identity) and
  ## checks it against the propositions' declared claim. The declared claim is
  ## never overwritten; mismatch / unmeasurable checkout fails the run.
  if projectRoot.strip().len == 0:
    return (false, "SUBJECT_BINDING_UNAVAILABLE: --subject-binding execution-bound " &
      "requires --project <checkout> (fail-closed: Core must measure the subject " &
      "checkout identity; a declared claim is never promoted to a measurement)", nil, "", "", "")
  var measuredRes: Result[JsonNode, string]
  try:
    measuredRes = captureExecutionBoundSubjectIdentity(projectRoot)
  except Exception as e:
    measuredRes = Result[JsonNode, string](ok: false, err: "subject checkout measurement failed: " & e.msg)
  if measuredRes.isErr:
    return (false, "SUBJECT_BINDING_UNMEASURABLE: " & measuredRes.error, nil, "", "", "")
  let measured = measuredRes.get
  let measuredRepo = measured{"repository"}.getStr("")
  let measuredCommit = measured{"commit"}.getStr("")
  let measuredTree = measured{"tree"}.getStr("")
  if measuredRepo.toLowerAscii() != doc.subjectRepository.toLowerAscii():
    return (false, "SUBJECT_MISMATCH: measured checkout repository \"" & measuredRepo &
      "\" != propositions subject.repository=\"" & doc.subjectRepository &
      "\" (fail-closed: repository identity mismatch)", nil, "", "", "")
  var relationRes: Result[string, string]
  try:
    relationRes = executionBoundClaimRelation(projectRoot,
      doc.subjectCommit.toLowerAscii(), measuredCommit)
  except Exception as e:
    relationRes = Result[string, string](ok: false, err: "SUBJECT_MISMATCH: " & e.msg)
  if relationRes.isErr:
    return (false, relationRes.error, nil, "", "", "")
  let relation = relationRes.get
  let binding = subjectBindingJson(sbmExecutionBound, doc.subjectRepository,
    doc.subjectCommit, measuredRepo, measuredCommit, measuredTree, relation,
    enforcement = true)
  (true, "", binding, measuredRepo, measuredCommit, relation)

proc ingestPropositionsFile*(path: string;
    specDir: string = defaultExternalSubjectSpecDir;
    stateDirOverride: string = "";
    bindingMode: SubjectBindingMode = sbmStatic;
    projectRoot: string = ""): Result[PropositionIntake, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## One propositions file → validated claims + installed runtime overlay.
  ## Fail-closed at every step; the reason-code contract lives in the module
  ## doc. `specDir` / `stateDirOverride` are loader seams for tests (the
  ## engine passes defaults); `stateDirOverride` bypasses AXIOM_STATE_DIR.
  ## `bindingMode = sbmExecutionBound` is the explicit opt-in P1 path: the
  ## engine passes `projectRoot` (the --project checkout) to be measured by
  ## Core before any overlay is installed or any claim is evaluated.
  var rawText = ""
  try:
    rawText = readFile(path)
  except CatchableError as e:
    return err("BAD_SCHEMA: cannot read propositions file " & path & ": " & e.msg)
  if rawText.len > maxPropositionsDocumentBytes:
    return err("BAD_SCHEMA: propositions document exceeds " &
      $maxPropositionsDocumentBytes & " bytes, got " & $rawText.len)
  var raw: JsonNode
  try:
    raw = parseJson(rawText)
  except CatchableError as e:
    return err("BAD_SCHEMA: propositions file is not valid JSON: " & e.msg)
  let docRes = parsePropositionsSchema(raw)
  if docRes.isErr():
    return err(docRes.error)
  let doc = docRes.get
  let slugRes = crossCheckSubjectClaims(doc)
  if slugRes.isErr():
    return err(slugRes.error)
  # P1 explicit execution-bound opt-in: measure the checkout and cross-check
  # the declared claim BEFORE any overlay install / claim evaluation. The
  # static path below is byte-for-byte the existing v2 contract.
  var effectiveRepository = doc.subjectRepository
  var effectiveCommit = doc.subjectCommit
  var effectiveSlug = slugRes.get
  var bindingNode: JsonNode = nil
  var rebindCommit = ""
  if bindingMode == sbmExecutionBound:
    let bound = resolveExecutionBoundSubject(doc, projectRoot)
    if not bound.ok:
      return err(bound.err)
    bindingNode = bound.binding
    effectiveRepository = bound.effectiveRepository
    effectiveCommit = bound.effectiveCommit
    effectiveSlug = bound.effectiveRepository
    rebindCommit = bound.effectiveCommit
  # specId resolution — the committed catalog, through the one deterministic
  # loader (envelope-validated entries; any catalog rejection fails the run
  # exactly as the engine's own load would).
  let catalogRes = loadExternalSubjectRegistry(specDir)
  if catalogRes.isErr():
    return err("propositions intake cannot resolve specIds: committed catalog " &
      "unavailable (fail-closed): " & catalogRes.error)
  let resolution = resolvePropositionOverlays(doc, catalogRes.get, effectiveSlug,
    rebindCommit)
  let distinctTargets = distinctPropositionTargets(doc)
  if distinctTargets.len > 1:
    return err(multipleTargetsError(distinctTargets))
  let stateRoot = if stateDirOverride.len > 0: stateDirOverride.strip()
                  else: axiomStateDir()
  if stateRoot.len == 0:
    return err("[AXIOM] --proposals requires AXIOM_STATE_DIR (fail-closed): " &
      "no runtime overlay destination")
  let proposalPath = stateRoot / "proposals" / "document.json"
  try:
    createDir(proposalPath.parentDir)
    writeFile(proposalPath, rawText)
  except CatchableError as e:
    return err("cannot persist propositions document under the state root: " & e.msg)
  let installedRes = installRuntimeOverlays(resolution.overlays, stateRoot)
  if installedRes.isErr():
    return err(installedRes.error)
  let installedSpecs = installedRes.get
  # Claim-form evaluation identity: static mode keeps the declared claim
  # (existing behavior); execution-bound mode binds claim outputs and replay
  # witnesses to the Core-measured repository/commit.
  var evalDoc = doc
  if bindingMode == sbmExecutionBound:
    evalDoc.subjectRepository = effectiveRepository
    evalDoc.subjectCommit = effectiveCommit
  var claimOutputs: seq[JsonNode] = @[]
  for entry in resolution.claimDrafts:
    var matched = false
    var proposition = PropositionInput()
    for p in doc.propositions:
      if p.id == entry.id:
        proposition = p
        matched = true
        break
    if matched:
      claimOutputs.add(evaluateClaimV2(proposition, entry.draft, evalDoc,
        projectRoot))
  var incapableDetails: seq[tuple[id: string; detail: string]] = @[]
  for seed in resolution.incapableSeeds:
    if seed.reason == pcrMalformedClaimIr:
      for p in doc.propositions:
        if p.id == seed.id and p.form == pfClaim:
          let detail = malformedClaimIrDiagnostic(p)
          if detail.len > 0:
            incapableDetails.add((seed.id, detail))
          break
  var installedRelPaths: seq[string] = @[]
  var installedSelections: seq[OverlaySpecSelection] = @[]
  for spec in installedSpecs:
    installedRelPaths.add(spec.specRelPath)
    installedSelections.add(OverlaySpecSelection(
      specRelPath: spec.specRelPath, specId: spec.specId,
      specDigest: spec.specDigest))
  ok(PropositionIntake(
    subjectRepository: doc.subjectRepository, subjectCommit: doc.subjectCommit,
    agentId: doc.agentId, agentVersion: doc.agentVersion,
    target: distinctTargets[0],
    overlaySpecRelPaths: installedRelPaths,
    overlaySpecSelections: installedSelections,
    propositions: doc.propositions, incapableSeeds: resolution.incapableSeeds,
    incapableDetails: incapableDetails,
    claimOutputs: claimOutputs,
    documentSha256: sha256Hex(rawText),
    subjectBindingMode: bindingMode,
    effectiveSubjectRepository: effectiveRepository,
    effectiveSubjectCommit: effectiveCommit,
    subjectBinding: bindingNode))

# ---------------------------------------------------------------------------
# jrpc-errclass lane moved from axiom_engine (rotation batch24)
# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# jrpc-errclass governed claim (C = P1 and ... and P13) - declared before the wave
# pipeline: runBatchVerification threads the adoption and projects C onto the
# governed unit. The lane's synthesis/validation surface follows further down;
# this is the same domain value, not a second definition.
# ---------------------------------------------------------------------------

type
  JrpcErrclassRegionKind* = enum
    jrkSingleton = "singleton"
    jrkRange = "range"
    jrkRemainder = "remainder"

  JrpcErrclassRegion* = object
    ## One mapping region: the singleton `{code}`, the closed range
    ## `[low, high]`, or the remainder (the complement of the concrete
    ## regions - the source's final else, FREEZE section 5).
    case kind*: JrpcErrclassRegionKind
    of jrkSingleton:
      code*: int64
    of jrkRange:
      rangeLow*: int64
      rangeHigh*: int64
    of jrkRemainder:
      discard

  JrpcErrclassMappingEntry* = object
    ## One adopted classification row: (tag, concrete class, region).
    tag*: int
    className*: string
    region*: JrpcErrclassRegion

  JrpcErrclassInstance* = object
    ## One pinned boundary instance (FREEZE section 6): the code and the adopted
    ## expected class/tag; preText/postText are the DERIVED closed-grammar
    ## clause texts and pre/post their parsed IR.
    code*: int64
    expectedClass*: string
    expectedTag*: int
    preText*: string
    postText*: string
    pre*: IRExpr
    post*: IRExpr

  JrpcErrclassDomain* = object
    ## The synthesis-relevant projection of the overlay: the governed
    ## module+symbol key, the mapping table, the pinned instances, and the
    ## hash-bound adoption record (the sidecar's record type - the lane's
    ## own grammar version string is the only difference). Everything is
    ## parsed mechanically from the document - no subject names are
    ## hardcoded in the engine.
    modulePath*: string
    symbol*: string
    ruleId*: string
    importModule*: string
    mapping*: seq[JrpcErrclassMappingEntry]
    instances*: seq[JrpcErrclassInstance]
    adoption*: SidecarAdoptionRecord
    sourceDigest*: string
      ## sha256 of the exact adopted spec file bytes (section 2.1a-4). Filled by the
      ## loader - the pure validator never sees the bytes.
    generatorDigest*: string
      ## sha256 of the canonical generator record (ruleId + ruleVersion +
      ## closed grammar identity), computed by the pure validator.
    adoptionDigest*: string
      ## sha256 of the canonical adoption-record projection, computed by the
      ## pure validator.

func errclassCarrierName*(domain: JrpcErrclassDomain; index: int): string {.
    raises: [].} =
  ## The synthesized carrier's kernel name for one pinned instance - derived
  ## from the governed symbol; never a symbol the subject declares. Document
  ## instance 1 is the defect member (wave-facing); instances 2.. are
  ## controls under their own names, two-digit padded (census dedupe key
  ## stability up to 99 instances).
  if index == 0:
    domain.symbol & "_errclass_defect"
  else:
    domain.symbol & "_errclass_control_" & align($(index + 1), 2, '0')

type
  JrpcErrclassConjunction* = object
    ## C = P1 and ... and P13 (binding contract section 5.1). `outcome` is the contract's
    ## claim-level spelling - "clProved" (all 13), "clDisproved" (at least one
    ## replay-agreed witness), or "" for UNKNOWN (fail-closed). `claim` is the
    ## violated Pi's already-derived claim record; the quartet payload lines
    ## ride verbatim from the carrier that observed the disproof.
    outcome*: string
    boundCount*: int
    disproofOrdinal*: int
    disproofCarrier*: string
    quartet*: seq[string]
    claim*: Option[VerifiedClaim]

func errclassQuartetAgreed(lines: seq[string]): bool {.raises: [].} =
  ## The section 5.1 replay conjunct: only the exact rvAgree spelling completes a
  ## counterexample; every other verdict (rvDisagree/rvUnavailable) fails
  ## closed (single-signal promotion is forbidden - contract section 5.1).
  for line in lines:
    if line == "replay.verdict=rvAgree":
      return true
  false

func errclassQuartetBindsInstance(lines: seq[string];
    instance: JrpcErrclassInstance): bool {.raises: [].} =
  ## The section 5.1 quartet definition, checked against THIS instance: subject
  ## identity (commit + module sha256 + tree merkle, all three), the exact
  ## input `code == <c>`, the violated predicate carrying the instance's
  ## expected tag, and replay agreement. Any missing element makes the
  ## record an invalid witness - it cannot contribute to clDisproved.
  var subjectFields = 0
  var hasExactInput = false
  var hasViolation = false
  let tagLiteral = "#x" & toHex(instance.expectedTag, 16)
  for line in lines:
    if line.startsWith("replay.subjectGitRef=") or
        line.startsWith("replay.moduleSha256=") or
        line.startsWith("replay.treeMerkle="):
      inc subjectFields
    elif line.startsWith("input."):
      if line == "input.code=" & $instance.code:
        hasExactInput = true
    elif line.startsWith("propertyViolated="):
      if line.contains(tagLiteral):
        hasViolation = true
  subjectFields >= 3 and hasExactInput and hasViolation and
    errclassQuartetAgreed(lines)

func errclassObservationIndex(domain: JrpcErrclassDomain;
    results: seq[IrPipelineResult]): Option[Table[string, int]] {.raises: [].} =
  var byKey = initTable[string, int]()
  for i, r in results:
    if r.modulePath != domain.modulePath or r.funcName.len == 0:
      continue
    let key = r.modulePath & "::" & r.funcName
    if byKey.hasKey(key):
      return none(Table[string, int])
    byKey[key] = i
  some(byKey)

func errclassResultKey*(domain: JrpcErrclassDomain; i: int): string {.raises: [].} =
  result = domain.modulePath & "::"
  result.add(if i == 0: domain.symbol else: errclassCarrierName(domain, i))

func deriveJrpcErrclassConjunction*(domain: JrpcErrclassDomain;
    results: seq[IrPipelineResult]): JrpcErrclassConjunction {.raises: [].} =
  ## Claim-level outcome of C = P1 and ... and P13. Pi is read from the result's
  ## deriveClaim record and its pipeline verdict - never from a certificate
  ## label. The failure direction is UNKNOWN: a missing/duplicate observation,
  ## a clProved claim on a failed unit, or a partial quartet promotes nothing.
  ## Every fail-closed path returns a FRESH record (never a partially filled
  ## one): a witness seen before a later defect cannot survive as clDisproved.
  if domain.instances.len == 0 or results.len == 0:
    return
  let index = errclassObservationIndex(domain, results)
  if index.isNone:
    return  # duplicate observation - ambiguous, never promote
  let byKey = index.get()
  var proved, bound = 0
  var witnessOrdinal = 0
  var witnessCarrier = ""
  var witnessQuartet: seq[string] = @[]
  var witnessClaim: Option[VerifiedClaim] = none(VerifiedClaim)
  for i, inst in domain.instances:
    var key = errclassResultKey(domain, i)
    var idx = byKey.getOrDefault(key, -1)
    if idx < 0 and i == 0:
      key = errclassResultKey(domain, 0)
      idx = byKey.getOrDefault(key, -1)
    if idx < 0:
      return JrpcErrclassConjunction(outcome: "", boundCount: bound)
    inc bound
    let r = results[idx]
    if r.verifiedClaim.isNone:
      return JrpcErrclassConjunction(outcome: "", boundCount: bound)
    let claim = r.verifiedClaim.get()
    if claim.outcome == clProved:
      if not r.success:
        return JrpcErrclassConjunction(outcome: "", boundCount: bound)
      inc proved
    elif claim.outcome == clDisproved:
      if r.verification.status != vrt.vsDisproved or
          r.counterExample.len == 0 or
          not errclassQuartetBindsInstance(r.counterExample, inst):
        return JrpcErrclassConjunction(outcome: "", boundCount: bound)
      if witnessOrdinal == 0:
        witnessOrdinal = i + 1
        witnessCarrier = errclassCarrierName(domain, i)
        witnessQuartet = r.counterExample
        witnessClaim = r.verifiedClaim
    else:
      return JrpcErrclassConjunction(outcome: "", boundCount: bound)
      # clUnknown/clNoSpecification/... -> C is not decidable
  if witnessOrdinal > 0:
    return JrpcErrclassConjunction(outcome: "clDisproved", boundCount: bound,
      disproofOrdinal: witnessOrdinal, disproofCarrier: witnessCarrier,
      quartet: witnessQuartet, claim: witnessClaim)
  if proved == domain.instances.len:
    return JrpcErrclassConjunction(outcome: "clProved", boundCount: bound)

func promoteJrpcErrclassConjunction*(domain: JrpcErrclassDomain;
    results: seq[IrPipelineResult]):
    tuple[results: seq[IrPipelineResult];
          conjunction: JrpcErrclassConjunction] {.raises: [].} =
  ## Projects C onto the run's precomputed IR results. C = clDisproved => the
  ## governed unit's result BECOMES the refuted governed claim: the witness is
  ## the violated Pi's own replay-agreed quartet and already-derived claim,
  ## projected onto the governed symbol so the single accounting/VDA path
  ## decides vrFail (no second verdict producer is introduced). C = clProved
  ## and UNKNOWN leave every result byte-identical - a pass is never
  ## synthesized from the conjunction, and a non-witness never fails a unit.
  result.conjunction = deriveJrpcErrclassConjunction(domain, results)
  result.results = results
  if result.conjunction.outcome != "clDisproved":
    return
  let ordinal = result.conjunction.disproofOrdinal
  if ordinal < 1 or ordinal > domain.instances.len:
    return
  for i in 0 ..< result.results.len:
    if result.results[i].funcName != domain.symbol or
        result.results[i].modulePath != domain.modulePath:
      continue
    var r = result.results[i]
    r.success = false
    r.z3Sat = false
    r.evidence = none(CanonicalLeanEvidence)
    r.provenance = vpNone
    r.verification = vrt.deriveVerdict(vrt.vsDisproved,
      vrt.rkCandidateCounterexample, solverMethod = vrt.smBMC)
    r.counterExample = result.conjunction.quartet
    r.verifiedClaim = result.conjunction.claim
    result.results[i] = r
    return

# ---------------------------------------------------------------------------
# jrpc-errclass lane (experiments/jrpc-errcode-slice-e2e/FREEZE.md - the
# json_rpc/errors.nim error-code classification slice): a NEW capability lane
# in the capConstructedGate family. The subject body is NEVER materialized
# (template `err`, obj-constr, `move`, `in`-ranges are all outside the
# certified subset - FREEZE section 2, Axiom #118/#119); the ADOPTED MODEL is the
# overlay mapping's irIf chain (FREEZE section 5: a priority table, first match in
# tag order wins; total, deterministic, exhaustive - the effective regions
# are exclusive under the tag priority) and the ORIGINAL connection is
# the stamped replay harness's `of`-matrix observation ONLY (FREEZE section 8,
# method A). One carrier per pinned boundary instance (FREEZE section 6 - INSTANCE
# obligations, the sidecar section 7 precedent): pre `code == <c>`, post
# `result == <tag>` beta-spliced onto the model. The 5 fail-closed conditions
# (FREEZE section 8): (1) base discriminant false / (3) leaf-0 and base-false - the base
# check statically folds CondTrue over `new`'s return type (P1-GATE gate 1
# records the folding; the base's role is the domain precondition, the
# rejected single-discriminant design is FREEZE section 8), (2) leafCount >= 2 ->
# harness `quit 1` (abnormal exit => replay unavailable), (5) expected class
# outside the closed 8-class codomain -> load-time rejection, (4) observed !=
# expected -> post violation -> the rvAgree disproof path, never UNKNOWN.
# ---------------------------------------------------------------------------

const JrpcErrclassOverlayFile* = "json_rpc_errcode_class.json"
  ## Axiom-owned overlay document name (Zero-Footprint; runtime root
  ## resolution via `runtimeSpecOverlayPath`).

const JrpcErrclassGrammarV1* = "nim-jrpc-errclass-v1"
  ## The ONLY grammar version this lane accepts in adoption.grammarVersion -
  ## the sidecar family's closed expression grammar PLUS negative integer
  ## literals (the error codes are negative - the single extension over
  ## nim-sidecar-expr-v1, FREEZE section 7). A document pinned to another grammar
  ## names a different contract and is rejected fail-closed.

const JrpcErrclassBaseClass* = "RpcResponseError"
  ## The of-matrix base discriminant (FREEZE section 8): `new`'s return type, the
  ## classification's ancestor - the template body's constructor call form
  ## and the mapping entry this lane requires as the base tag's class.

const JrpcErrclassCodomain* = [
  "RpcParseError", "RpcInvalidRequestError", "RpcMethodNotFoundError",
  "RpcInvalidParamsError", "RpcInternalError", "RpcServerError",
  "RpcResponseError", "RpcApplicationError"]
  ## The closed 8-class codomain (FREEZE section 7 - load-time rejection of any
  ## class outside it; ancestors, deprecated aliases and `new`-unreachable
  ## types are all outside). Tag order (FREEZE section 5).

const JrpcErrclassReplayTemplateId* = "errors-class-v1"
  ## The lane's replay harness key in the closed template registry (VS-2
  ## section 1.5): the template BODY lives only in external_subject_registry.nim;
  ## spec text never travels in JSON. `<module>` is fixed by the overlay pin
  ## and `<tags>` by the adopted mapping at synthesis (single source);
  ## `<lit>` renders the model's pinned code at replay time.



func overlayDeclaresJrpcErrclassSubject*(domain: JrpcErrclassDomain; fnName,
    modulePath: string): bool {.raises: [].} =
  ## D4 membership for the errclass overlay: the gate hit is the governed
  ## symbol or one of the 13 constructed carrier names (a canonical
  ## --target naming a carrier routes to the same synthesis a gate hit on
  ## the governed symbol uses - the d2 lane's carrier-included membership).
  ## The module-path gate keeps the binding inert for every other subject
  ## tree.
  if modulePath != domain.modulePath:
    return false
  if fnName == domain.symbol:
    return true
  for i in 0 ..< domain.instances.len:
    if fnName == errclassCarrierName(domain, i):
      return true
  false

type
  JrpcErrclassParseResult* = object
    ## The closed-grammar parse outcome (the sidecar family's
    ## SidecarParseResult shape, errclass-owned so rejections name the
    ## errclass clause and grammar version).
    ok*: bool
    expr*: IRExpr
    reason*: string

proc errclassPrimary(s: string; pos: var int; clause: string):
    JrpcErrclassParseResult {.raises: [].}
proc errclassAdditive(s: string; pos: var int; clause: string):
    JrpcErrclassParseResult {.raises: [].}

func errclassIntLiteral(s: string; pos: var int; clause: string):
    JrpcErrclassParseResult {.raises: [].} =
  ## INT with the lane's single negative extension. Magnitude bound 2^63: the
  ## negative arm reaches int64.low exactly, the positive arm reaches
  ## int64.high; anything beyond is outside the grammar (fail-closed).
  let negative = s[pos] == '-'
  if negative: inc pos
  if pos >= s.len or s[pos] notin {'0'..'9'}:
    return JrpcErrclassParseResult(ok: false, reason:
      "jrpc-errclass " & clause & " '-' must be followed by digits \u{2014} outside " &
      "the closed grammar " & JrpcErrclassGrammarV1)
  let start = pos
  while pos < s.len and s[pos] in {'0'..'9'}: inc pos
  const magLimit = 9223372036854775808'u64
  var magnitude: uint64 = 0
  for i in start ..< pos:
    let digit = uint64(s[i].ord - '0'.ord)
    if magnitude > (magLimit - digit) div 10:
      return JrpcErrclassParseResult(ok: false, reason:
        "jrpc-errclass " & clause & " integer literal overflow \u{2014} outside the " &
        "closed grammar " & JrpcErrclassGrammarV1)
    magnitude = magnitude * 10 + digit
  if not negative and magnitude > uint64(int64.high):
    return JrpcErrclassParseResult(ok: false, reason:
      "jrpc-errclass " & clause & " integer literal overflow \u{2014} outside the " &
      "closed grammar " & JrpcErrclassGrammarV1)
  let value = if negative: cast[int64]((not magnitude) + 1'u64)
              else: cast[int64](magnitude)
  JrpcErrclassParseResult(ok: true, expr: irLit(value))

proc errclassPrimary(s: string; pos: var int; clause: string):
    JrpcErrclassParseResult {.raises: [].} =
  ## primary := ident | INT | "(" additive ")"
  ## The grammar is CLOSED (nim-jrpc-errclass-v1): idents are exactly
  ## "result" | "code" (the lane's sole value parameter); INT adds the
  ## negative form over the sidecar family's non-negative grammar (FREEZE
  ## section 7's single extension - the error codes are negative). Overflow-checked
  ## end to end; anything else is an explicit not-ok naming the clause and
  ## the grammar version.
  while pos < s.len and s[pos] in {' ', '\t'}: inc pos
  if pos >= s.len:
    return JrpcErrclassParseResult(ok: false, reason:
      "jrpc-errclass " & clause & " ended where a term was expected (grammar " &
      JrpcErrclassGrammarV1 & ")")
  let c = s[pos]
  if c == '(':
    inc pos
    let inner = errclassAdditive(s, pos, clause)
    if not inner.ok:
      return inner
    while pos < s.len and s[pos] in {' ', '\t'}: inc pos
    if pos >= s.len or s[pos] != ')':
      return JrpcErrclassParseResult(ok: false, reason:
        "jrpc-errclass " & clause & " expected ')' \u{2014} outside the closed grammar " &
        JrpcErrclassGrammarV1)
    inc pos
    return inner
  if c == '-' or c in {'0'..'9'}:
    return errclassIntLiteral(s, pos, clause)
  if c in {'a'..'z', '_'}:
    let start = pos
    inc pos
    while pos < s.len and s[pos] in {'a'..'z', '0'..'9', '_'}: inc pos
    let name = s[start ..< pos]
    if name == "result" or name == "code":
      return JrpcErrclassParseResult(ok: true,
        expr: irVar(name, irTypeBitVec64()))
    return JrpcErrclassParseResult(ok: false, reason:
      "jrpc-errclass " & clause & " references identifier '" & name &
      "' \u{2014} the closed grammar admits only 'result' and 'code' (fail-closed)")
  JrpcErrclassParseResult(ok: false, reason:
    "jrpc-errclass " & clause & " character '" & c & "' is outside the closed " &
    "grammar " & JrpcErrclassGrammarV1 & " (identifiers, integer literals, '+', " &
    "'==', parentheses)")

proc errclassAdditive(s: string; pos: var int; clause: string):
    JrpcErrclassParseResult {.raises: [].} =
  ## additive := primary ("+" primary)*
  let first = errclassPrimary(s, pos, clause)
  if not first.ok:
    return first
  result = first
  while true:
    while pos < s.len and s[pos] in {' ', '\t'}: inc pos
    if pos < s.len and s[pos] == '+':
      inc pos
      let rhs = errclassPrimary(s, pos, clause)
      if not rhs.ok:
        return rhs
      result = JrpcErrclassParseResult(ok: true, expr: irAdd(result.expr, rhs.expr))
    else:
      return

proc parseErrclassClosedExpr*(text: string; clause: string):
    JrpcErrclassParseResult {.raises: [].} =
  ## The CLOSED errclass proposition parser (grammar nim-jrpc-errclass-v1):
  ## `additive ( "==" additive )?` over idents {result, code} and integer
  ## literals (negative included). The sidecar family's
  ## parseSidecarClosedExpr clone - errclass-owned so the rejections name the
  ## errclass clause and grammar version. proc, not func - the mutually
  ## recursive descent defeats the effect inference (the sidecar precedent);
  ## raises: [] still holds.
  var pos = 0
  let lhs = errclassAdditive(text, pos, clause)
  if not lhs.ok:
    return lhs
  while pos < text.len and text[pos] in {' ', '\t'}: inc pos
  if pos < text.len and text[pos] == '=':
    if pos + 1 >= text.len or text[pos + 1] != '=':
      return JrpcErrclassParseResult(ok: false, reason:
        "jrpc-errclass " & clause & " single '=' is outside the closed grammar " &
        JrpcErrclassGrammarV1 & " (only '==')")
    pos += 2
    let rhs = errclassAdditive(text, pos, clause)
    if not rhs.ok:
      return rhs
    while pos < text.len and text[pos] in {' ', '\t'}: inc pos
    if pos != text.len:
      return JrpcErrclassParseResult(ok: false, reason:
        "jrpc-errclass " & clause & " has trailing input after the equality \u{2014} " &
        "outside the closed grammar " & JrpcErrclassGrammarV1)
    return JrpcErrclassParseResult(ok: true, expr: irEq(lhs.expr, rhs.expr))
  if pos != text.len:
    return JrpcErrclassParseResult(ok: false, reason:
      "jrpc-errclass " & clause & " has unexpected trailing input \u{2014} outside the " &
      "closed grammar " & JrpcErrclassGrammarV1)
  lhs

func errclassRegionFromNode(node: JsonNode): Result[JrpcErrclassRegion, string] {.
    raises: [].} =
  ## One mapping region from its JSON node - singleton / range / remainder,
  ## fail-closed on any other shape (FREEZE section 7: input outside the grammar is always rejected).
  let regionNode = node{"region"}
  if regionNode.isNil or regionNode.kind != JObject:
    return err("spec jrpc-errclass: mapping entry requires a region object")
  let kindText = regionNode{"kind"}.getStr("")
  if kindText == "singleton":
    let codeNode = regionNode{"code"}
    if codeNode.isNil or codeNode.kind != JInt:
      return err("spec jrpc-errclass: singleton region requires an integer code")
    ok(JrpcErrclassRegion(kind: jrkSingleton, code: codeNode.getInt()))
  elif kindText == "range":
    let lowNode = regionNode{"low"}
    let highNode = regionNode{"high"}
    if lowNode.isNil or lowNode.kind != JInt or
        highNode.isNil or highNode.kind != JInt:
      return err("spec jrpc-errclass: range region requires integer low and high")
    let low = lowNode.getInt()
    let high = highNode.getInt()
    if low > high:
      return err("spec jrpc-errclass: range region requires low <= high, got " &
        $low & " > " & $high)
    ok(JrpcErrclassRegion(kind: jrkRange, rangeLow: low, rangeHigh: high))
  elif kindText == "remainder":
    ok(JrpcErrclassRegion(kind: jrkRemainder))
  else:
    err("spec jrpc-errclass: region kind must be singleton | range | " &
      "remainder, got \"" & kindText & "\"")

func errclassRegionMember(region: JrpcErrclassRegion; code: int64): bool {.
    raises: [].} =
  if region.kind == jrkSingleton:
    region.code == code
  elif region.kind == jrkRange:
    region.rangeLow <= code and code <= region.rangeHigh
  else:
    true

func errclassRegionDesc(region: JrpcErrclassRegion): string {.raises: [].} =
  if region.kind == jrkSingleton:
    "code == " & $region.code
  elif region.kind == jrkRange:
    "(" & $region.rangeLow & " <= code) and (code <= " &
      $region.rangeHigh & ")"
  else:
    "remainder"

func errclassCanonicalSpecClauses*(mapping: seq[JrpcErrclassMappingEntry];
    instances: seq[JrpcErrclassInstance]): seq[string] {.raises: [].} =
  ## The derived clause list - the identity carrier: 8 mapping clauses in
  ## TAG order (`classify == <tag> | <class> | <regionDesc>`) + the
  ## per-instance pre/post texts in DOCUMENT order. The loader recomputes
  ## this and compares byte-exactly with the document's canonicalSpecIR -
  ## the document cannot state the proposition twice (no second semantic
  ## source).
  var sorted = mapping
  sorted.sort(proc (x, y: JrpcErrclassMappingEntry): int = cmp(x.tag, y.tag))
  result = @[]
  for m in sorted:
    result.add("classify == " & $m.tag & " | " & m.className & " | " &
      errclassRegionDesc(m.region))
  for inst in instances:
    result.add(inst.preText)
    result.add(inst.postText)

func validateJrpcErrclassAdoption(node: JsonNode): Result[SidecarAdoptionRecord,
    string] {.raises: [].} =
  ## Fail-closed adoption record (the sidecar's validateSidecarAdoption
  ## shape, the record TYPE reused; the grammar pin is this lane's own
  ## version): the hash, the adoption-act fields, the grammar pin, and the
  ## subject pin (40-hex commit, 64-hex blob) must all be present and
  ## well-formed.
  let adoption = node{"adoption"}
  if adoption.isNil or adoption.kind != JObject:
    return err("spec jrpc-errclass: adoption object required (hash-bound adoption record)")
  for field in ["adoptedSpecHash", "adopter", "adoptedAt", "basis",
                "grammarVersion", "provenance"]:
    if adoption{field}.getStr("").len == 0:
      return err("spec jrpc-errclass: adoption." & field & " is required " &
        "(hash-bound adoption record)")
  let adoptedHash = adoption{"adoptedSpecHash"}.getStr("")
  if adoptedHash.len != 64 or not adoptedHash.allCharsInSet(
      {'0'..'9', 'a'..'f', 'A'..'F'}):
    return err("spec jrpc-errclass: adoption.adoptedSpecHash must be a 64-hex digest")
  if adoption{"grammarVersion"}.getStr("") != JrpcErrclassGrammarV1:
    return err("spec jrpc-errclass: adoption.grammarVersion must be " &
      JrpcErrclassGrammarV1 & " (this engine refuses propositions pinned to " &
      "any other grammar)")
  let subject = adoption{"subject"}
  if subject.isNil or subject.kind != JObject:
    return err("spec jrpc-errclass: adoption.subject object required (subject pin)")
  for field in ["source", "module", "symbol"]:
    if subject{field}.getStr("").len == 0:
      return err("spec jrpc-errclass: adoption.subject." & field &
        " is required (subject pin)")
  let commit = subject{"commit"}.getStr("")
  if commit.len != 40 or not commit.allCharsInSet({'0'..'9', 'a'..'f'}):
    return err("spec jrpc-errclass: adoption.subject.commit must be a 40-hex commit")
  let blob = subject{"blobSha256"}.getStr("")
  if blob.len != 64 or not blob.allCharsInSet({'0'..'9', 'a'..'f', 'A'..'F'}):
    return err("spec jrpc-errclass: adoption.subject.blobSha256 must be a 64-hex digest")
  ok(SidecarAdoptionRecord(
    adoptedSpecHash: adoptedHash,
    adopter: adoption{"adopter"}.getStr(""),
    adoptedAt: adoption{"adoptedAt"}.getStr(""),
    basis: adoption{"basis"}.getStr(""),
    grammarVersion: adoption{"grammarVersion"}.getStr(""),
    subject: SidecarSubjectPin(
      source: subject{"source"}.getStr(""),
      module: subject{"module"}.getStr(""),
      symbol: subject{"symbol"}.getStr(""),
      commit: commit,
      blobSha256: blob),
    provenance: adoption{"provenance"}.getStr("")))

func jrpcErrclassAdoptionDigest(a: SidecarAdoptionRecord): string {.
    raises: [].} =
  ## Canonical projection of the adoption record (section 2.1a-4). The digest binds
  ## what was adopted, by whom, on which subject pin, under which grammar -
  ## approval provenance is part of the identity, not decoration.
  sha256Hex("jrpc-errclass-adoption-v1" &
    "|spec=" & a.adoptedSpecHash &
    "|adopter=" & a.adopter &
    "|adoptedAt=" & a.adoptedAt &
    "|basis=" & a.basis &
    "|grammar=" & a.grammarVersion &
    "|source=" & a.subject.source &
    "|module=" & a.subject.module &
    "|symbol=" & a.subject.symbol &
    "|commit=" & a.subject.commit &
    "|blob=" & a.subject.blobSha256 &
    "|provenance=" & a.provenance)

proc validateJrpcErrclassOverlayNode*(node: JsonNode): Result[JrpcErrclassDomain, string] {.
    raises: [], axiomDecision.} =
  ## The pure validation core of the errclass loader - the TWO-STAGE
  ## hash-bound adoption check (FREEZE section 7). Stage (i): authority + shape +
  ## the closed grammar nim-jrpc-errclass-v1 + the 8-class codomain closure
  ## + the mapping partition (FREEZE section 5) + the derived pre/post texts.
  ## Stage (ii): the spec identity recomputed from the loaded content vs
  ## adoption.adoptedSpecHash, byte-exact. Model<->instance CONSISTENCY is
  ## deliberately NOT validated - a mutated document must LOAD so its
  ## disproof can be replayed (FREEZE section 10; the observation, not the loader,
  ## decides).
  # -- STAGE (i): authority + shape + closed grammar + partition --
  let specRes = explicitSpecFromOverlay(node)
  if specRes.isErr():
    return err("spec jrpc-errclass rejected: " & specRes.error)
  if node{"description"}.getStr("").len == 0:
    return err("spec jrpc-errclass: description is required (the claim's prose)")
  for field in ["semanticCaveats", "nonClaims"]:
    let arr = node{field}
    if arr.isNil or arr.kind != JArray or arr.len < 1:
      return err("spec jrpc-errclass: " & field & " must be a non-empty array")
    for e in arr:
      if e.kind != JString or e.getStr("").len == 0:
        return err("spec jrpc-errclass: " & field &
          " entries must be non-empty strings")
  let adoptionRes = validateJrpcErrclassAdoption(node)
  if adoptionRes.isErr():
    return err(adoptionRes.error)
  # The mapping: exactly the 8-tag partition over the closed codomain.
  let mappingNode = node{"mapping"}
  if mappingNode.isNil or mappingNode.kind != JArray or mappingNode.len != 8:
    return err("spec jrpc-errclass: mapping must be an array of exactly 8 " &
      "entries (the 8-region partition)")
  var mapping: seq[JrpcErrclassMappingEntry] = @[]
  var seenTags: array[8, bool]
  var remainderCount = 0
  var baseCount = 0
  var classes: seq[string] = @[]
  for m in mappingNode:
    if m.isNil or m.kind != JObject:
      return err("spec jrpc-errclass: mapping entries must be objects")
    let tagNode = m{"tag"}
    if tagNode.isNil or tagNode.kind != JInt:
      return err("spec jrpc-errclass: mapping entry tag must be an integer")
    let tag = tagNode.getInt()
    if tag < 0 or tag > 7:
      return err("spec jrpc-errclass: mapping tag must be in 0..7, got " & $tag)
    if seenTags[tag]:
      return err("spec jrpc-errclass: duplicate mapping tag " & $tag)
    seenTags[tag] = true
    let className = m{"class"}.getStr("")
    if className.len == 0:
      return err("spec jrpc-errclass: mapping entry class is required")
    var inCodomain = false
    for c in JrpcErrclassCodomain:
      if c == className: inCodomain = true
    if not inCodomain:
      return err("spec jrpc-errclass: mapping class \"" & className &
        "\" is outside the closed 8-class codomain (fail-closed)")
    for other in classes:
      if other == className:
        return err("spec jrpc-errclass: duplicate mapping class " & className)
    classes.add(className)
    if className == JrpcErrclassBaseClass: inc baseCount
    let regionRes = errclassRegionFromNode(m)
    if regionRes.isErr():
      return err(regionRes.error)
    if regionRes.get.kind == jrkRemainder: inc remainderCount
    mapping.add(JrpcErrclassMappingEntry(tag: tag, className: className,
      region: regionRes.get))
  if remainderCount != 1:
    return err("spec jrpc-errclass: mapping must declare exactly one " &
      "remainder region, got " & $remainderCount)
  if baseCount != 1:
    return err("spec jrpc-errclass: mapping must declare the base class " &
      JrpcErrclassBaseClass & " exactly once (the of-matrix base), got " &
      $baseCount)
  # NOTE (deliberate): no raw pairwise-disjointness check here. The mapping
  # is a PRIORITY table - first match in TAG order wins (the source's
  # case-then-else chain, errors.nim:105-122) - and the FROZEN table's five
  # singleton codes lie INSIDE the reserved band [-32768, -32100] by design
  # (FREEZE section 5). Set-theoretic overlap is the honest encoding of that
  # priority; the EFFECTIVE partition is exclusive, and a wrong priority is
  # DETECTED by the verification itself (SAT + replay), not by the loader -
  # the load gate stays exactly what FREEZE section 7 pins: shape + codomain.
  # The instances: >=1 pinned boundary pairs, distinct codes, expected class
  # inside the codomain (fail-closed condition (5)). Model<->instance
  # consistency is deliberately NOT validated (FREEZE section 10 - the mutation
  # must load).
  let instancesNode = node{"instances"}
  if instancesNode.isNil or instancesNode.kind != JArray or instancesNode.len < 1:
    return err("spec jrpc-errclass: instances must be a non-empty array")
  var instances: seq[JrpcErrclassInstance] = @[]
  var seenCodes: seq[int64] = @[]
  for inst in instancesNode:
    if inst.isNil or inst.kind != JObject:
      return err("spec jrpc-errclass: instance entries must be objects")
    let codeNode = inst{"code"}
    if codeNode.isNil or codeNode.kind != JInt:
      return err("spec jrpc-errclass: instance code must be an integer")
    let code = codeNode.getInt()
    for prev in seenCodes:
      if prev == code:
        return err("spec jrpc-errclass: duplicate instance code " & $code)
    seenCodes.add(code)
    let expectedClass = inst{"expectedClass"}.getStr("")
    var expectedTag = -1
    var inCodomain = false
    for m in mapping:
      if m.className == expectedClass:
        expectedTag = m.tag
        inCodomain = true
    if not inCodomain:
      return err("spec jrpc-errclass: instance expectedClass \"" & expectedClass &
        "\" is outside the closed 8-class codomain (fail-closed)")
    # The derived pre/post texts - the closed grammar must accept them.
    let preText = "code == " & $code
    let postText = "result == " & $expectedTag
    let ordinal = "instance " & $(instances.len + 1)
    let preRes = parseErrclassClosedExpr(preText, ordinal & " pre")
    if not preRes.ok:
      return err(preRes.reason)
    let postRes = parseErrclassClosedExpr(postText, ordinal & " post")
    if not postRes.ok:
      return err(postRes.reason)
    instances.add(JrpcErrclassInstance(code: code, expectedClass: expectedClass,
      expectedTag: expectedTag, preText: preText, postText: postText,
      pre: preRes.expr, post: postRes.expr))
  # One proposition content, one statement: the recomputed clause list must
  # byte-equal the document's canonicalSpecIR (no second semantic source).
  let recomputed = errclassCanonicalSpecClauses(mapping, instances)
  if specRes.value.canonicalSpecIR != recomputed:
    return err("spec jrpc-errclass: canonicalSpecIR must equal the derived " &
      "clause list (8 mapping clauses in tag order + the per-instance pre/" &
      "post in document order) \u{2014} the document cannot state the proposition twice")
  # -- STAGE (ii): HASH-BOUND ADOPTION --
  # Recompute the spec identity from the LOADED proposition content and
  # compare byte-exactly with the adoption record. Any post-adoption
  # mutation of a clause, the ruleId, or the ruleVersion changes the
  # identity and mechanically invalidates the adoption.
  let computed = specRes.value.specIdentity
  if computed != adoptionRes.get.adoptedSpecHash:
    return err("spec jrpc-errclass: adoption does not bind the current " &
      "proposition content (spec identity mismatch): the adoption record " &
      "pins " & adoptionRes.get.adoptedSpecHash & ", the loaded proposition " &
      "computes " & computed)
  # The replay import derivation (path-minus-extension - the registry
  # envelope cross-checks the declared replay.importModule against the same
  # rule over the same subject pin; the pure validator derives its own copy
  # from the pin, one source: the module path).
  let modulePath = adoptionRes.get.subject.module
  let parts = splitFile(modulePath)
  if parts.name.len == 0:
    return err("spec jrpc-errclass: adoption.subject.module must name a Nim " &
      "module file: " & modulePath)
  let importModule = if parts.dir.len == 0 or parts.dir == ".":
      parts.name else: parts.dir / parts.name
  let generatorDigest = sha256Hex("jrpc-errclass-model-generator-v1" &
    "|ruleId=" & specRes.value.ruleId &
    "|ruleVersion=" & specRes.value.ruleVersion &
    "|grammar=" & JrpcErrclassGrammarV1)
  let adoptionDigest = jrpcErrclassAdoptionDigest(adoptionRes.get)
  # section 2.1a-4 source identity: the CANONICAL spec identity recomputed from the
  # loaded proposition content (already byte-compared with the adoption
  # above). It is the same value the loader path and the capability-adapter
  # path can both see - the pure validator is the single source, so the two
  # entry points can never disagree about which spec content was adopted.
  ok(JrpcErrclassDomain(
    modulePath: modulePath,
    symbol: adoptionRes.get.subject.symbol,
    ruleId: specRes.value.ruleId,
    importModule: importModule,
    mapping: mapping,
    instances: instances,
    adoption: adoptionRes.get,
    sourceDigest: computed,
    generatorDigest: generatorDigest,
    adoptionDigest: adoptionDigest))

proc loadJrpcErrclassOverlayDomain*(): Result[JrpcErrclassDomain, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D1 for the errclass lane: read + validate via the same
  ## `explicitSpecFromOverlay` authority path as the predecessor overlays.
  ## Absence is handled at the call site (presence-optional landing
  ## discipline); here an unreadable/present-but-invalid document is an
  ## error.
  var node: JsonNode
  let pathRes = runtimeSpecOverlayPath(JrpcErrclassOverlayFile)
  if pathRes.isErr():
    return err("cannot resolve the spec overlay directory (fail-closed): " &
      pathRes.error)
  let overlayPath = pathRes.get
  let nodeOpt = readJsonFile(overlayPath)
  if nodeOpt.isSome:
    # The domain's three section 2.1a-4 digests are computed by the PURE validator from
    # the loaded content - this loader adds no second identity path.
    return validateJrpcErrclassOverlayNode(nodeOpt.get)
  err("cannot read jrpc-errclass overlay " & overlayPath &
    " (unreadable or not valid JSON)")

func errclassClassifyModel*(domain: JrpcErrclassDomain): IRExpr {.raises: [].} =
  ## The ADOPTED MODEL as constructed IR (FREEZE section 5): the mapping's irIf
  ## chain over the lane's sole value parameter `code`, first-match-wins in
  ## TAG order - the source's case-then-else priority shape
  ## (errors.nim:105-122): the five singleton arms (tags 0..4) precede the
  ## reserved band (tag 6) that contains them, exactly as the `case` arms
  ## precede the `else` chain. The remainder tag is the innermost else.
  ## Total by construction (the remainder catches everything); the EFFECTIVE
  ## regions are exclusive under the tag priority.
  var sorted = domain.mapping
  sorted.sort(proc (x, y: JrpcErrclassMappingEntry): int = cmp(x.tag, y.tag))
  var remainderLit: IRExpr = nil
  for m in sorted:
    if m.region.kind == jrkRemainder:
      remainderLit = irLit(int64(m.tag))
  if remainderLit == nil:
    # Unreachable post-validation (exactly one remainder); the guard keeps
    # the constructor total under direct test construction.
    remainderLit = irLit(int64(0))
  result = remainderLit
  for i in countdown(sorted.len - 1, 0):
    let m = sorted[i]
    var cond: IRExpr = nil
    if m.region.kind == jrkSingleton:
      cond = irEq(irVar("code", irTypeBitVec64()), irLit(m.region.code))
    elif m.region.kind == jrkRange:
      let codeVar = irVar("code", irTypeBitVec64())
      cond = irAnd(irLe(irLit(m.region.rangeLow), codeVar),
                   irLe(codeVar, irLit(m.region.rangeHigh)))
    elif m.region.kind == jrkRemainder:
      continue
    result = irIf(cond, irLit(int64(m.tag)), result)

func errclassTagMatrixBlock*(domain: JrpcErrclassDomain): string {.raises: [].} =
  ## The `<tags>` stamp source (FREEZE section 8, method A): the 8-discriminant
  ## `of`-matrix as harness source text, from the ADOPTED mapping (single
  ## source - the engine hardcodes no class assignment). Leaf lines in TAG
  ## order, the base tag excluded; the base discriminant folds CondTrue over
  ## `new`'s return type (P1-GATE gate 1 - the domain precondition); the
  ## runtime safety nets are fail-closed condition (2) (leafCount > 1 -
  ## external subclassing / harness defect) with (1)(3)'s base arm
  ## (`not base`), both -> `quit 1` (abnormal exit => replay unavailable);
  ## leafCount == 0 => observed falls back to the base tag.
  var baseTag = -1
  var sorted = domain.mapping
  sorted.sort(proc (x, y: JrpcErrclassMappingEntry): int = cmp(x.tag, y.tag))
  for m in sorted:
    if m.className == JrpcErrclassBaseClass:
      baseTag = m.tag
  if baseTag < 0:
    # Unreachable post-validation (exactly one base entry).
    return ""
  var lines: seq[string] = @[]
  for m in sorted:
    if m.tag == baseTag:
      continue
    lines.add("if r of " & m.className & ": inc leafCount; observed = " & $m.tag)
  lines.add("let base = r of " & JrpcErrclassBaseClass)
  lines.add("if not base or leafCount > 1:")
  lines.add("  quit 1")
  lines.add("if leafCount == 0:")
  lines.add("  observed = " & $baseTag)
  lines.join("\n")

func jrpcErrclassCarrierTargetRouting*(target: string;
    domain: JrpcErrclassDomain): tuple[routed: bool; fnName, modulePath: string] {.
    raises: [].} =
  ## Canonical-target routing for the errclass carriers (the d2 shape): a
  ## canonical ``module::fn`` target naming an overlay-governed symbol (the
  ## governed symbol or any of the 13 carriers, via
  ## `overlayDeclaresJrpcErrclassSubject`) routes to the carrier
  ## synthesizer when frontier resolution found no node - the carriers are
  ## constructed IR with no subject-parse presence. Non-canonical targets
  ## and non-governed hits never route (routed=false).
  let colonPos = target.find("::")
  if colonPos <= 0 or colonPos + 2 >= target.len:
    return
  let targetModule = target[0 ..< colonPos]
  let targetFn = target[colonPos + 2 .. ^1]
  if overlayDeclaresJrpcErrclassSubject(domain, targetFn, targetModule):
    (true, targetFn, targetModule)
  else:
    (false, "", "")
