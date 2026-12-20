Feature: Run Gate Single Control Plane
  bin/run-gate dispatches nim check and nimtry without Python or shell evaluation.

  Scenario: bin/run-gate executes without Python or shell eval
    Given a valid Nim source file
    When it is passed to bin/run-gate via stdin JSON
    Then the process exits 0 and no Python process is spawned
