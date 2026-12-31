## Rust subject INPUT CONTRACT tests (feat/rust-subject-v1 Phase 1-A).
##
## Contract under test:
##   1. LLBC file-table pre-validation
##      (verification/llbc_to_canonical.validateLlbcFileTable) — one
##      NEGATIVE test per rejection rule (ids present/non-negative/unique,
##      sole-key `Local` non-empty names, path grammar, unique paths,
##      embedded contents; foreign-crate contents ignored) + the measured
##      probe positive. Every rejection is fail-closed with a reason naming
##      the rule and the offending entry.
##   2. File-set equivalence (verification/rust_input_contract) — LLBC local
##      table vs subject `.rs` set: exact path-set equality + per-path
##      sha256; staleness/mismatch/extra-file diagnostics name the offending
##      paths; Cargo.lock/Cargo.toml digests (§10.2 nimble.lock mirror);
##      absent Cargo.lock → fail-closed.
##   3. `.rs` collection parameterization
##      (core/context/run_context.collectSubjectFileSet + rustSourcePolicy)
##      — .rs set collected, Nim set bit-identical to the default call.
##   4. Pipeline wiring — subjectRoot runs the contract FIRST; a contract
##      rejection is outcomeFailClosed with eaMismatch (the dvcNotCurrent
##      staleness axis), never eaInternalError, never verified.
##
## Standalone runner (the three-cases gateway precedent): the Rust subject
## lane has no ax CLI surface yet, so this file runs via
##   nim c -r -d:release tests/unit/test_rust_input_contract.nim
## and is not registered in the Makefile execution boundary.
## Environment gate (explicit skip, not failure): the real-probe suites
## need /tmp/axiom-rust-probe/axiom_rust_probe.llbc.

import std/[unittest, os, osproc, strutils, json, algorithm]

import core/context/run_context
import core/topology/node_filter
import core/crypto/hash_kernel
import core/results
import core/trusted/rust_canonical
import checksums/sha2
import verification/llbc_to_canonical
import verification/rust_input_contract
import verification/extraction_agreement
import verification/rust_rust_pipeline
import cli/rust_lane_cli

const ProbePath = "/tmp/axiom-rust-probe/axiom_rust_probe.llbc"
const ProbeDir = "/tmp/axiom-rust-probe"

let probePresent = fileExists(ProbePath)

if not probePresent:
  echo "SKIP: real probe not found at " & ProbePath &
    " — real-probe suites skipped (explicit skip, not a failure)"

# ─── fixtures — the MEASURED probe files-table shape ────────────────────────

const LibRs = "pub fn synth_add(a: u8, b: u8) -> u8 { a.wrapping_add(b) }\n"
  ## subject source embedded in the fixture LLBC (and written to disk for
  ## the equivalence pass case)

proc baseDoc(): JsonNode =
  ## charon 0.1.281 shape: subject-crate local entry WITH embedded contents
  ## + a foreign std-core entry that ALSO carries the `Local` tag but with
  ## an absolute /rustc/... path and null contents (measured on the probe).
  parseJson("""{
   "charon_version": "0.1.281",
   "has_errors": false,
   "translated": {
    "crate_name": "synth",
    "files": [
     {
      "id": 0,
      "name": {"Local": "src/lib.rs"},
      "crate_name": "synth",
      "contents": "pub fn synth_add(a: u8, b: u8) -> u8 { a.wrapping_add(b) }\n"
     },
     {
      "id": 1,
      "name": {"Local": "/rustc/library/core/src/lib.rs"},
      "crate_name": "core",
      "contents": null
     }
    ]
   }
  }""")

func filesTable(doc: JsonNode): JsonNode =
  doc{"translated"}{"files"}

proc subjectRootWith(files: openArray[tuple[rel: string, body: string]];
    withCargo = true): string =
  ## throwaway subject dir (NOT a git repo → the walkDirRec fallback lane,
  ## same as the real probe dir)
  let root = getTempDir() / "axiom_rust_contract_" & $getCurrentProcessId()
  removeDir(root)
  createDir(root)
  for f in files:
    createDir(root / f.rel.splitFile().dir)
    writeFile(root / f.rel, f.body)
  if withCargo:
    writeFile(root / "Cargo.lock",
      "version = 4\n[[package]]\nname = \"synth\"\nversion = \"0.1.0\"\n")
    writeFile(root / "Cargo.toml",
      "[package]\nname = \"synth\"\nversion = \"0.1.0\"\nedition = \"2021\"\n")
  root

# golden §10.2 digests: sha256 of the RAW sha256 bytes cast as a 32-char
# string (the nimble.lock precedent, run_context.nim) — precomputed values
const LockContent =
  "version = 4\n[[package]]\nname = \"synth\"\nversion = \"0.1.0\"\n"
const GoldenLockDigest = "e60f9d807b7406f09341c8455362872f51ae539322f093af7721eb11d9afefa7"
const GoldenManifestDigest = "054f5c05f951c8c5d1a49444b6e65c2c235b35466301d6c8fb5a58d73ca6a443"
const GoldenLibRsSha256 = "7850d87b996acb175d25f7e8ee2941cce6ee6e7093eb9888f2bca091984c276f"
  ## plain sha256 hex of LibRs (the disk-side digest form, comparable with
  ## sha256Hex of the LLBC-embedded contents)

func rawSha256Bytes(payload: string): array[32, byte] =
  let digest = secureHash(Sha_256, payload)
  for i in 0 .. 31:
    result[i] = byte(digest[i])

# ─── Suite 1: file-table pre-validation — rejection matrix (fail-closed) ────

