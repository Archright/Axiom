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
  # sha256("pub const DER_SEQUENCE_TAG: u8 = 0x30;")
  ConstHash = "de2db42fef62d5e1d83f9bac700094bb088927eeb041297b577304c6c81d5bc7"
  # sha256("pub static COUNTER: u8 = 7;")
  StaticHash = "f142a75259c3ad2dfa620da2e88c72eb9b3eb3c35a364eecf2486778ddba01d4"
  # sha256("pub(crate) const fn flags(&self) -> u32")  (method, issue #1733)
  MethodFlagsHash = "360db82d2b58ce58f511465b239dc05c8c961618ce16337c07c2ab8bfd54cf51"
  # sha256("pub(crate) const fn flags(neg: bool, scale: u32) -> u32")  (free fn)
  FreeFlagsHash = "a2d74aa0856fdae5c0fede5bff0e37c356657ae158cd432790f4898c715c9eea"
  # sha256("pub fn speak(&self) -> u32")
  SpeakHash = "98a3bbf4d49c8a69c151cf64e7de33a7dcbc6103bb352bf22f575e86868300b8"
  # sha256("pub fn speak(&mut self) -> u32")
  SpeakMutHash = "5ef064162f6b104f909073816cde374185e742e34f0ef66f3dacdef8949689a2"
  # sha256("pub fn value(&self) -> u8")
  FnValueHash = "288c47103b4bc375a719b14f11c5d1595f5602062c2f985253314a7f6a42965f"
  # sha256("pub const value: u8 = 2;")
  ConstValueHash = "b193942d600198764c19139ade6af26c05cd8031637d065bf01b0a555012b279"
  # sha256("fn tag(&self) -> u8")  (trait impl method)
  TraitImplTagHash = "514d6a007c16507a22ebb4bd9d07f4e084c1941be83e774a11df23c0e3ff4eb4"
  # sha256("fn tag(&self) -> u8;")  (trait declaration method)
  TraitDeclTagHash = "8da2a2b07fb98faef1cfd084b6982be291b4ed585a77beb0f1a7b960f4a3b900"
  # sha256("pub fn flags(x: u8) -> u8")
  InnerFlagsHash = "511f734980029172407b48e905411b47f6ef7229e8b3692c2a1a57c6a3623d3b"
  ModulePath = "crate/src/lib.rs"

