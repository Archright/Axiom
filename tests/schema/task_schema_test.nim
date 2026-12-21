## task_schema_test.nim — Tests for core/schema/task_schema.
##
## Run: nim c -r tests/schema/task_schema_test.nim

import std/[unittest, json, tables, strutils]
import core/schema/task_schema
import core/types/results

# ---------------------------------------------------------------------------
# Serialization and helper codecs (moved out of product schema surface)
# ---------------------------------------------------------------------------

func initTaskId(s: string): TaskId {.inline.} =
  ## Canonical constructor for TaskId.
  TaskId(s)

func initTaskSpec(id: TaskId, title: string, description: string = ""): TaskSpec =
  ## Construct a TaskSpec with defaults for optional fields.
  TaskSpec(
    id: id,
    title: title,
    description: description,
    state: tsPending,
    deps: @[],
    resourceClass: rcDefault,
    costWeight: 1.0,
    blockedBy: @[],
    metadata: initTable[string, string](),
    timeoutMinutes: 0
  )

func defaultDagConfig(): DagConfig =
  ## Default DAG configuration: 4 concurrent tasks, 30-minute global timeout.
  DagConfig(maxConcurrency: 4, globalTimeoutMinutes: 30)

func defaultShadowTolerance(): ShadowTolerance =
  ## Default shadow tolerance: 5% max diff, no auto-promote, 3 retries.
  ShadowTolerance(
    maxDiffPercent: 5.0,
    autoPromote: false,
    retryBudget: 3,
    promotionThreshold: 0.95,
    windowSize: 100,
    minSuccessRate: 0.9
  )

func taskStateToStr(s: TaskState): string {.noSideEffect.} =
  case s
  of tsPending:   "pending"
  of tsRunning:   "running"
  of tsCompleted: "completed"
  of tsFailed:    "failed"
  of tsBlocked:   "blocked"
  of tsSkipped:   "skipped"

func taskStateFromStr(s: string): Result[TaskState, string] {.noSideEffect.} =
  case s
  of "pending":   ok(tsPending)
  of "running":   ok(tsRunning)
  of "completed": ok(tsCompleted)
  of "failed":    ok(tsFailed)
  of "blocked":   ok(tsBlocked)
  of "skipped":   ok(tsSkipped)
  else: err("Unknown TaskState: " & s)

func `%`(s: TaskState): JsonNode {.noSideEffect.} =
  %(taskStateToStr(s))

func resourceClassToStr(rc: ResourceClass): string {.noSideEffect.} =
  case rc
  of rcDefault:    "default"
  of rcPrivileged: "privileged"

func resourceClassFromStr(s: string): Result[ResourceClass, string] {.noSideEffect.} =
  case s
  of "default":    ok(rcDefault)
  of "privileged": ok(rcPrivileged)
  else: err("Unknown ResourceClass: " & s)

func `%`(rc: ResourceClass): JsonNode {.noSideEffect.} =
  %(resourceClassToStr(rc))

func `%`(id: TaskId): JsonNode {.noSideEffect.} =
  %(string(id))

func fromJson(node: JsonNode, _: typedesc[TaskId]): Result[TaskId, string] {.noSideEffect.} =
  if node.kind == JString:
    ok(TaskId(node.getStr()))
  else:
    err("Expected JString for TaskId, got " & $node.kind)

func `%`(spec: TaskSpec): JsonNode {.noSideEffect.} =
  %*{
    "id": spec.id,
    "title": spec.title,
    "description": spec.description,
    "state": spec.state,
    "deps": spec.deps,
    "resourceClass": spec.resourceClass,
    "costWeight": spec.costWeight,
    "blockedBy": spec.blockedBy,
    "metadata": spec.metadata,
    "timeoutMinutes": spec.timeoutMinutes
  }

func fromJson(node: JsonNode, _: typedesc[TaskState]): Result[TaskState, string] {.noSideEffect.} =
  if node.kind == JString:
    taskStateFromStr(node.getStr())
  else:
    err("Expected JString for TaskState, got " & $node.kind)

func fromJson(node: JsonNode, _: typedesc[ResourceClass]): Result[ResourceClass, string] {.noSideEffect.} =
  if node.kind == JString:
    resourceClassFromStr(node.getStr())
  else:
    err("Expected JString for ResourceClass, got " & $node.kind)

