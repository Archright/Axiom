# slice_catalog.nim — original Korean notes (verbatim)

Relocated verbatim from `src/gate/slice_catalog.nim` during #362 (English-only
FROZEN-surface translation) for provenance. Executable semantics (id,
implemented, engineFiles, verificationSteps.stepNamePattern) are unchanged;
only documentation prose (name/note/produces/inputProducers/evidence text and
comments) was replaced with concise English in the live file.

## line 1

```nim
## slice_catalog.nim — CI-quantization S-axis: single editing authority
```

## line 6

```nim
## module — no hardcoded re-declaration elsewhere:
```

## line 10

```nim
##     slices are implemented in the current epoch) — it must equal this
```

## line 13

```nim
## Epoch promotion transaction — 4-way atomic binding (approved plan S0):
```

## line 17

```nim
##     + SliceEngine mapping (callee 3종)       .github/workflows/{admission-check,
```

## line 21

```nim
##                                              (trustedAdmissionWorkflowSha —
```

## line 25

```nim
##   ← all four MUST be updated in the same commit (minimum: same PR); any
```

## line 27

```nim
##     EPOCH_TRANSACTION_INCONSISTENT — see the gate tool).
```

## line 31

```nim
##     inseparable: one-way B2→D6 ordering dependency + single certificate
```

## line 34

```nim
##     atomicity evidence — none exists yet; default = separate).
```

## line 36

```nim
##     slices — only the set is).
```

## line 39

```nim
## Per-slice fields left "미확정" (undetermined) are NOT invented here —
```

## line 40

```nim
## they are filled by the slice's own promotion (승격) PR with evidence.
```

## line 43

```nim
## 1441ff76f in the integration-review PR — SL-01/02/03/05/08/09/10/14).
```

## line 56

```nim
    id*: string                      # "SL-01" .. "SL-17" (SL-0713 merged — see rules)
```

## line 57

```nim
    name*: string                    # slice semantics (evidence-derived; "미확정" when not)
```

## line 63

```nim
    executorJobs*: seq[string]       # engine job patterns (검증자 job)
```

## line 65

```nim
    note*: string                    # binding rules / 미확정 markers / plan references
```

## line 69

```nim
    # ── admission-check.yml callee chain (GATE A: B-pinned check producer) ──
```

## line 76

```nim
                  "mergeTreeDigest (identity chain anchor, ADR-0025 §11)"],
```

## line 82

```nim
      note: "B/H re-derivation + tree OIDs; base.ref == main fail-closed. Epoch N+2 승격 slice로 IMPLEMENTED 전환 (2026-09-28, epoch_transaction_gate layer-1 closure G1 — 카탈로그+매니페스트 원자 페어). Engine mapping 기존 실측 (엔진 파일 무변경): admission-check.yml:205 scope_sl01 derive + :455-456 '[check] Re-derive admission identity' scope 게이트."),
```

## line 90

```nim
      produces: @["(consumes + verifies) derived-closure artifact sets (derived-H.txt, derived-B.txt, pin-H.json, identity.json — producer output, all-or-none)"],
```

## line 93

```nim
                        "in-place fallback derivation (event-frozen H/B, artifact absent — same ADR C2 authority)"],
```

## line 96

```nim
      note: "feat/sl02-consumer-binding 승격 (ADR-0033): 소비자 계약 확장 — all-or-none 4파일(identity.json 신설) + L1 식별자 결속(candidateHeadSha/baseSha 이벤트 대조·40-hex·pinHeadBlobSha blob@H 대조·runAttempt — run-level err fail-closed) + L2 집합 완전성(B-고정 deriver --ref H/B 재실행 digest 등식 — proof_reconcile_gate oracle-digest 패턴의 verdict 연결 + git ls-tree(H) 멤버별 blob 대조). 과잉 멤버는 digest 등식만 탐지(구조 검사는 존재 라인 한정 — 계약 명시). in-place 폴백의 H 유도를 git rev-parse HEAD(==B, false NORMAL)에서 주체 head(SL02_PR_HEAD, merge_group은 event G의 parent2 — #667 회전 정합 병합)로 정정 + pin-H를 git show H:TWS(B 핀이 아닌 H 핀)로 + H 객체 bounded fetch(identity-step 선례). 부정 T1–T6 실측: tests/ci/test_sl02_consumer_binding.nim + tests/cli/test_merge_cli.nim 회귀."),
```