let LibRs = """pub fn add_u8(a: u8, b: u8) -> u8 {
    a + b
}

pub fn add_u8_mutant(a: u8, b: u8) -> u8 {
    a + b + 1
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

  proc targetObj(hash: string; symbol = "axiom_probe::add_u8";
                 module = ModulePath): JsonNode =
    %*{"commit": "0123456789abcdef0123456789abcdef01234567",
       "module": module, "symbol": symbol,
       "signatureHash": hash,
       "specRef": "crate/axiom.specs.json#" & symbol,
       "conditions": ["0 <= a"]}

  proc lockWith(hash: string; symbol = "axiom_probe::add_u8";
                module = ModulePath): JsonNode =
    result = %*{"schema_version": 3, "vksRust": 1}
    result["rust_targets"] = %[targetObj(hash, symbol, module)]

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
    assert "fn|const|static" in b.reason,
      "the diagnostic must name every admitted declaration kind: " & b.reason

  # ── (e2) const/static items bind like functions (#1294) ────────────────
  echo "=== (e2) const/static declaration kinds ==="

  check "a const item binds through its const line":
    let root = tempRoot("const")
    writeFile(root / "crate" / "src" / "x509.rs",
      "pub const DER_SEQUENCE_TAG: u8 = 0x30;\n")
    let b = verifyRustSignatureBinding([root],
      lockWith(ConstHash, "rustls::x509::DER_SEQUENCE_TAG", "crate/src/x509.rs"))
    assert b.checked and b.ok, "a const declaration must bind: " & b.reason
    assert b.boundTargets == 1

  check "a static item binds through its static line":
    let root = tempRoot("static")
    writeModule(root, "pub static COUNTER: u8 = 7;\n")
    let b = verifyRustSignatureBinding([root],
      lockWith(StaticHash, "crate::COUNTER"))
    assert b.checked and b.ok, "a static declaration must bind: " & b.reason

  check "a const symbol with an unrelated digest is rejected (mismatch)":
    let root = tempRoot("constkind")
    writeModule(root, "const PRIVATE_TAG: u8 = 0x31;\n")
    let b = verifyRustSignatureBinding([root],
      lockWith(ArbitraryHash, "crate::PRIVATE_TAG"))
    assert b.checked and (not b.ok), "a mismatched const digest must not pass"
    assert "signatureHash mismatch" in b.reason, "reason: " & b.reason

  check "findRustSignatureLine is declaration-kind agnostic":
    assert findRustSignatureLine("pub const DER_SEQUENCE_TAG: u8 = 0x30;\n",
      "DER_SEQUENCE_TAG") == "pub const DER_SEQUENCE_TAG: u8 = 0x30;"
    assert findRustSignatureLine("pub static COUNTER: u8 = 7;\n",
      "COUNTER") == "pub static COUNTER: u8 = 7;"
    assert findRustSignatureLine("pub fn add_u8(a: u8, b: u8) -> u8 {\n",
      "add_u8") == "pub fn add_u8(a: u8, b: u8) -> u8 {"
    # A const whose name merely prefixes the searched one must not match.
    assert findRustSignatureLine("pub const FOO_BAR: u8 = 1;\n", "FOO") == ""

  # ── (f) the writer refuses an unbound declaration ──────────────────────
  # ── (e3) structured full-path resolution (issue #1733) ─────────────────────
  echo "=== (e3) structured full-path resolution ==="

  let FlagsRs = """pub struct Decimal { flags: u32 }

impl Decimal {
    pub(crate) const fn flags(&self) -> u32 {
        self.flags
    }
}

pub(crate) const fn flags(neg: bool, scale: u32) -> u32 {
    (scale << 2) | ((neg as u32) << 3)
}
"""

  const DecimalModule = "crate/src/decimal.rs"

  check "method and free fn with the same name bind by full structured path":
    let root = tempRoot("flags_paths")
    writeFile(root / "crate" / "src" / "decimal.rs", FlagsRs)
    let freeOk = verifyRustSignatureBinding([root],
      lockWith(FreeFlagsHash, "rust_decimal::decimal::flags", DecimalModule))
    assert freeOk.checked and freeOk.ok,
      "free fn path + free fn hash must bind: " & freeOk.reason
    let methodOk = verifyRustSignatureBinding([root],
      lockWith(MethodFlagsHash, "rust_decimal::decimal::Decimal::flags",
               DecimalModule))
    assert methodOk.checked and methodOk.ok,
      "method path + method hash must bind: " & methodOk.reason

  check "swapped method/free hashes are rejected for both structured paths":
    let root = tempRoot("flags_swapped")
    writeFile(root / "crate" / "src" / "decimal.rs", FlagsRs)
    let freeBad = verifyRustSignatureBinding([root],
      lockWith(MethodFlagsHash, "rust_decimal::decimal::flags", DecimalModule))
    assert freeBad.checked and (not freeBad.ok),
      "free fn path must not accept the method hash"
    assert "signatureHash mismatch" in freeBad.reason, "reason: " & freeBad.reason
    let methodBad = verifyRustSignatureBinding([root],
      lockWith(FreeFlagsHash, "rust_decimal::decimal::Decimal::flags",
               DecimalModule))
    assert methodBad.checked and (not methodBad.ok),
      "method path must not accept the free fn hash"
    assert "signatureHash mismatch" in methodBad.reason, "reason: " & methodBad.reason

  check "a bare name shared by method and free fn is ambiguous (fail-closed)":
    let root = tempRoot("flags_bare")
    writeFile(root / "crate" / "src" / "decimal.rs", FlagsRs)
    let b = verifyRustSignatureBinding([root],
      lockWith(FreeFlagsHash, "flags", DecimalModule))
    assert b.checked and (not b.ok), "bare ambiguous name must not pass"
    assert "signature path ambiguous" in b.reason, "reason: " & b.reason
    assert "Decimal::flags" in b.reason, "reason must name the method candidate: " & b.reason
    assert "2 declarations match" in b.reason, "reason: " & b.reason

  check "an owner path that matches no declaration is not found (not first-match)":
    let root = tempRoot("flags_wrong_owner")
    writeFile(root / "crate" / "src" / "decimal.rs", FlagsRs)
    let b = verifyRustSignatureBinding([root],
      lockWith(FreeFlagsHash, "rust_decimal::decimal::Other::flags",
               DecimalModule))
    assert b.checked and (not b.ok), "wrong owner must not fall back to a name match"
    assert "signature line not found" in b.reason, "reason: " & b.reason

  let ImplBlocksRs = """pub struct Dog { age: u8 }
