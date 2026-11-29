Feature: Context Token — fail-closed short-circuit on the commit gate path
  As the Gate Infrastructure,
  I want to skip gate execution only when a fresh passing receipt exists for the staged tree,
  So that a repeated run cannot trust a receipt that no longer describes what is staged.

  Scenario: a valid fresh receipt permits the short-circuit
    Given a context token that matches the current staged tree
    And a gate receipt that records that tree with no failures
    When I run the gate hook in pre-commit mode
    Then the gate hook short-circuits without running the gates

  Scenario: a stale gate receipt forces a full gate run
    Given a context token that was minted for an older staged tree
    And a gate receipt that records that older tree with no failures
    When I run the gate hook in pre-commit mode
    Then the gates run in full instead of short-circuiting

  Scenario: a receipt from a failed run forces a full gate run
    Given a context token that matches the current staged tree
    And a gate receipt that records a non-zero failure count for that tree
    When I run the gate hook in pre-commit mode
    Then the gates run in full instead of short-circuiting