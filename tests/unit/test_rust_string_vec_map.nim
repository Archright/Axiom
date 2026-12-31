## Issue #986 - v1.83 heap-handle ADTs slice (String/&str, Vec, Map).
##
## Contract under test (end-to-end, the smallest honest heap-handle slices):
##   producer (LLBC shared receiver reborrow + inherent len/is_empty Call on
##     an admitted shared heap handle &str, &String, &Vec<u8>, &BTreeMap,
##     &IndexMap)
##     -> canonical rrvHeapLen / rrvHeapIsEmpty over the parent handle place
##     -> rust_ast_wire 0x51 / 0x52 (one operand)
##     -> INV-4 dual derivation (Nim rustCanonicalToIr + Lean
##        RustReferenceExtractor) -> identical IR bytes (eaAgree)
##     -> closed-template Lean obligation renderer (heap symbols bound as
##        explicit function parameters) + real Lean kernel acceptance
##     -> closed spec grammar `len(<handle>)` (u64) / `is_empty(<handle>)`
##        (bool Prop).
##   Negative controls: &mut receiver / mutation, non-Deref projection,
##   non-shared mutability, unconsumed receiver temp, unknown callee, non-heap
##   handle, wrong dest sort, foreign call names in the IR lowering, spec
##   grammar wrong-sort argument, and alias/mutation-shaped rvalues all fail
##   closed.
##   C6 Map order contract: BTreeMap (sorted key order) and IndexMap
##   (insertion order) carry DISTINCT canonical tags (and thus distinct
##   handle sorts); len/is_empty are admitted for both, the iteration order
##   itself is NOT modeled.
##
## Runs standalone:
##   nim c -r --hints:off tests/unit/test_rust_string_vec_map.nim

import std/[json, os, sets, strutils, tables, unittest]
import core/results
import core/crypto/hash_kernel

import cli/rust_lane_cli
import core/trusted/axiom_ir
import core/trusted/axiom_ir_helpers
import core/trusted/rust_canonical
import verification/llbc_to_canonical
import verification/rust_ast_wire
import verification/extraction_agreement
import verification/rust_extraction_agreement
import verification/rust_obligation_render
import verification/obligation/canonical_verification
import verification/obligation/lean_kernel_boundary

## The committed measured extraction (charon 0.1.281).
let FixturePath =
  currentSourcePath().parentDir().parentDir() / "fixtures" / "rust" /
    "axiom_heap_probe" / "axiom_heap_probe.llbc"
let fixturePresent = fileExists(FixturePath)

proc repoRoot(): string =
  absolutePath("../..", currentSourcePath().parentDir)

let
  RepoRoot = repoRoot()
  lakePresent = findExe("lake").len > 0
  leanProjectBuilt = fileExists(RepoRoot / "proofs" / ".lake" / "build" /
    "lib" / "lean" / "IR" / "AxiomIRExpr.olean")

if not fixturePresent:
  echo "SKIP: measured heap probe fixture not found at " & FixturePath
if not (lakePresent and leanProjectBuilt):
  echo "SKIP: lake/proofs/.lake unavailable - INV-4 and kernel suites skip (environment, not a failure)"

const
  AdmittedSpecs = [
    ("str_len", "result == len(s)"),
    ("str_is_empty", "result == is_empty(s)"),
    ("str_len_eq", "result == (len(s) == len(t))"),
    ("string_len", "result == len(s)"),
    ("string_is_empty", "result == is_empty(s)"),
    ("vec_len", "result == len(v)"),
    ("vec_is_empty", "result == is_empty(v)"),
    ("map_len", "result == len(m)"),
    ("map_is_empty", "result == is_empty(m)"),
    ("idx_len", "result == len(m)"),
    ("idx_is_empty", "result == is_empty(m)"),
    ("btree_len", "result == len(m)")
  ]
  RejectedSpecs = ["mut_vec_len", "mut_string_push", "mut_vec_push", "str_tail"]

