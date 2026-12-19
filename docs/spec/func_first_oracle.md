# `func`-First Oracle — 컴파일러 권위 `func`-first 래칫

> 상태: 유효 (2026-12-19) · 범위: `src/core` · 판정기: `tools/ci/func_first_gate.nim` · 앵커: `data/func_first_baseline.json`
> 상위 규범: `AGENTS.md` §0.2 (Ideal/Elegant/Fundamental/Deterministic), §0.6 (`func` 기본 + `{.raises: [].}`, `proc`은 I/O 경계에서만)

## 1. 왜 이 게이트인가

AGENTS.md §0.6은 코어 코드가 기본적으로 `func`를 쓰고 `proc`은 I/O 경계에서만 쓰라고 요구한다. 하지만 지금까지 `func`/`proc` 판정은 두 가지 휴리스틱에 의존했다.

- `src/gate/nimtry/purity_queries.nim`의 텍스트·역방향 BFS 순수성 쿼리 (`axiomIoBoundary` 마커를 만나면 fail-open으로 건너뜀)
- `tools/ci/auto_convert_proc_to_func.py` 기반 일괄 변환(현재 `docs/spec/proc_to_func_completed.md`에는 "COMPLETE"로 기록되어 있으나 실측과 불일치)

이들은 Nim 컴파일러의 효과 시스템(effect system)을 재구현한 근사치이며, 마커 하나로 우회될 수 있다. 컴파일러는 `proc` 선언에 대해서도 본문을 분석해 `tfNoSideEffect`를 추론하고, `std/effecttraits.hasNoSideEffects(sym)`로 그 결과를 노출한다. 따라서 **판정의 단일 권위는 컴파일러 자신**이어야 한다.

## 2. Trust Fact

> 컴파일러가 부수 효과가 없다고 증명한(`hasNoSideEffects == true`) 본문 있는 `proc` 선언은 `func`여야 한다.

`proc`으로 남기면 컴파일러는 그 선언에 대해 이후 수정이 부수 효과를 들여와도 선언 지점에서 거부하지 않는다. `func`로 선언하면 같은 수정이 선언 지점에서 컴파일 오류가 된다 — 이상적(Ideal)이고, 언어 네이티브(Elegant)이며, 예외 목록이 필요 없다(Fundamental).

## 3. 규칙 (완전 집합 — 그 외 없음)

| ID | 이름 | 조건 | 귀속 |
|----|------|------|------|
| R1 | `pure_proc_must_be_func` | 심볼 종류 `nskProc`, 본문 존재, `hasNoSideEffects == true` | 정의 파일(`defFile`) 기준 트리 상대 경로 + 루틴 이름 |
| R2 | `oracle_unjudgeable` | 모듈 프로브 컴파일 실패(exit ≠ 0) 또는 `{.error.}` 포이즌 스텁 등으로 후보 이름을 타입체크할 수 없음(`when compiles(auditOne(name))` 거짓) | 실패 모듈(`module`) 또는 포이즌 스텁을 선언한 파일 + `symbol:<이름>` |

소스 텍스트는 두 가지 용도로만 쓰인다.
- 후보 루틴 이름 목록 추출(`extractProcNames`: 줄 시작 `proc` + 식별자/백틱 연산자)
- `include` 엣지 열거(포함 클로저 계산)

순수성 판정에는 소스 텍스트·주석·프래그마 마커·화이트리스트·호출 그래프가 전혀 개입하지 않는다.

## 4. 판정 파이프라인

