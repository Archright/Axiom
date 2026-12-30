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
##   * Per attempt gating chain (§2.5.2, last-finisher attribution): the sink
##     is the bucket with the latest completed_at and each step follows the
##     need whose bucket completed last (ties by job id). Each step reports
##     join wait, queue wait, and signed weight; the chain sum and the wall
##     residue are reported and never absorbed. This is timestamp-grounded
##     causal attribution. The §2.5 longest-path labels remain canonical DAG
##     quantities, but when the longest path is a wait chain into a gather
##     node they must not be read as causal attribution.
##   * Queue decomposition is inherited from the observer UNCHANGED:
##     first-batch queueing and dependency handoff are reported separately and
##     never summed (spec §2.3 rules 2 and 4).
##   * Venue (pull_request / merge_group / push(main)) is an input selector and
##     a separate report. Venues are never pooled into one cohort.
##   * Cohort populations are never pooled: wall covers every MEASURED
##     attempt; critical path exact covers MEASURED attempts whose edge weights
##     are all observed; a lower-bound attempt is reported only in a separate
##     lower-bound distribution; node histograms cover exact measured attempts
##     (any conclusion); queue and edge distributions cover exact SUCCESSFUL
##     measured attempts; the dominance observation uses exact SUCCESSFUL
##     measured attempts for both its numerator and its denominator.
##   * Cohort percentiles use the canonical Hyndman-Fan type 7 estimator
##     (`r7Percentile`). p95 is withheld below n = 20 (`INCOMPLETE`); a p50 is
##     emitted whenever n >= 1. For queue and edge distributions the floor
##     counts DISTINCT RUNS, not edges or samples: one run with many edges is
##     not 20 samples. The dominance observation requires >= 20 exact
##     successful measured attempts and is explicitly diagnostic only:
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
##   pull_request: the run's head_sha is the PR head, and the workflow runs
##     from the merge of the head with the PR base at run time. The profiler
##     binds PR identity through the run's check suite, a complete single-page
##     commits/{head}/pulls list, or a complete single-page head-branch lookup
##     restricted to PRs targeting main whose head or commit list contains the
##     run head; any ambiguity or incomplete page is UNKNOWN. The YAML proof is
##     time-scoped: the workflow blob at the run head must equal the blob at
##     the newest main commit touching that workflow at or before the run's
##     created_at. The post-merge PR base sha is never used. Otherwise the
##     attempt is UNKNOWN, never substituted.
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
  SchemaVersion* = "axiom.ci_critical_path_profile.v2"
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

  GatingStep* = object
    ## §2.5.2 last-finisher attribution step (diagnostic, not §2.5 critical path).
    jobId*: string
    predecessor*: string         ## last-finishing need; "" for the chain source
    joinWaitSeconds*: int        ## max(0, created_at(n) - completed_at(predecessor))
    queueWaitSeconds*: int       ## max(0, started_at(n) - created_at(n))
    weightSeconds*: int          ## w(n), signed §2.5 bucket interval

  AttemptProfile* = object
    runId*: string
    runAttempt*: int
    headSha*: string
    conclusion*: string
    scopeMode*: string           ## func-first-oracle scope_mode from the job log; "" unknown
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
    gatingChain*: seq[GatingStep]  ## §2.5.2 last-finisher chain, source -> sink
    gatingChainSeconds*: int       ## sum of join + queue + weight over the chain; -1 unavailable
    gatingResidueSeconds*: int     ## wallSeconds - gatingChainSeconds; 0 unavailable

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
    criticalN*: int              ## exact measured attempts (any conclusion) where floatSeconds == 0
    successCriticalN*: int       ## exact SUCCESSFUL measured attempts where floatSeconds == 0
    weight*: CohortStat
    floatStat*: CohortStat
    savingCap*: CohortStat

  EdgeStat* = object
    ## One declared dependency edge. Sample unit is the RUN (one edge per attempt),
    ## population is exact successful measured attempts.
    fromJob*: string
    toJob*: string
    sampleN*: int                ## distinct exact successful runs carrying this edge
    bindingCount*: int           ## those where the edge was the binding predecessor
    bindingRatio*: float         ## bindingCount / exactSuccessN
    wait*: CohortStat
    joinSlack*: CohortStat

  FirstBatchStat* = object
    ## One batch-0 job (a job with no needs). Sample unit is the RUN; population
    ## is exact successful measured attempts. Never pooled with another job.
    jobId*: string
    sampleN*: int                ## distinct exact successful runs with this sample
    wait*: CohortStat

  ModeStat* = object
    ## Diagnostic stratification by func-first-oracle scope_mode (from the job
    ## log; "" -> UNKNOWN). Never inferred from file paths.
    scopeMode*: string
    n*: int
    wall*: CohortStat
    criticalPathExact*: CohortStat

  Dominance* = object
    status*: string              ## INCOMPLETE | DOMINANCE_OBSERVED | NO_DOMINANCE
    jobId*: string
    sampleN*: int
    criticalCount*: int          ## exact successful attempts where the node was on the CP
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
    criticalPathExact*: CohortStat     ## non-lower-bound MEASURED attempts
    criticalPathLowerBound*: CohortStat ## lower-bound MEASURED attempts only (never pooled with exact)
    firstBatch*: CohortStat
    handoff*: CohortStat
    firstBatchRuns*: int
    handoffRuns*: int
    queueMeasuredN*: int
    nodeStats*: seq[NodeStat]
    edgeStats*: seq[EdgeStat]
    firstBatchStats*: seq[FirstBatchStat]
    modeStats*: seq[ModeStat]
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

