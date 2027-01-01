# BytesView current-release reproduction (pinned 583f2c2e) - 2027-01-01

Status: current-release evidence for SPEC-LIBP2P-BV-SLICE after the pin
re-adoption to Archright/nim-libp2p @ 583f2c2e0bb005a82af40eed73d1dbb6ea798227.

- The historical v0.6.3 campaign record (subject a130a7f3, DISPROVED_REPRODUCIBLE)
  remains frozen in docs/evidence/external_verification_campaign_live_agent_2026-11-13.md
  and is not rewritten.
- Subject module blob: e5c73a4fc4b4f390a74a95078809639f4773510e029673c3fb7884d53f584c85
  (byte-identical to the earlier d9e8769c pin).
- Overlay: config/spec/nim_libp2p_bytesview_slice.json (ruleVersion 1.1.0,
  subjectIntake constructed-only for the template symbol toOpenArray).

## Provenance errata (issue #1745 evidence-quality flags)

The two historical bytesview digests both carry the date 2026-11-13 but are
different runs with different subjects, overlay generations and venues. They
are not two observations of one run, and neither is current-pin acceptance.

(A) Campaign run 43363278211: prove_exit 1, FAIL with basis DISPROVED.

- Venue: Archright/nim-libp2p GitHub Actions workflow_dispatch campaign run
  43363278211 (2026-11-13T04:06:08Z dispatch, 04:09:41Z completion), v0.6.3
  release bundle (bundle sha256 16180f3b...), engine build id e3c42d50... .
- Subject: iftech/nim-libp2p @ a130a7f3... (PRE-FIX blob b205c969...), overlay
  generation v1.0.0 (the disproof generation).
- canonicalRunDigest 29418089... (294180890d20a35a46eb17a3b3d50bed8cb651f7bc581b25470532c91c44b590).
- prove exit 1 is the in-contract disproof result (VERIFICATION_FAILURE): the
  replay-confirmed counterexample (b=1, e=4) reproduces the slice-length defect
  on the pre-fix bytes. This run is the frozen campaign record.

(B) Local v1.1.0 pre-verification - exit 0, INCONCLUSIVE:

- Venue: local pre-verification on 2026-11-13 with the integrity-verified v0.6.3
  release bundle (NOT a CI run and NOT the campaign run; no archived run id).
- Subject: fixed checkout d9e8769c... (FIXED blob e5c73a4f..., byte-identical
  to the current 583f2c2e pin), overlay generation v1.1.0 (law conformance,
  counterexample gone, carrier obligations 3/3 passing).
- canonicalRunDigest ac22df50... (ac22df50bfb4e8607c43e4683914d326bdc9aa08f4f2324929c65a275b1642c9),
  two cold runs identical.
- prove exit 0 means "verification ran; no failures" (CliOutcome SUCCESS); it
  is NOT a serialized PROVED verdict: the v0.6.3 engine could not serialize a
  positive proposition verdict, so the run verdict spelling is INCONCLUSIVE.

Cross-check of the two flags:

- Flag (a) prove_exit 1 FAIL/DISPROVED vs exit 0 INCONCLUSIVE: different runs.
  Run (A) verifies the v1.0.0 disproof proposition over the PRE-FIX tree; run
  (B) verifies the v1.1.0 law-conformance proposition over the FIXED tree.
  Different subject blob, different overlay generation and different execution
  venue. The exit codes are not conflicting observations of the same input.
- Flag (b) 29418089 vs ac22df50 both dated 2026-11-13: explicit run provenance
  as above - 29418089 belongs to campaign run 43363278211 (CI, v0.6.3 bundle,
  pre-fix a130a7f3, v1.0.0 overlay); ac22df50 belongs to the local two-cold-run
  pre-verification (not CI, v0.6.3 bundle, fixed d9e8769c, v1.1.0 overlay).
- Neither digest is current-pin acceptance evidence: a canonical run digest
  binds the engine build, the proposition/overlay, the subject tree and the
  accounting representation. The v0.6.3 frozen record is not cited here as
  acceptance for the current 583f2c2e pin.

## Reproduction recipe

