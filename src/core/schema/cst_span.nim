import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}
import core/types/results
import std/json

## CstSpan — byte-offset range within source text.

type
  CstSpan* = object
    ## Byte-offset range within source text: [start, endPos).
    start*: uint32
    endPos*: uint32

func toJson*(s: CstSpan): JsonNode {.raises: [].} =
  result = newJObject()
  result["start"] = newJInt(s.start.int)
  result["endPos"] = newJInt(s.endPos.int)

func fromJson*(node: JsonNode, _: typedesc[CstSpan]): Result[CstSpan, string] {.
  raises: [].} =
  try:
    ok(CstSpan(
      start: node["start"].getInt().uint32,
      endPos: node["endPos"].getInt().uint32
    ))
  except CatchableError as e:
    err("CstSpan deserialization failed: " & e.msg)

func initCstSpan*(start, endPos: uint32): CstSpan {.raises: [].} =
  CstSpan(start: start, endPos: endPos)

{.pop.}
