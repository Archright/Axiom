# `func`-First Oracle — 컴파일러 권위 `func`-first 래칫

> 상태: 유효 (2026-12-19) · 범위: `src/core` · 판정기: `tools/ci/func_first_gate.nim` · 앵커: `data/func_first_baseline.json`
> 상위 규범: `AGENTS.md` §0.2 (Ideal/Elegant/Fundamental/Deterministic), §0.6 (`func` 기본 + `{.raises: [].}`, `proc`은 I/O 경계에서만)

## 1. 왜 이 게이트인가

AGENTS.md §0.6은 코어 코드가 기본적으로 `func`를 쓰고 `proc`은 I/O 경계에서만 쓰라고 요구한다. 하지만 기존 `func`/`proc` 판정은 두 휴리스틱에 의존했다.

- `src/gate/nimtry/purity_queries.nim`의 텍스트·역방향 BFS 순수성 쿼리 (`axiomIoBoundary` 마커를 만나면 fail-open으로 건너뜀)
- `tools/ci/auto_convert_proc_to_func.py` 기반 일괄 변환(현재 `docs/spec/proc_to_func_completed.md` 기록과 실측 불일치)

이들은 Nim 컴파일러의 효과 시스템(effect system)을 재구현한 근사치이며, 마커 하나로 우회될 수 있다. 컴파일러는 `proc`/`func` 선언의 본문을 분석해 `tfNoSideEffect`와 `raises` 목록을 추론하고, `std/effecttraits.hasNoSideEffects(sym)` / `getRaisesList(sym)`로 그 결과를 노출한다. 따라서 **판정의 단일 권위는 컴파일러 자신**이어야 한다.

## 2. Trust Fact

> 컴파일러가 부수 효과가 없다고 증명한(`hasNoSideEffects == true`) 본문 있는 `proc` 선언은 `func`여야 한다.

`proc`으로 남기면 컴파일러는 그 선언에 대해 이후 수정이 부수 효과를 들여와도 선언 지점에서 거부하지 않는다. `func`로 선언하면 같은 수정이 선언 지점에서 컴파일 오류가 된다 — 이상적(Ideal)이고, 언어 네이티브(Elegant)이며, 예외 목록이 필요 없다(Fundamental).

`func`는 `raises: []`를 함의하지 않는다(부수 효과 추적과 예외 추적은 직교). 그래서 오라클은 두 효과를 모두 읽고 별도 규칙으로 판정한다. 또한 `{.cast(noSideEffect).}`와 `{.error.}` 포이즌 스텁은 컴파일러 판정을 바꾸므로 별도로 분류한다.

## 3. 규칙 (완전 집합 — 그 외 없음)

| ID | 이름 | 조건 | 귀속 |
|----|------|------|------|
| R1 | `pure_proc_must_be_func` | 심볼 종류 `nskProc`, 본문 존재, `hasNoSideEffects == true`, 본문에 `cast(noSideEffect)` 없음 | 정의 파일(`defFile`) 기준 트리 상대 경로 + 루틴 이름 |
| R2 | `oracle_unjudgeable` | 모듈 프로브 컴파일 실패(exit ≠ 0) 또는 포이즌 스텁이 아닌 후보 이름을 타입체크할 수 없음(`when compiles(auditOne(name))` 거짓) | 실패 모듈(`module`) 또는 후보 선언 파일 + `symbol:<이름>` |
| R3 | `missing_raises_contract` | 본문 존재, `hasNoSideEffects == true`, 컴파일러 추론 `raises` 목록이 비어 있지 않음, 선언에 명시적 `raises` 프래그마 없음 | 정의 파일 + 루틴 이름 |
| R4 | `no_side_effect_escape` | `{.cast(noSideEffect).}`가 `core_purity_gate.escapeHatchApproved`의 구조적 승인(바로 앞 줄 `## [SEE:` + 최소 외곽 `func {.noSideEffect.}`)을 받지 못함 | 파일 + `cast(noSideEffect)` |

