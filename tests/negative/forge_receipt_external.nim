## Negative compile test — Evidence Truth Boundary private receipt initializer.
## nim-check: skip
##
## External initialization of `LeanKernelCheckReceipt` with private fields
## must fail to compile; this fixture exercises the first field diagnostic.
## It does not test every field or the kernel itself.
##
## Run check_forge_receipt_reject.nim to assert the exact diagnostic. Keep its
## expected source location in sync with the first private-field initializer.

import ../../src/verification/obligation/lean_kernel_boundary

proc forgeReceipt(): LeanKernelCheckReceipt =
  LeanKernelCheckReceipt(
    actualExecutableDigest: "sha256:forged",
    actualToolchainFingerprint: "sha256:forged",
    actualInvocationContract: "lake env lean --threads=1 /tmp/forged.lean",
    actualExecutionContract: "sha256:forged",
    actualInputIdentity: "sha256:forged",
    actualArtifactIdentity: "sha256:forged",
    actualTheoremIdentity: "forgedTheorem",
    actualKernelAcceptanceObservation: "forged",
    observedAt: 0
  )