const
  StrTag = "&str"
  StringTag = "&alloc::string::String"
  VecTag = "&alloc::vec::Vec<u8, alloc::alloc::Global>"
  BTreeTag = "&alloc::collections::btree::map::BTreeMap<u8, u8, alloc::alloc::Global>"
  IndexMapTag = "&indexmap::map::IndexMap<u8, u8, std::hash::random::RandomState>"

proc specPostText(fn: string): string =
  for (name, post) in AdmittedSpecs:
    if name == fn:
      return post
  ""

proc specEnv(c: RustCanonical): seq[tuple[name: string, ty: RustType]] =
  result = @[]
  for p in c.params:
    result.add((p.name, p.ty))

proc withSpecPost(c: RustCanonical; fn: string): auto =
  parseClosedSpecPost(specPostText(fn), specEnv(c), c.retType)

# ---------------------------------------------------------------------------
# Canonical-level synthetic helper (negative controls on the canonical layer)
# ---------------------------------------------------------------------------

proc heapCanon(rvKind: RustRvalueKind; opPlace: string; paramTy: RustType;
               fname: string; retTy: RustType; opConst: bool = false): RustCanonical =
  ## A one-parameter canonical whose body is one Assign of the heap rvalue
  ## `rvKind` into the return place, with the given operand shape.
  var op = RustOperand(kind: ropMove, place: opPlace)
  if opConst:
    op = RustOperand(kind: ropConstant, value: 0'i64, valueU64: 0'u64,
                     ty: rustU64Type())
  let rv =
    if rvKind == rrvHeapLen:
      RustRvalue(kind: rrvHeapLen, heapLenOperand: op)
    else:
      RustRvalue(kind: rrvHeapIsEmpty, heapIsEmptyOperand: op)
  RustCanonical(
    modulePath: "synth",
    sourceIdentity: "0".repeat(64),
    funcName: fname,
    returnPlace: "_0",
    failureMode: rfmNoneObserved,
    params: @[RustParam(name: "h", ty: paramTy)],
    retType: retTy,
    body: @[
      RustStmt(kind: rskAssign, dest: "_0", rvalue: rv),
      RustStmt(kind: rskReturn)
    ])

proc synthRefType(mutableRef: bool; referent: string): RustType =
  RustType(kind: rtyRef, widthBits: 64, signedness: rsgUnsigned,
           typeTag: rustRefTypeTag(mutableRef, referent))

suite "issue #986 v1.83 - admissible heap handle type tags (SSOT)":
  test "the shared handle tags of the five admitted referents are admitted":
    for tag in [StrTag, StringTag, VecTag, BTreeTag, IndexMapTag]:
      checkpoint tag
      check rustHeapHandleReferent(tag) == tag[1 .. ^1]
      check rustHeapHandleSupported(tag)
    check rustHeapHandleReferent(StrTag) == rustStrBuiltinTypeTag()
    check rustStrBuiltinTypeTag() == "str"

  test "mutable handles and foreign referents fail closed":
    for tag in ["&mut alloc::string::String",
                "&mut alloc::vec::Vec<u8>",
                "&mut str",
                "&alloc::collections::btree::set::BTreeSet<u8, alloc::alloc::Global>",
                "&alloc::collections::HashMap<u8, u8>",
                "&u64", "u64", "", "&",
                "&str_extra",
                "&alloc::vec::VecX<u8>",
                "&alloc::vec::Vec<u8>_suffix"]:
      checkpoint tag
      check not rustHeapHandleSupported(tag)

