import core/trusted/layer_declaration
axiomLayer "tools"
{.push raises: [CatchableError].}

## Axiom standalone Evidence Bundle v2 verifier distribution bundle
## (B2, docs/spec/evidence_bundle_v2.md section 12).
##
## A bare verifier binary cannot run the kernel leg on a foreign machine: the
## kernel leg re-checks the pinned Lean toolchain file and the z3 checksum
## policy against the verifier root (`AXIOM_ROOT`). This bundle ships the
## binary together with that runtime/policy/toolchain boundary, unmodified,
## and binds every member by sha256 in a closed manifest + SHA256SUMS.
##
## Boundaries carried (unmodified bytes, sha256-bound in the manifest and
## classified under runtime / policy / toolchain):
##   .axiom_root                                          -> runtime   (root anchor)
##   proofs/lean-toolchain                                -> toolchain (kernel leg pin)
##   data/policy/z3_binary_checksums.json                 -> policy    (kernel leg z3 policy)
##   data/verification_scope.lock                         -> policy    (scope digest input)
##   config/runtime/axiom.runtime-contract.json           -> runtime   (version-bound contract)
##   config/policy/merge_admission.json                   -> policy    (capsule D5 policyScope bytes)
##   config/policy/trust_surface_manifest.json            -> policy    (trust surface policy)
##   config/policy/epoch_manifest.json                    -> policy    (policyDigest input)
##   config/policy/landing_required_gateway_tests.json    -> policy    (policyDigest input)
##   config/decision_binding.waiver.json                  -> policy    (policyDigest input)
##   config/trusted_checker_closure.json                  -> policy    (policyDigest input)
##   config/trusted_writer_set.json                       -> policy    (policyDigest input)
## Files keep their repo-relative paths inside the tar so `AXIOM_ROOT=<extract>`
## resolves `.axiom_root`, `proofs/lean-toolchain`, `data/policy/...` and
## `config/...` exactly as a checkout does; the manifest `boundaries` object
## records the runtime/policy/toolchain classification of every member.
##
## `export` reads these roots through `resolveRepoRoot()`: the toolchain/policy
## measurement (`buildToolchain`/`buildPolicy`) and the subject tree blob are
## resolved from `AXIOM_ROOT` (or `.axiom_root` discovery). The kit therefore
## carries the root anchor and the policy-digest inputs the exporter digests,
## not only the kernel-leg files.
##
## Usage:
##   evidence-verify-bundle assemble --repo-root <dir> --binary <evidence-verify>
##       --expected-binary-sha256 <64hex> --version <vX.Y.Z>
##       --source-commit <40hex> --build-sha <40hex> --out-dir <dir>
##   evidence-verify-bundle verify --dir <asset-dir> --extract-to <dir>
##       [--expect-version <vX.Y.Z>] [--expect-source-commit <40hex>]
##       [--expect-build-sha <40hex>] [--repo-root <dir>]

import std/[algorithm, json, os, osproc, sequtils, strutils, tables]
import core/axiom_pragmas
import core/crypto/hash_kernel
import core/results as results
export results

const
  SchemaVersion = "axiom.evidence-verify-bundle.manifest.v1"
  Product = "axiom-evidence-verify"
  Platform = "linux-x86_64"
  SourceRepository = "Archright/Axiom"
  BinaryName = "evidence-verify"
  ## Repo-relative runtime/policy/toolchain files that travel with the
  ## binary. Their relative paths are preserved so `AXIOM_ROOT=<extracted>`
  ## resolves exactly as a checkout does.
  RuntimeFiles* = [
    (".axiom_root", "runtime"),
    ("proofs/lean-toolchain", "toolchain"),
    ("data/policy/z3_binary_checksums.json", "policy"),
    ("data/verification_scope.lock", "policy"),
    ("config/runtime/axiom.runtime-contract.json", "runtime"),
    ("config/policy/merge_admission.json", "policy"),
    ("config/policy/trust_surface_manifest.json", "policy"),
    ("config/policy/epoch_manifest.json", "policy"),
    ("config/policy/landing_required_gateway_tests.json", "policy"),
    ("config/decision_binding.waiver.json", "policy"),
    ("config/trusted_checker_closure.json", "policy"),
    ("config/trusted_writer_set.json", "policy"),
  ]

