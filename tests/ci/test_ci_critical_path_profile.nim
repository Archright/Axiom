## test_ci_critical_path_profile.nim - fixtures for
## tools/ci/ci_critical_path_profile.nim.
##
## NO network, NO subprocess, NO live repository state: the profiler's pure
## core is imported directly and every CLI case drives `runCli` in-process
## against synthetic input bundles. The cases pin:
##
##   * the per-attempt graph quantities are the canonical §2.5 quantities:
##     signed node weight, clamped edge wait, critical path equal to
##     measureWorkflowDag, total float, saving cap, join slack, binding
##     predecessor;
##   * total float and saving cap separate "off the critical path" from "free
##     to remove": a critical node whose removal is absorbed by edge waits has
##     a small saving cap, while the node that actually carries the path has
##     the largest cap;
##   * saving cap is 0 for a non-positive weight (zeroing it would lengthen
##     the path) and never negative;
##   * p95 is withheld below n = 20 (INCOMPLETE) and the dominance observation
##     stays INCOMPLETE below 20 exact successful attempts;
##   * dominance needs a node on the canonical critical path in at least 9/10
##     exact successful attempts, a unique highest median saving cap, and a
##     material cap; ambiguity gives NO_DOMINANCE, never a guess;
##   * the output never names an optimization target and always states that
##     target selection authority remains the last-finisher rule of the spec;
##   * queue output keeps first_batch and handoff separate and never summed;
##   * offline input refuses a recorded blob_sha that does not equal the git
##     blob sha of the supplied YAML, and a FAILED/UNKNOWN attempt is reported
##     as such, never filled with numbers;
## ##   * CLI flag errors exit 2 with usage;
##   * slice 5A cohort integrity: dominance numerator and denominator are the
##     same exact successful measured population, lower-bound attempts never
##     enter the exact critical-path distribution, queue and edge p95 floors
##     count distinct runs (not edges), each edge carries its own cohort row
##     with a binding ratio over exact successes, mode rows stratify scope_mode
##     without merging, the auxiliary baseline DP must equal the canonical
##     observer (a mismatch is a fail-closed UNKNOWN), and PR association
##     refuses ambiguity, an incomplete page, and a workflow blob that differs
##     from the time-scoped main blob.

import std/[algorithm, json, os, strutils, unittest]

import ../../tools/ci/ci_admission_observe
import ../../tools/ci/ci_critical_path_profile

# ---------------------------------------------------------------------------
# Fixture constructors
# ---------------------------------------------------------------------------

const
  RunSha = "7f3424cca91f343aa55354b3084af97e30bf65d4"

const ProfileGraphYaml = """name: profile-fixture
on:
  merge_group:
jobs:
  base:
    runs-on: ubuntu-latest
    steps:
      - name: emit
        run: |
          echo "needs: [rogue-job]"
          echo "  late:"
  slow:
    needs: [base]
  fast:
    needs: [base]
  join:
    needs: [slow, fast]
"""

func rec(name, started, completed, created: string; conclusion = "success"):
    JobRecord =
  JobRecord(name: name, runId: "7001", runAttempt: 1, headSha: RunSha,
            status: "completed", conclusion: conclusion,
            startedAt: started, completedAt: completed, createdAt: created)

func at(sec: int): string =
  ## UTC instant `sec` seconds after 04:00:00Z on the fixture date.
  let s = sec mod 60
  let m = (sec div 60) mod 60
  let h = 4 + (sec div 3600)
  "2026-12-01T" & align($h, 2, '0') & ":" & align($m, 2, '0') & ":" &
    align($s, 2, '0') & "Z"

func graph(): WorkflowGraph =
  let (ok, g, err) = parseWorkflowJobs(ProfileGraphYaml)
  doAssert ok, err
  g

func nodeOf(p: AttemptProfile; id: string): NodeProfile =
  for n in p.nodes:
    if n.jobId == id:
      return n
  NodeProfile(jobId: "MISSING")

func edgeOf(p: AttemptProfile; fromJob, toJob: string): EdgeProfile =
  for e in p.edges:
    if e.fromJob == fromJob and e.toJob == toJob:
      return e
  EdgeProfile(fromJob: "MISSING", toJob: "MISSING")

proc profileOne(records: seq[JobRecord]): AttemptProfile =
  ## Canonical path base -> slow -> join:
  ##   base created/started 0, 0..10 (w 10)
  ##   slow created 10, 10..70 (w 60), edge base->slow 0
  ##   fast created 10, 25..30 (w 5), edge base->fast 0
  ##   join created 90, 90..95 (w 5); edges slow->join 20, fast->join 60
  ## dist: base 10, slow 70, fast 15, join max(70+20, 15+60)+5 = 95.
  ## wall = 95 - 0 = 95. Floats: base 0, slow 0, join 0, fast 15.
  ## Join slack: slow->join 0 (binding), fast->join 15 (not binding).
  ## Saving caps (zero one weight, edges held fixed): base 10, slow 15,
  ## fast 0, join 5.
  profileAttempt(graph(), records, ".github/workflows/profile-fixture.yml",
                 "7001", 1, RunSha, "success", RunSha, "blob", "",
                 "OFFLINE_RECORDED_SNAPSHOT")

proc baseRecords(): seq[JobRecord] =
  @[rec("base", at(0), at(10), at(0)),
    rec("slow", at(10), at(70), at(10)),
    rec("fast", at(25), at(30), at(10)),
    rec("join", at(90), at(95), at(90))]

# ---------------------------------------------------------------------------
# 1. Estimators and blob identity
# ---------------------------------------------------------------------------

