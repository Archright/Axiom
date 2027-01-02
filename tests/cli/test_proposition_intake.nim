{.push raises: [].}

## Tests for the BYO-Agent propositions intake (Phase 5.1) —
## `ax prove --proposals <path>`.
##
## Contract: docs/spec/byo_agent_proposition_contract.md (schema v2).
## Scope: the intake layer — schema / subject-claim fail-closed gates, the
## per-proposition capability seeds (INCAPABLE{UNKNOWN_SPEC |
## UNSUPPORTED_LOGIC} — not rejections), runtime overlay installation under
## $AXIOM_STATE_DIR/specs, the loader shadow-merge seam, and the generated
## parser surface. The full prove path (subject pin verification, lane
## dispatch, verdict display) is E2E territory and is intentionally not
## exercised here.

import std/[json, os, osproc, sequtils, strutils, times, unittest]
import cli/cli_surface_generated
import cli/cli_types
import cli/external_subject_registry
import cli/proposition_intake
import cli/verdict_display
import core/crypto/hash_kernel
import core/results
import core/utils/repo_root
import core/trusted/claim_projection
import core/trusted/specification_artifact

const fixtureSpecDir = repoRootConst() / "tests" / "fixtures" / "spec_overlays"
const fixtureSpecId = "SPEC-FIXTURE-CONSTRUCTED-GATE"
const fixtureSpecRelPath = "constructed_gate_fixture.json"
const fixtureRepositoryClaim = "acme/fixture-subject"
const fixtureCommitClaim = "0123456789abcdef0123456789abcdef01234567"

proc validPropositionsJson(specId: string = fixtureSpecId;
                           target: string = "fixture_gate_subject::gateAccept";
                           id: string = "prop-1";
                           claimForm: bool = false): JsonNode =
  var proposition = %*{
    "id": id,
    "target": target,
    "source_location": {"file": "fixture_gate_subject.nim", "line": 21},
    "explanation": "gateAccept disagrees with the forbid set for c=2"
  }
  if claimForm:
    proposition["logic"] = %("forbid-set-membership")
    proposition["expression"] = %("gateAccept(2) == false")
  else:
    proposition["specId"] = %specId
  %*{
    "schema_version": 2,
    "subject": {
      "repository": fixtureRepositoryClaim,
      "commit": fixtureCommitClaim
    },
    "agent": {"id": "test-agent", "version": "1.0.0"},
    "propositions": [proposition]
  }

proc freshStateDir(name: string): string =
  getTempDir() / "axiom_byoa_intake_" & name & "_" & $epochTime()

proc committedFixture(): JsonNode {.raises: [CatchableError].} =
  parseJson(readFile(fixtureSpecDir / fixtureSpecRelPath))

proc committedFixtureBlobSha(): string {.raises: [CatchableError].} =
  committedFixture(){"subject"}{"blobSha256"}.getStr("")

# ---------------------------------------------------------------------------
# Suite 1 — generated parser surface
# ---------------------------------------------------------------------------

suite "--proposals parser surface (cli_surface_generated)":
  test "parses the path value into the proposals field":
    let res = parseAxProveFlags(@["--proposals", "/tmp/propositions.json"])
    check res.ok
    check res.value.proposals == "/tmp/propositions.json"
  test "missing value fails with the canonical message":
    let res = parseAxProveFlags(@["--proposals"])
    check not res.ok
    check res.err == "missing value: --proposals"
  test "help text mentions --proposals":
    check axProveFlagsHelp().contains("--proposals")

suite "issue #1725 - --target parser surface (cli_surface_generated)":
  test "omitted --target keeps the empty sentinel (batch)":
    let res = parseAxProveFlags(@[])
    check res.ok
    check res.value.target == ""
  test "explicit empty --target is rejected at the CLI boundary":
    let res = parseAxProveFlags(@["--target", ""])
    check not res.ok
    check res.err == "empty value: --target"
  test "missing --target value keeps the canonical message":
    let res = parseAxProveFlags(@["--target"])
    check not res.ok
    check res.err == "missing value: --target"
  test "non-empty --target parses verbatim":
    let res = parseAxProveFlags(@["--target", "axiom_impl_probe::m1::Dog::speak"])
    check res.ok
    check res.value.target == "axiom_impl_probe::m1::Dog::speak"

# ---------------------------------------------------------------------------
# Suite 2 — closed-shape schema validation (pure)
# ---------------------------------------------------------------------------

suite "parsePropositionsSchema (BAD_SCHEMA / NO_PROPOSALS)":
  test "valid lane-form document projects every declared field":
    let res = parsePropositionsSchema(validPropositionsJson())
    check res.ok
    check res.value.subjectRepository == fixtureRepositoryClaim
    check res.value.subjectCommit == fixtureCommitClaim
    check res.value.agentId == "test-agent"
    check res.value.agentVersion == "1.0.0"
    check res.value.propositions.len == 1
    check res.value.propositions[0].id == "prop-1"
    check res.value.propositions[0].form == pfLane
    check res.value.propositions[0].specId == fixtureSpecId
    check res.value.propositions[0].sourceLine == 21
  test "valid claim-form document projects logic and expression":
    let res = parsePropositionsSchema(validPropositionsJson(claimForm = true))
    check res.ok
    check res.value.propositions[0].form == pfClaim
    check res.value.propositions[0].specId == ""
    check res.value.propositions[0].logic == "forbid-set-membership"
    check res.value.propositions[0].expression == "gateAccept(2) == false"
  test "non-object root is BAD_SCHEMA":
    check parsePropositionsSchema(newJArray()).error.contains("BAD_SCHEMA")
  test "schema_version 1 (v1) is BAD_SCHEMA — v2 is the only accepted version":
    var doc = validPropositionsJson()
    doc["schema_version"] = %1
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "schema_version other than 2 is BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc["schema_version"] = %3
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "missing schema_version is BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc.delete("schema_version")
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "empty subject.repository is BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc{"subject"}["repository"] = %""
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "non-40-hex subject.commit is BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc{"subject"}["commit"] = %"deadbeef"
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "empty agent.id is BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc{"agent"}["id"] = %""
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "propositions of non-array type is BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc["propositions"] = %"not-an-array"
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "empty propositions array is NO_PROPOSALS":
    var doc = validPropositionsJson()
    doc["propositions"] = %[]
    check parsePropositionsSchema(doc).error.contains("NO_PROPOSALS")
  test "missing proposition.id is BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc{"propositions"}{0}.delete("id")
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "empty proposition.id is BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc{"propositions"}{0}["id"] = %""
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "proposition.id over 128 characters is BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc{"propositions"}{0}["id"] = %repeat("x", 129)
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "duplicate proposition.id is BAD_SCHEMA":
    var doc = validPropositionsJson()
    var second = doc{"propositions"}{0}.copy()
    second["target"] = %"fixture_gate_subject::fixtureControlReject"
    doc{"propositions"}.add(second)
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
    check parsePropositionsSchema(doc).error.contains("unique")
  test "lane-form and claim-form together are BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc{"propositions"}{0}["logic"] = %"forbid-set-membership"
    doc{"propositions"}{0}["expression"] = %"gateAccept(2) == false"
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "neither lane-form nor claim-form is BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc{"propositions"}{0}.delete("specId")
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "claim-form without expression is BAD_SCHEMA":
    var doc = validPropositionsJson(claimForm = true)
    doc{"propositions"}{0}.delete("expression")
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "claim-form logic over 128 characters is BAD_SCHEMA":
    var doc = validPropositionsJson(claimForm = true)
    doc{"propositions"}{0}["logic"] = %repeat("y", 129)
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "claim-form expression over 4096 characters is BAD_SCHEMA":
    var doc = validPropositionsJson(claimForm = true)
    doc{"propositions"}{0}["expression"] = %repeat("z", 4097)
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "more than 32 propositions is BAD_SCHEMA":
    var doc = validPropositionsJson()
    for i in 1 .. 32:
      var extra = doc{"propositions"}{0}.copy()
      extra["id"] = %("prop-" & $i)
      doc{"propositions"}.add(extra)
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "empty proposition.specId is BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc{"propositions"}{0}["specId"] = %""
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "empty proposition.target is BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc{"propositions"}{0}["target"] = %""
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "source_location is optional in v2":
    var doc = validPropositionsJson()
    doc{"propositions"}{0}.delete("source_location")
    let res = parsePropositionsSchema(doc)
    check res.ok
    check res.value.propositions[0].sourceFile == ""
    check res.value.propositions[0].sourceLine == 0
  test "malformed source_location object is BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc{"propositions"}{0}["source_location"] = %"not-an-object"
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "negative source_location.line is BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc{"propositions"}{0}{"source_location"}["line"] = %(-1)
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")
  test "explanation is optional in v2":
    var doc = validPropositionsJson()
    doc{"propositions"}{0}.delete("explanation")
    check parsePropositionsSchema(doc).ok
  test "non-string explanation is BAD_SCHEMA":
    var doc = validPropositionsJson()
    doc{"propositions"}{0}["explanation"] = %42
    check parsePropositionsSchema(doc).error.contains("BAD_SCHEMA")

# ---------------------------------------------------------------------------
# Suite 3 — intake: claims, specId resolution, overlay installation
# ---------------------------------------------------------------------------