type
  Manifest = object
    schemaVersion: string
    product: string
    version: string
    tag: string
    platform: string
    sourceRepository: string
    sourceCommit: string
    buildSha: string
    binarySha256: string
    bundlePath: string
    bundleSha256: string
    runtimeFiles: JsonNode

func evBundleVersionTagValid*(t: string): bool {.raises: [].} =
  if t.len < 6 or t[0] != 'v': return false
  var dots = 0
  var digits = 0
  for i in 1 ..< t.len:
    let ch = t[i]
    if ch == '.':
      inc dots
      if digits == 0: return false
      digits = 0
    elif ch in {'0'..'9'}:
      inc digits
    else:
      return false
  if digits == 0: return false
  dots == 2

func evBundleHexLower*(s: string; n: int): bool {.raises: [].} =
  if s.len != n: return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f'}: return false
  true

func evBundleTopDir*(tag: string): string {.raises: [].} =
  "axiom-evidence-verify-" & tag & "-" & Platform

func evBundleTarName*(tag: string): string {.raises: [].} =
  "axiom-evidence-verify-" & tag & "-" & Platform & ".tar.gz"

proc fail(msg: string) {.noreturn.} =
  stderr.writeLine("evbundle: " & msg)
  quit(1)

proc usage(msg: string) {.noreturn.} =
  stderr.writeLine("evbundle: " & msg & "\n" &
    "Usage:\n" &
    "  evidence-verify-bundle assemble --repo-root <dir> --binary <file>\n" &
    "      --expected-binary-sha256 <64hex> --version <vX.Y.Z>\n" &
    "      --source-commit <40hex> --build-sha <40hex> --out-dir <dir>\n" &
    "  evidence-verify-bundle verify --dir <asset-dir> --extract-to <dir>\n" &
    "      [--expect-version <vX.Y.Z>] [--expect-source-commit <40hex>]\n" &
    "      [--expect-build-sha <40hex>] [--repo-root <dir>]")
  quit(2)

proc fileSha256*(path: string): string {.raises: [CatchableError].} =
  sha256Hex(readFile(path))

proc parseArgs(argv: seq[string]): tuple[sub: string; flags: Table[string, string]] {.
    raises: [CatchableError].} =
  if argv.len == 0: usage("missing subcommand")
  result.sub = argv[0]
  var i = 1
  while i < argv.len:
    let a = argv[i]
    if not a.startsWith("--"): usage("unexpected positional argument '" & a & "'")
    let key = a[2 .. ^1]
    if key.len == 0: usage("empty flag")
    if i + 1 >= argv.len: usage("flag --" & key & " requires a value")
    result.flags[key] = argv[i + 1]
    inc i, 2

proc runCmd(cmd: string): tuple[output: string; exitCode: int] {.raises: [CatchableError].} =
  ## Deterministic shell invocation owned by this tool (never a caller pipe):
  ## execCmdEx keeps stdout, stderr and the exit code of the exact child.
  let (outp, code) = execCmdEx(cmd, options = {poStdErrToStdOut})
  (output: outp, exitCode: code)

proc mustRun(cmd, what: string): string {.raises: [CatchableError].} =
  let r = runCmd(cmd)
  if r.exitCode != 0:
    fail(what & " failed (exit " & $r.exitCode & "): " & r.output)
  r.output

func runtimeDigest*(entries: seq[tuple[path, sha256: string]]): string {.raises: [].} =
  ## Order-independent canonical digest of the runtime boundary set.
  var rows: seq[string] = @[]
  for e in entries:
    rows.add(e.path & ":" & e.sha256)
  rows.sort()
  sha256Hex(rows.join("\n"))

func boundaryOf*(path: string): string {.raises: [].} =
  for row in RuntimeFiles:
    if row[0] == path:
      return row[1]
  ""

