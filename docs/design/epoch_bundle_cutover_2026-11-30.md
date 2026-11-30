# Epoch bundle cutover recipe: #456 + #358 (+ #417p1 excluded) (2026-11-30)

> **Nature**: a forward-plan design record (read-only). No code, config, workflow, or
> policy is changed by this document. It assembles, with file:line evidence, the exact
> edit list and the coherent-generation sequence an operator would run to land the
> three trust-surface items as audited break-glass epochs. It is **not** an
> authorization: two of the three have their own blockers (below).
> **Base**: `origin/main@940ddf0e` (queried 2026-11-30).

## 0. Verdict up front

| item | landable now? | why |
|---|---|---|
| **#456** ratchet enforcer into closure | **No, not by an agent PR** | membership adds have no sanctioned writer: `reanchor_pin --write` returns `ExitMembershipChange=3` (`tools/ci/reanchor_pin.nim:390-396`), and `.githooks/pre-push` Part 5 **mechanically refuses** the push on any membership change. Requires the audited break-glass lane. |
| **#358** remove Korean locale | **No, governance-blocked** | `docs/adr/0050-...:214-271` (§b) is an **OPEN decision returned to the Architect** ("Not decided here. `data/i18n/ko.json` is not modified and not deleted"). AGENTS.md §0.12 forbids implementation without a committed contract. Blanket approval does not create the missing governance record. |
| **#417p1** `script_hash` executed-body identity | **Excluded (no-op)** | `script_hash = sha256(action.yml + nimble.lock)[:40]` (`action.yml:253`) is fail-safe by design (`ci-cache-publisher.yml:409-414`); binding it to the executed body would tie generation identity to cache-key semantics, an AGENTS.md §2.5 hazard. Do not touch. |

**Consequence**: none of the three can be landed by ordinary agent pushes. The value an
agent can add is this recipe plus the correctness corrections it records. The actual
landing is an operator act.

## 1. #456 -- add `debt_integrity_gate.nim` to the trusted-checker closure

The deriver (`tools/ci/derive_checker_closure.nim`) walks only
`.github/workflows/runner-pool-acceptance.yml` and `ci/checker.mk`, plus a literal
`SeedMembers` list (`:58-67`) that is `incl`-added, not import-walked. `debt_integrity_gate`
is built by `Makefile:392` and invoked by the required check `debt-registry-gate.yml:60-62`;
neither is in the deriver's walk, so it is absent from the 891-entry closure.

Two reach options (measured):

| option | edit | closure delta |
|---|---|---|
| 1 minimal | add `"src/gate/runners/debt_integrity_gate.nim",` to `SeedMembers` (`derive_checker_closure.nim:58-67`) | +1 (891 -> 892); its imports stay out |
| 2 faithful | add an analyzed `nim c ... debt_integrity_gate.nim` to `runner-pool-acceptance.yml` so the import walk fires | +3 (891 -> 894): the gate plus `src/gate/lib/debt_scanner.nim`, `src/core/debt/debt_integrity.nim` |

Option 2 protects the transitive imports; it edits `runner-pool-acceptance.yml`
(trust-surface). Pre-check: DEBT#4706 (2026-10-08) called this gate an orphan with no
dispatch caller; confirm the current `debt-registry-gate.yml` invocation is live before
pinning it.

## 2. #358 -- remove the Korean locale  (BLOCKED on ADR-0050 §b)

Recorded edit sites (corrected against `origin/main`; ADR-0050 cites stale lines):

