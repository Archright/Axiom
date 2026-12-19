## Fixture for func_first_gate_test — a zero-`proc` module with a broken
## import. The probe must fail and surface R2 oracle_unjudgeable.

import tree_sitter/does_not_exist

type Broken* = object
  x*: int