func cohortStatRuns*(values: seq[int]; sampleRuns: int): CohortStat {.raises: [].} =
  ## Distribution whose p95 floor counts DISTINCT RUNS, not array elements: one
  ## run contributing many edge samples must not satisfy the n >= 20 floor.
  result = cohortStat(values)
  if result.p95Status == "MEASURED" and sampleRuns < P95MinN:
    result.p95 = 0.0
    result.p95Status = P95Incomplete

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

func bestPath(p: Paths; order: seq[string]): seq[string] {.raises: [].} =
  ## Same tie rule as the observer: highest dist, then lowest index.
  var best = -1
  for i in 0 ..< order.len:
    if best < 0 or p.dist[i] > p.dist[best] or
       (p.dist[i] == p.dist[best] and i < best):
      best = i
  result = @[]
  var cur = best
  while cur >= 0:
    result.add order[cur]
    cur = p.prev[cur]
  result.reverse()

func computeGatingChain*(order: seq[string];
                         needs: seq[tuple[jobId, need: string]];
                         bOf: seq[Bucket]; weights: seq[int]):
    tuple[ok: bool, chain: seq[GatingStep], seconds: int] {.raises: [].} =
  ## §2.5.2 last-finisher attribution. Deterministic: the sink is the declared
  ## job whose bucket has the latest completed_at (ties by job id); each step
  ## follows the need whose bucket completed_at is latest (ties by job id).
  ## Unobserved completion or created/started instant, or a cycle, makes the
  ## chain unavailable: a partial chain is never emitted.
  let n = order.len
  if n == 0 or bOf.len != n or weights.len != n:
    return (false, @[], 0)
  var indexOf = initTable[string, int]()
  for i, id in order:
    indexOf[id] = i
  var sink = -1
  var sinkAt = low(int64)
  for i in 0 ..< n:
    let c = epochOf(bOf[i].completedAt)
    if c < 0:
      continue
    if sink < 0 or c > sinkAt or (c == sinkAt and order[i] < order[sink]):
      sink = i
      sinkAt = c
  if sink < 0:
    return (false, @[], 0)
  var revIdx: seq[int] = @[]
  var seen = initTable[string, bool]()
  var cur = sink
  while true:
    if seen.getOrDefault(order[cur], false):
      return (false, @[], 0)
    seen[order[cur]] = true
    revIdx.add cur
    var best = -1
    var bestAt = low(int64)
    var hasNeed = false
    for e in needs:
      if e.jobId != order[cur]:
        continue
      hasNeed = true
      let p = indexOf.getOrDefault(e.need, -1)
      if p < 0:
        return (false, @[], 0)
      let pc = epochOf(bOf[p].completedAt)
      if pc < 0:
        return (false, @[], 0)
      if best < 0 or pc > bestAt or (pc == bestAt and order[p] < order[best]):
        best = p
        bestAt = pc
    if not hasNeed:
      break
    if best < 0:
      return (false, @[], 0)
    cur = best
  var chainIdx = revIdx
  chainIdx.reverse()
  var chain: seq[GatingStep] = @[]
  var total = 0
  for k, idx in chainIdx:
    let created = epochOf(bOf[idx].createdAt)
    let started = epochOf(bOf[idx].startedAt)
    if created < 0 or started < 0:
      return (false, @[], 0)
    var joinWait = 0
    var pred = ""
    if k > 0:
      let pidx = chainIdx[k - 1]
      pred = order[pidx]
      let pc = epochOf(bOf[pidx].completedAt)
      if pc < 0:
        return (false, @[], 0)
      joinWait = max(0, int(created - pc))
    let queueWait = max(0, int(started - created))
    let w = weights[idx]
    total += joinWait + queueWait + w
    chain.add GatingStep(jobId: order[idx], predecessor: pred,
                         joinWaitSeconds: joinWait,
                         queueWaitSeconds: queueWait,
                         weightSeconds: w)
  (true, chain, total)

