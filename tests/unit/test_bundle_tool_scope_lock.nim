## Unit tests for the pure helpers of tools/release/bundle_tool.
##
## Covers (#668/#669 packaging layer):
##   (a) neutralizeScopeLock derives a subject-neutral lock: rust_targets == []
##       and vksRust == 0, with kernel_*/vksTotal preserved and canonical key order.
##   (b) malformed JSON fails closed (err, no exception).
##   (c) proofsPayloadSha256 is deterministic and order-independent (sorted) and
##       matches a fixed precomputed value.
##
## No tar/gzip is invoked — only pure functions are exercised.
##
## Run: nim c -r --hints:off --path:src --path:tools \
##        --path:<checksums> tests/unit/test_bundle_tool_scope_lock.nim

import std/[unittest, json, strutils, os, algorithm, tables]
import ../../tools/release/bundle_tool
import ../../tools/release/evidence_verify_bundle

const FixtureLock = """{
  "schema_version": 3,
  "kernel_total": 3,
  "kernel_symbols": ["a.nim::x", "b.nim::y", "c.nim::z"],
  "vksTotal": 2,
  "kernel_exempt_symbols": ["c.nim::z"],
  "rust_targets": [
    {"commit": "deadbeef", "module": "m.rs", "symbol": "s", "signatureHash": "h",
     "specRef": "r", "conditions": ["x"]}
  ],
  "vksRust": 1,
  "last_updated": "runtime-auto",
  "updated_by": "ax scope lock"
}"""

suite "bundle_tool neutral scope lock":

  test "derives neutral lock preserving kernel/vks and clearing rust":
    let r = neutralizeScopeLock(FixtureLock)
    check r.isOk
    let neutral = r.get()
    let p = parseJson(neutral)
    let src = parseJson(FixtureLock)
    check p["rust_targets"].kind == JArray
    check p["rust_targets"].len == 0
    check p["vksRust"].getInt() == 0
    check p["kernel_total"] == src["kernel_total"]
    check p["kernel_symbols"] == src["kernel_symbols"]
    check p["vksTotal"] == src["vksTotal"]
    check p["kernel_exempt_symbols"] == src["kernel_exempt_symbols"]
    check p["last_updated"] == src["last_updated"]
    check p["updated_by"] == src["updated_by"]

  test "neutral lock uses the canonical key order":
    let r = neutralizeScopeLock(FixtureLock)
    check r.isOk
    let p = parseJson(r.get())
    var keys: seq[string] = @[]
    for k in p.keys: keys.add(k)
    check keys == @["schema_version", "kernel_total", "kernel_symbols", "vksTotal",
                    "kernel_exempt_symbols", "rust_targets", "vksRust",
                    "last_updated", "updated_by"]

  test "malformed JSON fails closed":
    let r = neutralizeScopeLock("{not valid json")
    check r.isErr

  test "missing required field fails closed":
    let r = neutralizeScopeLock("""{"schema_version": 3}""")
    check r.isErr

suite "bundle_tool proofs payload digest":

  test "deterministic, order-independent and matches a fixed value":
    let a = @[("proofs/IR/A.olean", 'a'.repeat(64)),
              ("proofs/IR/B.olean", 'b'.repeat(64))]
    let b = @[a[1], a[0]]
    let d1 = proofsPayloadSha256(a)
    let d2 = proofsPayloadSha256(a)
    let d3 = proofsPayloadSha256(b)
    check d1 == d2
    check d1 == d3
    check d1.len == 64
    check d1 == "7256b2055e3fc1615b156208d6336a5613ddc63d1f21418453b91d93bc8e63fd"

