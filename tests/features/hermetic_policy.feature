Feature: Hermetic Build Policy Verification
  Verifies the decoupled build and policy workflow: the host builds a binary
  and bin/hermetic_build verifies the hermetic build orchestration contract.

  Scenario: Supplied binary is not an executable subcommand
  Scenario: Old build-style invocation is rejected
  Scenario: Forbidden interpreter invocation is rejected
