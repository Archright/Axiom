import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}

## semantic_environment.nim — WP4-j.2 Phase C+D + WP4-j.4 Evidence Ladder.
##
## Functions only (no side effects). Provides:
##   - deriveSemanticFactsFromIR: projection from IR to SemanticEnvironment
##   - deriveInstantiationFacts: witness → ladder SemanticFact (WP4-j.4)
##   - filterResolvableFacts: completeness + collision gate
##   - saveEvidenceArtifact / loadEvidenceArtifact: evidence IO
##
## v1 rule: name ambiguity only — relevance filtering is FURTHER EXTENDED
## to a scope-aware resolver in the next WP. P is accepted but unused.

import core/trusted/semantic_fact_types
import infrastructure/evidence_artifact_io
import core/trusted/axiom_ir_helpers
import core/trusted/axiom_ir
import core/trusted/binding_inventory
import core/crypto/hash_kernel
import std/algorithm
import std/strutils
import std/sets
import std/tables
import std/sequtils
import std/options

# collectLetNames / collectLoopVarNames are provided by axiom_ir_helpers
# (shared with external_ir_materializer — infrastructure layer).

# ---------------------------------------------------------------------------
# deriveSemanticFactsFromIR — projection from IR to SemanticEnvironment
# ---------------------------------------------------------------------------

func deriveFacts(e: IRExpr; path: string; env: var SemanticEnvironment) =
  ## Recursive walk: find isCompileTime=true irLet with irLit value.
  ## Non-literal compile-time bindings become boundary records.
  if e == nil: return
  case e.kind
  of irLet:
    if e.isCompileTime and e.letVal != nil and e.letVal.kind == irLit:
      let varType = if e.letVal.typ != nil: e.letVal.typ else: irTypeBitVec64()
      let proposition = IRExpr(
        kind: irBinOp, binOp: boEq,
        binLhs: IRExpr(kind: irVar, varName: e.letName, varType: varType, typ: varType),
        binRhs: IRExpr(kind: irLit, litVal: e.letVal.litVal,
                       litU64: e.letVal.litU64, typ: irTypeBitVec64()),
        typ: irTypeBool())
      env.facts.add(SemanticFact(
        id: e.letName & "@" & path,
        proposition: proposition,
        provenance: FactProvenance(
          origin: foCompileTimeBinding,
          occurrenceRef: path,
          sourceRef: "",
          bindingSymbol: e.letName,
          bindingKind: "let",
          boundVariable: e.letName,
          bindingValueDigest: sha256Hex(serializeIRExpr(e.letVal)))))
    elif e.isCompileTime:
      env.boundaryRecords.add(BoundaryRecord(
        symbol: e.letName, reason: "value-not-literal"))
    deriveFacts(e.letVal, path & "/letVal", env)
    deriveFacts(e.letBody, path & "/letBody", env)
  of irBinOp:
    deriveFacts(e.binLhs, path & "/binLhs", env)
    deriveFacts(e.binRhs, path & "/binRhs", env)
  of irUnaryOp:
    deriveFacts(e.unaryArg, path & "/unaryArg", env)
  of irIf:
    deriveFacts(e.ifCond, path & "/ifCond", env)
    deriveFacts(e.ifThen, path & "/ifThen", env)
    deriveFacts(e.ifElse, path & "/ifElse", env)
  of irCase:
    deriveFacts(e.caseScrutinee, path & "/caseScrutinee", env)
    for i, br in e.caseBranches:
      deriveFacts(br.body, path & "/caseBranch[" & $i & "]", env)
    if e.caseDefault != nil:
      deriveFacts(e.caseDefault, path & "/caseDefault", env)
  of irCall:
    for i, a in e.callArgs:
      deriveFacts(a, path & "/callArg[" & $i & "]", env)
  of irRecCall:
    for i, a in e.recArgs:
      deriveFacts(a, path & "/recArg[" & $i & "]", env)
  of irLoop:
    for i, init in e.loopInits:
      deriveFacts(init, path & "/loopInit[" & $i & "]", env)
    deriveFacts(e.loopCond, path & "/loopCond", env)
    if e.loopStep != nil:
      deriveFacts(e.loopStep, path & "/loopStep", env)
    deriveFacts(e.loopBody, path & "/loopBody", env)
    for i, inv in e.loopInvariants:
      deriveFacts(inv, path & "/loopInvariant[" & $i & "]", env)
    if e.loopVariant != nil:
      deriveFacts(e.loopVariant, path & "/loopVariant", env)
  of irCast:
    deriveFacts(e.castExpr, path & "/castExpr", env)
  of irLit, irFloatLit, irVar, irStringLit:
    discard

