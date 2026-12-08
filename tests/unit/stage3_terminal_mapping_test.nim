import std/unittest
import core/trusted/stage3_terminal_mapping

const
  expectedRows: array[Stage3EventKind, Stage3ContractRow] = [
    scrOriginalDeterministicExhaustion,
    scrRuntimeResourceExhaustion,
    scrRuntimeResourceExhaustion,
    scrRuntimeResourceExhaustion,
    scrHostOperationalFailure,
    scrHostOperationalFailure,
    scrHostOperationalFailure,
    scrHostOperationalFailure,
    scrChildPass,
    scrChildFail,
    scrChildUnknown,
    scrChildInfeasible,
    scrChildEvidenceUnusable,
    scrChildEvidenceUnusable,
    scrChildEvidenceUnusable,
    scrCasConflict,
    scrCompositionUnresolved,
    scrComposedVerified,
    scrComposedRefuted]

  expectedOutcomes: array[Stage3EventKind, Stage3Outcome] = [
    soInfeasibleNoVerdict,
    soNoVerdict,
    soNoVerdict,
    soNoVerdict,
    soOperationalFailure,
    soOperationalFailure,
    soOperationalFailure,
    soOperationalFailure,
    soChildPassOnly,
    soChildFailOnly,
    soNoVerdict,
    soNoVerdict,
    soNoVerdict,
    soNoVerdict,
    soNoVerdict,
    soDiscardAndReExecute,
    soNoVerdict,
    soModularVerified,
    soModularRefuted]

  expectedScopes: array[Stage3EventKind, Stage3ClaimScope] = [
    scsNone,
    scsNone,
    scsNone,
    scsNone,
    scsNone,
    scsNone,
    scsNone,
    scsNone,
    scsChildOnly,
    scsChildOnly,
    scsNone,
    scsNone,
    scsNone,
    scsNone,
    scsNone,
    scsNone,
    scsNone,
    scsModularOnly,
    scsModularOnly]

  expectedSemantic: array[Stage3EventKind, bool] = [
    true,
    true,
    true,
    true,
    false,
    false,
    false,
    false,
    true,
    true,
    true,
    true,
    true,
    true,
    true,
    false,
    true,
    true,
    true]

func event(kind: Stage3EventKind; witnessCoverage = true): Stage3Event =
  Stage3Event(kind: kind, witnessCoverage: witnessCoverage)

suite "stage3 terminal mapping - section 4 rows":
  test "every event maps to its fixed contract row":
    for kind in Stage3EventKind:
      check mapStage3Event(event(kind)).row == expectedRows[kind]

  test "every section 4 row has at least one event":
    var rows: set[Stage3ContractRow] = {}
    for kind in Stage3EventKind:
      rows.incl(mapStage3Event(event(kind)).row)
    check rows == {low(Stage3ContractRow)..high(Stage3ContractRow)}

  test "original deterministic exhaustion is infeasible with no verdict":
    let mapping = mapStage3Event(event(sekOriginalDeterministicExhaustion))
    check mapping.outcome == soInfeasibleNoVerdict
    check mapping.claimScope == scsNone
    check mapping.endToEndProof == false

  test "out of memory timeout and solver failure never produce a verdict":
    for kind in [sekOutOfMemory, sekTimeout, sekSolverFailure]:
      let mapping = mapStage3Event(event(kind))
      check mapping.outcome == soNoVerdict
      check mapping.claimScope == scsNone

  test "host observations are operational failures and not semantic triggers":
    for kind in [sekHostMemory, sekWallClock, sekScheduler, sekOsFreeze]:
      let mapping = mapStage3Event(event(kind))
      check mapping.outcome == soOperationalFailure
      check mapping.semanticTrigger == false
      check mapping.retryAuthorized == false
      check mapping.envelopeGrowthAuthorized == false
      check mapping.decompositionAuthorized == false
      check mapping.claimScope == scsNone

