## test_trusted_writer_set_gate.nim — job-level effective-permission contract
## for tools/ci/trusted_writer_set_gate.nim (DEBT#557).
##
## The gate's pure half (scanWorkflow / judge) is imported directly — no
## subprocess, no fixture tree, no git. The cases pin the semantics that the
## bash scanner could not express:
##
##   * a job-level `permissions:` block REPLACES the workflow block (a job
##     that names only `contents: read` is not a writer even when the workflow
##     block says `write`);
##   * a job block that omits `contents` grants `none` (GitHub semantics);
##   * flow-style maps (`permissions: {contents: write}`) are read, not
##     skipped — a silent skip would be a fail-open;
##   * a workflow with no permissions block anywhere is UNPROVABLE, so only the
##     explicitly known instances pass (R4);
##   * delta mode (base vs head) flags a job that gained write (R2), and a
##     declared `trustedWriterJobs` set must match exactly (R3).

import std/[json, os, osproc, sequtils, strutils, unittest]

import ../../tools/ci/trusted_writer_set_gate

const
  WriterPath = ".github/workflows/certificate-mint.yml"
  AdmissionPath = ".github/workflows/admission-gate-v2.yml"
  AdmissionSha = "13bd4e55e9bf8a531d9d608c13d3fc2657478998"

  ## The 3-item set measured on origin/main (ADR-0049 §2.6), sorted.
  RealJobs = @[
    ".github/workflows/admission-gate-v2.yml#mint-prepare",
    ".github/workflows/admission-gate-v2.yml#mint-publish",
    ".github/workflows/certificate-mint.yml#publish",
  ]

  AdmissionTwoWriteJobs =
    "name: gate\n" &
    "on: pull_request\n" &
    "permissions:\n" &
    "  contents: read\n" &
    "jobs:\n" &
    "  mint-prepare:\n" &
    "    permissions:\n" &
    "      contents: write\n" &
    "    runs-on: ubuntu-latest\n" &
    "  mint-publish:\n" &
    "    permissions:\n" &
    "      contents: write\n" &
    "    runs-on: ubuntu-latest\n"

  AdmissionOneWriteJob =
    "name: gate\n" &
    "on: pull_request\n" &
    "permissions:\n" &
    "  contents: read\n" &
    "jobs:\n" &
    "  mint-prepare:\n" &
    "    permissions:\n" &
    "      contents: write\n" &
    "    runs-on: ubuntu-latest\n"

  AdmissionExtraJob =
    AdmissionTwoWriteJobs &
    "  extra-writer:\n" &
    "    permissions:\n" &
    "      contents: write\n" &
    "    runs-on: ubuntu-latest\n"

  FixtureCert =
    "name: mint\n" &
    "on: workflow_call\n" &
    "permissions:\n" &
    "  contents: write\n" &
    "jobs:\n" &
    "  publish:\n" &
    "    permissions:\n" &
    "      contents: write\n" &
    "    runs-on: ubuntu-latest\n" &
    "    steps:\n" &
    "      - run: echo\n"

  FixtureAdmissionCheck =
    "name: admission\n" &
    "on: workflow_call\n" &
    "permissions:\n" &
    "  contents: read\n" &
    "jobs:\n" &
    "  check:\n" &
    "    runs-on: ubuntu-latest\n"

  TopWrite =
    "name: mint\n" &
    "on: workflow_call\n" &
    "permissions:\n" &
    "  contents: write\n" &
    "jobs:\n" &
    "  publish:\n" &
    "    runs-on: ubuntu-latest\n" &
    "    steps:\n" &
    "      - run: echo\n"

  TopReadJobWrite =
    "name: gate\n" &
    "on: pull_request\n" &
    "permissions:\n" &
    "  contents: read\n" &
    "jobs:\n" &
    "  mint-publish:\n" &
    "    permissions:\n" &
    "      contents: write\n" &
    "    runs-on: ubuntu-latest\n"

  TopRead =
    "name: gate\n" &
    "on: pull_request\n" &
    "permissions:\n" &
    "  contents: read\n" &
    "jobs:\n" &
    "  check:\n" &
    "    runs-on: ubuntu-latest\n"

  JobReadOnly =
    "name: gate\n" &
    "on: pull_request\n" &
    "permissions:\n" &
    "  contents: write\n" &
    "jobs:\n" &
    "  narrowed:\n" &
    "    permissions:\n" &
    "      contents: read\n" &
    "    runs-on: ubuntu-latest\n"

  JobMapWithoutContents =
    "name: gate\n" &
    "on: pull_request\n" &
    "permissions:\n" &
    "  contents: write\n" &
    "jobs:\n" &
    "  narrowed:\n" &
    "    permissions:\n" &
    "      id-token: write\n" &
    "    runs-on: ubuntu-latest\n"

  TopWriteAll =
    "name: gate\n" &
    "on: push\n" &
    "permissions: write-all\n" &
    "jobs:\n" &
    "  j:\n" &
    "    runs-on: ubuntu-latest\n"

  TopFlowWrite =
    "name: gate\n" &
    "on: push\n" &
    "permissions: {contents: write, id-token: read}\n" &
    "jobs:\n" &
    "  j:\n" &
    "    runs-on: ubuntu-latest\n"

  JobFlowWrite =
    "name: gate\n" &
    "on: push\n" &
    "permissions:\n" &
    "  contents: read\n" &
    "jobs:\n" &
    "  j:\n" &
    "    permissions: {contents: write}\n" &
    "    runs-on: ubuntu-latest\n"

  NoPermissions =
    "name: reusable\n" &
    "on: workflow_call\n" &
    "jobs:\n" &
    "  j:\n" &
    "    runs-on: ubuntu-latest\n"

