## Issue #985 (v1.91) - bounded loop admission, structural recursion admission,
## loop invariant proof, structural recursion depth/error contract, and the
## fail-closed negative controls.
##
## Contract under test (end-to-end, the loop/recursion control-flow slice):
##   producer (LLBC Loop with a bool guard Switch + loop-carried state, or a
##     self-recursive Call with a structurally decreasing measure argument)
##     -> canonical rexLoop (wire tag 0x60) / rexRecCall (wire tag 0x61)
##     -> INV-4 dual derivation (Nim rustCanonicalToIr: irLoop lkWhile /
##        irRecCall; Lean RustReferenceExtractor: RExpr.loop_ / recCall_)
##        -> identical IR bytes (eaAgree)
##     -> closed-template induction renderer (go helper def + wrapper def +
##        theorem by induction on fuel k; Lean 4 kernel || nothing else)
##     -> real Lean kernel acceptance of the honest loop invariant / depth
##        contracts and refusal of wrong contracts.
##   Negative controls: an unbounded loop (no guard Switch), a loop re-assigning
##   a parameter, and a non-structural self call fail closed with named reasons.

import std/[json, options, os, strutils, unittest]

import core/crypto/hash_kernel
import core/results
import core/trusted/axiom_ir
import core/trusted/ir_to_smt
import core/trusted/rust_canonical
import cli/rust_lane_cli
import verification/llbc_to_canonical
import verification/rust_ast_wire
import verification/extraction_agreement
import verification/rust_extraction_agreement
import verification/rust_obligation_render
import verification/obligation/canonical_verification
import verification/obligation/lean_kernel_boundary

let FixturePath =
  currentSourcePath().parentDir().parentDir() / "fixtures" / "rust" /
    "axiom_loop_probe" / "axiom_loop_probe.llbc"
let fixturePresent = fileExists(FixturePath)

proc repoRoot(): string =
  absolutePath("../..", currentSourcePath().parentDir)

let
  RepoRoot = repoRoot()
  lakePresent = findExe("lake").len > 0
  leanProjectBuilt = fileExists(RepoRoot / "proofs" / ".lake" / "build" /
    "lib" / "lean" / "IR" / "AxiomIRExpr.olean")

if not fixturePresent:
  echo "SKIP: measured loop probe fixture not found at " & FixturePath &
    " - inline canonical-level suites still run (explicit skip, not a failure)"
if not (lakePresent and leanProjectBuilt):
  echo "SKIP: lake/proofs/.lake unavailable - INV-4 differential and kernel suites skip (environment, not a failure)"

const
  SpecPath = "axiom.specs.json"
  FnScan = "axiom_loop_probe::scan_byte"
  FnZeros = "axiom_loop_probe::count_zeros"
  FnDepth = "axiom_loop_probe::remaining_depth"
  FnDown = "axiom_loop_probe::count_down"
  FnErr = "axiom_loop_probe::error_at_zero"
  FnUnbounded = "axiom_loop_probe::unbounded_loop"
  FnForever = "axiom_loop_probe::loop_forever"
  FnAlways = "axiom_loop_probe::always_recurses"

proc fixtureDir(): string =
  FixturePath.parentDir()

proc specEntry(fn: string): JsonNode =
  let doc = parseJson(readFile(fixtureDir() / SpecPath))
  doc["specs"][fn]

proc findRecCall(e: RustExpr): RustExpr =
  ## Locate the nested structural self-call inside a collapsed expression tree
  ## (the measured `if n == 0 { base } else { ... rec(n - 1) ... }` shape).
  if e == nil:
    return nil
  case e.kind
  of rexRecCall:
    result = e
  of rexBinaryOp:
    result = findRecCall(e.lhs)
    if result == nil:
      result = findRecCall(e.rhs)
  of rexIte:
    result = findRecCall(e.cond)
    if result == nil:
      result = findRecCall(e.thenExpr)
    if result == nil:
      result = findRecCall(e.elseExpr)
  of rexNot:
    result = findRecCall(e.notArg)
  else:
    discard

proc loadCanonical(f: LlbcFile; fn: string): RustCanonical =
  let r = llbcFunctionToCanonical(f.root, fn)
  check r.ok
  check r.error == rceNone
  check validateRustCanonical(r.canonical) == rceNone
  r.canonical

type LoopEnvEntry = tuple[name: string, ty: RustType]

proc parseSpecText(text: string; c: RustCanonical;
                   extra: seq[LoopEnvEntry] = @[]): SpecParseResult =
  var env: seq[SpecTypeEnvEntry] = @[]
  for p in c.params:
    env.add((name: p.name, ty: p.ty))
  for e in extra:
    env.add(e)
  parseClosedSpecPost(text, env, c.retType)