func deriveSemanticFactsFromIR*(funcDef: IRFuncDef): SemanticEnvironment =
  ## Walk funcDef.body and extract compile-time literal bindings
  ## as SemanticFact entries. Facts with non-literal values are
  ## recorded as boundary records. Returns empty environment if
  ## no compile-time bindings exist.
  deriveFacts(funcDef.body, "body", result)

# ---------------------------------------------------------------------------
# WP4-j.4 — deriveInstantiationFacts: witness → ladder SemanticFact
# ---------------------------------------------------------------------------
# Projection rule: witness consumes the InstantiationWitness (not the AST).
# Emission rule: a SemanticFact is emitted only when its VALUE was observed.
# Neither the witness nor the IR carries the target's type widths — `IRType`'s
# `irtBitVec64` is a fixed 64-bit machine integer with no width field — so a
# `sizeof(T) * 8` binding yields the shape and nothing else.

type
  CompileTimeLiteralBinding = object
    letName: string
    litVal: int64
    litU64: uint64

func collectCompileTimeLiteralBindings(e: IRExpr;
    bindings: var seq[CompileTimeLiteralBinding]) =
  if e == nil: return
  case e.kind
  of irLet:
    if e.isCompileTime and e.letVal != nil and e.letVal.kind == irLit:
      bindings.add(CompileTimeLiteralBinding(letName: e.letName,
        litVal: e.letVal.litVal, litU64: e.letVal.litU64))
    collectCompileTimeLiteralBindings(e.letVal, bindings)
    collectCompileTimeLiteralBindings(e.letBody, bindings)
  of irBinOp:
    collectCompileTimeLiteralBindings(e.binLhs, bindings)
    collectCompileTimeLiteralBindings(e.binRhs, bindings)
  of irUnaryOp:
    collectCompileTimeLiteralBindings(e.unaryArg, bindings)
  of irIf:
    collectCompileTimeLiteralBindings(e.ifCond, bindings)
    collectCompileTimeLiteralBindings(e.ifThen, bindings)
    collectCompileTimeLiteralBindings(e.ifElse, bindings)
  of irCase:
    collectCompileTimeLiteralBindings(e.caseScrutinee, bindings)
    for br in e.caseBranches:
      collectCompileTimeLiteralBindings(br.body, bindings)
    collectCompileTimeLiteralBindings(e.caseDefault, bindings)
  of irCall:
    for a in e.callArgs:
      collectCompileTimeLiteralBindings(a, bindings)
  of irRecCall:
    for a in e.recArgs:
      collectCompileTimeLiteralBindings(a, bindings)
  of irLoop:
    for init in e.loopInits:
      collectCompileTimeLiteralBindings(init, bindings)
    collectCompileTimeLiteralBindings(e.loopCond, bindings)
    collectCompileTimeLiteralBindings(e.loopStep, bindings)
    collectCompileTimeLiteralBindings(e.loopBody, bindings)
    for inv in e.loopInvariants:
      collectCompileTimeLiteralBindings(inv, bindings)
    collectCompileTimeLiteralBindings(e.loopVariant, bindings)
  of irCast:
    collectCompileTimeLiteralBindings(e.castExpr, bindings)
  of irLit, irFloatLit, irVar, irStringLit:
    discard