suite "issue #986 v1.83 - measured heap fixture: admitted subjects extract to canonical rrvHeapLen / rrvHeapIsEmpty":
  test "the twelve admitted subjects reach canonical heap rvalues with the parent handle place":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    check f.ok
    for (fn, _) in AdmittedSpecs:
      checkpoint fn
      let r = llbcFunctionToCanonical(f.root, "axiom_heap_probe::" & fn)
      check r.ok
      check r.error == rceNone
      check validateRustCanonical(r.canonical) == rceNone
      var sawHeap = false
      var heapCount = 0
      for s in r.canonical.body:
        if s.kind == rskAssign and s.rvalue.kind in {rrvHeapLen, rrvHeapIsEmpty}:
          sawHeap = true
          inc heapCount
          let op = if s.rvalue.kind == rrvHeapLen:
                     s.rvalue.heapLenOperand else: s.rvalue.heapIsEmptyOperand
          check op.kind == ropMove
          check op.place.len > 0
          # the operand is the PARENT handle parameter of the canonical signature
          var found = false
          for p in r.canonical.params:
            if p.name == op.place:
              found = true
              check p.ty.kind == rtyRef
              check rustHeapHandleSupported(p.ty.typeTag)
          check found
          if fn.endsWith("_len") or fn == "str_len_eq":
            check s.rvalue.kind == rrvHeapLen
          else:
            check s.rvalue.kind == rrvHeapIsEmpty
      check sawHeap
      check heapCount >= 1

  test "the measured parameter handle tags match the five admitted referents":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    let expected = {
      "str_len": StrTag, "str_is_empty": StrTag, "str_len_eq": StrTag,
      "string_len": StringTag, "string_is_empty": StringTag,
      "vec_len": VecTag, "vec_is_empty": VecTag,
      "map_len": BTreeTag, "map_is_empty": BTreeTag,
      "idx_len": IndexMapTag, "idx_is_empty": IndexMapTag,
      "btree_len": BTreeTag
    }.toTable
    for (fn, _) in AdmittedSpecs:
      checkpoint fn
      let r = llbcFunctionToCanonical(f.root, "axiom_heap_probe::" & fn)
      check r.ok
      check r.canonical.params[0].ty.kind == rtyRef
      check r.canonical.params[0].ty.typeTag == expected[fn]

  test "the four negative-control subjects fail closed with named reasons":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    for fn in RejectedSpecs:
      checkpoint fn
      let r = llbcFunctionToCanonical(f.root, "axiom_heap_probe::" & fn)
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.len > 0
      check r.canonical.body.len == 0

  test "the negative controls are alias/mutation out-of-domain shapes":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    let mutVec = llbcFunctionToCanonical(f.root, "axiom_heap_probe::mut_vec_len")
    check mutVec.reason.contains("not an admitted heap handle shared reference")
    let pushStr = llbcFunctionToCanonical(f.root, "axiom_heap_probe::mut_string_push")
    check pushStr.reason.contains("only Shared admitted")
    let pushVec = llbcFunctionToCanonical(f.root, "axiom_heap_probe::mut_vec_push")
    check pushVec.reason.contains("only Shared admitted")
    let tail = llbcFunctionToCanonical(f.root, "axiom_heap_probe::str_tail")
    check tail.reason.contains("Aggregate")

suite "issue #986 v1.83 - wire round trip (0x51 / 0x52)":
  test "every admitted function's canonical wire round-trips byte-stably":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    for (fn, _) in AdmittedSpecs:
      checkpoint fn
      let r = llbcFunctionToCanonical(f.root, "axiom_heap_probe::" & fn)
      check r.ok
      let w = serializeCanonicalWire(r.canonical)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      check validateRustCanonical(dec.canonical) == rceNone
      let re = serializeCanonicalWire(dec.canonical)
      check re.ok
      check re.bytes == w.bytes

  test "the new rvalue tags are append-only 0x51 / 0x52":
    check rwHeapLen == 0x51'u8
    check rwHeapIsEmpty == 0x52'u8
    check rwHeapLen != rwHeapIsEmpty

  test "an unknown rvalue tag (0x53 was the pre-v1.95 sentinel; 0xFE is unassigned) fails closed in the wire decoder":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    let r = llbcFunctionToCanonical(f.root, "axiom_heap_probe::str_len")
    check r.ok
    let w = serializeCanonicalWire(r.canonical)
    check w.ok
    var buf = w.bytes
    var flipped = false
    for i in 0 ..< buf.len:
      if buf[i] == rwHeapLen and (i mod 8) == 0:
        buf[i] = 0xFE'u8
        flipped = true
        break
    check flipped
    let dec = deserializeCanonicalWire(buf)
    check not dec.ok
    check dec.error == rweUnsupportedKind

  test "the rvalue decoder rejects a bogus trailing rvalue tag":
    var rd = WireReader(data: @[byte 0xFE, 0, 0, 0, 0, 0, 0, 0], pos: 0)
    var rv: RustRvalue
    var err: RustWireError
    var kind = ""
    let ok = deserializeRvalueWire(rd, rv, err, kind)
    check not ok
    check err == rweUnsupportedKind

  test "canonical validation rejects a constant operand for heap rvalues":
    let cLen = heapCanon(rrvHeapLen, "", synthRefType(false, "str"),
                         "h_len_const", rustU64Type(), opConst = true)
    check validateRustCanonical(cLen) == rceUnsupportedGrammar
    let cEmpty = heapCanon(rrvHeapIsEmpty, "", synthRefType(false, "str"),
                           "h_empty_const", rustBoolType(), opConst = true)
    check validateRustCanonical(cEmpty) == rceUnsupportedGrammar

