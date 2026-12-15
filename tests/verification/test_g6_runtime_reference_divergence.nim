import std/[json, os, tempfiles]

import verification/state_persistence
import verification/cert_vault_role

## G6 reconstruction test: two vault roles hold different records for the
## same node. Reconstruction reads the supplied path and produces degraded
## evidence only; this does not exercise which path a CLI caller supplies.

proc main() =
  let tmpDir = createTempDir("axiom_g6_divergence_", "")
  defer: removeDir(tmpDir)
  const
    modulePath = "src/mod.nim"
    functionName = "targetFn"
    nodeId = modulePath & "::" & functionName

  let runtimeVault = tmpDir / resolveCertificate(cvRuntimeCanonical)
  createDir(runtimeVault)
  writeFile(runtimeVault / "target.json", $(%*{
    "modulePath": modulePath,
    "functionName": functionName,
    "status": "certGreen",
    "solverMeta": {"leanCompilerVerified": true}
  }))

  let referenceVault = tmpDir / resolveCertificate(cvCanonicalRead)
  createDir(referenceVault)
  writeFile(referenceVault / "target.json", $(%*{
    "modulePath": modulePath,
    "functionName": functionName,
    "status": "certRed",
    "reason": "counter_example_found"
  }))

  let runtimeResult = reconstructProofStateFromCertificates(runtimeVault, 1)
  let referenceResult = reconstructProofStateFromCertificates(referenceVault, 1)
  for state in [runtimeResult, referenceResult]:
    doAssert state["summary"]["totalNodes"].getInt(-1) == 1
    doAssert state["entries"].len == 1 and state["entries"][0]["nodeId"].getStr() == nodeId
    doAssert state["verifiedProjection"].getStr() == "evidence-only-degraded"
    doAssert not state["vkdEligible"].getBool(true)
  doAssert runtimeResult["summary"]["verified"].getInt(-1) == 1
  doAssert runtimeResult["entries"][0]["status"].getStr() == "verified"
  doAssert referenceResult["summary"]["verified"].getInt(-1) == 0
  doAssert referenceResult["entries"][0]["status"].getStr() == "counter_example_found"

  echo "G6 PASS: reconstruction preserves same-node divergence as evidence only (runtime verified; reference counterexample)"

when isMainModule:
  main()
