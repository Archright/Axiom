## tools/ci/ci_critical_path_profile.nim - diagnostic critical-path / slack
## profiler over the canonical workflow DAG.
##
## REPORTER ONLY. No merge authority, no admission verdict, no required-check
## change, no workflow re-run. GET-only `gh api` calls. Every graph quantity is
## computed on the canonical per-attempt object of `ci_admission_observe.nim`:
## the bucket set of `bucketRecords`, the YAML at the run's exact SHA plus its
## recorded blob SHA, skipped records retained, prefix attribution only.
##
## WHAT THIS ADDS (and what it does not)
##   * Per attempt, per declared job bucket: node weight `w(n)` (§2.5, signed),
##     total float, saving cap (criticalPathSeconds with this node weight set
##     to 0 subtracted from criticalPathSeconds), structural critical-path
##     membership, the canonical binding predecessor, and per-edge join slack.
##   * Queue decomposition is inherited from the observer UNCHANGED:
##     first-batch queueing and dependency handoff are reported separately and
##     never summed (spec §2.3 rules 2 and 4).
##   * Venue (pull_request / merge_group / push(main)) is an input selector and
##     a separate report. Venues are never pooled into one cohort.
##   * Cohort percentiles use the canonical Hyndman-Fan type 7 estimator
##     (`r7Percentile`). p95 is withheld below n = 20 (`INCOMPLETE`); a p50 is
##     emitted whenever n >= 1. The dominance observation requires >= 20
##     exact successful measured attempts and is explicitly diagnostic only:
##     target selection authority remains `docs/spec/ci_critical_path_metric.md`
##     §6 (last-finisher observation), never this tool.
##   * No "optimization target verdict" is emitted for a single attempt. The
##     per-attempt strings are structural labels, not decisions. With
##     insufficient or ambiguous data the dominance status is INCOMPLETE or
##     NO_DOMINANCE.
##
## YAML AUTHORITY
##   merge_group and push(main): head_sha is the commit whose workflow ran;
##     the YAML is read at head_sha and the recorded blob SHA must equal the
##     SHA-1 of the fetched text as a git blob.
##   pull_request: run.head_sha is the PR head H but the workflow runs from the
##     merge of H with the PR base B. The profiler reads `GET commits/{H}/pulls`
##     to bind the PR, requires base.ref == main, and accepts the attempt only
##     when the workflow blob at H equals the blob at B (then the merged file
##     is the same file). Otherwise the attempt is UNKNOWN, never substituted.
##   offline `--input`: the recorded blob_sha must equal the SHA-1 of the YAML
##     text as a git blob; a mismatch is UNKNOWN.
##
## Exit: 0 report produced; 2 input unreadable / API failure / no attempts.

import std/[algorithm, json, os, osproc, sha1, strutils, tables]

import core/trusted/layer_declaration
import core/trusted/axiom_pragmas_lite
axiomLayer "tools"

import ./ci_admission_observe

const
  ToolName* = "ci_critical_path_profile"
  SchemaVersion* = "axiom.ci_critical_path_profile.v1"
  InputSchemaVersion* = "axiom.ci_critical_path_profile.input.v1"
  DefaultRepo* = "Archright/Axiom"
  P95MinN* = 20
  DominanceMinN* = 20
  DominanceNum* = 9
  DominanceDen* = 10
  MaxPages* = 10
  DefaultLimit* = 20
  P95Incomplete* = "INCOMPLETE"
  TargetAuthority* =
    "DIAGNOSTIC_ONLY_NOT_TARGET_SELECTION: optimization target selection remains " &
    "docs/spec/ci_critical_path_metric.md §6 (last-finisher observation)"
  ExitProduced* = 0
  ExitInputError* = 2

type
  Venue* = enum
    vnPullRequest = "pull_request"
    vnMergeGroup = "merge_group"
    vnPushMain = "push_main"

  EdgeProfile* = object
    fromJob*: string
    toJob*: string
    waitSeconds*: int       ## canonical clamped edge weight e(p -> n)
    joinSlackSeconds*: int  ## (dist(n) - w(n)) - (dist(p) + e(p -> n))
    binding*: bool          ## joinSlackSeconds == 0

  MemberProfile* = object
    name*: string
    conclusion*: string
    startedAt*: string
    completedAt*: string
    spanSeconds*: int       ## signed raw completed_at - started_at; 0 if absent

  NodeProfile* = object
    jobId*: string
    weightSeconds*: int          ## w(n): signed §2.5 bucket interval
    floatSeconds*: int           ## total float: CP - dist(n) - (suf(n) - w(n))
    savingCapSeconds*: int       ## CP - CP(with w(n) = 0)
    onCriticalPath*: bool        ## floatSeconds == 0
    bindingPredecessor*: string  ## canonical DP predecessor on the best chain into n
    members*: seq[MemberProfile]

  AttemptProfile* = object
    runId*: string
    runAttempt*: int
    headSha*: string
    conclusion*: string
    workflowPath*: string
    yamlRef*: string
    blobSha*: string
    blobBaseSha*: string
    yamlAuthority*: string
    dagStatus*: string           ## MEASURED / UNKNOWN / FAILED
    reason*: string
    anomalies*: seq[string]
    wallSeconds*: int
    criticalPathSeconds*: int
    criticalPath*: seq[string]
    lowerBound*: bool
    nodes*: seq[NodeProfile]
    edges*: seq[EdgeProfile]
    queue*: QueueReport

  CohortStat* = object
    n*: int
    p50*: float
    p95*: float
    p95Status*: string           ## MEASURED | INCOMPLETE | EMPTY
    minSeconds*: int
    maxSeconds*: int

  NodeStat* = object
    jobId*: string
    n*: int
    criticalN*: int              ## exact measured attempts where floatSeconds == 0
    weight*: CohortStat
    floatStat*: CohortStat
    savingCap*: CohortStat

  Dominance* = object
    status*: string              ## INCOMPLETE | DOMINANCE_OBSERVED | NO_DOMINANCE
    jobId*: string
    sampleN*: int
    criticalCount*: int
    reason*: string

  CohortReport* = object
    venue*: Venue
    workflowPath*: string
    attemptsN*: int
    measuredN*: int
    failedN*: int
    unknownN*: int
    exactN*: int
    exactSuccessN*: int
    wall*: CohortStat
    criticalPath*: CohortStat
    firstBatch*: CohortStat
    handoff*: CohortStat
    queueMeasuredN*: int
    nodeStats*: seq[NodeStat]
    dominance*: Dominance

  CliOutcome* = object
    code*: int
    outText*: string
    errText*: string
    reportPath*: string
    markdownPath*: string

# ===========================================================================
# 1. Canonical estimators and small helpers
# ===========================================================================

func jstr(n: JsonNode; key: string): string {.raises: [].} =
  ## Local string reader: the observer keeps its own jsonStr unexported.
  if n.isNil or n.kind != JObject:
    return ""
  let v = n.getOrDefault(key)
  if v.isNil or v.kind != JString:
    return ""
  v.getStr()

func jint(n: JsonNode; key: string): int {.raises: [].} =
  ## Local integer reader for the same reason as jstr.
  if n.isNil or n.kind != JObject:
    return 0
  let v = n.getOrDefault(key)
  if v.isNil:
    return 0
  case v.kind
  of JInt: v.getInt()
  of JFloat: int(v.getFloat())
  of JString:
    try: parseInt(v.getStr())
    except ValueError: 0
  else: 0


