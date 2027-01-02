{.push raises: [CatchableError].}

## Unit tests for cli/merge_cli — MergeAdmissible pure predicate.
##
## Platform check evidence (required checks, workflow identity, verdict
## runs) is GitHub's merge-time authority (ruleset delegation, P12) and is
## NOT re-tested here. This file covers the Axiom product passes: snapshot
## presence, base freshness (Pass 0), trust surface, change graph, candidate
## binding, certificate continuity, rotation/closure adjudication, the
## dry-run exit contract (verdict → check conclusion) and the dry-run JSON
## shape.
##
## P12 RETAINED (re-affirmed 2026-10-21, ADR-0035 §1): the predicate
## deliberately does NOT collect check-runs, does NOT re-derive required
## status checks and does NOT re-verify producer identity. That is the
## platform's merge-time authority (repository ruleset required status
## checks + the App-published admission-check context; the org ruleset's
## sha-pinned required workflow is retired, ADR-0041); re-implementing
## it here would be a duplicate of a platform guarantee — and, per ADR-0025
## Amendment B, was removed on 2026-09-29 for exactly that reason. The four
## walls against re-introducing it are recorded in ADR-0035 §1.
##
## SSOT SPLIT (ADR-0035 §3 — three copies of one fact are not an SSOT):
##   * config/policy/merge_admission.json is the NORMATIVE machine-readable
##     SSOT — the required-check set and the recorded producer identities.
##   * src/cli/merge_cli.nim RequiredChecks / RequiredWorkflowIds are the
##     DERIVED source-level mirror of that policy (runtime consumers: none —
##     they declare identity, they do not enforce it). Since policy v1.19.0
##     (hybrid authority rotation) the RequiredWorkflowIds binding is
##     (job, workflowPath) — the path identity; the numeric workflow id
##     survives in the policy only as workflowIdObservation, an observed-at
##     record (repository-scoped ids are reassigned on repository
##     recreation).
##   * tools/merge_ruleset_drift_monitor.nim is the THREE-WAY checker
##     (policy ↔ constants ↔ live ruleset ↔ live producer) that keeps the
##     mirror honest; it is POST-HOC monitoring, never merge-time
##     enforcement.
## The tests below therefore assert the Axiom-side predicate passes; the
## policy↔mirror↔live agreement is asserted by
## tests/unit/test_merge_ruleset_drift_monitor.nim.
##
## All other CLI wiring is exercised implicitly via the
## planAxActions / action_interpreter_cli test suite.

import std/[strutils, unittest, options, sets, tables, base64, os]
import std/algorithm
import std/json

import cli/action_plan_cli
import cli/cli_types
import cli/merge_cli
import ci/rotation_pin_anchor_check
import core/policy/change_graph_facts
import core/policy/rotation_closure_facts
import core/results
import infrastructure/certificate_attestation
import verification/ledger_side_ref
import verification/certificate_identity

# ---------------------------------------------------------------------------
# Fixtures
# ---------------------------------------------------------------------------

const okCheck = CheckStatus(name: "admission-check", conclusion: "success")

# ---------------------------------------------------------------------------
# MergeAdmissionResult enum values are first-class
# ---------------------------------------------------------------------------

suite "MergeAdmissionResult — enum values":
  test "all four variants exist and are distinct":
    check mergeGo != mergeRebaseRequired
    check mergeGo != mergeChecksIncomplete
    check mergeGo != mergeAborted
    check mergeRebaseRequired != mergeChecksIncomplete
    check mergeRebaseRequired != mergeAborted
    check mergeChecksIncomplete != mergeAborted

# ---------------------------------------------------------------------------
# planAxActions routes "merge" to a CliAction
# ---------------------------------------------------------------------------

suite "planAxActions — ax merge subcommand":
  test "merge subcommand dispatches to cliCommandMerge":
    let actions = planAxActions(@["merge", "42"])
    var foundMerge = false
    for a in actions:
      if a.commandKind == cliCommandMerge: foundMerge = true
    check foundMerge

  test "merge --dry-run routes through planAxActions":
    let actions = planAxActions(@["merge", "42", "--dry-run"])
    var foundMerge = false
    for a in actions:
      if a.commandKind == cliCommandMerge: foundMerge = true
    check foundMerge

  test "help entry for ax merge exists":
    var found = false
    for entry in axCommandHelpEntries():
      if entry.name == "ax merge": found = true
    check found

  test "unknown subcommand still falls through":
    let actions = planAxActions(@["merge"])
    check actions.len > 0

# ---------------------------------------------------------------------------
# Admission contract suite — v8 invariants (docs/spec/merge_admission_controller.md)
# ---------------------------------------------------------------------------

func factsWith(headSha: string; validations: seq[ValidationAttempt];
               hits: seq[TrustSurfaceHit] = @[]; complete: bool = true;
               fileCount: int = 3; graphValid: bool = true): AdmissionFacts {.raises: [].} =
  AdmissionFacts(
    headSha: headSha, baseSha: "current-main",
    validations: validations,
    prFileCount: fileCount, listingComplete: complete,
    trustSurfaceHits: hits,
    changeGraph: ChangeGraphStatus(valid: graphValid, nodeCount: 1),
    mergeableState: "clean")

let goValidations = @[
  ValidationAttempt(jobName: "admission-check", workflowId: 365692388, runId: 10, attempt: 1, conclusion: "success")]

# ---------------------------------------------------------------------------
# Rotation-fact fixtures (Pass 2.97) — the verdict fail-closes on UNSPECIFIED
# (DEBT#501 closed FIXED), so fixtures that test a NON-rotation pass attach a
# NORMAL adjudication (closure equal — the ordinary qualification) to keep
# their GO assertions scoped to the pass under test.
# ---------------------------------------------------------------------------

func normalRotation(): RotationAdjudication {.raises: [].} =
  var s = initHashSet[string]()
  s.incl("100644 blob a1\tci/checker.mk")
  # The candidate-delta leg (Amendment F): a fixture closure-neutral PR —
  # derived(M) == derived(B) → rqNormal, the ordinary qualification.
  adjudicateRotation(s, s, s, some(s), some(s), @[])

# ---------------------------------------------------------------------------
# Certificate-continuity (Pass 2.96) fixtures — Phase 5 INV-1 snapshot binding
# ---------------------------------------------------------------------------

proc certFacts(headSha: string; signatureOk: bool = true;
               certHeadSha: string = headSha;
               certBaseSha: string = "current-main";
               policyDigest: string = "pol-now"; scopeDigest: string = "sc-now";
               currentPolicyDigest: string = "pol-now";
               currentScopeDigest: string = "sc-now";
               certRequired: bool = true): AdmissionFacts {.raises: [].} =
  var f = factsWith(headSha, goValidations)
  f.certificate = some(CertificateContinuityFacts(
    subjectId: "ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12",
    baseSha: certBaseSha, headSha: certHeadSha,
    headTreeDigest: "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcd",
    policyDigest: policyDigest, scopeDigest: scopeDigest,
    evidenceDigest: "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210",
    signatureOk: signatureOk,
    currentPolicyDigest: currentPolicyDigest,
    currentScopeDigest: currentScopeDigest))
  f.certRequired = certRequired
  f.rotation = some(normalRotation())
  f

suite "Admission contract — certificate continuity (Pass 2.96)":
  test "certRequired=true with no certificate → DENY (NO_CERT)":
    var f = factsWith("h", goValidations)
    f.certRequired = true
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(f))
    let o = MergeAdmissible(rec, "current-main")
    check o.result == mergeAborted
    check o.reasonCode == "NO_CERT"

  test "certificate with invalid signature → DENY (CERT_INVALID)":
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(certFacts("h", signatureOk = false)))
    let o = MergeAdmissible(rec, "current-main")
    check o.result == mergeAborted
    check o.reasonCode == "CERT_INVALID"

  test "certificate bound to a different head → DENY (SUBJECT_MISMATCH)":
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(certFacts("h", certHeadSha = "old-head-sha")))
    let o = MergeAdmissible(rec, "current-main")
    check o.result == mergeAborted
    check o.reasonCode == "SUBJECT_MISMATCH"

  test "certificate policyDigest drift → DENY (POLICY_MISMATCH)":
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(certFacts("h", policyDigest = "pol-old")))
    let o = MergeAdmissible(rec, "current-main")
    check o.result == mergeAborted
    check o.reasonCode == "POLICY_MISMATCH"

  test "certificate scopeDigest drift → DENY (SCOPE_MISMATCH)":
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(certFacts("h", scopeDigest = "scope-old")))
    let o = MergeAdmissible(rec, "current-main")
    check o.result == mergeAborted
    check o.reasonCode == "SCOPE_MISMATCH"

  test "bound certificate matching the environment → GO":
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(certFacts("h")))
    check MergeAdmissible(rec, "current-main").result == mergeGo

suite "Admission contract — the certificate requirement is ON (flag-flip fixture)":
  ## The predicate reads `CertRequired` (src/cli/merge_cli.nim), NOT the
  ## certRequired field of config/policy/merge_admission.json — the policy entry
  ## was a mirror with no checker between it and the constant
  ## (tools/ci/merge_admission_cert_mirror_gate.nim closes the mirror half; it
  ## deliberately does NOT decide the value). These cases pin the VALUE from the
  ## predicate side so that flipping the constant fails here: the certificate
  ## requirement is an independent Trust Fact, not a temporary bootstrap that can
  ## be switched off without a failing test saying so.
  test "the effective constant is ON — CertRequired == true":
    check CertRequired == true

  test "the shipped constant is ON — collectAdmissionFacts defaults to it":
    var f = factsWith("h", goValidations)
    f.certRequired = CertRequired
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(f))
    let o = MergeAdmissible(rec, "current-main")
    check o.result == mergeAborted
    check o.reasonCode == "NO_CERT"

  test "no certificate bound + certRequired=false → GO (the requirement is what denies)":
    ## The negative twin of the case above: it fixes what `certRequired=false`
    ## MEANS, so the deny above is attributable to the flag rather than to some
    ## unrelated missing fact. Without it a future flip could be dismissed as
    ## "the certificate was already optional".
    var f = factsWith("h", goValidations)
    f.certRequired = false
    f.certificate = none(CertificateContinuityFacts)
    f.rotation = some(normalRotation())
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(f))
    check MergeAdmissible(rec, "current-main").result == mergeGo

# ---------------------------------------------------------------------------
# Vault-certificate continuity (Pass 2.96b) fixtures — proof-required
# admission contract §3/§4.3. The sibling of Pass 2.96: Option fact +
# required-flag, same mirror convention (VaultCertRequired const ↔ policy
# key ↔ this facts field), journal-string reason vocabulary, and the
# TRUST_SURFACE_MODIFIED manual-merge exception untouched (the combined
# trust-surface case below pins the precedence).
# ---------------------------------------------------------------------------

func vaultTarget(modulePath: string; functionName: string; irHash: string;
                 present: bool = true; match: bool = true): VaultCertTarget {.raises: [].} =
  VaultCertTarget(modulePath: modulePath, functionName: functionName, irHash: irHash,
    certPresent: present, irHashMatch: (if present: match else: false))

proc vaultFacts(headSha: string; targets: seq[VaultCertTarget];
                policyEpoch: string = "pol-epoch"; scopeEpoch: string = "scope-epoch";
                currentPolicy: string = "pol-epoch"; currentScope: string = "scope-epoch";
                vaultRequired: bool = true;
                hits: seq[TrustSurfaceHit] = @[]): AdmissionFacts {.raises: [].} =
  ## A Pass 2.96-satisfied + rotation-NORMAL snapshot with the vault fact
  ## bound, so the GO/deny assertions stay scoped to Pass 2.96b.
  var f = certFacts(headSha)
  f.vaultCert = some(VaultCertContinuityFacts(
    targets: targets, policyEpochDigest: policyEpoch, scopeEpochDigest: scopeEpoch,
    currentPolicyDigest: currentPolicy, currentScopeDigest: currentScope))
  f.vaultCertRequired = vaultRequired
  if hits.len > 0:
    f.trustSurfaceHits = hits
  f

suite "Admission contract — vault certificate continuity (Pass 2.96b)":
  test "required + bound targets all present and identity-matching → GO":
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(vaultFacts("h", @[vaultTarget(
        "src/core/orchestrator/orchestrator_api.nim", "normalizeMaxWorkers",
        "c14243cdc6d5628d64cb11ff38a9b7cf5cd04a817c5ed28979cc1b0f28c24e39")])))
    let o = MergeAdmissible(rec, "current-main")
    check o.result == mergeGo
    check o.reasonCode == "GO"

  test "required + manifest target without a vault certificate → DENY (NO_CERT)":
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(vaultFacts("h", @[vaultTarget(
        "src/core/orchestrator/orchestrator_api.nim", "normalizeMaxWorkers",
        "c14243cdc6d5628d64cb11ff38a9b7cf5cd04a817c5ed28979cc1b0f28c24e39",
        present = false)])))
    let o = MergeAdmissible(rec, "current-main")
    check o.result == mergeAborted
    check o.reasonCode == "NO_CERT"
    check o.reason.contains("Pass 2.96b")
    check o.reason.contains("normalizeMaxWorkers")

  test "required + vault cert identity mismatch → DENY (SUBJECT_MISMATCH)":
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(vaultFacts("h", @[vaultTarget(
        "src/core/orchestrator/orchestrator_api.nim", "normalizeMaxWorkers",
        "c14243cdc6d5628d64cb11ff38a9b7cf5cd04a817c5ed28979cc1b0f28c24e39",
        match = false)])))
    let o = MergeAdmissible(rec, "current-main")
    check o.result == mergeAborted
    check o.reasonCode == "SUBJECT_MISMATCH"
    check o.reason.contains("Pass 2.96b")

  test "policy epoch drift → DENY (POLICY_MISMATCH)":
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(vaultFacts("h", @[vaultTarget(
        "src/core/orchestrator/orchestrator_api.nim", "normalizeMaxWorkers",
        "c14243cdc6d5628d64cb11ff38a9b7cf5cd04a817c5ed28979cc1b0f28c24e39")],
        policyEpoch = "pol-at-b")))
    let o = MergeAdmissible(rec, "current-main")
    check o.result == mergeAborted
    check o.reasonCode == "POLICY_MISMATCH"
    check o.reason.contains("Pass 2.96b")

  test "scope epoch drift → DENY (SCOPE_MISMATCH)":
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(vaultFacts("h", @[vaultTarget(
        "src/core/orchestrator/orchestrator_api.nim", "normalizeMaxWorkers",
        "c14243cdc6d5628d64cb11ff38a9b7cf5cd04a817c5ed28979cc1b0f28c24e39")],
        scopeEpoch = "scope-at-b")))
    let o = MergeAdmissible(rec, "current-main")
    check o.result == mergeAborted
    check o.reasonCode == "SCOPE_MISMATCH"
    check o.reason.contains("Pass 2.96b")

  test "first sorted target wins the deny (deterministic)":
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(vaultFacts("h", @[
        vaultTarget("src/a.nim", "alphaFunc", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
          present = false),
        vaultTarget("src/b.nim", "betaFunc", "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
          match = false)])))
    let o = MergeAdmissible(rec, "current-main")
    check o.reasonCode == "NO_CERT"
    check o.reason.contains("alphaFunc")

  test "vaultCertRequired=false + failing fact → GO (the requirement is what denies)":
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(vaultFacts("h", @[vaultTarget(
        "src/core/orchestrator/orchestrator_api.nim", "normalizeMaxWorkers",
        "c14243cdc6d5628d64cb11ff38a9b7cf5cd04a817c5ed28979cc1b0f28c24e39",
        present = false)], vaultRequired = false)))
    check MergeAdmissible(rec, "current-main").result == mergeGo

  test "required + fact none (no in-scope targets) → GO (recorded skip)":
    var f = certFacts("h")
    f.vaultCert = none(VaultCertContinuityFacts)
    f.vaultCertRequired = true
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(f))
    check MergeAdmissible(rec, "current-main").reasonCode == "GO"

  test "COMBINED — trust-surface hit + vaultCertRequired + failing vault fact → TRUST_SURFACE_MODIFIED wins (exit 0)":
    ## Contract §3 HARD: the TRUST_SURFACE_MODIFIED manual-merge exception is
    ## untouched by Pass 2.96b — the trust-surface pass (2.7/2.8) precedes it,
    ## so a PR that both touches a trust-surface file and fails the vault
    ## demand routes to the manual path (exit 0), never to a vault deny.
    let rec = VerificationRecord(headSha: "h", baseSha: "current-main",
      requiredChecks: @[okCheck],
      admission: some(vaultFacts("h", @[vaultTarget(
        "src/core/orchestrator/orchestrator_api.nim", "normalizeMaxWorkers",
        "c14243cdc6d5628d64cb11ff38a9b7cf5cd04a817c5ed28979cc1b0f28c24e39",
        present = false)],
        hits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")])))
    let o = MergeAdmissible(rec, "current-main")
    check o.result == mergeAborted
    check o.reasonCode == "TRUST_SURFACE_MODIFIED"
    check dryRunExit(o) == 0

  test "Pass 0 outranks 2.96b (stale base still the deny with a failing vault fact)":
    var f = vaultFacts("h", @[vaultTarget(
      "src/core/orchestrator/orchestrator_api.nim", "normalizeMaxWorkers",
      "c14243cdc6d5628d64cb11ff38a9b7cf5cd04a817c5ed28979cc1b0f28c24e39",
      present = false)])
    f.certRequired = false
    let rec = VerificationRecord(headSha: "h", baseSha: "old-base",
      requiredChecks: @[okCheck],
      admission: some(f))
    check MergeAdmissible(rec, "current-main").reasonCode == "STALE_BASE"

  test "2.96b deny codes keep the fail-closed exit binding":
    for code in ["NO_CERT", "SUBJECT_MISMATCH", "POLICY_MISMATCH", "SCOPE_MISMATCH"]:
      check dryRunExit(MergeAdmissionOutcome(result: mergeAborted, reason: "",
                                             reasonCode: code)) == 1

  test "dry-run JSON marks the 2.96b state (bound targets / recorded skip)":
    let bound = buildDryRunJson(42, "h", "b",
      MergeAdmissionOutcome(result: mergeGo, reasonCode: "GO", reason: "all green"),
      none(RotationAdjudication), preflight = false,
      vaultCertRequired = true, vaultCertTargets = 2)
    check bound["vaultCert"]["required"].getBool == true
    check bound["vaultCert"]["targets"].getInt == 2

    let skipped = buildDryRunJson(42, "h", "b",
      MergeAdmissionOutcome(result: mergeGo, reasonCode: "GO", reason: "all green"),
      none(RotationAdjudication), preflight = false,
      vaultCertRequired = true, vaultCertTargets = -1)
    check skipped["vaultCert"]["required"].getBool == true
    check skipped["vaultCert"]["targets"].kind == JNull

    let off = buildDryRunJson(42, "h", "b",
      MergeAdmissionOutcome(result: mergeGo, reasonCode: "GO", reason: "all green"),
      none(RotationAdjudication))
    check off["vaultCert"]["required"].getBool == false

suite "Admission contract — the vault certificate requirement is ON (flag-flip fixture)":
  test "the effective constant is ON — VaultCertRequired == true":
    check VaultCertRequired == true

  test "the shipped collection fills the const":
    var f = factsWith("h", goValidations)
    f.vaultCertRequired = VaultCertRequired
    check f.vaultCertRequired == true

suite "Admission contract — missing facts never admit":
  test "admission = None → DENY (FACTS_MISSING)":
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck],
      admission: none(AdmissionFacts))
    let outcome = MergeAdmissible(rec, "b")
    check outcome.result == mergeAborted
    check outcome.reasonCode == "FACTS_MISSING"

# ---------------------------------------------------------------------------
# Base freshness (Pass 0) — Axiom decides freshness at evaluation time;
# GitHub re-binds the same fact at merge time (strict / queue invalidation).
# ---------------------------------------------------------------------------

suite "Admission contract — base freshness (Pass 0)":
  test "verified base != current main → DENY (STALE_BASE)":
    let rec = VerificationRecord(headSha: "h", baseSha: "abcdef0123456789",
      requiredChecks: @[okCheck],
      admission: some(factsWith("h", goValidations)))
    let outcome = MergeAdmissible(rec, "fedcba9876543210")
    check outcome.result == mergeAborted
    check outcome.reasonCode == "STALE_BASE"
    check outcome.reason.contains("abcdef012345")
    check outcome.reason.contains("fedcba987654")
    check outcome.reason.contains("freshness")

  test "verified base == current main → GO":
    var f = factsWith("h", goValidations)
    f.rotation = some(normalRotation())
    let rec = VerificationRecord(headSha: "h", baseSha: "abcdef0123456789",
      requiredChecks: @[okCheck],
      admission: some(f))
    check MergeAdmissible(rec, "abcdef0123456789").result == mergeGo

  test "unrecorded base → DENY (BASE_UNRECORDED — never admit on missing facts)":
    let rec = VerificationRecord(headSha: "h", baseSha: "",
      requiredChecks: @[okCheck],
      admission: some(factsWith("h", goValidations)))
    let outcome = MergeAdmissible(rec, "abcdef0123456789")
    check outcome.result == mergeAborted
    check outcome.reasonCode == "BASE_UNRECORDED"

  test "unrecorded base outranks the later passes (freshness is evaluated early)":
    # Trust surface would deny too — the verdict must still be the freshness
    # one, i.e. Pass 0 precedes the product passes.
    var hitFacts = factsWith("h", goValidations)
    hitFacts.trustSurfaceHits = @[TrustSurfaceHit(path: ".github/workflows/ci.yml",
                                                  renamedFrom: "")]
    let hit = hitFacts
    let rec = VerificationRecord(headSha: "h", baseSha: "",
      requiredChecks: @[okCheck], admission: some(hit))
    check MergeAdmissible(rec, "abcdef0123456789").reasonCode == "BASE_UNRECORDED"

# ---------------------------------------------------------------------------
# Freshness anchor — the EVENT-FROZEN base, not the live PR API `base.sha`.
# `AXIOM_MAIN_SHA` (`github.event.pull_request.base.sha ||
# github.event.merge_group.base_sha`) is the base the run's evidence was
# produced against and the base the certificate was minted against. Binding
# the live `pulls/N` value instead made every landing PR invalidate every
# other queued PR with a STALE_BASE false deny (~247 min of wasted CI
# measured 2026-10-04). The anchor is therefore the same declared value on
# both sides of Pass 0, and the certificate's construction base is checked
# against it so the actuator's (base, head) ledger lookup resolves the very
# certificate admission approved.
# ---------------------------------------------------------------------------

const QueueBase = "1111111111111111111111111111111111111111"
const MovedMain = "2222222222222222222222222222222222222222"

suite "Admission contract — freshness anchor (event-frozen base)":
  test "queue-event anchor (merge_group base_sha) == recorded base → GO":
    let rec = VerificationRecord(headSha: "h", baseSha: QueueBase,
      requiredChecks: @[okCheck],
      admission: some(certFacts("h", certBaseSha = QueueBase)))
    let o = MergeAdmissible(rec, QueueBase)
    check o.result == mergeGo
    check o.reasonCode == "GO"

  test "genuinely stale anchor (recorded base != declared main) → DENY (STALE_BASE)":
    # The queue-path identity does NOT make the deny unreachable: a declared
    # main that differs from the recorded anchor (re-verification after the
    # base moved) still denies.
    let rec = VerificationRecord(headSha: "h", baseSha: QueueBase,
      requiredChecks: @[okCheck],
      admission: some(certFacts("h", certBaseSha = QueueBase)))
    let o = MergeAdmissible(rec, MovedMain)
    check o.result == mergeAborted
    check o.reasonCode == "STALE_BASE"

  test "unrecorded anchor → DENY (BASE_UNRECORDED kept for callers with no anchor)":
    let rec = VerificationRecord(headSha: "h", baseSha: "",
      requiredChecks: @[okCheck],
      admission: some(factsWith("h", goValidations)))
    check MergeAdmissible(rec, MovedMain).reasonCode == "BASE_UNRECORDED"

suite "Admission contract — ledger cert key alignment (base, head) PAIR":
  test "certified base == anchor → GO (loadLedgerCertFor's pair key resolves)":
    # The actuator keys the ledger on (baseSha, headSha). Admission approves a
    # certificate only when its certified base IS the anchor the actuator will
    # look it up with, so an approved admission never reaches the post-merge
    # continuity check with an unresolvable certificate.
    let rec = VerificationRecord(headSha: "h", baseSha: QueueBase,
      requiredChecks: @[okCheck],
      admission: some(certFacts("h", certBaseSha = QueueBase)))
    check MergeAdmissible(rec, QueueBase).result == mergeGo

  test "certified base != anchor → DENY (SUBJECT_MISMATCH — pair key would miss)":
    let rec = VerificationRecord(headSha: "h", baseSha: QueueBase,
      requiredChecks: @[okCheck],
      admission: some(certFacts("h", certBaseSha = MovedMain)))
    let o = MergeAdmissible(rec, QueueBase)
    check o.result == mergeAborted
    check o.reasonCode == "SUBJECT_MISMATCH"
    check o.reason.contains("certified baseSha")
    check o.reason.contains("admission base")

  test "head drift still outranks the base check (INV-1 head is checked first)":
    let rec = VerificationRecord(headSha: "h", baseSha: QueueBase,
      requiredChecks: @[okCheck],
      admission: some(certFacts("h", certHeadSha = "old-head-sha", certBaseSha = QueueBase)))
    check MergeAdmissible(rec, QueueBase).reasonCode == "SUBJECT_MISMATCH"

suite "Dry-run exit contract (verdict → check conclusion)":
  test "GO → exit 0":
    check dryRunExit(MergeAdmissionOutcome(result: mergeGo, reason: "", reasonCode: "GO")) == 0

  test "NOT-ADMIT → exit 1 (fail-closed binding)":
    for code in ["STALE_BASE", "BASE_UNRECORDED", "FACTS_MISSING",
                 "GRAPH_INVALID", "BINDING_MISMATCH",
                 "NO_CERT", "CERT_INVALID", "SUBJECT_MISMATCH",
                 "ROT_UNSPECIFIED"]:
      check dryRunExit(MergeAdmissionOutcome(result: mergeAborted, reason: "",
                                             reasonCode: code)) == 1

  test "TRUST_SURFACE_MODIFIED → exit 0 (policy: architect manual-merge path — the check must not seal it)":
    check dryRunExit(MergeAdmissionOutcome(result: mergeAborted, reason: "",
                                           reasonCode: "TRUST_SURFACE_MODIFIED")) == 0

  test "dry-run exit equals the predicate verdict for the stale case":
    let rec = VerificationRecord(headSha: "h", baseSha: "old-base",
      requiredChecks: @[okCheck],
      admission: some(factsWith("h", goValidations)))
    let outcome = MergeAdmissible(rec, "new-main")
    check dryRunExit(outcome) == 1
    check outcome.reasonCode == "STALE_BASE"

suite "Admission contract — trust surface":
  test "trust-surface file modified → DENY (TRUST_SURFACE_MODIFIED)":
    var hitFacts = factsWith("h", goValidations)
    hitFacts.rotation = some(normalRotation())   # machine pin-anchor facts present (landing venue always supplies them)
    hitFacts.trustSurfaceHits = @[TrustSurfaceHit(path: ".github/workflows/ci.yml",
                                                  renamedFrom: "")]
    let hit = hitFacts
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck],
      admission: some(hit))
    let outcome = MergeAdmissible(rec, "b")
    check outcome.result == mergeAborted
    check outcome.reasonCode == "TRUST_SURFACE_MODIFIED"

  test "rename FROM a trust-surface path → DENY (rename detection)":
    var renamedFacts = factsWith("h", goValidations)
    renamedFacts.rotation = some(normalRotation())   # same: ④ holds → the exit-0 manual route
    renamedFacts.trustSurfaceHits = @[TrustSurfaceHit(path: "moved/elsewhere.yml",
                                                      renamedFrom: ".github/workflows/ci.yml")]
    let renamed = renamedFacts
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck],
      admission: some(renamed))
    let outcome = MergeAdmissible(rec, "b")
    check outcome.result == mergeAborted
    check outcome.reasonCode == "TRUST_SURFACE_MODIFIED"
    check outcome.reason.contains("renamed")

  test "incomplete PR-files listing (pagination not clean / cap reached) → DENY":
    var incFacts = factsWith("h", goValidations)
    incFacts.listingComplete = false
    incFacts.prFileCount = 3000
    let incomplete = incFacts
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck],
      admission: some(incomplete))
    let outcome = MergeAdmissible(rec, "b")
    check outcome.result == mergeAborted
    check outcome.reasonCode == "TRUST_SURFACE_INCOMPLETE"

suite "Admission contract — change graph":
  test "invalid change graph → DENY (GRAPH_INVALID)":
    var badFacts = factsWith("h", goValidations)
    badFacts.changeGraph = ChangeGraphStatus(valid: false, nodeCount: 1)
    let badGraph = badFacts
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck],
      admission: some(badGraph))
    let outcome = MergeAdmissible(rec, "b")
    check outcome.result == mergeAborted
    check outcome.reasonCode == "GRAPH_INVALID"

suite "Admission contract — snapshot idempotency":
  test "same snapshot evaluated twice → identical verdict and reason code":
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck],
      admission: some(factsWith("h", goValidations)))
    let o1 = MergeAdmissible(rec, "b")
    let o2 = MergeAdmissible(rec, "b")
    check o1.result == o2.result
    check o1.reasonCode == o2.reasonCode
    check o1.reason == o2.reason

  test "complete valid facts → GO":
    var f = factsWith("h", goValidations)
    f.rotation = some(normalRotation())
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck],
      admission: some(f))
    check MergeAdmissible(rec, "b").result == mergeGo

suite "Admission contract — glob matching":
  test "pathMatchesGlob directory pattern matches nested paths":
    check pathMatchesGlob(".github/actions/setup-axiom-toolchain/action.yml",
                          ".github/actions/setup-axiom-toolchain/**")
    check pathMatchesGlob(".github/actions/setup-axiom-toolchain", ".github/actions/setup-axiom-toolchain/**")
    check not pathMatchesGlob(".github/workflows/ci.yml", ".github/actions/setup-axiom-toolchain/**")
    check pathMatchesGlob(".github/workflows/ci.yml", ".github/workflows/ci.yml")

  test "trustSurfaceMatch detects rename source (tombstone path)":
    let hit = trustSurfaceMatch("new-location.yml",
                                ".github/workflows/readiness_start.yml",
                                TrustSurfaceTombstones)
    check hit.isSome
    check hit.get.renamedFrom == ".github/workflows/readiness_start.yml"
    let clean = trustSurfaceMatch("src/main.nim", "", TrustSurfaceTombstones)
    check clean.isNone

  test "trustSurface covers the Rust-subject TCB register (policy SSOT v1.14.0)":
    let root = currentSourcePath().parentDir().parentDir().parentDir()
    let loaded = loadTrustSurface(root / "config" / "policy" / "merge_admission.json")
    check loaded.isOk
    check "src/core/trusted/trust_boundary.nim" in loaded.get
    check "src/cli/merge_cli.nim" in loaded.get
    check trustSurfaceMatch("src/core/trusted/trust_boundary.nim", "",
                            loaded.get).isSome

  # U1 observation suite removed with the required-workflow verdict pass
  # (AXIOM_ADMISSION_OBSERVATION machinery deleted — P12 delegation).
  # (AXIOM_ADMISSION_OBSERVATION machinery deleted — P12 delegation).