func fromJson(node: JsonNode, _: typedesc[TaskSpec]): Result[TaskSpec, string] {.noSideEffect.} =
  ## Deserialize a JsonNode into a TaskSpec.
  ## Required fields: id, title, description, state.
  ## Optional fields use defaults (deps=@[], rcDefault, costWeight=1.0, etc.).
  if node.kind != JObject:
    return err("Expected JObject for TaskSpec, got " & $node.kind)

  # -- Required: id --
  let idNode = node{"id"}
  if idNode.isNil:
    return err("TaskSpec missing required field: id")
  let idRes = fromJson(idNode, TaskId)
  if idRes.isErr:
    return err("TaskSpec.id: " & idRes.error)

  # -- Required: title --
  let titleNode = node{"title"}
  if titleNode.isNil or titleNode.kind != JString:
    return err("TaskSpec missing or invalid field: title")

  # -- Required: description --
  let descNode = node{"description"}
  if descNode.isNil or descNode.kind != JString:
    return err("TaskSpec missing or invalid field: description")

  # -- Required: state --
  let stateNode = node{"state"}
  if stateNode.isNil:
    return err("TaskSpec missing required field: state")
  let stateRes = fromJson(stateNode, TaskState)
  if stateRes.isErr:
    return err("TaskSpec.state: " & stateRes.error)

  # -- Optional: deps (default: @[]) --
  var deps: seq[TaskId]
  let depsNode = node{"deps"}
  if not depsNode.isNil:
    if depsNode.kind != JArray:
      return err("TaskSpec.deps must be an array")
    for item in depsNode:
      let dRes = fromJson(item, TaskId)
      if dRes.isErr:
        return err("TaskSpec.deps entry: " & dRes.error)
      deps.add(dRes.get())

  # -- Optional: resourceClass (default: rcDefault) --
  var rc = rcDefault
  let rcNode = node{"resourceClass"}
  if not rcNode.isNil:
    let rcRes = fromJson(rcNode, ResourceClass)
    if rcRes.isErr:
      return err("TaskSpec.resourceClass: " & rcRes.error)
    rc = rcRes.get()

  # -- Optional: costWeight (default: 1.0) --
  var cw = 1.0
  let cwNode = node{"costWeight"}
  if not cwNode.isNil:
    case cwNode.kind
    of JFloat: cw = cwNode.getFloat()
    of JInt:   cw = float(cwNode.getInt())
    else:      return err("TaskSpec.costWeight must be a number")

  # -- Optional: blockedBy (default: @[]) --
  var blocked: seq[TaskId]
  let blockedNode = node{"blockedBy"}
  if not blockedNode.isNil:
    if blockedNode.kind != JArray:
      return err("TaskSpec.blockedBy must be an array")
    for item in blockedNode:
      let bRes = fromJson(item, TaskId)
      if bRes.isErr:
        return err("TaskSpec.blockedBy entry: " & bRes.error)
      blocked.add(bRes.get())

  # -- Optional: metadata (default: empty table) --
  var meta: Table[string, string]
  let metaNode = node{"metadata"}
  if not metaNode.isNil:
    if metaNode.kind != JObject:
      return err("TaskSpec.metadata must be an object")
    for k, v in metaNode:
      if v.kind != JString:
        return err("TaskSpec.metadata[" & k & "] must be a string")
      meta[k] = v.getStr()

  # -- Optional: timeoutMinutes (default: 0) --
  var tm = 0
  let tmNode = node{"timeoutMinutes"}
  if not tmNode.isNil:
    if tmNode.kind == JInt:
      tm = tmNode.getInt()
    else:
      return err("TaskSpec.timeoutMinutes must be an integer")

  ok(TaskSpec(
    id: idRes.get(),
    title: titleNode.getStr(),
    description: descNode.getStr(),
    state: stateRes.get(),
    deps: deps,
    resourceClass: rc,
    costWeight: cw,
    blockedBy: blocked,
    metadata: meta,
    timeoutMinutes: tm
  ))

func `%`(cfg: DagConfig): JsonNode {.noSideEffect.} =
  %*{
    "maxConcurrency": cfg.maxConcurrency,
    "resourceLimits": cfg.resourceLimits,
    "globalTimeoutMinutes": cfg.globalTimeoutMinutes
  }

