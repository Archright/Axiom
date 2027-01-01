## Source-grounded width-law obligation/witness/replay slice (issue #1783).
##
## Proves the general capability slice without a per-defect lane:
##   - obligation + witness derived mechanically from the pinned source AST
##     (ticket benchmark + a second independent subject/property),
##   - harness generated from the signature/type declaration (no per-case
##     template id, no hardcoded field/witness constants),
##   - source-grounded replay sensitivity (pinned agrees, fixed disagrees /
##     no DISPROVED, mutated agrees),
##   - grounding classification (adopted overlay law vs normative spec),
##   - honest verdict/evidence semantics (model-level stays UNKNOWN, never
##     renders green PROVED).

import std/[unittest, os, osproc, strutils]
import core/results
import verification/symbolic_test_synth
import verification/certificate_verifier
import verification/counterexample_replay
import verification/extraction_agreement

const
  # The real toBytes shape from iftech/nim-libp2p@583f2c2e
  # libp2p/protocols/kademlia/protobuf.nim:177-187 (parse-only benchmark).
  RealTicketSource =
    "const ticketDomain = \"logos-service-discovery-ticket-v1\"\n" &
    "\n" &
    "type Ticket* {.proto2.} = object\n" &
    "  advertisement* {.fieldNumber: 1.}: Opt[seq[byte]]\n" &
    "  tInit* {.fieldNumber: 2, pint.}: Opt[UnixTimestamp]\n" &
    "  tMod* {.fieldNumber: 3, pint.}: Opt[UnixTimestamp]\n" &
    "  tWaitFor* {.fieldNumber: 4, ext.}: Opt[Duration]\n" &
    "  signature* {.fieldNumber: 5.}: Opt[seq[byte]]\n" &
    "\n" &
    "proc toBytes*(ticket: Ticket): seq[byte] {.raises: [], gcsafe.} =\n" &
    "  let ad = ticket.advertisement.get(@[])\n" &
    "  var buf = newSeqOfCap[byte](ticketDomain.len + 32 + 20)\n" &
    "  buf.add(ticketDomain.toBytes())\n" &
    "  buf.add(sha256.digest(ad).data)\n" &
    "  buf.add(@(toBytesBE(ticket.tInit.get(0).uint64)))\n" &
    "  buf.add(@(toBytesBE(ticket.tMod.get(0).uint64)))\n" &
    "  buf.add(@(toBytesBE(ticket.tWaitFor.get(ZeroDuration).seconds.uint32)))\n" &
    "  buf\n"

  # Replayable synthetic module carrying the same value-flow shape.
  TicketTruncatingSource =
    "import results, chronos\n" &
    "\n" &
    "type Ticket* = object\n" &
    "  advertisement*: Opt[seq[byte]]\n" &
    "  tInit*: Opt[int64]\n" &
    "  tMod*: Opt[int64]\n" &
    "  tWaitFor*: Opt[Duration]\n" &
    "\n" &
    "proc toBytes*(ticket: Ticket): seq[byte] =\n" &
    "  let w32 = ticket.tWaitFor.get(ZeroDuration).seconds.uint32\n" &
    "  result = @[]\n" &
    "  result.add(byte(w32 and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 8) and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 16) and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 24) and 0xff'u32))\n"

  # Width-preserving fixed form modeled on upstream 4d13678f3: the semantic
  # seconds value is widened to uint64 first, the low word is serialised, and
  # the upper word is appended only when nonzero. The field value no longer
  # flows directly into a narrowing conversion.
  TicketFixedSource =
    "import results, chronos\n" &
    "\n" &
    "type Ticket* = object\n" &
    "  advertisement*: Opt[seq[byte]]\n" &
    "  tInit*: Opt[int64]\n" &
    "  tMod*: Opt[int64]\n" &
    "  tWaitFor*: Opt[Duration]\n" &
    "\n" &
    "proc toBytes*(ticket: Ticket): seq[byte] =\n" &
    "  let waitSeconds = ticket.tWaitFor.get(ZeroDuration).seconds.uint64\n" &
    "  let waitHigh = waitSeconds shr 32\n" &
    "  let w32 = waitSeconds.uint32\n" &
    "  result = @[]\n" &
    "  result.add(byte(w32 and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 8) and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 16) and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 24) and 0xff'u32))\n" &
    "  if waitHigh != 0:\n" &
    "    result.add(byte(waitHigh and 0xff))\n"

  # Semantically irrelevant mutation of the truncating source: still collides.
  TicketMutatedSource =
    "import results, chronos\n" &
    "\n" &
    "type Ticket* = object\n" &
    "  advertisement*: Opt[seq[byte]]\n" &
    "  tInit*: Opt[int64]\n" &
    "  tMod*: Opt[int64]\n" &
    "  tWaitFor*: Opt[Duration]\n" &
    "\n" &
    "proc toBytes*(ticket: Ticket): seq[byte] =\n" &
    "  let w32 = ticket.tWaitFor.get(ZeroDuration).seconds.uint32\n" &
    "  result = @[byte(0)]\n" &
    "  result.add(byte(w32 and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 8) and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 16) and 0xff'u32))\n" &
    "  result.add(byte((w32 shr 24) and 0xff'u32))\n"

  # Second independent subject/property (no Ticket, no uint32, no wait).
  PortTruncatingSource =
    "type Peer* = object\n" &
    "  id*: int64\n" &
    "  port*: int64\n" &
    "\n" &
    "proc encodePort*(peer: Peer): seq[byte] =\n" &
    "  let p16 = peer.port.uint16\n" &
    "  result = @[]\n" &
    "  result.add(byte(p16 and 0xff'u16))\n" &
    "  result.add(byte((p16 shr 8) and 0xff'u16))\n"

  PortFixedSource =
    "type Peer* = object\n" &
    "  id*: int64\n" &
    "  port*: int64\n" &
    "\n" &
    "proc encodePort*(peer: Peer): seq[byte] =\n" &
    "  let p16 = peer.port.uint16\n" &
    "  let hi = (peer.port shr 16) and 0xff'i64\n" &
    "  result = @[]\n" &
    "  result.add(byte(p16 and 0xff'u16))\n" &
    "  result.add(byte((p16 shr 8) and 0xff'u16))\n" &
    "  if hi != 0:\n" &
    "    result.add(byte(hi))\n"

  ResultsShell =
    "type Opt*[T] = object\n" &
    "  has: bool\n" &
    "  val: T\n" &
    "\n" &
    "proc some*[T](O: type Opt, v: T): Opt[T] =\n" &
    "  Opt[T](has: true, val: v)\n" &
    "\n" &
    "proc get*[T](o: Opt[T], default: T): T =\n" &
    "  if o.has: o.val else: default\n"

  ChronosShell =
    "type Duration* = object\n" &
    "  ns: int64\n" &
    "\n" &
    "const ZeroDuration* = Duration(ns: 0)\n" &
    "proc seconds*(v: int64): Duration =\n" &
    "  Duration(ns: v * 1_000_000_000'i64)\n" &
    "proc seconds*(d: Duration): int64 =\n" &
    "  d.ns div 1_000_000_000'i64\n"

