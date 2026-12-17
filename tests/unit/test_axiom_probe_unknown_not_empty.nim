# test_axiom_probe_unknown_not_empty.nim - #367 regression guard.
#
# The canonical `#print axioms` probe used to discard the Lean exit status and
# parse its (possibly empty) stdout, so an unobserved axiom set became the empty
# axiom set and could be certified. UNKNOWN is not EMPTY: only a probe that ran
# to completion may contribute an axiom set, and that set may legitimately be
# empty (a theorem that depends on no axioms reports none).
#
# Execution: nim c --hints:off -r tests/unit/test_axiom_probe_unknown_not_empty.nim

import std/[os, osproc, strutils, unittest]

import core/results
import verification/obligation/canonical_verification
import verification/obligation/lean_kernel_boundary

suite "axiom probe outcome (#367)":

  test "a failed probe is an error, never an empty axiom set":
    let r = axiomProbeOutcome(1, "")
    check r.isErr
    check r.error.contains("UNKNOWN")
    check r.error.contains("exit 1")

  test "a launch failure or timeout (-1) is an error":
    let r = axiomProbeOutcome(-1, "")
    check r.isErr
    check r.error.contains("exit -1")

  test "a completed probe that observed no axioms is EMPTY, and that is legal":
    let r = axiomProbeOutcome(0, "'foo' does not depend on any axioms")
    check r.isOk
    check r.get.len == 0

  test "a completed probe reports the axioms it observed":
    let r = axiomProbeOutcome(0, "'t' depends on axioms: [propext, Quot.sound]")
    check r.isOk
    check r.get == @["propext", "Quot.sound"]

  test "the failure text names the two distinct facts":
    check axiomProbeOutcome(2, "").error.contains("UNKNOWN, not empty")

  test "a completed probe with unrecognized output is UNKNOWN, not empty":
    for output in ["", "warning: x\n", "'t' depends on axioms: sorryAx\n",
                   "file.lean:2:14: error(lean.unknownIdentifier): Unknown constant `missing`"]:
      let r = axiomProbeOutcome(0, output)
      check r.isErr
      check r.error.contains("UNKNOWN")

  test "a completed probe must name the expected declaration":
    let okPure = axiomProbeOutcome(0, "'foo' does not depend on any axioms", "foo")
    check okPure.isOk
    check okPure.get.len == 0
    let okDep = axiomProbeOutcome(
      0, "'t' depends on axioms: [propext, Quot.sound]", "t")
    check okDep.isOk
    check okDep.get == @["propext", "Quot.sound"]
    let wrong = axiomProbeOutcome(
      0, "'other' depends on axioms: [propext]", "t")
    check wrong.isErr
    check wrong.error.contains("UNKNOWN")
    let foreign = axiomProbeOutcome(
      0, "'t' does not depend on any axioms\n'other' depends on axioms: [propext]", "t")
    check foreign.isErr

  test "reports for different declarations are never unioned":
    let r = axiomProbeOutcome(
      0, "'a' does not depend on any axioms\n'b' depends on axioms: [Classical.choice]")
    check r.isErr
    check r.error.contains("UNKNOWN")

  test "issuance probe binds the theorem in a def+theorem source with nonempty axioms":
    if findExe("lake").len == 0 or findExe("lean").len == 0:
      echo "SKIP: lean/lake not found"
    else:
      let src = "def pureHelper : Nat := 1\n" &
        "theorem classicalGoal : True ∨ ¬True := Classical.em True\n"
      let receiptRes = canonicalLeanKernelCheck(src, timeoutMs = 120_000)
      check receiptRes.isOk
      if receiptRes.isOk:
        let receipt = receiptRes.get()
        check receipt.receiptTheoremIdentity == "classicalGoal"
        let probeSource = src & "\n#print axioms " &
          receipt.receiptTheoremIdentity & "\n"
        let (probeOutput, probeExit) = runLeanProbe(probeSource, "_axioms", 120_000)
        let r = axiomProbeOutcome(probeExit, probeOutput,
                                  receipt.receiptTheoremIdentity)
        check r.isOk
        if r.isOk:
          check r.get.len == 3
          check "Classical.choice" in r.get
          check "Quot.sound" in r.get
          check "propext" in r.get
