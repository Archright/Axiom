## test_go_critical_overlay_anchors.nim — GO-critical lane data-anchor contract
##
## The lane overlays M's src/ onto B so the admission tests run the candidate's
## sources. B's config/integrity.nims merkle guard reads
## data/expected_merkle_root.txt from the B workspace; when a PR intentionally
## re-anchors a guarded file (DEBT#454 in #1083), M's src/ hashes to M's anchor
## while B still carries the old anchor, and the merge-group lane rejects a
## legitimate PR (DEBT#577, run 47815886752). The fix is part of the overlay
## composition: the candidate's merkle/invariant anchors must ride with src/.
##
## Both the pre-overlay derivation and the post-overlay equality belt derive
## the overlay digest from the same path list; a path added to only one side
## fails closed on drift. These assertions pin the anchor paths into both
## lists and pin the copy step that makes the anchors effective.

import std/[unittest, os, strutils]

const
  WorkflowRel = ".github/workflows/admission-check.yml"
  Anchors = ["data/expected_merkle_root.txt", "data/expected_invariant_hash.txt"]

proc repoRoot(): string =
  result = absolutePath(currentSourcePath())
  for _ in 0 ..< 3:
    result = result.parentDir()

proc stepBlocks(src: string, nameSubstring: string): seq[string] =
  let lines = src.splitLines()
  for start, line in lines:
    if not (line.startsWith("      - name:") and nameSubstring in line):
      continue
    var body = @[line]
    for i in start + 1 ..< lines.len:
      if lines[i].startsWith("      - "):
        break
      body.add(lines[i])
    result.add(body.join("\n"))

proc stepBlock(src: string, nameSubstring: string): string =
  let blocks = stepBlocks(src, nameSubstring)
  if blocks.len != 1:
    raise newException(ValueError,
      "step '" & nameSubstring & "' occurs " & $blocks.len & " time(s) in " &
      WorkflowRel & " — expected exactly one")
  blocks[0]

proc overlayArgs(stepBody: string): string =
  ## The `-- <paths>` argument text of the step's single OVERLAY_LIST command.
  let start = stepBody.find("-- ")
  if start < 0:
    return ""
  let endMarker = " | LC_ALL=C sort)"
  let finish = stepBody.find(endMarker, start)
  if finish < 0:
    return ""
  stepBody[start + "-- ".len ..< finish].strip

suite "GO-critical lane overlay — candidate data anchors":
  let src = readFile(repoRoot() / WorkflowRel)
  let candidateIdentity = stepBlock(src, "Candidate identity")
  let overlay = stepBlock(src, "Overlay M src")

  test "both OVERLAY_LIST derivations include the merkle and invariant anchors":
    for stepBody in [candidateIdentity, overlay]:
      let args = overlayArgs(stepBody)
      check args.len > 0
      for anchor in Anchors:
        check (" " & args & " ").contains(" " & anchor & " ")

  test "candidate-identity and overlay derive the same overlay manifest inputs":
    check overlayArgs(candidateIdentity) == overlayArgs(overlay)

  test "overlay copies the anchors from the candidate checkout into B":
    check overlay.contains(
      "for f in data/expected_merkle_root.txt data/expected_invariant_hash.txt; do")
    check overlay.contains("_candidate/$f")
    check overlay.contains("\"$GITHUB_WORKSPACE/$f\"")

  test "overlay identity log names the expanded composition":
    check src.contains(
      "(src + tests/golden + data anchors + ${{ matrix.tests }})")