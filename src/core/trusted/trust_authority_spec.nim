import core/trusted/layer_declaration
axiomLayer "trusted"
{.push raises: [].}

import std/json
import std/options
import std/strutils
import core/json/json_utils
import core/axiom_pragmas

## Trust Authority Specification — the single source of truth (SSOT) for the
## I7 TrustCommit authority model (Wave7A).
##
## Purpose
##   I7 protects *authoritative trust-state transitions*, not individual file
##   writes. This module fixes the semantic axes that the I7-A (semantic
##   authority) and I7-B (persistence escape) gates enforce:
##
##     A = DeclaredAuthorityRoots     = { trust_commit.commitVerification }
##     C = ReverseReachable(A)        # TrustCommit callable closure (syntactic)
##     M = Inferred trust-relevant mutation functions
##
##   Invariants (all must hold for I7 GREEN; "0 findings" alone is insufficient):
##     I7-1  Durable-effect classification:  UnknownDurableEffects = {}
##     I7-2  Authority provenance safety:    M ⊆ C
##     I7-3  Authority-root declaration:     A = DeclaredAuthorityRoots,
##                                           C = ReverseReachable(A)
##     I7-4  Persistence escape isolation:   RawAuthoritativePersistence ⊆ C
##
##   Certificate definition:
##     persistence = Derived, canonicality = true,
##     decisionInfluence = TrustRelevant, sourceOfTruth = VerifiedClaim /
##     TrustCommit-derived state.
##
## Design notes
##   - The two axes (Persistence Authority, Decision Influence) are orthogonal:
##     an artifact can be Derived in persistence yet TrustRelevant in decision
##     influence (Certificate), or Authoritative in both (TrustCommit journal).
##   - Storage representation is modelled as a *projection* of the authority
##     model (path is a result, not a cause), so the I7-B escape detector does
##     not hardcode filesystem paths.

type
  PersistenceAuthority* = enum
    paNonAuthoritative  ## transient/sandbox: no durable trust authority
    paDerived           ## regenerable derived / cache artifact
    paAuthoritative     ## authoritative trust state

  DecisionInfluence* = enum
    diNone             ## never used as a trust-decision input
    diTrustRelevant    ## consumed as a trust-decision input

  DurableEffectClass* = enum
    decTransient    ## transient compiler / sandbox I/O (temp, disposable)
    decSandbox      ## sandbox-scoped I/O
    decCache        ## performance cache / CAS staging (regenerable)
    decDerived      ## derived canonical artifact (Certificate, stale area)
    decAuthoritative## TrustCommit durable trust state
    decUnknown      ## unclassified durable effect → I7-1 FAIL

  TrustAuthorityState* = enum
    stVerifiedClaim     ## primary authoritative state (deriveClaim output)
    stAttestation       ## verification evidence bundle
    stPromotionRecord   ## promotion transition record
    stJournal           ## TrustCommit durable journal (authoritative)
    stCertificate       ## derived canonical projection (TrustRelevant)

# ---------------------------------------------------------------------------
# A = DeclaredAuthorityRoots (I7-3)
# ---------------------------------------------------------------------------
## The single trust-mutation transaction root. All authoritative trust state
## transitions must be provenance-reachable from this root.
const declaredTrustAuthorityRoots*: seq[string] = @[
  "trust_commit.commitVerification"
]

# ---------------------------------------------------------------------------
# Authoritative state inventory (I7-2 classification)
# ---------------------------------------------------------------------------
const authoritativeTrustStates*: seq[TrustAuthorityState] = @[
  stVerifiedClaim,
  stAttestation,
  stPromotionRecord,
  stJournal,
]

## TrustRelevant-derived states — Derived in persistence but consumed as a
## trust-decision input. Excluded from I7-A (no persistence authority) but
## watched by I7-B (representation escape) and migration-targeted.
const trustRelevantDerivedStates*: seq[TrustAuthorityState] = @[
  stCertificate
]

# ---------------------------------------------------------------------------
# Persistence authority classification (I7-1 durable effect class)
# ---------------------------------------------------------------------------
func persistenceAuthorityOf*(state: TrustAuthorityState): PersistenceAuthority {.inline.} =
  # case-converted: state
  if state in {stVerifiedClaim, stAttestation, stPromotionRecord, stJournal}:
    result = paAuthoritative
  elif state == stCertificate:
    result = paDerived

func decisionInfluenceOf*(state: TrustAuthorityState): DecisionInfluence {.inline.} =
  # case-converted: state
  if state == stCertificate:
    result = diTrustRelevant
  elif state in {stVerifiedClaim, stAttestation, stPromotionRecord, stJournal}:
    result = diTrustRelevant
  # transient / cache / sandbox states are not part of this axis; they default
  # to diNone via their owning class (see durableEffectClassOf).

func durableEffectClassOf*(kind: string): DurableEffectClass {.inline.} =
  ## Map a named persistence-effect family onto its durable-effect class.
  ## `kind` is one of the closed-world classification labels produced by the
  ## I7 persistence-effect detector. Unknown labels fail closed (I7-1).
  # case-converted: kind
  if kind == "transient": result = decTransient
  elif kind == "sandbox": result = decSandbox
  elif kind == "cache": result = decCache
  elif kind == "derived": result = decDerived
  elif kind == "authoritative": result = decAuthoritative
  else: result = decUnknown

func isAuthoritativeEffect*(c: DurableEffectClass): bool {.inline.} =
  c == decAuthoritative

