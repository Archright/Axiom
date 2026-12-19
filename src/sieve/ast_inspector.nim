import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}
## Sieve-level AST inspector — I/O-dependent safe wrapper.
## Core types and pure procs live in core/interfaces/ast_inspector.nim.
## This module adds inspectAstNodeSafe which requires parseNimRes (I/O boundary).

import compiler/ast
import core/interfaces/ast_inspector
import core/boundary/results_boundary
import core/parser_utils
import core/types/results                # isErr/get on custom Result

# Re-export core types and procs for backward compatibility
export ast_inspector

proc inspectAstNodeSafe*(sourceCode: string; funcName: string = "";
    unsatVars: seq[string] = @[]): AstInspectionResult =
  ## Safe wrapper: parse source then inspect AST. Returns empty result on parse failure.
  ## The enclosing proc is the I/O boundary: parseNimRes may invoke tree-sitter
  ## via a temp file, and downstream inspectAstNodeP is pure func.
  var parseRes: Result[PNode, string]
  parseRes = parseNimRes(sourceCode)
  if parseRes.isErr:
    return AstInspectionResult()
  inspectAstNodeP(parseRes.get(), funcName, unsatVars)

{.pop.}

