import std/[algorithm, json, os, strutils, tables, unittest]

import ../../src/core/crypto/hash_kernel
import ../../src/core/proof/source_fingerprint
import ../../src/core/trusted/fingerprint_generator
import ../../src/verification/canonical_json
import ../../src/verification/cert_export
import ../../src/verification/certificate_identity

## Contract: docs/spec/admission_evidence_export_contract.md
## Each negative control breaks exactly one integrity layer and keeps the
## lower layers consistent, so the observed reasonCode proves the intended
## safeguard fired (contract §3.1), not an incidental digest error.

const
  KeyA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  KeyB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  KeyC = "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
  KeyD = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"
  KeyE = "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"

proc uapCert(irHash, modulePath, functionName, status, leanName: string;
             axioms: JsonNode): JsonNode =
  result = %*{
    "modulePath": modulePath,
    "functionName": functionName,
    "status": status,
    "solverStatus": "unsat",
    "kernel": true,
    "solverMeta": {"leanCompilerVerified": true},
    "irHash": irHash,
    "leanSource": "theorem " & leanName & " : True := trivial",
    "leanProposition": "True"
  }
  if not axioms.isNil:
    result["axiomsUsed"] = axioms

proc manifestEntry(modulePath, functionName, status: string;
                   irHash: string; carrierName: string = ""): JsonNode =
  result = %*{
    "modulePath": modulePath,
    "functionName": functionName,
    "status": status,
    "solverMethod": "z3+lean",
    "lastVerifiedAt": "2026-11-20T00:00:00Z",
    "irHash": irHash
  }
  if carrierName.len > 0:
    result["carrierName"] = %carrierName

proc replayPayload(modulePath, functionName: string): seq[string] =
  let replayCommit = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  let replayTree = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  let replayOut = "AXIOM_REPLAY_BEGIN\n4\nAXIOM_REPLAY_END"
  let replayCommand = "sh -c \"printf 'AXIOM_REPLAY_BEGIN\\n4\\nAXIOM_REPLAY_END'\""
  let moduleSha = sha256Hex("module")
  let inputsSha = sha256Hex("subject-inputs")
  let footSha = sha256Hex("repo-footprint")
  let commandDigest = sha256Hex(replayCommand)
  let outputDigest = sha256Hex(replayOut)
  let nimVersion = "Nim Compiler Version 2.2.10 [Linux: amd64]"
  let nimHash = repeat('d', 64)
  let stdlibHash = repeat('e', 64)
  let host = "linux-amd64"
  let envDigest = sha256Hex(join(["nimVersion", nimVersion,
    "nimHash", nimHash, "stdlibHash", stdlibHash, "hostPlatform", host,
    "commandDigest", commandDigest], "\n"))
  @[
    "witness.schema=axiom.proposition-disproved.v1",
    "witness.adapter=nim-replay-v1",
    "witness.target=" & modulePath & "::" & functionName,
    "witness.call=" & functionName & "(x=3)",
    "witness.fixture=none",
    "input.x=3",
    "propertyViolated=(>= result 4)",
    "replay.verdict=rvAgree",
    "replay.exitCode=0",
    "replay.subjectGitRef=" & replayCommit,
    "replay.treeMerkle=" & replayTree,
    "replay.moduleSha256=" & moduleSha,
    "replay.moduleSha256AfterRun=" & moduleSha,
    "replay.worktreeStable=true",
    "replay.subjectInputsPre=" & inputsSha,
    "replay.subjectInputsPost=" & inputsSha,
    "replay.repoFootprintPre=" & footSha,
    "replay.repoFootprintPost=" & footSha,
    "replay.nimVersion=" & nimVersion,
    "replay.nimHash=" & nimHash,
    "replay.stdlibHash=" & stdlibHash,
    "replay.hostPlatform=" & host,
    "replay.commandDigest=" & commandDigest,
    "replay.outputDigest=" & outputDigest,
    "replay.envDigest=" & envDigest,
    "replay.stubStatus=none",
    "replay.assumptionStatus=none"
  ]

proc disproofCert(irHash, modulePath, functionName: string): JsonNode =
  result = %*{
    "modulePath": modulePath,
    "functionName": functionName,
    "status": "certRed",
    "solverStatus": "sat",
    "kernel": false,
    "solverMeta": {"leanCompilerVerified": false},
    "irHash": irHash,
    "claim": {
      "type": "verification",
      "status": "certRed",
      "modulePath": modulePath,
      "functionName": functionName
    },
    "counterExample": replayPayload(modulePath, functionName)
  }

proc bodyCasKey(body: JsonNode): string =
  if body.isNil or body.kind != JObject: return ""
  for key in ["irHash", "subjectId"]:
    let value = body.getOrDefault(key)
    if not value.isNil and value.kind == JString and value.getStr("").len > 0:
      return value.getStr("")
  ""

proc writeBody(dir: string; body: JsonNode): string =
  result = bodyCasKey(body) & ".json"
  writeFile(dir / result, $body)

proc writeRuntimeManifest(dir: string; entries: seq[JsonNode]) =
  var root = %*{"version": 2, "entries": []}
  for e in entries:
    root["entries"].add e
  writeFile(dir / "manifest.json", $root)

