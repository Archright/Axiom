# CI epoch record: bounded same-PR toolchain pin rotation (2026-12-15)

Nature: AGENTS.md section 2.5 CI epoch cutover record for one trust-boundary
script change, its hosting workflow, and the gate tests that pin the rule. The
required context names, workflow paths, producers, rulesets, `ciEpochId`,
production execution pin, and trust-surface manifest do not change.

Work branch: `ci/tws-bounded-rotation-2026-12-15`, based on `main` at
`42bcb0fb10d728f96382659733dc8a33b0261dd7`.

## 1. FREEZE (AGENTS.md section 2.5 step 1)

The freeze tag is `ci-frozen-2026-12-15-tws-bounded-rotation-pre`, an annotated
tag pushed to origin. Its tag object is
`56af6e508aa55e2f03804e79106e5ac6e5ee2b23` and its peeled target is the branch
base `42bcb0fb10d728f96382659733dc8a33b0261dd7`. The remote readback with
`git ls-remote` shows both the tag object and the peeled commit.

The frozen input blobs at that commit are the following. The trust-boundary
script is `7ec8e9daf5eeb2f645cc0ce8c4493b8a7f9ddd48`, the hosting workflow is
`cf66728cf4d9d7f48069695921b58f52d4eeb2db`, and the gate tests are
`6957f2c963854c8ed84ad5ec1af903ce204cb781`. The action body is
`49bd76e8ba620eaf825fb676b63acb0b01f393d1`, the Nim gate is
`937ce1f4103322de7bb45d556bbdbbe081b295bf`, and the cache publisher is
`576e290ce9e605d33c7b02f3bb251dcca3ea524f`. The authority files are the epoch
manifest `68606af5209e0f4e4932e3cda79601eab0bac77a`, the trusted writer set
`9ab25882cb41b1fc2e099a984de1b4bc23bba711`, the trust-surface manifest
`aa3a226ad1cf837f7b662896a7661c04aaf3fa40`, the merge admission policy
`b4183c06f6133e6dbc1433f2976fe4bed02cf003`, and the repository surface
`5f8ab1b61ac92b82765cc68c98805283170a3fc0`. The admission check workflow is
`5bd930f0a36c460f4aea683142acc2e281089b88`, which is also the production
execution pin, and the admission gate workflow is
`68d7b2ecf2ae31cf20d833ce4b9877321c2f6d66`.

The rollback basis is the frozen script and workflow blobs above. A rollback
restores exactly those bytes.

## 2. RECORD (step 2)

### 2.1 The deadlock this change removes

The toolchain pin atomicity guard landed in commit `3cfc6a7b2`, merged as
`320d6f62d` (pull request 1190, issue 1185). Its rule was that the cache
publisher's `TOOLCHAIN_PIN` commit must carry the same action tree as the
candidate and the same action tree as the PR or merge-group base. The second
half cannot be satisfied by any pull request that changes the action body,
because the pin must name a commit inside the pull request while the base can
only contain commits that already landed. The test at
`tests/ci/test_trusted_writer_set_gate.nim` line 574 encoded that behavior as
expected, under the name "a PR cannot self-pin against the base action tree".

The deadlock was latent rather than observed. No commit since `3cfc6a7b2`
changed `.github/actions/setup-axiom-toolchain/action.yml`, so no pull request
ever exercised the rule in the failing direction. The first action-body change
after the guard would have been structurally unlandable, and the next planned
change (architecture-scoped cache keys) is exactly such a change.

### 2.2 The narrowed rule

The rule is narrowed, not removed. The steady state is unchanged: when the pin
tree already equals the base action tree, the guard passes as before. When the
pin tree differs from the base tree, the guard now accepts the pin only if the
pin commit's parent carries the base action tree. That bounds the action-body
delta to exactly one commit, because the candidate body is already proven equal
to the pin body by the atomicity check that runs first. A multi-commit action
rewrite cannot be smuggled in by pinning the last commit, and a pin whose
parent tree is unreadable or different still fails closed with the existing
`toolchain_pin_not_in_base` reason code, now carrying the parent tree in the
message.

The parent-tree test is used instead of an ancestry test on purpose. The CI
checkout is shallow, so commit membership is not verifiable there, and the
guard has never verified membership, only content trees. Parent-tree equality
is the content-bounded form of the same property and is checkable with one
extra commit of history.

### 2.3 The fetch step