1. **모듈 수집**: `<tree>/src/core` 아래 모든 `.nim` 파일을 트리 상대 경로(전방 슬래시)로 수집해 정렬한다(결정론: 파일시스템 순회 순서가 출력에 닿지 않음).
2. **include 그래프**: 각 모듈의 최상위 `include` 문을 파싱해(따옴표 형식 또는 콤마 목록) 해석한다. 검색 순서는 포함자 디렉터리 → `src` → `tools` → 루트.
3. **루트 모듈 선별**: 다른 모듈에 `include`된 프래그먼트는 단독 프로브에서 제외한다. 프래그먼트의 루틴은 이를 포함하는 모듈의 프로브에서 함께 감사되고, 컴파일러가 보고한 정의 파일(`getImpl.lineInfoObj.filename`) 기준으로 프래그먼트 파일에 귀속된다.
4. **프로브 생성**: 루트 모듈마다 include 클로저의 모든 후보 이름을 모아 결정론적 프로브 `probe.nim`을 만든다.
   - `import std/[macros, effecttraits, strutils]`
   - `macro auditOne(sym: typed)`: 심볼(또는 심볼 선택지)마다 `getImpl`, `lineInfoObj`, 본문 유무, `hasNoSideEffects(s)`를 `AXIOM_FUNC_FIRST\t...` 행으로 출력
   - `macro auditSkip(name: untyped)`: `compiles(auditOne(name))`가 거짓일 때 `AXIOM_FUNC_FIRST_SKIP\t<이름>` 출력
   - `include "<타깃 절대경로>"` (프로브 디렉터리 기준 상대 경로)
   - 후보 이름마다 `when declared(\`name\`): when compiles(auditOne(\`name\`)): auditOne(\`name\`) else: auditSkip(\`name\`)`
5. **컴파일러 프로브 실행**: 고정 플래그로 `nim check`를 실행한다.
   `--hints:off --warnings:off --warningAsError:off --skipParentCfg --skipProjCfg --styleCheck:off --errorMax:20 --experimental:caseStmtMacros --maxLoopIterationsVM:100000000 --threads:on --mm:arc -d:ssl --path:<tree> --path:<tree>/src --path:<tree>/tools -d:AXIOM_ENFORCE_GATE_PRAGMAS=1 -d:axiomProjectPath=<tree> --import:core/lint/discard_result_linter --nimcache:<probeDir>` + 툴체인 루트 + 핀된 nimble 패키지 경로 + `--path:<타깃 디렉터리>`.
   `job` 수(`--jobs`, 기본 `min(4, CPU 수)`)·타임아웃(`--timeout`, 기본 180000ms)은 병렬 실행에만 영향을 주고 결과는 완료 순서와 무관하게 정렬된다.
6. **분류**: `rowsToViolations`가 `nskProc && noSE && hasBody`이면서 정의 파일이 해당 프로브의 include 클로저에 속하는 행만 R1 위반으로 만든다. 프로브 실패는 R2(모듈), 스킵된 후보 이름은 R2(`symbol:<이름>`, 선언 파일 귀속)로 기록한다.

## 5. 지문과 카운트 래칫

- 지문 = `sha256(ruleId :: 정규화된 트리 상대 파일 :: detailKey)`
  - R1 `detailKey` = 루틴 이름, R2 모듈 실패 `detailKey` = `"module"`, R2 스킵 = `"symbol:<이름>"`
  - 줄 번호·절대 경로·타임스탬프·프로브 디렉터리는 지문에 들어가지 않는다 → 코드 이동은 회귀가 아니고, 동일 트리·동일 컴파일러는 어느 체크아웃에서도 동일 지문을 만든다.
- 기준선: `data/func_first_baseline.json` — 정규 JSON(정렬된 지문, 타임스탬프 없음). 동일 입력이면 바이트 동일.
- 판정(`judge`): 관측 횟수 > 앵커 횟수 → 회귀, 알 수 없는 지문 → 회귀, 관측 < 앵커 → PASS(부채 상환은 항상 허용).
  즉 앵커된 결함과 같은 지문의 두 번째 사본(예: 동명 오버로드)도 회귀다.
- 컴파일러 동일성: 기준선의 `compiler_version`과 실행 컴파일러 버전이 다르면 판정 불가(exit 2). 다른 컴파일러가 다른 효과 오라클로 트리를 채점하지 못하게 한다.

## 6. CLI 계약

```
func_first_gate [--check | --update-baseline] [--tree <path>] [--nim <exe>] [--jobs <n>] [--timeout <ms>]
```

