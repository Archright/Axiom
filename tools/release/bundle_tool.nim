## tools/release/bundle_tool.nim — §1b Binary Distribution Contract 조립·검증 도구 (Phase 6 S3)
##
## 정본 계약: docs/spec/productization_contract.md §1b "배포 자산".
##   * bundle tar.gz: ax at the bundle root (bin/ placement is a SourceCoherence
##     FATAL, rejected by verify) + config/spec/ + config/policy/merge_admission.json +
##     data/verification_scope.lock, data/baseline.json, data/bug_attribution/ +
##     root anchor .axiom_root + SAL 1.0 section 6.1 files (LICENSE, LICENSES/,
##     THIRD-PARTY-NOTICES.md)
##   * config/policy/merge_admission.json is the capsule D5 policyScope byte source:
##     `ax cert capsule-export` binds the actual policy file bytes and fails closed when
##     the file is absent from the bundle root. The official release bundle is
##     capsule-export capable offline; the policy bytes ship unmodified.
##   * evidence-verify export policy digest inputs (v0.9.1 patch, section 11.2a):
##     `evidence-verify export` hashes the six runtime-read files in
##     evidence_cas.PolicyDigestInputPaths into manifest.policy.policyDigest. All six
##     exact files ship unmodified so export works from the extracted release assets.
##   * data/verification_scope.lock is derived at assembly time from a topic-neutral template:
##     preserve kernel_*/vksTotal from the original lock and set rust_targets=[] , vksRust=0
##     when re-serializing (canonical key order). verify compares the derived bytes, not the
##     original bytes.
##   * --proofs-dir <dir>: embed the Rust Lean reference extractor workspace under proofs/
##     as a minimal payload (sources: lakefile.lean, lean-toolchain,
##     IR.lean, IR/*.lean, GateInvariants.lean, GateInvariants/*.lean,
##     Generated.lean, Generated/*.lean — every lib the bundled lakefile
##     declares as a default target; build outputs: .lake/build/lib/lean/IR/*.olean[+.ilean]).
##     The proofs/build/ C shim and ircheck binaries are NOT carried. The manifest's
##     proofsPayloadSha256 binds the whole payload (path+sha256, sorted).
##   * SHA256SUMS + manifest.json(버전 · 원본 소스 커밋 · 빌드 SHA · 바이너리 sha256)
##   * attestation-bundle.jsonl은 attest 단계(release-ship attest-bundle 잡)가
##     GitHub artifact attestation에서 산출하고, verify --attestation-bundle이
##     오프라인 `--bundle` + `--signer-repo Archright/Axiom` 핀으로 검증한다(§1b 신뢰 모델).
##
## 결정성: 같은 입력 → 같은 바이트.
##   * tar: --sort=name --owner=0 --group=0 --numeric-owner --mtime='@0' --format=gnu
##   * gzip: -n(이름/타임스탬프 미기록) 고정 레벨 9 — tar·gzip을 파일 경유
##     2단계 실행한다(셸 파이프는 마지막 명령 exit만 전파하는 함정이 있다)
##   * manifest.json: 고정 키 순서(std/json JObject 삽입 순서) + 타임스탬프 무삽입
##   * assemble은 조립을 2회 수행해 tar.gz 바이트를 cmp 단언한다(동일 환경 내
##     주장 — tar/gzip 버전이 다른 환경 간 바이트 동일성은 주장하지 않는다.
##     페이로드 결속은 manifest binarySha256/bundleSha256이 권위다).
##
## fail-closed: 입력 부재 · nimble 버전≠태그 · 바이너리 sha256 불일치 · tracked
## 입력 dirty · 2회 조립 불일치 · 검증 축 하나라도 불일치 → exit 1. 사용법 오류 → exit 2.
##
## 사용법:
##   bundle_tool assemble --repo-root <dir> --binary <path/to/ax> \
##     --expected-binary-sha256 <64hex> --version v0.6.0 \
##     --source-commit <40hex> --build-sha <40hex> --out-dir <dir> \
##     [--proofs-dir <built-lean-workspace-dir>]
##     --evidence-verify <path/to/evidence-verify> \
##     --expected-evidence-verify-sha256 <64hex> [--verifier-build-id <64hex>]
##   bundle_tool verify --dir <asset-dir> --extract-to <dir> \
##     [--repo-root <dir>] [--expect-version <vX.Y.Z>] \
##     [--expect-source-commit <40hex>] [--expect-build-sha <40hex>] \
##     [--run-binary] [--attestation-bundle <file>]
##
## 컴파일 (release-ship verify-metadata의 게이트 컴파일과 동일 플래그):
##   CH="$(nimble path checksums | head -1)"
##   nim c --hints:off --skipParentCfg --skipProjCfg \
##     --path:src --path:tools --path:"$CH" -o:bin/bundle_tool tools/release/bundle_tool.nim

import core/trusted/layer_declaration
axiomLayer "tools"
{.push raises: [CatchableError].}

import std/[os, osproc, strutils, json, algorithm, sets, tables, sequtils]
import checksums/sha2
import core/results as results
export results

