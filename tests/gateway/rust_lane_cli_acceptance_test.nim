## Rust lane PRODUCT-CLI acceptance (feat/rust-lane-live-cli) — the real
## `bin/ax prove --project tests/fixtures/rust/axiom_rust_probe` surface.
##
## PLACEMENT / LEVEL (recorded decision, same as
## rust_subject_three_cases_test.nim): the filename intentionally does NOT
## match the gateway lane's `*_feature_test.nim` collection glob
## (all_gateway_runner.nim:193), so it runs standalone
## (`nim c --hints:off -r tests/gateway/rust_lane_cli_acceptance_test.nim`)
## without distorting the landing lane. Unlike the three-cases suite this IS
## an ax-spawning CLI test: it follows the spawn pattern of
## productization_start_vertical_slice_feature_test.nim (ensureAxBinary /
## runCli / fresh isolated vault) with the lane's state-root discipline
## (fresh $AXIOM_STATE_DIR carrying data/verification_scope.lock).
##
## The lane's own observable is NOT stdout — plain `ax prove` prints nothing
## to stdout (measured 0 bytes on every scenario). The durable per-run
## observables are:
##   - the trajectory SSOT entry the lane's finish() writes
##     (logStage(skReport, extra=report) →
##     $AXIOM_STATE_DIR/logs/ax_prove_trajectory.jsonl; the lane path writes
##     no ax_proof_state.json — verified live, this file is the one used).
##     A target-RESOLUTION refusal (suite 3) never reaches finish() and
##     therefore leaves NO trajectory and NO report document at all,
##   - the certificate vault at $AXIOM_PROVE_VAULT_DIR (top-level *.json,
##     irHash-keyed; the vault's data/trusted/journal subtree and the derived
##     manifest.json inventory are not certs),
##   - the lane's log lines on stderr ([AXIOM][rust-lane] ...).
##
## CERT DETERMINISM (N=3, measured): raw certificate bytes are NOT
## byte-identical across runs — by design every cert binds its run's LOCAL
## TrustCommit journal commit (attestation.journalRef / trustCommitId /
## provenance.journalCommitId; the state journal record advances per append)
## and everything derived from that binding (attestation.signature,
## identityDigest, evidenceId, kaaDigest, canonicalKaa's executionIdentity,
## executionContractDigest) varies with it. What IS deterministic — and what
## this suite asserts across N=3 — is the exit code, the cert count, the
## irHash-keyed FILENAME (the extraction identity), and the canonical replay
## projection of the cert (the §6 discipline: the journal-chain binding
## fields excluded, the rest canonicalized and hashed; exclusion list derived
## from a 3-run field diff, not assumed).
##
## Every asserted string is the lane's own vocabulary, verbatim from
## src/cli/rust_lane_cli.nim:
##   verified entry:   status "verified", reason ""
##   kernel decline
##   (CONFIRMED):      "spec declined by kernel; counterexample CONFIRMED:
##                      <payload>" + blockStage "kernel" — status "failed"
##                      (the mutant's falsified spec is declined AND the
##                      refuting model is replay-confirmed on the real
##                      toolchain, so the entry is a FAILED target, not a
##                      pending one)
##   in-subset bool:   the v1.3 boolean Switch collapse folds is_zero/tri
##                      into the IR (zero checked-add guard goals)
##   guard probe:      undeclared targets run the declaration-free guard-
##                      obligation attempt (no certificate): discharged /
##                      declined+sat (replay-confirmed, overflow class) /
##                      zero-goals reason (suite 6, axiom_guard_probe)
##   impl identity:    (suite 7, axiom_impl_probe) the DEBT#510 addressing
##                      contract: a bare last segment shared by two or more
##                      decls is the explicit Ambiguous refusal (exit 3,
##                      every owner-qualified candidate named); the exact
##                      structured name binds ONE decl whose own honest
##                      reason flows through (impl method: out-of-subset
##                      regions; the m1 add_u8: the undeclared guard attempt,
##                      unconfirmed)
##   charon absent:    "pinned charon extraction unavailable (crNotFound): ..."
##   unresolved target: "[AXIOM] --target <t> resolved to no extraction targets
##                      (NotFound or Ambiguous) ... Refusing an implicit
##                      verification run on an unresolved target." (exit 3,
##                      CliError INVALID_INPUT — the engine's channel)
##
## EXIT-RULE DERIVATION (suite 5): the lane's exit is its own versioned
## contract, `axiom.rust-lane.exit.v1` (rustLaneExitCode): success requires a
## verified claim and NO unresolved target. An unknown-only report (charon
## absent, guard probes, out-of-subset targets) is UNRESOLVED and exits 1.
## The lane emits no canonical runOutcome, so it must not borrow the run-exit
## rule's verdict axis — and "nothing failed" is not success while obligations
## remain unresolved. The fail-closed property asserted here is therefore both
## the ABSENCE of a verified claim (zero certificates, no "verified" anywhere)
## and the nonzero exit. Suite 1's base-run exit is the same contract through
## the mutant's confirmation shape: a CONFIRMED kernel decline (status
## "failed") exits 1. Since the seal's predicate-v2 restoration (2026-11-03 —
## `worktreeStable`, docs/spec/replay_evidence_policy.md §4) the CONFIRMED
## shape no longer depends on the enclosing worktree's PRE-EXISTING state:
## dirt that was there before the run (a stale build stamp, untracked files)
## sits on BOTH sides of the seal's relative pre/post comparison and can never
## break it, so the CONFIRMED shape is asserted UNCONDITIONALLY and a
## deliberate pre-existing-noise case (fresh untracked file around a full lane
## run) asserts it under noise. The seal's negative control is no longer
## "dirty vs clean" but RUN-MADE drift: tests/gateway/rust_drift_probe_test.nim
## (subjects that write files DURING the replay land rvUnavailable). The
## guard-probe scenario (suite 6) exits 1 either way: every target is unknown
## (discharged attempts are non-claiming, undeclared) and an unresolved
## target is not a success. Zero-goal probes become NOT_REQUIRED only when
## the producer emits that decision explicitly (Phase 1b), never by count.
##
## Environment gates (explicit skip — echo SKIP + quit(0), repo pattern):
##   - bin/ax absent after ensureAxBinary (the suite NEVER builds ax);
##   - the positive path uses the process-local evidence ledger (no token);
##   - the pinned charon binary absent (AXIOM_CHARON_BIN env override honored;
##     resolution order: env > the historical /tmp probe path > PATH lookup
##     of `charon` — the pinned identity is re-verified by the lane's own
##     identity gate either way): the extraction-dependent suites skip; the
##     charon-absent fail-closed suite still runs (it needs no charon —
##     absence is its subject).

import std/[algorithm, json, os, osproc, streams, strutils, unittest]
import checksums/sha2
import cli/rust_lane_cli as rustlane
import core/utils/canonical_projection  # sortedCanonicalJson — §10.8 §3 binding
import verification/llbc_to_canonical

const
  ## Frozen pre-refactor oracle (#229): generated by the implementation at
  ## a6805fc4 BEFORE the prepared-document split, one line per (fixture, probe):
  ## fixture 	 probe 	 ok 	 error 	 reason 	 canonical-digest.
  LlbcResolutionGolden = """
axiom_u64_probe	axiom_u64_probe::u64_echo	true	rceNone		8dac3361445998370912e5795ca7d90a7ca95a09477689ba9bab4dde68f5a72e
axiom_u64_probe	u64_echo	true	rceNone		8dac3361445998370912e5795ca7d90a7ca95a09477689ba9bab4dde68f5a72e
axiom_u64_probe	axiom_u64_probe::u64_seven	true	rceNone		9b5347304a42c77abd80bb3d8fc2dac74573e15c8e1e2e6aaaf653c810955d2f
axiom_u64_probe	u64_seven	true	rceNone		9b5347304a42c77abd80bb3d8fc2dac74573e15c8e1e2e6aaaf653c810955d2f
axiom_u64_probe	axiom_u64_probe::u64_seven_mutant	true	rceNone		bd107f401405e091f2d859a5b9b6487e00321b8fce38ce08904c5001b440bab5
axiom_u64_probe	u64_seven_mutant	true	rceNone		bd107f401405e091f2d859a5b9b6487e00321b8fce38ce08904c5001b440bab5
axiom_u64_probe	axiom_u64_probe::u64_add	true	rceNone		48204d3f1178c95f3de27e4e7497aba9be4444396687b5b0196d88764a105034
axiom_u64_probe	u64_add	true	rceNone		48204d3f1178c95f3de27e4e7497aba9be4444396687b5b0196d88764a105034
axiom_u64_probe	axiom_u64_probe::u64_add_mutant	true	rceNone		4a2610f92a6eca5d92ad5890fbedd13c3d59afe06426dfe2890afb1173dd8aee
axiom_u64_probe	u64_add_mutant	true	rceNone		4a2610f92a6eca5d92ad5890fbedd13c3d59afe06426dfe2890afb1173dd8aee
axiom_u64_probe		false	rceMalformed	function '' not found in fun_decls	-
axiom_u64_probe	no_such_decl_anywhere	false	rceMalformed	function 'no_such_decl_anywhere' not found in fun_decls	-
axiom_u64_probe	serde_json::lexical::digit::add_digit	false	rceMalformed	function 'serde_json::lexical::digit::add_digit' not found in fun_decls	-
axiom_rust_probe	axiom_rust_probe::add_u8	true	rceNone		04fe0d114ab29db9ba91b34ac81e5c8c0be21020dee3314e16667eeb66998a89
axiom_rust_probe	add_u8	true	rceNone		04fe0d114ab29db9ba91b34ac81e5c8c0be21020dee3314e16667eeb66998a89
axiom_rust_probe	axiom_rust_probe::add_u8_mutant	true	rceNone		c5a30f196cb66a1f2b880f41a419d9e806e8ffa1eb29706efd70bf96552033b6
axiom_rust_probe	add_u8_mutant	true	rceNone		c5a30f196cb66a1f2b880f41a419d9e806e8ffa1eb29706efd70bf96552033b6
axiom_rust_probe	axiom_rust_probe::is_zero	true	rceNone		89b66eefbee243a8d1ba2c88125b3c4c528cb63d198a44d9d5decd410423c6ba
axiom_rust_probe	is_zero	true	rceNone		89b66eefbee243a8d1ba2c88125b3c4c528cb63d198a44d9d5decd410423c6ba
axiom_rust_probe		false	rceMalformed	function '' not found in fun_decls	-
axiom_rust_probe	no_such_decl_anywhere	false	rceMalformed	function 'no_such_decl_anywhere' not found in fun_decls	-
axiom_rust_probe	serde_json::lexical::digit::add_digit	false	rceMalformed	function 'serde_json::lexical::digit::add_digit' not found in fun_decls	-
axiom_guard_probe	axiom_guard_probe::offset	true	rceNone		4e0b17ea87789c27d0a33ef2be0496b32bfa4ff08f6e737cdb2175620a9a61e6
axiom_guard_probe	offset	true	rceNone		4e0b17ea87789c27d0a33ef2be0496b32bfa4ff08f6e737cdb2175620a9a61e6
axiom_guard_probe	axiom_guard_probe::bump0	true	rceNone		bd474be6049e3f09879cbdbbd796afe0909ea4756b42fb7080624cddb07e47c0
axiom_guard_probe	bump0	true	rceNone		bd474be6049e3f09879cbdbbd796afe0909ea4756b42fb7080624cddb07e47c0
axiom_guard_probe	axiom_guard_probe::echo	true	rceNone		8bdd34d420c7ad301cb08c761902c57e056a12c43579a41f48bc1f72f1418731
axiom_guard_probe	echo	true	rceNone		8bdd34d420c7ad301cb08c761902c57e056a12c43579a41f48bc1f72f1418731
axiom_guard_probe	axiom_guard_probe::tri	true	rceNone		8574adbadb9b3ace06737aa05963858a2b970c356fe2e482f7b77d25baff1ea2
axiom_guard_probe	tri	true	rceNone		8574adbadb9b3ace06737aa05963858a2b970c356fe2e482f7b77d25baff1ea2
axiom_guard_probe		false	rceMalformed	function '' not found in fun_decls	-
axiom_guard_probe	no_such_decl_anywhere	false	rceMalformed	function 'no_such_decl_anywhere' not found in fun_decls	-
axiom_guard_probe	serde_json::lexical::digit::add_digit	false	rceMalformed	function 'serde_json::lexical::digit::add_digit' not found in fun_decls	-
axiom_impl_probe	axiom_impl_probe::free_add_u8	false	rceUnsupportedGrammar	statement kind 'Call' outside the closed v1 grammar (never silently dropped)	-
axiom_impl_probe	free_add_u8	false	rceUnsupportedGrammar	statement kind 'Call' outside the closed v1 grammar (never silently dropped)	-
axiom_impl_probe	axiom_impl_probe::m1::add_u8	true	rceNone		5d13a0ae96aef6dedf8b227bbd8511a05d9eaf03b8e0c2b9852dbd57daf14c7f
axiom_impl_probe	add_u8	false	rceMalformed	ambiguous target 'add_u8': 2 declarations share the last name segment (axiom_impl_probe::m1::add_u8, axiom_impl_probe::m2::add_u8) — use the structured full name (llbcFunDeclNamePaths); the first document-order match is never taken silently (DEBT#510)	-
axiom_impl_probe	axiom_impl_probe::m2::add_u8	true	rceNone		f6845832dbd1313836e89ad088641b501aa36bf49e62c7b82852136fa7b62b2d
axiom_impl_probe	axiom_impl_probe::m1::Dog::new	false	rceUnsupportedGrammar	rvalue kind 'Aggregate' outside the closed v1 grammar (Use/BinaryOp/Discriminant only)	-
axiom_impl_probe	new	false	rceMalformed	ambiguous target 'new': 2 declarations share the last name segment (axiom_impl_probe::m1::Dog::new, axiom_impl_probe::m2::Cat::new) — use the structured full name (llbcFunDeclNamePaths); the first document-order match is never taken silently (DEBT#510)	-
axiom_impl_probe	axiom_impl_probe::m1::Dog::speak	true	rceNone		847065a88e3f29fb97b4298bb7baa2b4a40cfdba096eee3b19b114847d475ef9
axiom_impl_probe	speak	false	rceMalformed	ambiguous target 'speak': 2 declarations share the last name segment (axiom_impl_probe::m1::Dog::speak, axiom_impl_probe::m2::Cat::speak) — use the structured full name (llbcFunDeclNamePaths); the first document-order match is never taken silently (DEBT#510)	-
axiom_impl_probe	axiom_impl_probe::m2::Cat::new	false	rceUnsupportedGrammar	rvalue kind 'Aggregate' outside the closed v1 grammar (Use/BinaryOp/Discriminant only)	-
axiom_impl_probe	axiom_impl_probe::m2::Cat::speak	true	rceNone		269967c89ecc8321b6cce6e7452aae99500ac427388ab0c1d52deaf08b31684c
axiom_impl_probe		false	rceMalformed	function '' not found in fun_decls	-
axiom_impl_probe	no_such_decl_anywhere	false	rceMalformed	function 'no_such_decl_anywhere' not found in fun_decls	-
axiom_impl_probe	serde_json::lexical::digit::add_digit	false	rceMalformed	function 'serde_json::lexical::digit::add_digit' not found in fun_decls	-
"""