suite "llbc file-table pre-validation — rejection matrix (reject-not-skip)":

  test "POSITIVE: measured shape → ok; foreign entry excluded from the table":
    let r = validateLlbcFileTable(baseDoc())
    check r.ok
    check r.reason == ""
    check r.entries.len == 1
    check r.entries[0].id == 0
    check r.entries[0].relPath == "src/lib.rs"
    check r.entries[0].contents == LibRs

  test "rule 1a: id missing → reject naming the entry":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0].delete("id")
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("files[0]")
    check r.reason.contains("'id'")

  test "rule 1b: negative id → reject":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"id"} = newJInt(-1)
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("non-negative integer")

  test "rule 1c: non-integer id → reject":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"id"} = newJString("0")
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("'id' must be a present non-negative integer")

  test "rule 2a: subject-crate name not sole-key Local → reject":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"name"} = parseJson(
      """{"NotLocal": "src/lib.rs"}""")
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("sole-key 'Local'")

  test "rule 2b: empty Local path → reject":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"name"} = parseJson("""{"Local": ""}""")
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("non-empty string")

  test "rule 3: duplicate id across the table (foreign entry) → reject":
    var doc = baseDoc()
    doc{"translated"}{"files"}[1]{"id"} = newJInt(0)
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("duplicate file id 0")
    check r.reason.contains("unique across the table")

  test "rule 4: duplicate Local path (subject crate) → reject":
    var doc = baseDoc()
    let dup = parseJson(
      """{"id": 7, "name": {"Local": "src/lib.rs"}, "crate_name": "synth",
          "contents": "x"}""")
    doc{"translated"}{"files"}.elems.add(dup)
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("duplicate Local path 'src/lib.rs'")

  test "rule 5a-1: subject-crate absolute path + string contents → " &
      "embeddedContentAttested (accepted, classified, excluded)":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"name"} = parseJson(
      """{"Local": "/abs/out/private.rs"}""")
    let r = validateLlbcFileTable(doc)
    check r.ok
    check r.entries.len == 0
      # files[0] is no longer a subject source; foreign files[1] skipped
    check r.embedded.len == 1
    check r.embedded[0].index == 0
    check r.embedded[0].rawPath == "/abs/out/private.rs"
    check r.embedded[0].crateName == "synth"
    check r.embedded[0].contentSha256 == sha256Hex(LibRs)
    check r.embedded[0].contentSha256 == GoldenLibRsSha256
    check r.rejection.rule == ""

  test "rule 5a-2: absolute path + null contents → reject (byte-identical " &
      "path_absolute)":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"name"} = parseJson(
      """{"Local": "/abs/out/private.rs"}""")
    doc{"translated"}{"files"}[0]{"contents"} = newJNull()
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("absolute path")
    check r.rejection.rule == "path_absolute"
    check r.rejection.contentSha256 == ""

  test "rule 5a-3: duplicate embedded absolute path → reject":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"name"} = parseJson(
      """{"Local": "/abs/out/private.rs"}""")
    let dup = parseJson(
      """{"id": 7, "name": {"Local": "/abs/out/private.rs"}, "crate_name": "synth",
          "contents": "x"}""")
    doc{"translated"}{"files"}.elems.add(dup)
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("duplicate absolute path '/abs/out/private.rs'")
    check r.rejection.rule == "embedded_path_duplicate"

  test "rule 5b: '..' segment → reject":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"name"} = parseJson(
      """{"Local": "src/../lib.rs"}""")
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("'..' segment")

  test "rule 5c: empty segment → reject":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"name"} = parseJson(
      """{"Local": "src//lib.rs"}""")
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("empty path segment")

  test "rule 5d: non-POSIX separator → reject":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"name"} = parseJson(
      """{"Local": "src\\lib.rs"}""")
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("non-POSIX separator")

  test "rule 5e: '.' segment → reject":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"name"} = parseJson(
      """{"Local": "src/./lib.rs"}""")
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("'.' segment")

  test "rule 6a: subject-crate contents null → reject":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"contents"} = newJNull()
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("'contents' as a string")

  test "rule 6b: subject-crate contents missing → reject":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0].delete("contents")
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("'contents' as a string")

  test "rule 6 policy: foreign entry WITH contents → ignored, never read":
    var doc = baseDoc()
    doc{"translated"}{"files"}[1]{"contents"} = newJString("std source text")
    let r = validateLlbcFileTable(doc)
    check r.ok
    check r.entries.len == 1
    check r.entries[0].relPath == "src/lib.rs"

  test "discriminator: missing translated.crate_name → reject":
    var doc = baseDoc()
    doc{"translated"}.delete("crate_name")
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("crate_name")

  test "discriminator: missing per-entry crate_name → reject":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0].delete("crate_name")
    let r = validateLlbcFileTable(doc)
    check not r.ok
    check r.reason.contains("files[0]")
    check r.reason.contains("'crate_name'")

  test "producer wiring: table violation fails the WHOLE document before " &
      "any consumption (both producers)":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"contents"} = newJNull()
    doc{"translated"}{"fun_decls"} = newJArray()
    let r1 = llbcFunctionToCanonical(doc, "anything")
    check not r1.ok
    check r1.error == rceMalformed
    check r1.reason.startsWith("LLBC files table pre-validation failed:")
    let r2 = llbcAllToCanonical(doc)
    check r2.len == 1
    check not r2[0].ok
    check r2[0].reason.startsWith("LLBC files table pre-validation failed:")

if probePresent:
  suite "llbc file-table pre-validation — real probe (charon 0.1.281)":
    let f = parseLlbcFile(ProbePath)

    test "real probe passes pre-validation; table = the subject crate only":
      check f.ok
      let r = validateLlbcFileTable(f.root)
      check r.ok
      check r.entries.len == 1
      check r.entries[0].relPath == "src/lib.rs"
      check r.entries[0].contents ==
        readFile(ProbeDir / "src" / "lib.rs")
      check r.embedded.len == 0

    test "real probe producer still extracts add_u8 (no regression)":
      let r = llbcFunctionToCanonical(f.root, "add_u8")
      check r.ok
      check r.canonical.sourceIdentity == "src/lib.rs:3:0-5:1"

# ─── Suite 2: input contract — file-set equivalence + Cargo identity ────────

