/-
  RustReferenceExtractor — Rust certified-subset canonical wire →
  AxiomIR.IRExpr reference extractor (feat/rust-subject-v1, INV-4 leg 2).

  INDEPENDENCE CLAIM (INV-4 — docs/spec/certification_continuity_contract.md
  §5, :249):
  This module is a HAND-WRITTEN Lean 4 implementation of the Rust
  certified-subset extraction rules. It is NOT codegen'd from, copy-derived
  from, or sharing a generator with the Nim leg
  (src/verification/rust_extraction_agreement.nim rustCanonicalToIr):
    * different language — Lean 4 vs Nim;
    * independent derivation — it was written from the IRExpr definition
      (IR/AxiomIRExpr.lean) and this author's own reading of the Rust
      certified subset (docs/spec/rust_certified_subset.md §1) and of the
      rust wire format documented in src/verification/rust_ast_wire.nim,
      NOT from the Nim leg's source. It decodes the rust wire with its OWN
      small decoder and re-serializes the produced IRExpr with its OWN
      encoder in the 8-byte-aligned IR binary format.
  This is deliberately NOT a lean4lean-style derivation (contract §8.3 —
  same-generator outputs are not independent evidence). Any divergence from
  the Nim leg on the certified subset MUST surface as a byte mismatch in the
  per-run differential (rust_extraction_agreement.nim → eaMismatch /
  eaReferenceError), never as a silent agreement. The IEEE-754 binary64
  semantic primitives (issue #1579, ADR-0125) are likewise hand-written
  here from the language-independent F64 semantic contract: the Nim leg
  implements the same contract fragments independently and no shared code
  generator exists between the two legs.

  SUPPORTED SUBSET — exactly the measured 11-node grammar (the closed tag
  table of src/verification/rust_ast_wire.nim; anything else is a hard
  decode/extraction failure, exit 1):
    statements  StorageLive (0x11), StorageDead (0x12), Assign (0x13),
                Return (0x14), Panic (0x15)
    rvalues     Use (0x21), BinaryOp (0x22, form 1=Eq, 2=Lt, 3=And, 4=Or,
                plus additive 5=Le, 6=Gt, 7=Ge),
                AddChecked (0x23), Expr (0x24 — recursive tree: Operand
                0x25, BinaryOp 0x26, Ite 0x27), IsFinite (0x28 - one operand;
                the v1.9 f64::is_finite lowering), IsNan (0x29 - one operand;
                the v1.10 f64::is_nan lowering), IsInfinite (0x2A - one
                operand; the v1.11 f64::is_infinite lowering), IsSignNegative
                (0x2B - one operand; the v1.13 f64::is_sign_negative
                lowering), IsSignPositive (0x2C - one operand; the v1.16
                f64::is_sign_positive lowering), IsNormal (0x2D - one
                operand; the v1.18 f64::is_normal lowering), IsSubnormal
                (0x2E - one operand; the v1.18 f64::is_subnormal lowering),
                F64Abs (0x2F - one operand; the v1.19 f64::abs lowering),
                ToBits (0x30 - one operand; the v1.20 f64::to_bits
                lowering), FromBits (0x34 - one operand; the v1.20
                f64::from_bits lowering), CopySign (0x35 - two operands;
                the v1.23 f64::copysign lowering), Signum (0x36 - one
                operand; the v1.25 f64::signum lowering), F64Neg (0x37 - one
                operand; the v1.26 float negation lowering), F64Max (0x38 -
                two operands; the v1.27 f64::max lowering), F64Min (0x39 -
                two operands; the v1.27 f64::min lowering), F64NextUp (0x3A -
                one operand; the v1.28 f64::next_up lowering), F64NextDown
                (0x3B - one operand; the v1.28 f64::next_down lowering),
                F64Clamp (0x3C - three operands; the v1.30 f64::clamp
                lowering)
    operands    Copy (0x31), Move (0x32), Constant (0x33, v2 payload:
                uint64 value-bits + uint64 domain code [0 = signed int64
                reading, 1 = unsigned u64, admitted only for bits ≥ 2^63] +
                type)
    types       0x41 + kind + width + signedness [+ str tag for kind 2/3/5];
                the closed set accepts ONLY int/8/unsigned, int/32/unsigned,
                int/64/unsigned, bool/1/unsigned, (v1.7, issue #977) the
                opaque ref/adt handles Ref/Adt 64/unsigned with non-empty tag,
                (v1.8, issue #984) the f64 bit-pattern token kind 4
                (64/unsigned, no tag), and (v2.24, issue #1784) the fixed-array
                handle kind 5 (64/unsigned with the closed array tag)
    document    magic 0xA1, version 3, modulePath, sourceIdentity, funcName,
                returnPlace, failureMode (0 = noneObserved, 1 =
                panicOnOverflowObserved), params, retType, body

  CLOSED DERIVATION DECISIONS (documented at the wire codec; BOTH legs must
  implement them identically — divergence here is the differential's
  purpose):
    Copy / Move — reads of the same value; memory discipline has no IR
      image; both decode to the identical irVar of the place's type.
    StorageLive / StorageDead — memory bookkeeping; decoded, checked,
      emitted as nothing.
    Panic — the divergence target of AddChecked; no value image on the body
      path. The verified domain excludes overflow reachability
      (rust_certified_subset §3 coincidence-domain), and failureMode is a
      TOOL-LAYER observation (rustc/Charon, this build profile), NOT a
      program-meaning claim (ADR-0030 D2: fsObserved cap /
      fingerprint→evidence only). Neither carries into the IR.
    AddChecked — the checked-add operation FORM (preserved by the wire tag);
      its value path is plain BV64 add (width-uniform lifting — Axiom IR has
      only irtBitVec64; u8/u32 width re-enters verification as range
      preconditions in specs, never as an IR construct).
    Assign(dest = returnPlace) → sets the body expression (single
      assignment); Assign(other) → appends a let-binding (single
      assignment, SSA-fresh places); bindings fold outermost-first in
      statement order; Return must be exactly the LAST statement and the
      return place MUST have been assigned; a reference to an unbound place
      is a hard failure (no default type guessing).

  EXIT CODES (worker contract, shared with ircheck):
    0 = wire decoded + extraction succeeded + IR encoded, output written
    1 = decode/extraction/encoding failure (unsupported node, malformed
        wire, unsupported IR) — fail-closed, never a fabricated pass
    2 = input unreadable / output unwritable
-/

import IR.AxiomIRExpr
import Lean

open AxiomIR

namespace AxiomRustRef

-- ══════════════════════════════════════════════════════════════════════════
-- Decoded wire shapes (own reading of rust_ast_wire.nim's tag table)
-- ══════════════════════════════════════════════════════════════════════════

inductive RType where
  | int (width : Nat) (signed : Bool)
  | boolT
  | refT (tag : String)
  | adtT (tag : String)
  | f64T
  | arrayT (tag : String)  -- v2.24 (issue #1784): signature-only fixed-array
                           -- handle; tag is the closed `[<elem>;<count>]`
                           -- grammar (independent Lean-side reading). Body
                           -- operand use and array equality/ite are refused.
  deriving BEq, Repr, Inhabited

inductive ROperand where
  | copy (place : String)
  | move (place : String)
  | constant (value : Int) (ty : RType)
  deriving BEq, Repr, Inhabited

inductive RBinOpForm where
  | eq
  | lt
  | le
  | gt
  | ge
  | and_
  | or_
  | ne
  | add
  | sub
  deriving BEq, Repr, Inhabited

/-- Recursive expression tree (wire tag 0x24 payload) — the Switch collapse's
    only carrier of nested boolean structure. Types are reconstructed by the
    derivation, never stored. -/
inductive RExpr where
  | operand (op : ROperand)
  | binaryOp (form : RBinOpForm) (lhs : RExpr) (rhs : RExpr)
  | ite (cond : RExpr) (thenE : RExpr) (elseE : RExpr)
  | not_ (e : RExpr)
  | isFinite_ (e : RExpr)
  | isNan_ (e : RExpr)
  | isInfinite_ (e : RExpr)
  | isSignNegative_ (e : RExpr)
  | isSignPositive_ (e : RExpr)
  | isNormal_ (e : RExpr)
  | isSubnormal_ (e : RExpr)
  | f64Neg_ (e : RExpr)
  | f64Abs_ (e : RExpr)
  | f64NextUp_ (e : RExpr)
  | f64NextDown_ (e : RExpr)
  | f64Signum_ (e : RExpr)
  | f64NegCall_ (e : RExpr)
  | f64CopySign_ (mag sign : RExpr)
  | f64Max_ (lhs rhs : RExpr)
  | f64Min_ (lhs rhs : RExpr)
  | f64Clamp_ (x lo hi : RExpr)
  | loop_ (guard : RExpr) (vars : List String) (varTys : List RType)
      (inits : List RExpr) (nexts : List RExpr) (resultIdx : Nat)
  | recCall_ (args : List RExpr) (measureParam : Nat)
  deriving BEq, Repr, Inhabited

structure RFieldIdentity where
  ownerType : RType
  receiverType : RType
  ownerAdtId : Nat
  fieldName : String
  fieldPath : List Nat
  fieldType : RType
  deriving BEq, Repr, Inhabited

inductive RRvalue where
  | use (op : ROperand)
  | binaryOp (form : RBinOpForm) (lhs : ROperand) (rhs : ROperand)
  | addChecked (lhs : ROperand) (rhs : ROperand)
  | expr (e : RExpr)
  | isFinite (op : ROperand)
  | isNan (op : ROperand)
  | isInfinite (op : ROperand)
  | isSignNegative (op : ROperand)
  | isSignPositive (op : ROperand)
  | isNormal (op : ROperand)
  | isSubnormal (op : ROperand)
  | f64Abs (op : ROperand)
  | f64ToBits (op : ROperand)
  | f64FromBits (op : ROperand)
  | f64CopySign (magnitude sign : ROperand)
  | f64Signum (op : ROperand)
  | f64Neg (op : ROperand)
  | f64Max (lhs rhs : ROperand)
  | f64Min (lhs rhs : ROperand)
  | f64NextUp (op : ROperand)
  | f64NextDown (op : ROperand)
  | f64Clamp (x lo hi : ROperand)
  | boolNot (op : ROperand)
  | heapLen (op : ROperand)
  | heapIsEmpty (op : ROperand)
  | call (callee : String) (args : List ROperand) (retTy : RType)
  | fieldRead (op : ROperand) (identity : RFieldIdentity) (retTy : RType)
  deriving BEq, Repr, Inhabited

/-- v1.95 (issue #983): the closed structured callee-key grammar an
    interprocedural straight-line call may name: at least two `::`-separated
    segments over ASCII identifier characters plus `:` `<` `>` `,` `&` and
    single interior spaces (the monomorphized spelling `<module>::<fn>::<T>`),
    length at most 256 and arity at most 8. Mirrors
    rust_canonical.isSupportedRustCallCallee / rustCallMaxArity. -/
def rustCallCalleeSupported (key : String) : Bool :=
  let okChars := key.toList.all fun c =>
    c.isAlphanum || c == '_' || c == ':' || c == '<' || c == '>' || c == ',' ||
      c == '&' || c == ' '
  if key.isEmpty || key.length > 256 || !okChars then false
  else
    let cs := key.toList
    let firstOk := match cs with
      | c :: _ => c.isAlpha || c == '_'
      | [] => false
    let lastOk := key.utf8ByteSize > 0 && key.toList.getLast! != ' '
    let chars := key.toList
    let pairs := List.zip chars (chars.drop 1)
    let hasColonColon := pairs.any fun (a, b) => a == ':' && b == ':'
    let noDoubleSpace := !(pairs.any fun (a, b) => a == ' ' && b == ' ')
    firstOk && lastOk && noDoubleSpace && hasColonColon

inductive RStmt where
  | storageLive (place : String)
  | storageDead (place : String)
  | assign (dest : String) (rv : RRvalue)
  | returnStmt
  | panic
  deriving BEq, Repr, Inhabited

structure RFunc where
  modulePath : String
  sourceIdentity : String
  funcName : String
  returnPlace : String
  /-- TOOL-LAYER observation (rustc/Charon, this build profile) — NOT a
      program-meaning claim; never carries into the IR (ADR-0030 D2). -/
  failurePanicOnOverflowObserved : Bool
  params : List (String × RType)
  retType : RType
  body : List RStmt
  deriving BEq, Repr, Inhabited

/-- v2.24 (issue #1784): independent Lean-side reading of the closed
    rtyArray typeTag grammar `[<elem>;<count>]`: elem in {u8,u32,u64,bool},
    count a canonical decimal (first digit 1-9, every character a digit) in
    1..1024. The Nim leg reads the same grammar from
    rust_canonical.rustArrayTagParseImpl; this reading is written
    independently here (INV-4 mutual-independence clause). -/
def arrayTagMaxCount : Nat := 1024

private def arrayElemTagOk (s : List Char) : Bool :=
  s == ['u','8'] || s == ['u','3','2'] || s == ['u','6','4'] ||
  s == ['b','o','o','l']

private def splitSemi (cs : List Char) : Option (Prod (List Char) (List Char)) :=
  match cs with
  | [] => none
  | ';' :: rest => some ([], rest)
  | c :: rest =>
    match splitSemi rest with
    | some (l, r) => some (c :: l, r)
    | none => none

private def arrayDigitsToNat (ds : List Char) : Option Nat :=
  ds.foldl (fun acc c =>
    match acc with
    | none => none
    | some n =>
      if c.toNat >= '0'.toNat && c.toNat <= '9'.toNat then
        some (n * 10 + (c.toNat - '0'.toNat))
      else none
  ) (some 0)

def arrayTagSupported (tag : String) : Bool :=
  match tag.toList with
  | '[' :: rest =>
    match rest.reverse with
    | ']' :: bodyRev =>
      let body := bodyRev.reverse
      match splitSemi body with
      | some (elem, countDigits) =>
        arrayElemTagOk elem &&
        (match countDigits with
         | d :: _ => d.toNat >= '1'.toNat && d.toNat <= '9'.toNat
         | _ => false) &&
        (match arrayDigitsToNat countDigits with
         | some n => n >= 1 && n <= arrayTagMaxCount
         | none => false)
      | none => false
    | _ => false
  | _ => false

/-- Closed type set: int/8/unsigned, int/32/unsigned, bool/1/unsigned,
    plus the full-domain row int/64/unsigned (usize on x86_64 — v1.2
    retired the width-64 admission wall: the two-part IR literal form
    carries ≥ 2^63 values and the no-overflow obligation discharges in
    the equivalent closed form `lhs + rhs ≤ 2^64−1`).
    Everything else → none (fail-closed, never widened). -/
def rtypeSupported : RType → Bool
  | .int w s => (w == 8 || w == 32 || w == 64) && !s
  | .boolT => true
  | .refT tag => !tag.isEmpty
  | .adtT tag => !tag.isEmpty
  | .f64T => true
  | .arrayT tag => arrayTagSupported tag

/-- The referent of a SHARED reference handle tag `&<referent>` ("" for a
    mutable `&mut <referent>` handle or a non-reference spelling). -/
def heapHandleReferent (tag : String) : String :=
  if tag.startsWith "&" && !(tag.startsWith "&m") then
    (tag.drop 1).toString
  else ""

/-- The closed set of heap handle referents whose `len` / `is_empty` are
    admitted (v1.83, issue #986): builtin `str`, `alloc::string::String`,
    `alloc::vec::Vec<...>`, `alloc::collections::btree::map::BTreeMap<...>`,
    `indexmap::map::IndexMap<...>`. The nominal spelling is the ONE type-tag
    grammar (rust_canonical.nim); this is the independent Lean-side reading
    of the admitted set. -/
def heapHandleReferentSupported (r : String) : Bool :=
  r == "str" ||
  r == "alloc::string::String" ||
  (r.startsWith "alloc::vec::Vec<" && r.endsWith ">") ||
  (r.startsWith "alloc::collections::btree::map::BTreeMap<" && r.endsWith ">") ||
  (r.startsWith "indexmap::map::IndexMap<" && r.endsWith ">")

def heapHandleSupported (tag : String) : Bool :=
  let r := heapHandleReferent tag
  !r.isEmpty && heapHandleReferentSupported r

/-- v2.20 (issue #1731): the closed typed field-selector key
    `fieldSel|<owner nominal path>|<field identifier>`. The Lean leg builds the
    identical key string the Nim leg builds (INV-4 byte agreement); the owner
    and field grammars are read independently here. -/
def fieldSelectorPrefix : String := "fieldSel"

def fieldSelectorMaxOwnerLen : Nat := 256

def fieldSelectorMaxFieldLen : Nat := 64

def fieldSelectorMaxFieldIndex : Nat := 63

def isAsciiIdentStart (c : Char) : Bool :=
  (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '_'

def isAsciiIdentChar (c : Char) : Bool :=
  isAsciiIdentStart c || (c >= '0' && c <= '9')

/-- Owner nominal-path grammar: at least two `::`-separated ASCII identifier
    segments, every character consumed, length 1..256. -/
def fieldSelectorOwnerSupported (owner : String) : Bool :=
  if owner.isEmpty || owner.length > fieldSelectorMaxOwnerLen then false
  else
    let segs := owner.splitOn "::"
    if segs.length < 2 then false
    else segs.all fun seg =>
      match seg.toList with
      | [] => false
      | c :: rest => isAsciiIdentStart c && rest.all isAsciiIdentChar

/-- Field identifier grammar: ASCII identifier of length 1..64. -/
def fieldSelectorFieldSupported (field : String) : Bool :=
  if field.isEmpty || field.length > fieldSelectorMaxFieldLen then false
  else
    match field.toList with
    | [] => false
    | c :: rest => isAsciiIdentStart c && rest.all isAsciiIdentChar

def fieldSelectorKey (owner field : String) : String :=
  fieldSelectorPrefix ++ "|" ++ owner ++ "|" ++ field

/-- Closed typed selector-key grammar `fieldSel|<owner>|<field>`. -/
def fieldSelectorKeySupported (key : String) : Bool :=
  let pfx := fieldSelectorPrefix ++ "|"
  if !key.startsWith pfx then false
  else
    let rest := (key.drop pfx.length).toString
    match rest.splitOn "|" with
    | [owner, field] =>
        fieldSelectorOwnerSupported owner && fieldSelectorFieldSupported field
    | _ => false

/-- The receiver of one field selector must be a SHARED reference handle
    `&<owner>` whose referent tag equals the declared owner path. -/
def fieldReadReceiverTag (tag : String) (owner : String) : Bool :=
  let refTag := "&" ++ owner
  tag == refTag && !(heapHandleReferent tag).isEmpty

/-- A closed scalar result sort (u8/u32/u64/bool) of one field projection. -/
def fieldReadRetSupported (rt : RType) : Bool :=
  match rt with
  | .int w s => (w == 8 || w == 32 || w == 64) && !s
  | .boolT => true
  | _ => false

def fieldSelectorMaxOwnerDeclId : Nat := 1000000

def fieldSelectorMaxFieldPathDepth : Nat := 1

/-- The owner type of one field identity must be a closed rtyAdt whose nominal
    path satisfies the selector owner grammar; returns the owner path. -/
def fieldReadOwnerPath (t : RType) : Option String :=
  match t with
  | .adtT owner => if fieldSelectorOwnerSupported owner then some owner else none
  | _ => none

/-- The receiver type of one field identity must be the SHARED reference
    `&<owner>` of the declared owner path. -/
def fieldReadReceiverMatches (rt : RType) (owner : String) : Bool :=
  match rt with
  | .refT tag => fieldReadReceiverTag tag owner
  | _ => false

/-- v2.21 (issue #1731): full typed validation of a structured field identity:
    owner rtyAdt path, shared receiver reference tag, bounded type_decls id,
    closed field name, single-step layout path within the index cap, closed
    scalar declared field type and valid selector key. Returns the owner path. -/
def fieldReadIdentitySupported (id : RFieldIdentity) : Option String :=
  match fieldReadOwnerPath id.ownerType with
  | none => none
  | some owner =>
    if !fieldReadReceiverMatches id.receiverType owner then none
    else if id.ownerAdtId > fieldSelectorMaxOwnerDeclId then none
    else if !fieldSelectorFieldSupported id.fieldName then none
    else if id.fieldPath.length != fieldSelectorMaxFieldPathDepth then none
    else if id.fieldPath.any (fun k => k > fieldSelectorMaxFieldIndex) then none
    else if !fieldReadRetSupported id.fieldType then none
    else if !fieldSelectorKeySupported (fieldSelectorKey owner id.fieldName) then none
    else some owner

-- ══════════════════════════════════════════════════════════════════════════
-- Independent wire decoder (8-byte aligned; own reading of the layout doc)
-- ══════════════════════════════════════════════════════════════════════════

private def align8w (n : Nat) : Nat :=
  (n + 7) / 8 * 8

private def readU64 (data : ByteArray) (offset : Nat) : Option (UInt64 × Nat) :=
  let base := align8w offset
  if base + 8 > data.size then none
  else
    let s := data.extract base (base + 8)
    let val := (s.get! 0).toUInt64
           ||| ((s.get! 1).toUInt64 <<< 8)
           ||| ((s.get! 2).toUInt64 <<< 16)
           ||| ((s.get! 3).toUInt64 <<< 24)
           ||| ((s.get! 4).toUInt64 <<< 32)
           ||| ((s.get! 5).toUInt64 <<< 40)
           ||| ((s.get! 6).toUInt64 <<< 48)
           ||| ((s.get! 7).toUInt64 <<< 56)
    some (val, base + 8)

private def readTag (data : ByteArray) (offset : Nat) : Option (UInt64 × Nat) :=
  readU64 data offset

private def readString (data : ByteArray) (offset : Nat) : Option (String × Nat) :=
  match readU64 data offset with
  | none => none
  | some (lenU64, dataStart) =>
    let len := lenU64.toNat
    if dataStart + len > data.size then none
    else
      let s := data.extract dataStart (dataStart + len)
      let chars := (List.range len).map (fun i => Char.ofUInt8 (s.get! i))
      some (String.ofList chars, align8w (dataStart + len))

private def readRType (data : ByteArray) (offset : Nat) : Option (RType × Nat) :=
  match readTag data offset with
  | none => none
  | some (tag, off0) =>
    if tag != 0x41 then none
    else
      match readU64 data off0 with
      | none => none
      | some (kindCode, off1) =>
        match readU64 data off1 with
        | none => none
        | some (width, off2) =>
          match readU64 data off2 with
          | none => none
          | some (sgCode, off3) =>
            match kindCode, sgCode with
            | 0, 0 =>
                let ty := RType.int width.toNat false
                if rtypeSupported ty then some (ty, off3) else none
            | 0, 1 =>
                let ty := RType.int width.toNat true
                if rtypeSupported ty then some (ty, off3) else none
            | 1, 0 =>
                let ty := RType.boolT
                if rtypeSupported ty then some (ty, off3) else none
            | 2, 0 =>
                if width == 64 then
                  match readString data off3 with
                  | some (tag, off4) =>
                      let ty := RType.refT tag
                      if rtypeSupported ty then some (ty, off4) else none
                  | none => none
                else none
            | 3, 0 =>
                if width == 64 then
                  match readString data off3 with
                  | some (tag, off4) =>
                      let ty := RType.adtT tag
                      if rtypeSupported ty then some (ty, off4) else none
                  | none => none
                else none
            | 4, 0 =>
                if width == 64 then
                  let ty := RType.f64T
                  if rtypeSupported ty then some (ty, off3) else none
                else none
            | 5, 0 =>
                -- v2.24 (issue #1784): fixed-size array value handle; the
                -- kind payload carries the str typeTag (the closed
                -- `[<elem>;<count>]` grammar), exactly like ref/adt.
                if width == 64 then
                  match readString data off3 with
                  | some (tag, off4) =>
                      let ty := RType.arrayT tag
                      if rtypeSupported ty then some (ty, off4) else none
                  | none => none
                else none
            | _, _ => none

private def readROperand (data : ByteArray) (offset : Nat) : Option (ROperand × Nat) :=
  match readTag data offset with
  | none => none
  | some (tag, off0) =>
    match tag with
    -- 0x31 Copy: String place
    | 0x31 =>
        match readString data off0 with
        | some (p, off1) => if p.isEmpty then none else some (ROperand.copy p, off1)
        | none => none
    -- 0x32 Move: String place
    | 0x32 =>
        match readString data off0 with
        | some (p, off1) => if p.isEmpty then none else some (ROperand.move p, off1)
        | none => none
    -- 0x33 Constant: uint64 value-bits + uint64 domain code + type (v2).
    -- Domain 0 = the exact two's-complement int64 reading of the bits;
    -- domain 1 = the unsigned u64 value, admitted ONLY for bits ≥ 2^63
    -- (the disjoint two-part domain — the Nim codec enforces the same
    -- bound in both directions). `UInt64.toNat` is exact for all u64, so
    -- the unlimited `Int` operand value carries ≥ 2^63 exactly.
    | 0x33 =>
        match readU64 data off0 with
        | none => none
        | some (raw, off1) =>
          match readU64 data off1 with
          | none => none
          | some (domainCode, off2) =>
            if domainCode == 0 then
              match readRType data off2 with
              | some (ty, off3) =>
                some (ROperand.constant (Int64.ofUInt64 raw).toInt ty, off3)
              | none => none
            else if domainCode == 1 then
              if raw < 0x8000000000000000 then none
              else
                match readRType data off2 with
                | some (ty, off3) =>
                  some (ROperand.constant raw.toNat ty, off3)
                | none => none
            else none
    -- every other tag → outside the certified subset (fail-closed)
    | _ => none

private partial def readRExpr (data : ByteArray) (offset : Nat) : Option (RExpr × Nat) :=
  match readTag data offset with
  | none => none
  | some (tag, off0) =>
    match tag with
    -- 0x25 Operand
    | 0x25 =>
        match readROperand data off0 with
        | some (op, off1) => some (RExpr.operand op, off1)
        | none => none
    -- 0x26 BinaryOp: UInt64 form (1=Eq, 2=Lt, 3=And, 4=Or, 5=Le, 6=Gt, 7=Ge,
    -- 8=Ne) + expr + expr
    | 0x26 =>
        match readU64 data off0 with
        | none => none
        | some (formCode, off1) =>
          let form : Option RBinOpForm :=
            match formCode with
            | 1 => some RBinOpForm.eq
            | 2 => some RBinOpForm.lt
            | 3 => some RBinOpForm.and_
            | 4 => some RBinOpForm.or_
            | 5 => some RBinOpForm.le
            | 6 => some RBinOpForm.gt
            | 7 => some RBinOpForm.ge
            | 8 => some RBinOpForm.ne
            | 9 => some RBinOpForm.add
            | 10 => some RBinOpForm.sub
            | _ => none
          match form with
          | none => none
          | some f =>
            match readRExpr data off1 with
            | none => none
            | some (l, off2) =>
              match readRExpr data off2 with
              | some (r, off3) => some (RExpr.binaryOp f l r, off3)
              | none => none
    -- 0x27 Ite: cond + then + else
    | 0x27 =>
        match readRExpr data off0 with
        | none => none
        | some (c, off1) =>
          match readRExpr data off1 with
          | none => none
          | some (t, off2) =>
            match readRExpr data off2 with
            | some (e, off3) => some (RExpr.ite c t e, off3)
            | none => none
    -- 0x3E Not (v1.48, issue #984): one recursive expression (the
    -- collapsed-tree boolean negation)
    | 0x3E =>
        match readRExpr data off0 with
        | some (e, off1) => some (RExpr.not_ e, off1)
        | none => none
    -- 0x3F IsFinite (v1.49, issue #984): one recursive expression (the
    -- collapsed-tree f64::is_finite predicate call)
    | 0x3F =>
        match readRExpr data off0 with
        | some (e, off1) => some (RExpr.isFinite_ e, off1)
        | none => none
    -- 0x40 IsNan (v1.52, issue #984): one recursive expression (the
    -- collapsed-tree f64::is_nan predicate call)
    | 0x40 =>
        match readRExpr data off0 with
        | some (e, off1) => some (RExpr.isNan_ e, off1)
        | none => none
    -- 0x42 IsInfinite (v1.53, issue #984): one recursive expression (the
    -- collapsed-tree f64::is_infinite predicate call)
    | 0x42 =>
        match readRExpr data off0 with
        | some (e, off1) => some (RExpr.isInfinite_ e, off1)
        | none => none
    -- 0x43 IsSignNegative (v1.54, issue #984): one recursive expression (the
    -- collapsed-tree f64::is_sign_negative predicate call)
    | 0x43 =>
        match readRExpr data off0 with
        | some (e, off1) => some (RExpr.isSignNegative_ e, off1)
        | none => none
    -- 0x44 IsSignPositive (v1.55, issue #984): one recursive expression (the
    -- collapsed-tree f64::is_sign_positive predicate call)
    | 0x44 =>
        match readRExpr data off0 with
        | some (e, off1) => some (RExpr.isSignPositive_ e, off1)
        | none => none
    -- 0x45 IsNormal (v1.56, issue #984): one recursive expression (the
    -- collapsed-tree f64::is_normal predicate call)
    | 0x45 =>
        match readRExpr data off0 with
        | some (e, off1) => some (RExpr.isNormal_ e, off1)
        | none => none
    -- 0x46 IsSubnormal (v1.57, issue #984): one recursive expression (the
    -- collapsed-tree f64::is_subnormal predicate call)
    | 0x46 =>
        match readRExpr data off0 with
        | some (e, off1) => some (RExpr.isSubnormal_ e, off1)
        | none => none
    -- 0x47 F64Neg (v1.58, issue #984): one recursive expression (the
    -- collapsed-tree float negation UnaryOp Neg(Wrap) on a f64 place)
    | 0x47 =>
        match readRExpr data off0 with
        | some (e, off1) => some (RExpr.f64Neg_ e, off1)
        | none => none
    -- 0x48 F64Abs (v1.59, issue #984): one recursive expression (the
    -- collapsed-tree f64::abs Call returning into the return place)
    | 0x48 =>
        match readRExpr data off0 with
        | some (e, off1) => some (RExpr.f64Abs_ e, off1)
        | none => none
    -- 0x49 F64NextUp (v1.60, issue #984): one recursive expression (the
    -- collapsed-tree f64::next_up Call returning into the return place)
    | 0x49 =>
        match readRExpr data off0 with
        | some (e, off1) => some (RExpr.f64NextUp_ e, off1)
        | none => none
    -- 0x4A F64NextDown (v1.61, issue #984): one recursive expression (the
    -- collapsed-tree f64::next_down Call returning into the return place)
    | 0x4A =>
        match readRExpr data off0 with
        | some (e, off1) => some (RExpr.f64NextDown_ e, off1)
        | none => none
    -- 0x4B F64Signum (v1.62, issue #984): one recursive expression (the
    -- collapsed-tree f64::signum Call returning into the return place)
    | 0x4B =>
        match readRExpr data off0 with
        | some (e, off1) => some (RExpr.f64Signum_ e, off1)
        | none => none
    -- 0x4C F64NegCall (v1.63, issue #984): one recursive expression (the
    -- collapsed-tree Neg trait-method Call returning into the return place)
    | 0x4C =>
        match readRExpr data off0 with
        | some (e, off1) => some (RExpr.f64NegCall_ e, off1)
        | none => none
    -- 0x4D F64CopySign (v1.64, issue #984): two recursive expressions (the
    -- collapsed-tree f64::copysign Call returning into the return place:
    -- magnitude tree then sign tree)
    | 0x4D =>
        match readRExpr data off0 with
        | some (m, off1) =>
          match readRExpr data off1 with
          | some (sg, off2) => some (RExpr.f64CopySign_ m sg, off2)
          | none => none
        | none => none
    -- 0x4E F64Max (v1.65, issue #984): two recursive expressions (the
    -- collapsed-tree f64::max Call returning into the return place: left
    -- tree then right tree)
    | 0x4E =>
        match readRExpr data off0 with
        | some (l, off1) =>
          match readRExpr data off1 with
          | some (r, off2) => some (RExpr.f64Max_ l r, off2)
          | none => none
        | none => none
    -- 0x4F F64Min (v1.66, issue #984): two recursive expressions (the
    -- collapsed-tree f64::min Call returning into the return place: left
    -- tree then right tree)
    | 0x4F =>
        match readRExpr data off0 with
        | some (l, off1) =>
          match readRExpr data off1 with
          | some (r, off2) => some (RExpr.f64Min_ l r, off2)
          | none => none
        | none => none
    -- 0x50 F64Clamp (v1.67, issue #984): three recursive expressions (the
    -- collapsed-tree f64::clamp Call returning into the return place: value
    -- tree, then lo tree, then hi tree)
    | 0x50 =>
        match readRExpr data off0 with
        | some (x, off1) =>
          match readRExpr data off1 with
          | some (lo, off2) =>
            match readRExpr data off2 with
            | some (hi, off3) => some (RExpr.f64Clamp_ x lo hi, off3)
            | none => none
          | none => none
        | none => none
    -- 0x60 Loop (v1.91, issue #985): guard expr + UInt64 var count +
    -- per var (String name + RType) + UInt64 init count + inits + UInt64
    -- next count + nexts + Int64 result index.
    | 0x60 =>
        match readRExpr data off0 with
        | none => none
        | some (guard, off1) =>
          match readU64 data off1 with
          | none => none
          | some (vc, off2) =>
            if vc == 0 || vc > 64 then none
            else
              let rec readVars (n : Nat) (off : Nat)
                  (acc : List (String × RType)) : Option (List (String × RType) × Nat) :=
                match n with
                | 0 => some (acc.reverse, off)
                | n + 1 =>
                    match readString data off with
                    | none => none
                    | some (nm, off3) =>
                      if nm.isEmpty then none
                      else
                        match readRType data off3 with
                        | none => none
                        | some (ty, off4) => readVars n off4 ((nm, ty) :: acc)
              match readVars vc.toNat off2 [] with
              | none => none
              | some (vars, off3) =>
                match readU64 data off3 with
                | none => none
                | some (c1, off4) =>
                  if c1 != vc then none
                  else
                    let rec readExprs (n : Nat) (off : Nat) (acc : List RExpr) :
                        Option (List RExpr × Nat) :=
                      match n with
                      | 0 => some (acc.reverse, off)
                      | n + 1 =>
                          match readRExpr data off with
                          | none => none
                          | some (e, off5) => readExprs n off5 (e :: acc)
                    match readExprs c1.toNat off4 [] with
                    | none => none
                    | some (inits, off5) =>
                      match readU64 data off5 with
                      | none => none
                      | some (c2, off6) =>
                        if c2 != vc then none
                        else
                          match readExprs c2.toNat off6 [] with
                          | none => none
                          | some (nexts, off7) =>
                            match readU64 data off7 with
                            | none => none
                            | some (rraw, off8) =>
                              let ridx := (Int64.ofUInt64 rraw).toInt
                              if ridx < 0 || ridx ≥ vc.toNat then none
                              else some (RExpr.loop_ guard (vars.map (·.1))
                                  (vars.map (·.2)) inits nexts ridx.toNat, off8)
    -- 0x61 RecCall (v1.91, issue #985): UInt64 arg count + arg exprs +
    -- Int64 measure parameter index.
    | 0x61 =>
        match readU64 data off0 with
        | none => none
        | some (c, off1) =>
          if c == 0 || c > 64 then none
          else
            let rec readArgs (n : Nat) (off : Nat) (acc : List RExpr) :
                Option (List RExpr × Nat) :=
              match n with
              | 0 => some (acc.reverse, off)
              | n + 1 =>
                  match readRExpr data off with
                  | none => none
                  | some (e, off2) => readArgs n off2 (e :: acc)
            match readArgs c.toNat off1 [] with
            | none => none
            | some (args, off2) =>
              match readU64 data off2 with
              | none => none
              | some (mraw, off3) =>
                let mp := (Int64.ofUInt64 mraw).toInt
                if mp < 0 || mp ≥ c.toNat then none
                else some (RExpr.recCall_ args mp.toNat, off3)
    | _ => none

private def readFieldPath (data : ByteArray) (n : Nat) (offset : Nat) :
    Option (List Nat × Nat) :=
  match n with
  | 0 => some ([], offset)
  | n + 1 =>
    match readU64 data offset with
    | none => none
    | some (k, off1) =>
      if k > UInt64.ofNat fieldSelectorMaxFieldIndex then none
      else
        match readFieldPath data n off1 with
        | none => none
        | some (rest, off2) => some (k.toNat :: rest, off2)

private def readRRvalue (data : ByteArray) (offset : Nat) : Option (RRvalue × Nat) :=
  match readTag data offset with
  | none => none
  | some (tag, off0) =>
    match tag with
    -- 0x21 Use: operand
    | 0x21 =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.use op, off1)
        | none => none
    -- 0x22 BinaryOp: UInt64 form (1=Eq, 2=Lt, 3=And, 4=Or, 5=Le, 6=Gt, 7=Ge,
    -- 8=Ne) + operand lhs + operand rhs
    | 0x22 =>
        match readU64 data off0 with
        | none => none
        | some (formCode, off1) =>
          let form : Option RBinOpForm :=
            match formCode with
            | 1 => some RBinOpForm.eq
            | 2 => some RBinOpForm.lt
            | 3 => some RBinOpForm.and_
            | 4 => some RBinOpForm.or_
            | 5 => some RBinOpForm.le
            | 6 => some RBinOpForm.gt
            | 7 => some RBinOpForm.ge
            | 8 => some RBinOpForm.ne
            | _ => none
          match form with
          | none => none
          | some f =>
            match readROperand data off1 with
            | none => none
            | some (l, off2) =>
              match readROperand data off2 with
              | some (r, off3) => some (RRvalue.binaryOp f l r, off3)
              | none => none
    -- 0x23 AddChecked: operand lhs + operand rhs
    | 0x23 =>
        match readROperand data off0 with
        | none => none
        | some (l, off1) =>
          match readROperand data off1 with
          | some (r, off2) => some (RRvalue.addChecked l r, off2)
          | none => none
    -- 0x24 Expr: recursive expression tree
    | 0x24 =>
        match readRExpr data off0 with
        | some (e, off1) => some (RRvalue.expr e, off1)
        | none => none
    -- 0x28 IsFinite (v1.9, issue #984): one operand (the f64 place)
    | 0x28 =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.isFinite op, off1)
        | none => none
    -- 0x29 IsNan (v1.10, issue #984): one operand (the f64 place)
    | 0x29 =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.isNan op, off1)
        | none => none
    -- 0x2A IsInfinite (v1.11, issue #984): one operand (the f64 place)
    | 0x2A =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.isInfinite op, off1)
        | none => none
    -- 0x2B IsSignNegative (v1.13, issue #984): one operand (the f64 place)
    | 0x2B =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.isSignNegative op, off1)
        | none => none
    -- 0x2C IsSignPositive (v1.16, issue #984): one operand (the f64 place)
    | 0x2C =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.isSignPositive op, off1)
        | none => none
    -- 0x2D IsNormal (v1.18, issue #984): one operand (the f64 place)
    | 0x2D =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.isNormal op, off1)
        | none => none
    -- 0x2E IsSubnormal (v1.18, issue #984): one operand (the f64 place)
    | 0x2E =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.isSubnormal op, off1)
        | none => none
    -- 0x2F F64Abs (v1.19, issue #984): one operand (the f64 place)
    | 0x2F =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.f64Abs op, off1)
        | none => none
    -- 0x30 F64ToBits (v1.20, issue #984): one operand (the f64 place)
    | 0x30 =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.f64ToBits op, off1)
        | none => none
    -- 0x34 F64FromBits (v1.20, issue #984): one operand (the u64 place)
    | 0x34 =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.f64FromBits op, off1)
        | none => none
    -- 0x35 F64CopySign (v1.23, issue #984): two operands (magnitude, sign)
    | 0x35 =>
        match readROperand data off0 with
        | none => none
        | some (m, off1) =>
          match readROperand data off1 with
          | none => none
          | some (s, off2) => some (RRvalue.f64CopySign m s, off2)
    -- 0x36 F64Signum (v1.25, issue #984): one operand (the f64 place)
    | 0x36 =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.f64Signum op, off1)
        | none => none
    -- 0x37 F64Neg (v1.26, issue #984): one operand (the f64 place)
    | 0x37 =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.f64Neg op, off1)
        | none => none
    -- 0x38 F64Max (v1.27, issue #984): two operands (lhs, rhs)
    | 0x38 =>
        match readROperand data off0 with
        | none => none
        | some (l, off1) =>
          match readROperand data off1 with
          | none => none
          | some (r, off2) => some (RRvalue.f64Max l r, off2)
    -- 0x39 F64Min (v1.27, issue #984): two operands (lhs, rhs)
    | 0x39 =>
        match readROperand data off0 with
        | none => none
        | some (l, off1) =>
          match readROperand data off1 with
          | none => none
          | some (r, off2) => some (RRvalue.f64Min l r, off2)
    -- 0x3A F64NextUp (v1.28, issue #984): one operand (the f64 place)
    | 0x3A =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.f64NextUp op, off1)
        | none => none
    -- 0x3B F64NextDown (v1.28, issue #984): one operand (the f64 place)
    | 0x3B =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.f64NextDown op, off1)
        | none => none
    -- 0x3C F64Clamp (v1.30, issue #984): three operands (x, lo, hi)
    | 0x3C =>
        match readROperand data off0 with
        | none => none
        | some (x, off1) =>
          match readROperand data off1 with
          | none => none
          | some (lo, off2) =>
            match readROperand data off2 with
            | none => none
            | some (hi, off3) => some (RRvalue.f64Clamp x lo hi, off3)
    -- 0x3D BoolNot (v1.34, issue #984): one operand (the bool place)
    | 0x3D =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.boolNot op, off1)
        | none => none
    -- 0x51 HeapLen (v1.83, issue #986): one operand (the parent heap handle)
    | 0x51 =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.heapLen op, off1)
        | none => none
    -- 0x52 HeapIsEmpty (v1.83, issue #986): one operand (the parent handle)
    | 0x52 =>
        match readROperand data off0 with
        | some (op, off1) => some (RRvalue.heapIsEmpty op, off1)
        | none => none
    -- 0x53 Call (v1.95, issue #983): String callee + UInt64 arity + operand* +
    -- return type. The callee key must satisfy the closed structured grammar
    -- and the arity is capped; anything else fails closed.
    | 0x53 =>
        match readString data off0 with
        | none => none
        | some (callee, off1) =>
          if !rustCallCalleeSupported callee then none
          else
            match readU64 data off1 with
            | none => none
            | some (arityRaw, off2) =>
              if arityRaw > 8 then none
              else
                let arity := arityRaw.toNat
                let rec readCallArgs (n : Nat) (off : Nat) (acc : List ROperand) :
                    Option (List ROperand × Nat) :=
                  match n with
                  | 0 => some (acc.reverse, off)
                  | n + 1 =>
                    match readROperand data off with
                    | none => none
                    | some (a, off1) => readCallArgs n off1 (a :: acc)
                match readCallArgs arity off2 [] with
                | none => none
                | some (args, off3) =>
                  match readRType data off3 with
                  | some (rt, off4) => some (RRvalue.call callee args rt, off4)
                  | none => none
    -- 0x55 FieldRead (v2.21, issue #1731): additive tag for the structured
    -- field identity (the legacy v2.20 tag 0x54 is reserved and rejected by
    -- the v2.21 decoder, fail-closed). Payload = operand (the receiver place) +
    -- RType ownerType + RType receiverType + UInt64 ownerAdtId + String
    -- fieldName + UInt64 pathLen + pathLen * UInt64 layout indices + RType
    -- fieldType + RType retType. The full typed identity is re-checked at
    -- lowering against the receiver's declared tag and the result sort.
    | 0x55 =>
        match readROperand data off0 with
        | none => none
        | some (op, off1) =>
          match readRType data off1 with
          | none => none
          | some (ownerTy, off2) =>
            match readRType data off2 with
            | none => none
            | some (receiverTy, off3) =>
              match readU64 data off3 with
              | none => none
              | some (adtIdRaw, off4) =>
                if adtIdRaw > UInt64.ofNat fieldSelectorMaxOwnerDeclId then none
                else
                  match readString data off4 with
                  | none => none
                  | some (field, off5) =>
                    if field.isEmpty || field.length > fieldSelectorMaxFieldLen then none
                    else
                      match readU64 data off5 with
                      | none => none
                      | some (pathLenRaw, off6) =>
                        if pathLenRaw == 0 || pathLenRaw > 4 then none
                        else
                          match readFieldPath data pathLenRaw.toNat off6 with
                          | none => none
                          | some (path, off7) =>
                            match readRType data off7 with
                            | none => none
                            | some (fieldTy, off8) =>
                              match readRType data off8 with
                              | none => none
                              | some (retTy, off9) =>
                                if path.length != fieldSelectorMaxFieldPathDepth then none
                                else
                                  some (RRvalue.fieldRead op
                                    { ownerType := ownerTy,
                                      receiverType := receiverTy,
                                      ownerAdtId := adtIdRaw.toNat,
                                      fieldName := field,
                                      fieldPath := path,
                                      fieldType := fieldTy } retTy, off9)
    | _ => none

private def readRStmt (data : ByteArray) (offset : Nat) : Option (RStmt × Nat) :=
  match readTag data offset with
  | none => none
  | some (tag, off0) =>
    match tag with
    -- 0x11 StorageLive: String place
    | 0x11 =>
        match readString data off0 with
        | some (p, off1) => if p.isEmpty then none else some (RStmt.storageLive p, off1)
        | none => none
    -- 0x12 StorageDead: String place
    | 0x12 =>
        match readString data off0 with
        | some (p, off1) => if p.isEmpty then none else some (RStmt.storageDead p, off1)
        | none => none
    -- 0x13 Assign: String dest + rvalue
    | 0x13 =>
        match readString data off0 with
        | none => none
        | some (d, off1) =>
          if d.isEmpty then none
          else
            match readRRvalue data off1 with
            | some (rv, off2) => some (RStmt.assign d rv, off2)
            | none => none
    -- 0x14 Return
    | 0x14 => some (RStmt.returnStmt, off0)
    -- 0x15 Panic
    | 0x15 => some (RStmt.panic, off0)
    | _ => none

private def isArrayRType : RType -> Bool
  | .arrayT _ => true
  | _ => false

/-- Decode the full wire document: magic 0xA1, uint64 version (=3),
    modulePath, sourceIdentity, funcName, returnPlace, failureMode,
    paramCount × (name + type), retType, body (count + stmts).
    Trailing bytes and an empty body are hard failures. -/
private def readRFuncDoc (data : ByteArray) : Option RFunc := do
  let (tag, off1) ← readTag data 0
  if tag != 0xA1 then none
  let (ver, off2) ← readU64 data off1
  if ver != 3 then none
  let (modulePath, off3) ← readString data off2
  if modulePath.isEmpty then none
  let (sourceIdentity, off4) ← readString data off3
  if sourceIdentity.isEmpty then none
  let (funcName, off5) ← readString data off4
  if funcName.isEmpty then none
  let (returnPlace, off6) ← readString data off5
  if returnPlace.isEmpty then none
  let (fmCode, off7) ← readU64 data off6
  let failureObserved : Option Bool :=
    match fmCode with
    | 0 => some false
    | 1 => some true
    | _ => none
  let failureObserved ← failureObserved
  let (paramCount, off8) ← readU64 data off7
  let (params, off9) ← readParams data paramCount.toNat off8 []
  if params.any (fun entry => entry.1 == returnPlace) then none
  let (retType, off10) ← readRType data off9
  if isArrayRType retType then none
  let (bodyTag, off11) ← readTag data off10
  if bodyTag != 0x10 then none
  let (stmtCount, off12) ← readU64 data off11
  if stmtCount == 0 then none
  let (body, off13) ← readStmts data stmtCount.toNat off12 []
  if off13 != data.size then none
  some { modulePath := modulePath, sourceIdentity := sourceIdentity,
         funcName := funcName, returnPlace := returnPlace,
         failurePanicOnOverflowObserved := failureObserved,
         params := params, retType := retType, body := body }
where
  readParams : ByteArray → Nat → Nat → List (String × RType) →
      Option (List (String × RType) × Nat)
    | _, 0, offset, acc => some (acc.reverse, offset)
    | data, n + 1, offset, acc =>
        match readString data offset with
        | none => none
        | some (name, off1) =>
          let duplicate := acc.any (fun entry => entry.1 == name)
          if name.isEmpty || duplicate then none
          else
            match readRType data off1 with
            | some (ty, off2) => readParams data n off2 ((name, ty) :: acc)
            | none => none

  readStmts : ByteArray → Nat → Nat → List RStmt → Option (List RStmt × Nat)
    | _, 0, offset, acc => some (acc.reverse, offset)
    | data, n + 1, offset, acc =>
        match readRStmt data offset with
        | some (s, off1) => readStmts data n off1 (s :: acc)
        | none => none

-- ══════════════════════════════════════════════════════════════════════════
-- Certified-subset extraction rules (OWN reading — see header)
-- ══════════════════════════════════════════════════════════════════════════

abbrev REnv := List (String × RType)

private def envLookup : REnv → String → Option RType
  | [], _ => none
  | (n, t) :: rest, name => if n == name then some t else envLookup rest name

private def envBinds (env : REnv) (name : String) : Bool :=
  match envLookup env name with
  | some _ => true
  | none => false

/-- Width-uniform lifting: Axiom IR has only irtBitVec64 for machine
    integers; the u8/u32 width stays in the canonical and re-enters
    verification as range preconditions in specs. Bool is the Int 0/1
    embedding (v1.3 bool-expression row) — the same value sort as ints. -/
private def irTypeOf : RType → IRType
  | .int _ _ => IRType.bitVec64
  | .boolT => IRType.bitVec64
  | .refT _ => IRType.bitVec64
  | .adtT _ => IRType.bitVec64
  | .f64T => IRType.bitVec64
  | .arrayT _ => IRType.bitVec64

private def isScalarRType : RType -> Bool
  | .int _ _ => true
  | .boolT => true
  | _ => false

/-- Scalar comparison sort/width compatibility (issue #1735): the two
    operands must have the same scalar kind, width and signedness. -/
private def sameScalarRType : RType -> RType -> Bool
  | .int wa sa, .int wb sb => wa == wb && sa == sb
  | .boolT, .boolT => true
  | .f64T, .f64T => true
  | _, _ => false

/-- Integer ordering comparison (issue #1735): only same-sort/width integer
    operands are admitted; bool ordering, mixed sorts and opaque handles
    fail closed. -/
private def scalarIntCmp (op : BinOp) (lt rt : RType) (le re : IRExpr) :
    Option (IRExpr × RType) :=
  match lt, rt with
  | .int _ _, .int _ _ =>
      if sameScalarRType lt rt then
        some (IRExpr.binOp op le re, RType.boolT)
      else none
  | _, _ => none

/-- Operand → IR + the operand's canonical type.
    Copy and Move are reads of the same value - identical irVar.
    v1.7 opaque handles never carry a constant value (both legs fail closed).
    v1.21 (issue #984): the f64 bit-pattern token carries its exact binary64
    bit pattern as a constant - the IR image is the token value itself. -/
private def operandExpr (env : REnv) : ROperand → Option (IRExpr × RType)
  | .copy p =>
      match envLookup env p with
      | some (.arrayT _) => none
      | some t => some (IRExpr.var_ p (irTypeOf t), t)
      | none => none
  | .move p =>
      match envLookup env p with
      | some (.arrayT _) => none
      | some t => some (IRExpr.var_ p (irTypeOf t), t)
      | none => none
  | .constant v t =>
      if isScalarRType t || t == RType.f64T then some (IRExpr.lit v, t) else none

/-- Bool value → Prop coercion: a bool-typed VALUE (Int 0/1) becomes
    `e = 1`; a node already known to be a Prop passes through. The single
    coercion rule both INV-4 legs implement. -/
private def asBoolProp (e : IRExpr) (ty : RType) (isProp : Bool) : IRExpr :=
  if ty == RType.boolT && !isProp then
    IRExpr.binOp BinOp.eq e (IRExpr.lit 1)
  else e

private def sameRTypeKind (a b : RType) : Bool :=
  match a, b with
  | .int _ _, .int _ _ => true
  | .boolT, .boolT => true
  | .refT ta, .refT tb => ta == tb
  | .adtT ta, .adtT tb => ta == tb
  | .f64T, .f64T => true
  | .arrayT _, .arrayT _ => false
  | _, _ => false

/-- issue #977 (typed shared ref): identity equality between a typed reference handle
    (`refT`, an irVar operand) and a scalar integer discriminant LITERAL
    (`int`, an irLit operand) -- the enum-tag read. Mirrors the Nim leg's
    `rustDiscriminantHandleEq`: the handle value is the opaque discriminant
    token, never an address. An integer variable or any other pairing is
    refused. -/
private def discriminantRefLiteralEq (lt : RType) (le : IRExpr)
    (rt : RType) (re : IRExpr) : Bool :=
  match lt, rt, le, re with
  | .refT _, .int _ _, .var_ _ _, .lit _ => true
  | .int _ _, .refT _, .lit _, .var_ _ _ => true
  | _, _, _, _ => false

/- =====================================================================
    Reusable IEEE-754 binary64 semantic primitives (issue #1579, ADR-0125)

    Each helper below is one contract fragment of the language-independent
    F64 semantic contract (ADR-0125), HAND-WRITTEN here from the contract's
    denotation tables and independent of the Nim leg
    (src/verification/rust_extraction_agreement.nim rustF64*Expr helpers);
    there is no shared generator or copy-derivation between the two legs
    (INV-4). The helpers emit the same IRExpr trees the f64 operation defs
    emitted before this slice, so the serialized IR wire bytes are
    unchanged and every existing proof stays byte-identical.
    ===================================================================== -/

/-- SIGN_BIT_CLEAR(x): true iff bit 63 of the width-64 bit-pattern token is
    clear (unsigned x < 2^63). -/
private def f64SignBitClear (x : IRExpr) : IRExpr :=
  IRExpr.binOp BinOp.ltU x (IRExpr.lit 9223372036854775808)

/-- SIGN_BIT_SET(x): true iff bit 63 is set, i.e. `not SIGN_BIT_CLEAR(x)`. -/
private def f64SignBitSet (x : IRExpr) : IRExpr :=
  IRExpr.unaryOp UnaryOp.not_ (f64SignBitClear x)

/-- IS_ZERO(x): true iff the token is exactly +0.0 (x < 1) or exactly -0.0
    (sign bit set and x < 0x8000000000000001). -/
private def f64IsZero (x : IRExpr) : IRExpr :=
  IRExpr.binOp BinOp.or_
    (IRExpr.binOp BinOp.ltU x (IRExpr.lit 1))
    (IRExpr.binOp BinOp.and_
      (f64SignBitSet x)
      (IRExpr.binOp BinOp.ltU x (IRExpr.lit 9223372036854775809)))

/-- CLEAR_SIGN(x): the token with bit 63 cleared (if SIGN_BIT_CLEAR(x) then
    x else x - 2^63). -/
private def f64ClearSign (x : IRExpr) : IRExpr :=
  IRExpr.ifThenElse (f64SignBitClear x) x
    (IRExpr.binOp BinOp.sub x (IRExpr.lit 9223372036854775808))

/-- SET_SIGN(x): the token with bit 63 set, written with subtraction only
    (if SIGN_BIT_CLEAR(x) then MAX - ((MAX - x) - 2^63) else x; MAX = 2^64 - 1). -/
private def f64SetSign (x : IRExpr) : IRExpr :=
  let signBitLit : IRExpr := IRExpr.lit 9223372036854775808
  let maxU64Lit : IRExpr := IRExpr.lit 18446744073709551615
  let maxMinusX := IRExpr.binOp BinOp.sub maxU64Lit x
  let inner := IRExpr.binOp BinOp.sub maxMinusX signBitLit
  let xPosHalf := IRExpr.binOp BinOp.sub maxU64Lit inner
  IRExpr.ifThenElse (f64SignBitClear x) xPosHalf x

/-- STEP_PLUS_ONE(x): x + 1 over the unsigned token, written with subtraction
    only as MAX - ((MAX - x) - 1). -/
private def f64StepPlusOne (x : IRExpr) : IRExpr :=
  let maxU64Lit : IRExpr := IRExpr.lit 18446744073709551615
  let tinyLit : IRExpr := IRExpr.lit 1
  let maxMinusX := IRExpr.binOp BinOp.sub maxU64Lit x
  let inner := IRExpr.binOp BinOp.sub maxMinusX tinyLit
  IRExpr.binOp BinOp.sub maxU64Lit inner

/-- STEP_MINUS_ONE(x): x - 1 over the unsigned token. -/
private def f64StepMinusOne (x : IRExpr) : IRExpr :=
  IRExpr.binOp BinOp.sub x (IRExpr.lit 1)

/-- IEEE-754 binary64 finiteness (v1.9, issue #984) over the width-64
    bit-pattern token: true iff exponent bits 52..62 are not all ones. Over
    the unsigned token domain [0, 2^64-1] the finite patterns are exactly
    `x < 0x7FF0000000000000` or (`not (x < 0x8000000000000000)` and
    `x < 0xFFF0000000000000`), using unsigned less-than (BinOp.ltU). Mirrors
    the Nim leg's rustF64IsFinitePredicate byte-for-byte. -/
private def f64IsFinitePredicate (x : IRExpr) : IRExpr :=
  let posFinite := IRExpr.binOp BinOp.ltU x (IRExpr.lit 9218868437227405312)
  let negBelow := IRExpr.binOp BinOp.ltU x (IRExpr.lit 18442240474082181120)
  let negFinite := IRExpr.binOp BinOp.and_ (f64SignBitSet x) negBelow
  IRExpr.binOp BinOp.or_ posFinite negFinite

/-- IEEE-754 binary64 NaN (v1.10, issue #984) over the width-64 bit-pattern
    token: true iff exponent bits 52..62 are all ones AND fraction bits 51..0
    are non-zero (sign bit irrelevant). Over the unsigned token domain
    [0, 2^64-1] the NaN patterns are exactly
    (`not (x < 0x7FF0000000000001)` and `x < 0x8000000000000000`) or
    `not (x < 0xFFF0000000000001)`, using unsigned less-than (BinOp.ltU).
    Mirrors the Nim leg's rustF64IsNanPredicate byte-for-byte. -/
private def f64IsNanPredicate (x : IRExpr) : IRExpr :=
  let posBelowSign := f64SignBitClear x
  let posAboveLo := IRExpr.unaryOp UnaryOp.not_
    (IRExpr.binOp BinOp.ltU x (IRExpr.lit 9218868437227405313))
  let posNan := IRExpr.binOp BinOp.and_ posBelowSign posAboveLo
  let negNan := IRExpr.unaryOp UnaryOp.not_
    (IRExpr.binOp BinOp.ltU x (IRExpr.lit 18442240474082181121))
  IRExpr.binOp BinOp.or_ posNan negNan

/-- IEEE-754 binary64 infinity (v1.11, issue #984) over the width-64
    bit-pattern token: the two infinity patterns 0x7FF0000000000000 and
    0xFFF0000000000000 (exponent bits 52..62 all ones, fraction zero). Over
    the unsigned token domain [0, 2^64-1] each pattern is the single-point
    interval `not (x < lo) and (x < lo + 1)`, using unsigned less-than
    (BinOp.ltU). Mirrors the Nim leg's rustF64IsInfinitePredicate
    byte-for-byte. -/
private def f64IsInfinitePredicate (x : IRExpr) : IRExpr :=
  let posInf := IRExpr.binOp BinOp.and_
    (IRExpr.unaryOp UnaryOp.not_
      (IRExpr.binOp BinOp.ltU x (IRExpr.lit 9218868437227405312)))
    (IRExpr.binOp BinOp.ltU x (IRExpr.lit 9218868437227405313))
  let negInf := IRExpr.binOp BinOp.and_
    (IRExpr.unaryOp UnaryOp.not_
      (IRExpr.binOp BinOp.ltU x (IRExpr.lit 18442240474082181120)))
    (IRExpr.binOp BinOp.ltU x (IRExpr.lit 18442240474082181121))
  IRExpr.binOp BinOp.or_ posInf negInf

/-- IEEE-754 binary64 sign-bit test (v1.13, issue #984) over the width-64
    bit-pattern token: true iff the sign bit (bit 63) is set, i.e. the token
    is at least 0x8000000000000000. Over the unsigned token domain
    [0, 2^64-1]: not (x < 0x8000000000000000) using unsigned less-than
    (BinOp.ltU). Covers -0.0, negative finite values, -infinity and negative
    NaN payloads. Mirrors the Nim leg's rustF64IsSignNegativePredicate
    byte-for-byte. -/
private def f64IsSignNegativePredicate (x : IRExpr) : IRExpr :=
  f64SignBitSet x

/-- IEEE-754 binary64 sign-bit test (v1.16, issue #984) over the width-64
    bit-pattern token: true iff the sign bit (bit 63) is clear, i.e. the token
    is below 0x8000000000000000. Over the unsigned token domain [0, 2^64-1]:
    x < 0x8000000000000000 using unsigned less-than (BinOp.ltU). Covers +0.0,
    positive finite values, +infinity and positive NaN payloads. Mirrors the
    Nim leg's rustF64IsSignPositivePredicate byte-for-byte. -/
private def f64IsSignPositivePredicate (x : IRExpr) : IRExpr :=
  f64SignBitClear x

/-- IEEE-754 binary64 subnormal predicate (v1.18, issue #984) over the
    width-64 bit-pattern token: true iff exponent bits 52..62 are all zero
    AND the fraction is non-zero, i.e. 0 < x < 0x0010000000000000 or
    0x8000000000000001 <= x < 0x8010000000000000. Mirrors the Nim leg's
    rustF64IsSubnormalPredicate byte-for-byte. -/
private def f64IsSubnormalPredicate (x : IRExpr) : IRExpr :=
  let posSub := IRExpr.binOp BinOp.and_
    (IRExpr.binOp BinOp.ltU x (IRExpr.lit 4503599627370496))
    (IRExpr.unaryOp UnaryOp.not_
      (IRExpr.binOp BinOp.ltU x (IRExpr.lit 1)))
  let negSub := IRExpr.binOp BinOp.and_
    (IRExpr.binOp BinOp.and_
      (f64SignBitSet x)
      (IRExpr.binOp BinOp.ltU x (IRExpr.lit 9227875636482146304)))
    (IRExpr.unaryOp UnaryOp.not_
      (IRExpr.binOp BinOp.ltU x (IRExpr.lit 9223372036854775809)))
  IRExpr.binOp BinOp.or_ posSub negSub

/-- IEEE-754 binary64 normal-number predicate (v1.18, issue #984) over the
    width-64 bit-pattern token: true iff exponent bits 52..62 are neither all
    zeros nor all ones (zeroes, subnormals, infinity and NaN are false).
    Mirrors the Nim leg's rustF64IsNormalPredicate byte-for-byte. -/
private def f64IsNormalPredicate (x : IRExpr) : IRExpr :=
  let tinyPos := IRExpr.binOp BinOp.ltU x (IRExpr.lit 4503599627370496)
  let tinyNeg := IRExpr.binOp BinOp.and_
    (f64SignBitSet x)
    (IRExpr.binOp BinOp.ltU x (IRExpr.lit 9227875636482146304))
  let allZeroExp := IRExpr.binOp BinOp.or_ tinyPos tinyNeg
  IRExpr.binOp BinOp.and_ (f64IsFinitePredicate x)
    (IRExpr.unaryOp UnaryOp.not_ allZeroExp)

/-- IEEE-754 binary64 absolute value (v1.19, issue #984): clear the sign
    bit (bit 63): if x < 0x8000000000000000 then x else x - 0x8000000000000000.
    Mirrors the Nim leg's rustF64AbsExpr byte-for-byte. -/
private def f64AbsExpr (x : IRExpr) : IRExpr :=
  f64ClearSign x

/-- IEEE-754 binary64 copy-sign (v1.23, issue #984): keep the magnitude bits
    of `x` and take the sign bit of `y`:
      signClear(s)  = s < 0x8000000000000000
      clearSign(x)  = if signClear(x) then x else x - 0x8000000000000000
      setSign(x)    = if signClear(x) then MAX - ((MAX - x) - 0x8000000000000000)
                      else x            (MAX = 2^64 - 1)
      copysign(x,y) = if signClear(y) then clearSign(x) else setSign(x)
    The set-sign arm is subtraction-only (MAX - ((MAX - x) - 2^63) = x + 2^63
    for x < 2^63), mirroring the Nim leg's rustF64CopySignExpr byte-for-byte. -/
private def f64CopySignExpr (x y : IRExpr) : IRExpr :=
  let magClearSign := f64ClearSign x
  let magSetSign := f64SetSign x
  let ySignClear := f64SignBitClear y
  IRExpr.ifThenElse ySignClear magClearSign magSetSign

/-- Rust `f64::signum` (v1.25, issue #984): a NaN operand yields the
    canonical quiet NaN 0x7FF8000000000000 and every other token yields
    copysign(1.0, x) (+1.0 = 0x3FF0000000000000 or -1.0 = 0xBFF0000000000000
    from the sign bit of x). Mirrors the Nim leg's rustF64SignumExpr
    byte-for-byte. -/
private def f64SignumExpr (x : IRExpr) : IRExpr :=
  IRExpr.ifThenElse (f64IsNanPredicate x)
    (IRExpr.lit 9221120237041090560)
    (f64CopySignExpr (IRExpr.lit 4607182418800017408) x)

/-- IEEE-754 binary64 sign flip (v1.26, issue #984): flip the sign bit
    (bit 63) of `x` and keep every other bit:
      signClear(x) = x < 0x8000000000000000
      clearSign(x) = if signClear(x) then x else x - 0x8000000000000000
      setSign(x)   = if signClear(x) then MAX - ((MAX - x) - 0x8000000000000000)
                     else x            (MAX = 2^64 - 1)
      neg(x)       = if signClear(x) then setSign(x) else clearSign(x)
    Mirrors the Nim leg's rustF64NegExpr byte-for-byte. -/
private def f64NegExpr (x : IRExpr) : IRExpr :=
  IRExpr.ifThenElse (f64SignBitClear x) (f64SetSign x) (f64ClearSign x)

/-- IEEE-754 binary64 equality (v1.12, issue #984) over two width-64
    bit-pattern tokens a and b: true iff neither operand is NaN and the
    compared values are equal, i.e. bit-identical patterns OR both are zeros
    (+0.0 == -0.0). Over the unsigned token domain [0, 2^64-1]:
      sameBits(a,b) = not (a < b) and not (b < a)   (BinOp.ltU)
      isZero(z)     = z < 1 or (not (z < 0x8000000000000000) and
                                z < 0x8000000000000001)
      eq(a,b)       = notNaN(a) and notNaN(b) and
                      (sameBits(a,b) or (isZero(a) and isZero(b)))
    NaN patterns compare unequal even to themselves; +-infinity compare equal
    to themselves and unequal to each other. Mirrors the Nim leg's
    rustF64EqPredicate byte-for-byte. -/
private def f64EqPredicate (a b : IRExpr) : IRExpr :=
  let ltAB := IRExpr.binOp BinOp.ltU a b
  let ltBA := IRExpr.binOp BinOp.ltU b a
  let sameBits := IRExpr.binOp BinOp.and_
    (IRExpr.unaryOp UnaryOp.not_ ltAB) (IRExpr.unaryOp UnaryOp.not_ ltBA)
  let aZero := f64IsZero a
  let bZero := f64IsZero b
  let notNanA := IRExpr.unaryOp UnaryOp.not_ (f64IsNanPredicate a)
  let notNanB := IRExpr.unaryOp UnaryOp.not_ (f64IsNanPredicate b)
  IRExpr.binOp BinOp.and_
    (IRExpr.binOp BinOp.and_ notNanA notNanB)
    (IRExpr.binOp BinOp.or_ sameBits
      (IRExpr.binOp BinOp.and_ aZero bZero))

/-- IEEE-754 binary64 less-than (v1.17, issue #984) over two width-64
    bit-pattern tokens a and b: true iff neither operand is NaN, the
    operands are not both zeros, and either a is negative while b is not,
    or both are negative and b has the smaller unsigned magnitude pattern,
    or both are non-negative and a has the smaller unsigned pattern.
    Mirrors the Nim leg's rustF64LtPredicate byte-for-byte. -/
private def f64LtPredicate (a b : IRExpr) : IRExpr :=
  let ltASign := f64SignBitClear a
  let ltBSign := f64SignBitClear b
  let signA := f64SignBitSet a
  let signB := f64SignBitSet b
  let aZero := f64IsZero a
  let bZero := f64IsZero b
  let notBothZero := IRExpr.unaryOp UnaryOp.not_
    (IRExpr.binOp BinOp.and_ aZero bZero)
  let negVsNonNeg := IRExpr.binOp BinOp.and_ signA ltBSign
  let bothNegCmp := IRExpr.binOp BinOp.and_
    (IRExpr.binOp BinOp.and_ signA signB)
    (IRExpr.binOp BinOp.ltU b a)
  let bothNonNegCmp := IRExpr.binOp BinOp.and_
    (IRExpr.binOp BinOp.and_ ltASign ltBSign)
    (IRExpr.binOp BinOp.ltU a b)
  let rawOrder := IRExpr.binOp BinOp.and_ notBothZero
    (IRExpr.binOp BinOp.or_ negVsNonNeg
      (IRExpr.binOp BinOp.or_ bothNegCmp bothNonNegCmp))
  IRExpr.binOp BinOp.and_
    (IRExpr.binOp BinOp.and_
      (IRExpr.unaryOp UnaryOp.not_ (f64IsNanPredicate a))
      (IRExpr.unaryOp UnaryOp.not_ (f64IsNanPredicate b)))
    rawOrder

/-- IEEE-754 binary64 less-or-equal (v1.17, issue #984): a < b or a == b. -/
private def f64LePredicate (a b : IRExpr) : IRExpr :=
  IRExpr.binOp BinOp.or_ (f64LtPredicate a b) (f64EqPredicate a b)

/-- IEEE-754 binary64 `f64::clamp(x, lo, hi)` (v1.30, issue #984):
    `if x < lo then lo else if hi < x then hi else x` over the bit-pattern
    token order, reusing the v1.17 less-than predicate. A NaN x yields x
    itself. Mirrors the Nim leg's rustF64ClampExpr byte-for-byte. -/
private def f64ClampExpr (x lo hi : IRExpr) : IRExpr :=
  let xBelow := f64LtPredicate x lo
  let xAbove := f64LtPredicate hi x
  IRExpr.ifThenElse xBelow lo (IRExpr.ifThenElse xAbove hi x)

/-- IEEE-754 binary64 `f64::next_up(x)` (v1.28, issue #984): a NaN token or
    +infinity yields x itself; both zero tokens yield the smallest positive
    subnormal 0x0000000000000001; a positive token steps up x+1 (subtraction
    only: MAX - ((MAX - x) - 1)) and a negative token steps down x-1.
    Mirrors the Nim leg's rustF64NextUpExpr byte-for-byte. -/
private def f64NextUpExpr (x : IRExpr) : IRExpr :=
  let posInfLit : IRExpr := IRExpr.lit 9218868437227405312
  let tinyLit : IRExpr := IRExpr.lit 1
  let xNan := f64IsNanPredicate x
  let xPosInf := IRExpr.binOp BinOp.eq x posInfLit
  let xSignClear := f64SignBitClear x
  let xZero := f64IsZero x
  let xPlusOne := f64StepPlusOne x
  let xMinusOne := f64StepMinusOne x
  let stepped := IRExpr.ifThenElse xSignClear xPlusOne xMinusOne
  let zeroStep := IRExpr.ifThenElse xZero tinyLit stepped
  let keep := IRExpr.binOp BinOp.or_ xNan xPosInf
  IRExpr.ifThenElse keep x zeroStep

/-- IEEE-754 binary64 `f64::next_down(x)` (v1.28, issue #984): a NaN token or
    -infinity yields x itself; both zero tokens yield the smallest negative
    subnormal 0x8000000000000001; a positive token steps down x-1 and a
    negative token steps up x+1 (subtraction only: MAX - ((MAX - x) - 1)).
    Mirrors the Nim leg's rustF64NextDownExpr byte-for-byte. -/
private def f64NextDownExpr (x : IRExpr) : IRExpr :=
  let negInfLit : IRExpr := IRExpr.lit 18442240474082181120
  let negTinyLit : IRExpr := IRExpr.lit 9223372036854775809
  let xNan := f64IsNanPredicate x
  let xNegInf := IRExpr.binOp BinOp.eq x negInfLit
  let xSignClear := f64SignBitClear x
  let xZero := f64IsZero x
  let xPlusOne := f64StepPlusOne x
  let xMinusOne := f64StepMinusOne x
  let stepped := IRExpr.ifThenElse xSignClear xMinusOne xPlusOne
  let zeroStep := IRExpr.ifThenElse xZero negTinyLit stepped
  let keep := IRExpr.binOp BinOp.or_ xNan xNegInf
  IRExpr.ifThenElse keep x zeroStep

/-- IEEE-754 binary64 `f64::max(a, b)` (v1.27, issue #984) over the two
    width-64 bit-pattern tokens: one NaN operand yields the other operand,
    both NaN operands yield the first, otherwise `if b < a then a else b`
    (an ordered tie yields the second operand). Mirrors the Nim leg's
    rustF64MaxExpr byte-for-byte. -/
private def f64MaxExpr (a b : IRExpr) : IRExpr :=
  let bNan := f64IsNanPredicate b
  let aNan := f64IsNanPredicate a
  let ordered := IRExpr.ifThenElse (f64LtPredicate b a) a b
  IRExpr.ifThenElse bNan a (IRExpr.ifThenElse aNan b ordered)

/-- IEEE-754 binary64 `f64::min(a, b)` (v1.27, issue #984) over the two
    width-64 bit-pattern tokens: one NaN operand yields the other operand,
    both NaN operands yield the first, otherwise `if a < b then a else b`
    (an ordered tie yields the second operand). Mirrors the Nim leg's
    rustF64MinExpr byte-for-byte. -/
private def f64MinExpr (a b : IRExpr) : IRExpr :=
  let bNan := f64IsNanPredicate b
  let aNan := f64IsNanPredicate a
  let ordered := IRExpr.ifThenElse (f64LtPredicate a b) a b
  IRExpr.ifThenElse bNan a (IRExpr.ifThenElse aNan b ordered)

/-- Collapsed expression tree → IR + type + isProp. `isProp` distinguishes a
    Prop-valued bool node (comparison/combinator) from a bool VALUE
    (operand/ite, Int 0/1). -/
private def exprToIR (env : REnv) : RExpr → Option (IRExpr × RType × Bool)
  | .operand op =>
      match operandExpr env op with
      | some (e, t) => some (e, t, false)
      | none => none
  | .binaryOp form l r =>
      match exprToIR env l with
      | none => none
      | some (le, lt, lp) =>
        match exprToIR env r with
        | none => none
        | some (re, rt, rp) =>
          match form with
          | .eq =>
              if (!isScalarRType lt || !isScalarRType rt) &&
                  !sameRTypeKind lt rt &&
                  !discriminantRefLiteralEq lt le rt re then none
              else if lt == RType.f64T && rt == RType.f64T then
                some (f64EqPredicate le re, RType.boolT, true)
              else some (IRExpr.binOp BinOp.eq le re, RType.boolT, true)
          | .lt =>
              if lt == RType.f64T && rt == RType.f64T then
                some (f64LtPredicate le re, RType.boolT, true)
              else if !isScalarRType lt || !isScalarRType rt then none
              else some (IRExpr.binOp BinOp.lt le re, RType.boolT, true)
          | .le =>
              if lt == RType.f64T && rt == RType.f64T then
                some (f64LePredicate le re, RType.boolT, true)
              else none
          | .gt =>
              if lt == RType.f64T && rt == RType.f64T then
                some (f64LtPredicate re le, RType.boolT, true)
              else none
          | .ge =>
              if lt == RType.f64T && rt == RType.f64T then
                some (f64LePredicate re le, RType.boolT, true)
              else none
          | .ne =>
              if lt == RType.f64T && rt == RType.f64T then
                some (IRExpr.unaryOp UnaryOp.not_ (f64EqPredicate le re),
                      RType.boolT, true)
              else if isScalarRType lt && isScalarRType rt &&
                  lt != RType.f64T && rt != RType.f64T then
                -- v1.91 (issue #985): scalar INTEGER inequality (the measured
                -- loop guard `i != needle`), mirrored on the Nim leg.
                some (IRExpr.unaryOp UnaryOp.not_ (IRExpr.binOp BinOp.eq le re),
                      RType.boolT, true)
              else none
          | .and_ =>
              some (IRExpr.binOp BinOp.and_ (asBoolProp le lt lp)
                      (asBoolProp re rt rp), RType.boolT, true)
          | .or_ =>
              some (IRExpr.binOp BinOp.or_ (asBoolProp le lt lp)
                      (asBoolProp re rt rp), RType.boolT, true)
          | .add =>
              if lt == RType.f64T || rt == RType.f64T ||
                  !isScalarRType lt || !isScalarRType rt then none
              else some (IRExpr.binOp BinOp.add le re, lt, false)
          | .sub =>
              if lt == RType.f64T || rt == RType.f64T ||
                  !isScalarRType lt || !isScalarRType rt then none
              else some (IRExpr.binOp BinOp.sub le re, lt, false)
  | .ite c t e =>
      match exprToIR env c with
      | none => none
      | some (ce, ct, cp) =>
        match exprToIR env t with
        | none => none
        | some (te, tt, tp) =>
          match exprToIR env e with
          | none => none
          | some (ee, et, ep) =>
            if ct != RType.boolT then none
            else if !sameRTypeKind tt et then none
            else
              let cond := asBoolProp ce ct cp
              let tv := if tt == RType.boolT && tp then
                          IRExpr.ifThenElse te (IRExpr.lit 1) (IRExpr.lit 0)
                        else te
              let ev := if et == RType.boolT && ep then
                          IRExpr.ifThenElse ee (IRExpr.lit 1) (IRExpr.lit 0)
                        else ee
              some (IRExpr.ifThenElse cond tv ev, tt, false)
  | .not_ inner =>
      -- v1.48 (issue #984): collapsed-tree boolean negation. A Prop-valued
      -- operand negates in Prop form (`not_`); a bool VALUE operand uses the
      -- v1.34 value complement `1 - value`; both results are bool typed.
      match exprToIR env inner with
      | none => none
      | some (ie, it, ip) =>
        if it != RType.boolT then none
        else if ip then
          some (IRExpr.unaryOp UnaryOp.not_ ie, RType.boolT, true)
        else
          some (IRExpr.binOp BinOp.sub (IRExpr.lit 1) ie, RType.boolT, false)
  | .isFinite_ inner =>
      -- v1.49 (issue #984): collapsed-tree f64::is_finite predicate. The
      -- operand must be f64-typed; the result is a Prop-valued bool
      -- (`f64IsFinitePredicate`), mirroring the Nim leg's rexIsFinite arm.
      match exprToIR env inner with
      | none => none
      | some (ie, it, _) =>
        if it == RType.f64T then
          some (f64IsFinitePredicate ie, RType.boolT, true)
        else none
  | .isNan_ inner =>
      -- v1.52 (issue #984): collapsed-tree f64::is_nan predicate. The
      -- operand must be f64-typed; the result is a Prop-valued bool
      -- (`f64IsNanPredicate`), mirroring the Nim leg's rexIsNan arm.
      match exprToIR env inner with
      | none => none
      | some (ie, it, _) =>
        if it == RType.f64T then
          some (f64IsNanPredicate ie, RType.boolT, true)
        else none
  | .isInfinite_ inner =>
      -- v1.53 (issue #984): collapsed-tree f64::is_infinite predicate. The
      -- operand must be f64-typed; the result is a Prop-valued bool
      -- (`f64IsInfinitePredicate`), mirroring the Nim leg's rexIsInfinite
      -- arm.
      match exprToIR env inner with
      | none => none
      | some (ie, it, _) =>
        if it == RType.f64T then
          some (f64IsInfinitePredicate ie, RType.boolT, true)
        else none
  | .isSignNegative_ inner =>
      -- v1.54 (issue #984): collapsed-tree f64::is_sign_negative predicate.
      -- The operand must be f64-typed; the result is a Prop-valued bool
      -- (`f64IsSignNegativePredicate`), mirroring the Nim leg's
      -- rexIsSignNegative arm.
      match exprToIR env inner with
      | none => none
      | some (ie, it, _) =>
        if it == RType.f64T then
          some (f64IsSignNegativePredicate ie, RType.boolT, true)
        else none
  | .isSignPositive_ inner =>
      -- v1.55 (issue #984): collapsed-tree f64::is_sign_positive predicate.
      -- The operand must be f64-typed; the result is a Prop-valued bool
      -- (`f64IsSignPositivePredicate`), mirroring the Nim leg's
      -- rexIsSignPositive arm.
      match exprToIR env inner with
      | none => none
      | some (ie, it, _) =>
        if it == RType.f64T then
          some (f64IsSignPositivePredicate ie, RType.boolT, true)
        else none
  | .isNormal_ inner =>
      -- v1.56 (issue #984): collapsed-tree f64::is_normal predicate. The
      -- operand must be f64-typed; the result is a Prop-valued bool
      -- (`f64IsNormalPredicate`), mirroring the Nim leg's rexIsNormal arm.
      match exprToIR env inner with
      | none => none
      | some (ie, it, _) =>
        if it == RType.f64T then
          some (f64IsNormalPredicate ie, RType.boolT, true)
        else none
  | .isSubnormal_ inner =>
      -- v1.57 (issue #984): collapsed-tree f64::is_subnormal predicate. The
      -- operand must be f64-typed; the result is a Prop-valued bool
      -- (`f64IsSubnormalPredicate`), mirroring the Nim leg's rexIsSubnormal
      -- arm.
      match exprToIR env inner with
      | none => none
      | some (ie, it, _) =>
        if it == RType.f64T then
          some (f64IsSubnormalPredicate ie, RType.boolT, true)
        else none
  | .f64Neg_ inner =>
      -- v1.58 (issue #984): collapsed-tree float negation (UnaryOp Neg(Wrap)
      -- on one f64-typed place). The operand must be f64-typed; the result
      -- is the v1.26 bit-pattern sign flip `f64NegExpr`, mirroring the Nim
      -- leg's rexF64Neg arm.
      match exprToIR env inner with
      | none => none
      | some (ie, it, _) =>
        if it == RType.f64T then
          some (f64NegExpr ie, RType.f64T, false)
        else none
  | .f64Abs_ inner =>
      -- v1.59 (issue #984): collapsed-tree f64::abs Call returning into the
      -- return place. The operand must be f64-typed; the result is the
      -- v1.19 bit-pattern absolute value `f64AbsExpr`, mirroring the Nim
      -- leg's rexF64Abs arm.
      match exprToIR env inner with
      | none => none
      | some (ie, it, _) =>
        if it == RType.f64T then
          some (f64AbsExpr ie, RType.f64T, false)
        else none
  | .f64NextUp_ inner =>
      -- v1.60 (issue #984): collapsed-tree f64::next_up Call returning into
      -- the return place. The operand must be f64-typed; the result is the
      -- v1.28 bit-pattern nextUp `f64NextUpExpr`, mirroring the Nim leg's
      -- rexF64NextUp arm.
      match exprToIR env inner with
      | none => none
      | some (ie, it, _) =>
        if it == RType.f64T then
          some (f64NextUpExpr ie, RType.f64T, false)
        else none
  | .f64NextDown_ inner =>
      -- v1.61 (issue #984): collapsed-tree f64::next_down Call returning into
      -- the return place. The operand must be f64-typed; the result is the
      -- v1.28 bit-pattern nextDown `f64NextDownExpr`, mirroring the Nim leg's
      -- rexF64NextDown arm.
      match exprToIR env inner with
      | none => none
      | some (ie, it, _) =>
        if it == RType.f64T then
          some (f64NextDownExpr ie, RType.f64T, false)
        else none
  | .f64Signum_ inner =>
      -- v1.62 (issue #984): collapsed-tree f64::signum Call returning into the
      -- return place. The operand must be f64-typed; the result is the v1.25
      -- bit-pattern signum `f64SignumExpr`, mirroring the Nim leg's
      -- rexF64Signum arm.
      match exprToIR env inner with
      | none => none
      | some (ie, it, _) =>
        if it == RType.f64T then
          some (f64SignumExpr ie, RType.f64T, false)
        else none
  | .f64NegCall_ inner =>
      -- v1.63 (issue #984): collapsed-tree `x.neg()` Neg trait-method Call
      -- returning into the return place. The operand must be f64-typed; the
      -- result is the v1.26 bit-pattern sign flip `f64NegExpr`, mirroring the
      -- Nim leg's rexF64NegCall arm.
      match exprToIR env inner with
      | none => none
      | some (ie, it, _) =>
        if it == RType.f64T then
          some (f64NegExpr ie, RType.f64T, false)
        else none
  | .f64CopySign_ mag sign =>
      -- v1.64 (issue #984): collapsed-tree f64::copysign Call returning into
      -- the return place. Both operands must be f64-typed; the result is the
      -- v1.23 bit-pattern copysign `f64CopySignExpr`, mirroring the Nim leg's
      -- rexF64CopySign arm.
      match exprToIR env mag with
      | none => none
      | some (me, mt, _) =>
        if mt != RType.f64T then none
        else
          match exprToIR env sign with
          | none => none
          | some (se, st, _) =>
            if st != RType.f64T then none
            else some (f64CopySignExpr me se, RType.f64T, false)
  | .f64Max_ lhs rhs =>
      -- v1.65 (issue #984): collapsed-tree f64::max Call returning into the
      -- return place. Both operands must be f64-typed; the result is the
      -- v1.27 bit-pattern maximum `f64MaxExpr`, mirroring the Nim leg's
      -- rexF64Max arm.
      match exprToIR env lhs with
      | none => none
      | some (le, lt, _) =>
        if lt != RType.f64T then none
        else
          match exprToIR env rhs with
          | none => none
          | some (re, rt, _) =>
            if rt != RType.f64T then none
            else some (f64MaxExpr le re, RType.f64T, false)
  | .f64Min_ lhs rhs =>
      -- v1.66 (issue #984): collapsed-tree f64::min Call returning into the
      -- return place. Both operands must be f64-typed; the result is the
      -- v1.27 bit-pattern minimum `f64MinExpr`, mirroring the Nim leg's
      -- rexF64Min arm.
      match exprToIR env lhs with
      | none => none
      | some (le, lt, _) =>
        if lt != RType.f64T then none
        else
          match exprToIR env rhs with
          | none => none
          | some (re, rt, _) =>
            if rt != RType.f64T then none
            else some (f64MinExpr le re, RType.f64T, false)
  | .f64Clamp_ x lo hi =>
      -- v1.67 (issue #984): collapsed-tree f64::clamp Call returning into the
      -- return place. All three operands must be f64-typed; the result is the
      -- v1.30 `f64ClampExpr`, mirroring the Nim leg's rexF64Clamp arm.
      match exprToIR env x with
      | none => none
      | some (xe, xt, _) =>
        if xt != RType.f64T then none
        else
          match exprToIR env lo with
          | none => none
          | some (le, lt, _) =>
            if lt != RType.f64T then none
            else
              match exprToIR env hi with
              | none => none
              | some (he, ht, _) =>
                if ht != RType.f64T then none
                else some (f64ClampExpr xe le he, RType.f64T, false)
  | .loop_ guard vars varTys inits nexts resultIdx =>
      -- v1.91 (issue #985): collapsed-tree bounded loop. The loop state
      -- variables are Int-sorted (width-uniform lifting); the guard evaluates
      -- under the nextEnv (state variables shadowed by the loop state); the
      -- result is irLoop lkWhile with loopBody = the per-variable transitions
      -- as an irLet chain ending in the LAST next expression, mirroring the
      -- Nim leg's collapsedLoopArm byte-for-byte.
      if vars.isEmpty || vars.length != varTys.length ||
          varTys.any (fun ty => isArrayRType ty) ||
          vars.any (fun name => envBinds env name) ||
          vars.length != inits.length || vars.length != nexts.length ||
          resultIdx >= vars.length then none
      else
        let nextEnv : REnv := (vars.zip varTys) ++ env
        match exprToIR nextEnv guard with
        | none => none
        | some (ge, gt, _) =>
          if gt != RType.boolT then none
          else
            let rec evalInts (e : RExpr) (isNext : Bool) : Option (IRExpr × RType) :=
              match exprToIR (if isNext then nextEnv else env) e with
              | none => none
              | some (ve, vt, _) =>
                  match vt with
                  | RType.int _ _ => some (ve, vt)
                  | _ => none
            let rec loopList (es : List RExpr) (isNext : Bool) (acc : List IRExpr) :
                Option (List IRExpr) :=
              match es with
              | [] => some acc.reverse
              | e :: rest =>
                  match exprToIR (if isNext then nextEnv else env) e with
                  | none => none
                  | some (ve, vt, _) =>
                      match vt with
                      | RType.int _ _ => loopList rest isNext (ve :: acc)
                      | _ => none
            match loopList inits false [] with
            | none => none
            | some initsIR =>
              match loopList nexts true [] with
              | none => none
              | some nextsIR =>
                let body :=
                  match nextsIR.reverse with
                  | [] => IRExpr.lit 0
                  | last :: restN =>
                      let pairs := (vars.reverse.tail).zip restN
                      pairs.foldl (fun acc (p : String × IRExpr) =>
                        IRExpr.letIn p.1 p.2 acc false) last
                match varTys[resultIdx]? with
                | none => none
                | some stateTy =>
                    some (IRExpr.loop LoopKind.while_ vars initsIR ge none body
                      [] none, stateTy, false)
  | .recCall_ args measureParam =>
      -- v1.91 (issue #985): collapsed-tree structural self-recursive call.
      -- Every argument must be integer-sorted; the result is irRecCall with
      -- the lowered arguments in parameter order, mirroring the Nim leg's
      -- collapsedRecCallArm.
      if args.isEmpty || measureParam >= args.length then none
      else
        let rec evalArgs (es : List RExpr) (acc : List IRExpr × RType) :
            Option (List IRExpr × RType) :=
          match es with
          | [] => some acc
          | e :: rest =>
              match exprToIR env e with
              | none => none
              | some (ve, vt, _) =>
                  match vt with
                  | RType.int _ _ => evalArgs rest (ve :: acc.1, vt)
                  | _ => none
        match evalArgs args ([], RType.boolT) with
        | none => none
        | some (argIR, ty) => some (IRExpr.recCall argIR.reverse, ty, false)

/-- Rvalue -> IR + result type.
    BinaryOp(Eq/Lt) → binOp, result bool (a Prop).
    BinaryOp(And/Or) → binOp on the Prop forms of both operands, result bool.
    Expr → the collapsed tree (see exprToIR).
    AddChecked → binOp add on the value path, result = lhs type; the
    overflow→Panic edge is the tool-layer failureMode fact, not program
    semantics (overflow-reachable inputs are outside the certified domain). -/
private def rvalueExprUnchecked (env : REnv) : RRvalue -> Option (Prod IRExpr RType)
  | .use op => operandExpr env op
  | .binaryOp form l r =>
      match operandExpr env l with
      | none => none
      | some (le, lt) =>
        match operandExpr env r with
        | none => none
        | some (re, rt) =>
          match form with
          | .eq =>
              if lt == RType.f64T && rt == RType.f64T then
                some (f64EqPredicate le re, RType.boolT)
              else if isScalarRType lt && isScalarRType rt then
                if sameScalarRType lt rt then
                  some (IRExpr.binOp BinOp.eq le re, RType.boolT)
                else none
              else if sameRTypeKind lt rt then
                some (IRExpr.binOp BinOp.eq le re, RType.boolT)
              else none
          | .lt =>
              if lt == RType.f64T && rt == RType.f64T then
                some (f64LtPredicate le re, RType.boolT)
              else scalarIntCmp BinOp.lt lt rt le re
          | .le =>
              if lt == RType.f64T && rt == RType.f64T then
                some (f64LePredicate le re, RType.boolT)
              else scalarIntCmp BinOp.le lt rt le re
          | .gt =>
              if lt == RType.f64T && rt == RType.f64T then
                some (f64LtPredicate re le, RType.boolT)
              else scalarIntCmp BinOp.gt lt rt le re
          | .ge =>
              if lt == RType.f64T && rt == RType.f64T then
                some (f64LePredicate re le, RType.boolT)
              else scalarIntCmp BinOp.ge lt rt le re
          | .ne =>
              if lt == RType.f64T && rt == RType.f64T then
                some (IRExpr.unaryOp UnaryOp.not_ (f64EqPredicate le re),
                      RType.boolT)
              else if isScalarRType lt && isScalarRType rt &&
                  sameScalarRType lt rt then
                some (IRExpr.unaryOp UnaryOp.not_ (IRExpr.binOp BinOp.eq le re),
                      RType.boolT)
              else none
          | .and_ =>
              some (IRExpr.binOp BinOp.and_ (asBoolProp le lt false)
                      (asBoolProp re rt false), RType.boolT)
          | .or_ =>
              some (IRExpr.binOp BinOp.or_ (asBoolProp le lt false)
                      (asBoolProp re rt false), RType.boolT)
          | .add =>
              if lt == RType.f64T || rt == RType.f64T ||
                  !isScalarRType lt || !isScalarRType rt then none
              else some (IRExpr.binOp BinOp.add le re, lt)
          | .sub =>
              if lt == RType.f64T || rt == RType.f64T ||
                  !isScalarRType lt || !isScalarRType rt then none
              else some (IRExpr.binOp BinOp.sub le re, lt)
  | .addChecked l r =>
      match operandExpr env l with
      | none => none
      | some (le, lt) =>
        match operandExpr env r with
        | none => none
        | some (re, rt) =>
          if !isScalarRType lt || !isScalarRType rt then none
          else some (IRExpr.binOp BinOp.add le re, lt)
  | .expr e =>
      match exprToIR env e with
      | none => none
      | some (ie, it, _) => some (ie, it)
  | .isFinite op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        if ot != RType.f64T then none
        else some (f64IsFinitePredicate oe, RType.boolT)
  | .isNan op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        if ot != RType.f64T then none
        else some (f64IsNanPredicate oe, RType.boolT)
  | .isInfinite op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        if ot != RType.f64T then none
        else some (f64IsInfinitePredicate oe, RType.boolT)
  | .isSignNegative op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        if ot != RType.f64T then none
        else some (f64IsSignNegativePredicate oe, RType.boolT)
  | .isSignPositive op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        if ot != RType.f64T then none
        else some (f64IsSignPositivePredicate oe, RType.boolT)
  | .isNormal op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        if ot != RType.f64T then none
        else some (f64IsNormalPredicate oe, RType.boolT)
  | .isSubnormal op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        if ot != RType.f64T then none
        else some (f64IsSubnormalPredicate oe, RType.boolT)
  | .f64Abs op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        if ot != RType.f64T then none
        else some (f64AbsExpr oe, RType.f64T)
  | .f64ToBits op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        if ot != RType.f64T then none
        else some (oe, RType.int 64 false)
  | .f64FromBits op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        if ot != RType.int 64 false then none
        else some (oe, RType.f64T)
  | .f64CopySign magOp signOp =>
      match operandExpr env magOp with
      | none => none
      | some (me, mt) =>
        if mt != RType.f64T then none
        else
          match operandExpr env signOp with
          | none => none
          | some (se, st) =>
            if st != RType.f64T then none
            else some (f64CopySignExpr me se, RType.f64T)
  | .f64Signum op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        if ot != RType.f64T then none
        else some (f64SignumExpr oe, RType.f64T)
  | .f64Neg op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        if ot != RType.f64T then none
        else some (f64NegExpr oe, RType.f64T)
  | .f64Max lOp rOp =>
      match operandExpr env lOp with
      | none => none
      | some (le, lt) =>
        if lt != RType.f64T then none
        else
          match operandExpr env rOp with
          | none => none
          | some (re, rt) =>
            if rt != RType.f64T then none
            else some (f64MaxExpr le re, RType.f64T)
  | .f64Min lOp rOp =>
      match operandExpr env lOp with
      | none => none
      | some (le, lt) =>
        if lt != RType.f64T then none
        else
          match operandExpr env rOp with
          | none => none
          | some (re, rt) =>
            if rt != RType.f64T then none
            else some (f64MinExpr le re, RType.f64T)
  | .f64NextUp op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        if ot != RType.f64T then none
        else some (f64NextUpExpr oe, RType.f64T)
  | .f64NextDown op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        if ot != RType.f64T then none
        else some (f64NextDownExpr oe, RType.f64T)
  | .f64Clamp xOp loOp hiOp =>
      match operandExpr env xOp with
      | none => none
      | some (xe, xt) =>
        if xt != RType.f64T then none
        else
          match operandExpr env loOp with
          | none => none
          | some (le, lt) =>
            if lt != RType.f64T then none
            else
              match operandExpr env hiOp with
              | none => none
              | some (he, ht) =>
                if ht != RType.f64T then none
                else some (f64ClampExpr xe le he, RType.f64T)
  | .boolNot op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        if ot != RType.boolT then none
        else some (IRExpr.binOp BinOp.sub (IRExpr.lit 1) oe, RType.boolT)
  | .heapLen op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        match ot with
        | .refT tag =>
            if heapHandleSupported tag then
              some (IRExpr.call "heapLen" [oe], RType.int 64 false)
            else none
        | _ => none
  | .heapIsEmpty op =>
      match operandExpr env op with
      | none => none
      | some (oe, ot) =>
        match ot with
        | .refT tag =>
            if heapHandleSupported tag then
              some (IRExpr.binOp BinOp.eq (IRExpr.call "heapIsEmpty" [oe])
                      (IRExpr.lit 1), RType.boolT)
            else none
        | _ => none
  | .call callee args retTy =>
      -- v1.95 (issue #983): interprocedural straight-line call. The callee
      -- key must be in the closed structured grammar, the arity capped, and
      -- every argument a place operand (constants stay fail-closed). The
      -- IR image is the uninterpreted application `callee(args)` typed by
      -- the carried return sort, mirroring the Nim leg's irCall.
      if !rustCallCalleeSupported callee || args.length > 8 ||
          isArrayRType retTy then none
      else
        let rec go (xs : List ROperand) (acc : List IRExpr) :
            Option (List IRExpr) :=
          match xs with
          | [] => some acc.reverse
          | a :: rest =>
              match a with
              | .constant _ _ => none
              | _ =>
                  match operandExpr env a with
                  | none => none
                  | some (e, _) => go rest (e :: acc)
        match go args [] with
        | none => none
        | some argEs => some (IRExpr.call callee argEs, retTy)
  | .fieldRead op identity retTy =>
      -- v2.21 (issue #1731): typed read-only field projection. Every typed
      -- component of the structured identity is re-checked (owner rtyAdt
      -- path, shared receiver reference tag, bounded type_decls id, closed
      -- field name, single-step layout path within the index cap, closed
      -- scalar declared field type equal to the result sort). The receiver
      -- operand must be a place of the declared shared reference; the IR
      -- image is `fieldSel|<owner>|<field>(receiver)`, identical to the Nim
      -- leg's fieldReadRvalueArm (INV-4 byte agreement).
      match fieldReadIdentitySupported identity with
      | none => none
      | some owner =>
        if identity.fieldType != retTy then none
        else
          match identity.fieldPath with
          | [step] =>
            if step > fieldSelectorMaxFieldIndex then none
            else
              match operandExpr env op with
              | none => none
              | some (oe, ot) =>
                match ot, identity.receiverType with
                | .refT tag, .refT rtag =>
                    if tag != rtag then none
                    else some (IRExpr.call (fieldSelectorKey owner identity.fieldName) [oe],
                                retTy)
                | _, _ => none
          | _ => none

/-- No array-typed value may cross an rvalue boundary. The unchecked arm above
    handles the existing scalar/opaque grammar; this wrapper is the final
    fail-closed guard for hand-built wires with array call or field results. -/
private def rvalueExpr (env : REnv) (rv : RRvalue) : Option (Prod IRExpr RType) :=
  match rvalueExprUnchecked env rv with
  | some (e, ty) => if isArrayRType ty then none else some (e, ty)
  | none => none

/-- Bindings fold outermost-first in statement order (first binding = the
    outermost let), matching the wire codec's documented fold discipline. -/
private def wrapBindings (bindings : List (String × IRExpr)) (body : IRExpr) : IRExpr :=
  bindings.foldr (fun (n, v) rest => IRExpr.letIn n v rest false) body

/-- A bool-return body already in Prop form (comparison/combinator) needs
    the Int 0/1 embedding; a body already in bool-VALUE form (operand, ite,
    etc.) is left unchanged, mirroring the Nim leg's `typ == irtBool` test.
    Boolean negation of a Prop (`not_ e`, e.g. the v1.13 sign-bit predicate
    or the v1.34 bool negation) is itself a Prop. -/
private def isPropValue (e : IRExpr) : Bool :=
  match e with
  | .binOp op _ _ =>
      match op with
      | .eq | .lt | .le | .gt | .ge | .and_ | .or_ | .ltU => true
      | _ => false
  | .unaryOp op e =>
      match op with
      | .not_ => isPropValue e
      | _ => false
  | _ => false

/-- Statement walk: accumulate let-bindings in statement order, keep the
    return-place assignment as the body expression. Single-assignment is
    enforced (SSA-fresh places); Return must be the LAST statement; Panic
    and the storage markers have no value-IR image. -/
private partial def convertStmts (returnPlace : String) (env : REnv)
    (bindings : List (String × IRExpr)) (bodyO : Option IRExpr) :
    List RStmt → Option (List (String × IRExpr) × Option IRExpr)
  | [] => some (bindings, bodyO)
  | s :: rest =>
      match s with
      | .storageLive _ => convertStmts returnPlace env bindings bodyO rest
      | .storageDead _ => convertStmts returnPlace env bindings bodyO rest
      | .panic => convertStmts returnPlace env bindings bodyO rest
      | .returnStmt =>
          if rest.isEmpty then some (bindings, bodyO)
          else none
      | .assign dest rv =>
          match rvalueExpr env rv with
          | none => none
          | some (ve, vt) =>
            if dest == returnPlace then
              match bodyO with
              | some _ => none  -- re-assignment of the return place
              | none => convertStmts returnPlace env bindings (some ve) rest
            else
              match envLookup env dest with
              | some _ => none  -- re-assignment of a local (v1 is SSA-fresh)
              | none =>
                -- v1.34 bool value discipline: a non-return bool destination
                -- bound to a Prop-valued rvalue is embedded as the Int 0/1
                -- value ite(prop,1,0), mirroring the Nim leg.
                let vv :=
                  if vt == RType.boolT && isPropValue ve then
                    IRExpr.ifThenElse ve (IRExpr.lit 1) (IRExpr.lit 0)
                  else ve
                convertStmts returnPlace (env ++ [(dest, vt)]) (bindings ++ [(dest, vv)]) bodyO rest

private def isArrayParamPlace (params : List (Prod String RType))
    (place : String) : Bool :=
  match params with
  | [] => false
  | (name, ty) :: rest =>
      (name == place && isArrayRType ty) || isArrayParamPlace rest place

private def bodyUsesArrayParamPlace (params : List (Prod String RType)) :
    List RStmt -> Bool
  | [] => false
  | s :: rest =>
      let here :=
        match s with
        | .storageLive place => isArrayParamPlace params place
        | .storageDead place => isArrayParamPlace params place
        | .assign dest _ => isArrayParamPlace params dest
        | _ => false
      here || bodyUsesArrayParamPlace params rest

/-- Func extraction: params seed the type env; the return place MUST have
    been assigned (no lit-0 default — fail-closed). A bool return whose body
    is a Prop is embedded as the Int 0/1 value `ite(prop, 1, 0)` — the SAME
    expression the Nim leg derives and the spec post's bool RHS lowers to.
    A bool return already in value form is not re-wrapped. -/
private def extractFunc : RFunc → Option (String × IRExpr)
  | f =>
      if isArrayRType f.retType || bodyUsesArrayParamPlace f.params f.body then none
      else
        match convertStmts f.returnPlace f.params [] none f.body with
        | some (bindings, some body) =>
            let bodyValue :=
              if f.retType == RType.boolT && isPropValue body then
                IRExpr.ifThenElse body (IRExpr.lit 1) (IRExpr.lit 0)
              else body
            some (f.funcName, wrapBindings bindings bodyValue)
        | _ => none

-- ══════════════════════════════════════════════════════════════════════════
-- Independent IR binary encoder (own 8-byte-aligned IR wire, matching
-- src/infrastructure/ir_binary_codec.nim byte-for-byte on the subset)
-- ══════════════════════════════════════════════════════════════════════════

namespace RefEncoder

private def emptyBA : ByteArray :=
  "".toUTF8

/-- Bytes must be pushed directly, never round-tripped through a Unicode
    char (a ≥0x80 byte via String.singleton would emit a 2-byte UTF-8
    sequence and corrupt the wire). -/
private def b1 (b : UInt8) : ByteArray :=
  ByteArray.empty.push b

private def zeros (n : Nat) : ByteArray :=
  (List.range n).foldl (fun acc _ => acc ++ b1 0) emptyBA

private def padTo8 (len : Nat) (buf : ByteArray) : ByteArray :=
  buf ++ zeros (align8w len - len)

private def u8lo (v : UInt64) : UInt8 :=
  UInt8.ofNatClamp ((v &&& 255).toNat)

private def putU64 (v : UInt64) (buf : ByteArray) : ByteArray :=
  buf ++ (List.range 8).foldl
    (fun acc k => acc ++ b1 (u8lo (v >>> ((8 * k).toUInt64))))
    emptyBA

/-- Literal payload encoding, byte-exact with ir_binary_codec.nim:
    the SIGNED domain [−2^63, 2^63) travels under tag 0x01 as the exact
    two's-complement int64 bits; the u64 domain [2^63, 2^64) travels under
    tag 0x0F as the raw uint64 bits. `v` outside [−2^63, 2^64) → none
    (fail-closed — the silent `Int64.ofInt` truncation is retired: a
    truncated wire would disagree with the Nim leg instead of failing). -/
private def putLitPayload (v : Int) : Option (UInt8 × ByteArray) :=
  if v < -9223372036854775808 then none
  else if v >= 18446744073709551616 then none
  else if v < 9223372036854775808 then
    some (0x01, putU64 (Int64.toUInt64 (Int64.ofInt v)) emptyBA)
  else
    -- v ∈ [2^63, 2^64): `UInt64.ofNat` is modulo-2^64, and the guard makes
    -- the wrap a no-op — the raw bits are exact.
    some (0x0F, putU64 (UInt64.ofNat v.toNat) emptyBA)

private def putString (s : String) (buf : ByteArray) : ByteArray :=
  let raw := s.toUTF8
  ((putU64 (UInt64.ofNat raw.size) emptyBA) ++ raw ++ zeros (align8w raw.size - raw.size)) ++ buf

private def putTag (tag : UInt8) (buf : ByteArray) : ByteArray :=
  let body := b1 tag ++ zeros 7 ++ buf
  body ++ zeros (align8w body.size - body.size)

private def encodeIRType : IRType → Option ByteArray
  | .bitVec64 => some (putTag 0x01 emptyBA)
  | .bool => some (putTag 0x02 emptyBA)
  -- list/string/enum/variant: outside the Rust certified subset
  | _ => none

/-- Nim BinOpKind ordinals (axiom_ir.nim): boAdd = 0, boSub = 1, boLt = 9,
    boLe = 10, boGt = 11, boGe = 12, boAnd = 13, boOr = 14, boEq = 15,
    boLtU = 16. The Rust subset produces only these forms. -/
private def binOpNum : BinOp → Option UInt64
  | .add => some 0
  | .sub => some 1
  | .lt => some 9
  | .le => some 10
  | .gt => some 11
  | .ge => some 12
  | .and_ => some 13
  | .or_ => some 14
  | .eq => some 15
  | .ltU => some 16
  | _ => none

private partial def encodeIRList (enc : IRExpr → Option ByteArray)
    (args : List IRExpr) : Option ByteArray :=
  match args with
  | [] => some emptyBA
  | a :: rest =>
      match enc a with
      | none => none
      | some ab =>
          match encodeIRList enc rest with
          | none => none
          | some rb => some (ab ++ rb)

private partial def encodeIR : IRExpr → Option ByteArray
  | .lit v =>
      match putLitPayload v with
      | none => none
      | some (tag, payload) => some (putTag tag payload)
  | .var_ name ty =>
      match encodeIRType ty with
      | none => none
      | some tb => some (putTag 0x03 ((putString name emptyBA) ++ tb))
  | .letIn name val body false =>
      match encodeIR val with
      | none => none
      | some vb =>
        match encodeIR body with
        | none => none
        | some bb => some (putTag 0x04 (putString name (vb ++ bb)))
  | .binOp op lhs rhs =>
      match binOpNum op with
      | none => none
      | some on =>
        match encodeIR lhs with
        | none => none
        | some lb =>
          match encodeIR rhs with
          | none => none
          | some rb => some (putTag 0x08 ((putU64 on emptyBA) ++ lb ++ rb))
  | .ifThenElse cond thenE elseE =>
      match encodeIR cond with
      | none => none
      | some cb =>
        match encodeIR thenE with
        | none => none
        | some tb =>
          match encodeIR elseE with
          | none => none
          | some eb => some (putTag 0x05 (cb ++ tb ++ eb))
  -- unaryOp not_ (uoNot ordinal 0) - the v1.9 finiteness predicate's
  -- `not (x < 2^63)` arm; bvNot/bvNeg are never produced by the subset.
  | .unaryOp .not_ a =>
      match encodeIR a with
      | none => none
      | some ab => some (putTag 0x09 ((putU64 0 emptyBA) ++ ab))
  -- irCall (v1.83, issue #986): the two uninterpreted heap-handle symbols
  -- heapLen / heapIsEmpty (each with exactly one argument);
  -- v1.95 (issue #983): additionally the interprocedural call application
  -- whose name is a closed structured callee key with at most 8 arguments;
  -- the wire payload is String(name) + UInt64(count) + IRExpr[count],
  -- byte-identical to ir_binary_codec.serializeIRExprAligned (0x07 = irCall).
  -- Any other call name or arity fails closed.
  | .call name args =>
      let heapOk := (name == "heapLen" || name == "heapIsEmpty") && args.length == 1
      let rustCallOk := rustCallCalleeSupported name && args.length <= 8
      let fieldSelOk := fieldSelectorKeySupported name && args.length == 1
      if !heapOk && !rustCallOk && !fieldSelOk then none
      else
        match encodeIRList encodeIR args with
        | none => none
        | some argBytes =>
            some (putTag 0x07 ((putString name emptyBA) ++ (putU64 (UInt64.ofNat args.length) emptyBA) ++ argBytes))
  | .recCall args =>
      -- v1.91 (issue #985): irRecCall wire 0x0A: UInt64(count) + IRExpr[count]
      match encodeIRList encodeIR args with
      | none => none
      | some argBytes =>
          some (putTag 0x0A ((putU64 (UInt64.ofNat args.length) emptyBA) ++ argBytes))
  | .loop kind vars inits cond step body invariants variant_ =>
      -- v1.91 (issue #985): irLoop wire 0x0B: UInt64(loopKind) + StringSeq(vars)
      -- + IRExprSeq(inits) + IRExpr(cond) + IRExpr?(step) + IRExpr(body)
      -- + IRExprSeq(invariants) + IRExpr?(variant), byte-identical to
      -- ir_binary_codec.serializeIRExprAligned.
      let kindNum : Option UInt64 :=
        match kind with
        | LoopKind.for_ => some 0
        | LoopKind.while_ => some 1
      match kindNum with
      | none => none
      | some kn =>
        match encodeIR cond with
        | none => none
        | some cb =>
          match encodeIR body with
          | none => none
          | some bb =>
            match encodeIRList encodeIR inits with
            | none => none
            | some ib =>
              match encodeIRList encodeIR invariants with
              | none => none
              | some invb =>
                let stepB : Option ByteArray :=
                  match step with
                  | none => some (putTag 0x00 emptyBA)
                  | some e => match encodeIR e with
                              | none => none
                              | some sb => some sb
                let varB : Option ByteArray :=
                  match variant_ with
                  | none => some (putTag 0x00 emptyBA)
                  | some e => match encodeIR e with
                              | none => none
                              | some vb => some vb
                match stepB, varB with
                | none, _ => none
                | _, none => none
                | some sb, some vb =>
                  let varsB := putU64 (UInt64.ofNat vars.length) emptyBA
                  -- string list body: count + per string
                  let rec encStrs (ss : List String) : Option ByteArray :=
                    match ss with
                    | [] => some emptyBA
                    | x :: rest =>
                        match encStrs rest with
                        | none => none
                        | some rb => some ((putString x emptyBA) ++ rb)
                  match encStrs vars with
                  | none => none
                  | some vbytes =>
                    some (putTag 0x0B ((putU64 kn emptyBA) ++ varsB ++ vbytes ++
                      (putU64 (UInt64.ofNat inits.length) emptyBA) ++ ib ++
                      cb ++ sb ++ bb ++
                      (putU64 (UInt64.ofNat invariants.length) emptyBA) ++ invb ++
                      vb))
  -- floatLit, compile-time let, case, call, other unary ops, stringLit, cast:
  -- outside the Rust certified subset (fail-closed)
  | _ => none

end RefEncoder

/-- Encode an extracted IRExpr to the IR binary wire (8-byte aligned).
    `none` → the IR contains a construct outside the certified subset. -/
private def encodeIRToBytes (ir : IRExpr) : Option ByteArray :=
  RefEncoder.encodeIR ir

-- ══════════════════════════════════════════════════════════════════════════
-- IO entry — `RustReferenceExtractor.lean --ast <file> --out <file>`
-- (run by the differential via `lake env lean --run`, cwd = repo root)
-- ══════════════════════════════════════════════════════════════════════════

/-- Worker mode: decode the rust wire from `astPath`, extract the function's
    IRExpr, encode it to the IR binary wire, write to `outPath`.
    Exit codes: 0 OK · 1 decode/extract/encode failure · 2 IO failure.
    Fail-closed: any unsupported node or malformed byte is a hard failure. -/
def extractIRFile (astPath : String) (outPath : String) : IO UInt32 := do
  let astBytes ← try
    IO.FS.readBinFile (System.FilePath.mk astPath)
  catch _ =>
    IO.eprint s!"RustReferenceExtractor: cannot read {astPath}\n"
    return (2 : UInt32)
  match readRFuncDoc astBytes with
  | none =>
      IO.eprint "RustReferenceExtractor: FAIL (malformed rust wire or unsupported node kind)\n"
      return (1 : UInt32)
  | some f =>
    match extractFunc f with
    | none =>
        IO.eprint "RustReferenceExtractor: FAIL (unsupported construct in certified-subset extraction)\n"
        return (1 : UInt32)
    | some (_name, ir) =>
      match encodeIRToBytes ir with
      | none =>
          IO.eprint "RustReferenceExtractor: FAIL (IR contains a construct outside the certified subset)\n"
          return (1 : UInt32)
      | some outBytes =>
        try
          IO.FS.writeBinFile (System.FilePath.mk outPath) outBytes
        catch _ =>
          IO.eprint s!"RustReferenceExtractor: cannot write {outPath}\n"
          return (2 : UInt32)
        IO.print "RustReferenceExtractor: OK\n"
        return (0 : UInt32)

end AxiomRustRef

/-- Entry point: `--ast <wire.bin> --out <ir.bin>` (argv[0] may be present
    or absent depending on the launcher). Top-level `main` — `lean --run`
    resolves it in the root namespace (Lake lean_exe contract). -/
def main (args : List String) : IO UInt32 := do
  match args with
  | ["--ast", astPath, "--out", outPath] => AxiomRustRef.extractIRFile astPath outPath
  | [_prog, "--ast", astPath, "--out", outPath] => AxiomRustRef.extractIRFile astPath outPath
  | _ =>
    IO.eprint "Usage: lean --run RustReferenceExtractor.lean --ast <rustwire.bin> --out <ir.bin>\n"
    return (1 : UInt32)
