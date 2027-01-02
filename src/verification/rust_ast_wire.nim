import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}

## Rust Canonical Wire Codec — deterministic serialization of the Rust
## certified-subset shared canonical (feat/rust-subject-v1).
##
## PURPOSE
##   Serialize/deserialize the closed 11-kind Rust canonical
##   (src/core/trusted/rust_canonical.nim) into a stable, deterministic,
##   8-byte-aligned binary form that BOTH INV-4 legs share: the Nim leg
##   derives IR from the canonical object, the Lean reference extractor
##   (proofs/IR/RustReferenceExtractor.lean) decodes THIS wire with its OWN
##   decoder. Tag style follows src/verification/ast_wire.nim (1-byte tag +
##   7 padding bytes per slot; LE scalars; length-prefixed strings) — but
##   this is a DIFFERENT wire: it serializes the Rust canonical, and unlike
##   ast_wire it is round-trip complete (serializer AND deserializer).
##
## SUPPORTED GRAMMAR — exactly the measured 11 LLBC node kinds; the tag
## table IS the grammar (anything not listed is unrepresentable):
##   statements  StorageLive (0x11), StorageDead (0x12), Assign (0x13),
##               Return (0x14), Panic (0x15)
##   rvalues     Use (0x21), BinaryOp (0x22, form codes 1=Eq, 2=Lt, 3=And,
##               4=Or, plus the additive v1.17 5=Le, 6=Gt, 7=Ge and the
##               additive v1.32 8=Ne; older
##               readers fail closed on them), AddChecked (0x23), Expr
##               (0x24 - the Switch collapse's
##               recursive expression tree), IsFinite (0x28 - one operand,
##               the v1.9 f64::is_finite lowering; additive tag, older
##               readers fail closed on it), IsNan (0x29 - one operand, the
##               v1.10 f64::is_nan lowering; additive tag, older readers
##               fail closed on it), IsInfinite (0x2A - one operand, the
##               v1.11 f64::is_infinite lowering; additive tag, older
##               readers fail closed on it), IsSignNegative (0x2B - one
##               operand, the v1.13 f64::is_sign_negative lowering; additive
##               tag, older readers fail closed on it), IsSignPositive (0x2C -
##               one operand, the v1.16 f64::is_sign_positive lowering;
##               additive tag, older readers fail closed on it), IsNormal
##               (0x2D) and IsSubnormal (0x2E) - one operand each, the v1.18
##               f64::is_normal / is_subnormal lowerings; additive tags,
##               older readers fail closed on them), F64Abs (0x2F - one
##               operand, the v1.19 f64::abs lowering; additive tag, older
##               readers fail closed on it), ToBits (0x30 - one operand, the
##               v1.20 f64::to_bits lowering; additive tag, older readers
##               fail closed on it), FromBits (0x34 - one operand, the v1.20
##               f64::from_bits lowering; additive tag, older readers fail
##               closed on it), CopySign (0x35 - two operands, the v1.23
##               f64::copysign lowering; additive tag, older readers fail
##               closed on it), Signum (0x36 - one operand, the v1.25
##               f64::signum lowering; additive tag, older readers fail
##               closed on it), F64Neg (0x37 - one operand, the v1.26 float
##               negation lowering; additive tag, older readers fail closed
##               on it), F64Max (0x38 - two operands; the v1.27 f64::max
##               lowering; additive tag, older readers fail closed on it),
##               F64Min (0x39 - two operands; the v1.27 f64::min lowering;
##               additive tag, older readers fail closed on it), F64NextUp
##               (0x3A - one operand; the v1.28 f64::next_up lowering;
##               additive tag, older readers fail closed on it), F64NextDown
##               (0x3B - one operand; the v1.28 f64::next_down lowering;
##               additive tag, older readers fail closed on it), F64Clamp
##               (0x3C - three operands; the v1.30 f64::clamp lowering;
##               additive tag, older readers fail closed on it), BoolNot
##               (0x3D - one operand; the v1.34 UnaryOp Not boolean
##               negation lowering; additive tag, older readers fail closed
##               on it)
##   expr        Operand (0x25) | BinaryOp (0x26, form code + expr + expr) |
##               Ite (0x27, cond + then + else) — v3 only
##   operands    Copy (0x31), Move (0x32), Constant (0x33, value + domain
##               code + type; v2 adds the 8-byte domain code after the value:
##               0 = signed int64 payload, 1 = unsigned u64 payload (≥ 2^63
##               enforced — the u64 domain never travels as a negative
##               reinterpretation))
##   types       0x41 + kind(0=int,1=bool,2=ref,3=adt,4=float,5=array) +
##               widthBits + signedness(0/1) [+ str typeTag for kind 2/3/5];
##               the closed set accepts int/8|32|64/unsigned,
##               bool/1/unsigned, ref/64/unsigned, adt/64/unsigned with a
##               non-empty typeTag, float/64/unsigned (the v1.8 f64
##               bit-pattern token), and array/64/unsigned with the closed
##               v2.24 array tag. The kind 2/3/4/5 payloads are additive v3
##               extensions: kind 0/1 encodings and the wire version stay
##               byte-identical, and older readers fail closed on unknown
##               kind codes.
##   failureMode uint64: 0 = noneObserved, 1 = panicOnOverflowObserved —
##               a TOOL-LAYER observation record (rustc/Charon, this build
##               profile), NOT a program-meaning claim (ADR-0030 D2:
##               fsObserved cap / fingerprint→evidence only)
##
## FAIL-CLOSED RULES (never skip, never default):
##   rweUnsupportedKind — unknown node tag or out-of-domain enum code
##                        (binary form, signedness code, failureMode code)
##   rweUnsupportedType — well-formed type triple outside the closed v1 set
##   rweMalformed       — bounds violations, empty names/places, counts that
##                        do not match the payload, trailing bytes after the
##                        root node, an empty body, a body whose last
##                        statement is not Return
##   The decoder additionally re-runs validateRustCanonical on the decoded
##   tree, so decode(encode(c)) cannot produce a canonical the trusted
##   module would reject.
##
## WIRE LAYOUT (8-byte aligned, ast_wire tag style):
##   magic 0xA1 (8-byte slot) · uint64 version (=3 — v1→v2 added the Constant
##   domain code; v2→v3 added the expression tree and the Lt/And/Or form
##   codes. Readers fail closed on any other version — the generations are
##   coherent, never mixed)
##   · str modulePath · str sourceIdentity · str funcName · str returnPlace
##   · uint64 failureMode · uint64 paramCount · (str name · type)*
##   · type retType · body
##   body := 0x10 · uint64 count · stmt*
##   type := 0x41 · uint64 kind · uint64 widthBits · uint64 signedness
##           [+ str typeTag when kind is 2 (ref), 3 (adt), or 5 (array)]
##           [kind 4 (float) carries no typeTag]
##   constant := 0x33 · uint64 value-bits · uint64 domain (0=signed int64,
##               1=unsigned u64) · type
##   isFinite   := 0x28 + operand (v1.9, issue #984 - the measured
##               f64::is_finite intrinsic call; additive, older readers fail
##               closed on the unknown tag)
##   isNan      := 0x29 + operand (v1.10, issue #984 - the measured
##               f64::is_nan intrinsic call; additive, older readers fail
##               closed on the unknown tag)
##   isInfinite := 0x2A + operand (v1.11, issue #984 - the measured
##               f64::is_infinite intrinsic call; additive, older readers
##               fail closed on the unknown tag)
##   isSignNegative := 0x2B + operand (v1.13, issue #984 - the measured
##               f64::is_sign_negative intrinsic call; additive, older
##               readers fail closed on the unknown tag)
##   isSignPositive := 0x2C + operand (v1.16, issue #984 - the measured
##               f64::is_sign_positive intrinsic call; additive, older
##               readers fail closed on the unknown tag)
##   isNormal   := 0x2D + operand (v1.18, issue #984 - the measured
##               f64::is_normal intrinsic call; additive)
##   isSubnormal := 0x2E + operand (v1.18, issue #984 - the measured
##               f64::is_subnormal intrinsic call; additive)
##   f64Abs     := 0x2F + operand (v1.19, issue #984 - the measured f64::abs
##               intrinsic call; additive)
##   toBits     := 0x30 + operand (v1.20, issue #984 - the measured
##               f64::to_bits intrinsic call; additive)
##   fromBits   := 0x34 + operand (v1.20, issue #984 - the measured
##               f64::from_bits intrinsic call; additive)
##   copySign   := 0x35 + operand + operand (v1.23, issue #984 - the measured
##               f64::copysign intrinsic call: magnitude x then sign y;
##               additive)
##   signum     := 0x36 + operand (v1.25, issue #984 - the measured
##               f64::signum intrinsic call; additive)
##   f64Neg     := 0x37 + operand (v1.26, issue #984 - the measured float
##               negation UnaryOp Neg(Wrap) on an f64 operand; additive)
##   f64Max     := 0x38 + operand + operand (v1.27, issue #984 - the measured
##               f64::max intrinsic call, two f64 operands; additive)
##   f64Min     := 0x39 + operand + operand (v1.27, issue #984 - the measured
##               f64::min intrinsic call, two f64 operands; additive)
##   f64NextUp  := 0x3A + operand (v1.28, issue #984 - the measured
##               f64::next_up intrinsic call, one f64 operand; additive)
##   f64NextDown := 0x3B + operand (v1.28, issue #984 - the measured
##               f64::next_down intrinsic call, one f64 operand; additive)
##   f64Clamp   := 0x3C + operand + operand + operand (v1.30, issue #984 -
##               the measured f64::clamp intrinsic call, three f64 operands;
##               additive)
##   boolNot    := 0x3D + operand (v1.34, issue #984 - the measured
##               straight-line UnaryOp Not on a bool operand; additive)
##   call       := 0x53 + str callee + uint64 arity + operand* + type ret
##               (v1.95, issue #983 - interprocedural straight-line call to a
##               certified free function; additive)

import core/trusted/rust_canonical

type
  RustWireError* = enum
    rweNone
    rweUnsupportedKind
    rweUnsupportedType
    rweMalformed

  RustWireOutcome* = object
    ## Per-node serialize outcome (first error aborts the whole wire).
    ok*: bool
    error*: RustWireError
    kind*: string

  RustWireResult* = object
    ok*: bool
    bytes*: seq[byte]
    error*: RustWireError
    kindName*: string

  RustWireDecodeResult* = object
    ok*: bool
    canonical*: RustCanonical
    error*: RustWireError
    kindName*: string