suite "ingestPropositionsFile (fixture catalog)":
  test "valid intake installs the runtime overlay (local mode, env unset)":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let stateDir = freshStateDir("local")
    createDir(stateDir)
    defer: removeDir(stateDir)
    let propsPath = stateDir / "propositions.json"
    writeFile(propsPath, pretty(validPropositionsJson()))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
                                     stateDirOverride = stateDir)
    check res.ok
    check res.value.target == "fixture_gate_subject::gateAccept"
    check res.value.overlaySpecRelPaths == @[fixtureSpecRelPath]
    let overlayPath = stateDir / "specs" / fixtureSpecRelPath
    check fileExists(overlayPath)
    let overlay = parseJson(readFile(overlayPath))
    # local mode: the JSON claim is the recorded claim, accepted as-is
    check overlay{"subject"}{"repository"}.getStr("") == fixtureRepositoryClaim
    # catalog pins are byte-identical — intake never rewrites a pin
    check overlay{"subject"}{"blobSha256"}.getStr("") == committedFixtureBlobSha()
    check overlay{"specId"}.getStr("") == fixtureSpecId
  test "matching subject env accepts intake and stamps the overlay slug":
    # env set ⇒ the JSON claim must equal it (else SUBJECT_MISMATCH, tested
    # below); on agreement the overlay carries the authoritative slug.
    delEnv(subjectCommitEnv)
    putEnv(subjectRepositoryEnv, fixtureRepositoryClaim)
    defer: delEnv(subjectRepositoryEnv)
    let stateDir = freshStateDir("auth")
    createDir(stateDir)
    defer: removeDir(stateDir)
    let propsPath = stateDir / "propositions.json"
    writeFile(propsPath, pretty(validPropositionsJson()))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
                                     stateDirOverride = stateDir)
    check res.ok
    let overlay = parseJson(readFile(stateDir / "specs" / fixtureSpecRelPath))
    check overlay{"subject"}{"repository"}.getStr("") == fixtureRepositoryClaim
    check overlay{"subject"}{"blobSha256"}.getStr("") == committedFixtureBlobSha()
  test "repository env mismatch is SUBJECT_MISMATCH":
    delEnv(subjectCommitEnv)
    putEnv(subjectRepositoryEnv, "other/repo")
    defer: delEnv(subjectRepositoryEnv)
    let stateDir = freshStateDir("mismatch")
    createDir(stateDir)
    defer: removeDir(stateDir)
    let propsPath = stateDir / "propositions.json"
    writeFile(propsPath, pretty(validPropositionsJson()))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
                                     stateDirOverride = stateDir)
    check not res.ok
    check res.error.contains("SUBJECT_MISMATCH")
  test "commit env mismatch is SUBJECT_MISMATCH":
    delEnv(subjectRepositoryEnv)
    putEnv(subjectCommitEnv, "ffffffffffffffffffffffffffffffffffffffff")
    defer: delEnv(subjectCommitEnv)
    let stateDir = freshStateDir("cmismatch")
    createDir(stateDir)
    defer: removeDir(stateDir)
    let propsPath = stateDir / "propositions.json"
    writeFile(propsPath, pretty(validPropositionsJson()))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
                                     stateDirOverride = stateDir)
    check not res.ok
    check res.error.contains("SUBJECT_MISMATCH")
  test "unknown specId is a per-proposition INCAPABLE seed, not a rejection":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let stateDir = freshStateDir("unsupported")
    createDir(stateDir)
    defer: removeDir(stateDir)
    let propsPath = stateDir / "propositions.json"
    writeFile(propsPath,
      pretty(validPropositionsJson(specId = "SPEC-DOES-NOT-EXIST", id = "prop-x")))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
                                     stateDirOverride = stateDir)
    check res.ok
    check res.value.overlaySpecRelPaths.len == 0
    check res.value.incapableSeeds.len == 1
    check res.value.incapableSeeds[0][0] == "prop-x"
    check res.value.incapableSeeds[0][1] == pcrUnknownSpec
  test "claim-form proposition is accepted with an UNSUPPORTED_LOGIC seed":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let stateDir = freshStateDir("claim")
    createDir(stateDir)
    defer: removeDir(stateDir)
    let propsPath = stateDir / "propositions.json"
    writeFile(propsPath, pretty(validPropositionsJson(claimForm = true)))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
                                     stateDirOverride = stateDir)
    check res.ok
    check res.value.target == "fixture_gate_subject::gateAccept"
    check res.value.overlaySpecRelPaths.len == 0
    check res.value.incapableSeeds ==
      @[(("prop-1", pcrUnsupportedLogic))]
  test "mixed document: resolvable lane installs its overlay, unknown and claim-form propositions seed INCAPABLE":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let stateDir = freshStateDir("mixed")
    createDir(stateDir)
    defer: removeDir(stateDir)
    var doc = validPropositionsJson()
    doc{"propositions"}.add(%*{
      "id": "prop-unknown",
      "specId": "SPEC-DOES-NOT-EXIST",
      "target": "fixture_gate_subject::gateAccept",
      "source_location": {"file": "fixture_gate_subject.nim", "line": 21},
      "explanation": "unknown catalog reference"
    })
    doc{"propositions"}.add(%*{
      "id": "prop-claim",
      "logic": "forbid-set-membership",
      "expression": "gateAccept(2) == false",
      "target": "fixture_gate_subject::gateAccept"
    })
    let propsPath = stateDir / "propositions.json"
    writeFile(propsPath, pretty(doc))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
                                     stateDirOverride = stateDir)
    check res.ok
    # the resolvable proposition's overlay installs; the others get no overlay
    check res.value.overlaySpecRelPaths == @[fixtureSpecRelPath]
    check fileExists(stateDir / "specs" / fixtureSpecRelPath)
    check res.value.incapableSeeds ==
      @[(("prop-unknown", pcrUnknownSpec)), (("prop-claim", pcrUnsupportedLogic))]
  test "committed catalog resolves a real config/spec specId":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let stateDir = freshStateDir("committed")
    createDir(stateDir)
    defer: removeDir(stateDir)
    let propsPath = stateDir / "propositions.json"
    writeFile(propsPath,
      pretty(validPropositionsJson(specId = "SPEC-TOML-D2-AGENT",
                                   target = "toml_serialization/lexer::scanString")))
    # default specDir = the committed config/spec catalog
    let res = ingestPropositionsFile(propsPath, stateDirOverride = stateDir)
    check res.ok
    check res.value.overlaySpecRelPaths == @["toml_d2_agent_spec.json"]
    check fileExists(stateDir / "specs" / "toml_d2_agent_spec.json")
  test "multiple distinct targets are rejected (one prove run per target)":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let stateDir = freshStateDir("multi")
    createDir(stateDir)
    defer: removeDir(stateDir)
    var doc = validPropositionsJson()
    doc{"propositions"}.add(%*{
      "id": "prop-2",
      "specId": fixtureSpecId,
      "target": "fixture_gate_subject::fixtureControlReject",
      "source_location": {"file": "fixture_gate_subject.nim", "line": 23},
      "explanation": "control carrier"
    })
    let propsPath = stateDir / "propositions.json"
    writeFile(propsPath, pretty(doc))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
                                     stateDirOverride = stateDir)
    check not res.ok
    check res.error.contains("MULTIPLE_TARGETS")
  test "duplicate (specId, target) propositions dedupe to one overlay document":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let stateDir = freshStateDir("dedupe")
    createDir(stateDir)
    defer: removeDir(stateDir)
    var doc = validPropositionsJson()
    doc{"propositions"}.add(%*{
      "id": "prop-2",
      "specId": fixtureSpecId,
      "target": "fixture_gate_subject::gateAccept",
      "source_location": {"file": "fixture_gate_subject.nim", "line": 21},
      "explanation": "same lane reference under a distinct id"
    })
    let propsPath = stateDir / "propositions.json"
    writeFile(propsPath, pretty(doc))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
                                     stateDirOverride = stateDir)
    check res.ok
    check res.value.overlaySpecRelPaths == @[fixtureSpecRelPath]
    check res.value.propositions.len == 2
    check res.value.incapableSeeds.len == 0
  test "document over 262144 bytes is BAD_SCHEMA":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let stateDir = freshStateDir("toobig")
    createDir(stateDir)
    defer: removeDir(stateDir)
    let propsPath = stateDir / "propositions.json"
    var doc = validPropositionsJson()
    doc["padding"] = %repeat("p", 262144)
    writeFile(propsPath, pretty(doc))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
                                     stateDirOverride = stateDir)
    check not res.ok
    check res.error.contains("BAD_SCHEMA")
    check res.error.contains("262144")
  test "malformed JSON is BAD_SCHEMA":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let stateDir = freshStateDir("malformed")
    createDir(stateDir)
    defer: removeDir(stateDir)
    let propsPath = stateDir / "propositions.json"
    writeFile(propsPath, "{oops")
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
                                     stateDirOverride = stateDir)
    check not res.ok
    check res.error.contains("BAD_SCHEMA")
  test "missing file is BAD_SCHEMA":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let res = ingestPropositionsFile("/nonexistent/propositions.json",
                                     specDir = fixtureSpecDir,
                                     stateDirOverride = getTempDir())
    check not res.ok
    check res.error.contains("BAD_SCHEMA")
  test "unset AXIOM_STATE_DIR without override fails closed":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    delEnv("AXIOM_STATE_DIR")
    let propsPath = getTempDir() / "axiom_byoa_intake_nostate_props.json"
    writeFile(propsPath, pretty(validPropositionsJson()))
    defer: removeFile(propsPath)
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir)
    check not res.ok
    check res.error.contains("AXIOM_STATE_DIR")

# ---------------------------------------------------------------------------
# Suite 4 — loader shadow-merge seam (overlayDir)
# ---------------------------------------------------------------------------

suite "loadExternalSubjectRegistry overlayDir shadow-merge":
  test "committed load is unchanged without overlayDir":
    let res = loadExternalSubjectRegistry(fixtureSpecDir)
    check res.ok
    check res.value.entries.len == 1
    check res.value.entries[0].specId == fixtureSpecId
    check res.value.entries[0].raw{"subject"}{"repository"}.getStr("") ==
      "fixture-only (tests/fixtures/spec_overlays/fixture_gate_subject/ — no real subject tree)"
  test "overlay shadows the same specRelPath":
    let overlayDir = freshStateDir("shadow")
    createDir(overlayDir)
    defer: removeDir(overlayDir)
    var shadowDoc = committedFixture()
    shadowDoc{"subject"}["repository"] = %"shadow/slug"
    writeFile(overlayDir / fixtureSpecRelPath, pretty(shadowDoc))
    let res = loadExternalSubjectRegistry(fixtureSpecDir, overlayDir = overlayDir)
    check res.ok
    # shadowed, NOT duplicated: one entry, overlay document wins
    check res.value.entries.len == 1
    check res.value.entries[0].raw{"subject"}{"repository"}.getStr("") == "shadow/slug"
    check res.value.entries[0].raw{"subject"}{"blobSha256"}.getStr("") ==
      committedFixtureBlobSha()
  test "overlay entry reusing a specId under a new filename is a duplicate-specId rejection":
    let overlayDir = freshStateDir("dupespec")
    createDir(overlayDir)
    defer: removeDir(overlayDir)
    var renamedDoc = committedFixture()
    writeFile(overlayDir / "renamed_fixture.json", pretty(renamedDoc))
    let res = loadExternalSubjectRegistry(fixtureSpecDir, overlayDir = overlayDir)
    check not res.ok
    check res.error.contains("duplicate specId")
  test "overlay entry naming the same subject under a new specId is an overlap rejection":
    let overlayDir = freshStateDir("overlap")
    createDir(overlayDir)
    defer: removeDir(overlayDir)
    var secondDoc = committedFixture()
    secondDoc["specId"] = %"SPEC-FIXTURE-CONSTRUCTED-GATE-2"
    writeFile(overlayDir / "second_fixture.json", pretty(secondDoc))
    let res = loadExternalSubjectRegistry(fixtureSpecDir, overlayDir = overlayDir)
    check not res.ok
    check res.error.contains("same-precedence")

suite "intake freezes submitted overlay identities (submission authority)":
  test "installed overlay selection records the spec id and canonical digest":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let stateDir = freshStateDir("submitted_identity")
    createDir(stateDir)
    defer: removeDir(stateDir)
    let propsPath = stateDir / "propositions.json"
    writeFile(propsPath, pretty(validPropositionsJson()))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
      stateDirOverride = stateDir)
    check res.ok
    let intake = res.value
    check intake.overlaySpecRelPaths == @[fixtureSpecRelPath]
    check intake.overlaySpecSelections.len == 1
    let sel = intake.overlaySpecSelections[0]
    check sel.specRelPath == fixtureSpecRelPath
    check sel.specId == fixtureSpecId
    check sel.specDigest.len == 64
    let doc = parseJson(readFile(stateDir / "specs" / fixtureSpecRelPath))
    let specRes = explicitSpecFromOverlay(doc)
    check specRes.isOk
    check specRes.get().specIdentity == sel.specDigest
    check submittedLaneSpecIds(intake) == @[fixtureSpecId]

  test "submitted COUT intake digest equals the COUT spec identity; sidecar not installed":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let stateDir = freshStateDir("submitted_cout")
    createDir(stateDir)
    defer: removeDir(stateDir)
    var doc = validPropositionsJson(specId = "SPEC-B36-COUT",
      target = "stew/base36.nim::decodedLength")
    let propsPath = stateDir / "propositions.json"
    writeFile(propsPath, pretty(doc))
    let res = ingestPropositionsFile(propsPath, stateDirOverride = stateDir)
    check res.ok
    let intake = res.value
    check intake.overlaySpecRelPaths == @["nim_stew_base36_cout_spec.json"]
    check intake.overlaySpecSelections.len == 1
    check intake.overlaySpecSelections[0].specId == "SPEC-B36-COUT"
    check intake.overlaySpecSelections[0].specDigest.len == 64
    check intake.overlaySpecSelections[0].specDigest !=
      "3f55eaa79f3708894a04d62bc7ac32c9e2a8fe84d4f575348318d7290d237ea8"
    check not fileExists(stateDir / "specs" / "nim_stew_base36_sidecar.json")
    check submittedLaneSpecIds(intake) == @["SPEC-B36-COUT"]
    # The submitted COUT proposition is authorized; accepting the unsubmitted
    # sidecar overlay would be the silent substitution defect.
    let regRes = loadExternalSubjectRegistry(repoRootConst() / "config" / "spec")
    check regRes.isOk
    var sidecarEntry: RegistryEntry
    for entry in regRes.get().entries:
      if entry.specId == "SPEC-B36-SIDECAR":
        sidecarEntry = entry
    let problem = submissionSelectionProblem(intake, @[AdoptedSpecChoice(
      unitKey: "stew/base36.nim::decodedLength",
      specRelPath: sidecarEntry.specRelPath, specId: sidecarEntry.specId,
      specDigest: sidecarEntry.specDigest)], regRes.get().entries)
    check problem.startsWith("SUBMITTED_SPEC_NOT_ADOPTED:")

  test "a document explicitly submitting both same-target specs installs both":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let stateDir = freshStateDir("submitted_both")
    createDir(stateDir)
    defer: removeDir(stateDir)
    var doc = validPropositionsJson(specId = "SPEC-B36-COUT",
      target = "stew/base36.nim::decodedLength")
    doc{"propositions"}.add(%*{
      "id": "b36-2",
      "specId": "SPEC-B36-SIDECAR",
      "target": "stew/base36.nim::decodedLength",
      "source_location": {"file": "stew/base36.nim", "line": 57},
      "explanation": "explicit second spec"
    })
    let propsPath = stateDir / "propositions.json"
    writeFile(propsPath, pretty(doc))
    let res = ingestPropositionsFile(propsPath, stateDirOverride = stateDir)
    check res.ok
    let intake = res.value
    check "nim_stew_base36_cout_spec.json" in intake.overlaySpecRelPaths
    check "nim_stew_base36_sidecar.json" in intake.overlaySpecRelPaths
    check intake.overlaySpecSelections.len == 2
    check submittedLaneSpecIds(intake) == @["SPEC-B36-COUT", "SPEC-B36-SIDECAR"]
    let regRes = loadExternalSubjectRegistry(repoRootConst() / "config" / "spec")
    check regRes.isOk
    var sidecarEntry: RegistryEntry
    for entry in regRes.get().entries:
      if entry.specId == "SPEC-B36-SIDECAR":
        sidecarEntry = entry
    # Precedence winner (sidecar) is one of the explicitly submitted specs:
    # authorized, not a substitution.
    check submissionSelectionProblem(intake, @[AdoptedSpecChoice(
      unitKey: "stew/base36.nim::decodedLength",
      specRelPath: sidecarEntry.specRelPath, specId: sidecarEntry.specId,
      specDigest: sidecarEntry.specDigest)], regRes.get().entries) == ""

  test "installed overlay digest mismatch fails intake closed":
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    let stateDir = freshStateDir("installed_mismatch")
    createDir(stateDir)
    defer: removeDir(stateDir)
    let propsPath = stateDir / "propositions.json"
    writeFile(propsPath, pretty(validPropositionsJson()))
    let res = ingestPropositionsFile(propsPath, specDir = fixtureSpecDir,
      stateDirOverride = stateDir)
    check res.ok
    # A tampered installed overlay no longer yields the frozen digest.
    var installed = parseJson(readFile(stateDir / "specs" / fixtureSpecRelPath))
    installed["canonicalSpecIR"] = %*["tampered"]
    writeFile(stateDir / "specs" / fixtureSpecRelPath, pretty(installed))
    let reread = explicitSpecFromOverlay(installed)
    check reread.isOk
    check reread.get().specIdentity != res.value.overlaySpecSelections[0].specDigest


