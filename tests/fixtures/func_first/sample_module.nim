## Fixture for func_first_gate_test — one compiler-proven pure `proc`, one
## impure `proc`, and one `func`.

proc pureAdd*(a, b: int): int =
  a + b

proc impureLog*(msg: string) =
  echo msg

func alreadyFunc*(x: int): int =
  x * 2