| 옵션 | 의미 |
|------|------|
| `--check` (기본) | 현재 트리를 기준선과 카운트 비교 판정 |
| `--update-baseline` | 현재 관측을 `data/func_first_baseline.json`에 재앵커 |
| `--tree <path>` | 채점 대상 트리(기본 cwd). 기준선은 **항상 cwd 기준** `data/func_first_baseline.json` |
| `--nim <exe>` | 사용할 Nim 컴파일러(기본 `AXIOM_NIM` 환경변수 → PATH의 `nim`). 심링크 셔틀은 실제 툴체인 루트로 해석 |
| `--jobs <n>` | 동시 프로브 수 |
| `--timeout <ms>` | 프로브당 타임아웃 |

- exit 0: 회귀 없음
- exit 1: 회귀(새 지문, 카운트 초과)
- exit 2: 판정 불가(트리 없음, `src/core` 없음, 기준선 없음/손상, 컴파일러 버전 불일치, 컴파일러 없음, 프로브 타임아웃, 인자 오류)

**주의(스테이지 모델)**: 이 게이트는 후보 트리의 소스를 컴파일러로 컴파일한다 — 즉 후보의 컴파일 타임 코드가 실행된다. 따라서 "B에서 빌드한 judge가 후보를 DATA ONLY로 판정"하는 admission-check attest 단계에 넣으면 안 된다. 후보 트리를 직접 빌드하는 static 게이트 경로(`local-verify-static-ci` 등)에 배치한다. `--tree` 분리는 로컬/개발 편의를 위한 것이며 attest 스탬프용이 아니다.

## 7. 산출물과 비용

- 대상: `src/core` 하위 665개 모듈(2026-12-19 기준). 초기 기준선은 총 186건 / 184개 지문 — R1 176건(59개 파일, 고유 지문 174), R2 10건(모듈 프로브 실패 6 + 포이즌 스텁 심볼 4)이었다.
- 비-closure 파일 23개(68개 루틴, 선언 69줄 — 전방 선언 1건 포함)를 컴파일러 오라클 증명에 따라 `func`로 전환하고, `src/core/telemetry/trace_normalizer.nim`의 동일 시그니처 중복 `proc $`(이미 동일 `func $` 존재)를 제거했다(기준선 118건 / 116지문 — R1 108, R2 10).
- 이어서 판정 불가/중복 정리를 수행해 기준선은 총 115건 / 113개 지문 — R1 107건(closure 34개 파일 105건 + 비-closure `cst_schema.nim` 2건), R2 8건이다:
  - `src/core/schema/policy_schema.nim`: 타입 선언을 사용처 앞으로 이동, 중복 `proc $`/`==` 제거, enum `$` 추가. 응집도(`solid-srp`) 회귀를 피하기 위해 `GateMode`/`PolicyEnforcement` enum·`$`·파서를 `src/core/schema/policy_schema_enums.nim`으로 분리하고 `policy_schema`가 re-export한다(기존 테스트 35건 통과).
  - `src/core/schema/io_schema.nim`: 동일 시그니처 중복 `proc $`(ProcessExitCode) 제거(이미 `func $` 존재).
  - `src/core/trusted/io_token.nim`: 콜백 proc 타입에 `raises: [CatchableError]` 명시, 오라클이 증명한 `=sink`를 `func`로 전환(`=copy` 포이즌 스텁은 `symbol:=copy` R2로 가시화).
  - `src/core/gate/gate_memo_build_env.nim`: canonical `gate_memo.nim`과 동일하게 `{.push raises: [CatchableError].}`/`{.pop.}` 적용, `computeBuildEnvHash`의 잘못된 `{.raises: [].}` 제거. 모듈 프로브 성공, 순수 `proc` 0건.
- 남은 비-closure 2건은 `src/core/schema/cst_schema.nim`의 `$`/`==`다. 이 파일에는 이미 동일 시그니처 `func`가 있고 뒤에 중복 `proc`이 겹쳐 있어, `proc`을 그대로 `func`로 바꾸면 redefinition 오류가 난다. 중복 `proc` 제거 시 `solid-srp` LCOM이 0.7424 → 0.7556으로 임계값 0.6을 초과해 새 ERROR 지문이 생기므로, 모듈 분리/정책 예외/기준선 결정이 필요한 별도 작업으로 남긴다.
- 컴파일러 프로브는 4 동시 실행에서 약 65~75초(WSL, nim 2.2.10).
- 기준선 갱신 예:
  `bin/func_first_gate --update-baseline --nim /opt/nim-2.2.10/bin/nim --jobs 4`
  `bin/func_first_gate --check --nim /opt/nim-2.2.10/bin/nim --jobs 4`

