import core/trusted/layer_declaration
axiomLayer "tools"

import std/[json, os, osproc, strutils]

## serde_isf64_acceptance.nim — two-cold-run acceptance harness for the
## closed external replay claim lane. It runs the read-only preflight once and
## the claim projection twice in separate scratch/state roots, then asserts
## byte-identical claim output and the derived clDisproved boundary.
##
## Exit 0 = PASS; 1 = FAIL; 2 = harness/argument error.

proc runCapture(command: string): tuple[output: string, code: int] =
  try:
    let r = execCmdEx(command, options = {poStdErrToStdOut, poUsePath})
    (r.output, r.exitCode)
  except CatchableError as e:
    (e.msg, -1)

proc requireArg(args: seq[string]; name: string): string =
  for i in 0 ..< args.len - 1:
    if args[i] == name:
      return args[i + 1]
  ""

proc main(): int =
  var args: seq[string]
  for i in 1 .. paramCount():
    args.add(paramStr(i))
  let preflight = requireArg(args, "--preflight")
  let claim = requireArg(args, "--claim")
  let subject = requireArg(args, "--subject")
  let work = requireArg(args, "--work")
  if preflight.len == 0 or claim.len == 0 or subject.len == 0 or work.len == 0:
    stderr.writeLine("--preflight --claim --subject --work are required")
    return 2

  createDir(work)
  let state = work / "state"
  createDir(state / "data")
  let lockSource = requireArg(args, "--lock")
  if lockSource.len > 0:
    copyFile(lockSource, state / "data" / "verification_scope.lock")

  let pre = runCapture(
    quoteShell(preflight) & " --subject " & quoteShell(subject) &
    " --state-root " & quoteShell(state) & " --json")
  if pre.code != 0:
    stderr.writeLine("preflight FAIL: " & pre.output)
    return 1
  try:
    if parseJson(pre.output){"status"}.getStr("") != "PASS":
      stderr.writeLine("preflight not PASS: " & pre.output)
      return 1
  except CatchableError:
    stderr.writeLine("preflight output is not JSON: " & pre.output)
    return 1

  let outA = work / "claim_a.json"
  let outB = work / "claim_b.json"
  let a = runCapture(
    "CARGO_NET_OFFLINE=true " & quoteShell(claim) &
    " --subject " & quoteShell(subject) &
    " --state-root " & quoteShell(work / "state_a") &
    " --scratch " & quoteShell(work / "scratch_a") &
    " --out " & quoteShell(outA))
  let b = runCapture(
    "CARGO_NET_OFFLINE=true " & quoteShell(claim) &
    " --subject " & quoteShell(subject) &
    " --state-root " & quoteShell(work / "state_b") &
    " --scratch " & quoteShell(work / "scratch_b") &
    " --out " & quoteShell(outB))
  if a.code != 0 or b.code != 0:
    stderr.writeLine("claim run failed: A=" & $a.code & " B=" & $b.code)
    stderr.writeLine(a.output & b.output)
    return 1

  let textA = readFile(outA)
  let textB = readFile(outB)
  if textA != textB:
    stderr.writeLine("DETERMINISM_MISMATCH: two cold runs differ")
    return 1

  let node = parseJson(textA)
  if node{"claim"}{"outcome"}.getStr("") != "clDisproved" or
      node{"projection"}{"outcome"}.getStr("") != "clDisproved" or
      node{"claim"}{"solverEvidence"}.getBool(true) or
      not node{"claim"}{"replayability"}.getBool(false):
    stderr.writeLine("boundary assertion failed: " & $node{"claim"})
    return 1

  echo "PASS: preflight PASS; two cold runs byte-identical; " &
    "claim/projection clDisproved; solverEvidence=false; replayability=true"
  0

when isMainModule:
  quit(main())
