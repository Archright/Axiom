# nim-libp2p Kademlia ticket-wait signing-input truncation binding -- Product Contract

> **Status**: Committed product contract -- the external-subject spec overlay slice
> **Created**: 2026-12-23
> **Related**: [nim_libp2p_bytesview_slice_contract.md](./nim_libp2p_bytesview_slice_contract.md) (lane-form precedent), [toml_d2_agent_binding_contract.md](./toml_d2_agent_binding_contract.md) (constructed-carrier / replay precedent), [ADR-0109](../adr/0109-ticket-wait-truncation-lane.md)
> **Spec registry**: `SPEC-LIBP2P-TICKET-WAIT` -- binding overlay `config/spec/nim_libp2p_ticket_wait_truncation.json` (soExplicit), rule `external:libp2p/kademlia/ticket-wait-signing-law` v`1.0.0`, capability `ticket-wait`, precedence 80, presence optional

## 1. Proposition -- the wait-signing law

**Subject**: `libp2p/protocols/kademlia/protobuf.nim` of an **unmodified** READ-ONLY clone of Archright/nim-libp2p @ `583f2c2e0bb005a82af40eed73d1dbb6ea798227`. Subject pin: module blob sha256 `7c1b88438bc7d1dd7fa6eedff3957961f4c61e45c57fb0d4770f0ced33b7e9b6` (measured with `sha256sum` from the checkout; the git commit id is a different hash kind and is recorded separately). Governed symbol: `toBytes` (`:177-187`), a proc.

**The defect.** Line 186 writes the wait duration into the signing input as

```nim
libp2p/protocols/kademlia/protobuf.nim:186
  buf.add(@(toBytesBE(ticket.tWaitFor.get(ZeroDuration).seconds.uint32)))
```

The `.uint32` conversion keeps only the low 32 bits of the wait seconds. The signing input therefore cannot distinguish a Wait duration `w` from its 32-bit residue `w - 4294967296` once `w >= 4294967296`: two tickets with different semantic wait values produce identical signing bytes. The function also returns `{.raises: [].}` while the `.uint32` conversion on a `RangeDefect`-checked build would raise, which is a second observable consequence outside this lane's domain.

**The adopted law** -- stated as **DATA** in the overlay's `canonicalSpecIR` (the engine hardcodes no law content; only the carrier/law names are binding identities):

```
D                                = { w | (4294967296 <= w) and (w <= 4294967297) }   # clauses 1-2
ticketWaitLaw(w)                 == w                    # clause 3 -- the adopted law for the defect carrier
ticketWaitSigningTruncated(w)    == (w - 4294967296)     # clause 4 -- the defect model on the wrap window
ticketWaitLawControl(w)          == w                    # clause 5 -- the law restated for the control carrier
ticketWaitSigningControl(w)      == w                    # clause 6 -- the control model
```

The clause grammar is the **CLOSED** arithmetic grammar shared with the bytesview slice lane: a definition body is `<var>`, `<var> + <INT>` or `<var> - <INT>` (optionally wrapped in one parenthesis pair), and a clause count other than six is rejected.

## 2. The two carriers and their grounding

Both carriers are **CONSTRUCTED IR** over one domain variable `w`: `D(w) -> model(w) == law(w)`.

**Defect-lane carrier `ticketWaitSigningTruncated`** -- model `w - 4294967296`, law `w`. Over the pinned window `4294967296 <= w <= 4294967297` the obligation `(w - 4294967296) == w` is violated for EVERY `w` in the domain: the solver finds a SAT model in-domain at `w = 4294967296` or `w = 4294967297`. The body is the 32-bit truncation restricted to the single wrap window, expressed in the closed arithmetic grammar with no new bitwise/modulo lowering: for `w = 2^32 + r` with `0 <= r <= 1`, `w - 2^32 = r` is exactly what `.uint32` keeps.

**Control carrier `ticketWaitSigningControl`** -- model `w`, law `w`, spliced claim `w == w`. **UNSAT expected** for every `w` in the domain: it is the solver-level injection guard, never executed against the subject.

The honest limit: the solver verifies the ADOPTED MODEL, not the subject. The subject's connection to a verdict is the stamped replay harness alone (Sec.4).

## 3. Engine wiring -- the `ticket-wait` lane

The lane is registered as the first-flipped member of a new external-subject capability `ticket-wait` (`capTicketWait`) in `src/cli/external_subject_registry.nim` and wired through the shared capability-adapter loop in `src/cli/axiom_engine.nim`:

| Element | Binding | Contract |
|---|---|---|
| Overlay path | `nimLibp2pTicketWaitOverlayPath()` = `config/spec/nim_libp2p_ticket_wait_truncation.json` | Axiom-owned, Zero-Footprint, runtime root resolution via `resolveExternalSubjectSpecDir` |
| Carrier names | `TicketWaitDefectCarrierName` = `ticketWaitSigningTruncated`, `TicketWaitControlCarrierName` = `ticketWaitSigningControl` | binding identities; the engine states no law content |
| Law names | `TicketWaitDefectLawName` = `ticketWaitLaw`, `TicketWaitControlLawName` = `ticketWaitLawControl` | names only -- law bodies come from `canonicalSpecIR` |
| Domain | `NimLibp2pTicketWaitDomain` | module, symbols, import path, blob digest, domain bounds, the two models and the two laws, the carriers' grounding, the rule id |
| Loader | `loadNimLibp2pTicketWaitOverlayDomain()` / `validateNimLibp2pTicketWaitOverlayNode()` | soExplicit authority path; every present-but-invalid shape fails closed |
| Subject pin | `verifyLibp2pTicketWaitSubjectPin()` | REAL check: the governed module's bytes under the run's subject root must hash to `subject.blobSha256`; an absent module is inert |
| Presence | optional | an ABSENT overlay logs an explicit inert-binding line; a PRESENT-but-malformed overlay (or a pin mismatch) blocks the run |
| Eligibility | `overlayDeclaresLibp2pTicketWaitSubject()` | pinned module path plus subject symbol `toBytes` or either constructed carrier name; inert for every other tree |
| Target routing | `libp2pTicketWaitCarrierTargetRouting()` | canonical `libp2p/protocols/kademlia/protobuf.nim::ticketWaitSigningTruncated` or the bare carrier name reaches the synthesizer and projects the routed carrier into the selection (`module::carrier` synthetic node, dependency-free) |
| Carriers | `synthesizeNimLibp2pTicketWaitCandidate()` | one parameter `w`; body = overlay model; preconditions = `4294967296 <= w` and `w <= 4294967297`; the claim `model == law` is beta-spliced onto the `result` slot exactly once with a fail-closed free-variable guard; the stamped template is attached |
| Adapter | `ticketWaitCapabilityAdapter` (`capTicketWait`) | `capabilityAdapterFor` returns it; `laneDispatchEquipped` is therefore true for the entry |

A routed carrier target is projected into the run's selection: `projectRoutedCarrierIntoSelection()` adds the routed `module::carrier` node to the prepared frontier and topology state as a dependency-free synthetic node, so the targeted wave carries one request and one required IR key. The carrier-name target `libp2p/protocols/kademlia/protobuf.nim::ticketWaitSigningTruncated` therefore yields the same `DISPROVED` claim observation as the governed-symbol target `toBytes`, and its claim-bound `certRed` certificate and capsule target the carrier identity (#1491).

The lane ships flipped from birth: the registry entry carries the explicit v2 envelope (`capability: "ticket-wait"`, `presencePolicy: "optional"`, `precedence: 80`, `constructedIrTargets`, `replay`).

## 4. Replay mechanism -- the original `toBytes` decides

A confirmed counterexample (SAT model binding `w` in the domain) is replayed against the ORIGINAL `toBytes` through the stamped harness `ticket-wait-v1` (closed template registry, `replayTemplateTicketWaitV1`):

```nim
import libp2p/protocols/kademlia/protobuf
import chronos, results
let axWait = <lit>
let axResidue = axWait - 4294967296'i64
let axTicketWait = Ticket(advertisement: Opt.some(@[byte 1, 2, 3]), tInit: Opt.some(1'i64), tMod: Opt.some(2'i64), tWaitFor: Opt.some(axWait.seconds))
let axTicketResidue = Ticket(advertisement: Opt.some(@[byte 1, 2, 3]), tInit: Opt.some(1'i64), tMod: Opt.some(2'i64), tWaitFor: Opt.some(axResidue.seconds))
var axObserved = axWait
if toBytes(axTicketWait) == toBytes(axTicketResidue):
  axObserved = axResidue
echo "AXIOM_REPLAY_BEGIN"
echo $axObserved
echo "AXIOM_REPLAY_END"
```

The harness builds two tickets that differ ONLY in `tWaitFor` (`w` and its 32-bit residue `w - 2^32`), calls the subject's own `toBytes` on both, and echoes the observed wait signal: if the signing bytes collide (the truncation), it echoes the residue; otherwise it echoes `w`. The replay postcondition is `result == w` (the spliced claim's law side), evaluated concretely on the observed integer: an echoed residue violates it and the replay agrees (`rvAgree`); an echoed `w` satisfies it and the replay disagrees (`rvDisagree`). The observation, not the model, decides.

The harness compiles out of tree with the subject tree read-only. Its compile against the full `nim-libp2p-583f` checkout depends on that checkout's dependency stack (chronos, chronicles, protobuf_serialization, stew, ...), which is not present in this environment; the unit tests observe the stamped template against a synthetic git-backed module with the same `toBytes` truncation shape and minimal `chronos`/`results` shells supplied through `AXIOM_REPLAY_DEP_PATHS`.

## 5. Non-claims

- NOT a claim about wait values outside the pinned domain `4294967296 <= w <= 4294967297`.
- NOT a claim about the subject's runtime behavior beyond the `toBytes` observation -- the control is a solver-level injection guard.
- NOT a claim that the pipeline extracted or verified the original `toBytes` body -- the model is constructed IR; the subject connection is the stamped replay harness observation only.
- NOT a claim that the full nim-libp2p tree compiled the replay harness in this unit run -- the real-tree compile depends on the subject checkout's dependencies and was not executed here.
- NOT a general theorem about Ticket signing, libp2p service discovery, or nim-libp2p as a whole.
- NOT a claim that nim-libp2p was modified or annotated in-tree by the verification (Zero-Footprint).
- NOT a formal `PROVED` verdict in the engine's verdict vocabulary -- the committed claim is the differential over the pinned carriers (defect SAT, control UNSAT).

## 6. Adoption record

**v1.0.0 (2026-12-23).** The proposition clause text and the constructed defect model were authored by the Axiom ticket-lane session under the owner's session-level authorization (2026-12-22) to resolve the open Axiom issues; the subject blob, line 186 and the truncation shape were read directly from the READ-ONLY checkout. No human authored the clause text. Authorship confers no authority: the authority is the explicit adoption record named in `claimOwnership.adoptionRef` and this committed overlay. Locally measured in the unit suite (`tests/unit/test_counterexample_validator.nim`): overlay validation, carrier synthesis, Z3 SAT for the defect carrier with a model `w` in the domain, Z3 UNSAT for the control carrier, and replay agreement on a synthetic truncating subject.
