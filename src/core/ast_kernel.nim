import compiler/[ast, idents]
import std/[strutils, algorithm, options, sets, tables]
import core/trusted/axiom_pragmas_lite
import core/parser_utils
import core/crypto/hash_kernel
import core/results
import core/sloc_policy

const CanonicalHashAlgorithm* = "nim-pnode-canonical-v2"

const EffectiveSlocAlgorithmVersion* = sloc_policy.EffectiveSlocAlgorithmVersion
const EffectiveSlocPolicyVersion* = sloc_policy.EffectiveSlocPolicyVersion

const
  nkHiddenKinds* = {nkHiddenCallConv, nkHiddenStdConv, nkHiddenSubConv,
                     nkHiddenAddr, nkHiddenDeref, nkHiddenTryStmt}

func extractEffectiveSourceSpans*(n: PNode): seq[(int, int)] {.raises: [], axiomDecision(
  id = "DECISION-0003",
  reason = "PNode traversal to collect source-origin effective unit line intervals for EffectiveSLOC computation; policy version: " & EffectiveSlocPolicyVersion,
  adr = "docs/spec/effective_sloc.md",
  introduced = "v2"
).} =
  if n.isNil:
    return @[]
  if n.info.line == 0:
    for i in 0 ..< n.safeLen:
      result.add extractEffectiveSourceSpans(n[i])
    return result
  if n.kind == nkCommentStmt:
    return @[]
  if n.kind == nkEmpty:
    for i in 0 ..< n.safeLen:
      result.add extractEffectiveSourceSpans(n[i])
    return result
  # case-converted: n.kind
  if n.kind in nkHiddenKinds:
    for i in 0 ..< n.safeLen:
      result.add extractEffectiveSourceSpans(n[i])
    return result
  elif n.kind in {nkStmtList, nkStmtListExpr, nkBlockStmt, nkBlockExpr, nkStmtListType, nkBlockType, nkProcDef, nkFuncDef, nkTemplateDef, nkMacroDef, nkMethodDef, nkConverterDef, nkIteratorDef, nkWhenStmt, nkIfStmt, nkCaseStmt, nkTryStmt}:
    for i in 0 ..< n.safeLen:
      result.add extractEffectiveSourceSpans(n[i])
    return result
  else: discard
  let startLine = n.info.line.int
  let endLine = if n.kind in {nkStrLit, nkTripleStrLit}:
                  startLine + n.strVal.splitLines().len
                else:
                  maxSourceLine(n)
  if endLine > 0:
    result.add (startLine, endLine)
  for i in 0 ..< n.safeLen:
    result.add extractEffectiveSourceSpans(n[i])

func effectiveSlocFromSpans*(spans: seq[(int, int)]): int {.raises: [], axiomDecision(
  id = "DECISION-0004",
  reason = "Interval union to compute distinct effective source line count from extracted spans; policy version: " & EffectiveSlocPolicyVersion,
  adr = "docs/spec/effective_sloc.md",
  introduced = "v2"
).} =
  if spans.len == 0:
    return 0
  var sorted = spans.sortedByIt(it[0])
  var curStart = sorted[0][0]
  var curEnd = sorted[0][1]
  for i in 1 ..< sorted.len:
    let s = sorted[i][0]
    let e = sorted[i][1]
    if s <= curEnd + 1:
      if e > curEnd:
        curEnd = e
    else:
      result.inc curEnd - curStart + 1
      curStart = s
      curEnd = e
  result.inc curEnd - curStart + 1

proc parseSourceToPNode*(source: string): Result[PNode, string] {.raises: [], axiomDecision(
  id = "DECISION-0001",
  reason = "Reuse parseNimRes from parser_utils for fail-closed PNode extraction",
  adr = "docs/spec/canonical_ast_identity.md",
  introduced = "v2"
).} =
  parseNimRes(source)

func canonicalProjectVal*(n: PNode): string {.raises: [].} =
  # case-converted: n.kind
  result = if n.kind == nkIdent:
    if n.ident.isNil: "" else: n.ident.s
  elif n.kind == nkSym:
    if n.sym.isNil or n.sym.name.isNil: "" else: n.sym.name.s
  elif n.kind in {nkIntLit..nkUInt64Lit}:
    $n.intVal
  elif n.kind in {nkFloatLit..nkFloat128Lit}:
    $n.floatVal
  elif n.kind in {nkStrLit..nkTripleStrLit}:
    n.strVal
  elif n.kind == nkCharLit:
    $n.intVal
  elif n.kind in {nkEmpty, nkNilLit}:
    ""
  else:
    ""

