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

import std/[unittest, json, strutils]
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
