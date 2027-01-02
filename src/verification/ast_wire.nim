import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}

## AST Wire Codec — deterministic serialization of the certified-subset
## canonical AST (certification-continuity Phase 3.75 — Tier 2).
##
## PURPOSE
##   Serialize the certified-subset CanonNode tree (the subset the canonical
##   Nim extractor ast_to_ir.convertExprCanon/convertBodyCanon/
##   convertFuncDefCanon consumes WITHOUT loss) into a stable, deterministic,
##   8-byte-aligned binary form that the independent Lean reference extractor
##   (proofs/IR/ReferenceExtractor.lean) decodes with its OWN decoder.
##   ir_binary_codec's tag style is reused for consistency (1-byte tag + 7
##   padding bytes per slot; LE scalars; length-prefixed strings), but this is
##   a DIFFERENT wire: it serializes canonical AST nodes, not IRExpr.
##
## SUPPORTED WIRE KINDS — the certified-subset extraction surface (MINIMAL):
##   literals   ckIntLit/ckInt8/16/32/64Lit, ckUInt*Lit (unified 0x1C, int64),
##              ckCharLit (0x21), ckNilLit (0x22 → lit 0)
##   variables  ckIdent (0x1D, gensym-stripped)
##   structure  ckInfix (0x1E), ckPrefix (0x1F), ckCall (0x20),
##              ckDotExpr (0x23), ckBracketExpr (0x24), ckBracket (0x25),
##              ckConv (0x26), ckCast (0x27); hidden std/sub conversions unwrap
##              like ckPar. Dot calls retain receivers and serialize as the
##              additive awDotCall tag (0x29, same field layout as awCall) so a
##              method call named like the enclosing function is not misread as
##              a direct recursive call; generic callees retain bounded type
##              spelling. The @ prefix is an awCall named "@".
##   control    ckReturnStmt (0x17); ckIfStmt (0x18) in exactly two shapes the
##              canonical extractor handles loss-free:
##              (a) early-return (single ckElifBranch whose then-body is
##                  exactly [ckReturnStmt]; encoded at the STMT-LIST level as
##                  awIfStmt(cond, retVal, rest-stmtList) — the rest folds
##                  into the else branch exactly like
##                  convertBodyFromCanon(stmts, i+1)); and
##              (b) tail-position value form — the LAST statement of a
##                  statement list, with a required ckElse and every branch
##                  body a single expression. Encoded as nested
##                  awIfStmt(cond, thenExpr, next/else) exactly matching
##                  convertIfExprCanon's right-associative build.
##   bindings   ckLetSection (0x13) / ckVarSection (0x14) / ckConstSection
##              (0x15): single-name ckIdentDefs ONLY (len == 3; name = child[0],
##              value = child[2], ckEmpty value → lit 0 — exactly what
##              convertBodyFromCanon reads); ckAsgn (0x16) with a plain ckIdent
##              target ("result" → body expression on the Lean side, matching
##              the canonical extractor)
##   effects    awEffectStmt (0x28): an intermediate expression statement whose
##              expression serializes in the certified subset and at least one
##              non-elided statement follows it. Lowered as a fresh-temp irLet
##              binding - the temp name derives from the absolute list index on
##              both sides (same format as ast_to_ir.effectTempName, verified
##              byte-for-byte by the differential) - so the call and all of its
##              arguments remain in the trusted IR instead of being overwritten
##              by the next statement.
##   functions  ckProcDef/ckFuncDef (0x11) + ckFormalParams (param names =
##              children[0 .. len-3], type child = len-2, default value
##              ignored — mirroring convertFuncDefCanon). The param TYPE
##              accepts ckIdent, ckEmpty, and the bounded bracket shape
##              `typedesc[<Ident>]` (recorded as the string "typedesc[X]";
##              both extractors map it to bitVec64 — the list family
##              seq/openArray/array stays rejected, see convertTypeCanon).
##   containers ckStmtList (0x12); ckDiscardStmt is a semantic no-op of the
##              extractor (binds nothing, emits nothing) and is therefore
##              ELIDED by the wire codec, exactly as convertBodyFromCanon
##              skips it; a CHILDLESS ckCommentStmt (a doc-comment statement:
##              binds nothing, emits nothing, and has no IR image in either
##              extractor) is likewise ELIDED at statement position — the
##              differential's subject is the resulting IR, and a comment
##              contributes nothing to it on either side. A comment carrying
##              children is NOT a no-op shape and stays fail-closed. This
##              elision is explicit, not silent: the production extractor's
##              conservative loss accounting for comments (ast_to_ir
##              markLoss) is a production-path flag, recorded independently
##              in the CompletenessEvidence, and is not part of what the
##              wire differential certifies. ckPar with exactly one child
##              serializes its CONTENT — the canonical extractor's own
##              unwrap rule (convertExprCanon: nnkPar → convertExpr(n[0]));
##              multi-child ckPar stays fail-closed.
##
## UNSUPPORTED (fail-closed; serializeAstWire returns aweUnsupported):
##   floats (ckFloat*Lit), strings (ckStrLit family), ckSym, ckCaseStmt,
##   ckForStmt/ckWhileStmt, ckIfExpr in ANY shape, ckIfStmt outside the two
##   shapes above, ckStmtListExpr/ckBlockExpr, multi-name identdefs (len > 3),
##   and every remaining CanonKind. An intermediate expression statement is
##   certified only through the effect lowering (awEffectStmt): its expression
##   must serialize in the certified subset and at least one non-elided
##   statement must follow it, otherwise it is rejected with a `(statement)`
##   kind suffix (a nested failing node is named precisely instead). Layout
##   intrinsics are rejected by name. The Nim extractor's lossy paths must
##   NEVER be silently wired: an unsupported node aborts the differential with
##   EA_UNSUPPORTED.
##
## WIRE LAYOUT (8-byte aligned, ir_binary_codec tag style):
##   magic 0xA0 (8-byte slot) · uint64 version (=1) · root node
##   node := tag(8) fields…; strings := uint64 len + bytes + zero-pad to 8;
##   counts := uint64.

