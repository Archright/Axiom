## Lane definition and subject binding instantiation (#1175) -- unit contract.
##
## Covers the separated reusable lane definition (`axiom.lane-definition.v1`),
## the subject-bound record (`axiom.lane-binding.v1` carrying a declared
## `axiom.subject-binding.v1` and an explicit `axiom.adoption-record.v1`), the
## deterministic instance identity (`axiom.lane-instance.v1`), composed-lane
## per-claim identity, closed fail-closed reasons, a language-neutral Rust
## binding, and the unchanged committed ticket-wait subject-pinned spec.

import std/[json, os, strutils, unittest]
import ../../src/core/crypto/hash_kernel
import ../../src/core/results
import ../../src/core/trusted/specification_artifact
import ../../src/core/utils/repo_root
import ../../src/cli/external_subject_registry
import ../../src/cli/lane_definition
import ../../src/infrastructure/external_ir_materializer

const
  testRoot = repoRootConst()
  lanePath = testRoot / "config" / "lane" / "ticket_wait_truncation.lane.json"
  bindingAPath = testRoot / "config" / "lane" / "bindings" /
    "ticket_wait_583f2c2e.binding.json"
  bindingBPath = testRoot / "config" / "lane" / "bindings" /
    "ticket_wait_9c69e6c1.binding.json"
  ticketSpecPath = testRoot / "config" / "spec" /
    "nim_libp2p_ticket_wait_truncation.json"
  commitA = "583f2c2e0bb005a82af40eed73d1dbb6ea798227"
  commitB = "9c69e6c1f80e22d97d8899cc15fd7d603e6ce524"
  ticketBlob = "7c1b88438bc7d1dd7fa6eedff3957961f4c61e45c57fb0d4770f0ced33b7e9b6"
  laneDigestGold = "957cf4850a29cda93df7499a04118345c409e9ff24e1a3b617987d375915032e"
  laneSpecGold = "81c7d84bb9a96498dc21bda5fa49e0f66390758d2b82f252547ea750f213a5e9"

proc loadJson(path: string): JsonNode =
  parseJson(readFile(path))

proc laneDef(): JsonNode =
  loadJson(lanePath)

proc bindingA(): JsonNode =
  loadJson(bindingAPath)

proc bindingB(): JsonNode =
  loadJson(bindingBPath)

proc freshAdoption(defNode, binding: JsonNode; adoptedAt, basis: string): JsonNode =
  result = binding.copy()
  result["adoptionRecord"]["adoptedSpecHash"] = %laneDefinitionSpecIdentity(defNode)
  result["adoptionRecord"]["subjectBindingDigest"] =
    %declaredSubjectBindingDigest(result["subjectBinding"])
  result["adoptionRecord"]["adoptedAt"] = %adoptedAt
  result["adoptionRecord"]["basis"] = %basis