func canonicalizePNode*(n: PNode): string {.raises: [].} =
  if n.isNil:
    return ""
  var parts: seq[string]
  parts.add($n.kind)
  # case-converted: n.kind
  if n.kind in {nkIdent, nkSym, nkIntLit..nkUInt64Lit, nkFloatLit..nkFloat128Lit, nkStrLit..nkTripleStrLit, nkCharLit, nkEmpty, nkNilLit}:
    parts.add(canonicalProjectVal(n))
  elif n.kind in {nkTableConstr, nkCurly}:
    var childReprs: seq[string]
    for i in 0 ..< n.safeLen:
      childReprs.add(canonicalizePNode(n[i]))
    childReprs.sort()
    for repr in childReprs:
      parts.add(repr)
  else:
    for i in 0 ..< n.safeLen:
      parts.add(canonicalizePNode(n[i]))
  result = parts.join("|")

proc computeCanonicalAstHash*(source: string): Result[string, string] {.raises: [], axiomDecision(
  id = "DECISION-0002",
  reason = "Source-to-hash pipeline: parse fail-closed, canonicalize, then SHA-256 with algorithm version prefix",
  adr = "docs/spec/canonical_ast_identity.md",
  introduced = "v2"
).} =
  let parsed = parseSourceToPNode(source)
  if parsed.isErr:
    return err(parsed.err)
  let canonical = canonicalizePNode(parsed.get)
  let hashHex = sha256Hex(canonical)
  ok("sha256:v2:" & CanonicalHashAlgorithm & ":" & hashHex)

func sourceSloc*(node: PNode): int {.raises: [], axiomDecision(
  id = "DECISION-0008",
  reason = "Public SLOC computation entry point: delegates to extractEffectiveSourceSpans + effectiveSlocFromSpans; decision-bearing public per §0.10 R1",
  adr = "docs/spec/effective_sloc.md",
  introduced = "v9"
).} =
  let spans = extractEffectiveSourceSpans(node)
  effectiveSlocFromSpans(spans)

func effectiveSloc*(node: PNode; ctx: WhenContext): Result[int, UnknownReason] {.raises: [], axiomDecision(
  id = "DECISION-0009",
  reason = "EffectiveSLOC with WhenContext-aware branch selection; Result-bearing public per §0.10 R1; policy version: " & EffectiveSlocPolicyVersion,
  adr = "docs/spec/effective_sloc.md",
  introduced = "v9"
).} =
  let spansResult = extractEffectiveSourceSpansCtx(node, ctx)
  if spansResult.isErr:
    return err(spansResult.error)
  ok(effectiveSlocFromSpans(spansResult.get))

# ---------------------------------------------------------------------------
# PNode discovery and collection helpers (moved from core/parsers/pnode_nav.nim)
# ---------------------------------------------------------------------------

{.push raises: [].}
type FunctionNodeIndex* = Table[string, PNode]
  ## Case-folded declaration-name -> ProcDef node. Built once per module; callers
  ## that resolve many names in the same AST look up in O(1) instead of
  ## re-walking every ProcDef per name.
type
  FunctionDef* = object
    name*: string
    params*: seq[tuple[name, nimType: string]]
    returnType*: string
    bodyNode*: PNode
func declarationNameP(declNameNode: PNode): string =
  ## Resolve a declaration's own name from its name node (`declNode[0]`).
  ## An exported declaration wraps the name: `proc foo*()` carries
  ## `nkPostfix(nkIdent"*", nkIdent"foo")` (docs/spec/nim_ast_node_shape_quirks
  ## .md Q1), so `findFirstNodeP` returns the marker `"*"`, not the name.
  ## Unwrapping to the last nkIdent son keeps working if a declaration gains
  ## another wrapping form. Same rule as procNameFromDeclNode in
  ## symbol_graph/global_symbol_graph_builder_part2.nim and extractName in
  ## gate/nimtry/nimtry_extract_part1.nim; neither is reachable from here (the
  ## first imports this module, the second is the gate layer), so the predicate
  ## lives once, in this file.
  if declNameNode.isNil: return ""
  var nameNode: PNode
  if declNameNode.kind == nkPostfix:
    if declNameNode.len < 2: return ""
    for identNode in findNodesP(declNameNode, {nkIdent}):
      nameNode = identNode
  else:
    let nameNodeOpt = findFirstNodeP(declNameNode, {nkIdent})
    if nameNodeOpt.isNone: return ""
    nameNode = nameNodeOpt.get
  if nameNode.isNil: return ""
  if nameNode.kind == nkIdent:
    result = nameNode.ident.s
  elif nameNode.kind == nkSym:
    result = nameNode.sym.name.s
