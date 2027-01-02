import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}

# experiment-only: not canonical execution path, not production API

## External IR Materializer — produce IR entries for symbols that live
## outside the Axiom kernel (subject under test) but are not registered
## in the runtime axiom registry.  This module is used exclusively by the
## external proof candidate pipeline (WP4-a) and is not part of the
## canonical execution path.

import std/options
import std/strutils
import std/json
import std/tables
import std/sequtils
import core/parser_utils
import compiler/[ast, idents]
import core/trusted/pnode_to_canon
import core/trusted/ast_to_ir
import shared/canonical_ast
import core/trusted/axiom_ir
import core/trusted/axiom_pragmas
import core/trusted/binding_inventory
import core/trusted/semantic_fact_types
import core/trusted/completeness_binding
import core/crypto/hash_kernel
import core/utils/canonical_projection
import infrastructure/evidence_artifact_io
import core/deterministic_cas_key
import verification/obligation/canonical_verification
import verification/obligation/lean_kernel_boundary
import verification/obligation/toolchain_capture

const LossFreeContradictionReason =
  "loss-free IR contains a bin-op sentinel with no denotation " &
  "(boUnsupported/boShl/boShr); translation evidence and body disagree"

# ---------------------------------------------------------------------------
# SubjectSymbolRef — minimal lookup identity
# ---------------------------------------------------------------------------

type
  SubjectSymbolRef* = object
    relativeModulePath*: string  ## Path to the source file (relative to project root)
    functionName*: string        ## Name of the function/proc to materialize
  ## MINIMAL lookup identity — NOT guaranteed unique.  When the same
  ## function name appears in multiple overloads within the same module,
  ## the result is moAmbiguousOverload (fail-closed; first-match is
  ## explicitly NOT adopted as product semantics).

  MaterializationOutcome* = enum
    moMaterialized     ## Successfully produced a synthesized entry
    moNotFound         ## No matching function definition found in source
    moAmbiguousOverload ## Multiple definitions with the same name found
    moParseFailure     ## Source could not be read or parsed
    moUnsupportedDeclKind ## The declaration WAS found, but its kind has no
                           ## IR translation.  Deliberately distinct from
                           ## moNotFound: a subject symbol that exists must
                           ## never be reported as absent.
                           ## `ExternalIrEntry.unsupportedReason` carries the
                           ## explanation.

  ExternalIrEntry* = object
    entry*: RuntimeAxiomEntry
    funcDef*: IRFuncDef
    unsupportedReason*: string ## Populated only on moUnsupportedDeclKind;
                               ## empty on every other outcome.
    parseBound*: SubjectParseBoundComponents = SubjectParseBoundComponents()
      ## §2.1a parse-bound components carried with the entry. A synthesized
      ## relational composite is populated at its synthesis site (main
      ## thread) with the two ORIGINAL symbols' EA legs; the selection
      ## boundary re-measures only entries that arrive empty.
    carrierRole*: string = ""
      ## Differential role of this candidate's carrier as classified by the
      ## census record that produced it: "crControl" = the observational
      ## control carrier (solver-level injection guard, never a claim
      ## obligation). Empty = claim carrier.
    controlOf*: string = ""
      ## The examined unit key (`module::examined`) this candidate's control
      ## observes; empty = none. Filled by the synthesizer so the engine can
      ## record the differential outcome without re-deriving the lane.

# ---------------------------------------------------------------------------
# Declaration-kind taxonomy
#
# SSOT is `ProcDefKinds` in src/core/parsers/pnode_nav.nim.  It is INLINED
# here rather than imported: `core/parsers/` is an encapsulated InternalPath
# (src/gate/gate_consts.nim) and the `src/infrastructure/` exemption list
# covers only core/contracts/, core/topology/ and core/trusted/ — so importing
# it would be an import-encapsulation violation.
#
# SYNC POINT (nimtry manifest slice S2, V4 registry inversion): the per-kind
# name extraction and the per-tag spec application are dispatch REGISTRIES
# (`headNameExtractors` / `specTagHandlers`, populated via `register` at
# module init) — a new head shape or spec tag is added by registering a
# handler, not by editing the traversal/extraction logic.  Keep the two
# taxonomies in sync through these registries.
# ---------------------------------------------------------------------------

const
  DiscoverableDefKinds*: set[TNodeKind] =
    {nkProcDef, nkFuncDef, nkMethodDef, nkIteratorDef,
     nkConverterDef, nkMacroDef, nkTemplateDef}
    ## Declaration kinds this module can SEE in the subject.

  IrTranslatableDefKinds*: set[TNodeKind] = {nkProcDef, nkFuncDef}
    ## Subset of `DiscoverableDefKinds` that `pnodeToCanon` / `axiomBodyCanon`
    ## can translate.  The remaining kinds are discovered and reported as
    ## moUnsupportedDeclKind — never dropped, never treated as absent.

  DefKindOrder: array[7, TNodeKind] =
    [nkProcDef, nkFuncDef, nkMethodDef, nkIteratorDef,
     nkConverterDef, nkMacroDef, nkTemplateDef]
    ## Canonical ordering of `DiscoverableDefKinds`, so the reason string does
    ## not depend on AST traversal order.

# ---------------------------------------------------------------------------
# Explicit axiom-spec payload (PNode side)
#
# The `{.axiom: [pre: (…), post: (…), smt: "…", lean: "…"].}` pragma is the
# product's declared explicit-spec channel. The kernel lane ingests it at
# compile time (axiom_pragmas_macros.extractAxiomSpec/applyAxiomSpec); the
# external lane reads the same pragma off the raw PNode here. Unknown pragmas
# are inert at parse time, so a subject that never imports core/axiom_pragmas
# still carries the spec as syntax.
# ---------------------------------------------------------------------------

type
  ExternalAxiomSpec* = object
    ## Raw explicit-spec payload extracted from a routine's `axiom` pragma.
    pre*, post*: seq[PNode]  ## Spec expression PNodes, paren-unwrapped
    smt*, lean*: string      ## Verifier hint strings, when present
    present*: bool           ## An `axiom: […]` pragma list was found

func unwrapParenP(n: PNode): PNode =
  result = n
  while not result.isNil and result.kind in {nkPar, nkStmtListExpr} and result.len == 1:
    result = result[0]

# ---------------------------------------------------------------------------
# Dispatch registries (OCP inversion — nimtry manifest slice S2, V4)
#
# Per-kind name extraction and per-tag spec application are registry
# strategies instead of hard-coded `case` chains: a new declaration-head
# shape or a new axiom-spec tag extends this module by `register`ing a
# handler (see the taxonomy SYNC POINT above).  Both tables are populated
# once at module init and are read-only afterwards; registry iteration order
# is never relied upon (the unsupported-kind reason string is emitted in
# `DefKindOrder`, never in registry order).
# ---------------------------------------------------------------------------

type
  DefHeadNameExtract* = proc(head: PNode): string {.noSideEffect, raises: [].}
    ## Extracts the declared name text from a routine-definition head node.
    ## (`func` type syntax is rejected by the compiler in type descriptions —
    ## `proc` + `{.noSideEffect.}` is its exact spelling.)
  AxiomSpecTagApply* = proc(argValue: PNode; spec: var ExternalAxiomSpec) {.
      noSideEffect, raises: [].}
    ## Applies one `axiom: [tag: value]` bracket entry to the accumulating
    ## spec.

var headNameExtractors = initTable[TNodeKind, DefHeadNameExtract]()
  ## Definition-head node kind → name extractor (read-only after module init).

var specTagHandlers = initTable[string, AxiomSpecTagApply]()
  ## Axiom-spec bracket tag → value applier (read-only after module init).

template register*(kind: TNodeKind; extractor: DefHeadNameExtract) =
  ## Bind the name extractor for one definition-head node kind into the
  ## dispatch registry.  OCP seam (nimtry manifest slice S2, V4): a new head
  ## shape extends this module by one registration, not by editing the
  ## traversal logic.  A template, not a proc: registration is an init-time
  ## imperative bind of the module's composition root, not a runtime function.
  headNameExtractors[kind] = extractor

template register*(tag: string; apply: AxiomSpecTagApply) =
  ## Bind the value applier for one axiom-spec bracket tag into the dispatch
  ## registry.  OCP seam; same template rationale as the kind overload.
  specTagHandlers[tag] = apply

func extractIdentHeadName(head: PNode): string {.raises: [].} =
  head.ident.s

func extractSymHeadName(head: PNode): string {.raises: [].} =
  head.sym.name.s

func extractPostfixHeadName(head: PNode): string {.raises: [].} =
  ## `name*` postfix form: the declared identifier is child 1; any other
  ## shape yields "" (no name → no match), exactly like the former `else`.
  if head.len > 1 and not head[1].isNil and head[1].kind == nkIdent:
    head[1].ident.s
  else: ""

func applySmtTag(argValue: PNode; spec: var ExternalAxiomSpec) {.raises: [].} =
  if not argValue.isNil and argValue.kind == nkStrLit:
    spec.smt = argValue.strVal

func applyLeanTag(argValue: PNode; spec: var ExternalAxiomSpec) {.raises: [].} =
  if not argValue.isNil and argValue.kind == nkStrLit:
    spec.lean = argValue.strVal

func applyPreTag(argValue: PNode; spec: var ExternalAxiomSpec) {.raises: [].} =
  if not argValue.isNil:
    spec.pre.add(unwrapParenP(argValue))

func applyPostTag(argValue: PNode; spec: var ExternalAxiomSpec) {.raises: [].} =
  if not argValue.isNil:
    spec.post.add(unwrapParenP(argValue))

register(nkIdent, extractIdentHeadName)
register(nkSym, extractSymHeadName)
register(nkPostfix, extractPostfixHeadName)
register("smt", applySmtTag)
register("lean", applyLeanTag)
register("pre", applyPreTag)
register("post", applyPostTag)

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

func declKindReason*(matches: seq[PNode]): string =
  ## Render the fail-closed reason for declarations that are visible but not
  ## IR-translatable.  Empty string when every match is IR-translatable.
  ## Pure and deterministic: kinds are emitted in `DefKindOrder`, never in
  ## traversal order.
  var listed: seq[string] = @[]
  for k in DefKindOrder:
    if k in IrTranslatableDefKinds: continue
    if matches.anyIt(it.kind == k):
      listed.add($k)
  if listed.len == 0: return ""
  "declaration kind(s) " & listed.join(",") &
    " have no IR translation; this module translates only " &
    $IrTranslatableDefKinds

func findAllFuncDefsP*(root: PNode; procName: string;
    extractors: Table[TNodeKind, DefHeadNameExtract]): seq[PNode] =
  ## Collect all declarations matching `procName` via explicit-stack traversal.
  ## Discovery spans every kind in `DiscoverableDefKinds` — templates, macros,
  ## iterators, converters and methods ARE returned.  Whether the caller can
  ## translate them is a separate question answered by
  ## `IrTranslatableDefKinds`; narrowing discovery would turn "exists but
  ## unsupported" into a silent moNotFound.  Returns an empty seq when no
  ## match is found.  The head-name registry is an explicit parameter: the
  ## caller (the I/O shell) injects the module's composition root, because a
  ## pure func cannot read module globals under strict effect checking.
  var stack: seq[PNode] = @[root]
  while stack.len > 0:
    let n = stack.pop()
    if n.isNil: continue
    if n.kind in {nkEmpty, nkIdent, nkSym, nkCharLit,
                  nkIntLit..nkInt64Lit, nkUIntLit..nkUInt64Lit,
                  nkFloatLit..nkFloat128Lit, nkStrLit, nkRStrLit,
                  nkTripleStrLit, nkNilLit}:
      continue
    if n.kind in DiscoverableDefKinds and n.len > 0:
      var nameText = ""
      let head = n[0]
      if not head.isNil:
        let extract = extractors.getOrDefault(head.kind)
        if not extract.isNil:
          nameText = extract(head)
      if nameText == procName:
        result.add(n)
    for i in 0 ..< n.len:
      if not n[i].isNil and n.kind notin {nkEmpty, nkIdent, nkSym, nkCharLit,
          nkIntLit..nkInt64Lit, nkUIntLit..nkUInt64Lit,
          nkFloatLit..nkFloat128Lit, nkStrLit, nkRStrLit, nkTripleStrLit, nkNilLit}:
        stack.add(n[i])