## line 115

```nim
      note: "D9 staging (inline port of tools/ci/assemble_d9_evidence.sh, deleted CI=0 cutover) + subject-register + witness-only; B-built ax re-derives subjectId; no GITHUB_TOKEN (no network). Epoch N+3 승격 slice로 IMPLEMENTED 전환 (2026-09-28, epoch_transaction_gate layer-1 closure G1 — 카탈로그+매니페스트 원자 페어). Engine mapping 기존 실측 (엔진 파일 무변경): admission-check.yml:518-519 scope_sl03 단독 + :591-592/:633-634 sl08∧sl03."),
```

## line 116

```nim
    EpochSlice(id: "SL-04", name: "certificate validity (mint [X] checks — P1/P2/P4)",
```

## line 125

```nim
      produces: @["certificate.json validity verdict (artifact identity + file digest + field binding == 재유도값)"],
```

## line 131

```nim
      note: "SL-04 = certificate VALIDITY (mint 소속 [X] 체인) — witness-only는 SL-03 (매핑 정정). SL-0713은 D6 발행 의례 + [B2], 별도 엔트리. admission-check.yml에는 sl04 scope 플래그 없음 (mint 소속 — callee 범위 밖). Epoch N+5 승격 slice로 IMPLEMENTED 전환 (2026-09-29, epoch_transaction_gate layer-1 closure G1+G2b — 카탈로그+매니페스트 원자 페어 + 비핀 엔진 변경 승격 동반). Engine mapping 신설 실측: certificate-mint.yml publish에 '[slice-engine] Load epoch manifest implementedSlices (contents API @B — scope authority)' 신설 — scope_sl04 게이트로 (P1) [X]1 artifact identity(:793) · (P2) [X]2 file digest(:834) · (P4) [X]3 field binding(:886) 발화 제한; (P0)/(P5)/(P6)/(P7)은 scope_sl0713 게이트로 NO-FIRE (SL-0713 미정착 — D6/[B2]는 별도 승격 slice 대기). 카탈로그 증거 라인은 N+4 slice-engine 삽입(+54) 드리프트를 현행 라인으로 정정. C5/C1 계약 개정 동반: prepare 자체빌드(계약 예외 C1) 제거 → admission lane build-base-artifacts(B-결속 바이트, build_sha==B + per-file sha256) 소비 — publish [X]1~5 결속 검증 경로 불변 (소비 source만 변경; ADR-0026 C1 개정문 2026-09-29)."),
```

## line 144

```nim
      note: "MergeAdmissible verdict IS the required check conclusion — `ax merge N --dry-run` exits 0 on GO, non-zero on NOT-ADMIT/run-level failure, and the step's exit projects onto the check. Fires on BOTH pull_request and merge_group (merge_group re-anchored by run head parent2 → PR resolution via the GitHub API; head_ref string parsing forbidden — ADR-0027 P1). Predicate inputs: admission facts snapshot + base freshness (V.baseSha == AXIOM_MAIN_SHA; BASE_UNRECORDED/STALE_BASE deny). Axiom decides, GitHub enforces at merge time (strict / queue invalidation — ADR-0027 P3/R2). SL-14 is a SEPARATE slice."),
```

## line 148

```nim
      produces: @[],  # 미확정 — policy set consumption outcome
```

## line 149

```nim
      requiresPolicies: @["config/policy/landing_required_gateway_tests.json (LG-001..014 — the SET is one slice; ids are NOT individual slices)"],
```

## line 150

