import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}

import std/options
import core/types/verification_tier
import core/types/asi_types
import core/contracts/spec_binding_macro
type
  CertificateStatusBase* = enum
    csbGreen
    csbRed
    csbPending
    csbYellow
    csbNoObligation  ## No semantic obligation — normal proof-pipeline termination (≠ failure, ≠ certified)
    csbStale
    csbVerifiedAxiom
    csbPseudoVerified
    csbZ3Verified       ## Phase 4A: Z3 SMT solver confirmed (unsat) — LEGACY ONLY
    csbZ3Candidate      ## Z3 candidate only — NOT verified, NOT deep-verified, NOT certGreen
    csbLeanVerified     ## Phase 4A: Lean 4 kernel type-checked
    csbDualVerified     ## Phase 4A: Both Z3 + Lean passed (highest confidence)
    csbTypeLevelVerified  ## NEW: type-level encoding fast-path
    csbWellFormed         ## Phase D: function is well-formed (syntax/type checking ok)
    csbSafetyVerified     ## Phase D: safety property verified (no overflow, bounds, etc.)
    csbSoundnessDebt      ## Phase E: proof contains sorry (Soundness Debt)
    csbNotCurrent         ## legacy/older-schema evidence — NOT trusted input (Phase-4/5)

  CertificateStatus* = distinct CertificateStatusBase
func `==`*(a, b: CertificateStatus): bool =
  cast[CertificateStatusBase](a) == cast[CertificateStatusBase](b)
func `$`*(a: CertificateStatus): string =
  let aBase = cast[CertificateStatusBase](a)
  # case-converted: aBase
  if aBase == csbGreen:
    result = "certGreen"
  elif aBase == csbRed:
    result = "certRed"
  elif aBase == csbPending:
    result = "certPending"
  elif aBase == csbYellow:
    result = "certYellow"
  elif aBase == csbNoObligation:
    result = "certNoObligation"
  elif aBase == csbStale:
    result = "certStale"
  elif aBase == csbVerifiedAxiom:
    result = "certVerifiedAxiom"
  elif aBase == csbPseudoVerified:
    result = "certPseudoVerified"
  elif aBase == csbZ3Verified:
    result = "certZ3Verified"
  elif aBase == csbZ3Candidate:
    result = "certZ3Candidate"
  elif aBase == csbLeanVerified:
    result = "certLeanVerified"
  elif aBase == csbDualVerified:
    result = "certDualVerified"
  elif aBase == csbTypeLevelVerified:
    result = "certTypeLevelVerified"
  elif aBase == csbWellFormed:
    result = "certWellFormed"
  elif aBase == csbSafetyVerified:
    result = "certSafetyVerified"
  elif aBase == csbSoundnessDebt:
    result = "certSoundnessDebt"
  elif aBase == csbNotCurrent:
    result = "certNotCurrent"
const
  certGreen* = CertificateStatus(CertificateStatusBase.csbGreen)
  certRed* = CertificateStatus(CertificateStatusBase.csbRed)
  certPending* = CertificateStatus(CertificateStatusBase.csbPending)
  certYellow* = CertificateStatus(CertificateStatusBase.csbYellow)
  certNoObligation* = CertificateStatus(CertificateStatusBase.csbNoObligation)
  certStale* = CertificateStatus(CertificateStatusBase.csbStale)
  ## Active: used in metrics.nim, domain_utils.nim for certificate status classification.
  certVerifiedAxiom* = CertificateStatus(CertificateStatusBase.csbVerifiedAxiom)
  certPseudoVerified* = CertificateStatus(CertificateStatusBase.csbPseudoVerified)
  certZ3Verified* = CertificateStatus(CertificateStatusBase.csbZ3Verified)
  certZ3Candidate* = CertificateStatus(CertificateStatusBase.csbZ3Candidate)
  certLeanVerified* = CertificateStatus(CertificateStatusBase.csbLeanVerified)
  certDualVerified* = CertificateStatus(CertificateStatusBase.csbDualVerified)
  certTypeLevelVerified* = CertificateStatus(CertificateStatusBase.csbTypeLevelVerified)
  certWellFormed* = CertificateStatus(CertificateStatusBase.csbWellFormed)
  certSafetyVerified* = CertificateStatus(CertificateStatusBase.csbSafetyVerified)
  certSoundnessDebt* = CertificateStatus(CertificateStatusBase.csbSoundnessDebt)
  certNotCurrent* = CertificateStatus(CertificateStatusBase.csbNotCurrent)

