# VS-1.5 operator command sequence: `ax prove --proposals`, `ax cert capsule-export` and `ax cert capsule-verify`

This guide records the operator command sequence for the `ax prove --proposals`, `ax cert capsule-export`
and `ax cert capsule-verify` path (PR #1501; A1/ADR-0125 moved capsule emission to the separate follow-up
command and removed `ax prove --capsule-out` in v0.8.0) on top of the ticket-wait truncation lane
(`SPEC-LIBP2P-TICKET-WAIT`, ADR-0109, `config/spec/nim_libp2p_ticket_wait_truncation.json`).
Every value below was measured on canonical main `ef7afbe85f36a0ad9aadf04087cbb090db248626`
with the official release build of `bin/ax` (version `v0.7.1`, binary sha256
`0e98cd264ce2eb7b83e6b8fa69345223bcc0def6be254e267cfd892a03e5cf59`).

## 1. Prerequisites

- A READ-ONLY checkout of `Archright/nim-libp2p` at `583f2c2e0bb005a82af40eed73d1dbb6ea798227`
  (the observed path was `/home/wintr/nim-libp2p-583f`, tree `853aadba7deb9171e3aeea2bba075abdd8f1a8e1`).
- `AXIOM_REPLAY_DEP_PATHS` pointing at the 16 dependency roots of that checkout (chronos, chronicles,
  protobuf_serialization, results, stew, and their transitive packages). Without them the stamped
  replay harness cannot compile against the real tree and the replay fails closed.
- `AXIOM_ROOT` pointing at the Axiom tree that contains `config/spec`, and `AXIOM_STATE_DIR`
  pointing at an Axiom state root outside the subject tree (Zero-Footprint).
- One state root path reused across the fresh runs: the replay harness directory is derived
  from the state root and the binding seed, so a different state root path changes the replay
  command digest, the replay environment digest, and therefore the capsule digest.

## 2. Build and proposal document

Build the CLI with the official release command:

```bash
nim c -d:release --hints:off --warnings:off --nimcache:build/nimcache/ci-compile/ax -o:bin/ax src/cli/main.nim
```

Write the lane-form proposals document with `schema_version: 2`, subject `Archright/nim-libp2p`
at commit `583f2c2e0bb005a82af40eed73d1dbb6ea798227`, agent `ticket-wait-probe/0.1.0`, and one
proposition `tw-1` whose `target` is the governed symbol `libp2p/protocols/kademlia/protobuf.nim::toBytes`
and whose `specId` is `SPEC-LIBP2P-TICKET-WAIT`. The carrier `ticketWaitSigningTruncated` is
selected by the overlay routing. The constructed carrier target
`libp2p/protocols/kademlia/protobuf.nim::ticketWaitSigningTruncated` is also a valid proposition
target: routing synthesizes the carriers and projects the routed carrier into the run selection
(contract section 3), yielding the same `DISPROVED` observation and claim-bound `certRed`
certificate; section 5 item 5 records the ungoverned-symbol wrong-target control instead.

## 3. Positive control: two fresh runs and capsule verification

Clear the state root and the capsule output before each run. Run `ax prove` with `--fresh`
(no capsule flag; the prove run persists the replay witness material under the state root),
then run the separate follow-up `ax cert capsule-export`:

```bash
rm -rf /tmp/ax-ticket-1506/state /tmp/ax-ticket-1506/capsule-run1
AXIOM_STATE_DIR=/tmp/ax-ticket-1506/state AXIOM_REPLAY_DEP_PATHS="<16 dep roots>" \
  AXIOM_ROOT=<axiom tree> ./bin/ax prove --proposals /tmp/ax-ticket/proposals-run2.json \
  --project /home/wintr/nim-libp2p-583f --fresh
AXIOM_STATE_DIR=/tmp/ax-ticket-1506/state AXIOM_REPLAY_DEP_PATHS="<16 dep roots>" \
  AXIOM_ROOT=<axiom tree> ./bin/ax cert capsule-export \
  --state-file /tmp/ax-ticket-1506/state/logs/ax_proof_state.json \
  --out /tmp/ax-ticket-1506/capsule-run1
```

