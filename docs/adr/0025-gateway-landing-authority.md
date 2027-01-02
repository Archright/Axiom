# ADR-0025: Gateway 실행 권한을 landing candidate로 이전 — post-merge 재검사 구조적 제거

## Status

**PROPOSED (2026-09-26)** — 계획서 gateway-landing-authority 전환(hellcat-iceman-havok)의
In Scope Phase 0 ADR 기록이다. 본 ADR은 main 변경 정본 행위를 **GitHub native MERGE 하나**로
고정하고(§1 M-B 개정), gateway 실행 권위를 push@main에서 **landing candidate(PR head)의
admission 실행**으로 이전하며, 그 결과 post-merge 재검사(push@main 발화)를 구조적으로
제거한다. DEBT#462/Landing App CAS는 **무변경·무결합**으로 둔다(§1.4). 착지는 본 ADR과
개정 대상 문서(CAS-only 서술 §1.2) 및 `ci/checker.mk`·`derive_checker_closure.nim` 신설,
플랫폼 오케스트레이터(`Archright/.github/admission-gate.yml @SHA`) 등록을 요구하므로
Phase 1~5 스테이징(§12)에 따라 진행하며, bootstrap(구현) PR의 CI 성공은 완료 증거가 아니다.

> **갱신 노트 (2026-10-15 — 원문 보존, 아래 본문은 작성 시점 서술이다)**: 본 ADR이
> 서술하는 조직 ruleset의 **SHA pin 강제**는 24041674 시대에 실현되었다가, sha-bearing
> PUT 500 사건(`docs/evidence/epoch_record_oracle_select_2026-09-30.md` §8.3) 이후
> 2026-09-30/10-01에 ruleset **24233738 `ref: main`(sha-less) 대체**로 무효화되었다
> (`docs/evidence/epoch_record_base_artifact_2026-10-01.md` §2.3). 2026-10-15 기준 핀
> 모드의 정본·승격 절차·S4 재핀(`sha: H₁`)은
> [docs/spec/admission-generation.md](../spec/admission-generation.md)이 단일 SSOT로
> 규정한다 — §2·§5의 "SHA pin" 서술은 그 문서를 통해 해석한다.

## Context

- **오위치 실측**: `docs/evidence/canonical_run_graph.md:73` — push@main 발화의
  runner-pool-acceptance는 "OBSERVATIONAL (착지 후 발화 — 가드 불가)". main에 이미 착지한
  커밋을 재검사하는 실행은 착지 전 게이트가 될 수 없으며, 원인 진단(계획서 §9)은 실행
  권한 미결속 — ADR-0021 선 채택에도 push@main 발화가 남아 canonical_run_graph.md:73에서
  "착지 후 발화 — 가드 불가"로 관측 — 이며, 제어장치는 권한 구조 불변(§2.2-8)이므로
  장치 추가 없이 권한 구조만 정정한다. gateway-shard·identity-gate·
  proof-reconcile은 candidate 검증 주체(§10 Gate A)이며 착지 후 발화지점은 인위적이다.
- **M-B 실측(정본)**: ① AGENTS.md:136 — "PR 랜딩은 GitHub 네이티브 MERGE 커밋(merge commit
  활성화; rebase/squash 비활성화)을 정본 랜딩 메커니즘으로 사용한다" ② `origin/main` 전체
  커밋의 `committer: GitHub`(계획서 §9 근거 실측) ③ Landing App CAS E2E 착지 **0건** —
  DEBT#462 open 상태(`data/debt_registry.json:3761-3774`, `docs/DEBT_REGISTRY.md:178`)의
  "production-path E2E evidence" 미기록과 일치 ④ INV-2 원문 —
  `docs/spec/certification_continuity_contract.md:208` "착지는 GitHub native MERGE commit
  — continuity가 merge-commit shape(parents/tree)로 인증 입력 상속을 검증". 따라서 Landing
  App CAS 경로(`config/app_landing_binding.json:5` 서술, Owner 결정 #11 —
  `docs/spec/repository_surface_contract.md:144-160`, `docs/spec/merge_admission_controller.md:33,:195`)
  는 **운영 실측이 없는 비authoritative 예비(备用) 경로**이며, 본 ADR은 그 서술만 정정한다.
- **GitHub 위임 가능성(①′ 전제)**: main ruleset(id=20303214) 현행 required check =
  `admission-check` 단일 + cross-repo required workflow `landing-integrity`
  (`canonical_run_graph.md:95`); org required workflows 기능으로 타깃 repo PR에 강제 실행되는
  패턴이 이미 실측되어 있다(`canonical_run_graph.md:148-154` — ruleset id 23943917,
  `Archright/.github`@main `.github/workflows/landing-integrity.yml`, org `.github` repo의
  파일 존재 sha 8c016c8e 실측). GitHub가 이미 보장하는 권위(execution identity / freshness /
  approval / MERGE)를 Axiom이 중복 구현하는 것은 authority 중복이며 제거 대상이다.
- **공식 API 문서 실측(①′)**: `strict_required_status_checks_policy` — "This setting will
  not take effect unless at least one status check is enabled". 즉 strict는 status check ≥1
  에서만 작동하며, `required_status_checks=[] + strict=true` 조합은 성립 불가 — freshness가
  소멸하면 `merge(H,B1)` 검증 / `merge(H,B2)` 착지 분리가 발생해 착지 전 4중 등식이 붕괴한다.

## Decision

**Ultimate Purpose:**

> 검증된 candidate만 main에 들어가고, main을 변경하는 주체는 GitHub native MERGE 하나뿐인
> authority graph에서 gateway 실행 권한의 오위치(push@main)만 제거하며, GitHub가 이미
> 보장하는 권위(execution identity / freshness / approval / MERGE)를 Axiom이 중복
> 구현하지 않는다.

**Core Invariant:**

```text
                 GITHUB PLATFORM
                       │
        ┌──────────────┼────────────────┐
        │              │                │
 required workflow   strict        CODEOWNER
   @ exact SHA        freshness      approval
   (execution         (freshness     (approval)
    authority)         authority)
        │              │                │
        └───────┬──────┴────────────────┘
                │
          admission-check GREEN   ← 단일 실행의 verdict (required status context)
                │
     gateway + certificate + identity equality
     (Axiom @SHA reusable: H code/read · B code/write)
                │
          native MERGE            ← 유일한 main 변경
                │
              main
                │
     audit: M.tree == certTree     (착지 후 observation)

post-merge gateway = 0
```

- **required workflow ≠ second test, required status ≠ second test** — 둘 다 동일한
  admission 실행을 보호하는 플랫폼 제어: **execution identity + freshness binding**. CI는
  **한 번만 실행**된다(중복 authority 0이 아니라 2개 플랫폼 제어의 동일 실행 — 계획서 ①′
  최종 정정).
- **M-B:** main 변경 = native MERGE만(§1). **2권위**(§2) · **certificate**(§3) ·
  **write boundary**(§4) · **SHA pin**(§5) · **closure/deriver**(§6) · **rotation**(§7) ·
  **fail-closed**(§8) · **boundary/보호 계층**(§9) · **Gate A**(§10) · **identity
  3계층**(§11) · **스테이징**(§12) · **의무 연쇄**(§13) · **ledger 동시성**(§14).

### §1 M-B 개정 — main 변경 정본 행위 = GitHub native MERGE

1. **정본 선언**: main을 변경할 수 있는 정본 행위는 **GitHub native MERGE 커밋**이다
   (AGENTS.md:136 정본 선언 유지 — AGENTS.md 자체는 §-1 불변, 변경 없음). 실측 정합:
   `origin/main` 전부 committer=GitHub(계획서 §9), Landing App CAS E2E 0건 = DEBT#462 open
   (`data/debt_registry.json:3761-3774`), INV-2 원문 `certification_continuity_contract.md:208`
   도 native MERGE를 전제한다.
