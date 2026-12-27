## test_pre_pr_preflight.nim -- contract tests for tools/ci/pre_pr_preflight.nim.
##
## The helper is a local advisory pre-PR check, not an authority. These cases
## pin its pure judgments (the same rules the CI gates apply) and the status
## model: a missing required tool/input is FAIL, an optional skip is explicit
## (PASS_WITH_OPTIONAL_SKIP, never a plain PASS), and a non-verdict is UNKNOWN.

import std/[strutils, tables, unittest]
import ../../tools/ci/pre_pr_preflight as pp

suite "pre_pr_preflight pure rules":

  test "synthetic cache key matches docs_text_preflight CACHE_KEY_RE":
    check pp.hasSyntheticCacheKey("key axiom-b-" & "a".repeat(40) & "-" & "b".repeat(64))
    check not pp.hasSyntheticCacheKey("key axiom-b-" & "a".repeat(40) & "-" & "b".repeat(63))
    check not pp.hasSyntheticCacheKey("axiom-a-" & "a".repeat(40) & "-" & "b".repeat(64))

  test "long hex near a key word is flagged; short tails are not":
    check pp.hasLongHexNearKeyword("cache key " & "ab".repeat(12))
    check not pp.hasLongHexNearKeyword("cache key " & "ab".repeat(9))
    check not pp.hasLongHexNearKeyword("plain " & "ab".repeat(24))

  test "nlid low-prose risk mirrors docs_text_preflight heuristics":
    check pp.nlidRisk("Verification PASS complete")
    check pp.nlidRisk("status " & "\xe2\x86\x92" & " PASS after run")
    check not pp.nlidRisk("This sentence has clearly more than six ASCII words in it")
    check not pp.nlidRisk("short PASS")
    check not pp.nlidRisk("Verification complete without a status mark")

  test "language ban: new interpreted scripts are banned, allowed extensions pass":
    check pp.isBannedNewFile("tools/ci/helper.sh")
    check pp.isBannedNewFile("tools/ci/helper.py")
    check pp.isBannedNewFile("src/gate/thing.js")
    check not pp.isBannedNewFile("tools/ci/pre_pr_preflight.nim")
    check not pp.isBannedNewFile("docs/evidence/note.md")
    check not pp.isBannedNewFile("Makefile")
    check not pp.isBannedNewFile(".github/workflows/x.yml")
    check not pp.isBannedNewFile("src/frontend/rust/a.rs")
    check pp.isBannedNewFile("src/core/a.rs")

  test "callee pin parser takes the 40-hex sha from the uses line only":
    let yml = "    uses: Archright/Axiom/.github/workflows/runner-pool-acceptance.yml@" &
      "40076e8c9c8bdf0caeb35f8e8092d21240743e64\n"
    check pp.parseCalleePin(yml) == "40076e8c9c8bdf0caeb35f8e8092d21240743e64"
    check pp.parseCalleePin("# runner-pool-acceptance.yml@deadbeef\n") == ""
    check pp.parseCalleePin("runner-pool-acceptance.yml@1234\n") == ""

  test "closure drift reports only members whose recorded sha differs":
    let doc = @[pp.ClosureEntry(path: "ci/checker.mk", sha: "aaa"),
                pp.ClosureEntry(path: "Makefile", sha: "bbb")]
    var eff = initTable[string, string]()
    eff["ci/checker.mk"] = "zzz"
    eff["Makefile"] = "bbb"
    check pp.closureDrift(doc, eff) == @["ci/checker.mk"]

  test "check-nim-theater output: finding lines kept, summary dropped":
    let scanOut = "src/a.nim:12: [S1] Swallowed failure: except CatchableError: discard\n" &
      "tools/ci/b.nim:7: [S4] some message\n\nFAIL: 2 theater pattern(s) detected\n"
    check pp.theaterFindingLines(scanOut) == @[
      "src/a.nim:12: [S1] Swallowed failure: except CatchableError: discard",
      "tools/ci/b.nim:7: [S4] some message"]
    check pp.theaterFindingLines("PASS: no theater patterns detected\n").len == 0

  test "check-nim-theater verdict: clean pass, findings fail, other exit unknown":
    check pp.theaterVerdict(0, @[]) == pp.stPass
    check pp.theaterVerdict(1, @["src/a.nim:1: [S1] x"]) == pp.stFail
    check pp.theaterVerdict(0, @["src/a.nim:1: [S1] x"]) == pp.stFail
    check pp.theaterVerdict(2, @[]) == pp.stUnknown

  test "overall verdict separates optional skip from plain pass and fail":
    let pass = pp.CheckResult(name: "a", status: pp.stPass, required: true)
    let optSkip = pp.CheckResult(name: "b", status: pp.stSkippedOptional, required: false)
    let na = pp.CheckResult(name: "c", status: pp.stNotApplicable, required: false)
    let failReq = pp.CheckResult(name: "d", status: pp.stFail, required: true)
    let unkReq = pp.CheckResult(name: "e", status: pp.stUnknown, required: true)
    let optFail = pp.CheckResult(name: "f", status: pp.stFail, required: false)
    check pp.overallVerdict([pass, na]) == "PASS"
    check pp.overallVerdict([pass, optSkip]) == "PASS_WITH_OPTIONAL_SKIP"
    check pp.overallVerdict([pass, optSkip, failReq]) == "FAIL"
    check pp.overallVerdict([pass, unkReq]) == "UNKNOWN"
    check pp.overallVerdict([pass, optFail]) == "FAIL"
    check pp.verdictExit("PASS") == 0
    check pp.verdictExit("PASS_WITH_OPTIONAL_SKIP") == 0
    check pp.verdictExit("FAIL") == 1
    check pp.verdictExit("UNKNOWN") == 2
