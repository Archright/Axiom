## Fixture for func_first_gate_test — a module with zero `proc` candidates.
## The gate must still compile-probe it (it must not be skipped silently).

type ZeroProc* = object
  value*: int

func zeroProcFunc*(x: int): int =
  x