func declaredSet(jobs: seq[string] = @[]): DeclaredWriterSet =
  DeclaredWriterSet(writerWorkflow: WriterPath, admissionSha: AdmissionSha,
                    writerJobs: jobs)

func scanOf(path, src: string): WorkflowScan =
  scanWorkflow(path, src)

func realTree(): seq[WorkflowScan] =
  ## The measured shape (ADR-0049 §2.6): one top-level writer with an
  ## explicit `publish` job write plus two admission-gate job writes.
  @[scanOf(WriterPath, TopWrite),
    scanOf(AdmissionPath, AdmissionTwoWriteJobs)]

proc repoRoot(): string =
  result = absolutePath(currentSourcePath())
  for _ in 0 ..< 3:
    result = result.parentDir()

proc runGit(dir, args: string): string =
  let (outp, code) = execCmdEx("git -C " & quoteShell(dir) & " " & args)
  doAssert code == 0, "git " & args & " failed: " & outp
  result = outp.strip()

proc freshFixture(tag: string): string =
  result = getTempDir() / ("tws_sh_fixture_" & tag & "_" & $getCurrentProcessId())
  if dirExists(result):
    removeDir(result)
  createDir(result / ".github" / "workflows")
  createDir(result / "config")

proc writeFixture(root, certSrc, admSrc: string, jobs: seq[string],
                  includeField: bool) =
  ## A self-contained repo: one top-level writer + job-level writes + an
  ## admission-check.yml whose committed blob is the declared sha.
  writeFile(root / ".github" / "workflows" / "certificate-mint.yml", certSrc)
  writeFile(root / ".github" / "workflows" / "admission-gate-v2.yml", admSrc)
  writeFile(root / ".github" / "workflows" / "admission-check.yml",
            FixtureAdmissionCheck)
  discard runGit(root, "init -q")
  discard runGit(root, "config user.email tws-fixture@example.invalid")
  discard runGit(root, "config user.name tws-fixture")
  discard runGit(root, "config commit.gpgsign false")
  let sha = runGit(root, "hash-object .github/workflows/admission-check.yml")
  var node = %*{
    "schemaVersion": "axiom.trusted-writer-set.v1",
    "trustedWriterWorkflow": WriterPath,
    "trustedAdmissionWorkflowSha": sha,
  }
  if includeField:
    node["trustedWriterJobs"] = %jobs
  writeFile(root / "config" / "trusted_writer_set.json", node.pretty & "\n")
  discard runGit(root, "add -A")
  discard runGit(root, "commit -q -m fixture")

proc runShellGate(root: string, requireDeclared: bool): tuple[output: string, exitCode: int] =
  let script = repoRoot() / "tools" / "ci" / "verify_trusted_writer_set.sh"
  var cmd = "bash " & quoteShell(script) & " --main-root " & quoteShell(root)
  if requireDeclared:
    cmd.add(" --require-declared-jobs")
  result = execCmdEx(cmd)

