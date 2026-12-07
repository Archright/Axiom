## Unit tests for proof_dependency_closure.nim.
##
## The contract is docs/spec/proof_dependency_closure.md. These tests are
## local-only: no CI wiring is added by the closure prerequisite.

import std/[algorithm, unittest]
import core/types/results
import core/proof/proof_dependency_closure

const
  PropId = "prop:serde_json.value.as_bool"
  DocId = "doc:serde_json.value@sha256:contract"

func validSurrogate(): SurrogateContract =
  SurrogateContract(
    modelId: "lean:String",
    trustAssumptions: @["library-model-identity"],
    justification: "The proposition cannot depend on the model interior.",
    scopePropositionId: PropId,
    claimsGeneralCorrectness: false)

func proposition(roots: seq[string] = @["fn:value.as_bool"]): PropositionIdentity =
  PropositionIdentity(
    propositionId: PropId,
    documentIdentity: DocId,
    roots: roots)

func callEdge(fromId, toId: string): ClosureEdge =
  ClosureEdge(fromId: fromId, toId: toId, kind: cekCall)

func typeEdge(fromId, toId: string): ClosureEdge =
  ClosureEdge(fromId: fromId, toId: toId, kind: cekType)

func structuredFunction(id: string): ClosureNode =
  ClosureNode(id: id, kind: cnkFunction, body: cbkStructured)

func structuredType(id: string): ClosureNode =
  ClosureNode(id: id, kind: cnkType, body: cbkStructured)

func opaqueType(id: string; hasSurrogate = true;
    surrogate = validSurrogate()): ClosureNode =
  ClosureNode(
    id: id,
    kind: cnkOpaque,
    body: cbkOpaque,
    surrogate: surrogate,
    hasSurrogate: hasSurrogate)

func baseArtifact(): ExtractionArtifact =
  pinArtifact(ExtractionArtifact(
    nodes: @[
      structuredFunction("fn:value.as_bool"),
      structuredFunction("fn:value.payload"),
      structuredType("ty:value.Value"),
      opaqueType("ty:alloc.String"),
      structuredFunction("fn:unrelated"),
      structuredType("ty:unrelated.Type"),
      ClosureNode(
        id: "fn:capability.expanded",
        kind: cnkFunction,
        body: cbkStructured,
        capabilityOnly: true)
    ],
    edges: @[
      callEdge("fn:value.as_bool", "fn:value.payload"),
      typeEdge("fn:value.as_bool", "ty:value.Value"),
      typeEdge("fn:value.payload", "ty:value.Value"),
      typeEdge("fn:value.payload", "ty:alloc.String")
    ]))

const ExpectedMembers = @[
  "fn:value.as_bool",
  "fn:value.payload",
  "ty:alloc.String",
  "ty:value.Value"
]

func groundFor(closure: ClosureResult; nodeId: string): ClosureGround =
  for ground in closure.grounds:
    if ground.nodeId == nodeId:
      return ground
  ClosureGround(nodeId: nodeId)