1. Use a READ-ONLY checkout of Archright/nim-libp2p at 583f2c2e.
2. Run `ax prove --proposals <proposals.json> --project <subject-root>` with a
   lane-form proposition naming SPEC-LIBP2P-BV-SLICE and target
   `libp2p/utils/bytesview.nim::toOpenArray`.
3. Observe the state file `logs/ax_proof_state.json`.

## What is reproducible on the current source build vs official v0.10.1

### Current source build (this branch; two fresh-state runs 2027-01-01)

Inputs:

- Read-only subject root /home/wintr/nim-libp2p-583f at
  583f2c2e0bb005a82af40eed73d1dbb6ea798227 (tree
  853aadba7deb9171e3aeea2bba075abdd8f1a8e1, git status clean before and after).
- Module blob sha256 e5c73a4fc4b4f390a74a95078809639f4773510e029673c3fb7884d53f584c85.
- Proposals: axiom-proposals schema v2, documentSha256
  6c4f590336934a588568f64fca38a0483b786afc9853bb1c30cb61e5d977816a,
  agent ax-prove-v0101-bytesview/1.0.0, one lane proposition bv-1 targeting
  libp2p/utils/bytesview.nim::toOpenArray with specId SPEC-LIBP2P-BV-SLICE.
- Fresh AXIOM_STATE_DIR per run.

Observed log lines:

- `[canonical-declined] toOpenArray` with
  `EA_UNSUPPORTED: UNSUPPORTED_SUBJECT_SYMBOL_KIND(template): symbol
  'toOpenArray' is declared as template (outside the func/proc extraction
  subset)` - the declaration kind is named; it is no longer reported as a
  missing func / `EA_INTERNAL_ERROR`.
- `[PRE-SIEVE CARVE-OUT] toOpenArray` - the explicitly marked constructed-only
  subject proceeds to its carrier obligations.
- `Proof Summary: Total 1, Pass 1, Fail 0`.
- `cert status certZ3Candidate not promotion-eligible` when the Lean kernel
  executable is not on PATH: the canonical seal is honestly absent (cert
  status is NOT a fabricated seal).

Persisted `logs/ax_proof_state.json` (measured twice, identical):

- canonicalRunDigest baef416b002e966048ed842728c9853a1e3242bd641b38d82e60c65170e75cc7
  (two independent fresh-state runs produced the same digest).
- executionIdentity: verifierBuildId
  ff4945ddd06411f3715c5e49380f439846137d7b373a7ffaf22df4446096b219,
  executionEpoch 11ad39473eb0abc07791355218756d7b1c168c8dd35c8f77ddd59887fb09660f,
  executionConfigDigest 702b8b12cef1fb92ce1236dfb0a473cec9a0eea5e44683c3db5e3685b75f3898,
  executionBundleFingerprint 325813b624b39789830815e18f8b9d103211b99e4563ed7bfa10001a4b2b90de.
- runOutcome: planComplete=true, executionComplete=true,
  verificationComplete=false, verdict=INCONCLUSIVE, basis=NONE,
  gateVerdict=FAIL, differential=control-unsat.
- runAccounting counts: requiredCount=1, notRequiredCount=1,
  unresolvedDecisionCount=0, satisfiedCount=0, passedUnsealedCount=1,
  unsatisfiedCount=0, pendingCount=0, contestedCount=0, satisfiedByFresh=0,
  satisfiedByReused=0, preSievedCount=1, preSievedNonRoutineCount=0,
  attemptedCount=1, notAttemptedCount=1, obligationsPassedUnsealedCount=1
  (compatibility alias of passedUnsealedCount), freshExecutionCount=0,
  executedCount=1, proofFailedCount=0, timeoutUnsatCount=0, anomalies=[].
- unit `libp2p/utils/bytesview.nim::toOpenArray`: REQUIRED / PASSED_UNSEALED /
  CONSISTENT / ATTEMPTED / satisfactionSource NONE / derived
  obligationsPassedUnsealed=true (solver unsat, no canonical kernel seal:
  accounted as passed on the result axis, neither PENDING nor SATISFIED;
  VDA fail-closed INCONCLUSIVE, never PASS).