import core/trusted/ast_to_ir
import shared/canonical_ast
import std/strutils  # `find` for stripGensymWire

type
  AstWireError* = enum
    aweNone
    aweUnsupportedKind
    aweMalformed

  AstWireResult* = object
    ok*: bool
    bytes*: seq[byte]
    error*: AstWireError
    kindName*: string

  SerializeOutcome* = object
    ok*: bool
    error*: AstWireError
    kind*: string

const
  awMagic* = 0xA0'u8
  awVersion* = 1'u64
  awFuncDef* = 0x11'u8
  awStmtList* = 0x12'u8
  awLetSection* = 0x13'u8
  awVarSection* = 0x14'u8
  awConstSection* = 0x15'u8
  awAsgn* = 0x16'u8
  awReturnStmt* = 0x17'u8
  awIfStmt* = 0x18'u8
  awElifExpr* = 0x19'u8
  awElseExpr* = 0x1A'u8
  awIfExpr* = 0x1B'u8
  awIntLit* = 0x1C'u8
  awIdent* = 0x1D'u8
  awInfix* = 0x1E'u8
  awPrefix* = 0x1F'u8
  awCall* = 0x20'u8
  awCharLit* = 0x21'u8
  awNilLit* = 0x22'u8
  awDotExpr* = 0x23'u8
  awBracketExpr* = 0x24'u8
  awBracket* = 0x25'u8
  awConv* = 0x26'u8
  awCast* = 0x27'u8
  awEffectStmt* = 0x28'u8
    ## Certified intermediate effect statement: String temp binding name +
    ## expression node. The expression is preserved as a fresh-temp irLet
    ## binding (src/core/trusted/ast_to_ir.nim canonEffectStmtName) instead of
    ## being dropped; the Lean reference extractor binds the same name.
  awDotCall* = 0x29'u8
    ## Dot-call receiver form of awCall: String callee name + UInt64 count +
    ## node* (the receiver is the FIRST node, followed by the call arguments).
    ## A dot call is a method call on its receiver, never a direct recursive
    ## call, so the independent Lean reference extractor decodes it as a plain
    ## irCall even when the callee name equals the enclosing function name
    ## (awCall keeps the name-based self-name -> irRecCall rule for DIRECT
    ## calls only). Without this tag the wire cannot distinguish
    ## `obj.toBytes()` from a direct `toBytes(...)` and both extractors would
    ## misclassify the method call as recursion.

func okOutcome(): SerializeOutcome {.inline.} =
  SerializeOutcome(ok: true, error: aweNone, kind: "")

func failOutcome(error: AstWireError; kind: string): SerializeOutcome {.inline.} =
  SerializeOutcome(ok: false, error: error, kind: kind)

# ---------------------------------------------------------------------------
# Alignment + write helpers (mirrors ir_binary_codec's 8-byte discipline)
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

