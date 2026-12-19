import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}

# ---------------------------------------------------------------------------
# Gate enforcement mode and policy enforcement level
# ---------------------------------------------------------------------------
type
  GateMode* = enum
    gmShadow      ## Log violations only; never block.
    gmAdvisory    ## Report violations; allow override.
    gmEnforce     ## Block on violation; no override.
type
  PolicyEnforcement* = enum
    peWarn     ## Emit warnings; never block.
    peError    ## Emit errors; gate may block.
    peHalt     ## Halt the pipeline on violation.

const
  gateModeNames: array[GateMode, string] = ["shadow", "advisory", "enforce"]
  policyEnforcementNames: array[PolicyEnforcement, string] = ["warn", "error", "halt"]

func `$`*(mode: GateMode): string {.inline, raises: [].} =
  gateModeNames[mode]
func parseGateMode*(s: string): GateMode {.raises: [].} =
  ## Parse a string into GateMode. Returns gmShadow on unknown input.
  for mode in GateMode:
    if gateModeNames[mode] == s:
      return mode
  gmShadow

func `$`*(level: PolicyEnforcement): string {.inline, raises: [].} =
  policyEnforcementNames[level]
func parsePolicyEnforcement*(s: string): PolicyEnforcement {.raises: [].} =
  ## Parse a string into PolicyEnforcement. Returns peWarn on unknown input.
  for level in PolicyEnforcement:
    if policyEnforcementNames[level] == s:
      return level
  peWarn
{.pop.}
