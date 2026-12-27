{.push raises: [CatchableError].}

## Fixture-driven contract tests for the evidence-capsule verify result (D7).
## Contract: docs/spec/evidence_capsule_contract.md, docs/spec/cert_lifecycle_contracts.md §12.22
## Schema:   docs/spec/schemas/axiom.cert-capsule-verify.v1.schema.json
## Fixtures: tests/specs/cert_capsule_verify_*.json

import std/[json, os, strutils, unittest]
import core/utils/repo_root

const
  FixtureNames = ["cert_capsule_verify_pass.json", "cert_capsule_verify_fail.json"]
  Verdicts = ["PASS", "FAIL"]
  ClaimStatuses = ["PASS", "FAIL", "UNKNOWN"]
  Completeness = ["COMPLETE", "INCOMPLETE"]

proc loadJson(rel: string): JsonNode =
  parseJson(readFile(repoRootConst() / rel))

proc schemaRequired(schema: JsonNode; defName: string): seq[string] =
  var node = schema
  if defName.len > 0:
    node = schema["$defs"][defName]
  for r in node["required"]:
    result.add(r.getStr)

proc checkRequired(doc: JsonNode; schema: JsonNode; defName: string;
    label: string): seq[string] =
  var node = schema
  if defName.len > 0:
    node = schema["$defs"][defName]
  if doc.isNil or doc.kind != JObject:
    result.add(label & ": not an object")
    return
  for key in schemaRequired(schema, defName):
    if not doc.hasKey(key):
      result.add(label & ": missing required key '" & key & "'")
  for key, prop in node["properties"]:
    if doc.hasKey(key) and prop.hasKey("const"):
      if doc[key].kind != JString or doc[key].getStr != prop["const"].getStr:
        result.add(label & ": key '" & key & "' != const '" & prop["const"].getStr & "'")

proc consumerErrors(doc: JsonNode): seq[string] =
  ## Consumer-side fail-closed checks over the D7 fields: closed schema id,
  ## verdict vocabulary, integrity/completeness coupling, no PASS claim while
  ## provenance is UNKNOWN, and explicit D7 field presence.
  if doc.isNil or doc.kind != JObject:
    return @["document is not an object"]
  if doc.getOrDefault("schema").kind != JString or
      doc["schema"].getStr != "axiom.cert-capsule-verify.v1":
    return @["unknown or missing schema (fail-closed)"]
  for key in ["verdict", "capsuleIntegrity"]:
    let value = doc.getOrDefault(key)
    if value.kind != JString or value.getStr notin Verdicts:
      result.add(key & " not in PASS|FAIL")
  let claimStatus = doc.getOrDefault("claimStatus")
  if claimStatus.kind != JString or claimStatus.getStr notin ClaimStatuses:
    result.add("claimStatus not in PASS|FAIL|UNKNOWN")
  let completeness = doc.getOrDefault("assessmentCompleteness")
  if completeness.kind != JString or completeness.getStr notin Completeness:
    result.add("assessmentCompleteness not in COMPLETE|INCOMPLETE")
  let prov = doc.getOrDefault("provenanceAnchorStatus")
  if prov.kind != JString or prov.getStr notin ClaimStatuses:
    result.add("provenanceAnchorStatus not in PASS|FAIL|UNKNOWN")
  let assessments = doc.getOrDefault("claimAssessments")
  if assessments.kind != JArray:
    result.add("claimAssessments must be an array")
  if claimStatus.kind == JString and claimStatus.getStr == "PASS" and
      prov.kind == JString and prov.getStr != "PASS":
    result.add("claimStatus PASS while provenanceAnchorStatus is not PASS")
  if completeness.kind == JString and completeness.getStr == "COMPLETE" and
      doc["verdict"].getStr != "PASS":
    result.add("assessmentCompleteness COMPLETE on a non-PASS verdict")
  if doc["verdict"].getStr == "PASS" and completeness.getStr != "COMPLETE":
    result.add("PASS verdict requires COMPLETE assessment")
  if doc["verdict"].getStr == "PASS" and doc["capsuleIntegrity"].getStr != "PASS":
    result.add("PASS verdict requires capsuleIntegrity PASS")
  if doc["verdict"].getStr == "FAIL" and doc["detail"].getStr.len == 0:
    result.add("FAIL verdict requires a non-empty detail")
  if doc["verdict"].getStr == "PASS" and doc["detail"].getStr.len != 0:
    result.add("PASS verdict requires empty detail")

