## Rust extraction-bounded claim gate tests (feat/rust-subject-v1, Phase 2-E).
##
## Contract under test (src/verification/rust_obligation_render.nim +
## the cert_writer mint gate):
##   1. Template family (pure) — the closed renderer family classifies;
##      free-composed sources (foreign tactic, extra declaration, sorry) do
##      NOT classify and are refused by the gate.
##   2. Co-binding (pure) — templateHash / rustCanonicalDigest↔irHash /
##      obligationDigest / proposition↔source must all co-bind; any single
##      tamper is refused with the precise reason.
##   3. Extractor identity (measured) — the recorded identity must equal the
##      CURRENT pinned reference-extractor identity at mint; a forged or
##      swapped one is refused (kernel_acceptance_authority.nim mint-time
##      fingerprint refusal pattern).
##   4. Mint time (real Lean kernel, skipped when lake is absent): a faithful
##      claim mints through the EXISTING writer; forged claims are refused
##      BEFORE any certificate is written.

import std/[json, os, options, strutils, unittest]

import cli/rust_lane_cli
import core/crypto/hash_kernel
import core/results
import core/trusted/axiom_ir
import core/trusted/axiom_ir_helpers
import core/trusted/assurance_profile
import core/trusted/claim_authority
import core/trusted/rust_canonical
import core/trusted/semantic_profile
import verification/cert_writer
import verification/llbc_to_canonical
import verification/obligation/canonical_verification
import verification/obligation/kernel_acceptance_authority
import verification/obligation/lean_evidence
import verification/obligation/lean_kernel_boundary
import verification/rust_obligation_render
import verification/rust_rust_pipeline

const ProbePath = "/tmp/axiom-rust-probe/axiom_rust_probe.llbc"

let probePresent = fileExists(ProbePath)
let lakePresent = findExe("lake").len > 0
proc renderTestRepoRoot(): string =
  absolutePath("../..", currentSourcePath().parentDir)
let leanProjectBuilt = fileExists(renderTestRepoRoot() / "proofs" / ".lake" /
  "build" / "lib" / "lean" / "IR" / "RustReferenceExtractor.olean")

if not probePresent:
  echo "SKIP: real probe not found at " & ProbePath &
    " — probe-dependent suites skip (explicit skip, not a failure)"
if not lakePresent:
  echo "SKIP: lake not on PATH — mint-time suite skips (explicit skip, not a failure)"

proc claimFor(leanSource, canonicalDigest: string): RustBoundedClaim =
  ## The claim the real lane measures for (leanSource, canonicalDigest) —
  ## the gate input assembled exactly as rust_rust_pipeline assembles it.
  let proposition = rustPropositionFromSource(leanSource)
  RustBoundedClaim(
    templateHash: rustTemplateSkeletonHash(leanSource),
    rustCanonicalDigest: canonicalDigest,
    obligationDigest: sha256Hex(
      canonicalDigest & "|" & proposition & "|" & leanSource),
    extractorIdentity: rustExtractorIdentityDigest())

# ─── Suite 1: closed template family + pure gate refusals (always runs) ─────

const FamilySource = """def add_u8 : Int → Int → Int :=
  fun a b => (a + b)

theorem add_u8_post :
  ∀ (a : Int) (b : Int), ((0 ≤ a) ∧ (a < 256)) → ((a + b) < 256) → ((add_u8 a b) = (a + b)) := by
  intro a b h0 h1
  unfold add_u8
  omega
"""

const FamilyIrHash = "8fd2dae5215d11192e40e753a5e917bc4c8504abfedf2328f98fa409f218fc87"

