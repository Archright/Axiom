import core/trusted/layer_declaration
axiomLayer "tools"
{.push raises: [CatchableError].}

## Produce the P4 reproduction observation for the launch-evidence manifest.
##
## ReproductionPass (docs/spec/productization_contract_freeze_v1.md section 2.1)
## is "the same canonical input + same execution contract reproduces the same
## canonical result / artifact identity". The canonical G7 lane proves once
## (PRUNE #1, docs/spec/execution_accounting_contract.md section 16), so the
## second execution this predicate needs is run HERE, in a state directory
## outside the checkout's canonical state:
##
##   - the run is `--fresh` over a copied scope lock + baseline, so it shares no
##     cached proof with the canonical run;
##   - AXIOM_STATE_DIR and AXIOM_PROVE_VAULT_DIR point into the isolated
##     directory, so neither the canonical proof state nor the shared certificate
##     vault is read for reuse or written to (measured: the shared vault bytes are
##     unchanged; the only root-side effect is one additive TrustCommit journal
##     entry, which is append-only evidence and not an input to any other seal);
##   - the observation records only the two canonical digests, the subject, and
##     the exit codes — timings and paths are not identity.
##
## The observation is written to logs/evidence_reproduction.json and read by
## tools/ci/evidence_manifest.nim. Absence of that file makes P4 UNMEASURED in
## the manifest; it never makes P4 pass.

import std/[json, os, osproc, streams, strutils, tempfiles]
import core/axiom_pragmas
from core/trusted/stdlib_shield import safeMoveFile

const
  Ax = "bin/ax"
  State = "logs/ax_proof_state.json"
  Out = "logs/evidence_reproduction.json"
  ScopeLock = "data/verification_scope.lock"
  Baseline = "data/baseline.json"
  Target = "normalizeMaxWorkers"
  ReproRoot = "build/tmp/evidence-reproduction"

template require(condition: bool; message: string) =
  if not condition:
    raise newException(IOError, message)

proc capture(program: string; args: openArray[string]; env: seq[(string, string)] = @[]): string {.
    axiomEffect: IOEffect.} =
  var command = quoteShell(program)
  for a in args: command.add(" " & quoteShell(a))
  var assignments = ""
  for (k, v) in env: assignments.add(k & "=" & quoteShell(v) & " ")
  let p = startProcess("/bin/sh", args = ["-c", assignments & command],
    options = {poUsePath, poStdErrToStdOut})
  defer: p.close()
  result = p.outputStream.readAll()
  let code = p.waitForExit()
  require(code == 0, program & " exited " & $code & ": " & result.strip())

proc captureExit(program: string; args: openArray[string]; env: seq[(string, string)] = @[]): tuple[output: string, code: int] {.
    axiomEffect: IOEffect.} =
  var command = quoteShell(program)
  for a in args: command.add(" " & quoteShell(a))
  var assignments = ""
  for (k, v) in env: assignments.add(k & "=" & quoteShell(v) & " ")
  let p = startProcess("/bin/sh", args = ["-c", assignments & command],
    options = {poUsePath, poStdErrToStdOut})
  defer: p.close()
  result.output = p.outputStream.readAll()
  result.code = p.waitForExit()

proc requireFile(path: string) {.axiomEffect: IOEffect.} =
  require(fileExists(path) and getFileSize(path) > 0, "missing or empty input: " & path)

proc checkout(): tuple[head, tree: string] {.axiomEffect: IOEffect.} =
  require(fileExists(".axiom_root"), "run from the producing checkout root")
  result = (capture("git", ["rev-parse", "--verify", "HEAD"]).strip(),
            capture("git", ["rev-parse", "--verify", "HEAD^{tree}"]).strip())
  require(result.head.len == 40 and result.tree.len == 40, "unmeasured Git subject")

proc canonicalDigest(): string {.axiomEffect: IOEffect.} =
  requireFile(State)
  let digest = capture(Ax, ["report", "--canonical-digest", "--state-file", State]).strip()
  require(digest.len == 64, "canonical report digest unavailable")
  digest

proc isolate(root: string) {.axiomEffect: IOEffect.} =
  if dirExists(root): removeDir(root)
  createDir(root / "data")
  createDir(root / "logs")
  createDir(root / "vault")
  copyFile(ScopeLock, root / "data" / "verification_scope.lock")
  copyFile(Baseline, root / "data" / "baseline.json")

proc observe() {.axiomEffect: IOEffect.} =
  require(fileExists(".axiom_root"), "run from the producing checkout root")
  require(capture("git", ["status", "--porcelain", "--untracked-files=no"]).len == 0,
    "tracked worktree is dirty")
  let subject = checkout()
  let baseline = canonicalDigest()
  let root = absolutePath(ReproRoot)
  isolate(root)
  let env = @[("AXIOM_CI", "1"), ("AXIOM_STATE_DIR", root),
              ("AXIOM_PROVE_VAULT_DIR", root / "vault")]
  let prove = captureExit(Ax, ["prove", "--target", Target, "--fresh"], env)
  require(prove.code == 0, "second canonical execution failed: " & prove.output.strip())
  let reproState = root / "logs" / "ax_proof_state.json"
  requireFile(reproState)
  let repro = capture(Ax, ["report", "--canonical-digest", "--state-file", reproState], env).strip()
  require(repro.len == 64, "second canonical execution produced no canonical digest")
  let reproSubject = capture("jq", ["-r", ".runSubject.commit", reproState]).strip()
  let reproTree = capture("jq", ["-r", ".runSubject.tree", reproState]).strip()
  require(checkout() == subject, "checkout changed during reproduction measurement")
  let observation = %*{
    "schemaVersion": "axiom.evidence-reproduction.v1",
    "subject": {"schemaVersion": "axiom.run-subject.v1", "commit": subject.head, "tree": subject.tree},
    "canonicalDigest": baseline,
    "reproducedDigest": repro,
    "reproducedSubject": {"schemaVersion": "axiom.run-subject.v1", "commit": reproSubject, "tree": reproTree},
    "reproducedOverFreshState": true,
    "equal": baseline == repro
  }
  let (file, path) = createTempFile(".evidence-reproduction-", ".tmp", "logs")
  defer:
    if fileExists(path): removeFile(path)
  try: file.write($observation & "\n")
  finally: close(file)
  safeMoveFile(path, Out)
  echo "reproduction observed: canonicalDigest=", baseline, " reproducedDigest=", repro,
       " equal=", $(baseline == repro)
  if baseline != repro:
    echo "evidence reproduction FAIL: the second canonical execution did not reproduce the canonical digest"
    quit(1)

when isMainModule:
  try:
    require(commandLineParams().len == 0, "takes no arguments")
    observe()
  except CatchableError as e:
    stderr.writeLine("evidence reproduction FAIL: " & e.msg)
    quit(1)

{.pop.}
