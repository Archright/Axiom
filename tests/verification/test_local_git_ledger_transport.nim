import std/[json, os, strutils, times]
import core/crypto/hash_kernel
import core/results
import verification/canonical_json
import verification/evidence_ledger
import verification/ledger_side_ref

## Offline local-git LedgerTransport tests (issue #667 root cause).
##
## The local transport speaks the EXACT same 9 URL shapes + JSON responses as
## the live GitHub transport, but resolves them against a dedicated local bare
## git repo. These tests run against a real temp dir + real `git` on PATH
## (skipped gracefully when git is absent) — no network, no GITHUB_TOKEN, and
## the repository under test is never touched.
##
## Coverage:
##   L1  tip absent → ok(""); first append roots the ref; fetch round-trips
##   L2  duplicate append of the same key at the same tip is exactly-once
##       (idempotent no-op, no second entry); same key + different payload is
##       refused fail-closed
##   L3  a concurrent ref move between tip-read and CAS-patch maps to the
##       shared "-> 422" conflict marker and the bounded retry lands the append
##   L4  tip absent → ok(""); present → the commit sha
##   L5  pinned author/date ⇒ deterministic commit OIDs across independent
##       repos for the same payload/identity

var failures = 0

proc expect(cond: bool; msg: string) =
  if not cond:
    inc failures
    echo "  FAIL: " & msg

proc checkEqStr(name: string; got, exp: string) =
  if got == exp:
    echo "  [PASS] " & name
  else:
    inc failures
    echo "  FAIL: " & name & "\n      got: " & got & "\n      exp: " & exp

if findExe("git").len == 0:
  echo "=== SKIP: git not found on PATH ==="
  quit(0)

const
  StoredAtA = "2026-10-06T00:00:00Z"
  StoredAtB = "2026-10-06T00:00:01Z"
  ZeroOid = "0000000000000000000000000000000000000000"

let payloadA = canonicalJsonString(%*{"normalized": "evidence-A", "verdict": "krPassed"})
let payloadB = canonicalJsonString(%*{"normalized": "evidence-B", "verdict": "krPassed"})
let payloadC = canonicalJsonString(%*{"normalized": "evidence-C", "verdict": "krPassed"})
let keyA = sha256Hex("axiom.evidence.cas.v1\nlocal-key-A")
let keyB = sha256Hex("axiom.evidence.cas.v1\nlocal-key-B")
let keyC = sha256Hex("axiom.evidence.cas.v1\nlocal-key-C")
let digestsA = %*{"attestation": "sha256:" & sha256Hex("local-att-a")}
let digestsB = %*{"attestation": "sha256:" & sha256Hex("local-att-b")}
let digestsC = %*{"attestation": "sha256:" & sha256Hex("local-att-c")}
let digestA = sha256Hex("local-evidence-bundle-A")
let digestB = sha256Hex("local-evidence-bundle-B")
let digestC = sha256Hex("local-evidence-bundle-C")

proc fixtureRecord(key, payload: string; digests: JsonNode; storedAt,
                   evidenceDigest: string): EvidenceCasRecord =
  let built = makeEvidenceRecord(key, payload, digests, storedAt, evidenceDigest)
  if built.isErr:
    echo "  FAIL: fixture record construction refused: " & built.error
    inc failures
    return EvidenceCasRecord()
  built.get

let recA = fixtureRecord(keyA, payloadA, digestsA, StoredAtA, digestA)
let recB = fixtureRecord(keyB, payloadB, digestsB, StoredAtA, digestB)
let recC = fixtureRecord(keyC, payloadC, digestsC, StoredAtA, digestC)

proc makeRoot(tag: string): string =
  let root = getTempDir() / ("axiom-localgit-" & tag & "-" &
    $getCurrentProcessId() & "-" & $getTime().toUnix)
  if dirExists(root):
    removeDir(root)
  root

# ---------------------------------------------------------------------------
# Conflict injection: move the ref to a DIVERGENT child between the append's
# tip read and its CAS patch. The patch's 3-arg update-ref (old oid != zero)
# is the trigger; the retry then re-reads the moved tip and lands normally.
# ---------------------------------------------------------------------------

type ConflictState = ref object
  armed: bool
  moved: bool
  moves: int