suite "rust subject input contract — file-set equivalence (fail-closed)":

  test "PASS: LLBC table binds exactly to the subject .rs set":
    let root = subjectRootWith([("src/lib.rs", LibRs)])
    defer: removeDir(root)
    let c = rustSubjectInputContract(baseDoc(), root)
    check c.ok
    check c.reason == ""
    check c.localFiles.len == 1
    check c.subjectFiles.len == 1
    check c.subjectFiles[0].relPath == "src/lib.rs"
    check c.subjectFiles[0].sha256 == GoldenLibRsSha256
    check c.usedFallback
    # D1 record structure: same encoders, byte-lex order, finalize
    let expected = finalizeSourceFingerprint(@[
      encodeFingerprintRecord("src/lib.rs", rawSha256Bytes(LibRs))])
    check c.subjectFingerprint == expected

  test "stale source: disk content differs → fail-closed naming the path":
    let root = subjectRootWith([("src/lib.rs",
      "pub fn synth_add(a: u8, b: u8) -> u8 { a.wrapping_add(b).wrapping_add(1) }\n")])
    defer: removeDir(root)
    let c = rustSubjectInputContract(baseDoc(), root)
    check not c.ok
    check c.reason.contains("not current")
    check c.reason.contains("content hash mismatch")
    check c.reason.contains("src/lib.rs")
    check c.reason.contains("llbc=")
    check c.reason.contains("disk=")

  test "new module on disk, absent from LLBC → fail-closed naming it":
    let root = subjectRootWith([("src/lib.rs", LibRs),
                                ("src/extra.rs", "pub fn e() {}\n")])
    defer: removeDir(root)
    let c = rustSubjectInputContract(baseDoc(), root)
    check not c.ok
    check c.reason.contains("missing from the LLBC local table")
    check c.reason.contains("src/extra.rs")

  test "extra file in LLBC, absent on disk → fail-closed naming it":
    var doc = baseDoc()
    let ghost = parseJson(
      """{"id": 5, "name": {"Local": "src/ghost.rs"}, "crate_name": "synth",
          "contents": "pub fn ghost() {}\n"}""")
    doc{"translated"}{"files"}.elems.add(ghost)
    let root = subjectRootWith([("src/lib.rs", LibRs)])
    defer: removeDir(root)
    let c = rustSubjectInputContract(doc, root)
    check not c.ok
    check c.reason.contains("missing from the subject file set")
    check c.reason.contains("src/ghost.rs")

  test "masquerade: subject .rs listed as an absolute embedded entry → " &
      "missingInLlbc fail-closed":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"name"} = parseJson(
      """{"Local": "/abs/src/lib.rs"}""")
    let root = subjectRootWith([("src/lib.rs", LibRs)])
    defer: removeDir(root)
    let c = rustSubjectInputContract(doc, root)
    check not c.ok
    check c.reason.contains("missing from the LLBC local table")
    check c.reason.contains("src/lib.rs")
    check c.embeddedFiles.len == 1
      # classified — but the contract still fails closed: the disk set has
      # no matching relative entry, so the source set cannot silently shrink

  test "§6d propagation: contract ok carries embeddedFiles":
    # vacuous equality (both sides empty) is a documented pass — the Cargo
    # identity pins the subject (see equivalenceProblems). The manifest
    # declares a non-.rs lib target so the cargo lock consistency probe has a
    # target to validate while the subject `.rs` set stays empty.
    let root = subjectRootWith([], withCargo = true)
    defer: removeDir(root)
    createDir(root / "src")
    writeFile(root / "src" / "lib.lib", "not a rust source file\n")
    writeFile(root / "Cargo.toml",
      "[package]\nname = \"synth\"\nversion = \"0.1.0\"\nedition = \"2021\"\n" &
      "[lib]\npath = \"src/lib.lib\"\n")
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"name"} = parseJson(
      """{"Local": "/abs/out/private.rs"}""")
    let c = rustSubjectInputContract(doc, root)
    check c.ok
    check c.localFiles.len == 0
    check c.embeddedFiles.len == 1
    check c.embeddedFiles[0].index == 0
    check c.embeddedFiles[0].rawPath == "/abs/out/private.rs"
    check c.embeddedFiles[0].contentSha256 == sha256Hex(LibRs)

  test "Cargo.lock absent → fail-closed (v1 requires a Cargo crate)":
    let root = subjectRootWith([("src/lib.rs", LibRs)], withCargo = false)
    defer: removeDir(root)
    let c = rustSubjectInputContract(baseDoc(), root)
    check not c.ok
    check c.reason.contains("Cargo.lock absent")

  test "Cargo.toml absent → fail-closed":
    let root = subjectRootWith([("src/lib.rs", LibRs)], withCargo = false)
    writeFile(root / "Cargo.lock", LockContent)
    defer: removeDir(root)
    let c = rustSubjectInputContract(baseDoc(), root)
    check not c.ok
    check c.reason.contains("Cargo.toml absent")

  # ─── issue #1292 — workspace subjects are named, never silently mis-bound ──

  test "declaresWorkspaceTable — the diagnostic predicate (issue #1292)":
    check declaresWorkspaceTable("[workspace]\nmembers = [\"m\"]\n")
    check declaresWorkspaceTable("[package]\nname = \"x\"\n\n[workspace.dependencies]\n")
    check not declaresWorkspaceTable("[package]\nname = \"x\"\n")
    check not declaresWorkspaceTable("")

  test "workspace member subject → the reason names the workspace root " &
      "(issue #1292 failure mode 1)":
    let ws = getTempDir() / "axiom_rust_ws_" & $getCurrentProcessId()
    removeDir(ws)
    defer: removeDir(ws)
    let member = ws / "member"
    createDir(member / "src")
    writeFile(member / "src" / "lib.rs", LibRs)
    writeFile(member / "Cargo.toml",
      "[package]\nname = \"member\"\nversion = \"0.1.0\"\n")
    writeFile(ws / "Cargo.toml",
      "[workspace]\nmembers = [\"member\"]\n")
    writeFile(ws / "Cargo.lock", LockContent)
    let c = rustSubjectInputContract(baseDoc(), member)
    check not c.ok
    check c.reason.contains("Cargo.lock absent")
    check c.reason.contains("workspace member")
    check c.reason.contains(ws & "/Cargo.lock")
    check c.reason.contains("issue #1292")

  test "non-workspace parent (no [workspace] table) keeps the plain reason":
    let ws = getTempDir() / "axiom_rust_nws_" & $getCurrentProcessId()
    removeDir(ws)
    defer: removeDir(ws)
    let member = ws / "member"
    createDir(member / "src")
    writeFile(member / "src" / "lib.rs", LibRs)
    writeFile(ws / "Cargo.toml",
      "[package]\nname = \"outer\"\nversion = \"0.1.0\"\n")
    writeFile(ws / "Cargo.lock", LockContent)
    let c = rustSubjectInputContract(baseDoc(), member)
    check not c.ok
    check c.reason.contains("Cargo.lock absent")
    check not c.reason.contains("workspace member")

suite "rust subject input contract — dep-info binding (the lane's mode)":

  proc depInfoFor(root: string; rels: openArray[string]): string =
    ## Write a rustc-shaped dep-info under the temp root and return its path.
    let p = root / "libsynth.d"
    var line = root / "libsynth.rlib:"
    for rel in rels:
      line.add(" " & root / rel)
    writeFile(p, line & "\n")
    p

  test "cfg-excluded subject file absent from LLBC → ok (dep-info is the " &
      "authoritative input set)":
    let root = subjectRootWith([("src/lib.rs", LibRs),
                                ("src/extra.rs", "pub fn e() {}\n")])
    defer: removeDir(root)
    let dep = depInfoFor(root, ["src/lib.rs"])
    let c = rustSubjectInputContract(baseDoc(), root, dep)
    check c.ok
    check c.reason == ""
    check c.depInfoFiles == @["src/lib.rs"]
    check c.depInfoDigest.len == 64

  test "LLBC local file absent from the dep-info → fail-closed naming it":
    let root = subjectRootWith([("src/lib.rs", LibRs)])
    defer: removeDir(root)
    let dep = depInfoFor(root, ["src/other.rs"])
    let c = rustSubjectInputContract(baseDoc(), root, dep)
    check not c.ok
    check c.reason.contains("missing from the rustc dep-info")
    check c.reason.contains("src/lib.rs")

  test "dep-info subject input missing on disk → fail-closed naming it":
    let root = subjectRootWith([("src/lib.rs", LibRs)])
    defer: removeDir(root)
    let dep = depInfoFor(root, ["src/lib.rs", "src/ghost.rs"])
    let c = rustSubjectInputContract(baseDoc(), root, dep)
    check not c.ok
    check c.reason.contains("missing on disk")
    check c.reason.contains("src/ghost.rs")

  test "embedded content masquerading as subject source → fail-closed":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"name"} = parseJson(
      """{"Local": "/abs/src/lib.rs"}""")
    let root = subjectRootWith([("src/lib.rs", LibRs)])
    defer: removeDir(root)
    let dep = depInfoFor(root, ["src/lib.rs"])
    let c = rustSubjectInputContract(doc, root, dep)
    check not c.ok
    check c.reason.contains("masquerades")
    check c.reason.contains("src/lib.rs")

  test "dep-info absent → fail-closed (never a widened pass)":
    let root = subjectRootWith([("src/lib.rs", LibRs)])
    defer: removeDir(root)
    let c = rustSubjectInputContract(baseDoc(), root, root / "missing.d")
    check not c.ok
    check c.reason.contains("dep-info absent")

  # ─── issue #1292 failure mode 2 — workspace-relative LLBC paths ──────────

  test "workspace-relative LLBC paths over a member subject → the reason " &
      "names the unnormalized prefix (issue #1292 failure mode 2)":
    let root = subjectRootWith([("src/lib.rs", LibRs)])
    defer: removeDir(root)
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"name"} = parseJson(
      """{"Local": "synth/src/lib.rs"}""")
    let dep = depInfoFor(root, ["src/lib.rs"])  # member-relative, as rustc emits
    let c = rustSubjectInputContract(doc, root, dep)
    check not c.ok
    check c.reason.contains("missing from the rustc dep-info")
    check c.reason.contains("workspace-relative LLBC paths")
    check c.reason.contains("'synth/'")
    check c.reason.contains("issue #1292")

  test "a genuinely missing LLBC path does not claim a workspace shape":
    let root = subjectRootWith([("src/lib.rs", LibRs)])
    defer: removeDir(root)
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"name"} = parseJson(
      """{"Local": "gone/src/ghost.rs"}""")
    let dep = depInfoFor(root, ["src/lib.rs"])
    let c = rustSubjectInputContract(doc, root, dep)
    check not c.ok
    check c.reason.contains("missing from the rustc dep-info")
    check not c.reason.contains("workspace-relative LLBC paths")

