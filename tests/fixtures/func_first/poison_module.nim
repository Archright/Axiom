## Fixture for func_first_gate_test — an intentional `{.error.}` poison stub
## (negative compilation contract) next to a normal pure proc.

proc poisonStub*() {.error: "func_first fixture poison stub must not compile".} = discard

proc normalPure*(x: int): int =
  x + 1