suite "claim-form typed IR capability reasons":
  proc intakeClaim(logic, expression, caseName: string): PropositionIntake {.raises: [CatchableError].} =
    let stateDir = freshStateDir("typed_claim_" & caseName)
    createDir(stateDir)
    let propsPath = stateDir / "props.json"
    var raw = validPropositionsJson(claimForm = true)
    raw["propositions"][0]["logic"] = %logic
    raw["propositions"][0]["expression"] = %expression
    writeFile(propsPath, pretty(raw))
    let res = ingestPropositionsFile(propsPath, fixtureSpecDir, stateDir)
    if res.isErr:
      raise newException(AssertionDefect, "intake unexpectedly rejected: " & res.error)
    result = res.get
    removeDir(stateDir)

  test "canonical typed IR is admitted but claim lane is explicitly unequipped":
    let intake = intakeClaim("axiom-ir-v1", "BIN(boEq,V(n:BV64),L(5))", "good")
    check intake.propositions.len == 1
    check intake.propositions[0].id == "prop-1"
    check intake.propositions[0].form == pfClaim
    check intake.overlaySpecRelPaths.len == 0
    check intake.incapableSeeds == @[("prop-1", pcrClaimLaneNotEquipped)]
    check $intake.incapableSeeds[0].reason == "CLAIM_LANE_NOT_EQUIPPED"

  test "typed IR unsupported and malformed forms receive specific reason codes":
    for row in [
      ("(forall ((n BV64)) true)", pcrUnsupportedQuantifier),
      ("BIN(boUnsupported,L(0),L(1))", pcrUnsupportedClaimOperator),
      ("BIN(boEq,V(n:BV64),L(5)) trailing", pcrMalformedClaimIr),
      ("L(5)", pcrClaimNotBoolean),
      ("BIN(boEq, V(n:BV64), L(5))", pcrNoncanonicalClaimIr)]:
      let intake = intakeClaim("axiom-ir-v1", row[0], $row[1])
      check intake.incapableSeeds == @[("prop-1", row[1])]
      check intake.overlaySpecRelPaths.len == 0

  test "unknown logic keeps generic UNSUPPORTED_LOGIC and lane form is unchanged":
    let intake = intakeClaim("custom-logic", "f(x) == x", "unknown")
    check intake.incapableSeeds == @[("prop-1", pcrUnsupportedLogic)]
    check $intake.incapableSeeds[0].reason == "UNSUPPORTED_LOGIC"

  test "documented canonical axiom-ir-v1 examples never classify as MALFORMED_CLAIM_IR":
    # docs/spec/byo_agent_proposition_contract.md section 14 canonical examples:
    # a comparison Bool term and the always-true / always-false equalities.
    for expr in [claimIrCanonicalExample, claimIrCanonicalTrueExample,
                 "BIN(boEq,L(0),L(1))"]:
      let intake = intakeClaim("axiom-ir-v1", expr, "doc_" & expr)
      check intake.incapableSeeds == @[("prop-1", pcrClaimLaneNotEquipped)]
      check $intake.incapableSeeds[0].reason != "MALFORMED_CLAIM_IR"
      check intake.incapableDetails.len == 0

  test "MALFORMED_CLAIM_IR diagnostic carries grammar pointer and offending token":
    let bareTrue = intakeClaim("axiom-ir-v1", "true", "malformed_true")
    check bareTrue.incapableSeeds == @[("prop-1", pcrMalformedClaimIr)]
    check bareTrue.incapableDetails.len == 1
    let detail = incapableDetail(bareTrue, "prop-1")
    check detail.contains("MALFORMED_CLAIM_IR")
    check detail.contains(claimIrGrammarPointer)
    check detail.contains("docs/spec/byo_agent_proposition_contract.md#14")
    check detail.contains(claimIrCanonicalExample)
    check detail.contains("got=\"true\" at offset 0")
    check detail.contains("bare true/false is not in the grammar")
    let trailing = intakeClaim("axiom-ir-v1",
      "BIN(boEq,V(n:BV64),L(5)) trailing", "malformed_trailing")
    check trailing.incapableSeeds == @[("prop-1", pcrMalformedClaimIr)]
    check incapableDetail(trailing, "prop-1").contains("got=\"trailing\"")
    # L(n) is a BV64 integer literal; L(true) is not a Bool literal.
    let ltrue = intakeClaim("axiom-ir-v1", "L(true)", "malformed_ltrue")
    check ltrue.incapableSeeds == @[("prop-1", pcrMalformedClaimIr)]
    check incapableDetail(ltrue, "prop-1").contains("got=\"true\" at offset 2")

  test "capability rollup serializes malformed detail without changing closed reason":
    let intake = intakeClaim("axiom-ir-v1", "true", "rollup_detail")
    var rollup: seq[PropositionRollupDisplay] = @[]
    for seed in intake.incapableSeeds:
      rollup.add(PropositionRollupDisplay(
        id: seed.id,
        capabilityStatus: propositionCapabilityIncapableSpelling,
        capabilityReason: $seed.reason,
        capabilityDetail: incapableDetail(intake, seed.id),
        attempted: false, verdict: ""))
    let j = propositionsToJson(rollup)
    check j[0]{"capability"}{"status"}.getStr("") == "INCAPABLE"
    check j[0]{"capability"}{"reason"}.getStr("") == "MALFORMED_CLAIM_IR"
    check j[0]{"capability"}{"detail"}.getStr("").contains(
      "docs/spec/byo_agent_proposition_contract.md#14")
    check j[0]{"verification"}{"attempted"}.getBool() == false
    check j[0]{"verification"}{"verdict"}.kind == JNull


suite "structured claim IR (axiom-claim-ir-v1) reason codes":
  proc intakeExpr(expression, caseName: string): PropositionIntake {.raises: [CatchableError].} =
    let stateDir = freshStateDir("structured_claim_" & caseName)
    createDir(stateDir)
    let propsPath = stateDir / "props.json"
    var raw = validPropositionsJson(claimForm = true)
    raw["propositions"][0]["logic"] = %"axiom-claim-ir-v1"
    raw["propositions"][0]["expression"] = %expression
    writeFile(propsPath, pretty(raw))
    let res = ingestPropositionsFile(propsPath, fixtureSpecDir, stateDir)
    if res.isErr:
      raise newException(AssertionDefect, "intake unexpectedly rejected: " & res.error)
    result = res.get
    removeDir(stateDir)

  proc structuredExpr(claim: JsonNode): string =
    $claim

  test "schema-valid single-target structured claim is admitted as capability-only":
    let expr = structuredExpr(%*{
      "version": 1,
      "targets": ["fixture_gate_subject::gateAccept"],
      "pre": ["BIN(boLe,L(0),V(n:BV64))"],
      "post": ["BIN(boEq,V(n:BV64),L(5))"]})
    let intake = intakeExpr(expr, "good")
    check intake.propositions[0].logic == "axiom-claim-ir-v1"
    check intake.incapableSeeds == @[("prop-1", pcrClaimLaneNotEquipped)]
    check $intake.incapableSeeds[0].reason == "CLAIM_LANE_NOT_EQUIPPED"
    check intake.overlaySpecRelPaths.len == 0
    check intake.incapableDetails.len == 0

  test "documented structured claim example never classifies as MALFORMED_CLAIM_IR":
    # docs/spec/byo_agent_proposition_contract.md section 14.1 canonical example.
    let expr = "{\"version\":1,\"targets\":[\"fixture_gate_subject::gateAccept\"]," &
      "\"post\":[\"BIN(boEq,V(n:BV64),L(5))\"]}"
    let intake = intakeExpr(expr, "doc_structured")
    check intake.incapableSeeds == @[("prop-1", pcrClaimLaneNotEquipped)]
    check intake.incapableDetails.len == 0

  test "structured MALFORMED_CLAIM_IR diagnostic carries grammar pointer and token":
    let extra = structuredExpr(%*{
      "version": 1,
      "targets": ["fixture_gate_subject::gateAccept"],
      "post": ["BIN(boEq,V(n:BV64),L(5))"], "extra": true})
    let extraIntake = intakeExpr(extra, "malformed_extra_detail")
    check extraIntake.incapableSeeds == @[("prop-1", pcrMalformedClaimIr)]
    let extraDetail = incapableDetail(extraIntake, "prop-1")
    check extraDetail.contains("docs/spec/byo_agent_proposition_contract.md#14.1")
    check extraDetail.contains("got=key \"extra\"")
    let invalidIntake = intakeExpr("{", "malformed_json_detail")
    check incapableDetail(invalidIntake, "prop-1").contains("invalid JSON")
    let badClause = structuredExpr(%*{
      "version": 1,
      "targets": ["fixture_gate_subject::gateAccept"],
      "post": ["true"]})
    let badClauseIntake = intakeExpr(badClause, "malformed_clause_detail")
    let clauseDetail = incapableDetail(badClauseIntake, "prop-1")
    check clauseDetail.contains("docs/spec/byo_agent_proposition_contract.md#14.1")
    check clauseDetail.contains("got=\"true\" at offset 0 in post[0]")

  test "multi-target and target-mismatch claims get specific target reasons":
    let multi = structuredExpr(%*{
      "version": 1,
      "targets": ["fixture_gate_subject::gateAccept",
                  "fixture_gate_subject::other"],
      "post": ["BIN(boEq,V(n:BV64),L(5))"]})
    let multiIntake = intakeExpr(multi, "multi")
    check multiIntake.incapableSeeds == @[("prop-1", pcrUnsupportedMultiTarget)]
    check $multiIntake.incapableSeeds[0].reason == "UNSUPPORTED_MULTI_TARGET"
    let wrong = structuredExpr(%*{
      "version": 1,
      "targets": ["other::symbol"],
      "post": ["BIN(boEq,V(n:BV64),L(5))"]})
    let wrongIntake = intakeExpr(wrong, "wrong_target")
    check wrongIntake.incapableSeeds == @[("prop-1", pcrUnsupportedTargetMismatch)]
    check $wrongIntake.incapableSeeds[0].reason == "UNSUPPORTED_TARGET_MISMATCH"

  test "version and malformed schema failures get distinct reasons":
    let v2 = structuredExpr(%*{
      "version": 2,
      "targets": ["fixture_gate_subject::gateAccept"],
      "post": ["BIN(boEq,V(n:BV64),L(5))"]})
    check intakeExpr(v2, "v2").incapableSeeds == @[("prop-1", pcrUnsupportedClaimVersion)]
    for bad in [
      "{",
      "[]",
      structuredExpr(%*{"version": 1, "targets": []}),
      structuredExpr(%*{"version": 1, "targets": ["fixture_gate_subject::gateAccept"],
                         "post": ["BIN(boEq,V(n:BV64),L(5))"], "extra": true}),
      structuredExpr(%*{"version": 1, "targets": ["fixture_gate_subject::gateAccept"]})]:
      check intakeExpr(bad, "malformed").incapableSeeds ==
        @[("prop-1", pcrMalformedClaimIr)]

  test "each typed clause failure retains its specific IR reason":
    for row in [
      ("(forall ((n BV64)) true)", pcrUnsupportedQuantifier),
      ("BIN(boUnsupported,L(0),L(1))", pcrUnsupportedClaimOperator),
      ("BIN(boEq,V(n:BV64),L(5)) trailing", pcrMalformedClaimIr),
      ("L(5)", pcrClaimNotBoolean),
      ("BIN(boEq, V(n:BV64), L(5))", pcrNoncanonicalClaimIr)]:
      let expr = structuredExpr(%*{
        "version": 1,
        "targets": ["fixture_gate_subject::gateAccept"],
        "post": [row[0]]})
      check intakeExpr(expr, "clause_" & $row[1]).incapableSeeds ==
        @[("prop-1", row[1])]


# ---------------------------------------------------------------------------
# Suite 5 - structured claim IR v2 (axiom-claim-ir-v2): relational /
# cross-function claim lowering, deterministic solver evaluation, and the
# machine-readable unsupported-reason taxonomy (#1172).
# ---------------------------------------------------------------------------

const v2TicketTarget = "fixture_gate_subject::gateAccept"
const v2TicketOtherTarget = "fixture_gate_subject::fixtureControlReject"

