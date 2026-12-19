## tools/ci/ruleset_bypass_window_record.nim -- deterministic per-window record
## protocol for ruleset bypass rotations (issue #700 / DEBT#560).
##
## THE GAP THIS CLOSES: historical ruleset bypass rotations were authorized
## but not reconstructible per window. Five of thirteen windows had no
## repository-side execution record, and the platform audit surface exposes
## only ruleset version history after the fact. This tool defines and enforces
## one canonical JSON record per bypass window: written before activation
## (phase pre_activation) and completed after the restore readback
## (phase restored).
##
## CANONICAL LOCATION: docs/evidence/ruleset_bypass_windows/<windowId>.json
## where windowId = "<rulesetId>-<expectedMergeSha>".
##
## REQUIRED CONTENT: open and close version ids, the bypass actor tuple
## (actor_type, actor_id, bypass_mode), the pre-activation ruleset snapshot,
## the activation readback snapshot, the post-restore readback snapshot with
## bypass_actors == [], the expected merge SHA, and the queue occupancy check
## (the merge queue must be drained before the ruleset mutation).
##
## ENFORCEMENT: the pre command refuses to emit a record unless the pre
## snapshot is clean (bypass_actors == [], current_user_can_bypass == never,
## enforcement active), the actor tuple is legal for a GitHub bypass actor,
## and the queue check reports zero queue entries. The complete command
## refuses to close a record unless the activation readback shows exactly the
## declared bypass actor, the post-restore readback shows bypass_actors == []
## and current_user_can_bypass == never, and the policy projection (every
## policy field except bypass state) is unchanged from pre-activation to
## post-restore. The verify command is read-only and fails closed on any
## incomplete or inconsistent record; the Makefile gate
## check-bypass-window-records runs it over the canonical directory.
##
## USAGE (read from repo root):
##   ruleset_bypass_window_record pre --ruleset <ruleset_get.json>
##       --actor-type <type> [--actor-id <int|null>] --bypass-mode <mode>
##       --expected-merge-sha <40-hex> --queue-check <queue_check.json>
##       --recorded-at <RFC3339> --out <record.json>
##   ruleset_bypass_window_record complete --record <record.json>
##       --open-version-id <int> --close-version-id <int>
##       --activation-readback <ruleset_get_after_activation.json>
##       --post-restore-readback <ruleset_get_after_restore.json>
##       --restored-at <RFC3339> [--out <record.json>]
##   ruleset_bypass_window_record verify --records <dir> | --record <file>
##       [--json]
##
## EXIT CONTRACT:
##   0 = valid / written
##   1 = FINDING (preconditions failed, record incomplete or invalid)
##   2 = usage, IO, or JSON parse error
##
## Effect boundary: every judgment is func + {.raises: [].}; only file reads,
## file writes and process exit carry {.axiomEffect: IoEffect.}.

import std/[algorithm, json, options, os, strutils]
import checksums/sha2
import api/tools_facade

const
  RecordSchema* = "axiom.ruleset-bypass-window-record.v1"
  QueueCheckSchema* = "axiom.ruleset-bypass-window-queue-check.v1"
  PhasePre* = "pre_activation"
  PhaseRestored* = "restored"
  AllowedActorTypes* = ["Integration", "OrganizationAdmin", "RepositoryRole",
                        "Team", "DeployKey", "User"]
  AllowedBypassModes* = ["always", "pull_request"]

type
  ActorSpec* = object
    actorType*: string
    actorId*: Option[int64]
    bypassMode*: string

  BuildResult* = object
    ok*: bool
    problems*: seq[string]
    record*: JsonNode

  VerifyResult* = object
    path*: string
    ok*: bool
    phase*: string
    problems*: seq[string]

# -- pure JSON accessors -----------------------------------------------------

func field(node: JsonNode; key: string): JsonNode {.raises: [].} =
  if node.isNil or node.kind != JObject:
    return nil
  let v = node.getOrDefault(key)
  if v.isNil:
    return nil
  v

func strValue(node: JsonNode; key: string): Option[string] {.raises: [].} =
  let v = field(node, key)
  if v.isNil or v.kind != JString:
    return none(string)
  some(v.getStr())

func intValue(node: JsonNode; key: string): Option[int64] {.raises: [].} =
  let v = field(node, key)
  if v.isNil or v.kind != JInt:
    return none(int64)
  some(v.getBiggestInt)

func boolValue(node: JsonNode; key: string): Option[bool] {.raises: [].} =
  let v = field(node, key)
  if v.isNil or v.kind != JBool:
    return none(bool)
  some(v.getBool)

func isLowerHex(value: string; digits: int): bool {.raises: [].} =
  if value.len != digits:
    return false
  for ch in value:
    if ch notin {'0'..'9', 'a'..'f'}:
      return false
  true

func isSha40*(value: string): bool {.raises: [].} =
  ## Pure: a git commit SHA in canonical lowercase 40-hex form.
  isLowerHex(value, 40)

func isSha256Hex*(value: string): bool {.raises: [].} =
  ## Pure: a SHA-256 digest in canonical lowercase 64-hex form.
  isLowerHex(value, 64)

# -- pure RFC 3339 timestamp parsing (no timezone database) ------------------

func twoDigits(s: string; pos: int): Option[int] {.raises: [].} =
  if pos < 0 or pos + 2 > s.len:
    return none(int)
  if s[pos] notin {'0'..'9'} or s[pos + 1] notin {'0'..'9'}:
    return none(int)
  some((ord(s[pos]) - ord('0')) * 10 + (ord(s[pos + 1]) - ord('0')))

