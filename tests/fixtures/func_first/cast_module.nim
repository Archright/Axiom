## Fixture for func_first_gate_test — a proc whose purity is produced by
## `{.cast(noSideEffect).}`. The oracle must not convert/launder it into R1;
## R4 reports the unapproved cast separately.

proc castedPureProc*(x: int): int =
  {.cast(noSideEffect).}:
    result = x
