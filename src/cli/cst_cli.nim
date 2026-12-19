import core/trusted/layer_declaration
axiomLayer "presentation"
{.push raises: [CatchableError].}
# axiomIoBoundary

## Retired `ax cst` CLI (tree-sitter CST operations).
##
## The command, help row, parser branch and dispatch action were retired. This
## module stays as an import-preserving stub for the trusted-checker closure;
## no CLI action reaches it. The CST schema and its live data consumers are
## unaffected.

{.pop.}
