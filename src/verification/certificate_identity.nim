import core/trusted/layer_declaration
import core/axiom_pragmas
axiomLayer "infrastructure"
{.push raises: [].}

import std/json
import std/options
import std/os
import std/strutils
import core/crypto/hash_kernel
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
  ## Issue #982 feature-scope extension (Rust lane): participates in the
  ## identity ONLY when `featureScopeContract == "cargofeatures-v1"`, so
  ## legacy and non-Rust certificates keep their existing identity.
  featureScopeContract*: string = ""
  cargoFeatures*: string = ""
  ## Issue #1174 claim-bound identity extension: participates in the identity
  ## ONLY when `claimBindingContract == "claim-v1"`, so legacy certificates
  ## (including pre-extension claim-derived certificates) keep their stored
  ## identityDigest valid. Binds the VerifiedClaim identity (claim id, spec
  ## digest, policy id), the witness subject commit, and the witness digest.
  claimBindingContract*: string = ""
  claimId*: string = ""
  specificationId*: string = ""
  policyId*: string = ""
  subjectCommit*: string = ""
  witnessDigest*: string = ""
  ## Issue #1176 subject language identity extension: participates in the
  ## identity ONLY when `languageIdentityContract == "lang-v1"`, so legacy
  ## certificates keep their stored identityDigest valid. Binds the declared
  ## subject language, measured language toolchain version, and target triple.
  languageIdentityContract*: string = ""
  language*: string = ""
  languageVersion*: string = ""
  languageTarget*: string = ""

type
  LanguageIdentity* = object
    ## Subject language identity recorded in a v3 certificate (#1176): the
    ## language name ("nim" or "rust"), the measured toolchain version line,
    ## and the declared/measured target triple. Language-neutral: the same
    ## extension shape carries either language, so cross-language adoption
    ## can never be implicit in the certificate identity.
    language*: string
    version*: string
    target*: string

const canonicalV3FieldKeys*: array[13, string] = [
  "schemaVersion", "modulePath", "functionName", "sourceHash", "irHash",
  "leanProposition", "solverStatus", "status", "winningStrategy",
  "inputHash", "solverInputDigest", "solverResultDigest", "evidenceId"
]

const CompletenessContractStrictV1* = "strict-v1"
const WorkUnitReuseContractV1* = "workunit-v1"
const CargoFeaturesContractV1* = "cargofeatures-v1"
const ClaimBindingContractV1* = "claim-v1"
const LanguageIdentityContractV1* = "lang-v1"

func claimWitnessSubjectCommit*(payload: seq[string]): string {.raises: [].} =
  ## Extract the subject commit recorded in a validated PROPOSITION_DISPROVED
  ## witness payload. Empty when the payload has no subjectGitRef line.
  const prefix = "replay.subjectGitRef="
  for line in payload:
    if line.startsWith(prefix):
      if line.len > prefix.len:
        return line[prefix.len .. ^1]
      return ""
  ""

func claimWitnessDigest*(cert: JsonNode): string {.raises: [].} =
  ## Deterministic digest of the certificate's counterExample witness lines.
  ## "" when the certificate carries no counterExample array. Lines are hashed
  ## in order joined by newline; malformed entries map to a sentinel so a
  ## malformed extension can never collide with a well-formed digest.
  if cert.isNil or cert.kind != JObject:
    return ""
  let cx = cert.getOrDefault("counterExample")
  if cx.isNil:
    return ""
  if cx.kind != JArray or cx.len == 0:
    return "<malformed>"
  var lines: seq[string] = @[]
  for item in cx.items:
    if item.isNil or item.kind != JString:
      return "<malformed>"
    lines.add item.getStr("")
  "sha256:" & sha256Hex(lines.join("\n"))

func claimBindingProblem*(cert: JsonNode): string {.raises: [].} =
  ## Fail-closed shape check for the optional claim-binding identity extension.
  ## Absent marker is valid for legacy certificates (including legacy
  ## claim-derived certificates); a stray subjectCommit without the marker is
  ## rejected. A present marker requires the exact contract marker, non-empty
  ## claimId/specificationId/policyId, a string subjectCommit, and -- when a
  ## counterExample array is present -- a 40-hex witness subjectGitRef equal to
  ## subjectCommit.
  if cert.isNil or cert.kind != JObject:
    return "certificate is not an object"
  if not cert.hasKey("claimBindingContract"):
    if cert.hasKey("subjectCommit"):
      return "subjectCommit present without claimBindingContract"
    return ""
  let marker = cert.getOrDefault("claimBindingContract")
  if marker.isNil or marker.kind != JString or marker.str != ClaimBindingContractV1:
    return "claimBindingContract is not '" & ClaimBindingContractV1 & "'"
  for key in ["claimId", "specificationId", "policyId"]:
    let v = cert.getOrDefault(key)
    if v.isNil or v.kind != JString or v.str.len == 0:
      return key & " must be a non-empty string under claimBindingContract"
  let sc = cert.getOrDefault("subjectCommit")
  if sc.isNil or sc.kind != JString:
    return "subjectCommit must be a string under claimBindingContract"
  let cx = cert.getOrDefault("counterExample")
  if cx.isNil:
    if sc.str.len > 0:
      return "subjectCommit present without counterExample witness"
    return ""
  if cx.kind != JArray or cx.len == 0:
    return "counterExample must be a non-empty array under claimBindingContract"
  var lines: seq[string] = @[]
  for item in cx.items:
    if item.isNil or item.kind != JString:
      return "counterExample entries must be strings"
    lines.add item.getStr("")
  let commit = claimWitnessSubjectCommit(lines)
  if commit.len != 40 or sc.str != commit:
    return "subjectCommit does not match witness replay.subjectGitRef"
  ""

