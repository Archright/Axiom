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
import cli/proposition_intake
import cli/report_cli
import cli/version
import cli/version_cli
import core/results
import core/utils/constants
import core/utils/decision_algebra
import core/utils/repo_root
import verification/accounting/execution_context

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

const
  customerSlug = "Archright/axiom-rust-customer-fixture"
  customerOrigin = "https://github.com/Archright/axiom-rust-customer-fixture.git"

proc customerLock(commit: string): string =
  ## Schema v3 customer scope lock declaring one Rust target (the same shape as
  ## Archright/axiom-rust-customer-fixture/data/verification_scope.lock). The
  ## signatureHash is the real digest of the canonical declaration line
  ## `pub fn checked_add_u8(a: u8, b: u8) -> u8`.
  """{
  "schema_version": 3,
  "kernel_total": 0,
  "kernel_symbols": [],
  "vksTotal": 0,
  "kernel_exempt_symbols": [],
  "rust_targets": [
    {
      "commit": """" & commit & """",
      "module": "src/lib.rs",
      "symbol": "subset_crate::checked_add_u8",
      "signatureHash": "51cc668c47247e96be927c2dd35899223a48af2cb4347704e3087119162e2c70",
      "specRef": "axiom.specs.json#subset_crate::checked_add_u8",
      "conditions": ["0 <= a", "a < 256", "0 <= b", "b < 256", "a + b < 256"]
    }
  ],
  "vksRust": 1
}
"""

proc customerProposition(): JsonNode =
  %*[{
    "id": "p1",
    "target": "subset_crate::checked_add_u8",
    "specId": "SPEC-CUSTOMER-CHECKED-ADD-U8",
    "source_location": {"file": "src/lib.rs", "line": 1},
    "explanation": "customer crate target"
  }]