func stripGensymWire*(s: string): string {.inline.} =
  ## Strip Nim gensym suffix (everything after backtick), mirroring
  ## ast_to_ir.stripGensym so both extractor inputs see identical names.
  let idx = s.find('`')
  if idx >= 0: s[0 ..< idx]
  else: s

func wireSimpleName(n: CanonNode): string {.inline.} =
  case n.kind
  of ckIdent, ckSym:
    stripGensymWire(n.name)
  of ckOpenSymChoice, ckClosedSymChoice:
    if n.children.len > 0: wireSimpleName(n.children[0]) else: ""
  else:
    ""

# ---------------------------------------------------------------------------
# Certified-subset shape checks
# ---------------------------------------------------------------------------

func isEarlyReturnIfWire*(stmt: CanonNode): bool =
  ## Early-return shape: ckIfStmt with exactly one ckElifBranch whose
  ## then-body is a stmtList whose FIRST statement is a return stmt
  ## (convertBodyFromCanon's isEarlyReturnIfCanon). The then-body must
  ## contain ONLY that return — trailing statements after a return are
  ## dead code outside the certified subset (fail-closed).
  if stmt.kind != ckIfStmt or stmt.children.len != 1:
    return false
  let br = stmt.children[0]
  if br.kind != ckElifBranch or br.children.len < 2:
    return false
  let thenBody = br.children[1]
  if thenBody.kind != ckStmtList or thenBody.children.len == 0:
    return false
  thenBody.children.len == 1 and thenBody.children[0].kind == ckReturnStmt

# ---------------------------------------------------------------------------
# Node serialization (fail-closed: any unsupported node aborts the run)
# ---------------------------------------------------------------------------

func serializeNodeWire(buf: var seq[byte]; n: CanonNode): SerializeOutcome
  ## Forward declaration (mutual recursion with serializeStmtListWire).

func isElidedWireStmt(n: CanonNode): bool {.inline.} =
  ## Statements the wire codec (and convertBodyFromCanon) treat as no-ops.
  n.kind == ckDiscardStmt or
    (n.kind == ckCommentStmt and n.children.len == 0)

func hasNonElidedFollowerWire(stmts: CanonNode; i: int): bool {.inline.} =
  ## True when at least one non-elided statement follows index `i` in the
  ## list. An expression before only trailing elided statements keeps the
  ## previous conservative `(statement)` refusal instead of being certified
  ## after an elision.
  let count = getChildCount(stmts)
  var k = count - 1
  while k > i:
    if not isElidedWireStmt(getChild(stmts, k)): return true
    dec k
  false

func isWireStatementPositionKind(k: CanonKind): bool {.inline.} =
  ## Statement forms understood by convertBodyFromCanon. Any other node in a
  ## non-final statement position is an expression whose effect would be
  ## overwritten by the next statement; reject it rather than certify a drop.
  k in {ckLetSection, ckVarSection, ckConstSection, ckAsgn, ckReturnStmt,
        ckDiscardStmt, ckCommentStmt, ckIfStmt, ckForStmt, ckWhileStmt}

func singleExprValue(body: CanonNode; value: var CanonNode): bool =
  ## A branch body that is exactly one expression (optionally surrounded by
  ## elided discards/comments). Multi-statement bodies would require binding
  ## propagation the expression wire has no node for, so they stay fail-closed.
  if body.kind != ckStmtList:
    if isElidedWireStmt(body):
      return false
    value = body
    return true
  var found = 0
  for child in body.children:
    if isElidedWireStmt(child):
      continue
    inc found
    if found > 1:
      return false
    value = child
  found == 1

func isTailValueIfWire(stmt: CanonNode): bool =
  ## Tail-position value form: ckIfStmt with one or more ckElifBranch arms and
  ## a final ckElse, every arm body exactly one expression. This is the shape
  ## convertBodyFromCanon hands to convertExprCanon as the list's last body.
  if stmt.kind != ckIfStmt or stmt.children.len < 2:
    return false
  if isEarlyReturnIfWire(stmt):
    return false
  let lastIdx = stmt.children.len - 1
  let last = stmt.children[lastIdx]
  if last.kind != ckElse or last.children.len != 1:
    return false
  var value: CanonNode
  if not singleExprValue(last.children[0], value):
    return false
  for i in 0 ..< lastIdx:
    let br = stmt.children[i]
    if br.kind != ckElifBranch or br.children.len != 2:
      return false
    if not singleExprValue(br.children[1], value):
      return false
  true

