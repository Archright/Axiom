# axiom.evidence-manifest.v1 - deterministic projection of the frozen
# Productization Contract v1 launch verdict (P1-P6) over one completed
# canonical run.
#
# This projection MEASURES already-recorded evidence. It does not add, remove,
# or re-classify a predicate (docs/spec/productization_contract_freeze_v1.md
# sections 2.1, 2.2, 2.3). A predicate whose evidence was not produced in this
# run is reported UNMEASURED with a basis string; it is never reported PASS.
#
# Inputs (all passed by tools/ci/evidence_manifest.nim):
#   $rep $st $cert $failure $r5 $runManifest $journal    slurpfiles
#   $head $tree $node $engine $sourceHash $envSourceHash
#   $canon $certSha $binSha $certPath $r5Sha $r5Path
#   $g7ReceiptSha $rmSha (bindings to the sealed G7 handoff)
#   $verifyExit (number) $verifyVerified $provenanceOk $kernelPass (booleans)
#   $reproRaw $reproPresent (reproduction observation, optional)
#
# Volatile content is excluded by construction: no timestamp, run id,
# telemetry, or absolute path appears in the output.

def require($c; $m): if $c then . else error($m) end;
def hex64: type == "string" and test("^[0-9a-f]{64}$");
def st($c; $p; $f): if $c then {status: "PASS", basis: $p} else {status: "FAIL", basis: $f} end;

($rep[0]) as $report |
($st[0]) as $state |
($cert[0]) as $certificate |
($failure[0]) as $negative |
($r5[0]) as $negativeState |
($runManifest[0]) as $rm |
($journal[0]) as $journalEntry |
({schemaVersion: "axiom.run-subject.v1", commit: $head, tree: $tree}) as $subject |
(require(([$rep, $st, $cert, $failure, $r5, $runManifest, $journal] | all(length == 1));
  "expected one JSON document per evidence artifact")) as $_docs |
(require($state.runSubject == $subject and $report.runSubject == $subject;
  "state/report subject does not match the current commit and tree")) as $_subject |
([$state.runAccounting.units[]? | select(.unitId == $node)]) as $units |
(if ($journalEntry.claim | type) == "string"
 then ($journalEntry.claim | try fromjson catch null)
 else $journalEntry.claim end) as $claim |