# ---------------------------------------------------------------------------
# Trust surface — policy SSOT single-source (B-anchored)
# ---------------------------------------------------------------------------
## The runtime classification consumes loadTrustSurface's policy load, which
## resolves config/policy/merge_admission.json against the workspace cwd —
## the B checkout in the MG verdict job ("Checkout executor tree = B").
## These tests simulate two workspaces (two temp CWDs) and pin the anchor
## property: the consumed set is exactly the evaluating CWD's file, so a PR
## editing the policy cannot re-classify itself. Motivation: the removed
## compiled surface had drifted from the policy — 2026-10-14 06:47
## arbitrary-deny incident (MG run 38524327637).

func policyJsonWith(trustSurface: seq[string]): string {.raises: [].} =
  ## Minimal merge_admission.json fixture — only the key loadTrustSurface
  ## consumes; the SSOT's other keys are irrelevant to this evaluation.
  $(%*{"schemaVersion": 1, "trustSurface": trustSurface})

proc tsTempDir(prefix: string): string {.raises: [CatchableError].} =
  ## Unique temp workspace directory — stands in for a workspace cwd. The
  ## pinned toolchain's std/os has no createTempDir, so uniqueness comes from
  ## the prefix + test-process id.
  let dir = getTempDir() & prefix & $getCurrentProcessId()
  createDir(dir)
  dir

suite "trustSurface — policy SSOT single-source (B-anchored)":
  test "consumed set == the evaluating CWD's policy file (B anchor wins; self-exemption impossible)":
    let cwdAtStart = getCurrentDir()
    let dirA = tsTempDir("ax_ts_cwd_a_")
    let dirB = tsTempDir("ax_ts_cwd_b_")
    defer:
      setCurrentDir(cwdAtStart)
      removeDir(dirA)
      removeDir(dirB)
    # Workspace A: the PR's own edited policy — merge_cli.nim NOT protected.
    # (Non-empty: an EMPTY surface is itself a fail-closed loader error, and
    # a real edited policy would still protect its other paths.)
    createDir(dirA / "config" / "policy")
    writeFile(dirA / "config" / "policy" / "merge_admission.json",
      policyJsonWith(@[".github/workflows/admission-check.yml"]))
    # Workspace B: the landed base policy — merge_cli.nim IS protected.
    createDir(dirB / "config" / "policy")
    writeFile(dirB / "config" / "policy" / "merge_admission.json",
      policyJsonWith(@["src/cli/merge_cli.nim"]))

    # Evaluated in B (the MG verdict-job anchor): the PR's candidate copy of
    # the policy (A's file) is NOT consulted — merge_cli.nim stays protected.
    setCurrentDir(dirB)
    let surfaceB = loadTrustSurface(TrustSurfacePolicyPath)
    check surfaceB.isOk
    check trustSurfaceMatch("src/cli/merge_cli.nim", "", surfaceB.get).isSome
    # The same load anchored in A consumes A's file: NOT protected there —
    # the consumed set is exactly the evaluating CWD's file.
    setCurrentDir(dirA)
    let surfaceA = loadTrustSurface(TrustSurfacePolicyPath)
    check surfaceA.isOk
    check trustSurfaceMatch("src/cli/merge_cli.nim", "", surfaceA.get).isNone
    check "src/cli/merge_cli.nim" in surfaceB.get
    check "src/cli/merge_cli.nim" notin surfaceA.get

  test "tombstone-only path still matches (protection retention)":
    let dirC = tsTempDir("ax_ts_tomb_")
    defer: removeDir(dirC)
    createDir(dirC / "config" / "policy")
    # The surviving policy surface does NOT list the deleted workflow paths.
    writeFile(dirC / "config" / "policy" / "merge_admission.json",
      policyJsonWith(@[".github/workflows/admission-check.yml"]))
    let surface = loadTrustSurface(dirC / "config" / "policy" /
                                   "merge_admission.json")
    check surface.isOk
    check trustSurfaceMatch(".github/workflows/readiness_start.yml", "",
                            surface.get).isSome
    check trustSurfaceMatch("new-name.yml", ".github/workflows/auto_merge.yml",
                            surface.get).isSome
    check trustSurfaceMatch(
      ".github/actions/canonical-bootstrap/x/action.yml", "",
      surface.get).isSome
    check trustSurfaceMatch(".github/workflows/admission-check.yml", "",
                            surface.get).isSome
    check trustSurfaceMatch("docs/evidence/anything.md", "",
                            surface.get).isNone

  test "fail-closed: missing or corrupt policy is an error, never an empty set":
    let missing = loadTrustSurface(getTempDir() / "ax_ts_no_such_policy_dir" /
                                   "merge_admission.json")
    check missing.isErr
    check "fail-closed" in missing.error
    check "not found in workspace cwd" in missing.error

    let dirD = tsTempDir("ax_ts_corrupt_")
    defer: removeDir(dirD)
    createDir(dirD / "config" / "policy")
    let policyPath = dirD / "config" / "policy" / "merge_admission.json"

    writeFile(policyPath, "{ not json at all")
    let corrupt = loadTrustSurface(policyPath)
    check corrupt.isErr
    check "fail-closed" in corrupt.error

    writeFile(policyPath, """{"schemaVersion": 1, "version": "999.0.0"}""")
    let noKey = loadTrustSurface(policyPath)
    check noKey.isErr
    check "no trustSurface array" in noKey.error

    writeFile(policyPath, """{"trustSurface": "not-an-array"}""")
    check loadTrustSurface(policyPath).isErr

    writeFile(policyPath, """{"trustSurface": []}""")
    let empty = loadTrustSurface(policyPath)
    check empty.isErr
    check "empty" in empty.error

# ---------------------------------------------------------------------------
# Rotation/closure adjudication (ADR-0025 §7/§13, plan Phase 4) — pure core
# ---------------------------------------------------------------------------
## Fixtures use deriver-format lines (`<mode> <type> <sha>\t<path>`, byte
## equality — the same wire format the gate's closure job produces and the
## pin constructor emits).

func lineSet(lines: varargs[string]): HashSet[string] {.raises: [].} =
  result = initHashSet[string]()
  for ln in lines:
    result.incl(ln)