const
  ProjectArg = "tests/fixtures/rust/axiom_rust_probe"
  ProjectArgGuard = "tests/fixtures/rust/axiom_guard_probe"
  AxBinaryEnv = "AXIOM_START_GATE_AX_BIN"
  CharonBinEnv = "AXIOM_CHARON_BIN"
  ## The HISTORICAL probe path — kept first in the resolution order for
  ## environments that install the pinned charon there; when absent the
  ## suite falls back to the PATH lookup of `charon` (the pin itself is
  ## re-verified by the lane's identity gate, so only the pinned binary
  ## ever passes).
  DefaultPinnedCharon = "/tmp/charon-probe/charon/target/release/charon"
  ## The pinned identity the runner's gate enforces (extraction_provenance
  ## pin SSOT: PinnedCharonVersion + PinnedCharonPinCommit).
  PinnedCharonIdentity = "0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)"
  ## Lane vocabulary, verbatim from src/cli/rust_lane_cli.nim.
  KernelConfirmedPrefix = "spec declined by kernel; counterexample CONFIRMED"
  OutOfSubsetPrefix = "out-of-subset grammar (fail-closed): "
  CharonUnavailablePrefix = "pinned charon extraction unavailable ("
  ## §10.8 batch default: the six declared rust_targets in declaration order —
  ## add_u8 verified, the mutant CONFIRMED failed, the four cross-crate
  ## declared targets fail-closed not-found unknowns.
  LaneDoneLine = "[AXIOM][rust-lane] done: verified=1/6 failed=1 unknown=4 error=0"
  ## Guard-probe vocabulary — the declaration-free attempt reasons
  ## (rust_rust_pipeline contract; deterministic, no raw model values).
  GuardDischargedPrefix = "guard obligation discharged (proved: '"
  GuardDeclinedPrefix = "guard goal '"
  GuardZeroGoals = "no derivable guard obligation (attempt ran; zero mechanical goals)"

proc repoRoot(): string =
  ## tests/gateway/<file> -> project root (location-based — the pattern of
  ## rust_subject_three_cases_test.nim).
  absolutePath("../..", currentSourcePath().parentDir)

proc ensureAxBinary(repo: string): string =
  let envBin = getEnv(AxBinaryEnv)
  if envBin.len > 0 and fileExists(envBin):
    return envBin
  let binAx = repo / "bin" / "ax"
  if fileExists(binAx):
    return binAx
  echo "SKIP: no ax binary (" & AxBinaryEnv & " unset and " & binAx &
       " absent) — the suite never builds ax; skipping the whole file " &
       "(explicit skip, not a failure)"
  quit(0)

proc sha256Hex(s: string): string =
  var h = initSha_256()
  h.update(s)
  $h.digest()

suite "rust lane — #229 prepared LLBC document (frozen oracle + per-run cost)":

  test "the prepared path reproduces the frozen pre-refactor oracle byte-for-byte":
    ## Comparing the two resolution entry points to EACH OTHER would be
    ## vacuous (both reach the same code). The oracle is frozen instead:
    ## LlbcResolutionGolden was produced by the pre-refactor implementation,
    ## so any change in verdict, reason text, or canonical digest fails here.
    var goldenLines: seq[string] = @[]
    for line in LlbcResolutionGolden.splitLines():
      if line.len > 0: goldenLines.add(line)
    check goldenLines.len == 47
    const fixtures = ["axiom_u64_probe", "axiom_rust_probe",
                      "axiom_guard_probe", "axiom_impl_probe"]
    var generated: seq[string] = @[]
    for fx in fixtures:
      let llbcPath = "tests/fixtures/rust/" & fx / (fx & ".llbc")
      check fileExists(llbcPath)
      let parsed = parseJson(readFile(llbcPath))
      let preparedDoc = prepareLlbcDocument(parsed)
      check preparedDoc.ok
      var probes: seq[string] = @[]
      for d in llbcFunDeclNamePaths(parsed):
        probes.add(d.fullName)
        if d.lastSegment.len > 0: probes.add(d.lastSegment)
      probes.add("")
      probes.add("no_such_decl_anywhere")
      probes.add("serde_json::lexical::digit::add_digit")
      var seen: seq[string] = @[]
      for probe in probes:
        if seen.contains(probe): continue
        seen.add(probe)
        for one in [llbcFunctionToCanonical(parsed, probe),
                    llbcFunctionToCanonicalIn(preparedDoc, probe)]:
          let dg =
            if not one.ok: "-"
            else: sha256Hex($(%*{"modulePath": one.canonical.modulePath,
                                 "funcName": one.canonical.funcName,
                                 "returnPlace": one.canonical.returnPlace,
                                 "failureMode": $one.canonical.failureMode,
                                 "params": one.canonical.params.len,
                                 "body": one.canonical.body.len}))
          generated.add(fx & "	" & probe & "	" & $one.ok & "	" &
                        $one.error & "	" & one.reason & "	" & dg)
    check generated.len == goldenLines.len * 2
    for i in 0 ..< goldenLines.len:
      check generated[i * 2] == goldenLines[i]
      check generated[i * 2 + 1] == goldenLines[i]

  test "the document is prepared once, not once per candidate (#229)":
    ## The measured defect was O(candidates x document). The prepared form
    ## must therefore be reusable: resolving N names against ONE document
    ## must not depend on N for the derived state.
    let parsed = parseJson(readFile("tests/fixtures/rust/axiom_rust_probe/axiom_rust_probe.llbc"))
    let doc = prepareLlbcDocument(parsed)
    check doc.ok
    check doc.decls.elems.len > 0
    check doc.nameKnown.len == doc.decls.elems.len
    check doc.fullNames.len == doc.decls.elems.len
    check doc.lastSegments.len == doc.decls.elems.len
    let first = llbcFunctionToCanonicalIn(doc, doc.fullNames[0])
    let again = llbcFunctionToCanonicalIn(doc, doc.fullNames[0])
    check first.ok == again.ok
    check first.reason == again.reason

  test "a document that cannot be resolved fails identically for every name (#229)":
    ## A whole-document failure is a property of the document, so hoisting it
    ## must not turn it into a per-name accident: every target sees the same
    ## error/reason the per-call path produces.
    let broken = %*{"translated": {"crate_name": "x", "files": [],
                                   "fun_decls": []}}
    let doc = prepareLlbcDocument(broken)
    check doc.ok
    for probe in ["a", "b", "no_such_decl_anywhere"]:
      let direct = llbcFunctionToCanonical(broken, probe)
      let prepared = llbcFunctionToCanonicalIn(doc, probe)
      check prepared.reason == direct.reason
      check prepared.error == direct.error
    let malformed = %*{"has_errors": true, "translated": {}}
    let badDoc = prepareLlbcDocument(malformed)
    check not badDoc.ok
    let directBad = llbcFunctionToCanonical(malformed, "a")
    let preparedBad = llbcFunctionToCanonicalIn(badDoc, "a")
    check preparedBad.reason == directBad.reason
    check preparedBad.error == directBad.error

# ── Suite 0: exit predicate — report self-consistency (issue #404) ──────────
#
# A PURE JSON table over `rustLaneExitCode`: no `bin/ax`, no charon, no `gh`,
# no filesystem — so it runs in every environment. It is declared BEFORE the
# file-level gates below, each of which `quit(0)`s when its tool is absent;
# `require` (not `check`) is used so a failure here can never be masked by a
# later skip-gate exit. Without this table the #404 regression is unreachable:
# both `gh` and charon gate the product-CLI suites that would observe it.
#
# The contract under test (`src/cli/rust_lane_cli.nim` rustLaneExitCode):
# success requires the report to be self-consistent about what it measured,
# not merely that every recorded counter is zero.

proc laneSummary(verified, failed, timeouts, unknown, errors: int): JsonNode =
  ## `summary` verbatim from runRustLaneCli §⑦ (the four outcome counters).
  %*{"verified": %verified, "failedCount": %failed,
     "timeoutCount": %timeouts, "verifiedRatio": %1.0,
     "statusCounts": %*{"verified": %verified, "failed": %failed,
                        "unknown": %unknown, "error": %errors}}

proc laneCoverage(enumerated: bool; total, addressable,
                  verified, failed, unknown, errors: int): JsonNode =
  ## `coverage` verbatim from runRustLaneCli §⑦ (`guardAttempted` is the
  ## undeclared guard lane only — it is NOT a funnel key).
  %*{"enumerated": %enumerated, "total": %total, "addressable": %addressable,
     "guardAttempted": %0, "verified": %verified, "failed": %failed,
     "unknown": %unknown, "error": %errors}

proc laneExit(summary, coverage: JsonNode): int =
  rustlane.rustLaneExitCode(%*{"summary": summary, "coverage": coverage})

suite "rust lane exit — report self-consistency (issue #404)":

  test "(a) coverage absent, or not an object → 1":
    # "no coverage key" used to reach the no-op success branch when the summary
    # was all zeros — an extraction failure with zero declared targets exited 0.
    require rustlane.rustLaneExitCode(%*{"summary": laneSummary(0, 0, 0, 0, 0)}) == 1
    require laneExit(laneSummary(0, 0, 0, 0, 0), %"not-an-object") == 1
    require laneExit(laneSummary(0, 0, 0, 0, 0), newJNull()) == 1

  test "(b) enumerated=false → 1 (unmeasurable is not empty)":
    # `enumerated: false` means `total` was not measurable from the document;
    # that is indistinguishable from an empty document, so it cannot be read as
    # "no declared target" — fail closed.
    require laneExit(laneSummary(1, 0, 0, 0, 0),
                     laneCoverage(false, 1, 1, 1, 0, 0, 0)) == 1

  test "(c) total missing → 1":
    # An `enumerated: true` coverage without `total` asserts a denominator it
    # does not carry.
    require laneExit(laneSummary(1, 0, 0, 0, 0),
                     %*{"enumerated": %true, "addressable": %1,
                        "guardAttempted": %0, "verified": %1,
                        "failed": %0, "unknown": %0, "error": %0}) == 1

  test "(d) total negative → 1":
    require laneExit(laneSummary(1, 0, 0, 0, 0),
                     laneCoverage(true, -1, 1, 1, 0, 0, 0)) == 1

  test "(e) total=3, addressable=0, verified=0 → 1 (declared but unaddressed)":
    # Declarations exist and none reached the candidate set: a coverage hole,
    # not the empty run. `verified == 0 and nothing unresolved` must not be
    # read as success when the document says targets were there.
    require laneExit(laneSummary(0, 0, 0, 0, 0),
                     laneCoverage(true, 3, 0, 0, 0, 0, 0)) == 1

  test "(f) total=0, no outcomes, enumerated=true → 0 (documented no-op)":
    # The one zero-verified success the contract keeps: nothing was declared,
    # nothing was recorded, and the emptiness was MEASURED.
    require laneExit(laneSummary(0, 0, 0, 0, 0),
                     laneCoverage(true, 0, 0, 0, 0, 0, 0)) == 0

  test "(g) total=0 with verified=1 → 1 (counters describe another document)":
    require laneExit(laneSummary(1, 0, 0, 0, 0),
                     laneCoverage(true, 0, 1, 1, 0, 0, 0)) == 1

  test "(h) addressable=2, verified=1, others 0 → 1 (funnel arithmetic)":
    # One addressable target produced NO outcome counter — the funnel leaked.
    require laneExit(laneSummary(1, 0, 0, 0, 0),
                     laneCoverage(true, 2, 2, 1, 0, 0, 0)) == 1

  test "(i) summary ↔ coverage disagreement → 1":
    # Both views sum to `addressable` (1) on their own, so the arithmetic check
    # alone would pass this document — only the agreement check can reject it.
    let summary = laneSummary(1, 0, 0, 0, 0) # 1 verified, 0 unknown
    let coverage = laneCoverage(true, 1, 1, 0, 0, 1, 0) # 0 verified, 1 unknown
    require laneExit(summary, coverage) == 1

  test "(j) consistent, fully verified report → 0 (the check cannot over-reject)":
    require laneExit(laneSummary(3, 0, 0, 0, 0),
                     laneCoverage(true, 5, 3, 3, 0, 0, 0)) == 0

# ── File-level environment gates ────────────────────────────────────────────
# Declared before the run helpers (runLane arms the process-local ledger).

let Repo = repoRoot()
let AxBin = ensureAxBinary(Repo) # quits(0) with SKIP when absent — never builds

# The positive path uses the process-local evidence ledger; no token gate.

## The mutant's replay-CONFIRMED kernel decline runs the counterexample
## replay against the fixture INSIDE this Axiom worktree. Under the seal's
## predicate v2 (rust_replay_adapter.confirmRustPostRunIntegrity,
## `worktreeStable`) the Zero-Footprint gate compares the worktree
## RELATIVELY pre/post — subject inputs + repo status (-uall) + tracked
## content — so PRE-EXISTING drift of the enclosing repo (this workstream's
## own uncommitted changes, untracked files, a stale build stamp) is on
## both sides of the comparison and can never fail-close the observation;
## the CONFIRMED shape (status "failed", exit 1) holds in a dirty checkout
## exactly as in a clean one. Only drift the RUN itself made seals
## fail-closed — that negative control is the standalone drift probe
## (tests/gateway/rust_drift_probe_test.nim), and the deliberate-noise
## case below pins CONFIRMED under fresh pre-existing untracked noise.

proc gitQuery(root: string; args: string): string =
  let (outp, code) = execCmdEx("git -C \"" & root & "\" " & args)
  if code == 0: outp.strip() else: ""