proc loopContractFor(c: RustCanonical; fn: string):
    tuple[ok: bool, lc: Option[RustLoopContract]] =
  let entry = specEntry(fn)
  let loopNode = entry{"loop"}
  if loopNode.isNil:
    return (true, none(RustLoopContract))
  var loopExpr: RustExpr = nil
  for s in c.body:
    if s.kind == rskAssign and s.rvalue.kind == rrvExpr:
      loopExpr = s.rvalue.expr
  if loopExpr == nil or loopExpr.kind != rexLoop:
    return (false, none(RustLoopContract))
  var extra: seq[LoopEnvEntry] = @[]
  for i, v in loopExpr.loopVars:
    extra.add((name: v, ty: loopExpr.loopVarTys[i]))
  let inv = parseSpecText(loopNode{"invariant"}.getStr(), c, extra)
  let fuel = parseSpecText(loopNode{"fuel"}.getStr(), c, extra)
  if not inv.ok or not fuel.ok:
    return (false, none(RustLoopContract))
  (true, some(RustLoopContract(invariant: inv.expr, fuel: fuel.expr)))

proc renderFor(c: RustCanonical; fn: string): tuple[ok: bool, rend: RustObligationRender] =
  let entry = specEntry(fn)
  let post = parseSpecText(entry{"post"}.getStr(), c)
  if not post.ok:
    return (false, RustObligationRender(ok: false, reason: "post: " & post.reason))
  let lcRes = loopContractFor(c, fn)
  if not lcRes.ok:
    return (false, RustObligationRender(ok: false, reason: "loop contract"))
  let rend = renderRustObligationLean(c, "0".repeat(64), post.expr, lcRes.lc)
  (rend.ok, rend)

suite "issue #985 v1.91 - producer admission: bounded loop and structural recursion shapes":
  test "scan_byte extracts to a rexLoop root with the measured state shape":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    check f.ok
    let c = loadCanonical(f, FnScan)
    check c.body.len == 2
    let root = c.body[0].rvalue.expr
    check root.kind == rexLoop
    check root.loopVars == @["i"]
    check root.loopVarTys.len == 1
    check root.loopVarTys[0].kind == rtyInt
    check root.loopVarTys[0].widthBits == 8
    check root.loopInits.len == 1
    check root.loopNext.len == 1
    check root.loopNext[0].kind == rexBinaryOp
    check root.loopNext[0].form == rboAdd
    check root.loopResultIdx == 0
    check root.loopGuard.kind == rexBinaryOp
    check root.loopGuard.form == rboAnd
    check root.loopGuard.rhs.kind == rexBinaryOp
    check root.loopGuard.rhs.form == rboNe
    check c.failureMode == rfmPanicOnOverflowObserved

  test "count_zeros extracts to a two-state rexLoop with a conditional next":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    let c = loadCanonical(f, FnZeros)
    let root = c.body[0].rvalue.expr
    check root.kind == rexLoop
    check root.loopVars == @["i", "acc"]
    check root.loopVarTys.len == 2
    check root.loopInits.len == 2
    check root.loopNext.len == 2
    # next(acc) is the conditional `if byte == 0 then acc + 1 else acc`
    check root.loopNext[1].kind == rexIte
    check root.loopNext[1].thenExpr.kind == rexBinaryOp
    # next(i) is i + 1
    check root.loopNext[0].kind == rexBinaryOp
    check root.loopNext[0].form == rboAdd
    check root.loopResultIdx == 1
    check root.loopGuard.form == rboLt

  test "remaining_depth extracts a collapsed tree carrying the structural self-call":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    let c = loadCanonical(f, FnDepth)
    let root = c.body[0].rvalue.expr
    # the measured `if n == 0 { 128 } else { let r = rec(n - 1); ... }` tree
    check root.kind == rexIte
    let rc = findRecCall(root)
    check rc != nil
    check rc.kind == rexRecCall
    check rc.recArgExprs.len == 1
    check rc.recArgExprs[0].kind == rexBinaryOp
    check rc.recArgExprs[0].form == rboSub
    check rc.recMeasureParam == 0

  test "count_down and error_at_zero extract collapsed trees carrying rexRecCall":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    for fn in [FnDown, FnErr]:
      checkpoint fn
      let c = loadCanonical(f, fn)
      let root = c.body[0].rvalue.expr
      let rc = findRecCall(root)
      check rc != nil
      check rc.kind == rexRecCall
      check rc.recMeasureParam == 0
      check rc.recArgExprs.len == 1
      check rc.recArgExprs[0].form == rboSub