proc isLowerHexLen(s: string; n: int): bool =
  s.len == n and s.allCharsInSet({'0'..'9', 'a'..'f'})

proc intakeClaimV2(expression: string; caseName: string;
    target: string = v2TicketTarget): PropositionIntake {.raises: [CatchableError].} =
  let stateDir = freshStateDir("claim_v2_" & caseName)
  createDir(stateDir)
  let propsPath = stateDir / "props.json"
  var raw = validPropositionsJson(claimForm = true, target = target)
  raw["propositions"][0]["logic"] = %"axiom-claim-ir-v2"
  raw["propositions"][0]["expression"] = %expression
  writeFile(propsPath, pretty(raw))
  let res = ingestPropositionsFile(propsPath, fixtureSpecDir, stateDir)
  if res.isErr:
    removeDir(stateDir)
    raise newException(AssertionDefect, "intake unexpectedly rejected: " & res.error)
  result = res.get
  removeDir(stateDir)

proc v2TicketWidthClaim(): JsonNode =
  ## Ticket-shaped two-symbol integer-width claim: the defective signing
  ## function truncates w (subtracting 2^32 on the 64-bit domain
  ## [2^32, 2^32+1]) while the law returns w; the postcondition claims they
  ## agree. The claim must be DISPROVED with a model, not UNSUPPORTED_LOGIC.
  %*{
    "version": 2,
    "targets": [v2TicketTarget, v2TicketOtherTarget],
    "functions": [
      {"name": "ticketWaitSigningTruncated",
       "params": [{"name": "w", "type": "BV64"}],
       "returns": "BV64",
       "body": "BIN(boSub,V(w:BV64),L(4294967296))"},
      {"name": "ticketWaitLaw",
       "params": [{"name": "w", "type": "BV64"}],
       "returns": "BV64",
       "body": "V(w:BV64)"}],
    "pre": ["BIN(boAnd,BIN(boGe,V(w:BV64),L(4294967296)),BIN(boLe,V(w:BV64),L(4294967297)))"],
    "post": ["BIN(boEq,CALL(ticketWaitSigningTruncated,[V(w:BV64)]),CALL(ticketWaitLaw,[V(w:BV64)]))"]}

proc v2TicketControlClaim(): JsonNode =
  ## Known-good control in the same claim-IR path: the control signing
  ## function is the identity, so the claim holds (UNSAT, clProved).
  %*{
    "version": 2,
    "targets": [v2TicketTarget, v2TicketOtherTarget],
    "functions": [
      {"name": "ticketWaitSigningControl",
       "params": [{"name": "w", "type": "BV64"}],
       "returns": "BV64",
       "body": "V(w:BV64)"}],
    "pre": ["BIN(boAnd,BIN(boGe,V(w:BV64),L(4294967296)),BIN(boLe,V(w:BV64),L(4294967297)))"],
    "post": ["BIN(boEq,CALL(ticketWaitSigningControl,[V(w:BV64)]),V(w:BV64))"]}

proc v2RelationalWitnessClaim(): JsonNode =
  ## Ticket-shaped relational claim over request key, ticket bytes and
  ## admission state: an admitted request is claimed to be covered by the
  ## signature. With no precondition the claim is DISPROVED with a witness
  ## (admissionState=1 and requestKey != ticketBytes).
  %*{
    "version": 2,
    "targets": [v2TicketTarget, v2TicketOtherTarget],
    "functions": [
      {"name": "signatureCovers",
       "params": [{"name": "requestKey", "type": "BV64"},
                  {"name": "ticketBytes", "type": "BV64"}],
       "returns": "BOOL",
       "body": "BIN(boEq,V(requestKey:BV64),V(ticketBytes:BV64))"}],
    "post": ["BIN(boOr,UN(uoNot,BIN(boEq,V(admissionState:BV64),L(1))),CALL(signatureCovers,[V(requestKey:BV64),V(ticketBytes:BV64)]))"]}

proc v2RelationalPreconditionClaim(): JsonNode =
  ## Same relational claim with the precondition requestKey == ticketBytes:
  ## the precondition rules the violation out (UNSAT, clProved).
  %*{
    "version": 2,
    "targets": [v2TicketTarget, v2TicketOtherTarget],
    "functions": [
      {"name": "signatureCovers",
       "params": [{"name": "requestKey", "type": "BV64"},
                  {"name": "ticketBytes", "type": "BV64"}],
       "returns": "BOOL",
       "body": "BIN(boEq,V(requestKey:BV64),V(ticketBytes:BV64))"}],
    "pre": ["BIN(boEq,V(requestKey:BV64),V(ticketBytes:BV64))"],
    "post": ["BIN(boOr,UN(uoNot,BIN(boEq,V(admissionState:BV64),L(1))),CALL(signatureCovers,[V(requestKey:BV64),V(ticketBytes:BV64)]))"]}

proc v2RustClaim(): JsonNode =
  ## Rust claim fixture through the same language-neutral schema and path:
  ## targets are opaque labels, functions are non-recursive BV64/BOOL
  ## definitions, and the verdict/certificate identity comes from the same
  ## deriveClaim + v2Projection path (no language-specific core branch).
  %*{
    "version": 2,
    "targets": ["serde_json::de::parse_u32", "serde_json::ser::format_u32"],
    "functions": [
      {"name": "rustTruncU32",
       "params": [{"name": "w", "type": "BV64"}],
       "returns": "BV64",
       "body": "BIN(boAnd,V(w:BV64),L(4294967295))"}],
    "pre": ["BIN(boGe,V(w:BV64),L(4294967296))"],
    "post": ["BIN(boEq,CALL(rustTruncU32,[V(w:BV64)]),V(w:BV64))"]}

suite "structured claim IR v2 (axiom-claim-ir-v2) reason codes":
  test "multi-target and relational schemas are admitted without an INCAPABLE seed":
    let intake = intakeClaimV2($(v2TicketWidthClaim()), "admit")
    check intake.propositions.len == 1
    check intake.propositions[0].logic == "axiom-claim-ir-v2"
    check intake.incapableSeeds.len == 0
    check intake.claimOutputs.len == 1
    check intake.claimOutputs[0]{"id"}.getStr("") == "prop-1"
    check intake.claimOutputs[0]{"schemaVersion"}.getStr("") == "claim-output-v1"
    let targets = intake.claimOutputs[0]{"targets"}
    check targets.kind == JArray and targets.len == 2
    check targets[0].getStr("") == v2TicketTarget
    check targets[1].getStr("") == v2TicketOtherTarget

  test "unsupported syntax classes map to specific reason codes":
    let base = %*{"version": 2, "targets": [v2TicketTarget],
      "post": ["BIN(boEq,V(w:BV64),L(5))"]}
    var badVersion = base.copy()
    badVersion["version"] = %3
    check intakeClaimV2($badVersion, "v3").incapableSeeds ==
      @[("prop-1", pcrUnsupportedClaimVersion)]
    var mismatch = base.copy()
    mismatch["targets"] = %["other::symbol"]
    check intakeClaimV2($mismatch, "mismatch").incapableSeeds ==
      @[("prop-1", pcrUnsupportedTargetMismatch)]
    var badSort = base.copy()
    badSort["functions"] = %*[
      {"name": "f", "params": [{"name": "x", "type": "STRING"}],
       "returns": "BV64", "body": "V(x:BV64)"}]
    check intakeClaimV2($badSort, "badsort").incapableSeeds ==
      @[("prop-1", pcrUnsupportedClaimSort)]
    var unknownFn = base.copy()
    unknownFn["post"] = %["BIN(boEq,CALL(notDefined,[V(w:BV64)]),V(w:BV64))"]
    check intakeClaimV2($unknownFn, "unknownfn").incapableSeeds ==
      @[("prop-1", pcrUnsupportedClaimFunction)]
    var recursive = base.copy()
    recursive["functions"] = %*[
      {"name": "rec", "params": [{"name": "x", "type": "BV64"}],
       "returns": "BV64", "body": "CALL(rec,[V(x:BV64)])"}]
    check intakeClaimV2($recursive, "recursive").incapableSeeds ==
      @[("prop-1", pcrUnsupportedClaimFunction)]
    var shift = base.copy()
    shift["post"] = %["BIN(boEq,BIN(boShl,V(w:BV64),L(1)),V(w:BV64))"]
    check intakeClaimV2($shift, "shift").incapableSeeds ==
      @[("prop-1", pcrUnsupportedClaimOperator)]
    var quantifier = base.copy()
    quantifier["post"] = %["(forall ((w BV64)) true)"]
    check intakeClaimV2($quantifier, "quantifier").incapableSeeds ==
      @[("prop-1", pcrUnsupportedQuantifier)]
    var nonBool = base.copy()
    nonBool["post"] = %["V(w:BV64)"]
    check intakeClaimV2($nonBool, "nonbool").incapableSeeds ==
      @[("prop-1", pcrClaimNotBoolean)]
    var nonCanonical = base.copy()
    nonCanonical["post"] = %["BIN(boEq, V(w:BV64), L(5))"]
    check intakeClaimV2($nonCanonical, "noncanonical").incapableSeeds ==
      @[("prop-1", pcrNoncanonicalClaimIr)]
    var typeMismatch = base.copy()
    typeMismatch["post"] = %["BIN(boAdd,V(w:BV64),V(b:BOOL))"]
    check intakeClaimV2($typeMismatch, "typemismatch").incapableSeeds ==
      @[("prop-1", pcrClaimTypeMismatch)]
    var badFixture = base.copy()
    badFixture["fixture"] = %*{"w": true}
    check intakeClaimV2($badFixture, "badfixture").incapableSeeds ==
      @[("prop-1", pcrClaimTypeMismatch)]
    let badJson = intakeClaimV2("{", "badjson")
    check badJson.incapableSeeds == @[("prop-1", pcrMalformedClaimIr)]
    check incapableDetail(badJson, "prop-1").contains(
      "docs/spec/byo_agent_proposition_contract.md#14.2")
    check intakeClaimV2($base & " trailing", "trailing").incapableSeeds ==
      @[("prop-1", pcrMalformedClaimIr)]
    var missingPost = base.copy()
    missingPost.delete("post")
    check intakeClaimV2($missingPost, "missingpost").incapableSeeds ==
      @[("prop-1", pcrMalformedClaimIr)]
    var emptyPost = base.copy()
    emptyPost["post"] = %[]
    check intakeClaimV2($emptyPost, "emptypost").incapableSeeds ==
      @[("prop-1", pcrMalformedClaimIr)]
    var extraKey = base.copy()
    extraKey["extra"] = %true
    check intakeClaimV2($extraKey, "extrakey").incapableSeeds ==
      @[("prop-1", pcrMalformedClaimIr)]
    var wrongReturn = base.copy()
    wrongReturn["functions"] = %*[
      {"name": "f", "params": [{"name": "x", "type": "BV64"}],
       "returns": "BOOL", "body": "V(x:BV64)"}]
    check intakeClaimV2($wrongReturn, "wrongreturn").incapableSeeds ==
      @[("prop-1", pcrClaimTypeMismatch)]