func daysFromCivil(year, month, day: int): int64 {.raises: [].} =
  let y = (if month <= 2: year - 1 else: year)
  let era = (if y >= 0: y else: y - 399) div 400
  let yoe = int64(y - era * 400)
  let mp = int64((month + 9) mod 12)
  let doy = (153 * mp + 2) div 5 + int64(day - 1)
  let doe = yoe * 365 + yoe div 4 - yoe div 100 + doy
  int64(era) * 146097 + doe - 719468

func daysInMonth(year, month: int): int {.raises: [].} =
  case month
  of 1, 3, 5, 7, 8, 10, 12: 31
  of 4, 6, 9, 11: 30
  of 2:
    if (year mod 4 == 0 and year mod 100 != 0) or year mod 400 == 0: 29
    else: 28
  else: 0

func rfc3339Millis*(value: string): Option[int64] {.raises: [].} =
  ## Pure: RFC 3339 timestamp with an explicit UTC designator or numeric
  ## offset -> unix epoch milliseconds. Fractional seconds are accepted and
  ## folded into milliseconds (first three digits; extra digits are checked
  ## as digits and truncated). `none` on any other shape.
  if value.len < 20:
    return none(int64)
  if value[4] != '-' or value[7] != '-' or value[10] != 'T' or
      value[13] != ':' or value[16] != ':':
    return none(int64)
  var year = 0
  for i in 0 .. 3:
    if value[i] notin {'0'..'9'}:
      return none(int64)
    year = year * 10 + (ord(value[i]) - ord('0'))
  let month = twoDigits(value, 5).get(-1)
  let day = twoDigits(value, 8).get(-1)
  let hour = twoDigits(value, 11).get(-1)
  let minute = twoDigits(value, 14).get(-1)
  let second = twoDigits(value, 17).get(-1)
  if month < 1 or month > 12 or day < 1 or
      day > daysInMonth(year, month) or
      hour < 0 or hour > 23 or minute < 0 or minute > 59 or
      second < 0 or second > 59:
    return none(int64)
  var i = 19
  var millis = 0
  if i < value.len and value[i] == '.':
    inc i
    var digits = 0
    var frac = 0
    while i < value.len and value[i] in {'0'..'9'}:
      if digits < 3:
        frac = frac * 10 + (ord(value[i]) - ord('0'))
      inc digits
      inc i
    if digits == 0:
      return none(int64)
    if digits == 1: frac *= 100
    elif digits == 2: frac *= 10
    millis = frac
  if i >= value.len:
    return none(int64)
  var offsetMinutes = 0
  if value[i] == 'Z' or value[i] == 'z':
    if i + 1 != value.len:
      return none(int64)
  elif value[i] == '+' or value[i] == '-':
    if i + 6 != value.len or value[i + 3] != ':':
      return none(int64)
    let offHour = twoDigits(value, i + 1).get(-1)
    let offMin = twoDigits(value, i + 4).get(-1)
    if offHour < 0 or offHour > 23 or offMin < 0 or offMin > 59:
      return none(int64)
    let sign = (if value[i] == '+': 1 else: -1)
    offsetMinutes = sign * (offHour * 60 + offMin)
  else:
    return none(int64)
  let days = daysFromCivil(year, month, day)
  let localSeconds = days * 86400 + int64(hour) * 3600 +
                     int64(minute) * 60 + int64(second)
  let utcSeconds = localSeconds - int64(offsetMinutes) * 60
  some(utcSeconds * 1000 + int64(millis))

# -- pure snapshot digests and projections -----------------------------------

func policyProjection*(snapshot: JsonNode): JsonNode {.raises: [].} =
  ## Pure: the policy-bearing projection of a ruleset GET snapshot. Volatile
  ## fields (node_id, timestamps, links) and bypass state are excluded, so
  ## equality proves the ruleset policy did not drift across the window.
  if snapshot.isNil or snapshot.kind != JObject:
    return nil
  result = newJObject()
  for key in ["name", "target", "enforcement", "conditions", "rules"]:
    let v = field(snapshot, key)
    if v.isNil:
      return nil
    result[key] = v

func snapshotDigest*(snapshot: JsonNode): string {.raises: [].} =
  ## Pure: SHA-256 over the compact JSON serialization of the snapshot node.
  sha256Hex($snapshot)

func policyDigest*(snapshot: JsonNode): string {.raises: [].} =
  ## Pure: SHA-256 over the canonical policy projection, or "" when the
  ## snapshot lacks a required policy field.
  let projection = policyProjection(snapshot)
  if projection.isNil:
    return ""
  sha256Hex($projection)

func actorIdNode(actorId: Option[int64]): JsonNode {.raises: [].} =
  if actorId.isSome:
    newJInt(actorId.get())
  else:
    newJNull()

func canonicalActor*(actorType: string; actorId: Option[int64];
                     bypassMode: string): JsonNode {.raises: [].} =
  ## Pure: the canonical actor tuple stored in every window record.
  result = newJObject()
  result["actor_type"] = newJString(actorType)
  result["actor_id"] = actorIdNode(actorId)
  result["bypass_mode"] = newJString(bypassMode)

func parseActor*(node: JsonNode; prefix: string;
                 problems: var seq[string]): ActorSpec {.raises: [].} =
  ## Pure: parse and structurally check an actor object.
  if node.isNil or node.kind != JObject:
    problems.add(prefix & ": must be a JSON object")
    return
  let actorType = strValue(node, "actor_type")
  if actorType.isNone:
    problems.add(prefix & ".actor_type: string required")
  else:
    result.actorType = actorType.get()
  let idNode = field(node, "actor_id")
  if idNode.isNil:
    problems.add(prefix & ".actor_id: field required (integer or null)")
  elif idNode.kind == JNull:
    result.actorId = none(int64)
  elif idNode.kind == JInt:
    result.actorId = some(idNode.getBiggestInt())
  else:
    problems.add(prefix & ".actor_id: integer or null required")
  let bypassMode = strValue(node, "bypass_mode")
  if bypassMode.isNone:
    problems.add(prefix & ".bypass_mode: string required")
  else:
    result.bypassMode = bypassMode.get()