suite "issue #985 v1.91 - negative controls fail closed with named reasons":
  test "unbounded loop (no boolean guard Switch) is rejected by name":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    let r = llbcFunctionToCanonical(f.root, FnUnbounded)
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("unbounded loop")
    check r.reason.contains("admitted bounded while shape")

  test "a loop that re-assigns its own parameter is rejected by name":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    let r = llbcFunctionToCanonical(f.root, FnForever)
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("re-assignment of parameter")
    check r.reason.contains("loop-carried local shape")

  test "a non-structural self-recursive call is rejected by name":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    let r = llbcFunctionToCanonical(f.root, FnAlways)
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("self-recursive Call")
    check r.reason.contains("structural-recursion shape")

  test "a loop function without the sidecar loop contract is refused with a named reason":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    let c = loadCanonical(f, FnScan)
    let post = parseSpecText(specEntry(FnScan){"post"}.getStr(), c)
    check post.ok
    let rend = renderRustObligationLean(c, "0".repeat(64), post.expr)
    check not rend.ok
    check rend.reason.contains("loop contract")
    check rend.reason.contains("invariant")
    check rend.reason.contains("fuel")

  test "a malformed sidecar loop contract fails closed at decode":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    let c = loadCanonical(f, FnScan)
    # wrong sort for the invariant (an integer expression)
    let badSort = parseSpecText("limit - i", c, @[(name: "i",
      ty: c.body[0].rvalue.expr.loopVarTys[0])])
    check badSort.ok
    check badSort.sort.kind == rtyInt
    # unknown identifier in the invariant
    let badIdent = parseSpecText("i <= limit && zzz == 0", c,
      @[(name: "i", ty: c.body[0].rvalue.expr.loopVarTys[0])])
    check not badIdent.ok

  test "the renderer refuses a nested loop or recursive call inside a branch":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    let c = loadCanonical(f, FnScan)
    # construct an ite root over the loop root: the loop is no longer the root
    var c2 = c
    let root = c.body[0].rvalue.expr
    c2.body[0].rvalue = RustRvalue(kind: rrvExpr,
      expr: RustExpr(kind: rexIte, cond: root, thenExpr: root, elseExpr: root))
    let post = parseSpecText(specEntry(FnScan){"post"}.getStr(), c)
    check post.ok
    let zeroFuel = RustLoopContract(invariant: post.expr,
      fuel: IRExpr(kind: irLit, litVal: 0, typ: irTypeBitVec64()))
    let rend = renderRustObligationLean(c2, "0".repeat(64), post.expr,
      some(zeroFuel))
    # classified straight-line path: the nested loop is outside the family
    check not rend.ok

suite "issue #985 v1.91 - wire round trip and INV-4 differential agreement":
  test "the admitted subjects round-trip the canonical wire byte-stably":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    for fn in [FnScan, FnZeros, FnDepth, FnDown, FnErr]:
      checkpoint fn
      let c = loadCanonical(f, fn)
      let w = serializeCanonicalWire(c)
      check w.ok
      let rw = deserializeCanonicalWire(w.bytes)
      check rw.ok
      let w2 = serializeCanonicalWire(rw.canonical)
      check w2.ok
      check w2.bytes == w.bytes

  test "every admitted subject agrees byte-equal on both INV-4 legs (eaAgree)":
    if not fixturePresent: skip()
    if not (lakePresent and leanProjectBuilt): skip()
    let f = parseLlbcFile(FixturePath)
    for fn in [FnScan, FnZeros, FnDepth, FnDown, FnErr]:
      checkpoint fn
      let c = loadCanonical(f, fn)
      let v = runRustExtractionAgreement(c, projectRoot = RepoRoot)
      check v.verdict == eaAgree
      check v.nimDigest.len == 64
      check v.nimDigest == v.leanDigest

