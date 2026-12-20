Feature: Sync Metadata Per-Commit State
  Contract: deterministic payload computation and TTL checks.

  Scenario: computePayload produces deterministic output
  Scenario: current timestamp passes the TTL check
  Scenario: old timestamp fails the TTL check
  Scenario: timestamp exactly at the boundary passes the TTL check
  Scenario: timestamp just past the boundary fails the TTL check