suite "bundle_tool proofs assembly plan (#1293)":

  ## The bundled `proofs/lakefile.lean` declares GateInvariants and Generated as
  ## `@[default_target]`, so their sources must travel with the payload or
  ## `lake build` fails inside the extracted bundle. This fixture mirrors that
  ## shape: each required dir carries one module and the root module imports it.
  proc writeFixture(root: string) =
    const BuiltDir = ".lake/build/lib/lean/IR"
    createDir(root / "proofs" / "IR")
    createDir(root / "proofs" / "GateInvariants")
    createDir(root / "proofs" / "Generated")
    createDir(root / BuiltDir)
    for rel in ["proofs/lakefile.lean", "proofs/lean-toolchain", "proofs/IR.lean",
                "proofs/GateInvariants.lean", "proofs/Generated.lean",
                "proofs/IR/RustReferenceExtractor.lean",
                "proofs/GateInvariants/GateData.lean",
                "proofs/Generated/SharedIRHeader.lean"]:
      writeFile(root / rel, "-- fixture " & rel & "\n")
    writeFile(root / BuiltDir / "AxiomIRExpr.olean", "olean")
    writeFile(root / BuiltDir / "AxiomIRExpr.ilean", "ilean")

  test "plan carries every lean_lib the bundled lakefile declares":
    let root = getTempDir() / "bundle_tool_plan_fixture_1293"
    removeDir(root)
    writeFixture(root)
    defer: removeDir(root)
    check proofsPlanIssues(root, root).len == 0
    let plan = collectProofsPlan(root, root)
    var rels: seq[string] = @[]
    for (_, rel) in plan: rels.add(rel)
    for want in ["proofs/lakefile.lean", "proofs/lean-toolchain", "proofs/IR.lean",
                 "proofs/GateInvariants.lean", "proofs/Generated.lean",
                 "proofs/IR/RustReferenceExtractor.lean",
                 "proofs/GateInvariants/GateData.lean",
                 "proofs/Generated/SharedIRHeader.lean",
                 "proofs/.lake/build/lib/lean/IR/AxiomIRExpr.olean"]:
      check want in rels
    var uniq = rels
    uniq.sort()
    let before = uniq.len
    var deduped: seq[string] = @[]
    for r in uniq:
      if deduped.len == 0 or deduped[^1] != r: deduped.add(r)
    check deduped.len == before

  test "a present root module without its module dir fails closed":
    let root = getTempDir() / "bundle_tool_plan_fixture_1293_missing"
    removeDir(root)
    writeFixture(root)
    defer: removeDir(root)
    removeDir(root / "proofs" / "Generated")
    check proofsPlanIssues(root, root).len > 0

  test "a module dir with no *.lean fails closed instead of shipping an empty lib":
    let root = getTempDir() / "bundle_tool_plan_fixture_1293_empty"
    removeDir(root)
    writeFixture(root)
    defer: removeDir(root)
    removeFile(root / "proofs" / "GateInvariants" / "GateData.lean")
    check proofsPlanIssues(root, root).len > 0

suite "bundle_tool runtime contract binding (P3)":
  ## docs/spec/runtime_contract.md §2.2: the shipped runtime contract must be
  ## the v1 schema bound to the release version; anything else fails closed.

  const
    ValidContract = """{
  "schemaVersion": "axiom.runtime-contract.v1",
  "axiomVersion": "0.7.1",
  "components": [{"name": "z3", "requirement": "REQUIRED"}]
}"""

  test "valid v1 contract bound to the release version is accepted":
    let r = validateRuntimeContractRaw(ValidContract, "0.7.1")
    check r.isOk
    check r.get["axiomVersion"].getStr == "0.7.1"

  test "malformed JSON fails closed":
    let r = validateRuntimeContractRaw("{not json", "0.7.1")
    check r.isErr

  test "non-object root fails closed":
    check validateRuntimeContractRaw("[]", "0.7.1").isErr

  test "unknown schemaVersion fails closed":
    let r = validateRuntimeContractRaw(
      ValidContract.replace("axiom.runtime-contract.v1", "axiom.runtime-contract.v2"), "0.7.1")
    check r.isErr
    check "schemaVersion" in r.error

  test "missing or empty axiomVersion fails closed":
    let r = validateRuntimeContractRaw(
      ValidContract.replace("\"axiomVersion\": \"0.7.1\",", "\"axiomVersion\": \"\","), "0.7.1")
    check r.isErr

  test "version not bound to the release version fails closed (contract/release drift)":
    let r = validateRuntimeContractRaw(ValidContract, "0.7.2")
    check r.isErr
    check "release version" in r.error

  test "components must be a non-empty array":
    let r = validateRuntimeContractRaw(
      """{"schemaVersion": "axiom.runtime-contract.v1", "axiomVersion": "0.7.1", "components": []}""",
      "0.7.1")
    check r.isErr
    let r2 = validateRuntimeContractRaw(
      """{"schemaVersion": "axiom.runtime-contract.v1", "axiomVersion": "0.7.1"}""",
      "0.7.1")
    check r2.isErr

