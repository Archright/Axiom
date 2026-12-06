import core/trusted/layer_declaration
axiomLayer "tools"

import std/[json, os, osproc, strutils]
import core/crypto/hash_kernel
import core/trusted/specification_artifact
import core/trusted/evidence_calculus
import core/trusted/assurance_profile
import core/trusted/claim_authority
import core/trusted/claim_projection

## serde_ap_enum_replay_claim.nim — closed external replay claim projection for
## the untagged-enum / arbitrary_precision contradiction at E::F(159.1f32).
##
## The real subject is compiled offline in a scratch crate against a pinned
## Cargo.lock. The probe output is captured on stdout only; stderr is kept
## separate. The artifact digest is path-neutral (F1 canonical preimage), so
## the claim bytes do not depend on the subject/scratch/state/out directory.
## The verdict is derived by claim_authority, never by this tool. Exit 0 iff
## the derived outcome is clDisproved and the projection agrees.
##
## CHARACTER OF THE FINDING (recorded honestly, never overstated):
##   At x0 = E::F(159.1f32), serde_json::to_string emits 159.1. Under
##   arbitrary_precision, deserializing 159.1 back into the untagged enum E
##   fails: "data did not match any variant of untagged enum E". The AP
##   dispatch sends ParserNumber::String to visitor.visit_map, so a buffering
##   consumer sees a map instead of a number. Direct f32 parsing succeeds; the
##   tagged enum control also fails. The pinned tests only cover E::N(i64),
##   and Cargo.toml promises JSON -> Number -> JSON, not untagged enum
##   deserialization. This is a documented-contract contradiction
##   (clDisproved) with requirementSourceStatus=recordedDisclaiming and
##   attributionCeiling=BUG_SUSPECTED, NOT BUG_FOUND and NOT a solver proof.
##
## The public consumer path serde_json::de::Deserializer::deserialize_any is
## a trait-impl method and is not addressable by the closed LLBC structured-name
## grammar. The real target and display unit is the addressable AP dispatch
## serde_json::de::ParserNumber::visit; the untagged/tagged enum path is the
## public consumer that reaches it.

const
  ExpectedCommit = "f51fa15a7015c7d02817a46d2db44c899a0016e8"
  ExpectedTree = "a428bd2128316e398abdf3eec298a208833adf3c"
  ExpectedModuleSha = "cb55666913c47d86130e7bd48a9c35081ea9a4bb0e2c45ab6429912d905629c5"
  SubjectModule = "src/de.rs"
  FeatureScope = "arbitrary_precision"
  ExactInput = "E::F(159.1f32)"
  DeclaredPredicate = "(forall x . (= (roundtrip (E::F x)) true))"
  Checker = "serde-ap-enum-probe-v1"
  SubjectId = "serde_json::de::ParserNumber::visit"
  PublicConsumerPath = "serde_json::de::Deserializer::deserialize_any"
  PolicyId = "apV1"
  ClaimSchema = "axiom.external-replay-claim.v1"
  ArtifactSchema = "axiom.external-replay-artifact.v1"
  BeginMarker = "AXIOM_PROBE_BEGIN"
  EndMarker = "AXIOM_PROBE_END"
  ProbeSourceExpectedSha = "9f84e0e707b42f1bc44e7466b07c4f9a23cbdcd2f8685b0f421a8e5facf3a6ef"
  PinnedLockExpectedSha = "c4dc682cd3bdb3dd0112ab5e970cfb74a0c5ac22022b4e6465eef988bf2e74a4"

  ManifestTemplate =
    "[package]\n" &
    "name = \"serde-ap-enum-probe\"\n" &
    "version = \"0.0.0\"\n" &
    "edition = \"2021\"\n\n" &
    "[dependencies]\n" &
    "serde = { version = \"1.0.229\", features = [\"derive\"] }\n" &
    "serde_json = { path = \"<SUBJECT>\", features = [\"arbitrary_precision\"] }\n"

  ProbeSource =
    "use serde::{Deserialize, Serialize};\n\n" &
    "#[derive(Serialize, Deserialize, Debug, PartialEq)]\n" &
    "#[serde(untagged)]\n" &
    "enum E {\n" &
    "    F(f32),\n" &
    "}\n\n" &
    "#[derive(Serialize, Deserialize, Debug, PartialEq)]\n" &
    "#[serde(tag = \"type\")]\n" &
    "enum T {\n" &
    "    Float { data: f32 },\n" &
    "}\n\n" &
    "fn case_untagged() {\n" &
    "    let x = E::F(159.1f32);\n" &
    "    let json = serde_json::to_string(&x).unwrap();\n" &
    "    let back: Result<E, _> = serde_json::from_str(&json);\n" &
    "    println!(\"untagged.json={json}\");\n" &
    "    println!(\"untagged.roundtrip={}\", back.is_ok());\n" &
    "    match back {\n" &
    "        Ok(v) => println!(\"untagged.value={v:?}\"),\n" &
    "        Err(e) => println!(\"untagged.error={e}\"),\n" &
    "    }\n" &
    "}\n\n" &
    "fn case_tagged() {\n" &
    "    let x = T::Float { data: 159.1f32 };\n" &
    "    let json = serde_json::to_string(&x).unwrap();\n" &
    "    let back: Result<T, _> = serde_json::from_str(&json);\n" &
    "    println!(\"tagged.json={json}\");\n" &
    "    println!(\"tagged.roundtrip={}\", back.is_ok());\n" &
    "    match back {\n" &
    "        Ok(v) => println!(\"tagged.value={v:?}\"),\n" &
    "        Err(e) => println!(\"tagged.error={e}\"),\n" &
    "    }\n" &
    "}\n\n" &
    "fn main() {\n" &
    "    println!(\"AXIOM_PROBE_BEGIN\");\n" &
    "    let direct: Result<f32, _> = serde_json::from_str(\"159.1\");\n" &
    "    println!(\"direct_f32.roundtrip={}\", direct.is_ok());\n" &
    "    if let Err(e) = direct {\n" &
    "        println!(\"direct_f32.error={e}\");\n" &
    "    }\n" &
    "    case_untagged();\n" &
    "    case_tagged();\n" &
    "    println!(\"AXIOM_PROBE_END\");\n" &
    "}\n"