proc writeSubject(dirName, moduleRelPath, source: string;
                  withShells: bool): string =
  let root = getTempDir() / dirName
  if dirExists(root): removeDir(root)
  let modulePath = root / moduleRelPath
  createDir(modulePath.parentDir())
  writeFile(modulePath, source)
  if withShells:
    writeFile(root / "results.nim", ResultsShell)
    writeFile(root / "chronos.nim", ChronosShell)
  discard execCmdEx("git -C \"" & root & "\" init -q",
                    options = {poStdErrToStdOut, poUsePath})
  discard execCmdEx("git -C \"" & root & "\" add -A",
                    options = {poStdErrToStdOut, poUsePath})
  discard execCmdEx("git -C \"" & root & "\" -c user.name=ax " &
    "-c user.email=ax@test commit -q -m init",
    options = {poStdErrToStdOut, poUsePath})
  root

proc adoptedOverlayGrounding(): SpecGrounding =
  classifySpecGrounding(SpecGroundingInput(
    normativeClause: true,
    normativeRequiresPreservation: false,
    normativeWireWidthBits: 32,
    normativeProvenance: "Logos Service Discovery spec: t_wait_for is uint32",
    adoptedOverlayPresent: true,
    adoptedOverlayProvenance:
      "Axiom overlay SPEC-LIBP2P-TICKET-WAIT injectivity law")).value

