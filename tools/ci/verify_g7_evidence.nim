import core/trusted/layer_declaration
axiomLayer "tools"
{.push raises: [CatchableError].}

## Bind one completed G7 run in the same checkout. The product owns the
## verdict, run_manifest.jq owns the projection, and G7-full owns completion.
## The receipt checks the local handoff; it is not a signature or admission.

import std/[os, osproc, streams, strutils, tempfiles]
import core/axiom_pragmas
import core/crypto/hash_kernel
from core/trusted/stdlib_shield import safeMoveFile
import core/utils/build_provenance

const
  Ax = "bin/ax"
  Report = "logs/verify_contract_e2e_report.json"
  State = "logs/ax_proof_state.json"
  ReportExit = "logs/verify_contract_e2e_report_exit.txt"
  CertPath = "logs/verify_contract_e2e_cert_path.txt"
  BinaryAtProve = "logs/verify_contract_e2e_binary.sha256"
  CertAtReplay = "logs/verify_contract_e2e_cert.sha256"
  Kernel = "logs/verify_contract_e2e_kernel.out"
  Failure = "logs/verify_contract_e2e_failure_observation.json"
  FailureState = "build/tmp/r5_failure/logs/ax_proof_state.json"
  EnvFile = "src/generated/build_env.nim"
  Lock = "data/verification_scope.lock"
  Manifest = "logs/run-manifest.json"
  ManifestSha = "logs/run-manifest.sha256"
  Receipt = "logs/verify_contract_e2e_complete.sha256"
  Module = "src/core/orchestrator/orchestrator_api.nim"
  Symbol = "normalizeMaxWorkers"
  Node = Module & "::" & Symbol
  Inputs = [Ax, Report, State, ReportExit, CertPath, BinaryAtProve, CertAtReplay, Kernel, Failure, FailureState, Lock]

const EvidenceChecks = """
def require($condition; $message): if $condition then . else error($message) end;
def pass: .runOutcome | .verdict == "PASS" and .gateVerdict == "PASS";
def fresh($node):
  [.runAccounting.units[] | select(.unitId == $node)]
    | length == 1 and .[0].verificationOutcome == "SATISFIED" and .[0].satisfactionSource == "FRESH";
def summary: .summary | [.verified, .symbolCount, .verifiedRatio, .verificationSuccessRate, .totalSourceFunctions, .failedCount];
($rep[0]) as $report | ($st[0]) as $state | ($cert[0]) as $certificate |
($failure[0]) as $negative | ($r5[0]) as $negativeState |
{schemaVersion:"axiom.run-subject.v1",commit:$head,tree:$tree} as $subject |
require(([$rep,$st,$cert,$failure,$r5] | all(length == 1)); "expected one JSON document per artifact") |
require($state.runSubject == $subject and $report.runSubject == $subject and
  $report.subjectStatus.matchesCurrent == true and $report.subjectStatus.current == $subject;
  "report/state subject does not match current commit and tree") |
require($report.schemaVersion == "axiom.report.v1" and $state.schemaVersion == "axiom.report.v1" and
  ($report | pass) and ($state | pass) and $report.freshness.fresh == true and $state.freshness.fresh == true and
  ($report.nodeReports | type == "array" and map(.nodeId) == [$node]) and
  ($state | fresh($node)) and ($report | fresh($node)); "expected canonical PASS for the fresh target run") |
require(($report | summary) == ($state | summary) and ($report | summary | all(type == "number")) and
  $report.summary.verified > 0 and $report.summary.failedCount == 0 and ($report.summary.timeoutCount // 0) == 0;
  "report/state summary contradicts producer verdict") |
require($report.executionIdentity == $state.executionIdentity and $state.executionIdentity.verifierBuildId == $engine and
  ($state.executionIdentity.executionBundleFingerprint | type == "string" and test("^[0-9a-f]{64}$")) and
  $certificate.executionBundleFingerprint == $state.executionIdentity.executionBundleFingerprint and
  $certificate.modulePath == $module and $certificate.functionName == $symbol;
  "certificate or verifier identity does not match produced state") |
($state.unitEvidenceRefs | to_entries | map(select(.key == $node or (.key | endswith("/" + $node))))) as $refs |
require(($refs | length == 1) and
  ([$certificate.propositionHash,$certificate.obligationId,$certificate.leanSourceHash,$certificate.kaaDigest] |
    all(type == "string" and test("^[0-9a-f]{64}$"))) and
  $refs[0].value.canonicalEvidence.propositionHash == $certificate.propositionHash and
  $refs[0].value.canonicalEvidence.obligationId == $certificate.obligationId and
  $refs[0].value.canonicalEvidence.leanSourceHash == $certificate.leanSourceHash and
  $refs[0].value.canonicalEvidence.kaaDigest == $certificate.kaaDigest;
  "certificate does not match the target proof in the produced state") |
require($negative.schemaVersion == "axiom.verify-contract-failure-observation.v1" and
  $negative.makeTarget == "verify-contract-release-e2e-full" and $negative.target == $symbol and
  $negative.scope == "full" and $negative.fresh == true and $negative.proveExit == 1 and $negative.reportExit == 1 and
  $negative.stateFile == $r5Path and $negative.stateSha256 == $r5Sha and
  $negative.observedVerdict != "PASS" and $negative.observedVerdict == $negativeState.runOutcome.verdict and
  $negative.gateVerdict == $negativeState.runOutcome.gateVerdict and $negativeState.runSubject == $subject;
  "missing or inconsistent R5 negative control") |
"INFO: G7 pass (tier=" + $report.nodeReports[0].assuranceTier +
  " status=" + $report.nodeReports[0].status + " cert=" + $certPath + ")"
"""