suite "adjudicateRotation — candidate-delta unchanged → NORMAL":
  test "derived(M) == derived(B) with anchors exact → NORMAL (subject changes fine)":
    # A Tier-S subject change (docs/spec) with a closure-unchanged candidate
    # tree is ordinary NORMAL — a closure change BY THE CANDIDATE DELTA is
    # exactly what rotation authorizes (Amendment F classification).
    let h = lineSet("100644 blob a1\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim")
    let b = lineSet("100644 blob a1\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim")
    let pinB = some(lineSet("100644 blob a1\tci/checker.mk",
                            "100644 blob b2\ttools/ci/derive_checker_closure.nim"))
    let adj = adjudicateRotation(h, b, b, pinB, some(h),
      @["docs/spec/productization_contract.md"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange   # the PR's own delta changes no member
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check not adj.check.genesis
    check adj.check.delegatedToPlatform
    check adj.reasonCode.len == 0

suite "adjudicateRotation — candidate delta changes closure + conditions OK → ROTATION":
  test "candidate tree changes a member (derivedM != derivedB); allowlist + anchors OK → ROTATION":
    let b = lineSet("100644 blob a1\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim")
    # ci/checker.mk content changed BY THE PR → tree(M) carries the new sha in
    # derived(M) (Tier C content rotation — path already a closure member).
    let h = lineSet("100644 blob a2\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim")
    let pinB = some(b)
    let pinH = some(h)
    let adj = adjudicateRotation(h, b, h, pinB, pinH,
      @["ci/checker.mk", "docs/adr/0025-gateway-landing-authority.md"])
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.subjectDeltaZero
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check not adj.check.genesis
    check adj.check.delegatedToPlatform
    check adj.reasonCode.len == 0

suite "adjudicateRotation — allowlist violation (①/② → NOT-ADMIT)":
  test "candidate delta changes closure + changed outside closure∪ADR∪pin → NONE (ROT_ALLOWLIST)":
    let b = lineSet("100644 blob a1\tci/checker.mk")
    let h = lineSet("100644 blob a2\tci/checker.mk")
    let pinB = some(b)
    let adj = adjudicateRotation(h, b, h, pinB, some(h),
      @["src/regular_subject_change.nim"])
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_ALLOWLIST"
    check not adj.check.allowlistOk
    check not adj.check.subjectDeltaZero
    check adj.check.newAnchorOk  # ④ is an every-path fact — computed, not the deny (Pass 2.75 owns ④)
    check adj.reason.contains("allowlist")

suite "adjudicateRotation — Amendment A5 companion paths (rust lane landing)":
  test "the rust lane landing's candidate delta (16 paths) → ROTATION (allowlist OK)":
    # prereg rotation_allowlist_a5_prereg_2026-10-14 / ADR-0025 Amendment A5:
    # the landing's candidate delta changes closure member src/cli/merge_cli.nim
    # (the RotationAllowlistExtra SSOT itself) and companions the rust
    # certified-subset surface (rust_lane_cli, charon_runner, the probe
    # fixtures, the gateway/unit tests, the two spec docs, the evidence prereg
    # and verification_scope.lock) — every changed path inside
    # closure ∪ Extra ∪ pin after A5, so the rotation qualifies instead of
    # deadlocking on ① ROT_ALLOWLIST.
    let b = lineSet("100644 blob c1\tsrc/cli/merge_cli.nim",
                    "100644 blob a1\tci/checker.mk")
    let h = lineSet("100644 blob c2\tsrc/cli/merge_cli.nim",
                    "100644 blob a1\tci/checker.mk")
    let pinB = some(b)
    let pinH = some(h)
    let adj = adjudicateRotation(h, b, h, pinB, pinH,
      @["data/verification_scope.lock",
        "docs/evidence/rotation_allowlist_a5_prereg_2026-10-14.md",
        "docs/spec/rust_certified_subset.md",
        "docs/spec/rust_toolchain_quirks.md",
        "src/cli/rust_lane_cli.nim",
        "src/verification/charon_runner.nim",
        "tests/fixtures/rust/axiom_rust_probe/Cargo.lock",
        "tests/fixtures/rust/axiom_rust_probe/Cargo.toml",
        "tests/fixtures/rust/axiom_rust_probe/README.md",
        "tests/fixtures/rust/axiom_rust_probe/axiom.specs.json",
        "tests/fixtures/rust/axiom_rust_probe/axiom_rust_probe.llbc",
        "tests/fixtures/rust/axiom_rust_probe/src/lib.rs",
        "tests/gateway/rust_lane_cli_acceptance_test.nim",
        "tests/gateway/rust_subject_provenance_issuance_test.nim",
        "tests/gateway/rust_subject_three_cases_test.nim",
        "tests/unit/test_charon_runner.nim"])
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.subjectDeltaZero
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check not adj.check.genesis
    check adj.check.delegatedToPlatform
    check adj.reasonCode.len == 0

  test "un-enumerated rust fixture path still fails closed (ROT_ALLOWLIST — no glob widening)":
    # A5 enumerates exactly the 16 rust-lane paths; any other rust fixture
    # companion keeps the rotation deadlocked (A2 (i) fail-closed preserved).
    let b = lineSet("100644 blob c1\tsrc/cli/merge_cli.nim")
    let h = lineSet("100644 blob c2\tsrc/cli/merge_cli.nim")
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["src/cli/rust_lane_cli.nim",
        "tests/fixtures/rust/other_probe/src/lib.rs"])
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_ALLOWLIST"
    check not adj.check.allowlistOk
    check not adj.check.subjectDeltaZero

suite "adjudicateRotation — Amendment A9 rotation companion (ax help SSOT)":
  test "PR #326's candidate delta (4 paths) → ROTATION (allowlist OK)":
    # Measured, not assumed: the merge_group verdict at 2026-11-23T03:02:16Z
    # blocked exactly this delta with ROT_ALLOWLIST on
    # tests/cli/test_ax_help.nim -- the other three paths (Makefile,
    # config/trusted_checker_closure.json, src/cli/action_plan_cli.nim) were
    # already allowed. A9 registers that ONE companion and nothing else.
    let b = lineSet("100644 blob a1	src/cli/action_plan_cli.nim")
    let h = lineSet("100644 blob a2	src/cli/action_plan_cli.nim")
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["Makefile",
        "config/trusted_checker_closure.json",
        "src/cli/action_plan_cli.nim",
        "tests/cli/test_ax_help.nim"])
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.subjectDeltaZero
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A9 admits one enumerated path — an unregistered test stays ROT_ALLOWLIST":
    # A9's authorization delta is bounded by enumeration, never by a glob:
    # a sibling test file does not ride the registration.
    let b = lineSet("100644 blob a1	src/cli/action_plan_cli.nim")
    let h = lineSet("100644 blob a2	src/cli/action_plan_cli.nim")
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["src/cli/action_plan_cli.nim",
        "tests/cli/test_ax_help_extra.nim"])
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_ALLOWLIST"
    check not adj.check.allowlistOk

  test "A9 is inert outside ROTATION — a NORMAL delta gains no approval":
    # (1) is evaluated only on the ROTATION path (A2 (ii)): a candidate delta
    # that does not change the closure is classified NORMAL and the
    # registration is never consulted as an approval.
    let b = lineSet("100644 blob a1	src/cli/action_plan_cli.nim")
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["tests/cli/test_ax_help.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A9 leaves ④ untouched — a stale pin@H is still annotated ROT_NEW_PIN":
    # A9 moves (1) only. ④ is a classification-independent FACT on every path
    # and never denies in this function (ladder step 3); its single policy deny
    # site is Pass 2.75 in MergeAdmissible. So the proof here is the annotation:
    # the same 4-path delta with pin@H still anchored at B stays ROTATION with ④
    # recorded false — and ④ is then the only difference from a clean verdict.
    let b = lineSet("100644 blob a1	src/cli/action_plan_cli.nim")
    let h = lineSet("100644 blob a2	src/cli/action_plan_cli.nim")
    let delta = @["Makefile",
                  "config/trusted_checker_closure.json",
                  "src/cli/action_plan_cli.nim",
                  "tests/cli/test_ax_help.nim"]
    let stale = adjudicateRotation(h, b, h, some(b), some(b), delta)
    check stale.check.closureChange
    check stale.check.allowlistOk         # A9 does not suppress ① ...
    check not stale.check.newAnchorOk     # ... and does not authorize ④
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation — Amendment A10 rotation companion (axiom probe fail-closed)":
  test "PR #388's measured candidate delta (5 paths) → ROTATION (allowlist OK)":
    # Measured, not assumed: the merge_group verdict at 2026-11-23T06:37Z
    # blocked exactly this delta with ROT_ALLOWLIST on
    # tests/unit/test_axiom_probe_unknown_not_empty.nim -- the other four
    # paths (Makefile, config/trusted_checker_closure.json,
    # src/generated/type_registry_metadata.json and the closure member
    # src/verification/obligation/canonical_verification.nim) were already
    # allowed. A10 registers that ONE companion and nothing else.
    let b = lineSet("100644 blob p1\tsrc/verification/obligation/canonical_verification.nim")
    let h = lineSet("100644 blob p2\tsrc/verification/obligation/canonical_verification.nim")
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["Makefile",
        "config/trusted_checker_closure.json",
        "src/generated/type_registry_metadata.json",
        "src/verification/obligation/canonical_verification.nim",
        "tests/unit/test_axiom_probe_unknown_not_empty.nim"])
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.subjectDeltaZero
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A10 admits one enumerated path -- an unregistered sibling in the same directory stays ROT_ALLOWLIST":
    # A10's authorization delta is bounded by enumeration, never by a glob:
    # another file in tests/unit/ does not ride the registration.
    let b = lineSet("100644 blob p1\tsrc/verification/obligation/canonical_verification.nim")
    let h = lineSet("100644 blob p2\tsrc/verification/obligation/canonical_verification.nim")
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["src/verification/obligation/canonical_verification.nim",
        "tests/unit/test_axiom_probe_other.nim"])
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_ALLOWLIST"
    check not adj.check.allowlistOk

  test "A10 is exact-match, not a prefix -- the _extra sibling is still denied":
    # The registered string is compared whole (extra == path). A path that
    # merely STARTS with it is a different path and stays denied.
    let b = lineSet("100644 blob p1\tsrc/verification/obligation/canonical_verification.nim")
    let h = lineSet("100644 blob p2\tsrc/verification/obligation/canonical_verification.nim")
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["src/verification/obligation/canonical_verification.nim",
        "tests/unit/test_axiom_probe_unknown_not_empty_extra.nim"])
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_ALLOWLIST"
    check not adj.check.allowlistOk

  test "A10 is inert outside ROTATION -- a NORMAL delta gains no approval":
    # (1) is evaluated only on the ROTATION path (A2 (ii)): a candidate delta
    # that does not change the closure is classified NORMAL and the
    # registration is never consulted as an approval.
    let b = lineSet("100644 blob p1\tsrc/verification/obligation/canonical_verification.nim")
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["tests/unit/test_axiom_probe_unknown_not_empty.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A10 leaves ④ untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    # A10 moves (1) only. The same 4-path delta with pin@H still anchored at B
    # stays ROTATION with ④ recorded false -- ④ is then the only difference
    # from a clean verdict.
    let b = lineSet("100644 blob p1\tsrc/verification/obligation/canonical_verification.nim")
    let h = lineSet("100644 blob p2\tsrc/verification/obligation/canonical_verification.nim")
    let delta = @["Makefile",
                  "config/trusted_checker_closure.json",
                  "src/verification/obligation/canonical_verification.nim",
                  "tests/unit/test_axiom_probe_unknown_not_empty.nim"]
    let stale = adjudicateRotation(h, b, h, some(b), some(b), delta)
    check stale.check.closureChange
    check stale.check.allowlistOk         # A10 does not suppress (1) ...
    check not stale.check.newAnchorOk     # ... and does not authorize (4)
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation — Amendment A11 rotation companion (cert semantic binding)":
  # The measured delta of PR #493 (DEBT#572): a fresh Lean kernel observation
  # is bound to the recorded certificate claim, so a witness claiming
  # inc3_correct over a source stating only decoy_true can no longer verify.
  # The 14 measured paths less the reverted axiom.nimble = 13.
  #
  # pin@B carries the two closure members this rotation actually changes --
  # src/verification/kernel_reexecution.nim and src/cli/cert_cli.nim (both are
  # keys of config/trusted_checker_closure.json). The other eleven paths are
  # non-members riding the A2 companion clause: that is exactly the shape A11
  # authorizes, and building the fixture any other way would prove nothing
  # about the registration.
  func a11Pin(): HashSet[string] {.raises: [].} =
    lineSet("100644 blob a11b1\tsrc/verification/kernel_reexecution.nim",
            "100644 blob a11b2\tsrc/cli/cert_cli.nim")
  func a11PinH(): HashSet[string] {.raises: [].} =
    lineSet("100644 blob a11h1\tsrc/verification/kernel_reexecution.nim",
            "100644 blob a11h2\tsrc/cli/cert_cli.nim")

  let a11Delta = @[
    "tests/verification/test_kernel_reexecution.nim",
    "src/verification/evidence_bundle/bundle_verify.nim",
    "src/verification/evidence_bundle/lean_replay.nim",
    "docs/spec/cert_lifecycle_contracts.md",
    "config/trusted_checker_closure.json",
    "src/verification/kernel_reexecution.nim",
    "src/cli/cert_cli.nim",
    "data/architecture_debt.json",
    "src/generated/type_registry_metadata.json"]

  test "PR #493's measured candidate delta (13 paths) → ROTATION (allowlist OK)":
    # Measured, not assumed: the merge_group verdict at 2026-11-25T11:49Z
    # blocked this delta with ROT_ALLOWLIST on 8 of 15 paths. Five of those
    # eight were already allowed (config/trusted_checker_closure.json,
    # src/verification/kernel_reexecution.nim, src/cli/cert_cli.nim,
    # data/architecture_debt.json, src/generated/type_registry_metadata.json);
    # axiom.nimble is reverted.
    # A11 registers the remaining seven and nothing else.
    let b = a11Pin()
    let h = a11PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a11Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.subjectDeltaZero
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A11 admits enumerated paths only -- an unregistered sibling in the same directory stays ROT_ALLOWLIST":
    # Clause (a) registers two files in src/verification/evidence_bundle/.
    # A third file in that directory does NOT ride the registration: the
    # expansion of A2 (i) is bounded by enumeration, never by a directory.
    let b = a11Pin()
    let h = a11PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["tests/verification/test_kernel_reexecution.nim",
        "src/verification/evidence_bundle/other.nim"])
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_ALLOWLIST"
    check not adj.check.allowlistOk

  test "A11 is exact-match, not a prefix -- the _extra sibling is still denied":
    let b = a11Pin()
    let h = a11PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["tests/verification/test_kernel_reexecution.nim",
        "tests/verification/test_kernel_reexecution_extra.nim"])
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_ALLOWLIST"
    check not adj.check.allowlistOk

  test "A11 does not register an unenumerated version-side path -- reverting it is load-bearing":
    # The eighth measured path was unrelated scope contamination, not a
    # companion of this rotation. Registering it would have widened the
    # allowlist for a file this rotation has no business changing.
    #
    # A13 later registered `axiom.nimble` for the v0.6.8 release identity, so
    # `axiom.nimble` is no longer a valid negative control here. The A11 intent
    # (an unregistered, non-companion path denies) is preserved with a path no
    # amendment enumerates.
    let b = a11Pin()
    let h = a11PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["tests/verification/test_kernel_reexecution.nim", "config/version_override.toml"])
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_ALLOWLIST"
    check not adj.check.allowlistOk

  test "A11 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a11Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["src/verification/evidence_bundle/lean_replay.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A11 leaves ④ untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a11Pin()
    let h = a11PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a11Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk         # A11 does not suppress (1) ...
    check not stale.check.newAnchorOk     # ... and does not authorize (4)
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a11Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation — Amendment A12 rotation companion (cert claim resolution)":
  # The measured delta of PR #497, taken from the merge_group verdict artifact
  # (run 45671222200): 10 changed paths, 9 already allowed, exactly one --
  # tests/cli/test_evidence_bundle_v2.nim -- outside, so the merge aborted with
  # ROT_ALLOWLIST while oldAnchorOk and newAnchorOk were both true. A12
  # registers that one path and nothing else.
  #
  # A11 bound the claim on the flat `theoremName` shape. The vault holds
  # KAA-shaped certificates, whose claim lives at
  # canonicalKaa.receiptTheoremIdentity: on those documents the A11 guard
  # `recordedTheorem.len > 0` was false, so the comparison A11 introduced never
  # executed. The claim is now resolved from the canonical KAA receipt and bound
  # through one predicate both kernel legs consume, and the resolver lives in
  # the already-pinned kernel_reexecution module -- closure membership did not
  # change, the pin update was value-only.
  #
  # pin@B carries the closure members this delta touches (kernel_reexecution,
  # cert_cli, merge_cli itself). The rest ride A2 companion clauses, which is
  # the shape A12 authorizes.
  func a12Pin(): HashSet[string] {.raises: [].} =
    lineSet("100644 blob a12b1\tsrc/verification/kernel_reexecution.nim",
            "100644 blob a12b2\tsrc/cli/cert_cli.nim",
            "100644 blob a12b3\tsrc/cli/merge_cli.nim")
  func a12PinH(): HashSet[string] {.raises: [].} =
    lineSet("100644 blob a12h1\tsrc/verification/kernel_reexecution.nim",
            "100644 blob a12h2\tsrc/cli/cert_cli.nim",
            "100644 blob a12h3\tsrc/cli/merge_cli.nim")

  let a12Delta = @[
    "config/trusted_checker_closure.json",
    "data/architecture_debt.json",
    "docs/spec/cert_lifecycle_contracts.md",
    "src/cli/cert_cli.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/evidence_bundle/bundle_verify.nim",
    "src/verification/kernel_reexecution.nim",
    "tests/cli/test_evidence_bundle_v2.nim"]

  test "PR #497's measured candidate delta (10 paths) → ROTATION (allowlist OK)":
    let b = a12Pin()
    let h = a12PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a12Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.subjectDeltaZero
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A12 admits the enumerated path only -- an unregistered sibling under tests/cli/ stays ROT_ALLOWLIST":
    # A12 (i) is bounded by enumeration. tests/cli/ is not a registered
    # directory: a second test in it does not ride the registration, even
    # though it sits next to the registered file.
    let b = a12Pin()
    let h = a12PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["src/verification/kernel_reexecution.nim",
        "tests/cli/test_evidence_bundle_other.nim"])
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_ALLOWLIST"
    check not adj.check.allowlistOk

  test "A12 is exact-match, not a prefix -- the _extra sibling is still denied":
    let b = a12Pin()
    let h = a12PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["src/verification/kernel_reexecution.nim",
        "tests/cli/test_evidence_bundle_v2_extra.nim"])
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_ALLOWLIST"
    check not adj.check.allowlistOk

  test "A12 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a12Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["tests/cli/test_evidence_bundle_v2.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A12 leaves ④ untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a12Pin()
    let h = a12PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a12Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk         # A12 does not suppress (1) ...
    check not stale.check.newAnchorOk     # ... and does not authorize (4)
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a12Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation — Amendment A13 rotation companion (verification-artifact slice)":
  # The measured delta of PR #671, taken from the merge_group verdict (run
  # 47006008089): 26 changed paths, 16 already allowed and exactly ten outside
  # -- the version surface (axiom.nimble, lakefile.toml), the release bundle
  # tool plus its workflow, the slice contract pair under experiments/, and the
  # four unit-contract tests. A13 registers those ten and nothing else.
  #
  # Rotation subject: the #667-#670 verification-artifact slice. Its closure
  # members (repo_root.nim, ledger_side_ref.nim, the src/cli/ seed/check paths)
  # are already satisfied by A2 companions / pin@B; the ten here are the release
  # identity, the bundle tool workflow, the slice contract, and the unit
  # contracts. oldAnchorOk and newAnchorOk were both true in that verdict.
  func a13Pin(): HashSet[string] {.raises: [].} =
    lineSet("100644 blob a13b1\tsrc/core/utils/repo_root.nim",
            "100644 blob a13b2\tsrc/verification/ledger_side_ref.nim",
            "100644 blob a13b3\tsrc/cli/merge_cli.nim")
  func a13PinH(): HashSet[string] {.raises: [].} =
    lineSet("100644 blob a13h1\tsrc/core/utils/repo_root.nim",
            "100644 blob a13h2\tsrc/verification/ledger_side_ref.nim",
            "100644 blob a13h3\tsrc/cli/merge_cli.nim")

  let a13Delta = @[
    ".github/workflows/release-ship.yml",
    "axiom.nimble",
    "config/trusted_checker_closure.json",
    "experiments/serde-json-escape-slice-2026-11/ACCEPTANCE.md",
    "experiments/serde-json-escape-slice-2026-11/inputs/verification_scope.lock",
    "lakefile.toml",
    "src/cli/merge_cli.nim",
    "src/core/utils/repo_root.nim",
    "src/verification/ledger_side_ref.nim",
    "tests/unit/test_bundle_tool_scope_lock.nim",
    "tests/unit/test_scope_lock_resolution.nim",
    "tests/unit/test_scope_lock_signature_binding.nim",
    "tests/verification/test_local_git_ledger_transport.nim",
    "tools/release/bundle_tool.nim"]

  test "PR #671's measured candidate delta (registered subset) → ROTATION (allowlist OK)":
    let b = a13Pin()
    let h = a13PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a13Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A13 admits the enumerated paths only -- unregistered siblings under the same directories stay ROT_ALLOWLIST":
    let b = a13Pin()
    let h = a13PinH()
    for sibling in @[
      "tests/unit/test_scope_lock_other.nim",
      "experiments/serde-json-escape-slice-2026-11/OTHER.md",
      ".github/workflows/other.yml"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/core/utils/repo_root.nim", sibling])
      check adj.qualification == rqNone
      check adj.reasonCode == "ROT_ALLOWLIST"
      check not adj.check.allowlistOk

  test "A13 is exact-match, not a prefix -- the _extra sibling is still denied":
    let b = a13Pin()
    let h = a13PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["src/core/utils/repo_root.nim",
        "tests/unit/test_bundle_tool_scope_lock_extra.nim"])
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_ALLOWLIST"
    check not adj.check.allowlistOk

  test "A13 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a13Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["tests/unit/test_bundle_tool_scope_lock.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A13 leaves ④ untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a13Pin()
    let h = a13PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a13Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk
    check not stale.check.newAnchorOk
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a13Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation -- Amendment A14 rotation companion (verified-count projection)":
  # The measured delta of PR #993: the verified-count projection rotation's
  # closure members (wf_state_vacuity.nim, state_manager.nim,
  # state_persistence.nim), the regenerated closure pin and type registry, plus
  # two non-member companions -- the contract doc and its canonical-count test.
  # A14 registers those two and nothing else.
  func a14Pin(): HashSet[string] {.raises: [].} =
    lineSet("100644 blob a14b1\tsrc/cli/wf_state_vacuity.nim",
            "100644 blob a14b2\tsrc/verification/state_manager.nim",
            "100644 blob a14b3\tsrc/verification/state_persistence.nim")
  func a14PinH(): HashSet[string] {.raises: [].} =
    lineSet("100644 blob a14h1\tsrc/cli/wf_state_vacuity.nim",
            "100644 blob a14h2\tsrc/verification/state_manager.nim",
            "100644 blob a14h3\tsrc/verification/state_persistence.nim")

  let a14Delta = @[
    "config/trusted_checker_closure.json",
    "docs/spec/verified_count_projection.md",
    "src/cli/wf_state_vacuity.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/state_manager.nim",
    "src/verification/state_persistence.nim",
    "tests/verification/test_verified_count_canonical.nim"]

  test "PR #993's measured candidate delta (registered subset) -> ROTATION (allowlist OK)":
    let b = a14Pin()
    let h = a14PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a14Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A14 admits the enumerated paths only -- unregistered siblings stay ROT_ALLOWLIST":
    let b = a14Pin()
    let h = a14PinH()
    for sibling in @[
      "docs/spec/verified_count_projection_extra.md",
      "tests/verification/test_verified_count_other.nim"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/verification/state_manager.nim", sibling])
      check adj.qualification == rqNone
      check adj.reasonCode == "ROT_ALLOWLIST"
      check not adj.check.allowlistOk

  test "A14 is exact-match, not a prefix -- the _extra sibling is still denied":
    let b = a14Pin()
    let h = a14PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["src/verification/state_manager.nim",
        "tests/verification/test_verified_count_canonical_extra.nim"])
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_ALLOWLIST"
    check not adj.check.allowlistOk

  test "A14 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a14Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["tests/verification/test_verified_count_canonical.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A14 leaves (4) untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a14Pin()
    let h = a14PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a14Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk
    check not stale.check.newAnchorOk
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a14Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation -- Amendment A15 rotation companion (Stage 2B enum-tag admission)":
  # The measured delta of PR #1036: the Stage 2B closure member
  # src/verification/llbc_to_canonical.nim, the Lean extractor parity fix,
  # the default is_f64 certificate and C3 evidence, the synthetic enum-tag
  # fixture and its unit contract. A15 registers the 18 outside paths and
  # nothing else; the other six measured paths were already allowed.
  func a15Pin(): HashSet[string] {.raises: [].} =
    lineSet("100644 blob a15b1\tsrc/verification/llbc_to_canonical.nim")
  func a15PinH(): HashSet[string] {.raises: [].} =
    lineSet("100644 blob a15h1\tsrc/verification/llbc_to_canonical.nim")

  let a15Delta = @[
    "config/trusted_checker_closure.json",
    "docs/spec/rust_certified_subset.md",
    "experiments/serde-json-contradiction-2026-12/CLASSIFICATION.md",
    "experiments/serde-json-contradiction-2026-12/locks/verification_scope.is_f64.arbitrary_precision.lock",
    "experiments/serde-json-contradiction-2026-12/locks/verification_scope.is_f64.default.lock",
    "experiments/serde-json-contradiction-2026-12/runs/arbitrary-precision-2026-12-05.txt",
    "experiments/serde-json-stage2b-2026-12/.gitignore",
    "experiments/serde-json-stage2b-2026-12/axiom.specs.json",
    "experiments/serde-json-stage2b-2026-12/inputs/verification_scope.isf64.lock",
    "experiments/serde-json-stage2b-2026-12/runs/default/cert_is_f64.json",
    "experiments/serde-json-stage2b-2026-12/runs/default/exit_code.txt",
    "experiments/serde-json-stage2b-2026-12/runs/default/run.txt",
    "experiments/serde-json-stage2b-2026-12/runs/default/skreport-identity.json",
    "experiments/serde-json-stage2b-2026-12/runs/default/stderr.txt",
    "experiments/serde-json-stage2b-2026-12/runs/default/stdout.txt",
    "proofs/IR/RustReferenceExtractor.lean",
    "src/generated/type_registry_metadata.json",
    "src/verification/llbc_to_canonical.nim",
    "tests/fixtures/rust/axiom_impl_probe/README.md",
    "tests/fixtures/rust/synth_enum_tag.README.md",
    "tests/fixtures/rust/synth_enum_tag.synthetic.json",
    "tests/gateway/rust_lane_cli_acceptance_test.nim",
    "tests/unit/test_llbc_to_canonical.nim",
    "tests/unit/test_rust_guard_attempt.nim"]

  test "PR #1036's measured candidate delta (24 paths) -> ROTATION (allowlist OK)":
    let b = a15Pin()
    let h = a15PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a15Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A15 admits the enumerated paths only -- unregistered siblings stay ROT_ALLOWLIST":
    let b = a15Pin()
    let h = a15PinH()
    for sibling in @[
      "experiments/serde-json-stage2b-2026-12/runs/default/other.txt",
      "proofs/IR/Other.lean",
      "tests/fixtures/rust/synth_enum_tag_extra.synthetic.json",
      "tests/unit/test_llbc_to_canonical_extra.nim"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/verification/llbc_to_canonical.nim", sibling])
      check adj.qualification == rqNone
      check adj.reasonCode == "ROT_ALLOWLIST"
      check not adj.check.allowlistOk

  test "A15 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a15Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["tests/unit/test_llbc_to_canonical.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A15 leaves (4) untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a15Pin()
    let h = a15PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a15Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk
    check not stale.check.newAnchorOk
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a15Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation -- Amendment A16 rotation companion (canonical external replay claim)":
  # The measured PR #1040 delta: the three trusted claim-boundary members, the
  # closure pin, the generated type registry, Makefile, the binding contract,
  # the docs-only classification evidence, the two boundary/dispatch tests, the
  # three evidence tools, the admission amendment itself and its test. A16
  # registers the seven outside paths and nothing else; the other nine measured
  # paths are closure members or already allowlisted.
  func a16Pin(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a16b1\tsrc/cli/merge_cli.nim",
      "100644 blob a16b2\tsrc/core/trusted/assurance_profile.nim",
      "100644 blob a16b3\tsrc/core/trusted/claim_authority.nim",
      "100644 blob a16b4\tsrc/core/trusted/evidence_calculus.nim")
  func a16PinH(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a16h1\tsrc/cli/merge_cli.nim",
      "100644 blob a16h2\tsrc/core/trusted/assurance_profile.nim",
      "100644 blob a16h3\tsrc/core/trusted/claim_authority.nim",
      "100644 blob a16h4\tsrc/core/trusted/evidence_calculus.nim")

  let a16Delta = @[
    "Makefile",
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/evidence/serde_json_isf64_docs_only_classification_2026-12-05.md",
    "docs/spec/external_replay_claim_contract.md",
    "src/cli/merge_cli.nim",
    "src/core/trusted/assurance_profile.nim",
    "src/core/trusted/claim_authority.nim",
    "src/core/trusted/evidence_calculus.nim",
    "src/generated/type_registry_metadata.json",
    "tests/cli/test_merge_cli.nim",
    "tests/unit/test_serde_isf64_replay_display.nim",
    "tests/verification/test_replay_claim_authority.nim",
    "tools/verification/serde_isf64_acceptance.nim",
    "tools/verification/serde_isf64_preflight.nim",
    "tools/verification/serde_isf64_replay_claim.nim"]

  test "PR #1040's post-amendment candidate delta (16 paths) -> ROTATION (allowlist OK)":
    let b = a16Pin()
    let h = a16PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a16Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A16 admits the enumerated paths only -- unregistered siblings stay ROT_ALLOWLIST":
    let b = a16Pin()
    let h = a16PinH()
    for sibling in @[
      "docs/spec/external_replay_claim_other.md",
      "docs/evidence/serde_json_isf64_other.md",
      "tests/unit/test_serde_isf64_replay_display_extra.nim",
      "tests/verification/test_replay_claim_other.nim",
      "tools/verification/serde_isf64_other.nim"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/cli/merge_cli.nim", sibling])
      check adj.qualification == rqNone
      check adj.reasonCode == "ROT_ALLOWLIST"
      check not adj.check.allowlistOk

  test "A16 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a16Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["tools/verification/serde_isf64_preflight.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A16 leaves (4) untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a16Pin()
    let h = a16PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a16Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk
    check not stale.check.newAnchorOk
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a16Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation -- Amendment A17 rotation companion (prove wiring)":
  # The candidate PR-B delta: the closure members that consume/persist the
  # canonical external replay claim (axiom_engine, upstream_report_cli,
  # merge_cli), the rotation pin, the generated type registry, the A2 companion
  # test, the already-allowed contract/ADR documents, and the two registered
  # test companions. A17 registers exactly the two test paths and nothing else.
  func a17Pin(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a17b1\tsrc/cli/axiom_engine.nim",
      "100644 blob a17b2\tsrc/cli/merge_cli.nim",
      "100644 blob a17b3\tsrc/cli/upstream_report_cli.nim")
  func a17PinH(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a17h1\tsrc/cli/axiom_engine.nim",
      "100644 blob a17h2\tsrc/cli/merge_cli.nim",
      "100644 blob a17h3\tsrc/cli/upstream_report_cli.nim")

  let a17Delta = @[
    "config/trusted_checker_closure.json",
    "data/nimtry_baseline.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/spec/external_replay_claim_contract.md",
    "src/cli/axiom_engine.nim",
    "src/cli/merge_cli.nim",
    "src/cli/upstream_report_cli.nim",
    "src/generated/type_registry_metadata.json",
    "tests/cli/test_merge_cli.nim",
    "tests/unit/test_serde_isf64_replay_state.nim",
    "tests/unit/test_upstream_report_cli.nim"]

  test "PR-B's post-amendment candidate delta (11 paths) -> ROTATION (allowlist OK)":
    let b = a17Pin()
    let h = a17PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a17Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A17 admits the enumerated test paths only -- unregistered siblings stay ROT_ALLOWLIST":
    let b = a17Pin()
    let h = a17PinH()
    for sibling in @[
      "tests/unit/test_serde_isf64_replay_state_extra.nim",
      "tests/unit/test_upstream_report_other.nim"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/cli/merge_cli.nim", sibling])
      check adj.qualification == rqNone
      check adj.reasonCode == "ROT_ALLOWLIST"
      check not adj.check.allowlistOk

  test "A17 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a17Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["tests/unit/test_serde_isf64_replay_state.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A17 leaves (4) untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a17Pin()
    let h = a17PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a17Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk
    check not stale.check.newAnchorOk
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a17Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation -- Amendment A18 rotation companion (CHC Spacer soft truth)":
  # PR #1145's candidate delta: the three batch_uap closure members that carry
  # the CHC soft-truth classification, the rotation pin, the nimtry baseline,
  # the generated type registry, and the real-runIrPipeline regression test.
  # A18 registers exactly the test path and nothing else.
  func a18Pin(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a18b1\tsrc/cli/merge_cli.nim",
      "100644 blob a18b2\tsrc/verification/batch_uap/ir_pipeline_runner.nim",
      "100644 blob a18b3\tsrc/verification/batch_uap/loop_driver.nim",
      "100644 blob a18b4\tsrc/verification/batch_uap/stages.nim")
  func a18PinH(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a18h1\tsrc/cli/merge_cli.nim",
      "100644 blob a18h2\tsrc/verification/batch_uap/ir_pipeline_runner.nim",
      "100644 blob a18h3\tsrc/verification/batch_uap/loop_driver.nim",
      "100644 blob a18h4\tsrc/verification/batch_uap/stages.nim")

  let a18Delta = @[
    "config/trusted_checker_closure.json",
    "data/nimtry_baseline.json",
    "src/generated/type_registry_metadata.json",
    "src/verification/batch_uap/ir_pipeline_runner.nim",
    "src/verification/batch_uap/loop_driver.nim",
    "src/verification/batch_uap/stages.nim",
    "tests/unit/test_chc_pipeline_preservation.nim"]

  test "PR #1145's post-amendment candidate delta (7 paths) -> ROTATION (allowlist OK)":
    let b = a18Pin()
    let h = a18PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a18Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A18's own amendment delta -> ROTATION (allowlist OK)":
    let b = a18Pin()
    let h = a18PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["config/trusted_checker_closure.json",
        "data/nimtry_baseline.json",
        "docs/adr/0025-gateway-landing-authority.md",
        "src/cli/merge_cli.nim",
        "src/generated/type_registry_metadata.json",
        "tests/cli/test_merge_cli.nim"])
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A18 admits the enumerated test path only -- unregistered siblings stay ROT_ALLOWLIST":
    let b = a18Pin()
    let h = a18PinH()
    for sibling in @[
      "tests/unit/test_chc_pipeline_preservation_extra.nim",
      "tests/unit/test_chc_pipeline_other.nim"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/verification/batch_uap/ir_pipeline_runner.nim", sibling])
      check adj.qualification == rqNone
      check adj.reasonCode == "ROT_ALLOWLIST"
      check not adj.check.allowlistOk

  test "A18 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a18Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["tests/unit/test_chc_pipeline_preservation.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A18 leaves (4) untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a18Pin()
    let h = a18PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a18Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk
    check not stale.check.newAnchorOk
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a18Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation -- Amendment A19 rotation companion (Phase 1a identity producers)":
  # PR #1180's measured merge_group delta: two identity/execution-context
  # closure members, the rotation pin, the A6 generated registry, and four
  # companions outside the closure. A19 registers the four companions plus
  # this amendment's prereg evidence and nothing else.
  func a19Pin(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a19b1\tsrc/cli/merge_cli.nim",
      "100644 blob a19b2\tsrc/verification/accounting/execution_context.nim",
      "100644 blob a19b3\tsrc/verification/obligation/identity.nim")
  func a19PinH(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a19h1\tsrc/cli/merge_cli.nim",
      "100644 blob a19h2\tsrc/verification/accounting/execution_context.nim",
      "100644 blob a19h3\tsrc/verification/obligation/identity.nim")

  let a19Delta = @[
    "config/trusted_checker_closure.json",
    "docs/evidence/697_phase1a_identity_producer_probe_2026-12-10.md",
    "docs/spec/workunit_fingerprint_cas_contract.md",
    "src/generated/type_registry_metadata.json",
    "src/verification/accounting/execution_context.nim",
    "src/verification/canonical_cache.nim",
    "src/verification/obligation/identity.nim",
    "tests/unit/work_unit_identity_test.nim"]

  test "PR #1180's measured candidate delta (8 paths) -> ROTATION (allowlist OK)":
    let b = a19Pin()
    let h = a19PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a19Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A19's own amendment delta -> ROTATION (allowlist OK)":
    let b = a19Pin()
    let h = a19PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["config/trusted_checker_closure.json",
        "docs/adr/0025-gateway-landing-authority.md",
        "docs/evidence/rotation_allowlist_identity_producer_prereg_2026-12-10.md",
        "src/cli/merge_cli.nim",
        "src/generated/type_registry_metadata.json",
        "tests/cli/test_merge_cli.nim"])
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A19 admits enumerated paths only -- unregistered siblings stay ROT_ALLOWLIST":
    let b = a19Pin()
    let h = a19PinH()
    for sibling in @[
      "docs/evidence/697_phase1a_other.md",
      "docs/spec/workunit_fingerprint_cas_contract_extra.md",
      "src/verification/canonical_cache_extra.nim",
      "tests/unit/work_unit_identity_test_extra.nim"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/verification/accounting/execution_context.nim", sibling])
      check adj.qualification == rqNone
      check adj.reasonCode == "ROT_ALLOWLIST"
      check not adj.check.allowlistOk

  test "A19 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a19Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["src/verification/canonical_cache.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A19 leaves (4) untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a19Pin()
    let h = a19PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a19Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk
    check not stale.check.newAnchorOk
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a19Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation — stale old anchor (③ → NOT-ADMIT, single deny point)":
  test "pin@B key present but != derived(B) → NONE (ROT_OLD_PIN)":
    let b = lineSet("100644 blob a1\tci/checker.mk")
    let h = lineSet("100644 blob a2\tci/checker.mk")
    let pinB = some(lineSet("100644 blob STALE\tci/checker.mk"))
    # changed path stays inside the allowlist so ③ is what fires.
    let adj = adjudicateRotation(h, b, h, pinB, some(h), @["ci/checker.mk"])
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_OLD_PIN"
    # Amendment F ladder: ③ (step 2) precedes ① (step 5) — the allowlist is
    # NOT evaluated on the ③ deny (flag keeps its unreachable default).
    check not adj.check.allowlistOk
    check not adj.check.oldAnchorOk

  test "③ outranks ① — stale pin + allowlist violation → ROT_OLD_PIN (not ROT_ALLOWLIST)":
    # Ladder reorder regression (Amendment F §3): the OLD formula evaluated
    # ① before ③ and recorded ROT_ALLOWLIST here. The candidate delta DID
    # change the closure (derivedM != derivedB) and the changed path is
    # outside the allowlist — yet the ladder-selected deny is the
    # classification-independent old-anchor fact (step 2 < step 5).
    let b = lineSet("100644 blob a1\tci/checker.mk")
    let h = lineSet("100644 blob a2\tci/checker.mk")
    let pinB = some(lineSet("100644 blob STALE\tci/checker.mk"))
    let adj = adjudicateRotation(h, b, h, pinB, some(h),
      @["src/regular_subject_change.nim"])
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_OLD_PIN"
    check not adj.check.oldAnchorOk
    check not adj.check.allowlistOk    # not evaluated — ③ fired first

  test "④ annotation outranks ① — ④ fail + allowlist fail → ROT_NEW_PIN recorded (deny at Pass 2.75)":
    # Amendment F ladder: ④ (step 3) is ABOVE ① (step 5), so the allowlist
    # deny never overwrites the ④ annotation — the recorded reason stays the
    # ladder-selected one, and Pass 2.75 (which fires before Pass 2.97)
    # denies with it verbatim.
    let b = lineSet("100644 blob a1\tci/checker.mk")
    let h = lineSet("100644 blob a2\tci/checker.mk")
    let pinB = some(b)
    let pinH = some(lineSet("100644 blob WRONG\tci/checker.mk"))
    let adj = adjudicateRotation(h, b, h, pinB, pinH,
      @["src/regular_subject_change.nim"])
    check adj.check.closureChange
    check not adj.check.allowlistOk
    check not adj.check.newAnchorOk
    check adj.qualification == rqNone     # a ladder condition failed (①)
    check adj.reasonCode == "ROT_NEW_PIN" # ④ annotation preserved — never overwritten

suite "adjudicateRotation — genesis exception (③ ADR §7 1회)":
  test "pin@B key absent + pin@H == derived(H) → ROTATION (genesis=true)":
    let b = lineSet("100644 blob a1\tci/checker.mk")
    let h = lineSet("100644 blob a1\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim")
    let pinB = none(HashSet[string])   # trustedCheckerTreeClosure key ABSENT
    let pinH = some(h)
    # Genesis allowlist = docs/adr/** ∪ the pin file only (pin installation).
    let adj = adjudicateRotation(h, b, h, pinB, pinH,
      @["config/trusted_writer_set.json",
        "docs/adr/0025-gateway-landing-authority.md"])
    check adj.qualification == rqRotation
    check adj.check.genesis
    check adj.check.oldAnchorOk      # ③ satisfied via the genesis exception
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "genesis claimed but pin@H missing → ROTATION-class fact + annotation (ROT_GENESIS_INVALID; deny = Pass 2.75)":
    let b = lineSet("100644 blob a1\tci/checker.mk")
    let h = lineSet("100644 blob a1\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim")
    let pinB = none(HashSet[string])
    let adj = adjudicateRotation(h, b, h, pinB, none(HashSet[string]),
      @["config/trusted_writer_set.json"])
    # ④ never denies inside the adjudication (H2 is the single policy deny) —
    # the fact stays ROTATION-class with the genesis-selected annotation.
    check adj.qualification == rqRotation
    check adj.reasonCode == "ROT_GENESIS_INVALID"
    check adj.check.genesis
    check not adj.check.newAnchorOk

suite "adjudicateRotation — new anchor mismatch (④ fact annotation; deny at Pass 2.75)":
  test "pin@H != derived(H) → ROTATION-class fact + annotation (ROT_NEW_PIN)":
    let b = lineSet("100644 blob a1\tci/checker.mk")
    let h = lineSet("100644 blob a2\tci/checker.mk")
    let pinB = some(b)
    let pinH = some(lineSet("100644 blob WRONG\tci/checker.mk"))
    let adj = adjudicateRotation(h, b, h, pinB, pinH, @["ci/checker.mk"])
    check adj.qualification == rqRotation
    check adj.reasonCode == "ROT_NEW_PIN"
    check adj.check.oldAnchorOk
    check not adj.check.newAnchorOk

  test "③ is classification-independent — NORMAL candidate delta + stale pin → rqNone ROT_OLD_PIN":
    # Amendment F §2: pin@B == derived(B) is evaluated on EVERY path. The
    # PR's own delta changes no member (derivedM == derivedB — the class
    # WOULD be rqNormal), but the stale old anchor denies first (step 2).
    # This is the S1' contract: the stale-base-pin ROT_OLD_PIN deny survives
    # the classification replacement.
    let b = lineSet("100644 blob a1\tci/checker.mk")
    let h = b   # pin-only PR: no closure member changed
    let pinB = some(lineSet("100644 blob STALE\tci/checker.mk"))
    let adj = adjudicateRotation(h, b, b, pinB, some(h), @["ci/checker.mk"])
    check not adj.check.closureChange   # the candidate delta itself is neutral
    check adj.qualification == rqNone   # yet ③ denies — classification-independent
    check adj.reasonCode == "ROT_OLD_PIN"
    check not adj.check.oldAnchorOk

# ---------------------------------------------------------------------------
# S1' regression — the real measured incident state at old base 73ed69a5a
# (docs/evidence/trust_root_reaudit_2026-10-10.md §2): the genesis pin@B
# (7c6a3370, 2026-09-26, 840 members) went stale against the actual tree
# (derived@B = 857 members: 17 path additions, 0 removals, 101 common-member
# sha drifts). A pin-only re-anchor PR on top of that base must be rejected
# on ③ — the old anchor no longer describes B — even though everything else
# (allowlist, new anchor) is fine.
# ---------------------------------------------------------------------------

suite "adjudicateRotation — stale base pin + pin-only re-anchor PR (S1' regression, ROT_OLD_PIN)":
  test "pin-only PR over stale base 73ed69a5a → closureChange=false, ③ alone fails, ④ holds":
    # Actual trees: a pin-only PR changes no closure member, so set(H) == set(B).
    let b = lineSet("100644 blob a1\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim",
                    "100644 blob c3\tsrc/cli/merge_cli.nim")
    let h = b
    # pin@B = the measured stale genesis pin: 101 drifted shas + 17 missing
    # paths (here: one drift on ci/checker.mk + one missing member).
    let pinB = some(lineSet("100644 blob STALE\tci/checker.mk",
                            "100644 blob b2\ttools/ci/derive_checker_closure.nim"))
    # The PR re-anchors pin@H to exactly the actual H tree.
    let pinH = some(h)
    let adj = adjudicateRotation(h, b, b, pinB, pinH,
      @[RotationPinBPath])
    check not adj.check.closureChange  # candidate delta neutral — the class WOULD be NORMAL
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_OLD_PIN"  # ③ is classification-independent (Amendment F step 2) — deny preserved
    # Amendment F ladder: ① is step 5, BELOW ③ — not evaluated on this deny.
    check not adj.check.allowlistOk
    check not adj.check.subjectDeltaZero
    check not adj.check.oldAnchorOk    # line-set(pin@B) != set(B) — measured 840 != 857
    check adj.check.newAnchorOk        # ④ holds: line-set(pin@H) == set(H)
    check not adj.check.genesis

# ---------------------------------------------------------------------------
# S1-C/D — the NORMAL hole (docs/evidence/trust_root_reaudit_2026-10-10.md §6,
# measured 2026-10-10): closureEqual is true whenever the TREE and pin@B are
# untouched, so a PR that tampers ONLY with pin@H content lands NORMAL(GO) —
# ④ is vacuous-true under NORMAL and nobody verifies line-set(pin@H) == set(H).
# Integrity stays fail-closed (the next rotation ③-denies on the now-stale
# anchor), but availability is attackable: the queue freezes from the next PR
# on, and recovery requires a direct push to main (the pin file sits outside
# the TWS file_path_restriction). This test PINS THE CURRENT BEHAVIOR as the
# repair anchor — when the follow-up rotation PR makes NORMAL evaluate ④,
# this expectation flips to deny (T2b precedent: an anchor test that inverts
# with the fix). Until then the closure-watcher workflow is the detection
# gap-closer.
# ---------------------------------------------------------------------------

suite "adjudicateRotation — NORMAL hole S1-C/D stays repaired: pin@H content-only tamper is annotated (deny at Pass 2.75)":
  test "candidate delta neutral + pin@B valid, pin@H tampered → NORMAL-class fact, ④ truthful, ROT_NEW_PIN annotated":
    let b = lineSet("100644 blob a1\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim")
    let h = b                     # no closure member changed
    let pinB = some(b)            # old anchor valid
    # Tampered pin@H: content edited without any tree change.
    let pinH = some(lineSet("100644 blob EVIL\tci/checker.mk",
                            "100644 blob b2\ttools/ci/derive_checker_closure.nim"))
    let adj = adjudicateRotation(h, b, b, pinB, pinH, @[RotationPinBPath])
    check not adj.check.closureChange  # candidate delta neutral (Amendment F fact)
    check adj.qualification == rqNormal        # SUBJECT CLASS — not a judgment
    check not adj.check.newAnchorOk            # ④ is evaluated truthfully on the NORMAL path
    check adj.reasonCode == "ROT_NEW_PIN"      # fact annotation; the deny is Pass 2.75 (H2)
    check not adj.check.genesis

# ---------------------------------------------------------------------------
# S1 — stale-base misclassification: FIXED by the candidate-delta formula
# (docs/evidence/s1-stale-base-repro-2026-10-12.md; ADR-0025 Amendment F,
# 2026-10-12). The retired formula
#   closureEqual = (derivedH == derivedB) and (derivedB == pinBSet)
# misclassified a NEUTRAL PR (the PR itself changed no closure member)
# whenever the BASE drifted after the PR branched — the drift leg
# (derivedH != derivedB) flipped the class to ROTATION and the PR's own
# closure-neutral paths then failed ① → rqNone ROT_ALLOWLIST: a merge-blocking
# judgment about a change the PR never made (S1 FAIL evidence, 2026-10-12).
#
# The landed formula classifies by the PR's OWN candidate delta:
#   closureChange = (derived(M) != derived(B)), M = merge(B, H)
# — a neutral PR is rqNormal REGARDLESS of base drift (attribution
# invariance), while ③ (old anchor, pin@B vs derived(B)) is evaluated BEFORE
# classification as a classification-independent fact, so the stale-base-pin
# deny (ROT_OLD_PIN, the S1' suite above) is preserved.
#
# S2 FLIP (landed): these two tests pinned the RETIRED formula's verdict
# (rqNone / ROT_ALLOWLIST / allowlistOk=false) as a characterization; the
# assertions are now inverted to the post-fix expectation per the S2 FLIP
# markers, and the suite name no longer says "CURRENT-formula
# characterization" (S1 evidence §4 completion condition).
# ---------------------------------------------------------------------------

suite "adjudicateRotation — stale-base neutral PR (S1 repro, closure candidate delta) — FIXED: NORMAL":
  test "① base drifted by a landed pin rotation (860→864), PR neutral → NORMAL":
    # (b) Base drift: the rotation that landed first on main enrolled two new
    # closure members, so set(derived B) != set(derived H) even though the PR
    # changed no closure member.
    let b = lineSet("100644 blob a1\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim",
                    "100644 blob n1\tbuild/certificates/epoch.manifest.json",
                    "100644 blob n2\tconfig/policy/rotation_baseline.json")
    # (a) PR neutral: H is the 860-era member set; the PR's own changed paths
    # (below) are closure-neutral subject files — so tree(M) = tree(B) on the
    # closure members: derived(M) == derived(B).
    let h = lineSet("100644 blob a1\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim")
    # (c) pin@B anchors B exactly (the landed rotation re-anchored) — ③ holds.
    let pinB = some(b)
    let pinH = some(h)            # ④ holds too: line-set(pin@H) == set(H)
    let adj = adjudicateRotation(h, b, b, pinB, pinH,
      @["src/cli/merge_cli.nim", "docs/spec/productization_contract.md"])
    # FIXED verdict (S2 FLIP landed): the drift leg no longer classifies —
    # the candidate delta is closure-neutral → NORMAL, no ROT_* code, ①
    # vacuous-true under NORMAL (A2 ii).
    check not adj.check.closureChange
    check adj.qualification == rqNormal
    check adj.reasonCode.len == 0
    check adj.check.allowlistOk            # vacuous-true under NORMAL (A2 ii)
    check adj.check.subjectDeltaZero
    check adj.check.oldAnchorOk            # ③ holds — re-anchored by the landed rotation
    check adj.check.newAnchorOk            # ④ holds
    check not adj.check.genesis

  test "⑥ neutral follower after a queue predecessor's approved closure rotation → NORMAL (attribution-invariant)":
    # Attribution invariance: whether a PRECEDING PR in the merge queue
    # rotated the closure must not change a neutral FOLLOWER's class. The
    # predecessor changed a member's content (approved rotation) and
    # re-anchored pin@B; the follower branched before it landed and is tested
    # against the predecessor-inclusive base — the same drift shape as ①.
    let b = lineSet("100644 blob a2\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim")
    let h = lineSet("100644 blob a1\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim")
    let pinB = some(b)            # ③ holds: predecessor's rotation re-anchored
    let pinH = some(h)            # ④ holds
    let adj = adjudicateRotation(h, b, b, pinB, pinH,
      @["docs/guides/queue.md"])
    check not adj.check.closureChange
    check adj.qualification == rqNormal     # attribution-invariant (S2 FLIP landed)
    check adj.reasonCode.len == 0
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk

# ---------------------------------------------------------------------------
# Rotation Pass — env-absent skip + run-level errors (I/O boundary)
# ---------------------------------------------------------------------------

suite "Rotation Pass — env absent (legacy/local invocations)":
  test "no closure env → ok(none) — Pass skipped entirely":
    let res = collectRotationInputs("", "", "", "", @["x.nim"], true)
    check res.isOk
    check res.get.isNone

  test "dry-run JSON without rotation facts → qualification UNSPECIFIED + deny verdict":
    let j = buildDryRunJson(42, "h", "b",
      MergeAdmissionOutcome(result: mergeAborted, reasonCode: "ROT_UNSPECIFIED",
        reason: "rotation qualification UNSPECIFIED"),
      none(RotationAdjudication), none(LayerAdmissibilityFacts))
    check j["qualification"].getStr == "UNSPECIFIED"
    check j["rotationCheck"].kind == JNull
    check j["rotationNote"].getStr.contains("UNSPECIFIED")
    check j["verdict"]["reasonCode"].getStr == "ROT_UNSPECIFIED"
    check j["layerAdmissibility"].kind == JNull

  test "rotation absent (UNSPECIFIED) → DENY (ROT_UNSPECIFIED — fail-closed contract)":
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck],
      admission: some(factsWith("h", goValidations)))
    let o = MergeAdmissible(rec, "b")
    check o.result == mergeAborted
    check o.reasonCode == "ROT_UNSPECIFIED"
    check o.reason.contains("UNSPECIFIED")

  test "dry-run JSON with rotation facts → qualification + rotationCheck":
    let h = lineSet("100644 blob a1\tci/checker.mk")
    let adj = adjudicateRotation(h, h, h, some(h), some(h), @[])
    let j = buildDryRunJson(7, "h", "b",
      MergeAdmissionOutcome(result: mergeGo, reasonCode: "GO", reason: ""), some(adj),
      none(LayerAdmissibilityFacts))
    check j["qualification"].getStr == "NORMAL"
    check j["rotationCheck"]["closureChange"].getBool == false  # candidate-delta-neutral fixture
    check j["rotationCheck"]["genesis"].getBool == false
    check j["rotationCheck"]["delegatedToPlatform"].getBool
    check j["rotationCheck"]["changed"].kind == JArray
    check j["layerAdmissibility"].kind == JNull

suite "Rotation Pass — run-level errors (fail-closed, distinct from verdicts)":
  test "partial supply (one derived path only) → err":
    let res = collectRotationInputs("/tmp/derived-H.txt", "", "", "", @[], true)
    check res.isErr
    check res.error.contains("partially supplied")

  test "derived line-file missing → err (never a verdict)":
    let res = collectRotationInputs("/nonexistent-h", "/nonexistent-b", "/nonexistent-m", "", @[], true)
    check res.isErr
    check res.error.contains("missing")

  test "derived-M env absent while H/B supplied → partial-supply err (Amendment F third leg, fail-closed)":
    let res = collectRotationInputs("/tmp/derived-H.txt", "/tmp/derived-B.txt", "", "", @[], true)
    check res.isErr
    check res.error.contains("partially supplied")
    check res.error.contains("derivedM")

suite "Admission contract — rotation UNSPECIFIED fail-closed (Pass 2.97, DEBT#501)":
  ## The committed verdict-stage contract (admission-check.yml :1446/:1541):
  ## qualification UNSPECIFIED — the SL-02 pre-gate state (scope_sl02 never
  ## true, the derived-closure artifact never fetched) or a post-gate
  ## transient download loss — MUST deny at the gate verdict because
  ## UNSPECIFIED != NORMAL/ROTATION. Informational absence never reads as
  ## clean (missing ≠ valid empty, spec §2). Deny vocabulary is unchanged:
  ## MergeAdmissionResult mergeAborted (existing enum), reasonCode joins the
  ## ROT_* family.
  test "qualification UNSPECIFIED → DENY (ROT_UNSPECIFIED)":
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck],
      admission: some(factsWith("h", goValidations)))
    let o = MergeAdmissible(rec, "b")
    check o.result == mergeAborted
    check o.reasonCode == "ROT_UNSPECIFIED"
    check dryRunExit(o) == 1

  test "scope isolation — NORMAL closure keeps the GO path":
    var f = factsWith("h", goValidations)
    f.rotation = some(normalRotation())
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck],
      admission: some(f))
    check MergeAdmissible(rec, "b").result == mergeGo
    check MergeAdmissible(rec, "b").reasonCode == "GO"

  test "scope isolation — ROTATION-qualified adjudication still continues to GO":
    let b = lineSet("100644 blob a1\tci/checker.mk")
    let h = lineSet("100644 blob a2\tci/checker.mk")
    let rot = adjudicateRotation(h, b, h, some(b), some(h), @["ci/checker.mk"])
    check rot.qualification == rqRotation
    var f = factsWith("h", goValidations)
    f.rotation = some(rot)
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck],
      admission: some(f))
    check MergeAdmissible(rec, "b").result == mergeGo

  test "scope isolation — rqNone NOT-ADMIT keeps its own ROT_* code (untouched path)":
    let b = lineSet("100644 blob a1\tci/checker.mk")
    let h = lineSet("100644 blob a2\tci/checker.mk")
    let rot = adjudicateRotation(h, b, h, some(b), some(h),
      @["src/regular_subject_change.nim"])
    check rot.qualification == rqNone
    check rot.reasonCode == "ROT_ALLOWLIST"
    var f = factsWith("h", goValidations)
    f.rotation = some(rot)
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck],
      admission: some(f))
    let o = MergeAdmissible(rec, "b")
    check o.result == mergeAborted
    check o.reasonCode == "ROT_ALLOWLIST"

  test "precedence — Pass 0 freshness outranks the UNSPECIFIED deny":
    let rec = VerificationRecord(headSha: "h", baseSha: "old-base",
      requiredChecks: @[okCheck],
      admission: some(factsWith("h", goValidations)))
    check MergeAdmissible(rec, "new-main").reasonCode == "STALE_BASE"

  test "precedence — trust-surface hit WITHOUT rotation inputs → upper fail-closed (ROT_UNSPECIFIED, exit 1)":
    # 4-class contract: the manual-merge route is "human ceremony + machine
    # pin-anchor check". With no rotation facts the machine check cannot run,
    # so the unverifiable state must NOT land (upper fail-closed boundary) —
    # this closes the invariant "every landing verifies pin@H == derived(H)".
    var f = factsWith("h", goValidations)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: ".github/workflows/ci.yml",
                                           renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck],
      admission: some(f))
    let o = MergeAdmissible(rec, "b")
    check o.reasonCode == "ROT_UNSPECIFIED"
    check dryRunExit(o) == 1

