{.push raises: [].}
## pnode_nav.nim — PNode navigation helpers for tree-sitter purge Phase 5.2
## Provides PNode-based nav/collect/pred functions (post-XmlNode era).
## Built on top of compiler/ast; tested against Nim 2.2.10.

import core/trusted/axiom_pragmas_lite
import compiler/[ast, idents]
import std/[options, strutils, sets]
import core/parser_utils
import core/ast_kernel
export ProcDefKinds, DeclarationSectionKinds
export FunctionNodeIndex, FunctionDef
export findNodesP, findFirstNodeP, childElements
export pNodeText, innerText, nodeText
export lineStartOffsets, sourceSlice
export isPNodeElement, pNodeTag
export findFunctionNodeP, indexFunctionNodesP
export buildFunctionNodeIndexP, findIndexedFunctionNodeP
export findFunctionNode, extractFunctionDefsFromAstP
export collectCallIdentifiersP, collectDotExpressionsP
export collectAssertConditionsP, collectIfConditionsP
export assignmentLhsP, collectLocalVariablesP

# ── PNode recursive search ────────────────────────────────────────

# ── PNode child elements ────────────────────────────────────────

# ── PNode nodeText helpers ────────────────────────────────────────

# ── PNode line offset table ────────────────────────────────────────

func nodeFieldP*(node: PNode; fieldName: string): Option[PNode]  {.axiomDecision.} =
  ## Find child node by field name pattern.
  if node.isNil: return none(PNode)
  case node.kind
  of nkExprColonExpr:
    if fieldName == "left" and node.len > 0 and not node[0].isNil: return some(node[0])
    elif fieldName == "right" and node.len > 1 and not node[1].isNil: return some(node[1])
  of nkInfix:
    if fieldName == "left" and node.len > 0 and not node[0].isNil: return some(node[0])
    elif fieldName == "operator" and node.len > 1 and not node[1].isNil: return some(node[1])
    elif fieldName == "right" and node.len > 2 and not node[2].isNil: return some(node[2])
  of nkPrefix:
    if fieldName == "operand" and node.len > 1 and not node[1].isNil: return some(node[1])
  of nkCall:
    if fieldName == "function" and node.len > 0 and not node[0].isNil: return some(node[0])
  else:
    # Leaf/literal nodes have no children — iterating sons raises Defect.
    if node.kind in {nkIntLit, nkInt8Lit, nkInt16Lit, nkInt32Lit, nkInt64Lit,
                     nkUIntLit, nkUInt8Lit, nkUInt16Lit, nkUInt32Lit, nkUInt64Lit,
                     nkFloatLit, nkFloat32Lit, nkFloat64Lit, nkFloat128Lit,
                     nkStrLit, nkTripleStrLit, nkCharLit, nkNilLit, nkCommentStmt,
                     nkNone}:
      discard
    elif fieldName == "body" or fieldName == "consequence":
      for child in node:
        if not child.isNil and child.kind in {nkStmtList, nkBlockStmt, nkBlockExpr}:
          return some(child)
    if fieldName == "left" and node.len > 0 and not node[0].isNil:
      return some(node[0])
    if fieldName == "right" and node.len > 1 and not node[1].isNil:
      return some(node[1])

# ── PNode declaration name resolution ─────────────────────────────

# ── PNode function discovery ──────────────────────────────────────

# ── PNode predicate helpers ───────────────────────────────────────

func hasIdentifierNamedP*(ast: PNode; name: string): bool =
  if ast.isNil: return false
  let target = name.toLowerAscii()
  for idNode in findNodesP(ast, {nkIdent}):
    if idNode.ident.s.toLowerAscii() == target:
      return true
  false

func hasCallToP*(ast: PNode; procName: string): bool =
  if ast.isNil: return false
  let target = procName.toLowerAscii()
  for callNode in findNodesP(ast, {nkCall}):
    if callNode.len > 0 and not callNode[0].isNil:
      let funcName = callNode[0].ident.s.toLowerAscii()
      if funcName == target:
        return true
  false

func hasPragmaNamedP*(ast: PNode; pragmaName: string): bool =
  if ast.isNil: return false
  for pragmaNode in findNodesP(ast, {nkPragma}):
    let pragmaText = pNodeText(pragmaNode).toLowerAscii()
    if pragmaText.contains(pragmaName.toLowerAscii()):
      return true
  false

func hasInfixOperatorP*(ast: PNode; op: string): bool =
  if ast.isNil: return false
  let target = op.toLowerAscii()
  for infixNode in findNodesP(ast, {nkInfix}):
    if infixNode.len > 1 and not infixNode[1].isNil:
      let opText = pNodeText(infixNode[1]).toLowerAscii()
      if opText == target:
        return true
  false