func fmtOne*(x: float): string {.raises: [].} =
  ## One-decimal formatter that never yields "-0.0".
  let scaled = int(x * 10.0 + (if x >= 0.0: 0.5 else: -0.5))
  if scaled == 0:
    return "0.0"
  let whole = scaled div 10
  let frac = abs(scaled mod 10)
  $whole & "." & $frac

func cohortStat*(values: seq[int]): CohortStat {.raises: [].} =
  ## p50 whenever n >= 1; p95 only when n >= 20, else INCOMPLETE (empty: EMPTY).
  result = CohortStat(n: values.len, p50: 0.0, p95: 0.0,
                      p95Status: P95Incomplete, minSeconds: 0, maxSeconds: 0)
  if values.len == 0:
    result.p95Status = "EMPTY"
    return
  var v = values
  v.sort()
  result.p50 = r7Percentile(v, 0.5)
  if v.len >= P95MinN:
    result.p95 = r7Percentile(v, 0.95)
    result.p95Status = "MEASURED"
  result.minSeconds = v[0]
  result.maxSeconds = v[^1]

func parseVenue*(s: string): tuple[ok: bool, venue: Venue] {.raises: [].} =
  case s
  of "pull_request": (true, vnPullRequest)
  of "merge_group": (true, vnMergeGroup)
  of "push_main", "push": (true, vnPushMain)
  else: (false, vnMergeGroup)

func venueEvent*(v: Venue): string {.raises: [].} =
  case v
  of vnPullRequest: "pull_request"
  of vnMergeGroup: "merge_group"
  of vnPushMain: "push"

func gitBlobSha*(content: string): string {.raises: [].} =
  ## Git blob object id: sha1("blob <byte-len>\0" + content), lowercase hex.
  ## `$SecureHash` is upper-case; git object ids are lower-case.
  let header = "blob " & $content.len & "\0"
  ($secureHash(header & content)).toLowerAscii()

func edgeWait(consumerCreated, producerCompleted: string):
    tuple[seconds: int, missing: bool] {.raises: [].} =
  ## Canonical §2.5 edge weight: consumer bucket min created_at minus producer
  ## bucket max completed_at; negative clamps to 0; absent instant is unknown.
  if consumerCreated.len == 0 or producerCompleted.len == 0:
    return (0, true)
  let a = epochOf(consumerCreated)
  let b = epochOf(producerCompleted)
  if a < 0 or b < 0:
    return (0, true)
  if a < b:
    return (0, false)
  (int(a - b), false)

# ===========================================================================
# 2. Pure DAG profile (mirrors the observer's §2.5 DP exactly)
# ===========================================================================

type
  Paths = object
    ok: bool
    dist: seq[int]
    prev: seq[int]
    topo: seq[int]
    lowerBound: bool
    reason: string

func computePaths(order: seq[string];
                  needs: seq[tuple[jobId, need: string]];
                  bOf: seq[Bucket]; weights: seq[int]): Paths {.raises: [].} =
  ## Longest-path DP over the declared needs graph. Node weights are supplied
  ## separately so the saving cap can zero one weight and recompute.
  result = Paths(ok: false, dist: newSeq[int](order.len),
                 prev: newSeq[int](order.len),
                 topo: @[], lowerBound: false, reason: "")
  var indexOf = initTable[string, int]()
  for i, id in order:
    indexOf[id] = i
  var succ: seq[seq[int]] = newSeq[seq[int]](order.len)
  var indeg = newSeq[int](order.len)
  for e in needs:
    let p = indexOf.getOrDefault(e.need, -1)
    let c = indexOf.getOrDefault(e.jobId, -1)
    if p < 0 or c < 0:
      result.reason = "needs edge names an undeclared job"
      return
    succ[p].add c
    inc indeg[c]
  for s in succ.mitems:
    s.sort()
  var ready: seq[int] = @[]
  for i in 0 ..< order.len:
    if indeg[i] == 0:
      ready.add i
  var qi = 0
  while qi < ready.len:
    let v = ready[qi]
    inc qi
    result.topo.add v
    for s in succ[v]:
      dec indeg[s]
      if indeg[s] == 0:
        ready.add s
  if result.topo.len != order.len:
    result.reason = "the needs graph has a cycle"
    return
  var has = newSeq[bool](order.len)
  for i in 0 ..< order.len:
    result.prev[i] = -1
  for v in result.topo:
    if not has[v]:
      result.dist[v] = weights[v]
      has[v] = true
      result.prev[v] = -1
    for s in succ[v]:
      let ew = edgeWait(bOf[s].createdAt, bOf[v].completedAt)
      if ew.missing:
        result.lowerBound = true
      let cand = result.dist[v] + ew.seconds + weights[s]
      if not has[s] or cand > result.dist[s] or
         (cand == result.dist[s] and (result.prev[s] < 0 or v < result.prev[s])):
        result.dist[s] = cand
        has[s] = true
        result.prev[s] = v
  result.ok = true

func maxDistance(p: Paths): int {.raises: [].} =
  result = low(int)
  for d in p.dist:
    if d > result:
      result = d

func unknownAttempt(runId: string; runAttempt: int; headSha, conclusion,
                    workflowPath, yamlRef, blobSha, blobBaseSha,
                    yamlAuthority, status, reason: string): AttemptProfile
    {.raises: [].} =
  AttemptProfile(runId: runId, runAttempt: runAttempt, headSha: headSha,
                 conclusion: conclusion, workflowPath: workflowPath,
                 yamlRef: yamlRef, blobSha: blobSha, blobBaseSha: blobBaseSha,
                 yamlAuthority: yamlAuthority, dagStatus: status,
                 reason: reason, anomalies: @[], wallSeconds: -1,
                 criticalPathSeconds: -1, criticalPath: @[], lowerBound: false,
                 nodes: @[], edges: @[], queue: QueueReport(status: "EMPTY"))