`capsule-export` never changes the prove exit or `runOutcome`: the prove command's exit and
report are identical with or without the follow-up export. The export step re-executes the
recorded replay harness once to confirm the recorded witness reproduces and exits 0 on
emission, 1 on refusal, 2 on usage.

Historical run 1 (v0.7.1, 2026-12-23T15:16:34Z): `ax prove` exited 1 (the in-contract
verification result for a disproof), stderr carried `DISPROVED certificate persisted:
libp2p/protocols/kademlia/protobuf.nim::toBytes certTarget=libp2p/protocols/kademlia/protobuf.nim::ticketWaitSigningTruncated`
and (before A1) `[AXIOM] evidence capsule emitted: /tmp/ax-ticket-1506/capsule-run1`. In v0.8.0
the capsule is emitted by `ax cert capsule-export` after the prove run; the prove stderr still
carries the `DISPROVED certificate persisted` line. The stamped harness
was synthesized with `let axWait = 4294967296`, executed against the real checkout, and printed
`AXIOM_REPLAY_BEGIN`, `0`, `AXIOM_REPLAY_END`; the witness records `input.w=4294967296`,
`propertyViolated=(= result w)`, `replay.verdict=rvAgree`, `replay.exitCode=0`, and
`replay.outputDigest=3e65ca8b374ca648274da95a8a9942eb4e34fe0806db8f6b27f4f1eeea659e65`
(sha256 of the three marker lines). The control carrier `ticketWaitSigningControl` is recorded
in the census as `REQUIRED`/`PENDING`/`NOT_ATTEMPTED` (the solver-level UNSAT injection guard;
its UNSAT result is pinned in `tests/unit/test_counterexample_validator.nim`).

Verify the emitted capsule in a fresh process and read the JSON result:

```bash
./bin/ax cert capsule-verify --capsule /tmp/ax-ticket-1506/capsule-run1 --json
```

Observed (v0.8.0 A1 shape): exit 0, `verdict=PASS`, `detail=""`, `capsuleIntegrity=PASS`,
`assessmentCompleteness=COMPLETE`, `claimStatus=UNKNOWN`, `provenanceAnchorStatus=UNKNOWN`,
one `claimAssessments` entry of kind `replay_observation` with status `UNKNOWN`, and one
assessment with schema `axiom.assessment.v1`. The axes are `proofValidity=UNKNOWN` with
evidence `not-lean-kernel`, `reproducibility=PASS` with evidence `fresh-runs-equal`, and
`provenanceAuthenticity=UNKNOWN` with evidence `anchor-missing`. The capsule directory holds
16 inventory files plus `manifest.json` (the historical v0.7.1 capsule held 12):
`assessments/assessment.json`, `certs/<identityDigest>.json`, `claims/adopted-model.json`,
`claims/adoption-record.json`, `claims/proposition.json`, `claims/subject-binding.json`,
`inputs/policy.json`, `inputs/proposal.json`, `inputs/replay-dependencies.json`,
`inputs/replay_harness.nim`, `inputs/verification_scope.lock`, `observations/replay-1.json`,
`observations/replay-1.witness`, `observations/replay-2.json`, `observations/replay-2.witness`,
and `spec/nim_libp2p_ticket_wait_truncation.json`. `policyScope` now binds the policy/scope
file bytes (`inputs/policy.json`, `inputs/verification_scope.lock`; D5), `replayInputs.commands`
carries the capsule-relative replay command template referencing
`<capsule-root>/inputs/replay_harness.nim`, and `replayInputs.environment` records
`hostPlatform`, `replayEnvDigest`, `nimVersion`, `nimHash`, and `stdlibHash` (D4).

