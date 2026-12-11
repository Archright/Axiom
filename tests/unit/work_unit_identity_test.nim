## Unit tests for the Phase 1a work-unit identity producers (#697).
##
## Covers AC4: absent/non-canonical input -> no identity; 64-hex closure
## accepted; contract/config confusion rejected by the type system;
## deterministic fingerprints; tree-derived source closure sensitivity.

import std/[json, os, osproc, strutils, times]
import core/crypto/hash_kernel
import core/types/results
import verification/obligation/identity
import verification/accounting/execution_context

var passed = 0
var failed = 0

template check(name: string, body: untyped) =
  block:
    try:
      body
      inc passed
      echo "  PASS: " & name
    except CatchableError:
      inc failed
      echo "  FAIL: " & name & " - " & getCurrentExceptionMsg()

proc must[T](r: Result[T, string]): T =
  if r.isErr:
    raise newException(ValueError, r.error)
  r.get()

proc git(repo, args: string): string =
  let (outp, code) = execCmdEx("git -C \"" & repo & "\" " & args)
  if code != 0:
    raise newException(ValueError, "git failed: " & args & ": " & outp)
  outp.strip()

proc initRepo(): string =
  let dir = getTempDir() / ("axiom_work_unit_identity_test_" &
    $getCurrentProcessId() & "_" & $epochTime().int)
  createDir(dir)
  discard git(dir, "init -q")
  discard git(dir, "config user.email test@example.com")
  discard git(dir, "config user.name test")
  dir

proc commit(repo, msg: string): string =
  discard git(repo, "add -A")
  discard git(repo, "commit -q -m " & msg)
  git(repo, "rev-parse HEAD^{tree}")

proc makeTool(leanVersion, depDigest: string): Result[ToolchainDigest, string] =
  canonicalToolchainDigest(
    sha256Hex("axiom-executable"),
    sha256Hex("axiom-source"),
    leanVersion,
    "4.13.3",
    sha256Hex("lake-binary"),
    "2.2.10",
    @[depDigest],
    sha256Hex("linux-amd64"),
    sha256Hex("evaluation-implementation"))

