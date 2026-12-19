## verify_executor_membership.nim -- TrustedExecutorSet membership checker
## (restores the deleted tools/ci/verify_executor_membership.sh contract as a
## Nim tool; DEBT#484 / issue #690).
##
## Issuance-time trust basis (ADR-0021 D7 / ADR-0025 Amendment B): a run head
## blob is admitted only when it is a member of the trusted executor set at
## <main-root>/config/executor_authority.json. The config path is NOT an
## argument: the set is always read from the main (default-branch) checkout
## root, so an untrusted PR head can never redefine membership.
##
## Usage:
##   verify_executor_membership <main-root> <blob-oid>
##
## Verdicts (exit code):
##   0 -- blob is a member of the trusted executor set
##   1 -- blob NOT a member (fail-closed denial; message names the set)
##   2 -- configuration/usage error: the trust basis cannot be established
##        (wrong argument count, missing main root, missing/unreadable/
##        unparsable set file, malformed blob OID or set entry) -- fail-closed
##
## Full-line `//` documentation comments are stripped before JSON parsing;
## anything still unparsable is a configuration error. The judgment is the
## shared pure predicate in core/trusted/trust_authority_spec (the same
## predicate the CLI issuance gate in src/cli/cert_cli.nim uses), so the
## standalone checker and the mint gate cannot drift.

import core/trusted/layer_declaration
axiomLayer "tools"
{.push raises: [CatchableError].}

import std/[os, strutils]
import core/trusted/trust_authority_spec

const
  Usage = "Usage: verify_executor_membership <main-root> <blob-oid>"

proc fail(code: int; message: string): int =
  echo message
  code

proc main(args: seq[string]): int =
  if args.len != 2:
    return fail(2, ExecutorMembershipPrefix & Usage)
  let mainRoot = args[0]
  let blob = args[1]
  if not dirExists(mainRoot):
    return fail(2, ExecutorMembershipPrefix & "main root '" & mainRoot &
      "' is not a directory")
  let setFile = mainRoot / ExecutorAuthorityConfigRel
  if not fileExists(setFile):
    return fail(2, ExecutorMembershipPrefix & "trusted-set file missing: " & setFile)
  var configText: string
  try:
    configText = readFile(setFile)
  except CatchableError as e:
    return fail(2, ExecutorMembershipPrefix & "trusted-set read failed: " &
      setFile & " (" & e.msg & ")")
  let verdict = executorMembershipFromText(configText, setFile, blob)
  fail(verdict.code, verdict.message)

when isMainModule:
  quit(main(commandLineParams()))