func serializeTailValueIfWire(buf: var seq[byte]; n: CanonNode): SerializeOutcome =
  ## Encode the validated tail value if as nested awIfStmt documents. The
  ## right-associative nesting mirrors convertIfExprCanon:
  ##   if c1: v1 elif c2: v2 else: v3
  ##   → awIfStmt(c1, v1, awIfStmt(c2, v2, v3)).
  var value: CanonNode
  for i in 0 ..< n.children.len - 1:
    let br = n.children[i]
    writeTagAligned(buf, awIfStmt)
    let c = serializeNodeWire(buf, br.children[0])
    if not c.ok:
      return c
    if not singleExprValue(br.children[1], value):
      return failOutcome(aweUnsupportedKind, $br.kind)
    let v = serializeNodeWire(buf, value)
    if not v.ok:
      return v
  let last = n.children[n.children.len - 1]
  if not singleExprValue(last.children[0], value):
    return failOutcome(aweUnsupportedKind, $last.kind)
  serializeNodeWire(buf, value)

func serializeStmtListWire(buf: var seq[byte]; stmts: CanonNode;
    startIdx: int): SerializeOutcome =
  ## Serialize the statement list `stmts` from absolute index `startIdx`.
  ## Early-return ifs are encoded with their REMAINING statements folded into
  ## the else branch as an inner stmt list (mirrors
  ## convertBodyFromCanon(stmts, i + 1), which recurses over the SAME list with
  ## an absolute start index - so statement indices, and the effect-statement
  ## temp names derived from them, agree on both sides); discards and childless
  ## comments are elided. The count covers every non-elided statement (the
  ## early-return if counts as ONE), so the decoder walks exactly the emitted
  ## nodes.
  let count = getChildCount(stmts)
  writeTagAligned(buf, awStmtList)
  ## Outer membership rule: an early-return if is always the LAST outer
  ## statement (convertBodyFromCanon returns at the FIRST early-if and folds
  ## the remainder into the if's else) — so the count covers the prefix
  ## statements plus that one if, and post-if statements live inside rest.
  var total = 0
  var j = startIdx
  while j < count:
    let child = getChild(stmts, j)
    if isElidedWireStmt(child):
      inc j
      continue
    inc total
    if child.kind == ckIfStmt and isEarlyReturnIfWire(child):
      break
    inc j
  writeU64Aligned(buf, uint64(total))
  var i = startIdx
  while i < count:
    let child = getChild(stmts, i)
    if isElidedWireStmt(child):
      inc i
      continue
    if not isWireStatementPositionKind(child.kind):
      # A non-statement-position node is an expression. As the raw final
      # statement it is the body value (serialized below); otherwise it is an
      # intermediate statement, certified only through the effect lowering:
      # the expression must serialize in the certified subset (probed into a
      # throwaway buffer, so a refusal names the precise failing node) and at
      # least one non-elided statement must follow it.
      if i != count - 1 and hasNonElidedFollowerWire(stmts, i):
        var probeBuf: seq[byte] = @[]
        let probe = serializeNodeWire(probeBuf, child)
        if probe.ok:
          # Certified effect statement: preserve the effect as a fresh-temp
          # binding. The temp name format must stay identical to
          # ast_to_ir.effectTempName (the differential compares the two IRs
          # byte-for-byte, so any drift fails as eaMismatch).
          writeTagAligned(buf, awEffectStmt)
          writeStrAligned(buf, "__ax_effect@" & $i)
          let r = serializeNodeWire(buf, child)
          if not r.ok: return r
          inc i
          continue
        if probe.kind == $child.kind:
          return failOutcome(aweUnsupportedKind, $child.kind & "(statement)")
        # A nested node is outside the surface: name it precisely.
        return failOutcome(aweUnsupportedKind, probe.kind)
      if i != count - 1:
        return failOutcome(aweUnsupportedKind, $child.kind & "(statement)")
    if child.kind == ckIfStmt and isTailValueIfWire(child):
      for j in i + 1 ..< count:
        if not isElidedWireStmt(getChild(stmts, j)):
          return failOutcome(aweUnsupportedKind, $getChild(stmts, j).kind)
      return serializeTailValueIfWire(buf, child)
    if child.kind == ckIfStmt and isEarlyReturnIfWire(child):
      let branch = child.children[0]
      let thenBody = branch.children[1]
      writeTagAligned(buf, awIfStmt)
      let c = serializeNodeWire(buf, branch.children[0])
      if not c.ok: return c
      let ret = thenBody.children[0]
      if ret.children.len > 0 and ret.children[0].kind != ckEmpty:
        let r = serializeNodeWire(buf, ret.children[0])
        if not r.ok: return r
      else:
        writeTagAligned(buf, awIntLit)
        writeI64Aligned(buf, 0)
      if i + 1 < count:
        return serializeStmtListWire(buf, stmts, i + 1)
      writeTagAligned(buf, awStmtList)
      writeU64Aligned(buf, 0)
      return okOutcome()
    let r = serializeNodeWire(buf, child)
    if not r.ok: return r
    inc i
  okOutcome()