func fromJson(node: JsonNode, _: typedesc[DagConfig]): Result[DagConfig, string] {.noSideEffect.} =
  ## Deserialize a JsonNode into a DagConfig.
  ## Required fields: maxConcurrency, globalTimeoutMinutes.
  ## Optional: resourceLimits (default: empty table).
  if node.kind != JObject:
    return err("Expected JObject for DagConfig, got " & $node.kind)

  # -- Required: maxConcurrency --
  let mcNode = node{"maxConcurrency"}
  if mcNode.isNil or mcNode.kind != JInt:
    return err("DagConfig missing or invalid field: maxConcurrency")

  # -- Required: globalTimeoutMinutes --
  let gtNode = node{"globalTimeoutMinutes"}
  if gtNode.isNil or gtNode.kind != JInt:
    return err("DagConfig missing or invalid field: globalTimeoutMinutes")

  # -- Optional: resourceLimits (default: empty table) --
  var limits: Table[string, int]
  let rlNode = node{"resourceLimits"}
  if not rlNode.isNil:
    if rlNode.kind != JObject:
      return err("DagConfig.resourceLimits must be an object")
    for k, v in rlNode:
      if v.kind != JInt:
        return err("DagConfig.resourceLimits[" & k & "] must be an integer")
      limits[k] = v.getInt()

  ok(DagConfig(
    maxConcurrency: mcNode.getInt(),
    resourceLimits: limits,
    globalTimeoutMinutes: gtNode.getInt()
  ))

func `%`(st: ShadowTolerance): JsonNode {.noSideEffect.} =
  %*{
    "maxDiffPercent": st.maxDiffPercent,
    "autoPromote": st.autoPromote,
    "retryBudget": st.retryBudget,
    "promotionThreshold": st.promotionThreshold,
    "windowSize": st.windowSize,
    "minSuccessRate": st.minSuccessRate
  }

func fromJson(node: JsonNode, _: typedesc[ShadowTolerance]): Result[ShadowTolerance, string] {.noSideEffect.} =
  ## Deserialize a JsonNode into a ShadowTolerance.
  ## Required fields: maxDiffPercent, autoPromote, retryBudget.
  ## Optional fields: promotionThreshold (0.95), windowSize (100), minSuccessRate (0.9).
  if node.kind != JObject:
    return err("Expected JObject for ShadowTolerance, got " & $node.kind)

  # -- Required: maxDiffPercent --
  let mdpNode = node{"maxDiffPercent"}
  if mdpNode.isNil:
    return err("ShadowTolerance missing required field: maxDiffPercent")
  var mdp: float
  case mdpNode.kind
  of JFloat: mdp = mdpNode.getFloat()
  of JInt:   mdp = float(mdpNode.getInt())
  else:      return err("ShadowTolerance.maxDiffPercent must be a number")

  # -- Required: autoPromote --
  let apNode = node{"autoPromote"}
  if apNode.isNil or apNode.kind != JBool:
    return err("ShadowTolerance missing or invalid field: autoPromote")

  # -- Required: retryBudget --
  let rbNode = node{"retryBudget"}
  if rbNode.isNil or rbNode.kind != JInt:
    return err("ShadowTolerance missing or invalid field: retryBudget")

  # -- Optional: promotionThreshold (default 0.95) --
  var pt = 0.95
  let ptNode = node{"promotionThreshold"}
  if not ptNode.isNil:
    case ptNode.kind
    of JFloat: pt = ptNode.getFloat()
    of JInt:   pt = float(ptNode.getInt())
    else:      return err("ShadowTolerance.promotionThreshold must be a number")

  # -- Optional: windowSize (default 100) --
  var ws = 100
  let wsNode = node{"windowSize"}
  if not wsNode.isNil:
    if wsNode.kind == JInt:
      ws = wsNode.getInt()
    else:
      return err("ShadowTolerance.windowSize must be an integer")

  # -- Optional: minSuccessRate (default 0.9) --
  var msr = 0.9
  let msrNode = node{"minSuccessRate"}
  if not msrNode.isNil:
    case msrNode.kind
    of JFloat: msr = msrNode.getFloat()
    of JInt:   msr = float(msrNode.getInt())
    else:      return err("ShadowTolerance.minSuccessRate must be a number")

  ok(ShadowTolerance(
    maxDiffPercent: mdp,
    autoPromote: apNode.getBool(),
    retryBudget: rbNode.getInt(),
    promotionThreshold: pt,
    windowSize: ws,
    minSuccessRate: msr
  ))

