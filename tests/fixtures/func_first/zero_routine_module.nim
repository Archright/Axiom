## Fixture for func_first_gate_test — a module with zero `proc` and zero `func`
## routines. The probe must still include and compile-check it.

type ZeroRoutine* = object
  value*: int

const zeroRoutineDefault* = ZeroRoutine(value: 0)