suite "rust_obligation_render — closed template family (pure)":

  test "the family source classifies; its skeleton hash is an allowlist member":
    let skeleton = rustTemplateSkeleton(FamilySource)
    check skeleton == "def;fun;thm;prop;intro;unfold;omega"
    let h = rustTemplateSkeletonHash(FamilySource)
    check h.len == 64
    check h in rustBoundedTemplateFamilyHashes()
    check rustBoundedTemplateFamilyHashes().len == 10
    check rustTemplateInFamily(FamilySource)

  test "free-composed sources do NOT classify into the family":
    # a foreign closing tactic
    let simp = FamilySource.replace("  omega\n", "  simp\n")
    check rustTemplateSkeleton(simp) == ""
    check not rustTemplateInFamily(simp)
    # an extra declaration
    let extra = FamilySource & "\ntheorem smuggled : True := by trivial\n"
    check rustTemplateSkeleton(extra) == ""
    # a sorry
    let sorry = FamilySource & "  sorry\n"
    check rustTemplateSkeleton(sorry) == ""
    # an axiom line
    let axiom = "axiom smuggled_ax : False\n" & FamilySource
    check rustTemplateSkeleton(axiom) == ""
    # a renamed theorem (must be <def>_post)
    let renamed = FamilySource.replace("theorem add_u8_post :",
                                       "theorem add_u8_other :")
    check rustTemplateSkeleton(renamed) == ""

  test "proposition extraction round-trips the family source":
    check rustPropositionFromSource(FamilySource).contains(
      "(add_u8 a b) = (a + b)")
    check rustPropositionFromSource("def x : Int → Int :=\n") == ""

  test "bounded claim co-binds when every field is faithful":
    let claim = claimFor(FamilySource, FamilyIrHash)
    check rustBoundedClaimRefusal(claim, FamilyIrHash,
      rustPropositionFromSource(FamilySource), FamilySource) == ""

  test "free-composed proposition (template mismatch) is refused":
    let claim = claimFor(FamilySource, FamilyIrHash)
    let simp = FamilySource.replace("  omega\n", "  simp\n")
    check rustBoundedClaimRefusal(claim, FamilyIrHash,
      rustPropositionFromSource(FamilySource), simp)
      .contains("closed renderer template family")

  test "tampered proposition is refused (proposition ↔ source co-bind)":
    let claim = claimFor(FamilySource, FamilyIrHash)
    check rustBoundedClaimRefusal(claim, FamilyIrHash,
      "(assert true)", FamilySource)
      .contains("does not match the accepted source's proposition")

  test "wrong templateHash is refused":
    var claim = claimFor(FamilySource, FamilyIrHash)
    claim.templateHash = sha256Hex("tampered")
    check rustBoundedClaimRefusal(claim, FamilyIrHash,
      rustPropositionFromSource(FamilySource), FamilySource)
      .contains("templateHash does not match")

  test "mismatched RustCanonical digest is refused (claim ↔ irHash co-bind)":
    let claim = claimFor(FamilySource, FamilyIrHash)
    check rustBoundedClaimRefusal(claim, sha256Hex("other-extraction"),
      rustPropositionFromSource(FamilySource), FamilySource)
      .contains("rustCanonicalDigest != certificate irHash")

  test "mismatched obligation digest is refused":
    var claim = claimFor(FamilySource, FamilyIrHash)
    claim.obligationDigest = sha256Hex("tampered")
    check rustBoundedClaimRefusal(claim, FamilyIrHash,
      rustPropositionFromSource(FamilySource), FamilySource)
      .contains("obligationDigest does not co-bind")

suite "rust_obligation_render — extractor identity (measured)":

  test "the current pinned identity is measured and admits itself":
    let current = rustExtractorIdentityDigest()
    check current.startsWith("pinned|")
    check current.len == "pinned|".len + 64
    check rustExtractorIdentityRefusal(current) == ""

  test "a forged / overridden extractor identity is refused at mint":
    check rustExtractorIdentityRefusal(
      "pinned|" & sha256Hex("forged-extractor"))
      .contains("extractor identity mismatch")
    check rustExtractorIdentityRefusal("").contains("not recorded")

# ─── Suite 1b: zero-parameter const family (issue #1731) ────────────────────

proc zeroParamConstCanonical(name: string; value: int64): RustCanonical =
  RustCanonical(
    modulePath: "rustls::x509",
    sourceIdentity: "rustls/src/x509.rs:48:0-48:34",
    funcName: name,
    returnPlace: "_0",
    failureMode: rfmNoneObserved,
    params: @[],
    retType: rustU8Type(),
    body: @[
      RustStmt(kind: rskStorageLive, place: "_0"),
      RustStmt(kind: rskAssign, dest: "_0", rvalue: RustRvalue(
        kind: rrvUse, operand: RustOperand(kind: ropConstant, value: value,
                                           ty: rustU8Type()))),
      RustStmt(kind: rskReturn)])

