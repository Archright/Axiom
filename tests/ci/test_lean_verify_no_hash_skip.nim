## test_lean_verify_no_hash_skip.nim — Lean verification authority contract.
##
## Subject: `src/verification/lean_build_sandbox.nim verifyWithSandbox`.
##
## The former `.axiom/cache/lean_verify_hash.txt` fast path hashed only
## top-level and one-level-deep `*.lean` files of `proofs/`, excluded
## `lakefile.lean`, `lake-manifest.json`, `lean-toolchain`, `proof_witness.json`
## and the C shims, and had no toolchain binding. A hash equality therefore
## could not stand in for Lean verification (audit record:
## docs/evidence/per_shard_toolchain_scope_2026-12-24.md section 4).
##
## Pinned contract:
##   1. the partial proof hash cache is gone from the module source and from
##      the generated type registry (no computeProofsHash / loadProofsHashCache /
##      saveProofsHashCache / ProofsHashCachePath / lean_verify_hash);
##   2. a stale cache file cannot short-circuit verifyWithSandbox: with a fake
##      `lake` on PATH and a pre-seeded hash cache file, the fake lake is
##      actually invoked and its output is returned.

import std/[json, os, osproc, strutils, unittest]

import verification/lean_build_sandbox

const
  SandboxRel = "src/verification/lean_build_sandbox.nim"
  TypeRegistryRel = "src/generated/type_registry_metadata.json"
  RemovedSymbols = [
    "computeProofsHash", "loadProofsHashCache", "saveProofsHashCache",
    "ProofsHashCachePath", "lean_verify_hash", "Lean verify skipped",
  ]

proc repoRoot(): string =
  result = absolutePath(currentSourcePath())
  for _ in 0 ..< 3:
    result = result.parentDir()

proc writeExecutable(path, content: string) =
  writeFile(path, content)
  setFilePermissions(path, {fpUserRead, fpUserWrite, fpUserExec})

suite "lean verification authority: no proof-hash skip":
  test "sandbox source carries no partial hash cache path":
    let src = readFile(repoRoot() / SandboxRel)
    for sym in RemovedSymbols:
      check sym notin src
    check "proc verifyWithSandbox*" in src
    check "createSandboxWithUuid()" in src
    check "buildInSandbox(sandbox, timeout)" in src
    check "destroySandbox(sandbox)" in src

  test "generated type registry carries no removed hash-cache symbols":
    let entries = parseFile(repoRoot() / TypeRegistryRel)["entries"]
    var moduleNames: seq[string] = @[]
    for entry in entries:
      if entry{"module"}.getStr("") == SandboxRel:
        moduleNames.add(entry{"name"}.getStr(""))
    doAssert moduleNames.len > 0, "lean_build_sandbox.nim has no registry entries"
    for sym in RemovedSymbols[0 .. 2]:
      check sym notin moduleNames
    check "verifyWithSandbox" in moduleNames

  test "seeded hash cache does not skip the lake build (fake lake is invoked)":
    when defined(posix):
      let root = repoRoot()
      let tmpBase = getTempDir() / ("lean_no_hash_skip_" & $getCurrentProcessId())
      let stateDir = tmpBase / "state"
      let fakeBin = tmpBase / "bin"
      let proofsDir = stateDir / "proofs"
      let markerPath = tmpBase / "fake_lake_invoked.txt"
      let oldPath = getEnv("PATH")
      let oldState = getEnv("AXIOM_STATE_DIR")
      let oldCwd = getCurrentDir()
      try:
        removeDir(tmpBase)
        createDir(proofsDir)
        createDir(fakeBin)
        writeFile(proofsDir / "Sample.lean", "theorem sample : True := trivial\n")
        # The legacy cache path and a matching-looking value are planted on
        # purpose: verifyWithSandbox must ignore it and run the build.
        createDir(stateDir / ".axiom" / "cache")
        writeFile(stateDir / ".axiom" / "cache" / "lean_verify_hash.txt",
                  "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef")
        writeExecutable(fakeBin / "lake",
          "#!/bin/sh\n" &
          "if [ \"$1\" = \"build\" ] && [ -f \"Sample.lean\" ]; then\n" &
          "  echo fake_lake_build_ok > " & quoteShell(markerPath) & "\n" &
          "  echo \"fake lake build ok\"\n" &
          "  exit 0\n" &
          "fi\n" &
          "echo \"unexpected fake lake invocation: $*\" >&2\n" &
          "exit 7\n")
        putEnv("PATH", fakeBin & ":" & oldPath)
        putEnv("AXIOM_STATE_DIR", stateDir)
        setCurrentDir(tmpBase)
        let res = verifyWithSandbox(timeout = 30)
        check res.exitCode == 0
        check res.success == true
        check "fake lake build ok" in res.compilerOutput
        check "skipped" notin res.compilerOutput.toLowerAscii()
        check fileExists(markerPath)
        check readFile(markerPath).strip() == "fake_lake_build_ok"
      finally:
        setCurrentDir(oldCwd)
        putEnv("PATH", oldPath)
        if oldState.len == 0:
          delEnv("AXIOM_STATE_DIR")
        else:
          putEnv("AXIOM_STATE_DIR", oldState)
        removeDir(tmpBase)
