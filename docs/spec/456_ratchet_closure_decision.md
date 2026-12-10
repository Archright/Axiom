# 456 — Ratchet enforcer closure membership decision

> **Status**: Research / design record for human-architect decision. **READ-ONLY
> artifact** — no code, config, epoch, or pin is changed by this document. It
> re-measures the facts, frames the two owner options (A: add as closure key +
> epoch rotation; B: record an exclusion rationale), and states the recommended
> option and landing lane.
> **Issue**: #456 (milestone "Architect execution queue (trust-surface / epoch /
> contract)").
> **Authored**: 2026-11-30. Repo state measured at `HEAD = 940ddf0e`
> (`origin/main`, `Main`), epoch `N+11`.
> **Terms**: see `docs/agents/ci_epoch_cutover.md` (`ciGeneration` vs
> `executionEpoch` vs queue-journal epoch) and
> `docs/agents/authority_invariant_protocol.md` (§2.6). Normative epoch rules:
> AGENTS.md §2.5 / §2.6; `docs/adr/0042-trust-epoch-closure-split.md`;
> `config/trusted_writer_set.json` pathSetDigest contract comment.
>
> **Predicate note (2026-12-10, #1184)**: the quoted manifest purpose in §F12 is
> historical. Under ADR-0054 §4, plain App-manifest paths are mismatch-only
> auto-admit. The load-bearing hard fail for option (A) is
> `tws_protected_field:pathSetDigest` in `config/trusted_writer_set.json`, so
> the break-glass/epoch lane conclusion below still holds.

---

## 0. What this document does NOT decide

It does **not** decide whether `debt_integrity_gate.nim` is trustworthy — that
is already true by human review (issue #465 tightened it and landed). The
decision is whether the **enforcement boundary** (the trusted-checker closure)
should include the component that turns a debt measurement into a merge-blocking
verdict, and if so, whether that is paid as one atomic epoch rotation.

---

## 1. Verified facts (re-measured, commands + output)

All commands run from the repo root on Windows PowerShell 5.1 at
`HEAD = 940ddf0e`.

### F1 — closure key count = 891

```powershell
(Get-Content config/trusted_checker_closure.json -Raw | ConvertFrom-Json).trustedCheckerTreeClosure.PSObject.Properties.Name.Count
# 891
```

### F2 — the enforcer is NOT a closure key (grep count 0)

```powershell
(Select-String -Path config/trusted_checker_closure.json -SimpleMatch '"src/gate/runners/debt_integrity_gate.nim"').Count
# 0
```

### F3 — the declared `pathSetDigest` is reproducible from the 891-path set

The canonical preimage (from `src/core/policy/rotation_closure_facts.nim:202-239`)
is `domain "\n" p1 "\0" p2 "\0" … pn "\0"`, digest = `domain ":" sha256Hex(preimage)`,
paths byte-sorted:

```powershell
$j = Get-Content config/trusted_checker_closure.json -Raw | ConvertFrom-Json
$ps = $j.trustedCheckerTreeClosure.PSObject.Properties.Name | Sort-Object
$pre = "axiom.trusted-checker-closure.path-set.v1`n" + (($ps | ForEach-Object { $_ + [char]0 }) -join "")
([System.Security.Cryptography.SHA256]::Create().ComputeHash([System.Text.Encoding]::UTF8.GetBytes($pre)) | ForEach-Object { $_.ToString('x2') }) -join ""
# 757310d4a25aa4b2a07320465992892badca9856543656e7722cb3f17e819820
```

### F4 — declared anchor matches F3

```text
config/trusted_writer_set.json:48
"pathSetDigest": "axiom.trusted-checker-closure.path-set.v1:757310d4a25aa4b2a07320465992892badca9856543656e7722cb3f17e819820"
```

F3 == F4: the anchor is coherent with the 891-path set today.

### F5 — scope of the gap under `src/gate/runners/`

```powershell
(Get-ChildItem src/gate/runners -Filter *.nim -File).Count   # 76
```

Closure members under `src/gate/runners/` (9): `binary_freshness_gate`,
`conflict_marker_gate`, `decision_binding_gate`, `delegation_enforcer`,
`fail_secure_state`, `gate_hook`, `golden_master_gate`, `hotspot_coverage_gate`,
`trust_commit_scope_gate`. `debt_integrity_gate` is not among them.

> Note: the issue body says "77 files"; the measured count of `*.nim` files is
> **76**. The "only 9 are members" claim is exact.

### F6 — the classification short-circuit that makes the gap real

`src/cli/merge_cli.nim` (current `HEAD`, lines 1214-1220):

```nim
result.check.closureChange = (derivedM != derivedB)
if not result.check.closureChange:
  result.qualification = rqNormal
  result.check.allowlistOk = true
  result.check.subjectDeltaZero = true
  return
```

`rotationAllowlistOk` is only consulted **after** this early return. Because
`debt_integrity_gate.nim` is not a closure member, a PR that rewrites it does not
change `derived(M)` vs `derived(B)`, so `closureChange = false`, the PR is
classified `rqNormal`, and the rotation ladder never runs. **Confirmed**: the
enforcer is editable by an `rqNormal` PR.

> Rebase note: the issue cites `src/cli/merge_cli.nim:1126-1131`; on current
> `main` the same short-circuit is at **1214-1220** (the file grew since the
> issue was filed; the logic is unchanged).

### F7 — the enforcer is CONTROLLED in repository_surface, not FROZEN

```powershell
$j = Get-Content config/repository_surface.json -Raw | ConvertFrom-Json
$j.classes.CONTROLLED -contains 'src/gate/runners/debt_integrity_gate.nim'   # True
```

Policy `v98` (2026-11-13, `policy/surface-v98-debt-integrity-reauth`) re-authorised
this exact path to CONTROLLED, carved out of the `src/gate/**` FROZEN glob under
the `gate-infra` `frozenExceptions` group. **The issue comment's claim that
`src/gate/**` is FROZEN (and therefore that the file "cannot be edited by an agent
PR") is stale** — the file is CONTROLLED and legally editable by a normal PR.

This matters: editing the file is **already allowed**; the gap is that editing it
is **not pinned** (not a closure member), so it neither trips admission nor forces
a rotation. The risk is not "an agent is blocked"; the risk is "an agent is *not*
stopped from silently weakening the gate".

### F8 — the enforcer's import chain (a static walk; deriver is the authority)

Using the deriver's own import-resolution rules against the working tree, the
non-member files reachable from `src/gate/runners/debt_integrity_gate.nim` are:

```text
src/gate/runners/debt_integrity_gate.nim   (entry, non-member)
src/gate/lib/debt_scanner.nim              (non-member)
src/core/debt/debt_integrity.nim           (non-member)
```

`debt_scanner` imports `core/utils/debt_params`, `core/axiom_pragmas`;
`debt_integrity` imports `core/ast_kernel`, `core/crypto/hash_kernel`,
`core/results` — **all already closure members**. `generated/build_env` appears
in the working-tree walk but is **gitignored/untracked** (`.gitignore:320`), so the
deriver (which reads `git ls-tree`) will not see it and will not add it.

**Predicted membership delta = +3 keys**, nothing else:
`debt_integrity_gate.nim`, `debt_scanner.nim`, `debt_integrity.nim`.

> This is a static prediction. The authoritative answer is
> `derive_checker_closure --ref <H>` after the entry point is wired (see §2). Do
> not treat the +3 as final.

### F9 — predicted post-change digest (SPECULATIVE; deriver is authority)

By recomputing the canonical digest over `current 891 ∪ {the 3 predicted paths}`
(count = 894):

```text
axiom.trusted-checker-closure.path-set.v1:c9c056ba0877fe3c826ef11274f376e2182d0a930f11ebafc730e7ab0bc78e4e
```

This value MUST be re-derived by the tool, not copied from here (§4 OQ-1).

### F10 — the enforcer is not a deriver entry root today

`tools/ci/derive_checker_closure.nim:56-68` walks exactly three entry sources:
`ci/checker.mk`, `.github/workflows/runner-pool-acceptance.yml`, and the static
`SeedMembers`. It does **not** walk
`.github/workflows/debt-registry-gate.yml`, which is where
`make bin/debt_integrity_gate` / `bin/debt_integrity_gate` actually run
(`.github/workflows/debt-registry-gate.yml:52-62`). So `debt_integrity_gate.nim`
is unreachable from the deriver today, by construction. The `bin/debt_integrity_gate`
target lives in the root `Makefile` (line 392), **not** in `ci/checker.mk`.

Consequence: making the enforcer a closure member requires **making it
import-reachable from a deriver root first**, then re-deriving. A hand-added key
without reachability fails closed (`reanchor_pin` refuses membership changes with
exit 3; `rotation_pin_anchor_check` reports `ROT_NEW_PIN`).

### F11 — current epoch state (main) vs an un-landed next epoch

```text
config/policy/epoch_manifest.json : ciEpochId = "N+11"
  productionExecutionPin = 433be3c34c51cfc3fc6f8741009135cfa5906a03
config/trusted_writer_set.json    : trustedAdmissionWorkflowSha = 433be3c3…
                                    pathSetDigest = …757310d4…
```

`b1d25921` ("epoch N+12 … contract-probe generation") exists only on
`origin/ci/contract-probe-parallel`, **not on main**. If that branch lands first,
the rotation below must target `N+13`. The rare "later PR renumbers the epoch"
convention (`v64 = PR #555` precedent) resolves the collision.

### F12 — landing class inputs (verified against the actual config files)

| file touched by option A | `repository_surface` | App-17 `trust_surface_manifest.json` (17 paths) | `merge_admission.trustSurface` (38) |
|---|---|---|---|
| `config/trusted_checker_closure.json` | CONTROLLED | no | no |
| `config/trusted_writer_set.json` | CONTROLLED | **yes** | **yes** |
| `config/policy/epoch_manifest.json` | CONTROLLED | **yes** | no |
| `.github/workflows/admission-check.yml` | CONTROLLED | **yes** | **yes** |
| `.github/workflows/runner-pool-acceptance.yml` (if used for reachability) | CONTROLLED | **yes** | **yes** |
| `ci/checker.mk` (if used for reachability) | CONTROLLED | no | no |
| `tools/ci/derive_checker_closure.nim` (if seed/root change) | CONTROLLED | no | no |
| `src/gate/runners/debt_integrity_gate.nim` (+deps) | CONTROLLED | no | no |

Sources: `config/policy/trust_surface_manifest.json` (`paths`, 17 entries),
`config/policy/merge_admission.json` `trustSurface` (38 entries),
`config/repository_surface.json` `classes`.

---

## 2. Option (A): add the enforcer as a closure key — the atomic transaction

The change is **one coherent generation** (AGENTS.md §2.5; ADR-0042). It must not
land as an in-place patch, and it must not be split into a follow-up. Below is the
dependency-ordered transaction. Steps 1-2 are preparation; steps 3-7 are the
atomic cutover that must all exist in the **same PR** (`epoch_transaction_gate`
layer-1 diff is evaluated over `merge-base..HEAD`).

### Why an epoch rotation is mandatory (not a value re-anchor)

`config/trusted_writer_set.json` states it directly: "A value re-anchor inside the
anchored set keeps this digest unchanged; adding or removing a path is a
trust-surface change and requires an epoch rotation." A membership add changes
`pathSetDigest`. In `tools/ci/epoch_transaction_gate.nim::twsFieldState`, the
`pathSetDigest` change is folded into `pinValueChanged`:

```nim
result = ((b.pin != h.pin or writerChanged or
           (b.digest != h.digest and not layoutMigration)),  # pinValueChanged
          b.closure != h.closure,                            # closureChanged
          layoutMigration)
```

`layoutMigration` is false here (the digest already exists in the base), so a
digest change ⇒ `pinValueChanged = true` ⇒ `enginePinChanged = true` ⇒ **G2a
fires**: the same commit must also move (i) the `admission-check.yml` blob and
(ii) `epoch_manifest.productionExecutionPin` + the TWS `trustedAdmissionWorkflowSha`
pair. That is exactly the N+11 transaction shape (§3). Without it the gate fails
`EPOCH_TRANSACTION_INCOMPLETE`.

### The transaction (numbered, atomic)

1. **Freeze.** Pin the current generation as the rollback reference: tag
   `HEAD = 940ddf0e` (epoch `N+11`, `productionExecutionPin = 433be3c3`,
   `pathSetDigest = …757310d4…`) with an immutable tag (e.g.
   `epoch-n11-freeze-<date>`). `ciGeneration` must never be bound to cache keys,
   reuse records, or verdict identity (`docs/agents/ci_epoch_cutover.md`).

2. **Make the enforcer deriver-reachable.** Today `debt_integrity_gate.nim` is
   unreachable from the deriver's roots (§F10). One of:
   - **(2a) ci/checker.mk route** — add a `bin/debt_integrity_gate` target to
     `ci/checker.mk` and invoke it from a `runner-pool-acceptance.yml` `run:`
     block; or
   - **(2b) deriver-root route** — add `.github/workflows/debt-registry-gate.yml`
     as an entry root in `tools/ci/derive_checker_closure.nim` (the workflow that
     actually runs the gate); or
   - **(2c) static seed route** — add the path to `SeedMembers` (least desirable:
     it stops tracking the real execution edge).
   (2a)/(2b) touch `ci/checker.mk`/`runner-pool-acceptance.yml` or the deriver —
   all CONTROLLED, and (2a)'s workflow / (2b)'s deriver edits are additionally
   closure members or App-17 paths. This choice is OQ-4.

3. **Re-derive at H.** Run `derive_checker_closure --ref H`. Capture the
   authoritative member set and confirm the delta is exactly the reachable
   non-members (predicted +3: `debt_integrity_gate.nim`, `debt_scanner.nim`,
   `debt_integrity.nim`). Any UNRESOLVED ⇒ fail-closed; stop.

4. **Authorise membership (human).** The closure document
   `config/trusted_checker_closure.json` is **not** writable by the automatic
   writer: `reanchor_pin --write` refuses membership adds/removes with exit 3
   (ADR-0025 §7; `tools/ci/reanchor_pin.nim:262-282, 391-396`). A human edits the
   closure document to add the three `{mode, type, sha}` records (deterministic,
   path-sorted; `buildClosureDoc` shape), **or** a human authorises a one-time
   generation of the document. This is the deliberate human gate.

5. **Move the path-set anchor.** Update `config/trusted_writer_set.json`
   `pathSetDigest` to the digest of the new path set (recomputed by the shared
   predicate `rotation_closure_facts.pathSetDigest`, not by hand — no writer tool
   exists for this field, OQ-5). At the same time update
   `trustedAdmissionWorkflowSha` (step 6 produces its new value).

6. **Rotate the pinned engine (G2a pairing).** Add an epoch marker comment to
   `.github/workflows/admission-check.yml` (changing its blob), then in the **same
   commit** set:
   - TWS `trustedAdmissionWorkflowSha = git hash-object .github/workflows/admission-check.yml`
   - `config/policy/epoch_manifest.json` `productionExecutionPin = <same blob>`
   - `config/policy/epoch_manifest.json` `ciEpochId = N+12` (or `N+13` if the
     contract-probe branch landed first; §F11).

7. **Verify (machine-observable, all must pass in the same PR):**
   - `derive_checker_closure --ref HEAD` == committed `config/trusted_checker_closure.json`
     line-set **and** its digest == declared `pathSetDigest`. **Gate:** the split
     layout fails closed if the declared digest does not equal `digest(resolved
     closure)` (`rotation_closure_facts.pathSetDigestVerdict`).
   - `bin/reanchor_pin --ref HEAD` → exit 0 (`OK no-drift`).
   - `bin/rotation_pin_anchor_check` → `H2 PASS code=OK`.
   - `bin/epoch_transaction_gate --diff <merge-base> HEAD` → exit 0.
   - `tools/ci/trusted_writer_set_gate.nim` / `verify_trusted_writer_set.sh` → PASS.
   - `bin/debt_engine --validate` + `bin/debt_integrity_gate` + `bin/check_nim_theater`
     stay green (`debt-registry-gate` unchanged in behavior).
   - **Mutation proof (acceptance):** a PR that removes a fail-closed branch in
     `debt_integrity_gate.nim` now classifies `rqRotation`, **not** `rqNormal`
     (add a `tests/cli/test_merge_cli.nim` case). This is the whole point of the
     change and must be demonstrated, not asserted (AGENTS.md §2.6 PROOF).

### Files/digests an (A) rotation touches — dependency order

1. `tools/ci/derive_checker_closure.nim` (only if route 2b) — CONTROLLED, closure
   member (value re-anchor of itself).
2. `ci/checker.mk` (only if route 2a) — CONTROLLED, closure member (value
   re-anchor within the anchored set; does not by itself change the digest).
3. `.github/workflows/runner-pool-acceptance.yml` (only if route 2a) — CONTROLLED,
   **App-17**, trustSurface-38.
4. `config/trusted_checker_closure.json` — CONTROLLED; +member keys; **changes the
   path SET**.
5. `config/trusted_writer_set.json` — CONTROLLED, **App-17**, trustSurface-38;
   `pathSetDigest` and (if the engine blob moved) `trustedAdmissionWorkflowSha`.
6. `.github/workflows/admission-check.yml` — CONTROLLED, **App-17**, trustSurface-38;
   epoch marker comment (new blob = new anchor).
7. `config/policy/epoch_manifest.json` — CONTROLLED, **App-17**; `ciEpochId`,
   `productionExecutionPin`.

No epoch "manifest" file beyond `config/policy/epoch_manifest.json` exists
(`Get-ChildItem -Recurse -Filter "*epoch*manifest*"` returns only it). The
"epoch record" evidence file (e.g. `docs/evidence/ci_epoch_record_*.md`) is an
*observational record*, not a binding input; add one for auditability following
the existing pattern, but it is not load-bearing for the gates.

### Why the trust-anchor files reprogram together (not separately)

`epoch_transaction_gate` G2a: `admission-check.yml` change ⇒ `trustedAdmissionWorkflowSha`
+ `manifest.productionExecutionPin` must move in the same commit, and the
3-way equality (`manifest pin == TWS == blob(admission-check.yml)@HEAD`) is
re-verified at HEAD. `pathSetDigest` is bound to `trusted_writer_set.json` (App-17).
Splitting any leg = `EPOCH_TRANSACTION_INCOMPLETE` (fail-closed).

---

## 3. Precedent (a past rotation in this repo)

The N+11 rotation is the closest precedent and is directly analogous (a verdict-
relevant component joined the closure). It landed as a short chain that must all
be present in one PR:

- `d0d0f088` — "rotate checker closure pin for cert_export": adds
  `src/verification/cert_export.nim` to `config/trusted_checker_closure.json` and
  rewrites `config/trusted_writer_set.json` `pathSetDigest`
  (`affaefbd…` → `757310d4…`). Message: "pathSetDigest is recomputed by the shared
  predicate (core/policy/rotation_closure_facts), not by hand."
- `7f3424cc` — "epoch N+11 — rotate pin for cert_export closure member": adds an
  epoch marker to `.github/workflows/admission-check.yml`, bumps
  `epoch_manifest.ciEpochId N+10→N+11` and `productionExecutionPin 3ac383b6→433be3c3`,
  and sets TWS `trustedAdmissionWorkflowSha 3ac383b6→433be3c3`. Message: "coherent-
  generation transaction AGENTS §2.5 requires (S0-c four-way binding) … landing
  uses the documented audited break-glass procedure
  (`docs/evidence/breakglass_trust_surface_landing_2026-11-19.md`)."

The N+12 commit `b1d25921` ("epoch N+12 … contract-probe generation") is the same
shape (`ciEpochId`, `productionExecutionPin`, `trustedAdmissionWorkflowSha` all
move together) and is **un-landed** on main.

Break-glass precedent (`docs/evidence/breakglass_trust_surface_landing_2026-11-19.md`):
the App verifier `5795152` denies `admission-check` to any PR touching an App-17
path; the sanctioned landing snapshots both rulesets, briefly empties
`bypass_actors`, merges via the REST merge API, restores the rulesets, and records
the before/after ruleset hashes. Required contexts / App identity / trust surface
are **unchanged** by such a landing.

---

## 4. Recommendation — Option (A)

**Recommend (A): add the ratchet enforcer (and its reachable deps) to the trusted
closure, paid as one epoch rotation.** Option (B) — record the exclusion — is the
fallback if the epoch cost is refused, and it leaves a documented, but permanent,
hole.

First-principles justification (AGENTS.md §0.2 Elegance; §0.5 Documentation-First;
the §0.3 / §2.3 trust-boundary invariant that the adjudicator of a required check
must itself be pinned):

- **Ideal / Fundamental (one true boundary).** Axiom already pins the *producers*
  of the debt measurement (`src/gate/nimtry/**` are closure members). Leaving the
  *adjudicator* that converts that number into a merge-blocking pass/fail outside
  the closure is an asymmetric boundary chosen by omission, not by principle. The
  fundamental rule — "if a PR can weaken a required check without triggering the
  rotation lane, the check is not pinned" — is violated today.
- **Elegant (no bolt-on).** The correct instrument is closure **membership**, which
  the existing deriver + H2 + `epoch_transaction_gate` machinery already supports.
  The issue correctly rejects the tempting shortcut (widening
  `RotationAllowlistExtra`): that only changes which *changed paths are tolerated*
  during a rotation and does nothing for a file that is not a member at all.
- **Deterministic.** The rotation is a pure function of the tree: re-derive →
  compare → digest. The NaN-free digest (F3) is already reproducible; the new one
  will be too.
- **Trust-boundary invariant (§2.3, §0.9).** "The verifier of the verifier is
  unverified" is the exact theater shape §0.9 forbids. Pinning producers while
  leaving the adjudicator editable is a green result whose meaning is unbounded.

**Why not (B):** recording an exclusion is honest, but it does not restore the
invariant — it formalizes an ongoing gap. (B) is only correct if the owner
concludes the enforcer is genuinely not verdict-relevant; the evidence (it
converts `metrics.nimtry_active_violations` vs `data/debt_reduction_baseline.json`
into merge-blocking pass/fail, and #465 already changed its fail-closed behavior)
says it is.

**If (B) is chosen**, its correct shape is a `data/debt_registry.json` entry
(`status: "accepted"`, an explicit `bindingRationale`, reopen condition = "any
admission dependency on tamper-evidence") **plus** a docs/spec note — not a
silent omission. That lands in the normal queue lane (see §5).

---

## 5. Landing class and lane

**Class = App-17 (`config/policy/trust_surface_manifest.json`), not the 38-entry
`merge_admission.trustSurface`, and not FROZEN.**

Rationale (verified in §F12): option (A) necessarily touches three App-17 paths —
`config/trusted_writer_set.json` (pathSetDigest), `config/policy/epoch_manifest.json`
(ciEpochId + productionExecutionPin), and `.github/workflows/admission-check.yml`
(epoch marker) — and, depending on the reachability route, also
`runner-pool-acceptance.yml` (App-17). The App manifest's own contract is decisive:

> "A PR that alters any listed path cannot receive the independent verifier's
> admission-check; such changes require the audited break-glass lane and an
> explicit epoch rotation."

So option (A):

- **Lane: MUST-T2 break-glass + epoch rotation**, not the normal merge queue. The
  PR cannot obtain `admission-check` from the App verifier because it edits App-17
  paths; it lands via the documented MUST-T2 procedure (ruleset snapshot/restore,
  `bypass_actors` briefly emptied, merge, restore) — exactly as N+11 did
  (`docs/evidence/breakglass_trust_surface_landing_2026-11-19.md`) — and requires
  human-architect authorization + the machine-observable acceptance in §2 step 7.
- **Not FROZEN (§-1)**: `debt_integrity_gate.nim` is CONTROLLED (v98), and the
  trust-anchor config paths are CONTROLLED, not FROZEN (F7/F12). §-1's only
  bearing is that this is a trust-surface change humans must authorise — which the
  break-glass lane already enforces.
- **Not plain surface-38**: `config/policy/epoch_manifest.json` (a required leg of
  any rotation) is **not** in the 38-entry trustSurface, so "surface-38" alone
  under-describes the constraint. The binding control is App-17.

Option (B) (record the exclusion): ordinary/queue lane. A `docs/spec/**` note is
PRODUCT; a `data/debt_registry.json` entry is CONTROLLED (all ops PASS, not
App-17, not trustSurface). No epoch, no break-glass.

---

## 6. Open questions for the human architect

1. **Membership delta.** Is the authoritative re-derived delta exactly the
   predicted `+3` (`debt_integrity_gate.nim`, `debt_scanner.nim`,
   `debt_integrity.nim`), or does wiring the entry point surface more (e.g. if a
   root pulls the debt registry schema path or `tools/debt_engine.nim`)? Only
   `derive_checker_closure --ref H` settles it. Also: should `tools/debt_engine.nim`
   (the registry **schema/structure** adjudicator, also a required-check step)
   join in the **same** rotation for a closed loop, or stay out of scope?
2. **Reachability route (§2 step 2).** Which deriver entry should own the enforcer:
   add the `bin/debt_integrity_gate` target to `ci/checker.mk` + invoke from
   `runner-pool-acceptance.yml` (2a), make `debt-registry-gate.yml` a deriver root
   (2b), or a static seed (2c)? (2b) is the most faithful (it pins the workflow that
   actually adjudicates) but edits the deriver; (2a) edits two App-17/closure
   paths.
3. **`Makefile` stays unpinned?** `bin/debt_integrity_gate`'s recipe lives in the
   root `Makefile`, which is **not** a closure member and is not a deriver root.
   Recommend: keep `Makefile` unpinned (build glue) and record the omission
   explicitly, so the gap is documented rather than implicit. Confirm.
4. **`pathSetDigest` writer.** There is no tool that *writes* `pathSetDigest`
   (only `buildClosureDoc` verifies it, and `reanchor_pin --write` refuses
   membership changes). Is a reviewed human hand-edit of the digest under
   break-glass acceptable (the N+11 precedent effectively did this), or should a
   digest-migration tool exist before this rotation?
5. **Epoch number collision.** If `origin/ci/contract-probe-parallel` (`N+12`)
   lands before this rotation, this becomes `N+13` (later-PR-renumbers convention).
   Which epoch id should this rotation claim, and should it be **batched** with any
   other pending membership changes to pay the rotation once (per the issue's own
   batching rationale)?
6. **Pre-rotation debt accounting.** If the enforcer becomes a closure member,
   its own nimtry/debt profile must be closure-clean (the `d355cf45
   "burn down nimtry violations inside the checker closure"` precedent). Is there a
   known pending burn-down on the three new members that must land first (as a
   separate, non-rotating PR) so the rotation does not carry a red closure?

---

## 7. Reopen / invalidation conditions

- If `debt_integrity_gate.nim` ceases to be a required-check adjudicator (e.g.
  `debt-registry-gate` is retired or its verdict no longer blocks merge), the
  membership rationale weakens and option (B) becomes defensible.
- If the deriver is refactored to accept an explicit entry-root list (not a
  hardcoded `WorkflowPath`), OQ-2 collapses and reachability becomes trivial.
- If `pathSetDigest` gains a writer tool, OQ-4 collapses.
- These facts are measured at `HEAD = 940ddf0e`, epoch `N+11`; re-measure before
  acting (F1-F4 in particular).