suite "rust_obligation_render — zero-parameter const family (issue #1731)":

  let digest = sha256Hex("issue-1731-zero-param-const")
  let canonical = zeroParamConstCanonical("DER_SEQUENCE_TAG", 48)
  let specTrue = irEq(irVar("result", irTypeBitVec64()), irLit(48))
  let specFalse = irEq(irVar("result", irTypeBitVec64()), irLit(0))

  test "zero-parameter const renders the closed zeroBody template":
    let r = renderRustObligationLean(canonical, digest, specTrue)
    check r.ok
    check r.leanSource.contains("def DER_SEQUENCE_TAG : Int :=\n  48\n")
    check r.proposition == "(DER_SEQUENCE_TAG = 48)"
    check rustTemplateSkeleton(r.leanSource) ==
      "def;zeroBody;thm;prop;unfold;omega"
    check r.templateHash in rustBoundedTemplateFamilyHashes()
    check rustTemplateInFamily(r.leanSource)
    check rustPropositionFromSource(r.leanSource) == r.proposition
    let claim = claimFor(r.leanSource, digest)
    check claim.templateHash == r.templateHash
    check rustBoundedClaimRefusal(claim, digest, r.proposition,
                                  r.leanSource) == ""
    check rustKernelClaim(canonical, specTrue).isSome
    let disproof = rustDisproofClaim(canonical, specFalse)
    check disproof.isSome
    check disproof.get().outcome == clDisproved

  test "zero-parameter template without a def reference has no unfold":
    let specClosed = irEq(irLit(48), irLit(48))
    let r = renderRustObligationLean(canonical, digest, specClosed)
    check r.ok
    check not r.leanSource.contains("unfold")
    check rustTemplateSkeleton(r.leanSource) == "def;zeroBody;thm;prop;omega"
    check rustTemplateInFamily(r.leanSource)

  test "zero-parameter extra line stays outside the template family":
    let good = renderRustObligationLean(canonical, digest, specTrue)
    check good.ok
    let smuggled = good.leanSource.replace("\n  48\n", "\n  48\n  49\n")
    check rustTemplateSkeleton(smuggled) == ""
    check not rustTemplateInFamily(smuggled)

  test "zero-parameter kernel check: true const post accepted, false declined":
    if not lakePresent:
      echo "  SKIP: lake not on PATH (zero-param kernel check skipped)"
    else:
      let okRender = renderRustObligationLean(canonical, digest, specTrue)
      check okRender.ok
      let okCheck = canonicalLeanKernelCheck(okRender.leanSource,
                                             timeoutMs = 120_000)
      check okCheck.isOk
      let badRender = renderRustObligationLean(canonical, digest, specFalse)
      check badRender.ok
      let badCheck = canonicalLeanKernelCheck(badRender.leanSource,
                                              timeoutMs = 120_000)
      check badCheck.isErr

# ─── Suite 2: renderer on the real probe canonical (probe-guarded) ──────────

if probePresent:
  suite "rust_obligation_render — renderer over the real canonical":

    let f = parseLlbcFile(ProbePath)
    let produced = llbcFunctionToCanonical(f.root, "add_u8")
    let digest = sha256Hex("phase2e-unit-extraction-digest")
    let specAdd = irEq(irVar("result", irTypeBitVec64()),
                       irAdd(irVar("a", irTypeBitVec64()),
                             irVar("b", irTypeBitVec64())))

    test "add_u8 renders the closed family with two-origin width conditions":
      check produced.ok
      let r = renderRustObligationLean(produced.canonical, digest, specAdd)
      check r.ok
      check r.leanSource.contains("def add_u8 : Int → Int → Int :=")
      check r.leanSource.contains("theorem add_u8_post :")
      check r.leanSource.contains("((0 ≤ a) ∧ (a < 256))")   # aoTypeDerived
      check r.leanSource.contains("((a + b) < 256)")          # aoCallerObligation
      check r.leanSource.endsWith("  unfold add_u8\n  omega\n")
      check r.templateHash in rustBoundedTemplateFamilyHashes()
      check rustPropositionFromSource(r.leanSource) == r.proposition
      check r.obligationDigest ==
        sha256Hex(digest & "|" & r.proposition & "|" & r.leanSource)
      check r.obligationId.len == 64
      # the two origins are distinct in the obligation identity payload
      check r.leanSource.count("(a + b) < 256") == 1

    test "a free-variable postcondition is refused (closed family, fail-closed)":
      let r = renderRustObligationLean(produced.canonical, digest,
        irEq(irVar("result", irTypeBitVec64()),
             irVar("zzz", irTypeBitVec64())))
      check not r.ok
      check r.reason.contains("bounded rendering subset")

    test "a non-64-hex canonical digest is refused":
      let r = renderRustObligationLean(produced.canonical, "short", specAdd)
      check not r.ok
      check r.reason.contains("SHA256 hex digest")