func isOid(value: string; size: int): bool {.raises: [].} =
  value.len == size and value.allCharsInSet({'0'..'9', 'a'..'f'})

template require(condition: bool; message: string) =
  if not condition:
    raise newException(IOError, message)

proc run(program: string; args: openArray[string]): string {.axiomEffect: IOEffect.} =
  let p = startProcess(program, args = args, options = {poUsePath, poStdErrToStdOut})
  defer: p.close()
  result = p.outputStream.readAll()
  let code = p.waitForExit()
  require(code == 0, program & " exited " & $code & ": " & result.strip())
  result = result.strip(leading = false, chars = {'\n'})

proc requireFile(path: string) {.axiomEffect: IOEffect.} =
  require(fileExists(path) and getFileSize(path) > 0, "missing or empty input: " & path)

proc sha(path: string): string {.axiomEffect: IOEffect.} = sha256Hex(readFile(path))

proc inventory(cert: string): string {.axiomEffect: IOEffect.} =
  ## Fixed inventory; do not follow paths supplied by the receipt.
  for path in @Inputs & @[cert, Manifest, ManifestSha]:
    result.add(sha(path) & "  " & path & "\n")

proc checkout(): tuple[head, tree: string] {.axiomEffect: IOEffect.} =
  require(fileExists(".axiom_root"), "run from the producing checkout root")
  result = (run("git", ["rev-parse", "--verify", "HEAD"]), run("git", ["rev-parse", "--verify", "HEAD^{tree}"]))
  require(result.head.isOid(40) and result.tree.isOid(40), "unmeasured Git subject")
  require(run("git", ["status", "--porcelain", "--untracked-files=no"]).len == 0, "tracked worktree is dirty")

proc publishReceipt(content: string) {.axiomEffect: IOEffect.} =
  # The rename is within the receipt's directory, after all other outputs.
  let (file, path) = createTempFile(".g7-receipt-", ".tmp", "logs")
  defer:
    if fileExists(path): removeFile(path)
  try: file.write(content)
  finally: close(file)
  safeMoveFile(path, Receipt)

