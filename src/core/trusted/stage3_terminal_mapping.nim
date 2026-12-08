import core/trusted/layer_declaration
axiomLayer "trusted"
{.push raises: [].}

## Pure Stage 3 terminal mapping for the property-directed reduction schema.
##
## The normative table is docs/spec/stage3_decomposer_expansion_contract.md
## section 4, and the readiness prerequisite is section 5 item 5. The mapping
## is fixed before runner implementation and performs no IO. It never converts
## an INFEASIBLE or no-verdict event into PASS or FAIL, never upgrades a child
## result to a parent outcome, never authorizes an automatic retry, never opens
## Phase F, and never describes a modular result as an end-to-end proof.

type
  Stage3ContractRow* = enum
    scrOriginalDeterministicExhaustion
    scrRuntimeResourceExhaustion
    scrHostOperationalFailure
    scrChildPass
    scrChildFail
    scrChildUnknown
    scrChildInfeasible
    scrChildEvidenceUnusable
    scrCasConflict
    scrCompositionUnresolved
    scrComposedVerified
    scrComposedRefuted

  Stage3EventKind* = enum
    sekOriginalDeterministicExhaustion
    sekOutOfMemory
    sekTimeout
    sekSolverFailure
    sekHostMemory
    sekWallClock
    sekScheduler
    sekOsFreeze
    sekChildPass
    sekChildFail
    sekChildUnknown
    sekChildInfeasible
    sekChildInvalid
    sekChildBlocked
    sekChildUnsupported
    sekCasSameKeyDifferentContent
    sekCompositionUnresolved
    sekComposedVerified
    sekComposedRefuted

  Stage3Outcome* = enum
    soInfeasibleNoVerdict
    soNoVerdict
    soOperationalFailure
    soChildPassOnly
    soChildFailOnly
    soDiscardAndReExecute
    soModularVerified
    soModularRefuted

  Stage3ClaimScope* = enum
    scsNone
    scsChildOnly
    scsModularOnly

  Stage3Event* = object
    kind*: Stage3EventKind
    witnessCoverage*: bool

  Stage3Mapping* = object
    event*: Stage3EventKind
    row*: Stage3ContractRow
    outcome*: Stage3Outcome
    claimScope*: Stage3ClaimScope
    semanticTrigger*: bool
    retryAuthorized*: bool
    envelopeGrowthAuthorized*: bool
    decompositionAuthorized*: bool
    parentOutcomeUpgrade*: bool
    statusConversion*: bool
    endToEndProof*: bool
    phaseFOpen*: bool
    discardAndReExecute*: bool

  Stage3MappingProfile = object
    row: Stage3ContractRow
    outcome: Stage3Outcome
    claimScope: Stage3ClaimScope
    semanticTrigger: bool
    discardAndReExecute: bool

