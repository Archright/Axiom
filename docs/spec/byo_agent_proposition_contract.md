# BYO Agent Proposition Contract — `ax prove --proposals` (고객 AI 에이전트 명제 입력 계약)

> **Status**: Committed contract — BYO Agent intake 표면의 표준 입력 계약 (§0.12 계약 선행 — 구현은 병렬 workstream에서 착지; 본 문서가 그 PR의 계약 정본이다)
> **Created**: 2026-11-02
> **Revised**: 2026-11-03 — Phase 5.1: 스키마 v2 (`id` 필수·유일, lane/claim 2형태, 경계값 상수), 명제별 `INCAPABLE` capability 축과 두 축 상태 모델(§3), 문서 거절 4종 폐쇄 집합(§6 — `UNSUPPORTED_SPEC_ID` 은퇴), `display.propositions[]` rollup(§3), 전명제 INCAPABLE exit 0 정직 완료(§8), `ax capability` disclosure 표면(§11) (구현 workstream `work/byoa-phase5-incapable`)
> **Revised**: 2026-12-09 - Section 8 exit authority correction: all-INCAPABLE and empty/unresolved runs are canonical `INCONCLUSIVE`; `ax prove` exits 1. The 2026-11-03 "exit 0 honest completion" wording is superseded as a historical record.
> **AGENTS.md 참조**: §0.12 (제품 계약 선행 · 수직 슬라이스), §0.3 (신뢰 경계), §0.5 (문서 우선), §0.9 (극장 금지), §2.3 (per-output authority), §2.4 (자격 증명 권한), §5 (SSOT 위치)
> **Related**: [upstream_reporting_contract.md](./upstream_reporting_contract.md) (`ax report --upstream` — 보고 계약·receipt SSOT `data/upstream_reports/`), [bug_verdict_glossary.md](./bug_verdict_glossary.md) (§2.2 정준 발견 모델 — `BUG_FOUND`/`BUG_SUSPECTED`/귀속 Unknown), [productization_contract.md](./productization_contract.md) §11 (upstream reporting 표면 — 본 intake의 입력단 확장), [legislator_llm_only_policy.md](./legislator_llm_only_policy.md) (§3 범위 — 고객 외부 에이전트 비적용), [authority_contract.md](./authority_contract.md) §2 (verdict authority)

---

## 1. 성격·목적 — 입력 채널 추가다, 보증 광역화가 아니다

고객이 자신의 AI 에이전트로 명제(proposition)를 제출하면 Axiom이 그 명제를 기존 판정·보고 체인(발견→재현→판정→보고)으로 검증하는 **표준 입력 계약**이다. 본 계약은 새로운 보증을 만들지 않는다 — 기존 검증 레인이 소비할 수 있는 형태로 외부 명제를 **주입하는 입력 채널**만 정의한다(non-goal 보존: `productization_contract.md` §1 — broad AI-code verification guarantee는 v1 non-goal).

- **Agent Adoption ≠ Proposition Adoption (HARD RULE)**: Agent Adoption(고객이 자신의 AI 에이전트를 선택·실행하는 행위)과 Proposition Adoption(명제의 공식 약속화 — 인간 `soExplicit` 채택)은 **분리된 권한 행위**다. 에이전트 채택이 명제 채택을 의미하지 **않는다** — 에이전트가 서술한 기대는 채택된 요구가 아니며, `requirementSourceStatus`를 변화시키지 않는다(bug_verdict_glossary.md §2.4a 비소급 규칙의 BYO 확장).
- **표면**: `ax prove --proposals <file>` — 새 커맨드가 아니라 `ax prove`의 플래그 표면 확장이다. 구현은 병렬 PR(`work/byoa-phase1-intake`)에서 착지하며, 본 문서가 그 구현의 계약 정본이다. 구현 착지 전까지 본 표면은 **문서화된 계약**이지 관측된 동작이 아니다(fail-closed — 관측 없는 PASS 주장 금지).
- **권한 분리 불변**: `ax prove`는 외부 쓰기가 0이며(로컬 검증·증거 산출만), 이슈 생성의 유일한 외부 쓰기 표면은 `ax report --upstream`이다(`gh` 서브프로세스, upstream_reporting_contract.md §2). BYO 흐름은 이 권위 구조를 변경하지 않는다.

## 2. 스키마 — proposals JSON (v2)

에이전트는 아래 스키마의 단일 JSON 문서로 명제를 제출한다. `schema_version: 2`는 본 계약(Phase 5.1)이 정의하는 유일한 버전이다 — 다른 값은 `BAD_SCHEMA` 거절이다. 명제는 두 형태 중 **정확히 하나**다: **lane-form**(커밋된 카탈로그의 `specId` 참조) 또는 **claim-form**(자유 서술 `logic` + `expression`) — 양쪽을 동시에 선언하거나 어느 쪽도 선언하지 않으면 `BAD_SCHEMA`다.

```json
{
  "schema_version": 2,
  "subject": { "repository": "<owner/repo 클레임>", "commit": "<40-hex 클레임>" },
  "agent": { "id": "<선언>", "version": "<선언>" },
  "propositions": [
    { "id": "<문서 내 유일 식별자>", "target": "<module::symbol>",
      "specId": "<카탈로그 specId>",
      "source_location": { "file": "<path>", "line": 0 },
      "explanation": "<자연어 — 증거 아님>" },
    { "id": "<문서 내 유일 식별자>", "target": "<module::symbol>",
      "logic": "<선언 논리 이름>", "expression": "<논리식 서술>" }
  ]
}
```

| 필드 | 의미 | 신뢰 지위 |
|---|---|---|
| `subject.repository` | 검증 대상 저장소의 `owner/repo` | **클레임** — 권위 아님(§5) |
| `subject.commit` | 검증 대상 커밋 (40-hex) | **클레임** — 권위 아님(§5) |
| `agent.id` / `agent.version` | 제출 에이전트의 선언 식별 | **선언 정보(미인증)** — 검증 판정 입력 아님 |
| `propositions[].id` | 문서 내 **유일** 명제 식별자 (필수) | rollup·추적의 키 — 명제별 `INCAPABLE` 사유가 이 id로 귀결된다(§3) |
| `propositions[].target` | `<module::symbol>` — 명제 적용 대상 (필수) | 런의 단일 `--target`으로 투영 — 서로 다른 target 혼재는 `MULTIPLE_TARGETS` 거절(§3·§6) |
| `propositions[].specId` | lane-form 페이로드 — 카탈로그 specId 참조 | 스키마 계층은 비어있지 않은 문자열만 요구한다(자유 형식); 카탈로그 해석은 intake resolution이 수행하며 미해석 specId는 문서 거절이 아니라 그 명제의 `INCAPABLE{UNKNOWN_SPEC}`다(§3) |
| `propositions[].logic` / `.expression` | claim-form 페이로드 | **v1 미검증 (HARD RULE)** — 내용은 v1에서 해석되지 않으며 `INCAPABLE{UNSUPPORTED_LOGIC}`으로 정직 기록된다(§3·§13) |
| `propositions[].source_location` | 대상 소스 위치 (파일·행 — 선택) | 카탈로그 spec의 파라미터 |
| `propositions[].explanation` | 자연어 설명 (선택) | **증거로 취급 금지 (HARD RULE)** — 인간 가독 맥락 전용; 판정·증거·receipt 어디에도 증거 필드로 진입하지 않는다 |

**경계값 (닫힌 상수 — 위반 = `BAD_SCHEMA`)**: 문서 전체 ≤ 262,144 bytes · `propositions` ≤ 32항목 · `id` ≤ 128자 · `logic` ≤ 128자 · `expression` ≤ 4096자. 빈 `propositions` 배열은 경계 위반이 아니라 `NO_PROPOSALS` 거절이다(§6).

## 3. 명제 규칙 — 3계층 능력 모델과 두 축 상태 (HARD RULE)

- **lane-form — 카탈로그 참조·파라미터화 전용**: `specId` 명제는 커밋된 카탈로그(config/spec)의 spec을 참조하고 `target`·`source_location`으로 파라미터화한다. 외부 명제의 해석은 기존과 동일하게 커밋된 카탈로그 문서의 **런타임 오버레이 설치** 경로다(`$AXIOM_STATE_DIR/specs/` — 사용자 `soExplicit` 채택 선례; intake는 주체 저장소를 절대 쓰지 않는다, §7).
- **claim-form — 선언은 수용, v1 검증 없음 (HARD RULE)**: `logic`+`expression` 자유 서술 명제는 스키마상 수용되지만 v1에 어떤 논리 파서·검증 레인도 존재하지 않는다 — 그 내용은 검증되지 않으며 `INCAPABLE{UNSUPPORTED_LOGIC}` 사실로 정직 기록된다. 새 명제의 공식 약속화는 여전히 기존 `soExplicit` 채택 경로 — **인간이 오버레이를 커밋하는 행위** — 만이 수행한다(§1 Proposition Adoption — claim-form은 채택 경로가 아니다).
- **3계층 능력 모델**: 제출된 명제는 다음 세 계층 중 하나로 귀결된다 —
  1. **INPUT_REJECTED** (문서 거절 — exit 3): §6의 4종 폐쇄 집합. 어떤 명제도 검증되지 않는다.
  2. **INCAPABLE** (명제별 능력 부재 — **런 계속**): 사유 폐쇄 집합 `UNKNOWN_SPEC` (specId가 카탈로그에서 해석 불가 — intake 결정) · `UNSUPPORTED_LOGIC` (claim-form — intake 결정) · `LANE_NOT_EQUIPPED` (카탈로그 해석 가능하나 엔진 레인 미장착 — dispatch 결정, 채택 기록 `adoptedSpecRefs`에 해당 specId 부재). INCAPABLE 명제는 레인에 선택되지 않고(`attempted=false`) 검증을 수행하지 않는다 — 이슈 생성·upstream 보고 대상도 아니다(§11 A11).
  3. **CAPABLE** (검증 수행): dispatch winner가 존재하는 lane-form 명제 — 기존 검증 레인이 소비하고 verdict를 투영한다.