proc verifyG7(seal: bool) {.axiomEffect: IOEffect.} =
  if not seal:
    require(fileExists(Receipt) and getFileSize(Receipt) > 0,
      "missing completion receipt (" & Receipt & "); run verify-contract-release-e2e-full first")
  for path in Inputs: requireFile(path)
  requireFile(EnvFile)
  require(readFile(ReportExit) == "0\n", "producer report exit is not zero")
  let cert = readFile(CertPath).strip()
  let ir = cert.splitFile().name
  require(ir.isOid(64) and cert == "data/trusted/certificates/" & ir & ".json",
    "certificate path does not name a produced vault certificate")
  requireFile(cert)
  let subject = checkout()
  let binSha = sha(Ax)
  let certSha = sha(cert)
  require(binSha & "\n" == readFile(BinaryAtProve), "bin/ax does not match the producer executable")
  require(certSha & "\n" == readFile(CertAtReplay), "certificate bytes changed after replay")

  var original = ""
  if not seal:
    requireFile(Manifest)
    requireFile(ManifestSha)
    require(sha(Manifest) & "\n" == readFile(ManifestSha), "run-manifest digest mismatch")
    original = inventory(cert)
    require(original == readFile(Receipt), "producer artifact digest mismatch")

  let env = readFile(EnvFile)
  let sourceHash = extractBuildEnvField(env, "BuildSourceHash")
  let engine = extractBuildEnvField(env, "VerifierBuildId")
  let provenance = run(Ax, [ProvenanceSelfCheckFlag])
  require(sourceHash.len > 0 and sourceHash == extractBuildEnvField(env, "VerifierBuildSourceHash") and
    engine.isOid(64) and provenance.endsWith("live src tree (" & sourceHash & ")"),
    "unmeasured or mismatched verifier build identity")

  let verdict = run("jq", ["-ner", "--slurpfile", "rep", Report, "--slurpfile", "st", State,
    "--slurpfile", "cert", cert, "--slurpfile", "failure", Failure, "--slurpfile", "r5", FailureState,
    "--arg", "head", subject.head, "--arg", "tree", subject.tree, "--arg", "module", Module,
    "--arg", "symbol", Symbol, "--arg", "node", Node, "--arg", "engine", engine,
    "--arg", "r5Sha", sha(FailureState), "--arg", "r5Path", FailureState, "--arg", "certPath", cert,
    EvidenceChecks])
  let canon = run(Ax, ["report", "--canonical-digest", "--state-file", State])
  require(canon.isOid(64), "canonical report digest unavailable")
  let scopeHash = run(Ax, ["scope", "hash"])
  require(scopeHash.isOid(64), "scope digest unavailable")
  let projection = run("jq", ["-n", "-S", "-c", "-j", "--slurpfile", "cert", cert,
    "--slurpfile", "st", State, "--slurpfile", "rep", Report, "--arg", "certPath", cert,
    "--arg", "scopeHash", scopeHash, "--arg", "gitHead", subject.head,
    "--arg", "binSha", binSha, "--arg", "engineBuild", engine, "--arg", "buildSourceHash", sourceHash,
    "--arg", "lockSha", sha(Lock), "--arg", "canon", canon, "--arg", "certSha", certSha, "--arg", "node", Node,
    "--argjson", "proveExit", "0", "--argjson", "kernelExit", "0", "--argjson", "reportExit", "0",
    "--arg", "kernelOut", readFile(Kernel).strip(leading = false, chars = {'\n'}), "-f", "tools/ci/run_manifest.jq"])
  require(checkout() == subject, "checkout changed during evidence validation")

  if seal:
    writeFile(Manifest, projection)
    writeFile(ManifestSha, sha256Hex(projection) & "\n")
    let completed = inventory(cert)
    require(sha(Ax) == binSha and sha(cert) == certSha, "executable or certificate changed during evidence publication")
    publishReceipt(completed)
    echo verdict
    echo "G7 evidence sealed: ", Receipt
  else:
    require(projection == readFile(Manifest), "run manifest does not match current inputs")
    require(inventory(cert) == original and readFile(Receipt) == original,
      "producer artifacts changed during consumption")
    echo "G7 evidence OK: ", subject.head, " ", subject.tree, "; bin/ax ", binSha

when isMainModule:
  try:
    let args = commandLineParams()
    require(args.len == 1 and args[0] in ["seal", "consume"], "expected seal or consume")
    verifyG7(args[0] == "seal")
  except CatchableError as e:
    stderr.writeLine("G7 evidence FAIL: " & e.msg)
    quit(1)

{.pop.}