const
  rwMagic* = 0xA1'u8
  rwVersion* = 3'u64
  ## v3 (2026-11-12 bool-expression row): adds the rrvExpr tag + the
  ## recursive expression tree (rexOperand/rexBinaryOp/rexIte) and the
  ## Lt/And/Or form codes. v2 readers fail closed on the version; v3 readers
  ## fail closed on v2 (coherent-generation switch — no v2 artifact carries
  ## the new forms).
  # statement tags
  rwBody* = 0x10'u8
  rwStorageLive* = 0x11'u8
  rwStorageDead* = 0x12'u8
  rwAssign* = 0x13'u8
  rwReturn* = 0x14'u8
  rwPanic* = 0x15'u8
  # rvalue tags
  rwUse* = 0x21'u8
  rwBinaryOp* = 0x22'u8
  rwAddChecked* = 0x23'u8
  rwExpr* = 0x24'u8
  rwIsFinite* = 0x28'u8
  ## v1.9 (issue #984): the measured `f64::is_finite` intrinsic call low-
  ## ered to ONE operand (payload = operand, same shape as rwUse). Additive
  ## on wire version 3: every existing tag encoding is byte-identical and
  ## older readers reject the unknown tag with rweUnsupportedKind.
  rwIsNan* = 0x29'u8
  ## v1.10 (issue #984): the measured `f64::is_nan` intrinsic call lowered
  ## to ONE operand (payload = operand, same shape as rwUse/rwIsFinite).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwIsInfinite* = 0x2A'u8
  ## v1.11 (issue #984): the measured `f64::is_infinite` intrinsic call
  ## lowered to ONE operand (payload = operand, same shape as rwUse/rwIsNan).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwIsSignNegative* = 0x2B'u8
  ## v1.13 (issue #984): the measured `f64::is_sign_negative` intrinsic call
  ## lowered to ONE operand (payload = operand, same shape as rwUse/rwIsInfinite).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwIsSignPositive* = 0x2C'u8
  ## v1.16 (issue #984): the measured `f64::is_sign_positive` intrinsic call
  ## lowered to ONE operand (payload = operand, same shape as rwUse/rwIsSignNegative).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwIsNormal* = 0x2D'u8
  ## v1.18 (issue #984): the measured `f64::is_normal` intrinsic call lowered
  ## to ONE operand (payload = operand, same shape as rwUse/rwIsSignPositive).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwIsSubnormal* = 0x2E'u8
  ## v1.18 (issue #984): the measured `f64::is_subnormal` intrinsic call
  ## lowered to ONE operand (payload = operand, same shape as rwUse/rwIsNormal).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwF64Abs* = 0x2F'u8
  ## v1.19 (issue #984): the measured `f64::abs` intrinsic call lowered to
  ## ONE operand (payload = operand, same shape as rwUse/rwIsSubnormal).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwF64ToBits* = 0x30'u8
  ## v1.20 (issue #984): the measured `f64::to_bits` intrinsic call lowered
  ## to ONE operand (payload = operand, same shape as rwUse/rwF64Abs).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwF64FromBits* = 0x34'u8
  ## v1.20 (issue #984): the measured `f64::from_bits` intrinsic call
  ## lowered to ONE operand (payload = operand, same shape as rwUse/rwF64ToBits).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwF64CopySign* = 0x35'u8
  ## v1.23 (issue #984): the measured `f64::copysign` intrinsic call lowered
  ## to TWO operands (payload = magnitude operand then sign operand, the
  ## AddChecked two-operand shape with rtyFloat operands). Additive on wire
  ## version 3: every existing tag encoding stays byte-identical and older
  ## readers reject the unknown tag with rweUnsupportedKind.
  rwF64Signum* = 0x36'u8
  ## v1.25 (issue #984): the measured `f64::signum` intrinsic call lowered to
  ## ONE operand (payload = operand, same shape as rwUse/rwF64Abs). Additive
  ## on wire version 3: every existing tag encoding stays byte-identical and
  ## older readers reject the unknown tag with rweUnsupportedKind.
  rwF64Neg* = 0x37'u8
  ## v1.26 (issue #984): the measured float negation `-x` (UnaryOp Neg(Wrap)
  ## on an f64 operand) lowered to ONE operand (payload = operand, same shape
  ## as rwUse/rwF64Signum). Additive on wire version 3: every existing tag
  ## encoding stays byte-identical and older readers reject the unknown tag
  ## with rweUnsupportedKind.
  rwF64Max* = 0x38'u8
  ## v1.27 (issue #984): the measured `f64::max` intrinsic call lowered to
  ## TWO operands (lhs then rhs, same shape as rwF64CopySign). Additive on
  ## wire version 3: every existing tag encoding stays byte-identical and
  ## older readers reject the unknown tag with rweUnsupportedKind.
  rwF64Min* = 0x39'u8
  ## v1.27 (issue #984): the measured `f64::min` intrinsic call lowered to
  ## TWO operands (lhs then rhs, same shape as rwF64CopySign). Additive on
  ## wire version 3: every existing tag encoding stays byte-identical and
  ## older readers reject the unknown tag with rweUnsupportedKind.
  rwF64NextUp* = 0x3A'u8
  ## v1.28 (issue #984): the measured `f64::next_up` intrinsic call lowered
  ## to ONE operand (payload = operand, same shape as rwUse/rwF64Signum).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwF64NextDown* = 0x3B'u8
  ## v1.28 (issue #984): the measured `f64::next_down` intrinsic call lowered
  ## to ONE operand (payload = operand, same shape as rwUse/rwF64Signum).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwF64Clamp* = 0x3C'u8
  ## v1.30 (issue #984): the measured `f64::clamp` intrinsic call lowered to
  ## THREE operands (x, lo, hi). Additive on wire version 3: every existing
  ## tag encoding stays byte-identical and older readers reject the unknown
  ## tag with rweUnsupportedKind.
  rwBoolNot* = 0x3D'u8
  ## v1.34 (issue #984): the measured straight-line `UnaryOp Not` on a bool
  ## place lowered to ONE operand (payload = operand, same shape as rwUse).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwFieldRead* = 0x54'u8
  ## v2.20 (issue #1731): legacy pre-correction field-read tag. Its payload
  ## (owner string + field string + index + result sort, without the structured
  ## owner/receiver/type_decls identity) is superseded by the v2.21 additive tag
  ## 0x55 below; it is retained as a reserved constant and is neither emitted
  ## nor accepted by the v2.21 decoder (fail-closed on the legacy tag).
  rwFieldReadStructured* = 0x55'u8
  ## v2.21 (issue #1731): typed read-only field projection with a structured
  ## identity derived from the LLBC type tables. Payload = operand (receiver
  ## place) + type ownerType (rtyAdt) + type receiverType (shared rtyRef) +
  ## uint64 ownerAdtId (type_decls index) + str fieldName + uint64 pathLen +
  ## pathLen * uint64 layout indices + type fieldType (declared LLBC field
  ## sort) + type retType (result sort). Additive on wire version 3: every
  ## existing tag encoding stays byte-identical and older readers reject the
  ## unknown tag with rweUnsupportedKind.
  rwCall* = 0x53'u8
  ## v1.95 (issue #983): interprocedural straight-line call to a certified
  ## free function. Payload = str callee key + uint64 arity + operand* +
  ## type (return sort). Additive on wire version 3: every existing tag
  ## encoding stays byte-identical and older readers reject the unknown tag
  ## with rweUnsupportedKind.
  rwHeapLen* = 0x51'u8
  ## v1.83 (issue #986): the measured inherent heap-handle `len(&self)` call
  ## lowered to ONE operand (the parent heap handle place; payload = operand,
  ## same shape as rwUse). Additive on wire version 3: every existing tag
  ## encoding stays byte-identical and older readers reject the unknown tag
  ## with rweUnsupportedKind.
  rwHeapIsEmpty* = 0x52'u8
  ## v1.83 (issue #986): the measured inherent heap-handle `is_empty(&self)`
  ## call lowered to ONE operand (the parent heap handle place). Additive on
  ## wire version 3: every existing tag encoding stays byte-identical and
  ## older readers reject the unknown tag with rweUnsupportedKind.
  # expression-tree tags (payload of rwExpr)
  rwExprOperand* = 0x25'u8
  rwExprBinaryOp* = 0x26'u8
  rwExprIte* = 0x27'u8
  rwExprNot* = 0x3E'u8
  ## v1.48 (issue #984): boolean negation inside a collapsed expression tree
  ## (the measured UnaryOp Not on a bool place after the boolean Switch
  ## collapse). Payload = one recursive expression. Additive on wire version
  ## 3: every existing tag encoding stays byte-identical and older readers
  ## reject the unknown tag with rweUnsupportedKind.
  rwExprIsFinite* = 0x3F'u8
  ## v1.49 (issue #984): the opaque f64::is_finite intrinsic call inside a
  ## collapsed expression tree (the measured `if x.is_finite() { x } else
  ## { 0.0 }`). Payload = one recursive expression (the f64 operand tree).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwExprIsNan* = 0x40'u8
  ## v1.52 (issue #984): the opaque f64::is_nan intrinsic call inside a
  ## collapsed expression tree (the measured `if x.is_nan() { 0.0 } else
  ## { x }`). Payload = one recursive expression (the f64 operand tree).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwExprIsInfinite* = 0x42'u8
  ## v1.53 (issue #984): the opaque f64::is_infinite intrinsic call inside a
  ## collapsed expression tree (the measured `if x.is_infinite() { 0.0 }
  ## else { x }`). Payload = one recursive expression (the f64 operand
  ## tree). Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwExprIsSignNegative* = 0x43'u8
  ## v1.54 (issue #984): the opaque f64::is_sign_negative intrinsic call
  ## inside a collapsed expression tree (the measured
  ## `if x.is_sign_negative() { 0.0 } else { x }`). Payload = one recursive
  ## expression (the f64 operand tree). Additive on wire version 3: every
  ## existing tag encoding stays byte-identical and older readers reject the
  ## unknown tag with rweUnsupportedKind.
  rwExprIsSignPositive* = 0x44'u8
  ## v1.55 (issue #984): the opaque f64::is_sign_positive intrinsic call
  ## inside a collapsed expression tree (the measured
  ## `if x.is_sign_positive() { 0.0 } else { x }`). Payload = one recursive
  ## expression (the f64 operand tree). Additive on wire version 3: every
  ## existing tag encoding stays byte-identical and older readers reject the
  ## unknown tag with rweUnsupportedKind.
  rwExprIsNormal* = 0x45'u8
  ## v1.56 (issue #984): the opaque f64::is_normal intrinsic call inside a
  ## collapsed expression tree (the measured `if x.is_normal() { 0.0 } else
  ## { x }`). Payload = one recursive expression (the f64 operand tree).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwExprIsSubnormal* = 0x46'u8
  ## v1.57 (issue #984): the opaque f64::is_subnormal intrinsic call inside
  ## a collapsed expression tree (the measured `if x.is_subnormal() { 0.0 }
  ## else { x }`). Payload = one recursive expression (the f64 operand tree).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwExprF64Neg* = 0x47'u8
  ## v1.58 (issue #984): the measured float negation UnaryOp Neg(Wrap) on
  ## one f64-typed place inside a collapsed expression tree (the measured
  ## `if x.is_finite() { -x } else { x }`). Payload = one recursive
  ## expression (the f64 operand tree). Additive on wire version 3: every
  ## existing tag encoding stays byte-identical and older readers reject the
  ## unknown tag with rweUnsupportedKind.
  rwExprF64Abs* = 0x48'u8
  ## v1.59 (issue #984): the opaque f64::abs intrinsic Call whose destination
  ## is the return place inside a collapsed branch block (the measured
  ## `if x.is_finite() { x.abs() } else { x }`). Payload = one recursive
  ## expression (the f64 operand tree). Additive on wire version 3: every
  ## existing tag encoding stays byte-identical and older readers reject the
  ## unknown tag with rweUnsupportedKind.
  rwExprF64NextUp* = 0x49'u8
  ## v1.60 (issue #984): the opaque f64::next_up intrinsic Call whose
  ## destination is the return place inside a collapsed branch block (the
  ## measured `if x.is_finite() { x.next_up() } else { x }`). Payload = one
  ## recursive expression (the f64 operand tree). Additive on wire version 3:
  ## every existing tag encoding stays byte-identical and older readers reject
  ## the unknown tag with rweUnsupportedKind.
  rwExprF64NextDown* = 0x4A'u8
  ## v1.61 (issue #984): the opaque f64::next_down intrinsic Call whose
  ## destination is the return place inside a collapsed branch block (the
  ## measured `if x.is_finite() { x.next_down() } else { x }`). Payload = one
  ## recursive expression (the f64 operand tree). Additive on wire version 3:
  ## every existing tag encoding stays byte-identical and older readers reject
  ## the unknown tag with rweUnsupportedKind.
  rwExprF64Signum* = 0x4B'u8
  ## v1.62 (issue #984): the opaque f64::signum intrinsic Call whose
  ## destination is the return place inside a collapsed branch block (the
  ## measured `if x.is_finite() { x.signum() } else { x }`). Payload = one
  ## recursive expression (the f64 operand tree). Additive on wire version 3:
  ## every existing tag encoding stays byte-identical and older readers reject
  ## the unknown tag with rweUnsupportedKind.
  rwExprF64NegCall* = 0x4C'u8
  ## v1.63 (issue #984): the opaque Neg trait-method intrinsic `x.neg()` Call
  ## whose destination is the return place inside a collapsed branch block
  ## (the measured `if x.is_finite() { x.neg() } else { x }`). Payload = one
  ## recursive expression (the f64 operand tree). Additive on wire version 3:
  ## every existing tag encoding stays byte-identical and older readers reject
  ## the unknown tag with rweUnsupportedKind.
  rwExprF64CopySign* = 0x4D'u8
  ## v1.64 (issue #984): the opaque f64::copysign intrinsic Call whose
  ## destination is the return place inside a collapsed branch block (the
  ## measured `if x.is_finite() { x.copysign(1.0) } else { x }`). Payload = two
  ## recursive expressions (the f64 magnitude tree then the f64 sign tree).
  ## Additive on wire version 3: every existing tag encoding stays
  ## byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwExprF64Max* = 0x4E'u8
  ## v1.65 (issue #984): the opaque f64::max intrinsic Call whose destination
  ## is the return place inside a collapsed branch block (the measured
  ## `if x.is_finite() { x.max(0.5) } else { x }`). Payload = two recursive
  ## expressions (the f64 left tree then the f64 right tree). Additive on wire
  ## version 3: every existing tag encoding stays byte-identical and older
  ## readers reject the unknown tag with rweUnsupportedKind.
  rwExprF64Min* = 0x4F'u8
  ## v1.66 (issue #984): the opaque f64::min intrinsic Call whose destination
  ## is the return place inside a collapsed branch block (the measured
  ## `if x.is_finite() { x.min(0.5) } else { x }`). Payload = two recursive
  ## expressions (the f64 left tree then the f64 right tree). Additive on wire
  ## version 3: every existing tag encoding stays byte-identical and older
  ## readers reject the unknown tag with rweUnsupportedKind.
  rwExprF64Clamp* = 0x50'u8
  ## v1.67 (issue #984): the opaque f64::clamp intrinsic Call whose
  ## destination is the return place inside a collapsed branch block (the
  ## measured `if x.is_finite() { x.clamp(0.0, 1.0) } else { x }`). Payload =
  ## three recursive expressions (the f64 value tree, then the f64 lo tree and
  ## the f64 hi tree). Additive on wire version 3: every existing tag encoding
  ## stays byte-identical and older readers reject the unknown tag with
  ## rweUnsupportedKind.
  rwExprLoop* = 0x60'u8
  ## v1.87 (issue #985): bounded counted loop inside a collapsed expression
  ## tree (the measured `while i < limit { ... }` shape, charon 0.1.281).
  ## Payload = guard expr, UInt64 var count, per var (name string + type),
  ## UInt64 init count + init exprs, UInt64 next count + next exprs,
  ## Int64 result index. Additive on wire version 3: every existing tag
  ## encoding stays byte-identical and older readers reject the unknown tag
  ## with rweUnsupportedKind.
  rwExprRecCall* = 0x61'u8
  ## v1.87 (issue #985): structural self-recursive call inside a collapsed
  ## expression tree (the measured `remaining_depth(n - 1)` shape). Payload =
  ## UInt64 arg count + arg exprs, Int64 measure parameter index. Additive on
  ## wire version 3.
  # operand tags
  rwCopy* = 0x31'u8
  rwMove* = 0x32'u8
  rwConstant* = 0x33'u8
  # type tag
  rwType* = 0x41'u8
  # enum payload codes (closed domains)
  rwcTypeInt* = 0'u64
  rwcTypeBool* = 1'u64
  rwcTypeRef* = 2'u64
  rwcTypeAdt* = 3'u64
  rwcTypeFloat* = 4'u64
  rwcTypeArray* = 5'u64
    ## v2.24 (issue #1784): fixed-size array value handle; the kind payload
    ## carries the standard width/signedness triple plus the str typeTag
    ## (the closed `[<elem>;<len>]` grammar), exactly like the rtyRef/rtyAdt
    ## kind payloads. Additive on wire version 3: older readers fail closed
    ## on the unknown kind code.
  rwcSignednessUnsigned* = 0'u64
  rwcSignednessSigned* = 1'u64
  rwcBinOpEq* = 1'u64
  rwcBinOpLt* = 2'u64
  rwcBinOpAnd* = 3'u64
  rwcBinOpOr* = 4'u64
  rwcBinOpLe* = 5'u64
    ## v1.17 (issue #984): measured f64 body `<=`; additive on wire version 3
    ## (older readers fail closed on the unknown form code).
  rwcBinOpGt* = 6'u64
    ## v1.17 (issue #984): measured f64 body `>`; additive.
  rwcBinOpGe* = 7'u64
    ## v1.17 (issue #984): measured f64 body `>=`; additive.
  rwcBinOpNe* = 8'u64
    ## v1.32 (issue #984): measured f64 body `!=`; additive on wire version 3
    ## (older readers fail closed on the unknown form code).
  rwcBinOpAdd* = 9'u64
    ## v1.87 (issue #985): checked-add result value inside a collapsed
    ## expression tree (the measured loop-body `i = i + 1` AddChecked
    ## Field-0 extraction); additive on wire version 3 (older readers fail
    ## closed on the unknown form code).
  rwcBinOpSub* = 10'u64
    ## v1.87 (issue #985): checked-sub result value inside a collapsed
    ## expression tree (the measured `n - 1` SubChecked Field-0 extraction);
    ## additive on wire version 3.
  rwcFailureNoneObserved* = 0'u64
  rwcFailurePanicOnOverflowObserved* = 1'u64
  # Constant literal domain codes (v2): the payload's 8-byte reading
  rwcConstSignedI64* = 0'u64
  rwcConstUnsignedU64* = 1'u64

