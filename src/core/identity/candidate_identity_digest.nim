import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}

## Candidate Identity digest constructors (ADR-0020).
##
## Hash-of-parts constructors for the candidate identity types. They live
## outside src/core/types/ so the leaf type module carries no hash dependency
## (soc-leaf-module-imports).

import std/[sequtils, strutils]
import core/crypto/hash_kernel
import core/types/candidate_identity

func changeDescriptorHash*(cd: ChangeDescriptor): string {.raises: [].} =
  ## Deterministic hash of a ChangeDescriptor for ordering/dedup.
  sha256Hex($cd.prNumber & "|" & cd.headSha)

func candidateStateIdentity*(treeDigest: string): CandidateStateIdentity {.raises: [].} =
  ## Derive CandidateStateIdentity from a tree digest. identityDigest is
  ## the sha256 of the treeDigest itself, providing a content-addressed
  ## identity stable across queue epochs and depth changes.
  CandidateStateIdentity(
    treeDigest: treeDigest,
    identityDigest: sha256Hex(treeDigest))

func candidateProvenance*(
  baseCommit: string; orderedChanges: seq[ChangeDescriptor];
  repositoryIdentity: string
): CandidateProvenance {.raises: [].} =
  ## Derive CandidateProvenance from its components. provenanceDigest is
  ## sha256 of baseCommit | orderedChanges | repositoryIdentity.
  let changesStr = orderedChanges.mapIt($it.prNumber & "|" & it.headSha).join("|")
  CandidateProvenance(
    baseCommit: baseCommit,
    orderedChanges: orderedChanges,
    repositoryIdentity: repositoryIdentity,
    provenanceDigest: sha256Hex(baseCommit & "|" & changesStr & "|" & repositoryIdentity))

func verificationContextIdentity*(
  policyDigest, toolchainDigest, verificationContractDigest: string
): VerificationContextIdentity {.raises: [].} =
  ## Derive VerificationContextIdentity from its three digest components.
  ## contextDigest is sha256 of the three constituent digests joined by "|".
  let ctx = sha256Hex(
    policyDigest & "|" & toolchainDigest & "|" & verificationContractDigest)
  VerificationContextIdentity(
    policyDigest: policyDigest,
    toolchainDigest: toolchainDigest,
    verificationContractDigest: verificationContractDigest,
    contextDigest: ctx)

func candidateEvidenceDigest*(
  stateIdentity, provenanceDigest, contextDigest: string
): CandidateEvidenceDigest {.raises: [].} =
  ## Derive CandidateEvidenceDigest from the three layer digests.
  ## Follows identity.nim:212-217 hash-of-parts convention.
  let digest = sha256Hex(
    stateIdentity & "|" & provenanceDigest & "|" & contextDigest)
  CandidateEvidenceDigest(
    stateIdentity: stateIdentity,
    provenanceDigest: provenanceDigest,
    contextDigest: contextDigest,
    digest: digest)

{.pop.}
