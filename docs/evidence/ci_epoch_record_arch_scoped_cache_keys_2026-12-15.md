# CI epoch record: architecture-scoped cache keys (2026-12-15)

Nature: AGENTS.md section 2.5 CI epoch cutover record for one action-body
change and the workflow pins that execute it. The required context names,
workflow paths, producers, ruleset, `ciEpochId`, production execution pin, and
trust-surface manifest path list do not change. This is the first change to
exercise the bounded same-PR rotation lane that landed in pull request 1288.

Work branch: `ci/arch-scoped-cache-keys-2026-12-15`, based on `main` at
`ec3ffeb736f4aa613066caed0df8141d27f3e491`.

## 1. FREEZE (step 1)

The freeze tag is `ci-frozen-2026-12-15-arch-scoped-cache-keys-pre`, an
annotated tag pushed to origin. Its tag object is
`9a03974069485cdc5f4563ec0947d1557e562bdd` and its peeled target is the branch
base `ec3ffeb736f4aa613066caed0df8141d27f3e491`.

The frozen input blobs at that commit are the following. The action body is
`49bd76e8` (tail of its blob id); the ci-cache-publisher workflow blob is
`576e290ce9e605d33c7b02f3bb251dcca3ea524f`, and the admission gate workflow
blob is `68d7b2ecf2ae31cf20d833ce4b9877321c2f6d66`. The architecture anchor test is
`222f95aa8289b225eba2adb87320359af06e64ea`. The trusted-writer-set script is
`6c9ce40f37e45306878234913c15fc24f4187e83` and its hosting workflow is
`5ae68ed8450cf4f3450fd237c626c3d15e161458`. The authority files are the epoch
manifest `68606af5209e0f4e4932e3cda79601eab0bac77a` and the trusted writer set
`9ab25882cb41b1fc2e099a984de1b4bc23bba711`. The trust-surface manifest is
`aa3a226ad1cf837f7b662896a7661c04aaf3fa40`.

The rollback basis is the frozen action body and publisher blobs above. A
rollback restores exactly those bytes and the frozen pin set.

## 2. RECORD (step 2)

### 2.1 The defect this change removes

The A-layer cache key did not bind the runner architecture for the `full` and
`runtime` scopes. Only the `nim` scope bound `RUNNER_ARCH`. The comment at the
keygen step asserted that this was safe because "every runner in this repo is
x64". That claim was false: `runner-pool-acceptance.yml` runs
`candidate-build-arm` and eight `gateway-shard` jobs on
`vars.CI_RUNNER_MAP.arm64`, both invoking this action with the default
`provision-scope: full`.

The consequence is measured, not inferred. Run `49227536740` (workflow
dispatch, 2026-12-14): the x64 `ci-bootstrap` job and the arm64 `gateway-shard`
job derived the identical A key
`axiom-a-Linux-8497f84b2b8334c4-f3590395c77ccf34-0dbefd1a...`. The arm job
restored that entry, and then:

- `AXIOM_CACHE_A_VERIFY: FAIL` for z3 (`restored z3 != 4.13.3`), nim
  (`restored nim != 2.2.10`) and lean (`restored lean != 4.33.0`), followed by
  `DISCARDED -- native install runs`;
- `AXIOM_CACHE_B_PROBE: FAIL -- restored bin/ax|gate_hook|precompile_gates|
  install_ax_cas provenance != trusted tree 39dd2a2af4fa (SourceCoherence
  FATAL)`, followed by `DISCARDED -- native build runs`.

So the arm path paid the full restore cost, obtained nothing usable, and still
ran a cold build. That is the wall-clock loss this change targets. It is also a
fail-open-adjacent shape in the key namespace: a cross-arch payload could be
restored by any future consumer that looked only at key equality (today the
A_VERIFY and B_PROBE gates catch it, which is why this was a performance defect
and not a correctness escape).

### 2.2 The narrowed rule

Binding the arch into every scope is the minimal structural fix. The payload
under `~/.nimble`, `~/.choosenim`, `~/.elan` and `~/.local/bin` is native:
compiled binaries and a compiler tree, never a portable artifact. A key that
omits the arch asserts a portability the payload does not have. The `nim` scope
already made this judgement; this change applies the same judgement to `full`
and `runtime` rather than special-casing the scope that failed.

