import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}
# axiomIoBoundary
import std/strutils
{.push noSideEffect.}

import core/types/domain_types
import core/trusted/axiom_pragmas

## Domain Utilities
## Business logic extracted from domain_types.nim per AGENTS.md §1.3b.
## Type definitions remain in types/domain_types.nim (leaf module).
## This module provides error messages, status operators, and gate utilities.

# ---------------------------------------------------------------------------
# Axiom Error Message
# ---------------------------------------------------------------------------

## Axiom Error Message.
func axiomErrorMessage*(e: AxiomError): string {.raises: [], axiom: ["(assert (and (>= depth 0) axiomErrSchemaVersionUnsupported axiomErrInvalidValue axiomErrNotFound axiomErrUuidInvalid axiomErrTimestampInvalid axiomErrIsoDateInvalid axiomErrEmptyString axiomErrMimeTypeInvalid axiomErrBase64Invalid axiomErrJsonBlobInvalid axiomErrEnumValueUnknown axiomErrJsonInvalid axiomErrJsonMissingField axiomErrJsonWrongType axiomErrExportTargetUnsupported axiomErrFileSystemError axiomErrInconsistentState axiomErrNetworkFailure axiomErrSolverSatCounterExample axiomErrSolverUnknown axiomErrSolverParseFailure axiomErrSolverTimeout axiomErrVacuousContradiction))", "depth >= 0 ∧ axiomErrSchemaVersionUnsupported ∧ axiomErrInvalidValue ∧ axiomErrNotFound ∧ axiomErrUuidInvalid ∧ axiomErrTimestampInvalid ∧ axiomErrIsoDateInvalid ∧ axiomErrEmptyString ∧ axiomErrMimeTypeInvalid ∧ axiomErrBase64Invalid ∧ axiomErrJsonBlobInvalid ∧ axiomErrEnumValueUnknown ∧ axiomErrJsonInvalid ∧ axiomErrJsonMissingField ∧ axiomErrJsonWrongType ∧ axiomErrExportTargetUnsupported ∧ axiomErrFileSystemError ∧ axiomErrInconsistentState ∧ axiomErrNetworkFailure ∧ axiomErrSolverSatCounterExample ∧ axiomErrSolverUnknown ∧ axiomErrSolverParseFailure ∧ axiomErrSolverTimeout ∧ axiomErrVacuousContradiction"].} =
  # case-converted: e
  result = if e == axiomErrSchemaVersionUnsupported:
    "schemaVersion not supported"
  elif e == axiomErrInvalidValue:
    "invalid value"
  elif e == axiomErrNotFound:
    "requested item not found"
  elif e == axiomErrUuidInvalid:
    "invalid uuid format"
  elif e == axiomErrTimestampInvalid:
    "invalid timestamp format"
  elif e == axiomErrIsoDateInvalid:
    "invalid date format"
  elif e == axiomErrEmptyString:
    "cannot be empty"
  elif e == axiomErrMimeTypeInvalid:
    "invalid contentType format"
  elif e == axiomErrBase64Invalid:
    "invalid base64 format"
  elif e == axiomErrJsonBlobInvalid:
    "invalid jsonBlob format"
  elif e == axiomErrEnumValueUnknown:
    "enum value not supported"
  elif e == axiomErrJsonInvalid:
    "json parsing failed"
  elif e == axiomErrJsonMissingField:
    "required field missing"
  elif e == axiomErrJsonWrongType:
    "field type mismatch"
  elif e == axiomErrExportTargetUnsupported:
    "export target not supported"
  elif e == axiomErrFileSystemError:
    "file system error"
  elif e == axiomErrInconsistentState:
    "inconsistent state detected"
  elif e == axiomErrNetworkFailure:
    "network error (retry assessment needed)"
  elif e == axiomErrSolverSatCounterExample:
    "solver found counter-example"
  elif e == axiomErrSolverUnknown:
    "solver result is unknown"
  elif e == axiomErrSolverParseFailure:
    "solver result parsing failed"
  elif e == axiomErrSolverTimeout:
    "solver timeout exceeded"
  elif e == axiomErrVacuousContradiction:
    "vacuous truth contradiction detected"
  else:
    "LLM synthesis failed"

# ---------------------------------------------------------------------------
# Certificate Status Operators
# ---------------------------------------------------------------------------

func parseCertStatus*(statusStr: string): CertificateStatus {.raises: [ValueError].} =
  # case-converted: statusStr
  result = if statusStr in ["certGreen", "verified", "verifiedKey"]: certGreen
  elif statusStr in ["certRed", "red", "failed"]: certRed
  elif statusStr in ["certPending", "pending"]: certPending
  elif statusStr in ["certYellow", "yellow", "bounded"]: certYellow
  elif statusStr in ["certNoObligation", "no_obligation"]: certNoObligation
  elif statusStr == "certStale": certStale
  elif statusStr == "certVerifiedAxiom": certVerifiedAxiom
  elif statusStr == "certPseudoVerified": certPseudoVerified
  elif statusStr == "certSoundnessDebt": certSoundnessDebt
  else: raise newException(ValueError, "Unknown cert status: " & statusStr)

func isCertificateVerified*(status: CertificateStatus): bool {.raises: [], axiom: ["(assert (and (>= depth 0)))", "depth >= 0"].} =
  status in {certGreen, certVerifiedAxiom, certDualVerified,
             certZ3Verified, certLeanVerified, certTypeLevelVerified,
             certSafetyVerified}

func isFormalProofStatus*(status: CertificateStatus): bool {.raises: [], axiom: ["(assert (and (>= depth 0)))", "depth >= 0"].} =
  status in {certGreen, certZ3Verified, certLeanVerified,
             certDualVerified, certTypeLevelVerified, certSafetyVerified}

func isVerifiedAxiomStatus*(status: CertificateStatus): bool {.raises: [], axiom: ["(assert (and (>= depth 0)))", "depth >= 0"].} =
  status == certVerifiedAxiom

func isPseudoVerifiedStatus*(status: CertificateStatus): bool {.raises: [], axiom: ["(assert (and (>= depth 0)))", "depth >= 0"].} =
  status == certPseudoVerified

func isYellowStatus*(status: CertificateStatus): bool {.raises: [], axiom: ["(assert (and (>= depth 0)))", "depth >= 0"].} =
  ## certYellow: BMC-bounded or Assume-Guarantee partial verification.
  ## Verified up to bound N or under declared assumptions.
  status == certYellow

# ---------------------------------------------------------------------------
# Gate Utility Functions (moved from gate/gate_rules_normalization.nim)
# ---------------------------------------------------------------------------

## Qualified Name — SSOT for certificate identification.
func qualifiedName*(cert: FunctionCertificate): string {.raises: [].} =
  if cert.functionName.len == 0:
    return ""
  let path = string(cert.modulePath)
  var stem = ""
  let lastSlash = path.rfind('/')
  if lastSlash >= 0:
    stem = path[lastSlash+1..^1]
  else:
    stem = path
  let dotPos = stem.rfind('.')
  if dotPos > 0:
    stem = stem[0..<dotPos]
  if stem.len == 0:
    return cert.functionName
  stem & "." & cert.functionName

{.pop.}

{.pop.}
