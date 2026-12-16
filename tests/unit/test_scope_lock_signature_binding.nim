## Unit tests for the vks_rust `signatureHash` BINDING (issue #223).
##
## The defect these tests close: `validateRustScopeSection` checked only that
## the field is 64-char lowercase hex, so ANY well-formed string satisfied the
## scope declaration. A digest that is never recomputed from the signature it
## names certifies nothing; a consumer that reads the lock as a trust basis got
## a guarantee that did not exist.
##
## The binding contract asserted here:
##   (a) a tampered but well-formed 64-hex hash is REJECTED (digest mismatch),
##       including the strongest form — another REAL signature digest of the
##       same module, well-formed and plausible, bound to the wrong symbol;
##   (b) the signature text changes while the declared hash stays → REJECTED;
##   (c) an unmodified declaration is ACCEPTED — on a fixture AND on the
##       committed data/verification_scope.lock (6/6 targets bound);
##   (d) a missing field and a malformed field are DISTINCT rejection reasons,
##       each distinct from a mismatch, and neither is coerced into PASS;
##   (e) an unresolvable module and an absent signature line are distinct
##       fail-closed reasons (never a silent pass-through);
##   (f) the writer (`buildScopeLockJson`) refuses to regenerate over an unbound
##       declaration — regeneration never launders the identity.
##
## The expected digests below are LITERAL sha256 values (verified with
## `sha256sum`), not values produced by the function under test: the
## canonicalisation is pinned to an external reference, so a change in either
## direction fails here.
##
## Run: nim c -r --path:src --hints:off --warnings:off \
##        tests/unit/test_scope_lock_signature_binding.nim

import std/[json, os, strutils, osproc]
import core/trusted/axiom_pragmas
import verification/rust_input_contract

const
  # sha256("pub fn add_u8(a: u8, b: u8) -> u8")
  AddHash = "fb6713097920adfe83660250aa8afc51ed6733b23ae6e4bb966b568e814f6c2d"
  # sha256("pub fn add_u8_mutant(a: u8, b: u8) -> u8")
  MutantHash = "4791bc600ce8e0aeb241bbe7546e0d34e4a2af9e34380b9f0c9b0a248b899d0b"
  # well-formed, plausible, and the digest of NOTHING in the fixture module
  ArbitraryHash = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  ModulePath = "crate/src/lib.rs"
  # ── const/static declaration digests (issue #1294) ──────────────────────
  # sha256("pub const DER_SEQUENCE_TAG: u8 = 0x30;") — the rustls-like fixture.
  ConstTagHash = "de2db42fef62d5e1d83f9bac700094bb088927eeb041297b577304c6c81d5bc7"
  # sha256("pub const DER_SEQUENCE_TAG: u8 = 0x31;") — one value byte changed.
  ConstTagMutantHash = "0816564d68666d541c917bd067505ebfcb33afa7094f3856c80cf06c27e542f7"
  # sha256("pub(crate) const INTERNAL_LIMIT: usize = 7;") — pub(crate) prefix kept.
  ConstInternalHash = "10f7887d78e0ffdad6519144b23ee3eccc1f0f08257262684cb12219110122d6"
  # sha256("static GLOBAL_COUNTER: u8 = 9;") — a static declaration.
  StaticCounterHash = "7d85a0eb9352d206ce1831e604801de29401f8ac7076e26e395da4b5e1fca586"

let LibRs = """pub fn add_u8(a: u8, b: u8) -> u8 {
    a + b
}

pub fn add_u8_mutant(a: u8, b: u8) -> u8 {
    a + b + 1
}
"""

let ConstRs = """pub const DER_SEQUENCE_TAG: u8 = 0x30;
pub(crate) const INTERNAL_LIMIT: usize = 7;
static GLOBAL_COUNTER: u8 = 9;

pub fn der_tag() -> u8 {
    DER_SEQUENCE_TAG
}
"""