func findFunctionNodeP*(ast: PNode; functionName: string): Option[PNode]  {.axiomDecision.} =
  if ast.isNil: return none(PNode)
  let target = functionName.strip().toLowerAscii()
  for node in findNodesP(ast, ProcDefKinds):
    if node.len > 0 and not node[0].isNil:
      if declarationNameP(node[0]).strip().toLowerAscii() == target:
        return some(node)
  none(PNode)
func indexFunctionNodesP*(ast: PNode): Table[string, PNode] =
  if ast.isNil: return
  for node in findNodesP(ast, ProcDefKinds):
    if node.len > 0 and not node[0].isNil:
      let nm = declarationNameP(node[0])
      if nm.len > 0:
        result[nm] = node
func buildFunctionNodeIndexP*(ast: PNode): FunctionNodeIndex =
  ## Build the lookup `findIndexedFunctionNodeP` consumes. The key is the same
  ## `strip().toLowerAscii()` form `findFunctionNodeP` compares against, so the
  ## two resolve identically; later duplicates win exactly as they do in the
  ## linear scan's `return some(node)` order.
  if ast.isNil: return
  for node in findNodesP(ast, ProcDefKinds):
    if node.len > 0 and not node[0].isNil:
      let nm = declarationNameP(node[0]).strip().toLowerAscii()
      if nm.len > 0:
        result[nm] = node
func findIndexedFunctionNodeP*(index: FunctionNodeIndex; functionName: string): Option[PNode] =
  ## O(1) counterpart of `findFunctionNodeP` over a prebuilt index.
  let target = functionName.strip().toLowerAscii()
  if target.len == 0: return none(PNode)
  let node = index.getOrDefault(target)
  if node.isNil: return none(PNode)
  some(node)
func extractFunctionDefsFromAstP*(ast: PNode): seq[FunctionDef] =
  if ast.isNil: return
  for node in findNodesP(ast, ProcDefKinds):
    var fd: FunctionDef
    if node.len > 0 and not node[0].isNil:
      fd.name = declarationNameP(node[0])
    if fd.name.len == 0: continue
    for paramNode in findNodesP(node, {nkIdentDefs}):
      var paramName = ""
      var paramType = ""
      if paramNode.len > 0 and not paramNode[0].isNil:
        paramName = paramNode[0].ident.s
      if paramNode.len > 1 and not paramNode[1].isNil:
        paramType = pNodeText(paramNode[1])
      if paramName.len > 0:
        fd.params.add((name: paramName, nimType: paramType))
    for child in node:
      if not child.isNil and child.kind in {nkStmtList, nkBlockStmt, nkBlockExpr}:
        fd.bodyNode = child
        break
    result.add(fd)
func collectCallIdentifiersP*(fnNode: PNode): seq[string] =
  ## Collect all call identifiers from a PNode (PNode equivalent of legacy XmlNode API).
  if fnNode.isNil: return
  for callNode in findNodesP(fnNode, {nkCall}):
    if callNode.len > 0 and not callNode[0].isNil:
      let nameNode = callNode[0]
      if nameNode.kind in {nkIdent, nkSym}:
        let nm = if nameNode.kind == nkIdent:
                   nameNode.ident.s
                 else:
                   nameNode.sym.name.s
        if nm.len > 0:
          result.add(nm)
  # Also check nkPrefix calls (e.g., `^x`)
  for prefixNode in findNodesP(fnNode, {nkPrefix}):
    if prefixNode.len > 0 and not prefixNode[0].isNil:
      let nameNode = prefixNode[0]
      if nameNode.kind in {nkIdent, nkSym}:
        let nm = if nameNode.kind == nkIdent:
                   nameNode.ident.s
                 else:
                   nameNode.sym.name.s
        if nm.len > 0:
          result.add(nm)