func parseCertificateStatus*(s: string): CertificateStatus =
  ## Convert string to CertificateStatus enum for backward compatibility
  # case-converted: s
  result = if s == "certGreen": certGreen
  elif s == "certRed": certRed
  elif s == "certZ3Verified": certZ3Verified
  elif s == "certZ3Candidate": certZ3Candidate
  elif s == "certLeanVerified": certLeanVerified
  elif s == "certDualVerified": certDualVerified
  elif s == "certPending": certPending
  elif s == "certYellow": certYellow
  elif s == "certNoObligation": certNoObligation
  elif s == "certStale": certStale
  elif s == "certVerifiedAxiom": certVerifiedAxiom
  elif s == "certPseudoVerified": certPseudoVerified
  elif s == "certTypeLevelVerified": certTypeLevelVerified
  elif s == "certWellFormed": certWellFormed
  elif s == "certSafetyVerified": certSafetyVerified
  elif s == "certSoundnessDebt": certSoundnessDebt
  elif s == "certNotCurrent": certNotCurrent
  else: certRed

# ─── B2: Tier-to-Certificate Status Mapping ────────────────────────────

func tierToCertStatus*(tier: VerificationTier): CertificateStatus =
  ## Map a verification tier to its canonical certificate status.
  ## Z3-only and K-induction are candidate-only, never verified.
  # case-converted: tier
  result = if tier == vtZ3Only:     certZ3Candidate
  elif tier == vtKInduction: certZ3Candidate
  elif tier == vtDual:       certGreen
  elif tier == vtLeanOnly:   certLeanVerified
  elif tier == vtNone:       certNoObligation
  else: certZ3Candidate

func tierToStatusString*(tier: VerificationTier): string =
  $tierToCertStatus(tier)

func isVerifiedCertificateStatus*(s: string): bool =
  ## A certificate status string is verified if it represents a
  ## fully verified result (not a candidate or legacy status).
  let status = parseCertificateStatus(s)
  status in {certGreen, certLeanVerified, certDualVerified, certTypeLevelVerified, certSafetyVerified}

# ─── Phase 1: SolverProvenance (ASi Inflation Fix) ────────────────────────

type
  SoundnessMode* = enum
    smLax
    smSoundnessGuard
    smFullStrict

type
  HydrationConfig* = object
    soundnessMode*: SoundnessMode
    verifyIrHash*: bool

var defaultHydrationConfig* = HydrationConfig(
  soundnessMode: smLax,
  verifyIrHash: false
)

type
  SolverProvenance* = enum
    spZ3SAT        ## Verified by Z3 SAT solver (high confidence)
    spSpacerCHC    ## Verified by Spacer CHC (medium confidence)
    spHeuristic    ## Pre-sieved by heuristic (low confidence)
    spUnknown      ## Missing/unrecognized provenance (lowest confidence — never Z3)
func parseSolverProvenance*(s: string): SolverProvenance =
  ## Parse solver provenance string from certificate JSON.
  ## Unknown/missing values default to `spUnknown` (explicit low-trust).
  ## NEVER to spZ3SAT — silent trust inflation is a Theater violation (WS-P2-B).
  # case-converted: s
  result = if s == "spZ3SAT": spZ3SAT
  elif s == "spSpacerCHC": spSpacerCHC
  elif s == "spHeuristic": spHeuristic
  else: spUnknown

type
  NonNegativeDuration* {.spec("SPEC-T1-DURATION").} = object
    ## Smart type for non-negative duration values (>= 0).
    ## Private field pattern prevents construction bypass.
    val: float

# --- NonNegativeDuration: Safe Factory ---

func initNonNegativeDuration*(raw: float): Option[NonNegativeDuration] =
  ## Safely creates NonNegativeDuration. Returns none if value is negative.
  if raw >= 0.0:
    some(NonNegativeDuration(val: raw))
  else:
    none(NonNegativeDuration)

func defaultDuration*(): NonNegativeDuration =
  ## Module-internal default. Duration of 0.0 for unknown/unset durations.
  NonNegativeDuration(val: 0.0)

func toFloat*(d: NonNegativeDuration): float {.inline.} =
  d.val

func `$`*(d: NonNegativeDuration): string {.inline.} =
  $d.val

func `==`*(a, b: NonNegativeDuration): bool {.inline.} =
  a.val == b.val

func `!=`*(a, b: NonNegativeDuration): bool {.inline.} =
  a.val != b.val

func `<`*(a, b: NonNegativeDuration): bool {.inline.} =
  a.val < b.val

func `<=`*(a, b: NonNegativeDuration): bool {.inline.} =
  a.val <= b.val

func `>`*(a, b: NonNegativeDuration): bool {.inline.} =
  a.val > b.val

func `>=`*(a, b: NonNegativeDuration): bool {.inline.} =
  a.val >= b.val

type
  DeepVerificationCode* = enum
    dvcSuccess
    dvcFileNotFound
    dvcSmtMissing
    dvcZ3NotUnsat
    dvcLeanNotVerified
    dvcFingerprintMismatch
    dvcTamperedStatus
    dvcPbtFailed
    dvcNotInKernelScope   ## Phase 2 WS-A: symbol not in verification_scope.lock kernel_symbols
    dvcNotCurrent         ## Artifact is structurally valid but not current product truth (toolchain/execution-contract lineage mismatch)