- **두 축 상태 모델 (two-axis state model)**: 명제 상태는 서로 독립인 두 축이다 — **capability 축** (`CAPABLE | INCAPABLE` + INCAPABLE 사유)과 **verification 축** (`attempted` + `verdict`). 기계 판정 어휘는 무변경이다 — `verdict`는 bug_verdict_glossary.md §2.2의 기존 3-value 그대로이며 `INCAPABLE`은 새 판정 값이 **아니다**. rollup은 report `display.propositions[]`(스키마 `proposition-rollup-v1`)에 투영된다: `{id, capability{status, reason(INCAPABLE일 때만)}, verification{attempted, verdict}}` — `verdict`는 `attempted=false`일 때 JSON null이다. rollup 키는 rollup이 비어 있지 않을 때만 emit된다 — 명제 없는 런의 `display`는 v3 형태 그대로다.
- **VS-2 flip recipe와 INCAPABLE의 지위**: 엔진 레인 장착은 VS-2 주체 레지스트리 rotation flip(`docs/design/vs2_external_subject_registry_spec_2026-10-24.md`)으로 확장된다 — `INCAPABLE`은 flip 전의 **정직한 사전 상태**다: 사유가 명제별로 기록되므로 레인 장착 후 동일 명제는 `CAPABLE`로 전이되어 재검증될 수 있다. INCAPABLE 런을 실패·거절로 전환하는 것은 이 전이 경로를 막는 위장이다(§0.9).
- **MULTIPLE_TARGETS — v1 PROVISIONAL 배포 제한**: 한 prove 런은 하나의 distinct target만 소비한다(엔진 `--target` 스칼라·dispatch 레인의 단일 대상 라우팅). 서로 다른 target을 섞은 문서는 `MULTIPLE_TARGETS`(§6)로 거절되며, target별 분할 제출이 v1 사용법이다. 명제별 target 라우팅은 장기 방향이며 **미래 계약 개정으로만** 착지한다 — 본 문서는 그것을 약속하지 않는다(§13).
- **명제 채택 상태는 무변경이다**: BYO 흐름은 `requirementSourceStatus`를 절대 승격시키지 않는다 — `recordedBinding`은 오직 주체 저장소 자신의 기록으로만 성립한다(bug_verdict_glossary.md §2.4a).

## 4. 판정·보고 의미 무변경 (HARD RULE)

- **기존 계약 무변경**: 판정 어휘와 귀속 규칙은 bug_verdict_glossary.md §2.2 판정표 그대로다 — `BUG_FOUND ⟺ DISPROVED ∧ recordedBinding`(인간 채택). BYO 명제의 반증이 자동으로 `BUG_FOUND`가 되는 경로는 없다.
- **채택 없는 반증 = `BUG_SUSPECTED`**: 보고 가능하며, grounds 기록 `requirementSourceStatus = unrecorded`("탐색했으나 발견하지 못함"의 확정 기록)가 **필요**하다. grounds 기록 없이는 귀속이 Unknown이며 **보고할 수 없다**(upstream_reporting_contract.md §11 — UNKNOWN은 보고하지 않는다).
- **exit 어휘 무변경**: `ax prove`의 exit 0/1/2/3/4 = SUCCESS/VERIFICATION_FAILURE/INTERNAL_ERROR/INVALID_INPUT/NOT_CURRENT 5-state 계약(`productization_contract.md` v1 CLI Exit-State)은 그대로 소비된다 — 본 계약은 그 위의 workflow 래퍼 전이만 정의한다(§8).
- **receipt SSOT 무변경**: 보고 결과의 정본은 `data/upstream_reports/<findingKey>.json`(upstream_reporting_contract.md §10)이며, BYO 흐름의 receipt도 동일 SSOT에 기록된다.

## 5. 신뢰 경계 — 에이전트 JSON은 클레임이지 권위가 아니다

| 대상 | 에이전트 JSON의 지위 | 권위 출처 (authority) |
|---|---|---|
| `subject.repository` (slug) | **클레임** | workflow env `AXIOM_SUBJECT_REPOSITORY` — `github.context`에서 유래 |
| `subject.commit` (40-hex) | **클레임** | workflow env `AXIOM_SUBJECT_COMMIT` — `github.context`에서 유래 |
| `agent.id` / `agent.version` | 선언 정보(미인증) | 권위 없음 — 검증 판정·귀속·보고 대상 아님 |
| `explanation` | 자연어 서술 | 권위 없음 — 증거로 취급 금지(§2) |

- **불일치 → `INPUT_REJECTED` (exit 3)**: 클레임(`subject.*`)과 권위(workflow env)가 어느 하나라도 불일치하면 런은 입력 거절로 종료한다. 에이전트가 조작한 slug/commit으로 검증 주체를 바꿀 수 없다 — 검증 대상의 신원은 workflow 환경(GitHub)이 선언한다(AGENTS.md §0.3 신뢰 경계).
- **`agent.id`는 미인증 선언이다**: 에이전트 식별은 감사 참고용 선언이지 인증 주체가 아니며, 어떤 권한 부여·귀속·보고 표기의 근거가 되지 않는다.
- **`explanation`은 증거가 아니다**: 반증의 증거는 엔진이 생산한 기계 증거(반례 quartet·공용 4요소, bug_verdict_glossary.md §2.2)뿐이다 — `explanation`은 이슈 본문의 인간 맥락으로만 소비될 수 있고 evidenceDigest·receipt 증거 필드에 진입하지 않는다.

## 6. 입력 검증 — fail-closed, exit 3 (HARD RULE)

검증 실행 전에 입력을 거절하는 사유는 다음 4종으로 닫혀 있으며, 모두 exit 3(INVALID_INPUT)이다:

| 거절 사유 | 조건 |
|---|---|
| `BAD_SCHEMA` | 스키마 위반 — `schema_version` 미일치, 필수 필드 결손/형 불일치, 40-hex 커밋 위반, `id` 결손·중복·길이 초과, lane/claim 형태 위반, 경계값 초과(§2) 등 |
| `NO_PROPOSALS` | `propositions`가 비어 있음 — **빈 명제 세트는 절대 PASS가 아니다** |
| `SUBJECT_MISMATCH` | `subject.*` 클레임이 workflow env 권위와 불일치(§5) |
| `MULTIPLE_TARGETS` | 명제들이 서로 다른 target을 선언 — 한 런 하나의 target(§3) |

- **`UNSUPPORTED_SPEC_ID` 은퇴 (Phase 5.1)**: 구 v1의 거절 사유 `UNSUPPORTED_SPEC_ID`(카탈로그 미해석 specId)는 문서 거절에서 **제거**되었다 — 미해석 specId는 이제 그 명제만의 `INCAPABLE{UNKNOWN_SPEC}`(§3)로 귀결되고 나머지 명제는 계속 검증된다. 문서 거절(INPUT_REJECTED)과 명제별 능력 부재(INCAPABLE)는 계층이 다르다 — 전자는 런을 끝내고 후자는 런을 계속시킨다.
- **fail-closed**: 어느 거절 사유도 이슈 생성·보고·state 기록 없이 종료한다 — 거절된 입력은 검증 주장을 만들지 못한다(§0.9 — 확인 없는 통과 표기 금지).
- **빈 명제 절대 PASS 금지 (HARD RULE)**: `propositions`가 비어 있으면 성공(0)이 아닌 `NO_PROPOSALS`(exit 3)로 거절한다 — "제출된 것이 없음"은 "아무것도 반증되지 않음"의 증거가 아니다(bug_verdict_glossary.md §3 — 반례 미발견 ≠ 안전의 입력단 대응물).

## 7. Zero-Footprint — 명제 파일·state는 주체 트리 밖에 둔다

- **주체 트리 무변경 (불변)**: 명제 파일(proposals JSON)과 Axiom state는 검증 대상 주체 트리 **밖**에 존재한다. 런 전후 주체 소스는 바이트 동일이어야 한다 — 모듈 sha256 pre/post 일치, `git -C <subject> status --porcelain` 상시 공백(upstream_reporting_contract.md §3과 동일 계약).
- **산출물 위치**: 명제 파일은 고객 CI workspace의 주체 checkout 밖 경로에, state는 `AXIOM_STATE_DIR`(주체 밖)에 둔다(productization_contract.md §10.3 — immutable subject / ephemeral execution / state root).

## 8. exit 전이 계약 — workflow 래퍼 (HARD RULE)

workflow 래퍼는 `ax prove --proposals`의 exit code를 다음과 같이 전이한다:

| `ax prove` exit | 래퍼 해석 | 전이 |
|---|---|---|
| `0` | canonical `PASS` - `runOutcome.verdict = PASS` (PROVEN/REUSED/NO_OBLIGATION). This does not mean "all propositions verified". | Normal pass-through - only `PASS` exits 0; consumers also read the capability/verification axes in state and Summary. |
| `1` | canonical `FAIL`/`BLOCKED`/`INCONCLUSIVE` - **a verification result**. All-INCAPABLE and empty/unresolved runs are included. | **Normal pass-through and reporting continue** - a verification failure is not converted into workflow failure. The verdict is a result, not an error, and the reporting chain must consume it. |
| `2` | canonical refusal / engine-internal — 실패 | 실패 (§3 varint WP4-e 선례). Phase 5.1 — **레인 미장착 명제는 exit 2가 아니다**: 그 명제는 `INCAPABLE{LANE_NOT_EQUIPPED}`로 귀결되고 런은 계속된다(§3) — BYO 흐름에서 관측되는 exit 2는 계약 밖 실행 실패(5-state INTERNAL_ERROR bucket)다 |
| `3` | `INPUT_REJECTED` — 실패 | 실패 (§6 4종 폐쇄 집합) |
| 기타 | 실행 오류 | 실패 — 5-state 계약 밖 신호 포함(signal = out-of-contract failure) |

