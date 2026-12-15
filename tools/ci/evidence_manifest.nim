import core/trusted/layer_declaration
axiomLayer "tools"
{.push raises: [CatchableError].}

## Seal and verify one Productization Contract v1 launch-evidence manifest.
##
## The product owns the verdicts; this tool binds MEASURED evidence for the
## frozen P1-P6 predicate set (docs/spec/productization_contract_freeze_v1.md
## section 2) into one deterministic manifest, and re-derives that projection on
## demand. It adds no predicate: a predicate whose evidence was not produced in
## the run is recorded as UNMEASURED with a basis, never as PASS.
##
## seal   - derive the manifest from this checkout's completed canonical run and
##          write logs/evidence_manifest.json + logs/evidence_manifest.sha256.
## verify - re-derive the projection from the current inputs and byte-compare it
##          against the sealed manifest. A missing seal, a changed input, or a
##          non-GO verdict is a hard failure (fail-closed); this tool never
##          re-proves and never re-seals on the verify path.

import std/[json, os, osproc, streams, strutils, tempfiles]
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
  Lock = "data/verification_scope.lock"
  Receipt = "logs/verify_contract_e2e_complete.sha256"
  Manifest = "logs/run-manifest.json"
  ManifestSha = "logs/run-manifest.sha256"
  EnvFile = "src/generated/build_env.nim"
  Module = "src/core/orchestrator/orchestrator_api.nim"
  Symbol = "normalizeMaxWorkers"
  Node = Module & "::" & Symbol
  Seal = "logs/evidence_manifest.json"
  SealSha = "logs/evidence_manifest.sha256"
  Repro = "logs/evidence_reproduction.json"
  Projection = "tools/ci/evidence_manifest.jq"
  JournalDir = "data/trusted/journal"
  ## The G7 producer's fixed receipt inventory, in its exact order. Kept here so
  ## the manifest refuses to seal over a receipt that does not describe the
  ## artifacts actually present (tools/ci/verify_g7_evidence.nim:34).
  ReceiptInputs = @[Ax, Report, State, ReportExit, CertPath, BinaryAtProve, CertAtReplay, Kernel,
    Failure, FailureState, Lock]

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

proc runExit(program: string; args: openArray[string]): tuple[output: string, code: int] {.
    axiomEffect: IOEffect.} =
  ## Capture both streams and the exit code; used for probes whose non-zero exit
  ## is an observation, not a tool error.
  let p = startProcess(program, args = args, options = {poUsePath, poStdErrToStdOut})
  defer: p.close()
  result.output = p.outputStream.readAll()
  result.code = p.waitForExit()

proc requireFile(path: string) {.axiomEffect: IOEffect.} =
  require(fileExists(path) and getFileSize(path) > 0, "missing or empty input: " & path)

proc sha(path: string): string {.axiomEffect: IOEffect.} = sha256Hex(readFile(path))

proc checkout(): tuple[head, tree: string] {.axiomEffect: IOEffect.} =
  require(fileExists(".axiom_root"), "run from the producing checkout root")
  result = (run("git", ["rev-parse", "--verify", "HEAD"]), run("git", ["rev-parse", "--verify", "HEAD^{tree}"]))
  require(result.head.isOid(40) and result.tree.isOid(40), "unmeasured Git subject")

proc verifyBinaryIdentity(): tuple[sourceHash, engine: string] {.axiomEffect: IOEffect.} =
  requireFile(EnvFile)
  let env = readFile(EnvFile)
  let sourceHash = extractBuildEnvField(env, "BuildSourceHash")
  let engine = extractBuildEnvField(env, "VerifierBuildId")
  require(sourceHash.len > 0 and sourceHash == extractBuildEnvField(env, "VerifierBuildSourceHash"),
    "unmeasured or mismatched verifier build identity")
  require(engine.isOid(64), "unmeasured verifier engine build id")
  result = (sourceHash, engine)

