import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}

## Deterministic proof dependency closure — implementation of
## docs/spec/proof_dependency_closure.md.
##
## The proposition is the only starting point. The extraction artifact is
## pinned by `artifactIdentity`; every member must have a proposition-rooted
## inclusion path, and every non-member must have an explicit unreachable
## exclusion ground. F1 through F5 fail closed. No extractor coverage expands
## the closure.

import std/[algorithm, options, sets, tables]
import core/crypto/hash_kernel
import core/trusted/axiom_pragmas_lite
import core/types/results

type
  ClosureNodeKind* = enum
    cnkFunction
    cnkType
    cnkOpaque
    cnkExternal

  ClosureBodyKind* = enum
    cbkStructured
    cbkOpaque
    cbkExternal

  ClosureEdgeKind* = enum
    cekCall
    cekType

  SurrogateContract* = object
    modelId*: string
    trustAssumptions*: seq[string]
    justification*: string
    scopePropositionId*: string
    claimsGeneralCorrectness*: bool

  ClosureNode* = object
    id*: string
    kind*: ClosureNodeKind
    body*: ClosureBodyKind
    surrogate*: SurrogateContract
    hasSurrogate*: bool
    capabilityOnly*: bool

  ClosureEdge* = object
    fromId*: string
    toId*: string
    kind*: ClosureEdgeKind

  ExtractionArtifact* = object
    artifactIdentity*: string
    nodes*: seq[ClosureNode]
    edges*: seq[ClosureEdge]

  PropositionIdentity* = object
    propositionId*: string
    documentIdentity*: string
    roots*: seq[string]

  ClosureError* = enum
    ceMissingOrUncertainDependency      ## F1
    ceMissingSurrogateContract          ## F2
    ceHandModelOverclaim                ## F3
    ceStaleOrUnverifiableEvidence       ## F4
    ceExtractorCapabilityExpansion      ## F5

  ClosureGroundKind* = enum
    cgkRoot
    cgkDependencyPath
    cgkNotReachable

  ClosureGround* = object
    nodeId*: string
    included*: bool
    kind*: ClosureGroundKind
    path*: seq[string]

  ClosureResult* = object
    propositionId*: string
    artifactIdentity*: string
    members*: seq[string]
    grounds*: seq[ClosureGround]
    closureDigest*: string

  ClosureParts = object
    members: seq[string]
    grounds: seq[ClosureGround]

  Reachability = object
    visited: HashSet[string]
    parent: Table[string, string]

func cmpNode(a, b: ClosureNode): int {.raises: [].} =
  cmp(a.id, b.id)

func cmpEdge(a, b: ClosureEdge): int {.raises: [].} =
  result = cmp(a.fromId, b.fromId)
  if result == 0:
    result = cmp($a.kind, $b.kind)
  if result == 0:
    result = cmp(a.toId, b.toId)

func cmpGround(a, b: ClosureGround): int {.raises: [].} =
  cmp(a.nodeId, b.nodeId)

func addField(buf: var string; value: string) {.raises: [].} =
  buf.add($value.len)
  buf.add(':')
  buf.add(value)

func addCount(buf: var string; value: int) {.raises: [].} =
  addField(buf, $value)

func encodeNode(node: ClosureNode): string {.raises: [].} =
  var assumptions = node.surrogate.trustAssumptions
  assumptions.sort()
  result.add("N")
  addField(result, node.id)
  addField(result, $node.kind)
  addField(result, $node.body)
  addField(result, $node.hasSurrogate)
  addField(result, node.surrogate.modelId)
  addField(result, node.surrogate.justification)
  addField(result, node.surrogate.scopePropositionId)
  addField(result, $node.surrogate.claimsGeneralCorrectness)
  addField(result, $node.capabilityOnly)
  addCount(result, assumptions.len)
  for assumption in assumptions:
    addField(result, assumption)

func encodeEdge(edge: ClosureEdge): string {.raises: [].} =
  result.add("E")
  addField(result, edge.fromId)
  addField(result, $edge.kind)
  addField(result, edge.toId)

