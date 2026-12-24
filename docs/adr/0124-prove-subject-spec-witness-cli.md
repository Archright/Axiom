# ADR-0124: Pinned-subject formal-claim CLI surface (`--subject`, `--spec`, `--witness`)

## Status

**Accepted - 2026-12-24.** Extends the `ax prove` flag surface with
`--subject`, `--spec`, and `--witness` (#1163). It adds no verdict, gate,
proof authority, certificate shape, or lane.

## Context

Issue #1163's required end state names one operator command over a pinned
subject and a formal spec/claim set: `ax prove --subject <owner/repo>@<commit>
--spec <formal-spec-or-claim> --witness`. The committed formal claim artifacts
(ADR-0123) are consumed by `ax prove --proposals`, and the evidence capsule
path records the replay witness, but the pinned-subject surface and an explicit
witness request were not part of the CLI. A typo in `--subject` or a missing
witness record must fail closed rather than silently ride the document's own
claims.

## Decision

1. Add `AxProveFlag` members `apSubject`, `apSpec`, `apWitness` and
   `AxProveFlags` fields `subject`, `spec`, `witness` in
   `src/cli/cli_types.nim`; regenerate `src/cli/cli_surface_generated.nim`
   (if/elif dispatch preserved).
2. Add pure helpers in `src/cli/proposition_intake.nim`:
   - `subjectPinProblem(subject)`: validates
     `<owner/repo>@<40-hex commit>` (exactly one `@`, repository is
     `owner/repo` with one slash, commit is 40 hex characters); returns `""`
     on success or a fail-closed message.
   - `subjectPinRepository(subject)` and `subjectPinCommit(subject)`: extract
     the repository and the lowercased commit from a syntax-valid pin.
   - `witnessRequirementProblem(witness, capsuleOut, claimOutputs, overlayCount)`:
     when `witness` is true, every claim output whose `claimOutcome` is
     `clDisproved` must carry a `replayWitness` object with matching
     `claimId`, `modelComplete = true`, and non-empty `modelDigest`; and when
     lane-form overlays are installed (their replay witness is the evidence
     capsule) `--capsule-out` must be non-empty.
3. Wire the surface in `src/cli/axiom_engine.nim`:
   - `--spec <path>` requires `--subject`, is mutually exclusive with
     `--proposals`, and is normalized into the proposals input path so
     overlay resolution, target projection, capsule input, and report
     identity read the same formal artifact. `--subject` without `--spec` or
     `--proposals` is rejected (INVALID_INPUT, exit 3).
   - `--subject` is validated before intake; after intake its repository must
     equal the propositions document's subject repository and its lowercased
     commit must equal the document's subject commit, otherwise the run fails
     closed with `SUBJECT_MISMATCH` (INVALID_INPUT). The workflow env
     authority (`AXIOM_SUBJECT_REPOSITORY` / `AXIOM_SUBJECT_COMMIT`) remains
     enforced by intake when set.
   - `--witness` runs `witnessRequirementProblem` after intake; a violation is
     INVALID_INPUT (exit 3). When claims are admitted, the engine logs one
     `PROPOSITION_WITNESS` line per claim output (claim id, outcome, claim id
     digest, `modelDigest` and `unsupportedReason` for a present record, or
     `no-counterexample-witness` for a proved/unknown claim). No witness
     record is invented.
4. Document the surface in `docs/spec/byo_agent_proposition_contract.md`
   section 17.3 and `docs/guides/vs1_operator_command_sequence.md` section
   7.1.

The command shape it enables is:

```bash
ax prove --subject Archright/nim-libp2p@583f2c2e0bb005a82af40eed73d1dbb6ea798227 \
  --spec config/proposals/nim_libp2p_ticket_service_binding_583f2c2e.proposals.json \
  --witness --project <subject-checkout> --fresh
```

and, for the lane-form ticket-wait artifact, the same form with
`config/proposals/nim_libp2p_ticket_wait_583f2c2e.proposals.json` plus
`--capsule-out <dir>` (the capsule is the lane-form replay witness).

## Consequences

- `--spec` is the formal claim artifact (a proposals v2 document); it is not
  natural-language parsing and does not accept free text. The proof step
  remains Bork-free and LLM-free.
- `--subject` is a subject-claim cross-check against the formal artifact; the
  GitHub workflow env remains the CI authority where it is set. A mismatched
  or malformed pin fails closed as INVALID_INPUT.
- `--witness` verifies that the witness-bearing record already defined by
  section 14.2 / #1174 and the evidence capsule is present; for claim-form
  `clDisproved` outputs it preserves the explicit `no-adapter` replay reason
  and never fabricates an observation.
- No verdict, gate, certificate, or authority changes; existing `--proposals`
  behavior is unchanged. Tests in `tests/cli/test_proposition_intake.nim`
  cover the parser surface, pin validation, and witness requirement.
