## DEBT#701: an observed increase must fail the required check.
##
## `quality_ratchet_gate` intentionally WARNs in dev builds and only FAILs in
## release mode. The required-check invocation builds it with `-d:release`, so
## this test is compiled with the same profile and exercises the real gate
## against a temporary checkout whose live count exceeds the baseline cap.
##
## The fixture must be a git checkout: the gate refuses a sidecar whose
## `measured_head_sha` cannot be tied to the judged HEAD.

import std/[json, os, osproc, strutils, unittest]
import gate/runners/quality_ratchet_gate

const SidecarRel = "data/nimtry_live_count.json"

proc git(root: string; args: string): (string, int) =
  execCmdEx("git -C " & quoteShell(root) & " " & args)

proc initGitRoot(root: string): string =
  createDir(root / "data")
  discard git(root, "init -q")
  discard git(root, "-c user.name=AxiomTest -c user.email=axiom@example.invalid commit --allow-empty -m init -q")
  let (output, exitCode) = git(root, "rev-parse HEAD")
  if exitCode != 0: ""
  else: output.strip

proc writeBaseline(root: string; declaredCap, activeCap: int) =
  writeFile(root / "data/debt_reduction_baseline.json", $(%*{
    "metrics": {
      "forwarding_stubs": 0,
      "isMainModule_in_core": 0,
      "nimtry_violation_count": declaredCap,
      "nimtry_active_violations": activeCap,
      "stale_generated_pbt_files": 0
    }
  }))
  writeFile(root / "data/nimtry_baseline.json", $(%*{
    "version": 2,
    "total_violations": 2
  }))

proc writeSidecar(root, head: string) =
  writeFile(root / SidecarRel, $(%*{
    "total_violations": 2,
    "error_violations": 2,
    "warning_violations": 0,
    "source_file_count": 1,
    "measured_head_sha": head,
    "generated_at": "2026-01-01T00:00:00Z"
  }))

suite "quality ratchet increase (DEBT#701)":
  let root = getTempDir() / ("axiom_quality_ratchet_increase_" & $getCurrentProcessId())

  setup:
    if dirExists(root): removeDir(root)
    createDir(root)
    let head = initGitRoot(root)
    writeBaseline(root, declaredCap = 10, activeCap = 1)
    writeSidecar(root, head)

  teardown:
    if dirExists(root): removeDir(root)

  test "observed active violation growth fails in release mode":
    check run(root) == 1

  test "a measurement at the cap still passes":
    writeBaseline(root, declaredCap = 10, activeCap = 2)
    check run(root) == 0
