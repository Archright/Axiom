## slice_catalog.nim — CI-quantization S-axis: single editing authority
##
## The SL-01..SL-17 CI slice catalog (id, name, engine mapping, verification
## steps, produces, required policies, input producers, promotion state) is
## defined HERE and only here. Consumers MUST source S-axis facts from this
## module — no hardcoded re-declaration elsewhere:
##   - tools/ci/epoch_transaction_gate.nim (imports SliceCatalog + the epoch
##     4-way binding target declarations below)
##   - config/policy/epoch_manifest.json is the EPOCH STATE record (which
##     slices are implemented in the current epoch) — it must equal this
##     catalog's implemented projection, enforced by the epoch gate.
##
## Epoch promotion transaction — 4-way atomic binding (approved plan S0):
##   epoch promotion transaction =
##       SliceCatalog (SSOT, this file)         src/gate/slice_catalog.nim
##     + Epoch Manifest                         config/policy/epoch_manifest.json
##     + SliceEngine mapping (3 callee workflows)       .github/workflows/{admission-check,
##                                              certificate-mint,
##                                              runner-pool-acceptance}.yml
##     + productionExecutionPin                 config/trusted_writer_set.json
##                                              (trustedAdmissionWorkflowSha —
##                                              repo-observable pin record;
##                                              org-ruleset pin itself is
##                                              outside the repo)
##   ← all four MUST be updated in the same commit (minimum: same PR); any
##     one updated alone = fail-closed (EPOCH_TRANSACTION_INCOMPLETE /
##     EPOCH_TRANSACTION_INCONSISTENT — see the gate tool).
##
## Slice definition rules (approved plan, verbatim semantics):
##   - SL-0713 = a SINGLE entry (SL-07 exactly-once + SL-13 [B2] are
##     inseparable: one-way B2→D6 ordering dependency + single certificate
##     ledger). Do NOT split.
##   - SL-05 and SL-14 are SEPARATE individual entries (merging requires
##     atomicity evidence — none exists yet; default = separate).
##   - SL-06 = required-policy SET slice (LG-001..014 are NOT individual
##     slices — only the set is).
##   - SL-08 = B/H binding (build_sha == B + per-file sha256).
##
## Per-slice fields marked "undetermined" are NOT invented here -
## they are filled by the slice own promotion PR with evidence.
## Data provenance: every verification step cites the EXECUTED file:line
## (measured 2026-09-28 at commit d40eab21f; refreshed for origin/main
## 1441ff76f in the integration-review PR — SL-01/02/03/05/08/09/10/14).
## Engine job patterns name the workflow jobs that house each slice's steps.

import std/math

{.push raises: [].}

type
  SliceStep* = object
    stepNamePattern*: string  # substring matched against `- name:` lines of engine files
    evidence*: string         # measured file:line of the engine step

  EpochSlice* = object
    id*: string                      # "SL-01" .. "SL-17" (SL-0713 merged — see rules)
    name*: string                    # slice semantics (evidence-derived; "undetermined" when not)
    engineFiles*: seq[string]        # callee workflow basenames where this slice fires
    verificationSteps*: seq[SliceStep]  # firing step evidence in the engine
    produces*: seq[string]           # artifacts/records this slice produces
    requiresPolicies*: seq[string]   # config/policy/* consumed by this slice
    inputProducers*: seq[string]     # upstream engine steps/jobs feeding this slice
    executorJobs*: seq[string]       # engine job patterns (verifier job)
    implemented*: bool               # promotion state (epoch manifest equality SSOT)
    retired*: bool                   # retired slice (scope keys may be removed; never fires)
    retiredScopeKeys*: seq[string]   # scope_<key> gates this retirement authorizes removing
    note*: string                    # binding rules / undetermined markers / plan references