proc runCapture(command: string; workingDir = ""): tuple[output: string, code: int] =
  try:
    let r = execCmdEx(command, options = {poStdErrToStdOut, poUsePath},
                      workingDir = workingDir)
    (r.output, r.exitCode)
  except CatchableError as e:
    (e.msg, -1)

proc runCaptureSeparated(command, workingDir, stdoutPath, stderrPath: string):
    int =
  let full = command & " > " & quoteShell(stdoutPath) & " 2> " &
    quoteShell(stderrPath)
  try:
    let r = execCmdEx(full, options = {poUsePath}, workingDir = workingDir)
    r.exitCode
  except CatchableError:
    -1

proc readText(path: string): tuple[ok: bool, text: string] =
  try:
    (true, readFile(path))
  except CatchableError:
    (false, "")

func valueLine(output, key: string): string =
  let prefix = key & "="
  for line in output.splitLines:
    if line.startsWith(prefix):
      return line[prefix.len .. ^1].strip
  ""

func field(name, value: string): string =
  name & "=" & $value.len & ":" & value & "\n"

func canonicalArtifactPreimage(probeSourceSha, pinnedLockSha,
                               normalizedManifest, probeOutputSha: string): string =
  ArtifactSchema & "\n" &
    field("subject.commit", ExpectedCommit) &
    field("subject.tree", ExpectedTree) &
    field("subject.modulePath", SubjectModule) &
    field("subject.moduleSha256", ExpectedModuleSha) &
    field("feature.scope", FeatureScope) &
    field("input.exact", ExactInput) &
    field("predicate.declared", DeclaredPredicate) &
    field("probe.source.sha256", probeSourceSha) &
    field("lock.pinned.sha256", pinnedLockSha) &
    field("manifest.normalized", normalizedManifest) &
    field("probe.output.sha256", probeOutputSha)

func canonicalProbeBody(stdout: string): string =
  let lines = stdout.splitLines()
  var beginIdx = -1
  var endIdx = -1
  for i, line in lines:
    if beginIdx < 0:
      if line == BeginMarker:
        beginIdx = i
    elif line == EndMarker:
      endIdx = i
      break
  if beginIdx < 0 or endIdx <= beginIdx:
    return ""
  var bodyLines: seq[string] = @[]
  for i in beginIdx + 1 ..< endIdx:
    bodyLines.add(lines[i])
  if bodyLines.len == 0:
    return ""
  bodyLines.join("\n") & "\n"

