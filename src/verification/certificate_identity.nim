import core/trusted/layer_declaration
import core/axiom_pragmas
axiomLayer "infrastructure"
{.push raises: [].}

import std/json
import std/options
import core/trusted/fingerprint_generator
import verification/obligation/identity
export identity.WorkUnitIdentity, identity.isCanonicalSha256Hex

## v3 certificate identity — single source of truth shared by writer and verifier
## (START-D). Both construct a V3IdentityState — the writer from authoritative
## in-memory evidence, the verifier from a deep-verify-validated certificate JSON
## — and project it through the SAME canonical function. Because the field set and
## order live in exactly one place, the two sides cannot drift apart (e.g. a future
## "12 vs 13 field" mismatch is structurally impossible).

type V3IdentityState* = object
  schemaVersion*: string
  modulePath*: string
  functionName*: string
  sourceHash*: string
  irHash*: string
  leanProposition*: string
  solverStatus*: string
  status*: string
  winningStrategy*: string
  inputHash*: string
  solverInputDigest*: string
  solverResultDigest*: string
  ## S2 rev.4: canonical evidence identity binding. Empty on non-evidence paths
  ## (behavior-preserving); bound when a CanonicalLeanEvidence backs the cert.
  evidenceId*: string = ""
  ## Phase 1B strict completeness contract (cert/claim identity extension).
  ## These three fields participate in the identity ONLY when
  ## `completenessContract == "strict-v1"`: strict-contract certificates carry a
  ## 16-field identity, every legacy certificate keeps its 13-field identity and
  ## its stored identityDigest stays valid. `compV3Identity` branches on the
  ## marker, so stripping the marker from a strict cert (or adding it to a
  ## legacy cert) breaks the identity recompute — fail-closed both ways.
  completenessContract*: string = ""
  completenessEvidenceKey*: string = ""
  completenessBindingDigest*: string = ""
  ## Phase 1b work-unit reuse identity (cert/claim identity extension).
  ## These fields participate in the identity ONLY when `reuseContract ==
  ## "workunit-v1"`: a reuse-bound certificate carries the full signed
  ## WorkUnitIdentity (four CAS inputs + composed fingerprint), every legacy or
  ## strict-only certificate keeps its existing identity and stored
  ## identityDigest. `compV3Identity` branches on the marker, so stripping or
  ## adding it breaks the identity recompute — fail-closed both ways.
  reuseContract*: string = ""
  sourceClosureDigest*: string = ""
  toolchainDigest*: string = ""
  contractDigest*: string = ""
  workUnitExecutionConfigDigest*: string = ""
  workUnitFingerprint*: string = ""

const canonicalV3FieldKeys*: array[13, string] = [
  "schemaVersion", "modulePath", "functionName", "sourceHash", "irHash",
  "leanProposition", "solverStatus", "status", "winningStrategy",
  "inputHash", "solverInputDigest", "solverResultDigest", "evidenceId"
]

const CompletenessContractStrictV1* = "strict-v1"
const WorkUnitReuseContractV1* = "workunit-v1"

func compV3Identity*(state: V3IdentityState): string =
  ## Canonical v3 identity projection (order-sensitive, joined with "\n" → SHA-256).
  ## THE single identity formula for v3 certificates — writer and verifier both
  ## route through this so the identity semantics are structurally unified.
  ## Phase 1B: strict-contract certs (completenessContract == "strict-v1")
  ## extend the projection with the completeness binding anchor fields; every
  ## other state projects the original 13 fields unchanged.
  var fields = @[
    state.schemaVersion, state.modulePath, state.functionName, state.sourceHash,
    state.irHash, state.leanProposition, state.solverStatus, state.status,
    state.winningStrategy, state.inputHash, state.solverInputDigest,
    state.solverResultDigest, state.evidenceId
  ]
  if state.completenessContract == CompletenessContractStrictV1:
    fields.add(state.completenessContract)
    fields.add(state.completenessEvidenceKey)
    fields.add(state.completenessBindingDigest)
  if state.reuseContract == WorkUnitReuseContractV1:
    fields.add(state.reuseContract)
    fields.add(state.sourceClosureDigest)
    fields.add(state.toolchainDigest)
    fields.add(state.contractDigest)
    fields.add(state.workUnitExecutionConfigDigest)
    fields.add(state.workUnitFingerprint)
  computeCertificateIdentity(fields)