func parityProblem*(dpMax: int; dpPath: seq[string]; dpLowerBound: bool;
                   canonicalSeconds: int; canonicalPath: seq[string];
                   canonicalLowerBound: bool): string {.raises: [].} =
  ## "" when the auxiliary DP baseline equals the canonical observer result
  ## exactly (length, path, lower-bound flag); otherwise the reason text. A
  ## non-empty result is a fail-closed UNKNOWN in profileAttempt.
  if dpMax != canonicalSeconds or dpPath != canonicalPath or
     dpLowerBound != canonicalLowerBound:
    return "baseline DP disagrees with the canonical observer: dp=" &
      $dpMax & " canonical=" & $canonicalSeconds & " dp_path=" &
      dpPath.join(">") & " canonical_path=" & canonicalPath.join(">") &
      " dp_lower_bound=" & $dpLowerBound & " canonical_lower_bound=" &
      $canonicalLowerBound
  ""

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
    result.criticalPathSeconds = 0
    result.criticalPath = @[]
    return
  # Baseline parity with the canonical observer. The auxiliary DP exists only
  # to compute counterfactuals; its baseline answer MUST equal measureWorkflowDag
  # exactly (length, path, lower-bound flag). A mismatch is a fail-closed
  # UNKNOWN: no slack or saving cap is emitted from a divergent DAG reading.
  let cp = d.criticalPathSeconds
  let parity = parityProblem(maxDistance(base), bestPath(base, order),
                             base.lowerBound, cp, d.criticalPath, d.lowerBound)
  if parity.len > 0:
    result.dagStatus = $dsUnknown
    result.reason = parity
    result.criticalPathSeconds = 0
    result.criticalPath = @[]
    return

  # §2.5.2 gating chain: timestamp-grounded last-finisher attribution. This is
  # diagnostic and never changes the §2.5 DP quantities above.
  let gc = computeGatingChain(order, graph.needs, bOf, weights)
  if gc.ok:
    result.gatingChain = gc.chain
    result.gatingChainSeconds = gc.seconds
    result.gatingResidueSeconds = result.wallSeconds - gc.seconds
    if result.gatingResidueSeconds < 0:
      result.anomalies.add "gating chain exceeds wall (negative residue)"
  else:
    result.gatingChain = @[]
    result.gatingChainSeconds = -1
    result.gatingResidueSeconds = 0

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
  ## Cohort aggregation. Populations are kept separate and never pooled:
  ##   * wall: every MEASURED attempt (any conclusion, lower-bound included);
  ##   * criticalPathExact: MEASURED attempts with no unknown edge weight;
  ##   * criticalPathLowerBound: MEASURED attempts with at least one unknown
  ##     edge weight (a lower bound is never given the exact distribution);
  ##   * node histograms: exact measured attempts (any conclusion);
  ##   * queue and edge distributions: exact SUCCESSFUL measured attempts, one
  ##     sample per run, and the p95 floor counts distinct runs;
  ##   * dominance: exact SUCCESSFUL measured attempts only.
  result = CohortReport(venue: venue, workflowPath: workflowPath)
  result.attemptsN = attempts.len
  var wallVals, cpExactVals, cpLowerVals: seq[int] = @[]
  var firstBatchVals, handoffVals: seq[int] = @[]
  var firstBatchRuns = 0
  var handoffRuns = 0
  var cpSuccessExactVals: seq[int] = @[]
  var fbJobOrder: seq[string] = @[]
  var fbJobVals = initTable[string, seq[int]]()
  for a in attempts:
    case a.dagStatus
    of "MEASURED":
      inc result.measuredN
      wallVals.add a.wallSeconds
      if a.lowerBound:
        cpLowerVals.add a.criticalPathSeconds
      else:
        inc result.exactN
        cpExactVals.add a.criticalPathSeconds
        if a.conclusion == "success":
          inc result.exactSuccessN
          cpSuccessExactVals.add a.criticalPathSeconds
      if a.queue.status == "MEASURED":
        inc result.queueMeasuredN
        # Queue and edge distributions share one population: exact successful
        # measured attempts. A failed or lower-bound attempt never shapes them.
        if a.conclusion == "success" and not a.lowerBound:
          var fbHere = false
          for s in a.queue.firstBatch:
            firstBatchVals.add s.seconds
            fbHere = true
            if not fbJobVals.hasKey(s.jobId):
              fbJobOrder.add s.jobId
            fbJobVals.mgetOrPut(s.jobId, @[]).add s.seconds
          if fbHere:
            inc firstBatchRuns
          if a.queue.handoff.len > 0:
            inc handoffRuns
          for s in a.queue.handoff:
            handoffVals.add s.seconds
    of "FAILED": inc result.failedN
    else: inc result.unknownN
  result.wall = cohortStat(wallVals)
  result.criticalPathExact = cohortStat(cpExactVals)
  result.criticalPathLowerBound = cohortStat(cpLowerVals)
  result.firstBatch = cohortStatRuns(firstBatchVals, firstBatchRuns)
  result.handoff = cohortStatRuns(handoffVals, handoffRuns)
  result.firstBatchRuns = firstBatchRuns
  result.handoffRuns = handoffRuns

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
  var weightVals = initTable[string, seq[int]]()
  var floatVals = initTable[string, seq[int]]()
  var capVals = initTable[string, seq[int]]()
  var successCapVals = initTable[string, seq[int]]()
  var critCount = initTable[string, int]()
  var successCritCount = initTable[string, int]()
  var edgeOrder: seq[string] = @[]
  var edgeIndex = initTable[string, int]()
  var edgeWaitVals = initTable[string, seq[int]]()
  var edgeSlackVals = initTable[string, seq[int]]()
  var edgeBinding = initTable[string, int]()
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
          if nd.onCriticalPath:
            successCritCount[nd.jobId] = successCritCount.getOrDefault(nd.jobId, 0) + 1
    for e in a.edges:
      let key = e.fromJob & "\x1f" & e.toJob
      if not edgeIndex.hasKey(key):
        edgeIndex[key] = edgeOrder.len
        edgeOrder.add key
        edgeWaitVals[key] = @[]
        edgeSlackVals[key] = @[]
        edgeBinding[key] = 0
      if a.conclusion == "success" and not a.lowerBound:
        edgeWaitVals.mgetOrPut(key, @[]).add e.waitSeconds
        edgeSlackVals.mgetOrPut(key, @[]).add e.joinSlackSeconds
        if e.binding:
          edgeBinding[key] = edgeBinding.getOrDefault(key, 0) + 1
  for id in ids:
    result.nodeStats.add NodeStat(
      jobId: id, n: weightVals.getOrDefault(id, @[]).len,
      criticalN: critCount.getOrDefault(id, 0),
      successCriticalN: successCritCount.getOrDefault(id, 0),
      weight: cohortStat(weightVals.getOrDefault(id, @[])),
      floatStat: cohortStat(floatVals.getOrDefault(id, @[])),
      savingCap: cohortStat(capVals.getOrDefault(id, @[])))
  edgeOrder.sort()
  for key in edgeOrder:
    let parts = key.split('\x1f')
    let sampleN = edgeWaitVals.getOrDefault(key, @[]).len
    let bindN = edgeBinding.getOrDefault(key, 0)
    result.edgeStats.add EdgeStat(
      fromJob: (if parts.len > 0: parts[0] else: ""),
      toJob: (if parts.len > 1: parts[1] else: ""),
      sampleN: sampleN, bindingCount: bindN,
      bindingRatio: (if result.exactSuccessN > 0: float(bindN) / float(result.exactSuccessN) else: 0.0),
      wait: cohortStatRuns(edgeWaitVals.getOrDefault(key, @[]), sampleN),
      joinSlack: cohortStatRuns(edgeSlackVals.getOrDefault(key, @[]), sampleN))
  fbJobOrder.sort()
  for jid in fbJobOrder:
    let vals = fbJobVals.getOrDefault(jid, @[])
    result.firstBatchStats.add FirstBatchStat(
      jobId: jid, sampleN: vals.len,
      wait: cohortStatRuns(vals, vals.len))

  # Diagnostic mode stratification (scope_mode from the func-first-oracle log).
  # Rows are (scope_mode, has_negative_weight) and are never merged across
  # modes; a full-fallback run is not pooled with a scoped run.
  var modeOrder: seq[string] = @[]
  var modeIdx = initTable[string, int]()
  var modeWall = initTable[string, seq[int]]()
  var modeCp = initTable[string, seq[int]]()
  var modeRuns = initTable[string, int]()
  for a in attempts:
    if a.dagStatus != "MEASURED":
      continue
    var neg = false
    for nd in a.nodes:
      if nd.weightSeconds < 0:
        neg = true
    let mode = (if a.scopeMode.len > 0: a.scopeMode else: "UNKNOWN") &
               (if neg: "+negative_weight" else: "")
    if not modeIdx.hasKey(mode):
      modeIdx[mode] = modeOrder.len
      modeOrder.add mode
      modeWall[mode] = @[]
      modeCp[mode] = @[]
    modeWall.mgetOrPut(mode, @[]).add a.wallSeconds
    modeRuns[mode] = modeRuns.getOrDefault(mode, 0) + 1
    if not a.lowerBound:
      modeCp.mgetOrPut(mode, @[]).add a.criticalPathSeconds
  modeOrder.sort()
  for mode in modeOrder:
    result.modeStats.add ModeStat(scopeMode: mode,
      n: modeWall.getOrDefault(mode, @[]).len,
      wall: cohortStatRuns(modeWall.getOrDefault(mode, @[]), modeRuns.getOrDefault(mode, 0)),
      criticalPathExact: cohortStatRuns(modeCp.getOrDefault(mode, @[]), modeRuns.getOrDefault(mode, 0)))

  # Dominance observation (diagnostic only; never a target verdict).
  # Fail-closed: numerator and denominator are the SAME population (exact
  # successful measured attempts); INCOMPLETE below the sample floor;
  # NO_DOMINANCE unless one node is on the canonical critical path in
  # >= 9/10 exact successful attempts, has a unique highest median saving cap,
  # and that median cap is material (>= 5 s and >= 5% of the median exact
  # successful critical path).
  result.dominance = Dominance(status: "INCOMPLETE", sampleN: result.exactSuccessN,
                               reason: "fewer than " & $DominanceMinN &
                                 " exact successful measured attempts")
  if result.exactSuccessN < DominanceMinN:
    return
  let cpMedian = cohortStat(cpSuccessExactVals).p50
  let capFloor = max(5.0, 0.05 * cpMedian)
  var candidates: seq[string] = @[]
  var caps = initTable[string, float]()
  for st in result.nodeStats:
    if st.successCriticalN * DominanceDen >= DominanceNum * result.exactSuccessN:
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
    result.dominance.reason = "tie in median saving cap among nodes on the critical path in at least 9/10 exact successful attempts"
    return
  result.dominance.status = "DOMINANCE_OBSERVED"
  result.dominance.jobId = bestId
  result.dominance.criticalCount = successCritCount.getOrDefault(bestId, 0)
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