proc assemble(argv: seq[string]) =
  let args = parseArgs(argv)
  let repoRoot = args.flags.getOrDefault("repo-root")
  let binary = args.flags.getOrDefault("binary")
  let expectedBin = args.flags.getOrDefault("expected-binary-sha256")
  let versionRaw = args.flags.getOrDefault("version")
  let sourceCommit = args.flags.getOrDefault("source-commit")
  let buildSha = args.flags.getOrDefault("build-sha")
  let outDir = args.flags.getOrDefault("out-dir")
  if repoRoot.len == 0 or not dirExists(repoRoot): fail("--repo-root must be an existing directory")
  if binary.len == 0 or not fileExists(binary): fail("--binary must be an existing file")
  if not evBundleHexLower(expectedBin, 64): fail("--expected-binary-sha256 must be 64-hex lowercase")
  if not evBundleHexLower(sourceCommit, 40): fail("--source-commit must be 40-hex lowercase")
  if not evBundleHexLower(buildSha, 40): fail("--build-sha must be 40-hex lowercase")
  if outDir.len == 0: fail("--out-dir is required")
  var tag = versionRaw.strip()
  if not tag.startsWith("v"): tag = "v" & tag
  if not evBundleVersionTagValid(tag): fail("--version must be vX.Y.Z")
  let ver = tag[1 .. ^1]
  # Contract/release binding: the shipped runtime contract must carry the same
  # version as the verifier bundle tag (fail-closed when they drift).
  let rcDoc = parseJson(readFile(repoRoot / "config/runtime/axiom.runtime-contract.json"))
  if rcDoc.getOrDefault("schemaVersion").getStr() != "axiom.runtime-contract.v1":
    fail("runtime contract schemaVersion != axiom.runtime-contract.v1")
  if rcDoc.getOrDefault("axiomVersion").getStr() != ver:
    fail("runtime contract axiomVersion '" & rcDoc.getOrDefault("axiomVersion").getStr() &
      "' != bundle version '" & ver & "' (contract/release binding broken)")
  let actualBin = fileSha256(binary)
  if actualBin != expectedBin:
    fail("binary sha256 '" & actualBin & "' != expected '" & expectedBin & "'")

  var runtime: seq[tuple[path, sha256: string]] = @[]
  for row in RuntimeFiles:
    let rel = row[0]
    let p = repoRoot / rel
    if not fileExists(p): fail("runtime boundary file missing: " & rel)
    runtime.add((rel, fileSha256(p)))

  let topDir = evBundleTopDir(tag)
  let tarName = evBundleTarName(tag)
  let work = getTempDir() / ("evbundle-" & $getCurrentProcessId())
  if dirExists(work): removeDir(work)
  createDir(work / "stage" / topDir)

  proc stage(stageRoot: string) =
    let root = stageRoot / topDir
    createDir(root)
    copyFile(binary, root / BinaryName)
    setFilePermissions(root / BinaryName, {fpUserRead, fpUserWrite, fpUserExec,
      fpGroupRead, fpGroupExec, fpOthersRead, fpOthersExec})
    for row in RuntimeFiles:
      let rel = row[0]
      let parent = rel.parentDir()
      if parent.len > 0:
        createDir(root / parent)
      copyFile(repoRoot / rel, root / rel)
    var rfArr = newJArray()
    for e in runtime:
      rfArr.add(%*{"path": e.path, "sha256": e.sha256, "boundary": boundaryOf(e.path)})
    var boundaries = newJObject()
    for group in ["runtime", "policy", "toolchain"]:
      var arr = newJArray()
      for e in runtime:
        if boundaryOf(e.path) == group: arr.add(%e.path)
      boundaries[group] = arr
    var manifest = newJObject()
    manifest["schemaVersion"] = %SchemaVersion
    manifest["product"] = %Product
    manifest["version"] = %ver
    manifest["tag"] = %tag
    manifest["platform"] = %Platform
    manifest["sourceRepository"] = %SourceRepository
    manifest["sourceCommit"] = %sourceCommit
    manifest["buildSha"] = %buildSha
    manifest["binarySha256"] = %expectedBin
    manifest["bundlePath"] = %tarName
    manifest["runtimeFiles"] = rfArr
    manifest["boundaries"] = boundaries
    manifest["runtimeDigest"] = %runtimeDigest(runtime)
    writeFile(root / "manifest.json", manifest.pretty() & "\n")

  stage(work / "stage-a")
  let tarArgs = "tar --sort=name --owner=0 --group=0 --numeric-owner --mtime='@0' --format=gnu"
  discard mustRun(tarArgs & " -cf '" & work / "plain-a.tar' -C '" & work / "stage-a' '" & topDir & "'", "tar")
  discard mustRun("gzip -n -9 -f '" & work / "plain-a.tar'", "gzip")
  stage(work / "stage-b")
  discard mustRun(tarArgs & " -cf '" & work / "plain-b.tar' -C '" & work / "stage-b' '" & topDir & "'", "tar")
  discard mustRun("gzip -n -9 -f '" & work / "plain-b.tar'", "gzip")
  if readFile(work / "plain-a.tar.gz") != readFile(work / "plain-b.tar.gz"):
    fail("determinism self-check: two assemblies differ byte-wise")

  let bundleSha = fileSha256(work / "plain-a.tar.gz")
  createDir(outDir)
  copyFile(work / "plain-a.tar.gz", outDir / tarName)
  # manifest.json bytes inside the tar carry bundlePath but not bundleSha256;
  # stamp the bundleSha256 into the outside manifest copy for asset verification.
  var assetManifest = parseJson(readFile(work / "stage-a" / topDir / "manifest.json"))
  assetManifest["bundleSha256"] = %bundleSha
  writeFile(outDir / "manifest.json", assetManifest.pretty() & "\n")
  let sums = bundleSha & "  " & tarName & "\n" &
             fileSha256(outDir / "manifest.json") & "  manifest.json\n"
  writeFile(outDir / "SHA256SUMS", sums)
  removeDir(work)

  echo "evbundle: OK assembly (determinism self-check passed)"
  echo "evbundle: bundle ", outDir / tarName
  echo "evbundle: bundleSha256 ", bundleSha
  echo "evbundle: binarySha256 ", expectedBin
  quit(0)

