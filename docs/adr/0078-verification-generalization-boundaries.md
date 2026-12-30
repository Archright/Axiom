# ADR-0078: Verification generalization boundaries and evidence ownership

## Status

**Accepted - 2026-12-21.** Phase 0 scope and ownership record for the open
verification roadmap issues (#977, #980, #982, #983, #984, #985, #986, #1163,
#1171, #1172, #1173, #1174, #1175, #1176, #1250). This ADR records boundaries
only; it adds no runtime behavior, no capability, and no authority.

## Context

A 2026-12-21 review of the remaining roadmap found five structural risks that
do not need a capability implementation to resolve:

1. Evidence binding in the capsule tier is weaker than the certificate tier:
   a claim `proposition.digest` was shape-checked only, and a binding failure
   was projected into the convenience `status` rather than `axes.proofValidity`.
2. The Rust certified subset has one type algebra (`RustType`/`typeTag` in
   `src/core/trusted/rust_canonical.nim`), not a separate ADT registry. The
   #977/#986 ownership split must extend that one algebra, not create another.
3. Subject identity is expressed by several incompatible shapes across the
   external-subject registry, obligation subject binding, replay evidence, the
   capsule manifest, and the Rust lane identity. The claim digest
   (`specIdentity`) is already subject-free; the subject leg of `claimId` is not
   yet the measured binding.
4. The CHC path already exists in the Nim kernel route and encodes safety only;
   it does not encode termination, and two encoders publish opposite `sat`
   polarities.
5. Closure has been driven by PR keywords and checkboxes rather than per-AC
   evidence: #1174 and #977 were auto-closed by merged PRs on 2026-12-21 and
   reopened the same day.

## Decision

### 1. Authority is unchanged

Merge authority stays the GitHub ruleset, required checks, and merge queue.
The trusted writer set, closure pin, and verification strength are unchanged.
This ADR cannot and does not relax any gate, required context, or trust tier.

### 2. One owner per shared meaning

| Meaning | Single SSOT | Owner |
|---|---|---|
| Rust type algebra and tag grammar (`RustType`/`RustTypeKind`, `typeTag`) | `src/core/trusted/rust_canonical.nim`; `docs/spec/rust_certified_subset.md` section 1 | extended by both #977 and #986; no parallel ADT registry or heap-type language |
| Value/heap meaning (`String`, `Vec`, `Map`, recursive `Value`, length/index/order) | same type algebra, extended additively | #986 |
| Reference/place meaning (`&T`, `&mut T`, typed place, provenance, validity scope, aliasing, mutability) | same type algebra, consuming #986 descriptors | #977 |
| Claim law digest (`specIdentity`) | `src/core/trusted/specification_artifact.nim`; `docs/spec/byo_agent_proposition_contract.md` | #1172; law clauses, domain bounds, and rule version remain its inputs |
| Declared subject binding | one schema owned by #1175; measured counterpart remains `ObligationSubjectBinding` in `src/verification/obligation/obligation_types.nim` | #1175 (schema), #1173 (consumes), #1172 (opaque digest only) |
| Adoption record | explicit human act referencing `adoptedSpecHash` and subject binding digest | #1175; not a field of the claim specification |
| Extraction/lowering status (extracted, constructed, refined, unsupported) | `ObligationSubjectBinding` and source map | #1173 |
| Observation record | producer-supplied raw record, separate from assessment | #1174 |
| Assessment (three axes) | `docs/spec/evidence_capsule_contract.md` sections 2 and 4; `src/verification/cert_export.nim` | #1174 |
| Certificate identity | `docs/spec/cert_lifecycle_contracts.md` section 11; `src/verification/certificate_identity.nim` | #1174 |

Rules that follow:

- Option, tuple, result, `String`, `Vec`, `Map`, `Value`, and user ADTs share
  the one `rtyAdt` tag namespace already produced by the producer. No issue
  introduces a second type enum or a second tag grammar.
- `&T` is currently erased to a plain 64-bit integer token without referent
  inspection; `&mut T` is a restricted token. This asymmetry must be resolved
  in the shared type algebra before any `&str` length or reference claim is
  expressed. Structural referent rejection is not semantic memory validity:
  the current token range admits zero, and no borrow, reborrow, aliasing,
  interior-mutability, or concurrency model exists. Any future shared-reference
  claim must state those as explicit premises or scope exclusions.
- `specIdentity` remains the only claim-law digest. Lane template and claim
  specification are not split into two hashed law artifacts, because that
  would rotate existing hash-bound `adoptedSpecHash` values.
- Adoption stays its own record. It is not merged into subject binding.

### 3. Evidence binding chain

A proof claim is valid only when the consumer can connect all links:

1. claim identity: claim id, specification digest, subject identity;
2. canonical proposition: the proposition text or term the claim denotes;
3. checker input: the exact source or query the checker executed;
4. independent assessment: checker identity, mode, inputs, result, and tier;
5. certificate: the digests binding claim, subject, proposition, and evidence.

Hash equality is necessary, not sufficient. For Lean, an `.olean` digest alone
is not evidence: the replayed artifact must be the one bound to the claimed
declaration, and the declaration, proposition, imported closure, axiom set,
and kernel path must be observable. Observation is a producer claim;
assessment is a consumer verdict; proof validity, reproducibility, and
provenance authenticity remain separate axes. A valid capsule signature is
integrity-only and never yields `provenanceAuthenticity = PASS`.

`producerCapability` and producer-declared claim kind/axis lists are claims,
not authority. The consumer must recompute the required-axis floor from the
claim evidence (for example, a theorem-backed claim requires `proofValidity`)
and verify checker pins, toolchain digests, and toolchain identity itself.

### 4. Capability manifests and finite combinations

- #984 (`f64`) starts from a capability manifest of operations needed by the
  pinned `serde_json` `Number` contract, split into representation, bit
  classification, conversion, comparison, serialization, and decimal parsing.
  The existing `irFloatLit` path is a lossy fixed-point lowering and must not
  be reused for IEEE-754. Unsupported operations stay fail-closed with a named
  reason; `INCAPABLE` is the proposition display spelling, not a new Rust-lane
  verdict.
- #985 (Rust loop/recursion admission) treats safety, partial correctness, and
  termination as separate obligations. A safety invariant does not establish
  termination; termination requires a variant or ranking obligation. CHC result
  vocabulary is indexed by query form because the `(query error)` and
  `(check-sat)` encoders have opposite `sat` polarity. A solver result that
  cannot be independently checked is not promoted to kernel-verified and must
  not be counted as verified in progress accounting.
- Feature combinations are whole-lock configurations, not a per-target
  product. The target registry is the existing `rust_targets` lock section.
  A finite declared combination registry may be added with supported, partial,
  or unsupported disposition and a closed reason code; undeclared combinations
  fail closed before extraction. Per-result identity must carry subject,
  feature, and toolchain digests.

### 5. Closure policy for these issues

- Each issue has a frozen certification scope: AC identifiers, terminal
  evidence per AC, subject pins, capability rows, and out-of-scope items with
  successor issue links.
- An AC closes only with linked evidence. A comment-level note is not an AC.
  New discoveries become separate issues unless they are a prerequisite for an
  existing AC.
- Capability-limited outcomes satisfy an AC only when the AC text names that
  outcome (`INCAPABLE`, `replay-unsupported`, `constructed-model`, or a
  specific unsupported reason for the intended claim). An AC requiring a
  verdict, proof, or witness is not satisfied by `UNKNOWN` or `INCAPABLE`.
- For these 15 issues, `WONT_FIX`/`not_planned` is not used for a capability
  gap. This is a scoped override of the general debt registry policy; #1250
  AC3 is read with this override.
- Tracking epics #980 and #1171 close only after their child issues close.
- #1250 is an independent measurement track and may close only after the
  30-day post-cut window ends at 2027-01-14T03:02:29Z with a recorded
  post-cut measurement. It is not gated by the verification roadmap.
- PR bodies use `Refs #N`; negated or incidental closing keywords are avoided.

### 6. Execution order

1. Evidence binding foundation (#1174 evidence binding, minimal #1172 claim
   identity/proposition contract, existing Lean observation compatibility).
2. First end-to-end vertical slice: a narrow relational claim through Nim
   extraction, observation/assessment/replay, and explicit subject binding.
   The #1163 ticket claim additionally needs human `soExplicit` adoption and a
   decided command surface; synthetic and existing adopted controls may gate
   the slice before that adoption.
3. Shared type and semantics prerequisites: #977 reference/ADT/Result body
   slice, then #985 loop/recursion, #986 heap values, #983 generics/calls,
   #984 float semantics, #982 C3/C4/C8 feature pairs.
4. Language generalization: #1176 Rust adapter, #1175 composable lanes and
   capability disclosure.
5. Terminal acceptance: #980 and #1171; #1250 on its calendar gate.

Existing AC text is not reduced by this order. Sub-slices are registered as
work decomposition, not as replacement issues.

## Consequences

- Implementation can proceed in parallel on contract exploration and
  standalone modules; integration into closure members serializes through the
  normal pin reanchor and merge queue.
- The Phase 0 decisions that change trust or meaning (float encoding, CHC
  termination tier, observation envelope schema) are recorded when their
  minimal experiment or slice exists, not in advance.
- This ADR adds no code and changes no capsule manifest wire.

## Amendment A (2026-12-31): #1250 AC4 redefined to structural and observed-event acceptance

Decision owner: `wintrover` (repository owner, organization admin, sole member
of `@Archright/architect`), recorded 2026-12-31. This amendment supersedes only
the #1250 sentence in section 5 ("#1250 is an independent measurement track and
may close only after the 30-day post-cut window ends at 2027-01-14T03:02:29Z
with a recorded post-cut measurement."). The frozen certification scope, the
linked-evidence requirement, and every other section of this ADR remain in
force.

Rationale:

- The cut in PR #1275 removed `on.merge_group` from
  `.github/workflows/probe-merge-queue.yml`. GitHub evaluates workflow triggers
  from the workflow file present at the event commit SHA or ref, and
  `merge_group` is a separate event from `pull_request` and `push`. A workflow
  without `on.merge_group` cannot be automatically triggered by merge queue
  candidates.
- The 30-day post-cut window is a cost-observation window, not a correctness
  condition for trigger removal. Waiting 30 days does not strengthen the
  structural proof and does not prevent later configuration drift.
- A 30-day post-cut cost comparison remains useful as optional post-hoc
  reporting; it is not a prerequisite for closing #1250 and makes no SLO
  claim.

Redefined #1250 AC4 (replaces the superseded sentence; AC identifiers are
unchanged):

