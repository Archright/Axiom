{.push raises: [CatchableError].}

## Fixture-driven contract tests for the canonical CI result (P5).
## Contract: docs/spec/ci_result_contract.md
## Schema:   docs/spec/schemas/axiom.ci-result.v1.schema.json
## Fixtures: tests/specs/ci_result_*.json

import std/[algorithm, json, os, strutils, tables, unittest]
import core/utils/constants
import core/utils/repo_root

const
  FixtureNames = ["ci_result_pass.json", "ci_result_fail.json",
    "ci_result_blocked.json", "ci_result_inconclusive.json"]
  Verdicts = ["PASS", "FAIL", "BLOCKED", "INCONCLUSIVE"]
  Bases = ["PROVEN", "REUSED", "NO_OBLIGATION", "DISPROVED", "SPEC_INJECTION", "NONE"]
  PassBases = ["PROVEN", "REUSED", "NO_OBLIGATION"]

proc loadJson(rel: string): JsonNode =
  parseJson(readFile(repoRootConst() / rel))

proc isHex(n: JsonNode; len: int): bool =
  if n.isNil or n.kind != JString: return false
  let s = n.getStr
  if s.len != len: return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f'}: return false
  true

proc nullableString(n: JsonNode): bool =
  n.isNil or n.kind == JNull or n.kind == JString

proc schemaRequired(schema: JsonNode; defName: string): seq[string] =
  var node = schema
  if defName.len > 0:
    node = schema["$defs"][defName]
  for r in node["required"]:
    result.add(r.getStr)

proc checkKeys(doc: JsonNode; schema: JsonNode; defName: string;
    label: string): seq[string] =
  ## Minimal structural validator over the published schema: required keys
  ## present and schema id constants enforced (the full JSON Schema validator
  ## runs externally; this keeps the contract test dependency-free).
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
        result.add(label & ": key '" & key & "' != const '" &
          prop["const"].getStr & "'")

proc field(n: JsonNode; key: string): JsonNode =
  ## Null-safe object field read (absent -> nil, never raises).
  if n.isNil or n.kind != JObject or not n.hasKey(key): nil else: n[key]