proc makeGoldenVault(base: string): string =
  ## One verified UAP cert (manifest irHash deliberately differs from the
  ## body's CAS key — §2.2a) plus one non-verified entry without a body.
  result = base / "vault-src"
  createDir(result)
  discard writeBody(result, uapCert(KeyA, "src/x.nim", "f", "certGreen",
    "fixture_theorem", %["propext", "Quot.sound"]))
  writeRuntimeManifest(result, @[
    manifestEntry("src/x.nim", "f", "certGreen", KeyB),
    manifestEntry("src/x.nim", "g", "certZ3Candidate", KeyC)
  ])

proc recomputeSetDigest(man: JsonNode): string =
  ## Contract §2.5, built from the exported projection. Used only to keep
  ## lower digest layers consistent while a higher layer is under test.
  var nodes = initTable[string, JsonNode]()
  var names: seq[string] = @[]
  for e in man["entries"]:
    let f = e["certificateFile"]
    if f.isNil or f.kind != JString: continue
    var d = newJObject()
    d["file"] = f
    d["sha256"] = e["certificateSha256"]
    d["modulePath"] = e["modulePath"]
    d["functionName"] = e["functionName"]
    if e.hasKey("carrierName") and e["carrierName"].kind == JString:
      d["carrierName"] = e["carrierName"]
    d["status"] = e["status"]
    d["recomputedStatus"] = e["recomputedStatus"]
    d["theoremIdentity"] = e["theoremIdentity"]
    d["axiomObservation"] = e["axiomObservation"]["status"]
    names.add f.getStr("")
    nodes[f.getStr("")] = d
  names.sort()
  var arr = newJArray()
  for n in names:
    arr.add nodes[n]
  var input = newJObject()
  input["schema"] = %ExportSetSchema
  if man.hasKey("scope") and man["scope"].kind == JObject:
    input["scope"] = man["scope"]
  input["certificates"] = arr
  sha256Hex(canonicalJsonString(input))

proc loadManifest(bundleDir: string): JsonNode =
  parseJson(readFile(bundleDir / ExportManifestName))

proc saveManifest(bundleDir: string; man: JsonNode) =
  writeFile(bundleDir / ExportManifestName, canonicalJsonString(man) & "\n")

proc removeInventoryLine(bundleDir, name: string) =
  let path = bundleDir / ExportInventoryName
  var kept: seq[string] = @[]
  for line in readFile(path).splitLines():
    if line.len > 0 and line != name:
      kept.add line
  writeFile(path, kept.join("\n") & "\n")

