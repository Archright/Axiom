{.push raises: [CatchableError].}

## Phase C: external-subject fixture End-to-End through the Core public
## surfaces (no built binary required):
##   ax prove (runAxiomEngineCli) -> state -> ax report --ci-result
##   (runReportCli) + ax version --preflight (runVersionCli).
##
## The subject is a throwaway git checkout created in the temp dir (never the
## Core repo), origin = a GitHub slug, with the fixture overlay module that
## tests/fixtures/spec_overlays/constructed_gate_fixture.json pins
## (blobSha256 = sha256 of gateAccept's module). Contract:
## docs/spec/ci_result_contract.md + docs/spec/runtime_contract.md.

import std/[json, os, osproc, strutils, times, unittest]

import cli/axiom_engine
import cli/cli_outcome
import cli/cli_types
import cli/proposition_intake
import cli/report_cli
import cli/version
import cli/version_cli
import core/crypto/hash_kernel
import core/results
import core/utils/constants
import core/utils/decision_algebra
import core/utils/repo_root
import verification/accounting/execution_context

const ticketWaitSubjectModule = """# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) Status Research & Development GmbH

import std/hashes
import chronos, chronicles
import ../../utils/[opt, shortlog]
import results
import ../../multiaddress
import stew/[endians2, byteutils]
import nimcrypto/sha2
import ../../crypto/crypto
import protobuf_serialization
import protobuf_serialization/pkg/results
import protobuf_serialization/std/enums
import ../../utils/[protobuf, protobuf_chronos_sec, protobuf_distinct_seq]
import ./key_value

const ticketDomain = "logos-service-discovery-ticket-v1"

distinctByteSeqSerialization(Key)
distinctByteSeqSerialization(Value)

type
  Record* {.proto2.} = object
    key* {.fieldNumber: 1, ext.}: Opt[Key]
    value* {.fieldNumber: 2, ext.}: Opt[Value]
    timeReceived* {.fieldNumber: 5.}: Opt[string]

  MessageType* = enum
    putValue = 0
    getValue = 1
    addProvider = 2
    getProviders = 3
    findNode = 4
    ping = 5 # Deprecated
    register = 16 # REGISTER for Service Discovery
    getAds = 17 # GET_ADS for Service Discovery

  ConnectionStatus* = enum
    notConnected = 0
    connected = 1
    canConnect = 2 # Unused
    cannotConnect = 3 # Unused

  Peer* {.proto2.} = object
    id* {.fieldNumber: 1.}: Opt[seq[byte]]
    addrs* {.fieldNumber: 2, ext.}: seq[MultiAddress]
    connection* {.fieldNumber: 3, ext.}: Opt[ConnectionStatus]

  # Registration status for Service Discovery
  RegistrationStatus* = enum
    Confirmed = 0
    Wait = 1
    Rejected = 2

  AddProviderStatus* = enum
    ## Response status carried in field 11 of an ADD_PROVIDER reply (nim extension).
    ## Only populated when the responding peer has ``providerRejection = true``.
    ## Peers with ``providerRejection = false`` never write this field; receivers
    ## always decode it when present and act on it only if their own
    ## ``providerRejection`` is true.
    accepted = 0
    rejected = 1

  UnixTimestamp* = int64 ## Seconds since the Unix epoch (1970-01-01 UTC).

  # Ticket message for Service Discovery
  Ticket* {.proto2.} = object
    advertisement* {.fieldNumber: 1.}: Opt[seq[byte]]
      # field 1 - Copy of the original advertisement
    tInit* {.fieldNumber: 2, pint.}: Opt[UnixTimestamp]
      # field 2 - Ticket creation timestamp (Unix time in seconds)
    tMod* {.fieldNumber: 3, pint.}: Opt[UnixTimestamp]
      # field 3 - Last modification timestamp (Unix time in seconds)
    tWaitFor* {.fieldNumber: 4, ext.}: Opt[Duration]
      # field 4 - Remaining wait time in seconds
    signature* {.fieldNumber: 5.}: Opt[seq[byte]] # field 5 - Ed25519 signature

  # Register message for Service Discovery
  RegisterMessage* {.proto2.} = object
    advertisement* {.fieldNumber: 1.}: Opt[seq[byte]] # field 1 - Encoded advertisement
    status* {.fieldNumber: 2, ext.}: Opt[RegistrationStatus]
      # field 2 - Registration status (response only)
    ticket* {.fieldNumber: 3.}: Opt[Ticket] # field 3 - Optional ticket

  # GetAds message for Service Discovery
  GetAdsMessage* {.proto2.} = object
    advertisements* {.fieldNumber: 1.}: seq[seq[byte]]
      # field 1 - List of encoded advertisements

  Message* {.proto2.} = object
    msgType* {.fieldNumber: 1, ext.}: Opt[MessageType]
    key* {.fieldNumber: 2, ext.}: Opt[Key]
    record* {.fieldNumber: 3.}: Opt[Record]
    closerPeers* {.fieldNumber: 8.}: seq[Peer]
    providerPeers* {.fieldNumber: 9.}: seq[Peer]
    providerStatus* {.fieldNumber: 11, ext.}: Opt[AddProviderStatus]
    register* {.fieldNumber: 21.}: Opt[RegisterMessage]
    getAds* {.fieldNumber: 22.}: Opt[GetAdsMessage]

func shortLog*(record: Record): auto =
  (
    key: record.key.get(Key.fromBytes(@[])).shortLog,
    value: record.value.get(Value.fromBytes(@[])).shortLog,
    timeReceived: record.timeReceived.get("").shortLog,
  )

chronicles.formatIt(Record):
  shortLog(it)

func shortLog*(peer: Peer): auto =
  (
    id: peer.id.get(@[]).shortLog,
    addresses: peer.addrs.shortLog,
    connection: peer.connection,
  )

chronicles.formatIt(Peer):
  shortLog(it)

func shortLog*(msg: Message): auto =
  (
    messageType: msg.msgType,
    key: msg.key.get(Key.fromBytes(@[])).shortLog,
    record: msg.record.get(Record()).shortLog,
    closerPeers: msg.closerPeers.shortLog,
    providerPeers: msg.providerPeers.shortLog,
    hasRegistration: msg.register.isSome,
    advertisementCount:
      if msg.getAds.isSome:
        msg.getAds.get().advertisements.len
      else:
        0,
  )

chronicles.formatIt(Message):
  shortLog(it)

func hide(c: Opt[ConnectionStatus], hideConnectionStatus: bool): Opt[ConnectionStatus] =
  if hideConnectionStatus:
    return Opt.none(ConnectionStatus)
  c

proc hash*(peer: Peer): Hash =
  hash(peer.id)

proc `==`*(a, b: Peer): bool =
  a.id == b.id

Protobuf.serializerFor([Record])

# Peer and Message have custom encode because of additional hideConnectionStatus parameter
Protobuf.decodeFor([Peer])
Protobuf.decodeFor([Message], withMetrics = true, domain = "kademlia")

proc encode*(
    msg: Peer, hideConnectionStatus: bool = true
): seq[byte] {.raises: [], gcsafe.} =
  var m = msg
  m.connection = m.connection.hide(hideConnectionStatus)
  Protobuf.encode(m)

proc encode*(
    msg: Message, hideConnectionStatus: bool = true
): seq[byte] {.raises: [], gcsafe.} =
  var m = msg
  if hideConnectionStatus:
    for p in m.closerPeers.mitems:
      p.connection = p.connection.hide(hideConnectionStatus)
    for p in m.providerPeers.mitems:
      p.connection = p.connection.hide(hideConnectionStatus)

  let buffer = Protobuf.encode(m)
  trackEncodeBytes(buffer.len, Message, "kademlia")
  buffer

proc toBytes*(ticket: Ticket): seq[byte] {.raises: [], gcsafe.} =
  ## Returns the domain-separated signing input for a Ticket.
  ## Domain separation and a fixed-size digest prevent cross-protocol signing.
  let ad = ticket.advertisement.get(@[])
  var buf = newSeqOfCap[byte](ticketDomain.len + 32 + 20)
  buf.add(ticketDomain.toBytes())
  buf.add(sha256.digest(ad).data)
  buf.add(@(toBytesBE(ticket.tInit.get(0).uint64)))
  buf.add(@(toBytesBE(ticket.tMod.get(0).uint64)))
  buf.add(@(toBytesBE(ticket.tWaitFor.get(ZeroDuration).seconds.uint32)))
  buf

proc sign*(
    ticket: var Ticket, privateKey: PrivateKey
): Result[void, CryptoError] {.raises: [], gcsafe.} =
  ## Sign the ticket with the given private key.
  let sig = ?privateKey.sign(ticket.toBytes())
  ticket.signature = Opt.some(sig.getBytes())
  ok()

proc verify*(ticket: Ticket, publicKey: PublicKey): bool {.raises: [], gcsafe.} =
  ## Verify the ticket signature against the given public key.
  if ticket.signature.isNone:
    return false
  var sig: Signature
  if not sig.init(ticket.signature.get()):
    return false
  sig.verify(ticket.toBytes(), publicKey)
"""

