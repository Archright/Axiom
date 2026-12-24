## test_gateway_shard_scope_audit.nim — per-shard toolchainScope audit contract.
##
## Subject: `bin/impact_closure_selector --shard-scope-audit <policy> <workflow>
## <shard-count>` (tools/ci/impact_closure_selector.nim §9d), the fail-closed
## audit behind `make test-gateway-shard-audit`.
##
## Pinned contract:
##   1. Scope(shard) = max_{t in Tests(shard)} Requirement(t) with nim < full,
##      over the sorted policy testPath list partitioned by NR % 8 == SHARD
##      (1-based line number, i.e. index mod 8).
##   2. the shipped policy (13 tests) derives shard 3 = full and every other
##      shard = nim, and matches the shipped gateway-shard matrix.
##   3. every malformed input fails closed (exit 1): missing/unknown/duplicate
##      toolchainScope, moved/duplicate testPath, empty shard, wrong shard
##      count, missing/mis-keyed/mis-scoped matrix include entries, unknown
##      matrix keys, hardcoded setup provision-scope, ungated Project deps,
##      removed audit/run steps.

import std/[json, os, osproc, strutils, unittest]

const
  PolicyRel = "config/policy/landing_required_gateway_tests.json"
  WorkflowRel = ".github/workflows/runner-pool-acceptance.yml"

proc repoRoot(): string =
  result = absolutePath(currentSourcePath())
  for _ in 0 ..< 3:
    result = result.parentDir()

var
  selBin = ""
  tmpCounter = 0

proc compileSelector(): string =
  let bin = getTempDir() / "shard_scope_selector_" & $getCurrentProcessId()
  if fileExists(bin):
    return bin
  let root = repoRoot()
  let (outp, code) = execCmdEx(
    "nim c --hints:off --skipParentCfg --skipProjCfg --skipUserCfg " &
    "--noNimblePath --path:" & quoteShell(root / "src") & " --path:" &
    quoteShell(root / "tools") & " -o:" & quoteShell(bin) & " " &
    quoteShell(root / "tools/ci/impact_closure_selector.nim"))
  doAssert code == 0, "selector compile failed:\n" & outp
  result = bin

proc runAudit(policyPath, workflowPath: string;
              shardCount: string = "8"): tuple[outp: string, code: int] =
  let cmd = quoteShell(selBin) & " --shard-scope-audit " &
    quoteShell(policyPath) & " " & quoteShell(workflowPath) & " " & shardCount
  let (o, c) = execCmdEx(cmd, workingDir = repoRoot())
  result = (o, c)

proc tempPath(tag: string): string =
  inc tmpCounter
  result = getTempDir() / ("shard_scope_" & tag & "_" & $getCurrentProcessId() &
                           "_" & $tmpCounter)

proc writeTemp(tag, content: string): string =
  result = tempPath(tag)
  writeFile(result, content)

proc loadPolicy(): JsonNode =
  parseFile(repoRoot() / PolicyRel)

proc policyText(node: JsonNode): string =
  node.pretty(2) & "\n"

proc workflowText(): string =
  readFile(repoRoot() / WorkflowRel)

proc auditWithPolicy(node: JsonNode; tag: string): tuple[outp: string, code: int] =
  let p = writeTemp(tag & ".json", policyText(node))
  defer: removeFile(p)
  runAudit(p, repoRoot() / WorkflowRel)

proc auditWithWorkflow(text: string; tag: string): tuple[outp: string, code: int] =
  let w = writeTemp(tag & ".yml", text)
  defer: removeFile(w)
  runAudit(repoRoot() / PolicyRel, w)

proc setShardScope(wf: string; shard, fromScope, toScope: string;
                   tag: string): tuple[outp: string, code: int] =
  let needle = "          - shard: " & shard & "\n            provision_scope: " & fromScope
  doAssert needle in wf, "fixture needle missing for shard " & shard
  let mutated = wf.replace(needle,
    "          - shard: " & shard & "\n            provision_scope: " & toScope)
  auditWithWorkflow(mutated, tag)