proc sealedCertificate(): string {.axiomEffect: IOEffect.} =
  requireFile(CertPath)
  let cert = readFile(CertPath).strip()
  let ir = cert.splitFile().name
  require(ir.isOid(64) and cert == "data/trusted/certificates/" & ir & ".json",
    "certificate path does not name a produced vault certificate")
  requireFile(cert)
  cert

proc journalFor(trustCommitId: string): string {.axiomEffect: IOEffect.} =
  require(trustCommitId.isOid(64), "certificate carries no TrustCommit id")
  result = JournalDir / (trustCommitId & ".json")
  requireFile(result)

proc requireSealedInventory(cert: string) {.axiomEffect: IOEffect.} =
  ## The G7 producer's receipt is a fixed inventory of the artifacts it vouched
  ## for. Recompute it here so the manifest can never bind artifacts the producer
  ## never sealed (tools/ci/verify_g7_evidence.nim:102 does the same on consume).
  var expected = ""
  for path in ReceiptInputs & @[cert, Manifest, ManifestSha]:
    requireFile(path)
    expected.add(sha(path) & "  " & path & "\n")
  require(expected == readFile(Receipt),
    "G7 completion receipt does not describe the artifacts present; the evidence is not the sealed G7 run")

proc measuredProvenance(sourceHash: string): bool {.axiomEffect: IOEffect.} =
  let probe = runExit(Ax, [ProvenanceSelfCheckFlag])
  probe.code == 0 and probe.output.strip().endsWith("live src tree (" & sourceHash & ")")

proc measuredKernel(): bool {.axiomEffect: IOEffect.} =
  requireFile(Kernel)
  readFile(Kernel).contains("Verify: PASS")

proc measuredVerify(cert: string): tuple[exit, verified: int] {.axiomEffect: IOEffect.} =
  let verify = runExit(Ax, ["verify", cert])
  result = (verify.code, if verify.output.contains("VERIFIED"): 1 else: 0)

proc project(cert: string; subject: tuple[head, tree: string];
             sourceHash, engine: string): string {.axiomEffect: IOEffect.} =
  ## Derive the manifest projection. The single caller-supplied repro observation
  ## is optional; when it is absent the projection reports P4 as UNMEASURED
  ## instead of inferring a verdict. Every non-document predicate input is
  ## measured here; none is assumed.
  let certJson = parseFile(cert)
  require(certJson.kind == JObject, "certificate is not a JSON object")
  let trustCommitId = certJson{"trustCommitId"}.getStr("")
  let journal = journalFor(trustCommitId)
  let canon = run(Ax, ["report", "--canonical-digest", "--state-file", State])
  require(canon.isOid(64), "canonical report digest unavailable")
  let verify = measuredVerify(cert)
  let reproPresent = fileExists(Repro)
  result = run("jq", ["-ner", "--slurpfile", "rep", Report, "--slurpfile", "st", State,
    "--slurpfile", "cert", cert, "--slurpfile", "failure", Failure, "--slurpfile", "r5", FailureState,
    "--slurpfile", "runManifest", Manifest, "--slurpfile", "journal", journal,
    "--arg", "head", subject.head, "--arg", "tree", subject.tree,
    "--arg", "node", Node, "--arg", "engine", engine, "--arg", "sourceHash", sourceHash,
    "--arg", "envSourceHash", extractBuildEnvField(readFile(EnvFile), "VerifierBuildSourceHash"),
    "--arg", "canon", canon, "--arg", "certSha", sha(cert), "--arg", "binSha", sha(Ax),
    "--arg", "certPath", cert, "--arg", "r5Sha", sha(FailureState), "--arg", "r5Path", FailureState,
    "--arg", "g7ReceiptSha", sha(Receipt), "--arg", "rmSha", sha(Manifest),
    "--argjson", "verifyExit", $verify.exit, "--argjson", "verifyVerified", $(verify.verified == 1),
    "--argjson", "provenanceOk", $(measuredProvenance(sourceHash)),
    "--argjson", "kernelPass", $(measuredKernel()),
    "--argjson", "reproPresent", $(if reproPresent: "true" else: "false"),
    "--arg", "reproRaw", (if reproPresent: readFile(Repro) else: ""),
    "-f", Projection])
  let parsed = parseJson(result)
  require(parsed.kind == JObject and parsed{"schemaVersion"}.getStr("") == "axiom.evidence-manifest.v1",
    "projection did not produce an axiom.evidence-manifest.v1 document")