type
  FilePath* = distinct string

  FunctionCertificate* = object
    certificatePath*: FilePath
    theoremName*: string
    functionName*: string
    modulePath*: FilePath
    fingerprint*: string
    currentFingerprint*: string
    structuralFingerprint*: string
    currentStructuralFingerprint*: string
    trusted*: bool
    status*: CertificateStatus
    reason*: string
    calls*: seq[string]
    accessedResources*: seq[string]
    mutatedResources*: seq[string]
    imports*: seq[string]
    constraints*: seq[string]
    selfHealingAsserts*: seq[string]
    recoveredDefects*: seq[string]
    retryCount*: int
    winningStrategy*: string
    globalGraphFingerprint*: string
    axiomId*: string              ## Referenced axiom identifier (for certVerifiedAxiom)
    axiomVersion*: string         ## Axiom version at certification time
    axiomHash*: string            ## SHA-256 of axiom definition at certification time
    leanArtifactHash*: string     ## SHA-256 of the .lean proof artifact
    linkageVerified*: bool         ## Whether hash-based linkage has been verified
    informationGain*: ASIRatio      ## Phase 3: entropy-based proof quality score
    verificationTier*: VerificationTier  ## Phase 4A: 2-stage pipeline tier
    irHash*: string

type
  PbtMetrics* = object
    passCount*: int
    failCount*: int
    discarded*: int
    seed*: int64
    durationMs*: NonNegativeDuration

# ─── Smart Constructor: Certificate Status Validation ──────────────

func isValidCertificateStatus*(s: string): bool =
  # case-converted: s
  result = if s in ["certGreen", "certRed", "certPending", "certYellow", "certNoObligation", "certStale", "certVerifiedAxiom", "certPseudoVerified", "certZ3Verified", "certLeanVerified", "certDualVerified", "certTypeLevelVerified", "certWellFormed", "certSafetyVerified", "certSoundnessDebt"]:
    true
  else:
    false

func isValidTransition*(fromSt, toSt: CertificateStatus): bool =
  let fromVal = cast[CertificateStatusBase](fromSt)
  let toVal = cast[CertificateStatusBase](toSt)
  # case-converted: fromVal
  result = if fromVal == csbPending:
    toVal in {csbWellFormed, csbRed, csbYellow, csbStale}
  elif fromVal == csbWellFormed:
    toVal in {csbSafetyVerified, csbRed, csbYellow, csbStale}
  elif fromVal == csbSafetyVerified:
    toVal in {csbGreen, csbRed, csbYellow, csbStale}
  elif fromVal == csbNotCurrent:
    toVal in {csbStale}   # legacy evidence is terminal; only staled
  elif fromVal == csbGreen:
    toVal in {csbStale, csbSoundnessDebt, csbYellow, csbNotCurrent}
  elif fromVal == csbYellow:
    toVal in {csbPending, csbStale, csbRed, csbGreen}
  elif fromVal == csbNoObligation:
    toVal in {csbPending, csbStale, csbRed, csbYellow}
  elif fromVal == csbStale:
    toVal in {csbPending, csbRed}
  elif fromVal == csbRed:
    toVal in {csbPending, csbStale}
  elif fromVal == csbZ3Verified:
    toVal in {csbLeanVerified, csbDualVerified, csbRed, csbStale}
  elif fromVal == csbZ3Candidate:
    toVal in {csbRed, csbStale}  # terminal candidate — never promotes to verified
  elif fromVal == csbLeanVerified:
    toVal in {csbStale, csbSoundnessDebt}
  elif fromVal == csbDualVerified:
    toVal in {csbStale, csbSoundnessDebt, csbGreen}
  elif fromVal == csbTypeLevelVerified:
    toVal in {csbGreen, csbStale}
  elif fromVal in {csbVerifiedAxiom, csbPseudoVerified}:
    toVal in {csbStale}
  else:
    toVal in {csbPending, csbRed}

func transitionStatus*(cert: var FunctionCertificate; newStatus: CertificateStatus): bool =
  if isValidTransition(cert.status, newStatus):
    cert.status = newStatus
    true
  else:
    false

func isValidCertificate*(cert: FunctionCertificate): bool =
  cert.modulePath.string.len > 0 and cert.functionName.len > 0

func newCertificate*(
  status: CertificateStatus;
  modulePath: FilePath;
  functionName: string;
  certificatePath: FilePath;
): Option[FunctionCertificate] =
  if not isValidCertificateStatus($status):
    return none(FunctionCertificate)
  if modulePath.string.len == 0 or functionName.len == 0:
    return none(FunctionCertificate)
  some(FunctionCertificate(
    certificatePath: certificatePath,
    modulePath: modulePath,
    functionName: functionName,
    status: status,
    fingerprint: "",
    currentFingerprint: "",
    structuralFingerprint: "",
    currentStructuralFingerprint: "",
    trusted: false,
    reason: "",
    verificationTier: vtNone
  ))

{.pop.}
