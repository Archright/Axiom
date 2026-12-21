import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}
## ProofCertificate ADT — Unified proof lifecycle record.
##
## Replaces fragmented IrPipelineResult / bool / string handling with a
## single value type that captures the full verification provenance,
## solver method, metrics, and outcome for every proof obligation.
##
## Design:
##   Pure value types only — no I/O, no refs, no exceptions.
##   Naming avoids collision with core/types/certificate_types.nim
##   (which uses CertificateStatus for on-disk certificates).
##
## Relationships:
##   IrPipelineResult  →  ProofCertificate  (via toProofCertificate)
##   FfiSolverResult    →  SolverMetrics     (via ffiResultToMetrics)
##   ProofCertificate   →  CertificateBatch  (via ProofAggregator)

import core/types/proof_status
export proof_status
import core/types/certificate_types
import verification/obligation/obligation_ir

# ---------------------------------------------------------------------------
# SolverMethod — Which verification backend produced the result
# ---------------------------------------------------------------------------

type
  SolverMethod* = enum
    smFFI               ## Z3 C API direct call (z3_solver_wrapper.solveViaFFI)
    smCLI               ## Z3 subprocess via persistent pool (z3_pool.z3ExecPersistent)
    smLean              ## Lean 4 kernel type-checking
    smTypeLevel         ## Type-level encoding fast-path (trivial_lean_router)
    smSpacer            ## Spacer CHC bypass (spacer_chc_router)
    smTrivial           ## Trivial proof (pre-sieve / type-directed)
    smNone              ## No solver invoked (error / skip)

# ---------------------------------------------------------------------------
# SolverMetrics — Granular solver telemetry
# ---------------------------------------------------------------------------

  SolverMetrics* = object
    wallTimeMs*: float        ## Wall-clock time for this proof obligation
    cpuTimeMs*: float         ## CPU time (if available from solver)
    solverConflicts*: uint64  ## Z3 conflicts counter
    solverDecisions*: uint64  ## Z3 decisions counter
    solverPropagations*: uint64  ## Z3 propagations counter
    memoryPeakBytes*: int64   ## Peak memory usage (if available)

# ---------------------------------------------------------------------------
# ProofCertificate — The core ADT
# ---------------------------------------------------------------------------

  ProofCertificate* = object
    functionName*: string         ## Verified function name
    sourceFile*: string           ## Source file path (module path)
    status*: ProofStatus          ## Proof outcome
    solverMethod*: SolverMethod   ## Which backend produced the result
    metrics*: SolverMetrics       ## Solver telemetry
    smtScript*: string            ## SMT-LIB2 script (if Z3 was invoked)
    leanSource*: string           ## Lean 4 source (if Lean was invoked)
    irHash*: string               ## SHA-256 hash of the IR (CAS key)
    provenance*: string           ## Human-readable provenance trace
    counterExample*: seq[string]  ## Counter-example bindings (if psFail)
    error*: string                ## Error message (if psError)
    crossValidated*: bool         ## Whether IR→SMT/Lean structural check passed
    pbtMetrics*: PbtMetrics       ## PBT/empirical verification metrics
    obligationVerdict*: ObligationGenerationResultKind  ## P5: obligation generator verdict for cert JSON

# ---------------------------------------------------------------------------
# CertificateBatch — Aggregate results for a verification run
# ---------------------------------------------------------------------------

  CertificateBatch* = object
    certificates*: seq[ProofCertificate]
    totalWallTimeMs*: float
    passCount*: int
    failCount*: int
    timeoutCount*: int
    skipCount*: int
    errorCount*: int

func isTrusted*(cert: ProofCertificate): bool =
  ## Derived state: certificate is actually verified
  cert.status == psPass and
  cert.irHash.len > 0

# ---------------------------------------------------------------------------
# Pure functions — no side effects
# ---------------------------------------------------------------------------

func statusToExitCode*(s: ProofStatus): int {.inline.} =
  # case-converted: s
  result = if s in {psPass, psNoObligation}: 0
  elif s == psFail:            1
  elif s == psTimeout:         2
  elif s == psSkip:            0
  elif s == psError:           3
  elif s == psVacuousTrivial:  0
  else: 1

func statusToDisplayChar*(s: ProofStatus): string {.inline.} =
  # case-converted: s
  result = if s == psPass:            "P"
  elif s == psFail:            "F"
  elif s == psTimeout:         "T"
  elif s == psSkip:            "S"
  elif s == psError:           "E"
  elif s == psVacuousTrivial:  "V"
  elif s == psVacuousCounter:  "X"
  else: "N"

func methodDisplayName*(m: SolverMethod): string {.inline.} =
  ## Human-readable solver method name.
  # case-converted: m
  result = if m == smFFI:         "Z3-FFI"
  elif m == smCLI:         "Z3-CLI"
  elif m == smLean:        "Lean"
  elif m == smTypeLevel:   "TypeLevel"
  elif m == smSpacer:      "Spacer"
  elif m == smTrivial:     "Trivial"
  else: "None"

func formatCertificate*(cert: ProofCertificate): string =
  let statusStr =
    if cert.status == psPass: "\u{2705} PASS"
    elif cert.status == psFail: "[FAIL] FAIL"
    elif cert.status == psTimeout: "\u{23F0} TIMEOUT"
    elif cert.status == psSkip: "\u{23ED}\u{FE0F}  SKIP"
    elif cert.status == psError: "[WARN]  ERROR"
    elif cert.status == psVacuousTrivial: "\u{1F532} VACUOUS"
    elif cert.status == psVacuousCounter: "\u{1F532} VACUOUS-C"
    else: "\u{1F532} NO-OB"

  result = cert.functionName
  result &= " [" & methodDisplayName(cert.solverMethod) & "] "
  result &= statusStr
  if cert.metrics.wallTimeMs > 0:
    result &= " (" & $cert.metrics.wallTimeMs.int & "ms)"
  if cert.error.len > 0:
    result &= " err=" & cert.error

func formatSummary*(batch: CertificateBatch): string =
  ## Multi-line batch summary for CLI output.
  result = "── Proof Summary ──\n"
  result &= "  Total: " & $batch.certificates.len & "\n"
  result &= "  Pass:  " & $batch.passCount & "\n"
  result &= "  Fail:  " & $batch.failCount & "\n"
  result &= "  TO:    " & $batch.timeoutCount & "\n"
  result &= "  Skip:  " & $batch.skipCount & "\n"
  result &= "  Error: " & $batch.errorCount & "\n"
  result &= "  Time:  " & $batch.totalWallTimeMs.int & "ms"

{.pop.}
