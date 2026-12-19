import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}
import core/schema/cst_span

## CST node classification and concrete node representation.

type
  CstNodeKind* = enum
    ## High-level CST node classification.
    cstUnknown
    cstLeaf
    cstInternal
    cstError

  NodeDetail* = enum
    ## Fine-grained node classification for ConcreteCstNode.
    ndNil
    ndIdent
    ndLitInt
    ndLitFloat
    ndLitStr
    ndLitChar
    ndKeyword
    ndOperator
    ndPunctuation
    ndComment
    ndWhitespace
    ndNewline
    ndCall
    ndInfix
    ndPrefix
    ndDot
    ndParen
    ndBracket
    ndCurly
    ndStmtList
    ndProc
    ndFunc
    ndMethod
    ndTemplate
    ndMacro
    ndType
    ndEnum
    ndObject
    ndTuple
    ndModule
    ndImport
    ndExport
    ndInclude
    ndIf
    ndElif
    ndElse
    ndWhile
    ndFor
    ndCase
    ndBlock
    ndVar
    ndLet
    ndConst
    ndAsgn
    ndReturn
    ndDiscard
    ndBreakStmt
    ndContinueStmt
    ndYield
    ndRaise
    ndTry
    ndExcept
    ndFinally
    ndPragma
    ndGenericParam
    ndParamList
    ndArgList
    ndReturnType
    ndTypeSection
    ndVarSection
    ndLetSection
    ndConstSection
    ndRange
    ndColon
    ndCommand
    ndLambda
    ndDo
    ndBindings
    ndArrayConstr
    ndTupleConstr
    ndSuf
    ndError

  ConcreteCstNode* {.acyclic.} = ref object
    ## Concrete CstNode implementation for testing and prototyping.
    ## Satisfies the CstNode interface contract (see above).
    name*: string
    kind*: CstNodeKind
    detail*: NodeDetail
    span*: CstSpan
    children*: seq[ConcreteCstNode]
    isNamed*: bool

func newCstNode*(
  nodeName: string = "",
  nodeKind: CstNodeKind = cstUnknown,
  nodeDetail: NodeDetail = ndNil,
  nodeSpan: CstSpan = default(CstSpan),
  nodeChildren: seq[ConcreteCstNode] = @[],
  nodeIsNamed: bool = false
): ConcreteCstNode {.raises: [].} =
  ## Convenience constructor for ConcreteCstNode.
  ## Uses prefixed parameter names to avoid Nim's object-constructor syntax conflict.
  ConcreteCstNode(
    name: nodeName, kind: nodeKind, detail: nodeDetail,
    span: nodeSpan, children: nodeChildren, isNamed: nodeIsNamed
  )

{.pop.}