# ─── Suite 3: mint-time gate through the EXISTING writer (kernel-guarded) ───

if probePresent and lakePresent:
  suite "rust bounded-claim gate — mint time through cert_writer (real kernel)":

    let f = parseLlbcFile(ProbePath)
    let produced = llbcFunctionToCanonical(f.root, "add_u8")
    let myIrHash = sha256Hex("phase2e-mint-extraction-digest")
    let specAdd = irEq(irVar("result", irTypeBitVec64()),
                       irAdd(irVar("a", irTypeBitVec64()),
                             irVar("b", irTypeBitVec64())))
    let rendered = renderRustObligationLean(produced.canonical, myIrHash,
                                            specAdd)

    proc buildEvidence(): tuple[ok: bool; cle: CanonicalLeanEvidence] =
      ## ONE real kernel acceptance binds receipt → KAA → CLE (the existing
      ## authority chain, public entry points only). The CLE is a pure value:
      ## it is built once and re-offered to every mint in this suite.
      let kernelResult = canonicalLeanKernelCheck(rendered.leanSource,
                                                  timeoutMs = 120_000)
      check kernelResult.isOk
      if not kernelResult.isOk: return
      let receipt = kernelResult.get()
      var axioms: seq[string] = @[]
      try:
        let probeSource = rendered.leanSource & "\n#print axioms " &
          receipt.receiptTheoremIdentity & "\n"
        let (probeOutput, _) = runLeanProbe(probeSource, "_axioms", 120_000)
        axioms = parseAxiomProfile(probeOutput)
      except CatchableError:
        discard # axiom:best-effort(ioboundary catch) observational probe only
      let kaaResult = bindReceipt(receipt, axioms,
        scanSorryMarkers(rendered.leanSource,
                         receipt.receiptKernelObservation))
      check kaaResult.isOk
      if not kaaResult.isOk: return
      let contractDigest = rustLaneExecutionContractDigest(
        sha256Hex(rendered.leanSource))
      let cle = newCanonicalLeanEvidence(
        obligationId = rendered.obligationId,
        proposition = rendered.proposition,
        leanSource = rendered.leanSource,
        kaa = kaaResult.get(),
        toolchainFingerprint = receipt.receiptToolchainFingerprint,
        executionContractDigest = contractDigest)
      check cle.isOk
      if not cle.isOk: return
      (ok: true, cle: cle.get())

    proc mintWith(claim: RustBoundedClaim; proposition: string;
                  cle: CanonicalLeanEvidence):
        tuple[ok: bool; emitted: bool; log: string] =
      var logLines: seq[string] = @[]
      let certDir = getTempDir() / ("ax_rust_gate_" & $getCurrentProcessId() &
        "_" & claim.obligationDigest[0 ..< 8])
      createDir(certDir)
      let okWrite = writeCertificateFromUapResult(
        certDir, "subject.rs", "add_u8",
        "pub fn add_u8(a: u8, b: u8) -> u8 { a + b }",
        leanKernelVerified = false,
        smtlib2 = "",
        solverStatus = "",
        logLines = logLines,
        irHash = myIrHash,
        leanProposition = proposition,
        kaa = some(cle.kaa),
        evidence = some(cle),
        rustBoundedClaim = some(claim))
      let emitted = fileExists(certDir / (myIrHash & ".json"))
      check (not okWrite) or emitted   # a written result always emitted a file
      if okWrite:
        # the honest success shape (lexicon reason, kernel from the KAA)
        let cert = parseFile(certDir / (myIrHash & ".json"))
        check cert["status"].getStr() == "certLeanVerified"
        check cert["reason"].getStr() == "uap-lean-verified"
        check cert["kernel"].getBool() == true
      try:
        removeDir(certDir)
      except CatchableError:
        discard # axiom:best-effort(ioboundary catch) temp cleanup
      (ok: okWrite, emitted: emitted, log: logLines.join("\n"))

    test "faithful claim MINTS through the existing writer (accept case)":
      check rendered.ok
      let built = buildEvidence()
      check built.ok
      let r = mintWith(claimFor(rendered.leanSource, myIrHash),
                       rendered.proposition, built.cle)
      check r.ok
      check r.emitted

    test "forged extractor identity → refused BEFORE any certificate is written":
      check rendered.ok
      let built = buildEvidence()
      check built.ok
      var claim = claimFor(rendered.leanSource, myIrHash)
      claim.extractorIdentity = "pinned|" & sha256Hex("forged-extractor")
      let r = mintWith(claim, rendered.proposition, built.cle)
      check not r.ok
      check not r.emitted
      check r.log.contains("Rust bounded-claim gate refused issuance")
      check r.log.contains("extractor identity mismatch")

    test "free-composed proposition at mint → refused (co-binding)":
      check rendered.ok
      let built = buildEvidence()
      check built.ok
      let r = mintWith(claimFor(rendered.leanSource, myIrHash),
                       "(assert true)", built.cle)
      check not r.ok
      check not r.emitted
      check r.log.contains("Rust bounded-claim gate refused issuance")
      check r.log.contains("does not match the accepted source's proposition")