suite "issue #986 v1.83 - closed spec grammar len(...) / is_empty(...)":
  test "the twelve sidecar specs are admitted by the spec grammar":
    if not fixturePresent: skip()
    let specsPath = FixturePath.parentDir() / "axiom.specs.json"
    check fileExists(specsPath)
    let specs = parseJson(readFile(specsPath))["specs"]
    let f = parseLlbcFile(FixturePath)
    for (fn, post) in AdmittedSpecs:
      checkpoint fn
      let r = llbcFunctionToCanonical(f.root, "axiom_heap_probe::" & fn)
      check r.ok
      let entry = specs{"axiom_heap_probe::" & fn}
      check not entry.isNil
      check entry["post"].getStr() == post
      let p = withSpecPost(r.canonical, fn)
      check p.ok
      if fn.endsWith("_len") or fn == "str_len_eq":
        # result == len(...) / result == (len(s) == len(t)): bool result for
        # the equality form, int result for the direct length form.
        check p.sort.kind in {rtyInt, rtyBool}
      else:
        check p.sort.kind == rtyBool
        check p.isProp
    check specs.len == AdmittedSpecs.len

  test "len() yields the u64 sort and is_empty() yields a bool Prop":
    let sTy = synthRefType(false, "str")
    let env = @[(name: "s", ty: sTy)]
    let lenP = parseClosedSpecPost("len(s)", env, rustU64Type())
    check lenP.ok
    check lenP.sort.kind == rtyInt
    check lenP.sort.widthBits == 64
    check lenP.expr.kind == irCall and lenP.expr.callName == "heapLen"
    let emptyP = parseClosedSpecPost("is_empty(s)", env, rustBoolType())
    check emptyP.ok
    check emptyP.sort.kind == rtyBool
    check emptyP.isProp
    check emptyP.expr.kind == irBinOp and emptyP.expr.binOp == boEq
    check emptyP.expr.binLhs.kind == irCall
    check emptyP.expr.binLhs.callName == "heapIsEmpty"

  test "spec grammar rejects non-handle and mutable-handle arguments":
    let sTy = synthRefType(false, "str")
    let mutTy = synthRefType(true, "alloc::string::String")
    let u64Ty = rustU64Type()
    let boolTy = rustBoolType()
    let hmTy = synthRefType(false, "alloc::collections::HashMap<u8, u8>")
    check not parseClosedSpecPost("len(x)", @[(name: "x", ty: u64Ty)], u64Ty).ok
    check not parseClosedSpecPost("is_empty(x)", @[(name: "x", ty: u64Ty)], boolTy).ok
    check not parseClosedSpecPost("len(x)", @[(name: "x", ty: boolTy)], u64Ty).ok
    check not parseClosedSpecPost("len(x)", @[(name: "x", ty: mutTy)], u64Ty).ok
    check not parseClosedSpecPost("is_empty(x)", @[(name: "x", ty: mutTy)], boolTy).ok
    check not parseClosedSpecPost("len(m)", @[(name: "m", ty: hmTy)], u64Ty).ok
    check not parseClosedSpecPost("len()", @[], u64Ty).ok
    check not parseClosedSpecPost("len(s", @[(name: "s", ty: sTy)], u64Ty).ok
    check not parseClosedSpecPost("len(s, t)",
      @[(name: "s", ty: sTy), (name: "t", ty: sTy)], u64Ty).ok
    check not parseClosedSpecPost("len(s) == len(s)", @[(name: "s", ty: mutTy)], boolTy).ok
    # the admitted handle sorts still parse the honest forms
    check parseClosedSpecPost("len(s) == len(t)",
      @[(name: "s", ty: sTy), (name: "t", ty: sTy)], boolTy).ok

  test "two different heap handle types do not compare equal in a spec":
    let env = @[(name: "a", ty: synthRefType(false, "str")),
                (name: "b", ty: synthRefType(false, "alloc::string::String"))]
    let p = parseClosedSpecPost("a == b", env, rustBoolType())
    check not p.ok
    check p.reason.contains("incompatible sorts")