proc main() =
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

  # ── fixtures ────────────────────────────────────────────────────────────
  proc tempRoot(tag: string): string =
    let d = getTempDir() / "axiom_sig_binding_" & tag & "_" &
            $getCurrentProcessId()
    createDir(d / "crate" / "src")
    d

  proc writeModule(root, text: string) =
    writeFile(root / ModulePath, text)

  proc targetObj(hash: string): JsonNode =
    %*{"commit": "0123456789abcdef0123456789abcdef01234567",
       "module": ModulePath, "symbol": "axiom_probe::add_u8",
       "signatureHash": hash,
       "specRef": "crate/axiom.specs.json#axiom_probe::add_u8",
       "conditions": ["0 <= a"]}

  proc lockWith(hash: string): JsonNode =
    result = %*{"schema_version": 3, "vksRust": 1}
    result["rust_targets"] = %[targetObj(hash)]

  proc constTargetObj(name, hash: string; kind: string = "const"): JsonNode =
    ## A rust_targets entry addressing a `const` (or `static`) declaration. The
    ## optional `kind` selects the declaration kind the digest binds.
    result = %*{"commit": "0123456789abcdef0123456789abcdef01234567",
                "module": ModulePath, "symbol": "axiom_probe::" & name,
                "signatureHash": hash,
                "specRef": "crate/axiom.specs.json#axiom_probe::" & name,
                "conditions": ["0 <= a"]}
    if kind.len > 0:
      result["kind"] = %kind

  proc constLock(name, hash: string; kind: string = "const"): JsonNode =
    result = %*{"schema_version": 3, "vksRust": 1}
    result["rust_targets"] = %[constTargetObj(name, hash, kind)]

  proc repoRoot(): string =
    ## The committed lock and the fixture crates live in the repo tree; the
    ## committed-lock assertion below is only meaningful against it. Absence is
    ## a hard failure (cwd is the repo root under `make test-fast`), never a
    ## silent skip.
    var d = getCurrentDir()
    while true:
      if fileExists(d / "data" / "verification_scope.lock") and
         dirExists(d / "tests" / "fixtures" / "rust"):
        return d
      let parent = parentDir(d)
      if parent == d or parent.len == 0:
        raise newException(IOError,
          "repo root (data/verification_scope.lock + tests/fixtures/rust) not " &
          "found above " & getCurrentDir())
      d = parent

  # ── (0) the canonicalisation itself, pinned to an external sha256 ───────
  echo "=== (0) canonical signature serialisation ==="

  check "canonical line drops indentation, the body brace and surrounding space":
    assert canonicalRustSignatureLine("pub fn add_u8(a: u8, b: u8) -> u8 {") ==
      "pub fn add_u8(a: u8, b: u8) -> u8"
    assert canonicalRustSignatureLine("    pub fn add_u8(a: u8, b: u8) -> u8  ") ==
      "pub fn add_u8(a: u8, b: u8) -> u8"

  check "digest equals the LITERAL sha256 of the canonical line":
    assert rustSignatureDigest("pub fn add_u8(a: u8, b: u8) -> u8 {") == AddHash
    assert rustSignatureDigest("pub fn add_u8_mutant(a: u8, b: u8) -> u8 {") ==
      MutantHash

  check "signature line lookup is name-exact (add_u8 never binds add_u8_mutant)":
    assert findRustSignatureLine(LibRs, "add_u8") ==
      "pub fn add_u8(a: u8, b: u8) -> u8 {"
    assert findRustSignatureLine(LibRs, "add_u8_mutant") ==
      "pub fn add_u8_mutant(a: u8, b: u8) -> u8 {"
    assert findRustSignatureLine(LibRs, "add_u") == ""

  check "const canonicalisation keeps the pub prefix and the terminating ';'":
    # A const line ends in ';', never '{': the canonical form is the FULL trimmed
    # declaration line, so a value/type/visibility edit changes the digest.
    assert canonicalRustSignatureLine("  pub const DER_SEQUENCE_TAG: u8 = 0x30;  ") ==
      "pub const DER_SEQUENCE_TAG: u8 = 0x30;"
    assert rustSignatureDigest("pub const DER_SEQUENCE_TAG: u8 = 0x30;") == ConstTagHash
    assert rustSignatureDigest("pub(crate) const INTERNAL_LIMIT: usize = 7;") ==
      ConstInternalHash
    assert rustSignatureDigest("static GLOBAL_COUNTER: u8 = 9;") == StaticCounterHash

  check "const lookup finds const/static declarations and is name-exact":
    assert findRustSignatureLine(ConstRs, "DER_SEQUENCE_TAG", rdConst) ==
      "pub const DER_SEQUENCE_TAG: u8 = 0x30;"
    assert findRustSignatureLine(ConstRs, "INTERNAL_LIMIT", rdConst) ==
      "pub(crate) const INTERNAL_LIMIT: usize = 7;"
    assert findRustSignatureLine(ConstRs, "GLOBAL_COUNTER", rdConst) ==
      "static GLOBAL_COUNTER: u8 = 9;"
    # A name-prefix must not bind: DER_SEQUENCE_TAG never binds DER_SEQUENCE_TAG_X.
    assert findRustSignatureLine(ConstRs, "DER_SEQUENCE", rdConst) == ""
    assert findRustSignatureLine(ConstRs, "DER_SEQUENCE_TAG_X", rdConst) == ""
    # The default kind is fn: the same names never resolve as functions.
    assert findRustSignatureLine(ConstRs, "DER_SEQUENCE_TAG") == ""

  # ── (c) unmodified declaration is accepted ─────────────────────────────
  echo "=== (c) unmodified declaration accepted ==="

  check "a declaration whose hash matches its module is bound (accepted)":
    let root = tempRoot("ok")
    writeModule(root, LibRs)
    let b = verifyRustSignatureBinding([root], lockWith(AddHash))
    assert b.checked, "a declaration with targets must be checked"
    assert b.ok, "expected ok, reason: " & b.reason
    assert b.boundTargets == 1, "expected 1 bound target, got " & $b.boundTargets

  check "legacy lock without rust_targets is unchecked (nothing declared)":
    let b = verifyRustSignatureBinding([tempRoot("legacy")],
      %*{"schema_version": 3, "vksTotal": 0})
    assert (not b.checked) and b.ok
    assert b.boundTargets == 0

  # ── (a) tampered 64-hex hash is rejected ───────────────────────────────
  echo "=== (a) tampered 64-hex hash rejected ==="

  check "an arbitrary well-formed 64-hex hash is rejected (mismatch)":
    let root = tempRoot("arbitrary")
    writeModule(root, LibRs)
    let b = verifyRustSignatureBinding([root], lockWith(ArbitraryHash))
    assert b.checked and (not b.ok), "arbitrary 64-hex must not pass"
    assert "signatureHash mismatch" in b.reason, "reason: " & b.reason
    assert ArbitraryHash in b.reason, "reason must name the declared value"
    assert AddHash in b.reason, "reason must name the recomputed value"

  check "a REAL digest of the same module bound to the wrong symbol is rejected":
    let root = tempRoot("wrongpair")
    writeModule(root, LibRs)
    # MutantHash is the sha256 of add_u8_mutant's line: well-formed, real, and
    # not this symbol's digest — the class a shape check cannot distinguish.
    let b = verifyRustSignatureBinding([root], lockWith(MutantHash))
    assert b.checked and (not b.ok)
    assert "signatureHash mismatch" in b.reason, "reason: " & b.reason

  # ── (b) signature text changed, hash old → rejected ────────────────────
  echo "=== (b) changed signature text rejected ==="

  check "signature text changed while the declared hash stays is rejected":
    let root = tempRoot("changedtext")
    writeModule(root, LibRs)
    assert verifyRustSignatureBinding([root], lockWith(AddHash)).ok,
      "precondition: the original text must bind"
    writeModule(root, LibRs.replace(
      "pub fn add_u8(a: u8, b: u8) -> u8 {",
      "pub fn add_u8(a: u8, b: u8, c: u8) -> u8 {"))
    let b = verifyRustSignatureBinding([root], lockWith(AddHash))
    assert b.checked and (not b.ok), "changed signature text must not pass"
    assert "signatureHash mismatch" in b.reason, "reason: " & b.reason

  check "body-only edit keeps the binding (the declaration line is the identity)":
    let root = tempRoot("bodyedit")
    writeModule(root, LibRs)
    writeModule(root, LibRs.replace("    a + b\n", "    a + b + 0\n"))
    let b = verifyRustSignatureBinding([root], lockWith(AddHash))
    assert b.ok, "a body edit must not move the signature identity: " & b.reason

  # ── (c2) const/static declarations bind (issue #1294) ──────────────────
  echo "=== (c2) const/static declarations bind ==="

  check "a rustls-like const binds under kind=const (accepted)":
    let root = tempRoot("const_ok")
    writeModule(root, ConstRs)
    let b = verifyRustSignatureBinding([root],
      constLock("DER_SEQUENCE_TAG", ConstTagHash))
    assert b.checked, "a const declaration with targets must be checked"
    assert b.ok, "expected ok, reason: " & b.reason
    assert b.boundTargets == 1

  check "pub(crate)/static declarations bind with their exact digests":
    let root = tempRoot("const_variants")
    writeModule(root, ConstRs)
    assert verifyRustSignatureBinding([root],
      constLock("INTERNAL_LIMIT", ConstInternalHash)).ok,
      "pub(crate) const must bind"
    assert verifyRustSignatureBinding([root],
      constLock("GLOBAL_COUNTER", StaticCounterHash)).ok,
      "static must bind"

  check "a tampered const hash is rejected (digest mismatch)":
    let root = tempRoot("const_tampered")
    writeModule(root, ConstRs)
    let b = verifyRustSignatureBinding([root],
      constLock("DER_SEQUENCE_TAG", ArbitraryHash))
    assert b.checked and (not b.ok), "a tampered const hash must not pass"
    assert "signatureHash mismatch" in b.reason, "reason: " & b.reason
    assert ConstTagHash in b.reason, "reason must name the recomputed const digest"

  check "a const line changed while the declared hash stays is rejected":
    let root = tempRoot("const_changed")
    writeModule(root, ConstRs)
    assert verifyRustSignatureBinding([root],
      constLock("DER_SEQUENCE_TAG", ConstTagHash)).ok,
      "precondition: the original const must bind"
    writeModule(root, ConstRs.replace(
      "pub const DER_SEQUENCE_TAG: u8 = 0x30;",
      "pub const DER_SEQUENCE_TAG: u8 = 0x31;"))
    let b = verifyRustSignatureBinding([root],
      constLock("DER_SEQUENCE_TAG", ConstTagHash))
    assert b.checked and (not b.ok), "a changed const line must not pass"
    assert "signatureHash mismatch" in b.reason, "reason: " & b.reason

  check "the sibling const digest binds the sibling, not the target":
    # ConstTagMutantHash is a REAL digest of the same module's const line with
    # one value byte changed: well-formed, plausible, bound to the wrong value.
    let root = tempRoot("const_wrongpair")
    writeModule(root, ConstRs)
    let b = verifyRustSignatureBinding([root],
      constLock("DER_SEQUENCE_TAG", ConstTagMutantHash))
    assert b.checked and (not b.ok)
    assert "signatureHash mismatch" in b.reason, "reason: " & b.reason

  # ── (c3) declaration-kind mismatch is a DISTINCT fail-closed reason ─────
  echo "=== (c3) declaration-kind mismatch classes ==="

  check "kind=const pointing at a fn-only name fails with the kind reason":
    let root = tempRoot("const_on_fn")
    writeModule(root, LibRs)
    let b = verifyRustSignatureBinding([root], constLock("add_u8", AddHash))
    assert b.checked and (not b.ok), "a const target on a fn must not pass"
    assert "signature line not found" in b.reason, "reason: " & b.reason
    assert "declares no 'const add_u8'" in b.reason, "reason: " & b.reason
    assert "a fn declaration with that name exists" in b.reason,
      "the reason must name the conflicting declaration kind: " & b.reason

  check "kind=fn pointing at a const-only name fails with the kind reason":
    let root = tempRoot("fn_on_const")
    writeModule(root, ConstRs)
    let b = verifyRustSignatureBinding([root],
      constLock("DER_SEQUENCE_TAG", ConstTagHash, kind = "fn"))
    assert b.checked and (not b.ok), "a fn target on a const must not pass"
    assert "declares no 'fn DER_SEQUENCE_TAG'" in b.reason, "reason: " & b.reason
    assert "a const declaration with that name exists" in b.reason,
      "the reason must name the conflicting declaration kind: " & b.reason

  check "kind mismatch reasons are distinct from a plain absent-declaration":
    let root = tempRoot("kind_classes")
    writeModule(root, LibRs)  # has fn add_u8 but no consts
    let absent = verifyRustSignatureBinding([root],
      constLock("no_such_symbol", ConstTagHash)).reason
    let wrongKind = verifyRustSignatureBinding([root],
      constLock("add_u8", AddHash)).reason
    assert absent.len > 0 and wrongKind.len > 0
    assert "declares no 'const no_such_symbol'" in absent
    assert "declaration with that name exists" notin absent
    assert "declaration with that name exists" in wrongKind
    assert absent != wrongKind

  # ── (c4) kind schema: optional, default fn, unknown is fail-closed ──────
  echo "=== (c4) kind optionality and validation ==="

  check "an absent kind defaults to fn (old entries still bind)":
    let root = tempRoot("kind_absent")
    writeModule(root, LibRs)
    var l = lockWith(AddHash)  # no kind at all — the pre-#1294 shape
    assert not l["rust_targets"][0].hasKey("kind")
    let b = verifyRustSignatureBinding([root], l)
    assert b.checked and b.ok, "an absent kind must default to fn: " & b.reason

  check "an explicit kind=fn behaves exactly like the default":
    let root = tempRoot("kind_fn")
    writeModule(root, LibRs)
    let b = verifyRustSignatureBinding([root],
      constLock("add_u8", AddHash, kind = "fn"))
    assert b.checked and b.ok, "explicit fn must bind: " & b.reason

  check "an unknown kind is its own fail-closed reason (never defaulted)":
    let root = tempRoot("kind_unknown")
    writeModule(root, ConstRs)
    let b = verifyRustSignatureBinding([root],
      constLock("DER_SEQUENCE_TAG", ConstTagHash, kind = "static"))
    assert b.checked and (not b.ok), "an unknown kind must not pass"
    assert "kind unknown" in b.reason, "reason: " & b.reason
    assert "'static'" in b.reason, "reason must name the offending kind: " & b.reason

  check "a non-string kind is rejected with its own reason":
    let root = tempRoot("kind_notstr")
    writeModule(root, ConstRs)
    var l = constLock("DER_SEQUENCE_TAG", ConstTagHash)
    l["rust_targets"][0]["kind"] = %3
    let b = verifyRustSignatureBinding([root], l)
    assert b.checked and (not b.ok), "a non-string kind must not pass"
    assert "kind malformed" in b.reason, "reason: " & b.reason

  check "validateRustScopeSection accepts a const kind and rejects an unknown one":
    let okLock = constLock("DER_SEQUENCE_TAG", ConstTagHash)
    okLock["vksRust"] = %1
    let okCheck = validateRustScopeSection(okLock)
    assert okCheck.checked and okCheck.ok, "reason: " & okCheck.reason
    let badLock = constLock("DER_SEQUENCE_TAG", ConstTagHash, kind = "bogus")
    badLock["vksRust"] = %1
    let badCheck = validateRustScopeSection(badLock)
    assert badCheck.checked and (not badCheck.ok)
    assert "kind unknown" in badCheck.reason, "reason: " & badCheck.reason

  # ── (d) missing vs malformed vs mismatch are distinct reasons ──────────
  echo "=== (d) distinct rejection classes ==="

  check "missing signatureHash is rejected with its own reason":
    let root = tempRoot("missing")
    writeModule(root, LibRs)
    var l = lockWith(AddHash)
    l["rust_targets"][0].delete("signatureHash")
    let b = verifyRustSignatureBinding([root], l)
    assert b.checked and (not b.ok), "a missing field must not pass"
    assert "signatureHash missing" in b.reason, "reason: " & b.reason

  check "malformed signatureHash is rejected with its own reason":
    let root = tempRoot("malformed")
    writeModule(root, LibRs)
    for bad in ["abc", "A".repeat(64), AddHash & "0"]:
      let b = verifyRustSignatureBinding([root], lockWith(bad))
      assert b.checked and (not b.ok), "malformed '" & bad & "' must not pass"
      assert "signatureHash malformed" in b.reason, "reason: " & b.reason

  check "missing, malformed and mismatch are three DIFFERENT reasons":
    let root = tempRoot("classes")
    writeModule(root, LibRs)
    var missing = lockWith(AddHash)
    missing["rust_targets"][0].delete("signatureHash")
    let rMissing = verifyRustSignatureBinding([root], missing).reason
    let rMalformed = verifyRustSignatureBinding([root], lockWith("zz")).reason
    let rMismatch = verifyRustSignatureBinding([root], lockWith(ArbitraryHash)).reason
    assert rMissing.len > 0 and rMalformed.len > 0 and rMismatch.len > 0
    assert rMissing != rMalformed
    assert rMissing != rMismatch
    assert rMalformed != rMismatch

  # ── (e) unresolvable module / absent signature line ────────────────────
  echo "=== (e) unresolvable module and absent signature line ==="

  check "a module that resolves under no root is rejected":
    let root = tempRoot("nomodule")
    let b = verifyRustSignatureBinding([root], lockWith(AddHash))
    assert b.checked and (not b.ok), "an unresolvable module must not pass"
    assert "module unresolvable" in b.reason, "reason: " & b.reason

  check "a module that declares no such function is rejected":
    let root = tempRoot("nofn")
    writeModule(root, "pub fn other(a: u8) -> u8 {\n    a\n}\n")
    let b = verifyRustSignatureBinding([root], lockWith(AddHash))
    assert b.checked and (not b.ok), "an absent signature line must not pass"
    assert "signature line not found" in b.reason, "reason: " & b.reason

  # ── (f) the writer refuses an unbound declaration ──────────────────────
  echo "=== (f) writer refuses an unbound declaration ==="

  check "buildScopeLockJson emits for a bound declaration and refuses a tampered one":
    let root = tempRoot("writer")
    writeModule(root, LibRs)
    let loadedGood = loadRustTargetModuleSources([root], lockWith(AddHash))
    let good = buildScopeLockJson(root, lockWith(AddHash), loadedGood.sources)
    assert good.len > 0, "a bound declaration must regenerate"
    assert "\"signatureHash\":\"" & AddHash & "\"" in good,
      "the declared (verified) digest is carried verbatim"
    let loadedBad = loadRustTargetModuleSources([root], lockWith(ArbitraryHash))
    let bad = buildScopeLockJson(root, lockWith(ArbitraryHash), loadedBad.sources)
    assert bad.len == 0, "an unbound declaration must be refused"

  check "buildScopeLockJson round-trips a const kind and drops an absent one":
    let root = tempRoot("writer_const")
    writeModule(root, ConstRs)
    let src = constLock("DER_SEQUENCE_TAG", ConstTagHash)
    let loaded = loadRustTargetModuleSources([root], src)
    let emitted = buildScopeLockJson(root, src, loaded.sources)
    assert emitted.len > 0, "a bound const declaration must regenerate"
    assert "\"kind\":\"const\"" in emitted,
      "the const kind must be carried into the regenerated lock"
    assert "\"signatureHash\":\"" & ConstTagHash & "\"" in emitted
    # An entry with no declared kind must NOT gain one (byte-identical regen).
    let rootFn = tempRoot("writer_fn_kindless")
    writeModule(rootFn, LibRs)
    let loadedFn = loadRustTargetModuleSources([rootFn], lockWith(AddHash))
    let emittedFn = buildScopeLockJson(rootFn, lockWith(AddHash), loadedFn.sources)
    assert emittedFn.len > 0
    assert "\"kind\"" notin emittedFn,
      "a kindless entry must not gain a kind on regeneration"

  # ── (g) the committed lock binds ───────────────────────────────────────
  echo "=== (g) the committed data/verification_scope.lock binds ==="

  check "every committed rust_target binds to its fixture source":
    let root = repoRoot()
    let lock = parseFile(root / "data" / "verification_scope.lock")
    let b = verifyRustSignatureBinding([root], lock)
    assert b.checked and b.ok, "committed lock must bind: " & b.reason
    assert b.boundTargets == lock["rust_targets"].len
    assert b.boundTargets == 6, "expected the 6 declared targets, got " &
      $b.boundTargets

  check "tampering the committed lock's u64_add hash to a sibling's real digest is rejected":
    let root = repoRoot()
    var lock = parseFile(root / "data" / "verification_scope.lock")
    var idx = -1
    for i in 0 ..< lock["rust_targets"].len:
      if lock["rust_targets"][i]["symbol"].getStr() == "axiom_u64_probe::u64_add":
        idx = i
    assert idx >= 0, "committed lock must declare axiom_u64_probe::u64_add"
    lock["rust_targets"][idx]["signatureHash"] =
      %lock["rust_targets"][idx + 1]["signatureHash"].getStr()
    let b = verifyRustSignatureBinding([root], lock)
    assert b.checked and (not b.ok), "a tampered committed lock must not pass"
    assert "signatureHash mismatch" in b.reason, "reason: " & b.reason
    assert "axiom_u64_probe::u64_add" in b.reason, "reason: " & b.reason

  # ── (h) every committed lock has an explicit, pinned binding verdict ────
  # The defect this closes (issue #670): the escape lock was authored under a
  # pub-STRIPPED canonicalisation, and a later canonicalisation change (v0.6.7
  # retains `pub`) silently orphaned it. Enumerating EVERY git-tracked lock
  # with a pinned verdict means such a change cannot leave any lock unreviewed.
  echo "=== (h) all tracked scope locks have explicit expected verdicts ==="

  type ExpectedLock = tuple[path: string, checked, ok: bool, bound: int]

  const ExpectedLocks: array[11, ExpectedLock] = [
    # path, checked, ok, bound (-1 = not applicable)
    ("data/verification_scope.lock", true, true, 6),
    ("experiments/serde-json-escape-slice-2026-11/inputs/verification_scope.lock",
      true, true, 2),
    ("experiments/n1-identity-mismatch-2026-11-04/state_b/data/verification_scope.lock",
      true, true, 6),
    ("experiments/n1-identity-mismatch-2026-11-04/state_m/data/verification_scope.lock",
      true, false, -1),
    ("experiments/act2-r0-atom-getbitsbe/state_seed/verification_scope.lock",
      false, true, -1),
    ("experiments/serde-json-claim-2026-10-31/state_probe/data/verification_scope.lock",
      true, true, 2),
    # d1..d5 declare an EXTERNAL subject module `src/error.rs` (serde_json) that
    # is not in this repo: resolved (checked) but fail-closed "module
    # unresolvable" — an external-subject classification, never a silent skip.
    ("experiments/serde-json-claim-2026-10-31/state_d1/data/verification_scope.lock",
      true, false, -1),
    ("experiments/serde-json-claim-2026-10-31/state_d2/data/verification_scope.lock",
      true, false, -1),
    ("experiments/serde-json-claim-2026-10-31/state_d3/data/verification_scope.lock",
      true, false, -1),
    ("experiments/serde-json-claim-2026-10-31/state_d4/data/verification_scope.lock",
      true, false, -1),
    ("experiments/serde-json-claim-2026-10-31/state_d5/data/verification_scope.lock",
      true, false, -1),
  ]

  proc gitTrackedLocks(root: string): seq[string] =
    ## The authoritative set of locks is what git tracks; a gitignored run
    ## state must not force a spurious ExpectedLocks entry.
    let res = execCmdEx("git ls-files \"*verification_scope.lock\"",
                        workingDir = root)
    if res.exitCode != 0:
      raise newException(IOError, "git ls-files failed (exit " &
        $res.exitCode & "): " & res.output)
    for raw in res.output.splitLines():
      let p = raw.strip()
      if p.len > 0:
        result.add(p.replace('\\', '/'))

  check "every git-tracked verification_scope.lock is in ExpectedLocks":
    let root = repoRoot()
    let tracked = gitTrackedLocks(root)
    for e in ExpectedLocks:
      assert e.path in tracked, "expected lock '" & e.path &
        "' is not git-tracked (tracked: " & $tracked & ")"
    for t in tracked:
      var found = false
      for e in ExpectedLocks:
        if e.path == t: found = true
      assert found, "tracked lock '" & t & "' has no expected-verdict entry " &
        "in ExpectedLocks — add one so a canonicalisation change cannot orphan it"

  for e in ExpectedLocks:
    check "lock '" & e.path & "' checked=" & $e.checked & " ok=" & $e.ok &
          " bound=" & $e.bound:
      let root = repoRoot()
      let full = root / e.path
      assert fileExists(full), "expected lock file does not exist: " & full
      let lock = parseFile(full)
      let scope = validateRustScopeSection(lock)
      assert scope.checked == e.checked,
        "validateRustScopeSection.checked: expected " & $e.checked & " got " &
        $scope.checked & " (reason: " & scope.reason & ")"
      assert scope.ok, "expected lock schema to be well-formed: " & scope.reason
      let b = verifyRustSignatureBinding([root], lock)
      assert b.checked == e.checked,
        "verifyRustSignatureBinding.checked: expected " & $e.checked & " got " &
        $b.checked & " (reason: " & b.reason & ")"
      assert b.ok == e.ok,
        "verifyRustSignatureBinding.ok: expected " & $e.ok & " got " & $b.ok &
        " (reason: " & b.reason & ")"
      if e.bound >= 0:
        assert b.boundTargets == e.bound,
          "boundTargets: expected " & $e.bound & " got " & $b.boundTargets &
          " (reason: " & b.reason & ")"
      # The d1..d5 external-subject locks must fail for the documented reason,
      # not for some unrelated drift.
      if e.path.startsWith("experiments/serde-json-claim-2026-10-31/state_d"):
        assert "module unresolvable" in b.reason,
          "external-subject lock must fail as module-unresolvable: " & b.reason

  # ── summary ────────────────────────────────────────────────────────────
  echo ""
  echo "=== Results ==="
  echo "  Passed: " & $passed
  echo "  Failed: " & $failed
  if failed > 0:
    echo "  FAILED"
    quit(1)
  else:
    echo "  ALL PASSED"

when isMainModule:
  main()