proc materializeTrackedCrate(fixtureDir, dirName: string): string =
  ## The lane's input contract collects the subject `.rs` set through the D1
  ## collector (git ls-files primary — run_context.nim) and fails closed on
  ## an LLBC↔source file-set mismatch. An UNTRACKED fixture (this branch's
  ## new fixtures before their commits land) yields an empty ls-files set
  ## and the equivalence refuses — so the fixture's REAL crate content is
  ## copied UNCHANGED into a throwaway git repo (never written in place,
  ## never bound to the Axiom repo's own git identity): Cargo.toml/
  ## Cargo.lock plus every `.rs` directly under src/. A tracked fixture
  ## (CI after landing) uses the in-repo path directly.
  let root = getTempDir() / dirName
  removeDir(root)
  createDir(root / "src")
  copyFile(fixtureDir / "Cargo.toml", root / "Cargo.toml")
  if fileExists(fixtureDir / "Cargo.lock"):
    copyFile(fixtureDir / "Cargo.lock", root / "Cargo.lock")
  for kind, path in walkDir(fixtureDir / "src"):
    if kind == pcFile and path.endsWith(".rs"):
      copyFile(path, root / "src" / extractFilename(path))
  discard execCmdEx("git -C \"" & root & "\" init -q")
  discard execCmdEx("git -C \"" & root & "\" add -A")
  discard execCmdEx("git -C \"" & root &
    "\" -c user.name=ax -c user.email=ax@test commit -q -m init")
  root

proc materializeGuardSubject(dirName: string): string =
  materializeTrackedCrate(
    Repo / "tests" / "fixtures" / "rust" / "axiom_guard_probe", dirName)

## The guard-probe project root the lane runs against: the committed
## in-repo fixture when git tracks it (the mission's --project argument),
## else the materialized tracked crate (measured, not assumed).
let GuardFixtureTracked = gitQuery(
  Repo / "tests" / "fixtures" / "rust" / "axiom_guard_probe",
  "ls-files -- src/lib.rs").len > 0
let GuardProject = (if GuardFixtureTracked: ProjectArgGuard
                    else: materializeGuardSubject(
                      "ax_rust_lane_guard_subject"))
if not GuardFixtureTracked:
  echo "NOTE: the guard fixture is not git-tracked in this worktree — the " &
       "guard-probe scenario runs against a materialized tracked crate " &
       "(the in-repo path is used once the fixture commit lands)"

## The impl-identity project root the lane runs against: the same
## tracked-vs-materialized rule, measured the same way (git ls-files).
let ImplFixtureTracked = gitQuery(
  Repo / "tests" / "fixtures" / "rust" / "axiom_impl_probe",
  "ls-files -- src/lib.rs").len > 0
const ProjectArgImpl = "tests/fixtures/rust/axiom_impl_probe"
let ImplProject = (if ImplFixtureTracked: ProjectArgImpl
                   else: materializeTrackedCrate(
                     Repo / "tests" / "fixtures" / "rust" / "axiom_impl_probe",
                     "ax_rust_lane_impl_subject"))
if not ImplFixtureTracked:
  echo "NOTE: the impl fixture is not git-tracked in this worktree — the " &
       "impl-identity scenario runs against a materialized tracked crate " &
       "(the in-repo path is used once the fixture commit lands)"

proc resolveCharonBin(): string =
  ## AXIOM_CHARON_BIN env > the historical /tmp probe path > the PATH lookup
  ## of `charon` (resolved to its absolute path so the spawned `ax` sees the
  ## same binary this gate checked). The pinned-identity gate inside the lane
  ## re-verifies whichever binary this resolves to — an unpinned PATH charon
  ## fails closed there, never silently passes.
  let e = getEnv(CharonBinEnv)
  if e.len > 0:
    return e
  if fileExists(DefaultPinnedCharon):
    return DefaultPinnedCharon
  let onPath = findExe("charon")
  if onPath.len > 0:
    return onPath
  DefaultPinnedCharon # absent — the skip gate below reports this path verbatim

let CharonBin = resolveCharonBin()
let extractionReady = (if CharonBin.contains('/'): fileExists(CharonBin)
                       else: findExe(CharonBin).len > 0)
if not extractionReady:
  echo "SKIP: pinned charon binary not present ('" & CharonBin & "') — " &
       "extraction-dependent suites (positive/out-of-scope/unresolved/ASI/" &
       "guard-probe) are skipped; the charon-absent fail-closed suite still " &
       "runs (explicit skip, not a failure)"

type
  LaneRun = object
    exitCode: int
    stdOut: string
    stdErr: string
    stateDir: string
    vaultDir: string
    report: JsonNode ## the trajectory skReport entry's extra (the report document)

proc runCli(binary: string; args: seq[string]; cwd: string):
    tuple[exitCode: int, stdOut, stdErr: string] =
  ## Separate stdout/stderr capture (unlike the merged productization helper):
  ## this suite asserts the report JSON is NOT on stdout while the lane's log
  ## lines land on stderr. Both streams are bounded here (measured: stdout 0
  ## bytes, stderr ~4 KB incl. ledger INFO lines), far under the 64 KB pipe
  ## buffer, so sequential draining cannot deadlock.
  let p = startProcess(binary, workingDir = cwd, args = args,
                       options = {poUsePath})
  close(p.inputStream())
  let outStr = p.outputStream().readAll()
  let errStr = p.errorStream().readAll()
  result.exitCode = p.waitForExit()
  result.stdOut = outStr
  result.stdErr = errStr

var laneEnvCounter = 0

type LaneEnv = object
  stateDir: string
  vaultDir: string
  ledgerDir: string

proc freshLaneEnv(repo: string): LaneEnv =
  ## Fresh per-run state root carrying the repo's scope lock (the lane
  ## resolves it from $AXIOM_STATE_DIR/data — the --project discipline) plus
  ## a fresh isolated certificate vault (DECISION-0622 write side).
  inc laneEnvCounter
  let tag = $getCurrentProcessId() & "_" & $laneEnvCounter
  result.stateDir = getTempDir() / "axrustlane_state_" & tag
  result.vaultDir = getTempDir() / "axrustlane_vault_" & tag
  result.ledgerDir = result.stateDir / ".axiom" / "ledger" / "evidence-cas.git"
  removeDir(result.stateDir)
  removeDir(result.vaultDir)
  createDir(result.stateDir / "data")
  copyFile(repo / "data" / "verification_scope.lock",
           result.stateDir / "data" / "verification_scope.lock")
  createDir(result.vaultDir)

proc laneReport(stateDir: string): JsonNode =
  ## The lane's per-run durable observable: the trajectory SSOT entry
  ## (detail "rust subject lane completed", extra = the full report document).
  ## $AXIOM_STATE_DIR/logs/ax_proof_state.json is NOT part of the lane path —
  ## verified live, the trajectory file is the one that exists after a run.
  ## NIL is the honest "no report document" answer: a target-RESOLUTION
  ## refusal returns err before finish(), so no trajectory is written at all.
  let trajPath = stateDir / "logs" / "ax_prove_trajectory.jsonl"
  if not fileExists(trajPath):
    return nil
  var last: JsonNode = nil
  for line in readFile(trajPath).splitLines():
    if line.strip().len == 0:
      continue
    let entry = parseJson(line)
    if entry{"detail"}.getStr() == "rust subject lane completed":
      last = entry{"extra"}
  doAssert not last.isNil,
    "no 'rust subject lane completed' entry in " & trajPath
  last

proc runLane(repo, binary: string; extraEnv: seq[(string, string)] = @[];
             extraArgs: seq[string] = @[]; charonBin: string = CharonBin;
             project: string = ProjectArg): LaneRun =
  ## One real `ax prove --project <project>` run against a fresh state root +
  ## fresh vault, with the pinned charon and the local evidence ledger.
  let env = freshLaneEnv(repo)
  putEnv("AXIOM_STATE_DIR", env.stateDir)
  putEnv("AXIOM_PROVE_VAULT_DIR", env.vaultDir)
  putEnv(CharonBinEnv, charonBin)
  putEnv("AXIOM_LEDGER_LOCAL_GIT_DIR", env.ledgerDir)
  delEnv("AXIOM_REQUIRE_PERFECT_ASI") # the lever is opt-in per scenario
  for (k, v) in extraEnv:
    putEnv(k, v)
  let cli = runCli(binary, @["prove", "--project", project] & extraArgs, repo)
  for (k, _) in extraEnv:
    delEnv(k)
  LaneRun(exitCode: cli.exitCode, stdOut: cli.stdOut, stdErr: cli.stdErr,
          stateDir: env.stateDir, vaultDir: env.vaultDir,
          report: laneReport(env.stateDir))

proc runLaneInEnv(repo, binary: string; env: LaneEnv;
                  extraArgs: seq[string] = @[];
                  charonBin: string = CharonBin;
                  project: string = ProjectArg): LaneRun =
  ## Same run contract as runLane, but against a CALLER-OWNED state root +
  ## vault: the §10.8 §4 resume scenario needs the second run to observe the
  ## first run's per-target sidecars and certificate.
  putEnv("AXIOM_STATE_DIR", env.stateDir)
  putEnv("AXIOM_PROVE_VAULT_DIR", env.vaultDir)
  putEnv(CharonBinEnv, charonBin)
  putEnv("AXIOM_LEDGER_LOCAL_GIT_DIR", env.ledgerDir)
  delEnv("AXIOM_REQUIRE_PERFECT_ASI")
  let cli = runCli(binary, @["prove", "--project", project] & extraArgs, repo)
  LaneRun(exitCode: cli.exitCode, stdOut: cli.stdOut, stdErr: cli.stdErr,
          stateDir: env.stateDir, vaultDir: env.vaultDir,
          report: laneReport(env.stateDir))

proc isVaultCertificate(path: string): bool =
  ## The vault also carries manifest.json — the derived {version, entries[]}
  ## inventory the lane syncs at issuance (#247). Only v3 certificate
  ## documents are certificate observables; the manifest is not one.
  if splitFile(path).name == "manifest.json":
    return false
  let node = parseFile(path)
  result = not node.isNil and
    node{"schemaVersion"}.getStr() == "axiom.certificate.v3"

proc vaultCertificatePaths(vaultDir: string): seq[string] =
  if dirExists(vaultDir):
    for kind, path in walkDir(vaultDir):
      if kind == pcFile and path.endsWith(".json") and isVaultCertificate(path):
        result.add(path)

proc vaultCertSetDigest(vaultDir: string): string =
  ## Digest over the sorted (fileName, replay-projection digest) list of the
  ## vault's TOP-LEVEL *.json certificates (manifest.json is the derived
  ## inventory, not a certificate — see vaultCertificatePaths). The replay
  ## projection is the §6
  ## discipline (productization_start_vertical_slice_feature_test.nim):
  ## canonical JSON over the cert MINUS the fields that bind it to its run's
  ## LOCAL TrustCommit journal commit — by design these advance per append,
  ## so raw bytes differ across runs while the verification identity does
  ## not. Exclusion list derived from a 3-run field diff (see the module
  ## header), not assumed:
  ##   attestation.journalRef, attestation.signature (signs the journalRef),
  ##   canonicalKaa (embeds the run's executionIdentity),
  ##   evidenceId, executionContractDigest, identityDigest, kaaDigest,
  ##   provenance (certificateDigest + journalCommitId), trustCommitId,
  ##   counterExample (the replay-confirmed PROPOSITION_DISPROVED payload
  ##   embeds replay.commandDigest / replay.envDigest, which fold the run's
  ##   AXIOM_STATE_DIR-bound harness path -- per-run local scratch identity,
  ##   not verification identity).
  ## The vault's data/trusted/journal subtree is not certs and is excluded.
  const RunBoundCertKeys = [
    "canonicalKaa", "counterExample", "evidenceId", "executionContractDigest",
    "identityDigest", "kaaDigest", "provenance", "trustCommitId"]

  proc replayProjection(n: JsonNode): string =
    var doc = copy(n)
    var att = newJObject()
    if not n{"attestation"}.isNil:
      for k, v in n{"attestation"}.pairs:
        if k notin ["journalRef", "signature"]:
          att{k} = copy(v)
    doc{"attestation"} = att
    for k in RunBoundCertKeys:
      if doc.hasKey(k):
        doc.delete(k)

    # canonical JSON: recursively sorted object keys
    proc canon(n: JsonNode): string =
      case n.kind
      of JObject:
        result = "{"
        var keys: seq[string] = @[]
        for k in n.keys:
          keys.add(k)
        keys.sort()
        for i, k in keys:
          if i > 0: result.add(",")
          result.add(escapeJson(k) & ":")
          result.add(canon(n{k}))
        result.add("}")
      of JArray:
        result = "["
        for i, e in n.elems:
          if i > 0: result.add(",")
          result.add(canon(e))
        result.add("]")
      of JString: result.add(escapeJson(n.getStr()))
      of JInt: result.add($n.getInt())
      of JFloat: result.add($n.getFloat())
      of JBool: result.add($n.getBool())
      else: result.add("null")
    result = canon(doc)

  var pairs: seq[string] = @[]
  for path in vaultCertificatePaths(vaultDir):
    pairs.add(splitFile(path).name & "=" &
      sha256Hex(replayProjection(parseFile(path))))
  pairs.sort()
  var h = initSha_256()
  for p in pairs:
    h.update(sha256Hex(p))
  sha256Hex($h.digest())

proc vaultCertCount(vaultDir: string): int =
  vaultCertificatePaths(vaultDir).len

proc targetEntry(report: JsonNode; suffix: string): JsonNode =
  ## Entry lookup by the target's last "::" segment — the producer's match
  ## key; report names are the full "::"-joined LLBC declaration path
  ## ("axiom_rust_probe::add_u8"). endsWith("::add_u8") cannot collide with
  ## "::add_u8_mutant".
  for t in report{"targets"}.elems:
    if t{"name"}.getStr().endsWith("::" & suffix):
      return t
  nil

proc addressabilityLine(stdErr: string): string =
  ## (issue #219) The lane's ADDRESSABILITY observable, verbatim — the last
  ## `[AXIOM][rust-lane] addressability: named=… skipped=…` line on stderr.
  ## "" when the line is absent (which is what the assertions fail on). It
  ## rides the EXISTING lane log channel: no report field carries these
  ## numbers (schema stays axiom.report.v1).
  for l in stdErr.splitLines():
    if l.contains("[AXIOM][rust-lane] addressability: named="):
      result = l.strip()

