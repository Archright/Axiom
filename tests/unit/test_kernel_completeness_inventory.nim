## tests/unit/test_kernel_completeness_inventory.nim
## Phase 1A — kernel completeness REAL source↔IR binding-inventory
## correspondence measurement (no derived flags, no count-only equality).
##
## Covers (each named for the failure mode it pins):
##   - corresponding source↔IR multisets + no opaque boundary → complete.
##   - MISSING binding (source binds a name the IR lost) → NOT complete.
##   - EXTRA binding (IR binds a name the source does not) → NOT complete.
##   - MISMATCH (same total count, different names) → NOT complete — count
##     equality alone is never correspondence.
##   - opaque construct observed → NOT complete, status measured from the
##     inventory ("opaque-boundary-present").
##   - unmeasurable inventory (none) → NOT complete with the honest
##     "source-inventory-unmeasured" status (fail-closed, never fabricated).
##   - counts measured from each side independently (not params+bindings
##     twice).
##
## Run: nim c --hints:off --path:src -o:tmp/test_kernel_completeness_inventory -r tests/unit/test_kernel_completeness_inventory.nim

import std/[options, strutils, os, tables, tempfiles]
import core/axiom_pragmas
import core/trusted/axiom_ir
import core/trusted/axiom_ir_helpers
import core/trusted/semantic_fact_types
import core/trusted/binding_inventory
import core/deterministic_cas_key
import infrastructure/evidence_artifact_io
import infrastructure/external_ir_materializer
import verification/obligation/canonical_verification
import verification/batch_uap/ir_pipeline_runner

proc witness(name: string; opaque = false): BindingWitness =
  BindingWitness(scopePath: "func[f]", bindingKind: "let",
    localOccurrence: 0, name: name, lineHint: 1, opaque: opaque)

proc inventory(names: seq[string]; opaqueKinds: seq[string] = @[]): BindingInventory =
  for n in names:
    result.witnesses.add(witness(n))
  for k in opaqueKinds:
    result.opaqueBoundaries.add("opaque:" & k)

proc irFuncDef(body: IRExpr; paramNames: varargs[string]): IRFuncDef =
  var params: seq[IRFuncParam] = @[]
  for p in paramNames:
    params.add(IRFuncParam(name: p, ty: irTypeBitVec64()))
  IRFuncDef(name: "subjectFn", params: params, retType: irTypeBitVec64(),
    body: body, isRecursive: false)