const stage3MappingTable: array[Stage3EventKind, Stage3MappingProfile] = [
  Stage3MappingProfile(
    row: scrOriginalDeterministicExhaustion,
    outcome: soInfeasibleNoVerdict,
    claimScope: scsNone,
    semanticTrigger: true,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrRuntimeResourceExhaustion,
    outcome: soNoVerdict,
    claimScope: scsNone,
    semanticTrigger: true,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrRuntimeResourceExhaustion,
    outcome: soNoVerdict,
    claimScope: scsNone,
    semanticTrigger: true,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrRuntimeResourceExhaustion,
    outcome: soNoVerdict,
    claimScope: scsNone,
    semanticTrigger: true,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrHostOperationalFailure,
    outcome: soOperationalFailure,
    claimScope: scsNone,
    semanticTrigger: false,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrHostOperationalFailure,
    outcome: soOperationalFailure,
    claimScope: scsNone,
    semanticTrigger: false,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrHostOperationalFailure,
    outcome: soOperationalFailure,
    claimScope: scsNone,
    semanticTrigger: false,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrHostOperationalFailure,
    outcome: soOperationalFailure,
    claimScope: scsNone,
    semanticTrigger: false,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrChildPass,
    outcome: soChildPassOnly,
    claimScope: scsChildOnly,
    semanticTrigger: true,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrChildFail,
    outcome: soChildFailOnly,
    claimScope: scsChildOnly,
    semanticTrigger: true,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrChildUnknown,
    outcome: soNoVerdict,
    claimScope: scsNone,
    semanticTrigger: true,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrChildInfeasible,
    outcome: soNoVerdict,
    claimScope: scsNone,
    semanticTrigger: true,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrChildEvidenceUnusable,
    outcome: soNoVerdict,
    claimScope: scsNone,
    semanticTrigger: true,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrChildEvidenceUnusable,
    outcome: soNoVerdict,
    claimScope: scsNone,
    semanticTrigger: true,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrChildEvidenceUnusable,
    outcome: soNoVerdict,
    claimScope: scsNone,
    semanticTrigger: true,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrCasConflict,
    outcome: soDiscardAndReExecute,
    claimScope: scsNone,
    semanticTrigger: false,
    discardAndReExecute: true),
  Stage3MappingProfile(
    row: scrCompositionUnresolved,
    outcome: soNoVerdict,
    claimScope: scsNone,
    semanticTrigger: true,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrComposedVerified,
    outcome: soModularVerified,
    claimScope: scsModularOnly,
    semanticTrigger: true,
    discardAndReExecute: false),
  Stage3MappingProfile(
    row: scrComposedRefuted,
    outcome: soModularRefuted,
    claimScope: scsModularOnly,
    semanticTrigger: true,
    discardAndReExecute: false)]

func stage3ContractRow*(kind: Stage3EventKind): Stage3ContractRow {.raises: [].} =
  ## Return the fixed section 4 contract row for one event kind.
  stage3MappingTable[kind].row

func mapStage3Event*(event: Stage3Event): Stage3Mapping {.raises: [].} =
  ## Map one fixed section 4 event to its Stage 3 outcome and claim scope.
  let profile = stage3MappingTable[event.kind]
  var outcome = profile.outcome
  var claimScope = profile.claimScope
  if event.kind == sekComposedRefuted and not event.witnessCoverage:
    outcome = soNoVerdict
    claimScope = scsNone
  Stage3Mapping(
    event: event.kind,
    row: profile.row,
    outcome: outcome,
    claimScope: claimScope,
    semanticTrigger: profile.semanticTrigger,
    retryAuthorized: false,
    envelopeGrowthAuthorized: false,
    decompositionAuthorized: false,
    parentOutcomeUpgrade: false,
    statusConversion: false,
    endToEndProof: false,
    phaseFOpen: false,
    discardAndReExecute: profile.discardAndReExecute)

func stage3InvariantsHold*(mapping: Stage3Mapping): bool {.raises: [].} =
  ## Check the fixed Stage 3 invariants on one mapping result.
  let globallyClosed =
    not mapping.retryAuthorized and
    not mapping.envelopeGrowthAuthorized and
    not mapping.decompositionAuthorized and
    not mapping.parentOutcomeUpgrade and
    not mapping.statusConversion and
    not mapping.endToEndProof and
    not mapping.phaseFOpen
  let noVerdictOutcome =
    mapping.outcome in {soInfeasibleNoVerdict, soNoVerdict}
  let operationalOutcome = mapping.outcome == soOperationalFailure
  let childOutcome =
    mapping.outcome in {soChildPassOnly, soChildFailOnly}
  let discardOutcome = mapping.outcome == soDiscardAndReExecute
  let modularOutcome =
    mapping.outcome in {soModularVerified, soModularRefuted}
  globallyClosed and
    ((noVerdictOutcome and mapping.claimScope == scsNone and
        not mapping.discardAndReExecute) or
     (operationalOutcome and mapping.claimScope == scsNone and
        not mapping.semanticTrigger and not mapping.discardAndReExecute) or
     (childOutcome and mapping.claimScope == scsChildOnly and
        not mapping.discardAndReExecute) or
     (discardOutcome and mapping.claimScope == scsNone and
        mapping.discardAndReExecute) or
     (modularOutcome and mapping.claimScope == scsModularOnly and
        not mapping.discardAndReExecute))

{.pop.}