import std/[os, osproc, strutils, strtabs, unittest]

const
  WorkflowRel = ".github/workflows/runner-pool-acceptance.yml"
  JobId = "select"
  BaseStepPrefix = "Resolve deterministic diff base"
  ClosureStepPrefix = "Produce oracle evidence"

proc repoRoot(): string =
  result = absolutePath(currentSourcePath())
  for _ in 0 ..< 3:
    result = result.parentDir()

proc extractStep(path, job, prefix: string): string =
  const Script = """
import sys, yaml
d = yaml.safe_load(open(sys.argv[1], encoding='utf-8'))
steps = d['jobs'][sys.argv[2]]['steps']
hits = [s for s in steps if s.get('name', '').startswith(sys.argv[3])]
if len(hits) != 1:
    sys.exit('expected exactly one step, got %d' % len(hits))
sys.stdout.buffer.write(hits[0].get('run', '').encode('utf-8'))
"""
  let py = getTempDir() / ("mg_closure_extract_" & $getCurrentProcessId() & ".py")
  writeFile(py, Script)
  let (outp, code) = execCmdEx(
    "python3 " & quoteShell(py) & " " & quoteShell(path) & " " &
    quoteShell(job) & " " & quoteShell(prefix))
  removeFile(py)
  doAssert code == 0, "workflow step extraction failed: " & outp
  result = outp

proc substitute(body: string): string =
  result = body
  result = result.replace("${{ github.event_name }}", "${MG_EVENT_NAME}")
  result = result.replace("${{ github.event.pull_request.base.sha }}", "${MG_PR_BASE}")
  result = result.replace("${{ github.event.pull_request.head.sha }}", "${MG_PR_HEAD}")
  result = result.replace("${{ steps.base.outputs.base }}", "${MG_BASE}")
  result = result.replace("${{ steps.base.outputs.head }}", "${MG_HEAD}")
  result = result.replace("${{ steps.base.outputs.h }}", "${MG_H}")
  doAssert "${{" notin result, "unsubstituted GitHub Actions token"

proc git(repo, args: string): string =
  let (outp, code) = execCmdEx("git -C " & quoteShell(repo) & " " & args)
  doAssert code == 0, "git " & args & " failed: " & outp
  result = outp.strip()

proc put(path, content: string) =
  createDir(path.parentDir)
  writeFile(path, content)

proc shellPath(path: string): string =
  when defined(windows):
    result = path.replace('\\', '/')
  else:
    result = path

proc bashCommand(script: string): string =
  when defined(windows):
    let gitBash = "C:\\Program Files\\Git\\bin\\bash.exe"
    if fileExists(gitBash):
      return quoteShell(gitBash) & " " & quoteShell(shellPath(script))
  result = "bash " & quoteShell(shellPath(script))

proc runStep(script, repo, eventName: string; base = ""; head = ""):
    tuple[outp: string; code: int; outputs: string] =
  let outPath = repo / "github_output.txt"
  writeFile(outPath, "")
  let env = newStringTable(modeCaseInsensitive)
  for k, v in envPairs():
    env[k] = v
  env["GITHUB_OUTPUT"] = shellPath(outPath)
  env["MG_EVENT_NAME"] = eventName
  env["MG_PR_BASE"] = base
  env["MG_PR_HEAD"] = head
  let (outp, code) = execCmdEx(
    bashCommand(script), env = env,
    options = {poUsePath, poStdErrToStdOut}, workingDir = repo)
  result = (outp, code, readFile(outPath))

