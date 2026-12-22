import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}
import std/sequtils
import std/strutils
import core/trusted/axiom_ir
import core/logic/smt_logic

type
  ResolvedSort* = object
    sortString*: string    ## e.g. "(_ BitVec 64)", "Bool", "(Array (_ BitVec 64) (_ BitVec 64))"
    logic*: SmtLogic       ## e.g. slQfBv, slQfAufbv
    isInt*: bool           ## True if using Int sort for Spacer compatibility

func resolveSort*(typ: IRType): ResolvedSort {.raises: [].} =
  ## Map an IRType to its SMT sort string and logic.
  case typ.kind
  of irtBitVec64, irtEnum, irtVariant:
    ResolvedSort(sortString: "(_ BitVec 64)", logic: slQfBv, isInt: false)
  of irtBool:
    ResolvedSort(sortString: "Bool", logic: slQfBv, isInt: false)
  of irtList:
    let elemSort = resolveSort(typ.elemType)
    ResolvedSort(sortString: "(Array " & elemSort.sortString & " " & elemSort.sortString & ")",
                 logic: slQfAufbv, isInt: false)
  of irtString:
    ResolvedSort(sortString: "(_ BitVec 64)", logic: slQfBv, isInt: false)

func toIntSort*(bvExpr: string): string {.raises: [].} =
  ## Convert a BV64 expression to Int by wrapping in bv2int.
  ## For non-negative values (kernel for-loop domain), BV64 and Int coincide.
  "(bv2int " & bvExpr & ")"

func toBvSort*(intExpr: string): string {.raises: [].} =
  ## Convert an Int expression back to BV64.
  "(int2bv " & intExpr & ")"

func buildStateRelation*(loopVars: seq[string]; resolvedSorts: seq[ResolvedSort]): string {.raises: [].} =
  ## Build (declare-rel state (sort0 sort1 ... sortn)).
  let sorts = resolvedSorts.mapIt(it.sortString).join(" ")
  "(declare-rel state (" & sorts & "))"

type
  ChcSortKind* = enum
    cskInt       ## Int (for Spacer induction)
    cskBv64      ## (_ BitVec 64)
    cskArrayInt  ## (Array Int Int) for seq[int]

func toChcSortStr*(kind: ChcSortKind): string {.raises: [].} =
  case kind
  of cskInt: "Int"
  of cskBv64: "(_ BitVec 64)"
  of cskArrayInt: "(Array Int Int)"

func mapIrTypeToChcSort*(ty: IRType; useIntSort: bool): ChcSortKind {.raises: [].} =
  case ty.kind
  of irtBitVec64, irtEnum, irtVariant, irtString:
    if useIntSort: cskInt else: cskBv64
  of irtBool:
    cskBv64
  of irtList:
    cskArrayInt


# ---- Typed SMT expressions (moved from smt_sort.nim) ----

type
  BoolSort* = object
    ## Phantom type: SMT Bool sort

  Bv64Sort* = object
    ## Phantom type: SMT (_ BitVec 64) sort

  SmtExpr*[T] = object
    ## Compile-time sort-tracked SMT expression wrapper.
    ## T is a phantom type parameter - the compiler enforces sort consistency.
    raw*: string

# -- Constructors ---------------------------------------------

func boolLit*(val: bool): SmtExpr[BoolSort] {.inline.} =
  ## Create a boolean literal.
  SmtExpr[BoolSort](raw: if val: "true" else: "false")

func smtAnd*(a, b: SmtExpr[BoolSort]): SmtExpr[BoolSort] {.inline.} =
  ## (and Bool Bool) -> Bool
  SmtExpr[BoolSort](raw: "(and " & a.raw & " " & b.raw & ")")

func smtOr*(a, b: SmtExpr[BoolSort]): SmtExpr[BoolSort] {.inline.} =
  ## (or Bool Bool) -> Bool
  SmtExpr[BoolSort](raw: "(or " & a.raw & " " & b.raw & ")")

func smtNot*(a: SmtExpr[BoolSort]): SmtExpr[BoolSort] {.inline.} =
  ## (not Bool) -> Bool
  SmtExpr[BoolSort](raw: "(not " & a.raw & ")")

func smtImplies*(a, b: SmtExpr[BoolSort]): SmtExpr[BoolSort] {.inline.} =
  ## (=> Bool Bool) -> Bool
  SmtExpr[BoolSort](raw: "(=> " & a.raw & " " & b.raw & ")")

func smtConjunction*(exprs: openArray[SmtExpr[BoolSort]]): SmtExpr[BoolSort] =
  ## Build (and e1 e2 ... en) from an array. Returns boolLit(true) if empty.
  if exprs.len == 0:
    return boolLit(true)
  if exprs.len == 1:
    return exprs[0]
  var parts: seq[string] = @[]
  for e in exprs:
    parts.add(e.raw)
  SmtExpr[BoolSort](raw: "(and " & parts.join(" ") & ")")

func smtDisjunction*(exprs: openArray[SmtExpr[BoolSort]]): SmtExpr[BoolSort] =
  ## Build (or e1 e2 ... en) from an array. Returns boolLit(false) if empty.
  if exprs.len == 0:
    return boolLit(false)
  if exprs.len == 1:
    return exprs[0]
  var parts: seq[string] = @[]
  for e in exprs:
    parts.add(e.raw)
  SmtExpr[BoolSort](raw: "(or " & parts.join(" ") & ")")

# -- Comparison operators: Bv64 -> Bool ------------------------

func smtBvEq*(a, b: SmtExpr[Bv64Sort]): SmtExpr[BoolSort] {.inline.} =
  ## (= Bv64 Bv64) -> Bool
  SmtExpr[BoolSort](raw: "(= " & a.raw & " " & b.raw & ")")

func smtBvDistinct*(a, b: SmtExpr[Bv64Sort]): SmtExpr[BoolSort] {.inline.} =
  ## (distinct Bv64 Bv64) -> Bool
  SmtExpr[BoolSort](raw: "(distinct " & a.raw & " " & b.raw & ")")

func smtBvLt*(a, b: SmtExpr[Bv64Sort]): SmtExpr[BoolSort] {.inline.} =
  ## (bvslt Bv64 Bv64) -> Bool - signed less-than
  SmtExpr[BoolSort](raw: "(bvslt " & a.raw & " " & b.raw & ")")

func smtBvLe*(a, b: SmtExpr[Bv64Sort]): SmtExpr[BoolSort] {.inline.} =
  ## (bvsle Bv64 Bv64) -> Bool - signed less-or-equal
  SmtExpr[BoolSort](raw: "(bvsle " & a.raw & " " & b.raw & ")")

func smtBvGt*(a, b: SmtExpr[Bv64Sort]): SmtExpr[BoolSort] {.inline.} =
  ## (bvsgt Bv64 Bv64) -> Bool - signed greater-than
  SmtExpr[BoolSort](raw: "(bvsgt " & a.raw & " " & b.raw & ")")

func smtBvGe*(a, b: SmtExpr[Bv64Sort]): SmtExpr[BoolSort] {.inline.} =
  ## (bvsge Bv64 Bv64) -> Bool - signed greater-or-equal
  SmtExpr[BoolSort](raw: "(bvsge " & a.raw & " " & b.raw & ")")

# -- Bitvector arithmetic: Bv64 -> Bv64 ------------------------

{.pop.}