func toJson(id: TaskId): JsonNode {.noSideEffect.} =
  ## Serialize a TaskId to JSON.
  %(id)

func toJson(state: TaskState): JsonNode {.noSideEffect.} =
  ## Serialize a TaskState to JSON.
  %(state)

func toJson(rc: ResourceClass): JsonNode {.noSideEffect.} =
  ## Serialize a ResourceClass to JSON.
  %(rc)

func toJson(spec: TaskSpec): JsonNode {.noSideEffect.} =
  ## Serialize a TaskSpec to JSON.
  %(spec)

func toJson(cfg: DagConfig): JsonNode {.noSideEffect.} =
  ## Serialize a DagConfig to JSON.
  %(cfg)

func toJson(st: ShadowTolerance): JsonNode {.noSideEffect.} =
  ## Serialize a ShadowTolerance to JSON.
  %(st)

func taskSpecFromJson(node: JsonNode): Result[TaskSpec, string] {.noSideEffect.} =
  ## Deserialize a JsonNode into a TaskSpec (named alias).
  fromJson(node, TaskSpec)

func dagConfigFromJson(node: JsonNode): Result[DagConfig, string] {.noSideEffect.} =
  ## Deserialize a JsonNode into a DagConfig (named alias).
  fromJson(node, DagConfig)

func shadowToleranceFromJson(node: JsonNode): Result[ShadowTolerance, string] {.noSideEffect.} =
  ## Deserialize a JsonNode into a ShadowTolerance (named alias).
  fromJson(node, ShadowTolerance)

func validateTaskSpec(spec: TaskSpec): seq[string] {.noSideEffect.} =
  ## Validate a TaskSpec invariants. Returns a seq of error strings.
  ## Empty seq means the spec is valid.
  result = @[]

  if spec.id.isEmpty:
    result.add("TaskSpec.id must not be empty")

  if spec.title.len == 0:
    result.add("TaskSpec.title must not be empty")

  if spec.description.len == 0:
    result.add("TaskSpec.description must not be empty")

  if spec.costWeight <= 0.0:
    result.add("TaskSpec.costWeight must be positive")

  if spec.timeoutMinutes <= 0:
    result.add("TaskSpec.timeoutMinutes must be positive")

  # Self-dependency check
  for dep in spec.deps:
    if dep == spec.id:
      result.add("TaskSpec must not depend on itself (self-dependency on " & $dep & ")")
      break


# ─────────────────────────────────────────────────────────────────────────────
# TaskId
# ─────────────────────────────────────────────────────────────────────────────

suite "TaskId":
  test "toTaskId wraps string":
    let id = toTaskId("task-001")
    check $id == "task-001"
    check string(id) == "task-001"

  test "initTaskId wraps string":
    let id = initTaskId("task-002")
    check $id == "task-002"
    check string(id) == "task-002"

  test "equality is structural":
    check toTaskId("a") == toTaskId("a")
    check toTaskId("a") != toTaskId("b")

  test "isEmpty detects blank ids":
    check toTaskId("").isEmpty
    check not toTaskId("x").isEmpty

  test "< operator is lexicographic":
    check toTaskId("a") < toTaskId("b")
    check not (toTaskId("b") < toTaskId("a"))
    check not (toTaskId("a") < toTaskId("a"))

# ─────────────────────────────────────────────────────────────────────────────
# TaskState
# ─────────────────────────────────────────────────────────────────────────────

suite "TaskState serialization":
  test "all states round-trip":
    let states = [tsPending, tsRunning, tsCompleted, tsFailed, tsBlocked]
    for s in states:
      let str = taskStateToStr(s)
      let back = taskStateFromStr(str)
      check back.isOk
      check back.get() == s

  test "invalid string returns error":
    check taskStateFromStr("bogus").isErr

  test "json conversion produces JString":
    let node = %tsRunning
    check node.kind == JString
    check node.getStr() == "running"

# ─────────────────────────────────────────────────────────────────────────────
# ResourceClass
# ─────────────────────────────────────────────────────────────────────────────