suite "source-grounded width-law synthesis":
  test "ticket benchmark: obligation and witness derive from real source AST":
    let res = analyzeSourceWidthLaw(RealTicketSource, "toBytes", "tWaitFor")
    check res.ok
    let ob = res.value
    check ob.subjectFunction == "toBytes"
    check ob.paramName == "ticket"
    check ob.paramType == "Ticket"
    check ob.fieldName == "tWaitFor"
    check ob.fieldType == "Opt[Duration]"
    check ob.accessorChain == @["get", "seconds"]
    check ob.narrowingWidthBits == 32
    check ob.witnessHigh == 4294967296'i64
    check ob.witnessZero == 0'i64

  test "second independent subject: uint16 narrowing derives its own witness":
    let res = analyzeSourceWidthLaw(PortTruncatingSource, "encodePort", "port")
    check res.ok
    let ob = res.value
    check ob.paramType == "Peer"
    check ob.fieldType == "int64"
    check ob.accessorChain.len == 0
    check ob.narrowingWidthBits == 16
    check ob.witnessHigh == 65536'i64
    check ob.witnessZero == 0'i64

  test "fail-closed reasons are named; no constructed model is substituted":
    let missing = analyzeSourceWidthLaw(RealTicketSource, "noSuchFn", "tWaitFor")
    check not missing.ok
    check missing.err.startsWith("UNSUPPORTED_SUBJECT:function not found")
    let noField = analyzeSourceWidthLaw(RealTicketSource, "toBytes", "noField")
    check not noField.ok
    check noField.err.startsWith("UNSUPPORTED_SUBJECT:field declaration not found")
    let parseBad = analyzeSourceWidthLaw("", "toBytes", "x")
    check not parseBad.ok
    check parseBad.err.startsWith("UNSUPPORTED_AST:")
    let broken = analyzeSourceWidthLaw("type T = object\n  x: int\n", "toBytes", "x")
    check not broken.ok
    check broken.err.startsWith("UNSUPPORTED_SUBJECT:function not found")
    check unsupportedAstReason("ckBracket") ==
      "UNSUPPORTED_AST:ckBracket outside the certified-subset wire set (fail-closed)"

  test "fixed source with no field-rooted narrowing is NO_OBLIGATION, not a hit":
    let fixed = analyzeSourceWidthLaw(TicketFixedSource, "toBytes", "tWaitFor")
    check not fixed.ok
    check fixed.err.startsWith("NO_OBLIGATION:no narrowing conversion")
    let fixedPort = analyzeSourceWidthLaw(PortFixedSource, "encodePort", "port")
    check fixedPort.ok
    check fixedPort.value.narrowingWidthBits == 16
    let noFieldUse = analyzeSourceWidthLaw(
      "type T* = object\n  x*: int\n\nproc f*(t: T): int =\n  t.x + 1\n",
      "f", "x")
    check not noFieldUse.ok
    check noFieldUse.err.startsWith("NO_OBLIGATION:no narrowing conversion")

  test "harness is rendered from signature/type declaration, not a template id":
    let ob = analyzeSourceWidthLaw(RealTicketSource, "toBytes", "tWaitFor").value
    let h = renderGroundedReplayHarness(ob, "protobuf")
    check h.ok
    check h.value.contains("include protobuf\n")
    check h.value.contains("default(Ticket)")
    check h.value.contains("axInputHigh.tWaitFor = Opt.some(axWitnessHigh.seconds)")
    check h.value.contains("let axWitnessHigh = 4294967296'i64")
    check h.value.contains("axOutHigh == axOutZero")
    let ob2 = analyzeSourceWidthLaw(PortTruncatingSource, "encodePort", "port").value
    let h2 = renderGroundedReplayHarness(ob2, "port_mod")
    check h2.ok
    check h2.value.contains("include port_mod\n")
    check h2.value.contains("default(Peer)")
    check h2.value.contains("axInputHigh.port = axWitnessHigh")
    check h2.value.contains("let axWitnessHigh = 65536'i64")
    check not h2.value.contains("Ticket")
    var bad = ob
    bad.fieldName = "not an identifier"
    let hb = renderGroundedReplayHarness(bad, "protobuf")
    check not hb.ok

  test "spec grounding: adopted overlay mismatch vs normative contradiction":
    let ticket = adoptedOverlayGrounding()
    check ticket.classification == sgcAdoptedOverlayMismatch
    check ticket.adoptedLawMismatch
    check not ticket.normativeContradiction
    check ticket.normativeConformant
    let normative = classifySpecGrounding(SpecGroundingInput(
      normativeClause: true, normativeRequiresPreservation: true,
      normativeProvenance: "spec clause requires injective signing input")).value
    check normative.classification == sgcNormativeSpecContradiction
    check normative.normativeContradiction
    let silent = classifySpecGrounding(SpecGroundingInput()).value
    check silent.classification == sgcSpecSilent
    let noProv = classifySpecGrounding(SpecGroundingInput(
      adoptedOverlayPresent: true, adoptedOverlayProvenance: "  "))
    check not noProv.ok
    let noProvNorm = classifySpecGrounding(SpecGroundingInput(
      normativeClause: true, normativeRequiresPreservation: true))
    check not noProvNorm.ok

  test "honest verdicts: model-level replay stays UNKNOWN, never green PROVED":
    let ticket = adoptedOverlayGrounding()
    let model = decideGroundedVerdict(ticket, true, true, gvUnknown)
    check model.verdict == gvDisproved
    check model.tier == gctModelLevelReplay
    check model.proofValidity == "UNKNOWN [not-lean-kernel]"
    let rendered = renderGroundedVerdict(model)
    check rendered.startsWith("DISPROVED (model-level replay; proofValidity=UNKNOWN")
    check not rendered.startsWith("PROVED")
    let unknown = decideGroundedVerdict(ticket, false, false, gvUnknown)
    check unknown.verdict == gvUnknown
    check not renderGroundedVerdict(unknown).startsWith("PROVED")
    let conformant = classifySpecGrounding(SpecGroundingInput(
      normativeClause: true, normativeRequiresPreservation: false,
      normativeWireWidthBits: 32,
      normativeProvenance: "normative wire is uint32")).value
    let conformantVerdict = decideGroundedVerdict(conformant, true, true, gvUnknown)
    check conformantVerdict.verdict == gvUnknown
    let kernel = decideGroundedVerdict(ticket, false, false, gvProved)
    check kernel.tier == gctLeanKernel
    check renderGroundedVerdict(kernel) == "PROVED"