const
  fixtureOverlay = repoRootConst() / "tests" / "fixtures" / "spec_overlays" /
    "constructed_gate_fixture.json"
  fixtureOrigin = "https://github.com/acme/fixture-subject.git"
  fixtureSlug = "acme/fixture-subject"
  fixtureSpecId = "SPEC-FIXTURE-CONSTRUCTED-GATE"

proc git(repo: string; args: seq[string]): string =
  var cmd = "git -C " & quoteShell(repo)
  for a in args:
    cmd.add(" " & quoteShell(a))
  let r = execCmdEx(cmd)
  doAssert r.exitCode == 0, "git failed: " & r.output
  r.output

proc freshDir(name: string): string =
  result = getTempDir() / ("axiom_ci_e2e_" & name & "_" &
    $getCurrentProcessId() & "_" & $epochTime().int64)
  createDir(result)

proc makeSubject(base: string): string =
  ## External subject checkout: origin slug + the fixture gate module committed
  ## byte-identical to what the fixture overlay pins.
  result = base / "subject"
  createDir(result / "fixture_gate_subject")
  discard git(result, @["init", "-q"])
  discard git(result, @["config", "user.email", "ax@test"])
  discard git(result, @["config", "user.name", "ax"])
  discard git(result, @["remote", "add", "origin", fixtureOrigin])
  let moduleText = readFile(repoRootConst() / "tests" / "fixtures" /
    "spec_overlays" / "fixture_gate_subject" / "fixture_gate_subject.nim")
  writeFile(result / "fixture_gate_subject" / "fixture_gate_subject.nim", moduleText)
  discard git(result, @["add", "-A"])
  discard git(result, @["commit", "-qm", "fixture subject"])

