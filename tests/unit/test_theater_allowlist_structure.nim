## tests/unit/test_theater_allowlist_structure.nim
##
## Runtime validation of `tools/ci/nim_theater_allowlist.json` structure.
## Ensures the allowlist conforms to the scanner contract defined in
## `tools/ci/check_nim_theater.nim` and AGENTS.md §0.9.

import std/[unittest, json, os, strutils]

const AllowlistJson* = staticRead("tools/ci/nim_theater_allowlist.json")

let allowlist = parseJson(AllowlistJson)

# ═══════════════════════════════════════════════════════════════════════
# Test Suite
# ═══════════════════════════════════════════════════════════════════════

suite "theater allowlist structure":

  test "allowlist is not empty":
    check allowlist.len > 0

  test "no blanket entries — all line values are positive":
    for entry in allowlist:
      check entry["line"].getInt() > 0

  test "every entry has required fields: file, line, rule, reason":
    for entry in allowlist:
      check entry.hasKey("file")
      check entry.hasKey("line")
      check entry.hasKey("rule")
      check entry.hasKey("reason")

  test "every entry carries a canonical symbol anchor":
    # Canonical anchor contract (docs/spec/theater_allowlist_stability.md):
    # identity = file + symbol + rule; line is derived evidence only.
    for entry in allowlist:
      check entry.hasKey("symbol")
      check entry["symbol"].getStr().len > 0

  test "all rule values are within the whitelist S1..S5":
    let validRules = @["S1", "S2", "S3", "S4", "S5"]
    for entry in allowlist:
      let rule = entry["rule"].getStr()
      check rule in validRules

  test "all line values are integers (not null, not string, not float)":
    for entry in allowlist:
      check entry["line"].kind == JInt

  test "all file values are non-empty strings":
    for entry in allowlist:
      let f = entry["file"].getStr()
      check f.len > 0

  test "all reason values are non-empty strings":
    for entry in allowlist:
      let r = entry["reason"].getStr()
      check r.len > 0

  test "total entry count matches expected (138 after 57ecfa81 purge)":
    # cf648b2f8 grew the committed allowlist 139 -> 166 without updating this
    # expectation; 57ecfa81 then purged the debt-toolchain entries to 138.
    # The count now tracks the committed allowlist on disk.
    check allowlist.len == 138

# ═══════════════════════════════════════════════════════════════════════
# DEBT#483 — the quality gate must stay on the blocking static lane and
# must not regress to the clean-checkout diff scan that silently skipped.
# ═══════════════════════════════════════════════════════════════════════

func makefileVarTokens(text, name: string): seq[string] =
  let lines = text.splitLines()
  var i = 0
  while i < lines.len:
    let line = lines[i]
    if line.startsWith(name) and
       (line.len == name.len or line[name.len] in {' ', '\t'}):
      var logical = line
      while logical.strip().endsWith("\\") and i + 1 < lines.len:
        logical = logical.strip()[0 .. ^2] & " "
        inc i
        logical.add(lines[i].strip())
      let sep = logical.find(":=")
      if sep >= 0:
        result = logical[sep + 2 .. ^1].splitWhitespace()
      return
    inc i

func makefileTargetRecipe(text, target: string): string =
  let lines = text.splitLines()
  var i = 0
  while i < lines.len:
    if lines[i].startsWith(target & ":"):
      inc i
      while i < lines.len and lines[i].startsWith("\t"):
        result.add(lines[i])
        result.add("\n")
        inc i
      return
    inc i

suite "quality gate blocking path (DEBT#483)":
  let root = currentSourcePath().parentDir().parentDir().parentDir()
  let makefile = readFile(root / "Makefile")
  let recipe = makefileTargetRecipe(makefile, "check-quality-gate")

  test "check-quality-gate is a member of GATES_STATIC":
    check "check-quality-gate" in makefileVarTokens(makefile, "GATES_STATIC")

  test "check-quality-gate runs the full-tree scan, not the diff skip":
    check recipe.contains("bin/quality_gate_runner --full-tree")
    check "--files" notin recipe
    check "git diff HEAD" notin recipe

  test "audit depends on check-quality-gate":
    var auditTokens: seq[string] = @[]
    for line in makefile.splitLines():
      if line.startsWith("audit:"):
        auditTokens = line.splitWhitespace()
        break
    check "check-quality-gate" in auditTokens

  test "canonical baseline does not reference missing source files":
    let baseline = parseJson(readFile(root / "data" / "quality_gate_baseline.json"))
    check baseline.hasKey("counts")
    for key in baseline["counts"].keys:
      let sourcePath = key.split("::")[0]
      check fileExists(root / sourcePath)