const
  Tag = "[BUNDLE_TOOL]"
  SchemaVersion = "axiom.release-bundle.manifest.v1"
  Product = "axiom"
  Platform = "linux-x86_64"
  SourceRepository = "Archright/Axiom"
  ExitOk = 0
  ExitFail = 1
  ExitUsage = 2
  ## D5 capsule policyScope byte source shipped in the official bundle
  ## (`ax cert capsule-export` reads `<repoRoot>/config/policy/merge_admission.json`).
  BundlePolicyRelPath* = "config/policy/merge_admission.json"
  ## evidence-verify export policy digest input set (v0.9.1 patch, section 11.2a).
  ## Ordered exactly like evidence_cas.PolicyDigestInputPaths; the bundle must
  ## carry every member because collectPolicyDigest() is fail-closed per member.
  BundlePolicyDigestInputPaths*: array[6, string] = [
    "config/decision_binding.waiver.json",
    "config/policy/epoch_manifest.json",
    "config/policy/landing_required_gateway_tests.json",
    BundlePolicyRelPath,
    "config/trusted_checker_closure.json",
    "config/trusted_writer_set.json",
  ]
  ## §1b 번들이 반드시 운반하는 tracked 입력 경로.
  BundleInputPaths* = [
    ".axiom_root",
    "config/spec",
    "config/runtime",
    "config/decision_binding.waiver.json",
    "config/policy/epoch_manifest.json",
    "config/policy/landing_required_gateway_tests.json",
    BundlePolicyRelPath,
    "config/trusted_checker_closure.json",
    "config/trusted_writer_set.json",
    "data/verification_scope.lock",
    "data/baseline.json",
    "data/bug_attribution",
    "data/policy/z3_binary_checksums.json",
    "LICENSE",
    "LICENSES",
    "THIRD-PARTY-NOTICES.md",
  ]
  RuntimeContractRelPath = "config/runtime/axiom.runtime-contract.json"
  RuntimeContractSchemaVersion = "axiom.runtime-contract.v1"
  ## 부재 시 조립 불가한 필수 파일 (§1b 명시 열거).
  BundleRequiredFiles* = [
    ".axiom_root",
    "data/verification_scope.lock",
    "data/baseline.json",
    "LICENSE",
    "THIRD-PARTY-NOTICES.md",
    RuntimeContractRelPath,
    "config/decision_binding.waiver.json",
    "config/policy/epoch_manifest.json",
    "config/policy/landing_required_gateway_tests.json",
    BundlePolicyRelPath,
    "config/trusted_checker_closure.json",
    "config/trusted_writer_set.json",
    "data/policy/z3_binary_checksums.json",
  ]
  ## Lean libraries that the bundled `proofs/lakefile.lean` declares as
  ## `@[default_target]`. The library sources MUST travel with the bundle or
  ## `lake build` in the extracted payload fails on the lakefile's own targets
  ## (#668, #1293).
  ProofsRequiredSources = [
    "proofs/lakefile.lean",
    "proofs/lean-toolchain",
    "proofs/IR.lean",
    "proofs/IR/RustReferenceExtractor.lean",
    "proofs/GateInvariants.lean",
    "proofs/Generated.lean",
  ]
  ## Root-module directories walked in addition to the explicit sources.
  ProofsRequiredSourceDirs = [
    "proofs/GateInvariants",
    "proofs/Generated",
  ]
  ProofsBuiltDirSuffix = ".lake/build/lib/lean/IR"
  ## Canonical lock key order (same as axiom_pragmas_procs.buildScopeLockJson).
  ScopeLockKeyOrder = [
    "schema_version", "kernel_total", "kernel_symbols", "vksTotal",
    "kernel_exempt_symbols", "rust_targets", "vksRust", "last_updated",
    "updated_by",
  ]
  FilePerms = {fpUserRead, fpUserWrite, fpGroupRead, fpOthersRead}       # 0644
  ExecPerms = {fpUserRead, fpUserWrite, fpUserExec, fpGroupRead, fpGroupExec,
               fpOthersRead, fpOthersExec}                                # 0755

proc fail*(msg: string) {.noreturn.} =
  stderr.writeLine(Tag & " FAIL — " & msg & " (fail-closed)")
  quit(ExitFail)

proc usageError*(msg: string) {.noreturn.} =
  stderr.writeLine(Tag & " USAGE — " & msg)
  stderr.writeLine("usage: bundle_tool assemble|verify <flags> (see file header)")
  quit(ExitUsage)

proc ok*(msg: string) =
  stdout.writeLine(Tag & " " & msg)

# ── 공용 프리미티브 ─────────────────────────────────────────────────────

proc fileSha256*(path: string): string {.raises: [CatchableError].} =
  ## sha256 hex(소문자) — checksums/sha2 (파일 전체를 openArray[char]로 해시).
  toLowerAscii($Sha_256.secureHash(readFile(path)))

proc neutralizeScopeLock*(raw: string): results.Result[string, string] {.raises: [].} =
  ## Pure function: derive the topic-neutral template from the original verification_scope.lock JSON.
  ## Preserve kernel_*/vksTotal as-is and set rust_targets=[] , vksRust=0 when
  ## re-serializing (canonical key order). Unparsable / missing field -> err(fail-closed). It never
  ## raises, so unit tests can call it without tar/gzip.
  var parsed: JsonNode
  try:
    parsed = parseJson(raw)
  except CatchableError as e:
    return results.err("verification_scope.lock is not valid JSON: " & e.msg)
  if parsed.kind != JObject:
    return results.err("verification_scope.lock root is not a JSON object")
  for f in ScopeLockKeyOrder:
    if f == "rust_targets" or f == "vksRust": continue
    if not parsed.hasKey(f):
      return results.err("verification_scope.lock missing field '" & f & "'")
  let nKernelTotal = parsed.getOrDefault("kernel_total")
  let nKernelSymbols = parsed.getOrDefault("kernel_symbols")
  let nVksTotal = parsed.getOrDefault("vksTotal")
  let nKernelExempt = parsed.getOrDefault("kernel_exempt_symbols")
  if nKernelSymbols.kind != JArray:
    return results.err("verification_scope.lock kernel_symbols is not an array")
  if nKernelExempt.kind != JArray:
    return results.err("verification_scope.lock kernel_exempt_symbols is not an array")
  # Insertion order = ScopeLockKeyOrder (std/json JObject is an OrderedTable).
  var neutral = %*{}
  neutral["schema_version"] = parsed.getOrDefault("schema_version")
  neutral["kernel_total"] = nKernelTotal
  neutral["kernel_symbols"] = nKernelSymbols
  neutral["vksTotal"] = nVksTotal
  neutral["kernel_exempt_symbols"] = nKernelExempt
  neutral["rust_targets"] = newJArray()
  neutral["vksRust"] = %0
  neutral["last_updated"] = parsed.getOrDefault("last_updated")
  neutral["updated_by"] = parsed.getOrDefault("updated_by")
  # Derived invariant: kernel_*/vksTotal preserved + rust emptied.
  if neutral.getOrDefault("kernel_total") != nKernelTotal or
      neutral.getOrDefault("kernel_symbols") != nKernelSymbols or
      neutral.getOrDefault("vksTotal") != nVksTotal or
      neutral.getOrDefault("kernel_exempt_symbols") != nKernelExempt:
    return results.err("neutral scope lock drifted from source kernel/vks fields")
  if neutral.getOrDefault("rust_targets").len != 0 or
      neutral.getOrDefault("vksRust").getInt() != 0:
    return results.err("neutral scope lock still carries rust targets")
  results.ok(neutral.pretty() & "\n")