func okOutcome(): RustWireOutcome {.inline.} =
  RustWireOutcome(ok: true, error: rweNone, kind: "")

func failOutcome(error: RustWireError; kind: string): RustWireOutcome {.inline.} =
  RustWireOutcome(ok: false, error: error, kind: kind)

# ---------------------------------------------------------------------------
# Alignment + write helpers (ast_wire.nim discipline)
# ---------------------------------------------------------------------------

func align8*(n: int): int {.inline.} =
  (n + 7) and not 7

func writeTagAligned(buf: var seq[byte]; tag: byte) =
  buf.setLen(align8(buf.len))
  let base = buf.len
  buf.setLen(base + 8)
  buf[base] = tag

func writeU64Aligned(buf: var seq[byte]; v: uint64) =
  buf.setLen(align8(buf.len))
  let base = buf.len
  buf.setLen(base + 8)
  buf[base + 0] = byte(v shr 0)
  buf[base + 1] = byte(v shr 8)
  buf[base + 2] = byte(v shr 16)
  buf[base + 3] = byte(v shr 24)
  buf[base + 4] = byte(v shr 32)
  buf[base + 5] = byte(v shr 40)
  buf[base + 6] = byte(v shr 48)
  buf[base + 7] = byte(v shr 56)

func writeI64Aligned(buf: var seq[byte]; v: int64) =
  writeU64Aligned(buf, cast[uint64](v))

func writeStrAligned(buf: var seq[byte]; s: string) =
  writeU64Aligned(buf, uint64(s.len))
  let dataStart = buf.len
  buf.setLen(dataStart + s.len)
  for i in 0 ..< s.len:
    buf[dataStart + i] = byte(s[i])
  let pad = align8(s.len) - s.len
  if pad > 0:
    buf.setLen(buf.len + pad)

