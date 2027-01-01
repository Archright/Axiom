## VS-2 external-subject binding registry — PR-0 unit tests
## (REGISTRY_SPEC.md §2 registry core + §4 P0-1 test overlay).
##
## Measured here:
##   1.  Load: the fixture overlay registers through the GENERIC loader with
##       specDir pointed at tests/fixtures/spec_overlays/ — an engine-unknown
##       document, zero engine registration. The six adapter-backed production
##       lanes now carry their EXPLICIT v2 envelope (group 1b verifies the
##       triple AND its identity-neutrality against the compat projection); the
##       varint seam lane (no installed adapter) still parses through the
##       compat mapping.
##   2.  Envelope rejections: every closed-vocabulary violation fails the
##       load with a message naming the rule (duplicate specId, UNKNOWN
##       capability, unknown observation kind incl. the named FUTURE kind
##       write-read-roundtrip, the reserved <expr> slot, unknown templateId,
##       importModule != recomputed derivation, constructedIrTargets !=
##       carriers, equal-precedence subject overlap, malformed pin).
##   3.  Adapter validation (pure): the d2 grammar rules verbatim, exercised
##       through the UNMODIFIED lane validator validateTomlD2AgentOverlayNode
##       (wrong clause count, non-set-equal control, duplicate defect
##       carrier, exclusion duplicates, bad 64-hex blob).
##   4.  Synthesize → census: fixture carriers published through the shared
##       publishExternalCandidate core; single-origin parse bound with the
##       stamped single-call-bool replay harness.
##   5.  Tri-state + fail-closed legs.
##   6.  Wave entry rename asymmetry (wrDefectOnly / wrOwnName).
##   7.  Determinism: two loads — identical projections, identical order.
##   8.  NOT-an-adoption guard: the fixture carries no adoption object and
##       no real subject identity, and the registry requires none for
##       constructed-gate.
##
## DIVERGENCE NOTE (spec §4 vs PR-0 reality, documented for the report):
## the d2 lane validator pins carrier NAMES (d2StringGateReject/
## d2CommentGateReject — axiom_engine.nim validateD2Carriers), so the
## fixture-named document cannot pass the d2 GRAMMAR validator; the grammar
## rules are therefore exercised with d2-named mutations of the committed
## spec (group 3), while the REGISTRY envelope — the generic layer PR-0
## introduces — accepts the fixture names (group 1/2). The name
## parameterization is the PR-2 adapter work.

import std/[algorithm, json, os, options, strutils, unittest]
import ../../src/core/results
import ../../src/core/crypto/hash_kernel
import ../../src/core/utils/repo_root
import ../../src/core/utils/canonical_projection
import ../../src/core/trusted/axiom_ir
import ../../src/core/trusted/axiom_ir_helpers
import ../../src/core/trusted/axiom_pragmas
import ../../src/core/trusted/rust_canonical
import ../../src/core/trusted/specification_artifact
import ../../src/infrastructure/external_ir_materializer
import ../../src/cli/axiom_engine
import ../../src/cli/external_subject_registry
import ../../src/cli/proposition_intake
import ../../src/verification/obligation/candidate_eligibility
import ../../src/verification/obligation/canonical_verification
import ../../src/verification/counterexample_replay
import ../../src/verification/accounting/run_accounting
import ../../src/verification/extraction_agreement
import ../../src/verification/llbc_to_canonical
import ../../src/verification/rust_extraction_agreement
import ../../src/verification/rust_rust_pipeline
import ../../src/infrastructure/ir_binary_codec
import ../../src/cli/lane_definition

putEnv("AXIOM_STATE_DIR", getTempDir() / "ax_vs2_registry_test_state")

const fixtureSpecDir = repoRootConst() / "tests" / "fixtures" / "spec_overlays"
const fixtureDocName = "constructed_gate_fixture.json"
const fixtureModuleRel = "fixture_gate_subject/fixture_gate_subject.nim"
const fixtureModuleAbs = fixtureSpecDir / fixtureModuleRel
const fixtureExaminedFn = "gateAccept"
const fixtureRuleId = "external:fixture/constructed-gate"
const fixtureDerivationRule = "fixture-gate-model-v1|rule=" & fixtureRuleId &
  "|grounding=" & fixtureModuleRel & ":21-23"

proc fixtureDoc(): JsonNode =
  parseJson(readFile(fixtureSpecDir / fixtureDocName))

proc fixtureModuleBytes(): string =
  readFile(fixtureModuleAbs)

proc fixtureResolver(): ModuleContentResolver =
  result = proc(modulePath: string): Option[string] {.raises: [].} =
    try:
      if modulePath == fixtureModuleRel:
        some(readFile(fixtureModuleAbs))
      else:
        none(string)
    except CatchableError:
      none(string)

proc writeTempSpecDir(name: string; docs: seq[tuple[n, c: string]]): string =
  ## A temp specDir the generic loader can be pointed at (the loader seam —
  ## no engine hook, no env var).
  result = getTempDir() / "ax_vs2_registry_specs" / name
  if dirExists(result):
    removeDir(result)
  createDir(result)
  for d in docs:
    writeFile(result / d.n, d.c)

proc registryProjection(reg: ExternalSubjectRegistry): seq[string] =
  ## Deterministic (precedence, specRelPath)-ordered identity projection —
  ## the parity-summary shape.
  for entry in reg.entries:
    result.add($entry.precedence & "|" & entry.specRelPath & "|" &
      entry.specId & "|" & $entry.capability & "|" & $entry.presence)

