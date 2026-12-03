import std/[unittest, os, json, times]

import core/results
import verification/state_manager
import verification/state_persistence
import cli/wf_state_vacuity

# Contract G2 / DEBT#429: the verified count is a projection of node outcomes,
# deduplicated per node identity. Evidence-only reconstruction is degraded and
# must never feed metrics.vkd.

proc makeTempDir(): string =
  let dir = getTempDir() / "axiom_verified_count_test_" & $getCurrentProcessId() & "_" & $cast[int](epochTime())
  createDir(dir)
  dir

func isDegraded(state: JsonNode): bool =
  state.getOrDefault("reconstructedFromCertificates").getBool(false) or
    state.getOrDefault("verifiedProjection").getStr("") == evidenceOnlyProjection

suite "canonical verified count (contract G2)":

  test "deduplicates per nodeId, accepts symbol identity, fails closed without identity":
    let entries = %*[
      {"nodeId": "n1", "status": "verified"},
      {"nodeId": "n1", "status": "verified"},
      {"nodeId": "n2", "status": "certLeanVerified"},
      {"nodeId": "n3", "status": "vacuous_contradiction"},
      {"status": "verified"},
      {"modulePath": "m", "functionName": "f", "status": "verified"}
    ]
    check canonicalVerifiedNodeCount(entries) == 3

  test "state_manager and wf_state_vacuity converge on the canonical count":
    var state = %*{
      "entries": [
        {"nodeId": "n1", "status": "verified"},
        {"nodeId": "n1", "status": "verified"},
        {"nodeId": "n2", "status": "certVerifiedAxiom"},
        {"nodeId": "n3", "status": "counter_example_found"}
      ],
      "summary": {"totalSourceFunctions": 40}
    }
    let res = recomputeProofStateSummary(state)
    check res.isOk
    check state["summary"]["verified"].getInt() == 2

    var report = %*{
      "entries": [
        {"nodeId": "n1", "status": "verified"},
        {"nodeId": "n1", "status": "verified"},
        {"nodeId": "n2", "status": "certVerifiedAxiom"},
        {"nodeId": "n3", "status": "counter_example_found"}
      ],
      "summary": {"totalSourceFunctions": 40}
    }
    recomputeAxProofStateSummary(report)
    check report["summary"]["verified"].getInt() == 2

  test "evidence-only reconstruction is degraded and VKD-ineligible":
    check isDegraded(%*{"reconstructedFromCertificates": true})
    check isDegraded(%*{"verifiedProjection": evidenceOnlyProjection})
    check not isDegraded(%*{"reconstructedFromCertificates": false})

  test "evidence-only reconstruction deduplicates verified certificates":
    let tmpDir = makeTempDir()
    let certDir = tmpDir / "certs"
    createDir(certDir)
    defer: removeDir(tmpDir)
    writeFile(certDir / "a.json", $ %*{
      "modulePath": "src/a.nim", "functionName": "f",
      "sourceHash": "h1", "status": "certGreen",
      "solverMeta": {"leanCompilerVerified": true}
    })
    writeFile(certDir / "b.json", $ %*{
      "modulePath": "src/a.nim", "functionName": "f",
      "sourceHash": "h2", "status": "certGreen",
      "solverMeta": {"leanCompilerVerified": true}
    })
    let state = reconstructProofStateFromCertificates(certDir, 10)
    check state["summary"]["verified"].getInt() == 1
    check state["entries"].len == 1
    check state["verifiedProjection"].getStr() == evidenceOnlyProjection
    check state["vkdEligible"].getBool() == false
    check isDegraded(state)

  test "degraded report withholds the VKD projection":
    var report = %*{
      "reconstructedFromCertificates": true,
      "entries": [
        {"nodeId": "n1", "status": "verified"},
        {"nodeId": "n2", "status": "verified"}
      ],
      "summary": {"totalSourceFunctions": 40}
    }
    recomputeAxProofStateSummary(report)
    check report["summary"]["verified"].getInt() == 2
    check report["summary"].hasKey("vkdEligible")
    check report["summary"]["vkdEligible"].getBool() == false
    check report["summary"]["vkdWithheldReason"].getStr() == evidenceOnlyProjection