const
  SliceCatalog* = [
    # ── admission-check.yml callee chain (GATE A: B-pinned check producer) ──
    EpochSlice(id: "SL-01", name: "admission identity",
      engineFiles: @["admission-check.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "Re-derive admission identity",
                  evidence: ".github/workflows/admission-check.yml:449-500")],
      produces: @["B/H/HEAD_TREE_OID/MERGE_TREE_OID (run env facts)",
                  "mergeTreeDigest (identity chain anchor, ADR-0025 §11)"],
      requiresPolicies: @[],
      inputProducers: @["PR API pulls/{N} (trusted identity source)",
                        "_candidate checkout of H (data-only path)"],
      executorJobs: @["admission-check"],
      implemented: true,
      note: "B/H re-derivation + tree OIDs; base.ref == main fail-closed. Promoted to IMPLEMENTED at epoch N+2 (2026-09-28, epoch_transaction_gate layer-1 closure G1 - catalog+manifest atomic pair). Engine mapping as measured (engine files unchanged): admission-check.yml:205 scope_sl01 derive + :455-456 '[check] Re-derive admission identity' scope gate."),
    EpochSlice(id: "SL-02", name: "derived-closure load (rotation closure sets)",
      engineFiles: @["admission-check.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "Load derived-closure sets",
                  evidence: ".github/workflows/admission-check.yml:1539"),
        SliceStep(stepNamePattern: "Admission predicate evaluation",
                  evidence: ".github/workflows/admission-check.yml:1613 (SL-02 consumer verification legs: all-or-none 4-file + L1 identity + L2 digest/membership inside the predicate step)")],
      produces: @["(consumes + verifies) derived-closure artifact sets (derived-H.txt, derived-B.txt, pin-H.json, identity.json — producer output, all-or-none)"],
      requiresPolicies: @[],
      inputProducers: @["org gate closure job (same-run derived-closure artifact, all-or-none)",
                        "in-place fallback derivation (event-frozen H/B, artifact absent — same ADR C2 authority)"],
      executorJobs: @["admission-check"],
      implemented: true,
      note: "feat/sl02-consumer-binding promotion (ADR-0033): consumer contract expansion - all-or-none 4 files (new identity.json) + L1 identifier binding (candidateHeadSha/baseSha event comparison, 40-hex, pinHeadBlobSha blob@H, runAttempt - run-level error fail-closed) + L2 set completeness (B-fixed deriver --ref H/B re-run digest equality - proof_reconcile_gate oracle-digest verdict binding + git ls-tree(H) per-member blob comparison). Excess members detected only by digest equality (structural check limited to presence lines - contract explicit). In-place fallback H derivation corrected from git rev-parse HEAD (==B, false NORMAL) to the subject head (SL02_PR_HEAD, merge_group event G parent2 - #667 rotation-aligned merge) + pin-H from git show H:TWS (H pin, not B pin) + H object bounded fetch (identity-step precedent). Negative T1-T6 measured: tests/ci/test_sl02_consumer_binding.nim + tests/cli/test_merge_cli.nim regression."),
    EpochSlice(id: "SL-03", name: "evidence validity (D9 staging + subject + witness)",
      engineFiles: @["admission-check.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "Stage D9 evidence",
                  evidence: ".github/workflows/admission-check.yml:512-577"),
        SliceStep(stepNamePattern: "Register subject",
                  evidence: ".github/workflows/admission-check.yml:585-619"),
        SliceStep(stepNamePattern: "Attest witness-only",
                  evidence: ".github/workflows/admission-check.yml:627-650")],
      produces: @["data/trusted/evidence/draft-assembled.json (axiom.attestation.evidence.v1)",
                  "subjectId (64-hex) + data/trusted/evidence/<subjectId>.json (final record)",
                  "witness.json + witness.sha256"],
      requiresPolicies: @[],
      inputProducers: @["data/certification/evidence-draft.json (B-pinned draft)",
                        "_candidate tree funcSource byte-match (@H)",
                        "B-built bin/ax + ircheck (SL-08 artifact)"],
      executorJobs: @["admission-check"],
      implemented: true,
      note: "D9 staging (inline port of tools/ci/assemble_d9_evidence.sh, deleted CI=0 cutover) + subject-register + witness-only; B-built ax re-derives subjectId; no GITHUB_TOKEN (no network). Promoted to IMPLEMENTED at epoch N+3 (2026-09-28, epoch_transaction_gate layer-1 closure G1 - catalog+manifest atomic pair). Engine mapping as measured (engine files unchanged): admission-check.yml:518-519 scope_sl03 alone + :591-592/:633-634 sl08 and sl03."),
    EpochSlice(id: "SL-04", name: "certificate validity (mint [X] checks — P1/P2/P4)",
      engineFiles: @["certificate-mint.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "(P1) [X]1 artifact identity",
                  evidence: ".github/workflows/certificate-mint.yml:793"),
        SliceStep(stepNamePattern: "(P2) [X]2 file digest",
                  evidence: ".github/workflows/certificate-mint.yml:834"),
        SliceStep(stepNamePattern: "(P4) [X]3 field binding",
                  evidence: ".github/workflows/certificate-mint.yml:886")],
      produces: @["certificate.json validity verdict (artifact identity + file digest + field binding == re-derived value)"],
      requiresPolicies: @[],
      inputProducers: @["subject-certificate-<run_attempt> artifact (prepare, SL-12)",
                        "admission-check-<PR> witness artifact (SL-03)"],
      executorJobs: @["certificate-mint (publish stage)"],
      implemented: true,
      note: "SL-04 = certificate VALIDITY (mint-owned [X] chain) - witness-only belongs to SL-03 (mapping corrected). SL-0713 is D6 issuance ceremony + [B2], a separate entry. No sl04 scope flag in admission-check.yml (mint-owned - outside callee scope). Promoted to IMPLEMENTED at epoch N+5 (2026-09-29, epoch_transaction_gate layer-1 closure G1+G2b - catalog+manifest atomic pair + non-pin engine change promotion). Engine mapping newly measured: certificate-mint.yml publish gained '[slice-engine] Load epoch manifest implementedSlices (contents API @B - scope authority)' - scope_sl04 gate limits (P1) [X]1 artifact identity(:793), (P2) [X]2 file digest(:834), (P4) [X]3 field binding(:886); (P0)/(P5)/(P6)/(P7) gated by scope_sl0713 NO-FIRE (SL-0713 not settled - D6/[B2] wait for a separate promotion). Catalog evidence lines corrected to current lines after N+4 slice-engine insertion (+54) drift. C5/C1 contract amendment: prepare self-build (contract exception C1) removed -> consumes admission lane build-base-artifacts (B-bound bytes, build_sha==B + per-file sha256) - publish [X]1..5 binding verification path unchanged (only source changed; ADR-0026 C1 amendment 2026-09-29)."),
    EpochSlice(id: "SL-05", name: "admission predicate evaluation",
      engineFiles: @["admission-check.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "Admission predicate evaluation",
                  evidence: ".github/workflows/admission-check.yml:855-943")],
      produces: @["admission-verdict.log",
                  ".axiom/gate_history.jsonl (canonical merge-admission journal)"],
      requiresPolicies: @["config/policy/merge_admission.json (consumed via ax merge --dry-run)"],
      inputProducers: @["witness (SL-03)",
                        "derived-closure sets (SL-02 load, org gate, pre-gate optional, all-or-none)"],
      executorJobs: @["admission-check"],
      implemented: true,
      note: "MergeAdmissible verdict IS the required check conclusion — `ax merge N --dry-run` exits 0 on GO, non-zero on NOT-ADMIT/run-level failure, and the step's exit projects onto the check. Fires on BOTH pull_request and merge_group (merge_group re-anchored by run head parent2 → PR resolution via the GitHub API; head_ref string parsing forbidden — ADR-0027 P1). Predicate inputs: admission facts snapshot + base freshness (V.baseSha == AXIOM_MAIN_SHA; BASE_UNRECORDED/STALE_BASE deny). Axiom decides, GitHub enforces at merge time (strict / queue invalidation — ADR-0027 P3/R2). SL-14 is a SEPARATE slice."),
    EpochSlice(id: "SL-06", name: "required policy set (LG-001..014)",
      engineFiles: @["admission-check.yml"],
      verificationSteps: @[],
      produces: @[],  # undetermined - policy set consumption outcome
      requiresPolicies: @["config/policy/landing_required_gateway_tests.json (LG-001..014 — the SET is one slice; ids are NOT individual slices)"],
      inputProducers: @[],  # undetermined
      executorJobs: @["admission-check"],
      implemented: false,
      note: "Evidence: docs/adr/0025-gateway-landing-authority.md:269. Policy set consumed via evaluation gates - no dedicated engine step yet (undetermined)."),
    # ── certificate-mint.yml chain (D6 exactly-once publish authority) ──
    EpochSlice(id: "SL-0713", name: "certificate continuity publish (D6 exactly-once + [B2])",
      engineFiles: @["certificate-mint.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "(P0) Publish activation guard",
                  evidence: ".github/workflows/certificate-mint.yml:1014"),
        SliceStep(stepNamePattern: "(P5) [B2] (b) canonical tree identity",
                  evidence: ".github/workflows/certificate-mint.yml:1284"),
        SliceStep(stepNamePattern: "(P6) [B2] (c) gateway lane conclusion",
                  evidence: ".github/workflows/certificate-mint.yml:1337"),
        SliceStep(stepNamePattern: "(P7) D6 + FF-CAS quarterly reconciliation",
                  evidence: ".github/workflows/certificate-mint.yml:1387")],
      produces: @["certificate.json (published, signed)",
                  "axiom/certificates side-ref ledger append (FF-CAS, exactly-once)"],
      requiresPolicies: @[],
      inputProducers: @["subject-certificate-<run_attempt> artifact (prepare, SL-12)",
                        "tested-tree-digest artifact (gateway lane, SL-10)",
                        "admission-check-<PR> artifact (SL-03 witness)"],
      executorJobs: @["certificate-mint (publish stage)"],
      implemented: true,
      note: "SL-07 + SL-13 merged as ONE entry (exactly-once + [B2] inseparable: one-way B2->D6 ordering + single certificate ledger). Splitting the SINGLE ledger = fail. Promoted to IMPLEMENTED at epoch N+7 (2026-10-01, epoch_transaction_gate layer-1 closure G1 - catalog+manifest atomic pair; certificate-mint.yml unchanged -> G2b not triggered, productionExecutionPin unchanged). Attribution corrected: (P1)/(P2)/(P4) are SL-04 (scope_sl04 gate - measured :1079/:1122/:1181) -> deduplicated here. Engine gate measured: scope_sl0713 in 4 places - (P0) :1014, (P5) :1284, (P6) :1337, (P7) :1387 (corrected to current lines after N+6 C5/C1 amendment, merge_group binding, toolchain scope follow-ups). (P7) = ax cert ledger-append: D6 idempotent (rerun 0) + FF-CAS 3-branch reconciliation + exactly-once (first=1/rerun=0) - refs/heads/axiom/certificates side-ref append-only. Precedents: ADR-0025 Amendment C section C.5 (mode=none/derivedEmpty candidate [B2](c) reconciliation memo) + docs/evidence/sl0713_promotion_binding_2026-10-01.md (D6/[B2] readiness + permanent append blast-radius decision)."),
    EpochSlice(id: "SL-12", name: "certificate mint prepare (B-built sign ceremony)",
      engineFiles: @["certificate-mint.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "(4) Verify + normalize witness",
                  evidence: ".github/workflows/certificate-mint.yml:591"),
        SliceStep(stepNamePattern: "(5) Cert artifact digest + manifest + upload",
                  evidence: ".github/workflows/certificate-mint.yml:639")],
      produces: @["certificate.json + cert-manifest.txt (DATA-ONLY subject-certificate-<run_attempt> artifact - no executable binary; publish trusted bin/ax is resolved independently by SL-22 outside the artifact)"],
      requiresPolicies: @["config/trusted_writer_set.json (TrustedWriterSet@B, step 2a)"],
      inputProducers: @["admission-check-<PR> artifact (witness, run-scoped)",
                        "PR API B/H (pre-landing mint — no M)"],
      executorJobs: @["certificate-mint (prepare stage)"],
      implemented: true,
      note: "Authority normality [B1]: the SINGLE build site = admission lane build-base-artifacts (B-built only; C5/C1 contract amendment 2026-09-29 - prepare consumes self-build, see SL-04 note). Promoted to IMPLEMENTED at epoch N+4 (2026-09-29, epoch_transaction_gate layer-1 closure G1+G2b - catalog+manifest atomic pair + non-pin engine change requires the promotion, gate G2a/G2b split based on PR #326). Engine mapping G-new measured: certificate-mint.yml prepare gained '[slice-engine] Load epoch manifest implementedSlices (B tree - scope authority)' - scope_sl12 gate covers (4) Verify + normalize witness(:591), (5) Cert artifact digest + manifest + upload(:639), (5b) Upload subject-certificate artifact (trusted-name) same gate ((5b) has if-no-files-found: error - must be turned off with (5) to preserve NO-FIRE meaning). TWS/pin values unchanged (admission blob unchanged - G2b path)."),
    EpochSlice(id: "SL-08", name: "B/H binding (build_sha == B + per-file sha256)",
      engineFiles: @["admission-check.yml", "certificate-mint.yml", "runner-pool-acceptance.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "Verify artifact manifest",
                  evidence: ".github/workflows/admission-check.yml:409-433"),
        SliceStep(stepNamePattern: "(P2) [X]2 file digest",
                  evidence: ".github/workflows/certificate-mint.yml:780-799 (cert_sha256 + build_sha == B)"),
        SliceStep(stepNamePattern: "Verify candidate consumption",
                  evidence: ".github/workflows/runner-pool-acceptance.yml:550 (gateway-shard manifest digest binding)")],
      produces: @["manifest.txt (build_sha + per-file sha256 bindings)"],
      requiresPolicies: @[],
      inputProducers: @["build-base-artifacts (B-built bin/ax + ircheck + manifest)"],
      executorJobs: @["build-base-artifacts", "admission-check", "certificate-mint (publish)", "gateway-shard"],
      implemented: true,
      note: "Promoted to IMPLEMENTED at the first active epoch N+1 (2026-09-28, epoch_transaction_gate layer-1 closure G1 - catalog+manifest atomic pair). Engine mapping confirmed (3 engines measured): admission-check ':415 [check] Verify artifact manifest' + certificate-mint ':780 (P2) [X]2 file digest' + runner-pool-acceptance ':550 Verify candidate consumption'. Canonical verifier = tools/ci/verify_b_artifact.sh (tracked, testable implementation of the '[check] Verify artifact manifest' predicate); the inline step is the same contract implementation."),
    # ── runner-pool-acceptance.yml lane (gateway 8-way + A3) ──
    EpochSlice(id: "SL-09", name: "gateway shard partition (8-way K=8)",
      engineFiles: @["runner-pool-acceptance.yml", "certificate-mint.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "Run gateway shard",
                  evidence: ".github/workflows/runner-pool-acceptance.yml:1098 (gateway-shard job)"),
        SliceStep(stepNamePattern: "Verify identity set",
                  evidence: ".github/workflows/runner-pool-acceptance.yml:1216 (gateway-identity-gate job)"),
        SliceStep(stepNamePattern: "Run reconcile gate",
                  evidence: ".github/workflows/runner-pool-acceptance.yml:1307 (proof-reconcile job)"),
        SliceStep(stepNamePattern: "(P6) [B2] (c) gateway lane conclusion",
                  evidence: ".github/workflows/certificate-mint.yml:2224 (B2 (c) consumes the exact gateway lane job/skip set)")],
      produces: @["executed-shard-<n>.json (axiom/ci-executed/v1)",
                  "gateway-junit-shard-<n> (build/gateway-junit.xml)",
                  "identity-set verdict (union == landing policy set + pairwise disjoint - junit consumption verdict, EXPECTED_GATEWAY_TESTS ALL|EMPTY)"],
      requiresPolicies: @[],
      inputProducers: @["candidate-arm64 artifact (candidate-build-arm — compile=0)", 
                        "decision record (select — SL-10)"],
      executorJobs: @["gateway-shard (matrix shard 0..7)", "gateway-identity-gate", "proof-reconcile"],
      implemented: true,
      note: "K=8 fixed partition (ADR-0023 A1.8 - POLICY dial forbidden); A3 executed records bind to decisionHash. Epoch N+6 (SL-10 promotion PR) attribution corrected: 'Verify identity set' + 'Run reconcile gate' consume SL-09 outputs (junit/executed - gateway-junit-shard-*/executed-shard-*) as post-verification - attributed to SL-09 (measured: gateway-identity-gate needs [gateway-shard], proof-reconcile needs [gateway-shard]; SL-10 = select alone, self-contained). Promoted at N+21 with the executed-jobs skipped(not_selected) contract; B2 (c) claimed as an SL-09 consumption point because it now reads the exact gateway lane job/skip set from the selector decision."),
    EpochSlice(id: "SL-10", name: "gateway decision identity (A3 decision envelope)",
      engineFiles: @["runner-pool-acceptance.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "Run selector",
                  evidence: ".github/workflows/runner-pool-acceptance.yml:212 (select job steps)")],
      produces: @["decision.json + decisionHash (axiom/ci-select-decision/v1)",
                  "tested-tree-digest artifact (landing candidate tree)"],
      requiresPolicies: @[],
      inputProducers: @[],  # self-contained - consumes no other job output (checkout + event context only; B/H are PR/push event fields)
      executorJobs: @["select"],
      implemented: true,
      note: "Epoch N+6 promotion (first runner-pool gate increment). Attribution corrected: only select is SL-10 - measured runner-pool-acceptance.yml DAG: select consumes zero other job outputs (decision/blob base/head = checkout+events), and downstream (ci-bootstrap/candidate-build-arm/gateway-shard/identity-gate/proof-reconcile) consume select outputs one-way. 'Verify identity set'(:655)/'Run reconcile gate'(:712) consume SL-09 outputs (junit/executed) -> SL-09 attribution. proof_reconcile_gate (tools/ci) = A3 executor (decision vs executed exact-set) - attributed to SL-09. identity-set verdict (old 'union == 86') moved to SL-09 produces - actual verdict = union == landing policy set (config/policy/landing_required_gateway_tests.json, Phase-3 re-tiering)."),
    # ── verdict observation surface (separate from SL-05 — no atomicity evidence) ──
    EpochSlice(id: "SL-14", name: "verdict observation surface (records upload + landing trigger)",
      engineFiles: @["admission-check.yml"],
      verificationSteps: @[],
      produces: @["admission-check-<PR> artifact (witness + verdict log + gate history)",
                  "landing-trigger Check Run (external_id = admission-check-<PR>, Landing App trigger evidence)",
                  "(provisioning) Upload admission records — `if: always()` step, non-verification",
                  "(provisioning) Post landing-trigger Check Run — `if: always()` step, non-verification"],
      requiresPolicies: @[],
      inputProducers: @["admission-verdict.log + witness (SL-05/SL-03)"],
      executorJobs: @["admission-check"],
      implemented: false,
      note: "SL-05/SL-14 separate by default (no atomicity evidence for bundling - planning rule). Upload/Check-Run steps are provisioning/observation (if: always()) - not verification steps, so excluded from verificationSteps (I-3: always() steps must not be registered as slice verification)."),
    # ── planned slices without measured engine mapping (registered ahead) ──
    EpochSlice(id: "SL-11", name: "undetermined (plan-defined; engine mapping pending promotion)",
      engineFiles: @[],
      verificationSteps: @[],
      produces: @[],
      requiresPolicies: @[],
      inputProducers: @[],
      executorJobs: @[],
      implemented: false,
      note: "SL-11 properties undetermined - to be fixed with measured evidence in the promotion PR (not invented)."),
    EpochSlice(id: "SL-15", name: "admission evidence identity reuse (Evidence CAS HIT/MISS)",
      engineFiles: @["admission-check.yml", "certificate-mint.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "[check] Attest witness-only (B-built ax kernel, H-derived data)",
                  evidence: ".github/workflows/admission-check.yml:917-993 (SL-15 CAS env arming + evidence-record fail-closed assert; the attest chain stages a-f themselves are SL-03's verification)"),
        SliceStep(stepNamePattern: "(P7b) [SL-15] evidence record → evidence CAS ledger append (exactly-once)",
                  evidence: ".github/workflows/certificate-mint.yml:1518-1605 (exactly-one + expired=false artifact lookups; evidenceKey/sha256(payload)/bundle-wire==witness semantic.evidenceDigest binding; idempotent ledger append)")],
      produces: @["evidence-record-<candidate head>-<run_attempt> artifact",
                  "refs/heads/axiom/evidence-cas record (durable evidence side-ref)"],
      requiresPolicies: @[],
      inputProducers: @["witness (SL-03)", "admission B-built ax (SL-08)"],
      executorJobs: @["admission-check", "certificate-mint (publish stage)"],
      implemented: false,
      retired: true,
      retiredScopeKeys: @["sl15"],
      note: "RETIRED at epoch N+18 (2026-12-04): the remote evidence-cas runtime was purged; admission-check emits no evidence record, certificate-mint P7b is gone, and the local evidence transport is not a landed slice. Historical promotion: feat/admission-identity-reuse promotion: attestation_orchestrator planEvidenceCas/attestWitnessChainCas (HIT = section 15.3 sanctioned skip of stages b+c after full re-verification; MISS = fresh production + record emission) are consumed by admission-check attest and certificate-mint publish. Key-soundness: EvidenceKey excludes verifier artifact digest from identity - tools/hermetic_build.nim stamps BuildEnvGitHash/BuildDate into the binary, so the same tree rebuilt produces different bytes and hashing would cause a false MISS every CI run; artifact digest is stored only as record-level integrity metadata (see evidence_cas.nim)."),
    EpochSlice(id: "SL-16", name: "undetermined (plan-defined; engine mapping pending promotion)",
      engineFiles: @[],
      verificationSteps: @[],
      produces: @[],
      requiresPolicies: @[],
      inputProducers: @[],
      executorJobs: @[],
      implemented: false,
      note: "SL-16 properties undetermined - to be fixed with measured evidence in the promotion PR (not invented)."),
    EpochSlice(id: "SL-17", name: "undetermined (plan-defined; engine mapping pending promotion)",
      engineFiles: @[],
      verificationSteps: @[],
      produces: @[],
      requiresPolicies: @[],
      inputProducers: @[],
      executorJobs: @[],
      implemented: false,
      note: "SL-17 properties undetermined - to be fixed with measured evidence in the promotion PR (not invented)."),
    EpochSlice(id: "SL-18", name: "test-judgment CAS (s1a judgment reuse — §15.3-class REUSED basis)",
      engineFiles: @["admission-check.yml", "certificate-mint.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "[check] Judgment CAS plan (s1a judgment reuse, SL-15 scope)",
                  evidence: ".github/workflows/admission-check.yml:735-767 (read-only ledger consult through the B-built ax; REUSED decision file → the GO-critical loop's sanctioned skip; EXECUTED → the evidence file is required at the armed attest)"),
        SliceStep(stepNamePattern: "(P7c) [SL-15] judgment record → judgment CAS ledger append (exactly-once)",
                  evidence: ".github/workflows/certificate-mint.yml:1695-1781 (exactly-one + expired=false artifact lookups; record identity + §5-(d) witness byte binding; idempotent ledger append with MINT_JUDGAPPEND_COUNT)")],
      produces: @["judgment-record-<candidate head>-<run_attempt> artifact",
                  "judgment record on refs/heads/axiom/evidence-cas (durable judgment side-ref)"],
      requiresPolicies: @[],
      inputProducers: @["s1a golden test judgment flush (GO-critical loop)",
                        "witness .semantic.judgment binding (SL-03 attest)",
                        "admission B-built ax (SL-08)"],
      executorJobs: @["admission-check", "certificate-mint (publish stage)"],
      implemented: false,
      retired: true,
      retiredScopeKeys: @["sl15"],
      note: "RETIRED at epoch N+18 (2026-12-04): judgment-plan/P7c/P7c-x are gone; the judgment library remains for M-tree identity/validator tests but is no longer a CI slice. Historical promotion: feat/judgment-cas-s1a promotion: verification/judgment_cas.nim 9-component closure identity (contract docs/spec/test_judgment_cas_contract.md section 4) + section 5 five-condition re-verification + fail-closed EXECUTED regression (section 6) are consumed by the admission-check plan step and certificate-mint P7c exactly-once append. Scope reuses the SL-15 (s1a golden block) gate - SL-18 is the test-judgment reuse mechanism itself (reclassification of judgment, not fresh-execution evidence - contract section 2). Non-pin engine (certificate-mint.yml) change is claimed by this slice promotion (G2b path 1); the pinned engine (admission-check.yml) is in the same transaction as the TWS record + manifest pin (G2a - ba827508f3ff7df4048703c54665532fa02e7394)."),
    EpochSlice(id: "SL-19", name: "third-party action generation cutover (node24 pin rotation)",
      engineFiles: @["admission-check.yml", "certificate-mint.yml", "runner-pool-acceptance.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "[build] Checkout B only (base.sha",
                  evidence: ".github/workflows/admission-check.yml:251 (build-base-artifacts — the step whose uses: carries the rotated checkout pin)"),
        SliceStep(stepNamePattern: "Checkout B only (trusted config/tree",
                  evidence: ".github/workflows/certificate-mint.yml:1288 (publish — rotated checkout pin carrier)"),
        SliceStep(stepNamePattern: "Upload tested-tree-digest",
                  evidence: ".github/workflows/runner-pool-acceptance.yml:347 (select — rotated upload-artifact pin carrier)")],
      produces: @["node24-generation action pin surface (checkout v7.0.1 @3d3c42e5 · upload-artifact v7.0.2 @cf430e03 · download-artifact v8.0.2 @9000827c · cache save/restore v6.1.0 @55cc8345 - 40-hex SHA + version comment)"],
      requiresPolicies: @[],
      inputProducers: @["actions/* latest release tag -> tag-object dereference (commit SHA measured - 2026-11-02 rotation snapshot)"],
      executorJobs: @["build-base-artifacts", "certificate-mint (publish)", "select"],
      implemented: true,
      note: "AGENTS.md 2.5 coherent generation transition (CI Epoch Cutover protocol): external action pins rotated from the node20 generation (checkout v4.4.0, upload/download-artifact v4, cache v4) to the node24 generation. Measured inventory (2026-11-02, rg -n 'uses:' .github/ exhaustive): checkout x39 (@11d5960a v4.4.0 x37 + @11bd7190 v4.2.2 observation.yml outlier x2 -> v7.0.1 @3d3c42e5 unified), upload-artifact x29 (v4 @ea165f8d -> v7.0.2 @cf430e03), download-artifact x24 (v4 @d3f86a10 -> v8.0.2 @9000827c), cache save/restore x7 (v4 @0057852b -> v6.1.0 @55cc8345 - save 3 + restore 4); node24 already-pinned create-github-app-token @64ab729a x6 and dependabot/fetch-metadata x1 untouched. Deferred x6 - gateway-jobs-measure.yml (checkout x2, upload x1, cache save x1) and hardware-falsification-smoke.yml (checkout x2) lost CONTROLLED registration in base policy v91 (held by v12 - FROZEN .github/** glob absorbed, v52 decision #18 6-path re-registration not included) -> SURFACE_FORBIDDEN -> wait for a re-registration policy PR (Owner authority - 2-stage policy PR precedent); this PR preserves those 5 old-generation pins to keep the gate green. 4-way binding: admission-check.yml blob f0bb8fb5 = TWS trustedAdmissionWorkflowSha = manifest productionExecutionPin same diff (G2a) + this entry G1 (engineFiles 3 kinds claim the certificate-mint/runner-pool rotation - G2b). Parameter compatibility measured: artifact-ids:, archive:, digest-mismatch: usage 0 - download v5 path fix (by-ID only), upload v7 direct upload (opt-in), v8 digest default do not touch the consumed surface; checkout allow-unsafe-pr-checkout guard active since v4.4.0 - v7 rotation is behavior-neutral (fork-PR checkout dependency 0 measured). download v8 digest-mismatch default error (old warn): continue-on-error soft downloads in 5 places (ci-cache-publisher nimcache carrier, lane fold x3, runner-pool derived-closure soft x1, closure-watcher drift findings x1) absorb step failure via continue-on-error and downstream judges existence (in-place fallback, body defect noted) -> J3 fail-open preserved (no adjustment); hard-judgment downloads stay fail-closed per contract (lane judgment fail-closed on landing, SL-02 all-or-none digest equality)."),
    EpochSlice(id: "SL-20", name: "repository surface admission (Surface Truth Epoch VS-1 — B-built guard, base policy @B x changed paths, PR/MG equal verdict)",
      engineFiles: @["admission-check.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "[SL-20] Repository surface admission",
                  evidence: ".github/workflows/admission-check.yml:1017-1110 (attest job2 — [check] [SL-20] step; scope list wiring :942 sl20=SL-20; Gate A B-tree guard compile + base policy read by object @B + PR files-API census (head-pinned, 30-page fail-closed cap) / merge_group B-vs-G exact two-commit tree diff after a depth-1 object-sha-bounded fetch — the same judge and the same policy SSOT on both venues)")],
      produces: @["admission-check required-check verdict contribution (surface admission FAIL fails the required check — merge blocked; no separate artifact: the verdict IS the gate)"],
      requiresPolicies: @["config/repository_surface.json (surface policy SSOT v99 — single-class registration per path, resolutionOrder, selfAmendment.allowedPaths + version-increase contract)"],
      inputProducers: @["epoch manifest implementedSlices → slice-engine scope_sl20 (SL-08's engine authority)",
                        "GitHub PR files API / merge_group payload (platform census — the changed-path set)",
                        "base policy @B (workspace-root executor checkout, read by git object sha)"],
      executorJobs: @["admission-check"],
      implemented: true,
      note: "Surface Truth Epoch VS-1 (Owner decision #21, 2026-11-16 - fully approve the parts that need authority delegation): connect declaration (FROZEN/CONTROLLED policy) = judgment (surface_guard v2) = enforcement (FAIL inside required check) to the actual merge path. guard v2 contract: exactly one registration per path (exact duplicate in policy -> POLICY_INVALID, classResolutionOrder legacy ignored), rename judged on both ends (R -> new ADD + old DELETE), selfAmendment 4 conditions (head provides, base allowedPaths non-empty, violating path in allowedPaths, head version > base version - AMENDED reclassification only when all hold). After settlement, base v98 legacy duplicate is structurally POLICY_INVALID - the Phase 1 PR own repository_surface.yml (non-required observation) FAIL is an accepted transition cost (v86/v89/v90/v96/v98 precedent; normal after landing with base=v99). 4-way binding: admission-check.yml blob 69d110b9 = TWS trustedAdmissionWorkflowSha = manifest productionExecutionPin same diff (G2a) + this entry G1 (engineFiles). Double NO-FIRE basis: (1) base(main) manifest N+8 generation - scope_sl20=false so the step does not fire; (2) org gate callee pin c021c338 executes the old blob - Phase 2 pin rotation must move to the landing SHA before SL-20 becomes the active generation. No fire = no executed record = no surface claim holds (I-5 fail-closed - not a disguised green). Operational proof is the Phase 3 negative/positive probe: FROZEN-path-violating PR required check FAIL + merge blocked, and CONTROLLED-change PR SL-20 PASS observed, only then DEBT#538/#542 closes."),