suite "trusted_writer_set_gate — scan semantics":
  test "top-level contents: write marks the workflow writer":
    let s = scanOf(WriterPath, TopWrite)
    check s.errors.len == 0
    check s.isTopWriter
    check s.jobs.len == 1
    check s.effectiveContents(s.jobs[0]) == cpWrite

  test "job-level block replaces the workflow block (narrowing)":
    let s = scanOf(".github/workflows/gate.yml", JobReadOnly)
    check s.isTopWriter
    check s.effectiveContents(s.jobs[0]) == cpRead

  test "job block without contents grants none":
    let s = scanOf(".github/workflows/gate.yml", JobMapWithoutContents)
    check s.effectiveContents(s.jobs[0]) == cpNone

  test "job-level write is observed under a read-only workflow":
    let s = scanOf(".github/workflows/gate.yml", TopReadJobWrite)
    check not s.isTopWriter
    check s.effectiveContents(s.jobs[0]) == cpWrite
    check jobWriters(@[s]) == @[".github/workflows/gate.yml#mint-publish"]

  test "write-all and flow-style maps are parsed, not skipped":
    check scanOf(".github/workflows/a.yml", TopWriteAll).isTopWriter
    check scanOf(".github/workflows/b.yml", TopFlowWrite).isTopWriter
    let flowJob = scanOf(".github/workflows/c.yml", JobFlowWrite)
    check not flowJob.isTopWriter
    check flowJob.effectiveContents(flowJob.jobs[0]) == cpWrite

  test "unparsable permissions scalar is an error, not a silent pass":
    let s = scanOf(".github/workflows/d.yml",
                   "permissions: contents\njobs:\n  j:\n    runs-on: x\n")
    check s.errors.len > 0

suite "trusted_writer_set_gate — judgment":
  test "R1: exactly the declared top-level writer passes":
    let v = judge(@[scanOf(WriterPath, TopWrite)], declaredSet(), @[], false)
    check v.ok
    check v.topWriters == @[WriterPath]

  test "R1: an extra top-level writer fails":
    let v = judge(@[scanOf(WriterPath, TopWrite),
                    scanOf(".github/workflows/evil.yml", TopWrite)],
                  declaredSet(), @[], false)
    check not v.ok
    check "tws_top_writer_unexpected:.github/workflows/evil.yml" in v.reasons

  test "R1: a missing declared writer fails":
    let v = judge(@[scanOf(".github/workflows/gate.yml", TopRead)],
                  declaredSet(), @[], false)
    check not v.ok
    check "tws_declared_writer_not_observed:" & WriterPath in v.reasons

  test "R2: a job that gains write relative to base fails":
    let base = @[scanOf(".github/workflows/gate.yml", TopRead)]
    let head = @[scanOf(".github/workflows/gate.yml", TopReadJobWrite),
                 scanOf(WriterPath, TopWrite)]
    let v = judge(head, declaredSet(), base, true)
    check not v.ok
    check "tws_job_level_write_added:.github/workflows/gate.yml#mint-publish" in v.reasons

  test "R2: pre-existing job-level writers are accepted":
    let tree = @[scanOf(WriterPath, TopWrite),
                 scanOf(".github/workflows/gate.yml", TopReadJobWrite)]
    let v = judge(tree, declaredSet(), tree, true)
    check v.ok

  test "R3: declared job set must match exactly":
    let tree = @[scanOf(WriterPath, TopWrite)]
    let exact = judge(tree, declaredSet(@[WriterPath & "#publish"]), @[], false)
    check exact.ok
    let missing = judge(tree, declaredSet(@[WriterPath & "#other"]), @[], false)
    check not missing.ok
    check "tws_job_not_declared:" & WriterPath & "#publish" in missing.reasons
    check "tws_declared_job_not_observed:" & WriterPath & "#other" in missing.reasons

  test "R4: a new unconstrained workflow fails, a known one is a note":
    let unknown = judge(@[scanOf(WriterPath, TopWrite),
                          scanOf(".github/workflows/evil.yml", NoPermissions)],
                        declaredSet(), @[], false)
    check not unknown.ok
    check "tws_unconstrained_workflow:.github/workflows/evil.yml" in unknown.reasons

    let known = judge(@[scanOf(WriterPath, TopWrite),
                        scanOf(".github/workflows/byo-agent.yml", NoPermissions)],
                      declaredSet(), @[], false)
    check known.ok
    var sawKnown = false
    for note in known.notes:
      if "byo-agent.yml" in note:
        sawKnown = true
    check sawKnown

  test "R3: the real three-item job set matches exactly":
    let tree = realTree()
    check jobWriters(tree) == RealJobs
    let v = judge(tree, declaredSet(RealJobs), @[], false)
    check v.ok
    check v.jobWriters == RealJobs

  test "R3: a declared job missing from the tree fails":
    let tree = @[scanOf(WriterPath, TopWrite),
                 scanOf(AdmissionPath, AdmissionOneWriteJob)]
    let v = judge(tree, declaredSet(RealJobs), @[], false)
    check not v.ok
    check "tws_declared_job_not_observed:" & AdmissionPath & "#mint-publish" in v.reasons
    check "tws_job_not_declared:" & AdmissionPath & "#mint-prepare" notin v.reasons

  test "R3: an extra observed job fails":
    let tree = @[scanOf(WriterPath, TopWrite),
                 scanOf(AdmissionPath, AdmissionExtraJob)]
    let v = judge(tree, declaredSet(RealJobs), @[], false)
    check not v.ok
    check "tws_job_not_declared:" & AdmissionPath & "#extra-writer" in v.reasons

  test "R2: a fourth job-level write relative to base fails":
    let base = realTree()
    let head = @[scanOf(WriterPath, TopWrite),
                 scanOf(AdmissionPath, AdmissionExtraJob)]
    let v = judge(head, declaredSet(), base, true)
    check not v.ok
    check "tws_job_level_write_added:" & AdmissionPath & "#extra-writer" in v.reasons

  test "R2: the pre-existing real job-level writers pass against base":
    let tree = realTree()
    let v = judge(tree, declaredSet(), tree, true)
    check v.ok
    check v.jobWriters == RealJobs