proc main() =
  echo "=== Work-unit identity typed inputs ==="

  let sourceHex = sha256Hex("source-closure")
  let toolHex = sha256Hex("toolchain")
  let contractHex = sha256Hex("contract")
  let configHex = sha256Hex("execution-config")

  let source = must(newSourceClosureDigest(sourceHex))
  let tool = must(newToolchainDigest(toolHex))
  let contract = must(newContractDigest(contractHex))
  let config = must(newExecutionConfigDigest(configHex))

  let first = makeWorkUnitIdentity(source, tool, contract, config)
  let second = makeWorkUnitIdentity(source, tool, contract, config)
  check "same typed inputs => identical fingerprint":
    doAssert string(first.fingerprint) == string(second.fingerprint)
  check "fingerprint is 64 lowercase hex":
    doAssert isCanonicalSha256Hex(string(first.fingerprint))

  check "source-closure change moves the fingerprint":
    let changed = makeWorkUnitIdentity(
      must(newSourceClosureDigest(sha256Hex("other-source"))),
      tool, contract, config)
    doAssert string(changed.fingerprint) != string(first.fingerprint)

  check "toolchain change moves the fingerprint":
    let changed = makeWorkUnitIdentity(
      source, must(newToolchainDigest(sha256Hex("other-toolchain"))),
      contract, config)
    doAssert string(changed.fingerprint) != string(first.fingerprint)

  check "contract change moves the fingerprint":
    let changed = makeWorkUnitIdentity(
      source, tool, must(newContractDigest(sha256Hex("other-contract"))), config)
    doAssert string(changed.fingerprint) != string(first.fingerprint)

  check "execution-config change moves the fingerprint":
    let changed = makeWorkUnitIdentity(
      source, tool, contract,
      must(newExecutionConfigDigest(sha256Hex("other-config"))))
    doAssert string(changed.fingerprint) != string(first.fingerprint)

  echo ""
  echo "=== Canonical digest validation ==="

  check "64 lowercase hex is accepted":
    doAssert newSourceClosureDigest(sourceHex).isOk()
  check "63 hex is rejected":
    doAssert newSourceClosureDigest(sourceHex[0 .. ^2]).isErr()
  check "uppercase hex is rejected":
    doAssert newSourceClosureDigest(sourceHex.toUpperAscii()).isErr()
  check "non-hex characters are rejected":
    doAssert newSourceClosureDigest(repeat('z', 64)).isErr()
  check "empty input is rejected":
    doAssert newSourceClosureDigest("").isErr()

  check "contract and execution-config are distinct types at compile time":
    static:
      const demo = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
      doAssert not compiles(block:
        let confused: ContractDigest = ExecutionConfigDigest(demo))
      doAssert not compiles(block:
        let confused: ExecutionConfigDigest = ContractDigest(demo))

  echo ""
  echo "=== Execution config determinism ==="

  let cfgA = computeExecutionConfigDigest(
    120_000, 1, "<execution>", @["--threads=1", "--json"])
  let cfgB = computeExecutionConfigDigest(
    120_000, 1, "<execution>", @["--json", "--threads=1"])
  let cfgC = computeExecutionConfigDigest(
    60_000, 1, "<execution>", @["--threads=1", "--json"])
  check "invocation parameter order is canonicalized":
    doAssert string(cfgA) == string(cfgB)
  check "timeout change moves the execution-config digest":
    doAssert string(cfgA) != string(cfgC)

  echo ""
  echo "=== Canonical toolchain digest ==="

  let toolA = must(makeTool("lean-4.33.0", sha256Hex("dependency-a")))
  let toolB = must(makeTool("lean-4.33.0", sha256Hex("dependency-a")))
  let toolC = must(makeTool("lean-4.34.0", sha256Hex("dependency-a")))
  let toolD = must(makeTool("lean-4.33.0", sha256Hex("dependency-b")))
  check "same measured inputs => identical toolchain digest":
    doAssert string(toolA) == string(toolB)
  check "lean version change moves the toolchain digest":
    doAssert string(toolA) != string(toolC)
  check "dependency change moves the toolchain digest":
    doAssert string(toolA) != string(toolD)
  check "unmeasured lean version fails closed":
    doAssert makeTool("", sha256Hex("dependency-a")).isErr()
  check "non-canonical dependency fails closed":
    doAssert makeTool("lean-4.33.0", "dependency-a").isErr()

  echo ""
  echo "=== Tree-derived source closure ==="

  let repo = initRepo()
  defer:
    try:
      removeDir(repo)
    except CatchableError:
      discard  # axiom:best-effort(temporary repository cleanup failure is non-fatal; test result already recorded)

  createDir(repo / "src")
  writeFile(repo / "src" / "b.nim", "const b* = 1\n")
  writeFile(repo / "src" / "a.nim", "import b\nconst a* = b + 1\n")

  let tree1 = commit(repo, "one")
  check "HEAD tree OID is 40-hex":
    doAssert must(captureHeadTreeOid(repo)).len == 40
  let subject = must(captureRunSubject(repo))
  check "run subject carries the canonical schema, commit and tree":
    doAssert subject{"schemaVersion"}.getStr("") == runSubjectSchema
    doAssert subject{"commit"}.getStr("") == git(repo, "rev-parse HEAD")
    doAssert subject{"tree"}.getStr("") == tree1
  check "non-git subject root fails closed":
    let noGit = getTempDir() / ("axiom_no_git_" &
      $getCurrentProcessId() & "_" & $epochTime().int)
    createDir(noGit)
    defer:
      try:
        removeDir(noGit)
      except CatchableError:
        discard  # axiom:best-effort(temporary directory cleanup failure is non-fatal)
    doAssert captureRunSubject(noGit).isErr
  let closure1 = must(captureSourceClosureDigest(repo, tree1, "src/a.nim"))
  let closure1Again = must(captureSourceClosureDigest(repo, tree1, "src/a.nim"))
  check "closure digest is 64 lowercase hex":
    doAssert isCanonicalSha256Hex(string(closure1))
  check "closure derivation is deterministic":
    doAssert string(closure1) == string(closure1Again)

  writeFile(repo / "src" / "b.nim", "const b* = 2\n")
  let tree2 = commit(repo, "two")
  let closure2 = must(captureSourceClosureDigest(repo, tree2, "src/a.nim"))
  check "dependency content change moves the closure":
    doAssert string(closure1) != string(closure2)

  writeFile(repo / "docs.txt", "unrelated documentation\n")
  let tree3 = commit(repo, "docs")
  let closure3 = must(captureSourceClosureDigest(repo, tree3, "src/a.nim"))
  check "unrelated file does not move the closure":
    doAssert string(closure2) == string(closure3)

  check "missing entry path fails closed":
    doAssert captureSourceClosureDigest(repo, tree3, "src/missing.nim").isErr()

  check "canonical composition is the ONE fingerprint formula":
    doAssert canonicalWorkUnitFingerprint(
      sourceHex, toolHex, contractHex, configHex) == string(first.fingerprint)
  check "non-canonical composition fails closed":
    doAssert canonicalWorkUnitFingerprint(
      "UPPER", toolHex, contractHex, configHex).len == 0

  writeFile(repo / "src" / "a.nim", "import b\nconst a* = b + 99\n")
  check "dirty tracked worktree yields no run identity":
    doAssert captureWorkUnitRunContext(repo).isErr
  check "dirty tracked worktree yields no run subject":
    doAssert captureRunSubject(repo).isErr

  echo ""
  echo "passed: " & $passed & ", failed: " & $failed
  if failed > 0:
    quit(1)

main()