# -- PNode dot expression collection --------------------------------
func collectDotExpressionsP*(fnNode: PNode): seq[string] =
  ## Collect base names from dot expressions (a.b.c -> "a") (PNode equivalent of legacy XmlNode API).
  if fnNode.isNil: return
  for dotNode in findNodesP(fnNode, {nkDotExpr}):
    if dotNode.len > 0 and not dotNode[0].isNil:
      let base = dotNode[0]
      if base.kind == nkIdent:
        let nm = base.ident.s
        if nm.len > 0:
          result.add(nm)
      elif base.kind == nkDotExpr:
        # Nested dot expr: a.b.c - get the leftmost base
        var n = base
        while n.len > 0 and not n[0].isNil and n[0].kind == nkDotExpr:
          n = n[0]
        if n[0].kind == nkIdent:
          let nm = n[0].ident.s
          if nm.len > 0:
            result.add(nm)

# -- PNode assertion/if condition collection (equivalent to pred.nim) ---
func collectAssertConditionsP*(ast: PNode): seq[PNode] =
  ## Collect all doAssert call nodes from the AST.
  ## PNode equivalent of legacy XmlNode-based collectAssertConditions in pred.nim.
  if ast.isNil: return
  for callNode in findNodesP(ast, {nkCall}):
    if callNode.len > 0 and not callNode[0].isNil:
      let funcName = pNodeText(callNode[0])
      if funcName == "doAssert":
        result.add(callNode)
func collectIfConditionsP*(ast: PNode): seq[PNode] =
  ## Collect all if-statement conditions from the AST.
  ## Handles both nkIfStmt (statement if) and nkIfExpr (inline if).
  ## PNode equivalent of legacy XmlNode-based collectIfConditions in pred.nim.
  if ast.isNil: return
  for ifNode in findNodesP(ast, {nkIfStmt}):
    for child in ifNode:
      if child.kind == nkOfBranch and child.len > 0 and not child[0].isNil:
        result.add(child[0])
  for ifExpr in findNodesP(ast, {nkIfExpr}):
    if ifExpr.len > 0 and not ifExpr[0].isNil:
      result.add(ifExpr[0])
func assignmentLhsP*(assignNode: PNode): Option[PNode]  {.axiomDecision.} =
  ## Get the left-hand side of an assignment node.
  ## PNode equivalent of legacy XmlNode-based assignmentLhs in collect.nim.
  if assignNode.isNil: return none(PNode)
  case assignNode.kind
  of nkAsgn:
    if assignNode.len > 0 and not assignNode[0].isNil:
      return some(assignNode[0])
  of nkInfix, nkPrefix, nkPostfix:
    discard
  else:
    if assignNode.len > 0 and not assignNode[0].isNil:
      return some(assignNode[0])
  none(PNode)
func collectLocalVariablesP*(fnNode: PNode): HashSet[string] =
  ## Collect local variable names from declarations, parameters, and loops.
  ## PNode equivalent of legacy XmlNode-based collectLocalVariables in collect.nim.
  if fnNode.isNil: return
  let targetKinds: set[TNodeKind] = {nkIdentDefs, nkVarSection, nkLetSection}
  for identDef in findNodesP(fnNode, targetKinds):
    if identDef.len > 0 and identDef[0].kind == nkIdent:
      result.incl(identDef[0].ident.s)
  for paramDef in findNodesP(fnNode, {nkIdentDefs}):
    # Parameter definitions at proc level
    if paramDef.len > 0 and paramDef[0].kind == nkIdent:
      result.incl(paramDef[0].ident.s)
  for forStmt in findNodesP(fnNode, {nkForStmt}):
    if forStmt.len > 1 and not forStmt[1].isNil and forStmt[1].kind == nkIdent:
      result.incl(forStmt[1].ident.s)
func findFunctionNode*(ast: PNode; functionName: string): Option[PNode]  {.axiomDecision.} =
  ## PNode-compatible findFunctionNode (compat with legacy XmlNode API).
  if ast.isNil: return none(PNode)
  let target = functionName.strip().toLowerAscii()
  for node in findNodesP(ast, ProcDefKinds):
    if node.len > 0 and not node[0].isNil:
      if declarationNameP(node[0]).strip().toLowerAscii() == target:
        return some(node)
  none(PNode)

{.pop.}