```nim
      inputProducers: @[],  # 미확정
```

## line 153

```nim
      note: "Evidence: docs/adr/0025-gateway-landing-authority.md:269. Policy set consumed via evaluation gates — no dedicated engine step yet (미확정)."),
```

## line 154

```nim
    # ── certificate-mint.yml chain (D6 exactly-once publish authority) ──
```

## line 164

```nim
        SliceStep(stepNamePattern: "(P7) D6 + FF-CAS 3분기 reconciliation",
```

## line 174

```nim
      note: "SL-07 + SL-13 merged as ONE entry (exactly-once + [B2] inseparable: one-way B2→D6 ordering + single certificate ledger). SINGLE ledger를 깨는 분리 시도 = fail. Epoch N+7 승격 slice로 IMPLEMENTED 전환 (2026-10-01, epoch_transaction_gate layer-1 closure G1 — 카탈로그+매니페스트 원자 페어; certificate-mint.yml 무변경 → G2b 비발동, productionExecutionPin 무변경). 귀속 재정정: (P1)/(P2)/(P4)는 SL-04 소속 (scope_sl04 게이트 — 실측 :1079/:1122/:1181) → 본 엔트리에서 중복 제거. 엔진 게이트 실측: scope_sl0713 4곳 — (P0) :1014 · (P5) :1284 · (P6) :1337 · (P7) :1387 (N+6 이후 C5/C1 개정 보완·merge_group 바인딩·toolchain scope 후속 커밋 드리프트를 현행 라인으로 정정). (P7) = ax cert ledger-append: D6 멱등(재실행 0) + FF-CAS 3분기 reconciliation + exactly-once(first=1/rerun=0) — refs/heads/axiom/certificates side-ref append-only. 선행 확정: ADR-0025 Amendment C §C.5 (mode=none/derivedEmpty candidate [B2](c) 재조정 메모) + docs/evidence/sl0713_promotion_binding_2026-10-01.md (D6/[B2] 준비성 판정 + 영구 append 폭발반경 결정 바인딩) 동봉."),
```

## line 182

```nim
      produces: @["certificate.json + cert-manifest.txt (DATA-ONLY subject-certificate-<run_attempt> artifact — 실행 바이너리 미포함; publish의 trusted bin/ax는 SL-22가 artifact 바깥에서 독립 해결)"],
```

## line 185

```nim
                        "PR API B/H (pre-landing mint — no M)"],
```

## line 188

```nim
      note: "Authority 정규성 [B1]: the SINGLE build site = admission lane build-base-artifacts (B-built only; C5/C1 계약 개정 2026-09-29 — prepare 자체빌드 소비 전환, 이하 SL-04 note). Epoch N+4 승격 slice로 IMPLEMENTED 전환 (2026-09-29, epoch_transaction_gate layer-1 closure G1+G2b — 카탈로그+매니페스트 원자 페어 + 비핀 엔진 변경은 승격 동반 요구, 게이트 G2a/G2b split PR #326 기반). Engine mapping G-신설 실측: certificate-mint.yml prepare에 '[slice-engine] Load epoch manifest implementedSlices (B tree — scope authority)' 신설 — scope_sl12 게이트로 (4) Verify + normalize witness(:591) · (5) Cert artifact digest + manifest + upload(:639) · (5b) Upload subject-certificate artifact (trusted-name) 동일 게이트 ((5b)는 if-no-files-found: error — (5) 미발화 시 함께 꺼야 NO-FIRE 의미 보존). TWS/pin 값 무변경 (admission blob 불변 — G2b 경로)."),
```

## line 203

```nim
      note: "첫 active epoch N+1의 승격 slice로 IMPLEMENTED 전환 (2026-09-28, epoch_transaction_gate layer-1 closure G1 — 카탈로그+매니페스트 원자 페어). Engine mapping 확정(3엔진 실측): admission-check ':415 [check] Verify artifact manifest' + certificate-mint ':780 (P2) [X]2 file digest' + runner-pool-acceptance ':550 Verify candidate consumption'. Canonical verifier = tools/ci/verify_b_artifact.sh (tracked, testable implementation of the '[check] Verify artifact manifest' predicate); inline step은 동일 계약 구현."),
```