추가로 **negative compilation contract**(위반이 아닌 별도 앵커): `{.error.}` 프래그마가 붙은 `proc`/`func` 포이즌 스텁은 "사용하면 컴파일 실패해야 한다"는 계약으로 분류하고 `negative_contracts`에 별도로 앵커한다. 앵커된 포이즌 스텁이 컴파일 가능해지거나(계약 약화), 앵커에 없는 새 포이즌 스텁이 관측되면 `negative_contract_changed`로 회귀 판정한다. 컴파일러가 거부한 후보가 포이즌 스텁으로 확인되지 않으면 기존처럼 R2(`symbol:<이름>`) 부채다.

소스 텍스트는 다음 용도로만 쓰인다.
- 후보 루틴 이름 목록 추출(`extractRoutineNames`: 줄 시작 `proc`/`func` + 식별자/백틱 연산자; R3 때문에 `func`도 감사 대상에 포함)
- `include` 엣지 열거(포함 클로저 계산)
- `{.error.}` 포이즌 스텁 판별(`extractErrorStubNames`)과 R4 캐스트 위치 스캔(`findUnapprovedCasts`, `core_purity_gate`의 승인 함수 재사용)

순수성·raises 판정에는 소스 텍스트·주석·프래그마 마커·화이트리스트·호출 그래프가 전혀 개입하지 않는다. R1/R3의 근거는 컴파일러 프로브 출력뿐이다.

## 4. 판정 파이프라인

1. **모듈 수집**: `<tree>/src/core` 아래 모든 `.nim` 파일을 트리 상대 경로(전방 슬래시)로 수집해 정렬한다(결정론: 파일시스템 순회 순서가 출력에 닿지 않음). 0개면 판정 불가.
2. **include 그래프**: 각 모듈의 최상위 `include` 문을 파싱해(따옴표 형식 또는 콤마 목록) 해석한다. 검색 순서는 포함자 디렉터리 → `src` → `tools` → 루트.
3. **루트 모듈 선별**: 다른 모듈에 `include`된 프래그먼트는 단독 프로브에서 제외한다. 프래그먼트의 루틴은 이를 포함하는 모듈의 프로브에서 함께 감사되고, 컴파일러가 보고한 정의 파일(`getImpl.lineInfoObj.filename`) 기준으로 프래그먼트 파일에 귀속된다.
4. **프로브 생성 — 모든 루트, 0-후보 루트 포함**: 루트 모듈마다 프로브를 하나씩 만든다. 루트의 include 클로저에 `proc`/`func` 후보가 하나도 없어도 프로브를 생략하지 않는다 — 후보 이름 없이 `include`만 하는 프로브를 컴파일해 모듈 수준 컴파일/import 건전성을 검사한다(0-`proc` 사각지대 제거).
   - `import std/[macros, effecttraits, strutils]`
   - `macro auditOne(sym: typed)`: 심볼(또는 심볼 선택지)마다 `getImpl`, `lineInfoObj`, 본문 유무, `hasNoSideEffects(s)`, `getRaisesList(s)`(쉼표 목록), 선언 `raises` 프래그마 상태(`none`/`empty`/`nonempty`), 본문의 `cast(noSideEffect)` 포함 여부(`nseCast`)를 `AXIOM_FUNC_FIRST\t...` 9필드 행으로 출력
   - `macro auditSkip(name: untyped)`: `compiles(auditOne(name))`가 거짓일 때 `AXIOM_FUNC_FIRST_SKIP\t<이름>` 출력
   - `include "<타깃 절대경로>"` (프로브 디렉터리 기준 상대 경로)
   - 후보 이름마다 `when declared(\`name\`): when compiles(auditOne(\`name\`)): auditOne(\`name\`) else: auditSkip(\`name\`)`
5. **컴파일러 프로브 실행**: 고정 플래그로 `nim check`를 실행한다.
   `--hints:off --warnings:off --warningAsError:off --skipParentCfg --skipProjCfg --styleCheck:off --errorMax:20 --experimental:caseStmtMacros --maxLoopIterationsVM:100000000 --threads:on --mm:arc -d:ssl --path:<tree> --path:<tree>/src --path:<tree>/tools -d:AXIOM_ENFORCE_GATE_PRAGMAS=1 -d:axiomProjectPath=<tree> --import:core/lint/discard_result_linter --nimcache:<probeDir>` + 툴체인 루트 + 핀된 nimble 패키지 경로 + `--path:<타깃 디렉터리>`.
   `--jobs`(기본 `min(8, CPU 수)`)·`--timeout`(기본 180000ms)은 병렬 실행에만 영향을 주고 결과는 완료 순서와 무관하게 정렬된다.