suite "rust subject input contract — Cargo identity digests (§10.2)":

  test "pre-extraction Cargo preflight refuses lock-less subjects (issue #1732)":
    let missing = subjectRootWith([("src/lib.rs", LibRs)], withCargo = false)
    defer: removeDir(missing)
    let pre = rustSubjectCargoPreflight(missing)
    check not pre.ok
    check pre.reason.contains("Cargo.lock absent")
    writeFile(missing / "Cargo.lock", LockContent)
    writeFile(missing / "Cargo.toml", "[package]\nname = \"synth\"\n")
    removeFile(missing / "Cargo.toml")
    let pre2 = rustSubjectCargoPreflight(missing)
    check not pre2.ok
    check pre2.reason.contains("Cargo.toml absent")
    writeFile(missing / "Cargo.toml",
      "[package]\nname = \"synth\"\nversion = \"0.1.0\"\nedition = \"2021\"\n")
    let pre3 = rustSubjectCargoPreflight(missing)
    check pre3.ok
    check pre3.cargo.lockfileDigest == GoldenLockDigest
    check pre3.cargo.manifestDigest == GoldenManifestDigest

  test "lockfileDigest/manifestDigest mirror the nimble.lock precedent " &
      "(golden values)":
    let root = subjectRootWith([("src/lib.rs", LibRs)])
    defer: removeDir(root)
    let c = rustSubjectInputContract(baseDoc(), root)
    check c.ok
    check c.cargo.lockfileDigest == GoldenLockDigest
    check c.cargo.manifestDigest == GoldenManifestDigest

  test "IDENTICAL DEFINITION cross-check: nimble.lock digest via " &
      "buildVerificationSubject == Cargo.lock digest via the contract":
    let root = subjectRootWith([("src/lib.rs", LibRs)])
    writeFile(root / "nimble.lock", LockContent)
    defer: removeDir(root)
    let subj = buildVerificationSubject(root)
    check subj.isOk()
    let c = rustSubjectInputContract(baseDoc(), root)
    check c.ok
    check subj.get().lockfileDigest == c.cargo.lockfileDigest
    check subj.get().lockfileDigest == GoldenLockDigest

# ─── Suite 3: .rs collection parameterization ───────────────────────────────

suite "collectSubjectFileSet parameterization — .rs lane, Nim lane unchanged":

  test "rustSourcePolicy collects exactly the .rs set (fallback lane)":
    let root = subjectRootWith([("a.rs", "1"), ("sub/b.rs", "2"),
                                ("c.nim", "3"), ("note.txt", "4"),
                                ("target/x.rs", "5")], withCargo = false)
    defer: removeDir(root)
    let rust = collectSubjectFileSet(root, rustSourcePolicy)
    check rust.usedFallback
    check rust.paths.sorted() == @["a.rs", "sub/b.rs"]
    check "target/x.rs" notin rust.paths

  test "default call == explicit nimSourcePolicy call (bit-identical A/B)":
    let root = subjectRootWith([("a.rs", "1"), ("c.nim", "3"),
                                ("d.nims", "4")], withCargo = false)
    defer: removeDir(root)
    let def = collectSubjectFileSet(root)
    let nim = collectSubjectFileSet(root, nimSourcePolicy)
    check def.usedFallback == nim.usedFallback
    check def.paths == nim.paths
    check def.paths.sorted() == @["c.nim", "d.nims"]

  test "rustSourcePolicy extension filtering":
    check isValidSourceNode("src/lib.rs", rustSourcePolicy)
    check not isValidSourceNode("src/lib.nim", rustSourcePolicy)
    check not isValidSourceNode("target/debug/x.rs", rustSourcePolicy)
    check not isValidSourceNode("src/lib.rs", nimSourcePolicy)
    check isValidSourceNode("src/lib.nim", nimSourcePolicy)

# ─── Suite 4: pipeline wiring — contract first, staleness classification ────

suite "rust pipeline — input contract wiring (subjectRoot)":

  test "stale subject → outcomeFailClosed with eaMismatch BEFORE any " &
      "differential (zero partial evidence)":
    let root = subjectRootWith([("src/lib.rs",
      "pub fn changed() {}\n")])
    defer: removeDir(root)
    let outcome = rustSubjectOutcome($baseDoc(), "synth_add",
      subjectRoot = root)
    check outcomeFailClosed(outcome)
    check not outcomeProceedToProof(outcome)
    check not outcomeOutOfScopeUnknown(outcome)
    check not outcome.producer.ok
    check outcome.agreement.verdict == eaMismatch
    check outcome.agreement.verdict != eaInternalError
    check outcome.agreement.nimDigest == ""
    check outcome.agreement.leanDigest == ""
    check outcome.agreement.reason.contains("not current")
    check outcome.agreement.reason.contains("content hash mismatch")

  test "Cargo.lock absent → same fail-closed staleness lane":
    let root = subjectRootWith([("src/lib.rs", LibRs)], withCargo = false)
    defer: removeDir(root)
    let outcome = rustSubjectOutcome($baseDoc(), "synth_add",
      subjectRoot = root)
    check outcomeFailClosed(outcome)
    check outcome.agreement.verdict == eaMismatch
    check outcome.agreement.reason.contains("Cargo.lock absent")

  test "table violation surfaces through the pipeline (pre-validation " &
      "prefix preserved)":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0].delete("contents")
    let root = subjectRootWith([("src/lib.rs", LibRs)])
    defer: removeDir(root)
    let outcome = rustSubjectOutcome($doc, "synth_add", subjectRoot = root)
    check outcomeFailClosed(outcome)
    check outcome.agreement.verdict == eaMismatch
    check outcome.agreement.reason.contains(
      "LLBC files table pre-validation failed:")
    check outcome.agreement.reason.contains("'contents'")

  test "§6d outcome wiring: embeddedFiles survive a later contract " &
      "sub-check refusal (the file table itself passed)":
    var doc = baseDoc()
    doc{"translated"}{"files"}[0]{"name"} = parseJson(
        """{"Local": "/abs/out/private.rs"}""")
    let root = subjectRootWith([("src/lib.rs", LibRs)])
    defer: removeDir(root)
    let outcome = rustSubjectOutcome($doc, "synth_add", subjectRoot = root)
    check outcomeFailClosed(outcome)
    check outcome.agreement.verdict == eaMismatch
    check outcome.agreement.reason.contains("missing from the LLBC local table")
      # the masquerade fail-closed holds: the disk set keeps src/lib.rs, so
      # the source set cannot silently shrink
    check outcome.embeddedFiles.len == 1
    check outcome.embeddedFiles[0].index == 0
    check outcome.embeddedFiles[0].rawPath == "/abs/out/private.rs"
    check outcome.embeddedFiles[0].contentSha256 == sha256Hex(LibRs)
    check outcome.rejection.rule == ""
      # no files-table violation — the attestation stands, the verdict fails

  test "no subjectRoot → legacy behavior preserved (contract skipped)":
    let outcome = rustSubjectOutcome($baseDoc(), "synth_add")
    # producer runs (no contract): empty fun_decls → not-found rejection,
    # the PRE-EXISTING producer classification (eaInternalError axis)
    check not outcome.producer.ok
    check outcome.agreement.verdict == eaInternalError

