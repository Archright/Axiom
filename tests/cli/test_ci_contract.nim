{.push raises: [CatchableError].}

## Tests for the external-subject CI contract (P1 execution-bound subject
## binding + P2 canonical CI result `ax report --ci-result`).
##
## Contract: docs/spec/ci_result_contract.md (schema: docs/spec/schemas/axiom.ci-result.v1.schema.json).

import std/[json, os, osproc, strutils, times, unittest]

import cli/axiom_engine
import cli/proposition_intake
import cli/report_cli
import cli/rust_lane_cli
import cli/verdict_display
import cli/cli_outcome
import cli/cli_types
import core/crypto/hash_kernel
import core/results
import core/utils/constants
import core/utils/decision_algebra
import core/utils/repo_root
import verification/report_engine
import verification/accounting/execution_context
import verification/accounting/run_accounting
import verification/obligation/verification_decision_authority

const
  fixtureSpecDir = repoRootConst() / "tests" / "fixtures" / "spec_overlays"
  fixtureSpecId = "SPEC-FIXTURE-CONSTRUCTED-GATE"
  fixtureSpecRelPath = "constructed_gate_fixture.json"
  fixtureOrigin = "https://github.com/acme/fixture-subject.git"
  fixtureSlug = "acme/fixture-subject"

proc git(repo: string; args: seq[string]): tuple[outp: string; code: int] =
  var cmd = "git -C " & quoteShell(repo)
  for a in args:
    cmd.add(" " & quoteShell(a))
  let r = execCmdEx(cmd)
  (r.output, r.exitCode)

proc freshTempDir(name: string): string =
  result = getTempDir() / ("axiom_ci_contract_" & name & "_" &
    $getCurrentProcessId() & "_" & $epochTime().int64)
  createDir(result)

proc subjectRepo(base: string; origin: string = fixtureOrigin): string =
  let repo = base / "subject"
  createDir(repo)
  discard git(repo, @["init", "-q"])
  discard git(repo, @["config", "user.email", "ax@test"])
  discard git(repo, @["config", "user.name", "ax"])
  if origin.len > 0:
    discard git(repo, @["remote", "add", "origin", origin])
  createDir(repo / "fixture_gate_subject")
  writeFile(repo / "fixture_gate_subject" / "fixture_gate_subject.nim",
    "proc gateAccept*(c: int): bool = c == 2 or c == 9 or c == 11 or c == 127\n")
  discard git(repo, @["add", "-A"])
  discard git(repo, @["commit", "-qm", "init"])
  let head = git(repo, @["rev-parse", "HEAD"])
  doAssert head.code == 0, head.outp
  repo

proc commitAnother(repo: string; label: string): string =
  writeFile(repo / "extra.txt", label & "\n")
  discard git(repo, @["add", "-A"])
  discard git(repo, @["commit", "-qm", label])
  let head = git(repo, @["rev-parse", "HEAD"])
  doAssert head.code == 0, head.outp
  head.outp.strip()

proc proposalsJson(repoClaim, commitClaim: string): JsonNode =
  %*{
    "schema_version": 2,
    "subject": {"repository": repoClaim, "commit": commitClaim},
    "agent": {"id": "test-agent", "version": "1.0.0"},
    "propositions": [{
      "id": "prop-1",
      "target": "fixture_gate_subject::gateAccept",
      "specId": fixtureSpecId,
      "source_location": {"file": "fixture_gate_subject.nim", "line": 1},
      "explanation": "fixture gate"
    }]
  }

# ---------------------------------------------------------------------------
# P1 selector vocabulary / remote normalization (pure)
# ---------------------------------------------------------------------------

suite "P1 subject binding selector":
  test "flag absent and env absent defaults to static":
    delEnv(executionBoundSubjectEnv)
    let res = resolveSubjectBindingMode("")
    check res.isOk
    check res.get == sbmStatic
  test "explicit static and execution-bound parse":
    delEnv(executionBoundSubjectEnv)
    check resolveSubjectBindingMode("static").get == sbmStatic
    check resolveSubjectBindingMode("execution-bound").get == sbmExecutionBound
  test "unknown value fails closed":
    delEnv(executionBoundSubjectEnv)
    let res = resolveSubjectBindingMode("dynamic")
    check res.isErr
    check res.error.contains("--subject-binding must be one of")
  test "env selector alone is honored":
    putEnv(executionBoundSubjectEnv, "execution-bound")
    defer: delEnv(executionBoundSubjectEnv)
    check resolveSubjectBindingMode("").get == sbmExecutionBound
  test "flag equals env is accepted":
    putEnv(executionBoundSubjectEnv, "execution-bound")
    defer: delEnv(executionBoundSubjectEnv)
    check resolveSubjectBindingMode("execution-bound").get == sbmExecutionBound
  test "flag and env disagree fail closed SUBJECT_BINDING_CONFLICT":
    putEnv(executionBoundSubjectEnv, "static")
    defer: delEnv(executionBoundSubjectEnv)
    let res = resolveSubjectBindingMode("execution-bound")
    check res.isErr
    check res.error.contains("SUBJECT_BINDING_CONFLICT")

suite "P1 git remote normalization":
  test "https / ssh / git / scp forms normalize to owner/repo":
    check normalizeGitRemoteToSlug("https://github.com/acme/subject.git").get == "acme/subject"
    check normalizeGitRemoteToSlug("https://github.com/acme/subject").get == "acme/subject"
    check normalizeGitRemoteToSlug("ssh://git@github.com/acme/subject.git").get == "acme/subject"
    check normalizeGitRemoteToSlug("git://github.com/acme/subject.git").get == "acme/subject"
    check normalizeGitRemoteToSlug("git@github.com:acme/subject.git").get == "acme/subject"
  test "local paths and file URLs are rejected":
    check normalizeGitRemoteToSlug("/home/u/repo").isErr
    check normalizeGitRemoteToSlug("file:///home/u/repo").isErr
    check normalizeGitRemoteToSlug("relative/repo").isErr
    check normalizeGitRemoteToSlug("").isErr
    check normalizeGitRemoteToSlug("https://github.com/too/many/segments").isErr

# ---------------------------------------------------------------------------
# P1 execution-bound measurement against a real temp git checkout
# ---------------------------------------------------------------------------