6. **분류**:
   - 프로브 성공: `rowsToViolations`가 정의 파일이 해당 include 클로저에 속하고 본문이 있는 행만 본다. `nseCast` 행은 R1/R3에서 제외한다(우회를 `func`로 세탁하지 않음). `nskProc && noSE` → R1. `noSE && raises 비어 있지 않음 && raisesPragma == "none"` → R3.
   - 프로브 실패: R2(`module`).
   - 스킵된 후보: `errorStubs`에 있으면 `NegativeContract`, 아니면 R2(`symbol:<이름>`).
   - R4: 모든 수집 모듈 소스에 대해 `findUnapprovedCasts` 실행(파일별 `cast(noSideEffect)` 미승인 사이트 수를 카운트).
7. **기준선 메타데이터**: 관측 전에 `tree_digest`(정렬된 모든 스캔 모듈의 경로+내용 SHA-256)와 `source_head`(측정 트리의 `git rev-parse HEAD`, 비-git이면 빈 문자열)를 계산한다.

## 5. 지문과 카운트 래칫

- 위반 지문 = `sha256(ruleId :: 정규화된 트리 상대 파일 :: detailKey)`
  - R1/R3 `detailKey` = 루틴 이름, R2 모듈 실패 `detailKey` = `"module"`, R2 스킵 = `"symbol:<이름>"`, R4 = `"cast(noSideEffect)"`
  - 줄 번호·절대 경로·타임스탬프·프로브 디렉터리는 지문에 들어가지 않는다 → 코드 이동은 회귀가 아니고, 동일 트리·동일 컴파일러는 어느 체크아웃에서도 동일 지문을 만든다.
- 포이즌 스텁 지문 = `sha256("negative_compilation_contract::" & 파일 & "::" & 이름)`. 위반 지문과 도메인이 분리된다.
- 기준선: `data/func_first_baseline.json` (**version 2, rule_version 2**)
  - 메타데이터: `compiler_version`, `source_head`, `tree_digest`, `modules_scanned`, `roots_probed`, `fragments_included`, `total_violations`, `unique_fingerprints`, `by_rule`, `negative_contracts_total`
  - `fingerprints`: 정렬된 `{fingerprint, count}` — 관측 카운트 래칫
  - `negative_contracts`: 정렬된 `{fingerprint, count}` — **정확 일치** 계약(관측 ≠ 앵커면 회귀)
  - 정규 JSON(타임스탬프 없음). 동일 입력이면 바이트 동일(2회 재생성으로 실측 확인).
- 판정(`judge`): 관측 횟수 > 앵커 횟수 → 회귀, 알 수 없는 지문 → 회귀, 관측 < 앵커 → PASS(부채 상환은 항상 허용). 앵커된 결함과 같은 지문의 두 번째 사본(동명 오버로드, 파일 내 두 번째 R4 캐스트 등)도 회귀다.
- 판정(`judgeNegativeContracts`): 앵커와 관측 카운트가 다르면 양방향 모두 회귀(보안/안정성 포이즌 스텁 약화 또는 무단 신규 스텁).
- `loadAnchors`는 `version`/`rule_version`/`gate`/`scanned_root`/`compiler_version`/필수 메타데이터 타입, `total_violations`·`unique_fingerprints`·`by_rule` 합계·`negative_contracts_total`의 내부 정합성을 검증한다. 불일치·누락은 판정 불가(exit 2).
- 컴파일러 동일성: 기준선의 `compiler_version`과 실행 컴파일러 버전이 다르면 판정 불가(exit 2). 다른 컴파일러가 다른 효과 오라클로 트리를 채점하지 못하게 한다.
- 기준선 결속: 체크 시 현재 `tree_digest`/`source_head`와 기준선 값을 로그로 비교한다(`baseline: same|changed`, `baseline_head`). 트리가 바뀐 정상 PR에서는 `changed`가 정상이며 판정은 카운트 래칫으로 한다. 기준선 갱신은 `--update-baseline`으로 하며, 갱신 시점의 측정 트리 provenance를 기록한다.

