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

import std/[strutils, tables]
import shared/canonical_ast

# ---------------------------------------------------------------------------
# Scalar inequality admission for CanonNode consumers
# ---------------------------------------------------------------------------
## `!=` is lowered as `not(eq)` only for the scalar expression subset. The
## external parser does not run Nim semantic analysis, so unknown calls and
## unknown declarations are not promoted to BV64 merely because the IR has a
## default type. The analysis below is deliberately conservative: a name is
## scalar only when a declared scalar parameter or a scalar initializer proves
## it; any non-scalar declaration of the same name wins. This keeps sequence,
## string, object, and unknown-call comparisons fail-closed on both the Nim
## and wire paths without adding an IR operator or a Lean decoder rule.
## Explicit operator calls and float-returning `/` are outside that subset;
## Boolean names use Nim style normalization only with a declaration-complete,
## unshadowed module scope. Imports or incomplete scope remain fail-closed.

func inequalityStripGensym(s: string): string {.inline, raises: [].} =
  let idx = s.find('`')
  if idx >= 0: s[0 ..< idx] else: s

func inequalityNormalizedName(s: string): string {.inline, raises: [].} =
  ## Nim preserves the first character's case and a leading underscore.
  ## Later letters are case-insensitive and later underscores are insignificant.
  result = newStringOfCap(s.len)
  for i in 0 ..< s.len:
    let c = s[i]
    if i > 0 and c == '_': continue
    if i > 0 and c in 'A'..'Z': result.add(char(ord(c) + (ord('a') - ord('A'))))
    else: result.add(c)

func canonBooleanLiteralName*(s: string): string {.inline, raises: [].} =
  ## Return the canonical Boolean literal spelling, or empty for a non-Boolean
  ## identifier. Gensym suffixes are ignored just as in the IR/wire paths.
  let normalized = inequalityNormalizedName(inequalityStripGensym(s))
  if normalized == "true": "true"
  elif normalized == "false": "false"
  else: ""

func inequalitySimpleName(n: CanonNode): string {.raises: [].} =
  case n.kind
  of ckIdent, ckSym:
    inequalityStripGensym(n.name.strip())
  of ckOpenSymChoice, ckClosedSymChoice:
    if n.children.len > 0: inequalitySimpleName(n.children[0]) else: ""
  of ckPar, ckUnknown:
    if n.children.len == 1: inequalitySimpleName(n.children[0]) else: ""
  of ckDotExpr:
    if n.children.len == 2: inequalitySimpleName(n.children[1]) else: ""
  else:
    ""

func inequalityContainsNotEqual(n: CanonNode): bool {.raises: [].} =
  if inequalitySimpleName(n) == "!=": return true
  for child in n.children:
    if inequalityContainsNotEqual(child): return true
  false

func inequalityTypeName(n: CanonNode): string {.raises: [].} =
  if n.kind == ckBracketExpr and n.children.len == 2:
    let head = inequalityTypeName(n.children[0])
    let arg = inequalityTypeName(n.children[1])
    if head.len > 0 and arg.len > 0: head & "[" & arg & "]" else: ""
  else:
    getRepr(n).strip()

func canonScalarInequalityTypeName(name: string): bool {.raises: [].} =
  name in ["int", "int8", "int16", "int32", "int64",
           "uint", "uint8", "uint16", "uint32", "uint64",
           "bool", "char", "byte"]