suite "issue #986 v1.83 - INV-4 dual derivation and obligation rendering":
  test "every admitted function is INV-4 eaAgree and renders inside the template family":
    if not fixturePresent: skip()
    if not (lakePresent and leanProjectBuilt): skip()
    let f = parseLlbcFile(FixturePath)
    for (fn, _) in AdmittedSpecs:
      checkpoint fn
      let r = llbcFunctionToCanonical(f.root, "axiom_heap_probe::" & fn)
      check r.ok
      let verdict = runRustExtractionAgreement(r.canonical, projectRoot = RepoRoot)
      check verdict.verdict == eaAgree
      check verdict.nimDigest.len == 64
      check verdict.nimDigest == verdict.leanDigest
      let post = withSpecPost(r.canonical, fn)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64), post.expr)
      check rend.ok
      check rustTemplateInFamily(rend.leanSource)
      check rustBoundedTemplateFamilyHashes().len == 10

  test "the rendered heap obligations are accepted by the real Lean kernel":
    if not fixturePresent: skip()
    if not (lakePresent and leanProjectBuilt): skip()
    let f = parseLlbcFile(FixturePath)
    for (fn, _) in AdmittedSpecs:
      checkpoint fn
      let r = llbcFunctionToCanonical(f.root, "axiom_heap_probe::" & fn)
      check r.ok
      let post = withSpecPost(r.canonical, fn)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64), post.expr)
      check rend.ok
      let kc = canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 180_000)
      check kc.isOk

  test "negative control: 'result == true' for str_is_empty is refused by the kernel":
    if not fixturePresent: skip()
    if not (lakePresent and leanProjectBuilt): skip()
    let f = parseLlbcFile(FixturePath)
    let r = llbcFunctionToCanonical(f.root, "axiom_heap_probe::str_is_empty")
    check r.ok
    let post = parseClosedSpecPost("result == true",
      @[(name: "s", ty: r.canonical.params[0].ty)], r.canonical.retType)
    check post.ok
    let rend = renderRustObligationLean(r.canonical, "0".repeat(64), post.expr)
    check rend.ok
    check rustTemplateInFamily(rend.leanSource)
    let kc = canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 180_000)
    check not kc.isOk

  test "negative control: 'result == (len(s) == 0)' for str_is_empty is refused (no length-empty link assumed)":
    if not fixturePresent: skip()
    if not (lakePresent and leanProjectBuilt): skip()
    let f = parseLlbcFile(FixturePath)
    let r = llbcFunctionToCanonical(f.root, "axiom_heap_probe::str_is_empty")
    check r.ok
    let post = parseClosedSpecPost("result == (len(s) == 0)",
      @[(name: "s", ty: r.canonical.params[0].ty)], r.canonical.retType)
    check post.ok
    let rend = renderRustObligationLean(r.canonical, "0".repeat(64), post.expr)
    check rend.ok
    check rustTemplateInFamily(rend.leanSource)
    let kc = canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 180_000)
    check not kc.isOk

  test "negative control: 'result == 0' for str_len is refused by the kernel":
    if not fixturePresent: skip()
    if not (lakePresent and leanProjectBuilt): skip()
    let f = parseLlbcFile(FixturePath)
    let r = llbcFunctionToCanonical(f.root, "axiom_heap_probe::str_len")
    check r.ok
    let post = parseClosedSpecPost("result == 0",
      @[(name: "s", ty: r.canonical.params[0].ty)], r.canonical.retType)
    check post.ok
    let rend = renderRustObligationLean(r.canonical, "0".repeat(64), post.expr)
    check rend.ok
    let kc = canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 180_000)
    check not kc.isOk

  test "lowerIRExprToLean admits only the two heap symbols with arity one":
    let foreign = IRExpr(kind: irCall, callName: "otherCall",
                         callArgs: @[irVar("v", irTypeBitVec64())],
                         typ: irTypeBitVec64())
    let names = toHashSet(["v"])
    check lowerIRExprToLean(foreign, names).len == 0
    let arity2 = IRExpr(kind: irCall, callName: "heapLen",
                        callArgs: @[irVar("v", irTypeBitVec64()),
                                    irVar("v", irTypeBitVec64())],
                        typ: irTypeBitVec64())
    check lowerIRExprToLean(arity2, names).len == 0
    let arity0 = IRExpr(kind: irCall, callName: "heapIsEmpty",
                        callArgs: @[], typ: irTypeBitVec64())
    check lowerIRExprToLean(arity0, names).len == 0
    let okCall = IRExpr(kind: irCall, callName: "heapLen",
                        callArgs: @[irVar("v", irTypeBitVec64())],
                        typ: irTypeBitVec64())
    check lowerIRExprToLean(okCall, names) == "(heapLen v)"

  test "guard renderer refuses heap-handle symbols":
    let c = heapCanon(rrvHeapLen, "h", synthRefType(false, "str"),
                      "g_len", rustU64Type())
    check validateRustCanonical(c) == rceNone
    let d = rustCanonicalToIr(c)
    check d.ok
    let goal = IRExpr(kind: irBinOp, binOp: boEq,
      binLhs: irVar("result", irTypeBitVec64()),
      binRhs: irVar("h", irTypeBitVec64()), typ: irTypeBool())
    let g = renderRustGuardObligationLean(c, "0".repeat(64), goal)
    check not g.ok

