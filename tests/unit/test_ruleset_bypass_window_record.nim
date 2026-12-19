## tests/unit/test_ruleset_bypass_window_record.nim
## Unit tests for tools/ci/ruleset_bypass_window_record.nim -- the pure core.
##
## WHY THE PURE CORE IS TESTED HERE AND THE CLI IS NOT: the record contract is
## a set of total judgments over already-parsed JSON. A test that shelled out
## to the binary would re-test readFile and quit, and would pass even if the
## judgments were wrong. These tests drive the functions that decide.
##
## The tests that matter most are the ones that assert the tool REFUSES: an
## open bypass window without a restorable record, a readback whose
## bypass_actors is not empty, a policy drift hidden inside the window, or an
## actor tuple that GitHub would never apply must all fail closed.

import std/[json, options, strutils]
import ../../tools/ci/ruleset_bypass_window_record

const
  ExpectedSha = "0123456789abcdef0123456789abcdef01234567"
  OtherSha = "fedcba9876543210fedcba9876543210fedcba98"
  RecordedAt = "2026-12-19T05:00:00Z"
  RestoredAt = "2026-12-19T05:00:10Z"

proc actorEntry(actorType: string; actorId: JsonNode; bypassMode: string): JsonNode =
  result = newJObject()
  result["actor_type"] = newJString(actorType)
  result["actor_id"] = actorId
  result["bypass_mode"] = newJString(bypassMode)

proc snapshot(bypassActors: JsonNode; canBypass = "never";
              enforcement = "active"): JsonNode =
  result = %*{
    "id": 27097366,
    "name": "main",
    "target": "branch",
    "source_type": "Repository",
    "source": "Archright/Axiom",
    "enforcement": enforcement,
    "conditions": {"ref_name": {"exclude": [], "include": ["~DEFAULT_BRANCH"]}},
    "rules": [
      {"type": "deletion"},
      {"type": "non_fast_forward"},
      {"type": "pull_request",
       "parameters": {"required_approving_review_count": 0}},
      {"type": "required_status_checks",
       "parameters": {"strict_required_status_checks_policy": false,
                      "required_status_checks": [
                        {"context": "admission-check", "integration_id": 5795152}
                      ]}},
      {"type": "merge_queue",
       "parameters": {"merge_method": "MERGE", "grouping_strategy": "ALLGREEN",
                      "max_entries_to_build": 1, "max_entries_to_merge": 1,
                      "min_entries_to_merge": 1,
                      "min_entries_to_merge_wait_minutes": 0,
                      "check_response_timeout_minutes": 120}}
    ],
    "updated_at": "2026-12-19T05:00:00.000Z"
  }
  result["bypass_actors"] = bypassActors
  result["current_user_can_bypass"] = %canBypass

proc queueCheck(occupied = false; entryCount = 0;
                observedAt = "2026-12-19T04:59:59Z"): JsonNode =
  %*{
    "schema": QueueCheckSchema,
    "observedAt": observedAt,
    "occupied": occupied,
    "queueEntryCount": entryCount
  }

proc cleanPre(): BuildResult =
  buildPreRecord(snapshot(newJArray()), "OrganizationAdmin", none(int64),
                 "pull_request", ExpectedSha, queueCheck(), RecordedAt)

proc hasProblem(problems: seq[string]; needle: string): bool =
  for p in problems:
    if needle in p:
      return true
  false