The B layer inherits the arch through `a_fp = sha256(a-key)`, so the B
generation also moves. No separate B change is needed, and B cannot pair an
x64 payload with an arm expectation.

An unknown or empty `RUNNER_ARCH` now fails closed with a GitHub error
annotation. Without that guard an empty arch segment would silently recreate
the exact arch-blind key that produced the failure above, so the guard is part
of the fix, not a convenience.

### 2.3 What does not change

The key formula's other components are byte-identical: the prefix and test
namespace handling, `gcc_fp`, `glibc_fp`, `script_hash`, the B closure digest,
`recipe_hash`, and the path set per scope. The `nim` scope's key shape is
unchanged because it already contained `RUNNER_ARCH`.

The action body is in `script_hash`, so this change rotates every A and B key
exactly once on landing. That one-shot cold is the documented cost of any
action-body change and is not a regression introduced here.

The required context count stays at seven. The workflow paths, job ids,
`ciEpochId` `N+24`, the production execution pin
`5bd930f0a36c460f4aea683142acc2e281089b88`, and the trust-surface manifest path
list are unchanged.

## 3. TOMBSTONE (step 3)

The arch-blind `full` and `runtime` key shape is retired. There is no
compatibility shim: a pre-change entry cannot be addressed by the post-change
action because its key lacks the arch segment. Those entries age out under the
platform retention policy. No required check, trust gate, or verification
dimension is removed or weakened by the retirement.

## 4. PIN ROTATION SCOPE (step 5)

This change rotates the toolchain pins that must point at the new action body.

The `ci-cache-publisher.yml` pin (`TOOLCHAIN_PIN` and both `uses:` refs) is
rotated in the commit after the action body, to
`c73be35b01041528e0e0882a4bc4b89377466472`, because the trusted-writer-set gate
requires the pin's action tree to equal the candidate tree (the steady state)
or to be a bounded same-PR rotation whose parent carries the base tree. This
change is a single action-body commit followed by the pin rotation, so it is
exactly the bounded rotation case.

The `admission-gate-v2.yml` pin at `closure-deriver` is a different case and is
also rotated. It pins an older body (`70eb6f01`, action blob `f927e6af`) whose
`nim`-scope key already bound the arch, and its job runs x64 only. The reason
to rotate it is not the arch correctness of that call site but key unification:
leaving it on an old body means the local `nim`-scope callers derive a
`script_hash` from a different action body than the pinned one, which is a
latent second generation. Rotating it in the same commit keeps one action body
in effect across the workflows that invoke the action, which is the atomic
binding update this protocol requires.

## 5. LOCAL AND TARGETED VERIFICATION (steps 6 and 7)

The keygen step was extracted from the action YAML and executed verbatim
against a real git fixture under Git bash, with the same environment contract
the CI provides. Five cases were measured:

| case | `RUNNER_ARCH` | exit | A key arch segment |
|---|---|---|---|
| x64 | `X64` | 0 | `axiom-a-Linux-X64-...` |
| arm64 | `ARM64` | 0 | `axiom-a-Linux-ARM64-...` |
| arm32 | `ARM` | 0 | `axiom-a-Linux-ARM-...` |
| unset | (empty) | 1 | fail-closed annotation |
| unknown | `MIPS` | 1 | fail-closed annotation |

The three accepted arches produced three distinct A keys and three distinct B
keys from the same fixture, which is the direct demonstration that the arch
reaches the B generation through `a_fp`.

Additional local checks: `bash -n` passes over the extracted keygen step; the
action YAML parses with 23 steps and every `run:` block passes `bash -n`;
`nim check` over the edited architecture anchor test exits zero; and the added
lines contain no non-ASCII characters other than none (the em dash that
appeared in a first draft of the header was replaced with ASCII).

The architecture anchor test gained case `(k16)`. It asserts that the `full`
scope binds the arch, that `X64` and `ARM64` yield different A and B keys, and
that both an unset and an unknown arch fail closed. The test harness's
`keygenEnv` now injects `RUNNER_ARCH`, because the guard makes it a required
input for every run.