# ---------------------------------------------------------------------------
# Explicit axiom-spec extraction (PNode side) — registry dispatch
# ---------------------------------------------------------------------------

func extractAxiomSpecP*(def: PNode;
    handlers: Table[string, AxiomSpecTagApply]): ExternalAxiomSpec {.raises: [].} =
  ## PNode mirror of axiom_pragmas_macros.extractAxiomSpec: scan the routine's
  ## pragma child (index 4, same slot the macro-side `node.pragma` accessor
  ## reads) for `axiom: [pre: …, post: …, smt: …, lean: …]`. Non-`axiom`
  ## pragmas and non-bracket payloads are ignored — extraction never fails,
  ## it just finds nothing.  Bracket tags dispatch through the `handlers`
  ## registry (injected by the caller; see `findAllFuncDefsP`) instead of a
  ## hard-coded `case`; an unregistered tag is inert, exactly like the former
  ## `else` branch.
  if def.isNil or def.kind notin DiscoverableDefKinds or def.len < 5:
    return
  let pragma = def[4]
  if pragma.isNil or pragma.kind != nkPragma:
    return
  for child in pragma:
    if child.isNil or child.kind != nkExprColonExpr or child.len < 2:
      continue
    let tag = child[0]
    if tag.isNil or tag.kind != nkIdent or tag.ident.s != "axiom":
      continue
    let args = child[1]
    if args.isNil or args.kind != nkBracket:
      continue
    result.present = true
    for arg in args:
      if arg.isNil or arg.kind notin {nkExprColonExpr, nkCall} or arg.len < 2:
        continue
      let nameNode = arg[0]
      let name = if not nameNode.isNil and nameNode.kind == nkIdent:
                   nameNode.ident.s
                 else: ""
      let apply = handlers.getOrDefault(name)
      if not apply.isNil:
        apply(arg[1], result)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func irBindingNames*(funcDef: IRFuncDef): seq[string] {.raises: [].} =
  ## Every name the translated IR binds — let-bindings, parameters and loop
  ## variables — as one flat list, so the translated and observed binding
  ## universes are compared as multisets rather than per source category.
  ## Exported for the kernel completeness measurement (Phase 1A): the runner's
  ## `measuredKernelCompletenessEvidence` compares THIS list against the
  ## independently observed source inventory through `correspondenceHolds`.
  result = collectLetNames(funcDef.body)
  for param in funcDef.params:
    result.add param.name
  for name in collectLoopVarNames(funcDef):
    result.add name

func bindingMultiset(names: seq[string]): Table[string, int] {.raises: [].} =
  ## Occurrence count per name. Repetition is counted, not deduplicated: a name
  ## bound twice in one scope and once in the other is a real disagreement.
  for name in names:
    result[name] = result.getOrDefault(name) + 1

func isTranslatorIntroducedBinding(name: string): bool {.raises: [].} =
  ## True for binding names the translator introduces that no Nim source
  ## identifier can spell: the certified effect-statement fresh temps
  ## "__ax_effect@<index>" (ast_to_ir.effectTempName). '@' is not a valid
  ## identifier character in Nim, so a source binding can never carry this
  ## prefix and the independent source inventory can never contain one. Such
  ## names are excluded from the binding correspondence instead of being
  ## reported as missing source bindings.
  name.startsWith("__ax_effect@")

func correspondenceHolds*(irNames: seq[string]; inventory: BindingInventory): bool {.
    raises: [].} =
  ## True iff the IR's binding-name multiset and the inventory's non-opaque
  ## witness-name multiset agree in both directions. A name carried on only one
  ## side means the translation and the raw AST disagree about the binding
  ## universe, which is fail-closed evidence that the translation is incomplete.
  ## Exported for the kernel completeness measurement (Phase 1A) — the kernel
  ## path reuses the SAME comparison, never a re-implemented one.
  let irCount = bindingMultiset(irNames)
  let invCount = bindingMultiset(inventory.witnesses.filterIt(
    not it.opaque and it.name.len > 0).mapIt(it.name))
  for name, cnt in invCount.pairs:
    if irCount.getOrDefault(name) != cnt:
      return false
  for name, cnt in irCount.pairs:
    if invCount.getOrDefault(name) != cnt:
      return false
  true

# ---------------------------------------------------------------------------
# Phase 1A — strict CompletenessBinding producer capture + kernel inventory
# ---------------------------------------------------------------------------

type CompletenessCaptureIdentity* = object
  ## The measured identity inputs a strict CompletenessBinding producer
  ## records at capture time. `sourceIdentity` "" (or `moduleSha256` "") marks
  ## an UNMEASURABLE capture — the dual-write refuses it, never fabricates a
  ## downgraded identity.
  sourceIdentity*: string   ## composeCompletenessSourceIdentity over git ref
                            ## + tree merkle + module sha ("" = unmeasurable)
  moduleSha256*: string     ## raw sha256 of the subject module bytes