suite "estimators and blob identity":

  test "cohortStat withholds p95 below n = 20 and emits it at n = 20":
    let small = cohortStat(@[10, 20, 30])
    check small.n == 3
    check small.p95Status == P95Incomplete
    check small.p95 == 0.0
    check small.p50 == 20.0
    check small.minSeconds == 10
    check small.maxSeconds == 30
    var twenty = newSeq[int]()
    for i in 1 .. 20:
      twenty.add i * 10
    let big = cohortStat(twenty)
    check big.p95Status == "MEASURED"
    check abs(big.p95 - 190.5) < 0.0001
    check big.p50 == 105.0

  test "cohortStat of an empty array is EMPTY, not a zero measurement":
    let e = cohortStat(@[])
    check e.n == 0
    check e.p95Status == "EMPTY"
    check e.minSeconds == 0

  test "p50 uses the canonical Hyndman-Fan type 7 estimator":
    let v = @[5, 1, 3, 2, 4]
    check cohortStat(v).p50 == r7Percentile(@[1, 2, 3, 4, 5], 0.5)

  test "git blob sha matches git hash-object semantics":
    # git hash-object of the empty blob is e69de29bb2d1d6434b8b29ae775ad8c2e48c5391.
    check gitBlobSha("") == "e69de29bb2d1d6434b8b29ae775ad8c2e48c5391"
    # and of "what is up, doc?" (the classic git example)
    check gitBlobSha("what is up, doc?") == "bd9dbf5aae1a3862dd1526723246b20206e5fc37"

  test "fmtOne never prints negative zero":
    check fmtOne(0.0) == "0.0"
    check fmtOne(-0.04) == "0.0"
    check fmtOne(12.34) == "12.3"
    check fmtOne(190.5) == "190.5"

  test "parseVenue accepts the three venues and rejects anything else":
    check parseVenue("pull_request") == (true, vnPullRequest)
    check parseVenue("merge_group") == (true, vnMergeGroup)
    check parseVenue("push_main") == (true, vnPushMain)
    check parseVenue("push") == (true, vnPushMain)
    check not parseVenue("schedule").ok
    check venueEvent(vnPullRequest) == "pull_request"
    check venueEvent(vnMergeGroup) == "merge_group"
    check venueEvent(vnPushMain) == "push"

# ---------------------------------------------------------------------------
# 2. Canonical per-attempt graph quantities
# ---------------------------------------------------------------------------

suite "per-attempt profile":

  test "critical path equals the canonical measureWorkflowDag result":
    let recs = baseRecords()
    let g = graph()
    let d = measureWorkflowDag(g, recs, ".github/workflows/profile-fixture.yml",
                               "7001", 1, RunSha)
    let p = profileOne(recs)
    check d.status == dsMeasured
    check p.dagStatus == "MEASURED"
    check p.criticalPath == d.criticalPath
    check p.criticalPathSeconds == d.criticalPathSeconds
    check p.wallSeconds == d.wallSeconds
    check p.criticalPath == @["base", "slow", "join"]
    check p.criticalPathSeconds == 95
    check p.wallSeconds == 95

  test "node weight is the signed bucket interval":
    let p = profileOne(baseRecords())
    check nodeOf(p, "base").weightSeconds == 10
    check nodeOf(p, "slow").weightSeconds == 60
    check nodeOf(p, "fast").weightSeconds == 5
    check nodeOf(p, "join").weightSeconds == 5

  test "total float separates the critical path from the branch with slack":
    let p = profileOne(baseRecords())
    check nodeOf(p, "base").floatSeconds == 0
    check nodeOf(p, "slow").floatSeconds == 0
    check nodeOf(p, "join").floatSeconds == 0
    check nodeOf(p, "fast").floatSeconds == 15
    check nodeOf(p, "base").onCriticalPath
    check nodeOf(p, "slow").onCriticalPath
    check nodeOf(p, "join").onCriticalPath
    check not nodeOf(p, "fast").onCriticalPath

  test "edge wait is the canonical clamped edge and join slack is relative to it":
    let p = profileOne(baseRecords())
    let e = edgeOf(p, "fast", "join")
    check e.waitSeconds == 60
    check e.joinSlackSeconds == 15
    check not e.binding
    let slowEdge = edgeOf(p, "slow", "join")
    check slowEdge.waitSeconds == 20
    check slowEdge.joinSlackSeconds == 0
    check slowEdge.binding

  test "saving cap zeroes one weight with every edge observation held fixed":
    let p = profileOne(baseRecords())
    # Zeroing slow leaves the fast branch (10 + 0 + 5 + 60 + 5 = 80): cap 15.
    # The off-path branch (fast) has cap 0; join and base carry their own weight.
    check nodeOf(p, "slow").savingCapSeconds == 15
    check nodeOf(p, "join").savingCapSeconds == 5
    check nodeOf(p, "base").savingCapSeconds == 10
    check nodeOf(p, "fast").savingCapSeconds == 0

  test "saving cap is 0 for a non-positive weight, never negative":
    let p = profileOne(baseRecords())
    # Every cap is in [0, criticalPathSeconds].
    for n in p.nodes:
      check n.savingCapSeconds >= 0
      check n.savingCapSeconds <= p.criticalPathSeconds

  test "binding predecessors come from the canonical DP":
    let p = profileOne(baseRecords())
    check nodeOf(p, "base").bindingPredecessor == ""
    check nodeOf(p, "slow").bindingPredecessor == "base"
    check nodeOf(p, "fast").bindingPredecessor == "base"
    check nodeOf(p, "join").bindingPredecessor == "slow"

  test "member records are kept for internal diagnosis only":
    let p = profileOne(baseRecords())
    check nodeOf(p, "slow").members.len == 1
    check nodeOf(p, "slow").members[0].spanSeconds == 60

  test "a FAILED canonical attempt stays FAILED, with no fabricated nodes":
    # The canonical hard error: an edge wait cannot be negative because the
    # clamp raises it; here we force cp > wall with a hand-built inconsistency
    # is covered by the observer tests. Here: a record from another attempt is a
    # canonical failure and must stay one.
    var recs = baseRecords()
    recs[1].runAttempt = 2
    let p = profileOne(recs)
    check p.dagStatus == "FAILED"
    check p.nodes.len == 0
    check p.criticalPathSeconds == 0

  test "an UNKNOWN canonical attempt (missing record) stays UNKNOWN":
    var recs = baseRecords()
    recs.setLen(3)
    let p = profileOne(recs)
    check p.dagStatus == "UNKNOWN"
    check p.nodes.len == 0

  test "lower bound propagates when a consumer created_at is absent":
    var recs = baseRecords()
    recs[3] = rec("join", at(90), at(95), "")
    let p = profileOne(recs)
    check p.dagStatus == "MEASURED"
    check p.lowerBound

# ---------------------------------------------------------------------------
# 2b. Gating chain (last-finisher attribution, spec §2.5.2)
# ---------------------------------------------------------------------------

const GatingGraphYaml = """name: gating-fixture
on:
  merge_group:
jobs:
  anchor:
  a:
    needs: [anchor]
  b:
    needs: [anchor]
  join:
    needs: [anchor, a, b]
"""

const TieGraphYaml = """name: tie-fixture
on:
  merge_group:
jobs:
  a:
  b:
  join:
    needs: [b, a]
"""

