import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}
# axiomIoBoundary

import std/algorithm
import std/os
import std/options
import std/json
import std/strutils
import std/tables
import core/types/asi_types
import core/utils/io_utils
import core/json/json_utils
import core/results
import core/telemetry/metrics
import verification/state_manager
import verification/proof_state_projection
import core/axiom_pragmas

## Atomic Write Proof State.
## Convenience wrapper: serialises a JsonNode and writes it atomically to path.
proc atomicWriteProofState*(path: string; content: string): bool {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Atomically writes proof-state JSON to disk. Returns true on success.
  ## Creates parent directory if it does not exist.
  let dir = parentDir(path)
  if dir.len > 0 and not dirExists(dir):
    try:
      discard existsOrCreateDir(dir)
    except CatchableError:
      discard  # axiom:best-effort(ioboundary catch)
  let res = atomicWriteText(path, content)
  res.isOk()

## Reconstruct Proof State From Certificates.
## Self-healing fallback: when ax_proof_state.json is missing or corrupt,
## scan the certificate directory and build a minimal valid state object.
## Evidence-only degraded projection (contract G2 / DEBT#429): the canonical
## authority for summary.verified is node outcomes (see
## verification/state_manager). This fallback deduplicates verified certificates
## per modulePath::functionName and marks the result as not VKD-eligible.

type
  ReconstructCounts = object
    verified: int
    pseudoVerified: int
    vacuous: int
    timeout: int
    counterExample: int

proc appendRejectedCertificateEntry(node: JsonNode; label: string;
                                    entries: JsonNode;
                                    counts: var ReconstructCounts): int =
  let modulePath = node.getOrDefault("modulePath").getStr("")
  let functionName = node.getOrDefault("functionName").getStr("")
  let status = node.getOrDefault("status").getStr("")
  let reason = node.getOrDefault("reason").getStr("").toLowerAscii()
  var projectedStatus = ""
  if status == "certPseudoVerified":
    inc counts.pseudoVerified
    projectedStatus = "pseudo_verified"
  elif status == "certRed" or status == "red" or status == "failed":
    if reason.contains("counter"):
      inc counts.counterExample
      projectedStatus = "counter_example_found"
    elif reason.contains("vacuous"):
      inc counts.vacuous
      projectedStatus = "vacuous_contradiction"
    elif reason.contains("timeout"):
      inc counts.timeout
      projectedStatus = "timed_out"
  if projectedStatus.len == 0:
    return 0
  entries.add(%*{
    "nodeId": label,
    "modulePath": modulePath,
    "functionName": functionName,
    "status": projectedStatus,
    "attempted": true,
    "attemptCount": 0
  })
  result = 1

proc collectCertificateEntries(paths: seq[string]; entries: JsonNode;
                               counts: var ReconstructCounts): int {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  var seenVerified = initTable[string, bool]()
  for path in paths:
    let contentRes = readFileOpt(path)
    if contentRes.isErr: continue
    let parsedOpt = parseJsonOpt(contentRes.get())
    if parsedOpt.isNone: continue
    let node = parsedOpt.get()
    if node.kind != JObject: continue
    let modulePath = node.getOrDefault("modulePath").getStr("")
    let functionName = node.getOrDefault("functionName").getStr("")
    if modulePath.len == 0 or functionName.len == 0: continue
    let label = modulePath & "::" & functionName
    if appendRejectedCertificateEntry(node, label, entries, counts) != 0: continue
    let status = node.getOrDefault("status").getStr("")
    let solverMeta = node.getOrDefault("solverMeta")
    let leanVerified = (not solverMeta.isNil and solverMeta.kind == JObject and
                        solverMeta.getOrDefault("leanCompilerVerified").getBool(false))
    let verifiedClass = status == "certGreen" or status == "certVerifiedAxiom" or
                        status == "certLeanVerified" or status == "certDualVerified"
    if not (verifiedClass and leanVerified): continue
    if seenVerified.hasKey(label): continue
    seenVerified[label] = true
    inc counts.verified
    entries.add(%*{
      "nodeId": label,
      "modulePath": modulePath,
      "functionName": functionName,
      "status": certificateStatusToProofStateStatus(status),
      "attempted": true,
      "attemptCount": 0
    })
  result = entries.len

proc reconstructProofStateFromCertificates*(certDir: string; totalSourceFunctions: int): JsonNode {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect], axiomDebt: "DEBT#429".} =
  ## Scans ``certDir/*.json`` and counts genuine lean-verified certificates.
  ## Evidence-only and degraded: deduplicated per modulePath::functionName.
  var counts: ReconstructCounts
  var entries = newJArray()
  var paths: seq[string] = @[]
  try:
    for path in walkPattern(joinPath(certDir, "*.json")):
      paths.add(path)
    paths.sort()
    discard collectCertificateEntries(paths, entries, counts)
  except CatchableError:
    discard  # axiom:best-effort(ioboundary catch)
  let effectiveTotal = max(totalSourceFunctions, 1)
  let asiRatio = initAsiRatio(counts.verified.float / effectiveTotal.float).get(defaultAsiRatio())
  let asiVal = asString(metrics.exportAsiFixed4(asiRatio))
  %*{
    "summary": {
      "totalNodes": entries.len,
      "attemptedNodes": entries.len,
      "verified": counts.verified,
      "counterExamples": counts.counterExample,
      "vacuousContradictions": counts.vacuous,
      "timedOut": counts.timeout,
      "failedCount": 0,
      "unverifiable": 0,
      "pseudoVerified": counts.pseudoVerified,
      "certifiedExempt": 0,
      "unattempted": 0,
      "engineAsiFixed4": asiVal,
      "totalSourceFunctions": totalSourceFunctions
    },
    "entries": entries,
    "reconstructedFromCertificates": true,
    "verifiedProjection": evidenceOnlyProjection,
    "vkdEligible": false
  }

{.pop.}
