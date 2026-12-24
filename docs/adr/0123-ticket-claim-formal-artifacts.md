# ADR-0123: Committed ticket claim artifacts and the service-binding formal claim

## Status

**Accepted - 2026-12-24.** Adds two committed formal claim input documents
under `config/proposals/`, their intake tests, and the operator guide section
for the second real ticket case. It changes no engine behavior, verdict
vocabulary, authority model, certificate shape, or lane catalog.

## Context

Issue #1163 requires `ax prove` to consume a committed formal artifact (the
output of any upstream natural-language formalization) with no LLM or Bork in
the proof path. It also requires the second nim-libp2p ticket finding
(F-3e8e7cd6, service binding: a ticket earned for service A is accepted under
service B) to be found or formally ruled out with a witness or a proved
precondition that makes it unreachable.

The ticket-wait lane (`SPEC-LIBP2P-TICKET-WAIT`, ADR-0109) and the structured
claim IR v2 (`axiom-claim-ir-v2`, ADR-0118) exist, and #1174 added the
explicit `replayWitness` record for claim v2 disproofs. Two inputs were still
missing from the repository: the operator guide pointed at a hand-written
`/tmp` proposals file for the first real case, and no committed formal claim
existed for the service-binding property.

## Decision

1. Commit `config/proposals/nim_libp2p_ticket_wait_583f2c2e.proposals.json`:
   the lane-form proposals v2 document for `SPEC-LIBP2P-TICKET-WAIT` over the
   pinned subject `Archright/nim-libp2p@583f2c2e0bb005a82af40eed73d1dbb6ea798227`
   (proposition `tw-1`, governed target
   `libp2p/protocols/kademlia/protobuf.nim::toBytes`, source line 186). It is
   the formal input the VS-1.5 operator guide runs; no hand-authored `/tmp`
   proposals document is needed.
2. Commit `config/proposals/nim_libp2p_ticket_service_binding_583f2c2e.proposals.json`:
   the claim-form (`axiom-claim-ir-v2`) proposals v2 document for the second
   real case F-3e8e7cd6 over the same pinned subject. Three propositions share
   the scalar target `libp2p/protocols/service_discovery/registrar.nim::isValidTicket`
   and declare the multi-target set
   `libp2p/protocols/service_discovery/registrar.nim::isValidTicket` plus
   `libp2p/protocols/kademlia/protobuf.nim::toBytes`:
   - `sb-defect`: `ticketValidationAccepts(advertisementMatches, signatureValid, windowValid)`
     models the three checks `isValidTicket` performs (advertisement equality,
     signature verification, time window); `serviceBoundBySigningInput(requestService, ticketService)`
     is the adopted law `requestService == ticketService`; the fixture pins the
     three validity flags to 1 and no precondition binds the request service to
     the ticket's service. Solver `sat` derives `clDisproved` with a complete
     model witness whose `requestService != ticketService` (measured on Z3
     4.13.3: `#xffffffffffffffff` versus `#x0000000000000000`).
   - `sb-unreachable`: the same claim with the precondition
     `requestService == ticketService`; solver `unsat` derives `clProved`, the
     proved precondition that makes the violation unreachable.
   - `sb-bound-control`: the known-good control where
     `ticketValidationBindsService` conjoins the three checks with
     `requestService == ticketService`; solver `unsat` derives `clProved`, so
     the control is not a false positive.
