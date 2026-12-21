import core/trusted/layer_declaration
axiomLayer "presentation"
{.push raises: [].}
## Non-vacuity solver adapter.
##
## Wires the core/gate/gate_to_smt RL-14.10 callback contract to the approved
## prover facade so tools can run the gate non-vacuity check without importing
## the verification solver layer directly.

import core/axiom_pragmas
import core/results
import core/gate/gate_to_smt
import core/ir/ir_types
import verification/solver/provers

func z3QueryViaPool(query: string; timeoutMs: int): Result[string, string]
    {.noSideEffect, gcsafe, raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, TimeEffect, RootEffect].} =
  ## Audited effect boundary (docs/spec/nim_effect_system_quirks.md
  ## cast_noSideEffect): the closure contract is pure, the pool call is I/O.
  ## [SEE: nim_effect_system_quirks.md §cast_noSideEffect]
  var cd, td: string
  {.cast(noSideEffect).}:
    result = z3ExecViaPool(query, timeoutMs,
      canonicalEnvelopeDigest = cd, transportPayloadDigest = td)

func verifyNonVacuityViaPool*(ir: AxiomIRNode): bool
    {.noSideEffect, raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect, TimeEffect].} =
  ## Audited effect boundary: delegates to the injected query closure.
  ## [SEE: nim_effect_system_quirks.md §cast_noSideEffect]
  {.cast(noSideEffect).}:
    result = verifyNonVacuity(ir, z3QueryViaPool)