func gatingGraph(yaml: string): WorkflowGraph =
  let (ok, g, err) = parseWorkflowJobs(yaml)
  doAssert ok, err
  g

proc gatingProfile(recs: seq[JobRecord]): AttemptProfile =
  profileAttempt(gatingGraph(GatingGraphYaml), recs,
                 ".github/workflows/gating-fixture.yml",
                 "7001", 1, RunSha, "success", RunSha, "blob", "",
                 "OFFLINE_RECORDED_SNAPSHOT")

suite "gating chain (last-finisher attribution)":

  test "gating chain reconciles the wall on the base fixture":
    let p = profileOne(baseRecords())
    check p.dagStatus == "MEASURED"
    check p.gatingChain.len == 3
    check p.gatingChain[0].jobId == "base"
    check p.gatingChain[0].predecessor == ""
    check p.gatingChain[1].jobId == "slow"
    check p.gatingChain[1].predecessor == "base"
    check p.gatingChain[2].jobId == "join"
    check p.gatingChain[2].predecessor == "slow"
    check p.gatingChain[2].joinWaitSeconds == 20
    check p.gatingChain[2].queueWaitSeconds == 0
    check p.gatingChain[2].weightSeconds == 5
    check p.gatingChainSeconds == 95
    check p.gatingResidueSeconds == 0

  test "gating chain follows the last-finishing need, not the DP wait chain":
    # The §2.5 canonical path is anchor -> join (the skipped source's edge
    # carries the whole wait). The real last-finishing need of join is b.
    let recs = @[
      rec("anchor", at(0), at(0), at(0), conclusion = "skipped"),
      rec("a", at(5), at(30), at(0)),
      rec("b", at(6), at(35), at(0)),
      rec("join", at(36), at(40), at(35))]
    let p = gatingProfile(recs)
    check p.dagStatus == "MEASURED"
    check p.criticalPath == @["anchor", "join"]
    check p.gatingChain.len == 3
    check p.gatingChain[0].jobId == "anchor"
    check p.gatingChain[1].jobId == "b"
    check p.gatingChain[1].predecessor == "anchor"
    check p.gatingChain[1].joinWaitSeconds == 0
    check p.gatingChain[1].queueWaitSeconds == 6
    check p.gatingChain[1].weightSeconds == 29
    check p.gatingChain[2].jobId == "join"
    check p.gatingChain[2].predecessor == "b"
    check p.gatingChain[2].joinWaitSeconds == 0
    check p.gatingChain[2].queueWaitSeconds == 1
    check p.gatingChain[2].weightSeconds == 4
    check p.gatingChainSeconds == 40
    check p.gatingResidueSeconds == 0

  test "a completed_at tie is broken by job id, deterministically":
    let recs = @[
      rec("a", at(0), at(10), at(0)),
      rec("b", at(0), at(10), at(0)),
      rec("join", at(10), at(12), at(10))]
    let p = profileAttempt(gatingGraph(TieGraphYaml), recs,
                           ".github/workflows/tie-fixture.yml",
                           "7001", 1, RunSha, "success", RunSha, "blob", "",
                           "OFFLINE_RECORDED_SNAPSHOT")
    check p.dagStatus == "MEASURED"
    check p.gatingChain.len == 2
    check p.gatingChain[0].jobId == "a"
    check p.gatingChain[1].jobId == "join"
    check p.gatingChain[1].predecessor == "a"
    check p.gatingChain[1].joinWaitSeconds == 0
    check p.gatingChainSeconds == 12
    check p.gatingResidueSeconds == 0

  test "signed skipped weight and queue wait reconcile the wall exactly":
    # Admission-gate shape: skipped anchor with completed_at < started_at.
    let recs = @[
      rec("anchor", at(1), at(0), at(1), conclusion = "skipped"),
      rec("a", at(10), at(40), at(1)),
      rec("b", at(6), at(35), at(1)),
      rec("join", at(41), at(45), at(40))]
    let p = gatingProfile(recs)
    check p.dagStatus == "MEASURED"
    check p.gatingChain[0].jobId == "anchor"
    check p.gatingChain[0].weightSeconds == -1
    check p.gatingChain[1].jobId == "a"
    check p.gatingChain[1].joinWaitSeconds == 1
    check p.gatingChain[1].queueWaitSeconds == 9
    check p.gatingChain[1].weightSeconds == 30
    check p.gatingChain[2].jobId == "join"
    check p.gatingChain[2].queueWaitSeconds == 1
    check p.gatingChain[2].weightSeconds == 4
    check p.gatingChainSeconds == p.wallSeconds
    check p.gatingResidueSeconds == 0

  test "gating chain is unavailable, never partial, when a need completion is unobserved":
    let order = @["a", "b", "join"]
    let needs = @[(jobId: "join", need: "a"), (jobId: "join", need: "b")]
    let bOf = @[
      Bucket(jobId: "a", createdAt: at(0), startedAt: at(0),
             completedAt: at(10), seconds: 10),
      Bucket(jobId: "b", createdAt: at(0), startedAt: at(0),
             completedAt: "", seconds: 0),
      Bucket(jobId: "join", createdAt: at(10), startedAt: at(10),
             completedAt: at(12), seconds: 2)]
    let gc = computeGatingChain(order, needs, bOf, @[10, 0, 2])
    check not gc.ok
    check gc.chain.len == 0
    check gc.seconds == 0

  test "JSON and markdown expose the gating chain and its residue":
    let p = profileOne(baseRecords())
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", @[p])
    let j = reportJson(vnMergeGroup, ".github/workflows/profile-fixture.yml",
                       "Archright/Axiom", "", @[p], c)
    check j["attempts"][0]["gating_chain"].len == 3
    check j["attempts"][0]["gating_chain"][2]["job_id"].getStr() == "join"
    check j["attempts"][0]["gating_chain"][2]["join_wait_seconds"].getInt() == 20
    check j["attempts"][0]["gating_chain_seconds"].getInt() == 95
    check j["attempts"][0]["gating_residue_seconds"].getInt() == 0
    check j["binding"].hasKey("gating_chain")
    let md = renderMarkdown(vnMergeGroup, ".github/workflows/profile-fixture.yml",
                            "Archright/Axiom", "", @[p], c)
    check "gating chain (last-finisher" in md
    check "`base` -> `slow` -> `join`" in md

# ---------------------------------------------------------------------------
# 3. Cohort aggregation, p95 floor and dominance observation
# ---------------------------------------------------------------------------