## 6. CLI 계약

```
func_first_gate [--check | --update-baseline] [--tree <path>] [--baseline <path>]
                [--nim <exe>] [--jobs <n>] [--timeout <ms>] [--verbose]
```

| 옵션 | 의미 |
|------|------|
| `--check` (기본) | 현재 트리를 기준선과 카운트 비교 판정 |
| `--update-baseline` | 현재 관측을 `--baseline`(기본 cwd의 `data/func_first_baseline.json`)에 재앵커 |
| `--tree <path>` | 채점 대상 트리(기본 cwd) |
| `--baseline <path>` | 기준선 파일 경로(기본 cwd 기준 `data/func_first_baseline.json`; 상대 경로는 cwd 기준) |
| `--nim <exe>` | 사용할 Nim 컴파일러(기본 `AXIOM_NIM` 환경변수 → PATH의 `nim`). 심링크 셔틀은 실제 툴체인 루트로 해석 |
| `--jobs <n>` | 동시 프로브 수(기본 `min(8, CPU 수)`) |
| `--timeout <ms>` | 프로브당 타임아웃 |
| `--verbose` | 관측 위반/negative contract 전체 목록 출력 |

- exit 0: 회귀 없음
- exit 1: 회귀(새 지문, 카운트 초과, negative contract 불일치)
- exit 2: 판정 불가(트리 없음, `src/core` 없음/빈 스캔, 기준선 없음/손상/스키마 불일치, 컴파일러 버전 불일치, 컴파일러 없음, 프로브 타임아웃, 인자 오류)

**주의(스테이지 모델)**: 이 게이트는 후보 트리의 소스를 컴파일러로 컴파일한다 — 즉 후보의 컴파일 타임 코드가 실행된다. 따라서 "B에서 빌드한 judge가 후보를 DATA ONLY로 판정"하는 admission-check attest 단계에 넣으면 안 된다. 후보 트리를 직접 빌드하는 static 게이트 경로(`local-verify-static-ci` 등)에 배치한다. `--tree`/`--baseline` 분리는 로컬/개발 편의와 별도 기준선 체크아웃을 위한 것이며 attest 스탬프용이 아니다.

## 7. 산출물과 비용

- 대상: `src/core` 하위 665개 모듈(2026-12-19 기준). 루트 658개 전부 프로브, include 프래그먼트 7개는 포함자 프로브에서 감사, 후보 루틴이 0개인 루트 143개도 컴파일 프로브됨.
- 기준선(v2): 총 **132건 / 124 지문**, **negative contract 17건**
  - R1 `pure_proc_must_be_func` 107건: closure 34개 파일 105건 + 비-closure `src/core/schema/cst_schema.nim` 2건(`$`/`==`; 동일 시그니처 `func` 중복과 `solid-srp` LCOM 때문에 별도 작업으로 남김).
  - R2 `oracle_unjudgeable` 14건(전부 모듈 프로브 실패): 기존 3건(`cst_offset_extractor.nim`, `sync_process_runner.nim`, `test_env.nim`) + 0-후보 루트 프로브로 새로 드러난 11건:
    - `src/core/parsers/cst_surgical_editor.nim`(외부 의존 `tree_sitter/types` 부재, `cst_offset_extractor` 경유)
    - `src/core/gate/scheduler.nim`(`'recordDuration' can have side effects` — 실제 소스 효과 오류)
    - `src/core/gate/unified_scanner.nim`(`'streamScanAndLex' can have side effects`)
    - `src/core/protocol/axiom_protocol.nim`(`'safeTimestamp' can have side effects`)
    - `src/core/runtime/axiom_runner.nim`·`axiom_task.nim`·`script_wrapper.nim`(`'ok' can have side effects`, `axiom_task` 경유)
    - `src/core/test_support/step_registry.nim`(`'registerStepMapping' can have side effects`)
    - `src/core/types/symbolic_types_exec.nim`(`cannot export: symbolic_types_exec` — 프로브 플래그에서 자기 export 실패)
    - `src/core/compile_time_manifest.nim`·`src/core/trusted/compile_time_manifest.nim`(`staticRead("../../...")`가 `--skipProjCfg` 프로브에서 상대 경로 해석 실패)
  - R3 `missing_raises_contract` 0건(현재 `src/core`에서 noSE + 비어 있지 않은 추론 raises + 명시적 raises 프래그마 없음 조합은 관측되지 않음; 규칙·테스트는 존재).
  - R4 `no_side_effect_escape` 11건: `core_purity_gate` 기준선의 `escape_hatch` 11건과 동일한 미승인 `cast(noSideEffect)` 사이트(예: `bmc_generic.nim` 3, `topology/lock.nim` 2, `core_pure_utils.nim` 4 등). `core_purity_gate`는 계속 admission-check의 B-built judge로도 강제된다.
  - Negative compilation contracts 17건: `layer_guard.nim`의 poison `proc`/`func` 12건, `static_project_matrix.nim` `=copy`/`=sink` 2건, `io_token.nim` `=copy` 1건, `state_ledger_types.nim` `=sink` 1건(멀티라인 `{.error.}`), `json/std_redirect.nim` `parseJson` 1건.
