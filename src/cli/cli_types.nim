import core/trusted/layer_declaration
axiomLayer "presentation"
{.push raises: [CatchableError].}
# axiomIoBoundary

type
  AxCommandCliResult* = object
    outputJson*: string
    logLines*: seq[string]
    exitCode*: int
    emitJson*: bool

  AxViewBinding* = object
    name*: string
    hexValue*: string

  AxViewEvidence* = object
    symbol*: string
    violatedSpec*: string
    bindings*: seq[AxViewBinding]

  AxTraceStep* = object
    depth*: int
    marker*: char
    label*: string
    delta*: string

  VerifyWorkflowCliResult* = object
    outputJson*: string
    logLines*: seq[string]
    exitCode*: int

  VerifyTopologyCliResult* = object
    outputJson*: string
    logLines*: seq[string]
    exitCode*: int

  AuditProofBinaryCliResult* = object
    outputJson*: string
    exitCode*: int

  CliActionKind* = enum
    cliInitializeOutputEncoding,
    cliDispatchCommand,
    cliRunAxiomEngine,
    cliPrintUsage,
    cliWriteStderrLine,
    cliQuit

  CliCommandKind* = enum
    cliCommandReport,
    cliCommandTopology,
    cliCommandScaffold,
    cliCommandGate,
    cliCommandLint,
    cliCommandCert,
    cliCommandShadow,
    cliCommandConfig,
    cliCommandVersion,
    cliCommandIo,
    cliCommandDag,
    cliCommandCache,
    cliCommandCheck,
    cliCommandShape,
    cliCommandGit,
    cliCommandScope,
    cliCommandRelease,
    cliCommandObservability,
    cliCommandCheckSpec,
    cliCommandBaseline,
    cliCommandInvariants,
    cliCommandVkd,
    cliCommandVerify,
    cliCommandStatus,
    cliCommandMerge,
    cliCommandAdmission,
    cliCommandLanding,
    cliCommandEvidence,
    cliCommandCapability,
 
  AxSubcommandKind* = enum
    axSubcommandProve,
    axSubcommandReport,
    axSubcommandHelp,
    axSubcommandTopology,
    axSubcommandScaffold,
    axSubcommandGate,
    axSubcommandLint,
    axSubcommandCert,
    axSubcommandShadow,
    axSubcommandConfig,
    axSubcommandVersion,
    axSubcommandIo,
    axSubcommandDag,
    axSubcommandCache,
    axSubcommandCheck,
    axSubcommandShape,
    axSubcommandGit,
    axSubcommandScope,
    axSubcommandRelease,
    axSubcommandObservability,
    axSubcommandCheckSpec,
    axSubcommandBaseline,
    axSubcommandInvariants,
    axSubcommandVkd,
    axSubcommandVerify,
    axSubcommandStatus,
    axSubcommandMerge,
    axSubcommandAdmission,
    axSubcommandLanding,
    axSubcommandEvidence,
    axSubcommandCapability,
 
  CommandContext* = object
    axiomRoot*: string
    gitHash*: string
    buildTimestamp*: string
    subcommand*: string
    dryRun*: bool
    logPath*: string

  CliAction* = object
    kind*: CliActionKind
    commandKind*: CliCommandKind
    args*: seq[string]
    message*: string
    exitCode*: int
    commandContext*: CommandContext
    helpUsageLines*: seq[string]
      ## Command-scoped usage rows for cliPrintUsage. Empty means the
      ## top-level table (the whole product surface); a non-empty value is the
      ## help-flag path of ONE subcommand, so ``ax prove --help`` documents
      ## ``prove`` instead of dumping every sibling's row.

  AxProofStatus* = enum
    axProofVerified,
    axProofCounterExampleFound,
    axProofTimedOut,
    axProofUnverifiable,
    axProofUnattempted,
    axProofVacuousContradiction,
    axProofBlocked,
    axProofUnknown
## CLI Surface ADT Types
## These enums define mutually exclusive flag regions for the parser.
## See src/cli/cli_surface_generated.nim for the generated parser procs.