suite "source-grounded width-law replay sensitivity":
  test "ticket case: pinned agrees, fixed disagrees (no DISPROVED), mutated agrees":
    putEnv("AXIOM_STATE_DIR", getTempDir() / "ax_grounded_ticket_state")
    let rel = "libp2p/protocols/kademlia/protobuf.nim"
    let pinnedRoot = writeSubject("ax_grounded_ticket_pinned", rel,
      TicketTruncatingSource, true)
    let fixedRoot = writeSubject("ax_grounded_ticket_fixed", rel,
      TicketFixedSource, true)
    let mutatedRoot = writeSubject("ax_grounded_ticket_mutated", rel,
      TicketMutatedSource, true)
    let grounding = adoptedOverlayGrounding()
    let rep = runGroundedWidthLawSensitivity(
      pinnedRoot, rel, fixedRoot, rel, "toBytes", "tWaitFor",
      grounding, grounding, mutatedRoot = mutatedRoot, mutatedSourcePath = rel)
    check rep.sensitive
    check rep.pinned.record.verdict == rvAgree
    check rep.pinned.report.verdict == gvDisproved
    check rep.pinned.report.tier == gctModelLevelReplay
    check rep.pinned.report.proofValidity == "UNKNOWN [not-lean-kernel]"
    check rep.fixed.record.verdict == rvDisagree
    check rep.fixed.report.verdict == gvUnknown
    check rep.mutated.record.verdict == rvAgree

  test "second independent subject: uint16 port encoding replays and is sensitive":
    putEnv("AXIOM_STATE_DIR", getTempDir() / "ax_grounded_port_state")
    let rel = "port_mod.nim"
    let pinnedRoot = writeSubject("ax_grounded_port_pinned", rel,
      PortTruncatingSource, false)
    let fixedRoot = writeSubject("ax_grounded_port_fixed", rel,
      PortFixedSource, false)
    let grounding = adoptedOverlayGrounding()
    let rep = runGroundedWidthLawSensitivity(
      pinnedRoot, rel, fixedRoot, rel, "encodePort", "port",
      grounding, grounding)
    check rep.sensitive
    check rep.pinned.record.verdict == rvAgree
    check rep.pinned.report.verdict == gvDisproved
    check rep.fixed.record.verdict == rvDisagree
    check rep.fixed.report.verdict == gvUnknown

  test "negative control: identical fixed source is not sensitive":
    putEnv("AXIOM_STATE_DIR", getTempDir() / "ax_grounded_neg_state")
    let rel = "port_mod_neg.nim"
    let pinnedRoot = writeSubject("ax_grounded_port_neg", rel,
      PortTruncatingSource, false)
    let grounding = adoptedOverlayGrounding()
    let rep = runGroundedWidthLawSensitivity(
      pinnedRoot, rel, pinnedRoot, rel, "encodePort", "port",
      grounding, grounding)
    check not rep.sensitive
    check rep.pinned.record.verdict == rvAgree
    check rep.fixed.record.verdict == rvAgree
    check rep.fixed.report.verdict == gvDisproved
