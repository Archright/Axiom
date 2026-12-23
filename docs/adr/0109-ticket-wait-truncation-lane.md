# ADR-0109: Ticket-wait truncation lane -- a new `ticket-wait` external-subject capability

## Status

**Accepted - 2026-12-23.** Adds one external-subject capability (`ticket-wait`), one committed catalog overlay, one closed replay template and their engine wiring. It changes no existing lane's behavior, no verdict vocabulary, and no authority model.

## Context

`nim-libp2p@583f2c2e0bb005a82af40eed73d1dbb6ea798227` (`libp2p/protocols/kademlia/protobuf.nim:186`) writes a ticket's wait duration into its signing input as
`buf.add(@(toBytesBE(ticket.tWaitFor.get(ZeroDuration).seconds.uint32)))`. The
32-bit conversion discards the high bits of the wait seconds, so the signing
input no longer distinguishes semantic wait values once the wait reaches
`4294967296`. The existing bytesview slice lane showed how a lane-form overlay
can state an adopted law, carry constructed-IR models and attach a stamped
replay harness; the ticket-wait defect has the same shape but none of the
existing capability tags describes it.

## Decision

1. Add `capTicketWait = "ticket-wait"` to `ExternalSubjectCapability` after
   `capJrpcErrclass` and teach the closed arms about it:
   `parseCapabilityTag`, `derivedReplayImportModule` (path-minus-extension,
   as arithmetic-law), the replay / constructedIrTargets allowed-capability
   sets, and the runtime envelope in `external_subject_registry.nim`.
2. Add the closed replay template `ticket-wait-v1`
   (`replayTemplateTicketWaitV1`): it builds two tickets differing only in
   `tWaitFor` (`w` and its 32-bit residue), calls the subject's `toBytes` on
   both, and echoes the residue when the signing bytes collide else `w`, so
   the replay postcondition `result == w` is decided by the observation.
3. Add `config/spec/nim_libp2p_ticket_wait_truncation.json`
   (`SPEC-LIBP2P-TICKET-WAIT`, soExplicit, optional, precedence 80): domain
   `4294967296 <= w <= 4294967297`; defect carrier
   `ticketWaitSigningTruncated(w) == (w - 4294967296)` against law
   `ticketWaitLaw(w) == w`; control carrier `ticketWaitSigningControl(w) == w`
   against law `ticketWaitLawControl(w) == w`. The law bodies are data in
   `canonicalSpecIR`; the engine hardcodes only names.
4. Wire the lane in `src/cli/axiom_engine.nim` with the same shape as the
   bytesview lane: `NimLibp2pTicketWaitDomain`,
   `validateNimLibp2pTicketWaitOverlayNode`,
   `loadNimLibp2pTicketWaitOverlayDomain`,
   `overlayDeclaresLibp2pTicketWaitSubject`,
   `libp2pTicketWaitCarrierTargetRouting`,
   `verifyLibp2pTicketWaitSubjectPin`,
   `synthesizeNimLibp2pTicketWaitCandidate`, the
   `ticketWaitCapabilityAdapter`, the `CapabilityPayload` arm and the
   `capabilityAdapterFor` arm. The lane ships flipped from birth, so it is
   adapter-equipped.
5. Extend `tests/unit/test_lane_dispatch_equipped.nim` to 8 equipped entries
   plus the varint not-equipped entry, and add ticket-wait tests to the
   allowlisted `tests/unit/test_counterexample_validator.nim` (overlay
   validation, carrier synthesis, Z3 SAT/UNSAT differential, synthetic replay).

## Consequences

- `ax capability --json` discloses the ninth catalog entry under the new
  `ticket-wait` family, equipped.
- The committed catalog invariants in `tests/unit/test_external_subject_registry.nim`
  (entry count 8 and the pinned list) must be updated to the 9-entry truth in
  the Amendment A36 follow-up; the ADR does not edit that suite.
- The replay harness compile against the full nim-libp2p checkout depends on
  the subject checkout's dependency stack and is not exercised by the unit
  suite; the synthetic truncating subject is.
- The constructed model `w - 4294967296` is the truncation restricted to the
  wrap window; it is not a general modulo encoding, and the contract states
  that limit as a non-claim.