func gatingJson(a: AttemptProfile): JsonNode {.raises: [].} =
  var arr = newJArray()
  for s in a.gatingChain:
    arr.add %*{"job_id": s.jobId, "predecessor": s.predecessor,
               "join_wait_seconds": s.joinWaitSeconds,
               "queue_wait_seconds": s.queueWaitSeconds,
               "weight_seconds": s.weightSeconds}
  arr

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
    "scope_mode": a.scopeMode,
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
    "queue": queueJson(a.queue),
    "gating_chain": gatingJson(a),
    "gating_chain_seconds": a.gatingChainSeconds,
    "gating_residue_seconds": a.gatingResidueSeconds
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
      "success_critical_path_count": st.successCriticalN,
      "success_critical_path_share": (if cohort.exactSuccessN > 0: float(st.successCriticalN) / float(cohort.exactSuccessN) else: 0.0),
      "weight": statJson(st.weight),
      "total_float": statJson(st.floatStat),
      "saving_cap": statJson(st.savingCap)
    }
  var es = newJArray()
  for e in cohort.edgeStats:
    es.add %*{
      "from": e.fromJob, "to": e.toJob,
      "sample_n": e.sampleN,
      "binding_count": e.bindingCount,
      "binding_ratio": e.bindingRatio,
      "wait": statJson(e.wait),
      "join_slack": statJson(e.joinSlack)
    }
  var fbByJob = newJArray()
  for f in cohort.firstBatchStats:
    fbByJob.add %*{"job_id": f.jobId, "sample_n": f.sampleN, "wait": statJson(f.wait)}
  var ms = newJArray()
  for m in cohort.modeStats:
    ms.add %*{
      "scope_mode": m.scopeMode,
      "n": m.n,
      "wall": statJson(m.wall),
      "critical_path_exact": statJson(m.criticalPathExact)
    }
  %*{
    "schema_version": SchemaVersion,
    "tool": ToolName,
    "repo": repo,
    "venue": $venue,
    "workflow_path": workflowPath,
    "created_range": createdRange,
    "estimator": {"p50": "hyndman-fan-7", "p95": "hyndman-fan-7",
                  "p95_min_n": P95MinN, "p95_floor_unit": "runs"},
    "binding": {
      "node_weight": "signed bucket max(completed_at) - min(started_at) (§2.5)",
      "edge_weight": "max(0, consumer bucket min created_at - producer bucket max completed_at) (§2.5)",
      "total_float_seconds": "criticalPathSeconds - dist(n) - (suf(n) - w(n))",
      "saving_cap_seconds": "criticalPathSeconds - criticalPathSeconds(with w(n) = 0)",
      "join_slack_seconds": "(dist(n) - w(n)) - (dist(p) + e(p -> n)); 0 = binding predecessor",
      "gating_chain": "§2.5.2 last-finisher attribution: sink = latest bucket completed_at; each step follows the need with latest bucket completed_at (ties by job id); join_wait = max(0, created_at(n) - completed_at(pred)), queue_wait = max(0, started_at(n) - created_at(n)), weight = signed w(n); gating_chain_seconds = sum(join + queue + weight); gating_residue_seconds = wall - gating_chain_seconds (never absorbed; -1 chain seconds means unavailable); diagnostic only, does not replace criticalPathSeconds",
      "queue": "first_batch and handoff are separate; never summed; g(j) is not called queue wait",
      "queue_p95_floor": "first_batch/handoff and edge distributions use exact successful measured attempts; p95 is declared only when at least 20 DISTINCT RUNS contributed a sample",
      "venue": "one event per report; venues are never pooled",
      "yaml_authority": "merge_group/push: blob at head_sha; pull_request: workflow blob at head_sha equals the main blob at the newest main commit touching the workflow at or before run.created_at (PR_TIME_SCOPED_MAIN_BLOB_EQUAL); offline: recorded blob_sha == git blob sha of provided YAML",
      "populations": "wall = all MEASURED; critical_path_exact = MEASURED with no unknown edge weight; critical_path_lower_bound = MEASURED with at least one unknown edge weight (never pooled with exact); node histograms = exact measured attempts; queue and edge distributions = exact SUCCESSFUL measured attempts (one sample per run); dominance = exact SUCCESSFUL measured attempts only (same numerator and denominator)",
      "dominance_rule": "INCOMPLETE below 20 exact successful measured attempts; else nodes on the canonical critical path in >= 9/10 exact successful attempts with a unique highest median saving cap >= max(5 s, 5% of the median exact-successful critical path); diagnostic only, never target selection",
      "scope_mode": "read from the func-first-oracle job log (last 'scope_mode=<token>' line); absent -> UNKNOWN; never inferred from file paths; mode rows are never merged across modes"
    },
    "target_selection_authority": TargetAuthority,
    "cohort": {
      "attempts_n": cohort.attemptsN,
      "measured_n": cohort.measuredN,
      "failed_n": cohort.failedN,
      "unknown_n": cohort.unknownN,
      "exact_n": cohort.exactN,
      "exact_success_n": cohort.exactSuccessN,
      "lower_bound_n": cohort.measuredN - cohort.exactN,
      "queue_measured_n": cohort.queueMeasuredN,
      "queue_first_batch_runs": cohort.firstBatchRuns,
      "queue_handoff_runs": cohort.handoffRuns,
      "wall": statJson(cohort.wall),
      "critical_path_exact": statJson(cohort.criticalPathExact),
      "critical_path_lower_bound": statJson(cohort.criticalPathLowerBound),
      "queue_first_batch": statJson(cohort.firstBatch),
      "queue_handoff": statJson(cohort.handoff),
      "queue_first_batch_by_job": fbByJob,
      "nodes": ns,
      "edges": es,
      "modes": ms,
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
             $cohort.exactSuccessN & "; lower-bound measured: " &
             $(cohort.measuredN - cohort.exactN) & "\n"
  result.add "- workflow wall (all measured attempts): " & fmtStat(cohort.wall) & "\n"
  result.add "- critical path, exact: " & fmtStat(cohort.criticalPathExact) & "\n"
  result.add "- critical path, lower bound (separate population, never pooled with exact): " &
             fmtStat(cohort.criticalPathLowerBound) & "\n"
  result.add "- queue first batch (runner assignment): " &
             fmtStat(cohort.firstBatch) & " (runs " & $cohort.firstBatchRuns & ")\n"
  result.add "- queue handoff (dependency release): " &
             fmtStat(cohort.handoff) & " (runs " & $cohort.handoffRuns & ")\n"
  result.add "- queue aggregates are separate and never summed; `g(j)` is not " &
             "called queue wait (spec §2.3)\n"
  result.add "- dominance observation: **" & cohort.dominance.status & "**"
  if cohort.dominance.jobId.len > 0:
    result.add " `" & cohort.dominance.jobId & "` (" &
               $cohort.dominance.criticalCount & "/" &
               $cohort.dominance.sampleN & " exact successful attempts)"
  result.add " - " & cohort.dominance.reason & "\n\n"

  result.add "### Bucket statistics\n\n"
  result.add "| job id | weight p50/p95 | float p50 | saving cap p50 | critical path count (all exact) | critical path count (exact success) |\n"
  result.add "|---|---|---|---:|---:|---:|\n"
  for st in cohort.nodeStats:
    result.add "| `" & st.jobId & "` | " & fmtStat(st.weight) & " | " &
               fmtOne(st.floatStat.p50) & " | " & fmtOne(st.savingCap.p50) &
               " | " & $st.criticalN & "/" & $cohort.exactN & " | " &
               $st.successCriticalN & "/" & $cohort.exactSuccessN & " |\n"

  result.add "\n### Edge cohort (exact successful attempts, one sample per run)\n\n"
  result.add "| edge | sample runs | binding count | binding ratio | wait s p50/p95 | join slack s p50/p95 |\n"
  result.add "|---|---:|---:|---:|---|---|\n"
  for e in cohort.edgeStats:
    result.add "| `" & e.fromJob & "` -> `" & e.toJob & "` | " & $e.sampleN &
               " | " & $e.bindingCount & " | " & fmtOne(e.bindingRatio) &
               " | " & fmtStat(e.wait) & " | " & fmtStat(e.joinSlack) & " |\n"

  result.add "\n### First-batch cohort by batch-0 job (exact successful attempts, one sample per run)\n\n"
  result.add "| job id | sample runs | wait s p50/p95 |\n"
  result.add "|---|---:|---|\n"
  for f in cohort.firstBatchStats:
    result.add "| `" & f.jobId & "` | " & $f.sampleN & " | " & fmtStat(f.wait) & " |\n"

  result.add "\n### Mode rows (diagnostic stratification; rows are never merged)\n\n"
  result.add "| scope mode | runs | wall p50/p95 | exact critical path p50/p95 |\n"
  result.add "|---|---:|---|---|\n"
  for m in cohort.modeStats:
    result.add "| `" & m.scopeMode & "` | " & $m.n & " | " &
               fmtStat(m.wall) & " | " & fmtStat(m.criticalPathExact) & " |\n"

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
    if a.scopeMode.len > 0:
      result.add "- scope mode (func-first-oracle log): " & a.scopeMode & "\n"
    if a.anomalies.len > 0:
      result.add "- anomalies: " & a.anomalies.join("; ") & "\n"
    if a.queue.status.len > 0:
      result.add "- queue status: " & a.queue.status &
                 " (first batch and handoff reported separately)\n"
    if a.gatingChain.len > 0:
      var chainText = ""
      for k, s in a.gatingChain:
        if k > 0:
          chainText.add " -> "
        chainText.add "`" & s.jobId & "`"
      result.add "- gating chain (last-finisher, §2.5.2): " & chainText &
                 "; chain sum " & $a.gatingChainSeconds & "s; residue " &
                 $a.gatingResidueSeconds & "s (never absorbed)\n"
      result.add "\n| gating step | predecessor | join wait s | queue wait s | weight s |\n"
      result.add "|---|---|---:|---:|---:|\n"
      for s in a.gatingChain:
        result.add "| `" & s.jobId & "` | `" & s.predecessor & "` | " &
                   $s.joinWaitSeconds & " | " & $s.queueWaitSeconds & " | " &
                   $s.weightSeconds & " |\n"
    else:
      result.add "- gating chain: unavailable (fail-closed; no partial chain emitted)\n"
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
    checkSuiteId*: string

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
    createdAt: jstr(node, "created_at"), path: jstr(node, "path"),
    checkSuiteId: jsonId(node, "check_suite_id")), "")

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
        path: p, checkSuiteId: jsonId(r, "check_suite_id"))
    if chunk.len < 100:
      break
  runs.sort(proc (a, b: RunSummary): int =
    result = cmp(b.createdAt, a.createdAt)
    if result == 0:
      result = cmp(b.runId, a.runId))
  (true, runs, "")

