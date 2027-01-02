import core/trusted/layer_declaration
axiomLayer "trusted"
{.push raises: [].}

## PNode → CanonNode bridge (WP1.5-a).
##
## Purpose: let headless-parsed EXTERNAL subject sources flow into the existing
## CanonNode→IRFuncDef production path (ast_to_ir.convertFuncDefCanon) without
## any PNode→NimNode casting, which is forbidden by
## docs/spec/pnode_nimnode_type_separation_quirk.md (ptr vs ref type separation).
##
## Mapping contract: mirrors tools/shared/canonical_ast.nim::toCanon(NimNode)
## field-for-field — kind via nimKindToCanon, name for ident/sym, strVal for
## string literals (+ident), intVal/floatVal for literal families, then
## recursive children. Structural identity between the two frontends is the
## WP1.5 acceptance anchor (serializeIRFuncDef byte-equality test).

import core/parser_utils                 # PNode + compiler ast re-exports
import std/strutils                      # contains(s, sub)
import shared/canonical_ast              # CanonNode / CanonKind / nimKindToCanon
## TNodeKind nk* constants, ident access
import compiler/[ast, idents]

func pnodeKindName*(n: PNode): string =
  ## Diagnostics helper: raw nk name for unsupported-kind reporting.
  $(n.kind)