proc verify(argv: seq[string]) =
  let args = parseArgs(argv)
  let assetDir = args.flags.getOrDefault("dir")
  let extractTo = args.flags.getOrDefault("extract-to")
  if assetDir.len == 0: usage("verify: --dir required")
  if extractTo.len == 0: usage("verify: --extract-to required")
  if not dirExists(assetDir): fail("--dir '" & assetDir & "' is not a directory")
  if not fileExists(assetDir / "SHA256SUMS"): fail("SHA256SUMS missing")
  if not fileExists(assetDir / "manifest.json"): fail("manifest.json missing")

  var m: JsonNode
  try:
    m = parseJson(readFile(assetDir / "manifest.json"))
  except CatchableError as e:
    fail("manifest.json is not valid JSON: " & e.msg)
  if m.kind != JObject or m.getOrDefault("schemaVersion").getStr() != SchemaVersion:
    fail("manifest.schemaVersion != '" & SchemaVersion & "'")
  for field in ["product", "version", "tag", "platform", "sourceRepository",
                "sourceCommit", "buildSha", "binarySha256", "bundlePath"]:
    let v = m.getOrDefault(field)
    if v.isNil or v.kind != JString or v.getStr().len == 0:
      fail("manifest." & field & " missing or not a non-empty string")
  let tag = m["tag"].getStr()
  let ver = m["version"].getStr()
  if not evBundleVersionTagValid(tag) or tag != "v" & ver: fail("manifest tag/version malformed")
  for field in ["sourceCommit", "buildSha"]:
    if not evBundleHexLower(m[field].getStr(), 40): fail("manifest." & field & " malformed")
  if not evBundleHexLower(m["binarySha256"].getStr(), 64): fail("manifest.binarySha256 malformed")
  if "expect-version" in args.flags:
    var ev = args.flags["expect-version"]
    if not ev.startsWith("v"): ev = "v" & ev
    if ev != tag: fail("expected version '" & ev & "' != manifest.tag '" & tag & "'")
  if "expect-source-commit" in args.flags and args.flags["expect-source-commit"] != m["sourceCommit"].getStr():
    fail("expected source commit != manifest.sourceCommit")
  if "expect-build-sha" in args.flags and args.flags["expect-build-sha"] != m["buildSha"].getStr():
    fail("expected build sha != manifest.buildSha")

  let tarName = m["bundlePath"].getStr()
  let tarball = assetDir / tarName
  if not fileExists(tarball): fail("bundle tarball missing: " & tarName)
  for line in readFile(assetDir / "SHA256SUMS").splitLines():
    if line.strip().len == 0: continue
    let parts = line.splitWhitespace()
    if parts.len != 2: fail("SHA256SUMS line malformed")
    if not fileExists(assetDir / parts[1]): fail("SHA256SUMS references missing file: " & parts[1])
    if fileSha256(assetDir / parts[1]) != parts[0]:
      fail("sha256 mismatch for " & parts[1])
  if m.hasKey("bundleSha256"):
    if fileSha256(tarball) != m["bundleSha256"].getStr():
      fail("manifest.bundleSha256 != measured tar.gz sha256")

  let topDir = evBundleTopDir(tag)
  let listing = mustRun("tar -tzf '" & tarball & "'", "tar -tzf").splitLines().filterIt(it.len > 0)
  proc hasExact(p: string): bool =
    listing.contains(topDir & "/" & p)
  if not hasExact(BinaryName): fail("bundle does not carry " & BinaryName & " at the top level")
  if not hasExact("manifest.json"): fail("bundle manifest.json missing")
  for row in RuntimeFiles:
    if not hasExact(row[0]): fail("bundle runtime boundary file missing: " & row[0])

  if dirExists(extractTo): removeDir(extractTo)
  createDir(extractTo)
  discard mustRun("tar -xzf '" & tarball & "' -C '" & extractTo & "'", "tar -xzf")
  let exTop = extractTo / topDir
  if not dirExists(exTop): fail("extracted top-level directory missing")
  if fileSha256(exTop / BinaryName) != m["binarySha256"].getStr():
    fail("extracted " & BinaryName & " sha256 != manifest.binarySha256")
  if not getFilePermissions(exTop / BinaryName).contains(fpUserExec):
    fail("extracted " & BinaryName & " is not executable")
  var innerManifest = parseJson(readFile(exTop / "manifest.json"))
  if innerManifest.getOrDefault("binarySha256").getStr() != m["binarySha256"].getStr():
    fail("in-tar manifest binarySha256 != outer manifest")
  # Version-bound runtime contract re-checked from the extracted tar: the
  # contract that travels with the binary is the one that names this release.
  let rcEx = parseJson(readFile(exTop / "config/runtime/axiom.runtime-contract.json"))
  if rcEx.getOrDefault("axiomVersion").getStr() != ver:
    fail("extracted runtime contract axiomVersion != manifest version '" & ver & "'")
  var rt: seq[tuple[path, sha256: string]] = @[]
  var seenRuntime = initTable[string, bool]()
  for e in innerManifest.getOrDefault("runtimeFiles"):
    let rel = e.getOrDefault("path").getStr("")
    let want = e.getOrDefault("sha256").getStr("")
    let declaredBoundary = e.getOrDefault("boundary").getStr("")
    if rel.len == 0 or not evBundleHexLower(want, 64): fail("in-tar manifest runtimeFiles entry malformed")
    if declaredBoundary != boundaryOf(rel):
      fail("runtime boundary class mismatch for " & rel & " (manifest '" & declaredBoundary & "')")
    let p = exTop / rel
    if not fileExists(p): fail("runtime boundary file missing after extract: " & rel)
    let got = fileSha256(p)
    if got != want: fail("runtime boundary file sha256 mismatch: " & rel)
    rt.add((rel, got))
    seenRuntime[rel] = true
  for row in RuntimeFiles:
    if not seenRuntime.hasKey(row[0]):
      fail("in-tar manifest runtimeFiles omits the required boundary file: " & row[0])
  if runtimeDigest(rt) != innerManifest.getOrDefault("runtimeDigest").getStr():
    fail("runtimeDigest does not recompute")
  for group in ["runtime", "policy", "toolchain"]:
    var wantPaths: seq[string] = @[]
    for row in RuntimeFiles:
      if row[1] == group: wantPaths.add(row[0])
    wantPaths.sort()
    var gotPaths: seq[string] = @[]
    let grp = innerManifest.getOrDefault("boundaries").getOrDefault(group)
    if grp.kind != JArray: fail("manifest.boundaries." & group & " missing or not an array")
    for v in grp:
      if v.kind != JString: fail("manifest.boundaries." & group & " has a non-string entry")
      gotPaths.add(v.getStr())
    gotPaths.sort()
    if gotPaths != wantPaths:
      fail("manifest.boundaries." & group & " does not equal the required boundary set")
  if "repo-root" in args.flags:
    let repoRoot = args.flags["repo-root"]
    for row in RuntimeFiles:
      let src = repoRoot / row[0]
      if not fileExists(src): fail("repo-root lacks runtime boundary file: " & row[0])
      if fileSha256(src) != fileSha256(exTop / row[0]):
        fail("bundle runtime boundary file differs from repo: " & row[0])
  echo "evbundle: OK verify ", tarName, " (binary + runtime/policy/toolchain boundary bound)"
  quit(0)

when isMainModule:
  if commandLineParams().len == 0:
    usage("missing subcommand")
  case commandLineParams()[0]
  of "assemble": assemble(commandLineParams())
  of "verify": verify(commandLineParams())
  else: usage("unknown subcommand: " & commandLineParams()[0])

{.pop.}