proc writeSet(root: string, body: string) =
  writeFile(root / "config" / "trusted_writer_set.json", body)

const
  SetHead =
    "{\n" &
    "  \"schemaVersion\": \"axiom.trusted-writer-set.v1\",\n" &
    "  \"trustedWriterWorkflow\": \".github/workflows/certificate-mint.yml\",\n" &
    "  \"trustedAdmissionWorkflowSha\": \"" & AdmissionSha & "\""

suite "trusted_writer_set_gate — loader":
  test "absent trustedWriterJobs and [] produce identical judgment":
    let root = getTempDir() / ("tws_loader_absent_" & $getCurrentProcessId())
    defer: removeDir(root)
    createDir(root / "config")
    writeSet(root, SetHead & "\n}\n")
    let absent = loadDeclaredSet(root)
    writeSet(root, SetHead & ",\n  \"trustedWriterJobs\": []\n}\n")
    let empty = loadDeclaredSet(root)
    check absent.writerJobs.len == 0
    check empty.writerJobs.len == 0
    check absent.writerJobs == empty.writerJobs

    let tree = realTree()
    let va = judge(tree, absent, @[], false)
    let ve = judge(tree, empty, @[], false)
    check va.ok == ve.ok
    check va.reasons == ve.reasons
    check va.notes == ve.notes

  test "loader reads and sorts the declared job set":
    let root = getTempDir() / ("tws_loader_jobs_" & $getCurrentProcessId())
    defer: removeDir(root)
    createDir(root / "config")
    let jobs = "\"" & RealJobs[2] & "\", \"" & RealJobs[0] & "\", \"" &
               RealJobs[1] & "\""
    writeSet(root, SetHead & ",\n  \"trustedWriterJobs\": [" & jobs & "]\n}\n")
    let loaded = loadDeclaredSet(root)
    check loaded.writerJobs == RealJobs