proc addressabilityNumbers(line: string): seq[int] =
  ## The (named, skipped) pair as the line's OWN labels spell it — parsed from
  ## the printed text, never re-derived from JSON. `named` is the
  ## enumeration's addressable decls and `skipped` their complement; the raw
  ## fun_decl count is NOT repeated on this line (the run-coverage line's
  ## `total=` owns it), so closure is checked against `coverage.total`.
  for label in ["named=", "skipped="]:
    let at = line.find(label)
    if at < 0: return @[]
    var i = at + label.len
    var digits = ""
    while i < line.len and line[i] in {'0'..'9'}:
      digits.add(line[i])
      inc i
    if digits.len == 0: return @[]
    result.add(parseInt(digits))

# ── Suite 1: positive — add_u8 verified, cert minted, N=3 determinism ──────

suite "rust lane product-CLI — positive: add_u8 verified, cert minted (N=3 determinism)":
  if extractionReady:
    let r1 = runLane(Repo, AxBin)
    let r2 = runLane(Repo, AxBin)
    let r3 = runLane(Repo, AxBin)

    test "full run ×3: exit 1 (the mutant's kernel decline CONFIRMS — " &
        "predicate v2 seals only run-made drift, so pre-existing worktree " &
        "state never demotes the observation); the report JSON is NOT on stdout":
      for r in @[r1, r2, r3]:
        check r.exitCode == 1
        check r.stdOut.len == 0 # plain prove prints nothing to stdout (measured)
        check r.stdErr.contains("[AXIOM][rust-lane] charon pinned='" &
          PinnedCharonIdentity & "'")

    test "vault cert-set digest identical across N=3; exactly two certs per " &
        "run (one positive + one claim-bound negative)":
      ## The digest is the canonical REPLAY projection (journal-chain binding
      ## fields excluded — see vaultCertSetDigest and the module header): raw
      ## cert bytes bind the run's local TrustCommit journal commit and are
      ## NOT byte-identical across runs.
      let d1 = vaultCertSetDigest(r1.vaultDir)
      check vaultCertSetDigest(r2.vaultDir) == d1
      check vaultCertSetDigest(r3.vaultDir) == d1
      check vaultCertCount(r1.vaultDir) == 2
      check vaultCertCount(r2.vaultDir) == 2
      check vaultCertCount(r3.vaultDir) == 2
      # the extraction identity (irHash-keyed filename) is identical across runs
      let names1: seq[string] =
        block:
          var n: seq[string] = @[]
          for path in vaultCertificatePaths(r1.vaultDir):
            n.add(splitFile(path).name)
          n.sort()
          n
      for r in @[r2, r3]:
        var n: seq[string] = @[]
        for path in vaultCertificatePaths(r.vaultDir):
          n.add(splitFile(path).name)
        n.sort()
        check n == names1

    test "minted cert: axiom.certificate.v3 with non-empty identity/evidence digests":
      let entry = targetEntry(r1.report, "add_u8")
      check not entry.isNil
      check entry{"status"}.getStr() == "verified"
      let certPath = entry{"certPath"}.getStr()
      check certPath.len > 0
      check fileExists(certPath)
      let cert = parseFile(certPath)
      check cert{"schemaVersion"}.getStr() == "axiom.certificate.v3"
      check cert{"identityDigest"}.getStr().len == 64
      check cert{"evidenceId"}.getStr().len == 64
      check cert{"kaaDigest"}.getStr().len == 64
      # content-addressed binding: the vault filename IS the entry's irHash
      check splitFile(certPath).name == entry{"irHash"}.getStr()

    test "trajectory report (§10.8 batch): SIX declared rows in declaration " &
        "order — add_u8 verified; mutant CONFIRMED kernel decline (failed); " &
        "the four cross-crate declared targets are fail-closed not-found " &
        "unknowns; every row carries (module, irHash); summary 1/6":
      let rep = r1.report
      check not rep.isNil
      check rep{"schemaVersion"}.getStr() == "axiom.report.v1"
      check rep{"subjectLane"}.getStr() == "rust"
      check rep{"charon"}{"ok"}.getBool() == true
      check rep{"charon"}{"pinned"}.getStr() == PinnedCharonIdentity

      # §10.8 §1/§5 — the lock IS the batch manifest: one row per declared
      # target, declaration order, never truncated to successful rows.
      check rep{"targets"}.elems.len == 6
      var names: seq[string] = @[]
      for t in rep{"targets"}.elems:
        names.add(t{"name"}.getStr())
        check t{"module"}.getStr().len > 0
        check not t{"irHash"}.isNil
        check t{"irHash"}.kind == JString
      check names == @[
        "axiom_rust_probe::add_u8",
        "axiom_rust_probe::add_u8_mutant",
        "axiom_u64_probe::u64_echo",
        "axiom_u64_probe::u64_seven_mutant",
        "axiom_u64_probe::u64_add",
        "axiom_u64_probe::u64_add_mutant"]

      let add = targetEntry(rep, "add_u8")
      check not add.isNil
      check add{"name"}.getStr() == "axiom_rust_probe::add_u8"
      check add{"module"}.getStr() ==
        "tests/fixtures/rust/axiom_rust_probe/src/lib.rs"
      check add{"status"}.getStr() == "verified"
      check add{"reason"}.getStr() == ""
      check add{"irHash"}.getStr().len == 64
      check add{"reused"}.isNil

      let mutant = targetEntry(rep, "add_u8_mutant")
      check not mutant.isNil
      check mutant{"name"}.getStr() == "axiom_rust_probe::add_u8_mutant"
      # The falsified spec is declined by the kernel and z3's refuting
      # candidate is replayed on the real toolchain → status "failed".
      # Predicate v2 (2026-11-03): the seal compares the worktree
      # RELATIVELY pre/post, so pre-existing dirt (this workstream's own
      # uncommitted changes, untracked files) cannot demote the
      # observation — only run-made drift can (the drift probe's subject).
      check mutant{"blockStage"}.getStr() == "kernel"
      check mutant{"status"}.getStr() == "failed"
      check mutant{"reason"}.getStr().startsWith(KernelConfirmedPrefix)
      check mutant{"reason"}.getStr().contains("counterexample CONFIRMED")
      check mutant{"irHash"}.getStr().len == 64
      # #1174 replay/disproof claim binding: the confirmed disproof persists a
      # claim-bound negative (certRed) certificate; the row names its path.
      check mutant{"disproofCertProblem"}.isNil
      let dp = mutant{"disproofCertPath"}.getStr()
      check dp.len > 0
      check fileExists(dp)
      let dc = parseFile(dp)
      check dc{"schemaVersion"}.getStr() == "axiom.certificate.v3"
      check dc{"status"}.getStr() == "certRed"
      check dc{"reason"}.getStr() == "claim-derived"
      check dc{"solverStatus"}.getStr() == "sat"
      check dc{"claimBindingContract"}.getStr() == "claim-v1"
      check dc{"claimId"}.getStr().len == 64
      check dc{"specificationId"}.getStr().len == 64
      check dc{"policyId"}.getStr() == "apV1"
      check dc{"functionName"}.getStr() == "add_u8_mutant"
      check dc{"subjectCommit"}.getStr().len == 40
      check r1.stdErr.contains(
        "[AXIOM][rust-lane] DISPROVED certificate persisted: " &
        "axiom_rust_probe::add_u8_mutant -> ")

      # Declared symbols the extracted document does not carry are NOT
      # silently dropped: each is a fail-closed not-found row (visible, with
      # its declared module, and an EMPTY irHash — never a fabricated id).
      for suffix in ["u64_echo", "u64_seven_mutant", "u64_add",
                     "u64_add_mutant"]:
        let row = targetEntry(rep, suffix)
        check not row.isNil
        check row{"module"}.getStr() ==
          "tests/fixtures/rust/axiom_u64_probe/src/lib.rs"
        check row{"status"}.getStr() == "unknown"
        check row{"irHash"}.getStr() == ""
        check row{"reason"}.getStr().startsWith(
          "producer: subject canonical producer failed: ")
        check row{"reason"}.getStr().contains("not found in fun_decls")

      check rep{"summary"}{"verified"}.getInt() == 1
      check rep{"summary"}{"timeoutCount"}.getInt() == 0
      check rep{"summary"}{"statusCounts"}{"verified"}.getInt() == 1
      check rep{"summary"}{"statusCounts"}{"error"}.getInt() == 0
      check rep{"summary"}{"failedCount"}.getInt() >= 1
      check rep{"summary"}{"statusCounts"}{"failed"}.getInt() == 1
      check rep{"summary"}{"statusCounts"}{"unknown"}.getInt() == 4
      check rep{"coverage"}{"addressable"}.getInt() == 6
      check r1.stdErr.contains(LaneDoneLine)
      check r1.stdErr.contains("[AXIOM][rust-lane] verified: axiom_rust_probe::add_u8 → ")

    test "addressability (issue #219): the enumeration's ledger is on stderr " &
        "and closes against the run-coverage total — named + skipped == " &
        "coverage total; no report field carries it":
      for r in @[r1, r2, r3]:
        let line = addressabilityLine(r.stdErr)
        check line.len > 0
        check line.startsWith("[AXIOM][rust-lane] addressability: named=")
        let n = addressabilityNumbers(line)
        check n.len == 2
        check n[0] > 0 # the enumeration's addressable decls
        check n[0] >= 0 and n[1] >= 0
        # closure against the SAME measured denominator the coverage line
        # reports. Under §10.8 batch mode the selected candidate set is the
        # DECLARED manifest, so the enumeration's addressable count (`named`)
        # and `coverage.addressable` are different numbers by construction.
        let total = r.report{"coverage"}{"total"}.getInt()
        check total > 0
        check n[0] + n[1] == total
        check r.report{"coverage"}{"addressable"}.getInt() == 6
      # The numbers are LOG-ONLY: the report document keeps its v1 shape.
      check r1.report{"coverage"}{"skipped"}.isNil
      check r1.report{"coverage"}{"named"}.isNil

    test "lane re-extracts every run into the state workDir (the committed " &
        "fixture LLBC is never consumed)":
      # workDir = <state>/.axiom/rust-lane/sha256(absolute projectAbs)[0:16]
      # (§10 identity discipline: the engine absolutizes --project
      # unconditionally — the CWD-relative spelling is convenience, never
      # identity; a relative spelling must not key the lane workDir).
      let laneDirHash = sha256Hex(absolutePath(Repo / ProjectArg))[0 ..< 16]
      for r in @[r1, r2, r3]:
        check fileExists(r.stateDir / ".axiom" / "rust-lane" / laneDirHash /
                         "subject.llbc")

    test "deliberate PRE-EXISTING worktree noise does not seal — a fresh " &
        "untracked file around a full run still CONFIRMS the mutant " &
        "(predicate v2: noise on both sides of the relative comparison)":
      # The restoration's acceptance witness, mirroring the very scenario of
      # docs/spec/build_metadata_stamp_porcelain_quirk.md (there: the build
      # stamp; here: a throwaway untracked file created BEFORE the run and
      # removed after). The noise is present on both sides of the seal's
      # pre/post comparison, so the mutant's kernel decline must still land
      # CONFIRMED (status "failed", exit 1) — the honest unconfirmed shape
      # is reachable only through run-made drift (the drift probe).
      let noisePath = Repo / "_untracked_noise_drift_probe.txt"
      writeFile(noisePath,
        "pre-existing noise — must never seal a CONFIRMED counterexample\n")
      var r: LaneRun
      try:
        r = runLane(Repo, AxBin)
      finally:
        removeFile(noisePath)
      check r.exitCode == 1
      let rep = r.report
      check not rep.isNil
      let mutant = targetEntry(rep, "add_u8_mutant")
      check not mutant.isNil
      check mutant{"status"}.getStr() == "failed"
      check mutant{"reason"}.getStr().startsWith(KernelConfirmedPrefix)
      check mutant{"reason"}.getStr().contains("counterexample CONFIRMED")
      check rep{"summary"}{"failedCount"}.getInt() >= 1

# ── Suite 2: out-of-scope — --target is_zero ───────────────────────────────

suite "rust lane product-CLI — out-of-scope: --target is_zero":
  if extractionReady:
    let r = runLane(Repo, AxBin, extraArgs = @["--target", "is_zero"])

    test "exit 1 (unknown is unresolved under axiom.rust-lane.exit.v1); " &
        "zero certificates minted":
      check r.exitCode == 1
      check r.stdOut.len == 0
      check vaultCertCount(r.vaultDir) == 0

    test "trajectory report: exactly the is_zero target, in-subset unknown " &
        "with the zero-goal guard reason":
      let rep = r.report
      check not rep.isNil
      check rep{"targets"}.elems.len == 1
      let entry = targetEntry(rep, "is_zero")
      check not entry.isNil
      check entry{"status"}.getStr() == "unknown"
      check entry{"reason"}.getStr() == GuardZeroGoals
      check rep{"summary"}{"verified"}.getInt() == 0
      check rep{"summary"}{"statusCounts"}{"unknown"}.getInt() == 1

# ── Suite 3: unresolved target — canonicalTargetRefusal ────────────────────

suite "rust lane product-CLI — unresolved target: --target nosuch":
  if extractionReady:
    let r = runLane(Repo, AxBin, extraArgs = @["--target", "nosuch"])

    test "exit 3 (CliError INVALID_INPUT) with the canonical refusal on stderr; " &
        "no report document is produced at all":
      check r.exitCode == 3
      check r.stdOut.len == 0
      check r.stdErr.contains("--target nosuch resolved to no extraction " &
        "targets (NotFound or Ambiguous)")
      check r.stdErr.contains(
        "Refusing an implicit verification run on an unresolved target.")
      # target-RESOLUTION failures never produce a report: the lane returns
      # err before finish(), so not even a trajectory entry exists.
      check r.report.isNil
      check not fileExists(r.stateDir / "logs" / "ax_prove_trajectory.jsonl")
      check vaultCertCount(r.vaultDir) == 0

# ── Suite 4: perfect-ASI lever ──────────────────────────────────────────────

suite "rust lane product-CLI — perfect-ASI lever (AXIOM_REQUIRE_PERFECT_ASI=1)":
  if extractionReady:
    let r = runLane(Repo, AxBin,
      extraEnv = @[("AXIOM_REQUIRE_PERFECT_ASI", "1")])

    test "exit 1 — the lever flips only the exit projection, not the verdicts":
      # The verification itself is unchanged (add_u8 still verifies, the
      # mutant is still the confirmed failed target), so the report still
      # says verified=1; the lever keeps the exit at VERIFICATION_FAILURE(1)
      # via axProofShortcutExitCode's requirePerfectAsi branch (the base run
      # is already exit 1 through the failedCount rule — see suite 1).
      check r.exitCode == 1
      check r.stdOut.len == 0
      check not r.report.isNil
      check r.report{"summary"}{"verified"}.getInt() == 1