suite "rust workspace subject resolution — issue #1731":
  func wsMember(name, dir, rel: string; lib: bool): RustWorkspaceMember =
    RustWorkspaceMember(name: name, packageDir: dir, memberRel: rel, hasLib: lib)

  test "isRustCargoPackageToken — closed cargo package token grammar":
    check isRustCargoPackageToken("rustls")
    check isRustCargoPackageToken("rustls-util")
    check isRustCargoPackageToken("a_b.c")
    check not isRustCargoPackageToken("")
    check not isRustCargoPackageToken("-evil")
    check not isRustCargoPackageToken("pkg;rm")
    check not isRustCargoPackageToken("pkg name")
    check not isRustCargoPackageToken("pkg\"x")

  test "normalizeWorkspaceLlbcPath — member-relative prefixing + idempotence":
    check normalizeWorkspaceLlbcPath("src/conn/mod.rs", "rustls") ==
      "rustls/src/conn/mod.rs"
    check normalizeWorkspaceLlbcPath("rustls/src/conn/mod.rs", "rustls") ==
      "rustls/src/conn/mod.rs"
    check normalizeWorkspaceLlbcPath("src/lib.rs", "") == "src/lib.rs"
    check normalizeWorkspaceLlbcPath("/abs/out.rs", "rustls") == "/abs/out.rs"

  test "selectRustWorkspacePackage — legacy non-workspace subject keeps the " &
      "single-crate path":
    let info = RustWorkspaceInfo(ok: true, isWorkspace: false,
      workspaceRoot: "/w/single")
    let sel = selectRustWorkspacePackage(info, "/w/single",
      @["src/lib.rs"], @["crate::f"])
    check sel.ok and not sel.isWorkspace
    check sel.workspaceRoot == "/w/single"
    check sel.packageName == ""
    check sel.packageDir == "/w/single"

  test "selectRustWorkspacePackage — workspace root maps declared modules to " &
      "the member package":
    let info = RustWorkspaceInfo(ok: true, isWorkspace: true,
      workspaceRoot: "/w",
      members: @[wsMember("bogo", "/w/bogo", "bogo", false),
                 wsMember("rustls", "/w/rustls", "rustls", true),
                 wsMember("rustls-util", "/w/rustls-util", "rustls-util", true)])
    let sel = selectRustWorkspacePackage(info, "/w",
      @["rustls/src/conn/mod.rs", "rustls/src/x509.rs"],
      @["rustls::conn::IoState::peer_has_closed", "rustls::x509::DER_SEQUENCE_TAG"])
    check sel.ok and sel.isWorkspace
    check sel.workspaceRoot == "/w"
    check sel.packageName == "rustls"
    check sel.packageDir == "/w/rustls"
    check sel.memberRel == "rustls"

  test "selectRustWorkspacePackage — member directory subject selects that " &
      "member":
    let info = RustWorkspaceInfo(ok: true, isWorkspace: true,
      workspaceRoot: "/w",
      members: @[wsMember("bogo", "/w/bogo", "bogo", false),
                 wsMember("rustls", "/w/rustls", "rustls", true)])
    let sel = selectRustWorkspacePackage(info, "/w/rustls", @[], @[])
    check sel.ok and sel.isWorkspace
    check sel.packageName == "rustls"
    check sel.packageDir == "/w/rustls"
    check sel.workspaceRoot == "/w"
    let missing = selectRustWorkspacePackage(info, "/w/nope", @[], @[])
    check not missing.ok
    check missing.reason.contains("not a member")

  test "selectRustWorkspacePackage — member-relative module falls back to the " &
      "symbol crate prefix":
    let info = RustWorkspaceInfo(ok: true, isWorkspace: true,
      workspaceRoot: "/w",
      members: @[wsMember("rustls", "/w/rustls", "rustls", true),
                 wsMember("rustls-util", "/w/rustls-util", "rustls-util", true)])
    let sel = selectRustWorkspacePackage(info, "/w",
      @["src/conn/mod.rs"], @["rustls::conn::IoState::peer_has_closed"])
    check sel.ok and sel.packageName == "rustls"

  test "selectRustWorkspacePackage — multi-package batch fails closed; a " &
      "single --target disambiguates":
    let info = RustWorkspaceInfo(ok: true, isWorkspace: true,
      workspaceRoot: "/w",
      members: @[wsMember("rustls", "/w/rustls", "rustls", true),
                 wsMember("rustls-util", "/w/rustls-util", "rustls-util", true)])
    let multiMods = @["rustls/src/lib.rs", "rustls-util/src/lib.rs"]
    let multiSyms = @["rustls::a", "rustls_util::b"]
    let bad = selectRustWorkspacePackage(info, "/w", multiMods, multiSyms)
    check not bad.ok
    check bad.reason.contains("multiple cargo workspace packages")
    check bad.reason.contains("rustls")
    check bad.reason.contains("rustls-util")
    let single = selectRustWorkspacePackage(info, "/w", multiMods, multiSyms,
      "rustls_util::b")
    check single.ok and single.packageName == "rustls-util"

  test "selectRustWorkspacePackage — a selected package without a lib target " &
      "fails closed":
    let info = RustWorkspaceInfo(ok: true, isWorkspace: true,
      workspaceRoot: "/w",
      members: @[wsMember("bogo", "/w/bogo", "bogo", false)])
    let sel = selectRustWorkspacePackage(info, "/w",
      @["bogo/src/main.rs"], @["bogo::main"])
    check not sel.ok
    check sel.reason.contains("no library target")

  test "selectRustWorkspacePackage — failed discovery propagates the " &
      "fail-closed reason":
    let info = RustWorkspaceInfo(ok: false, reason: "cargo metadata failed")
    let sel = selectRustWorkspacePackage(info, "/w", @["src/lib.rs"], @["x::f"])
    check not sel.ok
    check sel.reason == "cargo metadata failed"

  test "discoverRustWorkspace — non-workspace subject returns the legacy path " &
      "without a cargo probe":
    let root = getTempDir() / "axiom_rust_ws_solo_" & $getCurrentProcessId()
    removeDir(root)
    createDir(root)
    defer: removeDir(root)
    writeFile(root / "Cargo.toml",
      "[package]\nname = \"solo\"\nversion = \"0.1.0\"\n")
    let info = discoverRustWorkspace(root)
    check info.ok and not info.isWorkspace
    check info.workspaceRoot.len > 0
    check info.members.len == 0

  test "discoverRustWorkspace — clean temp workspace measures members via " &
      "cargo metadata":
    if findExe("cargo").len == 0:
      echo "  SKIP: cargo unavailable (live workspace discovery not measured)"
    else:
      let ws = getTempDir() / "axiom_rust_ws_live_" & $getCurrentProcessId()
      removeDir(ws)
      defer: removeDir(ws)
      createDir(ws / "m1" / "src")
      createDir(ws / "m2" / "src")
      writeFile(ws / "Cargo.toml",
        "[workspace]\nmembers = [\"m1\", \"m2\"]\n" &
        "default-members = [\"m1\"]\nresolver = \"2\"\n")
      writeFile(ws / "m1" / "Cargo.toml",
        "[package]\nname = \"m-one\"\nversion = \"0.1.0\"\nedition = \"2021\"\n")
      writeFile(ws / "m1" / "src" / "lib.rs", "pub fn f() -> u8 { 1 }\n")
      writeFile(ws / "m2" / "Cargo.toml",
        "[package]\nname = \"m-two\"\nversion = \"0.1.0\"\nedition = \"2021\"\n")
      writeFile(ws / "m2" / "src" / "lib.rs", "pub fn g() -> u8 { 2 }\n")
      let info = discoverRustWorkspace(ws)
      check info.ok and info.isWorkspace
      check info.members.len == 2
      # workspace_default_members is validated and decoded to member names for
      # diagnostics, and is recorded without any physical path.
      check info.defaultMembers == @["m-one"]
      # metadata is output-neutral: no Cargo.lock was created in the workspace.
      check not fileExists(ws / "Cargo.lock")
      let sel = selectRustWorkspacePackage(info, ws,
        @["m1/src/lib.rs"], @["m_one::f"])
      check sel.ok and sel.packageName == "m-one" and sel.memberRel == "m1"
      # default-members never widens or narrows selection: the member-directory
      # subject m2 still resolves to its owning package.
      let selMember = selectRustWorkspacePackage(info, ws / "m2", @[], @[])
      check selMember.ok and selMember.packageName == "m-two"
      let selMissing = selectRustWorkspacePackage(info, ws / "nope", @[], @[])
      check not selMissing.ok