proc main() =
  var passed = 0
  var failed = 0

  template check(name: string, body: untyped) =
    block:
      try:
        body
        inc passed
        echo "  PASS: " & name
      except CatchableError:
        inc failed
        echo "  FAIL: " & name & " - " & getCurrentExceptionMsg()
      except Defect:
        inc failed
        echo "  FAIL: " & name & " - " & getCurrentExceptionMsg()

  # IR: one param + one compile-time let binding `n`.
  let bodyLet = irLet("n", irLit(32), irVar("n", irTypeBitVec64()),
    isCompileTime = true)
  let fd = irFuncDef(bodyLet, "p")
  let irNames = irBindingNames(fd)
  doAssert irNames.len == 2  # p (param) + n (let)

  echo "=== corresponding universe ==="
  check "corresponding source↔IR multisets + no opaque → complete":
    let e = measuredKernelCompletenessEvidence(true, fd,
      some(inventory(@["p", "n"])))
    doAssert e.bindingUniverseComplete
    doAssert e.translationLossFree
    doAssert e.opaqueExpansionStatus == "none"
    doAssert e.sourceBindingCount == 2
    doAssert e.irBindingCount == 2

  check "EA disagreement fails the universe closed even with correspondence":
    let e = measuredKernelCompletenessEvidence(false, fd,
      some(inventory(@["p", "n"])))
    doAssert not e.bindingUniverseComplete

  echo "=== missing binding (source has it, IR lost it) ==="
  check "source binds a name the IR lost → NOT complete":
    let e = measuredKernelCompletenessEvidence(true, fd,
      some(inventory(@["p", "n", "lostByIr"])))
    doAssert not e.bindingUniverseComplete
    doAssert e.sourceBindingCount == 3
    doAssert e.irBindingCount == 2
    doAssert e.opaqueExpansionStatus == "none"

  echo "=== extra binding (IR has it, source does not) ==="
  check "IR binds a name the source does not → NOT complete":
    let e = measuredKernelCompletenessEvidence(true, fd,
      some(inventory(@["p"])))
    doAssert not e.bindingUniverseComplete
    doAssert e.sourceBindingCount == 1
    doAssert e.irBindingCount == 2

  echo "=== mismatch (count equality without name equality) ==="
  check "same total count, different names → NOT complete":
    # 2 vs 2 — the derived count-only comparison of the old implementation
    # would pass this; the bidirectional multiset must refuse it.
    let e = measuredKernelCompletenessEvidence(true, fd,
      some(inventory(@["q", "r"])))
    doAssert not e.bindingUniverseComplete
    doAssert e.sourceBindingCount == e.irBindingCount

  echo "=== opaque constructs measured from the inventory ==="
  check "opaque boundary observed → NOT complete, status recorded":
    let e = measuredKernelCompletenessEvidence(true, fd,
      some(inventory(@["p", "n"], @["WhenStmt"])))
    doAssert not e.bindingUniverseComplete
    doAssert e.opaqueExpansionStatus == "opaque-boundary-present"

  echo "=== unmeasurable inventory (fail-closed) ==="
  check "none inventory → NOT complete with honest unmeasured status":
    let e = measuredKernelCompletenessEvidence(true, fd,
      none(BindingInventory))
    doAssert not e.bindingUniverseComplete
    doAssert e.opaqueExpansionStatus == "source-inventory-unmeasured"
    doAssert e.sourceBindingCount == 0
    doAssert e.irBindingCount == irNames.len

  echo "=== current capture re-observation ==="
  check "ensureKernelCompleteness re-observes inventory instead of reusing stale payload":
    let stateDir = createTempDir("axiom_kernel_comp_", "")
    let prevState = getEnv("AXIOM_STATE_DIR")
    putEnv("AXIOM_STATE_DIR", stateDir)
    defer:
      if prevState.len > 0: putEnv("AXIOM_STATE_DIR", prevState)
      else: delEnv("AXIOM_STATE_DIR")
      try: removeDir(stateDir)
      except CatchableError as e:
        echo "[cleanup] removeDir failed for ", stateDir, ": ", e.msg
    let fd = irFuncDef(irLit(0))
    let key = computeDeterministicCasKey(serializeIRFuncDef(fd))
    saveEvidenceArtifact(key, CompletenessEvidence(
      translationLossFree: true, bindingUniverseComplete: true,
      opaqueExpansionStatus: "none", sourceBindingCount: 9,
      irBindingCount: 9))
    let ve = ValidatedIrEntry(
      entry: RuntimeAxiomEntry(name: "subjectFn", sourcePath: "subject.nim",
        sourceContent: "func subjectFn(): int = 0\n", isKernel: true),
      funcDef: fd,
      parseBound: SubjectParseBoundComponents(eaAgreed: true),
      sourceBindingInventory: some(inventory(@[])))
    var memo = initTable[string, IrPipelineResult]()
    discard runIrPipelineWithCas(ve, nil, memo, bpRequire)
    let fresh = loadEvidenceArtifact(key)
    doAssert fresh.isSome
    doAssert fresh.get.sourceBindingCount == 0
    doAssert fresh.get.irBindingCount == 0
    doAssert fresh.get.translationLossFree
    doAssert fresh.get.bindingUniverseComplete

  check "unmeasured current inventory overwrites stale complete payload fail-closed":
    let stateDir = createTempDir("axiom_kernel_unmeasured_", "")
    let prevState = getEnv("AXIOM_STATE_DIR")
    putEnv("AXIOM_STATE_DIR", stateDir)
    defer:
      if prevState.len > 0: putEnv("AXIOM_STATE_DIR", prevState)
      else: delEnv("AXIOM_STATE_DIR")
      try: removeDir(stateDir)
      except CatchableError as e:
        echo "[cleanup] removeDir failed for ", stateDir, ": ", e.msg
    let fd = irFuncDef(irLit(0))
    let key = computeDeterministicCasKey(serializeIRFuncDef(fd))
    saveEvidenceArtifact(key, CompletenessEvidence(
      translationLossFree: true, bindingUniverseComplete: true,
      opaqueExpansionStatus: "none", sourceBindingCount: 9,
      irBindingCount: 9))
    let ve = ValidatedIrEntry(
      entry: RuntimeAxiomEntry(name: "subjectFn", sourcePath: "subject.nim",
        sourceContent: "func subjectFn(): int = 0\n", isKernel: true),
      funcDef: fd,
      parseBound: SubjectParseBoundComponents(eaAgreed: true),
      sourceBindingInventory: none(BindingInventory))
    var memo = initTable[string, IrPipelineResult]()
    discard runIrPipelineWithCas(ve, nil, memo, bpRequire)
    let fresh = loadEvidenceArtifact(key)
    doAssert fresh.isSome
    doAssert not fresh.get.bindingUniverseComplete
    doAssert fresh.get.opaqueExpansionStatus == "source-inventory-unmeasured"
    doAssert fresh.get.sourceBindingCount == 0

  echo ""
  echo "=== Results: " & $passed & " passed, " & $failed & " failed ==="
  if failed > 0:
    quit(1)

main()