- **최종 workflow 상태는 보고 완료 후 결정된다**: 보고 단계(`ax report --upstream`)는 exit 1 이후에도 실행되어야 하며(needs/status check function — §12 status check functions 참조), workflow의 최종 상태 판정은 보고 시도가 완료된 뒤에 내린다 — exit 1이 보고를 우회시키지 않는다.
- **exit 0 is not "all propositions proven" (first selftest defect record, 2026-11-02)**: At that time, the base 5-state exit 0 meant "run completed", and a unit verdict (`propositionVerdict`) of `UNKNOWN` still passed with exit 0. The first selftest run 41469574000 produced exactly this state and a workflow conclusion of success (replay dependency unresolved -> UNKNOWN -> exit 0 - a green without a verdict, §0.9). After the exit-authority correction, only canonical `PASS` exits 0; `UNKNOWN`/`INCONCLUSIVE` exit 1. The selftest now mechanically rejects a green without a verdict (§11 A9; fix record `docs/evidence/byo_agent_phase3_selftest_deps_fix_2026-11-03.md`).
- **All-INCAPABLE and empty/unresolved runs exit 1 (canonical INCONCLUSIVE)**: When every proposition is INCAPABLE, the report/state persists only the `display.propositions[]` rollup with no unit block; `runOutcome.verdict` is `INCONCLUSIVE` and `ax prove` returns exit 1. This is not a process/input error but the verification result "verification success was not established" (productization_contract.md §v1 CLI Exit-State). The workflow wrapper still runs the reporting step (`ax report --upstream`) after exit 1 and decides the final workflow state from the canonical verdict after reporting - it does not turn `INCONCLUSIVE` into green/success. **Program execution success does not equal verification success (HARD RULE)**: INCAPABLE propositions were not verified (`attempted=false`) - consumers must read the capability axis of the rollup, and must not read a verified=0 result as "the subject is safe" (§3).

## 9. 실행 구조 — 2-Job, Minimum Trust Slice (HARD RULE)

BYO 흐름의 workflow는 두 Job으로 분리되며, 권한은 최소로 쪼개진다:

| | Job 1 — Customer Agent | Job 2 — Axiom |
|---|---|---|
| 권한 | `contents: read` | `contents: read` + `issues: write` |
| 수행 | 에이전트 실행 → proposals JSON artifact 생산 | Axiom을 pinned 전체 SHA에서 자체 빌드 → 명제 검증(§6) → `ax prove --proposals` → `ax report --upstream` |
| AI API 키 | **이 Job에만 존재한다** | 없다 — Axiom은 LLM을 호출하지 않는다 |
| 자격 증명 | GitHub 토큰 불필요(읽기) | `GH_TOKEN`은 **보고 step에만** 주입한다(§12 gh 환경변수) |
| 산출 | proposals JSON artifact **만** | 검증 결과·receipt(`data/upstream_reports/`) |
| 재생 의존성 | — | pinned `replay-dep-pins` 체크아웃 → `AXIOM_REPLAY_DEP_PATHS`(엔진 재생 설계 (b)) |

- **Job 1의 산출 경계**: Job 1은 proposals JSON artifact만 생산한다 — 바이너리·state 생성 금지.
- **오염 artifact 방지 (HARD RULE)**: Job 1이 산출한 **실행 파일을 권한 Job(Job 2)에서 실행하는 것을 금지한다** — Job 2가 실행하는 Axiom 바이너리는 Job 2 자신이 pinned 전체 SHA에서 빌드한 것만이다. 고객 에이전트 환경의 산출물은 데이터로만 Job 2에 들어간다(스키마 검증 §6이 진입 게이트다).
- **권한 근거**: job-level permissions 최소화(`contents: read` 기본, 이슈 생성에 필요한 `issues: write`는 Job 2에 한정) — §12 job-level permissions 참조. 보고는 `gh` 서브프로세스로만 수행되며(AGENTS.md §2.4·upstream_reporting_contract.md §2), `GH_TOKEN`/`GITHUB_TOKEN` 환경변수는 gh의 공식 네이티브 인증 경로로 승인된다(§12).
- **판정 요약 투영**: 래퍼의 검증·보고 결과 요약은 `GITHUB_STEP_SUMMARY`로 기록할 수 있다(§12) — 이는 표시 계층 투영이지 판정·receipt의 SSOT가 아니다(receipt SSOT 불변, §4).
- **주체 재생 의존성 프로비저닝 (2026-11-03, 첫 selftest 결함의 수정)**: ce-replay가 주체 재생 컴파일에 필요한 의존성 스택(`D2AgentSubjectDepPackages` — serialization·faststreams·stew·results)은 러너의 nimble store가 비어 있으면 fail-closed `UNKNOWN`로 판정 불능이 된다. reusable workflow의 `replay-dep-pins` 입력은 기본으로 bytesview canonical acceptance 환경이 해석한 4개 커밋(전체 SHA, 로컬 pkgs2 `nimblemeta` vcsRevision에서 유래)을 지정하고, 이를 runner에 체크아웃해 `AXIOM_REPLAY_DEP_PATHS`로 엔진에 전달한다 — 엔진 재생 설계 (b)(verbatim 경로, store 탐색 우회, 내용 결정론). 빈 값을 주면 엔진의 nimble store 탐색(설계 (a))이 그대로 사용된다.

## 10. 배포 형태 (v1) — 소스-설치 POLICY 유지 + probe-실증 3계층 배포 지형

