## Fixture for func_first_gate_test — raises contract classification.
## The compiler infers noSideEffects for all four routines; only the explicit
## `{.raises: [].}`/`{.raises: [ValueError].}` annotations are contracts.

proc pureRaisingProc*(x: int): int =
  if x > 0: x else: raise newException(ValueError, "negative")

func inferredRaisingFunc*(x: int): int =
  if x > 0: x else: raise newException(ValueError, "negative")

func explicitRaisingFunc*(x: int): int {.raises: [ValueError].} =
  if x > 0: x else: raise newException(ValueError, "negative")

func cleanFunc*(x: int): int =
  x + 1