# ---------------------------------------------------------------------------
# Fail-closed read helpers (deserializer side)
# ---------------------------------------------------------------------------

type WireReader* = object
  data*: seq[byte]
  pos*: int

func remaining(r: WireReader): int {.inline.} =
  r.data.len - r.pos

func tryReadU64(r: var WireReader; outVal: out uint64): bool =
  let base = align8(r.pos)
  if base + 8 > r.data.len:
    return false
  r.pos = base + 8
  outVal = uint64(r.data[base + 0]) or
           (uint64(r.data[base + 1]) shl 8) or
           (uint64(r.data[base + 2]) shl 16) or
           (uint64(r.data[base + 3]) shl 24) or
           (uint64(r.data[base + 4]) shl 32) or
           (uint64(r.data[base + 5]) shl 40) or
           (uint64(r.data[base + 6]) shl 48) or
           (uint64(r.data[base + 7]) shl 56)
  true

func tryReadI64(r: var WireReader; outVal: out int64): bool =
  var u: uint64
  if not r.tryReadU64(u):
    return false
  outVal = cast[int64](u)
  true

func tryReadStr(r: var WireReader; outVal: out string): bool =
  var lenU: uint64
  if not r.tryReadU64(lenU):
    return false
  let len = int(lenU)
  let dataStart = r.pos
  if len < 0 or dataStart + len > r.data.len:
    return false
  outVal = newString(len)
  for i in 0 ..< len:
    outVal[i] = char(r.data[dataStart + i])
  r.pos = align8(dataStart + len)
  true

# ---------------------------------------------------------------------------
# Serializer (fail-closed: any unsupported/malformed node aborts the wire)
# ---------------------------------------------------------------------------

func serializeTypeWire(buf: var seq[byte]; t: RustType): RustWireOutcome =
  if not isSupportedRustType(t):
    return failOutcome(rweUnsupportedType, $t.kind & "/" & $t.widthBits)
  writeTagAligned(buf, rwType)
  let kindCode = case t.kind
                 of rtyInt: rwcTypeInt
                 of rtyBool: rwcTypeBool
                 of rtyRef: rwcTypeRef
                 of rtyAdt: rwcTypeAdt
                 of rtyFloat: rwcTypeFloat
                 of rtyArray: rwcTypeArray
  writeU64Aligned(buf, kindCode)
  writeU64Aligned(buf, uint64(t.widthBits))
  let sgCode = case t.signedness
               of rsgUnsigned: rwcSignednessUnsigned
               of rsgSigned: rwcSignednessSigned
  writeU64Aligned(buf, sgCode)
  if t.kind in {rtyRef, rtyAdt, rtyArray}:
    writeStrAligned(buf, t.typeTag)
  okOutcome()

func serializeOperandWire(buf: var seq[byte]; op: RustOperand): RustWireOutcome =
  case op.kind
  of ropCopy:
    if op.place.len == 0:
      return failOutcome(rweMalformed, $op.kind)
    writeTagAligned(buf, rwCopy)
    writeStrAligned(buf, op.place)
    okOutcome()
  of ropMove:
    if op.place.len == 0:
      return failOutcome(rweMalformed, $op.kind)
    writeTagAligned(buf, rwMove)
    writeStrAligned(buf, op.place)
    okOutcome()
  of ropConstant:
    writeTagAligned(buf, rwConstant)
    if op.valueU64 != 0'u64:
      writeU64Aligned(buf, op.valueU64)
      writeU64Aligned(buf, rwcConstUnsignedU64)
    else:
      writeI64Aligned(buf, op.value)
      writeU64Aligned(buf, rwcConstSignedI64)
    serializeTypeWire(buf, op.ty)

func binOpFormCode(form: RustBinOpForm): uint64 =
  case form
  of rboEq: rwcBinOpEq
  of rboLt: rwcBinOpLt
  of rboLe: rwcBinOpLe
  of rboGt: rwcBinOpGt
  of rboGe: rwcBinOpGe
  of rboAnd: rwcBinOpAnd
  of rboOr: rwcBinOpOr
  of rboNe: rwcBinOpNe
  of rboAdd: rwcBinOpAdd
  of rboSub: rwcBinOpSub

func serializeExprWire(buf: var seq[byte]; e: RustExpr): RustWireOutcome =
  ## Recursive expression tree (payload of rwExpr). A nil node is malformed —
  ## the wire never encodes a silent zero.
  if e == nil:
    return failOutcome(rweMalformed, "expr-nil")
  case e.kind
  of rexOperand:
    writeTagAligned(buf, rwExprOperand)
    serializeOperandWire(buf, e.operand)
  of rexBinaryOp:
    writeTagAligned(buf, rwExprBinaryOp)
    writeU64Aligned(buf, binOpFormCode(e.form))
    let a = serializeExprWire(buf, e.lhs)
    if not a.ok: return a
    serializeExprWire(buf, e.rhs)
  of rexIte:
    writeTagAligned(buf, rwExprIte)
    let c = serializeExprWire(buf, e.cond)
    if not c.ok: return c
    let t = serializeExprWire(buf, e.thenExpr)
    if not t.ok: return t
    serializeExprWire(buf, e.elseExpr)
  of rexNot:
    writeTagAligned(buf, rwExprNot)
    serializeExprWire(buf, e.notArg)
  of rexIsFinite:
    writeTagAligned(buf, rwExprIsFinite)
    serializeExprWire(buf, e.isFiniteArg)
  of rexIsNan:
    writeTagAligned(buf, rwExprIsNan)
    serializeExprWire(buf, e.isNanArg)
  of rexIsInfinite:
    writeTagAligned(buf, rwExprIsInfinite)
    serializeExprWire(buf, e.isInfiniteArg)
  of rexIsSignNegative:
    writeTagAligned(buf, rwExprIsSignNegative)
    serializeExprWire(buf, e.isSignNegativeArg)
  of rexIsSignPositive:
    writeTagAligned(buf, rwExprIsSignPositive)
    serializeExprWire(buf, e.isSignPositiveArg)
  of rexIsNormal:
    writeTagAligned(buf, rwExprIsNormal)
    serializeExprWire(buf, e.isNormalArg)
  of rexIsSubnormal:
    writeTagAligned(buf, rwExprIsSubnormal)
    serializeExprWire(buf, e.isSubnormalArg)
  of rexF64Neg:
    writeTagAligned(buf, rwExprF64Neg)
    serializeExprWire(buf, e.negArg)
  of rexF64Abs:
    writeTagAligned(buf, rwExprF64Abs)
    serializeExprWire(buf, e.absArg)
  of rexF64NextUp:
    writeTagAligned(buf, rwExprF64NextUp)
    serializeExprWire(buf, e.nextUpArg)
  of rexF64NextDown:
    writeTagAligned(buf, rwExprF64NextDown)
    serializeExprWire(buf, e.nextDownArg)
  of rexF64Signum:
    writeTagAligned(buf, rwExprF64Signum)
    serializeExprWire(buf, e.signumArg)
  of rexF64NegCall:
    writeTagAligned(buf, rwExprF64NegCall)
    serializeExprWire(buf, e.negCallArg)
  of rexF64CopySign:
    writeTagAligned(buf, rwExprF64CopySign)
    let mag = serializeExprWire(buf, e.copySignMagArg)
    if not mag.ok: return mag
    serializeExprWire(buf, e.copySignSignArg)
  of rexF64Max:
    writeTagAligned(buf, rwExprF64Max)
    let ml = serializeExprWire(buf, e.maxLhsArg)
    if not ml.ok: return ml
    serializeExprWire(buf, e.maxRhsArg)
  of rexF64Min:
    writeTagAligned(buf, rwExprF64Min)
    let nl = serializeExprWire(buf, e.minLhsArg)
    if not nl.ok: return nl
    serializeExprWire(buf, e.minRhsArg)
  of rexF64Clamp:
    writeTagAligned(buf, rwExprF64Clamp)
    let cx = serializeExprWire(buf, e.clampXArg)
    if not cx.ok: return cx
    let clo = serializeExprWire(buf, e.clampLoArg)
    if not clo.ok: return clo
    serializeExprWire(buf, e.clampHiArg)
  of rexLoop:
    writeTagAligned(buf, rwExprLoop)
    let lg = serializeExprWire(buf, e.loopGuard)
    if not lg.ok: return lg
    writeU64Aligned(buf, uint64(e.loopVars.len))
    for i in 0 ..< e.loopVars.len:
      writeStrAligned(buf, e.loopVars[i])
      let lt = serializeTypeWire(buf, e.loopVarTys[i])
      if not lt.ok: return lt
    writeU64Aligned(buf, uint64(e.loopInits.len))
    for x in e.loopInits:
      let li = serializeExprWire(buf, x)
      if not li.ok: return li
    writeU64Aligned(buf, uint64(e.loopNext.len))
    for x in e.loopNext:
      let ln = serializeExprWire(buf, x)
      if not ln.ok: return ln
    writeI64Aligned(buf, int64(e.loopResultIdx))
    okOutcome()
  of rexRecCall:
    writeTagAligned(buf, rwExprRecCall)
    writeU64Aligned(buf, uint64(e.recArgExprs.len))
    for x in e.recArgExprs:
      let ra = serializeExprWire(buf, x)
      if not ra.ok: return ra
    writeI64Aligned(buf, int64(e.recMeasureParam))
    okOutcome()

