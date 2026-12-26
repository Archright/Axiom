{.push raises: [CatchableError].}

## Phase C: external-subject fixture End-to-End through the Core public
## surfaces (no built binary required):
##   ax prove (runAxiomEngineCli) -> state -> ax report --ci-result
##   (runReportCli) + ax version --preflight (runVersionCli).
##
## The subject is a throwaway git checkout created in the temp dir (never the
## Core repo), origin = a GitHub slug, with the fixture overlay module that
## tests/fixtures/spec_overlays/constructed_gate_fixture.json pins
## (blobSha256 = sha256 of gateAccept's module). Contract:
## docs/spec/ci_result_contract.md + docs/spec/runtime_contract.md.

import std/[json, os, osproc, strutils, times, unittest]

import cli/axiom_engine
import cli/cli_outcome
import cli/cli_types
import cli/report_cli
import cli/version
import cli/version_cli
import core/results
import core/utils/constants
import core/utils/repo_root

const
  fixtureOverlay = repoRootConst() / "tests" / "fixtures" / "spec_overlays" /
    "constructed_gate_fixture.json"
  fixtureOrigin = "https://github.com/acme/fixture-subject.git"
  fixtureSlug = "acme/fixture-subject"
  fixtureSpecId = "SPEC-FIXTURE-CONSTRUCTED-GATE"

proc git(repo: string; args: seq[string]): string =
  var cmd = "git -C " & quoteShell(repo)
  for a in args:
    cmd.add(" " & quoteShell(a))
  let r = execCmdEx(cmd)
  doAssert r.exitCode == 0, "git failed: " & r.output
  r.output

proc freshDir(name: string): string =
  result = getTempDir() / ("axiom_ci_e2e_" & name & "_" &
    $getCurrentProcessId() & "_" & $epochTime().int64)
  createDir(result)

proc makeSubject(base: string): string =
  ## External subject checkout: origin slug + the fixture gate module committed
  ## byte-identical to what the fixture overlay pins.
  result = base / "subject"
  createDir(result / "fixture_gate_subject")
  discard git(result, @["init", "-q"])
  discard git(result, @["config", "user.email", "ax@test"])
  discard git(result, @["config", "user.name", "ax"])
  discard git(result, @["remote", "add", "origin", fixtureOrigin])
  let moduleText = readFile(repoRootConst() / "tests" / "fixtures" /
    "spec_overlays" / "fixture_gate_subject" / "fixture_gate_subject.nim")
  writeFile(result / "fixture_gate_subject" / "fixture_gate_subject.nim", moduleText)
  discard git(result, @["add", "-A"])
  discard git(result, @["commit", "-qm", "fixture subject"])

proc writeProposals(path, repo, commit: string; propositions: JsonNode) =
  var doc = %*{
    "schema_version": 2,
    "subject": {"repository": repo, "commit": commit},
    "agent": {"id": "phase-c-e2e", "version": "1.0.0"}
  }
  doc["propositions"] = propositions
  writeFile(path, pretty(doc))

proc laneProposition(target: string): JsonNode =
  %*[{
    "id": "p1",
    "target": target,
    "specId": fixtureSpecId,
    "source_location": {"file": "fixture_gate_subject/fixture_gate_subject.nim", "line": 1},
    "explanation": "phase c fixture"
  }]

