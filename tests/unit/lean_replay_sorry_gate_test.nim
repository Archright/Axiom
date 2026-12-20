import std/[unittest, os, osproc, strutils]
import ../../src/core/types/results
import ../../src/core/judge/lean_replay
import ../../src/verification/lean_lsp_protocol
import ../../src/verification/lean_lsp_compiler

## Fail-closed sorry gate tests for runLeanReplay (docs/spec/lean_sorry_gate.md).
##
## The replay now parses the collected `#print axioms` section and rejects the
## verdict (isValid=false) when the section is absent or malformed, or when it
## lists `sorryAx`/`Lean.sorryAx` or any axiom outside the builtin primitive
## allowlist {Classical.choice, Quot.sound, propext}. `funext` is a theorem
## alias (`#print axioms funext` -> `[Quot.sound]`), not a primitive axiom.

let hasLean = (execCmdEx("which lean 2>/dev/null").exitCode == 0)

suite "Lean replay sorry gate (fail-closed)":
  test "clean provable theorem is accepted (isValid=true)":
    if hasLean:
      let src = """theorem sorry_gate_clean : 1 + 1 = 2 := by
  decide
"""
      let res = runLeanReplay("clean_note", src)
      check res.isOk
      check res.get().isValid == true
    else:
      echo "SKIP: lean not available"

  test "theorem proved with sorry is rejected (isValid=false)":
    if hasLean:
      let src = """theorem sorry_gate_vacuity : 2 + 2 = 5 := by
  sorry
"""
      let res = runLeanReplay("sorry_note", src)
      check res.isOk
      check res.get().isValid == false
    else:
      echo "SKIP: lean not available"

  test "unit: sorryGateValid rejects any non-allowlisted axiom":
    ## Pure-function tests do not require Lean at runtime.
    check sorryGateValid(false, @[]) == false              # section absent -> fail-closed
    check sorryGateValid(false, @["propext"]) == false     # absent section never validates
    check sorryGateValid(true, @[]) == true                # present, no axioms -> valid
    check sorryGateValid(true, @["propext", "Quot.sound"]) == true
    check sorryGateValid(true, @["Classical.choice"]) == true
    # `funext` is a theorem alias (`#print axioms funext` → `[Quot.sound]`),
    # not an INV-6 primitive axiom — it must be rejected.
    check sorryGateValid(true, @["funext"]) == false
    check sorryGateValid(true, @["sorryAx"]) == false
    check sorryGateValid(true, @["Lean.sorryAx"]) == false
    check sorryGateValid(true, @["Some.Other.axiom"]) == false
    check sorryGateValid(true, @["propext", "sorryAx"]) == false

  test "unit: parsePrintedAxioms extracts the bracketed dependency list":
    let (present, axioms) = parsePrintedAxioms("'x' depends on axioms: [propext, Classical.choice, Quot.sound]")
    check present == true
    check axioms == @["propext", "Classical.choice", "Quot.sound"]
    let (presentNoAx, noAxioms) = parsePrintedAxioms("'x' does not depend on any axioms")
    check presentNoAx == true
    check noAxioms.len == 0
    let (absent, empty) = parsePrintedAxioms("just some output\nno axioms section")
    check absent == false
    check empty.len == 0
    # Malformed dependency lines are treated as absent (never as an empty set).
    let (openOnly, openAxioms) = parsePrintedAxioms("'x' depends on axioms: [propext, Quot.sound")
    check openOnly == false
    check openAxioms.len == 0
    check sorryGateValid(openOnly, openAxioms) == false
    let (noBracket, nbAxioms) = parsePrintedAxioms("'x' depends on axioms:")
    check noBracket == false
    check nbAxioms.len == 0
    check sorryGateValid(noBracket, nbAxioms) == false

  test "unit: LSP axiom report parsing stays exact":
    check extractAxiomsFromDiagnosticMessage(
      "'x' depends on axioms: [propext, Quot.sound]") == @["propext", "Quot.sound"]
    check extractAxiomsFromDiagnosticMessage(
      "'x' does not depend on any axioms").len == 0
    check extractAxiomsFromDiagnosticMessage(
      "'x' depends on axioms: [propext").len == 0

  test "compiler gate accepts a clean theorem (verified=true)":
    if hasLean:
      let src = "theorem compiler_gate_clean : 1 + 1 = 2 := by\n  decide\n"
      let tmp = getTempDir() / "ax_lean_compiler_clean_" & $getCurrentProcessId() & ".lean"
      let res = verifyGeneratedLeanSourceWithCompiler(src, tmp)
      check res.exitCode == 0
      check res.verified == true
    else:
      echo "SKIP: lean not available"

  test "compiler gate rejects a custom axiom (verified=false)":
    if hasLean:
      let src = "axiom cheatTrue : True\n\ntheorem compiler_gate_axiom : True := by\n  exact cheatTrue\n"
      let tmp = getTempDir() / "ax_lean_compiler_axiom_" & $getCurrentProcessId() & ".lean"
      let res = verifyGeneratedLeanSourceWithCompiler(src, tmp)
      check res.verified == false
      var sawReason = false
      for d in res.diagnostics:
        if "allowlist" in d.message or "missing #print axioms" in d.message:
          sawReason = true
      check sawReason
    else:
      echo "SKIP: lean not available"
