import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}
# axiomIoBoundary

## Fixedpoint Types — Pure type definitions for CHC/Fixedpoint engine.
##
## Extracted from fixedpoint_engine.nim to enforce Layer Boundary policy:
## core/ modules may only import pure type modules from verification/.

type
  HornClause* = object
    name*: string
    body*: string      # SMT-LIB2 boolean expression (premise)
    head*: string      # SMT-LIB2 atom (conclusion)

  ChcOutcome* = enum
    coUnknown = 0   # unknown/timeout/budget or no decision (fail-closed default)
    coSafe          # (query error) unsat: safety / partial correctness only
    coUnsafe        # (query error) sat: error reachable
    coInvalid       # solver rejected the script / error response

  FixedpointResult* = object
    outcome*: ChcOutcome  # explicit four-valued result; default coUnknown
    sat*: bool           # derived legacy view: true iff outcome == coUnsafe
    invariant*: string   # Generated inductive invariant (when safe)
    counterexample*: string  # Model / counterexample trace (when violated)
    rawOutput*: string

{.pop.}
