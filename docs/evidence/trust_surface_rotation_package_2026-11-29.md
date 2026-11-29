# Trust-surface rotation package -- Idea 1 (producer uploads `bin/ax`) (2026-11-29)

> **Created**: 2026-11-29
> **Scope**: packages the *rotation decision* for Idea 1 of
> [readiness_payload_critical_path_2026-11-29.md](readiness_payload_critical_path_2026-11-29.md)
> without executing it, and pins a numeric break-even threshold so the decision is not re-argued
> subjectively later.
> **Status**: documented, NOT executed. The threshold is not met today (§4).

## Why this is one PR

The two documents are the same measurement read from the cost side and from the rotation side: the
first measures what the duplicate compile costs per batch, the second prices what it would cost to
stop duplicating it. They cross-reference each other, and the merge queue is serial, so each
additional PR costs one full batch round trip (350-600 s of queue wall clock). Keeping them
together costs one queue slot; splitting costs two. Isolation is not lost: this PR touches only two
new files under `docs/evidence/`.

## §1. What would need to change

One file: `.github/workflows/axiom-operational-slice.yml`.

- the `axiom-operational-slice` job (producer, `:46`) adds `bin/ax` to the artifact it already
  uploads (`:284`, `:303`);
- the `readiness-payload` job (`:463`) downloads it inside supply verification instead of running
  the cold-lane `make ci-compile -j4`, keeping the `sha256sum` binding at `:189` and the
  `manifest.binary.sha256` assertion at `:211` unchanged.

Nothing else. No pin file, no epoch file, no ruleset change in the in-repo surface. The cost is
entirely in the out-of-repo ceremony of §3, because the workflow is a trust-surface path.

## §2. What rotation class this is - the machine facts, not the prose

### §2.1 Cache keys are not bound to any workflow blob

Seven `actions/cache` sites exist, and the `key:` each one consumes:

| site | layer | key expression | key line |
|---|---|---|---|
| `.github/actions/setup-axiom-toolchain/action.yml:416` (restore) | A | `steps.keygen.outputs.a-key` | `:419` |
| `.github/actions/setup-axiom-toolchain/action.yml:542` (restore) | B | `steps.keygen.outputs.b-key` | `:554` |
| `.github/actions/setup-axiom-toolchain/action.yml:1403` (save) | A | `steps.keygen.outputs.a-key` | `:1406` |
| `.github/workflows/ci-cache-publisher.yml:459` (lookup-only) | B lane | `steps.keygen.outputs.b-key` | `:471` |
| `.github/workflows/ci-cache-publisher.yml:483` (save) | B lane | `steps.keygen.outputs.b-key` | `:495` |
| `.github/workflows/ci-cache-publisher.yml:732` (lookup-only) | B base | `steps.base-keygen.outputs.b-key` | `:744` |
| `.github/workflows/ci-cache-publisher.yml:768` (save) | B base | `steps.base-keygen.outputs.b-key` | `:780` |

Key composition, all in `action.yml`:

```
script_hash = sha256(action.yml + nimble.lock)                       :253
b_identity  = sha256(sorted(
                "src-universe " + sha256(src/** minus src/generated/*)
                + 17 fixed files                                   :334-363
              ))                                                   (b_identity := :363)
recipe_hash = sha256(Makefile config.nims config/effects.nims
                     src/gate/config.nims)                          :371
a_fp        = sha256(a_key)                                          :372
b_key       = "axiom-b-" + b_identity + "-" + recipe_hash + a_fp      :373
```

The 17 fixed files (`:336-355`): `axiom.nimble`, `lean-toolchain`, `proofs/proof_witness.json`,
`proofs/lean-toolchain`, `config/gates.manifest.toml`, `config/gates.waiver.toml`,
`config/templates/good_plan.md`, `config/templates/bad_plan_missing_stage.md`,
`config/templates/bad_plan_no_tasks.md`, `data/axiom_catalog.json`, `data/command_policy.json`,
`data/stateless_whitelist.json`, `data/policy_manifest.json`, `data/feature_manifest.json`,
`data/i18n/ko.json`, `docs/spec/spec_registry.json`, `tools/ci/smoke_test.nim`. `.github` is
absent from that list. (`AGENTS.md`, `docs/agents/architecture.md` and
`docs/agents/rules_workflow.md` also enter the digest, but only as an `empty`/`nonempty` marker,
not as a hash.)

So: **no `key:` input anywhere hashes a workflow blob.** The only file-level input that can move a
key is the composite action file itself, through `script_hash` -> `a_key` -> `a_fp` -> `b_key`.
A change confined to `.github/workflows/**` moves **zero** key inputs.

### §2.2 Measured counter-evidence