func artifactContentDigest*(artifact: ExtractionArtifact): string {.raises: [].} =
  ## Canonical digest of the artifact contents. `artifactIdentity` itself is
  ## excluded so this function can produce the pinned identity.
  var nodes = artifact.nodes
  nodes.sort(cmpNode)
  var edges = artifact.edges
  edges.sort(cmpEdge)

  var canonical = "AXIOM-PROOF-CLOSURE-ARTIFACT-V1"
  addCount(canonical, nodes.len)
  for node in nodes:
    addField(canonical, encodeNode(node))
  addCount(canonical, edges.len)
  for edge in edges:
    addField(canonical, encodeEdge(edge))
  sha256Hex(canonical)

func pinArtifact*(artifact: ExtractionArtifact): ExtractionArtifact {.raises: [].} =
  result = artifact
  result.artifactIdentity = artifactContentDigest(artifact)

func pathTo(nodeId: string; parent: Table[string, string]): seq[string] {.raises: [].} =
  var current = nodeId
  while current.len > 0:
    result.add(current)
    current = parent.getOrDefault(current, "")
  result.reverse()

func canonicalRoots(roots: seq[string]): seq[string] {.raises: [].} =
  var sorted = roots
  sorted.sort()
  for root in sorted:
    if result.len == 0 or result[^1] != root:
      result.add(root)

func surrogateContractMissing(node: ClosureNode): bool {.raises: [], axiomDecision.} =
  not node.hasSurrogate or
    node.surrogate.modelId.len == 0 or
    node.surrogate.justification.len == 0 or
    node.surrogate.scopePropositionId.len == 0

func surrogateOverclaim(node: ClosureNode; propositionId: string): bool {.raises: [], axiomDecision.} =
  node.surrogate.scopePropositionId != propositionId or
    node.surrogate.claimsGeneralCorrectness

func closureInputError(
    proposition: PropositionIdentity;
    artifact: ExtractionArtifact
): Option[ClosureError] {.raises: [], axiomDecision.} =
  if proposition.propositionId.len == 0 or
      proposition.documentIdentity.len == 0 or proposition.roots.len == 0:
    return some(ceMissingOrUncertainDependency)

  let computedIdentity = artifactContentDigest(artifact)
  if artifact.artifactIdentity.len == 0 or
      artifact.artifactIdentity != computedIdentity:
    return some(ceStaleOrUnverifiableEvidence)

  var nodeIndex = initTable[string, int]()
  for index, node in artifact.nodes:
    if node.id.len == 0 or nodeIndex.hasKey(node.id):
      return some(ceMissingOrUncertainDependency)
    nodeIndex[node.id] = index

  for edge in artifact.edges:
    if not nodeIndex.hasKey(edge.fromId) or not nodeIndex.hasKey(edge.toId):
      return some(ceMissingOrUncertainDependency)

  for root in canonicalRoots(proposition.roots):
    if not nodeIndex.hasKey(root):
      return some(ceMissingOrUncertainDependency)
  none(ClosureError)

func buildAdjacency(edges: seq[ClosureEdge]): Table[string, seq[string]] {.raises: [].} =
  var sortedEdges = edges
  sortedEdges.sort(cmpEdge)
  for edge in sortedEdges:
    var targets = result.getOrDefault(edge.fromId, @[])
    targets.add(edge.toId)
    result[edge.fromId] = targets

func reachableNodes(
    roots: seq[string];
    adjacency: Table[string, seq[string]]
): Reachability {.raises: [].} =
  var queue: seq[string] = @[]
  for root in roots:
    queue.add(root)
    result.visited.incl(root)
    result.parent[root] = ""

  var head = 0
  while head < queue.len:
    let current = queue[head]
    inc head
    for target in adjacency.getOrDefault(current, @[]):
      if not result.visited.contains(target):
        result.visited.incl(target)
        result.parent[target] = current
        queue.add(target)

func memberError(
    node: ClosureNode;
    propositionId: string
): Option[ClosureError] {.raises: [], axiomDecision.} =
  if node.capabilityOnly:
    return some(ceExtractorCapabilityExpansion)
  if node.body != cbkStructured:
    if surrogateContractMissing(node):
      return some(ceMissingSurrogateContract)
    if surrogateOverclaim(node, propositionId):
      return some(ceHandModelOverclaim)
  none(ClosureError)

