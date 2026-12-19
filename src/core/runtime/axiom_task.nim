## axiom_task.nim — Universal task interface for CLI, MCP, orchestrator.
##
## Unifies the 3-way type split (task_schema, task_dag, runner_common)
## behind a single concept + runtime types.
##
## Architecture: Runtime module in src/core/runtime/.
## Imports: std/*, core/types/results, core/schema/task_schema (SOC-compliant).

import core/trusted/layer_declaration
axiomLayer "domain"
# axiomIoBoundary
import std/[tables, times]
import core/trusted/axiom_pragmas
import core/types/results
import core/schema/task_schema
{.push raises: [].}

# ---------------------------------------------------------------------------
# Types
# ---------------------------------------------------------------------------

type
  IoExecutor* = proc(cmd: string, args: seq[string],
                      input: string = ""): Result[string, string] {.gcsafe, raises: [].}
    ## Abstract I/O executor — wraps subprocess calls behind a pure interface.

  RuntimeContext* = object
    ## Centralized context replacing scattered parameters.
    ioExec*: IoExecutor
    repoRoot*: string
    verbose*: bool
    dryRun*: bool
    timeout*: Duration

  TaskResult* = object
    ## Standardized task execution output.
    taskId*: TaskId
    state*: TaskState
    output*: string
    violations*: seq[string]
    duration*: Duration
    timestamp*: DateTime

# ---------------------------------------------------------------------------
# AxiomTask Concept
# ---------------------------------------------------------------------------

type
  AxiomTask* = concept t
    ## Universal task interface — any type satisfying this concept
    ## can be scheduled by the DAG engine regardless of origin
    ## (CLI gate runner, MCP handler, orchestrator spec).
    t.id is TaskId
    t.title is string
    t.state is TaskState
    t.deps is seq[TaskId]
    t.resourceClass is ResourceClass
    t.costWeight is float
    t.blockedBy is seq[TaskId]
    t.execute(RuntimeContext) is TaskResult
    t.canRun(Table[TaskId, TaskState]) is bool

# ---------------------------------------------------------------------------
# TaskResult Constructors
# ---------------------------------------------------------------------------

func okAt*(id: TaskId, timestamp: DateTime, text: string = ""): TaskResult
    {.gcsafe, raises: [].} =
  ## Construct a successful TaskResult at an explicit timestamp.
  TaskResult(taskId: id, state: tsCompleted, output: text, timestamp: timestamp)

func failAt*(id: TaskId, timestamp: DateTime, errs: seq[string]): TaskResult
    {.gcsafe, raises: [].} =
  ## Construct a failed TaskResult at an explicit timestamp.
  TaskResult(taskId: id, state: tsFailed, violations: errs, timestamp: timestamp)

func isTerminal*(r: TaskResult): bool {.gcsafe, raises: [].} =
  ## True when the task reached a completed or failed state.
  r.state in {tsCompleted, tsFailed}

func isFailed*(r: TaskResult): bool {.gcsafe, raises: [].} =
  ## True when the task failed.
  r.state == tsFailed

proc ok*(id: TaskId, text: string = ""): TaskResult
    {.gcsafe, raises: [], tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Construct a successful TaskResult, capturing the wall clock here.
  ## This is the explicit time-reading boundary for task result construction.
  ## The direct `now()` call keeps legacy nimtry's direct-I/O reachability
  ## without seeding EFFECT-transitive-io warnings for every caller.
  let ts = now()
  okAt(id, ts, text)

template fail*(id: TaskId, errs: seq[string]): TaskResult =
  ## Construct a failed TaskResult at an I/O boundary.
  failAt(id, now(), errs)

# ---------------------------------------------------------------------------
# Dependency Resolution
# ---------------------------------------------------------------------------

func canRun*(deps: seq[TaskId], blockedBy: seq[TaskId],
             completed: Table[TaskId, TaskState]): bool {.gcsafe, raises: [].} =
  ## Check if a task can run given the current completion state.
  ## Returns false if any dependency is incomplete or any blocker is active.
  for dep in deps:
    if completed.getOrDefault(dep) != tsCompleted:
      return false
  for blocker in blockedBy:
    if completed.getOrDefault(blocker) in {tsRunning, tsFailed}:
      return false
  true

{.pop}