func serializeInfixWire(buf: var seq[byte]; n: CanonNode): SerializeOutcome =
  ## ckInfix: op-name + two operands (child count must be exactly 3).
  if n.children.len != 3:
    return failOutcome(aweMalformed, $n.kind)
  let op = wireSimpleName(n.children[0])
  # Keep the wire subset aligned with the independent Lean decoder. Scalar
  # != is normalized below; %% and shifts keep their named refusals.
  if op notin canonWireInfixOps:
    return failOutcome(aweUnsupportedKind, "ckInfix(" & op & ")")
  if op == "!=":
    # Normalize inequality to the existing not(eq) wire shape. The independent
    # Lean decoder therefore derives the same IR without a new operator tag.
    writeTagAligned(buf, awPrefix)
    writeStrAligned(buf, "not")
    writeTagAligned(buf, awInfix)
    writeStrAligned(buf, "==")
    let l = serializeNodeWire(buf, n.children[1])
    if not l.ok: return l
    return serializeNodeWire(buf, n.children[2])
  writeTagAligned(buf, awInfix)
  writeStrAligned(buf, op)
  let l = serializeNodeWire(buf, n.children[1])
  if not l.ok: return l
  serializeNodeWire(buf, n.children[2])

func serializePrefixWire(buf: var seq[byte]; n: CanonNode): SerializeOutcome =
  ## ckPrefix: op-name + one operand. `@` is a sequence constructor call;
  ## the other supported prefix operators retain their dedicated IR tags.
  if n.children.len != 2:
    return failOutcome(aweMalformed, $n.kind)
  let op = wireSimpleName(n.children[0])
  if op notin canonWirePrefixOps:
    return failOutcome(aweUnsupportedKind, "ckPrefix(" & op & ")")
  if op == "@":
    # `@` is a sequence constructor call.
    writeTagAligned(buf, awCall)
    writeStrAligned(buf, op)
    writeU64Aligned(buf, 1'u64)
    return serializeNodeWire(buf, n.children[1])
  writeTagAligned(buf, awPrefix)
  writeStrAligned(buf, op)
  serializeNodeWire(buf, n.children[1])

func serializeCallWire(buf: var seq[byte]; n: CanonNode): SerializeOutcome =
  ## ckCall: callee-name + count + args. The shared canonical shape adds a
  ## dot-call receiver as the first argument and retains generic type spelling.
  ## A dot call carries the awDotCall tag so the independent Lean reference
  ## extractor can tell a method call on a receiver apart from a direct call:
  ## only a DIRECT call whose callee name equals the enclosing function name is
  ## a recursive call (awCall keeps the name-based self-name rule).
  if n.children.len < 1:
    return failOutcome(aweMalformed, $n.kind)
  let shape = canonCallShape(n)
  if not shape.ok:
    return failOutcome(aweUnsupportedKind, $n.children[0].kind)
  if isLayoutIntrinsic(shape.name):
    return failOutcome(aweUnsupportedKind, "ckCall(" & shape.name & ")")
  if shape.name in ["!=", "/"]:
    return failOutcome(aweUnsupportedKind, "ckCall(" & shape.name & ")")
  var nodes: seq[CanonNode] = @[]
  if shape.hasReceiver:
    nodes.add(shape.receiver)
  for i in 1 ..< n.children.len:
    nodes.add(n.children[i])
  writeTagAligned(buf, if shape.hasReceiver: awDotCall else: awCall)
  writeStrAligned(buf, shape.name)
  writeU64Aligned(buf, uint64(nodes.len))
  for node in nodes:
    let r = serializeNodeWire(buf, node)
    if not r.ok: return r
  okOutcome()

func serializeDotExprWire(buf: var seq[byte]; n: CanonNode): SerializeOutcome =
  ## ckDotExpr: field-name + receiver. The receiver is always serialized;
  ## malformed field shapes fail closed instead of becoming an empty call.
  if n.children.len != 2:
    return failOutcome(aweMalformed, $n.kind)
  let fieldName = wireSimpleName(n.children[1])
  if fieldName.len == 0:
    return failOutcome(aweUnsupportedKind, $n.children[1].kind)
  writeTagAligned(buf, awDotExpr)
  writeStrAligned(buf, fieldName)
  serializeNodeWire(buf, n.children[0])

func serializeBracketListWire(buf: var seq[byte]; n: CanonNode;
    isIndex: bool): SerializeOutcome =
  ## ckBracketExpr/index and ckBracket/constructor share a node-list layout.
  ## Index form requires at least a receiver and one index; constructors may
  ## be empty. Every child is retained in source order.
  if isIndex and n.children.len < 2:
    return failOutcome(aweUnsupportedKind, $n.kind)
  writeTagAligned(buf, if isIndex: awBracketExpr else: awBracket)
  writeU64Aligned(buf, uint64(n.children.len))
  for child in n.children:
    let r = serializeNodeWire(buf, child)
    if not r.ok: return r
  okOutcome()

func serializeConversionWire(buf: var seq[byte]; n: CanonNode): SerializeOutcome =
  ## ckConv/ckCast: bounded target-type spelling + value. The IR lowering uses
  ## a named call because IRType cannot carry the source integer width.
  if n.children.len != 2:
    return failOutcome(aweMalformed, $n.kind)
  let typeName = canonCallTypeName(n.children[0])
  if typeName.len == 0:
    return failOutcome(aweUnsupportedKind, $n.children[0].kind)
  writeTagAligned(buf, if n.kind == ckConv: awConv else: awCast)
  writeStrAligned(buf, typeName)
  serializeNodeWire(buf, n.children[1])

func serializeAsgnWire(buf: var seq[byte]; n: CanonNode): SerializeOutcome =
  ## ckAsgn with a plain ckIdent target ("result" → body expr on the Lean side).
  if n.children.len != 2 or n.children[0].kind != ckIdent:
    return failOutcome(aweUnsupportedKind, $n.kind)
  writeTagAligned(buf, awAsgn)
  writeStrAligned(buf, stripGensymWire(n.children[0].name))
  serializeNodeWire(buf, n.children[1])

func serializeReturnWire(buf: var seq[byte]; n: CanonNode): SerializeOutcome =
  ## ckReturnStmt: value node, or lit 0 for a bare return.
  writeTagAligned(buf, awReturnStmt)
  if n.children.len > 0 and n.children[0].kind != ckEmpty:
    let r = serializeNodeWire(buf, n.children[0])
    if not r.ok: return r
  else:
    writeTagAligned(buf, awIntLit)
    writeI64Aligned(buf, 0)
  okOutcome()

func serializeBindSectionWire(buf: var seq[byte]; n: CanonNode): SerializeOutcome =
  ## let/var/const section: single-name identdefs only (child[0], child[2]);
  ## multi-name or malformed identdefs are rejected (never guessed).
  let tag = case n.kind
            of ckLetSection: awLetSection
            of ckVarSection: awVarSection
            else: awConstSection
  writeTagAligned(buf, tag)
  writeU64Aligned(buf, uint64(getChildren(n).len))
  for idn in getChildren(n):
    if idn.kind != ckIdentDefs or idn.children.len != 3:
      return failOutcome(aweUnsupportedKind, $idn.kind & "/" & $idn.children.len)
    let nameNode = idn.children[0]
    if nameNode.kind != ckIdent:
      return failOutcome(aweUnsupportedKind, $nameNode.kind)
    writeStrAligned(buf, stripGensymWire(nameNode.name))
    let valueNode = idn.children[2]
    if valueNode.kind == ckEmpty:
      # Uninitialized var/let: the canonical extractor binds convertExprCanon
      # (ckEmpty) = irLit(0) — encode that explicitly.
      writeTagAligned(buf, awIntLit)
      writeI64Aligned(buf, 0)
    else:
      let r = serializeNodeWire(buf, valueNode)
      if not r.ok: return r
  okOutcome()

func serializeParWire(buf: var seq[byte]; n: CanonNode): SerializeOutcome =
  ## Bounded paren surface: a SINGLE-child ckPar unwraps to its content —
  ## exactly the canonical extractor's rule (convertExprCanon: nnkPar →
  ## convertExpr(n[0]); "a parenthesized expression denotes the same value
  ## as its content"). Serializing the content is a faithful encoding of
  ## that denotation (same principle as the ckDiscardStmt elision), and
  ## both extractors compare the resulting IR byte-for-byte. A multi-child
  ## ckPar has no single content expression and stays fail-closed, matching
  ## the extractor's loss-marking there.
  if n.children.len == 1:
    serializeNodeWire(buf, n.children[0])
  else:
    failOutcome(aweUnsupportedKind, $n.kind)

func serializeNodeWire(buf: var seq[byte]; n: CanonNode): SerializeOutcome =
  ## Serialize ONE supported canonical node into `buf`. The first error
  ## (with the offending kind name) is returned — callers abort the whole
  ## wire on any non-ok outcome.
  case n.kind
  of ckIntLit, ckInt8Lit, ckInt16Lit, ckInt32Lit, ckInt64Lit,
     ckUIntLit, ckUInt8Lit, ckUInt16Lit, ckUInt32Lit, ckUInt64Lit:
    writeTagAligned(buf, awIntLit)
    writeI64Aligned(buf, int64(n.intVal))
    okOutcome()
  of ckCharLit:
    writeTagAligned(buf, awCharLit)
    writeI64Aligned(buf, int64(n.intVal))
    okOutcome()
  of ckNilLit:
    writeTagAligned(buf, awNilLit)
    okOutcome()
  of ckIdent:
    let name = stripGensymWire(n.name)
    let booleanName = canonBooleanLiteralName(n.name)
    if booleanName.len > 0:
      # Reuse the existing BV64 equality encoding for Boolean literals so the
      # Nim and Lean extractors produce the same typed IR without a new tag.
      writeTagAligned(buf, awInfix)
      writeStrAligned(buf, "==")
      writeTagAligned(buf, awIntLit)
      writeI64Aligned(buf, 1)
      writeTagAligned(buf, awIntLit)
      writeI64Aligned(buf, if booleanName == "true": 1 else: 0)
      return okOutcome()
    writeTagAligned(buf, awIdent)
    writeStrAligned(buf, name)
    okOutcome()
  of ckDotExpr:
    serializeDotExprWire(buf, n)
  of ckBracketExpr:
    serializeBracketListWire(buf, n, true)
  of ckBracket:
    serializeBracketListWire(buf, n, false)
  of ckConv, ckCast:
    serializeConversionWire(buf, n)
  of ckHiddenStdConv, ckHiddenSubConv:
    # Compiler-inserted conversions are transparent in both extractors.
    if n.children.len != 2:
      failOutcome(aweMalformed, $n.kind)
    else:
      serializeNodeWire(buf, n.children[1])
  of ckInfix:
    serializeInfixWire(buf, n)
  of ckPrefix:
    serializePrefixWire(buf, n)
  of ckCall:
    serializeCallWire(buf, n)
  of ckStmtList:
    serializeStmtListWire(buf, n, 0)
  of ckLetSection, ckVarSection, ckConstSection:
    serializeBindSectionWire(buf, n)
  of ckAsgn:
    serializeAsgnWire(buf, n)
  of ckReturnStmt:
    serializeReturnWire(buf, n)
  of ckPar:
    serializeParWire(buf, n)
  of ckIfStmt, ckIfExpr:
    # Statement-form ifs are handled at the STMT-LIST level: early-return and
    # tail-position value shapes (see serializeStmtListWire). Reaching this
    # node here means the shape is not one of those (or a value if is not the
    # tail statement) — fail-closed. ckIfExpr remains lossy in the canonical
    # extractor and is never wired.
    failOutcome(aweUnsupportedKind, $n.kind)
  else:
    failOutcome(aweUnsupportedKind, $n.kind)

func wireParamNames(fp: CanonNode): tuple[names, types: seq[string]; oc: SerializeOutcome] =
  ## Formal-param names/types (mirrors convertFuncDefCanon: names are
  ## children[0 .. len-3], type is child len-2; empty type → BV64 default).
  result = (names: @[], types: @[], oc: okOutcome())
  for i in 1 ..< fp.children.len:
    let idn = fp.children[i]
    if idn.kind != ckIdentDefs:
      continue
    if idn.children.len < 2:
      result.oc = failOutcome(aweMalformed, $idn.kind)
      return
    let tyNode = idn.children[idn.children.len - 2]
    var typeName = ""
    case tyNode.kind
    of ckIdent:
      typeName = stripGensymWire(tyNode.name)
    of ckEmpty:
      discard
    of ckBracketExpr:
      # Bounded bracket-type surface: `typedesc[<Ident>]` — a compile-time
      # type-carrier parameter. Both extractors agree exactly on it: the
      # canonical Nim extractor maps a bracket type outside the
      # seq/openArray/array list family to irTypeBitVec64
      # (convertTypeCanon), and the Lean reference extractor maps the
      # recorded "typedesc[X]" string to bitVec64 by the same default
      # (typeOfName: not bool/string). The seq/openArray/array family stays
      # REJECTED — there the two sides would diverge (irTypeList vs the
      # bitVec64 default) — and so does every other bracket shape (wrong
      # arity, non-ident head/arg).
      if tyNode.children.len == 2 and
          tyNode.children[0].kind == ckIdent and
          stripGensymWire(tyNode.children[0].name) == "typedesc" and
          tyNode.children[1].kind == ckIdent:
        typeName = "typedesc[" & stripGensymWire(tyNode.children[1].name) & "]"
      else:
        result.oc = failOutcome(aweUnsupportedKind, $tyNode.kind)
        return
    else:
      result.oc = failOutcome(aweUnsupportedKind, $tyNode.kind)
      return
    for j in 0 ..< idn.children.len - 2:
      let nm = idn.children[j]
      if nm.kind != ckIdent:
        result.oc = failOutcome(aweUnsupportedKind, $nm.kind)
        return
      result.names.add(stripGensymWire(nm.name))
      result.types.add(typeName)

func serializeFuncDefWire(buf: var seq[byte]; n: CanonNode): SerializeOutcome =
  ## Root node: the func def. Validates the subset func-def shape used by
  ## convertFuncDefCanon (name node, formal params, stmt-list body).
  if n.kind notin {ckProcDef, ckFuncDef}:
    return failOutcome(aweUnsupportedKind, $n.kind)
  writeTagAligned(buf, awFuncDef)
  if n.children.len < 4:
    return failOutcome(aweMalformed, $n.kind)
  let nameNode = n.children[0]
  var name = ""
  case nameNode.kind
  of ckIdent:
    name = stripGensymWire(nameNode.name)
  of ckPostfix:
    if nameNode.children.len > 1 and nameNode.children[1].kind == ckIdent:
      name = stripGensymWire(nameNode.children[1].name)
    else:
      return failOutcome(aweMalformed, $nameNode.kind)
  else:
    return failOutcome(aweUnsupportedKind, $nameNode.kind)
  writeStrAligned(buf, name)
  let fp = n.children[3]
  if fp.kind != ckFormalParams:
    return failOutcome(aweMalformed, $fp.kind)
  let (pnames, ptypes, poke) = wireParamNames(fp)
  if not poke.ok: return poke
  writeU64Aligned(buf, uint64(pnames.len))
  for i in 0 ..< pnames.len:
    writeStrAligned(buf, pnames[i])
    writeStrAligned(buf, ptypes[i])
  if n.children.len < 7:
    return failOutcome(aweMalformed, $n.kind)
  let body = n.children[6]
  if body.kind != ckStmtList:
    return failOutcome(aweUnsupportedKind, $body.kind)
  serializeStmtListWire(buf, body, 0)

func serializeAstWire*(root: CanonNode; moduleRoot: ptr CanonNode = nil): AstWireResult =
  ## Entry point: serialize a certified-subset function def to the wire form.
  ## Unsupported/malformed AST → ok=false with the failing kind recorded
  ## (fail-closed — the caller must not proceed with partial evidence).
  ## A module root enables declaration/import-aware Boolean scope admission;
  ## omitting it is deliberately refused for Boolean-style identifiers.
  result = AstWireResult(ok: false, bytes: @[], error: aweNone, kindName: "")
  let inequalityProblem = canonInequalityProblem(root)
  if inequalityProblem.len > 0:
    result.error = aweUnsupportedKind
    result.kindName = inequalityProblem
    return
  let divisionProblem = canonFloatDivisionProblem(root)
  if divisionProblem.len > 0:
    result.error = aweUnsupportedKind
    result.kindName = divisionProblem
    return
  var scopeProblem = ""
  if moduleRoot == nil:
    scopeProblem = canonBooleanScopeProblem(root, root, false)
  else:
    scopeProblem = canonBooleanScopeProblem(moduleRoot[], root, true)
  if scopeProblem.len > 0:
    result.error = aweUnsupportedKind
    result.kindName = scopeProblem
    return
  var buf: seq[byte] = @[]
  writeTagAligned(buf, awMagic)
  writeU64Aligned(buf, awVersion)
  let r = serializeFuncDefWire(buf, root)
  if not r.ok:
    result.error = r.error
    result.kindName = r.kind
    return
  result.ok = true
  result.bytes = buf

{.pop.}