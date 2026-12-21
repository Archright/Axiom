import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}
## Typestate FSM for Proof Status
## ============================================================
## 미정의 전이는 타입 불일치로 컴파일 에러.
## case 문, Result[_, UnreachableTransition], 72개 패턴 매칭 불필요.
## ============================================================

type
  AxProofUnattempted* = distinct string
    ## 미시도 — 증명 시작 전 초기 상태

  AxProofInProgress* = distinct string
    ## 증명 진행 중 — Lean 커널에 요청 전달됨

  AxProofVerified* = distinct string
    ## Lean 커널 검증 완료 (Hard Truth)

  AxProofCounterEx* = distinct string
    ## 반례 발견 (SAT)

  AxProofTimedOut* = distinct string
    ## 타임아웃

  AxProofUnverifiable* = distinct string
    ## 검증 불가 (구조적 한계)

  AxProofBlocked* = distinct string
    ## 차단됨 (의존성 누락 등)

  AxProofVacuous* = distinct string
    ## 공허 모순

  AxProofUnknown* = distinct string
    ## 알 수 없음 (demote/reverify 대상)

# ─────────────────────────────────────────────────────────────
# 생성자 — 유일한 진입점
# ─────────────────────────────────────────────────────────────

func beginProof*(): AxProofUnattempted {.inline.} =
  AxProofUnattempted("")

# ─────────────────────────────────────────────────────────────
# 합법적 전이 함수 — 미정의 전이는 컴파일 에러
# ─────────────────────────────────────────────────────────────

# Unattempted → InProgress (증명 시작)
func start*(s: AxProofUnattempted): AxProofInProgress {.inline.} =
  AxProofInProgress(string(s))

# InProgress → Verified (성공)
func succeed*(s: AxProofInProgress): AxProofVerified {.inline.} =
  AxProofVerified(string(s))

# InProgress → CounterExample (반례 발견)
func counterExample*(s: AxProofInProgress): AxProofCounterEx {.inline.} =
  AxProofCounterEx(string(s))

# InProgress → TimedOut
func timeout*(s: AxProofInProgress): AxProofTimedOut {.inline.} =
  AxProofTimedOut(string(s))

# InProgress → Unverifiable (구조적 한계)
func unverifiable*(s: AxProofInProgress): AxProofUnverifiable {.inline.} =
  AxProofUnverifiable(string(s))

# InProgress → Blocked (의존성 누락)
func markBlocked*(s: AxProofInProgress): AxProofBlocked {.inline.} =
  AxProofBlocked(string(s))

# InProgress → Vacuous (공허 모순)
func vacuous*(s: AxProofInProgress): AxProofVacuous {.inline.} =
  AxProofVacuous(string(s))

# 실패 상태 → Unattempted (재시도)
func retry*(s: AxProofTimedOut): AxProofUnattempted {.inline.} =
  AxProofUnattempted("")

func retry*(s: AxProofCounterEx): AxProofUnattempted {.inline.} =
  AxProofUnattempted("")

func retry*(s: AxProofUnverifiable): AxProofUnattempted {.inline.} =
  AxProofUnattempted("")

func retry*(s: AxProofVacuous): AxProofUnattempted {.inline.} =
  AxProofUnattempted("")

# Blocked → Unattempted (해제)
func unblock*(s: AxProofBlocked): AxProofUnattempted {.inline.} =
  AxProofUnattempted("")

# Verified → Unknown (pseudo_verified demote)
func demote*(s: AxProofVerified): AxProofUnknown {.inline.} =
  AxProofUnknown("")

# Unknown → Unattempted (재검증)
func reverify*(s: AxProofUnknown): AxProofUnattempted {.inline.} =
  AxProofUnattempted("")

# ─────────────────────────────────────────────────────────────
# 검증 함수
# ─────────────────────────────────────────────────────────────

func isTerminal*[T: AxProofVerified | AxProofCounterEx | AxProofTimedOut |
    AxProofUnverifiable | AxProofBlocked | AxProofVacuous | AxProofUnknown |
    AxProofUnattempted | AxProofInProgress](s: T): bool {.inline.} =
  when T is AxProofVerified or T is AxProofCounterEx or T is AxProofTimedOut or
      T is AxProofUnverifiable or T is AxProofBlocked or T is AxProofVacuous or
      T is AxProofUnknown:
    true
  else:
    false

func isVerified*[T: AxProofVerified | AxProofUnattempted | AxProofInProgress |
    AxProofCounterEx | AxProofTimedOut | AxProofUnverifiable | AxProofBlocked |
    AxProofVacuous | AxProofUnknown](s: T): bool {.inline.} =
  when T is AxProofVerified: true
  else: false

# ---------------------------------------------------------------------------
# Canonical serialization (memory-layout independent)
# ---------------------------------------------------------------------------

func stateName*[T: AxProofUnattempted | AxProofInProgress | AxProofVerified |
    AxProofCounterEx | AxProofTimedOut | AxProofUnverifiable | AxProofBlocked |
    AxProofVacuous | AxProofUnknown](s: T): string {.inline.} =
  when T is AxProofUnattempted: "unattempted"
  elif T is AxProofInProgress: "in_progress"
  elif T is AxProofVerified: "verified"
  elif T is AxProofCounterEx: "counter_example"
  elif T is AxProofTimedOut: "timed_out"
  elif T is AxProofUnverifiable: "unverifiable"
  elif T is AxProofBlocked: "blocked"
  elif T is AxProofVacuous: "vacuous_contradiction"
  else: "unknown"

# ---------------------------------------------------------------------------
# Transition names (audit log; internal)
# ---------------------------------------------------------------------------

func transitionName(src: AxProofUnattempted, dst: AxProofInProgress): string = "start"
func transitionName(src: AxProofInProgress, dst: AxProofVerified): string = "succeed"
func transitionName(src: AxProofInProgress, dst: AxProofCounterEx): string = "counter_example"
func transitionName(src: AxProofInProgress, dst: AxProofTimedOut): string = "timeout"
func transitionName(src: AxProofInProgress, dst: AxProofUnverifiable): string = "unverifiable"
func transitionName(src: AxProofInProgress, dst: AxProofBlocked): string = "markBlocked"
func transitionName(src: AxProofInProgress, dst: AxProofVacuous): string = "vacuous"
func transitionName(src: AxProofTimedOut, dst: AxProofUnattempted): string = "retry"
func transitionName(src: AxProofCounterEx, dst: AxProofUnattempted): string = "retry"
func transitionName(src: AxProofUnverifiable, dst: AxProofUnattempted): string = "retry"
func transitionName(src: AxProofVacuous, dst: AxProofUnattempted): string = "retry"
func transitionName(src: AxProofBlocked, dst: AxProofUnattempted): string = "unblock"
func transitionName(src: AxProofVerified, dst: AxProofUnknown): string = "demote"
func transitionName(src: AxProofUnknown, dst: AxProofUnattempted): string = "reverify"