func validateActorTuple*(spec: ActorSpec; prefix: string): seq[string] {.raises: [].} =
  ## Pure: GitHub bypass-actor legality (REST rules documentation):
  ## actor_type enum, bypass_mode enum, actor_id required for Integration /
  ## RepositoryRole / Team / User and null for OrganizationAdmin / DeployKey,
  ## and pull_request is not applicable to DeployKey. `exempt` is rejected:
  ## it skips rule evaluation and creates no bypass audit entry, so it cannot
  ## be an auditable bypass window.
  if spec.actorType.len == 0:
    return
  if spec.actorType notin AllowedActorTypes:
    result.add(prefix & ".actor_type: unsupported value '" & spec.actorType & "'")
  if spec.bypassMode.len > 0 and spec.bypassMode notin AllowedBypassModes:
    result.add(prefix & ".bypass_mode: must be always or pull_request (exempt" &
               " creates no bypass audit entry)")
  if spec.actorType == "OrganizationAdmin" or spec.actorType == "DeployKey":
    if spec.actorId.isSome:
      result.add(prefix & ".actor_id: must be null for " & spec.actorType)
  elif spec.actorType in ["Integration", "RepositoryRole", "Team", "User"]:
    if spec.actorId.isNone or spec.actorId.get() <= 0:
      result.add(prefix & ".actor_id: positive integer required for " &
                 spec.actorType)
  if spec.actorType == "DeployKey" and spec.bypassMode == "pull_request":
    result.add(prefix & ".bypass_mode: pull_request is not applicable to DeployKey")

func bypassActorMatches(entry: JsonNode; spec: ActorSpec): bool {.raises: [].} =
  ## Pure: semantic equality of one bypass_actors element and the declared
  ## actor tuple (null actor_id may be present as JSON null or omitted).
  if entry.isNil or entry.kind != JObject:
    return false
  let actorType = strValue(entry, "actor_type")
  let bypassMode = strValue(entry, "bypass_mode")
  if actorType.isNone or actorType.get() != spec.actorType:
    return false
  if bypassMode.isNone or bypassMode.get() != spec.bypassMode:
    return false
  let idNode = field(entry, "actor_id")
  if spec.actorId.isSome:
    if idNode.isNil or idNode.kind != JInt:
      return false
    return idNode.getBiggestInt() == spec.actorId.get()
  idNode.isNil or idNode.kind == JNull

func validateQueueCheck*(check: JsonNode): seq[string] {.raises: [].} =
  ## Pure: queue occupancy check schema + the drained-queue precondition.
  if check.isNil or check.kind != JObject:
    return @["queueOccupancyCheck: must be a JSON object"]
  let schema = strValue(check, "schema")
  if schema.isNone or schema.get() != QueueCheckSchema:
    result.add("queueOccupancyCheck.schema: expected " & QueueCheckSchema)
  let observedAt = strValue(check, "observedAt")
  if observedAt.isNone or rfc3339Millis(observedAt.get()).isNone:
    result.add("queueOccupancyCheck.observedAt: RFC 3339 timestamp required")
  let occupied = boolValue(check, "occupied")
  if occupied.isNone:
    result.add("queueOccupancyCheck.occupied: boolean required")
  elif occupied.get():
    result.add("queueOccupancyCheck.occupied: true -- the merge queue must be" &
               " drained before a ruleset mutation")
  let entryCount = intValue(check, "queueEntryCount")
  if entryCount.isNone:
    result.add("queueOccupancyCheck.queueEntryCount: integer required")
  elif entryCount.get() != 0:
    result.add("queueOccupancyCheck.queueEntryCount: must be 0, got " &
               $entryCount.get())

func canonicalQueueCheck(check: JsonNode): JsonNode {.raises: [].} =
  result = newJObject()
  result["schema"] = newJString(QueueCheckSchema)
  result["observedAt"] = newJString(strValue(check, "observedAt").get())
  result["occupied"] = newJBool(false)
  result["queueEntryCount"] = newJInt(0)

func validateSnapshotShape(snapshot: JsonNode; expectedId: int64;
                           expectedName: string; prefix: string): seq[string]
    {.raises: [].} =
  ## Pure: shared ruleset GET/version-state shape checks.
  if snapshot.isNil or snapshot.kind != JObject:
    return @[prefix & ".snapshot: must be a JSON object"]
  let id = intValue(snapshot, "id")
  if id.isNone or id.get() != expectedId:
    result.add(prefix & ".snapshot.id: must equal rulesetId " & $expectedId)
  let name = strValue(snapshot, "name")
  if name.isNone or name.get() != expectedName:
    result.add(prefix & ".snapshot.name: must equal rulesetName " & expectedName)
  let target = strValue(snapshot, "target")
  if target.isNone or target.get() != "branch":
    result.add(prefix & ".snapshot.target: must be branch")
  let enforcement = strValue(snapshot, "enforcement")
  if enforcement.isNone or enforcement.get() != "active":
    result.add(prefix & ".snapshot.enforcement: must be active")
  if field(snapshot, "conditions").isNil or
      field(snapshot, "conditions").kind != JObject:
    result.add(prefix & ".snapshot.conditions: object required")
  if field(snapshot, "rules").isNil or field(snapshot, "rules").kind != JArray:
    result.add(prefix & ".snapshot.rules: array required")
  if field(snapshot, "bypass_actors").isNil or
      field(snapshot, "bypass_actors").kind != JArray:
    result.add(prefix & ".snapshot.bypass_actors: array required")

