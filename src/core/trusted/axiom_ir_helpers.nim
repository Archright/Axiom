import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}
## Helper constructors and pretty-printers for Axiom Core IR.
##
## Pure-functional: every proc is `func`, no side effects.
## Import this module to build IR trees concisely.

import core/trusted/axiom_ir
export axiom_ir
import core/trusted/ir_tree_ops
import core/solver/expr_serialize
export ir_tree_ops.irLit, ir_tree_ops.irLitU64, ir_tree_ops.irFloatLit
export ir_tree_ops.irVar, ir_tree_ops.irLet, ir_tree_ops.irIf, ir_tree_ops.irBinOp
export ir_tree_ops.irUnaryOp, ir_tree_ops.irCall, ir_tree_ops.irRecCall
export ir_tree_ops.irCase, ir_tree_ops.irLoop, ir_tree_ops.irAdd, ir_tree_ops.irSub
export ir_tree_ops.irMul
export expr_serialize.irDiv, expr_serialize.irRem, expr_serialize.irRemU
export expr_serialize.irLt, expr_serialize.irLe, expr_serialize.irGt, expr_serialize.irGe
export expr_serialize.irEq, expr_serialize.irAnd, expr_serialize.irOr
export expr_serialize.irNot, expr_serialize.irBvNot, expr_serialize.irBvNeg
export expr_serialize.irCast, expr_serialize.irFuncDef

# ---------------------------------------------------------------------------
# Audit trail (opt-in: compile with -d:axiomAudit to enable)
# ---------------------------------------------------------------------------

when defined(axiomAudit):
  var smartCastCount {.global.}: int = 0
  func getSmartCastCount*(): int = smartCastCount

# ---------------------------------------------------------------------------
# Type name helper
# ---------------------------------------------------------------------------

func irTypeName*(t: IRType): string {.inline.} =
  ## Human-readable type name.
  case t.kind
  of irtBitVec64: "BitVec 64"
  of irtBool: "Bool"
  of irtList: "List " & irTypeName(t.elemType)
  of irtString: "String"
  of irtEnum: "Enum " & t.enumName
  of irtVariant: "Variant " & t.variantName

# ---------------------------------------------------------------------------
# Expression pretty-printer
# ---------------------------------------------------------------------------

func binOpSymbol*(op: BinOpKind): string {.inline.} =
  ## SMT-LIB-style operator name.
  case op
  of boAdd: "bvadd"
  of boSub: "bvsub"
  of boMul: "bvmul"
  of boDiv: "bvsdiv"
  of boRem: "bvsrem"
  of boRemU: "bvurem"
  of boShl: "UNSUPPORTED"
  of boShr: "UNSUPPORTED"
  of boUnsupported: "UNSUPPORTED"
  of boLt: "bvslt"
  of boLe: "bvsle"
  of boGt: "bvsgt"
  of boGe: "bvsge"
  of boAnd: "and"
  of boOr: "or"
  of boEq: "="
  of boLtU: "bvult"

func binOpSmt*(op: BinOpKind, lhsTyp, rhsTyp: IRType): string {.inline.} =
  ## Sort-aware SMT-LIB2 operator dispatch.
  ## For boAnd/boOr: if both operands are Bool → and/or,
  ##                  else → bvand/bvor (BitVec64 path).
  ## For arithmetic/comparisons/boEq: standard mapping regardless of sorts.
  case op
  of boAnd:
    if lhsTyp != nil and rhsTyp != nil and
       lhsTyp.kind == irtBool and rhsTyp.kind == irtBool: "and"
    else: "bvand"
  of boOr:
    if lhsTyp != nil and rhsTyp != nil and
       lhsTyp.kind == irtBool and rhsTyp.kind == irtBool: "or"
    else: "bvor"
  of boAdd: "bvadd"
  of boSub: "bvsub"
  of boMul: "bvmul"
  of boDiv: "bvsdiv"
  of boRem: "bvsrem"
  of boRemU: "bvurem"
  of boShl: "UNSUPPORTED"
  of boShr: "UNSUPPORTED"
  of boUnsupported: "UNSUPPORTED"
  of boLt: "bvslt"
  of boLe: "bvsle"
  of boGt: "bvsgt"
  of boGe: "bvsge"
  of boEq: "="
  of boLtU: "bvult"

func unaryOpSymbol*(op: UnaryOpKind): string {.inline.} =
  ## SMT-LIB-style unary operator name.
  case op
  of uoNot: "not"
  of uoBvNot: "bvnot"
  of uoBvNeg: "bvneg"