suite "structured claim IR v2 evaluation (solver-backed)":
  test "ticket-shaped width claim is DISPROVED with a machine-checkable model":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let intake = intakeClaimV2($(v2TicketWidthClaim()), "width_defect")
      check intake.incapableSeeds.len == 0
      check intake.claimOutputs.len == 1
      let outNode = intake.claimOutputs[0]
      check outNode{"claimOutcome"}.getStr("") == "clDisproved"
      check outNode{"solverStatus"}.getStr("") == "sat"
      check outNode{"claimReason"}.getStr("") == ""
      check outNode{"modelComplete"}.getBool(false) == true
      check outNode{"claimId"}.getStr("").isLowerHexLen(64)
      check outNode{"specDigest"}.getStr("").isLowerHexLen(64)
      check outNode{"subjectCommit"}.getStr("") == fixtureCommitClaim
      check outNode{"subjectRepository"}.getStr("") == fixtureRepositoryClaim
      let adoption = outNode{"adoptionProvenance"}
      check adoption{"adopted"}.getBool(true) == false
      check adoption{"kind"}.getStr("") == "claim-form-agent-proposition"
      check adoption{"agentId"}.getStr("") == "test-agent"
      let model = outNode{"model"}
      check model.kind == JArray and model.len == 1
      check model[0]{"name"}.getStr("") == "w"
      check model[0]{"sort"}.getStr("") == "(_ BitVec 64)"
      check model[0]{"value"}.getStr("") in [
        "#x0000000100000000", "#x0000000100000001"]
      check outNode{"claimCertificate"}{"schemaVersion"}.getStr("") == "2"
      check outNode{"claimCertificate"}{"outcome"}.getStr("") == "clDisproved"
      check outNode{"claimCertificate"}{"claimId"}.getStr("") ==
        outNode{"claimId"}.getStr("")
      let witness = outNode{"replayWitness"}
      check witness.kind == JObject
      check witness{"schemaVersion"}.getStr("") == "axiom.claim-replay-witness.v1"
      check witness{"claimId"}.getStr("") == outNode{"claimId"}.getStr("")
      check witness{"specDigest"}.getStr("") == outNode{"specDigest"}.getStr("")
      check witness{"subjectRepository"}.getStr("") == fixtureRepositoryClaim
      check witness{"subjectCommit"}.getStr("") == fixtureCommitClaim
      check witness{"claimOutcome"}.getStr("") == "clDisproved"
      check witness{"solverStatus"}.getStr("") == "sat"
      check witness{"modelComplete"}.getBool(false) == true
      check witness{"modelDigest"}.getStr("").startsWith("sha256:")
      check witness{"modelDigest"}.getStr("").len == 71
      check witness{"observed"}.getBool(true) == false
      check witness{"replayResult"}.getStr("") == "unavailable"
      check witness{"unsupportedReason"}.getStr("") == "no-adapter"
      check witness{"witnessDigest"}.getStr("") == ""
      check witness{"witnessPayload"}.kind == JArray and
        witness{"witnessPayload"}.len == 0

  test "known-good control and seeded negative control behave correctly in one document":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let stateDir = freshStateDir("claim_v2_controls")
      createDir(stateDir)
      defer: removeDir(stateDir)
      let propsPath = stateDir / "props.json"
      var raw = validPropositionsJson(claimForm = true, target = v2TicketTarget)
      raw["propositions"][0]["logic"] = %"axiom-claim-ir-v2"
      raw["propositions"][0]["expression"] = %($(v2TicketWidthClaim()))
      var control = raw["propositions"][0].copy()
      control["id"] = %"prop-control"
      control["expression"] = %($(v2TicketControlClaim()))
      raw["propositions"].add(control)
      writeFile(propsPath, pretty(raw))
      let res = ingestPropositionsFile(propsPath, fixtureSpecDir, stateDir)
      check res.ok
      let intake = res.get
      check intake.incapableSeeds.len == 0
      check intake.claimOutputs.len == 2
      var defectOut, controlOut: JsonNode
      for co in intake.claimOutputs:
        if co{"id"}.getStr("") == "prop-1": defectOut = co
        elif co{"id"}.getStr("") == "prop-control": controlOut = co
      check not defectOut.isNil and not controlOut.isNil
      check defectOut{"claimOutcome"}.getStr("") == "clDisproved"
      check defectOut{"modelComplete"}.getBool(false) == true
      check controlOut{"claimOutcome"}.getStr("") == "clProved"
      check controlOut{"solverStatus"}.getStr("") == "unsat"
      check controlOut{"modelComplete"}.getBool(true) == false
      check defectOut{"claimId"}.getStr("") != controlOut{"claimId"}.getStr("")
      check defectOut{"replayWitness"}{"unsupportedReason"}.getStr("") == "no-adapter"
      check not controlOut.hasKey("replayWitness")

  test "relational claim yields a witness, and a proved precondition rules it out":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let witness = intakeClaimV2($(v2RelationalWitnessClaim()), "rel_witness")
      check witness.incapableSeeds.len == 0
      check witness.claimOutputs.len == 1
      let w = witness.claimOutputs[0]
      check w{"claimOutcome"}.getStr("") == "clDisproved"
      check w{"modelComplete"}.getBool(false) == true
      check w{"model"}.len == 3
      check w{"replayWitness"}{"unsupportedReason"}.getStr("") == "no-adapter"
      var names: seq[string] = @[]
      for b in w{"model"}.items:
        names.add(b{"name"}.getStr(""))
      check names == @["admissionState", "requestKey", "ticketBytes"]
      let proved = intakeClaimV2($(v2RelationalPreconditionClaim()), "rel_proved")
      check proved.incapableSeeds.len == 0
      check proved.claimOutputs.len == 1
      let p = proved.claimOutputs[0]
      check p{"claimOutcome"}.getStr("") == "clProved"
      check p{"solverStatus"}.getStr("") == "unsat"
      check p{"modelComplete"}.getBool(true) == false
      check not p.hasKey("replayWitness")

  test "claim output is deterministic across clean reruns":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let first = intakeClaimV2($(v2TicketWidthClaim()), "det_a")
      let second = intakeClaimV2($(v2TicketWidthClaim()), "det_b")
      check first.claimOutputs.len == 1 and second.claimOutputs.len == 1
      check first.claimOutputs[0] == second.claimOutputs[0]
      check first.claimOutputs[0]{"claimId"}.getStr("") ==
        second.claimOutputs[0]{"claimId"}.getStr("")
      check first.claimOutputs[0]{"specDigest"}.getStr("") ==
        second.claimOutputs[0]{"specDigest"}.getStr("")
      check first.claimOutputs[0]{"smtScriptDigest"}.getStr("") ==
        second.claimOutputs[0]{"smtScriptDigest"}.getStr("")
      check first.claimOutputs[0]{"replayWitness"} ==
        second.claimOutputs[0]{"replayWitness"}
      check first.claimOutputs[0]{"replayWitness"}{"modelDigest"}.getStr("") ==
        second.claimOutputs[0]{"replayWitness"}{"modelDigest"}.getStr("")
      # fixture instantiation is part of the spec digest and restricts the domain
      let script = first.claimOutputs[0]{"smtScript"}.getStr("")
      check script.contains("(set-logic QF_BV)")
      check script.contains("(declare-fun w () (_ BitVec 64))")
      check script.contains("(define-fun ticketWaitSigningTruncated")
      check script.contains("(assert (not ")

  test "Rust claim fixture reaches the same schema, verdict and certificate path":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let intake = intakeClaimV2($(v2RustClaim()), "rust_fixture",
        target = "serde_json::de::parse_u32")
      check intake.incapableSeeds.len == 0
      check intake.claimOutputs.len == 1
      let outNode = intake.claimOutputs[0]
      check outNode{"logic"}.getStr("") == "axiom-claim-ir-v2"
      check outNode{"claimOutcome"}.getStr("") == "clDisproved"
      check outNode{"modelComplete"}.getBool(false) == true
      check outNode{"claimId"}.getStr("").isLowerHexLen(64)
      check outNode{"claimCertificate"}.kind == JObject
      check outNode{"claimCertificate"}{"outcome"}.getStr("") == "clDisproved"
      check outNode{"claimCertificate"}{"schemaVersion"}.getStr("") == "2"
      check outNode{"replayWitness"}{"unsupportedReason"}.getStr("") == "no-adapter"
      let targets = outNode{"targets"}
      check targets.len == 2
      check targets[0].getStr("") == "serde_json::de::parse_u32"
      check targets[1].getStr("") == "serde_json::ser::format_u32"

# ---------------------------------------------------------------------------
# Suite 6 - committed ticket claim artifacts (#1163)
# ---------------------------------------------------------------------------

const committedTicketWaitProposalsRel =
  "config/proposals/nim_libp2p_ticket_wait_583f2c2e.proposals.json"
const committedTicketServiceProposalsRel =
  "config/proposals/nim_libp2p_ticket_service_binding_583f2c2e.proposals.json"
const committedTicketSubjectRepository = "Archright/nim-libp2p"
const committedTicketSubjectCommit =
  "583f2c2e0bb005a82af40eed73d1dbb6ea798227"

proc committedTicketProposals(relPath: string): JsonNode {.raises: [CatchableError].} =
  parseJson(readFile(repoRootConst() / relPath))

suite "committed ticket claim artifacts (#1163)":
  test "committed lane-form ticket-wait proposals document is admitted with the overlay":
    let raw = committedTicketProposals(committedTicketWaitProposalsRel)
    let docRes = parsePropositionsSchema(raw)
    check docRes.ok
    check docRes.value.subjectRepository == committedTicketSubjectRepository
    check docRes.value.subjectCommit == committedTicketSubjectCommit
    check docRes.value.propositions.len == 1
    check docRes.value.propositions[0].id == "tw-1"
    check docRes.value.propositions[0].form == pfLane
    check docRes.value.propositions[0].specId == "SPEC-LIBP2P-TICKET-WAIT"
    check docRes.value.propositions[0].target ==
      "libp2p/protocols/kademlia/protobuf.nim::toBytes"
    let stateDir = freshStateDir("committed_ticket_wait")
    let res = ingestPropositionsFile(repoRootConst() / committedTicketWaitProposalsRel,
      specDir = repoRootConst() / "config" / "spec", stateDirOverride = stateDir)
    removeDir(stateDir)
    check res.isOk
    let intake = res.get
    check intake.incapableSeeds.len == 0
    check intake.overlaySpecRelPaths == @["nim_libp2p_ticket_wait_truncation.json"]
    check intake.claimOutputs.len == 0

  test "committed service-binding claim document is admitted as three v2 claims":
    let raw = committedTicketProposals(committedTicketServiceProposalsRel)
    let docRes = parsePropositionsSchema(raw)
    check docRes.ok
    check docRes.value.subjectRepository == committedTicketSubjectRepository
    check docRes.value.subjectCommit == committedTicketSubjectCommit
    check docRes.value.propositions.len == 3
    for p in docRes.value.propositions:
      check p.form == pfClaim
      check p.logic == "axiom-claim-ir-v2"
      check p.target ==
        "libp2p/protocols/service_discovery/registrar.nim::isValidTicket"
    check docRes.value.propositions[0].id == "sb-defect"
    check docRes.value.propositions[1].id == "sb-unreachable"
    check docRes.value.propositions[2].id == "sb-bound-control"

  test "service-binding defect is DISPROVED with a model and controls are PROVED":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let stateDir = freshStateDir("committed_ticket_service")
      defer: removeDir(stateDir)
      let res = ingestPropositionsFile(
        repoRootConst() / committedTicketServiceProposalsRel,
        specDir = repoRootConst() / "config" / "spec", stateDirOverride = stateDir)
      check res.isOk
      let intake = res.get
      check intake.incapableSeeds.len == 0
      check intake.claimOutputs.len == 3
      var defect, unreachable, control: JsonNode
      for co in intake.claimOutputs:
        let coId = co{"id"}.getStr("")
        if coId == "sb-defect":
          defect = co
        elif coId == "sb-unreachable":
          unreachable = co
        elif coId == "sb-bound-control":
          control = co
      check not defect.isNil and not unreachable.isNil and not control.isNil
      check defect{"claimOutcome"}.getStr("") == "clDisproved"
      check defect{"solverStatus"}.getStr("") == "sat"
      check defect{"modelComplete"}.getBool(false) == true
      check defect{"subjectRepository"}.getStr("") == committedTicketSubjectRepository
      check defect{"subjectCommit"}.getStr("") == committedTicketSubjectCommit
      check defect{"claimId"}.getStr("").isLowerHexLen(64)
      check defect{"specDigest"}.getStr("").isLowerHexLen(64)
      check defect{"adoptionProvenance"}{"adopted"}.getBool(true) == false
      var requestService = ""
      var ticketService = ""
      for b in defect{"model"}.items:
        if b{"name"}.getStr("") == "requestService":
          requestService = b{"value"}.getStr("")
        elif b{"name"}.getStr("") == "ticketService":
          ticketService = b{"value"}.getStr("")
      check requestService.len > 0 and ticketService.len > 0
      check requestService != ticketService
      check defect{"replayWitness"}{"observed"}.getBool(true) == false
      check defect{"replayWitness"}{"replayResult"}.getStr("") == "unavailable"
      check defect{"replayWitness"}{"unsupportedReason"}.getStr("") == "no-adapter"
      check defect{"claimCertificate"}{"outcome"}.getStr("") == "clDisproved"
      for entry in [unreachable, control]:
        check entry{"claimOutcome"}.getStr("") == "clProved"
        check entry{"solverStatus"}.getStr("") == "unsat"
        check entry{"modelComplete"}.getBool(true) == false
        check not entry.hasKey("replayWitness")
        check entry{"claimId"}.getStr("").isLowerHexLen(64)
      check defect{"claimId"}.getStr("") != unreachable{"claimId"}.getStr("")
      check unreachable{"claimId"}.getStr("") != control{"claimId"}.getStr("")

  test "service-binding claim outputs are byte-identical across clean reruns":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let stateA = freshStateDir("committed_ticket_service_a")
      let stateB = freshStateDir("committed_ticket_service_b")
      defer:
        removeDir(stateA)
        removeDir(stateB)
      let first = ingestPropositionsFile(
        repoRootConst() / committedTicketServiceProposalsRel,
        specDir = repoRootConst() / "config" / "spec", stateDirOverride = stateA)
      let second = ingestPropositionsFile(
        repoRootConst() / committedTicketServiceProposalsRel,
        specDir = repoRootConst() / "config" / "spec", stateDirOverride = stateB)
      check first.isOk and second.isOk
      check first.get.claimOutputs == second.get.claimOutputs

# ---------------------------------------------------------------------------
# Suite 7 - ax prove --subject/--spec/--witness surface (#1163)
# ---------------------------------------------------------------------------