proc validateRuntimeContractRaw*(raw: string; expectedVersion: string): results.Result[JsonNode, string] {.raises: [].} =
  ## Pure: read the runtime contract's identity and verify the release binding.
  ## The contract schema id must be the v1 id and its axiomVersion must equal
  ## the release version (axiom.nimble / manifest version) — a contract that
  ## drifted from the bundle is never shipped (fail-closed).
  var doc: JsonNode
  try:
    doc = parseJson(raw)
  except CatchableError as e:
    return results.err("runtime contract is not valid JSON: " & e.msg)
  if doc.kind != JObject:
    return results.err("runtime contract root is not a JSON object")
  let sv = doc.getOrDefault("schemaVersion")
  if sv.isNil or sv.kind != JString or sv.getStr() != RuntimeContractSchemaVersion:
    return results.err("runtime contract schemaVersion != '" & RuntimeContractSchemaVersion & "'")
  let av = doc.getOrDefault("axiomVersion")
  if av.isNil or av.kind != JString or av.getStr().len == 0:
    return results.err("runtime contract axiomVersion missing or not a non-empty string")
  if av.getStr() != expectedVersion:
    return results.err("runtime contract axiomVersion '" & av.getStr() &
      "' != release version '" & expectedVersion & "' (contract/release binding broken)")
  let comps = doc.getOrDefault("components")
  if comps.isNil or comps.kind != JArray or comps.len == 0:
    return results.err("runtime contract components must be a non-empty array")
  results.ok(doc)

proc runtimeContractSha256*(repoRoot: string): string {.raises: [CatchableError].} =
  ## 64-hex sha256 of the tracked runtime contract bytes ("" when absent).
  let p = repoRoot / RuntimeContractRelPath
  if not fileExists(p): return ""
  fileSha256(p)

proc proofsPayloadSha256*(entries: seq[tuple[path: string, sha256: string]]): string {.raises: [CatchableError].} =
  ## Pure function: sort a (relative-path, sha256) list by path, then
  ## join the "<sha256>  <path>" lines with newlines and sha256 the result (deterministic, order-independent).
  var sorted = entries
  sorted.sort(proc(a, b: tuple[path: string, sha256: string]): int =
    if a.path < b.path: -1
    elif a.path > b.path: 1
    else: 0)
  var lines: seq[string] = @[]
  for e in sorted:
    lines.add(e.sha256 & "  " & e.path)
  toLowerAscii($Sha_256.secureHash(lines.join("\n")))

proc proofsPayloadDigestUnder*(contentRoot: string): string {.raises: [CatchableError].} =
  ## Canonical digest of the proofs/ payload under contentRoot (bundle top level). When the payload
  ## is absent, return "" (distinct from the no-proofs path).
  let proofsRoot = contentRoot / "proofs"
  if not dirExists(proofsRoot): return ""
  var entries: seq[tuple[path: string, sha256: string]] = @[]
  for p in walkDirRec(proofsRoot):
    let rel = "proofs/" & relativePath(p, proofsRoot).replace('\\', '/')
    entries.add((rel, fileSha256(p)))
  if entries.len == 0: return ""
  proofsPayloadSha256(entries)

proc runCmd*(cmd: string; workingDir = ""): tuple[output: string, exitCode: int] =
  ## 셸 경유 명령 실행(stderr 병합 — 실패 출력이 곧 진단).
  try:
    execCmdEx(cmd, {poStdErrToStdOut, poUsePath}, nil, workingDir, "")
  except CatchableError as e:
    (e.msg, -1)

proc mustRun*(cmd, what: string; workingDir = ""): string =
  let (outp, code) = runCmd(cmd, workingDir)
  if code != 0:
    stderr.writeLine(outp)
    fail(what & " failed (rc=" & $code & "): " & cmd)
  outp

proc isHexLower*(s: string; n: int): bool =
  if s.len != n: return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f'}: return false
  true

proc isValidVersionTag*(t: string): bool =
  ## ^v\d+\.\d+\.\d+$ (수동 검사 — 정규식 의존 없음).
  if not t.startsWith("v"): return false
  let parts = t[1..^1].split('.')
  if parts.len != 3: return false
  for p in parts:
    if p.len == 0: return false
    for c in p:
      if c notin {'0'..'9'}: return false
  true

proc topDirFor*(tag: string): string = "axiom-" & tag & "-" & Platform
proc tarNameFor*(tag: string): string = "axiom-bundle-" & tag & "-" & Platform & ".tar.gz"

proc parseArgs*(argv: seq[string]): tuple[sub: string, flags: Table[string, string], switches: HashSet[string]] =
  ## --key value 플래그와 단독 스위치를 파싱한다.
  if argv.len == 0: usageError("subcommand required (assemble|verify)")
  result.sub = argv[0]
  var i = 1
  while i < argv.len:
    let a = argv[i]
    if a.startsWith("--"):
      let key = a[2..^1]
      if key.len == 0: usageError("empty flag")
      if i + 1 < argv.len and not argv[i + 1].startsWith("--"):
        result.flags[key] = argv[i + 1]
        inc i
      else:
        result.switches.incl(key)
    else:
      usageError("unexpected positional argument '" & a & "'")
    inc i

# ── assemble ────────────────────────────────────────────────────────────

proc parseNimbleVersion*(repoRoot: string): string {.raises: [CatchableError].} =
  for line in readFile(repoRoot / "axiom.nimble").splitLines():
    let s = line.strip()
    if s.startsWith("version"):
      let eq = s.find('=')
      if eq >= 0:
        return s[eq + 1..^1].strip().strip(chars = {'"', '\''})
  ""

proc gitLsFilesCmd*(repoRoot: string): string =
  "git -C '" & repoRoot & "' ls-files -- " &
    BundleInputPaths.mapIt("'" & it & "'").join(" ")

proc gitDiffQuietCmd*(repoRoot: string): string =
  "git -C '" & repoRoot & "' diff --quiet HEAD -- " &
    BundleInputPaths.mapIt("'" & it & "'").join(" ")

proc trackedInputFiles*(repoRoot: string): seq[string] =
  let outp = mustRun(gitLsFilesCmd(repoRoot), "git ls-files")
  for line in outp.splitLines():
    if line.len > 0: result.add(line)

proc proofsPlanIssues*(repoRoot, proofsDir: string): seq[string] {.raises: [CatchableError].} =
  ## Pure, testable validation of the proofs payload. Returns every reason the
  ## payload is incomplete; an empty result means the plan is stageable.
  ##
  ## The bundled `proofs/lakefile.lean` declares GateInvariants, Generated and
  ## IR as `@[default_target]`, so a payload that omits either source tree ships
  ## a lakefile its own `lake build` cannot satisfy (#668, #1293).
  for rel in ProofsRequiredSources:
    if not fileExists(repoRoot / rel):
      result.add("required proofs source '" & rel & "' missing under --repo-root")
  for dirRel in ProofsRequiredSourceDirs:
    if not dirExists(repoRoot / dirRel):
      result.add("required proofs source dir '" & dirRel & "' missing under --repo-root")
    elif toSeq(walkFiles(repoRoot / dirRel / "*.lean")).len == 0:
      result.add("required proofs source dir '" & dirRel & "' contains no *.lean (fail-closed)")
  let builtDir = proofsDir / ProofsBuiltDirSuffix
  if not dirExists(builtDir):
    result.add("--proofs-dir lacks built output dir '" & builtDir & "'")
  else:
    var haveAxiomIRExpr = false
    for src in walkFiles(builtDir / "*.olean"):
      if src.extractFilename() == "AxiomIRExpr.olean": haveAxiomIRExpr = true
    if not haveAxiomIRExpr:
      result.add("--proofs-dir lacks '" & ProofsBuiltDirSuffix & "/AxiomIRExpr.olean' (fail-closed)")