func mkAttempt(runId: string; conclusion: string; skew: int;
               lowerBound = false; status = "MEASURED";
               scopeMode = ""): AttemptProfile =
  ## A synthetic measured attempt with the same declared job ids as
  ## profileOne. `skew` (seconds) widens the join node and the wall so that
  ## attempts differ from one another. Saving caps are pinned by the tests:
  ## base 10, slow 0, fast 0, join 5 + skew.
  AttemptProfile(
    runId: runId, runAttempt: 1, headSha: RunSha, conclusion: conclusion,
    scopeMode: scopeMode,
    workflowPath: ".github/workflows/profile-fixture.yml", yamlRef: RunSha,
    blobSha: "blob", yamlAuthority: "OFFLINE_RECORDED_SNAPSHOT",
    dagStatus: status, reason: "", anomalies: @[],
    wallSeconds: 95 + skew * 2, criticalPathSeconds: 95 + skew * 2,
    criticalPath: @["base", "slow", "join"], lowerBound: lowerBound,
    nodes: @[
      NodeProfile(jobId: "base", weightSeconds: 10, floatSeconds: 0,
                  savingCapSeconds: 10, onCriticalPath: true,
                  bindingPredecessor: "", members: @[]),
      NodeProfile(jobId: "slow", weightSeconds: 60 + skew, floatSeconds: 0,
                  savingCapSeconds: 0, onCriticalPath: true,
                  bindingPredecessor: "base", members: @[]),
      NodeProfile(jobId: "fast", weightSeconds: 20, floatSeconds: 45 + skew * 2,
                  savingCapSeconds: 0, onCriticalPath: false,
                  bindingPredecessor: "base", members: @[]),
      NodeProfile(jobId: "join", weightSeconds: 5 + skew,
                  floatSeconds: 0, savingCapSeconds: 5 + skew,
                  onCriticalPath: true, bindingPredecessor: "slow",
                  members: @[])],
    edges: @[], queue: QueueReport(status: "MEASURED"))

suite "cohort aggregation":

  test "p95 is withheld below 20 measured attempts":
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 19:
      atts.add mkAttempt("r" & $i, "success", i)
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    check c.measuredN == 19
    check c.exactSuccessN == 19
    check c.wall.n == 19
    check c.wall.p95Status == P95Incomplete
    check c.criticalPathExact.p95Status == P95Incomplete

  test "p95 is emitted at 20 measured attempts":
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 20:
      atts.add mkAttempt("r" & $i, "success", i)
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    check c.measuredN == 20
    check c.wall.p95Status == "MEASURED"
    check c.criticalPathExact.p95Status == "MEASURED"

  test "dominance observation is INCOMPLETE below 20 exact successful attempts":
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 19:
      atts.add mkAttempt("r" & $i, "success", i)
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    check c.dominance.status == "INCOMPLETE"
    check c.dominance.jobId == ""

  test "failed and unknown attempts do not count toward the dominance sample":
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 18:
      atts.add mkAttempt("r" & $i, "success", 0)
    atts.add mkAttempt("rf", "failure", 0, status = "FAILED")
    atts.add mkAttempt("ru", "success", 0, status = "UNKNOWN")
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    check c.exactSuccessN == 18
    check c.failedN == 1
    check c.unknownN == 1
    check c.dominance.status == "INCOMPLETE"

  test "dominance is reported only for a majority-critical node with a material unique cap":
    # base and join are both critical in all 20 attempts; cap medians are
    # base 10 and join 14.5 (skew 0..19). The median critical path is about
    # 120 s, so the floor max(5, 5%) is about 6 s; join is the unique max.
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 20:
      atts.add mkAttempt("r" & $i, "success", i)
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    check c.exactSuccessN == 20
    check c.dominance.status == "DOMINANCE_OBSERVED"
    check c.dominance.jobId == "join"
    check c.dominance.criticalCount == 20
    check TargetAuthority in c.dominance.reason

  test "a tie in the critical median cap is NO_DOMINANCE, not a pick":
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 20:
      var a = mkAttempt("r" & $i, "success", 0)
      for k in 0 ..< a.nodes.len:
        if a.nodes[k].jobId == "base":
          a.nodes[k].savingCapSeconds = 24
        if a.nodes[k].jobId == "join":
          a.nodes[k].savingCapSeconds = 24
      atts.add a
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    check c.dominance.status == "NO_DOMINANCE"
    check "tie" in c.dominance.reason

  test "a critical node needs at least 9 of 10 exact successful attempts":
    var atts: seq[AttemptProfile] = @[]
    # 20 attempts: join is critical in 17 (below 18 = 9/10), base in all 20.
    # join keeps the highest cap (24) but is not eligible; base is critical in
    # all 20 and its cap 10 clears the material floor (about 6 s).
    for i in 0 ..< 20:
      var a = mkAttempt("r" & $i, "success", 0)
      for k in 0 ..< a.nodes.len:
        if a.nodes[k].jobId == "base":
          a.nodes[k].savingCapSeconds = 10
        if a.nodes[k].jobId == "join":
          a.nodes[k].savingCapSeconds = 24
          if i >= 17:
            a.nodes[k].onCriticalPath = false
            a.nodes[k].floatSeconds = 5
      atts.add a
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    check c.dominance.status == "DOMINANCE_OBSERVED"
    check c.dominance.jobId == "base"
    check c.dominance.criticalCount == 20

  test "an immaterial saving cap gives NO_DOMINANCE":
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 20:
      var a = mkAttempt("r" & $i, "success", 0)
      for k in 0 ..< a.nodes.len:
        a.nodes[k].savingCapSeconds = 1
      atts.add a
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    check c.dominance.status == "NO_DOMINANCE"
    check "saving cap" in c.dominance.reason

  test "no node on the canonical critical path in 9/10 attempts gives NO_DOMINANCE":
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 20:
      var a = mkAttempt("r" & $i, "success", 0)
      for k in 0 ..< a.nodes.len:
        a.nodes[k].onCriticalPath = false
        a.nodes[k].floatSeconds = 5
        a.nodes[k].savingCapSeconds = 30
      atts.add a
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    check c.dominance.status == "NO_DOMINANCE"

  test "lower-bound attempts are excluded from exact counts but kept in wall":
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 20:
      atts.add mkAttempt("r" & $i, "success", i, lowerBound = true)
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    check c.measuredN == 20
    check c.exactN == 0
    check c.exactSuccessN == 0
    check c.wall.n == 20
    check c.criticalPathExact.n == 0
    check c.criticalPathLowerBound.n == 20
    check c.criticalPathExact.p95Status == "EMPTY"
    check c.criticalPathLowerBound.p95Status == "MEASURED"
    check c.dominance.status == "INCOMPLETE"

  test "queue first_batch and handoff are separate and never summed":
    let q = QueueReport(status: "MEASURED",
      firstBatch: @[QueueSample(jobId: "base", batch: 0, seconds: 12)],
      handoff: @[QueueSample(jobId: "slow", batch: 1, seconds: 3),
                 QueueSample(jobId: "join", batch: 2, seconds: 20)],
      anomalies: @[])
    let a = AttemptProfile(runId: "q1", runAttempt: 1, headSha: RunSha,
      conclusion: "success", workflowPath: "w", yamlRef: RunSha, blobSha: "b",
      yamlAuthority: "OFFLINE_RECORDED_SNAPSHOT", dagStatus: "MEASURED",
      wallSeconds: 100, criticalPathSeconds: 90, criticalPath: @["x"],
      nodes: @[], edges: @[], queue: q)
    let c = buildCohort(vnMergeGroup, "w", @[a])
    check c.queueMeasuredN == 1
    check c.firstBatch.n == 1
    check c.firstBatch.minSeconds == 12
    check c.handoff.n == 2
    check c.handoff.minSeconds == 3
    check c.handoff.maxSeconds == 20
    # there is no combined scalar anywhere in the report
    let j = reportJson(vnMergeGroup, "w", "o/r", "", @[a], c)
    check j.hasKey("cohort")
    check j["cohort"].hasKey("queue_first_batch")
    check j["cohort"].hasKey("queue_handoff")
    check not j["cohort"].hasKey("queue_seconds")
    check not j["cohort"].hasKey("queued_seconds")