proc fixtureCarriers(): tuple[defect, control: IRFuncDef] =
  ## The fixture carriers as CONSTRUCTED IR (built fresh per call — IRExpr
  ## is a ref and parents must not share nodes). The claim is stated
  ## post-splice directly: gate(c) == forbid(c) for the defect, forbid ==
  ## forbid for the control — free variables exactly the byte parameter.
  proc gateIr(): IRExpr =
    let cVar = irVar("c", irTypeBitVec64())
    irOr(irOr(irEq(cVar, irLit(2)), irEq(cVar, irLit(9))),
         irOr(irEq(cVar, irLit(11)), irEq(cVar, irLit(127))))
  proc forbidIr(): IRExpr =
    let cVar = irVar("c", irTypeBitVec64())
    irOr(irOr(irLe(cVar, irLit(8)),
              irAnd(irGe(cVar, irLit(10)), irLe(cVar, irLit(31)))),
         irEq(cVar, irLit(127)))
  proc domainPreconditions(): seq[IRExpr] =
    let cVar = irVar("c", irTypeBitVec64())
    result = @[irGe(cVar, irLit(1)), irLe(cVar, irLit(255))]
    for e in @[10'i64, 13, 34, 92]:
      result.add(irNot(irEq(cVar, irLit(e))))
  var defect = IRFuncDef(
    name: "fixtureGateReject",
    params: @[IRFuncParam(name: "c", ty: irTypeBitVec64())],
    retType: irTypeBool(),
    body: gateIr())
  defect.preConditions = domainPreconditions()
  defect.postConditions = @[irEq(gateIr(), forbidIr())]
  defect.translationLossFree = true
  defect.bindingUniverseComplete = true
  defect.propositionRegionLossFree = true
  defect.lossOutsideBindingRegions = false
  var control = IRFuncDef(
    name: "fixtureControlReject",
    params: @[IRFuncParam(name: "c", ty: irTypeBitVec64())],
    retType: irTypeBool(),
    body: forbidIr())
  control.preConditions = domainPreconditions()
  control.postConditions = @[irEq(forbidIr(), forbidIr())]
  control.translationLossFree = true
  control.bindingUniverseComplete = true
  control.propositionRegionLossFree = true
  control.lossOutsideBindingRegions = false
  (defect, control)

proc stampedFixtureParseBound(): SubjectParseBoundComponents =
  ## The single-origin claim-carrier measurement over the REAL fixture
  ## bytes, plus the replay harness stamped from the CLOSED template
  ## registry (the <module> slot fixed at synthesis).
  var parseBound = measureClaimCarrierParseBoundComponents(
    fixtureModuleBytes(), fixtureExaminedFn, fixtureDerivationRule)
  parseBound.replayHarnessTemplate =
    replayTemplate("single-call-bool-v1").get.replace(
      ReplayModulePlaceholder, "fixture_gate_subject")
  parseBound

# ---------------------------------------------------------------------------
# Group 1 — Load (generic loader, fixture + the six production lanes)
# ---------------------------------------------------------------------------

suite "registry load — generic loader over fixtureDir and config/spec":

  test "the engine-unknown fixture overlay registers through the generic loader":
    let regRes = loadExternalSubjectRegistry(fixtureSpecDir)
    check regRes.isOk()
    let reg = regRes.get()
    check reg.entries.len == 1
    let entry = reg.entries[0]
    check entry.capability == capConstructedGate
    check entry.presence == ppOptional
    check entry.precedence == 50
    check entry.specRelPath == fixtureDocName
    check entry.specId == "SPEC-FIXTURE-CONSTRUCTED-GATE"
    check entry.ruleId == fixtureRuleId
    check entry.governedModule == fixtureModuleRel
    check entry.governedSymbols == @["gateAccept"]
    check entry.governedBlobSha256 ==
      "22bcb66d6e8261b8b2924f6909017003b50a87ed1e9385cbe5416475f83c015a"
    check entry.constructed.isSome
    check entry.constructed.get.symbols ==
      @["fixtureGateReject", "fixtureControlReject"]
    check entry.constructed.get.allowBare == false
    check entry.replay.isSome
    check entry.replay.get.templateId == "single-call-bool-v1"
    check entry.replay.get.importModule == "fixture_gate_subject"
    check entry.replay.get.observation == obsSingleCallBool
    check entry.replay.get.slots == @["<module>", "<lit>"]

  test "the production lane catalog parses into schema v2 (all nine documents load)":
    # Group 1b pins the six adapter-backed lanes' EXPLICIT envelope triples.
    # This test pins the CATALOG-LEVEL invariants: total membership, the
    # (precedence, specRelPath) total order, the envelope-derived governed
    # sets. The varint seam lane (no installed adapter) classifies through
    # the compat projection -- adoption object -> body-carry, optional,
    # precedence 10, ordered before the sidecar by specRelPath. The
    # jrpc-errclass lane ships flipped from birth: v2 envelope keys,
    # precedence 70, presence-optional.
    let regRes = loadExternalSubjectRegistry(
      repoRootConst() / "config" / "spec")
    check regRes.isOk()
    let reg = regRes.get()
    check reg.entries.len == 9
    let expected: seq[tuple[prec: int; rel, sid: string; cap: ExternalSubjectCapability;
        pres: PresencePolicy]] = @[
      (10, "nim_libp2p_varint_roundtrip.json", "SPEC-LIBP2P-VARINT-RT", capBodyCarry, ppOptional),
      (10, "nim_stew_base36_sidecar.json", "SPEC-B36-SIDECAR", capBodyCarry, ppOptional),
      (20, "nim_stew_base36_cout_spec.json", "SPEC-B36-COUT", capBodyCarry, ppMandatory),
      (30, "base36_sizing_relational_spec.json", "SPEC-B36-RELATIONAL", capBetaComposition, ppMandatory),
      (40, "nim_stew_base32_rem_spec.json", "SPEC-B32-REM-RANGE", capTermSplice, ppMandatory),
      (50, "toml_d2_agent_spec.json", "SPEC-TOML-D2-AGENT", capConstructedGate, ppOptional),
      (60, "nim_libp2p_bytesview_slice.json", "SPEC-LIBP2P-BV-SLICE", capArithmeticLaw, ppOptional),
      (70, "json_rpc_errcode_class.json", "JRPC-ERRCLASS", capJrpcErrclass, ppOptional),
      (80, "nim_libp2p_ticket_wait_truncation.json", "SPEC-LIBP2P-TICKET-WAIT", capTicketWait, ppOptional)]
    for i, want in expected:
      check reg.entries[i].precedence == want.prec
      check reg.entries[i].specRelPath == want.rel
      check reg.entries[i].specId == want.sid
      check reg.entries[i].capability == want.cap
      check reg.entries[i].presence == want.pres
    # strictly ascending (precedence, specRelPath) — the total order
    for i in 1 ..< reg.entries.len:
      let a = reg.entries[i - 1]
      let b = reg.entries[i]
      check (a.precedence, a.specRelPath) < (b.precedence, b.specRelPath)
    # governed sets, envelope-derived
    check reg.entries[0].governedModule == "libp2p/varint.nim"
    check reg.entries[0].governedSymbols == @["putUVarint", "getUVarint"]
    check reg.entries[1].governedModule == "stew/base36.nim"
    check reg.entries[1].governedSymbols == @["decodedLength"]
    check reg.entries[4].governedModule == "stew/base32.nim"
    check reg.entries[5].governedModule == "toml_serialization/lexer.nim"
    check reg.entries[6].governedModule == "libp2p/utils/bytesview.nim"
    check reg.entries[7].governedModule == "json_rpc/errors.nim"
    check reg.entries[7].governedSymbols == @["new"]
    check reg.entries[8].governedModule == "libp2p/protocols/kademlia/protobuf.nim"
    check reg.entries[8].governedSymbols == @["toBytes"]

  test "VS-2 PR-3: the sidecar SpecID is byte-stable across the lane flip":
    # REGISTRY_SPEC §6.1 / §5 PR-3: the flip moves the two-stage validator
    # behind the adapter WITHOUT rotating the SpecID — specIdentity (the
    # H(sorted canonicalSpecIR | ord(soExplicit) | ruleVersion) carrier) and
    # adoption.adoptedSpecHash must both still be the hash the adoption
    # recorded, so every sealed artifact chain stays valid. The stage-(ii)
    # recompute runs on every load; this pins the VALUE as well.
    const sidecarDoc = repoRootConst() / "config" / "spec" /
      "nim_stew_base36_sidecar.json"
    const sidecarAdoptedSpecHash =
      "3f55eaa79f3708894a04d62bc7ac32c9e2a8fe84d4f575348318d7290d237ea8"
    let node = parseJson(readFile(sidecarDoc))
    check node{"adoption"}{"adoptedSpecHash"}.getStr("") == sidecarAdoptedSpecHash
    let specRes = explicitSpecFromOverlay(node)
    check specRes.isOk()
    check specRes.value.specIdentity == sidecarAdoptedSpecHash
    # And the registry load itself stays green (the validator's stage-ii
    # recompute accepts the document — the flip moved no identity input).
    let regRes = loadExternalSubjectRegistry(
      repoRootConst() / "config" / "spec")
    check regRes.isOk()

  test "the closed template registry matches the engine's legacy templates byte-for-byte":
    # VS-2 PR-2: the d2 harness body moved INTO the closed registry (the
    # engine's legacy const died with the lane flip); the byte-identity pin
    # survives as the literal the retired const held.
    check replayTemplate("d2-gate-reject-v1").get ==
      "import <module>\n" &
      "var observedReject = false\n" &
      "try:\n" &
      "  discard Toml.decode(\"k = \\\"a\" & chr(<lit>) & \"b\\\"\", TomlValueRef)\n" &
      "except TomlError:\n" &
      "  observedReject = true\n" &
      "echo \"AXIOM_REPLAY_BEGIN\"\n" &
      "echo $observedReject\n" &
      "echo \"AXIOM_REPLAY_END\"\n"
    # VS-2 PR-1: the bv harness body moved INTO the closed registry (the
    # engine's legacy const died with the lane flip); the byte-identity pin
    # survives as the literal the retired const held.
    check replayTemplate("bv-slice-len-v1").get ==
      "import <module>\n" &
      "var bv = BytesView.init(@[byte 1, 2, 3, 4, 5, 6])\n" &
      "echo \"AXIOM_REPLAY_BEGIN\"\n" &
      "echo $(bv.toOpenArray(1, <lit>).len)\n" &
      "echo \"AXIOM_REPLAY_END\"\n"

# ---------------------------------------------------------------------------
# Group 1b -- the six adapter-backed production lanes carry their EXPLICIT v2
# envelope (explicit-v2 declaration; the compat projection remains live for
# the adapter-less varint seam lane). The flip must be IDENTITY-NEUTRAL:
# the additive keys classify the document through the strict v2 path, while the
# same document with only those keys removed still projects to the SAME
# (capability, presencePolicy, precedence) triple through
# `compatLaneEnvelopeProjection` -- so `canonicalSpecIR`, `specOrigin` and
# `ruleVersion` (the SpecID inputs) are untouched and a v2 document remains
# forward-run-safe under the pre-migration engine (REGISTRY_SPEC sec-1, sec-1.4).
# ---------------------------------------------------------------------------

const v2EnvelopeKeys = ["capability", "presencePolicy", "precedence",
                        "constructedIrTargets", "replay"]
  ## The five ADDITIVE schema-v2 envelope keys. The first three are the
  ## classification triple; the last two are capability-payload envelopes.

type LaneEnvelopeExpectation = tuple[rel: string;
  cap: ExternalSubjectCapability; pres: PresencePolicy; prec: int]

const sixAdapterBackedLanes: array[6, LaneEnvelopeExpectation] = [
  # (precedence, specRelPath, capability, presence) -- REGISTRY_SPEC sec-1.4.
  (rel: "nim_stew_base36_sidecar.json", cap: capBodyCarry,
   pres: ppOptional, prec: 10),
  (rel: "nim_stew_base36_cout_spec.json", cap: capBodyCarry,
   pres: ppMandatory, prec: 20),
  (rel: "base36_sizing_relational_spec.json", cap: capBetaComposition,
   pres: ppMandatory, prec: 30),
  (rel: "nim_stew_base32_rem_spec.json", cap: capTermSplice,
   pres: ppMandatory, prec: 40),
  (rel: "toml_d2_agent_spec.json", cap: capConstructedGate,
   pres: ppOptional, prec: 50),
  (rel: "nim_libp2p_bytesview_slice.json", cap: capArithmeticLaw,
   pres: ppOptional, prec: 60)]

proc committedSpecDoc(name: string): JsonNode =
  parseJson(readFile(repoRootConst() / "config" / "spec" / name))

proc withoutV2Envelope(doc: JsonNode; removedCount: var int): JsonNode =
  ## The same document with ONLY the additive v2 envelope keys removed --
  ## every legacy field (canonicalSpecIR, specOrigin, ruleVersion, the lane
  ## payload) is carried verbatim. This is the pre-flip shape, so the loader
  ## classifies it through `compatLaneEnvelopeProjection`. `removedCount`
  ## reports how many of the five keys the document actually stated (3 for
  ## the four lanes with no constructed carriers / replay harness, 5 for d2
  ## and bv). The caller passes a copy: `delete` mutates in place (JsonNode
  ## is a ref).
  result = doc
  removedCount = 0
  for key in v2EnvelopeKeys:
    if result.hasKey(key):
      result.delete(key)
      inc removedCount

proc singleLoadedEntry(dir: string): RegistryEntry =
  let regRes = loadExternalSubjectRegistry(dir)
  check regRes.isOk()
  if regRes.isErr():
    raise newException(ValueError, "registry load failed: " & regRes.error)
  let reg = regRes.get()
  check reg.entries.len == 1
  reg.entries[0]

proc committedRegistry(): ExternalSubjectRegistry =
  let regRes = loadExternalSubjectRegistry(repoRootConst() / "config" / "spec")
  check regRes.isOk()
  if regRes.isErr():
    raise newException(ValueError,
      "committed catalog unavailable: " & regRes.error)
  regRes.get()

suite "production envelope flip -- explicit v2 triple, identity-neutral (compat parity)":

  test "each lane carries its explicit v2 triple AND the stripped copy projects identically":
    let reg = committedRegistry()
    for want in sixAdapterBackedLanes:
      var found = false
      var entry: RegistryEntry
      for e in reg.entries:
        if e.specRelPath == want.rel:
          found = true
          entry = e
          break
      check found
      # (a) the LOADED entry exposes the expected explicit envelope triple,
      # and the document really states it -- `capability` present is the
      # strict-v2 route (the compat projection never runs for it).
      check entry.capability == want.cap
      check entry.presence == want.pres
      check entry.precedence == want.prec
      check entry.raw{"capability"}.getStr("") == $want.cap
      check entry.raw{"presencePolicy"}.getStr("") == $want.pres
      check entry.raw{"precedence"}.getInt(-1) == want.prec
      # (b) identity-neutral flip: the same document with ONLY the v2 envelope
      # keys stripped loads through the compat projection to the SAME triple.
      let strictDoc = committedSpecDoc(want.rel)
      var removedKeys = 0
      let stripped = withoutV2Envelope(strictDoc.copy(), removedKeys)
      # the strip removed the keys themselves and nothing else
      for key in v2EnvelopeKeys:
        check stripped.hasKey(key) == false
      check removedKeys == strictDoc.len - stripped.len
      # d2/bv state all five envelope keys; the other four only the triple
      check removedKeys == (if want.cap in {capConstructedGate, capArithmeticLaw}:
                              5 else: 3)
      # every legacy/identity field survives the strip byte-identically
      for key in ["specId", "specOrigin", "ruleId", "ruleVersion", "contract",
                  "canonicalSpecIR", "claimOwnership", "subject", "carriers",
                  "adoption", "claimConstant", "theorem", "propositions"]:
        if strictDoc.hasKey(key):
          check stripped.hasKey(key)
          check stripped{key} == strictDoc{key}
      let dir = writeTempSpecDir(
        "envelope_strip_" & want.rel.changeFileExt(""),
        @[(want.rel, $stripped)])
      let compatEntry = singleLoadedEntry(dir)
      check (compatEntry.capability, compatEntry.presence,
             compatEntry.precedence) == (want.cap, want.pres, want.prec)
      # the two routes agree on every other registry identity field -- only
      # the classification route differs (no second semantic source)
      check compatEntry.specId == entry.specId
      check compatEntry.ruleId == entry.ruleId
      check compatEntry.governedModule == entry.governedModule
      check compatEntry.governedSymbols == entry.governedSymbols
      check compatEntry.governedBlobSha256 == entry.governedBlobSha256
      # the SpecID itself (sorted canonicalSpecIR | origin | ruleVersion) is
      # byte-stable across the flip -- the flip moves no identity input
      let strictSpec = explicitSpecFromOverlay(strictDoc)
      let compatSpec = explicitSpecFromOverlay(stripped)
      check strictSpec.isOk()
      check compatSpec.isOk()
      check strictSpec.value.specIdentity == compatSpec.value.specIdentity

  test "d2 and bv expose their constructed targets and replay spec; the other four declare neither":
    let reg = committedRegistry()
    var d2 = RegistryEntry()
    var bv = RegistryEntry()
    for e in reg.entries:
      if e.specRelPath == "toml_d2_agent_spec.json": d2 = e
      if e.specRelPath == "nim_libp2p_bytesview_slice.json": bv = e
    check d2.specId == "SPEC-TOML-D2-AGENT"
    check bv.specId == "SPEC-LIBP2P-BV-SLICE"
    # (c) d2: constructed-gate carriers, canonical-only targeting, raise-bool
    check d2.constructed.isSome
    check d2.constructed.get.symbols ==
      @["d2StringGateReject", "d2CommentGateReject"]
    check d2.constructed.get.allowBare == false
    check d2.replay.isSome
    check d2.replay.get.templateId == "d2-gate-reject-v1"
    check d2.replay.get.importModule == "toml_serialization"
    check d2.replay.get.observation == obsRaiseBool
    check d2.replay.get.slots == @["<module>", "<lit>"]
    # the named templateId resolves in the closed registry, and the stated
    # importModule is the sec-1.6 derivation of subject.module (parent dir)
    check replayTemplate(d2.replay.get.templateId).isOk
    check d2.governedModule == "toml_serialization/lexer.nim"
    check d2.replay.get.importModule == splitFile(d2.governedModule).dir
    # (c) bv: arithmetic-law carriers, bare targeting allowed, single-call-int
    check bv.constructed.isSome
    check bv.constructed.get.symbols ==
      @["bvSliceLenActual", "bvSliceLenControl"]
    check bv.constructed.get.allowBare == true
    check bv.replay.isSome
    check bv.replay.get.templateId == "bv-slice-len-v1"
    check bv.replay.get.importModule == "libp2p/utils/bytesview"
    check bv.replay.get.observation == obsSingleCallInt
    check bv.replay.get.slots == @["<module>", "<lit>"]
    check replayTemplate(bv.replay.get.templateId).isOk
    check bv.governedModule == "libp2p/utils/bytesview.nim"
    let bvParts = splitFile(bv.governedModule)
    check bv.replay.get.importModule == bvParts.dir / bvParts.name
    # the four lanes that synthesize no constructed carriers stamp no replay
    # harness in v2: both blocks are absent and project to none()
    for rel in ["base36_sizing_relational_spec.json",
                "nim_stew_base32_rem_spec.json",
                "nim_stew_base36_cout_spec.json",
                "nim_stew_base36_sidecar.json"]:
      var found = false
      for e in reg.entries:
        if e.specRelPath == rel:
          found = true
          check e.constructed.isNone
          check e.replay.isNone
          check e.raw{"constructedIrTargets"}.isNil
          check e.raw{"replay"}.isNil
      check found

# ---------------------------------------------------------------------------
# Group 2 — Envelope rejections (each → err naming the rule)
# ---------------------------------------------------------------------------

suite "envelope rejections — fail-closed, message names the rule":

  template expectLoadErr(dir: string; fragment: string) =
    let regRes = loadExternalSubjectRegistry(dir)
    check regRes.isErr()
    if regRes.isErr():
      check regRes.error.contains(fragment)

  test "duplicate specId is rejected naming both paths":
    let doc = fixtureDoc()
    let dir = writeTempSpecDir("dupspecid", @[
      ("a.json", $doc),
      ("b.json", $doc)])
    expectLoadErr(dir, "duplicate specId \"SPEC-FIXTURE-CONSTRUCTED-GATE\": a.json and b.json")

  test "unknown capability is rejected as UNKNOWN (closed 5-kind discriminator)":
    var doc = fixtureDoc()
    doc["capability"] = %"gate-constructed"
    let dir = writeTempSpecDir("badcap", @[("x.json", $doc)])
    expectLoadErr(dir, "UNKNOWN capability \"gate-constructed\"")

  test "unknown observation.kind is rejected — including the named FUTURE kind":
    for kind in ["write-read-roundtrip", "state-probe"]:
      var doc = fixtureDoc()
      doc["replay"]["observation"]["kind"] = %kind
      let dir = writeTempSpecDir("badobs", @[("x.json", $doc)])
      expectLoadErr(dir, "unknown observation kind \"" & kind & "\"")

  test "the reserved <expr> slot is a load error (no v2 position)":
    var doc = fixtureDoc()
    doc["replay"]["observation"]["slots"] = %["<module>", "<lit>", "<expr>"]
    let dir = writeTempSpecDir("exprslot", @[("x.json", $doc)])
    expectLoadErr(dir, "illegal slot \"<expr>\"")

  test "slot vocabulary is position-constrained — count and order":
    block wrongCount:
      var doc = fixtureDoc()
      doc["replay"]["observation"]["slots"] = %["<module>"]
      let dir = writeTempSpecDir("slotcount", @[("x.json", $doc)])
      expectLoadErr(dir, "must be exactly [\"<module>\", \"<lit>\"]")
    block wrongToken:
      var doc = fixtureDoc()
      doc["replay"]["observation"]["slots"] = %["<module>", "<symbol>"]
      let dir = writeTempSpecDir("slottok", @[("x.json", $doc)])
      expectLoadErr(dir, "illegal slot \"<symbol>\"")

  test "unknown replay templateId is rejected (closed registry)":
    var doc = fixtureDoc()
    doc["replay"]["templateId"] = %"gate-reject-v2"
    let dir = writeTempSpecDir("badtmpl", @[("x.json", $doc)])
    expectLoadErr(dir, "UNKNOWN replay templateId \"gate-reject-v2\"")

  test "importModule must equal the recomputed derivation from subject.module":
    var doc = fixtureDoc()
    doc["replay"]["importModule"] = %"fixture_gate"
    let dir = writeTempSpecDir("badimport", @[("x.json", $doc)])
    expectLoadErr(dir, "replay.importModule \"fixture_gate\" != the recomputed derivation \"fixture_gate_subject\"")

  test "constructedIrTargets.symbols must equal the payload carriers":
    var doc = fixtureDoc()
    doc["constructedIrTargets"]["symbols"] = %["fixtureGateReject"]
    let dir = writeTempSpecDir("badtargets", @[("x.json", $doc)])
    expectLoadErr(dir, "constructedIrTargets.symbols must equal the payload carriers")

  test "equal-precedence subject overlap is a load error":
    var b = fixtureDoc()
    b["specId"] = %"SPEC-FIXTURE-CONSTRUCTED-GATE-B"
    let dir = writeTempSpecDir("overlap", @[
      ("a.json", $fixtureDoc()),
      ("b.json", $b)])
    expectLoadErr(dir, "same-precedence (50) subject overlap")

  test "presencePolicy is a closed 2-kind vocabulary":
    var doc = fixtureDoc()
    doc["presencePolicy"] = %"best-effort"
    let dir = writeTempSpecDir("badpresence", @[("x.json", $doc)])
    expectLoadErr(dir, "UNKNOWN presencePolicy \"best-effort\"")

  test "precedence must be a non-negative JSON integer":
    block negative:
      var doc = fixtureDoc()
      doc["precedence"] = %(-1)
      let dir = writeTempSpecDir("negprec", @[("x.json", $doc)])
      expectLoadErr(dir, "precedence must be >= 0")
    block notAnInt:
      var doc = fixtureDoc()
      doc["precedence"] = %"50"
      let dir = writeTempSpecDir("strprec", @[("x.json", $doc)])
      expectLoadErr(dir, "precedence must be a JSON integer")

  test "malformed subject pins are a load error (64-hex format)":
    var doc = fixtureDoc()
    doc["subject"]["blobSha256"] = %"19d69eed"
    let dir = writeTempSpecDir("badpin", @[("x.json", $doc)])
    expectLoadErr(dir, "malformed pin")

  test "subject.symbolKinds is a closed, exact-coverage declaration (fail-closed)":
    block notAnObject:
      var doc = fixtureDoc()
      doc["subject"]["symbolKinds"] = %["template"]
      let dir = writeTempSpecDir("badkinds_shape", @[("x.json", $doc)])
      expectLoadErr(dir, "subject.symbolKinds must be a JSON object")
    block wrongCoverage:
      var doc = fixtureDoc()
      doc["subject"]["symbolKinds"] = %*{}
      let dir = writeTempSpecDir("badkinds_coverage", @[("x.json", $doc)])
      expectLoadErr(dir, "must map exactly the declared subject.symbols entries")
    block missingSymbol:
      var doc = fixtureDoc()
      doc["subject"]["symbolKinds"] = %*{"otherSymbol": "template"}
      let dir = writeTempSpecDir("badkinds_missing", @[("x.json", $doc)])
      expectLoadErr(dir, "missing declared subject symbol \"gateAccept\"")
    block notAString:
      var doc = fixtureDoc()
      doc["subject"]["symbolKinds"] = %*{"gateAccept": 7}
      let dir = writeTempSpecDir("badkinds_type", @[("x.json", $doc)])
      expectLoadErr(dir, "subject.symbolKinds[\"gateAccept\"] must be a string")
    block unknownKeyword:
      var doc = fixtureDoc()
      doc["subject"]["symbolKinds"] = %*{"gateAccept": "class"}
      let dir = writeTempSpecDir("badkinds_keyword", @[("x.json", $doc)])
      expectLoadErr(dir, "UNKNOWN subject.symbolKinds[\"gateAccept\"] declaration keyword \"class\"")
    block validRoutineKindAccepted:
      var doc = fixtureDoc()
      doc["subject"]["symbolKinds"] = %*{"gateAccept": "proc"}
      let dir = writeTempSpecDir("goodkinds", @[("x.json", $doc)])
      let entry = singleLoadedEntry(dir)
      check entry.governedSymbols == @["gateAccept"]

  test "invalid JSON and a missing specOrigin are rejected with the path":
    block badJson:
      let dir = writeTempSpecDir("badjson", @[("x.json", "{not json")])
      expectLoadErr(dir, "x.json")
    block badOrigin:
      var doc = fixtureDoc()
      doc["specOrigin"] = %"soMined"
      let dir = writeTempSpecDir("badorigin", @[("x.json", $doc)])
      expectLoadErr(dir, "soExplicit")

  test "registry self-test: no registered template contains <expr>; placeholders occur exactly once":
    for tid in ["d2-gate-reject-v1", "bv-slice-len-v1", "single-call-bool-v1"]:
      let tmplRes = replayTemplate(tid)
      check tmplRes.isOk()
      let body = tmplRes.get()
      check body.contains("<expr>") == false
      check body.count(ReplayModulePlaceholder) == 1
      check body.count(ReplayValuePlaceholder) == 1

# ---------------------------------------------------------------------------
# Group 3 — Adapter validation (pure): the d2 grammar rules VERBATIM through
# the UNMODIFIED lane validator, over d2-named mutations of the committed
# spec (see the divergence note in the file header).
# ---------------------------------------------------------------------------

suite "adapter validation (pure) — d2 grammar rules verbatim":

  proc committedD2Doc(): JsonNode =
    parseJson(readFile(repoRootConst() / "config" / "spec" /
      "toml_d2_agent_spec.json"))

  test "the committed d2 document validates; a fixture-named carrier pair does NOT (lane names are pinned)":
    check validateTomlD2AgentOverlayNode(committedD2Doc()).isOk()
    var renamed = committedD2Doc()
    renamed["carriers"][0]["name"] = %"fixtureGateReject"
    renamed["carriers"][1]["name"] = %"fixtureControlReject"
    renamed["canonicalSpecIR"].elems[7] = %"fixtureGateReject(c) == ((c == 2) or (c == 9) or (c == 11) or (c == 127))"
    renamed["canonicalSpecIR"].elems[8] = %"fixtureControlReject(c) == ((c <= 8) or ((10 <= c) and (c <= 31)) or (c == 127))"
    let res = validateTomlD2AgentOverlayNode(renamed)
    check res.isErr()
    check res.error.contains("must be named")

  test "wrong clause count (≠9) is rejected":
    var doc = committedD2Doc()
    doc["canonicalSpecIR"].elems.delete(8)
    let res = validateTomlD2AgentOverlayNode(doc)
    check res.isErr()
    check res.error.contains("exactly")

  test "a non-set-equal control carrier is rejected (the injection guard)":
    var doc = committedD2Doc()
    doc["canonicalSpecIR"].elems[8] = %"d2CommentGateReject(c) == ((c <= 8) or ((11 <= c) and (c <= 31)) or (c == 127))"
    let res = validateTomlD2AgentOverlayNode(doc)
    check res.isErr()
    check res.error.contains("set-equal to forbid")

  test "a duplicate defect carrier is rejected":
    var doc = committedD2Doc()
    let defectCarrier = doc["carriers"][0].copy()
    doc["carriers"] = %*[defectCarrier, defectCarrier]
    let res = validateTomlD2AgentOverlayNode(doc)
    check res.isErr()
    check res.error.contains("duplicate defect carrier")

  test "duplicate structural exclusions are rejected":
    var doc = committedD2Doc()
    doc["canonicalSpecIR"].elems[4] = %"c != 10"
    let res = validateTomlD2AgentOverlayNode(doc)
    check res.isErr()
    check res.error.contains("must be distinct")

  test "a malformed 64-hex blob is rejected":
    var doc = committedD2Doc()
    doc["subject"]["blobSha256"] = %"not-a-digest"
    let res = validateTomlD2AgentOverlayNode(doc)
    check res.isErr()
    check res.error.contains("64-hex digest")

# ---------------------------------------------------------------------------
# Groups 4-6 — Synthesize → census through the shared core; tri-state; wave
# entry rename asymmetry.
# ---------------------------------------------------------------------------

suite "synthesize → census through publishExternalCandidate (P0-1 core entry)":

  test "fixture carriers publish: 2 census records, single-origin parse bound, stamped single-call-bool harness":
    let (defect, control) = fixtureCarriers()
    var census = ExternalCandidateCensus()
    let defectRes = publishExternalCandidate(
      census, "fixtureGateReject", fixtureExaminedFn, fixtureModuleRel,
      "", fixtureModuleBytes(), defect, stampedFixtureParseBound(), wrDefectOnly)
    check defectRes.isOk()
    let controlRes = publishExternalCandidate(
      census, "fixtureControlReject", fixtureExaminedFn, fixtureModuleRel,
      "", fixtureModuleBytes(), control, stampedFixtureParseBound(), wrOwnName)
    check controlRes.isOk()
    # census.records gains exactly 2 records, named by the carriers
    check census.records.len == 2
    check census.records[0].functionName == "fixtureGateReject"
    check census.records[1].functionName == "fixtureControlReject"
    check census.records[0].modulePath == fixtureModuleRel
    check census.records[1].modulePath == fixtureModuleRel
    # carrier role: defect is the claim, control is observational
    check census.records[0].carrierRole == crClaim
    check census.records[1].carrierRole == crControl
    let eligMap = censusEligibilityMap(census.records, @[CarrierBinding(
      carrier: fixtureModuleRel & "::fixtureGateReject",
      examined: fixtureModuleRel & "::" & fixtureExaminedFn)])
    check eligMap[fixtureModuleRel & "::" & fixtureExaminedFn].getStr ==
      "elProofCandidate"
    check eligMap[fixtureModuleRel & "::fixtureControlReject"].getStr ==
      "elNoObligation"
    # both eligible ⇒ ok(true) tri-state (asserted via the returned value
    # above) and the parse bound rides the wave-facing eligible entries
    check census.eligible.len == 2
    for eligibleEntry in census.eligible:
      let pb = eligibleEntry.parseBound
      check pb.claimCarrierSingleOrigin == true
      check pb.replayHarnessTemplate.startsWith("import fixture_gate_subject")
      check pb.replayHarnessTemplate.count("<lit>") == 1
      check pb.synthesisDerivationDigest.len == 64

  test "wave entry rename asymmetry (wrDefectOnly / wrOwnName)":
    let (defect, control) = fixtureCarriers()
    var census = ExternalCandidateCensus()
    discard publishExternalCandidate(
      census, "fixtureGateReject", fixtureExaminedFn, fixtureModuleRel,
      "", fixtureModuleBytes(), defect, stampedFixtureParseBound(), wrDefectOnly)
    discard publishExternalCandidate(
      census, "fixtureControlReject", fixtureExaminedFn, fixtureModuleRel,
      "", fixtureModuleBytes(), control, stampedFixtureParseBound(), wrOwnName)
    var defectRidesExamined = false
    var controlRidesOwnName = false
    for eligibleEntry in census.eligible:
      if eligibleEntry.entry.name == fixtureExaminedFn:
        defectRidesExamined = true
        check eligibleEntry.funcDef.name == "fixtureGateReject"
      if eligibleEntry.entry.name == "fixtureControlReject":
        controlRidesOwnName = true
    check defectRidesExamined
    check controlRidesOwnName

  test "tri-state: an unmeasurable grounding leg is recorded fail-closed, never fabricated":
    ## DIVERGENCE (spec §4 group 5, documented): PR-0 has no adapter guard
    ## that turns an absent grounding symbol into a synthesis error — the
    ## honest engine behavior (today, unchanged) records the UNMEASURABLE
    ## leg and the seal gate refuses it downstream. Asserted here at that
    ## exact boundary: the differential records disagreement and the
    ## components never present as measured.
    let pbAbsent = measureClaimCarrierParseBoundComponents(
      fixtureModuleBytes(), "noSuchGroundingSymbol", fixtureDerivationRule)
    check pbAbsent.eaAgreed == false
    check pbAbsent.claimCarrierSingleOrigin == true
    check pbAbsent.synthesisDerivationDigest.len == 64
    check not pbAbsent.parseComponentsMeasured()

  test "tri-state: an adapter-level scope rejection errs and adds NO census record (fallback protocol)":
    ## The let-binding guard: the fixture module's gateLetVariant carries a
    ## let-binding, which is outside the body-carry family's
    ## pure-expression scope — the REAL adapter-level rejection in the
    ## PR-0 engine (constructed-gate's own guard arrives with its adapter).
    ## The err must fall back WITHOUT adding a census record.
    let coutDoc = %*{
      "specId": "SPEC-FIXTURE-COUT-LET-GUARD",
      "specOrigin": "soExplicit",
      "ruleId": "external:fixture/cout-let-guard",
      "ruleVersion": "1.0.0",
      "subject": {
        "module": fixtureModuleRel,
        "symbols": ["gateLetVariant"]
      },
      "canonicalSpecIR": [
        "3 <= L",
        "L <= 3",
        "gateLetVariant(L) >= 2"
      ],
      "claimConstant": {"K": 2},
      "canonicalDecisionVector": {"input": "kzz", "L": 3}
    }
    let domainRes = validateCoutOverlayNode(coutDoc)
    check domainRes.isOk()
    var census = ExternalCandidateCensus()
    let before = census.records.len
    let synth = synthesizeBase36CoutCandidate("gateLetVariant", fixtureModuleRel,
      fixtureResolver(), domainRes.get, census, "")
    check synth.isErr()
    if synth.isErr():
      check synth.error.contains("let-bindings")
    check census.records.len == before

# ---------------------------------------------------------------------------
# Group 7 — Determinism
# ---------------------------------------------------------------------------

suite "determinism — two loads, identical projections and ordering":

  test "two loads of the fixture dir produce identical projections":
    let a = registryProjection(loadExternalSubjectRegistry(fixtureSpecDir).get)
    let b = registryProjection(loadExternalSubjectRegistry(fixtureSpecDir).get)
    check a == b
    check a.len == 1

  test "two loads of config/spec produce identical projections (parity-summary determinism)":
    let specDir = repoRootConst() / "config" / "spec"
    let a = registryProjection(loadExternalSubjectRegistry(specDir).get)
    let b = registryProjection(loadExternalSubjectRegistry(specDir).get)
    check a == b
    check a.len == 9

# ---------------------------------------------------------------------------
# Group 8 — NOT-an-adoption guard
# ---------------------------------------------------------------------------

suite "NOT-an-adoption guard — the fixture is a grammar exercise":

  test "the fixture carries no adoption object and no real subject identity, and the registry requires none":
    let doc = fixtureDoc()
    check doc{"adoption"}.isNil
    check doc{"subject"}{"commit"}.isNil
    check doc{"subject"}{"repository"}.getStr("").startsWith("fixture-only")
    # the constructed-gate envelope needs none of them: the load succeeded
    # (group 1) on capability-scoped payload rules alone
    check loadExternalSubjectRegistry(fixtureSpecDir).isOk()

  test "the shared pin proc verifies the fixture's real blob bytes (generalized verifySubjectBlobPin)":
    let pin = verifySubjectBlobPin(fixtureDocName, fixtureModuleRel,
      "22bcb66d6e8261b8b2924f6909017003b50a87ed1e9385cbe5416475f83c015a",
      fixtureSpecDir)
    check pin.isOk()
    check pin.get == true
    block mismatch:
      let bad = verifySubjectBlobPin(fixtureDocName, fixtureModuleRel,
        "0000000000000000000000000000000000000000000000000000000000000000",
        fixtureSpecDir)
      check bad.isErr()
      check bad.error.contains("blob mismatch")
    block absent:
      let inert = verifySubjectBlobPin(fixtureDocName,
        "fixture_gate_subject/absent.nim",
        "22bcb66d6e8261b8b2924f6909017003b50a87ed1e9385cbe5416475f83c015a",
        fixtureSpecDir)
      check inert.isOk()
      check inert.get == false

# ---------------------------------------------------------------------------
# Per-unit adoptedSpecRef recording (display v3) — the PreparedRun seam
# ---------------------------------------------------------------------------

suite "PreparedRun.adoptedSpecRefs — per-unit first-wins recording":

  test "a default PreparedRun records nothing (ungoverned → none)":
    var prepared: PreparedRun
    check prepared.adoptedSpecRefs.len == 0
    check adoptedSpecRefFor(prepared, "mod::fn").isNone()

  test "recorded units project their specRelPath + specId":
    var prepared: PreparedRun
    prepared.adoptedSpecRefs.add((unitKey: "stew/base36.nim::encodedLength",
      specRelPath: "config/spec/nim_base36_cout.json",
      specId: "SPEC-B36-COUT"))
    let adopted = adoptedSpecRefFor(prepared, "stew/base36.nim::encodedLength")
    check adopted.isSome()
    check adopted.get().specRelPath == "config/spec/nim_base36_cout.json"
    check adopted.get().specId == "SPEC-B36-COUT"

  test "first record wins on a duplicate unit key (dispatch-winner lane)":
    var prepared: PreparedRun
    prepared.adoptedSpecRefs.add((unitKey: "m::f",
      specRelPath: "config/spec/a.json", specId: "SPEC-A"))
    prepared.adoptedSpecRefs.add((unitKey: "m::f",
      specRelPath: "config/spec/b.json", specId: "SPEC-B"))
    let adopted = adoptedSpecRefFor(prepared, "m::f")
    check adopted.get().specRelPath == "config/spec/a.json"
    check adopted.get().specId == "SPEC-A"

  test "an unrecorded key is none (no display block for the unit)":
    var prepared: PreparedRun
    prepared.adoptedSpecRefs.add((unitKey: "m::f",
      specRelPath: "config/spec/a.json", specId: "SPEC-A"))
    check adoptedSpecRefFor(prepared, "m::g").isNone()

  test "registry entries carry the canonical spec content digest":
    let regRes = loadExternalSubjectRegistry(
      repoRootConst() / "config" / "spec")
    check regRes.isOk
    for entry in regRes.get().entries:
      let fromDoc = explicitSpecFromOverlay(entry.raw)
      check fromDoc.isOk
      check entry.specDigest == fromDoc.get().specIdentity
      check entry.specDigest.len == 64
    var sidecarDigest = ""
    var coutDigest = ""
    for entry in regRes.get().entries:
      if entry.specId == "SPEC-B36-SIDECAR":
        sidecarDigest = entry.specDigest
        check entry.specDigest ==
          "3f55eaa79f3708894a04d62bc7ac32c9e2a8fe84d4f575348318d7290d237ea8"
        check entry.specDigest ==
          entry.raw{"adoption"}{"adoptedSpecHash"}.getStr("")
      if entry.specId == "SPEC-B36-COUT":
        coutDigest = entry.specDigest
    check sidecarDigest.len == 64
    check coutDigest.len == 64
    check sidecarDigest != coutDigest

suite "submission authority - submitted spec must equal adopted spec + digest":
  proc intakeWith(ids: seq[string]; digestOverride = ""): PropositionIntake =
    var intake: PropositionIntake
    intake.propositions = @[]
    for i, id in ids:
      intake.propositions.add(PropositionInput(
        id: "p" & $i, target: "m::f", form: pfLane, specId: id))
    intake.overlaySpecSelections = @[]
    let regRes = loadExternalSubjectRegistry(
      repoRootConst() / "config" / "spec")
    doAssert regRes.isOk
    for entry in regRes.get().entries:
      if entry.specId in ids:
        var digest = entry.specDigest
        if digestOverride.len > 0:
          digest = digestOverride
        intake.overlaySpecSelections.add(OverlaySpecSelection(
          specRelPath: entry.specRelPath, specId: entry.specId,
          specDigest: digest))
    intake

  proc adoptedFor(intake: PropositionIntake; specId: string): AdoptedSpecChoice =
    let regRes = loadExternalSubjectRegistry(
      repoRootConst() / "config" / "spec")
    doAssert regRes.isOk
    for entry in regRes.get().entries:
      if entry.specId == specId:
        return AdoptedSpecChoice(unitKey: "m::f",
          specRelPath: entry.specRelPath, specId: entry.specId,
          specDigest: entry.specDigest)

  test "submitted COUT adopting SIDECAR fails closed SUBMITTED_SPEC_NOT_ADOPTED":
    let intake = intakeWith(@["SPEC-B36-COUT"])
    let regRes = loadExternalSubjectRegistry(
      repoRootConst() / "config" / "spec")
    let problem = submissionSelectionProblem(intake,
      @[adoptedFor(intake, "SPEC-B36-SIDECAR")], regRes.get().entries)
    check problem.startsWith("SUBMITTED_SPEC_NOT_ADOPTED:")
    check "SPEC-B36-SIDECAR" in problem
    check "SPEC-B36-COUT" in problem
    check frozenSpecSelections(intake, @[]).len == 0
    check selectionForSubmittedSpec(@[], "SPEC-B36-COUT").isNone

  test "submitted spec adopted with matching digest is authorized":
    let intake = intakeWith(@["SPEC-B36-COUT"])
    let regRes = loadExternalSubjectRegistry(
      repoRootConst() / "config" / "spec")
    let choice = adoptedFor(intake, "SPEC-B36-COUT")
    check submissionSelectionProblem(intake, @[choice],
      regRes.get().entries) == ""
    let frozen = frozenSpecSelections(intake, @[choice])
    check frozen.len == 1
    check frozen[0].submittedSpecId == "SPEC-B36-COUT"
    check frozen[0].adoptedSpecId == "SPEC-B36-COUT"
    check frozen[0].submittedSpecDigest == choice.specDigest
    check frozen[0].adoptedSpecDigest == choice.specDigest
    check frozen[0].adoptedSpecRelPath == choice.specRelPath
    let picked = selectionForSubmittedSpec(frozen, "SPEC-B36-COUT")
    check picked.isSome
    check picked.get.unitKey == "m::f"
    check selectionForSubmittedSpec(frozen, "SPEC-B36-SIDECAR").isNone

  test "digest mismatch fails closed SUBMITTED_SPEC_DIGEST_MISMATCH":
    let intake = intakeWith(@["SPEC-B36-COUT"], digestOverride = repeat('a', 64))
    let regRes = loadExternalSubjectRegistry(
      repoRootConst() / "config" / "spec")
    let problem = submissionSelectionProblem(intake,
      @[adoptedFor(intake, "SPEC-B36-COUT")], regRes.get().entries)
    check problem.startsWith("SUBMITTED_SPEC_NOT_ADOPTED:")
    check "SUBMITTED_SPEC_DIGEST_MISMATCH" in problem

  test "explicitly submitting both specs authorizes the precedence winner":
    let intake = intakeWith(@["SPEC-B36-COUT", "SPEC-B36-SIDECAR"])
    let regRes = loadExternalSubjectRegistry(
      repoRootConst() / "config" / "spec")
    let sidecar = adoptedFor(intake, "SPEC-B36-SIDECAR")
    check submissionSelectionProblem(intake, @[sidecar],
      regRes.get().entries) == ""
    let frozen = frozenSpecSelections(intake, @[sidecar])
    check selectionForSubmittedSpec(frozen, "SPEC-B36-SIDECAR").isSome
    check selectionForSubmittedSpec(frozen, "SPEC-B36-COUT").isNone

  test "a non-propositions run has no submission authority to violate":
    var intake: PropositionIntake
    check submittedLaneSpecIds(intake).len == 0
    check submissionSelectionProblem(intake,
      @[AdoptedSpecChoice(unitKey: "m::f", specRelPath: "x.json",
        specId: "ANY", specDigest: "")], @[]) == ""


# ---------------------------------------------------------------------------
# #1173 source-to-IR extraction and carrier synthesis
# ---------------------------------------------------------------------------

proc carrierBinding(modulePath, symbolName, sourceLines, source: string;
    language = "nim"; repository = "test/subject";
    commit = "0123456789abcdef0123456789abcdef01234567";
    blobOverride = ""): JsonNode =
  let blob = if blobOverride.len > 0: blobOverride else: sha256Hex(source)
  result = newJObject()
  result["schemaVersion"] = %"axiom.subject-binding.v1"
  result["repository"] = %repository
  result["commit"] = %commit
  result["language"] = %language
  result["version"] = %"test-toolchain-v1"
  result["target"] = %""
  result["features"] = newJArray()
  var sym = newJObject()
  sym["name"] = %symbolName
  sym["sourceLines"] = %sourceLines
  var syms = newJArray()
  syms.add(sym)
  var modNode = newJObject()
  modNode["module"] = %modulePath
  modNode["symbols"] = syms
  modNode["blobSha256"] = %blob
  var mods = newJArray()
  mods.add(modNode)
  result["modules"] = mods

proc carrierTreeDigest(root: string): string =
  var files: seq[string] = @[]
  if dirExists(root):
    var stack: seq[string] = @[root]
    while stack.len > 0:
      let dir = stack.pop()
      for kind, path in walkDir(dir):
        if kind == pcDir:
          stack.add(path)
        elif kind == pcFile:
          files.add(path)
  files.sort()
  var acc = ""
  for f in files:
    let rel = relativePath(f, root).replace('\\', '/')
    acc.add(rel & "|" & sha256Hex(readFile(f)) & "\n")
  sha256Hex(acc)

const ExtractBranchSource = """
func pick(flag, a, b: int): int =
  if flag == 0:
    return a
  else:
    return b
"""

const ExtractArithSource = """
func scaled(x: int): int =
  let y = x * 3 + 1
  return int(uint32(y) div 2)
"""

const ExtractOptionSource = """
func optionOr(opt: Option[int], fallback: int): int =
  if opt.isSome:
    return opt.get
  else:
    return fallback
"""

const ExtractSeqByteSource = """
func secondByte(data: seq[byte]): int =
  if data.len > 1:
    return int(data[1])
  else:
    return 0
"""

const ExtractFieldSource = """
type Pair = object
  left, right: int
func leftOf(p: Pair): int =
  return p.left
"""

const ExtractCaseSource = """
func classify(x: int): int =
  return (case x
    of 1: 10
    else: 20)
"""

const ExtractClampAlpha = """
func clampTo(x, hi: int): int =
  if x > hi:
    return hi
  else:
    return x
"""

const ExtractClampBeta = """
func clampTo(x, hi: int): int =
  if x > hi:
    return hi
  else:
    return x + 0
"""

const ExtractLoopSource = """
func sumTo(n: int): int =
  var total = 0
  for i in 0 ..< n:
    total = total + i
  return total
"""

const ExtractWhileSource = """
func firstPositive(n: int): int =
  while n > 0:
    return 1
  return 0
"""

const ExtractObjSource = """
type Point = object
  x, y: int
func mkPoint(x: int): Point =
  return Point(x: x, y: 0)
"""

const ExtractCastSource = """
func asInt(x: int64): int =
  return cast[int](x)
"""

const ExtractShiftSource = """
func shiftLeft(x: int): int =
  return x shl 1
"""

const ExtractSliceSource = """
func sliceAt(data: seq[int], a, b: int): int =
  return data[a .. b]
"""

const ExtractSizeofSource = """
func sizeBytes(x: int): int =
  return sizeof(x)
"""

const ExtractRecSource = """
func fact(n: int): int =
  if n == 0:
    return 1
  else:
    return n * fact(n - 1)
"""

const ExtractTemplateSource = """
template twice(x: int): int =
  x + x
"""

const ExtractAmbiguousSource = """
func dup(x: int): int =
  return x

func dup(x: string): string =
  return x
"""

const ExtractEnumCaseSource = """
type Color = enum red, green
func label(c: Color): int =
  return (case c
    of red: 1
    else: 2)
"""

## A dot call whose callee name equals the enclosing function name: a method
## call on its receiver, never a direct recursive call (issue #1783 criterion
## 2 integration - the awDotCall wire tag keeps the two apart).
const ExtractDotSameNameSource = """
type Peer* = object
  id*: int64
  port*: int64

proc encodePort*(peer: Peer): seq[byte] =
  let p16 = peer.port.uint16
  let q = peer.encodePort()
  @[byte(p16), byte(q)]
"""

## The pinned nim-libp2p toBytes shape: doc comments, a dot-call let chain, a
## generic-callee var, intermediate effect statements (one plain dot call, one
## @-prefixed toBytesBE/conversion call) and a trailing sequence value.
const ExtractEffectChainSource = """
type Ticket* = object
  wait: Opt[Duration]

proc toBytes*(ticket: Ticket): seq[byte] =
  ## Domain-separated signing input.
  let ad = ticket.wait.get(ZeroDuration).seconds
  var buf = newSeqOfCap[byte](32)
  buf.add(ticketDomain.toBytes())
  buf.add(@(toBytesBE(ad.uint64)))
  buf
"""

## A non-identifier assignment target (obj.field = x): the store has no IR
## statement node, so the production path must record the loss instead of
## silently keeping only the value.
const ExtractFieldAsgnSource = """
type Pair = object
  left: int

func bump(p: var Pair, x: int): int =
  p.left = x
  p.left
"""

const ExtractNumMismatchSource = """
func f(x: int): int =
  return x
"""

proc constructedTestFuncDef(name: string): IRFuncDef =
  let x = irVar("x", irTypeBitVec64())
  IRFuncDef(name: name,
    params: @[IRFuncParam(name: "x", ty: irTypeBitVec64())],
    retType: irTypeBitVec64(),
    body: irAdd(x, irLit(1)))

proc constructedReplay(): ReplayContract =
  ReplayContract(templateId: "single-call-int", importModule: "subjects/constructed",
    observationKind: "single-call-int", slots: @["<module>", "<lit>"])

suite "source extraction carrier - extracted records (#1173)":

  test "declared SubjectBinding digest follows the contract domain and pin changes":
    let src = ExtractBranchSource
    let b1 = carrierBinding("subjects/alpha/pick.nim", "pick", "1-5", src)
    let b2 = carrierBinding("subjects/alpha/pick.nim", "pick", "1-5", src,
      commit = "fedcba9876543210fedcba9876543210fedcba98")
    let expected = sha256Hex("axiom.subject-binding.v1|" & sortedCanonicalJson(b1))
    check declaredSubjectBindingDigest(b1) == expected
    check declaredSubjectBindingDigest(b1).len == 64
    check declaredSubjectBindingDigest(b1) != declaredSubjectBindingDigest(b2)

  test "supported common constructs extract loss-free with source map and seal":
    let claim = sha256Hex("claim:common-constructs-v1")
    let cases = @[
      ("subjects/branch.nim", "pick", ExtractBranchSource, "1-5", "a", "BIN(boEq"),
      ("subjects/arith.nim", "scaled", ExtractArithSource, "1-3", "y", "uint32"),
      ("subjects/option.nim", "optionOr", ExtractOptionSource, "1-5", "opt", "isSome"),
      ("subjects/seqbyte.nim", "secondByte", ExtractSeqByteSource, "1-5", "data", "CALL([]"),
      ("subjects/field.nim", "leftOf", ExtractFieldSource, "3-4", "p", "CALL(left"),
      ("subjects/case.nim", "classify", ExtractCaseSource, "1-4", "x", "CASE(")
    ]
    for c in cases:
      let binding = carrierBinding(c[0], c[1], c[3], c[2])
      let outcome = extractNimCarrier(c[0], c[1], c[2], claim, binding)
      check outcome.record.status == xsExtracted
      check outcome.record.unsupportedCode == eucNone
      check outcome.hasFuncDef
      check outcome.funcDef.translationLossFree
      check outcome.funcDef.name == c[1]
      check outcome.record.carrierName == c[1]
      check outcome.record.sourceMap.module == c[0]
      check outcome.record.sourceMap.symbol == c[1]
      check outcome.record.sourceMap.language == "nim"
      check outcome.record.sourceMap.adapterId == NimExtractionAdapterId
      check outcome.record.sourceMap.declaredSourceLines == c[3]
      check outcome.record.sourceMap.measuredStartLine >= 1
      check outcome.record.sourceMap.measuredEndLine >= outcome.record.sourceMap.measuredStartLine
      check outcome.record.sourceMap.blobSha256 == sha256Hex(c[2])
      check outcome.record.subjectBindingDigest == declaredSubjectBindingDigest(binding)
      check outcome.record.completeness.translationLossFree
      check outcome.record.completeness.bindingUniverseComplete
      check outcome.record.completeness.opaqueExpansionStatus == "none"
      check outcome.record.completeness.completenessDigest.len == 64
      check outcome.record.irDigest.len == 64
      check outcome.record.refinement.schemaVersion == ExtractionRefinementSchemaVersion
      check outcome.record.refinement.kind == "source-ir-correspondence"
      check outcome.record.refinement.claimSpecDigest == claim
      check outcome.record.refinement.subjectBindingDigest == outcome.record.subjectBindingDigest
      check outcome.record.refinement.irDigest == outcome.record.irDigest
      check outcome.record.refinement.sealDigest.len == 64
      check outcome.record.modelBoundary.startsWith("extracted-from-source|")
      check not lossFreeTranslationContradictsBody(outcome.funcDef)
      let serialized = serializeIRFuncDef(outcome.funcDef)
      check serialized.contains(c[4])
      check serialized.contains(c[5])
      let json = extractionCarrierToJson(outcome.record)
      check json["status"].getStr("") == "extracted"
      check extractionCarrierRecordProblem(json).len == 0

  test "bounded conversions and casts extract as named calls, never as denotation":
    # Issue #1783 criterion 2 integration: the pre-scan no longer refuses the
    # conversion surface the translator now lowers. A source conversion is
    # preserved as a NAMED CALL (IRType collapses integer widths, so no irCast
    # denotation is claimed) and extracts loss-free.
    let claim = sha256Hex("claim:cast-named-call-v1")
    let binding = carrierBinding("subjects/cast.nim", "asInt", "1-3",
      ExtractCastSource)
    let outcome = extractNimCarrier("subjects/cast.nim", "asInt",
      ExtractCastSource, claim, binding)
    check outcome.record.status == xsExtracted
    check outcome.hasFuncDef
    check outcome.funcDef.translationLossFree
    check outcome.record.completeness.translationLossFree
    let serialized = serializeIRFuncDef(outcome.funcDef)
    check serialized.contains("CALL(int,[V(x:BV64)])")
    check not serialized.contains("irCast")
    check extractionCarrierRecordProblem(extractionCarrierToJson(outcome.record)).len == 0

  test "a same-named dot call is a method call, not a recursive call":
    # The awDotCall wire tag keeps a method call on a receiver apart from a
    # direct self-call: obj.encodePort() inside encodePort extracts as a plain
    # call and the function is not marked recursive.
    let claim = sha256Hex("claim:dot-same-name-v1")
    let binding = carrierBinding("subjects/dot.nim", "encodePort", "1-9",
      ExtractDotSameNameSource)
    let outcome = extractNimCarrier("subjects/dot.nim", "encodePort",
      ExtractDotSameNameSource, claim, binding)
    check outcome.record.status == xsExtracted
    check outcome.hasFuncDef
    check not outcome.funcDef.isRecursive
    check outcome.funcDef.translationLossFree
    let serialized = serializeIRFuncDef(outcome.funcDef)
    check serialized.contains("CALL(encodePort,[V(peer:BV64)])")
    check not serialized.contains("REC(")

  test "certified effect statements keep the binding correspondence complete":
    # The translator-introduced fresh-temp bindings (__ax_effect@<index>) cannot
    # appear in the source inventory, so they are excluded from the
    # correspondence; every source-level binding is still compared both ways.
    let claim = sha256Hex("claim:effect-chain-v1")
    let binding = carrierBinding("subjects/effectchain.nim", "toBytes", "1-12",
      ExtractEffectChainSource)
    let outcome = extractNimCarrier("subjects/effectchain.nim", "toBytes",
      ExtractEffectChainSource, claim, binding)
    check outcome.record.status == xsExtracted
    check outcome.hasFuncDef
    check outcome.funcDef.translationLossFree
    check outcome.record.completeness.translationLossFree
    check outcome.record.completeness.bindingUniverseComplete
    check outcome.record.completeness.sourceBindingCount == 3
    let serialized = serializeIRFuncDef(outcome.funcDef)
    check serialized.contains("__ax_effect@")
    check serialized.contains("CALL(add,")
    check serialized.contains("CALL(toBytesBE,")
    check extractionCarrierRecordProblem(extractionCarrierToJson(outcome.record)).len == 0

  test "a non-identifier assignment target fails closed as a translation loss":
    # obj.field = x has no IR statement node for the store; keeping only the
    # value would silently drop it, so the production path records the loss and
    # the extraction fails closed.
    let claim = sha256Hex("claim:field-asgn-v1")
    let binding = carrierBinding("subjects/fieldasgn.nim", "bump", "1-8",
      ExtractFieldAsgnSource)
    let outcome = extractNimCarrier("subjects/fieldasgn.nim", "bump",
      ExtractFieldAsgnSource, claim, binding)
    check outcome.record.status == xsUnsupported
    check outcome.record.unsupportedCode == eucTranslationLoss
    check outcome.record.unsupportedDetail.len > 0
    check not outcome.hasFuncDef
    check outcome.record.irDigest.len == 0

  test "the same claim instantiates on two subjects with only the pin changed":
    let claim = sha256Hex("claim:clamp-law-v1")
    let bA = carrierBinding("subjects/alpha/clamp.nim", "clampTo", "1-5",
      ExtractClampAlpha, repository = "test/alpha")
    let bB = carrierBinding("subjects/beta/clamp.nim", "clampTo", "1-5",
      ExtractClampBeta, repository = "test/beta",
      commit = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")
    let a = extractNimCarrier("subjects/alpha/clamp.nim", "clampTo",
      ExtractClampAlpha, claim, bA)
    let b = extractNimCarrier("subjects/beta/clamp.nim", "clampTo",
      ExtractClampBeta, claim, bB)
    check a.record.status == xsExtracted
    check b.record.status == xsExtracted
    check a.record.refinement.claimSpecDigest == claim
    check b.record.refinement.claimSpecDigest == claim
    check a.record.subjectBindingDigest != b.record.subjectBindingDigest
    check a.record.refinement.sealDigest != b.record.refinement.sealDigest
    check a.record.irDigest != b.record.irDigest
    check a.record.sourceMap.module == "subjects/alpha/clamp.nim"
    check b.record.sourceMap.module == "subjects/beta/clamp.nim"
    check extractionCarrierRecordProblem(extractionCarrierToJson(a.record)).len == 0
    check extractionCarrierRecordProblem(extractionCarrierToJson(b.record)).len == 0

  test "blob pin mismatch, invalid binding and invalid claim fail closed":
    let claim = sha256Hex("claim:fail-closed-v1")
    let wrongBlob = carrierBinding("subjects/alpha/pick.nim", "pick", "1-5",
      ExtractBranchSource, blobOverride =
      "0000000000000000000000000000000000000000000000000000000000000000")
    let mism = extractNimCarrier("subjects/alpha/pick.nim", "pick",
      ExtractBranchSource, claim, wrongBlob)
    check mism.record.status == xsUnsupported
    check mism.record.unsupportedCode == eucBlobPinMismatch
    check mism.record.unsupportedDetail.contains("declared blobSha256")
    check not mism.hasFuncDef
    check mism.record.refinement.sealDigest.len == 0
    check extractionCarrierRecordProblem(extractionCarrierToJson(mism.record)).len == 0

    let wrongModule = carrierBinding("subjects/other.nim", "pick", "1-5",
      ExtractBranchSource)
    let badMod = extractNimCarrier("subjects/alpha/pick.nim", "pick",
      ExtractBranchSource, claim, wrongModule)
    check badMod.record.unsupportedCode == eucInvalidSubjectBinding
    check badMod.record.unsupportedDetail.contains("no module entry")

    let wrongSymbol = carrierBinding("subjects/alpha/pick.nim", "other", "1-5",
      ExtractBranchSource)
    let badSym = extractNimCarrier("subjects/alpha/pick.nim", "pick",
      ExtractBranchSource, claim, wrongSymbol)
    check badSym.record.unsupportedCode == eucInvalidSubjectBinding
    check badSym.record.unsupportedDetail.contains("no symbol")

    let goodBinding = carrierBinding("subjects/alpha/pick.nim", "pick", "1-5",
      ExtractBranchSource)
    let badClaim = extractNimCarrier("subjects/alpha/pick.nim", "pick",
      ExtractBranchSource, "not-a-sha256", goodBinding)
    check badClaim.record.unsupportedCode == eucInvalidClaimIdentity

    let rustBinding = carrierBinding("subjects/alpha/pick.nim", "pick", "1-5",
      ExtractBranchSource, language = "rust")
    let langMismatch = extractNimCarrier("subjects/alpha/pick.nim", "pick",
      ExtractBranchSource, claim, rustBinding)
    check langMismatch.record.unsupportedCode == eucInvalidSubjectBinding
    check langMismatch.record.unsupportedDetail.contains("language nim")

  test "unsupported constructs fail closed with specific reason codes":
    let claim = sha256Hex("claim:unsupported-v1")
    let cases = @[
      ("subjects/loop.nim", "sumTo", ExtractLoopSource, eucUnsupportedForLoop),
      ("subjects/while.nim", "firstPositive", ExtractWhileSource, eucUnsupportedWhileLoop),
      ("subjects/obj.nim", "mkPoint", ExtractObjSource, eucUnsupportedObjectConstructor),
      ("subjects/shift.nim", "shiftLeft", ExtractShiftSource, eucUnsupportedOperator),
      ("subjects/slice.nim", "sliceAt", ExtractSliceSource, eucUnsupportedOperator),
      ("subjects/sizeof.nim", "sizeBytes", ExtractSizeofSource, eucUnsupportedLayoutIntrinsic),
      ("subjects/rec.nim", "fact", ExtractRecSource, eucUnsupportedRecursion),
      ("subjects/tmpl.nim", "twice", ExtractTemplateSource, eucUnsupportedDeclKind),
      ("subjects/dup.nim", "dup", ExtractAmbiguousSource, eucAmbiguousOverload),
      ("subjects/enumcase.nim", "label", ExtractEnumCaseSource, eucUnsupportedCasePattern)
    ]
    for c in cases:
      let binding = carrierBinding(c[0], c[1], "1-5", c[2])
      let outcome = extractNimCarrier(c[0], c[1], c[2], claim, binding)
      check outcome.record.status == xsUnsupported
      check outcome.record.unsupportedCode == c[3]
      check outcome.record.unsupportedDetail.len > 0
      check not outcome.hasFuncDef
      check outcome.record.irDigest.len == 0
      check outcome.record.modelBoundary.len == 0
      check outcome.record.refinement.sealDigest.len == 0
      check extractionCarrierRecordProblem(extractionCarrierToJson(outcome.record)).len == 0

    let missingBinding = carrierBinding("subjects/loop.nim", "missing", "1-5",
      ExtractLoopSource)
    let missing = extractNimCarrier("subjects/loop.nim", "missing",
      ExtractLoopSource, claim, missingBinding)
    check missing.record.unsupportedCode == eucSymbolNotFound

  test "constructed carrier requires caveat, replay and boundary and cannot carry a seal":
    let claim = sha256Hex("claim:constructed-v1")
    let src = "template gate(x: int): bool = x == 1\n"
    let binding = carrierBinding("subjects/gate.nim", "gate", "1", src)
    let funcDef = constructedTestFuncDef("constructedGate")
    let replay = constructedReplay()
    let valid = constructCarrierRecord(funcDef, binding, "subjects/gate.nim",
      "gate", "1", src, "constructed-model:grounding=subjects/gate.nim:1",
      @["the carrier is a constructed model, not extracted source"],
      @["not a source extraction claim"], replay, claim, "nim", "nim-constructed-v1")
    check valid.record.status == xsConstructed
    check valid.record.unsupportedCode == eucNone
    check valid.hasFuncDef
    check valid.record.carrierName == "constructedGate"
    check valid.record.modelBoundary.contains("constructed-model")
    check valid.record.modelCaveats.len == 1
    check valid.record.nonClaims.len == 1
    check valid.record.replay == replay
    check valid.record.refinement.sealDigest.len == 0
    check valid.record.completeness.opaqueExpansionStatus == "constructed-model"
    check not valid.record.completeness.translationLossFree
    check not valid.record.completeness.bindingUniverseComplete
    check valid.record.completeness.completenessDigest.len == 0
    let validJson = extractionCarrierToJson(valid.record)
    check validJson["status"].getStr("") == "constructed"
    check extractionCarrierRecordProblem(validJson).len == 0

    let noCaveat = constructCarrierRecord(funcDef, binding, "subjects/gate.nim",
      "gate", "1", src, "constructed-model:grounding=subjects/gate.nim:1",
      @[], @["not a source extraction claim"], replay, claim, "nim", "nim-constructed-v1")
    check noCaveat.record.unsupportedCode == eucConstructedCaveatMissing

    let noNonClaim = constructCarrierRecord(funcDef, binding, "subjects/gate.nim",
      "gate", "1", src, "constructed-model:grounding=subjects/gate.nim:1",
      @["constructed model caveat"], @[], replay, claim, "nim", "nim-constructed-v1")
    check noNonClaim.record.unsupportedCode == eucConstructedCaveatMissing

    let noBoundary = constructCarrierRecord(funcDef, binding, "subjects/gate.nim",
      "gate", "1", src, "",
      @["constructed model caveat"], @["not a source extraction claim"], replay,
      claim, "nim", "nim-constructed-v1")
    check noBoundary.record.unsupportedCode == eucConstructedBoundaryMissing

    let badReplay = ReplayContract(templateId: "", importModule: "subjects/gate",
      observationKind: "single-call-int", slots: @["<module>", "<lit>"])
    let noReplay = constructCarrierRecord(funcDef, binding, "subjects/gate.nim",
      "gate", "1", src, "constructed-model:grounding=subjects/gate.nim:1",
      @["constructed model caveat"], @["not a source extraction claim"], badReplay,
      claim, "nim", "nim-constructed-v1")
    check noReplay.record.unsupportedCode == eucConstructedReplayMissing

    let tamperedSeal = extractionCarrierToJson(valid.record)
    tamperedSeal["refinement"]["sealDigest"] = %"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    let sealProblem = extractionCarrierRecordProblem(tamperedSeal)
    check sealProblem.len > 0
    check sealProblem.contains("must not carry")

    let tamperedStatus = extractionCarrierToJson(valid.record)
    tamperedStatus["status"] = %"extracted"
    check extractionCarrierRecordProblem(tamperedStatus).len > 0

    let tamperedReplay = extractionCarrierToJson(valid.record)
    tamperedReplay["replay"]["templateId"] = %""
    check extractionCarrierRecordProblem(tamperedReplay).len > 0

    let tamperedCaveat = extractionCarrierToJson(valid.record)
    tamperedCaveat["modelCaveats"] = newJArray()
    check extractionCarrierRecordProblem(tamperedCaveat).contains("modelCaveats")

  test "extraction seal and record validation are tamper-evident":
    let claim = sha256Hex("claim:tamper-v1")
    let src = ExtractBranchSource
    let binding = carrierBinding("subjects/alpha/pick.nim", "pick", "1-5", src)
    let outcome = extractNimCarrier("subjects/alpha/pick.nim", "pick", src,
      claim, binding)
    check outcome.record.status == xsExtracted
    let base = extractionCarrierToJson(outcome.record)
    check extractionCarrierRecordProblem(base).len == 0

    var badSeal = extractionCarrierToJson(outcome.record)
    var seal = badSeal["refinement"]["sealDigest"].getStr("")
    seal[0] = if seal[0] == 'a': 'b' else: 'a'
    badSeal["refinement"]["sealDigest"] = %seal
    let sealProblem = extractionCarrierRecordProblem(badSeal)
    check sealProblem.contains("sealDigest")

    var badMap = extractionCarrierToJson(outcome.record)
    badMap["sourceMap"]["blobSha256"] = %sha256Hex("other")
    check extractionCarrierRecordProblem(badMap).len > 0

    var badComp = extractionCarrierToJson(outcome.record)
    badComp["completeness"]["translationLossFree"] = %false
    check extractionCarrierRecordProblem(badComp).len > 0

    var badBinding = extractionCarrierToJson(outcome.record)
    badBinding["subjectBindingDigest"] = %sha256Hex("other-binding")
    check extractionCarrierRecordProblem(badBinding).len > 0

    var badStatus = extractionCarrierToJson(outcome.record)
    badStatus["status"] = %"constructed"
    check extractionCarrierRecordProblem(badStatus).len > 0

  test "language-neutral record interface exercises a Rust adapter-shaped carrier":
    let claim = sha256Hex("claim:rust-adapter-shape-v1")
    let src = "pub fn checked_add(a: u32, b: u32) -> u32 { a + b }\n"
    let binding = carrierBinding("src/lib.rs", "checked_add", "", src,
      language = "rust", repository = "rust/adapter-subject",
      commit = "1111111111111111111111111111111111111111")
    let funcDef = constructedTestFuncDef("rust_checked_add")
    let replay = ReplayContract(templateId: "single-call-int",
      importModule: "axiom_rust_probe", observationKind: "single-call-int",
      slots: @["<module>", "<lit>"])
    let rustRecord = constructCarrierRecord(funcDef, binding, "src/lib.rs",
      "checked_add", "", src, "constructed-model:grounding=src/lib.rs:1",
      @["Rust adapter contract exercise; extraction owned by #1176"],
      @["not a Rust extraction implementation"], replay, claim, "rust",
      "rust-charon-llbc-v1")
    check rustRecord.record.status == xsConstructed
    check rustRecord.record.sourceMap.language == "rust"
    check rustRecord.record.sourceMap.adapterId == "rust-charon-llbc-v1"
    let rustJson = extractionCarrierToJson(rustRecord.record)
    check extractionCarrierRecordProblem(rustJson).len == 0
    check rustJson["schemaVersion"].getStr("") == ExtractionCarrierSchemaVersion
    check rustJson["status"].getStr("") == "constructed"

    # The Nim constructed record uses the exact same schema and rules; only the
    # adapter identity, language and binding differ.
    let nimSrc = "template gate(x: int): bool = x == 1\n"
    let nimBinding = carrierBinding("subjects/gate.nim", "gate", "1", nimSrc)
    let nimRecord = constructCarrierRecord(constructedTestFuncDef("nimGate"),
      nimBinding, "subjects/gate.nim", "gate", "1", nimSrc,
      "constructed-model:grounding=subjects/gate.nim:1",
      @["constructed Nim carrier"], @["not a source extraction claim"],
      constructedReplay(), claim, "nim", "nim-constructed-v1")
    let nimJson = extractionCarrierToJson(nimRecord.record)
    check extractionCarrierRecordProblem(nimJson).len == 0
    var rustKeys: seq[string] = @[]
    var nimKeys: seq[string] = @[]
    for k, v in rustJson: rustKeys.add(k)
    for k, v in nimJson: nimKeys.add(k)
    rustKeys.sort()
    nimKeys.sort()
    check rustKeys == nimKeys

  test "Zero-Footprint: extraction and constructed synthesis do not write the subject tree":
    let root = getTempDir() / "ax_1173_zero_footprint"
    if dirExists(root):
      removeDir(root)
    let subjectDir = root / "subjects" / "alpha"
    createDir(subjectDir)
    let moduleFile = subjectDir / "pick.nim"
    writeFile(moduleFile, ExtractBranchSource)
    try:
      let before = carrierTreeDigest(root)
      let src = readFile(moduleFile)
      let binding = carrierBinding("subjects/alpha/pick.nim", "pick", "1-5", src)
      let extracted = extractNimCarrier("subjects/alpha/pick.nim", "pick",
        src, sha256Hex("claim:zero-footprint-v1"), binding)
      check extracted.record.status == xsExtracted
      let replay = constructedReplay()
      let constructed = constructCarrierRecord(constructedTestFuncDef("zeroFootprint"),
        binding, "subjects/alpha/pick.nim", "pick", "1-5", src,
        "constructed-model:grounding=subjects/alpha/pick.nim:1-5",
        @["constructed carrier"], @["not a source extraction claim"], replay,
        sha256Hex("claim:zero-footprint-v1"), "nim", "nim-constructed-v1")
      check constructed.record.status == xsConstructed
      let after = carrierTreeDigest(root)
      check after == before
      check readFile(moduleFile) == ExtractBranchSource
    finally:
      if dirExists(root):
        removeDir(root)

suite "constructed carrier overlay envelope (#1173)":

  test "TOML and BytesView remain constructed carriers with caveat and replay contract":
    let regRes = loadExternalSubjectRegistry(repoRootConst() / "config" / "spec")
    check regRes.isOk()
    let reg = regRes.get
    var sawToml = false
    var sawBv = false
    for entry in reg.entries:
      if entry.specRelPath == "toml_d2_agent_spec.json":
        sawToml = true
        check entry.capability == capConstructedGate
        check entry.constructed.isSome
        check entry.constructed.get.symbols == @["d2StringGateReject", "d2CommentGateReject"]
        check entry.replay.isSome
        check entry.replay.get.templateId == "d2-gate-reject-v1"
        check entry.raw{"semanticCaveats"}.kind == JArray
        check entry.raw{"semanticCaveats"}.len >= 1
        check entry.raw{"nonClaims"}.kind == JArray
        check entry.raw{"nonClaims"}.len >= 1
      elif entry.specRelPath == "nim_libp2p_bytesview_slice.json":
        sawBv = true
        check entry.capability == capArithmeticLaw
        # #1745: the declared subject symbol kind drives capability disclosure
        check entry.raw{"subject"}{"symbolKinds"}{"toOpenArray"}.kind == JString
        check entry.raw{"subject"}{"symbolKinds"}{"toOpenArray"}.getStr("") ==
          "template"
        check entry.constructed.isSome
        check entry.constructed.get.symbols == @["bvSliceLenActual", "bvSliceLenControl"]
        check entry.replay.isSome
        check entry.replay.get.templateId == "bv-slice-len-v1"
        check entry.raw{"semanticCaveats"}.kind == JArray
        check entry.raw{"semanticCaveats"}.len >= 1
        check entry.raw{"nonClaims"}.kind == JArray
        check entry.raw{"nonClaims"}.len >= 1
    check sawToml
    check sawBv

  test "explicit constructed capability envelope rejects missing caveat or replay":
    let docText = readFile(repoRootConst() / "config" / "spec" /
      "toml_d2_agent_spec.json")
    let baseDoc = parseJson(docText)
    var noCaveat = baseDoc.copy()
    noCaveat.delete("semanticCaveats")
    let dirA = writeTempSpecDir("constructed_no_caveat",
      @[(n: "toml_d2_agent_spec.json", c: $noCaveat)])
    let resA = loadExternalSubjectRegistry(dirA)
    check resA.isErr()
    check resA.error.contains("semanticCaveats")

    var noReplay = baseDoc.copy()
    noReplay.delete("replay")
    let dirB = writeTempSpecDir("constructed_no_replay",
      @[(n: "toml_d2_agent_spec.json", c: $noReplay)])
    let resB = loadExternalSubjectRegistry(dirB)
    check resB.isErr()
    check resB.error.contains("replay contract")

    var noClaims = baseDoc.copy()
    noClaims.delete("nonClaims")
    let dirC = writeTempSpecDir("constructed_no_nonclaims",
      @[(n: "toml_d2_agent_spec.json", c: $noClaims)])
    let resC = loadExternalSubjectRegistry(dirC)
    check resC.isErr()
    check resC.error.contains("nonClaims")



proc rustCarrierBinding(modulePath, symbolName, sourceLines, source: string;
    language = "rust"; blobOverride = ""): JsonNode =
  let blob = if blobOverride.len > 0: blobOverride else: sha256Hex(source)
  result = newJObject()
  result["schemaVersion"] = %"axiom.subject-binding.v1"
  result["repository"] = %"fixture/ticket-wait-rs"
  result["commit"] = %"0123456789abcdef0123456789abcdef01234567"
  result["language"] = %language
  result["version"] = %"rustc 1.83.0"
  result["target"] = %"x86_64-unknown-linux-gnu"
  result["features"] = %*["std"]
  var sym = newJObject()
  sym["name"] = %symbolName
  sym["sourceLines"] = %sourceLines
  var syms = newJArray()
  syms.add(sym)
  var modNode = newJObject()
  modNode["module"] = %modulePath
  modNode["symbols"] = syms
  modNode["blobSha256"] = %blob
  var mods = newJArray()
  mods.add(modNode)
  result["modules"] = mods

proc rustProbeLlbcText(): string =
  readFile(repoRootConst() / "tests" / "fixtures" / "rust" /
    "axiom_rust_probe" / "axiom_rust_probe.llbc")

proc rustProbeLibSource(): string =
  readFile(repoRootConst() / "tests" / "fixtures" / "rust" /
    "axiom_rust_probe" / "src" / "lib.rs")

proc bytesAsString(bytes: seq[byte]): string =
  result = newString(bytes.len)
  for i in 0 ..< bytes.len:
    result[i] = char(bytes[i])

proc rustAgreeOutcome(llbcText, funcName: string): RustSubjectOutcome =
  ## Deterministic eaAgree outcome built from the pure producer leg and the
  ## canonical->IR derivation; the unit suite never spawns the Lean reference
  ## worker (the real differential is exercised by the Rust gateway suites).
  let produced = rustSubjectToCanonical(llbcText, funcName)
  doAssert produced.ok
  let derivation = rustCanonicalToIr(produced.canonical)
  doAssert derivation.ok
  let digest = sha256Hex(bytesAsString(serializeIRExprAligned(derivation.body)))
  RustSubjectOutcome(
    producer: produced,
    agreement: ExtractionAgreementResult(verdict: eaAgree,
      reason: "EA_AGREE", nimDigest: digest, leanDigest: digest))

suite "Rust extraction carrier adapter (#1176)":

  test "committed Rust probe add_u8 extracts through the shared carrier schema":
    let llbc = rustProbeLlbcText()
    let source = rustProbeLibSource()
    let binding = rustCarrierBinding("src/lib.rs", "add_u8", "3-5", source)
    let claimHex = sha256Hex("claim:rust-add-u8")
    let outcome = rustAgreeOutcome(llbc, "add_u8")
    let res = extractRustCarrier(llbc, "src/lib.rs", "add_u8", source,
      claimHex, binding, precomputedOutcome = some(outcome))
    check res.record.status == xsExtracted
    check res.hasFuncDef
    check res.funcDef.name == "add_u8"
    let rec = res.record
    check rec.sourceMap.language == "rust"
    check rec.sourceMap.adapterId == "rust-charon-llbc-v1"
    check rec.sourceMap.module == "src/lib.rs"
    check rec.sourceMap.symbol == "add_u8"
    check rec.sourceMap.declaredSourceLines == "3-5"
    check rec.sourceMap.measuredStartLine == 3
    check rec.sourceMap.measuredEndLine == 5
    check rec.sourceMap.blobSha256 == sha256Hex(source)
    check rec.subjectBindingDigest == declaredSubjectBindingDigest(binding)
    check rec.irDigest == outcome.agreement.nimDigest
    check rec.completeness.translationLossFree
    check rec.completeness.bindingUniverseComplete
    check rec.completeness.opaqueExpansionStatus == "none"
    check rec.completeness.sourceBindingCount == 4
    check rec.completeness.irBindingCount == 4
    check rec.completeness.completenessDigest.len == 64
    check rec.refinement.sealDigest.len == 64
    check rec.refinement.claimSpecDigest == claimHex
    check rec.refinement.subjectBindingDigest == rec.subjectBindingDigest
    check rec.modelBoundary.contains("adapter=rust-charon-llbc-v1")
    check rec.modelCaveats.len == 0
    check rec.nonClaims.len == 0
    check rec.replay.templateId == ""
    check rec.derivedFromExtraction == false
    let carrierJson = extractionCarrierToJson(rec)
    check extractionCarrierRecordProblem(carrierJson) == ""
    check carrierJson["schemaVersion"].getStr("") == "axiom.extraction-carrier.v1"

  test "Rust adapter rejects bad bindings, pins, symbols and claims with closed codes":
    let llbc = rustProbeLlbcText()
    let source = rustProbeLibSource()
    let claimHex = sha256Hex("claim:rust-bad")
    let outcome = rustAgreeOutcome(llbc, "add_u8")

    let nimBinding = rustCarrierBinding("src/lib.rs", "add_u8", "3-5", source,
      language = "nim")
    let rLang = extractRustCarrier(llbc, "src/lib.rs", "add_u8", source,
      claimHex, nimBinding, precomputedOutcome = some(outcome))
    check rLang.record.status == xsUnsupported
    check $rLang.record.unsupportedCode == "invalid-subject-binding"
    check rLang.record.sourceMap.measuredStartLine == 0
    check extractionCarrierRecordProblem(
      extractionCarrierToJson(rLang.record)) == ""

    let badBlob = rustCarrierBinding("src/lib.rs", "add_u8", "3-5", source,
      blobOverride = "a".repeat(64))
    let rBlob = extractRustCarrier(llbc, "src/lib.rs", "add_u8", source,
      claimHex, badBlob, precomputedOutcome = some(outcome))
    check $rBlob.record.unsupportedCode == "blob-pin-mismatch"

    let wrongSymbol = rustCarrierBinding("src/lib.rs", "is_zero", "12-14", source)
    let rSym = extractRustCarrier(llbc, "src/lib.rs", "add_u8", source,
      claimHex, wrongSymbol, precomputedOutcome = some(outcome))
    check $rSym.record.unsupportedCode == "invalid-subject-binding"

    let rClaim = extractRustCarrier(llbc, "src/lib.rs", "add_u8", source,
      "not-hex", rustCarrierBinding("src/lib.rs", "add_u8", "3-5", source),
      precomputedOutcome = some(outcome))
    check $rClaim.record.unsupportedCode == "invalid-claim-identity"

    let missingSource = "pub fn other() -> u8 {\n    0\n}\n"
    let missingBinding = rustCarrierBinding("src/lib.rs", "add_u8", "3-5",
      missingSource)
    let rMissing = extractRustCarrier(llbc, "src/lib.rs", "add_u8",
      missingSource, claimHex, missingBinding,
      precomputedOutcome = some(outcome))
    check $rMissing.record.unsupportedCode == "symbol-not-found"

    let ambiguousSource = "pub fn add_u8(a: u8) -> u8 {\n    a\n}\n\n" &
      "pub fn add_u8(a: u8, b: u8) -> u8 {\n    a + b\n}\n"
    let rAmbig = extractRustCarrier(llbc, "src/lib.rs", "add_u8",
      ambiguousSource, claimHex,
      rustCarrierBinding("src/lib.rs", "add_u8", "", ambiguousSource),
      precomputedOutcome = some(outcome))
    check $rAmbig.record.unsupportedCode == "ambiguous-overload"

    let shiftedSpan = "\n" & source
    let rSpan = extractRustCarrier(llbc, "src/lib.rs", "add_u8", shiftedSpan,
      claimHex, rustCarrierBinding("src/lib.rs", "add_u8", "4-6", shiftedSpan),
      precomputedOutcome = some(outcome))
    check $rSpan.record.unsupportedCode == "invalid-subject-binding"

    let unbalanced = "pub fn add_u8(a: u8) -> u8 {\n    a\n"
    let rParse = extractRustCarrier(llbc, "src/lib.rs", "add_u8", unbalanced,
      claimHex, rustCarrierBinding("src/lib.rs", "add_u8", "", unbalanced),
      precomputedOutcome = some(outcome))
    check $rParse.record.unsupportedCode == "parse-failure"

  test "Rust unsupported constructs and failed agreement fail closed, never extracted":
    let llbc = rustProbeLlbcText()
    let source = rustProbeLibSource()
    let binding = rustCarrierBinding("src/lib.rs", "add_u8", "3-5", source)
    let claimHex = sha256Hex("claim:rust-failclosed")
    let base = repoRootConst() / "tests" / "fixtures" / "rust"
    let implLlbc = readFile(base / "axiom_impl_probe" / "axiom_impl_probe.llbc")
    let implSource = readFile(base / "axiom_impl_probe" / "src" / "lib.rs")
    let implBinding = rustCarrierBinding("src/lib.rs", "free_add_u8", "4-6",
      implSource)
    let rejected = rustSubjectToCanonical(implLlbc, "free_add_u8")
    check not rejected.ok
    check rejected.error == rceUnsupportedGrammar
    check rejected.reason.contains("Call")
    let rejectedOutcome = RustSubjectOutcome(
      producer: rejected,
      agreement: ExtractionAgreementResult(verdict: eaUnsupported,
        reason: "out-of-scope subject grammar", nimDigest: "", leanDigest: ""))
    let unsupported = extractRustCarrier(implLlbc, "src/lib.rs", "free_add_u8",
      implSource, claimHex, implBinding, precomputedOutcome = some(rejectedOutcome))
    check unsupported.record.status == xsUnsupported
    check $unsupported.record.unsupportedCode == "unsupported-construct"
    check not unsupported.hasFuncDef
    check extractionCarrierRecordProblem(
      extractionCarrierToJson(unsupported.record)) == ""

    let agreed = rustAgreeOutcome(llbc, "add_u8")
    let mismatchOutcome = RustSubjectOutcome(
      producer: agreed.producer,
      agreement: ExtractionAgreementResult(verdict: eaMismatch,
        reason: "IR_Nim != IR_Lean", nimDigest: "", leanDigest: ""))
    let mismatch = extractRustCarrier(llbc, "src/lib.rs", "add_u8", source,
      claimHex, binding, precomputedOutcome = some(mismatchOutcome))
    check $mismatch.record.unsupportedCode == "loss-free-contradiction"

    let contractOutcome = RustSubjectOutcome(
      producer: agreed.producer,
      agreement: ExtractionAgreementResult(verdict: eaMismatch,
        reason: "file table rejected", nimDigest: "", leanDigest: ""),
      rejection: RustFileTableRejection(rule: "path_absolute", index: 1,
        crateName: "axiom_rust_probe", rawPath: "/abs/lib.rs"))
    let contractRefused = extractRustCarrier(llbc, "src/lib.rs", "add_u8",
      source, claimHex, binding, precomputedOutcome = some(contractOutcome))
    check $contractRefused.record.unsupportedCode == "invalid-subject-binding"

    let wireOutcome = RustSubjectOutcome(
      producer: agreed.producer,
      agreement: ExtractionAgreementResult(verdict: eaUnsupported,
        reason: "canonical AST contains a node outside the certified-subset wire set",
        nimDigest: "", leanDigest: ""))
    let wire = extractRustCarrier(llbc, "src/lib.rs", "add_u8", source,
      claimHex, binding, precomputedOutcome = some(wireOutcome))
    check $wire.record.unsupportedCode == "unsupported-construct"

    let refOutcome = RustSubjectOutcome(
      producer: agreed.producer,
      agreement: ExtractionAgreementResult(verdict: eaReferenceError,
        reason: "reference extractor unavailable", nimDigest: "", leanDigest: ""))
    let refFailed = extractRustCarrier(llbc, "src/lib.rs", "add_u8", source,
      claimHex, binding, precomputedOutcome = some(refOutcome))
    check $refFailed.record.unsupportedCode == "binding-universe-incomplete"

    let zeroDigest = RustSubjectOutcome(
      producer: agreed.producer,
      agreement: ExtractionAgreementResult(verdict: eaAgree,
        reason: "EA_AGREE", nimDigest: "", leanDigest: ""))
    let badDigest = extractRustCarrier(llbc, "src/lib.rs", "add_u8", source,
      claimHex, binding, precomputedOutcome = some(zeroDigest))
    check $badDigest.record.unsupportedCode == "translation-loss"

  test "constructed Rust carrier carries no seal and one lane binds Nim and Rust":
    let source = rustProbeLibSource()
    let binding = rustCarrierBinding("src/lib.rs", "add_u8", "3-5", source)
    let claimHex = sha256Hex("claim:rust-constructed")
    let replay = ReplayContract(templateId: "single-call-int",
      importModule: "axiom_rust_probe", observationKind: "single-call-int",
      slots: @["<module>", "<lit>"])
    let constructed = constructRustCarrier(
      constructedTestFuncDef("rust_add_u8"), binding, "src/lib.rs", "add_u8",
      "3-5", source, "constructed-model:grounding=src/lib.rs:3-5",
      @["Rust carrier is a constructed model, not an extraction"],
      @["not a Rust extraction claim"], replay, claimHex)
    check constructed.record.status == xsConstructed
    check constructed.record.sourceMap.language == "rust"
    check constructed.record.sourceMap.adapterId == "rust-charon-llbc-v1"
    check constructed.record.refinement.sealDigest == ""
    check constructed.record.derivedFromExtraction == false
    check extractionCarrierRecordProblem(
      extractionCarrierToJson(constructed.record)) == ""

    let nimBinding = rustCarrierBinding("src/lib.rs", "add_u8", "3-5", source,
      language = "nim")
    let cross = constructRustCarrier(constructedTestFuncDef("rust_add_u8"),
      nimBinding, "src/lib.rs", "add_u8", "3-5", source,
      "constructed-model:grounding=src/lib.rs:3-5", @["caveat"],
      @["non-claim"], replay, claimHex)
    check $cross.record.unsupportedCode == "invalid-subject-binding"

    let laneDef = parseJson(readFile(repoRootConst() / "config" / "lane" /
      "ticket_wait_truncation.lane.json"))
    let nimLaneBinding = parseJson(readFile(repoRootConst() / "config" / "lane" /
      "bindings" / "ticket_wait_583f2c2e.binding.json"))
    var rustLaneBinding = nimLaneBinding.copy()
    rustLaneBinding["adapter"]["language"] = %"rust"
    rustLaneBinding["adapter"]["adapterId"] = %"rust-charon-llbc-v1"
    rustLaneBinding["subjectBinding"]["repository"] = %"fixture/ticket-wait-rs"
    rustLaneBinding["subjectBinding"]["commit"] =
      %"0123456789abcdef0123456789abcdef01234567"
    rustLaneBinding["subjectBinding"]["language"] = %"rust"
    rustLaneBinding["subjectBinding"]["version"] = %"rustc 1.83.0"
    rustLaneBinding["subjectBinding"]["target"] = %"x86_64-unknown-linux-gnu"
    rustLaneBinding["subjectBinding"]["features"] = %*["std"]
    rustLaneBinding["subjectBinding"]["modules"] = binding["modules"]
    rustLaneBinding["adoptionRecord"]["adoptedSpecHash"] =
      %laneDefinitionSpecIdentity(laneDef)
    rustLaneBinding["adoptionRecord"]["subjectBindingDigest"] =
      %declaredSubjectBindingDigest(rustLaneBinding["subjectBinding"])
    let nimInst = instantiateLane(laneDef, nimLaneBinding)
    let rustInst = instantiateLane(laneDef, rustLaneBinding)
    check nimInst["status"].getStr("") == "INSTANTIATED"
    check rustInst["status"].getStr("") == "INSTANTIATED"
    check nimInst["laneDefinitionDigest"].getStr("") ==
      rustInst["laneDefinitionDigest"].getStr("")
    check nimInst["specIdentity"].getStr("") ==
      rustInst["specIdentity"].getStr("")
    check nimInst["subjectBindingDigest"].getStr("") !=
      rustInst["subjectBindingDigest"].getStr("")
    check rustInst["subjectBindingDigest"].getStr("") ==
      declaredSubjectBindingDigest(binding)
    for i in 0 ..< 2:
      check rustInst["claims"][i]["obligationId"].getStr("") ==
        nimInst["claims"][i]["obligationId"].getStr("")
      check rustInst["claims"][i]["pre"].getStr("") ==
        nimInst["claims"][i]["pre"].getStr("")
      check rustInst["claims"][i]["post"].getStr("") ==
        nimInst["claims"][i]["post"].getStr("")
      check rustInst["claims"][i]["claimId"].getStr("") !=
        nimInst["claims"][i]["claimId"].getStr("")
    let llbc = rustProbeLlbcText()
    let outcome = rustAgreeOutcome(llbc, "add_u8")
    let extracted = extractRustCarrier(llbc, "src/lib.rs", "add_u8", source,
      claimHex, binding, precomputedOutcome = some(outcome))
    check extracted.record.status == xsExtracted
    check extracted.record.subjectBindingDigest ==
      rustInst["subjectBindingDigest"].getStr("")
    check extracted.record.refinement.subjectBindingDigest ==
      rustInst["subjectBindingDigest"].getStr("")

  test "Rust subject language identity is measured from the probe and LLBC target":
    let llbc = rustProbeLlbcText()
    let li = measureRustLanguageIdentity(llbc)
    check li.language == "rust"
    check li.target == "x86_64-unknown-linux-gnu"
    if findExe("rustc").len > 0:
      check li.version.startsWith("rustc ")
    let outOfGrammar = measureRustLanguageIdentity("not json")
    check outOfGrammar.language == "rust"
    check outOfGrammar.target.len == 0

# ---------------------------------------------------------------------------
# #1750: generic subjectIntake constructed-only marking + run-prep source check
# ---------------------------------------------------------------------------

suite "subjectIntake — explicit constructed-only marking (generic, fail-closed)":

  proc bvDoc(): JsonNode =
    parseJson(readFile(repoRootConst() / "config" / "spec" /
      "nim_libp2p_bytesview_slice.json"))

  proc loadOne(doc: JsonNode; dirName: string): Result[ExternalSubjectRegistry, string] =
    let dir = getTempDir() / ("ax_intake_" & dirName & "_" & $getCurrentProcessId())
    createDir(dir)
    writeFile(dir / "lane.json", $doc)
    loadExternalSubjectRegistry(dir)

  test "committed bytesview overlay marks toOpenArray as constructed-only template":
    let reg = loadExternalSubjectRegistry()
    check reg.isOk()
    var found = false
    for entry in reg.get().entries:
      if entry.specId == "SPEC-LIBP2P-BV-SLICE":
        found = true
        check entry.subjectIntake.isSome
        let intake = entry.subjectIntake.get
        check intake.mode == "constructed-only"
        check intake.declaredKinds.len == 1
        check intake.declaredKinds[0].symbol == "toOpenArray"
        check intake.declaredKinds[0].kind == "template"
    check found

  test "envelope rejects an unknown mode":
    var doc = bvDoc()
    doc["subjectIntake"]["mode"] = %"allow"
    let res = loadOne(doc, "mode")
    check res.isErr()
    check res.error.contains("constructed-only")

  test "envelope rejects an unexpected key (closed schema)":
    var doc = bvDoc()
    doc["subjectIntake"]["extra"] = %true
    let res = loadOne(doc, "key")
    check res.isErr()
    check res.error.contains("unexpected key")

  test "envelope rejects a non-governed symbol":
    var doc = bvDoc()
    doc["subjectIntake"]["declaredKinds"] = %*{"notGoverned": "template"}
    let res = loadOne(doc, "sym")
    check res.isErr()
    check res.error.contains("not a governed subject symbol")

  test "envelope rejects a routine declaration kind":
    var doc = bvDoc()
    doc["subjectIntake"]["declaredKinds"] = %*{"toOpenArray": "func"}
    let res = loadOne(doc, "kind")
    check res.isErr()
    check res.error.contains("non-routine declaration kind")

  test "envelope rejects subjectIntake on a capability with no constructed carriers":
    var doc = parseJson(readFile(repoRootConst() / "config" / "spec" /
      "nim_stew_base32_rem_spec.json"))
    doc["subjectIntake"] = %*{"mode": "constructed-only",
      "declaredKinds": {"decodedLength": "template"}}
    let res = loadOne(doc, "cap")
    check res.isErr()
    check res.error.contains("synthesizes no constructed carriers")

  proc tempSubject(decl: string; dirName: string): string =
    let root = getTempDir() / ("ax_intake_subj_" & dirName & "_" &
      $getCurrentProcessId())
    let modAbs = root / "libp2p" / "utils" / "bytesview.nim"
    createDir(parentDir(modAbs))
    writeFile(modAbs, decl)
    root

  test "run-prep intake: unmarked template fails naming the kind":
    var doc = bvDoc()
    doc.delete("subjectIntake")
    let reg = loadOne(doc, "unmarked")
    check reg.isOk()
    let root = tempSubject(
      "template toOpenArray*(v: int, b, e: int): int =\n  e\n", "unmarked")
    let res = validateSubjectIntakeAgainstSource(reg.get().entries, root)
    check res.isErr()
    check res.error.contains("UNSUPPORTED_SUBJECT_SYMBOL_KIND(template)")
    check res.error.contains("toOpenArray")

  test "run-prep intake: marked template matching source passes":
    let reg = loadOne(bvDoc(), "marked")
    check reg.isOk()
    let root = tempSubject(
      "template toOpenArray*(v: int, b, e: int): int =\n  e\n", "marked")
    check validateSubjectIntakeAgainstSource(reg.get().entries, root).isOk()

  test "run-prep intake: marking disagreeing with the source fails closed":
    let reg = loadOne(bvDoc(), "mismatch")
    check reg.isOk()
    let root = tempSubject(
      "template toOpenArray*(v: int, b, e: int): int =\n  e\n", "mismatch")
    # declaredKinds says template, but a macro source is a disagreement
    var doc = bvDoc()
    let regCustom = loadOne(doc, "mismatch2")
    check regCustom.isOk()
    writeFile(root / "libp2p" / "utils" / "bytesview.nim",
      "macro toOpenArray*(v: int): int =\n  v\n")
    let res = validateSubjectIntakeAgainstSource(reg.get().entries, root)
    check res.isErr()
    check res.error.contains("UNSUPPORTED_SUBJECT_SYMBOL_KIND(macro)")

  test "run-prep intake: unmarked routine subject passes":
    var doc = bvDoc()
    doc.delete("subjectIntake")
    let reg = loadOne(doc, "routine")
    check reg.isOk()
    let root = tempSubject(
      "proc toOpenArray*(v: int, b, e: int): int =\n  e\n", "routine")
    check validateSubjectIntakeAgainstSource(reg.get().entries, root).isOk()

suite "evidenceAxes — six-axis evidence projection (#1750/#1753/#1745)":

  proc unitAxes(state: JsonNode; unitId: string): JsonNode =
    let axes = projectEvidenceAxes(state)
    check axes["schemaVersion"].getStr() == evidenceAxesSchemaVersion
    for u in axes["units"]:
      if u["unitId"].getStr() == unitId:
        return u
    raise newException(ValueError, "unit missing from evidence axes: " & unitId)

  test "positive carrier pass with missing seal: PROVED but extraction_declined":
    let u = "libp2p/utils/bytesview.nim::toOpenArray"
    let state = %*{
      "nodeReports": [{"nodeId": u, "status": "not_verifiable",
        "cacheHit": false,
        "evidenceLogJson": "{\"solverStatus\":\"unsat\",\"leanKernelVerified\":false}"}],
      "runAccounting": {"units": [{"unitId": u, "requirementDecision": "REQUIRED",
        "verificationOutcome": "PASSED_UNSEALED", "executionEvidence": "ATTEMPTED",
        "obligationsPassedUnsealed": true}]},
      "unitEvidenceRefs": {u: {"claimOutcome": "clProved"}},
      "display": {"units": [{"targetSymbol": u, "bugAttribution": "Unknown",
        "propositionVerdict": "UNKNOWN"}]}}
    let axes = unitAxes(state, u)
    check axes["execution"].getStr() == "passed"
    check axes["canonicalization"].getStr() == "extraction_declined"
    check axes["replay"].getStr() == "not_run"
    check axes["proposition"].getStr() == "PROVED"
    check axes["attribution"].getStr() == "grounds_absent"
    check axes["reporting"].getStr() == "target_mismatch"

  test "replay-confirmed counterexample without grounds: DISPROVED, grounds_insufficient":
    let u = "toml_serialization/lexer.nim::scanString"
    let state = %*{
      "nodeReports": [{"nodeId": u, "status": "failed", "cacheHit": false}],
      "findingEvidence": {u: {"claimOutcome": "clDisproved",
        "rowStatus": "failed", "machineVerdict": "FAIL",
        "machineEstablished": true,
        "counterExample": ["replay.verdict=rvAgree"]}},
      "display": {"units": [{"targetSymbol": u,
        "bugAttribution": "Unknown", "propositionVerdict": "DISPROVED"}]}}
    let axes = unitAxes(state, u)
    check axes["execution"].getStr() == "failed"
    check axes["replay"].getStr() == "counterexample_confirmed"
    check axes["proposition"].getStr() == "DISPROVED"
    check axes["attribution"].getStr() == "grounds_absent"
    check axes["reporting"].getStr() == "grounds_insufficient"

  test "DISPROVED with confirmed grounds is reportable; UNKNOWN is never promoted":
    let u = "stew/base36.nim::decodedLength"
    let confirmed = %*{
      "nodeReports": [{"nodeId": u, "status": "failed"}],
      "findingEvidence": {u: {"claimOutcome": "clDisproved",
        "counterExample": ["replay.verdict=rvAgree"]}},
      "display": {"units": [{"targetSymbol": u,
        "bugAttribution": "BUG_FOUND", "propositionVerdict": "DISPROVED"}]}}
    let a = unitAxes(confirmed, u)
    check a["proposition"].getStr() == "DISPROVED"
    check a["attribution"].getStr() == "grounds_confirmed"
    check a["reporting"].getStr() == "reportable"
    let promoted = %*{
      "nodeReports": [{"nodeId": u, "status": "not_verifiable"}],
      "findingEvidence": {u: {"claimOutcome": "clProved",
        "counterExample": []}},
      "display": {"units": [{"targetSymbol": u,
        "bugAttribution": "BUG_FOUND", "propositionVerdict": "UNKNOWN"}]}}
    let b = unitAxes(promoted, u)
    check b["proposition"].getStr() == "UNKNOWN"
    check b["reporting"].getStr() == "target_mismatch"

  test "replay mismatch does not confirm a counterexample":
    let u = "mod::a"
    let state = %*{
      "nodeReports": [{"nodeId": u, "status": "failed"}],
      "findingEvidence": {u: {"claimOutcome": "clDisproved",
        "counterExample": ["replay.verdict=rvDisagree"]}}}
    let axes = unitAxes(state, u)
    check axes["replay"].getStr() == "mismatch"
    check axes["proposition"].getStr() == "UNKNOWN"
    check axes["reporting"].getStr() == "target_mismatch"