[docs/evidence/pr517_provision_scope_landing_2026-11-27.md](pr517_provision_scope_landing_2026-11-27.md)
records PR #517 changing `.github/workflows/admission-gate-v2.yml` (doc `:13`), and §3 (`:56-66`)
records the resulting restore: `script_hash` is computed from the workspace `action.yml`, not from
the pinned remote bytes, and the run logged `AXIOM_CACHE_A_RESTORE: exact-hit=true` on
`axiom-a-nim-...-cbb80a6a...` (`:66`, `:77`). The A layer hit exactly while a workflow file in the
PR had changed. (`:78` also records the B layer as `exact-hit=` empty on that PR - a miss by
design, inert because the deriver does not consume B outputs. That is a second, independent data
point that the B key is not keyed on workflow bytes.)

### §2.3 The policy rule that forbids the opposite

`docs/agents/ci_epoch_cutover.md:19` states, as an absolute prohibition, that the `ciGeneration`
value must never be bound to a cache key, a reuse record, or a verdict identity in any form. Binding
it would make a generation cutover change reuse decisions, which inverts the purpose of the cutover.
So "make the cache key include the workflow generation" is not an available design; the rotation is
required to leave keys untouched, and it does.

### §2.4 Pin axis: empty

Only `admission-check.yml` is a callee of the pin. `tools/ci/epoch_transaction_gate.nim:28-33`
splits the rule explicitly: `G2a` for the **pinned** engine (`admission-check.yml`, the pin's blob
target) requires `{TWS record path, manifest pin VALUE}` to advance in the same commit; `G2b` for
**non-pinned** engines (`certificate-mint.yml`, `runner-pool-acceptance.yml`) does not touch the
TWS/pin at all. The 3-way equality is re-verified at HEAD (`:388-391`, `:415-433`).

`axiom-operational-slice.yml` and `admission-gate-v2.yml` are **not** callees. Therefore
**zero pin fields move**: `config/trusted_writer_set.json` `trustedAdmissionWorkflowSha` stays, and
`config/policy/epoch_manifest.json` `productionExecutionPin` stays.

Machine evidence that the pin is a *callee-only* axis, not a "workflow changed" axis: four landing
commits each touch exactly one file, `admission-gate-v2.yml`, and none of them moves the pin -
`74b56932` (11 insertions), `b0030664` (10 insertions, 1 deletion), `d535252c` (1 insert, 1 delete),
`c6ac9bf6` (2 insertions, 2 deletions). If any workflow edit moved the pin, `admission-gate-v2.yml`
would be a pin input and these four could not have landed without it.

### §2.5 What is left: break-glass, enforced every time

`docs/agents/axiom_admission_verifier_ops.md:35-36` fixes the mechanics: the trust-surface manifest
is read from `B_mg` and **never** from `G`, and every listed blob path is compared `blob(G) ==
blob(B_mg)`. There is no exception list and no comment filter - a comment that says "this is only
a cache-plumbing change" does not make the comparison pass. The path list is manifest-declared
(18 paths as of 2026-11-20, the count deliberately not hardcoded), and
`axiom-operational-slice.yml` is one of them.

So one human delegation comment and one ruleset bypass pair are unavoidable regardless of pin
movement. That is the entire cost of this rotation.

### §2.6 Current pin values, for reference

| field | value | source |
|---|---|---|
| `ciEpochId` | `N+11` | `config/policy/epoch_manifest.json:2` |
| `productionExecutionPin` | `433be3c34c51cfc3fc6f8741009135cfa5906a03` | `config/policy/epoch_manifest.json:28` |
| `trustedAdmissionWorkflowSha` | `433be3c34c51cfc3fc6f8741009135cfa5906a03` | `config/trusted_writer_set.json:41` |

## §3. Cost of one rotation, in observable units

| unit | observable | evidence |
|---|---|---|
| PR count | 2 round trips: 1 workflow PR + 1 evidence PR | this PR's structure; each round trip is a serial batch |
| human delegation | 1 MUST-T2a per-PR delegation comment | PR #521: comment `2026-11-27T06:10:13Z`, merged `06:10:33Z` (20 s from comment to merge) |
| ruleset PUT pair + restore | 4 PUTs: bypass on `27097366` and `27525972`, then bypass off both | pr517 §2.1-§2.2 (`:35-56`) |
| ledger row | 1 row appended to `data/ci_optimization/rule_suite_bypass_ledger/ledger.jsonl` | 38 rows currently, range `2026-11-17T01:50:38+09:00 .. 2026-11-28T23:00:29+09:00` |
| evidence PR | 1 more file under `docs/evidence/` recording the landing | pr517 itself |