suite "ax prove --subject/--spec/--witness surface (#1163)":
  test "parser surface accepts --subject --spec --witness and reports them in help":
    let res = parseAxProveFlags(@[
      "--subject", "Archright/nim-libp2p@583f2c2e0bb005a82af40eed73d1dbb6ea798227",
      "--spec", "config/proposals/nim_libp2p_ticket_wait_583f2c2e.proposals.json",
      "--witness"])
    check res.ok
    check res.value.subject ==
      "Archright/nim-libp2p@583f2c2e0bb005a82af40eed73d1dbb6ea798227"
    check res.value.spec ==
      "config/proposals/nim_libp2p_ticket_wait_583f2c2e.proposals.json"
    check res.value.witness == true
    check res.value.proposals == ""
    check parseAxProveFlags(@["--subject"]).err == "missing value: --subject"
    check parseAxProveFlags(@["--spec"]).err == "missing value: --spec"
    let help = axProveFlagsHelp()
    check help.contains("--subject")
    check help.contains("--spec")
    check help.contains("--witness")

  test "subjectPinProblem validates <owner/repo>@<40-hex commit>":
    check subjectPinProblem(
      "Archright/nim-libp2p@583f2c2e0bb005a82af40eed73d1dbb6ea798227") == ""
    check subjectPinProblem("") != ""
    check subjectPinProblem("Archright/nim-libp2p") != ""
    check subjectPinProblem("Archright/nim-libp2p@deadbeef") != ""
    check subjectPinProblem("no-slash@583f2c2e0bb005a82af40eed73d1dbb6ea798227") != ""
    check subjectPinProblem("a/b/c@583f2c2e0bb005a82af40eed73d1dbb6ea798227") != ""
    check subjectPinRepository(
      "Archright/nim-libp2p@583f2c2e0bb005a82af40eed73d1dbb6ea798227") ==
      "Archright/nim-libp2p"
    check subjectPinCommit(
      "Archright/nim-libp2p@583F2C2E0BB005A82AF40EED73D1DBB6EA798227") ==
      "583f2c2e0bb005a82af40eed73d1dbb6ea798227"

  test "witnessRequirementProblem requires complete claim witness records and no prove capsule flag":
    check witnessRequirementProblem(false, @[], 1) == ""
    let defect = %*{"id": "sb-defect", "claimId": "abc",
      "claimOutcome": "clDisproved",
      "replayWitness": {"claimId": "abc", "modelComplete": true,
        "modelDigest": "sha256:deadbeef", "unsupportedReason": "no-adapter"}}
    check witnessRequirementProblem(true, @[defect], 0) == ""
    let missing = %*{"id": "sb-defect", "claimId": "abc",
      "claimOutcome": "clDisproved"}
    check witnessRequirementProblem(true, @[missing], 0).contains(
      "without a complete replayWitness record")
    let badDigest = %*{"id": "sb-defect", "claimId": "abc",
      "claimOutcome": "clDisproved",
      "replayWitness": {"claimId": "abc", "modelComplete": true,
        "modelDigest": ""}}
    check witnessRequirementProblem(true, @[badDigest], 0) != ""
    # Lane-form overlays no longer require a prove capsule flag: the replay
    # witness material is persisted by the run and exported separately with
    # `ax cert capsule-export` (ADR-0125 D1).
    check witnessRequirementProblem(true, @[], 1) == ""
    check parseAxProveFlags(@["--capsule-out", "/tmp/x"]).isErr

suite "claim-only intake classification":
  test "all-claim propositions document is claim-only; lane-form and mixed are not":
    let stateDir = freshStateDir("claim_only_flag")
    createDir(stateDir)
    defer: removeDir(stateDir)
    var raw = validPropositionsJson(claimForm = true)
    raw["propositions"][0]["logic"] = %"axiom-claim-ir-v2"
    raw["propositions"][0]["expression"] = %"""(claim-v2-expr)"""
    let propsPath = stateDir / "props.json"
    writeFile(propsPath, pretty(raw))
    # Malformed v2 expression still parses as a claim-form proposition: the
    # document is claim-only (zero lane units; INCAPABLE seed only).
    let res = ingestPropositionsFile(propsPath, fixtureSpecDir, stateDir)
    check res.isOk
    check res.get.propositions.len == 1
    check res.get.propositions[0].form == pfClaim
    check isClaimOnlyIntake(res.get)
    check res.get.claimOutputs.len == 0
    # A lane-form document is not claim-only.
    var laneRaw = validPropositionsJson(claimForm = false)
    writeFile(propsPath, pretty(laneRaw))
    let laneRes = ingestPropositionsFile(propsPath, fixtureSpecDir, stateDir)
    check laneRes.isOk
    check not isClaimOnlyIntake(laneRes.get)
    # A malformed claim-only document (v1 claim logic) is still claim-only.
    laneRaw["propositions"][0]["logic"] = %"axiom-claim-ir-v1"
    laneRaw["propositions"][0]["expression"] = %"(expr)"
    laneRaw["propositions"][0].delete("specId")
    writeFile(propsPath, pretty(laneRaw))
    let v1Res = ingestPropositionsFile(propsPath, fixtureSpecDir, stateDir)
    check v1Res.isOk
    check v1Res.get.propositions[0].form == pfClaim
    check isClaimOnlyIntake(v1Res.get)
    check v1Res.get.claimOutputs.len == 0
    # Empty-intake default is not claim-only.
    check not isClaimOnlyIntake(PropositionIntake())

# ---------------------------------------------------------------------------
# Suite 8 - claim-v2 source-grounded replay binding (#1783)
# ---------------------------------------------------------------------------

const replayPortTruncatingSource =
  "type Peer* = object\n" &
  "  id*: int64\n" &
  "  port*: int64\n" &
  "\n" &
  "proc encodePort*(peer: Peer): seq[byte] =\n" &
  "  let p16 = peer.port.uint16\n" &
  "  result = @[byte(p16), byte(p16 shr 8), byte(p16 shr 16), byte(p16 shr 24),\n" &
  "             byte(p16 shr 32), byte(p16 shr 40), byte(p16 shr 48), byte(p16 shr 56)]\n"

# Same narrowing obligation, but every byte lane is inside the certified
# extraction surface (no shr): the replay-bound body extracts loss-free and the
# Nim/Lean differential can agree. Widening the narrowing cast to uint32 keeps
# the high word in lane 2, so the fixed control still disagrees.
const replayPortCertifiedSource =
  "type Peer* = object\n" &
  "  id*: int64\n" &
  "  port*: int64\n" &
  "\n" &
  "proc encodePort*(peer: Peer): seq[byte] =\n" &
  "  let p16 = peer.port.uint16\n" &
  "  result = @[byte(p16), byte(uint64(p16) div 256'u64), byte(uint64(p16) div 65536'u64),\n" &
  "             byte(uint64(p16) div 16777216'u64), byte(uint64(p16) div 4294967296'u64)]\n"

# A lossy two-byte encoding: widening the narrowing cast alone still collides
# for the boundary witness (the function has no byte lane for the high word).
# Used as the fail-closed negative control for automatic sensitivity.
const replayPortLossySource =
  "type Peer* = object\n" &
  "  id*: int64\n" &
  "  port*: int64\n" &
  "\n" &
  "proc encodePort*(peer: Peer): seq[byte] =\n" &
  "  let p16 = peer.port.uint16\n" &
  "  result = @[]\n" &
  "  result.add(byte(p16 and 0xff'u16))\n" &
  "  result.add(byte((p16 shr 8) and 0xff'u16))\n"

const replayPortFixedSource =
  "type Peer* = object\n" &
  "  id*: int64\n" &
  "  port*: int64\n" &
  "\n" &
  "proc encodePort*(peer: Peer): seq[byte] =\n" &
  "  let p16 = peer.port.uint16\n" &
  "  let hi = (peer.port shr 16) and 0xff'i64\n" &
  "  result = @[]\n" &
  "  result.add(byte(p16 and 0xff'u16))\n" &
  "  result.add(byte((p16 shr 8) and 0xff'u16))\n" &
  "  if hi != 0:\n" &
  "    result.add(byte(hi))\n"

proc writeReplaySubjectRepo(dirName, source: string): string {.
    raises: [CatchableError].} =
  let root = getTempDir() / dirName
  if dirExists(root):
    removeDir(root)
  createDir(root)
  writeFile(root / "port_mod.nim", source)
  discard execCmdEx("git -C \"" & root & "\" init -q",
    options = {poStdErrToStdOut, poUsePath})
  discard execCmdEx("git -C \"" & root & "\" add -A",
    options = {poStdErrToStdOut, poUsePath})
  discard execCmdEx("git -C \"" & root & "\" -c user.name=ax " &
    "-c user.email=ax@test commit -q -m init",
    options = {poStdErrToStdOut, poUsePath})
  root

proc replayBindingNode(file = "port_mod.nim"; fn = "encodePort";
    field = "port"; width = 16; normativeClause = true;
    requiresPreservation = false;
    normativeProvenance = "synthetic spec: port is uint16";
    adoptedOverlayPresent = true;
    adoptedOverlayProvenance = "synthetic overlay port injectivity law"): JsonNode =
  %*{
    "file": file,
    "func": fn,
    "field": field,
    "grounding": {
      "normativeClause": normativeClause,
      "normativeRequiresPreservation": requiresPreservation,
      "normativeWireWidthBits": width,
      "normativeProvenance": normativeProvenance,
      "adoptedOverlayPresent": adoptedOverlayPresent,
      "adoptedOverlayProvenance": adoptedOverlayProvenance
    }
  }

proc v2ReplayClaim(replay: JsonNode): JsonNode =
  result = v2TicketWidthClaim()
  result["replay"] = replay

proc replaySubjectCommit(projectRoot: string): string {.raises: [OSError, IOError].} =
  let (output, code) = execCmdEx("git -C \"" & projectRoot &
    "\" rev-parse HEAD", options = {poStdErrToStdOut, poUsePath})
  doAssert code == 0
  output.strip()

proc intakeClaimV2Replay(expression, caseName, projectRoot: string;
    target: string = v2TicketTarget; bindCommit: bool = true):
    PropositionIntake {.raises: [CatchableError, OSError, IOError].} =
  let stateDir = freshStateDir("claim_v2_replay_" & caseName)
  removeDir(stateDir)
  createDir(stateDir)
  let propsPath = stateDir / "props.json"
  var raw = validPropositionsJson(claimForm = true, target = target)
  if projectRoot.len > 0 and bindCommit:
    raw["subject"]["commit"] = %replaySubjectCommit(projectRoot)
  raw["propositions"][0]["logic"] = %"axiom-claim-ir-v2"
  raw["propositions"][0]["expression"] = %expression
  writeFile(propsPath, pretty(raw))
  let savedState = getEnv("AXIOM_STATE_DIR", "")
  putEnv("AXIOM_STATE_DIR", stateDir)
  try:
    let res = ingestPropositionsFile(propsPath, fixtureSpecDir, stateDir,
      projectRoot = projectRoot)
    doAssert res.isOk, res.error
    result = res.get
  finally:
    removeDir(stateDir)
    if savedState.len > 0: putEnv("AXIOM_STATE_DIR", savedState)
    else: delEnv("AXIOM_STATE_DIR")

proc witnessPayloadLines(co: JsonNode): seq[string] =
  result = @[]
  for item in co{"replayWitness"}{"witnessPayload"}.items:
    result.add(item.getStr(""))

