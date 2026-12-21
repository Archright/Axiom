# Closure import shim for ir_to_smt tree operations prelude.
import core/trusted/layer_declaration
axiomLayer "domain"
import core/trusted/axiom_ir
import core/trusted/ir_tree_ops

func substVarsInExpr*(e: IRExpr; subst: openArray[(string, string)]): IRExpr {.raises: [].} =
  ir_tree_ops.substVarsInExpr(e, subst)

func resolveRecCalls*(e: IRExpr; funcName: string): IRExpr {.raises: [].} =
  ir_tree_ops.resolveRecCalls(e, funcName)

func buildSubstMap*(loopVars: seq[string]; k: int): seq[(string, string)] {.raises: [].} =
  ir_tree_ops.buildSubstMap(loopVars, k)

func genTerminationRef*(loopVars: seq[string]; k: int): string {.raises: [].} =
  ir_tree_ops.genTerminationRef(loopVars, k)
