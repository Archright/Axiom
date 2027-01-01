import core/trusted/layer_declaration
axiomLayer "presentation"
{.push raises: [].}
## VS-2 External-Subject Binding Registry — schema v2 envelope core (PR-0).
##
## SSOT: docs/design/vs2_external_subject_registry_spec_2026-10-24.md
## (§1 schema, §2 registry).
## PR-0 coexistence contract: this module owns the envelope TYPES, the
## deterministic loader, the CLOSED replay-template registry, the shared
## `verifySubjectBlobPin`, and the envelope rejection rules. PR-1 promoted
## the loader to the authoritative dispatch input for the FLIPPED lane
## (arithmetic-law — the engine's §2.7 adapter loop); PR-2 flips the second
## lane (constructed-gate) the same way; the four remaining lanes keep their
## legacy loads in `axiom_engine.nim` and this loader still feeds only the
## observability-only parity shadow for them.
##
## PR-2 also hosts the shared subject-pin/ownership/carrier validation kit
## (§3.7): the d2 validator trio (validateD2SubjectPin/validateD2Ownership/
## validateD2Carriers) folded here verbatim, the carrier half parameterized
## by the required carrier-name pair (the only difference between the d2 and
## bv copies). Each still-unflipped lane's own copy stays byte-untouched
## until its flip PR absorbs it.
##
## Fail-closed rules (HARD, §0.9): an unknown capability / presencePolicy /
## observation kind / templateId / slot token is an explicit load error —
## never a fallback, never a best-effort projection. Spec text can never
## reach harness source: a document names a `templateId` (a key into the
## engine-owned registry below); the template BODY never travels in JSON.
##
## PR-0 compatibility mapping (transitional, removed when the six
## config/spec documents carry the v2 envelope keys): a document WITHOUT a
## `capability` key is classified by `compatLaneEnvelopeProjection` — a
## deterministic, content-derived projection of the lane-shaped payload
## (adoption → body-carry/optional/10 …). A document WITH a `capability`
## key takes the strict v2 path and never sees the compat layer.
##
## The 2026-11-08 §1b prove-config rotation adds a second consumer: the
## `axiom_engine.nim` axiom.toml call-site resolves through the exported
## `findRepoRootStrict` seam below.

import std/[algorithm, json, options, os, strutils]
import core/results
import core/parser_utils # classifySymbolKeyword / closed symbol-kind vocabulary SSOT
import core/trusted/pnode_to_canon # findDeclarationKindP (main's symbol-kind probe)
import core/axiom_pragmas
import core/crypto/hash_kernel
import core/trusted/env_access
import core/trusted/specification_artifact
import core/utils/repo_root
import infrastructure/logging_facade
import verification/counterexample_replay
import core/json/json_utils
import core/trusted/axiom_ir_helpers
import core/parsers/safe_parsers
import infrastructure/external_ir_materializer
import verification/obligation/candidate_eligibility
import cli/frontier_selection