func canonicalCargoFeatures*(features: seq[string]): string {.raises: [].} =
  ## Canonical identity text for an explicit Cargo feature token list:
  ## compact JSON array serialization (deterministic and unambiguous).
  $(%features)

func cargoFeaturesFromJson(node: JsonNode): string {.raises: [].} =
  var valid = (not node.isNil) and node.kind == JArray
  var feats: seq[string] = @[]
  if valid:
    for e in node.elems:
      if e.isNil or e.kind != JString:
        valid = false
        break
      feats.add(e.str)
  if valid: canonicalCargoFeatures(feats) else: "<malformed>"

func featureScopeProblem*(cert: JsonNode): string {.raises: [].} =
  ## Fail-closed shape check for the optional feature-scope extension.
  ## Absent marker and absent cargoFeatures is valid (legacy certificate).
  ## A present marker requires the exact contract marker and a strictly
  ## sorted, duplicate-free array of non-empty tokens (the writer's canonical
  ## form). A stray cargoFeatures without the marker is rejected.
  var problem = ""
  if cert.isNil or cert.kind != JObject:
    problem = "certificate is not an object"
  else:
    let hasMarker = cert.hasKey("featureScopeContract")
    let hasFeatures = cert.hasKey("cargoFeatures")
    if not hasMarker:
      if hasFeatures:
        problem = "cargoFeatures present without featureScopeContract"
    else:
      let markerNode = cert.getOrDefault("featureScopeContract")
      if markerNode.isNil or markerNode.kind != JString or
          markerNode.str != CargoFeaturesContractV1:
        problem = "featureScopeContract is not '" & CargoFeaturesContractV1 & "'"
      else:
        let arr = cert.getOrDefault("cargoFeatures")
        if arr.isNil or arr.kind != JArray:
          problem = "cargoFeatures must be a JSON array"
        else:
          var prev = ""
          var first = true
          for e in arr.elems:
            if problem.len == 0:
              if e.isNil or e.kind != JString or e.str.len == 0:
                problem = "cargoFeatures entries must be non-empty strings"
              elif not first and e.str <= prev:
                problem = "cargoFeatures must be strictly sorted and unique"
              else:
                prev = e.str
                first = false
  problem

func languageIdentityProblem*(cert: JsonNode): string {.raises: [].} =
  ## Fail-closed shape check for the optional subject language identity
  ## extension (#1176). Absent marker requires absent language fields (legacy
  ## certificates unchanged). A present marker requires the exact contract
  ## marker, language in {nim, rust}, non-empty version, and non-empty target.
  result = ""
  if cert.isNil or cert.kind != JObject:
    result = "certificate is not an object"
  elif not cert.hasKey("languageIdentityContract"):
    for key in ["language", "languageVersion", "languageTarget"]:
      if result.len == 0 and cert.hasKey(key):
        result = key & " present without languageIdentityContract"
  else:
    let marker = cert.getOrDefault("languageIdentityContract")
    if marker.isNil or marker.kind != JString or
        marker.str != LanguageIdentityContractV1:
      result = "languageIdentityContract is not '" &
        LanguageIdentityContractV1 & "'"
    else:
      let lang = cert.getOrDefault("language")
      if lang.isNil or lang.kind != JString or
          (lang.str != "nim" and lang.str != "rust"):
        result = "language must be nim or rust under languageIdentityContract"
      else:
        for key in ["languageVersion", "languageTarget"]:
          let v = cert.getOrDefault(key)
          if result.len == 0 and
              (v.isNil or v.kind != JString or v.str.len == 0):
            result = key &
              " must be a non-empty string under languageIdentityContract"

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
  if state.featureScopeContract == CargoFeaturesContractV1:
    fields.add(state.featureScopeContract)
    fields.add(state.cargoFeatures)
  if state.claimBindingContract == ClaimBindingContractV1:
    fields.add(state.claimBindingContract)
    fields.add(state.claimId)
    fields.add(state.specificationId)
    fields.add(state.policyId)
    fields.add(state.subjectCommit)
    fields.add(state.witnessDigest)
  if state.languageIdentityContract == LanguageIdentityContractV1:
    fields.add(state.languageIdentityContract)
    fields.add(state.language)
    fields.add(state.languageVersion)
    fields.add(state.languageTarget)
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
    workUnitFingerprint: cert.getOrDefault("workUnitFingerprint").getStr(""),
    featureScopeContract: cert.getOrDefault("featureScopeContract").getStr(""),
    cargoFeatures: (if cert.getOrDefault("featureScopeContract").getStr("") == CargoFeaturesContractV1:
      cargoFeaturesFromJson(cert.getOrDefault("cargoFeatures")) else: ""),
    claimBindingContract: cert.getOrDefault("claimBindingContract").getStr(""),
    claimId: cert.getOrDefault("claimId").getStr(""),
    specificationId: cert.getOrDefault("specificationId").getStr(""),
    policyId: cert.getOrDefault("policyId").getStr(""),
    subjectCommit: cert.getOrDefault("subjectCommit").getStr(""),
    witnessDigest: (if cert.getOrDefault("claimBindingContract").getStr("") == ClaimBindingContractV1:
      claimWitnessDigest(cert) else: ""),
    languageIdentityContract: cert.getOrDefault("languageIdentityContract").getStr(""),
    language: (if cert.getOrDefault("languageIdentityContract").getStr("") == LanguageIdentityContractV1:
      cert.getOrDefault("language").getStr("") else: ""),
    languageVersion: (if cert.getOrDefault("languageIdentityContract").getStr("") == LanguageIdentityContractV1:
      cert.getOrDefault("languageVersion").getStr("") else: ""),
    languageTarget: (if cert.getOrDefault("languageIdentityContract").getStr("") == LanguageIdentityContractV1:
      cert.getOrDefault("languageTarget").getStr("") else: "")
  ))