EpochSlice(id: "SL-21", name: "producer closure admission (required-context producer identity — policy @B x G producer tuples)",
      engineFiles: @["admission-check.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "[SL-21] Producer closure admission",
                  evidence: ".github/workflows/admission-check.yml:1149-1533 (attest job2 — [check] [SL-21] step; scope list wiring :956 sl21=SL-21; policy read by object @B (requiredValidations[] + requiredWorkflowDetection.verdictJob = 7 expected tuples) x G enumeration (python3+PyYAML, duplicate-key-strict, 200-file / 1MiB caps) — landing venue only)")],
      produces: @["admission-check required-check verdict contribution (producer closure FAIL fails the required check — merge blocked; no separate artifact: the verdict IS the gate)"],
      requiresPolicies: @["config/policy/merge_admission.json (requiredValidations[] + requiredWorkflowDetection — the expected producer tuples; consumed by object @B, no schema change)"],
      inputProducers: @["epoch manifest implementedSlices → slice-engine scope_sl21 (SL-08's engine authority)",
                        "merge_group head G (_candidate checkout — the enumerable producer set)",
                        "base policy @B (workspace-root executor checkout, read by git object sha)"],
      executorJobs: @["admission-check"],
      implemented: true,
      note: "Producer closure (VS-Authority separation, 2026-11-18): judges whether the 7 required contexts bound in policy at B are produced by G with exactly those (workflowPath, job) tuples, whether the job can be skipped by dependency outcome (always()/!cancelled() exact match + needs alone forbidden), and whether on.merge_group matches the queue event (main, checks_requested). callee (workflow_call only) jobs do not publish a top-level context - attest / admission-check != admission-check (docs/evidence/ci_runner_bootstrap_disable_updates_2026-10-27.md:380). reason codes: PRODUCER_POLICY_UNPARSABLE, ENUM_INCOMPLETE, PRODUCER_MISSING, PRODUCER_UNEXPECTED, PRODUCER_AMBIGUOUS, PRODUCER_SKIPPABLE, PRODUCER_TRIGGER_MISSING. 4-way binding: admission-check.yml blob 13bd4e55 = TWS trustedAdmissionWorkflowSha = manifest productionExecutionPin same diff (G2a) + this entry G1 (engineFiles). Boot order: base(main) manifest N+9 lacks SL-21 -> scope_sl21=false so it does not fire (pin 35b453c0 also executes the old blob) - active only after a follow-up PR callee pin rotation."),
    EpochSlice(id: "SL-22", name: "artifact-binary isolation (publish trusted B supply; data-only subject-certificate artifact)",
      engineFiles: @["certificate-mint.yml"],
      verificationSteps: @[
        SliceStep(stepNamePattern: "(P1) [X]1 artifact identity",
                  evidence: ".github/workflows/certificate-mint.yml:1618-1693 (DATA-ONLY extraction — exactly certificate.json + cert-manifest.txt; a pre-uploaded bin/ax member is never extracted and never a command path)"),
        SliceStep(stepNamePattern: "(P3) Bin/ax supply",
                  evidence: ".github/workflows/certificate-mint.yml:1745-1775 (trusted supply resolution - scope_sl22 gate: (1) setup-axiom-toolchain B-layer exact hit + --check-provenance, (2) else B-checkout make -f ci/checker.mk ci-compile-ax + re-verify; the artifact directory is not an execution input)")],
      produces: @["data-only subject-certificate-<run_attempt> artifact (certificate.json + cert-manifest.txt — no executable member)",
                  "trusted bin/ax resolution at publish (B-layer exact hit + provenance | B-checkout ci-compile-ax build; B-anchored provenance re-derived before use)"],
      requiresPolicies: @[],
      inputProducers: @["setup-axiom-toolchain (B-layer cache restore — acceleration only, never evidence)",
                        "B checkout (cold-fallback build authority; workspace HEAD == B asserted before the build)",
                        "subject-certificate-<run_attempt> artifact (DATA ONLY — consumed as data, never executed)"],
      executorJobs: @["certificate-mint (publish stage)"],
      implemented: true,
      note: "VS artifact closure (2026-11-18): structurally closes the defect where a pre-uploaded subject-certificate-<attempt> bin/ax becomes the command path of the contents:write publish. prepare (5b) removes bin/ax from the upload list so the artifact is data-only (certificate.json + cert-manifest.txt); publish (P1) extracts only the two declared data members, and (P3) resolves the trusted B supply independently of the artifact - (1) setup-axiom-toolchain B-layer exact hit (b-cache-hit=true) + --check-provenance pass, (2) otherwise build with make -f ci/checker.mk ci-compile-ax from a B checkout (HEAD==B) and re-verify. Neither branch executes artifact bytes (cache = acceleration, never evidence - acceptance is provenance re-derivation). Promoted to IMPLEMENTED at epoch N+10 (2026-11-18, epoch_transaction_gate layer-1 closure G1+G2b path 1 - catalog+manifest atomic pair + non-pin engine certificate-mint.yml change claimed; productionExecutionPin unchanged - admission-check.yml untouched). Engine mapping measured: publish '[slice-engine] Load epoch manifest implementedSlices' scope list adds sl22=SL-22 + (P3) limited to fire by scope_sl22 gate.")
  ]

# ═══════════════════════════════════════════════════════════════════════════
# Epoch 4-way binding targets — declared HERE (single editing authority).
# The org-ruleset productionExecutionPin itself lives outside the repo; its
# repo-observable record is config/trusted_writer_set.json field
# trustedAdmissionWorkflowSha (content-addressed git blob sha of
# admission-check.yml, ADR-0022 §5 — updated atomically with the workflow).
# ═══════════════════════════════════════════════════════════════════════════

const
  EpochSliceCatalogPath* = "src/gate/slice_catalog.nim"
  EpochManifestPath* = "config/policy/epoch_manifest.json"
  EngineMappingDir* = ".github/workflows"
  EngineMappingFiles* = [
    "admission-check.yml",
    "certificate-mint.yml",
    "runner-pool-acceptance.yml"
  ]
  ProductionPinRecordPath* = "config/trusted_writer_set.json"
  ProductionPinRecordField* = "trustedAdmissionWorkflowSha"

{.pop.}