- unit `libp2p/utils/bytesview.nim::bvSliceLenControl`: NOT_REQUIRED /
  PENDING / CONSISTENT / NOT_ATTEMPTED / PRE_SIEVED (observational control;
  does not mask the subject unit).
- evidenceAxes for `toOpenArray`: execution=passed,
  canonicalization=extraction_declined, replay=not_run, proposition=PROVED,
  attribution=grounds_absent, reporting=target_mismatch.
- evidenceAxes for `bvSliceLenControl`: execution=not_started,
  canonicalization=not_applicable, replay=not_run, proposition=UNKNOWN,
  attribution=grounds_absent, reporting=target_mismatch.
- display.propositions[0].verification.verdict remains `UNKNOWN` (the
  canonical seal is absent; the six-axis projection is the separate evidence
  view and does not mint a verdict).
- display.units[0]: propositionVerdict UNKNOWN, bugAttribution Unknown,
  requirementSourceStatus unrecorded, groundsValidation empty, groundsRefs
  bound to the committed SPEC-LIBP2P-BV-SLICE record digest
  3f4d483716c3688f5e3626a5b8fd4093266807b3113e05b601f14d57034e4561.

### Official v0.10.1 release bundle (measured 2027-01-01)

Inputs: official Archright/Axiom v0.10.1 bundle
(axiom-bundle-v0.10.1-linux-x86_64.tar.gz sha256
8d1e2a590e37f502502c771a97da464736084478766f1b56b3b4a4083bc23d2c), same
read-only 583f2c2e subject root and same proposals document; fresh state
directory.

Observed (state /home/wintr/axiom-state-0101-bv/logs/ax_proof_state.json):

- canonicalRunDigest d45ed6c2a4c521eab82c5b10445efeee4a112dd84c6b9f47dfb864073b49507a.
- executionIdentity: verifierBuildId
  072774878ccbe9e229c8f769a14fba1f257c1d987addbd78d409feeb23b48eff,
  executionEpoch 0ec02300fe38919b5c418d98c2766cc8ef1948d22f226152858dbda485a5f96e.
- Log line: `[canonical-declined] toOpenArray` with
  `EA_INTERNAL_ERROR: func 'toOpenArray' not found in source` (the template
  kind is not named by the released extraction).
- nodeReports: one row `toOpenArray` with status `pre_sieved`,
  evidenceLogJson `PRE-SIEVED`; Proof Summary Total 1, Pass 1, Fail 0.
- runAccounting: requiredCount=2 (toOpenArray + bvSliceLenControl, both
  REQUIRED because the released intake does not apply the control role rule),
  pendingCount=2, notRequiredCount=0, satisfiedCount=0, attemptedCount=1,
  notAttemptedCount=1, preSievedCount=0.
- runOutcome: planComplete=true, executionComplete=false,
  verificationComplete=false, verdict=INCONCLUSIVE, basis=NONE,
  gateVerdict=FAIL.
- display: proposition bv-1 capability CAPABLE, verification attempted=true,
  verdict UNKNOWN. No evidenceAxes root block (not present in the release).

### Comparison (state exactly what differs)

- The official v0.10.1 bundle reproduces the general shape (INCONCLUSIVE,
  basis NONE, gateVerdict FAIL, proof summary Pass 1) but NOT the current
  behavior: it reports the template as a missing func (EA_INTERNAL_ERROR),
  treats the control as REQUIRED and leaves both units PENDING, and has no
  kind-named refusal, no constructed-only carve-out, no PASSED_UNSEALED
  representation and no six-axis evidenceAxes block.
- The current source build reports the template kind explicitly, applies the
  declared constructed-only intake, runs the carrier (Pass 1, Fail 0),
  accounts the subject unit PASSED_UNSEALED (never PENDING, never SATISFIED)
  and the control NOT_REQUIRED/PRE_SIEVED, and emits evidenceAxes.
- Both runs have absent canonical seal (certZ3Candidate) because the Lean
  kernel executable is not on PATH on this host; neither produces a PROVED /
  NOT_DISPROVED / PASS claim. Current-pin acceptance in this document is
  limited to the current-source observations above; the frozen v0.6.3
  DISPROVED_REPRODUCIBLE record is not cited as current-pin acceptance.