proc findRepoRootStrict*(startDir: string = getAppDir()):
    Result[string, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Strict runtime root resolution for the catalog seam (VS-2 §2.3
  ## root-resolution amendment 2026-11-08; productization contract §1b;
  ## bytesview contract §3.1): `AXIOM_ROOT` env first, else the anchor walk
  ## up from `startDir` — the FIRST `.axiom_root` terminates.
  ## Unlike `core/utils/repo_root.findRepoRoot` there is NO legacy
  ## one-level-up fallback: a tree-external anchor miss is an error
  ## (fail-closed), never `parentDir(startDir)` and never a CWD-relative
  ## `""` join (Q-013: `parentDir("/")` returns `""` and `"" / anchor`
  ## probes the CWD, so the walk below breaks BEFORE probing an empty
  ## path). Deliberately a call-site sibling of the loader seam (the spec
  ## amendment's "call-site change rather than an engine redesign"), not a
  ## `src/core/` proc.
  let envRoot = getAxiomEnv(evRoot)
  if envRoot.len > 0:
    var norm = envRoot
    while norm.len > 1 and norm[^1] == '/':
      norm = norm[0 .. ^2]
    return ok(norm)
  var current = startDir
  for _ in 0..10:
    if current.len == 0:
      break
    try:
      if fileExists(current / axiomRoot):
        return ok(current)
    except CatchableError:
      discard  # axiom:best-effort(ioboundary catch)
    let parent = parentDir(current)
    if parent.len == 0 or parent == current:
      break
    current = parent
  err("catalog root unresolved (fail-closed): AXIOM_ROOT is unset and no " &
      ".axiom_root anchor found from \"" & startDir &
      "\" — a tree-external binary must set AXIOM_ROOT (productization " &
      "contract §1b, Q-013)")

proc resolveExternalSubjectSpecDir*(): Result[string, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The production spec directory, resolved at CALL TIME per the runtime
  ## root-resolution contract (VS-2 §2.3 root-resolution amendment
  ## 2026-11-08; productization contract §1b; bytesview contract §3.1):
  ## `AXIOM_ROOT` env first, else the STRICT anchor walk from the binary
  ## location (`findRepoRootStrict` — first `.axiom_root`
  ## terminates). A tree-external anchor miss is a catalog read failure,
  ## fail-closed — the legacy one-level-up fallback and the CWD-relative
  ## `""` join (Q-013) are both unreachable. Source-tree behavior is
  ## preserved: with `AXIOM_ROOT` unset and the binary inside the tree the
  ## walk reproduces the root the compile-time `repoRootConst()` join
  ## previously baked in. The loader seam itself (`specDir` as a parameter,
  ## REGISTRY_SPEC §4) is unchanged — a test still points it at
  ## tests/fixtures/spec_overlays/ with zero engine hooks.
  let rootRes = findRepoRootStrict()
  if rootRes.isErr():
    return err(rootRes.error)
  ok(rootRes.get / "config" / "spec")

proc resolvedExternalSubjectSpecDirOrEmpty(): string {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## String form of the seam for default-parameter positions: the resolved
  ## production spec directory, or "" when the anchor walk missed. "" is
  ## NEVER a joinable root — every consumer treats it as the fail-closed
  ## catalog read failure (`loadExternalSubjectRegistry` rejects an empty
  ## `specDir` outright; Q-013).
  let dirRes = resolveExternalSubjectSpecDir()
  if dirRes.isErr():
    return ""
  dirRes.get

template defaultExternalSubjectSpecDir*: string =
  ## The production spec directory — RUNTIME-resolved at each use (the
  ## S2b seam replacing the former `repoRootConst()` compile-time const,
  ## 2026-11-08). Used as a default-parameter adapter so parameter
  ## positions (`specDir: string = defaultExternalSubjectSpecDir`) compile
  ## unchanged and now evaluate the resolution at call time. The value is
  ## `resolvedExternalSubjectSpecDirOrEmpty()`: "" ⇒ tree-external anchor
  ## miss, fail-closed at the consumer — never joined (Q-013).
  resolvedExternalSubjectSpecDirOrEmpty()

const reservedExprSlot* = "<expr>"
  ## Reserved slot vocabulary for the VS-3 `write-read-roundtrip`
  ## observation kind. No v2 template and no v2 slot list may contain it
  ## (REGISTRY_SPEC §1.5 — a v2 document naming it is a load error).

type
  ExternalSubjectCapability* = enum
    capConstructedGate = "constructed-gate"
    capArithmeticLaw   = "arithmetic-law"
    capBodyCarry       = "body-carry"
    capTermSplice      = "term-splice"
    capBetaComposition = "beta-composition"
    capJrpcErrclass    = "jrpc-errclass"
    capTicketWait      = "ticket-wait"

  PresencePolicy* = enum
    ppMandatory = "mandatory"
    ppOptional  = "optional"

  ReplayObservationKind* = enum
    obsRaiseBool      = "raise-bool"
    obsSingleCallInt  = "single-call-int"
    obsSingleCallBool = "single-call-bool"   ## v2: test-overlay only

  ReplaySpec* = object
    templateId*: string        ## closed registry key; source never travels in JSON
    importModule*: string      ## stated + recomputed + cross-checked (§1.6)
    observation*: ReplayObservationKind
    slots*: seq[string]        ## validated against the fixed vocabulary + positions

  ConstructedTargets* = object
    symbols*: seq[string]
    allowBare*: bool

  SubjectIntake* = object
    ## Explicit intake marking for a subject whose declared symbol kind is
    ## outside the routine extraction subset (e.g. a `template`). The closed
    ## schema is `{"mode":"constructed-only","declaredKinds":{"<symbol>":"<kind>"}}`;
    ## absent = the default routine intake. A declared kind is a closed
    ## non-routine spelling; constructed carriers are the only semantics the
    ## subject symbol receives, and no canonical seal is ever fabricated.
    mode*: string
    declaredKinds*: seq[tuple[symbol, kind: string]]

  RegistryEntry* = object
    specRelPath*: string       ## normalized relative path under specDir (log/evidence identity)
    specId*: string            ## document label (NOT the computed SpecID — specIdentity)
    specDigest*: string        ## canonical content digest (`specIdentity` of the document:
                               ## H(sorted canonicalSpecIR | origin | ruleVersion)) — the
                               ## submission-authority binding (submitted spec digest must
                               ## equal the adopted entry digest)
    ruleId*: string            ## carried; never dispatched on (preserves today's semantics)
    precedence*: int           ## lower = earlier in the dispatch cascade
    presence*: PresencePolicy
    capability*: ExternalSubjectCapability
    governedModule*: string    ## envelope-derived governed module (overlap rule + pin wiring)
    governedSymbols*: seq[string]
    governedBlobSha256*: string ## "" = the payload declares no subject blob pin
    constructed*: Option[ConstructedTargets]
    subjectIntake*: Option[SubjectIntake]
    replay*: Option[ReplaySpec]
    raw*: JsonNode             ## the full document; adapters validate their payload
                               ## from THIS node only (no second semantic source)

  ExternalSubjectRegistry* = object
    entries*: seq[RegistryEntry] ## sorted by (precedence, specRelPath) — total, deterministic

# ---------------------------------------------------------------------------
# The CLOSED replay-template registry (§1.5 rule 1)
# ---------------------------------------------------------------------------
# The template bodies live ONLY here (engine-owned). A spec document names a
# templateId; it never carries harness source. The legacy engine consts die
# at their lane's flip PR (bv in PR-1, d2 in PR-2 — the unit test pins each
# body as the literal the retired const held). Placeholders are the
# counterexample_replay consts (one shared definition with the renderer).

const replayTemplateD2GateRejectV1* = "import " & ReplayModulePlaceholder & "\n" &
  "var observedReject = false\n" &
  "try:\n" &
  "  discard Toml.decode(\"k = \\\"a\" & chr(" & ReplayValuePlaceholder & ") & \"b\\\"\", TomlValueRef)\n" &
  "except TomlError:\n" &
  "  observedReject = true\n" &
  "echo \"" & ReplayBeginMarker & "\"\n" &
  "echo $observedReject\n" &
  "echo \"" & ReplayEndMarker & "\"\n"
  ## raise-bool: echoes true iff the original decoder RAISED on a document
  ## embedding the raw byte chr(<lit>). The sole d2 harness body since the
  ## PR-2 lane flip (the engine stamps it via
  ## `replayTemplate(D2AgentReplayTemplateId)`).

const replayTemplateBvSliceLenV1* = "import " & ReplayModulePlaceholder & "\n" &
  "var bv = BytesView.init(@[byte 1, 2, 3, 4, 5, 6])\n" &
  "echo \"" & ReplayBeginMarker & "\"\n" &
  "echo $(bv.toOpenArray(1, " & ReplayValuePlaceholder & ").len)\n" &
  "echo \"" & ReplayEndMarker & "\"\n"
  ## single-call-int: echoes the integer result of ONE call through the
  ## subject's public API. The sole bv harness body since the PR-1 lane flip
  ## (the engine stamps it via `replayTemplate(BvSliceLenReplayTemplateId)`).

const replayTemplateSingleCallBoolV1* = "import " & ReplayModulePlaceholder & "\n" &
  "echo \"" & ReplayBeginMarker & "\"\n" &
  "echo $(gateAccept(" & ReplayValuePlaceholder & "))\n" &
  "echo \"" & ReplayEndMarker & "\"\n"
  ## single-call-bool: echoes the bool result of ONE call (no exception
  ## coupling). v2 declares the kind for the P0-1 test overlay only — no
  ## production lane uses it yet (REGISTRY_SPEC §1.5).

const replayTemplateErrorsClassV1* = "import " & ReplayModulePlaceholder & "\n" &
  "let r = RpcResponseError.new(" & ReplayValuePlaceholder & ", \"m\")\n" &
  "var leafCount = 0\n" &
  "var observed = -1\n" &
  ReplayTagMatrixPlaceholder & "\n" &
  "echo \"" & ReplayBeginMarker & "\"\n" &
  "echo $observed\n" &
  "echo \"" & ReplayEndMarker & "\"\n"
  ## single-call-int (jrpc-errclass): calls the subject constructor ONCE with
  ## the pinned error code, then the stamped `<tags>` block — the adopted
  ## class→tag matrix, engine-stamped from the overlay's mapping at carrier
  ## synthesis (single source) — discriminates the dynamic type through the
  ## `of` matrix (leaf tags 0..7 excluding the base tag, mutually exclusive
  ## siblings), counts matches, and fails closed: no base-class hit or >= 2
  ## leaf hits → `quit 1` (abnormal exit ⇒ replay unavailable); 0 leaf hits
  ## ⇒ observed falls back to the base tag. The echoed int between the
  ## markers is the observation the postcondition `result == <tag>` is
  ## evaluated on (parseConcreteLiteral handles int, no marker-grammar
  ## extension).

const replayTemplateTicketWaitV1* = "import " & ReplayModulePlaceholder & "\n" &
  "import chronos, results\n" &
  "let axWait = " & ReplayValuePlaceholder & "\n" &
  "let axResidue = axWait - 4294967296'i64\n" &
  "let axTicketWait = Ticket(advertisement: Opt.some(@[byte 1, 2, 3]), tInit: Opt.some(1'i64), tMod: Opt.some(2'i64), tWaitFor: Opt.some(axWait.seconds))\n" &
  "let axTicketResidue = Ticket(advertisement: Opt.some(@[byte 1, 2, 3]), tInit: Opt.some(1'i64), tMod: Opt.some(2'i64), tWaitFor: Opt.some(axResidue.seconds))\n" &
  "var axObserved = axWait\n" &
  "if toBytes(axTicketWait) == toBytes(axTicketResidue):\n" &
  "  axObserved = axResidue\n" &
  "echo \"" & ReplayBeginMarker & "\"\n" &
  "echo $axObserved\n" &
  "echo \"" & ReplayEndMarker & "\"\n"
  ## single-call-int (ticket-wait): builds two Ticket values with identical
  ## advertisement/tInit/tMod whose tWaitFor is the solver's wait w and its
  ## 32-bit residue w - 2^32, calls the subject's original toBytes on both,
  ## and echoes the observed wait signal: when the signing bytes COLLIDE
  ## (the truncation defect the model claims) it echoes the residue, else w
  ## (the signing input distinguished the semantic wait value). The replay
  ## postcondition `result == w` (the spliced claim's law side, d2-agent
  ## replay-post convention) is evaluated concretely on that observation: an
  ## echoed residue violates it (rvAgree -- the defect is reproduced), an
  ## echoed w satisfies it (rvDisagree -- the subject does not truncate). The
  ## observation, not the model, decides.

proc replayTemplate*(templateId: string): Result[string, string] {.
    raises: [], axiomDecision.} =
  ## The closed template registry. Unknown id → explicit UNKNOWN error —
  ## never synthesized text.
  # case-converted: templateId
  result = if templateId == "d2-gate-reject-v1": ok(replayTemplateD2GateRejectV1)
  elif templateId == "bv-slice-len-v1": ok(replayTemplateBvSliceLenV1)
  elif templateId == "single-call-bool-v1": ok(replayTemplateSingleCallBoolV1)
  elif templateId == "errors-class-v1": ok(replayTemplateErrorsClassV1)
  elif templateId == "ticket-wait-v1": ok(replayTemplateTicketWaitV1)
  else:
    err("UNKNOWN replay templateId \"" & templateId &
      "\" — the closed registry has no such template (fail-closed)")

# ---------------------------------------------------------------------------
# Shared subject-pin byte verification (§2.4) — PR-0 wired this ONE proc into
# the registry path beside the three per-lane pin procs; PR-1/PR-2 folded the
# bv/d2 lane bodies into delegation, PR-3 the sidecar body. The byte-verify
# logic has exactly one definition from here on.
# ---------------------------------------------------------------------------

type SubjectPinMismatchWording* = enum
  ## The blob-mismatch diagnostic's subject voice. The three retired lane
  ## bodies shared every byte of the mismatch message EXCEPT the subject
  ## noun phrase (the d2/bv overlays say "the overlay … the claim"; the
  ## sidecar's adoption record says "adoption … the proposition"), and the
  ## unmodified lane suites are the byte-identity proof — so the shared proc
  ## carries both wordings, closed, and the default keeps the PR-1/PR-2
  ## messages byte-identical.
  spwOverlayPins     ## "the overlay does not bind this subject tree … the overlay pins … — the claim was not adopted for these bytes"
  spwAdoptionRecord  ## "adoption does not bind this subject tree … the adoption record pins … — the proposition was not adopted for these bytes"

const subjectPinMismatchPhrases: array[SubjectPinMismatchWording, tuple[
    binder, pinNoun, notAdopted: string]] = [
  ("the overlay does not bind this subject ",
   "the overlay pins",
   " — the claim was not adopted for these bytes"),
  ("adoption does not bind this subject ",
   "the adoption record pins",
   " — the proposition was not adopted for these bytes")]
  ## The mismatch phrases per wording, table-selected (the retired lane
  ## bodies' exact bytes; a table lookup, not a case split — the module's
  ## branch counts stay where the baseline anchors them).

proc verifySubjectBlobPin*(lane: string; moduleRelPath: string;
    expectedBlobSha256: string; subjectRoot: string;
    wording: SubjectPinMismatchWording = spwOverlayPins): Result[bool, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## ONE pin-verify generalizing verifyLibp2pBytesviewSubjectPin /
  ## verifyTomlD2AgentSubjectPin / verifySidecarSubjectPin (the common
  ## logic those three share verbatim). `lane` feeds only the error-message
  ## prefix; `wording` selects the mismatch subject voice (default = the
  ## overlay wording the d2/bv lanes and the registry tests pin), preserving
  ## every lane's diagnostic byte-for-byte.
  ##   module absent under subjectRoot → ok(false) (binding inert on trees
  ##                                     it does not govern)
  ##   unreadable                      → err (fail-closed)
  ##   sha256Hex(bytes) != expected    → err (blob mismatch — not adopted
  ##                                     for these bytes)
  ##   else                            → ok(true)
  let moduleAbs = subjectRoot / moduleRelPath
  if not fileExists(moduleAbs):
    return ok(false)
  var bytes = ""
  try:
    bytes = readFile(moduleAbs)
  except CatchableError as e:
    return err(lane & " subject pin: the governed module exists but is " &
      "unreadable (fail-closed): " & moduleAbs & ": " & e.msg)
  let measured = sha256Hex(bytes)
  if measured != expectedBlobSha256:
    let phrases = subjectPinMismatchPhrases[wording]
    return err(lane & " subject pin: " & phrases.binder &
      "tree (blob mismatch): " & moduleAbs & " hashes to " & measured &
      ", " & phrases.pinNoun & " " & expectedBlobSha256 & phrases.notAdopted)
  ok(true)

# ---------------------------------------------------------------------------
# Shared subject-pin/ownership/carrier validation kit (§3.7) — the d2/bv
# validator trios were ~199 duplicated lines; the d2 copy folds here at its
# flip PR (PR-2) and the lane validator delegates. The carrier half is
# parameterized by the required carrier-name pair — the only difference
# between the d2 and bv copies — so every rejection message stays
# byte-identical to the retired per-lane bodies. Each still-unflipped
# lane's own copy stays byte-untouched until its flip PR absorbs it.
# ---------------------------------------------------------------------------

proc validateSubjectPinObject(subject: JsonNode): Result[
    tuple[modulePath: string; symbols: seq[string]; blobSha256: string],
    string] {.raises: [].} =
  ## Fail-closed subject pin: module + symbols, and the exact-commit binding
  ## fields (repository, commit, sourceLines, blobSha256) present and
  ## well-formed — the claim names ONE immutable subject state.
  if subject.isNil or subject.kind != JObject:
    return err("spec overlay: subject object required")
  let modulePath = subject{"module"}.getStr("")
  let symbolsNode = subject{"symbols"}
  if modulePath.len == 0 or symbolsNode.isNil or symbolsNode.kind != JArray or
      symbolsNode.len < 1:
    return err("spec overlay: subject.module and >= 1 subject.symbols required")
  var symbols: seq[string]
  for s in symbolsNode:
    if s.kind != JString or s.getStr("").len == 0:
      return err("spec overlay: subject.symbols entries must be non-empty strings")
    symbols.add(s.getStr(""))
  for field in ["repository", "commit", "sourceLines"]:
    if subject{field}.getStr("").len == 0:
      return err("spec overlay: subject." & field & " is required (exact-commit pin)")
  let blob = subject{"blobSha256"}.getStr("")
  if blob.len != 64 or not blob.allCharsInSet(
      {'0'..'9', 'a'..'f', 'A'..'F'}):
    return err("spec overlay: subject.blobSha256 must be a 64-hex digest")
  ok((modulePath, symbols, blob))

proc validateOwnershipObject*(node: JsonNode): Result[void, string] {.raises: [].} =
  ## Fail-closed adoption record: the adopted-content provenance and the
  ## adoption act must both be named — an overlay without them would claim
  ## verified-by-nobody content.
  let owner = node{"claimOwnership"}
  if owner.isNil or owner.kind != JObject:
    return err("spec overlay: claimOwnership object required")
  for field in ["owner", "contract", "adoptionRef", "provenance"]:
    if owner{field}.getStr("").len == 0:
      return err("spec overlay: claimOwnership." & field & " is required " &
        "(adoption authority record)")
  if node{"description"}.getStr("").len == 0:
    return err("spec overlay: description is required (the claim's prose)")
  for field in ["semanticCaveats", "nonClaims"]:
    let arr = node{field}
    if arr.isNil or arr.kind != JArray or arr.len < 1:
      return err("spec overlay: " & field & " must be a non-empty array")
    for e in arr:
      if e.kind != JString or e.getStr("").len == 0:
        return err("spec overlay: " & field & " entries must be non-empty strings")
  Result[void, string](ok: true)

proc validateCarrierPair(node: JsonNode; defectCarrierName,
    controlCarrierName: string): Result[tuple[
    defectSymbol, defectLines, controlSymbol, controlLines: string], string] {.
    raises: [].} =
  ## Fail-closed carrier grounding: exactly one defect and one control
  ## carrier, named by the binding's kernel names (the parameters — the
  ## lane's carrier-name consts), each with a non-empty grounding symbol +
  ## lines. The clause semantics live only in canonicalSpecIR — this block
  ## is provenance metadata, and the validator requires the two blocks to
  ## name the SAME carriers (no second semantic source).
  let carriers = node{"carriers"}
  if carriers.isNil or carriers.kind != JArray or carriers.len != 2:
    return err("spec overlay: exactly 2 carriers (defect + control) required")
  var seen: array[2, bool]
  var defectSymbol, defectLines, controlSymbol, controlLines = ""
  for c in carriers:
    if c.kind != JObject:
      return err("spec overlay: carrier entries must be objects")
    let name = c{"name"}.getStr("")
    let kind = c{"kind"}.getStr("")
    let gs = c{"groundingSymbol"}.getStr("")
    let gl = c{"groundingLines"}.getStr("")
    if gs.len == 0 or gl.len == 0:
      return err("spec overlay: carrier " & name &
        " needs groundingSymbol and groundingLines")
    if c{"grounding"}.getStr("").len == 0:
      return err("spec overlay: carrier " & name & " needs a grounding note")
    # case-converted: kind
    if kind == "defect":
      if name != defectCarrierName:
        return err("spec overlay: the defect carrier must be named " &
          defectCarrierName)
      if seen[0]:
        return err("spec overlay: duplicate defect carrier")
      seen[0] = true
      defectSymbol = gs
      defectLines = gl
    elif kind == "control":
      if name != controlCarrierName:
        return err("spec overlay: the control carrier must be named " &
          controlCarrierName)
      if seen[1]:
        return err("spec overlay: duplicate control carrier")
      seen[1] = true
      controlSymbol = gs
      controlLines = gl
    else:
      return err("spec overlay: carrier kind must be defect or control")
  if not (seen[0] and seen[1]):
    return err("spec overlay: exactly one defect and one control carrier required")
  ok((defectSymbol, defectLines, controlSymbol, controlLines))

proc entryFor*(reg: ExternalSubjectRegistry;
    capability: ExternalSubjectCapability): Option[RegistryEntry] {.raises: [].} =
  ## Direct-consumer accessor (probeSubjectIdentity / buildBugVerdictDisplayJson
  ## rewire at their flip PR). Returns the FIRST entry with the capability in
  ## (precedence, specRelPath) order. PR-0 note: two body-carry lanes exist
  ## (sidecar prec 10, cout prec 20) — consumers that need one specific
  ## payload must discriminate on the payload (raw node), which is what the
  ## §2.8 rewiring does; this accessor alone cannot.
  for entry in reg.entries:
    if entry.capability == capability:
      return some(entry)
  none(RegistryEntry)

func normalizedRelativePath(path: string): string {.raises: [].} =
  ## Forward slashes, no `./` — the enumeration identity for logs/evidence.
  ## The PR-0 enumeration is the specDir's immediate children, so the
  ## normalized relative path is the final path component (raise-free).
  let rel = lastPathPart(path).replace('\\', '/')
  if rel.startsWith("./"): rel[2 ..^ 1] else: rel

# ---------------------------------------------------------------------------
# Envelope parsing helpers — every rejection names the rule (fail-closed)
# ---------------------------------------------------------------------------

func isHexDigest(s: string; length: int): bool {.raises: [].} =
  s.len == length and s.allCharsInSet({'0'..'9', 'a'..'f', 'A'..'F'})

func parseCapabilityTag(s: string): Option[ExternalSubjectCapability] {.raises: [].} =
  ## The closed 5-kind discriminator. Any other value names a claim this
  ## engine version cannot state → explicit UNKNOWN (same posture as
  ## SidecarGrammarV1).
  # case-converted: s
  result = if s == $capConstructedGate: some(capConstructedGate)
  elif s == $capArithmeticLaw: some(capArithmeticLaw)
  elif s == $capBodyCarry: some(capBodyCarry)
  elif s == $capTermSplice: some(capTermSplice)
  elif s == $capBetaComposition: some(capBetaComposition)
  elif s == $capJrpcErrclass: some(capJrpcErrclass)
  elif s == $capTicketWait: some(capTicketWait)
  else: none(ExternalSubjectCapability)

func parsePresenceTag(s: string): Option[PresencePolicy] {.raises: [].} =
  # case-converted: s
  result = if s == $ppMandatory: some(ppMandatory)
  elif s == $ppOptional: some(ppOptional)
  else: none(PresencePolicy)

func parseObservationTag(s: string): Option[ReplayObservationKind] {.raises: [].} =
  ## The CLOSED 3-kind grammar (§1.5). `write-read-roundtrip` is the named
  ## FUTURE kind — a v2 document declaring it gets the explicit UNKNOWN
  ## error like any other unknown kind.
  # case-converted: s
  result = if s == $obsRaiseBool: some(obsRaiseBool)
  elif s == $obsSingleCallInt: some(obsSingleCallInt)
  elif s == $obsSingleCallBool: some(obsSingleCallBool)
  else: none(ReplayObservationKind)

func derivedReplayImportModule(capability: ExternalSubjectCapability;
    modulePath: string): Result[string, string] {.raises: [].} =
  ## The §1.6 derivation, recomputed from subject.module: constructed-gate →
  ## the module's parent directory (toml_serialization/lexer.nim →
  ## toml_serialization); arithmetic-law → the module path without its
  ## extension (libp2p/utils/bytesview.nim → libp2p/utils/bytesview).
  # case-converted: capability
  if capability == capConstructedGate:
    let dir = splitFile(modulePath).dir
    if dir.len == 0 or dir == ".":
      err("subject.module must name a module inside a package directory " &
        "(replay import derivation): " & modulePath)
    else:
      ok(dir.lastPathPart())
  elif capability == capArithmeticLaw:
    let parts = splitFile(modulePath)
    if parts.name.len == 0:
      err("subject.module must name a Nim module file (replay import derivation): " &
        modulePath)
    elif parts.dir.len == 0 or parts.dir == ".":
      ok(parts.name)
    else:
      ok(parts.dir / parts.name)
  elif capability == capJrpcErrclass:
    # The errclass subject module IS the public API surface (json_rpc/errors.nim
    # exports `new` directly), so the harness imports the module itself — the
    # path-minus-extension derivation, same shape as arithmetic-law.
    let parts = splitFile(modulePath)
    if parts.name.len == 0:
      err("subject.module must name a Nim module file (replay import derivation): " &
        modulePath)
    elif parts.dir.len == 0 or parts.dir == ".":
      ok(parts.name)
    else:
      ok(parts.dir / parts.name)
  elif capability == capTicketWait:
    # The ticket-wait subject module IS the public API surface (kademlia
    # protobuf.nim exports `toBytes` and `Ticket` directly), so the harness
    # imports the module itself -- the path-minus-extension derivation, same
    # shape as arithmetic-law.
    let parts = splitFile(modulePath)
    if parts.name.len == 0:
      err("subject.module must name a Nim module file (replay import derivation): " &
        modulePath)
    elif parts.dir.len == 0 or parts.dir == ".":
      ok(parts.name)
    else:
      ok(parts.dir / parts.name)
  else:
    err("capability " & $capability & " stamps no replay harness in v2 — " &
      "a replay block is a load error here")

func declaredSlotsValid(kind: ReplayObservationKind; slots: seq[string];
    reason: var string): bool {.raises: [].} =
  ## Position-constrained slot vocabulary: exactly ["<module>", "<lit>"] —
  ## the kind's declared positions in v2. `<expr>` has NO v2 position
  ## (reserved for VS-3); any unknown token, wrong count or wrong order is
  ## an explicit `illegal slot` error (§1.5 rule 2).
  let declared = @["<module>", "<lit>"]
  for tok in slots:
    if tok == reservedExprSlot:
      reason = "illegal slot \"" & reservedExprSlot &
        "\" — reserved vocabulary, no v2 position"
      return false
    if tok notin declared:
      reason = "illegal slot \"" & tok & "\""
      return false
  if slots != declared:
    reason = "replay.observation.slots for " & $kind &
      " must be exactly [\"<module>\", \"<lit>\"] (declared positions)"
    return false
  true

func templateBodyStructurallyValid(body: string; templateId: string;
    reason: var string): bool {.raises: [].} =
  ## Structural anti-injection checks on the ENGINE-OWNED template body:
  ## no `<expr>` anywhere; the `<module>` and `<lit>` placeholders each
  ## occur exactly once (the renderer's contract).
  if body.contains(reservedExprSlot):
    reason = "replay template \"" & templateId & "\" contains " &
      reservedExprSlot & " — reserved vocabulary, a v2 template must not"
    return false
  if body.count(ReplayModulePlaceholder) != 1:
    reason = "replay template \"" & templateId & "\" must contain " &
      ReplayModulePlaceholder & " exactly once (leading import slot)"
    return false
  if body.count(ReplayValuePlaceholder) != 1:
    reason = "replay template \"" & templateId & "\" must contain " &
      ReplayValuePlaceholder & " exactly once (observed-call argument slot)"
    return false
  true

func validateSubjectSymbolKinds(subject: JsonNode;
    symbols: seq[string]): Result[void, string] {.raises: [].} =
  ## Optional declared `subject.symbolKinds` map (capability disclosure input:
  ## the subject.symbols names mapped to their Nim declaration keywords). Fail-
  ## closed when present: it must be a JSON object mapping EXACTLY the declared
  ## subject.symbols entries, one-to-one, to a keyword of the closed pre-sieve
  ## vocabulary (symbolRoutineKeywords / symbolNonRoutineKeywords, shared from
  ## core/parser_utils). Absent means undeclared (the capability projection
  ## discloses null, never an invented reachability).
  let kindsNode = subject{"symbolKinds"}
  if kindsNode.isNil:
    return Result[void, string](ok: true)
  if kindsNode.kind != JObject:
    return err("subject.symbolKinds must be a JSON object mapping the declared " &
      "subject.symbols entries to declaration keywords")
  if kindsNode.len != symbols.len:
    return err("subject.symbolKinds must map exactly the declared " &
      "subject.symbols entries (" & $kindsNode.len & " kinds for " &
      $symbols.len & " symbols)")
  for sym in symbols:
    let kindNode = kindsNode{sym}
    if kindNode.isNil:
      return err("subject.symbolKinds is missing declared subject symbol \"" &
        sym & "\"")
    if kindNode.kind != JString:
      return err("subject.symbolKinds[\"" & sym & "\"] must be a string")
    if classifySymbolKeyword(kindNode.getStr("")).isNone:
      return err("UNKNOWN subject.symbolKinds[\"" & sym &
        "\"] declaration keyword \"" & kindNode.getStr("") &
        "\" — closed vocabulary: " &
        symbolRoutineKeywords.join(", ") & ", " &
        symbolNonRoutineKeywords.join(", "))
  Result[void, string](ok: true)

func extractGoverned(raw: JsonNode;
    module: var string; symbols: var seq[string]; blob: var string): Result[void, string] {.
    raises: [].} =
  ## The entry's governed (module, symbol) set + declared blob pin, from the
  ## payload shape: an adoption record governs its adoption.subject key; a
  ## subject object governs subject.module + subject.symbols. The blob is
  ## read from wherever the payload declares it (subject.blobSha256 or
  ## adoption.subject.blobSha256) and format-checked at load when present.
  let adoptionSubject = raw{"adoption"}{"subject"}
  if not adoptionSubject.isNil and adoptionSubject.kind == JObject:
    module = adoptionSubject{"module"}.getStr("")
    let symbol = adoptionSubject{"symbol"}.getStr("")
    if module.len == 0 or symbol.len == 0:
      return err("adoption.subject.module and adoption.subject.symbol are required")
    symbols = @[symbol]
    blob = adoptionSubject{"blobSha256"}.getStr("")
  else:
    let subject = raw{"subject"}
    if subject.isNil or subject.kind != JObject:
      return err("subject object required")
    module = subject{"module"}.getStr("")
    let symbolsNode = subject{"symbols"}
    if module.len == 0 or symbolsNode.isNil or symbolsNode.kind != JArray or
        symbolsNode.len < 1:
      return err("subject.module and >= 1 subject.symbols required")
    for s in symbolsNode:
      if s.kind != JString or s.getStr("").len == 0:
        return err("subject.symbols entries must be non-empty strings")
      symbols.add(s.getStr(""))
    let kindsRes = validateSubjectSymbolKinds(subject, symbols)
    if kindsRes.isErr():
      return err(kindsRes.error)
    blob = subject{"blobSha256"}.getStr("")
  if blob.len > 0 and not isHexDigest(blob, 64):
    return err("malformed pin: subject blobSha256 must be a 64-hex digest, got " &
      $blob.len & " chars")
  Result[void, string](ok: true)

func compatLaneEnvelopeProjection(raw: JsonNode): Result[
    tuple[capability: ExternalSubjectCapability, presence: PresencePolicy,
      precedence: int], string] {.raises: [].} =
  ## PR-0 TRANSITIONAL compatibility mapping (deleted when the six
  ## config/spec documents carry the v2 envelope keys): classifies a
  ## lane-shaped payload by deterministic content discriminators and
  ## derives the (capability, presencePolicy, precedence) triple the
  ## audit-verified lane table pins (REGISTRY_SPEC §1.2-§1.4). The
  ## discriminators are payload-shape facts, not names:
  ##   adoption object              → body-carry, optional, 10 (sidecar)
  ##   claimConstant object         → body-carry, mandatory, 20 (C_out)
  ##   theorem + a ` mod ` clause   → term-splice, mandatory, 40 (rem)
  ##   theorem (no mod clause)      → beta-composition, mandatory, 30 (sizing)
  ##   carriers + a ` != ` clause   → constructed-gate, optional, 50 (d2)
  ##   carriers (no ` != ` clause)  → arithmetic-law, optional, 60 (bv)
  ## No discriminator matches → explicit UNKNOWN error (fail-closed).
  let irNode = raw{"canonicalSpecIR"}
  var clauses: seq[string]
  if not irNode.isNil and irNode.kind == JArray:
    for c in irNode:
      if c.kind == JString:
        clauses.add(c.getStr(""))
  var hasModClause = false
  var hasExclusionClause = false
  for clause in clauses:
    if clause.contains(" mod "): hasModClause = true
    if clause.contains(" != "): hasExclusionClause = true
  if not raw{"adoption"}.isNil and raw{"adoption"}.kind == JObject:
    ok((capBodyCarry, ppOptional, 10))
  elif not raw{"claimConstant"}.isNil and raw{"claimConstant"}.kind == JObject:
    ok((capBodyCarry, ppMandatory, 20))
  elif not raw{"carriers"}.isNil and raw{"carriers"}.kind == JArray:
    if hasExclusionClause:
      ok((capConstructedGate, ppOptional, 50))
    else:
      ok((capArithmeticLaw, ppOptional, 60))
  elif not raw{"theorem"}.isNil and raw{"theorem"}.kind == JObject:
    if hasModClause:
      ok((capTermSplice, ppMandatory, 40))
    else:
      ok((capBetaComposition, ppMandatory, 30))
  else:
    err("UNKNOWN capability — no v2 envelope key and no lane-shaped payload " &
      "discriminator (adoption/claimConstant/carriers/theorem) found; the " &
      "compatibility mapping refuses to guess (fail-closed)")

func constructedCarrierEnvelopeProblem(raw: JsonNode;
    capability: ExternalSubjectCapability): string {.raises: [].} =
  ## #1173: a capability that synthesizes constructed carriers MUST carry an
  ## explicit model caveat (semanticCaveats), nonClaims, and a replay contract.
  ## A constructed model can never be presented as source extraction; missing
  ## any of the three fails the registry load closed.
  if capability notin {capConstructedGate, capArithmeticLaw, capJrpcErrclass,
      capTicketWait}:
    return ""
  let caveats = raw{"semanticCaveats"}
  if caveats.isNil or caveats.kind != JArray or caveats.len < 1:
    return "constructed capability " & $capability &
      " requires non-empty semanticCaveats (explicit model caveat)"
  for c in caveats:
    if c.kind != JString or c.getStr("").len == 0:
      return "constructed capability " & $capability &
        " semanticCaveats entries must be non-empty strings"
  let nonClaims = raw{"nonClaims"}
  if nonClaims.isNil or nonClaims.kind != JArray or nonClaims.len < 1:
    return "constructed capability " & $capability &
      " requires non-empty nonClaims"
  for n in nonClaims:
    if n.kind != JString or n.getStr("").len == 0:
      return "constructed capability " & $capability &
        " nonClaims entries must be non-empty strings"
  let replayNode = raw{"replay"}
  if replayNode.isNil or replayNode.kind != JObject:
    return "constructed capability " & $capability &
      " requires a replay contract (replay object)"
  ""

func parseConstructedTargetsEnvelope(raw: JsonNode;
    capability: ExternalSubjectCapability): Result[Option[ConstructedTargets], string] {.
    raises: [].} =
  ## Constructed-IR targets (REGISTRY_SPEC section 1.1): only the constructed-carrier
  ## capabilities may declare them, and they must name exactly the payload's
  ## carriers (no second semantic source).
  var constructedOpt = none(ConstructedTargets)
  let constructedNode = raw{"constructedIrTargets"}
  if not constructedNode.isNil and constructedNode.kind == JObject:
    if capability notin {capConstructedGate, capArithmeticLaw, capJrpcErrclass, capTicketWait}:
      return err("constructedIrTargets declared for capability " & $capability &
        " which synthesizes no constructed carriers in v2")
    let symbolsNode = constructedNode{"symbols"}
    if symbolsNode.isNil or symbolsNode.kind != JArray or symbolsNode.len < 1:
      return err("constructedIrTargets.symbols must be a non-empty array")
    var targetSymbols: seq[string] = @[]
    for s in symbolsNode:
      if s.kind != JString or s.getStr("").len == 0:
        return err("constructedIrTargets.symbols entries must be non-empty strings")
      targetSymbols.add(s.getStr(""))
    for i in 0 ..< targetSymbols.len:
      for j in (i + 1) ..< targetSymbols.len:
        if targetSymbols[i] == targetSymbols[j]:
          return err("constructedIrTargets.symbols must be distinct, got duplicate \"" &
            targetSymbols[i] & "\"")
    var allowBare = false
    let allowBareNode = constructedNode{"allowBare"}
    if not allowBareNode.isNil:
      if allowBareNode.kind != JBool:
        return err("constructedIrTargets.allowBare must be a boolean")
      allowBare = allowBareNode.getBool()
    var carrierNames: seq[string] = @[]
    let carriersNode = raw{"carriers"}
    if not carriersNode.isNil and carriersNode.kind == JArray:
      for c in carriersNode:
        if c.kind != JObject:
          return err("carriers entries must be objects")
        carrierNames.add(c{"name"}.getStr(""))
    var sortedTargets = targetSymbols
    var sortedCarriers = carrierNames
    sortedTargets.sort()
    sortedCarriers.sort()
    if sortedTargets != sortedCarriers:
      return err("constructedIrTargets.symbols must equal the payload carriers " &
        "[\"" & carrierNames.join("\", \"") & "\"], got [\"" &
        targetSymbols.join("\", \"") & "\"]")
    constructedOpt = some(ConstructedTargets(
      symbols: targetSymbols, allowBare: allowBare))
  ok(constructedOpt)

const subjectIntakeNonRoutineKinds = ["template", "macro", "type", "const",
  "var", "let"]
  ## Closed set of non-routine declaration kinds that may be explicitly
  ## admitted as constructed-only. Routine kinds (proc/func/method/iterator/
  ## converter) are never accepted here - they need no constructed admission.

func subjectIntakeEnvelopeProblem(raw: JsonNode;
    capability: ExternalSubjectCapability;
    governedSymbols: seq[string]): Result[Option[SubjectIntake], string] {.
    raises: [].} =
  ## Validate the optional additive `subjectIntake` block at envelope load:
  ## closed key set, only the `constructed-only` mode, constructed-carrier
  ## capability required (with declared constructed targets), declared
  ## symbols must be governed subject symbols, and declared kinds must be in
  ## the closed non-routine set. Absent block -> none (default routine intake).
  let node = raw{"subjectIntake"}
  if node.isNil:
    return ok(none(SubjectIntake))
  if node.kind != JObject:
    return err("subjectIntake must be an object")
  for key in node.keys:
    if key notin ["mode", "declaredKinds"]:
      return err("subjectIntake: unexpected key '" & key &
        "' (closed schema: mode, declaredKinds)")
  let mode = node{"mode"}.getStr("")
  if mode != "constructed-only":
    return err("subjectIntake.mode must be 'constructed-only', got \"" &
      mode & "\"")
  if capability notin {capConstructedGate, capArithmeticLaw,
      capJrpcErrclass, capTicketWait}:
    return err("subjectIntake declared for capability " & $capability &
      " which synthesizes no constructed carriers")
  # The constructed-carrier capability is the authority for the marking; a
  # compatibility-projected document carries no v2 constructedIrTargets key
  # but still names a constructed-capable lane.
  let kindsNode = node{"declaredKinds"}
  if kindsNode.isNil or kindsNode.kind != JObject or kindsNode.len < 1:
    return err("subjectIntake.declaredKinds must be a non-empty object")
  var pairs: seq[tuple[symbol, kind: string]] = @[]
  for sym, kindVal in kindsNode:
    if sym notin governedSymbols:
      return err("subjectIntake.declaredKinds names '" & sym &
        "' which is not a governed subject symbol")
    if kindVal.kind != JString:
      return err("subjectIntake.declaredKinds['" & sym &
        "'] must be a string declaration kind")
    let kind = kindVal.getStr("")
    if kind notin subjectIntakeNonRoutineKinds:
      return err("subjectIntake.declaredKinds['" & sym & "'] kind '" & kind &
        "' is not a non-routine declaration kind (" &
        subjectIntakeNonRoutineKinds.join(", ") & ")")
    pairs.add((symbol: sym, kind: kind))
  pairs.sort(proc(a, b: tuple[symbol, kind: string]): int = cmp(a.symbol, b.symbol))
  ok(some(SubjectIntake(mode: mode, declaredKinds: pairs)))

proc unmarkedNonRoutineSubjectProblem(entry: RegistryEntry;
    subjectRoot: string): string {.raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Run-prep intake validation against the ACTUAL subject source: parse the
  ## governed module (when present under the subject root) and check every
  ## governed subject symbol's declaration kind. An unmarked entry whose
  ## symbol is a non-routine declaration fails intake naming the kind
  ## (`UNSUPPORTED_SUBJECT_SYMBOL_KIND(<kind>)`), never degrading at runtime;
  ## a marked constructed-only entry must match its declared kinds exactly.
  ## A module absent under the root is the already-logged inert binding (no
  ## source to check) and a symbol absent from parsed source is not this
  ## check's rejection (the pin/extraction path owns missing symbols).
  if entry.governedModule.len == 0: return ""
  let moduleAbs = subjectRoot / entry.governedModule
  if not fileExists(moduleAbs): return ""
  var src = ""
  try:
    src = readFile(moduleAbs)
  except CatchableError:
    return ""
  let ast = parseStringAST(src)
  if ast.isNil: return ""
  for sym in entry.governedSymbols:
    let actualKind = findDeclarationKindP(ast, sym)
    if actualKind.len == 0: continue
    if entry.subjectIntake.isSome:
      let intake = entry.subjectIntake.get
      var declared = ""
      for pair in intake.declaredKinds:
        if pair.symbol == sym:
          declared = pair.kind
          break
      if declared.len == 0 or declared != actualKind:
        return "UNSUPPORTED_SUBJECT_SYMBOL_KIND(" & actualKind & "): symbol '" &
          entry.governedModule & "::" & sym & "' is declared as " & actualKind &
          " but subjectIntake declared '" & declared &
          "' (fail-closed: intake marking disagrees with subject source)"
    elif actualKind in subjectIntakeNonRoutineKinds:
      return "UNSUPPORTED_SUBJECT_SYMBOL_KIND(" & actualKind & "): symbol '" &
        entry.governedModule & "::" & sym & "' is declared as " & actualKind &
        " (outside the routine extraction subset; admit explicitly with " &
        "subjectIntake mode constructed-only)"
  ""

proc validateSubjectIntakeAgainstSource*(entries: seq[RegistryEntry];
    subjectRoot: string): Result[void, string] {.raises: [].} =
  ## Run-prep source check for every registry entry (shared by the engine):
  ## fail-closed on the first intake violation, deterministic registry order.
  for entry in entries:
    let problem = unmarkedNonRoutineSubjectProblem(entry, subjectRoot)
    if problem.len > 0:
      return err(entry.specRelPath & ": subject intake rejected: " & problem)
  Result[void, string](ok: true)

func envelopeEntryForNode(specRelPath: string; raw: JsonNode): Result[RegistryEntry, string] {.
    raises: [].} =
  ## One document → one envelope entry (§2.3 rules, in document order).
  # Authority first: the soExplicit pin runs at envelope level, exactly as
  # every legacy loader funnels through it.
  let specRes = explicitSpecFromOverlay(raw)
  if specRes.isErr():
    return err("spec overlay rejected: " & specRes.error)
  let specId = raw{"specId"}.getStr("")
  if specId.len == 0:
    return err("specId is required (document label)")
  # Capability: strict v2 key, else the PR-0 compat projection.
  var capability: ExternalSubjectCapability
  var presence: PresencePolicy
  var precedence = 0
  let capabilityNode = raw{"capability"}
  if capabilityNode.isNil:
    let compat = compatLaneEnvelopeProjection(raw)
    if compat.isErr():
      return err(compat.error)
    capability = compat.value.capability
    presence = compat.value.presence
    precedence = compat.value.precedence
  else:
    if capabilityNode.kind != JString:
      return err("capability must be a string")
    let capParsed = parseCapabilityTag(capabilityNode.getStr(""))
    if capParsed.isNone:
      return err("UNKNOWN capability \"" & capabilityNode.getStr("") &
        "\" -- the closed discriminator has 7 kinds (constructed-gate, " &
        "arithmetic-law, body-carry, term-splice, beta-composition, " &
        "jrpc-errclass, ticket-wait)")
    capability = capParsed.get
    let presenceNode = raw{"presencePolicy"}
    if presenceNode.isNil or presenceNode.kind != JString:
      return err("presencePolicy is required (mandatory | optional)")
    let presenceParsed = parsePresenceTag(presenceNode.getStr(""))
    if presenceParsed.isNone:
      return err("UNKNOWN presencePolicy \"" & presenceNode.getStr("") &
        "\" — must be mandatory | optional")
    presence = presenceParsed.get
    let precedenceNode = raw{"precedence"}
    if precedenceNode.isNil or precedenceNode.kind != JInt:
      return err("precedence must be a JSON integer")
    precedence = precedenceNode.getInt()
    if precedence < 0:
      return err("precedence must be >= 0, got " & $precedence)
  if not capabilityNode.isNil:
    let constructedProblem = constructedCarrierEnvelopeProblem(raw, capability)
    if constructedProblem.len > 0:
      return err(constructedProblem)
  # Governed set + pin format (before the cross-checks that need it).
  var governedModule = ""
  var governedSymbols: seq[string] = @[]
  var governedBlob = ""
  let governedRes = extractGoverned(raw, governedModule, governedSymbols,
    governedBlob)
  if governedRes.isErr():
    return err(governedRes.error)
  # Replay envelope (§1.5-§1.6) — only the two harness-stamping capabilities
  # may declare one in v2.
  var replayOpt = none(ReplaySpec)
  let replayNode = raw{"replay"}
  if not replayNode.isNil and replayNode.kind == JObject:
    if capability notin {capConstructedGate, capArithmeticLaw, capJrpcErrclass, capTicketWait}:
      return err("replay declared for capability " & $capability &
        " which stamps no replay harness in v2")
    let templateId = replayNode{"templateId"}.getStr("")
    let templateRes = replayTemplate(templateId)
    if templateRes.isErr():
      return err(templateRes.error)
    var bodyReason = ""
    if not templateBodyStructurallyValid(templateRes.get, templateId, bodyReason):
      return err(bodyReason)
    let importModule = replayNode{"importModule"}.getStr("")
    if importModule.len == 0:
      return err("replay.importModule is required")
    let obsNode = replayNode{"observation"}
    if obsNode.isNil or obsNode.kind != JObject:
      return err("replay.observation object required")
    let kindNode = obsNode{"kind"}
    if kindNode.isNil or kindNode.kind != JString:
      return err("replay.observation.kind must be a string")
    let obsParsed = parseObservationTag(kindNode.getStr(""))
    if obsParsed.isNone:
      return err("unknown observation kind \"" & kindNode.getStr("") &
        "\" — the closed v2 grammar is raise-bool | single-call-int | " &
        "single-call-bool (write-read-roundtrip is a named FUTURE kind)")
    let slotsNode = obsNode{"slots"}
    if slotsNode.isNil or slotsNode.kind != JArray:
      return err("replay.observation.slots must be an array")
    var slots: seq[string] = @[]
    for s in slotsNode:
      if s.kind != JString or s.getStr("").len == 0:
        return err("replay.observation.slots entries must be non-empty strings")
      slots.add(s.getStr(""))
    var slotReason = ""
    if not declaredSlotsValid(obsParsed.get, slots, slotReason):
      return err(slotReason)
    let derived = derivedReplayImportModule(capability, governedModule)
    if derived.isErr():
      return err(derived.error)
    if derived.get != importModule:
      return err("replay.importModule \"" & importModule &
        "\" != the recomputed derivation \"" & derived.get &
        "\" from subject.module (the statement must stay honest, §1.6)")
    replayOpt = some(ReplaySpec(
      templateId: templateId, importModule: importModule,
      observation: obsParsed.get, slots: slots))
  let constructedRes = parseConstructedTargetsEnvelope(raw, capability)
  if constructedRes.isErr():
    return err(constructedRes.error)
  let constructedOpt = constructedRes.get
  let intakeRes = subjectIntakeEnvelopeProblem(raw, capability, governedSymbols)
  if intakeRes.isErr():
    return err(intakeRes.error)
  ok(RegistryEntry(
    specRelPath: specRelPath, specId: specId,
    specDigest: specRes.value.specIdentity,
    ruleId: specRes.value.ruleId,
    precedence: precedence, presence: presence, capability: capability,
    governedModule: governedModule, governedSymbols: governedSymbols,
    governedBlobSha256: governedBlob,
    constructed: constructedOpt, subjectIntake: intakeRes.get,
    replay: replayOpt, raw: raw))

proc loadExternalSubjectRegistry*(specDir: string = defaultExternalSubjectSpecDir;
                                  overlayDir: string = ""):
    Result[ExternalSubjectRegistry, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Deterministic registry load (§2.3): enumerate `specDir` children
  ## matching `*.json` sorted by normalized relative path; parse + envelope-
  ## validate each in path order; reject duplicate specId and equal-
  ## precedence subject overlap fail-closed; return the registry sorted by
  ## (precedence, specRelPath). Same input directory ⇒ identical registry.
  ## `overlayDir` (BYOA runtime overlay seam): when non-empty, its `*.json`
  ## children shadow-merge over `specDir` BEFORE validation — a document
  ## with the same normalized relative path (the enumeration identity)
  ## replaces the committed one, new names extend the load. The envelope +
  ## duplicate-specId + overlap checks below run over the effective merged
  ## set, unchanged and fail-closed.
  ## NOTE (PR-0 divergence, documented): absence of a FILE cannot be
  ## classified here — presencePolicy travels IN the document, so an absent
  ## file has no policy to evaluate; the parity consumer compares the
  ## legacy lane outcomes against the loaded entries instead.
  if specDir.len == 0:
    # Runtime root seam (S2b): "" is the anchor-miss sentinel of the
    # `defaultExternalSubjectSpecDir` adapter (or an explicitly empty
    # argument — the same fail-closed class). Re-resolving yields the
    # precise reason; an empty specDir is NEVER walked (Q-013: walkDir on a
    # relative join would enumerate the CWD).
    let seamRes = resolveExternalSubjectSpecDir()
    return err(if seamRes.isErr(): seamRes.error
               else: "spec directory argument must not be empty (fail-closed)")
  var jsonPaths: seq[string] = @[]
  try:
    for kind, path in walkDir(specDir):
      if kind == pcFile and path.endsWith(".json"):
        jsonPaths.add(path)
  except CatchableError as e:
    return err("spec directory not readable (fail-closed): " & specDir & ": " & e.msg)
  if overlayDir.len > 0:
    try:
      for kind, path in walkDir(overlayDir):
        if kind == pcFile and path.endsWith(".json"):
          let rel = lastPathPart(path)
          var replaced = false
          for i in 0 ..< jsonPaths.len:
            if lastPathPart(jsonPaths[i]) == rel:
              jsonPaths[i] = path
              replaced = true
              break
          if not replaced:
            jsonPaths.add(path)
    except CatchableError as e:
      return err("overlay spec directory not readable (fail-closed): " &
        overlayDir & ": " & e.msg)
  jsonPaths.sort()
  var entries: seq[RegistryEntry] = @[]
  for path in jsonPaths:
    let relPath = normalizedRelativePath(path)
    var node: JsonNode
    try:
      node = parseJson(readFile(path))
    except CatchableError as e:
      return err("cannot read spec overlay " & relPath &
        " (missing, unreadable, or not valid JSON): " & e.msg)
    let entryRes = envelopeEntryForNode(relPath, node)
    if entryRes.isErr():
      return err(relPath & ": " & entryRes.error)
    let entry = entryRes.get
    for existing in entries:
      if existing.specId == entry.specId:
        return err("duplicate specId \"" & entry.specId & "\": " &
          existing.specRelPath & " and " & entry.specRelPath)
      if existing.precedence == entry.precedence:
        for sym in entry.governedSymbols:
          if entry.governedModule == existing.governedModule and
              sym in existing.governedSymbols:
            return err("same-precedence (" & $entry.precedence &
              ") subject overlap: " & existing.specRelPath & " and " &
              entry.specRelPath & " both govern " & entry.governedModule &
              "::" & sym)
    entries.add(entry)
  entries.sort(proc(a, b: RegistryEntry): int {.raises: [].} =
    var c = cmp(a.precedence, b.precedence)
    if c != 0: return c
    cmp(a.specRelPath, b.specRelPath))
  ok(ExternalSubjectRegistry(entries: entries))

proc loadRegistryEntryRaw*(specRelPath: string): Option[JsonNode] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## §2.8 direct-consumer seam for callers OUTSIDE a prepared run (the
  ## bug-verdict display suite): the entry's OWN raw document, resolved
  ## through the one deterministic registry load — no direct path read, no
  ## second semantic source. The prepared run (axiom_engine) passes
  ## `entry.raw` directly and never comes through here. Load failure or an
  ## absent document ⇒ none() — the consumers' fail-soft posture (probeOk=
  ## false / nil display block), never a fabricated payload.
  let regRes = loadExternalSubjectRegistry()
  if regRes.isErr():
    return none(JsonNode)
  for entry in regRes.get.entries:
    if entry.specRelPath == specRelPath:
      return some(entry.raw)
  none(JsonNode)

# ---------------------------------------------------------------------------
# External subject overlay lanes moved from axiom_engine (rotation batch24)
# ---------------------------------------------------------------------------
type
  SidecarSubjectPin* = object
    ## The subject pin the adoption record binds: repository identity plus
    ## module bytes at the recorded path under the subject root.
    source*: string
    module*: string
    symbol*: string
    commit*: string
    blobSha256*: string

  SidecarAdoptionRecord* = object
    ## The hash-bound adoption record. adoptedSpecHash is the SpecID
    ## (specIdentity) of the exact proposition content - recomputed at load
    ## time and compared byte-exactly. provenance preserves the content's
    ## authorship chain; authorship confers NO authority - the adoption act
    ## (this committed, hash-bound record) is the authority.
    adoptedSpecHash*: string
    adopter*: string
    adoptedAt*: string
    basis*: string
    grammarVersion*: string
    subject*: SidecarSubjectPin
    provenance*: string

type
  ExternalCandidateCensus* = ref object
    ## The one mutable accumulator the frontier eligibility gate writes to.
    ## A reference is what lets the gate keep the `proc(fnName, modulePath)`
    ## shape `selectFrontierNodes` takes while still accumulating across the
    ## frontier - a captured `var` would dangle once its factory returned.
    eligible*: seq[ExternalIrEntry]      ## candidates that passed the gate
    records*: seq[CandidateCensusRecord] ## every external candidate examined

proc isRegistryEligible*(fnName: string): bool {.raises: [].} =
  ## Registry-hit branch of the frontier gate. Strip a single trailing `*`
  ## export marker via the guarded canonical helper (a lone `"*"` operator name
  ## and empty names are left unchanged), then look the bare name up in the
  ## compile-time registry. Unknown names are not eligible.
  let bare = stripPostfixExportMarker(fnName)
  for entry in runtimeAxiomRegistry:
    if entry.name != bare or entry.irSerialized.len == 0:
      continue
    let funcDef = deserializeIRFuncDef(entry.irSerialized)
    if funcDef.name.len > 0:
      return classifyCandidateEligibility(entry, funcDef) == elProofCandidate
  false

# ---------------------------------------------------------------------------
# Base36 sizing binding overlay (docs/spec/base36_sizing_binding_contract.md)
# ---------------------------------------------------------------------------
# The out-of-tree explicit spec overlay is the only legitimate home of the
# relational sizing claim over the READ-ONLY subject tree. It is loaded here -
# the CLI layer - and any absence/parse/shape failure blocks `ax prove`
# outright (fail closed): a run that cannot establish the spec's authority
# must not silently degrade to single-symbol census behavior.

proc runtimeSpecOverlayPath*(fileName: string): Result[string, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Axiom-owned overlay path, RUNTIME-resolved through the S2b seam
  ## (`resolveExternalSubjectSpecDir`, productization contract section 1b): AXIOM_ROOT
  ## first, else the strict anchor walk from the binary - the release bundle
  ## carries config/spec under its own root, so a tree-external bundle binary
  ## resolves ITS catalog. The former compile-time `repoRootConst()` join baked
  ## the build machine's path into the bundle binary and failed every
  ## external run (ax prove exit 2 at prepareProofRun). Shared by the legacy
  ## lane loaders below (sizing, rem, d2-agent, sidecar - the registry-flipped
  ## lanes already resolve through the same seam). The subject repository
  ## stays byte-identical (Zero-Footprint).
  let dirRes = resolveExternalSubjectSpecDir()
  if dirRes.isErr():
    return err(dirRes.error)
  ok(dirRes.get / fileName)

const Base36SizingOverlayFile* = "base36_sizing_relational_spec.json"
  ## The sizing lane's catalog document - the enumeration identity under
  ## config/spec (the registry loader and this lane's legacy load name the
  ## same file).

const Base36SizingCompositeName* = "roundtrip_dec_enc"
  ## Name of the synthesized relational candidate
  ## decodedLength(encodedLength(n)) under the overlay's domain.



type
  Base36OverlayDomain* = object
    ## The synthesis-relevant projection of the overlay: which module and
    ## symbols it governs, which composition the roundtrip clause fixes
    ## (`outer(inner(v)) == v`), and the width-derived domain bound. Everything
    ## here is parsed mechanically from the overlay document - no subject
    ## names are hardcoded in the engine.
    modulePath*: string
    symbols*: seq[string]
    outerSymbol*: string  ## the roundtrip's outer call (decodedLength)
    innerSymbol*: string  ## the roundtrip's inner call (encodedLength)
    domainVar*: string    ## the clause variable the domain binds
    domainLower*: int64   ## from the "0 <= n" clause
    domainBound*: int64   ## from the "n <= <bound>" clause (64-bit fixed)

func isIdentLike(s: string): bool {.raises: [].} =
  if s.len == 0: return false
  for c in s:
    if not (c in {'a'..'z', 'A'..'Z', '0'..'9', '_'}): return false
  true

func isIntLiteral(s: string): bool {.raises: [].} =
  if s.len == 0: return false
  for c in s:
    if c notin {'0'..'9'}: return false
  true

func parseRoundtripClause(clause: string): Option[(string, string, string)] {.
    raises: [].} =
  ## "<outer>(<inner>(<v>)) == <v>" -> (outer, inner, v); none otherwise.
  let eq = clause.split("==")
  if eq.len != 2: return none((string, string, string))
  let lhs = eq[0].strip
  let rhs = eq[1].strip
  if not isIdentLike(rhs): return none((string, string, string))
  if not lhs.endsWith("))"): return none((string, string, string))
  let open1 = lhs.find('(')
  if open1 <= 0: return none((string, string, string))
  let outer = lhs[0 ..< open1].strip
  if not isIdentLike(outer): return none((string, string, string))
  let mid = lhs[(open1 + 1) ..< (lhs.len - 1)].strip
  let open2 = mid.find('(')
  if open2 <= 0: return none((string, string, string))
  if not mid.endsWith(")"): return none((string, string, string))
  let inner = mid[0 ..< open2].strip
  if not isIdentLike(inner): return none((string, string, string))
  let arg = mid[(open2 + 1) ..< (mid.len - 1)].strip
  if not isIdentLike(arg) or arg != rhs:
    return none((string, string, string))
  some((outer, inner, arg))

func parseUpperDomainClause(clause: string): Option[(string, int64)] {.raises: [].} =
  ## "<ident> <= <INT>" -> (ident, bound); none otherwise.
  let parts = clause.split("<=")
  if parts.len != 2: return none((string, int64))
  let lhs = parts[0].strip
  let rhs = parts[1].strip
  if not isIdentLike(lhs) or not isIntLiteral(rhs):
    return none((string, int64))
  let parsed = safeParseInt(rhs)
  if parsed.isOk:
    some((lhs, parsed.value.int64))
  else:
    none((string, int64))

func parseLowerDomainClause(clause: string): Option[(int64, string)] {.raises: [].} =
  ## "<INT> <= <ident>" -> (bound, ident); none otherwise.
  let parts = clause.split("<=")
  if parts.len != 2: return none((int64, string))
  let lhs = parts[0].strip
  let rhs = parts[1].strip
  if not isIntLiteral(lhs) or not isIdentLike(rhs):
    return none((int64, string))
  let parsed = safeParseInt(lhs)
  if parsed.isOk:
    some((parsed.value.int64, rhs))
  else:
    none((int64, string))

proc loadBase36OverlayDomain*(): Result[Base36OverlayDomain, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D1: read + validate the overlay. `explicitSpecFromOverlay` pins the
  ## origin to soExplicit and fails closed on anything else; the
  ## synthesis-relevant fields are parsed from the same document mechanically.
  var node: JsonNode
  let pathRes = runtimeSpecOverlayPath(Base36SizingOverlayFile)
  if pathRes.isErr():
    return err("cannot resolve the spec overlay directory (fail-closed): " &
      pathRes.error)
  let overlayPath = pathRes.get
  let nodeOpt = readJsonFile(overlayPath)
  if nodeOpt.isNone:
    return err("cannot read spec overlay " & overlayPath &
      " (missing, unreadable, or not valid JSON)")
  node = nodeOpt.get
  let specRes = explicitSpecFromOverlay(node)
  if specRes.isErr():
    return err("spec overlay rejected: " & specRes.error)
  let subject = node{"subject"}
  if subject.isNil or subject.kind != JObject:
    return err("spec overlay: subject object required")
  let modulePath = subject{"module"}.getStr("")
  let symbolsNode = subject{"symbols"}
  if modulePath.len == 0 or symbolsNode.isNil or symbolsNode.kind != JArray or
      symbolsNode.len < 2:
    return err("spec overlay: subject.module and >= 2 subject.symbols required")
  var symbols: seq[string]
  for s in symbolsNode:
    if s.kind != JString or s.getStr("").len == 0:
      return err("spec overlay: subject.symbols entries must be non-empty strings")
    symbols.add(s.getStr(""))
  var lowerOpt = none((int64, string))
  var upperOpt = none((string, int64))
  var roundtripOpt = none((string, string, string))
  for clause in specRes.value.canonicalSpecIR:
    let lowerParsed = parseLowerDomainClause(clause)
    let upperParsed = parseUpperDomainClause(clause)
    let roundtripParsed = parseRoundtripClause(clause)
    if lowerParsed.isSome:
      if lowerOpt.isSome:
        return err("spec overlay: ambiguous lower domain clause")
      lowerOpt = lowerParsed
    if upperParsed.isSome:
      if upperOpt.isSome:
        return err("spec overlay: ambiguous upper domain clause")
      upperOpt = upperParsed
    if roundtripParsed.isSome:
      if roundtripOpt.isSome:
        return err("spec overlay: ambiguous roundtrip clause")
      roundtripOpt = roundtripParsed
  if lowerOpt.isNone or upperOpt.isNone or roundtripOpt.isNone:
    return err("spec overlay: canonicalSpecIR must contain the '0 <= n', " &
      "'n <= <bound>' and '<outer>(<inner>(n)) == n' clauses")
  let (lower, lowerVar) = lowerOpt.get
  let (upperVar, bound) = upperOpt.get
  let (outerSym, innerSym, rtVar) = roundtripOpt.get
  if lowerVar != upperVar or upperVar != rtVar:
    return err("spec overlay: domain clauses must bind one variable")
  if outerSym notin symbols or innerSym notin symbols:
    return err("spec overlay: roundtrip symbols must be subject.symbols members")
  ok(Base36OverlayDomain(
    modulePath: modulePath, symbols: symbols,
    outerSymbol: outerSym, innerSymbol: innerSym,
    domainVar: rtVar, domainLower: lower, domainBound: bound))

func overlayDeclaresSubject*(domain: Base36OverlayDomain; fnName,
    modulePath: string): bool {.raises: [].} =
  ## D4 membership: the gate hit is a subject the overlay governs.
  modulePath == domain.modulePath and fnName in domain.symbols

# ---------------------------------------------------------------------------
# Base32 rem-range binding overlay (docs/spec/nim_stew_base32_rem_binding_contract.md)
# ---------------------------------------------------------------------------
# Second out-of-tree explicit spec overlay, same authority pattern as the base36
# sizing overlay: the claim over the READ-ONLY subject lives only in this repo's
# config/spec, is pinned to soExplicit by explicitSpecFromOverlay, and any
# absence/parse/shape failure blocks `ax prove` (fail closed).
#
# The subject computes `let reminder = length mod 8` (stew/base32.nim:80 in
# decodedLength). The claim is the remainder-range relational theorem over
# that term: on the nonnegative-dividend domain, Nim's truncated `mod` and
# Lean's `Int.emod` coincide (Int.tmod_eq_emod_of_nonneg), and emod by 8 is
# exactly in 0..7. (Sibling `encodedLength`/mod 5 measured EA_UNSUPPORTED -
# its `when` is outside the certified-subset wire set; see the contract section 2.)

const Base32RemOverlayFile* = "nim_stew_base32_rem_spec.json"
  ## Axiom-owned overlay document name (Zero-Footprint; runtime root
  ## resolution via `runtimeSpecOverlayPath`).

const Base32RemCandidateName* = "decodedLength_rem_range"
  ## Name of the synthesized remainder-range candidate over decodedLength.
  ## The name must never collide with a subject symbol - the claim is the
  ## overlay's, not a symbol the subject source declares.

type
  Base32RemOverlayDomain* = object
    ## The synthesis-relevant projection of the rem overlay: which module and
    ## symbol it governs, the dividend variable name, the divisor literal
    ## the claim constrains, and the spec rule identity the carrier binding
    ## records. Parsed mechanically from the overlay document.
    modulePath*: string
    symbol*: string
    dividendVar*: string ## the `0 <= <var>` clause variable (Nim param name)
    divisor*: int64      ## the mod divisor the range clause fixes
    ruleId*: string      ## the overlay spec's ruleId (carrier binding digest)

func parseRemLowerClause(clause: string): Option[(string, int64)] {.raises: [].} =
  ## "0 <= <ident>" -> (ident, 0); none otherwise. The lower bound is
  ## structurally zero: the coincidence domain of truncated and nonnegative
  ## remainder starts at a nonnegative dividend.
  let parts = clause.split("<=")
  if parts.len != 2: return none((string, int64))
  let lhs = parts[0].strip
  let rhs = parts[1].strip
  if not isIntLiteral(lhs) or not isIdentLike(rhs): return none((string, int64))
  let parsed = safeParseInt(lhs)
  if parsed.isErr or parsed.value.int64 != 0: return none((string, int64))
  some((rhs, 0'i64))

func parseRemRangeClause(clause: string; v: string; d: int64): Option[string] {.
    raises: [].} =
  ## "<ident> mod <D> <= <BOUND>" -> the ident, when it matches (v, d) and the
  ## bound is exactly d-1 (the closed top of the remainder range for divisor
  ## d). Any other shape is rejected - the overlay states ONE theorem.
  let tokens = clause.split({' '})
  if tokens.len != 5: return none(string)
  if tokens[1] != "mod" or tokens[3] != "<=": return none(string)
  if tokens[0] != v or not isIntLiteral(tokens[2]) or not isIntLiteral(tokens[4]):
    return none(string)
  let divisor = safeParseInt(tokens[2])
  let bound = safeParseInt(tokens[4])
  if divisor.isErr or bound.isErr: return none(string)
  if divisor.value.int64 != d or bound.value.int64 != d - 1: return none(string)
  some(tokens[0])

func parseRemGeZeroClause(clause: string; v: string; d: int64): Option[string] {.
    raises: [].} =
  ## "<ident> mod <D> >= 0" -> the ident, when it matches (v, d).
  let tokens = clause.split({' '})
  if tokens.len != 5: return none(string)
  if tokens[1] != "mod" or tokens[3] != ">=": return none(string)
  if tokens[0] != v or not isIntLiteral(tokens[2]) or tokens[4] != "0":
    return none(string)
  let divisor = safeParseInt(tokens[2])
  if divisor.isErr or divisor.value.int64 != d: return none(string)
  some(tokens[0])

proc loadBase32RemOverlayDomain*(): Result[Base32RemOverlayDomain, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D1 for the rem overlay: read + validate via the same
  ## `explicitSpecFromOverlay` authority path as the base36 overlay.
  var node: JsonNode
  let pathRes = runtimeSpecOverlayPath(Base32RemOverlayFile)
  if pathRes.isErr():
    return err("cannot resolve the spec overlay directory (fail-closed): " &
      pathRes.error)
  let overlayPath = pathRes.get
  let nodeOpt = readJsonFile(overlayPath)
  if nodeOpt.isNone:
    return err("cannot read spec overlay " & overlayPath &
      " (missing, unreadable, or not valid JSON)")
  node = nodeOpt.get
  let specRes = explicitSpecFromOverlay(node)
  if specRes.isErr():
    return err("spec overlay rejected: " & specRes.error)
  let subject = node{"subject"}
  if subject.isNil or subject.kind != JObject:
    return err("spec overlay: subject object required")
  let modulePath = subject{"module"}.getStr("")
  let symbolsNode = subject{"symbols"}
  if modulePath.len == 0 or symbolsNode.isNil or symbolsNode.kind != JArray or
      symbolsNode.len != 1:
    return err("spec overlay: subject.module and exactly 1 subject.symbols required")
  let symbol = symbolsNode[0].getStr("")
  if symbol.len == 0:
    return err("spec overlay: subject.symbols entries must be non-empty strings")
  let clauses = specRes.value.canonicalSpecIR
  if clauses.len != 3:
    return err("spec overlay: canonicalSpecIR must contain exactly the " &
      "'0 <= length', '<v> mod <d> >= 0', '<v> mod <d> <= <d-1>' clauses")
  let lowerParsed = parseRemLowerClause(clauses[0])
  if lowerParsed.isNone:
    return err("spec overlay: first clause must be '0 <= <dividend>'")
  let (dividendVar, _) = lowerParsed.get
  let divisorCandidate = block:
    # The divisor is fixed by the two range clauses and must agree between them.
    var found = none(int64)
    for clause in clauses[1 .. ^1]:
      let tokens = clause.split({' '})
      if tokens.len == 5 and tokens[1] == "mod" and isIntLiteral(tokens[2]):
        let parsed = safeParseInt(tokens[2])
        if parsed.isOk:
          let d = parsed.value.int64
          if found.isSome and found.get != d:
            return err("spec overlay: range clauses must name one divisor")
          found = some(d)
    found
  if divisorCandidate.isNone:
    return err("spec overlay: range clauses must name an integer divisor")
  let divisor = divisorCandidate.get
  let geZero = parseRemGeZeroClause(clauses[1], dividendVar, divisor)
  let leTop = parseRemRangeClause(clauses[2], dividendVar, divisor)
  if geZero.isNone or leTop.isNone:
    return err("spec overlay: clauses 2-3 must be '<v> mod <d> >= 0' and " &
      "'<v> mod <d> <= <d-1>' over the dividend of clause 1")
  ok(Base32RemOverlayDomain(
    modulePath: modulePath, symbol: symbol,
    dividendVar: dividendVar, divisor: divisor,
    ruleId: specRes.value.ruleId))

func overlayDeclaresRemSubject*(domain: Base32RemOverlayDomain; fnName,
    modulePath: string): bool {.raises: [].} =
  ## D4 membership for the rem overlay: the gate hit is the subject symbol the
  ## overlay governs.
  modulePath == domain.modulePath and fnName == domain.symbol

# ---------------------------------------------------------------------------
# Base36 C_out out-sizing overlay (docs/spec/nim_stew_base36_cout_contract.md)
# ---------------------------------------------------------------------------
# Third out-of-tree explicit spec overlay, same authority pattern as the
# base36 sizing / base32 rem overlays: the claim over the READ-ONLY subject
# lives only in this repo's config/spec, is pinned to soExplicit by
# explicitSpecFromOverlay, and any absence/parse/shape failure blocks
# `ax prove` (fail closed).
#
# The claim is the output-sizing bound C_out: the sizing helper's estimate must
# dominate decode's actual output length. K = 2 is an EXTERNAL OBSERVATION
# (decode("kzz", buf >= 6) == Success, outlen = 2, read-only probe outside the
# subject tree) pinned as a CLAIM CONSTANT by the contract's K-pin condition -
# the pipeline refutes the claim against the pinned constant; it never
# re-derives K. The obligation is rendered OPEN over L with a literal domain
# pin (3 <= L and L <= 3): a closed arithmetic proposition would starve the
# SAT model binding, the exact-input gate, and the P4 pre-revalidation
# (contract section 2 - closed proposition forbidden).

const coutRegistryEntryRelPath* = "nim_stew_base36_cout_spec.json"
  ## The C_out lane's registry document identity (REGISTRY_SPEC section 5 PR-4):
  ## the flip gate and the mandatory-presence anchor. The per-lane path const
  ## is GONE with the flip: the section 2.8 direct consumers (probeSubjectIdentity /
  ## buildBugVerdictDisplayJson) resolve every governed unit per-unit through
  ## `PreparedRun.adoptedSpecRefs` and the registry entries - never through
  ## this constant.

const Base36CoutCandidateName* = "decodedLength_cout_binding"
  ## Name of the synthesized out-sizing candidate over decodedLength. The name
  ## must never collide with a subject symbol - the claim is the overlay's,
  ## not a symbol the subject source declares.

type
  Base36CoutOverlayDomain* = object
    ## The synthesis-relevant projection of the C_out overlay: which module and
    ## claim symbol it governs, the pinned L domain, the K claim constant, and
    ## the canonical decision vector the evidence chain names. Parsed
    ## mechanically from the overlay document.
    modulePath*: string
    symbol*: string      ## the claim symbol the overlay quantifies (decodedLength)
    domainVar*: string   ## the `3 <= <var>` clause variable (L)
    domainLower*: int64  ## the literal domain pin's lower bound
    domainBound*: int64  ## the literal domain pin's upper bound (one instance)
    claimConstant*: int64 ## K of the claim clause (external observation, pinned)
    decisionInput*: string ## the canonical decision vector input (s = "kzz")
    ruleId*: string      ## the overlay spec's ruleId (carrier binding digest)

func parseCoutClaimClause(clause: string): Option[(string, string, int64)] {.
    raises: [].} =
  ## "<fn>(<v>) >= <K>" -> (fn, v, K); none otherwise. The claim states ONE
  ## theorem instance: the sizing estimate over v must dominate the pinned
  ## constant K. Any other shape is rejected - the overlay states exactly one
  ## out-sizing clause.
  let ge = clause.split(">=")
  if ge.len != 2: return none((string, string, int64))
  let lhs = ge[0].strip
  let rhs = ge[1].strip
  if not lhs.endsWith(")"): return none((string, string, int64))
  let open1 = lhs.find('(')
  if open1 <= 0: return none((string, string, int64))
  let fn = lhs[0 ..< open1].strip
  let arg = lhs[(open1 + 1) ..< (lhs.len - 1)].strip
  if not isIdentLike(fn) or not isIdentLike(arg):
    return none((string, string, int64))
  if not isIntLiteral(rhs): return none((string, string, int64))
  let parsed = safeParseInt(rhs)
  if parsed.isErr or parsed.value.int64 <= 0:
    return none((string, string, int64))
  some((fn, arg, parsed.value.int64))


func validateCoutOverlayNode*(node: JsonNode): Result[Base36CoutOverlayDomain, string] {.
    raises: [].} =
  ## The pure validation core of the C_out loader - same document rules the
  ## I/O-bound loader enforces, exposed so the fail-closed rejections are
  ## testable without rewriting the pinned overlay file. Every rejection here
  ## blocks the run outright (fail closed).
  let specRes = explicitSpecFromOverlay(node)
  if specRes.isErr():
    return err("spec overlay rejected: " & specRes.error)
  let subject = node{"subject"}
  if subject.isNil or subject.kind != JObject:
    return err("spec overlay: subject object required")
  let modulePath = subject{"module"}.getStr("")
  let symbolsNode = subject{"symbols"}
  if modulePath.len == 0 or symbolsNode.isNil or symbolsNode.kind != JArray or
      symbolsNode.len < 1:
    return err("spec overlay: subject.module and >= 1 subject.symbols required")
  var symbols: seq[string]
  for s in symbolsNode:
    if s.kind != JString or s.getStr("").len == 0:
      return err("spec overlay: subject.symbols entries must be non-empty strings")
    symbols.add(s.getStr(""))
  let clauses = specRes.value.canonicalSpecIR
  if clauses.len != 3:
    return err("spec overlay: canonicalSpecIR must contain exactly the " &
      "'<low> <= <v>', '<v> <= <high>', '<fn>(<v>) >= <K>' clauses")
  let lowerParsed = parseLowerDomainClause(clauses[0])
  if lowerParsed.isNone:
    return err("spec overlay: first clause must be '<low> <= <var>'")
  let (lower, lowerVar) = lowerParsed.get
  let upperParsed = parseUpperDomainClause(clauses[1])
  if upperParsed.isNone:
    return err("spec overlay: second clause must be '<var> <= <high>'")
  let (upperVar, bound) = upperParsed.get
  if lowerVar != upperVar:
    return err("spec overlay: domain clauses must bind one variable")
  if lower > bound:
    return err("spec overlay: the literal domain pin is empty (lower > upper)")
  let claimParsed = parseCoutClaimClause(clauses[2])
  if claimParsed.isNone:
    return err("spec overlay: third clause must be '<fn>(<v>) >= <K>' " &
      "over the domain variable")
  let (claimFn, claimVar, claimK) = claimParsed.get
  if claimVar != lowerVar:
    return err("spec overlay: the claim must quantify the domain variable")
  if claimFn notin symbols:
    return err("spec overlay: the claim symbol must be a subject.symbols member")
  # K's provenance cross-check (fail-closed): the claim clause and the
  # claimConstant block must pin the SAME constant - the overlay states one
  # K, sourced once (contract section 3; authority_contract.md - unrecorded numeric reporting forbidden).
  let claimConstantNode = node{"claimConstant"}{"K"}
  if claimConstantNode.isNil or claimConstantNode.kind != JInt or
      claimConstantNode.getInt().int64 != claimK:
    return err("spec overlay: claimConstant.K must equal the claim clause's K")
  # Decision vector consistency (fail-closed): the decision vector's L and the
  # domain pin must name the SAME instance, and the input must be present -
  # the evidence chain links the machine model (L) to the concrete input (s).
  let dv = node{"canonicalDecisionVector"}
  if dv.isNil or dv.kind != JObject:
    return err("spec overlay: canonicalDecisionVector object required")
  let decisionInput = dv{"input"}.getStr("")
  if decisionInput.len == 0:
    return err("spec overlay: canonicalDecisionVector.input required")
  let decisionL = dv{"L"}
  if decisionL.isNil or decisionL.kind != JInt or
      decisionL.getInt().int64 != bound:
    return err("spec overlay: canonicalDecisionVector.L must equal the " &
      "domain pin's upper bound")
  ok(Base36CoutOverlayDomain(
    modulePath: modulePath, symbol: claimFn,
    domainVar: lowerVar, domainLower: lower, domainBound: bound,
    claimConstant: claimK, decisionInput: decisionInput,
    ruleId: specRes.value.ruleId))

proc loadBase36CoutOverlayDomain*(): Result[Base36CoutOverlayDomain, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D1 for the C_out overlay: read + validate via the same
  ## `explicitSpecFromOverlay` authority path as the base36/base32 overlays.
  ## PR-4: dispatch reads the registry payload; this loader survives as the
  ## parity shadow's cross-path counterfactual and the lane suite's load
  ## leg - its anchor is the registry module's spec dir (the per-lane path
  ## const is retired with the flip; the S2b seam resolves it at runtime -
  ## an unresolved catalog root errs fail-closed, Q-013).
  let specDirRes = resolveExternalSubjectSpecDir()
  if specDirRes.isErr():
    return err(specDirRes.error)
  var node: JsonNode
  let nodeOpt = readJsonFile(specDirRes.get / coutRegistryEntryRelPath)
  if nodeOpt.isNone:
    return err("cannot read spec overlay " & specDirRes.get /
      coutRegistryEntryRelPath &
      " (missing, unreadable, or not valid JSON)")
  validateCoutOverlayNode(nodeOpt.get)


func overlayDeclaresCoutSubject*(domain: Base36CoutOverlayDomain; fnName,
    modulePath: string): bool {.raises: [].} =
  ## D4 membership for the C_out overlay: the gate hit is the claim symbol the
  ## overlay governs (decodedLength - the claim quantifies the sizing helper,
  ## not the buffer-taking decode).
  modulePath == domain.modulePath and fnName == domain.symbol

# ---------------------------------------------------------------------------
# toml d2-agent string-control-gate binding overlay
# (docs/spec/toml_d2_agent_binding_contract.md)
# ---------------------------------------------------------------------------
# Fourth out-of-tree explicit spec overlay, same authority pattern as the
# base36 sizing / base32 rem / base36 C_out overlays: the claim over the
# READ-ONLY subject lives only in this repo's config/spec, is pinned to
# soExplicit by explicitSpecFromOverlay, and any present-but-parse/shape
# failure blocks `ax prove` (fail closed). Presence is OPTIONAL (Amendment F
# two-PR landing discipline - the overlay is a non-closure companion): an
# ABSENT file logs an explicit inert-binding line and the run proceeds.
#
# The claim is ADOPTED from the p0d2g blind-discovery + spec-inference agent
# chain (claimOwnership.provenance - the content's authorship is the agent
# chain's, preserved verbatim in the experiment record; the authority is the
# explicit adoption act, never the authorship). The subject's string-content
# control gate rejects only {8,16,31,127} (lexer.nim:588) while the adopted
# spec's forbid set is {<=8} U {10..31} U {127} - the repository's own comment
# set (lexer.nim:75).
#
# Unlike the three predecessor overlays the carriers are CONSTRUCTED IR: the
# original gates are stream-coupled (lexer.next advances) and are deliberately
# not carried as bodies. Each carrier is a bool-valued predicate over one byte
# value; the solver decides the ADOPTED MODEL, and the replay (see
# counterexample_replay.nim's stamped-harness path) observes the ORIGINAL
# decoder through its public API.

const TomlD2AgentOverlayFile* = "toml_d2_agent_spec.json"
  ## Axiom-owned overlay document name (Zero-Footprint; runtime root
  ## resolution via `runtimeSpecOverlayPath`).

const D2AgentDefectCarrierName* = "d2StringGateReject"
  ## Name of the synthesized DEFECT carrier - the model of the code's actual
  ## single-line string gate (overlay canonicalSpecIR clause 8). SAT expected:
  ## every forbid member outside {8,16,31,127} refutes it.

const D2AgentControlCarrierName* = "d2CommentGateReject"
  ## Name of the synthesized CONTROL carrier - the repository's own correctness
  ## set (the comment gate, overlay clause 9). UNSAT expected: it is
  ## set-equal to forbid on the domain. A control SAT means the spec injection
  ## itself is defective, not the subject.

const D2AgentReplayTemplateId* = "d2-gate-reject-v1"
  ## The d2-agent replay harness (contract section replay), named by its
  ## closed-template-registry key (VS-2 REGISTRY_SPEC section 1.5 - PR-2 flip): the
  ## template BODY lives only in the engine-owned registry
  ## (`external_subject_registry.replayTemplate`, body
  ## `replayTemplateD2GateRejectV1`); spec text never travels in JSON and the
  ## engine keeps exactly one copy. <module> is fixed by the overlay pin at
  ## synthesis; <lit> renders the model byte at replay time (the placeholders
  ## live in counterexample_replay so the adapter and the renderer share one
  ## definition). Scratch-verified against the pristine subject: c=7 -> false
  ## (accept, the defect), c=8 -> true (raise, the control), c=9 (tab) ->
  ## false (non-forbidden).

func d2AgentReplayHarnessBody*(): string {.raises: [].} =
  ## The d2 replay-harness BODY from the closed template registry (VS-2 section 1.5
  ## - PR-2 flip): spec text never travels in JSON and the engine keeps
  ## exactly one copy. The lane's templateId is an engine-owned const pinned
  ## to the registry by the registry unit test, so an unknown id is an
  ## engine defect - `.get` fails closed at the stamp site (Defect), never a
  ## silent fallback.
  replayTemplate(D2AgentReplayTemplateId).get

func parseD2ExclusionClause(clause: string; v: string): Option[int64] {.
    raises: [].} =
  ## "<v> != <INT>" -> the excluded byte literal; none otherwise. The exclusion
  ## terms name the structural paths outside the gate model (delimiter,
  ## terminators, escape), not forbidden-byte semantics.
  let parts = clause.split("!=")
  if parts.len != 2: return none(int64)
  if parts[0].strip != v or not isIntLiteral(parts[1].strip):
    return none(int64)
  let parsed = safeParseInt(parts[1].strip)
  if parsed.isErr: return none(int64)
  some(parsed.value.int64)

func parseD2AtomClause(atom: string; v: string): Option[(string, int64)] {.
    raises: [].} =
  ## One comparison atom inside a forbid-shaped disjunct, in either operand
  ## order: "<v> <op> <INT>" or "<INT> <op> <v>" with op in {"<=", "=="}
  ## -> (op, literal); none otherwise. Any other shape is rejected - the
  ## overlay states the forbid set in exactly one canonical form.
  let t = atom.strip(chars = {' ', '\t', '(', ')'})
  let tokens = t.split({' '})
  if tokens.len != 3: return none((string, int64))
  if tokens[1] != "<=" and tokens[1] != "==": return none((string, int64))
  if tokens[0] == v and isIntLiteral(tokens[2]):
    let parsed = safeParseInt(tokens[2])
    if parsed.isErr: return none((string, int64))
    return some((tokens[1], parsed.value.int64))
  if tokens[2] == v and isIntLiteral(tokens[0]):
    let parsed = safeParseInt(tokens[0])
    if parsed.isErr: return none((string, int64))
    return some((tokens[1], parsed.value.int64))
  none((string, int64))

func parseD2ForbidOperandCounts(clause: string): Option[(string, string,
    (int64, int64, int64, int64))] {.raises: [].} =
  ## "<fn>(<v>) == ((<v> <= <A>) or ((<B> <= <v>) and (<v> <= <C>)) or
  ## (<v> == <D>))" -> (fn, v, (A, B, C, D)); none otherwise. The forbid shape
  ## is exactly one canonical disjunction: a low band, a middle band, and an
  ## equality member.
  let eqIdx = clause.find("==")
  if eqIdx <= 0: return none((string, string, (int64, int64, int64, int64)))
  let lhs = clause[0 ..< eqIdx].strip
  let rhs = clause[(eqIdx + 2) .. ^1].strip
  if not lhs.endsWith(")"): return none((string, string, (int64, int64, int64, int64)))
  let open1 = lhs.find('(')
  if open1 <= 0: return none((string, string, (int64, int64, int64, int64)))
  let fn = lhs[0 ..< open1].strip
  let arg = lhs[(open1 + 1) ..< (lhs.len - 1)].strip
  if not isIdentLike(fn) or not isIdentLike(arg):
    return none((string, string, (int64, int64, int64, int64)))
  # Strip the outermost paren pair, then split the three disjuncts.
  var body = rhs
  if not (body.startsWith("(") and body.endsWith(")")):
    return none((string, string, (int64, int64, int64, int64)))
  body = body[1 ..< body.len - 1]
  let disjuncts = body.split(" or ")
  if disjuncts.len != 3: return none((string, string, (int64, int64, int64, int64)))
  let lowParsed = parseD2AtomClause(disjuncts[0], arg)
  if lowParsed.isNone or lowParsed.get[0] != "<=":
    return none((string, string, (int64, int64, int64, int64)))
  let midParts = disjuncts[1].strip().strip(chars = {'(', ')'}).split(" and ")
  if midParts.len != 2: return none((string, string, (int64, int64, int64, int64)))
  let midLo = parseD2AtomClause(midParts[0], arg)
  let midHi = parseD2AtomClause(midParts[1], arg)
  if midLo.isNone or midLo.get[0] != "<=" or
      midHi.isNone or midHi.get[0] != "<=":
    return none((string, string, (int64, int64, int64, int64)))
  let eqParsed = parseD2AtomClause(disjuncts[2], arg)
  if eqParsed.isNone or eqParsed.get[0] != "==":
    return none((string, string, (int64, int64, int64, int64)))
  # Operand order is normalized inside the atoms: whichever side named the
  # variable, the band bounds are the literals.
  var loBound = midLo.get[1]
  var hiBound = midHi.get[1]
  if loBound > hiBound:
    return none((string, string, (int64, int64, int64, int64)))
  some((fn, arg, (lowParsed.get[1], loBound, hiBound, eqParsed.get[1])))

func parseD2GateClause(clause: string): Option[(string, string,
    seq[int64])] {.raises: [].} =
  ## "<fn>(<v>) == ((<v> == <a>) or (<v> == <b>) or (<v> == <c2>) or
  ## (<v> == <d>))" -> (fn, v, @[a, b, c2, d]); none otherwise. The defect
  ## carrier's body is exactly this four-member equality gate - the code's
  ## actual single-line control-char set.
  let eqIdx = clause.find("==")
  if eqIdx <= 0: return none((string, string, seq[int64]))
  let lhs = clause[0 ..< eqIdx].strip
  let rhs = clause[(eqIdx + 2) .. ^1].strip
  if not lhs.endsWith(")"): return none((string, string, seq[int64]))
  let open1 = lhs.find('(')
  if open1 <= 0: return none((string, string, seq[int64]))
  let fn = lhs[0 ..< open1].strip
  let arg = lhs[(open1 + 1) ..< (lhs.len - 1)].strip
  if not isIdentLike(fn) or not isIdentLike(arg):
    return none((string, string, seq[int64]))
  var body = rhs
  if not (body.startsWith("(") and body.endsWith(")")):
    return none((string, string, seq[int64]))
  body = body[1 ..< body.len - 1]
  let disjuncts = body.split(" or ")
  if disjuncts.len != 4: return none((string, string, seq[int64]))
  var members: seq[int64]
  for d in disjuncts:
    let parsed = parseD2AtomClause(d, arg)
    if parsed.isNone or parsed.get[0] != "==":
      return none((string, string, seq[int64]))
    members.add(parsed.get[1])
  some((fn, arg, members))

type
  TomlD2AgentOverlayDomain* = object
    ## The synthesis-relevant projection of the d2-agent overlay: which module
    ## and symbols it governs, the adopted byte domain (bounds + structural
    ## exclusions), the forbid set, the defect gate set, the public API module
    ## the replay harness imports, and the two carriers' grounding. Everything
    ## is parsed mechanically from the overlay document - no subject names are
    ## hardcoded in the engine.
    modulePath*: string
    symbols*: seq[string]
    domainVar*: string    ## the byte variable every clause quantifies (c)
    domainLower*: int64   ## from the "<low> <= <v>" clause
    domainBound*: int64   ## from the "<v> <= <high>" clause
    exclusions*: seq[int64] ## the "<v> != <INT>" structural-path terms
    forbidLow*: int64     ## forbid: (<v> <= forbidLow) or ...
    forbidMidLo*: int64   ## ... or ((forbidMidLo <= <v>) and ...
    forbidMidHi*: int64   ##      ... (<v> <= forbidMidHi)) or ...
    forbidEq*: int64      ## ... or (<v> == forbidEq)
    defectGates*: seq[int64] ## the defect carrier's four gate members
    importModule*: string ## the public API module the replay harness imports
    subjectBlobSha256*: string ## the pinned module digest - verified against
                               ## the subject bytes at run time (REAL check)
                          ## (the subject module's parent directory name)
    defectGroundingSymbol*: string  ## the original proc the defect model grounds
    controlGroundingSymbol*: string ## the original proc the control model grounds
    defectGroundingLines*: string   ## the grounding lines folded into the
    controlGroundingLines*: string  ## carrier derivation digests
    ruleId*: string       ## the overlay spec's ruleId (carrier binding digest)


func validateTomlD2AgentOverlayNode*(node: JsonNode): Result[
    TomlD2AgentOverlayDomain, string] {.raises: [].} =
  ## The pure validation core of the d2-agent loader - same document rules the
  ## I/O-bound loader enforces, exposed so the fail-closed rejections are
  ## testable without rewriting the pinned overlay file. Every rejection here
  ## blocks the run outright (fail closed).
  let specRes = explicitSpecFromOverlay(node)
  if specRes.isErr():
    return err("spec overlay rejected: " & specRes.error)
  # VS-2 PR-2: the pin/ownership/carrier halves are the shared registry kit
  # (REGISTRY_SPEC section 3.7) - the d2 validator trio folded there verbatim, the
  # carrier half parameterized by this binding's kernel carrier names, so
  # every rejection message stays byte-identical to the retired bodies.
  let ownership = validateOwnershipObject(node)
  if ownership.isErr():
    return err(ownership.error)
  let subjectRes = validateSubjectPinObject(node{"subject"})
  if subjectRes.isErr():
    return err(subjectRes.error)
  let (modulePath, symbols, subjectBlob) = subjectRes.get
  let carriersRes = validateCarrierPair(node, D2AgentDefectCarrierName,
    D2AgentControlCarrierName)
  if carriersRes.isErr():
    return err(carriersRes.error)
  let clauses = specRes.value.canonicalSpecIR
  # The adopted claim states EXACTLY: two domain bounds, four structural
  # exclusions, the forbid definition, and the two carrier definitions. Any
  # other clause count or shape is a different claim and is rejected.
  if clauses.len != 9:
    return err("spec overlay: canonicalSpecIR must contain exactly the " &
      "'<low> <= <v>', '<v> <= <high>', 4\u{00D7}'<v> != <INT>', the forbid " &
      "definition, and the two carrier definitions")
  let lowerParsed = parseLowerDomainClause(clauses[0])
  if lowerParsed.isNone:
    return err("spec overlay: clause 1 must be '<low> <= <var>'")
  let (lower, domainVar) = lowerParsed.get
  let upperParsed = parseUpperDomainClause(clauses[1])
  if upperParsed.isNone:
    return err("spec overlay: clause 2 must be '<var> <= <high>'")
  let (upperVar, bound) = upperParsed.get
  if domainVar != upperVar:
    return err("spec overlay: domain clauses must bind one variable")
  if lower > bound:
    return err("spec overlay: the domain is empty (lower > upper)")
  var exclusions: seq[int64]
  for i in 2 ..< 6:
    let excluded = parseD2ExclusionClause(clauses[i], domainVar)
    if excluded.isNone:
      return err("spec overlay: clauses 3-6 must be '<var> != <INT>' over " &
        "the domain variable")
    exclusions.add(excluded.get)
  for i in 0 ..< exclusions.len:
    for j in (i + 1) ..< exclusions.len:
      if exclusions[i] == exclusions[j]:
        return err("spec overlay: the structural exclusions must be distinct")
  let forbidParsed = parseD2ForbidOperandCounts(clauses[6])
  if forbidParsed.isNone or forbidParsed.get[0] != "forbid":
    return err("spec overlay: clause 7 must define forbid as " &
      "'forbid(<v>) == ((<v> <= <A>) or ((<B> <= <v>) and (<v> <= <C>)) or " &
      "(<v> == <D>))'")
  let (forbidFn, forbidVar, forbidSet) = forbidParsed.get
  if forbidVar != domainVar:
    return err("spec overlay: the forbid definition must quantify the domain variable")
  let defectParsed = parseD2GateClause(clauses[7])
  if defectParsed.isNone or defectParsed.get[0] != D2AgentDefectCarrierName:
    return err("spec overlay: clause 8 must define the defect carrier as '" &
      D2AgentDefectCarrierName & "(<v>) == ((<v> == <a>) or (<v> == <b>) or " &
      "(<v> == <c>) or (<v> == <d>))'")
  let (defectFn, defectVar, defectGates) = defectParsed.get
  if defectVar != domainVar:
    return err("spec overlay: the defect carrier must quantify the domain variable")
  for i in 0 ..< defectGates.len:
    for j in (i + 1) ..< defectGates.len:
      if defectGates[i] == defectGates[j]:
        return err("spec overlay: the defect gate members must be distinct")
  let controlParsed = parseD2ForbidOperandCounts(clauses[8])
  if controlParsed.isNone or controlParsed.get[0] != D2AgentControlCarrierName:
    return err("spec overlay: clause 9 must define the control carrier in " &
      "the forbid shape over the domain variable")
  let (controlFn, controlVar, controlSet) = controlParsed.get
  if controlVar != domainVar:
    return err("spec overlay: the control carrier must quantify the domain variable")
  # Control-carrier semantics (fail-closed): the control IS the forbid set -
  # set-equality between clause 9 and clause 7 is the differential's guard
  # against a spec-injection defect (a control that could go SAT would verify
  # nothing).
  if controlFn != D2AgentControlCarrierName or forbidFn != "forbid" or
      controlSet != forbidSet:
    return err("spec overlay: the control carrier must be set-equal to forbid")
  # The public API module the replay harness imports: the subject module's
  # parent directory (toml_serialization/lexer.nim -> toml_serialization).
  let importModule = block:
    let dir = modulePath.splitFile().dir
    if dir.len == 0 or dir == ".":
      return err("spec overlay: subject.module must name a module inside a " &
        "public-API directory (replay import derivation)")
    dir.lastPathPart()
  let carriers = carriersRes.get
  ok(TomlD2AgentOverlayDomain(
    modulePath: modulePath, symbols: symbols,
    subjectBlobSha256: subjectBlob,
    domainVar: domainVar, domainLower: lower, domainBound: bound,
    exclusions: exclusions,
    forbidLow: forbidSet[0], forbidMidLo: forbidSet[1],
    forbidMidHi: forbidSet[2], forbidEq: forbidSet[3],
    defectGates: defectGates,
    importModule: importModule,
    defectGroundingSymbol: carriers.defectSymbol,
    controlGroundingSymbol: carriers.controlSymbol,
    defectGroundingLines: carriers.defectLines,
    controlGroundingLines: carriers.controlLines,
    ruleId: specRes.value.ruleId))

proc loadTomlD2AgentOverlayDomain*(): Result[TomlD2AgentOverlayDomain, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D1 for the d2-agent overlay: read + validate via the same
  ## `explicitSpecFromOverlay` authority path as the base36/base32/C_out
  ## overlays.
  var node: JsonNode
  let pathRes = runtimeSpecOverlayPath(TomlD2AgentOverlayFile)
  if pathRes.isErr():
    return err("cannot resolve the spec overlay directory (fail-closed): " &
      pathRes.error)
  let overlayPath = pathRes.get
  let nodeOpt = readJsonFile(overlayPath)
  if nodeOpt.isNone:
    return err("cannot read spec overlay " & overlayPath &
      " (missing, unreadable, or not valid JSON)")
  validateTomlD2AgentOverlayNode(nodeOpt.get)


func overlayDeclaresD2AgentSubject*(domain: TomlD2AgentOverlayDomain; fnName,
    modulePath: string): bool {.raises: [].} =
  ## D4 membership for the d2-agent overlay: the gate hit is a subject symbol
  ## the overlay governs - including the two constructed carrier names, so a
  ## canonical --target naming a carrier routes to the same synthesis a
  ## parsed-subject gate hit uses (carriers never appear in the subject
  ## parse, so without this they are not frontier-addressable at all). The
  ## module-path gate is what keeps the binding inert for every other
  ## subject tree.
  modulePath == domain.modulePath and
    (fnName in domain.symbols or fnName == D2AgentDefectCarrierName or
     fnName == D2AgentControlCarrierName)

func splitCanonicalCarrierTarget(target: string): tuple[
    canonical: bool; targetModule, targetFn: string] {.raises: [].} =
  ## Split a canonical ``module::fn`` carrier target. A non-canonical target
  ## (empty module or empty function half) is reported as canonical=false.
  let colonPos = target.find("::")
  if colonPos <= 0:
    return (false, "", "")
  if colonPos + 2 > target.len - 1:
    return (false, "", "")
  (true, target[0 ..< colonPos], target[colonPos + 2 .. ^1])

func d2AgentCarrierTargetRouting*(target: string;
    domain: TomlD2AgentOverlayDomain): tuple[routed: bool; fnName, modulePath: string] {.
    raises: [].} =
  ## Canonical-target routing for the d2-agent carriers: a canonical
  ## ``module::fn`` target naming an overlay-governed symbol (carriers
  ## included, via `overlayDeclaresD2AgentSubject`) routes to the carrier
  ## synthesizer when frontier resolution found no node - the carriers are
  ## constructed IR with no subject-parse presence, so a carrier target
  ## resolves to zero frontier nodes by construction. Non-canonical targets
  ## and non-governed hits never route (routed=false).
  let (canonical, targetModule, targetFn) =
    splitCanonicalCarrierTarget(target)
  if canonical and overlayDeclaresD2AgentSubject(domain, targetFn,
      targetModule):
    (true, targetFn, targetModule)
  else:
    (false, "", "")

# ---------------------------------------------------------------------------
# nim-libp2p BytesView.toOpenArray slice-length binding overlay
# (docs/spec/nim_libp2p_bytesview_slice_contract.md)
# ---------------------------------------------------------------------------
# Fifth out-of-tree explicit spec overlay, same authority pattern as the
# base36 sizing / base32 rem / base36 C_out / toml d2-agent / proposition
# sidecar overlays: the claim over the READ-ONLY subject lives only in this
# repo's config/spec, is pinned to soExplicit by explicitSpecFromOverlay, and
# any present-but-parse/shape failure blocks `ax prove` (fail closed).
# Presence is OPTIONAL (Amendment F two-PR landing discipline - the overlay is
# a non-closure companion): an ABSENT file logs an explicit inert-binding line
# and the run proceeds.
#
# The claim is ADOPTED from the investigation agent chain
# (claimOwnership.provenance - the content's authorship is the agent chain's;
# the authority is the explicit adoption act, never the authorship). The
# subject's slice-length law is the INCLUSIVE view-relative law e - b + 1
# (Nim system toOpenArray semantics), while the template materializes
# e - 2b + 1 - exactly b elements short for every b > 0.
#
# Like the d2 lane the carriers are CONSTRUCTED IR: the subject symbol is a
# TEMPLATE (no materializable func body), so the solver decides the ADOPTED
# MODEL and the stamped replay harness observes the ORIGINAL template through
# its defining module. The overlay states the LAW as DATA (canonicalSpecIR
# names one law symbol per carrier and states its body), so the engine
# hardcodes no law content - only the carrier/law NAMES, which are binding
# identities.
#
# The subject pin is a REAL check (as in the d2 and sidecar lanes): the
# governed module's bytes under the run's subject root must hash to
# subject.blobSha256 (verifyLibp2pBytesviewSubjectPin) - a tree that presents
# the governed module with any other content fails the run.

proc nimLibp2pBytesviewSliceOverlayPath*(): Result[string, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Axiom-owned overlay path (Zero-Footprint; runtime root resolution -
  ## bytesview contract section 3.1, revised 2026-11-08): the config/spec root is
  ## the runtime seam (`resolveExternalSubjectSpecDir`: AXIOM_ROOT first,
  ## else the strict anchor walk from the binary location). A tree-external
  ## anchor miss is a catalog read failure, fail-closed (Q-013) - never a
  ## CWD-relative join. Source-tree behavior is preserved: with AXIOM_ROOT
  ## unset and the binary inside the tree the walk reproduces the path the
  ## compile-time `repoRootConst()` anchor previously baked in.
  let dirRes = resolveExternalSubjectSpecDir()
  if dirRes.isErr():
    return err(dirRes.error)
  ok(dirRes.get / "nim_libp2p_bytesview_slice.json")

const BvSliceLenDefectCarrierName* = "bvSliceLenActual"
  ## Name of the synthesized DEFECT carrier - the model of the template's
  ## actual slice length with the start offset b pinned at 1 (overlay
  ## canonicalSpecIR). SAT expected: the model violates the adopted law for
  ## EVERY e in the domain, so the solver selects one witness.

const BvSliceLenControlCarrierName* = "bvSliceLenControl"
  ## Name of the synthesized CONTROL carrier - the model of the same
  ## template's actual length with b pinned at 0 (overlay canonicalSpecIR).
  ## UNSAT expected: it agrees with the adopted law for every e in the
  ## domain. A control SAT would indict the spec injection itself, not the
  ## subject.

const BvSliceLenDefectLawName* = "bvSliceLenLaw1"
  ## Name of the ADOPTED LAW symbol of the defect carrier - the inclusive
  ## view-relative law e - b + 1 at b = 1. The law's BODY is data (stated in
  ## the overlay); only its NAME is a binding identity.

const BvSliceLenControlLawName* = "bvSliceLenLaw0"
  ## Name of the ADOPTED LAW symbol of the control carrier - the inclusive
  ## view-relative law e - b + 1 at b = 0. The law's BODY is data (stated in
  ## the overlay); only its NAME is a binding identity.

const BvSliceLenReplayTemplateId* = "bv-slice-len-v1"
  ## The bytesview slice-length replay harness (contract section 4), named by its
  ## closed-template-registry key (VS-2 REGISTRY_SPEC section 1.5 - PR-1 flip): the
  ## template BODY lives only in the engine-owned registry
  ## (`external_subject_registry.replayTemplate`, body
  ## `replayTemplateBvSliceLenV1`); spec text never travels in JSON and the
  ## engine keeps exactly one copy. <module> is fixed by the overlay pin at
  ## synthesis; <lit> renders the solver's model value of e at replay time
  ## (the placeholders live in counterexample_replay so the adapter and the
  ## renderer share one definition). The fixture bounds the domain: a
  ## view-relative inclusive window [1..e] is valid up to e = 5.

func stripBvOuterParens(s: string): string {.raises: [].} =
  ## Strip ONE outermost parenthesis pair when it wraps the whole text; the
  ## text is returned unchanged when it is not parenthesized or when the
  ## closing parenthesis does not close the opening one (a partial wrap is
  ## never silently repaired).
  let t = s.strip
  if t.len < 2 or t[0] != '(' or t[^1] != ')':
    return t
  var depth = 0
  for i, c in t:
    if c == '(':
      inc depth
    elif c == ')':
      dec depth
      if depth == 0 and i != t.len - 1:
        return t
  if depth != 0:
    return t
  t[1 ..< t.len - 1].strip

func parseBvArithBody(text: string; v: string): Option[IRExpr] {.raises: [].} =
  ## The CLOSED arithmetic body grammar of this overlay: "<v>",
  ## "<v> + <INT>" or "<v> - <INT>" - each optionally wrapped in one
  ## parenthesis pair - -> the IR expression over the model variable. The
  ## grammar is closed on purpose: an overlay that states a model in any
  ## other shape states a DIFFERENT claim and is rejected (fail closed),
  ## never approximated.
  let t = stripBvOuterParens(text)
  if t == v:
    return some(irVar(v, irTypeBitVec64()))
  let parts = t.split({' ', '\t'})
  if parts.len != 3:
    return none(IRExpr)
  if parts[0] != v or (parts[1] != "+" and parts[1] != "-"):
    return none(IRExpr)
  if not isIntLiteral(parts[2]):
    return none(IRExpr)
  let parsed = safeParseInt(parts[2])
  if parsed.isErr:
    return none(IRExpr)
  let varIr = irVar(v, irTypeBitVec64())
  let litIr = irLit(parsed.value.int64)
  if parts[1] == "+":
    some(irAdd(varIr, litIr))
  else:
    some(irSub(varIr, litIr))

func parseBvNamedDefClause(clause: string): Option[(string, string, string)] {.
    raises: [].} =
  ## "<fn>(<v>) == <body>" -> (fn, v, body text); none otherwise. The
  ## overlay's named definitions are the ONLY way the claim reaches the
  ## engine: both the law side and the model side are named symbols, so no
  ## law content is hardcoded here.
  let eqIdx = clause.find("==")
  if eqIdx <= 0:
    return none((string, string, string))
  let lhs = clause[0 ..< eqIdx].strip
  let rhs = clause[(eqIdx + 2) .. ^1].strip
  if rhs.len == 0 or not lhs.endsWith(")"):
    return none((string, string, string))
  let open1 = lhs.find('(')
  if open1 <= 0:
    return none((string, string, string))
  let fn = lhs[0 ..< open1].strip
  let arg = lhs[(open1 + 1) ..< (lhs.len - 1)].strip
  if not isIdentLike(fn) or not isIdentLike(arg):
    return none((string, string, string))
  some((fn, arg, rhs))

type
  NimLibp2pBytesviewSliceDomain* = object
    ## The synthesis-relevant projection of the bytesview slice overlay: which
    ## module and symbols it governs, the adopted length domain (bounds), the
    ## two carrier MODELS and the two adopted LAW sides (all parsed
    ## mechanically from the overlay's canonicalSpecIR - no subject names and
    ## no law content are hardcoded in the engine), the subject blob digest
    ## the pin is verified against, and the carriers' grounding.
    modulePath*: string
    symbols*: seq[string]
    importModule*: string  ## the import path the replay harness uses (the
                          ## subject module path without its extension)
    subjectBlobSha256*: string ## the subject module bytes the pin binds
    domainVar*: string     ## the length variable every clause quantifies (e)
    domainLower*: int64    ## from the "<low> <= <v>" clause
    domainBound*: int64    ## from the "<v> <= <high>" clause
    defectModel*: IRExpr   ## the defect carrier's model - the template's
                           ## actual length at b = 1
    defectLaw*: IRExpr     ## the defect carrier's law side - the inclusive
                           ## law at b = 1
    controlModel*: IRExpr  ## the control carrier's model - b = 0
    controlLaw*: IRExpr    ## the control carrier's law side - b = 0
    defectGroundingSymbol*: string  ## the subject symbol the defect model
                                     ## grounds
    controlGroundingSymbol*: string ## the subject symbol the control model
                                     ## grounds
    defectGroundingLines*: string   ## the grounding lines folded into the
    controlGroundingLines*: string  ## carrier derivation digests
    ruleId*: string        ## the overlay spec's ruleId (carrier binding digest)

func validateBvSubjectPin(subject: JsonNode): Result[tuple[
    modulePath: string; symbols: seq[string]; blobSha256: string], string] {.
    raises: [].} =
  ## Fail-closed subject pin: module + symbols, and the exact-commit binding
  ## fields (repository, commit, sourceLines, blobSha256) present and
  ## well-formed - the claim names ONE immutable subject state. The digest
  ## is VERIFIED against the module bytes at the run's subject root
  ## (verifyLibp2pBytesviewSubjectPin), never merely format-checked.
  if subject.isNil or subject.kind != JObject:
    return err("spec overlay: subject object required")
  let modulePath = subject{"module"}.getStr("")
  let symbolsNode = subject{"symbols"}
  if modulePath.len == 0 or symbolsNode.isNil or symbolsNode.kind != JArray or
      symbolsNode.len < 1:
    return err("spec overlay: subject.module and >= 1 subject.symbols required")
  var symbols: seq[string]
  for s in symbolsNode:
    if s.kind != JString or s.getStr("").len == 0:
      return err("spec overlay: subject.symbols entries must be non-empty strings")
    symbols.add(s.getStr(""))
  for field in ["repository", "commit", "sourceLines"]:
    if subject{field}.getStr("").len == 0:
      return err("spec overlay: subject." & field & " is required (exact-commit pin)")
  let blob = subject{"blobSha256"}.getStr("")
  if blob.len != 64 or not blob.allCharsInSet(
      {'0'..'9', 'a'..'f', 'A'..'F'}):
    return err("spec overlay: subject.blobSha256 must be a 64-hex digest")
  ok((modulePath, symbols, blob))

func validateBvOwnership(node: JsonNode): Result[void, string] {.raises: [].} =
  ## Fail-closed adoption record: the adopted-content provenance and the
  ## adoption act must both be named - an overlay without them would claim
  ## verified-by-nobody content.
  let owner = node{"claimOwnership"}
  if owner.isNil or owner.kind != JObject:
    return err("spec overlay: claimOwnership object required")
  for field in ["owner", "contract", "adoptionRef", "provenance"]:
    if owner{field}.getStr("").len == 0:
      return err("spec overlay: claimOwnership." & field & " is required " &
        "(adoption authority record)")
  if node{"description"}.getStr("").len == 0:
    return err("spec overlay: description is required (the claim's prose)")
  for field in ["semanticCaveats", "nonClaims"]:
    let arr = node{field}
    if arr.isNil or arr.kind != JArray or arr.len < 1:
      return err("spec overlay: " & field & " must be a non-empty array")
    for e in arr:
      if e.kind != JString or e.getStr("").len == 0:
        return err("spec overlay: " & field & " entries must be non-empty strings")
  Result[void, string](ok: true)

func validateBvCarriers(node: JsonNode): Result[tuple[
    defectSymbol, defectLines, controlSymbol, controlLines: string], string] {.
    raises: [].} =
  ## Fail-closed carrier grounding: exactly one defect and one control
  ## carrier, named by the binding's kernel names, each with a non-empty
  ## grounding symbol + lines + note. The clause semantics live only in
  ## canonicalSpecIR - this block is provenance metadata, and the validator
  ## requires the two blocks to name the SAME carriers (no second semantic
  ## source).
  let carriers = node{"carriers"}
  if carriers.isNil or carriers.kind != JArray or carriers.len != 2:
    return err("spec overlay: exactly 2 carriers (defect + control) required")
  var seen: array[2, bool]
  var defectSymbol, defectLines, controlSymbol, controlLines = ""
  for c in carriers:
    if c.kind != JObject:
      return err("spec overlay: carrier entries must be objects")
    let name = c{"name"}.getStr("")
    let kind = c{"kind"}.getStr("")
    let gs = c{"groundingSymbol"}.getStr("")
    let gl = c{"groundingLines"}.getStr("")
    if gs.len == 0 or gl.len == 0:
      return err("spec overlay: carrier " & name &
        " needs groundingSymbol and groundingLines")
    if c{"grounding"}.getStr("").len == 0:
      return err("spec overlay: carrier " & name & " needs a grounding note")
    case kind
    of "defect":
      if name != BvSliceLenDefectCarrierName:
        return err("spec overlay: the defect carrier must be named " &
          BvSliceLenDefectCarrierName)
      if seen[0]:
        return err("spec overlay: duplicate defect carrier")
      seen[0] = true
      defectSymbol = gs
      defectLines = gl
    of "control":
      if name != BvSliceLenControlCarrierName:
        return err("spec overlay: the control carrier must be named " &
          BvSliceLenControlCarrierName)
      if seen[1]:
        return err("spec overlay: duplicate control carrier")
      seen[1] = true
      controlSymbol = gs
      controlLines = gl
    else:
      return err("spec overlay: carrier kind must be defect or control")
  if not (seen[0] and seen[1]):
    return err("spec overlay: exactly one defect and one control carrier required")
  ok((defectSymbol, defectLines, controlSymbol, controlLines))


func validateNimLibp2pBytesviewSliceOverlayNode*(node: JsonNode): Result[NimLibp2pBytesviewSliceDomain, string] {.raises: [], axiomDecision.} =
  ## The pure validation core of the bytesview slice loader - the document
  ## rules the I/O-bound loader enforces, exposed so the fail-closed
  ## rejections are testable without rewriting the pinned overlay file. Every
  ## rejection here blocks the run outright (fail closed).
  ## The pure validation core of the bytesview slice loader - the document
  ## rules the I/O-bound loader enforces, exposed so the fail-closed
  ## rejections are testable without rewriting the pinned overlay file. Every
  ## rejection here blocks the run outright (fail closed).
  let specRes = explicitSpecFromOverlay(node)
  if specRes.isErr():
    return err("spec overlay rejected: " & specRes.error)
  let ownership = validateBvOwnership(node)
  if ownership.isErr():
    return err(ownership.error)
  let subjectRes = validateBvSubjectPin(node{"subject"})
  if subjectRes.isErr():
    return err(subjectRes.error)
  let (modulePath, symbols, blobSha256) = subjectRes.get
  let carriersRes = validateBvCarriers(node)
  if carriersRes.isErr():
    return err(carriersRes.error)
  let clauses = specRes.value.canonicalSpecIR
  # The adopted claim states EXACTLY: the two domain bounds and FOUR named
  # definitions - the defect law, the defect model, the control law and the
  # control model. Any other clause count or shape is a different claim and
  # is rejected.
  if clauses.len != 6:
    return err("spec overlay: canonicalSpecIR must contain exactly the " &
      "'<low> <= <v>', '<v> <= <high>' and the four named definitions (" &
      BvSliceLenDefectLawName & ", " & BvSliceLenDefectCarrierName & ", " &
      BvSliceLenControlLawName & ", " & BvSliceLenControlCarrierName & ")")
  let lowerParsed = parseLowerDomainClause(clauses[0])
  if lowerParsed.isNone:
    return err("spec overlay: clause 1 must be '<low> <= <var>'")
  let (lower, domainVar) = lowerParsed.get
  let upperParsed = parseUpperDomainClause(clauses[1])
  if upperParsed.isNone:
    return err("spec overlay: clause 2 must be '<var> <= <high>'")
  let (upperVar, bound) = upperParsed.get
  if domainVar != upperVar:
    return err("spec overlay: the domain clauses must bind one variable")
  if lower > bound:
    return err("spec overlay: the domain is empty (lower > upper)")
  # The four named definitions: each names its own variable and states its
  # body in the closed arithmetic grammar.
  var defs: seq[(string, string, IRExpr)]
  for i in 2 ..< 6:
    let parsed = parseBvNamedDefClause(clauses[i])
    if parsed.isNone:
      return err("spec overlay: clause " & $(i + 1) & " must be a named " &
        "definition '<fn>(<var>) == <body>'")
    let (fn, arg, bodyText) = parsed.get
    if arg != domainVar:
      return err("spec overlay: clause " & $(i + 1) &
        " must quantify the domain variable '" & domainVar & "'")
    let body = parseBvArithBody(bodyText, domainVar)
    if body.isNone:
      return err("spec overlay: clause " & $(i + 1) & " states its body " &
        "outside the closed grammar ('<var>', '<var> + <INT>', " &
        "'<var> - <INT>')")
    for existing in defs:
      if existing[0] == fn:
        return err("spec overlay: duplicate definition '" & fn & "'")
    defs.add((fn, arg, body.get))
  func definitionOf(name: string): Option[IRExpr] {.raises: [].} =
    ## The IR body of one named definition; none when the overlay does not
    ## define it.
    for d in defs:
      if d[0] == name:
        return some(d[2])
    none(IRExpr)
  let defectModel = definitionOf(BvSliceLenDefectCarrierName)
  let defectLaw = definitionOf(BvSliceLenDefectLawName)
  let controlModel = definitionOf(BvSliceLenControlCarrierName)
  let controlLaw = definitionOf(BvSliceLenControlLawName)
  if defectModel.isNone or defectLaw.isNone or controlModel.isNone or
      controlLaw.isNone:
    return err("spec overlay: canonicalSpecIR must define " &
      BvSliceLenDefectLawName & ", " & BvSliceLenDefectCarrierName & ", " &
      BvSliceLenControlLawName & " and " & BvSliceLenControlCarrierName)
  # The import path the replay harness uses: the subject module path without
  # its extension (libp2p/utils/bytesview.nim -> libp2p/utils/bytesview).
  let importModule = block:
    let parts = modulePath.splitFile()
    if parts.name.len == 0:
      return err("spec overlay: subject.module must name a Nim module file")
    if parts.dir.len == 0 or parts.dir == ".":
      parts.name
    else:
      parts.dir / parts.name
  let carriers = carriersRes.get
  ok(NimLibp2pBytesviewSliceDomain(
    modulePath: modulePath, symbols: symbols,
    importModule: importModule,
    subjectBlobSha256: blobSha256,
    domainVar: domainVar, domainLower: lower, domainBound: bound,
    defectModel: defectModel.get, defectLaw: defectLaw.get,
    controlModel: controlModel.get, controlLaw: controlLaw.get,
    defectGroundingSymbol: carriers.defectSymbol,
    controlGroundingSymbol: carriers.controlSymbol,
    defectGroundingLines: carriers.defectLines,
    controlGroundingLines: carriers.controlLines,
    ruleId: specRes.value.ruleId))

proc loadNimLibp2pBytesviewSliceOverlayDomain*(): Result[NimLibp2pBytesviewSliceDomain, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D1 for the bytesview slice overlay: read + validate via the same
  ## `explicitSpecFromOverlay` authority path as the predecessor overlays.
  ## Absence is handled at the call site (presence-optional landing
  ## discipline); here an unreadable/present-but-invalid document is an
  ## error - as is an unresolved catalog root (S2b runtime seam: the path
  ## proc errs fail-closed, Q-013).
  let overlayPathRes = nimLibp2pBytesviewSliceOverlayPath()
  if overlayPathRes.isErr():
    return err(overlayPathRes.error)
  let overlayPath = overlayPathRes.get
  var node: JsonNode
  let nodeOpt = readJsonFile(overlayPath)
  if nodeOpt.isNone:
    return err("cannot read spec overlay " & overlayPath &
      " (missing, unreadable, or not valid JSON)")
  validateNimLibp2pBytesviewSliceOverlayNode(nodeOpt.get)


func overlayDeclaresLibp2pBytesviewSubject*(domain: NimLibp2pBytesviewSliceDomain;
    fnName, modulePath: string): bool {.raises: [].} =
  ## D4 membership for the bytesview slice overlay: the hit is a subject
  ## symbol the overlay governs - including the two constructed carrier names,
  ## so a canonical --target naming a carrier routes to the same synthesis a
  ## parsed-subject gate hit uses (carriers never appear in the subject
  ## parse, so without this they are not frontier-addressable at all). The
  ## module-path gate keeps the binding inert for every other subject tree.
  modulePath == domain.modulePath and
    (fnName in domain.symbols or fnName == BvSliceLenDefectCarrierName or
     fnName == BvSliceLenControlCarrierName)

func libp2pBytesviewCarrierTargetRouting*(target: string;
    domain: NimLibp2pBytesviewSliceDomain): tuple[
    routed: bool; fnName, modulePath: string] {.raises: [].} =
  ## Target routing for the bytesview slice carriers: a canonical
  ## ``module::fn`` target naming an overlay-governed symbol (carriers
  ## included, via `overlayDeclaresLibp2pBytesviewSubject`) routes to the
  ## carrier synthesizer when frontier resolution found no node - the carriers
  ## are constructed IR with no subject-parse presence, so a carrier target
  ## resolves to zero frontier nodes by construction. A BARE carrier name (no
  ## module qualifier) routes to the overlay's own module: the constructed
  ## carrier exists in exactly one module, so the bare name is unambiguous.
  ## Non-governed hits never route (routed=false).
  let (canonical, targetModule, targetFn) =
    splitCanonicalCarrierTarget(target)
  if not canonical:
    if target == BvSliceLenDefectCarrierName or
        target == BvSliceLenControlCarrierName:
      return (true, target, domain.modulePath)
    return (false, "", "")
  if overlayDeclaresLibp2pBytesviewSubject(domain, targetFn, targetModule):
    (true, targetFn, targetModule)
  else:
    (false, "", "")

proc verifyLibp2pBytesviewSubjectPin*(domain: NimLibp2pBytesviewSliceDomain;
    subjectRoot: string): Result[bool, string] {.raises: [], axiomDecision,
    axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The REAL subject-pin check (VS-2 PR-1 flip): the byte-hash semantics are
  ## the shared registry proc's (REGISTRY_SPEC section 2.4 - ONE pin-verify; the
  ## lane name feeds only the diagnostic prefix, so every message stays
  ## byte-identical to the retired per-lane body). When the governed module
  ## exists under this run's subject root its bytes must hash to
  ## subject.blobSha256 - any other content does not match the adopted
  ## subject and fails the run (fail-closed). A root without the governed
  ## module is INERT here (ok(false)). ok(true) = pin verified against the
  ## actual module bytes.
  verifySubjectBlobPin("bytesview slice", domain.modulePath,
    domain.subjectBlobSha256, subjectRoot)

proc verifyTomlD2AgentSubjectPin*(domain: TomlD2AgentOverlayDomain;
    subjectRoot: string): Result[bool, string] {.raises: [], axiomDecision,
    axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The REAL subject-pin check for the d2-agent lane (VS-2 PR-2 flip): the
  ## byte-hash semantics are the shared registry proc's (REGISTRY_SPEC section 2.4 -
  ## ONE pin-verify; the lane name feeds only the diagnostic prefix, so every
  ## message stays byte-identical to the retired per-lane body). When the
  ## governed module exists under this run's subject root its bytes must hash
  ## to subjectBlobSha256 - any other content does not match the adopted
  ## subject and fails the run (fail-closed). A root without the governed
  ## module is INERT here (ok(false)). ok(true) = pin verified against the
  ## actual module bytes.
  verifySubjectBlobPin("toml d2-agent", domain.modulePath,
    domain.subjectBlobSha256, subjectRoot)

# ---------------------------------------------------------------------------
# Generic Nim proposition sidecar with HASH-BOUND adoption
# (docs/spec/nim_stew_base36_sidecar_contract.md)
# ---------------------------------------------------------------------------
# Fifth out-of-tree explicit spec overlay, same authority pattern as the
# base36 sizing / base32 rem / base36 C_out / toml d2-agent overlays: the
# proposition over the READ-ONLY subject lives only in this repo's
# config/spec, is pinned to soExplicit by explicitSpecFromOverlay, and any
# present-but-parse/shape failure blocks `ax prove` (fail closed). Presence
# is OPTIONAL at the prepareProofRun call site (Amendment F two-PR landing
# discipline - config/spec/** is a non-closure companion): an ABSENT file
# logs an explicit inert-binding line and the run proceeds.
#
# What is NEW here is ADOPTION BINDING - the d2 lane's audit gap ("adoption
# = adoption (not authorship)" was documented but never mechanically
# enforced). The sidecar carries an adoption record whose adoptedSpecHash is
# the specification artifact's identity (SpecID = H(sorted canonicalSpecIR |
# origin | ruleVersion)) of the exact proposition content. The loader
# performs a TWO-STAGE check:
#   (i)  shape + closed-grammar validation (nim-sidecar-expr-v1 - the rust
#        lane's closed spec grammar family: additive ("==" additive)?,
#        'result'/declared value param idents, non-negative int literals,
#        '+', '==', parentheses; anything else fails closed);
#   (ii) the spec identity is RECOMPUTED from the loaded proposition content
#        and compared byte-exactly with adoption.adoptedSpecHash - any
#        post-adoption mutation of a clause, the ruleId, or the ruleVersion
#        invalidates the adoption mechanically (fail-closed error).
# The subject pin is likewise a REAL check, not a format check: the module
# bytes at the recorded path under the subject root must hash to
# adoption.subject.blobSha256 (verifySidecarSubjectPin) - a subject tree
# that presents the governed module with any other content fails the run.

const NimSidecarOverlayFile* = "nim_stew_base36_sidecar.json"
  ## Axiom-owned sidecar document name (Zero-Footprint; runtime root
  ## resolution via `runtimeSpecOverlayPath`).

const SidecarGrammarV1* = "nim-sidecar-expr-v1"
  ## The ONLY grammar version this engine accepts in adoption.grammarVersion.
  ## A document pinned to another grammar names a different contract and is
  ## rejected fail-closed (this engine version refuses what it cannot parse;
  ## a new grammar must ship with a new engine version).

type
  SidecarProposition* = object
    ## One adopted proposition instance: defect (expected SAT - the
    ## counterexample witness) or control (expected UNSAT - the injection
    ## guard). pre/post are the closed-grammar texts and their parsed IR;
    ## the parsed post's `result` slot is beta-spliced onto the ORIGINAL body
    ## at synthesis.
    kind*: string
    preText*: string
    postText*: string
    pre*: IRExpr
    post*: IRExpr

  SidecarDomain* = object
    ## The synthesis-relevant projection of the sidecar: which module+symbol
    ## key the adoption governs, the declared value parameter the
    ## propositions bind, the parsed propositions (defect + control), and
    ## the adoption record. Everything is parsed mechanically from the
    ## document - no subject names are hardcoded in the engine.
    modulePath*: string
    symbol*: string
    valueParam*: string
    ruleId*: string
    propositions*: seq[SidecarProposition]
    adoption*: SidecarAdoptionRecord

func sidecarCarrierName*(domain: SidecarDomain; kind: string): string {.
    raises: [].} =
  ## The synthesized carrier's kernel name for one proposition kind -
  ## derived from the governed symbol; never a symbol the subject declares.
  domain.symbol & "_sidecar_" & kind

func overlayDeclaresSidecarSubject*(domain: SidecarDomain; fnName,
    modulePath: string): bool {.raises: [].} =
  ## D4 membership for the sidecar: the EXACT module+symbol key the adoption
  ## pins. The module-path gate keeps the binding inert for every other
  ## subject tree.
  modulePath == domain.modulePath and fnName == domain.symbol

type
  SidecarParseResult* = object
    ## The closed-grammar parse outcome (the rust lane's SpecParseResult
    ## family, sidecar-owned so rejections name the sidecar clause and the
    ## grammar version).
    ok*: bool
    expr*: IRExpr
    reason*: string

func isSidecarIdentStart(c: char): bool {.raises: [].} = c in {'a'..'z', '_'}
func isSidecarIdentChar(c: char): bool {.raises: [].} = c in {'a'..'z', '0'..'9', '_'}

proc sidecarPrimary(s: string; pos: var int; paramNames: seq[string];
    clause: string): SidecarParseResult {.raises: [].}
proc sidecarAdditive(s: string; pos: var int; paramNames: seq[string];
    clause: string): SidecarParseResult {.raises: [].}

proc sidecarPrimary(s: string; pos: var int; paramNames: seq[string];
    clause: string): SidecarParseResult {.raises: [].} =
  ## primary := ident | non-negative-integer | "(" additive ")"
  ## The grammar is CLOSED (nim-sidecar-expr-v1): no operators beyond '+',
  ## '==', parentheses; no negative literals; no calls; no multiplication.
  ## Anything else is an explicit not-ok naming the sidecar clause.
  while pos < s.len and s[pos] in {' ', '\t'}: inc pos
  if pos >= s.len:
    return SidecarParseResult(ok: false, reason:
      "sidecar " & clause & " ended where a term was expected (grammar " &
      SidecarGrammarV1 & ")")
  let c = s[pos]
  if c == '(':
    inc pos
    let inner = sidecarAdditive(s, pos, paramNames, clause)
    if not inner.ok:
      return inner
    while pos < s.len and s[pos] in {' ', '\t'}: inc pos
    if pos >= s.len or s[pos] != ')':
      return SidecarParseResult(ok: false, reason:
        "sidecar " & clause & " expected ')' \u{2014} outside the closed grammar " &
        SidecarGrammarV1)
    inc pos
    return inner
  if c in {'0'..'9'}:
    let start = pos
    while pos < s.len and s[pos] in {'0'..'9'}: inc pos
    var value: int64 = 0
    for i in start ..< pos:
      let digit = int64(s[i].ord - '0'.ord)
      if value > (int64.high - digit) div 10:
        return SidecarParseResult(ok: false, reason:
          "sidecar " & clause & " integer literal overflow \u{2014} outside the " &
          "closed grammar " & SidecarGrammarV1)
      value = value * 10 + digit
    return SidecarParseResult(ok: true, expr: irLit(value))
  if isSidecarIdentStart(c):
    let start = pos
    inc pos
    while pos < s.len and isSidecarIdentChar(s[pos]): inc pos
    let name = s[start ..< pos]
    if name == "result" or name in paramNames:
      return SidecarParseResult(ok: true, expr: irVar(name, irTypeBitVec64()))
    return SidecarParseResult(ok: false, reason:
      "sidecar " & clause & " references unknown identifier '" & name &
      "' (neither 'result' nor the declared subject value parameter) \u{2014} fail-closed")
  SidecarParseResult(ok: false, reason:
    "sidecar " & clause & " character '" & c & "' is outside the closed " &
    "grammar " & SidecarGrammarV1 & " (identifiers, non-negative integer " &
    "literals, '+', '==', parentheses)")

proc sidecarAdditive(s: string; pos: var int; paramNames: seq[string];
    clause: string): SidecarParseResult {.raises: [].} =
  ## additive := primary ("+" primary)*
  let first = sidecarPrimary(s, pos, paramNames, clause)
  if not first.ok:
    return first
  result = first
  while true:
    while pos < s.len and s[pos] in {' ', '\t'}: inc pos
    if pos < s.len and s[pos] == '+':
      inc pos
      let rhs = sidecarPrimary(s, pos, paramNames, clause)
      if not rhs.ok:
        return rhs
      result = SidecarParseResult(ok: true, expr: irAdd(result.expr, rhs.expr))
    else:
      return

proc parseSidecarClosedExpr*(text: string; paramNames: seq[string];
    clause: string): SidecarParseResult {.raises: [].} =
  ## The CLOSED sidecar proposition parser (grammar nim-sidecar-expr-v1):
  ## `additive ( "==" additive )?`. Same grammar family as the rust lane's
  ## parseClosedSpecPost (the specAddAdd shape), sidecar-owned so the
  ## rejections name the sidecar clause and grammar version. Builds the
  ## IRExpr family - 'result'/params -> irVar(BV64; retyped to the subject's
  ## real parameter type at synthesis), '+' -> irAdd, '==' -> irEq, literals ->
  ## irLit. Anything else fails closed. proc, not func - the mutually
  ## recursive descent defeats the effect inference (the parseLlbcFile
  ## purity precedent); raises: [] still holds.
  var pos = 0
  let lhs = sidecarAdditive(text, pos, paramNames, clause)
  if not lhs.ok:
    return lhs
  while pos < text.len and text[pos] in {' ', '\t'}: inc pos
  if pos < text.len and text[pos] == '=':
    if pos + 1 >= text.len or text[pos + 1] != '=':
      return SidecarParseResult(ok: false, reason:
        "sidecar " & clause & " single '=' is outside the closed grammar " &
        SidecarGrammarV1 & " (only '==')")
    pos += 2
    let rhs = sidecarAdditive(text, pos, paramNames, clause)
    if not rhs.ok:
      return rhs
    while pos < text.len and text[pos] in {' ', '\t'}: inc pos
    if pos != text.len:
      return SidecarParseResult(ok: false, reason:
        "sidecar " & clause & " has trailing input after the equality \u{2014} " &
        "outside the closed grammar " & SidecarGrammarV1)
    return SidecarParseResult(ok: true, expr: irEq(lhs.expr, rhs.expr))
  if pos != text.len:
    return SidecarParseResult(ok: false, reason:
      "sidecar " & clause & " has unexpected trailing input \u{2014} outside the " &
      "closed grammar " & SidecarGrammarV1)
  lhs

func validateSidecarAdoption(node: JsonNode): Result[SidecarAdoptionRecord,
    string] {.raises: [].} =
  ## Fail-closed adoption record: the hash, the adoption-act fields, the
  ## grammar pin, and the subject pin must all be present and well-formed -
  ## a record that does not name WHAT it adopted, WHO adopted it, and WHICH
  ## subject bytes it binds is not an adoption.
  let adoption = node{"adoption"}
  if adoption.isNil or adoption.kind != JObject:
    return err("spec sidecar: adoption object required (hash-bound adoption record)")
  for field in ["adoptedSpecHash", "adopter", "adoptedAt", "basis",
                "grammarVersion", "provenance"]:
    if adoption{field}.getStr("").len == 0:
      return err("spec sidecar: adoption." & field & " is required " &
        "(hash-bound adoption record)")
  let adoptedHash = adoption{"adoptedSpecHash"}.getStr("")
  if adoptedHash.len != 64 or not adoptedHash.allCharsInSet(
      {'0'..'9', 'a'..'f', 'A'..'F'}):
    return err("spec sidecar: adoption.adoptedSpecHash must be a 64-hex digest")
  if adoption{"grammarVersion"}.getStr("") != SidecarGrammarV1:
    return err("spec sidecar: adoption.grammarVersion must be " &
      SidecarGrammarV1 & " (this engine refuses propositions pinned to " &
      "any other grammar)")
  let subject = adoption{"subject"}
  if subject.isNil or subject.kind != JObject:
    return err("spec sidecar: adoption.subject object required (subject pin)")
  for field in ["source", "module", "symbol"]:
    if subject{field}.getStr("").len == 0:
      return err("spec sidecar: adoption.subject." & field &
        " is required (subject pin)")
  let commit = subject{"commit"}.getStr("")
  if commit.len != 40 or not commit.allCharsInSet({'0'..'9', 'a'..'f'}):
    return err("spec sidecar: adoption.subject.commit must be a 40-hex commit")
  let blob = subject{"blobSha256"}.getStr("")
  if blob.len != 64 or not blob.allCharsInSet({'0'..'9', 'a'..'f', 'A'..'F'}):
    return err("spec sidecar: adoption.subject.blobSha256 must be a 64-hex digest")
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


proc validateSidecarOverlayNode*(node: JsonNode): Result[SidecarDomain, string] {.
    raises: [].} =
  ## The pure validation core of the sidecar loader - the TWO-STAGE adoption
  ## check (stage i: authority + shape + closed grammar; stage ii: spec
  ## identity recomputed from the loaded content vs adoption.adoptedSpecHash,
  ## byte-exact). Every rejection here blocks the run outright (fail closed).
  # -- STAGE (i): authority + shape + closed grammar --
  let specRes = explicitSpecFromOverlay(node)
  if specRes.isErr():
    return err("spec sidecar rejected: " & specRes.error)
  if node{"description"}.getStr("").len == 0:
    return err("spec sidecar: description is required (the claim's prose)")
  for field in ["semanticCaveats", "nonClaims"]:
    let arr = node{field}
    if arr.isNil or arr.kind != JArray or arr.len < 1:
      return err("spec sidecar: " & field & " must be a non-empty array")
    for e in arr:
      if e.kind != JString or e.getStr("").len == 0:
        return err("spec sidecar: " & field & " entries must be non-empty strings")
  let adoptionRes = validateSidecarAdoption(node)
  if adoptionRes.isErr():
    return err(adoptionRes.error)
  let valueParam = node{"valueParam"}.getStr("")
  if valueParam.len == 0 or not isIdentLike(valueParam):
    return err("spec sidecar: valueParam must name the subject's value " &
      "parameter (an identifier)")
  let propsNode = node{"propositions"}
  if propsNode.isNil or propsNode.kind != JArray or propsNode.len != 2:
    return err("spec sidecar: exactly 2 propositions (defect + control) required")
  var props: seq[SidecarProposition]
  var seen: array[2, bool]  # [defect, control]
  for p in propsNode:
    if p.isNil or p.kind != JObject:
      return err("spec sidecar: proposition entries must be objects")
    let kind = p{"kind"}.getStr("")
    if kind != "defect" and kind != "control":
      return err("spec sidecar: proposition kind must be defect or control")
    let slot = (if kind == "defect": 0 else: 1)
    if seen[slot]:
      return err("spec sidecar: duplicate " & kind & " proposition")
    seen[slot] = true
    let preText = p{"pre"}.getStr("")
    let postText = p{"post"}.getStr("")
    if preText.len == 0 or postText.len == 0:
      return err("spec sidecar: the " & kind &
        " proposition needs non-empty pre and post")
    let preRes = parseSidecarClosedExpr(preText, @[valueParam], kind & " pre")
    if not preRes.ok:
      return err(preRes.reason)
    let postRes = parseSidecarClosedExpr(postText, @[valueParam], kind & " post")
    if not postRes.ok:
      return err(postRes.reason)
    props.add(SidecarProposition(kind: kind, preText: preText,
      postText: postText, pre: preRes.expr, post: postRes.expr))
  if not (seen[0] and seen[1]):
    return err("spec sidecar: exactly one defect and one control proposition required")
  # One proposition content, two roles: canonicalSpecIR is the identity
  # carrier, the propositions block maps the same texts to defect/control.
  # The document must not be able to state them differently (no second
  # semantic source).
  let clauses = specRes.value.canonicalSpecIR
  if clauses != @[props[0].preText, props[0].postText,
                  props[1].preText, props[1].postText]:
    return err("spec sidecar: canonicalSpecIR must be exactly [defect.pre, " &
      "defect.post, control.pre, control.post] (one proposition content)")
  # -- STAGE (ii): HASH-BOUND ADOPTION --
  # Recompute the spec identity from the LOADED proposition content and
  # compare byte-exactly with the adoption record. Any post-adoption
  # mutation of a clause, the ruleId, or the ruleVersion changes the
  # identity and mechanically invalidates the adoption.
  let computed = specRes.value.specIdentity
  if computed != adoptionRes.get.adoptedSpecHash:
    return err("spec sidecar: adoption does not bind the current proposition " &
      "content (spec identity mismatch): the adoption record pins " &
      adoptionRes.get.adoptedSpecHash & ", the loaded proposition computes " &
      computed)
  ok(SidecarDomain(
    modulePath: adoptionRes.get.subject.module,
    symbol: adoptionRes.get.subject.symbol,
    valueParam: valueParam,
    ruleId: specRes.value.ruleId,
    propositions: props,
    adoption: adoptionRes.get))

proc loadNimSidecarOverlayDomain*(): Result[SidecarDomain, string] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D1 for the sidecar: read + validate via the same
  ## `explicitSpecFromOverlay` authority path as the predecessor overlays.
  ## Absence is handled at the call site (presence-optional landing
  ## discipline); here an unreadable/present-but-invalid document is an
  ## error.
  var node: JsonNode
  let pathRes = runtimeSpecOverlayPath(NimSidecarOverlayFile)
  if pathRes.isErr():
    return err("cannot resolve the spec overlay directory (fail-closed): " &
      pathRes.error)
  let overlayPath = pathRes.get
  let nodeOpt = readJsonFile(overlayPath)
  if not nodeOpt.isSome:
    return err("cannot read spec sidecar " & overlayPath &
      " (unreadable or not valid JSON)")
  validateSidecarOverlayNode(nodeOpt.get)


proc verifySidecarSubjectPin*(domain: SidecarDomain; subjectRoot: string):
    Result[bool, string] {.raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The REAL subject-pin check for the sidecar lane (VS-2 PR-3 flip): the
  ## byte-hash semantics are the shared registry proc's (REGISTRY_SPEC section 2.4 -
  ## ONE pin-verify). The lane's diagnostic voice is preserved byte-for-byte:
  ## `lane` = "sidecar" (the retired body's prefix) and the adoption-record
  ## mismatch wording. When the governed module exists under this run's
  ## subject root, its bytes must hash to adoption.subject.blobSha256 - a
  ## tree that presents the governed module with any other content does not
  ## match the adoption's subject and fails the run (fail-closed). When the
  ## module does not exist under the subject root the lane is INERT here
  ## (ok(false)): the membership gate could never match this tree either,
  ## and a committed sidecar must not block runs on subjects it does not
  ## govern. ok(true) = pin verified against the actual module bytes.
  verifySubjectBlobPin("sidecar", domain.adoption.subject.module,
    domain.adoption.subject.blobSha256, subjectRoot, spwAdoptionRecord)

# ---------------------------------------------------------------------------
# nim-libp2p Kademlia ticket-wait signing-input truncation binding overlay
# (docs/spec/nim_libp2p_ticket_wait_truncation_contract.md)
# ---------------------------------------------------------------------------
# Second arithmetic-law-shape lane: same authority pattern as the bytesview
# slice overlay (the claim over the READ-ONLY subject lives only in this
# repo's config/spec, is pinned to soExplicit by explicitSpecFromOverlay, and
# any present-but-parse/shape failure blocks `ax prove` fail-closed).
#
# The adopted law: the signing input for a ticket's wait duration must
# distinguish semantic wait values -- ticketWait(w) == w. The constructed
# defect model (protobuf.nim:186: toBytesBE(...seconds.uint32)) is the 32-bit
# truncation, expressed in the CLOSED arithmetic body grammar as
# w - 4294967296 over the single wrap window 4294967296 <= w <= 4294967297.
# The carriers are CONSTRUCTED IR; the overlay states the LAW as DATA
# (canonicalSpecIR names one law symbol per carrier and states its body), so
# the engine hardcodes no law content -- only the carrier/law NAMES.

proc nimLibp2pTicketWaitOverlayPath*(): Result[string, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Axiom-owned overlay path (Zero-Footprint; runtime root resolution --
  ## `resolveExternalSubjectSpecDir`: AXIOM_ROOT first, else the strict
  ## anchor walk from the binary location). A tree-external anchor miss is a
  ## catalog read failure, fail-closed (Q-013).
  let dirRes = resolveExternalSubjectSpecDir()
  if dirRes.isErr():
    return err(dirRes.error)
  ok(dirRes.get / "nim_libp2p_ticket_wait_truncation.json")

const TicketWaitDefectCarrierName* = "ticketWaitSigningTruncated"
  ## Name of the synthesized DEFECT carrier -- the model of the wait seconds
  ## truncated to 32 bits (overlay canonicalSpecIR). SAT expected: the model
  ## violates the adopted law for every w in the domain.

const TicketWaitControlCarrierName* = "ticketWaitSigningControl"
  ## Name of the synthesized CONTROL carrier -- the adopted law restated as
  ## the control model. UNSAT expected: it agrees with the adopted law for
  ## every w in the domain. A control SAT would indict the spec injection.

const TicketWaitDefectLawName* = "ticketWaitLaw"
  ## Name of the ADOPTED LAW symbol of the defect carrier -- the signing input
  ## distinguishes the semantic wait value. The law's BODY is data (stated in
  ## the overlay); only its NAME is a binding identity.

const TicketWaitControlLawName* = "ticketWaitLawControl"
  ## Name of the ADOPTED LAW symbol of the control carrier. The law's BODY is
  ## data; only its NAME is a binding identity.

const TicketWaitReplayTemplateId* = "ticket-wait-v1"
  ## The ticket-wait replay harness (contract Sec.4), named by its
  ## closed-template-registry key: the template BODY lives only in the
  ## engine-owned registry (`external_subject_registry.replayTemplate`, body
  ## `replayTemplateTicketWaitV1`); spec text never travels in JSON. <module>
  ## is fixed by the overlay pin at synthesis; <lit> renders the solver's
  ## model value of w at replay time.

type
  NimLibp2pTicketWaitDomain* = object
    ## The synthesis-relevant projection of the ticket-wait overlay: which
    ## module and symbols it governs, the adopted wait domain (bounds), the
    ## two carrier MODELS and the two adopted LAW sides (all parsed
    ## mechanically from the overlay's canonicalSpecIR -- no subject names and
    ## no law content are hardcoded in the engine), the subject blob digest
    ## the pin is verified against, and the carriers' grounding.
    modulePath*: string
    symbols*: seq[string]
    importModule*: string  ## the import path the replay harness uses
    subjectBlobSha256*: string ## the subject module bytes the pin binds
    domainVar*: string     ## the wait variable every clause quantifies (w)
    domainLower*: int64    ## from the "<low> <= <v>" clause
    domainBound*: int64    ## from the "<v> <= <high>" clause
    defectModel*: IRExpr   ## the defect carrier's model -- the truncation
                           ## restricted to the wrap window (w - 2^32)
    defectLaw*: IRExpr     ## the defect carrier's law side (w)
    controlModel*: IRExpr  ## the control carrier's model (w)
    controlLaw*: IRExpr    ## the control carrier's law side (w)
    defectGroundingSymbol*: string
    controlGroundingSymbol*: string
    defectGroundingLines*: string
    controlGroundingLines*: string
    ruleId*: string        ## the overlay spec's ruleId (carrier binding digest)

func validateNimLibp2pTicketWaitOverlayNode*(node: JsonNode):
    Result[NimLibp2pTicketWaitDomain, string] {.raises: [], axiomDecision.} =
  ## The pure validation core of the ticket-wait loader -- the document rules
  ## the I/O-bound loader enforces, exposed so the fail-closed rejections are
  ## testable without rewriting the pinned overlay file.
  let specRes = explicitSpecFromOverlay(node)
  if specRes.isErr():
    return err("spec overlay rejected: " & specRes.error)
  let ownership = validateOwnershipObject(node)
  if ownership.isErr():
    return err(ownership.error)
  let subjectRes = validateSubjectPinObject(node{"subject"})
  if subjectRes.isErr():
    return err(subjectRes.error)
  let (modulePath, symbols, blobSha256) = subjectRes.get
  let carriersRes = validateCarrierPair(node, TicketWaitDefectCarrierName,
    TicketWaitControlCarrierName)
  if carriersRes.isErr():
    return err(carriersRes.error)
  let clauses = specRes.value.canonicalSpecIR
  # The adopted claim states EXACTLY: the two domain bounds and FOUR named
  # definitions -- the defect law, the defect model, the control law and the
  # control model.
  if clauses.len != 6:
    return err("spec overlay: canonicalSpecIR must contain exactly the " &
      "'<low> <= <v>', '<v> <= <high>' and the four named definitions (" &
      TicketWaitDefectLawName & ", " & TicketWaitDefectCarrierName & ", " &
      TicketWaitControlLawName & ", " & TicketWaitControlCarrierName & ")")
  let lowerParsed = parseLowerDomainClause(clauses[0])
  if lowerParsed.isNone:
    return err("spec overlay: clause 1 must be '<low> <= <var>'")
  let (lower, domainVar) = lowerParsed.get
  let upperParsed = parseUpperDomainClause(clauses[1])
  if upperParsed.isNone:
    return err("spec overlay: clause 2 must be '<var> <= <high>'")
  let (upperVar, bound) = upperParsed.get
  if domainVar != upperVar:
    return err("spec overlay: the domain clauses must bind one variable")
  if lower > bound:
    return err("spec overlay: the domain is empty (lower > upper)")
  var defs: seq[(string, string, IRExpr)]
  for i in 2 ..< 6:
    let parsed = parseBvNamedDefClause(clauses[i])
    if parsed.isNone:
      return err("spec overlay: clause " & $(i + 1) & " must be a named " &
        "definition '<fn>(<var>) == <body>'")
    let (fn, arg, bodyText) = parsed.get
    if arg != domainVar:
      return err("spec overlay: clause " & $(i + 1) &
        " must quantify the domain variable '" & domainVar & "'")
    let body = parseBvArithBody(bodyText, domainVar)
    if body.isNone:
      return err("spec overlay: clause " & $(i + 1) & " states its body " &
        "outside the closed grammar ('<var>', '<var> + <INT>', " &
        "'<var> - <INT>')")
    for existing in defs:
      if existing[0] == fn:
        return err("spec overlay: duplicate definition '" & fn & "'")
    defs.add((fn, arg, body.get))
  func definitionOf(name: string): Option[IRExpr] {.raises: [].} =
    for d in defs:
      if d[0] == name:
        return some(d[2])
    none(IRExpr)
  let defectModel = definitionOf(TicketWaitDefectCarrierName)
  let defectLaw = definitionOf(TicketWaitDefectLawName)
  let controlModel = definitionOf(TicketWaitControlCarrierName)
  let controlLaw = definitionOf(TicketWaitControlLawName)
  if defectModel.isNone or defectLaw.isNone or controlModel.isNone or
      controlLaw.isNone:
    return err("spec overlay: canonicalSpecIR must define " &
      TicketWaitDefectLawName & ", " & TicketWaitDefectCarrierName & ", " &
      TicketWaitControlLawName & " and " & TicketWaitControlCarrierName)
  let importModule = block:
    let parts = modulePath.splitFile()
    if parts.name.len == 0:
      return err("spec overlay: subject.module must name a Nim module file")
    if parts.dir.len == 0 or parts.dir == ".":
      parts.name
    else:
      parts.dir / parts.name
  let carriers = carriersRes.get
  ok(NimLibp2pTicketWaitDomain(
    modulePath: modulePath, symbols: symbols,
    importModule: importModule,
    subjectBlobSha256: blobSha256,
    domainVar: domainVar, domainLower: lower, domainBound: bound,
    defectModel: defectModel.get, defectLaw: defectLaw.get,
    controlModel: controlModel.get, controlLaw: controlLaw.get,
    defectGroundingSymbol: carriers.defectSymbol,
    controlGroundingSymbol: carriers.controlSymbol,
    defectGroundingLines: carriers.defectLines,
    controlGroundingLines: carriers.controlLines,
    ruleId: specRes.value.ruleId))

proc loadNimLibp2pTicketWaitOverlayDomain*():
    Result[NimLibp2pTicketWaitDomain, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D1 for the ticket-wait overlay: read + validate via the same
  ## `explicitSpecFromOverlay` authority path as the predecessor overlays.
  ## Absence is handled at the call site (presence-optional landing
  ## discipline); here an unreadable/present-but-invalid document is an
  ## error -- as is an unresolved catalog root (S2b runtime seam, Q-013).
  let overlayPathRes = nimLibp2pTicketWaitOverlayPath()
  if overlayPathRes.isErr():
    return err(overlayPathRes.error)
  let overlayPath = overlayPathRes.get
  var node: JsonNode
  let nodeOpt = readJsonFile(overlayPath)
  if nodeOpt.isNone:
    return err("cannot read spec overlay " & overlayPath &
      " (missing, unreadable, or not valid JSON)")
  validateNimLibp2pTicketWaitOverlayNode(nodeOpt.get)