func v3IdentityFromJson*(cert: JsonNode): string =
  ## Verifier-side projection: reads the identity fields from a certificate
  ## JSON and projects them through the same canonical function. Call AFTER
  ## isDeepVerified has validated the values (sourceHash vs current source,
  ## status vs evidence) so a tampered JSON value cannot be self-blessed.
  ## Phase 1B: the completeness binding fields are read conditionally — the
  ## projection branch is decided by the cert's own completenessContract
  ## marker, so legacy certs (no marker) keep the 13-field identity.
  compV3Identity(V3IdentityState(
    schemaVersion: cert.getOrDefault("schemaVersion").getStr(""),
    modulePath: cert.getOrDefault("modulePath").getStr(""),
    functionName: cert.getOrDefault("functionName").getStr(""),
    sourceHash: cert.getOrDefault("sourceHash").getStr(""),
    irHash: cert.getOrDefault("irHash").getStr(""),
    leanProposition: cert.getOrDefault("leanProposition").getStr(""),
    solverStatus: cert.getOrDefault("solverStatus").getStr(""),
    status: cert.getOrDefault("status").getStr(""),
    winningStrategy: cert.getOrDefault("winningStrategy").getStr(""),
    inputHash: cert.getOrDefault("inputHash").getStr(""),
    solverInputDigest: cert.getOrDefault("solverInputDigest").getStr(""),
    solverResultDigest: cert.getOrDefault("solverResultDigest").getStr(""),
    evidenceId: cert.getOrDefault("evidenceId").getStr(""),
    completenessContract: cert.getOrDefault("completenessContract").getStr(""),
    completenessEvidenceKey: cert.getOrDefault("completenessEvidenceKey").getStr(""),
    completenessBindingDigest: cert.getOrDefault("completenessBindingDigest").getStr(""),
    reuseContract: cert.getOrDefault("reuseContract").getStr(""),
    sourceClosureDigest: cert.getOrDefault("sourceClosureDigest").getStr(""),
    toolchainDigest: cert.getOrDefault("toolchainDigest").getStr(""),
    contractDigest: cert.getOrDefault("contractDigest").getStr(""),
    workUnitExecutionConfigDigest: cert.getOrDefault("workUnitExecutionConfigDigest").getStr(""),
    workUnitFingerprint: cert.getOrDefault("workUnitFingerprint").getStr("")
  ))

func reuseIdentityFromCert*(cert: JsonNode): Option[WorkUnitIdentity] {.axiomDecision.} =
  ## Read the signed full WorkUnitIdentity extension. Returns none for every
  ## legacy/strict-only certificate and for any malformed extension — a reuse
  ## decision must fail closed rather than reason over a partial identity.
  if cert.isNil or cert.kind != JObject:
    return none(WorkUnitIdentity)
  if cert.getOrDefault("reuseContract").getStr("") != WorkUnitReuseContractV1:
    return none(WorkUnitIdentity)
  let source = cert.getOrDefault("sourceClosureDigest").getStr("")
  let toolchain = cert.getOrDefault("toolchainDigest").getStr("")
  let contract = cert.getOrDefault("contractDigest").getStr("")
  let config = cert.getOrDefault("workUnitExecutionConfigDigest").getStr("")
  let fingerprint = cert.getOrDefault("workUnitFingerprint").getStr("")
  if not (isCanonicalSha256Hex(source) and isCanonicalSha256Hex(toolchain) and
      isCanonicalSha256Hex(contract) and isCanonicalSha256Hex(config) and
      isCanonicalSha256Hex(fingerprint)):
    return none(WorkUnitIdentity)
  some(WorkUnitIdentity(
    sourceClosureDigest: SourceClosureDigest(source),
    toolchainDigest: ToolchainDigest(toolchain),
    contractDigest: ContractDigest(contract),
    executionConfigDigest: ExecutionConfigDigest(config),
    fingerprint: WorkUnitFingerprint(fingerprint)
  ))
{.pop.}
