import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}
## Analyzer Types — Zero-Cost Distinct Identifier Layer
##
## Replaces string casts with distinct uint32 tokens for type safety
## and zero-allocation performance under ARC/ORC.

import core/hubs/sorter_node_id
# axiomIoBoundary
export sorter_node_id
from core/topology/symbol_interning import NodeId, SymbolId
export NodeId, SymbolId

type
  AnalyzerTokenKind* = enum
    atkVariable, atkInvariant, atkConstraint, atkPredicate

  AnalyzerToken* = object
    kind*: AnalyzerTokenKind
    nodeId*: NodeId
    symId*: SymbolId

{.pop.}
