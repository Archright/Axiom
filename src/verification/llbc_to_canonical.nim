import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}

## LLBC → shared Rust canonical PRODUCER (feat/rust-subject-v1).
##
## This is the missing link closed by this module: it parses a real Charon
## LLBC extraction (JSON, charon 0.1.281 measured — the probe
## axiom_rust_probe: add_u8 / add_u8_mutant / is_zero) and constructs
## `RustCanonical` values (src/core/trusted/rust_canonical.nim) for the
## CLOSED 11-kind grammar ONLY. Everything outside the closed grammar is
## REJECTED with an explicit error — never silently dropped, never widened:
##
##   accepted statement kinds  StorageLive, StorageDead, Assign, Return,
##                             Panic — plus Assert ONLY as the measured
##                             overflow check of the AddChecked collapse
##                             (see PendingAdd); a standalone Assert outside
##                             that pattern is rejected
##   accepted rvalue kinds     Use, BinaryOp - forms AddChecked and the
##                             straight-line comparison forms (issue #1735):
##                             Eq/Ne/Lt/Le/Gt/Ge on same-sort/width integer
##                             operands, Eq/Ne on bool, plus (v1.17, issue
##                             #984) the measured f64 ordering forms Lt/Le/Gt/Ge
##                             and (v1.32) Ne on two f64 operands,
##                             plus (v1.26, issue #984) the measured float
##                             negation UnaryOp Neg(Wrap) on one f64 operand
##   accepted operand kinds    Copy, Move (plain Local places; Move
##                             Projection only inside the AddChecked
##                             collapse), Const, plus (v1.24, issue #984) the
##                             measured Copy of a Global named f64 associated
##                             constant (INFINITY, NEG_INFINITY, NAN, MAX,
##                             MIN, MIN_POSITIVE, EPSILON) - lowered to the
##                             same ropConstant f64 bit-pattern operand a
##                             v1.21 exact float literal lowers to
##   accepted types            u8 (8, unsigned), u32 (32, unsigned),
##                             bool (1, unsigned) — via LLBC type interning
##                             {"Deduplicated": id} / {"Value": [id, ty]}
##
##   ADMITTED (v1.9, issue #984) the measured `f64::is_finite` intrinsic call
##                                (LLBC Call to the opaque
##                                core::f64::<impl f64>::is_finite, one f64
##                                argument, bool destination) - lowered to
##                                RustRvalueKind.rrvIsFinite; see
##                                docs/spec/rust_certified_subset.md section 1 v1.9.
##   ADMITTED (v1.10, issue #984) the measured `f64::is_nan` intrinsic call
##                                (LLBC Call to the opaque
##                                core::f64::<impl f64>::is_nan, same measured
##                                shape) - lowered to RustRvalueKind.rrvIsNan.
##   ADMITTED (v1.11, issue #984) the measured `f64::is_infinite` intrinsic
##                                call (LLBC Call to the opaque
##                                core::f64::<impl f64>::is_infinite, same
##                                measured shape) - lowered to
##                                RustRvalueKind.rrvIsInfinite.
##   ADMITTED (v1.13, issue #984) the measured `f64::is_sign_negative`
##                                intrinsic call (LLBC Call to the opaque
##                                core::f64::<impl f64>::is_sign_negative,
##                                same measured shape) - lowered to
##                                RustRvalueKind.rrvIsSignNegative.
##   ADMITTED (v1.16, issue #984) the measured `f64::is_sign_positive`
##                                intrinsic call (LLBC Call to the opaque
##                                core::f64::<impl f64>::is_sign_positive,
##                                same measured shape) - lowered to
##                                RustRvalueKind.rrvIsSignPositive.
##   ADMITTED (v1.18, issue #984) the measured `f64::is_normal` and
##                                `f64::is_subnormal` intrinsic calls (same
##                                measured shape) - lowered to
##                                RustRvalueKind.rrvIsNormal /
##                                rrvIsSubnormal.
##   ADMITTED (v1.19, issue #984) the measured `f64::abs` intrinsic call
##                                (same measured shape, f64 result) -
##                                lowered to RustRvalueKind.rrvF64Abs.
##   ADMITTED (v1.20, issue #984) the measured `f64::to_bits` (f64 -> u64)
##                                and `f64::from_bits` (u64 -> f64) intrinsic
##                                calls - lowered to
##                                RustRvalueKind.rrvF64ToBits /
##                                rrvF64FromBits.
##   ADMITTED (v1.25, issue #984) the measured `f64::signum(x)` intrinsic
##                                call (opaque core::f64::<impl f64>::signum,
##                                one f64 argument, f64 destination) -
##                                lowered to RustRvalueKind.rrvF64Signum.
##   ADMITTED (v1.26, issue #984) the measured float negation `-x`
##                                (UnaryOp Neg(Wrap) on one f64 place, f64
##                                destination) - lowered to
##                                RustRvalueKind.rrvF64Neg.
##   ADMITTED (v1.27, issue #984) the measured `f64::max(x, y)` and
##                                `f64::min(x, y)` intrinsic calls (opaque
##                                core::f64::<impl f64>::max / min, two f64
##                                arguments, f64 destination) - lowered to
##                                RustRvalueKind.rrvF64Max / rrvF64Min.
##   ADMITTED (v1.28, issue #984) the measured `f64::next_up(x)` and
##                                `f64::next_down(x)` intrinsic calls (opaque
##                                core::f64::<impl f64>::next_up / next_down,
##                                one f64 argument, f64 destination) - lowered
##                                to RustRvalueKind.rrvF64NextUp /
##                                rrvF64NextDown.
##   ADMITTED (v1.29, issue #984) the measured `core::f64::consts::<NAME>`
##                                named constants (19 names, e.g. PI, TAU, E,
##                                SQRT_2, LN_2, LOG10_2) as `Copy` of a Global
##                                operand - lowered to the same ropConstant
##                                f64 bit pattern the v1.21 literal uses.
##   ADMITTED (v1.30, issue #984) the measured `f64::clamp(x, lo, hi)`
##                                intrinsic call (opaque
##                                core::f64::<impl f64>::clamp, three f64
##                                arguments, f64 destination) - lowered to
##                                RustRvalueKind.rrvF64Clamp.
##   ADMITTED (v1.33, issue #984) the measured two- and three-argument f64
##                                intrinsic calls (`copysign`, `max`, `min`,
##                                `clamp`) with EXACT f64 constant arguments
##                                (the `Const` operand kind) - the same
##                                rvalues as their place-only forms.
##   ADMITTED (v1.24, issue #984) the measured `f64::INFINITY`, `NEG_INFINITY`,
##                                `NAN`, `MAX`, `MIN`, `MIN_POSITIVE` and
##                                `EPSILON` named associated constants: a
##                                Copy of a Global operand whose
##                                translated.global_decls entry is a
##                                NamedConst initialized by the opaque
##                                zero-argument core::f64::<impl f64>::<NAME>
##                                call - lowered to an exact ropConstant f64
##                                bit-pattern operand (same two-part form as
##                                v1.21 float literals).
##   REJECTED (fail-closed)    every other statement kind (SwitchInt, Call,
##                             Loop, Drop, Abort, UnwindResume at body level,
##                             …), every other rvalue/operand kind, every
##                             other BinaryOp form, every other integer
##                             type/signedness, places with Projection outside
##                             the collapse pattern, generic/unsafe/variadic/
##                             non-Rust-ABI declarations, more than one Impl
##                             name-path element and trait impl shapes outside
##                             the monomorphic Self-only nominal slice
##                             (issue #983, Q11), has_errors extractions,
##                             unresolvable interned ids.
##                             `rceUnsupportedGrammar` names the offending
##                             kind (→ eaUnsupported downstream);
##                             `rceMalformed` names the structural violation.
##
## FILE-TABLE PRE-VALIDATION (Phase 1-A input contract). BEFORE any
## consumption, `validateLlbcFileTable` enforces the files[] contract
## reject-not-skip (ids present/non-negative/unique; subject-crate entries
## sole-key `Local`, non-empty subject-relative POSIX paths without `..`/`.`
## /empty segments, unique paths, embedded `contents`; foreign-crate
## `contents` never read). A violation is a WHOLE-document
## `rceMalformed` failure with the reason prefix "LLBC files table
## pre-validation failed:" — stronger than (and prior to) any per-function
## span failure. The validated local file table (id + relPath + contents) is
## the value reused by the rust subject input contract
## (verification/rust_input_contract.nim); the subject crate is
## discriminated by `crate_name == translated.crate_name` (foreign-crate
## files also serialize under the `Local` tag, measured on the probe).
##
## THE MEASURED CHECKED-ADD COLLAPSE. In the measured (overflow-checked)
## build profile, Charon lowers `a + b` on u8 into FOUR statements:
##   Assign(T, BinaryOp(AddChecked, o1, o2))                  # T : (u8, bool)
##   Assert(Move(Projection(T, Field 1)) == false,
##          on_failure: Panic, check_kind: Overflow(Add, …))
##   Assign(D, Use(Move(Projection(T, Field 0))))             # value half
## The canonical collapses this into ONE statement
## `Assign(D, rrvAddChecked(o1, o2))` and records the Assert's
## `on_failure: Panic` as `failureMode = rfmPanicOnOverflowObserved` — a
## TOOL-LAYER observation, NOT a program-meaning claim (ADR-0030 D2). The
## collapse is strict: the Assert must IMMEDIATELY follow the tuple Assign
## and the Field-0 extraction must IMMEDIATELY follow the Assert; any other
## statement interleaved is rejected. Re-assignment of any emitted place is
## rejected (v1 places are SSA-fresh, measured probe shape).
##
## QUIRK NOTES (Charon 0.1.281 JSON serializer; the full docs/spec quirks
## entries are docs/spec/llbc_quirks.md Q1–Q12):
##   1. The constant operand serializes as "Const", not "Constant" (the
##      canonical enum is ropConstant); both spellings are accepted so a
##      serializer rename in either direction stays within the grammar.
##   2. Interning is document-order streaming: {"Value": [id, payload]}
##      defines, {"Deduplicated": id} references the latest definition.
##      Charon uses SEPARATE id spaces (types / constants / spans / layout
##      expressions) with overlapping ids — e.g. the probe's bool is TYPE
##      id 6 while const id 6 is the literal 1. Constants and types are
##      therefore collected into SEPARATE maps (payload JArray → constant
##      intern, payload JObject without "data" → type intern, with "data" →
##      span intern, ignored). Within the type map, layout-expression
##      payloads from type_decls can shadow type payloads; the measured
##      document defines type-space ids (4=u8, 5=(u8,bool), 6=bool) inside
##      fun_decls, i.e. AFTER type_decls, so the latest definition at
##      reference time is the type-space one. A payload that resolves to a
##      non-type shape fails closed at use with a naming reason.
##   3. Span interning: body/statement spans are {"Value": [id, {data: …}]}
##      while item spans are inline {"Untagged": {data: …}} — both shapes
##      are accepted; the data payload is identical.
##   4. Place projections: Charon's NonEmptyVec serializes a ONE-element
##      projection list as the element itself (an object) — the measured
##      collapse shapes are {"Projection": [base, {"Field": [null, F]}]}.
##      A one-element array form is also accepted; longer chains fail
##      closed (no multi-field projection is representable in v1).
##   5. (Q11) An impl method's item_meta.name carries the impl block as a
##      path ELEMENT. Inherent impls use [Ident(crate), Ident(module),
##      {Impl: {Ty: {kind: "InherentImplBlock", skip_binder: <type ref>}}},
##      Ident(method)] and the owner resolves through the dedicated
##      item_names owner map (skip_binder {"Deduplicated": vid} ->
##      {"Adt": {"id": N}} -> type_decls[N].item_meta.name). Trait impls use
##      {Impl: {Trait: <trait_impls index>}} (issue #983): the owner resolves
##      from trait_impls[i].impl_trait.generics.types[0] (item_names owner
##      map first, translated type interns as fallback) and the trait from
##      trait_decls[impl_trait.id].item_meta.name; the structured name is
##      <owner>::<trait>::<method>. A scalar/primitive owner has NO nominal
##      path: the decl is unaddressable by structured name and the
##      enumeration skips it (never invented). Trait impls are admitted only
##      for monomorphic impl blocks whose trait reference is Self-only;
##      generic impl blocks, extra trait arguments, negative impls and
##      non-Adt Self types stay unaddressable and extraction rejects them
##      with a named reason (fail-closed).
##   6. (Q12) Layout expressions live ONLY under the "layout" key and reuse
##      the {"Value": [id, payload]} form with ids that COLLIDE with the
##      type space — the collector never descends into a "layout" key
##      (measured: the impl-probe's u8 — type id 0 — is shadowed by a Dog
##      layout "Constant" at the same id; the earlier probe healed this only
##      by accident of document order).
##
## BOUNDARY HONESTY: a RustCanonical produced here is still only an
## extraction artifact. The AxiomTrustBoundary rows
## (src/core/trusted/trust_boundary.nim) stay `exists: false` until this
## producer is wired into a LIVE run (docs/spec/rust_certified_subset.md §2).

import std/[json, strutils, tables]
import core/axiom_pragmas
import core/crypto/hash_kernel
import core/trusted/rust_canonical
import core/types/results

type
  LlbcFile* = object
    ## parseLlbcFile outcome — `root` is a parsed LLBC document iff `ok`.
    ok*: bool
    root*: JsonNode
    reason*: string

  LlbcToCanonicalResult* = object
    ## Producer outcome for ONE function declaration. `error` REUSES the
    ## existing `RustCanonicalError` vocabulary (no new enum, no new gate,
    ## no new authority): rceNone iff ok; rceUnsupportedGrammar = a node/
    ## type/operation outside the closed grammar (→ eaUnsupported
    ## downstream); rceMalformed = structural violation of the measured
    ## shape. `reason` names the offending node.
    ok*: bool
    canonical*: RustCanonical
    error*: RustCanonicalError
    reason*: string
    sigAdmitted*: bool
      ## v1.93 (issue #977): the declaration preamble was admitted (signature
      ## shape, monomorphic generics, Structured body, locals, signature
      ## types). True even when the body walk later rejects the function, so
      ## `sigParams` / `sigRetType` carry the admitted signature for a
      ## signature-stage spec-decode attempt. False when identity, signature
      ## shape, generics, body form, locals, or signature types failed.
    sigParams*: seq[RustParam]
      ## the admitted signature parameters (populated iff `sigAdmitted`)
    sigRetType*: RustType
      ## the admitted signature return type (populated iff `sigAdmitted`)

  Err = tuple[err: RustCanonicalError, reason: string]

  LlbcInternTables = object
    ## Document-order streaming interning (see QUIRK NOTE 2).
    types: Table[int, JsonNode]
    layoutScalars: Table[int, JsonNode]
      ## v1.83 (issue #986): layout-only scalar intern hints (Q12): the
      ## measured `usize` result type of `len(&self)` has NO type-space
      ## definition - it is serialized ONLY as a layout {"Scalar": ...} pair.
      ## Registered as a FALLBACK HINT (never a type definition): the type
      ## table always wins, and an unresolved id with no layout scalar hint
      ## still fails closed ("unresolved interned type id").
    consts: Table[int, tuple[kind: JsonNode, ty: JsonNode]]
    traitRefs: Table[int, JsonNode]
    traitDecls: JsonNode
      ## translated.trait_decls registry used to validate the declaration
      ## identity of an admitted builtin Sized/MetaSized trait ref (Q15).
      ## v2.24 (issue #1784): trait-ref intern space. charon 0.1.281
      ## TraitRef contents serialize as exactly {kind, trait_decl_ref};
      ## they share the Value/Deduplicated id space with types and constants,
      ## so the Array type payload's Option<TraitRef> third element resolves
      ## through this table (never through the type table - the measured
      ## ArrayString shadow at the same id shows why the spaces must stay
      ## separate). Layout constant_expr definitions are collected separately
      ## from outer size_expr ids (Q15).
    globals: Table[int, JsonNode]
      ## v1.24: translated.global_decls indexed by def_id (named constant
      ## decls); resolved lazily when a Global operand is decoded.
    funDecls: JsonNode
      ## v1.24: translated.fun_decls (the named-constant initializer call
      ## target resolves through this array).
    typeDecls: JsonNode
      ## v1.24: translated.type_decls (type-tag resolution for the global and
      ## initializer annotations; nil is tolerated by decodeTypeRef).

  LlbcDeclCtx = object
    interns: LlbcInternTables
    files: seq[tuple[id: int, name: string]]
    typeDecls: JsonNode
      ## translated.type_decls (the Adt registry — owner resolution for the
      ## structured names; the array INDEX is the Adt id, cross-checked
      ## against the entry's own def_id, Q11)
    traitDecls: JsonNode
      ## translated.trait_decls (trait nominal-path registry for trait impl
      ## structured names, issue #983; the array INDEX is the trait id,
      ## cross-checked against the entry's own def_id)
    traitImpls: JsonNode
      ## translated.trait_impls (trait impl metadata for Impl{Trait: i}
      ## name-path elements, issue #983; the array INDEX is the trait impl
      ## id, cross-checked against the entry's own def_id)
    funDecls: JsonNode
      ## translated.fun_decls - callee registry for the v1.9 Call admission
      ## (issue #984): a `Regular{kind: {Fun: i}}` target resolves through
      ## this array and is admitted ONLY when fun_decls[i] is one of the
      ## measured opaque intrinsics core::f64::<impl f64>::is_finite
      ## (v1.9) or core::f64::<impl f64>::is_nan (v1.10).
    ownerTypes: Table[int, JsonNode]
      ## (Q11) The impl-OWNER type definitions, collected from
      ## translated.item_names ONLY — the name-path intern list serialized
      ## before type_decls/fun_decls, whose Value pairs are the FIRST
      ## serialization of the owner types. The general intern table is NOT
      ## usable here: Adt.generics.trait_refs payloads ({"kind": …}) reuse
      ## the Value form with ids that collide with the type space (measured:
      ## the impl-probe's Adt ids 1/2 are shadowed by Sized/MetaSized
      ## trait-ref payloads inside fun_decls locals) — see Q12.

  LlbcFileTableEntry* = object
    ## One VALIDATED subject-crate entry of `translated.files[]` — the
    ## measured charon 0.1.281 shape: local crate entries embed the full
    ## source text (`contents` byte-identical to disk, measured sha256
    ## match). LLBC carries NO hash fields — content identity comes only
    ## from hashing `contents` at contract time.
    id*: int              ## entry id — the span `file_id` key
    relPath*: string      ## subject-relative POSIX path (`name.Local`)
    contents*: string     ## embedded full source text (never null/missing)

  LlbcEmbeddedEntry* = object
    ## One VALIDATED subject-crate files[] entry whose name.Local is an
    ## ABSOLUTE path with embedded contents — §6d `embeddedContentAttested`:
    ## content-attested ONLY (the text rustc read at translation time; charon
    ## applies no path/crate filter to contents). NO generation-provenance
    ## claim: charon's FileName has no "generated" variant (Virtual/Local/
    ## NotReal — measured pin 79801650), so an absolute Local path evidences
    ## only "outside the extraction cwd". Not a subject source: excluded from
    ## the disk-set equivalence, never registered in buildDeclCtx (span
    ## resolution for its id stays fail-closed).
    index*: int            ## files[] array position (== FileId: charon's
                           ## IndexVec push_with assigns sequential ids)
    rawPath*: string       ## the verbatim absolute path — IN-MEMORY ONLY
                           ## (D3: run-relative, never recorded in any sidecar
                           ## or identity field; used for the duplicate check)
    crateName*: string     ## the entry's crate_name (== subject crate by the
                           ## classification rule)
    contentSha256*: string ## sha256Hex of the embedded contents string

  LlbcFileTableResult* = object
    ## validateLlbcFileTable outcome — the distinct input-contract error for
    ## the file table (a WHOLE-document failure, stronger than a per-function
    ## span failure). `ok` iff every files[] rule held; `reason` names the
    ## violated rule and the offending entry, "" iff ok.
    ok*: bool
    entries*: seq[LlbcFileTableEntry]  ## subject-crate entries, document order
    embedded*: seq[LlbcEmbeddedEntry]
      ## the §6d embeddedContentAttested entries, document order (empty when
      ## none)
    reason*: string
    rejection*: RustFileTableRejection
      ## the FIRST entry-level violation's structured producer facts
      ## (`rule == ""` for document-level failures and for ok — entry-level
      ## facts do not exist there). Verdict and reason are UNCHANGED by this
      ## record: it is the §6c v2 production-time rejection binding.

  RustFileTableRejection* = object
    ## Producer-owned structured facts about the FIRST files-table rule
    ## violation, captured at the validator's own violation point (§6c v2,
    ## productization_contract.md). Pure measurement exposure of what the
    ## validator already knows when it builds the reason string — the
    ## rejection verdict and reason text are unchanged. `rawPath` is
    ## run-relative location data: it may ONLY live in the §6c sidecar's
    ## binding section, never inside a compared identity field or a payload.
    rule*: string           ## stable rule tag; "" = no structured rejection
    index*: int             ## offending files[] index
    crateName*: string      ## offending entry crate_name, "" when absent
    rawPath*: string        ## offending name.Local verbatim, "" when absent
    contentSha256*: string  ## sha256 of the entry's embedded contents, ""
                            ## when absent or not a string

  PendingAdd = object
    ## Checked-add collapse state machine (see module docstring).
    active: bool         # tuple Assign consumed — Assert must come next
    assertSeen: bool     # Assert consumed — Field-0 extraction must come next
    tupleLocal: int
    op1, op2: RustOperand

  RefReceiverTemp = object
    ## v1.83 (issue #986): one pending receiver reborrow temp (the measured
    ## `&*s` / `&*v` / `&*m` compiler-inserted `Ref{place: Deref}` temp).
    parentPlace: string
    handleTag: string

  StmtWalker = object
    ## Walking state for one function body (explicit, no closures over var).
    localNames: Table[int, string]
    interns: LlbcInternTables
    funDecls: JsonNode
    typeDecls: JsonNode
    traitDecls: JsonNode
    traitImpls: JsonNode
    ownerTypes: Table[int, JsonNode]
    declCtx: LlbcDeclCtx
      ## v1.95 (issue #983): the declaration context (fun_decls/interns/
      ## type_decls) — the interprocedural call admission validates the callee
      ## decl's own preamble and structured key against it.
    selfFunIdx: int
      ## v1.95 (issue #983): fun_decls index of the function being walked
      ## (-1 unknown); the interprocedural call admission refuses a self call
      ## (the structural recursion shape is the collapsed path's).
    c: RustCanonical
    pending: PendingAdd
    assigned: seq[string]
    refTemps: Table[int, RefReceiverTemp]
    consumedTemps: seq[int]

  LlbcDeclDocument* = object
    ## An LLBC document prepared for REPEATED target resolution (#229).
    ## WITHOUT this, resolving N targets against one document re-derives the
    ## whole translated-subtree intern collection N times: `buildDeclCtx`
    ## walks every node of the document, and the resolution loop then
    ## re-scans all fun_decls calling `funDeclStructuredName` on each. Both
    ## are per-document facts, not per-target facts, so they are derived here
    ## ONCE and REUSED — the resolution result itself is unchanged, because
    ## every derivation below is a pure function of the document.
    ##
    ## `ok == false` carries the whole-document failure that
    ## `llbcFunctionToCanonical` would have returned for EVERY target
    ## (`error`/`reason` verbatim): a document failing `has_errors`, the
    ## shape checks, or file-table pre-validation is not resolvable at all.
    ok*: bool
    error*: RustCanonicalError
    reason*: string
    ctx: LlbcDeclCtx         ## the intern/owner/file tables, built once
    decls*: JsonNode         ## translated.fun_decls (the enumeration SSOT)
    nameKnown*: seq[bool]    ## per-decl: `funDeclStructuredName` succeeded.
                             ## Kept SEPARATE from the name text so the exact
                             ## match tests the same pair the inline loop did
                             ## (`s.ok and s.fullName == funcName`) instead of
                             ## inferring resolvability from a non-empty string.
    fullNames*: seq[string]  ## per-decl structured full name (`""` when
                             ## `nameKnown` is false)
    lastSegments*: seq[string]
                             ## per-decl last name segment (`lastNameSegment`)
    implSpellings*: seq[string]
                             ## per-decl documented `<impl>` alias spelling
                             ## ("" when the decl is not an inherent-impl
                             ## method)

  LlbcDeclMatchKind* = enum
    ## TARGET RESOLUTION outcome of one `--target` name against a prepared
    ## document. The four cases are the closed set the resolution rules
    ## discriminate — named here so a caller can REPORT which one held without
    ## re-deriving the scan (issue #494 needs the not-found class to be
    ## distinguishable; this is measurement of what the rules already decided,
    ## never a new judgment).
    ldmNotFound
    ldmUnique
    ldmAmbiguousFullName
    ldmAmbiguousImplSpelling
    ldmAmbiguousLastSegment

  LlbcDeclMatch* = object
    kind*: LlbcDeclMatchKind
    index*: int              ## the chosen decl, -1 unless kind == ldmUnique
    candidateNames*: seq[string]
                             ## the colliding structured names, ambiguous cases
                             ## only (document order)

# ---------------------------------------------------------------------------
# raise-free JsonNode accessors — nil-guarded everywhere; never index or
# take a case-branch field of a node without checking its kind first
# ---------------------------------------------------------------------------

func jField(n: JsonNode; key: string): JsonNode {.inline.} =
  if n.isNil or n.kind != JObject: return nil
  n.fields.getOrDefault(key)

func jAt(n: JsonNode; i: int): JsonNode {.inline.} =
  if n.isNil or n.kind != JArray: return nil
  if i < 0 or i >= n.elems.len: return nil
  n.elems[i]

func jStr(n: JsonNode; default: string = ""): string {.inline.} =
  if n.isNil or n.kind != JString: default else: n.str

func jIdx(n: JsonNode): int {.inline.} =
  ## JInt payload as index/id; -1 signals "not an integer" (never a valid
  ## LLBC local index or intern id).
  if n.isNil or n.kind != JInt: -1 else: n.num.int

func isBool(n: JsonNode; v: bool): bool {.inline.} =
  not n.isNil and n.kind == JBool and n.bval == v

func soleKey(n: JsonNode): string =
  ## The single key of a tagged-union JSON object; "" when not exactly one.
  if n.isNil or n.kind != JObject or n.fields.len != 1: return ""
  for k, _ in n.fields:
    return k
  ""

func okErr(): Err {.inline.} = (rceNone, "")
func unsupported(reason: string): Err {.inline.} = (rceUnsupportedGrammar, reason)
func malformed(reason: string): Err {.inline.} = (rceMalformed, reason)

func shapeName(n: JsonNode): string =
  ## Compact shape descriptor for rejection reasons — names the offender
  ## without dumping the payload.
  if n.isNil: "absent"
  else:
    case n.kind
    of JObject: "'" & soleKey(n) & "'"
    of JString: "'" & n.str & "'"
    of JArray: "array"
    of JInt: "integer " & $n.num
    of JFloat: "float"
    of JBool: "bool"
    of JNull: "null"

# ---------------------------------------------------------------------------
# document-order intern collection (QUIRK NOTE 2)
# ---------------------------------------------------------------------------

func looksLikeTyPayload(payload: JsonNode): bool =
  ## The LLBC Value/Deduplicated id space is SHARED across interned entity
  ## kinds in charon 0.1.281 (measured on the serde_json extraction: Ty id 83
  ## = Bool and TraitRef id 83 both serialize as {"Value": [83, …]}). A type
  ## intern is registered ONLY from a payload whose single tag is a Ty
  ## variant — the shape discriminator that keeps TraitRef/Span/other
  ## entities from shadowing the type table ("latest wins" is safe only
  ## WITHIN the Ty space).
  if payload.isNil or payload.kind != JObject or payload.fields.len != 1:
    return false
  # Complete pinned charon 0.1.281 TyKind tag set
  # (charon/src/ast/type_level/types.rs): Scalar, Array, Slice, Adt, Ref,
  # RawPtr, FnDef, FnPtr, DynTrait, Pattern, Never, TypeVar, TraitType,
  # PtrMetadata, Error. Omitting Slice/Array/PtrMetadata dropped valid intern
  # definitions and surfaced named out-of-subset refusals as unresolved type
  # ids (issue #1734).
  for k, _ in payload.fields:
    return k in ["Scalar", "Array", "Slice", "Adt", "Ref", "RawPtr",
                 "FnDef", "FnPtr", "DynTrait", "Pattern", "Never",
                 "TypeVar", "TraitType", "PtrMetadata", "Error"]
  false

func collectLayoutScalars(n: JsonNode; t: var LlbcInternTables) =
  ## v1.83 (issue #986): register layout-only {"Value": [id, {"Scalar":
  ## ...}]} pairs as FALLBACK HINTS (Q12: the layout id space is separate and
  ## never re-enters the type table; a hint is consulted ONLY when the type
  ## table has no definition for the id). Measured: the `usize` result type of
  ## the inherent `len(&self)` method is serialized only inside a layout.
  ## Any other layout payload (Adt/Ref/Constant...) is NOT registered.
  ## The FIRST definition wins (stable across document order).
  if n.isNil: return
  case n.kind
  of JObject:
    if n.fields.len == 1 and n.fields.hasKey("Value"):
      let v = jField(n, "Value")
      if v.kind == JArray and v.elems.len == 2 and
          v.elems[0].kind == JInt and v.elems[0].num >= 0:
        let id = v.elems[0].num.int
        let payload = v.elems[1]
        if payload.kind == JObject and payload.fields.len == 1 and
            payload.fields.hasKey("Scalar") and
            t.layoutScalars.getOrDefault(id).isNil:
          t.layoutScalars[id] = payload
    for k, _ in n.fields:
      collectLayoutScalars(jField(n, k), t)
  of JArray:
    for i in 0 ..< n.elems.len:
      collectLayoutScalars(n.elems[i], t)
  else:
    discard

func collectConstantExprDefinitions(n: JsonNode; t: var LlbcInternTables) =
  ## Collect the root constant_expr definition below one layout Constant
  ## wrapper. Nested Value pairs are expression/type references, not new
  ## definitions in this dedup table. The enclosing size_expr Value id belongs
  ## to a different table and is never registered here (Charon 0.1.281).
  if n.isNil or n.kind != JObject or n.fields.len != 1 or
      not n.fields.hasKey("Value"):
    return
  let v = jField(n, "Value")
  if v.kind == JArray and v.elems.len == 2 and
      v.elems[0].kind == JInt and v.elems[0].num >= 0 and
      v.elems[1].kind == JArray and v.elems[1].elems.len == 2:
    let id = v.elems[0].num.int
    t.consts[id] = (v.elems[1].elems[0], v.elems[1].elems[1])

func collectLayoutConstantExprs(n: JsonNode; t: var LlbcInternTables) =
  ## Walk a layout subtree and collect only its inner Constant constant_expr
  ## definitions. Outer size_expr nodes are deliberately not collected.
  if n.isNil: return
  case n.kind
  of JObject:
    if n.fields.len == 1 and n.fields.hasKey("Constant"):
      collectConstantExprDefinitions(jField(n, "Constant"), t)
    for k, v in n.fields:
      collectLayoutConstantExprs(v, t)
  of JArray:
    for i in 0 ..< n.elems.len:
      collectLayoutConstantExprs(n.elems[i], t)
  else:
    discard

func collectInterns(n: JsonNode; t: var LlbcInternTables) =
  ## Register every {"Value": [id, payload]} definition in document order:
  ##   payload JArray               → constant intern  ([kindExpr, tyRef])
  ##   payload JObject with "data"  → span intern (ignored)
  ##   other payload JObject        → type intern
  ## Latest definition wins. The "layout" key is not traversed as ordinary
  ## type/constant payloads (Q12): its outer size_expr ids are a SEPARATE
  ## dedup table serialized in the same Value/Deduplicated form. Only the
  ## inner constant_expr definitions below a Constant wrapper are collected
  ## by the dedicated helper below (Q15).
  if n.isNil: return
  case n.kind
  of JObject:
    if n.fields.len == 1 and n.fields.hasKey("Value"):
      let v = jField(n, "Value")
      if v.kind == JArray and v.elems.len == 2 and
          v.elems[0].kind == JInt and v.elems[0].num >= 0:
        let id = v.elems[0].num.int
        let payload = v.elems[1]
        if payload.kind == JArray and payload.elems.len == 2:
          t.consts[id] = (payload.elems[0], payload.elems[1])
        elif payload.kind == JObject and looksLikeTyPayload(payload):
          t.types[id] = payload
        elif payload.kind == JObject and payload.fields.len == 2 and
            payload.fields.hasKey("kind") and
            payload.fields.hasKey("trait_decl_ref"):
          ## v2.24 (issue #1784): the pinned TraitRef contents shape is
          ## exactly {kind, trait_decl_ref}. A single-key kind object is not
          ## a TraitRef and is never admitted as one.
          t.traitRefs[id] = payload
    for k, _ in n.fields:
      if k == "layout":
        ## Q12/Q15: do not collect the outer size_expr definitions. Only the
        ## inner constant_expr definitions below a Constant wrapper belong to
        ## the constant_expr dedup table used by Array lengths.
        collectLayoutConstantExprs(jField(n, k), t)
        continue
      collectInterns(jField(n, k), t)
  of JArray:
    for i in 0 ..< n.elems.len:
      collectInterns(n.elems[i], t)
  else:
    discard

func collectGlobalDecls(translated: JsonNode; t: var LlbcInternTables) =
  ## v1.24 (issue #984): index translated.global_decls by def_id (the measured
  ## charon 0.1.281 shape: array of GlobalDecl objects; entries are indexed by
  ## their own def_id, which is the {"Global": {"id": i}} operand id).
  ## fun_decls and type_decls travel alongside so a Global operand can resolve
  ## its named-constant initializer (an opaque zero-argument f64::<NAME> call)
  ## without threading extra walker fields through every decoder.
  t.funDecls = jField(translated, "fun_decls")
  t.typeDecls = jField(translated, "type_decls")
  t.traitDecls = jField(translated, "trait_decls")
  let gds = jField(translated, "global_decls")
  if gds.isNil or gds.kind != JArray: return
  for i in 0 ..< gds.elems.len:
    let g = gds.elems[i]
    if g.isNil or g.kind != JObject: continue
    let defId = jIdx(jField(g, "def_id"))
    if defId >= 0:
      t.globals[defId] = g

# type resolution - closed scalar types + opaque Ref/ADT/f64 handles (#977/#984)
# ---------------------------------------------------------------------------

func decodeScalarTypeTag(scalar: JsonNode): tuple[e: Err, tag: string] =
  if scalar.kind == JString:
    if scalar.str == "Bool": return (okErr(), "bool")
    return (unsupported("scalar type '" & scalar.str &
      "' outside the closed v1 set"), "")
  let floatTy = jField(scalar, "Float")
  if not floatTy.isNil:
    if floatTy.kind != JString:
      return (malformed("float scalar " & shapeName(floatTy)), "")
    if floatTy.str == "F64": return (okErr(), "f64")
    return (unsupported("float type '" & floatTy.str &
      "' outside the closed v1 set (f64 only)"), "")
  let integer = jField(scalar, "Integer")
  if integer.isNil or integer.kind != JObject:
    return (unsupported("scalar shape " & shapeName(scalar) &
      " outside the closed v1 set"), "")
  let unsigned = jField(integer, "Unsigned")
  if unsigned.isNil or unsigned.kind != JString:
    return (unsupported("integer scalar " & shapeName(integer) &
      " outside the closed v1 set (unsigned u8/u32/u64/usize only)"), "")
  case unsigned.str
  of "U8": (okErr(), "u8")
  of "U32": (okErr(), "u32")
  of "U64": (okErr(), "u64")
  of "Usize": (okErr(), "usize")
  else:
    (unsupported("integer type '" & unsigned.str &
      "' outside the closed v1 set (u8/u32/u64/usize only)"), "")

func scalarTypeFromTag(tag: string): RustType =
  case tag
  of "bool": rustBoolType()
  of "u8": rustU8Type()
  of "u32": rustU32Type()
  of "f64": rustF64Type()
  else: rustU64Type()

func nominalPathFromName(name: JsonNode; what: string):
    tuple[e: Err, path: string] =
  ## Ident-only nominal path for an Adt type tag (same closed rule as
  ## decodeNominalPath, local to the type-tag decoder). The path SPELLING is
  ## rustNominalPath (domain SSOT, rust_canonical.nim); this decoder owns
  ## only WHICH segments are admissible.
  if name.isNil or name.kind != JArray or name.elems.len == 0:
    return (malformed(what & " name must be a non-empty path"), "")
  var segs: seq[string] = @[]
  for elem in name.elems:
    if soleKey(elem) != "Ident":
      return (unsupported(what & " name element " & shapeName(elem) &
        " outside the closed v1 nominal path grammar (Ident-only paths)"), "")
    let ident = jField(elem, "Ident")
    if ident.isNil or ident.kind != JArray or ident.elems.len != 2 or
        ident.elems[0].isNil or ident.elems[0].kind != JString or
        ident.elems[0].str.len == 0:
      return (malformed("malformed Ident segment in " & what & " name"), "")
    segs.add(ident.elems[0].str)
  if segs.len < 2:
    return (malformed(what & " name must be an Ident path of length >= 2"), "")
  (okErr(), rustNominalPath(segs))

func isStrBuiltinName(name: JsonNode): bool =
  ## v1.83 (issue #986): the measured builtin `str` type name
  ## ([{"Builtin": ["Str", 0]}], type_decls[1] of the heap probe).
  if name.isNil or name.kind != JArray or name.elems.len != 1: return false
  let elem = name.elems[0]
  if elem.kind != JObject or soleKey(elem) != "Builtin": return false
  let bv = jField(elem, "Builtin")
  if bv.kind != JArray or bv.elems.len != 2: return false
  bv.elems[0].kind == JString and bv.elems[0].str == "Str"

func tupleArityOfName(name: JsonNode): int =
  if name.isNil or name.kind != JArray or name.elems.len != 1: return -1
  let elem = name.elems[0]
  if elem.kind != JObject or soleKey(elem) != "Builtin": return -1
  let bv = jField(elem, "Builtin")
  if bv.kind != JArray or bv.elems.len != 2 or bv.elems[0].kind != JObject:
    return -1
  if not bv.elems[0].fields.hasKey("Tuple"): return -1
  let n = jIdx(jField(bv.elems[0], "Tuple"))
  if n < 0: return -1
  n

func adtTypeBase(payload: JsonNode; typeDecls: JsonNode):
    tuple[e: Err, base: string, isTuple: bool, arity: int] =
  let adt = jField(payload, "Adt")
  if adt.isNil or adt.kind != JObject:
    return (unsupported("type payload " & shapeName(payload) &
      " is not an Adt"), "", false, 0)
  let adtId = jIdx(jField(adt, "id"))
  if adtId < 0:
    return (malformed("malformed Adt id in type tag"), "", false, 0)
  if typeDecls.isNil or typeDecls.kind != JArray or
      adtId >= typeDecls.elems.len:
    return (malformed("Adt id " & $adtId &
      " outside the type_decls range in type tag"), "", false, 0)
  let td = typeDecls.elems[adtId]
  if td.isNil or td.kind != JObject:
    return (malformed("type_decls[" & $adtId & "] is not an object"),
            "", false, 0)
  let defId = jIdx(jField(td, "def_id"))
  if defId >= 0 and defId != adtId:
    return (malformed("type_decls[" & $adtId & "] carries def_id " & $defId &
      " != its array index (Q11 pin violated)"), "", false, 0)
  let name = jField(jField(td, "item_meta"), "name")
  let arity = tupleArityOfName(name)
  if arity >= 0:
    return (okErr(), "", true, arity)
  if isStrBuiltinName(name):
    return (okErr(), rustStrBuiltinTypeTag(), false, 0)
  let (oe, path) = nominalPathFromName(name, "Adt type tag")
  if oe.err != rceNone:
    return (oe, "", false, 0)
  (okErr(), path, false, 0)

func refMutabilityOf(mutability: JsonNode):
    tuple[e: Err, mutableRef: bool] =
  ## The Mut/Shared DECISION stays here (it is LLBC JSON vocabulary); the tag
  ## spelling it selects is the domain SSOT (rustRefTypeTag, rust_canonical).
  if mutability.kind == JString and mutability.str == "Mut":
    return (okErr(), true)
  if mutability.kind == JString and mutability.str == "Shared":
    return (okErr(), false)
  (unsupported("reference mutability " & shapeName(mutability) &
    " outside the closed v1 grammar (shared &self or &mut only)"), false)

func resolveTypePayload(tref: JsonNode; interns: LlbcInternTables):
    tuple[e: Err, payload: JsonNode] =
  if tref.isNil:
    return (malformed("missing type reference"), nil)
  if tref.kind == JObject and tref.fields.len == 1 and
      tref.fields.hasKey("Deduplicated"):
    let id = jIdx(jField(tref, "Deduplicated"))
    if id < 0:
      return (malformed("malformed Deduplicated type id " &
        shapeName(jField(tref, "Deduplicated"))), nil)
    var payloadNode = interns.types.getOrDefault(id)
    if payloadNode.isNil:
      payloadNode = interns.layoutScalars.getOrDefault(id)
    if payloadNode.isNil:
      return (malformed("unresolved interned type id " & $id &
        " (no prior {\"Value\": [id, ty]} definition)"), nil)
    return (okErr(), payloadNode)
  if tref.kind == JObject and tref.fields.len == 1 and
      tref.fields.hasKey("Value"):
    let v = jField(tref, "Value")
    if v.kind == JArray and v.elems.len == 2 and
        v.elems[0].kind == JInt and v.elems[0].num >= 0:
      return (okErr(), v.elems[1])
    return (malformed("malformed inline type reference " & shapeName(v)), nil)
  (okErr(), tref)

func decodeTypeTagRef(tref: JsonNode; interns: LlbcInternTables;
                      typeDecls: JsonNode; depth: int):
    tuple[e: Err, tag: string]

func isErasableRegion(r: JsonNode): bool {.raises: [].} =
  ## v2.14 (issue #1731): closed lifetime-region shapes that carry no runtime
  ## content and are erased from the structural type tag — a bound region
  ## variable `{"Var": {"Bound": [a, b]}}`, a body region `{"Body": n}`, and
  ## the `"Erased"` / `"Static"` markers. Anything else fails closed.
  if r.isNil:
    return false
  if r.kind == JString:
    return r.str == "Erased" or r.str == "Static"
  if r.kind != JObject or r.fields.len != 1:
    return false
  let key = soleKey(r)
  if key == "Body":
    return jIdx(jField(r, "Body")) >= 0
  if key == "Var":
    let v = jField(r, "Var")
    if v.isNil or v.kind != JObject or v.fields.len != 1 or
        soleKey(v) != "Bound":
      return false
    let b = jField(v, "Bound")
    if b.isNil or b.kind != JArray or b.elems.len != 2:
      return false
    return jIdx(b.elems[0]) >= 0 and jIdx(b.elems[1]) >= 0
  false

func adtTypeTag(payload: JsonNode; interns: LlbcInternTables;
                typeDecls: JsonNode; depth: int):
    tuple[e: Err, tag: string] =
  let (be, base, isTuple, arity) = adtTypeBase(payload, typeDecls)
  if be.err != rceNone: return (be, "")
  let adt = jField(payload, "Adt")
  let gen = jField(adt, "generics")
  if gen.isNil or gen.kind != JObject:
    return (malformed("Adt type without generics object"), "")
  # v2.14 (issue #1731): lifetime region arguments (bound `'a`, body regions,
  # erased/static markers) are erased from the structural tag — the tag is
  # the nominal name plus type arguments only. Any other region shape stays
  # outside the closed signature type tag grammar (fail-closed).
  let regions = jField(gen, "regions")
  if regions.isNil or regions.kind != JArray:
    return (malformed("Adt generics 'regions' is not an array"), "")
  for r in regions.elems:
    if not isErasableRegion(r):
      return (unsupported("Adt type with non-empty 'regions' outside the " &
        "closed signature type tag grammar"), "")
  for k in ["const_generics"]:
    let arr = jField(gen, k)
    if arr.isNil or arr.kind != JArray:
      return (malformed("Adt generics '" & k & "' is not an array"), "")
    if arr.elems.len > 0:
      return (unsupported("Adt type with non-empty '" & k &
        "' outside the closed signature type tag grammar"), "")
  let tr = jField(gen, "trait_refs")
  if not tr.isNil and tr.kind != JArray:
    return (malformed("Adt generics 'trait_refs' is not an array"), "")
  let tys = jField(gen, "types")
  if tys.isNil or tys.kind != JArray:
    return (malformed("Adt generics 'types' is not an array"), "")
  let builtin = jField(adt, "builtin")
  if isTuple:
    if builtin.isNil or builtin.kind != JString or builtin.str != "Tuple":
      return (malformed("tuple Adt payload without builtin=Tuple"), "")
  elif base == rustStrBuiltinTypeTag():
    ## v1.83 (issue #986): builtin `str` carries builtin="Str" (measured).
    if builtin.isNil or builtin.kind != JString or builtin.str != "Str":
      return (malformed("str builtin Adt payload without builtin=Str"), "")
  elif not builtin.isNil and builtin.kind != JNull:
    return (unsupported("Adt builtin " & shapeName(builtin) &
      " outside the closed signature type tag grammar"), "")
  var args: seq[string] = @[]
  for tref in tys.elems:
    let (ae, tag) = decodeTypeTagRef(tref, interns, typeDecls, depth + 1)
    if ae.err != rceNone: return (ae, "")
    args.add(tag)
  # Tuple / nominal tag SPELLING and the tag length cap are the domain SSOT
  # (rustTupleTypeTag / rustNominalTypeTag / rustTypeTagExceedsLimit in
  # rust_canonical.nim); this decoder owns only which shapes are admissible.
  var tag = ""
  if isTuple:
    if args.len != arity:
      return (malformed("tuple Adt arity " & $arity & " != type args " &
        $args.len), "")
    tag = rustTupleTypeTag(args)
  else:
    tag = rustNominalTypeTag(base, args)
  if rustTypeTagExceedsLimit(tag):
    return (unsupported("Adt type tag exceeds " & $rustTypeTagMaxLen &
      " chars"), "")
  (okErr(), tag)

func refTypeTag(refPayload: JsonNode; interns: LlbcInternTables;
                typeDecls: JsonNode; depth: int):
    tuple[e: Err, tag: string] =
  ## issue #977 (typed shared ref): shared and mutable references both build their tag
  ## through the domain SSOT rustRefTypeTag (`&<T>` / `&mut <T>`). The
  ## referent must be present and decodable by the closed type-tag grammar
  ## (scalar / Adt / nested Ref); every other referent fails closed.
  if refPayload.kind != JArray or refPayload.elems.len != 3:
    return (malformed("reference type payload " & shapeName(refPayload)), "")
  let (pe, mutableRef) = refMutabilityOf(refPayload.elems[2])
  if pe.err != rceNone: return (pe, "")
  let inner = refPayload.elems[1]
  if inner.isNil or inner.kind == JNull:
    return (malformed("reference type without a referent type"), "")
  let (ie, innerTag) = decodeTypeTagRef(inner, interns, typeDecls, depth + 1)
  if ie.err != rceNone: return (ie, "")
  (okErr(), rustRefTypeTag(mutableRef, innerTag))

func decodeTypeTagPayload(payload: JsonNode; interns: LlbcInternTables;
                          typeDecls: JsonNode; depth: int):
    tuple[e: Err, tag: string] =
  if rustTypeTagDepthExceeded(depth):
    return (unsupported("type tag nesting exceeds depth " &
      $rustTypeTagMaxDepth), "")
  if payload.isNil or payload.kind != JObject or payload.fields.len != 1:
    return (malformed("type tag payload " & shapeName(payload)), "")
  let key = soleKey(payload)
  case key
  of "Scalar":
    decodeScalarTypeTag(jField(payload, "Scalar"))
  of "Adt":
    adtTypeTag(payload, interns, typeDecls, depth)
  of "Ref":
    refTypeTag(jField(payload, "Ref"), interns, typeDecls, depth)
  else:
    (unsupported("type shape " & shapeName(payload) &
      " outside the closed signature type tag grammar"), "")

func decodeTypeTagRef(tref: JsonNode; interns: LlbcInternTables;
                      typeDecls: JsonNode; depth: int):
    tuple[e: Err, tag: string] =
  let (re, payload) = resolveTypePayload(tref, interns)
  if re.err != rceNone: return (re, "")
  decodeTypeTagPayload(payload, interns, typeDecls, depth)

func decodeArrayTypePayload(arrPayload: JsonNode; interns: LlbcInternTables;
                            typeDecls: JsonNode): tuple[e: Err, ty: RustType]
  ## v2.24 (issue #1784) forward declaration: the fixed-size array type
  ## payload decoder (defined after the constant machinery it reuses).

func decodeTypePayload(payload: JsonNode; interns: LlbcInternTables;
                       typeDecls: JsonNode; allowArray: bool = false): tuple[e: Err, ty: RustType] =
  ## Closed scalar set plus the v1.7 opaque handle kinds (issue #977), the
  ## v1.8 f64 bit-pattern token (issue #984) and the typed shared reference
  ## handle (issue #977):
  ##   Scalar Bool/U8/U32/U64/Usize (Usize = U64 on the pinned x86_64 target)
  ##          and Float F64 (bit-pattern token; F32/F16/F128 rejected)
  ##   Ref Shared T -> rtyRef opaque handle tagged "&<T>" when the referent is
  ##                  present and decodable by the closed type-tag grammar
  ##                  (NO dereference, payload, aliasing or mutation semantics)
  ##   Ref Shared <no referent> -> legacy Stage 2B tag erasure to u64, kept
  ##                  byte-identical for the measured anonymous `&self`
  ##                  enum-tag shape
  ##   Ref Mut T   -> rtyRef opaque handle tagged "&mut <T>" (T required)
  ##   Adt N<...>  -> rtyAdt opaque handle tagged with the structural nominal
  ##                  name (no lifetime/const generics, depth <= 6)
  ## Everything else remains fail-closed with a named reason.
  if payload.isNil or payload.kind != JObject:
    return (unsupported("type shape " & shapeName(payload) &
      " outside the closed v1 set (scalars and opaque ref/adt only)"),
      rustU8Type())
  if payload.fields.len != 1:
    return (malformed("type payload " & shapeName(payload) &
      " (expected one tagged-union key)"), rustU8Type())
  let refPayload = jField(payload, "Ref")
  if not refPayload.isNil:
    if refPayload.kind != JArray or refPayload.elems.len != 3:
      return (malformed("reference type payload " & shapeName(refPayload)),
              rustU8Type())
    let mutability = refPayload.elems[2]
    if mutability.kind == JString and mutability.str == "Shared":
      # issue #977 (typed shared ref): a shared reference WITH a referent is the typed
      # opaque rtyRef handle `&<T>`, mirroring the v1.7 Ref Mut rule (the
      # referent must decode through the closed type-tag grammar). A null
      # referent keeps the legacy Stage 2B tag erasure to u64 byte-identical
      # (the measured anonymous `&self` enum-tag shape and its certificates).
      let sharedInner = refPayload.elems[1]
      if sharedInner.isNil or sharedInner.kind == JNull:
        return (okErr(), rustU64Type())
      let (se, sharedTag) = refTypeTag(refPayload, interns, typeDecls, 0)
      if se.err != rceNone: return (se, rustU8Type())
      return (okErr(), rustRefType(sharedTag))
    if mutability.kind != JString or mutability.str != "Mut":
      return (unsupported("reference mutability " & shapeName(mutability) &
        " outside the closed v1 grammar (shared &self or &mut only)"),
        rustU8Type())
    let (te, tag) = refTypeTag(refPayload, interns, typeDecls, 0)
    if te.err != rceNone: return (te, rustU8Type())
    return (okErr(), rustRefType(tag))
  let scalar = jField(payload, "Scalar")
  if not scalar.isNil:
    let (se, tag) = decodeScalarTypeTag(scalar)
    if se.err != rceNone: return (se, rustU8Type())
    return (okErr(), scalarTypeFromTag(tag))
  if not jField(payload, "Adt").isNil:
    let (ae, tag) = decodeTypeTagPayload(payload, interns, typeDecls, 0)
    if ae.err != rceNone: return (ae, rustU8Type())
    return (okErr(), rustAdtType(tag))
  let arrPayload = jField(payload, "Array")
  if not arrPayload.isNil:
    ## v2.24 (issue #1784): a fixed-size array value handle [T; N] is
    ## admitted ONLY as a signature parameter type. The measured charon
    ## 0.1.281 TyKind::Array(elem, len, sized) payload is a THREE-element
    ## array [elemTy, constLen, sizedTrait]; every other shape fails closed
    ## with a named reason. Arrays nested as Ref referents or ADT type
    ## arguments stay fail-closed in the type-tag grammar
    ## (decodeTypeTagPayload admits Scalar/Adt/Ref only).
    if not allowArray:
      return (unsupported("array type outside the closed signature-parameter set"),
              rustU8Type())
    return decodeArrayTypePayload(arrPayload, interns, typeDecls)
  (unsupported("type shape " & shapeName(payload) &
    " outside the closed v1 set (scalars and opaque ref/adt only)"),
    rustU8Type())

func decodeTypeRef(tref: JsonNode; interns: LlbcInternTables;
                   typeDecls: JsonNode = nil; allowArray: bool = false): tuple[e: Err, ty: RustType] =
  let (re, payload) = resolveTypePayload(tref, interns)
  if re.err != rceNone: return (re, rustU8Type())
  decodeTypePayload(payload, interns, typeDecls, allowArray)

# ---------------------------------------------------------------------------
# operand decoding — Copy / Move / Const ONLY. The collapse pattern's
# Move-Projection shapes are matched structurally by matchMoveProjField
# before decodeOperand is consulted.
# ---------------------------------------------------------------------------

func parseUintText(s: string): Result[uint64, string] =
  ## ASCII decimal → uint64 over the FULL u64 domain [0, 2^64−1]. Errors are
  ## value-space-separated (Result — the -1 sentinel is retired): the 20-digit
  ## cap bounds the input, the accumulator refuses overflow past uint64.high
  ## (any literal > 2^64−1), and the caller range-checks against the resolved
  ## type width (`value ≥ 2^width` → malformed).
  if s.len == 0:
    return err("empty integer literal '" & s & "'")
  if s.len > 20:
    return err("integer literal exceeds the 20-digit cap: '" & s & "'")
  var acc: uint64 = 0
  for ch in s:
    if ch < '0' or ch > '9':
      return err("malformed integer literal '" & s & "'")
    let d = uint64(ch.ord - '0'.ord)
    if acc > (high(uint64) - d) div 10:
      return err("integer literal exceeds u64 range: '" & s & "'")
    acc = acc * 10 + d
  ok(acc)

func constIntWidth(tyTag: string): int =
  ## Width of an integer constant's declared type tag; 0 = outside the
  ## closed unsigned set (u8/u32/u64/usize).
  case tyTag
  of "U8": 8
  of "U32": 32
  of "U64", "Usize": 64
  else: 0

func constKindAndTyRef(payload: JsonNode; interns: LlbcInternTables):
    tuple[e: Err, kindExpr: JsonNode, tyRef: JsonNode] =
  ## Resolve the constant payload shape to its kind expression and type ref.
  if payload.isNil:
    return (malformed("missing constant payload"), nil, nil)
  if payload.kind == JObject and payload.fields.len == 1 and
      payload.fields.hasKey("Deduplicated"):
    let id = jIdx(jField(payload, "Deduplicated"))
    if id < 0:
      return (malformed("malformed Deduplicated constant id"), nil, nil)
    let entry = interns.consts.getOrDefault(id)
    if entry.kind.isNil:
      return (malformed("unresolved interned constant id " & $id), nil, nil)
    return (okErr(), entry.kind, entry.ty)
  if payload.kind == JObject and payload.fields.len == 1 and
      payload.fields.hasKey("Value"):
    let v = jField(payload, "Value")
    if v.kind != JArray or v.elems.len != 2 or
        v.elems[0].kind != JInt or v.elems[0].num < 0 or
        v.elems[1].kind != JArray or v.elems[1].elems.len != 2:
      return (malformed("malformed constant payload " & shapeName(v)), nil, nil)
    return (okErr(), v.elems[1].elems[0], v.elems[1].elems[1])
  (malformed("constant operand shape " & shapeName(payload)), nil, nil)

type
  F64BigUInt = seq[uint32]
    ## v1.50 (issue #984): little-endian base-2^32 limbs of a big unsigned
    ## integer (no top zero limb), used only for the exact decimal to
    ## binary64 literal conversion at producer/spec decode time.

  F64DecimalParts = object
    ## A decimal floating literal in exact integer form:
    ## value = (neg ? -1 : 1) * significand * 10^exp10. Parsed from the
    ## measured charon decimal strings ("0.5", "-1.5", "4.9406564584124654E-324",
    ## "1.0E+308", "-0", "0.10000000000000001", ...). v1.50 keeps the
    ## significant decimal digits verbatim (uint8 0..9, big-endian).
    neg: bool
    digits: seq[uint8]
    exp10: int64

const
  F64MaxLiteralDigits = 768
    ## v1.50 (issue #984): closed bound on the significant decimal digits of
    ## one literal (more than enough for any binary64 rounding decision).
  F64OverflowRejectReason =
    "float literal rounds outside the finite binary64 range " &
    "(overflow is outside the closed v1.50 grammar)"
  F64UnderflowRejectReason =
    "float literal rounds to zero in binary64 " &
    "(underflow is outside the closed v1.50 grammar)"

func parseDecimalF64Parts(s: string):
    tuple[e: Err, parts: F64DecimalParts] =
  ## Parse a decimal floating literal into sign + integer significand digits +
  ## base-10 exponent. Grammar (closed): [+-]? digits [ "." digits ]?
  ## [ (e|E) [+-]? digits ]?. Leading zeros are stripped; trailing zeros fold
  ## into exp10 (value-preserving). After that normalization the significand
  ## must fit in F64MaxLiteralDigits significant digits.
  var i = 0
  var p = F64DecimalParts()
  if i < s.len and (s[i] == '+' or s[i] == '-'):
    p.neg = s[i] == '-'
    inc i
  var digits: seq[char] = @[]
  var sawDigit = false
  while i < s.len and s[i] in {'0'..'9'}:
    sawDigit = true
    digits.add(s[i]); inc i
  if i < s.len and s[i] == '.':
    inc i
    while i < s.len and s[i] in {'0'..'9'}:
      sawDigit = true
      digits.add(s[i]); dec p.exp10; inc i
  if not sawDigit:
    return (malformed("float literal '" & s & "' has no digits"), p)
  if i < s.len and (s[i] == 'e' or s[i] == 'E'):
    inc i
    var expSign = 1'i64
    if i < s.len and (s[i] == '+' or s[i] == '-'):
      if s[i] == '-': expSign = -1
      inc i
    var expAcc = 0'i64
    var expDigit = false
    while i < s.len and s[i] in {'0'..'9'}:
      expDigit = true
      if expAcc > 10000:
        return (malformed("float literal '" & s & "' exponent out of range"), p)
      expAcc = expAcc * 10 + int64(s[i].ord - '0'.ord)
      inc i
    if not expDigit:
      return (malformed("float literal '" & s & "' exponent has no digits"), p)
    p.exp10 += expSign * expAcc
  if i != s.len:
    return (malformed("float literal '" & s & "' has trailing characters"), p)
  var st = 0
  while st < digits.len and digits[st] == '0': inc st
  digits = digits[st .. ^1]
  while digits.len > 0 and digits[^1] == '0':
    digits.setLen(digits.len - 1)
    inc p.exp10
  if digits.len > F64MaxLiteralDigits:
    return (unsupported("float literal significand exceeds 768 significant " &
      "digits (outside the closed v1.50 grammar)"), p)
  for ch in digits:
    p.digits.add(uint8(ch.ord - '0'.ord))
  (okErr(), p)

func f64BigTrim(a: var F64BigUInt) =
  while a.len > 0 and a[^1] == 0'u32:
    a.setLen(a.len - 1)

func f64BigFromDigits(digits: seq[uint8]): F64BigUInt =
  ## Big-endian decimal digits -> big unsigned integer (multiply by 10, add).
  result = @[]
  for d in digits:
    var carry = uint64(d)
    var i = 0
    while i < result.len:
      let cur = uint64(result[i]) * 10'u64 + carry
      result[i] = uint32(cur and 0xFFFFFFFF'u64)
      carry = cur shr 32
      inc i
    while carry != 0'u64:
      result.add(uint32(carry and 0xFFFFFFFF'u64))
      carry = carry shr 32

func f64BigMulSmall(a: var F64BigUInt; m: uint32) =
  var carry = 0'u64
  for i in 0 ..< a.len:
    let cur = uint64(a[i]) * uint64(m) + carry
    a[i] = uint32(cur and 0xFFFFFFFF'u64)
    carry = cur shr 32
  while carry != 0'u64:
    a.add(uint32(carry and 0xFFFFFFFF'u64))
    carry = carry shr 32

func f64BigMulPow5(a: var F64BigUInt; k: int) =
  ## Multiply in place by 5^k (k >= 0) in 5^13 chunks.
  var rem = k
  while rem >= 13:
    f64BigMulSmall(a, 1220703125'u32)
    rem -= 13
  if rem > 0:
    var m = 1'u32
    for _ in 0 ..< rem: m *= 5'u32
    f64BigMulSmall(a, m)

func f64BigBitLen(a: F64BigUInt): int =
  if a.len == 0: return 0
  var t = a[^1]
  var b = 0
  while t != 0'u32:
    inc b
    t = t shr 1
  (a.len - 1) * 32 + b

func f64BigCmp(a, b: F64BigUInt): int =
  if a.len != b.len:
    return (if a.len < b.len: -1 else: 1)
  for i in countdown(a.len - 1, 0):
    if a[i] != b[i]:
      return (if a[i] < b[i]: -1 else: 1)
  0

func f64BigShl(a: F64BigUInt; bits: int): F64BigUInt =
  if a.len == 0 or bits == 0: return a
  let limbShift = bits shr 5
  let bitShift = bits and 31
  result = newSeq[uint32](a.len + limbShift + 1)
  var carry = 0'u32
  for i in 0 ..< a.len:
    let v = (uint64(a[i]) shl bitShift) or uint64(carry)
    result[i + limbShift] = uint32(v and 0xFFFFFFFF'u64)
    carry = uint32(v shr 32)
  result[a.len + limbShift] = carry
  f64BigTrim(result)

func f64BigSubInPlace(a: var F64BigUInt; b: F64BigUInt) =
  ## a -= b; requires a >= b.
  var borrow = 0'u64
  for i in 0 ..< a.len:
    let bi = (if i < b.len: uint64(b[i]) else: 0'u64) + borrow
    let ai = uint64(a[i])
    if ai >= bi:
      a[i] = uint32(ai - bi)
      borrow = 0'u64
    else:
      a[i] = uint32((ai + 0x100000000'u64) - bi)
      borrow = 1'u64
  f64BigTrim(a)

func f64BigDivRound(num, den: F64BigUInt):
    tuple[ok: bool, q: uint64] =
  ## round(num / den) to the nearest integer, ties to even; ok=false when
  ## the quotient needs more than 54 bits (caller scaling). num, den > 0.
  if den.len == 0: return (false, 0'u64)
  let nbits = f64BigBitLen(num)
  let dbits = f64BigBitLen(den)
  if nbits > dbits + 54: return (false, 0'u64)
  var q = 0'u64
  var rem = num
  if nbits >= dbits:
    let k = nbits - dbits
    for i in countdown(k, 0):
      let shifted = f64BigShl(den, i)
      if f64BigCmp(rem, shifted) >= 0:
        f64BigSubInPlace(rem, shifted)
        if i >= 54: return (false, 0'u64)
        q = q or (1'u64 shl i)
  let twice = f64BigShl(rem, 1)
  let cmp = f64BigCmp(twice, den)
  if cmp > 0 or (cmp == 0 and (q and 1'u64) == 1'u64):
    inc q
  (true, q)

func roundedBinary64Bits(p: F64DecimalParts):
    tuple[e: Err, bits: uint64] =
  ## v1.50 (issue #984): CORRECTLY ROUNDED IEEE-754 binary64 encoding of a
  ## decimal literal (round to nearest, ties to even), computed with integer
  ## arithmetic only: the exact rational value sig * 10^exp10 is written as
  ## (num / den) * 2^shift with num = sig * 5^exp10 and den = 1 (exp10 >= 0)
  ## or num = sig and den = 5^(-exp10) (exp10 < 0); a big-integer compare
  ## locates the binary exponent, the 53-bit significand (or the 2^-1074
  ## subnormal quantum) is divided out exactly, and the remainder decides the
  ## rounding. A literal that rounds to infinity (overflow) or to zero
  ## (underflow of a nonzero value) fails closed with a named reason.
  const signBit = 0x8000000000000000'u64
  if p.digits.len == 0:
    return (okErr(), if p.neg: signBit else: 0'u64)
  let d = int64(p.digits.len)
  let leadExp = p.exp10 + d - 1
  if leadExp > 308:
    return (unsupported(F64OverflowRejectReason), 0'u64)
  if leadExp < -324:
    return (unsupported(F64UnderflowRejectReason), 0'u64)
  var num = f64BigFromDigits(p.digits)
  var den: F64BigUInt = @[1'u32]
  let shift = int(p.exp10)
  if shift >= 0:
    f64BigMulPow5(num, shift)
  else:
    f64BigMulPow5(den, -shift)
  let k = f64BigBitLen(num) - f64BigBitLen(den)
  let ge = if k >= 0: f64BigCmp(num, f64BigShl(den, k)) >= 0
           else: f64BigCmp(f64BigShl(num, -k), den) >= 0
  let top = shift + k
  let e = if ge: top else: top - 1
  if e > 1023:
    return (unsupported(F64OverflowRejectReason), 0'u64)
  let qexp = if e >= -1022: e - 52 else: -1074
  let s = shift - qexp
  let (ok, q) = if s >= 0:
      f64BigDivRound(f64BigShl(num, s), den)
    else:
      f64BigDivRound(num, f64BigShl(den, -s))
  if not ok:
    return (unsupported(F64OverflowRejectReason), 0'u64)
  var biased = 0'i64
  var frac = 0'u64
  if e < -1022:
    if q >= (1'u64 shl 52):
      biased = 1
    elif q == 0'u64:
      return (unsupported(F64UnderflowRejectReason), 0'u64)
    else:
      frac = q
  else:
    var ee = e
    var m = q
    if m >= (1'u64 shl 53):
      m = m shr 1
      inc ee
    if ee > 1023:
      return (unsupported(F64OverflowRejectReason), 0'u64)
    biased = ee + 1023
    frac = m - (1'u64 shl 52)
  let bits = (if p.neg: signBit else: 0'u64) or
    (uint64(biased) shl 52) or frac
  (okErr(), bits)

func convertF64LiteralText(s: string): tuple[e: Err, bits: uint64] =
  ## v1.22/v1.50 (issue #984): the ONE decimal-to-binary64 conversion shared
  ## by the producer float constant decoder and the closed spec grammar. The
  ## decimal text is parsed into an exact integer significand and a power of
  ## ten, then converted to the width-64 IEEE-754 bit pattern with integer
  ## arithmetic only (parseDecimalF64Parts + roundedBinary64Bits): IEEE-754
  ## round to nearest, ties to even.
  let parsed = parseDecimalF64Parts(s)
  if parsed.e.err != rceNone:
    return (parsed.e, 0'u64)
  roundedBinary64Bits(parsed.parts)

func rustF64LiteralBits*(text: string):
    tuple[ok: bool, bits: uint64, reason: string] {.raises: [].} =
  ## v1.22/v1.50 (issue #984): binary64 bit pattern of a SPEC decimal float
  ## literal. ok=true iff the text is a finite decimal number whose correctly
  ## rounded (round to nearest, ties to even) value is a finite binary64
  ## value; otherwise ok=false and the named reason says why. Same conversion
  ## as the producer float constant decoder (one shared function, so the two
  ## surfaces cannot drift).
  let converted = convertF64LiteralText(text)
  if converted.e.err != rceNone:
    return (false, 0'u64, converted.e.reason)
  (true, converted.bits, "")

func decodeFloatConst(floatNode: JsonNode; ty: RustType; bad: RustOperand):
    tuple[e: Err, op: RustOperand] =
  ## v1.21/v1.50 (issue #984): the measured LLBC float constant kind
  ## {"Float": {"value": "<decimal>", "ty": "F64"}}. The decimal literal is
  ## converted to its width-64 IEEE-754 binary64 bit pattern with the shared
  ## correctly-rounded conversion (round to nearest, ties to even; overflow
  ## and underflow-to-zero fail closed). The bit pattern then rides the
  ## two-part literal form (`value`/`valueU64`).
  if floatNode.isNil or floatNode.kind != JObject:
    return (malformed("float constant shape " & shapeName(floatNode)), bad)
  let valueNode = jField(floatNode, "value")
  let tyNode = jField(floatNode, "ty")
  if valueNode.isNil or valueNode.kind != JString or tyNode.isNil or
      tyNode.kind != JString:
    return (malformed("float constant shape " & shapeName(valueNode)), bad)
  if tyNode.str != "F64":
    return (unsupported("float constant type '" & tyNode.str &
      "' outside the closed v1 set (F64 only)"), bad)
  if ty.kind != rtyFloat or ty.widthBits != 64:
    return (malformed("float constant F64 but its interned type is not the " &
      "f64 bit-pattern token"), bad)
  let converted = convertF64LiteralText(valueNode.str)
  if converted.e.err != rceNone:
    return (converted.e, bad)
  let bits = converted.bits
  if bits >= u64DomainLow:
    return (okErr(), RustOperand(kind: ropConstant, valueU64: bits, ty: ty))
  (okErr(), RustOperand(kind: ropConstant, value: cast[int64](bits), ty: ty))

func decodeIntegerConst(integer: JsonNode; ty: RustType; bad: RustOperand):
    tuple[e: Err, op: RustOperand] =
  if integer.isNil or integer.kind != JObject or integer.fields.len != 1:
    return (malformed("integer constant shape " & shapeName(integer)), bad)
  let unsigned = jField(integer, "Unsigned")
  if unsigned.isNil or unsigned.kind != JArray or unsigned.elems.len != 2:
    return (malformed("integer constant shape " & shapeName(unsigned) &
      " (expected [ty, literal])"), bad)
  let tyTag = jStr(unsigned.elems[0], "")
  let parsed = parseUintText(jStr(unsigned.elems[1], ""))
  if parsed.isErr:
    return (malformed(parsed.error), bad)
  let value = parsed.get
  let width = constIntWidth(tyTag)
  if width == 0:
    return (unsupported("integer constant type '" & tyTag &
      "' outside the closed v1 set (u8/u32/u64/usize only)"), bad)
  if ty.kind != rtyInt or ty.widthBits != width or
      ty.signedness != rsgUnsigned:
    return (malformed("integer constant typed " & tyTag &
      " but its interned type is not u" & $width), bad)
  let inRange = case width
                of 8: value < 256'u64
                of 32: value < 4294967296'u64
                else: true  # width 64: the FULL u64 domain [0, 2^64-1]
  if not inRange:
    return (malformed("integer constant " & $value &
      " out of range for u" & $width), bad)
  if value >= u64DomainLow:
    return (okErr(), RustOperand(kind: ropConstant, valueU64: value, ty: ty))
  (okErr(), RustOperand(kind: ropConstant, value: cast[int64](value), ty: ty))

func decodeConstOperand(payload: JsonNode; interns: LlbcInternTables):
    tuple[e: Err, op: RustOperand] =
  ## {"Value": [id, [kindExpr, tyRef]]} or {"Deduplicated": id} ->
  ## ropConstant. Accepted kinds: {"Integer": {"Unsigned":
  ## ["U8"|"U32"|"U64"|"Usize", "<decimal>"]}} and {"Bool": true|false}. The
  ## literal must be within the resolved type's range (`value >= 2^width` ->
  ## malformed, full u64 range check included); type/width mismatch -> malformed.
  ## Literals >= 2^63 travel in the u64-domain representation (`valueU64`) -
  ## never reinterpreted into the signed `value`.
  let bad = RustOperand(kind: ropConstant, value: 0, ty: rustU8Type())
  let (shapeErr, kindExpr, tyRef) = constKindAndTyRef(payload, interns)
  if shapeErr.err != rceNone:
    return (shapeErr, bad)
  let (tyErr, ty) = decodeTypeRef(tyRef, interns)
  if tyErr.err != rceNone:
    return (tyErr, bad)
  if kindExpr.isNil or kindExpr.kind != JObject or kindExpr.fields.len != 1:
    return (malformed("constant kind shape " & shapeName(kindExpr)), bad)
  let integer = jField(kindExpr, "Integer")
  if not integer.isNil:
    return decodeIntegerConst(integer, ty, bad)
  let b = jField(kindExpr, "Bool")
  if not b.isNil:
    if not isBool(b, true) and not isBool(b, false):
      return (malformed("bool constant shape " & shapeName(b)), bad)
    if ty.kind != rtyBool:
      return (malformed("bool constant with non-bool interned type"), bad)
    let value: int64 = if b.bval: 1 else: 0
    return (okErr(), RustOperand(kind: ropConstant, value: value, ty: ty))
  let fl = jField(kindExpr, "Float")
  if not fl.isNil:
    return decodeFloatConst(fl, ty, bad)
  (unsupported("constant kind " & shapeName(kindExpr) &
    " outside the closed v1 set (integer/bool/float literals only)"), bad)

func decodeArrayLengthConst(payload: JsonNode; interns: LlbcInternTables): tuple[e: Err, len: uint64] =
  ## v2.24 (issue #1784): resolve one Array length constant ref to its exact
  ## element count. The const-space entry must be an integer literal of a
  ## closed unsigned type (u32/u64/usize); the value must be in
  ## 1..rustArrayMaxLen. Every other constant kind or value fails closed.
  let (ce, kindExpr, tyRef) = constKindAndTyRef(payload, interns)
  if ce.err != rceNone: return (ce, 0)
  if kindExpr.isNil or kindExpr.kind != JObject or kindExpr.fields.len != 1:
    return (malformed("array length constant kind payload " &
      shapeName(kindExpr) & " (expected one tagged-union key)"), 0)
  let (te, ty) = decodeTypeRef(tyRef, interns)
  if te.err != rceNone: return (te, 0)
  if ty.kind != rtyInt or ty.signedness != rsgUnsigned or
      ty.widthBits notin {32, 64} or ty.typeTag.len != 0:
    return (unsupported("array length constant type outside the closed " &
      "v2.24 set (u32/u64/usize only)"), 0)
  let integer = jField(kindExpr, "Integer")
  if integer.isNil:
    return (unsupported("array length constant kind " & shapeName(kindExpr) &
      " outside the closed v2.24 set (integer literal only)"), 0)
  let bad = RustOperand(kind: ropConstant, value: 0, ty: rustU8Type())
  let (ie, op) = decodeIntegerConst(integer, ty, bad)
  if ie.err != rceNone: return (ie, 0)
  let v = if op.valueU64 != 0'u64: op.valueU64 else: uint64(op.value)
  if v < 1 or v > uint64(rustArrayMaxLen):
    return (unsupported("array length " & $v & " outside the closed v2.24 " &
      "cap 1.." & $rustArrayMaxLen), 0)
  (okErr(), v)

func sameRustTypeIdentity(a, b: RustType): bool {.raises: [].} =
  a.kind == b.kind and a.widthBits == b.widthBits and
    a.signedness == b.signedness and a.typeTag == b.typeTag

func traitGenericsMatch(generics: JsonNode; elemTy: RustType;
                        interns: LlbcInternTables; typeDecls: JsonNode): bool =
  ## The Array/Slice marker proof is for the element type. Charon 0.1.281
  ## serializes exactly four generic arrays; only the single element type is
  ## non-empty. Everything else must be empty and the type must be identical
  ## to the already validated array element.
  if generics.isNil or generics.kind != JObject or generics.fields.len != 4 or
      not generics.fields.hasKey("regions") or
      not generics.fields.hasKey("types") or
      not generics.fields.hasKey("const_generics") or
      not generics.fields.hasKey("trait_refs"):
    return false
  for key in ["regions", "const_generics", "trait_refs"]:
    let values = jField(generics, key)
    if values.isNil or values.kind != JArray or values.elems.len != 0:
      return false
  let types = jField(generics, "types")
  if types.isNil or types.kind != JArray or types.elems.len != 1:
    return false
  let (te, actualTy) = decodeTypeRef(types.elems[0], interns, typeDecls)
  te.err == rceNone and sameRustTypeIdentity(actualTy, elemTy)

func traitDeclRefShapeOk(declRef: JsonNode; elemTy: RustType;
                         interns: LlbcInternTables; typeDecls: JsonNode): bool =
  if declRef.isNil or declRef.kind != JObject or declRef.fields.len != 2 or
      not declRef.fields.hasKey("regions") or
      not declRef.fields.hasKey("skip_binder"):
    return false
  let regions = jField(declRef, "regions")
  if regions.isNil or regions.kind != JArray or regions.elems.len != 0:
    return false
  let binder = jField(declRef, "skip_binder")
  if binder.isNil or binder.kind != JObject or binder.fields.len != 2 or
      not binder.fields.hasKey("id") or not binder.fields.hasKey("generics"):
    return false
  if jIdx(jField(binder, "id")) < 0: return false
  traitGenericsMatch(jField(binder, "generics"), elemTy, interns, typeDecls)

func traitVtableShapeOk(vtable: JsonNode; elemTy: RustType;
                        interns: LlbcInternTables; typeDecls: JsonNode): bool =
  if vtable.isNil: return false
  if vtable.kind == JNull: return true
  if vtable.kind != JObject or vtable.fields.len != 2 or
      not vtable.fields.hasKey("id") or not vtable.fields.hasKey("generics"):
    return false
  if jIdx(jField(vtable, "id")) < 0: return false
  traitGenericsMatch(jField(vtable, "generics"), elemTy, interns, typeDecls)

func traitDeclNameMatches(interns: LlbcInternTables; id: int;
                          expected: string): bool =
  ## Validate the declaration index, def_id and final Ident segment against
  ## the translated trait_decls registry. This is what binds a builtin trait
  ## witness to the measured Sized or MetaSized declaration, not just to a
  ## payload with a plausible-looking key.
  let decls = interns.traitDecls
  if decls.isNil or decls.kind != JArray or id < 0 or
      id >= decls.elems.len:
    return false
  let decl = decls.elems[id]
  if decl.isNil or decl.kind != JObject: return false
  if jIdx(jField(decl, "def_id")) != id: return false
  let meta = jField(decl, "item_meta")
  if not isBool(jField(meta, "has_errors"), false): return false
  let name = jField(meta, "name")
  if name.isNil or name.kind != JArray or name.elems.len == 0: return false
  var actualPath = ""
  for element in name.elems:
    if element.isNil or element.kind != JObject or soleKey(element) != "Ident":
      return false
    let ident = jField(element, "Ident")
    if ident.isNil or ident.kind != JArray or ident.elems.len != 2 or
        ident.elems[0].kind != JString:
      return false
    if actualPath.len > 0: actualPath.add("::")
    actualPath.add(ident.elems[0].str)
  actualPath == expected

func decodeSizedTraitRef(payload: JsonNode; interns: LlbcInternTables;
                         typeDecls: JsonNode; elemTy: RustType): tuple[e: Err, ok: bool] =
  ## v2.24 (issue #1784): the Array payload's Option<TraitRef> third
  ## element. null (None) is accepted; a trait ref (Deduplicated id resolved
  ## through the traitRefs intern space, or an inline Value payload) must
  ## have the pinned two-key contents shape and resolve to builtin Sized.
  ## Every other trait or shape fails closed.
  if payload.isNil:
    return (malformed("missing array sized-trait payload"), false)
  if payload.kind == JNull: return (okErr(), true)
  var traitPayload = payload
  if payload.kind == JObject and payload.fields.len == 1 and
      payload.fields.hasKey("Deduplicated"):
    let id = jIdx(jField(payload, "Deduplicated"))
    if id < 0:
      return (malformed("malformed Deduplicated trait id"), false)
    let entry = interns.traitRefs.getOrDefault(id)
    if entry.isNil:
      return (malformed("unresolved interned trait id " & $id), false)
    traitPayload = entry
  elif payload.kind == JObject and payload.fields.len == 1 and
      payload.fields.hasKey("Value"):
    let v = jField(payload, "Value")
    if v.kind != JArray or v.elems.len != 2 or
        v.elems[0].kind != JInt or v.elems[0].num < 0:
      return (malformed("malformed trait payload " & shapeName(v)), false)
    traitPayload = v.elems[1]
  if traitPayload.isNil or traitPayload.kind != JObject or
      traitPayload.fields.len != 2 or
      not traitPayload.fields.hasKey("kind") or
      not traitPayload.fields.hasKey("trait_decl_ref"):
    return (unsupported("trait ref shape " & shapeName(traitPayload) &
      " outside the closed v2.24 set (expected kind and trait_decl_ref)"),
      false)
  let declRef = jField(traitPayload, "trait_decl_ref")
  if not traitDeclRefShapeOk(declRef, elemTy, interns, typeDecls):
    return (malformed("malformed trait_decl_ref (shape or non-monomorphic " &
      "generics) " & shapeName(declRef)), false)
  let binder = jField(declRef, "skip_binder")
  let declId = jIdx(jField(binder, "id"))
  if not traitDeclNameMatches(interns, declId, "core::marker::Sized"):
    return (malformed("trait_decl_ref does not resolve to builtin Sized " &
      "declaration"), false)
  let kindNode = jField(traitPayload, "kind")
  if kindNode.isNil or kindNode.kind != JObject or kindNode.fields.len != 1:
    return (unsupported("trait ref kind " & shapeName(kindNode) &
      " outside the closed v2.24 set (builtin Sized only)"), false)
  let ba = jField(kindNode, "BuiltinOrAuto")
  if ba.isNil or ba.kind != JObject or ba.fields.len != 4 or
      not ba.fields.hasKey("builtin_data") or
      not ba.fields.hasKey("parent_trait_refs") or
      not ba.fields.hasKey("types") or not ba.fields.hasKey("vtable"):
    return (unsupported("trait ref kind " & shapeName(kindNode) &
      " outside the closed v2.24 set (builtin Sized only)"), false)
  let bd = jField(ba, "builtin_data")
  if bd.isNil or bd.kind != JString or bd.str != "Sized":
    return (unsupported("builtin trait " & shapeName(bd) &
      " outside the closed v2.24 set (Sized only)"), false)
  let parents = jField(ba, "parent_trait_refs")
  let types = jField(ba, "types")
  let vtable = jField(ba, "vtable")
  if parents.isNil or parents.kind != JArray or types.isNil or
      types.kind != JArray or types.elems.len != 0 or vtable.isNil or
      vtable.kind != JNull:
    return (unsupported("builtin Sized trait payload outside the closed " &
      "v2.24 set"), false)
  for parent in parents.elems:
    var parentPayload = parent
    if parent.kind == JObject and parent.fields.len == 1 and
        parent.fields.hasKey("Deduplicated"):
      let id = jIdx(jField(parent, "Deduplicated"))
      if id < 0:
        return (malformed("malformed parent trait id"), false)
      parentPayload = interns.traitRefs.getOrDefault(id)
    elif parent.kind == JObject and parent.fields.len == 1 and
        parent.fields.hasKey("Value"):
      let pv = jField(parent, "Value")
      if pv.kind != JArray or pv.elems.len != 2 or
          pv.elems[0].kind != JInt or pv.elems[0].num < 0:
        return (malformed("malformed inline parent trait payload"), false)
      parentPayload = pv.elems[1]
    if parentPayload.isNil or parentPayload.kind != JObject or
        parentPayload.fields.len != 2 or
        not parentPayload.fields.hasKey("kind") or
        not parentPayload.fields.hasKey("trait_decl_ref"):
      return (malformed("malformed parent trait ref"), false)
    let parentKindNode = jField(parentPayload, "kind")
    if parentKindNode.isNil or parentKindNode.kind != JObject or
        parentKindNode.fields.len != 1:
      return (unsupported("parent trait kind " & shapeName(parentKindNode) &
        " outside the closed v2.24 set (MetaSized only)"), false)
    let parentBa = jField(parentKindNode, "BuiltinOrAuto")
    if parentBa.isNil or parentBa.kind != JObject or
        parentBa.fields.len != 4 or
        not parentBa.fields.hasKey("builtin_data") or
        not parentBa.fields.hasKey("parent_trait_refs") or
        not parentBa.fields.hasKey("types") or
        not parentBa.fields.hasKey("vtable"):
      return (unsupported("parent trait kind " & shapeName(parentKindNode) &
        " outside the closed v2.24 set (MetaSized only)"), false)
    let parentBd = jField(parentBa, "builtin_data")
    if parentBd.isNil or parentBd.kind != JString or
        parentBd.str != "MetaSized":
      return (unsupported("builtin trait " & shapeName(parentBd) &
        " outside the closed v2.24 set (MetaSized only)"), false)
    let parentDeclRef = jField(parentPayload, "trait_decl_ref")
    if not traitDeclRefShapeOk(parentDeclRef, elemTy, interns, typeDecls):
      return (malformed("malformed parent trait_decl_ref (shape or " &
        "non-monomorphic generics)"), false)
    let parentBinder = jField(parentDeclRef, "skip_binder")
    let parentDeclId = jIdx(jField(parentBinder, "id"))
    if not traitDeclNameMatches(interns, parentDeclId, "core::marker::MetaSized"):
      return (malformed("parent trait_decl_ref does not resolve to " &
        "MetaSized declaration"), false)
    let parentParents = jField(parentBa, "parent_trait_refs")
    let parentTypes = jField(parentBa, "types")
    let parentVtable = jField(parentBa, "vtable")
    if parentParents.isNil or parentParents.kind != JArray or
        parentParents.elems.len != 0 or parentTypes.isNil or
        parentTypes.kind != JArray or parentTypes.elems.len != 0 or
        not traitVtableShapeOk(parentVtable, elemTy, interns, typeDecls):
      return (unsupported("parent MetaSized trait payload outside the " &
        "closed v2.24 set"), false)
  (okErr(), true)

func decodeArrayTypePayload(arrPayload: JsonNode; interns: LlbcInternTables;
                            typeDecls: JsonNode): tuple[e: Err, ty: RustType] =
  ## v2.24 (issue #1784): the fixed-size array type payload decoder. The
  ## measured charon 0.1.281 TyKind::Array(elem, len, sized) payload is a
  ## THREE-element array [elemTy, constLen, sizedTrait]:
  ##   elemTy     - a type ref decoding to one closed scalar element
  ##                (u8/u32/u64/bool; every other element kind fails closed)
  ##   constLen   - a constant ref whose const-space entry decodes to an
  ##                exact element count in 1..rustArrayMaxLen
  ##   sizedTrait - null or the builtin Sized trait (see
  ##                decodeSizedTraitRef)
  ## The structural identity rides the rtyArray typeTag (the SSOT spelling
  ## rustArrayTypeTag in core/trusted/rust_canonical.nim); the producer
  ## never re-spells the tag grammar.
  if arrPayload.kind != JArray or arrPayload.elems.len != 3:
    return (malformed("array type payload " & shapeName(arrPayload) &
      " (expected [elem, len, sized])"), rustU8Type())
  let (ee, elemTy) = decodeTypeRef(arrPayload.elems[0], interns, typeDecls)
  if ee.err != rceNone: return (ee, rustU8Type())
  if elemTy.kind notin {rtyInt, rtyBool} or elemTy.typeTag.len != 0 or
      elemTy.signedness != rsgUnsigned or
      (elemTy.kind == rtyInt and elemTy.widthBits notin {8, 32, 64}):
    return (unsupported("array element type outside the closed v2.24 set " &
      "(u8/u32/u64/bool only)"), rustU8Type())
  let (le, lenValue) = decodeArrayLengthConst(arrPayload.elems[1], interns)
  if le.err != rceNone: return (le, rustU8Type())
  let (se, sizedOk) = decodeSizedTraitRef(arrPayload.elems[2], interns,
    typeDecls, elemTy)
  if se.err != rceNone: return (se, rustU8Type())
  if not sizedOk:
    return (unsupported("array sized trait outside the closed v2.24 set " &
      "(null or builtin Sized only)"), rustU8Type())
  ## The fixed-size array value handle: width-64 unsigned token slot
  ## (mirrors rtyRef/rtyAdt) whose typeTag is the SSOT spelling from
  ## rust_canonical.rustArrayTypeTag; the producer never re-spells
  ## the grammar and isSupportedRustType re-checks it consumer-side.
  (okErr(), RustType(kind: rtyArray, widthBits: 64,
                     signedness: rsgUnsigned,
                     typeTag: rustArrayTypeTag(elemTy, int(lenValue))))

func matchMoveProjField(op: JsonNode; tupleLocal, fieldIdx: int): bool =
  ## Structural matcher for the collapse pattern's operands:
  ## {"Move": {"kind": {"Projection": [{"kind": {"Local": T}, …},
  ##                                   {"Field": [null, F]}]}, …}}
  ## QUIRK NOTE: Charon's NonEmptyVec serializes a ONE-element projection
  ## list as the element itself (an object), not as an array — the measured
  ## shape. A one-element array is also accepted; anything else fails.
  func oneField(elem: JsonNode): bool =
    if elem.isNil or soleKey(elem) != "Field": return false
    let field = jField(elem, "Field")
    if field.kind != JArray or field.elems.len != 2: return false
    field.elems[0].kind == JNull and jIdx(field.elems[1]) == fieldIdx
  if op.isNil or op.kind != JObject or op.fields.len != 1: return false
  if not op.fields.hasKey("Move"): return false
  let mv = jField(op, "Move")
  if mv.isNil or mv.kind != JObject: return false
  let placeKind = jField(mv, "kind")
  if placeKind.isNil or placeKind.kind != JObject or
      placeKind.fields.len != 1 or not placeKind.fields.hasKey("Projection"):
    return false
  let proj = jField(placeKind, "Projection")
  if proj.kind != JArray or proj.elems.len != 2: return false
  let baseKind = jField(proj.elems[0], "kind")
  let baseLocal = jField(baseKind, "Local")
  if baseKind.isNil or baseKind.kind != JObject or
      baseKind.fields.len != 1 or baseLocal.isNil:
    return false
  if jIdx(baseLocal) != tupleLocal: return false
  let projections = proj.elems[1]
  if projections.kind == JObject:
    # NonEmptyVec single-element form (measured)
    oneField(projections)
  elif projections.kind == JArray and projections.elems.len == 1:
    oneField(projections.elems[0])
  else:
    false

func plainPlace(place: JsonNode; localNames: Table[int, string]):
    tuple[e: Err, name: string] =
  ## A place whose kind is exactly {"Local": n} → its canonical name
  ## (source name for named locals, `_N` LLBC shape for anonymous ones).
  ## Projection/deref/index places outside the collapse pattern → unsupported.
  if place.isNil or place.kind != JObject:
    return (malformed("malformed place " & shapeName(place)), "")
  let kindNode = jField(place, "kind")
  if kindNode.isNil or kindNode.kind != JObject or kindNode.fields.len != 1:
    return (malformed("malformed place kind " & shapeName(kindNode)), "")
  if not kindNode.fields.hasKey("Local"):
    return (unsupported("place kind " & shapeName(kindNode) &
      " outside the closed v1 grammar (plain locals only outside the " &
      "checked-add pattern)"), "")
  let idx = jIdx(jField(kindNode, "Local"))
  let name = localNames.getOrDefault(idx, "")
  if idx < 0 or name.len == 0:
    return (malformed("reference to unknown local index " & $idx), "")
  (okErr(), name)

func decodeTagPlace(place: JsonNode; localNames: Table[int, string]):
    tuple[e: Err, name: string] =
  ## The ONLY projection the Stage 2B tag abstraction admits:
  ##   Projection( Projection(<Local self>, "Deref"), Field 0 )
  ## i.e. the measured `self.n` discriminant read of an enum field through a
  ## shared reference. The reference is erased to the opaque tag value, so
  ## the place canonicalizes to the base local (`self`). Every other
  ## projection shape stays out-of-subset (fail-closed).
  if place.isNil or place.kind != JObject:
    return (malformed("malformed tag place " & shapeName(place)), "")
  let kindNode = jField(place, "kind")
  if kindNode.isNil or kindNode.kind != JObject or
      kindNode.fields.len != 1 or not kindNode.fields.hasKey("Projection"):
    return (unsupported("tag place kind " & shapeName(kindNode) &
      " outside the closed v1 grammar (Deref + Field 0 only)"), "")
  let outer = jField(kindNode, "Projection")
  if outer.kind != JArray or outer.elems.len != 2:
    return (malformed("malformed tag projection payload"), "")
  let field = outer.elems[1]
  if field.kind != JObject or soleKey(field) != "Field":
    return (unsupported("tag projection " & shapeName(field) &
      " outside the closed v1 grammar (Field 0 only)"), "")
  let fieldPayload = jField(field, "Field")
  if fieldPayload.kind != JArray or fieldPayload.elems.len != 2 or
      fieldPayload.elems[0].kind != JNull or jIdx(fieldPayload.elems[1]) != 0:
    return (unsupported("tag projection field " & shapeName(fieldPayload) &
      " outside the closed v1 grammar (Field 0 only)"), "")
  let baseKind = jField(outer.elems[0], "kind")
  if baseKind.isNil or baseKind.kind != JObject or
      baseKind.fields.len != 1 or not baseKind.fields.hasKey("Projection"):
    return (unsupported("tag projection base " & shapeName(baseKind) &
      " outside the closed v1 grammar (Deref only)"), "")
  let deref = jField(baseKind, "Projection")
  if deref.kind != JArray or deref.elems.len != 2 or
      deref.elems[1].kind != JString or deref.elems[1].str != "Deref":
    return (unsupported("tag projection deref " & shapeName(deref) &
      " outside the closed v1 grammar (Deref only)"), "")
  let localKind = jField(deref.elems[0], "kind")
  let idx = jIdx(jField(localKind, "Local"))
  let name = localNames.getOrDefault(idx, "")
  if idx < 0 or name.len == 0:
    return (malformed("tag projection on unknown local index " & $idx), "")
  (okErr(), name)

func calleeNameIdent(elem: JsonNode): string
func isInherentF64ImplElem(elem: JsonNode; interns: LlbcInternTables;
                           typeDecls: JsonNode): bool

func f64NamedConstBits(name: string): tuple[found: bool, bits: uint64] =
  ## v1.24 (issue #984): the EXACT IEEE-754 binary64 bit pattern of each
  ## named Rust f64 associated constant (verified by the fixture crate's own
  ## `to_bits()` test printout: INFINITY 7ff0..., NEG_INFINITY fff0...,
  ## NAN 7ff8..., MAX 7fefffffffffffff, MIN ffefffffffffffff,
  ## MIN_POSITIVE 0010000000000000, EPSILON 3cb0000000000000).
  case name
  of "INFINITY": (true, 0x7FF0000000000000'u64)
  of "NEG_INFINITY": (true, 0xFFF0000000000000'u64)
  of "NAN": (true, 0x7FF8000000000000'u64)
  of "MAX": (true, 0x7FEFFFFFFFFFFFFF'u64)
  of "MIN": (true, 0xFFEFFFFFFFFFFFFF'u64)
  of "MIN_POSITIVE": (true, 0x0010000000000000'u64)
  of "EPSILON": (true, 0x3CB0000000000000'u64)
  else: (false, 0'u64)

func f64ConstsNamedBits(name: string): tuple[found: bool, bits: uint64] =
  ## v1.29 (issue #984): the EXACT IEEE-754 binary64 bit pattern of each
  ## `core::f64::consts::*` module constant (verified by a Rust program's own
  ## `to_bits()` printout; the 19 names are the complete `core::f64::consts`
  ## f64 set). Each is the correctly rounded binary64 value of the constant.
  case name
  of "PI": (true, 0x400921FB54442D18'u64)
  of "TAU": (true, 0x401921FB54442D18'u64)
  of "E": (true, 0x4005BF0A8B145769'u64)
  of "SQRT_2": (true, 0x3FF6A09E667F3BCD'u64)
  of "FRAC_PI_2": (true, 0x3FF921FB54442D18'u64)
  of "FRAC_PI_3": (true, 0x3FF0C152382D7366'u64)
  of "FRAC_PI_4": (true, 0x3FE921FB54442D18'u64)
  of "FRAC_PI_6": (true, 0x3FE0C152382D7366'u64)
  of "FRAC_PI_8": (true, 0x3FD921FB54442D18'u64)
  of "FRAC_1_PI": (true, 0x3FD45F306DC9C883'u64)
  of "FRAC_2_PI": (true, 0x3FE45F306DC9C883'u64)
  of "FRAC_2_SQRT_PI": (true, 0x3FF20DD750429B6D'u64)
  of "FRAC_1_SQRT_2": (true, 0x3FE6A09E667F3BCD'u64)
  of "LN_2": (true, 0x3FE62E42FEFA39EF'u64)
  of "LN_10": (true, 0x40026BB1BBB55516'u64)
  of "LOG2_E": (true, 0x3FF71547652B82FE'u64)
  of "LOG2_10": (true, 0x400A934F0979A371'u64)
  of "LOG10_E": (true, 0x3FDBCB7B1526E50E'u64)
  of "LOG10_2": (true, 0x3FD34413509F79FF'u64)
  else: (false, 0'u64)

func isClosedEmptyGenerics(gen: JsonNode): bool =
  ## The measured empty-generics object of a call target / Global operand:
  ## all four arrays present and empty.
  if gen.isNil or gen.kind != JObject: return false
  for k in ["regions", "types", "const_generics", "trait_refs"]:
    let arr = jField(gen, k)
    if arr.isNil or arr.kind != JArray or arr.elems.len != 0: return false
  true

func isCoreF64NamedConstInitCallee(interns: LlbcInternTables; fd: JsonNode;
                                   constName: string): bool =
  ## v1.24 (issue #984): the measured named-constant initializer target:
  ## opaque core::f64::<impl f64>::<NAME>, safe Rust ABI, non-variadic,
  ## ZERO inputs, f64 output.
  if fd.isNil or fd.kind != JObject: return false
  let meta = jField(fd, "item_meta")
  if meta.isNil or meta.kind != JObject: return false
  let name = jField(meta, "name")
  if name.isNil or name.kind != JArray or name.elems.len != 4: return false
  if calleeNameIdent(name.elems[0]) != "core": return false
  if calleeNameIdent(name.elems[1]) != "f64": return false
  if not isInherentF64ImplElem(name.elems[2], interns, interns.typeDecls):
    return false
  if calleeNameIdent(name.elems[3]) != constName: return false
  let body = jField(fd, "body")
  if body.isNil or body.kind != JString or body.str != "Opaque": return false
  let sig = jField(fd, "signature")
  if sig.isNil or sig.kind != JObject: return false
  if isBool(jField(sig, "is_unsafe"), true): return false
  if jStr(jField(sig, "abi"), "") != "Rust": return false
  if isBool(jField(sig, "is_variadic"), true): return false
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray or inputs.elems.len != 0:
    return false
  let (oe, outTy) = decodeTypeRef(jField(sig, "output"), interns,
                                  interns.typeDecls)
  oe.err == rceNone and outTy.kind == rtyFloat

func isCoreF64ConstsInitCallee(interns: LlbcInternTables; fd: JsonNode;
                               constName: string): bool =
  ## v1.29 (issue #984): the measured consts-module initializer target:
  ## opaque core::f64::consts::<NAME>, safe Rust ABI, non-variadic,
  ## ZERO inputs, f64 output.
  if fd.isNil or fd.kind != JObject: return false
  let meta = jField(fd, "item_meta")
  if meta.isNil or meta.kind != JObject: return false
  let name = jField(meta, "name")
  if name.isNil or name.kind != JArray or name.elems.len != 4: return false
  if calleeNameIdent(name.elems[0]) != "core": return false
  if calleeNameIdent(name.elems[1]) != "f64": return false
  if calleeNameIdent(name.elems[2]) != "consts": return false
  if calleeNameIdent(name.elems[3]) != constName: return false
  let body = jField(fd, "body")
  if body.isNil or body.kind != JString or body.str != "Opaque": return false
  let sig = jField(fd, "signature")
  if sig.isNil or sig.kind != JObject: return false
  if isBool(jField(sig, "is_unsafe"), true): return false
  if jStr(jField(sig, "abi"), "") != "Rust": return false
  if isBool(jField(sig, "is_variadic"), true): return false
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray or inputs.elems.len != 0:
    return false
  let (oe, outTy) = decodeTypeRef(jField(sig, "output"), interns,
                                  interns.typeDecls)
  oe.err == rceNone and outTy.kind == rtyFloat

func resolveNamedF64GlobalConst(opPayload: JsonNode; interns: LlbcInternTables):
    tuple[e: Err, bits: uint64] =
  ## v1.24 (issue #984): resolve a measured `Copy{kind: {Global: {id, generics}}}`
  ## operand to the exact bit pattern of a named f64 associated constant.
  ## Measured charon 0.1.281 shape (named probe):
  ##   operand Copy{kind: Global{id: 0, generics: {empty}}, ty: <f64>}
  ##   translated.global_decls[0]:
  ##     global_kind "NamedConst", src "Normal",
  ##     item_meta.name [core, f64, Impl{Ty InherentImplBlock f64}, <NAME>],
  ##     ty <f64>,
  ##     value {"Value": [n, [Call{func: Regular{kind: Fun k,
  ##            generics: {empty}}, args: []}, <f64>]]}
  ##   fun_decls[k] = opaque core::f64::<impl f64>::<NAME>, inputs [],
  ##   output f64 (safe Rust ABI, non-variadic).
  ## Every other Global shape (unknown name, non-NamedConst, args,
  ## generics, non-opaque or mismatched initializer, non-f64 type) fails
  ## closed with the named prefix below.
  let notAdmitted = "named f64 constant operand outside the closed v1.24 " &
    "grammar: "
  let kindNode = jField(opPayload, "kind")
  let g = jField(kindNode, "Global")
  if g.isNil or g.kind != JObject:
    return (unsupported(notAdmitted & "place kind " & shapeName(kindNode) &
      " (measured Global only)"), 0'u64)
  if not isClosedEmptyGenerics(jField(g, "generics")):
    return (unsupported(notAdmitted & "Global generics outside the measured " &
      "empty shape"), 0'u64)
  let gid = jIdx(jField(g, "id"))
  if gid < 0:
    return (malformed("malformed Global id " & shapeName(jField(g, "id"))),
            0'u64)
  let gd = interns.globals.getOrDefault(gid)
  if gd.isNil:
    return (unsupported(notAdmitted & "Global id " & $gid &
      " is not a translated.global_decls entry"), 0'u64)
  if jStr(jField(gd, "global_kind"), "") != "NamedConst":
    return (unsupported(notAdmitted & "global_kind " &
      shapeName(jField(gd, "global_kind")) & " (measured NamedConst only)"),
      0'u64)
  let srcNode = jField(gd, "src")
  if srcNode.isNil or srcNode.kind != JString or srcNode.str != "Normal":
    return (unsupported(notAdmitted & "global src " & shapeName(srcNode) &
      " (measured Normal only)"), 0'u64)
  let name = jField(jField(gd, "item_meta"), "name")
  if name.isNil or name.kind != JArray or name.elems.len != 4:
    return (unsupported(notAdmitted & "global name path is not the measured " &
      "four-element core::f64::<impl f64>::<NAME> or " &
      "core::f64::consts::<NAME> shape"), 0'u64)
  if calleeNameIdent(name.elems[0]) != "core" or
      calleeNameIdent(name.elems[1]) != "f64":
    return (unsupported(notAdmitted & "global name path is not under " &
      "core::f64"), 0'u64)
  let isConstsPath = calleeNameIdent(name.elems[2]) == "consts"
  if not isConstsPath and
      not isInherentF64ImplElem(name.elems[2], interns, interns.typeDecls):
    return (unsupported(notAdmitted & "global name path is not an inherent " &
      "impl f64 element or the consts module"), 0'u64)
  let constName = calleeNameIdent(name.elems[3])
  var known = false
  var bits = 0'u64
  if isConstsPath:
    (known, bits) = f64ConstsNamedBits(constName)
  else:
    (known, bits) = f64NamedConstBits(constName)
  if not known:
    if isConstsPath:
      return (unsupported(notAdmitted & "consts constant '" & constName &
        "' outside the closed v1.29 set (the 19 core::f64::consts f64 " &
        "constants only)"), 0'u64)
    return (unsupported(notAdmitted & "named constant '" & constName &
      "' outside the closed v1.24 set (INFINITY, NEG_INFINITY, NAN, MAX, " &
      "MIN, MIN_POSITIVE, EPSILON only)"), 0'u64)
  let (gtyE, gty) = decodeTypeRef(jField(gd, "ty"), interns, interns.typeDecls)
  if gtyE.err != rceNone or gty.kind != rtyFloat:
    return (unsupported(notAdmitted & "global type is not f64"), 0'u64)
  let valNode = jField(gd, "value")
  let v = jField(valNode, "Value")
  if valNode.isNil or valNode.kind != JObject or valNode.fields.len != 1 or
      v.isNil or v.kind != JArray or v.elems.len != 2 or
      v.elems[1].kind != JArray or v.elems[1].elems.len != 2:
    return (unsupported(notAdmitted & "global value is not a measured " &
      "Value[id, [init, ty]] pair"), 0'u64)
  let initNode = v.elems[1].elems[0]
  if soleKey(initNode) != "Call":
    return (unsupported(notAdmitted & "global initializer " &
      shapeName(initNode) & " (measured Call only)"), 0'u64)
  let callNode = jField(initNode, "Call")
  if callNode.isNil or callNode.kind != JArray or callNode.elems.len != 2:
    return (unsupported(notAdmitted & "global initializer Call payload " &
      "outside the measured [func, args] pair"), 0'u64)
  let args = callNode.elems[1]
  if args.isNil or args.kind != JArray or args.elems.len != 0:
    return (unsupported(notAdmitted & "global initializer Call with " &
      "arguments (measured zero-argument named constants only)"), 0'u64)
  let funcNode = callNode.elems[0]
  if funcNode.isNil or funcNode.kind != JObject:
    return (unsupported(notAdmitted & "global initializer callee " &
      shapeName(funcNode) & " is not an object"), 0'u64)
  if not isClosedEmptyGenerics(jField(funcNode, "generics")):
    return (unsupported(notAdmitted & "global initializer callee generics " &
      "outside the measured empty shape"), 0'u64)
  let calleeKind = jField(funcNode, "kind")
  if soleKey(calleeKind) != "Fun":
    return (unsupported(notAdmitted & "global initializer callee kind " &
      shapeName(calleeKind) & " is not Fun"), 0'u64)
  let fidx = jIdx(jField(calleeKind, "Fun"))
  if fidx < 0 or interns.funDecls.isNil or
      interns.funDecls.kind != JArray or fidx >= interns.funDecls.elems.len:
    return (malformed("malformed global initializer Fun index " & $fidx),
            0'u64)
  let initOk = if isConstsPath:
    isCoreF64ConstsInitCallee(interns, interns.funDecls.elems[fidx], constName)
  else:
    isCoreF64NamedConstInitCallee(interns, interns.funDecls.elems[fidx],
                                  constName)
  if not initOk:
    let wherePath = if isConstsPath: "core::f64::consts::"
                   else: "core::f64::<impl f64>::"
    return (unsupported(notAdmitted & "global initializer is not the opaque " &
      "zero-argument " & wherePath & constName & " function"), 0'u64)
  (okErr(), bits)

const ScalarConstNotAdmitted =
  "integer/bool constant operand outside the closed scalar-const grammar: "

func sameConstScalarType(a, b: RustType): bool {.raises: [].} =
  ## Exact closed scalar sort/width identity for const operand resolution.
  if a.kind != b.kind: return false
  case a.kind
  of rtyInt: a.widthBits == b.widthBits and a.signedness == b.signedness
  of rtyBool: true
  else: false

func scalarConstNamePathOk(name: JsonNode): tuple[ok: bool, reason: string] =
  ## Structured module const path [Ident..., Ident] or inherent-associated
  ## const path [Ident..., Impl{Ty InherentImplBlock}, Ident].
  if name.isNil or name.kind != JArray or name.elems.len < 2:
    return (false, "global name path is not a length>=2 array")
  let n = name.elems.len
  var implSeen = false
  for i in 0 ..< n:
    let elem = name.elems[i]
    if i == n - 1:
      if calleeNameIdent(elem).len == 0:
        return (false, "final global name-path element is not an Ident const name")
      continue
    if calleeNameIdent(elem).len > 0:
      continue
    if soleKey(elem) == "Impl" and not implSeen and i == n - 2:
      let implObj = jField(elem, "Impl")
      if soleKey(implObj) != "Ty":
        return (false, "associated const Impl element is not an inherent Ty block")
      let ty = jField(implObj, "Ty")
      if ty.isNil or ty.kind != JObject or
          jStr(jField(ty, "kind"), "") != "InherentImplBlock":
        return (false, "associated const Impl block kind is not InherentImplBlock")
      implSeen = true
      continue
    return (false, "global name path element is not an Ident or the " &
      "penultimate inherent Impl element")
  (true, "")

func isClosedEmptyGlobalGenerics(gen: JsonNode): bool =
  ## The measured empty-generics object of a global/initializer decl
  ## (regions/types/const_generics/trait_clauses/regions_outlive/
  ## types_outlive/trait_type_constraints, all empty).
  if gen.isNil or gen.kind != JObject: return false
  for k in ["regions", "types", "const_generics", "trait_clauses",
            "regions_outlive", "types_outlive", "trait_type_constraints"]:
    let arr = jField(gen, k)
    if arr.isNil or arr.kind != JArray or arr.elems.len != 0: return false
  true

func scalarConstGlobalHeader(gid: int; interns: LlbcInternTables):
    tuple[e: Err, gd: JsonNode, gty: RustType] =
  let badTy = rustU8Type()
  let gd = interns.globals.getOrDefault(gid)
  if gd.isNil:
    return (unsupported(ScalarConstNotAdmitted & "Global id " & $gid &
      " is not a translated.global_decls entry"), nil, badTy)
  if jStr(jField(gd, "global_kind"), "") != "NamedConst":
    return (unsupported(ScalarConstNotAdmitted & "global_kind " &
      shapeName(jField(gd, "global_kind")) &
      " (measured NamedConst only; static is not a const)"), nil, badTy)
  let srcNode = jField(gd, "src")
  if srcNode.isNil or srcNode.kind != JString or srcNode.str != "Normal":
    return (unsupported(ScalarConstNotAdmitted & "global src " &
      shapeName(srcNode) & " (measured Normal only)"), nil, badTy)
  if not isClosedEmptyGlobalGenerics(jField(gd, "generics")):
    return (unsupported(ScalarConstNotAdmitted & "global generics outside " &
      "the measured empty shape"), nil, badTy)
  let name = jField(jField(gd, "item_meta"), "name")
  let (npOk, npReason) = scalarConstNamePathOk(name)
  if not npOk:
    return (unsupported(ScalarConstNotAdmitted & npReason), nil, badTy)
  let (gtyE, gty) = decodeTypeRef(jField(gd, "ty"), interns, interns.typeDecls)
  if gtyE.err != rceNone:
    return (unsupported(ScalarConstNotAdmitted & "global type: " &
      gtyE.reason), nil, badTy)
  if gty.kind notin {rtyInt, rtyBool}:
    return (unsupported(ScalarConstNotAdmitted & "global type is not a " &
      "scalar integer/bool"), nil, badTy)
  (okErr(), gd, gty)

func scalarConstInitFun(gd: JsonNode; gid: int; gty: RustType;
                        interns: LlbcInternTables):
    tuple[e: Err, fd: JsonNode] =
  let valNode = jField(gd, "value")
  let v = jField(valNode, "Value")
  if valNode.isNil or valNode.kind != JObject or valNode.fields.len != 1 or
      v.isNil or v.kind != JArray or v.elems.len != 2 or
      v.elems[1].kind != JArray or v.elems[1].elems.len != 2:
    return (unsupported(ScalarConstNotAdmitted & "global value is not a " &
      "measured Value[id, [init, ty]] pair"), nil)
  let initNode = v.elems[1].elems[0]
  if soleKey(initNode) != "Call":
    return (unsupported(ScalarConstNotAdmitted & "global initializer " &
      shapeName(initNode) & " (measured Call only)"), nil)
  let callNode = jField(initNode, "Call")
  if callNode.isNil or callNode.kind != JArray or callNode.elems.len != 2:
    return (unsupported(ScalarConstNotAdmitted & "global initializer Call " &
      "payload outside the measured [func, args] pair"), nil)
  let args = callNode.elems[1]
  if args.isNil or args.kind != JArray or args.elems.len != 0:
    return (unsupported(ScalarConstNotAdmitted & "global initializer Call " &
      "with arguments (measured zero-argument constants only)"), nil)
  let funcNode = callNode.elems[0]
  if funcNode.isNil or funcNode.kind != JObject:
    return (unsupported(ScalarConstNotAdmitted & "global initializer callee " &
      shapeName(funcNode) & " is not an object"), nil)
  if not isClosedEmptyGenerics(jField(funcNode, "generics")):
    return (unsupported(ScalarConstNotAdmitted & "global initializer callee " &
      "generics outside the measured empty shape"), nil)
  let calleeKind = jField(funcNode, "kind")
  if soleKey(calleeKind) != "Fun":
    return (unsupported(ScalarConstNotAdmitted & "global initializer callee " &
      "kind " & shapeName(calleeKind) & " is not Fun"), nil)
  let fidx = jIdx(jField(calleeKind, "Fun"))
  if fidx < 0 or interns.funDecls.isNil or
      interns.funDecls.kind != JArray or fidx >= interns.funDecls.elems.len:
    return (malformed("malformed global initializer Fun index " & $fidx), nil)
  let fd = interns.funDecls.elems[fidx]
  let src = jField(fd, "src")
  if src.isNil or src.kind != JObject or soleKey(src) != "GlobalInitializer":
    return (unsupported(ScalarConstNotAdmitted & "initializer function src " &
      shapeName(src) & " is not GlobalInitializer"), nil)
  let gi = jField(src, "GlobalInitializer")
  if gi.isNil or gi.kind != JObject or jIdx(jField(gi, "id")) != gid:
    return (malformed("initializer GlobalInitializer id does not match " &
      "Global id " & $gid), nil)
  if not isClosedEmptyGenerics(jField(gi, "generics")):
    return (unsupported(ScalarConstNotAdmitted & "initializer " &
      "GlobalInitializer generics outside the measured empty shape"), nil)
  let sig = jField(fd, "signature")
  if sig.isNil or sig.kind != JObject:
    return (malformed("initializer function without a signature object"), nil)
  if isBool(jField(sig, "is_unsafe"), true) or
      jStr(jField(sig, "abi"), "") != "Rust" or
      isBool(jField(sig, "is_variadic"), true):
    return (unsupported(ScalarConstNotAdmitted & "initializer signature is " &
      "not safe non-variadic Rust ABI"), nil)
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray or inputs.elems.len != 0:
    return (unsupported(ScalarConstNotAdmitted & "initializer signature has " &
      "inputs (zero-argument constants only)"), nil)
  let (oe, outTy) = decodeTypeRef(jField(sig, "output"), interns,
                                  interns.typeDecls)
  if oe.err != rceNone:
    return (unsupported(ScalarConstNotAdmitted & "initializer output type: " &
      oe.reason), nil)
  if not sameConstScalarType(outTy, gty):
    return (unsupported(ScalarConstNotAdmitted & "initializer output type " &
      "does not match the global type"), nil)
  (okErr(), fd)

func decodeConstAssignRvalue(stmt: JsonNode; localIdx: int;
    expected: RustType; interns: LlbcInternTables):
    tuple[e: Err, rv: JsonNode] =
  let kind = jField(stmt, "kind")
  if soleKey(kind) != "Assign":
    return (unsupported(ScalarConstNotAdmitted & "const initializer " &
      "statement is not Assign"), nil)
  let a = jField(kind, "Assign")
  if a.isNil or a.kind != JArray or a.elems.len != 2:
    return (malformed("malformed const initializer Assign payload"), nil)
  let destKind = jField(a.elems[0], "kind")
  if soleKey(destKind) != "Local" or
      jIdx(jField(destKind, "Local")) != localIdx:
    return (unsupported(ScalarConstNotAdmitted & "const initializer Assign " &
      "destination is not Local " & $localIdx), nil)
  let (te, dty) = decodeTypeRef(jField(a.elems[0], "ty"), interns,
                                interns.typeDecls)
  if te.err != rceNone:
    return (unsupported(ScalarConstNotAdmitted & "const initializer Assign " &
      "type: " & te.reason), nil)
  if not sameConstScalarType(dty, expected):
    return (unsupported(ScalarConstNotAdmitted & "const initializer Assign " &
      "destination type does not match the global type"), nil)
  (okErr(), a.elems[1])

func decodeConstUseYes(rv: JsonNode): tuple[e: Err, operand: JsonNode] =
  if soleKey(rv) != "Use":
    return (unsupported(ScalarConstNotAdmitted & "const initializer rvalue " &
      shapeName(rv) & " is not Use"), nil)
  let p = jField(rv, "Use")
  if p.isNil or p.kind != JArray or p.elems.len != 2 or
      p.elems[1].kind != JString or p.elems[1].str != "Yes":
    return (malformed("malformed const initializer Use payload (expected " &
      "[operand, Yes])"), nil)
  (okErr(), p.elems[0])

func decodeConstAliasOperand(opNode: JsonNode; interns: LlbcInternTables):
    tuple[e: Err, gid: int, ty: RustType] =
  let badTy = rustU8Type()
  if soleKey(opNode) != "Copy":
    return (unsupported(ScalarConstNotAdmitted & "const initializer operand " &
      shapeName(opNode) & " is not Copy"), -1, badTy)
  let payload = jField(opNode, "Copy")
  let kindNode = jField(payload, "kind")
  let g = jField(kindNode, "Global")
  if g.isNil or g.kind != JObject:
    return (unsupported(ScalarConstNotAdmitted & "const alias operand kind " &
      shapeName(kindNode) & " is not Global"), -1, badTy)
  if not isClosedEmptyGenerics(jField(g, "generics")):
    return (unsupported(ScalarConstNotAdmitted & "const alias Global generics " &
      "outside the measured empty shape"), -1, badTy)
  let gid = jIdx(jField(g, "id"))
  if gid < 0:
    return (malformed("malformed const alias Global id " &
      shapeName(jField(g, "id"))), -1, badTy)
  let (te, ty) = decodeTypeRef(jField(payload, "ty"), interns,
                               interns.typeDecls)
  if te.err != rceNone:
    return (unsupported(ScalarConstNotAdmitted & "const alias operand type: " &
      te.reason), -1, badTy)
  (okErr(), gid, ty)

func isConstStorageStmt(stmt: JsonNode; key: string; idx: int): bool =
  let kind = jField(stmt, "kind")
  soleKey(kind) == key and jIdx(jField(kind, key)) == idx

func isConstReturnStmt(stmt: JsonNode): bool =
  let kind = jField(stmt, "kind")
  kind != nil and kind.kind == JString and kind.str == "Return"

func resolveScalarGlobalConst(gid: int; interns: LlbcInternTables;
                              depth: int): tuple[e: Err, op: RustOperand]

func evalScalarConstCastInit(stmts: JsonNode; gid: int; gty: RustType;
                             interns: LlbcInternTables; depth: int):
    tuple[e: Err, op: RustOperand] =
  let bad = RustOperand(kind: ropConstant, value: 0, ty: gty)
  if not isConstStorageStmt(stmts.elems[0], "StorageLive", 0) or
      not isConstStorageStmt(stmts.elems[1], "StorageLive", 1) or
      not isConstStorageStmt(stmts.elems[5], "StorageDead", 1) or
      not isConstReturnStmt(stmts.elems[6]):
    return (unsupported(ScalarConstNotAdmitted & "const initializer outside " &
      "the closed grammar (literal, const alias, or widening integer cast " &
      "only)"), bad)
  let rv2 = jField(stmts.elems[2], "kind")
  if soleKey(rv2) != "Assign":
    return (unsupported(ScalarConstNotAdmitted & "const cast initializer " &
      "statement is not Assign"), bad)
  let a2 = jField(rv2, "Assign")
  if a2.isNil or a2.kind != JArray or a2.elems.len != 2:
    return (malformed("malformed const cast initializer Assign payload"), bad)
  let uop = a2.elems[1]
  if soleKey(uop) != "UnaryOp":
    return (unsupported(ScalarConstNotAdmitted & "const cast initializer " &
      "rvalue is not UnaryOp"), bad)
  let up = jField(uop, "UnaryOp")
  if up.isNil or up.kind != JArray or up.elems.len != 2:
    return (malformed("malformed const cast UnaryOp payload"), bad)
  if soleKey(up.elems[0]) != "Cast":
    return (unsupported(ScalarConstNotAdmitted & "const cast initializer " &
      "UnaryOp is not Cast"), bad)
  let castPayload = jField(up.elems[0], "Cast")
  let scalars = jField(castPayload, "Scalar")
  if scalars.isNil or scalars.kind != JArray or scalars.elems.len != 2:
    return (malformed("malformed const cast Scalar pair"), bad)
  let (fe, fromTag) = decodeScalarTypeTag(scalars.elems[0])
  if fe.err != rceNone:
    return (unsupported(ScalarConstNotAdmitted & "const cast source: " &
      fe.reason), bad)
  let (te, toTag) = decodeScalarTypeTag(scalars.elems[1])
  if te.err != rceNone:
    return (unsupported(ScalarConstNotAdmitted & "const cast target: " &
      te.reason), bad)
  let fromTy = scalarTypeFromTag(fromTag)
  let toTy = scalarTypeFromTag(toTag)
  if fromTy.kind != rtyInt or toTy.kind != rtyInt or
      toTy.widthBits < fromTy.widthBits:
    return (unsupported(ScalarConstNotAdmitted & "const initializer cast " &
      "outside the closed grammar (unsigned widening only)"), bad)
  if not sameConstScalarType(toTy, gty):
    return (unsupported(ScalarConstNotAdmitted & "const initializer cast " &
      "target type does not match the global type"), bad)
  let (ae, rv2Checked) = decodeConstAssignRvalue(stmts.elems[2], 1, toTy,
                                                 interns)
  if ae.err != rceNone: return (ae, bad)
  discard rv2Checked
  let (g2e, gid2, opTy) = decodeConstAliasOperand(up.elems[1], interns)
  if g2e.err != rceNone: return (g2e, bad)
  if not sameConstScalarType(opTy, fromTy):
    return (unsupported(ScalarConstNotAdmitted & "const cast source operand " &
      "type does not match the cast source type"), bad)
  let (re, srcOp) = resolveScalarGlobalConst(gid2, interns, depth + 1)
  if re.err != rceNone: return (re, bad)
  if not sameConstScalarType(srcOp.ty, fromTy):
    return (unsupported(ScalarConstNotAdmitted & "const cast source value " &
      "type does not match the cast source type"), bad)
  let b3 = jField(stmts.elems[3], "kind")
  if soleKey(b3) != "Borrowck":
    return (unsupported(ScalarConstNotAdmitted & "const cast initializer " &
      "statement is not Borrowck SetType"), bad)
  let setTy = jField(jField(b3, "Borrowck"), "SetType")
  let place = jField(setTy, "place")
  let placeKind = jField(place, "kind")
  if soleKey(placeKind) != "Local" or
      jIdx(jField(placeKind, "Local")) != 1:
    return (unsupported(ScalarConstNotAdmitted & "const cast Borrowck place " &
      "is not Local 1"), bad)
  let (bte, bty) = decodeTypeRef(jField(setTy, "ty"), interns,
                                 interns.typeDecls)
  if bte.err != rceNone or not sameConstScalarType(bty, toTy):
    return (unsupported(ScalarConstNotAdmitted & "const cast Borrowck type " &
      "does not match the cast target type"), bad)
  let (a4e, rv4) = decodeConstAssignRvalue(stmts.elems[4], 0, gty, interns)
  if a4e.err != rceNone: return (a4e, bad)
  let (u4e, op4) = decodeConstUseYes(rv4)
  if u4e.err != rceNone: return (u4e, bad)
  if soleKey(op4) != "Copy":
    return (unsupported(ScalarConstNotAdmitted & "const cast result operand " &
      "is not Copy"), bad)
  let cp = jField(op4, "Copy")
  let cpk = jField(cp, "kind")
  if soleKey(cpk) != "Local" or jIdx(jField(cpk, "Local")) != 1:
    return (unsupported(ScalarConstNotAdmitted & "const cast result operand " &
      "is not Local 1"), bad)
  let (cte, cty) = decodeTypeRef(jField(cp, "ty"), interns, interns.typeDecls)
  if cte.err != rceNone or not sameConstScalarType(cty, toTy):
    return (unsupported(ScalarConstNotAdmitted & "const cast result operand " &
      "type does not match the cast target type"), bad)
  (okErr(), RustOperand(kind: ropConstant, value: srcOp.value,
                        valueU64: srcOp.valueU64, ty: toTy))

func evalScalarConstInit(fd: JsonNode; gid: int; gty: RustType;
                         interns: LlbcInternTables; depth: int):
    tuple[e: Err, op: RustOperand] =
  let bad = RustOperand(kind: ropConstant, value: 0, ty: gty)
  let bodyNode = jField(fd, "body")
  if soleKey(bodyNode) != "Structured":
    return (unsupported(ScalarConstNotAdmitted & "initializer body " &
      shapeName(bodyNode) & " is not Structured"), bad)
  let structured = jField(bodyNode, "Structured")
  let locals = jField(structured, "locals")
  if jIdx(jField(locals, "arg_count")) != 0:
    return (unsupported(ScalarConstNotAdmitted & "initializer has arguments"), bad)
  let stmts = jField(jField(structured, "body"), "statements")
  if stmts.isNil or stmts.kind != JArray:
    return (malformed("initializer body without a statements array"), bad)
  if stmts.elems.len == 7:
    return evalScalarConstCastInit(stmts, gid, gty, interns, depth)
  if stmts.elems.len != 3 or
      not isConstStorageStmt(stmts.elems[0], "StorageLive", 0) or
      not isConstReturnStmt(stmts.elems[2]):
    return (unsupported(ScalarConstNotAdmitted & "const initializer outside " &
      "the closed grammar (literal, const alias, or widening integer cast " &
      "only)"), bad)
  let (ae, rv) = decodeConstAssignRvalue(stmts.elems[1], 0, gty, interns)
  if ae.err != rceNone: return (ae, bad)
  let (ue, operand) = decodeConstUseYes(rv)
  if ue.err != rceNone: return (ue, bad)
  let key = soleKey(operand)
  if key == "Const":
    let (ce, op) = decodeConstOperand(jField(operand, "Const"), interns)
    if ce.err != rceNone: return (ce, bad)
    if not sameConstScalarType(op.ty, gty):
      return (unsupported(ScalarConstNotAdmitted & "const initializer " &
        "literal type does not match the global type"), bad)
    return (okErr(), op)
  if key == "Copy":
    let (ge, gid2, ty2) = decodeConstAliasOperand(operand, interns)
    if ge.err != rceNone: return (ge, bad)
    if not sameConstScalarType(ty2, gty):
      return (unsupported(ScalarConstNotAdmitted & "const alias operand type " &
        "does not match the global type"), bad)
    let (re, op) = resolveScalarGlobalConst(gid2, interns, depth + 1)
    if re.err != rceNone: return (re, bad)
    if not sameConstScalarType(op.ty, gty):
      return (unsupported(ScalarConstNotAdmitted & "const alias target type " &
        "does not match the global type"), bad)
    return (okErr(), op)
  (unsupported(ScalarConstNotAdmitted & "const initializer outside the " &
    "closed grammar (literal, const alias, or widening integer cast only)"), bad)

func resolveScalarGlobalConst(gid: int; interns: LlbcInternTables;
                              depth: int): tuple[e: Err, op: RustOperand] =
  let bad = RustOperand(kind: ropConstant, value: 0, ty: rustU8Type())
  if depth > 8:
    return (unsupported(ScalarConstNotAdmitted & "const initializer alias " &
      "chain exceeds the closed depth bound (8)"), bad)
  let (he, gd, gty) = scalarConstGlobalHeader(gid, interns)
  if he.err != rceNone: return (he, bad)
  let (fe, fd) = scalarConstInitFun(gd, gid, gty, interns)
  if fe.err != rceNone: return (fe, bad)
  evalScalarConstInit(fd, gid, gty, interns, depth)

func decodeGlobalFnOperand(key: string; opPayload: JsonNode;
                           interns: LlbcInternTables):
    tuple[e: Err, o: RustOperand] =
  ## Global constant operand decoding. The existing v1.24/v1.29 named f64
  ## associated/module constants keep their exact path and diagnostics; a
  ## declared closed scalar integer/bool NamedConst (issue #1736) resolves
  ## through the closed scalar-const grammar instead of being reported as an
  ## f64 constant. Only Copy is admitted (the measured spelling); Move of a
  ## Global stays fail-closed.
  let bad = RustOperand(kind: ropCopy, place: "")
  if key != "Copy":
    return (unsupported("global constant operand via '" & key &
      "' outside the closed grammar (measured Copy only)"), bad)
  let kindNode = jField(opPayload, "kind")
  let g = jField(kindNode, "Global")
  if g.isNil or g.kind != JObject:
    return (unsupported("global constant operand place kind " &
      shapeName(kindNode) & " (measured Global only)"), bad)
  if not isClosedEmptyGenerics(jField(g, "generics")):
    return (unsupported("global constant operand Global generics outside " &
      "the measured empty shape"), bad)
  let gid = jIdx(jField(g, "id"))
  if gid < 0:
    return (malformed("malformed Global id " & shapeName(jField(g, "id"))),
            bad)
  let gd = interns.globals.getOrDefault(gid)
  if gd.isNil:
    return (unsupported("global constant operand: Global id " & $gid &
      " is not a translated.global_decls entry"), bad)
  let (gtyE, gty) = decodeTypeRef(jField(gd, "ty"), interns, interns.typeDecls)
  if gtyE.err == rceNone and gty.kind == rtyFloat:
    let (ge, bits) = resolveNamedF64GlobalConst(opPayload, interns)
    if ge.err != rceNone: return (ge, bad)
    let tyRef = jField(opPayload, "ty")
    if tyRef.isNil or tyRef.kind != JObject:
      return (malformed("named f64 constant operand without a type annotation"),
              bad)
    let (te, ty) = decodeTypeRef(tyRef, interns, interns.typeDecls)
    if te.err != rceNone: return (malformed("named f64 constant operand type: " &
      te.reason), bad)
    if ty.kind != rtyFloat:
      return (unsupported("named f64 constant operand type is not f64"), bad)
    if bits >= u64DomainLow:
      return (okErr(), RustOperand(kind: ropConstant, valueU64: bits, ty: ty))
    return (okErr(), RustOperand(kind: ropConstant, value: cast[int64](bits),
                                 ty: ty))
  if gtyE.err != rceNone:
    return (unsupported(ScalarConstNotAdmitted & "declared global type: " &
      gtyE.reason), bad)
  if gty.kind notin {rtyInt, rtyBool}:
    return (unsupported(ScalarConstNotAdmitted & "global type is not a " &
      "scalar integer/bool"), bad)
  let tyRef = jField(opPayload, "ty")
  if tyRef.isNil or tyRef.kind != JObject:
    return (malformed("integer/bool constant operand without a type " &
      "annotation"), bad)
  let (te, oty) = decodeTypeRef(tyRef, interns, interns.typeDecls)
  if te.err != rceNone:
    return (malformed("integer/bool constant operand type: " & te.reason), bad)
  if not sameConstScalarType(oty, gty):
    return (unsupported(ScalarConstNotAdmitted & "operand type does not " &
      "match the declared global type"), bad)
  let (re, op) = resolveScalarGlobalConst(gid, interns, 0)
  if re.err != rceNone: return (re, bad)
  if not sameConstScalarType(op.ty, gty):
    return (unsupported(ScalarConstNotAdmitted & "resolved type does not " &
      "match the declared global type"), bad)
  (okErr(), op)

func decodeOperand(op: JsonNode; localNames: Table[int, string];
                   interns: LlbcInternTables): tuple[e: Err, o: RustOperand] =
  ## Copy / Move (plain Local) / Const operands ONLY, plus (v1.24, issue
  ## #984) the measured Copy of a Global named f64 associated constant.
  let bad = RustOperand(kind: ropCopy, place: "")
  if op.isNil or op.kind != JObject or op.fields.len != 1:
    return (malformed("malformed operand " & shapeName(op)), bad)
  let key = soleKey(op)
  let operandPayload = jField(op, key)
  case key
  of "Copy", "Move":
    let kindNode = jField(operandPayload, "kind")
    if kindNode.isNil or kindNode.kind != JObject or
        not kindNode.fields.hasKey("Global"):
      let (e, name) = plainPlace(operandPayload, localNames)
      if e.err != rceNone: return (e, bad)
      if key == "Copy":
        return (okErr(), RustOperand(kind: ropCopy, place: name))
      return (okErr(), RustOperand(kind: ropMove, place: name))
    let (ge, go) = decodeGlobalFnOperand(key, operandPayload, interns)
    return (ge, go)
  of "Const", "Constant":
    let (ce, co) = decodeConstOperand(operandPayload, interns)
    return (ce, co)
  else:
    return (unsupported("operand kind '" & key &
      "' outside the closed v1 grammar (Copy/Move/Const only)"), bad)

# ---------------------------------------------------------------------------
# function-level decoding
# ---------------------------------------------------------------------------

func traitImplNominalPaths(implElem: JsonNode; ctx: LlbcDeclCtx):
    tuple[e: Err, ownerPath, traitPath: string]

func decodeImplNamePathElement(elem: JsonNode; i, n: int;
    ctx: LlbcDeclCtx): Err =
  ## Validate ONE Impl name-path element for extraction. The inherent form
  ## requires the measured InherentImplBlock Ty object; the trait form
  ## ({Impl: {Trait: index}}, issue #983) must sit at the penultimate
  ## position and pass the same trait-impl admission as the structured-name
  ## filter (traitImplNominalPaths) so extraction cannot bypass it.
  if i == n - 1:
    return malformed("name path ending with an Impl element (no method name)")
  let implObj = jField(elem, "Impl")
  let implTag = soleKey(implObj)
  if implTag == "Ty":
    let ty = jField(implObj, "Ty")
    if ty.isNil or ty.kind != JObject:
      return malformed("Impl path element without a Ty object")
    let implKind = jStr(jField(ty, "kind"), "")
    if implKind != "InherentImplBlock":
      return unsupported("impl block kind '" & implKind &
        "' outside the closed v1 grammar (InherentImplBlock only)")
    return okErr()
  if implTag == "Trait":
    if jIdx(jField(implObj, "Trait")) < 0:
      return malformed("malformed Trait index in the Impl path element")
    if i != n - 2:
      return malformed("trait Impl name-path element is not at the measured " &
        "penultimate position")
    let (ie, _, _) = traitImplNominalPaths(elem, ctx)
    return ie
  unsupported("name path element Impl " & shapeName(implObj) &
    " outside the closed v1 grammar")

func decodeInstantiatedNameElement(elem: JsonNode; i, n: int;
    interns: LlbcInternTables; typeDecls: JsonNode):
    tuple[e: Err, arguments: seq[RustType]] =
  ## v1.95 (issue #983): a monomorphized `Instantiated` path element (the
  ## measured charon 0.1.281 `--monomorphize` shape appended AFTER the
  ## function name: `[Ident module, Ident fn, Instantiated{params, skip_binder,
  ## kind}]`). Admitted shape only:
  ##   - the element sits at the LAST position (the instantiation belongs to
  ##     the named function; a non-final or repeated element fails closed);
  ##   - kind is "Other" (the measured `crate` instantiation kind);
  ##   - params carries EMPTY regions/types/const_generics/trait_clauses arrays
  ##     (no remaining generic parameters on the instantiated decl);
  ##   - skip_binder carries EMPTY regions/const_generics/trait_refs arrays and
  ##     a non-empty `types` array (the closed type arguments), each resolved
  ##     through the closed signature type decoder (decodeTypeRef);
  ## everything else fails closed with a named reason.
  if i != n - 1:
    return (unsupported("name path element Instantiated is not the last " &
      "element (a non-final instantiation is outside the closed v1 " &
      "monomorphized grammar)"), @[])
  let inst = jField(elem, "Instantiated")
  if inst.isNil or inst.kind != JObject:
    return (malformed("malformed Instantiated path element"), @[])
  let kindNode = jField(inst, "kind")
  if kindNode.isNil or kindNode.kind != JString or kindNode.str != "Other":
    return (unsupported("Instantiated element kind " & shapeName(kindNode) &
      " outside the closed v1 monomorphized grammar (Other only)"), @[])
  let params = jField(inst, "params")
  if params.isNil or params.kind != JObject:
    return (malformed("Instantiated element without params object"), @[])
  for k in ["regions", "types", "const_generics", "trait_clauses"]:
    let arr = jField(params, k)
    if arr.isNil or arr.kind != JArray:
      return (malformed("Instantiated params '" & k & "' is not an array"), @[])
    if arr.elems.len > 0:
      return (unsupported("Instantiated element with non-empty params '" & k &
        "' outside the closed v1 monomorphized grammar (an instantiated decl " &
        "is monomorphic)"), @[])
  let binder = jField(inst, "skip_binder")
  if binder.isNil or binder.kind != JObject:
    return (malformed("Instantiated element without skip_binder object"), @[])
  for k in ["regions", "const_generics", "trait_refs"]:
    let arr = jField(binder, k)
    if arr.isNil or arr.kind != JArray:
      return (malformed("Instantiated skip_binder '" & k &
        "' is not an array"), @[])
    if arr.elems.len > 0:
      return (unsupported("Instantiated element with non-empty " & k &
        " outside the closed v1 monomorphized grammar (type parameters only)"),
        @[])
  let tys = jField(binder, "types")
  if tys.isNil or tys.kind != JArray:
    return (malformed("Instantiated skip_binder 'types' is not an array"), @[])
  if tys.elems.len == 0:
    return (malformed("Instantiated element with no type arguments"), @[])
  var outTypes: seq[RustType] = @[]
  for tref in tys.elems:
    let (te, ty) = decodeTypeRef(tref, interns, typeDecls)
    if te.err != rceNone:
      return ((te.err, "Instantiated type argument: " & te.reason), @[])
    if not isSupportedRustType(ty):
      return (unsupported("Instantiated type argument outside the closed v1 " &
        "type set"), @[])
    outTypes.add(ty)
  (okErr(), outTypes)

func rustTypeSpelling(t: RustType): string {.raises: [].} =
  ## v1.95 (issue #983): the documented spelling of a closed canonical type
  ## used inside a monomorphized callee key (`<module>::<fn>::<T1, T2>`):
  ## `u8`/`u32`/`u64`, `bool`, `f64`, and the opaque handle tag verbatim
  ## (`&T` / `&mut T` / nominal ADT tag). Array tags are diagnostic spellings
  ## only; v2.24 rejects array type arguments before call-key construction.
  ## "" for an unsupported type.
  if not isSupportedRustType(t):
    return ""
  case t.kind
  of rtyInt: "u" & $t.widthBits
  of rtyBool: "bool"
  of rtyFloat: "f64"
  of rtyRef, rtyAdt, rtyArray: t.typeTag

func instantiatedArgumentsKey(args: seq[RustType]): string =
  var parts: seq[string] = @[]
  for ty in args:
    parts.add(rustTypeSpelling(ty))
  parts.join(", ")

func decodeNamePath(name: JsonNode; ctx: LlbcDeclCtx):
    tuple[e: Err, modulePath, funcName: string] =
  ## item_meta.name: [{Ident: [seg, disambiguator}, ...] with at most ONE
  ## Impl element: either the inherent form
  ## {Impl: {Ty: {kind: "InherentImplBlock", ...}}} or the trait form
  ## {Impl: {Trait: <trait_impls index>}} (issue #983; validated against
  ## the trait tables). The LAST segment is the function name; the Ident
  ## segments BEFORE it joined with `::` are the module path (for an impl
  ## method: the impl block's own module - the canonical records the
  ## DECL's measured module and method names; the owner participates in the
  ## STRUCTURED match key only, see llbcFunDeclNamePaths). A non-
  ## InherentImplBlock Ty kind, more than one Impl element, an Impl element
  ## as the LAST element (no method name), and any other path element
  ## (Builtin, ...) -> unsupported. v1.95 (issue #983): ONE `Instantiated`
  ## element at the LAST position (the measured charon `--monomorphize`
  ## shape on an all-Ident free-function path) is validated
  ## (decodeInstantiatedNameElement); the canonical modulePath/funcName stay
  ## the measured Ident segments (the instantiation rides the STRUCTURED
  ## match key only, see funDeclStructuredName).
  if name.isNil or name.kind != JArray or name.elems.len < 2:
    return (malformed("item_meta.name must be an Ident path of length >= 2"),
            "", "")
  var segs: seq[string] = @[]
  var implCount = 0
  var instSeen = false
  for i in 0 ..< name.elems.len:
    let elem = name.elems[i]
    let key = soleKey(elem)
    if key == "Instantiated":
      if instSeen:
        return (unsupported("name path with more than one Instantiated " &
          "element outside the closed v1 monomorphized grammar"), "", "")
      if implCount > 0:
        return (unsupported("name path with both Impl and Instantiated " &
          "elements outside the closed v1 monomorphized grammar (free " &
          "function instantiations only)"), "", "")
      let (ie2, _) = decodeInstantiatedNameElement(elem, i, name.elems.len,
        ctx.interns, ctx.typeDecls)
      if ie2.err != rceNone:
        return (ie2, "", "")
      instSeen = true
      continue
    if key == "Impl":
      if instSeen:
        return (unsupported("name path with both Impl and Instantiated " &
          "elements outside the closed v1 monomorphized grammar (free " &
          "function instantiations only)"), "", "")
      inc implCount
      if implCount > 1:
        return (unsupported("name path with more than one Impl element " &
          "outside the closed v1 grammar (a single impl block only)"),
          "", "")
      let ie = decodeImplNamePathElement(elem, i, name.elems.len, ctx)
      if ie.err != rceNone:
        return (ie, "", "")
      continue
    if key != "Ident":
      return (unsupported("name path element " & shapeName(elem) &
        " outside the closed v1 grammar (Ident paths with at most one " &
        "impl block)"), "", "")
    if instSeen:
      return (malformed("name path element after an Instantiated element"), "",
              "")
    let ident = jField(elem, "Ident")
    if ident.kind != JArray or ident.elems.len != 2 or
        ident.elems[0].kind != JString or ident.elems[0].str.len == 0:
      return (malformed("malformed Ident path element"), "", "")
    segs.add(ident.elems[0].str)
  if segs.len < 2:
    return (malformed("item_meta.name must carry a module segment and a " &
      "function name"), "", "")
  (okErr(), segs[0 ..< segs.len - 1].join("::"), segs[segs.len - 1])

# ---------------------------------------------------------------------------
# structured names (Q11) — the ADDRESSABLE identity of a fun_decl
# ---------------------------------------------------------------------------

# (issue #219) The CLOSED skip-reason vocabulary of the structured-name
# filter: WHICH filter fired, named for the observable coverage line
# (`llbcFunDeclCoverage` → the lane log). Labels only — the filters, the
# addressable set and the report schema are unchanged; the documented scope
# limit (docs/spec/rust_certified_subset.md §1 "honest limits") stands.
const
  LlbcSkipNoNamePath = "no-name-path"
    ## item_meta.name absent/empty — `funDeclStructuredName` entry guard.
  LlbcSkipNonIdentElement = "non-ident-element"
    ## malformed Ident element or a non-Ident path element (Builtin, …).
  LlbcSkipImplNotPenultimate = "impl-not-penultimate"
    ## Impl element not at the measured penultimate position (or repeated).
  LlbcSkipImplOwnerUnaddressable = "impl-owner-unaddressable"
    ## owner/trait resolution returned rceUnsupportedGrammar: scalar/primitive
    ## owners (no nominal path) and trait impl shapes outside the monomorphic
    ## Self-only nominal slice (generic impl blocks, extra trait type/const/
    ## region arguments, negative impls, non-Adt Self - issue #983). The
    ## documented UNADDRESSABLE classes (Q11).
  LlbcSkipImplOwnerMalformed = "impl-owner-malformed"
    ## owner/trait resolution returned rceMalformed: broken document shapes
    ## (unresolved owner type id, bad Adt id, def_id pin violation, missing
    ## trait tables, ...).
  LlbcSkipEmptyNameParts = "empty-name-parts"
    ## no Ident segment survived the walk (a name path of Impl elements only).
  LlbcSkipNoLastSegment = "no-last-segment"
    ## addressable by structured name but no bare last segment: unreachable
    ## while the filter is `ok` on a trailing Ident; tallied so the ledger
    ## stays exhaustive if that invariant ever changes.
  LlbcSkipInstantiatedUnaddressable = "instantiated-unaddressable"
    ## v1.95 (issue #983): an `Instantiated` name-path element outside the
    ## admitted monomorphized slice (charon `--monomorphize`): non-final
    ## element, repeated / combined with Impl, kind other than Other, non-empty
    ## params or non-type skip_binder arguments, unsupported type argument.
    ## The documented UNADDRESSABLE classes (Q11).
  LlbcSkipInstantiatedMalformed = "instantiated-malformed"
    ## v1.95 (issue #983): an `Instantiated` element with a broken document
    ## shape (missing params / skip_binder objects or arrays, no type
    ## arguments, a path element after it).

  LlbcSkipReasons: array[9, string] = [
    LlbcSkipNoNamePath, LlbcSkipNonIdentElement, LlbcSkipImplNotPenultimate,
    LlbcSkipImplOwnerUnaddressable, LlbcSkipImplOwnerMalformed,
    LlbcSkipEmptyNameParts, LlbcSkipNoLastSegment,
    LlbcSkipInstantiatedUnaddressable, LlbcSkipInstantiatedMalformed]

func decodeNominalPath(name: JsonNode; what: string):
    tuple[e: Err, path: string] =
  ## A NOMINAL item path (type_decls / trait_decls item_meta.name): every
  ## segment must be an Ident [non-empty string, disambiguator] (no Impl,
  ## Builtin, ... elements) and the path must carry at least two segments
  ## (crate/module prefix + item name).
  if name.isNil or name.kind != JArray or name.elems.len == 0:
    return (malformed(what & " name must be a non-empty path"), "")
  var segs: seq[string] = @[]
  for elem in name.elems:
    if soleKey(elem) != "Ident":
      return (unsupported(what & " name element " & shapeName(elem) &
        " outside the closed v1 nominal path grammar (Ident-only paths)"), "")
    let ident = jField(elem, "Ident")
    if ident.isNil or ident.kind != JArray or ident.elems.len != 2 or
        ident.elems[0].isNil or ident.elems[0].kind != JString or
        ident.elems[0].str.len == 0:
      return (malformed("malformed Ident segment in " & what & " name"), "")
    segs.add(ident.elems[0].str)
  if segs.len < 2:
    return (malformed(what & " name must be an Ident path of length >= 2"), "")
  (okErr(), segs.join("::"))

func adtNominalPath(payload: JsonNode; ctx: LlbcDeclCtx; what: string):
    tuple[e: Err, ownerPath: string] =
  ## The nominal path of an Adt type payload: payload.Adt.id indexes
  ## type_decls (cross-checked: def_id == array index, measured on every
  ## document) and the entry's item_meta.name is the nominal Ident path.
  ## A non-Adt payload (primitive/scalar/etc.) has no nominal path ->
  ## unsupported (unaddressable, fail-closed).
  let adt = jField(payload, "Adt")
  if adt.isNil or adt.kind != JObject:
    return (unsupported(what & " type payload " & shapeName(payload) &
      " is not an Adt (primitive/scalar owners have no nominal path - " &
      "unaddressable, fail-closed)"), "")
  let adtId = jIdx(jField(adt, "id"))
  if adtId < 0:
    return (malformed("malformed Adt id in the " & what & " type"), "")
  let tds = ctx.typeDecls
  if tds.isNil or tds.kind != JArray or adtId >= tds.elems.len:
    return (malformed(what & " Adt id " & $adtId &
      " outside the type_decls range"), "")
  let td = tds.elems[adtId]
  if td.isNil or td.kind != JObject:
    return (malformed("type_decls[" & $adtId & "] is not an object"), "")
  let defId = jIdx(jField(td, "def_id"))
  if defId >= 0 and defId != adtId:
    return (malformed("type_decls[" & $adtId & "] carries def_id " & $defId &
      " != its array index (Q11 pin violated)"), "")
  let (oe, ownerPath) =
      decodeNominalPath(jField(jField(td, "item_meta"), "name"), "Adt")
  if oe.err != rceNone:
    return (oe, "")
  (okErr(), ownerPath)

func implOwnerNominalPath(implElem: JsonNode; ctx: LlbcDeclCtx):
    tuple[e: Err, ownerPath: string] =
  ## (Q11) The inherent-impl block's OWNER type as a nominal path: the
  ## Impl element's Ty.skip_binder type reference resolves through the SAME
  ## type intern table as signature types ({"Deduplicated": vid} → the
  ## table's {"Value": [vid, payload]} definition), the payload must be an
  ## Adt, and type_decls[Adt.id].item_meta.name (cross-checked: def_id ==
  ## array index, measured on every document) is the owner's Ident path.
  ## A primitive/scalar owner has no nominal path → unsupported
  ## (unaddressable — never invented as "<impl u8>" or similar).
  let impl = jField(implElem, "Impl")
  let ty = jField(impl, "Ty")
  if ty.isNil or ty.kind != JObject:
    return (malformed("Impl path element without a Ty object"), "")
  let implKind = jStr(jField(ty, "kind"), "")
  if implKind != "InherentImplBlock":
    return (unsupported("impl block kind '" & implKind &
      "' outside the closed v1 grammar (InherentImplBlock only)"), "")
  let sb = jField(ty, "skip_binder")
  var payload: JsonNode = nil
  if not sb.isNil and sb.kind == JObject and sb.fields.len == 1:
    if sb.fields.hasKey("Deduplicated"):
      let vid = jIdx(jField(sb, "Deduplicated"))
      if vid < 0:
        return (malformed("malformed Deduplicated owner type id"), "")
      payload = ctx.ownerTypes.getOrDefault(vid)
      if payload.isNil:
        return (malformed("unresolved impl-owner type id " & $vid &
          " (no item_names definition — Q11)"), "")
    elif sb.fields.hasKey("Value"):
      let v = jField(sb, "Value")
      if not v.isNil and v.kind == JArray and v.elems.len == 2:
        payload = v.elems[1]
  if payload.isNil or payload.kind != JObject:
    return (unsupported("impl owner type reference shape " & shapeName(sb) &
      " (a Deduplicated/Value type reference is required)"), "")
  adtNominalPath(payload, ctx, "impl owner")

func traitImplEntry(implElem: JsonNode; ctx: LlbcDeclCtx):
    tuple[e: Err, ti: int, te: JsonNode] =
  ## Resolve ONE {Impl: {Trait: i}} element to its pinned trait_impls entry:
  ## i in range, entry object with def_id pinned to i, non-negative impl.
  let impl = jField(implElem, "Impl")
  let ti = jIdx(jField(impl, "Trait"))
  if ti < 0:
    return (malformed("malformed Trait index in the Impl path element"), -1, nil)
  let impls = ctx.traitImpls
  if impls.isNil or impls.kind != JArray or ti >= impls.elems.len:
    return (malformed("trait impl index " & $ti &
      " outside the trait_impls range"), -1, nil)
  let te = impls.elems[ti]
  if te.isNil or te.kind != JObject:
    return (malformed("trait_impls[" & $ti & "] is not an object"), -1, nil)
  let defId = jIdx(jField(te, "def_id"))
  if defId >= 0 and defId != ti:
    return (malformed("trait_impls[" & $ti & "] carries def_id " & $defId &
      " != its array index (trait impl pin violated)"), -1, nil)
  let negative = jField(te, "is_negative")
  if not negative.isNil:
    if negative.kind != JBool:
      return (malformed("trait_impls[" & $ti &
        "].is_negative is not a bool"), -1, nil)
    if negative.bval:
      return (unsupported("negative trait impl outside the closed v1 grammar " &
        "(no nominal owner/trait pair)"), -1, nil)
  (okErr(), ti, te)

func traitDeclNominalPath(te: JsonNode; ti: int; ctx: LlbcDeclCtx):
    tuple[e: Err, traitPath: string] =
  ## The nominal trait path of a trait_impls entry: impl_trait.id indexes
  ## trait_decls (def_id pinned), whose item_meta.name is a nominal Ident path.
  let it = jField(te, "impl_trait")
  if it.isNil or it.kind != JObject:
    return (malformed("trait_impls[" & $ti & "] without an impl_trait object"),
            "")
  let traitId = jIdx(jField(it, "id"))
  if traitId < 0:
    return (malformed("malformed trait decl id in trait_impls[" & $ti & "]"),
            "")
  let decls = ctx.traitDecls
  if decls.isNil or decls.kind != JArray or traitId >= decls.elems.len:
    return (malformed("trait decl id " & $traitId &
      " outside the trait_decls range"), "")
  let td = decls.elems[traitId]
  if td.isNil or td.kind != JObject:
    return (malformed("trait_decls[" & $traitId & "] is not an object"), "")
  let tdDefId = jIdx(jField(td, "def_id"))
  if tdDefId >= 0 and tdDefId != traitId:
    return (malformed("trait_decls[" & $traitId & "] carries def_id " &
      $tdDefId & " != its array index (trait decl pin violated)"), "")
  let (tre, traitPath) =
      decodeNominalPath(jField(jField(td, "item_meta"), "name"), "trait decl")
  if tre.err != rceNone:
    return (tre, "")
  (okErr(), traitPath)

func implBlockGenericShapes(te: JsonNode; ti: int): Err =
  ## The impl block's own generics must be monomorphic (anonymous lifetime
  ## regions only, the same rule as requireMonomorphic).
  let implGenerics = jField(te, "generics")
  if implGenerics.isNil:
    return okErr()
  if implGenerics.kind != JObject:
    return malformed("trait_impls[" & $ti & "].generics is not an object")
  for k, v in implGenerics.fields:
    if v.kind != JArray:
      return malformed("trait_impls[" & $ti & "].generics entry '" & k &
        "' is not an array")
    if v.elems.len == 0:
      continue
    if k != "regions":
      return unsupported("trait impl block generic parameter '" & k &
        "' outside the closed v1 grammar (monomorphic impl blocks only)")
    for r in v.elems:
      let name = jField(r, "name")
      if not name.isNil and name.kind != JNull:
        return unsupported("named lifetime parameter on a trait impl block " &
          "outside the closed v1 grammar (anonymous regions only)")
  okErr()

func traitRefSelfRef(te: JsonNode; ti: int):
    tuple[e: Err, selfRef: JsonNode] =
  ## The Self type reference of the trait impl's SELF-ONLY trait reference:
  ## impl_trait.generics.types has exactly one entry and every other
  ## trait-ref generics entry (regions/const_generics/trait_refs) is empty.
  let it = jField(te, "impl_trait")
  if it.isNil or it.kind != JObject:
    return (malformed("trait_impls[" & $ti & "] without an impl_trait object"),
            nil)
  let itGenerics = jField(it, "generics")
  if itGenerics.isNil or itGenerics.kind != JObject:
    return (malformed("trait_impls[" & $ti & "].impl_trait without generics"),
            nil)
  let traitTypes = jField(itGenerics, "types")
  if traitTypes.isNil or traitTypes.kind != JArray:
    return (malformed("trait_impls[" & $ti & "].impl_trait.generics.types " &
      "is not an array"), nil)
  if traitTypes.elems.len != 1:
    return (unsupported("trait impl with " & $traitTypes.elems.len &
      " trait type arguments outside the closed v1 grammar (Self-only trait " &
      "references only)"), nil)
  for extraKey, extra in itGenerics.fields:
    if extra.kind != JArray:
      return (malformed("trait_impls[" & $ti & "].impl_trait.generics entry '" &
        extraKey & "' is not an array"), nil)
    if extraKey != "types" and extra.elems.len > 0:
      return (unsupported("trait impl reference with " & extraKey &
        " outside the closed v1 grammar (Self-only trait references only)"),
        nil)
  (okErr(), traitTypes.elems[0])

func resolveTraitSelfPayload(selfRef: JsonNode; ti: int; ctx: LlbcDeclCtx):
    tuple[e: Err, payload: JsonNode] =
  ## Resolve the Self type reference: {"Deduplicated": vid} through the
  ## item_names owner map first (Q11) and the translated type interns as
  ## fallback (trait-only documents may omit the owner type from item_names);
  ## {"Value": [id, payload]} inline. Anything else -> unsupported.
  var payload: JsonNode = nil
  if selfRef.kind == JObject and selfRef.fields.len == 1:
    if selfRef.fields.hasKey("Deduplicated"):
      let vid = jIdx(jField(selfRef, "Deduplicated"))
      if vid < 0:
        return (malformed("malformed Deduplicated Self type id in trait_" &
          "impls[" & $ti & "]"), nil)
      payload = ctx.ownerTypes.getOrDefault(vid)
      if payload.isNil:
        payload = ctx.interns.types.getOrDefault(vid)
      if payload.isNil:
        return (malformed("unresolved trait impl Self type id " & $vid &
          " (no owner-map or translated type definition)"), nil)
    elif selfRef.fields.hasKey("Value"):
      let v = jField(selfRef, "Value")
      if v.kind == JArray and v.elems.len == 2:
        payload = v.elems[1]
  if payload.isNil or payload.kind != JObject:
    return (unsupported("trait impl Self type reference shape " &
      shapeName(selfRef) & " (a Deduplicated/Value type reference is " &
      "required)"), nil)
  (okErr(), payload)

func traitImplNominalPaths(implElem: JsonNode; ctx: LlbcDeclCtx):
    tuple[e: Err, ownerPath, traitPath: string] =
  ## (issue #983) The trait-impl block's OWNER and TRAIT nominal paths from
  ## a {Impl: {Trait: i}} name-path element. The monomorphic Self-only slice
  ## admitted here: traitImplEntry (pinned, non-negative), traitDeclNominalPath
  ## (pinned nominal trait path), implBlockGenericShapes (monomorphic impl
  ## block), traitRefSelfRef (Self-only trait ref), then Self resolution
  ## (owner map -> general interns -> inline Value) to an Adt nominal path.
  ## Every other shape -> unsupported (unaddressable, fail-closed) or malformed
  ## for broken document shapes.
  let (ee, ti, te) = traitImplEntry(implElem, ctx)
  if ee.err != rceNone:
    return (ee, "", "")
  let (tre, traitPath) = traitDeclNominalPath(te, ti, ctx)
  if tre.err != rceNone:
    return (tre, "", "")
  let igErr = implBlockGenericShapes(te, ti)
  if igErr.err != rceNone:
    return (igErr, "", "")
  let (sre, selfRef) = traitRefSelfRef(te, ti)
  if sre.err != rceNone:
    return (sre, "", "")
  let (pre, payload) = resolveTraitSelfPayload(selfRef, ti, ctx)
  if pre.err != rceNone:
    return (pre, "", "")
  let (ade, ownerPath) = adtNominalPath(payload, ctx, "trait impl Self")
  if ade.err != rceNone:
    return (ade, "", "")
  (okErr(), ownerPath, traitPath)

func implStructuredPaths(elem: JsonNode; ctx: LlbcDeclCtx):
    tuple[e: Err, ownerPath, traitPath: string] =
  ## Resolve an Impl name-path element to its structured owner (and trait)
  ## nominal paths: the inherent Ty form carries no traitPath, the trait form
  ## {Impl: {Trait: i}} does. Any other Impl object shape is malformed.
  let implObj = jField(elem, "Impl")
  let tag = soleKey(implObj)
  if tag == "Ty":
    let (oe, owner) = implOwnerNominalPath(elem, ctx)
    return (oe, owner, "")
  if tag == "Trait":
    return traitImplNominalPaths(elem, ctx)
  (malformed("Impl path element without a Ty or Trait object"), "", "")

func funDeclStructuredName(ctx: LlbcDeclCtx; fd: JsonNode):
    tuple[ok: bool, fullName, implSpelling, skipReason: string] =
  ## (Q11/DEBT#510/#983) The decl's structured match keys: `fullName` is
  ## the addressable name `llbcFunDeclNamePaths` exposes and
  ## `llbcFunctionToCanonical` binds exactly:
  ##   - an all-Ident path: segments joined with "::" (the free-function
  ##     full name, unchanged);
  ##   - ONE inherent Impl element at the PENULTIMATE position (the
  ##     measured shape): the owner's nominal Adt path + "::" + method name
  ##     (Rust's one-definition rule makes (owner, method) unique per
  ##     crate), PLUS the documented `<impl>` spelling alias
  ##     `<Ident prefix>::<impl>::<method>` (issue #977) for callers that
  ##     address the inherent impl block directly;
  ##   - ONE trait Impl element ({Impl: {Trait: i}}, issue #983) at the
  ##     PENULTIMATE position: the owner's nominal Adt path + "::" + the
  ##     trait's nominal path + "::" + method name. No `<impl>` alias is
  ##     exposed for trait impls (the alias remains inherent-only); trait
  ##     impls outside the monomorphic Self-only nominal slice stay
  ##     unaddressable (skip ledger) and extraction rejects them.
  ##   - v1.95 (issue #983): an all-Ident free-function path followed by ONE
  ##     `Instantiated` element at the LAST position (the measured charon
  ##     `--monomorphize` shape): `<module>::<fn>::<T1, T2>` where the type
  ##     arguments are spelled through rustTypeSpelling. The element is
  ##     validated by decodeInstantiatedNameElement; any other Instantiated
  ##     shape is UNADDRESSABLE (skip ledger `instantiated-*`).
  ## The impl block's own module is NOT part of the fullName key (it is the
  ## canonical's modulePath, the decl's measured module).
  ## Any unresolvable shape (unadmitted trait impl shape, scalar owner,
  ## non-Ident element, Impl not penultimate, more than one Impl) ->
  ## ok=false: the decl is UNADDRESSABLE, the enumeration skips it, and the
  ## producer's last-segment fallback still sees it (never silently
  ## dropped).
  ## `implSpelling` is "" for non-inherent-impl declarations (never
  ## matched).
  ## `skipReason` (issue #219) is the CLOSED label of the filter that fired
  ## (one of LlbcSkipReasons, "" when ok), carried so the skip is
  ## OBSERVABLE without re-deriving the decision anywhere else.
  let name = jField(jField(fd, "item_meta"), "name")
  if name.isNil or name.kind != JArray or name.elems.len == 0:
    return (false, "", "", LlbcSkipNoNamePath)
  var parts: seq[string] = @[]
  var prefixParts: seq[string] = @[]
  var implOwner = ""
  var implTrait = ""
  var implSeen = false
  var instArgs: seq[RustType] = @[]
  var instSeen = false
  for i in 0 ..< name.elems.len:
    let elem = name.elems[i]
    let key = soleKey(elem)
    if key == "Ident":
      if instSeen:
        return (false, "", "", LlbcSkipInstantiatedMalformed)
      let ident = jField(elem, "Ident")
      if ident.isNil or ident.kind != JArray or ident.elems.len != 2 or
          ident.elems[0].isNil or ident.elems[0].kind != JString or
          ident.elems[0].str.len == 0:
        return (false, "", "", LlbcSkipNonIdentElement)
      parts.add(ident.elems[0].str)
      if not implSeen:
        prefixParts.add(ident.elems[0].str)
    elif key == "Instantiated":
      if instSeen or implSeen or i != name.elems.len - 1:
        return (false, "", "", LlbcSkipInstantiatedUnaddressable)
      instSeen = true
      let (ie2, args) = decodeInstantiatedNameElement(elem, i,
        name.elems.len, ctx.interns, ctx.typeDecls)
      if ie2.err != rceNone:
        return (false, "", "", (if ie2.err == rceUnsupportedGrammar:
            LlbcSkipInstantiatedUnaddressable else: LlbcSkipInstantiatedMalformed))
      instArgs = args
    elif key == "Impl":
      if instSeen:
        return (false, "", "", LlbcSkipInstantiatedUnaddressable)
      if implSeen or i != name.elems.len - 2:
        return (false, "", "", LlbcSkipImplNotPenultimate)
      implSeen = true
      let (pie, owner, traitPath) = implStructuredPaths(elem, ctx)
      if pie.err != rceNone:
        # The owner/trait shape is unresolvable: unadmitted trait impl
        # shapes and scalar/primitive owners surface as unsupported; a
        # broken document shape as malformed. Distinct LOG LABELS only:
        # the filter's verdict is `pie.err != rceNone`, unchanged.
        return (false, "", "", (if pie.err == rceUnsupportedGrammar:
            LlbcSkipImplOwnerUnaddressable else: LlbcSkipImplOwnerMalformed))
      implOwner = owner
      implTrait = traitPath
    else:
      return (false, "", "", LlbcSkipNonIdentElement)
  if parts.len == 0:
    return (false, "", "", LlbcSkipEmptyNameParts)
  if instSeen:
    let base = parts.join("::")
    if base.len == 0 or parts.len < 2:
      return (false, "", "", LlbcSkipEmptyNameParts)
    return (true, base & "::<" & instantiatedArgumentsKey(instArgs) & ">", "",
            "")
  if implSeen:
    let methodName = parts[parts.len - 1]
    if implTrait.len > 0:
      return (true, implOwner & "::" & implTrait & "::" & methodName, "", "")
    let aliasPrefix =
      if prefixParts.len > 0: prefixParts.join("::") & "::<impl>::"
      else: "<impl>::"
    return (true, implOwner & "::" & methodName, aliasPrefix & methodName, "")
  (true, parts.join("::"), "", "")

func decodeSourceIdentity(span: JsonNode; ctx: LlbcDeclCtx):
    tuple[e: Err, identity: string] =
  ## item_meta.span → "file:begLine:begCol-endLine:endCol" over the crate's
  ## files table (property 5 provenance). Accepted span shapes:
  ## {"Untagged": {data: …}} (inline, measured on item_meta) and
  ## {"Value": [id, {data: …}]} (interned).
  if span.isNil or span.kind != JObject:
    return (malformed("missing item span"), "")
  var inner = span
  let vInner = jField(span, "Value")
  let untagged = jField(span, "Untagged")
  if not vInner.isNil:
    if vInner.kind != JArray or vInner.elems.len != 2:
      return (malformed("malformed interned span"), "")
    inner = vInner.elems[1]
  elif not untagged.isNil:
    inner = untagged
  let data = jField(inner, "data")
  if data.isNil:
    return (unsupported("span shape " & shapeName(span) &
      " outside the measured shapes (Untagged / Value-interned)"), "")
  let fileId = jIdx(jField(data, "file_id"))
  if fileId < 0:
    return (malformed("span without integer file_id"), "")
  var fileName = ""
  var found = false
  for f in ctx.files:
    if f.id == fileId:
      fileName = f.name
      found = true
  if not found or fileName.len == 0:
    return (malformed("span file_id " & $fileId &
      " not resolvable to a Local file name"), "")
  let bl = jIdx(jField(jField(data, "beg"), "line"))
  let bc = jIdx(jField(jField(data, "beg"), "col"))
  let el = jIdx(jField(jField(data, "end"), "line"))
  let ec = jIdx(jField(jField(data, "end"), "col"))
  if bl < 0 or bc < 0 or el < 0 or ec < 0:
    return (malformed("span beg/end without integer line/col"), "")
  (okErr(), fileName & ":" & $bl & ":" & $bc & "-" & $el & ":" & $ec)

func requireSignatureShape(sig: JsonNode): Err =
  ## Closed v1 declarations: safe, non-variadic, Rust ABI, monomorphic.
  if sig.isNil or sig.kind != JObject:
    return malformed("missing function signature")
  if not isBool(jField(sig, "is_unsafe"), false):
    return unsupported("unsafe function (or missing is_unsafe) outside " &
      "the closed v1 grammar")
  if jField(sig, "abi").isNil:
    return malformed("signature without abi")
  if jStr(jField(sig, "abi")) != "Rust":
    return unsupported("non-Rust ABI '" & jStr(jField(sig, "abi")) &
      "' outside the measured v1 surface")
  if not isBool(jField(sig, "is_variadic"), false):
    return unsupported("variadic function (or missing is_variadic) " &
      "outside the closed v1 grammar")
  okErr()

func requireMonomorphic(fd: JsonNode): Err =
  ## The generics table is a fun_decl-level member in the measured charon
  ## 0.1.281 shape (a sibling of `signature`, not a member of it). The closed
  ## subset admits lifetime region parameters — anonymous `&self` regions
  ## (name null) and named non-escaping lifetime parameters such as `'a` —
  ## plus `regions_outlive` constraints; both are erased to the same opaque
  ## reference token (no lifetime, borrow or aliasing semantics is modeled).
  ## Every other generic entry array stays empty (monomorphic type / const /
  ## trait generics and `types_outlive` / `trait_type_constraints` fail
  ## closed).
  let generics = jField(fd, "generics")
  if generics.isNil:
    return okErr()  # absent = monomorphic
  if generics.kind != JObject:
    return malformed("generics table is not an object")
  for k, v in generics.fields:
    if v.kind != JArray:
      return malformed("generics entry '" & k & "' is not an array")
    if v.elems.len > 0:
      if k == "regions":
        # v2.14 (issue #1731): named lifetime parameters are admitted and
        # erased exactly like anonymous regions.
        for r in v.elems:
          if r.kind != JObject:
            return malformed("region generic entry is not an object")
      elif k == "regions_outlive":
        # v2.14 (issue #1731): region-outlives constraints carry no runtime
        # content and are erased with the regions.
        for r in v.elems:
          if r.kind != JObject:
            return malformed("regions_outlive entry is not an object")
      else:
        return unsupported("generic parameter '" & k &
          "' outside the closed v1 grammar (monomorphic only)")
  okErr()

func buildLocalNames(locals: JsonNode; argCount: int):
    tuple[e: Err, names: Table[int, string], paramNames: seq[string]] =
  ## locals.locals → index → canonical place name. Locals 1..arg_count are
  ## the parameters and MUST carry their source names; the return place and
  ## anonymous temporaries use the LLBC `_N` shape.
  var names: Table[int, string]
  var paramNames: seq[string]
  let list = jField(locals, "locals")
  if locals.isNil or locals.kind != JObject or list.isNil or
      list.kind != JArray:
    return (malformed("body without locals list"), names, paramNames)
  for i in 0 ..< list.elems.len:
    let l = list.elems[i]
    let idx = jIdx(jField(l, "index"))
    if idx < 0:
      return (malformed("local without integer index"), names, paramNames)
    let nameNode = jField(l, "name")
    if nameNode.isNil or nameNode.kind == JNull:
      names[idx] = "_" & $idx
    elif nameNode.kind == JString and nameNode.str.len > 0:
      names[idx] = nameNode.str
    else:
      return (malformed("local " & $idx & " with malformed name"), names,
              paramNames)
  for p in 1 .. argCount:
    let pname = names.getOrDefault(p, "")
    if pname.len == 0:
      return (malformed("missing parameter local index " & $p), names,
              paramNames)
    paramNames.add(pname)
  if not names.hasKey(0):
    return (malformed("missing return-place local index 0"), names, paramNames)
  (okErr(), names, paramNames)

# ---------------------------------------------------------------------------
# body statement walk — the closed grammar + the checked-add collapse
# ---------------------------------------------------------------------------

func emitAssign(w: var StmtWalker; dest: string; rv: RustRvalue): Err =
  if dest in w.assigned:
    return malformed("re-assignment of place '" & dest &
      "' (v1 places are SSA-fresh, measured probe shape)")
  w.assigned.add(dest)
  w.c.body.add(RustStmt(kind: rskAssign, dest: dest, rvalue: rv))
  okErr()

func decodeFieldOwnerStruct(payload: JsonNode; typeDecls: JsonNode):
    tuple[e: Err, owner: string, ownerAdtId: int, fields: JsonNode] =
  ## v2.21 (issue #1731): the owner of a typed field projection must be a
  ## monomorphic plain struct in `type_decls` (`kind.Struct`, every field a
  ## named non-positional field, no type/const generics). Returns the owner
  ## nominal path, the LLBC type_decls index (Adt id / def_id) and the struct
  ## field list. Generic owners, positional/tuple structs, enums/unions and
  ## malformed entries fail closed with named reasons.
  let notOwner = "field read owner outside the closed typed-struct shape: "
  let adt = jField(payload, "Adt")
  if adt.isNil or adt.kind != JObject:
    return (unsupported(notOwner & "referent " & shapeName(payload) &
      " is not a nominal Adt"), "", 0, nil)
  let adtId = jIdx(jField(adt, "id"))
  if adtId < 0:
    return (malformed("malformed field read owner Adt id"), "", 0, nil)
  if adtId > rustFieldSelectorMaxOwnerDeclId:
    return (unsupported(notOwner & "Adt id " & $adtId &
      " over the closed cap " & $rustFieldSelectorMaxOwnerDeclId), "", 0, nil)
  if typeDecls.isNil or typeDecls.kind != JArray or
      adtId >= typeDecls.elems.len:
    return (unsupported(notOwner & "Adt id " & $adtId &
      " outside the type_decls range"), "", 0, nil)
  let td = typeDecls.elems[adtId]
  if td.isNil or td.kind != JObject:
    return (malformed("type_decls[" & $adtId & "] is not an object"), "", 0, nil)
  let defId = jIdx(jField(td, "def_id"))
  if defId >= 0 and defId != adtId:
    return (malformed("type_decls[" & $adtId & "] carries def_id " & $defId &
      " != its array index (Q11 pin violated)"), "", 0, nil)
  let gen = jField(adt, "generics")
  if gen.isNil or gen.kind != JObject:
    return (malformed("field read owner Adt without generics object"), "", 0, nil)
  for k in ["types", "const_generics", "trait_refs"]:
    let arr = jField(gen, k)
    if arr.isNil or arr.kind != JArray:
      return (malformed("field read owner Adt generics '" & k &
        "' is not an array"), "", 0, nil)
    if arr.elems.len > 0:
      return (unsupported(notOwner & "generic Adt owner (non-empty '" & k &
        "') - monomorphic owners only"), "", 0, nil)
  let tdGen = jField(td, "generics")
  if tdGen.isNil or tdGen.kind != JObject:
    return (malformed("type_decls[" & $adtId & "] without generics object"),
            "", 0, nil)
  for k in ["types", "const_generics", "trait_clauses"]:
    let arr = jField(tdGen, k)
    if not arr.isNil and arr.kind == JArray and arr.elems.len > 0:
      return (unsupported(notOwner & "generic struct owner (non-empty '" & k &
        "') - monomorphic owners only"), "", 0, nil)
  let kindNode = jField(td, "kind")
  if kindNode.isNil or kindNode.kind != JObject or kindNode.fields.len != 1 or
      not kindNode.fields.hasKey("Struct"):
    return (unsupported(notOwner & "type_decls[" & $adtId & "] kind " &
      shapeName(kindNode) & " (plain structs only)"), "", 0, nil)
  let fields = jField(kindNode, "Struct")
  if fields.isNil or fields.kind != JArray or fields.elems.len == 0:
    return (malformed("field read owner struct without a fields array"), "", 0, nil)
  for f in fields.elems:
    let fName = jField(f, "name")
    let positional = jField(f, "is_positional")
    if fName.isNil or fName.kind != JString or fName.str.len == 0 or
        positional.isNil or positional.kind != JBool or positional.bval:
      return (unsupported(notOwner & "positional or unnamed struct field " &
        "(named fields only)"), "", 0, nil)
  let (ne, path) = nominalPathFromName(jField(jField(td, "item_meta"), "name"),
                                       "field read owner")
  if ne.err != rceNone:
    return (ne, "", 0, nil)
  (okErr(), path, adtId, fields)

func decodeFieldProjection(place: JsonNode):
    tuple[e: Err, localNode: JsonNode, idx: int] =
  ## v2.20 (issue #1731): the outer shape of one typed field projection place:
  ##   Projection(<base>, Field [null, k])   with 0 <= k <= 63
  ## Returns the base place and the LLBC layout field index. A nested `Field`
  ## chain (`self.a.b`), a variant downcast (`Field [Some(v), k]`), `Index` and
  ## every other projection kind fail closed with a named reason.
  let notField = "field read place outside the closed typed-projection " &
    "shape (single Field over a shared &Owner): "
  if place.isNil or place.kind != JObject:
    return (malformed("malformed field read place " & shapeName(place)), nil, 0)
  let outerKind = jField(place, "kind")
  if outerKind.isNil or outerKind.kind != JObject or
      outerKind.fields.len != 1 or soleKey(outerKind) != "Projection":
    return (unsupported(notField & "place kind " & shapeName(outerKind)), nil, 0)
  let outer = jField(outerKind, "Projection")
  if outer.kind != JArray or outer.elems.len != 2:
    return (malformed("malformed field read projection payload"), nil, 0)
  let step = outer.elems[1]
  if step.kind != JObject or soleKey(step) != "Field":
    return (unsupported(notField & "projection " & shapeName(step) &
      " (Deref + Field only)"), nil, 0)
  let fp = jField(step, "Field")
  if fp.kind != JArray or fp.elems.len != 2:
    return (malformed("malformed Field projection payload"), nil, 0)
  if fp.elems[0].kind != JNull:
    return (unsupported(notField & "variant downcast Field [" &
      shapeName(fp.elems[0]) & ", ...] (plain struct fields only)"), nil, 0)
  let idx = jIdx(fp.elems[1])
  if idx < 0:
    return (malformed("malformed Field index " & shapeName(fp.elems[1])),
            nil, 0)
  if idx > rustFieldSelectorMaxFieldIndex:
    return (unsupported(notField & "field index " & $idx &
      " over the closed cap " & $rustFieldSelectorMaxFieldIndex), nil, 0)
  (okErr(), outer.elems[0], idx)

func decodeFieldReceiver(base: JsonNode; localNames: Table[int, string];
    interns: LlbcInternTables; typeDecls: JsonNode):
    tuple[e: Err, name: string, ownerPayload: JsonNode, receiverTag: string] =
  ## v2.21 (issue #1731): the receiver of one typed field projection:
  ##   Projection(Local <self>, Deref)   with the local's declared type a
  ## SHARED reference `&Owner`. Returns the receiver place name, the referent
  ## type payload and the receiver's declared reference type tag. A `&mut`
  ## receiver, a non-reference receiver, a nested projection over the receiver
  ## and a missing type annotation fail closed with a named reason.
  let notField = "field read receiver outside the closed shape " &
    "(Projection(Local, Deref) over a shared &Owner): "
  if base.isNil or base.kind != JObject:
    return (malformed("malformed field read base place"), "", nil, "")
  let baseKind = jField(base, "kind")
  if baseKind.isNil or baseKind.kind != JObject or
      baseKind.fields.len != 1 or soleKey(baseKind) != "Projection":
    return (unsupported(notField & "base place kind " & shapeName(baseKind) &
      " (nested field chains and Index fail closed)"), "", nil, "")
  let deref = jField(baseKind, "Projection")
  if deref.kind != JArray or deref.elems.len != 2:
    return (malformed("malformed Deref projection payload"), "", nil, "")
  if deref.elems[1].kind != JString or deref.elems[1].str != "Deref":
    return (unsupported(notField & "base projection " &
      shapeName(deref.elems[1]) & " (Deref only)"), "", nil, "")
  let localNode = deref.elems[0]
  let localKind = jField(localNode, "kind")
  if localKind.isNil or localKind.kind != JObject or
      localKind.fields.len != 1 or soleKey(localKind) != "Local":
    return (unsupported(notField & "Deref base " & shapeName(localKind) &
      " (plain local only)"), "", nil, "")
  let lidx = jIdx(jField(localKind, "Local"))
  let baseName = localNames.getOrDefault(lidx, "")
  if lidx < 0 or baseName.len == 0:
    return (malformed("field read on unknown local index " & $lidx), "", nil, "")
  let recvTyRef = jField(localNode, "ty")
  if recvTyRef.isNil or recvTyRef.kind != JObject:
    return (unsupported(notField & "receiver local without a type annotation"),
            "", nil, "")
  let (re, recvPayload) = resolveTypePayload(recvTyRef, interns)
  if re.err != rceNone: return (re, "", nil, "")
  let refPayload = jField(recvPayload, "Ref")
  if refPayload.isNil:
    return (unsupported(notField & "receiver type " & shapeName(recvPayload) &
      " is not a reference"), "", nil, "")
  let (pe, mutableRef) = refMutabilityOf(refPayload.elems[2])
  if pe.err != rceNone: return (pe, "", nil, "")
  if mutableRef:
    return (unsupported(notField & "receiver type is a mutable reference " &
      "&mut (shared &Owner only; mutation fails closed)"), "", nil, "")
  let inner = refPayload.elems[1]
  if inner.isNil or inner.kind == JNull:
    return (unsupported(notField & "shared reference without a referent"),
            "", nil, "")
  let (ire, ownerPayload) = resolveTypePayload(inner, interns)
  if ire.err != rceNone: return (ire, "", nil, "")
  let (rte, receiverTag) = refTypeTag(refPayload, interns, typeDecls, 0)
  if rte.err != rceNone: return (rte, "", nil, "")
  (okErr(), baseName, ownerPayload, receiverTag)

func decodeFieldReadPlace(place: JsonNode; localNames: Table[int, string];
    interns: LlbcInternTables; typeDecls: JsonNode):
    tuple[e: Err, base: string, identity: RustFieldReadIdentity,
          retTy: RustType] =
  ## v2.21 (issue #1731): the measured typed read-only field projection
  ##   Assign d <- Use(Copy Projection(Projection(Local self, Deref),
  ##                                   Field [null, k]))
  ## over one plain local of a shared reference `&Owner` where `Owner` is a
  ## monomorphic named struct in `type_decls`. Produces the receiver local
  ## name, the structured typed identity derived from the LLBC type tables
  ## (ownerType rtyAdt, receiverType shared rtyRef, ownerAdtId = type_decls
  ## index, field identifier, single-step layout path and declared field type)
  ## and the decoded result sort. The receiver tag must equal `&<owner>`, the
  ## declared field type must be a closed scalar and the place's declared type
  ## must equal that field type (type mismatch fails closed), so the recorded
  ## identity is the real LLBC typed identity - never a spelling guessed from
  ## the source text.
  let emptyIdentity = RustFieldReadIdentity()
  let (pre, base, idx) = decodeFieldProjection(place)
  if pre.err != rceNone: return (pre, "", emptyIdentity, rustU8Type())
  let (rre, baseName, ownerPayload, receiverTag) = decodeFieldReceiver(base,
    localNames, interns, typeDecls)
  if rre.err != rceNone: return (rre, "", emptyIdentity, rustU8Type())
  let (oe, owner, ownerAdtId, fields) = decodeFieldOwnerStruct(ownerPayload,
    typeDecls)
  if oe.err != rceNone: return (oe, "", emptyIdentity, rustU8Type())
  if receiverTag != rustRefTypeTag(false, owner):
    return (unsupported("field read receiver type tag '" & receiverTag &
      "' does not match the owner type tag (owner type tag mismatch)"), "",
      emptyIdentity, rustU8Type())
  if idx >= fields.elems.len:
    return (unsupported("field read place field index " & $idx &
      " outside the owner struct field count " & $fields.elems.len),
      "", emptyIdentity, rustU8Type())
  let field = fields.elems[idx]
  let fName = jField(field, "name")
  if fName.isNil or fName.kind != JString or fName.str.len == 0:
    return (unsupported("field read place struct field without a name"),
            "", emptyIdentity, rustU8Type())
  if not rustFieldSelectorKeySupported(rustFieldSelectorKey(owner, fName.str)):
    return (unsupported("field read place owner/field '" & owner & "'/'" &
      fName.str & "' outside the closed selector grammar"), "", emptyIdentity,
      rustU8Type())
  let (fde, fpayload) = resolveTypePayload(jField(field, "ty"), interns)
  if fde.err != rceNone: return (fde, "", emptyIdentity, rustU8Type())
  let (fte, fieldTy) = decodeTypePayload(fpayload, interns, typeDecls)
  if fte.err != rceNone: return (fte, "", emptyIdentity, rustU8Type())
  if fieldTy.kind notin {rtyInt, rtyBool} or not isSupportedRustType(fieldTy):
    return (unsupported("field read place field '" & fName.str &
      "' type is not a closed scalar (u8/u32/u64/bool)"), "", emptyIdentity,
      rustU8Type())
  let resTyRef = jField(place, "ty")
  if resTyRef.isNil or resTyRef.kind != JObject:
    return (unsupported("field read place without a type annotation"),
            "", emptyIdentity, rustU8Type())
  let (re2, retTy) = decodeTypeRef(resTyRef, interns, typeDecls)
  if re2.err != rceNone: return (re2, "", emptyIdentity, rustU8Type())
  if retTy.kind != fieldTy.kind or retTy.widthBits != fieldTy.widthBits or
      retTy.signedness != fieldTy.signedness:
    return (unsupported("field read place result type does not match the " &
      "declared struct field type (type mismatch)"), "", emptyIdentity,
      rustU8Type())
  let identity = RustFieldReadIdentity(ownerType: rustAdtType(owner),
    receiverType: rustRefType(receiverTag), ownerAdtId: ownerAdtId,
    fieldName: fName.str, fieldPath: @[idx], fieldType: fieldTy)
  (okErr(), baseName, identity, retTy)

func decodeUseAssign(w: var StmtWalker; destNode, rvNode: JsonNode;
                     dest: string): Err =
  let payload = jField(rvNode, "Use")
  if payload.kind != JArray or payload.elems.len != 2:
    return malformed("malformed Use rvalue payload")
  let flag = payload.elems[1]
  if flag.kind != JString or (flag.str != "Yes" and flag.str != "No"):
    return unsupported("Use flag " & shapeName(flag) &
      " outside the measured shapes (Yes/No)")
  # Checked-add collapse: the Field-0 value extraction of the pending
  # tuple — exactly the statement that closes the pattern.
  if w.pending.active and w.pending.assertSeen and
      matchMoveProjField(payload.elems[0], w.pending.tupleLocal, 0):
    let saved1 = w.pending.op1
    let saved2 = w.pending.op2
    w.pending = PendingAdd()
    return emitAssign(w, dest, RustRvalue(kind: rrvAddChecked,
                                          addLhs: saved1, addRhs: saved2))
  if w.pending.active:
    return malformed("statement between the checked-add tuple assign " &
      "and its overflow assert/extraction")
  let argNode = payload.elems[0]
  if argNode.kind == JObject and argNode.fields.len == 1:
    let ak = soleKey(argNode)
    if ak == "Copy" or ak == "Move":
      let opPayload = jField(argNode, ak)
      let opKind = jField(opPayload, "kind")
      if not opKind.isNil and opKind.kind == JObject and
          opKind.fields.len == 1 and soleKey(opKind) == "Projection":
        ## v2.21 (issue #1731): a typed read-only field projection over a
        ## shared reference lowers to rrvFieldRead carrying the structured
        ## typed field identity derived from the LLBC type tables.
        let fd = decodeFieldReadPlace(opPayload, w.localNames, w.interns,
          w.typeDecls)
        if fd.e.err != rceNone: return fd.e
        var opnd: RustOperand
        if ak == "Copy":
          opnd = RustOperand(kind: ropCopy, place: fd.base)
        else:
          opnd = RustOperand(kind: ropMove, place: fd.base)
        return emitAssign(w, dest, RustRvalue(kind: rrvFieldRead,
          fieldReadOperand: opnd, fieldReadIdentity: fd.identity,
          fieldReadRetType: fd.retTy))
  let (oe, op) = decodeOperand(argNode, w.localNames, w.interns)
  if oe.err != rceNone: return oe
  emitAssign(w, dest, RustRvalue(kind: rrvUse, operand: op))

func rustComparisonTypeLabel(t: RustType): string {.raises: [].} =
  case t.kind
  of rtyInt: "u" & $t.widthBits
  of rtyBool: "bool"
  of rtyFloat: "f64"
  of rtyRef: "ref " & t.typeTag
  of rtyAdt: "adt " & t.typeTag
  of rtyArray: "array " & t.typeTag

func sameRustComparisonSort(a, b: RustType): bool {.raises: [].} =
  if a.kind != b.kind:
    return false
  case a.kind
  of rtyRef, rtyAdt: a.typeTag == b.typeTag
  of rtyArray: false
  else:
    a.widthBits == b.widthBits and a.signedness == b.signedness

func comparisonSortAdmission(form: RustBinOpForm; l, r: RustType):
    string {.raises: [].} =
  ## "" when the operand pair is admitted for the straight-line comparison
  ## form; otherwise the named fail-closed reason suffix. Integer comparisons
  ## require the same sort and width; bool admits Eq/Ne only (ordering is not
  ## defined for bool); f64 keeps the IEEE-754 predicate path; opaque handles
  ## keep identity Eq for the same handle sort.
  if l.kind == rtyFloat and r.kind == rtyFloat:
    return ""
  if l.kind == rtyInt and r.kind == rtyInt:
    if not sameRustComparisonSort(l, r):
      return "integer operand sorts/widths differ (" &
        rustComparisonTypeLabel(l) & " vs " & rustComparisonTypeLabel(r) & ")"
    return ""
  if l.kind == rtyBool and r.kind == rtyBool:
    if form notin {rboEq, rboNe}:
      return "ordering is not defined for bool operands (bool admits Eq/Ne only)"
    if not sameRustComparisonSort(l, r):
      return "bool operand sorts/widths differ"
    return ""
  if form == rboEq and l.kind in {rtyRef, rtyAdt} and
      r.kind == l.kind and l.typeTag == r.typeTag:
    return ""
  "mixed operand sorts " & rustComparisonTypeLabel(l) & " and " &
    rustComparisonTypeLabel(r) & " are not admitted"

func decodeComparisonOperandType(argNode: JsonNode; argKey: string;
    argOp: RustOperand; interns: LlbcInternTables;
    typeDecls: JsonNode): tuple[e: Err, ty: RustType] {.raises: [].} =
  if argKey == "Copy" or argKey == "Move":
    let argTyRef = jField(jField(argNode, argKey), "ty")
    if argTyRef.isNil or argTyRef.kind != JObject:
      return (malformed("BinaryOp operand without a type annotation"),
              rustU8Type())
    decodeTypeRef(argTyRef, interns, typeDecls)
  elif argKey == "Const" or argKey == "Constant":
    (okErr(), argOp.ty)
  else:
    (unsupported("comparison operand kind is not a typed place or constant"),
     rustU8Type())

func decodeBinaryOpAssign(w: var StmtWalker; destNode, rvNode: JsonNode;
                          dest: string): Err =
  if w.pending.active:
    return malformed("statement between the checked-add tuple assign " &
      "and its overflow assert/extraction")
  let payload = jField(rvNode, "BinaryOp")
  if payload.kind != JArray or payload.elems.len != 3:
    return malformed("malformed BinaryOp payload")
  let form = jStr(payload.elems[0], "")
  case form
  of "AddChecked":
    let (e1, op1) = decodeOperand(payload.elems[1], w.localNames, w.interns)
    if e1.err != rceNone: return e1
    let (e2, op2) = decodeOperand(payload.elems[2], w.localNames, w.interns)
    if e2.err != rceNone: return e2
    # The tuple local never becomes a canonical place; its Field-0
    # extraction destination is what gets emitted (with the Assert).
    let tupleIdx = jIdx(jField(jField(destNode, "kind"), "Local"))
    w.pending = PendingAdd(active: true, assertSeen: false,
                           tupleLocal: tupleIdx, op1: op1, op2: op2)
    okErr()
  of "Eq", "Lt", "Le", "Gt", "Ge", "Ne":
    ## Straight-line comparison forms (issue #1735): integer same-sort/width
    ## pairs admit all six comparisons, bool pairs admit Eq/Ne only, and f64
    ## pairs keep the exact IEEE-754 predicate path (issue #984). Every
    ## comparison result is bool-typed; mixed sorts/widths and bool ordering
    ## fail closed with a named reason.
    let cmpForm = case form
                  of "Eq": rboEq
                  of "Lt": rboLt
                  of "Le": rboLe
                  of "Gt": rboGt
                  of "Ge": rboGe
                  else: rboNe
    var ops: array[2, RustOperand]
    var tys: array[2, RustType]
    for i in 0 .. 1:
      let argNode = payload.elems[i + 1]
      let (oe, argOp) = decodeOperand(argNode, w.localNames, w.interns)
      if oe.err != rceNone: return oe
      let argKey = soleKey(argNode)
      let (te, argTy) = decodeComparisonOperandType(argNode, argKey, argOp,
        w.interns, w.typeDecls)
      if te.err != rceNone: return te
      ops[i] = argOp
      tys[i] = argTy
    let sortReason = comparisonSortAdmission(cmpForm, tys[0], tys[1])
    if sortReason.len > 0:
      return unsupported("scalar comparison form '" & form &
        "' is not admitted: " & sortReason)
    let destTyRef = jField(destNode, "ty")
    if destTyRef.isNil or destTyRef.kind != JObject:
      return malformed("BinaryOp destination without a type annotation")
    let (dte, destTy) = decodeTypeRef(destTyRef, w.interns, w.typeDecls)
    if dte.err != rceNone:
      return malformed("BinaryOp destination type: " & dte.reason)
    if destTy.kind != rtyBool:
      return unsupported("scalar comparison form '" & form &
        "' is not admitted: destination type is not bool")
    emitAssign(w, dest, RustRvalue(kind: rrvBinaryOp, form: cmpForm,
                                   lhs: ops[0], rhs: ops[1]))
  else:
    unsupported("BinaryOp form '" & form &
      "' outside the closed v1 grammar (AddChecked and comparison forms " &
      "Eq/Ne/Lt/Le/Gt/Ge only)")

func decodeTypeIsF64(tref: JsonNode; interns: LlbcInternTables;
                     typeDecls: JsonNode): bool

func decodeUnaryOpNotAssign(w: var StmtWalker; destNode, argNode: JsonNode;
                            dest: string): Err =
  ## v1.34 (issue #984): the measured straight-line boolean negation (charon
  ## 0.1.281): Assign(dest: <bool place>, UnaryOp: ["Not", <Move/Copy of a
  ## typed bool place>]). It lowers to rrvBoolNot(operand). Only a Move/Copy
  ## operand of bool type with a bool destination is admitted; a non-bool
  ## operand or destination and a non-place operand stay fail-closed.
  let notBool = "UnaryOp Not outside the closed v1 grammar (measured " &
    "boolean negation Not on one bool operand and a bool destination only): "
  let argKey = soleKey(argNode)
  if argKey != "Copy" and argKey != "Move":
    return unsupported(notBool & "operand kind is not a typed place")
  let (oe, argOp) = decodeOperand(argNode, w.localNames, w.interns)
  if oe.err != rceNone: return oe
  let argTyRef = jField(jField(argNode, argKey), "ty")
  if argTyRef.isNil or argTyRef.kind != JObject:
    return malformed("UnaryOp Not operand without a type annotation")
  let (ate, argTy) = decodeTypeRef(argTyRef, w.interns, w.typeDecls)
  if ate.err != rceNone:
    return malformed("UnaryOp Not operand type: " & ate.reason)
  if argTy.kind != rtyBool:
    return unsupported(notBool & "operand type is not bool")
  let destTyRef = jField(destNode, "ty")
  if destTyRef.isNil or destTyRef.kind != JObject:
    return malformed("UnaryOp Not destination without a type annotation")
  let (dte, destTy) = decodeTypeRef(destTyRef, w.interns, w.typeDecls)
  if dte.err != rceNone:
    return malformed("UnaryOp Not destination type: " & dte.reason)
  if destTy.kind != rtyBool:
    return unsupported(notBool & "destination type is not bool")
  emitAssign(w, dest, RustRvalue(kind: rrvBoolNot, notOperand: argOp))

func f64ExactBitsFromUnsigned*(value: uint64):
    tuple[exact: bool, bits: uint64] =
  ## v1.40 (issue #984): the EXACT binary64 bit pattern of an unsigned integer
  ## constant. Zero maps to +0.0. Rounding is outside the closed grammar: an
  ## integer with more than 53 significant bits fails closed (exact=false).
  if value == 0'u64:
    return (true, 0'u64)
  var bitLen = 0
  var t = value
  while t > 0'u64:
    inc bitLen
    t = t shr 1
  let shift = if bitLen > 53: bitLen - 53 else: 0
  if shift > 0 and ((value shr shift) shl shift) != value:
    return (false, 0'u64)
  let exponent = bitLen - 1
  let mantMask = (1'u64 shl 52) - 1'u64
  let mant = if exponent <= 52: (value shl (52 - exponent)) and mantMask
             else: (value shr (exponent - 52)) and mantMask
  let biased = uint64(exponent + 1023)
  (true, (biased shl 52) or mant)

func f64BitsToExactUnsigned*(bits: uint64; width: int):
    tuple[exact: bool, value: uint64] =
  ## v1.41 (issue #984): the EXACT non-negative integer value of a binary64
  ## bit pattern, or exact=false. Zero (either sign) maps to 0. A NaN, an
  ## infinity, a negative non-zero value, a value with a non-zero fractional
  ## part (Rust `as` truncation is outside the closed grammar) and a value at
  ## or above 2^width (Rust `as` saturation is outside the closed grammar) all
  ## fail closed.
  let sign = bits shr 63
  let exponent = int((bits shr 52) and 0x7FF'u64)
  let mant = bits and ((1'u64 shl 52) - 1'u64)
  if exponent == 0x7FF:
    return (false, 0'u64)
  if exponent == 0:
    if mant == 0'u64:
      return (true, 0'u64)
    return (false, 0'u64)
  let e = exponent - 1023
  if e < 0:
    return (false, 0'u64)
  if sign == 1'u64:
    return (false, 0'u64)
  if e >= width:
    return (false, 0'u64)
  if e >= 52:
    return (true, ((1'u64 shl 52) + mant) shl (e - 52))
  let shift = 52 - e
  if (mant and ((1'u64 shl shift) - 1'u64)) != 0'u64:
    return (false, 0'u64)
  (true, ((1'u64 shl 52) or mant) shr shift)

func decodeFloatToIntCastAssign(w: var StmtWalker; destNode, scalar: JsonNode;
                                argNode: JsonNode; dest: string): Err =
  ## v1.41 (issue #984): the measured float-to-integer cast (charon 0.1.281):
  ##   Assign(dest: <u32|u64 place>, UnaryOp: [{"Cast": {"Scalar": [
  ##     {"Float": "F64"}, {"Integer": {"Unsigned": "U32" | "U64"}}]}}, <arg>])
  ## Only an EXACT non-negative integral f64 constant in range lowers to the
  ## canonical integer literal operand (rrvUse with a ropConstant u32/u64
  ## token); a place operand, a fractional, negative, non-finite or
  ## out-of-range constant and any other cast stay fail-closed.
  let notCast = "UnaryOp Cast outside the closed v1 grammar (measured f64 to " &
    "u32/u64 cast of an exact integral constant only): "
  let toUns = jField(jField(scalar.elems[1], "Integer"), "Unsigned")
  let width = if toUns.isNil or toUns.kind != JString: 0
              else: (if toUns.str == "U32": 32 elif toUns.str == "U64": 64 else: 0)
  if width == 0:
    return unsupported(notCast & "destination type is not u32/u64")
  let argKey = soleKey(argNode)
  if argKey != "Const" and argKey != "Constant":
    return unsupported(notCast & "operand kind is not an exact constant")
  let (oe, argOp) = decodeOperand(argNode, w.localNames, w.interns)
  if oe.err != rceNone: return oe
  if argOp.kind != ropConstant or argOp.ty.kind != rtyFloat:
    return unsupported(notCast & "operand type is not f64")
  let bits = if argOp.valueU64 != 0'u64: argOp.valueU64
             else: cast[uint64](argOp.value)
  let (exact, value) = f64BitsToExactUnsigned(bits, width)
  if not exact:
    return unsupported(notCast & "constant is not an exact in-range " &
      "non-negative integer")
  let destTyRef = jField(destNode, "ty")
  if destTyRef.isNil or destTyRef.kind != JObject:
    return malformed("UnaryOp destination without a type annotation")
  let (dte, destTy) = decodeTypeRef(destTyRef, w.interns, w.typeDecls)
  if dte.err != rceNone:
    return malformed("UnaryOp destination type: " & dte.reason)
  if destTy.kind != rtyInt or destTy.widthBits != width or
      destTy.signedness != rsgUnsigned:
    return unsupported(notCast & "destination type is not u32/u64")
  let ty = if width == 32: rustU32Type() else: rustU64Type()
  let tok = if value >= u64DomainLow: RustOperand(kind: ropConstant, valueU64: value, ty: ty)
            else: RustOperand(kind: ropConstant, value: cast[int64](value), ty: ty)
  emitAssign(w, dest, RustRvalue(kind: rrvUse, operand: tok))

func decodeUnaryOpCastAssign(w: var StmtWalker; destNode, opNode, argNode: JsonNode;
                             dest: string): Err =
  ## v1.40 (issue #984): the measured integer-to-float cast (charon 0.1.281):
  ##   Assign(dest: <f64 place>, UnaryOp: [{"Cast": {"Scalar": [
  ##     {"Integer": {"Unsigned": "U32" | "U64"}}, {"Float": "F64"}]}}, <arg>])
  ## Only an EXACT unsigned integer constant whose value is exactly representable
  ## in binary64 is admitted; the result is the canonical f64 literal operand
  ## (rrvUse with a ropConstant f64 token), so the tree, wire and INV-4 legs are
  ## the v1.21 literal path. A non-constant operand, a non-exact value, a signed
  ## integer or any other cast stays fail-closed.
  let notCast = "UnaryOp Cast outside the closed v1 grammar (measured u32/u64 " &
    "integer-to-f64 cast of an exact constant only): "
  let scalar = jField(jField(opNode, "Cast"), "Scalar")
  if scalar.isNil or scalar.kind != JArray or scalar.elems.len != 2:
    return unsupported(notCast & "cast shape is not Scalar[from, to]")
  let fromFloat = jField(scalar.elems[0], "Float")
  if fromFloat.isNil:
    discard
  elif fromFloat.kind == JString and fromFloat.str == "F64":
    return decodeFloatToIntCastAssign(w, destNode, scalar, argNode, dest)
  else:
    return unsupported(notCast & "source type is not u64/u32/f64")
  let fromInt = jField(scalar.elems[0], "Integer")
  let fromUns = if fromInt.isNil: nil else: jField(fromInt, "Unsigned")
  let fromWidth = if fromUns.isNil or fromUns.kind != JString: 0
                  else: (if fromUns.str == "U32": 32 elif fromUns.str == "U64": 64 else: 0)
  if fromWidth == 0:
    return unsupported(notCast & "source type is not u32/u64")
  if soleKey(scalar.elems[1]) != "Float" or
      jStr(jField(scalar.elems[1], "Float"), "") != "F64":
    return unsupported(notCast & "destination type is not f64")
  let argKey = soleKey(argNode)
  if argKey != "Const" and argKey != "Constant":
    return unsupported(notCast & "operand kind is not an exact constant")
  let (oe, argOp) = decodeOperand(argNode, w.localNames, w.interns)
  if oe.err != rceNone: return oe
  if argOp.kind != ropConstant or argOp.ty.kind != rtyInt or
      argOp.ty.signedness != rsgUnsigned or argOp.ty.widthBits != fromWidth:
    return unsupported(notCast & "operand type does not match the cast source")
  let value = if argOp.valueU64 != 0'u64: argOp.valueU64
              else: cast[uint64](argOp.value)
  let (exact, bits) = f64ExactBitsFromUnsigned(value)
  if not exact:
    return unsupported(notCast & "integer constant is not exactly representable " &
      "in binary64")
  let destTyRef = jField(destNode, "ty")
  if destTyRef.isNil or destTyRef.kind != JObject:
    return malformed("UnaryOp destination without a type annotation")
  let (dte, destTy) = decodeTypeRef(destTyRef, w.interns, w.typeDecls)
  if dte.err != rceNone:
    return malformed("UnaryOp destination type: " & dte.reason)
  if destTy.kind != rtyFloat:
    return unsupported(notCast & "destination type is not f64")
  let tok = if bits >= u64DomainLow: RustOperand(kind: ropConstant, valueU64: bits,
                                                   ty: rustF64Type())
            else: RustOperand(kind: ropConstant, value: cast[int64](bits),
                              ty: rustF64Type())
  emitAssign(w, dest, RustRvalue(kind: rrvUse, operand: tok))

func decodeUnaryOpAssign(w: var StmtWalker; destNode, rvNode: JsonNode;
                          dest: string): Err =
  ## v1.26 (issue #984): the measured float negation `-x` (charon 0.1.281):
  ##   Assign(dest: <f64 place>, UnaryOp: [{"Neg": "Wrap"}, <Move/Copy of a
  ##   typed f64 place>])
  ## It lowers to rrvF64Neg(operand). Only Neg with the measured "Wrap" form
  ## and a Move/Copy operand of f64 type with an f64 destination is admitted.
  ## v1.34 (issue #984) adds the measured straight-line boolean negation:
  ##   Assign(dest: <bool place>, UnaryOp: ["Not", <Move/Copy of a typed bool
  ##   place>])   -- the operator is the JSON string "Not"
  ## which lowers to rrvBoolNot(operand) with a bool operand and a bool
  ## destination only. Every other UnaryOp shape stays fail-closed.
  if w.pending.active:
    return malformed("statement between the checked-add tuple assign " &
      "and its overflow assert/extraction")
  let notUnary = "UnaryOp outside the closed v1 grammar (measured float " &
    "negation Neg(Wrap) on one f64 operand and an f64 destination only): "
  let payload = jField(rvNode, "UnaryOp")
  if payload.kind != JArray or payload.elems.len != 2:
    return malformed("malformed UnaryOp payload")
  let opNode = payload.elems[0]
  if opNode.kind == JString and opNode.str == "Not":
    return decodeUnaryOpNotAssign(w, destNode, payload.elems[1], dest)
  if opNode.kind == JObject and soleKey(opNode) == "Cast":
    return decodeUnaryOpCastAssign(w, destNode, opNode, payload.elems[1], dest)
  let negForm = jField(opNode, "Neg")
  if soleKey(opNode) != "Neg" or negForm.isNil or negForm.kind != JString:
    return unsupported(notUnary & "operator " & shapeName(opNode))
  if negForm.str != "Wrap":
    return unsupported(notUnary & "Neg form '" & negForm.str & "'")
  let argNode = payload.elems[1]
  let argKey = soleKey(argNode)
  if argKey != "Copy" and argKey != "Move":
    return unsupported(notUnary & "operand kind is not a typed place")
  let (oe, argOp) = decodeOperand(argNode, w.localNames, w.interns)
  if oe.err != rceNone: return oe
  let argTyRef = jField(jField(argNode, argKey), "ty")
  if argTyRef.isNil or argTyRef.kind != JObject:
    return malformed("UnaryOp operand without a type annotation")
  if not decodeTypeIsF64(argTyRef, w.interns, w.typeDecls):
    return unsupported(notUnary & "operand type is not f64")
  let destTyRef = jField(destNode, "ty")
  if destTyRef.isNil or destTyRef.kind != JObject:
    return malformed("UnaryOp destination without a type annotation")
  let (dte, destTy) = decodeTypeRef(destTyRef, w.interns, w.typeDecls)
  if dte.err != rceNone:
    return malformed("UnaryOp destination type: " & dte.reason)
  if destTy.kind != rtyFloat:
    return unsupported(notUnary & "destination type is not f64")
  emitAssign(w, dest, RustRvalue(kind: rrvF64Neg, negOperand: argOp))

func decodeDiscriminantAssign(w: var StmtWalker; rvNode: JsonNode;
                              dest: string): Err =
  if w.pending.active:
    return malformed("statement between the checked-add tuple assign " &
      "and its overflow assert/extraction")
  let (de, tagPlace) = decodeTagPlace(jField(rvNode, "Discriminant"),
                                      w.localNames)
  if de.err != rceNone: return de
  emitAssign(w, dest, RustRvalue(kind: rrvUse,
    operand: RustOperand(kind: ropCopy, place: tagPlace)))

func decodeRefReceiverAssign(w: var StmtWalker; destNode, rvNode: JsonNode;
                             dest: string): Err =
  ## v1.83 (issue #986): the measured compiler-inserted method receiver
  ## reborrow `Assign(temp = Ref{place: Projection(Local parent, Deref),
  ## kind: Shared, ptr_metadata: Copy{Projection(Local parent, PtrMetadata)}
  ## | Const{...}})` (charon 0.1.281, heap probe: `&*s`, `&*v`, `&*m`).
  ## It is NOT emitted as a canonical statement: the temp is recorded in
  ## `refTemps` and must be consumed by exactly ONE admitted heap
  ## len/is_empty Call, which lowers to rrvHeapLen/rrvHeapIsEmpty over the
  ## PARENT handle place. `&mut`, non-Deref projections (content reads),
  ## non-shared mutability and non-heap parent types fail closed.
  if w.pending.active:
    return malformed("Ref between the checked-add tuple assign and its " &
      "overflow assert/extraction")
  let notRef = "Ref rvalue outside the closed v1.83 heap receiver shape " &
    "(shared reborrow of one admitted heap handle only): "
  let payload = jField(rvNode, "Ref")
  if payload.isNil or payload.kind != JObject:
    return malformed("malformed Ref rvalue payload")
  let kindNode = jField(payload, "kind")
  if kindNode.kind != JString or kindNode.str != "Shared":
    return unsupported(notRef & "reference kind " & shapeName(kindNode) &
      " (only Shared admitted; &mut / mutation fail closed)")
  let place = jField(payload, "place")
  if place.isNil or place.kind != JObject:
    return malformed("Ref rvalue without a place")
  let pk = jField(place, "kind")
  if pk.isNil or pk.kind != JObject or soleKey(pk) != "Projection":
    return unsupported(notRef & "place kind " & shapeName(pk) &
      " (Deref of a plain local only)")
  let proj = jField(pk, "Projection")
  if proj.kind != JArray or proj.elems.len != 2:
    return malformed("malformed Ref place projection")
  if proj.elems[1].kind != JString or proj.elems[1].str != "Deref":
    return unsupported(notRef & "projection " & shapeName(proj.elems[1]) &
      " (Deref only; content reads fail closed)")
  let base = proj.elems[0]
  let baseKind = jField(base, "kind")
  if baseKind.isNil or baseKind.kind != JObject or
      soleKey(baseKind) != "Local":
    return unsupported(notRef & "base place " & shapeName(baseKind) &
      " (plain local only)")
  let parentIdx = jIdx(jField(baseKind, "Local"))
  let parentName = w.localNames.getOrDefault(parentIdx, "")
  if parentIdx < 0 or parentName.len == 0:
    return malformed("Ref receiver on unknown local index " & $parentIdx)
  let parentTyRef = jField(base, "ty")
  if parentTyRef.isNil or parentTyRef.kind != JObject:
    return unsupported(notRef & "receiver place without a type annotation")
  let (pe, parentTy) = decodeTypeRef(parentTyRef, w.interns, w.typeDecls)
  if pe.err != rceNone: return pe
  if parentTy.kind != rtyRef or not rustHeapHandleSupported(parentTy.typeTag):
    return unsupported(notRef & "receiver type tag '" & parentTy.typeTag &
      "' is not an admitted heap handle shared reference")
  let meta = jField(payload, "ptr_metadata")
  if meta.isNil or meta.kind != JObject or meta.fields.len != 1:
    return malformed("Ref receiver without ptr_metadata")
  let mk = soleKey(meta)
  if mk != "Copy" and mk != "Const":
    return unsupported(notRef & "ptr_metadata kind '" & mk & "'")
  if mk == "Copy":
    let ck = jField(jField(meta, "Copy"), "kind")
    if ck.isNil or ck.kind != JObject or soleKey(ck) != "Projection":
      return unsupported(notRef & "Copy ptr_metadata is not a projection")
    let cp = jField(ck, "Projection")
    if cp.kind != JArray or cp.elems.len != 2 or
        cp.elems[1].kind != JString or cp.elems[1].str != "PtrMetadata" or
        jIdx(jField(jField(cp.elems[0], "kind"), "Local")) != parentIdx:
      return unsupported(notRef & "ptr_metadata projection is not the " &
        "same parent PtrMetadata")
  let destTyRef = jField(destNode, "ty")
  if destTyRef.isNil or destTyRef.kind != JObject:
    return malformed("Ref receiver assignment without a destination type")
  let (de, destTy) = decodeTypeRef(destTyRef, w.interns, w.typeDecls)
  if de.err != rceNone: return de
  if destTy.kind != rtyRef or destTy.typeTag != parentTy.typeTag:
    return unsupported(notRef & "receiver temp type " & destTy.typeTag &
      " differs from the parent handle " & parentTy.typeTag)
  let tempIdx = jIdx(jField(jField(destNode, "kind"), "Local"))
  if tempIdx <= 0:
    return malformed("Ref receiver assignment to a non-temp local")
  if dest in w.assigned:
    return malformed("re-assignment of place '" & dest & "'")
  w.assigned.add(dest)
  w.refTemps[tempIdx] = RefReceiverTemp(parentPlace: parentName,
                                        handleTag: parentTy.typeTag)
  okErr()

func heapOwnerBase(tag: string): string =
  ## v1.83 (issue #986): the nominal base of a heap handle referent spelling:
  ## `alloc::vec::Vec<u8, alloc::alloc::Global>` -> `alloc::vec::Vec`; a
  ## non-generic referent (`str`, `alloc::string::String`) is unchanged.
  let referent = rustHeapHandleReferent(tag)
  let lt = referent.find('<')
  if lt >= 0: referent[0 ..< lt] else: referent

func heapCalleeOwner(fd: JsonNode; interns: LlbcInternTables;
                     typeDecls: JsonNode): tuple[ok: bool, methodName, owner: string] =
  ## v1.83 (issue #986): the measured inherent heap method callee shape
  ## (charon 0.1.281): an item_meta.name path ending in
  ## [{Impl: {Ty: {kind: "InherentImplBlock", skip_binder: <owner>}}},
  ##  {Ident: ["len" | "is_empty", 0]}] with an all-Ident module prefix.
  ## The OWNER nominal path is resolved structurally from skip_binder
  ## (never from the prefix spelling): an Adt payload whose type_decls name
  ## is either the builtin Str name (`str`) or an Ident nominal path.
  ## Anything else -> ok=false (the caller keeps the historical fail-closed
  ## reason).
  let name = jField(jField(fd, "item_meta"), "name")
  if name.isNil or name.kind != JArray or name.elems.len < 3: return
  let lastElem = name.elems[name.elems.len - 1]
  if soleKey(lastElem) != "Ident": return
  let methodName = calleeNameIdent(lastElem)
  if methodName != "len" and methodName != "is_empty": return
  let implElem = name.elems[name.elems.len - 2]
  if soleKey(implElem) != "Impl": return
  let ty = jField(jField(implElem, "Impl"), "Ty")
  if ty.isNil or ty.kind != JObject or
      jStr(jField(ty, "kind"), "") != "InherentImplBlock": return
  let sb = jField(ty, "skip_binder")
  var payload: JsonNode = nil
  if not sb.isNil and sb.kind == JObject and sb.fields.len == 1:
    if sb.fields.hasKey("Deduplicated"):
      let vid = jIdx(jField(sb, "Deduplicated"))
      if vid < 0: return
      payload = interns.types.getOrDefault(vid)
    elif sb.fields.hasKey("Value"):
      let v = jField(sb, "Value")
      if not v.isNil and v.kind == JArray and v.elems.len == 2:
        payload = v.elems[1]
  if payload.isNil or payload.kind != JObject: return
  let adt = jField(payload, "Adt")
  if adt.isNil or adt.kind != JObject: return
  let adtId = jIdx(jField(adt, "id"))
  if adtId < 0 or typeDecls.isNil or typeDecls.kind != JArray or
      adtId >= typeDecls.elems.len: return
  let td = typeDecls.elems[adtId]
  if td.isNil or td.kind != JObject: return
  let defId = jIdx(jField(td, "def_id"))
  if defId >= 0 and defId != adtId: return
  let tname = jField(jField(td, "item_meta"), "name")
  var owner = ""
  if isStrBuiltinName(tname):
    owner = rustStrBuiltinTypeTag()
  else:
    let (oe, pth) = decodeNominalPath(tname, "heap impl owner")
    if oe.err != rceNone: return
    owner = pth
  for i in 0 ..< name.elems.len - 2:
    if soleKey(name.elems[i]) != "Ident": return
  (true, methodName, owner)

func decodeHeapCall(w: var StmtWalker; callPayload: JsonNode; fd: JsonNode;
                    genIsObject: bool): tuple[handled: bool, err: Err] =
  ## v1.83 (issue #986): the measured inherent `len(&self)` / `is_empty(&self)`
  ## Call on an admitted heap handle (charon 0.1.281, heap probe):
  ##   Call{ Regular{Fun i, generics: ...}, args: [Move Local temp],
  ##         dest: Local0, safety: Inherit }
  ## where temp is the pending receiver reborrow of a parent handle place
  ## whose referent base equals the callee's resolved owner path, and dest
  ## is usize (len) or bool (is_empty). Lowers to rrvHeapLen / rrvHeapIsEmpty
  ## over the PARENT handle place. Every deviation fails closed.
  let (isHeap, methodName, owner) = heapCalleeOwner(fd, w.interns, w.typeDecls)
  if not isHeap: return (false, okErr())
  let notHeap = "heap Call outside the closed v1.83 shape: "
  if not genIsObject: return (true, malformed("Call target without generics object"))
  if jStr(jField(callPayload, "safety"), "") != "Inherit":
    return (true, unsupported(notHeap & "safety is not Inherit"))
  let args = jField(callPayload, "args")
  if args.isNil or args.kind != JArray or args.elems.len != 1:
    return (true, unsupported(notHeap & "argument count is not 1"))
  let argNode = args.elems[0]
  if soleKey(argNode) != "Move":
    return (true, unsupported(notHeap & "argument kind " & shapeName(argNode) &
      " (the measured receiver temp Move only)"))
  let argPayload = jField(argNode, "Move")
  let argKind = jField(argPayload, "kind")
  if argKind.isNil or argKind.kind != JObject or soleKey(argKind) != "Local":
    return (true, unsupported(notHeap & "argument place is not a plain local"))
  let tempIdx = jIdx(jField(argKind, "Local"))
  if not w.refTemps.hasKey(tempIdx):
    return (true, unsupported(notHeap & "argument is not the pending " &
      "shared receiver reborrow temp of a heap handle"))
  let temp = w.refTemps.getOrDefault(tempIdx)
  if heapOwnerBase(temp.handleTag) != owner:
    return (true, unsupported(notHeap & "callee owner '" & owner &
      "' does not match receiver handle '" & temp.handleTag & "'"))
  let destNode = jField(callPayload, "dest")
  let (dpe, dest) = plainPlace(destNode, w.localNames)
  if dpe.err != rceNone: return (true, dpe)
  let destTyRef = jField(destNode, "ty")
  if destTyRef.isNil or destTyRef.kind != JObject:
    return (true, malformed("heap Call destination without a type annotation"))
  let (dte, destTy) = decodeTypeRef(destTyRef, w.interns, w.typeDecls)
  if dte.err != rceNone: return (true, malformed("heap Call destination type: " &
    dte.reason))
  let outRef = jField(jField(fd, "signature"), "output")
  let (ote, outTy) = decodeTypeRef(outRef, w.interns, w.typeDecls)
  if ote.err != rceNone:
    return (true, malformed("heap callee output type: " & ote.reason))
  let operand = RustOperand(kind: ropMove, place: temp.parentPlace)
  if methodName == "len":
    if destTy.kind != rtyInt or destTy.widthBits != 64 or
        outTy.kind != rtyInt or outTy.widthBits != 64:
      return (true, unsupported(notHeap & "len result is not usize (u64)"))
    w.refTemps.del(tempIdx)
    w.consumedTemps.add(tempIdx)
    return (true, emitAssign(w, dest, RustRvalue(kind: rrvHeapLen,
      heapLenOperand: operand)))
  if destTy.kind != rtyBool or outTy.kind != rtyBool:
    return (true, unsupported(notHeap & "is_empty result is not bool"))
  w.refTemps.del(tempIdx)
  w.consumedTemps.add(tempIdx)
  (true, emitAssign(w, dest, RustRvalue(kind: rrvHeapIsEmpty,
    heapIsEmptyOperand: operand)))

func decodeAssign(w: var StmtWalker; destNode, rvNode: JsonNode): Err =
  let (de, dest) = plainPlace(destNode, w.localNames)
  if de.err != rceNone: return de
  if rvNode.isNil or rvNode.kind != JObject or rvNode.fields.len != 1:
    return malformed("malformed rvalue " & shapeName(rvNode))
  let rvKey = soleKey(rvNode)
  case rvKey
  of "Use":
    decodeUseAssign(w, destNode, rvNode, dest)
  of "BinaryOp":
    decodeBinaryOpAssign(w, destNode, rvNode, dest)
  of "Discriminant":
    decodeDiscriminantAssign(w, rvNode, dest)
  of "UnaryOp":
    decodeUnaryOpAssign(w, destNode, rvNode, dest)
  of "Ref":
    decodeRefReceiverAssign(w, destNode, rvNode, dest)
  else:
    unsupported("rvalue kind '" & rvKey &
      "' outside the closed v1 grammar (Use/BinaryOp/Discriminant only)")

func decodeAssert(w: var StmtWalker; node: JsonNode): Err =
  ## The overflow check of the pending checked-add. Emits NO canonical
  ## statement; records the failureMode TOOL-LAYER fact.
  if not (w.pending.active and not w.pending.assertSeen):
    return unsupported("Assert outside the checked-add pattern " &
      "(the closed v1 grammar has no standalone assert)")
  let inner = jField(node, "assert")
  if inner.isNil or inner.kind != JObject:
    return malformed("Assert without assert payload")
  if not matchMoveProjField(jField(inner, "cond"), w.pending.tupleLocal, 1):
    return unsupported("Assert condition " & shapeName(jField(inner, "cond")) &
      " is not the checked-add overflow flag (Move Projection Field 1)")
  let expected = jField(inner, "expected")
  if not isBool(expected, false):
    return unsupported("Assert expected=" & shapeName(expected) &
      " outside the measured checked-add shape (== false)")
  let checkKind = jField(inner, "check_kind")
  let overflowOps = jField(checkKind, "Overflow")
  let firstOp = jAt(overflowOps, 0)
  if checkKind.isNil or overflowOps.isNil or overflowOps.kind != JArray or
      firstOp.isNil or firstOp.kind != JObject or
      not firstOp.fields.hasKey("Add"):
    return unsupported("Assert check_kind " & shapeName(checkKind) &
      " outside the measured checked-add shape (Overflow(Add, …))")
  let onFailure = jField(node, "on_failure")
  let panicPayload = jField(onFailure, "Panic")
  if onFailure.isNil or onFailure.kind != JObject or
      onFailure.fields.len != 1 or panicPayload.isNil or
      panicPayload.kind != JNull:
    return unsupported("on_failure " & shapeName(onFailure) &
      " outside the measured checked-add shape ({\"Panic\": null})")
  w.c.failureMode = rfmPanicOnOverflowObserved
  let onUnwind = jField(node, "on_unwind")
  if not onUnwind.isNil:
    let unwindSts = jField(onUnwind, "statements")
    if onUnwind.kind != JObject or unwindSts.isNil or unwindSts.kind != JArray:
      return malformed("malformed on_unwind block")
    for i in 0 ..< unwindSts.elems.len:
      let stKindNode = jField(unwindSts.elems[i], "kind")
      if stKindNode.isNil or stKindNode.kind != JString or
          stKindNode.str != "UnwindResume":
        return unsupported("unwind handler statement " &
          shapeName(stKindNode) &
          " outside the measured shape (UnwindResume only)")
  w.pending.assertSeen = true
  okErr()

func calleeNameIdent(elem: JsonNode): string =
  ## The Ident segment string of one name-path element ("" when the element
  ## is not the measured {Ident: [str, disambiguator]} shape).
  if elem.isNil or elem.kind != JObject or soleKey(elem) != "Ident":
    return ""
  let ident = jField(elem, "Ident")
  if ident.isNil or ident.kind != JArray or ident.elems.len != 2 or
      ident.elems[0].isNil or ident.elems[0].kind != JString:
    return ""
  ident.elems[0].str

func decodeTypeIsF64(tref: JsonNode; interns: LlbcInternTables;
                     typeDecls: JsonNode): bool =
  let (e, ty) = decodeTypeRef(tref, interns, typeDecls)
  e.err == rceNone and ty.kind == rtyFloat

func isInherentF64ImplElem(elem: JsonNode; interns: LlbcInternTables;
                           typeDecls: JsonNode): bool =
  ## The measured inherent-impl name-path element for `impl f64`:
  ##   {Impl: {Ty: {kind: "InherentImplBlock", skip_binder: <f64 type ref>}}}
  ## (charon 0.1.281, f64 probe: core::f64::<impl f64>::is_finite).
  if soleKey(elem) != "Impl": return false
  let implObj = jField(elem, "Impl")
  if soleKey(implObj) != "Ty": return false
  let ty = jField(implObj, "Ty")
  if ty.isNil or ty.kind != JObject: return false
  if jStr(jField(ty, "kind"), "") != "InherentImplBlock": return false
  decodeTypeIsF64(jField(ty, "skip_binder"), interns, typeDecls)

func isCoreF64IntrinsicCallee(w: StmtWalker; fd: JsonNode;
                              intrinsic: string): bool =
  ## The opaque std intrinsics the v1.9-v1.18 Call admission recognizes
  ## (issue #984): core::f64::<impl f64>::<intrinsic> for the closed set
  ## {is_finite, is_nan, is_infinite, is_sign_negative, is_sign_positive,
  ## is_normal, is_subnormal}. v1.19 adds the measured f64::abs through the
  ## separate isCoreF64AbsCallee (same name path, f64 output instead of
  ## bool); v1.20 adds f64::to_bits (f64 input, u64 output) and
  ## f64::from_bits (u64 input, f64 output) through dedicated predicates.
  ## Measured charon 0.1.281 name
  ## path:
  ## [Ident core, Ident f64, Impl{Ty InherentImplBlock f64}, Ident intrinsic],
  ## body "Opaque" (the pinned toolchain's own definition - never a user body
  ## that we would silently ignore) and the measured signature (safe Rust ABI,
  ## non-variadic, inputs=[F64], output=Bool). Every other callee is rejected
  ## fail-closed by the caller.
  if fd.isNil or fd.kind != JObject: return false
  let meta = jField(fd, "item_meta")
  if meta.isNil or meta.kind != JObject: return false
  let name = jField(meta, "name")
  if name.isNil or name.kind != JArray or name.elems.len != 4: return false
  if calleeNameIdent(name.elems[0]) != "core": return false
  if calleeNameIdent(name.elems[1]) != "f64": return false
  if not isInherentF64ImplElem(name.elems[2], w.interns, w.typeDecls):
    return false
  if calleeNameIdent(name.elems[3]) != intrinsic: return false
  let body = jField(fd, "body")
  if body.isNil or body.kind != JString or body.str != "Opaque":
    return false
  let sig = jField(fd, "signature")
  if sig.isNil or sig.kind != JObject: return false
  if isBool(jField(sig, "is_unsafe"), true): return false
  if jStr(jField(sig, "abi"), "") != "Rust": return false
  if isBool(jField(sig, "is_variadic"), true): return false
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray or inputs.elems.len != 1:
    return false
  if not decodeTypeIsF64(inputs.elems[0], w.interns, w.typeDecls):
    return false
  let (oe, outTy) = decodeTypeRef(jField(sig, "output"), w.interns,
                                  w.typeDecls)
  oe.err == rceNone and outTy.kind == rtyBool

func isCoreF64IsFiniteCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.9 (issue #984): the measured f64::is_finite intrinsic callee.
  isCoreF64IntrinsicCallee(w, fd, "is_finite")

func isCoreF64IsNanCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.10 (issue #984): the measured f64::is_nan intrinsic callee.
  isCoreF64IntrinsicCallee(w, fd, "is_nan")

func isCoreF64IsInfiniteCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.11 (issue #984): the measured f64::is_infinite intrinsic callee.
  isCoreF64IntrinsicCallee(w, fd, "is_infinite")

func isCoreF64IsSignNegativeCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.13 (issue #984): the measured f64::is_sign_negative intrinsic callee.
  isCoreF64IntrinsicCallee(w, fd, "is_sign_negative")

func isCoreF64IsSignPositiveCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.16 (issue #984): the measured f64::is_sign_positive intrinsic callee.
  isCoreF64IntrinsicCallee(w, fd, "is_sign_positive")

func isCoreF64IsNormalCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.18 (issue #984): the measured f64::is_normal intrinsic callee.
  isCoreF64IntrinsicCallee(w, fd, "is_normal")

func isCoreF64IsSubnormalCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.18 (issue #984): the measured f64::is_subnormal intrinsic callee.
  isCoreF64IntrinsicCallee(w, fd, "is_subnormal")

func isCoreF64AbsCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.19 (issue #984): the measured f64::abs intrinsic callee: the same
  ## opaque shape as the bool-returning intrinsics, but the measured output
  ## type is F64 (not Bool), so this is a separate closed predicate.
  if fd.isNil or fd.kind != JObject: return false
  let meta = jField(fd, "item_meta")
  if meta.isNil or meta.kind != JObject: return false
  let name = jField(meta, "name")
  if name.isNil or name.kind != JArray or name.elems.len != 4: return false
  if calleeNameIdent(name.elems[0]) != "core": return false
  if calleeNameIdent(name.elems[1]) != "f64": return false
  if not isInherentF64ImplElem(name.elems[2], w.interns, w.typeDecls):
    return false
  if calleeNameIdent(name.elems[3]) != "abs": return false
  let body = jField(fd, "body")
  if body.isNil or body.kind != JString or body.str != "Opaque":
    return false
  let sig = jField(fd, "signature")
  if sig.isNil or sig.kind != JObject: return false
  if isBool(jField(sig, "is_unsafe"), true): return false
  if jStr(jField(sig, "abi"), "") != "Rust": return false
  if isBool(jField(sig, "is_variadic"), true): return false
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray or inputs.elems.len != 1:
    return false
  if not decodeTypeIsF64(inputs.elems[0], w.interns, w.typeDecls):
    return false
  let (oe, outTy) = decodeTypeRef(jField(sig, "output"), w.interns,
                                  w.typeDecls)
  oe.err == rceNone and outTy.kind == rtyFloat

func isCoreF64NegTraitCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.44 (issue #984): the measured `f64::neg` trait-method callee (charon
  ## 0.1.281, `0.5_f64.neg()`): the opaque
  ## `core::ops::arith::<impl Neg for f64>::neg` whose item_meta.name is the
  ## FIVE-element path [Ident core, Ident ops, Ident arith, Impl{Trait: ti},
  ## Ident neg]. The trait impl entry must be pinned (def_id == index, not
  ## negative, src Normal, monomorphic impl generics), its impl_trait must
  ## pin trait_decls to the nominal path core::ops::arith::Neg with a
  ## Self-only trait reference whose Self type decodes to f64, and the
  ## signature must be safe Rust, non-variadic, inputs=[F64], output=F64.
  ## Every other shape fails closed.
  if fd.isNil or fd.kind != JObject: return false
  let meta = jField(fd, "item_meta")
  if meta.isNil or meta.kind != JObject: return false
  let name = jField(meta, "name")
  if name.isNil or name.kind != JArray or name.elems.len != 5: return false
  if calleeNameIdent(name.elems[0]) != "core": return false
  if calleeNameIdent(name.elems[1]) != "ops": return false
  if calleeNameIdent(name.elems[2]) != "arith": return false
  if calleeNameIdent(name.elems[4]) != "neg": return false
  let implElem = name.elems[3]
  let implObj = jField(implElem, "Impl")
  if implObj.isNil or implObj.kind != JObject or soleKey(implObj) != "Trait":
    return false
  let ti = jIdx(jField(implObj, "Trait"))
  let impls = w.traitImpls
  if ti < 0 or impls.isNil or impls.kind != JArray or ti >= impls.elems.len:
    return false
  let te = impls.elems[ti]
  if te.isNil or te.kind != JObject: return false
  let defId = jIdx(jField(te, "def_id"))
  if defId >= 0 and defId != ti: return false
  if isBool(jField(te, "is_negative"), true): return false
  if jStr(jField(te, "src"), "") != "Normal": return false
  let it = jField(te, "impl_trait")
  if it.isNil or it.kind != JObject: return false
  let traitId = jIdx(jField(it, "id"))
  let decls = w.traitDecls
  if traitId < 0 or decls.isNil or decls.kind != JArray or
      traitId >= decls.elems.len:
    return false
  let td = decls.elems[traitId]
  if td.isNil or td.kind != JObject: return false
  let tdDefId = jIdx(jField(td, "def_id"))
  if tdDefId >= 0 and tdDefId != traitId: return false
  let (tre, traitPath) =
    decodeNominalPath(jField(jField(td, "item_meta"), "name"), "trait decl")
  if tre.err != rceNone or traitPath != "core::ops::arith::Neg": return false
  let itGenerics = jField(it, "generics")
  if itGenerics.isNil or itGenerics.kind != JObject: return false
  let traitTypes = jField(itGenerics, "types")
  if traitTypes.isNil or traitTypes.kind != JArray or
      traitTypes.elems.len != 1:
    return false
  for extraKey, extra in itGenerics.fields:
    if extra.kind != JArray: return false
    if extraKey != "types" and extra.elems.len > 0: return false
  let selfRef = traitTypes.elems[0]
  var selfPayload: JsonNode = nil
  if selfRef.kind == JObject and selfRef.fields.len == 1 and
      selfRef.fields.hasKey("Deduplicated"):
    let vid = jIdx(jField(selfRef, "Deduplicated"))
    if vid >= 0:
      selfPayload = w.interns.types.getOrDefault(vid)
  if selfPayload.isNil or selfPayload.kind != JObject: return false
  let sp = jField(selfPayload, "Scalar")
  if sp.isNil or sp.kind != JObject: return false
  let sf = jField(sp, "Float")
  if sf.isNil or sf.kind != JString or sf.str != "F64": return false
  let body = jField(fd, "body")
  if body.isNil or body.kind != JString or body.str != "Opaque": return false
  let sig = jField(fd, "signature")
  if sig.isNil or sig.kind != JObject: return false
  if isBool(jField(sig, "is_unsafe"), true): return false
  if jStr(jField(sig, "abi"), "") != "Rust": return false
  if isBool(jField(sig, "is_variadic"), true): return false
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray or inputs.elems.len != 1:
    return false
  if not decodeTypeIsF64(inputs.elems[0], w.interns, w.typeDecls):
    return false
  let (oe, outTy) = decodeTypeRef(jField(sig, "output"), w.interns,
                                  w.typeDecls)
  oe.err == rceNone and outTy.kind == rtyFloat

func isCoreF64ToBitsCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.20 (issue #984): the measured f64::to_bits intrinsic callee: opaque
  ## core::f64::<impl f64>::to_bits, safe Rust ABI, non-variadic,
  ## inputs=[F64], output=U64.
  if fd.isNil or fd.kind != JObject: return false
  let meta = jField(fd, "item_meta")
  if meta.isNil or meta.kind != JObject: return false
  let name = jField(meta, "name")
  if name.isNil or name.kind != JArray or name.elems.len != 4: return false
  if calleeNameIdent(name.elems[0]) != "core": return false
  if calleeNameIdent(name.elems[1]) != "f64": return false
  if not isInherentF64ImplElem(name.elems[2], w.interns, w.typeDecls):
    return false
  if calleeNameIdent(name.elems[3]) != "to_bits": return false
  let body = jField(fd, "body")
  if body.isNil or body.kind != JString or body.str != "Opaque":
    return false
  let sig = jField(fd, "signature")
  if sig.isNil or sig.kind != JObject: return false
  if isBool(jField(sig, "is_unsafe"), true): return false
  if jStr(jField(sig, "abi"), "") != "Rust": return false
  if isBool(jField(sig, "is_variadic"), true): return false
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray or inputs.elems.len != 1:
    return false
  if not decodeTypeIsF64(inputs.elems[0], w.interns, w.typeDecls):
    return false
  let (oe, outTy) = decodeTypeRef(jField(sig, "output"), w.interns,
                                  w.typeDecls)
  oe.err == rceNone and outTy.kind == rtyInt and outTy.widthBits == 64

func isCoreF64FromBitsCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.20 (issue #984): the measured f64::from_bits intrinsic callee:
  ## opaque core::f64::<impl f64>::from_bits, safe Rust ABI, non-variadic,
  ## inputs=[U64], output=F64.
  if fd.isNil or fd.kind != JObject: return false
  let meta = jField(fd, "item_meta")
  if meta.isNil or meta.kind != JObject: return false
  let name = jField(meta, "name")
  if name.isNil or name.kind != JArray or name.elems.len != 4: return false
  if calleeNameIdent(name.elems[0]) != "core": return false
  if calleeNameIdent(name.elems[1]) != "f64": return false
  if not isInherentF64ImplElem(name.elems[2], w.interns, w.typeDecls):
    return false
  if calleeNameIdent(name.elems[3]) != "from_bits": return false
  let body = jField(fd, "body")
  if body.isNil or body.kind != JString or body.str != "Opaque":
    return false
  let sig = jField(fd, "signature")
  if sig.isNil or sig.kind != JObject: return false
  if isBool(jField(sig, "is_unsafe"), true): return false
  if jStr(jField(sig, "abi"), "") != "Rust": return false
  if isBool(jField(sig, "is_variadic"), true): return false
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray or inputs.elems.len != 1:
    return false
  let (ie, inTy) = decodeTypeRef(inputs.elems[0], w.interns, w.typeDecls)
  if ie.err != rceNone or inTy.kind != rtyInt or inTy.widthBits != 64:
    return false
  let (oe, outTy) = decodeTypeRef(jField(sig, "output"), w.interns,
                                  w.typeDecls)
  oe.err == rceNone and outTy.kind == rtyFloat

func isCoreF64CopysignCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.23 (issue #984): the measured f64::copysign intrinsic callee:
  ## opaque core::f64::<impl f64>::copysign, safe Rust ABI, non-variadic,
  ## inputs=[F64, F64], output=F64.
  if fd.isNil or fd.kind != JObject: return false
  let meta = jField(fd, "item_meta")
  if meta.isNil or meta.kind != JObject: return false
  let name = jField(meta, "name")
  if name.isNil or name.kind != JArray or name.elems.len != 4: return false
  if calleeNameIdent(name.elems[0]) != "core": return false
  if calleeNameIdent(name.elems[1]) != "f64": return false
  if not isInherentF64ImplElem(name.elems[2], w.interns, w.typeDecls):
    return false
  if calleeNameIdent(name.elems[3]) != "copysign": return false
  let body = jField(fd, "body")
  if body.isNil or body.kind != JString or body.str != "Opaque":
    return false
  let sig = jField(fd, "signature")
  if sig.isNil or sig.kind != JObject: return false
  if isBool(jField(sig, "is_unsafe"), true): return false
  if jStr(jField(sig, "abi"), "") != "Rust": return false
  if isBool(jField(sig, "is_variadic"), true): return false
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray or inputs.elems.len != 2:
    return false
  for i in 0 ..< 2:
    if not decodeTypeIsF64(inputs.elems[i], w.interns, w.typeDecls):
      return false
  let (oe, outTy) = decodeTypeRef(jField(sig, "output"), w.interns,
                                  w.typeDecls)
  oe.err == rceNone and outTy.kind == rtyFloat

func isCoreF64SignumCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.25 (issue #984): the measured f64::signum intrinsic callee: opaque
  ## core::f64::<impl f64>::signum, safe Rust ABI, non-variadic,
  ## inputs=[F64], output=F64.
  if fd.isNil or fd.kind != JObject: return false
  let meta = jField(fd, "item_meta")
  if meta.isNil or meta.kind != JObject: return false
  let name = jField(meta, "name")
  if name.isNil or name.kind != JArray or name.elems.len != 4: return false
  if calleeNameIdent(name.elems[0]) != "core": return false
  if calleeNameIdent(name.elems[1]) != "f64": return false
  if not isInherentF64ImplElem(name.elems[2], w.interns, w.typeDecls):
    return false
  if calleeNameIdent(name.elems[3]) != "signum": return false
  let body = jField(fd, "body")
  if body.isNil or body.kind != JString or body.str != "Opaque":
    return false
  let sig = jField(fd, "signature")
  if sig.isNil or sig.kind != JObject: return false
  if isBool(jField(sig, "is_unsafe"), true): return false
  if jStr(jField(sig, "abi"), "") != "Rust": return false
  if isBool(jField(sig, "is_variadic"), true): return false
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray or inputs.elems.len != 1:
    return false
  if not decodeTypeIsF64(inputs.elems[0], w.interns, w.typeDecls):
    return false
  let (oe, outTy) = decodeTypeRef(jField(sig, "output"), w.interns,
                                  w.typeDecls)
  oe.err == rceNone and outTy.kind == rtyFloat

func isCoreF64MaxCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.27 (issue #984): the measured f64::max intrinsic callee: opaque
  ## core::f64::<impl f64>::max, safe Rust ABI, non-variadic,
  ## inputs=[F64, F64], output=F64.
  if fd.isNil or fd.kind != JObject: return false
  let meta = jField(fd, "item_meta")
  if meta.isNil or meta.kind != JObject: return false
  let name = jField(meta, "name")
  if name.isNil or name.kind != JArray or name.elems.len != 4: return false
  if calleeNameIdent(name.elems[0]) != "core": return false
  if calleeNameIdent(name.elems[1]) != "f64": return false
  if not isInherentF64ImplElem(name.elems[2], w.interns, w.typeDecls):
    return false
  if calleeNameIdent(name.elems[3]) != "max": return false
  let body = jField(fd, "body")
  if body.isNil or body.kind != JString or body.str != "Opaque":
    return false
  let sig = jField(fd, "signature")
  if sig.isNil or sig.kind != JObject: return false
  if isBool(jField(sig, "is_unsafe"), true): return false
  if jStr(jField(sig, "abi"), "") != "Rust": return false
  if isBool(jField(sig, "is_variadic"), true): return false
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray or inputs.elems.len != 2:
    return false
  for i in 0 ..< 2:
    if not decodeTypeIsF64(inputs.elems[i], w.interns, w.typeDecls):
      return false
  let (oe, outTy) = decodeTypeRef(jField(sig, "output"), w.interns,
                                  w.typeDecls)
  oe.err == rceNone and outTy.kind == rtyFloat

func isCoreF64MinCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.27 (issue #984): the measured f64::min intrinsic callee: opaque
  ## core::f64::<impl f64>::min, safe Rust ABI, non-variadic,
  ## inputs=[F64, F64], output=F64.
  if fd.isNil or fd.kind != JObject: return false
  let meta = jField(fd, "item_meta")
  if meta.isNil or meta.kind != JObject: return false
  let name = jField(meta, "name")
  if name.isNil or name.kind != JArray or name.elems.len != 4: return false
  if calleeNameIdent(name.elems[0]) != "core": return false
  if calleeNameIdent(name.elems[1]) != "f64": return false
  if not isInherentF64ImplElem(name.elems[2], w.interns, w.typeDecls):
    return false
  if calleeNameIdent(name.elems[3]) != "min": return false
  let body = jField(fd, "body")
  if body.isNil or body.kind != JString or body.str != "Opaque":
    return false
  let sig = jField(fd, "signature")
  if sig.isNil or sig.kind != JObject: return false
  if isBool(jField(sig, "is_unsafe"), true): return false
  if jStr(jField(sig, "abi"), "") != "Rust": return false
  if isBool(jField(sig, "is_variadic"), true): return false
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray or inputs.elems.len != 2:
    return false
  for i in 0 ..< 2:
    if not decodeTypeIsF64(inputs.elems[i], w.interns, w.typeDecls):
      return false
  let (oe, outTy) = decodeTypeRef(jField(sig, "output"), w.interns,
                                  w.typeDecls)
  oe.err == rceNone and outTy.kind == rtyFloat

func isCoreF64NextUpCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.28 (issue #984): the measured f64::next_up intrinsic callee: opaque
  ## core::f64::<impl f64>::next_up, safe Rust ABI, non-variadic,
  ## inputs=[F64], output=F64.
  if fd.isNil or fd.kind != JObject: return false
  let meta = jField(fd, "item_meta")
  if meta.isNil or meta.kind != JObject: return false
  let name = jField(meta, "name")
  if name.isNil or name.kind != JArray or name.elems.len != 4: return false
  if calleeNameIdent(name.elems[0]) != "core": return false
  if calleeNameIdent(name.elems[1]) != "f64": return false
  if not isInherentF64ImplElem(name.elems[2], w.interns, w.typeDecls):
    return false
  if calleeNameIdent(name.elems[3]) != "next_up": return false
  let body = jField(fd, "body")
  if body.isNil or body.kind != JString or body.str != "Opaque":
    return false
  let sig = jField(fd, "signature")
  if sig.isNil or sig.kind != JObject: return false
  if isBool(jField(sig, "is_unsafe"), true): return false
  if jStr(jField(sig, "abi"), "") != "Rust": return false
  if isBool(jField(sig, "is_variadic"), true): return false
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray or inputs.elems.len != 1:
    return false
  if not decodeTypeIsF64(inputs.elems[0], w.interns, w.typeDecls):
    return false
  let (oe, outTy) = decodeTypeRef(jField(sig, "output"), w.interns,
                                  w.typeDecls)
  oe.err == rceNone and outTy.kind == rtyFloat

func isCoreF64NextDownCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.28 (issue #984): the measured f64::next_down intrinsic callee: opaque
  ## core::f64::<impl f64>::next_down, safe Rust ABI, non-variadic,
  ## inputs=[F64], output=F64.
  if fd.isNil or fd.kind != JObject: return false
  let meta = jField(fd, "item_meta")
  if meta.isNil or meta.kind != JObject: return false
  let name = jField(meta, "name")
  if name.isNil or name.kind != JArray or name.elems.len != 4: return false
  if calleeNameIdent(name.elems[0]) != "core": return false
  if calleeNameIdent(name.elems[1]) != "f64": return false
  if not isInherentF64ImplElem(name.elems[2], w.interns, w.typeDecls):
    return false
  if calleeNameIdent(name.elems[3]) != "next_down": return false
  let body = jField(fd, "body")
  if body.isNil or body.kind != JString or body.str != "Opaque":
    return false
  let sig = jField(fd, "signature")
  if sig.isNil or sig.kind != JObject: return false
  if isBool(jField(sig, "is_unsafe"), true): return false
  if jStr(jField(sig, "abi"), "") != "Rust": return false
  if isBool(jField(sig, "is_variadic"), true): return false
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray or inputs.elems.len != 1:
    return false
  if not decodeTypeIsF64(inputs.elems[0], w.interns, w.typeDecls):
    return false
  let (oe, outTy) = decodeTypeRef(jField(sig, "output"), w.interns,
                                  w.typeDecls)
  oe.err == rceNone and outTy.kind == rtyFloat

func isCoreF64ClampCallee(w: StmtWalker; fd: JsonNode): bool =
  ## v1.30 (issue #984): the measured f64::clamp intrinsic callee: opaque
  ## core::f64::<impl f64>::clamp, safe Rust ABI, non-variadic,
  ## inputs=[F64, F64, F64], output=F64.
  if fd.isNil or fd.kind != JObject: return false
  let meta = jField(fd, "item_meta")
  if meta.isNil or meta.kind != JObject: return false
  let name = jField(meta, "name")
  if name.isNil or name.kind != JArray or name.elems.len != 4: return false
  if calleeNameIdent(name.elems[0]) != "core": return false
  if calleeNameIdent(name.elems[1]) != "f64": return false
  if not isInherentF64ImplElem(name.elems[2], w.interns, w.typeDecls):
    return false
  if calleeNameIdent(name.elems[3]) != "clamp": return false
  let body = jField(fd, "body")
  if body.isNil or body.kind != JString or body.str != "Opaque":
    return false
  let sig = jField(fd, "signature")
  if sig.isNil or sig.kind != JObject: return false
  if isBool(jField(sig, "is_unsafe"), true): return false
  if jStr(jField(sig, "abi"), "") != "Rust": return false
  if isBool(jField(sig, "is_variadic"), true): return false
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray or inputs.elems.len != 3:
    return false
  for i in 0 ..< 3:
    if not decodeTypeIsF64(inputs.elems[i], w.interns, w.typeDecls):
      return false
  let (oe, outTy) = decodeTypeRef(jField(sig, "output"), w.interns,
                                  w.typeDecls)
  oe.err == rceNone and outTy.kind == rtyFloat

func f64CallIntrinsic(w: StmtWalker; fd: JsonNode): string =
  ## v1.9-v1.23 (issue #984): the ONE closed classification of a Call callee.
  ## Returns the admitted intrinsic name, or "" when no dedicated predicate
  ## matches (the caller then fails closed with the frozen historical reason).
  if isCoreF64IsFiniteCallee(w, fd): return "is_finite"
  if isCoreF64IsNanCallee(w, fd): return "is_nan"
  if isCoreF64IsInfiniteCallee(w, fd): return "is_infinite"
  if isCoreF64IsSignNegativeCallee(w, fd): return "is_sign_negative"
  if isCoreF64IsSignPositiveCallee(w, fd): return "is_sign_positive"
  if isCoreF64IsNormalCallee(w, fd): return "is_normal"
  if isCoreF64IsSubnormalCallee(w, fd): return "is_subnormal"
  if isCoreF64AbsCallee(w, fd): return "abs"
  if isCoreF64NegTraitCallee(w, fd): return "neg"
  if isCoreF64ToBitsCallee(w, fd): return "to_bits"
  if isCoreF64FromBitsCallee(w, fd): return "from_bits"
  if isCoreF64CopysignCallee(w, fd): return "copysign"
  if isCoreF64SignumCallee(w, fd): return "signum"
  if isCoreF64MaxCallee(w, fd): return "max"
  if isCoreF64MinCallee(w, fd): return "min"
  if isCoreF64NextUpCallee(w, fd): return "next_up"
  if isCoreF64NextDownCallee(w, fd): return "next_down"
  if isCoreF64ClampCallee(w, fd): return "clamp"
  ""

func freeCalleeKey(ctx: LlbcDeclCtx; fd: JsonNode): string =
  ## v1.95 (issue #983): the closed structured callee key of a FREE function
  ## decl (the addressable callee form of an interprocedural call): an
  ## Ident-only name path (at least two segments: module + function) with an
  ## OPTIONAL single trailing `Instantiated` element (the monomorphized
  ## `<module>::<fn>::<T1, T2>` spelling with closed type arguments, validated
  ## by decodeInstantiatedNameElement). "" for every other shape (impl
  ## methods, Builtin, malformed, unsupported type arguments) — the caller
  ## then fails closed with the historical Call reason.
  let name = jField(jField(fd, "item_meta"), "name")
  if name.isNil or name.kind != JArray or name.elems.len < 2:
    return ""
  var parts: seq[string] = @[]
  var instArgs: seq[RustType] = @[]
  var instSeen = false
  for i in 0 ..< name.elems.len:
    let elem = name.elems[i]
    let key = soleKey(elem)
    if key == "Ident":
      if instSeen: return ""
      let ident = jField(elem, "Ident")
      if ident.isNil or ident.kind != JArray or ident.elems.len != 2 or
          ident.elems[0].isNil or ident.elems[0].kind != JString or
          ident.elems[0].str.len == 0:
        return ""
      parts.add(ident.elems[0].str)
    elif key == "Instantiated":
      if instSeen: return ""
      let (ie, args) = decodeInstantiatedNameElement(elem, i,
        name.elems.len, ctx.interns, ctx.typeDecls)
      if ie.err != rceNone: return ""
      instSeen = true
      instArgs = args
    else:
      return ""
  if parts.len < 2 or parts.len == 0:
    return ""
  result = parts.join("::")
  if instSeen:
    result.add("::<" & instantiatedArgumentsKey(instArgs) & ">")

func callNotAdmittedReason(): string =
  ## Reason prefix for every Call shape the closed v1 grammar refuses
  ## (v1.9-v1.20, issue #984): names the admitted opaque intrinsics.
  "statement kind 'Call' outside the closed v1 grammar " &
    "(the only admitted calls are the opaque intrinsics " &
    "core::f64::<impl f64>::is_finite, core::f64::<impl f64>::is_nan, " &
    "core::f64::<impl f64>::is_infinite, " &
    "core::f64::<impl f64>::is_sign_negative, " &
    "core::f64::<impl f64>::is_sign_positive, " &
    "core::f64::<impl f64>::is_normal, " &
    "core::f64::<impl f64>::is_subnormal, " &
    "core::f64::<impl f64>::abs, " &
    "core::f64::<impl f64>::to_bits, " &
    "core::f64::<impl f64>::from_bits, " &
    "core::f64::<impl f64>::copysign, " &
    "core::f64::<impl f64>::signum, core::f64::<impl f64>::max, " &
    "core::f64::<impl f64>::min, core::f64::<impl f64>::next_up, " &
    "core::f64::<impl f64>::next_down and core::f64::<impl f64>::clamp " &
    "on one to three f64 operands, and the Neg trait method " &
    "core::ops::arith::<impl Neg for f64>::neg on one f64 operand; never " &
    "silently dropped): "

func decodeTwoF64Call(w: var StmtWalker; callPayload: JsonNode;
                      notAdmitted: string; intrinsic: string): Err =
  ## v1.23/v1.27 (issue #984): the measured two-f64-argument intrinsic call
  ## shape (charon 0.1.281): safety Inherit, TWO f64-typed arguments, f64
  ## destination. `copysign` lowers to rrvF64CopySign(magnitude, sign),
  ## `max` to rrvF64Max(lhs, rhs) and `min` to rrvF64Min(lhs, rhs). Every
  ## other shape fails closed.
  let safety = jStr(jField(callPayload, "safety"), "")
  if safety != "Inherit":
    return unsupported(notAdmitted & "safety '" & safety & "'")
  let args = jField(callPayload, "args")
  if args.isNil or args.kind != JArray or args.elems.len != 2:
    return unsupported(notAdmitted & "argument count outside the measured " &
      "two-f64-argument shape")
  var ops: array[2, RustOperand]
  for i in 0 ..< 2:
    let argNode = args.elems[i]
    let (ae, argOp) = decodeOperand(argNode, w.localNames, w.interns)
    if ae.err != rceNone: return ae
    let argKey = soleKey(argNode)
    if argKey == "Const" or argKey == "Constant":
      ## v1.33 (issue #984): an exact f64 constant argument (decoded by
      ## decodeConstOperand; its type is the operand's own ty) is admitted.
      if argOp.ty.kind != rtyFloat:
        return unsupported(notAdmitted & "argument type is not f64")
    else:
      let argPayload = jField(argNode, argKey)
      let argTyRef = jField(argPayload, "ty")
      if argTyRef.isNil:
        return malformed("Call argument without a type annotation")
      if not decodeTypeIsF64(argTyRef, w.interns, w.typeDecls):
        return unsupported(notAdmitted & "argument type is not f64")
    ops[i] = argOp
  let destNode = jField(callPayload, "dest")
  let (de, dest) = plainPlace(destNode, w.localNames)
  if de.err != rceNone: return de
  let destTyRef = jField(destNode, "ty")
  if destTyRef.isNil:
    return malformed("Call destination without a type annotation")
  let (dte, destTy) = decodeTypeRef(destTyRef, w.interns, w.typeDecls)
  if dte.err != rceNone:
    return malformed("Call destination type: " & dte.reason)
  if destTy.kind != rtyFloat:
    return unsupported(notAdmitted & "destination type is not f64")
  if intrinsic == "copysign":
    return emitAssign(w, dest, RustRvalue(kind: rrvF64CopySign,
      copySignMagnitudeOperand: ops[0], copySignSignOperand: ops[1]))
  if intrinsic == "max":
    return emitAssign(w, dest, RustRvalue(kind: rrvF64Max,
      maxLhsOperand: ops[0], maxRhsOperand: ops[1]))
  emitAssign(w, dest, RustRvalue(kind: rrvF64Min,
    minLhsOperand: ops[0], minRhsOperand: ops[1]))

func decodeClampCall(w: var StmtWalker; callPayload: JsonNode;
                     notAdmitted: string): Err =
  ## v1.30 (issue #984): the measured `f64::clamp(x, lo, hi)` intrinsic call
  ## shape (charon 0.1.281): safety Inherit, THREE f64-typed arguments
  ## (x then lo then hi), f64 destination. It lowers to rrvF64Clamp(x, lo, hi).
  ## Every other shape fails closed.
  let safety = jStr(jField(callPayload, "safety"), "")
  if safety != "Inherit":
    return unsupported(notAdmitted & "safety '" & safety & "'")
  let args = jField(callPayload, "args")
  if args.isNil or args.kind != JArray or args.elems.len != 3:
    return unsupported(notAdmitted & "argument count outside the measured " &
      "three-f64-argument shape")
  var ops: array[3, RustOperand]
  for i in 0 ..< 3:
    let argNode = args.elems[i]
    let (ae, argOp) = decodeOperand(argNode, w.localNames, w.interns)
    if ae.err != rceNone: return ae
    let argKey = soleKey(argNode)
    if argKey == "Const" or argKey == "Constant":
      ## v1.33 (issue #984): an exact f64 constant argument is admitted.
      if argOp.ty.kind != rtyFloat:
        return unsupported(notAdmitted & "argument type is not f64")
    else:
      let argPayload = jField(argNode, argKey)
      let argTyRef = jField(argPayload, "ty")
      if argTyRef.isNil:
        return malformed("Call argument without a type annotation")
      if not decodeTypeIsF64(argTyRef, w.interns, w.typeDecls):
        return unsupported(notAdmitted & "argument type is not f64")
    ops[i] = argOp
  let destNode = jField(callPayload, "dest")
  let (de, dest) = plainPlace(destNode, w.localNames)
  if de.err != rceNone: return de
  let destTyRef = jField(destNode, "ty")
  if destTyRef.isNil:
    return malformed("Call destination without a type annotation")
  let (dte, destTy) = decodeTypeRef(destTyRef, w.interns, w.typeDecls)
  if dte.err != rceNone:
    return malformed("Call destination type: " & dte.reason)
  if destTy.kind != rtyFloat:
    return unsupported(notAdmitted & "destination type is not f64")
  emitAssign(w, dest, RustRvalue(kind: rrvF64Clamp, clampLhsOperand: ops[0],
    clampLoOperand: ops[1], clampHiOperand: ops[2]))

func oneArgConstSortOk(argKey, intrinsic: string; argOp: RustOperand):
    tuple[handled: bool, err: Err] =
  ## v1.36-v1.39 (issue #984): the one-argument intrinsic constant-argument
  ## admission. A constant argument is handled for exactly the intrinsics whose
  ## operand position admits an EXACT constant of the operand's own sort
  ## (f64 for signum / next_up / next_down / the seven predicates / to_bits,
  ## u64 for from_bits); a wrong-sort constant fails closed with the named
  ## argument sort prefix. A non-constant argument returns handled=false so
  ## the caller takes the type-annotated place path.
  if argKey != "Const" and argKey != "Constant":
    return (false, okErr())
  let notAdmitted = callNotAdmittedReason()
  if intrinsic in ["abs", "neg", "signum", "next_up", "next_down",
      "is_finite", "is_nan", "is_infinite", "is_sign_negative",
      "is_sign_positive", "is_normal", "is_subnormal", "to_bits"]:
    if argOp.ty.kind != rtyFloat:
      return (true, unsupported(notAdmitted & "argument type is not f64"))
    return (true, okErr())
  if intrinsic == "from_bits":
    if argOp.ty.kind != rtyInt or argOp.ty.widthBits != 64:
      return (true, unsupported(notAdmitted & "argument type is not u64"))
    return (true, okErr())
  (false, okErr())

func sameRustCallSort(a, b: RustType): bool {.raises: [].} =
  ## v1.95 (issue #983): exact closed-sort equality for interprocedural calls
  ## (kind, width, signedness and opaque tag must agree: a u8 callee parameter
  ## only accepts a u8 operand; handles compare by kind + tag). Array parameters
  ## are signature-only in v2.24 and never form a call sort.
  if a.kind == rtyArray or b.kind == rtyArray: return false
  a.kind == b.kind and a.widthBits == b.widthBits and
    a.signedness == b.signedness and a.typeTag == b.typeTag

func decodeInterproceduralCall(w: var StmtWalker; callPayload: JsonNode;
    gen: JsonNode; calleeDecl: JsonNode; calleeIdx, selfFunIdx: int):
    tuple[handled: bool, err: Err]

func validateCallUnwind(node: JsonNode; notAdmitted: string): Err {.raises: [].} =
  ## v1.95 (issue #983): the Call's `on_unwind` block must be the measured
  ## `[UnwindResume]` shape (absent or empty statements allowed); any other
  ## unwind handler statement fails closed with the not-admitted sentence.
  let onUnwind = jField(node, "on_unwind")
  if not onUnwind.isNil:
    let unwindSts = jField(onUnwind, "statements")
    if onUnwind.kind != JObject or unwindSts.isNil or unwindSts.kind != JArray:
      return malformed("malformed on_unwind block")
    for i in 0 ..< unwindSts.elems.len:
      let stKindNode = jField(unwindSts.elems[i], "kind")
      if stKindNode.isNil or stKindNode.kind != JString or
          stKindNode.str != "UnwindResume":
        return unsupported(notAdmitted & "unwind handler statement " &
          shapeName(stKindNode) & " outside the measured shape")
  okErr()

func decodeCallStmt(w: var StmtWalker; node: JsonNode): Err =
  ## v1.9-v1.18 (issue #984): the ONLY admitted `Call` statements - the
  ## measured intrinsic calls `x.is_finite()` / `x.is_nan()` /
  ## `x.is_infinite()` / `x.is_sign_negative()` / `x.is_sign_positive()` /
  ## `x.is_normal()` / `x.is_subnormal()` / `x.abs()` /
  ## `x.to_bits()` / `f64::from_bits(x)` (charon 0.1.281, f64 probe):
  ##   Call { call: { func: Regular{kind: Fun <i>, generics: <all empty>},
  ##                  args: [<one Move/Copy operand of f64 type>],
  ##                  dest: <bool local place>, safety: Inherit },
  ##          on_unwind: [UnwindResume] }
  ## where fun_decls[i] is one of the measured core::f64 inherent intrinsics
  ## (is_finite / is_nan / is_infinite / is_sign_negative / is_sign_positive /
  ## is_normal / is_subnormal / abs / to_bits / from_bits) plus the measured
  ## inherent, heap-handle `len` / `is_empty` (v1.83, issue #986) and the
  ## straight-line interprocedural call to a certified free function (v1.95,
  ## issue #983: monomorphic or monomorphized). EVERY other Call (any other
  ## callee, arity, generic arguments, safety, unwind shape) stays fail-closed
  ## with the historical "statement kind 'Call'" reason prefix.
  if w.pending.active:
    return malformed("Call between the checked-add tuple assign and its " &
      "overflow assert/extraction")
  let notAdmitted = callNotAdmittedReason()
  if node.isNil or node.kind != JObject:
    return malformed("malformed Call payload")
  let unwindErr = validateCallUnwind(node, notAdmitted)
  if unwindErr.err != rceNone: return unwindErr
  let callPayload = jField(node, "call")
  if callPayload.isNil or callPayload.kind != JObject:
    return malformed("Call without call payload")
  let funcNode = jField(callPayload, "func")
  let regular = jField(funcNode, "Regular")
  if funcNode.isNil or funcNode.kind != JObject or regular.isNil or
      regular.kind != JObject:
    return unsupported(notAdmitted & "target form " & shapeName(funcNode))
  let gen = jField(regular, "generics")
  if gen.isNil or gen.kind != JObject:
    return malformed("Call target without generics object")
  var genArraysOk = true
  for k in ["regions", "types", "const_generics", "trait_refs"]:
    let arr = jField(gen, k)
    if arr.isNil or arr.kind != JArray:
      return malformed("Call target generics '" & k & "' is not an array")
  let calleeKind = jField(regular, "kind")
  if soleKey(calleeKind) != "Fun":
    return unsupported(notAdmitted & "callee " & shapeName(calleeKind))
  let idx = jIdx(jField(calleeKind, "Fun"))
  if idx < 0 or w.funDecls.isNil or w.funDecls.kind != JArray or
      idx >= w.funDecls.elems.len:
    return malformed("Call callee Fun index " & $idx & " outside fun_decls")
  let calleeDecl = w.funDecls.elems[idx]
  let intrinsic = f64CallIntrinsic(w, calleeDecl)
  if intrinsic.len == 0:
    ## v1.83 (issue #986): the measured inherent heap len/is_empty Call (its
    ## generics are NON-EMPTY: regions [Body n], impl type/trait arguments).
    let (heapHandled, heapErr) = decodeHeapCall(w, callPayload, calleeDecl,
                                                genArraysOk)
    if heapHandled: return heapErr
    ## v1.95 (issue #983): the straight-line interprocedural call to a
    ## certified free function (monomorphic or monomorphized). A callee that
    ## is not an admissible free function stays fail-closed below.
    let (ipHandled, ipErr) = decodeInterproceduralCall(w, callPayload, gen,
      calleeDecl, idx, w.selfFunIdx)
    if ipHandled: return ipErr
    # Exact historical reason text (frozen oracle): a non-admitted callee
    # returns the pre-v1.9 sentence byte-for-byte.
    return unsupported("statement kind 'Call' outside the closed v1 grammar " &
      "(never silently dropped)")
  for k in ["regions", "types", "const_generics", "trait_refs"]:
    if jField(gen, k).elems.len > 0:
      return unsupported(notAdmitted & "non-empty generic argument '" & k & "'")
  if intrinsic == "copysign" or intrinsic == "max" or intrinsic == "min":
    return decodeTwoF64Call(w, callPayload, notAdmitted, intrinsic)
  if intrinsic == "clamp":
    return decodeClampCall(w, callPayload, notAdmitted)
  let safety = jStr(jField(callPayload, "safety"), "")
  if safety != "Inherit":
    return unsupported(notAdmitted & "safety '" & safety & "'")
  let args = jField(callPayload, "args")
  if args.isNil or args.kind != JArray or args.elems.len != 1:
    return unsupported(notAdmitted & "argument count outside the measured " &
      "one-f64-argument shape")
  let argNode = args.elems[0]
  let (ae, argOp) = decodeOperand(argNode, w.localNames, w.interns)
  if ae.err != rceNone: return ae
  let argKey = soleKey(argNode)
  let (constHandled, constErr) = oneArgConstSortOk(argKey, intrinsic, argOp)
  if constHandled:
    if constErr.err != rceNone: return constErr
  else:
    let argPayload = jField(argNode, argKey)
    let argTyRef = jField(argPayload, "ty")
    if argTyRef.isNil:
      return malformed("Call argument without a type annotation")
    if intrinsic == "from_bits":
      let (ate, argTy) = decodeTypeRef(argTyRef, w.interns, w.typeDecls)
      if ate.err != rceNone or argTy.kind != rtyInt or argTy.widthBits != 64:
        return unsupported(notAdmitted & "argument type is not u64")
    elif not decodeTypeIsF64(argTyRef, w.interns, w.typeDecls):
      return unsupported(notAdmitted & "argument type is not f64")
  let destNode = jField(callPayload, "dest")
  let (de, dest) = plainPlace(destNode, w.localNames)
  if de.err != rceNone: return de
  let destTyRef = jField(destNode, "ty")
  if destTyRef.isNil:
    return malformed("Call destination without a type annotation")
  let (dte, destTy) = decodeTypeRef(destTyRef, w.interns, w.typeDecls)
  if dte.err != rceNone:
    return malformed("Call destination type: " & dte.reason)
  if intrinsic == "to_bits":
    if destTy.kind != rtyInt or destTy.widthBits != 64:
      return unsupported(notAdmitted & "destination type is not u64")
    return emitAssign(w, dest, RustRvalue(kind: rrvF64ToBits,
      toBitsOperand: argOp))
  if intrinsic == "from_bits":
    if destTy.kind != rtyFloat:
      return unsupported(notAdmitted & "destination type is not f64")
    return emitAssign(w, dest, RustRvalue(kind: rrvF64FromBits,
      fromBitsOperand: argOp))
  if intrinsic == "abs":
    if destTy.kind != rtyFloat:
      return unsupported(notAdmitted & "destination type is not f64")
    return emitAssign(w, dest, RustRvalue(kind: rrvF64Abs, absOperand: argOp))
  if intrinsic == "neg":
    if destTy.kind != rtyFloat:
      return unsupported(notAdmitted & "destination type is not f64")
    return emitAssign(w, dest, RustRvalue(kind: rrvF64Neg, negOperand: argOp))
  if intrinsic == "signum":
    if destTy.kind != rtyFloat:
      return unsupported(notAdmitted & "destination type is not f64")
    return emitAssign(w, dest, RustRvalue(kind: rrvF64Signum,
      signumOperand: argOp))
  if intrinsic == "next_up":
    if destTy.kind != rtyFloat:
      return unsupported(notAdmitted & "destination type is not f64")
    return emitAssign(w, dest, RustRvalue(kind: rrvF64NextUp,
      nextUpOperand: argOp))
  if intrinsic == "next_down":
    if destTy.kind != rtyFloat:
      return unsupported(notAdmitted & "destination type is not f64")
    return emitAssign(w, dest, RustRvalue(kind: rrvF64NextDown,
      nextDownOperand: argOp))
  if destTy.kind != rtyBool:
    return unsupported(notAdmitted & "destination type is not bool")
  if intrinsic == "is_subnormal":
    emitAssign(w, dest, RustRvalue(kind: rrvIsSubnormal,
      subnormalOperand: argOp))
  elif intrinsic == "is_normal":
    emitAssign(w, dest, RustRvalue(kind: rrvIsNormal, normalOperand: argOp))
  elif intrinsic == "is_sign_positive":
    emitAssign(w, dest, RustRvalue(kind: rrvIsSignPositive,
      signPositiveOperand: argOp))
  elif intrinsic == "is_sign_negative":
    emitAssign(w, dest, RustRvalue(kind: rrvIsSignNegative,
      signNegativeOperand: argOp))
  elif intrinsic == "is_infinite":
    emitAssign(w, dest, RustRvalue(kind: rrvIsInfinite,
      infiniteOperand: argOp))
  elif intrinsic == "is_nan":
    emitAssign(w, dest, RustRvalue(kind: rrvIsNan, nanOperand: argOp))
  else:
    emitAssign(w, dest, RustRvalue(kind: rrvIsFinite, finiteOperand: argOp))

func decodeInterproceduralCall(w: var StmtWalker; callPayload: JsonNode;
    gen: JsonNode; calleeDecl: JsonNode; calleeIdx, selfFunIdx: int):
    tuple[handled: bool, err: Err] =
  ## v1.95 (issue #983): the straight-line interprocedural call to a
  ## certified FREE function: the measured
  ##   Call { call: { func: Regular{kind: Fun <i>, generics: <all empty>},
  ##                  args: [<Copy/Move place operands, one per callee
  ##                         parameter, same closed sort>],
  ##                  dest: <plain local place>, safety: Inherit },
  ##          on_unwind: [UnwindResume only] }
  ## where fun_decls[i] is a free function (Ident path, optional trailing
  ## Instantiated element — the monomorphized shape) whose own preamble is
  ## admissible (monomorphic or fully instantiated, closed signature types,
  ## safe Rust ABI). It lowers to rrvCall(calleeKey, args, retType). SELF
  ## calls (the structural recursion shape) and every other callee shape stay
  ## fail-closed with the historical Call reason (handled by the caller).
  let notAdmitted = callNotAdmittedReason()
  if gen.isNil or gen.kind != JObject:
    return (false, okErr())
  for k in ["regions", "types", "const_generics", "trait_refs"]:
    let arr = jField(gen, k)
    if arr.isNil or arr.kind != JArray: return (false, okErr())
    if arr.elems.len > 0:
      return (true, unsupported(notAdmitted & "non-empty generic argument '" &
        k & "'"))
  # The callee must be a FREE function decl (a compositional callee) and not
  # the function being extracted (a self-call is the collapsed structural
  # recursion shape, never the compositional one).
  if selfFunIdx >= 0 and selfFunIdx == calleeIdx:
    return (false, okErr())
  let calleeKey = freeCalleeKey(w.declCtx, calleeDecl)
  if calleeKey.len == 0 or not isSupportedRustCallCallee(calleeKey):
    return (false, okErr())
  # The callee's own preamble must be admissible (monomorphic/instantiated,
  # closed signature types, width-uniform sorts that match the rendered
  # family's Int domain). A callee that is itself outside the subset is not
  # a certified inner function: fail closed with the historical Call reason.
  let mono = requireMonomorphic(calleeDecl)
  if mono.err != rceNone:
    return (false, okErr())
  let sig = jField(calleeDecl, "signature")
  let sigShape = requireSignatureShape(sig)
  if sigShape.err != rceNone:
    return (false, okErr())
  let inputs = jField(sig, "inputs")
  if inputs.isNil or inputs.kind != JArray:
    return (true, malformed("call callee signature without inputs array"))
  let argNodes = jField(callPayload, "args")
  if argNodes.isNil or argNodes.kind != JArray or
      argNodes.elems.len != inputs.elems.len or
      argNodes.elems.len > rustCallMaxArity:
    return (true, unsupported(notAdmitted & "argument count does not match the " &
      "callee signature (at most " & $rustCallMaxArity & " operands)"))
  var calleeParams: seq[RustType] = @[]
  for tref in inputs.elems:
    let (te, ty) = decodeTypeRef(tref, w.interns, w.typeDecls)
    if te.err != rceNone or not isSupportedRustType(ty):
      return (false, okErr())
    calleeParams.add(ty)
  let (rte, retTy) = decodeTypeRef(jField(sig, "output"), w.interns,
                                   w.typeDecls)
  if rte.err != rceNone or not isSupportedRustType(retTy):
    return (false, okErr())
  let safety = jStr(jField(callPayload, "safety"), "")
  if safety != "Inherit":
    return (true, unsupported(notAdmitted & "safety '" & safety & "'"))
  var argOps: seq[RustOperand] = @[]
  for i in 0 ..< argNodes.elems.len:
    let argNode = argNodes.elems[i]
    let (ae, argOp) = decodeOperand(argNode, w.localNames, w.interns)
    if ae.err != rceNone: return (true, ae)
    if argOp.kind == ropConstant:
      return (true, unsupported(notAdmitted & "constant operand in an " &
        "interprocedural call argument"))
    let argKey = soleKey(argNode)
    let argPayload = jField(argNode, argKey)
    let argTyRef = jField(argPayload, "ty")
    if argTyRef.isNil or argTyRef.kind != JObject:
      return (true, malformed("Call argument without a type annotation"))
    let (ate, argTy) = decodeTypeRef(argTyRef, w.interns, w.typeDecls)
    if ate.err != rceNone:
      return (true, malformed("Call argument type: " & ate.reason))
    if not sameRustCallSort(argTy, calleeParams[i]):
      return (true, unsupported(notAdmitted & "argument sort does not match the " &
        "callee parameter sort"))
    argOps.add(argOp)
  let destNode = jField(callPayload, "dest")
  let (de, dest) = plainPlace(destNode, w.localNames)
  if de.err != rceNone: return (true, de)
  let destTyRef = jField(destNode, "ty")
  if destTyRef.isNil:
    return (true, malformed("Call destination without a type annotation"))
  let (dte, destTy) = decodeTypeRef(destTyRef, w.interns, w.typeDecls)
  if dte.err != rceNone:
    return (true, malformed("Call destination type: " & dte.reason))
  if not sameRustCallSort(destTy, retTy):
    return (true, unsupported(notAdmitted & "destination sort does not match the " &
      "callee return sort"))
  (true, emitAssign(w, dest, RustRvalue(kind: rrvCall, callCallee: calleeKey,
    callArgs: argOps, callRetType: retTy)))

func decodeBorrowckFakeRead(w: var StmtWalker; kindNode: JsonNode): Err =
  ## v1.42 (issue #984): the measured straight-line borrow-checker
  ## placeholder (charon 0.1.281): {"Borrowck": {"FakeRead": {"kind":
  ## {"Local": <n>}, "ty": <type ref>}}}. It is a compiler-inserted read with
  ## no runtime effect, so it validates the place (a known local of a
  ## supported type) and emits NO canonical statement. Any other Borrowck
  ## shape (a projection place, a missing type annotation, an unknown local,
  ## an unsupported type, a Borrowck variant other than FakeRead) stays
  ## fail-closed with the named statement kind prefix.
  let notBorrowck = "statement kind 'Borrowck' outside the closed v1 " &
    "grammar (measured FakeRead of a typed local place only): "
  let borrowck = jField(kindNode, "Borrowck")
  if borrowck.isNil or borrowck.kind != JObject or
      borrowck.fields.len != 1 or soleKey(borrowck) != "FakeRead":
    return unsupported(notBorrowck & "shape " & shapeName(kindNode))
  let fakeRead = jField(borrowck, "FakeRead")
  if fakeRead.isNil or fakeRead.kind != JObject:
    return malformed("Borrowck FakeRead without a place payload")
  let placeKind = jField(fakeRead, "kind")
  if placeKind.isNil or placeKind.kind != JObject or
      placeKind.fields.len != 1 or soleKey(placeKind) != "Local":
    return unsupported(notBorrowck & "place is not a plain local")
  let idx = jIdx(jField(placeKind, "Local"))
  let placeName = w.localNames.getOrDefault(idx, "")
  if idx < 0 or placeName.len == 0:
    return malformed("Borrowck FakeRead on unknown local index " & $idx)
  let tyRef = jField(fakeRead, "ty")
  if tyRef.isNil or tyRef.kind != JObject:
    return unsupported(notBorrowck & "place without a type annotation")
  let (te, ty) = decodeTypeRef(tyRef, w.interns, w.typeDecls)
  if te.err != rceNone:
    return malformed("Borrowck FakeRead place type: " & te.reason)
  if not isSupportedRustType(ty):
    return unsupported(notBorrowck & "place type is not in the closed v1 set")
  okErr()

func decodeOne(w: var StmtWalker; st: JsonNode): Err =
  let kindNode = jField(st, "kind")
  if kindNode.isNil:
    return malformed("statement without 'kind'")
  case kindNode.kind
  of JString:
    case kindNode.str
    of "Return":
      if w.pending.active:
        return malformed("Return inside an incomplete checked-add pattern")
      w.c.body.add(RustStmt(kind: rskReturn))
      okErr()
    of "Panic":
      if w.pending.active:
        return malformed("Panic inside an incomplete checked-add pattern")
      w.c.body.add(RustStmt(kind: rskPanic))
      okErr()
    else:
      unsupported("statement kind '" & kindNode.str &
        "' outside the closed v1 grammar")
  of JObject:
    if kindNode.fields.len != 1:
      return malformed("statement kind with multiple keys " &
        shapeName(kindNode))
    let key = soleKey(kindNode)
    case key
    of "StorageLive", "StorageDead":
      if w.pending.active:
        return malformed("statement between the checked-add tuple assign " &
          "and its overflow assert/extraction")
      let idx = jIdx(jField(kindNode, key))
      let placeName = w.localNames.getOrDefault(idx, "")
      if idx < 0 or placeName.len == 0:
        return malformed("malformed " & key & " on unknown local index " &
          $idx)
      if key == "StorageLive":
        w.c.body.add(RustStmt(kind: rskStorageLive, place: placeName))
      else:
        w.c.body.add(RustStmt(kind: rskStorageDead, place: placeName))
      okErr()
    of "Assign":
      let payload = jField(kindNode, "Assign")
      if payload.kind != JArray or payload.elems.len != 2:
        return malformed("malformed Assign payload")
      decodeAssign(w, payload.elems[0], payload.elems[1])
    of "Assert":
      decodeAssert(w, jField(kindNode, "Assert"))
    of "Call":
      decodeCallStmt(w, jField(kindNode, "Call"))
    of "Borrowck":
      if w.pending.active:
        return malformed("statement between the checked-add tuple assign " &
          "and its overflow assert/extraction")
      decodeBorrowckFakeRead(w, kindNode)
    else:
      unsupported("statement kind '" & key &
        "' outside the closed v1 grammar (never silently dropped)")
  else:
    malformed("malformed statement kind " & shapeName(kindNode))

func walkStatements(sts: JsonNode; localNames: Table[int, string];
                    ctx: LlbcDeclCtx; c: var RustCanonical;
                    selfFunIdx: int = -1): Err =
  ## Single pass over the body statements; runs the collapse state machine;
  ## rejects every unrecognized kind with a naming reason.
  if sts.isNil or sts.kind != JArray:
    return malformed("body without statements array")
  var w = StmtWalker(localNames: localNames, interns: ctx.interns,
                     funDecls: ctx.funDecls, typeDecls: ctx.typeDecls,
                     traitDecls: ctx.traitDecls, traitImpls: ctx.traitImpls,
                     ownerTypes: ctx.ownerTypes, declCtx: ctx,
                     selfFunIdx: selfFunIdx,
                     c: c, pending: PendingAdd(), assigned: @[],
                     refTemps: initTable[int, RefReceiverTemp](),
                     consumedTemps: @[])
  for i in 0 ..< sts.elems.len:
    let e = decodeOne(w, sts.elems[i])
    if e.err != rceNone:
      c = w.c
      return e
  if w.pending.active:
    return malformed("checked-add pattern at end of body without its " &
      "overflow assert / value extraction")
  if w.refTemps.len > 0:
    return unsupported("receiver reborrow temp was not consumed by an " &
      "admitted heap len/is_empty call (never silently dropped)")
  c = w.c
  okErr()

# ---------------------------------------------------------------------------
# boolean Switch collapse — recursive block evaluation (v1.3 row)
# ---------------------------------------------------------------------------
#
# MEASURED LLBC SHAPE (charon 0.1.281, serde_json::read::is_escape):
#   Switch := {"data": {"scrutinee": {"Value": operand},
#                       "branches": [[pattern, targetIdx], …],
#                       "fallback": fallbackIdx},
#              "branches": [{"statements": [...]}, …]}
#   A branch block that ends without Return falls through to the statement
#   AFTER the Switch in the parent block; Return is a statement and returns
#   the current return-place value. `&&`/`||` are lowered to nested Switches
#   (never BinaryOp), so the collapse is the ONLY carrier of their meaning.
#
# CLOSED COLLAPSE RULES (fail-closed, never widened):
#   - exactly ONE bool pattern per Switch (true or false); the fallback is
#     the other side. Integer/enum patterns → unsupported.
#   - ite(cond, true, e) → or(cond, e); ite(cond, e, false) → and(cond, e);
#     ite(cond, true, false) -> cond. ite(cond, false, true) stays unsupported
#     in iteNormalize; the measured negation shape instead reaches rexNot
#     through a branch local binding and a collapsed UnaryOp Not (v1.48).
#   - v1.48 (issue #984): a boolean Switch whose branch blocks each bind ONE
#     fresh non-return local and fall through is a conditional local binding
#     (the measured short-circuit `&&` lowering); the merged ite value is
#     bound to the local and the suffix is evaluated with that binding.
#   - a Return with no return-place assignment in scope is a POISON value
#     (nil): it is only an error if a reachable branch actually falls
#     through to it. Both branches returning values makes the poison tail
#     unreachable (the measured shape).
#   - Switch after a return-place assignment in the same block → unsupported
#     (the measured shape never does this; no silent guessing).

type
  CollapseEnvEntry = tuple[name: string, expr: RustExpr]

  CollapsePendingChecked = object
    ### v1.91 (issue #985): the measured checked add/sub tuple inside the
    ### collapse expression tree: `Assign T = BinaryOp(AddChecked/SubChecked,
    ### l, r)`, then `Assert(T.Field1 == false, Overflow(Add/Sub, ...))`,
    ### then `Assign D = Use(Move Projection(T, Field 0))`.
    active: bool
    isSub: bool
    tupleLocal: int
    lhs, rhs: RustExpr
    assertSeen: bool

  CollapseState = ref object
    checked: CollapsePendingChecked
    sawOverflow: bool
    varTys: Table[string, RustType]

  CollapseCtx = object
    localNames: Table[int, string]
    interns: LlbcInternTables
    typeDecls: JsonNode
    funDecls: JsonNode
    traitDecls: JsonNode
    traitImpls: JsonNode
    returnPlace: string
    selfFunIdx: int
      ## v1.91 (issue #985): fun_decls index of the function being collapsed
      ## (-1 unknown); a `Call` whose `Regular.kind.Fun` equals it is the
      ## admitted structural self-recursive call (`rexRecCall`).
    paramNames: seq[string]
      ## v1.91 (issue #985): parameter names in signature order (the
      ## recursive call argument order and the measure-parameter lookup).
    paramTys: seq[RustType]
    state: CollapseState
      ## v1.91 (issue #985): mutable per-collapse state (pending checked
      ## tuple, overflow-assert observation, loop-carried variable types).

func cloneCollapseEnv(env: seq[CollapseEnvEntry]): seq[CollapseEnvEntry] =
  ## Fresh buffer — never share the seq storage between branch evaluations.
  result = newSeq[CollapseEnvEntry](env.len)
  for i in 0 ..< env.len:
    result[i] = env[i]

func collapseEnvFind(env: seq[CollapseEnvEntry]; name: string;
                     found: var bool): RustExpr =
  for e in env:
    if e.name == name:
      found = true
      return e.expr
  found = false
  nil

func isBoolConstExpr(e: RustExpr; v: bool): bool =
  if e == nil or e.kind != rexOperand: return false
  let op = e.operand
  if op.kind != ropConstant: return false
  # v1.21 (issue #984): an f64 constant carries its bit pattern in the same
  # two-part literal form, so +0.0 would otherwise look like bool false.
  if op.ty.kind != rtyBool: return false
  if op.valueU64 != 0'u64: return false
  op.value == (if v: 1'i64 else: 0'i64)

func mkBoolConstExpr(v: bool): RustExpr =
  RustExpr(kind: rexOperand,
           operand: RustOperand(kind: ropConstant,
                                value: (if v: 1'i64 else: 0'i64),
                                ty: RustType(kind: rtyBool, widthBits: 1,
                                             signedness: rsgUnsigned)))

func mkBinaryExpr(f: RustBinOpForm; l, r: RustExpr): RustExpr =
  RustExpr(kind: rexBinaryOp, form: f, lhs: l, rhs: r)

func iteNormalize(cond, thenE, elseE: RustExpr): RustExpr =
  ## nil = the `not` form (outside the closed subset) — caller fails closed.
  if isBoolConstExpr(thenE, false) and isBoolConstExpr(elseE, false):
    return thenE
  if isBoolConstExpr(thenE, true) and isBoolConstExpr(elseE, false):
    return cond
  if isBoolConstExpr(thenE, true):
    return mkBinaryExpr(rboOr, cond, elseE)
  if isBoolConstExpr(elseE, false):
    return mkBinaryExpr(rboAnd, cond, thenE)
  if isBoolConstExpr(thenE, false) and isBoolConstExpr(elseE, true):
    return nil
  RustExpr(kind: rexIte, cond: cond, thenExpr: thenE, elseExpr: elseE)

func collapseOperandToExpr(ctx: CollapseCtx; op: RustOperand;
                           env: seq[CollapseEnvEntry]):
    tuple[e: Err, expr: RustExpr] =
  case op.kind
  of ropCopy, ropMove:
    var found = false
    let bound = collapseEnvFind(env, op.place, found)
    if not found:
      return (malformed("reference to unbound place '" & op.place & "'"), nil)
    (okErr(), bound)
  of ropConstant:
    (okErr(), RustExpr(kind: rexOperand, operand: op))

func collapseEnvSet(env: var seq[CollapseEnvEntry]; name: string;
                    expr: RustExpr) =
  ## Functional state update: replace the FIRST binding of `name` in place, or
  ## append a fresh binding. Used only by the loop state-threading evaluator.
  for i in 0 ..< env.len:
    if env[i].name == name:
      env[i].expr = expr
      return
  env.add((name: name, expr: expr))

func collapseCheckedEvalAssert(ctx: CollapseCtx; node: JsonNode): Err =
  ## v1.91 (issue #985): validate the overflow Assert that belongs to the
  ## pending checked add/sub tuple. Mirrors the straight-line StmtWalker
  ## decodeAssert pattern (Field-1 flag, expected false, Overflow(Add/Sub,
  ## Wrap, ...), on_failure Panic null, on_unwind UnwindResume only).
  if ctx.state == nil or not ctx.state.checked.active or
      ctx.state.checked.assertSeen:
    return unsupported("Assert outside the checked-add pattern " &
      "(boolean Switch collapse)")
  let inner = jField(node, "assert")
  if inner.isNil or inner.kind != JObject:
    return malformed("Assert without assert payload")
  if not matchMoveProjField(jField(inner, "cond"),
                            ctx.state.checked.tupleLocal, 1):
    return unsupported("Assert condition " & shapeName(jField(inner, "cond")) &
      " is not the checked add/sub overflow flag (Move Projection Field 1)")
  if not isBool(jField(inner, "expected"), false):
    return unsupported("Assert expected=" & shapeName(jField(inner, "expected")) &
      " outside the measured checked-add shape (== false)")
  let checkKind = jField(inner, "check_kind")
  let overflowOps = jField(checkKind, "Overflow")
  let firstOp = jAt(overflowOps, 0)
  if checkKind.isNil or overflowOps.isNil or overflowOps.kind != JArray or
      firstOp.isNil or firstOp.kind != JObject:
    return unsupported("Assert check_kind " & shapeName(checkKind) &
      " outside the measured checked-add shape (Overflow(Add, ...))")
  let wantKey = if ctx.state.checked.isSub: "Sub" else: "Add"
  if not firstOp.fields.hasKey(wantKey):
    return unsupported("Assert check_kind Overflow operator outside the " &
      "measured checked-add shape (expected " & wantKey & ")")
  let opForm = jStr(jField(firstOp, wantKey), "")
  if opForm != "Wrap":
    return unsupported("Assert check_kind Overflow form '" & opForm &
      "' outside the measured checked-add shape (Wrap)")
  let onFailure = jField(node, "on_failure")
  let panicPayload = jField(onFailure, "Panic")
  if onFailure.isNil or onFailure.kind != JObject or
      onFailure.fields.len != 1 or panicPayload.isNil or
      panicPayload.kind != JNull:
    return unsupported("on_failure " & shapeName(onFailure) &
      " outside the measured checked-add shape ({\"Panic\": null})")
  let onUnwind = jField(node, "on_unwind")
  if not onUnwind.isNil:
    let unwindSts = jField(onUnwind, "statements")
    if onUnwind.kind != JObject or unwindSts.isNil or unwindSts.kind != JArray:
      return malformed("malformed on_unwind block")
    for i in 0 ..< unwindSts.elems.len:
      let stKindNode = jField(unwindSts.elems[i], "kind")
      if stKindNode.isNil or stKindNode.kind != JString or
          stKindNode.str != "UnwindResume":
        return unsupported("unwind handler statement " &
          shapeName(stKindNode) &
          " outside the measured shape (UnwindResume only)")
  ctx.state.checked.assertSeen = true
  ctx.state.sawOverflow = true
  okErr()

func collapseCheckedStart(ctx: CollapseCtx; destNode, rvNode: JsonNode;
                          env: seq[CollapseEnvEntry]): tuple[started: bool, e: Err] =
  ## v1.91 (issue #985): intercept `Assign T = BinaryOp(AddChecked/SubChecked,
  ## l, r)` inside the collapse expression tree. The tuple local is never a
  ## canonical place: it stays pending until the overflow Assert and the
  ## Field-0 extraction close the pattern. Returns started=true when the
  ## rvalue was the checked tuple form (e.e is then the malformed/unsupported
  ## verdict for bad operand shapes).
  if rvNode.isNil or rvNode.kind != JObject or rvNode.fields.len != 1 or
      soleKey(rvNode) != "BinaryOp":
    return (false, okErr())
  let payload = jField(rvNode, "BinaryOp")
  if payload.kind != JArray or payload.elems.len != 3:
    return (false, okErr())
  let form = jStr(payload.elems[0], "")
  if form != "AddChecked" and form != "SubChecked":
    return (false, okErr())
  if ctx.state == nil:
    return (true, malformed("checked tuple with no collapse state"))
  if ctx.state.checked.active:
    return (true, malformed("checked add/sub tuple nested inside another " &
      "checked tuple"))
  let (e1, op1) = decodeOperand(payload.elems[1], ctx.localNames, ctx.interns)
  if e1.err != rceNone:
    return (true, e1)
  let (e2, op2) = decodeOperand(payload.elems[2], ctx.localNames, ctx.interns)
  if e2.err != rceNone:
    return (true, e2)
  let (l1, lx) = collapseOperandToExpr(ctx, op1, env)
  if l1.err != rceNone:
    return (true, l1)
  let (l2, rx) = collapseOperandToExpr(ctx, op2, env)
  if l2.err != rceNone:
    return (true, l2)
  let dk = jField(destNode, "kind")
  let tupleIdx = jIdx(jField(dk, "Local"))
  if tupleIdx < 0:
    return (true, unsupported("checked add/sub tuple destination is not a " &
      "plain local"))
  ctx.state.checked = CollapsePendingChecked(active: true,
    isSub: form == "SubChecked", tupleLocal: tupleIdx, lhs: lx, rhs: rx,
    assertSeen: false)
  (true, okErr())

func collapseCheckedTake(ctx: CollapseCtx; rvNode: JsonNode;
                         expr: var RustExpr): tuple[took: bool, e: Err] =
  ## v1.91 (issue #985): close the pending checked add/sub pattern on
  ## `Assign D = Use(Move Projection(T, Field 0))`. Produces the value
  ## expression rexBinaryOp(rboAdd/rboSub, l, r).
  if ctx.state == nil or not ctx.state.checked.active:
    return (false, okErr())
  if not ctx.state.checked.assertSeen:
    return (true, malformed("checked add/sub tuple used before its overflow " &
      "assert"))
  if rvNode.isNil or rvNode.kind != JObject or rvNode.fields.len != 1 or
      soleKey(rvNode) != "Use":
    return (true, malformed("checked add/sub tuple not followed by the " &
      "Field-0 value extraction"))
  let payload = jField(rvNode, "Use")
  if payload.kind != JArray or payload.elems.len != 2:
    return (true, malformed("malformed Use rvalue payload"))
  if not matchMoveProjField(payload.elems[0], ctx.state.checked.tupleLocal, 0):
    return (true, malformed("checked add/sub tuple not followed by the " &
      "Field-0 value extraction"))
  let chk = ctx.state.checked
  let form = if chk.isSub: rboSub else: rboAdd
  expr = mkBinaryExpr(form, chk.lhs, chk.rhs)
  ctx.state.checked = CollapsePendingChecked()
  (true, okErr())

type
  CollapseLoopResult = object
    node: RustExpr
    loopVars: seq[string]

  CollapseLoopFlow = enum clfBody, clfBreak, clfContinue

  CollapseLoopEval = object
    flow: CollapseLoopFlow
    env: seq[CollapseEnvEntry]
    conds: seq[RustExpr]

func collapseCastExpr(ctx: CollapseCtx; opNode, payload: JsonNode;
                      env: seq[CollapseEnvEntry]):
    tuple[e: Err, expr: RustExpr] =
  ## v2.16 (issue #1731): widening unsigned integer cast inside the collapsed
  ## expression tree (the measured rustls `configured as usize`, U32 ->
  ## Usize). The closed Int domain represents every unsigned integer width as
  ## Int, so a cast whose destination width is >= the source width is the
  ## identity on the operand expression. Narrowing, signed, bool and float
  ## casts stay fail-closed with named reasons.
  let castPayload = jField(opNode, "Cast")
  if castPayload.isNil or castPayload.kind != JObject or
      soleKey(castPayload) != "Scalar":
    return (unsupported("UnaryOp Cast payload " & shapeName(castPayload) &
      " outside the boolean Switch collapse (Scalar pair only)"), nil)
  let pair = jField(castPayload, "Scalar")
  if pair.isNil or pair.kind != JArray or pair.elems.len != 2:
    return (malformed("UnaryOp Cast Scalar pair shape " & shapeName(pair)), nil)
  let (se, srcTag) = decodeScalarTypeTag(pair.elems[0])
  if se.err != rceNone: return (se, nil)
  let (de, dstTag) = decodeScalarTypeTag(pair.elems[1])
  if de.err != rceNone: return (de, nil)
  let srcTy = scalarTypeFromTag(srcTag)
  let dstTy = scalarTypeFromTag(dstTag)
  if srcTy.kind != rtyInt or dstTy.kind != rtyInt or
      dstTy.widthBits < srcTy.widthBits:
    return (unsupported("UnaryOp Cast " & srcTag & " -> " & dstTag &
      " outside the boolean Switch collapse (widening unsigned integer " &
      "casts only)"), nil)
  let argNode = payload.elems[1]
  let argKey = soleKey(argNode)
  if argKey != "Copy" and argKey != "Move":
    return (unsupported("UnaryOp Cast operand kind " & shapeName(argNode) &
      " outside the boolean Switch collapse (typed place only)"), nil)
  let argTyRef = jField(jField(argNode, argKey), "ty")
  if argTyRef.isNil or argTyRef.kind != JObject:
    return (malformed("UnaryOp operand without a type annotation"), nil)
  let (ate, argTy) = decodeTypeRef(argTyRef, ctx.interns, ctx.typeDecls)
  if ate.err != rceNone:
    return (malformed("UnaryOp operand type: " & ate.reason), nil)
  if argTy.kind != rtyInt or argTy.widthBits != srcTy.widthBits:
    return (unsupported("UnaryOp Cast " & srcTag & " -> " & dstTag &
      " operand type does not match the cast source type"), nil)
  let (oe, op) = decodeOperand(argNode, ctx.localNames, ctx.interns)
  if oe.err != rceNone: return (oe, nil)
  let (le, lx) = collapseOperandToExpr(ctx, op, env)
  if le.err != rceNone: return (le, nil)
  (okErr(), lx)

func decodeCollapseRvalue(ctx: CollapseCtx; rvNode: JsonNode;
                          env: seq[CollapseEnvEntry]):
    tuple[e: Err, expr: RustExpr] =
  if rvNode.isNil or rvNode.kind != JObject or rvNode.fields.len != 1:
    return (malformed("malformed rvalue " & shapeName(rvNode)), nil)
  let key = soleKey(rvNode)
  case key
  of "Use":
    let payload = jField(rvNode, "Use")
    if payload.kind != JArray or payload.elems.len != 2:
      return (malformed("malformed Use rvalue payload"), nil)
    let flag = payload.elems[1]
    if flag.kind != JString or (flag.str != "Yes" and flag.str != "No"):
      return (unsupported("Use flag " & shapeName(flag) &
        " outside the measured shapes (Yes/No)"), nil)
    let (oe, op) = decodeOperand(payload.elems[0], ctx.localNames, ctx.interns)
    if oe.err != rceNone: return (oe, nil)
    collapseOperandToExpr(ctx, op, env)
  of "BinaryOp":
    let payload = jField(rvNode, "BinaryOp")
    if payload.kind != JArray or payload.elems.len != 3:
      return (malformed("malformed BinaryOp payload"), nil)
    let form = jStr(payload.elems[0], "")
    ## v1.47 (issue #984): the collapse expression tree admits the f64
    ## ordering and inequality forms Le/Gt/Ge/Ne in addition to the v1.3
    ## Eq/Lt/And/Or forms. The derivation stays fail-closed on any other
    ## form and on non-f64 operands (combineBinaryOp / exprToIR).
    if form != "Eq" and form != "Lt" and form != "And" and form != "Or" and
        form != "Le" and form != "Gt" and form != "Ge" and form != "Ne":
      return (unsupported("BinaryOp form '" & form &
        "' outside the boolean Switch collapse (Eq/Lt/And/Or/Le/Gt/Ge/Ne)"), nil)
    let rf = case form
             of "Eq": rboEq
             of "Lt": rboLt
             of "Le": rboLe
             of "Gt": rboGt
             of "Ge": rboGe
             of "Ne": rboNe
             of "And": rboAnd
             else: rboOr
    let (e1, op1) = decodeOperand(payload.elems[1], ctx.localNames, ctx.interns)
    if e1.err != rceNone: return (e1, nil)
    let (e2, op2) = decodeOperand(payload.elems[2], ctx.localNames, ctx.interns)
    if e2.err != rceNone: return (e2, nil)
    let (l1, lx) = collapseOperandToExpr(ctx, op1, env)
    if l1.err != rceNone: return (l1, nil)
    let (l2, rx) = collapseOperandToExpr(ctx, op2, env)
    if l2.err != rceNone: return (l2, nil)
    (okErr(), mkBinaryExpr(rf, lx, rx))
  of "UnaryOp":
    ## v1.48 (issue #984): the measured collapsed boolean negation -- the
    ## UnaryOp Not on a bool-typed place after the short-circuit Switch bound
    ## a local (charon 0.1.281: `Assign(dest, UnaryOp: ["Not", {"Move" or
    ## "Copy": <bool-typed place>}])`). The operand resolves through the
    ## collapse environment to its expression tree and is wrapped in rexNot.
    ## v1.58 (issue #984) admits the measured float negation UnaryOp
    ## Neg(Wrap) on one f64-typed place inside a collapsed branch block
    ## (`if x.is_finite() { -x } else { x }`), wrapped in rexF64Neg. Every
    ## other UnaryOp shape stays fail-closed.
    let payload = jField(rvNode, "UnaryOp")
    if payload.isNil or payload.kind != JArray or payload.elems.len != 2:
      return (malformed("malformed UnaryOp payload"), nil)
    let opNode = payload.elems[0]
    var notOp = false
    var negWrapOp = false
    if opNode.kind == JString and opNode.str == "Not":
      notOp = true
    elif opNode.kind == JObject and soleKey(opNode) == "Neg":
      let negForm = jField(opNode, "Neg")
      if negForm.isNil or negForm.kind != JString or negForm.str != "Wrap":
        return (unsupported("UnaryOp Neg form " & shapeName(negForm) &
          " outside the boolean Switch collapse (Wrap only)"), nil)
      negWrapOp = true
    elif opNode.kind == JObject and soleKey(opNode) == "Cast":
      return collapseCastExpr(ctx, opNode, payload, env)
    else:
      return (unsupported("UnaryOp operator " & shapeName(opNode) &
        " outside the boolean Switch collapse (Not, Neg(Wrap) or Cast only)"), nil)
    let argNode = payload.elems[1]
    let argKey = soleKey(argNode)
    if argKey != "Copy" and argKey != "Move":
      return (unsupported("UnaryOp " & (if notOp: "Not" else: "Neg") &
        " operand kind " & shapeName(argNode) &
        " outside the boolean Switch collapse (typed place only)"), nil)
    let argTyRef = jField(jField(argNode, argKey), "ty")
    if argTyRef.isNil or argTyRef.kind != JObject:
      return (malformed("UnaryOp operand without a type annotation"), nil)
    let (ate, argTy) = decodeTypeRef(argTyRef, ctx.interns, ctx.typeDecls)
    if ate.err != rceNone:
      return (malformed("UnaryOp operand type: " & ate.reason), nil)
    if notOp and argTy.kind != rtyBool:
      return (unsupported("UnaryOp Not operand type is not bool"), nil)
    if negWrapOp and argTy.kind != rtyFloat:
      return (unsupported("UnaryOp Neg operand type is not f64"), nil)
    let (oe, op) = decodeOperand(argNode, ctx.localNames, ctx.interns)
    if oe.err != rceNone: return (oe, nil)
    let (le, lx) = collapseOperandToExpr(ctx, op, env)
    if le.err != rceNone: return (le, nil)
    if negWrapOp:
      return (okErr(), RustExpr(kind: rexF64Neg, negArg: lx))
    (okErr(), RustExpr(kind: rexNot, notArg: lx))
  of "Discriminant":
    let (de, tagPlace) = decodeTagPlace(jField(rvNode, "Discriminant"),
                                        ctx.localNames)
    if de.err != rceNone: return (de, nil)
    (okErr(), RustExpr(kind: rexOperand,
      operand: RustOperand(kind: ropCopy, place: tagPlace)))
  else:
    (unsupported("rvalue kind '" & key &
      "' outside the boolean Switch collapse " &
      "(Use/BinaryOp/Discriminant/UnaryOp)"), nil)

func switchPatternKindExpr(pat: JsonNode; interns: LlbcInternTables):
    tuple[e: Err, kindExpr: JsonNode] =
  ## Switch patterns arrive as {"Deduplicated": id} into the const intern
  ## table; a direct {"Value": …} shape is also accepted.
  if pat.isNil or pat.kind != JObject or pat.fields.len != 1:
    return (malformed("malformed Switch pattern " & shapeName(pat)), nil)
  if pat.fields.hasKey("Deduplicated"):
    let id = jIdx(jField(pat, "Deduplicated"))
    if id < 0:
      return (malformed("malformed Deduplicated pattern id"), nil)
    let entry = interns.consts.getOrDefault(id)
    if entry.kind.isNil:
      return (malformed("unresolved interned pattern id " & $id), nil)
    return (okErr(), entry.kind)
  if pat.fields.hasKey("Value"):
    let v = jField(pat, "Value")
    if v.kind != JArray or v.elems.len != 2 or
        v.elems[1].kind != JArray or v.elems[1].elems.len != 2:
      return (malformed("malformed Switch pattern payload"), nil)
    return (okErr(), v.elems[1].elems[0])
  (malformed("Switch pattern shape " & shapeName(pat)), nil)

func decodeBoolSwitchPattern(b: JsonNode; bad: RustOperand):
    tuple[e: Err, op: RustOperand] =
  if not isBool(b, true) and not isBool(b, false):
    return (malformed("bool pattern shape " & shapeName(b)), bad)
  let value: int64 = if b.bval: 1 else: 0
  (okErr(), RustOperand(kind: ropConstant, value: value,
                        ty: rustBoolType()))

func decodeIntegerSwitchPattern(integer: JsonNode; bad: RustOperand):
    tuple[e: Err, op: RustOperand] =
  ## Stage 2B adds non-negative integer discriminants (the measured enum
  ## shape: Isize 0/1/2). Negative discriminants stay out-of-subset.
  let signed = jField(integer, "Signed")
  if signed.isNil or signed.kind != JArray or signed.elems.len != 2:
    return (unsupported("integer pattern " & shapeName(integer) &
      " outside the measured shape"), bad)
  let tyTag = jStr(signed.elems[0], "")
  let text = jStr(signed.elems[1], "")
  if tyTag != "Isize" and tyTag != "I8" and tyTag != "I16" and
      tyTag != "I32" and tyTag != "I64":
    return (unsupported("integer pattern type '" & tyTag &
      "' outside the discriminant set"), bad)
  if text.len == 0 or text[0] == '-':
    return (unsupported("negative integer pattern '" & text &
      "' outside the discriminant domain"), bad)
  let parsed = parseUintText(text)
  if parsed.isErr:
    return (malformed("pattern literal: " & parsed.error), bad)
  let value = parsed.get
  if value >= u64DomainLow:
    return (okErr(), RustOperand(kind: ropConstant, valueU64: value,
                                 ty: rustU64Type()))
  (okErr(), RustOperand(kind: ropConstant,
    value: cast[int64](value), ty: rustU64Type()))

func decodeSwitchPattern(pat: JsonNode; interns: LlbcInternTables):
    tuple[e: Err, op: RustOperand] =
  ## The v1.3 bool row admits Bool; Stage 2B adds non-negative integer
  ## discriminants. Negative discriminants stay out-of-subset (the canonical
  ## value domain has no signed discriminant).
  let bad = RustOperand(kind: ropConstant, value: 0, ty: rustU64Type())
  let (ke, kindExpr) = switchPatternKindExpr(pat, interns)
  if ke.err != rceNone:
    return (ke, bad)
  let b = jField(kindExpr, "Bool")
  if not b.isNil:
    return decodeBoolSwitchPattern(b, bad)
  let integer = jField(kindExpr, "Integer")
  if not integer.isNil:
    return decodeIntegerSwitchPattern(integer, bad)
  (unsupported("Switch pattern kind " & shapeName(kindExpr) &
    " outside the bool/integer pattern set"), bad)

func evalCollapseBlock(ctx: CollapseCtx; stmts: JsonNode; start: int;
                       env: seq[CollapseEnvEntry]; cont: RustExpr;
                       err: var Err): RustExpr

func evalCollapseLoopStmt(ctx: CollapseCtx; loopNode: JsonNode;
    env: seq[CollapseEnvEntry]; err: var Err): CollapseLoopResult

func evalCollapseCall(ctx: CollapseCtx; node: JsonNode;
                      env: seq[CollapseEnvEntry]; err: var Err):
    tuple[dest: string, expr: RustExpr]

func collapseSwitchScrutinee(ctx: CollapseCtx; data: JsonNode;
                            env: seq[CollapseEnvEntry]):
    tuple[e: Err, expr: RustExpr] =
  let scrutNode = jField(data, "scrutinee")
  let operandNode = jField(scrutNode, "Value")
  if operandNode.isNil:
    return (unsupported("Switch scrutinee form " & shapeName(scrutNode) &
      " (measured Value only)"), nil)
  let (oe, op) = decodeOperand(operandNode, ctx.localNames, ctx.interns)
  if oe.err != rceNone:
    return (oe, nil)
  collapseOperandToExpr(ctx, op, env)

func evalBoolSwitchBranch(ctx: CollapseCtx; data, pairSeq, branchBlocks: JsonNode;
                          scrExpr: RustExpr; env: seq[CollapseEnvEntry];
                          cont: RustExpr; err: var Err):
    tuple[handled: bool, expr: RustExpr] =
  ## Boolean short-circuit Switch: preserve the v1.3 collapse shape (`and` /
  ## `or` / bare cond) instead of re-encoding it as an equality test. The
  ## measured shape has ONE bool pattern; two-or-more bool patterns fall
  ## through to the generic equality chain below.
  if pairSeq.elems.len != 1:
    return
  let pair = pairSeq.elems[0]
  result.handled = true
  if pair.kind != JArray or pair.elems.len != 2:
    err = malformed("malformed Switch branch pair")
    return
  let (pe, patOp) = decodeSwitchPattern(pair.elems[0], ctx.interns)
  if pe.err != rceNone:
    err = pe
    return
  if patOp.ty.kind != rtyBool:
    result.handled = false
    return
  let targetIdx = jIdx(pair.elems[1])
  let fallbackIdx = jIdx(jField(data, "fallback"))
  if targetIdx < 0 or fallbackIdx < 0 or
      targetIdx >= branchBlocks.elems.len or
      fallbackIdx >= branchBlocks.elems.len:
    err = malformed("Switch target/fallback index out of range")
    return
  let targetStmts = jField(branchBlocks.elems[targetIdx], "statements")
  let fallbackStmts = jField(branchBlocks.elems[fallbackIdx], "statements")
  if targetStmts.isNil or targetStmts.kind != JArray or
      fallbackStmts.isNil or fallbackStmts.kind != JArray:
    err = malformed("Switch branch block without statements array")
    return
  let targetExpr = evalCollapseBlock(ctx, targetStmts, 0, env, cont, err)
  if err.err != rceNone: return
  let fallbackExpr = evalCollapseBlock(ctx, fallbackStmts, 0, env, cont, err)
  if err.err != rceNone: return
  if targetExpr == nil and fallbackExpr == nil:
    return
  if targetExpr == nil or fallbackExpr == nil:
    err = malformed("Switch branch falls through to an unset return place")
    return
  let thenE = if patOp.value != 0: targetExpr else: fallbackExpr
  let elseE = if patOp.value != 0: fallbackExpr else: targetExpr
  let r = iteNormalize(scrExpr, thenE, elseE)
  if r == nil:
    err = unsupported("Switch collapse would need `not` " &
      "(outside the closed subset)")
    return
  result.expr = r

func groupSwitchTargets(ctx: CollapseCtx; pairSeq, branchBlocks: JsonNode;
                        scrExpr: RustExpr):
    tuple[e: Err, targets: seq[int], conds: seq[seq[RustExpr]]] =
  ## Group patterns by target block (first-occurrence order), then evaluate
  ## each DISTINCT target once. A target's value is the branch block's one
  ## expression; the fallback contributes the else.
  var targets: seq[int] = @[]
  var conds: seq[seq[RustExpr]] = @[]
  for p in pairSeq.elems:
    if p.kind != JArray or p.elems.len != 2:
      return (malformed("malformed Switch branch pair"), @[], @[])
    let targetIdx = jIdx(p.elems[1])
    if targetIdx < 0 or targetIdx >= branchBlocks.elems.len:
      return (malformed("Switch target index out of range"), @[], @[])
    let (pe, patOp) = decodeSwitchPattern(p.elems[0], ctx.interns)
    if pe.err != rceNone:
      return (pe, @[], @[])
    let cond = mkBinaryExpr(rboEq, scrExpr,
                            RustExpr(kind: rexOperand, operand: patOp))
    var at = -1
    for i in 0 ..< targets.len:
      if targets[i] == targetIdx:
        at = i
    if at < 0:
      targets.add(targetIdx)
      conds.add(@[cond])
    else:
      conds[at].add(cond)
  (okErr(), targets, conds)

func evalSwitchTargetExprs(ctx: CollapseCtx; targets: seq[int];
                           branchBlocks: JsonNode; env: seq[CollapseEnvEntry];
                           cont: RustExpr; err: var Err): seq[RustExpr] =
  for t in targets:
    let stmts = jField(branchBlocks.elems[t], "statements")
    if stmts.isNil or stmts.kind != JArray:
      err = malformed("Switch branch block without statements array")
      return @[]
    result.add(evalCollapseBlock(ctx, stmts, 0, env, cont, err))
    if err.err != rceNone: return @[]

func foldSwitchTargets(targets: seq[int]; conds: seq[seq[RustExpr]];
                       targetExprs: seq[RustExpr]; acc: RustExpr):
    tuple[e: Err, expr: RustExpr] =
  var folded = acc
  for i in countdown(targets.len - 1, 0):
    if targetExprs[i] == nil:
      continue  # UB branch — any value is sound; keep the current else
    var cond = conds[i][0]
    for j in 1 ..< conds[i].len:
      cond = mkBinaryExpr(rboOr, cond, conds[i][j])
    if folded == nil:
      folded = targetExprs[i]
    else:
      folded = iteNormalize(cond, targetExprs[i], folded)
      if folded == nil:
        return (unsupported("Switch collapse would need `not` " &
          "(outside the closed subset)"), nil)
  (okErr(), folded)

func evalCollapseSwitch(ctx: CollapseCtx; sw: JsonNode;
                        env: seq[CollapseEnvEntry]; cont: RustExpr;
                        err: var Err): RustExpr =
  let data = jField(sw, "data")
  let branchBlocks = jField(sw, "branches")
  if data.isNil or data.kind != JObject or branchBlocks.isNil or
      branchBlocks.kind != JArray or branchBlocks.elems.len == 0:
    err = malformed("Switch without data/branches")
    return nil
  let (se, scrExpr) = collapseSwitchScrutinee(ctx, data, env)
  if se.err != rceNone:
    err = se
    return nil
  let pairSeq = jField(data, "branches")
  if pairSeq.isNil or pairSeq.kind != JArray or pairSeq.elems.len == 0:
    err = malformed("Switch without branch patterns")
    return nil
  let boolRes = evalBoolSwitchBranch(ctx, data, pairSeq, branchBlocks,
                                     scrExpr, env, cont, err)
  if boolRes.handled:
    if err.err != rceNone: return nil
    return boolRes.expr
  let fallbackIdx = jIdx(jField(data, "fallback"))
  if fallbackIdx < 0 or fallbackIdx >= branchBlocks.elems.len:
    err = malformed("Switch fallback index out of range")
    return nil
  let (ge, targets, conds) = groupSwitchTargets(ctx, pairSeq, branchBlocks,
                                                scrExpr)
  if ge.err != rceNone:
    err = ge
    return nil
  let fallbackStmts = jField(branchBlocks.elems[fallbackIdx], "statements")
  if fallbackStmts.isNil or fallbackStmts.kind != JArray:
    err = malformed("Switch fallback block without statements array")
    return nil
  var acc = evalCollapseBlock(ctx, fallbackStmts, 0, env, cont, err)
  if err.err != rceNone: return nil
  if acc == nil:
    # UB fallback totalization (sound refinement). Prefer the bool false
    # refinement when the continuation is the bool true constant: any value
    # refines UB, and this keeps a tag-predicate body in its minimal form.
    acc = if isBoolConstExpr(cont, true): mkBoolConstExpr(false) else: cont
  let targetExprs = evalSwitchTargetExprs(ctx, targets, branchBlocks, env, cont,
                                          err)
  if err.err != rceNone: return nil
  let (fe, folded) = foldSwitchTargets(targets, conds, targetExprs, acc)
  if fe.err != rceNone:
    err = fe
    return nil
  folded

type
  CollapseFlow = enum cfContinue, cfReturn, cfStop

func evalCollapseTerminal(kindNode: JsonNode; ret: RustExpr; retSeen: bool):
    tuple[flow: CollapseFlow, value: RustExpr, err: Err] =
  if kindNode.kind != JString:
    return (cfContinue, nil, okErr())
  case kindNode.str
  of "Return":
    if not retSeen:
      return (cfStop, nil, okErr())  # poison — only reachable paths matter
    return (cfReturn, ret, okErr())
  of "UndefinedBehavior":
    return (cfStop, nil, okErr())  # bottom — only reachable paths matter
  of "Panic":
    return (cfContinue, nil, unsupported("Panic inside the Switch collapse"))
  else:
    return (cfContinue, nil, unsupported("statement kind '" & kindNode.str &
      "' outside the Switch collapse"))

func evalCollapseTagStmt(ctx: CollapseCtx; kindNode: JsonNode; key: string;
                         err: var Err): bool =
  if kindNode.isNil or kindNode.kind != JObject or kindNode.fields.len != 1:
    err = malformed("malformed statement kind " & shapeName(kindNode))
    return true
  case key
  of "StorageLive", "StorageDead":
    let idx = jIdx(jField(kindNode, key))
    if idx < 0 or ctx.localNames.getOrDefault(idx, "").len == 0:
      err = malformed(key & " on unknown local index " & $idx)
    true
  of "PlaceMention":
    let mention = jField(kindNode, "PlaceMention")
    let mkind = jField(mention, "kind")
    if not mkind.isNil and mkind.kind == JObject and
        mkind.fields.hasKey("Local"):
      if mkind.fields.len != 1:
        err = malformed("PlaceMention place kind with multiple keys")
        return true
      ## v1.91 (issue #985): the measured reborrow/loop placeholder read of a
      ## plain local (charon 0.1.281) validates the local and has no image.
      let idx = jIdx(jField(mkind, "Local"))
      if idx < 0 or ctx.localNames.getOrDefault(idx, "").len == 0:
        err = malformed("PlaceMention on unknown local index " & $idx)
      true
    else:
      let (de, _) = decodeTagPlace(mention, ctx.localNames)
      if de.err != rceNone:
        err = de
      true
  of "Borrowck":
    let borrowck = jField(kindNode, "Borrowck")
    let fakeRead = jField(borrowck, "FakeRead")
    if fakeRead.isNil:
      err = unsupported("Borrowck without FakeRead outside the measured " &
        "tag-read shape")
      true
    else:
      let rkind = jField(fakeRead, "kind")
      if not rkind.isNil and rkind.kind == JObject and
          rkind.fields.hasKey("Local"):
        if rkind.fields.len != 1:
          err = malformed("Borrowck FakeRead place kind with multiple keys")
          return true
        ## v1.91 (issue #985): the measured plain-local FakeRead placeholder
        ## inside a collapsed body (the checked add/sub value temp, the
        ## recursive call result temp): validate the local and its type,
        ## emit no image (mirrors the straight-line decodeBorrowckFakeRead).
        let idx = jIdx(jField(rkind, "Local"))
        if idx < 0 or ctx.localNames.getOrDefault(idx, "").len == 0:
          err = malformed("Borrowck FakeRead on unknown local index " & $idx)
          true
        else:
          let tyRef = jField(fakeRead, "ty")
          if tyRef.isNil or tyRef.kind != JObject:
            err = unsupported("statement kind 'Borrowck' outside the closed " &
              "v1 grammar (measured FakeRead of a typed local place only): " &
              "place without a type annotation")
          else:
            let (te, ty) = decodeTypeRef(tyRef, ctx.interns, ctx.typeDecls)
            if te.err != rceNone:
              err = malformed("Borrowck FakeRead place type: " & te.reason)
            elif not isSupportedRustType(ty):
              err = unsupported("statement kind 'Borrowck' outside the closed " &
                "v1 grammar (measured FakeRead of a typed local place only): " &
                "place type is not in the closed v1 set")
          true
      else:
        let (de, _) = decodeTagPlace(fakeRead, ctx.localNames)
        if de.err != rceNone:
          err = de
        true
  else:
    false

func evalCollapseAssign(ctx: CollapseCtx; payload: JsonNode;
                        e: var seq[CollapseEnvEntry]; ret: var RustExpr;
                        retSeen: var bool): Err =
  if payload.kind != JArray or payload.elems.len != 2:
    return malformed("malformed Assign payload")
  let (de, dest) = plainPlace(payload.elems[0], ctx.localNames)
  if de.err != rceNone:
    return de
  # v1.91 (issue #985): the checked add/sub tuple pattern inside the collapse
  # expression tree. The tuple local is never bound; only the Field-0 value
  # extraction binds the destination to rexBinaryOp(rboAdd/rboSub, l, r).
  let (cstarted, ce) = collapseCheckedStart(ctx, payload.elems[0],
                                            payload.elems[1], e)
  if cstarted:
    return ce
  var expr: RustExpr = nil
  let (ctook, cte) = collapseCheckedTake(ctx, payload.elems[1], expr)
  if ctook:
    if cte.err != rceNone:
      return cte
  else:
    let (re, ex) = decodeCollapseRvalue(ctx, payload.elems[1], e)
    if re.err != rceNone:
      return re
    expr = ex
  # v1.91 (issue #985): remember the destination type (loop-carried variable
  # types come from the pre-loop binding assignment's annotation).
  if ctx.state != nil:
    let tyRef = jField(payload.elems[0], "ty")
    if not tyRef.isNil and tyRef.kind == JObject:
      let (dte, dty) = decodeTypeRef(tyRef, ctx.interns, ctx.typeDecls)
      if dte.err == rceNone:
        ctx.state.varTys[dest] = dty
  if expr != nil and expr.kind == rexNot:
    let destTyRef = jField(payload.elems[0], "ty")
    if destTyRef.isNil or destTyRef.kind != JObject:
      return malformed("UnaryOp Not destination without a type annotation")
    let (dte, destTy) = decodeTypeRef(destTyRef, ctx.interns, ctx.typeDecls)
    if dte.err != rceNone:
      return malformed("UnaryOp Not destination type: " & dte.reason)
    if destTy.kind != rtyBool:
      return unsupported("UnaryOp Not inside the boolean Switch collapse " &
        "requires a bool destination")
  if expr != nil and expr.kind == rexF64Neg:
    let destTyRef = jField(payload.elems[0], "ty")
    if destTyRef.isNil or destTyRef.kind != JObject:
      return malformed("UnaryOp Neg destination without a type annotation")
    let (dte, destTy) = decodeTypeRef(destTyRef, ctx.interns, ctx.typeDecls)
    if dte.err != rceNone:
      return malformed("UnaryOp Neg destination type: " & dte.reason)
    if destTy.kind != rtyFloat:
      return unsupported("UnaryOp Neg inside the boolean Switch collapse " &
        "requires an f64 destination")
  if dest == ctx.returnPlace:
    if retSeen:
      return malformed("re-assignment of return place '" & dest & "'")
    ret = expr
    retSeen = true
  else:
    var found = false
    discard collapseEnvFind(e, dest, found)
    if found:
      return malformed("re-assignment of place '" & dest & "'")
    e.add((name: dest, expr: expr))
  okErr()

type
  CollapseBindBlock = object
    ok: bool
    dest: string
    expr: RustExpr

func evalCollapseBindBlock(ctx: CollapseCtx; stmts: JsonNode;
                           env: seq[CollapseEnvEntry]; err: var Err):
    CollapseBindBlock =
  ## v1.48 (issue #984): one Switch branch block of the measured short-circuit
  ## `&&` lowering: storage tags plus exactly ONE assignment to a fresh
  ## non-return local place (measured `Local3 = Copy b` / `Local3 = false`).
  ## Any other block shape returns ok=false (the terminal-Switch rules apply).
  if stmts.isNil or stmts.kind != JArray: return
  var e = cloneCollapseEnv(env)
  var dest = ""
  var val: RustExpr = nil
  for st in stmts.elems:
    let kindNode = jField(st, "kind")
    if kindNode.isNil or kindNode.kind != JObject or
        kindNode.fields.len != 1:
      return
    let key = soleKey(kindNode)
    if evalCollapseTagStmt(ctx, kindNode, key, err):
      if err.err != rceNone: return
      continue
    if key != "Assign": return
    if dest.len != 0: return
    let payload = jField(kindNode, "Assign")
    if payload.kind != JArray or payload.elems.len != 2:
      err = malformed("malformed Assign payload")
      return
    let (de, d) = plainPlace(payload.elems[0], ctx.localNames)
    if de.err != rceNone:
      err = de
      return
    if d == ctx.returnPlace: return
    var found = false
    discard collapseEnvFind(e, d, found)
    if found:
      err = malformed("re-assignment of place '" & d & "'")
      return
    let (re, ex) = decodeCollapseRvalue(ctx, payload.elems[1], e)
    if re.err != rceNone:
      err = re
      return
    e.add((name: d, expr: ex))
    dest = d
    val = ex
  if dest.len == 0: return
  CollapseBindBlock(ok: true, dest: dest, expr: val)

func evalCollapseSwitchBind(ctx: CollapseCtx; sw: JsonNode;
                            env: seq[CollapseEnvEntry]; err: var Err):
    tuple[applied: bool, dest: string, expr: RustExpr] =
  ## v1.48 (issue #984): a boolean Switch whose branch blocks bind the SAME
  ## fresh non-return local and fall through to the statements after the
  ## Switch (the measured short-circuit `&&` lowering). The merged value is
  ## the same normalised ite expression the terminal Switch collapse builds
  ## (ite(pred, e, false) -> and(pred, e)); the local is bound to it and the
  ## suffix is evaluated in the extended environment.
  let data = jField(sw, "data")
  let branchBlocks = jField(sw, "branches")
  if sw.isNil or sw.kind != JObject or data.isNil or
      data.kind != JObject or branchBlocks.isNil or
      branchBlocks.kind != JArray or branchBlocks.elems.len == 0:
    return
  let pairSeq = jField(data, "branches")
  if pairSeq.isNil or pairSeq.kind != JArray or pairSeq.elems.len != 1:
    return
  let pair = pairSeq.elems[0]
  if pair.kind != JArray or pair.elems.len != 2: return
  let (pe, patOp) = decodeSwitchPattern(pair.elems[0], ctx.interns)
  if pe.err != rceNone or patOp.ty.kind != rtyBool: return
  let targetIdx = jIdx(pair.elems[1])
  let fallbackIdx = jIdx(jField(data, "fallback"))
  if targetIdx < 0 or fallbackIdx < 0 or
      targetIdx >= branchBlocks.elems.len or
      fallbackIdx >= branchBlocks.elems.len:
    return
  let targetStmts = jField(branchBlocks.elems[targetIdx], "statements")
  let fallbackStmts = jField(branchBlocks.elems[fallbackIdx], "statements")
  let tb = evalCollapseBindBlock(ctx, targetStmts, env, err)
  if err.err != rceNone: return
  let fb = evalCollapseBindBlock(ctx, fallbackStmts, env, err)
  if err.err != rceNone: return
  if not tb.ok or not fb.ok or tb.dest != fb.dest: return
  let (se, scrExpr) = collapseSwitchScrutinee(ctx, data, env)
  if se.err != rceNone:
    err = se
    return
  let thenE = if patOp.value != 0: tb.expr else: fb.expr
  let elseE = if patOp.value != 0: fb.expr else: tb.expr
  let r = iteNormalize(scrExpr, thenE, elseE)
  if r == nil:
    err = unsupported("Switch collapse would need `not` " &
      "(outside the closed subset)")
    return
  (true, tb.dest, r)

func evalCollapseSwitchStmt(ctx: CollapseCtx; stmts: JsonNode; i: int;
                            swNode: JsonNode; env: seq[CollapseEnvEntry];
                            cont: RustExpr; retSeen: bool;
                            err: var Err): RustExpr =
  if retSeen:
    err = unsupported("Switch after a return-place assignment in the " &
      "same block (outside the measured shape)")
    return nil
  if swNode.isNil or swNode.kind != JObject:
    err = malformed("malformed Switch payload")
    return nil
  let contExpr = evalCollapseBlock(ctx, stmts, i + 1, env, cont, err)
  if err.err != rceNone: return nil
  evalCollapseSwitch(ctx, swNode, env, contExpr, err)

func collapseBlockTail(retSeen: bool; ret, cont: RustExpr;
                       err: var Err): RustExpr =
  ## The block assigned the return place and falls through to the parent tail.
  ## The measured tail is `… Return` (returns the current value), so the branch
  ## value IS `ret`. A tail that independently produces a value would make the
  ## fall-through ambiguous → fail closed.
  if retSeen:
    if cont != nil:
      err = malformed("return place assigned and then overwritten by an " &
        "independent continuation value")
      return nil
    return ret
  cont


# ---------------------------------------------------------------------------
# v1.91 (issue #985): bounded loop admission inside the collapse path
# ---------------------------------------------------------------------------
# MEASURED SHAPE (charon 0.1.281, axiom_loop_probe scan_byte / count_zeros):
#   pre-loop:  Assign i = 0; ... (loop-carried locals are plain SSA bindings)
#   Loop {
#     StorageLive ...;
#     Assign tmp = Copy i; Assign tmp2 = Copy limit;
#     Assign c = BinaryOp(Lt, tmp, tmp2);          # guard precomputation
#     Switch on condition c [Bool false -> B_exit, fallback -> B_body]   # guard switch
#     B_exit: StorageDead ...; Break 0
#     B_body: ... body statements ...
#             [optional nested guard Switch whose one side is Break 0]
#             Assign x = AddChecked(x, 1); Assert; Assign x = Field0
#             Continue 0
#   }
#   Assign returnPlace = Copy v; Return             # single result copy
#
# CLOSED RULES (fail-closed, never widened):
#   - a Loop is admitted only when every value read inside it is bound before
#     the loop, a parameter, or a fresh single-assignment temporary of the
#     same iteration; the loop-carried variables are the pre-loop locals that
#     are assigned inside the Loop (parameters are never reassigned inside a
#     Loop -- a mutable parameter loop is refused with a named reason);
#   - at least one boolean guard Switch must peel a Break exit branch; the
#     guard is the conjunction of the continue-side conditions;
#   - a nested Switch whose branches both fall through is a conditional state
#     update, merged as ite(scrutinee, then-state, else-state);
#   - Switch branches that end with Continue/Break besides the peeled guard
#     exit, nested Loops, Calls and Returns inside a Loop stay fail-closed;
#   - the suffix after the Loop must be the measured single result copy
#     `returnPlace = Copy v` (v a loop state variable) + Return.
#   - termination / the induction invariant are NOT derived here: the rexLoop
#     node carries the state transition only; the renderer requires the
#     sidecar loop contract (invariant + decreasing fuel ranking).

func collapseBranchExitKind(stmts: JsonNode): int =
  ## 0 = falls through (or carries statements), 1 = pure Break branch,
  ## 2 = pure Continue branch (storage tags ignored).
  if stmts.isNil or stmts.kind != JArray:
    return 0
  var terminal = ""
  for st in stmts.elems:
    let kn = jField(st, "kind")
    if kn.isNil or kn.kind != JObject or kn.fields.len != 1:
      return 0
    let k = soleKey(kn)
    if k in ["StorageLive", "StorageDead", "Borrowck", "PlaceMention"]:
      continue
    if k == "Break" or k == "Continue":
      if terminal.len != 0:
        return 0
      terminal = k
      continue
    return 0
  if terminal == "Break":
    return 1
  if terminal == "Continue":
    return 2
  0

func collectLoopAssignDests(stmts: JsonNode; dests: var seq[int];
                            hasNested: var bool) =
  ## Collect every Assign destination local index inside the Loop statements,
  ## including nested Switch branch blocks.
  if stmts.isNil or stmts.kind != JArray:
    return
  for st in stmts.elems:
    let kn = jField(st, "kind")
    if kn.isNil or kn.kind != JObject or kn.fields.len != 1:
      continue
    let k = soleKey(kn)
    if k == "Assign":
      let ap = jField(kn, "Assign")
      if ap.kind == JArray and ap.elems.len == 2:
        let dk = jField(ap.elems[0], "kind")
        if not dk.isNil and dk.kind == JObject and dk.fields.hasKey("Local"):
          dests.add(jIdx(jField(dk, "Local")))
    elif k == "Switch":
      let br = jField(jField(kn, "Switch"), "branches")
      if not br.isNil and br.kind == JArray:
        for b in br.elems:
          collectLoopAssignDests(jField(b, "statements"), dests, hasNested)
    elif k == "Loop":
      hasNested = true

func evalCollapseLoopAssign(ctx: CollapseCtx; payload: JsonNode;
    state: var seq[CollapseEnvEntry]; carried: seq[string]): Err =
  if payload.kind != JArray or payload.elems.len != 2:
    return malformed("malformed Assign payload")
  let (de, dest) = plainPlace(payload.elems[0], ctx.localNames)
  if de.err != rceNone:
    return de
  let (cstarted, ce) = collapseCheckedStart(ctx, payload.elems[0],
                                            payload.elems[1], state)
  if cstarted:
    return ce
  var expr: RustExpr = nil
  let (ctook, cte) = collapseCheckedTake(ctx, payload.elems[1], expr)
  if ctook:
    if cte.err != rceNone:
      return cte
  else:
    let (re, ex) = decodeCollapseRvalue(ctx, payload.elems[1], state)
    if re.err != rceNone:
      return re
    expr = ex
  if dest == ctx.returnPlace:
    return unsupported("return place assigned inside a Loop outside the " &
      "admitted loop shape")
  if dest in carried:
    collapseEnvSet(state, dest, expr)
    return okErr()
  var found = false
  discard collapseEnvFind(state, dest, found)
  if found:
    return malformed("re-assignment of place '" & dest & "' inside a Loop " &
      "(only pre-loop loop-carried variables may be reassigned)")
  state.add((name: dest, expr: expr))
  okErr()

func evalCollapseLoopBlock(ctx: CollapseCtx; stmts: JsonNode; start: int;
    state: seq[CollapseEnvEntry]; carried: seq[string]; conds: seq[RustExpr];
    depth: int; err: var Err): CollapseLoopEval

func loopMergeBranches(ctx: CollapseCtx; scrExpr: RustExpr;
    base, teEnv, eeEnv: seq[CollapseEnvEntry]; err: var Err):
    seq[CollapseEnvEntry] =
  ## v1.91 (issue #985): merge the two fall-through branch states of a
  ## conditional Switch inside a Loop into one state: equal values are kept,
  ## a value changed on one side only becomes `ite(scrutinee, then, else)`,
  ## and a fresh single-assignment temporary bound on one branch only is
  ## dropped from the merged state.
  result = cloneCollapseEnv(base)
  var names: seq[string] = @[]
  for x in teEnv:
    if x.name notin names:
      names.add(x.name)
  for x in eeEnv:
    if x.name notin names:
      names.add(x.name)
  for nm in names:
    var tf = false
    let tv = collapseEnvFind(teEnv, nm, tf)
    var ef = false
    let ev = collapseEnvFind(eeEnv, nm, ef)
    var of0 = false
    let ov = collapseEnvFind(base, nm, of0)
    let thenV = if tf: tv else: (if of0: ov else: nil)
    let elseV = if ef: ev else: (if of0: ov else: nil)
    if thenV == elseV:
      continue
    if not of0 and (tf != ef or thenV == nil or elseV == nil):
      if tf and not ef:
        collapseEnvSet(result, nm, tv)
      elif ef and not tf:
        collapseEnvSet(result, nm, ev)
      continue
    if thenV == nil or elseV == nil:
      err = malformed("conditional branch inside a Loop loses place '" & nm & "'")
      return
    collapseEnvSet(result, nm,
      RustExpr(kind: rexIte, cond: scrExpr, thenExpr: thenV, elseExpr: elseV))

func evalCollapseLoopSwitch(ctx: CollapseCtx; kindNode: JsonNode;
    state: seq[CollapseEnvEntry]; carried: seq[string];
    conds: seq[RustExpr]; depth: int; err: var Err): CollapseLoopEval =
  ## v1.91 (issue #985): evaluate a Switch statement inside a Loop: a guard
  ## switch (one side pure Break) extends the guard conjunction, a
  ## conditional switch merges the two fall-through branch states.
  result = CollapseLoopEval(flow: clfBody, env: cloneCollapseEnv(state),
                            conds: conds)
  let sw = jField(kindNode, "Switch")
  let data = jField(sw, "data")
  let branchBlocks = jField(sw, "branches")
  if data.isNil or data.kind != JObject or branchBlocks.isNil or
      branchBlocks.kind != JArray or branchBlocks.elems.len == 0:
    err = malformed("Switch without data/branches")
    return
  let (se, scrExpr) = collapseSwitchScrutinee(ctx, data, result.env)
  if se.err != rceNone:
    err = se
    return
  let pairSeq = jField(data, "branches")
  if pairSeq.isNil or pairSeq.kind != JArray or pairSeq.elems.len != 1:
    err = unsupported("Switch inside a Loop with more than one branch " &
      "pattern (outside the admitted boolean shape)")
    return
  let pair = pairSeq.elems[0]
  if pair.kind != JArray or pair.elems.len != 2:
    err = malformed("malformed Switch branch pair")
    return
  let (pe, patOp) = decodeSwitchPattern(pair.elems[0], ctx.interns)
  if pe.err != rceNone:
    err = pe
    return
  if patOp.ty.kind != rtyBool:
    err = unsupported("Switch inside a Loop on a non-bool scrutinee " &
      "(outside the admitted boolean shape)")
    return
  let targetIdx = jIdx(pair.elems[1])
  let fallbackIdx = jIdx(jField(data, "fallback"))
  if targetIdx < 0 or fallbackIdx < 0 or
      targetIdx >= branchBlocks.elems.len or
      fallbackIdx >= branchBlocks.elems.len:
    err = malformed("Switch target/fallback index out of range")
    return
  let targetStmts = jField(branchBlocks.elems[targetIdx], "statements")
  let fallbackStmts = jField(branchBlocks.elems[fallbackIdx], "statements")
  if targetStmts.isNil or targetStmts.kind != JArray or
      fallbackStmts.isNil or fallbackStmts.kind != JArray:
    err = malformed("Switch branch block without statements array")
    return
  let tk = collapseBranchExitKind(targetStmts)
  let fk = collapseBranchExitKind(fallbackStmts)
  let patTrue = patOp.value != 0
  if (tk == 1) != (fk == 1):
    # Guard switch: exactly one side is the pure Break exit branch. The
    # other side continues the iteration; the guard conjunct is the
    # condition under which that side is taken.
    var continueStmts: JsonNode
    var guardCond: RustExpr
    if tk == 1:
      continueStmts = fallbackStmts
      guardCond = if patTrue: RustExpr(kind: rexNot, notArg: scrExpr)
                  else: scrExpr
    else:
      continueStmts = targetStmts
      guardCond = if patTrue: scrExpr
                  else: RustExpr(kind: rexNot, notArg: scrExpr)
    var conds2: seq[RustExpr] = @[]
    for c0 in result.conds:
      conds2.add(c0)
    conds2.add(guardCond)
    let sub = evalCollapseLoopBlock(ctx, continueStmts, 0, result.env,
                                    carried, conds2, depth + 1, err)
    if err.err != rceNone:
      return
    if sub.flow == clfBody:
      result.env = sub.env
      result.conds = conds2
      result.flow = clfBody
      return
    result = sub
    return
  if tk != 0 or fk != 0:
    err = unsupported("Switch inside a Loop with a Continue/Break branch " &
      "outside the admitted guard shape")
    return
  let thenStmts = if patTrue: targetStmts else: fallbackStmts
  let elseStmts = if patTrue: fallbackStmts else: targetStmts
  let te = evalCollapseLoopBlock(ctx, thenStmts, 0, result.env, carried,
                                 result.conds, depth + 1, err)
  if err.err != rceNone:
    return
  if te.flow != clfBody:
    err = unsupported("Switch branch inside a Loop with Continue/Break " &
      "outside the admitted guard shape")
    return
  let ee = evalCollapseLoopBlock(ctx, elseStmts, 0, result.env, carried,
                                 result.conds, depth + 1, err)
  if err.err != rceNone:
    return
  if ee.flow != clfBody:
    err = unsupported("Switch branch inside a Loop with Continue/Break " &
      "outside the admitted guard shape")
    return
  result.env = loopMergeBranches(ctx, scrExpr, result.env, te.env, ee.env, err)

func evalCollapseLoopBlock(ctx: CollapseCtx; stmts: JsonNode; start: int;
    state: seq[CollapseEnvEntry]; carried: seq[string]; conds: seq[RustExpr];
    depth: int; err: var Err): CollapseLoopEval =
  ## State-threading evaluation of loop statements (see the block comment
  ## above). `state` maps every visible place to its current-iteration value
  ## expression; loop-carried variables are replaced functionally on assign.
  result.flow = clfBody
  result.env = cloneCollapseEnv(state)
  result.conds = conds
  if depth > 16:
    err = unsupported("Loop body nesting deeper than 16 switches (outside " &
      "the admitted loop shape)")
    return
  var i = start
  while i < stmts.len:
    let st = stmts.elems[i]
    let kindNode = jField(st, "kind")
    if kindNode.isNil:
      err = malformed("statement without 'kind'")
      return
    if kindNode.kind == JString:
      if kindNode.str == "Continue" or kindNode.str == "Break":
        result.flow = if kindNode.str == "Break": clfBreak else: clfContinue
        return
      err = unsupported("statement kind '" & kindNode.str &
        "' inside a Loop outside the admitted loop shape")
      return
    if kindNode.kind != JObject or kindNode.fields.len != 1:
      err = malformed("malformed statement kind " & shapeName(kindNode))
      return
    let key = soleKey(kindNode)
    if key == "Break" or key == "Continue":
      result.flow = if key == "Break": clfBreak else: clfContinue
      return
    if evalCollapseTagStmt(ctx, kindNode, key, err):
      if err.err != rceNone:
        return
      inc i
      continue
    if key == "Loop":
      err = unsupported("nested Loop inside a Loop outside the admitted shape")
      return
    if key == "Call":
      err = unsupported("Call inside a Loop outside the admitted loop shape")
      return
    if key == "Assert":
      let ar = collapseCheckedEvalAssert(ctx, jField(kindNode, "Assert"))
      if ar.err != rceNone:
        err = ar
        return
      inc i
      continue
    if key == "Assign":
      let er = evalCollapseLoopAssign(ctx, jField(kindNode, "Assign"),
                                      result.env, carried)
      if er.err != rceNone:
        err = er
        return
      inc i
      continue
    if key != "Switch":
      err = unsupported("statement kind '" & key &
        "' inside a Loop outside the admitted loop shape")
      return
    let sub = evalCollapseLoopSwitch(ctx, kindNode, result.env, carried,
                                     result.conds, depth, err)
    if err.err != rceNone:
      return
    if sub.flow != clfBody:
      result = sub
      return
    result.env = sub.env
    result.conds = sub.conds
    inc i
    continue
  result.flow = clfBody

func evalCollapseLoopStmt(ctx: CollapseCtx; loopNode: JsonNode;
    env: seq[CollapseEnvEntry]; err: var Err): CollapseLoopResult =
  ## Admit the measured bounded while-loop shape into a rexLoop node (see
  ## the block comment above). `env` is the pre-loop collapse environment.
  if loopNode.isNil or loopNode.kind != JObject:
    err = malformed("malformed Loop payload")
    return
  let stmts = jField(loopNode, "statements")
  if stmts.isNil or stmts.kind != JArray:
    err = malformed("Loop without a statements array")
    return
  var destIdxs: seq[int] = @[]
  var hasNested = false
  collectLoopAssignDests(stmts, destIdxs, hasNested)
  if hasNested:
    err = unsupported("nested Loop inside a Loop outside the admitted shape")
    return
  var assignedNames: seq[string] = @[]
  for idx in destIdxs:
    let nm = ctx.localNames.getOrDefault(idx, "")
    if nm.len > 0 and nm notin assignedNames:
      assignedNames.add(nm)
  for pn in ctx.paramNames:
    if pn in assignedNames:
      err = unsupported("re-assignment of parameter '" & pn &
        "' inside a Loop outside the admitted loop-carried local shape")
      return
  if ctx.returnPlace in assignedNames:
    err = unsupported("return place assigned inside a Loop outside the " &
      "admitted loop shape")
    return
  var carried: seq[string] = @[]
  for e in env:
    if e.name in assignedNames and e.name notin carried:
      carried.add(e.name)
  if carried.len == 0:
    err = unsupported("Loop without a loop-carried local state variable " &
      "(outside the admitted while shape)")
    return
  var varTys: seq[RustType] = @[]
  for v in carried:
    if ctx.state == nil or not ctx.state.varTys.hasKey(v):
      err = unsupported("loop-carried variable '" & v & "' has no recorded " &
        "pre-loop type (outside the admitted loop shape)")
      return
    let vt = ctx.state.varTys.getOrDefault(v)
    if vt.kind != rtyInt or vt.widthBits notin {8, 32, 64}:
      err = unsupported("loop-carried variable '" & v & "' type outside the " &
        "closed width-uniform integer set (u8/u32/u64)")
      return
    varTys.add(vt)
  var inits: seq[RustExpr] = @[]
  for v in carried:
    var found = false
    let iv = collapseEnvFind(env, v, found)
    if not found or iv == nil:
      err = malformed("loop-carried variable '" & v & "' has no pre-loop value")
      return
    inits.add(iv)
  # Build the per-iteration identity state: drop the pre-loop bindings of the
  # carried variables, add the identity operand for each.
  var state: seq[CollapseEnvEntry] = @[]
  for e in env:
    if e.name in carried:
      continue
    state.add(e)
  for q, v in carried:
    state.add((name: v, expr: RustExpr(kind: rexOperand,
      operand: RustOperand(kind: ropMove, place: v))))
  var evErr = okErr()
  let ev = evalCollapseLoopBlock(ctx, stmts, 0, state, carried, @[], 0, evErr)
  if evErr.err != rceNone:
    err = evErr
    return
  if ctx.state != nil and ctx.state.checked.active:
    err = malformed("checked add/sub tuple at end of Loop without its " &
      "overflow assert / value extraction")
    return
  if ev.flow == clfBreak:
    err = unsupported("Loop body unconditionally breaks (outside the admitted " &
      "guarded-loop shape)")
    return
  if ev.conds.len == 0:
    err = unsupported("Loop without a boolean guard Switch (unbounded loop) " &
      "outside the admitted bounded while shape")
    return
  var guard = ev.conds[0]
  for q in 1 ..< ev.conds.len:
    guard = mkBinaryExpr(rboAnd, guard, ev.conds[q])
  var nexts: seq[RustExpr] = @[]
  for v in carried:
    var nf = false
    let nv = collapseEnvFind(ev.env, v, nf)
    if not nf or nv == nil:
      err = malformed("loop-carried variable '" & v & "' lost its transition")
      return
    nexts.add(nv)
  let node = RustExpr(kind: rexLoop, loopGuard: guard, loopVars: carried,
                      loopVarTys: varTys, loopInits: inits, loopNext: nexts,
                      loopResultIdx: 0)
  result.node = node
  result.loopVars = carried

func bodyNeedsCollapse(stmts: JsonNode; selfFunIdx: int): bool =
  ## Top-level discriminator between the straight-line and collapse paths: a
  ## top-level Switch, a top-level Loop (v1.91, issue #985), or a top-level
  ## Call to the function itself (v1.91 structural self-recursion; a call to
  ## any other callee still fails closed in the straight-line path).
  if stmts.isNil or stmts.kind != JArray: return false
  for st in stmts.elems:
    let kindNode = jField(st, "kind")
    if kindNode.isNil or kindNode.kind != JObject: continue
    let k = soleKey(kindNode)
    if k == "Switch" or k == "Loop":
      return true
    if k == "Call" and selfFunIdx >= 0:
      let call = jField(jField(kindNode, "Call"), "call")
      let regular = jField(jField(call, "func"), "Regular")
      let ck = jField(regular, "kind")
      if not ck.isNil and ck.kind == JObject and ck.fields.hasKey("Fun") and
          jIdx(jField(ck, "Fun")) == selfFunIdx:
        return true
  false

func evalCollapseBlock(ctx: CollapseCtx; stmts: JsonNode; start: int;
                       env: seq[CollapseEnvEntry]; cont: RustExpr;
                       err: var Err): RustExpr =
  ## Evaluate `stmts[start..]` to ONE expression. `cont` is the value of
  ## falling through the end of the block (nil = poison). A Return overrides
  ## `cont`; a Switch is terminal (its branches fall through to the tail).
  var e = cloneCollapseEnv(env)
  var ret: RustExpr = nil
  var retSeen = false
  var i = start
  while i < stmts.len:
    let st = stmts.elems[i]
    let kindNode = jField(st, "kind")
    if kindNode.isNil:
      err = malformed("statement without 'kind'")
      return nil
    let term = evalCollapseTerminal(kindNode, ret, retSeen)
    if term.err.err != rceNone:
      err = term.err
      return nil
    case term.flow
    of cfReturn: return term.value
    of cfStop: return nil
    of cfContinue: discard
    if kindNode.kind != JObject or kindNode.fields.len != 1:
      err = malformed("malformed statement kind " & shapeName(kindNode))
      return nil
    let key = soleKey(kindNode)
    if evalCollapseTagStmt(ctx, kindNode, key, err):
      if err.err != rceNone: return nil
    elif key == "Assign":
      let re = evalCollapseAssign(ctx, jField(kindNode, "Assign"), e, ret,
                                  retSeen)
      if re.err != rceNone:
        err = re
        return nil
    elif key == "Switch":
      let swNode = jField(kindNode, "Switch")
      if not retSeen:
        let lsw = evalCollapseSwitchBind(ctx, swNode, e, err)
        if err.err != rceNone: return nil
        if lsw.applied:
          e.add((name: lsw.dest, expr: lsw.expr))
          inc i
          continue
      return evalCollapseSwitchStmt(ctx, stmts, i, swNode, e, cont, retSeen,
                                    err)
    elif key == "Call":
      let cr = evalCollapseCall(ctx, jField(kindNode, "Call"), e, err)
      if err.err != rceNone: return nil
      if cr.dest == ctx.returnPlace:
        if retSeen:
          err = malformed("re-assignment of return place '" & cr.dest & "'")
          return nil
        ret = cr.expr
        retSeen = true
      else:
        e.add((name: cr.dest, expr: cr.expr))
    elif key == "Assert":
      let ar = collapseCheckedEvalAssert(ctx, jField(kindNode, "Assert"))
      if ar.err != rceNone:
        err = ar
        return nil
    elif key == "Loop":
      if retSeen:
        err = unsupported("Loop after a return-place assignment in the same " &
          "block (outside the measured shape)")
        return nil
      let lr = evalCollapseLoopStmt(ctx, jField(kindNode, "Loop"), e, err)
      if err.err != rceNone:
        return nil
      # v1.91 (issue #985): the suffix after the Loop must be the measured
      # single loop-result copy into the return place plus the Return.
      var j = i + 1
      var resultVar = ""
      while j < stmts.len:
        let sj = stmts.elems[j]
        let kj = jField(sj, "kind")
        if kj.isNil:
          err = malformed("statement without 'kind'")
          return nil
        if kj.kind == JObject and kj.fields.len == 1 and
            soleKey(kj) == "Assign":
          if resultVar.len != 0:
            err = unsupported("more than one assignment after a Loop " &
              "(outside the single result-copy shape)")
            return nil
          let ap = jField(kj, "Assign")
          if ap.kind != JArray or ap.elems.len != 2:
            err = malformed("malformed Assign payload")
            return nil
          let (dpe, dname) = plainPlace(ap.elems[0], ctx.localNames)
          if dpe.err != rceNone:
            err = dpe
            return nil
          if dname != ctx.returnPlace:
            err = unsupported("statement after a Loop that does not assign " &
              "the return place (outside the single result-copy shape)")
            return nil
          let rvj = ap.elems[1]
          if rvj.kind != JObject or rvj.fields.len != 1 or
              soleKey(rvj) != "Use":
            err = unsupported("return-place value after a Loop is not a Use " &
              "rvalue (outside the single result-copy shape)")
            return nil
          let up = jField(rvj, "Use")
          if up.kind != JArray or up.elems.len != 2:
            err = malformed("malformed Use rvalue payload")
            return nil
          let (oe, op) = decodeOperand(up.elems[0], ctx.localNames,
                                       ctx.interns)
          if oe.err != rceNone:
            err = oe
            return nil
          if op.kind notin {ropCopy, ropMove} or op.place notin lr.loopVars:
            err = unsupported("return-place value after a Loop is not a copy " &
              "of a loop state variable (outside the single result-copy shape)")
            return nil
          resultVar = op.place
        elif kj.kind == JObject and kj.fields.len == 1 and
            evalCollapseTagStmt(ctx, kj, soleKey(kj), err):
          if err.err != rceNone:
            return nil
        elif kj.kind == JString and kj.str == "Return":
          if resultVar.len == 0:
            err = malformed("Return after a Loop without the loop-result copy")
            return nil
          var ridx = -1
          for q in 0 ..< lr.loopVars.len:
            if lr.loopVars[q] == resultVar:
              ridx = q
          if ridx < 0:
            err = malformed("loop result variable not found in loop state")
            return nil
          lr.node.loopResultIdx = ridx
          return lr.node
        else:
          err = unsupported("statement after a Loop outside the measured " &
            "single-return shape")
          return nil
        inc j
      err = malformed("Loop without a trailing Return in its block")
      return nil
    else:
      err = unsupported("statement kind '" & key &
        "' outside the closed v1 grammar")
      return nil
    inc i
  collapseBlockTail(retSeen, ret, cont, err)

func collapseBody(ctx: CollapseCtx; stmts: JsonNode; params: seq[RustParam];
                  c: var RustCanonical): Err =
  ## Build the collapsed canonical body: one Assign(returnPlace,
  ## rrvExpr(tree)) + Return. The tree is the whole function meaning.
  var env: seq[CollapseEnvEntry] = @[]
  for p in params:
    env.add((name: p.name,
             expr: RustExpr(kind: rexOperand,
                            operand: RustOperand(kind: ropCopy,
                                                 place: p.name))))
  var err = okErr()
  let expr = evalCollapseBlock(ctx, stmts, 0, env, nil, err)
  if err.err != rceNone:
    return err
  if ctx.state != nil and ctx.state.checked.active:
    return malformed("checked add/sub tuple at end of body without its " &
      "overflow assert / value extraction")
  if ctx.state != nil and ctx.state.sawOverflow:
    c.failureMode = rfmPanicOnOverflowObserved
  if expr == nil:
    return malformed("boolean Switch collapse produced no return value")
  c.body.add(RustStmt(kind: rskAssign, dest: ctx.returnPlace,
                      rvalue: RustRvalue(kind: rrvExpr, expr: expr)))
  c.body.add(RustStmt(kind: rskReturn))
  okErr()

func collapseCallOneF64Arg(ctx: CollapseCtx; callPayload: JsonNode;
                           env: seq[CollapseEnvEntry]; notAdmitted: string;
                           err: var Err): tuple[e: Err, expr: RustExpr] =
  ## v1.49-v1.60 (issue #984): the shared one-f64-argument adapter of the
  ## collapsed Call shapes: safety Inherit, exactly ONE Move/Copy argument
  ## whose type annotation is f64, decoded into the operand expression (the
  ## argument must be a place already bound in the collapse environment).
  ## Extracted from `evalCollapseCall` in v1.60 to keep the function inside
  ## the effective-SLOC budget; every check and message is unchanged.
  let safety = jStr(jField(callPayload, "safety"), "")
  if safety != "Inherit":
    return (unsupported(notAdmitted & "safety '" & safety & "'"), nil)
  let args = jField(callPayload, "args")
  if args.isNil or args.kind != JArray or args.elems.len != 1:
    return (unsupported(notAdmitted & "argument count outside the measured " &
      "one-f64-argument shape"), nil)
  let argNode = args.elems[0]
  let argKey = soleKey(argNode)
  if argKey != "Copy" and argKey != "Move":
    return (unsupported(notAdmitted & "argument kind " & shapeName(argNode) &
      " (typed f64 place only)"), nil)
  let argTyRef = jField(jField(argNode, argKey), "ty")
  if argTyRef.isNil:
    return (malformed("Call argument without a type annotation"), nil)
  if not decodeTypeIsF64(argTyRef, ctx.interns, ctx.typeDecls):
    return (unsupported(notAdmitted & "argument type is not f64"), nil)
  let (ae, argOp) = decodeOperand(argNode, ctx.localNames, ctx.interns)
  if ae.err != rceNone:
    return (ae, nil)
  collapseOperandToExpr(ctx, argOp, env)

func collapseCopySignCall(ctx: CollapseCtx; callPayload: JsonNode;
                          env: seq[CollapseEnvEntry]; notAdmitted: string;
                          err: var Err): tuple[dest: string, expr: RustExpr] =
  ## v1.64/v1.70 (issue #984): the measured collapsed f64::copysign Call
  ## returning into the return place (`if x.is_finite() { x.copysign(1.0) }
  ## else { x }` and, since v1.70, `if x.is_finite() { x.copysign(x) } else
  ## { x }`): safety Inherit, TWO arguments (an f64 place bound in the collapse
  ## environment, then an EXACT f64 constant (v1.64) or an f64 place bound in
  ## the collapse environment (v1.70)), a return-place destination of type
  ## f64. Binds the destination to rexF64CopySign(magnitude, sign).
  let safety = jStr(jField(callPayload, "safety"), "")
  if safety != "Inherit":
    err = unsupported(notAdmitted & "safety '" & safety & "'")
    return
  let args = jField(callPayload, "args")
  if args.isNil or args.kind != JArray or args.elems.len != 2:
    err = unsupported(notAdmitted & "argument count outside the measured " &
      "place-plus-constant-or-place shape of copysign")
    return
  let magNode = args.elems[0]
  let magKey = soleKey(magNode)
  if magKey != "Copy" and magKey != "Move":
    err = unsupported(notAdmitted & "copysign magnitude kind " &
      shapeName(magNode) & " (typed f64 place only)")
    return
  let magTyRef = jField(jField(magNode, magKey), "ty")
  if magTyRef.isNil:
    err = malformed("Call argument without a type annotation")
    return
  if not decodeTypeIsF64(magTyRef, ctx.interns, ctx.typeDecls):
    err = unsupported(notAdmitted & "argument type is not f64")
    return
  let (moe, magOp) = decodeOperand(magNode, ctx.localNames, ctx.interns)
  if moe.err != rceNone:
    err = moe
    return
  let (mle, magExpr) = collapseOperandToExpr(ctx, magOp, env)
  if mle.err != rceNone:
    err = mle
    return
  let signNode = args.elems[1]
  let signKey = soleKey(signNode)
  if signKey != "Const" and signKey != "Constant" and signKey != "Move" and
      signKey != "Copy":
    err = unsupported(notAdmitted & "copysign sign kind " &
      shapeName(signNode) & " (exact f64 constant or place only)")
    return
  if signKey == "Move" or signKey == "Copy":
    let signTyRef = jField(jField(signNode, signKey), "ty")
    if signTyRef.isNil:
      err = malformed("Call argument without a type annotation")
      return
    if not decodeTypeIsF64(signTyRef, ctx.interns, ctx.typeDecls):
      err = unsupported(notAdmitted & "argument type is not f64")
      return
  let (soe, signOp) = decodeOperand(signNode, ctx.localNames, ctx.interns)
  if soe.err != rceNone:
    err = soe
    return
  if signOp.kind == ropConstant and signOp.ty.kind != rtyFloat:
    err = unsupported(notAdmitted & "copysign sign constant type is not f64")
    return
  let (sle, signExpr) = collapseOperandToExpr(ctx, signOp, env)
  if sle.err != rceNone:
    err = sle
    return
  let destNode = jField(callPayload, "dest")
  let (de, dest) = plainPlace(destNode, ctx.localNames)
  if de.err != rceNone:
    err = de
    return
  if dest != ctx.returnPlace:
    var found = false
    discard collapseEnvFind(env, dest, found)
    if found:
      err = malformed("re-assignment of place '" & dest & "'")
      return
  let destTyRef = jField(destNode, "ty")
  if destTyRef.isNil:
    err = malformed("Call destination without a type annotation")
    return
  let (dte, destTy) = decodeTypeRef(destTyRef, ctx.interns, ctx.typeDecls)
  if dte.err != rceNone:
    err = malformed("Call destination type: " & dte.reason)
    return
  if destTy.kind != rtyFloat:
    err = unsupported(notAdmitted & "copysign destination type is not f64")
    return
  (dest, RustExpr(kind: rexF64CopySign, copySignMagArg: magExpr,
                  copySignSignArg: signExpr))

func collapseMaxCall(ctx: CollapseCtx; callPayload: JsonNode;
                     env: seq[CollapseEnvEntry]; notAdmitted: string;
                     err: var Err): tuple[dest: string, expr: RustExpr] =
  ## v1.65/v1.68 (issue #984): the measured collapsed f64::max Call returning
  ## into the return place (`if x.is_finite() { x.max(0.5) } else { x }` and,
  ## since v1.68, `if x.is_finite() { x.max(x) } else { x }`): safety Inherit,
  ## TWO arguments (an f64 place bound in the collapse environment, then an
  ## EXACT f64 constant (v1.65) or an f64 place bound in the collapse
  ## environment (v1.68)), a return-place destination of type f64. Binds the
  ## destination to rexF64Max(lhs, rhs). v1.75 (issue #984) also admits the
  ## measured `if x.is_finite() { 1.0_f64.max(x) } else { x }` lhs: the lhs
  ## may be an EXACT f64 constant as well as an f64 place (the rhs shapes
  ## are unchanged).
  let safety = jStr(jField(callPayload, "safety"), "")
  if safety != "Inherit":
    err = unsupported(notAdmitted & "safety '" & safety & "'")
    return
  let args = jField(callPayload, "args")
  if args.isNil or args.kind != JArray or args.elems.len != 2:
    err = unsupported(notAdmitted & "argument count outside the measured " &
      "place-plus-constant-or-place shape of max")
    return
  let magNode = args.elems[0]
  let magKey = soleKey(magNode)
  if magKey != "Copy" and magKey != "Move" and magKey != "Const" and
      magKey != "Constant":
    err = unsupported(notAdmitted & "max lhs kind " &
      shapeName(magNode) & " (exact f64 constant or typed f64 place only)")
    return
  if magKey == "Move" or magKey == "Copy":
    let magTyRef = jField(jField(magNode, magKey), "ty")
    if magTyRef.isNil:
      err = malformed("Call argument without a type annotation")
      return
    if not decodeTypeIsF64(magTyRef, ctx.interns, ctx.typeDecls):
      err = unsupported(notAdmitted & "argument type is not f64")
      return
  let (moe, magOp) = decodeOperand(magNode, ctx.localNames, ctx.interns)
  if moe.err != rceNone:
    err = moe
    return
  if magOp.kind == ropConstant and magOp.ty.kind != rtyFloat:
    err = unsupported(notAdmitted & "max lhs constant type is not f64")
    return
  let (mle, magExpr) = collapseOperandToExpr(ctx, magOp, env)
  if mle.err != rceNone:
    err = mle
    return
  let signNode = args.elems[1]
  let signKey = soleKey(signNode)
  if signKey != "Const" and signKey != "Constant" and signKey != "Move" and
      signKey != "Copy":
    err = unsupported(notAdmitted & "max rhs kind " &
      shapeName(signNode) & " (exact f64 constant or place only)")
    return
  if signKey == "Move" or signKey == "Copy":
    let signTyRef = jField(jField(signNode, signKey), "ty")
    if signTyRef.isNil:
      err = malformed("Call argument without a type annotation")
      return
    if not decodeTypeIsF64(signTyRef, ctx.interns, ctx.typeDecls):
      err = unsupported(notAdmitted & "argument type is not f64")
      return
  let (soe, signOp) = decodeOperand(signNode, ctx.localNames, ctx.interns)
  if soe.err != rceNone:
    err = soe
    return
  if signOp.kind == ropConstant and signOp.ty.kind != rtyFloat:
    err = unsupported(notAdmitted & "max rhs constant type is not f64")
    return
  let (sle, signExpr) = collapseOperandToExpr(ctx, signOp, env)
  if sle.err != rceNone:
    err = sle
    return
  let destNode = jField(callPayload, "dest")
  let (de, dest) = plainPlace(destNode, ctx.localNames)
  if de.err != rceNone:
    err = de
    return
  if dest != ctx.returnPlace:
    var found = false
    discard collapseEnvFind(env, dest, found)
    if found:
      err = malformed("re-assignment of place '" & dest & "'")
      return
  let destTyRef = jField(destNode, "ty")
  if destTyRef.isNil:
    err = malformed("Call destination without a type annotation")
    return
  let (dte, destTy) = decodeTypeRef(destTyRef, ctx.interns, ctx.typeDecls)
  if dte.err != rceNone:
    err = malformed("Call destination type: " & dte.reason)
    return
  if destTy.kind != rtyFloat:
    err = unsupported(notAdmitted & "max destination type is not f64")
    return
  (dest, RustExpr(kind: rexF64Max, maxLhsArg: magExpr, maxRhsArg: signExpr))

func collapseMinCall(ctx: CollapseCtx; callPayload: JsonNode;
                     env: seq[CollapseEnvEntry]; notAdmitted: string;
                     err: var Err): tuple[dest: string, expr: RustExpr] =
  ## v1.66/v1.69 (issue #984): the measured collapsed f64::min Call returning
  ## into the return place (`if x.is_finite() { x.min(0.5) } else { x }` and,
  ## since v1.69, `if x.is_finite() { x.min(x) } else { x }`): safety Inherit,
  ## TWO arguments (an f64 place bound in the collapse environment, then an
  ## EXACT f64 constant (v1.66) or an f64 place bound in the collapse
  ## environment (v1.69)), a return-place destination of type f64. Binds the
  ## destination to rexF64Min(lhs, rhs). v1.75 (issue #984) also admits the
  ## measured `if x.is_finite() { 1.0_f64.min(x) } else { x }` lhs: the lhs
  ## may be an EXACT f64 constant as well as an f64 place (the rhs shapes
  ## are unchanged).
  let safety = jStr(jField(callPayload, "safety"), "")
  if safety != "Inherit":
    err = unsupported(notAdmitted & "safety '" & safety & "'")
    return
  let args = jField(callPayload, "args")
  if args.isNil or args.kind != JArray or args.elems.len != 2:
    err = unsupported(notAdmitted & "argument count outside the measured " &
      "place-plus-constant-or-place shape of min")
    return
  let magNode = args.elems[0]
  let magKey = soleKey(magNode)
  if magKey != "Copy" and magKey != "Move" and magKey != "Const" and
      magKey != "Constant":
    err = unsupported(notAdmitted & "min lhs kind " &
      shapeName(magNode) & " (exact f64 constant or typed f64 place only)")
    return
  if magKey == "Move" or magKey == "Copy":
    let magTyRef = jField(jField(magNode, magKey), "ty")
    if magTyRef.isNil:
      err = malformed("Call argument without a type annotation")
      return
    if not decodeTypeIsF64(magTyRef, ctx.interns, ctx.typeDecls):
      err = unsupported(notAdmitted & "argument type is not f64")
      return
  let (moe, magOp) = decodeOperand(magNode, ctx.localNames, ctx.interns)
  if moe.err != rceNone:
    err = moe
    return
  if magOp.kind == ropConstant and magOp.ty.kind != rtyFloat:
    err = unsupported(notAdmitted & "min lhs constant type is not f64")
    return
  let (mle, magExpr) = collapseOperandToExpr(ctx, magOp, env)
  if mle.err != rceNone:
    err = mle
    return
  let signNode = args.elems[1]
  let signKey = soleKey(signNode)
  if signKey != "Const" and signKey != "Constant" and signKey != "Move" and
      signKey != "Copy":
    err = unsupported(notAdmitted & "min rhs kind " &
      shapeName(signNode) & " (exact f64 constant or place only)")
    return
  if signKey == "Move" or signKey == "Copy":
    let signTyRef = jField(jField(signNode, signKey), "ty")
    if signTyRef.isNil:
      err = malformed("Call argument without a type annotation")
      return
    if not decodeTypeIsF64(signTyRef, ctx.interns, ctx.typeDecls):
      err = unsupported(notAdmitted & "argument type is not f64")
      return
  let (soe, signOp) = decodeOperand(signNode, ctx.localNames, ctx.interns)
  if soe.err != rceNone:
    err = soe
    return
  if signOp.kind == ropConstant and signOp.ty.kind != rtyFloat:
    err = unsupported(notAdmitted & "min rhs constant type is not f64")
    return
  let (sle, signExpr) = collapseOperandToExpr(ctx, signOp, env)
  if sle.err != rceNone:
    err = sle
    return
  let destNode = jField(callPayload, "dest")
  let (de, dest) = plainPlace(destNode, ctx.localNames)
  if de.err != rceNone:
    err = de
    return
  if dest != ctx.returnPlace:
    var found = false
    discard collapseEnvFind(env, dest, found)
    if found:
      err = malformed("re-assignment of place '" & dest & "'")
      return
  let destTyRef = jField(destNode, "ty")
  if destTyRef.isNil:
    err = malformed("Call destination without a type annotation")
    return
  let (dte, destTy) = decodeTypeRef(destTyRef, ctx.interns, ctx.typeDecls)
  if dte.err != rceNone:
    err = malformed("Call destination type: " & dte.reason)
    return
  if destTy.kind != rtyFloat:
    err = unsupported(notAdmitted & "min destination type is not f64")
    return
  (dest, RustExpr(kind: rexF64Min, minLhsArg: magExpr, minRhsArg: signExpr))

func collapseClampCall(ctx: CollapseCtx; callPayload: JsonNode;
                     env: seq[CollapseEnvEntry]; notAdmitted: string;
                     err: var Err): tuple[dest: string, expr: RustExpr] =
  ## v1.67/v1.71 (issue #984): the measured collapsed f64::clamp Call
  ## returning into the return place (`if x.is_finite() { x.clamp(0.0, 1.0) }
  ## else { x }` and, since v1.71, `if x.is_finite() { x.clamp(x, x) } else
  ## { x }`): safety Inherit, THREE arguments (an f64 place bound in the
  ## collapse environment, then the lo and hi bounds, each an EXACT f64
  ## constant (v1.67) or an f64 place bound in the collapse environment
  ## (v1.71)), a return-place destination of type f64. Binds the destination
  ## to rexF64Clamp(x, lo, hi).
  let safety = jStr(jField(callPayload, "safety"), "")
  if safety != "Inherit":
    err = unsupported(notAdmitted & "safety '" & safety & "'")
    return
  let args = jField(callPayload, "args")
  if args.isNil or args.kind != JArray or args.elems.len != 3:
    err = unsupported(notAdmitted & "argument count outside the measured " &
      "place-plus-two-constants-or-places shape of clamp")
    return
  let xNode = args.elems[0]
  let xKey = soleKey(xNode)
  if xKey != "Copy" and xKey != "Move":
    err = unsupported(notAdmitted & "clamp value kind " &
      shapeName(xNode) & " (typed f64 place only)")
    return
  let xTyRef = jField(jField(xNode, xKey), "ty")
  if xTyRef.isNil:
    err = malformed("Call argument without a type annotation")
    return
  if not decodeTypeIsF64(xTyRef, ctx.interns, ctx.typeDecls):
    err = unsupported(notAdmitted & "argument type is not f64")
    return
  let (xoe, xOp) = decodeOperand(xNode, ctx.localNames, ctx.interns)
  if xoe.err != rceNone:
    err = xoe
    return
  let (xle, xExpr) = collapseOperandToExpr(ctx, xOp, env)
  if xle.err != rceNone:
    err = xle
    return
  var boundExpr: array[2, RustExpr]
  let boundNames = ["lo", "hi"]
  for k in 0 .. 1:
    let bNode = args.elems[k + 1]
    let bKey = soleKey(bNode)
    if bKey != "Const" and bKey != "Constant" and bKey != "Move" and
        bKey != "Copy":
      err = unsupported(notAdmitted & "clamp " & boundNames[k] & " kind " &
        shapeName(bNode) & " (exact f64 constant or place only)")
      return
    if bKey == "Move" or bKey == "Copy":
      let bTyRef = jField(jField(bNode, bKey), "ty")
      if bTyRef.isNil:
        err = malformed("Call argument without a type annotation")
        return
      if not decodeTypeIsF64(bTyRef, ctx.interns, ctx.typeDecls):
        err = unsupported(notAdmitted & "argument type is not f64")
        return
    let (boe, bOp) = decodeOperand(bNode, ctx.localNames, ctx.interns)
    if boe.err != rceNone:
      err = boe
      return
    if bOp.kind == ropConstant and bOp.ty.kind != rtyFloat:
      err = unsupported(notAdmitted & "clamp " & boundNames[k] &
        " constant type is not f64")
      return
    let (ble, bExpr) = collapseOperandToExpr(ctx, bOp, env)
    if ble.err != rceNone:
      err = ble
      return
    boundExpr[k] = bExpr
  let destNode = jField(callPayload, "dest")
  let (de, dest) = plainPlace(destNode, ctx.localNames)
  if de.err != rceNone:
    err = de
    return
  if dest != ctx.returnPlace:
    var found = false
    discard collapseEnvFind(env, dest, found)
    if found:
      err = malformed("re-assignment of place '" & dest & "'")
      return
  let destTyRef = jField(destNode, "ty")
  if destTyRef.isNil:
    err = malformed("Call destination without a type annotation")
    return
  let (dte, destTy) = decodeTypeRef(destTyRef, ctx.interns, ctx.typeDecls)
  if dte.err != rceNone:
    err = malformed("Call destination type: " & dte.reason)
    return
  if destTy.kind != rtyFloat:
    err = unsupported(notAdmitted & "clamp destination type is not f64")
    return
  (dest, RustExpr(kind: rexF64Clamp, clampXArg: xExpr, clampLoArg: boundExpr[0],
                  clampHiArg: boundExpr[1]))

func evalCollapseSelfCall(ctx: CollapseCtx; callPayload: JsonNode;
    env: seq[CollapseEnvEntry]; err: var Err):
    tuple[dest: string, expr: RustExpr] =
  ## v1.91 (issue #985): the measured structural self-recursive call inside the
  ## collapse expression tree. One argument per declared parameter in
  ## parameter order, each evaluated in the collapse environment; the measure
  ## parameter is the unique parameter decremented by a constant (`p - k`).
  let argSeq = jField(callPayload, "args")
  if argSeq.isNil or argSeq.kind != JArray:
    err = malformed("Call without args array")
    return
  if argSeq.elems.len != ctx.paramNames.len or argSeq.elems.len == 0:
    err = unsupported("self-recursive Call argument count " &
      $argSeq.elems.len & " != parameter count " & $ctx.paramNames.len &
      " (outside the closed structural-recursion shape)")
    return
  var recArgs: seq[RustExpr] = @[]
  for ae in argSeq.elems:
    let (oe, ao) = decodeOperand(ae, ctx.localNames, ctx.interns)
    if oe.err != rceNone:
      err = oe
      return
    let (le, ax) = collapseOperandToExpr(ctx, ao, env)
    if le.err != rceNone:
      err = le
      return
    recArgs.add(ax)
  var measureIdx = -1
  for p in 0 ..< recArgs.len:
    let a = recArgs[p]
    if a == nil or a.kind != rexBinaryOp or a.form != rboSub:
      continue
    let lhs = a.lhs
    if lhs == nil or lhs.kind != rexOperand:
      continue
    let lop = lhs.operand
    if lop.kind notin {ropCopy, ropMove} or lop.place != ctx.paramNames[p]:
      continue
    let rhs = a.rhs
    if rhs == nil or rhs.kind != rexOperand or
        rhs.operand.kind != ropConstant:
      continue
    if measureIdx >= 0:
      measureIdx = -2  # more than one structural candidate -> ambiguous
      break
    measureIdx = p
  if measureIdx < 0:
    err = unsupported("self-recursive Call outside the closed " &
      "structural-recursion shape (expected exactly one parameter " &
      "decremented by a constant: `p - k`)")
    return
  let destNode = jField(callPayload, "dest")
  let (de, dest) = plainPlace(destNode, ctx.localNames)
  if de.err != rceNone:
    err = de
    return
  if dest != ctx.returnPlace:
    var found = false
    discard collapseEnvFind(env, dest, found)
    if found:
      err = malformed("re-assignment of place '" & dest & "'")
      return
  return (dest, RustExpr(kind: rexRecCall, recArgExprs: recArgs,
                         recMeasureParam: measureIdx))

func collapseCallBindDest(ctx: CollapseCtx; callPayload: JsonNode;
    env: seq[CollapseEnvEntry]; intrinsic: string; argExpr: RustExpr;
    notAdmitted: string; err: var Err):
    tuple[dest: string, expr: RustExpr] =
  ## v1.91 (issue #985) refactor: the destination-binding half of the
  ## collapsed-tree Call adapter (kept separate so evalCollapseCall stays
  ## within the 150 effective-SLOC limit).
  let destNode = jField(callPayload, "dest")
  let (de, dest) = plainPlace(destNode, ctx.localNames)
  if de.err != rceNone:
    err = de
    return
  let returnPlaceIntrinsic = intrinsic in ["abs", "next_up", "next_down",
    "signum", "neg"]
  if dest == ctx.returnPlace and not returnPlaceIntrinsic:
    err = unsupported(notAdmitted & "destination is the return place")
    return
  if dest != ctx.returnPlace:
    var found = false
    discard collapseEnvFind(env, dest, found)
    if found:
      err = malformed("re-assignment of place '" & dest & "'")
      return
  let destTyRef = jField(destNode, "ty")
  if destTyRef.isNil:
    err = malformed("Call destination without a type annotation")
    return
  let (dte, destTy) = decodeTypeRef(destTyRef, ctx.interns, ctx.typeDecls)
  if dte.err != rceNone:
    err = malformed("Call destination type: " & dte.reason)
    return
  if returnPlaceIntrinsic:
    if destTy.kind != rtyFloat:
      err = unsupported(notAdmitted & intrinsic & " destination type is not f64")
      return
    if intrinsic == "abs":
      return (dest, RustExpr(kind: rexF64Abs, absArg: argExpr))
    if intrinsic == "next_up":
      return (dest, RustExpr(kind: rexF64NextUp, nextUpArg: argExpr))
    if intrinsic == "next_down":
      return (dest, RustExpr(kind: rexF64NextDown, nextDownArg: argExpr))
    if intrinsic == "signum":
      return (dest, RustExpr(kind: rexF64Signum, signumArg: argExpr))
    return (dest, RustExpr(kind: rexF64NegCall, negCallArg: argExpr))
  if destTy.kind != rtyBool:
    err = unsupported(notAdmitted & "destination type is not bool")
    return
  if intrinsic == "is_nan":
    return (dest, RustExpr(kind: rexIsNan, isNanArg: argExpr))
  if intrinsic == "is_infinite":
    return (dest, RustExpr(kind: rexIsInfinite, isInfiniteArg: argExpr))
  if intrinsic == "is_sign_negative":
    return (dest, RustExpr(kind: rexIsSignNegative,
                           isSignNegativeArg: argExpr))
  if intrinsic == "is_sign_positive":
    return (dest, RustExpr(kind: rexIsSignPositive,
                           isSignPositiveArg: argExpr))
  if intrinsic == "is_normal":
    return (dest, RustExpr(kind: rexIsNormal, isNormalArg: argExpr))
  if intrinsic == "is_subnormal":
    return (dest, RustExpr(kind: rexIsSubnormal, isSubnormalArg: argExpr))
  (dest, RustExpr(kind: rexIsFinite, isFiniteArg: argExpr))


func evalCollapseCall(ctx: CollapseCtx; node: JsonNode;
                      env: seq[CollapseEnvEntry]; err: var Err):
    tuple[dest: string, expr: RustExpr] =
  ## v1.49 (issue #984): the measured opaque f64::is_finite intrinsic Call
  ## inside a collapsed body (`if x.is_finite() { x } else { 0.0 }`): callee
  ## core::f64::<impl f64>::is_finite, one f64-typed Move/Copy place
  ## argument, a fresh non-return bool destination, safety Inherit and the
  ## measured UnwindResume handler. The destination local is bound to
  ## rexIsFinite(argument tree). v1.52 (issue #984) admits the measured
  ## f64::is_nan Call in the same shape (`if x.is_nan() { 0.0 } else { x }`)
  ## and binds the destination to rexIsNan(argument tree). v1.53 (issue
  ## #984) admits the measured f64::is_infinite Call in the same shape
  ## (`if x.is_infinite() { 0.0 } else { x }`) and binds the destination to
  ## rexIsInfinite(argument tree). v1.54 (issue #984) admits the measured
  ## f64::is_sign_negative Call in the same shape
  ## (`if x.is_sign_negative() { 0.0 } else { x }`) and binds the
  ## destination to rexIsSignNegative(argument tree). v1.55 (issue #984)
  ## admits the measured f64::is_sign_positive Call in the same shape
  ## (`if x.is_sign_positive() { 0.0 } else { x }`) and binds the destination
  ## to rexIsSignPositive(argument tree). v1.56 (issue #984) admits the
  ## measured f64::is_normal Call in the same shape
  ## (`if x.is_normal() { 0.0 } else { x }`) and binds the destination to
  ## rexIsNormal(argument tree). v1.57 (issue #984) admits the measured
  ## f64::is_subnormal Call in the same shape
  ## (`if x.is_subnormal() { 0.0 } else { x }`) and binds the destination to
  ## rexIsSubnormal(argument tree). v1.59 (issue #984) admits the measured
  ## f64::abs Call returning into the return place inside a collapsed branch
  ## block (`if x.is_finite() { x.abs() } else { x }`) and binds the
  ## destination to rexF64Abs(argument tree). v1.60 (issue #984) admits the
  ## measured f64::next_up Call returning into the return place in the same
  ## branch-block shape (`if x.is_finite() { x.next_up() } else { x }`) and
  ## binds the destination to rexF64NextUp(argument tree). v1.61 (issue #984)
  ## admits the measured f64::next_down Call returning into the return place in
  ## the same branch-block shape (`if x.is_finite() { x.next_down() } else
  ## { x }`) and binds the destination to rexF64NextDown(argument tree). v1.62
  ## (issue #984) admits the measured f64::signum Call returning into the
  ## return place in the same branch-block shape (`if x.is_finite() {
  ## x.signum() } else { x }`) and binds the destination to
  ## rexF64Signum(argument tree). v1.63 (issue #984) admits the measured Neg
  ## trait-method Call (`x.neg()`) returning into the return place in the same
  ## branch-block shape (`if x.is_finite() { x.neg() } else { x }`) and binds
  ## the destination to rexF64NegCall(argument tree). v1.64 (issue #984)
  ## admits the measured f64::copysign Call whose two arguments are an f64
  ## place and an exact f64 constant, returning into the return place (`if
  ## x.is_finite() { x.copysign(1.0) } else { x }`), through the dedicated
  ## `collapseCopySignCall` adapter (rexF64CopySign tree, wire tag 0x4D).
  ## v1.72 (issue #984) admits a nested collapsed-tree Call: the return-place
  ## unary intrinsics (abs / next_up / next_down / signum / neg) may also bind
  ## a FRESH non-return f64 place that a later collapsed Call consumes as an
  ## f64 place argument (`if x.is_finite() { x.abs().max(1.0) } else { x }`
  ## produces abs -> Local4, then max(Local4, 1.0) -> return place), so the
  ## destination may be the return place OR a fresh f64 place. v1.73 (issue
  ## #984) admits the nesting the other way round as well: the copysign / max
  ## / min / clamp adapters' destination may also be the return place OR a
  ## fresh non-return f64 place, so an outer unary f64 intrinsic consumes the
  ## inner result (`if x.is_finite() { x.max(x).abs() } else { x }` binds max
  ## -> Local4, then abs(Local4) -> return place). v1.75 (issue #984) admits
  ## an EXACT f64 constant lhs of the measured collapsed `max` / `min` Call
  ## (`if x.is_finite() { 1.0_f64.max(x) } else { x }`). Every other Call
  ## shape stays fail-closed.
  let notAdmitted = "Call inside the boolean Switch collapse outside the " &
    "closed v1 grammar (core::f64::<impl f64>::is_finite, is_nan, " &
    "is_infinite, is_sign_negative, is_sign_positive, is_normal or " &
    "is_subnormal on one f64-typed place argument with a fresh bool " &
    "destination only, or abs / next_up / next_down / signum / neg returning " &
    "into the return place or binding a fresh non-return f64 place, or " &
    "copysign with an f64 place and an exact f64 constant, max / min with " &
    "an exact f64 constant or f64 place lhs and an exact f64 constant or f64 " &
    "place rhs, clamp with an f64 place and two exact f64 constants, or " &
    "copysign / max / min with two f64 places, or clamp with three f64 " &
    "places, returning into the return place or binding a fresh " &
    "non-return f64 place): "
  if node.isNil or node.kind != JObject:
    err = malformed("malformed Call payload")
    return
  let onUnwind = jField(node, "on_unwind")
  if not onUnwind.isNil:
    let unwindSts = jField(onUnwind, "statements")
    if onUnwind.kind != JObject or unwindSts.isNil or unwindSts.kind != JArray:
      err = malformed("malformed on_unwind block")
      return
    for i in 0 ..< unwindSts.elems.len:
      let stKindNode = jField(unwindSts.elems[i], "kind")
      if stKindNode.isNil or stKindNode.kind != JString or
          stKindNode.str != "UnwindResume":
        err = unsupported(notAdmitted & "unwind handler statement " &
          shapeName(stKindNode))
        return
  let callPayload = jField(node, "call")
  if callPayload.isNil or callPayload.kind != JObject:
    err = malformed("Call without call payload")
    return
  let funcNode = jField(callPayload, "func")
  let regular = jField(funcNode, "Regular")
  if funcNode.isNil or funcNode.kind != JObject or regular.isNil or
      regular.kind != JObject:
    err = unsupported(notAdmitted & "target form " & shapeName(funcNode))
    return
  let gen = jField(regular, "generics")
  if gen.isNil or gen.kind != JObject:
    err = malformed("Call target without generics object")
    return
  for k in ["regions", "types", "const_generics", "trait_refs"]:
    let arr = jField(gen, k)
    if arr.isNil or arr.kind != JArray:
      err = malformed("Call target generics '" & k & "' is not an array")
      return
    if arr.elems.len > 0:
      err = unsupported(notAdmitted & "non-empty generic argument '" & k & "'")
      return
  let calleeKind = jField(regular, "kind")
  if soleKey(calleeKind) != "Fun":
    err = unsupported(notAdmitted & "callee " & shapeName(calleeKind))
    return
  let idx = jIdx(jField(calleeKind, "Fun"))
  if idx < 0 or ctx.funDecls.isNil or ctx.funDecls.kind != JArray or
      idx >= ctx.funDecls.elems.len:
    err = malformed("Call callee Fun index " & $idx & " outside fun_decls")
    return
  if ctx.selfFunIdx >= 0 and idx == ctx.selfFunIdx:
    return evalCollapseSelfCall(ctx, callPayload, env, err)
  let w = StmtWalker(localNames: ctx.localNames, interns: ctx.interns,
                      funDecls: ctx.funDecls, typeDecls: ctx.typeDecls,
                      traitDecls: ctx.traitDecls, traitImpls: ctx.traitImpls)
  let intrinsic = f64CallIntrinsic(w, ctx.funDecls.elems[idx])
  if intrinsic.len == 0:
    err = unsupported("statement kind 'Call' outside the closed v1 grammar " &
      "(never silently dropped)")
    return
  if intrinsic == "copysign":
    let cs = collapseCopySignCall(ctx, callPayload, env, notAdmitted, err)
    if err.err != rceNone: return
    return (cs.dest, cs.expr)
  if intrinsic == "max" or intrinsic == "min" or intrinsic == "clamp":
    var r: tuple[dest: string, expr: RustExpr]
    if intrinsic == "clamp":
      r = collapseClampCall(ctx, callPayload, env, notAdmitted, err)
    elif intrinsic == "max":
      r = collapseMaxCall(ctx, callPayload, env, notAdmitted, err)
    else:
      r = collapseMinCall(ctx, callPayload, env, notAdmitted, err)
    if err.err != rceNone: return
    return (r.dest, r.expr)
  if intrinsic notin ["is_finite", "is_nan", "is_infinite", "is_sign_negative",
      "is_sign_positive", "is_normal", "is_subnormal", "abs", "next_up",
      "next_down", "signum", "neg"]:
    err = unsupported(notAdmitted & "callee intrinsic '" & intrinsic & "'")
    return
  let (le, argExpr) = collapseCallOneF64Arg(ctx, callPayload, env, notAdmitted,
    err)
  if le.err != rceNone:
    err = le
    return
  collapseCallBindDest(ctx, callPayload, env, intrinsic, argExpr, notAdmitted,
                       err)

# ---------------------------------------------------------------------------
# declaration-level entry points
# ---------------------------------------------------------------------------

func decodeSignatureTypes(sig: JsonNode; paramNames: seq[string];
                          ctx: LlbcDeclCtx):
    tuple[e: Err, params: seq[RustParam], retTy: RustType] =
  ## Signature inputs/output -> closed-set param types + return type
  ## (scalars, the legacy shared-reference tag erasure, and the v1.7 opaque
  ## ref/adt handles). v2.24 additionally admits a fixed-array type only on
  ## an input parameter; array return types remain fail-closed. The caller
  ## has already matched input arity to locals.arg_count.
  let inputs = jField(sig, "inputs")
  for i in 0 ..< paramNames.len:
    let (te, ty) = decodeTypeRef(inputs.elems[i], ctx.interns, ctx.typeDecls,
                                 allowArray = true)
    if te.err != rceNone:
      return ((err: te.err, reason: "parameter " & paramNames[i] & ": " &
               te.reason), @[], rustU8Type())
    result.params.add(RustParam(name: paramNames[i], ty: ty))
  let (rte, retTy) = decodeTypeRef(jField(sig, "output"), ctx.interns,
                                   ctx.typeDecls)
  if rte.err != rceNone:
    return ((err: rte.err, reason: "return type: " & rte.reason), @[],
            rustU8Type())
  (okErr(), result.params, retTy)

func decodeDeclIdentity(ctx: LlbcDeclCtx; fd: JsonNode):
    tuple[e: Err, modulePath: string, funcName: string,
          sourceIdentity: string] =
  ## item_meta validation + name path + source identity for one fun_decl.
  if fd.isNil or fd.kind != JObject:
    return (malformed("fun_decl is not an object"), "", "", "")
  let meta = jField(fd, "item_meta")
  if meta.isNil or meta.kind != JObject:
    return (malformed("fun_decl without item_meta"), "", "", "")
  if isBool(jField(meta, "has_errors"), true):
    return (malformed("item_meta.has_errors is set - extraction is not " &
      "trustworthy (fail-closed)"), "", "", "")
  let (ne, modulePath, funcName) = decodeNamePath(jField(meta, "name"), ctx)
  if ne.err != rceNone:
    return (ne, "", "", "")
  let (se, sourceIdentity) = decodeSourceIdentity(jField(meta, "span"), ctx)
  if se.err != rceNone:
    return (se, "", "", "")
  (okErr(), modulePath, funcName, sourceIdentity)

func decodeStructuredBody(fd: JsonNode):
    tuple[e: Err, structured: JsonNode] =
  ## Body wrapper must be the closed Structured form.
  let bodyWrapper = jField(fd, "body")
  if bodyWrapper.isNil or bodyWrapper.kind != JObject or
      bodyWrapper.fields.len != 1 or
      not bodyWrapper.fields.hasKey("Structured"):
    return (unsupported("body form " & shapeName(bodyWrapper) &
      " outside the closed v1 grammar (Structured bodies only)"), nil)
  (okErr(), jField(bodyWrapper, "Structured"))

func decodeDeclPreamble(ctx: LlbcDeclCtx; fd: JsonNode):
    tuple[e: Err, params: seq[RustParam], retTy: RustType,
          returnPlaceName: string, localNames: Table[int, string],
          bodyStmts: JsonNode] =
  ## Signature shape, monomorphic generics, local names, signature types and
  ## the body statement list for one fun_decl.
  let sig = jField(fd, "signature")
  let sigShape = requireSignatureShape(sig)
  if sigShape.err != rceNone:
    return (sigShape, @[], rustU8Type(), "", initTable[int, string](), nil)
  let mono = requireMonomorphic(fd)
  if mono.err != rceNone:
    return (mono, @[], rustU8Type(), "", initTable[int, string](), nil)
  let (be, structured) = decodeStructuredBody(fd)
  if be.err != rceNone:
    return (be, @[], rustU8Type(), "", initTable[int, string](), nil)
  let localsNode = jField(structured, "locals")
  let argCount = jIdx(jField(localsNode, "arg_count"))
  if argCount < 0:
    return (malformed("locals without integer arg_count"), @[], rustU8Type(),
            "", initTable[int, string](), nil)
  let (le, localNames, paramNames) = buildLocalNames(localsNode, argCount)
  if le.err != rceNone:
    return (le, @[], rustU8Type(), "", initTable[int, string](), nil)
  let inputs = jField(sig, "inputs")
  var inputCount = -1
  if not inputs.isNil and inputs.kind == JArray:
    inputCount = inputs.elems.len
  if inputCount != argCount:
    return (malformed("signature.inputs arity " & $inputCount &
      " != locals.arg_count " & $argCount), @[], rustU8Type(), "",
      initTable[int, string](), nil)
  let (te, params, retTy) = decodeSignatureTypes(sig, paramNames, ctx)
  if te.err != rceNone:
    return (te, @[], rustU8Type(), "", initTable[int, string](), nil)
  let returnPlaceName = localNames.getOrDefault(0, "")
  if returnPlaceName.len == 0:
    return (malformed("missing return-place local index 0"), @[],
            rustU8Type(), "", initTable[int, string](), nil)
  let bodyStmts = jField(jField(structured, "body"), "statements")
  (okErr(), params, retTy, returnPlaceName, localNames, bodyStmts)

func containsArrayTypePayload(n: JsonNode): bool =
  if n.isNil: return false
  case n.kind
  of JObject:
    if n.fields.hasKey("Array"): return true
    for k, v in n.fields:
      if containsArrayTypePayload(v): return true
  of JArray:
    for i in 0 ..< n.elems.len:
      if containsArrayTypePayload(n.elems[i]): return true
  else:
    discard
  false

func validateClosedBodyShapes(n: JsonNode; statementList: bool): Err =
  ## Closed LLBC wrapper shapes shared by straight-line and collapse paths.
  ## statementList is true only for arrays of statements; nested statement
  ## lists are recognized by their `statements` field. Unknown sibling keys
  ## are malformed rather than being ignored by a tag handler.
  if n.isNil: return okErr()
  case n.kind
  of JObject:
    if statementList:
      if not n.fields.hasKey("kind"):
        return malformed("statement wrapper without kind")
      for key in n.fields.keys:
        if key notin ["span", "id", "kind", "comments_before"]:
          return malformed("statement wrapper with unknown key '" & key & "'")
    if n.fields.hasKey("statements"):
      for key in n.fields.keys:
        if key notin ["statements", "span", "id", "comments_before"]:
          return malformed("statement block with unknown key '" & key & "'")
    if n.fields.hasKey("kind") and n.fields.hasKey("ty"):
      for key in n.fields.keys:
        if key notin ["kind", "ty"]:
          return malformed("place payload with unknown key '" & key & "'")
    for key in ["StorageLive", "StorageDead", "Local"]:
      if n.fields.hasKey(key) and n.fields.len != 1:
        return malformed("tagged place/statement '" & key &
          "' with multiple keys")
    for k, v in n.fields:
      let nestedStatements = k == "statements" and v.kind == JArray
      let e = validateClosedBodyShapes(v, nestedStatements)
      if e.err != rceNone: return e
  of JArray:
    for i in 0 ..< n.elems.len:
      let e = validateClosedBodyShapes(n.elems[i], statementList)
      if e.err != rceNone: return e
  else:
    discard
  okErr()

func bodyUsesArrayParameter(n: JsonNode; params: seq[RustParam]): bool =
  ## Conservative signature-only guard: no body statement may mention an
  ## array parameter local. Local index 0 is the return place; parameter
  ## locals are indices 1..params.len in buildLocalNames order. Storage
  ## markers carry a direct local index rather than a Local place object.
  if n.isNil: return false
  case n.kind
  of JObject:
    for key in ["Local", "StorageLive", "StorageDead"]:
      if n.fields.hasKey(key):
        let idx = jIdx(jField(n, key))
        if idx >= 1 and idx <= params.len and
            params[idx - 1].ty.kind == rtyArray:
          return true
    for k, v in n.fields:
      if bodyUsesArrayParameter(v, params): return true
  of JArray:
    for i in 0 ..< n.elems.len:
      if bodyUsesArrayParameter(n.elems[i], params): return true
  else:
    discard
  false

func arrayStorageUseReason(n: JsonNode; params: seq[RustParam]): string =
  if n.isNil: return ""
  case n.kind
  of JObject:
    for key in ["StorageLive", "StorageDead"]:
      if n.fields.hasKey(key):
        let idx = jIdx(jField(n, key))
        if idx >= 1 and idx <= params.len and
            params[idx - 1].ty.kind == rtyArray:
          return key & " on array local index " & $idx
    for k, v in n.fields:
      let reason = arrayStorageUseReason(v, params)
      if reason.len > 0: return reason
  of JArray:
    for i in 0 ..< n.elems.len:
      let reason = arrayStorageUseReason(n.elems[i], params)
      if reason.len > 0: return reason
  else:
    discard
  ""

func validateArrayBodyTypes(n: JsonNode; ctx: LlbcDeclCtx;
                            localTys: Table[int, RustType]): Err =
  ## In an array-parameter context, every storage index and every typed Local
  ## place must agree with the validated local declaration. This pre-pass
  ## covers direct StorageLive/StorageDead indices as well as ordinary Local
  ## objects before either body pipeline starts.
  if n.isNil: return okErr()
  case n.kind
  of JObject:
    if n.fields.hasKey("StorageLive") or n.fields.hasKey("StorageDead"):
      if n.fields.len != 1:
        return malformed("storage statement with multiple keys")
      let key = soleKey(n)
      let idx = jIdx(jField(n, key))
      if idx < 0 or not localTys.hasKey(idx):
        return malformed(key & " on unknown local index " & $idx)
      if localTys.getOrDefault(idx).kind == rtyArray:
        return unsupported(key & " on array local index " & $idx &
          " outside the closed v2.24 signature-only slice")
    if n.fields.hasKey("kind") and n.fields.hasKey("ty"):
      let kindNode = jField(n, "kind")
      if kindNode.kind == JObject and kindNode.fields.hasKey("Local"):
        if kindNode.fields.len != 1:
          return malformed("typed Local place kind with multiple keys")
        let idx = jIdx(jField(kindNode, "Local"))
        if idx < 0 or not localTys.hasKey(idx):
          return malformed("typed Local on unknown local index " & $idx)
        let (ae, annotationTy) = decodeTypeRef(jField(n, "ty"), ctx.interns,
          ctx.typeDecls, allowArray = true)
        if ae.err != rceNone: return ae
        if not sameRustTypeIdentity(annotationTy, localTys.getOrDefault(idx)):
          return malformed("place type annotation does not match local " &
            "declaration at index " & $idx)
    for k, v in n.fields:
      let e = validateArrayBodyTypes(v, ctx, localTys)
      if e.err != rceNone: return e
  of JArray:
    for i in 0 ..< n.elems.len:
      let e = validateArrayBodyTypes(n.elems[i], ctx, localTys)
      if e.err != rceNone: return e
  else:
    discard
  okErr()

func validateArrayLocalContext(ctx: LlbcDeclCtx; fd: JsonNode;
                               params: seq[RustParam]; retTy: RustType;
                               bodyStmts: JsonNode): Err =
  ## Reject array values in bodies and non-parameter array locals. Full local
  ## declaration/place validation is needed only for an admitted array
  ## parameter; scalar-only functions retain their existing lazy behavior.
  var hasArrayParam = false
  for p in params:
    if p.ty.kind == rtyArray: hasArrayParam = true
  let structured = jField(jField(fd, "body"), "Structured")
  let localsNode = jField(structured, "locals")
  let locals = jField(localsNode, "locals")
  if locals.isNil or locals.kind != JArray:
    return malformed("array context without a locals array")
  let closedTagsErr = validateClosedBodyShapes(bodyStmts, true)
  if closedTagsErr.err != rceNone: return closedTagsErr
  if containsArrayTypePayload(bodyStmts):
    if hasArrayParam:
      return unsupported("array parameter body use outside the closed v2.24 " &
        "signature-only slice")
    return unsupported("array body use outside the closed v2.24 " &
      "signature-only slice")
  let storageReason = arrayStorageUseReason(bodyStmts, params)
  if storageReason.len > 0:
    return unsupported(storageReason & " outside the closed v2.24 " &
      "signature-only slice")
  if bodyUsesArrayParameter(bodyStmts, params):
    return unsupported("array parameter body use outside the closed v2.24 " &
      "signature-only slice")
  if not hasArrayParam:
    # An array local is never admitted in this slice, even when the function
    # signature itself is scalar. Resolve deduplicated declarations before
    # deciding that an unused local is irrelevant.
    for local in locals.elems:
      let tyRef = jField(local, "ty")
      let (re, payload) = resolveTypePayload(tyRef, ctx.interns)
      if re.err != rceNone:
        return (re.err, "local " & $jIdx(jField(local, "index")) &
          " type: " & re.reason)
      if containsArrayTypePayload(tyRef) or containsArrayTypePayload(payload):
        return unsupported("array local " & $jIdx(jField(local, "index")) &
          " outside the closed signature-parameter set")
      let (de, _) = decodeTypeRef(tyRef, ctx.interns, ctx.typeDecls,
        allowArray = true)
      if de.err != rceNone:
        return (de.err, "local " & $jIdx(jField(local, "index")) &
          " type: " & de.reason)
    return okErr()
  var localTys = initTable[int, RustType]()
  for local in locals.elems:
    let idx = jIdx(jField(local, "index"))
    if idx < 0 or localTys.hasKey(idx):
      return malformed("invalid or duplicate local index " & $idx)
    let (de, localTy) = decodeTypeRef(jField(local, "ty"), ctx.interns,
      ctx.typeDecls, allowArray = true)
    if de.err != rceNone:
      return (de.err, "local " & $idx & " type: " & de.reason)
    localTys[idx] = localTy
    if localTy.kind == rtyArray and (idx == 0 or idx > params.len):
      return unsupported("array local " & $idx &
        " outside the closed signature-parameter set")
    if idx >= 1 and idx <= params.len and
        not sameRustTypeIdentity(localTy, params[idx - 1].ty):
      return malformed("parameter local type mismatch at index " & $idx)
    if idx == 0 and not sameRustTypeIdentity(localTy, retTy):
      return malformed("return-place local type mismatch")
  for idx in 0 .. params.len:
    if not localTys.hasKey(idx):
      return malformed("missing local declaration at index " & $idx)
  validateArrayBodyTypes(bodyStmts, ctx, localTys)

func extractFunDecl(ctx: LlbcDeclCtx; fd: JsonNode;
                    selfFunIdx: int = -1): LlbcToCanonicalResult =
  ## ONE fun_decl -> RustCanonical (or an explicit fail-closed rejection).
  ## The five preserved properties are constructed explicitly:
  ##   1. funcName + params(ident, ty) + retType - item_meta.name +
  ##      signature.inputs/output (interning resolved)
  ##   2. widthBits + signedness                 - decodeTypeRef (closed set)
  ##   3. AddChecked form tag                    - rrvAddChecked (collapse)
  ##   4. failureMode (tool-layer)               - Assert on_failure Panic
  ##   5. modulePath / sourceIdentity            - item_meta.name / span
  result = LlbcToCanonicalResult(ok: false, error: rceMalformed, reason: "")
  let (ie, modulePath, funcName, sourceIdentity) =
    decodeDeclIdentity(ctx, fd)
  if ie.err != rceNone:
    result.error = ie.err
    result.reason = ie.reason
    return
  let (pe, params, retTy, returnPlaceName, localNames, bodyStmts) =
    decodeDeclPreamble(ctx, fd)
  if pe.err != rceNone:
    result.error = pe.err
    result.reason = pe.reason
    return
  ## v1.93 (issue #977): the declaration preamble is admitted; keep the
  ## admitted signature on the result so a body rejection still names it.
  result.sigAdmitted = true
  result.sigParams = params
  result.sigRetType = retTy
  let arrayContextErr = validateArrayLocalContext(ctx, fd, params, retTy,
    bodyStmts)
  if arrayContextErr.err != rceNone:
    result.error = arrayContextErr.err
    result.reason = arrayContextErr.reason
    return
  if bodyUsesArrayParameter(bodyStmts, params):
    result.error = rceUnsupportedGrammar
    result.reason = "array parameter body use outside the closed v2.24 " &
      "signature-only slice"
    return
  var c = RustCanonical(
    modulePath: modulePath,
    sourceIdentity: sourceIdentity,
    funcName: funcName,
    returnPlace: returnPlaceName,
    failureMode: rfmNoneObserved,
    params: params,
    retType: retTy,
    body: @[])
  if bodyNeedsCollapse(bodyStmts, selfFunIdx):
    var pnames: seq[string] = @[]
    var ptys: seq[RustType] = @[]
    for p in params:
      pnames.add(p.name)
      ptys.add(p.ty)
    let cctx = CollapseCtx(localNames: localNames, interns: ctx.interns,
                           typeDecls: ctx.typeDecls, funDecls: ctx.funDecls,
                           traitDecls: ctx.traitDecls,
                           traitImpls: ctx.traitImpls,
                           returnPlace: returnPlaceName,
                           selfFunIdx: selfFunIdx, paramNames: pnames,
                           paramTys: ptys, state: CollapseState())
    let collapseErr = collapseBody(cctx, bodyStmts, params, c)
    if collapseErr.err != rceNone:
      result.error = collapseErr.err
      result.reason = collapseErr.reason
      return
  else:
    let walkErr = walkStatements(bodyStmts, localNames, ctx, c, selfFunIdx)
    if walkErr.err != rceNone:
      result.error = walkErr.err
      result.reason = walkErr.reason
      return
  let v = validateRustCanonical(c)
  if v != rceNone:
    result.error = v
    result.reason = "produced canonical failed validation: " &
      rustCanonicalErrorReason(v)
    return
  # The width-64 '+' wall (v1.1 boundary-type admission) is RETIRED in v1.2
  # (`work/u64-add-2026-11-02`): the IR literal two-part form carries values
  # >= 2^63 in the u64-domain representation and the no-overflow obligation
  # discharges in the equivalent form `lhs + rhs <= 18446744073709551615` -
  # the AddChecked collapse proceeds for width 64 exactly like u8/u32. The
  # exact refusal reason is preserved verbatim in `retiredWidth64WallReason`
  # (above) for regression tracking; the width-64 path no longer emits it.
  result.ok = true
  result.error = rceNone
  result.canonical = c

## The pre-v1.2 width-64 '+' refusal reason, preserved VERBATIM for
## regression tracking (docs/spec/rust_certified_subset.md §1): the width-64
## path no longer emits it, but the string must stay greppable so a
## regression back to the wall is machine-detectable.
const retiredWidth64WallReason* =
  "full-width '+' outside the closed v1 set: the no-overflow obligation " &
  "'lhs + rhs < 2^64' is unrepresentable in the IR literal domain (int64) — " &
  "u64 is boundary-type-only (fail-closed; wraparound/checked semantics are " &
  "the declared follow-up per docs/spec/rust_certified_subset.md §1)"

func validateLlbcFileTable*(root: JsonNode): LlbcFileTableResult =
  ## LLBC file-table PRE-VALIDATION (feat/rust-subject-v1 Phase 1-A) —
  ## reject-not-skip, run BEFORE anything consumes the LLBC. Enforces exactly
  ## these rules over `translated.files[]`; the FIRST violation fails the
  ## whole document with a reason naming the rule and the offending entry:
  ##   (1) `id` present, non-negative integer — every entry;
  ##   (2) subject-crate entries: `name` sole-key `Local` with a non-empty
  ##       string; (3) `id` unique across the whole table;
  ##   (4) `name.Local` values unique (literal equality — rule (5) already
  ##       pins the canonical POSIX form and D1 mandates no Unicode
  ##       normalization); (5) path grammar: `..` / `.` segments, empty
  ##       segments and non-POSIX separators are rejected — absolute paths
  ##       are NOT summarily rejected, they are the rule (7) classification
  ##       input; (6) subject-crate entries with null/missing `contents` →
  ##       reject; NON-subject-crate entries: `contents` is NEVER read
  ##       (documented policy — external crates contribute ids for span
  ##       resolution only); (7) §6d `embeddedContentAttested` — a
  ##       subject-crate entry whose `name.Local` is an ABSOLUTE path is
  ##       accepted, CONTENT-ATTESTED ONLY, when `contents` is a string:
  ##       recorded in `embedded` (index == FileId, verbatim path —
  ##       in-memory only, crate name, sha256 of contents) and EXCLUDED
  ##       from the returned entry list (not a subject source — outside the
  ##       disk-set equivalence, never in buildDeclCtx; span resolution for
  ##       its id stays fail-closed). Absolute + null/missing `contents`
  ##       keeps the pre-§6d rejection byte-identical (tag
  ##       `path_absolute`); a DUPLICATE absolute path among embedded
  ##       entries is a NEW rejection (`embedded_path_duplicate` — charon's
  ##       stable_id dedup makes it impossible in sound output, malformed
  ##       defense). NO generation-provenance claim: charon's FileName has
  ##       no "generated" variant (Virtual/Local/NotReal, pin 79801650) —
  ##       the absolute path evidences only "outside the extraction cwd".
  ## The subject crate is discriminated by `crate_name ==`
  ## `translated.crate_name` (MEASURED: foreign-crate files also serialize
  ## under the `Local` tag with absolute /rustc/... paths and null contents,
  ## so the tag alone cannot separate them).
  ## The returned entry list is the validated local file table reused by the
  ## rust subject input contract (verification/rust_input_contract.nim) and
  ## by buildDeclCtx — duplicate ids can no longer silently last-win at the
  ## span consumer, malformed entries can no longer be silently skipped.
  ## Entry-level violations additionally populate `rejection` — the
  ## structured producer facts of the FIRST violation (§6c v2 rejection
  ## binding); the reason string and the ok verdict are byte-identical to
  ## the pre-binding behavior.
  result.ok = false
  if root.isNil or root.kind != JObject:
    result.reason = "LLBC document is not a JSON object"
    return
  let translated = jField(root, "translated")
  if translated.isNil or translated.kind != JObject:
    result.reason = "LLBC document without 'translated'"
    return
  let crateName = jStr(jField(translated, "crate_name"))
  if crateName.len == 0:
    result.reason =
      "translated.crate_name missing or not a non-empty string — " &
      "the subject crate cannot be discriminated in the files table"
    return
  let files = jField(translated, "files")
  if files.isNil or files.kind != JArray:
    result.reason = "translated.files missing or not an array"
    return
  var seenIds: seq[int] = @[]
  template rejectEntry(ruleTag: string; idx: int; crate: string;
                       rawPathArg: string; contentsArg: JsonNode) =
    ## Record the structured producer facts of THIS violation, then fail the
    ## document exactly as before — the reason string and verdict are
    ## untouched (§6c v2: production-time rejection binding, judgment-invariant).
    block:
      let node: JsonNode = contentsArg
      result.rejection = RustFileTableRejection(
        rule: ruleTag, index: idx, crateName: crate, rawPath: rawPathArg,
        contentSha256: (if not node.isNil and node.kind == JString:
                          sha256Hex(node.str)
                        else: ""))
    return
  for i in 0 ..< files.elems.len:
    let f = files.elems[i]
    if f.isNil or f.kind != JObject:
      result.reason = "files[" & $i & "] is not a JSON object"
      rejectEntry("entry_not_object", i, "", "", nil)
    # Rule 1 — id present, non-negative integer.
    let idNode = jField(f, "id")
    if idNode.isNil or idNode.kind != JInt or idNode.num < 0:
      result.reason = "files[" & $i & "]: 'id' must be a present " &
        "non-negative integer (got " & shapeName(idNode) & ")"
      rejectEntry("id_invalid", i, "", "", nil)
    let id = idNode.num.int
    # Rule 3 — ids unique across the whole table.
    for prev in seenIds:
      if prev == id:
        result.reason = "files[" & $i & "]: duplicate file id " & $id &
          " (ids must be unique across the table)"
        rejectEntry("id_duplicate", i, "", "", nil)
    seenIds.add(id)
    let entryCrate = jStr(jField(f, "crate_name"))
    if entryCrate.len == 0:
      result.reason = "files[" & $i & "]: 'crate_name' missing or not a " &
        "non-empty string"
      rejectEntry("entry_crate_missing", i, "", "", nil)
    if entryCrate != crateName:
      # Foreign-crate entry — rule 6 policy: contents never read; only the
      # id rules above apply. It contributes nothing to the local table.
      continue
    # Subject-crate (local) entry — rules 2, 5, 4, 6 in grammar order.
    let nameNode = jField(f, "name")
    if soleKey(nameNode) != "Local":
      result.reason = "files[" & $i & "]: subject-crate entry name must be " &
        "sole-key 'Local' (got " & shapeName(nameNode) & ")"
      rejectEntry("name_not_local", i, entryCrate, "",
                  jField(f, "contents"))
    let relPath = jStr(jField(nameNode, "Local"))
    if relPath.len == 0:
      result.reason = "files[" & $i & "]: name.Local must be a non-empty string"
      rejectEntry("path_empty", i, entryCrate, "", jField(f, "contents"))
    # Rule 5 — subject-relative POSIX path grammar.
    if relPath.contains('\\'):
      result.reason = "files[" & $i & "]: non-POSIX separator in path '" &
        relPath & "'"
      rejectEntry("non_posix_separator", i, entryCrate, relPath,
                  jField(f, "contents"))
    if relPath.startsWith("/"):
      # §6d — subject-crate absolute-path entry: content-attested acceptance
      # (string contents) or the byte-identical §6c v2 rejection (otherwise).
      let absContents = jField(f, "contents")
      if not absContents.isNil and absContents.kind == JString:
        for prev in result.embedded:
          if prev.rawPath == relPath:
            result.reason = "files[" & $i & "]: duplicate absolute path '" &
              relPath & "' (embedded entries must be unique)"
            rejectEntry("embedded_path_duplicate", i, entryCrate, relPath,
                        absContents)
        result.embedded.add(LlbcEmbeddedEntry(
          index: i, rawPath: relPath, crateName: entryCrate,
          contentSha256: sha256Hex(absContents.str)))
        continue
      result.reason = "files[" & $i & "]: absolute path '" & relPath &
        "' (subject-relative POSIX path required)"
      rejectEntry("path_absolute", i, entryCrate, relPath,
                  jField(f, "contents"))
    for seg in relPath.split('/'):
      if seg.len == 0:
        result.reason = "files[" & $i & "]: empty path segment in '" &
          relPath & "'"
        rejectEntry("path_empty_segment", i, entryCrate, relPath,
                    jField(f, "contents"))
      if seg == "..":
        result.reason = "files[" & $i & "]: '..' segment in path '" &
          relPath & "'"
        rejectEntry("path_dotdot_segment", i, entryCrate, relPath,
                    jField(f, "contents"))
      if seg == ".":
        result.reason = "files[" & $i & "]: '.' segment in path '" &
          relPath & "'"
        rejectEntry("path_dot_segment", i, entryCrate, relPath,
                    jField(f, "contents"))
    # Rule 4 — Local paths unique (canonical form pinned by rule 5; D1
    # mandates no Unicode normalization, so literal equality is the rule).
    for prev in result.entries:
      if prev.relPath == relPath:
        result.reason = "files[" & $i & "]: duplicate Local path '" &
          relPath & "'"
        rejectEntry("path_duplicate", i, entryCrate, relPath,
                    jField(f, "contents"))
    # Rule 6 — a local entry must embed its source text (the empty string is
    # a present string: an empty .rs file hashes like any other).
    let contentsNode = jField(f, "contents")
    if contentsNode.isNil or contentsNode.kind != JString:
      result.reason = "files[" & $i & "]: subject-crate entry '" & relPath &
        "' must embed 'contents' as a string (got " &
        shapeName(contentsNode) & ")"
      rejectEntry("contents_missing", i, entryCrate, relPath, contentsNode)
    result.entries.add(LlbcFileTableEntry(
      id: id, relPath: relPath, contents: contentsNode.str))
  result.ok = true
  result.reason = ""

func buildDeclCtx(translated: JsonNode;
    localFiles: seq[LlbcFileTableEntry]): LlbcDeclCtx =
  ## Document-order intern collection over the whole translated subtree +
  ## the PRE-VALIDATED crate files table for span resolution (validate
  ## first — the consumer below never sees an unvalidated id/path) + the
  ## type_decls registry and the item_names-derived owner map for the
  ## structured-name owner resolution (Q11).
  var ctx: LlbcDeclCtx
  collectInterns(translated, ctx.interns)
  collectLayoutScalars(translated, ctx.interns)
  collectGlobalDecls(translated, ctx.interns)
  var ownerInterns: LlbcInternTables
  collectInterns(jField(translated, "item_names"), ownerInterns)
  ctx.ownerTypes = ownerInterns.types
  for e in localFiles:
    ctx.files.add((e.id, e.relPath))
  ctx.typeDecls = jField(translated, "type_decls")
  ctx.traitDecls = jField(translated, "trait_decls")
  ctx.traitImpls = jField(translated, "trait_impls")
  ctx.funDecls = jField(translated, "fun_decls")
  ctx

func funDecls(translated: JsonNode): JsonNode =
  jField(translated, "fun_decls")

func lastNameSegment(fd: JsonNode): string =
  ## The function's last Ident path segment, or "" when the path is absent
  ## or not all-Ident (Builtin etc.) — callers treat "" as unnameable.
  ## v1.95 (issue #983): the last Ident segment is returned even when a
  ## trailing `Instantiated` element follows it (the monomorphized
  ## `<module>::<fn>::<Instantiated>` shape: the bare word stays `<fn>`).
  let name = jField(jField(fd, "item_meta"), "name")
  if name.isNil or name.kind != JArray or name.elems.len == 0:
    return ""
  for i in countdown(name.elems.len - 1, 0):
    let e = name.elems[i]
    if not e.isNil and soleKey(e) == "Instantiated":
      continue
    if not e.isNil and soleKey(e) == "Ident":
      return jStr(jAt(jField(e, "Ident"), 0))
    return ""

func docHasErrors*(root: JsonNode): bool =
  ## Top-level `has_errors` — a failing extraction is never a candidate.
  isBool(jField(root, "has_errors"), true)

func hasStructuredBody(fd: JsonNode): bool =
  let bodyWrapper = jField(fd, "body")
  not bodyWrapper.isNil and bodyWrapper.kind == JObject and
    bodyWrapper.fields.hasKey("Structured")

type
  LlbcFunDeclNamePath* = object
    ## (Q11/DEBT#510) A fun_decl's ADDRESSABLE name: `fullName` — the
    ## structured match key the producer binds EXACTLY (free functions: the
    ## Ident-path join; inherent-impl methods: the owner's nominal Adt path
    ## + method) — and `lastSegment`, the bare word the ambiguity
    ## discipline refuses to resolve when more than one decl shares it.
    fullName*: string
    lastSegment*: string
    implSpelling*: string
      ## The documented `<impl>` alias spelling for inherent-impl methods
      ## (e.g. `mod::<impl>::method`), "" for non-inherent-impl declarations
    ## (free functions and trait impl methods; issue #983).

  LlbcFunDeclSkip* = object
    ## (issue #219) One skip-reason bucket of the structured-name filter: the
    ## CLOSED label (LlbcSkipReasons) and how many decls it dropped.
    reason*: string
    count*: int

  LlbcFunDeclCoverage* = object
    ## (issue #219) The enumeration's OWN addressability accounting, read
    ## only: `funDecls` = every fun_decl the translated document carries,
    ## `names` = the addressable subset in document order (the SAME walk that
    ## produces llbcFunDeclNamePaths — one source of truth) and
    ## `skippedByReason` = the closed-label tally of the rest, so
    ## `funDecls - names.len == sum(skippedByReason.count)` holds by
    ## construction (pinned by tests/unit/test_llbc_to_canonical.nim).
    ## Nothing here widens addressability: the filters, the addressable set
    ## and the report schema are unchanged — the documented intentional scope
    ## (docs/spec/rust_certified_subset.md §1 "honest limits") stands; this
    ## type only makes the limit COUNTABLE.
    ##
    ## `measured` = the document actually carried a `fun_decls` array, so the
    ## zero ledger of a document that was never enumerated is distinguishable
    ## from a measured "0 decls" (the `enumerated: false` discipline).
    measured*: bool
    funDecls*: int
    names*: seq[LlbcFunDeclNamePath]
    skippedByReason*: seq[LlbcFunDeclSkip]

func skipReasonIndex(reason: string): int =
  ## Position of `reason` in the CLOSED vocabulary (-1 when outside it — the
  ## invariant-breaking case the coverage test fails on, never silently
  ## absorbed: an unledgered skip breaks sum(count) == funDecls - names.len).
  result = -1
  for k in 0 ..< LlbcSkipReasons.len:
    if LlbcSkipReasons[k] == reason: return k

proc llbcFunDeclCoverage*(root: JsonNode): LlbcFunDeclCoverage {.
    raises: [].} =
  ## Every ADDRESSABLE fun_decl name, document order, PLUS the coverage
  ## ledger of the decls the structured-name filter skipped (issue #219). A
  ## decl whose structured name is unresolvable (unadmitted trait impl
  ## shapes - issue #983 - scalar/primitive owners, non-Ident elements) is
  ## skipped: callers
  ## report what IS addressable, and the producer's last-segment fallback
  ## still sees every decl. Body form is NOT filtered here (extraction
  ## reports prototypes honestly — "extern prototype" is a measured reason,
  ## not a skip).
  result = LlbcFunDeclCoverage(names: @[], skippedByReason: @[])
  if root.isNil or root.kind != JObject: return
  let translated = jField(root, "translated")
  if translated.isNil or translated.kind != JObject: return
  let decls = funDecls(translated)
  if decls.isNil or decls.kind != JArray: return
  var ctx: LlbcDeclCtx
  ctx.typeDecls = jField(translated, "type_decls")
  ctx.traitDecls = jField(translated, "trait_decls")
  ctx.traitImpls = jField(translated, "trait_impls")
  var ownerInterns: LlbcInternTables
  collectInterns(jField(translated, "item_names"), ownerInterns)
  ctx.ownerTypes = ownerInterns.types
  collectInterns(translated, ctx.interns)
  collectGlobalDecls(translated, ctx.interns)
  result.measured = true
  result.funDecls = decls.elems.len
  var tally: array[LlbcSkipReasons.len, int]
  for i in 0 ..< decls.elems.len:
    let fd = decls.elems[i]
    let s = funDeclStructuredName(ctx, fd)
    if not s.ok:
      let k = skipReasonIndex(s.skipReason)
      if k >= 0: inc tally[k]
      continue
    let fn = lastNameSegment(fd)
    if fn.len == 0:
      let k = skipReasonIndex(LlbcSkipNoLastSegment)
      if k >= 0: inc tally[k]
      continue
    result.names.add(LlbcFunDeclNamePath(fullName: s.fullName,
      lastSegment: fn, implSpelling: s.implSpelling))
  for k in 0 ..< LlbcSkipReasons.len:
    if tally[k] > 0:
      result.skippedByReason.add(
        LlbcFunDeclSkip(reason: LlbcSkipReasons[k], count: tally[k]))

proc llbcFunDeclNamePaths*(root: JsonNode): seq[LlbcFunDeclNamePath] {.
    raises: [].} =
  ## The ADDRESSABLE subset of llbcFunDeclCoverage — every addressable
  ## fun_decl name, document order. The skip ledger is NOT carried here:
  ## a caller that reports coverage uses llbcFunDeclCoverage (one walk, one
  ## addressable set).
  llbcFunDeclCoverage(root).names

func llbcFunctionNames*(root: JsonNode): seq[string] =
  ## Last-path name of every fun_decl carrying a Structured body, in
  ## document order. Declarations without a Structured body are not
  ## extractable and are NOT listed (llbcAllToCanonical reports them
  ## explicitly — nothing is silently dropped there).
  result = @[]
  if root.isNil or root.kind != JObject: return
  let decls = funDecls(jField(root, "translated"))
  if decls.isNil or decls.kind != JArray: return
  for i in 0 ..< decls.elems.len:
    let fd = decls.elems[i]
    if not hasStructuredBody(fd): continue
    let fn = lastNameSegment(fd)
    if fn.len > 0:
      result.add(fn)

func prepareLlbcDocument*(root: JsonNode): LlbcDeclDocument =
  ## Prepare ONE document for repeated target resolution (#229) — the
  ## per-document half of `llbcFunctionToCanonical`, hoisted out of the
  ## per-target path. Everything here is a pure function of the document, so
  ## the prepared form resolves every name to the same decl the un-hoisted
  ## form would, with the same reasons: the structured names and last
  ## segments are derived once, in document order, by the very predicates
  ## the inline loop called per candidate.
  result = LlbcDeclDocument(ok: false, error: rceMalformed, reason: "")
  if root.isNil or root.kind != JObject:
    result.reason = "LLBC document is not a JSON object"
    return
  if docHasErrors(root):
    result.reason = "LLBC top-level has_errors is set (fail-closed)"
    return
  let translated = jField(root, "translated")
  if translated.isNil or translated.kind != JObject:
    result.reason = "LLBC document without 'translated'"
    return
  let decls = funDecls(translated)
  if decls.isNil or decls.kind != JArray:
    result.reason = "LLBC document without fun_decls"
    return
  # Input contract, file-table half: pre-validation BEFORE any consumption
  # (reject-not-skip; a violation is a whole-document failure, not a
  # per-function span failure).
  let ft = validateLlbcFileTable(root)
  if not ft.ok:
    result.reason = "LLBC files table pre-validation failed: " & ft.reason
    return
  result.ctx = buildDeclCtx(translated, ft.entries)
  result.decls = decls
  result.nameKnown = newSeq[bool](decls.elems.len)
  result.fullNames = newSeq[string](decls.elems.len)
  result.lastSegments = newSeq[string](decls.elems.len)
  result.implSpellings = newSeq[string](decls.elems.len)
  for i in 0 ..< decls.elems.len:
    let fd = decls.elems[i]
    let s = funDeclStructuredName(result.ctx, fd)
    result.nameKnown[i] = s.ok
    result.fullNames[i] = if s.ok: s.fullName else: ""
    result.lastSegments[i] = lastNameSegment(fd)
    result.implSpellings[i] = if s.ok: s.implSpelling else: ""
  result.ok = true
  result.error = rceNone
  result.reason = ""

func resolveInLlbcDocument*(doc: LlbcDeclDocument; funcName: string):
    LlbcDeclMatch =
  ## TARGET RESOLUTION against a prepared document, the half that is
  ## genuinely per-target. Rules, in order (fail-closed, never a silent
  ## first match):
  ##   1. exact owner-qualified structured name (`fullNames`);
  ##   2. exact documented `<impl>` alias (`implSpellings`, issue #977);
  ##   3. a last-segment match only when it is unique;
  ##   4. otherwise not-found.
  ## Expressed as a discriminated outcome so a caller can REPORT the class
  ## it hit (#494) without re-deriving the scan.
  result = LlbcDeclMatch(kind: ldmNotFound, index: -1)
  if not doc.ok: return
  var exact: seq[int] = @[]
  var implExact: seq[int] = @[]
  var lastSeg: seq[int] = @[]
  var lastSegNames: seq[string] = @[]
  for i in 0 ..< doc.decls.elems.len:
    if doc.nameKnown[i] and doc.fullNames[i] == funcName:
      exact.add(i)
    if doc.implSpellings[i].len > 0 and doc.implSpellings[i] == funcName:
      implExact.add(i)
    if doc.lastSegments[i] == funcName:
      lastSeg.add(i)
      lastSegNames.add(
        if doc.nameKnown[i]: doc.fullNames[i]
        else: "<unaddressable decl " & $i & ">")
  if exact.len == 1:
    result = LlbcDeclMatch(kind: ldmUnique, index: exact[0])
  elif exact.len > 1:
    result.kind = ldmAmbiguousFullName
    for i in exact: result.candidateNames.add(doc.fullNames[i])
  elif implExact.len == 1:
    result = LlbcDeclMatch(kind: ldmUnique, index: implExact[0])
  elif implExact.len > 1:
    result.kind = ldmAmbiguousImplSpelling
    for i in implExact: result.candidateNames.add(doc.fullNames[i])
  elif lastSeg.len == 1:
    result = LlbcDeclMatch(kind: ldmUnique, index: lastSeg[0])
  elif lastSeg.len > 1:
    result.kind = ldmAmbiguousLastSegment
    result.candidateNames = lastSegNames

proc llbcFunctionToCanonicalIn*(doc: LlbcDeclDocument; funcName: string):
    LlbcToCanonicalResult =
  ## Extract ONE named function from a PREPARED document (#229). Byte-
  ## identical to `llbcFunctionToCanonical` for the same document: the
  ## resolution rules and the reason strings are the same, only the
  ## per-document derivations are no longer repeated per target.
  result = LlbcToCanonicalResult(ok: false, error: rceMalformed, reason: "")
  if not doc.ok:
    result.error = doc.error
    result.reason = doc.reason
    return
  let match = resolveInLlbcDocument(doc, funcName)
  case match.kind
  of ldmAmbiguousFullName:
    result.error = rceMalformed
    result.reason = "ambiguous target '" & funcName & "': " &
      $match.candidateNames.len & " declarations share the structured name — " &
      "a malformed document (structured names are unique per crate)"
    return
  of ldmAmbiguousImplSpelling:
    result.error = rceMalformed
    result.reason = "ambiguous target '" & funcName & "': " &
      $match.candidateNames.len & " declarations share the <impl> spelling " &
      "alias (" & match.candidateNames.join(", ") & "); use the " &
      "owner-qualified structured full name (llbcFunDeclNamePaths); the " &
      "first document-order match is never taken silently (DEBT#510)"
    return
  of ldmAmbiguousLastSegment:
    result.error = rceMalformed
    result.reason = "ambiguous target '" & funcName & "': " &
      $match.candidateNames.len & " declarations share the last name segment (" &
      match.candidateNames.join(", ") & ") — use the structured full name " &
      "(llbcFunDeclNamePaths); the first document-order match is never taken " &
      "silently (DEBT#510)"
    return
  of ldmNotFound:
    result.reason = "function '" & funcName & "' not found in fun_decls"
    return
  of ldmUnique:
    discard
  let fd = doc.decls.elems[match.index]
  if not hasStructuredBody(fd):
    result.reason = "function '" & funcName &
      "' has no Structured body (extern prototype — not extractable)"
    return
  return extractFunDecl(doc.ctx, fd, match.index)

proc llbcFunctionToCanonical*(root: JsonNode; funcName: string):
    LlbcToCanonicalResult =
  ## Extract ONE function into the shared canonical. TARGET RESOLUTION
  ## (DEBT#510 closure — the first document-order last-segment match is
  ## GONE, the producer binds the SELECTED decl):
  ##   1. an EXACT structured-name match (llbcFunDeclNamePaths' fullName)
  ##      selects that decl;
  ##   2. an EXACT documented `<impl>` alias match (implSpelling, issue #977)
  ##      selects that decl only when exactly one shares the alias;
  ##   3. a bare LAST-SEGMENT match selects the decl ONLY when exactly one
  ##      fun_decl in the whole document carries that last segment — more
  ##      than one is an EXPLICIT Ambiguous rejection naming every
  ##      candidate (structured names where addressable), never a silent
  ##      first match;
  ##   4. otherwise NotFound.
  ## Fail-closed on every shape outside docs/spec/rust_certified_subset.md
  ## §1/§2.
  ##
  ## The whole-document derivations live in `prepareLlbcDocument` (#229) so a
  ## multi-target sweep derives them once; this single-target entry point
  ## prepares and resolves in one call, so its result is unchanged.
  return llbcFunctionToCanonicalIn(prepareLlbcDocument(root), funcName)

proc llbcAllToCanonical*(root: JsonNode): seq[LlbcToCanonicalResult] =
  ## EVERY fun_decl in document order — extraction result or explicit
  ## per-declaration failure. Nothing is silently dropped at declaration
  ## granularity (a prototype without a Structured body is reported, not
  ## skipped).
  result = @[]
  if root.isNil or root.kind != JObject:
    result.add(LlbcToCanonicalResult(ok: false, error: rceMalformed,
      reason: "LLBC document is not a JSON object"))
    return
  if docHasErrors(root):
    result.add(LlbcToCanonicalResult(ok: false, error: rceMalformed,
      reason: "LLBC top-level has_errors is set (fail-closed)"))
    return
  let translated = jField(root, "translated")
  if translated.isNil or translated.kind != JObject:
    result.add(LlbcToCanonicalResult(ok: false, error: rceMalformed,
      reason: "LLBC document without 'translated'"))
    return
  let decls = funDecls(translated)
  if decls.isNil or decls.kind != JArray:
    result.add(LlbcToCanonicalResult(ok: false, error: rceMalformed,
      reason: "LLBC document without fun_decls"))
    return
  let ft = validateLlbcFileTable(root)
  if not ft.ok:
    result.add(LlbcToCanonicalResult(ok: false, error: rceMalformed,
      reason: "LLBC files table pre-validation failed: " & ft.reason))
    return
  let ctx = buildDeclCtx(translated, ft.entries)
  for i in 0 ..< decls.elems.len:
    let fd = decls.elems[i]
    if not hasStructuredBody(fd):
      let fn = lastNameSegment(fd)
      let hint = if fn.len > 0: fn else: "<unnamed decl " & $i & ">"
      result.add(LlbcToCanonicalResult(ok: false,
        error: rceUnsupportedGrammar,
        reason: "declaration '" & hint &
        "' has no Structured body (extern prototype — not extractable)"))
      continue
    result.add(extractFunDecl(ctx, fd, i))

proc parseLlbcFile*(path: string): LlbcFile {.
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## I/O boundary: read + parse a Charon LLBC JSON file. Never raises — any
  ## read/parse failure is an explicit not-ok result.
  try:
    let text = readFile(path)
    LlbcFile(ok: true, root: parseJson(text), reason: "")
  except CatchableError as e:
    LlbcFile(ok: false, root: nil,
             reason: "cannot read/parse LLBC JSON '" & path & "': " & e.msg)

{.pop.}