proc makeConflictRunner(root, refName: string; state: ConflictState): GitRunner =
  let base = defaultGitRunner(root)
  return proc(args: seq[string]; stdin: string; env: seq[(string, string)]): Result[string, string]
      {.raises: [CatchableError, OSError, Exception].} =
    if state.armed and not state.moved and args.len == 4 and args[0] == "update-ref" and
        args[3] != ZeroOid:
      state.moved = true
      inc state.moves
      let cur = base(@["for-each-ref", "--format=%(objectname)", refName], "", env)
      if cur.isErr:
        return cur
      let curSha = cur.get.strip()
      let tree = base(@["rev-parse", curSha & "^{tree}"], "", env)
      if tree.isErr:
        return tree
      let treeSha = tree.get.strip()
      let divergent = base(@["-c", "commit.gpgsign=false", "commit-tree", treeSha,
        "-p", curSha, "-F", "-"], "axiom: simulated concurrent ledger move", env)
      if divergent.isErr:
        return divergent
      let move = base(@["update-ref", refName, divergent.get.strip(), curSha], "", env)
      if move.isErr:
        return move
    base(args, stdin, env)

echo "=== local-git ledger transport tests ==="

# --- L1: absent tip → first append roots the ref → fetch round-trip ---
block:
  let root = makeRoot("roundtrip")
  let t = localGitLedgerTransport(root, EvidenceCasRefName)
  let tip0 = t.tip("owner/repo")
  expect(tip0.isOk, "L1: tip read on a fresh repo succeeds: " &
    (if tip0.isErr: tip0.error else: ""))
  checkEqStr("L1: absent ref tip is ok(\"\")", tip0.get, "")
  let appended = appendEvidence(t, "owner/repo", recA, EvidenceCasRefName)
  expect(appended.isOk, "L1: first append succeeds (roots the ref): " &
    (if appended.isErr: appended.error else: ""))
  if appended.isOk:
    expect(not appended.get.alreadyPresent, "L1: first append is not a no-op")
    expect(appended.get.tipSha.len == 40, "L1: first append tip is a 40-char OID")
  let tip1 = t.tip("owner/repo")
  expect(tip1.isOk and tip1.get.len == 40, "L1: tip present after append")
  if appended.isOk:
    checkEqStr("L1: tip reader matches the appended commit", tip1.get, appended.get.tipSha)
  let fetched = fetchEvidenceRecord(t, "owner/repo", keyA, EvidenceCasRefName)
  expect(fetched.isOk, "L1: fetchEvidenceRecord succeeds: " &
    (if fetched.isErr: fetched.error else: ""))
  if fetched.isOk:
    expect(fetched.get.evidenceKey == keyA, "L1: evidenceKey round-trips")
    expect(fetched.get.payload == payloadA, "L1: payload round-trips byte-exact")
    expect(fetched.get.payloadSha256 == recA.payloadSha256, "L1: payloadSha256 round-trips")
    expect(fetched.get.evidenceDigest == digestA, "L1: evidenceDigest round-trips")
  let keys = listEvidenceKeys(t, "owner/repo", EvidenceCasRefName)
  expect(keys.isOk and keys.get == @[keyA], "L1: ledger lists exactly the one key")
  removeDir(root)
  echo "Test L1 PASSED: absent tip → root + FF append → fetch round-trip"

# --- L1b: nested default path creates missing parents (no pre-create) ---
block:
  let root = makeRoot("nested") / "state" / ".axiom" / "ledger" / "evidence-cas.git"
  expect(not dirExists(root), "L1b: nested ledger root starts absent")
  let t = localGitLedgerTransport(root, EvidenceCasRefName)
  let appended = appendEvidence(t, "owner/repo", recA, EvidenceCasRefName)
  expect(appended.isOk, "L1b: append creates missing parent directories: " &
    (if appended.isErr: appended.error else: ""))
  expect(dirExists(root), "L1b: nested bare repo exists after append")
  let fetched = fetchEvidenceRecord(t, "owner/repo", keyA, EvidenceCasRefName)
  expect(fetched.isOk and fetched.get.payload == payloadA,
    "L1b: nested ledger round-trips")
  removeDir(root)
  echo "Test L1b PASSED: nested default ledger path creates parents"

# --- L2: exactly-once per key (no duplicate entry) ---
block:
  let root = makeRoot("duplicate")
  let t = localGitLedgerTransport(root, EvidenceCasRefName)
  let first = appendEvidence(t, "owner/repo", recA, EvidenceCasRefName)
  expect(first.isOk, "L2: seed append succeeds")
  let tip1 = if first.isOk: first.get.tipSha else: ""
  # Same key + same payload bytes = idempotent success returning the existing
  # entry (the evidence-ledger exactly-once discipline: never a second record).
  let dup = appendEvidence(t, "owner/repo", recA, EvidenceCasRefName)
  expect(dup.isOk, "L2: duplicate same key+payload is an idempotent success: " &
    (if dup.isErr: dup.error else: ""))
  if dup.isOk:
    expect(dup.get.alreadyPresent, "L2: duplicate reports alreadyPresent (exactly-once)")
    checkEqStr("L2: duplicate does not advance the tip", dup.get.tipSha, tip1)
  let keys = listEvidenceKeys(t, "owner/repo", EvidenceCasRefName)
  expect(keys.isOk and keys.get.len == 1, "L2: still exactly one ledger entry")
  # Same key + DIFFERENT payload bytes = identity anomaly → fail closed.
  let recA2 = fixtureRecord(keyA, payloadB, digestsA, StoredAtB, digestA)
  let mismatch = appendEvidence(t, "owner/repo", recA2, EvidenceCasRefName)
  expect(mismatch.isErr, "L2: same key + different payload is refused fail-closed")
  expect(mismatch.isErr and mismatch.error.contains("DIFFERENT payload"),
    "L2: refusal names the payloadSha256 mismatch")
  removeDir(root)
  echo "Test L2 PASSED: exactly-once per key (idempotent + anomaly refusal)"