func profileAttempt*(graph: WorkflowGraph; records: seq[JobRecord];
                     workflowPath, runId: string; runAttempt: int;
                     headSha, conclusion, yamlRef, blobSha, blobBaseSha,
                     yamlAuthority: string): AttemptProfile {.raises: [].} =
  ## One attempt profile. Every decision is inherited from
  ## measureWorkflowDag (canonical bucket and critical path); this function
  ## only adds structural slack quantities on the same graph.
  let d = measureWorkflowDag(graph, records, workflowPath, runId, runAttempt,
                             headSha)
  result = AttemptProfile(
    runId: runId, runAttempt: runAttempt, headSha: headSha,
    conclusion: conclusion, workflowPath: workflowPath, yamlRef: yamlRef,
    blobSha: blobSha, blobBaseSha: blobBaseSha, yamlAuthority: yamlAuthority,
    dagStatus: $d.status, reason: d.reason, anomalies: d.anomalies,
    wallSeconds: d.wallSeconds, criticalPathSeconds: d.criticalPathSeconds,
    criticalPath: d.criticalPath, lowerBound: d.lowerBound, nodes: @[],
    edges: @[], queue: d.queue)
  if d.status != dsMeasured:
    return

  let order = graph.jobs
  let n = order.len
  var indexOf = initTable[string, int]()
  for i, id in order:
    indexOf[id] = i
  var bOf = newSeq[Bucket](n)
  var weights = newSeq[int](n)
  for b in d.buckets:
    let k = indexOf.getOrDefault(b.jobId, -1)
    if k >= 0:
      bOf[k] = b
      weights[k] = b.seconds
  let base = computePaths(order, graph.needs, bOf, weights)
  if not base.ok:
    result.dagStatus = $dsUnknown
    result.reason = "profile DP failed: " & base.reason
    return
  let cp = d.criticalPathSeconds
  if base.lowerBound != d.lowerBound:
    result.lowerBound = result.lowerBound or base.lowerBound

  # Suffix maximum: suf(v) = w(v) + max(0, max over v->s of (e(v,s) + suf(s))).
  var suf = newSeq[int](n)
  for ti in countdown(base.topo.high, 0):
    let v = base.topo[ti]
    var best = weights[v]
    for e in graph.needs:
      if e.need != order[v]:
        continue
      let s = indexOf.getOrDefault(e.jobId, -1)
      if s < 0:
        continue
      let ew = edgeWait(bOf[s].createdAt, bOf[v].completedAt)
      let cand = weights[v] + ew.seconds + suf[s]
      if cand > best:
        best = cand
    suf[v] = best

  # Edge join slack: dist(n) - w(n) is the longest chain into n before n's own
  # weight. A predecessor binds when dist(p) + e(p,n) equals that value.
  var edges: seq[EdgeProfile] = @[]
  for e in graph.needs:
    let p = indexOf.getOrDefault(e.need, -1)
    let c = indexOf.getOrDefault(e.jobId, -1)
    if p < 0 or c < 0:
      continue
    let ew = edgeWait(bOf[c].createdAt, bOf[p].completedAt)
    let slack = (base.dist[c] - weights[c]) - (base.dist[p] + ew.seconds)
    edges.add EdgeProfile(fromJob: e.need, toJob: e.jobId,
                          waitSeconds: ew.seconds, joinSlackSeconds: slack,
                          binding: slack == 0)

  # Member records per bucket for internal diagnosis only.
  var members: seq[seq[MemberProfile]] = newSeq[seq[MemberProfile]](n)
  for r in records:
    let (id, _) = attributeRecord(graph.jobs, r.name, graph.jobNames)
    let k = indexOf.getOrDefault(id, -1)
    if k < 0:
      continue
    var span = 0
    if r.startedAt.len > 0 and r.completedAt.len > 0:
      let a = epochOf(r.startedAt)
      let b = epochOf(r.completedAt)
      if a >= 0 and b >= 0:
        span = int(b - a)
    members[k].add MemberProfile(name: r.name, conclusion: r.conclusion,
                                 startedAt: r.startedAt,
                                 completedAt: r.completedAt, spanSeconds: span)
  for k in 0 ..< n:
    members[k].sort(proc (a, b: MemberProfile): int =
      result = cmp(b.spanSeconds, a.spanSeconds)
      if result == 0:
        result = cmp(a.name, b.name))

  result.edges = edges
  for i, id in order:
    let fl = cp - (base.dist[i] + suf[i] - weights[i])
    # Saving cap: how much the canonical critical path could fall if this
    # node's weight became 0 with every edge observation held fixed. A node
    # whose signed weight is non-positive offers no saving (zeroing it would
    # lengthen the path), so its cap is 0. Edges are observed instants, not
    # predictions: the cap is a structural upper bound, not a forecast.
    var cap = 0
    if weights[i] > 0:
      var zeroed = weights
      zeroed[i] = 0
      let pz = computePaths(order, graph.needs, bOf, zeroed)
      if pz.ok:
        cap = cp - maxDistance(pz)
        if cap < 0:
          cap = 0
    var pred = ""
    if base.prev[i] >= 0:
      pred = order[base.prev[i]]
    result.nodes.add NodeProfile(
      jobId: id, weightSeconds: weights[i], floatSeconds: fl,
      savingCapSeconds: cap, onCriticalPath: fl == 0,
      bindingPredecessor: pred, members: members[i])

# ===========================================================================
# 3. Cohort aggregation and fail-closed dominance observation
# ===========================================================================

func buildCohort*(venue: Venue; workflowPath: string;
                  attempts: seq[AttemptProfile]): CohortReport {.raises: [].} =
  result = CohortReport(venue: venue, workflowPath: workflowPath)
  result.attemptsN = attempts.len
  var wallVals, cpVals, firstBatchVals, handoffVals: seq[int] = @[]
  for a in attempts:
    case a.dagStatus
    of "MEASURED":
      inc result.measuredN
      if not a.lowerBound:
        inc result.exactN
        if a.conclusion == "success":
          inc result.exactSuccessN
      wallVals.add a.wallSeconds
      cpVals.add a.criticalPathSeconds
      if a.queue.status == "MEASURED":
        inc result.queueMeasuredN
        for s in a.queue.firstBatch:
          firstBatchVals.add s.seconds
        for s in a.queue.handoff:
          handoffVals.add s.seconds
    of "FAILED": inc result.failedN
    else: inc result.unknownN
  result.wall = cohortStat(wallVals)
  result.criticalPath = cohortStat(cpVals)
  result.firstBatch = cohortStat(firstBatchVals)
  result.handoff = cohortStat(handoffVals)

  var ids: seq[string] = @[]
  var indexOf = initTable[string, int]()
  for a in attempts:
    if a.dagStatus != "MEASURED":
      continue
    for nd in a.nodes:
      if not indexOf.hasKey(nd.jobId):
        indexOf[nd.jobId] = ids.len
        ids.add nd.jobId
  ids.sort()
  var byId = initTable[string, NodeStat]()
  for id in ids:
    byId[id] = NodeStat(jobId: id)
  var weightVals = initTable[string, seq[int]]()
  var floatVals = initTable[string, seq[int]]()
  var capVals = initTable[string, seq[int]]()
  var successCapVals = initTable[string, seq[int]]()
  var critCount = initTable[string, int]()
  for id in ids:
    weightVals[id] = @[]
    floatVals[id] = @[]
    capVals[id] = @[]
    successCapVals[id] = @[]
    critCount[id] = 0
  for a in attempts:
    if a.dagStatus != "MEASURED":
      continue
    for nd in a.nodes:
      weightVals.mgetOrPut(nd.jobId, @[]).add nd.weightSeconds
      capVals.mgetOrPut(nd.jobId, @[]).add nd.savingCapSeconds
      if not a.lowerBound:
        floatVals.mgetOrPut(nd.jobId, @[]).add nd.floatSeconds
        if nd.onCriticalPath:
          critCount[nd.jobId] = critCount.getOrDefault(nd.jobId, 0) + 1
        if a.conclusion == "success":
          successCapVals.mgetOrPut(nd.jobId, @[]).add nd.savingCapSeconds
  for id in ids:
    let ns = NodeStat(jobId: id, n: weightVals.getOrDefault(id, @[]).len,
                      criticalN: critCount.getOrDefault(id, 0),
                      weight: cohortStat(weightVals.getOrDefault(id, @[])),
                      floatStat: cohortStat(floatVals.getOrDefault(id, @[])),
                      savingCap: cohortStat(capVals.getOrDefault(id, @[])))
    result.nodeStats.add ns

  # Dominance observation (diagnostic only; never a target verdict).
  # Dominance observation (diagnostic only; never a target verdict).
  # Fail-closed: INCOMPLETE below the sample floor; NO_DOMINANCE unless one
  # node is on the canonical critical path in >= 9/10 exact successful
  # attempts, has a unique highest median saving cap, and that median cap is
  # material (>= 5 s and >= 5% of the median critical path).
  result.dominance = Dominance(status: "INCOMPLETE", sampleN: result.exactSuccessN,
                               reason: "fewer than " & $DominanceMinN &
                                 " exact successful measured attempts")
  if result.exactSuccessN < DominanceMinN:
    return
  let cpMedian = cohortStat(cpVals).p50
  let capFloor = max(5.0, 0.05 * cpMedian)
  var candidates: seq[string] = @[]
  var caps = initTable[string, float]()
  for st in result.nodeStats:
    if st.criticalN * DominanceDen >= DominanceNum * result.exactSuccessN:
      let med = cohortStat(successCapVals.getOrDefault(st.jobId, @[])).p50
      caps[st.jobId] = med
      if med >= capFloor:
        candidates.add st.jobId
  if candidates.len == 0:
    result.dominance.status = "NO_DOMINANCE"
    result.dominance.reason = "no job is on the canonical critical path in at least 9/10 exact successful attempts with a median saving cap of at least " &
      fmtOne(capFloor) & " s"
    return
  var bestId = ""
  var bestMedian = low(float)
  var tie = false
  for id in candidates:
    let med = caps.getOrDefault(id, 0.0)
    if bestId.len == 0 or med > bestMedian:
      bestId = id
      bestMedian = med
      tie = false
    elif med == bestMedian:
      tie = true
  if tie:
    result.dominance.status = "NO_DOMINANCE"
    result.dominance.reason = "tie in median saving cap among nodes on the critical path in at least 9/10 of attempts"
    return
  result.dominance.status = "DOMINANCE_OBSERVED"
  result.dominance.jobId = bestId
  result.dominance.criticalCount = critCount.getOrDefault(bestId, 0)
  result.dominance.reason = "diagnostic observation only; " & TargetAuthority

