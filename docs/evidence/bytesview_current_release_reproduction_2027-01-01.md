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

## Reproduction recipe

1. Use a READ-ONLY checkout of Archright/nim-libp2p at 583f2c2e.
2. Run `ax prove --proposals <proposals.json> --project <subject-root>` with a
   lane-form proposition naming SPEC-LIBP2P-BV-SLICE and target
   `libp2p/utils/bytesview.nim::toOpenArray`.
3. Observe the state file `logs/ax_proof_state.json`.

## Measured axes (current release)

The six-axis projection (`evidenceAxes`) is expected to record:
execution=passed, canonicalization=extraction_declined, replay=not_run,
proposition=PROVED, attribution=grounds_absent, reporting=target_mismatch for
the law-conformance carrier unit, with `obligationsPassedUnsealed=true` in
`runAccounting` and no fabricated canonical seal.

## Observed (2027-01-01, local build of this branch)

Command (READ-ONLY subject root, fresh state directory):

    mkdir -p /home/wintr/axiom-state-1750-bv4
    AXIOM_STATE_DIR=/home/wintr/axiom-state-1750-bv4 \
      bin/ax prove --proposals <proposals.json> \
      --project /home/wintr/nim-libp2p-583f \
      --target libp2p/utils/bytesview.nim::toOpenArray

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

Persisted `logs/ax_proof_state.json` (measured):

- `runAccounting`: requiredCount=1, notRequiredCount=1, pendingCount=1,
  preSievedCount=1, attemptedCount=1, notAttemptedCount=1,
  obligationsPassedUnsealedCount=1.
- unit `libp2p/utils/bytesview.nim::toOpenArray`: REQUIRED / PENDING /
  ATTEMPTED / satisfactionSource NONE / obligationsPassedUnsealed=true
  (solver unsat, no kernel seal: fail-closed PENDING, distinct from
  not-attempted).
- unit `libp2p/utils/bytesview.nim::bvSliceLenControl`: NOT_REQUIRED /
  PENDING / NOT_ATTEMPTED / PRE_SIEVED (observational control; does not mask
  the subject unit).
- `evidenceAxes` for `toOpenArray`: execution=passed,
  canonicalization=extraction_declined, replay=not_run, proposition=PROVED,
  attribution=grounds_absent, reporting=target_mismatch.
- `display.propositions[0].verification.verdict` remains `UNKNOWN` (the
  canonical seal is absent; the six-axis projection is the separate evidence
  view and does not mint a verdict).

Note: with the Lean kernel unavailable on this host the canonical seal and
the engine-level positive verdict (`NOT_DISPROVED`) are not produced; the
positive evidence is the carrier-obligation pass plus the `evidenceAxes`
projection. This is a toolchain limitation of the local run, not a claim that
the law fails.
