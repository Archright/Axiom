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
import core/axiom_pragmas
import core/results
import core/crypto/hash_kernel
import core/json/json_utils
import core/trusted/axiom_ir_helpers
import core/trusted/assurance_profile
import core/trusted/claim_authority
import core/trusted/specification_artifact
import core/trusted/verification_result_types as vrt
import verification/batch_uap/ir_pipeline_runner
import verification/obligation/kernel_acceptance_authority
import core/trusted/axiom_ir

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
    propositions*: seq[PropositionInput]  ## the retained parsed propositions
    incapableSeeds*: seq[tuple[id: string; reason: PropositionCapabilityReason]]
      ## Per-proposition capability facts decided at intake (UNKNOWN_SPEC for
      ## an unresolvable specId; claim-form uses a specific syntax/theory or
      ## dispatch reason). LANE_NOT_EQUIPPED is decided at display-build time
      ## (dispatch-winner absence) and never appears here.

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

proc claimFormCapabilityReason(p: PropositionInput): PropositionCapabilityReason {.raises: [].} =
  ## Claim-form intake remains INCAPABLE (never an adopted specification).
  ## Recognized logic names classify the exact unsupported boundary instead of
  ## returning the generic UNSUPPORTED_LOGIC.
  if p.logic == typedClaimLogic:
    return classifyTypedIrExpr(p.expression)
  if p.logic == structuredClaimLogic:
    return structuredClaimIrReason(p)
  pcrUnsupportedLogic

proc resolvePropositionOverlays(doc: PropositionsDocument;
    catalog: ExternalSubjectRegistry; authoritativeSlug: string):
    tuple[overlays: seq[tuple[specRelPath: string, doc: JsonNode]],
          incapableSeeds: seq[tuple[id: string; reason: PropositionCapabilityReason]]] {.
    raises: [].} =
  ## Per-proposition resolution against the committed catalog: claim-form
  ## seeds a specific incapable reason (no claim-form verification lane), an
  ## unresolvable specId seeds UNKNOWN_SPEC (no overlay install), resolvable
  ## lane specs install the
  ## catalog document as a runtime overlay with subject.repository re-bound
  ## to the authoritative slug (subject.commit / blobSha256 pins copied
  ## byte-identical — the engine's pin verification owns the actual-checkout
  ## comparison; intake never rewrites a pin).
  var overlays: seq[tuple[specRelPath: string, doc: JsonNode]] = @[]
  var incapableSeeds: seq[tuple[id: string; reason: PropositionCapabilityReason]] = @[]
  var seenRelPaths: seq[string] = @[]
  for p in doc.propositions:
    case p.form
    of pfClaim:
      # Claim-form is always an intake-decided INCAPABLE fact, never a
      # document rejection or an implicit soExplicit adoption. The classifier
      # distinguishes supported typed syntax from unsupported syntax/theory.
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
      overlays.add((entry.specRelPath, overlayDoc))
  (overlays: overlays, incapableSeeds: incapableSeeds)

proc installRuntimeOverlays(
    overlays: seq[tuple[specRelPath: string, doc: JsonNode]];
    stateRoot: string): Result[seq[string], string] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Writes the runtime overlay documents under <stateRoot>/specs/ (fail-closed
  ## on any write failure); returns the installed relPaths in input order.
  var installed: seq[string] = @[]
  for (relPath, overlayDoc) in overlays:
    let outPath = stateRoot / "specs" / relPath
    try:
      createDir(outPath.parentDir)
      writeFile(outPath, pretty(overlayDoc) & "\n")
    except CatchableError as e:
      return err("cannot write runtime overlay spec (fail-closed): " & outPath &
        ": " & e.msg)
    installed.add(relPath)
  ok(installed)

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

proc ingestPropositionsFile*(path: string;
    specDir: string = defaultExternalSubjectSpecDir;
    stateDirOverride: string = ""): Result[PropositionIntake, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## One propositions file → validated claims + installed runtime overlay.
  ## Fail-closed at every step; the reason-code contract lives in the module
  ## doc. `specDir` / `stateDirOverride` are loader seams for tests (the
  ## engine passes defaults); `stateDirOverride` bypasses AXIOM_STATE_DIR.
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
  # specId resolution — the committed catalog, through the one deterministic
  # loader (envelope-validated entries; any catalog rejection fails the run
  # exactly as the engine's own load would).
  let catalogRes = loadExternalSubjectRegistry(specDir)
  if catalogRes.isErr():
    return err("propositions intake cannot resolve specIds: committed catalog " &
      "unavailable (fail-closed): " & catalogRes.error)
  let resolution = resolvePropositionOverlays(doc, catalogRes.get, slugRes.get)
  let distinctTargets = distinctPropositionTargets(doc)
  if distinctTargets.len > 1:
    return err(multipleTargetsError(distinctTargets))
  let stateRoot = if stateDirOverride.len > 0: stateDirOverride.strip()
                  else: axiomStateDir()
  if stateRoot.len == 0:
    return err("[AXIOM] --proposals requires AXIOM_STATE_DIR (fail-closed): " &
      "no runtime overlay destination")
  let installedRes = installRuntimeOverlays(resolution.overlays, stateRoot)
  if installedRes.isErr():
    return err(installedRes.error)
  ok(PropositionIntake(
    subjectRepository: doc.subjectRepository, subjectCommit: doc.subjectCommit,
    agentId: doc.agentId, agentVersion: doc.agentVersion,
    target: distinctTargets[0], overlaySpecRelPaths: installedRes.get,
    propositions: doc.propositions, incapableSeeds: resolution.incapableSeeds))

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