# ===========================================================================
# 4. JSON and Markdown rendering
# ===========================================================================

func statJson(s: CohortStat): JsonNode {.raises: [].} =
  result = %*{
    "n": s.n,
    "p50_seconds": s.p50,
    "p95_seconds": (if s.p95Status == "MEASURED": %s.p95 else: newJNull()),
    "p95_status": s.p95Status,
    "min_seconds": s.minSeconds,
    "max_seconds": s.maxSeconds
  }

func nodeJson(n: NodeProfile): JsonNode {.raises: [].} =
  var mem = newJArray()
  for m in n.members:
    mem.add %*{"name": m.name, "conclusion": m.conclusion,
               "started_at": m.startedAt, "completed_at": m.completedAt,
               "span_seconds": m.spanSeconds}
  %*{
    "job_id": n.jobId,
    "weight_seconds": n.weightSeconds,
    "total_float_seconds": n.floatSeconds,
    "saving_cap_seconds": n.savingCapSeconds,
    "on_critical_path": n.onCriticalPath,
    "binding_predecessor": n.bindingPredecessor,
    "members": mem
  }

func edgeJson(e: EdgeProfile): JsonNode {.raises: [].} =
  %*{"from": e.fromJob, "to": e.toJob, "wait_seconds": e.waitSeconds,
     "join_slack_seconds": e.joinSlackSeconds, "binding": e.binding}

func queueJson(q: QueueReport): JsonNode {.raises: [].} =
  var fb = newJArray()
  for s in q.firstBatch:
    fb.add %*{"job_id": s.jobId, "batch": s.batch, "seconds": s.seconds}
  var ho = newJArray()
  for s in q.handoff:
    ho.add %*{"job_id": s.jobId, "batch": s.batch, "seconds": s.seconds}
  %*{"status": q.status, "first_batch": fb, "handoff": ho,
     "anomalies": %q.anomalies}

func attemptJson(a: AttemptProfile): JsonNode {.raises: [].} =
  var nodes = newJArray()
  for n in a.nodes:
    nodes.add nodeJson(n)
  var edges = newJArray()
  for e in a.edges:
    edges.add edgeJson(e)
  %*{
    "run_id": a.runId,
    "run_attempt": a.runAttempt,
    "head_sha": a.headSha,
    "conclusion": a.conclusion,
    "workflow_path": a.workflowPath,
    "workflow_yaml_ref": a.yamlRef,
    "workflow_yaml_blob_sha": a.blobSha,
    "workflow_yaml_base_blob_sha": a.blobBaseSha,
    "yaml_authority": a.yamlAuthority,
    "dag_status": a.dagStatus,
    "reason": a.reason,
    "anomalies": %a.anomalies,
    "wall_seconds": a.wallSeconds,
    "critical_path_seconds": a.criticalPathSeconds,
    "critical_path": %a.criticalPath,
    "lower_bound": a.lowerBound,
    "nodes": nodes,
    "edges": edges,
    "queue": queueJson(a.queue)
  }

func reportJson*(venue: Venue; workflowPath, repo, createdRange: string;
                 attempts: seq[AttemptProfile]; cohort: CohortReport): JsonNode
    {.raises: [].} =
  var arr = newJArray()
  for a in attempts:
    arr.add attemptJson(a)
  var ns = newJArray()
  for st in cohort.nodeStats:
    ns.add %*{
      "job_id": st.jobId,
      "n": st.n,
      "critical_path_count": st.criticalN,
      "critical_path_share": (if cohort.exactN > 0: float(st.criticalN) / float(cohort.exactN) else: 0.0),
      "weight": statJson(st.weight),
      "total_float": statJson(st.floatStat),
      "saving_cap": statJson(st.savingCap)
    }
  %*{
    "schema_version": SchemaVersion,
    "tool": ToolName,
    "repo": repo,
    "venue": $venue,
    "workflow_path": workflowPath,
    "created_range": createdRange,
    "estimator": {"p50": "hyndman-fan-7", "p95": "hyndman-fan-7",
                  "p95_min_n": P95MinN},
    "binding": {
      "node_weight": "signed bucket max(completed_at) - min(started_at) (§2.5)",
      "edge_weight": "max(0, consumer bucket min created_at - producer bucket max completed_at) (§2.5)",
      "total_float_seconds": "criticalPathSeconds - dist(n) - (suf(n) - w(n))",
      "saving_cap_seconds": "criticalPathSeconds - criticalPathSeconds(with w(n) = 0)",
      "join_slack_seconds": "(dist(n) - w(n)) - (dist(p) + e(p -> n)); 0 = binding predecessor",
      "queue": "first_batch and handoff are separate; never summed; g(j) is not called queue wait",
      "venue": "one event per report; venues are never pooled",
      "yaml_authority": "merge_group/push: blob at head_sha; pull_request: blob at head_sha == blob at base sha; offline: recorded blob_sha == git blob sha of provided YAML",
      "dominance_rule": "INCOMPLETE below 20 exact successful measured attempts; else nodes on the canonical critical path in >= 9/10 exact successful attempts with a unique highest median saving cap >= max(5 s, 5% of median critical path); diagnostic only, never target selection"
    },
    "target_selection_authority": TargetAuthority,
    "cohort": {
      "attempts_n": cohort.attemptsN,
      "measured_n": cohort.measuredN,
      "failed_n": cohort.failedN,
      "unknown_n": cohort.unknownN,
      "exact_n": cohort.exactN,
      "exact_success_n": cohort.exactSuccessN,
      "queue_measured_n": cohort.queueMeasuredN,
      "wall": statJson(cohort.wall),
      "critical_path": statJson(cohort.criticalPath),
      "queue_first_batch": statJson(cohort.firstBatch),
      "queue_handoff": statJson(cohort.handoff),
      "nodes": ns,
      "dominance": {
        "status": cohort.dominance.status,
        "job_id": cohort.dominance.jobId,
        "sample_n": cohort.dominance.sampleN,
        "critical_count": cohort.dominance.criticalCount,
        "reason": cohort.dominance.reason,
        "target_selection_authority": TargetAuthority
      }
    },
    "attempts": arr
  }

func fmtStat(s: CohortStat): string {.raises: [].} =
  if s.n == 0:
    return "n=0"
  var t = "n=" & $s.n & " p50=" & fmtOne(s.p50)
  if s.p95Status == "MEASURED":
    t.add " p95=" & fmtOne(s.p95)
  else:
    t.add " p95=" & P95Incomplete
  t.add " min=" & $s.minSeconds & " max=" & $s.maxSeconds
  t