The hosting workflow fetched the pin commit with depth 1. The bounded rotation
branch reads the pin commit's parent, so the fetch now uses depth 2. The fetch
condition also changed: it now runs when the pin commit is present but its
parent is not, so a shallow window that ends exactly at the pin cannot leave
the parent permanently unreadable. A missing or unfetchable pin remains
fail-closed, and an unreadable parent fails closed inside the gate.

### 2.4 The tests

The test that encoded the deadlock is replaced by "a bounded same-PR rotation
passes against the base action tree", which asserts exit code zero and the new
bounded-rotation note. A new negative test, "a rotation pin whose parent action
tree is not the base fails", makes two action commits and pins the second, and
asserts the `toolchain_pin_not_in_base` violation. The existing stale-pin,
missing-pin, uses-ref, and steady-state cases are unchanged.

### 2.5 What does not change

The required context count stays at seven. The workflow path, job id, job
timeout, triggers, and producer are unchanged. The `ciEpochId` stays at `N+24`
and the production execution pin stays at `5bd930f0a36c460f4aea683142acc2e281089b88`.
The trust-surface manifest does not list either changed path, so this change
produces no `mismatch` reason. `config/trusted_writer_set.json` is unchanged,
so the writer set and its protected fields are unchanged. The ruleset and the
App are not modified by this change.

## 3. LOCAL AND TARGETED VERIFICATION (steps 6 and 7)

The shell gate was replayed locally against fixture repositories under Git
bash with the CI-pinned jq 1.7.1, whose release archive sha256 was verified
before use. Seven cases pass: baseline, stale pin, rotation without a base,
bounded rotation with a base, drift rotation, steady state, and a missing base.
The bounded-rotation case failed before the change and passes after it, which
is the direct reproduction of the deadlock.

A second harness replays the workflow's fetch step verbatim against genuinely
shallow clones, using a `file://` URL so that `--depth` is honoured. Six cases
pass: steady state, bounded rotation with the fixed condition, bounded rotation
with the old depth-1 condition (fails closed, the original deadlock), a pin at
the shallow-window edge with the old condition (fails closed), the same edge
with the fixed condition (passes), and a multi-commit drift (fails closed).
The harness asserts that its copy of the condition matches the workflow step
body, so the two cannot drift apart silently.

Additional local checks: `bash -n` over the changed script passes, the workflow
parses as YAML with one job and eight steps, every `run:` block in the changed
workflow passes `bash -n`, and the Nim gate test file compiles with `nim c`.
The Nim shell-gate suite cannot run on this Windows host because gawk reads
fixture files in text mode and appends carriage returns, which produces a
`tws_declared_job_not_observed` false positive on the unmodified baseline as
well; the same artifact is why the local replay judges the pin dimension from
the gate's own lines rather than the process exit code. CI on Linux is the
authority for the suite.

## 4. PRODUCTION ACCEPTANCE (step 9)

This change modifies two members of the App's `TWS_PINS`: the workflow blob and
the script blob. The pull request is therefore expected to hard-fail
`tws_pin_mismatch` on both paths until the human root rotates the Worker pins.
That red state is the documented step 1 of the rotation procedure in
`docs/agents/axiom_admission_verifier_ops.md` section 8, and it must not be
approved, bypassed, or reclassified.

The rotation is one deploy that updates both entries and bumps the `rev`
string. It is a human-root decision under ADR-0054, and execution may be
delegated only under a recorded point-in-time approval. After the deploy,
`GET /health` must return `ok=true`, the new `rev`, `app_id=5795152`, and
`mode=base-anchored`. The PR head is then re-evaluated, and the expected result
is `auto_admitted=true` with only `mismatch` reasons. The merge-group venue
must likewise report mismatch-only, and the landing goes through the normal
merge queue with no break-glass and no `--admin`.

The new blobs to pin are the workflow
`5ae68ed8450cf4f3450fd237c626c3d15e161458` and the script
`6c9ce40f37e45306878234913c15fc24f4187e83`. The action body and the Nim gate
are unchanged, so their pins stay at `49bd76e8ba620eaf825fb676b63acb0b01f393d1`
and `937ce1f4103322de7bb45d556bbdbbe081b295bf`.

## 5. SCOPE BOUNDARY

This record claims only that a same-PR action-body rotation is landable again
and that the guard still bounds the action delta to one commit. It does not
claim the architecture-scoped cache key change, which is a separate follow-up
and will exercise the bounded rotation path for the first time in production.
