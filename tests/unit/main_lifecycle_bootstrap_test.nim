import std/unittest

import cli/main
import core/gateway/gateway_main

suite "runMain lifecycle bootstrap":
  test "runMain registers the documented runtime hooks":
    runMain(@["--version"])
    check z3PersistentProverHook != nil
    check evidenceWriterHook != nil