func canonScalarInequalityOperand(n: CanonNode;
    scalarNames: Table[string, bool]): bool {.raises: [].} =
  case n.kind
  of ckIntLit, ckInt8Lit, ckInt16Lit, ckInt32Lit, ckInt64Lit,
     ckUIntLit, ckUInt8Lit, ckUInt16Lit, ckUInt32Lit, ckUInt64Lit,
     ckCharLit:
    true
  of ckIdent, ckSym:
    let name = inequalityStripGensym(n.name)
    let normalized = inequalityNormalizedName(name)
    if canonBooleanLiteralName(name).len > 0:
      # A declaration with the same style-normalized name shadows the literal.
      # Refuse that ambiguous shape instead of silently choosing a value.
      not scalarNames.hasKey(normalized)
    else:
      scalarNames.getOrDefault(normalized, false)
  of ckInfix:
    if n.children.len != 3:
      false
    else:
      let op = inequalitySimpleName(n.children[0])
      # Nim `/` returns float, not a BV64/BOOL scalar. Integer `div` is the
      # only division operator admitted in this scalar subset.
      op in ["+", "-", "*", "div", "mod", "<", "<=", ">", ">=",
             "==", "!=", "and", "or"] and
        canonScalarInequalityOperand(n.children[1], scalarNames) and
        canonScalarInequalityOperand(n.children[2], scalarNames)
  of ckPrefix:
    if n.children.len != 2:
      false
    else:
      let op = inequalitySimpleName(n.children[0])
      op in ["-", "not"] and
        canonScalarInequalityOperand(n.children[1], scalarNames)
  of ckHiddenStdConv, ckHiddenSubConv:
    n.children.len == 2 and
      canonScalarInequalityOperand(n.children[1], scalarNames)
  of ckPar:
    n.children.len == 1 and
      canonScalarInequalityOperand(n.children[0], scalarNames)
  of ckConv, ckCast:
    n.children.len == 2 and
      canonScalarInequalityTypeName(inequalityTypeName(n.children[0])) and
      canonScalarInequalityOperand(n.children[1], scalarNames)
  else:
    false

func recordCanonInequalityDecl(idn: CanonNode;
    scalarNames: var Table[string, bool]) {.raises: [].} =
  if idn.kind notin {ckIdentDefs, ckConstDef} or idn.children.len < 3: return
  let typeNode = idn.children[idn.children.len - 2]
  let valueNode = idn.children[idn.children.len - 1]
  for j in 0 ..< idn.children.len - 2:
    let nameNode = idn.children[j]
    if nameNode.kind notin {ckIdent, ckSym}: continue
    let name = inequalityNormalizedName(inequalityStripGensym(nameNode.name))
    var isScalar = false
    if typeNode.kind != ckEmpty:
      isScalar = canonScalarInequalityTypeName(inequalityTypeName(typeNode))
      if valueNode.kind != ckEmpty and
          not canonScalarInequalityOperand(valueNode, scalarNames):
        isScalar = false
    else:
      isScalar = valueNode.kind != ckEmpty and
        canonScalarInequalityOperand(valueNode, scalarNames)
    if isScalar:
      # A non-scalar declaration anywhere for the same name is conservative
      # and wins over a later scalar-looking declaration.
      if not scalarNames.hasKey(name): scalarNames[name] = true
    else:
      scalarNames[name] = false

func collectCanonInequalityTypes(n: CanonNode;
    scalarNames: var Table[string, bool]) {.raises: [].} =
  if n.kind in {ckIdentDefs, ckConstDef}:
    recordCanonInequalityDecl(n, scalarNames)
  for child in n.children:
    collectCanonInequalityTypes(child, scalarNames)

func canonScalarSequenceElementType(n: CanonNode): bool {.raises: [].} =
  if n.kind != ckBracketExpr or n.children.len != 2: return false
  let head = inequalitySimpleName(n.children[0])
  let element = inequalityTypeName(n.children[1])
  head == "seq" and canonScalarInequalityTypeName(element)

func recordCanonSequenceDecl(idn: CanonNode;
    sequenceNames: var Table[string, bool]) {.raises: [].} =
  if idn.kind != ckIdentDefs or idn.children.len < 3: return
  let typeNode = idn.children[idn.children.len - 2]
  let scalarSequence = canonScalarSequenceElementType(typeNode)
  for j in 0 ..< idn.children.len - 2:
    let nameNode = idn.children[j]
    if nameNode.kind notin {ckIdent, ckSym}: continue
    let name = inequalityNormalizedName(inequalityStripGensym(nameNode.name))
    if scalarSequence:
      if not sequenceNames.hasKey(name): sequenceNames[name] = true
    else:
      sequenceNames[name] = false