proc main() =
  var passed = 0
  var failed = 0

  template check(name: string, body: untyped) =
    block:
      try:
        body
        inc passed
        echo "  PASS: " & name
      except CatchableError:
        inc failed
        echo "  FAIL: " & name & " - " & getCurrentExceptionMsg()
      except Defect:
        inc failed
        echo "  FAIL: " & name & " - " & getCurrentExceptionMsg()

  echo "=== RFC 3339 timestamp parsing ==="

  check "rfc3339: Z and +09:00 describe the same instant":
    let z = rfc3339Millis("2026-12-19T05:00:00Z")
    let kst = rfc3339Millis("2026-12-19T14:00:00+09:00")
    assert z.isSome and kst.isSome
    assert z.get() == kst.get()

  check "rfc3339: fractional seconds fold into milliseconds":
    let base = rfc3339Millis("2026-12-19T05:00:00Z").get()
    let frac = rfc3339Millis("2026-12-19T05:00:00.25Z")
    assert frac.isSome
    assert frac.get() == base + 250'i64

  check "rfc3339: malformed shapes are none, never a guess":
    assert rfc3339Millis("2026-12-19").isNone
    assert rfc3339Millis("2026-13-01T00:00:00Z").isNone
    assert rfc3339Millis("2026-02-30T00:00:00Z").isNone
    assert rfc3339Millis("2026-12-19T05:00:00").isNone
    assert rfc3339Millis("2026-12-19T05:00:00+0900").isNone
    assert rfc3339Millis("2026-12-19T05:00:00.Z").isNone

  echo "=== pre-activation record ==="

  check "pre: valid clean snapshot builds a deterministic record":
    let a = cleanPre()
    let b = cleanPre()
    assert a.ok, "expected ok"
    assert a.problems.len == 0
    assert a.record["schema"].getStr() == RecordSchema
    assert a.record["phase"].getStr() == PhasePre
    assert a.record["windowId"].getStr() == "27097366-" & ExpectedSha
    assert a.record["actor"]["actor_type"].getStr() == "OrganizationAdmin"
    assert a.record["actor"]["actor_id"].kind == JNull
    assert a.record["actor"]["bypass_mode"].getStr() == "pull_request"
    assert a.record["expectedMergeSha"].getStr() == ExpectedSha
    assert a.record["queueOccupancyCheck"]["queueEntryCount"].getInt() == 0
    assert renderRecord(a.record) == renderRecord(b.record)

  check "pre: built record validates as pre and fails when restore is required":
    let rec = cleanPre().record
    assert validatePreRecord(rec).len == 0
    let closedProblems = validateRecord(rec, requireRestored = true)
    assert hasProblem(closedProblems, "record is not restored")

  check "pre: rejects a pre snapshot that already carries bypass actors":
    let dirty = snapshot(%*[actorEntry("OrganizationAdmin", newJNull(), "pull_request")])
    let res = buildPreRecord(dirty, "OrganizationAdmin", none(int64),
                             "pull_request", ExpectedSha, queueCheck(), RecordedAt)
    assert not res.ok
    assert hasProblem(res.problems, "bypass_actors: must be []")

  check "pre: rejects a pre snapshot that is not active/never":
    let disabled = snapshot(newJArray(), canBypass = "never",
                            enforcement = "disabled")
    let res = buildPreRecord(disabled, "OrganizationAdmin", none(int64),
                             "pull_request", ExpectedSha, queueCheck(), RecordedAt)
    assert not res.ok
    assert hasProblem(res.problems, "enforcement: must be active")

  check "pre: rejects an occupied merge queue":
    let res = buildPreRecord(snapshot(newJArray()), "OrganizationAdmin",
                             none(int64), "pull_request", ExpectedSha,
                             queueCheck(occupied = true, entryCount = 0),
                             RecordedAt)
    assert not res.ok
    assert hasProblem(res.problems, "occupied: true")

  check "pre: rejects a non-empty merge queue entry count":
    let res = buildPreRecord(snapshot(newJArray()), "OrganizationAdmin",
                             none(int64), "pull_request", ExpectedSha,
                             queueCheck(occupied = false, entryCount = 2),
                             RecordedAt)
    assert not res.ok
    assert hasProblem(res.problems, "queueEntryCount: must be 0")

  check "pre: rejects a queue check observed after the record timestamp":
    let res = buildPreRecord(snapshot(newJArray()), "OrganizationAdmin",
                             none(int64), "pull_request", ExpectedSha,
                             queueCheck(observedAt = "2026-12-19T05:00:01Z"),
                             RecordedAt)
    assert not res.ok
    assert hasProblem(res.problems, "must not be later than")

  check "pre: rejects a malformed expected merge SHA":
    for bad in ["ABC", "0123456789ABCDEF0123456789abcdef01234567",
                "zzzz6789abcdef0123456789abcdef01234567"]:
      let res = buildPreRecord(snapshot(newJArray()), "OrganizationAdmin",
                               none(int64), "pull_request", bad, queueCheck(),
                               RecordedAt)
      assert not res.ok
      assert hasProblem(res.problems, "expectedMergeSha")

  echo "=== actor tuple legality ==="

  check "actor: OrganizationAdmin and DeployKey require null actor id":
    let adminWithId = ActorSpec(actorType: "OrganizationAdmin",
                                actorId: some(53123826'i64),
                                bypassMode: "pull_request")
    assert hasProblem(validateActorTuple(adminWithId, "actor"),
                      "must be null for OrganizationAdmin")
    let deployWithId = ActorSpec(actorType: "DeployKey",
                                 actorId: some(1'i64),
                                 bypassMode: "always")
    assert hasProblem(validateActorTuple(deployWithId, "actor"),
                      "must be null for DeployKey")
    assert validateActorTuple(ActorSpec(actorType: "OrganizationAdmin",
                                        actorId: none(int64),
                                        bypassMode: "pull_request"),
                              "actor").len == 0
    assert validateActorTuple(ActorSpec(actorType: "DeployKey",
                                        actorId: none(int64),
                                        bypassMode: "always"),
                              "actor").len == 0

  check "actor: User/Team/Integration/RepositoryRole require positive actor id":
    for t in ["User", "Team", "Integration", "RepositoryRole"]:
      assert hasProblem(validateActorTuple(ActorSpec(actorType: t,
                                                     actorId: none(int64),
                                                     bypassMode: "always"),
                                           "actor"), "positive integer required")
      assert hasProblem(validateActorTuple(ActorSpec(actorType: t,
                                                     actorId: some(0'i64),
                                                     bypassMode: "always"),
                                           "actor"), "positive integer required")
      assert validateActorTuple(ActorSpec(actorType: t,
                                          actorId: some(53123826'i64),
                                          bypassMode: "always"),
                                "actor").len == 0

  check "actor: unknown type, exempt mode, and DeployKey pull_request fail":
    assert hasProblem(validateActorTuple(ActorSpec(actorType: "Bot",
                                                   actorId: some(1'i64),
                                                   bypassMode: "always"),
                                         "actor"), "unsupported value")
    assert hasProblem(validateActorTuple(ActorSpec(actorType: "User",
                                                   actorId: some(1'i64),
                                                   bypassMode: "exempt"),
                                         "actor"), "exempt")
    assert hasProblem(validateActorTuple(ActorSpec(actorType: "DeployKey",
                                                   actorId: none(int64),
                                                   bypassMode: "pull_request"),
                                         "actor"), "not applicable to DeployKey")

  echo "=== completion and restore readback ==="

  check "complete: valid activation and post-restore readbacks close the window":
    let pre = cleanPre().record
    let act = snapshot(%*[actorEntry("OrganizationAdmin", newJNull(),
                                     "pull_request")],
                       canBypass = "pull_requests_only")
    let post = snapshot(newJArray(), canBypass = "never")
    let closed = completeRecord(pre, 58053443'i64, 58053484'i64, act, post,
                                RestoredAt)
    assert closed.ok, "expected completion to pass"
    assert closed.problems.len == 0
    assert closed.record["phase"].getStr() == PhaseRestored
    let restoration = closed.record["restoration"]
    assert restoration["openVersionId"].getInt() == 58053443
    assert restoration["closeVersionId"].getInt() == 58053484
    let postReadback = closed.record["restoration"]["postRestoreReadback"]
    let readbackActors = postReadback["snapshot"]["bypass_actors"]
    assert readbackActors.kind == JArray
    assert readbackActors.len == 0
    assert validateRestoredRecord(closed.record).len == 0
    let roundTrip = parseJson(renderRecord(closed.record))
    assert validateRestoredRecord(roundTrip).len == 0

  check "complete: a User actor closes with matching actor_id and mode":
    let userPre = buildPreRecord(snapshot(newJArray()), "User",
                                 some(53123826'i64), "always", ExpectedSha,
                                 queueCheck(), RecordedAt)
    assert userPre.ok
    let act = snapshot(%*[actorEntry("User", newJInt(53123826), "always")],
                       canBypass = "always")
    let closed = completeRecord(userPre.record, 58130708'i64, 58130717'i64,
                                act, snapshot(newJArray()), RestoredAt)
    assert closed.ok
    assert closed.problems.len == 0

  check "complete: rejects an activation readback with a different actor":
    let pre = cleanPre().record
    let wrongAct = snapshot(%*[actorEntry("User", newJInt(53123826), "always")],
                            canBypass = "always")
    let res = completeRecord(pre, 100'i64, 101'i64, wrongAct,
                             snapshot(newJArray()), RestoredAt)
    assert not res.ok
    assert hasProblem(res.problems, "does not match the declared actor tuple")

  check "complete: rejects an activation readback missing the bypass actor":
    let pre = cleanPre().record
    let res = completeRecord(pre, 100'i64, 101'i64, snapshot(newJArray()),
                             snapshot(newJArray()), RestoredAt)
    assert not res.ok
    assert hasProblem(res.problems, "expected exactly one declared bypass actor")

  check "complete: rejects a post-restore readback with bypass_actors non-empty":
    let pre = cleanPre().record
    let act = snapshot(%*[actorEntry("OrganizationAdmin", newJNull(),
                                     "pull_request")],
                       canBypass = "pull_requests_only")
    let postDirty = snapshot(%*[actorEntry("OrganizationAdmin", newJNull(),
                                           "pull_request")],
                             canBypass = "pull_requests_only")
    let res = completeRecord(pre, 100'i64, 101'i64, act, postDirty, RestoredAt)
    assert not res.ok
    assert hasProblem(res.problems, "must be [] after restore")

  check "complete: rejects a post-restore readback where bypass is still possible":
    let pre = cleanPre().record
    let act = snapshot(%*[actorEntry("OrganizationAdmin", newJNull(),
                                     "pull_request")],
                       canBypass = "pull_requests_only")
    let postStill = snapshot(newJArray(), canBypass = "pull_requests_only")
    let res = completeRecord(pre, 100'i64, 101'i64, act, postStill, RestoredAt)
    assert not res.ok
    assert hasProblem(res.problems, "current_user_can_bypass: must be never")

  check "complete: rejects a policy drift inside the window":
    let pre = cleanPre().record
    let act = snapshot(%*[actorEntry("OrganizationAdmin", newJNull(),
                                     "pull_request")],
                       canBypass = "pull_requests_only")
    var postDrift = snapshot(newJArray())
    postDrift["rules"] = %*[{"type": "deletion"}]
    let res = completeRecord(pre, 100'i64, 101'i64, act, postDrift, RestoredAt)
    assert not res.ok
    assert hasProblem(res.problems, "policy projection drifted")

  check "complete: rejects close version not greater than open version":
    let pre = cleanPre().record
    let act = snapshot(%*[actorEntry("OrganizationAdmin", newJNull(),
                                     "pull_request")],
                       canBypass = "pull_requests_only")
    let sameRes = completeRecord(pre, 100'i64, 100'i64, act,
                                 snapshot(newJArray()), RestoredAt)
    assert not sameRes.ok
    assert hasProblem(sameRes.problems, "must be greater than openVersionId")
    let backRes = completeRecord(pre, 100'i64, 99'i64, act,
                                 snapshot(newJArray()), RestoredAt)
    assert not backRes.ok
    assert hasProblem(backRes.problems, "must be greater than openVersionId")

  check "complete: rejects restoredAt earlier than preActivation.recordedAt":
    let pre = cleanPre().record
    let act = snapshot(%*[actorEntry("OrganizationAdmin", newJNull(),
                                     "pull_request")],
                       canBypass = "pull_requests_only")
    let res = completeRecord(pre, 100'i64, 101'i64, act,
                             snapshot(newJArray()),
                             "2026-12-19T04:59:58Z")
    assert not res.ok
    assert hasProblem(res.problems, "must not be earlier than")

  check "complete: refuses a record that is already restored":
    let pre = cleanPre().record
    let act = snapshot(%*[actorEntry("OrganizationAdmin", newJNull(),
                                     "pull_request")],
                       canBypass = "pull_requests_only")
    let closed = completeRecord(pre, 100'i64, 101'i64, act,
                                snapshot(newJArray()), RestoredAt)
    let again = completeRecord(closed.record, 102'i64, 103'i64, act,
                               snapshot(newJArray()), RestoredAt)
    assert not again.ok
    assert hasProblem(again.problems, "complete requires a pre_activation record")

  echo "=== tamper detection and verify judgments ==="

  check "verify: tampered pre snapshot without digest update fails closed":
    var rec = cleanPre().record
    rec["preActivation"]["snapshot"]["rules"][0]["type"] = newJString("update")
    let problems = validatePreRecord(rec)
    assert hasProblem(problems, "snapshotSha256: does not match")
    assert hasProblem(problems, "policySha256: does not match")

  check "verify: tampered snapshot digest fails closed":
    var rec = cleanPre().record
    rec["preActivation"]["snapshotSha256"] = newJString("0".repeat(64))
    let problems = validatePreRecord(rec)
    assert hasProblem(problems, "preActivation.snapshotSha256")

  check "verify: mismatched windowId fails closed":
    let pre = cleanPre().record
    let act = snapshot(%*[actorEntry("OrganizationAdmin", newJNull(),
                                     "pull_request")],
                       canBypass = "pull_requests_only")
    var closed = completeRecord(pre, 100'i64, 101'i64, act,
                                snapshot(newJArray()), RestoredAt).record
    closed["windowId"] = newJString("27097366-" & OtherSha)
    let problems = validateRestoredRecord(closed)
    assert hasProblem(problems, "windowId: must equal 27097366-" & ExpectedSha)

  check "verify: pre record with restoration block is rejected":
    var rec = cleanPre().record
    rec["restoration"] = %*{"restoredAt": RestoredAt}
    let problems = validatePreRecord(rec)
    assert hasProblem(problems, "restoration: must be absent")

  check "verify: non-object record fails closed":
    assert hasProblem(validateRecord(%*[1, 2, 3]), "record: must be a JSON object")
    assert hasProblem(validatePreRecord(parseJson("null")),
                      "record: must be a JSON object")

  echo ""
  echo "=== Results: " & $passed & " passed, " & $failed & " failed ==="
  if failed > 0:
    quit(1)

main()