suite "P1 execution-bound intake (real git checkout)":
  test "exact commit binds; declared claim preserved; measured identity recorded":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let base = freshTempDir("exact")
    let repo = subjectRepo(base)
    let commitClaim = git(repo, @["rev-parse", "HEAD"]).outp.strip()
    let tree = git(repo, @["rev-parse", "HEAD^{tree}"]).outp.strip()
    let stateDir = base / "state"
    createDir(stateDir)
    let propsPath = base / "propositions.json"
    writeFile(propsPath, pretty(proposalsJson(fixtureSlug, commitClaim)))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
      stateDirOverride = stateDir, bindingMode = sbmExecutionBound,
      projectRoot = repo)
    check res.ok
    let intake = res.value
    check intake.subjectBindingMode == sbmExecutionBound
    check intake.subjectRepository == fixtureSlug
    check intake.subjectCommit == commitClaim
    check intake.effectiveSubjectRepository == fixtureSlug
    check intake.effectiveSubjectCommit == commitClaim
    check intake.documentSha256.len == 64
    let b = intake.subjectBinding
    check b["schemaVersion"].getStr == ciSubjectBindingSchemaVersion
    check b["mode"].getStr == "execution-bound"
    check b["enforcement"].getStr == "execution-bound"
    check b["claimsBoundToMeasurement"].getBool
    check b["claimRelation"].getStr == "exact"
    check b["declared"]["repository"].getStr == fixtureSlug
    check b["declared"]["commit"].getStr == commitClaim
    check b["measured"]["repository"].getStr == fixtureSlug
    check b["measured"]["commit"].getStr == commitClaim
    check b["measured"]["tree"].getStr == tree
    # zero-footprint: checkout untouched
    check git(repo, @["status", "--porcelain"]).outp.strip().len == 0

  test "PR-head claim that is an ancestor of the measured commit binds as ancestor":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let base = freshTempDir("ancestor")
    let repo = subjectRepo(base)
    let claimCommit = git(repo, @["rev-parse", "HEAD"]).outp.strip()
    let measured = commitAnother(repo, "merge result")
    let stateDir = base / "state"
    createDir(stateDir)
    let propsPath = base / "propositions.json"
    writeFile(propsPath, pretty(proposalsJson(fixtureSlug, claimCommit)))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
      stateDirOverride = stateDir, bindingMode = sbmExecutionBound,
      projectRoot = repo)
    check res.ok
    check res.value.subjectCommit == claimCommit
    check res.value.effectiveSubjectCommit == measured
    check res.value.subjectBinding["claimRelation"].getStr == "ancestor"
    check res.value.subjectBinding["measured"]["commit"].getStr == measured

  test "repository identity mismatch fails closed SUBJECT_MISMATCH":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let base = freshTempDir("repomismatch")
    let repo = subjectRepo(base, origin = "https://github.com/acme/other.git")
    let commitClaim = git(repo, @["rev-parse", "HEAD"]).outp.strip()
    let stateDir = base / "state"
    createDir(stateDir)
    let propsPath = base / "propositions.json"
    writeFile(propsPath, pretty(proposalsJson(fixtureSlug, commitClaim)))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
      stateDirOverride = stateDir, bindingMode = sbmExecutionBound,
      projectRoot = repo)
    check res.isErr
    check res.error.contains("SUBJECT_MISMATCH")
    check not fileExists(stateDir / "specs" / fixtureSpecRelPath)

  test "declared commit absent/unrelated fails closed SUBJECT_MISMATCH":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let base = freshTempDir("commitmismatch")
    let repo = subjectRepo(base)
    let stateDir = base / "state"
    createDir(stateDir)
    let propsPath = base / "propositions.json"
    writeFile(propsPath,
      pretty(proposalsJson(fixtureSlug, "0000000000000000000000000000000000000000")))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
      stateDirOverride = stateDir, bindingMode = sbmExecutionBound,
      projectRoot = repo)
    check res.isErr
    check res.error.contains("SUBJECT_MISMATCH")
    check not fileExists(stateDir / "specs" / fixtureSpecRelPath)

  test "dirty tracked worktree fails closed (unmeasurable)":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let base = freshTempDir("dirty")
    let repo = subjectRepo(base)
    let commitClaim = git(repo, @["rev-parse", "HEAD"]).outp.strip()
    writeFile(repo / "fixture_gate_subject" / "fixture_gate_subject.nim",
      "proc gateAccept*(c: int): bool = true\n")
    let stateDir = base / "state"
    createDir(stateDir)
    let propsPath = base / "propositions.json"
    writeFile(propsPath, pretty(proposalsJson(fixtureSlug, commitClaim)))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
      stateDirOverride = stateDir, bindingMode = sbmExecutionBound,
      projectRoot = repo)
    check res.isErr
    check res.error.contains("SUBJECT_BINDING_UNMEASURABLE")

  test "local-path origin is not a repository identity (unmeasurable)":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let base = freshTempDir("localorigin")
    let repo = subjectRepo(base, origin = "")
    discard git(repo, @["remote", "add", "origin", "/tmp/local/origin"])
    let commitClaim = git(repo, @["rev-parse", "HEAD"]).outp.strip()
    let stateDir = base / "state"
    createDir(stateDir)
    let propsPath = base / "propositions.json"
    writeFile(propsPath, pretty(proposalsJson(fixtureSlug, commitClaim)))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
      stateDirOverride = stateDir, bindingMode = sbmExecutionBound,
      projectRoot = repo)
    check res.isErr
    check res.error.contains("SUBJECT_BINDING_UNMEASURABLE")

  test "execution-bound without project root fails closed SUBJECT_BINDING_UNAVAILABLE":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let base = freshTempDir("noproject")
    let stateDir = base / "state"
    createDir(stateDir)
    let propsPath = base / "propositions.json"
    writeFile(propsPath, pretty(proposalsJson(fixtureSlug,
      "0000000000000000000000000000000000000000")))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
      stateDirOverride = stateDir, bindingMode = sbmExecutionBound,
      projectRoot = "")
    check res.isErr
    check res.error.contains("SUBJECT_BINDING_UNAVAILABLE")

  test "env claim cross-check still applies before measurement":
    let base = freshTempDir("envcross")
    let repo = subjectRepo(base)
    let commitClaim = git(repo, @["rev-parse", "HEAD"]).outp.strip()
    let stateDir = base / "state"
    createDir(stateDir)
    let propsPath = base / "propositions.json"
    writeFile(propsPath, pretty(proposalsJson(fixtureSlug, commitClaim)))
    putEnv(subjectCommitEnv, "1111111111111111111111111111111111111111")
    defer: delEnv(subjectCommitEnv)
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
      stateDirOverride = stateDir, bindingMode = sbmExecutionBound,
      projectRoot = repo)
    check res.isErr
    check res.error.contains("SUBJECT_MISMATCH")

  test "existing commit pin is rebound to the measured commit; blob pin untouched":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let base = freshTempDir("rebind")
    let repo = subjectRepo(base)
    let claimCommit = git(repo, @["rev-parse", "HEAD"]).outp.strip()
    let measured = commitAnother(repo, "merge")
    let stateDir = base / "state"
    createDir(stateDir)
    let customSpecDir = base / "spec"
    createDir(customSpecDir)
    var overlay = parseJson(readFile(fixtureSpecDir / fixtureSpecRelPath))
    overlay["subject"]["commit"] = %"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    let originalBlob = overlay["subject"]["blobSha256"].getStr
    writeFile(customSpecDir / fixtureSpecRelPath, pretty(overlay))
    let propsPath = base / "propositions.json"
    writeFile(propsPath, pretty(proposalsJson(fixtureSlug, claimCommit)))
    let res = ingestPropositionsFile(propsPath, specDir = customSpecDir,
      stateDirOverride = stateDir, bindingMode = sbmExecutionBound,
      projectRoot = repo)
    check res.ok
    let installed = parseJson(readFile(stateDir / "specs" / fixtureSpecRelPath))
    check installed["subject"]["repository"].getStr == fixtureSlug
    check installed["subject"]["commit"].getStr == measured
    check installed["subject"]["blobSha256"].getStr == originalBlob

  test "static mode ignores the checkout and records no measured binding":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let base = freshTempDir("static")
    let repo = subjectRepo(base)
    let stateDir = base / "state"
    createDir(stateDir)
    let propsPath = base / "propositions.json"
    writeFile(propsPath, pretty(proposalsJson(fixtureSlug,
      "0123456789abcdef0123456789abcdef01234567")))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
      stateDirOverride = stateDir, bindingMode = sbmStatic, projectRoot = repo)
    check res.ok
    check res.value.subjectBindingMode == sbmStatic
    check res.value.effectiveSubjectCommit == "0123456789abcdef0123456789abcdef01234567"
    check res.value.subjectBinding.isNil

  test "binding record is deterministic across clean reruns":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let base = freshTempDir("determinism")
    let repo = subjectRepo(base)
    let commitClaim = git(repo, @["rev-parse", "HEAD"]).outp.strip()
    let propsPath = base / "propositions.json"
    writeFile(propsPath, pretty(proposalsJson(fixtureSlug, commitClaim)))
    var records: seq[string] = @[]
    for i in 0 ..< 2:
      let stateDir = base / ("state" & $i)
      createDir(stateDir)
      let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
        stateDirOverride = stateDir, bindingMode = sbmExecutionBound,
        projectRoot = repo)
      check res.ok
      records.add($res.value.subjectBinding)
    check records[0] == records[1]

# ---------------------------------------------------------------------------
# P2 canonical CI result projection
# ---------------------------------------------------------------------------

proc establishedQuartet(): seq[string] =
  ## The §2.2 quartet shape a replay-confirmed disproof persists (the four
  ## groups g1..g4 the shared `collectUnitQuartet` producer classifies).
  @["replay.subjectGitRef=" & "a".repeat(40),
    "replay.treeMerkle=" & "b".repeat(40),
    "input.x=1",
    "propertyViolated=(= result x)",
    "replay.verdict=rvAgree"]