suite "rust cargo authority and zero-footprint guard — issue #1737":
  proc metaFixture(): JsonNode =
    parseJson("""{
      "workspace_root": "/w",
      "workspace_members": ["p1", "p2"],
      "workspace_default_members": ["p1"],
      "resolve": null,
      "packages": [
        {"id": "p1", "name": "root", "manifest_path": "/w/Cargo.toml",
         "targets": [{"kind": ["lib"]}]},
        {"id": "p2", "name": "m", "manifest_path": "/w/m/Cargo.toml",
         "targets": [{"kind": ["lib"]}]}
      ]
    }""")

  proc validMeta(): JsonNode = metaFixture()

  proc makeCargoSubject(root, manifestVersion, lockVersion: string) =
    removeDir(root)
    createDir(root / "src")
    writeFile(root / "Cargo.toml",
      "[package]\nname = \"synth\"\nversion = \"" & manifestVersion &
      "\"\nedition = \"2021\"\n[lib]\npath = \"src/lib.rs\"\n")
    writeFile(root / "Cargo.lock",
      "version = 4\n[[package]]\nname = \"synth\"\nversion = \"" &
      lockVersion & "\"\n")
    writeFile(root / "src" / "lib.rs", LibRs)

  test "parseRustCargoMetadataJson accepts the last JSON object line after warnings":
    let parsed = parseRustCargoMetadataJson(
      "warning: something\n{\"old\": 1}\n{\"new\": 2}\n")
    check parsed.ok
    check parsed.meta{"new"}.getInt() == 2

  test "parseRustCargoMetadataJson accepts a whole multi-line JSON object":
    let parsed = parseRustCargoMetadataJson("{\n  \"workspace_root\": \"/w\"\n}\n")
    check parsed.ok
    check parsed.meta{"workspace_root"}.getStr() == "/w"

  test "parseRustCargoMetadataJson rejects array-wrapped, scalar and empty output":
    check not parseRustCargoMetadataJson("[{\"workspace_root\": \"/w\"}]").ok
    check not parseRustCargoMetadataJson("\"just a string\"").ok
    check not parseRustCargoMetadataJson("").ok
    check not parseRustCargoMetadataJson("   \n  ").ok
    check not parseRustCargoMetadataJson("noise {\"a\": 1}").ok

  test "validateRustCargoMetadata positive: resolve null, members, default names":
    let r = validateRustCargoMetadata(validMeta(), "/w")
    check r.ok
    check r.reason == ""
    check r.workspaceRoot == "/w"
    check r.members.len == 2
    check r.members[0].name == "root"
    check r.members[0].memberRel == ""
    check r.members[1].name == "m"
    check r.members[1].memberRel == "m"
    check r.defaultMembers == @["root"]

  test "validateRustCargoMetadata rejects a missing or non-null resolve key":
    var a = validMeta()
    a.delete("resolve")
    let ra = validateRustCargoMetadata(a, "/w")
    check not ra.ok
    check ra.reason.contains("no resolve key")
    var b = validMeta()
    b["resolve"] = newJObject()
    let rb = validateRustCargoMetadata(b, "/w")
    check not rb.ok
    check rb.reason.contains("resolve is not null")
    var c = validMeta()
    c["resolve"] = newJArray()
    let rc = validateRustCargoMetadata(c, "/w")
    check not rc.ok
    check rc.reason.contains("resolve is not null")

  test "validateRustCargoMetadata rejects structural deviations fail-closed":
    var a = validMeta()
    a["workspace_root"] = %""
    check not validateRustCargoMetadata(a, "/w").ok
    var b = validMeta()
    let rb = validateRustCargoMetadata(b, "/other")
    check not rb.ok
    check rb.reason.contains("workspace_root !=")
    var c = validMeta()
    c.delete("workspace_members")
    let rc = validateRustCargoMetadata(c, "/w")
    check not rc.ok
    check rc.reason.contains("no workspace_members array")
    var d = validMeta()
    d["workspace_members"] = newJArray()
    let rd = validateRustCargoMetadata(d, "/w")
    check not rd.ok
    check rd.reason.contains("no workspace members")
    var e = validMeta()
    e["workspace_members"].elems.add(%"p1")
    let re = validateRustCargoMetadata(e, "/w")
    check not re.ok
    check re.reason.contains("duplicate member id")
    var f = validMeta()
    f["packages"] = newJArray()
    let rf = validateRustCargoMetadata(f, "/w")
    check not rf.ok
    check rf.reason.contains("no packages")

  test "validateRustCargoMetadata rejects missing/malformed workspace_default_members":
    var a = validMeta()
    a.delete("workspace_default_members")
    let ra = validateRustCargoMetadata(a, "/w")
    check not ra.ok
    check ra.reason.contains("no workspace_default_members")
    var b = validMeta()
    b["workspace_default_members"] = newJObject()
    let rb = validateRustCargoMetadata(b, "/w")
    check not rb.ok
    check rb.reason.contains("no workspace_default_members")
    var c = validMeta()
    c["workspace_default_members"] = %*[1]
    let rc = validateRustCargoMetadata(c, "/w")
    check not rc.ok
    check rc.reason.contains("non-string or empty member id")
    var d = validMeta()
    d["workspace_default_members"] = %*["p1", "p1"]
    let rd = validateRustCargoMetadata(d, "/w")
    check not rd.ok
    check rd.reason.contains("workspace_default_members carries a duplicate")
    var e = validMeta()
    e["workspace_default_members"] = %*["ghost"]
    let re = validateRustCargoMetadata(e, "/w")
    check not re.ok
    check re.reason.contains("member absent from workspace_members")

  test "validateRustCargoMetadata rejects package/member inconsistencies":
    var a = validMeta()
    a["packages"].elems[0]["id"] = %"p3"
    let ra = validateRustCargoMetadata(a, "/w")
    check not ra.ok
    check ra.reason.contains("not a workspace member")

    var b = validMeta()
    b["packages"].elems[1]["id"] = %"p1"
    let rb = validateRustCargoMetadata(b, "/w")
    check not rb.ok
    check rb.reason.contains("duplicate package id")

    var c = validMeta()
    c["packages"].elems[1]["name"] = %"root"
    let rc = validateRustCargoMetadata(c, "/w")
    check not rc.ok
    check rc.reason.contains("duplicate package name")

    var d = validMeta()
    d["packages"].elems[1]["manifest_path"] = %"/w/Cargo.toml"
    let rd = validateRustCargoMetadata(d, "/w")
    check not rd.ok
    check rd.reason.contains("duplicate manifest_path")

    var e = validMeta()
    e["packages"].elems[0].delete("name")
    let re = validateRustCargoMetadata(e, "/w")
    check not re.ok
    check re.reason.contains("no name/manifest_path")

    var f = validMeta()
    f["packages"].elems.delete(1)
    let rf = validateRustCargoMetadata(f, "/w")
    check not rf.ok
    check rf.reason.contains("no package entry")

    var g = validMeta()
    g["packages"].elems[1]["manifest_path"] = %"/other/Cargo.toml"
    let rg = validateRustCargoMetadata(g, "/w")
    check not rg.ok
    check rg.reason.contains("no workspace-relative directory")

    var h = validMeta()
    h["packages"].elems[0].delete("targets")
    let rh = validateRustCargoMetadata(h, "/w")
    check not rh.ok
    check rh.reason.contains("no targets array")

    var i = validMeta()
    i["packages"].elems[1]["targets"] = %*[{"kind": ["bin"]}]
    let ri = validateRustCargoMetadata(i, "/w")
    check ri.ok
    check ri.members[0].hasLib
    check not ri.members[1].hasLib

  test "cargo metadata and lock probe commands carry the authority flags":
    let metaCmd = rustCargoMetadataCommand("/w/Cargo.toml")
    check metaCmd.contains("cargo metadata")
    check metaCmd.contains("--no-deps")
    check metaCmd.contains("--format-version 1")
    check metaCmd.contains("--locked")
    check metaCmd.contains("--offline")
    check metaCmd.contains("--manifest-path")
    let probeCmd = rustCargoLockProbeCommand("/w/Cargo.toml")
    check probeCmd.contains("cargo update --workspace")
    check probeCmd.contains("--locked")
    check probeCmd.contains("--offline")
    check probeCmd.contains("--manifest-path")

  test "classifyRustCargoLockProbe names stale, timeout, toolchain, parse and offline cases":
    let ok = classifyRustCargoLockProbe(0, "")
    check ok.ok and ok.reason == ""
    let staleNightly = classifyRustCargoLockProbe(101,
      "error: cannot update the lock file \"/w/Cargo.lock\" because --locked was passed to prevent this")
    check not staleNightly.ok
    check staleNightly.reason.contains("stale or out of sync")
    let staleLegacy = classifyRustCargoLockProbe(101,
      "error: the lock file /w/Cargo.lock needs to be updated but --locked was passed to prevent this")
    check not staleLegacy.ok
    check staleLegacy.reason.contains("stale or out of sync")
    let createRefusal = classifyRustCargoLockProbe(101,
      "error: cannot create the lock file \"/w/Cargo.lock\" because --locked was passed")
    check not createRefusal.ok
    check createRefusal.reason.contains("stale or out of sync")
    let timeout = classifyRustCargoLockProbe(-1, "")
    check not timeout.ok
    check timeout.reason.contains("timed out or cargo is unspawnable")
    let newer = classifyRustCargoLockProbe(101,
      "error: lock file version 4 requires `-Znext-lockfile-bump`")
    check not newer.ok
    check newer.reason.contains("requires a newer cargo")
    let badManifest = classifyRustCargoLockProbe(101,
      "error: failed to parse manifest at `/w/Cargo.toml`")
    check not badManifest.ok
    check badManifest.reason.contains("Cargo.toml could not be parsed")
    let badLock = classifyRustCargoLockProbe(101,
      "error: failed to parse lock file at: /w/Cargo.lock")
    check not badLock.ok
    check badLock.reason.contains("Cargo.lock is malformed")
    let offline = classifyRustCargoLockProbe(101,
      "error: no matching package named `foo` found\nlocation searched: registry `crates-io`\nrequired by package `synth`")
    check not offline.ok
    check offline.reason.contains("local cargo registry cache unavailable")
    let generic = classifyRustCargoLockProbe(101, "error: something else")
    check not generic.ok
    check generic.reason.contains("could not be verified offline")

  test "rustFootprintDriftReason names each drift class and is empty when equal":
    let base = RustSubjectFootprint(ok: true, cargoLockPresent: true,
      cargoLockDigest: "aa", cargoManifestDigest: "bb",
      treeStatusMode: "walk", treeStatusDigest: "cc")
    check rustFootprintDriftReason(base, base) == ""
    var lockCreated = base
    lockCreated.cargoLockPresent = true
    lockCreated.cargoLockDigest = "dd"
    check rustFootprintDriftReason(
      RustSubjectFootprint(ok: true, cargoLockPresent: false,
        cargoManifestDigest: "bb", treeStatusMode: "walk",
        treeStatusDigest: "cc"), lockCreated).contains("Cargo.lock created")
    var lockRemoved = base
    lockRemoved.cargoLockPresent = false
    lockRemoved.cargoLockDigest = ""
    check rustFootprintDriftReason(base, lockRemoved).contains(
      "Cargo.lock removed")
    var lockChanged = base
    lockChanged.cargoLockDigest = "dd"
    check rustFootprintDriftReason(base, lockChanged).contains(
      "Cargo.lock content changed")
    var manChanged = base
    manChanged.cargoManifestDigest = "ee"
    check rustFootprintDriftReason(base, manChanged).contains(
      "Cargo.toml content changed")
    var treeChanged = base
    treeChanged.treeStatusDigest = "ff"
    check rustFootprintDriftReason(base, treeChanged).contains(
      "subject tree status changed")
    var modeChanged = base
    modeChanged.treeStatusMode = "git"
    check rustFootprintDriftReason(base, modeChanged).contains(
      "subject tree status changed")
    var badPre = base
    badPre.ok = false
    badPre.reason = "cannot read Cargo.lock"
    check rustFootprintDriftReason(badPre, base).contains(
      "unmeasurable before the run")
    var badPost = base
    badPost.ok = false
    badPost.reason = "git status failed (exit 128)"
    check rustFootprintDriftReason(base, badPost).contains(
      "unmeasurable after the run")

  test "captureRustSubjectFootprint walk mode: unchanged passes; lock, manifest and file edits drift":
    let root = getTempDir() / "axiom_fp_walk_" & $getCurrentProcessId()
    makeCargoSubject(root, "0.1.0", "0.1.0")
    defer: removeDir(root)
    let pre = captureRustSubjectFootprint(root)
    check pre.ok
    check pre.cargoLockPresent
    check pre.cargoLockDigest.len == 64
    check pre.cargoManifestDigest.len == 64
    check pre.treeStatusMode == "walk"
    let post = captureRustSubjectFootprint(root)
    check post.ok
    check rustFootprintDriftReason(pre, post) == ""
    writeFile(root / "Cargo.lock", readFile(root / "Cargo.lock") & "\n# edit\n")
    let lockEdit = captureRustSubjectFootprint(root)
    let lockDrift = rustFootprintDriftReason(pre, lockEdit)
    check lockDrift.contains("Cargo.lock content changed")
    check lockDrift.contains("subject tree status changed")
    writeFile(root / "Cargo.toml", readFile(root / "Cargo.toml") & "\n# edit\n")
    let manEdit = captureRustSubjectFootprint(root)
    check rustFootprintDriftReason(pre, manEdit).contains(
      "Cargo.toml content changed")
    let beforeFile = captureRustSubjectFootprint(root)
    writeFile(root / "src" / "extra.rs", "pub fn extra() {}\n")
    let afterFile = captureRustSubjectFootprint(root)
    check rustFootprintDriftReason(beforeFile, afterFile).contains(
      "subject tree status changed")
    removeFile(root / "Cargo.lock")
    let removed = captureRustSubjectFootprint(root)
    check rustFootprintDriftReason(beforeFile, removed).contains(
      "Cargo.lock removed")
    removeDir(root / "src")
    check not captureRustSubjectFootprint(root / "missing").ok

  test "captureRustSubjectFootprint git mode tracks status and diff separately":
    if findExe("git").len == 0:
      echo "  SKIP: git unavailable (live git footprint not measured)"
    else:
      let repo = getTempDir() / "axiom_fp_git_" & $getCurrentProcessId()
      removeDir(repo)
      createDir(repo / "src")
      makeCargoSubject(repo, "0.1.0", "0.1.0")
      defer: removeDir(repo)
      discard execCmd("git -C " & repo & " init -q")
      discard execCmd("git -C " & repo & " config user.email test@example.invalid")
      discard execCmd("git -C " & repo & " config user.name test")
      discard execCmd("git -C " & repo & " add -A")
      discard execCmd("git -C " & repo & " commit -q -m init")
      let clean = captureRustSubjectFootprint(repo)
      check clean.ok
      check clean.treeStatusMode == "git"
      let clean2 = captureRustSubjectFootprint(repo)
      check rustFootprintDriftReason(clean, clean2) == ""
      # further edit to an already-dirty tracked file must still drift (status
      # alone cannot see this; the diff half catches it).
      writeFile(repo / "src" / "lib.rs", "pub fn f() -> u8 { 2 }\n")
      let dirty1 = captureRustSubjectFootprint(repo)
      check rustFootprintDriftReason(clean, dirty1).contains(
        "subject tree status changed")
      writeFile(repo / "src" / "lib.rs", "pub fn f() -> u8 { 3 }\n")
      let dirty2 = captureRustSubjectFootprint(repo)
      check rustFootprintDriftReason(dirty1, dirty2).contains(
        "subject tree status changed")
      writeFile(repo / "untracked.txt", "new\n")
      let dirty3 = captureRustSubjectFootprint(repo)
      check rustFootprintDriftReason(dirty2, dirty3).contains(
        "subject tree status changed")

  test "verifyRustCargoLockConsistent: clean vs stale vs absent lock (zero-footprint)":
    if findExe("cargo").len == 0:
      echo "  SKIP: cargo unavailable (live lock consistency not measured)"
    else:
      let root = getTempDir() / "axiom_lock_probe_" & $getCurrentProcessId()
      makeCargoSubject(root, "0.1.0", "0.1.0")
      defer: removeDir(root)
      let lockBefore = sha256Hex(readFile(root / "Cargo.lock"))
      let pre = rustSubjectCargoPreflight(root)
      check pre.ok
      check pre.cargo.lockfileDigest == GoldenLockDigest
      check pre.cargo.manifestDigest.len == 64
      check sha256Hex(readFile(root / "Cargo.lock")) == lockBefore
      check rustSubjectInputContract(baseDoc(), root).ok

      writeFile(root / "Cargo.toml",
        "[package]\nname = \"synth\"\nversion = \"0.2.0\"\nedition = \"2021\"\n" &
        "[lib]\npath = \"src/lib.rs\"\n")
      let staleBefore = sha256Hex(readFile(root / "Cargo.lock"))
      let stale = verifyRustCargoLockConsistent(root)
      check not stale.ok
      check stale.reason.contains("stale or out of sync")
      check sha256Hex(readFile(root / "Cargo.lock")) == staleBefore
      let stalePre = rustSubjectCargoPreflight(root)
      check not stalePre.ok
      check stalePre.reason.contains("stale or out of sync")
      check sha256Hex(readFile(root / "Cargo.lock")) == staleBefore

      removeFile(root / "Cargo.lock")
      let absent = verifyRustCargoLockConsistent(root)
      check not absent.ok
      check absent.reason.contains("Cargo.lock absent")
      check not fileExists(root / "Cargo.lock")
      let absentPre = rustSubjectCargoPreflight(root)
      check not absentPre.ok
      check absentPre.reason.contains("Cargo.lock absent")
      check not fileExists(root / "Cargo.lock")

      writeFile(root / "Cargo.lock", "version = 4\n")
      removeFile(root / "Cargo.toml")
      let noManifest = verifyRustCargoLockConsistent(root)
      check not noManifest.ok
      check noManifest.reason.contains("Cargo.toml absent")