func `$`*(expr: IRExpr): string =
  ## Debug pretty-printer for IRExpr.
  case expr.kind
  of irLit:
    if expr.litU64 != 0'u64: $expr.litU64
    else: $expr.litVal
  of irFloatLit:
    $expr.floatVal
  of irVar:
    expr.varName & ":" & irTypeName(expr.varType)
  of irLet:
    "(let " & expr.letName & " = " & $expr.letVal & "\n  " & $expr.letBody & ")"
  of irIf:
    "(if " & $expr.ifCond & "\n  then " & $expr.ifThen & "\n  else " & $expr.ifElse & ")"
  of irCase:
    var s = "(case " & $expr.caseScrutinee & "\n"
    for br in expr.caseBranches:
      s.add("  | " & $br.pattern & " => " & $br.body & "\n")
    if expr.caseDefault != nil:
      s.add("  | default => " & $expr.caseDefault & "\n")
    s.add(")")
    s
  of irCall:
    var s = "(" & expr.callName
    for a in expr.callArgs:
      s.add(" " & $a)
    s.add(")")
    s
  of irBinOp:
    "(" & binOpSymbol(expr.binOp) & " " & $expr.binLhs & " " & $expr.binRhs & ")"
  of irUnaryOp:
    "(" & unaryOpSymbol(expr.unaryOp) & " " & $expr.unaryArg & ")"
  of irRecCall:
    var s = "(rec"
    for a in expr.recArgs:
      s.add(" " & $a)
    s.add(")")
    s
  of irLoop:
    var s = "(loop " & $expr.loopKind & " ("
    for i, v in expr.loopVars:
      if i > 0: s.add(" ")
      s.add(v)
    s.add(") (")
    for i, init in expr.loopInits:
      if i > 0: s.add(" ")
      s.add($init)
    s.add(") ")
    s.add($expr.loopCond)
    if expr.loopStep != nil:
      s.add(" ")
      s.add($expr.loopStep)
    else:
      s.add(" nil")
    s.add(" ")
    s.add($expr.loopBody)
    if expr.loopInvariants.len > 0:
      s.add(" [")
      for i, inv in expr.loopInvariants:
        if i > 0: s.add(" ")
        s.add($inv)
      s.add("]")
    if expr.loopVariant != nil:
      s.add(" {variant: " & $expr.loopVariant & "}")
    s.add(")")
    s
  of irStringLit:
    "\"" & expr.stringVal & "\""
  of irCast:
    "(cast:" & $expr.castTo.kind & " " & $expr.castExpr & ")"

# ---------------------------------------------------------------------------
# Tree walks for binding-name collection (shared by semantic_environment
# and external_ir_materializer — both import axiom_ir_helpers).
# ---------------------------------------------------------------------------

func collectLetNames*(e: IRExpr): seq[string] =
  ## Walk the IRExpr tree and collect all irLet.letName values
  ## in traversal order. Duplicates are preserved.
  if e == nil: return @[]
  case e.kind
  of irLet:
    result.add(e.letName)
    result.add collectLetNames(e.letVal)
    result.add collectLetNames(e.letBody)
  of irBinOp:
    result = collectLetNames(e.binLhs)
    result.add collectLetNames(e.binRhs)
  of irUnaryOp:
    result = collectLetNames(e.unaryArg)
  of irIf:
    result = collectLetNames(e.ifCond)
    result.add collectLetNames(e.ifThen)
    result.add collectLetNames(e.ifElse)
  of irCase:
    result = collectLetNames(e.caseScrutinee)
    for br in e.caseBranches:
      result.add collectLetNames(br.body)
    if e.caseDefault != nil:
      result.add collectLetNames(e.caseDefault)
  of irCall:
    for a in e.callArgs:
      result.add collectLetNames(a)
  of irRecCall:
    for a in e.recArgs:
      result.add collectLetNames(a)
  of irLoop:
    for init in e.loopInits:
      result.add collectLetNames(init)
    result.add collectLetNames(e.loopCond)
    if e.loopStep != nil:
      result.add collectLetNames(e.loopStep)
    result.add collectLetNames(e.loopBody)
    for inv in e.loopInvariants:
      result.add collectLetNames(inv)
    if e.loopVariant != nil:
      result.add collectLetNames(e.loopVariant)
  of irCast:
    result = collectLetNames(e.castExpr)
  of irLit, irFloatLit, irVar, irStringLit:
    discard

func collectLoopVarNames*(funcDef: IRFuncDef): seq[string] =
  ## Walk funcDef.body and collect all irLoop.loopVars.
  ## Nested loops contribute their loopVars too.
  func walk(e: IRExpr): seq[string] =
    if e == nil: return @[]
    case e.kind
    of irLoop:
      result = e.loopVars
      for init in e.loopInits:
        result.add walk(init)
      result.add walk(e.loopCond)
      if e.loopStep != nil: result.add walk(e.loopStep)
      result.add walk(e.loopBody)
      for inv in e.loopInvariants:
        result.add walk(inv)
      if e.loopVariant != nil: result.add walk(e.loopVariant)
    of irLet:
      result = walk(e.letVal)
      result.add walk(e.letBody)
    of irBinOp:
      result = walk(e.binLhs)
      result.add walk(e.binRhs)
    of irUnaryOp:
      result = walk(e.unaryArg)
    of irIf:
      result = walk(e.ifCond)
      result.add walk(e.ifThen)
      result.add walk(e.ifElse)
    of irCase:
      result = walk(e.caseScrutinee)
      for br in e.caseBranches:
        result.add walk(br.body)
      if e.caseDefault != nil: result.add walk(e.caseDefault)
    of irCall:
      for a in e.callArgs: result.add walk(a)
    of irRecCall:
      for a in e.recArgs: result.add walk(a)
    of irCast:
      result = walk(e.castExpr)
    else: discard
  result = walk(funcDef.body)

func irPretty*(expr: IRExpr): string {.inline.} =
  ## Public alias for the `$` debug pretty-printer.
  $expr

# ---------------------------------------------------------------------------
# Function definition pretty-printer
# ---------------------------------------------------------------------------

func `$`*(def: IRFuncDef): string =
  ## Debug pretty-printer for IRFuncDef.
  var s = "func " & def.name & "("
  for i, p in def.params:
    if i > 0: s.add(", ")
    s.add(p.name & ": " & irTypeName(p.ty))
  s.add("): " & irTypeName(def.retType))
  if def.isRecursive:
    s.add(" [recursive]")
  s.add(" =\n  " & $def.body)
  s

{.pop.}