## Flag Object Definitions
## Each object is processed by generateCliSurface at compile time to produce:
##   parseXxxFlags*(args: seq[string]): Result[T, string]
##   validateXxxFlags*(flags: T): Result[void, string]
##   xxxHelp*(): string

type
  # CLI Flag Identity — compile-time enum for type safety
  # If a flag is deleted from this enum, all references become compile errors
  AxProveFlag* = enum
    apLimit = "--limit"
    apLegacyUap = "--legacy-uap"
    apWorkers = "--workers"
    apSmtTimeout = "--smt-timeout"
    apUpdateLock = "--update-lock"
    apTarget = "--target"
    apProject = "--project"
    apPlan = "--plan"
    apProposals = "--proposals"
    apSubject = "--subject"
    apSpec = "--spec"
    apWitness = "--witness"
    apFresh = "--fresh"
    apRunId = "--run-id"
    apRunAttempt = "--run-attempt"
    apBackend = "--backend"
    apFeatures = "--features"
    apCapsuleOut = "--capsule-out"
    apSubjectBinding = "--subject-binding"

  AxProveFlags* = object
    ## ax prove — scan the subject source, prove frontier targets in waves
    limit*: int = 0                    ## --limit N — batch size cap
    legacyUap*: bool = false           ## --legacy-uap — use legacy UAP path
    workers*: int = 0                  ## --workers N — parallel worker count (0=env/default)
    smtTimeout*: int = 0               ## --smt-timeout N — SMT solver timeout cap in ms (0=default)
    updateLock*: bool = false          ## --update-lock — write data/universe_merkle.lock to disk (canonical runs only)
    target*: string = ""               ## --target <symbol> — verify specific symbol only
    project*: string = ""              ## --project <dir> — explicit subject root (fail-closed w/o AXIOM_STATE_DIR)
    plan*: string = ""                 ## --plan <path> — consume an ExecutionPlan JSON (fail-closed: parse error or tampered plan rejects)
    backend*: string = ""             ## --backend <charon|kani> — explicit Rust backend; empty = default Charon lane
    features*: string = ""            ## --features <csv> — cargo features for the explicit Kani backend only
    proposals*: string = ""           ## --proposals <path> — BYO-Agent propositions intake JSON (fail-closed: schema/reason exit 3)
    subject*: string = ""             ## --subject <owner/repo>@<commit> - pinned subject claim cross-checked against the formal artifact and workflow subject authority
    spec*: string = ""                ## --spec <path> - formal claim artifact (proposals v2 document); requires --subject and is an alternative to --proposals
    witness*: bool = false            ## --witness - require the witness-bearing result: claim replayWitness record, or the evidence capsule for lane-form propositions
    capsuleOut*: string = ""          ## --capsule-out <dir> - opt-in portable evidence capsule emission (fresh replay pair + claim-v1 cert)
    fresh*: bool = false               ## --fresh — no prior verification result may satisfy a unit: vault verified-set hydration, vault spec priming, certificate hydration and the summary cache are all bypassed; every frontier candidate is executed in this invocation
    runId*: string = ""
    runAttempt*: string = ""
    subjectBinding*: string = ""       ## --subject-binding <static|execution-bound> - explicit opt-in subject binding mode (execution-bound measures --project checkout; requires --proposals)

  AxReportFlag* = enum
    arJson = "--json"
    arCiResult = "--ci-result"
    arSubjectRoot = "--subject-root"

  AxReportFlags* = object
    ## ax report — Generate VKD and integrity reports
    json*: bool = false                ## --json
    ciResult*: bool = false            ## --ci-result — canonical external-subject CI result JSON (axiom.ci-result.v1)
    subjectRoot*: string = ""          ## --subject-root <dir> — subject checkout root for --ci-result current-identity re-measurement

  AxVkdSyncFlag* = enum
    avsSync = "sync"

  AxVkdSyncFlags* = object
    ## ax vkd — composite VKD lifecycle commands
    vkdSync*: bool = false             ## sync — prove (limit 25, update lock) → safe orphan cleanup → baseline update
    sync*: bool = false                ## sync subcommand marker
{.pop.}
# E2E exercise note (2026-09-12): non-trust-surface, exercises full production landing path.