# ---------------------------------------------------------------------------
# Rotation helpers — pin/line parsing (pure)
# ---------------------------------------------------------------------------

suite "Rotation helpers — deriver lines / pin parsing":
  test "parseDerivedSet: malformed line → err (fail-closed)":
    check parseDerivedSet("garbage-without-tab").isErr
    check parseDerivedSet("only-tab\t").isErr
    check parseDerivedSet("").isOk
    check parseDerivedSet("100644 blob ab\tci/checker.mk\n").isOk
    check parseDerivedSet("100644 blob ab\tci/checker.mk\n\n").isOk

  test "stripJsoncComments removes // comments but keeps in-string slashes":
    let s = stripJsoncComments("{\n  // whole-line comment\n  \"url\": \"https://x//y\", // trailing\n  \"b\": 1\n}")
    check s.contains("\"url\": \"https://x//y\"")
    check not s.contains("// whole-line")
    check not s.contains("// trailing")
    discard parseJson(s)  # must remain valid JSON

  test "pinClosureLineSet: key absent → ok(none) (genesis state)":
    let r = pinClosureLineSet(%*{"schemaVersion": "axiom.trusted-writer-set.v1"})
    check r.isOk
    check r.get.isNone

  test "pinClosureLineSet: entries become deriver-format line-set":
    let r = pinClosureLineSet(%*{"trustedCheckerTreeClosure": {
      "ci/checker.mk": {"mode": "100644", "type": "blob", "sha": "a1b2"},
      "tools/ci/derive_checker_closure.nim": {"mode": "100644", "type": "blob", "sha": "c3d4"}}})
    check r.isOk
    check r.get.get == lineSet("100644 blob a1b2\tci/checker.mk",
                               "100644 blob c3d4\ttools/ci/derive_checker_closure.nim")

  test "pinClosureLineSet: malformed entry → err (fail-closed)":
    check pinClosureLineSet(%*{"trustedCheckerTreeClosure": {"ci/x.nim": {"mode": "100644"}}}).isErr
    check pinClosureLineSet(%*{"trustedCheckerTreeClosure": "not-an-object"}).isErr
    check pinClosureLineSet(%*"not-an-object-at-all").isErr   # non-object pin node

  test "rotationAllowlistOk: closure keys ∪ docs/adr/** ∪ pin file":
    let pinB = some(lineSet("100644 blob a1\tci/checker.mk"))
    check rotationAllowlistOk("ci/checker.mk", pinB)
    check rotationAllowlistOk("docs/adr/0025-gateway-landing-authority.md", pinB)
    check rotationAllowlistOk("docs/adr/sub/other.md", pinB)
    check rotationAllowlistOk("config/trusted_writer_set.json", pinB)
    check not rotationAllowlistOk("src/regular_change.nim", pinB)
    check rotationAllowlistOk("docs/spec/x.md", none(HashSet[string])) == false
    check rotationAllowlistOk("config/trusted_writer_set.json", none(HashSet[string]))

  test "rotationAllowlistOk: A2 amendment rotation-companion paths allowed (ADR-0025 A2, 2026-09-27)":
    # Amendment A2 minimal consistent set: trust workflow pair, rotation data,
    # rotation tests — 회전 PR이 반드시 동반하는 파일들 (PR #295 STOP-BLOCKED
    # 근거: tws↔admission-check ATOMICITY 페어 · check-debt arch rawContentHash ·
    # 회전 테스트). NON-member production src/는 여전히 allowlist 밖.
    let pinB = some(lineSet("100644 blob a1\tci/checker.mk"))
    for extra in RotationAllowlistExtra:
      check rotationAllowlistOk(extra, pinB)
    # closure member (fixture member) + A2 tails still OK; NON-member src/ 거부.
    check rotationAllowlistOk("ci/checker.mk", pinB)
    check not rotationAllowlistOk("src/regular_change.nim", pinB)
    # A2 확장 (2026-10-10): the epoch pin twin is a rotation companion — the
    # epoch gate requires productionExecutionPin == trustedAdmissionWorkflowSha,
    # so a pin rotation cannot land without it (PR #699 ROT_ALLOWLIST 실측).
    check rotationAllowlistOk("config/policy/epoch_manifest.json", pinB)

  test "rotationAllowlistOk: A25 VKD recovery companions allowed (ADR-0025 A25, 2026-12-12)":
    let pinB = some(lineSet("100644 blob a1\tci/checker.mk"))
    check rotationAllowlistOk("tests/cli/test_vkd_recover.nim", pinB)
    check rotationAllowlistOk(
      "docs/evidence/rotation_allowlist_vkd_recovery_prereg_2026-12-12.md", pinB)
    check rotationAllowlistOk("docs/spec/697_cache_recovery_design.md", pinB)
    check not rotationAllowlistOk("tests/cli/unregistered_recovery_test.nim", pinB)
    check not rotationAllowlistOk("src/cli/vkd_recovery_cli.nim", pinB)

  test "rotationAllowlistOk: A26 Kani enum-line companions allowed (ADR-0025 A26, 2026-12-14)":
    let pinB = some(lineSet("100644 blob a1\tci/checker.mk"))
    check rotationAllowlistOk("config/claims/serde_enum_line_1375.json", pinB)
    check rotationAllowlistOk(
      "docs/evidence/kani_enum_line_1375_local_acceptance_2026-12-14.md", pinB)
    check rotationAllowlistOk(
      "docs/evidence/rotation_allowlist_kani_1375_prereg_2026-12-14.md", pinB)
    check rotationAllowlistOk("docs/spec/kani_c3_refutation_contract.md", pinB)
    check rotationAllowlistOk(
      "tests/fixtures/rust/kani/serde_json_1375/Cargo.lock", pinB)
    check rotationAllowlistOk(
      "tests/fixtures/rust/kani/serde_json_1375/Cargo.toml", pinB)
    check rotationAllowlistOk(
      "tests/fixtures/rust/kani/serde_json_1375/src/lib.rs", pinB)
    check rotationAllowlistOk("tests/unit/kani_enum_line_1375_runtime_test.nim", pinB)
    check rotationAllowlistOk("tests/unit/kani_lane_contract_test.nim", pinB)
    check rotationAllowlistOk("tools/ci/kani_c3_evidence_gate.nim", pinB)
    check not rotationAllowlistOk("config/claims/unregistered_claim.json", pinB)
    check not rotationAllowlistOk(
      "tests/fixtures/rust/kani/serde_json_1375/Cargo.unregistered", pinB)

# ---------------------------------------------------------------------------
# SL-02 wire path (ADR-0033) — TWS pin JSON → line-set → pure adjudication.
# The consumer composition collectRotationInputs uses (:1132/:1155): pin@B
# and pin@H are READ as trusted_writer_set.json (JSONC) and folded through
# pinClosureLineSet into adjudicateRotation. These fixtures mirror the REAL
# pin entry shape ({mode, type, sha}) and drive the tamper/positive vectors
# through that exact chain — merge_cli itself is untouched (workstream #653).
# ---------------------------------------------------------------------------
func pinAt(entries: JsonNode): Option[HashSet[string]] {.raises: [].} =
  ## TWS pin JSON → trustedCheckerTreeClosure line-set (production shape).
  let pin = %*{"schemaVersion": "axiom.trusted-writer-set.v1"}
  pin["trustedCheckerTreeClosure"] = entries
  let r = pinClosureLineSet(pin)
  doAssert r.isOk, "pinClosureLineSet fixture error: " & r.error
  r.get

suite "SL-02 wire path — pin JSON → line-set → adjudication (ADR-0033)":
  test "T4: pin@B entry tampered (blob sha of a member forged) → NONE (ROT_OLD_PIN)":
    # A tampered pin@B no longer anchors B: line-set(pin@B) != set(derived B)
    # → old-anchor condition ③ fails → NOT-ADMIT ROT_OLD_PIN (the deny the
    # verdict stage reports verbatim).
    let b = lineSet("100644 blob a1b2\tci/checker.mk")
    let h = lineSet("100644 blob a1b2\tci/checker.mk")
    let pinB = pinAt(%*{"ci/checker.mk": {"mode": "100644", "type": "blob",
                                          "sha": "TAMPERED-sha-not-a1b2"}})
    let pinH = pinAt(%*{"ci/checker.mk": {"mode": "100644", "type": "blob",
                                          "sha": "a1b2"}})
    let adj = adjudicateRotation(h, b, b, pinB, pinH, @["ci/checker.mk"])
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_OLD_PIN"
    check not adj.check.oldAnchorOk
    check adj.reason.contains("old anchor invalid")

  test "T4b: pin@H entry tampered (new-anchor forged) → ROTATION-class fact + annotation (ROT_NEW_PIN)":
    let b = lineSet("100644 blob a1b2\tci/checker.mk")
    let h = lineSet("100644 blob NEW1\tci/checker.mk")
    let pinB = pinAt(%*{"ci/checker.mk": {"mode": "100644", "type": "blob",
                                          "sha": "a1b2"}})
    let pinH = pinAt(%*{"ci/checker.mk": {"mode": "100644", "type": "blob",
                                          "sha": "WRONG"}})
    let adj = adjudicateRotation(h, b, h, pinB, pinH, @["ci/checker.mk"])
    check adj.qualification == rqRotation
    check adj.reasonCode == "ROT_NEW_PIN"
    check adj.check.oldAnchorOk
    check not adj.check.newAnchorOk

  test "positive: pin lag wire path (pin@B anchors B, pin@H re-anchors H) → ROTATION":
    # The pin-rotation promotion flow: the checker closure changed at H, the
    # OLD pin (still in main/B) correctly anchors B (③), and the pin carried
    # by the candidate (H) correctly re-anchors H (④) — both read through
    # pinClosureLineSet exactly as collectRotationInputs does. ROTATION.
    let b = lineSet("100644 blob a1b2\tci/checker.mk",
                    "100644 blob c3d4\ttools/ci/derive_checker_closure.nim")
    let h = lineSet("100644 blob a2b2\tci/checker.mk",
                    "100644 blob c3d4\ttools/ci/derive_checker_closure.nim")
    let pinB = pinAt(%*{"ci/checker.mk": {"mode": "100644", "type": "blob",
                                          "sha": "a1b2"},
                        "tools/ci/derive_checker_closure.nim": {
                                          "mode": "100644", "type": "blob",
                                          "sha": "c3d4"}})
    let pinH = pinAt(%*{"ci/checker.mk": {"mode": "100644", "type": "blob",
                                          "sha": "a2b2"},
                        "tools/ci/derive_checker_closure.nim": {
                                          "mode": "100644", "type": "blob",
                                          "sha": "c3d4"}})
    let adj = adjudicateRotation(h, b, h, pinB, pinH,
      @["ci/checker.mk", "config/trusted_writer_set.json"])
    check adj.qualification == rqRotation
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.check.closureChange   # the candidate delta carries the member change
    check adj.reasonCode.len == 0

  test "genesis wire path: pin@B key absent → ok(none) → ROTATION (one-time §7)":
    let b = lineSet("100644 blob a1b2\tci/checker.mk")
    let h = lineSet("100644 blob a1b2\tci/checker.mk",
                    "100644 blob c3d4\ttools/ci/derive_checker_closure.nim")
    let pinBNone = pinClosureLineSet(%*{
      "schemaVersion": "axiom.trusted-writer-set.v1"})
    check pinBNone.isOk and pinBNone.get.isNone
    let pinH = pinAt(%*{"ci/checker.mk": {"mode": "100644", "type": "blob",
                                          "sha": "a1b2"},
                        "tools/ci/derive_checker_closure.nim": {
                                          "mode": "100644", "type": "blob",
                                          "sha": "c3d4"}})
    let adj = adjudicateRotation(h, b, h, pinBNone.get, pinH,
      @["config/trusted_writer_set.json", "docs/adr/0033-sl02-consumer-binding.md"])
    check adj.qualification == rqRotation
    check adj.check.genesis
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk

suite "buildGhArmCommand — exec boundary (command construction, no network)":
  test "exact gh auto-merge command with match-head-commit":
    let sha = "abcd1234abcd1234abcd1234abcd1234abcd1234"
    let cmd = buildGhArmCommand(42, sha)
    check cmd == "gh pr merge 42 --auto --match-head-commit " & sha

  test "NO strategy flag (MERGE authority = the queue, not the CLI)":
    let cmd = buildGhArmCommand(42, "abcd1234abcd1234abcd1234abcd1234abcd1234")
    check "--merge" notin cmd
    check "--squash" notin cmd
    check "--rebase" notin cmd
    check cmd.contains("--auto")

# ---------------------------------------------------------------------------
# scanLedgerContinuityCertNode — the transport-injectable full-ledger scan
# core (cert-fact-minimize Slice B). The live collectCertificateContinuityFacts
# wraps this with the real transport; these fixtures pin the verdict-relevant
# semantics through the refactor: 3+N request budget, INV-13 latest-createdAt
# adoption, download-failure skip (absence stays a fact), present-but-tampered
# cert fails closed.
# ---------------------------------------------------------------------------

const ScanSubject = "ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12"
const ScanSubject2 = "cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34"
const ScanHead = "1111111111111111111111111111111111111111"

proc scanCert(id: string; head: string; createdAt: string; signed: bool = false): JsonNode =
  var node = %*{
    "kind": "subject-continuity",
    "subjectId": id,
    "baseSha": "base111111111111111111111111111111111111111",
    "headSha": head,
    "headTreeDigest": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcd",
    "policyDigest": "pol", "scopeDigest": "scope", "evidenceDigest": "ev",
    "createdAt": createdAt}
  if signed:
    let sig = signCertificatePayload(node)
    node["attestation"] = %*{"algorithm": AxiomAttestationAlgorithm,
      "publicKeyId": sig.get.publicKeyId, "signature": sig.get.signature}
  node

type ScanFixture = object
  transport: LedgerTransport

proc scanFixture(blobs: Table[string, JsonNode]): ScanFixture =
  ## Fake side-ref ledger: 1 tip read + 1 commit + 1 recursive tree serve the
  ## full listing; each blob sha serves its cert bytes (base64).
  var bodyById: Table[string, string]
  for sha, node in blobs:
    bodyById[sha] = $node
  let fetcher: JsonFetcher = proc(url: string): Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception].} =
    if url.contains("/git/commits/"):
      return ok(%*{"sha": url[(url.rfind("/") + 1) .. ^1], "tree": {"sha": "treeaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}})
    if url.contains("/git/trees/"):
      var entries = newJArray()
      for sha, body in bodyById.pairs:
        entries.add(%*{"path": parseJson(body){"subjectId"}.getStr("") & ".json",
                       "type": "blob", "sha": sha})
      return ok(%*{"tree": entries})
    if url.contains("/git/blobs/"):
      let sha = url[(url.rfind("/") + 1) .. ^1]
      if bodyById.hasKey(sha):
        return ok(%*{"sha": sha, "content": encode(bodyById[sha])})
      return err("fixture: unknown blob " & sha)
    err("fixture: unexpected " & url)
  let tipper: LedgerTipFetcher = proc(repo: string): Result[string, string] {.raises: [CatchableError, OSError, Exception].} =
    ok("tipaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")
  let dummypost: JsonPoster = proc(url: string; body: string): Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception].} =
    err("fixture: post not used")
  let dummypatch: JsonPatcher = proc(url: string; body: string): Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception].} =
    err("fixture: patch not used")
  ScanFixture(transport: LedgerTransport(fetch: fetcher, post: dummypost,
    patch: dummypatch, tip: tipper))

proc brokenBlobFixture(): LedgerTransport =
  ## Listing serves one cert; every blob read fails — the scan must skip it
  ## (historical continue semantics), never fail and never invent a match.
  let fetcher: JsonFetcher = proc(url: string): Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception].} =
    if url.contains("/git/commits/"):
      return ok(%*{"sha": url[(url.rfind("/") + 1) .. ^1], "tree": {"sha": "treebbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}})
    if url.contains("/git/trees/"):
      return ok(%*{"tree": [{"path": ScanSubject & ".json", "type": "blob",
                             "sha": "blobccccccccccccccccccccccccccccccccccccc"}]})
    if url.contains("/git/blobs/"):
      return err("fixture: blob transport down")
    err("fixture: unexpected " & url)
  let tipper: LedgerTipFetcher = proc(repo: string): Result[string, string] {.raises: [CatchableError, OSError, Exception].} =
    ok("tipbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb")
  let dummypost: JsonPoster = proc(url: string; body: string): Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception].} =
    err("fixture: post not used")
  let dummypatch: JsonPatcher = proc(url: string; body: string): Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception].} =
    err("fixture: patch not used")
  LedgerTransport(fetch: fetcher, post: dummypost, patch: dummypatch, tip: tipper)

suite "scanLedgerContinuityCertNode — 3+N scan core (fixture transport)":
  test "matching signed cert found via the pinned blob map":
    var fx = scanFixture({
      "blobaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa": scanCert(ScanSubject, ScanHead, "2026-10-01T00:00:00Z", signed = true),
      "blobbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb": scanCert(ScanSubject2, "2222222222222222222222222222222222222222", "2026-10-02T00:00:00Z", signed = true)}.toTable)
    let res = scanLedgerContinuityCertNode(fx.transport, ScanHead, "owner/repo")
    check res.isOk
    check res.get.isSome
    check res.get.get{"subjectId"}.getStr("") == ScanSubject
    check res.get.get{"headSha"}.getStr("") == ScanHead

  test "INV-13 duplicates adopt the latest createdAt cert (warn, not deny)":
    var fx = scanFixture({
      "blocaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa": scanCert(ScanSubject, ScanHead, "2026-09-01T00:00:00Z"),
      "blocbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb": scanCert(ScanSubject2, ScanHead, "2026-10-05T00:00:00Z")}.toTable)
    let res = scanLedgerContinuityCertNode(fx.transport, ScanHead, "owner/repo")
    check res.isOk
    check res.get.isSome
    check res.get.get{"subjectId"}.getStr("") == ScanSubject2

  test "no matching head → ok(none) — absence is a fact (predicate: NO_CERT)":
    var fx = scanFixture({
      "blodaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa": scanCert(ScanSubject, "3333333333333333333333333333333333333333", "2026-10-01T00:00:00Z")}.toTable)
    let res = scanLedgerContinuityCertNode(fx.transport, ScanHead, "owner/repo")
    check res.isOk
    check res.get.isNone

  test "download failure skips the cert (historical continue semantics)":
    let res = scanLedgerContinuityCertNode(brokenBlobFixture(), ScanHead, "owner/repo")
    check res.isOk
    check res.get.isNone

  test "present-but-invalid attestation on a matching cert → err (fail-closed)":
    var tampered = scanCert(ScanSubject, ScanHead, "2026-10-01T00:00:00Z", signed = true)
    tampered["createdAt"] = %"2020-01-01T00:00:00Z"  # post-sign tamper → signature invalid
    var fx = scanFixture({"blofeaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa": tampered}.toTable)
    let res = scanLedgerContinuityCertNode(fx.transport, ScanHead, "owner/repo")
    check res.isErr
    check res.error.contains("attestation signature invalid")

  test "empty ledger (absent ref) → ok(none)":
    let fetcher: JsonFetcher = proc(url: string): Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception].} =
      err("no reads expected")
    let tipper: LedgerTipFetcher = proc(repo: string): Result[string, string] {.raises: [CatchableError, OSError, Exception].} =
      ok("")
    let dummypost: JsonPoster = proc(url: string; body: string): Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception].} =
      err("fixture: post not used")
    let dummypatch: JsonPatcher = proc(url: string; body: string): Result[JsonNode, string] {.raises: [CatchableError, OSError, Exception].} =
      err("fixture: patch not used")
    let empty = LedgerTransport(fetch: fetcher, post: dummypost, patch: dummypatch, tip: tipper)
    let res = scanLedgerContinuityCertNode(empty, ScanHead, "owner/repo")
    check res.isOk
    check res.get.isNone

# ---------------------------------------------------------------------------
# ADR-0032 admission venue split — preflight is an explicit, NON-canonical
# opt-in: certRequired is suppressed only there, the machine line marks the
# venue, and preflight can never actuate a merge.
# ---------------------------------------------------------------------------

suite "ADR-0032 preflight — effectiveCertRequired + --preflight handling":
  test "canonical path keeps the certificate demand (fail-closed default unchanged)":
    check effectiveCertRequired(false) == CertRequired
    check effectiveCertRequired(false) == true

  test "explicit --preflight suppresses certRequired on the preflight venue only":
    check effectiveCertRequired(true) == false

  test "dry-run JSON marks the venue — canonical false / preflight true":
    let canonical = buildDryRunJson(42, "h", "b",
      MergeAdmissionOutcome(result: mergeGo, reasonCode: "GO", reason: "all green"),
      none(RotationAdjudication))
    check canonical["preflight"].getBool == false

    let preflight = buildDryRunJson(42, "h", "b",
      MergeAdmissionOutcome(result: mergeGo, reasonCode: "GO", reason: "all green"),
      none(RotationAdjudication), preflight = true)
    check preflight["preflight"].getBool == true

  test "--preflight + --apply is rejected outright — preflight never actuates (ADR-0032 (c))":
    check mergeCli(@["5", "--preflight", "--apply"]) == 1

# ---------------------------------------------------------------------------
# collectVaultCertFactsCore — the transport-injectable vault collector core
# (proof-required admission contract §1/§2.2, new I/O primitives ①+②).
# The live wrapper binds the GitHub contents API; these fixtures pin the
# verdict-relevant semantics: target set = changed ∩ active kernel ∩ manifest,
# per-target existence/identity facts, epoch sides from B-tree bytes vs the
# LOCAL file projection, and fail-closed reads (an error is never absence).
# ---------------------------------------------------------------------------

const VaultIrA = "c14243cdc6d5628d64cb11ff38a9b7cf5cd04a817c5ed28979cc1b0f28c24e39"
const VaultIrB = "93079fe23d613d467a95b3950f3100b89c4bf3806f3bc8ce56bad978d50acf0e"
const KernelApi = "src/core/orchestrator/orchestrator_api.nim"
const KernelTopo = "src/core/orchestrator/orchestrator_topology_worker.nim"
const KernelExempt = "src/core/sorter/sorter_core_index_table.nim"
const BaseShaFix = "base111111111111111111111111111111111111111"
const HeadShaFix = "head111111111111111111111111111111111111111"

proc localPolicyBytes(): string {.raises: [CatchableError, OSError].} =
  ## The LOCAL policy file bytes — served as the @B tree body so the epoch
  ## equality holds by construction; drift tests serve modified bytes.
  readFile("config/policy/merge_admission.json")

proc localScopeBytes(): string {.raises: [CatchableError, OSError].} =
  readFile("data/verification_scope.lock")

func scopeLockNode(kernel: seq[string]; exempt: seq[string]): JsonNode =
  %*{"schema_version": 3,
      "kernel_symbols": kernel,
      "kernel_exempt_symbols": exempt}

proc vaultFixture(scopeH: JsonNode; manifestH: JsonNode; certs: Table[string, JsonNode];
                  policyB: string = ""; scopeB: string = ""): VaultCertFetch {.raises: [CatchableError, OSError].} =
  ## Fixture transport: H serves the scope lock + manifest + cert map; B
  ## serves the given policy/scope BYTES (empty = the local file bytes —
  ## the epoch-equal construction). Missing cert path = none (404 fact).
  let policyBBytes = if policyB.len == 0: localPolicyBytes() else: policyB
  let scopeBBytes = if scopeB.len == 0: localScopeBytes() else: scopeB
  let policyNode = %*{"content": encode(policyBBytes)}
  let scopeBNode = %*{"content": encode(scopeBBytes)}
  let scopeHNode = %*{"content": encode($scopeH)}
  let manifestHNode = %*{"content": encode($manifestH)}
  let fetch: VaultCertFetch = proc(refSha: string; path: string): Result[Option[JsonNode], string]
      {.raises: [CatchableError, OSError, Exception].} =
    if refSha == BaseShaFix:
      if path == "config/policy/merge_admission.json": return ok(some(policyNode))
      if path == "data/verification_scope.lock": return ok(some(scopeBNode))
      return err("fixture: unexpected B path " & path)
    if refSha == HeadShaFix:
      if path == "data/verification_scope.lock": return ok(some(scopeHNode))
      if path == "src/verification/certificates/manifest.json": return ok(some(manifestHNode))
      if path.startsWith("src/verification/certificates/") and path.endsWith(".json"):
        let name = path[("src/verification/certificates/").len .. ^6]
        if certs.hasKey(name): return ok(some(%*{"content": encode($certs[name])}))
        return ok(none(JsonNode))
      return err("fixture: unexpected H path " & path)
    err("fixture: unexpected ref " & refSha)
  fetch