proc scopeModeFromLog*(log: string): string {.raises: [].} =
  ## Last `scope_mode=<token>` occurrence in the attempt's func-first-oracle
  ## job log; "" when absent (UNKNOWN; never inferred from file paths).
  result = ""
  for line in log.splitLines():
    let idx = line.rfind("scope_mode=")
    if idx < 0:
      continue
    var tok = ""
    for ch in line[idx + "scope_mode=".len .. ^1]:
      if ch in {'a'..'z', 'A'..'Z', '0'..'9', '_', '-'}:
        tok.add ch
      else:
        break
    if tok.len > 0:
      result = tok

proc fetchScopeMode(repo, oracleJobId: string): string {.axiomEffect: IoEffect.} =
  ## Reads scope_mode from the func-first-oracle job log of this attempt; the
  ## job id comes from the same attempt-exact job listing as the DAG records.
  ## An absent job or an unreadable log yields "" (UNKNOWN), never a guess.
  if oracleJobId.len == 0:
    return ""
  let (output, code) = execCmdEx("gh api " & quoteShell("repos/" & repo &
    "/actions/jobs/" & oracleJobId & "/logs"))
  if code != 0:
    return ""
  scopeModeFromLog(output)

proc fetchAttemptJobs(repo: string; run: RunSummary):
    tuple[ok: bool, records: seq[JobRecord], oracleJobId: string, err: string]
    {.axiomEffect: IoEffect.} =
  if run.runAttempt <= 0:
    return (false, @[], "", "run " & run.runId & " reports no run_attempt")
  var records: seq[JobRecord] = @[]
  var oracleJobId = ""
  for page in 1 .. MaxPages:
    let (ok, node, err) = ghGetJson("repos/" & repo & "/actions/runs/" & run.runId &
      "/attempts/" & $run.runAttempt & "/jobs?per_page=100&page=" & $page)
    if not ok:
      return (false, @[], "", err)
    let jobs = at(node, "jobs")
    if jobs.isNil or jobs.kind != JArray:
      return (false, @[], "", "jobs is not an array")
    for j in items(jobs):
      if jstr(j, "name") == "func-first-oracle" and oracleJobId.len == 0:
        oracleJobId = jsonId(j, "id")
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
  (true, records, oracleJobId, "")