# ── PNode extraction helpers ──────────────────────────────────────

func extractAssignmentsP*(node: PNode): seq[tuple[varName, expr: string]] =
  if node.isNil: return
  case node.kind
  of nkExprColonExpr:
    var lhs = ""
    var rhs = ""
    if node.len > 0 and not node[0].isNil: lhs = pNodeText(node[0])
    if node.len > 1 and not node[1].isNil: rhs = pNodeText(node[1])
    if lhs.len > 0 and rhs.len > 0:
      result.add((varName: lhs, expr: rhs))
  else: discard
  if not node.isNil:
    # Leaf/literal nodes have no children — iterating sons raises Defect.
    if node.kind in {nkIntLit, nkInt8Lit, nkInt16Lit, nkInt32Lit, nkInt64Lit,
                       nkUIntLit, nkUInt8Lit, nkUInt16Lit, nkUInt32Lit, nkUInt64Lit,
                       nkFloatLit, nkFloat32Lit, nkFloat64Lit, nkFloat128Lit,
                       nkStrLit, nkTripleStrLit, nkCharLit, nkNilLit, nkCommentStmt,
                       nkNone}:
      discard
    else:
      for child in node:
        if not child.isNil:
          result.add(extractAssignmentsP(child))

# ── Tree-sitter compatibility constants ────────────────────────────

const
  declarationTags* = [
    "proc_declaration", "func_declaration", "method_declaration",
    "iterator_declaration", "converter_declaration",
    "macro_declaration", "template_declaration"
  ]

# ── PNode call identifier collection ────────────────────────────────

func hasAssignmentToP*(ast: PNode; targetName: string): bool =
  ## Check if AST contains assignment to the given target name.
  ## PNode equivalent of legacy XmlNode-based hasAssignmentTo in pred.nim.
  if ast.isNil: return false
  let target = targetName.toLowerAscii()
  for asgnNode in findNodesP(ast, {nkAsgn}):
    if asgnNode.len > 0 and not asgnNode[0].isNil:
      if pNodeText(asgnNode[0]).toLowerAscii() == target:
        return true
  for typeDef in findNodesP(ast, {nkTypeDef}):
    for ident in findNodesP(typeDef, {nkIdent}):
      if pNodeText(ident).toLowerAscii() == target:
        return true
  for paramDef in findNodesP(ast, {nkIdentDefs}):
    if paramDef.len > 0 and not paramDef[0].isNil:
      if paramDef[0].kind == nkIdent and pNodeText(paramDef[0]).toLowerAscii() == target:
        return true
  false

func hasTypeWithFieldsP*(ast: PNode; fieldNames: openArray[string]): bool =
  ## Check if AST contains a type declaration with all specified field names.
  ## PNode equivalent of legacy XmlNode-based hasTypeWithFields in pred.nim.
  if ast.isNil: return false
  if fieldNames.len == 0: return true
  var requiredFields: HashSet[string] = initHashSet[string]()
  for name in fieldNames:
    requiredFields.incl(name.toLowerAscii())
  for typeDef in findNodesP(ast, {nkTypeDef}):
    var foundFields: HashSet[string] = initHashSet[string]()
    for identDef in findNodesP(typeDef, {nkIdentDefs}):
      if identDef.len > 0 and identDef[0].kind == nkIdent:
        let fieldName = pNodeText(identDef[0])
        foundFields.incl(fieldName.toLowerAscii())
    var allFound = true
    for name in requiredFields:
      if name notin foundFields:
        allFound = false
        break
    if allFound:
      return true
  false

func hasRaiseOrQuitP*(ast: PNode): bool =
  ## Check if AST contains raise, quit, doAssert, or assert calls.
  ## PNode equivalent of legacy XmlNode-based hasRaiseOrQuit in pred.nim.
  if ast.isNil: return false
  for callNode in findNodesP(ast, {nkCall}):
    if callNode.len > 0 and not callNode[0].isNil:
      let name = pNodeText(callNode[0]).toLowerAscii()
      if name in ["raise", "quit", "doassert", "assert"]:
        return true
  for raiseStmt in findNodesP(ast, {nkRaiseStmt}):
    return true
  false