suite "claim-v2 source-grounded replay binding (#1783)":
  test "replay binding agrees on pinned source and binds a valid disproof witness":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let root = writeReplaySubjectRepo("ax_tpi_replay_pinned",
        replayPortTruncatingSource)
      let intake = intakeClaimV2Replay(
        $(v2ReplayClaim(replayBindingNode())), "pinned", root)
      check intake.incapableSeeds.len == 0
      check intake.claimOutputs.len == 1
      let outNode = intake.claimOutputs[0]
      check outNode{"claimOutcome"}.getStr("") == "clDisproved"
      check outNode{"solverStatus"}.getStr("") == "sat"
      check outNode{"modelComplete"}.getBool(false) == true
      let rw = outNode{"replayWitness"}
      check rw{"observed"}.getBool(false) == true
      check rw{"replayResult"}.getStr("") == "agreed"
      check rw{"unsupportedReason"}.getStr("") == ""
      check rw{"witnessDigest"}.getStr("").startsWith("sha256:")
      check rw{"witnessDigest"}.getStr("").len == 71
      let lines = witnessPayloadLines(outNode)
      check lines.len > 0
      check propositionDisprovedPayloadProblem(lines) == ""
      check rw{"witnessDigest"}.getStr("") ==
        "sha256:" & sha256Hex(lines.join("\n"))
      check lines.anyIt(it == "witness.target=port_mod.nim::encodePort")
      check lines.anyIt(it == "witness.call=encodePort()")
      check lines.anyIt(it == "replay.verdict=rvAgree")
      # The extraction evidence is bound honestly: this synthetic body uses
      # shr, which is outside the certified wire surface, so the carrier and
      # the differential record the named refusal instead of agreement.
      check lines.anyIt(it == "extraction.module=port_mod.nim")
      check lines.anyIt(it == "extraction.symbol=encodePort")
      check lines.anyIt(it == "extraction.status=unsupported")
      check lines.anyIt(it == "extraction.unsupportedCode=unsupported-operator")
      check lines.anyIt(it.startsWith("extraction.differential="))
      check rw{"sensitivity"}{"checked"}.getBool(false) == true
      check rw{"sensitivity"}{"sensitive"}.getBool(false) == true
      check rw{"sensitivity"}{"pinned"}.getStr("") == "rvAgree"
      check rw{"sensitivity"}{"fixed"}.getStr("") == "rvDisagree"
      check rw{"sensitivity"}{"mutated"}.getStr("") == "rvAgree"
      check claimDisproofEstablished(outNode)
      check claimRollupVerdictOf(outNode) == "DISPROVED"
      # Solver-only (no replay binding) keeps the existing no-adapter shape.
      let solverOnly = intakeClaimV2($(v2TicketWidthClaim()),
        "rollup_solver_only")
      check solverOnly.claimOutputs.len == 1
      check solverOnly.claimOutputs[0]{"replayWitness"}{"unsupportedReason"}.
        getStr("") == "no-adapter"
      check claimRollupVerdictOf(solverOnly.claimOutputs[0]) == "DISPROVED"

  test "replay binding binds extracted-IR evidence on a certified body":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let root = writeReplaySubjectRepo("ax_tpi_replay_certified",
        replayPortCertifiedSource)
      let intake = intakeClaimV2Replay(
        $(v2ReplayClaim(replayBindingNode())), "certified", root)
      check intake.incapableSeeds.len == 0
      check intake.claimOutputs.len == 1
      let outNode = intake.claimOutputs[0]
      check outNode{"claimOutcome"}.getStr("") == "clDisproved"
      check outNode{"solverStatus"}.getStr("") == "sat"
      check outNode{"modelComplete"}.getBool(false) == true
      let rw = outNode{"replayWitness"}
      check rw{"observed"}.getBool(false) == true
      check rw{"replayResult"}.getStr("") == "agreed"
      check rw{"unsupportedReason"}.getStr("") == ""
      let lines = witnessPayloadLines(outNode)
      check lines.anyIt(it == "extraction.module=port_mod.nim")
      check lines.anyIt(it == "extraction.symbol=encodePort")
      check lines.anyIt(it == "extraction.status=extracted")
      check lines.anyIt(it.startsWith("extraction.irDigest="))
      check lines.anyIt(it == "extraction.translationLossFree=true")
      check lines.anyIt(it == "extraction.bindingUniverseComplete=true")
      let diffLines = lines.filterIt(it.startsWith("extraction.differential="))
      check diffLines.len == 1
      if diffLines.len == 1:
        # The reference worker is optional in this suite: when it is absent the
        # line records eaReferenceError explicitly instead of pretending.
        check diffLines[0] in ["extraction.differential=eaAgree",
          "extraction.differential=eaReferenceError",
          "extraction.differential=eaInternalError"]
        if diffLines[0] == "extraction.differential=eaAgree":
          let nimLines = lines.filterIt(it.startsWith("extraction.nimDigest="))
          let leanLines = lines.filterIt(it.startsWith("extraction.leanDigest="))
          check nimLines.len == 1
          check leanLines.len == 1
          if nimLines.len == 1 and leanLines.len == 1:
            check nimLines[0][len("extraction.nimDigest=") .. ^1] ==
              leanLines[0][len("extraction.leanDigest=") .. ^1]
      check claimDisproofEstablished(outNode)
      check claimRollupVerdictOf(outNode) == "DISPROVED"

  test "negative control: fixed source disagrees and stays fail-closed UNKNOWN":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let root = writeReplaySubjectRepo("ax_tpi_replay_fixed",
        replayPortFixedSource)
      let intake = intakeClaimV2Replay(
        $(v2ReplayClaim(replayBindingNode())), "fixed", root)
      check intake.incapableSeeds.len == 0
      check intake.claimOutputs.len == 1
      let outNode = intake.claimOutputs[0]
      check outNode{"claimOutcome"}.getStr("") == "clDisproved"
      check outNode{"modelComplete"}.getBool(false) == true
      let rw = outNode{"replayWitness"}
      check rw{"observed"}.getBool(true) == false
      check rw{"replayResult"}.getStr("") == "unavailable"
      check rw{"unsupportedReason"}.getStr("") == "subject-unavailable"
      check rw{"unsupportedReason"}.getStr("") != "no-adapter"
      check rw{"witnessDigest"}.getStr("") == ""
      check rw{"witnessPayload"}.len == 0
      check claimRollupVerdictOf(outNode) == "UNKNOWN"
      check not claimDisproofEstablished(outNode)
      var observedTamper = outNode.copy()
      observedTamper["replayWitness"]["observed"] = %true
      check claimRollupVerdictOf(observedTamper) == "UNKNOWN"
      check not claimDisproofEstablished(observedTamper)

  test "negative control: fixed control still agrees fails closed UNKNOWN":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let root = writeReplaySubjectRepo("ax_tpi_replay_lossy",
        replayPortLossySource)
      let intake = intakeClaimV2Replay(
        $(v2ReplayClaim(replayBindingNode(width = 16))), "lossy", root)
      check intake.incapableSeeds.len == 0
      check intake.claimOutputs.len == 1
      let outNode = intake.claimOutputs[0]
      check outNode{"claimOutcome"}.getStr("") == "clDisproved"
      check outNode{"modelComplete"}.getBool(false) == true
      let rw = outNode{"replayWitness"}
      check rw{"observed"}.getBool(true) == false
      check rw{"replayResult"}.getStr("") == "unavailable"
      check rw{"unsupportedReason"}.getStr("") == "unsupported-type"
      check rw{"unsupportedReason"}.getStr("") != "no-adapter"
      check rw{"sensitivity"}{"checked"}.getBool(false) == true
      check rw{"sensitivity"}{"sensitive"}.getBool(true) == false
      check rw{"sensitivity"}{"pinned"}.getStr("") == "rvAgree"
      check rw{"sensitivity"}{"fixed"}.getStr("") == "rvAgree"
      check rw{"sensitivity"}{"mutated"}.getStr("") == "rvAgree"
      check rw{"witnessDigest"}.getStr("") == ""
      check rw{"witnessPayload"}.len == 0
      check claimRollupVerdictOf(outNode) == "UNKNOWN"
      check not claimDisproofEstablished(outNode)

  test "missing project, module, function, or grounding fails closed with tokens":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let root = writeReplaySubjectRepo("ax_tpi_replay_tokens",
        replayPortTruncatingSource)
      let noProject = intakeClaimV2Replay(
        $(v2ReplayClaim(replayBindingNode())), "no_project", "")
      check noProject.claimOutputs.len == 1
      check noProject.claimOutputs[0]{"replayWitness"}{"observed"}.
        getBool(true) == false
      check noProject.claimOutputs[0]{"replayWitness"}{"unsupportedReason"}.
        getStr("") == "fixture-missing"
      check claimRollupVerdictOf(noProject.claimOutputs[0]) == "UNKNOWN"
      let noModule = intakeClaimV2Replay(
        $(v2ReplayClaim(replayBindingNode(file = "missing_mod.nim"))),
        "no_module", root)
      check noModule.claimOutputs.len == 1
      check noModule.claimOutputs[0]{"replayWitness"}{"unsupportedReason"}.
        getStr("") == "subject-unavailable"
      check claimRollupVerdictOf(noModule.claimOutputs[0]) == "UNKNOWN"
      let noFunc = intakeClaimV2Replay(
        $(v2ReplayClaim(replayBindingNode(fn = "noSuchFunc"))),
        "no_func", root)
      check noFunc.claimOutputs.len == 1
      check noFunc.claimOutputs[0]{"replayWitness"}{"unsupportedReason"}.
        getStr("") == "unsupported-call-shape"
      check claimRollupVerdictOf(noFunc.claimOutputs[0]) == "UNKNOWN"
      let badGrounding = intakeClaimV2Replay(
        $(v2ReplayClaim(replayBindingNode(normativeProvenance = ""))),
        "bad_grounding", root)
      check badGrounding.claimOutputs.len == 1
      check badGrounding.claimOutputs[0]{"replayWitness"}{"unsupportedReason"}.
        getStr("") == "unsupported-type"
      check claimRollupVerdictOf(badGrounding.claimOutputs[0]) == "UNKNOWN"
      check not claimDisproofEstablished(noProject.claimOutputs[0])
      check not claimDisproofEstablished(noModule.claimOutputs[0])
      check not claimDisproofEstablished(noFunc.claimOutputs[0])
      check not claimDisproofEstablished(badGrounding.claimOutputs[0])

  test "malformed replay binding shapes are rejected as MALFORMED_CLAIM_IR":
    var badNotObject = v2TicketWidthClaim()
    badNotObject["replay"] = %"port_mod.nim"
    var badExtraKey = v2ReplayClaim(replayBindingNode())
    badExtraKey["replay"]["extra"] = %true
    var badMissingField = v2ReplayClaim(replayBindingNode())
    badMissingField["replay"].delete("field")
    var badTraversal = v2ReplayClaim(replayBindingNode(file = "../port_mod.nim"))
    var badAbsolute = v2ReplayClaim(replayBindingNode(file = "/port_mod.nim"))
    var badGroundingKey = v2ReplayClaim(replayBindingNode())
    badGroundingKey["replay"]["grounding"]["extra"] = %true
    var badWidth = v2ReplayClaim(replayBindingNode(width = 2000))
    var badBoolType = v2ReplayClaim(replayBindingNode())
    badBoolType["replay"]["grounding"]["normativeClause"] = %"yes"
    var badEmptyFunc = v2ReplayClaim(replayBindingNode(fn = ""))
    for i, bad in [badNotObject, badExtraKey, badMissingField, badTraversal,
        badAbsolute, badGroundingKey, badWidth, badBoolType, badEmptyFunc]:
      check intakeClaimV2($bad, "replay_malformed_" & $i).incapableSeeds ==
        @[("prop-1", pcrMalformedClaimIr)]

# ---------------------------------------------------------------------------
# Suite 9 - general relational claim-v2 replay (#1783 criterion 3/5)
# ---------------------------------------------------------------------------

const relationalSignTarget = "a/sign_mod.nim::sourceSign"
const relationalAcceptTarget = "b/accept_mod.nim::sourceAccept"
const relationalSignSource =
  "func sourceSign*(x: int64): int64 =\n" &
  "  x + 1\n"
const relationalAcceptTrueSource =
  "func sourceAccept*(x: int64; y: int64): bool =\n" &
  "  x == x\n"
const relationalAcceptEqualSource =
  "func sourceAccept*(x: int64; y: int64): bool =\n" &
  "  x == y\n"
const relationalAcceptNotEqualSource =
  "func sourceAccept*(x: int64; y: int64): bool =\n" &
  "  x != y\n"
const relationalAcceptListSource =
  "func sourceAccept*(x: int64; y: int64): seq[byte] =\n" &
  "  @[x.byte, y.byte]\n"

proc writeRelationalSubjectRepo(dirName, acceptSource: string): string {.
    raises: [CatchableError, OSError, IOError].} =
  let root = getTempDir() / dirName
  if dirExists(root):
    removeDir(root)
  createDir(root / "a")
  createDir(root / "b")
  writeFile(root / "a" / "sign_mod.nim", relationalSignSource)
  writeFile(root / "b" / "accept_mod.nim", acceptSource)
  discard execCmdEx("git -C \"" & root & "\" init -q",
    options = {poStdErrToStdOut, poUsePath})
  discard execCmdEx("git -C \"" & root & "\" add -A",
    options = {poStdErrToStdOut, poUsePath})
  discard execCmdEx("git -C \"" & root & "\" -c user.name=ax " &
    "-c user.email=ax@test commit -q -m init",
    options = {poStdErrToStdOut, poUsePath})
  root

proc v2RelationalReplayClaim(): JsonNode =
  %*{
    "version": 2,
    "targets": [relationalSignTarget, relationalAcceptTarget],
    "functions": [
      {"name": "sourceSignModel",
       "params": [{"name": "x", "type": "BV64"}],
       "returns": "BV64", "body": "BIN(boAdd,V(x:BV64),L(1))"},
      {"name": "sourceAcceptModel",
       "params": [{"name": "x", "type": "BV64"},
                  {"name": "y", "type": "BV64"}],
       "returns": "BOOL", "body": "BIN(boEq,V(x:BV64),V(x:BV64))"},
      {"name": "serviceBoundLaw",
       "params": [{"name": "request", "type": "BV64"},
                  {"name": "ticket", "type": "BV64"}],
       "returns": "BOOL",
       "body": "BIN(boEq,V(request:BV64),V(ticket:BV64))"}
    ],
    "post": ["BIN(boOr,UN(uoNot,CALL(sourceAcceptModel,[CALL(sourceSignModel,[V(request:BV64)]),V(request:BV64)])),CALL(serviceBoundLaw,[V(request:BV64),V(ticket:BV64)]))"]
  }

