## Gap 3 of #474 — the gate must cross-check the nimtry sidecar's own
## arithmetic instead of trusting the producer.
##
## nimtry_cli derives total/error/warning from one `violations` seq, so
## total == error + warning holds by construction *at the writer*. The sidecar
## is a plain gitignored file, so a hand-written or foreign payload lands on the
## consumer unverified; before this check a forged `{"total_violations": 0}`
## was accepted as a valid measurement. Every inconsistent payload must read as
## -1 (UNMEASURED), never as a count.
##
## Gap 2 of #474 — the same payload must name its subject. Counts alone are
## producible by any commit on any machine; `measured_head_sha` and
## `source_file_count` are what make the number this checkout's measurement.
## The binding suite below pins every rejection to -1 and therefore to the
## gate's non-zero exit: a test that only asserted the admitted path would
## prove nothing about fail-closed.

import std/[json, os, unittest]
import gate/runners/quality_ratchet_gate

const SidecarRel = "data/nimtry_live_count.json"
const TestHead = "abc1234def5678abc1234def5678abc1234def56"

proc writeSidecar(root, content: string) =
  createDir(root / "data")
  writeFile(root / SidecarRel, content)

proc consistent(total, errors, warnings: int;
                head = TestHead; extent = 1200): string =
  $(%*{"total_violations": total,
       "error_violations": errors,
       "warning_violations": warnings,
       "source_file_count": extent,
       "measured_head_sha": head,
       "generated_at": "2026-01-01T00:00:00Z"})

let
  testRoot = getTempDir() / ("axiom_sidecar_consistency_" & $getCurrentProcessId())

suite "nimtry sidecar consistency (Gap 3 of #474)":

  setup:
    if dirExists(testRoot): removeDir(testRoot)
    createDir(testRoot / "data")

  teardown:
    if dirExists(testRoot): removeDir(testRoot)

  test "a self-consistent payload is admitted as its total":
    writeSidecar(testRoot, consistent(4371, 368, 4003))
    check countNimtryActiveViolations(testRoot, TestHead) == 4371

  test "zero violations is admitted only when the parts are zero too":
    writeSidecar(testRoot, consistent(0, 0, 0))
    check countNimtryActiveViolations(testRoot, TestHead) == 0

  test "counts that do not sum are UNMEASURED, not a count":
    writeSidecar(testRoot, consistent(4370, 1, 1))
    check countNimtryActiveViolations(testRoot, TestHead) == -1

  test "parts missing entirely are UNMEASURED (the pre-fix forged zero)":
    writeSidecar(testRoot, """{"total_violations": 0}""")
    check countNimtryActiveViolations(testRoot, TestHead) == -1

  test "one part missing is UNMEASURED":
    writeSidecar(testRoot, """{"total_violations": 5, "error_violations": 5}""")
    check countNimtryActiveViolations(testRoot, TestHead) == -1

  test "non-integer parts are UNMEASURED":
    writeSidecar(testRoot, """{"total_violations": 5, "error_violations": "5", "warning_violations": 0}""")
    check countNimtryActiveViolations(testRoot, TestHead) == -1

  test "a non-object payload is UNMEASURED":
    writeSidecar(testRoot, """[1, 2, 3]""")
    check countNimtryActiveViolations(testRoot, TestHead) == -1

  test "a negative total is UNMEASURED":
    writeSidecar(testRoot, consistent(-1, -2, 1))
    check countNimtryActiveViolations(testRoot, TestHead) == -1

  test "torn or invalid JSON is UNMEASURED":
    writeSidecar(testRoot, """{"total_violations": 4370, "error_viol""")
    check countNimtryActiveViolations(testRoot, TestHead) == -1

  test "an absent sidecar is UNMEASURED (unchanged fail-closed contract)":
    check countNimtryActiveViolations(testRoot) == -1

suite "nimtry sidecar subject binding (Gap 2 of #474)":

  setup:
    if dirExists(testRoot): removeDir(testRoot)
    createDir(testRoot / "data")

  teardown:
    if dirExists(testRoot): removeDir(testRoot)

  test "a payload measured at another commit is UNMEASURED":
    writeSidecar(testRoot, consistent(4371, 368, 4003,
      head = "0000000000000000000000000000000000000000"))
    check countNimtryActiveViolations(testRoot, TestHead) == -1

  test "a payload with no measured_head_sha is UNMEASURED":
    writeSidecar(testRoot, """{"total_violations": 1, "error_violations": 1,
                               "warning_violations": 0, "source_file_count": 10}""")
    check countNimtryActiveViolations(testRoot, TestHead) == -1

  test "a payload with an empty measured_head_sha is UNMEASURED":
    writeSidecar(testRoot, consistent(1, 1, 0, head = ""))
    check countNimtryActiveViolations(testRoot, TestHead) == -1

  test "a non-string measured_head_sha is UNMEASURED":
    writeSidecar(testRoot, """{"total_violations": 1, "error_violations": 1,
                               "warning_violations": 0, "source_file_count": 10,
                               "measured_head_sha": 12345}""")
    check countNimtryActiveViolations(testRoot, TestHead) == -1

  test "a payload with no source_file_count is UNMEASURED":
    writeSidecar(testRoot, """{"total_violations": 1, "error_violations": 1,
                               "warning_violations": 0,
                               "measured_head_sha": "abc1234def5678abc1234def5678abc1234def56"}""")
    check countNimtryActiveViolations(testRoot, TestHead) == -1

  test "a zero-yield extent is UNMEASURED, not a clean tree":
    writeSidecar(testRoot, consistent(0, 0, 0, extent = 0))
    check countNimtryActiveViolations(testRoot, TestHead) == -1

  test "a negative extent is UNMEASURED":
    writeSidecar(testRoot, consistent(0, 0, 0, extent = -1))
    check countNimtryActiveViolations(testRoot, TestHead) == -1

  test "an unassertable subject fails closed when the gate derives no HEAD":
    # testRoot is a temp directory, not a checkout: headShaAt returns "".
    # "cannot tell" must not be read as "matches".
    writeSidecar(testRoot, consistent(4371, 368, 4003))
    check countNimtryActiveViolations(testRoot) == -1