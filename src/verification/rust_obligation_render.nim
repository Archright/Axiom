import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}

## Rust obligation → Lean renderer + extraction-bounded claim gate primitives
## (feat/rust-subject-v1, Phase 2-E — plan 정정 14).
##
## This module is the Rust lane's counterpart of the Nim lane's rendering
## discipline in `verification/obligation/canonical_verification.nim`
## (renderLeanForFuncDef). It reuses the Nim lane's lowering functions
## VERBATIM (`lowerIRExprToLean`, `lowerPostconditionToLean`,
## `irTypeToLeanTy`, `containsIdentToken`) so the proposition/theorem
## structure is byte-for-byte the same template family — def + one I6
## theorem closed by `intro … / unfold … / omega`. Nothing here free-composes
## Lean text: the ONLY inputs are the shared Rust canonical, its wire digest,
## and the caller's spec postcondition; every Lean token the kernel sees is
## emitted by the fixed template below.
##
## Closed template family (the ONLY shape this module can emit, and the only
## shape the mint gate admits for a Rust success certificate):
##
##   def <f> : Int → … → Int :=
##   fun p1 … pn => <lowered body>
##
##   theorem <f>_post :
##   ∀ (p1 : Int) …, <pre₁> → … → <post[result := (<f> p1 … pn)]> := by
##   intro p1 … pn h0 … h(k-1)
##   unfold <f>            (only when the proposition references the def)
##   omega
##
## Width discipline (docs/spec/rust_certified_subset.md §1 — the two
## conditions are generated with DIFFERENT origins and never conflated):
##   1. Type-derived range per integer param — `0 ≤ p ∧ p < 2^width`
##      (origin aoTypeDerived, mechanically from the canonical's recorded
##      Rust type — the source the IR type system lost).
##   2. Caller overflow obligation per `+` node — `(lhs + rhs) < 2^width`
##      (origin aoCallerObligation; plain `+` is admitted only where this is
##      discharged). Collected from the INLINED body, deduplicated in
##      first-occurrence order.
##
## SSA let-inlining: `rustCanonicalToIr` represents intermediate places as
## `irLet` (single-assignment, SSA-fresh). The Nim lane's lowering fails
## closed on `irLet`, so this module first inlines the lets (acyclic by the
## single-assignment invariant — substitution is total and terminating).
## Inlining preserves semantics exactly and keeps the rendered body inside
## the Nim lane's bounded subset.
##
## Extraction-bounded claim gate: `RustBoundedClaim` + `rustBoundedClaimRefusal`
## are the mint-time checks consumed by cert_writer.nim. A Rust success
## certificate may only carry claims whose accepted Lean artifact is a member
## of the template family above (skeleton allowlist), whose persisted
## proposition is byte-identical to the accepted source's proposition, and
## whose proposition ↔ obligation ↔ RustCanonical digests co-bind. The
## extractor-identity check (`rustExtractorIdentityRefusal`) mirrors the KAA
## mint-time fingerprint refusal (kernel_acceptance_authority.nim): the
## recorded extractor identity must equal the CURRENT pinned reference
## extractor's measured identity — a swapped/overridden extractor between
## extraction and mint refuses issuance.

import std/[options, sets, os, strutils]

import core/axiom_pragmas
import core/crypto/hash_kernel
import core/trusted/axiom_ir
import core/trusted/axiom_ir_helpers
import core/trusted/rust_canonical
import core/trusted/assurance_profile
import core/trusted/claim_authority
import core/trusted/evidence_calculus
import core/trusted/evidence_capture
import core/trusted/semantic_profile
import core/trusted/specification_artifact
import core/utils/repo_root
import verification/obligation/canonical_verification
import verification/obligation/obligation_types
import verification/rust_extraction_agreement

const RustBoundedTemplateVersion* = "axiom.rust.bounded-template/1"
  ## Version tag folded into every skeleton hash — a template change is a
  ## family cutover (old claims stop verifying at mint instead of silently
  ## passing under the new shape).

# ---------------------------------------------------------------------------
# SSA let-inlining (Rust derivation shapes)
# ---------------------------------------------------------------------------

# `inlineLets` (and its private `substVar`) live beside the derivation they
# inline — rust_extraction_agreement.nim (the renderer imports that module,
# so the public surface of THIS module is unchanged).
export rust_extraction_agreement.inlineLets

func collectAddNodes*(e: IRExpr; acc: var seq[IRExpr]) {.raises: [].} =
  ## First-occurrence-order collection of every `boAdd` node (the plain `+`
  ## the checked-add collapse produced) — each one owes a caller overflow
  ## obligation.
  if e.isNil:
    return
  case e.kind
  of irBinOp:
    if e.binOp == boAdd:
      acc.add(e)
    collectAddNodes(e.binLhs, acc)
    collectAddNodes(e.binRhs, acc)
  of irIf:
    collectAddNodes(e.ifCond, acc)
    collectAddNodes(e.ifThen, acc)
    collectAddNodes(e.ifElse, acc)
  of irUnaryOp:
    collectAddNodes(e.unaryArg, acc)
  else:
    discard

# ---------------------------------------------------------------------------
# Template skeleton classification + allowlist
# ---------------------------------------------------------------------------

func rustTemplateSkeleton*(leanSource: string): string {.raises: [].} =
  ## Classify the source line-by-line against the closed template grammar and
  ## return the skeleton token string — or "" when ANY line is outside the
  ## family (unknown declaration, unknown tactic, extra content). Subject
  ## tokens (names, body, proposition) are abstracted away by the
  ## classification; only the TEMPLATE SHAPE remains.
  if leanSource.len == 0:
    return ""
  var defName = ""
  var afterLemma = false
  var zeroParamDef = false
  var toks: seq[string] = @[]
  for rawLine in leanSource.splitLines():
    let line = rawLine.strip()
    if line.len == 0:
      continue
    if line.startsWith("def ") and line.endsWith(":="):
      let rest = line["def ".len .. ^1]
      let nameEnd = rest.find(' ')
      if nameEnd <= 0:
        return ""
      defName = rest[0 ..< nameEnd]
      afterLemma = false
      # v2.13 (issue #1731): a zero-parameter def header carries no arrow
      # (`def f : Int :=`); its single body line is classified as `zeroBody`.
      zeroParamDef = not line.contains("→")
      toks.add("def")
    elif zeroParamDef and defName.len > 0:
      toks.add("zeroBody")
      zeroParamDef = false
    elif line.startsWith("def ") and line.contains("_go : "):
      let rest = line["def ".len .. ^1]
      let nameEnd = rest.find(' ')
      if nameEnd <= 0:
        return ""
      let goName = rest[0 ..< nameEnd]
      if not goName.endsWith("_go") or goName.len <= 3:
        return ""
      defName = goName[0 ..< goName.len - 3]
      toks.add("goDef")
    elif line.startsWith("fun ") and line.contains(" => ") and defName.len > 0:
      toks.add("fun")
    elif line == "theorem " & defName & "_post :" and defName.len > 0:
      toks.add("thm")
    elif line == "private theorem " & defName & "_post :" and defName.len > 0:
      # v1.95 (issue #983): the callee contract theorem of the compositional
      # template, `private` so the wrapper's `theorem <wrapper>_post` stays the
      # artifact's sole observable theorem (the receipt identity).
      toks.add("privThm")
      afterLemma = true
    elif line.startsWith("exact ") and defName.len > 0 and
        line.contains("_post "):
      # v1.95 (issue #983): the compositional discharge line
      # `exact <callee>_post <arg>* <hyp>*`: the applied theorem must be a
      # `_post` contract name and every token an identifier.
      let parts = line.splitWhitespace()
      if parts.len < 2 or not parts[1].endsWith("_post") or
          parts[1].len <= "_post".len:
        return ""
      for k in 1 ..< parts.len:
        for c in parts[k]:
          if c notin {'A'..'Z', 'a'..'z', '0'..'9', '_'}:
            return ""
      toks.add("exactPost")
    elif line.startsWith("have hgo : ") and line.endsWith(" := by"):
      toks.add("haveGo")
    elif afterLemma and line.endsWith(" := by") and defName.len > 0:
      # the lemma proposition line (v1.95 compositional callee contract)
      toks.add("lemmaProp")
      afterLemma = false
    elif line.endsWith(" := by") and defName.len > 0:
      toks.add("prop")
    elif line == "intro k":
      toks.add("introK")
    elif line.startsWith("intro ") and defName.len > 0:
      toks.add("intro")
    elif line == "unfold " & defName and defName.len > 0:
      toks.add("unfold")
    elif line == "omega":
      toks.add("omega")
    elif line == "| zero =>":
      toks.add("zero")
    elif line == "| succ j ih =>":
      toks.add("succ")
    elif line.startsWith("| ") and line.contains(" => "):
      toks.add("goEq")
    elif line == "induction k with":
      toks.add("induction")
    elif line == "simp only [" & defName & "_go]":
      toks.add("simpGo")
    elif line == "grind":
      toks.add("grind")
    elif line.startsWith("exact hgo ") and line.endsWith(" (by grind)"):
      toks.add("exactGo")
    else:
      return ""  # ANY other line is outside the closed family
  toks.join(";")

func rustBoundedTemplateFamilyHashes*(): seq[string] {.raises: [].} =
  ## The closed allowlist: every skeleton the renderer can emit. A Rust mint
  ## is refused unless the accepted artifact's skeleton hash is IN this set.
  let skeletons = [
    "def;fun;thm;prop;intro;unfold;omega",   # params + pres + result-bound post
    "def;fun;thm;prop;intro;omega",          # params + pres, result-free post
    "def;fun;thm;prop;unfold;omega",         # params, no pres, result-bound post
    "def;fun;thm;prop;omega",                # params, no pres, result-free post
    # v1.91 (issue #985): the bounded loop / structural recursion family:
    # go helper def + two equations + wrapper def + induction theorem.
    "goDef;goEq;goEq;def;fun;thm;prop;intro;unfold;haveGo;introK;" &
      "induction;zero;intro;simpGo;grind;succ;intro;simpGo;grind;exactGo",
    # v1.95 (issue #983): the interprocedural compositional family: callee
    # def + callee contract lemma + wrapper def + wrapper theorem discharged
    # by the callee lemma application.
    "def;fun;privThm;lemmaProp;intro;unfold;omega;def;fun;thm;prop;intro;" &
      "unfold;exactPost",
    # v2.13 (issue #1731): the zero-parameter / const family: a zero-param def
    # (`def f : Int :=\n  <body>`) with no fun binder and no intro line (or an
    # intro line when a zero-parameter precondition is present).
    "def;zeroBody;thm;prop;unfold;omega",
    "def;zeroBody;thm;prop;omega",
    "def;zeroBody;thm;prop;intro;unfold;omega",
    "def;zeroBody;thm;prop;intro;omega",
  ]
  for s in skeletons:
    result.add(sha256Hex(RustBoundedTemplateVersion & "|" & s))

func rustTemplateSkeletonHash*(leanSource: string): string {.raises: [].} =
  ## The skeleton hash of a source — "" when the source is outside the family.
  let skeleton = rustTemplateSkeleton(leanSource)
  if skeleton.len == 0:
    return ""
  sha256Hex(RustBoundedTemplateVersion & "|" & skeleton)

func rustTemplateInFamily*(leanSource: string): bool {.raises: [].} =
  ## Allowlist membership test (the mint gate's shape check).
  let h = rustTemplateSkeletonHash(leanSource)
  h.len > 0 and h in rustBoundedTemplateFamilyHashes()

func rustPropositionFromSource*(leanSource: string): string {.raises: [].} =
  ## Extract the proposition text (the theorem body line, " := by" stripped)
  ## from a family-shaped source; "" when the shape does not match. The mint
  ## gate requires this to equal the persisted proposition byte-for-byte.
  ## v1.95 (issue #983): the LAST `<def>_post` proposition wins — the
  ## compositional template carries the callee contract as a `lemma` and the
  ## wrapper as the (last) `theorem`; single-theorem sources are unchanged.
  var defName = ""
  var afterTheorem = false
  var propText = ""
  for rawLine in leanSource.splitLines():
    let line = rawLine.strip()
    if line.len == 0:
      continue
    if line.startsWith("def ") and line.endsWith(":="):
      let rest = line["def ".len .. ^1]
      let nameEnd = rest.find(' ')
      if nameEnd <= 0:
        return ""
      defName = rest[0 ..< nameEnd]
    elif line.startsWith("def ") and line.contains("_go : "):
      let rest = line["def ".len .. ^1]
      let nameEnd = rest.find(' ')
      if nameEnd <= 0:
        return ""
      let goName = rest[0 ..< nameEnd]
      if not goName.endsWith("_go") or goName.len <= 3:
        return ""
      defName = goName[0 ..< goName.len - 3]
    elif line == "theorem " & defName & "_post :" and defName.len > 0:
      afterTheorem = true  # the proposition is the NEXT non-empty line
    elif afterTheorem and line.endsWith(" := by"):
      propText = line[0 ..< line.len - " := by".len]
      afterTheorem = false
  propText