2. **CAS-only 서술만 개정**: Landing App CAS를 "main 변경 권위"처럼 서술한 3곳 —
   `config/app_landing_binding.json:5`("The ONLY authority that mutates refs/heads/main
   via the updateRefs CAS path"), `docs/spec/repository_surface_contract.md` Owner 결정 #11
   (:144-160 — "runtime mutation authority = Landing App"), `docs/spec/merge_admission_controller.md:33,:195`
   (Owner 결정 #11 기록) — 을 "CAS-only"(비authoritative 备用) 서술로 정정한다. 정본 랜딩
   경로의 변경은 없다.
3. **B결속**: §4의 "main 직접 mutation = 불가"는 M-B(§1)에 결속된다 — Axiom mint·CLI는
   main 직접 변경 코드 경로를 가지지 않으며, main 변경은 플랫폼 native MERGE(required
   workflow + strict + CODEOWNER approval 하)에만 존재한다.
4. **DEBT#462 무관심·무결합**: DEBT#462(open 상태 유지)와 Landing App CAS는 **본 ADR의
   개정 범위가 아니다** — 상태·설계·도입 일정을 건드리지 않고, 서술 정정 외 결합을 만들지
   않는다. 개정되는 것은 M-B 문구의 현실화뿐이다(계획서 Out of Scope).

### §2 ①′ 2권위 정의 — execution authority / freshness authority

동일 단일 실행에 대한 2개 플랫폼 제어이며, **중복이 아니다**:

| 권위 | 플랫폼 장치 | 의미 | 소유/고정 |
|---|---|---|---|
| **execution authority** | org ruleset `type: workflows` — required workflow(§5 SHA pin) | **무슨 검증 프로그램을 실행할지·정의를 누가 고정하는지** | `Archright/.github/admission-gate.yml` @<40-hex>(플랫폼 SHA) → Axiom reusable @<40-hex>(Axiom SHA) |
| **freshness authority** | required status check `admission-check` + `strict_required_status_checks_policy: true` | **그 검증 결과가 최신 base에 유효한지** — base가 B1→B2로 진행된 PR은 merge 차단(계획서 [3] 실측 대상) | GitHub ruleset(strict) — Axiom이 재구현하지 않음 |

- **필수 조합**: API 문서 실측상 strict는 status check ≥1에서만 작동 —
  `required_status_checks = ["admission-check"]` **1개 유지** + `strict=true`를 함께 설정한다.
  0으로 만들지 않는다(0+strict 성립 불가 → freshness 소멸). 2건 이상도 금지(단일화 —
  `admission-check` verdict job이 단일 required status context를 생산).
- **CI 단일 실행**: required workflow는 별도의 두 번째 검증이 아니라 admission 실행 자체의
  플랫폼 강제이며, verdict job `admission-check`가 그 실행의 required status context를
  생산한다(§8a).
- **Axiom merge_cli 재정의**(①′): `findRunsForHead`(`src/cli/merge_cli.nim:566`)로 required
  workflow run을 포섭하고 — `repository_id/path/sha` identity의 workflow run이
  `head_sha == H`에 success + verdict output 조건 충족(계획서 Phase 2) — verdict 조건 확인
  후 **freshness는 GitHub strict에 위임**한다. `RequiredChecks`/`RequiredWorkflowIds`
  (`merge_cli.nim:59-79`)는 admission-check 단일로 정합 유지. freshness를 Axiom 코드로
  재구현하지 않는다(계획서 Out of Scope — 중복 authority 아님을 인지하고 위임 유지).

### §3 ② certificate 의미 — certificate ∈ admission predicate, ≠ authority

- `certificate`는 **admission predicate의 필수 증거**(필요조건)이다. certificate는
  authority가 아니다 — certificate가 main을 변경하는 권위를 가지지 않는다.
- **체인**: `gateway evidence + certificate + identity equality → verdict GREEN → GitHub
  authorization to merge`. 실제 merge 권위 = GitHub ruleset(required workflow + strict +
  CODEOWNER) 위의 **native MERGE** 하나다.
- **착지 전 발급**: mint는 verdict GREEN 이전 DAG(admission-check 포함)에 포함되어 착지
  전에 ledger(`refs/heads/axiom/certificates`)에 cert(H)를 추가한다 — 착지 후 발급이 아니다.
  certificate-mint.yml은 `workflow_run` 후행 트리거를 제거하고 orchestrator caller
  context(§4)의 workflow_call 전용으로 재정의한다(구멍 15 반영 — certificate가 landing
  admission 밖에 있던 원인 제거).

### §4 ③ write boundary 계약 — TrustedWriterSet 의미 고정

`contents: write`는 **path-level capability가 아니다**(GitHub 토큰 권한은 저장소 단위).
따라서 "ledger only"는 token scope가 아니라 **계약**이다:

```text
mint job = B-pinned code만 실행
         + H는 data-only input
         + write destination = ledger(refs/heads/axiom/certificates) 한정
         + main 직접 mutation = 불가 (M-B: main 변경 = native MERGE만)
```

- 보장원(계약의 enforcement — token이 아니라 구조+검증):
  **(a)** mint가 실행하는 코드는 B-pinned(§5 Axiom SHA) 코드이며 CODEOWNERS @architect(§13)의
  review 대상 — 임의 PR head 코드는 mint job에서 실행되지 않는다;
  **(b)** H는 data-only input — H tree는 검사 대상(읽기)이며 mint 판정 경로에 실행 주체로
  들어오지 않는다;
  **(c)** M-B 결속(§1.3) — main 직접 mutation 경로 자체가 코드에 존재하지 않음.
- TrustedWriterSet(`config/trusted_writer_set.json:2-26` — contents:write 워크플로 전수
  검증, `tools/ci/verify_trusted_writer_set.sh`)의 의미를 위 4행으로 고정하고,
  certificate-mint.yml의 activation guard = orchestrator inputs(runId/runAttempt/head==H)
  + API 재검증으로 구현한다(계획서 Phase 2).
- **만족 증거**(계획서 [5]): mint 경로의 `refs/heads/main`/`updateRef` 코드 0건 + gateway
  job = read, mint job = write의 job 경계 실측.

### §5 SHA pin 원칙 — 2층 고정, mutable 참조 금지

- 전 workflow 참조는 `@<40-hex>`만 사용한다 — `@main`/branch/tag 참조는 0건(계획서 [8]
  grep 실측 대상). Axiom 내 `.github/workflows/*.yml`의 전 `uses:` 및 org
  `admission-gate.yml`의 전 `uses:`가 대상.
- org ruleset `type: workflows` 규칙의 **`sha` 필드**로 required workflow 정의를 고정한다
  (landing-integrity 패턴 — `canonical_run_graph.md:148-154`; ruleset에 sha 필드를 실어
  타깃 PR이 workflow 정의를 제거/변경할 수 없게 한다).
- **2층 고정** (변이 구분):
  - **Platform SHA** — orchestrator `Archright/.github/.github/workflows/admission-gate.yml`
    @<40-hex>(조직 `.github` repo — Axiom 파티션 밖, §9);
  - **Axiom SHA** — `admission-check.yml`·`certificate-mint.yml`·`runner-pool-acceptance.yml`
    등 reusable workflow @<40-hex>(Axiom repo). orchestrator가 Axiom SHA를 참조하므로
    회전은 양쪽 갱신이 필요하다(§7).

### §6 C2 — closure와 deriver의 역할 구분

> trustedCheckerClosure는 **실행 closure**(H에서 실제 실행되는 코드)이며,
> `derive_checker_closure`는 **별도의 derivation authority**(B에서 H tree를 분석하는
> trusted code, 실행 위치 = B, 분석 대상 = H)지만 **변경 시 동일한 ROTATION 절차를 요구한다**.

- 파일 분리는 불필요하다 — 둘 다 **pin 대상**이며 동일한 **rotation lifecycle**(§7)에
  묶인다. closure pin(`config/trusted_writer_set.json`의
  `trustedCheckerTreeClosure` — `{path: {mode,type,sha}}`, `git ls-tree` 산출; contents
  API `.sha` 금지)과 deriver 소스는 별개 객체이지만, 어느 한쪽이 바뀌어도 ROTATION으로만
  갱신된다.
- deriver 신규 파일: `tools/ci/derive_checker_closure.nim`(계획서 Phase 3 — 기계 도출
  `derived(H)==(B)==pin`, 미해소 → fail-closed §8b).

### §7 rotation lifecycle — 신뢰 교체 절차 하나

- 신뢰 교체(closure pin·deriver·Tier C 실행 코드·orchestrator SHA)는 **하나의 절차**다:
  1. **in-PR closure pin 원자 갱신** — ROTATION PR이 `old pin == derived(B)`(genesis 1회
     허용) ∧ `new pin == derived(H)`를 기계 판정으로 만족하고, subject Δ=0, changed ⊆
     allowlist(§13 3분류), CODEOWNER @architect 승인을 통과;
  2. **orchestrator SHA 회전** — architect의 `Archright/.github` PR로
     `admission-gate.yml`의 `uses:`/ruleset `sha`를 새 Axiom SHA로 갱신(Platform SHA 회전).
- **시스템 증설 금지**: 이 이상으로 구조를 늘리면 신뢰 계층을 Axiom 안으로 되돌리는 것
  (계획서 Out of Scope — "rotation 시스템 확장 금지"). SHA/closure 교체 lifecycle 절차
  하나가 유일한 갱신 경로다.
- **genesis 규칙**: 최초 pin 부재 시 **1회** 초기화만 허용(genesis — `old pin` 부재 상태에서
  `new pin == derived(H)`로 pin 설치), 이후 pin 부재는 무조건 fail-closed(red → merge 차단).
  genesis는 NORMAL·ROTATION 결정(§13)과 무관하게 1회 한정이다.

### §8 fail-closed 계약 2종

**(a) verdict job fail-closed**: verdict job(`admission-check`)은 `if: ${{ always() }}` +
`needs.*.result != 'success' → exit ≠ 0` FAILURE로 구현한다(GitHub 문서화 패턴 —
dependencies가 skip되면 `needs`는 자동 success를 얻어 merge를 막지 않으므로, 항상 실행되는
verdict가 각 dependency의 **실제 결과**를 개별 검사한다). skipped required check가 Success
처리되어 병합이 통과되는 허점(fail-open)은 이로써 차단된다. `always()`는 실행 순서를 흉내내는
장치가 아니라 **fail-closed 장치**다 — 순서 보장은 `needs` DAG와 mtime 기반 관측(계획서 [2])
으로 실측한다. polling/sleep은 금지(순서를 시간으로 추정하는 수단).
- verdict 평가 내용: admission predicate(gateway evidence + certificate + identity equality
  + NORMAL/ROTATION 자격 §13) — B-built `ax merge_cli Pass`(판정부는 B-pinned, §10).
- **U1 (2026-09-27 기록 — 실행 authority 단일화 계획 Phase 0)**: 자격(qualification)
  판정 위치 = **verdict job 단일**(계획서 L118 원안 — 실행 authority 단일화 계획
  black-hawk-carnage-rogue Phase 1 U1 이행). admission 쪽 `ax merge --dry-run`
  (`docs/evidence/canonical_run_graph.md` D4 — dry-run = 관측 기록)은 **관측 전용**으로
  재분류하며, 자격 판정은 verdict job에 일원화한다(단일 writer — Amendment A1).

**(b) deriver fail-closed**: `derive_checker_closure`는 정적 해석 가능한 의존성만 follow하고,
**미해소 의존성**(변수 경로·생성 바이너리·eval·PATH 등) 발견 시 **exit ≠ 0**(red) — "놓치면
인증을 거부"한다. 찾지 못해도 통과하는 "최대한 많이 찾는 도구"는 금지(찾지 못하면 인증 거부이지
pass가 아니다). `run:`·recipe 전수 파싱(`ci/checker.mk` recipe-walk + recipe identity —
판정 toolchain의 실행 열거를 closure에 포함, §10).

### §9 Trust Boundary 2층 + 보호 계층

**Tier C(실행 closure — "무엇을 실행하고 어떻게 판정하는가", 변경 = ROTATION §7):**

- `ci/checker.mk`(신규 — repository_surface.json CONTROLLED 등록 필수, 미등록 시 FROZEN
  default에 의해 ADD FAIL), `tools/ci/derive_checker_closure.nim`(신규, §6),
  `tools/ci/impact_closure_selector.nim`, `tools/ci/proof_reconcile_gate.nim`,
  `tests/gateway/all_gateway_runner.nim`, `nimble.lock`, recipe identity
  (`config.nims`·`config/effects.nims`·`src/gate`의 `config.nims`) + recipe-walk 확정 게이트
  소스의 judge 판정분.
- **workflow YAML은 Axiom closure 밖** — Axiom의 `.github/workflows/*.yml`은 플랫폼 SHA
  소관(§5 — org ruleset이 정의를 고정, orchestrator 회전 시 architect PR)이므로 closure
  members에 포함하지 않는다. **closure 팽창 금지**: H 실행 코드(판정에 개입할 수 있는
  코드)만 Tier C이며, 그 밖의 추가는 계획서 및 본 ADR 개정을 요구한다.

**Tier S(subject — "무엇을 검사하는가", 정규 PR):** `src/`·feature tests 등 정규 PR 변경
범위. subject 변경은 정상(candidate 방식)이고, Tier C 변경은 rotation이다. Tier P =
known_failing(`known_failing_gateway.txt` — CODEOWNERS @architect + witness/cert digest
결속, 계획서 Phase 3 3분류).

**보호 3층:** 1층 = 플랫폼 SHA(ruleset required workflow 고정) → 2층 = closure+deriver
(pin 3중 등식 + fail-closed) → 3층 = rotation(§7 절차). 구조 증설은 §7 금지.

### §10 Gate A 범위 — 판정 toolchain과 subject의 격리

- **판정 toolchain은 B-pinned** — verdict·mint·closure 판정에 실행되는 코드는 항상
  base(B) 버전(`ax merge_cli`·`ci/checker.mk`·deriver — §9 Tier C). **H는 데이터 전용
  input**이다(검사 대상이지 실행 주체가 아님).
- **gateway = 주체 검증**: gateway-shard·gateway-identity-gate·proof-reconcile은 candidate
  실행의 정당성(선택 범위·실행 기록·junit 집합 == 커밋된 landing 정책 집합
  `config/policy/landing_required_gateway_tests.json`(LG-001..014) — `ls` 파생 금지, plan
  Phase 3 재계층화로 과거 `union==86` 집합 계약은 역사적·Decision Record↔executed
  재확인 — `canonical_run_graph.md:75-81`)을 검증한다. 그 **산출물은 데이터로만 소비**된다
  (판정부가 재실행하지 않고 evidence/executed 기록으로 소비).
- **execution correctness ≠ checker correctness**: ROTATION PR의 green은 실행 가능성(새
  checker가 실제 실행되어 통과함)만 증명하며, checker의 올바름은 architect trust root
  (§0.9b Triple-Closure — 뮤테이션 하니스 → `static_gate_scanner.nim` 감사 → 직교 언어
  검증)의 영역이다. green이 checker 정당성을 증명한다고 주장하지 않는다.

### §11 identity 3계층

| 계층 | 판정 | 성격 |
|---|---|---|
| `testedTree == mergeTree == certTree` | verdict job의 착지 전 3중 등식(gateway `testedTreeDigest` → mergeTree 사전 검증 → witness → mint provenance 재검증 후 `certTree` 서명, INV-1/C1 +1) | **게이트 요소** — 불일치 = merge 차단 |
| `strict`(+required status `admission-check`) | GitHub ruleset | **stale 방지** — base 진행 시 BEHIND/BLOCKED(계획서 [3]) |
| `M.tree == certTree` | 착지 후 `git rev-parse M^{tree}` 대조 | **audit observation** — 게이트가 아님; 사후 관찰이 착지를 막지 않으며 불일치는 감사 경보 |

착지 전 게이트는 3중 등식 + strict로 닫혀 있고, 착지 후 관찰은 판정에 재진입하지 않는다.

### §12 스테이징 — 3단계 + ruleset 감지식 merge_cli

1. **PR-1(순수 추가적 구현 PR)**: `workflow_call` 트리거 추가(admission-check·certificate-mint·
   runner-pool reusable 전환), deriver·`ci/checker.mk`·closure pin·본 ADR 도입.
   `pull_request` 기존 경로와 기존 오케스트레이터 유지 — **자기차단 금지**(기존 경로가
   계속 통과해야 bootstrap이 성립).
2. **org 등록**: `Archright/.github/admission-gate.yml` 생성(SHA pin) + org ruleset
   `type: workflows` 등록(sha 필드) + probe(타깃 PR 제거 불가·job 권한 격리·ledger-only 동작).
3. **전환 PR**: ruleset 강제(required_status_checks=["admission-check"] 단일 + strict=true) +
   `merge_cli` 규칙 감지식 재정의 + 기존 pull_request 오케스트레이터·`workflow_run` mint
   제거(post-merge gateway 0 — 계획서 [7]).
- **merge_cli는 ruleset 감지식**: admission-gate required workflow 규칙이 있으면 새 모드
  (required workflow run 검증), 없으면 legacy(현행 경로 유지). **API error는 fail-closed**
  (감지 불능 = 거부), **규칙 부재는 legacy**(저장소에 강제가 없으면 현행 의미 유지). 이후
  probe PR(NORMAL — Tier S만, Δ≠∅) → freshness 실증 → rotation 실증(계획서 Phase 5 4-6).

### §13 의무 연쇄 — A1.2bis · A1.7 · J1–J4 · 3분류

- **A1.2bis(신설 개정)**: ADR-0017 Amendment A1.2(:129-134 — main 착지 `provenRequired(Δ)`
  만 실행)를 개정해, push@main의 runner-pool 실행을 **캐시 권한만**(`ci-bootstrap` + B-캐시
  save — `runner-pool-acceptance.yml:268,:291` 게이트 무변경, J3 soundness 유지)으로
  재분류하고, `provenRequired(Δ)` 선택(UNCERTAIN → full)은 **candidate(PR/선택 event)로만**
  이동한다. push@main의 select 판정 경로(`runner-pool-acceptance.yml:30,:48,:73`)는 caller
  event 판정으로 대체된다. main 착지 검증 의무 자체는 candidate 측 admission이 승계한다.
- **A1.7 체인**: ADR-0017 A1.7(:189-198) 정합 개정 대상목록에 본 개정(A1.2bis)이 추가되며,
  `docs/spec/incremental_ci_tiers_scheduling.md`·ADR-0019의 main 착지 행을 candidate
  admission 경로로 정합 갱신한다(본 ADR과 동시 번들 계획서 Phase 0/2).
- **J1–J4 의무 유지**: `docs/spec/ci_optimization_tcb_judgments.md:17-20` — J1 semantic
  parity·J2 evidence equivalence·J3 cache soundness·J4 worker determinism; VALID =
  J1∧J2∧J3∧J4 전부 PASS(:228-231). push@main 재분류는 J3에 결속되고(캐시 save는 증거가
  아니며 실행-의미론 입력도 아님 — :19), candidate 전환으로 생기는 실행 경로 변경은 J1/J2
  판정 대상이다.
- **3분류: Tier C / Tier P(known_failing) / Tier S(subject)** — C·P 변경 = ROTATION·
  승인 대상, S = 정규 PR. **closure 멤버 추가·제거 자체가 승인 대상**이다(Tier C 각 파일은
  CODEOWNERS @architect — 계획서 Phase 0; 멤버 변경 = rotation PR 필수).

### §14 ledger 동시성 계약

concurrent mint의 직렬화는 **기존 ledger writer 메커니즘에 위임**한다(새 trust authority
를 만들지 않는다). **감사 완료(2026-09-26)**: append는 REST Git Data API의
fast-forward-only CAS(`ledger_side_ref.nim:401-402`, `PATCH refs/heads/axiom/certificates`
`force:false`)로 **안전성 확보** — 동시 경합 시 422 원자 거부로 lost update·중복 엔트리
0건. 단 **liveness = LIVENESS-DEFECT**: 재시도 루프 0회였으므로 경합 패배 mint가
즉시 실패하고 재발화 없이 `certRequired`로 PR이 차단된다. 계약: **bounded
retry-on-conflict**(≤4회, conflict 상황만 재시도 — blob은 RFC-8785 결정론이라 멱등,
tip 재读后 재검증 포함, 소진 시 fail-closed)를 기존 `appendCertificate` 내부에 구현한다.
동일 토큰·동일 TrustedWriterSet·동일 REST 표면 — 새 trust authority 0건, `force:false`
불변식 유지. (`tests/verification/test_attestation.nim` concurrency 케이스로 검증.)

## Consequences

**긍정:** main 변경 주체가 native MERGE 하나로 단일화되고(M-B 실측과 정본 선언 정합),
gateway 실행이 candidate admission에 결속되어 post-merge 재검사가 구조적으로 제거된다.
execution identity(required workflow @SHA)와 freshness(strict)를 GitHub가 강제하므로
Axiom이 중복 구현할 authority가 없다(중복 authority 0건 — 하지만 2권위는 동일 실행의 서로
다른 플랫폼 제어이며 "중복"이 아니다). mint가 admission DAG에 포함되어 certificate가 착지
전 발급되고 predicate의 필수 증거로 소비된다. write boundary는 token이 아닌 계약(B-pinned
code + H data-only + M-B)으로 보장된다.

**부정(residual):** Landing App CAS는 정본 경로가 아니게 서술만 정정되고 운영 실측은
없는 상태로 유지(DEBT#462 무결합). strict는 GitHub 플랫폼에 위임되므로 Axiom 측
fail-closed 실측(계획서 [3]) 전까지 freshness 차단은 관측 대상이다. org ruleset·조직
`.github` repo 설정은 agent가 아닌 architect 절차(Phase 1 org 작업)를 요구한다.
`always()` verdict는 성공/실패 양방향 관측(계획서 [2])으로만 실증 가능.

## 잔여 한계 (Residual Limits)

- **계획서 실증 의존**: 4중 등식·freshness 차단(BEHIND/BLOCKED)·post-merge gateway
  0·mutable ref 0은 착지 후 운영 실측(계획서 Completion Evidence [0]-[9]) 전까지
  주장이 아닌 예정 계약이다. 본 ADR의 green = 구현 PR의 CI 성공은 bootstrap이며
  완료 증거가 아니다.
- **platform SHA 회전 인간 의존**: orchestrator/ruleset 갱신은 architect PR 절차이므로
  rotation 원자성의 플랫폼 측은 GitHub 기능에 위임된다(Axiom이 강제하지 않음).
- **범위 밖 (계획서 Out of Scope)**: DEBT#462/Landing App CAS 도입, rotation 시스템 확장,
  closure 팽창, Layer 0/Layer 1 축소, B-캐시 writer 제거·캐시 키 재설계(J3), PR 측 B-빌드
  3회 중복, J3 circularity 선행 FAIL, 릴리즈 full L2(M-E), landing-integrity·측정 평면,
  freshness의 Axiom 재구현. AGENTS.md·`src/gate/runners/import_encapsulation_gate.nim`·
  `config.nims`(§-1)는 불변.

## Amendment A1 (2026-09-27): §3 certificate·발행 authority 보강 — 실행 authority 단일화 계획 Phase 0

> 실행 authority 단일화 계획(black-hawk-carnage-rogue, rev.7)의 Phase 0 ADR 연동이다.
> 본 amendment는 §3(certificate 의미)·§14(ledger 동시성)의 해석을 보강한다 — 본문을
> 다시 쓰지 않으며, append로만 남는다. 근거 = 계획서 "배경(실측 + 반박 판정)"·"D6
> 원자성 규칙(3분기 reconciliation)"·"설계 원칙(ADR-0026 — 규칙 1–10 + 6문항)".

1. **prepare(발급)는 gateway 무관**: mint의 `prepare` cert 발급은 gateway 결과와
   독립적으로 진행된다 — 선행 조건 = admission 완료(`needs: [admission]`) + admission
   lane B-결속 바이트 소비 (C5/C1 계약 개정 2026-09-29 — write-tier 자체 빌드 계약
   예외 C1 폐기, `docs/adr/0026-execution-authority-unification.md` §3 개정문;
   D1행 해소 `docs/evidence/canonical_run_graph.md:106`).
   gateway와 병렬이며, 발급 authority = single build site(admission lane) 1개(계획서 [B1]).
2. **publish(ledger append) = gateway+prepare 시간·데이터 이중 결속 후 발행**:
   `needs: [prepare, gateway]` — **시간 인과**(보조): append 타임스탬프 ≥
   max(gateway, prepare).completed; **데이터 인과**(핵심 — 같은 후보의 성공임 증명):
   (a) gateway run.headSha == cert.headSha ∧ (b) gateway canonical tree identity ==
   re-derived cert.certTree ∧ (c) gateway conclusion == success. (b)는 "digest가
   같다"가 아니라 **동일 canonical identity 검증**이며 — 기본 해 = tree-identity
   라인의 canonical tree SHA(`testedTreeDigest` — `IDENTITY: OK … tested tree ==
   merge candidate tree` 실측 계열) — semantic domain 확정은 Phase 2 구현의 선행
   게이트다(확정 전 (b) 구현 금지, 계획서 위험 ⑤). append provenance = {cert_sha256,
   gateway run_id, gateway headSha, gateway tree identity, conclusion=success,
   field-binding 통과}.
3. **CAS 3분기 reconciliation**: publish append — 성공 → 엔트리 1 / 실패 → 재조회
   → record 재계산 정당성(§14 유지) 성립 → PASS(0) / 불성립 → FAIL-CLOSED —
   재시도 루프 내부의 reconciliation이며, §14의 bounded retry-on-conflict(≤4회·
   conflict 상황만)·`force:false` 불변을 유지한다(소진 시 fail-closed).
4. **cert ≠ landable**: certificate는 bounded 증거((B, H, evidence)에 대한 서명)이자
   **subject-certification authority**일 뿐 — 착지 가능 객체(landable)가 아니다.
   착지 authority = native MERGE 단일(§1 M-B 유지) — cert 발행 여부는 착지 여부를
   결정하지 않는다(반박 C1~C6·cert authority 판정).
5. **verdict append 폐기**: verdict·post-verdict의 ledger append는 **발행(publish)
   단일 writer 위반**으로 폐기한다 — verdict는 판정과 required status context 생산
   (§8a)만 담당하고, 원장 append는 publish 단일 경로만 존재한다(계획서 [B1]
   "ledger record → authority = publish 단독 · append exactly-once").
6. **실측 앵커 (bounded historical record)**: side-ref 원장(2026-09-27 측정 —
   ledger tip `7b2cd8363`, 기준 origin/main `8e027c065`) **104건 중 12건 미착지
   subject cert** — cert 발행(104건)이 착지(92건)를 보장하지 않음의 실측. 원장은
   append-only이므로 수치는 계속 증가하며, 이 값은 측정 시점의 bounded record다.

## Amendment A2 (2026-09-27): §13 회전 allowlist 자기모순 해소 — minimal consistent set 확정

> Agent-A 발견(PR #295 — 2026-09-27 STOP-BLOCKED)에 근거한 개정이다. §13 3분류의
> 회전 allowlist가 active 게이트(landing-integrity ATOMICITY · check-debt · 회전
> 테스트 동반)와 자기모순을 이뤄 회전 PR이 **구조적으로(by construction)** 통과
> 불가능함을 확인하고, allowlist를 최소 정합 집합으로 개정한다. 본문을 다시
> 쓰지 않으며, append로만 남는다.

1. **자기모순 3단계 (실측 인용)**:

   - **① ATOMICITY (org workflow)**: `Archright/.github/.github/workflows/
     landing-integrity.yml` Job 2 —
     "if head modifies either file, both must be in the PR diff (else fail-closed)"
     (`.github/workflows/admission-check.yml`의 blob sha가
     `trusted_writer_set.json`의 `trustedAdmissionWorkflowSha`와 일치해야 하며,
     tws ↔ admission-check.yml은 **동반 수정 강제** 페어). 회전 pin
     `trustedCheckerTreeClosure`는 `config/trusted_writer_set.json` **내부**
     (:42)에 있으므로 **모든 회전 PR은 tws를 건드리고 → `admission-check.yml`
     동반이 필수**가 된다.
   - **② 현행 allowlist (§13)**: `closure pin@B keys ∪ docs/adr/** ∪
     config/trusted_writer_set.json`(구현: `src/cli/merge_cli.nim`
     `rotationAllowlistOk` :758-768, `RotationPinBPath` :122, `RotationAdrGlob`
     :124 — pin keys는 비-YAML closure members만이며 워크플로 경로를 포함하지
     않는다). `admission-check.yml`·`certificate-mint.yml`·회전 동반
     데이터·회전 테스트는 pin keys에도 docs/adr/**에도 **없다** → 허용 불가.
   - **③ 결론**: active 게이트 아래 회전 PR은 `allowlistOk=false →
     ROT_ALLOWLIST → qualification NONE → verdict FAIL`이 **성립불능** —
     실측: 게이트 활성화 이후 회전-class PR 착지 **0건**(Agent-A 검증) +
     PR #295(2026-09-27) STOP-BLOCKED(verdict 로그
     `allowlistOk:false, changed:[9 files]` — admission-gate 런 36306636538).
     추가 순환: closure 멤버 코드 변경은 check-debt 게이트가
     `data/architecture_debt.json` 재생성을 강제하고(GATES_FAST), 회전 테스트가
     자연 동반되는데 이들도 allowlist 밖 → 동일 교착.

2. **개정 — 회전 변경 허용 집합 (minimal consistent set)**:

   ```
   rotated 변경 허용 집합 = closure pin@B keys (== trustedCheckerTreeClosure)
     ∪ docs/adr/**
     ∪ config/trusted_writer_set.json (pin 자체)
     ∪ 신뢰 워크플로 페어: .github/workflows/admission-check.yml,
        .github/workflows/certificate-mint.yml
        (근거: landing-integrity ATOMICITY가 admission-check.yml을 pin 페어로
         강제 — 현 allowlist와의 자기모순 해소; 이 둘은 gate의 판정·발행 배선이며
         SHA-pin(callee)·ATOMICITY·trustedAdmissionWorkflowSha 쌍으로 이미 보호)
     ∪ 회전 동반 데이터: data/architecture_debt.json, data/nimtry_baseline.json,
        data/quality_gate_baseline.json (2026-10-14 추가 — quality-gate checker의
        Static-First 래칫 baseline; 멤버 파일 정직 개선 + scoped 재동결
        (--files --update-baseline)이 클로저 회전과 자기 baseline을 동반 —
        nimtry_baseline과 동일 mandatory-companion급, nimtry_evaporate §3.0-9 선례)
        (근거: check-debt가 closure 코드 변경에 arch anchor 동반을 강제 —
         없으면 push 자체가 불가능한 순환 모순)
     ∪ 회전 동반 테스트: tests/cli/test_merge_cli.nim,
        tests/verification/test_attestation.nim
   ```

3. **해석 확정**:

   - **(i) NON-member production `src/` 변경은 여전히 allowlist 밖** — 회전으로
     흘러들어오지 못한다(기존 의도 유지: 회전은 기존 closure pin의 갱신·문서화
     경로이며 허용 집합이 범위 팽창 수단이 아니다).
   - **(ii) allowlist는 closure 변경(closureEqual=false)이 실제 발생한
     ROTATION 경로에서만 평가**된다 — NORMAL 경로(closureEqual=true)에서는
     vacuous-true(`adjudicateRotation` :784-791 — ①② 미평가). 즉 NORMAL PR의
     정상 변경(예: `certificate-mint.yml` 구현 변경이 closure에 영향 없는 경우)은
     이 allowlist의 영향을 받지 않는다. **(Amendment D, 2026-10-10: ①②만
     vacuous로 유지 — ④(pin anchor)는 NORMAL을 포함한 전 경로에서 사실로
     평가되며 그 거부는 Pass 2.75가 단일 소유한다.)**
   - **(iii) 다른 companion path 추가**는 향후 회전 실측 시 동일한 개정 경로
     (본 amendment 스타일)로만 한다 — 이번 목록은 실측된 교착 3종(ATOMICITY
     페어 · check-debt · 회전 테스트)에 한정한 최소 집합이다.
   - **(iv) 코드 동반 변경 필요**: 본 amendment는 ADR 텍스트 개정이며, 코드 측
     `src/cli/merge_cli.nim` `rotationAllowlistOk`(:758-768)는 현재 pin@B
     keys ∪ docs/adr/** ∪ pin 파일만 허용한다 — **개정 목록과 불일치하므로
     상기 6개 경로를 추가하는 코드 확장이 후속으로 필요하다**(이 문서 착지만으로
     회전 게이트가 열리지 않음). 코드 변경은 본 ADR 개정 경로로 판정되며,
     코드 목록이 ADR 목록과 정합될 때까지 회전 PR은 여전히 fail-closed다.

## Amendment A (2026-09-28): M-B 재봉합 — GitHub native MERGE 단일 authority · thin actuator (plan rev.7 trust-layer-isolation Phase 0)

> trust-layer-isolation 계획(rev.7) Phase 0의 ADR 연동이다. §1 M-B를 재봉합
> 하고 착지 실행 경계를 **단일 native-merge PUT의 얇은 actuator**로 축소한다.
> 본문은 다시 쓰지 않으며 append로만 남는다. 근거 = 계획서 Phase 0 (ADR-0025
> Amendment (M-B 재봉합 8불변), 얇은 actuator, 4보강 A1–A4, E1–E3).

**1. M-B 재봉합 — 8불변** (§1 M-B를 이 8개로 재확정한다):

```text
1. Landing App은 main ref를 변경하지 않는다
2. Axiom verdict는 merge eligibility만 판정한다
3. required check는 정확히 하나다
4. strict freshness 하 verified_B == current_main_tip
5. merge strategy = merge commit
6. parents(M) = [B, H]
7. tree(M) == certTree
8. MERGE 이후 landing qualification/proof를 재실행하지 않는다.
   post-merge workflow는 continuity/audit observation만 수행하며
   landing authority나 acceptance authority가 아니다.
```

- 불변식 1 실행: `src/cli/landing_cli.nim`의 CAS 경로 전부 제거 —
  `updateRefs`/`beforeOid`/`fetchGitHubMergeTree`/`createCasCommit`/
  `createTempRefAt`(및 GraphQL read `resolveMainRefIdentity`·temp-ref
  DELETE) 0건 (E1 (a)-(c)). `config/app_landing_binding.json`·Landing App
  자산은 **standby/non-authoritative** 서술로만 정정 (DEBT#462 무결합 —
  계획서 Out of Scope 유지).
- 불변식 2·3·4: verdict job `admission-check` 단일 required check — Axiom
  verdict는 eligibility만 판정(GitHub required-check acceptance semantics는
  플랫폼 소유 — R13b), freshness는 GitHub strict에 위임.
- 불변식 5-7: 단일 actuation `PUT /pulls/{n}/merge` (merge_method=merge) —
  H ⊇ B (compare "ahead") + main tip == B 하에서 parents(M)==[B,H] ∧
  tree(M)==tree(H)==certTree가 기계적으로 성립. behind/identical/diverged는
  fail-closed abort (로컬 merge-tree 구성 금지 — E1 (c)).
- 불변식 8: post-merge Pass 7/8(merge-commit shape · verifyContinuity)은
  **관찰**일 뿐 — 재실행 qualification/proof 없음, fail-visible backstop (A4).

**2. 얇은 actuator — merge API `sha` = head pin only, base CAS 없음**:

- `PUT /repos/{o}/{r}/pulls/{n}/merge` body = `{merge_method: "merge",
  sha: <headSha>}` — `sha`는 **HEAD PIN ONLY**. merge API에는 base
  compare-and-swap이 **없다** (과거 CAS 전제였던 beforeOid=⊥).
- base 결속 실질 보장 = **A1**(비-bypass actuator identity) + **ruleset
  strict**(merge 평가 시점 enforcement). A3(`cert.baseSha == main tip`
  preflight, `fetchMainTipOid` + `compareStatus`)는 **관측**이며 원자적
  freshness guarantee가 아니다 — 관측과 평가 사이 main 이동은 GitHub
  strict가 merge 시점에 차단한다 (계획서 Phase 0 "merge API `sha` = head
  pin only").
- 자기 소유 merge authority = 0 (E1 (d)): self-ref mutation·local
  merge-tree·local CAS 전부 부재 — `src/cli/merge_cli.nim`의
  `performMerge`가 유일 actuation (`runMergeCli`/`runMergeActuatorCli`/
  `runLandingFlow` 3개 호출부는 전부 이 한 proc으로 수렴).

**3. A1 — actuator identity**:

- 불변식: **`landing actuator identity ∉ effective bypass actors`**.
- 현행: merge 호출은 `GITHUB_TOKEN`(env, ruleset 적용 identity) 사용 —
  Landing App installation token·`config/app_landing_binding.json` 미사용
  (CLI가 이 파일을 읽지 않음). bypass actors 실측: production main ruleset
  (id=20303214) `bypass_actors = []` (`docs/evidence/canonical_run_graph.md`
  D1) — 현재 충족. bypass membership 판정은 플랫폼 소유이므로 Axiom 코드가
  재구현하지 않으며, E3 실측(`bypass_actors` 재확인)·A2 사전실측으로만
  결속한다.

**4. A2 — 사전 ruleset 실측 fail-closed (R14)**:

- merge PUT **이전에** live rulesets(`GET /repos/{o}/{r}/rulesets`,
  `fetchRulesets`)를 읽고 다음을 실측하지 못하면 abort (fail-closed):
  `required_status_checks[]`에 `context == "admission-check"` ∧
  `strict_required_status_checks_policy == true` ∧
  `integration_id == canonical source integration` (**15368** — GitHub
  Actions app id; production ruleset live 실측값,
  `canonical_run_graph.md:133`).
- **integration_id는 필수 조건** (R14): entry에 integration_id 미설정 =
  E3 FAIL — Axiom 측 해석 검사만으로 source binding을 성립시키지 않는다.
- 구현: `merge_cli.rulesetAdmissionRequirementOk` (순수 판정) —
  `runMergeActuatorCli`·`runMergeCli`·`landing_cli.runLandingFlow`의 PUT
  직전에 호출, 불충족 = `RULESET_UNBOUND`/`A2_UNBOUND` (abort).
- canonical integration id는 `merge_cli.CanonicalCheckIntegrationId`
  상수(15368)로 결속 — `RequiredChecks`/`RequiredWorkflowIds`와 동일한
  code-side SSOT 미러 패턴이며, 정책 SSOT(`merge_admission.json` v1.9.0
  서술)와 이 ADR에 동일 값을 이중 기재한다. config 필드 신설은
  `proof_unit_consistency_gate` (f.3)류 Tier C cross-invariant 확장을
  요구하므로 Phase 0 범위 밖 — 상수+SSOT 이중 기재를 정합 경로로 채택.

**5. A4 — post-merge continuity audit 유지**:

- `resolveMergeShapeApi(L)` + `verifyContinuity(L, cert)` (Pass 7/8) —
  관찰일 뿐 authority 아님 (불변식 8). 불일치 = fail-visible (journal
  `CC_ERROR`/`LANDED_OBSERVATION_MISMATCH` 기록 후 비-zero 종료), 착지는
  이미 발생했으므로 landing 판정에 재진입하지 않는다.

## 연쇄 갱신 문서 (동시 번들 — 계획서 Phase 0/2)

- Amendment A (2026-09-28, 본 절) 코드 결속: `src/cli/landing_cli.nim`
  (CAS 경로 제거 · thin actuator), `src/cli/merge_cli.nim`
  (`performMerge` 복원 · A2 `rulesetAdmissionRequirementOk` ·
  `CanonicalCheckIntegrationId=15368` · rotation allowlist 확장),
  `config/policy/merge_admission.json`(v1.9.0 — native MERGE 서술 전환),
  `config/app_landing_binding.json`(standby/non-authoritative 서술 전환)

- `docs/spec/merge_admission_controller.md` — :33,:195 Owner 결정 #11 서술을 CAS-only로
  정정, §11 착지(계약 자연 수렴 — native MERGE) 문구 정합
- `config/app_landing_binding.json:5` — CAS-only 서술 정정
- `docs/spec/repository_surface_contract.md` — Owner 결정 #11(:144-160) 문구 정정 + 신규
  결정 기록(#17 — 본 ADR)
- ADR-0017 — A1.2bis 개정 추가 · A1.7(:189-198) 대상목록 갱신
- ADR-0019 · `docs/spec/incremental_ci_tiers_scheduling.md` — main 착지 행을 candidate
  admission 경로로 정합 (A1.7 체인)
- `docs/evidence/canonical_run_graph.md` — :73 push@main 발화 행을 "캐시 권한만"으로 갱신,
  required workflow(admission-gate) 행 추가
- `docs/spec/ci_optimization_tcb_judgments.md` — 본 ADR 참조 추가(J3 결속 · candidate
  전환 J1/J2 대상 명시)
- 신규 — `ci/checker.mk`·`tools/ci/derive_checker_closure.nim`(Tier C 실행 코드),
  config/trusted_writer_set.json `trustedCheckerTreeClosure` pin(ROTATION 절차로 갱신)
- 담당 등록(메인 에이전트): `config/repository_surface.json` CONTROLLED —
  `"ci/checker.mk"`, `"tools/ci/derive_checker_closure.nim"`,
  `"docs/adr/0025-gateway-landing-authority.md"`(FROZEN default = 미등록 시 ADD FAIL)

## Amendment B (2026-09-29): A1.2bis push@main 캐시 권한 폐기 — workflow_run 단일 씨딩 writer · tree-OID 키 결속

> CI 정본화 계획(① pre/post 중복 계산 제거 · ② 머지 후 CI 최소화 · ③ GitHub 중복 재구현
> 제거) 승인에 근거한 개정. A1.2bis(:306-311)의 "push@main = 캐시 권한만" 구조를
> **트리거 자체 폐기**까지 진행한다.

1. **push@main 트리거 폐기**: `runner-pool-acceptance.yml`의 `push: branches:[main]`과
   ci-bootstrap의 push 전용 컴파일·B-save·save-side 지문 manifest 단계를 제거한다 — 머지
   이벤트의 Actions 실행 = 0(착지 = 순수 GitHub 네이티브 ref 이동).
2. **단일 씨딩 writer 이관**: B-cache write 권한은 `workflow_run` 트리거
   `ci-cache-publisher`로 이관한다(trigger = admission-gate run completion, job-level
   `cache-mode: write`). 퍼블리셔 검증 체인(run path 결속 · conclusion success · fork 제외 ·
   tree OID를 run object에서 도출 · 아티팩트 manifest sha256 대조)을 통과한 **가속 산출물만
   재발행**하며 계산·판정·테스트 0 — J3(캐시 = 가속, 증거 아님) 유지.
3. **tree-OID 키 결속**: B-cache identity를 commit-SHA → tree-OID로 결속한다(동일 트리 = 동일
   키 — M6 결정성과 정합; synthetic merge ↔ landed merge 간 false MISS 소거 = 중복 재컴파일
   제거의 근본 원인 철폐).
4. **잔여 위협·실패 모드**: `docs/spec/github_delegation_residuals.md`에 기록(§0.5). Phase 0
   linchpin 실증(workflow_run이 admission-gate 완료에 발화하는가) 실패 시 push@main
   재발행 fallback(계산 0 · 초 단위 I/O 1)으로 회귀한다 — 결정 권한은 본 amendment.

## Amendment C (2026-09-30): landingFloor 비준 공백 · EMPTY 모순 해소 · mint [B2](c) 3-way identity 재조정 메모 · selector B-pin 잔존 신뢰 경계 (PR-B epoch cutover 문서 트랙)

> 계획 "검증 비용 = 증명 필요 집합"(3-PR, 본 worktree = PR-B)의 문서 트랙 개정. Epoch 기록:
> `docs/evidence/epoch_record_oracle_select_2026-09-30.md`(Freeze `ci-frozen-2026-09-30` / Record / Tombstone — §2.5 단계 1–3).

### §C.1 floor 면제 비준 기록 — 비준 의사결정 0건 + 표면 모순 해소

1. **비준 공백**: `landingFloor=true`(`tools/ci/impact_closure_selector.nim:1414` — 병렬 편집 중 라인 이동 가능)에 대한 비준 의사결정은 **0건**이다 — 2026-09-30 grep 실측: `landingFloor` 토큰은 오직 `tools/ci/impact_closure_selector.nim`에만 출현하며 `docs/adr/*`·`config/decision_binding.waiver.*` 0 hits. 이 하드코딩은 계획(Phase 2)과 N+6 SL-10 런 실측(`landingPolicyFloor=true` — `docs/evidence/canonical_run_graph.md:314`)으로만 존재했고, 정식 비준 기록(ADR 문단·waiver 항목)이 없었다. 본 절이 그 사실을 명시적으로 기록한다.
2. **표면 모순 (EMPTY 의미 상반)**: 동일 "EMPTY" 조건에 대해 — `ci/checker.mk:191,:204-205`("Junit 없음(junit_files=0, EMPTY 모드 포함) = 전 항목 not-executed → FAIL — 착지 집합은 스코프 선택기와 무관하게 실행되어야 한다", EMPTY=FAIL·fail-closed) vs `.github/workflows/runner-pool-acceptance.yml:661-666`("mode=none / selected-W8-미포함: shard 0개 실행 → identity-gate는 통과 처리 (EXPECTED_GATEWAY_TESTS='EMPTY')", EMPTY=PASS·fail-open).
3. **해소**: **"영향-공집합 후보는 floor 면제"** — 검증된 oracle evidence(`derivedEmpty=true`, `axiom/oracle-evidence/v1`)로 영향-공집합이 증명된 후보만 floor에서 면제되고, 그 외 candidate는 floor(무조건 착지-잡 실행)가 유지된다. 두 게이트 표면의 관찰 조건이 분리되어 모순이 해소된다(ADR-0017 Amendment A2.4).
4. **SL-09 승격 전 선행 조건**: 조건부식 교체 후 **SL-09 승격**(scope_sl09 게이트 — gateway-shard×8·gateway-identity-gate·proof-reconcile 발화 복원) 전에 두 표면의 EMPTY 의미를 단일화(정합)해야 한다 — DEBT#470으로 등재.

### §C.2 mint [B2](c) 3-way identity 재조정 메모 (SL-0713/SL-09 승격 전 조건)

- **현황**: `testedTree == mergeTree == certTree`(본 ADR :282 — INV-1/C1; `src/cli/cert_cli.nim:1113`) — mint-publish [B2](c)는 candidate마다 certificate 발행을 요구한다(certRequired — selector 주석: "mint-publish [B2](c) fail-closed rejects it"). 현행 floor(`landingPolicyFloor=true`)는 "모든 candidate에서 gateway lane 실행·cert 존재"를 무조건 보장하여 [B2](c) 결속을 유지했다.
- **재조정 필요**: PR-B의 조건부식(`lgPolicyNonEmpty ∧ ¬oracleDerivedEmpty`) 전환 후, derivedEmpty 경로(mode=none, docs-only) candidate는 착지-잡을 실행하지 않는다 — mint-publish [B2](c)가 mode=none candidate에 대해 **어떻게 유지되는지**(① 증명 필요 집합 ∋ docs-only candidate의 cert 발행 경로 유지 여부, ② floor 면제 candidate의 cert 면제 근거, ③ 3-way identity 등식의 mode=none 대응)를 **SL-0713/SL-09 승격 전에 재조정 메모로 확정**해야 한다. **3문항 확정 완료 — §C.5(2026-10-01, SL-0713 epoch N+7 승격 트랜잭션 동봉)**. 3-way identity 등식 자체는 무변경 유지(변경 시 별도 ADR).

### §C.3 잔존 신뢰 경계 등록 — selector 후보-트리 빌드 (B-pin 범위 밖)

- selector(`tools/ci/impact_closure_selector.nim`)는 select job에서 **런타임에 후보 트리(candidate checkout)로부터 컴파일**된다. `trustedCheckerTreeClosure`(본 ADR §6)가 소스 blob을 B-pin하나(selector blob `cc85db420…`), **binary의 생성 주체는 후보 트리**이다. "오라클·게이트 바이너리를 B(base sha) 전체 trusted tree에서 컴파일"하는 3-PR 계획에서 **selector 자체의 B-pin은 범위 밖 유보**로 등록한다(DEBT#467).
- **fail-open 아님 명시**: selector는 결정 보조(decision envelope — oracleEvidence 소비·검증만, 자기참조 금지 — ADR-0017 A2.1)이며, 검증 verdict authority가 아니다.

### §C.4 연결 (계획 Phase 3 항목 (0))

- Freeze/Record/Tombstone: `docs/evidence/epoch_record_oracle_select_2026-09-30.md` §1–3 — freeze tag `ci-frozen-2026-09-30`(annotated → `56a7ab1ef`), record(runner-pool blob `1c342f0a…` · pin `fa576733…` 일치), tombstone(landingFloor=true 종료 선언 — 우회·면제·required-check 제거 아님).
- DEBT#466(b+ Known-branch witness) · DEBT#467–470 · ADR-0017 Amendment A2 · C15 부록 D(`docs/spec/canonical_execution_semantics.md`) · tiers Amendment(`docs/spec/incremental_ci_tiers_scheduling.md`).

### §C.5 mint [B2](c) 3-way identity 재조정 메모 — 확정 (2026-10-01, SL-0713 승격 선행 해소)

> §C.2 자리표시의 3문항 확정. 기록 위치 근거: `docs/evidence/epoch_record_oracle_select_2026-09-30.md:55`("mint [B2](c) 재조정 메모: ADR-0025 Amendment C §(5)"). 3-way identity 등식(`testedTree == mergeTree == certTree`, :282 — INV-1/C1) 자체는 무변경 — 아래는 등식이 mode=none candidate에서 **어떻게 유지되는지**의 대응 확정.

1. **① 증명 필요 집합 ∋ docs-only candidate의 cert 발행 경로 — 확정(유지)**: `certRequired`(`config/policy/merge_admission.json` v1.6.0)는 mode와 무관하게 **모든 candidate**에 적용된다 — `MergeAdmissible` Pass 2.96은 `certRequired`에서 NO_CERT(missing ≠ valid empty)를 판정하며(`src/cli/merge_cli.nim:717,:1184,:1200,:1656`) mode=none 면제는 landingFloor(착지-잡 실행 의무)에만 적용된다(selector `landingFloor = lgPolicyNonEmpty ∧ ¬oracleDerivedEmpty` — `tools/ci/impact_closure_selector.nim:1542`). docs-only(derivedEmpty) candidate도 증명 필요 집합에 잔존하고 mint 체인(prepare → publish — org admission-gate caller가 stage별 1회 호출, publish는 prepare+gateway 완료 후 DAG)이 candidate마다 발화한다 — verdict K 체인 `admission ∧ mint-prepare ∧ mint-publish ∧ gateway` 4-leg 전부 유지(epoch_record_oracle_select:54 · canonical_run_graph.md:328 실측).
2. **② 면제 근거 — floor 면제만, cert 면제 없음**: floor 면제의 유일한 근거 = 검증된 independent oracle evidence(`axiom/oracle-evidence/v1` — 5축 전부 deltaAbsent/unchanged → `derivedEmpty=true`, `derivationDigest == sha256(정본 문서 minus derivationDigest)`; ADR-0017 Amendment A2 비준 2026-09-30; selector `loadOracleEvidence` 검증 실패 = exit 2 full 폴백 — mode=none 불발행, fail-closed). 면제 범위 = **gateway lane 실행 의무(착지-잡)뿐** — certificate 의무는 어떤 경로로도 면제되지 않는다(certRequired 무조건; Pass 2.96 mode 무관). 실측 근거: CE#17 mode=none envelope(`decision.json = mode=none ∧ ciBootstrap=false ∧ landingPolicyFloor=false ∧ derivedEmpty=true` — epoch_record_oracle_select:162).
3. **③ 3-way identity 등식의 mode=none 대응 — 확정(등식 유지 · lane 결론 leg 재해석)**: mode=none candidate에서 등식의 세 고리는 mode 무관하게 **같은 subject에서 파생**된다 — (a) `testedTree` = select job의 `tested-tree-digest`(`HEAD^{tree}` — runner-pool-acceptance.yml:209 "mode(both/none)와 무관한 invocation identity", scope_sl10 게이트 발화 — 실측: mode=none 런 36770241367도 `tested-tree-digest` 산출), (b) `mergeTree` = tree(github.sha) by-object 재유도(P5), (c) `certTree` = 동일 subject(B, G) 서명. **[B2](c) lane conclusion leg의 mode=none 대응**: lane의 판정 job = `gateway / select`(candidate마다 실행 — mode=none도 exit 0 정상 판정). 실측(런 **36770241367** — S #409, mode=none 풀 사이클): `gateway / select=success` · `gateway / ci-bootstrap=skipped` · `gateway / gateway-shard=skipped` · `gateway / candidate-build-arm=skipped` · `gateway / gateway-identity-gate=skipped` · `gateway / proof-reconcile=skipped` — **select가 내린 mode=none 판정의 착지-잡은 jobs API에 conclusion=skipped로 materialize**한다(상태: completed/결론 skipped). skipped lane job = mode=none 판정의 **기대 결과**이지 lane 실패 아님. **엔진 시행**: certificate-mint.yml (P6)이 이 대응으로 갱신(2026-10-01, SL-0713 승격 PR 동봉 — G2b path 1 승격 클레임): (i) lane 존재(≥1) ∧ (ii) `gateway / select == success` ∧ (iii) lane job 전부 conclusion ∈ {success, skipped} ∧ (iv) skipped 존재 시 — B-tree epoch manifest `notYetImplementedSlices ∋ SL-09`(미승격 slice 잡) **또는** ci-select-decision envelope `mode == "none"` **기계 검증 필수** — 부재/불일치 = fail-closed. 비-mode=none candidate의 skipped·실패·부재는 전부 차단(검사 약화 아님 — §C.1 해소와 정합). SL-09 승격 후에는 (iv)의 SL-09 항이 사라지고 mode=none 항만 남는다.
4. **C11 실증 의무**: 위 대응은 승격 후 mode=none candidate 1건의 verdict K 체인 성공으로 운영 실측 확정한다(docs-only acceptance PR — 본 메모의 최초 실소비자). 실패 시 fail-closed(발행 차단 → NO_CERT 착지 차단)로 표면화되며, freeze epoch(`ci-frozen-2026-09-30`)로 롤백 판정한다 — 묵시적 회귀 없음.

## Amendment D (2026-10-08): publisher lane identity 게이트 재범위화 — freshness는 플랫폼 권한으로 위임, executed-subject identity만 유지 (R10 재판정 · 결정 바인딩)

**결정**: `ci-cache-publisher.yml` lane 검증 게이트의 `tree(manifest build_sha) ==
tree(run.head_sha)` 등식을 **실행 주제 identity 결속**으로 재범위화한다. 이 Amendment가
`docs/spec/github_delegation_residuals.md` R10 제거 조건의 "별도 결정 바인딩"이다.

- **제거되는 판정**: "content identity not landable as tested"(ahead invariant — PR
  최신성·착지 가능성 판정). 이는 GitHub ruleset(`strict_required_status_checks_policy`)
  + merge queue의 권한이며, 메모 계층이 이를 재구현하는 것은 authority leakage였다
  (권한 경계: "각 계층이 자기 권한 밖의 의미론을 제거". 선례 — `merge_cli.nim`
  "PROVENANCE only, not a freshness decision", `landing_cli.nim` "tip==B observation
  removed — platform delegation").
- **유지되는 판정 (크로스-트리 오염 방어 — 무력화 금지)**: manifest build_sha가 이 run이
  실제로 빌드한 주제임을 GitHub 사실로 결속한다 — merge_group: `build_sha ==
  run.head_sha`(큐 커밋 G) / pull_request: `run.head_sha ∈ parents(build_sha)`(합성
  병합 커밋). 트리 OID content-addressing · run object 앵커 · per-file sha256 ·
  소비자 P2-3(a) identity 재유도 + provenance probe는 전부 불변.
- **키 바이트 동일성 보장 전이**: 종전은 트리 등식이 checkout(head_sha)의 레시피/script
  파일과 build_sha 트리의 동일성을 암묵 보장했다 — 재범위화 이후에는 keygen 전에
  build_sha 트리로 detach checkout해 보장한다(base 경로의 "switch checkout to build
  tree"와 동일 패턴).
- **전제조건 충족**: R10 제거 조건이던 P2-3(a) manifest 앵커링이 2026-10-07 착지
  (`docs/spec/ci_optimization_tcb_judgments.md` §3.3 구현 상태 — `tools/ci/tcb_judgments.nim`
  cache-manifest CIRCULAR 판정 소멸). 본 Amendment가 그 결정 바인딩이다.
- **효과**: R10의 ahead-invariant 분류 해소 — stale PR 사이클에서 PR-phase lane
  identity가 merge_group phase에서 2회째 콜드로 재계산되던 클래스 제거
  (census `docs/evidence/ci_structural_duplicate_census_2026-09-30.md` §5.1 #4).
  잔여: R5(교차 타이밍)·R9(c)(a_fp 이미지 롤)·J3 바닥(HIT에서도 남는 warm 재컴파일 —
  S5 build-skip은 별도 슬라이스) 불변.
- **CI Epoch Cutover**: freeze `ci-frozen-2026-10-08` + record
  `docs/evidence/epoch_record_memo_reanchor_2026-10-08.md` (publisher 전용 변경 —
  3파일 pin 유닛·org callee 회전 불요: publisher는 workflow_call callee도 required
  check도 아님).

## References

- 계획서: gateway-landing-authority 전환(hellcat-iceman-havok) — ①′·②·③ 문구 원문 인용,
  Core Invariant, Terminal Outcome, Phase 0-5, Completion Evidence [0]-[9]
- AGENTS.md §2(:136 — native MERGE 정본 선언) · §0.9b(Triple-Closure) · §-1
- GitHub 공식 문서 — required workflows(org `workflows` ruleset, sha 필드),
  [Branch protection API](https://docs.github.com/en/rest/branches/branch-protection)
  `strict_required_status_checks_policy`("This setting will not take effect unless at
  least one status check is enabled" — ①′ 공식 근거), status check skip → success,
  `jobs.<job>.if`/`needs` 결과 검사 패턴
- ADR-0017 Amendment A1.2(:129-134) · A1.7(:189-198); ADR-0021(execution authority —
  D1 "repository state 변화 + 플랫폼 native rerun"와 정합, D5/D9 유지);
  ADR-0022 §4(TrustedWriterSet, `config/trusted_writer_set.json:2-26`); ADR-0019(main 착지
  행 정합 대상)
- `docs/evidence/canonical_run_graph.md:73`(착지 후 발화 — 가드 불가), :95(main ruleset
  id 20303214 · required check admission-check), :148-154(required workflow
  landing-integrity 패턴 실측)
- `data/debt_registry.json:3761-3774`(DEBT#462 — open), `docs/DEBT_REGISTRY.md:178`
- `docs/spec/certification_continuity_contract.md:208`(INV-2 — native MERGE 원문)
- `docs/spec/ci_optimization_tcb_judgments.md:17-20,:228-231`(J1-J4)
- `src/cli/merge_cli.nim:59-79,:566`(RequiredChecks/RequiredWorkflowIds/findRunsForHead)
- `config/repository_surface.json:41-124,:142-146`(CONTROLLED 등록 — FROZEN default)
- Amendment C(2026-09-30) 추가 — `docs/evidence/epoch_record_oracle_select_2026-09-30.md`(Freeze/Record/Tombstone),
  `docs/adr/0017-incremental-verification-engine.md` Amendment A2(2026-09-30 — oracle-evidence 계약),
  `tools/ci/impact_closure_selector.nim:1414`(landingFloor — 병렬 편집 중) 및 selector working diff(oracleEvidence 소비 구현),
  `docs/evidence/canonical_run_graph.md:314`(landingPolicyFloor=true 실측),
  `data/debt_registry.json` DEBT#466(b+)·#467·#468·#469·#470

---

## Amendment D (2026-10-10): ④ pin-anchor의 전 경로 평가 — 단일 정책 거부(Pass 2.75)

**배경(실측)**: NORMAL 조기 반환(closureEqual=true)이 ①–④를 vacuous-true로
강제하여, pin@H 내용만 변조한 PR(트리 불변)이 NORMAL/GO로 착지했다
(`tests/cli/test_merge_cli.nim` S1-C/D 앵커 — 구동작 고정 테스트가 실증).
이는 "모든 착지에서 pin@H == derived(H)" 불변식의 예외 경로였다.

**개정**:
1. `adjudicateRotation`은 ④를 **모든 경로에서 사실로 계산**하고, 실패 시
   reasonCode/reason을 **주석**한다(단일 선택 지점 — genesis면
   ROT_GENESIS_INVALID, 아니면 ROT_NEW_PIN). ①③ 사다리가 먼저 덮어쓰므로
   기록된 사유는 항상 사다리 선택(①→③→④)이다. ④는 이 함수에서 **거부하지
   않는다** — `qualification`은 **주제 분류**(rqNormal/rqRotation)이며 판정이
   아니다.
2. **Pass 2.75(H2)**가 `MergeAdmissible`에서 trust-surface 라우팅 **앞**에
   놓여 ④ 실패(mismatch 또는 키 부재)를 사다리 선택 코드 verbatim으로
   거부한다 — ④ 불일치의 **유일 정책 거부 지점**. 수동 병합 경로는
   "사람 의식 + 기계 검사"로 조건화된다(검증 입력 부재 = 상위 fail-closed,
   ROT_UNSPECIFIED/exit 1 — `proof_required_admission_contract.md` §3 동기
   개정).
3. **H1+H2는 동일 세대 필수** — ④ 분기 제거만으로는 ROTATION+④-fail이
   rqRotation으로 통과한다.
4. **판정 식별자**: dry-run JSON이 `judge.source`(SHA-256 — `hash_kernel.
   sha256Hex` 단일 권위; NIST: 신규 신뢰 증거에 SHA-1 부적합)를 기록한다.
   증명 범위는 **판정 코드 소스의 결정론적 지문 + 코드↔이진 결속**이며,
   run↔verdict 결속은 잡 로그 봉투, "엔진 전체 신원"은 주장하지 않는다.
   (버전 상수 drift 부류 기각 — staticRead 바이트 파생.)

**사다리 ④ 분기 제거의 의미**: rqNone은 ①③ 전용이 된다. ④ 실패의 거부는
전부 Pass 2.75에서 발생하며, 4클래스 배타 계약(정책 거부 @H2 / 정책 거부
@사다리·패스 / 상위 fail-closed / 정책 라우트 exit-0)이
`src/cli/merge_cli.nim` docstring의 정본이다.

## Amendment E (2026-10-12): 불변식 3 개정 — main required status checks 2-컨텍스트 모델(`admission-check` + `bsec-integrity`) — D2 verdict protocol 기록 무결성 검사 도입 (결정 바인딩, AGENTS.md §0.10)

> 결정 바인딩 개정이다(AGENTS.md §0.10 — 변경은 커밋된 결정/정책에 구속된다).
> 결정 권한 = operator/decision owner 승인(2026-10-12). 본문(Amendment A
> 8불변 포함)을 다시 쓰지 않으며 append로만 남는다. 본 amendment는 **결정
> 문서 leg**다 — 워크플로·ruleset 변경이 이미 발생했다는 주장이 아니며,
> S0→S1 전환 실행(및 transition-sequenced `config/policy/merge_admission.json`
> 회전)은 후속 단계다.

**1. 불변식 3 개정** (Amendment A 8불변 #3(:494)과 그 해설(:510-512)):

```text
[개정 전] 3. required check는 정확히 하나다
[개정 후] 3. main ruleset(id=20303214)의 required status checks는
             정확히 2개 컨텍스트다 — "admission-check"와
             "bsec-integrity".
             admission-check PASS = merge eligibility(trust-boundary
             verdict) — 불변식 2의 유일한 판정 표면.
             bsec-integrity  PASS = 기록 무결성(record integrity)
             ONLY — 결코 verdict GO가 아니다(never a verdict GO).
             심의 대상 = D2 verdict protocol의 기록 삼중 등식
             derived == recorded == ledger heads.
```

- **의미 비대칭이 핵심이다**: GitHub required-check 강제는 두 컨텍스트를
  대칭적으로 차단하지만, 두 컨텍스트의 **의미는 비대칭**이다 —
  `bsec-integrity` PASS는 착지 가능성(eligibility) GO를 의미하지 않고
  오직 기록 등식의 성립만 의미한다.
- **불변식 2 무변경**: "Axiom verdict는 merge eligibility만 판정한다"
  (:493)는 유지된다. 본 개정은 verdict job의 의미를 넓히지 않는다 — 별개
  불변식을 별개 컨텍스트로 **분리 표면화**할 뿐이다.

**2. 근거 — 서로 다른 2개의 불변식**:

- 기록 무결성(D2 verdict protocol — derived == recorded == ledger heads)은
  불변식 2와 **별개의 불변식**이다. 이를 `admission-check` verdict job에
  접어 넣으면(fold) (a) 하나의 job이 2개 불변식을 소유해 GitHub 표면에서
  "기록 불일치 실패"와 "자격 판정 NO"의 실패 의미론이 구별 불가능해지고,
  (b) verdict job의 의미가 eligibility 너머로 확장되어 **불변식 2의 정신을
  위반**한다. fold 금지 — 분리가 원칙이다.

**3. 전이 상태 모델 (S0 / Sf / S1)**:

| 상태 | main required status checks | 성격 |
|---|---|---|
| **S0** | `admission-check` 단일 | 현행 운영 상태(본 amendment 기준일 라이브 상태) |
| **Sf** | `admission-check` + merge-freeze ruleset | **임시 전환 상태** — S1 cutover 작업 창 전용 |
| **S1** | `admission-check` + `bsec-integrity`(정확히 2개) | **최종 정책** — 본 개정의 목표 상태 |

- **S1이 최종 정책이다. Sf는 임시 전환 상태**이며 그 자체가 목표가 아니다.
- **Sf 고유 규칙**: (i) 예외 범위 = freeze ruleset의 좁은(narrow)
  bypass_actors로 통과하는 **사전 승인된 단일 전환 PR 정확히 1건**;
  (ii) Sf 동안 허용되는 PR = 그 사전 승인된 전환 PR만; (iii) 롤백 조건 =
  전환 단계 중 하나라도 검증에 실패하면 → freeze ruleset을 제거하고
  ruleset 20303214를 **무변경**으로 남겨 S0으로 복귀한다(부분 상태 혼합·
  묵시적 재시도 금지).
- freeze ruleset은 20303214를 수정하지 않는 **별도 ruleset**이며,
  20303214의 `bypass_actors=[]` 불변은 S0·S1에서 유지된다.

**4. cutover 실행 불변식**:

- **단일 API 표면**: 전환은 end-to-end로 **정확히 하나의** API 표면만
  사용한다 — GraphQL `updateRepositoryRuleset`(Relay ID) 또는 REST PUT
  (numeric id) 중 하나 — **혼용 금지**.
- **사전/사후 스냅샷 증명**: pre/post ruleset 스냅샷이 "의도한 규칙만
  정확히 변경되었고 나머지 전체 규칙·bypass 설정은 보존되었다"를 증명해야
  한다 — 스냅샷 없는 cutover는 검증 실패로 간주한다(§3 롤백 조건 발동).
- **모니터 정합**: `tools/merge_ruleset_drift_monitor.nim` 기대치는 본
  개정과 동일 결정 번들에서 S1 exact-two 집합으로 회전된다. cutover 전까지
  라이브 S0 ruleset에 대한 DRIFT(exit 1)는 **기대된 fail-closed 신호**다 —
  라이브 상태에 맞춰 기대치를 약화하는 것(극장)은 금지된다.

**5. supersession 범위 (본문 재작성 없이)**:

- 개정: Amendment A 8불변 #3(:494) + 그 해설("불변식 2·3·4" 문단, :510-512),
  §2 "필수 조합"의 "2건 이상도 금지" 절(:122-123).
- 무변경: 불변식 2(merge eligibility 전용 판정), 불변식 1·4-8, 20303214
  `bypass_actors=[]`, AGENTS.md:136 native MERGE 정본, strict→큐 무효화
  위임 경과(ADR-0027 P5).

**6. 정합 회전 대상(후속 — 본 amendment는 코드를 바꾸지 않는다)**:
`src/cli/merge_cli.nim`(`RequiredChecks`·`rulesetAdmissionRequirementOk`·
`CanonicalCheckIntegrationId` — 단일 컨텍스트 실측 판정),
`config/policy/merge_admission.json`(transition-sequenced), ADR-0027 단일
required check 조항(동일 결정 — ADR-0027 Amendment A(2026-10-12) 참조).

---

## Amendment F (2026-10-12): merge admission 분류식을 candidate-delta로 교체 — closureChange 등식 · ③ 전 경로 승격 · 후보 트리 동등성 게이트

> closure-candidate-delta workstream(S0)의 결정을 정식 개정으로 기록한다. §11
> identity 3계층과 §13 의무 연쇄의 어휘(①–⑤)는 유지하되 분류 등식만 교체한다 —
> 본문을 다시 쓰지 않으며, append로만 남는다. 근거 = S1 stale-base 오분류 실측
> (`docs/evidence/s1-stale-base-repro-2026-10-12.md` — 기준선 드리프트가
> closure-neutral PR을 ROT_ALLOWLIST로 오분류), 재현 조건 선결 계약
> `docs/spec/certification_continuity_contract.md` §11(RATIFIED 2026-10-12),
> `docs/agents/rules_workflow.md:132`("Never describe both as the same
> boundary").

1. **분류 정의 변경**: `closureEqual = (derivedH == derivedB) and (derivedB ==
   pinBSet)`(`src/cli/merge_cli.nim:647`)을 **폐기**하고
   `closureChange = (derived(M) != derived(B))`로 교체한다. M := B 위에 이 PR
   변경을 적용한 후보 트리 — `git merge-tree --write-tree B H`(재유도)와
   `tree(G)`(GitHub 실제 후보, `MERGE_TREE_OID` = `tree(github.sha)` 객체 해석 —
   `admission-check.yml:1291`)의 **동등성이 기계 검증된** 트리다. 분류는 "이 PR이
   폐쇄를 바꾸는가"만 묻는다 — 기준선 드리프트(PR 분기 후 base가 먼저 회전한
   소급 차이)는 분류에 개입하지 않는다.
2. **③의 전 경로 승격**: `pin@B == derived(B)`를 분류와 무관한 사실로 **모든
   경로**(NORMAL 포함)에서 평가하고, 단일 정책 거부 지점에서 `ROT_OLD_PIN`으로
   거부한다 — Amendment D(2026-10-10, :723)가 ④에 시행한 "전 경로 사실 평가 +
   단일 거부 지점" 패턴의 ③ 적용이다. stale-base-pin 거부(S1' 계약)는 유지된다.
3. **실패 우선순위 고정**: ①입력·identity(α-shape · PR 재유도 · 후보 트리
   동등성) → ②③(ROT_OLD_PIN) → ③④(Pass 2.75) → ④ delta 분류 →
   ⑤allowlist(ROT_ALLOWLIST). 사다리 선택 저널은 기존 계약(①→③→④ verbatim)을
   승계한다.
4. **후보 동등성 검사(게이트 요소)**: `M == MERGE_TREE_OID` — 불일치 ·
   merge-tree exit 1(충돌, INV-11) · exit ≥2(오류 — driver 부재 128 실증 포함) ·
   출력 파싱 불가 시 **UNSPECIFIED fail-closed**(정상 간주 금지 — GVP-3). 저널
   코드는 `CANDIDATE_TREE_MISMATCH` 류를 쓰며 **`ROT_` 접두는 금지**다 —
   `ROT_`는 closure subject class(rqNormal/rqRotation) 전용 어휘이다. G의
   closure를 분류에 직접 쓰지 않는다 — G는 검증 비교 대상일 뿐이다.
5. **E1(c)/(d) 해석 확정**: Amendment A의 E1(c) "로컬 merge-tree 구성 금지"(:516)·
   E1(d) "자기 소유 merge authority = 0 — local merge-tree·local CAS 부재"
   (:531-534) 불변은 **actuation과 후보 구성**(착지 행위 · merge commit
   materialization · public ref 이동)으로의 사용을 금지하는 것이며, **재유도
   검증 오라클**로서의 `git merge-tree --write-tree` 사용(read-only in-core —
   작업 트리·index·ref에 기록 없음, git-merge-tree(1))은 허용된다. 선례:
   `certificate-mint.yml:828-853`(3b merge-candidate tree by-object 재유도
   대조), ADR-0027:214-218(β probe — `tree(L)==tree(G)`),
   `docs/adr/0020-axiom-queue-semantics-and-executor-boundary.md` v10 개정
   (2026-09-09 — `merge-tree --write-tree` in-core 단일 승인 호출 경로). 이것이
   "주체 앵커링 재도입"이 아님은 `docs/adr/0033-sl02-consumer-binding.md:43-48`과
   정합이다 — G는 검증 전용 비교 대상이며 closure 등식의 주체 anchor는 H로
   유지된다(ADR-0033 동반 문단).
6. **재현 조건(선결)**: 핀 계약은
   `docs/spec/certification_continuity_contract.md` §11("Git merge-tree 버전·
   구성 핀", RATIFIED 2026-10-12)이 정본이다 — 기능 하한 `git >= 2.40.0`, 재현
   기준 `2.43.0`, 상한 미고정(merge 기계 진화에 따른 `derived(M)` 발산은 §11.0
   1차 방어인 등식이 흡수한다). history 획득은 재현 가능 절차로 한다 — shallow
   판정 → 명시적 deepen → 이력 불충분 시 fail-closed(빈 결과·정상 변환 금지).
   1차 방어(등식)와 2차 조건(버전 핀)의 구분(§11.0)을 수용하며 권위 치환은
   금지다(GVP-4).
7. **형상 vs 설정의 구분**: 그룹 1:1 형상 불변식(ADR-0032 (e) — ALLGREEN + 1:1)은
   **구조 층** — α-shape · PR identity · 후보 트리 동등성 — 으로 강제한다.
   merge queue 설정값(`max_entries_to_build` = 동시 빌드 throttle,
   `max_entries_to_merge` = 병합 배치, `grouping_strategy` = ALLGREEN)은 **감시
   대상일 뿐 형상 강제 수단이 아니다** — `docs/agents/rules_workflow.md:132`
   "Never describe both as the same boundary" 준수(ADR-0032 동반 문단).

**§11 identity 3계층 준용(신규 행)** — 아래는 §11(:278-286)의 계층 구분을
확장하는 것이며 기존 행을 수정하지 않는다:

| 계층 | 판정 | 성격 |
|---|---|---|
| 후보 트리 동등성 `M == tree(G)` | `git merge-tree --write-tree B H` 재유도 결과와 `tree(github.sha)`(`MERGE_TREE_OID`)의 착지 전 대조 | **게이트 요소** — 불일치·충돌·오류 = UNSPECIFIED merge 차단(위 4항); 불일치는 분류 입력 부적격이며 `ROT_` 코드가 아니다 |

기존 행 1(`testedTree == mergeTree == certTree`)의 `mergeTree` 사전 검증과의
차이: 행 1은 witness 기록 트리와 `tree(github.sha)`(G = github.sha 대상) 객체
해석의 대조로 **certificate identity 연쇄**의 일부이며 분류 입력을 구성하지
않는다. 신규 행은 로컬 재유도 M이 GitHub 실제 후보 트리와 동일함을 검증해
**분류 입력 `derived(M)`의 적격성**을 세운다. `M.tree == certTree`(audit
observation)과의 성격 구분은 §11 원문 그대로다 — 착지 후 관찰은 판정에
재진입하지 않는다.

**코드 동반 변경(명시 — 본 개정은 ADR 텍스트만으로 발효하지 않는다)**:

- `src/cli/merge_cli.nim` — 판정식 교체(:647 closureEqual → closureChange) ·
  ③ 재홈(전 경로 사실 평가 + 단일 `ROT_OLD_PIN` 거부 지점) · 실패 우선순위
  재배선(위 3항).
- `tests/cli/test_merge_cli.nim` — 회귀 7종 + S1 characterization FLIP
  (`S2 FLIP:` 마커 반전 — :820 이후 suite).
- `.github/workflows/admission-check.yml` — 후보 동등성 검사(`M ==
  MERGE_TREE_OID`) · fetch 계약(명시적 deepen · shallow fail-closed). blob
  변경이므로 **A2 원자 페어 회전 필수** — `config/trusted_writer_set.json`
  `trustedAdmissionWorkflowSha` + epoch manifest `productionExecutionPin`을
  동일 커밋에서 회전한다(Amendment A2 · ADR-0032 (d) · ADR-0033 (e) 동일
  패턴).
- deriver 3번째 각 — `tools/ci/derive_checker_closure.nim`에 `--ref M` 실행
  대상 추가(H·B에 이은 제3 도출 — `derived(M)` 산출).

**승인 기록(슬롯)**: 본 Amendment F는 **초안(DRAFT, 2026-10-12)** 상태다 —
최종 승인은 인간 아키텍트의 몫이다. 승인자: (미승인 — @architect 승인 대기) ·
승인 일시: (미기입).
## Amendment A3 (2026-10-12): A2 회전 동반 집합 확장 — candidate-delta 회전의 필수 동반 파일 9경로 (same fix class, 결정 바인딩)

> 근거: merge_group 판정 2026-10-12 — ROT_ALLOWLIST 실측(PR #780, 후보 동등성 candidate-delta
> 회전). A2(2026-09-27)와 A2 확장(2026-10-10, PR #699)이 확정한 원칙 그대로다: **회전 PR이
> 반드시 동반하는 파일을 allowlist가 배제하면 회전 자체가 착지 불가**해진다 — trust를 넓히는
> 것이 아니라 그 회전의 필수 동반을 정합 집합에 수록하는 것이다. 본문을 다시 쓰지 않으며,
> append로만 남는다.

1. **개정**: `RotationAllowlistExtra`에 다음 9경로를 A2 회전 동반으로 수록한다 —
   `tests/ci/test_sl02_consumer_binding.nim`(5파일 계약 회귀 — derived-M 필수가 되는 회전의
   계약 테스트), `tests/ci/test_derive_checker_closure.nim`(제3 도출 각 `--tree` 회귀),
   `docs/spec/certification_continuity_contract.md`(§11 git merge-tree 버전·구성 핀 — 회전
   재현 조건), `docs/spec/github_delegation_residuals.md`(파라미터 역할 표 — 설정 감시 ≠
   형상 강제), stale-base 재현 증거 문서(동반 회전과 함께 착지하는 evidence 기록),
   `tools/ci/git_access_scan.sh`(clause-3 제한적 ancestry 계약 — depth-1 게이트 본문),
   `tools/merge_ruleset_drift_monitor.nim` + `tests/unit/test_merge_ruleset_drift_monitor.nim`
   (ALLGREEN 정책 기대), `data/debt_ledger.json`(예산 원장 실측 정합).
2. **범위 한정**: NON-member production `src/` 변경은 여전히 allowlist 밖이다 (A2 (i) 유지).
   위 9경로는 전부 회전 기계의 테스트·계약·증거 또는 회전 게이트가 읽는 원장 데이터다 —
   production source가 아니다.
3. **코드 동반 변경**: `src/cli/merge_cli.nim`의 `RotationAllowlistExtra` 갱신(본 개정과
   동일 PR에서 착지), `data/architecture_debt.json` contentHash 재계산, 회전의 정식
   `trustedCheckerTreeClosure` 재앵커(파생 폐쇄와의 ④ 일치 — ADR-0025 §7 절차).

**승인 기록(슬롯)**: 본 Amendment A3는 PR 착지가 곧 승인이다(결정 바인딩, AGENTS.md §0.10).

---

*작성일: 2026-09-26. PROPOSED — 계획서 Phase 0 ADR 기록. §1.2 서술 정정은 본 ADR과 동시
번들, Phase 1~5 실증(착지 전 4중 등식·freshness·rotation) 완료 전 "post-merge gateway 0
확정" 선언 금지.*

## Amendment A5 (2026-10-14) — A2 회전 동반 집합 확장: verified-subject lane adapter 클래스 2경로 수록 (A2 (i) 유한 개정, 결정 바인딩)

> 근거: 사전등록 `docs/evidence/rotation_allowlist_a5_prereg_2026-10-14.md` + rust-lane-live-cli 회전 실측(클로저 멤버 `src/cli/axiom_engine.nim`·`src/verification/extraction_provenance.nim` 변경). A2(2026-09-27)·A3(2026-10-12)·A4(2026-10-13)가 확정한 "회전의 필수 동반을 allowlist가 배제하면 회전 자체가 착지 불가" 원칙과 A2 (iii)의 개정 경로(A3/A4 동일 스타일)를 따른다. 본문을 다시 쓰지 않으며, append로만 남는다.

1. **개정 (A2 (i) 유한 개정 — 신설 클래스)**: 다음 3조건을 **전부** 만족하는 production `src/` 파일을 **검증 대상 레인 어댑터(verified-subject lane adapter) 클래스**로 정의하고, 이 클래스에 한해 A2 (i)의 "NON-member production `src/` allowlist 밖"을 개정한다:
   (α) **동일 회전 내 클로저 편입** — 본 회전과 같은 커밋에서 `trustedCheckerTreeClosure` 멤버로 편입되어 pin@H 키가 된다(비멤버 src의 회전 편승이 아니라 회전 자체가 산출하는 새 멤버의 필수 동반이다);
   (β) **판정 위임** — 새로운 판정·인증·발급·게이트·권위 어휘를 도입하지 않고 검증 판단을 기존 커널 체인에 위임한다(디스패치·수송·ingress 한정);
   (γ) **열거형 한정** — 본 amendment에 열거된 경로만 수록하며 glob·접두 확장은 없고, 미수록 경로는 fail-closed다(테스트가 고정).
   이 클래스 밖(클로저 멤버로 편입되지 않는 production `src/`)에서는 A2 (i)가 원문 그대로 유지된다.

2. **수록 경로 (16경로)**: `data/verification_scope.lock`, `docs/evidence/rotation_allowlist_a5_prereg_2026-10-14.md`, `docs/spec/rust_certified_subset.md`, `docs/spec/rust_toolchain_quirks.md`, `src/cli/rust_lane_cli.nim`, `src/verification/charon_runner.nim`, `tests/fixtures/rust/axiom_rust_probe/{Cargo.lock, Cargo.toml, README.md, axiom.specs.json, axiom_rust_probe.llbc, src/lib.rs}`, `tests/gateway/rust_lane_cli_acceptance_test.nim`, `tests/gateway/rust_subject_provenance_issuance_test.nim`, `tests/gateway/rust_subject_three_cases_test.nim`, `tests/unit/test_charon_runner.nim`. — 이 중 (α)–(γ) 신설 클래스는 2경로(`src/cli/rust_lane_cli.nim`, `src/verification/charon_runner.nim`)뿐이며, 나머지 14경로는 기존 클래스(회전 동반 데이터·계약·증거·테스트·fixture, A2/A3/A4 선례)다.

3. **파일별 사실 근거 (아키텍트 기계 검증 가능)**:
   - `src/verification/charon_runner.nim` — `axiomLayer "infrastructure"`(:2); imports 5개 — `std/[os,strutils]`, `core/axiom_pragmas`, `infrastructure/process_utils`, `verification/extraction_provenance`(핀 상수 SSOT), `verification/verification_subject`(`isHexOfLen`) — 판정부 import 0; 노출 심볼 5개 전부 외부 charon 바이너리의 핀 신원 게이트·구동(`parseCharonVersionLine`:109, `charonPinVerdict`:127, `probeCharonVersion`:186, `runPinnedCharonCargo`:215)이고 predicate/attestation/issuance/verdict 어휘 0건, 실패 전면 fail-closed(`cr*` :64). 판정 위임 입증: 발급 체인은 기존 `rust_rust_pipeline.rustSubjectIssuance`(main :369)가 소유. 본 파일은 INV-9의 "no ax prove surface" 클래스가 **아니라**(본 회전의 producer 단계) 본 amendment (α)–(γ) 클래스로만 정당화된다.
   - `src/cli/rust_lane_cli.nim` — `axiomLayer "presentation"`(:2); 자기 문서 :16-18 "OWNS no verification logic, no verdict vocabulary, no gate and no authority"; 등록 = 단일 디스패치(`src/cli/axiom_engine.nim` `--project` + `Cargo.toml` 분기 — 부재·비-cargo 진입 0, 동작 변경 0); 판정·발급·exit 규칙 전부 기존 소비(`rustSubjectIssuance`, `extraction_agreement` ea* 어휘, `wf_runners.axProofShortcutExitCode`); 자체 구현은 스코프 락 fail-closed 로드(:266-290)·LLBC 이름 열거(:119-146)·닫힌 spec 디코드(기존 IR 생성자만, :217-243)·block-stage→보고 상태 투영(:342-361)뿐이다.

4. **범위 한정**: A2 (i)는 유지된다 — (α)를 만족하지 않는 production `src/`는 여전히 allowlist 밖이다. `docs/evidence/**`·`tests/**`·`data/**`는 glob하지 않고 열거 16경로만 수록한다 — 미수록 경로 fail-closed(테스트 고정).

5. **코드 동반 변경**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` 갱신(본 개정과 동일 PR 착지 — trust surface, MUST-T2 수동 arm 대상), `data/architecture_debt.json` contentHash 재계산, 회전의 정식 `trustedCheckerTreeClosure` 재앵커(④ 일치 — ADR-0025 §7).

**승인 기록(슬롯)**: 본 Amendment A5는 A2 (i)를 유한 개정하므로 A3/A4의 "PR 착지 = 승인" 관행과 달리 명시 승인을 요구한다. 승인자: wintrover (소유자) · 승인 일시: 2026-10-14 · 승인 근거: 사전 승인 대화(세션 명시 승인 — "승인·전체 진행") + 결속 dry-run 증거(exit 0, mergeGo/GO, ROTATION, allowlistOk·anchorOk·judge 결속).## Amendment A6 (2026-11-19) — A2 회전 동반 집합 확장: 생성 데이터 산출물 클래스 1경로 + 사전등록 증거 1경로 (A2 (i) 유한 개정, 결정 바인딩)

> 근거: 사전등록 `docs/evidence/rotation_allowlist_generated_metadata_prereg_2026-11-19.md` + 회전 실측(PR #191 = DEBT#118 loss-marking 회전, head `ccf4fab`). 해당 회전의 verdict `rotationCheck.changed`는 5경로였고, 그중 4경로(`config/trusted_checker_closure.json` · `data/architecture_debt.json` · `src/core/trusted/ast_to_ir.nim` · `src/infrastructure/external_ir_materializer.nim`)는 기존 허용 집합 안이었으며 **`src/generated/type_registry_metadata.json` 1경로만** `allowlistOk=false`의 원인이었다. A2(2026-09-27)·A3(2026-10-12)·A4(2026-10-13)·A5(2026-10-14)가 확정한 "회전의 필수 동반을 allowlist가 배제하면 회전 자체가 착지 불가" 원칙과 A2 (iii)의 개정 경로(동일 스타일)를 따른다. 본문을 다시 쓰지 않으며, append로만 남는다.

1. **개정 (A2 (i) 유한 개정 — 기존 "회전 동반 데이터" 클래스의 명시적 경계 확정)**: `src/` 아래에 있으나 **컴파일 대상이 아니고 빌드가 결정론적으로 재생성하는 데이터 산출물**을 "생성 데이터 산출물(generated data artifact)" 클래스로 정의한다. 이 클래스는 (α) SSOT writer가 도구 체인에 존재하고(`tools/hermetic_build.nim` — idempotent write), (β) 산출물 계약이 문서화되어 있으며(`docs/spec/artifact_determinism.md`), (γ) 회전 대상 코드 변경이 이 파일의 항목 추가를 **필연 동반**하는 경우에 한해, A2 (i)의 "NON-member production `src/`"에서 제외한다. A2 (i)의 의도는 손으로 쓰는 production 코드가 회전에 편승하는 것을 막는 것이며, 빌드 재생성 데이터는 그 대상이 아니다.

2. **수록 경로 (2경로)**: `src/generated/type_registry_metadata.json`(생성 데이터 산출물 — (α)–(γ) 충족: writer `tools/hermetic_build.nim` `:751,:1281` idempotent, 계약 `docs/spec/artifact_determinism.md:123`, 신규 심볼 3건 `checkedBinOp`/`containsUnsupportedBinOp`/`lossFreeTranslationContradictsBody`의 항목 44줄 추가가 PR #191에서 실측됨), `docs/evidence/rotation_allowlist_generated_metadata_prereg_2026-11-19.md`(사전등록 증거 — A5 `rotation_allowlist_a5_prereg` 선례와 동일 클래스).

3. **비확장 논증**: ① allowlist는 `closureChange=true`인 ROTATION 경로에서만 평가된다(A2 (ii)) — 본 등재는 NORMAL 경로의 이 파일 취급을 **전혀 바꾸지 않는다**. 즉 회전 승인 범위만 최소 확장하며, 비회전 PR의 자유도는 불변이다. 열거형만 — glob 없음(A4 규율): `src/generated/**` 접두 확장은 없다.

4. **잔여 사실 (후속 판정 대상, 본 개정의 범위 밖)**: 이 파일이 `trustedCheckerTreeClosure`(890 멤버)의 멤버가 **아니라는 사실**(실측: 0건)은 본 개정으로 변하지 않는다. 이는 (i) NORMAL 경로에서의 이 파일 변경 취급과 (ii) 이 파일이 증명 런타임 입력으로 소비되는지(`src/core/encoding/type_logic_registry.nim:3`)에 대한 별도 신뢰 경계 판정이며, 본 amendment는 그 판정을 선취하지 않는다 — allowlist 등재는 "회전이 이 파일을 동반할 수 있다"만 승인한다.

5. **코드 동반 변경**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` 갱신(본 개정과 동일 PR 착지 — trustSurface 멤버이므로 `TRUST_SURFACE_MODIFIED` → MUST-T2 수동 병합 경로), `data/architecture_debt.json` canonical hash 재계산(`--regen-arch`), 회전의 정식 `trustedCheckerTreeClosure` 재앵커(④ 일치 — ADR-0025 §7).

**승인 기록(슬롯)**: 본 Amendment A6는 A2 (i)를 유한 개정하므로 A5와 동일하게 명시 승인을 요구한다. 승인자: wintrover (소유자) · 승인 일시: 2026-11-19 · 승인 근거: 세션 명시 승인("권한이 필요한 부분은 전면 승인한다", 2026-11-19) + PR #191 verdict 실측(ROT_ALLOWLIST, changed 5경로 중 차단 1경로).## Amendment A7 (2026-11-20) — A2 회전 동반 집합 확장: 종료 authority 회전 동반 9경로 (A2 (i) 유한 개정, 결정 바인딩)

> 근거: PR #233 merge_group landing verdict 실측(run `44675885492`, 2026-11-20T04:47Z) — `ROT_ALLOWLIST`, `rotationCheck.changed` 18경로 중 9경로가 기존 허용 집합 밖이었다. 해당 회전은 종료 authority 단일화(제품 계약 §7 — canonical `runOutcome.verdict`만 검증 성공/실패를 결정하고 `summary`는 텔레메트리)로, 클로저 멤버 4개(`src/core/utils/decision_algebra.nim`, `src/cli/axiom_engine.nim`·`rust_lane_cli.nim`·`wf_runners.nim`)를 변경한다. A2(2026-09-27)·A3(2026-10-12)·A4(2026-10-13)·A5(2026-10-14)·A6(2026-11-19)가 확정한 "회전의 필수 동반을 allowlist가 배제하면 회전 자체가 착지 불가" 원칙과 A2 (iii)의 개정 경로(동일 스타일)를 따른다. 본문을 다시 쓰지 않으며, append로만 남는다.

1. **개정 (A2 (i) 유한 개정 — 기존 클래스의 명시적 열거)**: `RotationAllowlistExtra`에 다음 9경로를 수록한다. 전부 "회전 대상 클로저 멤버의 계약/증거 동반" 클래스이며 production `src/`가 아니다:
   - 테스트 6종 — 변경된 클로저 멤버의 단위/gateway 계약: `tests/unit/wf_runners_exit_code_test.nim`, `tests/unit/wf_runners_test.nim`, `tests/unit/report_engine_test.nim`, `tests/unit/test_readiness_outcome_test.nim`, `tests/gateway/deterministic_parallel_proof_test.nim`, `tests/gateway/productization_start_vertical_slice_feature_test.nim`. 구 테스트는 제거된 summary 추론을 단언하므로 동반 없이는 회전이 구조적으로 불가능하다(A2 ① 자기모순 해소 — `test_judgment_cas.nim`·`rust_lane_cli_acceptance_test.nim`과 동일 fix class).
   - `docs/spec/productization_contract.md` — 본 회전이 구현하는 §7 종료 계약 개정(`certification_continuity_contract.md`·`rust_certified_subset.md`와 동일 클래스).
   - `data/benchmarks/promotion_a_report_v2.json` — 승격 보고서의 exit_codes 서술(소비자 없음 — 데이터 동반 클래스).
   - `.github/workflows/byo-agent-selftest.yml` — `ax prove` 종료 계약을 판정 단언으로 고정하는 push-트리거 selftest(required check producer 아님; 구 단언은 exit 0을 기대하므로 동반 없이는 적색).

2. **범위 한정**: A2 (i)는 유지된다 — 위 9경로 밖의 NON-member production `src/`는 여전히 allowlist 밖이다. 열거형만 — glob 없음(A4 규율): `tests/**`·`docs/spec/**`·`data/benchmarks/**`·`.github/workflows/**` 접두 확장은 없다.

3. **비확장 논증**: ① allowlist는 `closureChange=true`인 ROTATION 경로에서만 평가된다(A2 (ii)) — 본 등재는 NORMAL 경로의 이 9경로 취급을 전혀 바꾸지 않는다. 즉 회전 승인 범위만 최소 확장하며, 비회전 PR의 자유도는 불변이다.

4. **코드 동반 변경**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` 갱신(본 개정과 동일 PR 착지 — trustSurface 멤버이므로 `TRUST_SURFACE_MODIFIED` → MUST-T2 수동 병합 경로), `data/architecture_debt.json` canonical hash 재계산(`--regen-arch`), `data/nimtry_baseline.json` 재생성(라인 시프트), 회전의 정식 `trustedCheckerTreeClosure` 재앵커(④ 일치 — ADR-0025 §7).

5. **잔여 사실**: 본 등재는 #233의 착지 가능성만 복원하며, #233의 제품 판정(FAIL→exit 1, PASS→exit 0)은 별도 acceptance 대상이다. 확장 PR 자신은 trustSurface 변경이므로 merge queue가 아니라 MUST-T2a 수동 병합 lane을 탄다(선례: `docs/evidence/breakglass_trust_surface_landing_2026-11-19.md`).

**Approval record (slot)**: Amendment A7 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6 did. Approver: wintrover (owner). Approval date: 2026-11-20. Basis: the session-level explicit approval of 2026-11-20 plus the PR #233 merge_group verdict measurement (`ROT_ALLOWLIST`, 9 of 18 changed paths blocked).

## Amendment A8 (2026-11-21)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set to 13 enumerated paths covering four rotations: obligation-count (#287), CLI fail-closed (#268), this expansion PR's own generated metadata, and gate_hook (#285). Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: landing/delta measurements of four rotations.
> (i) PR #287 (run `44882710554`, 2026-11-21T08:07Z) -- `ROT_ALLOWLIST`, 5 of 10 `rotationCheck.changed` paths were outside the allow set. That rotation fixes DEBT#423 (closure member `src/verification/batch_uap/ir_pipeline_runner.nim` read the count at `:740`, before the `generatedObligationCount` assignment at `:761`, so a canonical-success path always reported 0) and DEBT#487 (a downstream reader of the same projection contract).
> (ii) PR #268 (DEBT#225) -- rotation of three closure members (`src/cli/axiom_status.nim`, `cert_cli.nim`, `config_cli.nim`) removing exit 0 on absent state; 6 of 13 changed paths were outside the allow set.
> (iii) This expansion PR's own delta -- 1 of 6 paths (`src/generated/build_metadata.json`) was outside the allow set. It is generated data that every rotation PR running a local build necessarily carries (the class registered by A6).
> (iv) PR #285 (DEBT#520) -- rotation of closure member `src/gate/runners/gate_hook.nim`; 1 of 5 changed paths (`tests/gateway/gate_hook_feature_test.nim`) was outside the allow set.
> This follows the principle established by A2 (2026-09-27), A3 (2026-10-12), A4 (2026-10-13), A5 (2026-10-14), A6 (2026-11-19) and A7 (2026-11-20) -- "if the allowlist excludes a rotation's necessary companions, the rotation itself cannot land" -- and the amendment path style of A2 (iii).

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration of an existing class)**: register the following 13 paths in `RotationAllowlistExtra`. All are "rotation-subject closure member contract/data companion" and none is production `src/`:

   - (i) obligation-count rotation (#287) -- 5 companions:
     - `tests/unit/test_ir_pipeline_theaterguard.nim` -- unit contract of the changed member. Test (g) asserts the obligation count survives a real canonical-success return (same class as `test_judgment_cas.nim`/`wf_runners_test.nim`).
     - `tests/unit/test_hotspot_ranker.nim` -- projection read-back contract test for the same delta (DEBT#487 -- consumes the `DebtRowFields` declaration table).
     - `tools/ci/proof_unit_consistency_gate.nim` -- Debt role line pin registration for the new test (contract companion of the rotation machinery -- same class as `tools/merge_ruleset_drift_monitor.nim`).
     - `tools/hotspot_ranker.nim` -- a tool (downstream projection reader), not non-member production `src/`. Read-back fix of the same projection contract.
     - `data/debt_reduction_baseline.json` -- the reduction baseline read by the `debt-integrity`/in-process gate (nimtry 4374 -> 4275) -- same data companion class as `data/nimtry_baseline.json`/`data/quality_gate_baseline.json`.

   - (ii) CLI fail-closed rotation (#268, DEBT#225) -- 6 companions:
     - `tests/cli/test_axiom_status.nim`, `tests/cli/test_cert_cli.nim`, `tests/cli/test_config_cli.nim` -- unit contracts of the three changed members (fail-closed assertions for no-history / empty vault / missing section).
     - `tests/features/axiom_status.feature` -- the section 0.7 business-scenario SSOT update.
     - `tests/gateway/axiom_status_feature_test.nim` -- gateway contract test of the changed members.
     - `data/feature_manifest.json` -- registration data for the updated feature.

   - (iii) generated metadata -- 1 path (measured from this expansion PR's own delta):
     - `src/generated/build_metadata.json` -- same class as `src/generated/type_registry_metadata.json` registered by A6. It is not hand-written production `src/` but a data artifact that `make build` regenerates deterministically via `tools/build_metadata_generator.nim` (`config.nims` staticRead prerequisite; consumed by `config/paths.nims`, `config/vendors.nims`, `src/gate/self_ref_detect.nim`), and every rotation PR that runs a local build necessarily carries it. Excluding it makes rotation structurally impossible (A2 (1) self-contradiction resolution).

   - (iv) gate_hook rotation (#285, DEBT#520) -- 1 companion:
     - `tests/gateway/gate_hook_feature_test.nim` -- gateway contract test of the changed closure member `src/gate/runners/gate_hook.nim` (same class as `axiom_status_feature_test.nim` in A8 (ii)).

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` outside the 13 paths above remains outside the allowlist. Enumeration only, no globs (A4 rule): there is no prefix expansion of `tests/**`, `tools/**` or `data/**`.

3. **Non-expansion argument**: (1) the allowlist is evaluated only on the ROTATION path where `closureChange=true` (A2 (ii)) -- this registration changes NORMAL-path treatment of these 13 paths in no way. Only the rotation approval scope is minimally extended; the freedom of non-rotation PRs is unchanged.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED` -> MUST-T2a manual merge lane), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` (item 4 match -- ADR-0025 section 7).

5. **Residual fact**: this registration restores only the landability of #287 and #268. The product verdicts of those two PRs (#287 -- DEBT#423 obligation count preserved, DEBT#487 read-back; #268 -- non-zero exit when state is absent) are separate acceptance targets. This expansion PR is itself a trustSurface change, so it takes the MUST-T2a manual merge lane rather than the merge queue (precedent: `docs/evidence/breakglass_trust_surface_landing_2026-11-19.md`).

**Approval record (slot)**: Amendment A8 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7 did. Approver: wintrover (owner). Approval date: 2026-11-21. Basis: the session-level explicit approval -- recorded verbatim as U+AD8C U+D55C U+C774 U+D544 U+C694 U+D55C U+BD80 U+BD84 U+C740 U+C804 U+BA74 U+D5C8 U+AC00 U+D55C U+B2E4 ("all parts requiring authority are fully approved", 2026-11-21) -- plus four measured verdicts -- PR #287 merge_group verdict (`ROT_ALLOWLIST`, 5 of 10 changed paths blocked, run `44882710554`), PR #268 diff measurement (6 of 13 changed paths blocked), this expansion PR's own delta measurement (1 of 6 paths blocked), and the PR #285 diff measurement (1 of 5 paths blocked).

## Amendment A9 (2026-11-23)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by one enumerated path, covering the ax help SSOT rotation (#326). Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: the landing/delta measurement of PR #326 (`workstream/docs-truth-align`, head `b675d8d8`).
> PR #326 merge_group `admission-gate` run `45102830835` (2026-11-23T03:02:16Z) -- `ROT_ALLOWLIST`, 1 of 4 `rotationCheck.changed` paths outside the allow set (`Makefile`, `config/trusted_checker_closure.json` and `src/cli/action_plan_cli.nim` were already allowed). That rotation aligns the `axCommandHelpEntries` help table with the subcommand set `parseAxSubcommandKind` accepts, so `ax --help` no longer advertises subcommands the parser rejects.
> The PR venue was green for the same commit (`admission-check` = `success`), which restates the venue asymmetry recorded by A8: the rotation predicate is evaluated on the landing venue only.
> This follows the principle established by A2 (2026-09-27), A3 (2026-10-12), A4 (2026-10-13), A5 (2026-10-14), A6 (2026-11-19), A7 (2026-11-20) and A8 (2026-11-21) -- "if the allowlist excludes a rotation's necessary companions, the rotation itself cannot land" -- and the amendment path style of A2 (iii).

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration of an existing class)**: register the following path in `RotationAllowlistExtra`. It is a "rotation-subject closure member contract companion" and is not production `src/`:

   - `tests/cli/test_ax_help.nim` -- unit contract of the changed closure member `src/cli/action_plan_cli.nim`. The test `staticRead`s that member and asserts the help-table key set equals the parser-accepted key set, so the rotation turns red without the companion by construction (same class as `tests/cli/test_axiom_status.nim` / `test_cert_cli.nim` / `test_config_cli.nim` in A8 (ii)).

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` outside the enumerated path remains outside the allowlist. Enumeration only, no globs (A4 rule): there is no prefix expansion of `tests/**` or `tests/cli/**`.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. That does **not** establish that the ROTATION approval scope is unchanged: registering a path in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry. A9 is therefore recorded as an authorization expansion of exactly one path, not as a non-expansion. The bound is proven by four negative tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A9 rotation companion (ax help SSOT)`): the A9 delta qualifies; a sibling unregistered test still denies `ROT_ALLOWLIST`; A9 is inert on a NORMAL delta; and the same delta with a stale pin@H still denies `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended `src/cli/merge_cli.nim` (item 4 match -- ADR-0025 section 7).

5. **Residual fact**: this registration restores only the landability of #326. The product verdict of #326 (the help table advertises exactly the parser-accepted subcommands) is a separate acceptance target.

**Approval record (slot)**: Amendment A9 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-11-23. Basis: the session-level explicit authorization to resolve all six open PRs without weakening the trust contract (2026-11-23), plus the measured PR #326 merge_group verdict (`ROT_ALLOWLIST`, 1 of 4 changed paths blocked, run `45102830835`). The `App Owner` role for the out-of-tree `axiom-admission-verifier` is not established by this repository and is not claimed here.

## Amendment A10 (2026-11-23)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by one enumerated path, covering the axiom-probe fail-closed rotation (#388 / #367). Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: the landing/delta measurement of PR #388 (`fix/367-axiom-probe-unknown-not-empty`, head `b09e5893`).
> PR #388 merge_group `admission-gate` run `45124496127` (2026-11-23T06:30Z, candidate `231b604d`) -- `ROT_ALLOWLIST`, 1 of 5 `rotationCheck.changed` paths outside the allow set (`Makefile`, `config/trusted_checker_closure.json`, `src/generated/type_registry_metadata.json` and `src/verification/obligation/canonical_verification.nim` were already allowed). That rotation makes a failed Lean axiom probe UNKNOWN instead of EMPTY, so no certificate can be minted from an axiom set that was never observed (#367).
> The PR venue was green for the same commit (`admission-check` = `success`, runs at 2026-11-23T06:21:00Z and 06:27:40Z), which restates the venue asymmetry recorded by A8 and A9: the rotation predicate is evaluated on the landing venue only.
> This follows the principle established by A2 (2026-09-27), A3 (2026-10-12), A4 (2026-10-13), A5 (2026-10-14), A6 (2026-11-19), A7 (2026-11-20), A8 (2026-11-21) and A9 (2026-11-23) -- "if the allowlist excludes a rotation's necessary companions, the rotation itself cannot land" -- and the amendment path style of A2 (iii).

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration of an existing class)**: register the following path in `RotationAllowlistExtra`. It is a "rotation-subject closure member contract companion" and is not production `src/`:

   - `tests/unit/test_axiom_probe_unknown_not_empty.nim` -- unit contract of the changed closure member `src/verification/obligation/canonical_verification.nim`. Its five cases pin the observation contract the rotation introduces: a non-zero probe exit is UNKNOWN (not EMPTY), a launch failure or timeout is UNKNOWN, and a *completed* probe reporting no axioms stays a legal EMPTY observation. Without the companion the rotation would carry the fix with no in-tree proof that UNKNOWN no longer collapses into EMPTY (same class as `tests/cli/test_ax_help.nim` in A9).

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` outside the enumerated path remains outside the allowlist. Enumeration only, no globs (A4 rule): there is no prefix expansion of `tests/`, `tests/unit/` or `tests/unit/test_axiom_probe_*`.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. That does **not** establish that the ROTATION approval scope is unchanged: registering a path in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry. A10 is therefore recorded as an authorization expansion of exactly one path, not as a non-expansion. The bound is proven by five tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A10 rotation companion (axiom probe fail-closed)`): the measured 5-path delta qualifies; a sibling `tests/unit/test_axiom_probe_other.nim` still denies `ROT_ALLOWLIST`; the exact-prefix sibling `tests/unit/test_axiom_probe_unknown_not_empty_extra.nim` still denies (the registration is an exact string match, not a prefix); A10 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended `src/cli/merge_cli.nim` (item 4 match -- ADR-0025 section 7).

5. **Residual fact**: this registration restores only the landability of #388. The product verdict of #388 (a probe that never completed mints no certificate) is a separate acceptance target; #367 stays open until a #388 landing produces that evidence against a real admission run.

**Approval record (slot)**: Amendment A10 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-11-23. Basis: the session-level explicit authorization to proceed without further per-step confirmation (2026-11-23, "approve everything"), plus the measured PR #388 merge_group verdict (`ROT_ALLOWLIST`, 1 of 5 changed paths blocked, run `45124496127`) and the green PR-venue `admission-check` for the same commit. The `App Owner` role for the out-of-tree `axiom-admission-verifier` is not established by this repository and is not claimed here.

## Amendment A11 (2026-11-25)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by seven enumerated paths, covering the certificate semantic-binding rotation (DEBT#572 / PR #493). Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: the landing measurement of PR #493 (`fix/cert-observation-semantic-binding`, head `c317e54b`, base `57725d2c`).
> PR #493 merge_group `admission-gate` run `45607151956` (2026-11-25T11:49:30Z, candidate tree `f637418fb11078cf60f7314c489498d37ff132bc`) -- `ROT_ALLOWLIST`, 8 of 15 `rotationCheck.changed` paths outside the allow set. The seven registered here are `data/debt_registry.json`, `docs/DEBT_REGISTRY.md`, `docs/spec/cert_lifecycle_contracts.md`, `src/generated/debt_constants.nim`, `src/verification/evidence_bundle/bundle_verify.nim`, `src/verification/evidence_bundle/lean_replay.nim` and `tests/verification/test_kernel_reexecution.nim`. The eighth measured path, `axiom.nimble`, was unrelated scope contamination (a `syncTopology` task-description edit carried in from a recovered stash) and is reverted in the same PR rather than registered -- a rotation companion must be a companion of THIS rotation.
> That rotation binds a fresh Lean kernel observation to the recorded certificate claim: `freshObservationBindingError` (`src/verification/kernel_reexecution.nim`) compares observed flag, theorem name, normalized axiom set, lean source digest, output digest and toolchain identity, and both verification legs consume it. `docs/spec/cert_lifecycle_contracts.md` section 8.2 records the measured forgery this closes: a witness claiming `theoremName=inc3_correct` over an embedded `leanSource` stating only `theorem decoy_true : True := by trivial`, every other field self-consistent, which `--sign` minted and `ax cert verify --kernel` passed. Section 8.6 recorded the negative control as outstanding (issue #253); section 8.7 records its closure.
> The PR venue was green for the same commit (all seven required checks `success`, `mergeStateStatus` CLEAN), which restates the venue asymmetry recorded by A8/A9/A10: the rotation predicate is evaluated on the landing venue only.
> This follows the principle established by A2 (2026-09-27), A3 (2026-10-12), A4 (2026-10-13), A5 (2026-10-14), A6 (2026-11-19), A7 (2026-11-20), A8 (2026-11-21), A9 (2026-11-23) and A10 (2026-11-23) -- "if the allowlist excludes a rotation's necessary companions, the rotation itself cannot land" -- and the amendment path style of A2 (iii).

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration of existing classes)**: register the following seven paths in `RotationAllowlistExtra`, in three classes.

   **(a) Second consumer of the same comparison** -- neither is a closure member; both are trust-surface `src/` and both are mandatory companions, because the defect has exactly two verification legs:

   - `src/verification/evidence_bundle/bundle_verify.nim` -- the evidence-bundle kernel leg. It could previously compare the axiom set but never the theorem identity, so the forgery survived this path independently of `ax cert verify --kernel`.
   - `src/verification/evidence_bundle/lean_replay.nim` -- the replay adapter feeding that leg. Its return value now carries `theoremName` derived from the source BEFORE execution; deriving it in the same call that produces the observation would let a forged claim be echoed back from the certificate instead of compared against it.

   **(b) The contract and its negative control**:

   - `docs/spec/cert_lifecycle_contracts.md` -- section 8.7 records the closure of the 8.2/8.3 forgery; the contract is the SSOT the code change is measured against.
   - `tests/verification/test_kernel_reexecution.nim` -- P13 is the negative control issue #253 demanded: the forged claim is rejected, the honest claim over the same source is accepted, an unobserved run is rejected, and the pair is repeated against the real Lean 4.33.0 kernel (128 checks, 0 skipped). Without the companion the rotation would carry the fix with no in-tree proof that the forgery is refused.

   **(c) The debt projection that records the defect identity**:

   - `data/debt_registry.json`, `docs/DEBT_REGISTRY.md`, `src/generated/debt_constants.nim`. DEBT#572 is the recorded defect identity (`Theater/Unenforced Claim`, source `theater_audit`); `docs/DEBT_REGISTRY.md` and `src/generated/debt_constants.nim` are projections regenerated by the canonical path, so all three move together or not at all.

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` outside the enumerated paths remains outside the allowlist. Enumeration only, no globs (A4 rule): there is no prefix expansion of `src/verification/evidence_bundle/`, `docs/spec/`, `docs/`, `data/`, `src/generated/` or `tests/verification/`. The two `src/` registrations in clause (a) are the whole of A11's production-source expansion; they are named because leaving either leg unbound would preserve the forgery on the unfixed leg, not because `src/verification/evidence_bundle/` is a rotation-friendly directory.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. That does **not** establish that the ROTATION approval scope is unchanged: registering seven paths in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry, and two of them are production `src/`. A11 is therefore recorded as an authorization expansion of exactly seven paths, not as a non-expansion. The bound is proven by six tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A11 rotation companion (cert semantic binding)`): the measured 13-path delta (the 14 measured paths less the reverted `axiom.nimble`) qualifies; an unregistered sibling such as `src/verification/evidence_bundle/bundle_export.nim` still denies `ROT_ALLOWLIST`, so the directory does not ride the registration; an unregistered sibling path under the same `tests/verification/` prefix also still denies (exact string match, not a prefix); the unregistered `axiom.nimble` path still denies, so reverting it rather than registering it is load-bearing; A11 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended `src/cli/merge_cli.nim` and the closure members this rotation already touches (item 4 match -- ADR-0025 section 7).

5. **Residual fact**: this registration restores only the landability of #493. The product verdict of #493 (a certificate whose recorded theorem the kernel did not check is refused on BOTH legs) is a separate acceptance target: it is not established by this landing and is not claimed here. It is established only when a canonical `main` build produces a forged certificate and both `ax cert verify --kernel` and evidence-bundle verification refuse it.

**Approval record (slot)**: Amendment A11 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-11-25. Basis: the session-level explicit authorization recorded by the owner on 2026-11-25 (every part requiring authority is fully approved), plus the measured PR #493 merge_group verdict (`ROT_ALLOWLIST`, 8 of 15 changed paths blocked, run `45607151956`) and the green PR-venue required checks for the same commit. The `App Owner` role for the out-of-tree `axiom-admission-verifier` is not established by this repository and is not claimed here.

## Amendment A12 (2026-11-25)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by one enumerated path, covering the completion of the A11 rotation on the certificate shapes the vault actually holds (DEBT#572 / PR #497). Decision binding. The main text is not rewritten; this amendment only appends.

> PR #497 merge_group `admission-gate` run `45671222200` (2026-11-25T18:09Z, candidate `911974d8777d7fdbd0e3d9604621421c46df1675`) -- `ROT_ALLOWLIST`, 10 `rotationCheck.changed` paths, 9 already inside the allow set and exactly 1 outside (`tests/cli/test_evidence_bundle_v2.nim`). The verdict also recorded `oldAnchorOk: true` and `newAnchorOk: true`, and `derive_checker_closure` reported `missing-from-pin=0` / `pin-only=0` against `ff9ecc44`: closure MEMBERSHIP did not change, so the pin update in this PR is a value-only re-anchor and A12 does not touch the membership question.
> This follows the principle established by A2 (2026-09-27), A3 (2026-10-12), A4 (2026-10-13), A5 (2026-10-14), A6 (2026-11-19), A7 (2026-11-20), A8 (2026-11-21), A9 (2026-11-23), A10 (2026-11-23) and A11 (2026-11-25) -- "if the allowlist excludes a rotation's necessary companions, the rotation itself cannot land" -- and the amendment path style of A2 (iii).

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration of an existing class)**: register one path in `RotationAllowlistExtra`. It is a "rotation-subject closure member contract companion" and is not production `src/`:

   - `tests/cli/test_evidence_bundle_v2.nim` -- the unit contract of the closure members A11 already registered (`src/verification/kernel_reexecution.nim`, `src/cli/cert_cli.nim`, `src/verification/evidence_bundle/bundle_verify.nim`). It carries the negative controls for the shape the vault stores: an absent `canonicalKaa.receiptTheoremIdentity` fails the `certEvidence` leg deterministically, and a claim of `inc3_correct` over a source that declares a different theorem fails the kernel leg. Without the companion the rotation would land the fix with no in-tree proof that KAA-shaped certificates are bound.

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` outside the enumerated paths remains outside the allowlist, and A12 registers nothing in `src/`. Enumeration only, no globs (A4 rule): there is no prefix expansion of `tests/cli/`, so a sibling test in that directory does not ride the registration.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. That does **not** establish that the ROTATION approval scope is unchanged: registering a path in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry. A12 is therefore recorded as an authorization expansion of exactly one path, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation — Amendment A12 rotation companion (cert claim resolution)`): the measured 10-path delta qualifies; a sibling `tests/cli/test_evidence_bundle_other.nim` still denies `ROT_ALLOWLIST` (exact string match, not a prefix); A12 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended `src/cli/merge_cli.nim` (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged.

5. **Residual fact -- A11's product verdict was not established by A11**: A11 registered the companions of a fix that, on the certificates the vault holds, never executed. `CertKeys` (`src/verification/evidence_bundle/bundle_schema.nim:51`) admits neither a flat `theoremName` nor `observation`, so on every KAA-shaped certificate `strOf(doc, "theoremName")` was `""` and the guard `recordedTheorem.len > 0` was false; the axiom comparison beside it ran unconditionally, which is what made the asymmetry invisible in review. `ax cert verify --kernel` had the same gap behind `node{"observation"}`. This amendment does not claim the product verdict either. It makes the claim resolvable from `canonicalKaa.receiptTheoremIdentity` on both legs through one predicate, and the product verdict remains established only by a canonical `main` build that produces a forged certificate and observes both paths refuse it.

**Approval record (slot)**: Amendment A12 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-11-25. Basis: the session-level explicit authorization recorded by the owner on 2026-11-25 (every part requiring authority is fully approved), plus the measured PR #497 merge_group verdict (`ROT_ALLOWLIST`, 1 of 10 changed paths blocked, run `45671222200`).

## Amendment A13 (2026-12-03)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by ten enumerated paths, covering the #667-#670 verification-artifact slice (PR #671). Decision binding. The main text is not rewritten; this amendment only appends.

> PR #671 merge_group `admission-gate` run `47006008089` (2026-12-03, candidate head `a0ca036c`) -- `ROT_ALLOWLIST`, 26 `rotationCheck.changed` paths, 16 already inside the allow set and exactly 10 outside (measured, not argued: `Makefile`, `config/trusted_checker_closure.json`, `data/*`, `docs/spec/rust_toolchain_quirks.md`, `src/generated/type_registry_metadata.json` and the touched closure/member `src/` files were already allowed). The verdict also recorded `oldAnchorOk: true` and `newAnchorOk: true`.
> Rotation subject: the #667-#670 slice -- an in-git ledger transport (`src/verification/ledger_side_ref.nim`, #667), the release bundle tool's `--proofs-dir` / neutral-scope-lock / tree-equality legs (`tools/release/bundle_tool.nim`, #668), effective lock resolution with `scope seed --force` / `scope check --lock` routing (`src/core/utils/repo_root.nim`, `src/cli/scope_cli.nim`, #669), and the pub-inclusive lock hashes plus the 11-entry guard (the slice contract and its lock artifact, #670). The touched closure members and the v0.6.8 version bump together make the delta a ROTATION.
> This follows the principle established by A2 (2026-09-27), A3 (2026-10-12), A4 (2026-10-13), A5 (2026-10-14), A6 (2026-11-19), A7 (2026-11-20), A8 (2026-11-21), A9 (2026-11-23), A10 (2026-11-23), A11 (2026-11-25) and A12 (2026-11-25) -- "if the allowlist excludes a rotation's necessary companions, the rotation itself cannot land" -- and the amendment path style of A2 (iii).

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration of existing classes)**: register the following ten paths in `RotationAllowlistExtra`, in four classes. None is a NEW non-member production `src/` path: the `src/` files this rotation touches are already closure members or already registered.

   **(a) Release version surface** -- the v0.6.8 identity the slice ships:

   - `axiom.nimble`, `lakefile.toml` -- the version bump (`0.6.8`) that `version_derive` reads and that `release-ship` requires equal to the dispatched tag. Unlike A11's `axiom.nimble` (reverted there as unrelated scope contamination), this bump IS the companion of the slice's release contract, so it is registered rather than reverted.

   **(b) Release bundle tool and its workflow** -- the #668 offline Rust bundle certification:

   - `tools/release/bundle_tool.nim` -- the tool that assembles the release bundle; it gains `--proofs-dir`, neutral-scope-lock and tree-equality legs, and consumes the same effective scope lock the rotation's `src/core/utils/repo_root.nim` change introduces. It is a `tools/` tool, not production `src/`.
   - `.github/workflows/release-ship.yml` -- the release workflow that invokes the tool. It is a trust-surface workflow, registered by explicit enumeration only (no `.github/workflows/**` glob, A4 rule); it is already gated downstream by generation-acceptance and the other required checks before any release dispatch is meaningful.

   **(c) The #670 evidence-slice contract and its lock artifact**:

   - `experiments/serde-json-escape-slice-2026-11/ACCEPTANCE.md` -- the slice acceptance section that binds the pub-inclusive lock hashes.
   - `experiments/serde-json-escape-slice-2026-11/inputs/verification_scope.lock` -- the lock artifact those hashes are computed over.

   **(d) Unit contracts of the changed members**:

   - `tests/unit/test_bundle_tool_scope_lock.nim` -- the unit contract of the #668 bundle tool legs.
   - `tests/unit/test_scope_lock_resolution.nim`, `tests/unit/test_scope_lock_signature_binding.nim` -- the unit contracts of the #669 effective-lock resolution and signature binding.
   - `tests/verification/test_local_git_ledger_transport.nim` -- the unit contract of the #667 in-git ledger transport.

   Without these companions the rotation would carry the slice with no in-tree proof that it behaves (same class as the A9/A10/A11/A12 test companions).

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` outside the enumerated paths remains outside the allowlist, and A13 registers nothing NEW in `src/`. Enumeration only, no globs (A4 rule): there is no prefix expansion of `tests/unit/`, `tests/verification/`, `experiments/`, `tools/`, `.github/workflows/` or the version files.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. That does **not** establish that the ROTATION approval scope is unchanged: registering ten paths in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry, and one of them is a trust-surface workflow. A13 is therefore recorded as an authorization expansion of exactly ten paths, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A13 rotation companion (verification-artifact slice)`): the measured 26-path delta qualifies; an unregistered sibling under `tests/unit/`, `experiments/` and `.github/workflows/` still denies `ROT_ALLOWLIST` (exact string match, not a prefix, so those directories do not ride the registration); A13 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended `src/cli/merge_cli.nim` (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged.

5. **Residual fact**: this registration restores only the landability of #671. The product verdicts of #667-#670 (an in-git ledger transport, an offline-certifiable bundle, an effective lock that honors a seeded `--force` scope, and the pub-inclusive acceptance hashes) are separate acceptance targets established only by a canonical `main` build and the production acceptance run, not by this landing.

**Approval record (slot)**: Amendment A13 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11/A12 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-03. Basis: the session-level explicit authorization recorded by the owner on 2026-12-03 (the owner approved the A13 amendment of the ten enumerated paths, option "register the ten enumerated paths as the A13 Amendment"), plus the measured PR #671 merge_group verdict (`ROT_ALLOWLIST`, 10 of 26 changed paths blocked, run `47006008089`).

## Amendment A14 (2026-12-04)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by two enumerated paths, covering the verified-count projection rotation (DEBT#429 / PR #993). Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: the landing measurement of PR #993 (`workstream/debt-429-verified-count`, head `24d7aa13`). Its final seven-path delta is `config/trusted_checker_closure.json`, `docs/spec/verified_count_projection`, `src/cli/wf_state_vacuity.nim`, `src/generated/type_registry_metadata.json`, `src/verification/state_manager.nim`, `src/verification/state_persistence.nim`, `tests/verification/test_verified_count_canonical.nim`. Five are already allowed (the closure pin, three closure members and the A6-registered generated type registry); exactly two are outside -- the contract doc and its canonical-count test. The #993 merge_group verdict recorded `ROT_ALLOWLIST` on those two paths; the three source members and the generated registry were already inside the allow set.
> Rotation subject: DEBT#429 -- the verified-count projection reads the canonical state ledger, persists the observed count, and the vacuity check consumes it. `docs/spec/verified_count_projection` is the contract the code is measured against; `tests/verification/test_verified_count_canonical.nim` is its canonical-count control. The closure pin, the three source members and the generated registry are companions already allowed; the two registered here are the only outside paths.
> This follows the principle established by A2 (2026-09-27), A3 (2026-10-12), A4 (2026-10-13), A5 (2026-10-14), A6 (2026-11-19), A7 (2026-11-20), A8 (2026-11-21), A9 (2026-11-23), A10 (2026-11-23), A11 (2026-11-25), A12 (2026-11-25) and A13 (2026-12-03) -- "if the allowlist excludes a rotation's necessary companions, the rotation itself cannot land" -- and the amendment path style of A2 (iii).

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration of existing classes)**: register the following two paths in `RotationAllowlistExtra`. Neither is production `src/`:
   - `docs/spec/verified_count_projection` -- the projection contract. It binds the canonical count to the state ledger and is the SSOT the code change is measured against.
   - `tests/verification/test_verified_count_canonical.nim` -- the canonical-count control. It proves the projection's positive and negative cases, so the rotation cannot land the fix with no in-tree proof that it behaves (same class as the A9/A10/A11/A12/A13 test companions).

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` outside the enumerated paths remains outside the allowlist, and A14 registers nothing in `src/`. Enumeration only, no globs (A4 rule): there is no prefix expansion of `docs/spec/` or `tests/verification/`, so sibling paths under those directories do not ride the registration.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. That does **not** establish that the ROTATION approval scope is unchanged: registering two paths in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry. A14 is therefore recorded as an authorization expansion of exactly two paths, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A14 rotation companion (verified-count projection)`): the measured seven-path delta qualifies; an unregistered sibling under `docs/spec/` and `tests/verification/` still denies `ROT_ALLOWLIST` (exact string match, not a prefix); A14 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended `src/cli/merge_cli.nim` (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged.

5. **Residual fact**: this registration restores only the landability of #993. The product verdict of DEBT#429 (the verified-count projection reads the canonical ledger and the vacuity check consumes the same count) is a separate acceptance target established only by a canonical `main` build and the production acceptance run, not by this landing.

**Approval record (slot)**: Amendment A14 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11/A12/A13 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-04. Basis: the owner's session-level explicit authorization on 2026-12-04 ("all authority-requiring parts fully approved"), plus the measured PR #993 merge_group verdict (`ROT_ALLOWLIST`, the two non-member companions blocked) and the final seven-path delta.

## Amendment A15 (2026-12-05)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by eighteen enumerated paths, covering the Stage 2B anonymous-`&self` enum-tag admission (PR #1036). Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: the landing measurement of PR #1036 (`feat/serde-json-stage2b-grammar`, head `036a88f0`, base `61f4b1c3`). Its 24-path delta changes the closure member `src/verification/llbc_to_canonical.nim`, so the candidate is a ROTATION. Six paths are already allowed: `config/trusted_checker_closure.json`, `docs/spec/rust_certified_subset.md`, `src/generated/type_registry_metadata.json`, the closure member itself, `tests/gateway/rust_lane_cli_acceptance_test.nim` and `tests/unit/test_rust_guard_attempt.nim`. The merge_group `admission-gate` run `47383824035` (candidate `94e25546e83da3e6193afe8308956719678b2355`) recorded `ROT_ALLOWLIST` on the remaining 18 paths; `oldAnchorOk` and `newAnchorOk` were both true.
> Rotation subject: Stage 2B admits the measured serde_json anonymous shared `&self` enum-tag shape, records the default-feature `is_f64` certificate, and classifies the `arbitrary_precision` divergence as `UNSUPPORTED`. The Lean reference extractor's bool-VALUE return fix is the parity companion of the same proof producer. The registered paths are the certificate/C3 evidence, the Lean extractor, the synthetic enum-tag fixture and its unit contract -- all companions of the changed closure member, not new production `src/`.
> This follows the principle established by A2 (2026-09-27), A3 (2026-10-12), A4 (2026-10-13), A5 (2026-10-14), A6 (2026-11-19), A7 (2026-11-20), A8 (2026-11-21), A9 (2026-11-23), A10 (2026-11-23), A11 (2026-11-25), A12 (2026-11-25), A13 (2026-12-03) and A14 (2026-12-04) -- "if the allowlist excludes a rotation's necessary companions, the rotation itself cannot land" -- and the amendment path style of A2 (iii).

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration of existing classes)**: register the following eighteen paths in `RotationAllowlistExtra`, in three classes. None is a new production `src/` path.

   **(a) The recorded proof and C3 evidence** -- the Stage 2B default certificate and the pre-registered contradiction candidate's classification:

   - `experiments/serde-json-stage2b-2026-12/.gitignore`
   - `experiments/serde-json-stage2b-2026-12/axiom.specs.json`
   - `experiments/serde-json-stage2b-2026-12/inputs/verification_scope.isf64.lock`
   - `experiments/serde-json-stage2b-2026-12/runs/default/cert_is_f64.json`
   - `experiments/serde-json-stage2b-2026-12/runs/default/exit_code.txt`
   - `experiments/serde-json-stage2b-2026-12/runs/default/run.txt`
   - `experiments/serde-json-stage2b-2026-12/runs/default/skreport-identity.json`
   - `experiments/serde-json-stage2b-2026-12/runs/default/stderr.txt`
   - `experiments/serde-json-stage2b-2026-12/runs/default/stdout.txt`
   - `experiments/serde-json-contradiction-2026-12/CLASSIFICATION.md`
   - `experiments/serde-json-contradiction-2026-12/locks/verification_scope.is_f64.arbitrary_precision.lock`
   - `experiments/serde-json-contradiction-2026-12/locks/verification_scope.is_f64.default.lock`
   - `experiments/serde-json-contradiction-2026-12/runs/arbitrary-precision-2026-12-05.txt`

   **(b) The Lean parity companion** -- the reference extractor that must agree with the canonical bool-VALUE return, not double-wrap it:

   - `proofs/IR/RustReferenceExtractor.lean`

   **(c) The fixture and its unit contract** -- the synthetic enum-tag shape and the admission/fail-closed controls:

   - `tests/fixtures/rust/axiom_impl_probe/README.md`
   - `tests/fixtures/rust/synth_enum_tag.README.md`
   - `tests/fixtures/rust/synth_enum_tag.synthetic.json`
   - `tests/unit/test_llbc_to_canonical.nim`

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` outside the enumerated paths remains outside the allowlist, and A15 registers nothing in `src/`. Enumeration only, no globs (A4 rule): there is no prefix expansion of `experiments/`, `proofs/`, `tests/fixtures/` or `tests/unit/`.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. That does **not** establish that the ROTATION approval scope is unchanged: registering eighteen paths in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry. A15 is therefore recorded as an authorization expansion of exactly eighteen paths, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A15 rotation companion (Stage 2B enum-tag admission)`): the measured 24-path delta qualifies; unregistered siblings under `experiments/`, `proofs/`, `tests/fixtures/rust/` and `tests/unit/` still deny `ROT_ALLOWLIST` (exact string match, not a prefix); A15 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended `src/cli/merge_cli.nim` (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged.

5. **Residual fact**: this registration restores only the landability of #1036. The product verdicts -- the default-feature `is_f64` certificate and the C3 `UNSUPPORTED` classification -- are established by the recorded artifacts, not by this landing; the `arbitrary_precision` leg remains outside the closed grammar and no C3 product certificate is claimed.

**Approval record (slot)**: Amendment A15 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11/A12/A13/A14 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-05. Basis: the owner's explicit approval in this session selecting "Approve A15 registration" after the measured PR #1036 merge_group verdict (`ROT_ALLOWLIST`, 18 of 24 changed paths blocked, run `47383824035`); the six already-allowed paths and the measured `oldAnchorOk`/`newAnchorOk` were reported with that approval request.

## Amendment A16 (2026-12-05)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by seven enumerated paths, covering the canonical external replay claim boundary (PR #1040). Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: the landing measurement of PR #1040 (`feat/serde-isf64-replay-boundary`, head `5b3f4038`, base `02738b63`). Its 13-path delta changes the trusted closure members `src/core/trusted/claim_authority.nim`, `src/core/trusted/evidence_calculus.nim` and `src/core/trusted/assurance_profile.nim`, so the candidate is a ROTATION. Six paths are already allowed: `config/trusted_checker_closure.json`, `Makefile`, `src/generated/type_registry_metadata.json`, and the three closure members themselves. The merge_group `admission-gate` run `47497274483` (candidate `8d9f1c3f861732d36cf99615118e47aa614bacfc`) recorded `ROT_ALLOWLIST` on the remaining seven paths; `oldAnchorOk` and `newAnchorOk` were both true.
> Rotation subject: bind `ClaimSignal.psReplayCounterexample` to `clDisproved` only when the evidence carries an adopted universal documentation proposition, a declared domain, and an exact in-domain input whose measured boolean contradicts the declared predicate. The same boundary derives `clUnknown` on agreement and `clInvalidEvidence` on malformed evidence; the serde_json `arbitrary_precision` `is_f64` divergence remains docs-only `BUG_SUSPECTED` and is not promoted to `BUG_FOUND`. None of the registered paths is production `src/`.
> This follows the principle established by A2 (2026-09-27), A3 (2026-10-12), A4 (2026-10-13), A5 (2026-10-14), A6 (2026-11-19), A7 (2026-11-20), A8 (2026-11-21), A9 (2026-11-23), A10 (2026-11-23), A11 (2026-11-25), A12 (2026-11-25), A13 (2026-12-03), A14 (2026-12-04) and A15 (2026-12-05) -- "if the allowlist excludes a rotation's necessary companions, the rotation itself cannot land" -- and the amendment path style of A2 (iii).

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration of existing classes)**: register the following seven paths in `RotationAllowlistExtra`, in three classes. None is a new production `src/` path.

   **(a) The binding contract and its docs-only classification evidence**:

   - `docs/spec/external_replay_claim_contract.md`
   - `docs/evidence/serde_json_isf64_docs_only_classification_2026-12-05.md`

   **(b) The boundary and dispatch tests** -- the second channel proving the same evidence cannot silently become `clDisproved`, plus the docs-only display test:

   - `tests/verification/test_replay_claim_authority.nim`
   - `tests/unit/test_serde_isf64_replay_display.nim`

   **(c) The read-only preflight, probe and two-cold-run acceptance tools** -- the evidence producers the contract consumes:

   - `tools/verification/serde_isf64_preflight.nim`
   - `tools/verification/serde_isf64_replay_claim.nim`
   - `tools/verification/serde_isf64_acceptance.nim`

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` outside the enumerated paths remains outside the allowlist, and A16 registers nothing in `src/`. Enumeration only, no globs (A4 rule): there is no prefix expansion of `docs/spec/`, `docs/evidence/`, `tests/verification/`, `tests/unit/` or `tools/verification/`.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. That does **not** establish that the ROTATION approval scope is unchanged: registering seven paths in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry. A16 is therefore recorded as an authorization expansion of exactly seven paths, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A16 rotation companion (canonical external replay claim)`): the measured post-amendment 16-path delta qualifies; unregistered siblings under `docs/spec/`, `docs/evidence/`, `tests/verification/`, `tests/unit/` and `tools/verification/` still deny `ROT_ALLOWLIST` (exact string match, not a prefix); A16 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended `src/cli/merge_cli.nim` (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged.

5. **Residual fact**: this registration restores only the landability of #1040. The claim projection is engine-derived, but wiring it into `ax prove` state/display remains a follow-up; the pinned serde_json `arbitrary_precision` body remains outside the closed v1.5 grammar, so no `ax prove` product verdict is claimed here. The docs-contract divergence remains `BUG_SUSPECTED` with no `recordedBinding`/`E1`, and `BUG_FOUND` is not claimed.

**Approval record (slot)**: Amendment A16 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11/A12/A13/A14/A15 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-05. Basis: the owner's session-level explicit authorization on 2026-12-05 ("full authority ... including PR creation, merge execution, and all required supporting work") plus the measured PR #1040 merge_group verdict (`ROT_ALLOWLIST`, 7 of 13 changed paths blocked, run `47497274483`).

## Amendment A17 (2026-12-05)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by two enumerated paths, covering the `ax prove` display/state wiring of the canonical external replay claim (the follow-up named in A16 §5). Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: the candidate delta of the prove-wiring workstream (`workstream/serde-isf64-rust-claim-wiring`, base `eb4ebd65`). Its changed paths change the trusted closure members `src/cli/axiom_engine.nim` (consume the already-derived claim projection under `<state>/claims` and persist the existing display v3/findingEvidence carrier) and `src/cli/upstream_report_cli.nim` (resolve the adopted overlay from its repo-relative `config/claims/...` path), so the candidate is a ROTATION. The already-allowed paths are: the two closure members themselves, `src/cli/merge_cli.nim` (closure member and A17 registration), `config/trusted_checker_closure.json` (rotation pin), `src/generated/type_registry_metadata.json` (A6), `data/nimtry_baseline.json` (base rotation allowlist), `tests/cli/test_merge_cli.nim` (A2 companion), `docs/spec/external_replay_claim_contract.md` (A16), and `docs/adr/**` (`RotationAdrGlob`). The merge_group `ROT_ALLOWLIST` verdict for this candidate must confirm exactly the two registered companion paths; an unexpected outside path is a new measurement, not an implicit approval, and requires an explicit A17 correction before landing.
> Rotation subject: project an ALREADY-DERIVED `clDisproved` external replay claim into the `ax prove` display/state carrier without re-deriving the outcome or widening the attribution ceiling. The claim projection remains the authority owner of the machine disproof; `buildBugVerdictDisplayJson`/`assessGrounds` remain the ONE attribution authority; `ax prove` remains local/offline (`gh`-free, zero external writes). A non-matching subject or an unadopted specification is skipped with zero behavior change; a matching-but-malformed claim fails closed. None of the registered paths is production `src/`.

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration of existing classes)**: register the following two paths in `RotationAllowlistExtra`. Neither is a new production `src/` path.

   **(a) The prove display/state carrier test** -- the new unit contract for the canonical-projection → display v3/findingEvidence/`renderPersist` path, including the wrong-probe and stripped-grounds deny cases:

   - `tests/unit/test_serde_isf64_replay_state.nim`

   **(b) The reporter overlay-resolution test** -- the existing reporter suite gains the `config/claims/...` resolution case (success, absence, traversal):

   - `tests/unit/test_upstream_report_cli.nim`

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` outside the enumerated paths remains outside the allowlist, and A17 registers nothing in `src/`. Enumeration only, no globs (A4 rule): there is no prefix expansion of `tests/unit/`, `docs/spec/` or `config/`.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. Registering two paths in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry; A17 is therefore recorded as an authorization expansion of exactly two paths, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A17 rotation companion (prove wiring)`): the candidate 11-path delta qualifies; unregistered siblings under `tests/unit/` still deny `ROT_ALLOWLIST` (exact string match, not a prefix); A17 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended closure members (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged.

5. **Residual fact**: A17 restores only the landability of the prove-wiring rotation. The pinned serde_json `arbitrary_precision` body remains outside the closed v1.5 grammar, so the product evidence for the canonical claim projection is still the external replay lane; the docs-contract divergence remains `BUG_SUSPECTED` with no `recordedBinding`/`E1`, and `BUG_FOUND` is not claimed. Canonical-`main` reproducibility evidence remains a separate follow-up.

**Approval record (slot)**: Amendment A17 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11/A12/A13/A14/A15/A16 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-05. Basis: the owner's session-level explicit authorization on 2026-12-05 ("go ahead and proceed with everything ... full approval for permission-requiring parts") plus the locally enumerated PR-B candidate delta, subject to the merge_group `ROT_ALLOWLIST` measurement confirming exactly these two companion paths.
## Amendment G (2026-12-09): selected+EMPTY admission -- gateway scope is independent of the overall selection mode

**Scope**: decision-binding amendment to C.1.2, C.1.3 and C.5, and to the current
B2/identity-gate mapping. The main text is not rewritten; this amendment only
appends. It ratifies the already-implemented B2 behavior and authorizes the
checker predicate fix for a `mode=selected` candidate whose gateway scope is
`EMPTY` because W8 is not selected. It creates no certificate exemption and
relaxes no landing-required test.

**Measured basis**:

- The selector can emit `mode=selected` with `gatewayTestScope=EMPTY`: at least
  one work unit is selected, W8 is absent, and `shards=[]`. A selection mode is
  not a gateway scope. `mode` describes the overall selection;
  `gatewayTestScope` describes the landing-lane test set.
- `ci/checker.mk` currently tests `.mode == "none"` for an empty scope, so it
  rejects a valid selected+EMPTY envelope. The identity gate and policy gate
  therefore fail closed on a shape the selector legitimately emits.
- B2 already implements the correct decision-derived mapping:
  `run_bootstrap = (mode=="full" or (mode=="selected" and ciBootstrap==true))`
  and `run_gateway = (mode=="full" or (mode=="selected" and scope=="ALL"))`.
  For selected+EMPTY, the exact skip set is candidate-build-arm and
  gateway-shard, plus ci-bootstrap when `ciBootstrap==false`.
- `tests/ci/test_vs0_admission_aggregate_fail_closed.nim` covers
  `ValidExecutedJobsSelectedNoW8` with `ciBootstrap=true`. The tests-only lane
  has `ciBootstrap=false` and `ci-bootstrap=skipped`; that exact B2 shape also
  needs a regression fixture.
- C.1.2 already records the selected-without-W8 case as EMPTY. C.1.3's
  `derivedEmpty` rule is the admissibility rule, not a `mode=none` rule. C.5's
  `mode=="none"` sentence is a B2-specific mapping from that time, not the
  general definition of EMPTY.

**Decision**:

1. **Canonical scope equation**. `gatewayTestScope` is `EMPTY` iff W8 is absent
   and `shards=[]`, for `mode in {none, selected}`. `mode=full` implies `ALL`.
   `mode=none` implies `EMPTY` and no selected work units. `mode=selected`
   requires at least one selected work unit and may be `EMPTY` when W8 is absent.
2. **EMPTY admissibility**. An EMPTY envelope is admissible only when all of the
   following hold: `schema == "axiom/ci-select-decision/v1"`; `mode` is
   `none|selected`; `gatewayTestScope=="EMPTY"`; `shards==[]`;
   `derivedEmpty==true`; the `oracleEvidence` binding is present, is
   `axiom/oracle-evidence/v1`, has `derivedEmpty==true`, and carries a 64-hex
   `derivationDigest`; `landingPolicyFloor==false`; W8 is absent from both
   `selectedWorkUnits` and `executableWorkUnits`; and the decision hash is
   present and equals sha256(decision.json).
3. **ciBootstrap independence**. `ciBootstrap` is independent of the gateway
   scope. For EMPTY, `ciBootstrap==true` requires
   `executableWorkUnits==["W2"]`; `ciBootstrap==false` requires
   `executableWorkUnits==[]`. `mode=none` requires `ciBootstrap==false`.
   `mode=selected` permits either value. `selectedWorkUnits` must be an array;
   `executableWorkUnits` must be an array and may contain only `W2` for EMPTY.
4. **Fail-closed predicates**. The checker must reject, not pass, at least:
   `full+EMPTY`; `selected+ALL`; `selected+W8`; non-empty `shards`;
   missing/malformed `oracleEvidence`; `derivedEmpty != true`;
   `landingPolicyFloor==true`; missing/malformed `selectedWorkUnits` or
   `executableWorkUnits`; inconsistent `mode=none` with selected units; and a
   missing, empty, or mismatched decision hash. An empty expected hash is a
   failure, never a skipped check.
5. **B2 mapping**. For selected+EMPTY, B2 derives `run_bootstrap` from
   `ciBootstrap` and `run_gateway=false`. The expected skip set includes
   candidate-build-arm and gateway-shard, plus ci-bootstrap when
   `ciBootstrap==false`. This is not a certificate exemption: the
   landing-required set is accounted as recorded N/A under C.1.3, and
   `ExpectedNodes == AccountedNodes` remains mandatory.
6. **Observation requirement**. Before the checker change is declared closed,
   one actual selected+EMPTY admission run must be observed end to end: a
   tests-only candidate that selects no W2/W8 must produce a successful
   `gateway-identity-gate`, the `gateway-empty-scope-na` record artifact, and
   the B2/aggregate acceptance of the exact decision-derived skip set. A
   synthesized fixture alone is not the observation.
7. **Supersession and non-goals**. C.5's `mode=="none"` sentence is superseded
   only for the selected+EMPTY case; all other C.5 rules stand. This amendment
   creates no cross-root canonical-replay change, no bundle-export change, no
   new certificate exemption, and no claim that the four IR unit guards are
   executed by required CI. The checker change is a trusted-closure rotation
   and must re-anchor `config/trusted_checker_closure.json` in the same PR.

**Approval record (slot)**: Approver: wintrover (owner, sole
`@Archright/architect`). Approval date: 2026-12-09. Basis: the owner's
session-level explicit authorization on 2026-12-09 ("full approval for
permission-requiring parts") plus the measured selected+EMPTY decision envelope,
the B2 decision-derived mapping, and the `ci/checker.mk` rejection. The checker and
closure changes are implemented in a separate rotation PR; this amendment is
the decision leg.

## Amendment A18 (2026-12-09)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by one enumerated path, covering the CHC Spacer soft-truth rotation of PR #1145. Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: the candidate delta of PR #1145 (`feat/ax-prove-chc-candidate-2026-12-08`, base `617c309b`). Its changed paths change the trusted closure members `src/verification/batch_uap/ir_pipeline_runner.nim`, `src/verification/batch_uap/loop_driver.nim` and `src/verification/batch_uap/stages.nim`, so the candidate is a ROTATION. The already-allowed paths are the three closure members themselves, `config/trusted_checker_closure.json` (rotation pin), `data/nimtry_baseline.json` (base rotation allowlist), `src/generated/type_registry_metadata.json` (A6), and `tests/cli/test_merge_cli.nim` (A2 companion, part of the amendment PR but not the PR #1145 delta). The one outside path is the real-pipeline regression test `tests/unit/test_chc_pipeline_preservation.nim`. The merge_group `ROT_ALLOWLIST` verdict for this candidate must confirm exactly this registered companion path; an unexpected outside path is a new measurement, not an implicit approval, and requires an explicit A18 correction before landing.
> Rotation subject: preserve a CHC `UNSAT` result as `orchestrationInductiveValid` soft truth with `certZ3Candidate` when the solver returned UNSAT and the candidate set is empty; `chcInductiveProvedVerdict()` is not exported, does not produce `certGreen`, and does not make the node VKD-admissible. The registered path is the test companion that drives the real `runIrPipeline` CHC branch and asserts `vpInductiveLoop`, `smCHC`, `pkSpacer`, `isUnboundedProved`, and `ogrGenerated`. It is not production `src/`.

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration of an existing class)**: register the following path in `RotationAllowlistExtra`. It is the real-pipeline regression test companion for the CHC Spacer soft-truth rotation, not a production `src/` path.

   - `tests/unit/test_chc_pipeline_preservation.nim`

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` outside the enumerated paths remains outside the allowlist, and A18 registers nothing in `src/`. Enumeration only, no globs (A4 rule): there is no prefix expansion of `tests/unit/`, `tests/cli/`, `docs/adr/` or `src/verification/`.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. Registering one path in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry; A18 is therefore recorded as an authorization expansion of exactly one path, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A18 rotation companion (CHC Spacer soft truth)`): the PR #1145 7-path delta qualifies; the A18 amendment delta qualifies; an unregistered sibling under `tests/unit/` still denies `ROT_ALLOWLIST` (exact string match, not a prefix); A18 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended `src/cli/merge_cli.nim` (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged.

5. **Residual fact**: A18 restores only the landability of PR #1145. The CHC soft truth is not a green certificate and does not change VKD counting; the `orchestrationInductiveValid` VKD-counting follow-up remains separate. No translation-correctness or solver-completeness claim is added.

**Approval record (slot)**: Amendment A18 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11/A12/A13/A14/A15/A16/A17 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-09. Basis: the owner's explicit point-in-time selection "A18 amendment + break-glass" in this session, plus the measured PR #1145 merge_group admission-gate verdict (`ROT_ALLOWLIST`, 7 changed paths, exactly 1 outside, run `48254562441`).

## Amendment A19 (2026-12-10)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by five enumerated paths, covering the Phase 1a work-unit identity producers of #697 PR-A. Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: the measured merge_group `verdict / admission-check` of PR #1180 (`workstream/697-phase1a-identity-producers`, head `8e64e277`, base `524e2c60`, candidate `51fb8399`, run `48586241470`). Its 8-path delta changes the two trusted closure members `src/verification/accounting/execution_context.nim` and `src/verification/obligation/identity.nim`, so the candidate is a ROTATION. Four paths were already allowed: `config/trusted_checker_closure.json` (rotation pin), `src/generated/type_registry_metadata.json` (A6), and the two closure members themselves. The verdict recorded `ROT_ALLOWLIST` on the remaining four paths; `oldAnchorOk` and `newAnchorOk` were both true, `allowlistOk=false`, `subjectDeltaZero=false`, and `delegatedToPlatform=true`.
> Rotation subject: bind four CAS inputs (source closure, toolchain, execution contract, and per-work-unit execution config) into typed values and a deterministic `WorkUnitFingerprint`; every producer fails closed. The producer logic is folded into existing closure members, so no new module joins the trusted closure. `src/verification/canonical_cache.nim` is a compatibility shim that re-exports `identity.WorkUnitFingerprint` and delegates the string-form wrapper to the canonical formula in `execution_context.nim`; it carries no independent formula and is not a new trust surface. The registered test is the unit contract for the four input sensitivities and fail-closed behavior; the registered docs are the binding contract revision and the probe/fold evidence. No reuse-path wiring or VKD claim is part of this rotation.

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration)**: register the following five paths in `RotationAllowlistExtra`, in three classes.

   **(a) The binding contract and its evidence**:

   - `docs/spec/workunit_fingerprint_cas_contract.md`
   - `docs/evidence/697_phase1a_identity_producer_probe_2026-12-10.md`
   - `docs/evidence/rotation_allowlist_identity_producer_prereg_2026-12-10.md`

   **(b) The enumerated compatibility shim** -- it delegates to the canonical formula and is not added to the trusted closure:

   - `src/verification/canonical_cache.nim`

   **(c) The unit contract**:

   - `tests/unit/work_unit_identity_test.nim`

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` outside the enumerated shim remains outside the allowlist, and A19 adds no closure membership. Enumeration only, no globs (A4 rule): there is no prefix expansion of `docs/evidence/`, `docs/spec/`, `src/verification/`, or `tests/unit/`.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. Registering five paths in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry; A19 is therefore recorded as an authorization expansion of exactly five paths, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A19 rotation companion (Phase 1a identity producers)`): the measured 8-path delta qualifies; the A19 amendment delta qualifies; unregistered siblings under `docs/evidence/`, `docs/spec/`, `src/verification/` and `tests/unit/` still deny `ROT_ALLOWLIST` (exact string match, not a prefix); A19 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended `src/cli/merge_cli.nim` (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged.

5. **Residual fact**: A19 restores only the landability of #1180. It does not wire reuse paths or emit `ReuseRecord` (PR-B), does not add `ax report --json` subject binding (PR-C), and does not change VKD counting or claim a cache hit. `canonical_cache.nim` remains non-member production code; the registration is bounded to this rotation and does not make it a trusted-closure member.

**Approval record (slot)**: Amendment A19 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11/A12/A13/A14/A15/A16/A17/A18 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-11. Basis: the owner's explicit point-in-time approval for this Slice 0 landing of PR #1180 in the 2026-12-11 session (no blanket or standing approval), plus the measured PR #1180 merge_group admission-gate verdict (`ROT_ALLOWLIST`, 8 changed paths, exactly 4 outside, run `48586241470`).

## Amendment A20 (2026-12-11)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by seven enumerated paths, covering the Phase 1b reuse-hydration work of #697 PR-B. Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: the local candidate delta of PR-B (`workstream/697-phase1b-reuse-hydration-v2`, base `9d31ea48a399a711fae441f550076278369ce3f4`). The delta changes 15 existing trusted-closure members -- the full work-unit identity/certificate gate, the runtime identity threading, the B1 AxiomSpec reuse removal, and the certificate-hydration runner -- so the candidate is a ROTATION. The already-allowed paths are those 15 closure members themselves, `config/trusted_checker_closure.json` (rotation pin), `src/generated/type_registry_metadata.json` (A6), `src/generated/build_metadata.json` (A8), `docs/spec/workunit_fingerprint_cas_contract.md` (A19), `tests/unit/phase_x10_accounting_test.nim` (A2), `tests/unit/work_unit_identity_test.nim` (A19), `src/cli/merge_cli.nim` (closure member; this amendment edits it), `tests/cli/test_merge_cli.nim` (A2 companion; this amendment edits it), and `docs/adr/**` (`RotationAdrGlob`). The merge_group `ROT_ALLOWLIST` verdict for this candidate must confirm exactly the seven registered companion paths; an unexpected outside path is a new measurement, not an implicit approval, and requires an explicit A20 correction before landing.
> Rotation subject: make reuse authority the full work-unit identity (source closure, toolchain, execution contract, execution config, and work-unit fingerprint) plus a verified certificate artifact, with claims treated as cold evidence and unsigned `AxiomSpec` reuse removed. The identity is captured once per run and threaded through the engine, batch loop, and hydration runner; a missing or mismatched identity fails closed. No new module joins the trusted closure and no VKD/cache-hit claim is added by this rotation.

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration)**: register the following seven paths in `RotationAllowlistExtra`, in two classes.

   **(a) The executable contracts of the changed members**:

   - `tests/gateway/authoritative_hydration_integration_test.nim`
   - `tests/gateway/certificate_hydration_integration_test.nim`
   - `tests/gateway/certificate_hydration_test.nim`
   - `tests/gateway/verified_set_hydration_test.nim`
   - `tests/unit/cert_reconcile_test.nim`
   - `tests/unit/test_verifier_build_identity.nim`

   **(b) This amendment's preregistration evidence**:

   - `docs/evidence/rotation_allowlist_phase1b_prereg_2026-12-11.md`

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` remains outside the allowlist, and A20 adds no production `src/` path. Enumeration only, no globs (A4 rule): there is no prefix expansion of `docs/evidence/`, `tests/gateway/`, or `tests/unit/`.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. Registering seven paths in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry; A20 is therefore recorded as an authorization expansion of exactly seven paths, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A20 rotation companion (Phase 1b reuse hydration)`): the local 31-path delta qualifies; the A20 amendment delta qualifies; unregistered siblings under `docs/evidence/`, `tests/gateway/`, and `tests/unit/` still deny `ROT_ALLOWLIST` (exact string match, not a prefix); A20 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended closure members (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged. It also refreshes the stale live-main pin entry for `src/cli/kani_lane_cli.nim`, which is not part of this PR's delta.

5. **Residual fact**: A20 restores only the landability of PR-B. It does not add PR-C (`ax report --json` subject binding), PR-D/PR-E, or any VKD claim. The B1 AxiomSpec reuse removal is a code-contract change in existing closure members; it is not a new trust-surface membership. Claims remain cold evidence and no cache hit is claimed.

**Approval record (slot)**: Amendment A20 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11/A12/A13/A14/A15/A16/A17/A18/A19 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-11. Basis: the owner's explicit point-in-time approval for this PR-B landing in the 2026-12-11 session (no blanket or standing approval), subject to the merge_group `ROT_ALLOWLIST` measurement confirming exactly the seven companion paths.

## Amendment A21 (2026-12-11)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by four enumerated paths, covering the C1a observation-only subject binding of #697 PR-C. Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: the local candidate delta of PR-C (`workstream/697-c1-subject-binding`, base `d88844034f17a2d4ec61b514df1ef7e45d1c55a7`). The delta changes five existing trusted-closure members -- `axiom_engine` (persist envelope), `report_cli` (report attachment), `execution_context` (producer), `report_engine` (read-path comparison), and `merge_cli` (this amendment) -- so the candidate is a ROTATION. The already-allowed paths are those five closure members themselves, `config/trusted_checker_closure.json` (rotation pin), `src/generated/type_registry_metadata.json` (A6), `tests/unit/report_engine_test.nim` (A7), `tests/unit/work_unit_identity_test.nim` (A19), `tests/cli/test_merge_cli.nim` (A2 companion; this amendment edits it), and `docs/adr/**` (`RotationAdrGlob`). The merge_group `ROT_ALLOWLIST` verdict for this candidate must confirm exactly the four registered companion paths; an unexpected outside path is a new measurement, not an implicit approval, and requires an explicit A21 correction before landing.
> Rotation subject: record the measured Git commit and tree at prove start, persist them at the state-document root as `axiom.run-subject.v1`, and attach a read-path `subjectStatus` with `matchesCurrent` and reasons. A missing, malformed, dirty-worktree, or unmeasurable subject is UNBOUND; it never changes the exit code, never fabricates a match, and never authorizes reuse. This is observation-only and does not claim VKD or cache hits.

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration)**: register the following four paths in `RotationAllowlistExtra`, in two classes.

   **(a) The executable contracts of the changed members**:

   - `tests/unit/test_bug_attribution_display.nim`
   - `tests/unit/test_certificate_lifecycle_v3_test.nim`

   **(b) This amendment's documentation companions**:

   - `docs/spec/697_cache_recovery_design.md`
   - `docs/evidence/rotation_allowlist_c1_prereg_2026-12-11.md`

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` remains outside the allowlist, and A21 adds no production `src/` path. Enumeration only, no globs (A4 rule): there is no prefix expansion of `docs/spec/`, `docs/evidence/`, or `tests/unit/`.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. Registering four paths in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry; A21 is therefore recorded as an authorization expansion of exactly four paths, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A21 rotation companion (PR-C subject binding)`): the local 15-path delta qualifies; the A21 amendment delta qualifies; unregistered siblings under `docs/spec/`, `docs/evidence/`, and `tests/unit/` still deny `ROT_ALLOWLIST` (exact string match, not a prefix); A21 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended closure members (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged.

5. **Residual fact**: A21 restores only the landability of PR-C's C1a observation-only slice. It does not add C1b fail-closed admission, PR-D/PR-E, the C2 full-scope fresh-exit contract, or any VKD/cache-hit claim.

**Approval record (slot)**: Amendment A21 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11/A12/A13/A14/A15/A16/A17/A18/A19/A20 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-11. Basis: the owner's explicit point-in-time approval of the C1a landing in the 2026-12-11 session (no blanket or standing approval), subject to the merge_group `ROT_ALLOWLIST` measurement confirming exactly the four companion paths.

## Amendment A22 (2026-12-12)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by two enumerated paths, covering the C1b fail-closed run-subject admission of #697. Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: the local candidate delta of PR-C1b (`workstream/697-c1b-subject-admission`, base `5088a160773e287bb2200b54ad69a7761c995ee5`). The delta changes four existing trusted-closure members -- `axiom_engine` (prove-side subject precondition), `report_cli` (read-path subject re-decision), `verification_decision_authority` (PASS precondition), and `merge_cli` (this amendment); `report_engine` already supplies the C1a subject observation and is unchanged -- so the candidate is a ROTATION. The already-allowed paths are those four closure members themselves, `config/trusted_checker_closure.json` (rotation pin), `src/generated/type_registry_metadata.json` (A6), `tests/unit/report_engine_test.nim` (A7), `tests/cli/test_merge_cli.nim` (A2 companion; this amendment edits it), and `docs/adr/**` (`RotationAdrGlob`). The merge_group `ROT_ALLOWLIST` verdict for this candidate must confirm exactly the two registered companion paths; an unexpected outside path is a new measurement, not an implicit approval, and requires an explicit A22 correction before landing.
> Rotation subject: a run-level PASS requires both the execution-identity binding of §17.1 and the run-subject binding of §17.2. On the prove path, `subjectBound` is false when the run could not record a measurable commit/tree (missing, malformed, or dirty tracked worktree); on the report path, it is false when `subjectStatus.matchesCurrent` is false (missing, malformed, unmeasurable, commit mismatch, or tree mismatch). An unbound PASS is demoted to INCONCLUSIVE with `gateVerdict=FAIL` and exit 1. Rules 1-6 and 10 are unchanged: a non-PASS fact can never be promoted by the subject check. This amendment adds no C2, PR-E, VKD, or cache-hit claim.

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration)**: register the following two paths in `RotationAllowlistExtra`:

   - `docs/spec/execution_accounting_contract.md`
   - `docs/evidence/rotation_allowlist_c1b_prereg_2026-12-12.md`

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` remains outside the allowlist, and A22 adds no production `src/` path. Enumeration only, no globs (A4 rule): there is no prefix expansion of `docs/spec/`, `docs/evidence/`, or `tests/`.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. Registering two paths in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry; A22 is therefore recorded as an authorization expansion of exactly two paths, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A22 rotation companion (C1b subject admission)`): the local delta qualifies; the A22 amendment delta qualifies; unregistered siblings under `docs/spec/`, `docs/evidence/`, and `tests/` still deny `ROT_ALLOWLIST` (exact string match, not a prefix); A22 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended closure members (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged.

5. **Residual fact**: A22 restores only the landability of the C1b fail-closed subject-admission slice. It does not add C1a rework, PR-D/PR-E, the C2 full-scope fresh-exit contract, or any VKD/cache-hit claim.

**Approval record (slot)**: Amendment A22 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11/A12/A13/A14/A15/A16/A17/A18/A19/A20/A21 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-12. Basis: the owner's explicit point-in-time approval of the C1b plan in the 2026-12-12 session (no blanket or standing approval), subject to the merge_group `ROT_ALLOWLIST` measurement confirming exactly the two companion paths.

## Amendment A23 (2026-12-12)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by six enumerated paths, ratifying the #696 tail-position `ckIfStmt` wire-support rotation that landed in PR #1214. Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: PR #1214 (`workstream/696-ckifstmt-tail-wire`, base `b5437739c568afd66dbe6f795f97e41f69d7b9b3`, merge `60b9e236bcacb670dbe793809e7d2b623fb037dc`). The delta changes the existing trusted-closure member `src/verification/ast_wire.nim` and the independent Lean reference extractor `proofs/IR/ReferenceExtractor.lean`; `src/cli/merge_cli.nim` (this amendment) and `config/trusted_checker_closure.json` are closure members/pin. The already-allowed paths are the two closure members themselves, `config/trusted_checker_closure.json` (rotation pin), `src/generated/type_registry_metadata.json` (A6), and `docs/adr/**` (`RotationAdrGlob`); this record also edits `tests/cli/test_merge_cli.nim` (A2 companion). The six registered companions are the independent Lean extractor, the differential/unit wire test, the continuity-contract addendum, the operational-slice pinned fresh-prove counts, the re-emitted exact-inventory baseline, and the preregistration evidence. The registration already landed in `RotationAllowlistExtra`; this record supplies the missing decision record and tests and does not widen the allowlist.
> Rotation subject: extend the certified-subset wire codec and the independent Lean reference extractor to the tail-position value form of `ckIfStmt` -- the function body's last statement, a required `ckElse`, and one expression per branch -- while preserving early-return encoding, `ckIfExpr` rejection, fail-closed boundaries, and exit codes. This amendment adds no full-scope fresh-prove exit 0, certificate re-prove, VKD, or cache-hit claim.

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration)**: register the following six paths in `RotationAllowlistExtra`:

   - `.github/workflows/axiom-operational-slice.yml`
   - `data/proof_ratchet_baseline.json`
   - `docs/evidence/rotation_allowlist_ckifstmt_wire_prereg_2026-12-12.md`
   - `docs/spec/certification_continuity_contract.md`
   - `proofs/IR/ReferenceExtractor.lean`
   - `tests/verification/test_extraction_agreement.nim`

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` remains outside the allowlist, and A23 adds no new production `src/` path. Enumeration only, no globs (A4 rule): there is no prefix expansion of `.github/workflows/`, `data/`, `docs/evidence/`, `docs/spec/`, `proofs/`, or `tests/verification/`. The `.github/workflows/axiom-operational-slice.yml` registration is exact and does not authorize any other workflow path.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. Registering six paths in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry; A23 is therefore recorded as an authorization expansion of exactly six paths, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A23 rotation companion (ckIfStmt tail wire)`): the #1214 10-path delta qualifies; the A23 amendment delta qualifies; unregistered siblings under `.github/workflows/`, `data/`, `docs/evidence/`, `docs/spec/`, `proofs/`, and `tests/verification/` still deny `ROT_ALLOWLIST` (exact string match, not a prefix); A23 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (landed in PR #1214 -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended closure members (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged. This record adds the missing ADR entry and tests; it does not change the already-landed allowlist.

5. **Residual fact**: A23 ratifies only the #1214 wire-set rotation. It does not close #696 (fresh full-scope prove and certificate re-prove remain separate evidence work), does not close #1208, and adds no PR-E, VKD, or cache-hit claim.

**Approval record (slot)**: Amendment A23 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11/A12/A13/A14/A15/A16/A17/A18/A19/A20/A21/A22 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-12. Basis: the owner's explicit point-in-time approval of PR-E0 (A23 ADR record + A23 tests + #1214 epoch record) in the 2026-12-12 session (no blanket or standing approval). The six-path registration already landed in PR #1214; this record and its tests do not add or widen any path.

## Amendment A24 (2026-12-12)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by five enumerated paths, ratifying the #696 `calcDynamicTimeoutCore` kernel-constant-resolution and path-guarded overflow rotation. Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: the local candidate delta of `workstream/696-calc-const-resolution` (base `cfa231d0fca47619de6f4e51a6b1bf1488441494`). The delta changes existing trusted-closure members -- `ast_to_ir.nim` (kernel-constant folding), `axiom_pragmas_macros.nim` (passes the kernel-constant environment), `ir_to_smt_chunk3.nim` (path-guarded overflow goals), `constants.nim` (the kernel-constant table and timeout caps), `orchestrator_topology_worker.nim` (inlined cap expressions), and `merge_cli.nim` (this amendment) -- so the candidate is a ROTATION. The already-allowed paths are those closure members themselves, `config/trusted_checker_closure.json` (rotation pin), `src/generated/type_registry_metadata.json` (A6), `.github/workflows/axiom-operational-slice.yml` and `data/proof_ratchet_baseline.json` (A23), `tests/cli/test_merge_cli.nim` (A2 companion; this amendment edits it), and `docs/adr/**` (`RotationAdrGlob`). The five registered companions are the obligation-semantics contract, the three unit/differential test contracts, and this amendment's preregistration evidence. The merge_group `ROT_ALLOWLIST` verdict for this candidate must confirm exactly the five registered companion paths; an unexpected outside path is a new measurement, not an implicit approval, and requires an explicit correction before landing.
> Rotation subject: make `calcDynamicTimeoutCore` provable at the IR/SMT boundary by resolving non-param/non-local kernel constants to literals in the trusted AST->IR lowering, emitting path-guarded overflow goals in the trusted IR->SMT lowering, and inlining the timeout cap expressions so the overflow goals reference no unbound let-binding. The full-scope raw outcome remains the documented fail-closed one (prove/report exit 1, projector `UNKNOWN` exit 3 neutral); `calcDynamicTimeoutCore` remains `NOT_VERIFIABLE` (Z3 candidate only, never promoted). This amendment adds no PASS-exit 0, VKD, cache-hit, or PR-E claim.

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration)**: register the following five paths in `RotationAllowlistExtra`:

   - `docs/evidence/rotation_allowlist_calc_timeout_kernel_const_prereg_2026-12-12.md`
   - `docs/spec/obligation_semantics.md`
   - `tests/trusted/test_ir_to_smt.nim`
   - `tests/unit/kernel_const_resolution_test.nim`
   - `tests/unit/orchestrator_timeout_overflow_test.nim`

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` remains outside the allowlist, and A24 adds no new production `src/` path. Enumeration only, no globs (A4 rule): there is no prefix expansion of `docs/evidence/`, `docs/spec/`, `tests/trusted/`, or `tests/unit/`.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. Registering five paths in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry; A24 is therefore recorded as an authorization expansion of exactly five paths, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A24 rotation companion (calc timeout kernel constants)`): the #696 15-path delta qualifies; the A24 amendment delta qualifies; unregistered siblings under `docs/evidence/`, `docs/spec/`, `tests/trusted/`, and `tests/unit/` still deny `ROT_ALLOWLIST` (exact string match, not a prefix); A24 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended closure members (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged.

5. **Residual fact**: A24 ratifies only the #696 kernel-constant-resolution and path-guarded overflow rotation. It does not close #696 (fresh full-scope exit 0 and certificate re-prove remain separate evidence work), does not close #1208, and adds no PR-E, VKD, or cache-hit claim.

**Approval record (slot)**: Amendment A24 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11/A12/A13/A14/A15/A16/A17/A18/A19/A20/A21/A22/A23 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-12. Basis: the owner's explicit point-in-time approval of the #696 calc rotation (A24 ADR record + A24 tests + baseline/workflow re-pin + reanchor) in the 2026-12-12 session (no blanket or standing approval), subject to the merge_group `ROT_ALLOWLIST` measurement confirming exactly the five companion paths.

## Amendment A25 (2026-12-12)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by three enumerated paths, ratifying the PR-E1 VKD recovery rotation in #697 / DEBT#548. Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: PR-E1 adds `ax vkd recover` to the existing trusted-closure member `src/cli/vkd_sync_cli.nim`. The recovery command classifies the in-scope VKS symbols as ADMITTED/STALE/MISSING/UNREACHABLE, re-proves only reachable stale/missing targets through the real engine, writes a deterministic ledger under `build/vkd_recovery/`, and leaves `data/baseline.json` byte-identical unless `--update-baseline` is explicit. PR-E1 fixes only `normalizeMaxWorkers`; `proximityScore` is UNREACHABLE/out of scope by owner decision. The already-allowed paths are the closure members themselves, `config/trusted_checker_closure.json` (rotation pin), `src/generated/type_registry_metadata.json` (A6), `Makefile` (A2 companion), and `docs/adr/**` (`RotationAdrGlob`); this record also edits `tests/cli/test_merge_cli.nim` (A2 companion). The three registered companions are the recovery contract test, the preregistration evidence, and the aligned design note. This amendment was drafted as A24 and is renumbered A25 because A24 was allocated to #696 by PR #1225; the underlying owner approval is the same explicit 2026-12-12 point-in-time PR-E1 approval, not a new approval.
> Rotation subject: add the additive `ax vkd recover` command to `src/cli/vkd_sync_cli.nim`. This amendment adds no full-scope fresh-prove exit 0, certificate re-prove claim beyond the scoped `normalizeMaxWorkers` target, PR-E2 CI epoch cutover, or cache-hit claim.

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration)**: register the following three paths in `RotationAllowlistExtra`:

   - `docs/evidence/rotation_allowlist_vkd_recovery_prereg_2026-12-12.md`
   - `docs/spec/697_cache_recovery_design.md`
   - `tests/cli/test_vkd_recover.nim`

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` remains outside the allowlist, and A25 adds no new production `src/` path. Enumeration only, no globs (A4 rule): there is no prefix expansion of `docs/evidence/`, `docs/spec/`, or `tests/cli/`.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. Registering three paths in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry; A25 is therefore recorded as an authorization expansion of exactly three paths, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A25 rotation companion (VKD recovery)`): the PR-E1 eight-path delta qualifies; the A25 amendment delta qualifies; unregistered siblings under `docs/evidence/`, `docs/spec/`, `tests/cli/`, and non-member production `src/` still deny `ROT_ALLOWLIST` (exact string match, not a prefix); A25 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended closure members (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged.

5. **Residual fact**: A25 ratifies only the PR-E1 `ax vkd recover` rotation. It does not close #697 (PR-E2 CI epoch cutover and post-merge `push(main)` observation remain), does not close #696 full-scope exit 0 or certificate re-prove, does not close #1208, and adds no new VKD/cache-hit claim.

**Approval record (slot)**: Amendment A25 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11/A12/A13/A14/A15/A16/A17/A18/A19/A20/A21/A22/A23/A24 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-12. Basis: the owner's explicit point-in-time approval of PR-E1 (A24 ADR/allowlist/test registration) in the 2026-12-12 session, in response to the A24 authorization question (no blanket or standing approval). This is the same explicit 2026-12-12 owner approval, renumbered A25 because A24 was allocated to #696 by PR #1225; no new approval is claimed.

## Amendment A26 (2026-12-14)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by ten enumerated paths, ratifying the SPEC-SERDE-ENUM-LINE-1375 rotation in PR #1258. Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: PR #1258 admits a second Kani refutation profile (`enum-line-1375`) into the existing lane entry point `src/cli/kani_lane_cli.nim`, which is a trusted-closure member. The change is additive: the profile is selected by `--profile enum-line-1375`, the default `c3` profile is unchanged, the C3 state layout is unchanged, and the C3 evidence gate default is unchanged. The profile refutes serde-rs/json issue 1375 -- the `deserialize_enum` string path at `src/de.rs:1897` omits `fix_position`, so an invalid unit variant reports `Error::line() == 0` instead of line 1. The profile is an admitted `BUG_SUSPECTED` refutation with the attribution ceiling and the observation-equivalence caveat recorded in `docs/spec/kani_c3_refutation_contract.md` §13. The already-allowed paths are the closure member itself, `config/trusted_checker_closure.json` (rotation pin), `src/generated/type_registry_metadata.json` (A6), `data/nimtry_baseline.json` (A2 companion), `Makefile` (A2 companion), and `docs/adr/**` (`RotationAdrGlob`); this record also edits `tests/cli/test_merge_cli.nim` (A2 companion).
> Rotation subject: add the additive `enum-line-1375` Kani profile to `src/cli/kani_lane_cli.nim`. This amendment adds no new production `src/` path, does not change the C3 verdict surface, and makes no upstream-fix or soundness claim for the Kani observation-equivalence model.

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration)**: register the following ten paths in `RotationAllowlistExtra`:

   - `config/claims/serde_enum_line_1375.json`
   - `docs/evidence/kani_enum_line_1375_local_acceptance_2026-12-14.md`
   - `docs/evidence/rotation_allowlist_kani_1375_prereg_2026-12-14.md`
   - `docs/spec/kani_c3_refutation_contract.md`
   - `tests/fixtures/rust/kani/serde_json_1375/Cargo.lock`
   - `tests/fixtures/rust/kani/serde_json_1375/Cargo.toml`
   - `tests/fixtures/rust/kani/serde_json_1375/src/lib.rs`
   - `tests/unit/kani_enum_line_1375_runtime_test.nim`
   - `tests/unit/kani_lane_contract_test.nim`
   - `tools/ci/kani_c3_evidence_gate.nim`

   The enumerated set is ten entries because the preregistration record is the amendment's own evidence object; the measured PR #1258 merge_group `ROT_ALLOWLIST` verdict named the other nine, and the tenth is the prereg this amendment registers, exactly as A25 registered its own prereg.

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` remains outside the allowlist, and A26 adds no new production `src/` path. Enumeration only, no globs (A4 rule): there is no prefix expansion of `config/claims/`, `docs/evidence/`, `docs/spec/`, `tests/fixtures/`, `tests/unit/`, or `tools/ci/`.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. Registering ten paths in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry; A26 is therefore recorded as an authorization expansion of exactly ten paths, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A26 rotation companion (Kani enum-line profile)`): the PR #1258 measured delta qualifies; the A26 amendment delta qualifies; unregistered siblings under `config/claims/`, `docs/evidence/`, `docs/spec/`, `tests/fixtures/`, `tests/unit/`, and `tools/ci/` still deny `ROT_ALLOWLIST` (exact string match, not a prefix); A26 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended closure members (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged.

5. **Residual fact**: A26 ratifies only the PR #1258 `enum-line-1375` profile rotation. It does not assert an upstream fix in serde_json, does not make the full `from_str::<Animal>` path Kani-model-checkable (the grisu float symex limit stands), and adds no C3 verdict-surface, epoch, or soundness claim beyond the recorded `BUG_SUSPECTED` ceiling.

**Approval record (slot)**: Amendment A26 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11/A12/A13/A14/A15/A16/A17/A18/A19/A20/A21/A22/A23/A24/A25 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-14. Basis: the owner's explicit point-in-time approval of the PR #1258 A26 amendment (allowlist registration + prereg + tests + reanchor) in the 2026-12-14 session, in response to the A26 authorization question (no blanket or standing approval).

## Erratum (2026-12-15) -- A26 item 5 causal attribution

Item 5 above is preserved verbatim; this erratum appends after it and rewrites nothing. The conclusion of item 5 stands: the full `from_str::<Animal>` path is not Kani-model-checkable within the measured budget. Only its stated cause is corrected. The parenthetical attribution of that non-completability to the grisu float symbolic-execution limit is not supported by measurement. The measured cost sits in the serde_json error-construction path: building a `format_args!` value, converting it with `to_string()`, and scanning it in `parse_line_col` with `rfind(" at line ")`. A harness that calls only `Error::invalid_type(Unexpected::UnitVariant, _)` with no parser also fails to complete, while a static-string `Error::custom` completes in seconds, so the cost is neither parsing nor float formatting. The observation is recorded as `INFEASIBLE_WITHIN_600S` for this instrument, subject, harness, and budget, as stated in `docs/spec/kani_c3_refutation_contract.md` section 13.3, `config/claims/serde_enum_line_1375.json` `semanticCaveats`, and `docs/evidence/kani_enum_line_1375_local_acceptance_2026-12-14.md`.

**Procedure note**: this record is a factual erratum, not an amendment of A2 (i). It changes no authorization scope, allowlist registration, `trustedCheckerTreeClosure` membership, pin, trust surface, code, or test. The owner (`wintrover`, sole `@Archright/architect`) selected the precedent-based NORMAL-path append on 2026-12-15, following the in-place factual-correction precedent of PR #1189 (`34b8e6cf`). No new approval slot is asserted here and no authorization expansion is claimed.

## Amendment A27 (2026-12-16)

**Scope**: finite amendment of A2 (i) -- expand the rotation companion set by two enumerated paths, ratifying the PR #1298 rust-subject diagnostics rotation (#1292 / #1294). Decision binding. The main text is not rewritten; this amendment only appends.

> Basis: PR #1298 edits two trusted-closure members. `src/verification/rust_input_contract.nim` names the Cargo workspace failure cause in the rust-lane input-contract diagnostics (#1292) while keeping every refusal fail-closed; `src/core/trusted/axiom_pragmas_procs.nim` binds const/static items in the scope-lock `signatureHash` lookup (#1294) without changing the public symbol set. The already-allowed paths are the two closure members themselves, `src/cli/rust_lane_cli.nim` (closure member, `--target` NotFound workspace hint), `config/trusted_checker_closure.json` (rotation pin), `data/nimtry_baseline.json` (A2 companion; the three SOLID warnings re-fingerprint), `src/generated/type_registry_metadata.json` (A6), `docs/spec/rust_certified_subset.md` (A5 companion), and `tools/release/bundle_tool.nim` + `tests/unit/test_bundle_tool_scope_lock.nim` + `tests/unit/test_scope_lock_signature_binding.nim` (already-registered #1293/#494 companions). The PR #1298 merge_group `ROT_ALLOWLIST` verdict measured exactly one outside path: the input contract regression suite `tests/unit/test_rust_input_contract.nim`. This amendment registers that one path.
> Rotation subject: add workspace-cause diagnostics to `src/verification/rust_input_contract.nim` and const/static binding to `src/core/trusted/axiom_pragmas_procs.nim`. This amendment adds no new production `src/` path, does not widen the rust-lane acceptance surface, and makes no verification or soundness claim beyond the recorded single-crate v1 limit.

1. **Amendment (finite amendment of A2 (i) -- explicit enumeration)**: register the following two paths in `RotationAllowlistExtra`:

   - `docs/evidence/rotation_allowlist_rust_input_contract_prereg_2026-12-16.md`
   - `tests/unit/test_rust_input_contract.nim`

   The enumerated set is two entries because the subject members and every other changed path are already allowed (pin@B keys or earlier companions); the in-tree regression suite is the only outside path the #1298 merge_group `ROT_ALLOWLIST` verdict measured, and this amendment's preregistration record is the amendment's own evidence object (the A25/A26 pattern).

2. **Scope bound**: A2 (i) is preserved -- non-member production `src/` remains outside the allowlist, and A27 adds no new production `src/` path. Enumeration only, no globs (A4 rule): there is no prefix expansion of `tests/unit/`.

3. **Authorization delta -- an expansion, stated as one**: A2 (ii) establishes that clause (1) is evaluated only on the ROTATION path, so NORMAL-path classification is unchanged. Registering two paths in `RotationAllowlistExtra` widens the set of paths a ROTATION candidate delta may carry; A27 is therefore recorded as an authorization expansion of exactly two paths, not as a non-expansion. The bound is proven by the tests in `tests/cli/test_merge_cli.nim` (suite `adjudicateRotation -- Amendment A27 rotation companion (rust-subject diagnostics)`): the PR #1298 eleven-path delta qualifies; the A27 amendment delta qualifies; unregistered siblings under `tests/unit/`, `src/verification/`, `docs/spec/`, and `tools/release/` still deny `ROT_ALLOWLIST` (exact string match, not a prefix); A27 is inert on a NORMAL delta; and the same delta with a stale pin@H still records `ROT_NEW_PIN`.

4. **Code companion change**: `src/cli/merge_cli.nim` `RotationAllowlistExtra` update (lands in this same PR -- it is a trustSurface member, so `TRUST_SURFACE_MODIFIED`), and re-anchoring the rotation's formal `trustedCheckerTreeClosure` for the amended closure members (item 4 match -- ADR-0025 section 7). The re-anchor is a value update: membership is unchanged.

5. **Residual fact**: A27 ratifies only the PR #1298 rust-subject diagnostics rotation. It does not make Cargo workspace subjects verifiable (v1 supports single-crate subjects only), does not widen the certified subset beyond const/static declaration binding, and adds no rust-lane verdict-surface, epoch, or soundness claim.

**Approval record (slot)**: Amendment A27 finitely amends A2 (i), so it requires explicit approval exactly as A5/A6/A7/A8/A9/A10/A11/A12/A13/A14/A15/A16/A17/A18/A19/A20/A21/A22/A23/A24/A25/A26 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-16. Basis: the owner's explicit point-in-time approval of the PR #1298 A27 amendment (allowlist registration + prereg + tests + reanchor) in the 2026-12-16 session, in response to the A27 authorization question (no blanket or standing approval).

## Amendment A28 (2026-12-17)

**Scope**: finite amendment of A2 (i) for the PR #1310 carrier-accounting rotation. This decision is binding and append-only; the prior text is unchanged.

**Basis**: P0-A makes the run-accounting eligibility map name the unit that the wave actually examines, rather than adding a second, unattempted unit named for the synthesized carrier. The two production paths are existing closure members, and the pin and generated type registry are already admitted. The [failed queue job](https://github.com/Archright/Axiom/actions/runs/49893130593/job/153763148332) recorded `ROT_ALLOWLIST` with both anchors valid. The five-path product delta against current main was independently checked and only its native regression suite fell outside the existing allowlist.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following two paths:

   - The native suite `tests/unit/candidate_eligibility_test.nim` retains all five product regression cases where they belong.
   - The [carrier-accounting preregistration](../evidence/rotation_allowlist_carrier_accounting_prereg_2026-12-17.md) is the decision's evidence companion at `docs/evidence/rotation_allowlist_carrier_accounting_prereg_2026-12-17.md`.

2. **Scope bound**: this authorizes two exact strings in ROTATION only, not any directory, prefix, or new production source. The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A28 suite in `tests/cli/test_merge_cli.nim` exercises the measured five-path product delta and the full nine-path amended delta. Unregistered neighbors still return `ROT_ALLOWLIST`, the registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: follow the [A27 landing](https://github.com/Archright/Axiom/pull/1298) in the same PR. `src/cli/merge_cli.nim` is a closure member and a local `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path. The base-built judge remains unchanged for this landing; the normal queue is allowed only if the App and required checks admit it under [ADR-0054](0054-no-wait-admission.md). Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer, changing only the three affected member blobs relative to main. Do not treat the local advisory as an App verdict or as a delegation to use a manual lane.

**Approval record (slot)**: wintrover (owner and sole `@Archright/architect`) gave point-in-time approval on 2026-12-17 by selecting the option to approve both paths for PR #1310. The [original response as recorded on the PR](https://github.com/Archright/Axiom/pull/1310#issuecomment-7798503596) translates to “Approve both paths (Recommended).” This approval covers this finite amendment only, and is not manual-merge authorization.

## Amendment A29 (2026-12-18)

**Scope**: finite amendment of A2 (i) for the remaining open debt-resolution rotations (issues #1320, #1321, #1323, #1318, #1319, #1316). This decision is binding and append-only; the prior text is unchanged.

**Basis**: each of the six debt fixes edits trusted-checker closure members, so its landing delta is classified `ROTATION`. The [failed PR #1343 queue job](https://github.com/Archright/Axiom/actions/runs/50291514482/job/155124821050) recorded `ROT_ALLOWLIST` with `oldAnchorOk: true` and `newAnchorOk: true`, and its `rotationCheck.changed` list showed the three native suites (`tests/unit/test_kernel_completeness_inventory.nim`, `tests/unit/test_wpj2_cde.nim`, `tests/unit/test_wpj4_ladder.nim`) as the only paths outside the existing allow set; every other changed path (the closure members, the pin, `data/nimtry_baseline.json`, and the generated type registry) was already admitted. Inspecting the remaining five pending deltas against current main finds the same class of non-member companions: contract documentation, native regression suites, and four existing non-member production paths (`src/core/trusted/private/canonical_chc_compiler.nim`, `src/verification/cegar_adapter.nim`, `src/verification/evidence_bundle/bundle_export.nim`, `src/verification/evidence_bundle/bundle_schema.nim`).

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following nineteen paths, in six issue groups:

   - Issue #1320 / PR #1343: `tests/unit/test_kernel_completeness_inventory.nim`, `tests/unit/test_wpj2_cde.nim`, `tests/unit/test_wpj4_ladder.nim`.
   - Issue #1321 (solver decision and replay alignment): the changed paths are the design note `docs/design/r4_promotion_eligibility_aggregate.md`, the four specification documents `docs/spec/ci_optimization_tcb_judgments.md`, `docs/spec/counterexample_replay_adapter.md`, `docs/spec/provenance_contract_v3.md`, and `docs/spec/z3_pool_determinism.md`, the compiler helper `src/core/trusted/private/canonical_chc_compiler.nim`, and the two unit test suites `tests/unit/test_counterexample_validator.nim` and `tests/unit/z3_error_response_detector_test.nim`.
   - Issue #1323: `src/verification/cegar_adapter.nim`, `tests/gateway/cegar_engine_feature_test.nim`.
   - Issue #1318: `src/verification/evidence_bundle/bundle_export.nim`, `src/verification/evidence_bundle/bundle_schema.nim`.
   - Issue #1319: `tests/unit/test_cert_writer_v3.nim`, `tests/verification/test_cert_writer_claim_branch.nim`, `tests/verification/test_cert_writer_general_path.nim`.
   - Issue #1316: `tests/unit/test_proximity_score_canonical_spike.nim`.

2. **Scope bound**: this authorizes nineteen exact strings in ROTATION only, not any directory, prefix, or new production source (the four production `src/` entries are existing files, enumerated individually as A11 did for its rotation companions). Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A29 suite in `tests/cli/test_merge_cli.nim` exercises a full delta carrying the enumerated paths and rejects same-directory, exact-prefix, and sibling production-source neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue, and the base-built judge is used for every product PR that follows. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A29 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A28 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-18. Basis: the owner's session-level authorization on 2026-12-18 to resolve the remaining open debt issues by actual fix, verification, and merge, plus the measured PR #1343 merge_group `ROT_ALLOWLIST` verdict (run 50291514482, job 155124821050). This approval covers this finite registration only and is not manual-merge authorization.


## Addendum (2026-12-19): DEBT#467 resolved -- selector B full-tree compile

This addendum records the closure of DEBT#467 (Amendment C section C.3). It
does not amend A2(i), the closure membership, or any trust-surface
configuration; the prior text is unchanged.

- The `select` job of `.github/workflows/runner-pool-acceptance.yml` no longer
  compiles `tools/ci/impact_closure_selector.nim` from the candidate checkout.
  The candidate-tree "Build selector (impact-closure -- candidate tree)" step
  is removed.
- The B-full-tree compile step now compiles
  `tools/ci/impact_closure_selector.nim` inside the detached B worktree
  (`/tmp/btree`) with the same hermetic flags as `derive_checker_closure` and
  `proof_reconcile_gate`, and copies `bin/impact-closure` into
  `$GITHUB_WORKSPACE/bin/`. The selector invoked by "Run selector" is therefore
  built from the B tree (base SHA), while H remains data only (ADR-0025
  Amendment C / ADR C2 Gate A).
- `tools/ci/impact_closure_selector.nim` was already a `trustedCheckerTreeClosure`
  seed member and its source pin is unchanged by this fix. The residual
  candidate-tree build boundary described in section C.3 is retired.
- Regression coverage: `tests/ci/test_merge_group_closure_ref.nim` asserts that
  the workflow contains exactly one selector source occurrence, that the
  compile occurs inside the B worktree step after `git worktree add --detach`
  and `cd /tmp/btree`, that all three binaries are copied to
  `$GITHUB_WORKSPACE/bin/`, and that the selector invocation consumes
  `bin/impact-closure`.


## Amendment A30 (2026-12-20)

**Scope**: finite amendment of A2 (i) for the Lean sorry-gate fail-closed rotation. This decision is binding and append-only; the prior text is unchanged.

**Basis**: `src/core/judge/lean_replay.nim` is a trusted-closure member. Its `sorryGateValid(sectionPresent, axioms)` helper currently returns true when the `#print axioms` dependency section is absent, so a successful Lean compile whose observation is missing is accepted by `runLeanReplay`. Closing that section-absent fail-open requires a ROTATION delta whose non-closure companions are the aligned contract document and its native unit contract. The closure member itself, `config/trusted_checker_closure.json`, `docs/adr/**` (`RotationAdrGlob`), and `tests/cli/test_merge_cli.nim` (A2 companion) are already admitted.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following two paths:

   - `docs/spec/lean_sorry_gate.md` (the contract records the fail-closed rule that an absent observation rejects).
   - `tests/unit/lean_replay_sorry_gate_test.nim` (the native unit contract asserts section-absent rejection and malformed-section rejection).

2. **Scope bound**: this authorizes two exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A30 suite in `tests/cli/test_merge_cli.nim` exercises the Lean sorry-gate delta and rejects same-directory, exact-prefix, and sibling companions with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A30 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A29 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-20. Basis: the owner's session-level authorization on 2026-12-20 to resolve all remaining open Axiom issues autonomously, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.


## Amendment A31 (2026-12-20)

**Scope**: finite amendment of A2 (i) for the nimtry v3 Identity Ledger + Measurement Ledger rotation. This decision is binding and append-only; the prior text is unchanged.

**Basis**: `src/gate/nimtry/nimtry_cli.nim` is a trusted-closure member. The v3 ledger protocol separates violation identity from measurement and regenerates `data/nimtry_baseline.json` with a strict schema predicate. The changed closure member itself, `config/trusted_checker_closure.json`, `docs/adr/**` (`RotationAdrGlob`), `tests/cli/test_merge_cli.nim` (A2 companion), `Makefile`, `data/nimtry_baseline.json`, and `src/generated/type_registry_metadata.json` (A6) are already admitted. The PR #1395 merge_group admission-gate run `50592852605` recorded `ROT_ALLOWLIST` on exactly three remaining paths: `docs/spec/nimtry_identity_ledger.md`, `docs/spec/nimtry_policy.md`, and `tests/unit/test_nimtry_identity_ledger.nim`.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following three paths:

   - `docs/spec/nimtry_identity_ledger.md` (the new ledger contract defines identity, measurement, invariants, schema, zero state, and rename policy).
   - `docs/spec/nimtry_policy.md` (the policy note points the baseline workflow at the v3 contract).
   - `tests/unit/test_nimtry_identity_ledger.nim` (the native unit contract covers identity stability, aggregation, regression, improvement, zero proof, and tamper rejection).

2. **Scope bound**: this authorizes three exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A31 suite in `tests/cli/test_merge_cli.nim` exercises the measured twelve-path delta and rejects same-directory, exact-prefix, and sibling companions with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A31 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A30 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-20. Basis: the owner's session-level authorization on 2026-12-20 granting full authority for permission-requiring parts of this task, plus the measured PR #1395 merge_group `ROT_ALLOWLIST` verdict (run `50592852605`, three paths blocked). This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A32 (2026-12-20)

**Scope**: finite amendment of A2 (i) for the claim-form intake specific-reason-code rotation. This decision is binding and append-only; the prior text is unchanged.

**Basis**: `src/cli/proposition_intake.nim` is a trusted-closure member. Claim-form propositions currently seed the single generic `INCAPABLE{UNSUPPORTED_LOGIC}` reason. Replacing it with machine-readable specific reason codes requires a ROTATION delta whose non-closure companions are the aligned proposition contract document and its native intake test. The closure member itself, `src/cli/axiom_engine.nim` (already a closure member), `config/trusted_checker_closure.json`, `docs/adr/**` (`RotationAdrGlob`), `src/generated/type_registry_metadata.json` (A6), and `tests/cli/test_merge_cli.nim` (A2 companion) are already admitted.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following two paths:

   - `docs/spec/byo_agent_proposition_contract.md` (the contract records the closed claim-form reason taxonomy and the supported/unsupported logic classes).
   - `tests/cli/test_proposition_intake.nim` (the native intake contract asserts the specific reason code for each claim-form class).

2. **Scope bound**: this authorizes two exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A32 suite in `tests/cli/test_merge_cli.nim` exercises the claim-form intake delta and rejects same-directory, exact-prefix, and sibling companions with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A32 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A31 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-20. Basis: the owner's session-level authorization on 2026-12-20 to resolve all remaining open Axiom issues autonomously, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A33 (2026-12-22)

**Scope**: finite amendment of A2 (i) for the `#984` v1.9 IEEE-754 `f64::is_finite` capability slice. This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice admits exactly one intrinsic `Call` shape (the measured `core::f64::<impl f64>::is_finite`) on the Rust certified lane end to end: producer, canonical rvalue, wire tag `0x28`, both INV-4 derivation legs, the closed-template obligation renderer, and the spec grammar. The rotation subject edits four trusted-closure members -- `src/verification/llbc_to_canonical.nim` (producer), `src/core/trusted/rust_canonical.nim` (canonical domain SSOT), `src/verification/rust_ast_wire.nim` (wire codec), and `src/verification/obligation/canonical_verification.nim` (renderer) -- and the remaining rust-lane closure members `src/verification/rust_extraction_agreement.nim` and `src/cli/rust_lane_cli.nim`. Already admitted: every one of those closure keys, `config/trusted_writer_set.json` and `config/trusted_checker_closure.json`, `docs/adr/**` (`RotationAdrGlob`), `src/generated/type_registry_metadata.json` (A6), `docs/spec/rust_certified_subset.md` (A5), `proofs/IR/RustReferenceExtractor.lean` (A5-era proofs companion), `tests/unit/test_llbc_to_canonical.nim` (A5), and `Makefile` (A5).

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following seven paths:

   - `tests/fixtures/rust/axiom_f64_probe/Cargo.lock`, `.../Cargo.toml`, `.../README.md`, `.../axiom.specs.json`, `.../axiom_f64_probe.llbc`, `.../src/lib.rs` (the new measured Charon 0.1.281 fixture, six files, that drives the slice end to end).
   - `tests/unit/test_rust_f64_is_finite.nim` (the native contract suite: canonical, wire round-trip, both INV-4 legs, the closed-template renderer, real z3 SMT semantics with a negative control, and a real Lean kernel acceptance with a negative control).

2. **Scope bound**: this authorizes seven exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change. No float arithmetic, rounding, float-literal, `is_nan`, or `is_infinite` authority is granted by this registration; those stay fail-closed.

3. **Verification**: the A33 suite in `tests/cli/test_merge_cli.nim` exercises the measured v1.9 delta and rejects same-directory, exact-prefix, and sibling companions with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A33 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A32 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-22. Basis: the owner's session-level authorization on 2026-12-22 to resolve the remaining open Axiom issues by actual fix, verification, and merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.


## Amendment A34 (2026-12-23)

**Scope**: finite amendment of A2 (i) for two follow-up slices: the #1174 portable evidence-capsule manifest emission builder (`src/verification/cert_export.nim`) and the #1175 capability disclosure separation (`src/cli/capability_cli.nim`). This decision is binding and append-only; the prior text is unchanged.

**Basis**: both slices edit trusted-closure members (`cert_export.nim`, `capability_cli.nim`) and their existing native test suites. Everything else those slices touch is already allowed: the closure pin and closure document, `docs/adr/**` (`RotationAdrGlob`), the A6 generated type registry, `docs/spec/cert_lifecycle_contracts.md`, `docs/spec/byo_agent_proposition_contract.md`, `tests/unit/test_cert_writer_v3.nim`, and `src/cli/merge_cli.nim` (closure member). The two paths below are the exact remaining test-suite companions: the capsule export suite and the capability disclosure suite.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following two paths:

   - `tests/unit/test_cert_export.nim` (capsule export suite; the slice unexports one internal-only helper and mirrors its single test caller locally).
   - `tests/unit/test_lane_dispatch_equipped.nim` (capability disclosure suite; the slice asserts the separated family, adapter, and subject-instance fields).

2. **Scope bound**: this authorizes two exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A34 suite in `tests/cli/test_merge_cli.nim` exercises the measured capsule + capability delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A34 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A33 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-23. Basis: the owner's session-level authorization on 2026-12-22 to resolve the remaining open Axiom issues by actual fix, verification, and merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A35 (2026-12-23)

**Scope**: finite amendment of A2 (i) for the precompile interpreted/disabled AOT exclusion rotation. This decision is binding and append-only; the prior text is unchanged.

**Basis**: `src/cli/precompile_gates.nim` is a trusted-closure member. The manifest carries `execution_mode: "interpreted"` on 18 gates and the generated `GateEnablement` projection disables 3 gates (`golden-master-gate`, `static-analyzer`, `unstaged-guard`); the tool still passed all 55 gates to closure-manifest generation, fingerprinting, and AOT compilation. Filtering to enabled AOT gates requires a ROTATION delta whose only non-closure companion is the precompile feature test that pins the predicate and the topology projection. The closure member itself, `config/trusted_checker_closure.json`, `docs/adr/**` (`RotationAdrGlob`), `src/generated/type_registry_metadata.json` (A6), and `tests/cli/test_merge_cli.nim` (A2 companion) are already admitted.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following path:

   - `tests/gateway/precompile_gates_feature_test.nim` (asserts the enabled-AOT predicate, the interpreted/disabled exclusions, and the 55 -> 34 target count contract).

2. **Scope bound**: this authorizes one exact string in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A35 suite in `tests/cli/test_merge_cli.nim` exercises the measured precompile delta and rejects same-directory, exact-prefix, and sibling companions with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A35 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A34 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-23. Basis: the owner's session-level authorization on 2026-12-22 to resolve the remaining open Axiom issues by actual fix, verification, and merge, including the approval of required permission points, plus the measured PR #1480 merge_group `ROT_ALLOWLIST` verdict (run `51136464185`, one path blocked). This approval covers this finite registration only and is not manual-merge authorization.


## Amendment A36 (2026-12-23)

**Scope**: finite amendment of A2 (i) for the ticket wait-truncation lane slice (#1163 finding F-9b4fa2ba; #1172/#1174). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits trusted-closure members `src/cli/axiom_engine.nim` (constructed-IR ticket-wait lane, adapter, replay template registration) and `src/cli/external_subject_registry.nim` (ticket-wait capability tag and replay import derivation). Already allowed: those closure members, the closure pin and closure document, `docs/adr/**` (`RotationAdrGlob`), the A6 generated type registry, `tests/unit/test_lane_dispatch_equipped.nim`, `tests/unit/test_cert_writer_v3.nim`, `tests/unit/test_counterexample_validator.nim`, and `tests/cli/test_merge_cli.nim` (A2 companions). The paths below are the exact remaining companions.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following paths:

   - `config/spec/nim_libp2p_ticket_wait_truncation.json`
   - `docs/spec/nim_libp2p_ticket_wait_truncation_contract.md`
   - `tests/unit/test_external_subject_registry.nim`

2. **Scope bound**: this authorizes these exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A36 suite in `tests/cli/test_merge_cli.nim` exercises the measured ticket-lane delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A36 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A35 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-23. Basis: the owner's session-level authorization on 2026-12-22 to resolve the remaining open Axiom issues by actual fix, verification, and merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.


## Amendment A37 (2026-12-23)

**Scope**: finite amendment of A2 (i) for the nimtry repayment closure Merkle anchor. This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits trusted-closure member `src/core/trusted/axiom_pragmas.nim` (four text includes become in-place module imports/reexports) and regenerates the guarded Merkle root `data/expected_merkle_root.txt`. Already allowed: that closure member, the closure pin and closure document, `docs/adr/**` (`RotationAdrGlob`), the A6 generated type registry, and `tests/cli/test_merge_cli.nim` (A2 companions). The path below is the exact remaining companion.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following path:

   - `data/expected_merkle_root.txt`

2. **Scope bound**: this authorizes one exact string in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A37 suite in `tests/cli/test_merge_cli.nim` exercises the measured Merkle anchor delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A37 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A36 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-23. Basis: the owner's session-level explicit approval on 2026-12-23 to approve all remaining 37 nimtry anchors and the required policy and approval steps to reach zero active violations. This approval covers this finite registration only and is not manual-merge authorization.


## Amendment A38 (2026-12-23)

**Scope**: finite amendment of A2 (i) for the Rust lane kernel-accepted verifiedClaim binding slice (#1174). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits trusted-closure members `src/verification/rust_extraction_agreement.nim` (pure helper), `src/verification/rust_obligation_render.nim` (kernel-accepted claim derivation), and `src/verification/rust_rust_pipeline.nim` (verifiedClaim handoff). Already allowed: those closure members, the closure pin and closure document, `docs/adr/**` (`RotationAdrGlob`), the A6 generated type registry, `docs/spec/cert_lifecycle_contracts.md`, `tests/cli/test_merge_cli.nim`, and `tests/gateway/rust_subject_three_cases_test.nim` (A-allowlist/A2 companions). The paths below are the exact remaining test-suite companions.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following paths:

   - `tests/gateway/rust_subject_u64_boundary_test.nim`
   - `tests/unit/test_rust_obligation_render.nim`

2. **Scope bound**: this authorizes these exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A38 suite in `tests/cli/test_merge_cli.nim` exercises the measured Rust claim-binding delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A38 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A37 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-23. Basis: the owner's session-level authorization on 2026-12-23 to continue completing the remaining VS-1 slices through merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.


## Amendment A39 (2026-12-24)

**Scope**: finite amendment of A2 (i) for the constructed-carrier target projection slice (#1491). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits trusted-closure member `src/cli/axiom_engine.nim` (project a routed constructed-IR carrier into the prepared frontier and topology state; ticket-wait lane target projection). Already allowed: that closure member, the closure pin and closure document, `docs/adr/**` (`RotationAdrGlob`), the A6 generated type registry, `docs/spec/nim_libp2p_ticket_wait_truncation_contract.md`, `tests/unit/test_counterexample_validator.nim`, and `tests/cli/test_merge_cli.nim` (A-allowlist/A2 companions). The path below is the exact remaining companion.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following path:

   - `docs/guides/vs1_operator_command_sequence.md`

2. **Scope bound**: this authorizes one exact string in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A39 suite in `tests/cli/test_merge_cli.nim` exercises the measured ticket-wait carrier-target projection delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A39 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A38 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-24. Basis: the owner's session-level authorization on 2026-12-22 and 2026-12-23 to continue completing the remaining open Axiom issues and VS-1 slices by actual fix, verification, and merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.


## Amendment A40 (2026-12-25)

**Scope**: finite amendment of A2 (i) for the Lean proof-hash skip removal slice (PR #1564). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits trusted-closure member `src/verification/lean_build_sandbox.nim` (`verifyWithSandbox` no longer consults `.axiom/cache/lean_verify_hash.txt`; every call runs a fresh sandboxed `lake build`) and regenerates the A6 type registry. Already allowed: that closure member, the closure pin and closure document, `docs/adr/**` (`RotationAdrGlob`), `src/generated/type_registry_metadata.json` (A6), `Makefile` (A5), and `tests/cli/test_merge_cli.nim` (A2 companion). The four paths below are the exact remaining companions measured by the PR #1564 merge_group `ROT_ALLOWLIST` verdict (run `51625980589`, candidate `dd070b0e7a`).

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following four paths:

   - `docs/evidence/lean_verify_hash_skip_removal_2026-12-25.md` (the slice evidence record)
   - `docs/evidence/s2_protocol.md` (superseded erratum for the removed hash-hit path)
   - `tests/ci/test_lean_verify_no_hash_skip.nim` (new regression contract test)
   - `tests/verification/test_lean_sandbox.nim` (sandbox contract test fixed to call `createSandboxWithUuid`)

2. **Scope bound**: this authorizes four exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A40 suite in `tests/cli/test_merge_cli.nim` exercises the measured Lean hash-skip removal delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A40 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A39 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-25. Basis: the owner's session-level authorization on 2026-12-22 and 2026-12-23 to continue completing the remaining open Axiom issues and VS-1 slices by actual fix, verification, and merge, including the approval of required permission points, plus the measured PR #1564 merge_group `ROT_ALLOWLIST` verdict (run `51625980589`, four paths blocked). This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A41 (2026-12-26)

**Scope**: finite amendment of A2 (i) for the external-subject CI contract Phase A (PR #1590: P1 execution-bound subject binding, P2 canonical CI result, P5 public JSON schema). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits trusted-closure members `src/cli/action_plan_cli.nim`, `src/cli/axiom_engine.nim`, `src/cli/cli_surface_generated.nim`, `src/cli/cli_types.nim`, `src/cli/proposition_intake.nim`, `src/cli/report_cli.nim`, `src/core/utils/constants.nim`, `src/verification/accounting/execution_context.nim`, and `src/verification/report_engine.nim`, regenerates the A6 type registry and the CLI surface, and re-anchors the closure pin. Already allowed: those closure members, `config/trusted_checker_closure.json`, `docs/adr/**` (`RotationAdrGlob`), `src/generated/type_registry_metadata.json` (A6), `Makefile` (A5), and `tests/cli/test_merge_cli.nim` (A2 companion). The nine paths below are the exact remaining companions measured by the PR #1590 merge_group `ROT_ALLOWLIST` verdict (run `51829996040`, candidate `fee707d855`, base `cd46ae1eda`).

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following nine paths:

   - `docs/spec/ci_result_contract.md`: the P2/P5 normative contract document for `axiom.ci-result.v1`
   - `docs/spec/schemas/axiom.ci-result.v1.schema.json`: the P5 public JSON Schema for the CI result document
   - `tests/cli/test_ci_contract.nim`: contract tests for the P1 and P2 behaviour
   - `tests/cli/test_ci_result_contract.nim`: contract tests for the P5 schema and its fixtures
   - `tests/specs/ci_result_pass.json`: a P2/P5 fixture that shows a passing CI result
   - `tests/specs/ci_result_fail.json`: a P2/P5 fixture that shows a failing CI result
   - `tests/specs/ci_result_blocked.json`: a P2/P5 fixture that shows a blocked CI result
   - `tests/specs/ci_result_inconclusive.json`: a P2/P5 fixture that shows an inconclusive CI result
   - `tools/cli_surface_generator.nim`: the CLI surface generator updated for the new report and prove flags

2. **Scope bound**: this authorizes nine exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A41 suite in `tests/cli/test_merge_cli.nim` exercises the measured Phase A delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A41 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A40 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-26. Basis: the owner's explicit point-in-time approval of the A41 amendment (and the follow-up Phase B registration) in this session, plus the measured PR #1590 merge_group `ROT_ALLOWLIST` verdict (run `51829996040`, nine paths blocked). This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A42 (2026-12-26)

**Scope**: finite amendment of A2 (i) for the external-subject CI contract Phase B (PR #1591: P3 runtime contract and preflight). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits trusted-closure member `src/cli/version_cli.nim` (the `ax version --preflight` surface), regenerates the A6 type registry, and re-anchors the closure pin. Already allowed: that closure member, `config/trusted_checker_closure.json`, `docs/adr/**` (`RotationAdrGlob`), `src/generated/type_registry_metadata.json` (A6), `Makefile` (A5), `tests/cli/test_merge_cli.nim` (A2 companion), `tools/release/bundle_tool.nim` and `tests/unit/test_bundle_tool_scope_lock.nim` (A-allowlist), and the A41 companions. The four paths below are the exact remaining companions measured by the Phase B candidate delta against the Phase A head.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following four paths:

   - `config/runtime/axiom.runtime-contract.json`: the P3 runtime contract manifest for the official release bundle
   - `docs/spec/runtime_contract.md`: the P3 normative contract document for the runtime contract and preflight
   - `tests/cli/test_runtime_contract.nim`: contract tests for the P3 manifest, preflight, and bundle binding
   - `tests/integration/test_ci_contract_e2e.nim`: the Phase C end-to-end contract test over an external subject fixture

2. **Scope bound**: this authorizes four exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A42 suite in `tests/cli/test_merge_cli.nim` exercises the measured Phase B delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A42 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A41 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-26. Basis: the owner's explicit point-in-time approval of the A41 amendment and the follow-up Phase B registration in this session. This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A43 (2026-12-28)

**Scope**: finite amendment of A2 (i) for the P4 A1 evidence-capsule closure (PR #1664: separate capsule-export, D1-D9, v0.8.0). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits trusted-closure members `src/cli/action_plan_cli.nim`, `src/cli/axiom_engine.nim`, `src/cli/cert_cli.nim`, `src/cli/cli_surface_generated.nim`, `src/cli/cli_types.nim`, `src/cli/proposition_intake.nim`, `src/verification/batch_uap/ir_pipeline_runner.nim` and `src/verification/counterexample_replay.nim`, regenerates the A6 type registry, and re-anchors the closure pin. Already allowed: those closure members, `config/trusted_checker_closure.json`, `docs/adr/**` (`RotationAdrGlob`), `src/generated/type_registry_metadata.json` (A6), `Makefile` (A5), `axiom.nimble`, `lakefile.toml`, `docs/spec/productization_contract.md`, `docs/spec/cert_lifecycle_contracts.md`, `docs/spec/byo_agent_proposition_contract.md`, `docs/spec/ci_result_contract.md`, `docs/guides/vs1_operator_command_sequence.md`, `tests/cli/test_ax_help.nim`, `tests/cli/test_cert_cli.nim`, `tests/cli/test_proposition_intake.nim` and `tests/cli/test_merge_cli.nim` (A-allowlist/A2 companions). The five paths below are the exact remaining companions measured by the PR #1664 merge_group `ROT_ALLOWLIST` verdict.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following five paths:

   - `docs/spec/evidence_capsule_contract.md`: the evidence-capsule normative contract amended for D1-D9
   - `docs/spec/schemas/axiom.cert-capsule-verify.v1.schema.json`: the closed D7 capsule-verify result schema
   - `tests/cli/test_cert_capsule_verify_contract.nim`: D7 schema and fixture contract test
   - `tests/specs/cert_capsule_verify_fail.json`: D7 verify-result fail fixture
   - `tests/specs/cert_capsule_verify_pass.json`: D7 verify-result pass fixture

2. **Scope bound**: this authorizes five exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A43 suite in `tests/cli/test_merge_cli.nim` exercises the measured A1 delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A43 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A42 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-28. Basis: the owner's explicit authorization of the P4 A1 Core closure completion through merge in this session, plus the measured PR #1664 merge_group `ROT_ALLOWLIST` verdict (five paths blocked). This approval covers this finite registration only and is not manual-merge authorization.


## Amendment A44 (2026-12-28)

**Scope**: finite amendment of A2 (i) for the Rust certified-subset heap-handle slice (#986 v1.83: `&str`/`String`, `Vec`, `BTreeMap` and `IndexMap` shared-handle `len` / `is_empty`). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits trusted-closure members `src/core/trusted/rust_canonical.nim` (canonical heap rvalues and the shared-handle SSOT), `src/verification/llbc_to_canonical.nim` (producer heap receiver and Call admission), `src/verification/rust_ast_wire.nim` (wire tags `0x51` / `0x52`), `src/verification/rust_extraction_agreement.nim` (Nim leg), and `src/verification/obligation/canonical_verification.nim` (Lean lowering), regenerates the A6 type registry, and re-anchors the closure pin. Already allowed: those closure keys, `config/trusted_checker_closure.json`, `docs/adr/**` (`RotationAdrGlob`), `src/generated/type_registry_metadata.json` (A6), `Makefile` (A5), `docs/spec/rust_certified_subset.md` and `src/cli/rust_lane_cli.nim` (A5), `proofs/IR/RustReferenceExtractor.lean` (A5-era proofs companion), `tests/cli/test_merge_cli.nim` (A2 companion), and `tests/unit/test_rust_obligation_render.nim` (A38). The seven paths below are the exact remaining companions: the new measured charon 0.1.281 fixture that drives the slice end to end (six files) and the new native contract suite.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following seven paths:

   - `tests/fixtures/rust/axiom_heap_probe/Cargo.lock`
   - `tests/fixtures/rust/axiom_heap_probe/Cargo.toml`
   - `tests/fixtures/rust/axiom_heap_probe/README.md`
   - `tests/fixtures/rust/axiom_heap_probe/axiom.specs.json`
   - `tests/fixtures/rust/axiom_heap_probe/axiom_heap_probe.llbc`
   - `tests/fixtures/rust/axiom_heap_probe/src/lib.rs`
   - `tests/unit/test_rust_string_vec_map.nim`

2. **Scope bound**: this authorizes seven exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A44 suite in `tests/cli/test_merge_cli.nim` exercises the measured heap-handle delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A44 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A43 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-28. Basis: the owner's session-level authorization to resolve the remaining open Axiom issues by actual fix, verification, and merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A45 (2026-12-28)

**Scope**: finite amendment of A2 (i) for the P4 capsule policy payload in the release bundle (v0.8.1 patch: the official bundle carries `config/policy/merge_admission.json` unmodified so `ax cert capsule-export` D5 `policyScope` works offline from the immutable release assets). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits trusted-closure member `src/cli/merge_cli.nim` (this registration), re-anchors `config/trusted_checker_closure.json`, and otherwise touches only already-allowed paths: `tools/release/bundle_tool.nim` and `tests/unit/test_bundle_tool_scope_lock.nim` (A13), `docs/spec/productization_contract.md` (A7), `docs/spec/cert_lifecycle_contracts.md` (A43), `axiom.nimble` and `lakefile.toml` (A13), `config/runtime/axiom.runtime-contract.json` (A42), `Makefile` (A5), and `docs/adr/**` (RotationAdrGlob). The four paths below are the exact remaining companions: the closed `axiom.cert-capsule-export.v1` schema, its contract test, and the two export envelope fixtures.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following four paths:

   - `docs/spec/schemas/axiom.cert-capsule-export.v1.schema.json`: the closed export-result schema (contract section 3.4 inline shape made machine-readable; no semantic change)
   - `tests/cli/test_cert_capsule_export_contract.nim`: export-result schema and fixture contract test
   - `tests/specs/cert_capsule_export_pass.json`: export PASS envelope fixture
   - `tests/specs/cert_capsule_export_fail.json`: export FAIL envelope fixture

2. **Scope bound**: this authorizes four exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: `tools/ci/pre_pr_preflight.nim` (closure-anchor) and the re-anchored `config/trusted_checker_closure.json` bind the resulting tree; `tests/cli/test_cert_capsule_export_contract.nim` exercises the closed envelope (PASS/FAIL detail coupling, no claim-status fields) and `tests/unit/test_bundle_tool_scope_lock.nim` binds the bundle policy input contract.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A45 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A44 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-28. Basis: the owner's explicit authorization of the P4 capsule/bundle plan continuation through implementation, verification, PR, merge, release, and acceptance in this session. This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A46 (2026-12-28)

**Scope**: finite amendment of A2 (i) for the bounded loop / structural recursion control-flow slice (issue #985, v1.91). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits the trusted-closure members `src/core/trusted/rust_canonical.nim`, `src/verification/rust_ast_wire.nim`, `src/verification/rust_extraction_agreement.nim`, `src/verification/llbc_to_canonical.nim`, `src/verification/rust_obligation_render.nim`, `src/verification/rust_rust_pipeline.nim`, `src/cli/rust_lane_cli.nim` and `src/cli/merge_cli.nim` (this registration), re-anchors the closure pin `config/trusted_checker_closure.json`, and updates the spec document `docs/spec/rust_certified_subset.md`, the Lean reference extractor `proofs/IR/RustReferenceExtractor.lean`, the Makefile unit-test line, `docs/adr/**` (RotationAdrGlob) and the existing stage tests `tests/unit/test_llbc_to_canonical.nim`, `tests/unit/test_rust_obligation_render.nim`, `tests/unit/test_rust_string_vec_map.nim`. The paths below are the exact remaining companions: the new measured charon 0.1.281 loop/recursion fixture (six files), the new native contract suite, and the serde_json C2 recursion-limit experiment record.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following paths:

   - `tests/fixtures/rust/axiom_loop_probe/Cargo.lock`
   - `tests/fixtures/rust/axiom_loop_probe/Cargo.toml`
   - `tests/fixtures/rust/axiom_loop_probe/README.md`
   - `tests/fixtures/rust/axiom_loop_probe/axiom.specs.json`
   - `tests/fixtures/rust/axiom_loop_probe/axiom_loop_probe.llbc`
   - `tests/fixtures/rust/axiom_loop_probe/src/lib.rs`
   - `tests/unit/test_rust_loop_recursion.nim`
   - `experiments/serde-json-c2-recursion-limit-2026-12-28/axiom.specs.json`
   - `experiments/serde-json-c2-recursion-limit-2026-12-28/inputs/verification_scope.c2.lock`
   - `experiments/serde-json-c2-recursion-limit-2026-12-28/run.sh`
   - `experiments/serde-json-c2-recursion-limit-2026-12-28/runs/c2_deserializer_new/exit_code.txt`
   - `experiments/serde-json-c2-recursion-limit-2026-12-28/runs/c2_deserializer_new/stderr.txt`
   - `experiments/serde-json-c2-recursion-limit-2026-12-28/runs/c2_deserializer_new/stdout.txt`
   - `experiments/serde-json-c2-recursion-limit-2026-12-28/runs/c2_deserializer_new/ax_prove_trajectory.jsonl`
   - `experiments/serde-json-c2-recursion-limit-2026-12-28/runs/c2_deserializer_new/vault_files.txt`
   - `experiments/serde-json-c2-recursion-limit-2026-12-28/ACCEPTANCE.md`

2. **Scope bound**: this authorizes the listed exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A46 suite in `tests/cli/test_merge_cli.nim` exercises the measured loop/recursion delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing. `tests/unit/test_rust_loop_recursion.nim` pins the producer admission, wire round-trip, INV-4 differential agreement, rendered family membership, real Lean kernel acceptance, and the named negative controls.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A46 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A45 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-28. Basis: the owner's session-level authorization to resolve the remaining open Axiom issues by actual fix, verification, and merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A47 (2026-12-28)

**Scope**: finite amendment of A2 (i) for the signature-stage declared-spec decode attempt slice (issue #977, v1.93). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits the trusted-closure members `src/verification/llbc_to_canonical.nim` (`sigAdmitted` / `sigParams` / `sigRetType` on the producer result) and `src/cli/rust_lane_cli.nim` (`signatureStageDecode` / `signatureStageReason` and the declared-target unknown branch), and `src/cli/merge_cli.nim` (this registration); it re-anchors the closure pin `config/trusted_checker_closure.json`, regenerates the A6 type registry, and updates `docs/spec/rust_certified_subset.md`, `docs/adr/**` (RotationAdrGlob), `tests/cli/test_merge_cli.nim` (A2 companion) and `tests/unit/test_llbc_to_canonical.nim` (A5). The paths below are the exact remaining companions: the synthetic parse_line_col fixture pair and the serde_json parse_line_col signature-stage spec-decode experiment record.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following paths:

   - `tests/fixtures/rust/synth_parse_line_col.README.md`
   - `tests/fixtures/rust/synth_parse_line_col.synthetic.json`
   - `experiments/serde-json-parse-line-col-2026-12-28/ACCEPTANCE.md`
   - `experiments/serde-json-parse-line-col-2026-12-28/inputs/verification_scope.plc.lock`
   - `experiments/serde-json-parse-line-col-2026-12-28/runs/parse_line_col/ax_prove_trajectory.jsonl`
   - `experiments/serde-json-parse-line-col-2026-12-28/runs/parse_line_col/exit_code.txt`
   - `experiments/serde-json-parse-line-col-2026-12-28/runs/parse_line_col/stderr.txt`
   - `experiments/serde-json-parse-line-col-2026-12-28/runs/parse_line_col/stdout.txt`
   - `experiments/serde-json-parse-line-col-2026-12-28/runs/parse_line_col/vault_files.txt`

2. **Scope bound**: this authorizes the listed exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A47 suite in `tests/cli/test_merge_cli.nim` exercises the measured signature-stage spec-decode delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing. `tests/unit/test_llbc_to_canonical.nim` pins the admitted signature fields, the named body and decoder refusals, the decoder acceptance controls, and the composed reason; `experiments/serde-json-parse-line-col-2026-12-28/` records the measured serde_json target outcome.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A47 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A46 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-28. Basis: the owner's session-level authorization to resolve the remaining open Axiom issues by actual fix, verification, and merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A48 (2026-12-29)

**Scope**: finite amendment of A2 (i) for the trait impl / monomorphization / interprocedural call slice (issue #983, v1.95). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits the trusted-closure members `src/core/trusted/rust_canonical.nim` (`rrvCall` rvalue and call validation), `src/verification/rust_ast_wire.nim` (wire tag `0x53`), `src/verification/rust_extraction_agreement.nim` (Nim leg `rrvCall` -> `irCall`), `src/verification/llbc_to_canonical.nim` (the `Instantiated` name-path element and interprocedural `Call` admission), `src/verification/rust_obligation_render.nim` (the sixth compositional template family), `src/verification/rust_rust_pipeline.nim` (callee contract plumbing), `src/core/trusted/axiom_pragmas_procs.nim` (the run-level `rustMonomorphize` scope member), `src/verification/charon_runner.nim` (opt-in `--monomorphize`), `src/cli/rust_lane_cli.nim` (callee contract resolution) and `src/cli/merge_cli.nim` (this registration); it re-anchors the closure pin `config/trusted_checker_closure.json`, regenerates the A6 type registry, and updates `docs/spec/rust_certified_subset.md`, `docs/adr/**` (RotationAdrGlob), `tests/cli/test_merge_cli.nim` (A2 companion), `tests/unit/test_rust_obligation_render.nim` and `tests/unit/test_rust_string_vec_map.nim` (A38), `Makefile` (A5), and `proofs/IR/RustReferenceExtractor.lean` (A5-era proofs companion). The paths below are the exact remaining companions: the measured generic probe fixture (seven files) and the native contract suite.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following paths:

   - `tests/fixtures/rust/axiom_generic_probe/Cargo.lock`
   - `tests/fixtures/rust/axiom_generic_probe/Cargo.toml`
   - `tests/fixtures/rust/axiom_generic_probe/README.md`
   - `tests/fixtures/rust/axiom_generic_probe/axiom.specs.json`
   - `tests/fixtures/rust/axiom_generic_probe/axiom_generic_probe.llbc`
   - `tests/fixtures/rust/axiom_generic_probe/axiom_generic_probe_mono.llbc`
   - `tests/fixtures/rust/axiom_generic_probe/src/lib.rs`
   - `tests/unit/test_rust_generics_calls.nim`

2. **Scope bound**: this authorizes the listed exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A48 suite in `tests/cli/test_merge_cli.nim` exercises the measured trait/generic/call delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing. `tests/unit/test_rust_generics_calls.nim` pins the trait impl method admission, the monomorphized generic admission and its named rejection reasons, the `rrvCall` wire round trip, the INV-4 differential agreement, the compositional Lean kernel acceptance and the wrong-contract refusals, and the named negative controls.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A48 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A47 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-29. Basis: the owner's session-level authorization to resolve the remaining open Axiom issues by actual fix, verification, and merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A49 (2026-12-31)

**Scope**: finite amendment of A2 (i) for the scalar const operand slice (issue #1736, v2.18). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits the trusted-closure members `src/verification/llbc_to_canonical.nim` (scalar const operand resolution) and `src/cli/merge_cli.nim` (this registration); it re-anchors the closure pin `config/trusted_checker_closure.json`, regenerates the A6 type registry, and updates `docs/spec/rust_certified_subset.md`, `docs/adr/**` (RotationAdrGlob), `tests/cli/test_merge_cli.nim` (A2 companion) and `tests/unit/test_llbc_to_canonical.nim` (A5). The paths below are the exact remaining companions: the measured `axiom_const_probe` fixture (five files).

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following paths:

   - `tests/fixtures/rust/axiom_const_probe/Cargo.lock`
   - `tests/fixtures/rust/axiom_const_probe/Cargo.toml`
   - `tests/fixtures/rust/axiom_const_probe/README.md`
   - `tests/fixtures/rust/axiom_const_probe/axiom_const_probe.llbc`
   - `tests/fixtures/rust/axiom_const_probe/src/lib.rs`

2. **Scope bound**: this authorizes the listed exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A49 suite in `tests/cli/test_merge_cli.nim` exercises the measured rust-decimal delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing. `tests/unit/test_llbc_to_canonical.nim` pins the scalar const operand admission, the named negative controls and the fail-closed reasons.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A49 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A48 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-31. Basis: the owner's session-level authorization to resolve the remaining open Axiom issues by actual fix, verification, and merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.
## Amendment A50 (2026-12-31)

**Scope**: finite amendment of A2 (i) for the submission-bound spec selection fix (issue #1752). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the fix edits the trusted-closure members `src/cli/axiom_engine.nim` (prepare-phase adoption authorization and proposition rollup), `src/cli/cert_cli.nim` (capsule subject shape and frozen-selection authorization), `src/cli/external_subject_registry.nim` (canonical adoption spec digest), `src/cli/proposition_intake.nim` (frozen installed overlay identities and submitted-spec helpers) and `src/cli/merge_cli.nim` (this registration); it re-anchors the closure pin `config/trusted_checker_closure.json`, regenerates the A6 type registry, and updates `docs/spec/byo_agent_proposition_contract.md`, `docs/spec/ci_result_contract.md`, `docs/spec/schemas/axiom.ci-result.v1.schema.json`, `docs/adr/**` (RotationAdrGlob), `tests/cli/test_cert_cli.nim`, `tests/cli/test_ci_contract.nim`, `tests/cli/test_proposition_intake.nim`, `tests/cli/test_merge_cli.nim` (A2 companion) and `tests/unit/test_external_subject_registry.nim`. The path below is the exact remaining companion measured by the PR #1763 merge_group ROT_ALLOWLIST verdict: the sidecar routing contract whose substitution clause is amended to require submitted-spec authority.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following path:

   - `docs/spec/nim_stew_base36_sidecar_contract.md`

2. **Scope bound**: this authorizes the listed exact string in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A50 suite in `tests/cli/test_merge_cli.nim` exercises the measured #1752 delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing. `tests/unit/test_external_subject_registry.nim`, `tests/cli/test_proposition_intake.nim`, `tests/cli/test_cert_cli.nim` and `tests/cli/test_ci_contract.nim` pin submitted-spec adoption authority, named fail-closed reasons, frozen overlay digests, capsule shape normalization and the end-to-end refusal.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A50 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A49 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-31. Basis: the owner's session-level authorization to resolve the remaining open Axiom issues by actual fix, verification, and merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A51 (2026-12-31)

**Scope**: finite amendment of A2 (i) for the differential control carrier observation fix (issue #1760). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the fix edits the trusted-closure members `src/cli/axiom_engine.nim` (control role stamping and differential observation composition), `src/infrastructure/external_ir_materializer.nim` (`carrierRole`/`controlOf`), `src/verification/accounting/run_accounting.nim` (`DifferentialObservation` vocabulary), `src/verification/batch_uap/ir_pipeline_runner.nim` (control carrier stamping), `src/verification/batch_uap/loop_depth_scheduler.nim`, `src/verification/batch_uap/loop_driver.nim` (examined-keyed claim map, control observation terminal), `src/verification/batch_uap/private/types.nim`, `src/verification/batch_uap/stages.nim` (`psndControlTerminal`), `src/verification/obligation/verification_decision_authority.nim` (`SPEC_INJECTION` fail-closed), `src/verification/report_engine.nim` and `src/cli/merge_cli.nim` (this registration); it re-anchors the closure pin `config/trusted_checker_closure.json`, regenerates the A6 type registry, and updates `docs/spec/ci_result_contract.md`, `docs/spec/schemas/axiom.ci-result.v1.schema.json`, `docs/adr/**` (RotationAdrGlob) and `tests/cli/test_ci_result_contract.nim` (all already admitted). The path below is the exact remaining companion measured by the PR #1780 merge_group ROT_ALLOWLIST verdict: the new unit contract pinning the differential control role, the claim-map ownership rule and the fail-closed `SPEC_INJECTION` basis.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following path:

   - `tests/unit/differential_control_observation_test.nim`

2. **Scope bound**: this authorizes the listed exact string in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A51 suite in `tests/cli/test_merge_cli.nim` exercises the measured #1760 delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing. `tests/unit/differential_control_observation_test.nim` pins the VDA `SPEC_INJECTION` verdict, the differential observation vocabulary and the claim-map ownership rule.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A51 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A50 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2026-12-31. Basis: the owner's session-level authorization to resolve the remaining open Axiom issues by actual fix, verification, and merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A52 (2027-01-01)

**Scope**: finite amendment of A2 (i) for the six-axis accounting/evidence model and constructed-only subject intake fix (issues #1750, #1753, #1745). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the fix edits trusted-closure members `src/cli/action_plan_cli.nim`, `src/cli/axiom_engine.nim`, `src/cli/capability_cli.nim`, `src/cli/external_subject_registry.nim`, `src/cli/upstream_report_cli.nim`, `src/cli/merge_cli.nim` (this registration), `src/core/trusted/pnode_to_canon.nim`, `src/core/trusted/private/obligation_smt_lowering.nim`, `src/verification/accounting/run_accounting.nim`, `src/verification/batch_uap/loop_depth_scheduler.nim`, `src/verification/batch_uap/loop_driver.nim`, `src/verification/batch_uap/stages.nim`, `src/verification/extraction_agreement.nim` and `src/verification/report_engine.nim`; it re-anchors the closure pin `config/trusted_checker_closure.json`, regenerates the A6 type registry and build metadata, re-pins the bytesview subject overlay and its grounds record, and updates evidence and contract text. The paths below are the exact remaining companions measured by the PR #1777 merge_group ROT_ALLOWLIST verdict: the bytesview subject overlay, the grounds record, the current-release reproduction evidence, the attribution grounds / upstream reporting / bytesview contract text, and the three unit tests that pin the constructed-only intake, the six-axis axes and the re-pinned attribution record.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following paths:

   - `config/spec/nim_libp2p_bytesview_slice.json`
   - `data/bug_attribution/SPEC-LIBP2P-BV-SLICE.json`
   - `docs/evidence/bytesview_current_release_reproduction_2027-01-01.md`
   - `docs/spec/bug_attribution_grounds_file.md`
   - `docs/spec/nim_libp2p_bytesview_slice_contract.md`
   - `docs/spec/upstream_reporting_contract.md`
   - `tests/unit/binding_lowering_nest_test.nim`
   - `tests/unit/test_bug_attribution_grounds.nim`
   - `tests/unit/test_libp2p_bytesview_binding.nim`

2. **Scope bound**: this authorizes the listed exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A52 suite in `tests/cli/test_merge_cli.nim` exercises the measured #1750/#1753/#1745 delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A52 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A51 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2027-01-01. Basis: the owner's session-level authorization to resolve the remaining open Axiom issues by actual fix, verification, and merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A53 (2027-01-01)

**Scope**: finite amendment of A2 (i) for the fresh-prove observation projection of the #1750 accounting axes: PASSED_UNSEALED is projected as UNKNOWN (`passed-unsealed`), never PROVED and never a silent unclassified fallthrough, and the exact-inventory lock covers passedUnsealedCount and preSievedNonRoutineCount. This decision is binding and append-only; the prior text is unchanged.

**Basis**: the fix edits trusted-closure members src/verification/accounting/run_accounting.nim and src/verification/obligation/verification_decision_authority.nim, edits src/cli/merge_cli.nim (this registration), re-anchors the closure pin config/trusted_checker_closure.json, re-emits data/proof_ratchet_baseline.json from the measured fresh full-scope state (subject 16b9399c, PR #1781), and updates the pinned projector fields in .github/workflows/axiom-operational-slice.yml (both already RotationAllowlistExtra entries). It also edits tools/ci/fresh_prove_verdict.nim, tools/ci/proof_ratchet.nim, tests/unit/test_fresh_prove_verdict.nim, tests/ci/test_proof_ratchet.nim and docs/spec/fresh_prove_contract.md. The paths below are the exact remaining companions outside pin@B and the existing allowlist.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following paths:

   - `docs/spec/fresh_prove_contract.md`
   - `tests/ci/test_proof_ratchet.nim`
   - `tests/unit/test_fresh_prove_verdict.nim`
   - `tools/ci/fresh_prove_verdict.nim`
   - `tools/ci/proof_ratchet.nim`

2. **Scope bound**: this authorizes the listed exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A53 suite in `tests/cli/test_merge_cli.nim` exercises the measured #1781 delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing.

## Amendment A54 (2027-01-01)

**Scope**: finite amendment of A2 (i) for the BytesView reproduction-status and subject-reachability disclosure slice (issue #1745). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits the trusted-closure members `src/cli/capability_cli.nim` (`subjectReachable` / `subjectReachableReason` projection), `src/cli/external_subject_registry.nim` (`subject.symbolKinds` validation), `src/core/parser_utils.nim` (closed symbol-kind vocabulary SSOT shared with the pre-sieve), `src/sieve/sieve_rules.nim` (consume the SSOT) and `src/cli/merge_cli.nim` (this registration); it re-anchors the closure pin `config/trusted_checker_closure.json`, regenerates the A6 type registry, and updates `docs/spec/byo_agent_proposition_contract.md` (A13), `docs/adr/**` (RotationAdrGlob), `tests/cli/test_merge_cli.nim` (A2 companion) and `tests/unit/test_lane_dispatch_equipped.nim` / `tests/unit/test_external_subject_registry.nim` (already admitted). The two paths below are the exact remaining companions: the committed BytesView overlay that declares `subject.symbolKinds` and the campaign evidence record whose reproduction status is stated.

1. **Authorized exact strings (ROTATION only)**:

   - `docs/evidence/external_verification_campaign_live_agent_2026-11-13.md`

2. **Scope bound**: this authorizes the listed exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A54 suite in `tests/cli/test_merge_cli.nim` exercises the measured #1745 delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing. `tests/unit/test_lane_dispatch_equipped.nim` and `tests/unit/test_external_subject_registry.nim` pin the additive `subjectReachable` projection and the fail-closed `subject.symbolKinds` validation.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A54 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A53 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2027-01-01. Basis: the owner's session-level authorization to resolve the remaining open Axiom issues by actual fix, verification, and merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A55 (2027-01-01)

**Scope**: finite amendment of A2 (i) for the certificate examined-symbol/carrier identity fix (issue #1761). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the fix edits the trusted-closure members `src/cli/axiom_engine.nim` (disproof-lane `canonicalEvidence` projection), `src/verification/cert_export.nim` (manifest/body identity rule, fail-closed `CERT_NO_BODY_FOR_TARGET`, claim/body binding checks) and `src/verification/certificate_verifier.nim` (exported `negativeCertificateProblem`), edits `src/verification/evidence_bundle/bundle_export.nim` and `src/cli/merge_cli.nim` (this registration), re-anchors the closure pin `config/trusted_checker_closure.json`, regenerates the A6 type registry, and updates `tests/unit/test_cert_export.nim` (already admitted). The paths below are the exact remaining companions measured by the PR #1775 merge_group ROT_ALLOWLIST verdict (run 53078990179, candidate 5098532cb7): the fresh-prove observation workflow comment, the admission evidence export contract and the evidence bundle v2 contract.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following paths:

   - `.github/workflows/fresh-prove-observation.yml`
   - `docs/spec/admission_evidence_export_contract.md`
   - `docs/spec/evidence_bundle_v2.md`

2. **Scope bound**: this authorizes the listed exact strings in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A54 suite in `tests/cli/test_merge_cli.nim` exercises the measured #1761 delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing. `tests/unit/test_cert_export.nim` pins the identity rule, the fail-closed zero-body refusal and the certRed witness predicate.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A55 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A54 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2027-01-01. Basis: the owner's session-level authorization to resolve the remaining open Axiom issues by actual fix, verification, and merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.

## Amendment A56 (2027-01-03)

**Scope**: finite amendment of A2 (i) for the fixed-size array parameter type admission slice (issue #1784, `rust_certified_subset.md` v2.24). This decision is binding and append-only; the prior text is unchanged.

**Basis**: the slice edits the trusted-closure members `src/core/trusted/rust_canonical.nim`, `src/verification/llbc_to_canonical.nim`, `src/verification/rust_ast_wire.nim`, `src/verification/rust_extraction_agreement.nim`, `src/verification/rust_obligation_render.nim` and `src/cli/rust_lane_cli.nim`, edits `proofs/IR/RustReferenceExtractor.lean`, `tests/unit/test_llbc_to_canonical.nim`, `src/generated/type_registry_metadata.json`, `docs/spec/rust_certified_subset.md`, `docs/spec/rust_toolchain_quirks.md` and `src/cli/merge_cli.nim` (this registration), and re-anchors the closure pin `config/trusted_checker_closure.json` (all already admitted). The path below is the exact remaining companion measured by the PR #1794 merge_group ROT_ALLOWLIST verdict (run 53340632646, candidate 001458c973a29f977b175ff39291480873921ede): the measured LLBC quirk record.

1. **Exact registration**: extend `RotationAllowlistExtra` by exactly the following path:

   - `docs/spec/llbc_quirks.md`

2. **Scope bound**: this authorizes the listed exact string in ROTATION only, not any directory, prefix, or new production source. Enumeration only, no globs (A4 rule). The rule semantics, NORMAL behavior, closure membership, trust-surface configuration, rulesets, and required checks do not change.

3. **Verification**: the A56 suite in `tests/cli/test_merge_cli.nim` exercises the measured #1784 delta and rejects same-directory, exact-prefix, and sibling neighbors with `ROT_ALLOWLIST`. The registration is inert on NORMAL, and a stale head pin still fails with `ROT_NEW_PIN` before trust-surface routing. `tests/unit/test_llbc_to_canonical.nim` pins the array signature admission and refusal matrix.

4. **Landing and re-anchor**: `src/cli/merge_cli.nim` is a closure member and a `TRUST_SURFACE_MODIFIED` advisory, not an App-manifest path; the normal queue remains the landing venue. Re-anchor the formal `trustedCheckerTreeClosure` with the canonical writer; membership is unchanged.

**Approval record (slot)**: Amendment A56 finitely amends A2 (i), so it requires explicit approval exactly as A2 and A5-A55 did. Approver: wintrover (owner, sole `@Archright/architect`). Approval date: 2027-01-03. Basis: the owner's session-level authorization to resolve the remaining open Axiom issues by actual fix, verification, and merge, including the approval of required permission points. This approval covers this finite registration only and is not manual-merge authorization.