func collectMutatedResourcesP*(fnNode: PNode; moduleGlobals: HashSet[string]): seq[string] =
  ## Collect names of global variables that are mutated (assigned to) in the function.
  ## PNode equivalent of legacy XmlNode-based collectMutatedResources in collect.nim.
  if fnNode.isNil: return
  for asgnNode in findNodesP(fnNode, {nkAsgn}):
    if asgnNode.len > 0 and not asgnNode[0].isNil:
      let lhsText = pNodeText(asgnNode[0])
      if lhsText.len > 0:
        let parts = lhsText.split('.')
        if parts.len > 1:
          let baseName = parts[0]
          if baseName in moduleGlobals:
            result.add(lhsText)
        elif lhsText in moduleGlobals:
          result.add(lhsText)

func classifyModuleAstP*(ast: PNode): tuple[hasConcrete: bool; hasAbstract: bool] =
  ## PNode-based equivalent of legacy XmlNode-based classifyModuleAst in lean.nim.
  ## Classifies a module as concrete (object types with pure/final) or abstract.
  if ast.isNil: return
  let targetKinds: set[TNodeKind] = {nkTypeDef}
  for typeDef in findNodesP(ast, targetKinds):
    for pragmaNode in findNodesP(typeDef, {nkPragma}):
      let pragmaText = pNodeText(pragmaNode).toLowerAscii()
      if pragmaText.contains("{.pure.}") or pragmaText.contains("{.final.}"):
        result.hasConcrete = true
      if pragmaText.contains("{.inheritable.}") or pragmaText.contains("{.abstract.}"):
        result.hasAbstract = true

# ─── String-tagged PNode navigation (tree-sitter compat layer) ──────────
  ## These provide tag strings for PNode navigation (compat with legacy XmlNode API).

func tagToKinds*(tag: string): set[TNodeKind] =
  case tag
  of "call": result = {nkCall}
  of "identifier": result = {nkIdent, nkSym}
  of "infix_expression": result = {nkInfix}
  of "operator": result = {nkIdent, nkSym}
  of "pragma": result = {nkPragma}
  of "for_statement": result = {nkForStmt}
  of "if_statement": result = {nkIfStmt}
  of "case_statement": result = {nkCaseStmt}
  of "case_branch": result = {nkOfBranch}
  of "guard": result = {nkOfBranch}
  of "while_statement": result = {nkWhileStmt}
  of "assignment": result = {nkAsgn}
  of "parameter_declaration_list", "parameter_declaration": result = {nkIdentDefs}
  of "proc_declaration", "func_declaration": result = ProcDefKinds
  else: discard

func findNodes*(root: PNode; tag: string): seq[PNode] =
  ## PNode-compatible findNodes using string tags (compat with legacy XmlNode API).
  if root.isNil: return
  let kinds = tagToKinds(tag)
  if kinds.len > 0 and root.kind in kinds:
    result.add(root)
  for child in root:
    if not child.isNil:
      result.add(findNodes(child, tag))

func findNodes*(root: PNode; tag: string; excludeTags: openArray[string]): seq[PNode] =
  ## PNode-compatible findNodes with exclusion list (compat with legacy XmlNode API).
  if root.isNil: return
  let kinds = tagToKinds(tag)
  var skipSubtree = false
  if kinds.len > 0 and root.kind in kinds:
    result.add(root)
  if tag in excludeTags:
    skipSubtree = true
  for child in root:
    if not child.isNil and not skipSubtree:
      result.add(findNodes(child, tag, excludeTags))

func findFirstNode*(root: PNode; tag: string): Option[PNode]  {.axiomDecision.} =
  ## PNode-compatible findFirstNode using string tags (compat with legacy XmlNode API).
  if root.isNil: return none(PNode)
  let kinds = tagToKinds(tag)
  if kinds.len > 0 and root.kind in kinds:
    return some(root)
  for child in root:
    if not child.isNil:
      let found = findFirstNode(child, tag)
      if found.isSome:
        return found
  none(PNode)

# ── PNode Construction Helpers ──

func newNode*(k: TNodeKind; children: openArray[PNode] = @[]): PNode =
  result = newNode(k)
  for c in children: addSonNilAllowed(result, c)

func newIdent*(s: string): PNode =
  ## Create an identifier PNode using a minimal approach.
  ## Uses newNode with nkIdent kind and stores the name in strVal.
  result = newNode(nkIdent)
  result.strVal = s

func newStrLit*(s: string): PNode =
  result = newNode(nkStrLit)
  result.strVal = s

func newInt64Lit*(v: int64): PNode =
  result = newNode(nkInt64Lit)
  result.intVal = v

func newFloat64Lit*(v: float64): PNode =
  result = newNode(nkFloat64Lit)
  result.floatVal = v