func readbackDigestProblems(node: JsonNode; prefix: string;
                            prePolicySha: string): seq[string]
    {.raises: [].} =
  ## Pure: verify the stored snapshotSha256 and policySha256 of one readback
  ## object, and require policy equality with the pre-activation snapshot.
  let snapshot = field(node, "snapshot")
  if snapshot.isNil or snapshot.kind != JObject:
    result.add(prefix & ".snapshot: must be a JSON object")
    return
  let sha = strValue(node, "snapshotSha256")
  if sha.isNone or not isSha256Hex(sha.get()):
    result.add(prefix & ".snapshotSha256: 64-char lowercase hex required")
  elif sha.get() != snapshotDigest(snapshot):
    result.add(prefix & ".snapshotSha256: does not match the embedded snapshot")
  let policySha = strValue(node, "policySha256")
  let actualPolicy = policyDigest(snapshot)
  if policySha.isNone or not isSha256Hex(policySha.get()):
    result.add(prefix & ".policySha256: 64-char lowercase hex required")
  elif actualPolicy.len == 0:
    result.add(prefix & ".snapshot: missing a required policy field")
  elif policySha.get() != actualPolicy:
    result.add(prefix & ".policySha256: does not match the embedded snapshot")
  if actualPolicy.len > 0 and prePolicySha.len > 0 and
      actualPolicy != prePolicySha:
    result.add(prefix & ".policySha256: policy projection drifted from the" &
               " pre-activation snapshot")

func validatePrePart(doc: JsonNode; problems: var seq[string];
                     spec: var ActorSpec; prePolicySha: var string;
                     preRecordedMs: var int64; hasPreRecorded: var bool)
    {.raises: [].} =
  ## Pure: the fields present in both phases (the pre-activation record).
  let schema = strValue(doc, "schema")
  if schema.isNone or schema.get() != RecordSchema:
    problems.add("schema: expected " & RecordSchema)
  let rulesetId = intValue(doc, "rulesetId")
  if rulesetId.isNone or rulesetId.get() <= 0:
    problems.add("rulesetId: positive integer required")
  let rulesetName = strValue(doc, "rulesetName")
  if rulesetName.isNone or rulesetName.get().len == 0:
    problems.add("rulesetName: non-empty string required")
  spec = parseActor(field(doc, "actor"), "actor", problems)
  problems.add(validateActorTuple(spec, "actor"))
  let expectedSha = strValue(doc, "expectedMergeSha")
  if expectedSha.isNone or not isSha40(expectedSha.get()):
    problems.add("expectedMergeSha: lowercase 40-hex commit SHA required")
  let windowId = strValue(doc, "windowId")
  if windowId.isNone or windowId.get().len == 0:
    problems.add("windowId: non-empty string required")
  elif rulesetId.isSome and expectedSha.isSome:
    let derived = $rulesetId.get() & "-" & expectedSha.get()
    if windowId.get() != derived:
      problems.add("windowId: must equal " & derived)
  let queueCheck = field(doc, "queueOccupancyCheck")
  problems.add(validateQueueCheck(queueCheck))
  # preActivation block
  let pre = field(doc, "preActivation")
  if pre.isNil or pre.kind != JObject:
    problems.add("preActivation: must be a JSON object")
    return
  let recordedAt = strValue(pre, "recordedAt")
  if recordedAt.isNone:
    problems.add("preActivation.recordedAt: RFC 3339 timestamp required")
  else:
    let ms = rfc3339Millis(recordedAt.get())
    if ms.isNone:
      problems.add("preActivation.recordedAt: RFC 3339 timestamp required")
    else:
      preRecordedMs = ms.get()
      hasPreRecorded = true
  if not queueCheck.isNil and queueCheck.kind == JObject and hasPreRecorded:
    let observedAt = strValue(queueCheck, "observedAt")
    if observedAt.isSome:
      let qMs = rfc3339Millis(observedAt.get())
      if qMs.isSome and qMs.get() > preRecordedMs:
        problems.add("queueOccupancyCheck.observedAt: must not be later than" &
                     " preActivation.recordedAt")
  let snapshot = field(pre, "snapshot")
  if snapshot.isNil or snapshot.kind != JObject:
    problems.add("preActivation.snapshot: must be a JSON object")
    return
  let sha = strValue(pre, "snapshotSha256")
  if sha.isNone or not isSha256Hex(sha.get()):
    problems.add("preActivation.snapshotSha256: 64-char lowercase hex required")
  elif sha.get() != snapshotDigest(snapshot):
    problems.add("preActivation.snapshotSha256: does not match the embedded" &
                 " snapshot")
  let policySha = strValue(pre, "policySha256")
  let actualPolicy = policyDigest(snapshot)
  if policySha.isNone or not isSha256Hex(policySha.get()):
    problems.add("preActivation.policySha256: 64-char lowercase hex required")
  elif actualPolicy.len == 0:
    problems.add("preActivation.snapshot: missing a required policy field")
  elif policySha.get() != actualPolicy:
    problems.add("preActivation.policySha256: does not match the embedded" &
                 " snapshot")
  else:
    prePolicySha = actualPolicy
  if rulesetId.isSome and rulesetName.isSome:
    problems.add(validateSnapshotShape(snapshot, rulesetId.get(),
                                       rulesetName.get(), "preActivation"))
  let bypassActors = field(snapshot, "bypass_actors")
  if not bypassActors.isNil and bypassActors.kind == JArray and
      bypassActors.len != 0:
    problems.add("preActivation.snapshot.bypass_actors: must be [] before" &
                 " activation")
  let canBypass = strValue(snapshot, "current_user_can_bypass")
  if canBypass.isNone or canBypass.get() != "never":
    problems.add("preActivation.snapshot.current_user_can_bypass: must be never")