func deriveInstantiationFacts*(witness: InstantiationWitness;
    funcDef: IRFuncDef;
    sourceInventory: Option[BindingInventory] = none(BindingInventory)): seq[SemanticFact] =
  if witness.positionalRelation.len == 0:
    return @[]
  if witness.calleeSymbol.len == 0 or witness.calleeSymbol != funcDef.name:
    return @[]
  if witness.actualArgs.len != witness.positionalRelation.len:
    return @[]
  if witness.formalNames.len != witness.formalTypedesc.len:
    return @[]
  for formalIdx in witness.positionalRelation:
    if formalIdx < 0 or formalIdx >= witness.formalNames.len:
      return @[]
  var typedescMatched = witness.concreteTypeArgument.len == 0
  for formalIdx, isTypedesc in witness.formalTypedesc:
    if not isTypedesc: continue
    var actualIdx = -1
    for i, mapped in witness.positionalRelation:
      if mapped == formalIdx:
        actualIdx = i
        break
    if actualIdx < 0 or actualIdx >= witness.actualArgs.len:
      return @[]
    if witness.concreteTypeArgument.len == 0 or
        witness.actualArgs[actualIdx] != witness.concreteTypeArgument:
      return @[]
    typedescMatched = true
  if not typedescMatched:
    return @[]

  if sourceInventory.isSome:
    let observedInventory = sourceInventory.get
    var callObserved = false
    for observed in observedInventory.instantiationWitnesses:
      if observed.occurrenceRef == witness.occurrenceRef and
          observed.modulePath == witness.modulePath and
          observed.callSite == witness.callSite and
          observed.calleeSymbol == witness.calleeSymbol and
          observed.actualArgs == witness.actualArgs and
          observed.formalNames == witness.formalNames and
          observed.formalTypedesc == witness.formalTypedesc and
          observed.positionalRelation == witness.positionalRelation and
          observed.concreteTypeArgument == witness.concreteTypeArgument:
        callObserved = true
        break
    if not callObserved:
      return @[]

  var bindings: seq[CompileTimeLiteralBinding]
  collectCompileTimeLiteralBindings(funcDef.body, bindings)
  if bindings.len == 0:
    return @[]

  for observedBinding in bindings:
    var bindingKind = "let"
    var sourceLine = 0
    var sourceColumn = 0
    if sourceInventory.isSome:
      var matches: seq[BindingWitness]
      for bw in sourceInventory.get.witnesses:
        if not bw.opaque and bw.name == observedBinding.letName:
          matches.add(bw)
      if matches.len != 1:
        continue
      let bw = matches[0]
      if bw.bindingKind notin ["let", "const"]:
        continue
      if not bw.literalObserved:
        continue
      if bw.literalVal != observedBinding.litVal or
          bw.literalU64 != observedBinding.litU64:
        continue
      bindingKind = bw.bindingKind
      sourceLine = bw.lineHint
      sourceColumn = bw.columnHint
    let letName = observedBinding.letName
    let path = "instantiation/" & witness.calleeSymbol
    let boundLit = if observedBinding.litU64 != 0'u64:
                     irLitU64(observedBinding.litU64)
                   else:
                     IRExpr(kind: irLit, litVal: observedBinding.litVal,
                           typ: irTypeBitVec64())
    result.add(SemanticFact(
      id: letName & "@" & path,
      proposition: IRExpr(
        kind: irBinOp, binOp: boEq,
        binLhs: IRExpr(kind: irVar, varName: letName,
                       varType: irTypeBitVec64(), typ: irTypeBitVec64()),
        binRhs: boundLit,
        typ: irTypeBool()),
      provenance: FactProvenance(
        origin: foTemplateInstantiation,
        occurrenceRef: witness.occurrenceRef,
        sourceRef: witness.callSite,
        bindingSymbol: letName,
        bindingKind: bindingKind,
        boundVariable: letName,
        bindingValueDigest: sha256Hex(serializeIRExpr(boundLit)),
        sourceLine: sourceLine,
        sourceColumn: sourceColumn)))

# ---------------------------------------------------------------------------
# filterResolvableFacts — completeness + collision gate
# ---------------------------------------------------------------------------

