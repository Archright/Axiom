import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}
## Typestate ↔ 카노니컬 문자열 변환
## CLI 레이어 의존 없음 — core 레이어에서 안전하게 사용 가능.
## ============================================================

# 카노니컬 문자열 → Typestate 체크 함수
const
  canonicalStateNames = ["unattempted", "in_progress", "verified", "counter_example",
                         "timed_out", "unverifiable", "blocked",
                         "vacuous_contradiction", "unknown"]
  terminalStateNames = ["verified", "counter_example", "timed_out", "unverifiable",
                        "blocked", "vacuous_contradiction", "unknown"]
  transitionRules: array[9, tuple[fromState: string, toStates: seq[string]]] = [
    (fromState: "unattempted", toStates: @["in_progress"]),
    (fromState: "in_progress", toStates: @["verified", "counter_example", "timed_out",
                                           "unverifiable", "blocked",
                                           "vacuous_contradiction"]),
    (fromState: "verified", toStates: @["unknown"]),
    (fromState: "counter_example", toStates: @["unattempted"]),
    (fromState: "timed_out", toStates: @["unattempted"]),
    (fromState: "unverifiable", toStates: @["unattempted"]),
    (fromState: "vacuous_contradiction", toStates: @["unattempted"]),
    (fromState: "blocked", toStates: @["unattempted"]),
    (fromState: "unknown", toStates: @["unattempted"]),
  ]
    ## Data-driven state and transition registry: new states or edges are added
    ## as registry rows instead of extending branching code.

func isTerminalState*(name: string): bool =
  name in terminalStateNames

func isVerifiedState*(name: string): bool =
  name == "verified"

# 카노니컬 문자열 검증
func isValidStateName*(name: string): bool =
  name in canonicalStateNames

# 전이 유효성 검증 (문자열 기반 — 레거시 코드 마이그레이션용)
func isValidTransition*(fromState, toState: string): bool =
  ## Returns true if the transition from fromState to toState is valid.
  ## Used by legacy code during migration period.
  for rule in transitionRules:
    if rule.fromState == fromState:
      return toState in rule.toStates
  false
