import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}

## CST schema — public re-export hub plus FilePath/parse result declarations.
##
## The low-cohesion declaration groups are split across cohesive modules so
## each module stays within the architecture LCOM threshold. Importing
## `core/schema/cst_schema` or `core/schema` preserves the original public API.

import core/schema/cst_span
export cst_span

import core/schema/cst_node
export cst_node

import core/schema/cst_syntax_stats
export cst_syntax_stats

# ── Distinct Types (Semantic Safety) ─────────────────────────────────────────

type
  FilePath* = distinct string
    ## Semantic wrapper for file system paths.
    ## Prevents accidental confusion with raw strings.

func `$`*(p: FilePath): string {.raises: [].} =
  string(p)

func `==`*(a, b: FilePath): bool {.raises: [].} =
  string(a) == string(b)

func initFilePath*(s: string): FilePath {.raises: [].} =
  ## Construct a FilePath from a raw string.
  let raw: string = s
  FilePath(raw)

type
  ParseError* = object
    ## A single parse error record with source location.
    line*: uint32
    column*: uint32
    byteOffset*: uint32
    message*: string

  ParsedFile* = object
    ## Result of parsing a source file into a CST.
    path*: FilePath
    source*: string
    cst*: ConcreteCstNode
    parseMs*: float64
    errorCount*: int
    errors*: seq[ParseError]

func initParsedFile*(path: FilePath, source: string): ParsedFile {.raises: [].} =
  ParsedFile(path: path, source: source)

{.pop.}
