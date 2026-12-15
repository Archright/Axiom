import std/[json, options, os, tempfiles]
import core/results
import core/trusted/assurance_profile
import core/trusted/cert_v2
import core/trusted/trust_commit

import cli/verify_cli
import verification/cert_vault_role

## G6 regression for the historical subject lookup (`locateCert`). The
## current `ax verify <cert-path>` command uses certificate closure instead.

proc main() =
  let root = createTempDir("axiom_g6_journal_", "")
  defer: removeDir(root)
  let previousDir = getCurrentDir()
  setCurrentDir(root)
  defer: setCurrentDir(previousDir)

  const subject = "g6-journal-lookup"
  let referenceDir = root / resolveCertificate(cvCanonicalRead)
  createDir(referenceDir)
  let referenceClaim = %*{"subjectId": subject, "outcome": "clDisproved"}
  writeFile(referenceDir / "subject.json", $referenceClaim)
  doAssert locateCert(root, subject).isNone,
    "A reference-only match must not be returned as a runtime certificate"

  # Use an unknown outcome: this is a lookup witness, not a proof claim.
  let journalClaim = %*{"subjectId": subject, "outcome": "clUnknown"}
  let committed = commitVerification(root, certificateTrustCommit(
    journalClaim, "fixture.nim", "lookup", "unknown", "", "", ""))
  doAssert committed.isOk, committed.error
  let found = locateCert(root, subject)
  doAssert found.isSome, "The subject must be found after committing it to the journal"
  doAssert found.get.subjectId == subject and found.get.outcome == clUnknown,
    "The returned record must be the matching journal claim, not the reference record"
  doAssert locateCert(root, subject & "-missing").isNone,
    "A different subject must not pick up the committed claim"

  echo "G6 PASS: subject lookup misses on reference alone and returns the matching journal claim"

when isMainModule:
  main()