proc collectProofsPlan*(repoRoot, proofsDir: string): seq[tuple[src, rel: string]] {.raises: [CatchableError].} =
  ## Assembly plan: repo-tracked Lean sources the bundled `lakefile.lean`
  ## declares as targets + proofsDir build outputs. Any `proofsPlanIssues`
  ## finding fails closed. The proofs/build C shim and ircheck are not included.
  let issues = proofsPlanIssues(repoRoot, proofsDir)
  if issues.len > 0:
    fail(issues.join("; "))
  result = @[]
  for src in walkFiles(repoRoot / "proofs" / "IR" / "*.lean"):
    result.add((src, "proofs/IR/" & src.extractFilename()))
  for dirRel in ProofsRequiredSourceDirs:
    for src in walkFiles(repoRoot / dirRel / "*.lean"):
      result.add((src, dirRel & "/" & src.extractFilename()))
  for rel in ["proofs/lakefile.lean", "proofs/lean-toolchain", "proofs/IR.lean",
              "proofs/GateInvariants.lean", "proofs/Generated.lean"]:
    result.add((repoRoot / rel, rel))
  for src in walkFiles(proofsDir / ProofsBuiltDirSuffix / "*.olean"):
    let name = src.extractFilename()
    result.add((src, "proofs/" & ProofsBuiltDirSuffix & "/" & name))
  for src in walkFiles(proofsDir / ProofsBuiltDirSuffix / "*.ilean"):
    result.add((src, "proofs/" & ProofsBuiltDirSuffix & "/" & src.extractFilename()))

proc setDirPermsRec*(root: string) {.raises: [CatchableError].} =
  setFilePermissions(root, ExecPerms)
  for kind, p in walkDir(root):
    if kind == pcDir:
      setDirPermsRec(p)

proc stageBundle*(repoRoot, binary, evidenceVerify, topDir: string; tracked: seq[string];
                  stageRoot: string; neutralLock: string;
                  proofsPlan: seq[tuple[src, rel: string]]) {.raises: [CatchableError].} =
  removeDir(stageRoot)
  createDir(stageRoot / topDir)
  for f in tracked:
    let src = repoRoot / f
    if not fileExists(src):
      fail("tracked input '" & f & "' missing on disk (fs≠index — clean checkout required)")
    createDir(stageRoot / topDir / f.parentDir())
    copyFile(src, stageRoot / topDir / f)
    setFilePermissions(stageRoot / topDir / f, FilePerms)
  # Overwrite with the topic-neutral lock (derived template with the original rust_targets emptied).
  if neutralLock.len == 0: fail("internal: neutral verification_scope.lock is empty")
  createDir(stageRoot / topDir / "data")
  writeFile(stageRoot / topDir / "data/verification_scope.lock", neutralLock)
  setFilePermissions(stageRoot / topDir / "data/verification_scope.lock", FilePerms)
  # proofs/ minimal payload (sources + build outputs).
  for (src, rel) in proofsPlan:
    if not fileExists(src):
      fail("proofs payload source '" & src & "' missing")
    createDir(stageRoot / topDir / rel.parentDir())
    copyFile(src, stageRoot / topDir / rel)
    setFilePermissions(stageRoot / topDir / rel, FilePerms)
  # Section 1b: both binaries sit directly at the bundle root (bin/ is refused).
  copyFile(binary, stageRoot / topDir / "ax")
  setFilePermissions(stageRoot / topDir / "ax", ExecPerms)
  copyFile(evidenceVerify, stageRoot / topDir / "evidence-verify")
  setFilePermissions(stageRoot / topDir / "evidence-verify", ExecPerms)
  setDirPermsRec(stageRoot / topDir)

proc makeTarGz*(stageRoot, topDir, plainTarPath, outPath: string) =
  ## tar → gzip 2단계(파일 경유): 셸 파이프는 마지막 명령 exit만 전파하므로
  ## tar 실패가 gzip 성공에 묻히지 않게 각 exit를 독립 검증한다. gzip 출력은
  ## 셸 리다이렉션으로 직접 파일에 기록한다 — 프로세스 stdout을 문자열로
  ## 캡처하는 경로는 바이너리 페이로드를 손상시킨다(실측: tar -tzf가
  ## "invalid compressed data"로 실패).
  discard mustRun(
    "tar --sort=name --owner=0 --group=0 --numeric-owner --mtime='@0' --format=gnu" &
      " -cf '" & plainTarPath & "' -C '" & stageRoot & "' '" & topDir & "'",
    "tar (deterministic)")
  discard mustRun("gzip -n -9 -c '" & plainTarPath & "' > '" & outPath & "'", "gzip -n -9")

proc writeManifest*(outDir, tarName, tag, ver, sourceCommit, buildSha, binSha, bundleSha,
                    proofsPayloadSha: string; runtimeContractSha256 = "";
                    evidenceVerifierSha256 = ""; verifierBuildId = "") =
  if runtimeContractSha256.len == 0:
    fail("internal: runtime contract sha256 is empty (the runtime contract is a required bundle input)")
  if evidenceVerifierSha256.len == 0:
    fail("internal: evidence verifier sha256 is empty (the evidence verifier is a required bundle binary)")
  let m = %*{
    "schemaVersion": SchemaVersion,
    "product": Product,
    "version": ver,
    "tag": tag,
    "platform": Platform,
    "sourceRepository": SourceRepository,
    "sourceCommit": sourceCommit,
    "buildSha": buildSha,
    "binarySha256": binSha,
    "evidenceVerifierSha256": evidenceVerifierSha256,
    "bundlePath": tarName,
    "bundleSha256": bundleSha,
    "proofsPayloadSha256": proofsPayloadSha,
    "runtimeContractSha256": runtimeContractSha256,
  }
  if verifierBuildId.len > 0:
    m["verifierBuildId"] = %verifierBuildId
  writeFile(outDir / "manifest.json", m.pretty() & "\n")