proc addWitnessEvidence(state: JsonNode; unit: string;
    replayEstablished: bool; blob: string = "cd".repeat(32)) =
  ## Attach the WP-B `findingEvidence` carrier to a synthetic state: a
  ## replay-confirmed disproof (machineEstablished=true, complete quartet)
  ## vs the cvUnresolved remnant (machineEstablished=false, empty quartet).
  let lines = if replayEstablished: establishedQuartet() else: @[]
  state["findingEvidence"] = %*{
    unit: {
      "claimOutcome": "clDisproved",
      "rowStatus": "failed",
      "machineVerdict": state["runOutcome"]["verdict"],
      "machineEstablished": replayEstablished,
      "counterExample": lines,
      "quartetPayloadDigest": (if replayEstablished: "5a".repeat(32) else: ""),
      "subjectCommit": state["runSubject"]["commit"].getStr(""),
      "subjectBlob": blob
    }
  }

proc makeSyntheticState(repo, unitStatus: string): tuple[state: JsonNode; ctx: ReuseVerificationContext] =
  ## Build a persisted proof-state document whose execution identity equals
  ## the CURRENT context measured at `repo`, so the read path establishes it.
  let ctx = captureReuseVerificationContext(repo)
  let commit = git(repo, @["rev-parse", "HEAD"]).outp.strip()
  let tree = git(repo, @["rev-parse", "HEAD^{tree}"]).outp.strip()
  var ra = %*{
    "requiredCount": 1,
    "notRequiredCount": 0,
    "unresolvedDecisionCount": 0,
    "satisfiedCount": 0,
    "passedUnsealedCount": 0,
    "unsatisfiedCount": 0,
    "pendingCount": 0,
    "contestedCount": 0,
    "satisfiedByFresh": 0,
    "satisfiedByReused": 0,
    "preSievedCount": 0,
    "attemptedCount": 1,
    "notAttemptedCount": 0,
    "freshExecutionCount": 1,
    "executedCount": 1,
    "proofFailedCount": 0,
    "timeoutUnsatCount": 0,
    "reuseEligibleRowCount": 0,
    "reuseRejectedRowCount": 0,
    "units": [],
    "anomalies": [],
    "derivations": []
  }
  var units = newJArray()
  if unitStatus == "satisfied":
    ra["satisfiedCount"] = %1
    ra["satisfiedByFresh"] = %1
    units.add(%*{
      "unitId": "u1",
      "requirementDecision": "REQUIRED",
      "verificationOutcome": "SATISFIED",
      "consistency": "CONSISTENT",
      "executionEvidence": "ATTEMPTED",
      "satisfactionSource": "FRESH"
    })
  elif unitStatus == "failed":
    ra["unsatisfiedCount"] = %1
    ra["proofFailedCount"] = %1
    units.add(%*{
      "unitId": "u1",
      "requirementDecision": "REQUIRED",
      "verificationOutcome": "UNSATISFIED",
      "consistency": "CONSISTENT",
      "executionEvidence": "ATTEMPTED",
      "satisfactionSource": "FRESH"
    })
  elif unitStatus == "blocked":
    ra["pendingCount"] = %1
    ra["notAttemptedCount"] = %1
    ra["attemptedCount"] = %0
    units.add(%*{
      "unitId": "u1",
      "requirementDecision": "REQUIRED",
      "verificationOutcome": "PENDING",
      "consistency": "CONSISTENT",
      "executionEvidence": "NOT_ATTEMPTED",
      "satisfactionSource": "NONE"
    })
  elif unitStatus == "inconclusive":
    ra["pendingCount"] = %1
    units.add(%*{
      "unitId": "u1",
      "requirementDecision": "REQUIRED",
      "verificationOutcome": "PENDING",
      "consistency": "CONSISTENT",
      "executionEvidence": "ATTEMPTED",
      "satisfactionSource": "NONE"
    })
  elif unitStatus == "passedunsealed":
    # A REQUIRED unit whose carrier obligations ran and the solver reported
    # unsat while the canonical kernel seal is absent: accounted
    # PASSED_UNSEALED on the result axis, never PENDING and never SATISFIED.
    ra["passedUnsealedCount"] = %1
    ra["obligationsPassedUnsealedCount"] = %1
    units.add(%*{
      "unitId": "u1",
      "requirementDecision": "REQUIRED",
      "verificationOutcome": "PASSED_UNSEALED",
      "consistency": "CONSISTENT",
      "executionEvidence": "ATTEMPTED",
      "satisfactionSource": "NONE",
      "obligationsPassedUnsealed": true
    })
  ra["units"] = units
  let persistedBasis = if unitStatus == "failed": "DISPROVED" else: "NONE"
  var state = %*{
    "schemaVersion": axiomReportSchemaVersion,
    "runAccounting": ra,
    "runOutcome": {
      "verdict": "FAIL", "basis": persistedBasis, "gateVerdict": "FAIL",
      "planComplete": true, "executionComplete": true, "verificationComplete": false,
      "reuseConditions": []
    },
    "executionIdentity": executionIdentityToJson(ctx),
    "canonicalRunDigest": "ab".repeat(32),
    "runSubject": {
      "schemaVersion": runSubjectSchema,
      "commit": commit, "tree": tree
    },
    "nodeReports": [{
      "nodeId": "u1", "status": "verified", "cacheHit": false
    }],
    "summary": {"verified": 99, "failedCount": 0, "timeoutCount": 0}
  }
  if unitStatus == "blocked":
    state["blockedNodes"] = %*[{"nodeId": "u1"}]
  if unitStatus == "passedunsealed":
    # The carrier obligations ran and the solver reported unsat without a
    # kernel seal: the persisted node row is not_verifiable and carries the
    # evidence log the reducer classified PASSED_UNSEALED from.
    state["nodeReports"] = %*[{
      "nodeId": "u1", "status": "not_verifiable", "cacheHit": false,
      "evidenceLogJson": "{\"solverStatus\":\"unsat\",\"leanKernelVerified\":false}"
    }]
    state["display"] = %*{
      "schemaVersion": "bug-verdict-display-v3",
      "units": [{"targetSymbol": "u1", "bugAttribution": "Unknown",
        "propositionVerdict": "UNKNOWN"}]
    }
  (state, ctx)

proc writeState(base, name: string; state: JsonNode): string =
  result = base / (name & ".json")
  writeFile(result, pretty(state))