# ── Suite 5: charon absent — fail-closed ────────────────────────────────────
#
# Runs WITHOUT the extractionReady gate: absence is the subject. The pinned
# charon is overridden with a nonexistent path; the identity gate refuses
# before cargo (crNotFound) and EVERY declared target lands on the runner's
# verbatim reason.

suite "rust lane product-CLI — charon absent: fail-closed extraction":
  let r = runLane(Repo, AxBin, charonBin = "/nonexistent-charon")

  test "exit 1 (every target unresolved under axiom.rust-lane.exit.v1); " &
      "zero certificates; no verified claim anywhere":
    # exit 1 derivation (see the module header): the lane's exit is its own
    # versioned contract rustLaneExitCode (axiom.rust-lane.exit.v1). The
    # unknown-only report has failedCount==0 ∧ timeoutCount==0 ∧ verified==0,
    # but `unknown` counts are UNRESOLVED, never success: a run that
    # established no claim cannot exit 0. Fail-closed here means both: NO
    # verified claim, NO certificate, and a nonzero exit.
    check r.exitCode == 1
    check r.stdOut.len == 0
    check vaultCertCount(r.vaultDir) == 0

  test "every declared target unknown with the runner's crNotFound reason; " &
      "charon.ok=false in the report":
    let rep = r.report
    check not rep.isNil
    check rep{"charon"}{"ok"}.getBool() == false
    check rep{"charon"}{"reason"}.getStr().contains(
      "charon not found (pinned charon required): '/nonexistent-charon'")
    let add = targetEntry(rep, "add_u8")
    let mutant = targetEntry(rep, "add_u8_mutant")
    check not add.isNil
    check not mutant.isNil
    for entry in @[add, mutant]:
      check entry{"status"}.getStr() == "unknown"
      check entry{"reason"}.getStr().startsWith(CharonUnavailablePrefix)
      check entry{"reason"}.getStr().contains("crNotFound")
    check rep{"summary"}{"verified"}.getInt() == 0
    for t in rep{"targets"}.elems:
      check t{"status"}.getStr() != "verified"

# ── Suite 6: declaration-free guard obligations — axiom_guard_probe ─────────
#
# The guard-probe crate carries NO spec sidecar and NONE of its symbols are
# declared in the scope lock's rust_targets (which lists the rust_probe/u64
# targets). Under §10.8 the no-`--target` candidate set is the DECLARED
# manifest — which does not contain these symbols — so the declaration-free
# guard lane is addressed EXPLICITLY (one `--target` per symbol, the v1
# undeclared-target usage). Each run keeps the v1 single-target row shape and
# nothing may claim:
#   offset — one guard goal (a+b<256): kernel-declined, z3 confirms a
#            refuting candidate; counterexample confirmed by replay under
#            the recorded overflow-checking profile (overflow-checks=on,
#            debug-assertions=on; extraction witness AddChecked;
#            overflow-class observation, out-of-subset per §3 —
#            profile-bound, not language semantics). The panic
#            classification runs before the replay's worktree-stability
#            check, so a dirty (but stable) enclosing worktree still
#            confirms — the CONFIRMED class is asserted unconditionally.
#   bump0  — one guard goal (a+0<256): DISCHARGED by the kernel (receipt,
#            sorry-free); non-claiming — no certificate (undeclared)
#   echo   — no arithmetic → zero mechanical goals (the attempt still ran)
#   tri    — bool Switch collapsed to ite → zero mechanical goals (the
#            is_zero shape, now in-subset)
# Every run is unknown-only with failedCount==0 ∧ verified==0. Under
# axiom.rust-lane.exit.v1 an unresolved target is not a success, so each run
# exits 1 — the declaration-free attempts established no claim. Zero
# certificates, and the reason strings are deterministic by contract
# (N=3 equality on the offset run).
#
# Project resolution (measured, not assumed): the committed in-repo fixture
# when git tracks it (the --project argument of record), else — before the
# fixture commit lands in a worktree — a materialized tracked crate copy
# (the input contract's D1 subject collector is git-ls-files based; an
# untracked fixture fail-closes the LLBC↔source equivalence by design).

suite "rust lane product-CLI — guard probe: declaration-free attempts (explicit --target, N=3 determinism)":
  if extractionReady:
    let offset1 = runLane(Repo, AxBin, project = GuardProject,
                          extraArgs = @["--target", "offset"])
    let offset2 = runLane(Repo, AxBin, project = GuardProject,
                          extraArgs = @["--target", "offset"])
    let offset3 = runLane(Repo, AxBin, project = GuardProject,
                          extraArgs = @["--target", "offset"])
    let bumpRun = runLane(Repo, AxBin, project = GuardProject,
                          extraArgs = @["--target", "bump0"])
    let echoRun = runLane(Repo, AxBin, project = GuardProject,
                          extraArgs = @["--target", "echo"])
    let triRun = runLane(Repo, AxBin, project = GuardProject,
                         extraArgs = @["--target", "tri"])

    test "×3 offset runs: exit 1 everywhere (unknown-only is unresolved); " &
        "stdout empty; the pinned-charon log line":
      for r in @[offset1, offset2, offset3]:
        check r.exitCode == 1
        check r.stdOut.len == 0
        check r.stdErr.contains("[AXIOM][rust-lane] charon pinned='" &
          PinnedCharonIdentity & "'")
        check r.stdErr.contains(
          "[AXIOM][rust-lane] done: verified=0/1 failed=0 unknown=1 error=0")

    test "offset: ONE unknown target with the declined+sat, replay-CONFIRMED " &
        "reason class":
      let rep = offset1.report
      check not rep.isNil
      check rep{"schemaVersion"}.getStr() == "axiom.report.v1"
      check rep{"subjectLane"}.getStr() == "rust"
      check rep{"charon"}{"ok"}.getBool() == true
      check rep{"charon"}{"pinned"}.getStr() == PinnedCharonIdentity
      check rep{"targets"}.elems.len == 1

      let offset = targetEntry(rep, "offset")
      check not offset.isNil
      check offset{"name"}.getStr() == "axiom_guard_probe::offset"
      check offset{"status"}.getStr() == "unknown"
      let offReason = offset{"reason"}.getStr()
      check offReason.contains("guard attempt: 1 goal(s)")
      check offReason.contains("guard goal '")
      check offReason.contains("declined by kernel")
      check offReason.contains("VIOLATED")
      check offReason.contains("counterexample confirmed by replay")
      check offReason.contains("model script digest")
      check offReason.contains("not a declared-spec failure")
      # No raw model values, no panic text, no fallback wording: the
      # confirmed class retires the unconfirmed text entirely (the panic
      # observation is log-only; the record schema is unchanged).
      check not offReason.contains("define-fun")
      check not offReason.contains("attempt to add with overflow")
      check not offReason.contains("confirmation unavailable")
      check not offReason.contains("Z3 confirms a refuting candidate exists")

      check rep{"summary"}{"verified"}.getInt() == 0
      check rep{"summary"}{"failedCount"}.getInt() == 0
      check rep{"summary"}{"timeoutCount"}.getInt() == 0
      check rep{"summary"}{"statusCounts"}{"verified"}.getInt() == 0
      check rep{"summary"}{"statusCounts"}{"failed"}.getInt() == 0
      check rep{"summary"}{"statusCounts"}{"unknown"}.getInt() == 1
      check rep{"summary"}{"statusCounts"}{"error"}.getInt() == 0

    test "bump0: one guard goal DISCHARGED by the kernel — non-claiming " &
        "(undeclared), no certificate":
      let rep = bumpRun.report
      check not rep.isNil
      check bumpRun.exitCode == 1
      check bumpRun.stdOut.len == 0
      check rep{"targets"}.elems.len == 1
      let bump = targetEntry(rep, "bump0")
      check not bump.isNil
      check bump{"name"}.getStr() == "axiom_guard_probe::bump0"
      check bump{"status"}.getStr() == "unknown"
      let bumpReason = bump{"reason"}.getStr()
      check bumpReason.contains("guard attempt: 1 goal(s)")
      check bumpReason.contains(GuardDischargedPrefix)
      check bumpReason.contains("kernel receipt, sorry-free")
      check bumpReason.contains("non-claiming — no certificate (undeclared)")

    test "echo: no arithmetic → zero mechanical goals (the attempt ran)":
      let rep = echoRun.report
      check not rep.isNil
      check echoRun.exitCode == 1
      check echoRun.stdOut.len == 0
      check rep{"targets"}.elems.len == 1
      let echoEntry = targetEntry(rep, "echo")
      check not echoEntry.isNil
      check echoEntry{"name"}.getStr() == "axiom_guard_probe::echo"
      check echoEntry{"status"}.getStr() == "unknown"
      check echoEntry{"reason"}.getStr() == GuardZeroGoals

    test "tri: the bool Switch collapse stays in-subset; zero mechanical goals":
      let rep = triRun.report
      check not rep.isNil
      check triRun.exitCode == 1
      check triRun.stdOut.len == 0
      check rep{"targets"}.elems.len == 1
      let tri = targetEntry(rep, "tri")
      check not tri.isNil
      check tri{"name"}.getStr() == "axiom_guard_probe::tri"
      check tri{"status"}.getStr() == "unknown"
      check tri{"reason"}.getStr() == GuardZeroGoals

    test "NO certificate in any fresh vault — discharged guards and " &
        "declined+sat attempts are non-claiming (undeclared), nothing mints":
      for r in @[offset1, offset2, offset3, bumpRun, echoRun, triRun]:
        check vaultCertCount(r.vaultDir) == 0

    test "N=3 determinism (offset): identical {name,status} sets, identical " &
        "reason strings (deterministic by contract), identical summary":
      proc runProjection(r: LaneRun): string =
        ## The deterministic lane projection: the sorted
        ## name|status|reason triples + the summary document.
        var triples: seq[string] = @[]
        for t in r.report{"targets"}.elems:
          triples.add(t{"name"}.getStr() & "|" & t{"status"}.getStr() & "|" &
            t{"reason"}.getStr())
        triples.sort()
        triples.join("\n") & "\n--\n" & $r.report{"summary"}
      check runProjection(offset2) == runProjection(offset1)
      check runProjection(offset3) == runProjection(offset1)

# ── Suite 7: impl-method identity — axiom_impl_probe (DEBT#510 closure) ──────
#
# The impl-identity fixture pins the DEBT#510 addressing contract on the real
# product CLI: a bare last segment that TWO OR MORE decls share is an explicit
# Ambiguous INVALID_INPUT refusal naming every owner-qualified candidate
# (never a silent first document-order match), and the exact structured name
# binds exactly one decl whose OWN honest reason flows into the report:
#   speak / add_u8 (bare)  → exit 3, the Ambiguous refusal on stderr, NO
#                            report document (a resolution refusal never
#                            reaches finish() — measured: no trajectory file)
#   m1::Dog::speak (exact) → exit 1, ONE unknown target whose name IS the
#                            requested structured full name; Stage 2B now
#                            admits the anonymous &self/constant body, so the
#                            target resolves to the undeclared guard-attempt
#                            path ("no derivable guard obligation") and
#                            establishes no claim — the lane exits fail-closed
#   m2::Cat::speak (exact) → the same shape on m2 — the selection is
#                            identity-driven, not first-match (Dog and Cat
#                            are distinct decls with distinct modules)
#   m1::add_u8 (exact)     → exit 1, ONE unknown target on the declaration-
#                            free guard-attempt path (kernel-declined + Z3
#                            SAT, unconfirmed — the replay binds only
#                            src/lib.rs and add_u8 lives in m1, so the
#                            harness cannot splice it; the honest
#                            overflow-discretion fallback text stays
#                            verbatim, and the reason is deterministic
#                            across runs: every embedded digest is
#                            input-derived, never a raw model value)