suite "D7 evidence capsule verify result schema contract fixtures":
  test "schema declares the v1 identity and required D7 surface":
    let schema = loadJson("docs/spec/schemas/axiom.cert-capsule-verify.v1.schema.json")
    check schema["$schema"].getStr == "https://json-schema.org/draft/2020-12/schema"
    check schema["properties"]["schema"]["const"].getStr ==
      "axiom.cert-capsule-verify.v1"
    for key in ["schema", "verdict", "detail", "capsuleIntegrity",
                "claimAssessments", "claimStatus", "assessmentCompleteness",
                "provenanceAnchorStatus"]:
      check key in schemaRequired(schema, "")
    var enums: seq[string] = @[]
    for v in schema["properties"]["verdict"]["enum"]:
      enums.add(v.getStr)
    for v in Verdicts:
      check v in enums
    check schema["properties"]["claimAssessments"]["type"].getStr == "array"
    check schema["$defs"]["axes"]["properties"].hasKey("provenanceAuthenticity")

  for name in FixtureNames:
    test "fixture " & name & " satisfies required D7 fields and consumer checks":
      let schema = loadJson("docs/spec/schemas/axiom.cert-capsule-verify.v1.schema.json")
      let doc = loadJson("tests/specs/" & name)
      var errors = checkRequired(doc, schema, "", name)
      errors.add consumerErrors(doc)
      check errors.len == 0

  test "D7 field presence and coupling are rejected when violated":
    let schema = loadJson("docs/spec/schemas/axiom.cert-capsule-verify.v1.schema.json")
    for key in ["capsuleIntegrity", "claimAssessments", "claimStatus",
                "assessmentCompleteness", "provenanceAnchorStatus"]:
      var doc = loadJson("tests/specs/cert_capsule_verify_pass.json")
      doc.delete(key)
      check checkRequired(doc, schema, "", "pass").len > 0
    var unknown = loadJson("tests/specs/cert_capsule_verify_pass.json")
    unknown["schema"] = %"axiom.cert-capsule-verify.v2"
    check consumerErrors(unknown).len > 0
    var promoted = loadJson("tests/specs/cert_capsule_verify_pass.json")
    promoted["claimStatus"] = %"PASS"
    check consumerErrors(promoted).len > 0
    var incompletePass = loadJson("tests/specs/cert_capsule_verify_pass.json")
    incompletePass["assessmentCompleteness"] = %"INCOMPLETE"
    check consumerErrors(incompletePass).len > 0
    var failNoDetail = loadJson("tests/specs/cert_capsule_verify_fail.json")
    failNoDetail["detail"] = %""
    check consumerErrors(failNoDetail).len > 0
    var passIntegrityFail = loadJson("tests/specs/cert_capsule_verify_pass.json")
    passIntegrityFail["capsuleIntegrity"] = %"FAIL"
    check consumerErrors(passIntegrityFail).len > 0

  test "offline provenance stays UNKNOWN: no PASS claimStatus without an anchor":
    let pass = loadJson("tests/specs/cert_capsule_verify_pass.json")
    check pass["verdict"].getStr == "PASS"
    check pass["claimStatus"].getStr == "UNKNOWN"
    check pass["provenanceAnchorStatus"].getStr == "UNKNOWN"
    check pass["claimAssessments"][0]["axes"]["reproducibility"]["status"].getStr == "PASS"
    check pass["claimAssessments"][0]["axes"]["provenanceAuthenticity"]["status"].getStr == "UNKNOWN"
    let fail = loadJson("tests/specs/cert_capsule_verify_fail.json")
    check fail["verdict"].getStr == "FAIL"
    check fail["assessmentCompleteness"].getStr == "INCOMPLETE"
    check fail["claimAssessments"].len == 0

{.pop.}
