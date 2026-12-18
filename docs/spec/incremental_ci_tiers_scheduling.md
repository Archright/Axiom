# L0/L1/L2 Verification Tiers & Deterministic CI Scheduling Spec

> **종류**: Normative specification (P3 design input).
> **작성일**: 2026-08-28.
> **권위 입력**: P2 계약 §4–§5 (원 anchor `docs/spec/incremental_ci_contract.md`는 CI=0 cutover, 2026-09-20로 삭제 — 보존된 ADR-0017이 P2 계약 참조본), `docs/reports/ci_observed_dag_p1_2026-08-28.md` (W1–W11 관찰), `tools/ci/impact_closure_selector.nim` (L1 selector 구현).
> **범위**: 증분 검증의 등급(tier) 정의, 결정적 스케줄링 불변식, impact-closure selector의 L1 피딩. CI wiring(`.github/workflows/ci.yml`)은 CI=0 cutover(2026-09-20)로 소멸 — CI 적용 경로는 종료, tier·스케줄링 모델은 설계 계약으로 유지.
> **Operational status (2026-12-19, DEBT#466/#469 resolved)**: the operational execution surface is the current `.github/workflows/runner-pool-acceptance.yml` pipeline. The W1-W11 grid execution claim and the L0 "always executes" claim are retired; the catalog tier is selection metadata only.

---

## 1. 목적

이 사양은 P2 증분 검증 엔진(P2 계약 — 원 anchor `docs/spec/incremental_ci_contract.md`는 CI=0 cutover, 2026-09-20로 삭제, ADR-0017이 참조본)에서 정의한 안전 Skip 사다리(§5)를 **구체적 검증 등급(Tier)**으로 세분화하고, 각 Work Unit(W1–W11)의 등급 멤버십을 선언하며, 동일 커밋+동일 그래프+동일 계약 → 동일 작업 단위 선택을 보장하는 **결정적 스케줄링 불변식**을 정의한다.

---

## 2. Tier 정의

### 2.1 L0 — 즉시 (Immediate)

| 속성 | 값 |
|---|---|
| **대상** | 문법/정적 검증 + 타겟 로컬 테스트 |
| **소요시간** | **초 단위** (≤ 3분) |
| **실행 조건** | 변경이 순수 문법/주석/비-normative 문서에 한정되거나, 캐시 히트가 확실한 경우 |
| **Scheduling** | `SelectedWorkUnits(Commit) ∩ {U | tier(U) = L0}` -- L0-class units run only when selected by path patterns or semantic rules; there is no implicit L0 baseline |
| **목적** | 가능한 한 자동화된 즉시 피드백. 캐시 히트로 0-cost 반환. |

L0-class units are immediate static/local verification candidates. They are selected by the same deterministic impact rules as every other unit; the former claim that L0 always executes even when the impact closure is empty is retired (DEBT#469) because the current operational CI does not schedule a standalone L0 grid.

### 2.2 L1 — 변경 영향 검증 (Change-Impact Verification)

| 속성 | 값 |
|---|---|
| **대상** | 일상 개발 반복(day-to-day dev iteration)에서 **여야 하는** 변경 |
| **소요시간** | **초~분 단위** ( tens of seconds to minutes) |
| **실행 조건** | `DependencyClosure(Change, ContractGraph)`가 비어있지 않은 Work Unit만 선택 |
| **스케줄링** | `SelectedWorkUnits(Commit) = DependencyClosure(Change, ContractGraph) ∩ {W | tier(W) ≤ L1}` |
| **목적** | 작은 변경은 작은 폐쇄에 소요. **대부분의 개발 반복이 여기 착지**. |

L1은 **impact-closure selector** (`tools/ci/impact_closure_selector.nim`)가 결정적으로 계산한다. L1은 L0를 포함하지 않으며, L0은 캐시 히트로 즉시 반환되고 L1은 영향받는 Work Unit만 재실행한다.

### 2.3 L2 — 전체 인증 (Full Certification)

| 속성 | 값 |
|---|---|
| **대상** | 릴리스 경계(release boundary) — **필수**; main 착지의 UNCERTAIN fallback |
| **소요시간** | **1h 이하 적절** (현재 기준 69m26s post-opt) |
| **Execution condition** | release dispatch (release-ship dispatch) = full operational L2 on the current `.github/workflows/runner-pool-acceptance.yml` pipeline (jobs `sl09-scope`, `select`, `ci-bootstrap`, `candidate-build-arm`, `gateway-shard`, `gateway-identity-gate`, `proof-reconcile`, `executed-jobs`; W2<->ci-bootstrap, W8<->gateway-shard projection -- ADR-0024 decision #15, A1.3 supersede); main landing = `provenRequired(Δ)` only, UNCERTAIN means full operational pipeline (section 5) |
| **Scheduling** | release dispatch: all operational pipeline jobs (W2/W8 projection; catalog-only W units are not scheduled); main landing: `SelectedWorkUnits(Commit) = provenRequired(Δ)`, UNCERTAIN -> full operational pipeline |
| **목적** | 깨끗한 빌드 + 전체 통합 + 증명 우주 + 전체 커버리지. **L2 티어는 소거되지 않음(티어 소거 금지 ≠ 개별 착지 전체 실행).** |

L2 is the boundary that keeps small changes from paying L2 cost; small changes pass only L0/L1 selection. **The L2 tier itself is not eliminated**, and release dispatch (release-ship dispatch, before tag creation -- ADR-0024 decision #15) always runs the full operational pipeline while main landing runs `provenRequired(Δ)` only (UNCERTAIN means full operational pipeline -- ADR-0017 Amendment A1). Catalog units outside the W2/W8 operational projection are impact-selection metadata and are not executed by the current CI; the former grid execution claim is retired.

---

## 3. Tier Membership of Work Units (W1–W11)

**Tier membership의 유일 권위 = `src/gate/proof_unit_catalog.nim` (2026-09-23).**
W1–W11의 `id`/`name`/`pathPatterns`/`durationMin`/`tier`/`requiredForFullCertification`/`subunits` 값은 Catalog(`ProofUnitCatalog`)에만 존재하며, 이 문서는 **값을 재선언하지 않는다** — 표와 값 요약은 의도적으로 생략한다(중복 선언 시 drift 위험, §5 SSOT 원칙). 서브유닛 멤버십(W4/G7 등)은 Catalog의 `subunits` 필드로 표현된다.

역사적 근거 (결정 입력, 2026-08-28): P1 관찰 DAG(`docs/reports/ci_observed_dag_p1_2026-08-28.md` §1)와 P2 계약 §2.1(원 anchor `docs/spec/incremental_ci_contract.md`는 CI=0 cutover, 2026-09-20로 삭제 — ADR-0017이 참조본). 당시 값 요약: L0={W3, W4/G7, W10, W11}, L1={W1, W2, W4(컨테이너), W4/G1, W4/G2, W4/G6+G4, W5, W6, W7, W8}, L2=전체 파이프라인.

### 3.1 Tier Membership 요약 — 참조

멤버십 값의 나열은 의도적으로 생략한다. 유일 권위: `src/gate/proof_unit_catalog.nim` `ProofUnit.tier` (2026-09-23).

### 3.2 Tier 전이 규칙

- **L0 → L1**: L0-class and L1-class units are both selected by the deterministic impact rules; tier is a classification label, not an ordering precondition.
- **L1 → L2**: L2 runs the operational pipeline regardless of L1 selection (see §2.3); catalog-only units outside the W2/W8 projection are not scheduled.
- **No implicit baseline**: the selector emits only units matched by path patterns, semantic rules, or the core import-graph closure. An empty selection requires verified oracle evidence (ADR-0017 Amendment A1/A2). The former "L0 runs alone and skips L1/L2" rule is retired with the grid claim.

---

## 4. 결정적 스케줄링 불변식 (Deterministic Scheduling Invariant)

### 4.1 불변식 선언

> **SelectedWorkUnits(Commit) = DependencyClosure(Change, ContractGraph)**

동일한 커밋 + 동일한 ContractGraph + 동일한 변경 집합 Δ → **동일한 Work Unit 선택**. 인간 판단(judgment) 없이, 결정적 알고리즘만으로 선택이 산출된다.

형식적으로:

```
SelectedWorkUnits(C) ≡ { U | closure(Δ_C) ∩ inputClosure(U) ≠ ∅ ∧ tier(U) ≤ Tier(C) }
```

여기서:
- `C` = 커밋 (base + head + repo state)
- `Δ_C` = C의 변경 집합 (git diff에서 결정적 산출)
- `closure(Δ_C)` = Δ_C의 전이적 종속성 폐쇄 (§3.1 추적 체인)
- `inputClosure(U)` = Work Unit U의 입력 폐쇄 (§2.1)
- `tier(U)` = Work Unit U의 등급 (L0/L1/L2, §3)
- `Tier(C)` = 커밋 C에 적용할 최대 등급 (L0/L1/L2, §5 스케줄링 정책에 의해 결정)

### 4.2 결정성 보장 조건

1. **Change Fingerprint**: `impact_closure_selector.nim` §6의 `computeFingerprint`는 변경 파일의 `(path, blobHash)` 쌍을 정렬하여 SHA256을 산출. 동일한 변경 → 동일한 지문.
2. **ContractGraph**: P2 계약 §2.1의 W1–W11 입력 폐쇄 정의 + §3 종속성 폐쇄 규칙이 유일한 참조 (원 anchor `docs/spec/incremental_ci_contract.md`는 CI=0 cutover, 2026-09-20로 삭제 — ADR-0017이 참조본). W1–W11 입력 폐쇄 값(`pathPatterns`)의 편집 권위: `src/gate/proof_unit_catalog.nim` (2026-09-23).
3. **TierPolicy**: `Tier(C)`는 CI 트리거 유형(PR vs release — push-to-main는 2026-09-29 트리거 폐기, ADR-0025 Amendment B)에 의해 결정되며, 이 문서 §5에서 정의. 동일 트리거 유형 → 동일 TierPolicy.
4. **정렬(Deterministic Ordering)**: `impact_closure_selector.nim` §7 `mapToWorkUnits`는 결과를 `unit.id` 기준 정렬(`result.sort(proc(a, b: AffectedUnit): int = cmp(a.unit.id, b.unit.id))`). 동일 입력 → 동일 순서.

### 4.3 비극장적(non-theater) 요구사항

- `SelectedWorkUnits(C)`는 **vacuous하지 않다** — `closure(Δ) ∩ inputClosure(U)`는 구체적인 파일/모듈 집합의 교차이다.
- Skip은 `affected(U, Δ) == false`가 **provably**일 때만 허용된다(§0.9b triple-closure 검증 대상).
- "아마 영향을 받지 않았을 것이다"와 같은 판단은 허용되지 않는다.

---

## 5. 스케줄링 정책 (Tier Assignment by Trigger)

| CI 트리거 | Tier(C) | SelectedWorkUnits | 정당화 |
|---|---|---|---|
| **PR branch push** (small change) | L0 | selector-selected L0-class units only (no implicit L0 baseline) | selection classification; the current CI runs its normal PR pipeline |
| **PR branch push** (general change) | L1 | `SelectedWorkUnits(Commit)` from `DependencyClosure(Δ, ContractGraph)` | default selection for development iteration |
| ~~Push to main / merge-to-main (main 착지)~~ **트리거 폐기 (2026-09-29, ADR-0025 Amendment B)** | — (main 착지 Actions 실행 0) | 의무는 candidate(PR 게이트)가 승계: `provenRequired(Δ)`는 게이트 런에서 실행, 판정 **UNCERTAIN → L2 전체**; 머지 시 씨딩만 = workflow_run `ci-cache-publisher`(가속) | 머지 = 순수 GitHub 네이티브 ref 이동. (기존 문언: L1 provenRequired · L2 fallback — ADR-0017 Amendment A1) |
| **Release dispatch (release-ship dispatch)** | L2 | all operational pipeline jobs on the current `.github/workflows/runner-pool-acceptance.yml` workflow (W2<->ci-bootstrap, W8<->gateway-shard projection; catalog-only W units are not scheduled) | release boundary requires full operational L2 **mandatory (no exception)** (ADR-0024 decision #15 -- A1.3 supersede, tag push trigger removed) |
| **Manual `ax prove --full`** | L2 | 전체 파이프라인 | 명시적 전체 실행 요청 |

### 5.1 Tier(C) 결정 규칙

`Tier(C)`는 `impact_closure_selector.nim`이 아닌 **CI 워크플로 수준**에서 결정되었으려 했다 (원 정의처 `.github/workflows/ci.yml` — CI=0 cutover, 2026-09-20로 삭제됨; CI wiring은 아키텍트 승인 제안에 의해 연기된 뒤 종료). 이 문서에서는 Tier(C)의 결정 규칙만 정의한다:

1. PR branch non-normative docs change → selector classification L0 (selected units only)
2. PR branch general change → selector selection under L1 classification
3. Push to main / merge-to-main (main 착지) → **2026-09-29 트리거 폐기(ADR-0025 Amendment B): main 착지 Actions 실행 0** — `provenRequired(Δ)` 의무는 candidate(PR 게이트)가 승계 실행 (기존: ADR-0017 Amendment A1 A1.2).
   `docs/spec/` normative 문서 변경 등 G4 갭 영향은 conservative over-approximation으로 처리하며,
   판정이 **UNCERTAIN이면 Tier(C) = L2 전체**로 fail-closed.
4. Release dispatch (release-ship dispatch, before tag creation -- v* tag push trigger path is retired by ADR-0024) -> L2: full operational pipeline (must run, no exception -- ADR-0024 decision #15; A1.3 supersede)
5. `ax prove --full` CLI flag → L2

---

## 6. Impact Closure Selector의 L1 피딩

### 6.1 역할

`tools/ci/impact_closure_selector.nim`은 L1 스케줄링의 **결정적 엔진**이다. 이 도구는:

1. `git diff --name-status base..head`로 변경 파일 목록을 취득 (§5, `getChangedFiles`)
2. 각 변경 파일에 대해 `pathPatterns` 기반 직접 매칭 + `semanticRules` 기반 의미적 매칭을 수행 (§7 `mapToWorkUnits`)
3. `computeFingerprint`로 변경 지문을 결정적으로 산출 (§6, SHA256 of sorted `path blobHash` lines)
4. 영향받는 Work Unit 목록을 정렬하여 출력 (§7, `result.sort` by `unit.id`)
5. `ShadowReport` JSON으로 출력 (§9 `reportToJson`)

### 6.2 L1 선택 알고리즘

```
Input:  base ref, head ref, ContractGraph (W1–W11 inputClosure + semanticRules)
Output: AffectedUnit[] (정렬, 결정적)

Algorithm:
  1. changedFiles ← git diff --name-status base..head
  2. fingerprint ← SHA256(sorted(changedFiles × blobHash))
  3. For each WorkUnit U in catalog:
       a. Direct match: any changed file matches U.pathPatterns → AFFECTED
       b. Semantic rule: U.semanticRules triggers on changed file set → AFFECTED
       c. Transitive closure: core import graph BFS → AFFECTED
       d. Conservative over-approximation (§3.2): unknown → broader unit AFFECTED
  4. Sort selected units by unit.id
  5. Return AffectedUnit[]
```

### 6.3 L1에서 L0으로의 연계

The selector has no implicit L0 baseline. It emits only units matched by path patterns, semantic rules, or the core import-graph closure; an empty selection is admitted only with verified oracle evidence (ADR-0017 Amendment A2 / ADR-0025 Amendment C). In the operational projection only W2 and W8 execute.

### 6.4 한계 (documented in source)

`impact_closure_selector.nim`의 주석(라인 16–22)에서 문서화된 한계:

- `import_graph.nim`을 import할 수 없음 (checksums/sha2 의존성 갭) → core transitive-dependency resolution은 inline BFS로 재구현
- W9(ci-lake-build) duration이 UNKNOWN → 비용 합계에서 제외
- G4 (normative doc → cache-key invalidation) 미연결 → conservative over-approximation 적용
- Makefile 보편적 인보크 과대추정 → W1–W9를 과도하게 claim할 수 있음

---

## Amendment (2026-12-19): Retirement of the unexecuted W-grid and L0 always-run claims (DEBT#466, DEBT#469 resolved)

> This amendment supersedes the 2026-09-30 inconsistency record. It does not merely record a contract-versus-execution gap; it retires the non-operational claims and aligns the contract with the operational pipeline.

1. **Operational full L2**: release dispatch executes the current `.github/workflows/runner-pool-acceptance.yml` operational pipeline (jobs `sl09-scope`, `select`, `ci-bootstrap`, `candidate-build-arm`, `gateway-shard`, `gateway-identity-gate`, `proof-reconcile`, `executed-jobs`). The catalog projection is W2<->`ci-bootstrap` and W8<->`gateway-shard`; `requiredForFullCertification` is true exactly for W2 and W8 in `src/gate/proof_unit_catalog.nim`.
2. **Grid retirement**: the former W1-W11 grid execution claim is retired. Catalog units outside the W2/W8 projection remain input-closure metadata for the impact selector and are not scheduled by the current CI. No future-grid promise is part of the contract.
3. **L0 retirement**: L0-class units have no implicit "always executes" guarantee. Every unit is selected by the deterministic impact rules; the selector emits no baseline, and an empty selection requires verified oracle evidence. L0 is a selection classification label only.
4. **Mechanical guards**: `proof_unit_consistency_gate` requires `requiredForFullCertification` to equal the {W2, W8} operational projection; `proof_reconcile_gate` keeps the W2/W8 job-name projection invariant.

---

## 7. CI Wiring 연기 (Deferred — CI=0 종료, 2026-09-20)

`.github/workflows/ci.yml`은 과거 §-1에 의해 **불변(immutable)**이었고, CI wiring은 아키텍트 승인 제안(proposal)을 기다렸다. **CI=0 cutover(2026-09-20)로 워크플로가 전부 제거되어 해당 wiring 경로는 종료됨.** 이 문서는 **설계 문서만** 제공하며, 실제 CI 파이프라인에 Tier(C)와 impact-closure selector를 연결하는 것은 별도의 아키텍트 승인 프로세스를 거쳐야 했다.

### 7.1 연기 항목

| 항목 | 상태 | 참조 |
|---|---|---|
| CI 워크플로에 Tier(C) 스케줄링 통합 | **종료** — CI=0 cutover, 2026-09-20 (워크플로 제거) | `.github/workflows/ci.yml` (§-1 불변 → 삭제됨) |
| `impact_closure_selector.nim`을 CI job에 연결 | **종료** — CI=0 cutover, 2026-09-20 | `tools/ci/impact_closure_selector.nim` |
| Per-step cache key wiring (G4, G8) | P3로 연기 | P2 계약 §7 (원 anchor `docs/spec/incremental_ci_contract.md`는 CI=0 cutover로 삭제, ADR-0017 참조본) |
| `ci-lake-build`(W9) duration 측정 | G1 갭, 독립 측정 필요 | `docs/reports/ci_observed_dag_p1_2026-08-28.md` §4 |

---

## 8. 참고 문헌

- P2 계약 SSOT (Work Unit 모델, 불변식, 종속성 폐쇄 규칙) — 원 anchor `docs/spec/incremental_ci_contract.md`는 CI=0 cutover, 2026-09-20로 삭제, 보존된 ADR-0017이 P2 계약 참조본.
- `docs/reports/ci_observed_dag_p1_2026-08-28.md` — 관찰된 CI DAG (W1–W11 + G1/G2/G4/G6/G7 provenance).
- `docs/reports/ci_avoidable_work_matrix_p1_2026-08-28.md` — Δ×work-unit 행렬 + §5.3 cache-key wiring 요구사항.
- `tools/ci/impact_closure_selector.nim` — L1 impact-closure selector 구현 (P3 shadow mode).
- `src/gate/proof_unit_catalog.nim` — W1–W11 catalog SSOT (id/name/pathPatterns/duration/tier, 2026-09-23 cutover).
- `src/verification/obligation/identity.nim` — `CanonicalExecutionBundle`, `ExecutionContract`, `ExecutionIdentity`.
- `.github/workflows/ci.yml` — CI 파이프라인 정의 (CI=0 cutover, 2026-09-20로 삭제됨).
- `docs/spec/productization_contract.md` — v1 제품 계약 (CI 플랫폼 자체는 non-goal).

---

*작성일: 2026-08-28. P3 증분 CI 등급 & 스케줄링 normatvie 사양. 모든 Work Unit, 등급, 불변식은 P1/P2 보고서에 기반하며 UNKNOWN 항목은 정직하게 미기재됨. CI wiring은 아키텍트 승인 제안에 의해 연기됨.*