suite "rust_obligation_render - kernel-accepted claim derivation (#1174)":

  proc fixtureRepoRoot(): string =
    absolutePath("../..", currentSourcePath().parentDir)

  let guardProbe = fixtureRepoRoot() / "tests" / "fixtures" / "rust" /
    "axiom_guard_probe" / "axiom_guard_probe.llbc"
  let guardRoot = parseLlbcFile(guardProbe).root
  let offsetCanonical = llbcFunctionToCanonical(guardRoot, "offset").canonical
  let offsetSpec = irEq(irVar("result", irTypeBitVec64()),
    irAdd(irVar("a", irTypeBitVec64()), irVar("b", irTypeBitVec64())))

  test "kernel-accepted canonical derives one deterministic clProved kernel claim":
    let claimOpt = rustKernelClaim(offsetCanonical, offsetSpec)
    check claimOpt.isSome
    let claim = claimOpt.get()
    check claim.subjectId == "offset"
    check claim.outcome == clProved
    check claim.assurance.kernelChecking
    check claim.assurance.translationTrust
    check claim.assurance.specificationAuthority
    check not claim.assurance.solverEvidence
    check not claim.assurance.replayability
    check claim.claimId.len == 64
    check claim.specificationId.len == 64
    check claim.policyId == "apV1"
    check claim.obligationId == "obl:" & SemanticProfileV1Hash
    let again = rustKernelClaim(offsetCanonical, offsetSpec)
    check again.isSome
    check again.get().claimId == claim.claimId

  test "nil postcondition, malformed canonical, or dropped params with a " &
      "param-dependent body returns none":
    check rustKernelClaim(offsetCanonical, nil).isNone
    var unnamed = offsetCanonical
    unnamed.funcName = ""
    check rustKernelClaim(unnamed, offsetSpec).isNone
    # v2.13 (issue #1731): a WELL-FORMED zero-parameter canonical derives a
    # claim (see the zero-parameter const suite); dropping the params while
    # the body still reads them fails the derivation and stays none.
    var noParams = offsetCanonical
    noParams.params = @[]
    check rustKernelClaim(noParams, offsetSpec).isNone
    var truncated = offsetCanonical
    truncated.body = truncated.body[0 ..< truncated.body.len - 1]
    check rustKernelClaim(truncated, offsetSpec).isNone

  test "replay-confirmed disproof derives one deterministic clDisproved claim " &
      "on the same specification as the kernel claim":
    let kernelOpt = rustKernelClaim(offsetCanonical, offsetSpec)
    check kernelOpt.isSome
    let claimOpt = rustDisproofClaim(offsetCanonical, offsetSpec)
    check claimOpt.isSome
    let claim = claimOpt.get()
    check claim.subjectId == "offset"
    check claim.outcome == clDisproved
    check claim.assurance.solverEvidence
    check claim.assurance.translationTrust
    check claim.assurance.specificationAuthority
    check not claim.assurance.kernelChecking
    check not claim.assurance.replayability
    check claim.claimId.len == 64
    check claim.specificationId.len == 64
    check claim.policyId == "apV1"
    check claim.obligationId == "obl:" & SemanticProfileV1Hash
    # one obligation, two outcomes: same specification artifact, distinct claim
    check claim.specificationId == kernelOpt.get().specificationId
    check claim.claimId != kernelOpt.get().claimId
    let again = rustDisproofClaim(offsetCanonical, offsetSpec)
    check again.isSome
    check again.get().claimId == claim.claimId

  test "disproof claim: nil postcondition, malformed canonical, or dropped " &
      "params with a param-dependent body returns none":
    check rustDisproofClaim(offsetCanonical, nil).isNone
    var unnamed = offsetCanonical
    unnamed.funcName = ""
    check rustDisproofClaim(unnamed, offsetSpec).isNone
    var noParams = offsetCanonical
    noParams.params = @[]
    check rustDisproofClaim(noParams, offsetSpec).isNone
    var truncated = offsetCanonical
    truncated.body = truncated.body[0 ..< truncated.body.len - 1]
    check rustDisproofClaim(truncated, offsetSpec).isNone