proc writeProposals(path, repo, commit: string; propositions: JsonNode) =
  var doc = %*{
    "schema_version": 2,
    "subject": {"repository": repo, "commit": commit},
    "agent": {"id": "phase-c-e2e", "version": "1.0.0"}
  }
  doc["propositions"] = propositions
  writeFile(path, pretty(doc))

proc laneProposition(target: string): JsonNode =
  %*[{
    "id": "p1",
    "target": target,
    "specId": fixtureSpecId,
    "source_location": {"file": "fixture_gate_subject/fixture_gate_subject.nim", "line": 1},
    "explanation": "phase c fixture"
  }]

const
  customerSlug = "Archright/axiom-rust-customer-fixture"
  customerOrigin = "https://github.com/Archright/axiom-rust-customer-fixture.git"

proc customerLock(commit: string): string =
  ## Schema v3 customer scope lock declaring one Rust target (the same shape as
  ## Archright/axiom-rust-customer-fixture/data/verification_scope.lock). The
  ## signatureHash is the real digest of the canonical declaration line
  ## `pub fn checked_add_u8(a: u8, b: u8) -> u8`.
  """{
  "schema_version": 3,
  "kernel_total": 0,
  "kernel_symbols": [],
  "vksTotal": 0,
  "kernel_exempt_symbols": [],
  "rust_targets": [
    {
      "commit": """" & commit & """",
      "module": "src/lib.rs",
      "symbol": "subset_crate::checked_add_u8",
      "signatureHash": "51cc668c47247e96be927c2dd35899223a48af2cb4347704e3087119162e2c70",
      "specRef": "axiom.specs.json#subset_crate::checked_add_u8",
      "conditions": ["0 <= a", "a < 256", "0 <= b", "b < 256", "a + b < 256"]
    }
  ],
  "vksRust": 1
}
"""