suite "merge_group execution-closure subject (#1157)":

  test "producer publishes H=parent2(G) and the closure step consumes H":
    let baseBody = extractStep(repoRoot() / WorkflowRel, JobId, BaseStepPrefix)
    let closureBody = extractStep(repoRoot() / WorkflowRel, JobId, ClosureStepPrefix)
    check "echo \"h=$H\" >> \"$GITHUB_OUTPUT\"" in baseBody
    check "HEAD^2^{commit}" in baseBody
    check "expected 2; H=parent2 undefined" in baseBody
    check "H=\"${{ steps.base.outputs.h }}\"" in closureBody
    check "derive_checker_closure --ref \"$H\"" in closureBody
    check "derive_checker_closure --ref \"$HEAD\"" notin closureBody

  test "stale-base merge commit selects parent2 as H; HEAD stays G":
    let repo = getTempDir() / ("mg_closure_fixture_" & $getCurrentProcessId())
    if dirExists(repo):
      removeDir(repo)
    createDir(repo)
    discard git(repo, "init -q")
    discard git(repo, "config user.email t@t")
    discard git(repo, "config user.name t")

    put(repo / "nimble.lock", "lock-v1\n")
    put(repo / "config/trusted_checker_closure.json", "{\"gen\":\"old\"}\n")
    put(repo / "src/cli/merge_cli.nim", "old\n")
    discard git(repo, "add -A")
    discard git(repo, "commit -qm B0")
    let b0 = git(repo, "rev-parse HEAD")

    discard git(repo, "checkout -q -b h " & b0)
    put(repo / "src/cli/merge_cli.nim", "h\n")
    discard git(repo, "add -A")
    discard git(repo, "commit -qm H")
    let h = git(repo, "rev-parse HEAD")

    discard git(repo, "checkout -q --detach " & b0)
    put(repo / "config/trusted_checker_closure.json", "{\"gen\":\"rotated\"}\n")
    discard git(repo, "add -A")
    discard git(repo, "commit -qm B")
    let b = git(repo, "rev-parse HEAD")

    discard git(repo, "merge -q --no-ff -m G h")
    let g = git(repo, "rev-parse HEAD")
    check git(repo, "rev-parse HEAD^1") == b
    check git(repo, "rev-parse HEAD^2") == h

    let baseBody = substitute(extractStep(repoRoot() / WorkflowRel, JobId, BaseStepPrefix))
    let script = repo / "base_step.sh"
    writeFile(script, baseBody)

    let (outp, code, outputs) = runStep(script, repo, "merge_group")
    check code == 0
    check ("base=" & b) in outputs
    check ("head=" & g) in outputs
    check ("h=" & h) in outputs
    check outp.len >= 0

    discard git(repo, "checkout -q --detach " & b)
    let (outp2, code2, _) = runStep(script, repo, "merge_group")
    check code2 != 0
    check ("expected 2; H=parent2 undefined" in outp2) or
          ("has 1 parents" in outp2)

    let (outp3, code3, outputs3) = runStep(script, repo, "pull_request", b, h)
    check code3 == 0
    check ("head=" & h) in outputs3
    check ("h=" & h) in outputs3
    check outp3.len >= 0

    removeDir(repo)

  test "select job compiles impact-closure from the B worktree only (DEBT#467)":
    let workflow = readFile(repoRoot() / WorkflowRel)
    check workflow.count("tools/ci/impact_closure_selector.nim") == 1
    check "Build selector (impact-closure" notin workflow
    let bCompile = extractStep(repoRoot() / WorkflowRel, JobId, "Compile oracle")
    let worktreeAdd = bCompile.find("git worktree add --detach /tmp/btree")
    let enterWorktree = bCompile.find("cd /tmp/btree")
    let buildSelector = bCompile.find(
      "nim c --hints:off --skipParentCfg --skipProjCfg --path:src " &
      "-o:bin/impact-closure tools/ci/impact_closure_selector.nim")
    let copyBinaries = bCompile.find(
      "cp bin/derive_checker_closure bin/proof_reconcile_gate " &
      "bin/impact-closure \"$GITHUB_WORKSPACE/bin/\"")
    check worktreeAdd >= 0
    check enterWorktree > worktreeAdd
    check buildSelector > enterWorktree
    check copyBinaries > buildSelector
    let runSelector = extractStep(repoRoot() / WorkflowRel, JobId, "Run selector")
    check "bin/impact-closure --base" in runSelector