suite "proof dependency closure — determinism and exact membership":
  test "same proposition and artifact identity produce the same closure":
    let artifact = baseArtifact()
    let first = computeClosure(proposition(), artifact)
    let second = computeClosure(proposition(), artifact)
    check first.isOk()
    check second.isOk()
    check first.get().members == second.get().members
    check first.get().grounds == second.get().grounds
    check first.get().closureDigest == second.get().closureDigest

  test "node and edge input order does not change the closure":
    let base = baseArtifact()
    var nodes = base.nodes
    nodes.reverse()
    var edges = base.edges
    edges.reverse()
    let reordered = pinArtifact(ExtractionArtifact(nodes: nodes, edges: edges))
    check reordered.artifactIdentity == base.artifactIdentity

    let first = computeClosure(proposition(), base)
    let second = computeClosure(proposition(), reordered)
    check first.isOk()
    check second.isOk()
    check first.get().members == second.get().members
    check first.get().grounds == second.get().grounds
    check first.get().closureDigest == second.get().closureDigest

  test "closure contains only proposition-reachable members":
    let closure = computeClosure(proposition(), baseArtifact())
    check closure.isOk()
    check closure.get().members == ExpectedMembers
    check "fn:unrelated" notin closure.get().members
    check "ty:unrelated.Type" notin closure.get().members
    check "fn:capability.expanded" notin closure.get().members

  test "every node has exactly one inclusion or exclusion ground":
    let artifact = baseArtifact()
    let closure = computeClosure(proposition(), artifact)
    check closure.isOk()
    check closure.get().grounds.len == artifact.nodes.len

    var seen: seq[string] = @[]
    for ground in closure.get().grounds:
      check ground.nodeId notin seen
      seen.add(ground.nodeId)
      if ground.included:
        check ground.kind in {cgkRoot, cgkDependencyPath}
        check ground.path.len > 0
        check ground.path[0] == "fn:value.as_bool"
        check ground.path[^1] == ground.nodeId
      else:
        check ground.kind == cgkNotReachable
        check ground.path.len == 0
        check ground.nodeId notin closure.get().members

  test "inclusion grounds carry a root-to-member path":
    let closure = computeClosure(proposition(), baseArtifact())
    check closure.isOk()
    let payload = groundFor(closure.get(), "fn:value.payload")
    check payload.included
    check payload.path == @["fn:value.as_bool", "fn:value.payload"]
    let stringType = groundFor(closure.get(), "ty:alloc.String")
    check stringType.included
    check stringType.path == @[
      "fn:value.as_bool", "fn:value.payload", "ty:alloc.String"]

suite "proof dependency closure — cycles and opaque handling":
  test "cycles terminate and do not change membership":
    let artifact = baseArtifact()
    var edges = artifact.edges
    edges.add(callEdge("fn:value.payload", "fn:value.as_bool"))
    let cyclic = pinArtifact(ExtractionArtifact(nodes: artifact.nodes, edges: edges))
    let closure = computeClosure(proposition(), cyclic)
    check closure.isOk()
    check closure.get().members == ExpectedMembers

  test "opaque member with a proposition-scoped surrogate is accepted":
    let closure = computeClosure(proposition(), baseArtifact())
    check closure.isOk()
    let stringType = groundFor(closure.get(), "ty:alloc.String")
    check stringType.included