(
  ($engine | hex64) and
  ($state.executionIdentity.verifierBuildId == $engine) and
  ($rm.toolchain.engineBuild == $engine) and
  ($sourceHash | length > 0) and
  ($sourceHash == $envSourceHash) and
  ($provenanceOk == true) and
  ($state.executionIdentity.executionBundleFingerprint | hex64) and
  ($certificate.executionBundleFingerprint ==
    $state.executionIdentity.executionBundleFingerprint) and
  (($state.executionIdentity.toolchainIdentity // "") | length > 0) and
  (($state.executionIdentity.platform // "") | length > 0)
) as $p1 |

(
  ($state.runOutcome.verdict == "PASS") and
  ($state.runOutcome.gateVerdict == "PASS") and
  ($report.runOutcome.verdict == "PASS") and
  ($report.runOutcome.gateVerdict == "PASS") and
  ($report.freshness.fresh == true) and
  ($state.freshness.fresh == true) and
  ($report.nodeReports | type == "array") and
  (($report.nodeReports | map(.nodeId)) == [$node]) and
  (($units | length) == 1) and
  ($units[0].verificationOutcome == "SATISFIED") and
  ($units[0].satisfactionSource == "FRESH") and
  (($state.summary.failedCount // 1) == 0) and
  (($state.summary.timeoutCount // 1) == 0) and
  (($state.summary.verified // 0) > 0)
) as $p2 |

(
  ($certificate.trustCommitId | hex64) and
  ($journalEntry.kind == "tcVerifiedProof") and
  ($claim != null) and
  (($claim | type) == "object") and
  ($claim.identityDigest == $certificate.identityDigest) and
  ($claim.irHash == $certificate.irHash) and
  ($claim.propositionHash == $certificate.propositionHash) and
  ($claim.obligationId == $certificate.obligationId) and
  ($claim.status == $certificate.status) and
  ($claim.trusted == true) and
  (($journalEntry.evidenceId // "") | hex64) and
  (($journalEntry.certificateDigest // "") | hex64) and
  ($rm.certificate.sha256 == $certSha) and
  (($rm.verification.certVerifyKernelExit // 1) == 0) and
  ($kernelPass == true)
) as $p3 |

(
  if $reproPresent then
    ($reproRaw | fromjson) as $r |
    if (($r | type) != "object") then
      {status: "FAIL", basis: "reproduction observation is not an object"}
    elif (($r.subject.commit != $head) or ($r.subject.tree != $tree)) then
      {status: "FAIL", basis: "reproduction observation subject differs from the current subject"}
    elif (($r.canonicalDigest == $canon) and ($canon | hex64) and
          ($r.reproducedDigest == $canon) and ($r.equal == true)) then
      {status: "PASS", basis: "a second fresh canonical execution reproduced canonicalDigest"}
    else
      {status: "FAIL", basis: "a second fresh canonical execution did not reproduce canonicalDigest"}
    end
  else
    {status: "UNMEASURED", basis: "no second canonical execution in this run"}
  end
) as $p4 |

(
  ($report.subjectStatus.matchesCurrent == true) and
  ($report.summary == $state.summary) and
  ($canon | hex64) and
  ($rm.report.canonicalDigest == $canon) and
  ($verifyExit == 0) and
  ($verifyVerified == true)
) as $p5 |

(
  ($negative.schemaVersion == "axiom.verify-contract-failure-observation.v1") and
  ($negative.makeTarget == "verify-contract-release-e2e-full") and
  ($negative.target == "normalizeMaxWorkers") and
  ($negative.scope == "full") and
  ($negative.fresh == true) and
  ($negative.proveExit == 1) and
  ($negative.reportExit == 1) and
  ($negative.stateFile == $r5Path) and
  ($negative.stateSha256 == $r5Sha) and
  ($negative.observedVerdict != "PASS") and
  ($negative.observedVerdict == $negativeState.runOutcome.verdict) and
  ($negative.gateVerdict == $negativeState.runOutcome.gateVerdict) and
  ($negativeState.runSubject == $subject) and
  ($rm.binary.sha256 == $binSha) and
  ($rm.sourceTree.gitHead == $head) and
  ($rm.certificate.path == $certPath)
) as $p6 |

({
  P1: ({name: "CanonicalToolchainContractVerified"} + st($p1;
    "pinned engine build, build source hash and execution bundle fingerprint agree across binary, state and certificate";
    "toolchain, source or bundle identity disagrees across binary, state or certificate")),
  P2: ({name: "FreshCanonicalExecutionPass"} + st($p2;
    "fresh canonical execution passed over a fresh runtime state";
    "the canonical execution did not complete as a fresh PASS")),
  P3: ({name: "RuntimePersistencePass"} + st($p3;
    "runtime certificate and TrustCommit journal entry persist and agree";
    "the persisted certificate or journal entry is missing or disagrees")),
  P4: ({name: "ReproductionPass"} + $p4),
  P5: ({name: "CurrentRuntimeArtifactConsistency"} + st($p5;
    "report, state and verify projections read the current runtime artifact consistently";
    "a product projection does not match the current runtime artifact")),
  P6: ({name: "NoLaunchCriticalIntegrityViolation"} + st(
    ($p6 and $p1 and $p3 and $p5 and $p2 and ($p4.status != "FAIL"));
    "no launch-critical integrity violation: every measured predicate agrees and the negative control actuates";
    "a launch-critical integrity violation voids the measured verdict"))
}) as $predicates |

({
  schemaVersion: "axiom.evidence-manifest.v1",
  subject: $subject,
  target: {nodeId: $node},
  contract: {
    freezeSpec: "docs/spec/productization_contract_freeze_v1.md",
    verdictPredicates: ["P1", "P2", "P3", "P4", "P5", "P6"],
    preservationPredicates: ["E1", "E2", "E3", "E4", "E5"],
    pCodeEnforcement: "none",
    pCodeEnforcementRef: "freeze spec section 2.1 erratum (2026-12-04)"
  },
  bindings: {
    g7ReceiptSha256: $g7ReceiptSha,
    runManifestSha256: $rmSha,
    certificateSha256: $certSha,
    binarySha256: $binSha
  },
  predicates: $predicates,
  preservation: {
    status: "ENFORCED-BY-AGGREGATE",
    basis: "the canonical enforcement interface (make verify-contract) completed in this checkout; freeze spec section 4 makes that interface the single instantiation of E1-E5",
    evidenceRef: "logs/verify_contract_e2e_complete.sha256"
  },
  launchVerdict: (if ([$predicates.P1, $predicates.P2, $predicates.P3,
                       $predicates.P4, $predicates.P5, $predicates.P6] |
                      all(.status == "PASS")) then "GO" else "NO-GO" end)
})