The Nim test suite itself cannot be executed on this Windows host: the
hermetic build config resolves source paths through a POSIX-only `sha256sum`
invocation and fails before the suite starts. The unmodified baseline fails
identically, so this is a pre-existing host artifact, not a property of this
change. CI on Linux is the authority for the suite, and the harness above is
the local equivalent for the changed behavior.

## 6. PRODUCTION ACCEPTANCE (step 9)

This change modifies one member of the App's `TWS_PINS`: the action body blob
`49bd76e8` becomes the new action blob. The pull request is therefore expected
to hard-fail `tws_pin_mismatch:.github/actions/setup-axiom-toolchain/action.yml`
-- and, because the action body is also a trust-surface manifest path, the App
also reports `mismatch:.github/actions/setup-axiom-toolchain/action.yml` -- until
the human root rotates the Worker pin.

That red state is step 1 of the rotation procedure in
`docs/agents/axiom_admission_verifier_ops.md` section 8 and must not be
approved, bypassed, or reclassified.

The rotation is one deploy that updates the action-body entry and bumps the
`rev` string, executed by a delegated executor under a recorded point-in-time
human-root approval. After the deploy, `GET /health` must return `ok=true`, the
new `rev`, `app_id=5795152`, and `mode=base-anchored`.

Because `main` still carries the old action body while the PR head carries the
new one, the bounded transition lane is required exactly as in the pull request
1288 landing: `TWS_PREVIOUS_PINS` must list the four pre-rotation pins and
`TWS_TRANSITION_NOT_AFTER` must be set to a bounded window (never more than 72
hours), or the App is base-anchored on the old bodies and reports
`tws_main_pin_mismatch`.

The new action body is introduced by commit
`c73be35b01041528e0e0882a4bc4b89377466472`; its action blob is
`72523a3a4ae8b1ab6644c9927306fb98d86501af`, re-derivable with
`git rev-parse c73be35b:.github/actions/setup-axiom-toolchain/action.yml`.
Every rotated pin names that commit, not the commit that carries the rotation,
so the pin is a genuine bounded same-PR rotation: the pin commit's parent
carries the base action tree (`49bd76e8`) and the pin commit carries the
candidate action tree (`72523a3a`).

### 6.1 Transition deploy, as executed

The executor deployed the rotated Worker at 2026-12-15T16:32Z. The deploy
produced version `69c1c685-91dd-4a93-9f0b-139728c7a9df`; `GET /health` returned
`ok=true`, `rev=2026-12-15.3-arch-scoped-cache-keys-1291`, `app_id=5795152`, and
`mode=base-anchored`. The Worker test suite passed with 45 checks.

The transition lane was armed in the same deploy: `TWS_PREVIOUS_PINS` lists the
four pre-rotation pins (workflow `5ae68ed8`, action `49bd76e8`, script
`6c9ce40f`, gate `937ce1f4`) and `TWS_TRANSITION_NOT_AFTER` is `1797611418`,
which is 2026-12-18T16:30:18Z, exactly 72 hours after the deploy and therefore
inside the bound in section 8.1 of the ops runbook.

The armed window is what lets the App accept the old action body on `main` while
the pull request head carries the new one. Only the action-body entry differs
between `TWS_PINS` and `TWS_PREVIOUS_PINS`; the other three entries are equal,
so the window cannot excuse an unapproved change to any other producer.

## 7. SCOPE BOUNDARY

This record claims only that the A and B cache keys bind the runner
architecture in every scope, that the B generation follows the A generation,
and that an unknown arch fails closed. It does not claim any cache hit-rate or
wall-clock improvement as a measured outcome: the arm path stops restoring an
x64 payload and stops paying for a discarded restore, which removes work, but
the size of that removal on the critical path is a separate measurement with
its own evidence.

It also does not claim the Step 2 or Step 3 cache work. The bounded same-PR
rotation lane is exercised for the first time by this landing, which is why the
pin rotation above is recorded in the same epoch record rather than treated as
routine maintenance.