func validateRestoration(doc: JsonNode; spec: ActorSpec;
                         prePolicySha: string; preRecordedMs: int64;
                         hasPreRecorded: bool): seq[string] {.raises: [].} =
  ## Pure: the post-restore completion of a window record.
  let restoration = field(doc, "restoration")
  if restoration.isNil or restoration.kind != JObject:
    return @["restoration: must be a JSON object"]
  let restoredAt = strValue(restoration, "restoredAt")
  if restoredAt.isNone:
    result.add("restoration.restoredAt: RFC 3339 timestamp required")
  else:
    let ms = rfc3339Millis(restoredAt.get())
    if ms.isNone:
      result.add("restoration.restoredAt: RFC 3339 timestamp required")
    elif hasPreRecorded and ms.get() < preRecordedMs:
      result.add("restoration.restoredAt: must not be earlier than" &
                 " preActivation.recordedAt")
  let openVersion = intValue(restoration, "openVersionId")
  let closeVersion = intValue(restoration, "closeVersionId")
  if openVersion.isNone or openVersion.get() <= 0:
    result.add("restoration.openVersionId: positive integer required")
  if closeVersion.isNone or closeVersion.get() <= 0:
    result.add("restoration.closeVersionId: positive integer required")
  if openVersion.isSome and closeVersion.isSome and
      openVersion.get() > 0 and closeVersion.get() > 0 and
      closeVersion.get() <= openVersion.get():
    result.add("restoration.closeVersionId: must be greater than openVersionId")
  let rulesetId = intValue(doc, "rulesetId")
  let rulesetName = strValue(doc, "rulesetName")
  # activation readback: the bypass must actually be present with the actor
  let act = field(restoration, "activationReadback")
  if act.isNil or act.kind != JObject:
    result.add("restoration.activationReadback: must be a JSON object")
  else:
    result.add(readbackDigestProblems(act, "restoration.activationReadback",
                                      prePolicySha))
    let snapshot = field(act, "snapshot")
    if not snapshot.isNil and snapshot.kind == JObject:
      if rulesetId.isSome and rulesetName.isSome:
        result.add(validateSnapshotShape(snapshot, rulesetId.get(),
                                         rulesetName.get(),
                                         "restoration.activationReadback"))
      let actors = field(snapshot, "bypass_actors")
      if not actors.isNil and actors.kind == JArray:
        if actors.len != 1:
          result.add("restoration.activationReadback.snapshot.bypass_actors:" &
                     " expected exactly one declared bypass actor")
        elif not bypassActorMatches(actors[0], spec):
          result.add("restoration.activationReadback.snapshot.bypass_actors:" &
                     " does not match the declared actor tuple")
  # post-restore readback: bypass_actors must be [] and never can bypass
  let post = field(restoration, "postRestoreReadback")
  if post.isNil or post.kind != JObject:
    result.add("restoration.postRestoreReadback: must be a JSON object")
  else:
    result.add(readbackDigestProblems(post, "restoration.postRestoreReadback",
                                      prePolicySha))
    let snapshot = field(post, "snapshot")
    if not snapshot.isNil and snapshot.kind == JObject:
      if rulesetId.isSome and rulesetName.isSome:
        result.add(validateSnapshotShape(snapshot, rulesetId.get(),
                                         rulesetName.get(),
                                         "restoration.postRestoreReadback"))
      let actors = field(snapshot, "bypass_actors")
      if not actors.isNil and actors.kind == JArray and actors.len != 0:
        result.add("restoration.postRestoreReadback.snapshot.bypass_actors:" &
                   " must be [] after restore")
      let canBypass = strValue(snapshot, "current_user_can_bypass")
      if canBypass.isNone or canBypass.get() != "never":
        result.add("restoration.postRestoreReadback.snapshot" &
                   ".current_user_can_bypass: must be never after restore")

func validateRecord*(doc: JsonNode; requireRestored = true): seq[string]
    {.raises: [].} =
  ## Pure: the single fail-closed validator for a window record.
  if doc.isNil or doc.kind != JObject:
    return @["record: must be a JSON object"]
  let phase = strValue(doc, "phase")
  if phase.isNone or phase.get() notin [PhasePre, PhaseRestored]:
    result.add("phase: expected " & PhasePre & " or " & PhaseRestored)
  var spec: ActorSpec
  var prePolicySha = ""
  var preRecordedMs = 0'i64
  var hasPreRecorded = false
  validatePrePart(doc, result, spec, prePolicySha, preRecordedMs,
                  hasPreRecorded)
  if phase.isSome and phase.get() == PhasePre:
    if not field(doc, "restoration").isNil:
      result.add("restoration: must be absent while phase is " & PhasePre)
    if requireRestored:
      result.add("phase: record is not restored (window is still open)")
  elif phase.isSome and phase.get() == PhaseRestored:
    result.add(validateRestoration(doc, spec, prePolicySha, preRecordedMs,
                                   hasPreRecorded))

func validatePreRecord*(doc: JsonNode): seq[string] {.raises: [].} =
  ## Pure: a pre-activation record must be valid and in the pre phase.
  result = validateRecord(doc, requireRestored = false)
  if doc.isNil or doc.kind != JObject:
    return
  let phase = strValue(doc, "phase")
  if phase.isSome and phase.get() != PhasePre:
    result.add("phase: expected " & PhasePre)

