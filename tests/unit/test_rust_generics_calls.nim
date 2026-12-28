## Issue #983 (v1.95) - trait impl admission, generic monomorphization and
## interprocedural calls in the certified subset.
##
## Contract under test (end-to-end, the trait/generics/call slice):
##   producer (LLBC trait impl method; monomorphized Instantiated decl; a
##     straight-line Call to a certified free function)
##     -> canonical rrvCall (wire tag 0x53) / Instantiated structured names
##     -> INV-4 dual derivation (Nim rustCanonicalToIr: irCall; Lean
##        RustReferenceExtractor: RRvalue.call -> RExpr.lower)
##        -> identical IR bytes (eaAgree)
##     -> closed-template compositional renderer (callee contract theorem +
##        wrapper theorem discharged by it; Lean 4 kernel acceptance)
##     -> real Lean kernel acceptance of the honest contracts and refusal of
##        wrong contracts.
##   Negative controls: generic fn in the default extraction, Call with
##   non-empty instantiation generics, malformed Instantiated elements,
##   missing/uncertified callee contract, wrong callee contract.

import std/[json, os, strutils, unittest]

import core/crypto/hash_kernel
import core/results
import core/trusted/axiom_ir
import core/trusted/rust_canonical
import verification/llbc_to_canonical
import verification/rust_ast_wire
import verification/extraction_agreement
import verification/rust_extraction_agreement
import verification/rust_obligation_render
import verification/obligation/canonical_verification
import verification/obligation/lean_kernel_boundary
import cli/rust_lane_cli
import core/types/results

let FixtureDir =
  currentSourcePath().parentDir().parentDir() / "fixtures" / "rust" /
    "axiom_generic_probe"
let DefaultLlbc = FixtureDir / "axiom_generic_probe.llbc"
let MonoLlbc = FixtureDir / "axiom_generic_probe_mono.llbc"
let fixturePresent = fileExists(DefaultLlbc) and fileExists(MonoLlbc)

proc repoRoot(): string =
  absolutePath("../..", currentSourcePath().parentDir)

let
  RepoRoot = repoRoot()
  lakePresent = findExe("lake").len > 0
  leanProjectBuilt = fileExists(RepoRoot / "proofs" / ".lake" / "build" /
    "lib" / "lean" / "IR" / "AxiomIRExpr.olean")

if not fixturePresent:
  echo "SKIP: measured generic probe fixture not found at " & DefaultLlbc &
    " - inline canonical-level suites still run (explicit skip, not a failure)"
if not (lakePresent and leanProjectBuilt):
  echo "SKIP: lake/proofs/.lake unavailable - INV-4 differential and kernel suites skip (environment, not a failure)"

const
  FnAdd = "axiom_generic_probe::add_one"
  FnWrap = "axiom_generic_probe::wrap_add_one"
  FnId = "axiom_generic_probe::id"
  FnIdU8 = "axiom_generic_probe::id::<u8>"
  FnUseId = "axiom_generic_probe::use_id"
  FnTag = "axiom_generic_probe::Dog::axiom_generic_probe::Marker::tag"

proc specEntry(fn: string): JsonNode =
  let doc = parseJson(readFile(FixtureDir / "axiom.specs.json"))
  doc["specs"][fn]

proc loadCanonical(f: LlbcFile; fn: string): RustCanonical =
  let r = llbcFunctionToCanonical(f.root, fn)
  check r.ok
  check r.error == rceNone
  check validateRustCanonical(r.canonical) == rceNone
  r.canonical

proc parseSpecText(text: string; c: RustCanonical): SpecParseResult =
  var env: seq[SpecTypeEnvEntry] = @[]
  for p in c.params:
    env.add((name: p.name, ty: p.ty))
  parseClosedSpecPost(text, env, c.retType)