func renderMarkdown*(venue: Venue; workflowPath, repo, createdRange: string;
                     attempts: seq[AttemptProfile]; cohort: CohortReport): string
    {.raises: [].} =
  result = "# CI critical-path and slack profile (diagnostic)\n\n"
  result.add "- tool: `" & ToolName & "` (" & SchemaVersion & ")\n"
  result.add "- repo: `" & repo & "`\n"
  result.add "- venue: `" & $venue & "` (one event only; venues are never pooled)\n"
  result.add "- workflow: `" & workflowPath & "`\n"
  if createdRange.len > 0:
    result.add "- created range: `" & createdRange & "`\n"
  result.add "- target selection authority: " & TargetAuthority & "\n\n"

  result.add "## Cohort (per venue, per workflow)\n\n"
  result.add "- attempts: " & $cohort.attemptsN & " (measured " &
             $cohort.measuredN & ", failed " & $cohort.failedN & ", unknown " &
             $cohort.unknownN & ")\n"
  result.add "- exact measured: " & $cohort.exactN & "; exact successful: " &
             $cohort.exactSuccessN & "\n"
  result.add "- workflow wall: " & fmtStat(cohort.wall) & "\n"
  result.add "- critical path: " & fmtStat(cohort.criticalPath) & "\n"
  result.add "- queue first batch (runner assignment): " &
             fmtStat(cohort.firstBatch) & "\n"
  result.add "- queue handoff (dependency release): " &
             fmtStat(cohort.handoff) & "\n"
  result.add "- queue aggregates are separate and never summed; `g(j)` is not " &
             "called queue wait (spec §2.3)\n"
  result.add "- dominance observation: **" & cohort.dominance.status & "**"
  if cohort.dominance.jobId.len > 0:
    result.add " `" & cohort.dominance.jobId & "` (" &
               $cohort.dominance.criticalCount & "/" &
               $cohort.dominance.sampleN & " successful exact attempts)"
  result.add " - " & cohort.dominance.reason & "\n\n"

  result.add "### Bucket statistics\n\n"
  result.add "| job id | weight p50/p95 | float p50 | saving cap p50 | critical path count |\n"
  result.add "|---|---|---|---:|---:|\n"
  for st in cohort.nodeStats:
    result.add "| `" & st.jobId & "` | " & fmtStat(st.weight) & " | " &
               fmtOne(st.floatStat.p50) & " | " & fmtOne(st.savingCap.p50) &
               " | " & $st.criticalN & "/" & $cohort.exactN & " |\n"

  result.add "\n## Per-attempt profiles\n\n"
  for a in attempts:
    result.add "### run `" & a.runId & "#" & $a.runAttempt & "` (" &
               a.conclusion & ", " & a.dagStatus & ")\n\n"
    result.add "- head: `" & a.headSha & "`; yaml ref: `" & a.yamlRef &
               "`; blob: `" & a.blobSha & "` (" & a.yamlAuthority & ")\n"
    if a.dagStatus != "MEASURED":
      result.add "- reason: " & a.reason & "\n\n"
      continue
    result.add "- workflow wall: " & $a.wallSeconds & "s; critical path: " &
               $a.criticalPathSeconds & "s via `" & a.criticalPath.join(" -> ") &
               "`" & (if a.lowerBound: " (LOWER BOUND)" else: "") & "\n"
    if a.anomalies.len > 0:
      result.add "- anomalies: " & a.anomalies.join("; ") & "\n"
    if a.queue.status.len > 0:
      result.add "- queue status: " & a.queue.status &
                 " (first batch and handoff reported separately)\n"
    result.add "\n| job id | weight s | float s | saving cap s | critical | binding predecessor |\n"
    result.add "|---|---:|---:|---:|---|---|\n"
    for n in a.nodes:
      result.add "| `" & n.jobId & "` | " & $n.weightSeconds & " | " &
                 $n.floatSeconds & " | " & $n.savingCapSeconds & " | " &
                 (if n.onCriticalPath: "yes" else: "no") & " | `" &
                 n.bindingPredecessor & "` |\n"
    if a.edges.len > 0:
      result.add "\n| edge | wait s | join slack s | binding |\n|---|---:|---:|---|\n"
      for e in a.edges:
        result.add "| `" & e.fromJob & "` -> `" & e.toJob & "` | " &
                   $e.waitSeconds & " | " & $e.joinSlackSeconds & " | " &
                   (if e.binding: "yes" else: "no") & " |\n"
    result.add "\n"
    # Member records are internal-step diagnostics only; they never change the
    # bucket weight or the per-attempt labels.
    var multi = false
    for n in a.nodes:
      if n.members.len > 1:
        multi = true
    if multi:
      result.add "Member records inside multi-record buckets (internal diagnosis only):\n\n"
      result.add "| job id | member | conclusion | span s |\n|---|---|---|---:|\n"
      for n in a.nodes:
        if n.members.len <= 1:
          continue
        for m in n.members:
          result.add "| `" & n.jobId & "` | `" & m.name & "` | " &
                     m.conclusion & " | " & $m.spanSeconds & " |\n"
      result.add "\n"

# ===========================================================================
# 5. I/O boundary - GET only
# ===========================================================================

proc firstLine(s: string): string {.raises: [].} =
  let i = s.find('\n')
  if i < 0: s.strip() else: s[0 ..< i].strip()

proc ghGetJson(path: string): tuple[ok: bool, node: JsonNode, err: string]
    {.axiomEffect: IoEffect.} =
  let (output, code) = execCmdEx("gh api " & quoteShell(path))
  if code != 0:
    return (false, nil, "gh api " & path & " exited " & $code &
                        (if output.strip().len > 0: ": " & firstLine(output) else: ""))
  try:
    (true, parseJson(output), "")
  except CatchableError as e:
    (false, nil, "unparsable JSON from " & path & ": " & e.msg)

proc ghGetRaw(path: string): tuple[ok: bool, text: string, err: string]
    {.axiomEffect: IoEffect.} =
  let (output, code) = execCmdEx("gh api -H 'Accept: application/vnd.github.raw' " &
    quoteShell(path))
  if code != 0:
    return (false, "", "gh api raw " & path & " exited " & $code)
  if output.startsWith("{") or output.startsWith("["):
    return (false, "", "the contents response is still a JSON envelope")
  (true, output, "")

proc fetchBlobSha(repo, atSha, path: string):
    tuple[ok: bool, sha: string, err: string] {.axiomEffect: IoEffect.} =
  let (ok, node, err) = ghGetJson("repos/" & repo & "/contents/" & path &
                                  "?ref=" & atSha)
  if not ok:
    return (false, "", err)
  let sha = jstr(node, "sha")
  if sha.len == 0:
    return (false, "", "no blob sha for " & path & " at " & atSha)
  (true, sha, "")

proc fetchYamlVerified(repo, atSha, path, expectedBlob: string):
    tuple[ok: bool, text: string, blob: string, err: string]
    {.axiomEffect: IoEffect.} =
  let (yok, text, yerr) = ghGetRaw("repos/" & repo & "/contents/" & path &
                                   "?ref=" & atSha)
  if not yok:
    return (false, "", "", yerr)
  let computed = gitBlobSha(text)
  if expectedBlob.len > 0 and computed != expectedBlob:
    return (false, "", "", "fetched YAML git blob sha " & computed &
                   " does not equal the recorded blob sha " & expectedBlob)
  (true, text, computed, "")