suite "bundle_tool capsule policy payload (D5)":
  ## docs/spec/productization_contract.md §1b and §1c D5: the official bundle
  ## must carry the capsule policyScope byte source so `ax cert capsule-export`
  ## works offline from the immutable release assets alone. The policy file is
  ## shipped unmodified as a tracked bundle input and is required at verify.

  test "policy path is declared as the capsule D5 source":
    check BundlePolicyRelPath == "config/policy/merge_admission.json"

  test "bundle input list includes the policy file":
    check BundlePolicyRelPath in BundleInputPaths
    # the policy must be a single exact file, not a whole-directory grab
    check "config/policy" notin BundleInputPaths

  test "bundle required-file list includes the policy file":
    check BundlePolicyRelPath in BundleRequiredFiles

  test "policy path is not a duplicate entry in either list":
    var seen: seq[string] = @[]
    for p in BundleInputPaths:
      check p notin seen
      seen.add p
    seen = @[]
    for p in BundleRequiredFiles:
      check p notin seen
      seen.add p

suite "evidence-verify distribution bundle (B2) pure contract":

  test "runtime/policy/toolchain boundary set is exact and classified":
    # The verifier distribution bundle carries the kernel-leg boundary files
    # unmodified under their checkout-relative paths. The set is closed and
    # each member has exactly one boundary class.
    var paths: seq[string] = @[]
    var classes = initTable[string, string]()
    for row in RuntimeFiles:
      paths.add(row[0])
      classes[row[0]] = row[1]
    check paths.len == 12
    check paths.len == classes.len
    check boundaryOf(".axiom_root") == "runtime"
    check boundaryOf("proofs/lean-toolchain") == "toolchain"
    check boundaryOf("data/policy/z3_binary_checksums.json") == "policy"
    check boundaryOf("data/verification_scope.lock") == "policy"
    check boundaryOf("config/runtime/axiom.runtime-contract.json") == "runtime"
    check boundaryOf("config/policy/merge_admission.json") == "policy"
    check boundaryOf("config/policy/trust_surface_manifest.json") == "policy"
    check boundaryOf("config/policy/epoch_manifest.json") == "policy"
    check boundaryOf("config/policy/landing_required_gateway_tests.json") == "policy"
    check boundaryOf("config/decision_binding.waiver.json") == "policy"
    check boundaryOf("config/trusted_checker_closure.json") == "policy"
    check boundaryOf("config/trusted_writer_set.json") == "policy"
    check boundaryOf("not/a/boundary.txt") == ""
    for group in ["runtime", "policy", "toolchain"]:
      var n = 0
      for row in RuntimeFiles:
        if row[1] == group: inc n
      check n >= 1

  test "boundary paths are relative, traversal-free and unique":
    var seen = initTable[string, bool]()
    for row in RuntimeFiles:
      let p = row[0]
      check p.len > 0
      check not p.startsWith("/")
      check not p.contains("..")
      check not p.contains("\\")
      check not seen.hasKey(p)
      seen[p] = true

  test "version tag grammar: only bare vX.Y.Z is accepted":
    check evBundleVersionTagValid("v0.9.0")
    check evBundleVersionTagValid("v10.20.30")
    check not evBundleVersionTagValid("0.9.0")
    check not evBundleVersionTagValid("v0.9")
    check not evBundleVersionTagValid("v0.9.0-rc1")
    check not evBundleVersionTagValid("v.9.0")
    check not evBundleVersionTagValid("v0.9.")

  test "hex digest grammar":
    check evBundleHexLower(repeat('a', 64), 64)
    check evBundleHexLower(repeat('0', 40), 40)
    check not evBundleHexLower(repeat('A', 64), 64)
    check not evBundleHexLower(repeat('a', 63), 64)
    check not evBundleHexLower("g" & repeat('a', 63), 64)

  test "tar/top-dir naming is derived from the tag":
    check evBundleTopDir("v0.9.0") == "axiom-evidence-verify-v0.9.0-linux-x86_64"
    check evBundleTarName("v0.9.0") == "axiom-evidence-verify-v0.9.0-linux-x86_64.tar.gz"

  test "runtimeDigest is order-independent and content-bound":
    let a = @[("proofs/lean-toolchain", "11"), ("data/policy/z3_binary_checksums.json", "22")]
    let b = @[("data/policy/z3_binary_checksums.json", "22"), ("proofs/lean-toolchain", "11")]
    check runtimeDigest(a) == runtimeDigest(b)
    check runtimeDigest(a).len == 64
    let c = @[("proofs/lean-toolchain", "33"), ("data/policy/z3_binary_checksums.json", "22")]
    check runtimeDigest(a) != runtimeDigest(c)