if fixturePresent:
  suite "issue #983 - trait impl admission (v1.95)":

    test "monomorphic Self-only trait impl method is addressable and extracts":
      let f = parseLlbcFile(DefaultLlbc)
      check f.ok
      let tag = loadCanonical(f, FnTag)
      check tag.modulePath == "axiom_generic_probe"
      check tag.funcName == "tag"
      check tag.params.len == 1
      check tag.params[0].name == "self"
      check tag.params[0].ty.kind == rtyRef
      check tag.params[0].ty.typeTag == "&axiom_generic_probe::Dog"
      check tag.retType.kind == rtyInt and tag.retType.widthBits == 8

    test "trait impl method tag renders the closed family and is kernel-accepted":
      let f = parseLlbcFile(DefaultLlbc)
      let tag = loadCanonical(f, FnTag)
      let post = parseSpecText("result == 7", tag)
      check post.ok
      let rend = renderRustObligationLean(tag, "0".repeat(64), post.expr)
      check rend.ok
      check rustTemplateInFamily(rend.leanSource)
      check rustPropositionFromSource(rend.leanSource) == rend.proposition
      if lakePresent and leanProjectBuilt:
        let kc = canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 120_000)
        check kc.isOk

    test "negative control: wrong trait contract is refused by the kernel":
      let f = parseLlbcFile(DefaultLlbc)
      let tag = loadCanonical(f, FnTag)
      let post = parseSpecText("result == 8", tag)
      check post.ok
      let rend = renderRustObligationLean(tag, "0".repeat(64), post.expr)
      check rend.ok
      if lakePresent and leanProjectBuilt:
        let kc = canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 120_000)
        check not kc.isOk

  suite "issue #983 - generic monomorphization admission (v1.95)":

    test "default extraction: generic id<T> fails closed with the named reason":
      let f = parseLlbcFile(DefaultLlbc)
      check f.ok
      let r = llbcFunctionToCanonical(f.root, FnId)
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains(
        "generic parameter 'types' outside the closed v1 grammar (monomorphic only)")

    test "monomorphized extraction: id::<u8> is addressable and extracts":
      let f = parseLlbcFile(MonoLlbc)
      check f.ok
      let paths = llbcFunDeclNamePaths(f.root)
      var found = false
      for p in paths:
        if p.fullName == FnIdU8:
          found = true
          check p.lastSegment == "id"
      check found
      let idr = loadCanonical(f, FnIdU8)
      check idr.modulePath == "axiom_generic_probe"
      check idr.funcName == "id"
      check idr.params.len == 1
      check idr.params[0].ty.kind == rtyInt
      check idr.params[0].ty.widthBits == 8
      check idr.retType.kind == rtyInt and idr.retType.widthBits == 8

    test "monomorphized id::<u8> renders a standalone closed family source":
      # NOTE: the canonical keeps the measured funcName `id`; a standalone
      # `def id` collides with Lean's core `id`, so the kernel-accepted carrier
      # for the monomorphized generic is the compositional wrapper `use_id`
      # (whose callee def name is the folded structured key). The standalone
      # rendering still classifies into the closed template family.
      let f = parseLlbcFile(MonoLlbc)
      let idr = loadCanonical(f, FnIdU8)
      let post = parseSpecText("result == x", idr)
      check post.ok
      let rend = renderRustObligationLean(idr, "0".repeat(64), post.expr)
      check rend.ok
      check rustTemplateInFamily(rend.leanSource)
      check rustPropositionFromSource(rend.leanSource) == rend.proposition

    test "negative control: unsupported generic element shapes fail closed":
      var g = parseJson(readFile(MonoLlbc))
      # non-Other instantiation kind
      var mutated = false
      for fd in g["translated"]["fun_decls"].elems:
        let nm = fd["item_meta"]["name"]
        if nm.elems.len == 3 and nm.elems[2].hasKey("Instantiated"):
          nm.elems[2]["Instantiated"]["kind"] = %"Crate"
          mutated = true
      check mutated
      check llbcFunDeclNamePaths(g).len == 3
      let r = llbcFunctionToCanonical(g, FnIdU8)
      check r.reason.contains("not found")
      for fd in g["translated"]["fun_decls"].elems:
        let nm = fd["item_meta"]["name"]
        if nm.elems.len == 3 and nm.elems[2].hasKey("Instantiated"):
          let bare = llbcFunctionToCanonical(g, "id")
          check not bare.ok
          check bare.error == rceUnsupportedGrammar
          check bare.reason.contains("Instantiated element kind")

    test "negative control: non-empty params on Instantiated fails closed":
      var g = parseJson(readFile(MonoLlbc))
      var mutated = false
      for fd in g["translated"]["fun_decls"].elems:
        let nm = fd["item_meta"]["name"]
        if nm.elems.len == 3 and nm.elems[2].hasKey("Instantiated"):
          nm.elems[2]["Instantiated"]["params"]["types"] = %*[{"index": 0}]
          mutated = true
      check mutated
      let cov = llbcFunDeclCoverage(g)
      var bucket = ""
      for s in cov.skippedByReason: bucket.add(s.reason & "=" & $s.count)
      check bucket == "instantiated-unaddressable=1"
      let r = llbcFunctionToCanonical(g, "id")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("non-empty params 'types'")

    test "negative control: unsupported instantiation type argument fails closed":
      var g = parseJson(readFile(MonoLlbc))
      var mutated = false
      for fd in g["translated"]["fun_decls"].elems:
        let nm = fd["item_meta"]["name"]
        if nm.elems.len == 3 and nm.elems[2].hasKey("Instantiated"):
          nm.elems[2]["Instantiated"]["skip_binder"]["types"] =
            %*[{"Value": [999, {"Scalar": {"Integer": {"Unsigned": "I8"}}}]}]
          mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g, "id")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("Instantiated type argument")

    test "negative control: non-final Instantiated element is unaddressable":
      var g = parseJson(readFile(MonoLlbc))
      var mutated = false
      for fd in g["translated"]["fun_decls"].elems:
        let nm = fd["item_meta"]["name"]
        if nm.elems.len == 3 and nm.elems[2].hasKey("Instantiated"):
          let inst = nm.elems[2].copy()
          nm.elems.delete(2)
          nm.elems.insert(inst, 1)
          mutated = true
      check mutated
      let cov = llbcFunDeclCoverage(g)
      var bucket = ""
      for s in cov.skippedByReason: bucket.add(s.reason & "=" & $s.count)
      check bucket == "instantiated-unaddressable=1"

  suite "issue #983 - interprocedural call admission (v1.95)":

    test "wrap_add_one carries the rrvCall rvalue with the structured callee key":
      let f = parseLlbcFile(DefaultLlbc)
      let wrap = loadCanonical(f, FnWrap)
      var callSeen = false
      for s in wrap.body:
        if s.kind == rskAssign and s.rvalue.kind == rrvCall:
          callSeen = true
          check s.rvalue.callCallee == FnAdd
          check s.rvalue.callArgs.len == 1
          check s.rvalue.callArgs[0].kind == ropMove
          check s.rvalue.callRetType.kind == rtyInt
          check s.rvalue.callRetType.widthBits == 8
      check callSeen

    test "wire round-trip is byte-stable for the rrvCall canonical":
      let f = parseLlbcFile(DefaultLlbc)
      let wrap = loadCanonical(f, FnWrap)
      let w = serializeCanonicalWire(wrap)
      check w.ok
      let dec = deserializeCanonicalWire(w.bytes)
      check dec.ok
      check dec.canonical.body.len == wrap.body.len
      let re = serializeCanonicalWire(dec.canonical)
      check re.ok
      check re.bytes == w.bytes
      var callSeen = false
      for s in dec.canonical.body:
        if s.kind == rskAssign and s.rvalue.kind == rrvCall:
          callSeen = true
          check s.rvalue.callCallee == FnAdd
      check callSeen

    test "default extraction: use_id fails closed on the Call":
      let f = parseLlbcFile(DefaultLlbc)
      let r = llbcFunctionToCanonical(f.root, FnUseId)
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.startsWith("statement kind 'Call' outside the closed v1 grammar")

    test "monomorphized extraction: use_id calls id::<u8> via rrvCall":
      let f = parseLlbcFile(MonoLlbc)
      let useid = loadCanonical(f, FnUseId)
      var callSeen = false
      for s in useid.body:
        if s.kind == rskAssign and s.rvalue.kind == rrvCall:
          callSeen = true
          check s.rvalue.callCallee == FnIdU8
          check s.rvalue.callArgs.len == 1
      check callSeen

    test "negative control: Call with non-empty instantiation generics fails closed":
      var g = parseJson(readFile(DefaultLlbc))
      var mutated = false
      for fd in g["translated"]["fun_decls"].elems:
        let body = fd{"body"}{"Structured"}{"body"}{"statements"}
        if body.isNil: continue
        for st in body.elems:
          if st.hasKey("kind") and st["kind"].kind == JObject and
              st["kind"].hasKey("Call"):
            st["kind"]["Call"]["call"]["func"]["Regular"]["generics"]["types"] =
              %*[{"Deduplicated": 4}]
            mutated = true
      check mutated
      let r = llbcFunctionToCanonical(g, FnWrap)
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("non-empty generic argument 'types'")

    test "negative control: callee that is not a free function keeps the historical reason":
      var g = parseJson(readFile(MonoLlbc))
      # Append a synthetic impl-method decl (traits table empty, trait_impls
      # empty): its name path is not an all-Ident free function path, so the
      # Call admission refuses it with the historical reason.
      let fake = g["translated"]["fun_decls"].elems[0].copy()
      fake["item_meta"]["name"] = %*[
        {"Ident": ["axiom_generic_probe", 0]},
        {"Impl": {"Trait": 0}},
        {"Ident": ["add_one", 1]}]
      g["translated"]["fun_decls"].add(fake)
      let newIdx = g["translated"]["fun_decls"].elems.len - 1
      var mutated = false
      for fd in g["translated"]["fun_decls"].elems:
        let body = fd{"body"}{"Structured"}{"body"}{"statements"}
        if body.isNil: continue
        for st in body.elems:
          if st.hasKey("kind") and st["kind"].kind == JObject and
              st["kind"].hasKey("Call") and
              st["kind"]["Call"]["call"]["func"]["Regular"]["kind"]["Fun"].getInt() == 0:
            st["kind"]["Call"]["call"]["func"]["Regular"]["kind"]["Fun"] = %newIdx
            mutated = true
            break
      check mutated
      let r = llbcFunctionToCanonical(g, FnWrap)
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.startsWith("statement kind 'Call' outside the closed v1 grammar")

    test "negative control: argument sort mismatch fails closed by name":
      var g = parseJson(readFile(MonoLlbc))
      var mutated = false
      for fd in g["translated"]["fun_decls"].elems:
        let body = fd{"body"}{"Structured"}{"body"}{"statements"}
        if body.isNil: continue
        for st in body.elems:
          if st.hasKey("kind") and st["kind"].kind == JObject and
              st["kind"].hasKey("Call"):
            let args = st["kind"]["Call"]["call"]["args"]
            args.elems[0]["Move"]["ty"] =
              %*{"Value": [999, {"Scalar": {"Integer": {"Unsigned": "U32"}}}]}
            mutated = true
            break
      check mutated
      let r = llbcFunctionToCanonical(g, FnWrap)
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("argument sort does not match the callee parameter sort")

  suite "issue #983 - compositional renderer (v1.95)":

    test "wrap_add_one renders the compositional family (callee theorem + wrapper)":
      let f = parseLlbcFile(DefaultLlbc)
      let add = loadCanonical(f, FnAdd)
      let wrap = loadCanonical(f, FnWrap)
      let addPost = parseSpecText("result == x + 1", add)
      let wrapPost = parseSpecText("result == x + 1", wrap)
      check addPost.ok and wrapPost.ok
      let rend = renderRustObligationLean(wrap, "0".repeat(64), wrapPost.expr,
        callees = @[RustCalleeContract(canonical: add, post: addPost.expr)])
      check rend.ok
      check rustTemplateInFamily(rend.leanSource)
      check rustPropositionFromSource(rend.leanSource) == rend.proposition
      check rend.leanSource.contains("def wrap_add_one : Int → Int :=")
      check rend.leanSource.contains("def axiom_generic_probe_add_one :")
      check rend.leanSource.contains("private theorem axiom_generic_probe_add_one_post :")
      check rend.leanSource.contains("theorem wrap_add_one_post :")
      check rend.leanSource.contains("exact axiom_generic_probe_add_one_post x h0 h1")
      check rend.templateHash in rustBoundedTemplateFamilyHashes()
      if lakePresent and leanProjectBuilt:
        let kc = canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 120_000)
        check kc.isOk

    test "monomorphized use_id renders the compositional family over id::<u8>":
      let f = parseLlbcFile(MonoLlbc)
      let idr = loadCanonical(f, FnIdU8)
      let useid = loadCanonical(f, FnUseId)
      let idPost = parseSpecText("result == x", idr)
      let usePost = parseSpecText("result == x", useid)
      check idPost.ok and usePost.ok
      let rend = renderRustObligationLean(useid, "0".repeat(64), usePost.expr,
        callees = @[RustCalleeContract(canonical: idr, post: idPost.expr)])
      check rend.ok
      check rustTemplateInFamily(rend.leanSource)
      check rend.leanSource.contains("exact axiom_generic_probe_id_u8_post x h0")
      if lakePresent and leanProjectBuilt:
        let kc = canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 120_000)
        check kc.isOk

    test "kernel refuses a wrong wrapper contract":
      let f = parseLlbcFile(DefaultLlbc)
      let add = loadCanonical(f, FnAdd)
      let wrap = loadCanonical(f, FnWrap)
      let addPost = parseSpecText("result == x + 1", add)
      let wrongWrapPost = parseSpecText("result == x + 2", wrap)
      check wrongWrapPost.ok
      let rend = renderRustObligationLean(wrap, "0".repeat(64),
        wrongWrapPost.expr,
        callees = @[RustCalleeContract(canonical: add, post: addPost.expr)])
      check rend.ok
      if lakePresent and leanProjectBuilt:
        let kc = canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 120_000)
        check not kc.isOk

    test "negative control: kernel refuses a wrong callee contract":
      let f = parseLlbcFile(DefaultLlbc)
      let add = loadCanonical(f, FnAdd)
      let wrap = loadCanonical(f, FnWrap)
      let wrongAddPost = parseSpecText("result == x + 2", add)
      let wrapPost = parseSpecText("result == x + 1", wrap)
      let rend = renderRustObligationLean(wrap, "0".repeat(64), wrapPost.expr,
        callees = @[RustCalleeContract(canonical: add, post: wrongAddPost.expr)])
      check rend.ok
      if lakePresent and leanProjectBuilt:
        let kc = canonicalLeanKernelCheck(rend.leanSource, timeoutMs = 120_000)
        check not kc.isOk

    test "negative control: missing callee contract fails closed with named reason":
      let f = parseLlbcFile(DefaultLlbc)
      let wrap = loadCanonical(f, FnWrap)
      let wrapPost = parseSpecText("result == x + 1", wrap)
      let rend = renderRustObligationLean(wrap, "0".repeat(64), wrapPost.expr)
      check not rend.ok
      check rend.reason.contains("callee contract(s) were provided")
      check rend.reason.contains("exactly one certified callee contract is required")

    test "negative control: callee contract naming the wrapper is refused":
      let f = parseLlbcFile(DefaultLlbc)
      let wrap = loadCanonical(f, FnWrap)
      let wrapPost = parseSpecText("result == x + 1", wrap)
      let rend = renderRustObligationLean(wrap, "0".repeat(64), wrapPost.expr,
        callees = @[RustCalleeContract(canonical: wrap, post: wrapPost.expr)])
      check not rend.ok
      check rend.reason.contains("names the wrapper itself")

    test "negative control: callee contract with a mismatched return sort is refused":
      let f = parseLlbcFile(DefaultLlbc)
      let add = loadCanonical(f, FnAdd)
      let wrap = loadCanonical(f, FnWrap)
      let addPost = parseSpecText("result == x + 1", add)
      let wrapPost = parseSpecText("result == x + 1", wrap)
      # A u32 callee against the u8 wrapper: the parameter and return sorts
      # disagree with the call site.
      var wide = add
      wide.params[0].ty = rustU32Type()
      wide.retType = rustU32Type()
      let widePost = parseSpecText("result == x + 1", wide)
      check widePost.ok
      let rend = renderRustObligationLean(wrap, "0".repeat(64), wrapPost.expr,
        callees = @[RustCalleeContract(canonical: wide, post: widePost.expr)])
      check not rend.ok
      check rend.reason.contains("does not match callee parameter")

    test "negative control: an empty callee contract is refused":
      let f = parseLlbcFile(DefaultLlbc)
      let wrap = loadCanonical(f, FnWrap)
      let wrapPost = parseSpecText("result == x + 1", wrap)
      let rend = renderRustObligationLean(wrap, "0".repeat(64), wrapPost.expr,
        callees = @[RustCalleeContract()])
      check not rend.ok
      check rend.reason.contains("callee contract is empty")

  suite "issue #983 - INV-4 differential agreement (v1.95)":

    test "trait impl tag agrees across both extraction legs":
      if not (lakePresent and leanProjectBuilt): skip()
      let f = parseLlbcFile(DefaultLlbc)
      let tag = loadCanonical(f, FnTag)
      let r = runRustExtractionAgreement(tag, projectRoot = RepoRoot)
      check r.verdict == eaAgree

    test "add_one agrees across both extraction legs":
      if not (lakePresent and leanProjectBuilt): skip()
      let f = parseLlbcFile(DefaultLlbc)
      let add = loadCanonical(f, FnAdd)
      let r = runRustExtractionAgreement(add, projectRoot = RepoRoot)
      check r.verdict == eaAgree

    test "wrap_add_one rrvCall agrees across both extraction legs":
      if not (lakePresent and leanProjectBuilt): skip()
      let f = parseLlbcFile(DefaultLlbc)
      let wrap = loadCanonical(f, FnWrap)
      let r = runRustExtractionAgreement(wrap, projectRoot = RepoRoot)
      check r.verdict == eaAgree

    test "monomorphized id::<u8> and use_id agree across both extraction legs":
      if not (lakePresent and leanProjectBuilt): skip()
      let f = parseLlbcFile(MonoLlbc)
      let idr = loadCanonical(f, FnIdU8)
      let ri = runRustExtractionAgreement(idr, projectRoot = RepoRoot)
      check ri.verdict == eaAgree
      let useid = loadCanonical(f, FnUseId)
      let ru = runRustExtractionAgreement(useid, projectRoot = RepoRoot)
      check ru.verdict == eaAgree
