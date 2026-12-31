# Axiom-core Local CI Pipeline
# GitHub Actions 대신 로컬에서 프로젝트 무결성을 보호하는 Self-Defending Code 파이프라인.
# 사용법: make local-ci

SHELL := /bin/bash
NIM ?= nim

# Gateway/부트스트랩 실행 코드는 ci/checker.mk (Tier C closure 멤버)가 단일
# 정의점이다 — runner-pool-acceptance.yml이 H에서 실행하는 make 타깃과 동일
# 정의를 로컬도 사용한다 (self-contained: make -f ci/checker.mk <target>).
include ci/checker.mk
# Frozen admission-callee output slot (DEBT#552) — CI-only; see the file header.
include ci/test_fast_one_slot.mk
NIMBLE := $(HOME)/.nimble/bin/nimble

# NIMBLE_PKGS / CHECKSUMS_PATH / FUSION_PATH are NOT redefined here: the only
# definition is the DEBT#509 resolver in ci/checker.mk, so the two consumers
# of NIM_TOOL_FLAGS cannot drift apart.
# Resolve the toolchain ROOT (must contain compiler/*.nim for kernel builds
# importing compiler/[ast, idents]). `which nim` can point at the choosenim
# shim in ~/.nimble/bin whose parent has no compiler/ — observed on the CX23
# ephemeral runner — so prefer the canonical choosenim toolchain when present.
NIM_TOOLCHAIN_ROOT := $(if $(wildcard $(HOME)/.choosenim/toolchains/nim-2.2.10/compiler/ast.nim),$(HOME)/.choosenim/toolchains/nim-2.2.10,$(patsubst %/bin/nim,%,$(shell which nim 2>/dev/null || echo $(HOME)/.choosenim/toolchains/nim-2.2.10/bin/nim)))
# Tool builds use the checker.mk flag set verbatim plus their own nimcache.
NIM_TOOL_FLAGS += --nimcache:build/nimcache/tools

# CI 환경 변수 자동 감지 ($$CI 이스케이프)
IS_CI := $(shell if [ "$$CI" = "true" ]; then echo "true"; else echo "false"; fi)

# CI gateway-binaries: candidate-build-arm runs `make ci-compile -j4` first,
# which executes ci-compile-hermetic-measure and materializes build_env.nim
# (measured 64-hex VerifierBuildId + live source hash). gateway-binaries is
# invoked through this root Makefile only in that CI producer; skip the
# per-compile hermetic pre-build tax (env hash + sync_topology +
# decision-binding checker on every plain `nim c`) exactly as the ci-compile
# recipes do with AXIOM_HERMETIC_BUILDING=1. The precondition keeps the skip
# fail-closed (never compile against the .default "unmeasured" seed).
# Local/non-CI invocations keep the full hermetic pre-build hook.
ifeq ($(IS_CI),true)
.PHONY: ci-gateway-hermetic-precondition
ci-gateway-hermetic-precondition:
	@grep -qE 'VerifierBuildId\* = "[0-9a-f]{64}"' src/generated/build_env.nim || { echo "FAIL: VerifierBuildId not measured (64-hex) before gateway-binaries; run ci-compile-hermetic-measure first"; exit 1; }
gateway-binaries: export AXIOM_HERMETIC_BUILDING := 1
gateway-binaries: ci-gateway-hermetic-precondition
endif

# ── Φ2: Theater/vacuity/doc-sync check targets wired into verify-all ──────────
# check-mutation was removed: it required tests/mutation/lean/ fixtures that do
# not exist (broken, orphaned target). Superseded by check-mutation-harness
# (wraps tools/mutation_harness.sh, injects fake theater + expects scanner
# failure). Note: the old comment misattributed this to DEBT#404, which actually
# tracks the static_gate_scanner.nim <50-line TCB claim — unrelated, already
# closed as FIXED; the dead gate had no real registry entry.
CHECK_THEATER_TARGETS := check-nim-theater check-lean-vacuity check-vacuity-simple doc-path-validator
# ── Gate taxonomy (verification contract, not runtime) ─────────────────────
# F = fast local sanity   S = structural/invariant   R = full/release
GATES_FAST    := check-determinism env-check check-imports check-debt-markers check-nim-theater \
                 check-proof-unit-consistency check-proof-unit-reconcile check-epoch-transaction \
                 check-selector-soundness \
                 validate-root-layout check-type-registry-drift quality-ratchet \
                 check-quality-ratchet-increase
GATES_STATIC  := check-arch check-mcp doc-path-validator check-decision-binding \
                 check-topology-drift check-decision-graph-drift \
                 check-manifest-consistency check-cert-manifest-drift \
                 check-cert-integrity check-cert-integrity-fast check-scope-consistency \
                 check-merge-admission-cert-mirror check-func-first \
                 check-func-first-selftest \
                 check-layer-enforcement check-layer-negative check-quality-gate \
                 sloc-verify \
                 check-bypass-window-records
GATES_FULL    := check-lean-vacuity check-vacuity-simple
# ── Pre-push static admissibility subset (선언; 실행 정본은 레시피 마커) ─────
# push 대상 OID snapshot에서 실행되는 정적 게이트 선언. 실행의 정본은
# push-admissibility 레시피의 각 게이트 호출 라인에 붙은 `# @pushGate <이름>`
# 마커다 — 마커가 호출 라인 자체에 기술되므로 호출을 넣거나 빼면 마커가
# 함께 이동한다. check-push-admissibility-integrity(레시피 첫 단계로 배선)가
# 선언 == 마커 집합을 양방향 집합 비교로 강제하고, 요약 PASS 라인은
# --executed-summary 사출(마커 집합)만 인쇄한다 — 선언만 되고 실행되지 않는
# 게이트가 PASS 문자열에 등장할 수 없다(DEBT#534/535).
# check-repository-surface는 push-context 전용 게이트(origin/main merge-base 필요,
# d6520d04c 2026-09-21 도입)라 GATES_FAST/STATIC/FULL 유니버스 밖에 있으며
# integrity check가 명시적으로 수용한다.
# check-git-access (2026-09-24, L3 depth-1)도 push-context 전용 — CI 실행 클로저
# (run 블록 + 해석 가능 스크립트)의 history/parent git 접근 grep 스캔. ~수십 ms.
# check-monitor-purity (2026-10-05)도 push-context 전용 — PR-landing 관측 표면
# (merge_admission_observation.md + merge_ruleset_drift_monitor.nim +
# ci-watch/SKILL.md)의 GitHub mutation 동사 grep 스캔. Tier 0 강화일 뿐 보안
# 경계가 아니다(호출 토큰의 실제 권한까지는 강제 불가 — GitHub가 request
# method를 감사하지 않음). ~수십 ms.
# Measured 2026-08-29 (snapshot/warm, dev host): 총 ~22-27s (debt 지배적 21-26s).
# 2026-11-25 hook pruning: check-debt, check-nim-theater and
# check-proof-unit-consistency left this set — the required check
# `debt-registry-gate` (.github/workflows/debt-registry-gate.yml) already runs
# all three unconditionally on every run: `bin/debt_engine --validate` (:48),
# `make check-nim-theater` (:52), `bin/proof_unit_consistency_gate` (:72).
# A client-side hook has no merge authority (web merge, merge-queue landing and
# `git push --no-verify` all bypass it), so a second local copy only duplicated
# a required check. The three remain in GATES_FAST and their make targets are
# unchanged — this removes them from the PUSH set only.
#
# 2026-11-25 (second pruning): check-repository-surface, validate-root-layout and
# check-workflow-shell-syntax left this set. Each was verified to run on the
# landing venue itself, on the real merge candidate, in the required workflows —
# PR #495's merge_group run, judged from the job logs (a green step is not a
# judgment; these three logged their actual verdicts):
#   * check-repository-surface — admission-check.yml `attest` job, step
#     "[check] [SL-20] Repository surface admission (B-built guard, base policy x
#     changed paths)" printed `[SL-20] changed files: 2` and
#     `[SL-20] repository surface verdict: PASS` (run 45646654401).
#   * validate-root-layout — same run, job `attest / admission-independents`,
#     printed `[venue] venue=landing — full canonical verification` then
#     `[root-layout] PASS — B executor (judge + test battery) + H candidate
#     closed-by-default root layout` (the loud SKIP branch did not fire).
#   * check-workflow-shell-syntax — bsec-integrity.yml step 4 runs
#     tools/ci/validate_workflow_shell.sh over ../candidate/.github/workflows
#     UNCONDITIONALLY: no `if:`, no path filter (stated in the workflow source,
#     bsec-integrity.yml:107-112).
# NOT removed, with the reason each is not yet safe to drop:
#   * check-determinism — the toolchain pins (nim 2.2.10 / lean 4.33.0 / z3
#     4.13.3) are judged by setup-axiom-toolchain's `Verify toolchain pins` on
#     every admission-check run, but the `git floor` conjunct (Makefile:415) has
#     no equivalent in that step: its only CI analogue is
#     tools/ci/publication_script_eval.nim (compliance/policy/script-scan-policy
#     gitMinVersion 2.40.0) inside publication-integrity, which is a different
#     workflow and a different event trigger. Dropping it now would open exactly
#     the enforcement gap this pruning is required to avoid.
#   * the remaining five have no executor on the landing venue at all.
# GATES_FAST/GATES_STATIC membership is untouched — this is the PUSH set only.
PUSH_ADMISSIBILITY_GATES := doc-path-validator check-determinism check-proof-unit-reconcile check-git-access check-monitor-purity check-epoch-transaction check-merge-admission-cert-mirror check-layer-enforcement check-layer-negative
# ── Test suite (별도 축 — gate taxonomy와 미혼합) ─────────────────────────────────
TESTS_FAST_UNIT := tests/unit/axiom_ir_test.nim tests/unit/test_axiom_impl_void.nim tests/unit/ir_to_lean_test.nim \
                  tests/unit/smt_sort_test.nim \
                  tests/unit/contract_synthesis_test.nim \
                  tests/unit/safe_parsers_test.nim \
                  tests/unit/ast_to_ir_test.nim tests/unit/feature_manifest_determinism_test.nim \
                  tests/test_ir_generator.nim tests/test_ast_hash_whitespace.nim \
                  tests/test_axiom_ir.nim tests/test_best_effort_pragma.nim \
                  tests/test_gate_macro.nim tests/test_state_ledger.nim \
                  tests/unit/test_debt_issue_reconciler.nim \
                  tests/unit/test_nimtry_sidecar_consistency.nim \
                  tests/unit/test_nimtry_repo_root.nim \
                  tests/unit/test_nimtry_identity_ledger.nim \
                  tests/unit/test_feature_universe.nim \
                  tests/unit/test_nimtry_precision_batch.nim \
                  tests/unit/test_trust_surface_divergence.nim \
                  tests/unit/test_theater_allowlist_structure.nim \
                  tests/unit/test_lane_module_resolution.nim \
                  tests/unit/test_hollow_cas_closure.nim \
                  tests/unit/test_gate_cas_tamper_detection.nim \
                  tests/unit/test_invariant_anchor_fail_closed.nim \
                  tests/unit/test_decision_binding_ratchet.nim \
                  tests/unit/test_assurance_tier_node_report.nim \
                  tests/unit/test_vkd_determinism.nim \
                  tests/unit/test_repo_root_fail_closed.nim \
                  tests/unit/test_certificate_trust_closure.nim \
                  tests/unit/test_cert_export.nim \
                  tests/unit/wf_runners_exit_code_test.nim \
                  tests/unit/resolve_node_outcome_test.nim \
                  tests/unit/evidence_propagation_test.nim \
                  tests/unit/candidate_eligibility_test.nim \
                  tests/unit/execution_identity_propagation_test.nim \
                  tests/unit/bundle_digest_test.nim \
                  tests/unit/promotion_semantics_test.nim \
                  tests/unit/certificate_eligibility_test.nim \
                  tests/unit/proof_state_machine_test.nim \
                  tests/verification/test_g6_prove_runtime_vault.nim \
                  tests/verification/test_g6_verify_journal_not_reference.nim \
                  tests/verification/test_g6_runtime_reference_divergence.nim \
                  tests/verification/test_cert_source_path_resolution.nim \
                  tests/unit/test_build_provenance_field.nim \
                  tests/unit/test_counterexample_replay.nim \
                  tests/unit/test_canonical_projection_paths.nim \
                  tests/unit/test_scope_lock_rust.nim \
                  tests/unit/test_scope_lock_signature_binding.nim \
                  tests/unit/test_rust_replay_adapter.nim \
                  tests/unit/test_llbc_to_canonical.nim \
                  tests/unit/test_rust_f64_is_finite.nim \
                  tests/unit/test_rust_string_vec_map.nim \
                  tests/unit/test_rust_loop_recursion.nim \
                  tests/unit/test_rust_generics_calls.nim \
                  tests/unit/test_rust_lane_coverage_line.nim \
                  tests/unit/test_binop_unsigned.nim \
                  tests/unit/test_language_ban_gate.nim \
                  tests/unit/test_layer_enforcement_expiry.nim \
                  tests/unit/test_stale_cert_gate_scope.nim \
                  tests/unit/test_release_version_gate.nim \
                  tests/unit/test_rust_guard_attempt.nim \
                  tests/gateway/rust_lane_cli_acceptance_test.nim \
                  tests/unit/z3_binary_identity_cache_test.nim \
                  tests/unit/hermetic_source_hash_gate_test.nim \
                  tests/unit/config_nims_source_identity_test.nim \
                  tests/unit/test_push_admission_integrity.nim \
                  tests/unit/test_source_merkle_delegation.nim \
                  tests/unit/ir_precompute_scope_test.nim \
                  tests/unit/test_integrity_merkle_guard.nim \
                  tests/unit/test_merge_ruleset_drift_monitor.nim \
                  tests/unit/test_axiom_allowlist_ssot.nim \
                  tests/unit/test_axiom_probe_unknown_not_empty.nim \
                  tests/unit/test_const_context_path_type_quirk.nim \
                  tests/cli/test_panics_exit_contract.nim \
                  tests/unit/merkle_cache_test.nim \
                  tests/unit/test_topology_cache_axiom_impl.nim \
                  tests/unit/test_rust_lane_manifest_and_cache.nim \
                  tests/unit/pnode_function_index_test.nim \
                  tests/unit/test_surface_guard.nim \
                  tests/unit/func_first_gate_test.nim \
                  tests/unit/test_rule_suite_bypass_ledger.nim \
                  tests/unit/test_ruleset_bypass_window_record.nim \
                  tests/ci/test_epoch_transaction_gate_retirement.nim

# Real-Lean kernel unit: it shells out to the 119 MB `ircheck` binary built by
# `(cd proofs && lake build ircheck)`. A fresh checkout does not have it, so
# unconditionally listing it in TESTS_FAST_UNIT turned the L1 lane into a
# guaranteed red (4 FAILED assertions in test_bug_verdict_projection) that had
# nothing to do with the edited source. Include it only when the prerequisite
# is present; `test-fast-kernel` is the explicit fail-closed entry point.
KERNEL_UNIT_DEP := proofs/.lake/build/bin/ircheck
TESTS_KERNEL_UNIT := tests/unit/test_bug_verdict_projection.nim
ifneq ($(wildcard $(KERNEL_UNIT_DEP)),)
TESTS_FAST_UNIT += $(TESTS_KERNEL_UNIT)
KERNEL_UNIT_READY := 1
else
KERNEL_UNIT_READY := 0
endif

TESTS_FAST_UNIT += tests/verification/test_replay_claim_authority.nim
TESTS_FAST_UNIT += tests/unit/test_serde_isf64_replay_display.nim \
                   tests/unit/test_serde_isf64_replay_state.nim \
                   tests/unit/test_serde_as_str_replay_state.nim \
                   tests/verification/test_serde_preflight_fail_closed.nim
TESTS_FAST_UNIT += tests/unit/kani_lane_contract_test.nim
TESTS_FAST_UNIT += tests/unit/kani_lane_runtime_test.nim
TESTS_FAST_UNIT += tests/unit/kani_enum_line_1375_runtime_test.nim

TESTS_FAST_UNIT += tests/unit/stage3_schema_identity_test.nim \
                   tests/unit/stage3_workunit_binding_test.nim \
                   tests/unit/stage3_evidence_test.nim


.PHONY: check-push-admissibility-integrity test bench-cost-probe check-selector-soundness verify-all meta-gate registry-check env-check doc-path-validator check-determinism check-mutation-harness check-decision-binding check-topology-drift check-decision-graph-drift check-git-purity check-manifest-consistency check-scope-consistency check-proof-unit-consistency check-proof-unit-reconcile check-epoch-transaction check-merge-admission-cert-mirror sloc-verify check-quality-gate local-verify-static local-verify-static-full local-verify-static-ci check-toolchain-pin check-build-state-coherence check-binary-liveness local-verify-contract-exact check-mcp check-cert-integrity check-cert-integrity-fast check-readiness-start readiness-collect check-workflow-shell-syntax promote-assets promote-assets-apply test-fast test-fast-one test-fast-kernel check-docs-text test-panics-exit-contract clean-cache clean-test-cache clean-release-cache build verify-contract verify-contract-unit verify-contract-release-e2e ci-compile ci-bootstrap-cheap test-gateway-identity-gate gate-binaries validate-root-layout

# ── Φ1: Build Metadata Prerequisite ──────────────────────────────────────────
# build_metadata.json must exist before config.nims can staticRead it.
# Generated by tools/build_metadata_generator.nim (standalone, no project config).
METADATA := src/generated/build_metadata.json

bin/build_metadata_generator: tools/build_metadata_generator.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

$(METADATA): bin/build_metadata_generator config.nims axiom.nimble
	@echo "=== [Φ1] Generating build metadata ==="
	@mkdir -p src/generated
	bin/build_metadata_generator
	@echo "✅ build_metadata.json generated"