func buildClosureParts(
    proposition: PropositionIdentity;
    artifact: ExtractionArtifact;
    roots: seq[string];
    reachable: Reachability
): Result[ClosureParts, ClosureError] {.raises: [], axiomDecision.} =
  var rootSet = initHashSet[string]()
  for root in roots:
    rootSet.incl(root)

  var nodes = artifact.nodes
  nodes.sort(cmpNode)
  var parts = ClosureParts()
  for node in nodes:
    let included = reachable.visited.contains(node.id)
    if included:
      let failure = memberError(node, proposition.propositionId)
      if failure.isSome:
        return err(failure.get())
      parts.members.add(node.id)

    var ground = ClosureGround(nodeId: node.id, included: included)
    if included:
      if rootSet.contains(node.id):
        ground.kind = cgkRoot
        ground.path = @[node.id]
      else:
        ground.kind = cgkDependencyPath
        ground.path = pathTo(node.id, reachable.parent)
    else:
      ground.kind = cgkNotReachable
    parts.grounds.add(ground)
  ok(parts)

func closureDigestOf(
    proposition: PropositionIdentity;
    artifactIdentity: string;
    members: seq[string];
    grounds: seq[ClosureGround]
): string {.raises: [].} =
  let roots = canonicalRoots(proposition.roots)
  var sortedMembers = members
  sortedMembers.sort()
  var sortedGrounds = grounds
  sortedGrounds.sort(cmpGround)

  var canonical = "AXIOM-PROOF-DEPENDENCY-CLOSURE-V1"
  addField(canonical, proposition.propositionId)
  addField(canonical, proposition.documentIdentity)
  addField(canonical, artifactIdentity)
  addCount(canonical, roots.len)
  for root in roots:
    addField(canonical, root)
  addCount(canonical, sortedMembers.len)
  for member in sortedMembers:
    addField(canonical, member)
  addCount(canonical, sortedGrounds.len)
  for ground in sortedGrounds:
    addField(canonical, ground.nodeId)
    addField(canonical, $ground.included)
    addField(canonical, $ground.kind)
    addCount(canonical, ground.path.len)
    for pathNode in ground.path:
      addField(canonical, pathNode)
  sha256Hex(canonical)

func computeClosure*(
    proposition: PropositionIdentity;
    artifact: ExtractionArtifact
): Result[ClosureResult, ClosureError] {.raises: [], axiomDecision.} =
  ## Recompute the necessary-dependency closure from the proposition and the
  ## pinned extraction artifact. The result is deterministic for the same
  ## proposition and artifact identity.
  let inputError = closureInputError(proposition, artifact)
  if inputError.isSome:
    return err(inputError.get())

  let roots = canonicalRoots(proposition.roots)
  let adjacency = buildAdjacency(artifact.edges)
  let reachable = reachableNodes(roots, adjacency)
  let partsResult = buildClosureParts(proposition, artifact, roots, reachable)
  if partsResult.isErr:
    return err(partsResult.error)
  let parts = partsResult.get()
  result = ok(ClosureResult(
    propositionId: proposition.propositionId,
    artifactIdentity: artifact.artifactIdentity,
    members: parts.members,
    grounds: parts.grounds,
    closureDigest: closureDigestOf(
      proposition, artifact.artifactIdentity, parts.members, parts.grounds)))

func verifyClosure*(
    proposition: PropositionIdentity;
    artifact: ExtractionArtifact;
    recorded: ClosureResult
): Result[ClosureResult, ClosureError] {.raises: [], axiomDecision.} =
  ## Recompute the closure from the recorded observations and reject any
  ## mismatch. A stale or unverifiable recorded identity is F4.
  let recomputed = computeClosure(proposition, artifact)
  if recomputed.isErr:
    return err(recomputed.error)
  let actual = recomputed.get()
  if recorded.propositionId != actual.propositionId or
      recorded.artifactIdentity != actual.artifactIdentity or
      recorded.closureDigest != actual.closureDigest or
      recorded.members != actual.members or
      recorded.grounds != actual.grounds:
    return err(ceStaleOrUnverifiableEvidence)
  ok(actual)

{.pop.}