suite "proof dependency closure — fail-closed F1 through F5":
  test "F1 missing root is rejected":
    let result = computeClosure(proposition(@["fn:missing"]), baseArtifact())
    check result.isErr()
    check result.error == ceMissingOrUncertainDependency

  test "F1 missing edge endpoint is rejected":
    let artifact = baseArtifact()
    var edges = artifact.edges
    edges.add(callEdge("fn:value.as_bool", "fn:missing"))
    let broken = pinArtifact(ExtractionArtifact(nodes: artifact.nodes, edges: edges))
    let result = computeClosure(proposition(), broken)
    check result.isErr()
    check result.error == ceMissingOrUncertainDependency

  test "F1 duplicate node identity is uncertain and rejected":
    let artifact = baseArtifact()
    var nodes = artifact.nodes
    nodes.add(structuredFunction("fn:value.as_bool"))
    let ambiguous = pinArtifact(ExtractionArtifact(nodes: nodes, edges: artifact.edges))
    let result = computeClosure(proposition(), ambiguous)
    check result.isErr()
    check result.error == ceMissingOrUncertainDependency

  test "F2 opaque member without a surrogate contract is rejected":
    let artifact = baseArtifact()
    var nodes = artifact.nodes
    for node in nodes.mitems:
      if node.id == "ty:alloc.String":
        node.hasSurrogate = false
    let missing = pinArtifact(ExtractionArtifact(nodes: nodes, edges: artifact.edges))
    let result = computeClosure(proposition(), missing)
    check result.isErr()
    check result.error == ceMissingSurrogateContract

  test "F2 surrogate without model identity is rejected":
    let artifact = baseArtifact()
    var nodes = artifact.nodes
    for node in nodes.mitems:
      if node.id == "ty:alloc.String":
        node.surrogate.modelId = ""
    let missing = pinArtifact(ExtractionArtifact(nodes: nodes, edges: artifact.edges))
    let result = computeClosure(proposition(), missing)
    check result.isErr()
    check result.error == ceMissingSurrogateContract

  test "F2 surrogate without justification is rejected":
    let artifact = baseArtifact()
    var nodes = artifact.nodes
    for node in nodes.mitems:
      if node.id == "ty:alloc.String":
        node.surrogate.justification = ""
    let missing = pinArtifact(ExtractionArtifact(nodes: nodes, edges: artifact.edges))
    let result = computeClosure(proposition(), missing)
    check result.isErr()
    check result.error == ceMissingSurrogateContract

  test "F2 surrogate without proposition scope is rejected":
    let artifact = baseArtifact()
    var nodes = artifact.nodes
    for node in nodes.mitems:
      if node.id == "ty:alloc.String":
        node.surrogate.scopePropositionId = ""
    let missing = pinArtifact(ExtractionArtifact(nodes: nodes, edges: artifact.edges))
    let result = computeClosure(proposition(), missing)
    check result.isErr()
    check result.error == ceMissingSurrogateContract

  test "F3 general-correctness overclaim is rejected":
    let artifact = baseArtifact()
    var nodes = artifact.nodes
    for node in nodes.mitems:
      if node.id == "ty:alloc.String":
        node.surrogate.claimsGeneralCorrectness = true
    let overclaimed = pinArtifact(
      ExtractionArtifact(nodes: nodes, edges: artifact.edges))
    let result = computeClosure(proposition(), overclaimed)
    check result.isErr()
    check result.error == ceHandModelOverclaim

  test "F3 surrogate outside the proposition scope is rejected":
    let artifact = baseArtifact()
    var nodes = artifact.nodes
    for node in nodes.mitems:
      if node.id == "ty:alloc.String":
        node.surrogate.scopePropositionId = "prop:other"
    let outOfScope = pinArtifact(
      ExtractionArtifact(nodes: nodes, edges: artifact.edges))
    let result = computeClosure(proposition(), outOfScope)
    check result.isErr()
    check result.error == ceHandModelOverclaim

  test "F4 stale artifact identity is rejected":
    var artifact = baseArtifact()
    artifact.artifactIdentity = "00"
    let result = computeClosure(proposition(), artifact)
    check result.isErr()
    check result.error == ceStaleOrUnverifiableEvidence

  test "F4 recorded closure mismatch is rejected":
    let artifact = baseArtifact()
    let closure = computeClosure(proposition(), artifact)
    check closure.isOk()
    var forged = closure.get()
    forged.members.add("fn:unrelated")
    let verified = verifyClosure(proposition(), artifact, forged)
    check verified.isErr()
    check verified.error == ceStaleOrUnverifiableEvidence

  test "F5 reachable capability-only node is rejected":
    let artifact = baseArtifact()
    var edges = artifact.edges
    edges.add(callEdge("fn:value.as_bool", "fn:capability.expanded"))
    let expanded = pinArtifact(ExtractionArtifact(nodes: artifact.nodes, edges: edges))
    let result = computeClosure(proposition(), expanded)
    check result.isErr()
    check result.error == ceExtractorCapabilityExpansion

  test "F5 unreachable extraction expansion does not enlarge the closure":
    let artifact = baseArtifact()
    var nodes = artifact.nodes
    nodes.add(structuredFunction("fn:extractor.only"))
    nodes.add(structuredType("ty:extractor.only"))
    let expanded = pinArtifact(ExtractionArtifact(nodes: nodes, edges: artifact.edges))
    let result = computeClosure(proposition(), expanded)
    check result.isOk()
    check result.get().members == ExpectedMembers
    check "fn:extractor.only" notin result.get().members
    check "ty:extractor.only" notin result.get().members

suite "proof dependency closure — verifier":
  test "verifier accepts a recorded closure that recomputes exactly":
    let artifact = baseArtifact()
    let closure = computeClosure(proposition(), artifact)
    check closure.isOk()
    let verified = verifyClosure(proposition(), artifact, closure.get())
    check verified.isOk()
    check verified.get().closureDigest == closure.get().closureDigest

  test "verifier rejects a stale recorded closure digest":
    let artifact = baseArtifact()
    let closure = computeClosure(proposition(), artifact)
    check closure.isOk()
    var forged = closure.get()
    forged.closureDigest = "00"
    let verified = verifyClosure(proposition(), artifact, forged)
    check verified.isErr()
    check verified.error == ceStaleOrUnverifiableEvidence