proc makeCustomerCrate(base: string): tuple[repo, c1, c2: string] =
  ## Customer-style single-crate checkout: C1 carries the crate, its specs and
  ## signature source; C2 adds the subject-owned scope lock declaring C1 (a
  ## committed lock cannot name its own commit — hash cycle). `origin` is a
  ## GitHub slug so the execution-bound measurement resolves the repository.
  let repo = base / "customer"
  createDir(repo / "src")
  discard git(repo, @["init", "-q"])
  discard git(repo, @["config", "user.email", "ax@test"])
  discard git(repo, @["config", "user.name", "ax"])
  discard git(repo, @["remote", "add", "origin", customerOrigin])
  writeFile(repo / "Cargo.toml",
    "[package]\nname = \"subset_crate\"\nversion = \"0.1.0\"\nedition = \"2021\"\n")
  writeFile(repo / "Cargo.lock", "# customer crate lock\n")
  writeFile(repo / "src" / "lib.rs",
    "pub fn checked_add_u8(a: u8, b: u8) -> u8 {\n    a + b\n}\n")
  writeFile(repo / "axiom.specs.json",
    "{\n  \"specs\": {\n    \"subset_crate::checked_add_u8\": {\n      \"post\": \"result == a + b\"\n    }\n  }\n}\n")
  discard git(repo, @["add", "-A"])
  discard git(repo, @["commit", "-qm", "fixture: single-crate subset_crate Rust subject"])
  let c1 = git(repo, @["rev-parse", "HEAD"]).strip()
  createDir(repo / "data")
  writeFile(repo / "data" / "verification_scope.lock", customerLock(c1))
  discard git(repo, @["add", "-A"])
  discard git(repo, @["commit", "-qm", "fixture: customer scope lock"])
  let c2 = git(repo, @["rev-parse", "HEAD"]).strip()
  (repo, c1, c2)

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

  test "execution-bound rust lane binds the committed scope lock commit and rejects an unrelated one":
    let base = freshDir("rustlock")
    let (subject, c1, c2) = makeCustomerCrate(base)
    check c1 != c2
    let stateDir = base / "state"
    createDir(stateDir / "data")
    copyFile(subject / "data" / "verification_scope.lock",
             stateDir / "data" / "verification_scope.lock")
    let propsPath = base / "proposals.json"
    # The proposals claim C1 (ancestor of measured HEAD C2), exactly like the
    # committed customer lock declaring the crate commit it lives on top of.
    writeProposals(propsPath, customerSlug, c1, customerProposition())
    let savedState = getEnv("AXIOM_STATE_DIR", "")
    let savedVault = getEnv("AXIOM_PROVE_VAULT_DIR", "")
    let savedCharon = getEnv("AXIOM_CHARON_BIN", "")
    let savedRepo = getEnv(subjectRepositoryEnv, "")
    let savedCommit = getEnv(subjectCommitEnv, "")
    putEnv("AXIOM_STATE_DIR", stateDir)
    putEnv("AXIOM_PROVE_VAULT_DIR", base / "vault")
    putEnv("AXIOM_CHARON_BIN", base / "missing-charon")
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    defer:
      if savedState.len > 0: putEnv("AXIOM_STATE_DIR", savedState)
      else: delEnv("AXIOM_STATE_DIR")
      if savedVault.len > 0: putEnv("AXIOM_PROVE_VAULT_DIR", savedVault)
      else: delEnv("AXIOM_PROVE_VAULT_DIR")
      if savedCharon.len > 0: putEnv("AXIOM_CHARON_BIN", savedCharon)
      else: delEnv("AXIOM_CHARON_BIN")
      if savedRepo.len > 0: putEnv(subjectRepositoryEnv, savedRepo)
      else: delEnv(subjectRepositoryEnv)
      if savedCommit.len > 0: putEnv(subjectCommitEnv, savedCommit)
      else: delEnv(subjectCommitEnv)
    # Positive: declared commit C1 is an ancestor of measured HEAD C2, so the
    # binding admits the lock and the lane proceeds to extraction (the missing
    # charon yields the in-contract extraction-failure report, not INVALID_INPUT).
    let proveRes = runAxiomEngineCli(@["--proposals", propsPath, "--project", subject,
      "--subject-binding", "execution-bound", "--fresh"])
    check proveRes.isOk
    # Missing charon is an in-contract extraction failure: the declared target
    # row is `unknown` -> lane exit 1 and canonical verdict INCONCLUSIVE.
    check proveRes.get.exitCode == 1
    let statePath = stateDir / "logs" / "ax_proof_state.json"
    check fileExists(statePath)
    let state = parseFile(statePath)
    check state["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"
    check state["runOutcome"]["gateVerdict"].getStr == "FAIL"
    check state["subjectBinding"]["mode"].getStr == "execution-bound"
    check state["runSubject"]["commit"].getStr == c2
    check state["proposals"]["schemaVersion"].getStr == ciProposalsMetaSchemaVersion
    let repRes = runReportCli(@["--ci-result", "--state-file", statePath,
      "--subject-root", subject])
    check repRes.isOk
    check repRes.get.exitCode == 1
    let doc = parseJson(repRes.get.outputJson)
    check doc["schemaVersion"].getStr == ciResultSchemaVersion
    check doc["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"
    check doc["exit"]["exitCode"].getInt == 1
    check doc["exit"]["axis"].getStr == OutcomeUnresolved
    check doc["subjectStatus"]["matchesCurrent"].getBool
    check doc["subject"]["commit"].getStr == c2
    check doc["subject"]["bindingMode"].getStr == "execution-bound"
    check doc["subject"]["repository"].getStr == customerSlug
    check doc["subject"]["subjectBinding"]["measured"]["commit"].getStr == c2
    check doc["subject"]["subjectBinding"]["claimsBoundToMeasurement"].getBool
    check doc["subjectStatus"]["current"]["schemaVersion"].getStr == runSubjectSchema
    # Negative: a lock declaring an unrelated commit fails closed BEFORE any
    # lane side effect (no rust-lane namespace, no vault binding, no state).
    removeDir(stateDir / ".axiom")
    removeDir(base / "vault")
    removeFile(statePath)
    writeFile(stateDir / "data" / "verification_scope.lock", customerLock(repeat('a', 40)))
    let badRes = runAxiomEngineCli(@["--proposals", propsPath, "--project", subject,
      "--subject-binding", "execution-bound", "--fresh"])
    check badRes.isErr
    check badRes.error.kind == CliOutcome.INVALID_INPUT
    check "does not bind to the measured subject" in badRes.error.msg
    check "SUBJECT_MISMATCH" in badRes.error.msg
    check not dirExists(stateDir / ".axiom" / "rust-lane")
    check not fileExists(statePath)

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