suite "trusted_writer_set_gate — shell fixture":
  test "undeclared job-level writer FAILs in required mode":
    let root = freshFixture("undeclared")
    defer: removeDir(root)
    writeFixture(root, FixtureCert, AdmissionTwoWriteJobs, @[], true)
    let (outp, code) = runShellGate(root, true)
    check code == 1
    check "tws_job_not_declared:" & AdmissionPath & "#mint-prepare" in outp
    check "FAIL" in outp

  test "fully enumerated job-level tree PASSes in required mode":
    let root = freshFixture("enumerated")
    defer: removeDir(root)
    writeFixture(root, FixtureCert, AdmissionTwoWriteJobs, RealJobs, true)
    let (outp, code) = runShellGate(root, true)
    check code == 0
    check "PASS" in outp

  test "a declared job missing from the tree FAILs":
    let root = freshFixture("missing")
    defer: removeDir(root)
    writeFixture(root, FixtureCert, AdmissionOneWriteJob, RealJobs, true)
    let (outp, code) = runShellGate(root, true)
    check code == 1
    check "tws_declared_job_not_observed:" & AdmissionPath & "#mint-publish" in outp

  test "an extra observed job FAILs":
    let root = freshFixture("extra")
    defer: removeDir(root)
    writeFixture(root, FixtureCert, AdmissionExtraJob, RealJobs, true)
    let (outp, code) = runShellGate(root, true)
    check code == 1
    check "tws_job_not_declared:" & AdmissionPath & "#extra-writer" in outp

  test "live safety: absent field without the flag is a note, not a failure":
    let root = freshFixture("live_absent")
    defer: removeDir(root)
    writeFixture(root, FixtureCert, AdmissionTwoWriteJobs, @[], false)
    let (outp, code) = runShellGate(root, false)
    check code == 0
    check "PASS" in outp
    check "NOTE" in outp
    check "tws_job_not_declared:" notin outp

  test "live safety: empty field without the flag is a note, not a failure":
    let root = freshFixture("live_empty")
    defer: removeDir(root)
    writeFixture(root, FixtureCert, AdmissionTwoWriteJobs, @[], true)
    let (outp, code) = runShellGate(root, false)
    check code == 0
    check "PASS" in outp
    check "NOTE" in outp
    check "tws_job_not_declared:" notin outp

  test "a non-empty declaration is the live switch (exact set PASSes)":
    let root = freshFixture("auto_exact")
    defer: removeDir(root)
    writeFixture(root, FixtureCert, AdmissionTwoWriteJobs, RealJobs, true)
    let (outp, code) = runShellGate(root, false)
    check code == 0
    check "PASS" in outp

  test "a non-empty declaration is the live switch (extra job FAILs)":
    let root = freshFixture("auto_extra")
    defer: removeDir(root)
    writeFixture(root, FixtureCert, AdmissionExtraJob, RealJobs, true)
    let (outp, code) = runShellGate(root, false)
    check code == 1
    check "tws_job_not_declared:" & AdmissionPath & "#extra-writer" in outp

# ── Slice 1 (#1185): cache-publisher toolchain-pin atomicity ─────────────────

const
  PinA = "1111111111111111111111111111111111111111"
  PinB = "2222222222222222222222222222222222222222"

func actionBody(tag: string): string =
  "name: setup-axiom-toolchain\n" &
  "description: fixture " & tag & "\n" &
  "runs:\n" &
  "  using: composite\n" &
  "  steps:\n" &
  "    - run: echo " & tag & "\n" &
  "      shell: bash\n"

func publisherSrc(pin, usesRef: string): string =
  "name: cache-publisher\n" &
  "on:\n" &
  "  workflow_run:\n" &
  "    workflows: [ci]\n" &
  "env:\n" &
  "  TOOLCHAIN_PIN: " & pin & "\n" &
  "jobs:\n" &
  "  publish:\n" &
  "    runs-on: ubuntu-latest\n" &
  "    steps:\n" &
  "      - name: setup\n" &
  "        uses: Archright/Axiom/.github/actions/setup-axiom-toolchain@" & usesRef & "\n"

proc freshActionFixture(tag: string): string =
  result = getTempDir() / ("tws_tpin_" & tag & "_" & $getCurrentProcessId())
  if dirExists(result):
    removeDir(result)
  createDir(result / ".github" / "workflows")
  createDir(result / ".github" / "actions" / "setup-axiom-toolchain")
  discard runGit(result, "init -q")
  discard runGit(result, "config user.email tws-tpin@example.invalid")
  discard runGit(result, "config user.name tws-tpin")
  discard runGit(result, "config commit.gpgsign false")