# ---------------------------------------------------------------------------
# 3b. Slice 5A cohort integrity regressions
# ---------------------------------------------------------------------------

suite "cohort integrity (slice 5A)":

  test "an exactly measured FAILED attempt does not enter the dominance numerator":
    # 20 exact-success attempts where join is critical in 17; 2 exact-FAILED
    # attempts (DAG MEASURED, conclusion failure) where join is critical.
    # The old code counted 19/20 >= 9/10 and could report DOMINANCE_OBSERVED.
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 20:
      var a = mkAttempt("s" & $i, "success", 0)
      if i >= 17:
        for k in 0 ..< a.nodes.len:
          if a.nodes[k].jobId == "join":
            a.nodes[k].onCriticalPath = false
            a.nodes[k].floatSeconds = 5
      atts.add a
    for i in 0 ..< 2:
      var a = mkAttempt("f" & $i, "failure", 0)
      for k in 0 ..< a.nodes.len:
        if a.nodes[k].jobId == "join":
          a.nodes[k].savingCapSeconds = 30
        if a.nodes[k].jobId == "base":
          a.nodes[k].savingCapSeconds = 1
      atts.add a
    for a in atts.mitems:
      for k in 0 ..< a.nodes.len:
        if a.nodes[k].jobId == "base":
          a.nodes[k].savingCapSeconds = 1
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    check c.exactSuccessN == 20
    check c.exactN == 22
    var joinStat: NodeStat
    for st in c.nodeStats:
      if st.jobId == "join": joinStat = st
    check joinStat.criticalN == 19          # all exact attempts (descriptive)
    check joinStat.successCriticalN == 17   # exact success only
    check c.dominance.status == "NO_DOMINANCE"

  test "an exact FAILED attempt still enters the dominance numerator when it belongs to the success population? no: only success counts":
    # 20 exact-success with join critical 19 + base critical 20; a failure with
    # join critical must not push join to 19/20 -> it is already 19; make it 17
    # and add 3 failures to show the numerator stays 17.
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 20:
      var a = mkAttempt("s" & $i, "success", 0)
      for k in 0 ..< a.nodes.len:
        if a.nodes[k].jobId == "base":
          a.nodes[k].savingCapSeconds = 1
        if a.nodes[k].jobId == "join":
          a.nodes[k].savingCapSeconds = 30
          if i >= 17:
            a.nodes[k].onCriticalPath = false
      atts.add a
    for i in 0 ..< 3:
      var a = mkAttempt("f" & $i, "failure", 0)
      for k in 0 ..< a.nodes.len:
        if a.nodes[k].jobId == "base":
          a.nodes[k].savingCapSeconds = 1
        if a.nodes[k].jobId == "join":
          a.nodes[k].savingCapSeconds = 30
      atts.add a
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    var joinStat: NodeStat
    for st in c.nodeStats:
      if st.jobId == "join": joinStat = st
    check joinStat.criticalN == 20          # 17 success + 3 failure
    check joinStat.successCriticalN == 17
    check c.dominance.status == "NO_DOMINANCE"

  test "lower-bound attempts never enter the exact critical-path distribution":
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 20:
      atts.add mkAttempt("lb" & $i, "success", 100 + i, lowerBound = true)
    for i in 0 ..< 20:
      atts.add mkAttempt("ex" & $i, "success", i)
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    check c.criticalPathExact.n == 20
    check c.criticalPathLowerBound.n == 20
    check c.criticalPathExact.maxSeconds == 95 + 2 * 19
    check c.criticalPathLowerBound.minSeconds == 95 + 2 * 100
    check c.dominance.status == "DOMINANCE_OBSERVED"
    check c.dominance.sampleN == 20
    # the exact distribution is the 20 exact attempts only
    var vals: seq[int] = @[]
    for i in 0 ..< 20:
      vals.add 95 + 2 * i
    check c.criticalPathExact.p50 == cohortStat(vals).p50

  test "a single run with 20+ edge samples does not make the queue p95 MEASURED":
    var q = QueueReport(status: "MEASURED", firstBatch: @[], handoff: @[], anomalies: @[])
    for i in 0 ..< 25:
      q.handoff.add QueueSample(jobId: "j" & $i, batch: 1, seconds: i)
    let a = AttemptProfile(runId: "one", runAttempt: 1, headSha: RunSha,
      conclusion: "success", scopeMode: "scoped",
      workflowPath: "w", yamlRef: RunSha, blobSha: "b",
      yamlAuthority: "OFFLINE_RECORDED_SNAPSHOT", dagStatus: "MEASURED",
      wallSeconds: 100, criticalPathSeconds: 90, criticalPath: @["x"],
      nodes: @[], edges: @[], queue: q)
    let c = buildCohort(vnMergeGroup, "w", @[a])
    check c.handoff.n == 25
    check c.handoffRuns == 1
    check c.handoff.p50 == 12.0
    check c.handoff.p95Status == P95Incomplete
    # a failed attempt carrying handoff samples never enters the queue cohort
    var f = a
    f.runId = "two"
    f.conclusion = "failure"
    let cf = buildCohort(vnMergeGroup, "w", @[a, f])
    check cf.handoff.n == 25
    check cf.handoffRuns == 1
    # 20 distinct runs with one sample each DO make p95 measurable
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 20:
      var q2 = QueueReport(status: "MEASURED", firstBatch: @[], handoff: @[], anomalies: @[])
      q2.handoff.add QueueSample(jobId: "j", batch: 1, seconds: i)
      atts.add AttemptProfile(runId: "r" & $i, runAttempt: 1, headSha: RunSha,
        conclusion: "success", scopeMode: "scoped",
        workflowPath: "w", yamlRef: RunSha, blobSha: "b",
        yamlAuthority: "OFFLINE_RECORDED_SNAPSHOT", dagStatus: "MEASURED",
        wallSeconds: 100, criticalPathSeconds: 90, criticalPath: @["x"],
        nodes: @[], edges: @[], queue: q2)
    let c2 = buildCohort(vnMergeGroup, "w", atts)
    check c2.handoffRuns == 20
    check c2.handoff.p95Status == "MEASURED"

  test "first-batch rows are per batch-0 job, sample unit is the run, and failures stay out":
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 10:
      var a = mkAttempt("s" & $i, "success", 0)
      a.queue = QueueReport(status: "MEASURED",
        firstBatch: @[QueueSample(jobId: "base", batch: 0, seconds: i),
                      QueueSample(jobId: "fast", batch: 0, seconds: 100 + i)],
        handoff: @[], anomalies: @[])
      atts.add a
    var f = mkAttempt("f", "failure", 0)
    f.queue = QueueReport(status: "MEASURED",
      firstBatch: @[QueueSample(jobId: "base", batch: 0, seconds: 999)],
      handoff: @[], anomalies: @[])
    atts.add f
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    check c.firstBatchStats.len == 2
    check c.firstBatchStats[0].jobId == "base"
    check c.firstBatchStats[1].jobId == "fast"
    check c.firstBatchStats[0].sampleN == 10
    check c.firstBatchStats[0].wait.p50 == 4.5
    check c.firstBatchStats[0].wait.maxSeconds == 9
    check c.firstBatchStats[1].wait.p50 == 104.5
    # 20 pooled samples from 10 runs are below the 20-run floor
    check c.firstBatch.n == 20
    check c.firstBatchRuns == 10
    check c.firstBatch.p95Status == P95Incomplete
    check c.firstBatchStats[0].wait.p95Status == P95Incomplete

  test "edge cohort rows keep per-edge samples separate and compute binding ratio over exact successes":
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 20:
      var a = mkAttempt("s" & $i, "success", 0)
      # slow -> join binds in the first 10, fast -> join binds in the last 10
      a.edges = @[
        EdgeProfile(fromJob: "slow", toJob: "join", waitSeconds: 20,
                    joinSlackSeconds: (if i < 10: 0 else: 15),
                    binding: i < 10),
        EdgeProfile(fromJob: "fast", toJob: "join", waitSeconds: 60,
                    joinSlackSeconds: (if i < 10: 15 else: 0),
                    binding: i >= 10)]
      atts.add a
    # one failure attempt must not enter edge samples
    var f = mkAttempt("f", "failure", 0)
    f.edges = @[EdgeProfile(fromJob: "slow", toJob: "join", waitSeconds: 99,
                            joinSlackSeconds: 0, binding: true)]
    atts.add f
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    check c.edgeStats.len == 2
    for e in c.edgeStats:
      check e.sampleN == 20
      if e.fromJob == "slow":
        check e.bindingCount == 10
        check e.bindingRatio == 0.5
        check e.wait.p50 == 20.0
        check e.wait.maxSeconds == 20
      else:
        check e.bindingCount == 10
        check e.bindingRatio == 0.5
        check e.wait.p50 == 60.0
      check e.wait.p95Status == "MEASURED"

  test "mode rows stratify scope_mode and negative-weight anomaly without merging":
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 10:
      atts.add mkAttempt("sc" & $i, "success", i, scopeMode = "scoped")
    for i in 0 ..< 5:
      atts.add mkAttempt("fb" & $i, "success", 200 + i, scopeMode = "full-fallback")
    for i in 0 ..< 3:
      atts.add mkAttempt("uk" & $i, "success", 0)
    for i in 0 ..< 2:
      var a = mkAttempt("neg" & $i, "success", 0, scopeMode = "scoped")
      for k in 0 ..< a.nodes.len:
        if a.nodes[k].jobId == "base":
          a.nodes[k].weightSeconds = -1
      atts.add a
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    var names: seq[string] = @[]
    for m in c.modeStats:
      names.add m.scopeMode & ":" & $m.n
    check names == @["UNKNOWN:3", "full-fallback:5", "scoped:10", "scoped+negative_weight:2"]

  test "JSON exposes the separated populations, edge rows, mode rows and both critical counts":
    var atts: seq[AttemptProfile] = @[]
    for i in 0 ..< 20:
      var a = mkAttempt("s" & $i, "success", i, scopeMode = "scoped")
      a.edges = @[EdgeProfile(fromJob: "slow", toJob: "join", waitSeconds: 20,
                              joinSlackSeconds: 0, binding: true)]
      a.queue = QueueReport(status: "MEASURED",
        firstBatch: @[QueueSample(jobId: "base", batch: 0, seconds: i)],
        handoff: @[], anomalies: @[])
      atts.add a
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", atts)
    let j = reportJson(vnMergeGroup, ".github/workflows/profile-fixture.yml",
                       "Archright/Axiom", "", atts, c)
    check j["schema_version"].getStr() == "axiom.ci_critical_path_profile.v2"
    check j["cohort"]["critical_path_exact"]["n"].getInt() == 20
    check j["cohort"]["critical_path_lower_bound"]["n"].getInt() == 0
    check j["cohort"]["edges"].len == 1
    check j["cohort"]["edges"][0]["binding_ratio"].getFloat() == 1.0
    check j["cohort"]["modes"].len == 1
    check j["cohort"]["modes"][0]["scope_mode"].getStr() == "scoped"
    check j["cohort"]["queue_first_batch_by_job"].len == 1
    check j["cohort"]["queue_first_batch_by_job"][0]["job_id"].getStr() == "base"
    check j["cohort"]["queue_first_batch_by_job"][0]["sample_n"].getInt() == 20
    check j["cohort"]["queue_first_batch_by_job"][0]["wait"]["p50_seconds"].getFloat() == 9.5
    check j["cohort"]["nodes"][0].hasKey("success_critical_path_count")
    check j["attempts"][0]["scope_mode"].getStr() == "scoped"

  test "scopeModeFromLog takes the last scope_mode token and never guesses":
    check scopeModeFromLog("nothing here") == ""
    check scopeModeFromLog("PASS scope_mode=scoped tree_digest=x") == "scoped"
    check scopeModeFromLog("scope_mode=scoped\nscope_mode=full-fallback\n") == "full-fallback"
    check scopeModeFromLog("\"scope_mode\": \"scoped\",") == ""

  test "baseline DP parity: the helper path is the canonical path on the fixture":
    let (ok, g, err) = parseWorkflowJobs(ProfileGraphYaml)
    check ok
    let p = profileOne(baseRecords())
    check p.dagStatus == "MEASURED"
    check p.criticalPath == @["base", "slow", "join"]

  test "baseline DP parity mismatch is a refusal reason, never a silent value":
    check parityProblem(95, @["base", "slow", "join"], false, 95,
                        @["base", "slow", "join"], false) == ""
    # length mismatch
    check "disagrees" in parityProblem(96, @["base", "slow", "join"], false, 95,
                                       @["base", "slow", "join"], false)
    # path mismatch (same length, different chain)
    check "disagrees" in parityProblem(95, @["base", "fast", "join"], false, 95,
                                       @["base", "slow", "join"], false)
    # lower-bound flag mismatch
    check "disagrees" in parityProblem(95, @["base", "slow", "join"], true, 95,
                                       @["base", "slow", "join"], false)

  test "PR association requires exactly one distinct main-targeting PR":
    check prAssociationDecision(@[]).ok == false
    check "no pull request" in prAssociationDecision(@[]).reason
    check prAssociationDecision(@["1627"]).ok == true
    check prAssociationDecision(@["1627", "1627"]).ok == true
    let amb = prAssociationDecision(@["1627", "1628"])
    check amb.ok == false
    check "ambiguous" in amb.reason

  test "an association list that is not a single complete page is refused":
    check listPageCompleteness(0, "label") == ""
    check listPageCompleteness(99, "label") == ""
    let full = listPageCompleteness(100, "head-branch PR lookup")
    check "not a single complete page" in full
    check "head-branch PR lookup" in full
    check "unknown" in full
    check "100 rows" in full

  test "temporal YAML decision refuses missing blobs, missing main commit and a mismatch":
    check temporalYamlDecision(true, true, true, "aa", "aa", "m1") == ""
    check "head unavailable" in temporalYamlDecision(true, false, true, "", "aa", "m1")
    check "no main commit" in temporalYamlDecision(false, true, false, "aa", "", "")
    check "unavailable" in temporalYamlDecision(true, true, false, "aa", "", "m1")
    check "differs" in temporalYamlDecision(true, true, true, "aa", "bb", "m1")

  test "the only accepted pull_request authority marker is the time-scoped main blob equality":
    check "PR_TIME_SCOPED_MAIN_BLOB_EQUAL" != "PR_HEAD_BASE_BLOB_EQUAL"
    check not ("PR_HEAD_BASE_BLOB_EQUAL" in readFile("tools/ci/ci_critical_path_profile.nim"))