suite "collectVaultCertFactsCore — target set + identity + epoch (fixture transport)":
  let manifestH = %*{"entries": [
    {"modulePath": KernelApi, "functionName": "normalizeMaxWorkers", "irHash": VaultIrA},
    {"modulePath": KernelTopo, "functionName": "calcDynamicTimeoutCore", "irHash": VaultIrB}]}
  let goodCertA = %*{"irHash": VaultIrA, "modulePath": KernelApi,
    "functionName": "normalizeMaxWorkers"}
  let goodCertB = %*{"irHash": VaultIrB, "modulePath": KernelTopo,
    "functionName": "calcDynamicTimeoutCore"}
  let activeScope = scopeLockNode(
    @[KernelApi & "::normalizeMaxWorkers", KernelTopo & "::calcDynamicTimeoutCore",
      KernelExempt & "::hasVaultEntry"],
    @[KernelExempt & "::hasVaultEntry"])

  test "no changed files → ok(none) (recorded skip)":
    let res = collectVaultCertFactsCore(BaseShaFix, HeadShaFix, @[], vaultFixture(activeScope, manifestH, initTable[string, JsonNode]()))
    check res.isOk
    check res.get.isNone

  test "changed kernel module with present matching cert → bound fact, epoch equal":
    var certs = initTable[string, JsonNode]()
    certs[VaultIrA] = goodCertA
    let res = collectVaultCertFactsCore(BaseShaFix, HeadShaFix, @["docs/x.md", KernelApi],
      vaultFixture(activeScope, manifestH, certs))
    check res.isOk
    check res.get.isSome
    let fact = res.get.get
    check fact.targets.len == 1
    check fact.targets[0].modulePath == KernelApi
    check fact.targets[0].functionName == "normalizeMaxWorkers"
    check fact.targets[0].certPresent == true
    check fact.targets[0].irHashMatch == true
    check fact.policyEpochDigest == fact.currentPolicyDigest
    check fact.scopeEpochDigest == fact.currentScopeDigest

  test "cert absent at H → certPresent=false fact (predicate: NO_CERT)":
    let res = collectVaultCertFactsCore(BaseShaFix, HeadShaFix, @[KernelApi],
      vaultFixture(activeScope, manifestH, initTable[string, JsonNode]()))
    check res.isOk
    let fact = res.get.get
    check fact.targets.len == 1
    check fact.targets[0].certPresent == false
    check fact.targets[0].irHashMatch == false

  test "cert present but content irHash != manifest irHash → irHashMatch=false (predicate: SUBJECT_MISMATCH)":
    var certs = initTable[string, JsonNode]()
    certs[VaultIrA] = %*{"irHash": "deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef"}
    let res = collectVaultCertFactsCore(BaseShaFix, HeadShaFix, @[KernelApi],
      vaultFixture(activeScope, manifestH, certs))
    check res.isOk
    let fact = res.get.get
    check fact.targets[0].certPresent == true
    check fact.targets[0].irHashMatch == false

  test "exempt symbol excluded; non-kernel manifest entry excluded":
    # manifest entry for an EXEMPT symbol must not become a target even when
    # its module changes; a changed module with NO manifest entry is silent.
    let manifestH2 = %*{"entries": [
      {"modulePath": KernelExempt, "functionName": "hasVaultEntry", "irHash": VaultIrA}]}
    var certs = initTable[string, JsonNode]()
    certs[VaultIrA] = goodCertA
    let res = collectVaultCertFactsCore(BaseShaFix, HeadShaFix, @[KernelExempt, KernelApi],
      vaultFixture(activeScope, manifestH2, certs))
    check res.isOk
    check res.get.isNone  # exempt entry excluded; KernelApi has no manifest entry

  test "multiple targets sorted by (modulePath, functionName)":
    var certs = initTable[string, JsonNode]()
    certs[VaultIrA] = goodCertA
    certs[VaultIrB] = goodCertB
    let res = collectVaultCertFactsCore(BaseShaFix, HeadShaFix, @[KernelTopo, KernelApi],
      vaultFixture(activeScope, manifestH, certs))
    check res.isOk
    let fact = res.get.get
    check fact.targets.len == 2
    check fact.targets[0].modulePath == KernelApi
    check fact.targets[1].modulePath == KernelTopo

  test "certvault-v1 composite-keyed cert matches the manifest target (#1731)":
    let composite = certificateVaultKeyForTarget(VaultIrA, KernelApi, "normalizeMaxWorkers")
    let manifestKeyed = %*{"entries": [
      {"modulePath": KernelApi, "functionName": "normalizeMaxWorkers",
       "irHash": VaultIrA, "vaultKey": composite}]}
    let certMarked = %*{"irHash": VaultIrA, "modulePath": KernelApi,
      "functionName": "normalizeMaxWorkers",
      "certificateVaultContract": CertificateVaultKeyContractV1,
      "certificateVaultKey": composite}
    var certs = initTable[string, JsonNode]()
    certs[composite] = certMarked
    let res = collectVaultCertFactsCore(BaseShaFix, HeadShaFix, @[KernelApi],
      vaultFixture(activeScope, manifestKeyed, certs))
    check res.isOk
    let fact = res.get.get
    check fact.targets.len == 1
    check fact.targets[0].certPresent == true
    check fact.targets[0].irHashMatch == true

  test "two same-irHash targets resolve to their own composite files (#1731)":
    const SharedIr = "dfe915b0bd5ab6a1f4e50cd0eabca9b83f9644119e5974dc60d7cde6f1929516"
    let modA = "src/targets_a.rs"
    let fnA = "crate::targets::ALPHA"
    let modB = "src/targets_b.rs"
    let fnB = "crate::targets::BETA"
    let keyA = certificateVaultKeyForTarget(SharedIr, modA, fnA)
    let keyB = certificateVaultKeyForTarget(SharedIr, modB, fnB)
    let manifestShared = %*{"entries": [
      {"modulePath": modA, "functionName": fnA, "irHash": SharedIr, "vaultKey": keyA},
      {"modulePath": modB, "functionName": fnB, "irHash": SharedIr, "vaultKey": keyB}]}
    let certA = %*{"irHash": SharedIr, "modulePath": modA, "functionName": fnA,
      "certificateVaultContract": CertificateVaultKeyContractV1,
      "certificateVaultKey": keyA}
    let certB = %*{"irHash": SharedIr, "modulePath": modB, "functionName": fnB,
      "certificateVaultContract": CertificateVaultKeyContractV1,
      "certificateVaultKey": keyB}
    let scopeShared = scopeLockNode(@[modA & "::" & fnA, modB & "::" & fnB], @[])
    var certs = initTable[string, JsonNode]()
    certs[keyA] = certA
    certs[keyB] = certB
    # Both modules changed: two targets, each bound to its own cert body.
    let res = collectVaultCertFactsCore(BaseShaFix, HeadShaFix, @[modA, modB],
      vaultFixture(scopeShared, manifestShared, certs))
    check res.isOk
    let fact = res.get.get
    check fact.targets.len == 2
    check fact.targets[0].modulePath == modA
    check fact.targets[0].certPresent == true
    check fact.targets[0].irHashMatch == true
    check fact.targets[1].modulePath == modB
    check fact.targets[1].certPresent == true
    check fact.targets[1].irHashMatch == true

  test "cross-target substitution at a composite address fails closed (SUBJECT_MISMATCH) (#1731)":
    const SharedIr = "dfe915b0bd5ab6a1f4e50cd0eabca9b83f9644119e5974dc60d7cde6f1929516"
    let modA = "src/targets_a.rs"
    let fnA = "crate::targets::ALPHA"
    let modB = "src/targets_b.rs"
    let fnB = "crate::targets::BETA"
    let keyA = certificateVaultKeyForTarget(SharedIr, modA, fnA)
    let keyB = certificateVaultKeyForTarget(SharedIr, modB, fnB)
    let manifestShared = %*{"entries": [
      {"modulePath": modA, "functionName": fnA, "irHash": SharedIr, "vaultKey": keyA},
      {"modulePath": modB, "functionName": fnB, "irHash": SharedIr, "vaultKey": keyB}]}
    # Target A's body sits at target B's composite address (same irHash, wrong
    # target): must not bind to target B.
    let certA = %*{"irHash": SharedIr, "modulePath": modA, "functionName": fnA,
      "certificateVaultContract": CertificateVaultKeyContractV1,
      "certificateVaultKey": keyA}
    let scopeShared = scopeLockNode(@[modA & "::" & fnA, modB & "::" & fnB], @[])
    var certs = initTable[string, JsonNode]()
    certs[keyB] = certA
    let res = collectVaultCertFactsCore(BaseShaFix, HeadShaFix, @[modB],
      vaultFixture(scopeShared, manifestShared, certs))
    check res.isOk
    let fact = res.get.get
    check fact.targets.len == 1
    check fact.targets[0].certPresent == true
    check fact.targets[0].irHashMatch == false

  test "marker body under the legacy irHash name fails closed (#1731)":
    let compositeB = certificateVaultKeyForTarget(VaultIrB, KernelTopo,
      "calcDynamicTimeoutCore")
    var certs2 = initTable[string, JsonNode]()
    certs2[VaultIrB] = %*{"irHash": VaultIrB, "modulePath": KernelTopo,
      "functionName": "calcDynamicTimeoutCore",
      "certificateVaultContract": CertificateVaultKeyContractV1,
      "certificateVaultKey": compositeB}
    let res2 = collectVaultCertFactsCore(BaseShaFix, HeadShaFix, @[KernelTopo],
      vaultFixture(activeScope, %*{"entries": [
        {"modulePath": KernelTopo, "functionName": "calcDynamicTimeoutCore",
         "irHash": VaultIrB}]}, certs2))
    check res2.isOk
    let fact2 = res2.get.get
    check fact2.targets[0].certPresent == true
    check fact2.targets[0].irHashMatch == false

  test "legacy body (no marker) under legacy irHash name stays readable (dual-read, #1731)":
    var certs = initTable[string, JsonNode]()
    certs[VaultIrA] = goodCertA
    let res = collectVaultCertFactsCore(BaseShaFix, HeadShaFix, @[KernelApi],
      vaultFixture(activeScope, manifestH, certs))
    check res.isOk
    let fact = res.get.get
    check fact.targets[0].certPresent == true
    check fact.targets[0].irHashMatch == true

  test "policy@B drift → epoch inequality (predicate: POLICY_MISMATCH)":
    var certs = initTable[string, JsonNode]()
    certs[VaultIrA] = goodCertA
    let res = collectVaultCertFactsCore(BaseShaFix, HeadShaFix, @[KernelApi],
      vaultFixture(activeScope, manifestH, certs, policyB = localPolicyBytes() & "\n"))
    check res.isOk
    let fact = res.get.get
    check fact.policyEpochDigest != fact.currentPolicyDigest

  test "scope lock absent at H → err (run-level, never absence)":
    let fetch: VaultCertFetch = proc(refSha: string; path: string): Result[Option[JsonNode], string]
        {.raises: [CatchableError, OSError, Exception].} =
      ok(none(JsonNode))
    let res = collectVaultCertFactsCore(BaseShaFix, HeadShaFix, @[KernelApi], fetch)
    check res.isErr
    check res.error.contains("verification_scope.lock absent")

  test "cert read failure → err (fail-closed: an error is never a 404 fact)":
    let fetch: VaultCertFetch = proc(refSha: string; path: string): Result[Option[JsonNode], string]
        {.raises: [CatchableError, OSError, Exception].} =
      if refSha == HeadShaFix and path == "data/verification_scope.lock":
        return ok(some(%*{"content": encode($activeScope)}))
      if refSha == HeadShaFix and path == "src/verification/certificates/manifest.json":
        return ok(some(%*{"content": encode($manifestH)}))
      if refSha == BaseShaFix:
        return ok(some(%*{"content": encode(localPolicyBytes())}))
      err("fixture: transport down")
    let res = collectVaultCertFactsCore(BaseShaFix, HeadShaFix, @[KernelApi], fetch)
    check res.isErr
    check res.error.contains("vault cert read failed")

  test "parseActiveKernelSymbols: missing list / malformed entry → err":
    check parseActiveKernelSymbols(%*{"kernel_symbols": ["a::b"]}).isErr
    check parseActiveKernelSymbols(%*{"kernel_symbols": ["a::b"], "kernel_exempt_symbols": "nope"}).isErr
    check parseActiveKernelSymbols(%*{"kernel_symbols": [42], "kernel_exempt_symbols": []}).isErr
    let r = parseActiveKernelSymbols(scopeLockNode(@["a::b", "c::d"], @["c::d"]))
    check r.isOk
    check (not r.get.contains("c::d")) and r.get.contains("a::b")

  test "vaultManifestIndex: malformed entry → err; well-formed sorted":
    check vaultManifestIndex(%*{"entries": [{"modulePath": "a"}]}).isErr
    check vaultManifestIndex(%*{"entries": "nope"}).isErr
    let r = vaultManifestIndex(%*{"entries": [
      {"modulePath": "z.nim", "functionName": "b", "irHash": "i2"},
      {"modulePath": "a.nim", "functionName": "c", "irHash": "i1"},
      {"modulePath": "z.nim", "functionName": "a", "irHash": "i3"}]})
    check r.isOk
    check r.get.len == 3
    check r.get[0].modulePath == "a.nim"
    check r.get[1].functionName == "a"
    check r.get[2].irHash == "i2"

# ---------------------------------------------------------------------------
# Pass 2.75 (H2) — the single ④ POLICY DENY SITE, asserted at the verdict
# level (the judgment layer). 4-class contract (see adjudicateRotation /
# MergeAdmissible docstrings): policy deny @H2 · policy deny @ladder/passes ·
# upper fail-closed boundary · policy route exit-0 (TRUST_SURFACE_MODIFIED).
# ---------------------------------------------------------------------------

func tamperRotation(): RotationAdjudication {.raises: [].} =
  ## NORMAL-class subject with a tampered pin@H — the hole being closed.
  var s = initHashSet[string]()
  s.incl("100644 blob a1\tci/checker.mk")
  let evil = initHashSet[string]()
  adjudicateRotation(s, s, s, some(s), some(evil), @[RotationPinBPath])

