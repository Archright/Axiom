# Stage 2 - drop-elision diagnostic canonical acceptance (2026-12-07)

**Scope**: This record captures the canonical acceptance of Stage 2 for the
serde_json `arbitrary_precision` untagged enum formal-witness lane. It is an
evidence record only. It does not change a claim, verdict, status, exit code,
gate, certificate, or public field, and it does not claim a formal proof of the
witness. The lane terminal remains `INFEASIBLE`.

**Stage 2 spec**: the preregistration specification is the document listed below,
at the recorded commit. **Stage 2 evidence**: the executed diagnostic evidence is
the document listed below, at the recorded commit. **Pull request**: #1081,
"docs: close serde_json AP enum Kani experiment at INFEASIBLE after drop-elision
diagnostic". **Predecessor evidence**: the predecessor formal-witness evidence is
the document listed below. **Contract**: the governing resource-exhaustion
contract is the document listed below.

```text
spec path              docs/spec/serde_ap_enum_drop_elision_diagnostic.md
spec commit            107fa704fb96dea0df0dab2e23b9f8c8d5f47887
evidence path          docs/evidence/serde_ap_enum_drop_elision_diagnostic_2026-12-07.md
evidence commit        8c9f8ae8d42ac9427c841f151fd2dd08782746d1
pull request           #1081
predecessor evidence   docs/evidence/serde_json_ap_enum_formal_witness_2026-12-07.md
contract               docs/spec/proof_resource_exhaustion_contract.md
```

## 1. Preregistered artifacts and pull-request head

The Stage 2 preregistration and its executed evidence were committed on the
same pull-request branch, in that order, before the pull request entered the
merge queue. The two commits are ancestors of the pull-request head, and the
pull-request head is the commit that the merge queue evaluated.

```text
spec commit          107fa704fb96dea0df0dab2e23b9f8c8d5f47887
evidence commit      8c9f8ae8d42ac9427c841f151fd2dd08782746d1
pull-request head    58a1efe0554c023b4427d46f6df33c9970bda25a
base commit          3697287e77757e552a7e5b9527ffaa4b3e9bb876
```

The branch also carries two small follow-up commits (`a60f7fdb` and
`58a1efe0`) that adjust documentation wording for the NLID preflight. They do
not alter the preregistered harness or the recorded observation.

## 2. Merge-queue acceptance

Pull request #1081 merged at `2026-12-07T08:12:35Z`. The merge commit is
`0ed458fd7f5018a7e410ce7ef8baf0f3cbed649b`, and its parents are
`3697287e77757e552a7e5b9527ffaa4b3e9bb876` (base) and
`58a1efe0554c023b4427d46f6df33c9970bda25a` (pull-request head).

The merge commit object records a committer timestamp of
`2026-12-07T08:06:28Z`, which is earlier than the recorded merge time. That is
expected for the GitHub merge queue. The queue creates the merge-group commit
on a temporary `gh-readonly-queue/main/pr-1081-...` ref, the `merge_group`
workflows evaluate that commit, and GitHub merges the same commit to the base
branch only after the required checks succeed. The official GitHub
documentation describes this sequence and defines the `merge_group` payload as
the SHA of the merge group. The run record for `admission-gate` run
`47777391643` confirms the binding: its `head_branch` is
`gh-readonly-queue/main/pr-1081-3697287e77757e552a7e5b9527ffaa4b3e9bb876` and
its `head_sha` is `0ed458fd`.

The complete merge-group workflow set completed with `conclusion: success` on
the merge commit.

```text
probe-merge-queue               success   run 47777391511
trusted-writer-set              success   run 47777391709
observer-manifest-consistency   success   run 47777391520
generation-acceptance           success   run 47777391612
bsec-integrity                  success   run 47777391477
publication-integrity           success   run 47777391691
axiom-operational-slice         success   run 47777391513
admission-gate                  success   run 47777391643
```

Each run above was observed with `event: merge_group`, `status: completed`,
`conclusion: success`, and `headSha: 0ed458fd7f5018a7e410ce7ef8baf0f3cbed649b`.

## 3. Required contexts

The repository merge-admission policy, stored at the path shown below, lists
six required contexts behind the merge queue.

```text
policy path        config/policy/merge_admission.json
required contexts  admission-check
                   bsec-integrity
                   generation-acceptance
                   axiom-operational-slice
                   publication-integrity
                   readiness-verdict
```

The active main ruleset observed during this review, ruleset 27097366,
requires the same six contexts. It requires the admission check from
integration 5795152, the admission verifier App, and the other five from the
GitHub Actions integration.

On the pull-request head, the status-check rollup reports every one of these
contexts as `SUCCESS`. In the merge group, the corresponding jobs also report
`success`:

```text
admission-check           success   admission-gate job (run 47777391643)
bsec-integrity            success   bsec-integrity job (run 47777391477)
generation-acceptance     success   generation-acceptance job (run 47777391612)
axiom-operational-slice   success   axiom-operational-slice job (run 47777391513)
publication-integrity     success   publication-integrity job (run 47777391691)
readiness-verdict         success   readiness-verdict job (run 47777391513)
```

The `generation-acceptance` job took its documented `NO_SURFACE_DELTA` fast
path because the change is documentation-only; the job still concluded
`success`, and no execution-surface workflow or policy file was modified. The
`publication-integrity` run also records its `secret-scan` and `nlid` jobs as
`success`, in addition to the aggregate `publication-integrity` job.

## 4. Canonical main push observation

After the merge queue landed the commit, GitHub dispatched the main-branch
workflow set on the same commit. All observed runs completed successfully.

```text
trusted-writer-set        success   run 47778257386   event push
axiom-operational-slice   success   run 47778257429   event push
fresh-prove-observation   success   run 47778257435   event push
Push on main (CodeQL)     success   run 47778256705   event dynamic
```

The last entry requires a naming note. The run display name is `Push on main`,
its workflow name is `CodeQL`, its event is `dynamic`, and its actor is
`github-merge-queue[bot]`. It is the CodeQL code-scanning analysis that GitHub
starts when the default branch changes; it is not a workflow named "Push on
main" that triggers on the `push` event. This record preserves the observed
run name and workflow name so the trail is exact.

## 5. Terminal and decision

The Stage 2 evidence records the preregistered bound-8 run as `INFEASIBLE`
through `out_of_memory`, with no property verdict, no memory-leak verdict, and
no reported check result. The harness-reduction axis is closed. The B1 terminal
remains `INFEASIBLE` and is unchanged. The diagnostic did not open Phase F, did
not create a new formal obligation, and did not modify the pinned subject.

A larger resource envelope is not authorized by this record. Any next attempt
must be a separate, preregistered envelope-expansion experiment with a fixed
envelope and a host that meets it. There is no host-memory-triggered retry, and
this record does not authorize one.

## 6. Subsequent main advance

After the Stage 2 merge, `origin/main` advanced to
`cc73f55e1aafc391f33a9396ef994c12c4d31dd4` through pull request #1082, an
unrelated debt-marker cleanup that merged at `2026-12-07T09:18:40Z`. The merge
commit `cc73f55e` has parents `0ed458fd7f5018a7e410ce7ef8baf0f3cbed649b` and
`05365e206cfbf82cbf390a5c7de95e673e0a695b`. The Stage 2 merge commit remains
`0ed458fd`; the later advance does not alter this acceptance record. A later
NLID policy fix, pull request #1084, advanced main to 9e21cba3 and is
unrelated to Stage 2.

## 7. Verification method

The values above were checked against GitHub and against the local Git object
graph. The pull request, commit, and run queries were:

```text
gh pr view 1081 -R Archright/Axiom --json number,state,mergeCommit,mergedAt,headRefOid,url
gh api repos/Archright/Axiom/commits/0ed458fd7f5018a7e410ce7ef8baf0f3cbed649b
gh run view <run-id> -R Archright/Axiom --json status,conclusion,workflowName,headSha,event
gh api repos/Archright/Axiom/rulesets/27097366
git merge-base --is-ancestor 107fa704fb96dea0df0dab2e23b9f8c8d5f47887 0ed458fd7f5018a7e410ce7ef8baf0f3cbed649b
git merge-base --is-ancestor 8c9f8ae8d42ac9427c841f151fd2dd08782746d1 0ed458fd7f5018a7e410ce7ef8baf0f3cbed649b
```

The merge-group run identifiers were each queried with the `gh run view` form
above. The required-context list was checked in both
`config/policy/merge_admission.json` and the active `main` ruleset. The
merge-queue semantics used in Section 2 are documented by GitHub at the URLs in
Section 9.

## 8. Local documentation checks

The new evidence file passed both local documentation preflights before
submission. The docs text preflight reported `docs-text-preflight: OK (0
warning(s))`, and the document path validator reported that all documented
paths are valid.

## 9. References

- GitHub merge queue behavior:
  https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue
- `merge_group` event semantics:
  https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#merge_group
- Stage 2 preregistration: `docs/spec/serde_ap_enum_drop_elision_diagnostic.md`
- Stage 2 executed evidence:
  `docs/evidence/serde_ap_enum_drop_elision_diagnostic_2026-12-07.md`
- Resource-exhaustion contract: `docs/spec/proof_resource_exhaustion_contract.md`
- Predecessor formal-witness evidence:
  `docs/evidence/serde_json_ap_enum_formal_witness_2026-12-07.md`