| site | current (actual line) | change |
|---|---|---|
| `.github/actions/setup-axiom-toolchain/action.yml` | `:345` `data/feature_manifest.json data/i18n/ko.json \` (ADR says `:324` -- stale) | drop `data/i18n/ko.json` |
| `compliance/policy/script-scan-policy.yml` | `:40` `- path: "data/i18n/ko.json"` | delete the exemption |
| `src/verification/semantic_set_derivation.nim` | `:278` `"data/i18n/ko.json",`; array size `:261` | delete entry; `array[30]` -> `array[29]` |
| `src/ui/notion_semantic_mapper.nim` | `:29` `staticRead(...ko.json)`; ko branch `:62-71` | delete staticRead + ko branch |
| `data/i18n/ko.json` | present | delete |
| tests | `tests/ci/test_b_cache_anchor.nim`, `tests/ci/test_publication_gate_tools.nim` | drop ko seeds; rewrite the exemption test |

`judgment_cas.nim` needs **no** edit: it consumes `ComputedStaticReadTargets`, so removing
the entry propagates the witness-set change automatically.

**Blocker**: ADR-0050 §b (`docs/adr/0050-english-only-phase1-authority-records.md:214-271`)
explicitly returns this to the Architect. Do not implement until that record exists.

## 3. Coherent-generation sequence (when authorized)

The three edits are not independent. A closure **member add** (#456) changes
`pathSetDigest` in `config/trusted_writer_set.json`, which `epoch_transaction_gate`
(`tools/ci/epoch_transaction_gate.nim:559-568,708-757`) treats as a pin-value change and
requires to co-move with the engine pin triple and `ciEpochId` in the same PR, else
`EPOCH_TRANSACTION_INCOMPLETE`. Piecemeal landing is refused by construction.

Order (one coherent generation):

1. Derivations-reach edit (#456 option 2) and/or #358 edits.
2. Regenerate `config/trusted_checker_closure.json` over the new derived set and set
   `config/trusted_writer_set.json` `pathSetDigest` to `digest(new derived)` -- a hand /
   break-glass act, because no tool writes membership.
3. Co-move the epoch: advance `admission-check.yml` blob, `productionExecutionPin`
   (`config/policy/epoch_manifest.json`), `trustedAdmissionWorkflowSha`, and bump
   `ciEpochId` (`N+11` -> `N+12`) in the same commit.
4. `bin/reanchor_pin --ref HEAD` must print `OK no-drift` (exit 0). Any of `pin-only` /
   `missing-from-pin` / "pathSetDigest does not match" means the regeneration is wrong.
5. (#358 only) three-step pin bump: prep (ko-free closure list while file exists) ->
   pin-bump the three callers (`admission-gate-v2.yml:304`, `ci-cache-publisher.yml:415,617`
   at `@84a5940`) -> delete `data/i18n/ko.json`.
6. Add an ADR under `docs/adr/**` (auto-allowed by the rotation ADR glob) that records the
   cutover and, for #417p1, why it was excluded.

## 4. Why piecemeal is impossible (gate failure modes)

| symptom | cause |
|---|---|
| pre-push `[Pre-push FAIL] rotation pin MEMBERSHIP changed` | member add pushed without break-glass (`pre-push:632-646`) |
| `reanchor --write` exit 3 `REFUSED ... membership changed` | no membership writer (`reanchor_pin.nim:390-396`) |
| `EPOCH_TRANSACTION_INCOMPLETE` | path-set/digest moved but engine+manifest pin did not |
| `ROT_ALLOWLIST` | a changed path outside pin u extra u pin/closure u docs/adr |
| `publication-integrity` UNKNOWN `exempt path is not tracked` | `script-scan-policy.yml:40` still lists the deleted file |
| `AXIOM_CACHE_KEYGEN: FAIL -- closure input data/i18n/ko.json absent` | a caller still executes a ko-requiring pinned `action.yml` |

## 5. Open questions (must be answered before any epoch)

1. **#358 authorization** (ADR-0050 §b) is the dominant blocker; without it, #358 is out.
2. **#456 liveness** -- resolve the DEBT#4706 orphan claim before pinning the gate.
3. **No repeatable membership writer** -- if a repeatable path is wanted, extending
   `reanchor_pin`/`buildClosureDoc` to accept membership under a break-glass flag is itself
   a closure-member + trust-surface edit; decide explicitly rather than hand-patching.
4. **#417p1** -- exclude; record the §2.5 rationale in the cutover ADR.