type
  YamlAuthorityRes = object
    ok: bool
    yamlRef: string
    blobHead: string
    blobBase: string
    authority: string
    err: string

func prAssociationDecision*(numbers: seq[string]):
    tuple[ok: bool, reason: string] {.raises: [].} =
  ## Fail-closed PR uniqueness: exactly one distinct main-targeting PR.
  let uniq = distinctSorted(numbers)
  if uniq.len == 0:
    return (false, "no pull request to main is associated with the run head")
  if uniq.len != 1:
    return (false, "ambiguous PR association: " & uniq.join(", "))
  (true, "")

func listPageCompleteness*(rows: int; label: string): string {.raises: [].} =
  ## "" only when a list response is a single complete page (fewer than 100
  ## rows). A full page may be truncated, so the association is then unknown:
  ## uniqueness is never claimed from an incomplete listing.
  if rows < 100:
    return ""
  label & " is not a single complete page (" & $rows &
    " rows); association completeness is unknown"

func temporalYamlDecision*(hasMainCommit, hasHeadBlob, hasMainBlob: bool;
                           headBlob, mainBlob, mainCommitSha: string): string
    {.raises: [].} =
  ## "" when the workflow blob at the PR head equals the workflow blob at the
  ## newest main commit touching the workflow at or before run.created_at;
  ## otherwise the fail-closed reason.
  if not hasHeadBlob:
    return "workflow blob at PR head unavailable"
  if not hasMainCommit:
    return "no main commit touching the workflow at or before run creation"
  if not hasMainBlob:
    return "workflow blob at main commit " & mainCommitSha & " unavailable"
  if headBlob != mainBlob:
    return "workflow blob at PR head " & headBlob &
      " differs from the main blob at " & mainCommitSha & " (" & mainBlob &
      "); the executed YAML is not proven identical"
  ""