pub struct Cat { age: u8 }

impl Dog {
    pub fn speak(&self) -> u32 {
        1
    }
}
impl Cat {
    pub fn speak(&mut self) -> u32 {
        2
    }
}
"""

  check "same-name methods in different impl blocks bind by their owner":
    let root = tempRoot("impl_blocks")
    writeModule(root, ImplBlocksRs)
    let dogOk = verifyRustSignatureBinding([root],
      lockWith(SpeakHash, "crate::Dog::speak"))
    assert dogOk.checked and dogOk.ok, "Dog::speak must bind: " & dogOk.reason
    let catOk = verifyRustSignatureBinding([root],
      lockWith(SpeakMutHash, "crate::Cat::speak"))
    assert catOk.checked and catOk.ok, "Cat::speak must bind: " & catOk.reason
    let dogBad = verifyRustSignatureBinding([root],
      lockWith(SpeakMutHash, "crate::Dog::speak"))
    assert dogBad.checked and (not dogBad.ok),
      "Dog::speak must not accept Cat::speak's digest"
    assert "signatureHash mismatch" in dogBad.reason, "reason: " & dogBad.reason
    let bare = verifyRustSignatureBinding([root], lockWith(SpeakHash, "speak"))
    assert bare.checked and (not bare.ok), "bare speak must be ambiguous"
    assert "signature path ambiguous" in bare.reason, "reason: " & bare.reason
    assert "Dog::speak" in bare.reason and "Cat::speak" in bare.reason,
      "ambiguity must name both owners: " & bare.reason

  let FnConstRs = """pub struct A { v: u8 }
pub struct B { v: u8 }

impl A {
    pub fn value(&self) -> u8 {
        1
    }
}
impl B {
    pub const value: u8 = 2;
}
"""

  check "same-name fn and const in different impl blocks bind by owner and kind":
    let root = tempRoot("fn_const")
    writeModule(root, FnConstRs)
    let fnOk = verifyRustSignatureBinding([root],
      lockWith(FnValueHash, "crate::A::value"))
    assert fnOk.checked and fnOk.ok, "A::value fn must bind: " & fnOk.reason
    let constOk = verifyRustSignatureBinding([root],
      lockWith(ConstValueHash, "crate::B::value"))
    assert constOk.checked and constOk.ok, "B::value const must bind: " & constOk.reason
    let swapped = verifyRustSignatureBinding([root],
      lockWith(ConstValueHash, "crate::A::value"))
    assert swapped.checked and (not swapped.ok),
      "A::value must not accept the const digest"
    assert "signatureHash mismatch" in swapped.reason, "reason: " & swapped.reason
    let bare = verifyRustSignatureBinding([root], lockWith(FnValueHash, "value"))
    assert bare.checked and (not bare.ok), "bare value must be ambiguous"
    assert "signature path ambiguous" in bare.reason, "reason: " & bare.reason

  let TraitImplRs = """pub trait Marker {
    fn tag(&self) -> u8;
}

pub struct Dog;