func toCanonKind(nk: TNodeKind): CanonKind =
  ## PNode (TNodeKind) → CanonKind. Deliberately parallel to
  ## canonical_ast.nim::nimKindToCanon so both frontends converge on the same
  ## discriminators. Unmapped kinds land on ckUnknown, mirroring toCanon.
  # case-converted: nk
  result = if nk == nkEmpty:            ckEmpty
  elif nk == nkIdent:            ckIdent
  elif nk == nkSym:              ckSym
  elif nk == nkCharLit:          ckCharLit
  elif nk in {nkIntLit..nkInt64Lit}: CanonKind(ord(ckIntLit) + ord(nk) - ord(nkIntLit))
  elif nk in {nkUIntLit..nkUInt64Lit}: CanonKind(ord(ckUIntLit) + ord(nk) - ord(nkUIntLit))
  elif nk in {nkFloatLit..nkFloat128Lit}: CanonKind(ord(ckFloatLit) + ord(nk) - ord(nkFloatLit))
  elif nk == nkStrLit:           ckStrLit
  elif nk == nkRStrLit:          ckRStrLit
  elif nk == nkTripleStrLit:     ckTripleStrLit
  elif nk == nkNilLit:           ckNilLit
  elif nk == nkCommand:          ckCommand
  elif nk == nkCall:             ckCall
  elif nk == nkInfix:            ckInfix
  elif nk == nkPrefix:           ckPrefix
  elif nk == nkPostfix:          ckPostfix
  elif nk == nkExprEqExpr:       ckExprEqExpr
  elif nk == nkExprColonExpr:    ckExprColonExpr
  elif nk == nkIdentDefs:        ckIdentDefs
  elif nk == nkVarTuple:         ckVarTuple
  elif nk == nkPar:              ckPar
  elif nk == nkObjConstr:        ckObjConstr
  elif nk == nkCurly:            ckCurly
  elif nk == nkCurlyExpr:        ckCurlyExpr
  elif nk == nkBracket:          ckBracket
  elif nk == nkBracketExpr:      ckBracketExpr
  elif nk == nkPragmaExpr:       ckPragmaExpr
  elif nk == nkRange:            ckRange
  elif nk == nkDotExpr:          ckDotExpr
  elif nk == nkIfExpr:           ckIfExpr
  elif nk == nkElifBranch:       ckElifBranch
  elif nk == nkElse:             ckElse
  elif nk == nkElifExpr:         ckElifExpr
  elif nk == nkElseExpr:         ckElseExpr
  elif nk == nkLambda:           ckLambda
  elif nk == nkDo:               ckDo
  elif nk == nkClosedSymChoice:  ckClosedSymChoice
  elif nk == nkOpenSymChoice:    ckOpenSymChoice
  elif nk == nkHiddenStdConv:    ckHiddenStdConv
  elif nk == nkHiddenSubConv:    ckHiddenSubConv
  elif nk == nkConv:             ckConv
  elif nk == nkCast:             ckCast
  elif nk == nkStaticStmt:       ckStaticStmt
  elif nk == nkProcDef:          ckProcDef
  elif nk == nkFuncDef:          ckFuncDef
  elif nk == nkMethodDef:        ckMethodDef
  elif nk == nkConverterDef:     ckConverterDef
  elif nk == nkMacroDef:         ckMacroDef
  elif nk == nkTemplateDef:      ckTemplateDef
  elif nk == nkIteratorDef:      ckIteratorDef
  elif nk == nkOfBranch:         ckOfBranch
  elif nk == nkExceptBranch:     ckExceptBranch
  elif nk == nkIfStmt:           ckIfStmt
  elif nk == nkWhenStmt:         ckWhenStmt
  elif nk == nkForStmt:          ckForStmt
  elif nk == nkParForStmt:       ckParForStmt
  elif nk == nkWhileStmt:        ckWhileStmt
  elif nk == nkCaseStmt:         ckCaseStmt
  elif nk == nkVarSection:       ckVarSection
  elif nk == nkLetSection:       ckLetSection
  elif nk == nkConstSection:     ckConstSection
  elif nk == nkConstDef:         ckConstDef
  elif nk == nkTypeDef:          ckTypeDef
  elif nk == nkYieldStmt:        ckYieldStmt
  elif nk == nkDefer:            ckDefer
  elif nk == nkTryStmt:          ckTryStmt
  elif nk == nkFinally:          ckFinally
  elif nk == nkRaiseStmt:        ckRaiseStmt
  elif nk == nkReturnStmt:       ckReturnStmt
  elif nk == nkBreakStmt:        ckBreakStmt
  elif nk == nkContinueStmt:     ckContinueStmt
  elif nk == nkBlockStmt:        ckBlockStmt
  elif nk == nkDiscardStmt:      ckDiscardStmt
  elif nk == nkStmtList:         ckStmtList
  elif nk == nkStmtListExpr:     ckStmtListExpr
  elif nk == nkBlockExpr:        ckBlockExpr
  elif nk == nkObjectTy:         ckObjectTy
  elif nk == nkTupleTy:          ckTupleTy
  elif nk == nkRefTy:            ckRefTy
  elif nk == nkPtrTy:            ckPtrTy
  elif nk == nkVarTy:            ckVarTy
  elif nk == nkEnumTy:           ckEnumTy
  elif nk == nkEnumFieldDef:     ckEnumFieldDef
  elif nk == nkFormalParams:     ckFormalParams
  elif nk == nkGenericParams:    ckGenericParams
  elif nk == nkImportStmt:       ckImportStmt
  elif nk == nkImportExceptStmt: ckImportExceptStmt
  elif nk == nkExportStmt:       ckExportStmt
  elif nk == nkExportExceptStmt: ckExportExceptStmt
  elif nk == nkFromStmt:         ckFromStmt
  elif nk == nkIncludeStmt:      ckIncludeStmt
  elif nk == nkBindStmt:         ckBindStmt
  elif nk == nkMixinStmt:        ckMixinStmt
  elif nk == nkUsingStmt:        ckUsingStmt
  elif nk == nkAsgn:             ckAsgn
  elif nk == nkRecCase:          ckRecCase
  elif nk == nkDistinctTy:       ckDistinctTy
  elif nk == nkCommentStmt:      ckCommentStmt
  else:                  ckUnknown