suite "ResourceClass serialization":
  test "all values round-trip":
    let classes = [rcDefault, rcPrivileged]
    for rc in classes:
      let str = resourceClassToStr(rc)
      let back = resourceClassFromStr(str)
      check back.isOk
      check back.get() == rc

  test "invalid string returns error":
    check resourceClassFromStr("unknown").isErr

  test "json conversion produces JString":
    let node = %rcPrivileged
    check node.kind == JString
    check node.getStr() == "privileged"

# ─────────────────────────────────────────────────────────────────────────────
# initTaskSpec / default factories
# ─────────────────────────────────────────────────────────────────────────────

suite "initTaskSpec and defaults":
  test "initTaskSpec creates spec with defaults":
    let spec = initTaskSpec(initTaskId("t1"), "My Task", "A description")
    check spec.id == initTaskId("t1")
    check spec.title == "My Task"
    check spec.description == "A description"
    check spec.state == tsPending
    check spec.deps.len == 0
    check spec.resourceClass == rcDefault
    check spec.costWeight == 1.0
    check spec.blockedBy.len == 0
    check spec.metadata.len == 0
    check spec.timeoutMinutes == 0

  test "initTaskSpec with empty description":
    let spec = initTaskSpec(initTaskId("t2"), "Title Only")
    check spec.description == ""

  test "defaultDagConfig has expected values":
    let cfg = defaultDagConfig()
    check cfg.maxConcurrency == 4
    check cfg.globalTimeoutMinutes == 30
    check cfg.resourceLimits.len == 0

  test "defaultShadowTolerance has expected values":
    let st = defaultShadowTolerance()
    check st.maxDiffPercent == 5.0
    check st.autoPromote == false
    check st.retryBudget == 3

# ─────────────────────────────────────────────────────────────────────────────
# TaskSpec JSON round-trip
# ─────────────────────────────────────────────────────────────────────────────

suite "TaskSpec JSON round-trip":
  test "minimal spec (required fields only)":
    let spec = TaskSpec(
      id: toTaskId("t1"),
      title: "Test Task",
      description: "A test task",
      state: tsPending
    )
    let node = %spec
    let restored = fromJson(node, TaskSpec)
    check restored.isOk
    let r = restored.get()
    check r.id == toTaskId("t1")
    check r.title == "Test Task"
    check r.description == "A test task"
    check r.state == tsPending
    # Defaults
    check r.deps.len == 0
    check r.resourceClass == rcDefault
    check r.costWeight == 0.0  # Nim float default; fromJson default 1.0 only applies when key is absent
    check r.blockedBy.len == 0
    check r.metadata.len == 0
    check r.timeoutMinutes == 0

  test "full spec with all fields":
    var meta = initTable[string, string]()
    meta["env"] = "production"
    meta["region"] = "us-east-1"
    let spec = TaskSpec(
      id: toTaskId("t2"),
      title: "Deploy Service",
      description: "Rolling deploy",
      state: tsRunning,
      deps: @[toTaskId("t0"), toTaskId("t1")],
      resourceClass: rcPrivileged,
      costWeight: 2.5,
      blockedBy: @[toTaskId("t-block")],
      metadata: meta,
      timeoutMinutes: 30
    )
    let node = %spec
    let restored = fromJson(node, TaskSpec)
    check restored.isOk
    let r = restored.get()
    check r.id == toTaskId("t2")
    check r.state == tsRunning
    check r.deps.len == 2
    check r.deps[0] == toTaskId("t0")
    check r.deps[1] == toTaskId("t1")
    check r.resourceClass == rcPrivileged
    check r.costWeight == 2.5
    check r.blockedBy.len == 1
    check r.blockedBy[0] == toTaskId("t-block")
    check r.metadata["env"] == "production"
    check r.metadata["region"] == "us-east-1"
    check r.timeoutMinutes == 30

  test "json shape has expected keys":
    let spec = TaskSpec(
      id: toTaskId("t3"),
      title: "Shape Check",
      description: "Verify JSON keys",
      state: tsCompleted
    )
    let node = %spec
    check node.kind == JObject
    check node.hasKey("id")
    check node.hasKey("title")
    check node.hasKey("description")
    check node.hasKey("state")
    check node.hasKey("deps")
    check node.hasKey("resourceClass")
    check node.hasKey("costWeight")
    check node.hasKey("blockedBy")
    check node.hasKey("metadata")
    check node.hasKey("timeoutMinutes")

  test "fromJson rejects non-object":
    check fromJson(%"just a string", TaskSpec).isErr
    check fromJson(%123, TaskSpec).isErr

  test "fromJson rejects missing id":
    let node = %*{
      "title": "T",
      "description": "D",
      "state": "pending"
    }
    check fromJson(node, TaskSpec).isErr

  test "fromJson rejects invalid state":
    let node = %*{
      "id": "t1",
      "title": "T",
      "description": "D",
      "state": "not_a_state"
    }
    check fromJson(node, TaskSpec).isErr

  test "taskSpecFromJson round-trip":
    let spec = initTaskSpec(initTaskId("t-named"), "Named", "Named alias test")
    let node = toJson(spec)
    let restored = taskSpecFromJson(node)
    check restored.isOk
    check restored.get().id == initTaskId("t-named")
    check restored.get().title == "Named"