proc runAssemble*(argv: seq[string]) =
  let args = parseArgs(argv)
  if args.sub != "assemble": usageError("internal: runAssemble with '" & args.sub & "'")
  let repoRoot = args.flags.getOrDefault("repo-root")
  let binary = args.flags.getOrDefault("binary")
  let expectedBinSha = args.flags.getOrDefault("expected-binary-sha256")
  let sourceCommit = args.flags.getOrDefault("source-commit")
  let buildSha = args.flags.getOrDefault("build-sha")
  let outDir = args.flags.getOrDefault("out-dir")
  let versionRaw = args.flags.getOrDefault("version")
  let proofsDir = args.flags.getOrDefault("proofs-dir")
  let evidenceVerify = args.flags.getOrDefault("evidence-verify")
  let expectedEvidenceVerifySha = args.flags.getOrDefault("expected-evidence-verify-sha256")
  let verifierBuildId = args.flags.getOrDefault("verifier-build-id")
  if repoRoot.len == 0: usageError("assemble: --repo-root required")
  if binary.len == 0: usageError("assemble: --binary required")
  if expectedBinSha.len == 0: usageError("assemble: --expected-binary-sha256 required")
  if sourceCommit.len == 0: usageError("assemble: --source-commit required")
  if buildSha.len == 0: usageError("assemble: --build-sha required")
  if outDir.len == 0: usageError("assemble: --out-dir required")
  if versionRaw.len == 0: usageError("assemble: --version required")
  if evidenceVerify.len == 0: usageError("assemble: --evidence-verify required")
  if expectedEvidenceVerifySha.len == 0:
    usageError("assemble: --expected-evidence-verify-sha256 required")

  if not dirExists(repoRoot): fail("--repo-root '" & repoRoot & "' is not a directory")
  if not fileExists(binary): fail("--binary '" & binary & "' is not a file")
  if not fileExists(evidenceVerify): fail("--evidence-verify '" & evidenceVerify & "' is not a file")
  if not getFilePermissions(evidenceVerify).contains(fpUserExec):
    fail("--evidence-verify is not executable")
  if not fileExists(repoRoot / "axiom.nimble"): fail("axiom.nimble missing under repo root")
  if not getFilePermissions(binary).contains(fpUserExec): fail("--binary is not executable")

  # 태그 = nimble 버전 (§1b) — release-ship verify-metadata 게이트와 동일 규칙의 지역 재단언.
  var tag = versionRaw.strip()
  if not tag.startsWith("v"): tag = "v" & tag
  if not isValidVersionTag(tag):
    fail("version '" & tag & "' does not match ^v[0-9]+\\.[0-9]+\\.[0-9]+$")
  let ver = tag[1..^1]
  let nimbleVer = parseNimbleVersion(repoRoot)
  if nimbleVer.len == 0: fail("axiom.nimble version line not found")
  if nimbleVer != ver:
    fail("axiom.nimble version '" & nimbleVer & "' != release version '" & ver & "' (§1b: tag = nimble version)")

  if not isHexLower(sourceCommit, 40): fail("--source-commit '" & sourceCommit & "' is not 40-hex lowercase")
  if not isHexLower(buildSha, 40): fail("--build-sha '" & buildSha & "' is not 40-hex lowercase")
  if not isHexLower(expectedBinSha, 64): fail("--expected-binary-sha256 is not 64-hex lowercase")
  let actualBinSha = fileSha256(binary)
  if actualBinSha != expectedBinSha:
    fail("binary sha256 '" & actualBinSha & "' != expected '" & expectedBinSha & "' (L2 build chain broken)")
  if not isHexLower(expectedEvidenceVerifySha, 64):
    fail("--expected-evidence-verify-sha256 is not 64-hex lowercase")
  let actualEvSha = fileSha256(evidenceVerify)
  if actualEvSha != expectedEvidenceVerifySha:
    fail("evidence-verify sha256 '" & actualEvSha & "' != expected '" &
      expectedEvidenceVerifySha & "'")
  if verifierBuildId.len > 0 and not isHexLower(verifierBuildId, 64):
    fail("--verifier-build-id is not 64-hex lowercase")

  let tracked = trackedInputFiles(repoRoot)
  if tracked.len == 0: fail("git ls-files returned no bundle input files")
  for rf in BundleRequiredFiles:
    if rf notin tracked:
      fail("required §1b bundle input '" & rf & "' not tracked (git ls-files)")
  var specCount = 0
  for f in tracked:
    if f.startsWith("config/spec/"): inc specCount
  if specCount < 1: fail("config/spec/ has no tracked files")
  # P3 runtime contract binding: the shipped contract must be the tracked v1
  # contract whose axiomVersion equals this release version (fail-closed).
  if not fileExists(repoRoot / RuntimeContractRelPath):
    fail("runtime contract '" & RuntimeContractRelPath & "' missing under --repo-root")
  let rcRes = validateRuntimeContractRaw(readFile(repoRoot / RuntimeContractRelPath), ver)
  if rcRes.isErr():
    fail("runtime contract binding: " & rcRes.error)
  let rcSha = fileSha256(repoRoot / RuntimeContractRelPath)

  # tracked 입력의 작업 트리 변경 거부 — 번들은 커밋된(frozen) 트리 내용물.
  let (_, diffCode) = runCmd(gitDiffQuietCmd(repoRoot))
  if diffCode != 0:
    fail("bundle input paths have uncommitted modifications — assemble from a clean checkout of the frozen tree")

  let topDir = topDirFor(tag)
  let tarName = tarNameFor(tag)
  let work = getTempDir() / ("bundle-tool-" & $getCurrentProcessId())
  createDir(work)
  defer: removeDir(work)

  # Topic-neutral scope lock - derive from the original, but verify fail-closed before assembly.
  let neutralRes = neutralizeScopeLock(readFile(repoRoot / "data/verification_scope.lock"))
  if neutralRes.isErr():
    fail("cannot derive neutral data/verification_scope.lock: " & neutralRes.error)
  let neutralLock = neutralRes.get()

  # proofs payload plan (optional) - no --proofs-dir means the no-proofs path.
  var proofsPlan: seq[tuple[src, rel: string]] = @[]
  if proofsDir.len > 0:
    if not dirExists(proofsDir): fail("--proofs-dir '" & proofsDir & "' is not a directory")
    proofsPlan = collectProofsPlan(repoRoot, proofsDir)

  stageBundle(repoRoot, binary, evidenceVerify, topDir, tracked, work / "stage-a",
    neutralLock, proofsPlan)
  let proofsDigest = if proofsPlan.len > 0:
      proofsPayloadDigestUnder(work / "stage-a" / topDir) else: ""
  makeTarGz(work / "stage-a", topDir, work / "plain-a.tar", work / "a.tar.gz")
  stageBundle(repoRoot, binary, evidenceVerify, topDir, tracked, work / "stage-b",
    neutralLock, proofsPlan)
  makeTarGz(work / "stage-b", topDir, work / "plain-b.tar", work / "b.tar.gz")
  if readFile(work / "a.tar.gz") != readFile(work / "b.tar.gz"):
    fail("determinism self-check: two assemblies differ byte-wise (same inputs must produce identical tar.gz)")

  let bundleSha = fileSha256(work / "a.tar.gz")
  createDir(outDir)
  copyFile(work / "a.tar.gz", outDir / tarName)
  writeManifest(outDir, tarName, tag, ver, sourceCommit, buildSha, expectedBinSha, bundleSha,
                proofsDigest, rcSha, expectedEvidenceVerifySha, verifierBuildId)

  # SHA256SUMS — 배포 자산(바이트 확정 순서) 커버. attestation-bundle.jsonl은
  # 제외: GitHub 서명 이후 산출되고 스스로 서명으로 인증된다(subject digest 결속).
  let sums = fileSha256(outDir / tarName) & "  " & tarName & "\n" &
             fileSha256(outDir / "manifest.json") & "  manifest.json\n"
  writeFile(outDir / "SHA256SUMS", sums)

  ok("OK — §1b bundle assembled (determinism self-check passed)")
  ok("bundle: " & outDir / tarName)
  ok("bundleSha256: " & bundleSha)
  ok("binarySha256: " & expectedBinSha)
  ok("evidenceVerifierSha256: " & expectedEvidenceVerifySha)
  ok("version: " & tag & " (axiom.nimble=" & nimbleVer & ")")
  ok("sourceCommit: " & sourceCommit & "  buildSha: " & buildSha)
  ok("payload: ax + " & $tracked.len & " tracked inputs (.axiom_root + config/spec(" &
     $specCount & ") + data + licenses) + neutral data/verification_scope.lock" &
     (if proofsDigest.len > 0: " + proofs/ payload (" & $proofsPlan.len & " files)" else: ""))
  quit(ExitOk)