suite "lane definition and subject binding instantiation (#1175)":
  test "committed lane definition is valid and its law identity matches the committed ticket-wait spec":
    let defNode = laneDef()
    check laneDefinitionProblem(defNode) == ""
    check laneDefinitionDigest(defNode) == laneDigestGold
    check laneDefinitionSpecIdentity(defNode) == laneSpecGold
    let specDoc = loadJson(ticketSpecPath)
    let specRes = explicitSpecFromOverlay(specDoc)
    check specRes.isOk
    check laneDefinitionSpecIdentity(defNode) == specRes.get.specIdentity
    check defNode["canonicalSpecIR"] == specDoc["canonicalSpecIR"]
    check defNode["ruleId"].getStr("") == specDoc["ruleId"].getStr("")
    check defNode["ruleVersion"].getStr("") == specDoc["ruleVersion"].getStr("")
    check defNode["specOrigin"].getStr("") == specDoc["specOrigin"].getStr("")
    for capability in ExternalSubjectCapability:
      var candidate = defNode.copy()
      candidate["laneFamily"] = %($capability)
      check laneDefinitionProblem(candidate) == ""
    let b = bindingA()
    check b["subjectBinding"]["commit"].getStr("") ==
      specDoc["subject"]["commit"].getStr("")
    check b["subjectBinding"]["modules"][0]["module"].getStr("") ==
      specDoc["subject"]["module"].getStr("")
    check b["subjectBinding"]["modules"][0]["blobSha256"].getStr("") ==
      specDoc["subject"]["blobSha256"].getStr("")
    check b["subjectBinding"]["modules"][0]["symbols"][0]["name"].getStr("") ==
      "toBytes"
    check b["subjectBinding"]["modules"][0]["symbols"][0]["sourceLines"].getStr("") ==
      "177-187"
    let regRes = loadExternalSubjectRegistry()
    check regRes.isOk
    check regRes.get().entries.len == 9

  test "one lane definition instantiates on two commits with only the binding changed and explicit re-adoption":
    let defNode = laneDef()
    let a = bindingA()
    let b = bindingB()
    check laneBindingProblem(defNode, a) == ""
    check laneBindingProblem(defNode, b) == ""
    let ia = instantiateLane(defNode, a)
    let ib = instantiateLane(defNode, b)
    check ia["status"].getStr("") == "INSTANTIATED"
    check ib["status"].getStr("") == "INSTANTIATED"
    check ia["laneDefinitionDigest"].getStr("") == laneDefinitionDigest(defNode)
    check ib["laneDefinitionDigest"].getStr("") == laneDefinitionDigest(defNode)
    check ia["specIdentity"].getStr("") == ib["specIdentity"].getStr("")
    check ia["laneId"].getStr("") == "ticket-wait-signing-law"
    check ia["laneFamily"].getStr("") == "ticket-wait"
    check ia["subject"]["commit"].getStr("") == commitA
    check ib["subject"]["commit"].getStr("") == commitB
    check ia["subject"]["modules"][0]["blobSha256"].getStr("") == ticketBlob
    check ib["subject"]["modules"][0]["blobSha256"].getStr("") == ticketBlob
    check ia["subjectBindingDigest"].getStr("") != ib["subjectBindingDigest"].getStr("")
    check ia["adoptionRecordDigest"].getStr("") != ib["adoptionRecordDigest"].getStr("")
    check ia["instanceDigest"].getStr("") != ib["instanceDigest"].getStr("")
    check ia["subjectBindingDigest"].getStr("") ==
      declaredSubjectBindingDigest(a["subjectBinding"])
    check ib["subjectBindingDigest"].getStr("") ==
      declaredSubjectBindingDigest(b["subjectBinding"])
    check a["laneDefinitionDigest"].getStr("") ==
      b["laneDefinitionDigest"].getStr("")
    check a["subjectBinding"]["commit"].getStr("") !=
      b["subjectBinding"]["commit"].getStr("")

  test "composed lane expresses two obligations with shared targets/assumptions and per-claim identity":
    let defNode = laneDef()
    check defNode["obligations"].len == 2
    let ia = instantiateLane(defNode, bindingA())
    let claims = ia["claims"]
    check claims.kind == JArray
    check claims.len == 2
    check claims[0]["obligationId"].getStr("") == "ticket-wait-law"
    check claims[1]["obligationId"].getStr("") == "ticket-wait-control"
    check claims[0]["kind"].getStr("") == "defect"
    check claims[1]["kind"].getStr("") == "control"
    check claims[0]["claimId"].getStr("").len == 64
    check claims[1]["claimId"].getStr("").len == 64
    check claims[0]["claimId"].getStr("") != claims[1]["claimId"].getStr("")
    for claim in claims:
      check claim["targets"] == ia["sharedTargets"]
      check claim["assumptions"] == ia["sharedAssumptions"]
      check claim["targets"].len == 3
      check claim["assumptions"].len == 3
      check claim["instanceDigest"].getStr("") == ia["instanceDigest"].getStr("")
      check claim["specIdentity"].getStr("") == ia["specIdentity"].getStr("")
    let expectedClaim0 = sha256Hex("axiom.lane-claim.v1|" &
      ia["instanceDigest"].getStr("") & "|" & "ticket-wait-law")
    check claims[0]["claimId"].getStr("") == expectedClaim0
    let ib = instantiateLane(defNode, bindingB())
    check ib["claims"][0]["claimId"].getStr("") != claims[0]["claimId"].getStr("")
    check ib["claims"][1]["claimId"].getStr("") != claims[1]["claimId"].getStr("")
    check ib["sharedTargets"] == ia["sharedTargets"]
    check ib["sharedAssumptions"] == ia["sharedAssumptions"]

  test "bindings require an explicit re-adoption record bound to the changed subject binding":
    let defNode = laneDef()
    let a = bindingA()
    let b = bindingB()
    var stale = b.copy()
    stale["adoptionRecord"] = a["adoptionRecord"]
    check laneBindingProblem(defNode, stale) ==
      "lane-binding-adoption-subject-mismatch"
    let staleInstance = instantiateLane(defNode, stale)
    check staleInstance["status"].getStr("") == "UNSUPPORTED"
    check staleInstance["reason"].getStr("") ==
      "lane-binding-adoption-subject-mismatch"
    check staleInstance["claims"].kind == JArray and
      staleInstance["claims"].len == 0
    var noAdoption = a.copy()
    noAdoption.delete("adoptionRecord")
    check laneBindingProblem(defNode, noAdoption) ==
      "lane-binding-adoption-missing"
    var malformedAdoption = a.copy()
    malformedAdoption["adoptionRecord"]["schemaVersion"] =
      %"axiom.adoption-record.v0"
    check laneBindingProblem(defNode, malformedAdoption) ==
      "lane-binding-adoption-malformed"
    var wrongSpec = a.copy()
    wrongSpec["adoptionRecord"]["adoptedSpecHash"] = %("0".repeat(64))
    check laneBindingProblem(defNode, wrongSpec) ==
      "lane-binding-adoption-spec-mismatch"
    var wrongLane = a.copy()
    wrongLane["laneId"] = %"other-lane"
    check laneBindingProblem(defNode, wrongLane) == "lane-binding-lane-mismatch"
    var wrongDigest = a.copy()
    wrongDigest["laneDefinitionDigest"] = %ticketBlob
    check laneBindingProblem(defNode, wrongDigest) ==
      "lane-binding-definition-mismatch"

  test "unsupported lane and binding combinations fail closed with specific reasons":
    let defNode = laneDef()
    var badFamily = laneDef()
    badFamily["laneFamily"] = %"unknown-family"
    check laneDefinitionProblem(badFamily) == "lane-family-unsupported"
    check instantiateLane(badFamily, bindingA())["reason"].getStr("") ==
      "lane-family-unsupported"
    var badOrigin = laneDef()
    badOrigin["specOrigin"] = %"soMined"
    check laneDefinitionProblem(badOrigin) == "lane-origin-unsupported"
    var badStrategy = laneDef()
    badStrategy["solverStrategy"] = %"smt-qf-nia"
    check laneDefinitionProblem(badStrategy) == "lane-solver-strategy-unsupported"
    var badReplay = laneDef()
    badReplay["replayContract"]["carrierKind"] = %"invented"
    check laneDefinitionProblem(badReplay) == "lane-replay-contract-unsupported"
    var badKind = laneDef()
    badKind["obligations"][0]["kind"] = %"lemma"
    check laneDefinitionProblem(badKind) == "lane-obligation-kind-unsupported"
    var badDef = laneDef()
    badDef.delete("semanticCaveats")
    check laneDefinitionProblem(badDef) == "lane-definition-malformed"
    var duplicateObligation = laneDef()
    duplicateObligation["obligations"][1]["obligationId"] = %"ticket-wait-law"
    check laneDefinitionProblem(duplicateObligation) == "lane-definition-malformed"
    var badSchema = bindingA()
    badSchema["schemaVersion"] = %"axiom.lane-binding.v0"
    check laneBindingProblem(defNode, badSchema) == "lane-binding-malformed"
    var badLanguage = bindingA()
    badLanguage["adapter"]["language"] = %"lean"
    check laneBindingProblem(defNode, badLanguage) ==
      "lane-binding-adapter-unsupported"
    var badAdapter = bindingA()
    badAdapter["adapter"]["adapterId"] = %"rust-charon-llbc-v1"
    check laneBindingProblem(defNode, badAdapter) ==
      "lane-binding-adapter-mismatch"
    var badSubject = bindingA()
    badSubject["subjectBinding"]["commit"] = %"xyz"
    check laneBindingProblem(defNode, badSubject) ==
      "lane-binding-subject-malformed"
    var badSubjectLanguage = bindingA()
    badSubjectLanguage["subjectBinding"]["language"] = %"rust"
    check laneBindingProblem(defNode, badSubjectLanguage) ==
      "lane-binding-language-mismatch"
    var unsupportedSubjectLanguage = bindingA()
    unsupportedSubjectLanguage["subjectBinding"]["language"] = %"lean"
    check laneBindingProblem(defNode, unsupportedSubjectLanguage) ==
      "lane-binding-subject-language-unsupported"

  test "same lane definition binds a Rust subject with only adapter and binding changed":
    let defNode = laneDef()
    let nimInstance = instantiateLane(defNode, bindingA())
    let rustBlob = "0123456789abcdef0123456789abcdef" &
      "0123456789abcdef0123456789abcdef"
    var rust = bindingA()
    rust["adapter"]["language"] = %"rust"
    rust["adapter"]["adapterId"] = %"rust-charon-llbc-v1"
    rust["subjectBinding"]["repository"] = %"fixture/ticket-wait-rs"
    rust["subjectBinding"]["commit"] =
      %"0123456789abcdef0123456789abcdef01234567"
    rust["subjectBinding"]["language"] = %"rust"
    rust["subjectBinding"]["version"] = %"rustc 1.83.0"
    rust["subjectBinding"]["target"] = %"x86_64-unknown-linux-gnu"
    rust["subjectBinding"]["features"] = %*["std"]
    rust["subjectBinding"]["modules"] = %*[{
      "module": "src/lib.rs",
      "symbols": [{"name": "to_bytes", "sourceLines": ""}],
      "blobSha256": rustBlob}]
    rust = freshAdoption(defNode, rust, "2026-12-24",
      "explicit adoption for the Rust fixture binding")
    check laneBindingProblem(defNode, rust) == ""
    let rustInstance = instantiateLane(defNode, rust)
    check rustInstance["status"].getStr("") == "INSTANTIATED"
    check rustInstance["laneDefinitionDigest"].getStr("") ==
      nimInstance["laneDefinitionDigest"].getStr("")
    check rustInstance["specIdentity"].getStr("") ==
      nimInstance["specIdentity"].getStr("")
    check rustInstance["adapter"]["language"].getStr("") == "rust"
    check rustInstance["adapter"]["adapterId"].getStr("") ==
      "rust-charon-llbc-v1"
    check rustInstance["subject"]["commit"].getStr("") ==
      "0123456789abcdef0123456789abcdef01234567"
    check rustInstance["sharedTargets"] == nimInstance["sharedTargets"]
    check rustInstance["sharedAssumptions"] == nimInstance["sharedAssumptions"]
    check rustInstance["subjectBindingDigest"].getStr("") !=
      nimInstance["subjectBindingDigest"].getStr("")
    for i in 0 ..< 2:
      check rustInstance["claims"][i]["obligationId"].getStr("") ==
        nimInstance["claims"][i]["obligationId"].getStr("")
      check rustInstance["claims"][i]["pre"].getStr("") ==
        nimInstance["claims"][i]["pre"].getStr("")
      check rustInstance["claims"][i]["post"].getStr("") ==
        nimInstance["claims"][i]["post"].getStr("")
      check rustInstance["claims"][i]["claimId"].getStr("") !=
        nimInstance["claims"][i]["claimId"].getStr("")

  test "clean reruns are deterministic and bound to the correct subject commit and blob":
    let defNode = laneDef()
    let first = instantiateLane(defNode, bindingA())
    let second = instantiateLane(parseJson($defNode), parseJson($(bindingA())))
    check $first == $second
    check laneDefinitionDigest(defNode) ==
      laneDefinitionDigest(parseJson($defNode))
    check first["subject"]["commit"].getStr("") == commitA
    check first["subject"]["modules"][0]["blobSha256"].getStr("") == ticketBlob
    var movedBlob = bindingA()
    movedBlob["subjectBinding"]["modules"][0]["blobSha256"] =
      %("a".repeat(64))
    check laneBindingProblem(defNode, movedBlob) ==
      "lane-binding-adoption-subject-mismatch"
    movedBlob = freshAdoption(defNode, movedBlob, "2026-12-24",
      "explicit re-adoption for the changed blob pin")
    check laneBindingProblem(defNode, movedBlob) == ""
    let movedInstance = instantiateLane(defNode, movedBlob)
    check movedInstance["subjectBindingDigest"].getStr("") !=
      first["subjectBindingDigest"].getStr("")
    check movedInstance["subject"]["modules"][0]["blobSha256"].getStr("") ==
      "a".repeat(64)
    check movedInstance["subject"]["commit"].getStr("") == commitA