suite "issue #986 v1.83 - canonical-level negative controls (aliasing / mutation fail closed)":
  test "a mutable handle canonical fails the Nim derivation":
    let c = heapCanon(rrvHeapLen, "h",
                      synthRefType(true, "alloc::vec::Vec<u8>"), "m_len", rustU64Type())
    check validateRustCanonical(c) == rceNone
    let d = rustCanonicalToIr(c)
    check not d.ok
    check d.error.contains("heap len on non-admitted handle type")
    let c2 = heapCanon(rrvHeapIsEmpty, "h",
                       synthRefType(true, "alloc::string::String"), "m_empty", rustBoolType())
    let d2 = rustCanonicalToIr(c2)
    check not d2.ok
    check d2.error.contains("heap is_empty on non-admitted handle type")

  test "a non-handle rtyRef (foreign referent) fails the Nim derivation":
    let c = heapCanon(rrvHeapLen, "h",
                      synthRefType(false, "alloc::collections::HashMap<u8, u8>"),
                      "hm_len", rustU64Type())
    let d = rustCanonicalToIr(c)
    check not d.ok
    check d.error.contains("heap len on non-admitted handle type")

  test "a heap rvalue over a scalar place fails closed":
    let c = heapCanon(rrvHeapLen, "h", rustU64Type(), "u_len", rustU64Type())
    let d = rustCanonicalToIr(c)
    check not d.ok

  test "a heap rvalue over an ADT (non-reference) handle fails closed":
    let adtTy = RustType(kind: rtyAdt, widthBits: 64, signedness: rsgUnsigned,
                         typeTag: "synth::Tag")
    let c = heapCanon(rrvHeapLen, "h", adtTy, "a_len", rustU64Type())
    check validateRustCanonical(c) == rceNone
    let d = rustCanonicalToIr(c)
    check not d.ok
    check d.error.contains("heap len on non-admitted handle type")
    let c2 = heapCanon(rrvHeapIsEmpty, "h", adtTy, "a_empty", rustBoolType())
    check validateRustCanonical(c2) == rceNone
    let d2 = rustCanonicalToIr(c2)
    check not d2.ok
    check d2.error.contains("heap is_empty on non-admitted handle type")