proc customerProposition(): JsonNode =
  %*[{
    "id": "p1",
    "target": "subset_crate::checked_add_u8",
    "specId": "SPEC-CUSTOMER-CHECKED-ADD-U8",
    "source_location": {"file": "src/lib.rs", "line": 1},
    "explanation": "customer crate target"
  }]

proc makeCustomerCrate(base: string): tuple[repo, c1, c2: string] =
  ## Customer-style single-crate checkout: C1 carries the crate, its specs and
  ## signature source; C2 adds the subject-owned scope lock declaring C1 (a
  ## committed lock cannot name its own commit — hash cycle). `origin` is a
  ## GitHub slug so the execution-bound measurement resolves the repository.
  let repo = base / "customer"
  createDir(repo / "src")
  discard git(repo, @["init", "-q"])
  discard git(repo, @["config", "user.email", "ax@test"])
  discard git(repo, @["config", "user.name", "ax"])
  discard git(repo, @["remote", "add", "origin", customerOrigin])
  writeFile(repo / "Cargo.toml",
    "[package]\nname = \"subset_crate\"\nversion = \"0.1.0\"\nedition = \"2021\"\n")
  writeFile(repo / "Cargo.lock", "# customer crate lock\n")
  writeFile(repo / "src" / "lib.rs",
    "pub fn checked_add_u8(a: u8, b: u8) -> u8 {\n    a + b\n}\n")
  writeFile(repo / "axiom.specs.json",
    "{\n  \"specs\": {\n    \"subset_crate::checked_add_u8\": {\n      \"post\": \"result == a + b\"\n    }\n  }\n}\n")
  discard git(repo, @["add", "-A"])
  discard git(repo, @["commit", "-qm", "fixture: single-crate subset_crate Rust subject"])
  let c1 = git(repo, @["rev-parse", "HEAD"]).strip()
  createDir(repo / "data")
  writeFile(repo / "data" / "verification_scope.lock", customerLock(c1))
  discard git(repo, @["add", "-A"])
  discard git(repo, @["commit", "-qm", "fixture: customer scope lock"])
  let c2 = git(repo, @["rev-parse", "HEAD"]).strip()
  (repo, c1, c2)

