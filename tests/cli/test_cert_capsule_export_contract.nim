{.push raises: [CatchableError].}

## Fixture-driven contract tests for the evidence-capsule export result (D1/D5).
## Contract: docs/spec/evidence_capsule_contract.md section 3.4/4.4
## Schema:   docs/spec/schemas/axiom.cert-capsule-export.v1.schema.json
## Fixtures: tests/specs/cert_capsule_export_*.json
##
## The export result is the CLI envelope of the separate `ax cert capsule-export`
## command. It is never a subject verdict and never a claim status; a FAIL is a
## fail-closed refusal (exit 1) while a PASS (exit 0) means the capsule directory
## was emitted after the fresh replay pair reproduced.

import std/[json, os, unittest]
import core/utils/repo_root

const
  SchemaRel = "docs/spec/schemas/axiom.cert-capsule-export.v1.schema.json"
  FixtureNames = ["cert_capsule_export_pass.json", "cert_capsule_export_fail.json"]
  RequiredKeys = ["schema", "verdict", "detail", "out"]

proc loadJson(rel: string): JsonNode =
  parseJson(readFile(repoRootConst() / rel))

proc requiredKeys(schema: JsonNode): seq[string] =
  for r in schema["required"]:
    result.add(r.getStr)

proc exportErrors(doc: JsonNode): seq[string] =
  ## Consumer-side fail-closed checks over the closed export envelope:
  ## schema identity, verdict vocabulary, non-empty out, and the CLI exit
  ## coupling (PASS => empty detail, FAIL => non-empty detail).
  if doc.isNil or doc.kind != JObject:
    return @["document is not an object"]
  for key in doc.keys:
    if key notin RequiredKeys:
      result.add("unexpected key '" & key & "' (closed schema)")
  if doc.getOrDefault("schema").kind != JString or
      doc["schema"].getStr != "axiom.cert-capsule-export.v1":
    return @["unknown or missing schema (fail-closed)"]
  let verdict = doc.getOrDefault("verdict")
  if verdict.kind != JString or verdict.getStr notin ["PASS", "FAIL"]:
    result.add("verdict not in PASS|FAIL")
  let detail = doc.getOrDefault("detail")
  if detail.kind != JString:
    result.add("detail is not a string")
  let outDir = doc.getOrDefault("out")
  if outDir.kind != JString or outDir.getStr.len == 0:
    result.add("out must be a non-empty string")
  if verdict.kind == JString and verdict.getStr == "PASS" and detail.kind == JString and
      detail.getStr.len != 0:
    result.add("PASS export requires empty detail")
  if verdict.kind == JString and verdict.getStr == "FAIL" and detail.kind == JString and
      detail.getStr.len == 0:
    result.add("FAIL export requires a non-empty detail")

suite "capsule export result schema contract (D1/D5)":
  test "schema declares the v1 identity and the closed four-field surface":
    let schema = loadJson(SchemaRel)
    check schema["$schema"].getStr == "https://json-schema.org/draft/2020-12/schema"
    check schema["properties"]["schema"]["const"].getStr ==
      "axiom.cert-capsule-export.v1"
    check schema["additionalProperties"].getBool == false
    for key in RequiredKeys:
      check key in requiredKeys(schema)
    var enums: seq[string] = @[]
    for v in schema["properties"]["verdict"]["enum"]:
      enums.add(v.getStr)
    check "PASS" in enums
    check "FAIL" in enums

  for name in FixtureNames:
    test "fixture " & name & " satisfies the export envelope checks":
      let doc = loadJson("tests/specs/" & name)
      var errors = exportErrors(doc)
      for key in RequiredKeys:
        if not doc.hasKey(key):
          errors.add("missing required key '" & key & "'")
      check errors.len == 0

  test "export envelope violations fail closed":
    var doc = loadJson("tests/specs/cert_capsule_export_pass.json")
    doc["schema"] = %"axiom.cert-capsule-export.v2"
    check exportErrors(doc).len > 0
    doc = loadJson("tests/specs/cert_capsule_export_pass.json")
    doc["verdict"] = %"UNKNOWN"
    check exportErrors(doc).len > 0
    doc = loadJson("tests/specs/cert_capsule_export_pass.json")
    doc["detail"] = %"non-empty"
    check exportErrors(doc).len > 0
    doc = loadJson("tests/specs/cert_capsule_export_fail.json")
    doc["detail"] = %""
    check exportErrors(doc).len > 0
    doc = loadJson("tests/specs/cert_capsule_export_pass.json")
    doc["out"] = %""
    check exportErrors(doc).len > 0
    doc = loadJson("tests/specs/cert_capsule_export_pass.json")
    doc["claimStatus"] = %"PASS"
    check exportErrors(doc).len > 0

  test "export verdict is not a claim status (no claim fields in the envelope)":
    let pass = loadJson("tests/specs/cert_capsule_export_pass.json")
    check pass["verdict"].getStr == "PASS"
    check pass["detail"].getStr == ""
    for forbidden in ["claimStatus", "provenanceAnchorStatus", "assessmentCompleteness"]:
      check not pass.hasKey(forbidden)

{.pop.}
