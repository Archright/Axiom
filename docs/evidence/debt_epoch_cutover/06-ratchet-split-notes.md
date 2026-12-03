# Ratchet Split Notes

Purpose: preserve the **quality ratchet** when `debt-registry-gate` and
`tools/debt_engine.nim` are removed. This is a design note for the purge PR; it
is not a patch and does not create a new authority by itself.

## 1. What the debt gate was actually ratcheting

`debt-registry-gate` combined several concerns. Two are easy to conflate and
must be separated:

1. **Registry integrity** — `data/debt_registry.json`, marker binding, schema,
   `debt_engine --validate`, `debt_integrity_gate`. This cutover retires the
   registry toolchain.
2. **Quality metric ratchet** — nimtry violation counts and the reduction
   baseline. This is not registry membership and must survive the cutover.

`data/debt_reduction_baseline.json` is the metric ratchet, not a debt-registry
artifact. At the frozen base it contains:

```json
{
  "metrics": {
    "forwarding_stubs": 8,
    "isMainModule_in_core": 0,
    "nimtry_violation_count": 4381,
    "nimtry_active_violations": 4381,
    "stale_generated_pbt_files": 0
  }
}
```

Do **not** delete it as part of the registry purge. Do **not** reset the numbers
to make a new gate green.

## 2. Files to keep

| Path | Why |
|---|---|
| `data/debt_reduction_baseline.json` | The metric ratchet baseline; must remain until a successor ratchet owns the same measurements. |
| `data/nimtry_baseline.json` | Nimtry baseline data; separate from registry membership. |
| `data/debt_budgets.json` | Read by `src/cli/budget_cli.nim` and `tools/sync_budget.nim`; deleting it breaks compilation. Retire the budget CLI in a separately scoped change if desired. |
| `data/proof_ratchet_baseline.json`, `data/ratchet_ceiling.json`, `data/facade_ratchet_ceiling.json` | Existing ratchet authorities unrelated to the registry purge. |

## 3. The gap created by deleting `debt_engine`

At the base, `tools/debt_engine.nim`:

- implements `evalNimtryViolations`;
- runs `nimtry-baseline-check` and `bin/nimtry src/` to write
  `data/nimtry_live_count.json`;
- generates `src/generated/debt_constants.nim` and `docs/DEBT_REGISTRY.md`;
- is the sole registry writer/validator.

Removing it removes the measurement path as well as the registry path. The
successor must preserve the fail-closed rule: **missing or unmeasured data is a
failure, never a silent pass** (the old gate encoded this as DEBT#563).

## 4. Successor: quality ratchet gate

The intended successor is Agent 2’s `quality_ratchet_gate.nim` from the parallel
workstream. It is **not present at `b811e7be`**; this note does not assume it has
landed. The shared worktree may already contain it as an untracked artifact from
that workstream; it must be committed through its own review, not smuggled into
this cutover.

When it lands, the wiring must satisfy:

- The gate reads a declared baseline and a declared live measurement; it does
  not infer success from an absent sidecar.
- Missing baseline, missing live data, unparsable JSON, or an unmeasured scope
  exits non-zero with a machine-readable reason.
- The ratchet is monotone: a regression is RED; an improvement may update the
  baseline only through the approved baseline-writer path.
- The gate is not made a required check until it has a producer, a stable
  context, and a proven negative case. A required check that always passes is
  theater (AGENTS.md §0.9).
- The old debt context may be removed from the ruleset before the new gate is
  required; do not substitute a new required context without its own
  admission/authority review.

Suggested wiring (review separately; not in this package):

```make
# illustrative only; names must follow the landed gate
quality-ratchet:
	bin/quality_ratchet_gate --baseline data/debt_reduction_baseline.json
```

Do not wire this into a required workflow by editing a FROZEN workflow in this
cutover. That would create a second trust-surface change and dilute the epoch
boundary.

## 5. What must not happen

- Do not keep `debt-registry-gate` alive with a `check true` stub to preserve a
  green context.
- Do not delete the baseline because the registry is gone.
- Do not replace the ratchet with a dashboard/observation that has no failing
  path.
- Do not hand-edit generated counts or `pathSetDigest` to make the epoch gate
  pass.
- Do not claim the cutover is complete while the nimtry measurement has no owner.

If the successor gate is not ready when the purge lands, record that as an
explicit, registered debt item rather than silently dropping the ratchet. The
cutover can remove the old context; it must not pretend the measurement still
exists.
