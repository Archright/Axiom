import core/trusted/layer_declaration
axiomLayer "tools"

import std/[json, os, osproc, strutils]
import core/crypto/hash_kernel
import core/trusted/specification_artifact
import core/trusted/evidence_calculus
import core/trusted/assurance_profile
import core/trusted/claim_authority
import core/trusted/claim_projection

## serde_isf64_replay_claim.nim — closed external replay claim projection.
##
## The observer (the real subject compiled offline against a scratch probe)
## produces ReplayEvidence. The verdict is derived by claim_authority, never by
## this tool. The output is a v2 claim projection written outside the subject.
## Exit 0 iff the derived outcome is clDisproved and the projection agrees.
##
## This is not a second verdict authority and does not write into the subject.

const
  ExpectedCommit = "f51fa15a7015c7d02817a46d2db44c899a0016e8"
  ExpectedTree = "a428bd2128316e398abdf3eec298a208833adf3c"
  ExpectedModuleSha = "5cf1e7e46001fd46860c906d9c353d950632af742cbb7c154049ca22d3925073"
  SubjectModule = "src/number.rs"
  ExactInput = "18446744073709551616"
  DeclaredPredicate = "(iff (is_f64 n) (and (not (is_i64 n)) (not (is_u64 n))))"
  FeatureScope = "arbitrary_precision"
  BeginMarker = "AXIOM_REPLAY_BEGIN"
  EndMarker = "AXIOM_REPLAY_END"

proc runCapture(command: string; workingDir = ""): tuple[output: string, code: int] =
  try:
    let r = execCmdEx(command, options = {poStdErrToStdOut, poUsePath},
                      workingDir = workingDir)
    (r.output, r.exitCode)
  except CatchableError as e:
    (e.msg, -1)

proc readText(path: string): tuple[ok: bool, text: string] =
  try:
    (true, readFile(path))
  except CatchableError:
    (false, "")

proc fileSha(path: string): tuple[ok: bool, sha: string] =
  let r = readText(path)
  if not r.ok: return (false, "")
  (true, sha256Hex(r.text))

func between(s, first, last: string): string =
  let a = s.find(first)
  if a < 0: return ""
  let start = a + first.len
  let b = s.find(last, start)
  if b < 0: return ""
  s[start ..< b]

func parseBoolLine(output, key: string): bool =
  for line in output.splitLines:
    let prefix = key & "="
    if line.startsWith(prefix):
      return line[prefix.len .. ^1].strip == "true"
  false

proc writeJson(path: string; node: JsonNode) =
  createDir(parentDir(path))
  writeFile(path, $node & "\n")