# ─────────────────────────────────────────────────────────────────────────────
# DagConfig JSON round-trip
# ─────────────────────────────────────────────────────────────────────────────

suite "DagConfig JSON round-trip":
  test "minimal config (no resourceLimits)":
    let cfg = DagConfig(
      maxConcurrency: 4,
      globalTimeoutMinutes: 120
    )
    let node = %cfg
    let restored = fromJson(node, DagConfig)
    check restored.isOk
    let r = restored.get()
    check r.maxConcurrency == 4
    check r.globalTimeoutMinutes == 120
    check r.resourceLimits.len == 0

  test "full config with resourceLimits":
    var limits = initTable[string, int]()
    limits["cpu"] = 8
    limits["memory"] = 16384
    limits["gpu"] = 2
    let cfg = DagConfig(
      maxConcurrency: 16,
      resourceLimits: limits,
      globalTimeoutMinutes: 60
    )
    let node = %cfg
    let restored = fromJson(node, DagConfig)
    check restored.isOk
    let r = restored.get()
    check r.maxConcurrency == 16
    check r.resourceLimits["cpu"] == 8
    check r.resourceLimits["memory"] == 16384
    check r.resourceLimits["gpu"] == 2
    check r.globalTimeoutMinutes == 60

  test "fromJson rejects non-object":
    check fromJson(%42, DagConfig).isErr

  test "fromJson rejects missing maxConcurrency":
    let node = %*{"globalTimeoutMinutes": 30}
    check fromJson(node, DagConfig).isErr

  test "fromJson rejects missing globalTimeoutMinutes":
    let node = %*{"maxConcurrency": 4}
    check fromJson(node, DagConfig).isErr

  test "dagConfigFromJson round-trip":
    let cfg = defaultDagConfig()
    let node = toJson(cfg)
    let restored = dagConfigFromJson(node)
    check restored.isOk
    check restored.get().maxConcurrency == 4

# ─────────────────────────────────────────────────────────────────────────────
# ShadowTolerance JSON round-trip
# ─────────────────────────────────────────────────────────────────────────────

suite "ShadowTolerance JSON round-trip":
  test "round-trip all fields":
    let st = ShadowTolerance(
      maxDiffPercent: 5.0,
      autoPromote: true,
      retryBudget: 3
    )
    let node = %st
    let restored = fromJson(node, ShadowTolerance)
    check restored.isOk
    let r = restored.get()
    check r.maxDiffPercent == 5.0
    check r.autoPromote == true
    check r.retryBudget == 3

  test "autoPromote false":
    let st = ShadowTolerance(
      maxDiffPercent: 0.0,
      autoPromote: false,
      retryBudget: 0
    )
    let node = %st
    let restored = fromJson(node, ShadowTolerance)
    check restored.isOk
    check restored.get().autoPromote == false

  test "fromJson rejects non-object":
    check fromJson(%true, ShadowTolerance).isErr

  test "fromJson rejects missing maxDiffPercent":
    let node = %*{"autoPromote": true, "retryBudget": 3}
    check fromJson(node, ShadowTolerance).isErr

  test "fromJson rejects missing autoPromote":
    let node = %*{"maxDiffPercent": 5.0, "retryBudget": 3}
    check fromJson(node, ShadowTolerance).isErr

  test "fromJson rejects missing retryBudget":
    let node = %*{"maxDiffPercent": 5.0, "autoPromote": true}
    check fromJson(node, ShadowTolerance).isErr

  test "shadowToleranceFromJson round-trip":
    let st = defaultShadowTolerance()
    let node = toJson(st)
    let restored = shadowToleranceFromJson(node)
    check restored.isOk
    check restored.get().retryBudget == 3