const CertificateVaultKeyContractV1* = "certvault-v1"

func certificateVaultKeyForTarget*(irHash, modulePath, functionName: string): string {.raises: [].} =
  ## Certificate vault key of a logical target (#1731): the flattened
  ## certificate namespace inside a vault and inside the runtime manifest.
  ##
  ## The certificate's semantic identity is its `identityDigest` (the v3
  ## projection of schemaVersion, modulePath, functionName, sourceHash, irHash,
  ## the proposition, status, digests, evidenceId and the optional contract
  ## extensions). That identity is per-certificate; it was never collision-free
  ## as a *file namespace* because the historical vault filename used only the
  ## canonical body hash `irHash`. Two different targets whose canonical body
  ## literal is identical (rustls `ALLOWED_CONSECUTIVE_EMPTY_FRAGMENTS_MAX` and
  ## `TrafficTemperCounters::MAX_CONSECUTIVE_HANDSHAKE_MESSAGES`, both literal
  ## 32) share one `irHash` and overwrote one file.
  ##
  ## The vault key binds the body hash to the LOGICAL TARGET:
  ##     vaultKey = SHA-256(irHash || modulePath || functionName)
  ## (raw concatenation, the same convention `inputHash` uses for the input
  ## tuple; all three components are fixed-shape for every Axiom-produced
  ## certificate and each of irHash/modulePath/functionName is already a
  ## signed/identity field of the body). `irHash` itself is NEVER redefined:
  ## proof fingerprint, replay inputs, and export keep it byte-for-byte.
  ##
  ## Empty irHash yields "" (fail-closed: the caller refuses to key the body).
  ## modulePath/functionName are hashed verbatim, including when empty, so the
  ## key is a total deterministic function of the three fields.
  if irHash.len == 0:
    return ""
  sha256Hex(irHash & modulePath & functionName)

func certificateHasVaultKeyMarker*(cert: JsonNode): bool {.raises: [].} =
  ## True when a certificate body was produced under the #1731 vault-key
  ## contract (writer stamps `certificateVaultContract == "certvault-v1"` and
  ## `certificateVaultKey == certificateVaultKey(cert)`). Legacy bodies (no
  ## marker) keep their pre-#1731 `<irHash>.json` address readable in the
  ## dual-read window.
  not cert.isNil and cert.kind == JObject and
    cert.getOrDefault("certificateVaultContract").getStr("") == CertificateVaultKeyContractV1

func certificateVaultKey*(cert: JsonNode): string {.raises: [].} =
  ## Certificate vault key of a certificate body: derived from the body's own
  ## irHash, modulePath, and functionName fields (the same three fields the
  ## writer has when it persists the body). "" for a non-object or empty irHash.
  if cert.isNil or cert.kind != JObject:
    return ""
  certificateVaultKeyForTarget(
    cert.getOrDefault("irHash").getStr(""),
    cert.getOrDefault("modulePath").getStr(""),
    cert.getOrDefault("functionName").getStr(""))

func certificateVaultFileName*(cert: JsonNode): string {.raises: [].} =
  ## Vault filename of a certificate body: `<certificateVaultKey>.json`, or ""
  ## when the body cannot be keyed (fail-closed).
  let key = certificateVaultKey(cert)
  if key.len == 0: "" else: key & ".json"

func certificateVaultPath*(certDir: string; cert: JsonNode): string {.raises: [].} =
  ## Vault path of a certificate body within `certDir`, or "" when unkeyable.
  let name = certificateVaultFileName(cert)
  if name.len == 0: "" else: certDir / name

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