proc v2RelationalReplayBinding(): JsonNode =
  %*{
    "kind": "relational",
    "steps": [
      {"target": relationalSignTarget, "result": "r0",
       "params": ["x"], "args": ["request"]},
      {"target": relationalAcceptTarget, "result": "r1",
       "params": ["x", "y"], "args": ["r0", "request"]}
    ],
    "bindings": [
      {"function": "sourceSignModel", "step": "r0"},
      {"function": "sourceAcceptModel", "step": "r1"},
      {"function": "serviceBoundLaw", "law": true}
    ]
  }

proc v2RelationalReplayClaimWithBinding(): JsonNode =
  result = v2RelationalReplayClaim()
  result["replay"] = v2RelationalReplayBinding()

proc v2SignedRelationalReplayClaim(): JsonNode {.raises: [CatchableError].} =
  result = v2RelationalReplayClaimWithBinding()
  result["functions"] = %*[
    {"name": "sourceSignModel",
     "params": [{"name": "x", "type": "BV64"}],
     "returns": "BV64", "body": "BIN(boAdd,V(x:BV64),L(1))"},
    {"name": "sourceAcceptModel",
     "params": [{"name": "x", "type": "BV64"},
                {"name": "y", "type": "BV64"}],
     "returns": "BOOL", "body": "BIN(boEq,V(x:BV64),V(x:BV64))"}
  ]
  result["post"] = %[
    "BIN(boAnd,CALL(sourceAcceptModel,[CALL(sourceSignModel,[V(request:BV64)]),V(request:BV64)]),UN(uoNot,BIN(boLt,V(request:BV64),L(0))))"
  ]
  result["fixture"] = %*{"request": -1}
  result["replay"]["bindings"] = %*[
    {"function": "sourceSignModel", "step": "r0"},
    {"function": "sourceAcceptModel", "step": "r1"}
  ]

suite "claim-v2 general relational replay (#1783)":
  test "multi-module source steps and an explicit law reproduce a SAT violation":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let root = writeRelationalSubjectRepo("ax_tpi_relational_pinned",
        relationalAcceptTrueSource)
      let intake = intakeClaimV2Replay(
        $v2RelationalReplayClaimWithBinding(), "relational_pinned", root,
        target = relationalSignTarget)
      check intake.incapableSeeds.len == 0
      check intake.claimOutputs.len == 1
      let outNode = intake.claimOutputs[0]
      check outNode{"claimOutcome"}.getStr("") == "clDisproved"
      let rw = outNode{"replayWitness"}
      check rw{"observed"}.getBool(false) == true
      check rw{"replayResult"}.getStr("") == "agreed"
      check rw{"unsupportedReason"}.getStr("") == ""
      let lines = witnessPayloadLines(outNode)
      check propositionDisprovedPayloadProblem(lines) == ""
      check lines.anyIt(it ==
        "witness.callSequenceTarget.0=a/sign_mod.nim::sourceSign")
      check lines.anyIt(it ==
        "witness.callSequenceTarget.1=b/accept_mod.nim::sourceAccept")
      check lines.anyIt(it == "replay.extraction.0.status=extracted")
      check lines.anyIt(it == "replay.extraction.1.status=extracted")
      check lines.anyIt(it == "replay.lawFunction.2=serviceBoundLaw")
      check rw{"witnessDigest"}.getStr("") ==
        "sha256:" & sha256Hex(lines.join("\n"))
      check claimDisproofEstablished(outNode)
      check claimRollupVerdictOf(outNode) == "DISPROVED"

  test "fixed source disagreement stays explicit UNKNOWN":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let root = writeRelationalSubjectRepo("ax_tpi_relational_fixed",
        relationalAcceptEqualSource)
      let intake = intakeClaimV2Replay(
        $v2RelationalReplayClaimWithBinding(), "relational_fixed", root,
        target = relationalSignTarget)
      check intake.incapableSeeds.len == 0
      let outNode = intake.claimOutputs[0]
      check outNode{"claimOutcome"}.getStr("") == "clDisproved"
      let rw = outNode{"replayWitness"}
      check rw{"observed"}.getBool(true) == false
      check rw{"replayResult"}.getStr("") == "unavailable"
      check rw{"unsupportedReason"}.getStr("") == "subject-unavailable"
      check rw{"witnessPayload"}.len == 0
      check claimRollupVerdictOf(outNode) == "UNKNOWN"
      check not claimDisproofEstablished(outNode)

  test "untracked relational module stays UNKNOWN without witness":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let root = writeRelationalSubjectRepo("ax_tpi_relational_untracked",
        relationalAcceptTrueSource)
      let (removeOutput, removeCode) = execCmdEx(
        "git -C \"" & root & "\" rm -q --cached b/accept_mod.nim",
        options = {poStdErrToStdOut, poUsePath})
      doAssert removeCode == 0, removeOutput
      let (commitOutput, commitCode) = execCmdEx(
        "git -C \"" & root & "\" -c user.name=ax -c user.email=ax@test " &
        "commit -q -m remove-accept", options = {poStdErrToStdOut, poUsePath})
      doAssert commitCode == 0, commitOutput
      let intake = intakeClaimV2Replay(
        $v2RelationalReplayClaimWithBinding(), "relational_untracked", root,
        target = relationalSignTarget)
      let outNode = intake.claimOutputs[0]
      let rw = outNode{"replayWitness"}
      check rw{"observed"}.getBool(true) == false
      check rw{"replayResult"}.getStr("") == "unavailable"
      check rw{"unsupportedReason"}.getStr("") == "subject-unavailable"
      check rw{"witnessPayload"}.len == 0
      check claimRollupVerdictOf(outNode) == "UNKNOWN"
      check not claimDisproofEstablished(outNode)

  test "scalar inequality replays and fixed equality control stays UNKNOWN":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let pinnedRoot = writeRelationalSubjectRepo("ax_tpi_relational_notequal",
        relationalAcceptNotEqualSource)
      let pinned = intakeClaimV2Replay(
        $v2RelationalReplayClaimWithBinding(), "relational_notequal", pinnedRoot,
        target = relationalSignTarget)
      let pinnedOut = pinned.claimOutputs[0]
      check pinnedOut{"replayWitness"}{"observed"}.getBool(false) == true
      check pinnedOut{"replayWitness"}{"replayResult"}.getStr("") == "agreed"
      check claimDisproofEstablished(pinnedOut)
      let fixedRoot = writeRelationalSubjectRepo("ax_tpi_relational_notequal_fixed",
        relationalAcceptEqualSource)
      let fixed = intakeClaimV2Replay(
        $v2RelationalReplayClaimWithBinding(), "relational_notequal_fixed", fixedRoot,
        target = relationalSignTarget)
      let fixedOut = fixed.claimOutputs[0]
      check fixedOut{"replayWitness"}{"observed"}.getBool(true) == false
      check fixedOut{"replayWitness"}{"replayResult"}.getStr("") == "unavailable"
      check claimRollupVerdictOf(fixedOut) == "UNKNOWN"

  test "sequence return stays outside the scalar relational subset":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let root = writeRelationalSubjectRepo("ax_tpi_relational_list",
        relationalAcceptListSource)
      let intake = intakeClaimV2Replay(
        $v2RelationalReplayClaimWithBinding(), "relational_list", root,
        target = relationalSignTarget)
      let outNode = intake.claimOutputs[0]
      let rw = outNode{"replayWitness"}
      check rw{"observed"}.getBool(true) == false
      check rw{"replayResult"}.getStr("") == "unavailable"
      check rw{"unsupportedReason"}.getStr("") == "unsupported-type"
      check rw{"witnessPayload"}.len == 0
      check claimRollupVerdictOf(outNode) == "UNKNOWN"

  test "checkout commit mismatch fails closed before replay":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let root = writeRelationalSubjectRepo("ax_tpi_relational_wrong_commit",
        relationalAcceptTrueSource)
      let intake = intakeClaimV2Replay(
        $v2RelationalReplayClaimWithBinding(), "relational_wrong_commit", root,
        target = relationalSignTarget, bindCommit = false)
      let rw = intake.claimOutputs[0]{"replayWitness"}
      check rw{"observed"}.getBool(true) == false
      check rw{"unsupportedReason"}.getStr("") == "subject-unavailable"
      check rw{"witnessPayload"}.len == 0
      check claimRollupVerdictOf(intake.claimOutputs[0]) == "UNKNOWN"

  test "signed comparisons retain solver semantics in replay":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      let root = writeRelationalSubjectRepo("ax_tpi_relational_signed",
        relationalAcceptTrueSource)
      let intake = intakeClaimV2Replay($v2SignedRelationalReplayClaim(),
        "relational_signed", root, target = relationalSignTarget)
      let outNode = intake.claimOutputs[0]
      check outNode{"replayWitness"}{"observed"}.getBool(false) == true
      check outNode{"replayWitness"}{"replayResult"}.getStr("") == "agreed"
      let propertyLines = witnessPayloadLines(outNode).filterIt(
        it.startsWith("propertyViolated="))
      check propertyLines.len == 1
      check propertyLines[0].contains("bvslt")
      check not propertyLines[0].contains("bvult")

  test "pre and fixture are evaluated in the exact relation":
    if findExe("z3").len == 0:
      echo "[claim-v2] z3 unavailable - skipping solver-backed assertions"
    else:
      var claim = v2RelationalReplayClaimWithBinding()
      claim["pre"] = %[
        "CALL(sourceAcceptModel,[CALL(sourceSignModel,[V(request:BV64)]),V(request:BV64)])",
        "BIN(boEq,V(domain:BV64),V(domain:BV64))"
      ]
      claim["post"] = %["CALL(serviceBoundLaw,[V(request:BV64),V(ticket:BV64)])"]
      claim["fixture"] = %*{"domain": 7, "request": -1, "ticket": 0}
      let pinnedRoot = writeRelationalSubjectRepo("ax_tpi_relational_pre_pinned",
        relationalAcceptTrueSource)
      let pinned = intakeClaimV2Replay($claim, "relational_pre_pinned",
        pinnedRoot, target = relationalSignTarget)
      let pinnedOut = pinned.claimOutputs[0]
      check pinnedOut{"replayWitness"}{"observed"}.getBool(false) == true
      check pinnedOut{"replayWitness"}{"replayResult"}.getStr("") == "agreed"
      let relationLines = witnessPayloadLines(pinnedOut).filterIt(
        it.startsWith("replay.relationViolation="))
      check relationLines.len == 1
      check relationLines[0].contains("0000000000000007")
      check relationLines[0].contains("r1")
      let fixedRoot = writeRelationalSubjectRepo("ax_tpi_relational_pre_fixed",
        relationalAcceptEqualSource)
      let fixed = intakeClaimV2Replay($claim, "relational_pre_fixed",
        fixedRoot, target = relationalSignTarget)
      let fixedOut = fixed.claimOutputs[0]
      check fixedOut{"replayWitness"}{"observed"}.getBool(true) == false
      check fixedOut{"replayWitness"}{"replayResult"}.getStr("") == "unavailable"
      check claimRollupVerdictOf(fixedOut) == "UNKNOWN"

  test "malformed and unmappable relational plans fail closed":
    var badKind = v2RelationalReplayClaimWithBinding()
    badKind["replay"]["kind"] = %"width-law"
    check intakeClaimV2($badKind, "relational_bad_kind",
      target = relationalSignTarget).incapableSeeds ==
      @[("prop-1", pcrMalformedClaimIr)]
    var missingBindings = v2RelationalReplayClaimWithBinding()
    missingBindings["replay"].delete("bindings")
    check intakeClaimV2($missingBindings, "relational_missing_bindings",
      target = relationalSignTarget).incapableSeeds ==
      @[("prop-1", pcrMalformedClaimIr)]
    var unknownTarget = v2RelationalReplayClaimWithBinding()
    unknownTarget["replay"]["steps"][0]["target"] = %"missing.nim::sourceSign"
    let root = writeRelationalSubjectRepo("ax_tpi_relational_unknown_target",
      relationalAcceptTrueSource)
    let unknownIntake = intakeClaimV2Replay($unknownTarget,
      "relational_unknown_target", root, target = relationalSignTarget)
    check unknownIntake.claimOutputs[0]{"replayWitness"}{"unsupportedReason"}.
      getStr("") == "unsupported-call-shape"
    var forward = v2RelationalReplayClaimWithBinding()
    forward["replay"]["steps"][0]["args"] = %["r1"]
    let forwardIntake = intakeClaimV2Replay($forward, "relational_forward", root,
      target = relationalSignTarget)
    check forwardIntake.claimOutputs[0]{"replayWitness"}{"unsupportedReason"}.
      getStr("") == "unsupported-call-shape"
    var mismatched = v2RelationalReplayClaimWithBinding()
    mismatched["replay"]["steps"][1]["args"] = %["r0", "ticket"]
    let mismatchIntake = intakeClaimV2Replay($mismatched,
      "relational_mismatched_args", root, target = relationalSignTarget)
    let mismatchOut = mismatchIntake.claimOutputs[0]
    check mismatchOut{"replayWitness"}{"observed"}.getBool(true) == false
    check claimRollupVerdictOf(mismatchOut) == "UNKNOWN"
    check not claimDisproofEstablished(mismatchOut)