func validateRestoredRecord*(doc: JsonNode): seq[string] {.raises: [].} =
  ## Pure: a restored record must be complete and valid.
  result = validateRecord(doc, requireRestored = true)

func buildPreRecord*(preSnapshot: JsonNode; actorType: string;
                     actorId: Option[int64]; bypassMode: string;
                     expectedMergeSha: string; queueCheck: JsonNode;
                     recordedAt: string): BuildResult {.raises: [].} =
  ## Pure: validate the pre-activation inputs and build the phase
  ## pre_activation record. Fails closed (ok=false, record=nil) on any
  ## precondition failure.
  let spec = ActorSpec(actorType: actorType, actorId: actorId,
                       bypassMode: bypassMode)
  result.problems.add(validateActorTuple(spec, "actor"))
  if not isSha40(expectedMergeSha):
    result.problems.add("expectedMergeSha: lowercase 40-hex commit SHA required")
  if rfc3339Millis(recordedAt).isNone:
    result.problems.add("preActivation.recordedAt: RFC 3339 timestamp required")
  result.problems.add(validateQueueCheck(queueCheck))
  if preSnapshot.isNil or preSnapshot.kind != JObject:
    result.problems.add("preActivation.snapshot: must be a JSON object")
    return
  let rulesetId = intValue(preSnapshot, "id")
  let rulesetName = strValue(preSnapshot, "name")
  if rulesetId.isNone or rulesetId.get() <= 0:
    result.problems.add("rulesetId: positive integer id required in snapshot")
  if rulesetName.isNone or rulesetName.get().len == 0:
    result.problems.add("rulesetName: non-empty name required in snapshot")
  if rulesetId.isSome and rulesetName.isSome:
    result.problems.add(validateSnapshotShape(preSnapshot, rulesetId.get(),
                                              rulesetName.get(),
                                              "preActivation"))
  let actors = field(preSnapshot, "bypass_actors")
  if not actors.isNil and actors.kind == JArray and actors.len != 0:
    result.problems.add("preActivation.snapshot.bypass_actors: must be []" &
                        " before activation")
  let canBypass = strValue(preSnapshot, "current_user_can_bypass")
  if canBypass.isNone or canBypass.get() != "never":
    result.problems.add("preActivation.snapshot.current_user_can_bypass:" &
                        " must be never")
  let policy = policyDigest(preSnapshot)
  if policy.len == 0:
    result.problems.add("preActivation.snapshot: missing a required policy field")
  # queue observation must not postdate the record timestamp
  if not queueCheck.isNil and queueCheck.kind == JObject:
    let observedAt = strValue(queueCheck, "observedAt")
    if observedAt.isSome:
      let qMs = rfc3339Millis(observedAt.get())
      let rMs = rfc3339Millis(recordedAt)
      if qMs.isSome and rMs.isSome and qMs.get() > rMs.get():
        result.problems.add("queueOccupancyCheck.observedAt: must not be" &
                            " later than preActivation.recordedAt")
  if result.problems.len > 0 or rulesetId.isNone or rulesetName.isNone:
    return
  var record = newJObject()
  record["schema"] = newJString(RecordSchema)
  record["phase"] = newJString(PhasePre)
  record["windowId"] = newJString($rulesetId.get() & "-" & expectedMergeSha)
  record["rulesetId"] = newJInt(rulesetId.get())
  record["rulesetName"] = newJString(rulesetName.get())
  record["actor"] = canonicalActor(actorType, actorId, bypassMode)
  record["expectedMergeSha"] = newJString(expectedMergeSha)
  record["queueOccupancyCheck"] = canonicalQueueCheck(queueCheck)
  var pre = newJObject()
  pre["recordedAt"] = newJString(recordedAt)
  pre["snapshot"] = preSnapshot.copy()
  pre["snapshotSha256"] = newJString(snapshotDigest(preSnapshot))
  pre["policySha256"] = newJString(policy)
  record["preActivation"] = pre
  let recheck = validatePreRecord(record)
  if recheck.len > 0:
    result.problems = recheck
    return
  result.ok = true
  result.record = record

func readbackObject(snapshot: JsonNode): JsonNode {.raises: [].} =
  result = newJObject()
  result["snapshot"] = snapshot.copy()
  result["snapshotSha256"] = newJString(snapshotDigest(snapshot))
  result["policySha256"] = newJString(policyDigest(snapshot))

func completeRecord*(preRecord: JsonNode; openVersionId, closeVersionId: int64;
                     activationReadback, postRestoreReadback: JsonNode;
                     restoredAt: string): BuildResult {.raises: [].} =
  ## Pure: validate a pre_activation record plus the activation readback,
  ## post-restore readback, version ids and timestamp, and emit the restored
  ## record. Fails closed on any mismatch.
  if preRecord.isNil or preRecord.kind != JObject:
    result.problems.add("record: must be a JSON object")
    return
  let phase = strValue(preRecord, "phase")
  if phase.isNone or phase.get() != PhasePre:
    result.problems.add("phase: complete requires a " & PhasePre & " record")
  result.problems.add(validatePreRecord(preRecord))
  if activationReadback.isNil or activationReadback.kind != JObject:
    result.problems.add("restoration.activationReadback: must be a JSON object")
  if postRestoreReadback.isNil or postRestoreReadback.kind != JObject:
    result.problems.add("restoration.postRestoreReadback: must be a JSON object")
  if result.problems.len > 0:
    return
  var record = preRecord.copy()
  record["phase"] = newJString(PhaseRestored)
  var restoration = newJObject()
  restoration["restoredAt"] = newJString(restoredAt)
  restoration["openVersionId"] = newJInt(openVersionId)
  restoration["closeVersionId"] = newJInt(closeVersionId)
  restoration["activationReadback"] = readbackObject(activationReadback)
  restoration["postRestoreReadback"] = readbackObject(postRestoreReadback)
  record["restoration"] = restoration
  let problems = validateRestoredRecord(record)
  if problems.len > 0:
    result.problems = problems
    return
  result.ok = true
  result.record = record