proc publishSeal(content: string) {.axiomEffect: IOEffect.} =
  let (file, path) = createTempFile(".evidence-manifest-", ".tmp", "logs")
  defer:
    if fileExists(path): removeFile(path)
  try: file.write(content & "\n")
  finally: close(file)
  safeMoveFile(path, Seal)
  writeFile(SealSha, sha256Hex(content & "\n") & "\n")

proc seal() {.axiomEffect: IOEffect.} =
  requireFile(Report)
  requireFile(State)
  requireFile(Failure)
  requireFile(FailureState)
  requireFile(Manifest)
  requireFile(ManifestSha)
  require(fileExists(Receipt) and getFileSize(Receipt) > 0,
    "missing G7 completion receipt (" & Receipt & "); run verify-contract-release-e2e-full first")
  require(sha(Manifest) & "\n" == readFile(ManifestSha), "run-manifest digest mismatch")
  let subject = checkout()
  require(run("git", ["status", "--porcelain", "--untracked-files=no"]).len == 0, "tracked worktree is dirty")
  let cert = sealedCertificate()
  requireSealedInventory(cert)
  let (sourceHash, engine) = verifyBinaryIdentity()
  let body = project(cert, subject, sourceHash, engine)
  require(checkout() == subject, "checkout changed during evidence derivation")
  publishSeal(body)
  let verdict = parseJson(body){"launchVerdict"}.getStr("")
  echo "evidence manifest sealed: ", Seal, " launchVerdict=", verdict
  echo body

proc verify() {.axiomEffect: IOEffect.} =
  requireFile(Seal)
  requireFile(SealSha)
  require(sha(Seal) & "\n" == readFile(SealSha), "sealed evidence manifest digest mismatch")
  let sealed = readFile(Seal)
  let sealedJson = parseJson(sealed)
  require(sealedJson{"schemaVersion"}.getStr("") == "axiom.evidence-manifest.v1",
    "sealed document is not an axiom.evidence-manifest.v1 manifest")
  let bound = sealedJson{"bindings"}
  require(bound.kind == JObject, "sealed manifest carries no bindings")
  requireFile(Receipt)
  requireFile(Manifest)
  require(bound{"g7ReceiptSha256"}.getStr("") == sha(Receipt),
    "G7 completion receipt changed since the manifest was sealed")
  require(bound{"runManifestSha256"}.getStr("") == sha(Manifest),
    "run manifest changed since the evidence manifest was sealed")
  let cert = sealedCertificate()
  require(bound{"certificateSha256"}.getStr("") == sha(cert),
    "certificate changed since the evidence manifest was sealed")
  require(bound{"binarySha256"}.getStr("") == sha(Ax),
    "bin/ax changed since the evidence manifest was sealed")
  let subject = checkout()
  require(sealedJson{"subject"} == %*{"schemaVersion": "axiom.run-subject.v1",
    "commit": subject.head, "tree": subject.tree},
    "sealed evidence subject does not match the current checkout")
  let (sourceHash, engine) = verifyBinaryIdentity()
  let current = project(cert, subject, sourceHash, engine)
  require(current == sealed.strip(leading = false, chars = {'\n'}),
    "evidence manifest does not match the current inputs")
  let verdict = parseJson(current){"launchVerdict"}.getStr("")
  require(verdict == "GO", "launch verdict is " & verdict & " — release evidence is not satisfied")
  echo "evidence manifest OK: ", subject.head, " ", subject.tree, " launchVerdict=", verdict

when isMainModule:
  try:
    let args = commandLineParams()
    require(args.len == 1 and args[0] in ["seal", "verify"], "expected seal or verify")
    if args[0] == "seal": seal() else: verify()
  except CatchableError as e:
    stderr.writeLine("evidence manifest FAIL: " & e.msg)
    quit(1)

{.pop.}