impl Marker for Dog {
    fn tag(&self) -> u8 {
        1
    }
}
"""

  check "trait impl methods bind by owner + trait + item path":
    let root = tempRoot("trait_impl")
    writeModule(root, TraitImplRs)
    let implOk = verifyRustSignatureBinding([root],
      lockWith(TraitImplTagHash, "crate::Dog::Marker::tag"))
    assert implOk.checked and implOk.ok, "Dog::Marker::tag must bind: " & implOk.reason
    let declOk = verifyRustSignatureBinding([root],
      lockWith(TraitDeclTagHash, "crate::Marker::tag"))
    assert declOk.checked and declOk.ok, "Marker::tag trait decl must bind: " & declOk.reason
    let swapped = verifyRustSignatureBinding([root],
      lockWith(TraitDeclTagHash, "crate::Dog::Marker::tag"))
    assert swapped.checked and (not swapped.ok),
      "trait impl path must not accept the trait declaration digest"
    assert "signatureHash mismatch" in swapped.reason, "reason: " & swapped.reason

  check "nested modules participate in the structured path":
    let root = tempRoot("nested_mod")
    writeModule(root, """pub mod inner {
    pub fn flags(x: u8) -> u8 {
        x
    }
}
""")
    let innerOk = verifyRustSignatureBinding([root],
      lockWith(InnerFlagsHash, "crate::inner::flags"))
    assert innerOk.checked and innerOk.ok, "inner::flags must bind: " & innerOk.reason
    let wrong = verifyRustSignatureBinding([root],
      lockWith(InnerFlagsHash, "crate::flags"))
    assert wrong.checked and (not wrong.ok),
      "root path must not bind the nested-module declaration"
    assert "signature line not found" in wrong.reason, "reason: " & wrong.reason

  check "comments, strings and macro_rules bodies never contribute declarations":
    let root = tempRoot("macro_comment")
    writeModule(root, """macro_rules! fake {
    () => {
        impl Decimal {
            pub fn ghost(&self) -> u32 { 0 }
        }
    };
}

pub struct Decimal;

impl Decimal {
    pub fn real(&self) -> u32 {
        1
    }
}

// pub fn ghost() -> u32 { 0 }
const S: &str = "pub fn ghost() -> u32 { 0 }";
""")
    let realOk = verifyRustSignatureBinding([root],
      lockWith(rustSignatureDigest("pub fn real(&self) -> u32"),
               "crate::Decimal::real"))
    assert realOk.checked and realOk.ok, "real method must bind: " & realOk.reason
    let ghost = verifyRustSignatureBinding([root],
      lockWith(ArbitraryHash, "crate::Decimal::ghost"))
    assert ghost.checked and (not ghost.ok),
      "ghost declarations inside macros/comments/strings must not exist"
    assert "signature line not found" in ghost.reason, "reason: " & ghost.reason

  check "the writer shares the structured resolver for method/free declarations":
    let root = tempRoot("writer_structured")
    writeFile(root / "crate" / "src" / "decimal.rs", FlagsRs)
    let freeLock = lockWith(FreeFlagsHash, "rust_decimal::decimal::flags",
                            DecimalModule)
    let freeSources = loadRustTargetModuleSources([root], freeLock)
    assert buildScopeLockJson(root, freeLock, freeSources.sources).len > 0,
      "writer must accept free fn path + free fn hash"
    let methodLock = lockWith(MethodFlagsHash,
      "rust_decimal::decimal::Decimal::flags", DecimalModule)
    let methodSources = loadRustTargetModuleSources([root], methodLock)
    assert buildScopeLockJson(root, methodLock, methodSources.sources).len > 0,
      "writer must accept method path + method hash"
    let swappedLock = lockWith(MethodFlagsHash, "rust_decimal::decimal::flags",
                               DecimalModule)
    let swappedSources = loadRustTargetModuleSources([root], swappedLock)
    assert buildScopeLockJson(root, swappedLock, swappedSources.sources).len == 0,
      "writer must refuse a swapped structured hash"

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

main()