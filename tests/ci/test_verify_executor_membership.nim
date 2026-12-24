## test_verify_executor_membership.nim -- contract tests for the restored
## TrustedExecutorSet checker (tools/ci/verify_executor_membership.nim,
## DEBT#484 / issue #690).
##
## The checker is compiled once into a temp directory and then driven as a
## subprocess against the golden trust-state fixtures and live config:
##   0 = member, 1 = fail-closed denial naming the set, 2 = configuration or
##   usage error (fail-closed). The same shared pure predicate is exercised
##   in-process (core/trusted/trust_authority_spec.executorMembershipFromText).

import std/[os, osproc, strutils, unittest]

import ../../src/core/trusted/trust_authority_spec

const
  E1Blob = "65a3c58f305baf46dd9e044316b46a19ccd01ba7"
  E2Blob = "b1561094dd557c800d5e4a65f4e5fc70000621d0"
  AttackerBlob = "e7414d7b9835fa8c163579efb6867ee11c41c182"
  LiveActionBlob = "0a9c8cc934011fe4d990fe2f8ccc9f6d3508e642"
  LiveActionRel = ".github/actions/setup-axiom-toolchain/action.yml"

proc repoRootOf(): string =
  result = absolutePath(currentSourcePath())
  for _ in 0 ..< 3:
    result = result.parentDir()

let repoRoot = repoRootOf()
let fixRoot = repoRoot / "data" / "golden" / "ci_preflight" /
  "executor_authority_manipulation"
let tmpDir = getTempDir() / ("verify_exec_membership_" & $getCurrentProcessId())
createDir(tmpDir)
let checkerBin = tmpDir / "verify_executor_membership"

let (compileOut, compileCode) = execCmdEx(
  "nim c --hints:off --warnings:off -o:" & quoteShell(checkerBin) & " " &
  quoteShell(repoRoot / "tools" / "ci" / "verify_executor_membership.nim"),
  options = {poUsePath, poStdErrToStdOut}, workingDir = repoRoot)

proc runChecker(args: seq[string]): tuple[output: string, code: int] =
  var cmd = quoteShell(checkerBin)
  for a in args:
    cmd &= " " & quoteShell(a)
  let r = execCmdEx(cmd, options = {poUsePath, poStdErrToStdOut}, workingDir = repoRoot)
  (r.output, r.exitCode)

suite "verify_executor_membership checker contract":

  test "checker compiles":
    check compileCode == 0

  test "Phase 0 {E1}: E1 admitted, E2 and attacker denied":
    let rE1 = runChecker(@[fixRoot / "main" / "phase0", E1Blob])
    check rE1.code == 0
    check "in trusted executor set" in rE1.output
    let rE2 = runChecker(@[fixRoot / "main" / "phase0", E2Blob])
    check rE2.code == 1
    check "not in trusted executor set" in rE2.output
    let rAtt = runChecker(@[fixRoot / "main" / "phase0", AttackerBlob])
    check rAtt.code == 1

  test "post-merge {E1,E2}: E2 admitted, attacker denied":
    let rE2 = runChecker(@[fixRoot / "main" / "post-merge", E2Blob])
    check rE2.code == 0
    let rAtt = runChecker(@[fixRoot / "main" / "post-merge", AttackerBlob])
    check rAtt.code == 1

  test "main-root-only contract: PR-head workspace set is never consulted":
    let ws1 = fixRoot / "pr-head" / "manipulated-1"
    let rMain = runChecker(@[fixRoot / "main" / "phase0", AttackerBlob])
    let rWs = runChecker(@[ws1, AttackerBlob])
    check rMain.code == 1
    check rWs.code == 0
    # the checker accepts no config argument: a third positional argument is a
    # usage error, never an alternate trust basis.
    let rExtra = runChecker(@[fixRoot / "main" / "phase0", E1Blob,
      ws1 / "config" / "executor_authority.json"])
    check rExtra.code == 2

  test "live config admits the live action blob and E1, denies the attacker":
    let rLiveAction = runChecker(@[repoRoot, LiveActionBlob])
    check rLiveAction.code == 0
    let rLiveE1 = runChecker(@[repoRoot, E1Blob])
    check rLiveE1.code == 0
    let rLiveAtt = runChecker(@[repoRoot, AttackerBlob])
    check rLiveAtt.code == 1

  test "configuration errors fail closed (verdict 2)":
    let rMalformed = runChecker(@[fixRoot / "main" / "phase0", "zz"])
    check rMalformed.code == 2
    let rNoRoot = runChecker(@[tmpDir / "absent-root", E1Blob])
    check rNoRoot.code == 2
    let rNoSet = runChecker(@[tmpDir, E1Blob])
    check rNoSet.code == 2
    let rUsage = runChecker(@[fixRoot / "main" / "phase0"])
    check rUsage.code == 2
    let rUsage2 = runChecker(@[])
    check rUsage2.code == 2

  test "shared pure predicate: malformed JSON and malformed entry are verdict 2":
    let badJson = executorMembershipFromText("{ not json", "mem", E1Blob)
    check badJson.code == 2
    let badEntry = executorMembershipFromText("{\"trusted\": [\"not-an-oid\"]}",
      "mem", E1Blob)
    check badEntry.code == 2
    let badBlob = executorMembershipFromText("{\"trusted\": []}", "mem", "zz")
    check badBlob.code == 2
    let missing = executorMembershipFromText("{}", "mem", E1Blob)
    check missing.code == 2
    let commented = executorMembershipFromText(
      "// doc comment\n{\"trusted\": [\"" & E1Blob & "\"]}", "mem", E1Blob)
    check commented.code == 0

  test "single-segment exit codes match the documented verdicts":
    let r1 = runChecker(@[fixRoot / "main" / "phase0", "zz"])
    check r1.output.strip().startsWith(ExecutorMembershipPrefix)

removeDir(tmpDir)