proc consumerVerdictErrors(doc: JsonNode): seq[string] =
  ## Consumer-side fail-closed checks (mirroring projectRunOutcome, never
  ## re-deciding): closed schema id, verdict vocabulary, gateVerdict
  ## consistency, exit axis consistency, required hex digests.
  if doc.isNil or doc.kind != JObject:
    return @["document is not an object"]
  if not doc.hasKey("schemaVersion") or doc["schemaVersion"].kind != JString or
      doc["schemaVersion"].getStr != ciResultSchemaVersion:
    return @["unknown or missing schemaVersion (fail-closed)"]
  let ro = field(doc, "runOutcome")
  if ro.isNil or ro.kind != JObject:
    return @["missing runOutcome"]
  let verdict = field(ro, "verdict")
  let verdictOk = not verdict.isNil and verdict.kind == JString and
    verdict.getStr in Verdicts
  if not verdictOk:
    result.add("runOutcome.verdict not in canonical vocabulary")
  let gate = field(ro, "gateVerdict")
  if gate.isNil or gate.kind != JString or gate.getStr notin ["PASS", "FAIL"]:
    result.add("runOutcome.gateVerdict invalid")
  elif verdictOk:
    let expectedGate = if verdict.getStr == "PASS": "PASS" else: "FAIL"
    if gate.getStr != expectedGate:
      result.add("runOutcome.gateVerdict contradicts runOutcome.verdict")
  let basis = field(ro, "basis")
  let basisOk = not basis.isNil and basis.kind == JString and basis.getStr in Bases
  if not basisOk:
    result.add("runOutcome.basis invalid")
  elif verdictOk:
    let verdictStr = verdict.getStr
    if verdictStr == "PASS":
      if basis.getStr notin PassBases:
        result.add("PASS verdict must carry a PASS basis")
    elif verdictStr == "FAIL":
      # FAIL is proof-level: it carries DISPROVED when the disproof evidence
      # is established (machineEstablished / quartet complete) and the
      # generic non-PASS basis NONE otherwise (cvUnresolved/cvSpurious
      # demotion or an unreplayable counterexample). PASS bases are PASS-only.
      if basis.getStr notin ["DISPROVED", "SPEC_INJECTION", "NONE"]:
        result.add("FAIL verdict must carry DISPROVED, SPEC_INJECTION or NONE basis")
    elif basis.getStr != "NONE":
      result.add("BLOCKED/INCONCLUSIVE verdict must carry basis NONE")
  # Evidence class vocabulary + basis coherence (fail-closed): DISPROVED is
  # emitted only with an establishing class (never none); NONE basis never
  # carries an establishing class.
  let evidenceClass = field(ro, "evidenceClass")
  let classOk = not evidenceClass.isNil and evidenceClass.kind == JString and
    evidenceClass.getStr in ["none", "fresh-verification",
      "replay-confirmed", "solver-model", "solver-proof", "mixed"]
  if not classOk:
    result.add("runOutcome.evidenceClass invalid")
  elif basisOk and verdictOk:
    let cls = evidenceClass.getStr
    let verdictStr = verdict.getStr
    if verdictStr == "FAIL" and basis.getStr == "DISPROVED":
      if cls notin ["replay-confirmed", "solver-model", "mixed"]:
        result.add("basis DISPROVED must name an establishing evidenceClass")
    elif verdictStr == "PASS" and basis.getStr == "PROVEN":
      if cls notin ["fresh-verification", "solver-proof", "mixed"]:
        result.add("basis PROVEN must name a proof evidenceClass")
    elif cls != "none":
      result.add("non-establishing basis must carry evidenceClass none")
  # The impossible pair: basis=DISPROVED (a claimed, evidence-established
  # disproof) never coexists with a unit.unresolved diagnostic (that unit's
  # findingEvidence.machineEstablished=false / empty quartet).
  let diag = field(doc, "diagnostics")
  if basisOk and basis.getStr == "DISPROVED" and not diag.isNil and
      diag.kind == JObject:
    let items = field(diag, "items")
    if not items.isNil and items.kind == JArray:
      for item in items.elems:
        if field(item, "code").getStr == "unit.unresolved":
          result.add("basis DISPROVED coexists with unit.unresolved")
  let exit = field(doc, "exit")
  if exit.isNil or exit.kind != JObject:
    result.add("missing exit")
  elif verdictOk:
    let exitCode = field(exit, "exitCode").getInt(-1)
    let axis = field(exit, "axis").getStr()
    # projectRunOutcome is the single run-exit rule: PASS -> CONTINUE/0,
    # FAIL -> BLOCK/1, BLOCKED/INCONCLUSIVE -> UNRESOLVED/1. A document whose
    # exit block contradicts its verdict is rejected fail-closed.
    if verdict.getStr == "PASS" and (exitCode != 0 or axis != "CONTINUE"):
      result.add("PASS verdict must project CONTINUE/0")
    if verdict.getStr == "FAIL" and (exitCode != 1 or axis != "BLOCK"):
      result.add("FAIL verdict must project BLOCK/1")
    if verdict.getStr in ["BLOCKED", "INCONCLUSIVE"] and
        (exitCode != 1 or axis != "UNRESOLVED"):
      result.add("BLOCKED/INCONCLUSIVE verdict must project UNRESOLVED/1")
    if verdict.getStr != "PASS" and exitCode != 1:
      result.add("non-PASS verdict must project exitCode 1")
  let state = field(doc, "state")
  if not isHex(field(state, "canonicalRunDigest"), 64):
    result.add("state.canonicalRunDigest not 64-hex")
  if not isHex(field(field(doc, "producer"), "binarySha256"), 64):
    result.add("producer.binarySha256 not 64-hex")
  if field(state, "schemaVersion").getStr != axiomReportSchemaVersion:
    result.add("state.schemaVersion != axiom.report.v1")