## line 204

```nim
    # ── runner-pool-acceptance.yml lane (gateway 8-way + A3) ──
```

## line 216

```nim
                  "identity-set verdict (union == landing policy set + pairwise disjoint — junit 소비 판정, EXPECTED_GATEWAY_TESTS ALL|EMPTY)"],
```

## line 218

```nim
      inputProducers: @["candidate-arm64 artifact (candidate-build-arm — compile=0)", 
```

## line 219

```nim
                        "decision record (select — SL-10)"],
```

## line 222

```nim
      note: "K=8 fixed partition (ADR-0023 A1.8 — POLICY 다이얼 금지); A3 executed records bind to decisionHash. epoch N+6 (SL-10 승격 PR) 귀속 재정정: 'Verify identity set'(:655) + 'Run reconcile gate'(:712)는 SL-09 산출(junit/executed — gateway-junit-shard-*/executed-shard-*)을 소비하는 사후 검증 — SL-09 귀속 (실측: gateway-identity-gate needs [gateway-shard], proof-reconcile needs [gateway-shard]; SL-10 = select 단독 자기완결). 승격 PR에서 이 재정정과 함께 scope_sl09 게이트 신설 예정 (SL-09 implemented 전환 시)."),
```

## line 231

```nim
      inputProducers: @[],  # 자기완결 — 타 job 산출물 소비 0 (checkout + 이벤트 컨텍스트만; B/H는 PR/push 이벤트 필드)
```

## line 234

```nim
      note: "epoch N+6 승격 (첫 runner-pool 게이트 증분). 귀속 재정정: select만 SL-10 — 실측 근거 runner-pool-acceptance.yml DAG: select job은 다른 job 산출물 0 소비 (decision/blob base/head = checkout+이벤트), 하류(ci-bootstrap/candidate-build-arm/gateway-shard/identity-gate/proof-reconcile)가 select 산출을 소비하는 단방향. 'Verify identity set'(:655)/'Run reconcile gate'(:712)는 SL-09 산출(junit/executed) 소비 → SL-09 재정정. proof_reconcile_gate (tools/ci) = A3 executor (decision ↔ executed exact-set) — SL-09 귀속. identity-set verdict (구 'union == 86')는 SL-09 produces로 이동 — 실제 판정 = union == landing policy set (config/policy/landing_required_gateway_tests.json, Phase-3 re-tiering)."),
```

## line 235

```nim
    # ── verdict observation surface (separate from SL-05 — no atomicity evidence) ──
```

## line 241

```nim
                  "(provisioning) Upload admission records — `if: always()` step, non-verification",
```

## line 242

```nim
                  "(provisioning) Post landing-trigger Check Run — `if: always()` step, non-verification"],
```

## line 247

```nim
      note: "SL-05/SL-14 분리 기본값 (묶기 위한 원자성 증거 없음 — 계획 규칙). Upload/Check-Run 스텝은 provisioning/observation (if: always()) — 검증 스텝이 아니므로 verificationSteps에서 제외 (I-3: always() 스텝은 slice 검증으로 등재 금지)."),
```

## line 248

```nim
    # ── planned slices without measured engine mapping (registered ahead) ──
```

## line 249

```nim
    EpochSlice(id: "SL-11", name: "미확정 (plan-defined; engine mapping pending promotion)",
```

## line 257

```nim
      note: "SL-11 속성 미확정 — 승격 PR에서 실측 증거와 함께 확정 (지어내지 않음)."),
```

## line 263

```nim
        SliceStep(stepNamePattern: "(P7b) [SL-15] evidence record → evidence CAS ledger append (exactly-once)",
```

## line 271