# --- L3: concurrent ref move → 422 conflict → bounded retry lands ---
block:
  let root = makeRoot("conflict")
  let state = ConflictState(armed: false, moved: false, moves: 0)
  let runner = makeConflictRunner(root, EvidenceCasRefName, state)
  let t = localGitLedgerTransport(root, EvidenceCasRefName, runner)
  let base1 = appendEvidence(t, "owner/repo", recA, EvidenceCasRefName)
  expect(base1.isOk, "L3: seed append succeeds: " &
    (if base1.isErr: base1.error else: ""))
  let base2 = appendEvidence(t, "owner/repo", recC, EvidenceCasRefName)
  expect(base2.isOk, "L3: second seed append succeeds: " &
    (if base2.isErr: base2.error else: ""))
  let tipBefore = if base2.isOk: base2.get.tipSha else: ""
  state.armed = true
  let appended = appendEvidence(t, "owner/repo", recB, EvidenceCasRefName)
  expect(appended.isOk, "L3: append survives a concurrent move via bounded retry: " &
    (if appended.isErr: appended.error else: ""))
  checkEqStr("L3: exactly one simulated concurrent move", $state.moves, "1")
  if appended.isOk:
    expect(not appended.get.alreadyPresent, "L3: retry landed a fresh entry")
    expect(appended.get.tipSha != tipBefore, "L3: retry parented on the moved tip")
  let fetched = fetchEvidenceRecord(t, "owner/repo", keyB, EvidenceCasRefName)
  expect(fetched.isOk and fetched.get.payload == payloadB,
    "L3: the retried entry is readable")
  let keys = listEvidenceKeys(t, "owner/repo", EvidenceCasRefName)
  expect(keys.isOk and keys.get.len == 3, "L3: all three keys are present exactly once")
  removeDir(root)
  echo "Test L3 PASSED: concurrent move → 422 conflict → bounded retry"

# --- L4: tip absent vs present (explicit) ---
block:
  let root = makeRoot("tip")
  let t = localGitLedgerTransport(root, EvidenceCasRefName)
  let absent = t.tip("owner/repo")
  expect(absent.isOk and absent.get == "", "L4: absent ref → ok(\"\")")
  let appended = appendEvidence(t, "owner/repo", recA, EvidenceCasRefName)
  expect(appended.isOk, "L4: append succeeds")
  let present = t.tip("owner/repo")
  expect(present.isOk and present.get.len == 40, "L4: present ref → 40-hex sha")
  if appended.isOk:
    checkEqStr("L4: present tip is the appended commit", present.get, appended.get.tipSha)
  removeDir(root)
  echo "Test L4 PASSED: tip absent/present"

# --- L5: deterministic commit OIDs across independent repos ---
block:
  let root1 = makeRoot("det1")
  let root2 = makeRoot("det2")
  let t1 = localGitLedgerTransport(root1, EvidenceCasRefName)
  let t2 = localGitLedgerTransport(root2, EvidenceCasRefName)
  let a1 = appendEvidence(t1, "owner/repo", recA, EvidenceCasRefName)
  let a2 = appendEvidence(t2, "owner/repo", recA, EvidenceCasRefName)
  expect(a1.isOk, "L5: repo1 append succeeds: " &
    (if a1.isErr: a1.error else: ""))
  expect(a2.isOk, "L5: repo2 append succeeds: " &
    (if a2.isErr: a2.error else: ""))
  if a1.isOk and a2.isOk:
    checkEqStr("L5: pinned identity/date ⇒ identical commit OID", a1.get.tipSha, a2.get.tipSha)
  removeDir(root1)
  removeDir(root2)
  echo "Test L5 PASSED: deterministic commit OIDs (pinned author/committer/date)"

echo ""
if failures == 0:
  echo "=== All local-git ledger transport tests PASSED ==="
else:
  echo "=== " & $failures & " local-git ledger transport assertion(s) FAILED ==="
  quit(1)