# ─── issue #1731: typed field-selector binder + kernel controls (v2.21) ────

suite "rust_obligation_render — typed field-selector binder (issue #1731)":

  proc fieldSelIdentity(fieldName = "processed"; fieldIdx = 1;
                        scalar = "U64"; owner = "synth::State"):
      RustFieldReadIdentity =
    let fieldTy = if scalar == "Bool": rustBoolType() else: rustU64Type()
    RustFieldReadIdentity(
      ownerType: rustAdtType(owner),
      receiverType: rustRefType("&" & owner),
      ownerAdtId: 0,
      fieldName: fieldName,
      fieldPath: @[fieldIdx],
      fieldType: fieldTy)

  proc fieldSelCanonical(fieldName = "processed"; fieldIdx = 1;
                         scalar = "U64"; owner = "synth::State"): RustCanonical =
    let refTy = rustRefType("&" & owner)
    let retTy = if scalar == "Bool": rustBoolType() else: rustU64Type()
    RustCanonical(
      modulePath: "synth",
      sourceIdentity: "issue-1731-typed-field-read",
      funcName: "read_field",
      returnPlace: "_0",
      failureMode: rfmNoneObserved,
      params: @[RustParam(name: "self", ty: refTy)],
      retType: retTy,
      body: @[
        RustStmt(kind: rskAssign, dest: "_0",
          rvalue: RustRvalue(kind: rrvFieldRead,
            fieldReadOperand: RustOperand(kind: ropCopy, place: "self"),
            fieldReadIdentity: fieldSelIdentity(fieldName, fieldIdx, scalar,
              owner),
            fieldReadRetType: retTy)),
        RustStmt(kind: rskReturn)])

  let digest = sha256Hex("issue-1731-typed-field-read-render")
  let canonical = fieldSelCanonical()
  let env = @[(name: "self", ty: canonical.params[0].ty)]
  let admitted = specAdmittedFieldReads(canonical)
  let selKey = "fieldSel|synth::State|processed"
  let binder = "fieldSel_synth__State_processed"
  let readTerm = irCall(selKey, @[irVar("self", irTypeBitVec64())],
                        irTypeBitVec64())
  let specEq = irEq(irVar("result", irTypeBitVec64()), readTerm)
  let otherKey = "fieldSel|synth::State|head"
  let otherTerm = irCall(otherKey, @[irVar("self", irTypeBitVec64())],
                         irTypeBitVec64())
  let specWrongField = irEq(irVar("result", irTypeBitVec64()), otherTerm)

  test "typed selector renders a deterministic named Int -> Int binder":
    check validateRustCanonical(canonical) == rceNone
    check canonical.body[0].rvalue.fieldReadIdentity.ownerType.kind == rtyAdt
    check canonical.body[0].rvalue.fieldReadIdentity.ownerType.typeTag ==
      "synth::State"
    check canonical.body[0].rvalue.fieldReadIdentity.receiverType.kind == rtyRef
    check canonical.body[0].rvalue.fieldReadIdentity.receiverType.typeTag ==
      "&synth::State"
    check canonical.body[0].rvalue.fieldReadIdentity.ownerAdtId == 0
    check canonical.body[0].rvalue.fieldReadIdentity.fieldName == "processed"
    check canonical.body[0].rvalue.fieldReadIdentity.fieldPath == @[1]
    check canonical.body[0].rvalue.fieldReadIdentity.fieldType.kind == rtyInt
    check rustFieldSelectorKey("synth::State", "processed") == selKey
    let r = renderRustObligationLean(canonical, digest, specEq)
    check r.ok
    check r.leanSource.contains("def read_field : (Int → Int) → Int → Int :=")
    check r.leanSource.contains("fun " & binder & " self => (" & binder &
      " self)")
    check r.leanSource.contains("∀ (" & binder & " : Int → Int) (self : Int), ")
    check r.leanSource.contains("intro " & binder & " self")
    check r.leanSource.contains("((read_field " & binder & " self) = (" &
      binder & " self))")
    check rustTemplateSkeleton(r.leanSource) ==
      "def;fun;thm;prop;intro;unfold;omega"
    check r.templateHash in rustBoundedTemplateFamilyHashes()
    check rustPropositionFromSource(r.leanSource) == r.proposition
    check rustTemplateInFamily(r.leanSource)
    # deterministic across repeated renders
    let again = renderRustObligationLean(canonical, digest, specEq)
    check again.ok and again.leanSource == r.leanSource

  test "text selector result == self.processed parses to the body identity and renders":
    let parsed = parseClosedSpecPost("result == self.processed", env,
      canonical.retType, admitted)
    check parsed.ok
    check parsed.expr.kind == irBinOp
    check parsed.expr.binRhs.kind == irCall
    check parsed.expr.binRhs.callName == selKey
    check parsed.expr.binRhs.callArgs.len == 1
    check parsed.expr.binRhs.callArgs[0].kind == irVar
    check parsed.expr.binRhs.callArgs[0].varName == "self"
    let r = renderRustObligationLean(canonical, digest, parsed.expr)
    check r.ok
    check r.leanSource.contains("((read_field " & binder & " self) = (" &
      binder & " self))")
    check rustTemplateSkeleton(r.leanSource) ==
      "def;fun;thm;prop;intro;unfold;omega"
    check rustTemplateInFamily(r.leanSource)
    # wrong-field text specs are parse-time rejected (no admitted identity)
    for wrong in ["self.head", "self.read_seq"]:
      let p = parseClosedSpecPost("result == " & wrong, env, canonical.retType,
        admitted)
      check not p.ok
      check p.reason.contains("does not match any admitted body-read identity")
    let envDevice = env & @[(name: "device", ty: rustU64Type())]
    let devWrong = parseClosedSpecPost("device == self.read_seq", envDevice,
      canonical.retType, admitted)
    check not devWrong.ok
    check devWrong.reason.contains("does not match any admitted body-read identity")
    # tag mismatch: receiver env tag differs from admitted identity
    let tagWrong = parseClosedSpecPost("result == self.processed",
      @[(name: "self", ty: rustRefType("&synth::Other"))], canonical.retType,
      admitted)
    check not tagWrong.ok
    check tagWrong.reason.contains("does not match any admitted body-read identity")
    # &mut receiver fails closed
    let mutWrong = parseClosedSpecPost("result == self.processed",
      @[(name: "self", ty: rustRefType("&mut synth::State"))],
      canonical.retType, admitted)
    check not mutWrong.ok
    check mutWrong.reason.contains("shared reference &Owner")
    # two-segment nested selector parses as closed grammar and is rejected
    let nested = parseClosedSpecPost("result == self.a.b", env,
      canonical.retType, admitted)
    check not nested.ok
    check nested.reason.contains("single-step")
    # absent admitted body identity fails closed (no looser input)
    let noAdmit = parseClosedSpecPost("result == self.processed", env,
      canonical.retType)
    check not noAdmit.ok
    check noAdmit.reason.contains("does not match any admitted body-read identity")

  test "two distinct fields get two independent binders":
    let bodyOnly = renderRustObligationLean(canonical, digest,
      irEq(irVar("result", irTypeBitVec64()), readTerm))
    check bodyOnly.ok
    let specTwo = irBinOp(boOr, specEq, specWrongField)
    let r = renderRustObligationLean(canonical, digest, specTwo)
    check r.ok
    check r.leanSource.contains("(Int → Int) → (Int → Int) → Int → Int")
    check r.leanSource.contains("fun " & binder &
      " fieldSel_synth__State_head self =>")
    check r.leanSource.contains("∀ (" & binder &
      " : Int → Int) (fieldSel_synth__State_head : Int → Int) (self : Int), ")
    let headBinder = "fieldSel_synth__State_head"
    check r.leanSource.contains("(((read_field " & binder & " " & headBinder &
      " self) = (" & binder & " self)) ∨ ((read_field " & binder & " " &
      headBinder & " self) = (" & headBinder & " self)))")
    check rustTemplateSkeleton(r.leanSource) ==
      "def;fun;thm;prop;intro;unfold;omega"

  test "bool field read keeps the closed family shape and typed bool selector":
    let bc = fieldSelCanonical(scalar = "Bool")
    let r = renderRustObligationLean(bc, digest, specEq)
    check r.ok
    check r.leanSource.contains("fun " & binder & " self => (" & binder &
      " self)")
    check rustTemplateSkeleton(r.leanSource) ==
      "def;fun;thm;prop;intro;unfold;omega"
    let benv = @[(name: "self", ty: bc.params[0].ty)]
    let badmitted = specAdmittedFieldReads(bc)
    let bterm = parseClosedSpecPost("self.processed", benv, bc.retType,
      badmitted)
    check bterm.ok
    check bterm.sort.kind == rtyBool
    check not bterm.isProp
    let bspec = parseClosedSpecPost("result == self.processed", benv,
      bc.retType, badmitted)
    check bspec.ok
    let br = renderRustObligationLean(bc, digest, bspec.expr)
    check br.ok
    check br.leanSource.contains("fun " & binder & " self => (" & binder &
      " self)")
    check rustTemplateSkeleton(br.leanSource) ==
      "def;fun;thm;prop;intro;unfold;omega"

  test "kernel control: same-field contract accepted, wrong-field and " &
      "constant claims declined":
    check lakePresent
    check leanProjectBuilt
    if lakePresent and leanProjectBuilt:
      let okRender = renderRustObligationLean(canonical, digest, specEq)
      check okRender.ok
      let okCheck = canonicalLeanKernelCheck(okRender.leanSource,
                                             timeoutMs = 120_000)
      check okCheck.isOk
      # end-to-end text selector through the real Lean kernel
      let textSpec = parseClosedSpecPost("result == self.processed", env,
        canonical.retType, admitted)
      check textSpec.ok
      let textRender = renderRustObligationLean(canonical, digest,
        textSpec.expr)
      check textRender.ok
      let textCheck = canonicalLeanKernelCheck(textRender.leanSource,
                                               timeoutMs = 120_000)
      check textCheck.isOk
      # constant claim is parseable but kernel-declined
      let zeroSpec = parseClosedSpecPost("result == 0", env,
        canonical.retType, admitted)
      check zeroSpec.ok
      let badRender = renderRustObligationLean(canonical, digest,
        zeroSpec.expr)
      check badRender.ok
      let badCheck = canonicalLeanKernelCheck(badRender.leanSource,
                                              timeoutMs = 120_000)
      check badCheck.isErr
      # a different field of the same owner is a different function: the
      # wrong-field spec must not verify
      let wrongRender = renderRustObligationLean(canonical, digest,
        specWrongField)
      check wrongRender.ok
      let wrongCheck = canonicalLeanKernelCheck(wrongRender.leanSource,
                                                timeoutMs = 120_000)
      check wrongCheck.isErr

  test "typed field selector is not admitted in the compositional family":
    let r = renderRustObligationLean(canonical, digest, specEq,
      callees = @[RustCalleeContract(canonical: canonical, post: specEq)])
    check not r.ok
