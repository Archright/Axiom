## test_checker_empty_scope.nim — ADR-0025 Amendment G checker contract.
##
## The checker is the admission consumer of the selector's decision envelope.
## It must admit `mode=selected` + `gatewayTestScope=EMPTY` (W8 absent) and
## reject every inconsistent EMPTY envelope. The test runs the real
## `test-gateway-policy-gate` recipe with a materialized decision/oracle
## fixture; it does not reimplement the predicate.

import std/[json, os, osproc, strutils, unittest]

proc repoRoot(): string =
  result = absolutePath(currentSourcePath())
  for _ in 0 ..< 3:
    result = result.parentDir()

proc sha256Of(path: string): string =
  let r = execCmdEx("sha256sum " & quoteShell(path))
  doAssert r.exitCode == 0, r.output
  result = r.output.splitWhitespace()[0]

proc writeJson(path: string; node: JsonNode) =
  writeFile(path, node.pretty() & "\n")

proc baseDecision(): JsonNode =
  %*{
    "schema": "axiom/ci-select-decision/v1",
    "mode": "selected",
    "selectedWorkUnits": ["W1", "W4"],
    "executableWorkUnits": [],
    "shards": [],
    "ciBootstrap": false,
    "gatewayTestScope": "EMPTY",
    "landingPolicyFloor": false,
    "derivedEmpty": true,
    "oracleEvidence": {
      "oracleId": "axiom/oracle-evidence/v1",
      "derivedEmpty": true,
      "derivationDigest": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      "axes": {}
    }
  }

proc baseOracle(): JsonNode =
  %*{"schema": "axiom/oracle-evidence/v1", "derivedEmpty": true, "axes": {}}

type
  Case = object
    name: string
    decision: JsonNode
    oracle: JsonNode
    hashMode: string       ## "good" | "wrong" | "empty"
    oracleMode: string     ## "good" | "missing" | "bad"

proc runGate(td: string; c: Case): tuple[code: int; outp: string] =
  createDir(td)
  createDir(td / "junit")
  let decisionPath = td / "decision.json"
  let oraclePath = td / "oracle-evidence.json"
  writeJson(decisionPath, c.decision)
  if c.oracleMode != "missing":
    writeJson(oraclePath, if c.oracleMode == "bad": baseOracle() else: c.oracle)
    if c.oracleMode == "bad":
      writeJson(oraclePath, %*{"schema": "axiom/oracle-evidence/v1",
                               "derivedEmpty": false, "axes": {}})
  var hash = sha256Of(decisionPath)
  if c.hashMode == "wrong":
    hash = repeat('f', 64)
  elif c.hashMode == "empty":
    hash = ""
  let cmd = "EXPECTED_GATEWAY_TESTS=EMPTY" &
    " GATEWAY_DECISION_DIR=" & quoteShell(td) &
    " EXPECTED_GATEWAY_DECISION_HASH=" & quoteShell(hash) &
    " LANDING_POLICY=config/policy/landing_required_gateway_tests.json" &
    " GATEWAY_JUNIT_DIR=" & quoteShell(td / "junit") &
    " make -f ci/checker.mk test-gateway-policy-gate"
  let r = execCmdEx(cmd, workingDir = repoRoot())
  result = (code: r.exitCode, outp: r.output)
  removeDir(td)

proc positive(name: string; mutate: proc(d: var JsonNode)): Case =
  result = Case(name: name, decision: baseDecision(), oracle: baseOracle(),
                hashMode: "good", oracleMode: "good")
  mutate(result.decision)

proc negative(name: string; mutate: proc(d: var JsonNode);
              hashMode = "good"; oracleMode = "good"): Case =
  result = Case(name: name, decision: baseDecision(), oracle: baseOracle(),
                hashMode: hashMode, oracleMode: oracleMode)
  mutate(result.decision)