# ---------------------------------------------------------------------------
# Width conditions — the two-origin precondition set (rust_certified_subset §1)
# ---------------------------------------------------------------------------

type RustWidthPrecondition* = object
  origin*: AssumptionOrigin
  pred*: IRExpr
    ## A precondition IRExpr over the function parameters (Int domain).

func widthBound(widthBits: int): Option[int64] {.raises: [].} =
  ## 2^widthBits for the closed width set (8/32); none marks "not
  ## representable" — width 64 has no 2^64 bound in the int64 literal domain
  ## (the width-64 forms bound at 2^64−1 instead, a different shape; the
  ## canonical validator already admits only 8/32/64 unsigned integers, so
  ## this remains defense in depth, fail-closed).
  case widthBits
  of 8: some(256'i64)
  of 32: some(4294967296'i64)
  else: none(int64)

func rustTypeRangePrecondition*(paramName: string; ty: RustType):
    RustWidthPrecondition {.raises: [].} =
  ## Condition 1 — type-derived range `0 ≤ p ∧ p < 2^width`, origin
  ## aoTypeDerived (mechanically from the recorded Rust type).
  ## Width-64 (v1.2): the two-part literal form carries the 2^64−1 ceiling,
  ## so the hypothesis is the honest FULL range
  ## `0 ≤ p ∧ p ≤ 18446744073709551615` — the v1.1 lower-bound-only shape is
  ## retired with the wall that forced it. Full-width '+' no longer refuses
  ## upstream either: the caller obligation discharges in the closed-form
  ## equivalent `lhs + rhs ≤ 18446744073709551615` (rustOverflowPrecondition).
  let bv = irTypeBitVec64()
  if ty.widthBits == 64:
    return RustWidthPrecondition(
      origin: aoTypeDerived,
      pred: irAnd(irLe(irLit(0), irVar(paramName, bv)),
                  irLe(irVar(paramName, bv), irLitU64(u64DomainHigh))))
  RustWidthPrecondition(
    origin: aoTypeDerived,
    pred: irAnd(irLe(irLit(0), irVar(paramName, bv)),
                irLt(irVar(paramName, bv),
                     irLit(widthBound(ty.widthBits).get(0'i64)))))

func rustOverflowPrecondition*(addNode: IRExpr; subjectWidthBits: int):
    RustWidthPrecondition {.raises: [].} =
  ## Condition 2 — caller overflow obligation, origin aoCallerObligation.
  ## `addNode` must be a `boAdd` node of the INLINED body (its operand
  ## sub-expressions are reused verbatim). 8/32: `(lhs + rhs) < 2^width`.
  ## 64 (v1.2): the closed-form equivalent `(lhs + rhs) ≤ 2^64−1` —
  ## mathematically exact over Int (omega-closable), and deliberately NOT a
  ## wrapping BV64 addition (which would be trivially bounded — theater).
  doAssert addNode.kind == irBinOp and addNode.binOp == boAdd
  if subjectWidthBits == 64:
    return RustWidthPrecondition(
      origin: aoCallerObligation,
      pred: irLe(irAdd(addNode.binLhs, addNode.binRhs),
                 irLitU64(u64DomainHigh)))
  let bound = widthBound(subjectWidthBits).get(0'i64)
  RustWidthPrecondition(
    origin: aoCallerObligation,
    pred: irLt(irAdd(addNode.binLhs, addNode.binRhs), irLit(bound)))

func subjectWidthBits(canonical: RustCanonical): int {.raises: [].} =
  ## The subject-uniform width: the maximum integer width among the recorded
  ## param/return types (v1 subjects are width-uniform per the canonical's
  ## closed type set; the max keeps a mixed-shape honest rather than guessed).
  result = 0
  for p in canonical.params:
    if p.ty.kind == rtyInt and p.ty.widthBits > result:
      result = p.ty.widthBits
  if canonical.retType.kind == rtyInt and canonical.retType.widthBits > result:
    result = canonical.retType.widthBits

func buildWidthPreconditions*(canonical: RustCanonical; body: IRExpr):
    seq[RustWidthPrecondition] {.raises: [].} =
  ## The full two-origin precondition set: one type-derived range per integer
  ## param (width 64 → full range ≤ 2^64−1 — see rustTypeRangePrecondition),
  ## then one deduplicated caller overflow obligation per distinct `+` node
  ## of the inlined body (dedup by canonical predicate text, first-occurrence
  ## order — the inlined mutant body repeats its inner add). Width 64 emits
  ## the closed-form obligation `(lhs+rhs) ≤ 2^64−1` — representable since
  ## the v1.2 two-part literal form, so a body containing `+` no longer
  ## refuses here. Widths outside the closed set still yield NO precondition
  ## set (nothing can soundly restore them — this refusal is the
  ## defense-in-depth mirror, never the primary gate).
  let width = subjectWidthBits(canonical)
  for p in canonical.params:
    if p.ty.kind == rtyInt:
      if p.ty.widthBits notin {8, 32, 64}:
        return @[]  # width outside the closed set — no precondition can restore it
      result.add(rustTypeRangePrecondition(p.name, p.ty))
    elif p.ty.kind == rtyBool:
      # v1.3 bool-expression row: the Int 0/1 embedding's domain.
      let bv = irTypeBitVec64()
      result.add(RustWidthPrecondition(
        origin: aoTypeDerived,
        pred: irAnd(irLe(irLit(0), irVar(p.name, bv)),
                    irLt(irVar(p.name, bv), irLit(2)))))
    elif p.ty.kind in {rtyRef, rtyAdt, rtyFloat, rtyArray}:
      # v1.7/v1.8 opaque token domains (issues #977/#984); v2.24 (issue
      # #1784) adds the rtyArray opaque token domain: width-64 range, identity
      # only, NO element semantics until the element-reads slice.
      result.add(rustTypeRangePrecondition(p.name, p.ty))
  var adds: seq[IRExpr] = @[]
  collectAddNodes(body, adds)
  if adds.len == 0:
    return
  if width == 0 or (width != 64 and widthBound(width).isNone):
    return @[]  # '+' present but no dischargeable bound form for this width — refuse
  var seen: seq[string] = @[]
  for node in adds:
    let pre = rustOverflowPrecondition(node, width)
    let canon = canonicalizePredicate(pre.pred)
    if canon notin seen:
      seen.add(canon)
      result.add(pre)

# ---------------------------------------------------------------------------
# The renderer — closed template family, reusing the Nim lane's lowering
# ---------------------------------------------------------------------------

type RustObligationRender* = object
  ok*: bool
  reason*: string              ## refusal reason when not ok (fail-closed "")
  obligationId*: string        ## C4 identity (computeObligationId) of the obligation
  proposition*: string         ## the full Lean proposition (theorem body text)
  leanSource*: string          ## the rendered Lean 4 artifact
  templateHash*: string        ## skeleton hash — member of the family allowlist
  obligationDigest*: string    ## H(rustCanonicalDigest | proposition | leanSource)

type RustLoopContract* = object
  ## v1.91 (issue #985): the sidecar loop contract for a function whose
  ## derived body contains a bounded loop (irLoop). The loop invariant and
  ## the decreasing fuel ranking are USER-DECLARED sidecar obligations over
  ## the function parameters and the loop-carried state variables; the
  ## renderer never synthesises them. `invariant` is a bool Prop over the
  ## parameters and loop variables; `fuel` is an integer expression over the
  ## same names that strictly decreases on every iteration under the guard
  ## (the induction measure `k` equals `fuel` at every state).
  invariant*: IRExpr
  fuel*: IRExpr

type RustCalleeContract* = object
  ## v1.95 (issue #983): the certified contract of ONE inner free function a
  ## straight-line wrapper calls (the compositional template input). `canonical`
  ## is the callee's own canonical (a same-document certified function: closed
  ## signature, straight-line Int-valued body, no nested call); `post` is the
  ## callee's declared postcondition IR (its sidecar `post`). The renderer
  ## re-validates and re-renders the callee itself — nothing here is trusted
  ## text — and discharges the wrapper's call with the callee's contract lemma.
  canonical*: RustCanonical
  post*: IRExpr

func safeLeanIdent(name: string): bool {.raises: [].} =
  ## v1.95 (issue #983): a Lean identifier safe to emit bare (ASCII letters,
  ## digits, underscore, not starting with a digit).
  if name.len == 0:
    return false
  if name[0] notin {'A'..'Z', 'a'..'z', '_'}:
    return false
  for c in name:
    if c notin {'A'..'Z', 'a'..'z', '0'..'9', '_'}:
      return false
  true

func calleeLeanName(canonical: RustCanonical; calleeKey: string): string {.raises: [].} =
  ## v1.95 (issue #983): the Lean def/lemma name of a callee contract inside
  ## the compositional template: the closed structured callee key with every
  ## non-identifier character folded to `_` (`probe983::add_one::<u8>` ->
  ## `probe983__add_one__u8`). Always a safe Lean identifier (the key is
  ## validated by isSupportedRustCallCallee).
  var n = ""
  var prevSep = false
  for c in calleeKey:
    if c in {'A'..'Z', 'a'..'z', '0'..'9', '_'}:
      n.add(c)
      prevSep = false
    else:
      if not prevSep:
        n.add('_')
      prevSep = true
  while n.endsWith("_"):
    n = n[0 ..< n.len - 1]
  if n.len == 0 or n[0] notin {'A'..'Z', 'a'..'z', '_'}:
    n = "callee_" & n
  if n == canonical.funcName:
    n = n & "_callee"
  n

func lowerIrCallCallee(e: IRExpr; names: HashSet[string]; calleeKey: string;
    calleeLean: string): string {.raises: [].} =
  ## v1.95 (issue #983): lower an IRExpr to the Lean wrapper body term: the
  ## straight-line subset plus exactly the application of the one callee
  ## (`irCall` whose raw name equals `calleeKey`, every argument a lowered
  ## parameter term; emitted under the folded Lean def name `calleeLean`).
  ## "" = outside the subset.
  if e.isNil:
    return ""
  if e.kind == irCall:
    if e.callName != calleeKey or e.callArgs.len == 0:
      return ""
    var term = "(" & calleeLean
    for a in e.callArgs:
      let at = lowerIRExprToLean(a, names)
      if at.len == 0:
        return ""
      term.add(" " & at)
    term.add(")")
    return term
  if e.kind == irBinOp and e.binOp == boAdd:
    let l = lowerIrCallCallee(e.binLhs, names, calleeKey, calleeLean)
    let r = lowerIrCallCallee(e.binRhs, names, calleeKey, calleeLean)
    if l.len == 0 or r.len == 0:
      return ""
    return "(" & l & " + " & r & ")"
  lowerIRExprToLean(e, names)

func exprHasLoop(e: RustExpr): bool {.raises: [].} =
  if e == nil: return false
  case e.kind
  of rexLoop: true
  of rexBinaryOp: exprHasLoop(e.lhs) or exprHasLoop(e.rhs)
  of rexIte: exprHasLoop(e.cond) or exprHasLoop(e.thenExpr) or
      exprHasLoop(e.elseExpr)
  of rexNot: exprHasLoop(e.notArg)
  else: false

func exprHasRecCall(e: RustExpr): bool {.raises: [].} =
  if e == nil: return false
  case e.kind
  of rexRecCall: true
  of rexBinaryOp: exprHasRecCall(e.lhs) or exprHasRecCall(e.rhs)
  of rexIte: exprHasRecCall(e.cond) or exprHasRecCall(e.thenExpr) or
      exprHasRecCall(e.elseExpr)
  of rexNot: exprHasRecCall(e.notArg)
  else: false

func findRecCallExpr(e: RustExpr): RustExpr {.raises: [].} =
  ## Locate the structural self-call node inside a collapsed expression tree
  ## (the measured `if n == 0 { base } else { ... rec(n - 1) ... }` shape
  ## nests rexRecCall under the base-branch ite / binop, not at the root).
  if e == nil:
    return nil
  case e.kind
  of rexRecCall:
    result = e
  of rexBinaryOp:
    result = findRecCallExpr(e.lhs)
    if result == nil:
      result = findRecCallExpr(e.rhs)
  of rexIte:
    result = findRecCallExpr(e.cond)
    if result == nil:
      result = findRecCallExpr(e.thenExpr)
    if result == nil:
      result = findRecCallExpr(e.elseExpr)
  of rexNot:
    result = findRecCallExpr(e.notArg)
  else:
    discard

func canonicalCollapsedExpr(c: RustCanonical): RustExpr {.raises: [].} =
  ## The single rrvExpr assignment of a collapsed canonical body (or nil).
  for st in c.body:
    if st.kind == rskAssign and st.rvalue.kind == rrvExpr:
      return st.rvalue.expr
  nil

func usesHeapSymbol(e: IRExpr): bool {.raises: [].} =
  ## v1.83 (issue #986): true iff the expression mentions the uninterpreted
  ## heap-handle symbols heapLen / heapIsEmpty.
  if e.isNil:
    return false
  case e.kind
  of irCall:
    if e.callName == "heapLen" or e.callName == "heapIsEmpty":
      return true
    for a in e.callArgs:
      if usesHeapSymbol(a): return true
    false
  of irBinOp: usesHeapSymbol(e.binLhs) or usesHeapSymbol(e.binRhs)
  of irUnaryOp: usesHeapSymbol(e.unaryArg)
  of irIf: usesHeapSymbol(e.ifCond) or usesHeapSymbol(e.ifThen) or
      usesHeapSymbol(e.ifElse)
  else: false

func boundPostSymbols(postText, funcName: string;
                      symbols: seq[string]): string {.raises: [].} =
  ## v1.83 (issue #986) / v2.20 (issue #1731): bind the uninterpreted
  ## function symbols (heapLen/heapIsEmpty and/or typed field selectors) into
  ## every application of the lowered def inside the proposition:
  ## "(<f> p1 ..)" -> "(<f> s1 s2 .. p1 ..)".
  if symbols.len == 0:
    return postText
  var repl = "(" & funcName
  for sym in symbols:
    repl.add(" " & sym)
  repl.add(" ")
  postText.replace("(" & funcName & " ", repl)

func isFieldSelectorCallName(name: string): bool {.inline, raises: [].} =
  ## v2.20 (issue #1731): true iff the irCall name is a typed field-selector
  ## key (`fieldSel|<owner>|<field>`). The renderer binds each distinct key as
  ## a Lean-safe `Int -> Int` function binder.
  name.startsWith(rustFieldSelectorPrefix & "|")

func collectFieldSelectorKeys(e: IRExpr; acc: var seq[string]) {.raises: [].} =
  ## First-occurrence-order distinct typed field-selector keys of one IR tree.
  if e.isNil:
    return
  case e.kind
  of irCall:
    if isFieldSelectorCallName(e.callName) and e.callName notin acc:
      acc.add(e.callName)
    for a in e.callArgs:
      collectFieldSelectorKeys(a, acc)
  of irBinOp:
    collectFieldSelectorKeys(e.binLhs, acc)
    collectFieldSelectorKeys(e.binRhs, acc)
  of irUnaryOp:
    collectFieldSelectorKeys(e.unaryArg, acc)
  of irIf:
    collectFieldSelectorKeys(e.ifCond, acc)
    collectFieldSelectorKeys(e.ifThen, acc)
    collectFieldSelectorKeys(e.ifElse, acc)
  of irLet:
    collectFieldSelectorKeys(e.letVal, acc)
    collectFieldSelectorKeys(e.letBody, acc)
  else:
    discard

func fieldSelectorBinderName(key: string): string {.raises: [].} =
  ## v2.20 (issue #1731): the deterministic Lean-safe binder name of one typed
  ## selector key, derived from the typed identity itself:
  ## `fieldSel_<mangled owner>_<field>` (every non-identifier character of the
  ## owner nominal path folded to `_`). The caller adds a `_<i>` suffix only
  ## when two distinct keys mangle to the same base name.
  let pfx = rustFieldSelectorPrefix & "|"
  if not key.startsWith(pfx):
    return ""
  let rest = key[pfx.len .. ^1]
  let sep = rest.find('|')
  if sep <= 0:
    return ""
  let owner = rest[0 ..< sep]
  let field = rest[sep + 1 .. ^1]
  var n = "fieldSel_"
  for c in owner:
    if c in {'A'..'Z', 'a'..'z', '0'..'9', '_'}:
      n.add(c)
    else:
      n.add('_')
  n.add('_')
  n.add(field)
  n

func fieldSelectorBinders(keys: seq[string]): seq[string] {.raises: [].} =
  ## Deterministic injective binder assignment over the first-occurrence key
  ## order: the identity-derived base name, with `_2`, `_3`, ... appended when
  ## two distinct keys mangle to the same base.
  for key in keys:
    let base = fieldSelectorBinderName(key)
    var n = base
    var k = 2
    while n in result:
      n = base & "_" & $k
      inc k
    result.add(n)

func renameFieldSelectorCalls(e: IRExpr; keys, binders: seq[string]):
    IRExpr {.raises: [].} =
  ## Rewrite every typed field-selector irCall to its Lean-safe binder name;
  ## every other node is rebuilt with the same shape (typ preserved).
  if e.isNil:
    return nil
  case e.kind
  of irCall:
    var args: seq[IRExpr] = @[]
    for a in e.callArgs:
      args.add(renameFieldSelectorCalls(a, keys, binders))
    var name = e.callName
    let idx = keys.find(name)
    if idx >= 0:
      name = binders[idx]
    IRExpr(kind: irCall, callName: name, callArgs: args, typ: e.typ)
  of irBinOp:
    IRExpr(kind: irBinOp, binOp: e.binOp,
           binLhs: renameFieldSelectorCalls(e.binLhs, keys, binders),
           binRhs: renameFieldSelectorCalls(e.binRhs, keys, binders),
           typ: e.typ)
  of irUnaryOp:
    IRExpr(kind: irUnaryOp, unaryOp: e.unaryOp,
           unaryArg: renameFieldSelectorCalls(e.unaryArg, keys, binders),
           typ: e.typ)
  of irIf:
    IRExpr(kind: irIf, ifCond: renameFieldSelectorCalls(e.ifCond, keys, binders),
           ifThen: renameFieldSelectorCalls(e.ifThen, keys, binders),
           ifElse: renameFieldSelectorCalls(e.ifElse, keys, binders),
           typ: e.typ)
  of irLet:
    IRExpr(kind: irLet, letName: e.letName,
           letVal: renameFieldSelectorCalls(e.letVal, keys, binders),
           letBody: renameFieldSelectorCalls(e.letBody, keys, binders),
           isCompileTime: e.isCompileTime, typ: e.typ)
  else:
    e

func renderRustLoopOrRecursionLean(canonical: RustCanonical;
    rustCanonicalDigest: string; specPost: IRExpr;
    loopContract: Option[RustLoopContract]): RustObligationRender {.
    raises: [].}

func firstCallExpr(e: IRExpr): IRExpr {.raises: [].}
func substIrVarRender(e: IRExpr; name: string; value: IRExpr): IRExpr {.raises: [].}
func renderCompositionLean(canonical: RustCanonical;
    rustCanonicalDigest: string; specPost: IRExpr;
    callees: seq[RustCalleeContract]): RustObligationRender {.raises: [].}

func assembleStraightTemplateSource(canonical: RustCanonical; defSig: string;
    loweredBody: string; loweredPres: seq[string];
    paramNames: HashSet[string]; fnSymbols: seq[string]; postText: string):
    tuple[src: string, proposition: string] {.raises: [].} =
  ## v2.13 (issue #1731): assemble the closed straight-line omega source from
  ## the lowered body/preconditions. A parameterised subject emits the
  ## `fun <params> =>` def line, a `∀ (<p> : Int) ..., ` proposition and an
  ## `intro ...` line; a zero-parameter subject emits the lowered body as the
  ## single def line (a bare `fun =>` is not Lean), a quantifier-free
  ## proposition (only zero-parameter preconditions, when present) and no
  ## `intro` line unless a precondition was emitted.
  var binder = "fun"
  var binderPart = "∀ "
  var introLine = "  intro"
  for sym in fnSymbols:
    binder.add(" " & sym)
    binderPart.add("(" & sym & " : Int → Int) ")
    introLine.add(" " & sym)
  let zeroParamPlain = canonical.params.len == 0 and fnSymbols.len == 0
  var src = defSig & " :="
  if zeroParamPlain:
    src.add("\n  " & loweredBody & "\n")
  else:
    for p in canonical.params:
      binder.add(" " & p.name)
    src.add("\n  " & binder & " => " & loweredBody & "\n")
  let needsUnfold = containsIdentToken(postText, canonical.funcName)
  let boundPost = boundPostSymbols(postText, canonical.funcName, fnSymbols)
  var proposition = ""
  if canonical.params.len == 0:
    for lowered in loweredPres:
      proposition.add("(" & lowered & ") → ")
    proposition.add(boundPost)
  else:
    binderPart.add("(")
    for i, p in canonical.params:
      if i > 0:
        binderPart.add(") (")
      binderPart.add(p.name & " : Int")
    binderPart.add("), ")
    for lowered in loweredPres:
      binderPart.add(lowered & " → ")
    proposition = binderPart & boundPost
  src.add("\ntheorem " & canonical.funcName & "_post :\n")
  src.add("  " & proposition & " := by\n")
  for p in canonical.params:
    introLine.add(" " & p.name)
  for i in 0 ..< loweredPres.len:
    var hyp = "h" & $i
    while paramNames.contains(hyp):
      hyp = hyp & "_h"
    introLine.add(" " & hyp)
  if canonical.params.len > 0 or loweredPres.len > 0 or fnSymbols.len > 0:
    src.add(introLine & "\n")
  if needsUnfold:
    src.add("  unfold " & canonical.funcName & "\n")
  src.add("  omega\n")
  (src, proposition)

func renderRustObligationLean*(canonical: RustCanonical;
                               rustCanonicalDigest: string;
                               specPost: IRExpr;
                               loopContract: Option[RustLoopContract] = none(
                                 RustLoopContract);
                               callees: seq[RustCalleeContract] = @[]):
    RustObligationRender {.
    raises: [].} =
  ## Render the closed-template Lean source for one Rust subject + spec
  ## postcondition, or return not-ok with the precise refusal reason.
  ## Every failure is fail-closed — a partial or fabricated source is never
  ## returned (the empty leanSource is the refusal marker, as in the Nim lane).
  ## v1.95 (issue #983): a straight-line wrapper whose inlined body calls a
  ## certified inner free function routes to the compositional template family
  ## (`callees` carries that callee's canonical + postcondition contract).
  # 0. The subject must be a validated canonical of the closed grammar.
  let v = validateRustCanonical(canonical)
  if v != rceNone:
    return RustObligationRender(ok: false,
      reason: "canonical failed validation: " & rustCanonicalErrorReason(v))
  if canonical.funcName.len == 0:
    return RustObligationRender(ok: false, reason: "canonical has no function name")
  if rustCanonicalDigest.len != 64:
    return RustObligationRender(ok: false,
      reason: "rustCanonicalDigest is not a SHA256 hex digest")
  if specPost.isNil:
    return RustObligationRender(ok: false, reason: "spec postcondition is empty")

  # 0b. v1.91 (issue #985): a collapsed canonical whose root is a bounded
  #     loop or a structural self-recursive call routes to the dedicated
  #     induction template family (go helper def + wrapper + induction on
  #     the fuel k), never the straight-line omega template.
  let rootExpr = canonicalCollapsedExpr(canonical)
  if rootExpr != nil and (rootExpr.kind == rexLoop or
      (exprHasRecCall(rootExpr) and not exprHasLoop(rootExpr))):
    return renderRustLoopOrRecursionLean(canonical, rustCanonicalDigest,
                                         specPost, loopContract)

  # 0c. v1.95 (issue #983): a straight-line wrapper calling a certified free
  #     function routes to the compositional template family.
  block:
    let d0 = rustCanonicalToIr(canonical)
    if d0.ok:
      let body0 = inlineLets(d0.body)
      if firstCallExpr(body0) != nil or callees.len > 0:
        return renderCompositionLean(canonical, rustCanonicalDigest, specPost,
                                     callees)

  # 1. The Nim-leg IR derivation (the SAME derivation the INV-4 differential
  #    byte-compared against the Lean reference extractor — reused, not forked).
  let derivation = rustCanonicalToIr(canonical)
  if not derivation.ok:
    return RustObligationRender(ok: false,
      reason: "Nim-leg derivation failed: " & derivation.error)

  # 2. SSA let-inlining → the Nim lane's bounded-subset lowering applies.
  let body = inlineLets(derivation.body)
  # 2b. v2.20 (issue #1731): distinct typed field-selector keys get
  #     deterministic Lean-safe binder names derived from the typed identity
  #     `(owner, field)` (first-occurrence order over body then spec); the
  #     IR call names themselves stay the raw selector keys.
  var selectorKeys: seq[string] = @[]
  collectFieldSelectorKeys(body, selectorKeys)
  collectFieldSelectorKeys(specPost, selectorKeys)
  let selectorBinders = fieldSelectorBinders(selectorKeys)
  let bodyRenamed = renameFieldSelectorCalls(body, selectorKeys, selectorBinders)
  let specRenamed = renameFieldSelectorCalls(specPost, selectorKeys,
    selectorBinders)
  var paramNames = initHashSet[string]()
  for p in canonical.params:
    if p.name.len == 0:
      return RustObligationRender(ok: false, reason: "unnamed parameter")
    if p.name == "result":
      return RustObligationRender(ok: false,
        reason: "'result' is reserved as the postcondition free variable")
    paramNames.incl(p.name)
  let loweredBody = lowerIRExprToLean(bodyRenamed, paramNames)
  if loweredBody.len == 0:
    return RustObligationRender(ok: false,
      reason: "lowered body outside the bounded rendering subset")

  # 3. The two-origin width precondition set. v2.13 (issue #1731): a
  #    zero-parameter body with no `+` node has an EMPTY (not unrepresentable)
  #    precondition set — there is no parameter to range-bound and no overflow
  #    obligation to state.
  let pres = buildWidthPreconditions(canonical, bodyRenamed)
  var zeroParamAdds: seq[IRExpr] = @[]
  collectAddNodes(bodyRenamed, zeroParamAdds)
  if pres.len == 0 and
      not (canonical.params.len == 0 and zeroParamAdds.len == 0):
    return RustObligationRender(ok: false,
      reason: "width preconditions unrepresentable for the recorded types")
  var loweredPres: seq[string] = @[]
  var assumptionCanonicals: seq[string] = @[]
  for pre in pres:
    let lowered = lowerIRExprToLean(pre.pred, paramNames)
    if lowered.len == 0:
      return RustObligationRender(ok: false,
        reason: "width precondition outside the bounded rendering subset")
    loweredPres.add(lowered)
    assumptionCanonicals.add($pre.origin & ":" & canonicalizePredicate(pre.pred))

  # 4. The spec postcondition, `result` bound to the lowered body application.
  let postText = lowerPostconditionToLean(specRenamed, canonical.funcName,
    canonical.params, paramNames)
  if postText.len == 0:
    return RustObligationRender(ok: false,
      reason: "spec postcondition outside the bounded rendering subset (free " &
              "variables must be parameters or 'result')")

  # 4b. v1.83 (issue #986) / v2.20 (issue #1731): when the body or the spec
  #     mentions the uninterpreted heap symbols and/or typed field selectors,
  #     bind each as an Int → Int function parameter of the def and of the
  #     theorem (conservative: every theorem holds for EVERY interpretation).
  #     No preamble line is added, so the closed 4-skeleton family is
  #     unchanged.
  let heapUsed = usesHeapSymbol(bodyRenamed) or usesHeapSymbol(specRenamed)
  var fnSymbols: seq[string] = @[]
  if heapUsed:
    fnSymbols.add("heapLen")
    fnSymbols.add("heapIsEmpty")
  for b in selectorBinders:
    fnSymbols.add(b)
  if canonical.params.len == 0 and fnSymbols.len > 0:
    return RustObligationRender(ok: false,
      reason: "zero-parameter uninterpreted-symbol subjects are outside the " &
              "rendered family (fail-closed scope choice)")
  var defSig = "def " & canonical.funcName & " : "
  for sym in fnSymbols:
    defSig.add("(Int → Int) → ")
  for p in canonical.params:
    let lt = irTypeToLeanTy(rustIrType(p.ty))
    if lt.len == 0:
      return RustObligationRender(ok: false,
        reason: "param type outside the width-uniform Int domain")
    defSig.add(lt & " → ")
  defSig.add("Int")
  let assembled = assembleStraightTemplateSource(canonical, defSig, loweredBody,
    loweredPres, paramNames, fnSymbols, postText)
  let src = assembled.src
  let proposition = assembled.proposition

  # 6. Identity digests — the co-binding triple the mint gate re-derives.
  let obligationId = computeObligationId(
    subject = "rust:" & canonical.modulePath & ":" & canonical.funcName,
    kind = okContractPost,
    canonicalAssumptions = assumptionCanonicals.join("|"),
    canonicalPredicate = canonicalizePredicate(specPost),
    derivationRule = "rust-subject-v1/straight-line-omega",
    assumptionOrigin = aoUserDeclared)
  let templateHash = rustTemplateSkeletonHash(src)
  if templateHash.len == 0:
    return RustObligationRender(ok: false,
      reason: "rendered source does not classify into the template family " &
              "(renderer/template divergence — fail-closed)")
  RustObligationRender(
    ok: true,
    obligationId: obligationId,
    proposition: proposition,
    leanSource: src,
    templateHash: templateHash,
    obligationDigest: sha256Hex(
      rustCanonicalDigest & "|" & proposition & "|" & src))

# ---------------------------------------------------------------------------
# v1.91 (issue #985): bounded loop / structural recursion template family
# ---------------------------------------------------------------------------

type RustTemplateBlock* = object
  ## v1.95 (issue #983): one rendered straight-line `def` + `theorem <name>_post`
  ## block (the closed omega template) — used verbatim for the wrapper itself
  ## and, with `lemma` in place of `theorem`, for the callee contract.
  ok*: bool
  reason*: string
  name*: string            ## Lean def name
  proposition*: string
  prologue*: string        ## full `def ... := by ... omega` block text
  loweredPres*: seq[string]
  loweredBody*: string
  assumptionCanonicals*: seq[string]

func renderStraightTemplate(canonical: RustCanonical; specPost: IRExpr;
    defName: string; lemma: bool; calleeKey: string = "";
    calleeLean: string = ""; allowCall: bool = false;
    extraPres: seq[string] = @[]): RustTemplateBlock {.
    raises: [].} =
  ## Render ONE straight-line omega template block for `canonical` under the
  ## Lean def name `defName`. `allowCall` (the wrapper case) admits exactly the
  ## application of the callee `calleeKey` (emitted as the Lean def name
  ## `calleeLean`); the callee block itself is rendered with
  ## `allowCall = false` and must lower to a call-free straight-line body.
  ## `extraPres` (v1.95 wrapper case): caller-side obligations the callee's
  ## contract needs (already lowered in the wrapper's parameter names), appended
  ## after the wrapper's own value-domain hypotheses in order.
  if canonical.params.len == 0:
    return RustTemplateBlock(ok: false,
      reason: "zero-parameter subjects are outside the rendered family v1 " &
              "(fail-closed scope choice)")
  let derivation = rustCanonicalToIr(canonical)
  if not derivation.ok:
    return RustTemplateBlock(ok: false,
      reason: "Nim-leg derivation failed: " & derivation.error)
  let body = inlineLets(derivation.body)
  var paramNames = initHashSet[string]()
  for p in canonical.params:
    if p.name.len == 0:
      return RustTemplateBlock(ok: false, reason: "unnamed parameter")
    if p.name == "result":
      return RustTemplateBlock(ok: false,
        reason: "'result' is reserved as the postcondition free variable")
    paramNames.incl(p.name)
  let loweredBody =
    if allowCall: lowerIrCallCallee(body, paramNames, calleeKey, calleeLean)
    else: lowerIRExprToLean(body, paramNames)
  if loweredBody.len == 0:
    return RustTemplateBlock(ok: false,
      reason: "lowered body outside the bounded rendering subset")
  let pres = buildWidthPreconditions(canonical, body)
  if pres.len == 0:
    return RustTemplateBlock(ok: false,
      reason: "width preconditions unrepresentable for the recorded types")
  var loweredPres: seq[string] = @[]
  var assumptionCanonicals: seq[string] = @[]
  for pre in pres:
    let lowered = lowerIRExprToLean(pre.pred, paramNames)
    if lowered.len == 0:
      return RustTemplateBlock(ok: false,
        reason: "width precondition outside the bounded rendering subset")
    loweredPres.add(lowered)
    assumptionCanonicals.add($pre.origin & ":" & canonicalizePredicate(pre.pred))
  for extra in extraPres:
    loweredPres.add(extra)
    assumptionCanonicals.add("calleeOverflow:" & extra)
  let postText = lowerPostconditionToLean(specPost, defName, canonical.params,
    paramNames)
  if postText.len == 0:
    return RustTemplateBlock(ok: false,
      reason: "spec postcondition outside the bounded rendering subset (free " &
              "variables must be parameters or 'result')")
  let heapUsed = usesHeapSymbol(body) or usesHeapSymbol(specPost)
  if heapUsed:
    return RustTemplateBlock(ok: false,
      reason: "heap-handle symbols are not admitted in the compositional " &
              "template family")
  var selectorKeys: seq[string] = @[]
  collectFieldSelectorKeys(body, selectorKeys)
  collectFieldSelectorKeys(specPost, selectorKeys)
  if selectorKeys.len > 0:
    return RustTemplateBlock(ok: false,
      reason: "typed field-selector symbols are not admitted in the " &
              "compositional template family")
  var defSig = "def " & defName & " : "
  var binder = "fun"
  var binderPart = "∀ "
  var introLine = "  intro"
  for p in canonical.params:
    let lt = irTypeToLeanTy(rustIrType(p.ty))
    if lt.len == 0:
      return RustTemplateBlock(ok: false,
        reason: "param type outside the width-uniform Int domain")
    defSig.add(lt & " → ")
  defSig.add("Int")
  for p in canonical.params:
    binder.add(" " & p.name)
  var src = defSig & " :=\n  " & binder & " => " & loweredBody & "\n"
  let needsUnfold = containsIdentToken(postText, defName)
  binderPart.add("(")
  for i, p in canonical.params:
    if i > 0:
      binderPart.add(") (")
    binderPart.add(p.name & " : Int")
  binderPart.add("), ")
  for lowered in loweredPres:
    binderPart.add(lowered & " → ")
  let proposition = binderPart & postText
  let declKeyword = if lemma: "private theorem" else: "theorem"
  src.add("\n" & declKeyword & " " & defName & "_post :\n")
  src.add("  " & proposition & " := by\n")
  for p in canonical.params:
    introLine.add(" " & p.name)
  for i in 0 ..< loweredPres.len:
    var hyp = "h" & $i
    while paramNames.contains(hyp):
      hyp = hyp & "_h"
    introLine.add(" " & hyp)
  src.add(introLine & "\n")
  if needsUnfold:
    src.add("  unfold " & defName & "\n")
  src.add("  omega\n")
  RustTemplateBlock(ok: true, name: defName, proposition: proposition,
    prologue: src, loweredPres: loweredPres, loweredBody: loweredBody,
    assumptionCanonicals: assumptionCanonicals)

func firstCallExpr(e: IRExpr): IRExpr {.raises: [].} =
  ## v1.95 (issue #983): the first interprocedural `irCall` node of a wrapper
  ## body (nil when the body is call-free). The uninterpreted heap-handle
  ## symbols heapLen / heapIsEmpty are NOT interprocedural calls (they ride the
  ## straight-line heap template).
  if e.isNil:
    return nil
  if e.kind == irCall:
    if e.callName == "heapLen" or e.callName == "heapIsEmpty" or
        isFieldSelectorCallName(e.callName):
      return nil
    return e
  case e.kind
  of irBinOp:
    result = firstCallExpr(e.binLhs)
    if result.isNil: result = firstCallExpr(e.binRhs)
  of irUnaryOp:
    result = firstCallExpr(e.unaryArg)
  of irIf:
    result = firstCallExpr(e.ifCond)
    if result.isNil: result = firstCallExpr(e.ifThen)
    if result.isNil: result = firstCallExpr(e.ifElse)
  of irLet:
    result = firstCallExpr(e.letVal)
    if result.isNil: result = firstCallExpr(e.letBody)
  else:
    discard

func callArgVarNames(call: IRExpr; varNames: var seq[string]): bool {.raises: [].} =
  ## v1.95 (issue #983): every call argument must be a plain parameter
  ## variable (the wrapper body is straight-line SSA: the single callee call
  ## consumes the parameters directly). False otherwise.
  if call.isNil or call.callArgs.len == 0:
    return false
  varNames = @[]
  for a in call.callArgs:
    if a.isNil or a.kind != irVar or a.varName.len == 0:
      return false
    varNames.add(a.varName)
  true

func compositionCallChecks(canonical: RustCanonical; call: IRExpr;
    cc: RustCalleeContract; argVars: var seq[string]): string {.raises: [].} =
  ## v1.95 (issue #983): the wrapper call's argument and return sort checks.
  ## "" = the call arguments are wrapper parameters in signature order whose
  ## closed sorts and count match the callee, and the call return sort matches
  ## the callee return sort; otherwise the named refusal.
  if not callArgVarNames(call, argVars):
    return "interprocedural call arguments must be plain parameter places " &
      "(enclosing expression or constant argument is outside the " &
      "compositional family)"
  if argVars.len != cc.canonical.params.len:
    return "interprocedural call arity " & $argVars.len &
      " does not match the callee parameter count " &
      $cc.canonical.params.len & " (fail-closed)"
  for i in 0 ..< argVars.len:
    var found = false
    var pty = rustU8Type()
    for p in canonical.params:
      if p.name == argVars[i]:
        found = true
        pty = p.ty
        break
    if not found:
      return "interprocedural call argument '" & argVars[i] &
        "' is not a parameter of the wrapper"
    if pty.kind != cc.canonical.params[i].ty.kind or
        pty.widthBits != cc.canonical.params[i].ty.widthBits or
        pty.typeTag != cc.canonical.params[i].ty.typeTag:
      return "interprocedural call argument '" & argVars[i] &
        "' sort does not match callee parameter '" &
        cc.canonical.params[i].name & "'"
  var callRetType = rustU8Type()
  for st in canonical.body:
    if st.kind == rskAssign and st.rvalue.kind == rrvCall:
      callRetType = st.rvalue.callRetType
  if cc.canonical.retType.kind != callRetType.kind or
      cc.canonical.retType.widthBits != callRetType.widthBits or
      cc.canonical.retType.typeTag != callRetType.typeTag:
    return "callee return sort does not match the call result sort"
  ""

func compositionOverflowPres(canonical: RustCanonical; cc: RustCalleeContract;
    calleeBlock: RustTemplateBlock; argVars: seq[string];
    extraWrapperPres: var seq[string]): string {.raises: [].} =
  ## v1.95 (issue #983): the callee's non-domain preconditions (its overflow
  ## obligations) become caller-side hypotheses on the wrapper (the standard
  ## compositional shape: the caller proves the callee's precondition, then
  ## applies its contract), rewritten into the wrapper's parameter names.
  extraWrapperPres = @[]
  let calleeBody = inlineLets(rustCanonicalToIr(cc.canonical).body)
  let cPres = buildWidthPreconditions(cc.canonical, calleeBody)
  if cPres.len != calleeBlock.loweredPres.len:
    return "callee precondition set is not re-derivable (fail-closed)"
  var wrapperNames = initHashSet[string]()
  for p in canonical.params:
    wrapperNames.incl(p.name)
  for i in cc.canonical.params.len ..< cPres.len:
    var rewritten = cPres[i].pred
    for k in 0 ..< cc.canonical.params.len:
      rewritten = substIrVarRender(rewritten, cc.canonical.params[k].name,
        irVar(argVars[k], irTypeBitVec64()))
    let wrt = lowerIRExprToLean(rewritten, wrapperNames)
    if wrt.len == 0:
      return "callee overflow obligation is outside the closed " &
             "compositional hypothesis grammar"
    extraWrapperPres.add(wrt)
  ""

func compositionHypAlignment(canonical: RustCanonical; cc: RustCalleeContract;
    calleeBlock: RustTemplateBlock; wrapperBlock: RustTemplateBlock;
    argVars: seq[string]; extraWrapperPres: seq[string]): string {.raises: [].} =
  ## v1.95 (issue #983): the wrapper's hypothesis set must be the callee's
  ## value-domain hypotheses (callee parameter names renamed to the call
  ## arguments, in signature order) followed by the caller-side overflow
  ## hypotheses.
  if wrapperBlock.loweredPres.len != cc.canonical.params.len +
      extraWrapperPres.len:
    return "wrapper precondition set does not align with the callee " &
           "contract (fail-closed)"
  for i in 0 ..< argVars.len:
    if argVars[i] != canonical.params[i].name:
      return "callee argument " & $i & " must be wrapper parameter " &
             canonical.params[i].name & " in signature order (got '" &
             argVars[i] & "')"
  for i in 0 ..< cc.canonical.params.len:
    let expected = calleeBlock.loweredPres[i].replace(
      cc.canonical.params[i].name, argVars[i])
    if wrapperBlock.loweredPres[i] != expected:
      return "wrapper precondition " & $i & " does not match the callee " &
             "contract precondition '" & expected & "' (callee and wrapper " &
             "width domains must coincide)"
  for i in 0 ..< extraWrapperPres.len:
    if wrapperBlock.loweredPres[cc.canonical.params.len + i] !=
        extraWrapperPres[i]:
      return "wrapper precondition " & $(cc.canonical.params.len + i) &
              " does not match the callee overflow obligation"
  ""

func renderCompositionLean(canonical: RustCanonical;
    rustCanonicalDigest: string; specPost: IRExpr;
    callees: seq[RustCalleeContract]): RustObligationRender {.raises: [].} =
  ## v1.95 (issue #983): the compositional template family for a straight-line
  ## wrapper whose body calls ONE certified inner free function:
  ##   def <callee> : ... := ...
  ##   lemma <callee>_post : <callee contract proposition> := by intro; unfold; omega
  ##   def <wrapper> : ... := fun p => (<callee> p ...)
  ##   theorem <wrapper>_post : <wrapper proposition> := by
  ##     intro p h0 ...
  ##     unfold <wrapper>
  ##     exact <callee>_post <args> <callee hyps>   (own overflow hyps via by omega)
  ## The wrapper's theorem is the artifact's sole `theorem` (the receipt
  ## identity). The callee lemma is the callee's OWN rendered contract block
  ## (re-derived from the callee canonical, never trusted text). Fail closed
  ## with a named reason for: missing contract, uncertified callee, more than
  ## one callee/call, nested call, non-callee call, argument not a parameter,
  ## non-exhaustive argument list, incompatible callee return sort, or an
  ## overflow hypothesis that is not a callee precondition.
  if canonical.params.len == 0:
    return RustObligationRender(ok: false,
      reason: "zero-parameter subjects are outside the rendered family v1 " &
              "(fail-closed scope choice)")
  let derivation = rustCanonicalToIr(canonical)
  if not derivation.ok:
    return RustObligationRender(ok: false,
      reason: "Nim-leg derivation failed: " & derivation.error)
  let body = inlineLets(derivation.body)
  let call = firstCallExpr(body)
  if call.isNil:
    return RustObligationRender(ok: false,
      reason: "wrapper body has no interprocedural call (not a compositional " &
              "subject)")
  if call.callName.len == 0 or call.callName == canonical.funcName:
    return RustObligationRender(ok: false,
      reason: "interprocedural call has no admissibly named callee (self or " &
              "anonymous callee is not compositional)")
  if call.callName == "heapLen" or call.callName == "heapIsEmpty":
    return RustObligationRender(ok: false,
      reason: "heap-handle symbol is not an interprocedural callee")
  if callees.len != 1:
    return RustObligationRender(ok: false,
      reason: "wrapper calls '" & call.callName & "' but " & $callees.len &
              " callee contract(s) were provided (exactly one certified callee " &
              "contract is required — fail-closed)")
  let cc = callees[0]
  if cc.canonical.funcName.len == 0 or cc.post.isNil:
    return RustObligationRender(ok: false,
      reason: "callee contract is empty (canonical/post missing — fail-closed)")
  if cc.canonical.funcName == canonical.funcName:
    return RustObligationRender(ok: false,
      reason: "callee contract names the wrapper itself (self-recursion is " &
              "the collapsed family, not the compositional one)")
  if firstCallExpr(inlineLets(rustCanonicalToIr(cc.canonical).body)) != nil:
    return RustObligationRender(ok: false,
      reason: "callee '" & cc.canonical.funcName & "' is itself a wrapper " &
              "(nested compositional calls are outside the v1.95 slice)")
  var argVars: seq[string] = @[]
  let callCheck = compositionCallChecks(canonical, call, cc, argVars)
  if callCheck.len > 0:
    return RustObligationRender(ok: false, reason: callCheck)
  # The callee contract block: its own straight-line omega template, rendered
  # as a lemma under the folded callee name.
  let calleeDefName = calleeLeanName(canonical, call.callName)
  let calleeBlock = renderStraightTemplate(cc.canonical, cc.post, calleeDefName,
    lemma = true)
  if not calleeBlock.ok:
    return RustObligationRender(ok: false,
      reason: "callee '" & cc.canonical.funcName &
              "' contract is not renderable in the closed family: " &
              calleeBlock.reason)
  # The value-domain hypotheses of the callee block: its first parameter-count
  # hypotheses (one type-derived range per parameter). Any further callee
  # hypotheses are the callee's own overflow obligations, which the wrapper
  # must carry as extra hypotheses derived by substituting the callee's
  # parameters with the call arguments in the callee's own precondition IR.
  if calleeBlock.loweredPres.len < cc.canonical.params.len:
    return RustObligationRender(ok: false,
      reason: "callee contract hypotheses do not cover its parameter domains")
  var extraWrapperPres: seq[string] = @[]
  let overflowCheck = compositionOverflowPres(canonical, cc, calleeBlock,
    argVars, extraWrapperPres)
  if overflowCheck.len > 0:
    return RustObligationRender(ok: false, reason: overflowCheck)
  # The wrapper block: its own def + theorem, body lowered with the callee
  # application term, plus the callee's caller-side hypotheses appended.
  let wrapperBlock = renderStraightTemplate(canonical, specPost,
    canonical.funcName, lemma = false, calleeKey = call.callName,
    calleeLean = calleeDefName, allowCall = true, extraPres = extraWrapperPres)
  if not wrapperBlock.ok:
    return RustObligationRender(ok: false,
      reason: "wrapper render failed: " & wrapperBlock.reason)
  let alignCheck = compositionHypAlignment(canonical, cc, calleeBlock,
    wrapperBlock, argVars, extraWrapperPres)
  if alignCheck.len > 0:
    return RustObligationRender(ok: false, reason: alignCheck)
  # Assemble: callee lemma block + wrapper block with the discharged call.
  let wrapperFull = wrapperBlock.prologue
  let omegaTail = "  omega\n"
  if not wrapperFull.endsWith(omegaTail):
    return RustObligationRender(ok: false,
      reason: "wrapper block does not end in the closed omega tactic")
  var src = calleeBlock.prologue
  src.add("\n")
  src.add(wrapperFull[0 ..< wrapperFull.len - omegaTail.len])
  var appLine = "  exact " & calleeDefName & "_post"
  for v in argVars:
    appLine.add(" " & v)
  var paramNames = initHashSet[string]()
  for p in canonical.params:
    paramNames.incl(p.name)
  for i in 0 ..< calleeBlock.loweredPres.len:
    var hyp = "h" & $i
    while paramNames.contains(hyp):
      hyp = hyp & "_h"
    appLine.add(" " & hyp)
  src.add(appLine & "\n")
  let templateHash = rustTemplateSkeletonHash(src)
  if templateHash.len == 0:
    return RustObligationRender(ok: false,
      reason: "rendered source does not classify into the template family " &
              "(renderer/template divergence — fail-closed)")
  let assumptionCanonicals =
    @["callee:" & cc.canonical.modulePath & ":" & cc.canonical.funcName &
      ":" & canonicalizePredicate(cc.post)] & wrapperBlock.assumptionCanonicals
  let obligationId = computeObligationId(
    subject = "rust:" & canonical.modulePath & ":" & canonical.funcName,
    kind = okContractPost,
    canonicalAssumptions = assumptionCanonicals.join("|"),
    canonicalPredicate = canonicalizePredicate(specPost),
    derivationRule = "rust-subject-v1/interprocedural-composition",
    assumptionOrigin = aoUserDeclared)
  RustObligationRender(
    ok: true,
    obligationId: obligationId,
    proposition: wrapperBlock.proposition,
    leanSource: src,
    templateHash: templateHash,
    obligationDigest: sha256Hex(
      rustCanonicalDigest & "|" & wrapperBlock.proposition & "|" & src))

# ---------------------------------------------------------------------------
# v1.95 (issue #983): compositional renderer
# ---------------------------------------------------------------------------

func substIrVarRender(e: IRExpr; name: string; value: IRExpr): IRExpr {.raises: [].} =
  ## Replace every free `irVar(name)` in `e` by `value` (structural copy).
  if e == nil:
    return nil
  case e.kind
  of irVar:
    if e.varName == name: value else: e
  of irBinOp:
    IRExpr(kind: irBinOp, binOp: e.binOp,
           binLhs: substIrVarRender(e.binLhs, name, value),
           binRhs: substIrVarRender(e.binRhs, name, value), typ: e.typ)
  of irUnaryOp:
    IRExpr(kind: irUnaryOp, unaryOp: e.unaryOp,
           unaryArg: substIrVarRender(e.unaryArg, name, value), typ: e.typ)
  of irIf:
    IRExpr(kind: irIf, ifCond: substIrVarRender(e.ifCond, name, value),
           ifThen: substIrVarRender(e.ifThen, name, value),
           ifElse: substIrVarRender(e.ifElse, name, value), typ: e.typ)
  else:
    e

func lowerIrForTemplate(e: IRExpr; names: HashSet[string]; goName: string;
                        recBase: bool; fuelVar: string): string {.raises: [].} =
  ## Lower an IRExpr to a Lean term for the loop / recursion template family.
  ## Mirrors lowerIRExprToLean exactly for the straight-line nodes (so the
  ## proposition and helper bodies use one lowering), and adds the two new
  ## nodes: `irRecCall` becomes the self call `(<goName> args k)` (or the
  ## fuel-exhausted placeholder `0` in the base equation), `irLoop` is
  ## flattened by the caller before lowering. "" = outside the subset.
  if e == nil:
    return ""
  case e.kind
  of irLit:
    if e.litU64 != 0'u64: $e.litU64 else: $e.litVal
  of irVar:
    if e.varName in names: e.varName else: ""
  of irBinOp:
    let l = lowerIrForTemplate(e.binLhs, names, goName, recBase, fuelVar)
    let r = lowerIrForTemplate(e.binRhs, names, goName, recBase, fuelVar)
    if l.len == 0 or r.len == 0:
      return ""
    case e.binOp
    of boAdd: "(" & l & " + " & r & ")"
    of boSub: "(" & l & " - " & r & ")"
    of boMul: "(" & l & " * " & r & ")"
    of boDiv: "(" & l & " / " & r & ")"
    of boRem: "(" & l & " % " & r & ")"
    of boLt, boLtU: "(" & l & " < " & r & ")"
    of boLe: "(" & l & " \u2264 " & r & ")"
    of boGt: "(" & l & " > " & r & ")"
    of boGe: "(" & l & " \u2265 " & r & ")"
    of boEq: "(" & l & " = " & r & ")"
    of boAnd: "(" & l & " \u2227 " & r & ")"
    of boOr: "(" & l & " \u2228 " & r & ")"
    else: ""
  of irIf:
    let c = lowerIrForTemplate(e.ifCond, names, goName, recBase, fuelVar)
    let t = lowerIrForTemplate(e.ifThen, names, goName, recBase, fuelVar)
    let el = lowerIrForTemplate(e.ifElse, names, goName, recBase, fuelVar)
    if c.len == 0 or t.len == 0 or el.len == 0:
      return ""
    "(if " & c & " then " & t & " else " & el & ")"
  of irUnaryOp:
    if e.unaryOp == uoNot:
      let a = lowerIrForTemplate(e.unaryArg, names, goName, recBase, fuelVar)
      if a.len == 0: return ""
      "\u00ac " & a
    else:
      ""
  of irCall:
    if (e.callName == "heapLen" or e.callName == "heapIsEmpty") and
        e.callArgs.len == 1:
      let a = lowerIrForTemplate(e.callArgs[0], names, goName, recBase, fuelVar)
      if a.len == 0: return ""
      "(" & e.callName & " " & a & ")"
    else:
      ""
  of irRecCall:
    if recBase:
      return "0"
    if fuelVar.len == 0 or e.recArgs.len == 0:
      return ""
    var t = "(" & goName
    for a in e.recArgs:
      let at = lowerIrForTemplate(a, names, goName, recBase, fuelVar)
      if at.len == 0: return ""
      t.add(" " & at)
    t.add(" " & fuelVar & ")")
    t
  else:
    ""

func splitLoopNexts(body: IRExpr; vars: seq[string];
                    nexts: var seq[IRExpr]): bool {.raises: [].} =
  ## Decode the irLoop body: an irLet chain binding vars[0..m-2] to their next
  ## expressions, ending in vars[m-1]'s next expression (the collapsedLoopArm
  ## layout). Inlines any residual lets in each next expression.
  if vars.len == 0:
    return false
  var cur = body
  for i in 0 ..< vars.len - 1:
    if cur == nil or cur.kind != irLet or cur.letName != vars[i]:
      return false
    nexts.add(inlineLets(cur.letVal))
    cur = cur.letBody
  if cur == nil:
    return false
  nexts.add(inlineLets(cur))
  true

type LoopRecShape = object
  isLoop, isRec: bool
  irBody: IRExpr
  stateVars: seq[string]
  loopGuard: IRExpr
  loopInits, loopNexts: seq[IRExpr]
  loopResultIdx: int
  recMeasureName: string
  paramNames, stateNames, hoNames: HashSet[string]
  goName: string

func loopRecPrepare(canonical: RustCanonical; expr: RustExpr;
    loopContract: Option[RustLoopContract]):
    tuple[ok: bool, reason: string, shape: LoopRecShape] {.raises: [].} =
  ## v1.91 (issue #985): validate the collapsed loop/recursion subject, run the
  ## Nim-leg derivation and extract the loop state (guard, inits, nexts,
  ## result index) or the structural measure parameter of the recursion.
  let isLoop = expr.kind == rexLoop
  let isRec = (not isLoop) and exprHasRecCall(expr)
  if not isLoop and not isRec:
    return (false, "loop/recursion renderer did not find the admitted root shape", LoopRecShape())
  if exprHasLoop(expr) and not isLoop:
    return (false, "nested loop inside a collapsed expression tree is outside " &
      "the rendered family", LoopRecShape())
  # v1.91 (issue #985) scope boundary: the induction template family proves
  # integer-valued bodies only. A bool-returning loop or recursion subject
  # would need the Prop <-> Int 0/1 embedding across the recursive call and
  # the theorem binder; it fails closed here rather than emit a
  # ill-sorted theorem.
  if canonical.retType.kind == rtyBool:
    return (false, "bool-returning loop or recursion subject is outside the " &
      "rendered induction family (integer results only - fail-closed)",
      LoopRecShape())
  var paramNames = initHashSet[string]()
  for p in canonical.params:
    if p.name.len == 0:
      return (false, "unnamed parameter", LoopRecShape())
    if p.name == "result":
      return (false, "'result' is reserved as the postcondition free variable",
        LoopRecShape())
    paramNames.incl(p.name)
  result.shape.paramNames = paramNames
  result.shape.isLoop = isLoop
  result.shape.isRec = isRec
  result.shape.goName = canonical.funcName & "_go"
  let derivation = rustCanonicalToIr(canonical)
  if not derivation.ok:
    return (false, "Nim-leg derivation failed: " & derivation.error, LoopRecShape())
  let irBody = derivation.body
  result.shape.irBody = irBody
  if isLoop:
    if irBody.kind != irLoop or irBody.loopKind != lkWhile or
        irBody.loopVars.len == 0 or irBody.loopVars.len != irBody.loopInits.len:
      return (false, "loop renderer: derived irLoop node is outside the " &
        "admitted while shape", LoopRecShape())
    result.shape.stateVars = irBody.loopVars
    result.shape.loopGuard = inlineLets(irBody.loopCond)
    if not splitLoopNexts(irBody.loopBody, result.shape.stateVars,
                          result.shape.loopNexts):
      return (false, "loop renderer: irLoop body is not the per-variable " &
        "transition let-chain", LoopRecShape())
    for x in irBody.loopInits:
      result.shape.loopInits.add(inlineLets(x))
    for i, v in result.shape.stateVars:
      if i >= expr.loopVars.len or expr.loopVars[i] != v:
        return (false, "loop renderer: canonical loop var order diverges from " &
          "the derived irLoop node", LoopRecShape())
    result.shape.loopResultIdx = expr.loopResultIdx
    if result.shape.loopResultIdx < 0 or
        result.shape.loopResultIdx >= result.shape.stateVars.len:
      return (false, "loop renderer: loop result index out of range",
        LoopRecShape())
    if loopContract.isNone:
      return (false, "loop function requires the sidecar loop contract " &
        "(invariant and decreasing fuel ranking); the canonical " &
        "carries the state transition only, never a termination " &
        "claim (fail-closed)", LoopRecShape())
  else:
    # Structural recursion: the measured `if n == 0 { base } else { ... }`
    # body is one collapsed expression tree whose root is the base-branch
    # ite / binop and whose recursive branch contains rexRecCall. The tree
    # is lowered twice: with the recursive call replaced by the fuel-zero
    # placeholder `0` (base equation) and by `(go args k)` (step equation).
    let recNode = findRecCallExpr(expr)
    if recNode == nil:
      return (false, "recursion renderer: canonical carries no structural " &
        "self-call node", LoopRecShape())
    if recNode.recMeasureParam < 0 or
        recNode.recMeasureParam >= canonical.params.len:
      return (false, "recursion renderer: measure parameter index out of range",
        LoopRecShape())
    result.shape.recMeasureName = canonical.params[recNode.recMeasureParam].name
  var stateNames = paramNames
  for v in result.shape.stateVars:
    stateNames.incl(v)
  var hoNames = stateNames
  hoNames.incl("k")
  result.shape.stateNames = stateNames
  result.shape.hoNames = hoNames
  result.ok = true
  result.reason = ""

func loopRecDefs(canonical: RustCanonical; sh: LoopRecShape;
    loopContract: Option[RustLoopContract]):
    tuple[ok: bool, reason: string, src: string, fuelApp: string] {.raises: [].} =
  ## v1.91 (issue #985): emit the helper signature, the two equation lines and
  ## the wrapper `def` of the loop / recursion induction family.
  let arrow = " \u2192 "
  let f = canonical.funcName
  let goName = sh.goName
  var helperSig = "def " & goName & " : "
  for p in canonical.params:
    let lt = irTypeToLeanTy(rustIrType(p.ty))
    if lt.len == 0:
      return (false, "param type outside the width-uniform Int domain", "", "")
    helperSig.add("(" & p.name & " : " & lt & ")" & arrow)
  helperSig.add("Nat" & arrow)
  for v in sh.stateVars:
    helperSig.add("(" & v & " : Int)" & arrow)
  helperSig.add("Int")
  var src = helperSig & "\n"
  var patPrefix = "  | "
  for p in canonical.params:
    patPrefix.add(p.name & ", ")
  var stateApp = ""
  for v in sh.stateVars:
    stateApp.add(", " & v)
  var baseVal = ""
  var stepExpr = ""
  if sh.isLoop:
    let resultVar = sh.stateVars[sh.loopResultIdx]
    baseVal = resultVar
    let guardText = lowerIrForTemplate(sh.loopGuard, sh.stateNames, goName,
                                       false, "")
    if guardText.len == 0:
      return (false, "loop renderer: loop guard outside the bounded lowering " &
        "subset", "", "")
    var nextTexts: seq[string] = @[]
    for n in sh.loopNexts:
      let nt = lowerIrForTemplate(n, sh.stateNames, goName, false, "")
      if nt.len == 0:
        return (false, "loop renderer: loop transition outside the bounded " &
          "lowering subset", "", "")
      nextTexts.add(nt)
    var argText = ""
    for p in canonical.params:
      argText.add(" " & p.name)
    var callText = "(" & goName & argText & " k"
    for nt in nextTexts:
      callText.add(" " & nt)
    callText.add(")")
    stepExpr = "if " & guardText & " then " & callText & " else " & resultVar
  else:
    let baseBody = lowerIrForTemplate(sh.irBody, sh.paramNames, goName, true, "")
    if baseBody.len == 0:
      return (false, "recursion renderer: body base lowering outside the " &
        "bounded subset", "", "")
    let succBody = lowerIrForTemplate(sh.irBody, sh.paramNames, goName, false,
                                      "k")
    if succBody.len == 0:
      return (false, "recursion renderer: body step lowering outside the " &
        "bounded subset", "", "")
    baseVal = baseBody
    stepExpr = succBody
  src.add(patPrefix & "0" & stateApp & " => " & baseVal & "\n")
  src.add(patPrefix & "k + 1" & stateApp & " => " & stepExpr & "\n")
  var wrapSig = "def " & f & " : "
  for p in canonical.params:
    let lt = irTypeToLeanTy(rustIrType(p.ty))
    wrapSig.add(lt & arrow)
  wrapSig.add("Int")
  var wrapBinder = "fun"
  for p in canonical.params:
    wrapBinder.add(" " & p.name)
  var wrapApp = " " & goName
  for p in canonical.params:
    wrapApp.add(" " & p.name)
  var fuelApp = ""
  var initApps = ""
  if sh.isLoop:
    var fuelIr = loopContract.get().fuel
    if fuelIr == nil:
      return (false, "loop renderer: sidecar loop fuel expression is empty",
        "", "")
    for i, v in sh.stateVars:
      fuelIr = substIrVarRender(fuelIr, v, sh.loopInits[i])
    let ft = lowerIrForTemplate(fuelIr, sh.paramNames, goName, false, "")
    if ft.len == 0:
      return (false, "loop renderer: sidecar loop fuel outside the bounded " &
        "lowering subset (over the parameters and loop variables)", "", "")
    fuelApp = " (" & ft & ").toNat"
    for n in sh.loopInits:
      let it = lowerIrForTemplate(n, sh.paramNames, goName, false, "")
      if it.len == 0:
        return (false, "loop renderer: loop init outside the bounded lowering " &
          "subset", "", "")
      initApps.add(" (" & it & ")")
  else:
    fuelApp = " (" & sh.recMeasureName & ").toNat"
  src.add("\n" & wrapSig & " :=\n  " & wrapBinder & " =>" & wrapApp & fuelApp &
          initApps & "\n")
  (true, "", src, fuelApp)

func loopRecTheorem(canonical: RustCanonical; sh: LoopRecShape;
    specPost: IRExpr; loopContract: Option[RustLoopContract];
    srcHead: string; fuelApp: string):
    tuple[ok: bool, reason: string, src, proposition: string,
          assumptionCanonicals: seq[string]] {.raises: [].} =
  ## v1.91 (issue #985): emit the theorem proposition, the `hgo` induction
  ## hypothesis and the `induction k` proof body.
  let arrow = " \u2192 "
  let f = canonical.funcName
  let goName = sh.goName
  let src0 = srcHead
  var src = src0
  let postText = lowerPostconditionToLean(specPost, f, canonical.params,
                                          sh.paramNames)
  if postText.len == 0:
    return (false, "spec postcondition outside the bounded rendering subset " &
      "(free variables must be parameters or 'result')", "", "", @[])
  var pres: seq[RustWidthPrecondition] = @[]
  for p in canonical.params:
    if p.ty.kind == rtyInt:
      if p.ty.widthBits notin {8, 32, 64}:
        return (false, "width preconditions unrepresentable for the recorded " &
          "types", "", "", @[])
      pres.add(rustTypeRangePrecondition(p.name, p.ty))
    elif p.ty.kind == rtyBool:
      let bv = irTypeBitVec64()
      pres.add(RustWidthPrecondition(origin: aoTypeDerived,
        pred: irAnd(irLe(irLit(0), irVar(p.name, bv)),
                    irLt(irVar(p.name, bv), irLit(2)))))
    elif p.ty.kind == rtyArray:
      return (false, "array parameters are outside the loop/recursion " &
        "rendering family", "", "", @[])
    elif p.ty.kind in {rtyRef, rtyAdt, rtyFloat}:
      pres.add(rustTypeRangePrecondition(p.name, p.ty))
  var loweredPres: seq[string] = @[]
  var assumptionCanonicals: seq[string] = @[]
  for pre in pres:
    let lowered = lowerIRExprToLean(pre.pred, sh.paramNames)
    if lowered.len == 0:
      return (false, "width precondition outside the bounded rendering subset",
        "", "", @[])
    loweredPres.add(lowered)
    assumptionCanonicals.add($pre.origin & ":" &
                             canonicalizePredicate(pre.pred))
  var binderPart = "\u2200 "
  for i, p in canonical.params:
    if i > 0:
      binderPart.add(") (")
    else:
      binderPart.add("(")
    binderPart.add(p.name & " : Int")
  binderPart.add("), ")
  for lowered in loweredPres:
    binderPart.add(lowered & arrow)
  let proposition = binderPart & postText
  src.add("\ntheorem " & f & "_post :\n")
  src.add("  " & proposition & " := by\n")
  var introLine = "  intro"
  for p in canonical.params:
    introLine.add(" " & p.name)
  for i in 0 ..< loweredPres.len:
    var hyp = "h" & $i
    while sh.paramNames.contains(hyp):
      hyp = hyp & "_h"
    introLine.add(" " & hyp)
  src.add(introLine & "\n")
  src.add("  unfold " & f & "\n")
  var postArgs: seq[tuple[name: string]] = @[]
  for p in canonical.params:
    postArgs.add((name: p.name))
  postArgs.add((name: "k"))
  if sh.isLoop:
    for v in sh.stateVars:
      postArgs.add((name: v))
  let postGo = lowerPostconditionToLean(specPost, goName, postArgs, sh.hoNames)
  if postGo.len == 0:
    return (false, "spec postcondition outside the bounded rendering subset " &
      "for the induction hypothesis", "", "", @[])
  var fuelText = ""
  var invIr: IRExpr = nil
  if sh.isLoop:
    let lc = loopContract.get()
    if lc.invariant == nil:
      return (false, "loop renderer: sidecar loop invariant expression is empty",
        "", "", @[])
    fuelText = lowerIRExprToLean(lc.fuel, sh.hoNames)
    if fuelText.len == 0:
      return (false, "loop/recursion renderer: fuel relation outside the " &
        "bounded lowering subset (over the parameters and loop variables)",
        "", "", @[])
    invIr = lc.invariant
  else:
    fuelText = sh.recMeasureName
  let kEqText = "((k : Int) = " & fuelText & ")"
  var hypText = "(" & kEqText & ")"
  if invIr != nil:
    let invText = lowerIRExprToLean(invIr, sh.hoNames)
    if invText.len == 0:
      return (false, "loop renderer: sidecar loop invariant outside the " &
        "bounded lowering subset (over the parameters and loop variables)",
        "", "", @[])
    hypText.add(" \u2227 (" & invText & ")")
  # For the recursion family the measure parameter IS the generalized
  # state, so hgo quantifies every parameter; for the loop family the
  # parameters are loop-invariant outer context and hgo quantifies only the
  # fuel `k` and the loop-carried state variables.
  var hgoBinder = "\u2200 (k : Nat)"
  if sh.isLoop:
    if sh.stateVars.len > 0:
      hgoBinder.add(" (")
      for i, v in sh.stateVars:
        if i > 0: hgoBinder.add(" ")
        hgoBinder.add(v)
      hgoBinder.add(" : Int)")
  else:
    for p in canonical.params:
      hgoBinder.add(" (" & p.name & " : Int)")
  var stateIntro = ""
  for v in sh.stateVars:
    stateIntro.add(" " & v)
  src.add("  have hgo : " & hgoBinder & ", " & hypText & arrow & postGo &
          " := by\n")
  src.add("    intro k\n")
  src.add("    induction k with\n")
  src.add("    | zero =>\n")
  src.add("      intro" & stateIntro & " h\n")
  src.add("      simp only [" & goName & "]\n")
  src.add("      grind\n")
  src.add("    | succ j ih =>\n")
  src.add("      intro" & stateIntro & " h\n")
  src.add("      simp only [" & goName & "]\n")
  src.add("      grind\n")
  var exactLine = "  exact hgo" & fuelApp
  var initLine = ""
  if sh.isLoop:
    for i in 0 ..< sh.loopInits.len:
      let it = lowerIrForTemplate(sh.loopInits[i], sh.paramNames, goName,
                                  false, "")
      initLine.add(" (" & it & ")")
  else:
    for p in canonical.params:
      initLine.add(" " & p.name)
  exactLine.add(initLine)
  exactLine.add(" (by grind)")
  src.add(exactLine & "\n")
  (true, "", src, proposition, assumptionCanonicals)

func renderRustLoopOrRecursionLean(canonical: RustCanonical;
    rustCanonicalDigest: string; specPost: IRExpr;
    loopContract: Option[RustLoopContract]): RustObligationRender {.
    raises: [].} =
  ## v1.91 (issue #985): the bounded loop / structural recursion template
  ## family. Engine: Lean 4 kernel induction on the structural fuel `k`
  ## (Nat) - no SMT / CHC solver result is involved. Termination is justified
  ## by the sidecar fuel ranking (loop) or the structural measure parameter
  ## (recursion): the helper recurses on fuel `k`; the induction's base case
  ## `k = 0` closes only when the guard is false there (loop, from the
  ## invariant + fuel relation) or the non-recursive base branch is reached
  ## (recursion, from the measure relation `k = measure`).
  let expr = canonicalCollapsedExpr(canonical)
  if expr == nil:
    return RustObligationRender(ok: false,
      reason: "loop/recursion renderer requires a collapsed rrvExpr body")
  let prep = loopRecPrepare(canonical, expr, loopContract)
  if not prep.ok:
    return RustObligationRender(ok: false, reason: prep.reason)
  let defs = loopRecDefs(canonical, prep.shape, loopContract)
  if not defs.ok:
    return RustObligationRender(ok: false, reason: defs.reason)
  let thm = loopRecTheorem(canonical, prep.shape, specPost, loopContract,
                           defs.src, defs.fuelApp)
  if not thm.ok:
    return RustObligationRender(ok: false, reason: thm.reason)
  let obligationId = computeObligationId(
    subject = "rust:" & canonical.modulePath & ":" & canonical.funcName,
    kind = okContractPost,
    canonicalAssumptions = thm.assumptionCanonicals.join("|"),
    canonicalPredicate = canonicalizePredicate(specPost),
    derivationRule = (if prep.shape.isLoop:
                      "rust-subject-v1/loop-fuel-induction"
                      else: "rust-subject-v1/structural-recursion-induction"),
    assumptionOrigin = aoUserDeclared)
  let templateHash = rustTemplateSkeletonHash(thm.src)
  if templateHash.len == 0:
    return RustObligationRender(ok: false, leanSource: thm.src,
      reason: "rendered loop/recursion source does not classify into the " &
              "template family (renderer/template divergence - fail-closed)")
  RustObligationRender(
    ok: true,
    obligationId: obligationId,
    proposition: thm.proposition,
    leanSource: thm.src,
    templateHash: templateHash,
    obligationDigest: sha256Hex(
      rustCanonicalDigest & "|" & thm.proposition & "|" & thm.src))

# ---------------------------------------------------------------------------
# Guard mode — declaration-free proof attempts (undeclared denominators)
# ---------------------------------------------------------------------------

func rustGuardGoals*(canonical: RustCanonical): seq[IRExpr] {.raises: [].} =
  ## One mechanical guard goal per DISTINCT `+` node of the INLINED body:
  ## `irLt(irAdd(lhs, rhs), irLit(2^width))` — the overflow obligation
  ## RELOCATED from hypothesis to GOAL (the declaration-free attempt's whole
  ## point: the caller never owed these, so nothing is laundered into an
  ## assumption). Same collection/dedup/first-occurrence discipline as the
  ## existing hypothesis collector (buildWidthPreconditions:
  ## collectAddNodes + canonicalizePredicate dedup), same width rule
  ## (subjectWidthBits — v1 subjects are width-uniform), operands reused
  ## verbatim via rustOverflowPrecondition. Empty for no-arithmetic bodies
  ## and for any derivation/validation failure (the caller has already
  ## classified those — eaAgree — so empty simply means "no goals").
  let derivation = rustCanonicalToIr(canonical)
  if not derivation.ok:
    return
  let body = inlineLets(derivation.body)
  let width = subjectWidthBits(canonical)
  if width == 0 or (width != 64 and widthBound(width).isNone):
    return
  var adds: seq[IRExpr] = @[]
  collectAddNodes(body, adds)
  var seen: seq[string] = @[]
  for node in adds:
    let goal = rustOverflowPrecondition(node, width).pred
    let canon = canonicalizePredicate(goal)
    if canon notin seen:
      seen.add(canon)
      result.add(goal)

proc renderRustGuardObligationLean*(canonical: RustCanonical;
                                    rustCanonicalDigest: string;
                                    goal: IRExpr): RustObligationRender {.
    raises: [].} =
  ## GUARD MODE of the closed-template renderer: hypotheses are the
  ## TYPE-DERIVED RANGES ONLY (aoTypeDerived, one per int param — the SAME
  ## range-construction path rustTypeRangePrecondition), the post is the
  ## guard goal itself, and the caller-overflow conditions appear NOWHERE as
  ## hypotheses. Spike S1 (tmp/guard_spike/s1_s6_render.nim) showed why the
  ## standard renderer must never mint a guard: with specPost = the overflow
  ## condition, the collected body hypothesis equals the goal → trivial
  ## accept = theater. Template emission, lowering reuse, refusals, and
  ## identity digests mirror renderRustObligationLean exactly; the only
  ## divergence is the hypothesis set (ranges only) and the identity's
  ## derivationRule/origin, which keep a guard artifact's C4 identity
  ## DISTINCT from any declared-spec artifact. The record is evidence of an
  ## ATTEMPT — never mint-admissible on its own (undeclared lane entries
  ## issue no certificate; the lane classification stays "unknown").
  # 0. The same refusals as the standard renderer (nil goal, zero params,
  #    reserved 'result', 64-hex digest; canonical validation; the bool/width
  #    refusals fire in the def-signature/range loops below, exactly as in
  #    renderRustObligationLean).
  let v = validateRustCanonical(canonical)
  if v != rceNone:
    return RustObligationRender(ok: false,
      reason: "canonical failed validation: " & rustCanonicalErrorReason(v))
  if canonical.funcName.len == 0:
    return RustObligationRender(ok: false, reason: "canonical has no function name")
  if canonical.params.len == 0:
    return RustObligationRender(ok: false,
      reason: "zero-parameter subjects are outside the rendered family v1 " &
              "(fail-closed scope choice)")
  if rustCanonicalDigest.len != 64:
    return RustObligationRender(ok: false,
      reason: "rustCanonicalDigest is not a SHA256 hex digest")
  if goal.isNil:
    return RustObligationRender(ok: false, reason: "guard goal is empty")

  # 1+2. The Nim-leg derivation, SSA-inlined, lowered — byte-identical to the
  #      standard renderer's body path (VERBATIM lowering reuse).
  let derivation = rustCanonicalToIr(canonical)
  if not derivation.ok:
    return RustObligationRender(ok: false,
      reason: "Nim-leg derivation failed: " & derivation.error)
  let body = inlineLets(derivation.body)
  var paramNames = initHashSet[string]()
  for p in canonical.params:
    if p.ty.kind == rtyArray:
      return RustObligationRender(ok: false,
        reason: "array parameters are outside the guard-obligation family")
    if p.name.len == 0:
      return RustObligationRender(ok: false, reason: "unnamed parameter")
    if p.name == "result":
      return RustObligationRender(ok: false,
        reason: "'result' is reserved as the postcondition free variable")
    paramNames.incl(p.name)
  if usesHeapSymbol(body) or usesHeapSymbol(goal):
    return RustObligationRender(ok: false,
      reason: "heap handle symbols are outside the guard-obligation family v1")
  let loweredBody = lowerIRExprToLean(body, paramNames)
  if loweredBody.len == 0:
    return RustObligationRender(ok: false,
      reason: "lowered body outside the bounded rendering subset")

  # 3. Hypotheses: the type-derived ranges ONLY — no overflow condition is
  #    ever assumed here (the goal IS the overflow condition).
  var loweredPres: seq[string] = @[]
  var assumptionCanonicals: seq[string] = @[]
  for p in canonical.params:
    if p.ty.kind != rtyInt:
      continue
    if widthBound(p.ty.widthBits).isNone and p.ty.widthBits != 64:
      return RustObligationRender(ok: false,
        reason: "width precondition unrepresentable for the recorded types")
    let rangePre = rustTypeRangePrecondition(p.name, p.ty)
    let lowered = lowerIRExprToLean(rangePre.pred, paramNames)
    if lowered.len == 0:
      return RustObligationRender(ok: false,
        reason: "width precondition outside the bounded rendering subset")
    loweredPres.add(lowered)
    assumptionCanonicals.add($rangePre.origin & ":" &
      canonicalizePredicate(rangePre.pred))

  # 4. The guard goal as the post (no `result` in a guard goal — the
  #    postcondition lowering still binds it if one ever appeared).
  let postText = lowerPostconditionToLean(goal, canonical.funcName, canonical.params, paramNames)
  if postText.len == 0:
    return RustObligationRender(ok: false,
      reason: "guard goal outside the bounded rendering subset (free " &
              "variables must be parameters or 'result')")

  # 5. The template — same family emission as the standard renderer.
  var defSig = "def " & canonical.funcName & " : "
  for p in canonical.params:
    let lt = irTypeToLeanTy(rustIrType(p.ty))
    if lt.len == 0:
      return RustObligationRender(ok: false,
        reason: "param type outside the width-uniform Int domain")
    defSig.add(lt & " → ")
  defSig.add("Int")
  var binder = "fun"
  for p in canonical.params:
    binder.add(" " & p.name)
  var src = defSig & " :=\n  " & binder & " => " & loweredBody & "\n"

  let needsUnfold = containsIdentToken(postText, canonical.funcName)
  var binderPart = "∀ ("
  for i, p in canonical.params:
    if i > 0:
      binderPart.add(") (")
    binderPart.add(p.name & " : Int")
  binderPart.add("), ")
  for lowered in loweredPres:
    binderPart.add(lowered & " → ")
  let proposition = binderPart & postText
  src.add("\ntheorem " & canonical.funcName & "_post :\n")
  src.add("  " & proposition & " := by\n")
  var introLine = "  intro"
  for p in canonical.params:
    introLine.add(" " & p.name)
  for i in 0 ..< loweredPres.len:
    var hyp = "h" & $i
    while paramNames.contains(hyp):
      hyp = hyp & "_h"
    introLine.add(" " & hyp)
  src.add(introLine & "\n")
  if needsUnfold:
    src.add("  unfold " & canonical.funcName & "\n")
  src.add("  omega\n")

  # 6. Identity digests — the guard's OWN identity: origin aoTypeDerived
  #    (every hypothesis IS type-derived) and a distinct derivationRule, so a
  #    guard artifact can never share a C4 identity with a declared-spec one.
  let obligationId = computeObligationId(
    subject = "rust:" & canonical.modulePath & ":" & canonical.funcName,
    kind = okContractPost,
    canonicalAssumptions = assumptionCanonicals.join("|"),
    canonicalPredicate = canonicalizePredicate(goal),
    derivationRule = "rust-subject-v1/guard-omega",
    assumptionOrigin = aoTypeDerived)
  let templateHash = rustTemplateSkeletonHash(src)
  if templateHash.len == 0:
    return RustObligationRender(ok: false,
      reason: "rendered source does not classify into the template family " &
              "(renderer/template divergence — fail-closed)")
  RustObligationRender(
    ok: true,
    obligationId: obligationId,
    proposition: proposition,
    leanSource: src,
    templateHash: templateHash,
    obligationDigest: sha256Hex(
      rustCanonicalDigest & "|" & proposition & "|" & src))

# ---------------------------------------------------------------------------
# RustBoundedClaim — the mint gate's input record
# ---------------------------------------------------------------------------

type RustBoundedClaim* = object
  ## Measured at the Rust lane, re-verified at mint (cert_writer.nim). All
  ## fields are digests over THIS run's artifacts — nothing here is authority
  ## by itself; the gate refuses unless every field co-binds with the
  ## certificate input and the accepted kernel artifact.
  templateHash*: string
    ## skeleton hash of the rendered artifact (must be an allowlist member)
  rustCanonicalDigest*: string
    ## the RustCanonical wire sha256 (ExtractionAgreementResult.nimDigest);
    ## must equal the certificate's irHash
  obligationDigest*: string
    ## H(rustCanonicalDigest | proposition | leanSource) — the co-binding of
    ## proposition, obligation, and canonical digests
  extractorIdentity*: string
    ## the extractor identity measured at extraction time; mint refuses unless
    ## it equals the CURRENT pinned reference extractor identity

func rustBoundedClaimRefusal*(claim: RustBoundedClaim; irHash: string;
                              leanProposition: string; leanSource: string):
    string {.raises: [].} =
  ## "" = the claim co-binds; otherwise the precise refusal reason. Pure —
  ## the extractor-identity half is `rustExtractorIdentityRefusal` (measured).
  if not rustTemplateInFamily(leanSource):
    return "leanSource is not from the closed renderer template family " &
           "(free/unrecognized composition)"
  let sourceProp = rustPropositionFromSource(leanSource)
  if sourceProp.len == 0:
    return "proposition is not extractable from the accepted source"
  if sourceProp != leanProposition:
    return "persisted proposition does not match the accepted source's " &
           "proposition (co-binding failure)"
  if claim.templateHash != rustTemplateSkeletonHash(leanSource):
    return "templateHash does not match the accepted source's skeleton"
  if claim.rustCanonicalDigest != irHash:
    return "rustCanonicalDigest != certificate irHash (the claim does not " &
           "bind THIS extraction's canonical)"
  let recomputed = sha256Hex(claim.rustCanonicalDigest & "|" &
                             leanProposition & "|" & leanSource)
  if claim.obligationDigest != recomputed:
    return "obligationDigest does not co-bind (rustCanonicalDigest | " &
           "proposition | leanSource)"
  ""

# ---------------------------------------------------------------------------
# Extractor identity — measured, mint-time refusal (KAA :363-370 mirror)
# ---------------------------------------------------------------------------

proc rustExtractorIdentityDigest*(rcheckExe: string = ""): string {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Measure the CURRENT extractor identity with the SAME resolution order the
  ## differential worker uses (rust_extraction_agreement
  ## .runRustReferenceExtractorOnWire): explicit argument > AXIOM_RUSTCHECK_CMD
  ## env > the pinned Lean reference extractor source. Only the PINNED identity
  ## is mint-admissible: an env- or argument-pointed extractor records a
  ## distinct identity that the mint refusal (`rustExtractorIdentityRefusal`)
  ## rejects — the same recorded-vs-measured discipline as the KAA's
  ## toolchain-fingerprint refusal.
  if rcheckExe.len > 0:
    return "explicit|" & sha256Hex(rcheckExe)
  let envCmd = getEnv("AXIOM_RUSTCHECK_CMD", "")
  if envCmd.len > 0:
    return "explicit|" & sha256Hex(envCmd)
  let root = resolveRepoRoot()
  let pinnedSource = root / "proofs" / "IR" / "RustReferenceExtractor.lean"
  if not fileExists(pinnedSource):
    return "pinned|missing"
  try:
    "pinned|" & sha256Hex(readFile(pinnedSource))
  except CatchableError:
    "pinned|missing"

proc rustExtractorIdentityRefusal*(recorded: string): string {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Mint-time unauthorized-extractor rejection: the recorded identity must
  ## equal the CURRENT pinned reference-extractor identity. A divergence means
  ## the extractor changed (or was overridden) between extraction and mint —
  ## refuse issuance.
  let current = rustExtractorIdentityDigest()
  if recorded.len == 0:
    return "extractor identity was not recorded at extraction time"
  if recorded != current:
    return "extractor identity mismatch: recorded '" & recorded & "' != " &
           "current pinned '" & current & "' (unauthorized extractor)"
  ""

# ---------------------------------------------------------------------------
# Claim derivation (#1174 verifiedClaim binding: kernel-accepted + disproof)
# ---------------------------------------------------------------------------

func rustClaimForSignal(canonical: RustCanonical; specPost: IRExpr;
                        signal: ClaimSignal): Option[VerifiedClaim] {.raises: [].} =
  ## Shared derivation for the Rust lane claim signals. The specification
  ## artifact is captured from the SAME precondition set the renderer emits
  ## (buildWidthPreconditions over the inlined body) plus the caller's spec
  ## postcondition, so every Rust lane claim over one obligation shares one
  ## specificationId and differs only in outcome/assurance/claimId. The claim
  ## is derived through the single claim authority (deriveClaim); downstream
  ## is projection-only. Returns none when the canonical cannot be derived, the
  ## function name is empty, or the postcondition is nil.
  if specPost.isNil or validateRustCanonical(canonical) != rceNone:
    return none(VerifiedClaim)
  let derivation = rustCanonicalToIr(canonical)
  if not derivation.ok or canonical.funcName.len == 0:
    return none(VerifiedClaim)
  var funcDef = rustCanonicalToIrFuncDef(canonical, specPost)
  var pres: seq[IRExpr] = @[]
  for pre in buildWidthPreconditions(canonical, inlineLets(derivation.body)):
    pres.add(pre.pred)
  funcDef.preConditions = pres
  let bundle = captureEvidence(funcDef, soCanonicalDerived, "v1")
  let ctx = ClaimContext(
    subjectId: canonical.funcName,
    sourceIdentity: "",
    specification: bundle.specificationArtifact,
    semanticProfileId: SemanticProfileV1Hash,
    obligationGenerated: true,
    supported: true,
    dependenciesSatisfied: true,
    proofSignal: signal,
    evidenceBundle: bundle,
    policyId: "apV1")
  some(deriveClaim(ctx, apV1))

func rustKernelClaim*(canonical: RustCanonical; specPost: IRExpr):
    Option[VerifiedClaim] {.raises: [].} =
  ## Derive the VerifiedClaim behind a kernel-accepted Rust bounded-template
  ## obligation (#1174 verifiedClaim binding in engine callers). The proof
  ## signal is psKernelAccepted (assurance.kernelChecking=true, never psUnsat
  ## -- no SMT solver produced this acceptance). Returns none when the canonical
  ## cannot be derived, the function name is empty, or the postcondition is
  ## nil.
  rustClaimForSignal(canonical, specPost, psKernelAccepted)

func rustDisproofClaim*(canonical: RustCanonical; specPost: IRExpr):
    Option[VerifiedClaim] {.raises: [].} =
  ## Derive the VerifiedClaim behind a replay-confirmed Rust disproof (#1174
  ## replay/disproof claim binding). Same specification artifact as
  ## rustKernelClaim (one obligation, two possible outcomes), with proof
  ## signal psCounterexample (assurance.solverEvidence=true, kernelChecking=
  ## false, replayability=false -- the replay confirmation itself is carried by
  ## the writer's PROPOSITION_DISPROVED witness gate, not by the claim). The
  ## derived outcome MUST be clDisproved; anything else fails closed to none
  ## so no non-disproved claim can reach the negative certificate writer.
  let derived = rustClaimForSignal(canonical, specPost, psCounterexample)
  if derived.isNone:
    return none(VerifiedClaim)
  if derived.get().outcome != clDisproved:
    return none(VerifiedClaim)
  derived

{.pop.}