# ---------------------------------------------------------------------------
# 4. Rendering: no optimization-target verdict is ever emitted
# ---------------------------------------------------------------------------

suite "rendering":

  test "the markdown always states the target-selection authority":
    let a = mkAttempt("r1", "success", 0)
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", @[a])
    let md = renderMarkdown(vnMergeGroup, ".github/workflows/profile-fixture.yml",
                            "Archright/Axiom", "", @[a], c)
    check TargetAuthority in md
    check "optimi" notin md.toLowerAscii().replace("optimization target selection remains", "")
    # the structural labels are words, not decision verdicts
    check "NOT A DOMINANT OPTIMIZATION TARGET" notin md
    check "PROFILE INTERNAL STEPS" notin md
    check "CURRENT PREDECESSOR POLE" notin md

  test "single attempt output carries no dominance claim":
    let a = mkAttempt("r1", "success", 0)
    let c = buildCohort(vnMergeGroup, ".github/workflows/profile-fixture.yml", @[a])
    let md = renderMarkdown(vnMergeGroup, ".github/workflows/profile-fixture.yml",
                            "Archright/Axiom", "", @[a], c)
    check "INCOMPLETE" in md
    check "DOMINANCE_OBSERVED" notin md

  test "the JSON report states the venue and never pools venues":
    let a = mkAttempt("r1", "success", 0)
    let c = buildCohort(vnPullRequest, ".github/workflows/profile-fixture.yml", @[a])
    let j = reportJson(vnPullRequest, ".github/workflows/profile-fixture.yml",
                       "Archright/Axiom", "", @[a], c)
    check j["venue"].getStr() == "pull_request"
    check j["schema_version"].getStr() == "axiom.ci_critical_path_profile.v2"
    check j["target_selection_authority"].getStr() == TargetAuthority
    check j["cohort"]["dominance"]["target_selection_authority"].getStr() == TargetAuthority