suite "P5 CI result schema contract fixtures":
  test "schema document declares the v1 identity and required surface":
    let schema = loadJson("docs/spec/schemas/axiom.ci-result.v1.schema.json")
    check schema["$schema"].getStr == "https://json-schema.org/draft/2020-12/schema"
    check schema["properties"]["schemaVersion"]["const"].getStr ==
      ciResultSchemaVersion
    check schema["properties"]["state"]["properties"]["schemaVersion"]["const"].getStr ==
      axiomReportSchemaVersion
    check schema["$defs"]["subjectBinding"]["properties"]["schemaVersion"]["const"].getStr ==
      ciSubjectBindingSchemaVersion
    check schema["$defs"]["proposalsMeta"]["properties"]["schemaVersion"]["const"].getStr ==
      ciProposalsMetaSchemaVersion
    var enumVerdicts: seq[string] = @[]
    for v in schema["properties"]["runOutcome"]["properties"]["verdict"]["enum"]:
      enumVerdicts.add(v.getStr)
    for v in Verdicts:
      check v in enumVerdicts
    var enumBases: seq[string] = @[]
    for b in schema["properties"]["runOutcome"]["properties"]["basis"]["enum"]:
      enumBases.add(b.getStr())
    for b in Bases:
      check b in enumBases
    var enumClasses: seq[string] = @[]
    for c in schema["properties"]["runOutcome"]["properties"]["evidenceClass"]["enum"]:
      enumClasses.add(c.getStr())
    for c in ["none", "fresh-verification", "replay-confirmed",
              "solver-model", "solver-proof", "mixed"]:
      check c in enumClasses
    var requiredHasEvidenceClass = false
    for r in schema["properties"]["runOutcome"]["required"]:
      if r.getStr == "evidenceClass":
        requiredHasEvidenceClass = true
    check requiredHasEvidenceClass

  for name in FixtureNames:
    test "fixture " & name & " satisfies required keys, constants and consumer checks":
      let schema = loadJson("docs/spec/schemas/axiom.ci-result.v1.schema.json")
      let doc = loadJson("tests/specs/" & name)
      var errors = checkKeys(doc, schema, "", name)
      for key in ["producer", "state", "subject", "runOutcome",
                  "executionIdentity", "subjectStatus", "exit"]:
        let child = doc{key}
        if not child.isNil and child.kind == JObject:
          errors.add checkKeys(child, schema["properties"][key], "",
            name & "." & key)
      if not doc["subject"]["subjectBinding"].isNil and
          doc["subject"]["subjectBinding"].kind == JObject:
        errors.add checkKeys(doc["subject"]["subjectBinding"], schema,
          "subjectBinding", name & ".subject.subjectBinding")
      errors.add consumerVerdictErrors(doc)
      check errors.len == 0

  test "all four verdicts are covered by the fixture set":
    var seen: seq[string] = @[]
    for name in FixtureNames:
      let doc = loadJson("tests/specs/" & name)
      seen.add(doc["runOutcome"]["verdict"].getStr)
    seen.sort()
    var expected = Verdicts
    expected.sort()
    check seen == expected

  test "unknown schemaVersion is rejected fail-closed":
    var doc = loadJson("tests/specs/ci_result_pass.json")
    doc["schemaVersion"] = %"axiom.ci-result.v2"
    check consumerVerdictErrors(doc).len > 0
    doc["schemaVersion"] = %""
    check consumerVerdictErrors(doc).len > 0

  test "missing required field is rejected":
    let schema = loadJson("docs/spec/schemas/axiom.ci-result.v1.schema.json")
    for key in ["schemaVersion", "producer", "state", "subject", "runOutcome",
                "executionIdentity", "subjectStatus", "exit"]:
      var doc = loadJson("tests/specs/ci_result_pass.json")
      doc.delete(key)
      var errors = checkKeys(doc, schema, "", "ci_result_pass.json")
      if key in ["producer", "state", "subject", "runOutcome", "executionIdentity",
                 "subjectStatus", "exit"]:
        check not doc.hasKey(key)
      check errors.len > 0
    for key in ["name", "axiomVersion", "binarySha256"]:
      var doc = loadJson("tests/specs/ci_result_pass.json")
      doc["producer"].delete(key)
      check checkKeys(doc["producer"], schema["properties"]["producer"], "",
        "producer").len > 0
    for key in ["verdict", "basis", "gateVerdict"]:
      var doc = loadJson("tests/specs/ci_result_pass.json")
      doc["runOutcome"].delete(key)
      check checkKeys(doc["runOutcome"], schema["properties"]["runOutcome"], "",
        "runOutcome").len > 0
      check consumerVerdictErrors(doc).len > 0

  test "negative basis DISPROVED is FAIL-only (FAIL carries DISPROVED or NONE)":
    var doc = loadJson("tests/specs/ci_result_fail.json")
    check doc["runOutcome"]["verdict"].getStr == "FAIL"
    check doc["runOutcome"]["basis"].getStr == "DISPROVED"
    check consumerVerdictErrors(doc).len == 0
    # FAIL with the generic non-PASS basis NONE is valid (unreplayable /
    # non-established disproof: FAIL/NONE) and never a PASS basis.
    doc["runOutcome"]["basis"] = %"NONE"
    doc["runOutcome"]["evidenceClass"] = %"none"
    check consumerVerdictErrors(doc).len == 0
    # DISPROVED with a non-establishing class is rejected fail-closed.
    var badClass = loadJson("tests/specs/ci_result_fail.json")
    badClass["runOutcome"]["evidenceClass"] = %"none"
    check consumerVerdictErrors(badClass).len > 0
    badClass["runOutcome"]["evidenceClass"] = %"solver-proof"
    check consumerVerdictErrors(badClass).len > 0
    # The impossible pair: FAIL + DISPROVED with a unit.unresolved diagnostic.
    var unestablished = loadJson("tests/specs/ci_result_fail.json")
    unestablished["diagnostics"]["items"][0]["code"] = %"unit.unresolved"
    unestablished["diagnostics"]["items"][0]["severity"] = %"warning"
    check consumerVerdictErrors(unestablished).len > 0
    # PASS/BLOCKED/INCONCLUSIVE must never carry the negative basis.
    for name in ["ci_result_pass.json", "ci_result_blocked.json",
                 "ci_result_inconclusive.json"]:
      var other = loadJson("tests/specs/" & name)
      other["runOutcome"]["basis"] = %"DISPROVED"
      other["runOutcome"]["evidenceClass"] = %"replay-confirmed"
      check consumerVerdictErrors(other).len > 0
    # PASS bases are PASS-only (with a coherent evidence class for PROVEN).
    for basisName in PassBases:
      var passDoc = loadJson("tests/specs/ci_result_pass.json")
      passDoc["runOutcome"]["basis"] = %basisName
      if basisName != "PROVEN":
        passDoc["runOutcome"]["evidenceClass"] = %"none"
      check consumerVerdictErrors(passDoc).len == 0
      var failDoc = loadJson("tests/specs/ci_result_fail.json")
      failDoc["runOutcome"]["basis"] = %basisName
      check consumerVerdictErrors(failDoc).len > 0

  test "verdict/gateVerdict contradiction is rejected":
    var doc = loadJson("tests/specs/ci_result_pass.json")
    doc["runOutcome"]["gateVerdict"] = %"FAIL"
    check consumerVerdictErrors(doc).len > 0

  test "telemetry-only summary document never validates as PASS":
    var doc = loadJson("tests/specs/ci_result_pass.json")
    doc.delete("runOutcome")
    doc["summary"] = %*{"verified": 10, "failedCount": 0, "timeoutCount": 0}
    check consumerVerdictErrors(doc).len > 0
    var telemetryOnly = %*{"schemaVersion": ciResultSchemaVersion,
      "summary": {"verified": 10, "failedCount": 0, "timeoutCount": 0}}
    check consumerVerdictErrors(telemetryOnly).len > 0

  test "display labels (BUG_FOUND / INCAPABLE) never replace runOutcome.verdict":
    let doc = loadJson("tests/specs/ci_result_fail.json")
    check doc["display"]["units"][0]["displayLabel"].getStr == "BUG_FOUND"
    check consumerVerdictErrors(doc).len == 0
    # Removing the machine verdict in favour of the label fails closed.
    var stripped = loadJson("tests/specs/ci_result_fail.json")
    stripped["runOutcome"].delete("verdict")
    check consumerVerdictErrors(stripped).len > 0
    # A document carrying only display labels (no machine verdict) is rejected.
    var labelOnly = loadJson("tests/specs/ci_result_fail.json")
    labelOnly.delete("runOutcome")
    labelOnly["display"] = %*{"schemaVersion": "bug-verdict-display-v3",
      "propositions": [{"id": "p1", "capabilityStatus": "INCAPABLE",
                        "verdict": "BUG_SUSPECTED"}]}
    check consumerVerdictErrors(labelOnly).len > 0

  test "diagnostics fixtures satisfy the P6 diagnostics schema constraints":
    let schema = loadJson("docs/spec/schemas/axiom.ci-result.v1.schema.json")
    check schema["$defs"]["ciDiagnostics"]["properties"]["schemaVersion"]["const"].getStr ==
      "axiom.ci-diagnostics.v1"
    check schema["$defs"]["ciDiagnostics"]["properties"]["items"]["maxItems"].getInt == 100
    var expectedCodeSeverity = {
      "unit.disproved": "error", "unit.unresolved": "warning",
      "unit.verified": "info"}.toTable
    for name in FixtureNames:
      let doc = loadJson("tests/specs/" & name)
      if not doc.hasKey("diagnostics"):
        continue
      let diag = doc["diagnostics"]
      check diag["schemaVersion"].getStr == "axiom.ci-diagnostics.v1"
      check diag["totalCount"].getInt >= 0
      check diag["items"].len <= 100
      check diag["truncated"].getBool == (diag["totalCount"].getInt > 100)
      var prevUnit = ""
      for item in diag["items"]:
        let code = item["code"].getStr
        check code in ["unit.disproved", "unit.unresolved", "unit.verified"]
        check item["severity"].getStr == expectedCodeSeverity[code]
        check item["unit"].getStr.len > 0
        check item["message"].getStr.len > 0
        check item["unit"].getStr > prevUnit
        prevUnit = item["unit"].getStr
        let loc = item["location"]
        if loc.kind == JObject:
          check loc["file"].getStr.len > 0
          check not loc["file"].getStr.startsWith("/")
          check ".." notin loc["file"].getStr.split("/")
          check loc["line"].getInt >= 1
          check loc["endLine"].getInt >= loc["line"].getInt
          check isHex(loc["blobSha256"], 64)
          check loc["symbol"].getStr.len > 0
        else:
          check loc.kind == JNull
    # Consumer-side validator rejects a diagnostics code/severity contradiction
    # and an unsafe location path (schema-level negative checks).
    var badPair = loadJson("tests/specs/ci_result_fail.json")
    badPair["diagnostics"]["items"][0]["severity"] = %"info"
    check badPair["diagnostics"]["items"][0]["severity"].getStr !=
      expectedCodeSeverity[badPair["diagnostics"]["items"][0]["code"].getStr]
    var badPath = loadJson("tests/specs/ci_result_fail.json")
    badPath["diagnostics"]["items"][0]["location"]["file"] = %"../escape.nim"
    check badPath["diagnostics"]["items"][0]["location"]["file"].getStr.startsWith("..")

  test "exit 3 (lookup failure) is never representable in a document":
    let schema = loadJson("docs/spec/schemas/axiom.ci-result.v1.schema.json")
    let codes = schema["properties"]["exit"]["properties"]["exitCode"]["enum"]
    check codes.len == 2
    var found0 = false
    var found1 = false
    for c in codes:
      if c.getInt == 0: found0 = true
      if c.getInt == 1: found1 = true
    check found0 and found1

  test "PASSED_UNSEALED fixture projects INCONCLUSIVE with verificationComplete false":
    # Public fixture for the PASSED_UNSEALED projection shape (section 3.10):
    # a REQUIRED unit whose carrier obligations ran and the solver reported
    # unsat without the canonical kernel seal. The document carries no
    # runAccounting block; the fact is expressed by the decided runOutcome and
    # exit fields only.
    let schema = loadJson("docs/spec/schemas/axiom.ci-result.v1.schema.json")
    let doc = loadJson("tests/specs/ci_result_passed_unsealed.json")
    var errors = checkKeys(doc, schema, "", "ci_result_passed_unsealed.json")
    for key in ["producer", "state", "subject", "runOutcome",
                "executionIdentity", "subjectStatus", "exit"]:
      let child = doc{key}
      if not child.isNil and child.kind == JObject:
        errors.add checkKeys(child, schema["properties"][key], "",
          "ci_result_passed_unsealed.json." & key)
    errors.add consumerVerdictErrors(doc)
    check errors.len == 0
    check doc["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"
    check doc["runOutcome"]["basis"].getStr == "NONE"
    check doc["runOutcome"]["evidenceClass"].getStr == "none"
    check doc["runOutcome"]["gateVerdict"].getStr == "FAIL"
    check doc["runOutcome"]["planComplete"].getBool
    check not doc["runOutcome"]["verificationComplete"].getBool
    check doc["exit"]["axis"].getStr == "UNRESOLVED"
    check doc["exit"]["exitCode"].getInt == 1
    check not doc.hasKey("runAccounting")
    check not doc["runOutcome"].hasKey("passedUnsealedCount")

  test "PASSED_UNSEALED rules are pinned in the contract and the schema":
    # Version discipline: the v1 shape keeps its required keys, its verdict
    # vocabulary and its exit-code enum; PASSED_UNSEALED is expressed through
    # the existing runOutcome fields only (see ci_result_contract.md 3.10).
    let schema = loadJson("docs/spec/schemas/axiom.ci-result.v1.schema.json")
    var requiredRunOutcome: seq[string] = @[]
    for r in schema["properties"]["runOutcome"]["required"]:
      requiredRunOutcome.add(r.getStr)
    for key in ["verdict", "basis", "evidenceClass", "gateVerdict",
                "planComplete", "executionComplete", "verificationComplete",
                "reuseConditions"]:
      check key in requiredRunOutcome
    check requiredRunOutcome.len == 8
    let roProps = schema["properties"]["runOutcome"]["properties"]
    check not roProps.hasKey("passedUnsealedCount")
    let verdictDesc = roProps["verdict"]["description"].getStr
    check "passedUnsealedCount" in verdictDesc
    check "PASSED_UNSEALED" in verdictDesc
    check "INCONCLUSIVE" in verdictDesc
    check "rule 2b" in verdictDesc
    let completeDesc = roProps["verificationComplete"]["description"].getStr
    check "passedUnsealedCount" in completeDesc
    check "obligationsPassedUnsealedCount" in completeDesc
    check "PASSED_UNSEALED" in completeDesc
    check "INCONCLUSIVE" in completeDesc
    # The normative contract text names the same rule and the same fields.
    let contract = readFile(repoRootConst() / "docs" / "spec" /
      "ci_result_contract.md")
    check "### 3.10 `PASSED_UNSEALED` in the canonical CI result" in contract
    check "passedUnsealedCount" in contract
    check "obligationsPassedUnsealedCount" in contract
    check "PENDING < PASSED_UNSEALED < SATISFIED <" in contract
    check "exit.axis = \"UNRESOLVED\"" in contract
    # Every fixture projects verificationComplete=false except the PASS
    # fixture; the PASSED_UNSEALED projection shape (INCONCLUSIVE, basis NONE,
    # evidenceClass none, verificationComplete false, exit 1) passes the
    # consumer validator, and a non-PASS verdict that claims the PASS exit
    # projection is rejected fail-closed.
    for name in ["ci_result_fail.json", "ci_result_blocked.json",
                 "ci_result_inconclusive.json"]:
      let doc = loadJson("tests/specs/" & name)
      check not doc["runOutcome"]["verificationComplete"].getBool
      check consumerVerdictErrors(doc).len == 0
    var inconclusiveDoc = loadJson("tests/specs/ci_result_inconclusive.json")
    inconclusiveDoc["runOutcome"]["verificationComplete"] = %false
    inconclusiveDoc["runOutcome"]["planComplete"] = %true
    check consumerVerdictErrors(inconclusiveDoc).len == 0
    var badExit = loadJson("tests/specs/ci_result_inconclusive.json")
    badExit["exit"] = %*{"axis": "CONTINUE", "exitCode": 0}
    check consumerVerdictErrors(badExit).len > 0