```nim
      note: "feat/admission-identity-reuse 승격: attestation_orchestrator의 planEvidenceCas/attestWitnessChainCas (HIT = §15.3 sanctioned skip of stages b+c after full re-verification; MISS = fresh production + record emission)를 admission-check attest와 certificate-mint publish가 소비. Key-soundness: EvidenceKey는 검증기 artifact digest를 정체성에서 배제한다 — tools/hermetic_build.nim이 BuildEnvGitHash/BuildDate를 바이너리에 각인하므로 같은 트리 재빌드도 바이트가 달라져 해싱하면 매 CI run마다 false MISS가 된다; artifact digest는 record-level integrity metadata로만 저장된다 (evidence_cas.nim 문서 참조)."),
```

## line 272

```nim
    EpochSlice(id: "SL-16", name: "미확정 (plan-defined; engine mapping pending promotion)",
```

## line 280

```nim
      note: "SL-16 속성 미확정 — 승격 PR에서 실측 증거와 함께 확정 (지어내지 않음)."),
```

## line 281

```nim
    EpochSlice(id: "SL-17", name: "미확정 (plan-defined; engine mapping pending promotion)",
```

## line 289

```nim
      note: "SL-17 속성 미확정 — 승격 PR에서 실측 증거와 함께 확정 (지어내지 않음)."),
```

## line 290

```nim
    EpochSlice(id: "SL-18", name: "test-judgment CAS (s1a judgment reuse — §15.3-class REUSED basis)",
```

## line 294

```nim
                  evidence: ".github/workflows/admission-check.yml:735-767 (read-only ledger consult through the B-built ax; REUSED decision file → the GO-critical loop's sanctioned skip; EXECUTED → the evidence file is required at the armed attest)"),
```

## line 295

```nim
        SliceStep(stepNamePattern: "(P7c) [SL-15] judgment record → judgment CAS ledger append (exactly-once)",
```

## line 296

```nim
                  evidence: ".github/workflows/certificate-mint.yml:1695-1781 (exactly-one + expired=false artifact lookups; record identity + §5-(d) witness byte binding; idempotent ledger append with MINT_JUDGAPPEND_COUNT)")],
```

## line 305

```nim
      note: "feat/judgment-cas-s1a 승격: verification/judgment_cas.nim의 9성분 클로저 identity (계약 docs/spec/test_judgment_cas_contract.md §4) + §5 5조건 재검증 + fail-closed EXECUTED 회귀 (§6)를 admission-check plan 스텝과 certificate-mint P7c exactly-once append가 소비. scope는 SL-15 (s1a 골든 블록) 게이트를 재사용 — SL-18은 test-judgment 재사용 기제 자체 (판정의 재분류, fresh-execution 증거 아님 — 계약 §2). 비핀 엔진(certificate-mint.yml) 변경은 본 슬라이스 승격으로 청구 (G2b path 1); 핀 엔진(admission-check.yml)은 TWS 레코드 + manifest pin과 동일 트랜잭션 (G2a — ba827508f3ff7df4048703c54665532fa02e7394)."),
```

## line 310

```nim
                  evidence: ".github/workflows/admission-check.yml:251 (build-base-artifacts — the step whose uses: carries the rotated checkout pin)"),
```

## line 312

```nim
                  evidence: ".github/workflows/certificate-mint.yml:1288 (publish — rotated checkout pin carrier)"),
```

## line 314

```nim
                  evidence: ".github/workflows/runner-pool-acceptance.yml:347 (select — rotated upload-artifact pin carrier)")],
```

## line 315

```nim
      produces: @["node24-generation action pin surface (checkout v7.0.1 @3d3c42e5 · upload-artifact v7.0.2 @cf430e03 · download-artifact v8.0.2 @9000827c · cache save/restore v6.1.0 @55cc8345 — 40-hex SHA + version 주석)"],
```

## line 317

```nim
      inputProducers: @["actions/* latest release tag → tag-object dereference (커밋 SHA 실측 — 2026-11-02 회전 시점 측정)"],
```