func renderRecord*(record: JsonNode): string {.raises: [].} =
  ## Pure: deterministic record file bytes (fixed key order from the builder,
  ## two-space JSON indentation, trailing LF).
  pretty(record, indent = 2) & "\n"

# -- I/O boundary (the only effectful procs) --------------------------------

proc readText(path: string): string
    {.axiomEffect: IoEffect, raises: [CatchableError].} =
  readFile(path)

proc writeText(path, text: string)
    {.axiomEffect: IoEffect, raises: [CatchableError].} =
  let dir = parentDir(path)
  if dir.len > 0 and not dirExists(dir):
    createDir(dir)
  writeFile(path, text)

proc readJsonFile(path: string): JsonNode
    {.axiomEffect: IoEffect, raises: [CatchableError].} =
  parseJson(readText(path))

proc fail(msg: string)
    {.axiomEffect: IoEffect, noreturn, raises: [CatchableError].} =
  stderr.writeLine("ruleset_bypass_window_record: " & msg)
  quit(2)

proc usage()
    {.axiomEffect: IoEffect, noreturn, raises: [CatchableError].} =
  fail("usage: pre --ruleset <get.json> --actor-type <type>" &
       " [--actor-id <int|null>] --bypass-mode <always|pull_request>" &
       " --expected-merge-sha <40hex> --queue-check <queue_check.json>" &
       " --recorded-at <RFC3339> --out <record.json>" &
       " | complete --record <record.json> --open-version-id <int>" &
       " --close-version-id <int> --activation-readback <get.json>" &
       " --post-restore-readback <get.json> --restored-at <RFC3339>" &
       " [--out <record.json>]" &
       " | verify (--records <dir> | --record <file>) [--json]")

proc printProblems(problems: seq[string])
    {.axiomEffect: IoEffect, raises: [CatchableError].} =
  for p in problems:
    stderr.writeLine("  - " & p)

proc parsePositiveInt(text, label: string): int64
    {.raises: [CatchableError].} =
  try:
    result = parseBiggestInt(text).int64
  except ValueError:
    raise newException(ValueError, label & " is not an integer: " & text)
  if result <= 0:
    raise newException(ValueError, label & " must be positive: " & text)

proc runPre(args: seq[string])
    {.axiomEffect: IoEffect, raises: [CatchableError].} =
  var rulesetPath, actorType, actorIdText, bypassMode, expectedSha,
      queuePath, recordedAt, outPath = ""
  var actorIdSupplied = false
  var i = 0
  while i < args.len:
    if i + 1 >= args.len:
      usage()
    case args[i]
    of "--ruleset": rulesetPath = args[i + 1]; i += 2
    of "--actor-type": actorType = args[i + 1]; i += 2
    of "--actor-id": actorIdText = args[i + 1]; actorIdSupplied = true; i += 2
    of "--bypass-mode": bypassMode = args[i + 1]; i += 2
    of "--expected-merge-sha": expectedSha = args[i + 1]; i += 2
    of "--queue-check": queuePath = args[i + 1]; i += 2
    of "--recorded-at": recordedAt = args[i + 1]; i += 2
    of "--out": outPath = args[i + 1]; i += 2
    else: usage()
  if rulesetPath.len == 0 or actorType.len == 0 or bypassMode.len == 0 or
      expectedSha.len == 0 or queuePath.len == 0 or recordedAt.len == 0 or
      outPath.len == 0:
    usage()
  var actorId = none(int64)
  if actorIdSupplied and actorIdText != "null":
    try:
      actorId = some(parseBiggestInt(actorIdText).int64)
    except ValueError:
      fail("--actor-id is not an integer or null: " & actorIdText)
  let snapshot = readJsonFile(rulesetPath)
  let queueCheck = readJsonFile(queuePath)
  let built = buildPreRecord(snapshot, actorType, actorId, bypassMode,
                             expectedSha, queueCheck, recordedAt)
  if not built.ok:
    stderr.writeLine("ruleset_bypass_window_record: PRE-ACTIVATION REJECTED" &
                     " (record not written)")
    printProblems(built.problems)
    quit(1)
  if fileExists(outPath):
    fail("refusing to overwrite an existing record: " & outPath)
  writeText(outPath, renderRecord(built.record))
  echo "ruleset_bypass_window_record: PRE-ACTIVATION RECORD WRITTEN"
  echo "  path: ", outPath
  echo "  windowId: ", built.record["windowId"].getStr()
  echo "  expectedMergeSha: ", expectedSha
  echo "  policySha256: ", built.record["preActivation"]["policySha256"].getStr()