suite "rust lane product-CLI — impl identity: DEBT#510 ambiguity + structured names (axiom_impl_probe)":
  if extractionReady:
    let bareSpeak = runLane(Repo, AxBin, project = ImplProject,
                            extraArgs = @["--target", "speak"])
    let bareAdd = runLane(Repo, AxBin, project = ImplProject,
                          extraArgs = @["--target", "add_u8"])
    let dogSpeak = runLane(Repo, AxBin, project = ImplProject,
                           extraArgs = @["--target",
                             "axiom_impl_probe::m1::Dog::speak"])
    let catSpeak = runLane(Repo, AxBin, project = ImplProject,
                           extraArgs = @["--target",
                             "axiom_impl_probe::m2::Cat::speak"])
    let m1AddA = runLane(Repo, AxBin, project = ImplProject,
                         extraArgs = @["--target",
                           "axiom_impl_probe::m1::add_u8"])
    let m1AddB = runLane(Repo, AxBin, project = ImplProject,
                         extraArgs = @["--target",
                           "axiom_impl_probe::m1::add_u8"])

    test "(A) bare 'speak' → exit 3 INVALID_INPUT; the Ambiguous refusal " &
        "names BOTH owner-qualified fullNames on stderr; no report document":
      check bareSpeak.exitCode == 3
      check bareSpeak.stdOut.len == 0
      check bareSpeak.stdErr.contains("--target speak resolved to more than " &
        "one extraction target (Ambiguous): axiom_impl_probe::m1::Dog::speak, " &
        "axiom_impl_probe::m2::Cat::speak. The rust lane requires exactly one " &
        "match.")
      # A resolution refusal returns before finish(): no trajectory entry,
      # hence no report document at all.
      check bareSpeak.report.isNil

    test "(D) bare 'add_u8' → exit 3 Ambiguous across the m1/m2 pair " &
        "(the DEBT#510 same-last-segment pair, both candidates named)":
      check bareAdd.exitCode == 3
      check bareAdd.stdOut.len == 0
      check bareAdd.stdErr.contains("--target add_u8 resolved to more than " &
        "one extraction target (Ambiguous): axiom_impl_probe::m1::add_u8, " &
        "axiom_impl_probe::m2::add_u8. The rust lane requires exactly one " &
        "match.")
      check bareAdd.report.isNil

    test "(B) exact 'axiom_impl_probe::m1::Dog::speak' → exit 1; ONE unknown " &
        "target whose NAME is the structured full name (the impl method is " &
        "ADDRESSABLE and its anonymous &self body is admitted); undeclared " &
        "guard-attempt reason; zero certificates":
      check dogSpeak.exitCode == 1
      check dogSpeak.stdOut.len == 0
      check vaultCertCount(dogSpeak.vaultDir) == 0
      let rep = dogSpeak.report
      check not rep.isNil
      check rep{"targets"}.elems.len == 1
      let entry = rep{"targets"}.elems[0]
      check entry{"name"}.getStr() == "axiom_impl_probe::m1::Dog::speak"
      check entry{"status"}.getStr() == "unknown"
      let reason = entry{"reason"}.getStr()
      check reason == "no derivable guard obligation (attempt ran; " &
        "zero mechanical goals)"
      check rep{"summary"}{"verified"}.getInt() == 0
      check rep{"summary"}{"statusCounts"}{"unknown"}.getInt() == 1

    test "(C) exact 'axiom_impl_probe::m2::Cat::speak' → the SAME shape on " &
        "m2 — the selection is identity-driven (Dog and Cat are DISTINCT " &
        "decls, not a first document-order match)":
      check catSpeak.exitCode == 1
      check catSpeak.stdOut.len == 0
      check vaultCertCount(catSpeak.vaultDir) == 0
      let rep = catSpeak.report
      check not rep.isNil
      check rep{"targets"}.elems.len == 1
      let entry = rep{"targets"}.elems[0]
      check entry{"name"}.getStr() == "axiom_impl_probe::m2::Cat::speak"
      check entry{"status"}.getStr() == "unknown"
      let reason = entry{"reason"}.getStr()
      check reason == "no derivable guard obligation (attempt ran; " &
        "zero mechanical goals)"
      check rep{"summary"}{"statusCounts"}{"unknown"}.getInt() == 1

    test "(E) exact 'axiom_impl_probe::m1::add_u8' → exit 1; the undeclared " &
        "guard-attempt reason (kernel-declined + Z3 SAT, UNCONFIRMED — the " &
        "replay binds only src/lib.rs; add_u8 lives in m1); deterministic " &
        "reason across runs":
      for r in @[m1AddA, m1AddB]:
        check r.exitCode == 1
        check r.stdOut.len == 0
        check vaultCertCount(r.vaultDir) == 0
        let rep = r.report
        check not rep.isNil
        check rep{"targets"}.elems.len == 1
        let entry = rep{"targets"}.elems[0]
        check entry{"name"}.getStr() == "axiom_impl_probe::m1::add_u8"
        check entry{"status"}.getStr() == "unknown"
        let reason = entry{"reason"}.getStr()
        check reason.startsWith("guard attempt: 1 goal(s); guard goal '")
        check reason.contains("declined by kernel")
        check reason.contains("Z3 confirms a refuting candidate exists")
        check reason.contains("counterexample confirmation unavailable " &
          "(overflow-discretion class, out-of-subset per §3)")
        check rep{"summary"}{"statusCounts"}{"unknown"}.getInt() == 1
      check m1AddB.report{"targets"}.elems[0]{"reason"}.getStr() ==
        m1AddA.report{"targets"}.elems[0]{"reason"}.getStr()

    test "(F) addressability (issue #219): the fixture's scalar-owner impl is " &
        "reported as a SKIP — documented UNADDRESSABLE scope, made COUNTABLE " &
        "on the lane log, not widened; the ledger closes":
      # axiom_impl_probe declares an `impl u8` method (core::num::<impl
      # u8>::wrapping_add): no nominal owner path (Q11), so the enumeration
      # skips it and the addressability ledger must account for it. The
      # addressable side is the 7 free/inherent-impl decls the suite addresses
      # above; the fixture carries 8 fun_decls in total.
      let line = addressabilityLine(dogSpeak.stdErr)
      check line.len > 0
      check line.contains("impl-owner-unaddressable=")
      let n = addressabilityNumbers(line)
      check n.len == 2
      check n[0] == 7 # the 7 structured-name-addressable decls
      check n[1] == 1 # the scalar-owner prototype
      check n[0] + n[1] ==
        dogSpeak.report{"coverage"}{"total"}.getInt() # == 8, measured

# ─── Suite 8: u64 boundary types (axiom_u64_probe, ③ u64-scalar-2026-11-02) ──

## The u64 project root: the same tracked-vs-materialized rule, measured the
## same way (git ls-files). Pre-landing (untracked fixture) the lane runs
## against a materialized throwaway git crate; post-landing (CI) the in-repo
## tracked path is used.
let U64FixtureTracked = gitQuery(
  Repo / "tests" / "fixtures" / "rust" / "axiom_u64_probe",
  "ls-files -- src/lib.rs").len > 0
const ProjectArgU64 = "tests/fixtures/rust/axiom_u64_probe"
let U64Project = (if U64FixtureTracked: ProjectArgU64
                  else: materializeTrackedCrate(
                    Repo / "tests" / "fixtures" / "rust" / "axiom_u64_probe",
                    "ax_rust_lane_u64_subject"))
if not U64FixtureTracked:
  echo "NOTE: the u64 fixture is not git-tracked in this worktree — the " &
       "u64-boundary scenario runs against a materialized tracked crate " &
       "(the in-repo path is used once the fixture commit lands)"

suite "rust lane product-CLI — u64 boundary: echo verified, mutant " &
    "kernel-decline, add verified (axiom_u64_probe, v1.2 wall retired)":
  if extractionReady:
    let echoRun = runLane(Repo, AxBin, project = U64Project,
                          extraArgs = @["--target",
                            "axiom_u64_probe::u64_echo"])
    let mutantRun = runLane(Repo, AxBin, project = U64Project,
                            extraArgs = @["--target",
                              "axiom_u64_probe::u64_seven_mutant"])
    let addRun = runLane(Repo, AxBin, project = U64Project,
                         extraArgs = @["--target",
                           "axiom_u64_probe::u64_add"])
    let sevenRun = runLane(Repo, AxBin, project = U64Project,
                           extraArgs = @["--target",
                             "axiom_u64_probe::u64_seven"])

    test "(A) u64_echo (declared) → exit 0; verified with ONE certificate; " &
        "the cert filename IS the entry's irHash (content-addressed)":
      check echoRun.exitCode == 0
      check echoRun.stdOut.len == 0
      check vaultCertCount(echoRun.vaultDir) == 1
      let rep = echoRun.report
      check not rep.isNil
      check rep{"targets"}.elems.len == 1
      let entry = rep{"targets"}.elems[0]
      check entry{"name"}.getStr() == "axiom_u64_probe::u64_echo"
      check entry{"status"}.getStr() == "verified"
      check entry{"reason"}.getStr() == ""
      check entry{"irHash"}.getStr().len == 64
      let certPath = entry{"certPath"}.getStr()
      check certPath.len > 0
      check fileExists(certPath)
      check splitFile(certPath).name == entry{"irHash"}.getStr()
      check rep{"summary"}{"verified"}.getInt() == 1
      check rep{"summary"}{"statusCounts"}{"verified"}.getInt() == 1

    test "(B) u64_seven_mutant (declared) -> kernel decline CONFIRMED - the " &
        "refuting model replays on the real toolchain (failed, exit 1) in " &
        "a materialized crate AND in a dirty tracked checkout (predicate " &
        "v2 seals only run-made drift). ONE claim-bound negative certificate":
      let rep = mutantRun.report
      check not rep.isNil
      check rep{"targets"}.elems.len == 1
      let entry = rep{"targets"}.elems[0]
      check entry{"name"}.getStr() == "axiom_u64_probe::u64_seven_mutant"
      check entry{"blockStage"}.getStr() == "kernel"
      # Predicate v2 (2026-11-03): the pre/post worktree comparison is
      # relative, so BOTH subject bindings confirm — the materialized
      # throwaway crate (its own git repo) and the tracked in-repo fixture
      # under an enclosing dirty worktree (pre-existing dirt sits on both
      # sides of the comparison). Run-made drift stays the drift probe's
      # subject.
      check mutantRun.exitCode == 1
      check entry{"status"}.getStr() == "failed"
      check entry{"reason"}.getStr().startsWith(KernelConfirmedPrefix)
      check entry{"reason"}.getStr().contains("counterexample CONFIRMED")
      check rep{"summary"}{"failedCount"}.getInt() == 1
      check rep{"summary"}{"statusCounts"}{"failed"}.getInt() == 1
      # #1174 replay/disproof claim binding: the confirmed disproof persists
      # a claim-bound negative (certRed) certificate; no positive cert.
      check entry{"disproofCertProblem"}.isNil
      let dp = entry{"disproofCertPath"}.getStr()
      check dp.len > 0
      check fileExists(dp)
      check vaultCertCount(mutantRun.vaultDir) == 1
      let dc = parseFile(dp)
      check dc{"schemaVersion"}.getStr() == "axiom.certificate.v3"
      check dc{"status"}.getStr() == "certRed"
      check dc{"reason"}.getStr() == "claim-derived"
      check dc{"solverStatus"}.getStr() == "sat"
      check dc{"claimBindingContract"}.getStr() == "claim-v1"
      check dc{"functionName"}.getStr() == "u64_seven_mutant"
      check dc{"subjectCommit"}.getStr().len == 40
      var sawTarget = false
      var sawAgree = false
      if dc{"counterExample"}.kind == JArray:
        for item in dc{"counterExample"}.items:
          let witnessLine = item.getStr()
          if witnessLine.startsWith("witness.target=") and
              witnessLine.endsWith("::u64_seven_mutant"):
            sawTarget = true
          if witnessLine == "replay.verdict=rvAgree":
            sawAgree = true
      check sawTarget
      check sawAgree
      check mutantRun.stdOut.len == 0

    test "(C) u64_add (declared, v1.2) → exit 0; verified with ONE " &
        "certificate — full-width '+' discharges via the closed-form " &
        "obligation `a + b ≤ 2^64−1` (the wall is retired; the retired " &
        "reason survives only as the greppable named constant)":
      check addRun.exitCode == 0
      check addRun.stdOut.len == 0
      check vaultCertCount(addRun.vaultDir) == 1
      let rep = addRun.report
      check not rep.isNil
      check rep{"targets"}.elems.len == 1
      let entry = rep{"targets"}.elems[0]
      check entry{"name"}.getStr() == "axiom_u64_probe::u64_add"
      check entry{"status"}.getStr() == "verified"
      check entry{"reason"}.getStr() == ""
      check entry{"irHash"}.getStr().len == 64
      let certPath = entry{"certPath"}.getStr()
      check certPath.len > 0
      check fileExists(certPath)
      check splitFile(certPath).name == entry{"irHash"}.getStr()
      check rep{"summary"}{"verified"}.getInt() == 1
      check rep{"summary"}{"statusCounts"}{"verified"}.getInt() == 1

    test "(D) u64_seven (undeclared, spec exists but not declared) → " &
        "exit 1; the declaration-free guard attempt with ZERO mechanical " &
        "goals (the constant body has no guard obligation); no certificate. " &
        "Unknown is unresolved: the run established no claim":
      check sevenRun.exitCode == 1
      check sevenRun.stdOut.len == 0
      check vaultCertCount(sevenRun.vaultDir) == 0
      let rep = sevenRun.report
      check not rep.isNil
      check rep{"targets"}.elems.len == 1
      let entry = rep{"targets"}.elems[0]
      check entry{"name"}.getStr() == "axiom_u64_probe::u64_seven"
      check entry{"status"}.getStr() == "unknown"
      check entry{"reason"}.getStr() == GuardZeroGoals
      check rep{"summary"}{"statusCounts"}{"unknown"}.getInt() == 1

# ── Suite 9: §10.8 batch orchestration — declared rows + per-target sidecar
#    + resume ────────────────────────────────────────────────────────────────
#
# One no-`--target` invocation over the multi-target declared lock emits ONE
# axiom.report.v1 with N=6 declared rows (declaration order), one certificate
# for the proven target, and one §6c identity sidecar per target under
# `<state>/.axiom/rust-lane/<sha256(projectAbs)[0:16]>/targets/<sha256(module
# || 0x00 || symbol)>/`. The second run over the SAME state+vault re-proves
# the failed target and REUSES the proven certificate (`reused: true`) — the
# identity section is byte-identical (the §10.8 §6 deterministic projection).

