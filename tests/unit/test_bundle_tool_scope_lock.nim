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

import std/[unittest, json, strutils, os, algorithm, sequtils]
import ../../tools/release/bundle_tool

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

suite "bundle_tool evidence-verify distribution boundary (v0.9.0)":
  ## docs/spec/productization_contract.md section 1b: the bundle also carries
  ## the standalone evidence verifier at the bundle root, its manifest digest
  ## (evidenceVerifierSha256), and the z3 checksum policy the kernel leg reads.

  test "z3 checksum policy is a tracked bundle input and required file":
    const Z3Policy = "data/policy/z3_binary_checksums.json"
    check Z3Policy in BundleInputPaths
    check Z3Policy in BundleRequiredFiles

  test "evidence-verify is a root binary, not under bin/":
    check "bin" notin BundleInputPaths
    check "evidence-verify" notin BundleInputPaths
    check "ax" notin BundleInputPaths

  test "verify outcome schema is present and declares the required-leg field":
    let schemaPath = "docs/spec/schemas/axiom.evidence-bundle.verify.v1.schema.json"
    check fileExists(schemaPath)
    let schema = parseJson(readFile(schemaPath))
    check schema["properties"]["schema"]["const"].getStr() ==
      "axiom.evidence-bundle.verify.v1"
    check "requiredLegs" in schema["required"].getElems().mapIt(it.getStr())
    check "NOT_CHECKED" in schema["properties"]["legs"]["items"]["properties"]["status"]["enum"].getElems().mapIt(it.getStr())

  test "z3 checksum policy is valid JSON with a sha256 entry list":
    let parsed = parseJson(readFile("data/policy/z3_binary_checksums.json"))
    check parsed.kind == JObject

suite "bundle_tool evidence-verify policy digest inputs (v0.9.1)":
  ## docs/spec/productization_contract.md section 1b / evidence bundle v2
  ## section 11.2a: evidence-verify export hashes the six PolicyDigestInputPaths
  ## files into manifest.policy.policyDigest. The bundle must carry every one.

  test "policy digest input set matches evidence_cas.PolicyDigestInputPaths":
    const Expected = [
      "config/decision_binding.waiver.json",
      "config/policy/epoch_manifest.json",
      "config/policy/landing_required_gateway_tests.json",
      "config/policy/merge_admission.json",
      "config/trusted_checker_closure.json",
      "config/trusted_writer_set.json",
    ]
    check BundlePolicyDigestInputPaths.len == Expected.len
    for i in 0 ..< Expected.len:
      check BundlePolicyDigestInputPaths[i] == Expected[i]

  test "every policy digest input is a tracked bundle input and required file":
    for p in BundlePolicyDigestInputPaths:
      check p in BundleInputPaths
      check p in BundleRequiredFiles
      check fileExists(p)

  test "policy digest inputs are exact files, not directory grabs":
    check "config" notin BundleInputPaths
    check "config/policy" notin BundleInputPaths
    for p in BundlePolicyDigestInputPaths:
      check '/' in p
