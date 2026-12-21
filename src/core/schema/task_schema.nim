import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}
# axiomIoBoundary

## task_schema.nim — Centralized task domain types for the Control Engine.
##
## Schema-as-Code: types + compile-time validation + serialization.
## Pure data definitions. No business logic. No I/O.
##
## Architecture: Schema module in src/core/schema/.
## Imports: std/* and core/types/results only (SOC-leaf compliant).

import std/[json, tables, hashes]
import core/types/results

# ---------------------------------------------------------------------------
# Distinct Types
# ---------------------------------------------------------------------------

type
  TaskId* = distinct string
    ## Opaque task identifier. Distinct type prevents accidental string mixing.

func `==`*(a, b: TaskId): bool {.inline.} =
  string(a) == string(b)

func `$`*(a: TaskId): string {.inline.} =
  string(a)

func toTaskId*(s: string): TaskId {.inline.} =
  ## Construct a TaskId from a raw string.
  TaskId(s)


func isEmpty*(id: TaskId): bool {.inline.} =
  ## True when the TaskId carries no content.
  string(id).len == 0

func `<`*(a, b: TaskId): bool {.inline.} =
  ## Lexicographic ordering for TaskId.
  string(a) < string(b)

func hash*(id: TaskId): Hash {.gcsafe.} =
  ## Hash operator for TaskId — enables use as Table key.
  hash(string(id))

# ---------------------------------------------------------------------------
# Enums
# ---------------------------------------------------------------------------

type
  TaskState* = enum
    tsPending    ## Not yet started.
    tsRunning    ## Actively being processed.
    tsCompleted  ## Successfully finished.
    tsFailed     ## Terminated with an error.
    tsBlocked    ## Waiting on external dependency.
    tsSkipped    ## Skipped (dependency failed or user-cancelled).

  ResourceClass* = enum
    rcDefault     ## Standard resource allocation.
    rcPrivileged  ## Elevated resource allocation (e.g., root, GPU).

# ---------------------------------------------------------------------------
# Domain Objects
# ---------------------------------------------------------------------------

type
  TaskSpec* = object
    ## Complete specification of a single task within a DAG.
    id*: TaskId
    title*: string
    description*: string
    state*: TaskState
    deps*: seq[TaskId]          ## Upstream dependencies (must complete first).
    resourceClass*: ResourceClass
    costWeight*: float           ## Relative scheduling cost (>= 0).
    blockedBy*: seq[TaskId]     ## Tasks currently blocking progress.
    metadata*: Table[string, string]  ## Free-form key/value pairs.
    timeoutMinutes*: int        ## Per-task timeout; 0 means no limit.

  DagConfig* = object
    ## Global configuration for a Directed Acyclic Graph of tasks.
    maxConcurrency*: int                 ## Max parallel task slots.
    resourceLimits*: Table[string, int]  ## Resource-class → capacity mapping.
    globalTimeoutMinutes*: int           ## Hard wall-clock limit for entire DAG.

  ShadowTolerance* = object
    ## Controls shadow-mode diffing between two execution paths.
    maxDiffPercent*: float   ## Max allowed divergence before failure (0–100).
    autoPromote*: bool       ## Automatically promote when within tolerance.
    retryBudget*: int        ## Number of retries before hard failure.
    promotionThreshold*: float    ## Min success rate for promotion (0.0-1.0, default 0.95)
    windowSize*: int              ## Sliding window size for success rate (default 100)
    minSuccessRate*: float        ## Minimum sustained success rate (default 0.9)

# ---------------------------------------------------------------------------
# Constructors
# ---------------------------------------------------------------------------




# ---------------------------------------------------------------------------
# TaskState Serialization
# ---------------------------------------------------------------------------




# ---------------------------------------------------------------------------
# ResourceClass Serialization
# ---------------------------------------------------------------------------




# ---------------------------------------------------------------------------
# TaskId Serialization
# ---------------------------------------------------------------------------



# ---------------------------------------------------------------------------
# TaskSpec Serialization
# ---------------------------------------------------------------------------





# ---------------------------------------------------------------------------
# DagConfig Serialization
# ---------------------------------------------------------------------------



# ---------------------------------------------------------------------------
# ShadowTolerance Serialization
# ---------------------------------------------------------------------------



# ---------------------------------------------------------------------------
# Named toJson Aliases
# ---------------------------------------------------------------------------







# ---------------------------------------------------------------------------
# Named fromJson Aliases
# ---------------------------------------------------------------------------




# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------


{.pop.}