help: ## 도움말 표시
	@# -h suppresses the `file:line:` prefix; without it every target name
	@# became "Makefile" (or "ci/checker.mk") because MAKEFILE_LIST has 3 files.
	@grep -hE '^[a-zA-Z0-9_.-]+:.*?## .*$$' $(MAKEFILE_LIST) | LC_ALL=C sort | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-24s\033[0m %s\n", $$1, $$2}'

env-check: ## CI 환경 변수 검증 (pre-flight)
	@echo "=== [Φ0] Environment Variable Check ==="
	@$(NIM) c --hints:off -r src/gate/runners/env_runner.nim
	@echo "✅ Environment variables OK"
	@echo ""

local-ci: env-check check-imports check-mcp check-arch check-debt-markers build test test-vc-pipeline ## 전체 로컬 CI 파이프라인 실행
	@echo ""
	@echo "✅ local-ci PASSED (dependency subset above; not the full verify suite)"

verify-all: env-check ## AGENTS.md 메타 스펙 동기화 검증
	@echo "=== [Φ2] Running theater/vacuity/doc-sync checks ==="
	@for t in $(CHECK_THEATER_TARGETS); do $(MAKE) $$t || exit 1; done
	$(MAKE) check-arch || exit 1
	$(NIM) check --hints:off tools/meta_spec_gate.nim
	$(NIM) c --hints:off -r tools/meta_spec_gate.nim

check-imports: bin/check_imports_ast ## Import boundary scan (AST-based, parseStmt + nnkImportStmt)
	@echo "=== Import boundary scan ==="
	@bin/check_imports_ast

# Same --depfile gap as DEBT_AUDIT_SRCS below: the stub-only dep let a stale
# bin/nimtry (pre root-write-closure cache path) silently re-create .nimcache/
# at the repo root. Implementation files must force a rebuild.
#
# -d:release is mandatory for the same reason the gate binary carries it below:
# config.nims gates `switch("opt","speed")` behind `defined(release)`, so a dev
# build runs the full-tree AST scan with no -O2. Measured on 1341 src/*.nim
# (2026-11-25, 3 warm runs each, same tree, same commit): dev 17.22/17.38/17.71s
# vs release 2.38/2.30s — ~7.5x, and it is the largest single item in the
# required check's build step (T_scan was 59% of it; T_gate itself is 0.34s).
# The optimization cannot move the verdict: src/gate/nimtry/** contains no
# `defined(release)` branch and no runtime assert/doAssert, and both builds
# emitted the identical sidecar (4370 total = 368 error + 4002 warning) on the
# same tree. Do not remove this as a "speed tweak" — it is the difference
# between a 14s and a 2s measurement inside a required merge check.
#
# The rule itself lives in ci/checker.mk (included above at line 11): that file
# must stay self-contained for `make -f ci/checker.mk <target>`, and its
# dependency set is the whole src tree (an over-approximation — nimtry imports
# core/* modules, so a nimtry-only dep could leave a stale binary that emits a
# wrong verdict). Defining it in both files would be a duplicate-recipe error.

# Reference data for the nimtry verdict (issue #462).
#
# An absent or malformed data/nimtry_baseline.json makes bin/nimtry fail
# closed (UNMEASURED), never a clean tree. The v3 Identity Ledger +
# Measurement Ledger protocol is the only accepted schema; the predicate
# below mirrors parseNimtryBaselineV3 (version, schema, identity self-hash,
# anchor sums, severity totals, and the explicit zero state).
#
# v2 baselines are rejected because their measurement values are embedded in
# the fingerprint string; migration to v3 is atomic with the producer change.
NIMTRY_BASELINE := data/nimtry_baseline.json
.PHONY: nimtry-baseline-check
nimtry-baseline-check: ## Fail closed when data/nimtry_baseline.json is absent or not a valid v3 baseline
	@printf '%s\n' \
	  'import json, sys, hashlib' \
	  'p = "$(NIMTRY_BASELINE)"' \
	  'def die(m):' \
	  '    print("[nimtry-baseline-check] FAIL: " + m, file=sys.stderr)' \
	  '    sys.exit(1)' \
	  'try:' \
	  '    b = json.load(open(p))' \
	  'except FileNotFoundError:' \
	  '    die(p + " is absent; bin/nimtry must fail closed without it (issue #462)")' \
	  'except Exception as exc:' \
	  '    die(p + " is unreadable: " + repr(exc))' \
	  'if not isinstance(b, dict):' \
	  '    die(p + " is not a JSON object")' \
	  'v = b.get("version")' \
	  'if isinstance(v, bool) or not isinstance(v, int) or v != 3:' \
	  '    die(p + ": version must be 3 (nimtry.baseline.v3 protocol), got " + repr(v))' \
	  'if b.get("schema") != "nimtry.baseline.v3":' \
	  '    die(p + ": schema must be nimtry.baseline.v3")' \
	  'if b.get("fingerprint_policy") != "nimtry-identity-v1":' \
	  '    die(p + ": fingerprint_policy must be nimtry-identity-v1")' \
	  'state = b.get("state")' \
	  'if state not in ("active", "zero"):' \
	  '    die(p + ": state must be active or zero")' \
	  'vs = b.get("violations")' \
	  'if not isinstance(vs, list):' \
	  '    die(p + ": violations must be a list")' \
	  'total_decl = b.get("total_violations")' \
	  'uniq_decl = b.get("unique_identities")' \
	  'if isinstance(total_decl, bool) or not isinstance(total_decl, int) or isinstance(uniq_decl, bool) or not isinstance(uniq_decl, int):' \
	  '    die(p + ": total_violations and unique_identities must be integers")' \
	  'def ident(family, rule, file, subject):' \
	  '    s = "nimtry-identity-v3::" + family + "::" + rule + "::" + file + "::" + subject' \
	  '    return hashlib.sha256(s.encode("utf-8")).hexdigest()' \
	  'if state == "active":' \
	  '    if not vs:' \
	  '        die(p + ": active state requires a non-empty violations list")' \
	  '    if uniq_decl != len(vs):' \
	  '        die(p + ": unique_identities disagrees with violations length")' \
	  '    seen = set()' \
	  '    total = 0' \
	  '    sev = {}' \
	  '    for i, x in enumerate(vs):' \
	  '        if not isinstance(x, dict):' \
	  '            die(p + ": violations[" + str(i) + "] is not an object")' \
	  '        for k in ("id", "rule", "family", "file", "subject", "severity"):' \
	  '            if not isinstance(x.get(k), str):' \
	  '                die(p + ": violations[" + str(i) + "]." + k + " must be a string")' \
	  '        ac = x.get("anchor_count")' \
	  '        if isinstance(ac, bool) or not isinstance(ac, int) or ac <= 0:' \
	  '            die(p + ": violations[" + str(i) + "].anchor_count must be a positive integer")' \
	  '        if x["id"] != ident(x["family"], x["rule"], x["file"], x["subject"]):' \
	  '            die(p + ": violations[" + str(i) + "].id does not match its identity fields")' \
	  '        if x["id"] in seen:' \
	  '            die(p + ": duplicate identity " + x["id"])' \
	  '        seen.add(x["id"])' \
	  '        m = x.get("measurement")' \
	  '        if not isinstance(m, dict) or not isinstance(m.get("metric"), str) or not isinstance(m.get("direction"), str) or m.get("direction") not in ("higher_is_worse", "lower_is_worse"):' \
	  '            die(p + ": violations[" + str(i) + "].measurement is malformed")' \
	  '        for k in ("observed",):' \
	  '            if isinstance(m.get(k), bool) or not isinstance(m.get(k), (int, float)):' \
	  '                die(p + ": violations[" + str(i) + "].measurement." + k + " must be numeric")' \
	  '        thr = m.get("threshold")' \
	  '        if thr is not None and (isinstance(thr, bool) or not isinstance(thr, (int, float))):' \
	  '            die(p + ": violations[" + str(i) + "].measurement.threshold must be numeric when present")' \
	  '        occ = m.get("occurrences")' \
	  '        if isinstance(occ, bool) or not isinstance(occ, int) or occ <= 0:' \
	  '            die(p + ": violations[" + str(i) + "].measurement.occurrences must be a positive integer")' \
	  '        total += ac' \
	  '        sev[x["severity"]] = sev.get(x["severity"], 0) + ac' \
	  '    if total != total_decl:' \
	  '        die(p + ": total_violations disagrees with the sum of anchor_count")' \
	  '    bs = b.get("by_severity")' \
	  '    if not isinstance(bs, dict) or bs != sev:' \
	  '        die(p + ": by_severity disagrees with the identity ledger")' \
	  '    print("[nimtry-baseline-check] OK: " + str(total) + " violations, " + str(len(vs)) + " identities, version " + str(v))' \
	  'else:' \
	  '    if vs:' \
	  '        die(p + ": zero state must have an empty violations list")' \
	  '    if total_decl != 0 or uniq_decl != 0:' \
	  '        die(p + ": zero state must declare total_violations=0 and unique_identities=0")' \
	  '    zp = b.get("zero_proof")' \
	  '    if not isinstance(zp, dict):' \
	  '        die(p + ": zero state requires zero_proof")' \
	  '    sfc = zp.get("source_file_count")' \
	  '    if isinstance(sfc, bool) or not isinstance(sfc, int) or sfc <= 0:' \
	  '        die(p + ": zero state requires zero_proof.source_file_count > 0")' \
	  '    sha = zp.get("measured_head_sha")' \
	  '    if not isinstance(sha, str) or len(sha) != 40 or any(ch not in "0123456789abcdef" for ch in sha):' \
	  '        die(p + ": zero state requires zero_proof.measured_head_sha (40 lowercase hex)")' \
	  '    if not zp.get("compiler_version") or not zp.get("measured_at"):' \
	  '        die(p + ": zero state requires zero_proof.compiler_version and measured_at")' \
	  '    print("[nimtry-baseline-check] OK: zero state proven, version " + str(v))' \
	  | python3 -

# Measured nimtry count for the debt ratchet (DEBT#563).
#
# `bin/nimtry` exits 1 whenever the fingerprint set has New entries, so it is
# NOT a success signal here: the measurement is the sidecar it writes before
# that exit (src/gate/nimtry/nimtry_cli.nim, sidecar write precedes the
# fingerprint exits). What IS fatal is failing to produce the sidecar at all —
# a stale sidecar is deleted first so a previous run can never be misread as
# this one's measurement. The verdict itself belongs to bin/debt_integrity_gate,
# which fails closed on an absent sidecar.
.PHONY: nimtry-measure
nimtry-measure: bin/nimtry nimtry-baseline-check ## Produce the measured nimtry count consumed by the debt ratchet
	@rm -f data/nimtry_live_count.json
	@set +e; ./bin/nimtry src/ > /dev/null 2>&1; \
	if [ ! -f data/nimtry_live_count.json ]; then \
	  echo "[nimtry-measure] FAIL: no measurement produced (bin/nimtry wrote no sidecar)"; \
	  exit 1; \
	fi; \
	echo "[nimtry-measure] sidecar produced; the count is reported by the gate that consumes it"

bin/debt_marker_gate: src/gate/runners/debt_marker_gate.nim src/gate/lib/debt_scanner.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

bin/debt_issue_reconciler: tools/debt_issue_reconciler.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

bin/serde_isf64_preflight: tools/verification/serde_isf64_preflight.nim \
                           tools/verification/serde_preflight_cargo.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

bin/quality_ratchet_gate: src/gate/runners/quality_ratchet_gate.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -d:release -o:$@ $<

.PHONY: check-debt-markers
check-debt-markers: bin/debt_marker_gate ## Offline {.axiomDebt.} marker grammar check
	@./bin/debt_marker_gate

.PHONY: quality-ratchet
quality-ratchet: bin/quality_ratchet_gate nimtry-measure ## Quality ratchet (nimtry + reduction baseline, fail-closed)
	@./bin/quality_ratchet_gate

bin/test_quality_ratchet_increase: tests/unit/test_quality_ratchet_increase.nim \
                                   src/gate/runners/quality_ratchet_gate.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -d:release -o:$@ $<

.PHONY: check-quality-ratchet-increase
check-quality-ratchet-increase: bin/test_quality_ratchet_increase ## Prove an observed increase fails the gate (release profile)
	@./bin/test_quality_ratchet_increase

bin/purity_check: tools/local_purity_check.nim
	$(NIM) c --hints:off -o:$@ $<

# Mirrors the engine's audit_engine_inputs.manifest source set (config/audit_rules.json
# is data, not a compile dep); Nim lacks --depfile (verified), so transitive imports
# outside those directories are an accepted untracked gap.
# Over-approximate dependency closures for gate/tool binary file rules.
#
# Nim has no --depfile (verified), so make cannot derive the real import closure.
# The same hazard is documented at ci/checker.mk:275-281 and docs/spec/
# make_depfile_gap_quirk.md: given a stale binary, a missed rebuild is a WRONG
# VERDICT (fail-open), while an unnecessary rebuild only costs time. We therefore
# choose the direction that can never be wrong: an over-approx prerequisite set.
#
# `make` stats the whole prerequisite set on each invocation. The `find` itself is
# ~7 ms; GNU make's implicit-rule graph over the 1652 files adds ~0.6 s -- still a
# measured ~5.7x win over the unconditional `nim c` it replaces (~3.8 s per warm
# invocation, which recompiles/rechecks on every call). This is strictly fail-
# closed: a dependency can NEVER be missed by omission (the whole closure is a
# prerequisite), and mtime changes propagate. It does NOT require graphviz `dot`
# (which `nim genDepend` hard-requires and which is not a pinned toolchain dep),
# does not pollute the tree with `.dot` files, and does not execute on
# `make -n`/`make -pn` the way a `-include`d deps file would.
TOOLS_AND_SRC_SRCS := $(shell find tools src -name '*.nim' 2>/dev/null)
# src-importing tools need the full src+tools closure; std-only tools need only
# themselves, so they keep their single named source as the sole prerequisite.
SRC_LINKED_TOOL_SRCS := $(TOOLS_AND_SRC_SRCS)

# File targets for the drift/integrity gates. Previously each gate recipe ran an
# unconditional `nim c`, recompiling every invocation even on a warm tree. These
# are now file targets so GNU make owns the up-to-date decision; the gate targets
# above merely depend on the binary. sync_topology and sync_decisions import src/,
# so they take the over-approximate closure; sync_certs and cert_integrity_gate
# import only std + the checksums package, so a single source is their full dep set.
bin/sync_topology: tools/sync_topology.nim $(SRC_LINKED_TOOL_SRCS)
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

bin/sync_decisions: tools/sync_decisions.nim $(SRC_LINKED_TOOL_SRCS)
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

bin/sync_certs: tools/sync_certs.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

bin/cert_integrity_gate: tools/cert_integrity_gate.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

# `bin/nimtry` is a prerequisite, and deliberately NOT order-only.
#
# `bin/debt_engine --validate` reports its `nimtry_violations` dimension by
# running the instrument itself (tools/debt_engine.nim evalNimtryViolations), and
# the required check `.github/workflows/debt-registry-gate.yml` invokes
# `make bin/debt_engine` and `bin/debt_engine --validate` as two separate steps.
# Without this prerequisite the binary did not exist at the moment of judgement,
# so the declared dimension was skipped on every run — measured on origin/main:
#   [skip] nimtry_violations: evaluator binary unavailable (bin/nimtry)
# Presence alone would stop the skip, but freshness is part of the contract: a
# stale instrument measures with outdated rules, which is the same failure the
# evaluator already guards by deleting the sidecar before measuring.
# CI checks out `bin/` empty (.gitignore:29 `bin/*`), so a fresh job builds both;
# locally this costs one recompile of debt_engine when the instrument changes.
bin/check_imports_ast: tools/check_imports_ast.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

# -d:release is mandatory: in dev builds the reduction ratchet downgrades a
# violation to WARN (debt_integrity_gate.nim:301-303), which would let a
# baseline regression pass as green — exactly the theater this gate exists
# to forbid. CI runs the binary unconditionally after this target.
# Order-only: `nimtry-measure` must have produced data/nimtry_live_count.json
# before the gate reads it (the gate fails closed when it is absent), but the
# sidecar is not a build input, so touching it must not force a recompile.
# Single local entrypoint for the debt registry↔code verdict, mirroring the CI
# `debt-registry-gate` sequence (measure → build → judge). The measure step is
# transitive: `bin/debt_integrity_gate` carries `nimtry-measure` as an order-only
# prerequisite, so depending on the binary is what forces a fresh sidecar —
# building the binary alone stops short of the verdict, and running the binary
# alone reads whatever sidecar happens to be on disk.
#
# This target owns no judgment. It exists so the sequence cannot be half-run;
# the pass/fail belongs to bin/debt_integrity_gate, which fails closed on an
# absent sidecar. A make-level failure here therefore means the judge failed or
# the measurement never happened — never that make decided something.
bin/layer_enforcement_gate: src/gate/runners/layer_enforcement_gate.nim \
                            src/core/trusted/layer_rules.nim \
                            src/core/trusted/layer_enforcement.nim \
                            src/core/trusted/layer_declaration.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

check-layer-enforcement: bin/layer_enforcement_gate ## Layer import boundary — closed universe, fail-closed (DEBT#287)
	@AXIOM_ROOT="$(CURDIR)" bin/layer_enforcement_gate --strict

# DEBT#287 liveness harness: the gate must FAIL closed on both negative
# fixtures (unknown layer + forbidden import). A PASS here is fail-open
# regression — the gate enforcing nothing while reporting green.
check-layer-negative: bin/layer_enforcement_gate ## DEBT#287 negative fixtures must deterministically FAIL (anti-theater liveness)
	@out=$$(AXIOM_ROOT="$(CURDIR)/tests/negative/layer_gate/unknown_layer" bin/layer_enforcement_gate --strict 2>&1); rc=$$?; \
	if [ $$rc -eq 0 ]; then \
	  echo "[check-layer-negative] FAIL: unknown_layer fixture PASSED (fail-open!)"; echo "$$out"; exit 1; \
	fi; \
	echo "$$out" | grep -q "unclassified layer (fail-closed, DEBT#287): no inferLayer rule matches this path (unregistered prefix 'src/mystery/')" || { \
	  echo "[check-layer-negative] FAIL: unknown_layer failed without the unknown-layer verdict"; echo "$$out"; exit 1; }; \
	echo "[check-layer-negative] unknown_layer: deterministic FAIL (rc=$$rc)"; \
	out=$$(AXIOM_ROOT="$(CURDIR)/tests/negative/layer_gate/forbidden_import" bin/layer_enforcement_gate --strict 2>&1); rc=$$?; \
	if [ $$rc -eq 0 ]; then \
	  echo "[check-layer-negative] FAIL: forbidden_import fixture PASSED (fail-open!)"; echo "$$out"; exit 1; \
	fi; \
	echo "$$out" | grep -q "imports 'mcp/tools' (mcp from domain) — denied by rule src/core/ (forbidden prefix 'mcp/')" || { \
	  echo "[check-layer-negative] FAIL: forbidden_import failed without the forbidden-import verdict"; echo "$$out"; exit 1; }; \
	echo "[check-layer-negative] forbidden_import: deterministic FAIL (rc=$$rc)"; \
	out=$$(AXIOM_ROOT="$(CURDIR)/tests/negative/layer_gate/forbidden_verification" bin/layer_enforcement_gate --strict 2>&1); rc=$$?; \
	if [ $$rc -eq 0 ]; then echo "[check-layer-negative] FAIL: forbidden_verification PASSED (fail-open!)"; echo "$$out"; exit 1; fi; \
	echo "$$out" | grep -q "imports 'verification/admissibility' (infrastructure from domain) — denied by rule src/core/ (forbidden prefix 'verification/')" || { \
	  echo "[check-layer-negative] FAIL: forbidden_verification failed without the exact verdict"; echo "$$out"; exit 1; }; \
	echo "[check-layer-negative] forbidden_verification: deterministic FAIL (rc=$$rc)"; \
	out=$$(AXIOM_ROOT="$(CURDIR)/tests/negative/layer_gate/forbidden_ui" bin/layer_enforcement_gate --strict 2>&1); rc=$$?; \
	if [ $$rc -eq 0 ]; then echo "[check-layer-negative] FAIL: forbidden_ui PASSED (fail-open!)"; echo "$$out"; exit 1; fi; \
	echo "$$out" | grep -q "imports 'ui/notion_semantic_mapper' (presentation from domain) — denied by rule src/core/ (forbidden prefix 'ui/')" || { \
	  echo "[check-layer-negative] FAIL: forbidden_ui failed without the exact verdict"; echo "$$out"; exit 1; }; \
	echo "[check-layer-negative] forbidden_ui: deterministic FAIL (rc=$$rc)"; \
	out=$$(AXIOM_ROOT="$(CURDIR)/tests/negative/layer_gate/allowed_import" bin/layer_enforcement_gate --strict 2>&1); rc=$$?; \
	if [ $$rc -ne 0 ]; then echo "[check-layer-negative] FAIL: allowed_import blocked (over-blocking)"; echo "$$out"; exit 1; fi; \
	echo "[check-layer-negative] allowed_import: PASS (rc=$$rc) — legal core/ dependency not over-blocked"; \
	out=$$(AXIOM_ROOT="$(CURDIR)/tests/negative/layer_gate/approved_pair" bin/layer_enforcement_gate --strict 2>&1); rc=$$?; \
	if [ $$rc -ne 0 ]; then echo "[check-layer-negative] FAIL: approved_pair blocked (approved (file,target) pair must be honored)"; echo "$$out"; exit 1; fi; \
	echo "[check-layer-negative] approved_pair: PASS (rc=$$rc) — approved (file, target) pair honored"; \
	out=$$(AXIOM_ROOT="$(CURDIR)/tests/negative/layer_gate/approved_pair_new_target" bin/layer_enforcement_gate --strict 2>&1); rc=$$?; \
	if [ $$rc -eq 0 ]; then echo "[check-layer-negative] FAIL: approved_pair_new_target PASSED (per-FILE whitelist regression — DEBT#495)"; echo "$$out"; exit 1; fi; \
	echo "$$out" | grep -q "imports 'verification/admissibility' (infrastructure from domain) — denied by rule src/core/ (forbidden prefix 'verification/')" || { \
	  echo "[check-layer-negative] FAIL: approved_pair_new_target failed without the exact verdict"; echo "$$out"; exit 1; }; \
	echo "[check-layer-negative] approved_pair_new_target: deterministic FAIL (rc=$$rc) — a whitelisted file CANNOT add a new forbidden target"

check-arch: bin/nimtry nimtry-baseline-check ## Architecture violation check (nimtry v3 identity ledger gate — exit-code gated)
	@echo "=== [2/4] Architecture Violation Check ==="
	@if [ -f bin/nimtry ]; then \
		OUT=$$(bin/nimtry src/ 2>&1); \
		RC=$$?; \
		if [ "$$RC" -ne 0 ]; then \
			echo "❌ Architecture check FAILED (nimtry exit $$RC):"; \
			echo "$$OUT" | awk 'NF' || true; \
			exit 1; \
		fi; \
		echo "✅ No architecture violations"; \
	else \
		echo "❌ bin/nimtry not found — architecture check REQUIRED"; \
		exit 1; \
	fi
	@echo ""

check-mcp: ## MCP module compile check
	$(NIM) check --hints:off src/mcp/tools.nim

# ── Verify-static parity gates ────────────────────────────────────────────────
# Shared 3-pin core of the two toolchain gates — single definition point.
# check-determinism consumes it for verify-static parity; check-toolchain-pin
# consumes it as the documented read-only substitute for CI's destructive
# reset (docs/spec/verify_static_exact_contract.md — behavior-preserving).
define TOOLCHAIN_PIN_CORE
@nim --version | grep 2.2.10
@z3 --version | grep 4.13.3
@lean --version | grep 4.33.0
endef

check-determinism: ## Toolchain pin verification (nim/z3/lean/git greps; NEVER reset/clean)
	@echo "=== [check-determinism] toolchain pin verification ==="
	@$(TOOLCHAIN_PIN_CORE)
	# git floor mirrors assertGitCapability in merge_materializer.nim (runtime authority)
	@git --version | grep -E 'git version 2\.(4[0-9]|[5-9][0-9])\.'
	@echo "Toolchain pins OK"

# static_gate_scanner.nim requires every file in config/gates.manifest.toml to
# exist at compile time (error() at static_gate_scanner.nim:91-93). The manifest
# lists gate-self-check -> bin/gate_self_check (config/gates.manifest.toml:105-106),
# which is gitignored and absent in a fresh tree; if missing the scanner fails for
# the wrong (vacuous) reason. Single-gate AOT compile, matching the repo gate-build
# convention (Makefile:358-359). The harness also fail-closes on this independently.
bin/gate_self_check: src/gate/runners/gate_self_check.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

check-mutation-harness: bin/gate_self_check ## Mutation harness (wraps tools/mutation_harness.sh)
	@echo "=== [check-mutation-harness] mutation harness ==="
	@./tools/mutation_harness.sh

bin/decision_binding_checker: tools/decision_binding_checker.nim tools/decision_binding_judge.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

check-decision-binding: bin/decision_binding_checker ## Decision binding ratchet (count baseline: growth fails, a date never does)
	@echo "=== [check-decision-binding] decision binding ratchet ==="
	@bin/decision_binding_checker --ratchet-base "$${DECISION_BINDING_RATCHET_BASE:-auto}"

check-type-registry-drift: ## Type registry must equal the declarations in src/ (not merely contain them)
	@echo "=== [check-type-registry-drift] registry == source declarations ==="
	@AXIOM_HERMETIC_BUILDING=1 $(NIM) c -r --hints:off --verbosity:0 \
		--nimcache:$${TMPDIR:-/tmp}/ax-type-registry-drift-cache \
		-o:$${TMPDIR:-/tmp}/ax-type-registry-drift \
		tests/unit/test_type_registry_drift.nim

check-topology-drift: bin/sync_topology ## Topology drift guard (regenerates + git diff --exit-code)
	@echo "=== [check-topology-drift] topology drift guard ==="
	@bin/sync_topology
	@if git diff --exit-code -- src/gate/manifest.d/*.json src/generated/manifest_registry.nim src/generated/gate_registry.nim src/generated/helper_registry.nim config/gates.manifest.toml; then \
		echo "OK -- all generated files in sync"; \
	else \
		echo "ERROR: generated files drifted from topology_spec.nim SSOT"; \
		exit 1; \
	fi

check-decision-graph-drift: bin/sync_decisions ## Decision graph drift guard (sync_decisions)
	@echo "=== [check-decision-graph-drift] decision graph drift guard ==="
	@bin/sync_decisions --ci-drift-check

check-cert-manifest-drift: bin/sync_certs ## Certificate manifest drift guard (sync_certs)
	@echo "=== [check-cert-manifest-drift] certificate manifest drift guard ==="
	@bin/sync_certs --ci-drift-check

check-cert-integrity: bin/cert_integrity_gate ## Certificate integrity gate (full mode — all certs vs manifest)
	@echo "=== [check-cert-integrity] certificate integrity gate (full) ==="
	@bin/cert_integrity_gate --mode full

check-cert-integrity-fast: bin/cert_integrity_gate ## Certificate integrity gate (fast mode — changed certs only)
	@echo "=== [check-cert-integrity-fast] certificate integrity gate (fast) ==="
	@bin/cert_integrity_gate --mode fast

promote-assets: bin/promote_assets ## Asset promotion (staging → validated → atomic canonical)
	@echo "=== [promote-assets] AssetPromotionBoundary (Intent Delta inspection) ==="
	@bin/promote_assets --intent config/promotion_intent.json

promote-assets-apply: bin/promote_assets ## Asset promotion, apply to canonical
	@echo "=== [promote-assets-apply] AssetPromotionBoundary (apply) ==="
	@bin/promote_assets --intent config/promotion_intent.json --apply

bin/promote_assets: tools/promote_assets.nim src/shared_types/io_bridge.nim
	@nim c --hints:off -o:bin/promote_assets tools/promote_assets.nim

check-git-purity: ## Git tree purity (read-only; blanket 0-diff — build_env.nim untracked+gitignored)
	@echo "=== [check-git-purity] git tree purity (read-only) ==="
	@if git status --porcelain | grep -q .; then \
		echo "FAIL -- working tree is dirty:"; \
		git status --porcelain; \
		exit 1; \
	else \
		echo "OK -- tree clean"; \
	fi

check-manifest-consistency: ## Manifest consistency gate (SSOT-driven, Check 6)
	$(NIM) c $(NIM_TOOL_FLAGS) -o:bin/manifest_consistency_gate src/gate/runners/manifest_consistency_gate.nim
	bin/manifest_consistency_gate

check-scope-consistency: ## Scope consistency gate (deriveKernelScope == lock, fail-closed)
	@# Preflight: rebuild bin/ax if source tree hash is stale (no runtime self-rebuild).
	@bin/hermetic_build --check-source-hash >/dev/null 2>&1 || $(NIM) c --hints:off --warnings:off -o:bin/ax src/cli/main.nim
	bin/ax scope

bin/proof_unit_consistency_gate: tools/ci/proof_unit_consistency_gate.nim src/gate/proof_unit_catalog.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

check-proof-unit-consistency: bin/proof_unit_consistency_gate ## A0′ consistency gate (W-axis single-authority drift guard; fail-closed)
	@echo "=== [check-proof-unit-consistency] A0′ consistency gate ==="
	@bin/proof_unit_consistency_gate
	@echo "✅ A0′ consistency gate PASS — catalog/selector/oracle/docs/manifest aligned"

bin/selector_soundness_oracle: tests/features/selector_soundness_oracle.nim \
                               src/gate/proof_unit_catalog.nim \
                               src/verification/selection/soundness_oracle.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

check-selector-soundness: bin/selector_soundness_oracle ## Independent SoundnessOracle 3-axis containment gate (DEBT#468)
	@echo "=== [check-selector-soundness] independent oracle 3-axis containment ==="
	@bin/selector_soundness_oracle
	@echo "✅ selector soundness oracle PASS — 3-axis ExpectedAffected subset Selected"

bin/proof_reconcile_gate: tools/ci/proof_reconcile_gate.nim src/gate/proof_unit_catalog.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

check-proof-unit-reconcile: bin/proof_reconcile_gate ## A3 reconcile gate static self-check (catalog↔A3 projection invariant; fail-closed)
	@echo "=== [check-proof-unit-reconcile] A3 projection invariant (static) ==="
	@bin/proof_reconcile_gate
	@echo "✅ A3 reconcile gate static PASS — W2↔ci-bootstrap / W8↔gateway-shard projection aligned"

bin/epoch_transaction_gate: tools/ci/epoch_transaction_gate.nim src/gate/slice_catalog.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

bin/merge_admission_cert_mirror_gate: tools/ci/merge_admission_cert_mirror_gate.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

bin/push_admission_integrity_gate: tools/ci/push_admission_integrity_gate.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

check-merge-admission-cert-mirror: bin/merge_admission_cert_mirror_gate ## certRequired + vaultCertRequired mirror consistency gate (policy SSOT ↔ merge_cli.nim compile-time constants; fail-closed)
	@echo "=== [check-merge-admission-cert-mirror] certRequired/vaultCertRequired policy↔predicate mirrors ==="
	@bin/merge_admission_cert_mirror_gate
	@echo "✅ certRequired/vaultCertRequired mirror gate PASS — config/policy/merge_admission.json and src/cli/merge_cli.nim agree"

check-epoch-transaction: bin/epoch_transaction_gate ## Epoch 4-way binding gate (S0-c: SliceCatalog+EpochManifest+Engine+Pin; fail-closed)
	@echo "=== [check-epoch-transaction] epoch promotion transaction 4-way binding ==="
	@if [ -f config/policy/epoch_manifest.json ]; then \
		mb=$$(git merge-base origin/main HEAD 2>/dev/null); \
		if [ -n "$$mb" ]; then \
			bin/epoch_transaction_gate --diff "$$mb" HEAD; \
		else \
			echo "[check-epoch-transaction] origin/main merge-base unavailable — static self-check only"; \
			bin/epoch_transaction_gate; \
		fi \
	else \
		echo "[check-epoch-transaction] SKIP (loud): config/policy/epoch_manifest.json absent from this OID — pre-introduction snapshot; the 4-way binding invariant applies from its introducing commit onward"; \
	fi
	@echo "✅ epoch transaction gate PASS — catalog/manifest/engine/pin aligned (4-way)"

bin/core_purity_gate: tools/ci/core_purity_gate.nim data/core_purity_baseline.json
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

check-core-purity: bin/core_purity_gate ## Core purity ratchet (src/core side effects + effect-system escapes; baseline-anchored, fail-closed)
	@echo "=== [check-core-purity] core purity ratchet ==="
	@bin/core_purity_gate --check
	@echo "✅ core purity gate PASS — no new unapproved side effect in src/core"

bin/func_first_gate: tools/ci/func_first_gate.nim data/func_first_baseline.json
	# -d:release is load-bearing: the debug checksums/sha2 build made the
	# full-tree B/G tree hash take ~65s per scoped run (release: ~5s).
	$(NIM) c -d:release $(NIM_TOOL_FLAGS) -o:$@ $<

check-func-first: bin/func_first_gate ## Compiler-authority func-first ratchet (declared root src; baseline v3 count/coverage/negative-contract ratchet)
	@echo "=== [check-func-first] compiler-authority func-first ratchet ==="
	@bin/func_first_gate --check
	@echo "✅ func-first gate PASS — no new compiler-proven pure proc in src/core"

check-func-first-selftest: ## func-first oracle unit + negative-contract compiler-probe selftest (required static lane)
	@echo "=== [check-func-first-selftest] func-first oracle selftest ==="
	@$(MAKE) --no-print-directory test-fast-one T=tests/unit/func_first_gate_test.nim
	@echo "✅ func-first oracle selftest PASS"

# DEBT#483: deterministic full-tree scan over src/, ratcheted against
# data/quality_gate_baseline.json. The previous `git diff HEAD --name-only`
# incremental scan SKIPped on every clean CI checkout, so the gate had no
# blocking path; GATES_STATIC puts it on the required static-gates lane.
# The canonical baseline writer is `bin/quality_gate_runner --full-tree
# --update-baseline`; --files is not used here so a partial scan can never
# rewrite the baseline.
check-quality-gate: ## Quality gate (SSOT-driven, full-tree AST scan; ratchet baseline)
	$(NIM) c $(NIM_TOOL_FLAGS) -o:bin/quality_gate_runner src/gate/runners/quality_gate_runner.nim
	bin/quality_gate_runner --full-tree

bin/validate_root_manifest: tools/ci/validate_root_manifest.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

# Imports ../ci/validate_root_manifest, so that source is its closure; the test
# binary also takes the validator source as a prerequisite.
build/validate_root_manifest_test: tools/tests/validate_root_manifest_test.nim tools/ci/validate_root_manifest.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:build/validate_root_manifest_test $<

validate-root-layout: bin/validate_root_manifest build/validate_root_manifest_test ## Filesystem Contract V2 root manifest validation + test battery (docs/spec/filesystem_contract.md)
	bin/validate_root_manifest
	AXIOM_PROJECT_ROOT=$(CURDIR) build/validate_root_manifest_test
	@echo "✅ validate-root-layout PASS — filesystem contract honored (validator + tests)"

# Aggregate verify-static parity targets (CI-identical ORDER; purity MUST be last)
sloc-verify: ## SLOC governance verify (Ratified Manifest ⊆ policy; member of GATES_STATIC; enforcement authority)
	$(NIM) c --hints:off -o:bin/sloc_verify tools/sloc_verify.nim
	bin/sloc_verify
	@echo "✅ sloc-verify PASS — governance contract honored"

local-verify-static: $(GATES_FAST) $(GATES_STATIC) ## non-intrusive verify-static gates (GATES_FAST ∪ GATES_STATIC; in-place safe)
	@echo "✅ local-verify-static PASSED — $(words $^) gates green"

local-verify-static-full: $(GATES_FAST) $(GATES_STATIC) $(GATES_FULL) check-mutation-harness check-git-purity ## All verify-static gates (worktree-only: mutation + purity)
	@echo "✅ local-verify-static-full PASSED — $(words $^) gates green"

# ── Merge-admission enforcement of the declared static gate set ──────
# DEBT#573: GATES_FAST ∪ GATES_STATIC was declared but executed by no required
# check — the only invocation surface was the local L2 target and the (bypassable)
# pre-push hook. This wrapper is what `.github/workflows/axiom-operational-slice.yml`
# invokes, so the workflow stays one `make` line and the gate set has exactly ONE
# definition. Requires bin/ax (env-check): the workflow runs it AFTER `make ci-compile`.
#
# Exclusions: check-func-first and check-func-first-selftest are excluded from
# this candidate-built CI wrapper because the B-owned isolated func-first-oracle
# job in axiom-operational-slice.yml runs the B-built judge and B selftest, and
# readiness-verdict asserts that job by positive equality. Local
# `make local-verify-static` still runs both targets unchanged.
LOCAL_VERIFY_STATIC_CI_EXCLUDED := check-func-first check-func-first-selftest
LOCAL_VERIFY_STATIC_CI_GATES := $(filter-out $(LOCAL_VERIFY_STATIC_CI_EXCLUDED),$(GATES_FAST) $(GATES_STATIC))
local-verify-static-ci: ## Merge-admission enforcement of GATES_FAST ∪ GATES_STATIC (required check step)
	@echo "=== [local-verify-static-ci] merge-admission static gate set ==="
	@if [ -n "$(LOCAL_VERIFY_STATIC_CI_EXCLUDED)" ]; then \
	  echo "EXCLUDED (DEBT-tracked): $(LOCAL_VERIFY_STATIC_CI_EXCLUDED)"; \
	fi
	@$(MAKE) --no-print-directory $(LOCAL_VERIFY_STATIC_CI_GATES)
	@echo "✅ local-verify-static-ci PASSED — $(words $(LOCAL_VERIFY_STATIC_CI_GATES)) declared static gates green at merge admission"

# Local fast preflight: run the locally reproducible subset of CI gates before a
# push so post-push required-check failures are minimized. It is NOT a substitute
# for GitHub App admission, merge-group ruleset verification, or the B-built
# func-first authority (the footer states what was not performed).
preflight: ## Fast local preflight before push (CI-adjacent; does not replace required checks)
	@echo "=== [preflight] local CI-adjacent preflight ==="
	@$(MAKE) --no-print-directory local-verify-static-ci
	@$(MAKE) --no-print-directory check-workflow-shell-syntax
	@if command -v git >/dev/null 2>&1 && git rev-parse --git-dir >/dev/null 2>&1; then \
	  if [ -x bin/reanchor_pin ]; then bin/reanchor_pin --ref HEAD --repo .; \
	  elif [ -x bin/reanchor_pin.exe ]; then bin/reanchor_pin.exe --ref HEAD --repo .; \
	  else echo "[preflight] reanchor_pin binary absent (loud): build bin/reanchor_pin to check closure drift"; fi; \
	fi
	@echo "LOCAL PREFLIGHT: PASS"
	@echo "  Local checks: PASS"
	@echo "  GitHub App admission: NOT PERFORMED"
	@echo "  Merge-group ruleset verification: NOT PERFORMED"
	@echo "  B-built func-first authority: NOT REPLACED (run check-func-first-selftest / check-func-first separately)"

# ── P3: Runtime preflight contracts ──────────────────────────────────
# Two independent substrate contracts; must NOT be merged into one target.

# Contract A: build state coherence — bin/ax is NOT executed.
# Compares the embedded BuildSourceHash in src/generated/build_env.nim
# against a live recomputation of the src/ tree hash.
# Mismatch → fail-closed exit 1 signals BLOCKED_BY_BUILD_STATE_COHERENCE.
# 판정은 PASS/FAIL; exit 1이면 타깃 실패.
check-build-state-coherence: ## Runtime preflight A: build state coherence (bin/ax 미실행)
	@bin/hermetic_build --check-source-hash

# Contract B: binary liveness — contract A must pass first.
# Verifies that bin/ax is executable and terminates within 120s.
# 계약은 '필수 command가 종료한다'이며 timeout 수치는 검사 수단.
# BLOCKED_BY_BINARY_LIVENESS failureReason 문자열 + exit 1로 표현.
check-binary-liveness: ## Runtime preflight B: binary liveness (계약 A 통과 후에만 유효)
	@test -x bin/ax || { echo "BLOCKED_BY_BINARY_LIVENESS: bin/ax not executable"; exit 1; }
	@timeout 120 bin/ax --version >/dev/null; rc=$$?; \
	if [ "$$rc" -eq 124 ]; then echo "BLOCKED_BY_BINARY_LIVENESS: bin/ax --version did not terminate within 120s"; exit 1; \
	elif [ "$$rc" -ne 0 ]; then echo "BLOCKED_BY_BINARY_LIVENESS: bin/ax --version exit=$$rc"; exit 1; \
	else echo "binary liveness OK"; fi

# ── P4: LocalExact for verify-contract ──────────────────────────────
# CI-identical local gate: reproduces verify-contract with the same
# substrate preflight and toolchain verification as the CI pipeline.
local-verify-contract-exact: ## LocalExact for verify-contract (CI-identical local gate)
	$(MAKE) check-build-state-coherence
	$(MAKE) check-binary-liveness
	$(MAKE) check-toolchain-pin
	$(MAKE) verify-contract

# Non-destructive toolchain pin verification — substitutes for CI's destructive
# `git clean -ffdx` determinism guard (ci.yml line 70) with a read-only grep approach.
# FAILS if any tool version mismatches the pinned version, without touching the worktree.
check-toolchain-pin:
	@echo "=== [check-toolchain-pin] toolchain version verification ==="
	@$(TOOLCHAIN_PIN_CORE)
	@echo "Toolchain pins OK"

# ── Phase 1: push-admissibility thin target + integrity ───────────────────
# Thin target executed in snapshot CWD (make -C <snapshot> push-admissibility).
# Uses prebuilt symlinks where the pre-push hook stages them (Phase 0 measurement
# basis); un-staged sub-make gates (check-repository-surface, validate-root-layout,
# check-merge-admission-cert-mirror, check-push-admissibility-integrity) compile
# snapshot-locally from the pushed OID's own sources — fail-safe closure that never
# depends on the hook's frozen symlink list (VS-PUSH-1 pattern).
# PUSH_ADMISSIBILITY_GATES는 선언이고 실행의 정본은 레시피의 `# @pushGate` 마커다:
# 첫 단계로 배선된 check-push-admissibility-integrity가 선언 == 실행 집합을 양방향
# 강제하고, 요약 라인은 --executed-summary 사출(마커 집합)만 인쇄한다(DEBT#534/535).
#
# check-debt is NO LONGER a push-set member (2026-11-25 hook pruning): it left
# PUSH_ADMISSIBILITY_GATES together with check-nim-theater and
# check-proof-unit-consistency. Enforcement lives in the required check
# `debt-registry-gate` (.github/workflows/debt-registry-gate.yml), which runs
# `bin/debt_engine --validate` (:48), `make check-nim-theater` (:52) and
# `bin/proof_unit_consistency_gate` (:72) unconditionally on every run, on the
# real merge candidate. check-debt itself and its GATES_FAST/local-ci uses
# remain UNCONDITIONAL.
# `push-admissibility-debt-prereqs` below staged the debt evaluators
# (bin/effect_contract_projection, bin/nimtry) for the removed RUN path; the
# recipe no longer invokes it. It is kept as an explicit manual entrypoint so
# the staging recipe is not lost — no recipe line depends on it.
push-admissibility: ## pre-push push-target OID static admissibility (snapshot CWD)
	@echo "=== push-admissibility: snapshot OID gates ==="
	@$(MAKE) --no-print-directory check-push-admissibility-integrity
	@bin/doc_path_validator  # @pushGate doc-path-validator
	@bin/proof_reconcile_gate  # @pushGate check-proof-unit-reconcile
	@if [ -f config/policy/epoch_manifest.json ]; then \
		bin/epoch_transaction_gate --diff "$$(git merge-base origin/main HEAD)" HEAD; \
	else \
		echo "[check-epoch-transaction] SKIP (loud): epoch manifest absent from this OID — pre-introduction snapshot; the 4-way binding invariant applies from its introducing commit onward"; \
	fi  # @pushGate check-epoch-transaction
	@$(MAKE) --no-print-directory check-merge-admission-cert-mirror  # @pushGate check-merge-admission-cert-mirror
	@$(MAKE) --no-print-directory check-determinism  # @pushGate check-determinism
	@$(MAKE) --no-print-directory check-git-access  # @pushGate check-git-access
	@$(MAKE) --no-print-directory check-monitor-purity  # @pushGate check-monitor-purity
	@$(MAKE) --no-print-directory check-layer-enforcement  # @pushGate check-layer-enforcement
	@$(MAKE) --no-print-directory check-layer-negative  # @pushGate check-layer-negative
	@gates=$$(bin/push_admission_integrity_gate --executed-summary) || { echo "[push-admissibility FAIL] executed-set emission failed — PASS summary suppressed (fail-closed)"; exit 1; }; \
	echo "PASS: $$gates green (snapshot)"

# ── Repository Surface ratchet (advisory adjudication layer) ──────────────
# merge authority는 GitHub다(CODEOWNERS + ruleset required check + merge queue) —
# 이 타깃은 merge 권한을 부여·거부하지 않으며 FAIL이어도 merge를 막지 않는다. 판정은
# merge-base(origin/main, HEAD)의 정책 × 브랜치 diff로 계산하는 조언적 surface 보고
# (base-policy binding)다; snapshot worktree(공유 refs)에서도 동일하게 동작한다.
# base에 정책이 없으면(계약 이전 main에서 떨어진 브랜치) FAIL — ax git sync로 계약
# 이후 main에 재단골 후 push. 미분류 경로는 PRODUCT(defaultClass, v51 · 전 op PASS),
# FROZEN은 열거된 경계에서 ADD/MODIFY/DELETE = FAIL.
# v99 (2026-11-16, 결정 #21): diff는 -c core.quotepath=false로 비-ASCII 경로의 git
# 인용 변형을 차단하고, HEAD에 정책이 존재하면 selfAmendment 판정에 참여시킨다
# (guard v2 — 없으면 base-only 판정). 판정기 바이너리는 CI(Gate A)와 달리 작업
# 트리에서 컴파일한다: 이 타깃은 우회 가능한 개발자 피드백 장치다.
check-repository-surface: bin/surface_guard ## Advisory surface report: base policy × branch diff
	@mkdir -p .axiom; \
	mb=$$(git merge-base origin/main HEAD); \
	git show "$$mb:config/repository_surface.json" > .axiom/surface_base_policy.json \
	  || { echo "[surface-gate FAIL] base $$mb 에 정책이 없다 — ax git sync 후 push"; exit 1; }; \
	git -c core.quotepath=false diff --name-status "$$mb" HEAD > .axiom/surface_changes.name-status; \
	if git show "HEAD:config/repository_surface.json" > .axiom/surface_head_policy.json 2>/dev/null; then \
	  bin/surface_guard --policy .axiom/surface_base_policy.json --head-policy .axiom/surface_head_policy.json --diff .axiom/surface_changes.name-status; \
	else \
	  bin/surface_guard --policy .axiom/surface_base_policy.json --diff .axiom/surface_changes.name-status; \
	fi

bin/surface_guard: tools/surface_guard.nim
	nim c --hints:off -d:release -o:$@ $<

# ── Depth-1 Git invariant (L3 depth-1): clause-1 push gate ─────────────────
# CI 검증 경로(depth-1 checkout: admission-check.yml + certificate-mint.yml)
# 에서 history/parent 객체 접근(grep-class 패턴: HEAD~, ^N, rev-list,
# merge-base, git log, git describe, @{, ...)을 차단한다. 전체 실행 클로저
# 인벤토리를 출력하며(감사 증거 겸용) breakers 발견 시 exit 1 (fail-closed).
# CHEAP: grep-class 스캔, 수십 ms — push-admissibility thin target에 배선.
check-git-access: ## depth-1 git invariant: CI history/parent access scan (grep-class)
	@if [ -f tools/ci/git_access_scan.sh ]; then \
	  bash tools/ci/git_access_scan.sh; \
	else \
	  echo "[check-git-access] SKIP (loud): tools/ci/git_access_scan.sh absent from this OID — pre-L3-d1 snapshot; the clause-1 invariant applies from its introducing commit onward"; \
	fi

# ── PR-landing monitor purity (Tier 0 reinforcement) ────────────────────────
# PR-landing 관측 표면(docs/agents/merge_admission_observation.md +
# tools/merge_ruleset_drift_monitor.nim + .opencode/skills/ci-watch/SKILL.md)에
# GitHub mutation 동사(gh pr merge, -X POST/PUT/PATCH/DELETE,
# enqueue/merge/ruleset/branch-protection mutation 이름)가 없음을 grep 스캔으로
# 강제한다. 런타임 감지는 불가능(GitHub는 request method를 감사하지 않음)하므로
# check-git-access와 동일하게 정적 강제다. monitor의 행위는 관측(GET/GraphQL
# query)뿐 — merge/ruleset authority는 GitHub다. Tier 0 강화: 관측 표면에
# mutation 레시피가 존재하지 않음을 보장할 뿐, 호출 토큰의 실제 권한까지
# 강제하지 않는다(보안 경계 아님). CHEAP: grep-class 스캔, 수십 ms —
# push-admissibility thin target에 배선 (tools/ci/monitor_purity_scan.sh).
check-monitor-purity: ## PR-landing monitor purity: 관측 표면 mutation 동사 scan (grep-class)
	@if [ -f tools/ci/monitor_purity_scan.sh ]; then \
	  bash tools/ci/monitor_purity_scan.sh; \
	else \
	  echo "[check-monitor-purity] SKIP (loud): tools/ci/monitor_purity_scan.sh absent from this OID — pre-introduction snapshot; the monitor-purity invariant applies from its introducing commit onward"; \
	fi

# ── Workflow run-block shell syntax + parse-poison (yml run: scalars) ─────
# 모든 .github/workflows/*.yml의 모든 `run:` 블록을 python3 yaml.safe_load로
# 전수 추출하여 bash -n 문법 검사. fail-closed: 단일 블록 오류(예: missing fi
# → EOF)에도 exit 1 — certificate-mint.yml step (2a) fi EOF 사고 (gate run
# 36250541060) + cmp 파일명 결함 클래스가 생산을 두 번 깨뜨린 것을 영구 차단.
# + 파스 독 룰(2026-10-14): 표현식 토큰 보유 run 스칼라 길이 > 21,000 → FAIL
# (계획 단계 HTTP 422 'Exceeded max expression length 21000' — 0-job·체크런
# 미생산 독; docs/spec/gh_run_observation_quirks.md Q4).
# zero-dep (python3+yaml, bash — 신규 외부 바이너리 없음; actionlint/shellcheck
# 는 prebuilt 바이너리 다운로드라 채택 거부, 도구 헤더에 근거). CHEAP: 수백 ms
# — push-admissibility thin target에 배선 (tools/ci/validate_workflow_shell.sh).
# 룰 셀프테스트: make test-workflow-poison-lint.
check-workflow-shell-syntax: ## workflow run: 블록 전수 bash -n 문법 게이트 (fail-closed)
	@if [ -f tools/ci/validate_workflow_shell.sh ]; then \
	  bash tools/ci/validate_workflow_shell.sh; \
	else \
	  echo "[check-workflow-shell-syntax] SKIP (loud): tools/ci/validate_workflow_shell.sh absent from this OID — pre-introduction snapshot; the run-block syntax invariant applies from its introducing commit onward"; \
	fi

.PHONY: check-bypass-ledger
NOW ?=
check-bypass-ledger: ## Ruleset bypass ledger capture freshness (manifest attestation; no remote re-diff)
	AXIOM_HERMETIC_BUILDING=1 $(NIM) c --hints:off --warnings:off -o:bin/rule_suite_bypass_ledger tools/ci/rule_suite_bypass_ledger.nim
	./bin/rule_suite_bypass_ledger check \
	  --manifest data/ci_optimization/rule_suite_bypass_ledger/capture_manifest.json \
	  --raw data/ci_optimization/rule_suite_bypass_ledger/raw/bypass_refs_heads_main.json \
	  --ledger data/ci_optimization/rule_suite_bypass_ledger/ledger.jsonl \
	  $(if $(NOW),--now "$(NOW)",)

.PHONY: check-bypass-window-records
check-bypass-window-records: ## Ruleset bypass window records: schema + pre/post-restore completeness (issue #700)
	AXIOM_HERMETIC_BUILDING=1 $(NIM) c --hints:off --warnings:off -o:bin/ruleset_bypass_window_record tools/ci/ruleset_bypass_window_record.nim
	./bin/ruleset_bypass_window_record verify --records docs/evidence/ruleset_bypass_windows

check-push-admissibility-integrity: bin/push_admission_integrity_gate ## Declared == executed set equality (recipe @pushGate markers) + universe membership — fail-closed (DEBT#534/535)
	@echo "=== [check-push-admissibility-integrity] declared == executed (recipe markers) ==="
	@bin/push_admission_integrity_gate --declared "$(PUSH_ADMISSIBILITY_GATES)" \
	  --universe "$(GATES_FAST) $(GATES_STATIC) $(GATES_FULL) check-repository-surface check-git-access check-monitor-purity check-workflow-shell-syntax"
	@echo "✅ push-admission-integrity PASS — declared set == executed set + universe membership"

# ── Productization Contract Preservation (verify-contract canonical gate) ─────
# Phase 0.5 (plan SSOT): make verify-contract = 유일한 canonical local entrypoint
# for Productization Contract Preservation (GO 6조건 회귀 방어).
# ENFORCED = G1 ∧ G2 ∧ G4 ∧ G6 ∧ G7 (G3 = Engineering Guard, G5 = 테스트 배선 미완료 — DEBT#432, 미포함).
# CI does not invoke the local `make verify-contract` wrapper. The tracked
# axiom-operational-slice workflow runs `make verify-contract-unit` (G2) and
# `make verify-contract-release-e2e-full` (G7-full), and the static-gates job
# runs `make local-verify-static-ci`.
# See docs/spec/verify_contract_coverage_matrix.md for the measured state.
#
# D1: verify-contract runs 4 subtargets in PARALLEL via &+wait (not runPool —
# see rationale below).  verify-contract-serial preserves the serial baseline
# for D3 cross-check.
#
# Orchestration choice: tools/process_pool.nim runPool is structurally built
# for "compile N homogeneous modules in parallel" — it takes a single
# buildCmd: proc(module: string): seq[string] and applies it uniformly to a
# seq[string] of modules, appending per-module --nimcache.  It cannot host
# 4 heterogeneous recipes (G1's worktree harness, G4's negative-compile
# shell logic, G7's multi-step e2e, G2's internal loop).  Therefore the
# plan's sanctioned fallback is used: the &+wait pattern proven at
# Makefile:589-606 (test-fast), adapted with per-subtarget exit-code capture
# via status files for fail-closed verdict reporting.
# runPool(90-94행)은 단일 buildCmd proc을 동질 module 배열에 적용하는 구조라 G1(worktree mutation harness)/G4(negative-compile) 같은 이질 recipe를 수용할 수 없어 &+wait를 채택.
# ── verify-contract shared artifact prebuild (DEBT#457) ────────────
# Build once → Freeze → Fan-out: the config/integrity.nims hooks compile
# bin/sync_certs + bin/feature_manifest_generator on EVERY nim c. Parallel
# subtargets relinking them concurrently collide on the shared output path
# (ETXTBSY / Permission denied — nim relinks on every `nim c`, there is no
# binary freshness skip). This prerequisite materializes them exactly once,
# serially, BEFORE fan-out; under AXIOM_VERIFY_CONTRACT_FANOUT=1 the hooks
# then execute the frozen binaries read-only (fail-closed when missing).
# Side effect: the first serial compile also warms hermeticPreBuild artifacts
# (bin/hermetic_build etc.), closing the fresh-checkout parallel build hole.
#
# Serial prewarm of config.nims' hermetic toolchain (DEBT#457 class).
# hermeticPreBuild runs on EVERY `nim c` and lazily relinks bin/hermetic_build,
# bin/sync_topology and bin/decision_binding_checker when they are absent or
# stale. The compiles above use -d:AXIOM_GATE_BOND=1, which SKIPS that block, so
# on a cold CI checkout the tools are still missing when the fan-out opens. Both
# lanes (g2g6g4 and g1's bin/purity_check prerequisite, which builds in the main
# tree) then enter hermeticPreBuild concurrently and race the relink of the same
# output path (measured: g2g6g4 exit 2, `ld: final link failed` on
# bin/decision_binding_checker, merge-queue run 49575157642). Building the three
# tools here, serially, before fan-out closes the race for both lanes at once
# and keeps G1 and g2g6g4 parallel (G1's ~315 s cold dominates, so serializing
# the pair would cost more). AXIOM_HERMETIC_BUILDING=1 makes these compiles skip
# the prebuild (no recursion); sync_topology and the decision checker are then
# executed once so config.nims' mtime guard sees fresh binaries in every lane.
# Because that prewarm (plus the producer's ci-compile-hermetic-measure step,
# which materializes a measured VerifierBuildId in build_env.nim) has already
# done the per-compile hermetic work serially, every fan-out lane additionally
# carries AXIOM_SKIP_HERMETIC_PREBUILD=1: config.nims skips hermeticPreBuild
# (~1.0 s per `nim c`, measured) but config/integrity.nims hooks stay active
# through AXIOM_VERIFY_CONTRACT_FANOUT=1 for g2/g6g4/g7. The flag fails closed
# unless the prewarmed binaries and measured VerifierBuildId are present.
verify-contract-artifacts: ## serial prebuild of shared contract artifacts (DEBT#457) + release bin/ax seed (DEBT#481)
	$(NIM) c -r --hints:off -d:AXIOM_GATE_BOND=1 -d:skipImportLint --skipUserCfg --out:bin/feature_manifest_generator tools/feature_manifest_generator.nim ensure
	$(NIM) c -r --hints:off -d:AXIOM_GATE_BOND=1 -d:skipImportLint --skipUserCfg --out:bin/sync_certs tools/sync_certs.nim --ensure
	# DEBT#481 residual closure: reduce bin/ax writers during fan-out to zero.
	# tests/config.nims guards on bin/ax existence at compile time and calls
	# quit(1) when it is missing, so g2/g6g4 depend on this serial seed. g1
	# builds inside its isolated worktree and is unaffected.
	#
	# Do NOT relink bin/ax (provenance-based, content-deterministic): CI runs
	# ci-compile before this target and supplies the authoritative bin/ax, then
	# binds that binary's SHA into the G7 evidence. Recompiling here would
	# change the binary bytes even for identical sources (--nimcache path and
	# timestamp) and invalidate the producer evidence. So when bin/ax is
	# executable and passes --check-provenance, skip the seed; only build a
	# local standalone binary when it is absent or provenance fails. A symlink
	# (the CAS stable entry) is likewise skipped.
	@if [ -L bin/ax ]; then echo "artifacts: bin/ax is the bootstrap CAS stable entry — seed skipped (A-1)"; \
	elif [ -x bin/ax ] && bin/ax --check-provenance >/dev/null 2>&1; then \
	  echo "artifacts: bin/ax provenance OK — seed skipped (CI/fresh build preserved)"; \
	else \
	  echo "artifacts: bin/ax absent or provenance FAILED — building release seed"; \
	  $(NIM) c -d:release --hints:off --nimcache:$(VC_NIMCACHE_g7) -o:bin/ax src/cli/main.nim; \
	fi
	@echo "artifacts: prewarming hermetic toolchain serially (hermetic_build, sync_topology, decision_binding_checker)"
	@AXIOM_HERMETIC_BUILDING=1 $(NIM) c --hints:off -o:bin/hermetic_build tools/hermetic_build.nim
	@AXIOM_HERMETIC_BUILDING=1 $(NIM) c --hints:off -o:bin/sync_topology tools/sync_topology.nim
	@AXIOM_HERMETIC_BUILDING=1 $(NIM) c --hints:off -o:bin/decision_binding_checker tools/decision_binding_checker.nim
	@bin/sync_topology >/dev/null
	@bin/decision_binding_checker >/dev/null
	@# The fan-out freeze (AXIOM_SKIP_HERMETIC_PREBUILD=1) is fail-closed on a
	@# measured VerifierBuildId. CI's ci-compile-hermetic-measure already wrote
	@# it; self-heal the unmeasured seed locally, serially, at zero CI cost.
	@if ! grep -qE 'VerifierBuildId\* = "[0-9a-f]{64}"' src/generated/build_env.nim 2>/dev/null; then \
	  echo "artifacts: build_env.nim unmeasured — running bin/hermetic_build serially"; \
	  bin/hermetic_build; \
	fi

# verify-contract fan-out (PRUNE #1 — shared canonical proof artifact): G7-full
# is the producer. It runs the single --target normalizeMaxWorkers prove and
# seals the evidence (logs/verify_contract_e2e_report.json,
# logs/ax_proof_state.json, logs/run-manifest.json + receipt). G7-consume then
# re-derives the projection from those artifacts and byte-compares it against the
# sealed manifest — it never re-proves. Because consume REQUIRES fresh evidence
# from the same checkout, verify-contract runs full BEFORE consume; there is no
# fallback prove path (a missing/!= receipt is a hard FAIL, not a silent
# re-run). Duplication record + artifact contract:
# docs/spec/execution_accounting_contract.md §16.
# verify-contract is the single canonical entrypoint and the ONLY execution
# path for all four GO-contract buckets (G1, G2, G6·G4, G7). It is NOT
# splittable: a run that prints the ENFORCED banner while skipping a bucket is
# exactly the fail-open this target exists to prevent. The former
# CONTRACT_SKIP_G7 switch (Slice 3-AF-2) let a caller drop G7 and still print
# success; it is removed outright rather than defaulted-off, because a
# reachable switch is a reachable hole.
#
# Execution order is fixed and fail-closed:
#   1. verify-contract-artifacts  (serial prebuild; fails the whole run if it fails)
#   2. g2 / g1 / g6g4 / g7        (parallel fan-out; every .status must read exactly "0")
#   3. verify-contract-release-e2e-consume  (G7 consumer: re-derives + byte-compares)
# G7-full is a fan-out lane because its only prerequisite is the serial prebuild
# (bin/ax provenance + frozen helpers). It writes only logs/ evidence, its own
# nimcaches and build/tmp/r5_failure, none of which the other lanes touch. The
# consumer requires step 2's sealed G7 evidence from THIS run, so it can never be
# a parallel sibling of step 2 — the producer has to finish before the consumer
# starts, or the consumer degrades into a second prove (PRUNE #1 violation).
# Contract fan-out membership — ONE list drives both the backgrounding and the
# status-verification loop. G2 (verify-contract-unit) and G6/G4
# (verify-scenario-oracles) are separate lanes: the shared-binary relink race
# that once forced them serial (merge-queue run 49563795946, g6g4 exit 2
# "Permission denied") is closed by verify-contract-artifacts, which prewarms
# hermetic_build/sync_topology/decision_binding_checker serially before the
# fan-out; under AXIOM_VERIFY_CONTRACT_FANOUT=1 feature_manifest_generator and
# sync_certs are frozen read-only. G7 (verify-contract-release-e2e-full) carries
# the same freeze so its nim compiles never relink the frozen helpers while
# g2/g6g4 execute them. G1 is a separate lane: it runs in an isolated worktree.
CONTRACT_FANOUT_TARGETS := g2 g6g4 g1 g7

# verify-contract fan-out nimcache isolation (DEBT#481).
# MUST NOT live under build/nimcache/: reason it was isolated in the first place
# was a hermetic block that wiped that tree on an envHash MISS (gcc "can't
# create .../@pverification@...nim.c.o", ld "cannot find
# .../@pcore@...nim.c.o", and at run time "cannot open:
# .../build/nimcache/verify-contract-release-e2e/ax.json [IOError]"). That wipe
# is gone now (config.nims no longer clears build/nimcache, DEBT#417 fixed
# 2026-10-05), but the external root is retained as defense-in-depth: keeping
# the fan-out cache outside build/nimcache makes per-subtarget isolation
# structural rather than dependent on that invariant holding forever.
# (ci/checker.mk ci-compile keeps its per-product nimcache INSIDE build/nimcache
# because every ci-compile product sets AXIOM_HERMETIC_BUILDING=1, which skips
# hermeticPreBuild entirely — different hazard, different mitigation.)
VERIFY_CONTRACT_NIMCACHE_ROOT ?= build/nimcache-verify-contract
VC_NIMCACHE_g2 := $(VERIFY_CONTRACT_NIMCACHE_ROOT)/g2-verify-contract-unit
VC_NIMCACHE_g6g4 := $(VERIFY_CONTRACT_NIMCACHE_ROOT)/g6g4-verify-scenario-oracles
VC_NIMCACHE_g7 := $(VERIFY_CONTRACT_NIMCACHE_ROOT)/g7-verify-contract-release-e2e
VC_NIMCACHE_pb := $(VERIFY_CONTRACT_NIMCACHE_ROOT)/pb-direct-proof-boundary

# $(call contract_fanout,<log-tag>,<sub-make-target>,<env-prefix>)
# One backgrounded sub-make per member, writing its own log + exit-status file.
# The body deliberately does NOT end with a line-continuation backslash: a
# trailing '\' on the last body line makes make fold the following 'endef' into
# the body ("missing 'endef'"). Call sites supply the continuation.
# $(3) carries AXIOM_VERIFY_CONTRACT_FANOUT=1 for every member except g1: that
# marker freezes the shared contract artifacts (config/integrity.nims
# manifestBootstrap / certManifestBootstrap) so parallel subtargets consume
# bin/feature_manifest_generator + bin/sync_certs read-only instead of relinking
# them concurrently (DEBT#457). g1 runs the mutation harness in an isolated
# worktree and was never part of that freeze. Every member also carries
# AXIOM_SKIP_HERMETIC_PREBUILD=1: the serial verify-contract-artifacts prewarm
# already built bin/hermetic_build + bin/sync_topology +
# bin/decision_binding_checker and ran sync_topology + the decision-binding
# ratchet once, so the lanes skip config.nims' per-compile hermeticPreBuild
# (~1.0 s per `nim c`) while keeping their integrity hooks active.
#
# Each member also stamps its own start/end epoch. The report loop deletes
# .verify-contract-logs on success, so without these the per-lane duration is
# unobservable from CI and only the wall is recoverable, which cannot tell
# "g1 dominates" from "g2g6g4 dominates" when both finish under the same wait.
# The stamps are written inside the subshell, so they survive a member that
# fails (the log is still printed) and are removed with the directory.
define contract_fanout
	( echo $$$$ > .verify-contract-logs/$(1).pid; date +%s > .verify-contract-logs/$(1).start; $(3)$(MAKE) $(2) > .verify-contract-logs/$(1).log 2>&1; echo $$? > .verify-contract-logs/$(1).status; date +%s > .verify-contract-logs/$(1).end ) &
endef

.PHONY: verify-contract verify-contract-artifacts verify-contract-serial \
        verify-contract-unit verify-invariant-mutation verify-scenario-oracles \
        verify-contract-g2-g6g4
verify-contract: verify-contract-artifacts ## Productization Contract Preservation — the only canonical entrypoint (artifacts -> parallel G1/G2/G6G4/G7-full -> G7-consume)
	@echo "=== [verify-contract] Productization Contract Preservation (GO contract regression defense) ==="
	@rm -rf .verify-contract-logs
	@mkdir -p .verify-contract-logs
	@echo "--- parallel fan-out: $(CONTRACT_FANOUT_TARGETS) ---"
	$(call contract_fanout,g2,verify-contract-unit,AXIOM_VERIFY_CONTRACT_FANOUT=1 AXIOM_SKIP_HERMETIC_PREBUILD=1 ) \
	$(call contract_fanout,g6g4,verify-scenario-oracles,AXIOM_VERIFY_CONTRACT_FANOUT=1 AXIOM_SKIP_HERMETIC_PREBUILD=1 ) \
	$(call contract_fanout,g1,verify-invariant-mutation,AXIOM_SKIP_HERMETIC_PREBUILD=1 ) \
	$(call contract_fanout,g7,verify-contract-release-e2e-full,AXIOM_VERIFY_CONTRACT_FANOUT=1 AXIOM_SKIP_HERMETIC_PREBUILD=1 ) \
	wait; \
	FAIL=0; \
	for target in $(CONTRACT_FANOUT_TARGETS); do \
	  if [ ! -f .verify-contract-logs/$$target.status ]; then \
	    echo "[FAIL] $$target (status file missing — evidence lost)"; FAIL=$$((FAIL+1)); \
	  else \
	    status=$$(cat .verify-contract-logs/$$target.status); \
	    if [ -f .verify-contract-logs/$$target.start ] && [ -f .verify-contract-logs/$$target.end ]; then \
	      s0=$$(cat .verify-contract-logs/$$target.start); e0=$$(cat .verify-contract-logs/$$target.end); \
	      echo "[LANE] $$target elapsed=$$((e0 - s0))s"; \
	    fi; \
	    if [ "$$status" = "0" ]; then \
	      echo "[PASS] $$target"; \
	    else \
	      echo "[FAIL] $$target (status: '$$status')"; cat .verify-contract-logs/$$target.log; FAIL=$$((FAIL+1)); \
	    fi; \
	    if [ -f .verify-contract-logs/$$target.log ]; then \
	      grep -E '^  \[(STAGE|PHASE)\] ' .verify-contract-logs/$$target.log || true; \
	    fi; \
	  fi; \
	done; \
	rm -rf .verify-contract-logs; \
	if [ "$$FAIL" -gt 0 ]; then echo "❌ verify-contract: $$FAIL subtarget(s) failed"; exit 1; fi
	@$(MAKE) --no-print-directory verify-contract-release-e2e-consume
	@echo "✅ verify-contract PASSED — Productization Contract Preservation ENFORCED (G1·G2·G6G4·G7)"

# verify-contract fans out g2, g6g4, g1 and g7 as independent lanes. G2 and G6/G4
# used to share one serial lane because every `nim c` evaluates config.nims'
# hermeticPreBuild, which relinked bin/sync_topology and
# bin/decision_binding_checker on a cold checkout; two concurrent members then
# raced the relink (measured: merge queue run 49563795946, g6g4 exit 2).
# verify-contract-artifacts now prewarms those tools serially before the
# fan-out, and AXIOM_VERIFY_CONTRACT_FANOUT freezes feature_manifest_generator
# and sync_certs read-only, so the race is closed and the two lanes can run
# concurrently. The [LANE] elapsed lines emitted by verify-contract measure the
# per-lane wall; read them before assuming which lane leads.
# This target remains as the serial pair used by the serial baseline
# (verify-contract-serial) and direct invocation.
verify-contract-g2-g6g4:
	@$(MAKE) --no-print-directory verify-contract-unit || exit 1
	@$(MAKE) --no-print-directory verify-scenario-oracles || exit 1

verify-contract-serial: ## Productization Contract Preservation — serial baseline (for D3 cross-check)
	@echo "=== [verify-contract-serial] Productization Contract Preservation — SERIAL baseline ==="
	@$(MAKE) verify-contract-unit         || exit 1  # G2: canonical count/outcome 단일 authority chain
	@$(MAKE) verify-invariant-mutation    || exit 1  # G1: invariant mutation harness (M1·M2·M3 die)
	@$(MAKE) verify-scenario-oracles      || exit 1  # G6·G4: runtime/reference DATA-FLOW + fail-closed
	@$(MAKE) verify-contract-release-e2e  || exit 1  # G7: release bin/ax E2E (same executable)
	@echo "✅ verify-contract-serial PASSED — Productization Contract Preservation ENFORCED"

# G2 — GO-critical contract invariant unit tests (단일 authority 체인 봉인:
# resolveNodeOutcome → canonical outcome → canonicalVerifiedCount → prove/report/status/self-healing).
# certLeanVerified/certGreen/certVerifiedAxiom 은 독립 count authority 가 아님 (§계획).
CONTRACT_UNIT_TESTS := tests/unit/resolve_node_outcome_test.nim \
                       tests/unit/evidence_propagation_test.nim \
                       tests/unit/candidate_eligibility_test.nim \
                       tests/unit/execution_identity_propagation_test.nim \
                       tests/unit/bundle_digest_test.nim \
                       tests/unit/promotion_semantics_test.nim \
                       tests/unit/certificate_eligibility_test.nim \
                       tests/unit/proof_state_machine_test.nim \
                       tests/unit/test_doc_reference_contract_core.nim \
                       tests/unit/test_make_probe_integration.nim

verify-contract-unit: ## G2 — GO-critical contract invariant unit tests (단일 canonical count authority)
	@echo "=== [verify-contract-unit] GO-critical contract invariants ==="
	@for t in $(CONTRACT_UNIT_TESTS); do \
		echo "  -- $$t"; \
		$(NIM) c -r --hints:off --nimcache:$(VC_NIMCACHE_g2) "$$t" || exit 1; \
	done
	@echo "✅ verify-contract-unit PASSED"

# G1 — invariant mutation harness 를 isolated worktree 에서 실행.
# invariant_mutation_harness.sh 는 tracked source 를 sed 로 변형 후 git checkout 복원하므로
# 반드시 원본 working tree 가 아닌 격리 worktree 에서 실행해야 한다 (계획 §isolated worktree).
# tools/local_purity_check.nim 의 --exec-cmd 모드가 바로 그 격리 바깥 worktree 에서
# 임의 shell command 를 실행한다.
verify-invariant-mutation: bin/purity_check ## G1 — invariant mutation harness (M1·M2·M3 die, isolated worktree)
	@echo "=== [verify-invariant-mutation] invariant mutation harness (isolated worktree) ==="
	@# A provenance-verified bin/ax of THIS tree is the harness's documented
	@# tests/config.nims guard token (AXIOM_AX_BIN); the harness copies it into
	@# its throwaway archive copy. When present, purity_check skips the ~140s
	@# in-slot `nimble build` (which it otherwise needs only to seed that
	@# token). Absent/stale bin/ax keeps the self-contained slot build.
	@if [ -x bin/ax ] && bin/ax --check-provenance >/dev/null 2>&1; then \
	  AXIOM_AX_BIN="$(CURDIR)/bin/ax" bin/purity_check --warm-nimcache --exec-cmd 'bash tools/invariant_mutation_harness.sh'; \
	else \
	  bin/purity_check --warm-nimcache --exec-cmd 'bash tools/invariant_mutation_harness.sh'; \
	fi
	@echo "✅ verify-invariant-mutation PASSED — M1·M2·M3 died"

# G4 checker: the fixture's compile must fail for the RIGHT reason. The old
# recipe accepted ANY non-zero compile as a pass, so a broken import or missing
# compiler masqueraded as a fail-closed rejection. This checker runs the pinned
# compiler itself and asserts exit 1 + the exact private-field diagnostic.
build/check_forge_receipt_reject: tests/ci/check_forge_receipt_reject.nim $(SRC_LINKED_TOOL_SRCS)
	$(NIM) c $(NIM_TOOL_FLAGS) --skipUserCfg -o:$@ $<

# G6·G4 — scenario 5/6 oracle + negative compile-reject(fail-closed) DATA-FLOW 검증.
verify-scenario-oracles: ## G6·G4 — runtime/reference boundary DATA-FLOW + fail-closed oracles
	@echo "=== [verify-scenario-oracles] GAP-B scenario 5/6 oracles + G4 fail-closed ==="
	@echo "  -- tests/gateway/state_manager_self_healing_test.nim (scenario 5 projection count)"
	@$(NIM) c -r --hints:off --nimcache:$(VC_NIMCACHE_g6g4) tests/gateway/state_manager_self_healing_test.nim || exit 1
	@echo "  -- tests/unit/test_evidence_truth_boundary.nim (scenario 6 oracle)"
	@$(NIM) c -r --hints:off --nimcache:$(VC_NIMCACHE_g6g4) tests/unit/test_evidence_truth_boundary.nim || exit 1
	@echo "  -- tests/verification/test_g6_* (runtime=VERIFIED / reference=FAILED DATA-FLOW)"
	@for t in tests/verification/test_g6_prove_runtime_vault.nim \
	          tests/verification/test_g6_verify_journal_not_reference.nim \
	          tests/verification/test_g6_runtime_reference_divergence.nim; do \
		echo "     -- $$t"; \
		$(NIM) c -r --hints:off --nimcache:$(VC_NIMCACHE_g6g4) "$$t" || exit 1; \
	done
	@echo "  -- tests/ci/check_forge_receipt_reject.nim — compiler must REACH the initializer and reject the fixture (G4)"
	@$(MAKE) --no-print-directory build/check_forge_receipt_reject
	@build/check_forge_receipt_reject "$(NIM)" "$(VC_NIMCACHE_g6g4)/forge-receipt-reject"
	@echo "✅ verify-scenario-oracles PASSED"

# Standalone and serial entry: build the release executable, then use the
# same producer and consumer as the aggregate. The toolchain is provisioned.
verify-contract-release-e2e: verify-e2e-reset-evidence ## G7 — build, run G7-full once, then consume
	@$(MAKE) --no-print-directory ci-compile AXIOM_S5_BUILD_SKIP=0
	@lake --dir proofs build ircheck
	@$(MAKE) --no-print-directory verify-contract-release-e2e-full
	@$(MAKE) --no-print-directory verify-contract-release-e2e-consume
	@echo "✅ verify-contract-release-e2e PASSED"

# The aggregate must finish all bin/ax writers before G7-full starts (the serial
# artifact prebuild is the last writer) and schedule this target after G7-full
# in the same checkout. Status is a separate CLI observability contract
# (tests/cli/test_axiom_status.nim), not proof evidence.
.PHONY: verify-contract-release-e2e-consume
build/verify_g7_evidence: tools/ci/verify_g7_evidence.nim $(SRC_LINKED_TOOL_SRCS) config.nims ci/checker.mk Makefile
	$(NIM) c $(NIM_TOOL_FLAGS) --skipUserCfg -d:release --nimcache:$(VC_NIMCACHE_g7)/evidence -o:$@ $<

verify-contract-release-e2e-consume: build/verify_g7_evidence ## G7 — validate the completed G7-full run without rebuilding ax or proving
	@build/verify_g7_evidence consume
	@echo "✅ verify-contract-release-e2e-consume PASSED"

.PHONY: test-g7-evidence
test-g7-evidence: ## Exercise G7-consume positive and negative cases against a completed local G7-full run
	$(NIM) c -r $(NIM_TOOL_FLAGS) --skipUserCfg --nimcache:$(VC_NIMCACHE_g7)/evidence-test \
	  -o:build/test_g7_evidence tests/ci/test_verify_g7_evidence.nim

# Launch evidence manifest (Productization Contract v1 P1-P6). The frozen
# verdict predicate set is measured over the artifacts G7-full already sealed;
# this layer does NOT add a predicate and does NOT re-prove (PRUNE #1).
# Freeze spec: docs/spec/productization_contract_freeze_v1.md section 2.
# The manifest is the fail-closed precondition object a release job consumes.
EVIDENCE_MANIFEST_NIMCACHE := $(VERIFY_CONTRACT_NIMCACHE_ROOT)/evidence-manifest

build/evidence_reproduction: tools/ci/evidence_reproduction.nim $(SRC_LINKED_TOOL_SRCS) config.nims ci/checker.mk Makefile
	$(NIM) c $(NIM_TOOL_FLAGS) --skipUserCfg -d:release --nimcache:$(EVIDENCE_MANIFEST_NIMCACHE)/reproduction -o:$@ $<

build/evidence_manifest: tools/ci/evidence_manifest.nim $(SRC_LINKED_TOOL_SRCS) config.nims ci/checker.mk Makefile
	$(NIM) c $(NIM_TOOL_FLAGS) --skipUserCfg -d:release --nimcache:$(EVIDENCE_MANIFEST_NIMCACHE)/manifest -o:$@ $<

evidence-reproduction: build/evidence_reproduction ## P4 — measure a second fresh canonical execution against the sealed one
	@build/evidence_reproduction

evidence-manifest-seal: build/evidence_manifest ## Seal the P1-P6 launch evidence manifest over this run
	@build/evidence_manifest seal

evidence-manifest-verify: build/evidence_manifest ## Fail closed unless the sealed manifest re-derives and the launch verdict is GO
	@build/evidence_manifest verify

.PHONY: test-evidence-manifest
test-evidence-manifest: ## Exercise evidence-manifest positive and per-predicate negative cases
	$(NIM) c -r $(NIM_TOOL_FLAGS) --skipUserCfg --nimcache:$(EVIDENCE_MANIFEST_NIMCACHE)/test \
	  -o:build/test_evidence_manifest tests/ci/test_evidence_manifest.nim

# §3 direct proof boundary conformance (docs/spec/direct_proof_boundary.md).
# Turns the normative per-construct statuses into executable assertions, and is
# a prerequisite of verify-contract-release-e2e-full — the target the required
# `axiom-operational-slice` check runs — so doc/code divergence fails CI there.
.PHONY: verify-proof-boundary
verify-proof-boundary: ## §3 direct proof boundary conformance (docs/spec/direct_proof_boundary.md)
	@echo "=== [verify-proof-boundary] direct proof boundary conformance ==="
	@$(NIM) c -r --hints:off --nimcache:$(VC_NIMCACHE_pb) tests/trusted/test_direct_proof_boundary.nim || exit 1
	@echo "✅ verify-proof-boundary PASSED"

## ── Rust lane live venue (issue #397) ────────────────────────────────────────
## The extraction venue is pin-exact Charon. The upstream AeneasVerif/charon
## release tarball is refused: it reports 0.1.281 (cde1085a08aeb97c333e80cb6bec...
## ...9155d826924f) -- a different commit than the pin (docs/spec/
## rust_toolchain_quirks.md Q7). `make build-charon-rust` does not exist.
## No actions/cache entry exists for it: .github/actions/setup-axiom-toolchain
## declares ~/.local/bin "z3/jq ONLY" and quarantines it on a non-exact restore,
## and ~/.rustup/~/.cargo are outside the action. Instead, a sha256-pinned
## immutable GitHub Release asset built from CHARON_PIN_COMMIT on Ubuntu 24.04
## provides the fast-path into gitignored build/charon/bin, falling back
## fail-closed to a full source build on any fetch, digest, or identity mismatch.
## The lane's exit contract (axiom.rust-lane.exit.v1) answers exit 1 on an
## unresolved unknown-only report; that fail-closed shape IS the success
## condition here, because exit 0 would claim a verification nothing supports.

CHARON_PIN_VERSION     := 0.1.281
CHARON_PIN_COMMIT      := 798016509139eb51f0d764645f76d068d34ba5f6
CHARON_PIN_IDENTITY    := $(CHARON_PIN_VERSION) ($(CHARON_PIN_COMMIT))
CHARON_RUST_TOOLCHAIN  := nightly-2026-09-17
CHARON_REPO_URL        := https://github.com/AeneasVerif/charon
CHARON_BUILD_DIR       := build/charon
CHARON_BIN             := $(CHARON_BUILD_DIR)/bin/charon
CHARON_DRIVER          := $(CHARON_BUILD_DIR)/bin/charon-driver
CHARON_NET_RETRIES     := 3
CHARON_ASSET_VERSION   := 0.1.281
CHARON_ASSET_COMMIT    := 798016509139eb51f0d764645f76d068d34ba5f6
CHARON_ASSET_TOOLCHAIN := nightly-2026-09-17
CHARON_ASSET_TAG       := supply-pins-charon-0.1.281-79801650
CHARON_ASSET_NAME      := charon-0.1.281-79801650-linux-x86_64.tar.gz
CHARON_ASSET_URL       := https://github.com/Archright/Axiom/releases/download/$(CHARON_ASSET_TAG)/$(CHARON_ASSET_NAME)
CHARON_ASSET_SHA256    := ff5054ce03d8ad8a93f05ca2ca8971ed8968b3ce3e6d3ec4b3bdf21013d7176c

## §10.8 batch mode: without --target the candidate set is the scope lock's
## DECLARED rust_targets (the lock IS the manifest; no new CLI flag). The
## escape probe declares none of its symbols, so this live venue asserts the
## fail-closed NOT-FOUND batch: six declared rows (declaration order), zero
## guard attempts, zero certificates, exit 1 under axiom.rust-lane.exit.v1.
RUST_LANE_PROJECT     := tests/fixtures/rust/axiom_escape_probe
RUST_LANE_EXPECT_EXIT := 1
RUST_LANE_COVERAGE    := coverage: total=2 addressable=6 guardAttempted=0 verified=0 unknown=6 error=0
RUST_LANE_DONE        := done: verified=0/6 failed=0 unknown=6 error=0
RUST_LANE_LEAN_OLEAN  := proofs/.lake/build/lib/lean/IR/AxiomIRExpr.olean
RUST_LANE_BUILD_STAMP := src/generated/build_metadata.json

.PHONY: provision-charon-pinned verify-rust-lane-live

provision-charon-pinned: ## Pin-exact Charon (immutable supply asset fast-path + source fallback) at build/charon/bin
	@set -eu; \
	ROOT="$$PWD"; \
	BDIR="$$ROOT/$(CHARON_BUILD_DIR)"; \
	SRCDIR="$$BDIR/src"; CRATEDIR="$$SRCDIR/charon"; TDIR="$$BDIR/target"; \
	PIN='$(CHARON_PIN_IDENTITY)'; \
	fail() { echo "[charon][FAIL] $$*" >&2; exit 1; }; \
	retry() { n=0; while [ "$$n" -lt $(CHARON_NET_RETRIES) ]; do \
	    n=$$((n + 1)); \
	    if "$$@"; then return 0; fi; \
	    echo "[charon] network step failed (attempt $$n/$(CHARON_NET_RETRIES)): $$*" >&2; \
	    sleep $$((n * 5)); \
	  done; return 1; }; \
	command -v rustup >/dev/null 2>&1 || \
	  fail "rustup is not on PATH. It is a RUNTIME requirement, not only a build one: the charon driver resolves its toolchain via 'rustup run $(CHARON_RUST_TOOLCHAIN) ...' (charon/src/bin/charon/toolchain.rs:in_toolchain), so extraction cannot start without it"; \
	if [ -x "$$BDIR/bin/charon" ] && [ -x "$$BDIR/bin/charon-driver" ]; then \
	  M=""; \
	  if OUT="$$("$$BDIR/bin/charon" version 2>/dev/null)"; then \
	    M="$$(printf '%s\n' "$$OUT" | head -n 1 | tr -d '\r')"; \
	  fi; \
	  if [ "$$M" = "$$PIN" ] && rustup run '$(CHARON_RUST_TOOLCHAIN)' rustc --version >/dev/null 2>&1; then \
	    echo "[charon] idempotent skip -- $$BDIR/bin already reports '$$M'"; exit 0; \
	  fi; \
	  echo "[charon] installed binary or toolchain incomplete ('$${M:-<none>}') -- reprovisioning"; \
	fi; \
	mkdir -p "$$BDIR/bin"; \
	echo "[charon] [1/4] toolchain $(CHARON_RUST_TOOLCHAIN) (--profile minimal + --toolchain, so the rust-toolchain file's miri + 7 cross-targets are NOT pulled)"; \
	retry rustup toolchain install '$(CHARON_RUST_TOOLCHAIN)' --profile minimal --no-self-update >/dev/null 2>&1 \
	  || fail "rustup toolchain install $(CHARON_RUST_TOOLCHAIN) failed after $(CHARON_NET_RETRIES) attempts"; \
	retry rustup component add rustc-dev llvm-tools rust-src --toolchain '$(CHARON_RUST_TOOLCHAIN)' >/dev/null 2>&1 \
	  || fail "rustup component add (rustc-dev llvm-tools rust-src) failed after $(CHARON_NET_RETRIES) attempts"; \
	if [ "$$(uname -s)" = "Linux" ] && [ "$$(uname -m)" = "x86_64" ] && \
	   [ '$(CHARON_PIN_VERSION)' = '$(CHARON_ASSET_VERSION)' ] && \
	   [ '$(CHARON_PIN_COMMIT)' = '$(CHARON_ASSET_COMMIT)' ] && \
	   [ '$(CHARON_RUST_TOOLCHAIN)' = '$(CHARON_ASSET_TOOLCHAIN)' ] && \
	   command -v curl >/dev/null 2>&1; then \
	  echo "[charon] [fast-path] fetching immutable supply asset $(CHARON_ASSET_TAG)"; \
	  TMP_TAR="$$(mktemp)"; \
	  if retry curl -fsSL --max-time 60 -o "$$TMP_TAR" '$(CHARON_ASSET_URL)'; then \
	    ACT_SHA="$$(sha256sum "$$TMP_TAR" | cut -d' ' -f1)"; \
	    if [ "$$ACT_SHA" = '$(CHARON_ASSET_SHA256)' ]; then \
	      if tar -xzf "$$TMP_TAR" -C "$$BDIR/bin" charon charon-driver; then \
	        chmod 0755 "$$BDIR/bin/charon" "$$BDIR/bin/charon-driver"; \
	        rm -f "$$TMP_TAR"; \
	        M=""; \
	        if OUT="$$("$$BDIR/bin/charon" version 2>/dev/null)"; then \
	          M="$$(printf '%s\n' "$$OUT" | head -n 1 | tr -d '\r')"; \
	        fi; \
	        if [ "$$M" = "$$PIN" ]; then \
	          echo "[charon] pinned identity ok (supply asset): $$M"; \
	          exit 0; \
	        fi; \
	        echo "[charon] supply asset pin mismatch ('$${M:-<none>}' != '$$PIN') -- falling back to source build" >&2; \
	        rm -f "$$BDIR/bin/charon" "$$BDIR/bin/charon-driver"; \
	      else \
	        rm -f "$$TMP_TAR"; \
	        echo "[charon] supply asset extract failed -- falling back to source build" >&2; \
	      fi; \
	    else \
	      rm -f "$$TMP_TAR"; \
	      echo "[charon] supply asset sha256 mismatch (got $$ACT_SHA) -- falling back to source build" >&2; \
	    fi; \
	  else \
	    rm -f "$$TMP_TAR"; \
	    echo "[charon] supply asset download failed -- falling back to source build" >&2; \
	  fi; \
	fi; \
	echo "[charon] [2/4] source clone at commit $(CHARON_PIN_COMMIT)"; \
	if [ ! -d "$$SRCDIR/.git" ]; then \
	  rm -rf "$$SRCDIR"; \
	  retry git clone --filter=blob:none '$(CHARON_REPO_URL)' "$$SRCDIR" >/dev/null 2>&1 \
	    || fail "git clone $(CHARON_REPO_URL) failed after $(CHARON_NET_RETRIES) attempts"; \
	fi; \
	if [ "$$(git -C "$$SRCDIR" rev-parse HEAD 2>/dev/null || echo none)" != '$(CHARON_PIN_COMMIT)' ]; then \
	  retry git -C "$$SRCDIR" fetch --depth 1 origin '$(CHARON_PIN_COMMIT)' >/dev/null 2>&1 \
	    || fail "git fetch --depth 1 origin $(CHARON_PIN_COMMIT) failed after $(CHARON_NET_RETRIES) attempts"; \
	  git -C "$$SRCDIR" checkout --force '$(CHARON_PIN_COMMIT)' >/dev/null 2>&1 \
	    || fail "git checkout --force $(CHARON_PIN_COMMIT) failed"; \
	fi; \
	AT="$$(git -C "$$SRCDIR" rev-parse HEAD 2>/dev/null || echo none)"; \
	[ "$$AT" = '$(CHARON_PIN_COMMIT)' ] || fail "source is at '$$AT', not the pin '$(CHARON_PIN_COMMIT)'"; \
	echo "[charon] [3/4] cargo build --release --locked (CARGO_TARGET_DIR=$(CHARON_BUILD_DIR)/target)"; \
	if [ ! -x "$$TDIR/release/charon" ]; then \
	  ( cd "$$CRATEDIR" && retry env RUSTUP_TOOLCHAIN='$(CHARON_RUST_TOOLCHAIN)' CARGO_TARGET_DIR="$$TDIR" cargo build --release --locked ) \
	    || fail "cargo build --release --locked failed after $(CHARON_NET_RETRIES) attempts (cold: ~4-6 min / ~460 MB build tree on 4 cores)"; \
	fi; \
	[ -x "$$TDIR/release/charon" ] || fail "no build product at $(CHARON_BUILD_DIR)/target/release/charon"; \
	echo "[charon] [4/4] install to $(CHARON_BUILD_DIR)/bin (charon and charon-driver must be co-located — toolchain.rs:driver_path uses current_exe().with_file_name)"; \
	install -m 0755 "$$TDIR/release/charon" "$$BDIR/bin/charon"; \
	install -m 0755 "$$TDIR/release/charon-driver" "$$BDIR/bin/charon-driver"; \
	M="$$("$$BDIR/bin/charon" version 2>/dev/null | head -n 1 | tr -d '\r' || true)"; \
	[ "$$M" = "$$PIN" ] || fail "pin identity mismatch (fail-closed, never a skip): pinned='$$PIN' measured='$${M:-<none>}'"; \
	echo "[charon] pinned identity ok: $$M"

verify-rust-lane-live: provision-charon-pinned ## Rust lane runs real pinned-Charon extraction; success is the lane's expected fail-closed exit 1
	@set -eu; \
	CHARON="$${AXIOM_CHARON_BIN:-$(abspath $(CHARON_BIN))}"; \
	BASE="$${TMPDIR:-/tmp}/ax-rust-lane-live"; \
	STATE="$$BASE/state"; VAULT="$$BASE/vault"; LEDGER="$$BASE/ledger.git"; \
	OUT="$$BASE/stdout.txt"; ERR="$$BASE/stderr.txt"; \
	fail() { echo "[smoke][FAIL] $$*" >&2; exit 1; }; \
	dirt() { git status --porcelain | grep -v -F '$(RUST_LANE_BUILD_STAMP)' || true; }; \
	[ -x ./bin/ax ] || fail "no ./bin/ax — run 'make build' first (absence is a failure, never a skip)"; \
	[ -f data/verification_scope.lock ] || fail "missing data/verification_scope.lock (run from the repo root)"; \
	case $$CHARON in \
	  */*) [ -f "$$CHARON" ] || fail "pinned charon not found at '$$CHARON' (absent != skip)" ;; \
	  *) command -v "$$CHARON" >/dev/null 2>&1 || fail "pinned charon '$$CHARON' not on PATH (absent != skip)" ;; \
	esac; \
	MEASURED="$$("$$CHARON" version 2>/dev/null | head -n 1 | tr -d '\r' || true)"; \
	[ "$$MEASURED" = '$(CHARON_PIN_IDENTITY)' ] || \
	  fail "charon identity mismatch (fail-closed): pinned='$(CHARON_PIN_IDENTITY)' measured='$${MEASURED:-<none>}'"; \
	command -v lake >/dev/null 2>&1 || \
	  fail "'lake' is not on PATH — the lane's reference extractor shells out to it"; \
	[ -f '$(RUST_LANE_LEAN_OLEAN)' ] || \
	  fail "Lean oleans absent at $(RUST_LANE_LEAN_OLEAN) — run: (cd proofs && lake build ircheck). Without them the lane demotes every symbol to NOT_VERIFIABLE and the guardAttempted funnel silently collapses to 0 (leanOleanMissing)"; \
	rm -rf "$$BASE"; mkdir -p "$$STATE/data" "$$VAULT"; \
	cp data/verification_scope.lock "$$STATE/data/verification_scope.lock"; \
	PRE="$$(dirt)"; \
	if [ -n "$$PRE" ]; then \
	  echo "[smoke] pre-existing worktree dirt (not this run's footprint, retained for the pre==post comparison): $$(printf '%s' "$$PRE" | tr '\n' ';')"; \
	fi; \
	echo "[smoke] env -u GITHUB_TOKEN -u GH_TOKEN AXIOM_STATE_DIR=$$STATE AXIOM_CHARON_BIN=$$CHARON AXIOM_LEDGER_LOCAL_GIT_DIR=$$LEDGER ./bin/ax prove --project $(RUST_LANE_PROJECT)"; \
	if env -u GITHUB_TOKEN -u GH_TOKEN \
	     AXIOM_STATE_DIR="$$STATE" AXIOM_PROVE_VAULT_DIR="$$VAULT" \
	     AXIOM_CHARON_BIN="$$CHARON" AXIOM_LEDGER_LOCAL_GIT_DIR="$$LEDGER" \
	     ./bin/ax prove --project $(RUST_LANE_PROJECT) >"$$OUT" 2>"$$ERR"; then \
	  LANE_RC=0; \
	else \
	  LANE_RC=$$?; \
	fi; \
	sed -n 's/^\(\[AXIOM\]\[rust-lane\].*\)$$/[smoke] lane| \1/p' "$$ERR"; \
	[ "$$LANE_RC" -eq $(RUST_LANE_EXPECT_EXIT) ] || \
	  fail "lane exit $$LANE_RC != $(RUST_LANE_EXPECT_EXIT) under axiom.rust-lane.exit.v1 (unknown-only stays unresolved; 0 would be a hidden success)"; \
	[ -s "$$OUT" ] && fail "plain 'ax prove' printed $$(wc -c <"$$OUT") bytes to stdout"; \
	grep -Fq "[AXIOM][rust-lane] charon pinned='$(CHARON_PIN_IDENTITY)' measured='$(CHARON_PIN_IDENTITY)' ok=true" "$$ERR" \
	  || fail "missing the pinned-charon identity line (extraction did not run against the pin)"; \
	grep -Fq "[AXIOM][rust-lane] $(RUST_LANE_COVERAGE)" "$$ERR" \
	  || fail "coverage funnel mismatch — expected '$(RUST_LANE_COVERAGE)'"; \
	grep -Fq "[AXIOM][rust-lane] $(RUST_LANE_DONE)" "$$ERR" \
	  || fail "lane done-line mismatch — expected '$(RUST_LANE_DONE)'"; \
	grep -Fq "[AXIOM][rust-lane] ledger transport armed (local-git" "$$ERR" \
	  || fail "the process-local ledger transport was not armed"; \
	[ -f "$$STATE/logs/ax_prove_trajectory.jsonl" ] || \
	  fail "no trajectory SSOT at $$STATE/logs/ax_prove_trajectory.jsonl"; \
	CERTS=0; \
	for f in "$$VAULT"/*.json; do if [ -e "$$f" ]; then CERTS=$$((CERTS + 1)); fi; done; \
	[ "$$CERTS" -eq 0 ] || fail "$$CERTS certificate(s) minted for an unknown-only lane"; \
	POST="$$(dirt)"; \
	[ "$$POST" = "$$PRE" ] || \
	  fail "the run added worktree drift (zero-footprint violation): before='$$PRE' after='$$POST'"; \
	echo "[smoke][PASS] exit=$$LANE_RC coverage='$(RUST_LANE_COVERAGE)' certs=0 drift=none"

# Offline acceptance for the section-1b bundle's OWN `ax`: it must execute the
# Rust lane and mint an axiom.certificate.v3 certificate with NO GitHub token,
# using the local-git evidence ledger transport. Dev/acceptance only (not CI).

.PHONY: bundle-rust-smoke
bundle-rust-smoke: ## Offline section-1b bundle smoke: own `ax` runs the Rust lane + mints a v3 cert over the local-git ledger (needs pinned charon + lake + built oleans like verify-rust-lane-live; no GH token)
	@set -eu; \
	CHARON="$${AXIOM_CHARON_BIN:-$(abspath $(CHARON_BIN))}"; \
	ROOT="$$(pwd)"; \
	BASE="$${TMPDIR:-/tmp}/ax-bundle-rust-smoke"; \
	SUBJ="$$BASE/subject"; \
	STATE="$$BASE/state"; VAULT="$$BASE/vault"; LEDGER="$$BASE/ledger.git"; \
	OUT="$$BASE/stdout.txt"; ERR="$$BASE/stderr.txt"; \
	fail() { echo "[bundle-smoke][FAIL] $$*" >&2; exit 1; }; \
	[ -x ./bin/ax ] || fail "no ./bin/ax - run 'make build' first (absence is a failure, never a skip)"; \
	[ -f data/verification_scope.lock ] || fail "missing data/verification_scope.lock (run from the repo root)"; \
	command -v jq >/dev/null 2>&1 || fail "'jq' is not on PATH (the subject-scoped state lock requires it)"; \
	case $$CHARON in \
	  */*) [ -f "$$CHARON" ] || fail "pinned charon not found at '$$CHARON' (absent != skip)" ;; \
	  *) command -v "$$CHARON" >/dev/null 2>&1 || fail "pinned charon '$$CHARON' not on PATH (absent != skip)" ;; \
	esac; \
	MEASURED="$$("$$CHARON" version 2>/dev/null | head -n 1 | tr -d '\r' || true)"; \
	[ "$$MEASURED" = '$(CHARON_PIN_IDENTITY)' ] || \
	  fail "charon identity mismatch (fail-closed): pinned='$(CHARON_PIN_IDENTITY)' measured='$${MEASURED:-<none>}'"; \
	command -v lake >/dev/null 2>&1 || fail "'lake' is not on PATH - the lane's reference extractor shells out to it"; \
	[ -f '$(RUST_LANE_LEAN_OLEAN)' ] || \
	  fail "Lean oleans absent at $(RUST_LANE_LEAN_OLEAN) - run: (cd proofs && lake build ircheck)"; \
	rm -rf "$$BASE"; mkdir -p "$$SUBJ/src" "$$STATE/data" "$$VAULT"; \
	cp tests/fixtures/rust/axiom_rust_probe/Cargo.toml "$$SUBJ/Cargo.toml"; \
	cp tests/fixtures/rust/axiom_rust_probe/Cargo.lock "$$SUBJ/Cargo.lock"; \
	cp tests/fixtures/rust/axiom_rust_probe/src/lib.rs "$$SUBJ/src/lib.rs"; \
	cp tests/fixtures/rust/axiom_rust_probe/axiom.specs.json "$$SUBJ/axiom.specs.json"; \
	git -C "$$SUBJ" init -q; \
	git -C "$$SUBJ" -c user.name=axiom -c user.email=axiom@local -c commit.gpgsign=false add -A; \
	git -C "$$SUBJ" -c user.name=axiom -c user.email=axiom@local -c commit.gpgsign=false commit -q -m "axiom rust smoke subject"; \
	HEAD="$$(git -C "$$SUBJ" rev-parse HEAD)"; \
	jq --arg head "$$HEAD" '.rust_targets = ([ .rust_targets[] | select(.symbol | startswith("axiom_rust_probe::")) | .module = "src/lib.rs" | .specRef = ("axiom.specs.json#" + .symbol) | .commit = $$head ]) | .vksRust = (.rust_targets | length)' data/verification_scope.lock > "$$STATE/data/verification_scope.lock"; \
	[ "$$(jq -r '.vksRust' "$$STATE/data/verification_scope.lock")" -eq 2 ] || fail "subject-scoped lock did not select the 2 axiom_rust_probe targets (fixture drift)"; \
	echo "[bundle-smoke] env -u GITHUB_TOKEN -u GH_TOKEN AXIOM_ROOT=$$ROOT AXIOM_STATE_DIR=$$STATE AXIOM_PROVE_VAULT_DIR=$$VAULT AXIOM_CHARON_BIN=$$CHARON AXIOM_LEDGER_LOCAL_GIT_DIR=$$LEDGER ./bin/ax prove --project $$SUBJ --target axiom_rust_probe::add_u8"; \
	if env -u GITHUB_TOKEN -u GH_TOKEN \
	     AXIOM_ROOT="$$ROOT" AXIOM_STATE_DIR="$$STATE" AXIOM_PROVE_VAULT_DIR="$$VAULT" \
	     AXIOM_CHARON_BIN="$$CHARON" AXIOM_LEDGER_LOCAL_GIT_DIR="$$LEDGER" \
	     ./bin/ax prove --project "$$SUBJ" --target axiom_rust_probe::add_u8 >"$$OUT" 2>"$$ERR"; then \
	  LANE_RC=0; \
	else \
	  LANE_RC=$$?; \
	fi; \
	sed -n 's/^\(\[AXIOM\]\[rust-lane\].*\)$$/[bundle-smoke] lane| \1/p' "$$ERR"; \
	[ "$$LANE_RC" -eq 0 ] || fail "prove exit $$LANE_RC != 0 (see $$ERR)"; \
	[ -s "$$OUT" ] && fail "prove printed $$(wc -c <"$$OUT") bytes to stdout"; \
	grep -Fq 'ledger transport armed (local-git' "$$ERR" || fail "local-git ledger transport was not armed (tokenless transport never came up)"; \
	grep -Fq 'verified: axiom_rust_probe::add_u8' "$$ERR" || fail "missing 'verified: axiom_rust_probe::add_u8' (no certificate was minted)"; \
	CERT=""; CERT_COUNT=0; \
	for f in "$$VAULT"/*.json; do \
	  [ -e "$$f" ] || continue; \
	  [ "$$(basename "$$f")" = "manifest.json" ] && continue; \
	  SV="$$(jq -r '.schemaVersion // empty' "$$f")"; \
	  [ "$$SV" = "axiom.certificate.v3" ] || fail "cert $$f schemaVersion='$$SV' != axiom.certificate.v3"; \
	  CERT="$$f"; CERT_COUNT=$$((CERT_COUNT + 1)); \
	done; \
	[ "$$CERT_COUNT" -eq 1 ] || fail "expected exactly one axiom.certificate.v3 cert, found $$CERT_COUNT"; \
	git --git-dir="$$LEDGER" for-each-ref > "$$BASE/ledger-refs.txt"; \
	grep -Fq 'refs/heads/axiom/evidence-cas' "$$BASE/ledger-refs.txt" || fail "ledger ref refs/heads/axiom/evidence-cas absent from the local-git ledger"; \
	echo "[bundle-smoke][PASS] cert=$$CERT ledger=refs/heads/axiom/evidence-cas transport=local-git tokenless"

# G7-full is the release proof producer. Report verdict and gate verdict must
# both pass; summary counts must agree, but do not decide the verdict. Replay
# the certificate selected from the vault manifest. Publish the completion
# receipt only after the negative controls and same-executable checks pass.
# The two prerequisites are independent: verify-proof-boundary writes only its
# own nimcache under build/, and verify-rust-lane-live keeps all state in TMPDIR
# and touches no tracked path. CI calls this target without -j, so the pair gets
# its own two slots here; the sub-make's exit status gates the target.
# G7-full also seals the launch evidence manifest (P1-P6) once the G7 receipt
# exists: the manifest binds the receipt, run manifest, certificate and binary
# digests, so a release consumer never has to trust a mutable artifact path.
.PHONY: verify-e2e-prereq-pair verify-e2e-reset-evidence verify-contract-release-e2e-full
verify-e2e-reset-evidence:
	@rm -f -- logs/verify_contract_e2e_complete.sha256 logs/evidence_manifest.json logs/evidence_manifest.sha256 logs/evidence_reproduction.json
	@rm -f -- logs/run-manifest.json logs/run-manifest.sha256 \
	  logs/verify_contract_e2e_{binary.sha256,cert.sha256,report.json,report_exit.txt,cert_path.txt,kernel.out,failure_observation.json}

verify-e2e-prereq-pair: verify-e2e-reset-evidence
	@$(MAKE) --no-print-directory -j2 verify-proof-boundary verify-rust-lane-live

verify-contract-release-e2e-full: verify-e2e-prereq-pair ## G7-full — CI release E2E (canonical product-outcome assertion, plan v7)
	@set -euo pipefail; \
	[ -z "$${AXIOM_STATE_DIR:-}$${AXIOM_PROVE_VAULT_DIR:-}" ] || \
	  { echo "FAIL: G7-full requires the checkout's canonical state and vault paths"; exit 1; }; \
	HASH_A="$$(sha256sum bin/ax | cut -d' ' -f1)"; \
	bin/ax --check-provenance; \
	bin/ax --version >/dev/null; \
	rm -f -- logs/ax_proof_state.json; \
	AXIOM_CI=1 bin/ax prove --target normalizeMaxWorkers --fresh; \
	set +e; REPORT="$$(bin/ax report --json)"; REPORT_EXIT=$$?; set -e; \
	[ -n "$$REPORT" ] || { echo "FAIL: report stdout empty"; exit 1; }; \
	mkdir -p logs; printf '%s' "$$REPORT" > logs/verify_contract_e2e_report.json; \
	printf '%s\n' "$$REPORT_EXIT" > logs/verify_contract_e2e_report_exit.txt; \
	[ "$$REPORT_EXIT" -eq 0 ] || \
	  { echo "FAIL: report exit $$REPORT_EXIT (expected 0)"; exit 1; }; \
	MODULE="src/core/orchestrator/orchestrator_api.nim"; FN="normalizeMaxWorkers"; \
	VAULT=data/trusted/certificates; \
	IRS="$$(jq -r --arg m "$$MODULE" --arg f "$$FN" \
	    '.entries[]|select(.modulePath==$$m and .functionName==$$f)|(.vaultKey // empty), (.irHash // empty)' \
	    "$$VAULT/manifest.json")"; \
	CERT=""; for h in $$IRS; do \
	  [[ "$$h" =~ ^[0-9a-f]{64}$$ ]] || { echo "FAIL: malformed certificate hash in vault manifest"; exit 1; }; \
	  DERIVED="$$(printf '%s' "$$h$$MODULE$$FN" | sha256sum | cut -d' ' -f1)"; \
	  for k in "$$h" "$$DERIVED"; do \
	    [[ "$$k" =~ ^[0-9a-f]{64}$$ ]] || { echo "FAIL: malformed certificate hash in vault manifest"; exit 1; }; \
	    bin/ax cert verify "$$VAULT/$$k.json" >/dev/null 2>&1 && CERT="$$VAULT/$$k.json"; \
	  done; \
	done; \
	[ -n "$$CERT" ] || { echo "FAIL: no current certificate for $$MODULE::$$FN"; exit 1; }; \
	sha256sum "$$CERT" | cut -d' ' -f1 > logs/verify_contract_e2e_cert.sha256; \
	KERNEL_OUT="$$(bin/ax cert verify --kernel "$$CERT" 2>&1)" || \
	  { echo "FAIL: cert verify --kernel rejected $$CERT"; echo "$$KERNEL_OUT"; exit 1; }; \
	echo "$$KERNEL_OUT"; \
	printf '%s\n' "$$KERNEL_OUT" > logs/verify_contract_e2e_kernel.out; \
	printf '%s\n' "$$CERT" > logs/verify_contract_e2e_cert_path.txt; \
	printf '%s\n' "$$HASH_A" > logs/verify_contract_e2e_binary.sha256
	@set -eu; \
	FAIL_STATE=build/tmp/r5_failure; \
	rm -rf "$$FAIL_STATE"; \
	mkdir -p "$$FAIL_STATE/data" "$$FAIL_STATE/logs"; \
	cp data/verification_scope.lock data/baseline.json "$$FAIL_STATE/data/"; \
	set +e; \
	AXIOM_STATE_DIR="$$FAIL_STATE" bin/ax prove --fresh > "$$FAIL_STATE/prove.out" 2>&1; \
	FAIL_PROVE=$$?; \
	AXIOM_STATE_DIR="$$FAIL_STATE" bin/ax report --json > "$$FAIL_STATE/report.json"; \
	FAIL_REPORT=$$?; \
	set -e; \
	[ "$$FAIL_PROVE" -eq 1 ] || { echo "FAIL: negative-control prove exit $$FAIL_PROVE != 1 (verification-failure exit not actuated)"; exit 1; }; \
	[ "$$FAIL_REPORT" -eq 1 ] || { echo "FAIL: negative-control report exit $$FAIL_REPORT != 1 (verification-failure exit not actuated)"; exit 1; }; \
	FAIL_STATE_FILE="$$FAIL_STATE/logs/ax_proof_state.json"; \
	[ -f "$$FAIL_STATE_FILE" ] || { echo "FAIL: negative-control state SSOT missing: $$FAIL_STATE_FILE"; exit 1; }; \
	FAIL_VERDICT="$$(jq -r '.runOutcome.verdict // "MISSING"' "$$FAIL_STATE_FILE")"; \
	FAIL_GATE="$$(jq -r '.runOutcome.gateVerdict // "MISSING"' "$$FAIL_STATE_FILE")"; \
	[ "$$FAIL_VERDICT" != "PASS" ] || { echo "FAIL: negative control produced a PASS verdict — the verification-failure path did not actuate"; exit 1; }; \
	FAIL_VERIFIED="$$(jq -r '.summary.verified // 0' "$$FAIL_STATE_FILE")"; \
	FAIL_FAILED="$$(jq -r '.summary.failedCount // 0' "$$FAIL_STATE_FILE")"; \
	FAIL_STATE_SHA="$$(sha256sum "$$FAIL_STATE_FILE" | cut -d' ' -f1)"; \
	mkdir -p logs; \
	jq -n -S \
	  --arg schemaVersion "axiom.verify-contract-failure-observation.v1" \
	  --arg makeTarget "verify-contract-release-e2e-full" \
	  --arg target "normalizeMaxWorkers" \
	  --arg scope "full" \
	  --arg observedVerdict "$$FAIL_VERDICT" \
	  --arg gateVerdict "$$FAIL_GATE" \
	  --arg stateFile "$$FAIL_STATE_FILE" \
	  --arg stateSha256 "$$FAIL_STATE_SHA" \
	  --argjson proveExit "$$FAIL_PROVE" \
	  --argjson reportExit "$$FAIL_REPORT" \
	  --argjson verified "$$FAIL_VERIFIED" \
	  --argjson failedCount "$$FAIL_FAILED" \
	  --argjson fresh true \
	  '{schemaVersion: $$schemaVersion, makeTarget: $$makeTarget, target: $$target, scope: $$scope, fresh: $$fresh, observedVerdict: $$observedVerdict, gateVerdict: $$gateVerdict, proveExit: $$proveExit, reportExit: $$reportExit, verified: $$verified, failedCount: $$failedCount, stateFile: $$stateFile, stateSha256: $$stateSha256}' \
	  > logs/verify_contract_e2e_failure_observation.json; \
	jq -e '.proveExit == 1 and .reportExit == 1 and .observedVerdict != "PASS"' \
	  logs/verify_contract_e2e_failure_observation.json >/dev/null || \
	  { echo "FAIL: emitted failure observation contradicts the measured exits/verdict"; exit 1; }; \
	echo "INFO: R5 negative control actuated (verdict=$$FAIL_VERDICT gate=$$FAIL_GATE proveExit=$$FAIL_PROVE reportExit=$$FAIL_REPORT) -> logs/verify_contract_e2e_failure_observation.json"
	@$(MAKE) --no-print-directory test-panics-exit-contract
	@$(MAKE) --no-print-directory build/verify_g7_evidence
	@build/verify_g7_evidence seal
	@echo "✅ verify-contract-release-e2e-full PASSED"

# ── R5 exit-state contract probe: --panics:on/off abort matrix (issue #346) ───
# docs/spec/productization_contract.md ("Panic abort under `--panics:on`")
# declares what the panic path may observe. This target re-measures it instead
# of restating it: the probe compiles the same program twice
# (--panics:on / --panics:off), runs both, and fails when the abort acquires a
# designed state's exit code other than the documented numeric collision with 1
# (that would be a panic->exit shim), when it becomes recoverable, or when the
# contract's fixed 0..4 table is renumbered.
# Config isolation: the probe source is generated outside the project, so the
# repo's config.nims (and its prebuild hooks) is not part of the measurement —
# the --panics switch is the only variable. The nimcache stays outside
# build/nimcache/ for the DEBT#481 reason (config.nims clears that tree on an
# envHash miss).
test-panics-exit-contract: ## R5 — measure the --panics:on/off abort matrix against the contract
	@mkdir -p build
	@$(NIM) c -r --hints:off --skipParentCfg --skipProjCfg --skipUserCfg --noNimblePath \
	  --nimcache:$(VERIFY_CONTRACT_NIMCACHE_ROOT)/panics-exit-contract \
	  -o:build/panics-exit-contract tests/cli/test_panics_exit_contract.nim

bin/readiness_start_gate: src/gate/runners/readiness_start_gate.nim
	AXIOM_CI=1 AXIOM_CI_PRESERVE_CACHE=1 $(NIM) c --hints:off -d:release -o:$@ $<

check-readiness-start: bin/readiness_start_gate ## productization START gate: E2E vertical slice + readiness evaluator
	AXIOM_CI=1 AXIOM_CI_PRESERVE_CACHE=1 ./bin/readiness_start_gate

# DEBT#537 slice: CI evidence collector — mints R1–R8 evidence envelopes from
# the operational-slice E2E artifacts (logs/) by machine measurement only; the
# readiness verdict itself belongs to bin/readiness_start_gate + the evaluator.
# wp5 compile pattern (hermetic, --path:src); dedicated nimcache so parallel
# compiles in the same checkout never share cache state.
bin/readiness_collect_ci: tools/ci/readiness_collect_ci.nim
	AXIOM_HERMETIC_BUILDING=1 $(NIM) c --path:src -d:release --hints:off --nimcache:build/nimcache/c2_collector -o:$@ $<

# The collector's R8 §10.6 cargo sequence must not run in the tracked fixture
# tests/fixtures/rust/axiom_rust_probe: cargo writes target/ build output that
# .gitignore does not cover, which pollutes the working tree on local runs.
# Run it in a throwaway mktemp copy instead — the local twin of the temp-copy
# step in .github/workflows/axiom-operational-slice.yml (plain mktemp here, no
# RUNNER_TEMP fallback, so the EXIT trap only ever removes a directory this
# recipe created). Backslash continuations keep the sequence in ONE shell:
# PROBE_ROOT/PROBE_DIR and the trap share scope, and the collector's exit code
# stays the recipe's exit code.
readiness-collect: bin/readiness_collect_ci ## Collect R1–R8 readiness evidence from E2E logs (measurements only; exit 0 = 8 envelopes written)
	set -euo pipefail; \
	PROBE_ROOT="$$(mktemp -d)"; \
	PROBE_DIR="$$PROBE_ROOT/axiom_rust_probe"; \
	trap 'rm -rf "$$PROBE_ROOT"' EXIT; \
	cp -r tests/fixtures/rust/axiom_rust_probe "$$PROBE_DIR"; \
	rm -rf "$$PROBE_DIR/target"; \
	./bin/readiness_collect_ci --repo-root . --artifacts logs --out data/readiness/evidence --rust-probe-dir "$$PROBE_DIR"

# debug 진단 경로: nim c --hints:off -d:allowMissingZ3 -o:bin/ax src/cli/main.nim
build: $(METADATA) ## 전체 CLI 빌드 (release)
	@echo "=== [3/4] Full Build ==="
	$(NIM) c -d:release --hints:off -o:bin/ax src/cli/main.nim
	@echo "✅ Build successful"
	@echo ""

evidence-verify: ## Evidence Bundle v2 exporter/verifier (standalone — NOT part of the Tier C ax closure)
	@echo "=== Evidence Bundle v2 standalone verifier ==="
	$(NIM) c --hints:off -d:allowMissingZ3 -o:bin/evidence-verify src/cli/evidence_verify.nim
	@echo "✅ evidence-verify built"
	@echo ""

GATE_RUNNERS := bin/validate-runners

bin/validate-runners: src/gate/runners/validate_runners.nim
	$(NIM) c --hints:off -o:$@ $<

gate-runners: $(GATE_RUNNERS) ## Gate runner binaries 빌드
	@echo "✅ Gate runners built"

# ── gate-binaries — AGENTS.md §2.7 문서 명령 실현 ────────────────────────────
# pre-push liveness pair 6종의 단일 출처는 .githooks/pre-push의 pair 목록
# (line 72)이다. pre-push는 src -nt bin → FAIL (mtime precondition)로
# 판정하므로, make 의존성 시맨틱(prereq가 bin보다 최신이면 재빌드)과 1:1로
# 정합한다 — 이 타깃이 성공하면 push-admissibility의 liveness precondition이
# 결정적으로 통과한다.
GATE_LIVENESS_BINS := bin/quality_ratchet_gate bin/check_nim_theater bin/doc_path_validator \
                      bin/proof_unit_consistency_gate bin/proof_reconcile_gate bin/epoch_transaction_gate

# bin/layer_enforcement_gate — pre-push Part 3는 부재/스테일(src -nt bin) 시 재빌드한다.
# make 의존성 시맨틱(prereq가 bin보다 최신이면 재빌드)으로 동일 갱신을 보장해야
# gate-binaries가 진짜 폐쇄가 된다.
# bin/effect_contract_projection — push-admissibility check-debt → bin/debt_engine
# --validate Part D가 이 바이너리를 subprocess로 평가한다(evalEffectViolations).
bin/effect_contract_projection: src/verification/projections/effect_contract_projection.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

gate-binaries: $(GATE_LIVENESS_BINS) gate-runners bin/layer_enforcement_gate bin/effect_contract_projection ## worktree 전환 후 gate 바이너리 갱신 (pre-push liveness 6종 + gate-runners + layer gate + effect evaluator)
	@echo "✅ gate-binaries: pre-push liveness 6종 + gate runners + layer_enforcement_gate + effect_contract_projection up to date"

test:
	@echo "[AXIOM GATE] Running E2E Verification Suite..."
	@nim c -r tests/test_contract_pipeline.nim

bench-cost-probe:
	@nim c -r --hints:off tools/benchmark_cost_probe.nim

# ── L1 Developer Fast Verify (DX: persistent cache, no release/LTO) ───────────
# P1 DX profile — "내가 방금 수정한 것이 깨졌는가?"
#   * AXIOM_HERMETIC_BUILDING=1: skips the per-compile hermetic pre-build tax
#     (config.nims hermeticPreBuild: env hash + bin/sync_topology + decision
#     checker on every non-hermetic compile). The tree is already provisioned
#     for a local loop, so that tax buys nothing here.
#   * no nimble build/install, no release, no LTO
#   * 모든 cheap deterministic unit tests (병렬) + fast static gates
#   * 자동 affected-test selection은 금지(불확정); test-fast <explicit> 으로만 수동 선택
#   * L2 전체(Lean vacuity/decision-graph/cert-integrity 등 무거운 gate)는
#     local-verify-static-full 로 분리 — test-fast는 L1 속도에 집중
# INVARIANT: same source + same environment → same verdict (결정론성 유지).
#
# Cache retention (2026-11-29, measured): this target used to `rm -rf` the
# per-unit nimcache before every run, which destroyed the compiler's own
# unchanged-module reuse. A/B on a fixed tree, 80 units, 16 cores:
# wipe=283.6s, warm reuse=103.3s and 100.3s (−63.6%, −180s). Determinism is
# unaffected — Nim keys recompilation on parsed AST + generated `.nim.c`
# (config.nims:460), so no stale artifact can survive a source change. Do NOT
# reintroduce a wipe here; use `make clean-test-cache` when a cold run is
# genuinely required.
#
# Output placement (2026-11-29, measured): the test binary used to be written to
# /tmp/opencode/ax-ut<N>. `resolveRepoRoot` derives its expectation from
# `currentSourcePath()`, and a binary living outside the repo tree resolves the
# walk differently — tests/unit/test_nimtry_repo_root.nim "moving the CWD does
# not move the root" FAILED for that reason alone, not because of the code under
# test. Same source, binary in build/test-fast-out → PASS. Outputs stay under
# build/ (gitignored) so the tree placement can never change a verdict.
#
# Worktree isolation (2026-12-01, DEBT#552 residual): the batch lane's nimcache,
# rc, and log files used to live under the machine-global /tmp/opencode. Two
# concurrent test-fast runs in different worktrees then shared one cache root and
# clobbered each other's rc/log files, so a verdict could describe another
# session's run (false red). All lane state now lives under this worktree's
# gitignored build/ tree; /tmp cleanup remains only for stale pre-cutover dirs.
test-fast: ## L1: 빠른 증분 developer verify (캐시 보존, no LTO, 병렬 유닛, fast gates)
	@echo "=== [L1] test-fast: incremental developer verification (no release/LTO) ==="
	@if [ "$(KERNEL_UNIT_READY)" != "1" ]; then \
	  echo "⚠️  test-fast: SKIP $(TESTS_KERNEL_UNIT)"; \
	  echo "   reason: $(KERNEL_UNIT_DEP) missing (fresh checkout)"; \
	  echo "   provision: (cd proofs && lake build ircheck)"; \
	  echo "   then run: make test-fast-kernel"; \
	fi
	@$(MAKE) $(GATES_FAST) || exit 1
	@CACHE=build/nimcache/test-fast; OUT=build/test-fast-out; \
	mkdir -p "$$CACHE" "$$OUT"; \
	JOBS=$$(nproc 2>/dev/null); case "$$JOBS" in ''|*[!0-9]*|0) JOBS=1;; esac; \
	rm -f "$$OUT"/ax-ut*.rc "$$OUT"/ax-ut*.log "$$OUT"/ax-ut*.ms "$$OUT"/units.txt "$$OUT"/timings.txt; \
	printf '%s\n' $(TESTS_FAST_UNIT) > "$$OUT"/units.txt; \
	i=0; running=0; \
	for t in $(TESTS_FAST_UNIT); do \
	  if [ "$$running" -ge "$$JOBS" ]; then wait -n || true; running=$$((running-1)); fi; \
	  i=$$((i+1)); \
	  ( s=$$(date +%s%N 2>/dev/null || echo 0); \
	    case "$$s" in ''|*[!0-9]*) s=0;; esac; \
	    AXIOM_CI_PRESERVE_CACHE=1 AXIOM_HERMETIC_BUILDING=1 $(NIM) c -r --hints:off --nimcache:"$$CACHE"/$$i -o:"$$OUT"/ax-ut$$i "$$t" \
	      > "$$OUT"/ax-ut$$i.log 2>&1; rc=$$?; \
	    e=$$(date +%s%N 2>/dev/null || echo 0); \
	    case "$$e" in ''|*[!0-9]*) e=0;; esac; \
	    echo $$rc > "$$OUT"/ax-ut$$i.rc; \
	    echo $$(( (e - s) / 1000000 )) > "$$OUT"/ax-ut$$i.ms ) & \
	  running=$$((running+1)); \
	done; \
	wait; \
	FAIL=0; \
	N=$$(echo "$(TESTS_FAST_UNIT)" | wc -w); \
	for i in $$(seq 1 $$N); do \
	  rc=$$(cat "$$OUT"/ax-ut$$i.rc 2>/dev/null); \
	  case "$$rc" in ''|*[!0-9]*) echo "[FAIL] unit $$i (missing/invalid rc)"; FAIL=$$((FAIL+1)); continue;; esac; \
	  if [ "$$rc" -ne 0 ]; then echo "[FAIL] unit $$i (exit $$rc)"; tail -8 "$$OUT"/ax-ut$$i.log 2>/dev/null; FAIL=$$((FAIL+1)); fi; \
	done; \
	for i in $$(seq 1 $$N); do \
	  ms=$$(cat "$$OUT"/ax-ut$$i.ms 2>/dev/null); \
	  case "$$ms" in ''|*[!0-9]*) ms=0;; esac; \
	  printf '%s\t%s\t%s\n' "$$ms" "$$i" "$$(sed -n "$${i}p" "$$OUT"/units.txt)" >> "$$OUT"/timings.txt; \
	done; \
	if [ "$$FAIL" -gt 0 ]; then echo "❌ test-fast: $$FAIL unit test(s) failed"; exit 1; fi; \
	echo "✅ test-fast PASSED — $$i cheap deterministic unit tests green (incremental, no LTO)"; \
	echo "  slowest 10 units (ms  unit):"; \
	sort -k1,1nr "$$OUT"/timings.txt | head -10 | while IFS=$$'\t' read -r ms idx path; do echo "  $$ms  $$path"; done

test-fast-kernel: ## L1-kernel: real Lean kernel unit (requires proofs/.lake/build/bin/ircheck)
	@if [ ! -x "$(KERNEL_UNIT_DEP)" ]; then \
	  echo "❌ test-fast-kernel: $(KERNEL_UNIT_DEP) missing"; \
	  echo "   provision: (cd proofs && lake build ircheck)"; \
	  exit 1; \
	fi
	@$(MAKE) test-fast-one T=$(TESTS_KERNEL_UNIT)

check-docs-text: ## docs diff preflight: full synthetic hex + nlid low-prose risk
	@python3 tools/ci/docs_text_preflight.py $(if $(BASE),--base $(BASE),)

# ── 명시적 단일 테스트 타겟 (자동 affected-test selection 대신 수동 선택) ──────
# 출력 슬롯: 비-CI 호출은 호출별 private mktemp 디렉토리를 쓰고 EXIT trap으로
# 정리한다 — 동시 세션 간 출력 바이너리를 공유하지 않는다. TEST_FAST_ONE_OUT=...
# 은 소비자(워크플로/픽스처)용 명시 슬롯이며 정리 책임도 소비자에게 있다.
# GitHub Actions에서만 ci/test_fast_one_slot.mk의 frozen callee 슬롯을 쓴다
# (고정 핀이 --self-check로 직접 실행하는 계약).
# No C optimization flag here on purpose: --passC:-O2 was landed (318e9d1f) to
# cut the 119,585,096-byte ircheck sha256 from 40s to 12s in a debug build, but
# fb4012a0 (34 min later) moved multi-MB digests to platform sha256sum (0.09s),
# so the flag's only remaining effect is 2x C compile time (probe 18.4s -> 9.6s,
# self-check 8.2s -> 5.0s; run times unchanged).
# test-fast-one: non-CI unit tests reuse the provisioned tree (fast lane);
# gate/CI lanes keep the hermetic pre-build hook, and an absent build_env
# falls back to the hook so a fresh clone still bootstraps.
test-fast-one: ## test-fast <FILE|TARGET> — 단일 대상만 증분 검증 /usage: make test-fast-one T=testFilePath/name
	@if [ -z "$(T)" ]; then echo "usage: make test-fast-one T=tests/unit/axiom_ir_test.nim"; exit 1; fi
	@export AXIOM_CI_PRESERVE_CACHE=1; \
	set -eu; \
	if [ -n "$(TEST_FAST_ONE_OUT)" ]; then \
	  out="$(TEST_FAST_ONE_OUT)"; \
	elif [ "$(GITHUB_ACTIONS)" = "true" ]; then \
	  out="$(TEST_FAST_ONE_CI_SLOT)"; \
	else \
	  out="$$(mktemp -d "$${TMPDIR:-/tmp}/axiom-test-fast-one.XXXXXX")/ax-one"; \
	  slot="$$(dirname "$$out")"; \
	  trap 'rc=$$?; rm -rf "$$slot"; exit $$rc' EXIT; \
	  trap 'exit 130' HUP INT TERM; \
	fi; \
	mkdir -p "$$(dirname "$$out")"; \
	hermetic_skip=""; \
	if [ "$(GITHUB_ACTIONS)" != "true" ] && [ -f src/generated/build_env.nim ]; then \
	  case "$(T)" in tests/unit/*|*/tests/unit/*) hermetic_skip="AXIOM_HERMETIC_BUILDING=1";; esac; \
	fi; \
	if [ -n "$$hermetic_skip" ]; then \
	  env "$$hermetic_skip" AXIOM_CI_PRESERVE_CACHE=1 $(NIM) c -r --hints:off --nimcache:build/nimcache/test -o:"$$out" "$(T)"; \
	else \
	  AXIOM_CI_PRESERVE_CACHE=1 $(NIM) c -r --hints:off --nimcache:build/nimcache/test -o:"$$out" "$(T)"; \
	fi

test-all: ## 전체 테스트: 단위 + gateway 순차 실행
	@$(MAKE) test-unit
	@$(MAKE) test-gateway

clean: ## 빌드 산출물 삭제 (로컬 전용, CI에서는 사용 금지)
	rm -rf .nimcache/ build/
	cd bin/ && for f in *; do case "$$f" in generate-pbt-tests|nimtry|sync-branch) ;; *) rm -f "$$f";; esac; done
	rm -rf .axiom/staging/*
	rm -rf tools/logs/*
	find tests/gateway/ -maxdepth 1 -type f -executable -delete 2>/dev/null || true  # axiom:best-effort(cleanup — no stale binaries)
	@echo "✅ Clean complete (local only — CI uses CircleCI cache)"

# ── Explicit Cache Lifecycle (P4: cache deletion ≠ build behavior) ─────────────
# 빌드는 항상 캐시를 재사용하고, 삭제만 명시적으로 수행한다.
clean-cache: ## 모든 로컬 reusable cache 명시 제거 (hermetic + compiler + dep caches)
	rm -rf .axiom/cache/ build/nimcache/ $(VERIFY_CONTRACT_NIMCACHE_ROOT) .nimcache/ .cache/
	@echo "✅ All local caches cleared (hermetic .axiom/cache, build/nimcache, $(VERIFY_CONTRACT_NIMCACHE_ROOT), .nimcache, .cache)"

# verify-contract fan-out nimcache(VERIFY_CONTRACT_NIMCACHE_ROOT)는 build/nimcache/
# 밖의 독립 루트(DEBT#481)이므로 컴파일러 프로필로 분할되지 않는다 — 그 서브디렉터리
# 이름은 프로필이 아니라 fan-out 멤버(g2/g6g4/g7)를 가리킨다. 여기서 멤버→프로필 대응을
# 새로 주장하지 않고 루트 단위로 통째 제거한다(재생성 가능한 캐시). 멤버 이름을 하드코딩하면
# 새 멤버 추가 시 clean 공백이 그대로 재발하므로 파생된 루트 변수만 참조한다.
clean-test-cache: ## remove test/debug nimcache and the L1 unit cache (debug/test profile)
	rm -rf build/nimcache/test build/nimcache/debug build/nimcache/test-fast $(VERIFY_CONTRACT_NIMCACHE_ROOT) /tmp/opencode/ax-unittest-cache
	@echo "✅ test/debug nimcache cleared (incl. test-fast unit cache build/nimcache/test-fast)"

clean-release-cache: ## release/danger nimcache 만 제거 (release/LTO profile)
	rm -rf build/nimcache/release $(VERIFY_CONTRACT_NIMCACHE_ROOT)
	@echo "✅ release nimcache cleared"

test-unit:
	@nim c -r tests/ci/test_closure_watcher_libc6_pin.nim
	@nim c -r tests/unit/test_ruleset_bypass_window_record.nim
	@nim c -r tests/test_proof_injector.nim
	@nim c -r tests/test_ir_generator.nim
	@nim c -r tests/test_ast_hash_whitespace.nim
	@nim c -r tests/test_axiom_ir.nim
	@nim c -r tests/test_best_effort_pragma.nim
	@nim c -r tests/test_gate_macro.nim
	@nim c -r tests/test_state_ledger.nim
	@nim c -r tests/unit/feature_manifest_determinism_test.nim
	@nim c -r tests/ci/test_derive_checker_closure.nim
	@nim c -r tests/ci/test_merge_group_closure_ref.nim
	@nim c -r tests/ci/test_reanchor_pin.nim
	@nim c -r tests/ci/test_verify_b_artifact.nim
	@nim c -r tests/ci/test_b_cache_anchor.nim
	@nim c -r tests/ci/test_setup_toolchain_skip_a_restore.nim
	@nim c -r tests/ci/test_mint_prepare_trusted_supply.nim
	@nim c -r tests/ci/test_setup_toolchain_a_nimble_closure.nim
	@nim c -r tests/ci/test_gateway_shard_scope_audit.nim
	@nim c -r tests/ci/test_lean_verify_no_hash_skip.nim
	@nim c -r tests/ci/test_nimble_pkg_path_failclosed.nim
	@nim c -r tests/ci/test_admission_check_stages.nim
	@nim c -r tests/ci/test_go_critical_overlay_anchors.nim
	@nim c -r tests/ci/test_certificate_mint_d6_predicate.nim
	@nim c -r tests/ci/test_admission_venue_split.nim
	@nim c -r tests/ci/test_publication_shard_merge.nim
	@nim c -r tests/ci/test_merge_queue_rearm.nim
	@nim c -r tests/ci/test_s5_build_skip.nim
	@nim c -r tests/ci/test_sl02_consumer_binding.nim
	@nim c -r tests/ci/test_landing_observe_acceptance.nim
	@nim c -r tests/ci/test_l3_guard_fail_closed.nim
	@nim c -r tests/ci/test_vs0_admission_aggregate_fail_closed.nim
	@nim c -r tests/cli/test_merge_cli.nim
	@nim c -r tests/cli/test_ax_help.nim
	@nim c -r tests/cli/test_report_cli.nim
	@nim c -r tests/cli/test_ci_contract.nim
	@nim c -r tests/cli/test_ci_result_contract.nim
	@nim c -r tests/cli/test_runtime_contract.nim
	@nim c -r tests/integration/test_ci_contract_e2e.nim
	@nim c -r tests/cli/test_evidence_bundle_v2.nim
	@nim c -r tests/verification/test_strict_json_number_semantics.nim
	@nim c -r tests/cli/test_axiom_status.nim
	@nim c -r tests/cli/test_cert_cli.nim
	@nim c -r tests/cli/test_cert_capsule_verify_contract.nim
	@nim c -r tests/cli/test_cert_capsule_export_contract.nim
	@nim c -r tests/cli/test_config_cli.nim
	@nim c -r tests/cli/test_vkd_recover.nim
	@nim c -r tests/unit/test_judgment_set_derivation.nim

# ── oracle-evidence mode=none floor 회귀 픽스처 (Phase 2d, 계획 CE #13) ────
# 셀렉터 --oracle-evidence 계약(0이 정당한/정당하지 않은 경우) + 게이트
# 재검증 + evidence 실패 모드. 기존 타깃에는 편입하지 않는다 (추가 전용).
test-oracle-evidence:
	@nim c -r tests/ci/test_oracle_evidence_regression.nim

# ── Workflow parse-poison lint self-test (tools/ci/test_workflow_poison_lint.sh) ──
# validate_workflow_shell.sh 파스 독 룰(토큰 보유 run 스칼라 > 21,000자 → FAIL,
# docs/spec/gh_run_observation_quirks.md Q4)의 셀프테스트: 커밋된 5-피처 설계
# 판정 행렬(21,001 FAIL / 21,000 PASS / 20,999 PASS / 30,004 토큰무 PASS /
# 25,954 FAIL-회귀) + 원본 워크플로 false-positive sweep. fail-closed, zero-dep.
test-workflow-poison-lint: ## workflow parse-poison 룰 셀프테스트 (fixture 판정 행렬 + false-positive sweep, fail-closed)
	@if [ -f tools/ci/test_workflow_poison_lint.sh ]; then \
	  bash tools/ci/test_workflow_poison_lint.sh; \
	else \
	  echo "[test-workflow-poison-lint] SKIP (loud): tools/ci/test_workflow_poison_lint.sh absent from this OID — pre-introduction snapshot; the fixture contract applies from its introducing commit onward"; \
	fi

.PHONY: test-workflow-poison-lint

# ── Workflow lane-stderr guard self-test (tools/ci/test_workflow_lane_guard.sh) ──
# validate_workflow_shell.sh 레인-stderr 방출 룰(레인 패턴 보유 워크플로는 전사
# 공개(라이브 tee 또는 cat 재출력) + `if: always()` 레인 로그 업로드 마커 필수 —
# 미충족 → FAIL; prereg 2026-10-14 §8 개정 2026-10-15)의 셀프테스트: 커밋된
# 2-피처 판정 행렬(무방출 FAIL / 방출 PASS) + 실제 역사 blob 정합성 검사
# (리버트 4레인 blob 2c94c9914 FAIL / 레시피 2555ab966 PASS — git 객체 미해결 시
# fail-closed) + 원본 워크플로 false-positive sweep. fail-closed, zero-dep.
test-workflow-lane-guard: ## workflow lane-stderr 가드 셀프테스트 (fixture 행렬 + 역사 blob 정합성 + sweep, fail-closed)
	@if [ -f tools/ci/test_workflow_lane_guard.sh ]; then \
	  bash tools/ci/test_workflow_lane_guard.sh; \
	else \
	  echo "[test-workflow-lane-guard] SKIP (loud): tools/ci/test_workflow_lane_guard.sh absent from this OID — pre-introduction snapshot; the fixture contract applies from its introducing commit onward"; \
	fi

.PHONY: test-workflow-lane-guard

# ── Workflow jq data-contract self-test (tools/ci/test_workflow_jq_contracts.sh) ──
# 라이브 워크플로 YAML에서 jq 프로그램 텍스트를 추출(python3+PyYAML 앵커 단일-
# 매치, 0/다수 매치 → exit 2 fail-closed)하여 실측 캡처 fixture(2026-11-01
# gh api GET 응답 verbatim — tests/fixtures/workflow_jq_contracts/, 출처는
# capture_manifest.json)에 실행하고 기대 출력과 정확 일치를 단언한다.
# 고정 계약: Q16(ghec-canary jobs-API labels는 문자열 배열 — `[.labels[]? |
# (.name? // .)]` 평탄화 + index 게이트, docs/spec/ci_provider_failover_quirks.md
# Q16)·Q17(router ACC_NON_SKIP 배열 — `.[] |` 분배 관측 행 출력, 동문서 Q17).
# `bash -n` 셸 게이트가 전혀 검증하지 못한 클래스(jq가 소비하는 데이터 구조)의
# 회귀 — 2026-11-01 GHEC 복귀 incident(PR #1160/#1163)에서 발화. 네트워크 호출
# 없음(커밋된 정적 fixture). 음성 통제: 수리 전 프로그램이 fixture에서 jq
# exit 5임을 재검증 — fixture가 mock으로 오염되거나 수리가 되돌려지면 FAIL.
# fail-closed, zero-dep(jq/python3/PyYAML/bash — validate_workflow_shell.sh와
# 동일 의존 집합).
test-workflow-jq-contracts: ## workflow jq 데이터 계약 셀프테스트 (라이브 YAML 추출 × 실측 fixture, Q16/Q17 회귀 고정, fail-closed)
	@if [ -f tools/ci/test_workflow_jq_contracts.sh ]; then \
	  bash tools/ci/test_workflow_jq_contracts.sh; \
	else \
	  echo "[test-workflow-jq-contracts] SKIP (loud): tools/ci/test_workflow_jq_contracts.sh absent from this OID — pre-introduction snapshot; the jq data-contract applies from its introducing commit onward"; \
	fi

.PHONY: test-workflow-jq-contracts

test-vc-pipeline:
	@nim c -r tests/test_vc_complete.nim

check-vacuity:
	@echo "[GATE] Running Vacuity Check on test fixtures..."
	@nim c -r tools/ci/check_vacuity.nim --path:tests/fixtures/

test-prelude: ## prelude.lean integration tests (NimInt mapping, Int.natCast_nonneg)
	@echo "=== [prelude] Prelude Integration Tests ==="
	$(NIM) c $(NIM_TOOL_FLAGS) -o:bin/test_prelude tests/integration/test_prelude.nim
	bin/test_prelude
	@echo "✅ Prelude integration tests passed"
	@echo ""

audit: nimtry-baseline-check check-quality-gate ## 4-dimension quality audit + nimtry + stub check (local run)
	$(NIM) c -r src/core/audit/governance_engine.nim
	$(NIM) c --mm:orc -r tools/ci/verify_stubs.nim
	@if [ -f bin/nimtry ]; then bin/nimtry src/; else echo "❌ bin/nimtry not found — architecture check REQUIRED"; exit 1; fi

seed: ## PBT asset enrichment (로컬 실행)
	$(NIM) c -r tools/seed_registry.nim --layer=2+

nightly: audit seed ## Nightly 전체 실행 (로컬 — SSOT nightly_runner.nim)
	$(NIM) c --hints:off -r tools/nightly_runner.nim

hotspot-report: ## Generate burn-down priority report
	$(NIM) c -r tools/ci/hotspot_report.nim --since=30 --top=20 --format=markdown > docs/reports/hotspot_burn_down.md
	@echo "✅ Report generated: docs/reports/hotspot_burn_down.md"

hotspot-check: ## Verify changed files don't worsen top hotspots (gate-hook integrated)
	$(NIM) c --hints:off -r src/gate/runners/hotspot_enforcement_gate.nim

bin/hotspot_enforcement_gate: src/gate/runners/hotspot_enforcement_gate.nim ## Build hotspot enforcement gate binary
	$(NIM) c --hints:off -o:$@ $<

strict-build: ## Strict build with axiomStrict invariants enforced
	nim c --hints:off -d:axiomStrict -d:release -o:bin/ax src/cli/main.nim
	@echo "✅ Strict build successful"

check-architecture: ## Architecture constraint test with approved violation support
	@echo "=== Architecture Constraints (CI Test) ==="
	$(NIM) c -r tests/architecture_constraints.nim
	@echo ""

test-legacy: ## 레거시 스텁 테스트 실행 (수동, 컴파일 검증만)
	@COUNT=$$(ls tests/legacy/*.nim 2>/dev/null | wc -l); \
	if [ "$$COUNT" -eq 0 ]; then \
		echo "✅ No legacy stubs remaining (cleaned)"; \
		exit 0; \
	fi; \
	echo "⚠️  Running legacy stubs ($$COUNT files, compilation-only)"; \
	FAIL=0; \
	for f in tests/legacy/*.nim; do \
		nim c --hints:off "$$f" || FAIL=$$((FAIL+1)); \
	done; \
	if [ $$FAIL -gt 0 ]; then \
		echo "❌ $$FAIL/$$COUNT legacy stubs failed to compile"; \
		exit 1; \
	fi; \
	echo "✅ Legacy stubs compile ($$COUNT files)"

immutable-build: ## The Immutable Builder — transactional auto-healing build
	@echo "=== The Immutable Builder: Transactional Build ==="
	$(NIM) c -d:release -o:bin/build tools/build.nim
	bin/build
	@echo ""

immutable-dry: ## The Immutable Builder — dry run (show plan, no changes)
	@echo "=== The Immutable Builder: Dry Run ==="
	$(NIM) c -o:bin/build tools/build.nim
	bin/build --dryRun
	@echo ""

immutable-verify: ## The Immutable Builder — idempotency verification (2-pass)
	@echo "=== The Immutable Builder: Idempotency Verification ==="
	$(NIM) c -d:release -o:bin/build tools/build.nim
	bin/build --verify --jsonLog
	@echo ""

generate-features: ## BDD feature files from {.genFeature.} type annotations
	nim c --hints:off -o:bin/feature_writer tools/feature_writer.nim
	bin/feature_writer

pre-commit: ## [Axiom v5.1] Compile-time overhead zero — all tools pre-built, assets fixed
	@echo "==> 1/5: Hermetic static analysis toolchain pre-build (release optimized)"
	@$(NIM) c -d:release $(NIM_TOOL_FLAGS) -o:bin/hermetic_build tools/hermetic_build.nim
	@$(NIM) c -d:release $(NIM_TOOL_FLAGS) -o:bin/check_imports_ast tools/check_imports_ast.nim
	@$(NIM) c -d:release $(NIM_TOOL_FLAGS) -o:bin/feature_manifest_generator tools/feature_manifest_generator.nim
	@echo "==> 2/5: Generate manifest and BDD assets from fixed binaries"
	@./bin/feature_manifest_generator
	@echo "==> 3/5: Static consistency verification"
	@./bin/check_imports_ast
	@echo "==> 5/5: Git staging of generated data assets"
	@git add tests/features/*.feature data/architecture_debt.json data/feature_manifest.json
	@echo "✅ [Axiom v5.1] Pre-commit integrity fixed. Safe to git commit."

# ── Φ2: Fail-Closed Paradigm Shift CI Scanners ──────────────────────────────────────────
.PHONY: check-nim-theater check-lean-vacuity check-vacuity check-vacuity-simple doc-path-validator preflight preflight-script-scan

check-nim-theater: bin/check_nim_theater ## Static theater pattern scan (Nim code)
	@echo "=== [Φ2a] Nim Theater Pattern Scan ==="
	@bin/check_nim_theater --allowlist tools/ci/nim_theater_allowlist.json src/ tests/ tools/
	@echo "✅ Nim theater check passed"

bin/check_nim_theater: tools/ci/check_nim_theater.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

check-lean-vacuity: bin/check_lean_vacuity ## Lean proof totalness scan
	@echo "=== [Φ2b] Lean Vacuity & Axiom Check ==="
	@bin/check_lean_vacuity --allowlist tools/ci/lean_vacuity_allowlist.json proofs/ src/verification/ tests/fixtures/
	@echo "✅ Lean vacuity check passed"

bin/check_lean_vacuity: tools/ci/check_lean_vacuity.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

check-vacuity-simple: ## Lean 4 vacuity scanner via `lake env lean --run` (canonical toolchain, per-file isolation, lake-built oleans)
	@echo "=== [Φ2b''] Lean Vacuity Scan (lake env lean --run, per-file isolated) ==="
	@export LEAN_PATH="$$PWD/proofs/.lake/build/lib/lean:$${LEAN_PATH:-}"; \
	(cd proofs && lake build) || { echo "FATAL: 'lake build' failed — vacuity scan requires built oleans"; exit 1; }; \
	FILES_FIXTURES=$$(find tests/fixtures/ -name '*.lean' -not -name 'positive_spec.lean' -not -name 'test_custom_reverse_sorry.lean' 2>/dev/null); \
	FILES_GATE=""; \
	if ls proofs/.lake/build/lib/lean/GateInvariants/*.olean >/dev/null 2>&1; then \
		FILES_GATE="proofs/GateInvariants.lean $$(find proofs/GateInvariants/ -name '*.lean' 2>/dev/null)"; \
	else \
		echo "WARNING: GateInvariants oleans missing — skipping GateInvariants proofs"; \
	fi; \
	FILES_IR=""; \
	if [ -f proofs/.lake/build/lib/lean/IR/TranslatorEquivalence.olean ]; then \
		FILES_IR="proofs/IR.lean $$(find proofs/IR/ -name '*.lean' 2>/dev/null)"; \
	else \
		echo "WARNING: IR proof lib not fully built — skipping import-dependent IR proofs (IR.lean, IR/MetaCheckIR, IR/ShmFFI, IR/LeanWorker, IR/TranslatorEquivalence)"; \
		FILES_IR="proofs/IR/AxiomIRExpr.lean proofs/IR/ForkFFI.lean"; \
	fi; \
	FILES="$$FILES_GATE $$FILES_IR $$FILES_FIXTURES"; \
	if [ -z "$${FILES// /}" ]; then \
		echo "No .lean files to check"; \
	else \
		for f in $$FILES; do \
			echo "Checking $$f..."; \
			(cd proofs && lake env lean --run check_vacuity.lean "../$$f") || exit 1; \
		done; \
	fi
	@echo "✅ Vacuity check passed"

bin/doc_path_validator: tools/ci/doc_path_validator.nim $(SRC_LINKED_TOOL_SRCS)
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

doc-path-validator: bin/doc_path_validator ## Validate documentation file path references (fail-closed; DEBT#403 FIXED)
	@echo "=== [Φ2d] Doc Path Validator ==="
	bin/doc_path_validator

bin/preflight_script_scan: tools/ci/preflight_script_scan.nim
	$(NIM) c $(NIM_TOOL_FLAGS) -o:$@ $<

preflight-script-scan: bin/preflight_script_scan ## Local preflight for publication-integrity script-scan (issue #422)
	./bin/preflight_script_scan $(PREFLIGHT_SCRIPT_SCAN_ARGS)