suite "issue #986 v1.83 - C6 Map order contract (BTreeMap sorted vs IndexMap insertion order)":
  test "BTreeMap and IndexMap are distinct canonical handle tags (never conflated)":
    check BTreeTag != IndexMapTag
    check rustHeapHandleSupported(BTreeTag)
    check rustHeapHandleSupported(IndexMapTag)
    check rustHeapHandleReferent(BTreeTag) ==
      "alloc::collections::btree::map::BTreeMap<u8, u8, alloc::alloc::Global>"
    check rustHeapHandleReferent(IndexMapTag) ==
      "indexmap::map::IndexMap<u8, u8, std::hash::random::RandomState>"
    check BTreeTag.startsWith("&alloc::collections::btree::map::BTreeMap<")
    check IndexMapTag.startsWith("&indexmap::map::IndexMap<")

  test "the measured IndexMap and BTreeMap subjects keep distinct handle sorts through extraction":
    if not fixturePresent: skip()
    let f = parseLlbcFile(FixturePath)
    let idx = llbcFunctionToCanonical(f.root, "axiom_heap_probe::idx_len")
    let btr = llbcFunctionToCanonical(f.root, "axiom_heap_probe::btree_len")
    check idx.ok
    check btr.ok
    check idx.canonical.params[0].ty.typeTag == IndexMapTag
    check btr.canonical.params[0].ty.typeTag == BTreeTag
    check idx.canonical.params[0].ty.typeTag != btr.canonical.params[0].ty.typeTag
    let iw = serializeCanonicalWire(idx.canonical)
    let bw = serializeCanonicalWire(btr.canonical)
    check iw.ok
    check bw.ok
    check iw.bytes != bw.bytes

  test "the C6 order contract is stated by type identity; iteration order is not modeled":
    let env = @[(name: "a", ty: synthRefType(false,
                    "alloc::collections::btree::map::BTreeMap<u8, u8>")),
                (name: "b", ty: synthRefType(false,
                    "indexmap::map::IndexMap<u8, u8>"))]
    let p = parseClosedSpecPost("a == b", env, rustBoolType())
    check not p.ok
    let lenBoth = parseClosedSpecPost("len(a) == len(b)", env, rustBoolType())
    check lenBoth.ok

  test "IndexMap and BTreeMap length/emptiness subjects agree across both INV-4 legs":
    if not fixturePresent: skip()
    if not (lakePresent and leanProjectBuilt): skip()
    let f = parseLlbcFile(FixturePath)
    for fn in ["idx_len", "idx_is_empty", "btree_len"]:
      checkpoint fn
      let r = llbcFunctionToCanonical(f.root, "axiom_heap_probe::" & fn)
      check r.ok
      let verdict = runRustExtractionAgreement(r.canonical, projectRoot = RepoRoot)
      check verdict.verdict == eaAgree
      let post = withSpecPost(r.canonical, fn)
      check post.ok
      let rend = renderRustObligationLean(r.canonical, "0".repeat(64), post.expr)
      check rend.ok
      check rustTemplateInFamily(rend.leanSource)
      let kc = canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 180_000)
      check kc.isOk