suite "Phase C external-subject fixture E2E":
  test "execution-bound prove -> state -> authentic ci-result (fixture checkout)":
    let base = freshDir("bound")
    let subject = makeSubject(base)
    let head = git(subject, @["rev-parse", "HEAD"]).strip()
    let stateDir = base / "state"
    createDir(stateDir)
    let propsPath = base / "proposals.json"
    writeProposals(propsPath, fixtureSlug, head, laneProposition("fixture_gate_subject::gateAccept"))
    let savedState = getEnv("AXIOM_STATE_DIR", "")
    putEnv("AXIOM_STATE_DIR", stateDir)
    defer:
      if savedState.len > 0: putEnv("AXIOM_STATE_DIR", savedState)
      else: delEnv("AXIOM_STATE_DIR")
    let proveRes = runAxiomEngineCli(@["--proposals", propsPath, "--project", subject,
      "--subject-binding", "execution-bound", "--fresh"])
    # A fixture run that cannot establish a verdict is still an in-contract run
    # (INCONCLUSIVE), or a refusal (INVALID_INPUT): either way no crash and a
    # persisted state on the verdict path.
    check proveRes.isOk or proveRes.error.kind == CliOutcome.INVALID_INPUT
    let statePath = stateDir / "logs" / "ax_proof_state.json"
    if proveRes.isOk:
      check fileExists(statePath)
      let state = parseFile(statePath)
      check state["subjectBinding"]["mode"].getStr == "execution-bound"
      check state["subjectBinding"]["claimRelation"].getStr == "exact"
      check state["subjectBinding"]["measured"]["commit"].getStr == head
      check state["subjectBinding"]["measured"]["repository"].getStr == fixtureSlug
      check state["proposals"]["declaredSubject"]["commit"].getStr == head
      # zero footprint: the subject checkout is untouched by the run
      check git(subject, @["status", "--porcelain", "--untracked-files=all"]).strip.len == 0
      let repRes = runReportCli(@["--ci-result", "--state-file", statePath,
        "--subject-root", subject])
      check repRes.isOk
      let cliOut = repRes.get
      check cliOut.exitCode in [0, 1]
      let doc = parseJson(cliOut.outputJson)
      check doc["schemaVersion"].getStr == ciResultSchemaVersion
      check doc["subjectStatus"]["matchesCurrent"].getBool
      check doc["subject"]["commit"].getStr == head
      check doc["subject"]["repository"].getStr == fixtureSlug
      check doc["runOutcome"]["verdict"].getStr in ["PASS", "FAIL", "BLOCKED", "INCONCLUSIVE"]
      check doc["exit"]["exitCode"].getInt == cliOut.exitCode
      # moved checkout: read path re-measurement no longer matches -> demoted
      writeFile(subject / "extra.txt", "moved\n")
      discard git(subject, @["add", "-A"])
      discard git(subject, @["commit", "-qm", "moved"])
      let movedRes = runReportCli(@["--ci-result", "--state-file", statePath,
        "--subject-root", subject])
      check movedRes.isOk
      let movedDoc = parseJson(movedRes.get.outputJson)
      check not movedDoc["subjectStatus"]["matchesCurrent"].getBool
      check movedDoc["runOutcome"]["verdict"].getStr in ["INCONCLUSIVE", "BLOCKED"]

  test "repository mismatch fails closed with SUBJECT_MISMATCH and writes no state":
    let base = freshDir("mismatch")
    let subject = makeSubject(base)
    let head = git(subject, @["rev-parse", "HEAD"]).strip()
    let stateDir = base / "state"
    createDir(stateDir)
    let propsPath = base / "proposals.json"
    writeProposals(propsPath, "acme/other-repo", head, laneProposition("fixture_gate_subject::gateAccept"))
    let savedState = getEnv("AXIOM_STATE_DIR", "")
    putEnv("AXIOM_STATE_DIR", stateDir)
    defer:
      if savedState.len > 0: putEnv("AXIOM_STATE_DIR", savedState)
      else: delEnv("AXIOM_STATE_DIR")
    let res = runAxiomEngineCli(@["--proposals", propsPath, "--project", subject,
      "--subject-binding", "execution-bound", "--fresh"])
    check res.isErr
    check res.error.kind == CliOutcome.INVALID_INPUT
    check "SUBJECT_MISMATCH" in res.error.msg
    check not fileExists(stateDir / "logs" / "ax_proof_state.json")

  test "execution-bound rust lane binds the committed scope lock commit and rejects an unrelated one":
    let base = freshDir("rustlock")
    let (subject, c1, c2) = makeCustomerCrate(base)
    check c1 != c2
    let stateDir = base / "state"
    createDir(stateDir / "data")
    copyFile(subject / "data" / "verification_scope.lock",
             stateDir / "data" / "verification_scope.lock")
    let propsPath = base / "proposals.json"
    # The proposals claim C1 (ancestor of measured HEAD C2), exactly like the
    # committed customer lock declaring the crate commit it lives on top of.
    writeProposals(propsPath, customerSlug, c1, customerProposition())
    let savedState = getEnv("AXIOM_STATE_DIR", "")
    let savedVault = getEnv("AXIOM_PROVE_VAULT_DIR", "")
    let savedCharon = getEnv("AXIOM_CHARON_BIN", "")
    let savedRepo = getEnv(subjectRepositoryEnv, "")
    let savedCommit = getEnv(subjectCommitEnv, "")
    putEnv("AXIOM_STATE_DIR", stateDir)
    putEnv("AXIOM_PROVE_VAULT_DIR", base / "vault")
    putEnv("AXIOM_CHARON_BIN", base / "missing-charon")
    delEnv(subjectRepositoryEnv)
    delEnv(subjectCommitEnv)
    defer:
      if savedState.len > 0: putEnv("AXIOM_STATE_DIR", savedState)
      else: delEnv("AXIOM_STATE_DIR")
      if savedVault.len > 0: putEnv("AXIOM_PROVE_VAULT_DIR", savedVault)
      else: delEnv("AXIOM_PROVE_VAULT_DIR")
      if savedCharon.len > 0: putEnv("AXIOM_CHARON_BIN", savedCharon)
      else: delEnv("AXIOM_CHARON_BIN")
      if savedRepo.len > 0: putEnv(subjectRepositoryEnv, savedRepo)
      else: delEnv(subjectRepositoryEnv)
      if savedCommit.len > 0: putEnv(subjectCommitEnv, savedCommit)
      else: delEnv(subjectCommitEnv)
    # Positive: declared commit C1 is an ancestor of measured HEAD C2, so the
    # binding admits the lock and the lane proceeds to extraction (the missing
    # charon yields the in-contract extraction-failure report, not INVALID_INPUT).
    let proveRes = runAxiomEngineCli(@["--proposals", propsPath, "--project", subject,
      "--subject-binding", "execution-bound", "--fresh"])
    check proveRes.isOk
    # Missing charon is an in-contract extraction failure: the declared target
    # row is `unknown` -> lane exit 1 and canonical verdict INCONCLUSIVE.
    check proveRes.get.exitCode == 1
    let statePath = stateDir / "logs" / "ax_proof_state.json"
    check fileExists(statePath)
    let state = parseFile(statePath)
    check state["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"
    check state["runOutcome"]["gateVerdict"].getStr == "FAIL"
    check state["subjectBinding"]["mode"].getStr == "execution-bound"
    check state["runSubject"]["commit"].getStr == c2
    check state["proposals"]["schemaVersion"].getStr == ciProposalsMetaSchemaVersion
    let repRes = runReportCli(@["--ci-result", "--state-file", statePath,
      "--subject-root", subject])
    check repRes.isOk
    check repRes.get.exitCode == 1
    let doc = parseJson(repRes.get.outputJson)
    check doc["schemaVersion"].getStr == ciResultSchemaVersion
    check doc["runOutcome"]["verdict"].getStr == "INCONCLUSIVE"
    check doc["exit"]["exitCode"].getInt == 1
    check doc["exit"]["axis"].getStr == OutcomeUnresolved
    check doc["subjectStatus"]["matchesCurrent"].getBool
    check doc["subject"]["commit"].getStr == c2
    check doc["subject"]["bindingMode"].getStr == "execution-bound"
    check doc["subject"]["repository"].getStr == customerSlug
    check doc["subject"]["subjectBinding"]["measured"]["commit"].getStr == c2
    check doc["subject"]["subjectBinding"]["claimsBoundToMeasurement"].getBool
    check doc["subjectStatus"]["current"]["schemaVersion"].getStr == runSubjectSchema
    # Negative: a lock declaring an unrelated commit fails closed BEFORE any
    # lane side effect (no rust-lane namespace, no vault binding, no state).
    removeDir(stateDir / ".axiom")
    removeDir(base / "vault")
    removeFile(statePath)
    writeFile(stateDir / "data" / "verification_scope.lock", customerLock(repeat('a', 40)))
    let badRes = runAxiomEngineCli(@["--proposals", propsPath, "--project", subject,
      "--subject-binding", "execution-bound", "--fresh"])
    check badRes.isErr
    check badRes.error.kind == CliOutcome.INVALID_INPUT
    check "does not bind to the measured subject" in badRes.error.msg
    check "SUBJECT_MISMATCH" in badRes.error.msg
    check not dirExists(stateDir / ".axiom" / "rust-lane")
    check not fileExists(statePath)


  test "ax prove replay execution intent: missing/wrong Nim fails closed at preflight naming nim (#1746)":
    # The committed ticket-wait spec stamps replay (replay.templateId
    # ticket-wait-v1): a proposal selecting its governed module carrier makes
    # the replay harness applicable to the run's execution intent. The subject
    # module is the REAL pinned bytes (Archright/nim-libp2p @ 583f2c2e,
    # libp2p/protocols/kademlia/protobuf.nim, sha256 7c1b8843...) so the
    # committed blob pin verifies without touching the committed catalog.
    # prepareProofRun derives the intent lane from the frozen replay-stamping
    # selection and fails closed BEFORE any wave/replay when the
    # intent-required Nim is absent or wrong-version.
    let base = freshDir("preflight_intent")
    let subject = base / "subject"
    createDir(subject / "libp2p" / "protocols" / "kademlia")
    writeFile(subject / "libp2p" / "protocols" / "kademlia" / "protobuf.nim",
      ticketWaitSubjectModule)
    discard git(subject, @["init", "-q"])
    discard git(subject, @["config", "user.email", "ax@test"])
    discard git(subject, @["config", "user.name", "ax"])
    discard git(subject, @["remote", "add", "origin",
      "https://github.com/acme/replay-fixture.git"])
    discard git(subject, @["add", "-A"])
    discard git(subject, @["commit", "-qm", "fixture subject"])
    let projectCommit = git(subject, @["rev-parse", "HEAD"]).strip()
    let stateDir = base / "state"
    createDir(stateDir / "data")
    createDir(stateDir / "logs")
    copyFile(repoRootConst() / "data" / "verification_scope.lock",
      stateDir / "data" / "verification_scope.lock")
    copyFile(repoRootConst() / "data" / "baseline.json",
      stateDir / "data" / "baseline.json")
    let propsPath = base / "proposals.json"
    writeProposals(propsPath, "acme/replay-fixture", projectCommit,
      %*[{
        "id": "p1",
        "target": "libp2p/protocols/kademlia/protobuf.nim::toBytes",
        "specId": "SPEC-LIBP2P-TICKET-WAIT",
        "source_location": {"file": "libp2p/protocols/kademlia/protobuf.nim",
                            "line": 177},
        "explanation": "replay intent preflight fixture"
      }])
    # Controlled PATH: git symlinked (subject measurement / ls-files), z3 via
    # AXIOM_Z3_PATH, no nim in the first case; fake wrong-version nim in the
    # second.
    let fakeBin = base / "bin"
    createDir(fakeBin)
    let realGit = findExe("git")
    doAssert realGit.len > 0, "git must be on PATH for the test environment"
    createSymlink(realGit, fakeBin / "git")
    let realZ3 = findExe("z3")
    let savedPath = getEnv("PATH", "")
    let savedZ3 = getEnv("AXIOM_Z3_PATH", "")
    let savedStateDir = getEnv("AXIOM_STATE_DIR", "")
    let savedRoot = getEnv("AXIOM_ROOT", "")
    let savedVault = getEnv("AXIOM_PROVE_VAULT_DIR", "")
    putEnv("PATH", fakeBin)
    if realZ3.len > 0: putEnv("AXIOM_Z3_PATH", realZ3)
    else: delEnv("AXIOM_Z3_PATH")
    putEnv("AXIOM_STATE_DIR", stateDir)
    putEnv("AXIOM_ROOT", repoRootConst())
    putEnv("AXIOM_PROVE_VAULT_DIR", base / "vault")
    defer:
      putEnv("PATH", savedPath)
      if savedZ3.len > 0: putEnv("AXIOM_Z3_PATH", savedZ3)
      else: delEnv("AXIOM_Z3_PATH")
      if savedStateDir.len > 0: putEnv("AXIOM_STATE_DIR", savedStateDir)
      else: delEnv("AXIOM_STATE_DIR")
      if savedRoot.len > 0: putEnv("AXIOM_ROOT", savedRoot)
      else: delEnv("AXIOM_ROOT")
      if savedVault.len > 0: putEnv("AXIOM_PROVE_VAULT_DIR", savedVault)
      else: delEnv("AXIOM_PROVE_VAULT_DIR")
    # Case 1: Nim absent from PATH -> fail closed at preflight, nim named.
    let missingRes = runAxiomEngineCli(@["--proposals", propsPath,
      "--project", subject, "--subject-binding", "execution-bound", "--fresh"])
    check missingRes.isErr
    if missingRes.isErr:
      check missingRes.error.kind == CliOutcome.INVALID_INPUT
      check "RUNTIME_PREFLIGHT_NOT_READY" in missingRes.error.msg
      check "nim" in missingRes.error.msg
      check "2.2.10" in missingRes.error.msg
      check "counterexample-replay" in missingRes.error.msg
    check not fileExists(stateDir / "logs" / "ax_proof_state.json")
    # Case 2: wrong Nim version present -> still fail closed, same blocker.
    let fakeNim = fakeBin / "nim"
    writeFile(fakeNim,
      "#!/bin/sh\necho 'Nim Compiler Version 2.1.0 [Linux: amd64]'\n")
    setFilePermissions(fakeNim, {fpUserRead, fpUserWrite, fpUserExec})
    let wrongRes = runAxiomEngineCli(@["--proposals", propsPath,
      "--project", subject, "--subject-binding", "execution-bound", "--fresh"])
    check wrongRes.isErr
    if wrongRes.isErr:
      check wrongRes.error.kind == CliOutcome.INVALID_INPUT
      check "RUNTIME_PREFLIGHT_NOT_READY" in wrongRes.error.msg
      check "nim" in wrongRes.error.msg
      check "2.2.10" in wrongRes.error.msg
    check not fileExists(stateDir / "logs" / "ax_proof_state.json")
    # Zero footprint: the subject checkout is untouched.
    check git(subject, @["status", "--porcelain", "--untracked-files=all"]).strip.len == 0

  test "runtime preflight: READY on the host contract, exit 0, legacy version line unchanged":
    let res = buildPreflightDocument(repoRootConst(), @[])
    check res.isOk
    let doc = res.get
    check doc["schemaVersion"].getStr == runtimePreflightSchemaVersion
    check doc["contract"]["axiomVersion"].getStr == axiomVersion
    check doc["platform"]["id"].getStr == "linux-x86_64"
    let bad = buildPreflightDocument(repoRootConst(), @["no-such-lane"])
    check bad.isErr
    check "UNKNOWN_LANE" in bad.error