func filterResolvableFacts*(completeness: CompletenessEvidence, funcDef: IRFuncDef,
                             P: IRExpr, E_all: SemanticEnvironment,
                             sourceInventory: Option[BindingInventory] = none(BindingInventory)): SemanticEnvironment =
  ## Gate (v1): name-mismatch only — relevance filtering is deferred.
  ## P is accepted as a parameter for future scope-aware resolver use;
  ## v1 does not reference P in any filtering logic.

  # ── Gate 1: completeness evidence ──────────────────────────
  if not (completeness.translationLossFree and completeness.bindingUniverseComplete):
    result.boundaryRecords.add(BoundaryRecord(
      symbol: "", reason: "completeness unproven"))
    for br in E_all.boundaryRecords:
      result.boundaryRecords.add(br)
    return result  # reject ALL facts — empty environment

  # ── Gate 2: collision universe — per-name ambiguity ────────
  let letNames = collectLetNames(funcDef.body)
  let paramNames = funcDef.params.mapIt(it.name)
  let loopVarNames = collectLoopVarNames(funcDef)

  var nameCount: Table[string, int]
  for n in letNames:       nameCount[n] = nameCount.getOrDefault(n) + 1
  for n in paramNames:     nameCount[n] = nameCount.getOrDefault(n) + 1
  for n in loopVarNames:   nameCount[n] = nameCount.getOrDefault(n) + 1

  # Track which names have already been flagged as ambiguous.
  var ambiguousFlagged: HashSet[string]

  var conflictNames: seq[string]
  var valueByName = initTable[string, (int64, uint64)]()
  for fact in E_all.facts:
    if fact.proposition != nil and fact.proposition.kind == irBinOp and
        fact.proposition.binOp == boEq and fact.proposition.binLhs != nil and
        fact.proposition.binLhs.kind == irVar and fact.proposition.binRhs != nil and
        fact.proposition.binRhs.kind == irLit:
      let name = fact.proposition.binLhs.varName
      let value = (fact.proposition.binRhs.litVal, fact.proposition.binRhs.litU64)
      if valueByName.hasKey(name):
        if valueByName.getOrDefault(name) != value and name notin conflictNames:
          conflictNames.add(name)
      else:
        valueByName[name] = value
  for name in conflictNames:
    result.boundaryRecords.add(BoundaryRecord(
      symbol: name, reason: "conflicting-values"))

  var reportedFailures = initHashSet[string]()

  # Filter: keep facts whose name has count < 2 in the collision universe.
  for fact in E_all.facts:
    if fact.proposition == nil or fact.proposition.kind != irBinOp or
        fact.proposition.binOp != boEq or fact.proposition.binLhs == nil:
      continue
    let lhs = fact.proposition.binLhs
    if lhs.kind != irVar:
      continue
    let name = lhs.varName
    if name in conflictNames:
      continue
    let cnt = nameCount.getOrDefault(name)
    if cnt < 2:
      var outFact = fact
      var keep = true
      if sourceInventory.isSome:
        let inv = sourceInventory.get
        var binderMatches: seq[BindingWitness]
        for bw in inv.witnesses:
          if not bw.opaque and bw.name == name:
            binderMatches.add(bw)
        if binderMatches.len == 0:
          keep = false
          let key = "source-binder-missing\x00" & name
          if not reportedFailures.contains(key):
            reportedFailures.incl(key)
            result.boundaryRecords.add(BoundaryRecord(
              symbol: name, reason: "source-binder-missing"))
        elif binderMatches.len > 1:
          keep = false
          let key = "source-binder-ambiguous\x00" & name
          if not reportedFailures.contains(key):
            reportedFailures.incl(key)
            result.boundaryRecords.add(BoundaryRecord(
              symbol: name, reason: "source-binder-ambiguous"))
        else:
          let bw = binderMatches[0]
          if bw.bindingKind notin ["let", "const"]:
            keep = false
            let key = "source-binder-kind-mismatch\x00" & name
            if not reportedFailures.contains(key):
              reportedFailures.incl(key)
              result.boundaryRecords.add(BoundaryRecord(
                symbol: name, reason: "source-binder-kind-mismatch"))
          elif not bw.literalObserved:
            keep = false
            let key = "source-binder-value-unobserved\x00" & name
            if not reportedFailures.contains(key):
              reportedFailures.incl(key)
              result.boundaryRecords.add(BoundaryRecord(
                symbol: name, reason: "source-binder-value-unobserved"))
          elif fact.proposition.binRhs == nil or
              fact.proposition.binRhs.kind != irLit or
              bw.literalVal != fact.proposition.binRhs.litVal or
              bw.literalU64 != fact.proposition.binRhs.litU64:
            keep = false
            let key = "source-binder-value-mismatch\x00" & name
            if not reportedFailures.contains(key):
              reportedFailures.incl(key)
              result.boundaryRecords.add(BoundaryRecord(
                symbol: name, reason: "source-binder-value-mismatch"))
          else:
            if fact.provenance.origin == foTemplateInstantiation:
              var callObserved = false
              for iw in inv.instantiationWitnesses:
                if iw.occurrenceRef == fact.provenance.occurrenceRef and
                    iw.calleeSymbol == funcDef.name and
                    iw.callSite == fact.provenance.sourceRef:
                  callObserved = true
                  break
              if not callObserved:
                keep = false
                let key = "witness-call-unobserved\x00" & name
                if not reportedFailures.contains(key):
                  reportedFailures.incl(key)
                  result.boundaryRecords.add(BoundaryRecord(
                    symbol: name, reason: "witness-call-unobserved"))
            if keep:
              outFact.provenance.bindingSymbol = bw.name
              outFact.provenance.bindingKind = bw.bindingKind
              outFact.provenance.boundVariable = name
              outFact.provenance.sourceLine = bw.lineHint
              outFact.provenance.sourceColumn = bw.columnHint
              if outFact.provenance.bindingValueDigest.len == 0:
                outFact.provenance.bindingValueDigest =
                  sha256Hex(serializeIRExpr(fact.proposition.binRhs))
      if keep:
        result.facts.add(outFact)
    elif cnt >= 2 and not ambiguousFlagged.contains(name):
      ambiguousFlagged.incl(name)
      result.boundaryRecords.add(BoundaryRecord(
        symbol: name, reason: "ambiguous-name"))

  # ── (3) Sort by name ───────────────────────────────────────
  result.facts.sort(proc(a, b: SemanticFact): int =
    result = cmp(a.proposition.binLhs.varName, b.proposition.binLhs.varName)
    if result == 0:
      result = cmp(a.id, b.id)
    if result == 0:
      result = cmp(a.provenance.occurrenceRef, b.provenance.occurrenceRef))

  # Preserve original boundary records from E_all
  for br in E_all.boundaryRecords:
    result.boundaryRecords.add(br)

# ---------------------------------------------------------------------------
# Re-export evidence artifact IO (convenience — same module surface)
# ---------------------------------------------------------------------------

export evidence_artifact_io

{.pop.}