proc runComplete(args: seq[string])
    {.axiomEffect: IoEffect, raises: [CatchableError].} =
  var recordPath, actPath, postPath, restoredAt, outPath = ""
  var openVerText, closeVerText = ""
  var i = 0
  while i < args.len:
    if i + 1 >= args.len:
      usage()
    case args[i]
    of "--record": recordPath = args[i + 1]; i += 2
    of "--open-version-id": openVerText = args[i + 1]; i += 2
    of "--close-version-id": closeVerText = args[i + 1]; i += 2
    of "--activation-readback": actPath = args[i + 1]; i += 2
    of "--post-restore-readback": postPath = args[i + 1]; i += 2
    of "--restored-at": restoredAt = args[i + 1]; i += 2
    of "--out": outPath = args[i + 1]; i += 2
    else: usage()
  if recordPath.len == 0 or openVerText.len == 0 or closeVerText.len == 0 or
      actPath.len == 0 or postPath.len == 0 or restoredAt.len == 0:
    usage()
  var openVer, closeVer: int64
  try:
    openVer = parsePositiveInt(openVerText, "--open-version-id")
    closeVer = parsePositiveInt(closeVerText, "--close-version-id")
  except ValueError as e:
    fail(e.msg)
  let preRecord = readJsonFile(recordPath)
  let act = readJsonFile(actPath)
  let post = readJsonFile(postPath)
  let completed = completeRecord(preRecord, openVer, closeVer, act, post,
                                 restoredAt)
  if not completed.ok:
    stderr.writeLine("ruleset_bypass_window_record: RESTORE RECORD REJECTED" &
                     " (record left unchanged)")
    printProblems(completed.problems)
    quit(1)
  let target = if outPath.len > 0: outPath else: recordPath
  writeText(target, renderRecord(completed.record))
  echo "ruleset_bypass_window_record: RESTORED RECORD WRITTEN"
  echo "  path: ", target
  echo "  windowId: ", completed.record["windowId"].getStr()
  echo "  openVersionId: ", $openVer
  echo "  closeVersionId: ", $closeVer

proc verifyFile(path: string): VerifyResult
    {.axiomEffect: IoEffect, raises: [CatchableError].} =
  result.path = path
  var doc: JsonNode
  try:
    doc = parseJson(readText(path))
  except CatchableError as e:
    result.ok = false
    result.problems = @["JSON parse error: " & e.msg]
    return
  result.phase = if strValue(doc, "phase").isSome: strValue(doc, "phase").get()
                 else: ""
  result.problems = validateRestoredRecord(doc)
  result.ok = result.problems.len == 0

proc runVerify(args: seq[string])
    {.axiomEffect: IoEffect, raises: [CatchableError].} =
  var recordsDir, recordPath = ""
  var asJson = false
  var i = 0
  while i < args.len:
    if args[i] == "--json":
      asJson = true
      inc i
      continue
    if i + 1 >= args.len:
      usage()
    case args[i]
    of "--records": recordsDir = args[i + 1]; i += 2
    of "--record": recordPath = args[i + 1]; i += 2
    else: usage()
  if (recordsDir.len == 0) == (recordPath.len == 0):
    usage()
  var files: seq[string] = @[]
  if recordPath.len > 0:
    if not fileExists(recordPath):
      fail("record not found: " & recordPath)
    files.add(recordPath)
  else:
    if not dirExists(recordsDir):
      fail("records directory not found: " & recordsDir)
    for kind, path in walkDir(recordsDir):
      if kind == pcFile and path.endsWith(".json"):
        files.add(path)
    files.sort()
  var results: seq[VerifyResult] = @[]
  var findings = 0
  for path in files:
    let res = verifyFile(path)
    var problems = res.problems
    if recordsDir.len > 0 and fileExists(path):
      var docOk = true
      var doc: JsonNode
      try:
        doc = parseJson(readText(path))
      except CatchableError as e:
        docOk = false
      if docOk:
        let wid = strValue(doc, "windowId")
        if wid.isSome and wid.get().len > 0 and
            extractFilename(path) != wid.get() & ".json":
          problems.add("filename: expected " & wid.get() & ".json")
      if problems.len == 0:
        results.add(VerifyResult(path: path, ok: true, phase: res.phase,
                                 problems: @[]))
        continue
      results.add(VerifyResult(path: path, ok: false, phase: res.phase,
                               problems: problems))
      inc findings
      continue
    if res.ok:
      results.add(res)
    else:
      results.add(res)
      inc findings
  if asJson:
    var arr = newJArray()
    for r in results:
      var probs = newJArray()
      for p in r.problems:
        probs.add(newJString(p))
      var item = newJObject()
      item["path"] = newJString(r.path)
      item["ok"] = newJBool(r.ok)
      item["phase"] = newJString(r.phase)
      item["problems"] = probs
      arr.add(item)
    var report = newJObject()
    report["schemaVersion"] = newJString("axiom.ruleset-bypass-window-verify.v1")
    report["records"] = newJInt(files.len)
    report["passed"] = newJInt(files.len - findings)
    report["findings"] = newJInt(findings)
    report["results"] = arr
    stdout.write(pretty(report, indent = 2) & "\n")
  else:
    echo "ruleset_bypass_window_record: window record verify"
    echo "  records: ", files.len
    for r in results:
      if r.ok:
        echo "  PASS ", r.path, " phase=", r.phase
      else:
        echo "  FINDING ", r.path
        for p in r.problems:
          echo "    - ", p
    echo "  summary: records=", files.len, " passed=", files.len - findings,
         " findings=", findings
  if findings > 0:
    quit(1)

proc main() {.axiomEffect: IoEffect, raises: [].} =
  try:
    let args = commandLineParams()
    if args.len == 0:
      usage()
    case args[0]
    of "pre": runPre(args[1 .. ^1])
    of "complete": runComplete(args[1 .. ^1])
    of "verify": runVerify(args[1 .. ^1])
    else: usage()
  except CatchableError as e:
    try:
      fail(e.msg)
    except CatchableError:
      quit(2)

when isMainModule:
  main()