- 이전 라운드에서 비-closure 순수 `proc` 23개 파일 68개 루틴을 `func`로 전환했고, `cst_schema.nim` 제외 비-closure 정리는 완료했다. `policy_schema_enums.nim` 분리, 중복 `$` 제거, `io_token.nim` 콜백 raises 계약, `gate_memo_build_env.nim` raises 정합 등은 `docs/spec/nim_effect_system_quirks.md`·`proc_to_func_completed.md` 참조.
- 비용: WSL(Ubuntu 24.04, Nim 2.2.10, 16 vCPU)에서 `--jobs 8` 기준 기준선 갱신 1회 약 140~145초, 체크 1회 약 148초. 2회 반복 실행에서 기준선 파일과 체크 출력이 바이트 동일했다.
- 기준선 갱신 예:
  `bin/func_first_gate --update-baseline --nim /opt/nim-2.2.10/bin/nim --jobs 8`
  `bin/func_first_gate --check --nim /opt/nim-2.2.10/bin/nim --jobs 8`

## 8. 테스트 (`tests/unit/func_first_gate_test.nim`, fixture `tests/fixtures/func_first/`)

- 후보 추출(`proc`/`func`, 백틱 연산자, `{.error.}` 멀티라인/연산자 스텁)
- 오라클 행 9필드 디코딩/오류 처리
- R1/R3/R4 분류, `nseCast` 행의 R1/R3 제외, stdlib/imported 정의 비유출, include 프래그먼트 귀속
- R4 승인/미승인 캐스트(`core_purity_gate.escapeHatchApproved` 재사용 경로)
- 프로브 소스 생성(빈 후보 목록에서도 `include` 포함)
- 지문 정규화·negative fingerprint 분리
- 카운트 래칫(새 지문/동명 두 번째 사본/상환 허용)
- negative contract 정확 일치(감소·증가 모두 회귀)
- 기준선 정규 직렬화 바이트 동일성·provenance 기록·스키마/합계 변조 거부
- end-to-end 컴파일러 프로브: fixture 트리(양성/raises/포이즌/0-루틴/깨진 0-`proc`/캐스트)에서 `planProbes`→`runProbes` 실행. 포이즌 스텁은 negative contract로 분류되고 R2 모듈 부채가 아니며, 포이즌 스텁을 실제로 사용하는 드라이버는 의도한 진단과 함께 컴파일 실패(negative compilation contract)함을 확인.

## 9. 알려진 한계와 후속