# ─────────────────────────────────────────────────────────────────────────────
# validateTaskSpec
# ─────────────────────────────────────────────────────────────────────────────

suite "validateTaskSpec":
  test "valid spec returns empty seq":
    let spec = TaskSpec(
      id: toTaskId("t1"),
      title: "Valid Task",
      description: "All fields present",
      state: tsPending,
      costWeight: 1.0,
      timeoutMinutes: 10
    )
    check validateTaskSpec(spec).len == 0

  test "empty id is invalid":
    let spec = TaskSpec(
      id: toTaskId(""),
      title: "T",
      description: "D",
      state: tsPending
    )
    let errors = validateTaskSpec(spec)
    check errors.len > 0
    check "id" in errors[0]

  test "empty title is invalid":
    let spec = TaskSpec(
      id: toTaskId("t1"),
      title: "",
      description: "D",
      state: tsPending
    )
    let errors = validateTaskSpec(spec)
    check errors.len > 0
    check "title" in errors[0]

  test "empty description is invalid":
    let spec = TaskSpec(
      id: toTaskId("t1"),
      title: "T",
      description: "",
      state: tsPending
    )
    let errors = validateTaskSpec(spec)
    check errors.len > 0
    check "description" in errors[0]

  test "negative costWeight is invalid":
    let spec = TaskSpec(
      id: toTaskId("t1"),
      title: "T",
      description: "D",
      state: tsPending,
      costWeight: -1.0
    )
    let errors = validateTaskSpec(spec)
    check errors.len > 0
    check "costWeight" in errors[0]

  test "zero costWeight is invalid":
    let spec = TaskSpec(
      id: toTaskId("t1"),
      title: "T",
      description: "D",
      state: tsPending,
      costWeight: 0.0
    )
    let errors = validateTaskSpec(spec)
    check errors.len > 0
    check "costWeight" in errors[0]

  test "negative timeoutMinutes is invalid":
    let spec = TaskSpec(
      id: toTaskId("t1"),
      title: "T",
      description: "D",
      state: tsPending,
      costWeight: 1.0,
      timeoutMinutes: -5
    )
    let errors = validateTaskSpec(spec)
    check errors.len > 0
    check "timeoutMinutes" in errors[0]

  test "zero timeoutMinutes is invalid":
    let spec = TaskSpec(
      id: toTaskId("t1"),
      title: "T",
      description: "D",
      state: tsPending,
      costWeight: 1.0,
      timeoutMinutes: 0
    )
    let errors = validateTaskSpec(spec)
    check errors.len > 0
    check "timeoutMinutes" in errors[0]

  test "self-dependency is invalid":
    let spec = TaskSpec(
      id: toTaskId("t1"),
      title: "T",
      description: "D",
      state: tsPending,
      deps: @[toTaskId("t2"), toTaskId("t1")],
      costWeight: 1.0,
      timeoutMinutes: 10
    )
    let errors = validateTaskSpec(spec)
    check errors.len > 0
    check "depend" in errors[0]

  test "multiple errors collected":
    let spec = TaskSpec(
      id: toTaskId(""),
      title: "",
      description: "",
      state: tsPending,
      costWeight: -1.0,
      timeoutMinutes: -1,
      deps: @[toTaskId("")]
    )
    let errors = validateTaskSpec(spec)
    # At minimum: id, title, description, costWeight, timeoutMinutes
    check errors.len >= 5

  test "valid spec with deps and metadata passes":
    var meta = initTable[string, string]()
    meta["key"] = "val"
    let spec = TaskSpec(
      id: toTaskId("t1"),
      title: "Task",
      description: "Desc",
      state: tsPending,
      deps: @[toTaskId("t0")],
      resourceClass: rcPrivileged,
      costWeight: 0.5,
      metadata: meta,
      timeoutMinutes: 10
    )
    check validateTaskSpec(spec).len == 0