suite "checker selected+EMPTY contract (Amendment G)":
  test "selected+EMPTY is admitted":
    let c = Case(name: "selected", decision: baseDecision(), oracle: baseOracle(),
                 hashMode: "good", oracleMode: "good")
    let r = runGate(getTempDir() / "axiom_checker_selected", c)
    check r.code == 0
    check "[policy-gate] RECORDED N/A" in r.outp
    check "mode=selected" in r.outp

  test "mode=none remains admitted":
    var d = baseDecision()
    d["mode"] = %"none"
    d["selectedWorkUnits"] = %[]
    let c = Case(name: "none", decision: d, oracle: baseOracle(),
                 hashMode: "good", oracleMode: "good")
    let r = runGate(getTempDir() / "axiom_checker_none", c)
    check r.code == 0

  test "selected with W2 (ciBootstrap) remains admitted":
    var d = baseDecision()
    d["selectedWorkUnits"] = %["W2"]
    d["ciBootstrap"] = %true
    d["executableWorkUnits"] = %["W2"]
    let c = Case(name: "selected_w2", decision: d, oracle: baseOracle(),
                 hashMode: "good", oracleMode: "good")
    let r = runGate(getTempDir() / "axiom_checker_selected_w2", c)
    check r.code == 0

  test "negative matrix is fail-closed":
    var cases: seq[Case]
    cases.add negative("full+EMPTY", proc(d: var JsonNode) = d["mode"] = %"full")
    cases.add negative("selected+ALL", proc(d: var JsonNode) =
      d["gatewayTestScope"] = %"ALL")
    cases.add negative("selected+W8", proc(d: var JsonNode) =
      d["selectedWorkUnits"] = %["W1", "W8"])
    cases.add negative("executable+W8", proc(d: var JsonNode) =
      d["executableWorkUnits"] = %["W8"])
    cases.add negative("non-empty shards", proc(d: var JsonNode) =
      d["shards"] = %[0])
    cases.add negative("derivedEmpty=false", proc(d: var JsonNode) =
      d["derivedEmpty"] = %false)
    cases.add negative("landingPolicyFloor=true", proc(d: var JsonNode) =
      d["landingPolicyFloor"] = %true)
    cases.add negative("bootstrap true, executable empty", proc(d: var JsonNode) =
      d["ciBootstrap"] = %true)
    cases.add negative("bootstrap false, executable W2", proc(d: var JsonNode) =
      d["executableWorkUnits"] = %["W2"])
    cases.add negative("missing oracle binding", proc(d: var JsonNode) =
      d.delete("oracleEvidence"))
    cases.add negative("short derivationDigest", proc(d: var JsonNode) =
      d["oracleEvidence"]["derivationDigest"] = %"abc")
    cases.add negative("wrong decision hash", proc(d: var JsonNode) = discard,
                       hashMode = "wrong")
    cases.add negative("empty decision hash", proc(d: var JsonNode) = discard,
                       hashMode = "empty")
    cases.add negative("mode=none with selected units", proc(d: var JsonNode) =
      d["mode"] = %"none")
    cases.add negative("mode=none with bootstrap", proc(d: var JsonNode) =
      d["mode"] = %"none"; d["selectedWorkUnits"] = %[]; d["ciBootstrap"] = %true)
    cases.add negative("oracle derivedEmpty=false", proc(d: var JsonNode) = discard,
                       oracleMode = "bad")
    cases.add negative("oracle file missing", proc(d: var JsonNode) = discard,
                       oracleMode = "missing")
    cases.add negative("bad decision schema", proc(d: var JsonNode) =
      d["schema"] = %"axiom/ci-select-decision/v2")
    cases.add negative("selectedWorkUnits not array", proc(d: var JsonNode) =
      d["selectedWorkUnits"] = %"W1")
    cases.add negative("landingPolicyFloor missing", proc(d: var JsonNode) =
      d.delete("landingPolicyFloor"))

    for i, c in cases:
      let r = runGate(getTempDir() / ("axiom_checker_neg_" & $i), c)
      check r.code != 0