func collectCanonSequenceTypes(n: CanonNode;
    sequenceNames: var Table[string, bool]) {.raises: [].} =
  if n.kind == ckIdentDefs:
    recordCanonSequenceDecl(n, sequenceNames)
  for child in n.children:
    collectCanonSequenceTypes(child, sequenceNames)

func recordCanonLoopDecl(nameNode, collectionNode: CanonNode;
    scalarNames: var Table[string, bool];
    sequenceNames: Table[string, bool]) {.raises: [].} =
  if nameNode.kind notin {ckIdent, ckSym}: return
  var collectionName = ""
  if collectionNode.kind in {ckIdent, ckSym}:
    collectionName = inequalityNormalizedName(
      inequalityStripGensym(collectionNode.name))
  let isScalar = collectionName.len > 0 and
    sequenceNames.getOrDefault(collectionName, false)
  let name = inequalityNormalizedName(inequalityStripGensym(nameNode.name))
  if isScalar:
    if not scalarNames.hasKey(name): scalarNames[name] = true
  else:
    scalarNames[name] = false

func collectCanonLoopTypes(n: CanonNode;
    scalarNames: var Table[string, bool];
    sequenceNames: Table[string, bool]) {.raises: [].} =
  if n.kind in {ckForStmt, ckParForStmt} and n.children.len >= 2:
    recordCanonLoopDecl(n.children[0], n.children[1], scalarNames, sequenceNames)
  for child in n.children:
    collectCanonLoopTypes(child, scalarNames, sequenceNames)

func recordCanonDeclarationName(name: string;
    declaredNames: var Table[string, bool]; overwrite: bool) {.raises: [].} =
  let normalized = inequalityNormalizedName(inequalityStripGensym(name))
  if normalized.len == 0: return
  if overwrite or not declaredNames.hasKey(normalized):
    declaredNames[normalized] = false

func recordCanonDeclarationNode(n: CanonNode;
    declaredNames: var Table[string, bool]; overwrite: bool) {.raises: [].} =
  case n.kind
  of ckIdent, ckSym:
    recordCanonDeclarationName(n.name, declaredNames, overwrite)
  of ckPostfix, ckPragmaExpr, ckPar, ckUnknown, ckVarTuple:
    # AccQuoted declaration heads and other transparent wrappers can contain
    # the actual identifier. Unknown wrappers are not treated as evidence of
    # a missing declaration; every contained name is considered.
    for child in n.children:
      recordCanonDeclarationNode(child, declaredNames, overwrite)
  else:
    discard

func collectCanonDeclarationNames(n: CanonNode;
    declaredNames: var Table[string, bool]) {.raises: [].} =
  ## Record every declaration that can shadow a source identifier. The
  ## scalar analysis above supplies type information for variables and
  ## constants; this pass additionally covers routines, types, enum fields,
  ## and tuple bindings without changing that type analysis.
  case n.kind
  of ckIdentDefs, ckConstDef:
    if n.children.len > 0:
      if n.children.len < 3:
        recordCanonDeclarationNode(n.children[0], declaredNames, false)
      else:
        for j in 0 ..< n.children.len - 2:
          recordCanonDeclarationNode(n.children[j], declaredNames, false)
  of ckTypeDef, ckProcDef, ckFuncDef, ckMethodDef, ckConverterDef,
     ckMacroDef, ckTemplateDef, ckIteratorDef, ckEnumFieldDef:
    if n.name.len > 0:
      recordCanonDeclarationName(n.name, declaredNames, true)
    if n.children.len > 0:
      recordCanonDeclarationNode(n.children[0], declaredNames, true)
  of ckForStmt, ckParForStmt:
    if n.children.len > 0:
      recordCanonDeclarationNode(n.children[0], declaredNames, false)
  of ckVarTuple:
    for child in n.children:
      recordCanonDeclarationNode(child, declaredNames, true)
  else:
    discard
  for child in n.children:
    collectCanonDeclarationNames(child, declaredNames)

