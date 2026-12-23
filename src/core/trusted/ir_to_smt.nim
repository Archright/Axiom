import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}
## Axiom Core IR to SMT-LIB2 converter (module-based split).
##
## Modules:
##   chunk1: tree-operation import shim
##   chunk2: type/literal mapping, irExprToSmt, and BMC matrix builders
##   chunk3: function-to-SMT, overflow checks, and script assembly
##
## BMC lowering (recomputeTyp -> resolveRecCalls -> elaborateSorts) is
## centralized in core/passes/bmc_lower.nim. Emission functions operate
## on already-lowered IR only.
##
## emitSmtModule is defined outside the pushed raises pragma.

import core/trusted/axiom_ir
import core/trusted/axiom_ir_helpers
import core/trusted/private/ir_to_smt_chunk1
import core/trusted/private/ir_to_smt_chunk2
import core/trusted/private/ir_to_smt_chunk3
export ir_to_smt_chunk1
export ir_to_smt_chunk2
export ir_to_smt_chunk3
import core/passes/bmc_lower
import core/logic/smt_logic
import core/proof/proof_budget
import verification/obligation/obligation_ir
import std/strutils

{.pop.}

func emitSmtModule*(module: IRModule): string =
  ## Pure Emitter — IRModule manifest를 SMT-LIB2로 직렬화.
  ## Each function is lowered via lowerToBmc before emission.
  var smt = ""
  for decl in module.externalDeclarations:
    if decl.retType.kind == irtEnum and decl.retType.enumOrdinals.len > 0:
      var maxOrd = decl.retType.enumOrdinals[0]
      for o in decl.retType.enumOrdinals:
        if o > maxOrd: maxOrd = o
      let mask = (1'i64 shl (computeTagBitWidth(maxOrd))) - 1
      smt &= "(define-fun " & decl.name & " ("
      for i, pt in decl.paramTypes:
        if i > 0: smt &= " "
        smt &= "(" & ("_p" & $i) & " " & irTypeToSmt(pt) & ")"
      smt &= ") " & irTypeToSmt(decl.retType)
      smt &= " (bvand _p0 (_ bv" & $mask & " 64)))\n"
    else:
      smt &= "(declare-fun " & decl.name & " ("
      for i, pt in decl.paramTypes:
        if i > 0: smt &= " "
        smt &= irTypeToSmt(pt)
      smt &= ") " & irTypeToSmt(decl.retType) & ")\n"
  for recFn in module.recursiveGroup:
    let lowered = lowerToBmc(recFn)
    smt &= "(define-fun-rec " & lowered.name & " ("
    for i, p in lowered.params:
      if i > 0: smt &= " "
      smt &= "(" & p.name & " " & irTypeToSmt(p.ty) & ")"
    smt &= ") " & irTypeToSmt(lowered.retType) & "\n"
    smt &= "  " & irExprToSmt(lowered.body) & ")\n"
  for fn in module.functions:
    if not fn.isRecursive:
      let lowered = lowerToBmc(fn)
      smt &= "(define-fun " & lowered.name & " ("
      for i, p in lowered.params:
        if i > 0: smt &= " "
        smt &= "(" & p.name & " " & irTypeToSmt(p.ty) & ")"
      smt &= ") " & irTypeToSmt(lowered.retType) & "\n"
      smt &= "  " & irExprToSmt(lowered.body) & ")\n"
  smt


# ---------------------------------------------------------------------------
# P4: Obligation-IR consumer overload for explicit obligations.
# ---------------------------------------------------------------------------

func irToSmtWithObligations*(f: IRFuncDef, obligations: seq[VerificationObligation];
                               logic: SmtLogic = slQfBv): string {.raises: [].} =
  ## Generate SMT-LIB2 assertions for each obligation's predicate.
  ## Unlike `irToSmtScript`, this function does NOT gate on postConditions.len==0.
  ## Each obligation is emitted as a standalone `(assert <predicate>)` line.
  ## An empty obligations list returns `""`; the caller (P3 pipeline) routes
  ## explicitly based on the generator's 4-way result.
  if obligations.len == 0:
    return ""
  var lines: seq[string]
  lines.add("(set-logic " & smtLogicName(logic) & ")")
  lines.add("(set-option :rlimit " & $z3DeterministicBudget & ")")
  for obl in obligations:
    lines.add("(assert " & obl.predicate & ")")
  lines.add("(check-sat)")
  lines.join("\n")