if probePresent:
  suite "rust pipeline — input contract wiring (real probe)":
    let probeText = readFile(ProbePath)

    test "real measured binding: contract passes → outcome proceeds to " &
          "proof (contents byte-identical to disk, measured)":
      let outcome = rustSubjectOutcome(probeText, "add_u8",
        subjectRoot = ProbeDir)
      check outcomeProceedToProof(outcome)
      check not outcomeFailClosed(outcome)
      check outcome.agreement.verdict == eaAgree
      check outcome.agreement.nimDigest.len == 64

    test "real stale binding: modified subject copy → eaMismatch, no " &
        "differential":
      let root = subjectRootWith([("src/lib.rs",
        "pub fn add_u8(a: u8, b: u8) -> u8 { a.wrapping_add(b).wrapping_add(1) }\n")])
      defer: removeDir(root)
      let outcome = rustSubjectOutcome(probeText, "add_u8",
        subjectRoot = root)
      check outcomeFailClosed(outcome)
      check outcome.agreement.verdict == eaMismatch
      check outcome.agreement.nimDigest == ""

# ─── issue #1731 — workspace subjects: member directory root ────────────────
# (resolveLaneModule lives in cli/rust_lane_cli; the workspace-member-root
#  cases live here because this file is the allowlisted Rust subject-input
#  contract suite and test_lane_module_resolution.nim stays untouched.)

