import std/[json, options, os, strutils]
import core/crypto/hash_kernel
import core/trusted/axiom_pragmas
import core/trusted/claim_authority
import core/trusted/trust_commit
import core/types/certificate_types
import core/types/verification_tier
import verification/cert_writer
import verification/certificate_identity
import verification/certificate_verifier
import verification/obligation/kernel_acceptance_authority
import verification/obligation/lean_kernel_boundary

## A Lean-only certificate must describe a Lean execution, not a phantom Z3
## execution. The writer used to emit solverInvocation.engine="lean" while
## recording the Z3 version and committing an auxiliary kind="z3out" journal
## record with z3Executed=false. This test pins the honest shape.

const
  LeanProvenanceSource = "theorem leanProvenanceProbe : True := trivial\n"
  LeanProvenanceTheorem = "leanProvenanceProbe"

proc fail(msg: string) =
  echo "FAIL: " & msg
  quit(1)

let receiptRes = canonicalLeanKernelCheck(LeanProvenanceSource)
if not receiptRes.ok:
  fail("canonicalLeanKernelCheck: " & receiptRes.err)
let kaaRes = bindReceipt(receiptRes.value)
if not kaaRes.ok:
  fail("bindReceipt: " & kaaRes.err)
let kaa = kaaRes.value

let certDir = getTempDir() / ("axiom_lean_provenance_" & $getCurrentProcessId())
createDir(certDir)
let modulePath = certDir / "lean_provenance.nim"
writeFile(modulePath, LeanProvenanceSource)

let irHash = sha256Hex("lean-provenance" & LeanProvenanceTheorem & LeanProvenanceSource)
var logLines: seq[string] = @[]
let wrote = writeCertificateFromUapResult(
  certDir,
  modulePath = modulePath,
  functionName = LeanProvenanceTheorem,
  sourceCode = LeanProvenanceSource,
  leanKernelVerified = true,
  smtlib2 = "",
  solverStatus = "",
  logLines = logLines,
  vacuityProven = true,
  irHash = irHash,
  leanProposition = LeanProvenanceSource,
  kaa = some(kaa)
)
if not wrote:
  fail("writer failed: " & logLines.join("; "))

let certPath = certDir / (certificateVaultKeyForTarget(irHash, modulePath, LeanProvenanceTheorem) & ".json")
if not fileExists(certPath):
  fail("certificate missing at " & certPath)
let cert = parseJson(readFile(certPath))

proc expect(cond: bool; msg: string) =
  if not cond:
    fail(msg)
  echo "  OK: " & msg

expect(cert{"status"}.getStr("") == "certLeanVerified",
  "Lean-only evidence yields certLeanVerified")
expect(cert{"kernel"}.getBool(false) == true,
  "Lean-only certificate carries the observed KAA kernel flag")

let inv = cert{"solverInvocation"}
expect(inv.kind == JObject, "solverInvocation is an object")
expect(inv{"engine"}.getStr("") == "lean",
  "solverInvocation.engine names the executed Lean kernel")
expect(inv{"version"}.getStr("") == cert{"toolchainIdentity"}{"lean"}.getStr(""),
  "solverInvocation.version is the Lean toolchain pin, not the Z3 version")
expect(inv{"version"}.getStr("") != "4.13.3",
  "solverInvocation.version cannot be the Z3 version")

let meta = cert{"solverMeta"}
expect(meta.kind == JObject, "solverMeta is an object")
expect(meta{"z3Executed"}.getBool(true) == false,
  "Lean-only certificate records z3Executed=false")
expect(meta{"solverVersion"}.getStr("4.13.3") != "4.13.3",
  "solverMeta.solverVersion cannot be the Z3 version when Z3 did not execute")

expect(not cert.hasKey("smtlib2"),
  "Lean-only certificate carries no phantom SMT-LIB2 input")
expect(cert{"winningStrategy"}.getStr("") == "lean-replay",
  "Lean-only certificate records the Lean replay strategy")

# The auxiliary z3out journal record is only for an actual Z3 execution.
let idsRes = listCommitIds(certDir)
if idsRes.ok:
  for id in idsRes.value:
    let commitRes = readCommit(certDir, id)
    if commitRes.ok and commitRes.value.solverInvocation == "z3out":
      expect(not commitRes.value.claim.contains(irHash),
        "Lean-only certificate has no kind=z3out journal record")

# Verifier-level negative coverage: a forged Lean-only claim that records the
# Z3 engine/version must be rejected by the canonical deep-verification checker,
# not merely by the writer that produced it.
var forged = cert.copy()
forged["solverInvocation"]["engine"] = %*"z3"
forged["solverInvocation"]["version"] = %*"4.13.3"
forged["solverMeta"]["z3Executed"] = %*true
let entry = RuntimeAxiomEntry(isKernel: true)
let validVerdict = isDeepVerified(cert, certPath, entry, certDir)
expect(validVerdict == dvcSuccess,
  "honest Lean-only certificate passes deep verification (" & $validVerdict & ")")
let forgedVerdict = isDeepVerified(forged, certPath, entry, certDir)
expect(forgedVerdict == dvcTamperedStatus,
  "forged Lean provenance is rejected by the verifier (" & $forgedVerdict & ")")

try:
  removeDir(certDir)
except CatchableError:
  discard  # axiom:best-effort(test temp cleanup)

echo "=== ALL Lean provenance consistency tests PASSED ==="