Run the identical command a second time into `capsule-run2` after clearing the same state root
(observed 2026-12-23T15:16:53Z, exit 1, `verdict=PASS`). Both runs produce the same semantic
identity: `capsuleDigest=sha256:9c292feab6578951b7350410c9449737e8df9dfad374f496f2da74fed30faf94`,
`certificateSetDigest=sha256:ab27bad05cf5a6e4bf36be54bea9e878710bb36d1dcdd4b8cf34b129c3b8649b`,
`modelBindingDigest=sha256:4dac986e8b10d19a052c41fd134283169e133203b3b0856152f82a5441d4b992`,
and `propositionDigest=sha256:5a8d79a3b1188e4de5437bfd9ad90df7b7afc14c7217a9a4cfe151ce161cd62c`.
The certificate at `certs/97bbd0bdf4c9e522b8851e958f59122114a32fb4d73e41ab7b0182e9f5cc82ce.json`
is `axiom.certificate.v3` with `status=certRed`, `reason=claim-derived`,
`claimBindingContract=claim-v1`, `claimId=66bec17937e6e882356c4b27367c039edd484d1efef301a8a445cba02f6ffb26`,
`specificationId=8b68a3e0d0ecb39b13e9b07574c263f5c772bfcbbed825dea5d54187f3c24ecd`, `policyId=apV1`,
`semanticProfileId=d2c44f569ef61e349a915582c4237b1b747df4d30a4701712178655bdd5bc44e`,
`subjectCommit=583f2c2e0bb005a82af40eed73d1dbb6ea798227`, `kernel=false`, and `solverStatus=sat`.
The two observation digests inside one capsule are distinct
(`sha256:64826b40c34574a05e2b603aa74db68ac83868ba3e4f12502552ff646ede6971` and
`sha256:3ee3ec6dfc7166254727259ba823c37e59e02d2275132b166a27b13fba478254`) and identical
across the two runs.

## 4. Reading the result

The run summary reports `verified=0` and `failedCount=1` with run outcome `FAIL` and exit 1.
That is the expected verification result of a disproof, not a tooling error: the canonical run
accounting records `unsatisfiedCount=1`, and the cross-validation step is skipped as vacuous
because the constructed carrier has no standalone postcondition outside the spliced claim.
Operators must read `runOutcome.verdict` and the capsule assessment rather than the process
exit code alone; a green exit is never produced for a disproof.

## 5. Seeded negative controls

Each control below was executed against the capsule emitted in section 3 and fails closed.

1. Same-length tamper: replace `fresh-runs-equal` with `fresh-runs-xxxxx` inside
   `assessments/assessment.json` without touching the manifest. `capsule-verify` exits 1 with
   `verdict=FAIL` and detail `inventory sha256 mismatch for assessments/assessment.json`.
2. Length-changing tamper: replace the same token with a longer string. `capsule-verify` exits 1
   with `verdict=FAIL` and detail `inventory size mismatch for assessments/assessment.json`.
3. Missing capsule directory: `capsule-verify` exits 1 with `verdict=FAIL` and detail
   `capsule root does not exist`.
4. Usage error: `ax cert capsule-verify --capsule` prints the usage line and exits 2.
5. Wrong target proposal: use a propositions document whose proposition target is the ungoverned
   symbol `libp2p/protocols/kademlia/protobuf.nim::ticketWaitUnknown` instead of the governed
   symbol `toBytes` or the constructed carrier `libp2p/protocols/kademlia/protobuf.nim::ticketWaitSigningTruncated`.
   The run excludes the non-matching frontier node (`eligible=0`), `ax prove` exits 2, and the
   follow-up `ax cert capsule-export` exits 1 with the refusal `no replay-confirmed disproof
   claim in the run state (capsule-export requires one)`; no capsule directory is created and
   `capsule-verify` reports the missing root.
6. Unit-level consistent-rehash tamper: the suite in `tests/cli/test_cert_cli.nim` rehashes the
   manifest after tampering the assessment and pins the consumer recomputation refusal
   `does not match consumer-recomputed`, plus the missing-stage fail-closed message.

## 6. Residual limits recorded with this observation

- `proofValidity` stays `UNKNOWN` (`not-lean-kernel`) and `provenanceAuthenticity` stays `UNKNOWN`
  (`anchor-missing`) on the offline disproof path, so the capsule claim status remains `UNKNOWN`
  even though the reproducibility axis is `PASS`. Kernel-attested proof validity and online
  provenance anchors are follow-up work.