suite "admission evidence export — ax cert export / verify-export":

  var tmpRoot: string

  setup:
    tmpRoot = getTempDir() / "ax_cert_export_test_" & $getCurrentProcessId()
    removeDir(tmpRoot)
    createDir(tmpRoot)

  teardown:
    removeDir(tmpRoot)

  test "golden: export PASS with complete projection; verify-export PASS":
    let src = makeGoldenVault(tmpRoot)
    let outDir = tmpRoot / "out"
    let exp = exportToDir(src, outDir)
    check exp.ok
    check exp.certCount == 1
    check exp.digest.len == 64

    let man = loadManifest(outDir / "vault")
    check man["schema"].getStr("") == ExportSchema
    let verified = man["entries"][0]
    check verified["certificateFile"].getStr("") == KeyA & ".json"
    check verified["certificateSha256"].getStr("") ==
      sha256Hex($uapCert(KeyA, "src/x.nim", "f", "certGreen",
        "fixture_theorem", %["propext", "Quot.sound"]))
    check verified["recomputedStatus"].getStr("") == "certGreen"
    check verified["theoremIdentity"].getStr("") == "fixture_theorem"
    check verified["axiomObservation"]["status"].getStr("") == "observed"
    check verified["axiomObservation"]["names"].len == 2
    let candidate = man["entries"][1]
    check candidate["certificateFile"].kind == JNull
    check candidate["recomputedStatus"].kind == JNull
    check candidate["axiomObservation"]["status"].getStr("") == "not-applicable"

    let ver = verifyBundle(outDir / "vault")
    check ver.ok
    check ver.entryCount == 2
    check ver.bodiesPresent
    check ver.digest == exp.digest
    check ver.closure == "not-claimed"

  test "exporter determinism: same vault exported twice → identical digest and bytes":
    let src = makeGoldenVault(tmpRoot)
    let e1 = exportToDir(src, tmpRoot / "out1")
    let e2 = exportToDir(src, tmpRoot / "out2")
    check e1.ok and e2.ok
    check e1.digest == e2.digest
    check readFile(tmpRoot / "out1" / "vault" / ExportManifestName) ==
      readFile(tmpRoot / "out2" / "vault" / ExportManifestName)
    check readFile(tmpRoot / "out1" / "vault" / ExportInventoryName) ==
      readFile(tmpRoot / "out2" / "vault" / ExportInventoryName)
    check readFile(tmpRoot / "out1" / "vault" / (KeyA & ".json")) ==
      readFile(tmpRoot / "out2" / "vault" / (KeyA & ".json"))

  test "lookup is (modulePath,functionName), not manifest irHash (§2.2a)":
    # Golden vault: manifest irHash = KeyB, body CAS key = KeyA.
    let exp = exportToDir(makeGoldenVault(tmpRoot), tmpRoot / "out")
    check exp.ok
    check loadManifest(tmpRoot / "out" / "vault")["entries"][0][
      "certificateFile"].getStr("") == KeyA & ".json"

  test "ambiguous certificate identity → CERT_INVENTORY_MISMATCH":
    let src = tmpRoot / "vault-src"
    createDir(src)
    discard writeBody(src, uapCert(KeyA, "src/x.nim", "f", "certGreen",
      "fixture_theorem", %["propext"]))
    discard writeBody(src, uapCert(KeyD, "src/x.nim", "f", "certGreen",
      "fixture_theorem2", %["propext"]))
    writeRuntimeManifest(src, @[manifestEntry("src/x.nim", "f", "certGreen", KeyB)])
    let exp = exportToDir(src, tmpRoot / "out")
    check not exp.ok
    check "CERT_INVENTORY_MISMATCH" in exp.codes

  test "CAS key != basename → CERT_INVENTORY_MISMATCH":
    let src = tmpRoot / "vault-src"
    createDir(src)
    writeFile(src / (KeyD & ".json"), $uapCert(KeyA, "src/x.nim", "f",
      "certGreen", "fixture_theorem", %["propext"]))
    writeRuntimeManifest(src, @[manifestEntry("src/x.nim", "f", "certGreen", KeyB)])
    let exp = exportToDir(src, tmpRoot / "out")
    check not exp.ok
    check "CERT_INVENTORY_MISMATCH" in exp.codes

  test "verified entry without body → CERT_BODY_MISSING":
    let src = tmpRoot / "vault-src"
    createDir(src)
    writeRuntimeManifest(src, @[manifestEntry("src/x.nim", "f", "certGreen", KeyB)])
    let exp = exportToDir(src, tmpRoot / "out")
    check not exp.ok
    check "CERT_BODY_MISSING" in exp.codes

  test "non-empty output dir → export fails (residue guard)":
    let src = makeGoldenVault(tmpRoot)
    createDir(tmpRoot / "out" / "vault")
    writeFile(tmpRoot / "out" / "vault" / "leftover.txt", "residue")
    let exp = exportToDir(src, tmpRoot / "out")
    check not exp.ok
    check "CERT_INVENTORY_MISMATCH" in exp.codes

  test "empty axiomsUsed is observed (kernel-pure), names = []":
    let src = tmpRoot / "vault-src"
    createDir(src)
    discard writeBody(src, uapCert(KeyA, "src/x.nim", "f", "certGreen",
      "fixture_theorem", %[]))
    writeRuntimeManifest(src, @[manifestEntry("src/x.nim", "f", "certGreen", KeyB)])
    let exp = exportToDir(src, tmpRoot / "out")
    check exp.ok
    let e = loadManifest(tmpRoot / "out" / "vault")["entries"][0]
    check e["axiomObservation"]["status"].getStr("") == "observed"
    check e["axiomObservation"]["names"].len == 0
    check verifyBundle(tmpRoot / "out" / "vault").ok

  test "synthetic subject-continuity body without axiomsUsed → AXIOM_OBSERVATION_MISSING":
    let src = tmpRoot / "vault-src"
    createDir(src)
    var body = %*{
      "kind": "subject-continuity",
      "modulePath": "src/s.nim",
      "functionName": "s",
      "status": "certGreen",
      "solverStatus": "unsat",
      "kernel": true,
      "solverMeta": {"leanCompilerVerified": true},
      "subjectId": KeyE,
      "leanSource": "theorem kc : True := trivial",
      "leanProposition": "True"
    }
    writeFile(src / (KeyE & ".json"), $body)
    writeRuntimeManifest(src, @[manifestEntry("src/s.nim", "s", "certGreen", KeyB)])
    let exp = exportToDir(src, tmpRoot / "out")
    check not exp.ok
    check "AXIOM_OBSERVATION_MISSING" in exp.codes

  test "stale inventory (body deleted) → CERT_INVENTORY_MISMATCH":
    let exp = exportToDir(makeGoldenVault(tmpRoot), tmpRoot / "out")
    check exp.ok
    removeFile(tmpRoot / "out" / "vault" / (KeyA & ".json"))
    let ver = verifyBundle(tmpRoot / "out" / "vault")
    check not ver.ok
    check ver.reasonCode == "CERT_INVENTORY_MISMATCH"

  test "extra file in export set → CERT_INVENTORY_MISMATCH":
    let exp = exportToDir(makeGoldenVault(tmpRoot), tmpRoot / "out")
    check exp.ok
    writeFile(tmpRoot / "out" / "vault" / "notes.txt", "extra")
    let ver = verifyBundle(tmpRoot / "out" / "vault")
    check not ver.ok
    check ver.reasonCode == "CERT_INVENTORY_MISMATCH"

  test "verified entry without body reference (consistent inventory) → CERT_BODY_MISSING":
    let exp = exportToDir(makeGoldenVault(tmpRoot), tmpRoot / "out")
    check exp.ok
    let bundle = tmpRoot / "out" / "vault"
    removeFile(bundle / (KeyA & ".json"))
    removeInventoryLine(bundle, KeyA & ".json")
    var man = loadManifest(bundle)
    let e = man["entries"][0]
    e["certificateFile"] = newJNull()
    e["certificateSha256"] = newJNull()
    e["recomputedStatus"] = newJNull()
    e["theoremIdentity"] = newJNull()
    e["axiomObservation"]["status"] = %"not-applicable"
    e["axiomObservation"]["names"] = newJNull()
    saveManifest(bundle, man)
    let ver = verifyBundle(bundle)
    check not ver.ok
    check ver.reasonCode == "CERT_BODY_MISSING"

  test "recomputedStatus projection tampered → CERT_STATUS_MISMATCH":
    let exp = exportToDir(makeGoldenVault(tmpRoot), tmpRoot / "out")
    check exp.ok
    let bundle = tmpRoot / "out" / "vault"
    var man = loadManifest(bundle)
    man["entries"][0]["recomputedStatus"] = %"certLeanVerified"
    saveManifest(bundle, man)
    let ver = verifyBundle(bundle)
    check not ver.ok
    check ver.reasonCode == "CERT_STATUS_MISMATCH"

  test "status string promoted to verified without evidence → CERT_STATUS_MISMATCH":
    let src = tmpRoot / "vault-src"
    createDir(src)
    # Z3-only evidence (no Lean): recomputes to certZ3Candidate, never certGreen.
    var body = %*{
      "modulePath": "src/x.nim",
      "functionName": "f",
      "status": "certZ3Candidate",
      "solverStatus": "unsat",
      "kernel": false,
      "solverMeta": {"leanCompilerVerified": false},
      "irHash": KeyA,
      "smtlib2": "(assert true)"
    }
    discard writeBody(src, body)
    writeRuntimeManifest(src, @[manifestEntry("src/x.nim", "f", "certZ3Candidate", KeyB)])
    let exp = exportToDir(src, tmpRoot / "out")
    check exp.ok
    let bundle = tmpRoot / "out" / "vault"
    var man = loadManifest(bundle)
    man["entries"][0]["status"] = %"certGreen"
    saveManifest(bundle, man)
    let ver = verifyBundle(bundle)
    check not ver.ok
    check ver.reasonCode == "CERT_STATUS_MISMATCH"

  test "body bytes tampered → CERT_DIGEST_MISMATCH":
    let exp = exportToDir(makeGoldenVault(tmpRoot), tmpRoot / "out")
    check exp.ok
    let bodyPath = tmpRoot / "out" / "vault" / (KeyA & ".json")
    writeFile(bodyPath, readFile(bodyPath) & " ")
    let ver = verifyBundle(tmpRoot / "out" / "vault")
    check not ver.ok
    check ver.reasonCode == "CERT_DIGEST_MISMATCH"

  test "certificateSetDigest tampered → CERT_SET_DIGEST_MISMATCH":
    let exp = exportToDir(makeGoldenVault(tmpRoot), tmpRoot / "out")
    check exp.ok
    let bundle = tmpRoot / "out" / "vault"
    var man = loadManifest(bundle)
    man["certificateSetDigest"] = %KeyE
    saveManifest(bundle, man)
    let ver = verifyBundle(bundle)
    check not ver.ok
    check ver.reasonCode == "CERT_SET_DIGEST_MISMATCH"

  test "certificateSetDigest absent → CERT_SET_DIGEST_ABSENT":
    let exp = exportToDir(makeGoldenVault(tmpRoot), tmpRoot / "out")
    check exp.ok
    let bundle = tmpRoot / "out" / "vault"
    var man = loadManifest(bundle)
    man.delete("certificateSetDigest")
    saveManifest(bundle, man)
    let ver = verifyBundle(bundle)
    check not ver.ok
    check ver.reasonCode == "CERT_SET_DIGEST_ABSENT"

  test "axiom observation removed with recomputed lower digests → AXIOM_OBSERVATION_MISSING":
    let exp = exportToDir(makeGoldenVault(tmpRoot), tmpRoot / "out")
    check exp.ok
    let bundle = tmpRoot / "out" / "vault"
    let bodyPath = bundle / (KeyA & ".json")
    var body = parseJson(readFile(bodyPath))
    body.delete("axiomsUsed")
    writeFile(bodyPath, $body)
    var man = loadManifest(bundle)
    let e = man["entries"][0]
    e["certificateSha256"] = %sha256Hex(readFile(bodyPath))
    e["axiomObservation"]["status"] = %"not-observed"
    e["axiomObservation"]["names"] = newJNull()
    man["certificateSetDigest"] = %recomputeSetDigest(man)
    saveManifest(bundle, man)
    let ver = verifyBundle(bundle)
    check not ver.ok
    check ver.reasonCode == "AXIOM_OBSERVATION_MISSING"

  test "axiomObservation names projection tampered → CERT_PROJECTION_MISMATCH":
    let exp = exportToDir(makeGoldenVault(tmpRoot), tmpRoot / "out")
    check exp.ok
    let bundle = tmpRoot / "out" / "vault"
    var man = loadManifest(bundle)
    man["entries"][0]["axiomObservation"]["names"] = %["fake"]
    saveManifest(bundle, man)
    let ver = verifyBundle(bundle)
    check not ver.ok
    check ver.reasonCode == "CERT_PROJECTION_MISMATCH"

  test "entry without body carrying a body projection → CERT_PROJECTION_MISMATCH":
    let exp = exportToDir(makeGoldenVault(tmpRoot), tmpRoot / "out")
    check exp.ok
    let bundle = tmpRoot / "out" / "vault"
    var man = loadManifest(bundle)
    let e = man["entries"][1]  # certZ3Candidate, certificateFile = null
    e["certificateSha256"] = %KeyE
    saveManifest(bundle, man)
    let ver = verifyBundle(bundle)
    check not ver.ok
    check ver.reasonCode == "CERT_PROJECTION_MISMATCH"

  test "closure mode without journal → environmentError (exit 2), never PASS":
    # Closure runs only after isDeepVerified: the fixture must carry a valid
    # fingerprint/sourceHash/identityDigest so the first failing stage is the
    # journal binding, not an earlier integrity stage.
    let projectRoot = tmpRoot / "subject"
    createDir(projectRoot / "src")
    let sourceContent = "proc fx(): int = 1\n"
    writeFile(projectRoot / "src" / "x.nim", sourceContent)
    var body = %*{
      "modulePath": "src/x.nim",
      "functionName": "f",
      "status": "certGreen",
      "solverStatus": "unsat",
      "kernel": true,
      "solverMeta": {"leanCompilerVerified": true},
      "irHash": KeyA,
      "leanSource": "theorem fixture_theorem : True := trivial",
      "leanProposition": "True",
      "smtlib2": "",
      "axiomsUsed": ["propext", "Quot.sound"]
    }
    body["sourceHash"] = %computeStableSourceFingerprint(sourceContent)
    body["fingerprint"] = %computeVerificationFingerprint(KeyA, "True")
    body["identityDigest"] = %v3IdentityFromJson(body)
    let src = tmpRoot / "vault-src"
    createDir(src)
    discard writeBody(src, body)
    writeRuntimeManifest(src, @[manifestEntry("src/x.nim", "f", "certGreen", KeyB)])
    let exp = exportToDir(src, tmpRoot / "out")
    check exp.ok
    let ver = verifyBundle(tmpRoot / "out" / "vault", closureMode = true,
      projectRoot = projectRoot)
    check not ver.ok
    check ver.environmentError
    check ver.reasonCode == "CERT_INTEGRITY_FAILED"
    check ver.closure == "executed"

  test "scoped export: declared target only; non-declared verified row disclosed, never claimed":
    let src = tmpRoot / "vault-src"
    createDir(src)
    discard writeBody(src, uapCert(KeyA, "src/x.nim", "f", "certGreen",
      "fixture_theorem", %["propext"]))
    writeRuntimeManifest(src, @[
      manifestEntry("src/x.nim", "f", "certGreen", KeyB),
      manifestEntry("json_rpc/errors.nim", "new_errclass_control_02",
        "certGreen", KeyC)
    ])
    let exp = exportToDir(src, tmpRoot / "out", @["src/x.nim::f"])
    check exp.ok
    check exp.certCount == 1
    let bundle = tmpRoot / "out" / "vault"
    let man = loadManifest(bundle)
    check man["scope"]["targets"].len == 1
    check man["scope"]["targets"][0].getStr == "src/x.nim::f"
    check man["outOfScope"].len == 1
    check man["outOfScope"][0]["modulePath"].getStr == "json_rpc/errors.nim"
    check man["outOfScope"][0]["functionName"].getStr == "new_errclass_control_02"
    check man["outOfScope"][0]["reason"].getStr == "not-declared"
    check man["outOfScope"][0]["certificateFile"].kind == JNull
    let ver = verifyBundle(bundle, declaredTargets = @["src/x.nim::f"])
    check ver.ok
    # Determinism: identical scope + inputs → identical digest and bytes.
    let exp2 = exportToDir(src, tmpRoot / "out2", @["src/x.nim::f"])
    check exp2.ok
    check exp2.digest == exp.digest

  test "scoped export: declared target absent from the vault → CERT_INVENTORY_MISMATCH":
    let src = makeGoldenVault(tmpRoot)
    let exp = exportToDir(src, tmpRoot / "out", @["src/x.nim::missing"])
    check not exp.ok
    check "CERT_INVENTORY_MISMATCH" in exp.codes

  test "scoped verify: bundle scope != declared set → CERT_SCOPE_MISMATCH":
    let src = tmpRoot / "vault-src"
    createDir(src)
    discard writeBody(src, uapCert(KeyA, "src/x.nim", "f", "certGreen",
      "fixture_theorem", %["propext"]))
    writeRuntimeManifest(src, @[manifestEntry("src/x.nim", "f", "certGreen", KeyB)])
    let exp = exportToDir(src, tmpRoot / "out", @["src/x.nim::f"])
    check exp.ok
    let ver = verifyBundle(tmpRoot / "out" / "vault",
      declaredTargets = @["src/x.nim::other"])
    check not ver.ok
    check ver.reasonCode == "CERT_SCOPE_MISMATCH"

  test "scoped verify: declared target not a verified claim → CERT_STATUS_MISMATCH":
    let src = tmpRoot / "vault-src"
    createDir(src)
    var z3Body = %*{
      "modulePath": "src/x.nim",
      "functionName": "g",
      "status": "certZ3Candidate",
      "solverStatus": "unsat",
      "kernel": false,
      "solverMeta": {"leanCompilerVerified": false},
      "irHash": KeyA,
      "smtlib2": "(assert true)"
    }
    discard writeBody(src, z3Body)
    writeRuntimeManifest(src, @[manifestEntry("src/x.nim", "g", "certZ3Candidate", KeyB)])
    let exp = exportToDir(src, tmpRoot / "out", @["src/x.nim::g"])
    check exp.ok
    let ver = verifyBundle(tmpRoot / "out" / "vault",
      declaredTargets = @["src/x.nim::g"])
    check not ver.ok
    check ver.reasonCode == "CERT_STATUS_MISMATCH"

  test "scoped export: declared target with zero bodies → CERT_NO_BODY_FOR_TARGET":
    let src = makeGoldenVault(tmpRoot)
    let exp = exportToDir(src, tmpRoot / "out", @["src/x.nim::g"])
    check not exp.ok
    check "CERT_NO_BODY_FOR_TARGET" in exp.codes
    check not dirExists(tmpRoot / "out" / "vault")
    let src2 = tmpRoot / "vault-src2"
    createDir(src2)
    writeRuntimeManifest(src2, @[manifestEntry("src/x.nim", "f", "certGreen", KeyB)])
    let exp2 = exportToDir(src2, tmpRoot / "out2", @["src/x.nim::f"])
    check not exp2.ok
    check "CERT_NO_BODY_FOR_TARGET" in exp2.codes

  test "unscoped export: zero certificate bodies -> CERT_NO_BODY_FOR_TARGET (fail-closed)":
    # The measured #1761 residual: a vault whose manifest entry names the
    # examined symbol while the body names the carrier; with the carrierName
    # mapping cleared the identity lookup ends with zero bodies. Without a
    # restated scope this used to return PASS / certificateCount=0.
    let src = tmpRoot / "vault-src"
    createDir(src)
    discard writeBody(src, disproofCert(KeyA, "src/x.nim", "carrier_fn"))
    writeRuntimeManifest(src, @[
      manifestEntry("src/x.nim", "examined_fn", "certRed", KeyB)
    ])
    let exp = exportToDir(src, tmpRoot / "out")
    check not exp.ok
    check "CERT_NO_BODY_FOR_TARGET" in exp.codes
    check not dirExists(tmpRoot / "out" / "vault")
    # Same input with the target restated is also fail-closed (unchanged).
    let expScoped = exportToDir(src, tmpRoot / "out2", @["src/x.nim::examined_fn"])
    check not expScoped.ok
    check "CERT_NO_BODY_FOR_TARGET" in expScoped.codes

  test "unscoped export: empty manifest -> CERT_NO_BODY_FOR_TARGET (fail-closed)":
    let src = tmpRoot / "vault-src"
    createDir(src)
    writeRuntimeManifest(src, @[])
    let exp = exportToDir(src, tmpRoot / "out")
    check not exp.ok
    check "CERT_NO_BODY_FOR_TARGET" in exp.codes
    check not dirExists(tmpRoot / "out" / "vault")

  test "verify-export: a bundle carrying zero certificate bodies fails closed":
    # A structurally consistent bundle whose manifest has zero entries
    # (certificateSetDigest over the empty certificate array) is not a claim.
    let bundle = tmpRoot / "empty-bundle"
    createDir(bundle)
    var digestInput = newJObject()
    digestInput["schema"] = %ExportSetSchema
    digestInput["certificates"] = newJArray()
    let emptyDigest = sha256Hex(canonicalJsonString(digestInput))
    let man = %*{
      "schema": ExportSchema,
      "version": 3,
      "certificateSetDigest": emptyDigest,
      "entries": []
    }
    writeFile(bundle / ExportManifestName, canonicalJsonString(man) & "\n")
    var names = @[ExportManifestName, ExportInventoryName]
    names.sort(proc(a, b: string): int = cmp(a, b))
    writeFile(bundle / ExportInventoryName, names.join("\n") & "\n")
    let ver = verifyBundle(bundle)
    check not ver.ok
    check ver.reasonCode == "CERT_NO_BODY_FOR_TARGET"
    check not ver.bodiesPresent

  test "carrier identity (examined target + carrierName) resolves body and verifies PASS":
    let src = tmpRoot / "vault-src"
    createDir(src)
    discard writeBody(src, disproofCert(KeyA, "src/x.nim", "carrier_fn"))
    writeRuntimeManifest(src, @[
      manifestEntry("src/x.nim", "examined_fn", "certRed", KeyB, "carrier_fn")
    ])
    let exp = exportToDir(src, tmpRoot / "out", @["src/x.nim::examined_fn"])
    check exp.ok
    check exp.certCount == 1
    let bundle = tmpRoot / "out" / "vault"
    check fileExists(bundle / (KeyA & ".json"))
    let man = loadManifest(bundle)
    check man["scope"]["targets"][0].getStr == "src/x.nim::examined_fn"
    check man["entries"][0]["functionName"].getStr == "examined_fn"
    check man["entries"][0]["carrierName"].getStr == "carrier_fn"
    check man["entries"][0]["certificateFile"].getStr == KeyA & ".json"
    let ver = verifyBundle(bundle,
      declaredTargets = @["src/x.nim::examined_fn"])
    check ver.ok
    check ver.entryCount == 1
    check ver.bodiesPresent

  test "carrier identity: claim identity mismatch fails closed":
    let src = tmpRoot / "vault-src"
    createDir(src)
    var body = disproofCert(KeyA, "src/x.nim", "carrier_fn")
    body["claim"]["functionName"] = %"unmapped_fn"
    discard writeBody(src, body)
    writeRuntimeManifest(src, @[
      manifestEntry("src/x.nim", "examined_fn", "certRed", KeyB, "carrier_fn")
    ])
    let exp = exportToDir(src, tmpRoot / "out", @["src/x.nim::examined_fn"])
    check not exp.ok
    check "CERT_INVENTORY_MISMATCH" in exp.codes

  test "scoped verify: certRed body with invalid witness → CERT_STATUS_MISMATCH":
    let src = tmpRoot / "vault-src"
    createDir(src)
    discard writeBody(src, disproofCert(KeyA, "src/x.nim", "carrier_fn"))
    writeRuntimeManifest(src, @[
      manifestEntry("src/x.nim", "examined_fn", "certRed", KeyB, "carrier_fn")
    ])
    let exp = exportToDir(src, tmpRoot / "out", @["src/x.nim::examined_fn"])
    check exp.ok
    let bundle = tmpRoot / "out" / "vault"
    let bodyPath = bundle / (KeyA & ".json")
    var body = parseJson(readFile(bodyPath))
    body["status"] = %"certZ3Candidate"
    writeFile(bodyPath, $body)
    var man = loadManifest(bundle)
    let e = man["entries"][0]
    e["certificateSha256"] = %sha256Hex(readFile(bodyPath))
    man["certificateSetDigest"] = %recomputeSetDigest(man)
    saveManifest(bundle, man)
    let ver = verifyBundle(bundle,
      declaredTargets = @["src/x.nim::examined_fn"])
    check not ver.ok
    check ver.reasonCode == "CERT_STATUS_MISMATCH"

  test "scoped verify: declared body removed with consistent inventory → CERT_BODY_MISSING":
    let src = tmpRoot / "vault-src"
    createDir(src)
    discard writeBody(src, uapCert(KeyA, "src/x.nim", "f", "certGreen",
      "fixture_theorem", %["propext"]))
    writeRuntimeManifest(src, @[manifestEntry("src/x.nim", "f", "certGreen", KeyB)])
    let exp = exportToDir(src, tmpRoot / "out", @["src/x.nim::f"])
    check exp.ok
    let bundle = tmpRoot / "out" / "vault"
    removeFile(bundle / (KeyA & ".json"))
    removeInventoryLine(bundle, KeyA & ".json")
    var man = loadManifest(bundle)
    let e = man["entries"][0]
    e["certificateFile"] = newJNull()
    e["certificateSha256"] = newJNull()
    e["recomputedStatus"] = newJNull()
    e["theoremIdentity"] = newJNull()
    e["axiomObservation"]["status"] = %"not-applicable"
    e["axiomObservation"]["names"] = newJNull()
    saveManifest(bundle, man)
    let ver = verifyBundle(bundle, declaredTargets = @["src/x.nim::f"])
    check not ver.ok
    check ver.reasonCode == "CERT_BODY_MISSING"

  test "CLI: --proposals drives scope; malformed proposals exits 2":
    let src = tmpRoot / "vault-src"
    createDir(src)
    discard writeBody(src, uapCert(KeyA, "src/x.nim", "f", "certGreen",
      "fixture_theorem", %["propext"]))
    writeRuntimeManifest(src, @[manifestEntry("src/x.nim", "f", "certGreen", KeyB)])
    let props = tmpRoot / "proposals.json"
    writeFile(props, """{"schema_version":2,"propositions":[{"target":"src/x.nim::f"}]}""")
    check runCertExportCli(@["--vault", src, "--out", tmpRoot / "out",
      "--proposals", props, "--json"]) == 0
    check runCertVerifyExportCli(@["--bundle", tmpRoot / "out" / "vault",
      "--proposals", props, "--json"]) == 0
    writeFile(props, """{"schema_version":2,"propositions":[]}""")
    check runCertExportCli(@["--vault", src, "--out", tmpRoot / "out2",
      "--proposals", props, "--json"]) == 2

  test "CLI: export exits 0 on PASS; usage error exits 2":
    let src = makeGoldenVault(tmpRoot)
    check runCertExportCli(@["--vault", src, "--out", tmpRoot / "out",
      "--json"]) == 0
    check runCertVerifyExportCli(@["--bundle", tmpRoot / "out" / "vault",
      "--json"]) == 0
    check runCertExportCli(@["--json"]) == 2
    check runCertVerifyExportCli(@[]) == 2