func isTrustRelevantDerived*(c: DurableEffectClass): bool {.inline.} =
  c == decDerived

# ---------------------------------------------------------------------------
# Storage representation — a projection of the authority model (I7-B)
# ---------------------------------------------------------------------------
## Canonical storage representation roots. These are the *authoritative-state
## representations* the raw-escape detector must protect. Derived quarantine /
## stale areas are separate (not authoritative).
const authoritativeStorageRepresentations*: seq[string] = @[
  ## journal dir is authoritative (I3). Relative to a repo/base root.
  "data/trusted/journal",
]

const derivedStorageRepresentations*: seq[string] = @[
  ## derived canonical cert area + its quarantine/stale sub-area.
  "src/verification/certificates",
  "src/verification/certificates/stale",
  # runtime canonical store (data/trusted/certificates) is a derived
  # materialization of TrustCommit-authoritative state; the journal
  # remains the sole authoritative representation.
  "data/trusted/certificates",
]

func isAuthoritativeRepresentation*(path: string): bool {.inline.} =
  for r in authoritativeStorageRepresentations:
    if path.contains(r):
      return true
  false

func isDerivedRepresentation*(path: string): bool {.inline.} =
  for r in derivedStorageRepresentations:
    if path.contains(r):
      return true
  false

# ---------------------------------------------------------------------------
# TrustedExecutorSet membership contract (ADR-0021 D7 / ADR-0025 Amendment B)
# ---------------------------------------------------------------------------
## Pure issuance-time judgment over the trusted-set document text. Callers own
## all filesystem I/O and root resolution (the trusted set is read ONLY from
## the default-branch checkout, never from a PR head); this module provides ONE
## parser for the CLI issuance gate (src/cli/cert_cli.nim), the standalone
## checker (tools/ci/verify_executor_membership.nim), and the fixture tests,
## so the live gate and the contract cannot drift.
##
## Verdict codes:
##   0 -- blob is a member of the trusted executor set
##   1 -- blob NOT a member (fail-closed denial; message names the set)
##   2 -- configuration error (malformed blob OID, unparsable document, missing
##        trusted[] array, malformed entry) -- also fail-closed.

const
  ExecutorAuthorityConfigRel* = "config/executor_authority.json"
  ExecutorMembershipPrefix* = "verify_executor_membership: "

type
  ExecutorMembership* = object
    code*: int       ## 0 member, 1 denied, 2 configuration error
    message*: string

func isExecutorBlobOid*(s: string): bool {.axiomDecision(
  id = "DECISION-0841",
  reason = "TrustedExecutorSet OID validation is a pure fail-closed predicate shared by the mint gate and checker",
  adr = "docs/adr/0021-execution-authority.md",
  introduced = "v121").} =
  ## True iff `s` is a lowercase 40-hex git blob object id.
  if s.len != 40:
    return false
  for ch in s:
    if ch notin {'0'..'9', 'a'..'f'}:
      return false
  true

func stripExecutorAuthorityComments*(raw: string): string =
  ## Project away full-line `//` documentation comments before JSON parsing.
  ## Only whole lines are stripped; inline `//` inside JSON stays a parse error.
  var lines: seq[string] = @[]
  for line in raw.splitLines():
    if line.strip().startsWith("//"):
      lines.add ""
    else:
      lines.add line
  lines.join("\n")

func executorMembershipFromText*(configText, sourceLabel, blob: string): ExecutorMembership {.axiomDecision(
  id = "DECISION-0842",
  reason = "TrustedExecutorSet membership judgment is a pure fail-closed predicate shared by the mint gate and checker",
  adr = "docs/adr/0021-execution-authority.md",
  introduced = "v121").} =
  ## Judge `blob` against the trusted-set document text `configText`.
  ## `sourceLabel` appears in diagnostic messages only; no file is read here.
  if not isExecutorBlobOid(blob):
    return ExecutorMembership(code: 2,
      message: ExecutorMembershipPrefix & "malformed blob OID: '" & blob &
        "' (expected 40-hex)")
  let stripped = stripExecutorAuthorityComments(configText)
  let parsed = parseJsonOpt(stripped)
  if parsed.isNone:
    return ExecutorMembership(code: 2,
      message: ExecutorMembershipPrefix & "cannot parse trusted set from " &
        sourceLabel & " (configuration error - fail closed)")
  let doc = parsed.get()
  if doc.kind != JObject or not doc.hasKey("trusted"):
    return ExecutorMembership(code: 2,
      message: ExecutorMembershipPrefix & "cannot parse trusted set from " &
        sourceLabel & " (configuration error - fail closed)")
  let entries = doc{"trusted"}
  if entries.isNil or entries.kind != JArray:
    return ExecutorMembership(code: 2,
      message: ExecutorMembershipPrefix & "cannot parse trusted set from " &
        sourceLabel & " (configuration error - fail closed)")
  var trusted: seq[string] = @[]
  for entry in entries:
    if entry.kind != JString or not isExecutorBlobOid(entry.getStr()):
      return ExecutorMembership(code: 2,
        message: ExecutorMembershipPrefix &
          "malformed trusted-set entry in " & sourceLabel &
          " (configuration error)")
    trusted.add entry.getStr()
  if blob in trusted:
    return ExecutorMembership(code: 0,
      message: ExecutorMembershipPrefix & "blob " & blob &
        " in trusted executor set")
  ExecutorMembership(code: 1,
    message: ExecutorMembershipPrefix & "blob " & blob &
      " not in trusted executor set (retired)")

{.pop.}