suite "resolveLaneModule — workspace member roots (issue #1731)":

  test "workspace-relative lock module resolves under the workspace root " &
      "with the member package dir present":
    let base = getTempDir() / "lane_module_resolution_ws_rel"
    removeDir(base)
    createDir(base / "rustls" / "src" / "conn")
    writeFile(base / "rustls" / "src" / "conn" / "mod.rs", "workspace module\n")
    check resolveLaneModule("rustls/src/conn/mod.rs", base, base / "repo",
                            base / "rustls") ==
      base / "rustls" / "src" / "conn" / "mod.rs"

  test "member-relative lock module resolves under the member package dir":
    let base = getTempDir() / "lane_module_resolution_member_rel"
    removeDir(base)
    createDir(base / "rustls" / "src" / "conn")
    writeFile(base / "rustls" / "src" / "conn" / "mod.rs", "member module\n")
    check resolveLaneModule("src/conn/mod.rs", base, base / "repo",
                            base / "rustls") ==
      base / "rustls" / "src" / "conn" / "mod.rs"

  test "member fallback src/lib.rs resolves when the workspace root has none":
    let base = getTempDir() / "lane_module_resolution_member_fallback"
    removeDir(base)
    createDir(base / "rustls" / "src")
    writeFile(base / "rustls" / "src" / "lib.rs", "member lib\n")
    check resolveLaneModule("src/missing.rs", base, base / "repo",
                            base / "rustls") ==
      base / "rustls" / "src" / "lib.rs"

  test "same module path as DISTINCT files in workspace root and member dir " &
      "fails closed":
    let base = getTempDir() / "lane_module_resolution_member_ambiguous"
    removeDir(base)
    createDir(base / "rustls" / "src")
    createDir(base / "src")
    writeFile(base / "src" / "same.rs", "root copy\n")
    writeFile(base / "rustls" / "src" / "same.rs", "member copy\n")
    check resolveLaneModule("src/same.rs", base, base / "repo",
                            base / "rustls") == ""