suite "issue #985 v1.91 - induction obligation renders inside the family and the real Lean kernel accepts it":
  test "every admitted subject renders inside the closed template family":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    for fn in [FnScan, FnZeros, FnDepth, FnDown, FnErr]:
      checkpoint fn
      let c = loadCanonical(f, fn)
      let rr = renderFor(c, fn)
      check rr.ok
      check rustTemplateInFamily(rr.rend.leanSource)
      check rr.rend.leanSource.contains("_go :")
      check rr.rend.leanSource.contains("theorem " & c.funcName & "_post :")
      check rr.rend.leanSource.contains("induction k with")
      check rr.rend.leanSource.contains("exact hgo")

  test "the real Lean kernel accepts the honest loop invariant and depth contracts":
    if not fixturePresent: skip()
    if not (lakePresent and leanProjectBuilt): skip()
    let f = parseLlbcFile(FixturePath)
    for fn in [FnScan, FnZeros, FnDepth, FnDown, FnErr]:
      checkpoint fn
      let c = loadCanonical(f, fn)
      let rr = renderFor(c, fn)
      check rr.ok
      let kc = canonicalLeanKernelCheck(rr.rend.leanSource, timeoutMs = 180_000)
      check kc.isOk

  test "negative control: a wrong loop postcondition is refused by the kernel":
    if not fixturePresent: skip()
    if not (lakePresent and leanProjectBuilt): skip()
    let f = parseLlbcFile(FixturePath)
    let c = loadCanonical(f, FnScan)
    let wrong = parseSpecText("result == 0", c)
    check wrong.ok
    let lc = loopContractFor(c, FnScan)
    check lc.ok
    let rend = renderRustObligationLean(c, "0".repeat(64), wrong.expr, lc.lc)
    check rend.ok
    check rustTemplateInFamily(rend.leanSource)
    let kc = canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 180_000)
    check not kc.isOk

  test "negative control: a wrong fuel ranking is refused by the kernel":
    if not fixturePresent: skip()
    if not (lakePresent and leanProjectBuilt): skip()
    let f = parseLlbcFile(FixturePath)
    let c = loadCanonical(f, FnScan)
    let post = parseSpecText(specEntry(FnScan){"post"}.getStr(), c)
    check post.ok
    let inv = parseSpecText("0 <= i && i <= limit", c,
      @[(name: "i", ty: c.body[0].rvalue.expr.loopVarTys[0])])
    check inv.ok
    let badFuel = parseSpecText("limit", c,
      @[(name: "i", ty: c.body[0].rvalue.expr.loopVarTys[0])])
    check badFuel.ok
    let rend = renderRustObligationLean(c, "0".repeat(64), post.expr,
      some(RustLoopContract(invariant: inv.expr, fuel: badFuel.expr)))
    check rend.ok
    let kc = canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 180_000)
    check not kc.isOk

  test "negative control: a wrong recursion postcondition is refused by the kernel":
    if not fixturePresent: skip()
    if not (lakePresent and leanProjectBuilt): skip()
    let f = parseLlbcFile(FixturePath)
    let c = loadCanonical(f, FnDepth)
    let wrong = parseSpecText("result == 0", c)
    check wrong.ok
    let rend = renderRustObligationLean(c, "0".repeat(64), wrong.expr)
    check rend.ok
    check rustTemplateInFamily(rend.leanSource)
    let kc = canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 180_000)
    check not kc.isOk

suite "issue #980 - irRecCall type validation walks recArgs (regression)":
  test "validateExprTypes accepts an irRecCall with typed recArgs":
    let child = IRExpr(kind: irVar, varName: "n", varType: irTypeBitVec64(),
      typ: irTypeBitVec64())
    let call = IRExpr(kind: irRecCall, recArgs: @[child],
      typ: irTypeBitVec64())
    check validateExprTypes(call) == true

  test "validateExprTypes rejects an irRecCall with an untyped recArg":
    var badChild = IRExpr(kind: irVar, varName: "n", varType: irTypeBitVec64())
    badChild.typ = nil
    let call = IRExpr(kind: irRecCall, recArgs: @[badChild],
      typ: irTypeBitVec64())
    check validateExprTypes(call) == false

  test "validateIrTypes accepts a function whose body is an irRecCall":
    let child = IRExpr(kind: irVar, varName: "n", varType: irTypeBitVec64(),
      typ: irTypeBitVec64())
    let body = IRExpr(kind: irRecCall, recArgs: @[child],
      typ: irTypeBitVec64())
    let f = IRFuncDef(name: "depth",
      params: @[IRFuncParam(name: "n", ty: irTypeBitVec64())],
      retType: irTypeBitVec64(), body: body)
    check validateIrTypes(f) == true

  test "containsU64Lit walks irRecCall recArgs":
    let lit = IRExpr(kind: irLit, litVal: 7, litU64: 7'u64,
      typ: irTypeBitVec64())
    let call = IRExpr(kind: irRecCall, recArgs: @[lit],
      typ: irTypeBitVec64())
    check containsU64Lit(call) == true
    let plain = IRExpr(kind: irLit, litVal: 7, typ: irTypeBitVec64())
    let callPlain = IRExpr(kind: irRecCall, recArgs: @[plain],
      typ: irTypeBitVec64())
    check containsU64Lit(callPlain) == false

  test "collectExprDomainConstraints walks irRecCall recArgs":
    let lit = IRExpr(kind: irLit, litVal: 1, typ: irTypeBitVec64())
    let call = IRExpr(kind: irRecCall, recArgs: @[lit],
      typ: irTypeBitVec64())
    var res: seq[string] = @[]
    collectExprDomainConstraints(call, res)
    check res.len == 0
