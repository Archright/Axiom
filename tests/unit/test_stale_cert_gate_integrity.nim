import std/[json, os, strutils, unittest]

import tools/stale_cert_gate

const
  projectRoot = currentSourcePath().parentDir().parentDir().parentDir()
  certDir = projectRoot / "src" / "verification" / "certificates"
  validCertPath = certDir / "e57ee9394d16b8dcb8a859eb205f59a55dc3926227dc2250a21448c8d5ebf200.json"
  candidateCertPath = certDir / "4ec55e9c8e848346f5d876e9e54540a8944f499b9067af73769c526455c2aac4.json"

proc loadValidCert(): JsonNode =
  parseJson(readFile(validCertPath))

proc loadCandidateCert(): JsonNode =
  parseJson(readFile(candidateCertPath))

suite "stale_cert_gate — certificate integrity":
  test "accepts a valid reference certificate":
    check certificateIntegrityProblem(loadValidCert()).len == 0

  test "accepts every current reference certificate":
    for path in walkFiles(certDir / "*.json"):
      if extractFilename(path) == "manifest.json":
        continue
      checkpoint(path)
      check certificateIntegrityProblem(parseJson(readFile(path))).len == 0

  test "rejects a tampered identity digest":
    var node = loadValidCert()
    node["identityDigest"] = %("0".repeat(64))
    let problem = certificateIntegrityProblem(node)
    check problem.contains("identityDigest")

  test "rejects a tampered candidate identity digest":
    var node = loadCandidateCert()
    node["identityDigest"] = %("0".repeat(64))
    let problem = certificateIntegrityProblem(node)
    check problem.contains("identityDigest")

  test "rejects a tampered attestation signature":
    var node = loadValidCert()
    node["attestation"]["signature"] = %("0".repeat(128))
    let problem = certificateIntegrityProblem(node)
    check problem.contains("attestation")

  test "rejects a non-object attestation block":
    var node = loadValidCert()
    node["attestation"] = %"not-an-object"
    let problem = certificateIntegrityProblem(node)
    check problem.contains("attestation block is not a JSON object")

  test "rejects a certGreen certificate without attestation":
    var node = loadValidCert()
    node.delete("attestation")
    let problem = certificateIntegrityProblem(node)
    check problem.contains("attestation block missing")

  test "rejects a work-unit certificate with legacy attestation metadata":
    var node = loadCandidateCert()
    node["workUnitFingerprint"] = %("0".repeat(64))
    node["attestation"] = %*{"authority": "axiom"}
    let problem = certificateIntegrityProblem(node)
    check problem.contains("attestation signature missing")

  test "rejects a certificate without provenance":
    var node = loadValidCert()
    node.delete("provenance")
    let problem = certificateIntegrityProblem(node)
    check problem.contains("provenance block missing")

  test "rejects a provenance certificate digest mismatch":
    var node = loadValidCert()
    node["provenance"]["certificateDigest"] = %("0".repeat(64))
    let problem = certificateIntegrityProblem(node)
    check problem.contains("provenance.certificateDigest")

  test "rejects a provenance journal commit mismatch":
    var node = loadValidCert()
    node["provenance"]["journalCommitId"] = %("0".repeat(64))
    let problem = certificateIntegrityProblem(node)
    check problem.contains("provenance.journalCommitId")