proc resolvePullRequestYaml(repo: string; run: RunSummary;
                            workflowPath: string): YamlAuthorityRes
    {.axiomEffect: IoEffect.} =
  ## pull_request workflow authority, proven without trusting the post-merge
  ## PR base sha.
  ##   1. PR identity, in order: the run's check suite pull_requests list; the
  ##      complete (single-page) commits/{head}/pulls?state=all list restricted
  ##      to PRs targeting main whose head sha equals the run head; the complete
  ##      (single-page) head-branch lookup pulls?head=owner:branch&state=all
  ##      restricted to PRs targeting main whose head sha or commit list (also a
  ##      single complete page) contains the run head. Any full page, any
  ##      unreadable list, zero matches, or more than one distinct PR ->
  ##      UNKNOWN (ambiguity is never resolved by a pick).
  ##   2. Time-scoped YAML proof: the newest main commit that touched the
  ##      workflow at or before run.created_at must exist and its workflow blob
  ##      must equal the blob at run.head_sha. The PR base sha is not used: a
  ##      merged PR's base moves and does not prove the merge-ref file of a
  ##      past run.
  result = YamlAuthorityRes(ok: false)
  var prNumbers: seq[string] = @[]
  # (1a) check suite association (empty for pull_request runs in observation)
  if run.checkSuiteId.len > 0:
    let (sok, suite, serr) = ghGetJson("repos/" & repo & "/check-suites/" & run.checkSuiteId)
    if sok and not suite.isNil and suite.kind == JObject:
      let prs = at(suite, "pull_requests")
      if not prs.isNil and prs.kind == JArray:
        for p in items(prs):
          prNumbers.add jsonId(p, "number")
  # (1b) commits/{head}/pulls?state=all (must be a single complete page)
  if prNumbers.len == 0:
    let (aok, arr, aerr) = ghGetJson("repos/" & repo & "/commits/" & run.headSha &
                                     "/pulls?state=all&per_page=100")
    if not aok:
      result.err = "PR association unavailable: " & aerr
      return
    if arr.kind != JArray:
      result.err = "PR association payload is not an array"
      return
    let inc = listPageCompleteness(arr.len, "PR association list for head " & run.headSha)
    if inc.len > 0:
      result.err = inc
      return
    for p in items(arr):
      let headSha = jstr(at(p, "head"), "sha")
      let baseRef = jstr(at(p, "base"), "ref")
      if headSha == run.headSha and baseRef == "main":
        prNumbers.add jsonId(p, "number")
  # (1c) head-branch lookup: GET pulls?head=<owner>:<branch>&state=all is a
  # single-page, complete lookup by source branch; the run's head_branch is the
  # exact branch the pull_request run was triggered from. A PR is a match only
  # when its base is main and the run head sha is its head or one of its
  # commits (superseded head of a merged PR).
  if prNumbers.len == 0 and run.headBranch.len > 0 and run.headBranch != "gh-readonly-queue/main":
    var owner = ""
    let slash = repo.find('/')
    if slash > 0:
      owner = repo[0 ..< slash]
    let (hok2, hl, herr2) = ghGetJson("repos/" & repo & "/pulls?head=" &
      owner & ":" & run.headBranch & "&state=all&per_page=100")
    if not hok2:
      result.err = "head-branch PR lookup unavailable: " & herr2
      return
    if hl.kind != JArray:
      result.err = "head-branch PR lookup payload is not an array"
      return
    let inc = listPageCompleteness(hl.len, "head-branch PR lookup for " & run.headBranch)
    if inc.len > 0:
      result.err = inc
      return
    for p in items(hl):
      if jstr(at(p, "base"), "ref") != "main":
        continue
      let pnum = jsonId(p, "number")
      if jstr(at(p, "head"), "sha") == run.headSha:
        prNumbers.add pnum
        continue
      let (cok, commits, cerr) = ghGetJson("repos/" & repo & "/pulls/" & pnum &
                                           "/commits?per_page=100")
      if not cok or commits.isNil or commits.kind != JArray:
        result.err = "PR " & pnum & " commit list is unreadable; association completeness is unknown"
        return
      let cinc = listPageCompleteness(commits.len, "PR " & pnum & " commit list")
      if cinc.len > 0:
        result.err = cinc
        return
      for c in items(commits):
        if jstr(c, "sha") == run.headSha:
          prNumbers.add pnum
          break
  let decide = prAssociationDecision(prNumbers)
  if not decide.ok:
    result.err = decide.reason & " (head " & run.headSha & ")"
    return
  # (2) time-scoped main YAML proof
  let (hok, hblob, herr) = fetchBlobSha(repo, run.headSha, workflowPath)
  if not hok:
    result.err = "workflow blob at PR head unavailable: " & herr
    return
  let (qok, qarr, qerr) = ghGetJson("repos/" & repo & "/commits?sha=main&path=" &
    workflowPath & "&until=" & run.createdAt & "&per_page=1")
  var qsha = ""
  if qok and qarr.kind == JArray and qarr.len == 1:
    qsha = jstr(qarr[0], "sha")
  var mblob = ""
  var mok = false
  if qsha.len > 0:
    let rb = fetchBlobSha(repo, qsha, workflowPath)
    mok = rb.ok
    mblob = rb.sha
  let verdict = temporalYamlDecision(qsha.len > 0, true, mok and mblob.len > 0,
                                     hblob, mblob, qsha)
  result.blobHead = hblob
  result.blobBase = mblob
  result.yamlRef = run.headSha
  if verdict.len > 0:
    result.err = verdict
    return
  result.ok = true
  result.authority = "PR_TIME_SCOPED_MAIN_BLOB_EQUAL"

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
  let (jok, records, oracleJobId, jerr) = fetchAttemptJobs(repo, run)
  if not jok:
    return (true, unknownAttempt(run.runId, run.runAttempt, run.headSha,
              run.conclusion, workflowPath, auth.yamlRef, yblob, auth.blobBase,
              auth.authority, "UNKNOWN",
              "attempt job records unavailable: " & jerr), "")
  var prof = profileAttempt(g, records, workflowPath, run.runId, run.runAttempt,
                            run.headSha, run.conclusion, auth.yamlRef, yblob,
                            auth.blobBase, auth.authority)
  # scope_mode is a diagnostic overlay read from the func-first-oracle job log
  # of this run; absent -> "" (UNKNOWN). It never changes any measurement.
  prof.scopeMode = fetchScopeMode(repo, oracleJobId)
  (true, prof, "")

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
    var prof = profileAttempt(g, records, workflowPath, runId, runAttempt,
                              headSha, conclusion, yamlRef, blobSha, "",
                              authority)
    prof.scopeMode = jstr(a, "scope_mode")
    attempts.add prof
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