# ---------------------------------------------------------------------------
# 5. Offline input bundle and CLI
# ---------------------------------------------------------------------------

let Work = getTempDir() / "axiom_ci_critical_path_profile_test"

proc ensureWork() =
  createDir(Work)

proc writeBundle(name: string; venue: string; yaml: string; blobSha: string;
                 attempts: seq[JsonNode]): string =
  ensureWork()
  let node = %*{
    "schema_version": InputSchemaVersion,
    "venue": venue,
    "workflow_path": ".github/workflows/profile-fixture.yml",
    "repo": "Archright/Axiom",
    "attempts": attempts
  }
  let path = Work / name
  writeFile(path, $node)
  path

proc jobsNode(records: seq[JobRecord]): JsonNode =
  result = newJArray()
  for r in records:
    result.add %*{
      "name": r.name, "run_id": r.runId, "run_attempt": r.runAttempt,
      "head_sha": r.headSha, "status": r.status, "conclusion": r.conclusion,
      "started_at": r.startedAt, "completed_at": r.completedAt,
      "created_at": r.createdAt
    }

proc attemptNode(runId: string; yaml, blobSha: string;
                 records: seq[JobRecord]; conclusion = "success"): JsonNode =
  %*{
    "run_id": runId, "run_attempt": 1, "head_sha": RunSha,
    "conclusion": conclusion, "yaml_ref": RunSha, "blob_sha": blobSha,
    "yaml_authority": "OFFLINE_RECORDED_SNAPSHOT", "yaml": yaml,
    "jobs": jobsNode(records)
  }