func buildManifest(absSubject: string): string =
  ManifestTemplate.replace("\"<SUBJECT>\"", $(%absSubject))

func normalizeManifest(onDisk, absSubject: string): string =
  onDisk.replace($(%absSubject), "\"<SUBJECT>\"")

proc writeJson(path: string; node: JsonNode) =
  createDir(parentDir(path))
  writeFile(path, $node & "\n")

proc main(): int =
  var subject = ""
  var stateRoot = ""
  var scratch = ""
  var pinnedLockPath = ""
  var outPath = ""
  var i = 1
  while i <= paramCount():
    case paramStr(i)
    of "--subject": inc i; subject = paramStr(i)
    of "--state-root": inc i; stateRoot = paramStr(i)
    of "--scratch": inc i; scratch = paramStr(i)
    of "--pinned-lock": inc i; pinnedLockPath = paramStr(i)
    of "--out": inc i; outPath = paramStr(i)
    else:
      stderr.writeLine("unknown argument: " & paramStr(i))
      return 2
    inc i

  if subject.len == 0 or stateRoot.len == 0 or scratch.len == 0 or
      pinnedLockPath.len == 0:
    stderr.writeLine("--subject, --state-root, --scratch, and --pinned-lock are required")
    return 2

  let absSubject = absolutePath(subject)
  let absState = absolutePath(stateRoot)
  let absScratch = absolutePath(scratch)
  let absPinnedLock = absolutePath(pinnedLockPath)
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
  let module = readText(absSubject / SubjectModule)
  if not module.ok or sha256Hex(module.text) != ExpectedModuleSha:
    stderr.writeLine("subject module digest mismatch")
    return 1
  let preStatus = runCapture("git -C " & quoteShell(subject) & " status --porcelain=v1")
  if preStatus.code != 0 or preStatus.output.strip.len > 0:
    stderr.writeLine("subject is not clean")
    return 1

  if sha256Hex(ProbeSource) != ProbeSourceExpectedSha:
    stderr.writeLine("embedded probe source digest mismatch")
    return 1
  createDir(scratch / "src")
  writeFile(scratch / "src" / "main.rs", ProbeSource)

  let manifest = buildManifest(absSubject)
  writeFile(scratch / "Cargo.toml", manifest)
  let manifestRead = readText(scratch / "Cargo.toml")
  if not manifestRead.ok:
    stderr.writeLine("manifest write failed")
    return 1
  let normalizedManifest = normalizeManifest(manifestRead.text, absSubject)
  if normalizedManifest != ManifestTemplate:
    stderr.writeLine("manifest is not the normalized template after subject substitution")
    return 1

  let pinnedLock = readText(absPinnedLock)
  if not pinnedLock.ok or sha256Hex(pinnedLock.text) != PinnedLockExpectedSha:
    stderr.writeLine("pinned lock digest mismatch")
    return 1
  if pinnedLock.text.contains(absSubject) or pinnedLock.text.contains(absScratch) or
      pinnedLock.text.contains("path+") or pinnedLock.text.contains("file+") or
      pinnedLock.text.contains("git+"):
    stderr.writeLine("pinned lock contains a forbidden path/git source")
    return 1
  writeFile(scratch / "Cargo.lock", pinnedLock.text)

  let stdoutPath = scratch / "probe.stdout"
  let stderrPath = scratch / "probe.stderr"
  let cargo = runCaptureSeparated(
    "CARGO_NET_OFFLINE=true cargo run --release --offline --locked --manifest-path " &
    quoteShell(scratch / "Cargo.toml"),
    scratch, stdoutPath, stderrPath)
  if cargo != 0:
    let err = readText(stderrPath).text
    stderr.writeLine("probe failed: " & err)
    return 1
  let stdout = readText(stdoutPath)
  if not stdout.ok:
    stderr.writeLine("probe stdout missing")
    return 1
  let body = canonicalProbeBody(stdout.text)
  if body.len == 0:
    stderr.writeLine("probe did not emit markers")
    return 1

  let direct = valueLine(body, "direct_f32.roundtrip")
  let untagged = valueLine(body, "untagged.roundtrip")
  let tagged = valueLine(body, "tagged.roundtrip")
  let untaggedJson = valueLine(body, "untagged.json")
  let taggedJson = valueLine(body, "tagged.json")
  let untaggedError = valueLine(body, "untagged.error")
  let taggedError = valueLine(body, "tagged.error")
  if direct != "true":
    stderr.writeLine("unexpected direct f32 control: " & direct)
    return 1
  if untagged != "false":
    stderr.writeLine("expected untagged failure, got: " & untagged)
    return 1
  if tagged != "false":
    stderr.writeLine("expected tagged control failure, got: " & tagged)
    return 1
  if untaggedJson != "159.1":
    stderr.writeLine("unexpected untagged json: " & untaggedJson)
    return 1
  if taggedJson != "{\"type\":\"Float\",\"data\":159.1}":
    stderr.writeLine("unexpected tagged json: " & taggedJson)
    return 1
  if untaggedError.len == 0 or taggedError.len == 0:
    stderr.writeLine("probe did not emit the expected error text")
    return 1

  let observed = false
  let expected = true

  let probeSourceSha = sha256Hex(readText(scratch / "src" / "main.rs").text)
  let lockSha = sha256Hex(readText(scratch / "Cargo.lock").text)
  if lockSha != PinnedLockExpectedSha:
    stderr.writeLine("generated lock is not byte-identical to the pinned lock")
    return 1
  let probeOutputSha = sha256Hex(body)
  let preimage = canonicalArtifactPreimage(probeSourceSha, lockSha,
                                           normalizedManifest, probeOutputSha)
  let artifactDigest = sha256Hex(preimage)

  let spec = SpecificationArtifact(
    canonicalSpecIR: @[DeclaredPredicate],
    origin: soExplicit,
    ruleId: "serde-ap-enum-contract",
    ruleVersion: "v1")

  var bundle: EvidenceBundle
  bundle.specificationArtifact = spec
  bundle.facts.replay = ReplayEvidence(
    checker: Checker,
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
    replayCommand: "cd $SCRATCH && CARGO_NET_OFFLINE=true cargo run --release --offline --locked --manifest-path $SCRATCH/Cargo.toml",
    toolchain: "serde_json 1.0.154; rustc 1.100.0-nightly; cargo 1.100.0-nightly",
    hostPlatform: hostOS & "-" & hostCPU,
    source: "serde_json f51fa15 src/de.rs:109-127,933-953; tests/test.rs:593-601; Cargo.toml:76-82 — subject-external scratch probe (C-carried reproduction)",
    subjectGitRef: ExpectedCommit,
    subjectTreeMerkle: ExpectedTree,
    moduleSha256: ExpectedModuleSha)

  let ctx = ClaimContext(
    subjectId: SubjectId,
    sourceIdentity: "serde-json-" & ExpectedCommit,
    specification: spec,
    semanticProfileId: spec.specIdentity,
    obligationGenerated: true,
    supported: true,
    dependenciesSatisfied: true,
    proofSignal: psReplayCounterexample,
    evidenceBundle: bundle,
    policyId: PolicyId)
  let claim = deriveClaim(ctx, apV1)
  let projection = v2Projection(claim, spec.specIdentity)

  let payload = %*{
    "schema": ClaimSchema,
    "subject": {
      "commit": ExpectedCommit,
      "tree": ExpectedTree,
      "moduleSha256": ExpectedModuleSha,
      "featureScope": FeatureScope,
      "exactInput": ExactInput
    },
    "observation": {
      "rust_value": ExactInput,
      "serialized_json": untaggedJson,
      "direct_f32_roundtrip": true,
      "untagged_json": untaggedJson,
      "untagged_roundtrip": false,
      "untagged_error": untaggedError,
      "tagged_json": taggedJson,
      "tagged_roundtrip": false,
      "tagged_error": taggedError,
      "expected": expected,
      "observed": observed,
      "body": body.strip,
      "character": "documented-contract contradiction (clDisproved), not an unconditional implementation bug",
      "targetNote": "target/display unit is the addressable AP dispatch " & SubjectId & "; the public consumer path " & PublicConsumerPath & " is a trait impl and is not addressable by the closed LLBC structured-name grammar"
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
    outPath = stateRoot / "claims" / "serde_ap_enum_replay_claim.json"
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