func serializeRvalueWire(buf: var seq[byte]; rv: RustRvalue): RustWireOutcome =
  case rv.kind
  of rrvUse:
    writeTagAligned(buf, rwUse)
    serializeOperandWire(buf, rv.operand)
  of rrvBinaryOp:
    writeTagAligned(buf, rwBinaryOp)
    writeU64Aligned(buf, binOpFormCode(rv.form))
    let a = serializeOperandWire(buf, rv.lhs)
    if not a.ok: return a
    serializeOperandWire(buf, rv.rhs)
  of rrvAddChecked:
    writeTagAligned(buf, rwAddChecked)
    let a = serializeOperandWire(buf, rv.addLhs)
    if not a.ok: return a
    serializeOperandWire(buf, rv.addRhs)
  of rrvExpr:
    writeTagAligned(buf, rwExpr)
    serializeExprWire(buf, rv.expr)
  of rrvIsFinite:
    writeTagAligned(buf, rwIsFinite)
    serializeOperandWire(buf, rv.finiteOperand)
  of rrvIsNan:
    writeTagAligned(buf, rwIsNan)
    serializeOperandWire(buf, rv.nanOperand)
  of rrvIsInfinite:
    writeTagAligned(buf, rwIsInfinite)
    serializeOperandWire(buf, rv.infiniteOperand)
  of rrvIsSignNegative:
    writeTagAligned(buf, rwIsSignNegative)
    serializeOperandWire(buf, rv.signNegativeOperand)
  of rrvIsSignPositive:
    writeTagAligned(buf, rwIsSignPositive)
    serializeOperandWire(buf, rv.signPositiveOperand)
  of rrvIsNormal:
    writeTagAligned(buf, rwIsNormal)
    serializeOperandWire(buf, rv.normalOperand)
  of rrvIsSubnormal:
    writeTagAligned(buf, rwIsSubnormal)
    serializeOperandWire(buf, rv.subnormalOperand)
  of rrvF64Abs:
    writeTagAligned(buf, rwF64Abs)
    serializeOperandWire(buf, rv.absOperand)
  of rrvF64ToBits:
    writeTagAligned(buf, rwF64ToBits)
    serializeOperandWire(buf, rv.toBitsOperand)
  of rrvF64FromBits:
    writeTagAligned(buf, rwF64FromBits)
    serializeOperandWire(buf, rv.fromBitsOperand)
  of rrvF64CopySign:
    writeTagAligned(buf, rwF64CopySign)
    let a = serializeOperandWire(buf, rv.copySignMagnitudeOperand)
    if not a.ok: return a
    serializeOperandWire(buf, rv.copySignSignOperand)
  of rrvF64Signum:
    writeTagAligned(buf, rwF64Signum)
    serializeOperandWire(buf, rv.signumOperand)
  of rrvF64Neg:
    writeTagAligned(buf, rwF64Neg)
    serializeOperandWire(buf, rv.negOperand)
  of rrvF64Max:
    writeTagAligned(buf, rwF64Max)
    let a = serializeOperandWire(buf, rv.maxLhsOperand)
    if not a.ok: return a
    serializeOperandWire(buf, rv.maxRhsOperand)
  of rrvF64Min:
    writeTagAligned(buf, rwF64Min)
    let a = serializeOperandWire(buf, rv.minLhsOperand)
    if not a.ok: return a
    serializeOperandWire(buf, rv.minRhsOperand)
  of rrvF64NextUp:
    writeTagAligned(buf, rwF64NextUp)
    serializeOperandWire(buf, rv.nextUpOperand)
  of rrvF64NextDown:
    writeTagAligned(buf, rwF64NextDown)
    serializeOperandWire(buf, rv.nextDownOperand)
  of rrvF64Clamp:
    writeTagAligned(buf, rwF64Clamp)
    let a = serializeOperandWire(buf, rv.clampLhsOperand)
    if not a.ok: return a
    let b = serializeOperandWire(buf, rv.clampLoOperand)
    if not b.ok: return b
    serializeOperandWire(buf, rv.clampHiOperand)
  of rrvBoolNot:
    writeTagAligned(buf, rwBoolNot)
    serializeOperandWire(buf, rv.notOperand)
  of rrvHeapLen:
    writeTagAligned(buf, rwHeapLen)
    serializeOperandWire(buf, rv.heapLenOperand)
  of rrvHeapIsEmpty:
    writeTagAligned(buf, rwHeapIsEmpty)
    serializeOperandWire(buf, rv.heapIsEmptyOperand)
  of rrvCall:
    writeTagAligned(buf, rwCall)
    writeStrAligned(buf, rv.callCallee)
    writeU64Aligned(buf, uint64(rv.callArgs.len))
    for a in rv.callArgs:
      let ao = serializeOperandWire(buf, a)
      if not ao.ok: return ao
    serializeTypeWire(buf, rv.callRetType)
  of rrvFieldRead:
    writeTagAligned(buf, rwFieldReadStructured)
    let a = serializeOperandWire(buf, rv.fieldReadOperand)
    if not a.ok: return a
    let ot = serializeTypeWire(buf, rv.fieldReadIdentity.ownerType)
    if not ot.ok: return ot
    let rt = serializeTypeWire(buf, rv.fieldReadIdentity.receiverType)
    if not rt.ok: return rt
    writeU64Aligned(buf, uint64(rv.fieldReadIdentity.ownerAdtId))
    writeStrAligned(buf, rv.fieldReadIdentity.fieldName)
    writeU64Aligned(buf, uint64(rv.fieldReadIdentity.fieldPath.len))
    for step in rv.fieldReadIdentity.fieldPath:
      writeU64Aligned(buf, uint64(step))
    let ft = serializeTypeWire(buf, rv.fieldReadIdentity.fieldType)
    if not ft.ok: return ft
    serializeTypeWire(buf, rv.fieldReadRetType)

func serializeStmtWire(buf: var seq[byte]; s: RustStmt): RustWireOutcome =
  case s.kind
  of rskStorageLive:
    if s.place.len == 0:
      return failOutcome(rweMalformed, $s.kind)
    writeTagAligned(buf, rwStorageLive)
    writeStrAligned(buf, s.place)
    okOutcome()
  of rskStorageDead:
    if s.place.len == 0:
      return failOutcome(rweMalformed, $s.kind)
    writeTagAligned(buf, rwStorageDead)
    writeStrAligned(buf, s.place)
    okOutcome()
  of rskAssign:
    if s.dest.len == 0:
      return failOutcome(rweMalformed, $s.kind)
    writeTagAligned(buf, rwAssign)
    writeStrAligned(buf, s.dest)
    serializeRvalueWire(buf, s.rvalue)
  of rskReturn:
    writeTagAligned(buf, rwReturn)
    okOutcome()
  of rskPanic:
    writeTagAligned(buf, rwPanic)
    okOutcome()

func serializeCanonicalWire*(c: RustCanonical): RustWireResult =
  ## Entry point: serialize the shared canonical to the wire form. The
  ## canonical must pass validateRustCanonical first — an invalid canonical
  ## aborts here (fail-closed), never reaches a leg.
  result = RustWireResult(ok: false, bytes: @[], error: rweNone, kindName: "")
  let v = validateRustCanonical(c)
  if v != rceNone:
    result.error = case v
                   of rceUnsupportedGrammar: rweUnsupportedType
                   of rceMalformed: rweMalformed
                   of rceNone: rweNone
    result.kindName = rustCanonicalErrorReason(v)
    return
  var buf: seq[byte] = @[]
  writeTagAligned(buf, rwMagic)
  writeU64Aligned(buf, rwVersion)
  writeStrAligned(buf, c.modulePath)
  writeStrAligned(buf, c.sourceIdentity)
  writeStrAligned(buf, c.funcName)
  writeStrAligned(buf, c.returnPlace)
  let fmCode = case c.failureMode
               of rfmNoneObserved: rwcFailureNoneObserved
               of rfmPanicOnOverflowObserved: rwcFailurePanicOnOverflowObserved
  writeU64Aligned(buf, fmCode)
  writeU64Aligned(buf, uint64(c.params.len))
  for p in c.params:
    writeStrAligned(buf, p.name)
    let pt = serializeTypeWire(buf, p.ty)
    if not pt.ok:
      result.error = pt.error
      result.kindName = pt.kind
      return
  let rt = serializeTypeWire(buf, c.retType)
  if not rt.ok:
    result.error = rt.error
    result.kindName = rt.kind
    return
  writeTagAligned(buf, rwBody)
  writeU64Aligned(buf, uint64(c.body.len))
  for s in c.body:
    let so = serializeStmtWire(buf, s)
    if not so.ok:
      result.error = so.error
      result.kindName = so.kind
      return
  result.ok = true
  result.bytes = buf

# ---------------------------------------------------------------------------
# Deserializer (fail-closed; mutual independence with the Lean decoder)
# ---------------------------------------------------------------------------

func deserializeTypeWire*(r: var WireReader; outTy: out RustType;
                          err: out RustWireError; outKind: var string): bool =
  err = rweMalformed
  outKind = ""
  var tag: uint64
  if not r.tryReadU64(tag) or tag != uint64(rwType):
    outKind = "type-tag"
    return false
  var kindCode, width, sgCode: uint64
  if not r.tryReadU64(kindCode) or not r.tryReadU64(width) or
      not r.tryReadU64(sgCode):
    outKind = "type-fields"
    return false
  var k: RustTypeKind
  case kindCode
  of rwcTypeInt: k = rtyInt
  of rwcTypeBool: k = rtyBool
  of rwcTypeRef: k = rtyRef
  of rwcTypeAdt: k = rtyAdt
  of rwcTypeFloat: k = rtyFloat
  of rwcTypeArray: k = rtyArray
  else:
    err = rweUnsupportedKind
    outKind = "type-kind/" & $kindCode
    return false
  var sg: RustSignedness
  case sgCode
  of rwcSignednessUnsigned: sg = rsgUnsigned
  of rwcSignednessSigned: sg = rsgSigned
  else:
    err = rweUnsupportedKind
    outKind = "signedness/" & $sgCode
    return false
  if width == 0 or width > uint64(int.high):
    outKind = "width/" & $width
    return false
  var typeTag = ""
  if k in {rtyRef, rtyAdt, rtyArray}:
    if not r.tryReadStr(typeTag):
      outKind = "type-tag"
      return false
  outTy = RustType(kind: k, widthBits: int(width), signedness: sg,
                   typeTag: typeTag)
  if not isSupportedRustType(outTy):
    err = rweUnsupportedType
    outKind = $k & "/" & $outTy.widthBits
    return false
  true

