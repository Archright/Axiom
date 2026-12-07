# jq `//` treats false as empty (boolean envelope fields need explicit branches)

Status: documented 2026-12-06 (discovered by the #710 B2 exact-set contract
test). This is documented jq semantics, not a jq bug.

## Symptom

A decision envelope carries `"ciBootstrap": false`. The reader is:

```bash
decision_bootstrap="$(jq -r '.ciBootstrap // empty' "$decision_f")"
```

`decision_bootstrap` becomes the empty string, and the closed-vocabulary
check fails:

    decision.json ciBootstrap '' is not true|false (fail-closed)

## Root cause

jq's alternative operator `a // b` yields `b` whenever `a` is `false` or
`null`, not only when `a` is absent. A boolean field whose valid value is
`false` is therefore indistinguishable from an absent field.

## Correct pattern

Read booleans explicitly, without `//`:

```bash
decision_bootstrap="$(jq -r 'if .ciBootstrap == true then "true" \
  elif .ciBootstrap == false then "false" else "" end' "$decision_f")"
```

The final empty string still fails the `true|false` case, so an absent,
null, or non-boolean value remains fail-closed.

## Why it matters here

`certificate-mint.yml` `[B2] (c)` validates the selector decision envelope
before deriving the exact gateway job/skip set. The promoted `mode=none` and
`selected`-without-bootstrap paths carry `ciBootstrap=false`; using
`// empty` made those paths fail before the set comparison, even when the
observed lane set was correct. The B2 exact-set guard for this regression is
part of the #710 A-side contract; `tests/ci/test_l2_b2_scope_contracts.nim` is
added only by that PR, so no test on main currently pins it (#1050 is closed).