proc measureCompletenessSourceCapture*(subjectRepoRoot, moduleRelPath,
    moduleSource: string; contentCarried: bool = true): CompletenessCaptureIdentity {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Producer-side capture of the strict binding identity inputs. The
  ## subject root is resolved under the SAME rule the strict-first reader
  ## applies (`resolveSubjectRepoRoot` with the caller's contentCarried
  ## flag: a content-carried subject binds ONLY to a threaded root — never
  ## the process CWD; a path-resolved subject falls back to the CWD git
  ## root), so a producer capture and the reader recomputation agree
  ## whenever they observe the same subject tree. Unmeasurable components
  ## (no threaded root, no git identity, unreadable import closure) leave
  ## `sourceIdentity` "" — the dual-write refuses, and the producer
  ## degrades to the legacy-only generation instead of a forged identity.
  let moduleSha = if moduleSource.len > 0: sha256Hex(moduleSource) else: ""
  if moduleSha.len == 0:
    return CompletenessCaptureIdentity()
  let root = resolveSubjectRepoRoot(subjectRepoRoot, moduleRelPath, contentCarried)
  if root.len == 0:
    return CompletenessCaptureIdentity(moduleSha256: moduleSha)
  let gitRef = measureSubjectGitRef(root)
  let treeMerkle = measureSubjectTreeMerkleRoot(root, moduleRelPath, moduleSource)
  if gitRef.len == 0 or treeMerkle.len == 0:
    return CompletenessCaptureIdentity(moduleSha256: moduleSha)
  CompletenessCaptureIdentity(
    sourceIdentity: composeCompletenessSourceIdentity(gitRef, treeMerkle, moduleSha),
    moduleSha256: moduleSha)

proc saveCompletenessEvidenceDual*(evidenceKey: string; funcDef: IRFuncDef;
    capture: CompletenessCaptureIdentity; payload: CompletenessEvidence): bool {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The single dual-write entry point every strict-generation producer uses:
  ## the caller keeps its legacy `saveEvidenceArtifact(key, payload)` write
  ## untouched, and this persists the authenticated strict sibling —
  ## `irDigest` = the SAME flavor-③ anchor the legacy artifact is keyed by,
  ## `irDigestCanonical` = flavor-② `computeIrDigest(funcDef)` of the funcDef
  ## the payload describes, source identity / module sha from the measured
  ## capture, toolchain fingerprint from the shared bundle measurement
  ## (`measureCanonicalCaptureToolchainFingerprint` — the receipt/CLE
  ## composition, never a forked formula), `semanticProfileId` =
  ## SemanticProfileV1Hash. False on any unmeasured component (fail-closed —
  ## an identity-less binding is never persisted).
  ##
  ## The generation tag is written FIRST: even when measurement fails, the
  ## reader must not silently fall back to the legacy artifact for this anchor
  ## (a new-generation record that cannot produce a strict binding is
  ## UNKNOWN, never legacy-admitted).
  discard markStrictGeneration(evidenceKey)
  if capture.sourceIdentity.len == 0 or capture.moduleSha256.len == 0:
    return false
  saveStrictCompletenessBinding(evidenceKey, computeIrDigest(funcDef),
    capture.sourceIdentity, capture.moduleSha256,
    measureCanonicalCaptureToolchainFingerprint(), payload)

proc measureSourceBindingInventory*(moduleSource, funcName,
    modulePath: string): Option[BindingInventory] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Independent source-side binding observation for the KERNEL completeness
  ## measurement (Phase 1A): parse the module and observe `funcName`'s
  ## definition with the SAME trusted observer and template-instantiation
  ## walk the external materializer uses (binding_inventory.nim lock 21 —
  ## never the translator's traversal). `none` = unmeasurable (empty source,
  ## nil parse, absent or ambiguous definition) — the caller fails
  ## `bindingUniverseComplete` closed, never fabricates a correspondence.
  ## NOT gcsafe (parseStringAST holds process globals): main-thread callers
  ## only — the selection boundary, like measureParseBoundComponents.
  if moduleSource.len == 0 or funcName.len == 0:
    return none(BindingInventory)
  let ast = parseStringAST(moduleSource)
  if ast.isNil:
    return none(BindingInventory)
  let matches = findAllFuncDefsP(ast, funcName, headNameExtractors)
  if matches.len != 1:
    return none(BindingInventory)
  var inv = inventoryFromPNode(matches[0], funcName)
  observeInstantiations(ast, modulePath, inv)
  some(inv)

proc synthesizeExternalEntry*(symRef: SubjectSymbolRef; funcDef: IRFuncDef;
                              sourceContent: string = ""): RuntimeAxiomEntry =
  ## Produce a RuntimeAxiomEntry for an external subject symbol.
  ##
  ## Field annotations:
  ## - registry fact: name, sourcePath, origin = soExternalSubject
  ## - IR-derived fact: bmcSkippable = isBmcSkippable(funcDef)
  ## - policy assertion: effectKind = Pure — NOT a semantic fact.  The
  ##   external proof pipeline only handles pure candidates, so this is
  ##   a conservative policy value until effect analysis lands.
  ## - isKernel = false — asserts no kernel-scope membership; passing
  ##   path is the origin branch.
  ## - sourceContent: bytes the caller already holds.  This proc adds no
  ##   I/O of its own; an empty value means "caller carried nothing".
  result.name = symRef.functionName
  result.irSerialized = serializeIRFuncDef(funcDef)
  result.smtSource = ""
  result.leanSource = ""
  result.sourcePath = symRef.relativeModulePath
  result.isKernel = false
  result.irHash = ""
  result.effectKind = Pure
  result.bmcSkippable = isBmcSkippable(funcDef)
  result.origin = soExternalSubject
  result.expectedObligation = false
  result.sourceContent = sourceContent

type
  MaterializationCore = object
    ## Pure pipeline result - everything the I/O shell needs in order to
    ## persist artifacts and return. `evidence`, `irDigest` and `witnesses`
    ## are meaningful only on `moMaterialized`. On an admission refusal,
    ## `entry` may carry diagnostic IR for census classification; it is never
    ## eligible for proof. Other non-materialized outcomes use the default.
    outcome: MaterializationOutcome
    entry: ExternalIrEntry
    evidence: CompletenessEvidence
    irDigest: string
    witnesses: seq[InstantiationWitness]

func ingestExplicitSpec(irFuncDef: var IRFuncDef; spec: ExternalAxiomSpec): bool {.raises: [].} =
  ## Convert the declared pre/post expressions through the same
  ## CanonNode→IRExpr translator as the body.  Returns the translator's lossy
  ## verdict: true means the spec has no IR translation — the caller must
  ## fail closed (existing-but-untranslatable), never continue with a
  ## silently spec-less candidate (a dropped spec would verify the body
  ## against an invented contract instead of the declared one).
  var specCtx = initIrContext(irFuncDef.name, irFuncDef.params)
  for p in spec.pre:
    irFuncDef.preConditions.add(convertExprCanon(pnodeToCanon(p), specCtx))
  for p in spec.post:
    irFuncDef.postConditions.add(convertExprCanon(pnodeToCanon(p), specCtx))
  specCtx.lossySeen

func containsUnsupportedBinOp(e: IRExpr): bool =
  ## Recursive observation: a sentinel bin-op (`boUnsupported`/`boShl`/`boShr`)
  ## has no denotation, so its presence contradicts a loss-free claim.
  if e.isNil: return false
  case e.kind
  of irLit, irFloatLit, irVar, irStringLit:
    false
  of irLet:
    containsUnsupportedBinOp(e.letVal) or containsUnsupportedBinOp(e.letBody)
  of irIf:
    containsUnsupportedBinOp(e.ifCond) or containsUnsupportedBinOp(e.ifThen) or
      containsUnsupportedBinOp(e.ifElse)
  of irCase:
    if containsUnsupportedBinOp(e.caseScrutinee): return true
    for br in e.caseBranches:
      if containsUnsupportedBinOp(br.body): return true
    containsUnsupportedBinOp(e.caseDefault)
  of irCall:
    for a in e.callArgs:
      if containsUnsupportedBinOp(a): return true
    false
  of irBinOp:
    e.binOp in {boUnsupported, boShl, boShr} or
      containsUnsupportedBinOp(e.binLhs) or containsUnsupportedBinOp(e.binRhs)
  of irUnaryOp:
    containsUnsupportedBinOp(e.unaryArg)
  of irRecCall:
    for a in e.recArgs:
      if containsUnsupportedBinOp(a): return true
    false
  of irLoop:
    for a in e.loopInits:
      if containsUnsupportedBinOp(a): return true
    if containsUnsupportedBinOp(e.loopCond) or
        containsUnsupportedBinOp(e.loopStep) or
        containsUnsupportedBinOp(e.loopBody): return true
    for a in e.loopInvariants:
      if containsUnsupportedBinOp(a): return true
    containsUnsupportedBinOp(e.loopVariant)
  of irCast:
    containsUnsupportedBinOp(e.castExpr)

func lossFreeTranslationContradictsBody*(funcDef: IRFuncDef): bool =
  ## The translator marks loss when it emits a sentinel bin-op, so a definition
  ## claiming loss-free translation must not contain one. Exported as a pure
  ## observation so the invariant is unit-testable without I/O.
  if not funcDef.translationLossFree: return false
  if containsUnsupportedBinOp(funcDef.body): return true
  for b in funcDef.recordedBindings:
    if containsUnsupportedBinOp(b.value): return true
  for p in funcDef.preConditions:
    if containsUnsupportedBinOp(p): return true
  for p in funcDef.postConditions:
    if containsUnsupportedBinOp(p): return true
  false

func unsupportedExternalEntryWithDiagnostic(symRef: SubjectSymbolRef;
    source: string; funcDef: IRFuncDef; reason: string): ExternalIrEntry =
  ## Keep a diagnostic IR classification for the census without making the
  ## rejected declaration materializable or eligible for proof.
  result.unsupportedReason = reason
  if funcDef.name.len > 0:
    result.entry = synthesizeExternalEntry(symRef, funcDef, source)
    result.funcDef = funcDef

func materializeExternalIRCore(symRef: SubjectSymbolRef; ast: PNode; source: string;
    extractors: Table[TNodeKind, DefHeadNameExtract];
    handlers: Table[string, AxiomSpecTagApply]): MaterializationCore {.raises: [].} =
  ## Pure translation pipeline — the computation half of the materialization
  ## split (nimtry manifest slice S2, V3): discover → fail-closed unsupported
  ## check → ambiguity → canonical IR → axiom-spec ingestion →
  ## binding-inventory observation → completeness evidence → CAS digest →
  ## synthesized entry.  Operates on the caller-parsed AST (`ast`) plus the
  ## resolver's verbatim bytes (`source`, carried onto the entry) — parsing
  ## itself belongs to the I/O shell because `parseStringAST` performs
  ## best-effort diagnostic I/O on parse failure.  NO resolver call, NO
  ## artifact persistence, NO I/O of any kind, and the dispatch registries
  ## are injected parameters — the shell owns acquisition, parsing and
  ## persistence ordering.
  ##
  ## Frozen contracts (unchanged from the pre-split pipeline):
  ## - Any discovered declaration whose kind is outside
  ##   `IrTranslatableDefKinds` → `moUnsupportedDeclKind` with
  ##   `entry.unsupportedReason` naming the kinds, checked BEFORE the
  ##   ambiguity check (fail-closed visibility: an existing symbol is never
  ##   reported as absent).  No expansion or semantic handling is performed
  ##   for those kinds.
  ## - Multiple definitions of the same name → `moAmbiguousOverload`
  ##   (fail-closed; first-match is NOT adopted as product semantics).
  ## - A nil parse result → `moParseFailure`; an empty IR name →
  ##   `moParseFailure`.
  ## - A spec expression the translator cannot represent (lossy) →
  ##   existing-but-untranslatable, never a silently spec-less candidate (a
  ##   dropped spec would verify the body against an invented contract
  ##   instead of the declared one).
  ## - The artifact key contract (WP4-j.4) is honored by the shell using
  ##   `irDigest` = `computeDeterministicCasKey(serializeIRFuncDef(...))`,
  ##   so replay finds the evidence artifact.
  # --- find matching declarations ---
  let matches = findAllFuncDefsP(ast, symRef.functionName, extractors)
  if matches.len == 0:
    result.outcome = moNotFound
    return

  # Fail-closed on visible-but-untranslatable declarations, BEFORE the
  # ambiguity check: when a name denotes both a translatable and an
  # untranslatable declaration, picking either would be the first-match
  # heuristic this module refuses elsewhere.  Naming such a symbol
  # moNotFound is the silent omission this gate exists to prevent.
  let unsupportedReason = declKindReason(matches)
  if unsupportedReason.len > 0:
    result.outcome = moUnsupportedDeclKind
    result.entry = ExternalIrEntry(unsupportedReason: unsupportedReason)
    return

  if matches.len > 1:
    result.outcome = moAmbiguousOverload
    return

  # --- canonical IR production ---
  let funcDefNode = matches[0]
  let canonNode = pnodeToCanon(funcDefNode)
  let moduleCanon = pnodeToCanon(ast)
  var irFuncDef = axiomBodyCanon(canonNode)
  let inequalityProblem = canonInequalityProblem(canonNode)
  if inequalityProblem.len > 0:
    result.outcome = moUnsupportedDeclKind
    result.entry = unsupportedExternalEntryWithDiagnostic(symRef, source,
      irFuncDef, "non-scalar inequality: " & inequalityProblem)
    return
  let divisionProblem = canonFloatDivisionProblem(canonNode)
  if divisionProblem.len > 0:
    result.outcome = moUnsupportedDeclKind
    result.entry = unsupportedExternalEntryWithDiagnostic(symRef, source,
      irFuncDef, "float-returning division is outside the external BV64/BOOL subset: " &
      divisionProblem)
    return
  let booleanScopeProblem = canonBooleanScopeProblem(moduleCanon, canonNode, true)
  if booleanScopeProblem.len > 0:
    result.outcome = moUnsupportedDeclKind
    result.entry = unsupportedExternalEntryWithDiagnostic(symRef, source,
      irFuncDef, booleanScopeProblem)
    return
  if irFuncDef.name.len == 0:
    result.outcome = moParseFailure
    return

  # --- explicit axiom-spec ingestion (pragma channel) ---
  let spec = extractAxiomSpecP(funcDefNode, handlers)
  if spec.pre.len > 0 or spec.post.len > 0:
    # Specs are separate PNodes, so include them in the same admission checks
    # as the body. The function root supplies parameter/local declarations;
    # the module root supplies module declarations and import visibility.
    var specRoots = @[canonNode]
    for p in spec.pre: specRoots.add(pnodeToCanon(p))
    for p in spec.post: specRoots.add(pnodeToCanon(p))
    let specRoot = CanonNode(kind: ckStmtList, children: specRoots)
    let specInequalityProblem = canonInequalityProblem(specRoot)
    if specInequalityProblem.len > 0:
      result.outcome = moUnsupportedDeclKind
      result.entry = unsupportedExternalEntryWithDiagnostic(symRef, source,
        irFuncDef, "axiom spec expression has non-scalar inequality: " &
        specInequalityProblem)
      return
    let specDivisionProblem = canonFloatDivisionProblem(specRoot)
    if specDivisionProblem.len > 0:
      result.outcome = moUnsupportedDeclKind
      result.entry = unsupportedExternalEntryWithDiagnostic(symRef, source,
        irFuncDef, "axiom spec expression has float-returning division: " &
        specDivisionProblem)
      return
    let specBooleanScopeProblem = canonBooleanScopeProblem(
      moduleCanon, specRoot, true)
    if specBooleanScopeProblem.len > 0:
      result.outcome = moUnsupportedDeclKind
      result.entry = unsupportedExternalEntryWithDiagnostic(symRef, source,
        irFuncDef, "axiom spec expression has Boolean scope problem: " &
        specBooleanScopeProblem)
      return
    if ingestExplicitSpec(irFuncDef, spec):
      result.outcome = moUnsupportedDeclKind
      result.entry = ExternalIrEntry(unsupportedReason:
        "axiom spec expression has no IR translation (translator marked loss); the explicit spec cannot be ingested for this symbol")
      return

  # ── Independent binding inventory observation (lock 21) ──
  # Raw PNode observer — independent of the translator.
  # observeInstantiations scans the whole module AST for template
  # bodies (not the funcDefNode subtree, since the template is a
  # module-level sibling of the generic func).
  var inventory = inventoryFromPNode(funcDefNode, irFuncDef.name)
  observeInstantiations(ast, symRef.relativeModulePath, inventory)

  # IR binding-name multiset (collectLetNames + params + loopVars).
  let irLetNames = irBindingNames(irFuncDef)
  # The certified effect-statement lowering introduces translator-introduced
  # fresh-temp bindings ("__ax_effect@<index>") that no source identifier can
  # spell; they are excluded from the correspondence because the independent
  # source inventory can never contain them. Every SOURCE-level IR name is
  # still compared in both directions, so a dropped or invented source binding
  # remains fail-closed evidence.
  let sourceIrNames = irLetNames.filterIt(not isTranslatorIntroducedBinding(it))

  # Correspondence: source-level IR name multiset <-> inventory name multiset.
  let correspondenceOk = correspondenceHolds(sourceIrNames, inventory)
  when defined(AXIOM_DEBUG_1783):
    echo "DEBUG1783 irLetNames=", irLetNames
    echo "DEBUG1783 sourceIrNames=", sourceIrNames
    for w in inventory.witnesses:
      echo "DEBUG1783 inv witness name='", w.name, "' kind=", w.bindingKind, " opaque=", w.opaque
    echo "DEBUG1783 correspondenceOk=", correspondenceOk

  # Completeness evidence — independent-source observation.
  let lossFree = irFuncDef.translationLossFree
  let hasOpaque = inventory.opaqueBoundaries.len > 0
  let bindingComplete = lossFree and correspondenceOk and (not hasOpaque)
  irFuncDef.bindingUniverseComplete = bindingComplete
  let evidence = CompletenessEvidence(
    translationLossFree: lossFree,
    bindingUniverseComplete: bindingComplete,
    opaqueExpansionStatus: (if hasOpaque: "opaque-boundary-present" else: "none"),
    sourceBindingCount: inventory.witnesses.filterIt(not it.opaque).len,
    irBindingCount: irLetNames.len)

  # WP4-j.4: artifact key MUST match the runner cache scheme —
  # computeDeterministicCasKey(serializeIRFuncDef(...)) — so replay finds it.
  # (The save itself belongs to the I/O shell; the KEY is pipeline data.)
  let irDigest = computeDeterministicCasKey(serializeIRFuncDef(irFuncDef))

  # `source` is the resolver's own return value — carried verbatim so the
  # verification layer can digest §6a input identity without any re-read.
  # An explicitly declared spec raises the scope contract: proof_integrity
  # treats expectedObligation=true with zero derived obligations as a scope
  # mismatch (fail), not a legitimate no-op.
  var entry = synthesizeExternalEntry(symRef, irFuncDef, source)
  entry.expectedObligation = spec.pre.len > 0 or spec.post.len > 0

  result.outcome = moMaterialized
  result.entry = ExternalIrEntry(entry: entry, funcDef: irFuncDef)
  result.evidence = evidence
  result.irDigest = irDigest
  result.witnesses = inventory.instantiationWitnesses

proc materializeExternalIR*(symRef: SubjectSymbolRef; resolver: ModuleContentResolver;
                            subjectRepoRoot: string = ""): tuple[outcome: MaterializationOutcome, entry: ExternalIrEntry] =
  ## I/O shell around the pure `materializeExternalIRCore` pipeline
  ## (nimtry manifest slice S2, V3): acquire source content through the
  ## resolver, run the pure pipeline, then persist the completeness-evidence
  ## artifact and any instantiation witnesses BEFORE returning
  ## `moMaterialized`.
  ##
  ## `subjectRepoRoot` (Phase 1A): the subject root the caller threaded from
  ## the pipeline — the SAME root the strict-first reader resolves, so the
  ## strict binding's sourceIdentity recomputes to the recorded value. Empty
  ## means no threaded root: the strict dual-write capture is then
  ## unmeasurable (content-carried subjects never fall back to the process
  ## CWD) and only the legacy artifact is written.
  ##
  ## Shell-owned frozen contracts:
  ## - The resolver OWNS source-location resolution (it is bound to the
  ##   subject root by the caller) and never consults process CWD.  A `none`
  ##   result is a hard `moParseFailure` — this module performs NO disk I/O
  ##   for source acquisition and has NO getCurrentDir()-based fallback
  ##   (WP4-a B-5b).  Source location is decided entirely by the resolver,
  ##   never by this module or by CWD.
  ## - Persistence ORDER is contractual (WP4-j.4): the artifact key is the
  ##   runner-cache digest (`core.irDigest`) and the evidence artifact is
  ##   saved BEFORE the `moMaterialized` result is returned, so replay
  ##   finds it.
  ## - The `source` bytes flow into `entry.entry.sourceContent` via the
  ##   core, so downstream §6a input identity can be a content hash without
  ##   re-opening `sourcePath`.
  try:
    # --- source content resolution + parse (resolver owns location, not CWD) ---
    let sourceContent = resolver(symRef.relativeModulePath)
    if sourceContent.isNone:
      # Resolver authority resolved the location and found no content.
      # No CWD-based readFile fallback exists here.
      return (outcome: moParseFailure, entry: default(ExternalIrEntry))
    let source = sourceContent.get()
    let ast = parseStringAST(source)
    if ast.isNil:
      return (outcome: moParseFailure, entry: default(ExternalIrEntry))

    # Parsing is shell-owned (parseStringAST performs best-effort diagnostic
    # I/O on failure); the registries are injected from the module's
    # composition root so the pure core never touches module globals.
    let core = materializeExternalIRCore(symRef, ast, source,
      headNameExtractors, specTagHandlers)

    # --- artifact persistence (I/O half of the split) ---
    if core.outcome == moMaterialized:
      # A loss-free claim contradicted by a sentinel bin-op in the body is
      # not materializable: refuse before any evidence lands (fail-closed).
      if lossFreeTranslationContradictsBody(core.entry.funcDef):
        return (outcome: moUnsupportedDeclKind,
                entry: ExternalIrEntry(unsupportedReason: LossFreeContradictionReason))
      saveEvidenceArtifact(core.irDigest, core.evidence)
      # Phase 1A dual-write: the authenticated strict sibling at the SAME
      # anchor. Fail-closed on any unmeasured capture component — the legacy
      # artifact above still lands, and the strict-first reader accepts it
      # only while AXIOM_EVIDENCE_STRICT is unset.
      let capture = measureCompletenessSourceCapture(subjectRepoRoot,
        symRef.relativeModulePath, source)
      discard saveCompletenessEvidenceDual(core.irDigest, core.entry.funcDef,
        capture, core.evidence)
      if core.witnesses.len > 0:
        saveInstantiationWitnesses(core.irDigest, symRef.relativeModulePath,
          "axiom-witness-collector", "v1", "witness-v1", core.witnesses)

    return (outcome: core.outcome, entry: core.entry)
  except CatchableError:
    return (outcome: moParseFailure, entry: default(ExternalIrEntry))


# ---------------------------------------------------------------------------
# Source-to-IR extraction and carrier synthesis (#1173)
# ---------------------------------------------------------------------------
#
# A reusable, language-neutral carrier record with a Nim adapter. The record
# schema (`axiom.extraction-carrier.v1`) is the cross-language boundary: the
# Nim adapter produces it below and the Rust adapter contract is documented in
# docs/adr/0119-nim-source-extraction-carrier.md (#1176 owns the Rust
# implementation). The record distinguishes an extracted source body from a
# constructed model; constructed carriers must carry an explicit model caveat
# and a replay contract, and must never carry an extraction seal.
#
# The layer performs no subject-tree writes: source bytes arrive as a string
# (or through the resolver in the legacy materializer) and extraction only
# inspects them.

const
  ExtractionCarrierSchemaVersion* = "axiom.extraction-carrier.v1"
  ExtractionRefinementSchemaVersion* = "axiom.extraction-refinement.v1"
  ExtractionSubjectBindingDomain = "axiom.subject-binding.v1"
  ExtractionRefinementDomain = "axiom.extraction-refinement.v1"
  ExtractionCompletenessDomain = "axiom.extraction-completeness.v1"
  ExtractionRefinementKind = "source-ir-correspondence"
  NimExtractionAdapterId* = "nim-pnode-canon-v1"
  RustExtractionAdapterId* = "rust-charon-llbc-v1"
  ConstructedModelOpaqueStatus = "constructed-model"

type
  ExtractionStatus* = enum
    xsExtracted = "extracted"
    xsConstructed = "constructed"
    xsRefined = "refined"
    xsUnsupported = "unsupported"

  ExtractionUnsupportedCode* = enum
    eucNone = "none"
    eucParseFailure = "parse-failure"
    eucSymbolNotFound = "symbol-not-found"
    eucAmbiguousOverload = "ambiguous-overload"
    eucUnsupportedDeclKind = "unsupported-decl-kind"
    eucUnsupportedForLoop = "unsupported-for-loop"
    eucUnsupportedWhileLoop = "unsupported-while-loop"
    eucUnsupportedObjectConstructor = "unsupported-object-constructor"
    eucUnsupportedCast = "unsupported-cast"
    eucUnsupportedOperator = "unsupported-operator"
    eucUnsupportedPrefix = "unsupported-prefix-operator"
    eucUnsupportedCasePattern = "unsupported-case-pattern"
    eucUnsupportedLayoutIntrinsic = "unsupported-layout-intrinsic"
    eucUnsupportedConstruct = "unsupported-construct"
    eucUnsupportedRecursion = "unsupported-recursion"
    eucUnsupportedSpecExpression = "unsupported-spec-expression"
    eucTranslationLoss = "translation-loss"
    eucLossFreeContradiction = "loss-free-contradiction"
    eucBindingUniverseIncomplete = "binding-universe-incomplete"
    eucBlobPinMismatch = "blob-pin-mismatch"
    eucInvalidSubjectBinding = "invalid-subject-binding"
    eucInvalidClaimIdentity = "invalid-claim-identity"
    eucConstructedBoundaryMissing = "constructed-boundary-missing"
    eucConstructedCaveatMissing = "constructed-caveat-missing"
    eucConstructedReplayMissing = "constructed-replay-missing"

  ExtractionSourceMap* = object
    language*: string
    adapterId*: string
    module*: string
    symbol*: string
    declaredSourceLines*: string
    measuredStartLine*: int
    measuredEndLine*: int
    blobSha256*: string

  ReplayContract* = object
    templateId*: string
    importModule*: string
    observationKind*: string
    slots*: seq[string]

  ExtractionCompleteness* = object
    translationLossFree*: bool
    bindingUniverseComplete*: bool
    opaqueExpansionStatus*: string
    sourceBindingCount*: int
    irBindingCount*: int
    completenessDigest*: string

  ExtractionRefinementObligation* = object
    schemaVersion*: string
    kind*: string
    claimSpecDigest*: string
    subjectBindingDigest*: string
    module*: string
    symbol*: string
    measuredStartLine*: int
    measuredEndLine*: int
    blobSha256*: string
    irDigest*: string
    completenessDigest*: string
    sealDigest*: string

  ExtractionCarrierRecord* = object
    schemaVersion*: string
    status*: ExtractionStatus
    unsupportedCode*: ExtractionUnsupportedCode
    unsupportedDetail*: string
    carrierName*: string
    sourceMap*: ExtractionSourceMap
    subjectBindingDigest*: string
    irDigest*: string
    modelBoundary*: string
    completeness*: ExtractionCompleteness
    refinement*: ExtractionRefinementObligation
    modelCaveats*: seq[string]
    nonClaims*: seq[string]
    replay*: ReplayContract
    derivedFromExtraction*: bool
    derivationDigest*: string

  ExtractionCarrierOutcome* = object
    record*: ExtractionCarrierRecord
    funcDef*: IRFuncDef
    hasFuncDef*: bool

const
  ## Infix operator spellings the external CanonNode translator lowers without
  ## a sentinel. Scalar `!=` is desugared to `not(eq)` before checkedBinOp;
  ## other unsupported spellings remain precise translation-loss refusals.
  SupportedExtractionInfix = ["+", "-", "*", "div", "mod", "%%",
    "<", "<=", ">", ">=", "==", "!=", "and", "or"]
  LayoutIntrinsicNames = ["sizeof", "alignof", "offsetOf", "offsetOfDotExpr"]

# -- small JSON / digest helpers --------------------------------------------

func jObjField(node: JsonNode; key: string): JsonNode =
  if node.isNil or node.kind != JObject: return nil
  let v = node{key}
  if not v.isNil and v.kind == JObject: v else: nil

func jArrField(node: JsonNode; key: string): JsonNode =
  if node.isNil or node.kind != JObject: return nil
  let v = node{key}
  if not v.isNil and v.kind == JArray: v else: nil

func jStrField(node: JsonNode; key: string): string =
  if node.isNil or node.kind != JObject: return ""
  let v = node{key}
  if not v.isNil and v.kind == JString: v.getStr("") else: ""

func jIntField(node: JsonNode; key: string): int =
  if node.isNil or node.kind != JObject: return 0
  let v = node{key}
  if not v.isNil and v.kind == JInt: int(v.getInt()) else: 0

func jBoolField(node: JsonNode; key: string): bool =
  if node.isNil or node.kind != JObject: return false
  let v = node{key}
  if not v.isNil and v.kind == JBool: v.getBool() else: false

func jHasStringField(node: JsonNode; key: string): bool =
  if node.isNil or node.kind != JObject or not node.hasKey(key): return false
  let v = node{key}
  not v.isNil and v.kind == JString

func isLowerHexOf(s: string; n: int): bool =
  if s.len != n: return false
  for ch in s:
    if ch notin {'0'..'9', 'a'..'f'}: return false
  true

func validRelativeModulePath(path: string): bool =
  if path.len == 0 or path[0] == '/' or path[0] == '\\': return false
  for ch in path:
    if ord(ch) < 0x20 or ord(ch) == 0x7f or ch == '\\': return false
  for seg in path.split('/'):
    if seg.len == 0 or seg == "." or seg == "..": return false
  true

func jsonStringArray(values: seq[string]): JsonNode =
  result = newJArray()
  for v in values:
    result.add(%v)

func isNonEmptyStringArray(node: JsonNode; requireItems: bool): bool =
  if node.isNil or node.kind != JArray: return false
  if requireItems and node.len < 1: return false
  for item in node:
    if item.isNil or item.kind != JString or item.getStr("").len == 0:
      return false
  true

func stringArrayProblem(node: JsonNode; fieldName: string;
    minItems: int): string =
  if node.isNil or node.kind != JArray:
    return fieldName & " must be a JSON array"
  if node.len < minItems:
    return fieldName & " must carry at least " & $minItems & " entry"
  for i in 0 ..< node.len:
    let item = node[i]
    if item.isNil or item.kind != JString or item.getStr("").len == 0:
      return fieldName & "[" & $i & "] must be a non-empty string"
  ""

# -- declared SubjectBinding consumption (contract Sec. 2) ------------------

func validateDeclaredSubjectBinding(binding: JsonNode): string =
  ## Consumer validation for the shared declared SubjectBinding contract
  ## (docs/spec/subject_binding_contract.md). The extraction layer reads the
  ## `axiom.subject-binding.v1` domain and requires every non-optional field.
  if binding.isNil or binding.kind != JObject:
    return "declared subject binding must be a JSON object"
  if jStrField(binding, "schemaVersion") != ExtractionSubjectBindingDomain:
    return "declared subject binding schemaVersion must be " &
      ExtractionSubjectBindingDomain
  if jStrField(binding, "repository").len == 0:
    return "declared subject binding repository is required"
  let commit = jStrField(binding, "commit")
  if not (isLowerHexOf(commit, 40) or isLowerHexOf(commit, 64)):
    return "declared subject binding commit must be 40 or 64 lowercase hex"
  if binding.hasKey("tree"):
    let tree = jStrField(binding, "tree")
    if not (isLowerHexOf(tree, 40) or isLowerHexOf(tree, 64)):
      return "declared subject binding tree, when present, must be 40 or 64 lowercase hex"
  let language = jStrField(binding, "language")
  if language != "nim" and language != "rust":
    return "declared subject binding language must be nim or rust"
  if jStrField(binding, "version").len == 0:
    return "declared subject binding version is required"
  if not jHasStringField(binding, "target"):
    return "declared subject binding target string is required (empty is legal)"
  let features = jArrField(binding, "features")
  if features.isNil:
    return "declared subject binding features array is required"
  for i in 0 ..< features.len:
    let f = features[i]
    if f.isNil or f.kind != JString or f.getStr("").len == 0:
      return "declared subject binding features entries must be non-empty strings"
    if i > 0 and features[i - 1].getStr("") >= f.getStr(""):
      return "declared subject binding features must be sorted ascending and duplicate-free"
  let modules = jArrField(binding, "modules")
  if modules.isNil or modules.len < 1:
    return "declared subject binding modules must be a non-empty array"
  var prevModule = ""
  for mi in 0 ..< modules.len:
    let m = modules[mi]
    if m.isNil or m.kind != JObject:
      return "declared subject binding modules[" & $mi & "] must be an object"
    let modulePath = jStrField(m, "module")
    if not validRelativeModulePath(modulePath):
      return "declared subject binding modules[" & $mi & "].module must be a relative POSIX path"
    if mi > 0 and prevModule >= modulePath:
      return "declared subject binding modules must be sorted ascending by module"
    prevModule = modulePath
    if not isLowerHexOf(jStrField(m, "blobSha256"), 64):
      return "declared subject binding modules[" & $mi & "].blobSha256 must be 64 lowercase hex"
    let symbols = jArrField(m, "symbols")
    if symbols.isNil or symbols.len < 1:
      return "declared subject binding modules[" & $mi & "].symbols must be a non-empty array"
    var prevSymbol = ""
    for si in 0 ..< symbols.len:
      let s = symbols[si]
      if s.isNil or s.kind != JObject:
        return "declared subject binding modules[" & $mi & "].symbols[" & $si & "] must be an object"
      let name = jStrField(s, "name")
      if name.len == 0:
        return "declared subject binding symbol name is required"
      if si > 0 and prevSymbol >= name:
        return "declared subject binding symbols must be sorted ascending by name"
      prevSymbol = name
      if not jHasStringField(s, "sourceLines"):
        return "declared subject binding symbol sourceLines string is required"
  ""

func declaredSubjectBindingProblem*(binding: JsonNode): string {.raises: [].} =
  ## Single-exit public entry for consumer validation of a declared
  ## SubjectBinding (the same rules the extraction adapter consumes).
  result = validateDeclaredSubjectBinding(binding)

func declaredSubjectBindingDigest*(binding: JsonNode): string =
  sha256Hex(ExtractionSubjectBindingDomain & "|" & sortedCanonicalJson(binding))

func bindingModuleNode(binding: JsonNode; modulePath: string): JsonNode =
  let modules = jArrField(binding, "modules")
  if modules.isNil: return nil
  for i in 0 ..< modules.len:
    let m = modules[i]
    if not m.isNil and jStrField(m, "module") == modulePath: return m
  nil

func bindingSymbolNode(moduleNode: JsonNode; symbolName: string): JsonNode =
  let symbols = jArrField(moduleNode, "symbols")
  if symbols.isNil: return nil
  for i in 0 ..< symbols.len:
    let s = symbols[i]
    if not s.isNil and jStrField(s, "name") == symbolName: return s
  nil

# -- PNode observation helpers ----------------------------------------------

func pnodeOpName(n: PNode): string =
  if n.isNil or n.len == 0: return ""
  let op = n[0]
  if op.isNil: return ""
  if op.kind == nkIdent: op.ident.s
  elif op.kind == nkSym: op.sym.name.s
  else: ""

func pnodeCalleeName(call: PNode): string =
  if call.isNil or call.len == 0: return ""
  let callee = call[0]
  if callee.isNil: return ""
  if callee.kind == nkIdent: callee.ident.s
  elif callee.kind == nkSym: callee.sym.name.s
  elif callee.kind == nkDotExpr and callee.len >= 2:
    let fieldNode = callee[1]
    if not fieldNode.isNil and fieldNode.kind == nkIdent: fieldNode.ident.s
    elif not fieldNode.isNil and fieldNode.kind == nkSym: fieldNode.sym.name.s
    else: ""
  elif callee.kind in {nkClosedSymChoice, nkOpenSymChoice} and callee.len > 0:
    pnodeCalleeName(callee[0])
  else: ""

func measureSymbolSpanP(node: PNode): tuple[startLine, endLine: int] =
  ## Measured 1-based inclusive line span. The compiler keeps only start
  ## positions on PNodes, so the end line is the deepest descendant line.
  if node.isNil: return (0, 0)
  result.startLine = max(int(node.info.line), 1)
  result.endLine = result.startLine
  var stack: seq[PNode] = @[node]
  while stack.len > 0:
    let n = stack.pop()
    if n.isNil: continue
    let lineNo = int(n.info.line)
    if lineNo > result.endLine: result.endLine = lineNo
    if n.kind in {nkEmpty, nkIdent, nkSym, nkCharLit,
        nkIntLit..nkInt64Lit, nkUIntLit..nkUInt64Lit,
        nkFloatLit..nkFloat128Lit, nkStrLit, nkRStrLit, nkTripleStrLit,
        nkNilLit}:
      continue
    for i in countdown(n.len - 1, 0):
      if not n[i].isNil: stack.add(n[i])

func preScanUnsupported(root: PNode; symbolName: string):
    tuple[code: ExtractionUnsupportedCode; detail: string] =
  ## Language-neutral fail-closed pre-scan: constructs the CanonNode translator
  ## cannot represent AT ALL are named before translation can turn them into a
  ## lossy placeholder. Returns eucNone when no such construct is present.
  ##
  ## The scan deliberately does NOT re-declare the expression surface: bounded
  ## conversions and casts (lowered as named calls), the `@` sequence-constructor
  ## prefix, bracket/index nodes, sequence constructors, dot-call receivers,
  ## generic callees and childless documentation comments are all lowered by the
  ## translator now, so refusing them here would contradict the certified
  ## surface. Anything the translator cannot spell is still fail-closed, but
  ## through its own loss accounting (translationLossFree -> eucTranslationLoss)
  ## and the sentinel-bin-op contradiction check (eucLossFreeContradiction), and
  ## the AST wire names any node outside the certified differential surface.
  if root.isNil: return (eucNone, "")
  var stack: seq[PNode] = @[root]
  while stack.len > 0:
    let n = stack.pop()
    if n.isNil: continue
    if n.kind == nkForStmt:
      return (eucUnsupportedForLoop,
        "for-loop (nkForStmt): the Canon extraction path has no loop arm")
    if n.kind == nkWhileStmt:
      return (eucUnsupportedWhileLoop,
        "while-loop (nkWhileStmt): loops are outside the extraction subset")
    if n.kind == nkObjConstr:
      return (eucUnsupportedObjectConstructor,
        "object constructor (nkObjConstr): no IR translation")
    if n.kind == nkPrefix:
      # Mirror ast_to_ir.convertPrefixCanon: exactly the operators the
      # translator lowers without loss ("-", "not", and the "@" sequence
      # constructor); any other prefix operator is a translation loss.
      let op = pnodeOpName(n)
      if op notin canonWirePrefixOps:
        return (eucUnsupportedPrefix,
          "prefix operator " & (if op.len > 0: op else: "<unknown>"))
    if n.kind == nkInfix:
      # Mirror ast_to_ir.convertBinOp: an operator outside this table maps to a
      # sentinel bin-op (boUnsupported/boShl/boShr), which checkedBinOp records
      # as a translation loss. Naming it here keeps the refusal precise.
      let op = pnodeOpName(n)
      if op notin SupportedExtractionInfix:
        return (eucUnsupportedOperator,
          "infix operator " & (if op.len > 0: op else: "<unknown>"))
    if n.kind == nkCall and n.len > 0:
      let callee = pnodeCalleeName(n)
      if callee in ["!=", "/"]:
        return (eucUnsupportedOperator,
          "explicit operator call " & callee & " is outside the certified subset")
      if callee in LayoutIntrinsicNames:
        return (eucUnsupportedLayoutIntrinsic,
          "layout intrinsic " & callee & " is not extracted")
      # Only a DIRECT self-call is recursion: a dot call (obj.toBytes()) is a
      # method call on its receiver, and a generic callee (toBytes[T](...))
      # carries its type spelling in the name. This mirrors
      # ast_to_ir.containsRecCallCanon and the awDotCall wire tag.
      let directCallee = n[0].kind in {nkIdent, nkSym, nkClosedSymChoice,
        nkOpenSymChoice}
      if symbolName.len > 0 and directCallee and callee == symbolName:
        return (eucUnsupportedRecursion,
          "recursive call to " & symbolName & " is outside the extraction subset")
    if n.kind == nkCaseStmt:
      for bi in 1 ..< n.len:
        let br = n[bi]
        if br.isNil: continue
        if br.kind == nkOfBranch:
          if br.len != 2:
            return (eucUnsupportedCasePattern,
              "case of-branch with " & $(br.len - 1) & " patterns; only single integer literal patterns are extracted")
          let pat = br[0]
          if pat.isNil or pat.kind notin {nkIntLit, nkInt64Lit}:
            let pk = if pat.isNil: "nil" else: $pat.kind
            return (eucUnsupportedCasePattern,
              "case pattern " & pk & "; only integer literal patterns are extracted")
    if n.kind == nkPar and n.len != 1:
      return (eucUnsupportedConstruct, "tuple/parenthesized node with " & $n.len & " children")
    if n.kind == nkBracketExpr and n.len < 2:
      return (eucUnsupportedConstruct, "index expression without an index")
    if n.kind == nkDotExpr and n.len < 2:
      return (eucUnsupportedConstruct, "field access without a field")
    if n.kind in {nkEmpty, nkIdent, nkSym, nkCharLit,
        nkIntLit..nkInt64Lit, nkUIntLit..nkUInt64Lit,
        nkFloatLit..nkFloat128Lit, nkStrLit, nkRStrLit, nkTripleStrLit,
        nkNilLit}:
      continue
    for i in countdown(n.len - 1, 0):
      if not n[i].isNil: stack.add(n[i])
  (eucNone, "")

# -- completeness / refinement seal helpers --------------------------------

func completenessCoreJson(translationLossFree, bindingUniverseComplete: bool;
    opaqueStatus: string; sourceBindingCount, irBindingCount: int): JsonNode =
  result = newJObject()
  result["translationLossFree"] = %translationLossFree
  result["bindingUniverseComplete"] = %bindingUniverseComplete
  result["opaqueExpansionStatus"] = %opaqueStatus
  result["sourceBindingCount"] = %sourceBindingCount
  result["irBindingCount"] = %irBindingCount

func buildExtractionCompleteness(ev: CompletenessEvidence): ExtractionCompleteness =
  result = ExtractionCompleteness(
    translationLossFree: ev.translationLossFree,
    bindingUniverseComplete: ev.bindingUniverseComplete,
    opaqueExpansionStatus: ev.opaqueExpansionStatus,
    sourceBindingCount: ev.sourceBindingCount,
    irBindingCount: ev.irBindingCount)
  let core = completenessCoreJson(ev.translationLossFree,
    ev.bindingUniverseComplete, ev.opaqueExpansionStatus,
    ev.sourceBindingCount, ev.irBindingCount)
  result.completenessDigest = sha256Hex(ExtractionCompletenessDomain & "|" &
    sortedCanonicalJson(core))

func recomputeCompletenessDigest(c: ExtractionCompleteness): string =
  let core = completenessCoreJson(c.translationLossFree,
    c.bindingUniverseComplete, c.opaqueExpansionStatus,
    c.sourceBindingCount, c.irBindingCount)
  sha256Hex(ExtractionCompletenessDomain & "|" & sortedCanonicalJson(core))

func refinementFieldsJson(schemaVersion, kind, claimSpecDigest,
    subjectBindingDigest, modulePath, symbolName: string;
    startLine, endLine: int; blobSha256, irDigest,
    completenessDigest: string): JsonNode =
  result = newJObject()
  result["schemaVersion"] = %schemaVersion
  result["kind"] = %kind
  result["claimSpecDigest"] = %claimSpecDigest
  result["subjectBindingDigest"] = %subjectBindingDigest
  result["module"] = %modulePath
  result["symbol"] = %symbolName
  result["measuredStartLine"] = %startLine
  result["measuredEndLine"] = %endLine
  result["blobSha256"] = %blobSha256
  result["irDigest"] = %irDigest
  result["completenessDigest"] = %completenessDigest

func refinementSealForFields(fields: JsonNode): string =
  sha256Hex(ExtractionRefinementDomain & "|" & sortedCanonicalJson(fields))

func buildRefinementObligation(claimSpecDigest, subjectBindingDigest: string;
    sourceMap: ExtractionSourceMap; irDigest,
    completenessDigest: string): ExtractionRefinementObligation =
  let fields = refinementFieldsJson(ExtractionRefinementSchemaVersion,
    ExtractionRefinementKind, claimSpecDigest, subjectBindingDigest,
    sourceMap.module, sourceMap.symbol, sourceMap.measuredStartLine,
    sourceMap.measuredEndLine, sourceMap.blobSha256, irDigest,
    completenessDigest)
  result = ExtractionRefinementObligation(
    schemaVersion: ExtractionRefinementSchemaVersion,
    kind: ExtractionRefinementKind,
    claimSpecDigest: claimSpecDigest,
    subjectBindingDigest: subjectBindingDigest,
    module: sourceMap.module,
    symbol: sourceMap.symbol,
    measuredStartLine: sourceMap.measuredStartLine,
    measuredEndLine: sourceMap.measuredEndLine,
    blobSha256: sourceMap.blobSha256,
    irDigest: irDigest,
    completenessDigest: completenessDigest,
    sealDigest: refinementSealForFields(fields))

func baseSourceMap(modulePath, symbolName, source: string): ExtractionSourceMap =
  ExtractionSourceMap(language: "nim", adapterId: NimExtractionAdapterId,
    module: modulePath, symbol: symbolName, declaredSourceLines: "",
    measuredStartLine: 0, measuredEndLine: 0, blobSha256: sha256Hex(source))

func unsupportedOutcome(code: ExtractionUnsupportedCode; detail: string;
    carrierName: string; sourceMap: ExtractionSourceMap;
    subjectBindingDigest: string): ExtractionCarrierOutcome =
  ## An unsupported outcome never claims a measured extraction span: the
  ## source map keeps the module identity and blob digest only.
  var sm = sourceMap
  sm.measuredStartLine = 0
  sm.measuredEndLine = 0
  let record = ExtractionCarrierRecord(
    schemaVersion: ExtractionCarrierSchemaVersion,
    status: xsUnsupported,
    unsupportedCode: code,
    unsupportedDetail: detail,
    carrierName: carrierName,
    sourceMap: sm,
    subjectBindingDigest: subjectBindingDigest)
  ExtractionCarrierOutcome(record: record)

func mapCoreOutcome(core: MaterializationCore; declReason: string):
    tuple[code: ExtractionUnsupportedCode; detail: string] =
  if core.outcome == moMaterialized:
    return (eucNone, "")
  if core.outcome == moNotFound:
    return (eucSymbolNotFound, "symbol was not found in the module")
  if core.outcome == moAmbiguousOverload:
    return (eucAmbiguousOverload,
      "multiple declarations with the requested symbol name")
  if core.outcome == moParseFailure:
    return (eucParseFailure, "source parse or canonical IR production failed")
  if core.outcome == moUnsupportedDeclKind:
    if declReason.len > 0:
      return (eucUnsupportedDeclKind, declReason)
    if core.entry.unsupportedReason.contains("axiom spec expression"):
      return (eucUnsupportedSpecExpression, core.entry.unsupportedReason)
    return (eucUnsupportedDeclKind, core.entry.unsupportedReason)
  (eucUnsupportedDeclKind, "unsupported materialization outcome")

proc extractNimCarrierImpl(modulePath, symbolName, source, claimSpecDigest: string;
    binding: JsonNode): ExtractionCarrierOutcome =
  let observedBlob = sha256Hex(source)
  var sourceMap = baseSourceMap(modulePath, symbolName, source)
  let bindingProblem = validateDeclaredSubjectBinding(binding)
  if bindingProblem.len > 0:
    return unsupportedOutcome(eucInvalidSubjectBinding, bindingProblem,
      symbolName, sourceMap, "")
  let bindingDigest = declaredSubjectBindingDigest(binding)
  if jStrField(binding, "language") != "nim":
    return unsupportedOutcome(eucInvalidSubjectBinding,
      "Nim extraction adapter requires declared binding language nim",
      symbolName, sourceMap, bindingDigest)
  let moduleNode = bindingModuleNode(binding, modulePath)
  if moduleNode.isNil:
    return unsupportedOutcome(eucInvalidSubjectBinding,
      "declared binding has no module entry for " & modulePath,
      symbolName, sourceMap, bindingDigest)
  let symbolNode = bindingSymbolNode(moduleNode, symbolName)
  if symbolNode.isNil:
    return unsupportedOutcome(eucInvalidSubjectBinding,
      "declared binding module " & modulePath & " has no symbol " & symbolName,
      symbolName, sourceMap, bindingDigest)
  sourceMap.declaredSourceLines = jStrField(symbolNode, "sourceLines")
  let declaredBlob = jStrField(moduleNode, "blobSha256")
  if declaredBlob != observedBlob:
    return unsupportedOutcome(eucBlobPinMismatch,
      "declared blobSha256 " & declaredBlob & " != measured " & observedBlob,
      symbolName, sourceMap, bindingDigest)
  if not isLowerHexOf(claimSpecDigest, 64):
    return unsupportedOutcome(eucInvalidClaimIdentity,
      "claimSpecDigest must be a 64-hex sha256 identity",
      symbolName, sourceMap, bindingDigest)
  let ast = parseStringAST(source)
  if ast.isNil:
    return unsupportedOutcome(eucParseFailure, "parseStringAST returned nil",
      symbolName, sourceMap, bindingDigest)
  let matches = findAllFuncDefsP(ast, symbolName, headNameExtractors)
  if matches.len == 0:
    return unsupportedOutcome(eucSymbolNotFound,
      "no declaration named " & symbolName, symbolName, sourceMap, bindingDigest)
  let declReason = declKindReason(matches)
  if declReason.len > 0:
    return unsupportedOutcome(eucUnsupportedDeclKind, declReason,
      symbolName, sourceMap, bindingDigest)
  if matches.len > 1:
    return unsupportedOutcome(eucAmbiguousOverload,
      $matches.len & " declarations named " & symbolName,
      symbolName, sourceMap, bindingDigest)
  let defNode = matches[0]
  let defCanon = pnodeToCanon(defNode)
  let inequalityProblem = canonInequalityProblem(defCanon)
  if inequalityProblem.len > 0:
    return unsupportedOutcome(eucUnsupportedOperator,
      "non-scalar inequality: " & inequalityProblem, symbolName, sourceMap,
      bindingDigest)
  let moduleCanon = pnodeToCanon(ast)
  let booleanScopeProblem = canonBooleanScopeProblem(moduleCanon, defCanon, true)
  if booleanScopeProblem.len > 0:
    return unsupportedOutcome(eucUnsupportedOperator,
      "boolean scope: " & booleanScopeProblem, symbolName, sourceMap,
      bindingDigest)
  let span = measureSymbolSpanP(defNode)
  sourceMap.measuredStartLine = span.startLine
  sourceMap.measuredEndLine = span.endLine
  let bodyNode = if defNode.len > 6: defNode[6] else: nil
  let preScan = preScanUnsupported(bodyNode, symbolName)
  if preScan.code != eucNone:
    return unsupportedOutcome(preScan.code, preScan.detail, symbolName,
      sourceMap, bindingDigest)
  let symRef = SubjectSymbolRef(relativeModulePath: modulePath,
    functionName: symbolName)
  let core = materializeExternalIRCore(symRef, ast, source,
    headNameExtractors, specTagHandlers)
  let coreProblem = mapCoreOutcome(core, declReason)
  if coreProblem.code != eucNone:
    return unsupportedOutcome(coreProblem.code, coreProblem.detail,
      symbolName, sourceMap, bindingDigest)
  let funcDef = core.entry.funcDef
  if lossFreeTranslationContradictsBody(funcDef):
    return unsupportedOutcome(eucLossFreeContradiction,
      LossFreeContradictionReason, funcDef.name, sourceMap, bindingDigest)
  if funcDef.isRecursive:
    return unsupportedOutcome(eucUnsupportedRecursion,
      "recursive function " & funcDef.name & " is outside the extraction subset",
      funcDef.name, sourceMap, bindingDigest)
  if not funcDef.translationLossFree:
    return unsupportedOutcome(eucTranslationLoss,
      "translator marked the body lossy (construct outside the extraction subset)",
      funcDef.name, sourceMap, bindingDigest)
  if not (core.evidence.translationLossFree and
      core.evidence.bindingUniverseComplete and
      core.evidence.opaqueExpansionStatus == "none"):
    return unsupportedOutcome(eucBindingUniverseIncomplete,
      "translationLossFree=" & $core.evidence.translationLossFree &
      ";bindingUniverseComplete=" & $core.evidence.bindingUniverseComplete &
      ";opaqueExpansionStatus=" & core.evidence.opaqueExpansionStatus,
      funcDef.name, sourceMap, bindingDigest)
  let completeness = buildExtractionCompleteness(core.evidence)
  let irDigest = computeIrDigest(funcDef)
  let modelBoundary = "extracted-from-source|module=" & modulePath &
    "|symbol=" & symbolName & "|lines=" & $sourceMap.measuredStartLine & "-" &
    $sourceMap.measuredEndLine & "|blob=" & observedBlob &
    "|adapter=" & NimExtractionAdapterId
  let refinement = buildRefinementObligation(claimSpecDigest, bindingDigest,
    sourceMap, irDigest, completeness.completenessDigest)
  let record = ExtractionCarrierRecord(
    schemaVersion: ExtractionCarrierSchemaVersion,
    status: xsExtracted,
    unsupportedCode: eucNone,
    unsupportedDetail: "",
    carrierName: funcDef.name,
    sourceMap: sourceMap,
    subjectBindingDigest: bindingDigest,
    irDigest: irDigest,
    modelBoundary: modelBoundary,
    completeness: completeness,
    refinement: refinement)
  ExtractionCarrierOutcome(record: record, funcDef: funcDef, hasFuncDef: true)

proc extractNimCarrier*(modulePath, symbolName, source, claimSpecDigest: string;
    binding: JsonNode): ExtractionCarrierOutcome {.raises: [].} =
  extractNimCarrierImpl(modulePath, symbolName, source, claimSpecDigest, binding)

func constructCarrierRecordImpl(funcDef: IRFuncDef; binding: JsonNode;
    modulePath, groundingSymbol, declaredSourceLines, source, modelBoundary: string;
    modelCaveats, nonClaims: seq[string]; replay: ReplayContract;
    claimSpecDigest, language, adapterId: string): ExtractionCarrierOutcome =
  ## Construct an explicit constructed-model carrier record. The model-to-source
  ## boundary, model caveat, and replay contract are mandatory; an extraction
  ## seal is NEVER populated for a constructed carrier.
  let observedBlob = sha256Hex(source)
  var sourceMap = ExtractionSourceMap(language: language, adapterId: adapterId,
    module: modulePath, symbol: groundingSymbol,
    declaredSourceLines: declaredSourceLines, measuredStartLine: 0,
    measuredEndLine: 0, blobSha256: observedBlob)
  let carrierName = funcDef.name
  let bindingProblem = validateDeclaredSubjectBinding(binding)
  if bindingProblem.len > 0:
    return unsupportedOutcome(eucInvalidSubjectBinding, bindingProblem,
      carrierName, sourceMap, "")
  let bindingDigest = declaredSubjectBindingDigest(binding)
  if language.len == 0 or jStrField(binding, "language") != language:
    return unsupportedOutcome(eucInvalidSubjectBinding,
      "constructed carrier language " & language &
      " must match declared binding language " & jStrField(binding, "language"),
      carrierName, sourceMap, bindingDigest)
  let moduleNode = bindingModuleNode(binding, modulePath)
  if moduleNode.isNil:
    return unsupportedOutcome(eucInvalidSubjectBinding,
      "declared binding has no module entry for " & modulePath,
      carrierName, sourceMap, bindingDigest)
  let declaredBlob = jStrField(moduleNode, "blobSha256")
  if declaredBlob != observedBlob:
    return unsupportedOutcome(eucBlobPinMismatch,
      "declared blobSha256 " & declaredBlob & " != measured " & observedBlob,
      carrierName, sourceMap, bindingDigest)
  if not isLowerHexOf(claimSpecDigest, 64):
    return unsupportedOutcome(eucInvalidClaimIdentity,
      "claimSpecDigest must be a 64-hex sha256 identity",
      carrierName, sourceMap, bindingDigest)
  if adapterId.len == 0 or groundingSymbol.len == 0 or carrierName.len == 0:
    return unsupportedOutcome(eucConstructedBoundaryMissing,
      "constructed carrier requires carrierName, adapterId and groundingSymbol",
      carrierName, sourceMap, bindingDigest)
  if modelBoundary.len == 0:
    return unsupportedOutcome(eucConstructedBoundaryMissing,
      "constructed carrier requires an explicit model-to-source boundary",
      carrierName, sourceMap, bindingDigest)
  var caveatsValid = modelCaveats.len > 0
  for c in modelCaveats:
    if c.len == 0: caveatsValid = false
  if not caveatsValid:
    return unsupportedOutcome(eucConstructedCaveatMissing,
      "constructed carrier requires at least one non-empty model caveat",
      carrierName, sourceMap, bindingDigest)
  var nonClaimsValid = nonClaims.len > 0
  for n in nonClaims:
    if n.len == 0: nonClaimsValid = false
  if not nonClaimsValid:
    return unsupportedOutcome(eucConstructedCaveatMissing,
      "constructed carrier requires at least one non-empty non-claim",
      carrierName, sourceMap, bindingDigest)
  var slotsValid = replay.slots.len > 0
  for s in replay.slots:
    if s.len == 0: slotsValid = false
  if replay.templateId.len == 0 or replay.importModule.len == 0 or
      replay.observationKind.len == 0 or not slotsValid:
    return unsupportedOutcome(eucConstructedReplayMissing,
      "constructed carrier requires replay templateId, importModule, observationKind and slots",
      carrierName, sourceMap, bindingDigest)
  let completeness = ExtractionCompleteness(
    translationLossFree: false,
    bindingUniverseComplete: false,
    opaqueExpansionStatus: ConstructedModelOpaqueStatus,
    sourceBindingCount: 0,
    irBindingCount: 0,
    completenessDigest: "")
  let record = ExtractionCarrierRecord(
    schemaVersion: ExtractionCarrierSchemaVersion,
    status: xsConstructed,
    unsupportedCode: eucNone,
    unsupportedDetail: "",
    carrierName: carrierName,
    sourceMap: sourceMap,
    subjectBindingDigest: bindingDigest,
    irDigest: computeIrDigest(funcDef),
    modelBoundary: modelBoundary,
    completeness: completeness,
    refinement: ExtractionRefinementObligation(),
    modelCaveats: modelCaveats,
    nonClaims: nonClaims,
    replay: replay,
    derivedFromExtraction: false,
    derivationDigest: "")
  ExtractionCarrierOutcome(record: record, funcDef: funcDef, hasFuncDef: true)

func constructCarrierRecord*(funcDef: IRFuncDef; binding: JsonNode;
    modulePath, groundingSymbol, declaredSourceLines, source, modelBoundary: string;
    modelCaveats, nonClaims: seq[string]; replay: ReplayContract;
    claimSpecDigest, language, adapterId: string): ExtractionCarrierOutcome {.
    raises: [].} =
  constructCarrierRecordImpl(funcDef, binding, modulePath, groundingSymbol,
    declaredSourceLines, source, modelBoundary, modelCaveats, nonClaims,
    replay, claimSpecDigest, language, adapterId)

func buildExtractedCarrier*(binding: JsonNode; modulePath, symbolName,
    source, modelBoundary, claimSpecDigest: string; measuredStartLine,
    measuredEndLine: int; irDigest: string; sourceBindingCount,
    irBindingCount: int; language, adapterId: string): ExtractionCarrierOutcome =
  ## Assemble an extracted carrier record for a language adapter that has
  ## already attested a loss-free translation and complete binding universe
  ## (the Rust adapter path, ADR-0119 section 7). Declared SubjectBinding
  ## validation, blob-pin verification, the completeness digest, and the
  ## source-ir-correspondence refinement seal use the SAME domain and formulas
  ## as the Nim extraction adapter: the seal is never re-implemented here.
  let observedBlob = sha256Hex(source)
  var sourceMap = ExtractionSourceMap(language: language, adapterId: adapterId,
    module: modulePath, symbol: symbolName, declaredSourceLines: "",
    measuredStartLine: 0, measuredEndLine: 0, blobSha256: observedBlob)
  let bindingProblem = validateDeclaredSubjectBinding(binding)
  if bindingProblem.len > 0:
    return unsupportedOutcome(eucInvalidSubjectBinding, bindingProblem,
      symbolName, sourceMap, "")
  let bindingDigest = declaredSubjectBindingDigest(binding)
  if language.len == 0 or adapterId.len == 0 or
      jStrField(binding, "language") != language:
    return unsupportedOutcome(eucInvalidSubjectBinding,
      "extraction adapter language " & language &
      " must match declared binding language " & jStrField(binding, "language"),
      symbolName, sourceMap, bindingDigest)
  if (language == "nim" and adapterId != NimExtractionAdapterId) or
      (language == "rust" and adapterId != RustExtractionAdapterId):
    return unsupportedOutcome(eucInvalidSubjectBinding,
      "adapterId " & adapterId & " is not the registered adapter for " & language,
      symbolName, sourceMap, bindingDigest)
  let moduleNode = bindingModuleNode(binding, modulePath)
  if moduleNode.isNil:
    return unsupportedOutcome(eucInvalidSubjectBinding,
      "declared binding has no module entry for " & modulePath,
      symbolName, sourceMap, bindingDigest)
  let symbolNode = bindingSymbolNode(moduleNode, symbolName)
  if symbolNode.isNil:
    return unsupportedOutcome(eucInvalidSubjectBinding,
      "declared binding module " & modulePath & " has no symbol " & symbolName,
      symbolName, sourceMap, bindingDigest)
  sourceMap.declaredSourceLines = jStrField(symbolNode, "sourceLines")
  let declaredBlob = jStrField(moduleNode, "blobSha256")
  if declaredBlob != observedBlob:
    return unsupportedOutcome(eucBlobPinMismatch,
      "declared blobSha256 " & declaredBlob & " != measured " & observedBlob,
      symbolName, sourceMap, bindingDigest)
  if not isLowerHexOf(claimSpecDigest, 64):
    return unsupportedOutcome(eucInvalidClaimIdentity,
      "claimSpecDigest must be a 64-hex sha256 identity",
      symbolName, sourceMap, bindingDigest)
  if measuredStartLine < 1 or measuredEndLine < measuredStartLine:
    return unsupportedOutcome(eucParseFailure,
      "measured source span requires start>=1 and end>=start",
      symbolName, sourceMap, bindingDigest)
  sourceMap.measuredStartLine = measuredStartLine
  sourceMap.measuredEndLine = measuredEndLine
  if not isLowerHexOf(irDigest, 64):
    return unsupportedOutcome(eucTranslationLoss,
      "irDigest must be a 64-hex sha256 identity",
      symbolName, sourceMap, bindingDigest)
  if sourceBindingCount < 0 or irBindingCount < 0:
    return unsupportedOutcome(eucBindingUniverseIncomplete,
      "binding counts must be non-negative",
      symbolName, sourceMap, bindingDigest)
  if modelBoundary.len == 0:
    return unsupportedOutcome(eucConstructedBoundaryMissing,
      "extracted carrier requires an explicit model boundary",
      symbolName, sourceMap, bindingDigest)
  let completeness = ExtractionCompleteness(
    translationLossFree: true,
    bindingUniverseComplete: true,
    opaqueExpansionStatus: "none",
    sourceBindingCount: sourceBindingCount,
    irBindingCount: irBindingCount)
  var measured = completeness
  measured.completenessDigest = recomputeCompletenessDigest(completeness)
  let refinement = buildRefinementObligation(claimSpecDigest, bindingDigest,
    sourceMap, irDigest, measured.completenessDigest)
  let record = ExtractionCarrierRecord(
    schemaVersion: ExtractionCarrierSchemaVersion,
    status: xsExtracted,
    unsupportedCode: eucNone,
    unsupportedDetail: "",
    carrierName: symbolName,
    sourceMap: sourceMap,
    subjectBindingDigest: bindingDigest,
    irDigest: irDigest,
    modelBoundary: modelBoundary,
    completeness: measured,
    refinement: refinement)
  ExtractionCarrierOutcome(record: record)

# -- canonical JSON serialization + fail-closed record validation -----------

func extractionCarrierToJson*(record: ExtractionCarrierRecord): JsonNode =
  result = newJObject()
  result["schemaVersion"] = %record.schemaVersion
  result["status"] = %($record.status)
  result["unsupportedCode"] = %($record.unsupportedCode)
  result["unsupportedDetail"] = %record.unsupportedDetail
  result["carrierName"] = %record.carrierName
  result["subjectBindingDigest"] = %record.subjectBindingDigest
  result["irDigest"] = %record.irDigest
  result["modelBoundary"] = %record.modelBoundary
  var sm = newJObject()
  sm["language"] = %record.sourceMap.language
  sm["adapterId"] = %record.sourceMap.adapterId
  sm["module"] = %record.sourceMap.module
  sm["symbol"] = %record.sourceMap.symbol
  sm["declaredSourceLines"] = %record.sourceMap.declaredSourceLines
  sm["measuredStartLine"] = %record.sourceMap.measuredStartLine
  sm["measuredEndLine"] = %record.sourceMap.measuredEndLine
  sm["blobSha256"] = %record.sourceMap.blobSha256
  result["sourceMap"] = sm
  var comp = newJObject()
  comp["translationLossFree"] = %record.completeness.translationLossFree
  comp["bindingUniverseComplete"] = %record.completeness.bindingUniverseComplete
  comp["opaqueExpansionStatus"] = %record.completeness.opaqueExpansionStatus
  comp["sourceBindingCount"] = %record.completeness.sourceBindingCount
  comp["irBindingCount"] = %record.completeness.irBindingCount
  comp["completenessDigest"] = %record.completeness.completenessDigest
  result["completeness"] = comp
  var refn = newJObject()
  refn["schemaVersion"] = %record.refinement.schemaVersion
  refn["kind"] = %record.refinement.kind
  refn["claimSpecDigest"] = %record.refinement.claimSpecDigest
  refn["subjectBindingDigest"] = %record.refinement.subjectBindingDigest
  refn["module"] = %record.refinement.module
  refn["symbol"] = %record.refinement.symbol
  refn["measuredStartLine"] = %record.refinement.measuredStartLine
  refn["measuredEndLine"] = %record.refinement.measuredEndLine
  refn["blobSha256"] = %record.refinement.blobSha256
  refn["irDigest"] = %record.refinement.irDigest
  refn["completenessDigest"] = %record.refinement.completenessDigest
  refn["sealDigest"] = %record.refinement.sealDigest
  result["refinement"] = refn
  result["modelCaveats"] = jsonStringArray(record.modelCaveats)
  result["nonClaims"] = jsonStringArray(record.nonClaims)
  var replay = newJObject()
  replay["templateId"] = %record.replay.templateId
  replay["importModule"] = %record.replay.importModule
  replay["observationKind"] = %record.replay.observationKind
  replay["slots"] = jsonStringArray(record.replay.slots)
  result["replay"] = replay
  result["derivedFromExtraction"] = %record.derivedFromExtraction
  result["derivationDigest"] = %record.derivationDigest

func parseExtractionStatusCode(text: string): Option[ExtractionUnsupportedCode] =
  for code in ExtractionUnsupportedCode:
    if $code == text: return some(code)
  none(ExtractionUnsupportedCode)

func extractionSourceMapProblem(sm: JsonNode; requireMeasured: bool): string =
  if sm.isNil or sm.kind != JObject:
    return "sourceMap object is required"
  let language = jStrField(sm, "language")
  if language != "nim" and language != "rust":
    return "sourceMap.language must be nim or rust"
  if jStrField(sm, "adapterId").len == 0:
    return "sourceMap.adapterId is required"
  if not validRelativeModulePath(jStrField(sm, "module")):
    return "sourceMap.module must be a relative POSIX path"
  if jStrField(sm, "symbol").len == 0:
    return "sourceMap.symbol is required"
  if not jHasStringField(sm, "declaredSourceLines"):
    return "sourceMap.declaredSourceLines string is required"
  if not isLowerHexOf(jStrField(sm, "blobSha256"), 64):
    return "sourceMap.blobSha256 must be 64 lowercase hex"
  let startLine = jIntField(sm, "measuredStartLine")
  let endLine = jIntField(sm, "measuredEndLine")
  if requireMeasured:
    if startLine < 1 or endLine < startLine:
      return "extracted sourceMap requires measuredStartLine>=1 and measuredEndLine>=measuredStartLine"
  else:
    if startLine != 0 or endLine != 0:
      return "non-extracted sourceMap must not claim measured source lines"
  ""

func extractionCompletenessProblem(comp: JsonNode; status: ExtractionStatus): string =
  if comp.isNil or comp.kind != JObject:
    return "completeness object is required"
  if not comp.hasKey("translationLossFree") or not comp.hasKey("bindingUniverseComplete") or
      not comp.hasKey("opaqueExpansionStatus") or not comp.hasKey("sourceBindingCount") or
      not comp.hasKey("irBindingCount") or not comp.hasKey("completenessDigest"):
    return "completeness object is missing required fields"
  let lossFree = jBoolField(comp, "translationLossFree")
  let bindingComplete = jBoolField(comp, "bindingUniverseComplete")
  let opaqueStatus = jStrField(comp, "opaqueExpansionStatus")
  let srcCount = jIntField(comp, "sourceBindingCount")
  let irCount = jIntField(comp, "irBindingCount")
  let digest = jStrField(comp, "completenessDigest")
  if status == xsExtracted or status == xsRefined:
    if not lossFree or not bindingComplete or opaqueStatus != "none":
      return "extracted carrier completeness must be loss-free and binding-complete with no opaque boundary"
    if srcCount < 0 or irCount < 0:
      return "extracted carrier binding counts must be non-negative"
    if not isLowerHexOf(digest, 64):
      return "extracted carrier completenessDigest must be 64 lowercase hex"
    let measured = recomputeCompletenessDigest(ExtractionCompleteness(
      translationLossFree: lossFree, bindingUniverseComplete: bindingComplete,
      opaqueExpansionStatus: opaqueStatus, sourceBindingCount: srcCount,
      irBindingCount: irCount))
    if measured != digest:
      return "extracted carrier completenessDigest mismatch"
    return ""
  if status == xsConstructed:
    if lossFree or bindingComplete or opaqueStatus != ConstructedModelOpaqueStatus or
        srcCount != 0 or irCount != 0 or digest.len != 0:
      return "constructed carrier completeness must declare constructed-model and no extraction measurements"
    return ""
  if lossFree or bindingComplete or opaqueStatus.len > 0 or srcCount != 0 or
      irCount != 0 or digest.len != 0:
    return "unsupported carrier completeness must be empty"
  ""

func extractionRefinementProblem(refn: JsonNode; root: JsonNode;
    status: ExtractionStatus): string =
  if refn.isNil or refn.kind != JObject:
    return "refinement object is required"
  let requiredKeys = ["schemaVersion", "kind", "claimSpecDigest",
    "subjectBindingDigest", "module", "symbol", "measuredStartLine",
    "measuredEndLine", "blobSha256", "irDigest", "completenessDigest",
    "sealDigest"]
  for key in requiredKeys:
    if not refn.hasKey(key):
      return "refinement is missing required field " & key
  let schema = jStrField(refn, "schemaVersion")
  let seal = jStrField(refn, "sealDigest")
  if status == xsConstructed or status == xsUnsupported:
    if seal.len != 0 or schema.len != 0 or jStrField(refn, "kind").len != 0 or
        jStrField(refn, "claimSpecDigest").len != 0 or
        jStrField(refn, "irDigest").len != 0:
      return "constructed/unsupported carrier must not carry an extraction refinement or seal"
    return ""
  if schema != ExtractionRefinementSchemaVersion:
    return "refinement schemaVersion mismatch"
  if jStrField(refn, "kind") != ExtractionRefinementKind:
    return "refinement kind mismatch"
  if not isLowerHexOf(jStrField(refn, "claimSpecDigest"), 64):
    return "refinement claimSpecDigest must be 64 lowercase hex"
  if jStrField(refn, "subjectBindingDigest") != jStrField(root, "subjectBindingDigest"):
    return "refinement subjectBindingDigest does not match the record"
  let sm = jObjField(root, "sourceMap")
  if jStrField(refn, "module") != jStrField(sm, "module") or
      jStrField(refn, "symbol") != jStrField(sm, "symbol") or
      jIntField(refn, "measuredStartLine") != jIntField(sm, "measuredStartLine") or
      jIntField(refn, "measuredEndLine") != jIntField(sm, "measuredEndLine") or
      jStrField(refn, "blobSha256") != jStrField(sm, "blobSha256"):
    return "refinement source-map fields do not match the record"
  if jStrField(refn, "irDigest") != jStrField(root, "irDigest"):
    return "refinement irDigest does not match the record"
  let comp = jObjField(root, "completeness")
  if jStrField(refn, "completenessDigest") != jStrField(comp, "completenessDigest"):
    return "refinement completenessDigest does not match the record"
  let fields = refinementFieldsJson(schema, jStrField(refn, "kind"),
    jStrField(refn, "claimSpecDigest"), jStrField(refn, "subjectBindingDigest"),
    jStrField(refn, "module"), jStrField(refn, "symbol"),
    jIntField(refn, "measuredStartLine"), jIntField(refn, "measuredEndLine"),
    jStrField(refn, "blobSha256"), jStrField(refn, "irDigest"),
    jStrField(refn, "completenessDigest"))
  if not isLowerHexOf(seal, 64) or refinementSealForFields(fields) != seal:
    return "refinement sealDigest mismatch"
  ""

func extractionReplayProblem(replay: JsonNode; status: ExtractionStatus): string =
  if replay.isNil or replay.kind != JObject:
    return "replay object is required"
  let templateId = jStrField(replay, "templateId")
  let importModule = jStrField(replay, "importModule")
  let observationKind = jStrField(replay, "observationKind")
  let slots = jArrField(replay, "slots")
  if status == xsConstructed:
    if templateId.len == 0 or importModule.len == 0 or observationKind.len == 0:
      return "constructed carrier requires replay templateId, importModule and observationKind"
    if slots.isNil or slots.len < 1:
      return "constructed carrier requires replay slots"
    for i in 0 ..< slots.len:
      if slots[i].kind != JString or slots[i].getStr("").len == 0:
        return "constructed carrier replay slots must be non-empty strings"
    return ""
  if templateId.len != 0 or importModule.len != 0 or observationKind.len != 0 or
      not slots.isNil and slots.len != 0:
    return "non-constructed carrier must not carry a replay contract"
  ""

func extractionCarrierRecordProblemImpl(node: JsonNode): string =
  if node.isNil or node.kind != JObject:
    return "extraction carrier record must be a JSON object"
  if jStrField(node, "schemaVersion") != ExtractionCarrierSchemaVersion:
    return "schemaVersion must be " & ExtractionCarrierSchemaVersion
  let statusText = jStrField(node, "status")
  var status: ExtractionStatus
  var statusOk = false
  for candidate in ExtractionStatus:
    if $candidate == statusText:
      status = candidate
      statusOk = true
  if not statusOk:
    return "status must be extracted, constructed, refined or unsupported"
  let codeText = jStrField(node, "unsupportedCode")
  let parsedCode = parseExtractionStatusCode(codeText)
  if parsedCode.isNone:
    return "unsupportedCode is not a known extraction reason code"
  let code = parsedCode.get
  let detail = jStrField(node, "unsupportedDetail")
  if status == xsUnsupported:
    if code == eucNone:
      return "unsupported carrier must name a non-none unsupportedCode"
    if detail.len == 0:
      return "unsupported carrier must carry an unsupportedDetail"
  else:
    if code != eucNone:
      return "non-unsupported carrier must set unsupportedCode to none"
  for key in ["carrierName", "subjectBindingDigest", "irDigest", "modelBoundary",
      "sourceMap", "completeness", "refinement", "modelCaveats", "nonClaims",
      "replay", "derivedFromExtraction", "derivationDigest"]:
    if not node.hasKey(key):
      return "record is missing required field " & key
  let sm = jObjField(node, "sourceMap")
  let requireMeasured = status == xsExtracted or status == xsRefined
  let smProblem = extractionSourceMapProblem(sm, requireMeasured)
  if smProblem.len > 0: return smProblem
  let comp = jObjField(node, "completeness")
  let compProblem = extractionCompletenessProblem(comp, status)
  if compProblem.len > 0: return compProblem
  let refn = jObjField(node, "refinement")
  let refProblem = extractionRefinementProblem(refn, node, status)
  if refProblem.len > 0: return refProblem
  let replay = jObjField(node, "replay")
  let replayProblem = extractionReplayProblem(replay, status)
  if replayProblem.len > 0: return replayProblem
  let caveats = jArrField(node, "modelCaveats")
  let nonClaims = jArrField(node, "nonClaims")
  let carrierName = jStrField(node, "carrierName")
  let bindingDigest = jStrField(node, "subjectBindingDigest")
  let irDigest = jStrField(node, "irDigest")
  let boundary = jStrField(node, "modelBoundary")
  let derived = jBoolField(node, "derivedFromExtraction")
  let derivationDigest = jStrField(node, "derivationDigest")
  if status == xsUnsupported:
    if bindingDigest.len > 0 and not isLowerHexOf(bindingDigest, 64):
      return "unsupported carrier subjectBindingDigest must be empty or 64 lowercase hex"
    if irDigest.len != 0 or boundary.len != 0 or derived or derivationDigest.len != 0:
      return "unsupported carrier must not carry an IR digest, boundary, or derivation"
    if not isNonEmptyStringArray(caveats, false) or not isNonEmptyStringArray(nonClaims, false):
      return "unsupported carrier caveats/nonClaims must be arrays of non-empty strings"
    return ""
  if carrierName.len == 0:
    return "carrierName is required"
  if not isLowerHexOf(bindingDigest, 64):
    return "subjectBindingDigest must be 64 lowercase hex"
  if not isLowerHexOf(irDigest, 64):
    return "irDigest must be 64 lowercase hex"
  if boundary.len == 0:
    return "modelBoundary is required"
  if status == xsConstructed:
    let caveatProblem = stringArrayProblem(caveats, "modelCaveats", 1)
    if caveatProblem.len > 0: return caveatProblem
    let nonClaimProblem = stringArrayProblem(nonClaims, "nonClaims", 1)
    if nonClaimProblem.len > 0: return nonClaimProblem
    if derived or derivationDigest.len != 0:
      return "constructed carrier must not claim derivedFromExtraction"
    return ""
  if caveats.len != 0:
    return "extracted/refined carrier must not carry modelCaveats"
  if not isNonEmptyStringArray(nonClaims, false):
    return "nonClaims must be an array of non-empty strings"
  if status == xsExtracted:
    if derived or derivationDigest.len != 0:
      return "extracted carrier must not claim a derivation"
    return ""
  if not derived or not isLowerHexOf(derivationDigest, 64):
    return "refined carrier requires derivedFromExtraction=true and 64-hex derivationDigest"
  ""

func extractionCarrierRecordProblem*(node: JsonNode): string =
  extractionCarrierRecordProblemImpl(node)

{.pop.}