# ── verify ──────────────────────────────────────────────────────────────

proc runVerify*(argv: seq[string]) =
  let args = parseArgs(argv)
  if args.sub != "verify": usageError("internal: runVerify with '" & args.sub & "'")
  let assetDir = args.flags.getOrDefault("dir")
  let extractTo = args.flags.getOrDefault("extract-to")
  if assetDir.len == 0: usageError("verify: --dir required")
  if extractTo.len == 0: usageError("verify: --extract-to required")
  if not dirExists(assetDir): usageError("verify: --dir '" & assetDir & "' is not a directory")

  let manifestPath = assetDir / "manifest.json"
  if not fileExists(assetDir / "SHA256SUMS"): fail("SHA256SUMS missing in '" & assetDir & "'")
  if not fileExists(manifestPath): fail("manifest.json missing in '" & assetDir & "'")

  # 1. manifest 스키마·필드.
  var m: JsonNode
  try:
    m = parseJson(readFile(manifestPath))
  except CatchableError as e:
    fail("manifest.json is not valid JSON: " & e.msg)
  if m.kind != JObject or m.getOrDefault("schemaVersion").getStr() != SchemaVersion:
    fail("manifest.schemaVersion != '" & SchemaVersion & "'")
  for field in ["product", "version", "tag", "platform", "sourceRepository", "sourceCommit",
                "buildSha", "binarySha256", "bundlePath", "bundleSha256"]:
    let v = m.getOrDefault(field)
    if v.isNil or v.kind != JString or v.getStr().len == 0:
      fail("manifest." & field & " missing or not a non-empty string")
  let mTag = m["tag"].getStr()
  let mVer = m["version"].getStr()
  let mSourceCommit = m["sourceCommit"].getStr()
  let mBuildSha = m["buildSha"].getStr()
  let mBinarySha = m["binarySha256"].getStr()
  if not m.hasKey("evidenceVerifierSha256"):
    fail("manifest.evidenceVerifierSha256 missing (evidence verifier binary binding required)")
  let evNode = m["evidenceVerifierSha256"]
  if evNode.kind != JString or not isHexLower(evNode.getStr(), 64):
    fail("manifest.evidenceVerifierSha256 malformed (expected 64-hex lowercase)")
  let mEvidenceVerifierSha = evNode.getStr()
  var mVerifierBuildId = ""
  if m.hasKey("verifierBuildId"):
    let vb = m["verifierBuildId"]
    if vb.kind != JString or not isHexLower(vb.getStr(), 64):
      fail("manifest.verifierBuildId malformed (expected 64-hex lowercase)")
    mVerifierBuildId = vb.getStr()
  let mBundlePath = m["bundlePath"].getStr()
  let mBundleSha = m["bundleSha256"].getStr()
  var mProofsSha = ""
  if m.hasKey("proofsPayloadSha256"):
    let pn = m["proofsPayloadSha256"]
    if pn.kind != JString:
      fail("manifest.proofsPayloadSha256 is not a string")
    mProofsSha = pn.getStr()
    if mProofsSha.len > 0 and not isHexLower(mProofsSha, 64):
      fail("manifest.proofsPayloadSha256 malformed (expected 64-hex lowercase)")
  if not m.hasKey("runtimeContractSha256"):
    fail("manifest.runtimeContractSha256 missing (P3 runtime contract binding required)")
  let rcn = m["runtimeContractSha256"]
  if rcn.kind != JString or not isHexLower(rcn.getStr(), 64):
    fail("manifest.runtimeContractSha256 malformed (expected 64-hex lowercase)")
  let mRuntimeContractSha = rcn.getStr()
  if not isValidVersionTag(mTag): fail("manifest.tag '" & mTag & "' malformed")
  if mTag != "v" & mVer: fail("manifest.tag '" & mTag & "' != v + version '" & mVer & "'")
  if not isHexLower(mSourceCommit, 40): fail("manifest.sourceCommit malformed")
  if not isHexLower(mBuildSha, 40): fail("manifest.buildSha malformed")
  if not isHexLower(mBinarySha, 64): fail("manifest.binarySha256 malformed")
  if not isHexLower(mBundleSha, 64): fail("manifest.bundleSha256 malformed")
  if "expect-version" in args.flags:
    var ev = args.flags["expect-version"]
    if not ev.startsWith("v"): ev = "v" & ev
    if ev != mTag: fail("expected version '" & ev & "' != manifest.tag '" & mTag & "'")
  if "expect-source-commit" in args.flags and args.flags["expect-source-commit"] != mSourceCommit:
    fail("expected source commit != manifest.sourceCommit '" & mSourceCommit & "'")
  if "expect-build-sha" in args.flags and args.flags["expect-build-sha"] != mBuildSha:
    fail("expected build sha != manifest.buildSha '" & mBuildSha & "'")

  let tarball = assetDir / mBundlePath
  if not fileExists(tarball): fail("bundle tarball '" & mBundlePath & "' missing in asset dir")

  # 2. SHA256SUMS 재검증 (sha256sum -c와 동일 의미 — GNU 2-space 형식).
  var sumsLines = 0
  for line in readFile(assetDir / "SHA256SUMS").splitLines():
    if line.strip().len == 0: continue
    inc sumsLines
    let parts = line.splitWhitespace()
    if parts.len != 2: fail("SHA256SUMS line malformed: '" & line & "'")
    if not fileExists(assetDir / parts[1]): fail("SHA256SUMS references missing file '" & parts[1] & "'")
    if fileSha256(assetDir / parts[1]) != parts[0]:
      fail("sha256 mismatch for '" & parts[1] & "' (SHA256SUMS re-verification)")
  if sumsLines < 2: fail("SHA256SUMS covers fewer than 2 assets (expected: bundle + manifest)")

  # 3. manifest ↔ bundle 바이트 결속.
  if fileSha256(tarball) != mBundleSha:
    fail("manifest.bundleSha256 '" & mBundleSha & "' != measured tar.gz sha256")

  # 4. tar 목록 정적 레이아웃 검사 (§1b).
  let listing = mustRun("tar -tzf '" & tarball & "'", "tar -tzf").splitLines().filterIt(it.len > 0)
  let topDir = topDirFor(mTag)
  var topCount = 0
  for e in listing:
    let stripped = if e.endsWith("/"): e[0..^2] else: e
    if not stripped.contains('/'): inc topCount
  if topCount != 1:
    fail("tarball has " & $topCount & " top-level entries (expected exactly 1: '" & topDir & "/')")
  var haveTop = false
  for e in listing:
    if e == topDir & "/": haveTop = true
  if not haveTop: fail("top-level entry '" & topDir & "/' not found in tar listing")
  let fileList = listing.filterIt(not it.endsWith("/"))
  proc hasExact(p: string): bool = fileList.contains(topDir & "/" & p)
  if not hasExact("ax"): fail("§1b: ax not directly at bundle root ('" & topDir & "/ax')")
  if not hasExact("evidence-verify"):
    fail("section 1b: evidence-verify not directly at bundle root ('" & topDir & "/evidence-verify')")
  if not hasExact("data/policy/z3_binary_checksums.json"):
    fail("section 1b: data/policy/z3_binary_checksums.json missing (verifier kernel boundary)")
  for e in fileList:
    if e.startsWith(topDir & "/bin/"):
      fail("§1b: bundle contains a bin/ subtree — ax must sit at the bundle root (bin/ placement = SourceCoherence FATAL)")
  if not hasExact(".axiom_root"): fail("§1b: root anchor .axiom_root missing")
  if not hasExact("LICENSE"): fail("§1b/SAL §6.1: LICENSE missing")
  if not hasExact("THIRD-PARTY-NOTICES.md"): fail("§1b/SAL §6.1: THIRD-PARTY-NOTICES.md missing")
  var hasLicenseDir = false
  for e in fileList:
    if e.startsWith(topDir & "/LICENSES/") and e.count('/') == 2: hasLicenseDir = true
  if not hasLicenseDir: fail("§1b/SAL §6.1: LICENSES/ empty or missing")
  var specEntries = 0
  for e in fileList:
    if e.startsWith(topDir & "/config/spec/") and e.count('/') == 3: inc specEntries
  if specEntries < 1: fail("§1b: config/spec/ has no documents in the bundle")
  if not hasExact(BundlePolicyRelPath):
    fail("§1b: " & BundlePolicyRelPath & " missing (capsule policyScope byte source)")
  for policyRel in BundlePolicyDigestInputPaths:
    if not hasExact(policyRel):
      fail("section 1b: " & policyRel & " missing (evidence-verify policy digest input)")
  if not hasExact("data/verification_scope.lock"): fail("§1b: data/verification_scope.lock missing")
  if not hasExact("data/baseline.json"): fail("§1b: data/baseline.json missing")
  var hasBugAttr = false
  for e in fileList:
    if e.startsWith(topDir & "/data/bug_attribution/") and e.count('/') == 3: hasBugAttr = true
  if not hasBugAttr: fail("§1b: data/bug_attribution/ empty or missing")
  # proofs payload: when the manifest digest is present, require the mandatory files; when the digest
  # is absent but the tar contains proofs/, reject as an unbound payload.
  var proofsInTar = false
  for e in fileList:
    if e.startsWith(topDir & "/proofs/"): proofsInTar = true
  if mProofsSha.len > 0:
    for req in ["proofs/IR/RustReferenceExtractor.lean",
                "proofs/.lake/build/lib/lean/IR/AxiomIRExpr.olean",
                "proofs/lakefile.lean", "proofs/lean-toolchain",
                "proofs/IR.lean", "proofs/GateInvariants.lean",
                "proofs/Generated.lean"]:
      if not hasExact(req): fail("proofs payload required file missing: '" & req & "'")
  elif proofsInTar:
    fail("bundle contains proofs/ payload but manifest.proofsPayloadSha256 is empty (unbound payload)")

  # 5. 해제 + 해시 결속 + config/spec JSON 유효성.
  removeDir(extractTo)
  createDir(extractTo)
  discard mustRun("tar -xzf '" & tarball & "' -C '" & extractTo & "'", "tar -xzf")
  let exTop = extractTo / topDir
  if not dirExists(exTop): fail("extracted top-level directory missing: '" & exTop & "'")
  if not fileExists(exTop / "ax"): fail("extracted ax missing")
  if not getFilePermissions(exTop / "ax").contains(fpUserExec):
    fail("extracted ax is not executable (tar must preserve 0755)")
  let actualBinSha = fileSha256(exTop / "ax")
  if actualBinSha != mBinarySha:
    fail("manifest.binarySha256 '" & mBinarySha & "' != measured extracted ax sha256 '" & actualBinSha & "'")
  if not fileExists(exTop / "evidence-verify"):
    fail("extracted evidence-verify missing")
  if not getFilePermissions(exTop / "evidence-verify").contains(fpUserExec):
    fail("extracted evidence-verify is not executable (tar must preserve 0755)")
  let actualEvSha = fileSha256(exTop / "evidence-verify")
  if actualEvSha != mEvidenceVerifierSha:
    fail("manifest.evidenceVerifierSha256 '" & mEvidenceVerifierSha &
      "' != measured extracted evidence-verify sha256 '" & actualEvSha & "'")
  for f in walkFiles(exTop / "config/spec" / "*.json"):
    if not f.endsWith(".json"): continue
    try:
      discard parseJson(readFile(f))
    except CatchableError as e:
      fail("config/spec/" & f.extractFilename() & " is not valid JSON: " & e.msg)
  if not fileExists(exTop / BundlePolicyRelPath):
    fail("extracted capsule policy missing: '" & BundlePolicyRelPath & "'")
  try:
    discard parseJson(readFile(exTop / BundlePolicyRelPath))
  except CatchableError as e:
    fail(BundlePolicyRelPath & " is not valid JSON: " & e.msg)
  for policyRel in BundlePolicyDigestInputPaths:
    if not fileExists(exTop / policyRel):
      fail("extracted evidence-verify policy digest input missing: '" & policyRel & "'")
  # Recompute the proofs payload digest and bind it to the extracted tar bytes.
  if mProofsSha.len > 0:
    let measuredProofs = proofsPayloadDigestUnder(exTop)
    if measuredProofs != mProofsSha:
      fail("manifest.proofsPayloadSha256 '" & mProofsSha &
           "' != recomputed proofs payload digest '" & measuredProofs & "'")
  # P3 runtime contract: present, sha-bound to the manifest, and still bound
  # to this release version (fail-closed: stale contract never ships).
  if not hasExact(RuntimeContractRelPath):
    fail("runtime contract '" & RuntimeContractRelPath & "' missing from bundle")
  let exContractPath = exTop / RuntimeContractRelPath
  if not fileExists(exContractPath):
    fail("extracted runtime contract missing: '" & exContractPath & "'")
  let actualContractSha = fileSha256(exContractPath)
  if actualContractSha != mRuntimeContractSha:
    fail("manifest.runtimeContractSha256 '" & mRuntimeContractSha &
         "' != measured extracted contract sha256 '" & actualContractSha & "'")
  let rcVerify = validateRuntimeContractRaw(readFile(exContractPath), mVer)
  if rcVerify.isErr():
    fail("runtime contract binding: " & rcVerify.error)

  # 6. 트리와의 완전 동치 (릴리즈 빌드 측 전수 대조 — 고객측은 미제공).
  if "repo-root" in args.flags:
    let repoRoot = args.flags["repo-root"]
    if not dirExists(repoRoot): usageError("--repo-root '" & repoRoot & "' is not a directory")
    let neutralRes = neutralizeScopeLock(readFile(repoRoot / "data/verification_scope.lock"))
    if neutralRes.isErr():
      fail("cannot derive neutral data/verification_scope.lock from repo: " & neutralRes.error)
    let neutralLock = neutralRes.get()
    let tracked = trackedInputFiles(repoRoot)
    var expected = tracked.mapIt(topDir & "/" & it)
    expected.add(topDir & "/ax")
    expected.add(topDir & "/evidence-verify")
    if mProofsSha.len > 0:
      for a in fileList:
        if a.startsWith(topDir & "/proofs/"): expected.add(a)
    sort(expected, system.cmp[string])
    var actual = fileList
    sort(actual, system.cmp[string])
    if expected != actual:
      var diff = "bundle file set != repo tracked Sec 1b input set + ax (+ proofs payload):"
      let actualSet = actual.toHashSet()
      for e in expected:
        if e notin actualSet: diff.add("\n  missing-in-bundle: " & e)
      let expectedSet = expected.toHashSet()
      for a in actual:
        if a notin expectedSet: diff.add("\n  unexpected-in-bundle: " & a)
      fail(diff)
    for tf in tracked:
      if tf == "data/verification_scope.lock":
        # Compare the bundle lock against the derived topic-neutral template, not the original.
        if readFile(exTop / tf) != neutralLock:
          fail("bundle payload '" & tf & "' differs from the derived neutral lock (byte inequality)")
      elif readFile(repoRoot / tf) != readFile(exTop / tf):
        fail("bundle payload '" & tf & "' differs from the repo tracked file (byte inequality)")
    let (_, diffCode2) = runCmd(gitDiffQuietCmd(repoRoot))
    if diffCode2 != 0:
      fail("--repo-root tree has uncommitted modifications to §1b inputs — comparison base is not the frozen tree")
    ok("tree-equality: bundle payload == repo tracked Sec 1b inputs (byte-exact, set-exact; neutral lock derived)")

  # 7. 실실행 (번들 루트에서 ./ax --version) — libpcre3 dlopen 의존 포함.
  if "run-binary" in args.switches:
    let (vOut, vCode) = runCmd("./ax --version", workingDir = exTop)
    if vCode != 0:
      stderr.writeLine(vOut)
      fail("./ax --version failed inside the extracted bundle (rc=" & $vCode & ")")
    let first = vOut.splitLines().filterIt(it.len > 0)
    if first.len == 0 or first[0].strip() != mTag:
      fail("./ax --version printed '" & (if first.len > 0: first[0].strip() else: "") &
           "' != manifest tag '" & mTag & "'")
    ok("runtime: ./ax --version == " & mTag & " (executed at bundle root)")

  # 8. 오프라인 attestation 검증 (§1b 신뢰 모델 — gh는 --bundle 모드에서도
  #    owner/repo 플래그 그룹을 요구한다(실측). --signer-repo 핀이 서명자 경계).
  if "attestation-bundle" in args.flags:
    let att = args.flags["attestation-bundle"]
    if not fileExists(att): usageError("--attestation-bundle file '" & att & "' not found")
    let (aOut, aCode) = runCmd(
      "gh attestation verify '" & tarball & "' --bundle '" & att &
      "' --repo " & SourceRepository & " --signer-repo " & SourceRepository)
    if aCode != 0:
      stderr.writeLine(aOut)
      fail("offline attestation verification failed (--bundle + --signer-repo " & SourceRepository & " pin)")
    ok("attestation: offline --bundle verify OK (signer repo pinned: " & SourceRepository & ")")

  ok("PASS — SHA256SUMS, manifest↔bundle↔binary binding, §1b layout verified" &
     (if mProofsSha.len > 0: ", proofs payload digest" else: "") &
     (if mVerifierBuildId.len > 0: ", verifier build id " & mVerifierBuildId[0..11] else: "") &
     (if "repo-root" in args.flags: ", tree equality" else: "") &
     (if "attestation-bundle" in args.flags: ", offline attestation" else: "") &
     (if "run-binary" in args.switches: ", runtime" else: ""))
  quit(ExitOk)

when isMainModule:
  let argv = commandLineParams()
  if argv.len == 0: usageError("subcommand required (assemble|verify)")
  case argv[0]
  of "assemble": runAssemble(argv)
  of "verify": runVerify(argv)
  else: usageError("unknown subcommand '" & argv[0] & "'")
{.pop.}