- Structural verification on canonical main: `probe-merge-queue.yml` has no
  `on.merge_group` trigger; retained triggers are only
  `pull_request` with `branches: [queue-probe]`, `push` with
  `branches: [queue-probe]`, and `workflow_dispatch`; the `queue-probe` branch
  is absent; no workflow calls `probe-merge-queue`; and the workflow file is
  unchanged from the PR #1275 merge commit through the recorded readback.
- Observed-event verification: over the natural post-cut `merge_group` cohort
  through the recorded readback time, `probe-merge-queue` has zero workflow
  runs, zero allocated jobs, and zero runner-seconds. Existing pre-cut runs
  show no post-cut re-run (`run_attempt` remains 1 and no `updated_at` changes
  after the cut). The zero-runner statement applies only to
  `probe-merge-queue`, not to the other workflows on the same candidates.
- Authority preservation: PR #1275 changed no required status check and no
  merge authority, and `probe-merge-queue` was not a required context before
  or after the cut. Separate repository changes after the cut (workflow
  retirement and required-context consolidation) are recorded with their own
  evidence and are not attributed to #1250.
- Optional post-hoc cost report: a 30-day post-cut comparison may be recorded
  later using job-level runner-seconds; it is optional and does not block
  closure.
- AC1, AC2, AC3, and AC5 retain their existing definitions and evidence. #1250
  may close when this redefined AC4 and the other ACs are satisfied with
  linked evidence.
