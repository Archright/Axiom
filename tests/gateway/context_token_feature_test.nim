## Context Token Feature Test.
## See tests/features/gate_hook.feature for the specification.
##
## Verifies the fail-closed short-circuit predicate on the commit gate path:
## gate execution may be skipped ONLY when all five documented conditions hold,
## and every other state must fall through to a full gate run.
##
## The predicate is pure string and integer comparison, so the fixtures below use
## unambiguous non-hex stand-ins for tree ids. That is deliberate: a literal
## 40-character hex value in this repository reads as a leaked credential to the
## publication secret scan, and such a finding binds to the commit that
## introduced it.

import std/[json, unittest]
import gate/runners/gate_hook

const currentTreeToken = "fixture-tree-current"

proc receiptJson(treeHash: string; failedCount: int): string =
  $(%*{"treeHash": treeHash, "failedCount": failedCount})

suite "Context Token — fail-closed short-circuit":
  test "all five conditions hold -> short-circuit":
    ## Given a token, a matching staged tree and a clean receipt for that tree
    ## When the predicate is evaluated
    ## Then it permits skipping the gate run
    check decideContextToken(currentTreeToken, currentTreeToken,
                             receiptJson(currentTreeToken, 0), true) == ctdShortCircuit

  test "no context token -> run gates":
    ## Given no token was exported by the parent pipeline
    check decideContextToken("", currentTreeToken,
                             receiptJson(currentTreeToken, 0), true) == ctdNoToken

  test "freshness unverifiable -> run gates":
    ## Given git write-tree produced nothing to compare against
    check decideContextToken(currentTreeToken, "",
                             receiptJson(currentTreeToken, 0), true) == ctdFreshnessUnverifiable

  test "token does not match the staged tree -> run gates":
    ## Given the staged index moved after the token was minted
    check decideContextToken(currentTreeToken, "fixture-tree-next",
                             receiptJson(currentTreeToken, 0), true) == ctdStale

  test "stale receipt with a changed tree -> run gates":
    ## The negative case: the receipt records an older tree than the one now
    ## staged, so the gate set must run again rather than trust the receipt.
    check decideContextToken(currentTreeToken, currentTreeToken,
                             receiptJson("fixture-tree-older", 0), true) == ctdReceiptInvalid

  test "receipt absent -> run gates":
    check decideContextToken(currentTreeToken, currentTreeToken, "", false) == ctdNoReceipt

  test "receipt is not valid JSON -> run gates":
    check decideContextToken(currentTreeToken, currentTreeToken,
                             "{ this is not json", true) == ctdReceiptInvalid

  test "receipt is a JSON array, not an object -> run gates":
    check decideContextToken(currentTreeToken, currentTreeToken,
                             "[1, 2, 3]", true) == ctdReceiptInvalid

  test "receipt records a failed run -> run gates":
    check decideContextToken(currentTreeToken, currentTreeToken,
                             receiptJson(currentTreeToken, 2), true) == ctdReceiptInvalid