## line 320

```nim
      note: "AGENTS.md §2.5 일관된 세대 전환 (coherent generation — CI Epoch Cutover protocol): 외부 액션 핀을 node20 세대(checkout v4.4.0 · upload/download-artifact v4 · cache v4)에서 node24 세대로 회전. 실측 인벤토리(2026-11-02, `rg -n 'uses:' .github/` 전수): checkout ×39 (@11d5960a v4.4.0 ×37 + @11bd7190 v4.2.2 observation.yml 이형 핀 ×2 → v7.0.1 @3d3c42e5 통일), upload-artifact ×29 (v4 @ea165f8d → v7.0.2 @cf430e03), download-artifact ×24 (v4 @d3f86a10 → v8.0.2 @9000827c), cache save/restore ×7 (v4 @0057852b → v6.1.0 @55cc8345 — save 3 + restore 4); node24 기핀 create-github-app-token @64ab729a ×6 · dependabot/fetch-metadata ×1 무접촉. 보류 ×6 — gateway-jobs-measure.yml (checkout ×2·upload ×1·cache save ×1) · hardware-falsification-smoke.yml (checkout ×2)는 base 정책 v91에서 CONTROLLED 등록 소실(v12 보유 — FROZEN `.github/**` glob 흡수, v52 결정 #18의 6경로 재등록 미포함)으로 SURFACE_FORBIDDEN → 재등록 정책 PR(Owner 권한 — 2단계 정책 PR 선례) 후속 회전 대기 (본 PR은 게이트 green 유지 위해 해당 5핀 구 세대 보존). 4-way binding: admission-check.yml blob f0bb8fb5 = TWS trustedAdmissionWorkflowSha = manifest productionExecutionPin 동일 diff (G2a) + 본 엔트리 G1 (engineFiles 3종으로 certificate-mint/runner-pool 회전을 본 승격이 청구 — G2b). 파라미터 호환 실측: artifact-ids:·archive:·digest-mismatch: 사용 0건 — download v5 path fix(by-ID 전용)·upload v7 direct upload(opt-in)·v8 digest 기본값이 소비 표면에 접촉 없음; checkout allow-unsafe-pr-checkout 가드는 v4.4.0부터 활성 — v7 회전은 동작 중립 (fork-PR checkout 의존 0건 실측). download v8 digest-mismatch 기본 error(구 warn): continue-on-error 소프트 다운로드 5곳(ci-cache-publisher nimcache 캐리어·lane fold ×3, runner-pool derived-closure soft ×1, closure-watcher drift findings ×1)은 스텝 실패가 continue-on-error로 흡수되고 하류가 존재 판정(in-place 폴백·본문 결손 명기) → J3 fail-open 유지 (조정 불필요); 경판정 다운로드는 fail-closed 계약(lane judgment fail-closed on landing · SL-02 all-or-none digest 등식)과 정합."),
```

## line 321

```nim
    EpochSlice(id: "SL-20", name: "repository surface admission (Surface Truth Epoch VS-1 — B-built guard, base policy @B x changed paths, PR/MG equal verdict)",
```

## line 325

```nim
                  evidence: ".github/workflows/admission-check.yml:1017-1110 (attest job2 — [check] [SL-20] step; scope list wiring :942 sl20=SL-20; Gate A B-tree guard compile + base policy read by object @B + PR files-API census (head-pinned, 30-page fail-closed cap) / merge_group B-vs-G exact two-commit tree diff after a depth-1 object-sha-bounded fetch — the same judge and the same policy SSOT on both venues)")],
```

## line 326

```nim
      produces: @["admission-check required-check verdict contribution (surface admission FAIL fails the required check — merge blocked; no separate artifact: the verdict IS the gate)"],
```

## line 327

```nim
      requiresPolicies: @["config/repository_surface.json (surface policy SSOT v99 — single-class registration per path, resolutionOrder, selfAmendment.allowedPaths + version-increase contract)"],
```

## line 328

```nim
      inputProducers: @["epoch manifest implementedSlices → slice-engine scope_sl20 (SL-08's engine authority)",
```

## line 329

```nim
                        "GitHub PR files API / merge_group payload (platform census — the changed-path set)",
```

## line 333

```nim
      note: "Surface Truth Epoch VS-1 (Owner 결정 #21, 2026-11-16 — '권한이 필요한 부분은 전면 승인한다' 위임): 선언(FROZEN/CONTROLLED 정책) = 판정(surface_guard v2) = 집행(required check 내 FAIL)의 3층 일치를 실제 병합 경로에 연결. guard v2 계약: 경로당 정확히 하나의 등재(정책 내 exact 이중등재 → POLICY_INVALID, classResolutionOrder legacy는 무시) · rename 양단 판정(R → new ADD + old DELETE) · selfAmendment 4조건(head 제공·base allowedPaths 비빈·위반 경로 ∈ allowedPaths·head version > base version — 전 충족 시에만 AMENDED 재분류). 정착 후 기저(base) v98 legacy 이중등재는 구조적으로 POLICY_INVALID — Phase 1 PR 자체에 대한 repository_surface.yml(비-required 관측)의 FAIL은 수용된 전환 비용(v86/v89/v90/v96/v98 선례; 착지 후 base=v99로 정상 판정). 4-way binding: admission-check.yml blob 69d110b9 = TWS trustedAdmissionWorkflowSha = manifest productionExecutionPin 동일 diff (G2a) + 본 엔트리 G1 (engineFiles). 이중 NO-FIRE 근거: (1) 본 PR의 base(main) manifest는 N+8 구세대 — scope_sl20=false로 스텝 미발화; (2) org 게이트 callee 핀 c021c338이 구 blob을 실행 — Phase 2 핀 로테이션이 착지 SHA로 회전해야 비로소 SL-20이 활성 세대가 된다. 미발화 = executed record 부재 = 어떠한 surface 주장도 성립하지 않음 (I-5 fail-closed — 위장 green 아님). 운영 실증은 Phase 3 negative/positive probe: FROZEN 경로 위반 PR의 required check FAIL·merge 차단 관측 + CONTROLLED 변경 PR의 SL-20 PASS 관측 후에만 DEBT#538/#542 종결."),
```

## line 334

```nim
EpochSlice(id: "SL-21", name: "producer closure admission (required-context producer identity — policy @B x G producer tuples)",
```

## line 338

```nim
                  evidence: ".github/workflows/admission-check.yml:1149-1533 (attest job2 — [check] [SL-21] step; scope list wiring :956 sl21=SL-21; policy read by object @B (requiredValidations[] + requiredWorkflowDetection.verdictJob = 7 expected tuples) x G enumeration (python3+PyYAML, duplicate-key-strict, 200-file / 1MiB caps) — landing venue only)")],
```

## line 339

```nim
      produces: @["admission-check required-check verdict contribution (producer closure FAIL fails the required check — merge blocked; no separate artifact: the verdict IS the gate)"],
```

## line 340

```nim
      requiresPolicies: @["config/policy/merge_admission.json (requiredValidations[] + requiredWorkflowDetection — the expected producer tuples; consumed by object @B, no schema change)"],
```

## line 341

```nim
      inputProducers: @["epoch manifest implementedSlices → slice-engine scope_sl21 (SL-08's engine authority)",
```

## line 342

```nim
                        "merge_group head G (_candidate checkout — the enumerable producer set)",
```

## line 346

```nim
      note: "Producer closure (VS-Authority separation, 2026-11-18): 정책이 B에서 결속한 7개 required context를 G가 정확히 그 (workflowPath, job) 튜플로 생산하는지, 그 잡이 의존성 결과로 스킵될 수 없는지(always()/!cancelled() 정확 일치 + needs 단독 금지), on.merge_group이 큐 이벤트(main, checks_requested)와 매칭되는지를 판정한다. callee(workflow_call 전용) 잡은 최상위 컨텍스트를 발행하지 않는다 — attest / admission-check ≠ admission-check (docs/evidence/ci_runner_bootstrap_disable_updates_2026-10-27.md:380). reason code: PRODUCER_POLICY_UNPARSABLE · ENUM_INCOMPLETE · PRODUCER_MISSING · PRODUCER_UNEXPECTED · PRODUCER_AMBIGUOUS · PRODUCER_SKIPPABLE · PRODUCER_TRIGGER_MISSING. 4-way binding: admission-check.yml blob 13bd4e55 = TWS trustedAdmissionWorkflowSha = manifest productionExecutionPin 동일 diff (G2a) + 본 엔트리 G1 (engineFiles). 부팅 순서: base(main) manifest N+9는 SL-21 미포함 → scope_sl21=false로 미발화(핀 35b453c0도 구 blob 실행) — 후속 PR의 callee 핀 로테이션 후 활성."),
```

## line 351

```nim
                  evidence: ".github/workflows/certificate-mint.yml:1618-1693 (DATA-ONLY extraction — exactly certificate.json + cert-manifest.txt; a pre-uploaded bin/ax member is never extracted and never a command path)"),
```

## line 352

```nim
        SliceStep(stepNamePattern: "(P3) Bin/ax 준비",
```

## line 353

```nim
                  evidence: ".github/workflows/certificate-mint.yml:1745-1775 (trusted supply resolution — scope_sl22 게이트: ① setup-axiom-toolchain B-layer exact hit + --check-provenance, ② else B-checkout `make -f ci/checker.mk ci-compile-ax` + re-verify; artifact 디렉터리는 실행 입력이 아니다)")],
```

## line 354

```nim
      produces: @["data-only subject-certificate-<run_attempt> artifact (certificate.json + cert-manifest.txt — no executable member)",
```

## line 357

```nim
      inputProducers: @["setup-axiom-toolchain (B-layer cache restore — acceleration only, never evidence)",
```

## line 359

```nim
                        "subject-certificate-<run_attempt> artifact (DATA ONLY — consumed as data, never executed)"],
```

## line 362

```nim
      note: "VS artifact closure (2026-11-18): 사전 업로드된 `subject-certificate-<attempt>`의 bin/ax가 contents:write publish의 명령 경로가 되는 결함을 구조적으로 폐쇄. prepare (5b) 업로드 목록에서 bin/ax를 제거해 artifact는 데이터 전용 (certificate.json + cert-manifest.txt); publish (P1)은 선언된 두 데이터 구성원만 추출하고, (P3)는 trusted B supply를 artifact 바깥에서 독립 해결한다 — ① setup-axiom-toolchain B-layer exact hit(b-cache-hit=true) + --check-provenance 통과, ② 그 외에는 B checkout(HEAD==B)에서 make -f ci/checker.mk ci-compile-ax 빌드 후 재검증. 어느 분기도 artifact 바이트를 실행하지 않는다 (cache = acceleration, never evidence — 수용 판정은 provenance 재유도). Epoch N+10 승격 slice로 IMPLEMENTED 전환 (2026-11-18, epoch_transaction_gate layer-1 closure G1+G2b path 1 — 카탈로그+매니페스트 원자 페어 + 비핀 엔진 certificate-mint.yml 변경 청구; productionExecutionPin 무변경 — admission-check.yml 무터치). Engine mapping 실측: publish '[slice-engine] Load epoch manifest implementedSlices' scope list에 sl22=SL-22 추가 + (P3)가 scope_sl22 게이트로 발화 제한.")
```

## line 365

```nim
# ═══════════════════════════════════════════════════════════════════════════
```

## line 366

```nim
# Epoch 4-way binding targets — declared HERE (single editing authority).
```

## line 370

```nim
# admission-check.yml, ADR-0022 §5 — updated atomically with the workflow).
```

## line 371

```nim
# ═══════════════════════════════════════════════════════════════════════════
```

