# Rotation allowlist preregistration — carrier accounting (A28)

On 2026-12-17, the owner approved the exact two-path amendment for PR #1310. The [verbatim response is recorded on the PR](https://github.com/Archright/Axiom/pull/1310#issuecomment-7798503596); its English translation is “Approve both paths (Recommended).” The authority and limits of that decision are recorded in [ADR-0025 Amendment A28](../adr/0025-gateway-landing-authority.md#amendment-a28-2026-12-17). This preregistration records the failed candidate separately from the validation obligations for its replacement.

## Measured queue refusal

The [failed admission run](https://github.com/Archright/Axiom/actions/runs/49893130593) was run `49893130593`, attempt one of the `merge_group` venue. The [verdict job](https://github.com/Archright/Axiom/actions/runs/49893130593/job/153763148332), job `153763148332`, reported `ROT_ALLOWLIST` on 2026-12-16 at 20:14:42 UTC. It judged the following Git objects:

- The product head was [`4dee2f847d90d3637aa2123e30bf7724f97a9036`](https://github.com/Archright/Axiom/commit/4dee2f847d90d3637aa2123e30bf7724f97a9036).
- The event base was [`0a8f28e12dcf4eba2b2de3bb73156a83a2ec562c`](https://github.com/Archright/Axiom/commit/0a8f28e12dcf4eba2b2de3bb73156a83a2ec562c).
- The tested queue commit was [`98f3532e799b1f836072afc96e137f5e072b97bb`](https://github.com/Archright/Axiom/commit/98f3532e799b1f836072afc96e137f5e072b97bb), and its tree matched the rederived candidate tree.

The job logged Git `SL-02 L1 OK` for identity binding and `SL-02 L2 OK` for the digest and member blob cross-check, with 878 members at the product head. The verdict interlocked the closure change with a valid old anchor (`oldAnchorOk=true`) and a valid new anchor (`newAnchorOk=true`). The only failing rotation condition was the allowlist (`allowlistOk=false`); its equivalent `subjectDeltaZero` field was also false.

## Independent enumeration on current main

At main [`d38392c458a8c48281f838730d39c87256c3c3d6`](https://github.com/Archright/Axiom/commit/d38392c458a8c48281f838730d39c87256c3c3d6), `git merge-tree --write-tree` with the product head produced the conflict-free tree `7df99707af1a07cfbae9ddc86b83ba651e1d6da8`. The diff from main to that tree contained the same five paths as the failed job. The membership comparison used main's `trustedCheckerTreeClosure` and the existing rotation companion registrations:

- `src/cli/axiom_engine.nim` and `src/verification/obligation/candidate_eligibility.nim` are existing closure members whose product changes correct the wave-facing unit identity.
- `config/trusted_checker_closure.json` is the existing formal pin. The generated type registry at `src/generated/type_registry_metadata.json` is already an A6 companion.
- Only `tests/unit/candidate_eligibility_test.nim` is outside the existing allowlist. It retains the carrier-to-examined projection, plain record, rule-S exclusion, non-proof class, and determinism cases in their native suite.

The approved additions are that exact test path and this exact preregistration path. No other path or pattern is added. The GitHub branch update merged the same main commit into the published product head, preserving both parent histories and materializing the independently checked tree.

## Verification and landing obligations

Run the unmodified product suite and the A28 merge CLI tests. The measured five-path product delta and the nine-path amended candidate must both qualify against the amended predicate with valid old and new anchors. Nearby filenames and a non-member production path must still fail the rotation allowlist. The amendment must be inert on NORMAL, and the stale head pin must still fail at the verdict boundary with `ROT_NEW_PIN`.

Derive the closure and re-anchor it with the formal pin writer, preserving membership and updating only the two product members and `src/cli/merge_cli.nim` against main. The exact pushed revision must pass the repository's tracked pre-push checks. The [GitHub branch update procedure](https://docs.github.com/en/rest/pulls/pulls#update-a-pull-request-branch) preserves history, and the [GitHub merge queue](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue) remains the landing authority.

As with A27, the base-built judge cannot use the new allowlist before it lands. Its local trust-surface observation for `merge_cli.nim` is advisory under ADR-0054, while the App and GitHub required checks remain authoritative. Do not arm on an App hard fail or expand this amendment if another outside path is observed. No manual landing, ruleset change, or bypass is authorized by this record.
