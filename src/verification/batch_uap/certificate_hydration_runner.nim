## Certificate Hydration Runner - Topological certificate hydration pre-pass.
##
## Extracted from loop_driver.nim to keep the main orchestration loop under
## the 500-line module limit. This module performs a single pass over the
## work plan and marks nodes as verified when a matching, valid certificate
## exists and all their dependencies are already verified.

import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [CatchableError], tags: [TimeEffect, RootEffect].}

import std/json
import std/os
import std/options
import std/tables
import core/sorter/sorter_core
import core/orchestrator/orchestrator_types
import core/orchestrator/orchestrator_request_types
import core/results
import core/trusted/trust_commit
import verification/accounting/run_accounting
import verification/certificate_hydration
import verification/obligation/identity
import verification/unified_trajectory
import verification/batch_uap/private/types
import core/proof/source_fingerprint
import core/axiom_pragmas
import core/json/json_utils
import verification/certificate_verifier

type
  CertificateHydrationContext = object
    state: SorterState
    certs: Table[string, CertificateHydrationRecord]
    certNodeIds: Table[string, bool]
    requestByNodeId: Table[string, OrchestrationProofRequest]
    depsByNodeId: Table[string, seq[SorterNodeId]]
    sourceCache: Table[string, string]
    transitiveMemo: Table[string, string]
    hydratedVerifiedNodes: Table[string, bool]
    journalBase: string
    runRoot: string
    workUnitIdentities: Table[string, WorkUnitIdentity]
    reuseContext: ReuseVerificationContext

proc prepareCertificateHydration(
  state: SorterState;
  requests: seq[OrchestrationProofRequest];
  report: OrchestrationReport;
  fresh: bool;
  certDir: string;
  sourceRoot: string;
  workUnitIdentities: Table[string, WorkUnitIdentity];
  reuseContext: ReuseVerificationContext;
  ctx: var CertificateHydrationContext
): bool {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if fresh:
    return false
  ctx.state = state
  ctx.runRoot = if sourceRoot.len > 0: sourceRoot else: getCurrentDir()
  let vaultDir = if certDir.len > 0: certDir
                 else: joinPath(ctx.runRoot, "src", "verification", "certificates")
  ctx.certs = scanCertificateDir(vaultDir)
  if ctx.certs.len == 0:
    return false
  ctx.journalBase = activeJournalRoot(ctx.runRoot)
  for key in ctx.certs.keys:
    ctx.certNodeIds[key] = true
  for r in requests:
    ctx.requestByNodeId[sorterNodeIdString(r.nodeId)] = r
    ctx.sourceCache[sorterNodeIdString(r.nodeId)] = computeStableSourceFingerprint(r.sourceCode)
  for node in state.nodes:
    ctx.depsByNodeId[sorterNodeIdString(node.id)] = node.dependencyIds
  for nr in report.nodeReports:
    if nr.status == orchestrationVerified:
      ctx.hydratedVerifiedNodes[sorterNodeIdString(nr.nodeId)] = true
  ctx.workUnitIdentities = workUnitIdentities
  ctx.reuseContext = reuseContext
  true

proc trustedHydrationCertificate(
  ctx: CertificateHydrationContext;
  cert: CertificateHydrationRecord;
  nodeIdStr: string
): Option[JsonNode] {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if cert.trustCommitId.len == 0 or
      readCommit(ctx.journalBase, cert.trustCommitId).isErr():
    logStage(skCertificate, nodeIdStr,
      "certificate-hydration skipped: journal commit absent", status=ssSkipped)
    return none(JsonNode)
  let certJsonOpt = readJsonFile(cert.certificatePath)
  if certJsonOpt.isNone:
    logStage(skCertificate, nodeIdStr,
      "certificate-hydration skipped: certificate unreadable", status=ssSkipped)
    return none(JsonNode)
  let closure = verifyCertificateClosureNode(
    certJsonOpt.get(), cert.certificatePath, ctx.runRoot)
  if closure.status != ccsPass:
    logStage(skCertificate, nodeIdStr,
      "certificate-hydration skipped: trust closure " & $closure.status,
      status=ssSkipped)
    return none(JsonNode)
  some(certJsonOpt.get())

proc attemptCertificateHydration(
  ctx: var CertificateHydrationContext;
  nodeId: SorterNodeId;
  nodeIdStr: string;
  matchingReq: OrchestrationProofRequest;
  report: var OrchestrationReport;
  progressSink: BatchUapProgressSink
): bool {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  let currentTf = computeTransitiveFingerprintWithCaches(
    ctx.state, nodeIdStr, ctx.sourceCache, ctx.transitiveMemo)
  let expectedIdentity =
    if ctx.workUnitIdentities.hasKey(nodeIdStr):
      some(ctx.workUnitIdentities.getOrDefault(nodeIdStr))
    else:
      none(WorkUnitIdentity)
  let certOpt = findHydratableCertificate(
    ctx.certs, nodeIdStr, matchingReq, currentTf, expectedIdentity, ctx.reuseContext)
  if certOpt.isNone():
    return false
  let cert = certOpt.get()
  if trustedHydrationCertificate(ctx, cert, nodeIdStr).isNone:
    return false
  let reuseRecord = certReuseRecord(
    cert, currentTf, expectedIdentity.get(), ctx.reuseContext)
  report.nodeReports.add(OrchestrationNodeReport(
    nodeId: nodeId,
    status: orchestrationVerified,
    cacheHit: true,
    vaultPath: cert.certificatePath,
    subjectFingerprint: currentTf,
    reuseRecord: reuseRecord,
    evidenceLogJson: "CERTIFICATE-HYDRATION: " & cert.winningStrategy
  ))
  inc report.executionStats.cacheHitCount
  logStage(skCertificate, nodeIdStr, "certificate-hydrated: " & cert.winningStrategy, status=ssSucceeded)
  if progressSink != nil:
    try:
      progressSink(nodeIdStr, "CERTIFICATE-HYDRATED")
    except CatchableError:
      discard  # axiom:best-effort(progress callback failure is non-fatal)
  true

proc runCertificateHydrationPrePass*(
  state: SorterState;
  plan: SorterPlan;
  requests: seq[OrchestrationProofRequest];
  report: var OrchestrationReport;
  progressSink: BatchUapProgressSink = nil;
  fresh: bool = false;
  certDir: string = "";
  sourceRoot: string = "";
  workUnitIdentities: Table[string, WorkUnitIdentity];
  reuseContext: ReuseVerificationContext
) {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  var ctx: CertificateHydrationContext
  if not prepareCertificateHydration(state, requests, report, fresh, certDir,
      sourceRoot, workUnitIdentities, reuseContext, ctx):
    return
  for item in plan.workItems:
    let nodeIdStr = sorterNodeIdString(item.nodeId)
    if not ctx.certNodeIds.hasKey(nodeIdStr):
      continue
    if ctx.hydratedVerifiedNodes.hasKey(nodeIdStr):
      continue
    if not ctx.requestByNodeId.hasKey(nodeIdStr):
      continue
    let matchingReq = ctx.requestByNodeId[nodeIdStr]
    if not allDependenciesInVerifiedSet(
        ctx.depsByNodeId.getOrDefault(nodeIdStr, @[]), ctx.hydratedVerifiedNodes):
      continue
    if attemptCertificateHydration(ctx, item.nodeId, nodeIdStr, matchingReq,
        report, progressSink):
      ctx.hydratedVerifiedNodes[nodeIdStr] = true

{.pop.}