suite "shard-scope audit: shipped policy and workflow":
  setup:
    if selBin.len == 0:
      selBin = compileSelector()

  test "shipped policy derives shard 3 = full and the rest nim":
    let r = runAudit(repoRoot() / PolicyRel, repoRoot() / WorkflowRel)
    check r.code == 0
    check "[shard-scope-audit] OK" in r.outp
    check "shard=3 required=full workflow=full" in r.outp
    for s in ["0", "1", "2", "4", "5", "6", "7"]:
      check "shard=" & s & " required=nim workflow=nim" in r.outp
    check "13 tests over 8 shards" in r.outp

  test "shard count other than 8 fails closed":
    let r = runAudit(repoRoot() / PolicyRel, repoRoot() / WorkflowRel, "4")
    check r.code == 1
    check "shard count must be exactly 8" in r.outp

suite "shard-scope audit: policy negative matrix (fail-closed)":
  setup:
    if selBin.len == 0:
      selBin = compileSelector()

  test "missing toolchainScope fails":
    var d = loadPolicy()
    d["tests"][0].delete("toolchainScope")
    let r = auditWithPolicy(d, "missing_scope")
    check r.code == 1
    check "toolchainScope missing" in r.outp

  test "unknown toolchainScope fails":
    var d = loadPolicy()
    d["tests"][0]["toolchainScope"] = %"runtime"
    let r = auditWithPolicy(d, "unknown_scope")
    check r.code == 1
    check "unknown toolchainScope 'runtime'" in r.outp

  test "non-string toolchainScope fails":
    var d = loadPolicy()
    d["tests"][0]["toolchainScope"] = %1
    let r = auditWithPolicy(d, "nonstring_scope")
    check r.code == 1
    check "toolchainScope missing or not a string" in r.outp

  test "duplicate testPath fails":
    var d = loadPolicy()
    d["tests"][1]["testPath"] = d["tests"][0]["testPath"]
    let r = auditWithPolicy(d, "dup_path")
    check r.code == 1
    check "duplicate testPath" in r.outp

  test "moved (missing) testPath fails":
    var d = loadPolicy()
    d["tests"][0]["testPath"] = %"tests/gateway/does_not_exist_feature_test.nim"
    let r = auditWithPolicy(d, "moved_path")
    check r.code == 1
    check "does not resolve" in r.outp

  test "duplicate policyId fails":
    var d = loadPolicy()
    d["tests"][1]["policyId"] = d["tests"][0]["policyId"]
    let r = auditWithPolicy(d, "dup_id")
    check r.code == 1
    check "duplicate policyId" in r.outp

  test "misdistribution (empty shard) fails":
    var d = loadPolicy()
    # keep only 7 tests: index 0..6 land in shards 1..7, so shard 0 is empty
    var kept = newJArray()
    for i in 0 ..< min(7, d["tests"].len):
      kept.add d["tests"][i]
    d["tests"] = kept
    let r = auditWithPolicy(d, "misdistribution")
    check r.code == 1
    check "misdistribution" in r.outp or "has no tests" in r.outp

  test "raising a shard requirement without the workflow fails":
    var d = loadPolicy()
    # shard 0 (hotspot_coverage) -> full makes workflow nim != required full
    for i in 0 ..< d["tests"].len:
      if d["tests"][i]["testPath"].getStr().endsWith("hotspot_coverage_feature_test.nim"):
        d["tests"][i]["toolchainScope"] = %"full"
    let r = auditWithPolicy(d, "raise_requirement")
    check r.code == 1
    check "shard 0 workflow provision_scope=nim != required max=full" in r.outp

  test "max semantics: a full test promotes its shard above nim tests":
    var d = loadPolicy()
    # run_gate sorts at index 12 -> shard 5 (two tests in that shard: core_invariant=nim,
    # run_gate=full): the shard requirement is the maximum = full, not first-seen.
    for i in 0 ..< d["tests"].len:
      if d["tests"][i]["testPath"].getStr().endsWith("run_gate_feature_test.nim"):
        d["tests"][i]["toolchainScope"] = %"full"
    let r = auditWithPolicy(d, "max_semantics")
    check r.code == 1
    check "shard 5 workflow provision_scope=nim != required max=full" in r.outp