proc writeAction(root, body: string) =
  writeFile(root / ".github" / "actions" / "setup-axiom-toolchain" / "action.yml", body)

proc writePublisher(root, pin, usesRef: string) =
  writeFile(root / PublisherWorkflowRel, publisherSrc(pin, usesRef))

proc commitAll(root, msg: string): string =
  discard runGit(root, "add -A")
  discard runGit(root, "commit -q -m " & msg)
  result = runGit(root, "rev-parse HEAD")

proc judgeTree(root: string; pinCommit = ""): ToolchainPinVerdict =
  let scan = scanToolchainPublisher(readFile(root / PublisherWorkflowRel))
  let commit = if pinCommit.len > 0: pinCommit else: scan.pin
  let facts = resolveToolchainPinFacts(root, scan.pin, commit, "HEAD")
  judgeToolchainPinAtomicity(scan, facts)

proc seedActionRepo(root: string): string =
  ## c1 carries body v1 + a placeholder pin (a commit cannot pin its own sha);
  ## c2 is the steady state that pins c1. Returns c1.
  writeAction(root, actionBody("v1"))
  writePublisher(root, PinA, PinA)
  discard commitAll(root, "v1")
  result = runGit(root, "rev-parse HEAD")
  writePublisher(root, result, result)
  discard commitAll(root, "pin-v1")

suite "trusted_writer_set_gate — toolchain pin scan":
  test "scan: parses the actual pin and uses ref, ignoring comments":
    let src = "env:\n" &
              "  # TOOLCHAIN_PIN: " & PinA & "\n" &
              "  TOOLCHAIN_PIN: " & PinB & " # actual\n" &
              "jobs:\n" &
              "  j:\n" &
              "    steps:\n" &
              "      # - uses: o/setup-axiom-toolchain@" & PinA & "\n" &
              "      - name: x\n" &
              "        uses: o/setup-axiom-toolchain@" & PinB & "\n"
    let s = scanToolchainPublisher(src)
    check s.errors.len == 0
    check s.pin == PinB
    check s.usesRefs == @[PinB]

  test "scan: missing, ambiguous, and malformed pins fail closed":
    check "toolchain_pin_missing" in scanToolchainPublisher("jobs:\n  j:\n").errors
    let amb = scanToolchainPublisher(
      "env:\n  TOOLCHAIN_PIN: " & PinA & "\n  TOOLCHAIN_PIN: " & PinB & "\n" &
      "steps:\n  - name: x\n    uses: o/setup-axiom-toolchain@" & PinA & "\n")
    check amb.errors.anyIt(it.startsWith("toolchain_pin_ambiguous"))
    let bad = scanToolchainPublisher(
      "env:\n  TOOLCHAIN_PIN: main\nsteps:\n  - name: x\n" &
      "    uses: o/setup-axiom-toolchain@main\n")
    check bad.errors.anyIt(it.startsWith("toolchain_pin_not_40_hex"))

  test "scan: uses refs must be 40-hex and equal the pin":
    let drift = scanToolchainPublisher(
      "env:\n  TOOLCHAIN_PIN: " & PinA & "\nsteps:\n  - name: x\n" &
      "    uses: o/setup-axiom-toolchain@" & PinB & "\n")
    check drift.errors.anyIt(it.startsWith("toolchain_uses_ref_drift"))
    let missing = scanToolchainPublisher("env:\n  TOOLCHAIN_PIN: " & PinA & "\njobs:\n  j:\n")
    check "toolchain_uses_ref_missing" in missing.errors
    let nonhex = scanToolchainPublisher(
      "env:\n  TOOLCHAIN_PIN: " & PinA & "\nsteps:\n  - name: x\n" &
      "    uses: o/setup-axiom-toolchain@main\n")
    check nonhex.errors.anyIt(it.startsWith("toolchain_uses_ref_not_40_hex"))

  test "scan: inline list-item uses is read, not silently skipped":
    let s = scanToolchainPublisher(
      "env:\n  TOOLCHAIN_PIN: " & PinA & "\nsteps:\n" &
      "  - uses: o/setup-axiom-toolchain@" & PinA & "\n")
    check s.errors.len == 0
    check s.usesRefs == @[PinA]