Observed history for the bypass path: it has been exercised continuously - 38 ledger rows over 12
days. Two consecutive landings `18 min 39 s` apart: PR #214 -> `f943c424`
(`2026-11-19T15:14:17Z`), PR #215 -> `64d0fe2e` (`15:32:56Z`). That is the *machine* latency
floor, not the human latency. PR #521 shows the ceiling compressible to seconds when the operator is
already at the keyboard: a 1-file, 1+/1- change whose delegation comment at `06:10:13Z` became a
merge at `06:10:33Z`.

Both rulesets are currently `bypass_actors: []` with `current_user_can_bypass: never` (read back
for `27097366` `main` and `27525972` `main-admission`), and both carry `admission-check` as a
required context, so both must be manipulated and both restored.

## §4. Break-even threshold (the deliverable)

**Rule.** The **floor** for accepting a rotation is: the change must save more than one full PR
round trip of steady-state wall clock, i.e. **more than 600 s**, or it must remove a failure mode
that costs more than that per occurrence.

**Applied to Idea 1.** Idea 1 saves ~95 s **only on cold-cache events** and ~0 on warm batches.
Per-batch savings cannot justify it, because a warm batch saves nothing and the rotation is paid
once either way. It must be justified by **expected cold events per year**:

```
cost of one rotation (wall clock)     ~600 s      (derived: 2 PR round trips at 350-600 s each,
                                                   plus one human delegation, whose latency is
                                                   not recorded anywhere - see Not claimed)
saving per cold event                 ~95 s       (274 s -> ~167 s, minus 5-15 s upload)
break-even count                      600 / 95 = 6.3 events
threshold                             MORE THAN 6 cold events per year
```

Two inputs are **derived estimates, not measurements**: the `600 s` floor (assembled from observed
batch round trips) and therefore the `6` events-per-year figure. Both are shown as arithmetic so a
reader can substitute their own numbers; if a round trip is really 350 s, the threshold falls to
`2 x 350 / 95 = 7.4`, and if it is 600 s per PR, the threshold rises to `12.6`.

**The repo's own precedent points the other way.** `pr517_provision_scope_landing_2026-11-27.md:89`
records that the landing "**consumed one rotation**" and that "**that cost exceeds the 52 seconds
this PR saved**". That is a 52 s saving rejected as insufficient by the same accounting. Idea 1's
~95 s is larger, but it is conditional on a cold event, which makes it strictly weaker as a
justification, not stronger.

A second precedent for the ceremony being non-optional and not always one-shot: `7f3424cca` rotated
`admission-check.yml` for a **5-line** delta (5 insertions in that file, plus the manifest value and
the TWS record) and still needed a second PR, `c60daacd` (PR #260), to re-rotate the `uses:` pin.
One conceptual change, two rotations.

## §5. Why the package is documented but NOT executed

The threshold is not met today. Executing the rotation consumes one rotation unit that the repo's
own evidence says costs more than it saves at this delta (52 s was rejected; 95 s conditional on a
cold event is the same order of magnitude), while the pin axis is empty and therefore contributes
nothing on the pin side of the cost - the entire price is break-glass plus human delegation. Landed
now, the change would buy ~95 s on an unknown fraction of batches and spend a scarce ceremony that
the next `src/`-driven cache move might need more. So the honest deliverable is the decision
package plus the threshold, not a landing: it converts a recurring subjective argument into one
number to watch.

## §6. Rollback trigger

If it is ever landed: on the first post-landing `merge_group` run, **any of the 7 required checks
red -> revert the workflow commit immediately**. Do not re-enqueue, do not arm auto-merge, do not
"wait for a retry". Never add a job to fix it: the slot budget (§8 of the companion document) has
exactly one spare slot and a repair job spends it.

## Not claimed

- The **350-600 s per-PR round-trip figure is derived** from observed batch wall times, not from a
  dedicated measurement of PR-open-to-merge latency.
- **PR open -> merge duration is not recorded anywhere in the repo**, so the human-latency term in
  the rotation cost is entirely unquantified. The 20 s in PR #521 is comment-to-merge, not
  open-to-merge, and is reported as the machine floor only.
- **The cold-event frequency is unknown.** That is exactly why the threshold is stated as a rule
  with a variable (`> 6 per year`) rather than as a go/no-go verdict.
- The **HTTP status returned when only one of the two rulesets is bypassed was not verified** in
  this session and is therefore not asserted here. What is asserted is only what can be read back:
  both rulesets currently have `bypass_actors: []`, `current_user_can_bypass: never`, and both
  require `admission-check`.
- **No measurement of Idea 1 itself.** The ~167 s target and the -92..-102 s net are arithmetic,
  not a run of a modified workflow.