- **v1 distribution contract 무변경**: 소스-설치(`productization_contract.md` §1 Distribution — developer-source install)다. 고객 CI는 Axiom 저장소를 **pinned 전체 SHA**에서 체크아웃·빌드한다(prereqs: Nim 2.2.10+, Lean 4.29+, Z3 4.13+).
- **`AXIOM_READ_TOKEN` (임시 조건)**: Axiom이 **private인 동안** 고객 CI의 checkout을 위해 고객 프로비저닝 read 토큰이 필요하다 — 예외는 호출자가 Archright/Axiom 자신인 same-repo 호출이다(github.token이 호출 저장소에 이미 스코프되므로). 임의 외부 고객에게의 개방은 공개 전환이라는 별도 결정 사항이며 본 계약이 약속하지 않는다(§13).
- **권장 배포 인터페이스 — SHA-pinned reusable workflow**: 고객 워크플로우는 `uses: Archright/Axiom/.github/workflows/<file>@<전체 SHA>` 형태로 Axiom 제공 reusable workflow(`.github/workflows/byo-agent.yml`, workflow_call)를 호출하는 것을 권장한다. ref는 전체 커밋 SHA로 핀한다 — GitHub 공식 문서도 안정성·보안을 위해 commit SHA 사용을 권장한다(§12 reusable workflows). 고객 Job(Job 1)의 권한·시크릿은 이 호출 경계에서 Job 2로 전파되지 않는 최소 세트로 유지된다(§9). 호출된 workflow의 `github.token`은 **호출 저장소 스코프**이며, 호출된 workflow가 호출자보다 넓은 권한으로 승격될 수 없다(GitHub: called workflow는 downgrade만 가능) — 그러므로 보고(issues: write)가 필요한 호출자는 호출 job에 해당 권한을 명시해야 한다.
- **probe-실증 배포 지형 (2026-11-02 — wintrover/axiom-reuse-probe + Archright/axiom-reuse-probe-org, composite action·workflow_call 공통 access 경계)** — 3계층:
  - **(a) 비조직(user-owned) 외부 저장소 — 구조적으로 불가**: private 조직 저장소의 action·reusable workflow는 비조직 소비자에서 해석되지 않는다(`Unable to resolve action … repository not found`, Set up job 단계 실패). 후보 설정 `access_level=user`는 조직 소유 저장소에 대해 API가 **422 Validation Failed**로 거부한다 — 플랫폼이 수용하는 값은 `none | organization | enterprise`뿐이다. 유일한 우회는 **복사형(slim copy) workflow + 개인 PAT**이나, 이는 단일-SSOT 핀 성질을 상실한다(A-layer 캐시 키가 `sha256(action.yml + nimble.lock)`를 내장하므로 복사본은 자체 identity domain으로 재키잉된다) — 권장하지 않는다.
  - **(b) Archright 조직 내 private 저장소 — reusable 사용 가능(현재 `none`으로 폐쇄)**: 세 가지 조건. ① 대상 설정: `PUT /repos/Archright/Axiom/actions/permissions/access -f access_level=organization`(Probe B·Phase 4 배포로 end-to-end 실증; 실험 종료와 함께 `none` 원복 — 2026-11-03 최종 관측 `none`. 재개방은 operator 결정. repo-level 전용 엔드포인트로, org-level 엔드포인트는 존재하지 않음). ② 자격 증명: `GITHUB_TOKEN`은 호출 저장소 스코프이므로 Axiom(private) 체크아웃에는 호출자가 `AXIOM_READ_TOKEN` 시크릿을 명시 전달해야 한다(same-repo 호출 예외는 위 행 참조). ③ 워크스페이스 형태: **워크플로 루트에 Axiom 트리 체크아웃 + 주체 저장소는 하위 디렉터리** — `setup-axiom-toolchain` composite action의 keygen이 CWD 상대 경로(`action.yml`, `nimble.lock`)를 해시하므로 루트가 Axiom 트리여야 한다(Probe A2 keygen fail-closed 실패로 CWD 계약 실증).
  - **(b') 조직 내 공개 저장소도 호출자가 될 수 없다 (2026-11-03 fork 실증)**: org access level(`organization`)은 **private 소비자만** 허용한다. GitHub 공식 문서의 접근성 표는 호출자 `public` → 접근 가능 대상 `public`뿐이며, private 저장소의 actions·reusable workflows는 공개(internal 포함) 저장소에서 사용될 수 없고, org access 수준의 안내 문구도 "Access is allowed only from private repositories"로 명시한다. 실행 증거: 공개 fork 호출자에서 `uses: Archright/Axiom/.github/workflows/byo-agent.yml@<전체 SHA>` 참조 시 workflow dispatch가 **422 "workflow was not found"**로 거부되었다(2026-11-03, fork 시도 후 원상복구). 같은 경계로 (c) 공개 전환 전까지 임의 외부·공개 호출자는 구조적으로 차단된다. Phase 4 고객 환경은 이에 따라 **private 조직 저장소**로 적응 착지했다(실행 증거: `docs/evidence/byo_agent_phase4_customer_deployment_2026-11-03.md`).
  - **(c) 임의 외부 저장소 — Axiom 공개 전환 전제, 명시적 유보**: access_level로 해소되지 않는 계층이다. Axiom 저장소의 공개 전환 자체가 전제이며 이는 **사용자 결정 사항**으로 유보한다 — 에이전트가 결정하지 않는다(§13 NOT a public open-access commitment).
- **same-repo 자가검증 (Phase 3 실증)**: `.github/workflows/byo-agent-selftest.yml`은 (b)의 same-repo 특수 사례다 — `uses: ./.github/workflows/byo-agent.yml` 호출이 **org access level 변경 없이** 작동한다(같은 저장소 호출은 access 경계 밖이므로). reusable workflow 호출은 자체 checkout을 수행하지 않으므로 호출된 workflow가 Axiom·주체 checkout을 모두 직접 수행한다.

## 11. Acceptance (음성 테스트 포함)

| # | 시나리오 | 기대 결과 |
|---|---|---|
| A1 | 명제 반증 — `ax prove` exit 1 후 | **보고가 계속 진행된다** — exit 1이 workflow 실패·보고 생략으로 전환되지 않음(§8) |
| A2 | `subject.repository`/`subject.commit` 조작 제출 | `SUBJECT_MISMATCH` — exit 3, 이슈 생성 없음(§5) |
| A3 | Job 1이 가짜 바이너리를 artifact로 투입 | **실행되지 않는다** — Job 2는 자체 빌드 바이너리만 실행(§9 오염 artifact 방지) |
| A4 | `propositions` 빈 배열 | `NO_PROPOSALS`(exit 3) — 절대 PASS 아님, 이슈 생성 없음(§6) |
| A5 | 반증 ∧ 채택 없음 ∧ grounds 기록 없음 | 귀속 **Unknown** — 보고하지 않는다(§4) |
| A6 | 카탈로그에 해석 불가한 specId | `INCAPABLE{UNKNOWN_SPEC}` — **런 계속**(exit 아님), 이슈 미생성, 해당 명제는 레인에 선택되지 않음(§3 — 구 `UNSUPPORTED_SPEC_ID` exit 3 거절의 대체) |
| A7 | 엔진 레인 미장착 spec (카탈로그 해석 가능) | `INCAPABLE{LANE_NOT_EQUIPPED}` — **런 계속**(exit 아님), 이슈 미생성, 검증 미수행(§3 — 구 canonical refusal exit 2의 대체) |
| A8 | 스크립트로 생성한 propositions fixture | **"BYO 실에이전트 실증"과 별도 기록** — 스크립트 항성 테스트는 실제 에이전트 실증 증거로 계수되지 않는다(§0.9 극장 금지 — 위장 실증 방지) |
| A9 | 재생 의존성 미해결(러너 store 공백·`replay-dep-pins` 누락·핀 오류) | `UNKNOWN` — **절대 PASS 아님** — selftest acceptance job이 exit 1 ∧ DISPROVED ∧ BUG_SUSPECTED를 기계 단언한다(§8 첫 run 기록: 판정 없는 green 폐쇄) |
| A10 | claim-form 명제 (`logic`+`expression`) | 수용되나 v1 검증 없음 — `INCAPABLE{UNSUPPORTED_LOGIC}`, 이슈 미생성, 레인에 선택되지 않음(§3·§13) |
| A11 | INCAPABLE 명제의 upstream 보고 | **없다** — INCAPABLE은 보고 대상이 아니며, reportable 유닛이 없으면 보고 0건; rollup은 state·Summary 투영 전용이다(§3·§4 — receipt SSOT 무변경) |
| A12 | 재현성 | 동일 결과의 4요소 — proposals 문서 sha256(워크플로가 `proposals.sha256`으로 고정) · subject commit · axiom commit · `canonicalRunDigest`(report 정본 키) |
| A13 | `ax capability [--json]` | capability-disclosure surface. Authority is the committed catalog (config/spec) plus the engine dispatch truth (`laneDispatchEquipped`: flipped adapter path or legacy chain arm path, both are dispatch truth and the engine is the SSOT); the output is that projection. Queryable without a subject and without `AXIOM_STATE_DIR`; it never decides a capability, it only discloses one. Each entry separates four concepts as distinct machine-readable fields: `laneFamily` (reusable lane family discriminator derived from `entry.capability`, same closed spelling as `laneClass`), `adapterEquipped` (boolean adapter/dispatch truth from `laneDispatchEquipped`, mirrored by legacy `status` and `laneClass`), `subjectReachable` with `subjectReachableReason` (whether the declared subject symbols are reachable by the verification frontier: `true` when every kind in the optional `subject.symbolKinds` declaration is an executable routine keyword, `false` with reason `subject-symbol-kind-unsupported` when any declared kind is a non-routine keyword the pre-sieve blocks, JSON null when no kind map is declared; an equipped adapter does not imply a reachable subject symbol), and `subjectInstance` (subject-bound instance identity: `specRelPath`, `specId`, `ruleId`, `precedence`, `presence`, plus the declared `subject` fields from `entry.raw`; absent fields are JSON null and are never invented). Top-level `laneFamilies` groups `specRelPath` values by family; per-entry fields and registry order stay authoritative |

Note (A13, ADR-0107 / ADR-0126): the additive disclosure fields separate the
reusable lane family, the adapter/equipped status, the subject reachability, and
the subject-bound instance identity, so no consumer has to conflate them.
`subjectReachable` projects the document's optional `subject.symbolKinds` map
through the closed pre-sieve symbol-kind vocabulary shared with
`src/sieve/sieve_rules.nim`; it never re-codes the pre-sieve rule and never
invents a kind. The command stays a pure projection of the committed catalog
and the engine dispatch truth. Fail-closed behavior is unchanged: an unknown
argument returns `INVALID_INPUT`, and an unavailable catalog returns
`INTERNAL_ERROR`. No subject, no `AXIOM_STATE_DIR`, no authority, and no
capability decision are involved.

## 12. References — GitHub 공식 문서

- **Job-level permissions** (권한 최소화·job 단위 스코핑): [Controlling permissions for GITHUB_TOKEN](https://docs.github.com/en/actions/writing-workflows/choosing-what-your-workflow-does/controlling-permissions-for-github-token)
- **`GITHUB_STEP_SUMMARY`** (job summary 환경 파일): [Workflow commands for GitHub Actions — Adding a job summary](https://docs.github.com/en/actions/writing-workflows/choosing-what-your-workflow-does/workflow-commands-for-github-actions)
- **Reusable workflows — SHA 핀** ("Using the commit SHA is the safest option for stability and security"): [Reuse workflows](https://docs.github.com/en/actions/how-tos/reuse-automations/reuse-workflows)
- **Job status check functions** (`needs`·`if: always()`/`!cancelled()` — 보고 step의 실행 보장): [Evaluate expressions — Status check functions](https://docs.github.com/en/actions/writing-workflows/choosing-what-your-workflow-does/evaluate-expressions-in-workflows-and-actions)
- **`gh` `GH_TOKEN` 환경변수** (gh의 공식 네이티브 인증 경로): [gh environment](https://cli.github.com/manual/gh_help_environment)
- **Actions access — private 저장소 컴포넌트 공유 경계** (probe-실증 지형의 플랫폼 근거 — `none|organization|enterprise` 전용, 비조직 공유 불가): [Managing GitHub Actions settings for a repository](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/enabling-features-for-your-repository/managing-github-actions-settings-for-a-repository#allowing-access-to-components-in-a-private-repository)
- **Reusable workflow 접근성 표** (호출자 `public` → 접근 가능 대상 `public`뿐; §10(b')의 문서 근거): [Reusing workflow configurations — Access to reusable workflows](https://docs.github.com/en/actions/reference/workflows-and-actions/reusing-workflow-configurations#access-to-reusable-workflows)
- **Probe 실험 기록** (3계층 배포 지형의 실행 증거 — 동일 내용이 §10에 반영됨): `wintrover/axiom-reuse-probe` README @ `3fe5185` (Probe A/B 실행·API 422·원복 기록)

## 13. Non-claims

- NOT a broad AI-code verification guarantee — 본 계약은 입력 채널이지 보증 범위 확장이 아니다(`productization_contract.md` §1 non-goal 불변).
- NOT an agent authentication mechanism — `agent.id`는 미인증 선언이며 에이전트 신원 보장을 주장하지 않는다(§5).
- NOT a proposition adoption path — 명제의 공식 약속화는 인간 `soExplicit` 커밋만 수행한다(§1·§3).
- NOT a new external write surface — 외부 쓰기는 여전히 `ax report --upstream`(gh 서브프로세스) 하나다(§1).
- NOT a portable/deterministic AGENT execution guarantee — 고객 에이전트의 실행 환경·재현성은 고객 영역이며 Axiom이 보장하지 않는다.
- NOT a claim-content verification mechanism — claim-form(`logic`+`expression`)의 **내용은 v1에서 검증되지 않는다**; 수용된 선언은 `INCAPABLE{UNSUPPORTED_LOGIC}`으로 정직 기록될 뿐이며, 어떤 증거·판정을 생산하지 않는다(§3).
- NOT a statement about the subject - `INCAPABLE` is an intake/dispatch **fact** that a proposition was not verifiable in this engine version, not a verdict on the quality/safety of the subject code; an all-INCAPABLE run's exit 1 (INCONCLUSIVE) also does not mean "the subject is unsafe" (§8).
- NOT a public open-access commitment — private 동안의 `AXIOM_READ_TOKEN` 요구와 임의 외부 고객 개방은 별도 결정이다(§10).


## 14. Claim-form typed IR capability reasons (2026-12-20)

This amendment supersedes the generic-`UNSUPPORTED_LOGIC` wording in sections
2, 3, 11 and 13 **only for** `logic = "axiom-ir-v1"`. Claim-form remains
capability-only: it does not install an overlay, does not adopt a proposition,
does not run a verification lane, and cannot yield `PROVED` or `DISPROVED`.
The intake retains the input proposition and seeds exactly one `INCAPABLE`
reason for it. Existing lane-form behavior and unknown-logic
`UNSUPPORTED_LOGIC` remain unchanged.

`axiom-ir-v1` expression classes, in classification order:

- A canonical, complete, Bool-typed `IRExpr` using supported operators maps to
  `CLAIM_LANE_NOT_EQUIPPED`: the syntax is recognized, but no claim-form
  dispatch or adoption path exists.
- An expression containing `forall` or `exists` maps to
  `UNSUPPORTED_QUANTIFIER`: `axiom_ir` has no quantifier node.
- An expression containing `boUnsupported` maps to
  `UNSUPPORTED_CLAIM_OPERATOR`: this is an explicit unsupported IR operator.
- An expression that is not a complete parse (including trailing tokens) maps
  to `MALFORMED_CLAIM_IR`, before the type and serialization checks. The
  intake also records the deterministic malformed-IR diagnostic described
  below (stable code, grammar pointer, expected shape, offending token).
- A complete expression that is not Bool-typed maps to `CLAIM_NOT_BOOLEAN`:
  claims must be Boolean.
- A complete Bool expression that does not round-trip byte-identically through
  `serializeIRExpr` maps to `NONCANONICAL_CLAIM_IR`: canonical IR serialization
  is required.
- Any other `logic` name maps to `UNSUPPORTED_LOGIC`: the logic is not
  recognized by this intake version.

The parser, type recomputation, and canonical serializer are the existing
`axiom_ir` functions used by typed overlay ingestion (ADR-0061), not a new SMT
truth source. The classification order is the table order above. The result is
an intake capability fact only (`attempted=false`, `verdict=null`); it never
constitutes subject binding, evidence, adoption, or a proof verdict. Multiple
or relational targets remain outside this schema-v2 scalar-target lane.

Canonical examples and closed-grammar note:

- `axiom-ir-v1` accepts one canonical serialized `IRExpr` string. A valid
  claim-form proposition is:

  ```json
  {"id": "claim-1", "target": "module::symbol", "logic": "axiom-ir-v1",
   "expression": "BIN(boEq,V(n:BV64),L(5))"}
  ```

  The canonical always-true Bool expression is `BIN(boEq,L(0),L(0))`
  (always-false: `BIN(boEq,L(0),L(1))`).
- The `IRExpr` grammar is closed. It has no bare `true`/`false` literal and
  no `L(true)`/`L(false)` Bool literal: `L(n)` is an integer (`BV64`)
  literal. Bool terms are formed by comparisons (`BIN(boEq,...)`,
  `BIN(boLe,...)`), Boolean operators (`BIN(boAnd,...)`, `BIN(boOr,...)`,
  `UN(uoNot,...)`), or Bool-returning builtins/casts. An expression such as
  `"true"` is `MALFORMED_CLAIM_IR`; it is not accepted as a Bool literal.
- A valid structured claim example:

  ```json
  {"id": "claim-2", "target": "module::symbol", "logic": "axiom-claim-ir-v1",
   "expression": "{\"version\":1,\"targets\":[\"module::symbol\"],\"post\":[\"BIN(boEq,V(n:BV64),L(5))\"]}"}
  ```
- A `MALFORMED_CLAIM_IR` seed carries an actionable diagnostic: stable code
  `MALFORMED_CLAIM_IR`, grammar pointer
  `docs/spec/byo_agent_proposition_contract.md#14` (or `#14.1` / `#14.2`
  for structured claims), the expected canonical shape, and the offending
  token (with its offset where available). It is surfaced in the
  `PROPOSITIONS_INTAKE` log line as `claimDiagnostics=[<id>=<detail>]` and in
  the `display.propositions[]` rollup as `capability.detail`; the closed
  `capability.reason` token is unchanged.


### 14.1 Structured claim IR (`axiom-claim-ir-v1`)

A claim-form proposition may declare `logic = "axiom-claim-ir-v1"`. The
`expression` value is a JSON object string with the closed key set `version`,
`targets`, `pre`, and `post`:

- `version` must be JSON integer `1`. Any other integer maps to
  `UNSUPPORTED_CLAIM_VERSION`; a missing or non-integer version maps to
  `MALFORMED_CLAIM_IR`.
- `targets` must be a non-empty array of unique non-empty strings. More than
  one target maps to `UNSUPPORTED_MULTI_TARGET` because relational or
  multi-target claim lowering is not equipped. A single target that differs
  from `proposition.target` maps to `UNSUPPORTED_TARGET_MISMATCH`.
- `pre` and `post` are optional arrays of canonical Bool `IRExpr` strings; at
  least one clause must be present. Each clause uses the same classification
  as `axiom-ir-v1`: `UNSUPPORTED_QUANTIFIER`, `UNSUPPORTED_CLAIM_OPERATOR`,
  `MALFORMED_CLAIM_IR`, `CLAIM_NOT_BOOLEAN`, or `NONCANONICAL_CLAIM_IR`.
- Unknown JSON keys, non-object or non-string entries, duplicate targets, and
  a claim with no pre/post clause map to `MALFORMED_CLAIM_IR` with the
  diagnostic detail of section 14 (grammar pointer
  `docs/spec/byo_agent_proposition_contract.md#14.1`, expected shape, and the
  offending key/clause token).
- A schema-valid single-target structured claim maps to
  `CLAIM_LANE_NOT_EQUIPPED`: it is retained as an `INCAPABLE` capability fact
  only, with `attempted=false`, `verdict=null`, no overlay installed, and no
  adoption or verification.

Classification is deterministic and happens before any adoption or dispatch
decision.


### 14.2 Structured relation claim IR (`axiom-claim-ir-v2`, #1172)

A claim-form proposition may declare `logic = "axiom-claim-ir-v2"`. The
`expression` value is a JSON object string with the closed key set `version`,
`targets`, `functions`, `pre`, `post`, `fixture`, and `replay`:

- `version` must be JSON integer `2`. Missing or non-integer `version` maps to
  `MALFORMED_CLAIM_IR`; any other integer maps to `UNSUPPORTED_CLAIM_VERSION`.
- `targets` must be a non-empty array of unique non-empty strings. Multiple
  targets are allowed in v2. Targets are opaque labels for ordinary claim
  lowering, so the same schema and lowering path serve Nim and Rust claims (a
  Rust claim fixture is admitted through this same schema without a
  language-specific branch). A relational replay binding additionally parses
  and validates its own step targets as repo-relative `<module>::<symbol>`
  paths. The proposition's scalar `target` must appear in `targets`; otherwise
  the reason is `UNSUPPORTED_TARGET_MISMATCH`.
- `functions` is an optional array of closed objects with keys `name`,
  `params`, `returns`, and `body`. `name` is a non-empty identifier; `params`
  is an array of closed `{name, type}` objects; `returns` is a sort name; `body`
  is a canonical `IRExpr` string over the function's parameters and previously
  usable functions. Supported sorts are `BV64` and `BOOL`. Functions must be
  non-recursive: an unknown call name, a self-call, or a call cycle maps to
  `UNSUPPORTED_CLAIM_FUNCTION`. A sort outside `BV64`/`BOOL` maps to
  `UNSUPPORTED_CLAIM_SORT`; an arity or type mismatch maps to
  `CLAIM_TYPE_MISMATCH`.
- `pre` is an optional array of canonical Bool `IRExpr` strings (assumptions
  restricting the domain). `post` is a required non-empty array of canonical
  Bool `IRExpr` strings (the guarantee). Clause classification order is
  `UNSUPPORTED_QUANTIFIER` (`forall`/`exists`), `UNSUPPORTED_CLAIM_OPERATOR`
  (`boUnsupported`, `boShl`, `boShr`, unsupported IR node kinds, same-sort
  casts), `MALFORMED_CLAIM_IR` (incomplete parse), `NONCANONICAL_CLAIM_IR`
  (serialization mismatch), `UNSUPPORTED_CLAIM_SORT`,
  `UNSUPPORTED_CLAIM_FUNCTION`, `CLAIM_TYPE_MISMATCH`, and
  `CLAIM_NOT_BOOLEAN` (a clause that is not Bool).
- `fixture` is an optional object mapping a declared free variable name to a
  concrete JSON integer (`BV64`) or JSON boolean (`BOOL`) literal. An unknown
  variable name or malformed shape maps to `MALFORMED_CLAIM_IR`; a literal
  type mismatch maps to `CLAIM_TYPE_MISMATCH`.
- `replay` is an optional closed object binding the claim to a source-grounded
  replay adapter. The legacy width-law form has keys exactly `file`, `func`,
  `field`, and optional `grounding`; its path and grounding rules are unchanged.
  The relational form is described below. Unknown keys, wrong value types,
  empty required strings, absolute/escaping paths, or an out-of-range width map
  to `MALFORMED_CLAIM_IR`.
- Unknown JSON keys, duplicate function or parameter names, duplicate targets,
  non-object/non-string entries, and missing or empty `post` map to
  `MALFORMED_CLAIM_IR` with the diagnostic detail of section 14 (grammar pointer
  `docs/spec/byo_agent_proposition_contract.md#14.2`, expected shape, and the
  offending key/clause token).
- Free variables are the `V(name:TYPE)` nodes in `pre`/`post`; they are
  implicitly universally quantified at the claim level. `fixture` and `pre`
  restrict the domain. A variable name that collides with a function name or a
  reserved SMT name maps to `MALFORMED_CLAIM_IR`.

Multi-target and relational claims are expressed by naming several opaque
targets, defining non-recursive functions over their inputs/outputs, and
relating the free input variables in `pre`/`post` clauses. Dataflow or
field-binding assumptions are `pre` clauses over the named inputs, and integer
widths, truncation, and modular arithmetic are explicit BV64 terms (for
example a truncating mask with `boAnd`, offset arithmetic with `boSub`, domain
bounds in `pre`, and the `BV64`/`BOOL` casts); no implicit width assumption is
made.

Semantics: the claim is `forall freeVars. (pre /\ fixture) => post`. The
lowering is a deterministic QF_BV SMT-LIB2 script built from the existing
`ir_to_smt` emitter (no second truth source): `(set-logic QF_BV)`, the pinned
deterministic `:rlimit`, one `declare-fun` per free variable, one
`define-fun` per function in dependency order, one `assert` per `pre` clause
and per `fixture` literal, `(assert (not <post conjunction>))`, and
`(check-sat)`. The script is executed only through the single solver adapter
(`verification/solver_adapter`).

Result mapping through the single claim authority (`deriveClaim`):

- Solver `sat`: a model of `pre /\ fixture /\ not post` exists, so proof
  signal `psCounterexample` derives `clDisproved` (the claim is disproved).
- Solver `unsat`: the preconditions/fixture rule the violation out, so proof
  signal `psUnsat` derives `clProved`.
- Unknown, timeout, resource limit, parse error, or a missing solver binary:
  proof signal `psUnknown` derives `clUnknown` with `claimReason` one of
  `CLAIM_SOLVER_UNKNOWN`, `CLAIM_SOLVER_TIMEOUT`,
  `CLAIM_SOLVER_RESOURCE_LIMIT`, `CLAIM_SOLVER_PARSE_ERROR`, or
  `CLAIM_SOLVER_UNAVAILABLE` (a missing solver is fail-closed, never a pass).
  Unsupported constructs never derive a claim; they stay per-proposition
  `INCAPABLE` seeds with the specific reason codes above.

Supported logic classes: BV64 modular arithmetic (`boAdd`, `boSub`, `boMul`,
`boDiv`, `boRem`, `boRemU`), signed comparisons (`boLt`, `boLe`, `boGt`,
`boGe`), unsigned comparison (`boLtU`), boolean operators (`boAnd`, `boOr`,
`uoNot`), equality (`boEq`), bitwise unary operators (`uoBvNot`, `uoBvNeg`),
conditional `IF`, Bool-to-BV64 and BV64-to-Bool `CAST`, builtins `min`, `max`,
`and`, `or`, `opCastToBool`, `opCastToBv64`, non-recursive `define-fun`
functions, free `BV64`/`BOOL` variables, `pre`/`post` clauses, and concrete
`fixture` literals. Unsupported classes and their machine-readable codes are
the closed set listed above (`UNSUPPORTED_QUANTIFIER`,
`UNSUPPORTED_CLAIM_OPERATOR`, `UNSUPPORTED_CLAIM_FUNCTION`,
`UNSUPPORTED_CLAIM_SORT`, `MALFORMED_CLAIM_IR`, `UNSUPPORTED_CLAIM_VERSION`,
`UNSUPPORTED_TARGET_MISMATCH`, `NONCANONICAL_CLAIM_IR`, `CLAIM_NOT_BOOLEAN`,
`CLAIM_TYPE_MISMATCH`).

Claim output (`claim-output-v1`) is persisted at the state/report document root
under `claimOutputs` as one deterministic record per admitted v2 claim. The
record retains `claimId`, `specDigest` (the `SpecificationArtifact` identity of
the canonical pre/post/function/fixture clauses, with role-aware claim digest,
origin `soCanonicalDerived`, ruleId `axiom-claim-ir-v2`, ruleVersion `v2`),
`subjectCommit`, `subjectRepository`, and explicit `adoptionProvenance`
(`kind = "claim-form-agent-proposition"`, `adopted = false`, plus `agentId`,
`agentVersion`, `propositionId`, `sourceFile`, `sourceLine`): claim-form is
never a proposition adoption path. It also carries `claimOutcome` (the
`deriveClaim` outcome spelling), `solverStatus`, `claimReason`,
`modelComplete`, the sorted `model` bindings (`name`, `sort`, `value`), the
deterministic `smtScript` with its digest, and `claimCertificate` (the
`VerifiedClaim` v2 projection plus `claimId`). No timing or path field enters
the record, so clean reruns are byte-identical.

Every `clDisproved` claim output also carries an additive `replayWitness`
object (`schemaVersion = "axiom.claim-replay-witness.v1"`) binding `claimId`,
`specDigest`, `subjectRepository`, `subjectCommit`, `claimOutcome`,
`solverStatus`, `modelComplete`, and `modelDigest` (`sha256:` plus the
SHA-256 of the deterministic sorted model JSON), together with `observed`,
`replayResult`, `unsupportedReason`, `witnessDigest`, and `witnessPayload`.
A claim without a `replay` binding keeps the solver-only record: the claim
path does not fabricate an observation, so it records `observed = false`,
`replayResult = "unavailable"`, `unsupportedReason = "model-incomplete"` when
`modelComplete` is false or `unsupportedReason = "no-adapter"` when the model
is complete, `witnessDigest = ""`, and `witnessPayload = []` (closed
replay-unsupported taxonomy of the observation envelope contract section
7.3). With a `replay` binding and a complete `clDisproved` model, the intake
runs the selected source-grounded adapter against the `--project` checkout.
The legacy width-law adapter derives its obligation from the pinned source AST,
classifies the declared grounding provenance, renders and runs the witness
replay harness, and binds the shared `axiom.proposition-disproved.v1` payload
only when the replay agrees and the grounding derives a model-level disproof.
The width-law adapter also runs the automatic source-sensitivity check inside
the same run:
it derives a width-preserving fixed control (the narrowing conversion widened
to the next wider integer type) and a semantically neutral mutated control (a
deterministic trailing comment) from the pinned source itself, materializes
both as temporary git-backed symlink mirrors (the subject tree is never
written), and requires pinned `rvAgree`, fixed `rvDisagree` (no DISPROVED), and
mutated `rvAgree`. A fixed control that still agrees means the witness is not
source-sensitive and the claim fails closed; a control that cannot be derived
or replayed also fails closed. The replay witness record carries a
deterministic additive `sensitivity` object (`checked`, `sensitive`, `pinned`,
`fixed`, `mutated`) when the sensitivity stage ran. That path records
`observed = true`, `replayResult = "agreed"`, `unsupportedReason = ""`, the
payload lines in `witnessPayload`, and
`witnessDigest = "sha256:" + sha256Hex(payload.join("\n"))`. A replay-bound
claim whose replay disagrees, is unavailable, whose source analysis fails, or
whose sensitivity check fails records `observed = false`,
`replayResult = "unavailable"`, and a closed non-`no-adapter`
replay-unsupported token (`fixture-missing`, `subject-unavailable`,
`unsupported-call-shape`, `unsupported-type`, `unsupported-toolchain`); it never
records `no-adapter`, never fabricates a payload, and never turns a failed
observation into `DISPROVED` or `PROVED`.

On an observed replay-agreed witness the payload also carries the extracted-IR
evidence of the replay-bound function's body (issue #1783 criterion 2): the
payload lines `extraction.module`, `extraction.symbol`, `extraction.blobSha256`,
then either `extraction.status=extracted` with `extraction.irDigest`,
`extraction.completenessDigest`, `extraction.translationLossFree`,
`extraction.bindingUniverseComplete`, `extraction.sourceBindingCount`,
`extraction.irBindingCount` and `extraction.modelBoundary`, or
`extraction.status=unsupported` with the closed `extraction.unsupportedCode`
and `extraction.reason`; followed by `extraction.differential` (the Nim/Lean
reference-extractor verdict `eaAgree`, `eaUnsupported`, `eaReferenceError`,
`eaMismatch` or `eaInternalError`) with `extraction.nimDigest` and
`extraction.leanDigest` on agreement or `extraction.differentialReason`
otherwise. Every line is a measured fact: an unsupported extraction or an
unavailable reference worker is recorded with its named reason and is never
presented as agreement, and no constructed model is substituted for the
extracted body. The lines are additive to the shared payload schema (the strict
payload validator ignores unknown prefixes) and are bound by `witnessDigest`.

#### Relational replay binding (Nim claim-ir-v2)

A relational replay is a closed, source-bound plan for a cross-function claim.
It has exactly `kind`, `steps`, and `bindings` keys:

```json
{
  "kind": "relational",
  "steps": [
    {"target": "a/sign_mod.nim::sourceSign", "result": "r0",
     "params": ["x"], "args": ["request"]},
    {"target": "b/accept_mod.nim::sourceAccept", "result": "r1",
     "params": ["x", "y"], "args": ["r0", "request"]}
  ],
  "bindings": [
    {"function": "sourceSignModel", "step": "r0"},
    {"function": "sourceAcceptModel", "step": "r1"},
    {"function": "serviceBoundLaw", "law": true}
  ]
}
```

The closed admission and replay rules are:

- A step has exactly `target`, `result`, `params`, and `args`. Targets are
  repo-relative `/`-separated `<module>::<symbol>` paths without absolute,
  drive, traversal, whitespace, or empty segments. Result names are unique
  identifiers and cannot collide with claim free variables. Arguments are
  literals, earlier result names, or declared free-variable names; forward and
  unknown references are rejected. Literal arguments use `true`, `false`, or
  decimal integer spelling, and BV64 values are rendered to the exact Nim
  int64 bit pattern in the generated harness.
- At least two steps and two distinct targets are required for the relational
  harness. Every step must be bound to exactly one claim function, and modules
  must belong to the same subject repository. The harness rejects duplicate
  module basenames that would make `include` resolution ambiguous.
- A function binding has exactly one of `step` or `law: true`. Every called
  claim function must have a binding, and each bound function must have exactly
  one call site across `pre`, `post`, and function bodies. A source-bound
  function must have the same positional parameter count, parameter sorts, and
  return sort as its claim function. Its call arguments must denote the same
  closed values as the corresponding source-step arguments; an earlier result
  must come from the bound call, not merely happen to have the same value.
  Formal laws are inlined only when explicitly bound with `law: true`.
- A complete exact solver model is required for every free variable. Replay
  constructs the relation `pre /\ fixture /\ not post` from that model and
  the observed step results. Agreement means the real Nim harness observations
  satisfy the assumptions and falsify the postcondition, reproducing the SAT
  violation. A disagreement, incomplete model, unsupported expression, or
  invalid binding produces an explicit `UNKNOWN`, never a constructed-body
  substitute or a solver-only `no-adapter` claim.
- Each source body must extract loss-free with a complete binding universe and
  a matching source signature before it can be used as a replay step. The
  harness executes the original pinned modules; the claim's constructed
  function bodies are not replay observations. Extraction and Nim/Lean
  differential outcomes, including named unavailability, are recorded as
  digest-bound evidence rather than silently presented as agreement.
  Scalar `!=` is normalized to the existing `not(eq)` IR shape and Boolean
  literals use the existing equality encoding; no new claim operator is
  introduced. Boolean-style identifiers are admitted only when module
  declarations and imports prove an unshadowed, declaration-complete scope;
  otherwise they are refused, including uses outside `!=`. Only the
  conservative scalar operand subset is admitted. Float-returning `/` is
  refused throughout the external extraction and wire surface, and explicit
  operator-call `!=` shapes are refused; sequence, string, object, and
  unknown-call infix `!=` shapes are refused as `ckInfix(!= non-scalar)`, and
  explicit calls as `ckCall(!= non-scalar)`. Unsupported, mismatched, internal,
  reference-IO, and missing-output differential outcomes block relational
  replay. Only a missing reference-worker binary is clean named unavailability;
  it remains explicit evidence and is never presented as `eaAgree`.
- Replay admission measures the `--project` checkout with `captureRunSubject`
  and requires its HEAD to equal `doc.subjectCommit`; a missing project is
  `fixture-missing`, and an unavailable or mismatched checkout is
  `subject-unavailable`. The tracked worktree must be clean for this binding.

The relational witness adds `witness.callSequenceTarget.<n>` lines for every
step, `replay.extraction.<n>.*` evidence for every source body,
`replay.sourceBinding.<n>` or `replay.lawFunction.<n>` bindings, and
`replay.relationViolation=<smt>` for the exact SAT violation. These lines are
additive to `axiom.proposition-disproved.v1` and are covered by
`witnessDigest = "sha256:" + sha256Hex(payload.join("\n"))`.

Current boundaries are explicit: this adapter is Nim-only and supports the
concrete BV64/BOOL replay subset, not the general claim-IR cast/builtin surface
or Rust subjects. Scalar `!=` and Boolean literals use the existing normalized
encodings above, but sequence/list values such as `seq[byte]` remain outside the
subset and are reported as `LIST(...)` rather than coerced to BV64. It does not
run the width-law fixed/mutated sensitivity machinery and therefore emits no
relational `sensitivity` object. Full ordinary Nim extraction and automatic
relational sensitivity remain follow-up work. Model-level replay remains
`proofValidity=UNKNOWN [not-lean-kernel]`; only a Lean-kernel proof can produce
`PROVED`.

Non-disproved claim outputs omit `replayWitness`.

Display projection: a schema-valid v2 claim is `CAPABLE` with
`attempted=true`; its rollup `verdict` is `DISPROVED` only when `claimOutcome`
is `clDisproved`, `modelComplete` is true, and the `replayWitness` record is
admissible for the claim shape (solver-only `unsupportedReason = "no-adapter"`
when unbound, or `observed = true` with `replayResult = "agreed"` when
replay-bound); every other state (including `clProved`, solver failures, and a
replay-bound claim whose replay disagreed or was unavailable) stays
fail-closed `UNKNOWN` in the closed three-value proposition verdict set. Existing lane-form behavior and the
`axiom-ir-v1` / `axiom-claim-ir-v1` classification are unchanged.

Claim-only lane suppression and run accounting: a propositions document whose
propositions are ALL claim-form (`isClaimOnlyIntake`) is evaluated purely
through the claim path. The engine suppresses lane registry payload
preparation/dispatch, carrier synthesis, target routing, frontier selection
and pre-frontier reuse hydration, so a claim target that names a lane-governed
symbol cannot silently adopt that lane (`adoptedSpecRef` stays absent and
`display.units[]` is empty; the proposition rollup carries the claim display
result). Malformed/v1 claim-only documents likewise attach zero lane units and
decide INCONCLUSIVE/NONE. Mixed lane+claim documents keep full lane registry
preparation; an adopted overlay the submitter did not name is refused
fail-closed by the submission-authority guard (`submissionSelectionProblem` →
`SUBMITTED_SPEC_NOT_ADOPTED`), never silently filtered into a different
dispatch outcome. Claim units are accounted beside the lane units.

The claim path participates in `runAccounting` through deterministic
`claim:<propositionId>` units (eligibility `ogrGenerated` → REQUIRED /
CONSISTENT / ATTEMPTED; `mergeClaimAccounting` + `applyClaimOutputs` in
`run_accounting.nim`). `clDisproved` → UNSATISFIED (`proofFailedCount++`) and
`clProved` with the claim-path proof predicate → SATISFIED(FRESH); other or
invalid outputs stay fail-closed PENDING. The claim-path evidence predicates
are explicit and solver-only (`src/core/trusted/claim_projection.nim`; contract
`docs/spec/execution_accounting_contract.md` §17.3): disproof requires a
complete model + `solverStatus=sat` + the solver-only replayWitness shape
(observed=false/unavailable/no-adapter, modelDigest bound), proof requires
`solverStatus=unsat` + empty model + no replayWitness + digest-verified spec
identity (`specDigest == specificationId == certificate.specificationId`,
recomputed identityDigest/claimId/smtScriptDigest/evidenceId). VDA decides
FAIL/DISPROVED with `evidenceClass=solver-model` (never pretending replay),
PASS/PROVEN with `evidenceClass=solver-proof`, and FAIL/NONE when the witness
is not established; the read path re-validates persisted claim satisfactions
and fails closed when `claimOutputs` lack matching `claim:` accounting units.


## 15. Lane definition and subject binding instantiation (2026-12-24, #1175)

A lane is split into a reusable, language-neutral lane definition and a
subject-bound binding record (ADR-0121). The records below are additive audit
data; none of them adds a verdict, gate, or authority.

### 15.1 Lane definition (`axiom.lane-definition.v1`)

`src/cli/lane_definition.nim` validates the closed schema
(`laneDefinitionProblem` returns `""` or a specific reason token):

- `schemaVersion`: `axiom.lane-definition.v1`.
- `laneId`, `ruleId`, `ruleVersion`: non-empty identity strings;
  `specOrigin`: `soExplicit` only; `laneFamily`: one of the closed capability
  families (`constructed-gate`, `arithmetic-law`, `body-carry`, `term-splice`,
  `beta-composition`, `jrpc-errclass`, `ticket-wait`).
- `canonicalSpecIR`: non-empty law clause array consumed by the existing
  `SpecificationArtifact` identity, so `laneDefinitionSpecIdentity` equals the
  committed spec `specIdentity` for the same law.
- `targets` (unique sorted non-empty strings), `assumptions` (non-empty
  strings), `obligations` (non-empty unique array of objects with exact keys
  `obligationId`, `kind` in `defect` | `control`, `pre`, `post`),
  `solverStrategy` (`smt-qf-bv` | `smt-qf-lia`), `replayContract` (exact keys
  `carrierKind` in `constructed` | `extracted`, `templateId`,
  `observationKind` in `single-call-int` | `single-call-bool` | `raise-bool`),
  `semanticCaveats`, and `nonClaims`.
- The definition carries no language, adapter, repository, commit, module, or
  blob field; only the language adapter and the binding differ across
  languages. A definition with two or more obligations is a composed lane.

`laneDefinitionDigest` is `sha256Hex("axiom.lane-definition.v1|" +
sortedCanonicalJson(definition))`.

### 15.2 Lane binding (`axiom.lane-binding.v1`)

A binding carries the declared `SubjectBinding` (`axiom.subject-binding.v1`,
`docs/spec/subject_binding_contract.md` section 2), the language adapter, the
definition digest, and an explicit `AdoptionRecord` (`axiom.adoption-record.v1`,
section 3). Exact top-level keys: `schemaVersion`, `laneId`,
`laneDefinitionDigest`, `adapter` (`language` in `nim` | `rust`; `nim`
requires `nim-pnode-canon-v1`, `rust` requires the planned
`rust-charon-llbc-v1` contract of ADR-0119 section 7), `subjectBinding`, and
`adoptionRecord`.

The adoption record is mandatory and hash-bound: `adoptedSpecHash` must equal
`laneDefinitionSpecIdentity(definition)` and `subjectBindingDigest` must equal
the recomputed `declaredSubjectBindingDigest(subjectBinding)`
(`sha256Hex("axiom.subject-binding.v1|" + sortedCanonicalJson(subjectBinding))`).
A changed commit, blob pin, module, language, or adapter changes the subject
binding digest, so the old adoption record no longer matches; the binding must
carry an explicit re-adoption record (new `subjectBindingDigest`, `adoptedAt`,
`basis`) or validation fails closed. There is no implicit adoption and no
fallback to another subject.

### 15.3 Instance identity (`axiom.lane-instance.v1`)

`instantiateLane(definition, binding)` is deterministic and pure:

- `adoptionRecordDigest = sha256Hex("axiom.adoption-record.v1|" +
  sortedCanonicalJson(adoptionRecord))`.
- `instanceDigest = sha256Hex("axiom.lane-instance.v1|" +
  laneDefinitionDigest + "|" + specIdentity + "|" + subjectBindingDigest + "|" +
  adoptionRecordDigest)`.
- `claimId = sha256Hex("axiom.lane-claim.v1|" + instanceDigest + "|" +
  obligationId)` per obligation; composed claims share the instance targets and
  assumptions and keep distinct per-claim identities.
- The instance echoes lane identity, adapter, subject repository/commit/module
  blob pins, shared targets and assumptions, and per-obligation claims. No
  timing or path field enters the record.

### 15.4 Fail-closed reasons

Unsupported definitions and bindings return status `UNSUPPORTED` with an empty
`claims` array and one closed reason token: `lane-definition-malformed`,
`lane-family-unsupported`, `lane-origin-unsupported`,
`lane-obligation-kind-unsupported`, `lane-solver-strategy-unsupported`,
`lane-replay-contract-unsupported`, `lane-binding-malformed`,
`lane-binding-lane-mismatch`, `lane-binding-definition-mismatch`,
`lane-binding-adapter-unsupported`, `lane-binding-adapter-mismatch`,
`lane-binding-subject-malformed`, `lane-binding-subject-language-unsupported`,
`lane-binding-language-mismatch`, `lane-binding-adoption-missing`,
`lane-binding-adoption-malformed`, `lane-binding-adoption-spec-mismatch`, and
`lane-binding-adoption-subject-mismatch`.

The committed lane definition is `config/lane/ticket_wait_truncation.lane.json`
with two bindings under `config/lane/bindings/` for two commits of the same
pinned module (`ticket_wait_583f2c2e.binding.json`,
`ticket_wait_9c69e6c1.binding.json`); existing subject-pinned
`config/spec/*.json` documents remain valid and unchanged.


## 16. Rust extraction carrier adapter (2026-12-24, #1176)

The Rust adapter registers the identity `rust-charon-llbc-v1` for the shared
`axiom.extraction-carrier.v1` record (ADR-0122, ADR-0119 section 7).

`extractRustCarrier(llbcText, modulePath, symbolName, source, claimSpecDigest,
binding, ...)` validates the same declared `axiom.subject-binding.v1` as the
Nim adapter with `language = rust`, requires the module and symbol entries,
and requires the binding blob pin to equal the measured `sha256` of the
supplied Rust source bytes. It measures the item span of `fn <symbolName>` in
the source (comment/string aware; fail-closed) and carries the declared source
lines verbatim.

`status = extracted` is emitted only when the existing Rust pipeline outcome
produced the canonical (`producer.ok`), the dual-derivation agreement verdict
is `eaAgree`, the canonical function and module paths match the request, and
the canonical-to-IR binding universe corresponds. The shared completeness
digest domain (`axiom.extraction-completeness.v1`), the
source-ir-correspondence refinement seal domain
(`axiom.extraction-refinement.v1`), and the declared SubjectBinding digest
domain (`axiom.subject-binding.v1`) are the same domains used by the Nim
adapter; `irDigest` is the differential `nimDigest` (co-bound with the Rust
lane certificate `irHash`).

Every other outcome is `status = unsupported` with an empty binding universe
claim and one closed reason code: `unsupported-construct` (producer grammar or
wire-set rejection), `parse-failure`, `loss-free-contradiction` (derivation
mismatch), `invalid-subject-binding` (including LLBC-to-source input-contract
refusal), `binding-universe-incomplete` (reference agreement unavailable or
binding counts disagree), `translation-loss`, `symbol-not-found`,
`ambiguous-overload`, `blob-pin-mismatch`, and `invalid-claim-identity`.
`constructRustCarrier` delegates to the shared constructed-record path with
fixed `language = rust` and `rust-charon-llbc-v1`: mandatory model boundary,
caveats, non-claims, and replay contract, and never an extraction seal.

## 17. Committed ticket claim artifacts (2026-12-24, #1163)

Two committed proposals documents under `config/proposals/` are the formal
artifacts for the nim-libp2p ticket case
(`Archright/nim-libp2p@583f2c2e0bb005a82af40eed73d1dbb6ea798227`). Both are
proposal documents only: they are input data, never an adoption, and no
certificate is minted by committing them.

### 17.1 Lane-form ticket-wait proposals

`config/proposals/nim_libp2p_ticket_wait_583f2c2e.proposals.json` is the
`schema_version: 2` lane-form document (agent `axiom-ticket-claim/1.0.0`)
with one proposition `tw-1`, target
`libp2p/protocols/kademlia/protobuf.nim::toBytes`, `specId`
`SPEC-LIBP2P-TICKET-WAIT`, and `source_location`
`libp2p/protocols/kademlia/protobuf.nim:186`. Intake resolves the committed
overlay `nim_libp2p_ticket_wait_truncation.json` from the catalog, installs
it under the state root, and yields zero `INCAPABLE` seeds and zero claim
outputs; the ticket-wait lane remains the `soExplicit` adopted overlay
(ADR-0109, ADR-0121).

### 17.2 Service-binding claim IR v2 proposals

`config/proposals/nim_libp2p_ticket_service_binding_583f2c2e.proposals.json`
is the `schema_version: 2` claim-form document (agent
`axiom-ticket-claim/1.0.0`) with three `logic = "axiom-claim-ir-v2"`
propositions over the targets
`libp2p/protocols/service_discovery/registrar.nim::isValidTicket` and
`libp2p/protocols/kademlia/protobuf.nim::toBytes`:

- `sb-defect`: fixture `advertisementMatches = signatureValid = windowValid = 1`;
  the claim says an accepted ticket validation binds the request service to
  the ticket service (`ticketValidationAccepts` implies
  `serviceBoundBySigningInput`). Z3 returns `sat` (`clDisproved`) with a
  complete model where the validation inputs hold and `requestService` differs
  from `ticketService`.
- `sb-unreachable`: the same claim with the precondition
  `requestService == ticketService`; Z3 returns `unsat` (`clProved`), so the
  binding precondition makes the violation unreachable.
- `sb-bound-control`: known-good control where the validation predicate itself
  binds `requestService == ticketService`; Z3 returns `unsat` (`clProved`).

These claims are constructed predicates over free `BV64` variables (no
extraction of the registrar body). The claim outputs retain `claimId`,
`specDigest`, `subjectRepository`, `subjectCommit`, `adoptionProvenance`
(`adopted = false`), `claimOutcome`, `solverStatus`, the model, and the
`replayWitness` record with `unsupportedReason = "no-adapter"` for
`sb-defect` (claim IR v2 targets are opaque labels with no bound replay
adapter, section 14.2). A service-binding disproof therefore yields a
machine-checkable model and an explicit replay-unsupported reason, never a
fabricated observation and never `PROVED`.

### 17.3 CLI surface (`--subject`, `--spec`, `--witness`; ADR-0124)

`ax prove` accepts the pinned-subject formal-claim surface:

- `--subject <owner/repo>@<40-hex commit>` pins the subject claim of the run.
  The pin syntax is validated (`subjectPinProblem`), and the parsed repository
  and commit must equal the propositions document's subject claim (repository
  exact, commit case-insensitive; mismatch is `SUBJECT_MISMATCH`, exit 3). The
  workflow env authority `AXIOM_SUBJECT_REPOSITORY` / `AXIOM_SUBJECT_COMMIT`
  is still enforced by intake when set.
- `--spec <path>` names the formal claim artifact (the committed proposals v2
  document under `config/proposals/` or any schema-valid proposals document).
  It requires `--subject` and is mutually exclusive with `--proposals`; the
  engine normalizes the path into the proposals input so overlay resolution,
  target projection, capsule input, and report identity read the same file.
  `--subject` without `--spec` or `--proposals` is rejected (exit 3).
- `--witness` requires the witness-bearing result and fails closed (exit 3)
  otherwise. For claim-form v2 propositions every `clDisproved` claim output
  must carry a complete `replayWitness` record (`claimId` matches,
  `modelComplete=true`, non-empty `modelDigest`); the run logs one
  `PROPOSITION_WITNESS` line per claim output. For lane-form propositions the
  prove run itself persists the replay witness material under the state root;
  there is no prove-time capsule flag (A1/ADR-0125 D1 removed
  `--capsule-out`). The operator exports the capsule afterwards with the
  separate `ax cert capsule-export --state-file <state> --out <dir>` command.
  `--witness` adds no proof authority and never turns a replay-unsupported
  `no-adapter` record into an observation.

## 18. Submitted-spec binding and rollup coherence (2026-12-31, #1752)

This section is the contract amendment for the incoherent rollup defect where
a propositions run submitted one lane-form `specId` but dispatch adopted a
different catalog overlay for the same target. All added lines in this
section are ASCII-only.

- **Submitted spec is the adoption authority**: for a propositions run, every
  dispatch adoption must have a `specId` that is one of the submitted
  lane-form `specId`s AND a canonical spec content digest (`specIdentity` of
  the overlay document, `explicitSpecFromOverlay`) equal to the digest frozen
  by intake for the overlay installed under `$AXIOM_STATE_DIR/specs/`.
  Precedence and presencePolicy are dispatch implementation policies, not
  authority to substitute a spec the submitter did not name.
- **Mismatch fails closed (exit 3)**: a dispatch winner whose `specId` is not
  submitted, or whose digest differs from the frozen intake digest, is a
  document-level refusal `SUBMITTED_SPEC_NOT_ADOPTED` (digest mismatch detail
  `SUBMITTED_SPEC_DIGEST_MISMATCH`). No wave runs and no certificate is minted
  for an unauthorized substitute. The refusal joins the document rejection
  closed set of section 6.
- **Coexistence**: when a document explicitly submits multiple lane-form
  specs that govern the same target, each submitted spec is authorized and
  dispatch precedence still selects one winner for the shared unit. The
  non-winner submitted proposition is reported by the frozen selection record
  as `INCAPABLE{LANE_NOT_EQUIPPED}` (`attempted=false`, `verdict=null`); it is
  never reported `CAPABLE` for a winner that did not adopt it.
- **One frozen selection record**: dispatch authorization freezes a
  `SelectedSpec` per adopted overlay (`unitKey`, `submittedSpecId`,
  `submittedSpecDigest`, `adoptedSpecRef{specId,specRelPath,specDigest}`).
  That record is the single source consumed by the display proposition rollup
  (`display.propositions[]`) and persisted at the state root under
  `proposals.specSelections`; `proposals.overlaySpecSelections` records the
  intake-frozen installed overlay identities. A rollup entry never reports
  `attempted=true` from an adopted unit whose selection did not bind the
  submitted `specId`.
- **Capsule export**: the evidence capsule exporter binds the disproof's
  overlay to the frozen selection record when present in run state and
  derives the subject-binding record from `adoption.subject` (sidecar shape,
  singular `symbol`) or top-level `subject`, taking the repository slug from
  the submitted proposal when the overlay subject carries only source prose.