func pnodeToCanon*(n: PNode): CanonNode {.raises: [].} =
  ## Convert a single PNode into a CanonNode, mirroring toCanon(NimNode):
  ##   kind   = canonical enum via the parallel table above,
  ##   name   = identifier/symbol text (nkIdent uses ident.s, nkSym sym.name.s),
  ##   strVal = string-literal payload (plus ident text, mirroring toCanon),
  ##   intVal = integer/char literal payloads, floatVal = float families,
  ##   children = recursive conversion in source order.
  ## sourceSpanRef stays empty on this path; it is provenance-only by contract
  ## (docs/spec/canonical_ast_identity.md) and never part of identity.
  result.kind = toCanonKind(n.kind)
  # case-converted: n.kind
  if n.kind == nkIdent:
    result.name = n.ident.s
    result.strVal = n.ident.s
  elif n.kind == nkSym:
    result.name = n.sym.name.s
    result.strVal = n.sym.name.s
  elif n.kind in {nkStrLit, nkRStrLit, nkTripleStrLit}:
    result.strVal = n.strVal
  elif n.kind == nkCharLit:
    result.intVal = n.intVal
  elif n.kind in {nkIntLit..nkInt64Lit, nkUIntLit..nkUInt64Lit}:
    result.intVal = n.intVal
  elif n.kind in {nkFloatLit..nkFloat128Lit}:
    result.floatVal = n.floatVal
  else:
    discard
  var kids: seq[CanonNode] = @[]
  # Atom kinds (ident/sym/literals) have no `sons` — accessing n.len raises
  # FieldDefect on them (compiler/ast.nim len() contract). Guard by kind.
  if n.kind notin {nkEmpty, nkIdent, nkSym, nkCharLit,
                   nkIntLit..nkInt64Lit, nkUIntLit..nkUInt64Lit,
                   nkFloatLit..nkFloat128Lit,
                   nkStrLit, nkRStrLit, nkTripleStrLit, nkNilLit}:
    for i in 0 ..< n.len:
      if not n[i].isNil:
        kids.add(pnodeToCanon(n[i]))
  result.children = kids

func findFuncDefP*(root: PNode; procName, paramTypeHint: string): PNode =
  ## Locate a func/proc definition by name and an optional param-type substring
  ## in its formal params. Explicit-stack traversal (no nested proc), so the
  ## whole helper counts as ONE func against the src/core proc budget.
  ## Overload disambiguation is textual and deterministic (first match wins).
  var stack: seq[PNode] = @[root]
  while stack.len > 0:
    let n = stack.pop()
    if n.isNil: continue
    # Atom kinds have no `sons`; touching n.len/n[i] raises FieldDefect.
    if n.kind in {nkEmpty, nkIdent, nkSym, nkCharLit,
                  nkIntLit..nkInt64Lit, nkUIntLit..nkUInt64Lit,
                  nkFloatLit..nkFloat128Lit, nkStrLit, nkRStrLit,
                  nkTripleStrLit, nkNilLit}:
      continue
    if n.kind in {nkFuncDef, nkProcDef} and n.len > 0:
      var nameText = ""
      let head = n[0]
      if not head.isNil:
        # case-converted: head.kind
        if head.kind == nkIdent: nameText = head.ident.s
        elif head.kind == nkSym: nameText = head.sym.name.s
        elif head.kind == nkPostfix:
          if head.len > 1 and not head[1].isNil and head[1].kind == nkIdent:
            nameText = head[1].ident.s
        else: discard
      if nameText == procName:
        if paramTypeHint.len == 0:
          return n
        if n.len > 3 and not n[3].isNil:
          var hintHit = false
          for i in 1 ..< n[3].len:
            let idn = n[3][i]
            if not idn.isNil and idn.kind == nkIdentDefs and idn.len >= 3:
              let tyNode = idn[idn.len - 2]
              if not tyNode.isNil:
                var tyText = ""
                if tyNode.kind == nkIdent and tyNode.ident != nil:
                  tyText = tyNode.ident.s
                elif tyNode.kind == nkSym and tyNode.sym != nil:
                  tyText = tyNode.sym.name.s
                if tyText.contains(paramTypeHint):
                  hintHit = true
          if hintHit:
            return n
    for i in 0 ..< n.len:
      # Atom kinds have no `sons` — n.len raises FieldDefect on them
      # (compiler/ast.nim len() contract). Guard pushes like pnodeToCanon does.
      if not n[i].isNil and n.kind notin {nkEmpty, nkIdent, nkSym, nkCharLit,
          nkIntLit..nkInt64Lit, nkUIntLit..nkUInt64Lit,
          nkFloatLit..nkFloat128Lit, nkStrLit, nkRStrLit, nkTripleStrLit, nkNilLit}:
        stack.add(n[i])
  nil