- **후보 열거는 줄 기반**이다: `proc`/`func` 키워드가 줄 선두에 있고 이름이 같은 줄에 있어야 한다. 같은 줄 앞에 다른 구문이 오거나 이름이 다음 줄로 분리된 선언, 템플릿/매크로가 동적 생성한 루틴은 후보에 없다. 비활성 `when` 분기는 `when declared`로 건너뛴다. 제네릭은 인스턴스화 전 컴파일러 추론에 맡긴다(보수적일 수 있음). `include` 파싱도 줄 기반이며 비활성 분기의 `include`도 포함 엣지로 취급한다.
- R3는 "추론 raises가 비어 있지 않은데 명시적 `raises` 프래그마가 없는" 경우만 회귀다. 순수 루틴이 `{.raises: [].}`를 **명시적으로** 갖도록 강제하지는 않는다(암묵적 `raises: []`도 컴파일러가 보증). 명시 계약 강제로 확장하려면 별도 기준선/정책 결정이 필요하다.
- R4는 `core_purity_gate`의 구조적 승인 규칙을 재사용하며, 기존 미승인 11건은 부채로 앵커된다. `core_purity_gate` 자체는 admission-check의 B-built judge 경로에서 별도로 강제된다.
- **신뢰 경계(가장 중요한 미해결 갭)**: 현재 `check-func-first`는 `GATES_STATIC`→`local-verify-static-ci`→필수 `axiom-operational-slice`의 `static-gates` 잡에서 실행되어 `readiness-verdict`가 이를 요구한다. 그러나 이 경로는 **후보 트리의 Makefile로 후보 트리의 gate·baseline을 빌드/실행**한다. `tools/ci/func_first_gate.nim`, `data/func_first_baseline.json`, 테스트/문서는 `config/repository_surface.json`에서 미등록 PRODUCT이고 closure 멤버도 아니며, `Makefile`은 CONTROLLED(MODIFY PASS)다. 따라서 악의적 PR이 게이트/기준선을 약화하거나 `GATES_STATIC`에서 타깃을 제거할 수 있다. `--baseline`으로 별도 기준선 체크아웃을 읽을 수는 있지만, B-owned judge·B-owned 기준선·wiring 보호를 강제하려면 별도 정책 PR(base-policy v121→v122 등록/재동결), B에서 게이트를 빌드하는 빌드-가능 CI 경로(attest 데이터 전용 단계 아님), 그리고 필요 시 closure/epoch 거버넌스가 필요하다. 이 PR은 판정 로직/기준선/배선을 운영 경로에 올리는 단계이며, 후보 자기승인 봉쇄는 후속이다.
- 단위·컴파일러 프로브·negative-contract 테스트는 `TESTS_FAST_UNIT`(로컬 `make test-fast`)와 `GATES_STATIC`의 `check-func-first-selftest` 타깃 양쪽에서 실행된다. 후자는 `local-verify-static-ci`→`static-gates`→`readiness-verdict` 필수 경로에 포함되어 merge queue에서 negative fixture의 컴파일 실패 계약까지 실제로 실행된다. 다만 self-test도 후보 트리의 테스트 소스를 실행하므로, 후보 자기승인 봉쇄는 위 신뢰 경계 항목과 함께 해결해야 한다.
- `src/core` 밖(`src/cli`, `src/verification` 등)으로 확장하려면 `ScannedRoot` 정책과 기준선을 함께 확장한다.
- 기존 휴리스틱 쿼리(`src/gate/nimtry/purity_queries.nim`, `effect_queries.nim`)는 FROZEN 표면이며, 오라클이 더 강함을 입증한 뒤 정확한 경로만 정책 PR로 퇴역시킨다.
- `src/core/trusted/architecture_invariants.nim`의 컴파일 타임 procCount 래칫(≤ 952)은 `func` 전환 시 감소만 가능하다. 이 파일은 closure 멤버이므로 별도 회전 PR에서 재앵커한다.
- 남은 R1 107건 중 105건은 `config/trusted_checker_closure.json` 멤버 파일(34개)에 있다. closure 멤버 변경은 ROTATION PR 경로로만 가능하며, 새 테스트/문서를 동반할 수 없다. `reanchor_pin`은 값 재앵커만 하며 멤버십 변경은 거부(exit 3)한다.
- `src/core/trusted/effect_types.nim`은 `config/integrity.nims`의 Merkle 가드 대상이므로, `func` 전환 후 `data/expected_merkle_root.txt`를 `bin/merkle_hash`로 재앵커했다.

## 10. 관련 문서

- `docs/spec/proc_to_func_completed.md` — 과거 일괄 변환 파이프라인 기록(현 상태와 불일치 주의)
- `docs/spec/nim_effect_system_quirks.md` — Nim 효과 시스템 quirk
- `docs/spec/nimtry_policy.md`, `docs/spec/nimtry_transitive_proc_purity.md` — 기존 휴리스틱 정책
- `tests/unit/func_first_gate_test.nim`, `tests/fixtures/func_first/` — 판정 코어·프로브 통합 테스트