suite "shard-scope audit: workflow negative matrix (fail-closed)":
  setup:
    if selBin.len == 0:
      selBin = compileSelector()

  test "shard 3 downgraded to nim fails":
    let r = setShardScope(workflowText(), "3", "full", "nim", "downgrade_3")
    check r.code == 1
    check "shard 3 workflow provision_scope=nim != required max=full" in r.outp

  test "nim shard upgraded to full fails":
    let r = setShardScope(workflowText(), "0", "nim", "full", "upgrade_0")
    check r.code == 1
    check "shard 0 workflow provision_scope=full != required max=nim" in r.outp

  test "unknown matrix scope value fails":
    let r = setShardScope(workflowText(), "3", "full", "runtime", "bad_scope")
    check r.code == 1
    check "provision_scope invalid" in r.outp

  test "missing include entry fails":
    let wf = workflowText()
    let entryText = "          - shard: 7\n            provision_scope: nim\n"
    check entryText in wf
    let r = auditWithWorkflow(wf.replace(entryText, ""), "missing_entry")
    check r.code == 1

  test "duplicated shard entry fails":
    let wf = workflowText()
    let entryText = "          - shard: 7\n            provision_scope: nim\n"
    let dup = "          - shard: 7\n            provision_scope: nim\n" &
              "          - shard: 6\n            provision_scope: nim\n"
    let r = auditWithWorkflow(wf.replace(entryText, dup), "dup_entry")
    check r.code == 1

  test "unknown key in an include entry fails":
    let wf = workflowText()
    let entryText = "          - shard: 7\n            provision_scope: nim\n"
    let r = auditWithWorkflow(wf.replace(entryText,
      "          - shard: 7\n            provision_scope: nim\n            extra: x\n"),
      "unknown_key")
    check r.code == 1
    check "unknown key" in r.outp

  test "hardcoded setup provision-scope fails":
    let wf = workflowText().replace(
      "          provision-scope: ${{ matrix.provision_scope }}\n          cache-save-enabled: 'false'\n          cache-build-source: ${{ inputs.target_sha || github.sha }}\n          skip-nimble-install: 'true'",
      "          provision-scope: 'nim'\n          cache-save-enabled: 'false'\n          cache-build-source: ${{ inputs.target_sha || github.sha }}\n          skip-nimble-install: 'true'")
    check wf != workflowText()
    let r = auditWithWorkflow(wf, "hardcoded_scope")
    check r.code == 1
    check "setup provision-scope must be" in r.outp

  test "ungated Project deps fails":
    let wf = workflowText().replace(
      "        if: matrix.provision_scope == 'full'\n        run: |\n          set -euo pipefail\n          export PATH=\"$HOME/.choosenim/toolchains/nim-2.2.10/bin:$PATH\"\n          nimble install -y --depsOnly",
      "        run: |\n          set -euo pipefail\n          export PATH=\"$HOME/.choosenim/toolchains/nim-2.2.10/bin:$PATH\"\n          nimble install -y --depsOnly")
    check wf != workflowText()
    let r = auditWithWorkflow(wf, "ungated_deps")
    check r.code == 1
    check "Project deps must be gated" in r.outp

  test "missing partition audit step fails":
    let wf = workflowText().replace(
      "        run: make test-gateway-shard-audit SHARD_COUNT=8",
      "        run: echo skipped-audit")
    check wf != workflowText()
    let r = auditWithWorkflow(wf, "missing_audit")
    check r.code == 1
    check "partition audit step" in r.outp

  test "missing gateway-shard job fails":
    let wf = workflowText().replace("  gateway-shard:\n", "  gateway-shard-renamed:\n")
    check wf != workflowText()
    let r = auditWithWorkflow(wf, "missing_job")
    check r.code == 1
    check "gateway-shard job not found" in r.outp