type
  RunSummary = object
    runId*: string
    runAttempt*: int
    headSha*: string
    event*: string
    workflowPath*: string
    headBranch*: string
    status*: string
    conclusion*: string
    createdAt*: string
    path*: string

proc fetchRunDetail(repo, runId: string):
    tuple[ok: bool, run: RunSummary, err: string] {.axiomEffect: IoEffect.} =
  let (ok, node, err) = ghGetJson("repos/" & repo & "/actions/runs/" & runId)
  if not ok:
    return (false, RunSummary(), err)
  (true, RunSummary(
    runId: jsonId(node, "id"), runAttempt: jint(node, "run_attempt"),
    headSha: jstr(node, "head_sha"), event: jstr(node, "event"),
    workflowPath: jstr(node, "path"), headBranch: jstr(node, "head_branch"),
    status: jstr(node, "status"), conclusion: jstr(node, "conclusion"),
    createdAt: jstr(node, "created_at"), path: jstr(node, "path")), "")

proc fetchRunList(repo: string; venue: Venue; workflowPath, createdRange: string):
    tuple[ok: bool, runs: seq[RunSummary], err: string]
    {.axiomEffect: IoEffect.} =
  var file = workflowPath
  let slash = file.rfind('/')
  if slash >= 0:
    file = file[slash + 1 .. ^1]
  var runs: seq[RunSummary] = @[]
  for page in 1 .. MaxPages:
    var path = "repos/" & repo & "/actions/workflows/" & file &
               "/runs?event=" & venueEvent(venue) & "&per_page=100&page=" & $page
    if createdRange.len > 0:
      path.add "&created=" & createdRange
    let (ok, node, err) = ghGetJson(path)
    if not ok:
      return (false, @[], err)
    let chunk = at(node, "workflow_runs")
    if chunk.isNil or chunk.kind != JArray:
      return (false, @[], "workflow_runs payload missing")
    for r in items(chunk):
      let p = jstr(r, "path")
      let ev = jstr(r, "event")
      let branch = jstr(r, "head_branch")
      if p != workflowPath or ev != venueEvent(venue):
        continue
      if venue == vnMergeGroup and not branch.startsWith("gh-readonly-queue/"):
        continue
      if venue == vnPushMain and branch != "main":
        continue
      if jstr(r, "status") != "completed":
        continue
      # A re-run (run_attempt > 1) is excluded: the canonical cohort is
      # naturally occurring terminal attempts, and observed attempt-2 job
      # records carry rerun-time created_at with pre-rerun started_at and
      # completed_at (observed on run 51907997098), so their intervals do not
      # describe one execution.
      if jint(r, "run_attempt") != 1:
        continue
      runs.add RunSummary(
        runId: jsonId(r, "id"), runAttempt: jint(r, "run_attempt"),
        headSha: jstr(r, "head_sha"), event: ev, workflowPath: p,
        headBranch: branch, status: jstr(r, "status"),
        conclusion: jstr(r, "conclusion"), createdAt: jstr(r, "created_at"),
        path: p)
    if chunk.len < 100:
      break
  runs.sort(proc (a, b: RunSummary): int =
    result = cmp(b.createdAt, a.createdAt)
    if result == 0:
      result = cmp(b.runId, a.runId))
  (true, runs, "")

proc fetchAttemptJobs(repo: string; run: RunSummary):
    tuple[ok: bool, records: seq[JobRecord], err: string]
    {.axiomEffect: IoEffect.} =
  if run.runAttempt <= 0:
    return (false, @[], "run " & run.runId & " reports no run_attempt")
  var records: seq[JobRecord] = @[]
  for page in 1 .. MaxPages:
    let (ok, node, err) = ghGetJson("repos/" & repo & "/actions/runs/" & run.runId &
      "/attempts/" & $run.runAttempt & "/jobs?per_page=100&page=" & $page)
    if not ok:
      return (false, @[], err)
    let jobs = at(node, "jobs")
    if jobs.isNil or jobs.kind != JArray:
      return (false, @[], "jobs is not an array")
    for j in items(jobs):
      records.add JobRecord(
        name: jstr(j, "name"), runId: jsonId(j, "run_id"),
        runAttempt: jint(j, "run_attempt"),
        headSha: jstr(j, "head_sha"), status: jstr(j, "status"),
        conclusion: jstr(j, "conclusion"),
        startedAt: jstr(j, "started_at"),
        completedAt: jstr(j, "completed_at"),
        createdAt: jstr(j, "created_at"))
    if jobs.len < 100:
      break
  (true, records, "")

type
  YamlAuthorityRes = object
    ok: bool
    yamlRef: string
    blobHead: string
    blobBase: string
    authority: string
    err: string

proc resolvePullRequestYaml(repo: string; run: RunSummary;
                            workflowPath: string): YamlAuthorityRes
    {.axiomEffect: IoEffect.} =
  ## pull_request runs execute the workflow from the PR merge ref. The run's
  ## head_sha is the PR head H; bind the PR through commits/{H}/pulls and
  ## accept only when the workflow blob at H equals the blob at the PR base B
  ## and the PR targets main.
  result = YamlAuthorityRes(ok: false)
  let (aok, arr, aerr) = ghGetJson("repos/" & repo & "/commits/" & run.headSha &
                                   "/pulls?state=all&per_page=100")
  if not aok:
    result.err = "PR association unavailable: " & aerr
    return
  if arr.kind != JArray:
    result.err = "PR association payload is not an array"
    return
  var matches: seq[JsonNode] = @[]
  for p in items(arr):
    let headSha = jstr(at(p, "head"), "sha")
    let baseRef = jstr(at(p, "base"), "ref")
    if headSha == run.headSha and baseRef == "main":
      matches.add p
  var numbers: seq[string] = @[]
  for p in matches:
    numbers.add jsonId(p, "number")
  numbers = distinctSorted(numbers)
  # Observed quirk: after a PR is merged, commits/{head}/pulls no longer
  # returns the PR for a superseded head commit (only for the final head), and
  # a pull_request run's own pull_requests field is empty. An earlier head of
  # a merged PR would therefore be wrongly UNKNOWN. Fall back to closed PRs
  # targeting main whose closed_at is not earlier than the run's creation and
  # whose commit list contains the head sha.
  if numbers.len == 0:
    for page in 1 .. MaxPages:
      let (lok, lst, lerr) = ghGetJson("repos/" & repo & "/pulls?state=closed" &
        "&base=main&sort=updated&direction=desc&per_page=100&page=" & $page)
      if not lok:
        result.err = "closed PR list unavailable: " & lerr
        return
      if lst.kind != JArray:
        result.err = "closed PR list payload is not an array"
        return
      for p in items(lst):
        let closedAt = jstr(p, "closed_at")
        if run.createdAt.len > 0 and closedAt.len > 0 and closedAt < run.createdAt:
          continue
        let pnum = jsonId(p, "number")
        if jstr(at(p, "head"), "sha") == run.headSha:
          numbers.add pnum
          matches.add p
          continue
        let (cok, commits, cerr) = ghGetJson("repos/" & repo & "/pulls/" & pnum &
                                             "/commits?per_page=100")
        if not cok or commits.kind != JArray:
          continue
        for c in items(commits):
          if jstr(c, "sha") == run.headSha:
            numbers.add pnum
            matches.add p
            break
      if numbers.len > 0 or lst.len < 100:
        break
    numbers = distinctSorted(numbers)
    if numbers.len == 0:
      result.err = "no pull request to main is associated with head " & run.headSha
      return
  if numbers.len != 1:
    result.err = "ambiguous PR association for head " & run.headSha &
                 ": " & numbers.join(", ")
    return
  var pr = matches[0]
  for p in matches:
    if jsonId(p, "number") == numbers[0]:
      pr = p
  let baseSha = jstr(at(pr, "base"), "sha")
  if baseSha.len == 0:
    result.err = "PR base sha is absent"
    return
  let (hok, hblob, herr) = fetchBlobSha(repo, run.headSha, workflowPath)
  if not hok:
    result.err = "workflow blob at PR head unavailable: " & herr
    return
  let (bok, bblob, berr) = fetchBlobSha(repo, baseSha, workflowPath)
  if not bok:
    result.err = "workflow blob at PR base unavailable: " & berr
    return
  result.blobHead = hblob
  result.blobBase = bblob
  result.yamlRef = run.headSha
  if hblob != bblob:
    result.err = "workflow blob at PR head " & hblob &
                 " differs from the blob at PR base " & bblob &
                 "; the executed merge-ref YAML is not proven identical"
    return
  result.ok = true
  result.authority = "PR_HEAD_BASE_BLOB_EQUAL"