suite "rust lane product-CLI — §10.8 batch: declared rows, per-target sidecar, resume":
  if extractionReady:
    let env = freshLaneEnv(Repo)
    let b1 = runLaneInEnv(Repo, AxBin, env)
    let laneDir = env.stateDir / ".axiom" / "rust-lane" /
      sha256Hex(absolutePath(Repo / ProjectArg))[0 ..< 16]
    const BatchModule = "tests/fixtures/rust/axiom_rust_probe/src/lib.rs"
    let addSidecarPath = laneDir / "targets" /
      sha256Hex(BatchModule & "\x00" & "axiom_rust_probe::add_u8") /
      "skreport-identity.json"
    let mutantSidecarPath = laneDir / "targets" /
      sha256Hex(BatchModule & "\x00" & "axiom_rust_probe::add_u8_mutant") /
      "skreport-identity.json"
    let addIdentity1 =
      if fileExists(addSidecarPath): $parseFile(addSidecarPath){"identity"}
      else: ""
    let binding1 =
      if fileExists(addSidecarPath):
        parseFile(addSidecarPath){"binding"}{"payloadSha256"}.getStr()
      else: ""
    let b2 = runLaneInEnv(Repo, AxBin, env)

    test "one invocation → ONE axiom.report.v1 with the six declared rows in " &
        "declaration order, each carrying (module, irHash); coverage honesty":
      let rep = b1.report
      check not rep.isNil
      check rep{"schemaVersion"}.getStr() == "axiom.report.v1"
      check rep{"targets"}.elems.len == 6
      var names: seq[string] = @[]
      for t in rep{"targets"}.elems:
        names.add(t{"name"}.getStr())
        check t{"module"}.getStr().len > 0
        check not t{"irHash"}.isNil
      check names == @[
        "axiom_rust_probe::add_u8",
        "axiom_rust_probe::add_u8_mutant",
        "axiom_u64_probe::u64_echo",
        "axiom_u64_probe::u64_seven_mutant",
        "axiom_u64_probe::u64_add",
        "axiom_u64_probe::u64_add_mutant"]
      # §10.8 §5 — addressable = declared batch size; total = the measured
      # raw declaration count of the extracted fixture document (3).
      check rep{"coverage"}{"addressable"}.getInt() == 6
      check rep{"coverage"}{"total"}.getInt() == 3
      check rep{"coverage"}{"guardAttempted"}.getInt() == 0
      check b1.exitCode == 1
      check b1.stdOut.len == 0

    test "§10.8 §3: per-target sidecars under the per-target state roots; " &
        "each binds the aggregate payload; no root identityBundleDigest":
      check fileExists(addSidecarPath)
      check fileExists(mutantSidecarPath)
      let side = parseFile(addSidecarPath)
      check side{"schemaVersion"}.getStr() == "axiom.skreport-identity.v3"
      check side{"identity"}{"claim"}{"symbol"}.getStr() ==
        "axiom_rust_probe::add_u8"
      check side{"binding"}{"payloadSha256"}.getStr().len == 64
      # the production-time binding chain of the FIRST run, recomputed purely
      # over its final aggregate payload (the same §6c rule; the batch has no
      # root digest). The sidecar was rewritten by the resume run, so this
      # compares the captured first-run value.
      check binding1 == sha256Hex(sortedCanonicalJson(b1.report))
      check b1.report{"identityBundleDigest"}.isNil
      # a declared-but-absent target has no measured subject identity → no
      # sidecar (all-or-nothing per target, never a fabricated identity)
      let u64Key = sha256Hex(
        "tests/fixtures/rust/axiom_u64_probe/src/lib.rs" & "\x00" &
        "axiom_u64_probe::u64_echo")
      check not fileExists(laneDir / "targets" / u64Key /
                           "skreport-identity.json")

    test "§10.8 §4: the re-run reuses only the proven certificate — normal " &
        "status + identity, `reused: true`; the failed target re-proves":
      check b2.exitCode == 1
      check not b2.report.isNil
      check vaultCertCount(env.vaultDir) == 2
      let add2 = targetEntry(b2.report, "add_u8")
      check not add2.isNil
      check add2{"status"}.getStr() == "verified"
      check not add2{"reused"}.isNil
      check add2{"reused"}.getBool() == true
      check add2{"irHash"}.getStr() ==
        targetEntry(b1.report, "add_u8"){"irHash"}.getStr()
      let mutant2 = targetEntry(b2.report, "add_u8_mutant")
      check not mutant2.isNil
      check mutant2{"status"}.getStr() == "failed"
      check mutant2{"reused"}.isNil # no positive certificate -> a fresh proof
      check mutant2{"disproofCertPath"}.getStr() ==
        targetEntry(b1.report, "add_u8_mutant"){"disproofCertPath"}.getStr()
      check fileExists(mutant2{"disproofCertPath"}.getStr())
      # a resumed run differs only in the `reused` flags: the identity
      # section is byte-identical to the first production-time measurement.
      check fileExists(addSidecarPath)
      check $parseFile(addSidecarPath){"identity"} == addIdentity1

    test "§10.8 §6: deterministic — row identity fields and summary identical " &
        "across the two runs":
      proc rowProjection(rep: JsonNode): string =
        var parts: seq[string] = @[]
        for t in rep{"targets"}.elems:
          parts.add(t{"name"}.getStr() & "|" & t{"module"}.getStr() & "|" &
            t{"irHash"}.getStr() & "|" & t{"status"}.getStr() & "|" &
            t{"reason"}.getStr())
        parts.join("\n")
      check rowProjection(b2.report) == rowProjection(b1.report)
      check b2.report{"summary"} == b1.report{"summary"}

# ── Suite 10: §10.8 §1 — an empty declared manifest fails closed ───────────
#
# The refusal precedes extraction: no charon run, no certificate, no report —
# the engine's INVALID_INPUT channel (exit 3). Needs no extraction toolchain.

suite "rust lane product-CLI — §10.8 batch: empty declared manifest is INVALID_INPUT":
  let env = freshLaneEnv(Repo)
  writeFile(env.stateDir / "data" / "verification_scope.lock",
            "{\n  \"rust_targets\": [],\n  \"vksRust\": 0\n}\n")
  putEnv("AXIOM_STATE_DIR", env.stateDir)
  putEnv("AXIOM_PROVE_VAULT_DIR", env.vaultDir)
  putEnv(CharonBinEnv, "/nonexistent-charon") # never reached
  let cli = runCli(AxBin, @["prove", "--project", ProjectArg], Repo)
  delEnv(CharonBinEnv)
  delEnv("AXIOM_STATE_DIR")
  delEnv("AXIOM_PROVE_VAULT_DIR")

  test "exit 3 (CliError INVALID_INPUT) before any extraction side effect":
    check cli.exitCode == 3
    check cli.stdOut.len == 0
    check cli.stdErr.contains(
      "batch mode (no --target) requires a non-empty declared rust_targets " &
      "manifest (fail-closed)")
    check vaultCertCount(env.vaultDir) == 0

const FeatureMarker = ".axiom-rust-features-v1"

func rustNamespace(env: LaneEnv): string =
  env.stateDir / ".axiom" / "rust-lane"

proc declareFeatures(env: LaneEnv; features: openArray[string]) =
  let path = env.stateDir / "data" / "verification_scope.lock"
  let lock = parseFile(path)
  for target in lock["rust_targets"]:
    target["features"] = %features
  writeFile(path, $lock)

proc markerEntries(root: string): seq[(PathComponent, string)] =
  for kind, name in walkDir(root / FeatureMarker, relative = true):
    result.add((kind, name))

proc artifactSnapshot(root: string): seq[string] =
  for path in walkDirRec(root,
      yieldFilter = {pcFile, pcDir, pcLinkToFile, pcLinkToDir},
      relative = true, checkDir = true):
    let full = root / path
    if symlinkExists(full): result.add(path & " -> " & expandSymlink(full))
    elif dirExists(full): result.add(path & "/")
    else: result.add(path & ": " & sha256Hex(readFile(full)))
  result.sort()

template expectAdmitted(env: LaneEnv; canonicalFeatures: string) =
  block:
    let r = runLaneInEnv(Repo, AxBin, env,
                         charonBin = env.stateDir / "missing-charon")
    check r.exitCode == 1
    check r.stdErr.contains("[AXIOM][rust-lane] extraction failed: charon not found")
    check vaultCertCount(env.vaultDir) == 0
    for root in [rustNamespace(env), env.vaultDir]:
      check not symlinkExists(root / FeatureMarker)
      check markerEntries(root) == @[(pcDir, sha256Hex(canonicalFeatures))]

template expectScopeRefusal(env: LaneEnv; subject: string = ProjectArg;
                            flags: seq[string] = @[]) =
  block:
    let stateBefore = artifactSnapshot(env.stateDir)
    let vaultBefore = artifactSnapshot(env.vaultDir)
    let r = runLaneInEnv(Repo, AxBin, env, project = subject, extraArgs = flags,
                         charonBin = env.stateDir / "missing-charon")
    check r.exitCode == 3
    check r.stdErr.contains("Rust feature scope")
    check not r.stdErr.contains("[AXIOM][rust-lane] charon pinned=")
    check artifactSnapshot(env.stateDir) == stateBefore
    check artifactSnapshot(env.vaultDir) == vaultBefore

suite "rust lane product-CLI — Rust feature scope":
  setup:
    let env = freshLaneEnv(Repo)

  teardown:
    removeDir(env.stateDir)
    removeDir(env.vaultDir)

  test "sharing only state across projects or only the write vault refuses; " &
       "independent roots admit":
    let other = freshLaneEnv(Repo)
    defer:
      removeDir(other.stateDir)
      removeDir(other.vaultDir)
    expectAdmitted(env, "[]")
    declareFeatures(env, [])
    expectAdmitted(env, "[]")

    declareFeatures(env, ["arbitrary_precision"])
    var stateOnly = env
    stateOnly.vaultDir = other.vaultDir
    expectScopeRefusal(stateOnly, ProjectArgU64, @["--target", "u64_seven"])

    declareFeatures(other, ["arbitrary_precision"])
    var vaultOnly = other
    vaultOnly.vaultDir = env.vaultDir
    expectScopeRefusal(vaultOnly)
    expectAdmitted(other, """["arbitrary_precision"]""")

  test "both markers bind the sorted tokens, not declaration order or just the presence of features":
    const sorted = """["arbitrary_precision","float_roundtrip"]"""
    declareFeatures(env, ["float_roundtrip", "arbitrary_precision"])
    expectAdmitted(env, sorted)
    declareFeatures(env, ["arbitrary_precision", "float_roundtrip"])
    expectAdmitted(env, sorted)
    declareFeatures(env, ["arbitrary_precision"])
    expectScopeRefusal(env)
    declareFeatures(env, [])
    expectScopeRefusal(env)

  for owner in ["state", "vault"]:
    test "an unbound populated " & owner & " is not inferred to be default":
      if owner == "state":
        let olderProject = rustNamespace(env) / sha256Hex(absolutePath(Repo / ProjectArgU64))[0 ..< 16]
        createDir(olderProject)
        copyFile(Repo / ProjectArgU64 / "axiom_u64_probe.llbc", olderProject / "subject.llbc")
      else:
        writeFile(env.vaultDir / "manifest.json", """{"version":2,"entries":[]}""")
      expectScopeRefusal(env)

  for (owner, shape) in [("state", "marker file"), ("vault", "empty marker"),
                         ("state", "digest file"), ("vault", "multiple digests"),
                         ("state", "non-hex directory"), ("vault", "nonempty digest"),
                         ("state", "linked marker"), ("vault", "linked digest")]:
    test owner & " refuses a malformed marker: " & shape:
      let root = if owner == "state": rustNamespace(env) else: env.vaultDir
      createDir(root)
      let marker = root / FeatureMarker
      let digest = sha256Hex("[]")
      case shape
      of "marker file": writeFile(marker, digest)
      of "empty marker": createDir(marker)
      of "digest file":
        createDir(marker)
        writeFile(marker / digest, "")
      of "multiple digests":
        createDir(marker / digest)
        createDir(marker / sha256Hex("""["arbitrary_precision"]"""))
      of "nonempty digest":
        createDir(marker / digest / "unexpected")
      of "linked marker":
        createDir(env.stateDir / "elsewhere" / digest)
        createSymlink(env.stateDir / "elsewhere", marker)
      of "linked digest":
        createDir(marker)
        createDir(env.stateDir / "elsewhere")
        createSymlink(env.stateDir / "elsewhere", marker / digest)
      else: createDir(marker / "not-a-digest")
      expectScopeRefusal(env)

  if extractionReady:
    test "a feature change preserves an issued default certificate, manifest and sidecar byte-for-byte":
      let flags = @["--target", "add_u8"]
      let r = runLaneInEnv(Repo, AxBin, env, extraArgs = flags)
      check r.exitCode == 0
      check vaultCertCount(env.vaultDir) == 1
      check fileExists(env.vaultDir / "manifest.json")
      let workDir = rustNamespace(env) / sha256Hex(absolutePath(Repo / ProjectArg))[0 ..< 16]
      check parseFile(workDir / "skreport-identity.json"){"identity"}{"claim"}{"cargoFeatures"} == newJArray()
      declareFeatures(env, ["arbitrary_precision"])
      expectScopeRefusal(env, ProjectArg, flags)

# ── Suite 11: issue #1725 — extraction-independent target-resolution guard ──
#
# A pinned-identity fake charon (version echo + committed fixture LLBC copy)
# lets the product CLI reach target resolution without the real charon binary.
# This is the regression guard that runs in charon-less CI (Suites 2/3/7 are
# gated on extractionReady). It pins:
#   - NotFound --target -> exit 3, canonical refusal, no report, zero certs;
#   - unique --target -> exactly that target (never the declared batch);
#   - ambiguous --target -> exit 3 naming every candidate;
#   - workspace-root NotFound -> the #1292 diagnostic is reachable;
#   - empty manifest + unresolved --target -> exit 3 (not a silent empty batch);
#   - empty manifest + LLBC-resolvable undeclared in-subset target -> guard
#     lane unknown with guardAttempted=1, zero certificates (declaration
#     authority is NOT resolution authority);
#   - empty manifest + out-of-subset undeclared target -> unknown with
#     guardAttempted=0, zero certificates;
#   - explicit empty --target -> INVALID_INPUT at the CLI boundary.

proc fakePinnedCharonLlbc(base, name, fixtureLlbc: string;
    mutation: string = ""): string =
  let path = base / name
  let mutationBlock = if mutation.len > 0: mutation & "\n" else: ""
  let script = "#!/bin/sh\n" &
    "if [ \"$1\" = \"version\" ]; then\n" &
    "  echo '" & PinnedCharonIdentity & "'\n" &
    "  exit 0\n" &
    "fi\n" &
    mutationBlock &
    "prev=\"\"\n" &
    "dest=\"\"\n" &
    "for a in \"$@\"; do\n" &
    "  if [ \"$prev\" = \"--dest-file\" ]; then dest=\"$a\"; fi\n" &
    "  prev=\"$a\"\n" &
    "done\n" &
    "if [ -n \"$dest\" ]; then\n" &
    "  mkdir -p \"$(dirname \"$dest\")\"\n" &
    "  cp \"" & fixtureLlbc & "\" \"$dest\"\n" &
    "fi\n" &
    "exit 0\n"
  writeFile(path, script)
  setFilePermissions(path, {fpUserRead, fpUserWrite, fpUserExec,
                            fpGroupRead, fpGroupExec, fpOthersRead, fpOthersExec})
  path

