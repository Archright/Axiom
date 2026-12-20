## Unit tests for the nimtry precision batch:
## - LCOM minimum-function-count precision (solid_queries wrapper)
## - hardcoded-home placeholder precision (safety_queries scanner)

import std/[unittest, options, strutils]
import gate/architecture_ast_facts
import core/gate/architecture_policy
import gate/nimtry/solid_queries
import gate/nimtry/safety_queries

proc factFn(name: string; refs: seq[string]): FunctionFact =
  FunctionFact(name: name, variableRefs: refs)

suite "nimtry precision batch":
  test "LCOM findings are skipped below five functions":
    var policy: ArchitecturePolicy
    policy.cohesion.maxLcom = 0.8
    policy.cohesion.minTcc = 0.0
    let tiny = ModuleFacts(path: "tiny.nim", functions: @[
      factFn("a1", @["x1"]), factFn("a2", @["x2"])])
    let large = ModuleFacts(path: "large.nim", functions: @[
      factFn("b1", @["y1"]), factFn("b2", @["y2"]), factFn("b3", @["y3"]),
      factFn("b4", @["y4"]), factFn("b5", @["y5"])])
    let vs = checkCohesionV2Filtered(@[tiny, large], policy)
    check vs.len == 1
    check vs[0].files == @["large.nim"]
    check "LCOM=" in vs[0].detail

  test "concrete hardcoded home paths are still reported":
    let vs = scanFileForForbiddenPatterns("sample.nim",
      "let home = \"/home/alice/project\"\n")
    var found = false
    for v in vs:
      if v.rule == "SAFETY-hardcoded-home":
        found = true
    check found

  test "placeholder and detector-prefix home literals are not reported":
    let vs = scanFileForForbiddenPatterns("sample.nim",
      "let fixture = \"/home/user/project\"\n" &
      "const AbsolutePathPatterns = [\"/home/\", \"/Users/\"]\n")
    for v in vs:
      check v.rule != "SAFETY-hardcoded-home"

  test "isMainModule guard dispatching to main is allowed outside I/O boundary":
    let vs = scanFileForForbiddenPatterns("src/gate/sample_entry.nim",
      "proc main() = discard\n\nwhen isMainModule:\n  main()\n")
    for v in vs:
      check v.rule != "SAFETY-no-main-module-in-src"

  test "isMainModule guard dispatching a qualified main is allowed":
    let vs = scanFileForForbiddenPatterns("src/gate/sample_entry.nim",
      "import gate/sample_cli\n\nwhen isMainModule:\n  sample_cli.main()\n")
    for v in vs:
      check v.rule != "SAFETY-no-main-module-in-src"

  test "isMainModule demo block outside I/O boundary is still reported":
    let vs = scanFileForForbiddenPatterns("src/gate/sample_demo.nim",
      "when isMainModule:\n  echo \"demo\"\n")
    var found = false
    for v in vs:
      if v.rule == "SAFETY-no-main-module-in-src":
        found = true
        check v.severity == "error"
    check found