proc profileLiveRun(repo: string; venue: Venue; workflowPath: string;
                    run: RunSummary):
    tuple[ok: bool, profile: AttemptProfile, err: string]
    {.axiomEffect: IoEffect.} =
  if run.event != venueEvent(venue):
    return (false, AttemptProfile(), "run event '" & run.event &
            "' does not match venue '" & $venue & "'")
  if run.path != workflowPath:
    return (false, AttemptProfile(), "run workflow path '" & run.path &
            "' does not match '" & workflowPath & "'")
  if venue == vnMergeGroup and not run.headBranch.startsWith("gh-readonly-queue/"):
    return (false, AttemptProfile(), "merge_group run branch is not gh-readonly-queue/")
  if venue == vnPushMain and run.headBranch != "main":
    return (false, AttemptProfile(), "push run branch is not main")
  if run.status != "completed":
    return (true, unknownAttempt(run.runId, run.runAttempt, run.headSha,
              run.conclusion, workflowPath, run.headSha, "", "", "",
              "UNKNOWN", "run is not completed (status=" & run.status & ")"), "")
  if run.runAttempt != 1:
    return (true, unknownAttempt(run.runId, run.runAttempt, run.headSha,
              run.conclusion, workflowPath, run.headSha, "", "", "",
              "UNKNOWN", "run_attempt " & $run.runAttempt &
              " > 1: a manual re-run is excluded (its job records mix rerun-time created_at with pre-rerun timestamps); the canonical cohort is naturally occurring attempt 1 runs"), "")
  var auth = YamlAuthorityRes(ok: false)
  if venue == vnPullRequest:
    auth = resolvePullRequestYaml(repo, run, workflowPath)
  else:
    auth.yamlRef = run.headSha
    let (bok, blob, berr) = fetchBlobSha(repo, run.headSha, workflowPath)
    if not bok:
      auth.err = "workflow blob at head_sha unavailable: " & berr
    else:
      auth.ok = true
      auth.blobHead = blob
      auth.authority = "EXACT_HEAD_SHA"
  if not auth.ok:
    return (true, unknownAttempt(run.runId, run.runAttempt, run.headSha,
              run.conclusion, workflowPath, auth.yamlRef, auth.blobHead,
              auth.blobBase, auth.authority, "UNKNOWN", auth.err), "")
  let (yok, yaml, yblob, yerr) = fetchYamlVerified(repo, auth.yamlRef, workflowPath,
                                                    auth.blobHead)
  if not yok:
    return (true, unknownAttempt(run.runId, run.runAttempt, run.headSha,
              run.conclusion, workflowPath, auth.yamlRef, auth.blobHead,
              auth.blobBase, auth.authority, "UNKNOWN",
              "workflow YAML unreadable: " & yerr), "")
  let (pok, graph, perr) = parseWorkflowJobs(yaml)
  if not pok:
    return (true, unknownAttempt(run.runId, run.runAttempt, run.headSha,
              run.conclusion, workflowPath, auth.yamlRef, yblob, auth.blobBase,
              auth.authority, "FAILED", "workflow YAML parse failed: " & perr), "")
  var g = graph
  g.blobSha = yblob
  g.yamlRef = auth.yamlRef
  let (jok, records, jerr) = fetchAttemptJobs(repo, run)
  if not jok:
    return (true, unknownAttempt(run.runId, run.runAttempt, run.headSha,
              run.conclusion, workflowPath, auth.yamlRef, yblob, auth.blobBase,
              auth.authority, "UNKNOWN",
              "attempt job records unavailable: " & jerr), "")
  (true, profileAttempt(g, records, workflowPath, run.runId, run.runAttempt,
                        run.headSha, run.conclusion, auth.yamlRef, yblob,
                        auth.blobBase, auth.authority), "")

# ===========================================================================
# 6. Offline input bundle (verifiable recorded snapshot)
# ===========================================================================

proc loadInputBundle(path: string):
    tuple[ok: bool, venue: Venue, workflowPath, repo: string,
          attempts: seq[AttemptProfile], err: string]
    {.axiomEffect: IoEffect.} =
  result = (false, vnMergeGroup, "", "", @[], "")
  if not fileExists(path):
    result.err = "missing input bundle: " & path
    return
  var node: JsonNode
  try:
    node = parseJson(readFile(path))
  except CatchableError as e:
    result.err = "unparsable JSON in " & path & ": " & e.msg
    return
  if node.kind != JObject:
    result.err = "input bundle is not a JSON object"
    return
  if jstr(node, "schema_version") != InputSchemaVersion:
    result.err = "input bundle schema_version must be " & InputSchemaVersion &
                 ", got '" & jstr(node, "schema_version") & "'"
    return
  let (vok, venue) = parseVenue(jstr(node, "venue"))
  if not vok:
    result.err = "input bundle venue is not pull_request|merge_group|push_main"
    return
  let workflowPath = jstr(node, "workflow_path")
  if workflowPath.len == 0:
    result.err = "input bundle has no workflow_path"
    return
  let repo = jstr(node, "repo")
  let arr = at(node, "attempts")
  if arr.isNil or arr.kind != JArray:
    result.err = "input bundle has no attempts array"
    return
  var attempts: seq[AttemptProfile] = @[]
  for a in items(arr):
    if a.kind != JObject:
      result.err = "an attempt entry is not a JSON object"
      return
    let runId = jsonId(a, "run_id")
    let runAttempt = jint(a, "run_attempt")
    let headSha = jstr(a, "head_sha")
    let conclusion = jstr(a, "conclusion")
    let yamlRef = jstr(a, "yaml_ref")
    let blobSha = jstr(a, "blob_sha")
    let authority = jstr(a, "yaml_authority")
    let yaml = jstr(a, "yaml")
    let jobs = at(a, "jobs")
    if runId.len == 0 or runAttempt <= 0 or headSha.len == 0 or yaml.len == 0 or
       jobs.isNil or jobs.kind != JArray:
      attempts.add unknownAttempt(runId, runAttempt, headSha, conclusion,
        workflowPath, yamlRef, blobSha, "", authority, "UNKNOWN",
        "input attempt lacks run identity, yaml text, or jobs array")
      continue
    let computed = gitBlobSha(yaml)
    if blobSha.len == 0 or computed != blobSha:
      attempts.add unknownAttempt(runId, runAttempt, headSha, conclusion,
        workflowPath, yamlRef, blobSha, "", authority, "UNKNOWN",
        "recorded blob_sha does not equal the git blob sha of the supplied YAML")
      continue
    let (pok, graph, perr) = parseWorkflowJobs(yaml)
    if not pok:
      attempts.add unknownAttempt(runId, runAttempt, headSha, conclusion,
        workflowPath, yamlRef, blobSha, "", authority, "FAILED",
        "workflow YAML parse failed: " & perr)
      continue
    var g = graph
    g.blobSha = blobSha
    g.yamlRef = yamlRef
    var records: seq[JobRecord] = @[]
    for j in items(jobs):
      records.add JobRecord(
        name: jstr(j, "name"), runId: jsonId(j, "run_id"),
        runAttempt: jint(j, "run_attempt"),
        headSha: jstr(j, "head_sha"), status: jstr(j, "status"),
        conclusion: jstr(j, "conclusion"),
        startedAt: jstr(j, "started_at"),
        completedAt: jstr(j, "completed_at"),
        createdAt: jstr(j, "created_at"))
    attempts.add profileAttempt(g, records, workflowPath, runId, runAttempt,
                                headSha, conclusion, yamlRef, blobSha, "",
                                authority)
  result = (true, venue, workflowPath, repo, attempts, "")