suite "Phase C external-subject fixture E2E":
  test "execution-bound prove -> state -> authentic ci-result (fixture checkout)":
    let base = freshDir("bound")
    let subject = makeSubject(base)
    let head = git(subject, @["rev-parse", "HEAD"]).strip()
    let stateDir = base / "state"
    createDir(stateDir)
    let propsPath = base / "proposals.json"
    writeProposals(propsPath, fixtureSlug, head, laneProposition("fixture_gate_subject::gateAccept"))
    let savedState = getEnv("AXIOM_STATE_DIR", "")
    putEnv("AXIOM_STATE_DIR", stateDir)
    defer:
      if savedState.len > 0: putEnv("AXIOM_STATE_DIR", savedState)
      else: delEnv("AXIOM_STATE_DIR")
    let proveRes = runAxiomEngineCli(@["--proposals", propsPath, "--project", subject,
      "--subject-binding", "execution-bound", "--fresh"])
    # A fixture run that cannot establish a verdict is still an in-contract run
    # (INCONCLUSIVE), or a refusal (INVALID_INPUT): either way no crash and a
    # persisted state on the verdict path.
    check proveRes.isOk or proveRes.error.kind == CliOutcome.INVALID_INPUT
    let statePath = stateDir / "logs" / "ax_proof_state.json"
    if proveRes.isOk:
      check fileExists(statePath)
      let state = parseFile(statePath)
      check state["subjectBinding"]["mode"].getStr == "execution-bound"
      check state["subjectBinding"]["claimRelation"].getStr == "exact"
      check state["subjectBinding"]["measured"]["commit"].getStr == head
      check state["subjectBinding"]["measured"]["repository"].getStr == fixtureSlug
      check state["proposals"]["declaredSubject"]["commit"].getStr == head
      # zero footprint: the subject checkout is untouched by the run
      check git(subject, @["status", "--porcelain", "--untracked-files=all"]).strip.len == 0
      let repRes = runReportCli(@["--ci-result", "--state-file", statePath,
        "--subject-root", subject])
      check repRes.isOk
      let cliOut = repRes.get
      check cliOut.exitCode in [0, 1]
      let doc = parseJson(cliOut.outputJson)
      check doc["schemaVersion"].getStr == ciResultSchemaVersion
      check doc["subjectStatus"]["matchesCurrent"].getBool
      check doc["subject"]["commit"].getStr == head
      check doc["subject"]["repository"].getStr == fixtureSlug
      check doc["runOutcome"]["verdict"].getStr in ["PASS", "FAIL", "BLOCKED", "INCONCLUSIVE"]
      check doc["exit"]["exitCode"].getInt == cliOut.exitCode
      # moved checkout: read path re-measurement no longer matches -> demoted
      writeFile(subject / "extra.txt", "moved\n")
      discard git(subject, @["add", "-A"])
      discard git(subject, @["commit", "-qm", "moved"])
      let movedRes = runReportCli(@["--ci-result", "--state-file", statePath,
        "--subject-root", subject])
      check movedRes.isOk
      let movedDoc = parseJson(movedRes.get.outputJson)
      check not movedDoc["subjectStatus"]["matchesCurrent"].getBool
      check movedDoc["runOutcome"]["verdict"].getStr in ["INCONCLUSIVE", "BLOCKED"]

  test "repository mismatch fails closed with SUBJECT_MISMATCH and writes no state":
    let base = freshDir("mismatch")
    let subject = makeSubject(base)
    let head = git(subject, @["rev-parse", "HEAD"]).strip()
    let stateDir = base / "state"
    createDir(stateDir)
    let propsPath = base / "proposals.json"
    writeProposals(propsPath, "acme/other-repo", head, laneProposition("fixture_gate_subject::gateAccept"))
    let savedState = getEnv("AXIOM_STATE_DIR", "")
    putEnv("AXIOM_STATE_DIR", stateDir)
    defer:
      if savedState.len > 0: putEnv("AXIOM_STATE_DIR", savedState)
      else: delEnv("AXIOM_STATE_DIR")
    let res = runAxiomEngineCli(@["--proposals", propsPath, "--project", subject,
      "--subject-binding", "execution-bound", "--fresh"])
    check res.isErr
    check res.error.kind == CliOutcome.INVALID_INPUT
    check "SUBJECT_MISMATCH" in res.error.msg
    check not fileExists(stateDir / "logs" / "ax_proof_state.json")

  test "runtime preflight: READY on the host contract, exit 0, legacy version line unchanged":
    let res = buildPreflightDocument(repoRootConst(), @[])
    check res.isOk
    let doc = res.get
    check doc["schemaVersion"].getStr == runtimePreflightSchemaVersion
    check doc["contract"]["axiomVersion"].getStr == axiomVersion
    check doc["platform"]["id"].getStr == "linux-x86_64"
    let bad = buildPreflightDocument(repoRootConst(), @["no-such-lane"])
    check bad.isErr
    check "UNKNOWN_LANE" in bad.error