suite "Pass 2.75 — H2 single ④ policy deny (verdict level)":
  test "NORMAL + ④-pass + isSome → GO (H2 silent — ordinary NORMAL is not denied)":
    var f = factsWith("h", goValidations)
    f.rotation = some(normalRotation())
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let o = MergeAdmissible(rec, "b")
    check o.result == mergeGo
    check dryRunExit(o) == 0

  test "NORMAL + ④-fail + isSome → DENY ROT_NEW_PIN, exit 1 (the repaired hole)":
    var f = factsWith("h", goValidations)
    f.rotation = some(tamperRotation())
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let o = MergeAdmissible(rec, "b")
    check o.result == mergeAborted
    check o.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(o) == 1

  test "trust-surface hit + ④-fail + isSome → DENY ROT_NEW_PIN (H2 outranks the exit-0 manual route)":
    var f = factsWith("h", goValidations)
    f.rotation = some(tamperRotation())
    f.trustSurfaceHits = @[TrustSurfaceHit(path: ".github/workflows/ci.yml",
                                           renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let o = MergeAdmissible(rec, "b")
    check o.result == mergeAborted
    check o.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(o) == 1

  test "ROTATION + ④-fail + ①-fail → DENY with the ladder-selected code (④ outranks ①: ROT_NEW_PIN)":
    # Precedence pin (Amendment F ladder: ③ → ④ → classification → ①): when
    # ④ AND ① both fail, the recorded reason is the LADDER's — the ④
    # annotation (step 3) is ABOVE the ① allowlist (step 5), so it is NOT
    # overwritten; Pass 2.75 (which runs before Pass 2.97) reuses it verbatim.
    # The RETIRED contract recorded ROT_ALLOWLIST here (old order ①→③→④);
    # the fixture pins ③ as holding (pinB == derivedB) so the ④-vs-①
    # selection is isolated.
    var s = initHashSet[string]()
    s.incl("100644 blob a1\tci/checker.mk")
    var h = initHashSet[string]()
    h.incl("100644 blob a1\tci/checker.mk")
    var extra = initHashSet[string]()
    extra.incl("100644 blob a1\tci/checker.mk")
    extra.incl("100644 blob b2\ttools/ci/derive_checker_closure.nim")
    let adj = adjudicateRotation(s, h, extra, some(h), some(initHashSet[string]()),
      @["src/not_in_allowlist.nim"])
    check adj.check.closureChange      # derivedM(extra) != derivedB(h) → ROTATION subject
    check adj.check.oldAnchorOk        # ③ holds — isolated from the selection
    check not adj.check.newAnchorOk    # ④ failed (pin@H ∅ != derived H)
    check not adj.check.allowlistOk    # ① failed too — but below ④ in the ladder
    check adj.qualification == rqNone  # a ladder condition failed (①)
    check adj.reasonCode == "ROT_NEW_PIN"  # the ④ annotation survives
    var f = factsWith("h", goValidations)
    f.rotation = some(adj)
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let o = MergeAdmissible(rec, "b")
    check o.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(o) == 1

  test "judge.source fingerprint is present and deterministic (SHA-256 of the judged source)":
    let j = buildDryRunJson(42, "h", "b",
      MergeAdmissionOutcome(result: mergeGo), some(normalRotation()))
    check j.hasKey("judge")
    check j["judge"].hasKey("source")
    check j["judge"]["source"].getStr.len == 64   # SHA-256 hex
    # Deterministic and bound to THIS source: the same bytes always hash alike.
    check j["judge"]["source"].getStr == judgeSourceFingerprint()

# ---------------------------------------------------------------------------
# VS-1 single-judgment refactor: the H2 (④ new anchor) judgment lives ONCE —
# newAnchorVerdict in core/policy/rotation_closure_facts — and BOTH the
# landing predicate (annotateNewAnchor fact annotation + the Pass 2.75 deny)
# and the rotation preflight checker (tools/ci/rotation_pin_anchor_check.nim)
# consume that one compiled implementation. The suites below pin (a) the
# exact semantics + reason strings and (b) the drift-proof invariant:
# checker exit==0 ⇔ adjudicateRotation(...).check.newAnchorOk.
# ---------------------------------------------------------------------------

proc pinDocText(keyPresent: bool; lines: HashSet[string]): string =
  ## Serialize a trusted_writer_set document from a line-set — the JSON the
  ## shared pinClosureLineSet parses back.
  var doc = %*{"schema": 1}
  if keyPresent:
    var entries = newJObject()
    for ln in lines:
      let i = ln.rfind('\t')
      let triple = ln[0 ..< i].split(' ')
      entries[closurePathFromLine(ln)] =
        %*{"mode": triple[0], "type": triple[1], "sha": triple[2]}
    doc[RotationPinKey] = entries
  $doc

proc derivedText(lines: HashSet[string]): string =
  var parts: seq[string]
  for ln in lines:
    parts.add(ln)
  parts.join("\n")

proc checkerVerdict(h, b, m: HashSet[string];
                    pinBKeys, pinHKeys: Option[HashSet[string]];
                    changed: seq[string]):
    tuple[adj: RotationAdjudication, outcome: CheckOutcome] =
  ## One fixture row judged by BOTH consumers: the landing adjudication and
  ## the preflight checker's text-level core.
  let adj = adjudicateRotation(h, b, m, pinBKeys, pinHKeys, changed)
  let outcome = evaluatePinAnchorTexts(
    derivedText(h),
    if pinHKeys.isSome: pinDocText(true, pinHKeys.get)
    else: pinDocText(false, initHashSet[string]()),
    if pinBKeys.isSome: pinDocText(true, pinBKeys.get)
    else: pinDocText(false, initHashSet[string]()))
  (adj, outcome)

suite "newAnchorVerdict — the H2 (④) condition, exact semantics + reason strings":
  test "pin@H == derived(H) → ok, empty annotation":
    let h = lineSet("100644 blob a1\tci/checker.mk")
    let v = newAnchorVerdict(h, some(h), some(h))
    check v.ok
    check v.code == ""
    check v.reason == ""

  test "pin@H line-set mismatch → ROT_NEW_PIN (pin@B present)":
    let d = lineSet("100644 blob a1\tci/checker.mk")
    let p = lineSet("100644 blob ZZ\tci/checker.mk")
    let v = newAnchorVerdict(d, some(p), some(d))
    check not v.ok
    check v.code == "ROT_NEW_PIN"
    check v.reason == "pin anchor invalid: line-set(pin@H) != set(derived H) — " &
      "the pin must anchor exactly H (fail-closed)"

  test "pin@H key absent + pin@B key absent → ROT_GENESIS_INVALID":
    let d = lineSet("100644 blob a1\tci/checker.mk")
    let v = newAnchorVerdict(d, none(HashSet[string]), none(HashSet[string]))
    check not v.ok
    check v.code == "ROT_GENESIS_INVALID"
    check v.reason == "genesis pin anchor invalid: pin@H missing or line-set(pin@H) != set(derived H) — " &
      "the one-time genesis exception cannot be established (fail-closed)"

  test "genesis is decided by pin@B alone: pin@H absent + pin@B present → ROT_NEW_PIN":
    let d = lineSet("100644 blob a1\tci/checker.mk")
    let v = newAnchorVerdict(d, none(HashSet[string]), some(d))
    check not v.ok
    check v.code == "ROT_NEW_PIN"

suite "checker↔predicate equivalence — checker exit==0 ⇔ check.newAnchorOk (VS-1)":
  test "NORMAL, ④ holds → both PASS":
    let h = lineSet("100644 blob a1\tci/checker.mk")
    let (adj, outcome) = checkerVerdict(h, h, h, some(h), some(h), @[])
    check adj.qualification == rqNormal
    check adj.check.newAnchorOk
    check outcome.exitCode == ExitPass
    check (outcome.exitCode == ExitPass) == adj.check.newAnchorOk

  test "ROTATION, ④ holds → both PASS":
    let h = lineSet("100644 blob a1\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim")
    let b = lineSet("100644 blob a1\tci/checker.mk")
    # changed = a pin@B closure-member path → ① holds → the ROTATION class
    # survives the ladder (tools/ci/derive_checker_closure.nim is NOT an A2
    # companion — the earlier draft of this row denied on ①, rqNone).
    let (adj, outcome) = checkerVerdict(h, b, h, some(b), some(h), @["ci/checker.mk"])
    check adj.qualification == rqRotation
    check adj.check.newAnchorOk
    check outcome.exitCode == ExitPass
    check (outcome.exitCode == ExitPass) == adj.check.newAnchorOk

  test "NORMAL, ④ fails (content tamper) → both FAIL ROT_NEW_PIN":
    let h = lineSet("100644 blob a1\tci/checker.mk")
    let tampered = lineSet("100644 blob ZZ\tci/checker.mk")
    let (adj, outcome) = checkerVerdict(h, h, h, some(h), some(tampered), @[])
    check not adj.check.newAnchorOk
    check adj.reasonCode == "ROT_NEW_PIN"
    check outcome.exitCode == ExitH2Fail
    check outcome.line.contains("H2 FAIL code=ROT_NEW_PIN")
    check outcome.line.contains(
      "reason=pin anchor invalid: line-set(pin@H) != set(derived H)")

  test "ROTATION, ④ fails → both FAIL ROT_NEW_PIN":
    let h = lineSet("100644 blob a1\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim")
    let b = lineSet("100644 blob a1\tci/checker.mk")
    let tampered = lineSet("100644 blob a1\tci/checker.mk",
                           "100644 blob ZZ\ttools/ci/derive_checker_closure.nim")
    let (adj, outcome) = checkerVerdict(h, b, h, some(b), some(tampered),
                                        @["ci/checker.mk"])
    check adj.qualification == rqRotation
    check not adj.check.newAnchorOk
    check outcome.exitCode == ExitH2Fail
    check outcome.line.contains("H2 FAIL code=ROT_NEW_PIN")
    check (outcome.exitCode == ExitPass) == adj.check.newAnchorOk

  test "genesis pin@B + anchored pin@H → ④ holds → both PASS":
    let h = lineSet("100644 blob a1\tci/checker.mk")
    let (adj, outcome) = checkerVerdict(h, h, h, none(HashSet[string]), some(h), @[])
    check adj.check.genesis
    check adj.check.newAnchorOk
    check outcome.exitCode == ExitPass
    check (outcome.exitCode == ExitPass) == adj.check.newAnchorOk

  test "genesis pin@B + pin@H absent → both FAIL ROT_GENESIS_INVALID":
    let h = lineSet("100644 blob a1\tci/checker.mk")
    let (adj, outcome) = checkerVerdict(h, h, h, none(HashSet[string]),
                                        none(HashSet[string]), @[])
    check adj.check.genesis
    check not adj.check.newAnchorOk
    check adj.reasonCode == "ROT_GENESIS_INVALID"
    check outcome.exitCode == ExitH2Fail
    check outcome.line.contains("H2 FAIL code=ROT_GENESIS_INVALID")
    check (outcome.exitCode == ExitPass) == adj.check.newAnchorOk

  test "③ deny row: the checker judges H2 ONLY — exit==0 ⇔ newAnchorOk, ROT_OLD_PIN stays the landing ladder's":
    let h = lineSet("100644 blob a1\tci/checker.mk")
    let driftedB = lineSet("100644 blob DR\tci/checker.mk")
    let (adj, outcome) = checkerVerdict(h, h, h, some(driftedB), some(h), @[])
    check not adj.check.oldAnchorOk
    check adj.qualification == rqNone
    check adj.reasonCode == "ROT_OLD_PIN"   # ③ overwrote the ④ annotation
    check adj.check.newAnchorOk             # ④ is an every-path FACT
    check outcome.exitCode == ExitPass      # H2 holds — the checker never denies ③
    check (outcome.exitCode == ExitPass) == adj.check.newAnchorOk

# ---------------------------------------------------------------------------
# RequiredWorkflowIds — the v1.19.0 path-identity binding (hybrid authority
# rotation): the mirror binds (job, workflowPath); the numeric workflow id is
# an observed-at record in the policy SSOT, never a binding here.
# ---------------------------------------------------------------------------
suite "RequiredWorkflowIds — the v1.19.0 path-identity mirror":
  test "every binding is a (job, workflowPath) pair with a workflow file path":
    check RequiredWorkflowIds.len == 5
    for b in RequiredWorkflowIds:
      check b.jobName.len > 0
      check b.workflowPath.startsWith(".github/workflows/")
      check b.workflowPath.endsWith(".yml")
  test "the jobs are exactly the repo-native required contexts":
    var jobs: seq[string] = @[]
    for b in RequiredWorkflowIds:
      jobs.add(b.jobName)
    jobs.sort()
    check jobs == @["bsec-integrity", "generation-acceptance",
                    "publication-integrity", "readiness-verdict",
                    "verify-trusted-writer-set"]
  test "no numeric workflow id remains as a binding (ids are observed-at records)":
    for b in RequiredWorkflowIds:
      check b.workflowPath != "381835906"
      check b.workflowPath != "389486255"
      check b.workflowPath != "392117427"
      check b.workflowPath != "392498537"

# ---------------------------------------------------------------------------
# ADR-0042 split layout — the digest is part of the ④ new-anchor fact and the
# derived closure document is an allowlisted rotation companion.
# ---------------------------------------------------------------------------

suite "adjudicateRotation — split pathSetDigest (ADR-0042)":
  test "digest mismatch → ROT_NEW_PIN annotation, newAnchorOk=false":
    let b = lineSet("100644 blob a1\tci/checker.mk")
    let adj = adjudicateRotation(b, b, b, some(b), some(b), @[],
                                 pinHDigestOk = false,
                                 pinHDigestReason = "pathSetDigest does not match the closure path set")
    check adj.qualification == rqNormal
    check adj.reasonCode == "ROT_NEW_PIN"
    check not adj.check.newAnchorOk
    check adj.reason.contains("pathSetDigest")

  test "config/trusted_checker_closure.json is an allowlisted rotation path":
    let b = lineSet("100644 blob a1\tci/checker.mk")
    check rotationAllowlistOk(RotationClosurePath, some(b))
    check rotationAllowlistOk(RotationPinBPath, some(b))
    check not rotationAllowlistOk("src/cli/merge_cli.nim", some(b))

  test "validClosurePath rejects control characters (tab line-format boundary)":
    check validClosurePath("src/cli/merge_cli.nim")
    check validClosurePath("tools/ci/derive_checker_closure.nim")
    check not validClosurePath("src/tab\tname.nim")
    check not validClosurePath("src/newline\nname.nim")
    check not validClosurePath("src/cr\rname.nim")
    check not validClosurePath("/absolute.nim")
    check not validClosurePath("../escape.nim")
    check not validClosurePath("a//b.nim")

  test "split layout declared without closure records fails closed (never genesis)":
    let pin = parseJson("{\"pathSetDigest\":\"" & RotationPathSetDigestDomain &
      ":" & repeat('a', 64) & "\"}")
    let resolved = resolvePinClosure(pin, nil)
    check resolved.isErr
    check resolved.error.contains("closure records are absent")

  test "closure document schemaVersion is required and known":
    check closureDocSchemaOk(parseJson(
      "{\"schemaVersion\":\"" & RotationClosureSchemaVersion & "\"}")).isOk
    check closureDocSchemaOk(parseJson("{\"schemaVersion\":\"v0\"}")).isErr
    check closureDocSchemaOk(parseJson("{}")).isErr

suite "adjudicateRotation - #456 gate closure membership (mutation proof)":
  test "PRE-#456 model: editing a NON-member debt gate is closure-invisible -> NORMAL (the gap)":
    # Before #456 seeded a gate path into
    # SeedMembers it was NOT a closure member: a PR weakening it changed zero
    # members of the derived closure, so the candidate delta classified NORMAL
    # and the weakening landed without rotation authorization. This models that
    # pre-seed state (debt gate absent from every derived set).
    let b = lineSet("100644 blob a1\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim")
    let pinB = some(b)
    let adj = adjudicateRotation(b, b, b, pinB, some(b),
      @["src/gate/runners/decision_binding_gate.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "POST-#456 model: editing the SEEDED debt gate shifts derived(M) -> ROTATION (the fix)":
    # After seeding, the debt gate IS a closure member: a PR that weakens it
    # changes its closure sha in derived(M), making the candidate delta
    # non-zero. Classification is ROTATION (never a silent NORMAL), and since
    # the path is an existing member the rotation allowlist accepts it.
    let b = lineSet("100644 blob a1\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim",
                    "100644 blob d1\tsrc/gate/runners/decision_binding_gate.nim")
    let m = lineSet("100644 blob a1\tci/checker.mk",
                    "100644 blob b2\ttools/ci/derive_checker_closure.nim",
                    "100644 blob d2\tsrc/gate/runners/decision_binding_gate.nim")
    let pinB = some(b)
    let pinH = some(m)
    let adj = adjudicateRotation(m, b, m, pinB, pinH,
      @["src/gate/runners/decision_binding_gate.nim"])
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check not adj.check.genesis
    check adj.reasonCode.len == 0


suite "adjudicateRotation -- Amendment A20 rotation companion (Phase 1b reuse hydration)":
  # PR-B's locally enumerated delta: 15 existing closure members, the rotation
  # pin, the A6 generated registry, four already-allowed companions, the A20
  # prereg, and six test companions outside the closure. A20 registers the
  # prereg plus the six tests and nothing else.
  func a20Pin(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a20b01\tsrc/cli/axiom_engine.nim",
      "100644 blob a20b02\tsrc/cli/wf_render.nim",
      "100644 blob a20b03\tsrc/core/orchestrator/orchestrator_report_types.nim",
      "100644 blob a20b04\tsrc/core/orchestrator/orchestrator_vault.nim",
      "100644 blob a20b05\tsrc/core/types/function_verification_summary.nim",
      "100644 blob a20b06\tsrc/verification/accounting/execution_context.nim",
      "100644 blob a20b07\tsrc/verification/accounting/run_accounting.nim",
      "100644 blob a20b08\tsrc/verification/batch_uap/certificate_hydration_runner.nim",
      "100644 blob a20b09\tsrc/verification/batch_uap/loop_depth_scheduler.nim",
      "100644 blob a20b10\tsrc/verification/batch_uap/loop_driver.nim",
      "100644 blob a20b11\tsrc/verification/cert_writer.nim",
      "100644 blob a20b12\tsrc/verification/certificate_hydration.nim",
      "100644 blob a20b13\tsrc/verification/certificate_identity.nim",
      "100644 blob a20b14\tsrc/verification/obligation/identity.nim",
      "100644 blob a20b15\tsrc/verification/verified_set_hydration.nim",
      "100644 blob a20b16\tsrc/cli/merge_cli.nim")
  func a20PinH(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a20h01\tsrc/cli/axiom_engine.nim",
      "100644 blob a20h02\tsrc/cli/wf_render.nim",
      "100644 blob a20h03\tsrc/core/orchestrator/orchestrator_report_types.nim",
      "100644 blob a20h04\tsrc/core/orchestrator/orchestrator_vault.nim",
      "100644 blob a20h05\tsrc/core/types/function_verification_summary.nim",
      "100644 blob a20h06\tsrc/verification/accounting/execution_context.nim",
      "100644 blob a20h07\tsrc/verification/accounting/run_accounting.nim",
      "100644 blob a20h08\tsrc/verification/batch_uap/certificate_hydration_runner.nim",
      "100644 blob a20h09\tsrc/verification/batch_uap/loop_depth_scheduler.nim",
      "100644 blob a20h10\tsrc/verification/batch_uap/loop_driver.nim",
      "100644 blob a20h11\tsrc/verification/cert_writer.nim",
      "100644 blob a20h12\tsrc/verification/certificate_hydration.nim",
      "100644 blob a20h13\tsrc/verification/certificate_identity.nim",
      "100644 blob a20h14\tsrc/verification/obligation/identity.nim",
      "100644 blob a20h15\tsrc/verification/verified_set_hydration.nim",
      "100644 blob a20h16\tsrc/cli/merge_cli.nim")

  let a20Delta = @[
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/evidence/rotation_allowlist_phase1b_prereg_2026-12-11.md",
    "docs/spec/workunit_fingerprint_cas_contract.md",
    "src/cli/axiom_engine.nim",
    "src/cli/merge_cli.nim",
    "src/cli/wf_render.nim",
    "src/core/orchestrator/orchestrator_report_types.nim",
    "src/core/orchestrator/orchestrator_vault.nim",
    "src/core/types/function_verification_summary.nim",
    "src/generated/build_metadata.json",
    "src/generated/type_registry_metadata.json",
    "src/verification/accounting/execution_context.nim",
    "src/verification/accounting/run_accounting.nim",
    "src/verification/batch_uap/certificate_hydration_runner.nim",
    "src/verification/batch_uap/loop_depth_scheduler.nim",
    "src/verification/batch_uap/loop_driver.nim",
    "src/verification/cert_writer.nim",
    "src/verification/certificate_hydration.nim",
    "src/verification/certificate_identity.nim",
    "src/verification/obligation/identity.nim",
    "src/verification/verified_set_hydration.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/gateway/authoritative_hydration_integration_test.nim",
    "tests/gateway/certificate_hydration_integration_test.nim",
    "tests/gateway/certificate_hydration_test.nim",
    "tests/gateway/verified_set_hydration_test.nim",
    "tests/unit/cert_reconcile_test.nim",
    "tests/unit/phase_x10_accounting_test.nim",
    "tests/unit/test_verifier_build_identity.nim",
    "tests/unit/work_unit_identity_test.nim"]

  test "PR-B's local candidate delta (31 paths) -> ROTATION (allowlist OK)":
    let b = a20Pin()
    let h = a20PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a20Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A20's own amendment delta -> ROTATION (allowlist OK)":
    let b = a20Pin()
    let h = a20PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["config/trusted_checker_closure.json",
        "docs/adr/0025-gateway-landing-authority.md",
        "docs/evidence/rotation_allowlist_phase1b_prereg_2026-12-11.md",
        "src/cli/merge_cli.nim",
        "src/generated/type_registry_metadata.json",
        "tests/cli/test_merge_cli.nim"])
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A20 admits enumerated paths only -- unregistered siblings stay ROT_ALLOWLIST":
    let b = a20Pin()
    let h = a20PinH()
    for sibling in @[
      "docs/evidence/rotation_allowlist_phase1b_other.md",
      "tests/gateway/verified_set_hydration_test_extra.nim",
      "tests/unit/cert_reconcile_test_extra.nim"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/verification/verified_set_hydration.nim", sibling])
      check adj.qualification == rqNone
      check adj.reasonCode == "ROT_ALLOWLIST"
      check not adj.check.allowlistOk

  test "A20 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a20Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["tests/gateway/certificate_hydration_test.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A20 leaves (4) untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a20Pin()
    let h = a20PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a20Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk
    check not stale.check.newAnchorOk
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a20Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation -- Amendment A21 rotation companion (PR-C subject binding)":
  # PR-C's locally enumerated delta: five existing closure members, the rotation
  # pin, the A6 generated registry, four already-allowed companions, the A21
  # prereg, and three test companions outside the closure. A21 registers the
  # prereg, the design-doc denominator correction, and the two tests.
  func a21Pin(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a21b01\tsrc/cli/axiom_engine.nim",
      "100644 blob a21b02\tsrc/cli/merge_cli.nim",
      "100644 blob a21b03\tsrc/cli/report_cli.nim",
      "100644 blob a21b04\tsrc/verification/accounting/execution_context.nim",
      "100644 blob a21b05\tsrc/verification/report_engine.nim")
  func a21PinH(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a21h01\tsrc/cli/axiom_engine.nim",
      "100644 blob a21h02\tsrc/cli/merge_cli.nim",
      "100644 blob a21h03\tsrc/cli/report_cli.nim",
      "100644 blob a21h04\tsrc/verification/accounting/execution_context.nim",
      "100644 blob a21h05\tsrc/verification/report_engine.nim")

  let a21Delta = @[
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/evidence/rotation_allowlist_c1_prereg_2026-12-11.md",
    "docs/spec/697_cache_recovery_design.md",
    "src/cli/axiom_engine.nim",
    "src/cli/merge_cli.nim",
    "src/cli/report_cli.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/accounting/execution_context.nim",
    "src/verification/report_engine.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/unit/report_engine_test.nim",
    "tests/unit/test_bug_attribution_display.nim",
    "tests/unit/test_certificate_lifecycle_v3_test.nim",
    "tests/unit/work_unit_identity_test.nim"]

  test "PR-C's local candidate delta (15 paths) -> ROTATION (allowlist OK)":
    let b = a21Pin()
    let h = a21PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a21Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A21's own amendment delta -> ROTATION (allowlist OK)":
    let b = a21Pin()
    let h = a21PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["config/trusted_checker_closure.json",
        "docs/adr/0025-gateway-landing-authority.md",
        "docs/evidence/rotation_allowlist_c1_prereg_2026-12-11.md",
        "docs/spec/697_cache_recovery_design.md",
        "src/cli/merge_cli.nim",
        "tests/cli/test_merge_cli.nim",
        "tests/unit/test_bug_attribution_display.nim",
        "tests/unit/test_certificate_lifecycle_v3_test.nim"])
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A21 admits enumerated paths only -- unregistered siblings stay ROT_ALLOWLIST":
    let b = a21Pin()
    let h = a21PinH()
    for sibling in @[
      "docs/evidence/rotation_allowlist_c1_other.md",
      "docs/spec/697_cache_recovery_design_extra.md",
      "tests/unit/test_bug_attribution_display_extra.nim"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/cli/axiom_engine.nim", sibling])
      check adj.qualification == rqNone
      check adj.reasonCode == "ROT_ALLOWLIST"
      check not adj.check.allowlistOk

  test "A21 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a21Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["tests/unit/test_bug_attribution_display.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A21 leaves (4) untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a21Pin()
    let h = a21PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a21Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk
    check not stale.check.newAnchorOk
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a21Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation -- Amendment A22 rotation companion (C1b subject admission)":
  # C1b's locally enumerated delta: four existing closure members (including the
  # new VDA precondition), the rotation pin, the A6 generated registry, the A7
  # report-engine test, the A2 merge test, and two A22 companion docs.
  func a22Pin(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a22b01\tsrc/cli/axiom_engine.nim",
      "100644 blob a22b02\tsrc/cli/merge_cli.nim",
      "100644 blob a22b03\tsrc/cli/report_cli.nim",
      "100644 blob a22b04\tsrc/verification/obligation/verification_decision_authority.nim",
      "100644 blob a22b05\tsrc/verification/report_engine.nim")
  func a22PinH(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a22h01\tsrc/cli/axiom_engine.nim",
      "100644 blob a22h02\tsrc/cli/merge_cli.nim",
      "100644 blob a22h03\tsrc/cli/report_cli.nim",
      "100644 blob a22h04\tsrc/verification/obligation/verification_decision_authority.nim",
      "100644 blob a22h05\tsrc/verification/report_engine.nim")

  let a22Delta = @[
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/evidence/rotation_allowlist_c1b_prereg_2026-12-12.md",
    "docs/spec/execution_accounting_contract.md",
    "src/cli/axiom_engine.nim",
    "src/cli/merge_cli.nim",
    "src/cli/report_cli.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/obligation/verification_decision_authority.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/unit/report_engine_test.nim"]

  test "C1b's local candidate delta (11 paths) -> ROTATION (allowlist OK)":
    let b = a22Pin()
    let h = a22PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a22Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A22's own amendment delta -> ROTATION (allowlist OK)":
    let b = a22Pin()
    let h = a22PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      @["config/trusted_checker_closure.json",
        "docs/adr/0025-gateway-landing-authority.md",
        "docs/evidence/rotation_allowlist_c1b_prereg_2026-12-12.md",
        "docs/spec/execution_accounting_contract.md",
        "src/cli/merge_cli.nim",
        "tests/cli/test_merge_cli.nim"])
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A22 admits enumerated paths only -- unregistered siblings stay ROT_ALLOWLIST":
    let b = a22Pin()
    let h = a22PinH()
    for sibling in @[
      "docs/evidence/rotation_allowlist_c1b_other.md",
      "docs/spec/execution_accounting_contract_extra.md",
      "tests/unit/report_engine_extra.nim"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/cli/axiom_engine.nim", sibling])
      check adj.qualification == rqNone
      check adj.reasonCode == "ROT_ALLOWLIST"
      check not adj.check.allowlistOk

  test "A22 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a22Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["docs/spec/execution_accounting_contract.md"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A22 leaves (4) untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a22Pin()
    let h = a22PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a22Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk
    check not stale.check.newAnchorOk
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a22Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation -- Amendment A23 rotation companion (ckIfStmt tail wire)":
  # #1214's locally enumerated delta: the wire codec and merge_cli closure
  # members, the rotation pin, the A6 generated registry, the workflow/baseline
  # companions, the Lean extractor, the wire test, the contract addendum, and
  # the A23 preregistration evidence.
  func a23Pin(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a23b01\tsrc/cli/merge_cli.nim",
      "100644 blob a23b02\tsrc/verification/ast_wire.nim")
  func a23PinH(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a23h01\tsrc/cli/merge_cli.nim",
      "100644 blob a23h02\tsrc/verification/ast_wire.nim")

  let a23Delta = @[
    ".github/workflows/axiom-operational-slice.yml",
    "config/trusted_checker_closure.json",
    "data/proof_ratchet_baseline.json",
    "docs/evidence/rotation_allowlist_ckifstmt_wire_prereg_2026-12-12.md",
    "docs/spec/certification_continuity_contract.md",
    "proofs/IR/ReferenceExtractor.lean",
    "src/cli/merge_cli.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/ast_wire.nim",
    "tests/verification/test_extraction_agreement.nim"]

  test "#1214's local candidate delta (10 paths) -> ROTATION (allowlist OK)":
    let b = a23Pin()
    let h = a23PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a23Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A23's own amendment delta -> ROTATION (allowlist OK)":
    let b = a23Pin()
    let h = a23PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      a23Delta & @["docs/adr/0025-gateway-landing-authority.md",
        "tests/cli/test_merge_cli.nim"])
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A23 admits enumerated paths only -- unregistered siblings stay ROT_ALLOWLIST":
    let b = a23Pin()
    let h = a23PinH()
    for sibling in @[
      ".github/workflows/axiom-operational-slice-other.yml",
      "data/proof_ratchet_baseline_extra.json",
      "docs/evidence/rotation_allowlist_ckifstmt_wire_other.md",
      "docs/spec/certification_continuity_contract_extra.md",
      "proofs/IR/ReferenceExtractorExtra.lean",
      "tests/verification/test_extraction_agreement_extra.nim"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/verification/ast_wire.nim", sibling])
      check adj.qualification == rqNone
      check adj.reasonCode == "ROT_ALLOWLIST"
      check not adj.check.allowlistOk

  test "A23 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a23Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["docs/evidence/rotation_allowlist_ckifstmt_wire_prereg_2026-12-12.md"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A23 leaves (4) untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a23Pin()
    let h = a23PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a23Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk
    check not stale.check.newAnchorOk
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a23Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation -- Amendment A24 rotation companion (calc timeout kernel constants)":
  # #696's locally enumerated delta: the six changed trusted-closure members,
  # the rotation pin, the A6 generated registry, the A23 workflow/baseline
  # companions, the obligation-semantics contract, the three unit/differential
  # tests, and the A24 preregistration evidence.
  func a24Pin(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a24c01\tsrc/cli/merge_cli.nim",
      "100644 blob a24c02\tsrc/core/orchestrator/orchestrator_topology_worker.nim",
      "100644 blob a24c03\tsrc/core/trusted/ast_to_ir.nim",
      "100644 blob a24c04\tsrc/core/trusted/axiom_pragmas_macros.nim",
      "100644 blob a24c05\tsrc/core/trusted/private/ir_to_smt_chunk3.nim",
      "100644 blob a24c06\tsrc/core/utils/constants.nim")
  func a24PinH(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a24h01\tsrc/cli/merge_cli.nim",
      "100644 blob a24h02\tsrc/core/orchestrator/orchestrator_topology_worker.nim",
      "100644 blob a24h03\tsrc/core/trusted/ast_to_ir.nim",
      "100644 blob a24h04\tsrc/core/trusted/axiom_pragmas_macros.nim",
      "100644 blob a24h05\tsrc/core/trusted/private/ir_to_smt_chunk3.nim",
      "100644 blob a24h06\tsrc/core/utils/constants.nim")

  let a24Delta = @[
    ".github/workflows/axiom-operational-slice.yml",
    "config/trusted_checker_closure.json",
    "data/proof_ratchet_baseline.json",
    "docs/evidence/rotation_allowlist_calc_timeout_kernel_const_prereg_2026-12-12.md",
    "docs/spec/obligation_semantics.md",
    "src/cli/merge_cli.nim",
    "src/core/orchestrator/orchestrator_topology_worker.nim",
    "src/core/trusted/ast_to_ir.nim",
    "src/core/trusted/axiom_pragmas_macros.nim",
    "src/core/trusted/private/ir_to_smt_chunk3.nim",
    "src/core/utils/constants.nim",
    "src/generated/type_registry_metadata.json",
    "tests/trusted/test_ir_to_smt.nim",
    "tests/unit/kernel_const_resolution_test.nim",
    "tests/unit/orchestrator_timeout_overflow_test.nim"]

  test "#696's local candidate delta (15 paths) -> ROTATION (allowlist OK)":
    let b = a24Pin()
    let h = a24PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a24Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A24's own amendment delta -> ROTATION (allowlist OK)":
    let b = a24Pin()
    let h = a24PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      a24Delta & @["docs/adr/0025-gateway-landing-authority.md",
        "tests/cli/test_merge_cli.nim"])
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A24 admits enumerated paths only -- unregistered siblings stay ROT_ALLOWLIST":
    let b = a24Pin()
    let h = a24PinH()
    for sibling in @[
      "docs/evidence/rotation_allowlist_calc_timeout_kernel_const_other.md",
      "docs/spec/obligation_semantics_extra.md",
      "tests/trusted/test_ir_to_smt_extra.nim",
      "tests/unit/kernel_const_resolution_test_extra.nim",
      "tests/unit/orchestrator_timeout_overflow_test_extra.nim"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/core/trusted/ast_to_ir.nim", sibling])
      check adj.qualification == rqNone
      check adj.reasonCode == "ROT_ALLOWLIST"
      check not adj.check.allowlistOk

  test "A24 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a24Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["docs/evidence/rotation_allowlist_calc_timeout_kernel_const_prereg_2026-12-12.md"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A24 leaves (4) untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a24Pin()
    let h = a24PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a24Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk
    check not stale.check.newAnchorOk
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a24Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation -- Amendment A25 rotation companion (VKD recovery)":
  # PR-E1's locally enumerated delta: the vkd CLI and merge_cli closure
  # members, the A6 generated registry, the Makefile test-unit registration,
  # the recovery contract test, and the A25 preregistration evidence.
  func a25Pin(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a25b01\tsrc/cli/merge_cli.nim",
      "100644 blob a25b02\tsrc/cli/vkd_sync_cli.nim")
  func a25PinH(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a25h01\tsrc/cli/merge_cli.nim",
      "100644 blob a25h02\tsrc/cli/vkd_sync_cli.nim")

  let a25Delta = @[
    "Makefile",
    "config/trusted_checker_closure.json",
    "docs/evidence/rotation_allowlist_vkd_recovery_prereg_2026-12-12.md",
    "docs/spec/697_cache_recovery_design.md",
    "src/cli/merge_cli.nim",
    "src/cli/vkd_sync_cli.nim",
    "src/generated/type_registry_metadata.json",
    "tests/cli/test_vkd_recover.nim"]

  test "PR-E1's local candidate delta (8 paths) -> ROTATION (allowlist OK)":
    let b = a25Pin()
    let h = a25PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a25Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A25's own amendment delta -> ROTATION (allowlist OK)":
    let b = a25Pin()
    let h = a25PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      a25Delta & @["docs/adr/0025-gateway-landing-authority.md",
        "tests/cli/test_merge_cli.nim"])
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A25's three companions qualify individually":
    let b = a25Pin()
    let h = a25PinH()
    for companion in @[
      "docs/evidence/rotation_allowlist_vkd_recovery_prereg_2026-12-12.md",
      "docs/spec/697_cache_recovery_design.md",
      "tests/cli/test_vkd_recover.nim"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/cli/vkd_sync_cli.nim", companion])
      check adj.qualification == rqRotation
      check adj.check.allowlistOk
      check adj.reasonCode.len == 0

  test "A25 admits enumerated paths only -- unregistered siblings stay ROT_ALLOWLIST":
    let b = a25Pin()
    let h = a25PinH()
    for sibling in @[
      "docs/evidence/rotation_allowlist_vkd_recovery_other.md",
      "src/cli/vkd_recovery_cli.nim",
      "tests/cli/test_vkd_recover_extra.nim"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/cli/vkd_sync_cli.nim", sibling])
      check adj.qualification == rqNone
      check adj.reasonCode == "ROT_ALLOWLIST"
      check not adj.check.allowlistOk

  test "A25 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a25Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["docs/evidence/rotation_allowlist_vkd_recovery_prereg_2026-12-12.md"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A25 leaves (4) untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a25Pin()
    let h = a25PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a25Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk
    check not stale.check.newAnchorOk
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a25Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation -- Amendment A26 rotation companion (Kani enum-line profile)":
  # PR #1258's measured merge_group delta: the kani lane and merge_cli closure
  # members, the closure pin, the A6 generated registry, the nimtry baseline,
  # the Makefile registration, the nine ROT_ALLOWLIST-measured companions, and
  # the A26 preregistration evidence.
  func a26Pin(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a26b01\tsrc/cli/merge_cli.nim",
      "100644 blob a26b02\tsrc/cli/kani_lane_cli.nim")
  func a26PinH(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a26h01\tsrc/cli/merge_cli.nim",
      "100644 blob a26h02\tsrc/cli/kani_lane_cli.nim")

  let a26Companions = @[
    "config/claims/serde_enum_line_1375.json",
    "docs/evidence/kani_enum_line_1375_local_acceptance_2026-12-14.md",
    "docs/evidence/rotation_allowlist_kani_1375_prereg_2026-12-14.md",
    "docs/spec/kani_c3_refutation_contract.md",
    "tests/fixtures/rust/kani/serde_json_1375/Cargo.lock",
    "tests/fixtures/rust/kani/serde_json_1375/Cargo.toml",
    "tests/fixtures/rust/kani/serde_json_1375/src/lib.rs",
    "tests/unit/kani_enum_line_1375_runtime_test.nim",
    "tests/unit/kani_lane_contract_test.nim",
    "tools/ci/kani_c3_evidence_gate.nim"]

  let a26Delta = @[
    "Makefile",
    "config/trusted_checker_closure.json",
    "data/nimtry_baseline.json",
    "src/cli/kani_lane_cli.nim",
    "src/cli/merge_cli.nim",
    "src/generated/type_registry_metadata.json",
    "tests/cli/test_merge_cli.nim"] & a26Companions

  test "PR #1258 candidate delta (17 paths) -> ROTATION (allowlist OK)":
    let b = a26Pin()
    let h = a26PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a26Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A26's own amendment delta -> ROTATION (allowlist OK)":
    let b = a26Pin()
    let h = a26PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      a26Delta & @["docs/adr/0025-gateway-landing-authority.md"])
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A26's ten companions qualify individually":
    let b = a26Pin()
    let h = a26PinH()
    for companion in a26Companions:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/cli/kani_lane_cli.nim", companion])
      check adj.qualification == rqRotation
      check adj.check.allowlistOk
      check adj.reasonCode.len == 0

  test "A26 admits enumerated paths only -- unregistered siblings stay ROT_ALLOWLIST":
    let b = a26Pin()
    let h = a26PinH()
    for sibling in @[
      "config/claims/unregistered_claim.json",
      "docs/spec/kani_c3_refutation_contract_v2.md",
      "tests/fixtures/rust/kani/serde_json_1375/Cargo.extra",
      "tests/unit/kani_enum_line_1375_extra_test.nim",
      "tools/ci/kani_c3_evidence_gate_v2.nim"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/cli/kani_lane_cli.nim", sibling])
      check adj.qualification == rqNone
      check adj.reasonCode == "ROT_ALLOWLIST"
      check not adj.check.allowlistOk

  test "A26 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a26Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["config/claims/serde_enum_line_1375.json"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A26 leaves (4) untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a26Pin()
    let h = a26PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a26Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk
    check not stale.check.newAnchorOk
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a26Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation -- Amendment A27 rotation companion (rust-subject diagnostics)":
  # PR #1298's measured merge_group delta: the rust input contract and the
  # axiom_pragmas_procs closure members (revised), the rust-lane CLI member, the
  # closure pin, the A6 generated registry, the nimtry baseline, the
  # rust-certified-subset spec, the bundle tool and its two scope-lock tests,
  # and the two A27 companions (the input contract regression suite and this
  # amendment's prereg record).
  func a27Pin(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a27b01\tsrc/verification/rust_input_contract.nim",
      "100644 blob a27b02\tsrc/core/trusted/axiom_pragmas_procs.nim",
      "100644 blob a27b03\tsrc/cli/rust_lane_cli.nim",
      "100644 blob a27b04\tsrc/cli/merge_cli.nim")
  func a27PinH(): HashSet[string] {.raises: [].} =
    lineSet(
      "100644 blob a27h01\tsrc/verification/rust_input_contract.nim",
      "100644 blob a27h02\tsrc/core/trusted/axiom_pragmas_procs.nim",
      "100644 blob a27h03\tsrc/cli/rust_lane_cli.nim",
      "100644 blob a27h04\tsrc/cli/merge_cli.nim")

  let a27Companions = @[
    "docs/evidence/rotation_allowlist_rust_input_contract_prereg_2026-12-16.md",
    "tests/unit/test_rust_input_contract.nim"]

  let a27Delta = @[
    "config/trusted_checker_closure.json",
    "data/nimtry_baseline.json",
    "docs/spec/rust_certified_subset.md",
    "src/cli/rust_lane_cli.nim",
    "src/core/trusted/axiom_pragmas_procs.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/rust_input_contract.nim",
    "tests/unit/test_bundle_tool_scope_lock.nim",
    "tests/unit/test_scope_lock_signature_binding.nim",
    "tools/release/bundle_tool.nim"] & a27Companions

  test "PR #1298 candidate delta (11 paths) -> ROTATION (allowlist OK)":
    let b = a27Pin()
    let h = a27PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a27Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A27's own amendment delta -> ROTATION (allowlist OK)":
    let b = a27Pin()
    let h = a27PinH()
    let adj = adjudicateRotation(h, b, h, some(b), some(h),
      a27Delta & @["docs/adr/0025-gateway-landing-authority.md"])
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A27's two companions qualify individually":
    let b = a27Pin()
    let h = a27PinH()
    for companion in a27Companions:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/verification/rust_input_contract.nim", companion])
      check adj.qualification == rqRotation
      check adj.check.allowlistOk
      check adj.reasonCode.len == 0

  test "A27 admits enumerated paths only -- unregistered siblings stay ROT_ALLOWLIST":
    let b = a27Pin()
    let h = a27PinH()
    for sibling in @[
      "tests/unit/test_rust_input_contract_v2.nim",
      "tests/unit/rust_input_contract_extra_test.nim",
      "src/verification/rust_input_contract_v2.nim",
      "docs/spec/rust_certified_subset_v2.md",
      "tools/release/bundle_tool_v2.nim"]:
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        @["src/verification/rust_input_contract.nim", sibling])
      check adj.qualification == rqNone
      check adj.reasonCode == "ROT_ALLOWLIST"
      check not adj.check.allowlistOk

  test "A27 is inert outside ROTATION -- a NORMAL delta gains no approval":
    let b = a27Pin()
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @["tests/unit/test_rust_input_contract.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.reasonCode.len == 0

  test "A27 leaves (4) untouched -- a stale pin@H on the same delta is still ROT_NEW_PIN":
    let b = a27Pin()
    let h = a27PinH()
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a27Delta)
    check stale.check.closureChange
    check stale.check.allowlistOk
    check not stale.check.newAnchorOk
    check stale.qualification == rqRotation
    check stale.reasonCode == "ROT_NEW_PIN"
    let anchored = adjudicateRotation(h, b, h, some(b), some(h), a27Delta)
    check anchored.check.newAnchorOk
    check anchored.reasonCode.len == 0

suite "adjudicateRotation -- Amendment A28 rotation companions (carrier accounting)":
  let b = lineSet(
    "100644 blob b01\tsrc/cli/axiom_engine.nim",
    "100644 blob b02\tsrc/verification/obligation/candidate_eligibility.nim",
    "100644 blob b03\tsrc/cli/merge_cli.nim")
  let productH = lineSet(
    "100644 blob a01\tsrc/cli/axiom_engine.nim",
    "100644 blob a02\tsrc/verification/obligation/candidate_eligibility.nim",
    "100644 blob b03\tsrc/cli/merge_cli.nim")
  let amendedH = lineSet(
    "100644 blob a01\tsrc/cli/axiom_engine.nim",
    "100644 blob a02\tsrc/verification/obligation/candidate_eligibility.nim",
    "100644 blob a03\tsrc/cli/merge_cli.nim")

  const regression = "tests/unit/candidate_eligibility_test.nim"
  const prereg = "docs/evidence/rotation_allowlist_carrier_accounting_prereg_2026-12-17.md"
  let productDelta = @[
    "config/trusted_checker_closure.json",
    "src/cli/axiom_engine.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/obligation/candidate_eligibility.nim",
    regression]
  let amendedDelta = productDelta & @[
    "docs/adr/0025-gateway-landing-authority.md",
    prereg,
    "src/cli/merge_cli.nim",
    "tests/cli/test_merge_cli.nim"]

  test "PR #1310's measured five-path product delta qualifies for ROTATION":
    let adj = adjudicateRotation(productH, b, productH, some(b), some(productH), productDelta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "the nine-path A28 candidate including the prereg qualifies for ROTATION":
    let adj = adjudicateRotation(amendedH, b, amendedH, some(b), some(amendedH), amendedDelta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A28 leaves same-directory and exact-prefix neighbors outside ROTATION":
    for neighbor in [regression & ".bak", prereg & ".bak",
                     "tests/unit/candidate_eligibility_other_test.nim",
                     "docs/evidence/rotation_allowlist_carrier_accounting_other.md",
                     "src/verification/obligation/non_member_carrier_accounting.nim"]:
      checkpoint neighbor
      let adj = adjudicateRotation(amendedH, b, amendedH, some(b), some(amendedH),
        amendedDelta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      @[regression, prereg, regression & ".bak"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A28 delta before trust-surface routing":
    let stale = adjudicateRotation(amendedH, b, amendedH, some(b), some(productH), amendedDelta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A29 rotation companions (debt-resolution batch)":
  let b = lineSet(
    "100644 blob b01\tsrc/verification/batch_uap/ir_pipeline_runner.nim",
    "100644 blob b02\tsrc/verification/obligation/canonical_verification.nim",
    "100644 blob b03\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/verification/batch_uap/ir_pipeline_runner.nim",
    "100644 blob a02\tsrc/verification/obligation/canonical_verification.nim",
    "100644 blob a03\tsrc/cli/merge_cli.nim")

  const a29Registered = @[
    "tests/unit/test_kernel_completeness_inventory.nim",
    "tests/unit/test_wpj2_cde.nim",
    "tests/unit/test_wpj4_ladder.nim",
    "docs/design/r4_promotion_eligibility_aggregate.md",
    "docs/spec/ci_optimization_tcb_judgments.md",
    "docs/spec/counterexample_replay_adapter.md",
    "docs/spec/provenance_contract_v3.md",
    "docs/spec/z3_pool_determinism.md",
    "src/core/trusted/private/canonical_chc_compiler.nim",
    "tests/unit/test_counterexample_validator.nim",
    "tests/unit/z3_error_response_detector_test.nim",
    "src/verification/cegar_adapter.nim",
    "tests/gateway/cegar_engine_feature_test.nim",
    "src/verification/evidence_bundle/bundle_export.nim",
    "src/verification/evidence_bundle/bundle_schema.nim",
    "tests/unit/test_cert_writer_v3.nim",
    "tests/verification/test_cert_writer_claim_branch.nim",
    "tests/verification/test_cert_writer_general_path.nim",
    "tests/unit/test_proximity_score_canonical_spike.nim"]
  let a29Delta = @[
    "config/trusted_checker_closure.json",
    "data/nimtry_baseline.json",
    "src/generated/type_registry_metadata.json",
    "src/verification/batch_uap/ir_pipeline_runner.nim",
    "src/verification/obligation/canonical_verification.nim",
    "src/cli/merge_cli.nim",
    "docs/adr/0025-gateway-landing-authority.md",
    "tests/cli/test_merge_cli.nim"] & a29Registered

  test "the full A29 debt-resolution delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a29Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A29 leaves same-directory, exact-prefix, and sibling source neighbors outside ROTATION":
    for neighbor in @[
      "tests/unit/test_kernel_completeness_inventory_v2.nim",
      "tests/unit/test_wpj4_ladder_extra.nim",
      "docs/spec/provenance_contract_v4.md",
      "docs/design/r4_promotion_eligibility_aggregate_extra.md",
      "src/core/trusted/private/canonical_chc_compiler_v2.nim",
      "src/verification/cegar_adapter_extra.nim",
      "src/verification/evidence_bundle/bundle_export_extra.nim",
      "tests/gateway/cegar_engine_feature_test_v2.nim",
      "tests/unit/test_proximity_score_canonical_spike_extra.nim"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a29Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a29Registered & @["tests/unit/test_proximity_score_canonical_spike_extra.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A29 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a29Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1


suite "adjudicateRotation -- Amendment A30 rotation companions (Lean sorry gate)":
  let b = lineSet(
    "100644 blob b01\tsrc/core/judge/lean_replay.nim",
    "100644 blob b02\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/core/judge/lean_replay.nim",
    "100644 blob a02\tsrc/cli/merge_cli.nim")
  let a30Companions = @[
    "docs/spec/lean_sorry_gate.md",
    "tests/unit/lean_replay_sorry_gate_test.nim"]
  let a30Delta = @[
    "config/trusted_checker_closure.json",
    "src/core/judge/lean_replay.nim",
    "src/cli/merge_cli.nim",
    "docs/adr/0025-gateway-landing-authority.md",
    "tests/cli/test_merge_cli.nim"] & a30Companions

  test "the A30 Lean sorry-gate delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a30Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A30 leaves same-directory and sibling neighbors outside ROTATION":
    for neighbor in @[
      "tests/unit/lean_replay_sorry_gate_test_v2.nim",
      "docs/spec/lean_sorry_gate_v2.md",
      "tests/unit/lean_replay_extra_test.nim"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a30Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A30 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a30Companions & @["tests/unit/lean_replay_extra_test.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A30 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a30Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1


suite "adjudicateRotation -- Amendment A31 rotation companions (nimtry v3 ledger)":
  let b = lineSet(
    "100644 blob b01\tsrc/gate/nimtry/nimtry_cli.nim",
    "100644 blob b02\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/gate/nimtry/nimtry_cli.nim",
    "100644 blob a02\tsrc/cli/merge_cli.nim")
  let a31Companions = @[
    "docs/spec/nimtry_identity_ledger.md",
    "docs/spec/nimtry_policy.md",
    "tests/unit/test_nimtry_identity_ledger.nim"]
  let a31Delta = @[
    "config/trusted_checker_closure.json",
    "Makefile",
    "data/nimtry_baseline.json",
    "src/generated/type_registry_metadata.json",
    "src/gate/nimtry/nimtry_cli.nim",
    "src/cli/merge_cli.nim",
    "docs/adr/0025-gateway-landing-authority.md",
    "tests/cli/test_merge_cli.nim"] & a31Companions

  test "the A31 nimtry v3 ledger delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a31Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A31 leaves same-directory and sibling neighbors outside ROTATION":
    for neighbor in @[
      "docs/spec/nimtry_identity_ledger_v2.md",
      "docs/spec/nimtry_policy_v2.md",
      "tests/unit/test_nimtry_identity_ledger_extra.nim"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a31Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A31 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a31Companions & @["tests/unit/test_nimtry_identity_ledger_extra.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A31 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a31Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/gate/nimtry/nimtry_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1


suite "adjudicateRotation -- Amendment A32 rotation companions (claim-form intake)":
  let b = lineSet(
    "100644 blob b01\tsrc/cli/proposition_intake.nim",
    "100644 blob b02\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/cli/proposition_intake.nim",
    "100644 blob a02\tsrc/cli/merge_cli.nim")
  let a32Companions = @[
    "docs/spec/byo_agent_proposition_contract.md",
    "tests/cli/test_proposition_intake.nim"]
  let a32Delta = @[
    "config/trusted_checker_closure.json",
    "src/cli/proposition_intake.nim",
    "src/cli/merge_cli.nim",
    "docs/adr/0025-gateway-landing-authority.md",
    "tests/cli/test_merge_cli.nim"] & a32Companions

  test "the A32 claim-form intake delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a32Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A32 leaves same-directory and sibling neighbors outside ROTATION":
    for neighbor in @[
      "tests/cli/test_proposition_intake_v2.nim",
      "docs/spec/byo_agent_proposition_contract_v2.md",
      "tests/cli/test_proposition_extra.nim"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a32Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A32 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a32Companions & @["tests/cli/test_proposition_extra.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A32 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a32Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/proposition_intake.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A33 rotation companions (#984 v1.9 f64 is_finite)":
  let b = lineSet(
    "100644 blob b01\tsrc/verification/llbc_to_canonical.nim",
    "100644 blob b02\tsrc/core/trusted/rust_canonical.nim",
    "100644 blob b03\tsrc/verification/rust_ast_wire.nim",
    "100644 blob b04\tsrc/verification/obligation/canonical_verification.nim",
    "100644 blob b05\tsrc/verification/rust_extraction_agreement.nim",
    "100644 blob b06\tsrc/cli/rust_lane_cli.nim",
    "100644 blob b07\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/verification/llbc_to_canonical.nim",
    "100644 blob a02\tsrc/core/trusted/rust_canonical.nim",
    "100644 blob a03\tsrc/verification/rust_ast_wire.nim",
    "100644 blob a04\tsrc/verification/obligation/canonical_verification.nim",
    "100644 blob a05\tsrc/verification/rust_extraction_agreement.nim",
    "100644 blob a06\tsrc/cli/rust_lane_cli.nim",
    "100644 blob a07\tsrc/cli/merge_cli.nim")
  let a33Companions = @[
    "tests/fixtures/rust/axiom_f64_probe/Cargo.lock",
    "tests/fixtures/rust/axiom_f64_probe/Cargo.toml",
    "tests/fixtures/rust/axiom_f64_probe/README.md",
    "tests/fixtures/rust/axiom_f64_probe/axiom.specs.json",
    "tests/fixtures/rust/axiom_f64_probe/axiom_f64_probe.llbc",
    "tests/fixtures/rust/axiom_f64_probe/src/lib.rs",
    "tests/unit/test_rust_f64_is_finite.nim"]
  # The measured v1.9 candidate delta: the six edited closure members, this
  # allowlist SSOT and its closure document, the amendment record and its
  # suite, the A6 type registry, the spec/Lean companions, and the seven A33
  # registrations.
  let a33Delta = @[
    "config/trusted_checker_closure.json",
    "src/cli/merge_cli.nim",
    "docs/adr/0025-gateway-landing-authority.md",
    "tests/cli/test_merge_cli.nim",
    "src/generated/type_registry_metadata.json",
    "docs/spec/rust_certified_subset.md",
    "proofs/IR/RustReferenceExtractor.lean",
    "tests/unit/test_llbc_to_canonical.nim",
    "Makefile"] & a33Companions

  test "the measured A33 v1.9 is_finite delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a33Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A33 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "tests/unit/test_rust_f64_is_finite_v2.nim",
      "tests/fixtures/rust/axiom_f64_probe/Cargo.lock.bak",
      "tests/fixtures/rust/axiom_f64_probe/src/main.rs",
      "tests/fixtures/rust/axiom_f64_probe/extra/notes.md",
      "docs/spec/subject_binding_contract_v2.md"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a33Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A33 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a33Companions & @["tests/fixtures/rust/axiom_f64_probe/src/main.rs"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A33 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a33Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A34 rotation companions (#1174 capsule emission + #1175 capability disclosure)":
  let b = lineSet(
    "100644 blob b01\tsrc/verification/cert_export.nim",
    "100644 blob b02\tsrc/cli/capability_cli.nim",
    "100644 blob b03\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/verification/cert_export.nim",
    "100644 blob a02\tsrc/cli/capability_cli.nim",
    "100644 blob a03\tsrc/cli/merge_cli.nim")
  let a34Companions = @[
    "tests/unit/test_cert_export.nim",
    "tests/unit/test_lane_dispatch_equipped.nim"]
  let a34Delta = @[
    "config/trusted_checker_closure.json",
    "src/cli/merge_cli.nim",
    "docs/adr/0025-gateway-landing-authority.md",
    "tests/cli/test_merge_cli.nim",
    "src/generated/type_registry_metadata.json",
    "docs/spec/cert_lifecycle_contracts.md",
    "docs/spec/byo_agent_proposition_contract.md",
    "tests/unit/test_cert_writer_v3.nim"] & a34Companions

  test "the measured A34 capsule + capability delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a34Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A34 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "tests/unit/test_cert_export_v2.nim",
      "tests/unit/test_lane_dispatch_equipped_v2.nim",
      "tests/unit/test_cert_export.nim.bak",
      "tests/unit/cert_export.nim",
      "docs/spec/cert_lifecycle_contracts_v2.md"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a34Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A34 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a34Companions & @["tests/unit/test_cert_export_v2.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A34 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a34Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A35 rotation companions (precompile AOT exclusion)":
  let b = lineSet(
    "100644 blob b01\tsrc/cli/precompile_gates.nim",
    "100644 blob b02\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/cli/precompile_gates.nim",
    "100644 blob a02\tsrc/cli/merge_cli.nim")
  let a35Companions = @[
    "tests/gateway/precompile_gates_feature_test.nim"]
  # The measured precompile delta: the edited closure member, this allowlist
  # SSOT, the closure document, the amendment record and its suite, the A6
  # type registry, and the single A35 registration.
  let a35Delta = @[
    "config/trusted_checker_closure.json",
    "src/cli/precompile_gates.nim",
    "src/cli/merge_cli.nim",
    "docs/adr/0025-gateway-landing-authority.md",
    "tests/cli/test_merge_cli.nim",
    "src/generated/type_registry_metadata.json"] & a35Companions

  test "the measured A35 precompile delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a35Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A35 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "tests/gateway/precompile_gates_feature_test_v2.nim",
      "tests/gateway/precompile_gates_feature_test.nim.bak",
      "tests/gateway/precompile_gates_extra_test.nim",
      "src/cli/precompile_gates_v2.nim"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a35Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A35 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a35Companions & @["tests/gateway/precompile_gates_extra_test.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A35 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a35Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/precompile_gates.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A36 rotation companions (ticket wait-truncation lane)":
  let b = lineSet(
    "100644 blob b01\tsrc/cli/axiom_engine.nim",
    "100644 blob b02\tsrc/cli/external_subject_registry.nim",
    "100644 blob b03\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/cli/axiom_engine.nim",
    "100644 blob a02\tsrc/cli/external_subject_registry.nim",
    "100644 blob a03\tsrc/cli/merge_cli.nim")
  let a36Companions = @[
    "config/spec/nim_libp2p_ticket_wait_truncation.json",
    "docs/spec/nim_libp2p_ticket_wait_truncation_contract.md",
    "tests/unit/test_external_subject_registry.nim",
    "tests/unit/test_lane_dispatch_equipped.nim"]
  let a36Delta = @[
    "config/trusted_checker_closure.json",
    "src/cli/merge_cli.nim",
    "docs/adr/0025-gateway-landing-authority.md",
    "tests/cli/test_merge_cli.nim",
    "src/generated/type_registry_metadata.json",
    "docs/adr/0109-ticket-wait-truncation-lane.md",
    "tests/unit/test_lane_dispatch_equipped.nim",
    "tests/unit/test_counterexample_validator.nim"] & a36Companions

  test "the measured A36 ticket lane delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a36Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A36 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "config/spec/nim_libp2p_ticket_wait_truncation_v2.json",
      "docs/spec/nim_libp2p_ticket_wait_truncation_contract_v2.md",
      "tests/unit/test_external_subject_registry_v2.nim",
      "tests/unit/test_lane_dispatch_equipped_v2.nim",
      "docs/spec/nim_libp2p_ticket_wait_truncation_contract.bak"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a36Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A36 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a36Companions & @["tests/unit/test_external_subject_registry_v2.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A36 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a36Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A37 rotation companions (nimtry repayment Merkle anchor)":
  let b = lineSet(
    "100644 blob b01\tsrc/core/trusted/axiom_pragmas.nim",
    "100644 blob b02\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/core/trusted/axiom_pragmas.nim",
    "100644 blob a02\tsrc/cli/merge_cli.nim")
  let a37Companions = @[
    "data/expected_merkle_root.txt"]
  let a37Delta = @[
    "config/trusted_checker_closure.json",
    "src/cli/merge_cli.nim",
    "docs/adr/0025-gateway-landing-authority.md",
    "tests/cli/test_merge_cli.nim",
    "data/expected_merkle_root.txt"]

  test "the measured A37 Merkle anchor delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a37Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A37 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "data/expected_merkle_root_v2.txt",
      "data/expected_merkle_root.txt.bak",
      "data/expected_merkle_root_extra.txt",
      "data/other_merkle_root.txt"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a37Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A37 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a37Companions & @["data/expected_merkle_root_v2.txt"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A37 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a37Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A38 rotation companions (Rust verifiedClaim binding)":
  let b = lineSet(
    "100644 blob b01\tsrc/verification/rust_extraction_agreement.nim",
    "100644 blob b02\tsrc/verification/rust_obligation_render.nim",
    "100644 blob b03\tsrc/verification/rust_rust_pipeline.nim",
    "100644 blob b04\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/verification/rust_extraction_agreement.nim",
    "100644 blob a02\tsrc/verification/rust_obligation_render.nim",
    "100644 blob a03\tsrc/verification/rust_rust_pipeline.nim",
    "100644 blob a04\tsrc/cli/merge_cli.nim")
  let a38Companions = @[
    "tests/gateway/rust_subject_u64_boundary_test.nim",
    "tests/unit/test_rust_obligation_render.nim"]
  let a38Delta = @[
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/adr/0115-rust-lane-verified-claim-binding.md",
    "docs/spec/cert_lifecycle_contracts.md",
    "src/cli/merge_cli.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/rust_extraction_agreement.nim",
    "src/verification/rust_obligation_render.nim",
    "src/verification/rust_rust_pipeline.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/gateway/rust_subject_three_cases_test.nim",
    "tests/gateway/rust_subject_u64_boundary_test.nim",
    "tests/unit/test_rust_obligation_render.nim"]

  test "the measured A38 Rust claim-binding delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a38Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A38 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "tests/gateway/rust_subject_u64_boundary_test_v2.nim",
      "tests/gateway/rust_subject_u64_boundary_test.nim.bak",
      "tests/gateway/rust_subject_u64_boundary_extra.nim",
      "tests/unit/test_rust_obligation_render_v2.nim",
      "tests/unit/test_rust_obligation_render_extra.nim"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a38Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A38 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a38Companions & @["tests/unit/test_rust_obligation_render_v2.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A38 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a38Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A39 rotation companions (ticket-wait carrier target projection)":
  let b = lineSet(
    "100644 blob b01\tsrc/cli/axiom_engine.nim",
    "100644 blob b02\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/cli/axiom_engine.nim",
    "100644 blob a02\tsrc/cli/merge_cli.nim")
  let a39Companions = @[
    "docs/guides/vs1_operator_command_sequence.md"]
  let a39Delta = @[
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/guides/vs1_operator_command_sequence.md",
    "docs/spec/nim_libp2p_ticket_wait_truncation_contract.md",
    "src/cli/axiom_engine.nim",
    "src/cli/merge_cli.nim",
    "src/generated/type_registry_metadata.json",
    "tests/cli/test_merge_cli.nim",
    "tests/unit/test_counterexample_validator.nim"]

  test "the measured A39 ticket-wait carrier target delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a39Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A39 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "docs/guides/vs1_operator_command_sequence_v2.md",
      "docs/guides/vs1_operator_command_sequence_extra.md",
      "docs/guides/vs1_operator_command_sequence.md.bak"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a39Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A39 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a39Companions & @["docs/guides/vs1_operator_command_sequence_v2.md"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A39 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a39Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A40 rotation companions (Lean proof-hash skip removal)":
  let b = lineSet(
    "100644 blob b01\tsrc/verification/lean_build_sandbox.nim",
    "100644 blob b02\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/verification/lean_build_sandbox.nim",
    "100644 blob a02\tsrc/cli/merge_cli.nim")
  let a40Companions = @[
    "docs/evidence/lean_verify_hash_skip_removal_2026-12-25.md",
    "docs/evidence/s2_protocol.md",
    "tests/ci/test_lean_verify_no_hash_skip.nim",
    "tests/verification/test_lean_sandbox.nim"]
  let a40Delta = @[
    "Makefile",
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/evidence/lean_verify_hash_skip_removal_2026-12-25.md",
    "docs/evidence/s2_protocol.md",
    "src/cli/merge_cli.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/lean_build_sandbox.nim",
    "tests/ci/test_lean_verify_no_hash_skip.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/verification/test_lean_sandbox.nim"]

  test "the measured A40 Lean hash-skip removal delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a40Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A40 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "docs/evidence/lean_verify_hash_skip_removal_2026-12-25_v2.md",
      "docs/evidence/s2_protocol_extra.md",
      "tests/ci/test_lean_verify_no_hash_skip_v2.nim",
      "tests/verification/test_lean_sandbox_v2.nim",
      "tests/verification/test_lean_sandbox.nim.bak"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a40Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A40 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a40Companions & @["tests/verification/test_lean_sandbox_v2.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A40 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a40Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A41 rotation companions (external-subject CI contract Phase A)":
  let b = lineSet(
    "100644 blob b01\tsrc/verification/report_engine.nim",
    "100644 blob b02\tsrc/verification/accounting/execution_context.nim",
    "100644 blob b03\tsrc/cli/action_plan_cli.nim",
    "100644 blob b04\tsrc/cli/axiom_engine.nim",
    "100644 blob b05\tsrc/cli/cli_surface_generated.nim",
    "100644 blob b06\tsrc/cli/cli_types.nim",
    "100644 blob b07\tsrc/cli/proposition_intake.nim",
    "100644 blob b08\tsrc/cli/report_cli.nim",
    "100644 blob b09\tsrc/cli/merge_cli.nim",
    "100644 blob b10\tsrc/core/utils/constants.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/verification/report_engine.nim",
    "100644 blob a02\tsrc/verification/accounting/execution_context.nim",
    "100644 blob a03\tsrc/cli/action_plan_cli.nim",
    "100644 blob a04\tsrc/cli/axiom_engine.nim",
    "100644 blob a05\tsrc/cli/cli_surface_generated.nim",
    "100644 blob a06\tsrc/cli/cli_types.nim",
    "100644 blob a07\tsrc/cli/proposition_intake.nim",
    "100644 blob a08\tsrc/cli/report_cli.nim",
    "100644 blob a09\tsrc/cli/merge_cli.nim",
    "100644 blob a10\tsrc/core/utils/constants.nim")
  let a41Companions = @[
    "docs/spec/ci_result_contract.md",
    "docs/spec/schemas/axiom.ci-result.v1.schema.json",
    "tests/cli/test_ci_contract.nim",
    "tests/cli/test_ci_result_contract.nim",
    "tests/specs/ci_result_blocked.json",
    "tests/specs/ci_result_fail.json",
    "tests/specs/ci_result_inconclusive.json",
    "tests/specs/ci_result_pass.json",
    "tools/cli_surface_generator.nim"]
  let a41Delta = @[
    "Makefile",
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/spec/ci_result_contract.md",
    "docs/spec/schemas/axiom.ci-result.v1.schema.json",
    "src/cli/action_plan_cli.nim",
    "src/cli/axiom_engine.nim",
    "src/cli/cli_surface_generated.nim",
    "src/cli/cli_types.nim",
    "src/cli/merge_cli.nim",
    "src/cli/proposition_intake.nim",
    "src/cli/report_cli.nim",
    "src/core/utils/constants.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/accounting/execution_context.nim",
    "src/verification/report_engine.nim",
    "tests/cli/test_ci_contract.nim",
    "tests/cli/test_ci_result_contract.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/specs/ci_result_blocked.json",
    "tests/specs/ci_result_fail.json",
    "tests/specs/ci_result_inconclusive.json",
    "tests/specs/ci_result_pass.json",
    "tools/cli_surface_generator.nim"]

  test "the measured A41 Phase A external-subject delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a41Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A41 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "docs/spec/ci_result_contract_v2.md",
      "docs/spec/schemas/axiom.ci-result.v2.schema.json",
      "tests/cli/test_ci_contract_v2.nim",
      "tests/cli/test_ci_result_contract_v2.nim",
      "tests/specs/ci_result_pass_v2.json",
      "tests/specs/ci_result_extra.json",
      "tools/cli_surface_generator_v2.nim",
      "tools/cli_surface_generator.nim.bak"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a41Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A41 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a41Companions & @["tools/cli_surface_generator_v2.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A41 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a41Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A42 rotation companions (external-subject CI contract Phase B)":
  let b = lineSet(
    "100644 blob b01\tsrc/cli/version_cli.nim",
    "100644 blob b02\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/cli/version_cli.nim",
    "100644 blob a02\tsrc/cli/merge_cli.nim")
  let a42Companions = @[
    "config/runtime/axiom.runtime-contract.json",
    "docs/spec/runtime_contract.md",
    "tests/cli/test_runtime_contract.nim",
    "tests/integration/test_ci_contract_e2e.nim"]
  let a42Delta = @[
    "Makefile",
    "config/runtime/axiom.runtime-contract.json",
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/spec/runtime_contract.md",
    "src/cli/merge_cli.nim",
    "src/cli/version_cli.nim",
    "src/generated/type_registry_metadata.json",
    "tests/cli/test_ci_contract.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/cli/test_runtime_contract.nim",
    "tests/integration/test_ci_contract_e2e.nim",
    "tests/unit/test_bundle_tool_scope_lock.nim",
    "tools/release/bundle_tool.nim"]

  test "the measured A42 Phase B external-subject delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a42Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A42 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "config/runtime/axiom.runtime-contract.v2.json",
      "config/runtime/axiom.runtime-contract.json.bak",
      "docs/spec/runtime_contract_v2.md",
      "tests/cli/test_runtime_contract_v2.nim",
      "tests/integration/test_ci_contract_e2e_v2.nim",
      "tests/integration/test_ci_contract_e2e.nim.bak"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a42Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A42 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a42Companions & @["docs/spec/runtime_contract_v2.md"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A42 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a42Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A43 rotation companions (P4 A1 evidence-capsule closure)":
  let b = lineSet(
    "100644 blob b01\tsrc/cli/action_plan_cli.nim",
    "100644 blob b02\tsrc/cli/axiom_engine.nim",
    "100644 blob b03\tsrc/cli/cert_cli.nim",
    "100644 blob b04\tsrc/cli/cli_surface_generated.nim",
    "100644 blob b05\tsrc/cli/cli_types.nim",
    "100644 blob b06\tsrc/cli/merge_cli.nim",
    "100644 blob b07\tsrc/cli/proposition_intake.nim",
    "100644 blob b08\tsrc/verification/batch_uap/ir_pipeline_runner.nim",
    "100644 blob b09\tsrc/verification/counterexample_replay.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/cli/action_plan_cli.nim",
    "100644 blob a02\tsrc/cli/axiom_engine.nim",
    "100644 blob a03\tsrc/cli/cert_cli.nim",
    "100644 blob a04\tsrc/cli/cli_surface_generated.nim",
    "100644 blob a05\tsrc/cli/cli_types.nim",
    "100644 blob a06\tsrc/cli/merge_cli.nim",
    "100644 blob a07\tsrc/cli/proposition_intake.nim",
    "100644 blob a08\tsrc/verification/batch_uap/ir_pipeline_runner.nim",
    "100644 blob a09\tsrc/verification/counterexample_replay.nim")
  let a43Companions = @[
    "docs/spec/evidence_capsule_contract.md",
    "docs/spec/schemas/axiom.cert-capsule-verify.v1.schema.json",
    "tests/cli/test_cert_capsule_verify_contract.nim",
    "tests/specs/cert_capsule_verify_fail.json",
    "tests/specs/cert_capsule_verify_pass.json"]
  let a43Delta = @[
    "Makefile",
    "axiom.nimble",
    "config/runtime/axiom.runtime-contract.json",
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/guides/vs1_operator_command_sequence.md",
    "docs/spec/byo_agent_proposition_contract.md",
    "docs/spec/cert_lifecycle_contracts.md",
    "docs/spec/ci_result_contract.md",
    "docs/spec/evidence_capsule_contract.md",
    "docs/spec/productization_contract.md",
    "docs/spec/schemas/axiom.cert-capsule-verify.v1.schema.json",
    "lakefile.toml",
    "src/cli/action_plan_cli.nim",
    "src/cli/axiom_engine.nim",
    "src/cli/cert_cli.nim",
    "src/cli/cli_surface_generated.nim",
    "src/cli/cli_types.nim",
    "src/cli/merge_cli.nim",
    "src/cli/proposition_intake.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/batch_uap/ir_pipeline_runner.nim",
    "src/verification/counterexample_replay.nim",
    "tests/cli/test_ax_help.nim",
    "tests/cli/test_cert_capsule_verify_contract.nim",
    "tests/cli/test_cert_cli.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/cli/test_proposition_intake.nim",
    "tests/specs/cert_capsule_verify_fail.json",
    "tests/specs/cert_capsule_verify_pass.json"]

  test "the measured A43 A1 delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a43Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A43 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "docs/spec/evidence_capsule_contract_v2.md",
      "docs/spec/evidence_capsule_contract.md.bak",
      "docs/spec/schemas/axiom.cert-capsule-verify.v2.schema.json",
      "docs/spec/schemas/axiom.cert-capsule-verify.v1.schema.json.bak",
      "tests/cli/test_cert_capsule_verify_contract_v2.nim",
      "tests/specs/cert_capsule_verify_pass_v2.json",
      "tests/specs/cert_capsule_verify_fail.json.bak"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a43Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A43 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a43Companions & @["docs/spec/evidence_capsule_contract_v2.md"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A43 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a43Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A44 rotation companions (#986 v1.83 heap handles)":
  let b = lineSet(
    "100644 blob b01\tsrc/core/trusted/rust_canonical.nim",
    "100644 blob b02\tsrc/verification/llbc_to_canonical.nim",
    "100644 blob b03\tsrc/verification/rust_ast_wire.nim",
    "100644 blob b04\tsrc/verification/rust_extraction_agreement.nim",
    "100644 blob b05\tsrc/verification/obligation/canonical_verification.nim",
    "100644 blob b06\tsrc/cli/merge_cli.nim",
    "100644 blob b07\tsrc/verification/rust_obligation_render.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/core/trusted/rust_canonical.nim",
    "100644 blob a02\tsrc/verification/llbc_to_canonical.nim",
    "100644 blob a03\tsrc/verification/rust_ast_wire.nim",
    "100644 blob a04\tsrc/verification/rust_extraction_agreement.nim",
    "100644 blob a05\tsrc/verification/obligation/canonical_verification.nim",
    "100644 blob a06\tsrc/cli/merge_cli.nim",
    "100644 blob a07\tsrc/verification/rust_obligation_render.nim")
  let a44Companions = @[
    "tests/fixtures/rust/axiom_heap_probe/Cargo.lock",
    "tests/fixtures/rust/axiom_heap_probe/Cargo.toml",
    "tests/fixtures/rust/axiom_heap_probe/README.md",
    "tests/fixtures/rust/axiom_heap_probe/axiom.specs.json",
    "tests/fixtures/rust/axiom_heap_probe/axiom_heap_probe.llbc",
    "tests/fixtures/rust/axiom_heap_probe/src/lib.rs",
    "tests/unit/test_rust_string_vec_map.nim"]
  let a44Delta = @[
    "Makefile",
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/spec/rust_certified_subset.md",
    "proofs/IR/RustReferenceExtractor.lean",
    "src/cli/merge_cli.nim",
    "src/cli/rust_lane_cli.nim",
    "src/core/trusted/rust_canonical.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/llbc_to_canonical.nim",
    "src/verification/obligation/canonical_verification.nim",
    "src/verification/rust_ast_wire.nim",
    "src/verification/rust_extraction_agreement.nim",
    "src/verification/rust_obligation_render.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/unit/test_rust_obligation_render.nim"] & a44Companions

  test "the measured A44 heap-handle delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a44Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A44 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "tests/fixtures/rust/axiom_heap_probe/Cargo.toml.bak",
      "tests/fixtures/rust/axiom_heap_probe_v2/Cargo.toml",
      "tests/fixtures/rust/axiom_heap_probe/src/lib_v2.rs",
      "tests/unit/test_rust_string_vec_map_v2.nim",
      "tests/unit/test_rust_string_vec_map.nim.bak"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a44Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A44 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a44Companions & @["tests/unit/test_rust_string_vec_map_v2.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A44 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a44Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1


suite "adjudicateRotation -- Amendment A46 rotation companions (#985 v1.91 loop / recursion)":
  let b = lineSet(
    "100644 blob b01\tsrc/core/trusted/rust_canonical.nim",
    "100644 blob b02\tsrc/verification/llbc_to_canonical.nim",
    "100644 blob b03\tsrc/verification/rust_ast_wire.nim",
    "100644 blob b04\tsrc/verification/rust_extraction_agreement.nim",
    "100644 blob b05\tsrc/verification/rust_obligation_render.nim",
    "100644 blob b06\tsrc/verification/rust_rust_pipeline.nim",
    "100644 blob b07\tsrc/cli/rust_lane_cli.nim",
    "100644 blob b08\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/core/trusted/rust_canonical.nim",
    "100644 blob a02\tsrc/verification/llbc_to_canonical.nim",
    "100644 blob a03\tsrc/verification/rust_ast_wire.nim",
    "100644 blob a04\tsrc/verification/rust_extraction_agreement.nim",
    "100644 blob a05\tsrc/verification/rust_obligation_render.nim",
    "100644 blob a06\tsrc/verification/rust_rust_pipeline.nim",
    "100644 blob a07\tsrc/cli/rust_lane_cli.nim",
    "100644 blob a08\tsrc/cli/merge_cli.nim")
  let a46Companions = @[
    "tests/fixtures/rust/axiom_loop_probe/Cargo.lock",
    "tests/fixtures/rust/axiom_loop_probe/Cargo.toml",
    "tests/fixtures/rust/axiom_loop_probe/README.md",
    "tests/fixtures/rust/axiom_loop_probe/axiom.specs.json",
    "tests/fixtures/rust/axiom_loop_probe/axiom_loop_probe.llbc",
    "tests/fixtures/rust/axiom_loop_probe/src/lib.rs",
    "tests/unit/test_rust_loop_recursion.nim",
    "experiments/serde-json-c2-recursion-limit-2026-12-28/axiom.specs.json",
    "experiments/serde-json-c2-recursion-limit-2026-12-28/inputs/verification_scope.c2.lock",
    "experiments/serde-json-c2-recursion-limit-2026-12-28/run.sh",
    "experiments/serde-json-c2-recursion-limit-2026-12-28/runs/c2_deserializer_new/exit_code.txt",
    "experiments/serde-json-c2-recursion-limit-2026-12-28/runs/c2_deserializer_new/stderr.txt",
    "experiments/serde-json-c2-recursion-limit-2026-12-28/runs/c2_deserializer_new/stdout.txt",
    "experiments/serde-json-c2-recursion-limit-2026-12-28/runs/c2_deserializer_new/ax_prove_trajectory.jsonl",
    "experiments/serde-json-c2-recursion-limit-2026-12-28/runs/c2_deserializer_new/vault_files.txt",
    "experiments/serde-json-c2-recursion-limit-2026-12-28/ACCEPTANCE.md"]
  let a46Delta = @[
    "Makefile",
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/spec/rust_certified_subset.md",
    "proofs/IR/RustReferenceExtractor.lean",
    "src/cli/merge_cli.nim",
    "src/cli/rust_lane_cli.nim",
    "src/core/trusted/rust_canonical.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/llbc_to_canonical.nim",
    "src/verification/rust_ast_wire.nim",
    "src/verification/rust_extraction_agreement.nim",
    "src/verification/rust_obligation_render.nim",
    "src/verification/rust_rust_pipeline.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/unit/test_llbc_to_canonical.nim",
    "tests/unit/test_rust_obligation_render.nim",
    "tests/unit/test_rust_string_vec_map.nim"] & a46Companions

  test "the measured A46 loop/recursion delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a46Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A46 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "tests/fixtures/rust/axiom_loop_probe/Cargo.toml.bak",
      "tests/fixtures/rust/axiom_loop_probe_v2/Cargo.toml",
      "tests/fixtures/rust/axiom_loop_probe/src/lib_v2.rs",
      "tests/unit/test_rust_loop_recursion_v2.nim",
      "tests/unit/test_rust_loop_recursion.nim.bak",
      "experiments/serde-json-c2-recursion-limit-2026-12-28/run.sh.bak",
      "experiments/serde-json-c2-recursion-limit-2026-12-28_v2/run.sh"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a46Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A46 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a46Companions & @["tests/unit/test_rust_loop_recursion_v2.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A46 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a46Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1


suite "adjudicateRotation -- Amendment A47 rotation companions (#977 v1.93 signature-stage spec-decode attempt)":
  let b = lineSet(
    "100644 blob b01\tsrc/verification/llbc_to_canonical.nim",
    "100644 blob b02\tsrc/cli/rust_lane_cli.nim",
    "100644 blob b03\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/verification/llbc_to_canonical.nim",
    "100644 blob a02\tsrc/cli/rust_lane_cli.nim",
    "100644 blob a03\tsrc/cli/merge_cli.nim")
  let a47Companions = @[
    "tests/fixtures/rust/synth_parse_line_col.README.md",
    "tests/fixtures/rust/synth_parse_line_col.synthetic.json",
    "experiments/serde-json-parse-line-col-2026-12-28/ACCEPTANCE.md",
    "experiments/serde-json-parse-line-col-2026-12-28/inputs/verification_scope.plc.lock",
    "experiments/serde-json-parse-line-col-2026-12-28/runs/parse_line_col/ax_prove_trajectory.jsonl",
    "experiments/serde-json-parse-line-col-2026-12-28/runs/parse_line_col/exit_code.txt",
    "experiments/serde-json-parse-line-col-2026-12-28/runs/parse_line_col/stderr.txt",
    "experiments/serde-json-parse-line-col-2026-12-28/runs/parse_line_col/stdout.txt",
    "experiments/serde-json-parse-line-col-2026-12-28/runs/parse_line_col/vault_files.txt"]
  let a47Delta = @[
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/spec/rust_certified_subset.md",
    "src/cli/merge_cli.nim",
    "src/cli/rust_lane_cli.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/llbc_to_canonical.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/unit/test_llbc_to_canonical.nim"] & a47Companions

  test "the measured A47 signature-stage spec-decode delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a47Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A47 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "tests/fixtures/rust/synth_parse_line_col.synthetic.json.bak",
      "tests/fixtures/rust/synth_parse_line_col_v2.synthetic.json",
      "tests/fixtures/rust/synth_parse_line_col.README.md.bak",
      "experiments/serde-json-parse-line-col-2026-12-28/run.sh.bak",
      "experiments/serde-json-parse-line-col-2026-12-28_v2/run.sh",
      "experiments/serde-json-parse-line-col-2026-12-28/inputs/verification_scope.plc.lock.bak",
      "experiments/serde-json-parse-line-col-2026-12-28/runs/parse_line_col/exit_code.txt.bak",
      "experiments/serde-json-parse-line-col-2026-12-28/ACCEPTANCE.md.bak"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a47Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A47 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a47Companions & @["tests/fixtures/rust/synth_parse_line_col_v2.synthetic.json"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A47 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a47Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1


suite "adjudicateRotation -- Amendment A48 rotation companions (#983 v1.95 trait impl / monomorphization / interprocedural call)":
  let b = lineSet(
    "100644 blob b01\tsrc/core/trusted/rust_canonical.nim",
    "100644 blob b02\tsrc/core/trusted/axiom_pragmas_procs.nim",
    "100644 blob b03\tsrc/cli/rust_lane_cli.nim",
    "100644 blob b04\tsrc/cli/merge_cli.nim",
    "100644 blob b05\tsrc/verification/charon_runner.nim",
    "100644 blob b06\tsrc/verification/llbc_to_canonical.nim",
    "100644 blob b07\tsrc/verification/rust_ast_wire.nim",
    "100644 blob b08\tsrc/verification/rust_extraction_agreement.nim",
    "100644 blob b09\tsrc/verification/rust_obligation_render.nim",
    "100644 blob b10\tsrc/verification/rust_rust_pipeline.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/core/trusted/rust_canonical.nim",
    "100644 blob a02\tsrc/core/trusted/axiom_pragmas_procs.nim",
    "100644 blob a03\tsrc/cli/rust_lane_cli.nim",
    "100644 blob a04\tsrc/cli/merge_cli.nim",
    "100644 blob a05\tsrc/verification/charon_runner.nim",
    "100644 blob a06\tsrc/verification/llbc_to_canonical.nim",
    "100644 blob a07\tsrc/verification/rust_ast_wire.nim",
    "100644 blob a08\tsrc/verification/rust_extraction_agreement.nim",
    "100644 blob a09\tsrc/verification/rust_obligation_render.nim",
    "100644 blob a10\tsrc/verification/rust_rust_pipeline.nim")
  let a48Companions = @[
    "tests/fixtures/rust/axiom_generic_probe/Cargo.lock",
    "tests/fixtures/rust/axiom_generic_probe/Cargo.toml",
    "tests/fixtures/rust/axiom_generic_probe/README.md",
    "tests/fixtures/rust/axiom_generic_probe/axiom.specs.json",
    "tests/fixtures/rust/axiom_generic_probe/axiom_generic_probe.llbc",
    "tests/fixtures/rust/axiom_generic_probe/axiom_generic_probe_mono.llbc",
    "tests/fixtures/rust/axiom_generic_probe/src/lib.rs",
    "tests/unit/test_rust_generics_calls.nim"]
  let a48Delta = @[
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/spec/rust_certified_subset.md",
    "src/cli/merge_cli.nim",
    "src/cli/rust_lane_cli.nim",
    "src/core/trusted/axiom_pragmas_procs.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/charon_runner.nim",
    "src/verification/llbc_to_canonical.nim",
    "src/verification/rust_ast_wire.nim",
    "src/verification/rust_extraction_agreement.nim",
    "src/verification/rust_obligation_render.nim",
    "src/verification/rust_rust_pipeline.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/unit/test_rust_obligation_render.nim",
    "tests/unit/test_rust_string_vec_map.nim",
    "proofs/IR/RustReferenceExtractor.lean",
    "Makefile"] & a48Companions

  test "the measured A48 trait/generic/call delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a48Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A48 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "tests/fixtures/rust/axiom_generic_probe/Cargo.toml.bak",
      "tests/fixtures/rust/axiom_generic_probe_v2/Cargo.toml",
      "tests/fixtures/rust/axiom_generic_probe/src/lib.rs.bak",
      "tests/fixtures/rust/axiom_generic_probe/axiom_generic_probe_mono.llbc.bak",
      "tests/fixtures/rust/axiom_generic_probe_extra/src/lib.rs",
      "tests/unit/test_rust_generics_calls.nim.bak",
      "tests/unit/test_rust_generics_calls_v2.nim"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a48Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A48 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a48Companions & @["tests/fixtures/rust/axiom_generic_probe_v2/Cargo.toml"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A48 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a48Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A49 rotation companions (#1736 scalar const operands)":
  let b = lineSet(
    "100644 blob b01\tsrc/cli/merge_cli.nim",
    "100644 blob b02\tsrc/verification/llbc_to_canonical.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/cli/merge_cli.nim",
    "100644 blob a02\tsrc/verification/llbc_to_canonical.nim")
  let a49Companions = @[
    "tests/fixtures/rust/axiom_const_probe/Cargo.lock",
    "tests/fixtures/rust/axiom_const_probe/Cargo.toml",
    "tests/fixtures/rust/axiom_const_probe/README.md",
    "tests/fixtures/rust/axiom_const_probe/axiom_const_probe.llbc",
    "tests/fixtures/rust/axiom_const_probe/src/lib.rs"]
  let a49Delta = @[
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/spec/rust_certified_subset.md",
    "src/cli/merge_cli.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/llbc_to_canonical.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/unit/test_llbc_to_canonical.nim"] & a49Companions

  test "the measured A49 rust-decimal delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a49Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A49 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "tests/fixtures/rust/axiom_const_probe/Cargo.toml.bak",
      "tests/fixtures/rust/axiom_const_probe_v2/Cargo.toml",
      "tests/fixtures/rust/axiom_const_probe/src/lib.rs.bak",
      "tests/fixtures/rust/axiom_const_probe/axiom_const_probe.llbc.bak",
      "tests/fixtures/rust/axiom_const_probe_extra/src/lib.rs",
      "tests/unit/test_llbc_to_canonical.nim.bak",
      "tests/unit/test_llbc_to_canonical_v2.nim"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a49Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A49 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a49Companions & @["tests/fixtures/rust/axiom_const_probe_v2/Cargo.toml"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A49 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a49Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1
suite "adjudicateRotation -- Amendment A50 rotation companions (#1752 submitted spec binding)":
  let b = lineSet(
    "100644 blob b01\tsrc/cli/axiom_engine.nim",
    "100644 blob b02\tsrc/cli/cert_cli.nim",
    "100644 blob b03\tsrc/cli/external_subject_registry.nim",
    "100644 blob b04\tsrc/cli/merge_cli.nim",
    "100644 blob b05\tsrc/cli/proposition_intake.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/cli/axiom_engine.nim",
    "100644 blob a02\tsrc/cli/cert_cli.nim",
    "100644 blob a03\tsrc/cli/external_subject_registry.nim",
    "100644 blob a04\tsrc/cli/merge_cli.nim",
    "100644 blob a05\tsrc/cli/proposition_intake.nim")
  let a50Companions = @[
    "docs/spec/nim_stew_base36_sidecar_contract.md"]
  let a50Delta = @[
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/spec/byo_agent_proposition_contract.md",
    "docs/spec/ci_result_contract.md",
    "docs/spec/schemas/axiom.ci-result.v1.schema.json",
    "src/cli/axiom_engine.nim",
    "src/cli/cert_cli.nim",
    "src/cli/external_subject_registry.nim",
    "src/cli/merge_cli.nim",
    "src/cli/proposition_intake.nim",
    "src/generated/type_registry_metadata.json",
    "tests/cli/test_cert_cli.nim",
    "tests/cli/test_ci_contract.nim",
    "tests/cli/test_proposition_intake.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/unit/test_external_subject_registry.nim"] & a50Companions

  test "the measured A50 submission-binding delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a50Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A50 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "docs/spec/nim_stew_base36_sidecar_contract.md.bak",
      "docs/spec/nim_stew_base36_sidecar_contract_v2.md",
      "src/cli/axiom_engine.nim.bak",
      "src/cli/cert_cli_v2.nim",
      "src/cli/external_subject_registry.nim.bak",
      "src/cli/proposition_intake_v2.nim",
      "tests/cli/test_ci_contract_v2.nim",
      "tests/unit/test_external_subject_registry_v2.nim"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a50Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A50 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a50Companions & @["docs/spec/nim_stew_base36_sidecar_contract_v2.md"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A50 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a50Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A51 rotation companions (#1760 differential control carrier)":
  let b = lineSet(
    "100644 blob b01\tsrc/cli/axiom_engine.nim",
    "100644 blob b02\tsrc/infrastructure/external_ir_materializer.nim",
    "100644 blob b03\tsrc/verification/accounting/run_accounting.nim",
    "100644 blob b04\tsrc/verification/batch_uap/ir_pipeline_runner.nim",
    "100644 blob b05\tsrc/verification/batch_uap/loop_depth_scheduler.nim",
    "100644 blob b06\tsrc/verification/batch_uap/loop_driver.nim",
    "100644 blob b07\tsrc/verification/batch_uap/private/types.nim",
    "100644 blob b08\tsrc/verification/batch_uap/stages.nim",
    "100644 blob b09\tsrc/verification/obligation/verification_decision_authority.nim",
    "100644 blob b10\tsrc/verification/report_engine.nim",
    "100644 blob b11\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/cli/axiom_engine.nim",
    "100644 blob a02\tsrc/infrastructure/external_ir_materializer.nim",
    "100644 blob a03\tsrc/verification/accounting/run_accounting.nim",
    "100644 blob a04\tsrc/verification/batch_uap/ir_pipeline_runner.nim",
    "100644 blob a05\tsrc/verification/batch_uap/loop_depth_scheduler.nim",
    "100644 blob a06\tsrc/verification/batch_uap/loop_driver.nim",
    "100644 blob a07\tsrc/verification/batch_uap/private/types.nim",
    "100644 blob a08\tsrc/verification/batch_uap/stages.nim",
    "100644 blob a09\tsrc/verification/obligation/verification_decision_authority.nim",
    "100644 blob a10\tsrc/verification/report_engine.nim",
    "100644 blob a11\tsrc/cli/merge_cli.nim")
  let a51Companions = @[
    "tests/unit/differential_control_observation_test.nim"]
  let a51Delta = @[
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/spec/ci_result_contract.md",
    "docs/spec/schemas/axiom.ci-result.v1.schema.json",
    "src/cli/axiom_engine.nim",
    "src/infrastructure/external_ir_materializer.nim",
    "src/verification/accounting/run_accounting.nim",
    "src/verification/batch_uap/ir_pipeline_runner.nim",
    "src/verification/batch_uap/loop_depth_scheduler.nim",
    "src/verification/batch_uap/loop_driver.nim",
    "src/verification/batch_uap/private/types.nim",
    "src/verification/batch_uap/stages.nim",
    "src/verification/obligation/verification_decision_authority.nim",
    "src/verification/report_engine.nim",
    "src/cli/merge_cli.nim",
    "src/generated/type_registry_metadata.json",
    "tests/cli/test_ci_result_contract.nim",
    "tests/cli/test_merge_cli.nim"] & a51Companions

  test "the measured A51 differential-control delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a51Delta)

suite "adjudicateRotation -- Amendment A54 rotation companions (#1745 BytesView reproduction status / subject reachability disclosure)":
  let b53 = lineSet(
    "100644 blob b01\tsrc/cli/capability_cli.nim",
    "100644 blob b02\tsrc/cli/external_subject_registry.nim",
    "100644 blob b03\tsrc/cli/merge_cli.nim",
    "100644 blob b04\tsrc/core/parser_utils.nim",
    "100644 blob b05\tsrc/sieve/sieve_rules.nim")
  let h53 = lineSet(
    "100644 blob a01\tsrc/cli/capability_cli.nim",
    "100644 blob a02\tsrc/cli/external_subject_registry.nim",
    "100644 blob a03\tsrc/cli/merge_cli.nim",
    "100644 blob a04\tsrc/core/parser_utils.nim",
    "100644 blob a05\tsrc/sieve/sieve_rules.nim")
  let a53Companions = @[
    "docs/evidence/external_verification_campaign_live_agent_2026-11-13.md"]
  let a53Delta = @[
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/adr/0107-capability-family-adapter-instance-disclosure.md",
    "docs/adr/0126-subject-reachability-disclosure.md",
    "docs/spec/byo_agent_proposition_contract.md",
    "src/cli/capability_cli.nim",
    "src/cli/external_subject_registry.nim",
    "src/cli/merge_cli.nim",
    "src/core/parser_utils.nim",
    "src/generated/type_registry_metadata.json",
    "src/sieve/sieve_rules.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/unit/test_external_subject_registry.nim",
    "tests/unit/test_lane_dispatch_equipped.nim"] & a53Companions

  test "the measured A54 #1745 delta qualifies for ROTATION":
    let adj = adjudicateRotation(h53, b53, h53, some(b53), some(h53), a53Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A54 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "config/spec/nim_libp2p_bytesview_slice.json.bak",
      "config/spec_v2/nim_libp2p_bytesview_slice.json",
      "docs/evidence/external_verification_campaign_live_agent_2026-11-13.md.bak",
      "docs/evidence/external_verification_campaign_live_agent_2026-11-13_v2.md",
      "docs/evidence_extra/external_verification_campaign_live_agent_2026-11-13.md"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h53, b53, h53, some(b53), some(h53),
        a53Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A54 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b53, b53, b53, some(b53), some(b53),
      a53Companions & @["docs/evidence/external_verification_campaign_live_agent_2026-11-13_v2.md"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A54 delta before trust-surface routing":
    let stale = adjudicateRotation(h53, b53, h53, some(b53), some(b53), a53Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1


suite "adjudicateRotation -- Amendment A52 rotation companions (#1750/#1753/#1745 accounting axes)":
  let b = lineSet(
    "100644 blob b10\tsrc/cli/action_plan_cli.nim",
    "100644 blob b11\tsrc/cli/axiom_engine.nim",
    "100644 blob b12\tsrc/cli/capability_cli.nim",
    "100644 blob b13\tsrc/cli/external_subject_registry.nim",
    "100644 blob b14\tsrc/cli/upstream_report_cli.nim",
    "100644 blob b15\tsrc/cli/merge_cli.nim",
    "100644 blob b16\tsrc/core/trusted/pnode_to_canon.nim",
    "100644 blob b17\tsrc/core/trusted/private/obligation_smt_lowering.nim",
    "100644 blob b18\tsrc/verification/accounting/run_accounting.nim",
    "100644 blob b19\tsrc/verification/batch_uap/loop_depth_scheduler.nim",
    "100644 blob b20\tsrc/verification/batch_uap/loop_driver.nim",
    "100644 blob b21\tsrc/verification/batch_uap/stages.nim",
    "100644 blob b22\tsrc/verification/extraction_agreement.nim",
    "100644 blob b23\tsrc/verification/report_engine.nim",
    "100644 blob b24\ttests/unit/phase_x10_accounting_test.nim",
    "100644 blob b25\ttests/unit/test_external_subject_registry.nim",
    "100644 blob b26\ttests/unit/test_lane_dispatch_equipped.nim",
    "100644 blob b27\ttests/unit/test_upstream_report_cli.nim",
    "100644 blob b28\ttests/verification/test_extraction_agreement.nim")
  let h = lineSet(
    "100644 blob a10\tsrc/cli/action_plan_cli.nim",
    "100644 blob a11\tsrc/cli/axiom_engine.nim",
    "100644 blob a12\tsrc/cli/capability_cli.nim",
    "100644 blob a13\tsrc/cli/external_subject_registry.nim",
    "100644 blob a14\tsrc/cli/upstream_report_cli.nim",
    "100644 blob a15\tsrc/cli/merge_cli.nim",
    "100644 blob a16\tsrc/core/trusted/pnode_to_canon.nim",
    "100644 blob a17\tsrc/core/trusted/private/obligation_smt_lowering.nim",
    "100644 blob a18\tsrc/verification/accounting/run_accounting.nim",
    "100644 blob a19\tsrc/verification/batch_uap/loop_depth_scheduler.nim",
    "100644 blob a20\tsrc/verification/batch_uap/loop_driver.nim",
    "100644 blob a21\tsrc/verification/batch_uap/stages.nim",
    "100644 blob a22\tsrc/verification/extraction_agreement.nim",
    "100644 blob a23\tsrc/verification/report_engine.nim",
    "100644 blob a24\ttests/unit/phase_x10_accounting_test.nim",
    "100644 blob a25\ttests/unit/test_external_subject_registry.nim",
    "100644 blob a26\ttests/unit/test_lane_dispatch_equipped.nim",
    "100644 blob a27\ttests/unit/test_upstream_report_cli.nim",
    "100644 blob a28\ttests/verification/test_extraction_agreement.nim")
  let a52Companions = @[
    "config/spec/nim_libp2p_bytesview_slice.json",
    "data/bug_attribution/SPEC-LIBP2P-BV-SLICE.json",
    "docs/evidence/bytesview_current_release_reproduction_2027-01-01.md",
    "docs/spec/bug_attribution_grounds_file.md",
    "docs/spec/nim_libp2p_bytesview_slice_contract.md",
    "docs/spec/upstream_reporting_contract.md",
    "tests/unit/binding_lowering_nest_test.nim",
    "tests/unit/test_bug_attribution_grounds.nim",
    "tests/unit/test_libp2p_bytesview_binding.nim"]
  let a52Delta = @[
    "config/trusted_checker_closure.json",
    "src/cli/action_plan_cli.nim",
    "src/cli/axiom_engine.nim",
    "src/cli/capability_cli.nim",
    "src/cli/external_subject_registry.nim",
    "src/cli/upstream_report_cli.nim",
    "src/cli/merge_cli.nim",
    "src/core/trusted/pnode_to_canon.nim",
    "src/core/trusted/private/obligation_smt_lowering.nim",
    "src/generated/build_metadata.json",
    "src/generated/type_registry_metadata.json",
    "src/verification/accounting/run_accounting.nim",
    "src/verification/batch_uap/loop_depth_scheduler.nim",
    "src/verification/batch_uap/loop_driver.nim",
    "src/verification/batch_uap/stages.nim",
    "src/verification/extraction_agreement.nim",
    "src/verification/report_engine.nim",
    "tests/unit/phase_x10_accounting_test.nim",
    "tests/unit/test_external_subject_registry.nim",
    "tests/unit/test_lane_dispatch_equipped.nim",
    "tests/unit/test_upstream_report_cli.nim",
    "tests/verification/test_extraction_agreement.nim"] & a52Companions

  test "the measured A52 accounting-axes delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a52Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A52 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "docs/spec/nim_libp2p_bytesview_slice_contract.md.bak",
      "docs/spec/upstream_reporting_contract_v2.md",
      "config/spec/nim_libp2p_bytesview_slice.json.bak",
      "tests/unit/test_bug_attribution_grounds_v2.nim",
      "tests/unit/test_libp2p_bytesview_binding.nim.bak",
      "src/cli/run_accounting_v2.nim"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a52Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

suite "adjudicateRotation -- Amendment A53 rotation companions (#1750 fresh-prove projection axes)":
  let b = lineSet(
    "100644 blob b31\tsrc/cli/merge_cli.nim",
    "100644 blob b32\tsrc/verification/accounting/run_accounting.nim",
    "100644 blob b33\tsrc/verification/obligation/verification_decision_authority.nim")
  let h = lineSet(
    "100644 blob a31\tsrc/cli/merge_cli.nim",
    "100644 blob a32\tsrc/verification/accounting/run_accounting.nim",
    "100644 blob a33\tsrc/verification/obligation/verification_decision_authority.nim")
  let a53Companions = @[
    "docs/spec/fresh_prove_contract.md",
    "tests/ci/test_proof_ratchet.nim",
    "tests/unit/test_fresh_prove_verdict.nim",
    "tools/ci/fresh_prove_verdict.nim",
    "tools/ci/proof_ratchet.nim"]
  let a53Delta = @[
    ".github/workflows/axiom-operational-slice.yml",
    "config/trusted_checker_closure.json",
    "data/proof_ratchet_baseline.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/evidence/bytesview_current_release_reproduction_2027-01-01.md",
    "docs/spec/execution_accounting_contract.md",
    "docs/spec/nim_libp2p_bytesview_slice_contract.md",
    "src/cli/merge_cli.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/accounting/run_accounting.nim",
    "src/verification/obligation/verification_decision_authority.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/unit/differential_control_observation_test.nim",
    "tests/unit/phase_x10_accounting_test.nim",
    "tests/unit/test_bug_attribution_display.nim",
    "tests/unit/test_external_subject_registry.nim"] & a53Companions

  test "the measured A53 fresh-prove projection delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a53Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A53 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "docs/spec/fresh_prove_contract.md.bak",
      "docs/spec/fresh_prove_contract_v2.md",
      "tests/ci/test_proof_ratchet.nim.bak",
      "tests/ci/test_proof_ratchet_v2.nim",
      "tests/unit/test_fresh_prove_verdict.nim.bak",
      "tests/unit/test_fresh_prove_verdict_v2.nim",
      "tools/ci/fresh_prove_verdict.nim.bak",
      "tools/ci/fresh_prove_verdict_v2.nim",
      "tools/ci/proof_ratchet.nim.bak",
      "tools/ci/proof_ratchet_v2.nim"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a53Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A53 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a53Companions & @["tools/ci/proof_ratchet_v2.nim"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

suite "adjudicateRotation -- Amendment A55 rotation companions (#1761 cert identity)":
  let b = lineSet(
    "100644 blob b01\tsrc/cli/axiom_engine.nim",
    "100644 blob b02\tsrc/verification/cert_export.nim",
    "100644 blob b03\tsrc/verification/certificate_verifier.nim",
    "100644 blob b04\tsrc/verification/evidence_bundle/bundle_export.nim",
    "100644 blob b05\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/cli/axiom_engine.nim",
    "100644 blob a02\tsrc/verification/cert_export.nim",
    "100644 blob a03\tsrc/verification/certificate_verifier.nim",
    "100644 blob a04\tsrc/verification/evidence_bundle/bundle_export.nim",
    "100644 blob a05\tsrc/cli/merge_cli.nim")
  let a54Companions = @[
    ".github/workflows/fresh-prove-observation.yml",
    "docs/spec/admission_evidence_export_contract.md",
    "docs/spec/evidence_bundle_v2.md"]
  let a54Delta = @[
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "src/cli/axiom_engine.nim",
    "src/cli/merge_cli.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/cert_export.nim",
    "src/verification/certificate_verifier.nim",
    "src/verification/evidence_bundle/bundle_export.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/unit/test_cert_export.nim"] & a54Companions

  test "the measured A55 cert-identity delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a54Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A55 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      ".github/workflows/fresh-prove-observation.yml.bak",
      ".github/workflows/fresh-prove-observation-v2.yml",
      "docs/spec/admission_evidence_export_contract.md.bak",
      "docs/spec/admission_evidence_export_contract_v2.md",
      "docs/spec/evidence_bundle_v2.md.bak",
      "docs/spec/evidence_bundle_v3.md",
      "src/verification/cert_export.nim.bak",
      "src/verification/cert_export_v2.nim",
      "tests/unit/test_cert_export_v2.nim"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a54Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A55 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a54Companions & @["docs/spec/evidence_bundle_v3.md"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A55 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a54Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1

suite "adjudicateRotation -- Amendment A56 rotation companions (#1784 fixed-array signature)":
  let b = lineSet(
    "100644 blob b01\tsrc/core/trusted/rust_canonical.nim",
    "100644 blob b02\tsrc/verification/llbc_to_canonical.nim",
    "100644 blob b03\tsrc/verification/rust_ast_wire.nim",
    "100644 blob b04\tsrc/verification/rust_extraction_agreement.nim",
    "100644 blob b05\tsrc/verification/rust_obligation_render.nim",
    "100644 blob b06\tsrc/cli/rust_lane_cli.nim",
    "100644 blob b07\tsrc/cli/merge_cli.nim")
  let h = lineSet(
    "100644 blob a01\tsrc/core/trusted/rust_canonical.nim",
    "100644 blob a02\tsrc/verification/llbc_to_canonical.nim",
    "100644 blob a03\tsrc/verification/rust_ast_wire.nim",
    "100644 blob a04\tsrc/verification/rust_extraction_agreement.nim",
    "100644 blob a05\tsrc/verification/rust_obligation_render.nim",
    "100644 blob a06\tsrc/cli/rust_lane_cli.nim",
    "100644 blob a07\tsrc/cli/merge_cli.nim")
  let a56Companions = @[
    "docs/spec/llbc_quirks.md"]
  let a56Delta = @[
    "config/trusted_checker_closure.json",
    "docs/adr/0025-gateway-landing-authority.md",
    "docs/spec/rust_certified_subset.md",
    "docs/spec/rust_toolchain_quirks.md",
    "proofs/IR/RustReferenceExtractor.lean",
    "src/cli/merge_cli.nim",
    "src/cli/rust_lane_cli.nim",
    "src/core/trusted/rust_canonical.nim",
    "src/generated/type_registry_metadata.json",
    "src/verification/llbc_to_canonical.nim",
    "src/verification/rust_ast_wire.nim",
    "src/verification/rust_extraction_agreement.nim",
    "src/verification/rust_obligation_render.nim",
    "tests/cli/test_merge_cli.nim",
    "tests/unit/test_llbc_to_canonical.nim"] & a56Companions

  test "the measured A56 fixed-array delta qualifies for ROTATION":
    let adj = adjudicateRotation(h, b, h, some(b), some(h), a56Delta)
    check adj.qualification == rqRotation
    check adj.check.closureChange
    check adj.check.allowlistOk
    check adj.check.oldAnchorOk
    check adj.check.newAnchorOk
    check adj.reasonCode.len == 0

  test "A56 leaves same-directory, exact-prefix, and sibling neighbors outside ROTATION":
    for neighbor in @[
      "docs/spec/llbc_quirks.md.bak",
      "docs/spec/llbc_quirks_v2.md",
      "docs/spec/llbc_quirks_extra.md",
      "src/verification/rust_ast_wire.nim.bak",
      "tests/unit/test_llbc_to_canonical_v2.nim"]:
      checkpoint neighbor
      let adj = adjudicateRotation(h, b, h, some(b), some(h),
        a56Delta & @[neighbor])
      check adj.qualification == rqNone
      check not adj.check.allowlistOk
      check adj.reasonCode == "ROT_ALLOWLIST"

  test "registered A56 companions and an unregistered neighbor leave NORMAL unchanged":
    let adj = adjudicateRotation(b, b, b, some(b), some(b),
      a56Companions & @["docs/spec/llbc_quirks_v2.md"])
    check adj.qualification == rqNormal
    check not adj.check.closureChange
    check adj.check.allowlistOk
    check adj.reasonCode.len == 0

  test "a stale pin still denies the full A56 delta before trust-surface routing":
    let stale = adjudicateRotation(h, b, h, some(b), some(b), a56Delta)
    check stale.qualification == rqRotation
    check stale.check.allowlistOk
    check stale.check.oldAnchorOk
    check not stale.check.newAnchorOk
    check stale.reasonCode == "ROT_NEW_PIN"
    var f = factsWith("h", goValidations)
    f.rotation = some(stale)
    f.trustSurfaceHits = @[TrustSurfaceHit(path: "src/cli/merge_cli.nim", renamedFrom: "")]
    let rec = VerificationRecord(headSha: "h", baseSha: "b",
      requiredChecks: @[okCheck], admission: some(f))
    let verdict = MergeAdmissible(rec, "b")
    check verdict.result == mergeAborted
    check verdict.reasonCode == "ROT_NEW_PIN"
    check dryRunExit(verdict) == 1