# ===========================================================================
# 7. CLI
# ===========================================================================

func usage*(): string {.raises: [].} =
  "usage:\n" &
  "  " & ToolName & " --venue <pull_request|merge_group|push_main>\n" &
  "      --workflow <path> [--created <since>..<until>] [--run <id>[,<id>...]]\n" &
  "      [--limit " & $DefaultLimit & "] [--repo " & DefaultRepo & "]\n" &
  "      [--out DIR] [--json]\n" &
  "  " & ToolName & " --input <bundle.json> [--out DIR] [--json]\n" &
  "  " & ToolName & " --help\n\n" &
  "Live mode collects completed attempt-1 runs of one workflow at one venue\n" &
  "through GET-only gh api calls; re-runs (run_attempt > 1) are excluded because\n" &
  "their job records mix rerun-time created_at with pre-rerun timestamps.\n" &
  "--created is passed verbatim to the runs API `created` filter. --run selects\n" &
  "explicit run ids (comma separated) and verifies each run's event, workflow\n" &
  "path and attempt against --venue/--workflow. Offline --input\n" &
  "reads a recorded snapshot and verifies each YAML against its recorded git\n" &
  "blob sha. Venues are never pooled. Exit: 0 report produced, 2 unusable input.\n"

proc runCli*(args: seq[string]): CliOutcome {.axiomEffect: IoEffect.} =
  var
    venueRaw = ""
    workflowPath = ""
    createdRange = ""
    runArg = ""
    limit = DefaultLimit
    repo = DefaultRepo
    outDir = ""
    inputPath = ""
    emitJson = false
    wantHelp = false
  var i = 0
  while i < args.len:
    template needValue(): string =
      if i + 1 >= args.len:
        return CliOutcome(code: ExitInputError,
                          errText: ToolName & ": missing value for " & args[i] & "\n")
      i = i + 1
      args[i]
    let arg = args[i]
    case arg
    of "--venue": venueRaw = needValue()
    of "--workflow": workflowPath = needValue()
    of "--created": createdRange = needValue()
    of "--run": runArg = needValue()
    of "--limit":
      let raw = needValue()
      try:
        limit = parseInt(raw)
      except ValueError:
        return CliOutcome(code: ExitInputError,
                          errText: ToolName & ": --limit expects an integer, got '" &
                                  raw & "'\n")
      if limit < 1:
        return CliOutcome(code: ExitInputError,
                          errText: ToolName & ": --limit must be >= 1\n")
    of "--repo": repo = needValue()
    of "--out": outDir = needValue()
    of "--input": inputPath = needValue()
    of "--json": emitJson = true
    of "--help", "-h": wantHelp = true
    else:
      return CliOutcome(code: ExitInputError,
                        errText: ToolName & ": unknown argument '" & arg & "'\n" &
                                usage())
    i = i + 1

  if wantHelp:
    return CliOutcome(code: ExitProduced, outText: usage())

  var venue = vnMergeGroup
  var attempts: seq[AttemptProfile] = @[]
  if inputPath.len > 0:
    if venueRaw.len > 0 or workflowPath.len > 0 or runArg.len > 0:
      return CliOutcome(code: ExitInputError,
                        errText: ToolName & ": --input cannot be combined with " &
                                "--venue/--workflow/--run\n")
    let (ok, v, wf, bundledRepo, att, err) = loadInputBundle(inputPath)
    if not ok:
      return CliOutcome(code: ExitInputError,
                        errText: ToolName & ": input bundle unusable: " & err & "\n")
    venue = v
    workflowPath = wf
    attempts = att
    if repo == DefaultRepo and bundledRepo.len > 0:
      repo = bundledRepo
  else:
    if venueRaw.len == 0 or workflowPath.len == 0:
      return CliOutcome(code: ExitInputError,
                        errText: ToolName & ": --venue and --workflow are required " &
                                "in live mode\n" & usage())
    let (vok, v) = parseVenue(venueRaw)
    if not vok:
      return CliOutcome(code: ExitInputError,
                        errText: ToolName & ": --venue expects pull_request|" &
                                "merge_group|push_main, got '" & venueRaw & "'\n")
    venue = v
    var runs: seq[RunSummary] = @[]
    if runArg.len > 0:
      for part in runArg.split(','):
        let t = part.strip()
        if t.len == 0:
          continue
        let (dok, run, derr) = fetchRunDetail(repo, t)
        if not dok:
          return CliOutcome(code: ExitInputError,
                            errText: ToolName & ": run " & t & " unavailable: " &
                                    derr & "\n")
        runs.add run
    else:
      let (lok, listed, lerr) = fetchRunList(repo, venue, workflowPath, createdRange)
      if not lok:
        return CliOutcome(code: ExitInputError,
                          errText: ToolName & ": workflow runs unavailable: " &
                                  lerr & "\n")
      runs = listed
      if runs.len > limit:
        runs.setLen(limit)
    if runs.len == 0:
      return CliOutcome(code: ExitInputError,
                        errText: ToolName & ": no completed " & $venue &
                                " runs of " & workflowPath & " were found\n")
    for run in runs:
      let (ok, prof, err) = profileLiveRun(repo, venue, workflowPath, run)
      if not ok:
        return CliOutcome(code: ExitInputError,
                          errText: ToolName & ": run " & run.runId & " rejected: " &
                                  err & "\n")
      attempts.add prof

  let cohort = buildCohort(venue, workflowPath, attempts)
  let report = reportJson(venue, workflowPath, repo, createdRange, attempts, cohort)
  var outText = renderMarkdown(venue, workflowPath, repo, createdRange,
                               attempts, cohort)
  if emitJson:
    outText = pretty(report, indent = 2) & "\n"
  var reportPath = ""
  var markdownPath = ""
  if outDir.len > 0:
    createDir(outDir)
    reportPath = outDir / (ToolName & "_report.json")
    markdownPath = outDir / (ToolName & "_report.md")
    writeFile(reportPath, pretty(report, indent = 2) & "\n")
    writeFile(markdownPath, renderMarkdown(venue, workflowPath, repo,
              createdRange, attempts, cohort))
  CliOutcome(code: ExitProduced, outText: outText, errText: "",
             reportPath: reportPath, markdownPath: markdownPath)

proc main() {.axiomEffect: IoEffect.} =
  let outcome = runCli(commandLineParams())
  if outcome.outText.len > 0:
    stdout.write(outcome.outText)
  if outcome.errText.len > 0:
    stderr.write(outcome.errText)
  if outcome.reportPath.len > 0:
    echo ToolName & ": wrote " & outcome.reportPath & " and " & outcome.markdownPath
  quit(outcome.code)

when isMainModule:
  main()