suite "trusted_writer_set_gate — toolchain pin atomicity":
  test "steady state: an older pin with the same action body passes":
    let root = freshActionFixture("steady")
    defer: removeDir(root)
    let c1 = seedActionRepo(root)
    let v = judgeTree(root)
    check v.ok
    check v.pin == c1
    check v.pinTree == v.headTree
    check v.pinAction == v.headAction

  test "stale pin: a changed action body fails with tree and yml drift":
    let root = freshActionFixture("stale")
    defer: removeDir(root)
    discard seedActionRepo(root)
    writeAction(root, actionBody("v2"))
    discard commitAll(root, "body-v2")
    let v = judgeTree(root)
    check not v.ok
    check v.reasons.anyIt(it.startsWith("toolchain_action_tree_drift"))
    check v.reasons.anyIt(it.startsWith("toolchain_action_yml_drift"))

  test "rotation: pinning the commit that carries the body passes":
    let root = freshActionFixture("rotate_ok")
    defer: removeDir(root)
    discard seedActionRepo(root)
    writeAction(root, actionBody("v2"))
    let bodyCommit = commitAll(root, "body-v2")
    writePublisher(root, bodyCommit, bodyCommit)
    discard commitAll(root, "pin-v2")
    let v = judgeTree(root)
    check v.ok
    check v.pin == bodyCommit
    check v.pinTree == v.headTree

  test "rotation: pinning a pre-change commit still fails":
    let root = freshActionFixture("rotate_stale")
    defer: removeDir(root)
    let c1 = seedActionRepo(root)
    writeAction(root, actionBody("v2"))
    discard commitAll(root, "body-v2")
    let v = judgeTree(root, c1)
    check not v.ok
    check v.reasons.anyIt(it.startsWith("toolchain_action_yml_drift"))

  test "pin commit missing or mismatched fails closed":
    let root = freshActionFixture("missing")
    defer: removeDir(root)
    writeAction(root, actionBody("v1"))
    writePublisher(root, PinA, PinA)
    discard commitAll(root, "v1")
    let missing = resolveToolchainPinFacts(root, PinB, PinB, "HEAD")
    check missing.errors.anyIt(it.startsWith("toolchain_pin_commit_unreadable"))
    let mismatch = resolveToolchainPinFacts(root, PinA, PinB, "HEAD")
    check mismatch.errors.anyIt(it.startsWith("toolchain_pin_commit_mismatch"))

  test "merge_group: a stale pin fails after main advances the action body":
    let root = freshActionFixture("mq_stale")
    defer: removeDir(root)
    discard seedActionRepo(root)
    let baseBranch = runGit(root, "rev-parse --abbrev-ref HEAD")
    discard runGit(root, "checkout -q -b feature")
    writeAction(root, actionBody("v2"))
    discard commitAll(root, "feature-body")
    discard runGit(root, "checkout -q " & baseBranch)
    writeFile(root / "docs.txt", "advance\n")
    discard commitAll(root, "advance")
    discard runGit(root, "checkout -q feature")
    discard runGit(root, "merge -q --no-ff -m mq " & baseBranch)
    let v = judgeTree(root)
    check not v.ok
    check v.reasons.anyIt(it.startsWith("toolchain_action_yml_drift"))

  test "merge_group: a rotation commit on the PR branch passes the merged tree":
    let root = freshActionFixture("mq_rotate")
    defer: removeDir(root)
    discard seedActionRepo(root)
    let baseBranch = runGit(root, "rev-parse --abbrev-ref HEAD")
    discard runGit(root, "checkout -q -b feature")
    writeAction(root, actionBody("v2"))
    let bodyCommit = commitAll(root, "feature-body")
    writePublisher(root, bodyCommit, bodyCommit)
    discard commitAll(root, "feature-pin")
    discard runGit(root, "checkout -q " & baseBranch)
    writeFile(root / "docs.txt", "advance\n")
    discard commitAll(root, "advance")
    discard runGit(root, "checkout -q feature")
    discard runGit(root, "merge -q --no-ff -m mq " & baseBranch)
    let v = judgeTree(root)
    check v.ok
    check v.pin == bodyCommit
    check v.pinTree == v.headTree