suite "P2 canonical CI result projection":
  test "PASS state with matching identity and subject projects PASS exit 0":
    let base = freshTempDir("cipass")
    let repo = subjectRepo(base)
    let built = makeSyntheticState(repo, "satisfied")
    let statePath = writeState(base, "pass", built.state)
    let docRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.1", binarySha256: "aa".repeat(32), subjectRoot: repo))
    check docRes.isOk
    let doc = docRes.get
    check doc["schemaVersion"].getStr == ciResultSchemaVersion
    check doc["producer"]["axiomVersion"].getStr == "0.7.1"
    check doc["producer"]["binarySha256"].getStr == "aa".repeat(32)
    check doc["state"]["schemaVersion"].getStr == axiomReportSchemaVersion
    check doc["state"]["canonicalRunDigest"].getStr == "ab".repeat(32)
    check doc["runOutcome"]["verdict"].getStr == "PASS"
    check doc["runOutcome"]["basis"].getStr == "PROVEN"
    check doc["runOutcome"]["gateVerdict"].getStr == "PASS"
    check doc["runOutcome"]["planComplete"].getBool
    check doc["subjectStatus"]["matchesCurrent"].getBool
    check doc["exit"]["axis"].getStr == "CONTINUE"
    check doc["exit"]["exitCode"].getInt == 0
    check doc["subject"]["commit"].getStr == built.state["runSubject"]["commit"].getStr
    check doc["subject"]["tree"].getStr == built.state["runSubject"]["tree"].getStr

  test "FAIL state projects FAIL (summary telemetry ignored) exit 1":
    let base = freshTempDir("cifail")
    let repo = subjectRepo(base)
    var built = makeSyntheticState(repo, "failed")
    addWitnessEvidence(built.state, "u1", true)
    let statePath = writeState(base, "fail", built.state)
    let docRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.1", binarySha256: "aa".repeat(32), subjectRoot: repo))
    check docRes.isOk
    let doc = docRes.get
    check doc["runOutcome"]["verdict"].getStr == "FAIL"
    check doc["runOutcome"]["basis"].getStr == "DISPROVED"
    check doc["runOutcome"]["evidenceClass"].getStr == "replay-confirmed"
    check doc["runOutcome"]["gateVerdict"].getStr == "FAIL"
    check doc["exit"]["axis"].getStr == "BLOCK"
    check doc["exit"]["exitCode"].getInt == 1

  test "BLOCKED state stays BLOCKED (distinct from INCONCLUSIVE) exit 1":
    let base = freshTempDir("ciblocked")
    let repo = subjectRepo(base)
    let built = makeSyntheticState(repo, "blocked")
    let statePath = writeState(base, "blocked", built.state)
    let docRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.1", binarySha256: "aa".repeat(32), subjectRoot: repo))
    check docRes.isOk
    check docRes.get["runOutcome"]["verdict"].getStr == "BLOCKED"
    check docRes.get["exit"]["exitCode"].getInt == 1

  test "INCONCLUSIVE state stays INCONCLUSIVE exit 1":
    let base = freshTempDir("ciinconclusive")
    let repo = subjectRepo(base)
    let built = makeSyntheticState(repo, "inconclusive")
    let statePath = writeState(base, "inconclusive", built.state)
    let docRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.1", binarySha256: "aa".repeat(32), subjectRoot: repo))
    check docRes.isOk
    check docRes.get["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"
    check docRes.get["exit"]["exitCode"].getInt == 1

  test "PASSED_UNSEALED unit projects INCONCLUSIVE, verificationComplete false, exit 1":
    # A REQUIRED unit whose carrier obligations ran and the solver reported
    # unsat while the canonical kernel seal is absent. The state records
    # PASSED_UNSEALED (not PENDING, not SATISFIED); the read-path authority
    # decides INCONCLUSIVE (VDA rule 2b) and never PASS.
    let base = freshTempDir("cipassedunsealed")
    let repo = subjectRepo(base)
    let built = makeSyntheticState(repo, "passedunsealed")
    check built.state["runAccounting"]["passedUnsealedCount"].getInt == 1
    check built.state["runAccounting"]["obligationsPassedUnsealedCount"].getInt == 1
    check built.state["runAccounting"]["units"][0]["verificationOutcome"].getStr ==
      "PASSED_UNSEALED"
    check built.state["runAccounting"]["units"][0]["obligationsPassedUnsealed"].getBool
    let statePath = writeState(base, "passedunsealed", built.state)
    let docRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.1", binarySha256: "aa".repeat(32), subjectRoot: repo))
    check docRes.isOk
    let doc = docRes.get
    check doc["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"
    check doc["runOutcome"]["basis"].getStr == "NONE"
    check doc["runOutcome"]["evidenceClass"].getStr == "none"
    check doc["runOutcome"]["gateVerdict"].getStr == "FAIL"
    check doc["runOutcome"]["planComplete"].getBool
    check not doc["runOutcome"]["verificationComplete"].getBool
    check doc["exit"]["axis"].getStr == OutcomeUnresolved
    check doc["exit"]["exitCode"].getInt == 1
    # The CI result does not carry the scalar: the PASSED_UNSEALED fact is
    # expressed through the existing runOutcome fields only.
    check not doc.hasKey("runAccounting")
    check not doc["runOutcome"].hasKey("passedUnsealedCount")
    check not doc.hasKey("evidenceAxes")
    # The state file keeps the accounting row and its derived projection.
    let state = parseFile(statePath)
    check state["runAccounting"]["units"][0]["verificationOutcome"].getStr ==
      "PASSED_UNSEALED"
    # The read path re-derives the count from the unit rows; a stale stored
    # scalar cannot turn the unit back into a satisfaction.
    var stale = built.state.copy()
    stale["runAccounting"]["passedUnsealedCount"] = %0
    stale["runAccounting"]["obligationsPassedUnsealedCount"] = %0
    let stalePath = writeState(base, "passedunsealed_stale", stale)
    let staleRes = buildCiResultDocument(stalePath, CiResultFacts(
      axiomVersion: "0.7.1", binarySha256: "aa".repeat(32), subjectRoot: repo))
    check staleRes.isOk
    check staleRes.get["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"
    check not staleRes.get["runOutcome"]["verificationComplete"].getBool
    check staleRes.get["exit"]["axis"].getStr == OutcomeUnresolved

  test "proof-level failure outranks PASSED_UNSEALED (VDA rule 1 before 2b)":
    # Rule 2b is ranked after rule 1 (proofFailedCount >= 1 -> FAIL) and rule 2
    # (timeout). A run carrying both a PASSED_UNSEALED unit and a proven
    # failure still decides FAIL; the PASSED_UNSEALED branch never masks it.
    let base = freshTempDir("cipassedunsealedfail")
    let repo = subjectRepo(base)
    var built = makeSyntheticState(repo, "passedunsealed")
    var ra = built.state["runAccounting"]
    ra["requiredCount"] = %2
    ra["unsatisfiedCount"] = %1
    ra["proofFailedCount"] = %1
    ra["units"].add(%*{
      "unitId": "u2",
      "requirementDecision": "REQUIRED",
      "verificationOutcome": "UNSATISFIED",
      "consistency": "CONSISTENT",
      "executionEvidence": "ATTEMPTED",
      "satisfactionSource": "NONE"
    })
    ra["attemptedCount"] = %2
    built.state["runAccounting"] = ra
    let statePath = writeState(base, "passedunsealedfail", built.state)
    let docRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.1", binarySha256: "aa".repeat(32), subjectRoot: repo))
    check docRes.isOk
    let doc = docRes.get
    check doc["runOutcome"]["verdict"].getStr == "FAIL"
    check doc["runOutcome"]["basis"].getStr == "NONE"
    check doc["runOutcome"]["gateVerdict"].getStr == "FAIL"
    check not doc["runOutcome"]["verificationComplete"].getBool
    check doc["exit"]["axis"].getStr == OutcomeBlock
    check doc["exit"]["exitCode"].getInt == 1

  test "current identity mismatch demotes a recorded PASS to INCONCLUSIVE (fail-closed)":
    let base = freshTempDir("cistale")
    let repo = subjectRepo(base)
    let built = makeSyntheticState(repo, "satisfied")
    let statePath = writeState(base, "pass", built.state)
    let otherRepo = subjectRepo(base / "other", origin = fixtureOrigin)
    check commitAnother(otherRepo, "moved").len == 40
    let docRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.1", binarySha256: "aa".repeat(32), subjectRoot: otherRepo))
    check docRes.isOk
    let doc = docRes.get
    check doc["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"
    check doc["exit"]["exitCode"].getInt == 1

  test "subject and identity mismatch demote a recorded PASS":
    # The state was recorded under a foreign execution identity; the read
    # path demotes the PASS to INCONCLUSIVE rather than trusting the record.
    let base = freshTempDir("ciforeign")
    let repo = subjectRepo(base)
    var built = makeSyntheticState(repo, "satisfied")
    built.state["executionIdentity"]["verifierBuildId"] = %"ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"
    let statePath = writeState(base, "foreign", built.state)
    let docRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.1", binarySha256: "aa".repeat(32), subjectRoot: repo))
    check docRes.isOk
    check docRes.get["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"
    check docRes.get["runOutcome"]["readTimeRevalidation"]["established"].getBool == false

  test "unknown state schemaVersion fails closed (lookup error, not a verdict)":
    let base = freshTempDir("cischema")
    let repo = subjectRepo(base)
    var built = makeSyntheticState(repo, "satisfied")
    built.state["schemaVersion"] = %"axiom.report.v2"
    let statePath = writeState(base, "badschema", built.state)
    let docRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.1", binarySha256: "aa".repeat(32), subjectRoot: repo))
    check docRes.isErr
    check docRes.error.contains("schemaVersion")

  test "missing state file / malformed JSON fail closed":
    let base = freshTempDir("cimissing")
    let missing = buildCiResultDocument(base / "nope.json", CiResultFacts(
      axiomVersion: "0.7.1", binarySha256: "aa".repeat(32), subjectRoot: base))
    check missing.isErr
    writeFile(base / "broken.json", "{not json")
    let broken = buildCiResultDocument(base / "broken.json", CiResultFacts(
      axiomVersion: "0.7.1", binarySha256: "aa".repeat(32), subjectRoot: base))
    check broken.isErr


# ---------------------------------------------------------------------------
# P6 optional Core-resolved diagnostics
# ---------------------------------------------------------------------------

proc addUnitState(state: JsonNode; unit: string; blob: string;
    machineEstablished: bool; claimOutcome: string = "clDisproved";
    rowStatus: string = "failed";
    counterExample: seq[string] = @[];
    quartetPayloadDigest: string = "") =
  ## Attach one governed unit's findingEvidence + display unit to a synthetic
  ## state (the same root-level carriers ax prove persists).
  if state{"findingEvidence"}.isNil:
    state["findingEvidence"] = newJObject()
  state["findingEvidence"][unit] = %*{
    "claimOutcome": claimOutcome,
    "rowStatus": rowStatus,
    "machineVerdict": state["runOutcome"]["verdict"],
    "machineEstablished": machineEstablished,
    "counterExample": counterExample,
    "quartetPayloadDigest": quartetPayloadDigest,
    "subjectCommit": state["runSubject"]["commit"],
    "subjectBlob": blob
  }
  if state{"display"}.isNil:
    state["display"] = %*{"schemaVersion": "bug-verdict-display-v3", "units": []}
  state["display"]["units"].add(%*{"targetSymbol": unit})

proc subjectModuleBlob(repo: string): string =
  sha256Hex(readFile(repo / "fixture_gate_subject" / "fixture_gate_subject.nim"))

suite "P6 optional Core-resolved diagnostics":
  test "disproved unit resolves its declaration location from measured bytes":
    let base = freshTempDir("p6loc")
    let repo = subjectRepo(base)
    var built = makeSyntheticState(repo, "failed")
    let unit = "fixture_gate_subject/fixture_gate_subject.nim::gateAccept"
    let blob = subjectModuleBlob(repo)
    addUnitState(built.state, unit, blob, true,
      counterExample = establishedQuartet(),
      quartetPayloadDigest = "5a".repeat(32))
    let statePath = writeState(base, "diag", built.state)
    let docRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.3", binarySha256: "aa".repeat(32), subjectRoot: repo))
    check docRes.isOk
    let doc = docRes.get
    # Non-authority: verdict/exit are unchanged by diagnostics.
    check doc["runOutcome"]["verdict"].getStr == "FAIL"
    check doc["exit"]["exitCode"].getInt == 1
    check doc.hasKey("diagnostics")
    let diag = doc["diagnostics"]
    check diag["schemaVersion"].getStr == "axiom.ci-diagnostics.v1"
    check diag["totalCount"].getInt == 1
    check diag["truncated"].getBool == false
    let item = diag["items"][0]
    check item["unit"].getStr == unit
    check item["code"].getStr == "unit.disproved"
    check item["severity"].getStr == "error"
    check item["message"].getStr.contains("disproof established")
    check "clDisproved" in item["message"].getStr
    let loc = item["location"]
    check loc.kind == JObject
    check loc["file"].getStr == "fixture_gate_subject/fixture_gate_subject.nim"
    check loc["symbol"].getStr == "gateAccept"
    check loc["line"].getInt == 1
    check loc["endLine"].getInt >= loc["line"].getInt
    check loc["blobSha256"].getStr == blob

  test "non-established non-PASS unit stays unresolved/warning with location and never DISPROVED":
    # An unreplayable counterexample (cvUnresolved / cvSpurious demotion) is
    # still a proof-level FAIL, but the basis must NOT claim a disproof the
    # recorded witness does not establish: FAIL/NONE + unit.unresolved. The
    # pairing (basis=DISPROVED, unit.unresolved) is impossible by construction.
    let base = freshTempDir("p6unres")
    let repo = subjectRepo(base)
    var built = makeSyntheticState(repo, "failed")
    let unit = "fixture_gate_subject/fixture_gate_subject.nim::gateAccept"
    addUnitState(built.state, unit, subjectModuleBlob(repo), false)
    let statePath = writeState(base, "diag", built.state)
    let docRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.3", binarySha256: "aa".repeat(32), subjectRoot: repo))
    check docRes.isOk
    let doc = docRes.get
    check doc["runOutcome"]["verdict"].getStr() == "FAIL"
    check doc["runOutcome"]["basis"].getStr() == "NONE"
    check doc["exit"]["exitCode"].getInt == 1
    let item = doc["diagnostics"]["items"][0]
    check item["code"].getStr() == "unit.unresolved"
    check item["severity"].getStr() == "warning"
    check item["location"].kind == JObject
    # The impossible pair: basis=DISPROVED never coexists with unit.unresolved.
    for diagItem in doc["diagnostics"]["items"]:
      check not (doc["runOutcome"]["basis"].getStr() == "DISPROVED" and
        diagItem["code"].getStr() == "unit.unresolved")

  test "canonical PASS unit is verified/info and never a verdict source":
    let base = freshTempDir("p6pass")
    let repo = subjectRepo(base)
    var built = makeSyntheticState(repo, "satisfied")
    let unit = "fixture_gate_subject/fixture_gate_subject.nim::gateAccept"
    addUnitState(built.state, unit, subjectModuleBlob(repo), false,
      claimOutcome = "clProved", rowStatus = "verified")
    let statePath = writeState(base, "diag", built.state)
    let docRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.3", binarySha256: "aa".repeat(32), subjectRoot: repo))
    check docRes.isOk
    let doc = docRes.get
    check doc["runOutcome"]["verdict"].getStr == "PASS"
    check doc["exit"]["exitCode"].getInt == 0
    let item = doc["diagnostics"]["items"][0]
    check item["code"].getStr == "unit.verified"
    check item["severity"].getStr == "info"

  test "blob mismatch, unsafe paths, missing/ambiguous symbols and non-Nim fail closed to null":
    let base = freshTempDir("p6failclosed")
    let repo = subjectRepo(base)
    let goodUnit = "fixture_gate_subject/fixture_gate_subject.nim::gateAccept"
    let goodBlob = subjectModuleBlob(repo)
    # Untracked extra module with a duplicate symbol (ambiguous) and a
    # non-Nim module: untracked files do not dirty the measured checkout.
    writeFile(repo / "dup.nim",
      "proc dupSym*(x: int): int = x\nproc dupSym*(x: string): int = 0\n")
    writeFile(repo / "notnim.py", "def gateAccept():\n  pass\n")
    let dupBlob = sha256Hex(readFile(repo / "dup.nim"))
    let pyBlob = sha256Hex(readFile(repo / "notnim.py"))
    var built = makeSyntheticState(repo, "failed")
    addUnitState(built.state, goodUnit, "00".repeat(32), false)  # blob mismatch
    addUnitState(built.state, "dup.nim::dupSym", dupBlob, false)  # ambiguous
    addUnitState(built.state, "notnim.py::gateAccept", pyBlob, false)  # non-Nim
    addUnitState(built.state, "../escape.nim::gateAccept", goodBlob, false)
    addUnitState(built.state, "/abs/escape.nim::gateAccept", goodBlob, false)
    addUnitState(built.state, "fixture_gate_subject/fixture_gate_subject.nim::missingSym",
      goodBlob, false)
    let statePath = writeState(base, "diag", built.state)
    let docRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.3", binarySha256: "aa".repeat(32), subjectRoot: repo))
    check docRes.isOk
    let diag = docRes.get["diagnostics"]
    check diag["items"].len == 6
    var prevUnit = ""
    for item in diag["items"]:
      check item["unit"].getStr > prevUnit
      prevUnit = item["unit"].getStr
      check item["location"].kind == JNull
      check item["code"].getStr == "unit.unresolved"
      check item["severity"].getStr == "warning"

  test "moved checkout and missing subject root fail closed to null location":
    let base = freshTempDir("p6moved")
    let repo = subjectRepo(base)
    let unit = "fixture_gate_subject/fixture_gate_subject.nim::gateAccept"
    var built = makeSyntheticState(repo, "failed")
    addUnitState(built.state, unit, subjectModuleBlob(repo), true)
    let statePath = writeState(base, "diag", built.state)
    check commitAnother(repo, "moved").len == 40
    let movedRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.3", binarySha256: "aa".repeat(32), subjectRoot: repo))
    check movedRes.isOk
    check movedRes.get["subjectStatus"]["matchesCurrent"].getBool == false
    check movedRes.get["diagnostics"]["items"][0]["location"].kind == JNull
    let noRootRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.3", binarySha256: "aa".repeat(32), subjectRoot: ""))
    check noRootRes.isOk
    check noRootRes.get["subjectStatus"]["matchesCurrent"].getBool == false
    check noRootRes.get["diagnostics"]["items"][0]["location"].kind == JNull

  test "state without governed units omits diagnostics (v1 shape unchanged)":
    let base = freshTempDir("p6none")
    let repo = subjectRepo(base)
    let built = makeSyntheticState(repo, "failed")
    let statePath = writeState(base, "diag", built.state)
    let docRes = buildCiResultDocument(statePath, CiResultFacts(
      axiomVersion: "0.7.3", binarySha256: "aa".repeat(32), subjectRoot: repo))
    check docRes.isOk
    check not docRes.get.hasKey("diagnostics")

  test "items are sorted, capped at 100 with totalCount/truncated, and deterministic":
    let base = freshTempDir("p6cap")
    let repo = subjectRepo(base)
    var built = makeSyntheticState(repo, "failed")
    for i in countdown(100, 0):
      let unit = "u" & ($i).align(3, '0') & ".nim::sym"
      addUnitState(built.state, unit, "00".repeat(32), false)
    let statePath = writeState(base, "diag", built.state)
    let facts = CiResultFacts(axiomVersion: "0.7.3",
      binarySha256: "aa".repeat(32), subjectRoot: repo)
    let docRes = buildCiResultDocument(statePath, facts)
    check docRes.isOk
    let diag = docRes.get["diagnostics"]
    check diag["totalCount"].getInt == 101
    check diag["truncated"].getBool == true
    check diag["items"].len == 100
    check diag["items"][0]["unit"].getStr == "u000.nim::sym"
    check diag["items"][99]["unit"].getStr == "u099.nim::sym"
    let again = buildCiResultDocument(statePath, facts)
    check again.isOk
    check ($again.get["diagnostics"]) == ($diag)

suite "P2 ax report --ci-result CLI surface":
  test "closed flag vocabulary: unknown option is INVALID_INPUT class (err)":
    let res = runReportCli(@["--ci-result", "--bogus"])
    check res.isErr
    check res.error.contains("unknown option for --ci-result")
  test "missing value and unknown state file fail closed":
    check runReportCli(@["--ci-result", "--state-file"]).isErr
    check runReportCli(@["--ci-result", "--state-file",
      getTempDir() / "axiom_ci_contract_absent_state.json"]).isErr
  test "valid non-PASS state returns ok with exit 1 and JSON output (not an error)":
    let base = freshTempDir("cifailcli")
    let repo = subjectRepo(base)
    let built = makeSyntheticState(repo, "failed")
    let statePath = writeState(base, "fail", built.state)
    let res = runReportCli(@["--ci-result", "--state-file", statePath,
      "--subject-root", repo])
    check res.isOk
    let output = res.get
    check output.exitCode == 1
    let doc = parseJson(output.outputJson)
    check doc["schemaVersion"].getStr == ciResultSchemaVersion
    check doc["runOutcome"]["verdict"].getStr == "FAIL"
    check doc["producer"]["binarySha256"].getStr.len == 64
  test "valid PASS state returns ok with exit 0":
    let base = freshTempDir("cipasscli")
    let repo = subjectRepo(base)
    let built = makeSyntheticState(repo, "satisfied")
    let statePath = writeState(base, "pass", built.state)
    let res = runReportCli(@["--ci-result", "--state-file", statePath,
      "--subject-root", repo])
    check res.isOk
    check res.get.exitCode == 0
    check parseJson(res.get.outputJson)["runOutcome"]["verdict"].getStr == "PASS"
  test "ci-result does not require an Axiom repo root (.axiom_root)":
    let base = freshTempDir("cinorepo")
    let repo = subjectRepo(base)
    let built = makeSyntheticState(repo, "failed")
    let statePath = writeState(base, "fail", built.state)
    let emptyCwd = base / "emptycwd"
    createDir(emptyCwd)
    let saved = getCurrentDir()
    setCurrentDir(emptyCwd)
    try:
      let res = runReportCli(@["--ci-result", "--state-file", statePath,
        "--subject-root", repo])
      check res.isOk
      check res.get.exitCode == 1
    finally:
      setCurrentDir(saved)

# ---------------------------------------------------------------------------
# External-subject scope lock commit binding (execution-bound path)
# ---------------------------------------------------------------------------

proc lockWithCommits(commits: seq[string]): JsonNode =
  ## A schema v3 scope lock declaring one Rust target per commit. The
  ## signatureHash/specRef are shape-valid here — this suite exercises the
  ## commit binding only (signature binding is the lane's loadScopeLock job).
  var targets = newJArray()
  for i, c in commits:
    targets.add(%*{
      "commit": c,
      "module": "src/lib.rs",
      "symbol": "subset_crate::target_" & $i,
      "signatureHash": "51cc668c47247e96be927c2dd35899223a48af2cb4347704e3087119162e2c70",
      "specRef": "axiom.specs.json#subset_crate::target_" & $i,
      "conditions": ["0 <= a"]
    })
  %*{
    "schema_version": 3,
    "kernel_total": 0,
    "kernel_symbols": [],
    "vksTotal": 0,
    "kernel_exempt_symbols": [],
    "rust_targets": targets,
    "vksRust": commits.len
  }

suite "external-subject scope lock commit binding":
  test "exact commit binds (declared == measured HEAD)":
    let base = freshTempDir("lockexact")
    let repo = subjectRepo(base)
    let head = git(repo, @["rev-parse", "HEAD"]).outp.strip()
    let res = verifyRustTargetCommitBinding(repo, lockWithCommits(@[head]))
    check res.checked
    check res.ok
    check res.relation == "exact"

  test "ancestor commit binds (customer C1 lock / C2 HEAD layout)":
    let base = freshTempDir("lockanc")
    let repo = subjectRepo(base)
    let c1 = git(repo, @["rev-parse", "HEAD"]).outp.strip()
    let c2 = commitAnother(repo, "lock")
    check c1 != c2
    let res = verifyRustTargetCommitBinding(repo, lockWithCommits(@[c1]))
    check res.checked
    check res.ok
    check res.relation == "ancestor"

  test "mixed exact and ancestor entries bind in declaration order":
    let base = freshTempDir("lockmixed")
    let repo = subjectRepo(base)
    let c1 = git(repo, @["rev-parse", "HEAD"]).outp.strip()
    let c2 = commitAnother(repo, "lock")
    let res = verifyRustTargetCommitBinding(repo, lockWithCommits(@[c2, c1]))
    check res.ok
    check res.relation == "exact,ancestor"

  test "unrelated or absent commit fails closed":
    let base = freshTempDir("lockbad")
    let repo = subjectRepo(base)
    let other = subjectRepo(base / "other")
    # A descendant of the shared init commit (same content/timestamp can yield
    # the same init hash): not an ancestor of this repo's measured HEAD.
    let unrelated = commitAnother(other, "unrelated work")
    let res = verifyRustTargetCommitBinding(repo, lockWithCommits(@[unrelated]))
    check res.checked
    check not res.ok
    check "SUBJECT_MISMATCH" in res.reason
    let absent = verifyRustTargetCommitBinding(repo, lockWithCommits(@[repeat('a', 40)]))
    check absent.checked
    check not absent.ok
    check "SUBJECT_MISMATCH" in absent.reason

  test "64-char commit-or-tree is refused (binding requires a commit)":
    let base = freshTempDir("locktree")
    let repo = subjectRepo(base)
    let res = verifyRustTargetCommitBinding(repo, lockWithCommits(@[repeat('b', 64)]))
    check res.checked
    check not res.ok
    check "40-char commit" in res.reason

  test "empty rust_targets and legacy lock are not refused":
    let base = freshTempDir("lockempty")
    let repo = subjectRepo(base)
    let empty = verifyRustTargetCommitBinding(repo, lockWithCommits(@[]))
    check empty.checked
    check empty.ok
    let legacy = verifyRustTargetCommitBinding(repo, %*{"schema_version": 3})
    check not legacy.checked
    check legacy.ok

  test "non-git project fails closed (measured HEAD unmeasurable)":
    let base = freshTempDir("locknongit")
    createDir(base / "plain")
    let res = verifyRustTargetCommitBinding(base / "plain",
      lockWithCommits(@[repeat('c', 40)]))
    check res.checked
    check not res.ok
    check "unmeasurable" in res.reason

# ---------------------------------------------------------------------------
# P3 Rust subject-lane canonical proof-state mapping
# (docs/spec/ci_result_contract.md §3.9)
# ---------------------------------------------------------------------------

proc rustLaneReport(rows: seq[tuple[name, status: string]]): JsonNode =
  ## Minimal Rust lane report in the shape `finishRustLaneRun` produces.
  var targets = newJArray()
  for r in rows:
    var row = %*{"name": r.name, "status": r.status, "reason": ""}
    if r.status == "verified":
      row["certPath"] = %("/tmp/rust-lane-cert-" & r.name & ".json")
      row["irHash"] = %repeat('d', 64)
    targets.add(row)
  %*{
    "schemaVersion": axiomReportSchemaVersion,
    "subjectLane": "rust",
    "targets": targets
  }

proc persistRustState(base, repo: string; report: JsonNode;
    intake: PropositionIntake = PropositionIntake()): string {.
    raises: [Exception, IOEffect].} =
  let stateRoot = base / "state"
  createDir(stateRoot)
  let res = persistRustLaneCanonicalState(stateRoot, repo, report, intake)
  doAssert res.isOk, res.error.msg
  res.get

proc rustProposalsJson(repo, commit: string): JsonNode =
  %*{
    "schema_version": 2,
    "subject": {"repository": repo, "commit": commit},
    "agent": {"id": "rust-lane-test", "version": "1.0.0"},
    "propositions": [{
      "id": "p1",
      "target": "subset_crate::checked_add_u8",
      "specId": fixtureSpecId,
      "source_location": {"file": "src/lib.rs", "line": 1},
      "explanation": "rust lane target"
    }]
  }

suite "P3 Rust subject-lane canonical state mapping":
  test "verified-only run persists PASS/PROVEN/CONTINUE and projects ci-result exit 0":
    let base = freshTempDir("rustpass")
    let repo = subjectRepo(base)
    let head = git(repo, @["rev-parse", "HEAD"]).outp.strip()
    let statePath = persistRustState(base, repo,
      rustLaneReport(@[("subset_crate::checked_add_u8", "verified")]))
    let state = parseFile(statePath)
    check state["schemaVersion"].getStr == axiomReportSchemaVersion
    check state["runOutcome"]["verdict"].getStr == "PASS"
    check state["runOutcome"]["basis"].getStr == "PROVEN"
    check state["runOutcome"]["evidenceClass"].getStr == "fresh-verification"
    check state["runOutcome"]["gateVerdict"].getStr == "PASS"
    check state["runOutcome"]["planComplete"].getBool
    check state["runOutcome"]["executionComplete"].getBool
    check state["runOutcome"]["verificationComplete"].getBool
    check state["runSubject"]["commit"].getStr == head
    check state["executionIdentity"].kind == JObject
    check state["canonicalRunDigest"].getStr.len == 64
    check state["display"]["schemaVersion"].getStr == "rust-lane-display-v1"
    check state["display"]["units"][0]["targetSymbol"].getStr ==
      "subset_crate::checked_add_u8"
    check state["display"]["units"][0]["status"].getStr == "verified"
    check state["display"]["units"][0]["certPath"].getStr.endsWith(".json")
    let repRes = runReportCli(@["--ci-result", "--state-file", statePath,
      "--subject-root", repo])
    check repRes.isOk
    check repRes.get.exitCode == 0
    let doc = parseJson(repRes.get.outputJson)
    check doc["runOutcome"]["verdict"].getStr == "PASS"
    check doc["runOutcome"]["basis"].getStr == "PROVEN"
    check doc["runOutcome"]["gateVerdict"].getStr == "PASS"
    check doc["exit"]["axis"].getStr == OutcomeContinue
    check doc["exit"]["exitCode"].getInt == 0
    check doc["subjectStatus"]["matchesCurrent"].getBool
    check doc["subject"]["commit"].getStr == head
    check doc["subject"]["tree"].getStr == state["runSubject"]["tree"].getStr
    check doc["diagnostics"]["items"][0]["unit"].getStr ==
      "subset_crate::checked_add_u8"
    check doc["diagnostics"]["items"][0]["code"].getStr == "unit.verified"
    check doc["diagnostics"]["items"][0]["location"].kind == JNull

  test "failed target persists FAIL/DISPROVED (replay-confirmed lane row) and ci-result exit 1":
    # A lane `failed` row exists only for a replay-confirmed disproof
    # (counterexampleConfirmed); its findingEvidence carries
    # machineEstablished=true so the read path re-decides FAIL/DISPROVED.
    let base = freshTempDir("rustfail")
    let repo = subjectRepo(base)
    let statePath = persistRustState(base, repo,
      rustLaneReport(@[("subset_crate::checked_add_u8", "failed")]))
    let state = parseFile(statePath)
    check state["runOutcome"]["verdict"].getStr == "FAIL"
    check state["runOutcome"]["basis"].getStr == "DISPROVED"
    check state["runOutcome"]["evidenceClass"].getStr == "replay-confirmed"
    check state["runOutcome"]["gateVerdict"].getStr == "FAIL"
    check state["findingEvidence"]["subset_crate::checked_add_u8"]["machineEstablished"].getBool
    let repRes = runReportCli(@["--ci-result", "--state-file", statePath,
      "--subject-root", repo])
    check repRes.isOk
    check repRes.get.exitCode == 1
    let doc = parseJson(repRes.get.outputJson)
    check doc["runOutcome"]["verdict"].getStr == "FAIL"
    check doc["runOutcome"]["basis"].getStr == "DISPROVED"
    check doc["exit"]["axis"].getStr == OutcomeBlock
    check doc["exit"]["exitCode"].getInt == 1
    check doc["diagnostics"]["items"][0]["code"].getStr == "unit.disproved"

  test "unknown-only target persists INCONCLUSIVE/UNRESOLVED and exit 1":
    let base = freshTempDir("rustunknown")
    let repo = subjectRepo(base)
    let statePath = persistRustState(base, repo,
      rustLaneReport(@[("subset_crate::checked_add_u8", "unknown")]))
    let state = parseFile(statePath)
    check state["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"
    check state["runOutcome"]["basis"].getStr == "NONE"
    check state["runOutcome"]["gateVerdict"].getStr == "FAIL"
    let repRes = runReportCli(@["--ci-result", "--state-file", statePath,
      "--subject-root", repo])
    check repRes.isOk
    check repRes.get.exitCode == 1
    let doc = parseJson(repRes.get.outputJson)
    check doc["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"
    check doc["exit"]["axis"].getStr == OutcomeUnresolved
    check doc["exit"]["exitCode"].getInt == 1

  test "error target persists INCONCLUSIVE (never PASS) and exit 1":
    let base = freshTempDir("rusterror")
    let repo = subjectRepo(base)
    let statePath = persistRustState(base, repo,
      rustLaneReport(@[("subset_crate::checked_add_u8", "error")]))
    let state = parseFile(statePath)
    check state["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"
    check state["runOutcome"]["gateVerdict"].getStr == "FAIL"
    let repRes = runReportCli(@["--ci-result", "--state-file", statePath,
      "--subject-root", repo])
    check repRes.isOk
    check repRes.get.exitCode == 1

  test "multi-target aggregation: failed outranks unknown; unknown taints verified":
    let base = freshTempDir("rustmulti")
    let repo = subjectRepo(base)
    let mixedFail = persistRustState(base / "a", repo, rustLaneReport(@[
      ("subset_crate::checked_add_u8", "verified"),
      ("subset_crate::is_zero", "failed"),
      ("subset_crate::add_f64", "unknown")]))
    let failState = parseFile(mixedFail)
    check failState["runOutcome"]["verdict"].getStr == "FAIL"
    # Mixed batch: the `unknown` row's findingEvidence is machineEstablished=
    # false, so the evidence-established conjunction is not met → FAIL/NONE
    # (never a claimed DISPROVED beside a unit.unresolved diagnostic).
    check failState["runOutcome"]["basis"].getStr == "NONE"
    check failState["runOutcome"]["gateVerdict"].getStr == "FAIL"
    let mixedUnknown = persistRustState(base / "b", repo, rustLaneReport(@[
      ("subset_crate::checked_add_u8", "verified"),
      ("subset_crate::is_zero", "unknown")]))
    let unknownState = parseFile(mixedUnknown)
    check unknownState["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"
    check unknownState["runOutcome"]["gateVerdict"].getStr == "FAIL"
    let allVerified = persistRustState(base / "c", repo, rustLaneReport(@[
      ("subset_crate::checked_add_u8", "verified"),
      ("subset_crate::is_zero", "verified")]))
    let passState = parseFile(allVerified)
    check passState["runOutcome"]["verdict"].getStr == "PASS"
    check passState["runOutcome"]["basis"].getStr == "PROVEN"
    check passState["display"]["units"].len == 2

  test "empty target list never decides PASS (empty universe is INCONCLUSIVE)":
    let base = freshTempDir("rustempty")
    let repo = subjectRepo(base)
    let statePath = persistRustState(base, repo,
      %*{"schemaVersion": axiomReportSchemaVersion, "targets": []})
    let state = parseFile(statePath)
    check state["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"
    check state["runOutcome"]["basis"].getStr == "NONE"
    check state["runOutcome"]["gateVerdict"].getStr == "FAIL"
    check state["display"]["units"].len == 0
    let repRes = runReportCli(@["--ci-result", "--state-file", statePath,
      "--subject-root", repo])
    check repRes.isOk
    check repRes.get.exitCode == 1

  test "proposals run persists subjectBinding/proposals/rollup and projects execution-bound ci-result":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let base = freshTempDir("rustprops")
    let repo = subjectRepo(base)
    let head = git(repo, @["rev-parse", "HEAD"]).outp.strip()
    let stateDir = base / "ingest-state"
    createDir(stateDir)
    let propsPath = base / "propositions.json"
    writeFile(propsPath, pretty(rustProposalsJson(fixtureSlug, head)))
    let ingestRes = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
      stateDirOverride = stateDir, bindingMode = sbmExecutionBound,
      projectRoot = repo)
    check ingestRes.ok
    let statePath = persistRustState(base, repo,
      rustLaneReport(@[("subset_crate::checked_add_u8", "verified")]),
      ingestRes.value)
    let state = parseFile(statePath)
    check state["subjectBinding"]["mode"].getStr == "execution-bound"
    check state["subjectBinding"]["claimsBoundToMeasurement"].getBool
    check state["subjectBinding"]["measured"]["commit"].getStr == head
    check state["proposals"]["schemaVersion"].getStr == ciProposalsMetaSchemaVersion
    check state["display"]["propositionRollupSchemaVersion"].getStr ==
      propositionRollupSchemaVersion
    check state["display"]["propositions"][0]["id"].getStr == "p1"
    check state["display"]["propositions"][0]["verification"]["attempted"].getBool
    check state["display"]["propositions"][0]["verification"]["verdict"].getStr ==
      "NOT_DISPROVED"
    let repRes = runReportCli(@["--ci-result", "--state-file", statePath,
      "--subject-root", repo])
    check repRes.isOk
    check repRes.get.exitCode == 0
    let doc = parseJson(repRes.get.outputJson)
    check doc["runOutcome"]["verdict"].getStr == "PASS"
    check doc["subjectStatus"]["matchesCurrent"].getBool
    check doc["subject"]["commit"].getStr == head
    check doc["subject"]["bindingMode"].getStr == "execution-bound"
    check doc["subject"]["repository"].getStr == fixtureSlug
    check doc["subject"]["subjectBinding"]["mode"].getStr == "execution-bound"
    check doc["subject"]["subjectBinding"]["claimsBoundToMeasurement"].getBool
    check doc["subject"]["subjectBinding"]["measured"]["commit"].getStr == head
    check doc["subject"]["proposals"]["schemaVersion"].getStr ==
      ciProposalsMetaSchemaVersion
    # Moved checkout: the read path re-measures and demotes PASS -> exit 1.
    check commitAnother(repo, "moved").len == 40
    let movedRes = runReportCli(@["--ci-result", "--state-file", statePath,
      "--subject-root", repo])
    check movedRes.isOk
    check movedRes.get.exitCode == 1
    let movedDoc = parseJson(movedRes.get.outputJson)
    check not movedDoc["subjectStatus"]["matchesCurrent"].getBool
    check movedDoc["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"

  test "execution-bound persist fails closed SUBJECT_MISMATCH when the checkout moved after intake":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let base = freshTempDir("rustmoved")
    let repo = subjectRepo(base)
    let head = git(repo, @["rev-parse", "HEAD"]).outp.strip()
    let stateDir = base / "ingest-state"
    createDir(stateDir)
    let propsPath = base / "propositions.json"
    writeFile(propsPath, pretty(rustProposalsJson(fixtureSlug, head)))
    let ingestRes = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
      stateDirOverride = stateDir, bindingMode = sbmExecutionBound,
      projectRoot = repo)
    check ingestRes.ok
    check commitAnother(repo, "moved after intake").len == 40
    let outRoot = base / "out-state"
    createDir(outRoot)
    let res = persistRustLaneCanonicalState(outRoot, repo,
      rustLaneReport(@[("subset_crate::checked_add_u8", "verified")]),
      ingestRes.value)
    check res.isErr
    check res.error.kind == CliOutcome.INVALID_INPUT
    check "SUBJECT_MISMATCH" in res.error.msg
    check not fileExists(outRoot / "logs" / "ax_proof_state.json")

suite "P1 submission authority end-to-end (#1752)":
  test "submitted COUT with committed sidecar fails closed SUBMITTED_SPEC_NOT_ADOPTED before state/certificate":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let base = freshTempDir("submitted_cout")
    let repo = base / "stew-subject"
    createDir(repo / "stew")
    discard git(repo, @["init", "-q"])
    discard git(repo, @["config", "user.email", "ax@test"])
    discard git(repo, @["config", "user.name", "ax"])
    discard git(repo, @["remote", "add", "origin",
      "https://github.com/status-im/nim-stew.git"])
    copyFile(repoRootConst() / "tests" / "fixtures" / "bug_verdict_scope" /
      "base36_pinned_subject.nim", repo / "stew" / "base36.nim")
    discard git(repo, @["add", "-A"])
    discard git(repo, @["commit", "-qm", "pinned base36 subject"])
    let head = git(repo, @["rev-parse", "HEAD"]).outp.strip()
    let stateDir = base / "state"
    createDir(stateDir)
    let propsPath = base / "proposals.json"
    var doc = %*{
      "schema_version": 2,
      "subject": {"repository": "status-im/nim-stew", "commit": head},
      "agent": {"id": "submission-authority-e2e", "version": "1.0.0"},
      "propositions": [{
        "id": "b36-1",
        "target": "stew/base36.nim::decodedLength",
        "specId": "SPEC-B36-COUT",
        "source_location": {"file": "stew/base36.nim", "line": 57},
        "explanation": "submitted mandatory C_out spec"
      }]
    }
    writeFile(propsPath, pretty(doc))
    let savedState = getEnv("AXIOM_STATE_DIR", "")
    let savedRoot = getEnv("AXIOM_ROOT", "")
    putEnv("AXIOM_STATE_DIR", stateDir)
    putEnv("AXIOM_ROOT", repoRootConst())
    defer:
      if savedState.len > 0: putEnv("AXIOM_STATE_DIR", savedState)
      else: delEnv("AXIOM_STATE_DIR")
      if savedRoot.len > 0: putEnv("AXIOM_ROOT", savedRoot)
      else: delEnv("AXIOM_ROOT")
    let res = runAxiomEngineCli(@["--proposals", propsPath, "--project", repo,
      "--subject-binding", "execution-bound", "--fresh"])
    check res.isErr
    if res.isErr:
      check res.error.kind == CliOutcome.INVALID_INPUT
      check "SUBMITTED_SPEC_NOT_ADOPTED" in res.error.msg
      check "SPEC-B36-SIDECAR" in res.error.msg
    # Fail-closed: no state verdict and no certificate for the unauthorized
    # sidecar substitute.
    check not fileExists(stateDir / "logs" / "ax_proof_state.json")
    var certCount = 0
    if dirExists(stateDir / "build" / "certificates"):
      for kind, path in walkDir(stateDir / "build" / "certificates"):
        if kind == pcFile and path.endsWith(".json"):
          inc certCount
    check certCount == 0