suite "certificate vault identity (#1731) - export CAS key and dual-read":

  proc freshRoot(name: string): string =
    result = getTempDir() / ("ax_cert_export_1731_" & name & "_" & $getCurrentProcessId())
    removeDir(result)
    createDir(result)

  const SharedBody = KeyA
  const ModA = "src/targets_a.rs"
  const FnA = "crate::targets::ALPHA"
  const ModB = "src/targets_b.rs"
  const FnB = "crate::targets::BETA"

  proc markedBody(irHash, modulePath, functionName, proposition, leanName: string;
                  axioms: JsonNode): JsonNode =
    ## A #1731 vault-key-contract body: it declares certvault-v1 and the
    ## composite key H(irHash || modulePath || functionName).
    result = uapCert(irHash, modulePath, functionName, "certGreen", leanName, axioms)
    result["leanProposition"] = %proposition
    result["certificateVaultContract"] = %CertificateVaultKeyContractV1
    result["certificateVaultKey"] = %certificateVaultKeyForTarget(
      irHash, modulePath, functionName)

  test "two targets sharing one canonical body hash export as two distinct certificate files and verify":
    let base = freshRoot("vault-collide")
    let src = base / "vault-src"
    createDir(src)
    let bodyA = markedBody(SharedBody, ModA, FnA, "(ALPHA = 32)",
      "alpha_32", %["propext"])
    let bodyB = markedBody(SharedBody, ModB, FnB, "(BETA = 32)",
      "beta_32", %["propext"])
    let keyA = certificateVaultKeyForTarget(SharedBody, ModA, FnA)
    let keyB = certificateVaultKeyForTarget(SharedBody, ModB, FnB)
    check keyA != keyB
    check bodyA["irHash"].getStr() == bodyB["irHash"].getStr()
    writeFile(src / (keyA & ".json"), $bodyA)
    writeFile(src / (keyB & ".json"), $bodyB)
    writeRuntimeManifest(src, @[
      manifestEntry(ModA, FnA, "certGreen", SharedBody),
      manifestEntry(ModB, FnB, "certGreen", SharedBody)
    ])
    let outRoot = base / "out"
    let exp = exportToDir(src, outRoot)
    check exp.ok
    if not exp.ok: echo "export codes: ", exp.codes, " detail: ", exp.detail
    check exp.certCount == 2
    let bundle = outRoot / "vault"
    check fileExists(bundle / (keyA & ".json"))
    check fileExists(bundle / (keyB & ".json"))
    check not fileExists(bundle / (SharedBody & ".json"))
    let man = loadManifest(bundle)
    var files: seq[string] = @[]
    for e in man["entries"]:
      if e["certificateFile"].kind == JString:
        files.add e["certificateFile"].getStr()
    check (keyA & ".json") in files
    check (keyB & ".json") in files
    let ver = verifyBundle(bundle)
    check ver.ok
    if not ver.ok: echo "verify reason: ", ver.reasonCode, " ", ver.detail

  test "a marker-bearing body under the legacy irHash name is refused by export (fail-closed)":
    let base = freshRoot("vault-marked-legacy")
    let src = base / "vault-src"
    createDir(src)
    let bodyA = markedBody(SharedBody, ModA, FnA, "(ALPHA = 32)",
      "alpha_32", %["propext"])
    # New-contract body at the legacy `<irHash>.json` address: the CAS key
    # expects the composite name, so export must fail closed.
    writeFile(src / (SharedBody & ".json"), $bodyA)
    writeRuntimeManifest(src, @[
      manifestEntry(ModA, FnA, "certGreen", SharedBody)])
    let exp = exportToDir(src, base / "out")
    check not exp.ok
    check "CERT_INVENTORY_MISMATCH" in exp.codes
    check "CAS key" in exp.detail

  test "a legacy body (no vault-key marker) at its irHash name still exports and verifies (dual-read)":
    let base = freshRoot("vault-legacy-read")
    let src = base / "vault-src"
    createDir(src)
    let legacy = uapCert(SharedBody, ModA, FnA, "certGreen",
      "alpha_32", %["propext"])
    legacy["leanProposition"] = %"(ALPHA = 32)"
    writeFile(src / (SharedBody & ".json"), $legacy)
    writeRuntimeManifest(src, @[
      manifestEntry(ModA, FnA, "certGreen", SharedBody)])
    let outRoot = base / "out"
    let exp = exportToDir(src, outRoot)
    check exp.ok
    if not exp.ok: echo "export codes: ", exp.codes, " detail: ", exp.detail
    let ver = verifyBundle(outRoot / "vault")
    check ver.ok
    if not ver.ok: echo "verify reason: ", ver.reasonCode, " ", ver.detail

  test "a legacy body cannot be substituted for another target through a manifest row alone":
    # The body says target A (modulePath/functionName in the body); the
    # manifest claims target B at the same shared body hash. Export indexes
    # by modulePath::functionName and must not match B to A's body.
    let base = freshRoot("vault-cross-target")
    let src = base / "vault-src"
    createDir(src)
    let legacyA = uapCert(SharedBody, ModA, FnA, "certGreen",
      "alpha_32", %["propext"])
    legacyA["leanProposition"] = %"(ALPHA = 32)"
    writeFile(src / (SharedBody & ".json"), $legacyA)
    writeRuntimeManifest(src, @[
      manifestEntry(ModB, FnB, "certGreen", SharedBody)])
    let exp = exportToDir(src, base / "out")
    check not exp.ok
    check "CERT_BODY_MISSING" in exp.codes