suite "stage3 terminal mapping - child outcomes":
  test "child pass remains child only":
    let mapping = mapStage3Event(event(sekChildPass))
    check mapping.outcome == soChildPassOnly
    check mapping.claimScope == scsChildOnly
    check mapping.parentOutcomeUpgrade == false
    check mapping.outcome != soModularVerified

  test "child fail remains child only":
    let mapping = mapStage3Event(event(sekChildFail))
    check mapping.outcome == soChildFailOnly
    check mapping.claimScope == scsChildOnly
    check mapping.parentOutcomeUpgrade == false
    check mapping.outcome != soModularRefuted

  test "child unknown is parent no verdict":
    let mapping = mapStage3Event(event(sekChildUnknown))
    check mapping.outcome == soNoVerdict
    check mapping.claimScope == scsNone

  test "child infeasible is parent no verdict":
    let mapping = mapStage3Event(event(sekChildInfeasible))
    check mapping.outcome == soNoVerdict
    check mapping.claimScope == scsNone

  test "invalid blocked and unsupported children are parent no verdict":
    for kind in [sekChildInvalid, sekChildBlocked, sekChildUnsupported]:
      let mapping = mapStage3Event(event(kind))
      check mapping.outcome == soNoVerdict
      check mapping.claimScope == scsNone

suite "stage3 terminal mapping - CAS and composition":
  test "same key different content conflict discards and re-executes":
    let mapping = mapStage3Event(event(sekCasSameKeyDifferentContent))
    check mapping.outcome == soDiscardAndReExecute
    check mapping.discardAndReExecute == true
    check mapping.claimScope == scsNone
    check mapping.retryAuthorized == false
    check mapping.semanticTrigger == false

  test "unresolved composition is parent no verdict":
    let mapping = mapStage3Event(event(sekCompositionUnresolved))
    check mapping.outcome == soNoVerdict
    check mapping.claimScope == scsNone

  test "composed verified is modular only and never end to end proof":
    let mapping = mapStage3Event(event(sekComposedVerified))
    check mapping.outcome == soModularVerified
    check mapping.claimScope == scsModularOnly
    check mapping.endToEndProof == false

  test "composed refuted is modular only with witness coverage":
    let withWitness =
      mapStage3Event(event(sekComposedRefuted, witnessCoverage = true))
    check withWitness.outcome == soModularRefuted
    check withWitness.claimScope == scsModularOnly
    check withWitness.endToEndProof == false
    check stage3InvariantsHold(withWitness)

    let withoutWitness =
      mapStage3Event(event(sekComposedRefuted, witnessCoverage = false))
    check withoutWitness.outcome == soNoVerdict
    check withoutWitness.claimScope == scsNone
    check withoutWitness.endToEndProof == false
    check stage3InvariantsHold(withoutWitness)

suite "stage3 terminal mapping - determinism and invariants":
  test "every event maps deterministically":
    for kind in Stage3EventKind:
      let first = mapStage3Event(event(kind))
      let second = mapStage3Event(event(kind))
      check first == second
      check first.outcome == expectedOutcomes[kind]
      check first.claimScope == expectedScopes[kind]
      check first.semanticTrigger == expectedSemantic[kind]
      check stage3InvariantsHold(first)

  test "no event authorizes retry conversion or Phase F":
    for kind in Stage3EventKind:
      let mapping = mapStage3Event(event(kind))
      check mapping.retryAuthorized == false
      check mapping.envelopeGrowthAuthorized == false
      check mapping.decompositionAuthorized == false
      check mapping.parentOutcomeUpgrade == false
      check mapping.statusConversion == false
      check mapping.endToEndProof == false
      check mapping.phaseFOpen == false

  test "the invariant checker rejects a hand-constructed violating mapping":
    var mapping = mapStage3Event(event(sekChildPass))
    check stage3InvariantsHold(mapping)
    mapping.parentOutcomeUpgrade = true
    check stage3InvariantsHold(mapping) == false

    mapping = mapStage3Event(event(sekComposedVerified))
    check stage3InvariantsHold(mapping)
    mapping.claimScope = scsNone
    check stage3InvariantsHold(mapping) == false