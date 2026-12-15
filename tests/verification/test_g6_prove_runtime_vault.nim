import std/os
import std/strutils

import verification/cert_vault_role

## G6 role-map test. `hydrateRunVault` in axiom_engine.nim consumes this
## mapping; the assertions here exercise the resolver, not that caller.

proc main() =
  echo "=== G6: runtime and reference vault role mapping ==="

  # 1. cvRuntimeCanonical resolves to the runtime product store.
  let runtimeDir = resolveCertificate(cvRuntimeCanonical)
  doAssert runtimeDir == "data" / "trusted" / "certificates",
    "cvRuntimeCanonical must resolve to data/trusted/certificates, got: " & runtimeDir

  # 2. cvCanonicalRead resolves to the reference/engineering store.
  let referenceDir = resolveCertificate(cvCanonicalRead)
  doAssert referenceDir == "src" / "verification" / "certificates",
    "cvCanonicalRead must resolve to src/verification/certificates, got: " & referenceDir

  # 3. The two paths are distinct — no overlap.
  doAssert not runtimeDir.startsWith(referenceDir) and
           not referenceDir.startsWith(runtimeDir),
    "Runtime and reference vault directories must not overlap"

  echo "G6 PASS: runtime and reference roles resolve to distinct contract paths"

when isMainModule:
  main()