func findCanonInequalityProblem(n: CanonNode;
    scalarNames: Table[string, bool]): string {.raises: [].} =
  if n.kind == ckInfix and n.children.len == 3 and
      inequalitySimpleName(n.children[0]) == "!=" and
      (not canonScalarInequalityOperand(n.children[1], scalarNames) or
       not canonScalarInequalityOperand(n.children[2], scalarNames)):
    return "ckInfix(!= non-scalar)"
  if n.kind in {ckCall, ckCommand} and n.children.len > 0 and
      inequalityContainsNotEqual(n.children[0]):
    # Explicit operator-call syntax is not the normalized infix shape. Refuse
    # it rather than letting generic call lowering manufacture an opaque call.
    return $n.kind & "(!= non-scalar)"
  for child in n.children:
    let problem = findCanonInequalityProblem(child, scalarNames)
    if problem.len > 0: return problem
  ""

func canonInequalityProblem*(n: CanonNode): string {.raises: [].} =
  ## Empty iff every `!=` in this canonical function is over the conservative
  ## scalar subset. Non-scalar and unknown operands are named for fail-closed
  ## extraction and differential admission.
  var scalarNames = initTable[string, bool]()
  var sequenceNames = initTable[string, bool]()
  collectCanonInequalityTypes(n, scalarNames)
  collectCanonSequenceTypes(n, sequenceNames)
  collectCanonLoopTypes(n, scalarNames, sequenceNames)
  collectCanonDeclarationNames(n, scalarNames)
  findCanonInequalityProblem(n, scalarNames)

func containsCanonImport(n: CanonNode): bool {.raises: [].} =
  if n.kind in {ckImportStmt, ckImportExceptStmt, ckFromStmt, ckIncludeStmt,
      ckExportStmt, ckExportExceptStmt, ckBindStmt, ckMixinStmt, ckUsingStmt}:
    return true
  for child in n.children:
    if containsCanonImport(child): return true
  false

func findCanonBooleanScopeProblem(n: CanonNode;
    declaredNames: Table[string, bool]; incompleteScope: bool): string {.raises: [].} =
  if n.kind in {ckIdent, ckSym} and canonBooleanLiteralName(n.name).len > 0:
    let normalized = inequalityNormalizedName(inequalityStripGensym(n.name))
    if incompleteScope or declaredNames.hasKey(normalized):
      return "boolean identifier requires an unshadowed declaration-complete module scope"
  for child in n.children:
    let problem = findCanonBooleanScopeProblem(child, declaredNames, incompleteScope)
    if problem.len > 0: return problem
  ""

func canonFloatDivisionProblem*(n: CanonNode): string {.raises: [].} =
  ## Nim `/` produces float and is outside the external BV64/BOOL surface.
  if n.kind == ckInfix and n.children.len == 3 and
      inequalitySimpleName(n.children[0]) == "/":
    return "ckInfix(/)"
  if n.kind in {ckCall, ckCommand} and n.children.len > 0 and
      inequalitySimpleName(n.children[0]) == "/":
    return $n.kind & "(/)"
  for child in n.children:
    let problem = canonFloatDivisionProblem(child)
    if problem.len > 0: return problem
  ""

func canonBooleanScopeProblem*(moduleRoot, functionRoot: CanonNode;
    completeModuleScope: bool): string {.raises: [].} =
  ## Boolean literals are admitted only when the module declarations and
  ## imports prove that no declaration shadows the normalized name. An
  ## incomplete scope is refused for every Boolean-style identifier, including
  ## uses outside `!=`, rather than guessing that it is a literal.
  var declaredNames = initTable[string, bool]()
  collectCanonInequalityTypes(moduleRoot, declaredNames)
  collectCanonDeclarationNames(moduleRoot, declaredNames)
  collectCanonInequalityTypes(functionRoot, declaredNames)
  collectCanonDeclarationNames(functionRoot, declaredNames)
  let incompleteScope = not completeModuleScope or containsCanonImport(moduleRoot)
  findCanonBooleanScopeProblem(functionRoot, declaredNames, incompleteScope)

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