## 8. 판정 불가 항목의 정직한 기록

기준선 생성 시점에 컴파일러가 판정하지 못한 모듈은 숨기지 않고 R2로 기준선에 기록된다. 새로 판정 불가가 된 모듈/심볼은 회귀(exit 1)다. 2026-12-19 관측 목록:

- 모듈 프로브 실패(3): `src/core/parsers/cst_offset_extractor.nim`(외부 의존 `tree_sitter/types` 부재), `src/core/sync/sync_process_runner.nim`·`src/core/test_support/test_env.nim`(사망 섀도 모듈, `sync_process_types` 부재)
- 포이즌 스텁 심볼(5): `src/core/gate/layer_guard.nim`의 `runAxiomEngineCli`, `z3ExecPersistent`; `src/core/gate/static_project_matrix.nim`의 `=copy`, `=sink`; `src/core/trusted/io_token.nim`의 `=copy` (`{.error.}` 스텁은 컴파일러가 타입체크를 거부하므로 `auditSkip`으로 가시화)

## 9. 알려진 한계와 후속

- `func`가 아닌 `proc`만 R1 대상이다. `func`로 이미 선언된 루틴은 컴파일러가 부수 효과를 허용하지 않으므로 재판정 대상이 아니다.
- 제네릭 `proc`은 컴파일러가 보수적으로 부수 효과를 추론할 수 있어(인스턴스화 전) R1에 걸리지 않을 수 있다 — 컴파일러 판정을 그대로 신뢰한다.
- `when declared`는 비활성 조건부 분기의 이름을 건너뛴다(의도). 지역 선언은 모듈 스코프에 없으므로 대상이 아니다.
- `include` 프래그먼트는 포함자 프로브에서만 감사된다. 어떤 모듈에도 포함되지 않은 고아 프래그먼트는 일반 모듈처럼 단독 프로브된다.
- 프로브는 `--skipProjCfg`로 실행되므로 `config.nims`의 `staticRead("../../data/...")` 같은 상대 경로 전제가 있는 모듈은 판정 불가로 드러날 수 있다(정직한 R2 기록).
- `src/core` 밖(`src/cli`, `src/verification` 등)으로 확장하려면 `ScannedRoot` 정책과 기준선을 함께 확장한다.
- 기존 휴리스틱 쿼리(`src/gate/nimtry/purity_queries.nim`, `effect_queries.nim`)는 FROZEN 표면이며, 정책 PR 경로를 통해 이 오라클로 퇴출하는 것이 후속 과제다.
- `src/core/trusted/architecture_invariants.nim`의 컴파일 타임 procCount 래칫(≤ 952)은 `func` 전환 시 감소만 가능하다. 이 파일은 closure 멤버이므로 별도 회전 PR에서 재앵커한다.
- 현재 남은 R1 107건 중 105건은 `config/trusted_checker_closure.json` 멤버 파일(34개)에 있다. closure 멤버 변경은 closure pin 재앵커가 필요한 ROTATION PR 경로로만 가능하며, 새 테스트/문서를 동반할 수 없다.
- `src/core/trusted/effect_types.nim`은 `config/integrity.nims`의 Merkle 가드 대상이므로, `func` 전환 후 `data/expected_merkle_root.txt`를 `bin/merkle_hash`로 재앵커했다.

## 10. 관련 문서

- `docs/spec/proc_to_func_completed.md` — 과거 일괄 변환 파이프라인 기록(현 상태와 불일치 주의)
- `docs/spec/nim_effect_system_quirks.md` — Nim 효과 시스템 quirk
- `docs/spec/nimtry_policy.md`, `docs/spec/nimtry_transitive_proc_purity.md` — 기존 휴리스틱 정책
- `tests/unit/func_first_gate_test.nim`, `tests/fixtures/func_first/sample_module.nim` — 판정 코어·프로브 통합 테스트