3. Grounding, read from the unmodified READ-ONLY subject checkout at
   `583f2c2e0bb005a82af40eed73d1dbb6ea798227`:
   - `libp2p/protocols/service_discovery/registrar.nim` blob sha256
     `b916da6e4fe3f3dd369c07cdb7412da5651eee9f887612990c40c85b615b04fb`:
     `isValidTicket` (lines 198-219) takes no service id and checks only
     advertisement equality, `ticket.verify`, and the time window;
     `registration` (lines 274-404) uses the request `serviceId = inMsg.key`
     for `isValidAdvertisement` (`advertisesService`, `types.nim` line 241,
     blob sha256 `b81b8eb757d55f691f2199f91de07db2039550d35727fb29b8517e60f3a4c0cc`)
     and the waiting-time tables, and never compares it with the ticket's
     service.
   - `libp2p/protocols/kademlia/protobuf.nim` blob sha256
     `7c1b88438bc7d1dd7fa6eedff3957961f4c61e45c57fb0d4770f0ced33b7e9b6`:
     `toBytes` (lines 177-187) signs the ticket domain, the advertisement hash,
     `tInit`, `tMod`, and `tWaitFor` only -- no service key.
   - The formal claim is CONSTRUCTED IR over BV64 service-key variables and
     validity flags, not an extraction of the Nim bodies; the subject
     connection is the documented source reading plus the `ax prove` claim
     output.
4. Adoption dossier and authority boundary:
   - `SPEC-LIBP2P-TICKET-WAIT` is `soExplicit` with
     `claimOwnership.owner = axiom-defined-rule`; the session-level adoption
     record of 2026-12-22 is quoted in
     `config/spec/nim_libp2p_ticket_wait_truncation.json` and in the contract
     section 6, and the per-commit lane bindings carry their explicit adoption
     records (ADR-0121).
   - The service-binding claim is claim-form: its `adoptionProvenance` is
     explicitly `adopted = false` (claim-form is not a proposition adoption
     path), and its `replayWitness` record is `observed = false`,
     `replayResult = unavailable`, `unsupportedReason = no-adapter` per #1174.
     The claim output is a solver model witness, not a replay-confirmed
     observation, not a Lean-kernel proof, and not an upstream adoption.
5. Tests in `tests/cli/test_proposition_intake.nim` load both committed
   artifacts from the repository root: the lane-form document parses and
   installs the ticket-wait overlay with no INCAPABLE seed; the claim-form
   document is admitted with three claim outputs (solver-backed when `z3` is
   on PATH) -- defect `clDisproved` with a complete model and the `no-adapter`
   replay witness, precondition and bound control `clProved` with no
   `replayWitness` -- and two clean ingests produce identical claim outputs.

## Measured claim identities (Z3 4.13.3, 2026-12-24)

| Claim | Result | SMT status | Claim identity | Spec identity |
|---|---|---|---|---|
| `sb-defect` | `clDisproved` | `sat` | `46f77cb00fa5cda8995f8984a9b2708ebf6c3b8ae7dcc4663f02b91f137766f7` | `e7e89fb37619e94e6cac32d669afcb04cc2c6862b58ad400e59724b0df1f8b41` |
| `sb-unreachable` | `clProved` | `unsat` | `aa7100ebc577b2ee5f60de274ec391b2bed2c7f2cdacbdf007fdf5b6940e0986` | `0ef7dcbddcd0d9895f7d4969c9f4c1c448c0f1e84e2d8c2c9ea91f0d18083219` |
| `sb-bound-control` | `clProved` | `unsat` | `bc760ac8bfb170dc4058fd9ae090ecb12e86921b22b2a6c9622a0093953436fc` | `43bb1a19f3f52cbb44352eaf689bc60c4eb6e1bb4c06af172e361cbf26a1fddb` |

The `sb-defect` model digest is
`sha256:c704baa4167ed774c1190a105186d03d8b42e0fffca3772d05420a921d0d1f88`
and its SMT script digest is
`8f488f0278d2bd902766b7de1e87eab10e84c50f3cc5b595ae0a31848be7b161`.

## Consequences

- The operator path from committed artifacts: the lane-form document runs
  through `ax prove --proposals config/proposals/nim_libp2p_ticket_wait_583f2c2e.proposals.json`
  with the subject checkout and `--capsule-out` as documented in the VS-1.5
  guide; the claim-form document runs through the same `--proposals` entry.
  No LLM, no Bork, and no hand-written Nim repro enters the proof path.
- The service-binding claim is a bounded constructed model over two service
  key variables and three validity flags; it is not a general theorem about
  nim-libp2p service discovery and carries no replay adapter (`no-adapter`).
- No existing document, lane, verdict, gate, or certificate shape changes.
