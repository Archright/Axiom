import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}

## Aggregate statistics across multiple parse operations.

type
  SyntaxStats* = object
    ## Aggregate statistics across multiple parse operations.
    parseSuccessCount*: uint32
    parseFailCount*: uint32
    avgParseMs*: float64

func totalParses*(s: SyntaxStats): uint32 {.raises: [].} =
  ## Total number of parse operations.
  s.parseSuccessCount + s.parseFailCount

func successRate*(s: SyntaxStats): float64 {.raises: [].} =
  ## Ratio of successful parses (0.0 .. 1.0).
  let total = s.totalParses()
  if total == 0: 0.0
  else: s.parseSuccessCount.float64 / total.float64

{.pop.}