func deserializeOperandWire*(r: var WireReader; outOp: out RustOperand;
                             err: out RustWireError; outKind: var string): bool =
  err = rweMalformed
  outKind = ""
  outOp = RustOperand(kind: ropCopy)  ## ProveInit: defined default before dispatch
  var tag: uint64
  if not r.tryReadU64(tag):
    outKind = "operand-bounds"
    return false
  case tag
  of uint64(rwCopy):
    var place: string
    if not r.tryReadStr(place) or place.len == 0:
      outKind = "copy-place"
      return false
    outOp = RustOperand(kind: ropCopy, place: place)
    true
  of uint64(rwMove):
    var place: string
    if not r.tryReadStr(place) or place.len == 0:
      outKind = "move-place"
      return false
    outOp = RustOperand(kind: ropMove, place: place)
    true
  of uint64(rwConstant):
    var raw: uint64
    if not r.tryReadU64(raw):
      outKind = "constant-value"
      return false
    var domainCode: uint64
    if not r.tryReadU64(domainCode):
      outKind = "constant-domain-bounds"
      return false
    var ty: RustType
    if not deserializeTypeWire(r, ty, err, outKind):
      return false
    case domainCode
    of rwcConstSignedI64:
      outOp = RustOperand(kind: ropConstant, value: cast[int64](raw), ty: ty)
      true
    of rwcConstUnsignedU64:
      if raw < u64DomainLow:
        err = rweUnsupportedKind
        outKind = "constant-u64-domain/" & $raw
        return false
      outOp = RustOperand(kind: ropConstant, valueU64: raw, ty: ty)
      true
    else:
      err = rweUnsupportedKind
      outKind = "constant-domain/" & $domainCode
      false
  else:
    err = rweUnsupportedKind
    outKind = "operand-tag/" & $tag
    false

func decodeBinOpForm(code: uint64; form: out RustBinOpForm): bool =
  form = rboEq  ## ProveInit: defined default before dispatch
  case code
  of rwcBinOpEq: form = rboEq; true
  of rwcBinOpLt: form = rboLt; true
  of rwcBinOpLe: form = rboLe; true
  of rwcBinOpGt: form = rboGt; true
  of rwcBinOpGe: form = rboGe; true
  of rwcBinOpAnd: form = rboAnd; true
  of rwcBinOpOr: form = rboOr; true
  of rwcBinOpNe: form = rboNe; true
  of rwcBinOpAdd: form = rboAdd; true
  of rwcBinOpSub: form = rboSub; true
  else: false

func deserializeExprWire(r: var WireReader; outE: out RustExpr;
                         err: out RustWireError; outKind: var string): bool

func deserializeTwoExprWire(r: var WireReader; a, b: var RustExpr;
                            err: out RustWireError; outKind: var string): bool =
  ## v1.65 (issue #984): the shared two-expression reader for the additive
  ## binary tree tags (copysign, max). Keeps deserializeExprWire within the
  ## 150 effective-SLOC limit.
  if not deserializeExprWire(r, a, err, outKind):
    return false
  deserializeExprWire(r, b, err, outKind)

func deserializeClampExprWire(r: var WireReader; outE: out RustExpr;
                              err: out RustWireError;
                              outKind: var string): bool =
  ## v1.67 (issue #984): the three-expression clamp branch of
  ## deserializeExprWire (value tree, lo tree, hi tree). Keeps
  ## deserializeExprWire within the 150 effective-SLOC limit.
  var xArg, loArg, hiArg: RustExpr
  if not deserializeExprWire(r, xArg, err, outKind):
    return false
  if not deserializeTwoExprWire(r, loArg, hiArg, err, outKind):
    return false
  outE = RustExpr(kind: rexF64Clamp, clampXArg: xArg, clampLoArg: loArg,
                  clampHiArg: hiArg)
  true

func deserializeMinMaxExprWire(r: var WireReader; tag: uint64;
                               outE: out RustExpr; err: out RustWireError;
                               outKind: var string): bool =
  ## v1.66 (issue #984): the shared max / min branch of deserializeExprWire
  ## (two recursive expressions: lhs then rhs). Keeps deserializeExprWire
  ## within the 150 effective-SLOC limit.
  var lhsArg, rhsArg: RustExpr
  if not deserializeTwoExprWire(r, lhsArg, rhsArg, err, outKind):
    return false
  if tag == uint64(rwExprF64Max):
    outE = RustExpr(kind: rexF64Max, maxLhsArg: lhsArg, maxRhsArg: rhsArg)
  else:
    outE = RustExpr(kind: rexF64Min, minLhsArg: lhsArg, minRhsArg: rhsArg)
  true

func deserializeLoopExprWire(r: var WireReader; outE: out RustExpr;
                              err: out RustWireError;
                              outKind: var string): bool =
  ## v1.87 (issue #985): the rexLoop branch of deserializeExprWire. Keeps
  ## deserializeExprWire within the 150 effective-SLOC limit.
  err = rweMalformed
  var guard: RustExpr
  if not deserializeExprWire(r, guard, err, outKind):
    return false
  var vc: uint64
  if not r.tryReadU64(vc) or vc == 0'u64 or vc > 64'u64:
    outKind = "expr-loop-varcount"
    return false
  var vars: seq[string] = @[]
  var tys: seq[RustType] = @[]
  for i in 0 ..< int(vc):
    var nm: string
    if not r.tryReadStr(nm) or nm.len == 0:
      outKind = "expr-loop-varname"
      return false
    var ty: RustType
    if not deserializeTypeWire(r, ty, err, outKind):
      return false
    vars.add(nm)
    tys.add(ty)
  var inits: seq[RustExpr] = @[]
  var c1: uint64
  if not r.tryReadU64(c1) or c1 != vc:
    outKind = "expr-loop-inits"
    return false
  for i in 0 ..< int(c1):
    var x: RustExpr
    if not deserializeExprWire(r, x, err, outKind):
      return false
    inits.add(x)
  var nexts: seq[RustExpr] = @[]
  var c2: uint64
  if not r.tryReadU64(c2) or c2 != vc:
    outKind = "expr-loop-nexts"
    return false
  for i in 0 ..< int(c2):
    var x: RustExpr
    if not deserializeExprWire(r, x, err, outKind):
      return false
    nexts.add(x)
  var ridx: int64 = 0
  if not r.tryReadI64(ridx) or ridx < 0 or ridx >= int64(vc):
    outKind = "expr-loop-resultidx"
    return false
  outE = RustExpr(kind: rexLoop, loopGuard: guard, loopVars: vars,
                  loopVarTys: tys, loopInits: inits, loopNext: nexts,
                  loopResultIdx: int(ridx))
  true

func deserializeRecCallExprWire(r: var WireReader; outE: out RustExpr;
                                err: out RustWireError;
                                outKind: var string): bool =
  ## v1.87 (issue #985): the rexRecCall branch of deserializeExprWire.
  err = rweMalformed
  var c: uint64
  if not r.tryReadU64(c) or c == 0'u64 or c > 64'u64:
    outKind = "expr-reccall-argcount"
    return false
  var args: seq[RustExpr] = @[]
  for i in 0 ..< int(c):
    var x: RustExpr
    if not deserializeExprWire(r, x, err, outKind):
      return false
    args.add(x)
  var mp: int64
  if not r.tryReadI64(mp) or mp < 0 or mp >= int64(c):
    outKind = "expr-reccall-measure"
    return false
  outE = RustExpr(kind: rexRecCall, recArgExprs: args,
                  recMeasureParam: int(mp))
  true

func deserializeUnaryExprWire(r: var WireReader; outE: out RustExpr;
                                err: out RustWireError; outKind: var string;
                                kind: RustExprKind): bool =
  ## v1.91 (issue #985): the shared one-expression reader for the additive
  ## unary expression tags (not + the predicate and f64-unary forms). Keeps
  ## deserializeExprWire within the 150 effective-SLOC limit.
  var arg: RustExpr
  if not deserializeExprWire(r, arg, err, outKind):
    return false
  case kind
  of rexNot: outE = RustExpr(kind: rexNot, notArg: arg)
  of rexIsFinite: outE = RustExpr(kind: rexIsFinite, isFiniteArg: arg)
  of rexIsNan: outE = RustExpr(kind: rexIsNan, isNanArg: arg)
  of rexIsInfinite:
    outE = RustExpr(kind: rexIsInfinite, isInfiniteArg: arg)
  of rexIsSignNegative:
    outE = RustExpr(kind: rexIsSignNegative, isSignNegativeArg: arg)
  of rexIsSignPositive:
    outE = RustExpr(kind: rexIsSignPositive, isSignPositiveArg: arg)
  of rexIsNormal: outE = RustExpr(kind: rexIsNormal, isNormalArg: arg)
  of rexIsSubnormal:
    outE = RustExpr(kind: rexIsSubnormal, isSubnormalArg: arg)
  of rexF64Neg: outE = RustExpr(kind: rexF64Neg, negArg: arg)
  of rexF64Abs: outE = RustExpr(kind: rexF64Abs, absArg: arg)
  of rexF64NextUp: outE = RustExpr(kind: rexF64NextUp, nextUpArg: arg)
  of rexF64NextDown: outE = RustExpr(kind: rexF64NextDown, nextDownArg: arg)
  of rexF64Signum: outE = RustExpr(kind: rexF64Signum, signumArg: arg)
  of rexF64NegCall: outE = RustExpr(kind: rexF64NegCall, negCallArg: arg)
  else: return false
  true