func declHeadNameP(n: PNode): string =
  ## Declaration-name extraction shared by findDeclarationKindP: handles the
  ## exported postfix form (`name*`, nkPostfix) and the quoted identifier
  ## form (nkAccQuoted), mirroring findFuncDefP's head handling.
  if n.isNil:
    return ""
  if n.kind == nkIdent:
    return n.ident.s
  if n.kind == nkSym:
    return n.sym.name.s
  if n.kind == nkPostfix:
    if n.len >= 2:
      return declHeadNameP(n[1])
    return ""
  if n.kind == nkAccQuoted:
    var acc = ""
    for i in 0 ..< n.len:
      acc.add(declHeadNameP(n[i]))
    return acc
  ""

func findDeclarationKindP*(root: PNode; symbolName: string): string =
  ## Return the Nim declaration keyword ("proc", "func", "method", "iterator",
  ## "converter", "template", "macro", "type", "const", "var", "let") of the
  ## named declaration, or "" when no declaration by that name is present.
  ## Explicit-stack traversal (one func). Used by extraction diagnostics and
  ## subject-intake validation to distinguish a non-routine declaration kind
  ## from a genuinely missing symbol - never to widen the certified subset.
  result = ""
  if root.isNil or symbolName.len == 0:
    return
  var stack: seq[PNode] = @[root]
  while stack.len > 0 and result.len == 0:
    let n = stack.pop()
    if n.isNil:
      continue
    if n.kind in {nkEmpty, nkIdent, nkSym, nkCharLit,
                  nkIntLit..nkInt64Lit, nkUIntLit..nkUInt64Lit,
                  nkFloatLit..nkFloat128Lit, nkStrLit, nkRStrLit,
                  nkTripleStrLit, nkNilLit}:
      continue
    var kindName = ""
    var matched = false
    case n.kind
    of nkFuncDef:
      kindName = "func"
      matched = n.len > 0 and declHeadNameP(n[0]) == symbolName
    of nkProcDef:
      kindName = "proc"
      matched = n.len > 0 and declHeadNameP(n[0]) == symbolName
    of nkMethodDef:
      kindName = "method"
      matched = n.len > 0 and declHeadNameP(n[0]) == symbolName
    of nkIteratorDef:
      kindName = "iterator"
      matched = n.len > 0 and declHeadNameP(n[0]) == symbolName
    of nkConverterDef:
      kindName = "converter"
      matched = n.len > 0 and declHeadNameP(n[0]) == symbolName
    of nkTemplateDef:
      kindName = "template"
      matched = n.len > 0 and declHeadNameP(n[0]) == symbolName
    of nkMacroDef:
      kindName = "macro"
      matched = n.len > 0 and declHeadNameP(n[0]) == symbolName
    of nkTypeDef:
      kindName = "type"
      matched = n.len > 0 and declHeadNameP(n[0]) == symbolName
    of nkConstDef:
      kindName = "const"
      matched = n.len > 0 and declHeadNameP(n[0]) == symbolName
    of nkVarSection, nkLetSection, nkConstSection:
      let sectionKind =
        if n.kind == nkVarSection: "var"
        elif n.kind == nkLetSection: "let"
        else: "const"
      for i in 0 ..< n.len:
        let d = n[i]
        if not d.isNil and d.kind in {nkIdentDefs, nkConstDef, nkVarTuple} and
            d.len > 0 and declHeadNameP(d[0]) == symbolName:
          kindName = sectionKind
          matched = true
          break
    else:
      discard
    if matched:
      result = kindName
      break
    for i in 0 ..< n.len:
      if not n[i].isNil and n.kind notin {nkEmpty, nkIdent, nkSym, nkCharLit,
          nkIntLit..nkInt64Lit, nkUIntLit..nkUInt64Lit,
          nkFloatLit..nkFloat128Lit, nkStrLit, nkRStrLit, nkTripleStrLit, nkNilLit}:
        stack.add(n[i])

{.pop.}