- The replay harness compiled and ran against the real READ-ONLY checkout only because the 16
  dependency roots were supplied through `AXIOM_REPLAY_DEP_PATHS`; without that environment the
  replay step fails closed and no capsule can be emitted. The capsule records those roots as
  capsule-relative dependency pins (`<dep-root>/<basename>`) and carries the harness source
  (`inputs/replay_harness.nim`) so a consumer can reconstruct the replay with a digest-pinned
  Nim (D4).
- The working harness directory and its compiled binary remain under the state root
  (`$AXIOM_STATE_DIR/.axiom/tmp/replay/<seed>`), outside the subject tree; the capsule carries
  the harness source bytes and the replay digests.
- No capability issue is closed by this guide; `#1163`, `#1172`, `#1173`, `#1174`, `#1175`,
  `#1176`, and the epics remain open.

## 7. Committed ticket claim artifacts

Two committed proposals documents under `config/proposals/` carry the formal
artifacts for the ticket case at `583f2c2e0bb005a82af40eed73d1dbb6ea798227`
(contract section 17):

- `config/proposals/nim_libp2p_ticket_wait_583f2c2e.proposals.json`: lane-form
  proposition `tw-1` (target `libp2p/protocols/kademlia/protobuf.nim::toBytes`,
  `specId` `SPEC-LIBP2P-TICKET-WAIT`). It is the document for the positive
  control in section 3; intake installs the ticket-wait overlay and reports
  zero `INCAPABLE` seeds.
- `config/proposals/nim_libp2p_ticket_service_binding_583f2c2e.proposals.json`:
  three `axiom-claim-ir-v2` propositions over
  `libp2p/protocols/service_discovery/registrar.nim::isValidTicket` and
  `libp2p/protocols/kademlia/protobuf.nim::toBytes`. Measured on the branch
  that added the documents with z3 4.13.3: `sb-defect` is `clDisproved` (`sat`,
  model `requestService=#xffffffffffffffff`, `ticketService=#x0000000000000000`,
  `claimId` `46f77cb00fa5cda8995f8984a9b2708ebf6c3b8ae7dcc4663f02b91f137766f7`,
  `specDigest` `e7e89fb37619e94e6cac32d669afcb04cc2c6862b58ad400e59724b0df1f8b41`,
  `replayWitness.unsupportedReason=no-adapter`); `sb-unreachable` and
  `sb-bound-control` are `clProved` (`unsat`, no `replayWitness`). Clean
  reruns produce byte-identical claim outputs.

The service-binding claim is constructed IR over free `BV64` variables: the
disproof is a solver fact about the adopted model and the claim carries the
explicit `no-adapter` replay reason, so no subject-tree execution is claimed
for it. The ticket-wait lane remains the replay-observed path documented in
sections 3-5.

### 7.1 Pinned-subject CLI surface

The same committed artifacts are addressable with the pinned-subject form
(ADR-0124, contract section 17.3):

```bash
./bin/ax prove --subject Archright/nim-libp2p@583f2c2e0bb005a82af40eed73d1dbb6ea798227 \
  --spec config/proposals/nim_libp2p_ticket_service_binding_583f2c2e.proposals.json \
  --witness --project /home/wintr/nim-libp2p-583f --fresh
```

`--subject` validates the `<owner/repo>@<40-hex commit>` pin and cross-checks
it against the formal artifact (mismatch fails closed as `SUBJECT_MISMATCH`);
`--spec` is the formal claim artifact and is mutually exclusive with
`--proposals`; `--witness` requires a complete `replayWitness` record for every
`clDisproved` claim-form output (the `sb-defect` claim records
`unsupportedReason=no-adapter`, never a fabricated observation). For a
lane-form artifact such as `config/proposals/nim_libp2p_ticket_wait_583f2c2e.proposals.json`,
the replay witness material is persisted by the run itself; there is no prove-time capsule
flag (v0.8.0). Export the capsule afterwards with the separate section 3
`ax cert capsule-export --state-file <state> --out <dir>` command.