func deserializeExprWire(r: var WireReader; outE: out RustExpr;
                         err: out RustWireError; outKind: var string): bool =
  err = rweMalformed
  outKind = ""
  outE = nil
  var tag: uint64
  if not r.tryReadU64(tag):
    outKind = "expr-bounds"
    return false
  case tag
  of uint64(rwExprOperand):
    var op: RustOperand
    if not deserializeOperandWire(r, op, err, outKind):
      return false
    outE = RustExpr(kind: rexOperand, operand: op)
    true
  of uint64(rwExprBinaryOp):
    var formCode: uint64
    if not r.tryReadU64(formCode):
      outKind = "expr-binaryop-form-bounds"
      return false
    var form: RustBinOpForm
    if not decodeBinOpForm(formCode, form):
      err = rweUnsupportedKind
      outKind = "expr-binaryop-form/" & $formCode
      return false
    var lhs: RustExpr
    if not deserializeExprWire(r, lhs, err, outKind):
      return false
    var rhs: RustExpr
    if not deserializeExprWire(r, rhs, err, outKind):
      return false
    outE = RustExpr(kind: rexBinaryOp, form: form, lhs: lhs, rhs: rhs)
    true
  of uint64(rwExprIte):
    var cond: RustExpr
    if not deserializeExprWire(r, cond, err, outKind):
      return false
    var thenExpr: RustExpr
    if not deserializeExprWire(r, thenExpr, err, outKind):
      return false
    var elseExpr: RustExpr
    if not deserializeExprWire(r, elseExpr, err, outKind):
      return false
    outE = RustExpr(kind: rexIte, cond: cond, thenExpr: thenExpr,
                    elseExpr: elseExpr)
    true
  of uint64(rwExprNot):
    return deserializeUnaryExprWire(r, outE, err, outKind, rexNot)
  of uint64(rwExprIsFinite):
    return deserializeUnaryExprWire(r, outE, err, outKind, rexIsFinite)
  of uint64(rwExprIsNan):
    return deserializeUnaryExprWire(r, outE, err, outKind, rexIsNan)
  of uint64(rwExprIsInfinite):
    return deserializeUnaryExprWire(r, outE, err, outKind, rexIsInfinite)
  of uint64(rwExprIsSignNegative):
    return deserializeUnaryExprWire(r, outE, err, outKind, rexIsSignNegative)
  of uint64(rwExprIsSignPositive):
    return deserializeUnaryExprWire(r, outE, err, outKind, rexIsSignPositive)
  of uint64(rwExprIsNormal):
    return deserializeUnaryExprWire(r, outE, err, outKind, rexIsNormal)
  of uint64(rwExprIsSubnormal):
    return deserializeUnaryExprWire(r, outE, err, outKind, rexIsSubnormal)
  of uint64(rwExprF64Neg):
    return deserializeUnaryExprWire(r, outE, err, outKind, rexF64Neg)
  of uint64(rwExprF64Abs):
    return deserializeUnaryExprWire(r, outE, err, outKind, rexF64Abs)
  of uint64(rwExprF64NextUp):
    return deserializeUnaryExprWire(r, outE, err, outKind, rexF64NextUp)
  of uint64(rwExprF64NextDown):
    return deserializeUnaryExprWire(r, outE, err, outKind, rexF64NextDown)
  of uint64(rwExprF64Signum):
    return deserializeUnaryExprWire(r, outE, err, outKind, rexF64Signum)
  of uint64(rwExprF64NegCall):
    return deserializeUnaryExprWire(r, outE, err, outKind, rexF64NegCall)
  of uint64(rwExprF64CopySign):
    var magArg, signArg: RustExpr
    if not deserializeTwoExprWire(r, magArg, signArg, err, outKind):
      return false
    outE = RustExpr(kind: rexF64CopySign, copySignMagArg: magArg,
                    copySignSignArg: signArg)
    true
  of uint64(rwExprF64Max), uint64(rwExprF64Min):
    return deserializeMinMaxExprWire(r, tag, outE, err, outKind)
  of uint64(rwExprF64Clamp):
    return deserializeClampExprWire(r, outE, err, outKind)
  of uint64(rwExprLoop):
    return deserializeLoopExprWire(r, outE, err, outKind)
  of uint64(rwExprRecCall):
    return deserializeRecCallExprWire(r, outE, err, outKind)
  else:
    err = rweUnsupportedKind
    outKind = "expr-tag/" & $tag
    false

func deserializeOneOperandRvalue(r: var WireReader; kind: RustRvalueKind;
                                 outRv: out RustRvalue; err: out RustWireError;
                                 outKind: var string): bool =
  ## v1.30 (issue #984): the shared one-operand rvalue decoder for the
  ## single-f64-operand kinds (abs, to_bits, from_bits, signum, neg, next_up,
  ## next_down) and the v1.34 bool negation (bool_not). Keeps
  ## deserializeRvalueWire within the 150 effective-SLOC limit.
  var op: RustOperand
  if not deserializeOperandWire(r, op, err, outKind):
    return false
  case kind
  of rrvF64Abs: outRv = RustRvalue(kind: rrvF64Abs, absOperand: op)
  of rrvF64ToBits: outRv = RustRvalue(kind: rrvF64ToBits, toBitsOperand: op)
  of rrvF64FromBits:
    outRv = RustRvalue(kind: rrvF64FromBits, fromBitsOperand: op)
  of rrvF64Signum: outRv = RustRvalue(kind: rrvF64Signum, signumOperand: op)
  of rrvF64Neg: outRv = RustRvalue(kind: rrvF64Neg, negOperand: op)
  of rrvF64NextUp:
    outRv = RustRvalue(kind: rrvF64NextUp, nextUpOperand: op)
  of rrvF64NextDown:
    outRv = RustRvalue(kind: rrvF64NextDown, nextDownOperand: op)
  of rrvBoolNot:
    outRv = RustRvalue(kind: rrvBoolNot, notOperand: op)
  of rrvHeapLen:
    outRv = RustRvalue(kind: rrvHeapLen, heapLenOperand: op)
  of rrvHeapIsEmpty:
    outRv = RustRvalue(kind: rrvHeapIsEmpty, heapIsEmptyOperand: op)
  else: return false
  true

func deserializeTwoOperandRvalue(r: var WireReader; kind: RustRvalueKind;
                                 outRv: out RustRvalue;
                                 err: out RustWireError;
                                 outKind: var string): bool =
  ## v1.23/v1.27 (issue #984): the shared two-operand rvalue decoder for
  ## rrvF64CopySign (magnitude, sign), rrvF64Max (lhs, rhs) and rrvF64Min
  ## (lhs, rhs). Keeps deserializeRvalueWire within the 150 effective-SLOC
  ## limit.
  var lhsOp: RustOperand
  if not deserializeOperandWire(r, lhsOp, err, outKind):
    return false
  var rhsOp: RustOperand
  if not deserializeOperandWire(r, rhsOp, err, outKind):
    return false
  case kind
  of rrvF64CopySign:
    outRv = RustRvalue(kind: rrvF64CopySign,
      copySignMagnitudeOperand: lhsOp, copySignSignOperand: rhsOp)
  of rrvF64Max:
    outRv = RustRvalue(kind: rrvF64Max,
      maxLhsOperand: lhsOp, maxRhsOperand: rhsOp)
  of rrvF64Min:
    outRv = RustRvalue(kind: rrvF64Min,
      minLhsOperand: lhsOp, minRhsOperand: rhsOp)
  else:
    return false
  true

func deserializeCallWire(r: var WireReader; outRv: out RustRvalue;
                          err: out RustWireError; outKind: var string): bool =
  ## v1.95 (issue #983): the rrvCall payload (callee key, arity, operands,
  ## return sort). The callee key is bounded (`rustCallKeyMaxLen`) and the
  ## arity is capped (`rustCallMaxArity`); the grammar itself is re-checked
  ## by canonical validation.
  var callee: string
  if not r.tryReadStr(callee) or callee.len == 0 or
      callee.len > rustCallKeyMaxLen:
    outKind = "call-callee"
    return false
  var arity: uint64
  if not r.tryReadU64(arity) or arity > uint64(rustCallMaxArity):
    outKind = "call-arity"
    return false
  var callArgs: seq[RustOperand] = @[]
  for i in 0 ..< int(arity):
    var a: RustOperand
    if not deserializeOperandWire(r, a, err, outKind):
      return false
    callArgs.add(a)
  var retTy: RustType
  if not deserializeTypeWire(r, retTy, err, outKind):
    return false
  outRv = RustRvalue(kind: rrvCall, callCallee: callee, callArgs: callArgs,
    callRetType: retTy)
  true

func deserializeFieldReadWire(r: var WireReader; outRv: out RustRvalue;
                              err: out RustWireError;
                              outKind: var string): bool =
  ## v2.21 (issue #1731): the rrvFieldRead structured payload (receiver
  ## operand, ownerType rtyAdt, receiverType shared rtyRef, ownerAdtId,
  ## fieldName, single-step field path, fieldType, retType). Lengths, caps and
  ## the path depth are bounded here; canonical validation re-checks the full
  ## typed grammar and cross-component equality. The string/type readers run
  ## AFTER the operand so the read position stays the wire position (the
  ## operand reader advances on aligned offsets).
  var op: RustOperand
  if not deserializeOperandWire(r, op, err, outKind):
    return false
  var ownerTy: RustType
  if not deserializeTypeWire(r, ownerTy, err, outKind):
    return false
  var receiverTy: RustType
  if not deserializeTypeWire(r, receiverTy, err, outKind):
    return false
  var adtId: uint64
  if not r.tryReadU64(adtId) or adtId > uint64(rustFieldSelectorMaxOwnerDeclId):
    outKind = "fieldread-owner-adt-id"
    return false
  var name: string
  if not r.tryReadStr(name) or name.len == 0 or
      name.len > rustFieldSelectorMaxFieldLen:
    outKind = "fieldread-name"
    return false
  var pathLen: uint64
  if not r.tryReadU64(pathLen) or
      pathLen != uint64(rustFieldSelectorMaxFieldPathDepth):
    outKind = "fieldread-path-depth"
    return false
  var path: seq[int] = @[]
  for i in 0 ..< int(pathLen):
    var step: uint64
    if not r.tryReadU64(step) or step > uint64(rustFieldSelectorMaxFieldIndex):
      outKind = "fieldread-path-index"
      return false
    path.add(int(step))
  var fieldTy: RustType
  if not deserializeTypeWire(r, fieldTy, err, outKind):
    return false
  var retTy: RustType
  if not deserializeTypeWire(r, retTy, err, outKind):
    return false
  outRv = RustRvalue(kind: rrvFieldRead, fieldReadOperand: op,
    fieldReadIdentity: RustFieldReadIdentity(ownerType: ownerTy,
      receiverType: receiverTy, ownerAdtId: int(adtId), fieldName: name,
      fieldPath: path, fieldType: fieldTy),
    fieldReadRetType: retTy)
  true

