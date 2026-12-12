# Merge-queue certificate rebuild quirk (M-CR, 2026-12-13)

Status: documented observation and operating rule. This record changes no gate,
threshold, workflow, or ledger byte policy. It records a failure mode of the
merge-queue plus certificate-mint interaction and the only safe recovery
observed so far.

## 1. Symptom

A merge-queue batch whose admission completed (the mint appended a subject
certificate) but whose landing was discarded cannot be re-admitted by a
rebuilt batch for the same candidate tree. The rebuilt batch fails closed in
`mint-publish / publish`:

```
[ERROR] cert_cli: ledger-append: ledger_side_ref.appendCertificate: duplicate subject <hex> already present
MINT_PUB: FAIL - FF-CAS append failed and reconciliation does NOT hold (record absent or inconsistent) - FAIL-CLOSED
```

The merge queue then removes the entry, and re-enqueueing rebuilds another
batch that fails identically. The PR is stuck while its head checks stay
green.

## 2. Why the rebuild can never reconcile

The certificate subject is content-derived (candidate tree), so a rebuilt
batch for the same tree asks the ledger to append the same subject. The
stored record, however, also binds the run provenance of the batch that
minted it (run id, gateway head and tree, journal reference, signature). A
rebuilt batch has a new merge-group commit and therefore a different
attestation binding.

The append refuses the duplicate, and the reconciliation prong compares the
new local certificate against the stored record. Because the provenance
binding differs, the comparison fails, and the exactly-once contract correctly
fails closed: a duplicate subject with a non-identical certificate is an
inconsistency, not an idempotent re-run.

## 3. Observed incident (2026-12-12, PR #1239)

1. The queue built a batch with merge-group head `9cd23653...`; its
   admission-gate run `49020778797` completed `success` (all jobs) at
   `20:22:50Z`, and `mint-publish` appended subject
   `5bf55e880d8e4f899a1a26c671a754763e0413c8d4738d45762518f0b26bf43d`
   at `20:22:42Z` (certificates ref head became `e8064e58...`).
2. An operator dequeue/re-enqueue 13 seconds later (`20:23:03Z` / `20:23:05Z`)
   discarded the completed batch before the queue landed it. The
   `AWAITING_CHECKS` entry state read as idle; the batch was in fact running.
3. The rebuilt batch (admission-gate run `49021917831`, merge-group head
   `e586c311...`) failed in `mint-publish` with the duplicate subject, and
   the queue removed the entry at `20:33:40Z`.
4. Recovery: a content amendment to the PR (a new commit) changed the
   candidate tree and therefore the subject. The next batch minted a fresh
   record (`56e142fe...`, run `49026576654`) and the queue merged the PR as
   `afedf41b...` at `21:18:43Z`.

The orphan record `5bf55e88...` remains in the ledger. It records a minted
candidate whose batch was discarded; it is not evidence of a landing.

## 4. Operating rules

1. Do not dequeue or re-enqueue a merge-queue entry while a merge-group run
   exists for it. `AWAITING_CHECKS` is not proof of inactivity: verify with
   `gh run list --event merge_group` for the queue branch and with the
   certificates ref before manipulating the queue. The
   `gh_automerge_merge_queue_quirks.md` rules apply here as well.
2. Never delete or rewrite a ledger record to reconcile this failure. The
   certificates ledger is append-only and tamper-evident; the duplicate is
   the intended behavior.
3. If the quirk has already fired for a PR, amend the PR content so the
   candidate tree and subject change. A queue rebuild of the same tree cannot
   succeed.
4. A structural fix (for example, reconciling by content identity when the
   only difference is discarded-batch provenance, or reusing a completed
   batch's certificate at rebuild time) is a trust-surface change and needs
   its own decision and epoch treatment; it is out of scope for this record.

## 5. References

- `docs/spec/gh_automerge_merge_queue_quirks.md`
- `docs/spec/gh_run_observation_quirks.md`
- Ledger policy: `data/ci_optimization/rule_suite_bypass_ledger/README.md`
- Incident runs: `49020778797` (discarded success), `49021917831` (duplicate
  failure), `49026576654` (fresh mint and landing).