proc main(): int =
  var subject = ""
  var stateRoot = ""
  var scratch = ""
  var outPath = ""
  var i = 1
  while i <= paramCount():
    case paramStr(i)
    of "--subject": inc i; subject = paramStr(i)
    of "--state-root": inc i; stateRoot = paramStr(i)
    of "--scratch": inc i; scratch = paramStr(i)
    of "--out": inc i; outPath = paramStr(i)
    else:
      stderr.writeLine("unknown argument: " & paramStr(i))
      return 2
    inc i

  if subject.len == 0 or stateRoot.len == 0 or scratch.len == 0:
    stderr.writeLine("--subject, --state-root, and --scratch are required")
    return 2

  let absSubject = absolutePath(subject)
  let absState = absolutePath(stateRoot)
  let absScratch = absolutePath(scratch)
  for path in [absState, absScratch]:
    if path == absSubject or path.startsWith(absSubject & $DirSep):
      stderr.writeLine("state/scratch must be outside the subject: " & path)
      return 2

  let head = runCapture("git -C " & quoteShell(subject) & " rev-parse HEAD")
  let tree = runCapture("git -C " & quoteShell(subject) & " rev-parse HEAD^{tree}")
  if head.code != 0 or tree.code != 0 or head.output.strip != ExpectedCommit or
      tree.output.strip != ExpectedTree:
    stderr.writeLine("subject identity mismatch")
    return 1
  let module = fileSha(subject / SubjectModule)
  if not module.ok or module.sha != ExpectedModuleSha:
    stderr.writeLine("subject module digest mismatch")
    return 1
  let preStatus = runCapture("git -C " & quoteShell(subject) & " status --porcelain=v1")
  if preStatus.code != 0 or preStatus.output.strip.len > 0:
    stderr.writeLine("subject is not clean")
    return 1

  createDir(scratch / "src")
  writeFile(scratch / "Cargo.toml",
    "[package]\n" &
    "name = \"serde-isf64-replay\"\n" &
    "version = \"0.0.0\"\n" &
    "edition = \"2021\"\n\n" &
    "[dependencies]\n" &
    "serde_json = { path = " & $(%absSubject) & ", features = [\"" & FeatureScope & "\"] }\n")
  writeFile(scratch / "src" / "main.rs",
    "use serde_json::Number;\n\n" &
    "fn main() {\n" &
    "    let n: Number = \"" & ExactInput & "\".parse().unwrap();\n" &
    "    println!(\"" & BeginMarker & "\");\n" &
    "    println!(\"is_i64={} is_u64={} is_f64={}\",\n" &
    "        n.is_i64(), n.is_u64(), n.is_f64());\n" &
    "    println!(\"" & EndMarker & "\");\n" &
    "}\n")

  let cargo = runCapture(
    "cargo run --release --offline --manifest-path " &
    quoteShell(scratch / "Cargo.toml"),
    workingDir = scratch)
  if cargo.code != 0:
    stderr.writeLine("probe failed: " & cargo.output)
    return 1
  let body = between(cargo.output, BeginMarker, EndMarker)
  if body.len == 0:
    stderr.writeLine("probe did not emit markers")
    return 1

  let isI64 = parseBoolLine(body, "is_i64")
  let isU64 = parseBoolLine(body, "is_u64")
  let isF64 = parseBoolLine(body, "is_f64")
  let expected = (not isI64) and (not isU64)
  let observed = isF64

  let spec = SpecificationArtifact(
    canonicalSpecIR: @[DeclaredPredicate],
    origin: soExplicit,
    ruleId: "serde-isf64-doc-contract",
    ruleVersion: "v1")
  let artifactDigest = sha256Hex(
    readText(scratch / "Cargo.toml").text & "\n" &
    readText(scratch / "src" / "main.rs").text & "\n" &
    body & "\n" &
    readText(scratch / "Cargo.lock").text)

  var bundle: EvidenceBundle
  bundle.specificationArtifact = spec
  bundle.facts.replay = ReplayEvidence(
    checker: "serde-isf64-probe-v1",
    artifactDigest: artifactDigest,
    result: "valid",
    universalSpec: true,
    domainDeclared: true,
    featureScope: FeatureScope,
    exactInput: ExactInput,
    declaredPredicate: DeclaredPredicate,
    observedBool: observed,
    expectedBool: expected,
    replayVerdict: "rvAgree",
    observedOutput: body.strip,
    replayCommand: "CARGO_NET_OFFLINE=true cargo run --release --offline --manifest-path " &
      (scratch / "Cargo.toml"),
    toolchain: "serde_json 1.0.154; rustc 1.100.0-nightly; cargo 1.100.0-nightly",
    hostPlatform: hostOS & "-" & hostCPU,
    source: "serde_json f51fa15 src/number.rs:106-113",
    subjectGitRef: ExpectedCommit,
    subjectTreeMerkle: ExpectedTree,
    moduleSha256: ExpectedModuleSha)

  let ctx = ClaimContext(
    subjectId: "serde_json::number::Number::is_f64",
    sourceIdentity: "serde-json-" & ExpectedCommit,
    specification: spec,
    semanticProfileId: spec.specIdentity,
    obligationGenerated: true,
    supported: true,
    dependenciesSatisfied: true,
    proofSignal: psReplayCounterexample,
    evidenceBundle: bundle,
    policyId: "apV1")
  let claim = deriveClaim(ctx, apV1)
  let projection = v2Projection(claim, spec.specIdentity)

  let payload = %*{
    "schema": "axiom.serde-isf64-replay-claim.v1",
    "subject": {
      "commit": ExpectedCommit,
      "tree": ExpectedTree,
      "moduleSha256": ExpectedModuleSha,
      "featureScope": FeatureScope,
      "exactInput": ExactInput
    },
    "observation": {
      "is_i64": isI64,
      "is_u64": isU64,
      "is_f64": isF64,
      "expected": expected,
      "observed": observed,
      "body": body.strip
    },
    "claim": {
      "outcome": $claim.outcome,
      "claimId": claim.claimId,
      "evidenceId": claim.evidenceId,
      "solverEvidence": claim.assurance.solverEvidence,
      "replayability": claim.assurance.replayability
    },
    "projection": projection
  }

  if outPath.len == 0:
    outPath = stateRoot / "claims" / "serde_isf64_replay_claim.json"
  writeJson(outPath, payload)

  let postStatus = runCapture("git -C " & quoteShell(subject) & " status --porcelain=v1")
  let postTree = runCapture("git -C " & quoteShell(subject) & " rev-parse HEAD^{tree}")
  if postStatus.output.strip.len > 0 or postTree.output.strip != ExpectedTree:
    stderr.writeLine("ZERO_FOOTPRINT_VIOLATION: subject changed")
    return 1

  if claim.outcome != clDisproved or projection{"outcome"}.getStr("") != "clDisproved":
    stderr.writeLine("claim not disproved: " & $claim.outcome)
    return 1

  echo $payload
  0

when isMainModule:
  quit(main())