func deserializeRvalueWire*(r: var WireReader; outRv: out RustRvalue;
                            err: out RustWireError; outKind: var string): bool =
  err = rweMalformed
  outKind = ""
  outRv = RustRvalue(kind: rrvUse)  ## ProveInit: defined default before dispatch
  var tag: uint64
  if not r.tryReadU64(tag):
    outKind = "rvalue-bounds"
    return false
  case tag
  of uint64(rwUse):
    var op: RustOperand
    if not deserializeOperandWire(r, op, err, outKind):
      return false
    outRv = RustRvalue(kind: rrvUse, operand: op)
    true
  of uint64(rwBinaryOp):
    var formCode: uint64
    if not r.tryReadU64(formCode):
      outKind = "binaryop-form-bounds"
      return false
    var form: RustBinOpForm
    if not decodeBinOpForm(formCode, form):
      err = rweUnsupportedKind
      outKind = "binaryop-form/" & $formCode
      return false
    var lhs: RustOperand
    if not deserializeOperandWire(r, lhs, err, outKind):
      return false
    var rhs: RustOperand
    if not deserializeOperandWire(r, rhs, err, outKind):
      return false
    outRv = RustRvalue(kind: rrvBinaryOp, form: form, lhs: lhs, rhs: rhs)
    true
  of uint64(rwAddChecked):
    var lhs: RustOperand
    if not deserializeOperandWire(r, lhs, err, outKind):
      return false
    var rhs: RustOperand
    if not deserializeOperandWire(r, rhs, err, outKind):
      return false
    outRv = RustRvalue(kind: rrvAddChecked, addLhs: lhs, addRhs: rhs)
    true
  of uint64(rwExpr):
    var e: RustExpr
    if not deserializeExprWire(r, e, err, outKind):
      return false
    outRv = RustRvalue(kind: rrvExpr, expr: e)
    true
  of uint64(rwIsFinite):
    var operand: RustOperand
    if not deserializeOperandWire(r, operand, err, outKind):
      return false
    outRv = RustRvalue(kind: rrvIsFinite, finiteOperand: operand)
    true
  of uint64(rwIsNan):
    var operand: RustOperand
    if not deserializeOperandWire(r, operand, err, outKind):
      return false
    outRv = RustRvalue(kind: rrvIsNan, nanOperand: operand)
    true
  of uint64(rwIsInfinite):
    var operand: RustOperand
    if not deserializeOperandWire(r, operand, err, outKind):
      return false
    outRv = RustRvalue(kind: rrvIsInfinite, infiniteOperand: operand)
    true
  of uint64(rwIsSignNegative):
    var operand: RustOperand
    if not deserializeOperandWire(r, operand, err, outKind):
      return false
    outRv = RustRvalue(kind: rrvIsSignNegative,
      signNegativeOperand: operand)
    true
  of uint64(rwIsSignPositive):
    var operand: RustOperand
    if not deserializeOperandWire(r, operand, err, outKind):
      return false
    outRv = RustRvalue(kind: rrvIsSignPositive,
      signPositiveOperand: operand)
    true
  of uint64(rwIsNormal):
    var operand: RustOperand
    if not deserializeOperandWire(r, operand, err, outKind):
      return false
    outRv = RustRvalue(kind: rrvIsNormal, normalOperand: operand)
    true
  of uint64(rwIsSubnormal):
    var operand: RustOperand
    if not deserializeOperandWire(r, operand, err, outKind):
      return false
    outRv = RustRvalue(kind: rrvIsSubnormal, subnormalOperand: operand)
    true
  of uint64(rwF64Abs):
    deserializeOneOperandRvalue(r, rrvF64Abs, outRv, err, outKind)
  of uint64(rwF64ToBits):
    deserializeOneOperandRvalue(r, rrvF64ToBits, outRv, err, outKind)
  of uint64(rwF64FromBits):
    deserializeOneOperandRvalue(r, rrvF64FromBits, outRv, err, outKind)
  of uint64(rwF64CopySign):
    deserializeTwoOperandRvalue(r, rrvF64CopySign, outRv, err, outKind)
  of uint64(rwF64Signum):
    deserializeOneOperandRvalue(r, rrvF64Signum, outRv, err, outKind)
  of uint64(rwF64Neg):
    deserializeOneOperandRvalue(r, rrvF64Neg, outRv, err, outKind)
  of uint64(rwF64Max):
    deserializeTwoOperandRvalue(r, rrvF64Max, outRv, err, outKind)
  of uint64(rwF64Min):
    deserializeTwoOperandRvalue(r, rrvF64Min, outRv, err, outKind)
  of uint64(rwF64NextUp):
    deserializeOneOperandRvalue(r, rrvF64NextUp, outRv, err, outKind)
  of uint64(rwF64NextDown):
    deserializeOneOperandRvalue(r, rrvF64NextDown, outRv, err, outKind)
  of uint64(rwF64Clamp):
    var lhsOp: RustOperand
    if not deserializeOperandWire(r, lhsOp, err, outKind):
      return false
    var loOp: RustOperand
    if not deserializeOperandWire(r, loOp, err, outKind):
      return false
    var hiOp: RustOperand
    if not deserializeOperandWire(r, hiOp, err, outKind):
      return false
    outRv = RustRvalue(kind: rrvF64Clamp, clampLhsOperand: lhsOp,
      clampLoOperand: loOp, clampHiOperand: hiOp)
    true
  of uint64(rwBoolNot):
    deserializeOneOperandRvalue(r, rrvBoolNot, outRv, err, outKind)
  of uint64(rwHeapLen):
    deserializeOneOperandRvalue(r, rrvHeapLen, outRv, err, outKind)
  of uint64(rwHeapIsEmpty):
    deserializeOneOperandRvalue(r, rrvHeapIsEmpty, outRv, err, outKind)
  of uint64(rwCall):
    deserializeCallWire(r, outRv, err, outKind)
  of uint64(rwFieldReadStructured):
    deserializeFieldReadWire(r, outRv, err, outKind)
  else:
    err = rweUnsupportedKind
    outKind = "rvalue-tag/" & $tag
    false

func deserializeStmtWire*(r: var WireReader; outStmt: out RustStmt;
                          err: out RustWireError; outKind: var string): bool =
  err = rweMalformed
  outKind = ""
  outStmt = RustStmt(kind: rskReturn)  ## ProveInit: defined default before dispatch
  var tag: uint64
  if not r.tryReadU64(tag):
    outKind = "stmt-bounds"
    return false
  case tag
  of uint64(rwStorageLive):
    var place: string
    if not r.tryReadStr(place) or place.len == 0:
      outKind = "storagelive-place"
      return false
    outStmt = RustStmt(kind: rskStorageLive, place: place)
    true
  of uint64(rwStorageDead):
    var place: string
    if not r.tryReadStr(place) or place.len == 0:
      outKind = "storagedead-place"
      return false
    outStmt = RustStmt(kind: rskStorageDead, place: place)
    true
  of uint64(rwAssign):
    var dest: string
    if not r.tryReadStr(dest) or dest.len == 0:
      outKind = "assign-dest"
      return false
    var rv: RustRvalue
    if not deserializeRvalueWire(r, rv, err, outKind):
      return false
    outStmt = RustStmt(kind: rskAssign, dest: dest, rvalue: rv)
    true
  of uint64(rwReturn):
    outStmt = RustStmt(kind: rskReturn)
    true
  of uint64(rwPanic):
    outStmt = RustStmt(kind: rskPanic)
    true
  else:
    err = rweUnsupportedKind
    outKind = "stmt-tag/" & $tag
    false

func deserializeCanonicalWire*(bytes: openArray[byte]): RustWireDecodeResult =
  ## Fail-closed decode of the wire document. Unknown tag / out-of-domain
  ## code → rweUnsupportedKind; closed-set violation → rweUnsupportedType;
  ## bounds/shape violations → rweMalformed. The decoded tree is
  ## re-validated with validateRustCanonical so the decoder can never emit a
  ## canonical the trusted module rejects. Trailing bytes after the root are
  ## rejected (the wire is exactly one document).
  result = RustWireDecodeResult(ok: false, canonical: RustCanonical(),
                                error: rweNone, kindName: "")
  var r = WireReader(data: @bytes, pos: 0)
  var tag: uint64
  if not r.tryReadU64(tag) or tag != uint64(rwMagic):
    result.error = rweMalformed
    result.kindName = "magic"
    return
  var version: uint64
  if not r.tryReadU64(version) or version != rwVersion:
    result.error = rweMalformed
    result.kindName = "version"
    return
  var c: RustCanonical
  if not r.tryReadStr(c.modulePath) or c.modulePath.len == 0:
    result.error = rweMalformed
    result.kindName = "modulePath"
    return
  if not r.tryReadStr(c.sourceIdentity) or c.sourceIdentity.len == 0:
    result.error = rweMalformed
    result.kindName = "sourceIdentity"
    return
  if not r.tryReadStr(c.funcName) or c.funcName.len == 0:
    result.error = rweMalformed
    result.kindName = "funcName"
    return
  if not r.tryReadStr(c.returnPlace) or c.returnPlace.len == 0:
    result.error = rweMalformed
    result.kindName = "returnPlace"
    return
  var fmCode: uint64
  if not r.tryReadU64(fmCode):
    result.error = rweMalformed
    result.kindName = "failureMode-bounds"
    return
  case fmCode
  of rwcFailureNoneObserved: c.failureMode = rfmNoneObserved
  of rwcFailurePanicOnOverflowObserved: c.failureMode = rfmPanicOnOverflowObserved
  else:
    result.error = rweUnsupportedKind
    result.kindName = "failureMode/" & $fmCode
    return
  var paramCount: uint64
  if not r.tryReadU64(paramCount):
    result.error = rweMalformed
    result.kindName = "paramCount-bounds"
    return
  if paramCount > uint64(r.remaining div 8):
    result.error = rweMalformed
    result.kindName = "paramCount-overshoot"
    return
  for i in 0 ..< int(paramCount):
    var name: string
    if not r.tryReadStr(name) or name.len == 0:
      result.error = rweMalformed
      result.kindName = "param-name"
      return
    var ty: RustType
    var terr: RustWireError
    if not deserializeTypeWire(r, ty, terr, result.kindName):
      result.error = terr
      return
    c.params.add(RustParam(name: name, ty: ty))
  var retTy: RustType
  var retErr: RustWireError
  if not deserializeTypeWire(r, retTy, retErr, result.kindName):
    result.error = retErr
    return
  c.retType = retTy
  var bodyTag: uint64
  if not r.tryReadU64(bodyTag) or bodyTag != uint64(rwBody):
    result.error = rweMalformed
    result.kindName = "body-tag"
    return
  var stmtCount: uint64
  if not r.tryReadU64(stmtCount):
    result.error = rweMalformed
    result.kindName = "body-count-bounds"
    return
  if stmtCount == 0 or stmtCount > uint64(r.remaining div 8):
    result.error = rweMalformed
    result.kindName = "body-count"
    return
  for i in 0 ..< int(stmtCount):
    var s: RustStmt
    var serr: RustWireError
    if not deserializeStmtWire(r, s, serr, result.kindName):
      result.error = serr
      return
    c.body.add(s)
  if r.remaining != 0:
    result.error = rweMalformed
    result.kindName = "trailing-bytes"
    return
  let v = validateRustCanonical(c)
  if v != rceNone:
    result.error = case v
                   of rceUnsupportedGrammar: rweUnsupportedType
                   of rceMalformed: rweMalformed
                   of rceNone: rweNone
    result.kindName = rustCanonicalErrorReason(v)
    return
  result.ok = true
  result.canonical = c

{.pop.}