suite "rust lane product-CLI — issue #1725 target resolution (fake pinned charon)":
  let fakeBase = getTempDir() / ("axrustlane_fake1725_" & $getCurrentProcessId())
  removeDir(fakeBase)
  createDir(fakeBase)
  let fakeRustProbe = fakePinnedCharonLlbc(fakeBase, "fake-charon-rust-probe",
    Repo / "tests" / "fixtures" / "rust" / "axiom_rust_probe" / "axiom_rust_probe.llbc")
  let fakeImplProbe = fakePinnedCharonLlbc(fakeBase, "fake-charon-impl-probe",
    Repo / "tests" / "fixtures" / "rust" / "axiom_impl_probe" / "axiom_impl_probe.llbc")

  let notFound = runLane(Repo, AxBin, extraArgs = @["--target", "nosuch"],
                         charonBin = fakeRustProbe)
  test "NotFound --target exits 3 with the canonical refusal, no report, zero certificates":
    check notFound.exitCode == 3
    check notFound.stdOut.len == 0
    check notFound.stdErr.contains(
      "--target nosuch resolved to no extraction targets (NotFound or Ambiguous)")
    check notFound.stdErr.contains(
      "Refusing an implicit verification run on an unresolved target.")
    check notFound.report.isNil
    check vaultCertCount(notFound.vaultDir) == 0

  let single = runLane(Repo, AxBin, extraArgs = @["--target", "is_zero"],
                       charonBin = fakeRustProbe)
  test "a unique --target runs exactly that target (never the declared batch)":
    check single.exitCode == 1
    check not single.report.isNil
    check single.report{"targets"}.elems.len == 1
    check single.report{"targets"}.elems[0]{"name"}.getStr().endsWith("::is_zero")
    check single.report{"summary"}{"statusCounts"}{"unknown"}.getInt() == 1
    check single.report{"summary"}{"verified"}.getInt() == 0
    check vaultCertCount(single.vaultDir) == 0

  let ambiguous = runLane(Repo, AxBin, extraArgs = @["--target", "speak"],
                         charonBin = fakeImplProbe,
                         project = "tests/fixtures/rust/axiom_impl_probe")
  test "ambiguous --target exits 3 naming every candidate, no report":
    check ambiguous.exitCode == 3
    check ambiguous.stdOut.len == 0
    check ambiguous.stdErr.contains(
      "--target speak resolved to more than one extraction target (Ambiguous)")
    check ambiguous.stdErr.contains("axiom_impl_probe::m1::Dog::speak")
    check ambiguous.stdErr.contains("axiom_impl_probe::m2::Cat::speak")
    check ambiguous.report.isNil
    check vaultCertCount(ambiguous.vaultDir) == 0

  let wsProject = fakeBase / "ws_subject"
  createDir(wsProject / "m" / "src")
  writeFile(wsProject / "Cargo.toml", "[workspace]\nmembers = [\"m\"]\n")
  writeFile(wsProject / "m" / "Cargo.toml",
    "[package]\nname = \"ws-m\"\nversion = \"0.1.0\"\nedition = \"2021\"\n")
  writeFile(wsProject / "m" / "src" / "lib.rs", "pub fn ws_f() {}\n")
  writeFile(wsProject / "Cargo.lock",
    "version = 4\n[[package]]\nname = \"ws-m\"\nversion = \"0.1.0\"\n")
  let workspaceHint = runLane(Repo, AxBin, extraArgs = @["--target", "nosuch"],
                              charonBin = fakeRustProbe, project = wsProject)
  test "workspace-root NotFound appends the #1292 diagnostic (reachable, not dead code)":
    check workspaceHint.exitCode == 3
    check workspaceHint.stdOut.len == 0
    check workspaceHint.stdErr.contains(
      "--target nosuch resolved to no extraction targets (NotFound or Ambiguous)")
    check workspaceHint.stdErr.contains(
      "The subject root declares a [workspace] table")
    check workspaceHint.stdErr.contains("issue #1292")
    check workspaceHint.report.isNil
    check vaultCertCount(workspaceHint.vaultDir) == 0

  let emptyEnvNotFound = freshLaneEnv(Repo)
  writeFile(emptyEnvNotFound.stateDir / "data" / "verification_scope.lock",
            "{\n  \"rust_targets\": [],\n  \"vksRust\": 0\n}\n")
  let emptyNotFound = runLaneInEnv(Repo, AxBin, emptyEnvNotFound,
    extraArgs = @["--target", "nosuch"], charonBin = fakeRustProbe)
  test "empty manifest + unresolved --target is INVALID_INPUT (exit 3), not a silent empty batch":
    check emptyNotFound.exitCode == 3
    check emptyNotFound.stdOut.len == 0
    check emptyNotFound.stdErr.contains(
      "--target nosuch resolved to no extraction targets (NotFound or Ambiguous)")
    check emptyNotFound.report.isNil
    check vaultCertCount(emptyEnvNotFound.vaultDir) == 0

  let emptyEnvUndeclared = freshLaneEnv(Repo)
  writeFile(emptyEnvUndeclared.stateDir / "data" / "verification_scope.lock",
            "{\n  \"rust_targets\": [],\n  \"vksRust\": 0\n}\n")
  let undeclared = runLaneInEnv(Repo, AxBin, emptyEnvUndeclared,
    extraArgs = @["--target", "is_zero"], charonBin = fakeRustProbe)
  test "empty manifest + LLBC-resolvable undeclared target runs the guard lane (unknown, no certificate)":
    check undeclared.exitCode == 1
    check not undeclared.report.isNil
    check undeclared.report{"targets"}.elems.len == 1
    check undeclared.report{"targets"}.elems[0]{"status"}.getStr() == "unknown"
    check undeclared.report{"summary"}{"verified"}.getInt() == 0
    check undeclared.report{"summary"}{"statusCounts"}{"unknown"}.getInt() == 1
    check undeclared.report{"coverage"}{"addressable"}.getInt() == 1
    check undeclared.report{"coverage"}{"guardAttempted"}.getInt() == 1
    check vaultCertCount(emptyEnvUndeclared.vaultDir) == 0

  let emptyEnvOutOfSubset = freshLaneEnv(Repo)
  writeFile(emptyEnvOutOfSubset.stateDir / "data" / "verification_scope.lock",
            "{\n  \"rust_targets\": [],\n  \"vksRust\": 0\n}\n")
  let outOfSubset = runLaneInEnv(Repo, AxBin, emptyEnvOutOfSubset,
    extraArgs = @["--target", "axiom_impl_probe::free_add_u8"],
    charonBin = fakeImplProbe,
    project = "tests/fixtures/rust/axiom_impl_probe")
  test "empty manifest + out-of-subset undeclared target is unknown with zero guard attempts":
    check outOfSubset.exitCode == 1
    check not outOfSubset.report.isNil
    check outOfSubset.report{"targets"}.elems.len == 1
    check outOfSubset.report{"targets"}.elems[0]{"name"}.getStr() ==
      "axiom_impl_probe::free_add_u8"
    check outOfSubset.report{"targets"}.elems[0]{"status"}.getStr() == "unknown"
    check outOfSubset.report{"summary"}{"verified"}.getInt() == 0
    check outOfSubset.report{"summary"}{"statusCounts"}{"unknown"}.getInt() == 1
    check outOfSubset.report{"coverage"}{"addressable"}.getInt() == 1
    check outOfSubset.report{"coverage"}{"guardAttempted"}.getInt() == 0
    check vaultCertCount(emptyEnvOutOfSubset.vaultDir) == 0

  let emptyTarget = runLane(Repo, AxBin, extraArgs = @["--target", ""],
                            charonBin = fakeRustProbe)
  test "explicit empty --target is rejected as INVALID_INPUT (exit 3)":
    check emptyTarget.exitCode == 3
    check emptyTarget.stdOut.len == 0
    check emptyTarget.stdErr.contains("empty value: --target")
    check emptyTarget.report.isNil
    check vaultCertCount(emptyTarget.vaultDir) == 0

# ── Suite 12: issue #1732 — pre-extraction subject input contract preflight ──
#
# Before the fix the lane ran `charon cargo` first and only checked the
# Cargo.lock/Cargo.toml input contract afterwards; a lock-less subject checkout
# was therefore mutated by Cargo (Cargo.lock created in the subject tree) and
# the contract failure was laundered into a later outcome. The fake charon
# below simulates that mutation: it writes Cargo.lock into the subject when
# invoked. The preflight must refuse with exit 3 before any extraction side
# effect, leaving the subject untouched and the fake charon uninvoked.

suite "rust lane product-CLI — issue #1732 pre-extraction Cargo preflight":
  let base = getTempDir() / ("axrustlane_preflight1732_" & $getCurrentProcessId())
  removeDir(base)
  createDir(base)
  let subject = base / "lockless_subject"
  createDir(subject / "src")
  writeFile(subject / "Cargo.toml",
    "[package]\nname = \"lockless\"\nversion = \"0.1.0\"\nedition = \"2021\"\n")
  writeFile(subject / "src" / "lib.rs", "pub fn f(x: u8) -> u8 { x }\n")
  let marker = base / "charon_invoked"
  let fake = base / "fake-charon-mutating"
  let script = "#!/bin/sh\n" &
    "if [ \"$1\" = \"version\" ]; then\n" &
    "  echo '" & PinnedCharonIdentity & "'\n" &
    "  exit 0\n" &
    "fi\n" &
    "echo invoked > \"" & marker & "\"\n" &
    "printf 'version = 4\\n' > \"" & subject / "Cargo.lock" & "\"\n" &
    "exit 0\n"
  writeFile(fake, script)
  setFilePermissions(fake, {fpUserRead, fpUserWrite, fpUserExec,
                            fpGroupRead, fpGroupExec, fpOthersRead, fpOthersExec})
  let r = runLane(Repo, AxBin, charonBin = fake, project = subject)

  test "lock-less subject refused (exit 3) before extraction; Cargo.lock never created":
    check r.exitCode == 3
    check r.stdOut.len == 0
    check r.stdErr.contains("subject input contract")
    check r.stdErr.contains("Cargo.lock absent")
    check not fileExists(subject / "Cargo.lock")
    check not fileExists(marker)
    check r.report.isNil
    check vaultCertCount(r.vaultDir) == 0

# ── Suite 13: issue #1737 — cargo authority + zero-footprint subject guard ──
#
# The lane's preflight authorizes Cargo.lock consistency via the cargo
# authority (`cargo update --workspace --locked --offline`) instead of
# hand-parsing the lock, and the lane snapshots the subject footprint
# (Cargo.lock/Cargo.toml digests + full tree status) before preflight,
# after extraction and after the sweep. A stale lock is refused before any
# extraction side effect; a clean locked subject reaches extraction; a fake
# charon that mutates the subject during extraction is refused with exit 3
# (zero-footprint), no report and zero certificates.

suite "rust lane product-CLI — issue #1737 cargo authority and zero-footprint guard":
  let base = getTempDir() / ("axrustlane_hardening1737_" & $getCurrentProcessId())
  removeDir(base)
  createDir(base)
  let fixtureDir = Repo / "tests" / "fixtures" / "rust" / "axiom_rust_probe"
  let fixtureLlbc = fixtureDir / "axiom_rust_probe.llbc"
  let fixtureLockSha = sha256Hex(readFile(fixtureDir / "Cargo.lock"))
  let fixtureTomlSha = sha256Hex(readFile(fixtureDir / "Cargo.toml"))

  proc copyProbe(name: string): string =
    let dst = base / name
    removeDir(dst)
    copyDir(fixtureDir, dst)
    dst

  let cleanSubject = copyProbe("clean_locked_subject")
  let cleanMarker = base / "clean_charon_invoked"
  let cleanFake = fakePinnedCharonLlbc(base, "fake-charon-clean1737",
    fixtureLlbc, "echo invoked > \"" & cleanMarker & "\"")
  let cleanRun = runLane(Repo, AxBin, charonBin = cleanFake,
    project = cleanSubject, extraArgs = @["--target", "is_zero"])

  test "clean locked subject passes the lock preflight and reaches extraction":
    check fileExists(cleanMarker)
    check cleanRun.exitCode != 3
    check not cleanRun.stdErr.contains("Cargo.lock is stale")
    check not cleanRun.stdErr.contains("subject input contract")
    check sha256Hex(readFile(cleanSubject / "Cargo.lock")) == fixtureLockSha
    check sha256Hex(readFile(cleanSubject / "Cargo.toml")) == fixtureTomlSha
    check not cleanRun.report.isNil
    check vaultCertCount(cleanRun.vaultDir) == 0

  let staleSubject = copyProbe("stale_lock_subject")
  writeFile(staleSubject / "Cargo.toml",
    readFile(staleSubject / "Cargo.toml").replace(
      "version = \"0.1.0\"", "version = \"0.1.1\""))
  let staleMarker = base / "stale_charon_invoked"
  let staleFake = fakePinnedCharonLlbc(base, "fake-charon-stale1737",
    fixtureLlbc, "echo invoked > \"" & staleMarker & "\"")
  let staleRun = runLane(Repo, AxBin, charonBin = staleFake,
    project = staleSubject, extraArgs = @["--target", "is_zero"])

  test "stale lock is refused before extraction (exit 3), lock bytes unchanged, no charon side effect":
    check staleRun.exitCode == 3
    check staleRun.stdOut.len == 0
    check staleRun.stdErr.contains("subject input contract")
    check staleRun.stdErr.contains("stale or out of sync")
    check not fileExists(staleMarker)
    check sha256Hex(readFile(staleSubject / "Cargo.lock")) == fixtureLockSha
    check staleRun.report.isNil
    check vaultCertCount(staleRun.vaultDir) == 0

  let mutatedSubject = copyProbe("mutated_lock_subject")
  let mutatedMarker = base / "mutated_charon_invoked"
  let mutatedFake = fakePinnedCharonLlbc(base, "fake-charon-mutated1737",
    fixtureLlbc, "echo invoked > \"" & mutatedMarker & "\"\n" &
    "echo '# drift during extraction' >> \"" & mutatedSubject / "Cargo.lock" & "\"")
  let mutatedRun = runLane(Repo, AxBin, charonBin = mutatedFake,
    project = mutatedSubject, extraArgs = @["--target", "is_zero"])

  test "charon mutating Cargo.lock after preflight -> exit 3 zero-footprint, no report, zero certs":
    check mutatedRun.exitCode == 3
    check mutatedRun.stdOut.len == 0
    check mutatedRun.stdErr.contains("zero-footprint guard")
    check mutatedRun.stdErr.contains("subject tree changed during verification")
    check mutatedRun.stdErr.contains("Cargo.lock content changed")
    check fileExists(mutatedMarker)
    check mutatedRun.report.isNil
    check vaultCertCount(mutatedRun.vaultDir) == 0

  let untrackedSubject = copyProbe("untracked_file_subject")
  let untrackedMarker = base / "untracked_charon_invoked"
  let untrackedFake = fakePinnedCharonLlbc(base, "fake-charon-untracked1737",
    fixtureLlbc, "echo invoked > \"" & untrackedMarker & "\"\n" &
    "touch \"" & untrackedSubject / "charon_side_effect.txt" & "\"")
  let untrackedRun = runLane(Repo, AxBin, charonBin = untrackedFake,
    project = untrackedSubject, extraArgs = @["--target", "is_zero"])

  test "charon creating an untracked subject file after preflight -> exit 3 zero-footprint":
    check untrackedRun.exitCode == 3
    check untrackedRun.stdOut.len == 0
    check untrackedRun.stdErr.contains("zero-footprint guard")
    check untrackedRun.stdErr.contains("subject tree status changed")
    check not untrackedRun.stdErr.contains("Cargo.lock content changed")
    check fileExists(untrackedMarker)
    check fileExists(untrackedSubject / "charon_side_effect.txt")
    check untrackedRun.report.isNil
    check vaultCertCount(untrackedRun.vaultDir) == 0