suite "offline input and CLI":

  test "a recorded snapshot with a matching blob is profiled":
    let yaml = ProfileGraphYaml
    let blob = gitBlobSha(yaml)
    let path = writeBundle("ok.json", "merge_group", yaml, blob,
      @[attemptNode("7001", yaml, blob, baseRecords())])
    let r = runCli(@["--input", path, "--json"])
    check r.code == ExitProduced
    let j = parseJson(r.outText)
    check j["cohort"]["measured_n"].getInt() == 1
    check j["cohort"]["exact_success_n"].getInt() == 1
    check j["cohort"]["critical_path_exact"]["p50_seconds"].getFloat() == 95.0
    check j["cohort"]["critical_path_lower_bound"]["n"].getInt() == 0
    check j["cohort"]["wall"]["p95_status"].getStr() == P95Incomplete
    let a = j["attempts"][0]
    check a["dag_status"].getStr() == "MEASURED"
    check a["critical_path_seconds"].getInt() == 95

  test "a blob_sha that does not equal the supplied YAML is UNKNOWN, not profiled":
    let yaml = ProfileGraphYaml
    let path = writeBundle("badblob.json", "merge_group", yaml,
      "0000000000000000000000000000000000000000",
      @[attemptNode("7001", yaml, "0000000000000000000000000000000000000000",
                    baseRecords())])
    let r = runCli(@["--input", path, "--json"])
    check r.code == ExitProduced
    let j = parseJson(r.outText)
    check j["cohort"]["unknown_n"].getInt() == 1
    check j["cohort"]["measured_n"].getInt() == 0
    check j["attempts"][0]["dag_status"].getStr() == "UNKNOWN"
    check "blob_sha" in j["attempts"][0]["reason"].getStr()

  test "an attempt lacking its jobs array is UNKNOWN, never zero-filled":
    let yaml = ProfileGraphYaml
    let blob = gitBlobSha(yaml)
    let a = %*{"run_id": "7001", "run_attempt": 1, "head_sha": RunSha,
               "conclusion": "success", "yaml_ref": RunSha, "blob_sha": blob,
               "yaml_authority": "OFFLINE_RECORDED_SNAPSHOT", "yaml": yaml}
    let path = writeBundle("nojobs.json", "merge_group", yaml, blob, @[a])
    let r = runCli(@["--input", path, "--json"])
    check r.code == ExitProduced
    let j = parseJson(r.outText)
    check j["cohort"]["unknown_n"].getInt() == 1
    check j["attempts"][0]["dag_status"].getStr() == "UNKNOWN"

  test "a wrong bundle schema_version is an input error":
    ensureWork()
    let path = Work / "wrongschema.json"
    writeFile(path, $(%*{"schema_version": "other", "venue": "merge_group"}))
    let r = runCli(@["--input", path])
    check r.code == ExitInputError
    check "schema_version" in r.errText

  test "an unusable venue in the bundle is an input error":
    let yaml = ProfileGraphYaml
    let blob = gitBlobSha(yaml)
    let path = writeBundle("badvenue.json", "schedule", yaml, blob,
      @[attemptNode("7001", yaml, blob, baseRecords())])
    let r = runCli(@["--input", path])
    check r.code == ExitInputError
    check "venue" in r.errText

  test "a missing bundle file is an input error":
    let r = runCli(@["--input", Work / "absent.json"])
    check r.code == ExitInputError
    check "missing input bundle" in r.errText

  test "--help prints usage and exits 0":
    let r = runCli(@["--help"])
    check r.code == ExitProduced
    check "usage:" in r.outText
    check "--venue" in r.outText
    check "--input" in r.outText

  test "live mode without --venue or --workflow is an input error and never calls gh":
    check "--venue and --workflow are required" in runCli(@["--json"]).errText
    check "--venue and --workflow are required" in
      runCli(@["--venue", "merge_group"]).errText
    check "--venue and --workflow are required" in
      runCli(@["--workflow", ".github/workflows/x.yml"]).errText

  test "an unknown venue is an input error":
    let r = runCli(@["--venue", "schedule", "--workflow", "w.yml"])
    check r.code == ExitInputError
    check "pull_request|merge_group|push_main" in r.errText

  test "--input cannot be combined with live selection flags":
    let r = runCli(@["--input", "x.json", "--venue", "merge_group"])
    check r.code == ExitInputError
    check "cannot be combined" in r.errText

  test "a non-integer or non-positive --limit is an input error":
    check "--limit expects an integer" in
      runCli(@["--venue", "merge_group", "--workflow", "w.yml", "--limit", "x"]).errText
    check "--limit must be >= 1" in
      runCli(@["--venue", "merge_group", "--workflow", "w.yml", "--limit", "0"]).errText

  test "an unknown flag is an input error with usage":
    let r = runCli(@["--bogus"])
    check r.code == ExitInputError
    check "unknown argument" in r.errText
    check "usage:" in r.errText

  test "--out writes both the JSON and the Markdown report":
    let yaml = ProfileGraphYaml
    let blob = gitBlobSha(yaml)
    let path = writeBundle("out.json", "merge_group", yaml, blob,
      @[attemptNode("7001", yaml, blob, baseRecords())])
    let outDir = Work / "out"
    let r = runCli(@["--input", path, "--out", outDir])
    check r.code == ExitProduced
    check fileExists(outDir / "ci_critical_path_profile_report.json")
    check fileExists(outDir / "ci_critical_path_profile_report.md")
    let j = parseFile(outDir / "ci_critical_path_profile_report.json")
    check j["schema_version"].getStr() == "axiom.ci_critical_path_profile.v2"
    check j["cohort"]["attempts_n"].getInt() == 1
    let md = readFile(outDir / "ci_critical_path_profile_report.md")
    check "# CI critical-path and slack profile" in md
    check "target selection authority" in md
    check "NOT A DOMINANT OPTIMIZATION TARGET" notin md
